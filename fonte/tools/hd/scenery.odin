// The world's textures: read off the disc by the recipe (scenery.rec: where
// each page's blocks and palette lie, no picture in it), taken through the
// network, corrected so that shrunk again they give the original, and packed
// as hd/mapas.N (psx/render/tex_hd.odin reads them).
package hd_maker

import "base:runtime"
import "core:fmt"
import "core:math"
import "core:math/rand"
import "core:os"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import stbi "vendor:stb/image"

SIDE :: 256
BIG :: 1024
QUALITY :: 82
PIECE :: 24_000_000

Kind :: enum u8 {
	Deep, // 8-bit texels
	Paper, // the world map's parchment
	No_Leaves,
	Long, // a palette of 256
	Inline, // the palette is in the recipe: the game makes it as it runs
}

Block :: struct #packed {
	file, entry, block: u16,
}

Page :: struct {
	kind:   bit_set[Kind;u8],
	blocks: [32]Block,
	n:      int,
	clut:   [256]u16,
}

Record :: struct #packed {
	tiles:        [64]u32,
	clut:         [256]u16,
	holes:        [2]u32,
	offset, size: u32,
}

Entry :: struct {
	size, at: int,
}

Disc_File :: struct {
	name:    string,
	data:    []u8,
	entries: []Entry,
}

Cutter :: struct {
	d:   []u8,
	bad: bool,
}

take :: proc(c: ^Cutter, $T: typeid) -> (v: T) {
	if len(c.d) < size_of(T) {
		c.bad = true
		return
	}
	v = (cast(^T)raw_data(c.d))^
	c.d = c.d[size_of(T):]
	return
}

take_bytes :: proc(c: ^Cutter, n: int) -> []u8 {
	if n < 0 || len(c.d) < n {
		c.bad = true
		return nil
	}
	b := c.d[:n]
	c.d = c.d[n:]
	return b
}

// A file of the disc and its table of entries, or none.
disc_file :: proc(dir, name: string) -> (f: Disc_File) {
	f.name = name
	path, _ := strings.replace_all(name, "\\", "/", context.temp_allocator)
	data, err := os.read_entire_file(fmt.tprintf("%s/%s", dir, path), context.allocator)
	if err != nil || len(data) < 0x800 {return}
	f.data = data
	n := int((cast(^u32)raw_data(data))^)
	if n > 127 {return}
	f.entries = make([]Entry, n)
	at := 0x800
	for &e, i in f.entries {
		size := int((cast(^u32)&data[16 + 16 * i])^)
		if size < 0 || at + size > len(data) {break}
		e = {size, at}
		at += (size + 0x7ff) &~ 0x7ff
	}
	return
}

entry_bytes :: proc(files: []Disc_File, file, entry, at, n: int) -> []u8 {
	if file >= len(files) || entry >= len(files[file].entries) {return nil}
	e := files[file].entries[entry]
	if at < 0 || at + n > e.size {return nil}
	return files[file].data[e.at + at:][:n]
}

scenery_read :: proc(recipe, disc: string) -> (pages: []Page, files: []Disc_File, ok: bool) {
	data, err := os.read_entire_file(recipe, context.allocator)
	if err != nil {return}
	c := Cutter{d = data}
	if string(take_bytes(&c, 4)) != "HDRC" {return}
	files = make([]Disc_File, int(take(&c, u32)))
	pages = make([]Page, int(take(&c, u32)))
	for &f in files {f = disc_file(disc, string(take_bytes(&c, int(take(&c, u8)))))}
	for &p in pages {
		p.kind = transmute(bit_set[Kind;u8])take(&c, u8)
		p.n = 32 if .Deep in p.kind else 16
		for &b in p.blocks[:p.n] {b = take(&c, Block)}
		words := 256 if .Long in p.kind else 16
		pal: []u8
		if .Inline in p.kind {
			pal = take_bytes(&c, words * 2)
		} else {
			file, entry, at := take(&c, u16), take(&c, u16), take(&c, u32)
			pal = entry_bytes(files, int(file), int(entry), int(at), words * 2)
		}
		copy(slice.to_bytes(p.clut[:]), pal)
	}
	return pages, files, !c.bad
}

// A page's texels: 8 bits each, whatever they are on the disc.
page_texels :: proc(p: ^Page, files: []Disc_File, px: ^[SIDE * SIDE]u8) {
	deep := .Deep in p.kind
	per := 64 if deep else 128 // texels across a block of 64 bytes
	for b, i in p.blocks[:p.n] {
		if b.file == 0xffff {continue}
		d := entry_bytes(files, int(b.file), int(b.entry), int(b.block) * 2048, 2048)
		if d == nil {continue}
		x0, y0 := i % (SIDE / per) * per, i / (SIDE / per) * 32
		for y in 0 ..< 32 {
			row := px[(y0 + y) * SIDE + x0:]
			for v, x in d[y * 64:][:64] {
				if deep {row[x] = v} else {row[2 * x], row[2 * x + 1] = v & 15, v >> 4}
			}
		}
	}
}

page_picture :: proc(p: ^Page, px: ^[SIDE * SIDE]u8) -> (a: Pic, solid: []bool, n: int) {
	a = pic(SIDE, SIDE, 3)
	solid = make([]bool, SIDE * SIDE)
	for v, i in px {
		w := p.clut[v]
		if w != 0 {
			solid[i] = true
			n += 1
		}
		a.p[3 * i], a.p[3 * i + 1], a.p[3 * i + 2] = f32(w & 31) / 31, f32(w >> 5 & 31) / 31, f32(w >> 10 & 31) / 31
	}
	bleed(a, solid)
	return
}

// ---------- where one drawing ends and another starts within a page

GRID :: 16
Seams :: struct {
	v, h: [15][16]bool, // by line and by the run of GRID along it
	any:  bool,
}

seams_find :: proc(o: Pic) -> (s: Seams) {
	N :: SIDE
	for way in 0 ..< 2 {
		mean :: proc(o: Pic, way, seg, i: int) -> f32 {
			sum: f32
			for t in seg * GRID ..< seg * GRID + GRID {
				a := (t * N + i) * 3 if way == 0 else (i * N + t) * 3
				b := (t * N + i + 1) * 3 if way == 0 else ((i + 1) * N + t) * 3
				for c in 0 ..< 3 {sum += abs(o.p[b + c] - o.p[a + c])}
			}
			return sum / (GRID * 3)
		}
		for line in 0 ..< 15 {
			at := (line + 1) * GRID - 1
			for seg in 0 ..< 16 {
				a, b, c := mean(o, way, seg, at), mean(o, way, seg, at - 1), mean(o, way, seg, at + 1)
				m := max(b, c)
				hard: bool
				if (line + 1) * GRID % 32 == 0 {
					hard = a > 1.2 * m + 0.003 || a > 1.8 * min(b, c) + 0.015
				} else {
					hard = a > 2 * m + 0.012 || a > 0.12 && a > 1.6 * m
				}
				if hard {
					s.any = true
					if way == 0 {s.v[line][seg] = true} else {s.h[line][seg] = true}
				}
			}
		}
	}
	return
}

// Indices with each side mirrored into itself at the lines, and where each
// texel went.
SPREAD :: 8
spread :: proc(hard: [15][16]bool) -> (r: [dynamic]int, at: [SIDE]int) {
	prev := 0
	for i in 0 ..= 15 {
		l := SIDE
		if i < 15 {
			row := hard[i]
			if !slice.contains(row[:], true) {continue}
			l = (i + 1) * GRID
		}
		for q in prev ..< l {
			at[q] = len(r)
			append(&r, q)
		}
		if l < SIDE {
			for q in 0 ..< SPREAD {append(&r, max(l - 1 - q, prev))}
			for q in 0 ..< SPREAD {append(&r, l + SPREAD - 1 - q)}
		}
		prev = l
	}
	return
}

seams_picture :: proc(o: Pic, s: Seams) -> Pic {
	ix, _ := spread(s.v)
	iy, _ := spread(s.h)
	defer {delete(ix); delete(iy)}
	a := pic(len(ix), len(iy), 3)
	for y, j in iy {
		for x, i in ix {copy(a.p[(j * a.w + i) * 3:][:3], o.p[(y * SIDE + x) * 3:][:3])}
	}
	return a
}

// The picture made with the lines apart, laid over along them. How much of
// it each point took.
seams_lay :: proc(o: Pic, s: Seams, apart: Pic) -> Pic {
	ix, ax := spread(s.v)
	iy, ay := spread(s.h)
	defer {delete(ix); delete(iy)}
	w := pic(BIG, BIG, 1)
	for i in 0 ..< 15 {
		near: [BIG]f32
		for &v, k in near {v = clamp01((3.5 - abs(f32(k) / 4 + 0.125 - f32((i + 1) * GRID))) / 2)}
		x0 := max((i + 1) * GRID * 4 - 16, 0)
		x1 := min((i + 1) * GRID * 4 + 16, BIG)
		for seg in 0 ..< 16 {
			if s.v[i][seg] {
				for y in seg * 64 ..< seg * 64 + 64 {
					for x in x0 ..< x1 {w.p[y * BIG + x] = max(w.p[y * BIG + x], near[x])}
				}
			}
			if s.h[i][seg] {
				for y in x0 ..< x1 {
					for x in seg * 64 ..< seg * 64 + 64 {w.p[y * BIG + x] = max(w.p[y * BIG + x], near[y])}
				}
			}
		}
	}
	for y in 0 ..< BIG {
		sy := ay[y / 4] * 4 + y % 4
		for x in 0 ..< BIG {
			k := w.p[y * BIG + x]
			if k == 0 {continue}
			sx := ax[x / 4] * 4 + x % 4
			for c in 0 ..< 3 {
				v := &o.p[(y * BIG + x) * 3 + c]
				v^ = v^ * (1 - k) + apart.p[(sy * apart.w + sx) * 3 + c] * k
			}
		}
	}
	return w
}

// ---------- the network's pictures made one with the original

// sharp: the strong network's, light: the faithful one's.
page_finish :: proc(orig: Pic, solid: []bool, kind: bit_set[Kind;u8], sharp, light, apart: Pic, s: Seams) -> Pic {
	context.allocator = context.temp_allocator
	if .Paper in kind {
		// the strong network makes planks of the parchment
		o := pic_copy(light)
		if s.any {seams_lay(o, s, apart)}
		d := shrink(o)
		for &v, i in d.p {v = orig.p[i] - v}
		r := resize(gauss(d, 2), BIG, BIG, .Linear)
		state := rand.create(7)
		gen := rand.default_random_generator(&state)
		g := pic(BIG, BIG, 1)
		for &v in g.p {v = f32(rand.norm_float64(gen))}
		fine := gauss(g, 1.1)
		k5, k1 := fiber(g)
		_ = k1
		for &v, i in o.p {v = clamp01(v + r.p[i] + (fine.p[i / 3] * 2.2 + k5.p[i / 3] * 3) * 0.012)}
		return o
	}
	// where the strong one smoothed the texture away, the faithful one comes in
	down := shrink(sharp)
	texture :: proc(a: Pic) -> Pic {
		l := luma(a)
		m := box(l, 3)
		for &v, i in m.p {v = abs(l.p[i] - v)}
		return box(m, 7)
	}
	act, keep := texture(orig), texture(down)
	w := pic(SIDE, SIDE, 1)
	for &v, i in w.p {v = clamp01(((act.p[i] - keep.p[i]) / (act.p[i] + 0.01) - 0.25) / 0.45)}
	W := resize(gauss(w, 2), BIG, BIG, .Linear)
	o := pic(BIG, BIG, 3)
	for &v, i in o.p {
		k := 0.7 * W.p[i / 3]
		v = sharp.p[i] * (1 - k) + light.p[i] * k
	}
	S: Pic
	if s.any {S = seams_lay(o, s, apart)}
	// shrunk, it has to give the original
	for _ in 0 ..< 2 {
		r := shrink(o)
		for &v, i in r.p {v = orig.p[i] - v}
		u := resize(r, BIG, BIG, .Cubic)
		for &v, i in o.p {
			q := u.p[i]
			if s.any {
				// beside a seam the correction does not cross it
				k := S.p[i / 3]
				if k > 0 {
					p := i / 3
					q = q * (1 - k) + r.p[(p / BIG / 4 * SIDE + p % BIG / 4) * 3 + i % 3] * k
				}
			}
			v += 0.75 * q
		}
	}
	for &v in o.p {v = clamp01(v)}
	if .No_Leaves not_in kind {leaves(o, orig, solid)}
	return o
}

// Long fibres: soft along, thin across.
@(private = "file")
fiber :: proc(g: Pic) -> (Pic, Pic) {
	kernel :: proc(s: f32) -> []f32 {
		n := int(math.round(s * 8 + 1)) | 1
		k := make([]f32, n)
		sum: f32
		for &v, i in k {
			d := f32(i - n / 2)
			v = math.exp(-d * d / (2 * s * s))
			sum += v
		}
		for &v in k {v /= sum}
		return k
	}
	kx := kernel(5)
	o := pic(g.w, g.h, 1)
	r := len(kx) / 2
	for y in 0 ..< g.h {
		for x in 0 ..< g.w {
			s: f32
			for f, i in kx {s += f * g.p[y * g.w + clamp(x + i - r, 0, g.w - 1)]}
			o.p[y * g.w + x] = s
		}
	}
	ky := kernel(1)
	r = len(ky) / 2
	p := pic(g.w, g.h, 1)
	for f, i in ky {
		for y in 0 ..< g.h {
			src := o.p[clamp(y + i - r, 0, g.h - 1) * g.w:][:g.w]
			for v, x in src {p.p[y * g.w + x] += f * v}
		}
	}
	return p, o
}

// A broken driver gives black squares or noise: shrunk, the colour of each
// 16 x 16 of the network's picture has to be about what went in.
sane :: proc(orig, big: Pic) -> bool {
	if big.w != orig.w * 4 || big.h != orig.h * 4 {return false}
	d := shrink(big)
	defer pic_free(d)
	off, all := 0, 0
	for by := 0; by < orig.h; by += 16 {
		for bx := 0; bx < orig.w; bx += 16 {
			m: [3]f32
			n: f32
			for y in by ..< min(by + 16, orig.h) {
				for x in bx ..< min(bx + 16, orig.w) {
					i := (y * orig.w + x) * 3
					for c in 0 ..< 3 {m[c] += d.p[i + c] - orig.p[i + c]}
					n += 1
				}
			}
			all += 1
			if max(abs(m[0]), abs(m[1]), abs(m[2])) > 0.18 * n {off += 1}
		}
	}
	return off * 20 <= all
}

jpeg_write :: proc(path: string, a: Pic, quality: int) -> bool {
	px := to_bytes(a)
	defer delete(px)
	b: [dynamic]u8
	defer delete(b)
	Out :: struct {
		b: ^[dynamic]u8,
	}
	o := Out{&b}
	put :: proc "c" (ctx: rawptr, data: rawptr, size: i32) {
		context = put_context
		append((cast(^Out)ctx).b, ..(cast([^]u8)data)[:size])
	}
	if stbi.write_jpg_to_func(put, &o, i32(a.w), i32(a.h), 3, raw_data(px), i32(quality)) == 0 {return false}
	tmp := fmt.tprintf("%s.tmp", path)
	if os.write_entire_file(tmp, b[:]) != nil {return false}
	return os.rename(tmp, path) == nil
}
put_context: runtime.Context

// The hashes of the page's 32 x 32 tiles, as the game takes them off VRAM.
page_tiles :: proc(p: ^Page, px: ^[SIDE * SIDE]u8) -> (t: [64]u32) {
	for &v, i in t {
		x0, y0 := i % 8 * 32, i / 8 * 32
		h: u32 = 2166136261 if .Deep in p.kind else 2166136261 ~ 8
		blank := true
		for y in y0 ..< y0 + 32 {
			q := px[y * SIDE + x0:][:32]
			if .Deep in p.kind {
				for x := 0; x < 32; x += 2 {
					w := u32(q[x]) | u32(q[x + 1]) << 8
					if w != 0 {blank = false}
					h = (h ~ w) * 16777619
				}
			} else {
				for x := 0; x < 32; x += 4 {
					w := u32(q[x]) | u32(q[x + 1]) << 4 | u32(q[x + 2]) << 8 | u32(q[x + 3]) << 12
					if w != 0 {blank = false}
					h = (h ~ w) * 16777619
				}
			}
		}
		v = 0 if blank else h
	}
	return
}

// ---------- all of it

each :: proc(n, threads: int, data: rawptr, work: proc(data: rawptr, i: int)) {
	Job :: struct {
		next, n: int,
		data:    rawptr,
		work:    proc(data: rawptr, i: int),
	}
	job := Job{0, n, data, work}
	list := make([]^thread.Thread, min(threads, n))
	defer delete(list)
	for &t in list {
		t = thread.create_and_start_with_poly_data(&job, proc(j: ^Job) {
				for {
					i := sync.atomic_add(&j.next, 1)
					if i >= j.n {break}
					j.work(j.data, i)
					free_all(context.temp_allocator)
				}
			})
	}
	for t in list {thread.destroy(t)}
}

Batch :: struct {
	m:     ^Maker,
	pages: []Page,
	files: []Disc_File,
	ids:   []int,
	light: bool,
	made:  int,
	lost:  int,
}

scenery_make :: proc(m: ^Maker, recipe: string) -> bool {
	pages, files, ok := scenery_read(recipe, m.disc)
	if !ok {return fail("the recipe %s does not read", recipe)}
	found := 0
	for f in files {if f.data != nil {found += 1}}
	if found < len(files) {fmt.printfln("NOTE %d of %d files are not on the disc", len(files) - found, len(files))}
	jpg := fmt.aprintf("%s/scenery", m.work)
	os.make_directory_all(jpg)
	todo: [dynamic]int
	for _, i in pages {
		if !os.exists(fmt.tprintf("%s/%04d.jpg", jpg, i)) && !os.exists(fmt.tprintf("%s/%04d.none", jpg, i)) {append(&todo, i)}
	}
	total := len(pages)
	if m.limit > 0 {
		total = min(m.limit, len(todo)) + len(pages) - len(todo)
		resize_dynamic_array(&todo, min(m.limit, len(todo)))
	}
	done := total - len(todo)
	progress(m, "scenery", done, total)
	n := 12 // the first tells how fast the card is
	for at := 0; at < len(todo); {
		ids := todo[at:min(at + n, len(todo))]
		b := Batch{m, pages, files, ids, m.light, 0, 0}
		start := time.tick_now()
		network_clean(m)
		each(len(ids), m.threads, &b, proc(data: rawptr, i: int) {page_out(cast(^Batch)data, i)})
		if !network(m, "in", "light", LIGHT) {return false}
		if !m.light && !network(m, "strong", "sharp", STRONG) {
			fmt.println("NOTE the strong network failed: the light one alone")
			m.light = true
			b.light = true
		}
		each(len(ids), m.threads, &b, proc(data: rawptr, i: int) {page_in(cast(^Batch)data, i)})
		if b.made == 0 && b.lost > 0 {return fail("the graphics card gave no usable picture")}
		done += len(ids)
		at += len(ids)
		progress(m, "scenery", done, total)
		took := time.duration_seconds(time.tick_since(start)) / f64(len(ids))
		if n == 12 {
			fmt.printfln("NOTE %.2f s a page", took)
			if !m.light && !m.strong && took * f64(len(todo)) > 90 * 60 {
				fmt.println("NOTE a slow card: the light network from here on")
				m.light = true
			}
		}
		n = clamp(int(40 / max(took, 0.05)), 8, 64)
	}
	network_clean(m)
	return scenery_pack(m, pages, files, jpg)
}

@(private = "file")
page_out :: proc(b: ^Batch, i: int) {
	id := b.ids[i]
	p := &b.pages[id]
	px := new([SIDE * SIDE]u8, context.temp_allocator)
	page_texels(p, b.files, px)
	a, solid, n := page_picture(p, px)
	defer {pic_free(a); delete(solid)}
	if n == 0 {
		_ = os.write_entire_file(fmt.tprintf("%s/scenery/%04d.none", b.m.work, id), []u8{})
		return
	}
	png_write(fmt.tprintf("%s/in/%04d.png", b.m.work, id), a)
	if !b.light && .Paper not_in p.kind {png_write(fmt.tprintf("%s/strong/%04d.png", b.m.work, id), a)}
	if s := seams_find(a); s.any {
		q := seams_picture(a, s)
		defer pic_free(q)
		png_write(fmt.tprintf("%s/in/%04d_s.png", b.m.work, id), q)
	}
}

@(private = "file")
page_in :: proc(b: ^Batch, i: int) {
	id := b.ids[i]
	p := &b.pages[id]
	px := new([SIDE * SIDE]u8, context.temp_allocator)
	page_texels(p, b.files, px)
	a, solid, n := page_picture(p, px)
	defer {pic_free(a); delete(solid)}
	if n == 0 {return}
	light, ok := png_read(fmt.tprintf("%s/light/%04d.png", b.m.work, id))
	defer pic_free(light)
	if !ok || !sane(a, light) {
		sync.atomic_add(&b.lost, 1)
		return
	}
	sharp := light
	own: Pic
	defer pic_free(own)
	if !b.light && .Paper not_in p.kind {
		own, ok = png_read(fmt.tprintf("%s/sharp/%04d.png", b.m.work, id))
		if ok && sane(a, own) {sharp = own}
	}
	s := seams_find(a)
	apart: Pic
	defer pic_free(apart)
	if s.any {
		apart, ok = png_read(fmt.tprintf("%s/light/%04d_s.png", b.m.work, id))
		q := seams_picture(a, s)
		defer pic_free(q)
		if !ok || apart.w != q.w * 4 || apart.h != q.h * 4 {s = {}}
	}
	o := page_finish(a, solid, p.kind, sharp, light, apart, s)
	if jpeg_write(fmt.tprintf("%s/scenery/%04d.jpg", b.m.work, id), o, QUALITY) {sync.atomic_add(&b.made, 1)}
}

scenery_pack :: proc(m: ^Maker, pages: []Page, files: []Disc_File, jpg: string) -> bool {
	recs: [dynamic]Record
	names: [dynamic]string
	at := 0
	for &p, i in pages {
		path := fmt.aprintf("%s/%04d.jpg", jpg, i)
		info, err := os.stat(path, context.temp_allocator)
		if err != nil || info.size == 0 {continue}
		px := new([SIDE * SIDE]u8, context.temp_allocator)
		page_texels(&p, files, px)
		r := Record {
			tiles  = page_tiles(&p, px),
			clut   = p.clut,
			offset = u32(at),
			size   = u32(info.size),
		}
		for v, k in px {
			if p.clut[v] == 0 {
				t := k / SIDE / 32 * 8 + k % SIDE / 32
				r.holes[t / 32] |= 1 << u32(t % 32)
			}
		}
		at += int(info.size)
		append(&recs, r)
		append(&names, path)
		free_all(context.temp_allocator)
	}
	w := Pieces{m = m, name = "mapas"}
	pieces_put(&w, transmute([]u8)string("TEXP"))
	n := u32(len(recs))
	pieces_put(&w, slice.bytes_from_ptr(&n, 4))
	pieces_put(&w, slice.to_bytes(recs[:]))
	for path in names {
		d, err := os.read_entire_file(path, context.allocator)
		if err != nil {return fail("%s does not read", path)}
		pieces_put(&w, d)
		delete(d)
	}
	fmt.printfln("NOTE %d pages, %d MB", len(recs), (at + len(recs) * size_of(Record)) / 1_000_000)
	return pieces_end(&w)
}
