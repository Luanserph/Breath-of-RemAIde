// The world's textures redrawn at four times their size for the hi-res target
// (not a PS1 feature). A pack (hd/mapas.1, mapas.2, ... one file cut in
// pieces) lists 256 x 256 pages of 8-bit texels (or 4-bit): the hash of each 32 x 32
// tile's texels, the palette the page was painted with and the art, a JPEG.
//
// A polygon that takes its texels from a page VRAM holds in the pack is drawn
// from the art, tile by tile (shaders/hi_draw.glsl's hd_map): a tile whose
// texels change while the page is in use (water, a torch) is the game's own
// from then on. A palette the game has faded or tinted fades the art by as
// much. The shape of what is cut out comes from the texels, its edges
// smoothed. Pages are unpacked on threads of their own as they are first
// asked for, and come in over the pixels.
//
// Only the Vulkan target has it.
package psx_render

import "core:fmt"
import "core:image"
import "core:image/jpeg"
import "core:os"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import cpu "../cpu"

// Asked for by the config.
tex_hd := true
// A pack is there.
@(private)
tex_loaded := false

@(private = "file")
SIDE :: 1024
// A page's words with its two halvings.
@(private)
TEX_WORDS :: SIDE * SIDE + SIDE * SIDE / 4 + SIDE * SIDE / 16
// Pages kept on the device.
@(private)
TEX_SLOTS :: 32
@(private = "file")
TILES :: 64
// Tiles alike a page needs to be taken for the pack's.
@(private = "file")
TILES_LEAST :: 6
// The rows the world's palettes lie in.
@(private = "file")
CLUTS_Y0 :: 242
@(private = "file")
CLUTS_Y1 :: 256
// And those a battle's effects bring.
@(private = "file")
CLUTS_FX_Y0 :: 496
// Vblanks a page not drawn keeps its slot at least, and that the art takes
// to come in.
@(private = "file")
SLOT_KEPT :: 30
@(private = "file")
COME_IN :: 10
@(private = "file")
WORKERS :: 2
// Changes after which a tile stays the game's.
@(private = "file")
DROPS :: 3
// Tiles a page must share with a record of another palette to take its art.
@(private = "file")
TINTED_LEAST :: 10

@(private = "file")
Record :: struct #packed {
	tiles:        [TILES]u32,
	clut:         [256]u16, // of 4-bit texels: 16, and 0 for the rest
	holes:        [2]u32, // the tiles with clear texels
	offset, size: u32,
}

// What the shader reads of a slot.
@(private)
Tex_Head :: struct {
	valid, holes: [2]u32,
	// The palette's light now to its own, and how far the art has come in.
	gain:         [4]f32,
}

@(private = "file")
Slot_State :: enum {
	Free,
	Asked,
	Busy,
	Unpacked, // in px, for the device
	Ready,
}

@(private = "file")
Slot :: struct {
	record: i32,
	state:  Slot_State,
	used:   u64,
	since:  u64,
	px:     []u32,
	// The tiles VRAM has, how often each changed from what it was, and those
	// that keep changing. Once is a map still loading.
	seen:   [2]u32,
	drops:  [TILES]u8,
	dead:   [2]u32,
}

// A page and palette as last looked up.
@(private = "file")
Bind :: struct {
	tp, page, clut_x, clut_y: i32,
	record:               i32, // -1 none
	gen, clut_gen:        u32,
	clut_hash:            u32,
	valid:                [2]u32,
	gain:                 [3]f32,
}

@(private = "file")
Page :: struct {
	gen:   u32,
	tiles: [TILES]u32,
}

@(private = "file")
maps: struct {
	records: []Record,
	// Its pieces' sizes, their sum, and where the art starts.
	path:    string,
	pieces:  [dynamic]i64,
	size:    i64,
	at:      i64,
	// The records with a tile, by its hash.
	by_tile: map[u32][dynamic]i32,
	binds:   [24]Bind,
	bind_n:  int,
	next:    int,
	pages:   [2][32]Page, // by the texels' depth
	slots:   [TEX_SLOTS]Slot,
	counts:  []u16,
	lock:    sync.Mutex,
	wake:    sync.Cond,
	started: bool,
}

// Reads the pack's list; the art stays on the disk until a page is asked for.
tex_hd_load :: proc(path: string) -> bool {
	for i := 1; ; i += 1 {
		f, err := os.open(tex_piece(path, i))
		if err != nil {
			break
		}
		size, _ := os.file_size(f)
		os.close(f)
		append(&maps.pieces, size)
		maps.size += size
	}
	maps.path = strings.clone(path)
	head: [8]u8
	if maps.size < 8 || !tex_read(0, head[:]) || string(head[:4]) != "TEXP" {
		return false
	}
	n := int((^u32)(&head[4])^)
	if n <= 0 || n > 1 << 16 || maps.size < i64(8 + n * size_of(Record)) {
		fmt.eprintln("maps: not a pack:", path)
		return false
	}
	maps.records = make([]Record, n)
	maps.at = i64(8 + n * size_of(Record))
	last := &maps.records[n - 1]
	if !tex_read(8, slice.to_bytes(maps.records)) || maps.at + i64(last.offset) + i64(last.size) > maps.size {
		fmt.eprintln("maps: a piece of the pack is missing:", path)
		delete(maps.records)
		maps.records = nil
		return false
	}
	maps.counts = make([]u16, n)
	for &r, i in maps.records {
		for h, t in r.tiles {
			// Once a record: a tile it has twice counts once.
			again := h == 0
			for o in r.tiles[:t] {
				again ||= o == h
			}
			if again {
				continue
			}
			if h not_in maps.by_tile {
				maps.by_tile[h] = make([dynamic]i32)
			}
			append(&maps.by_tile[h], i32(i))
		}
	}
	for &s in maps.slots {
		s.record = -1
	}
	for &g in hd.gen {
		g = max(g, 1)
	}
	tex_loaded = true
	return true
}

@(private = "file")
tex_piece :: proc(path: string, i: int) -> string {
	return fmt.tprintf("%s.%d", path, i)
}

// Fills `to` from the pack at `at`, over its pieces.
@(private = "file")
tex_read :: proc(at: i64, to: []u8) -> bool {
	at, to := at, to
	for size, i in maps.pieces {
		if len(to) == 0 {
			break
		}
		if at >= size {
			at -= size
			continue
		}
		f, err := os.open(tex_piece(maps.path, i + 1))
		if err != nil {
			return false
		}
		defer os.close(f)
		n := int(min(i64(len(to)), size - at))
		if _, serr := os.seek(f, at, .Start); serr != nil {
			return false
		}
		if _, rerr := os.read_full(f, to[:n]); rerr != nil {
			return false
		}
		at, to = 0, to[n:]
	}
	return len(to) == 0
}

// The slot + 1 a polygon under the draw state and m takes its texels from,
// 0 for VRAM's.
@(private)
tex_slot :: proc(m: ^Prim_Mode) -> i32 {
	when TEX_DUMP {
		tex_dump(m)
	}
	if !tex_hd || len(maps.records) == 0 || gpu.tp > 1 || !gpu_vk.on || target_count != 2 || gpu.tw_mask_x | gpu.tw_mask_y != 0 {
		return 0
	}
	if (m.clut_y < CLUTS_Y0 || m.clut_y >= CLUTS_Y1) && (m.clut_y < CLUTS_FX_Y0 || gpu.tex_y == 0) {
		return 0
	}
	b := bind_find(m)
	if b.record < 0 {
		return 0
	}
	return slot_find(b)
}

@(private = "file")
bind_find :: proc(m: ^Prim_Mode) -> ^Bind {
	page, tp := hd_page(gpu.tex_x, gpu.tex_y), i32(gpu.tp)
	gen := hd.gen[page] + (tp == 1 ? hd.gen[page & 16 | (page + 1) & 15] : 0)
	clut_page := hd_page(m.clut_x, m.clut_y)
	clut_gen := hd.gen[clut_page]
	b: ^Bind
	for &o in maps.binds[:maps.bind_n] {
		if o.page == page && o.tp == tp && o.clut_x == m.clut_x && o.clut_y == m.clut_y {
			b = &o
			break
		}
	}
	if b != nil && b.gen == gen && b.clut_gen == clut_gen {
		return b
	}
	fresh := b == nil
	if fresh {
		if maps.bind_n < len(maps.binds) {
			b = &maps.binds[maps.bind_n]
			maps.bind_n += 1
		} else {
			b = &maps.binds[maps.next]
			maps.next = (maps.next + 1) % len(maps.binds)
		}
		b^ = {tp = tp, page = page, clut_x = m.clut_x, clut_y = m.clut_y, record = -1}
	}
	clut: [256]u16
	copy(clut[:tp == 1 ? 256 : 16], vram[m.clut_y * VRAM_W + m.clut_x:])
	hash := u32(2166136261)
	for c in clut {
		hash = (hash ~ u32(c)) * 16777619
	}
	if !fresh && b.gen == gen && b.clut_hash == hash {
		b.clut_gen = clut_gen
		return b
	}
	b.gen, b.clut_gen, b.clut_hash = gen, clut_gen, hash
	bind_look(b, page, gen, clut[:])
	return b
}

// Which record the page and palette are.
@(private = "file")
bind_look :: proc(b: ^Bind, page: i32, gen: u32, clut: []u16) {
	t0 := time.tick_now()
	defer spent_add(.Paginas, t0)
	p := &maps.pages[b.tp][page]
	if p.gen != gen {
		p.gen = gen
		page_hash(page, b.tp == 1 ? 16 : 8, &p.tiles)
	}
	b.record = -1
	touched: [dynamic]i32
	touched.allocator = context.temp_allocator
	for h, t in p.tiles {
		again := h == 0
		for o in p.tiles[:t] {
			again ||= o == h
		}
		if again {
			continue
		}
		list, known := maps.by_tile[h]
		if !known {
			continue
		}
		for r in list {
			if maps.counts[r] == 0 {
				append(&touched, r)
			}
			maps.counts[r] += 1
		}
	}
	best := f32(0)
	// The one most alike whatever its palette, for when none has this one.
	other, other_n := i32(-1), u16(0)
	for r in touched {
		n := maps.counts[r]
		maps.counts[r] = 0
		if n < TILES_LEAST {
			continue
		}
		gain, off := clut_gain(clut[:b.tp == 1 ? 256 : 16], maps.records[r].clut[:])
		// Another palette altogether.
		if off > 0.2 {
			if n > other_n {
				other, other_n = r, n
			}
			continue
		}
		score := f32(n) - off * 100
		if gain != 1 {
			score -= 0.5
		}
		if score > best {
			best, b.record, b.gain = score, r, gain
		}
	}
	if b.record < 0 {
		// Its colours are the game's own then, as they change (a floor that
		// glows): only where they lie comes from the art (gain below 0,
		// map_tinted in shaders/hi_draw.glsl).
		if other < 0 || other_n < TINTED_LEAST {
			return
		}
		b.record, b.gain = other, -1
	}
	r := &maps.records[b.record]
	b.valid = {}
	for t in 0 ..< TILES {
		if p.tiles[t] == r.tiles[t] {
			b.valid[t >> 5] |= 1 << u32(t & 31)
		}
	}
}

// How light each channel of a palette is to another's, and how far it is from
// it so lit (mean of the channels' differences to the brightness).
@(private = "file")
clut_gain :: proc(now, own: []u16) -> (gain: [3]f32, off: f32) {
	a, b: [3]f32
	same := true
	for c, i in now {
		d := own[i]
		same &&= c == d
		for k in 0 ..< 3 {
			a[k] += f32(c >> u32(5 * k) & 31)
			b[k] += f32(d >> u32(5 * k) & 31)
		}
	}
	if same {
		return 1, 0
	}
	for k in 0 ..< 3 {
		gain[k] = b[k] > 0 ? a[k] / b[k] : 1
	}
	sum := f32(1)
	for c, i in now {
		d := own[i]
		for k in 0 ..< 3 {
			x, y := f32(c >> u32(5 * k) & 31), f32(d >> u32(5 * k) & 31)
			off += abs(x - min(y * gain[k], 31))
			sum += max(x, 1)
		}
	}
	return gain, off / sum
}

@(private = "file")
page_hash :: proc(page, wide: i32, tiles: ^[TILES]u32) #no_bounds_check {
	x0, y0 := (page & 15) * 64, (page >> 4) * 256
	for t in 0 ..< TILES {
		h := u32(2166136261) ~ u32(16 - wide)
		some: u16
		for y in 0 ..< i32(32) {
			row := vram[(y0 + i32(t >> 3) * 32 + y) * VRAM_W:][:VRAM_W]
			for x in 0 ..< wide {
				v := row[(x0 + i32(t & 7) * wide + x) & (VRAM_W - 1)]
				some |= v
				h = (h ~ u32(v)) * 16777619
			}
		}
		tiles[t] = some == 0 ? 0 : h
	}
}

@(private = "file")
slot_find :: proc(b: ^Bind) -> i32 {
	now := cpu.vblanks()
	old: ^Slot
	for &s, i in maps.slots {
		if s.record == b.record && s.state != .Free {
			s.used = now
			if sync.atomic_load(&s.state) != .Ready {
				return 0
			}
			if s.since == 0 {
				s.since = now
				s.dead, s.seen, s.drops = {}, {}, {}
			}
			// Tiles that are not what they were stay the game's.
			head := Tex_Head{holes = maps.records[s.record].holes}
			for k in 0 ..< 2 {
				gone := s.seen[k] &~ b.valid[k]
				s.seen[k] = b.valid[k]
				for t := 0; gone != 0; t += 1 {
					if gone & 1 != 0 {
						d := &s.drops[k * 32 + t]
						d^ = min(d^ + 1, 200)
						if d^ == DROPS {
							s.dead[k] |= 1 << u32(t)
						}
					}
					gone >>= 1
				}
				head.valid[k] = b.valid[k] &~ s.dead[k]
			}
			head.gain = {b.gain[0], b.gain[1], b.gain[2], min(f32(now - s.since + 1) / COME_IN, 1)}
			vk_tex_head(i, head)
			return i32(i) + 1
		}
		if s.state == .Free || s.state == .Ready && now - s.used > SLOT_KEPT {
			if old == nil || old.state != .Free && (s.state == .Free || s.used < old.used) {
				old = &s
			}
		}
	}
	if old == nil {
		return 0
	}
	if !maps.started {
		maps.started = true
		for _ in 0 ..< WORKERS {
			thread.create_and_start(tex_worker, self_cleanup = true)
		}
	}
	sync.lock(&maps.lock)
	old.record, old.used, old.since, old.state = b.record, now, 0, .Asked
	sync.unlock(&maps.lock)
	sync.signal(&maps.wake)
	return 0
}

// A page unpacked and waiting for the device: its slot and words, which are
// given back with tex_taken.
@(private)
tex_waiting :: proc() -> (slot: int, px: []u32) {
	for &s, i in maps.slots {
		if sync.atomic_load(&s.state) == .Unpacked {
			return i, s.px
		}
	}
	return -1, nil
}

@(private)
tex_taken :: proc(slot: int) {
	s := &maps.slots[slot]
	delete(s.px)
	s.px = nil
	sync.atomic_store(&s.state, .Ready)
}

@(private = "file")
tex_worker :: proc() {
	for {
		mine: ^Slot
		sync.lock(&maps.lock)
		for mine == nil {
			for &s in maps.slots {
				if s.state == .Asked {
					mine = &s
					break
				}
			}
			if mine == nil {
				sync.wait(&maps.wake, &maps.lock)
			}
		}
		mine.state = .Busy
		r := maps.records[mine.record]
		sync.unlock(&maps.lock)
		data := make([]u8, r.size)
		im: ^image.Image
		err: image.Error = .Unable_To_Read_File
		if tex_read(maps.at + i64(r.offset), data) {
			im, err = jpeg.load_from_bytes(data)
		}
		delete(data)
		px := make([]u32, TEX_WORDS)
		if err == nil && im.width == SIDE && im.height == SIDE && im.channels == 3 && im.depth == 8 {
			for &p, i in px[:SIDE * SIDE] {
				c := im.pixels.buf[i * 3:][:3]
				p = u32(c[0]) << 16 | u32(c[1]) << 8 | u32(c[2])
			}
			half(px, px[SIDE * SIDE:], SIDE)
			half(px[SIDE * SIDE:], px[SIDE * SIDE + SIDE * SIDE / 4:], SIDE / 2)
		} else {
			fmt.eprintln("maps: a page cannot be read", err)
		}
		if im != nil {
			image.destroy(im)
		}
		mine.px = px
		sync.atomic_store(&mine.state, .Unpacked)
		free_all(context.temp_allocator)
	}
}

// Each pixel of `to` the mean of four of the side x side picture `from`.
@(private = "file")
half :: proc(from, to: []u32, side: int) #no_bounds_check {
	h := side / 2
	for y in 0 ..< h {
		a, b := from[y * 2 * side:], from[(y * 2 + 1) * side:]
		for x in 0 ..< h {
			rb, g: u32
			for c in ([4]u32{a[x * 2], a[x * 2 + 1], b[x * 2], b[x * 2 + 1]}) {
				rb += c & 0xff00ff
				g += c & 0xff00
			}
			to[y * h + x] = (rb + 0x20002) >> 2 & 0xff00ff | (g + 0x200) >> 2 & 0xff00
		}
	}
}

// A tool's build: writes every page and palette drawn from that the pack has
// not, for the pack to be made from.
TEX_DUMP :: #config(TEX_DUMP, false)

when TEX_DUMP {
	@(private = "file")
	Dump_Key :: struct {
		tp, page, cx, cy: i32,
		gen, clut_gen:    u32,
	}
	@(private = "file")
	dumped: map[Dump_Key]bool
	@(private = "file")
	dumped_art: map[u64]bool

	@(private = "file")
	tex_dump :: proc(m: ^Prim_Mode) {
		if gpu.tp > 1 {
			return
		}
		page, tp := hd_page(gpu.tex_x, gpu.tex_y), i32(gpu.tp)
		k := Dump_Key{tp, page, m.clut_x, m.clut_y, hd.gen[page] + (tp == 1 ? hd.gen[page & 16 | (page + 1) & 15] : 0), hd.gen[hd_page(m.clut_x, m.clut_y)]}
		if k in dumped {
			return
		}
		dumped[k] = true
		wide := i32(tp == 1 ? 128 : 64)
		out := make([]u16, 256 * wide + 256, context.temp_allocator)
		h := u64(14695981039346656037)
		for y in 0 ..< i32(256) {
			for x in 0 ..< wide {
				w := vram[(gpu.tex_y + y) * VRAM_W + (gpu.tex_x + x) & (VRAM_W - 1)]
				out[y * wide + x] = w
				h = (h ~ u64(w)) * 1099511628211
			}
		}
		for x in 0 ..< i32(tp == 1 ? 256 : 16) {
			w := vram[m.clut_y * VRAM_W + (m.clut_x + x) & (VRAM_W - 1)]
			out[256 * wide + x] = w
			h = (h ~ u64(w)) * 1099511628211
		}
		if h in dumped_art {
			return
		}
		dumped_art[h] = true
		dir := os.get_env("BOF4_DEBUG_DIR", context.temp_allocator)
		tw := gpu.tw_mask_x | gpu.tw_mask_y != 0 ? 1 : 0
		_ = os.write_entire_file(fmt.tprintf("%s/t%d_%d_%d_%d_%d_w%d_%d_%016x.tex", dir, tp, gpu.tex_x, gpu.tex_y, m.clut_x, m.clut_y, tw, cpu.vblanks(), h), slice.to_bytes(out))
	}
}
