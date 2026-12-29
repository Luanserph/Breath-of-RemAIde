// The menu's portraits, the faces of the dialogues, the camp's backdrop and
// the world map's ornaments: read off the disc by the recipe (portraits.rec),
// taken through the light network and packed as hd/retratos.hd
// (psx/render/hd.odin reads it, after the packs drawn by hand).
package hd_maker

import "core:bytes"
import "core:fmt"
import "core:hash"
import "core:math"
import "core:os"
import "core:slice"

@(private = "file")
Source :: struct #packed {
	file, entry, px, py: u16,
	depth:               u8,
	u, v, w, h:          i16,
	long:                b8,
	pal_file, pal_entry: u16,
	pal_at:              u32,
}

// The pack's own record (hd.odin's), 54 bytes.
@(private = "file")
Mark :: struct #packed {
	x, y, depth:      u16,
	flags, ink, halo: u8,
	yo:               u8,
	u, v, w, h:       i16,
	cx, cy:           i16,
	hash, at:         u32,
	sw, sh:           u16,
	ox, oy, scale:    f32,
	adv:              f32,
	under:            i32,
}

@(private = "file")
Way_ :: enum u8 {
	Portrait, // eight times, a round clean edge
	Face, // four times
	Small, // out of the large one, where it was measured to lie
	Backdrop,
	Scene, // a piece the backdrop stands in for
	Ornament,
	Arrow,
}

@(private = "file")
Item :: struct {
	way:    Way_,
	source: int,
	mark:   Mark,
	flip:   bool,
	m:      [4]f32,
	pages:  []u16,
	blocks: [][3]u8,
}

@(private = "file")
Cut :: struct {
	rgb:   Pic, // bled
	alpha: Pic,
	stp:   Pic, // see-through texels
	any_stp: bool,
}

// A rectangle of a page, off the entry that is loaded there.
@(private = "file")
cut :: proc(files: []Disc_File, s: Source) -> (c: Cut, ok: bool) {
	if int(s.file) >= len(files) || int(s.entry) >= len(files[s.file].entries) {return}
	f := files[s.file]
	head := f.data[16 + 16 * int(s.entry):][:16]
	to := (cast(^u32)&head[4])^
	x0, y0, across := int(to >> 24) * 32, int(to >> 16 & 255) * 32, int(to >> 8 & 255)
	size := f.entries[s.entry].size
	texel :: proc(d: []u8, size: int, s: Source, x0, y0, across, x, y: int) -> u8 {
		wx := int(s.px) + (x / 4 if s.depth == 0 else x / 2)
		wy := int(s.py) + y
		bx, by := (wx - x0) / 32, (wy - y0) / 32
		if wx < x0 || wy < y0 || bx >= max(across, 1) {return 0}
		at := (by * max(across, 1) + bx) * 2048 + ((wy - y0) % 32 * 32 + (wx - x0) % 32) * 2
		if at + 2 > size {return 0}
		if s.depth == 0 {return d[at + x % 4 / 2] >> uint(x % 2 * 4) & 15}
		return d[at + x % 2]
	}
	words := 256 if s.long else 16
	pal := entry_bytes(files, int(s.pal_file), int(s.pal_entry), int(s.pal_at), words * 2)
	if pal == nil {return}
	clut := slice.reinterpret([]u16, pal)
	w, h := int(s.w), int(s.h)
	c.rgb, c.alpha, c.stp = pic(w, h, 3), pic(w, h, 1), pic(w, h, 1)
	solid := make([]bool, w * h, context.temp_allocator)
	d := f.data[f.entries[s.entry].at:]
	for y in 0 ..< h {
		for x in 0 ..< w {
			i := y * w + x
			v := clut[int(texel(d, size, s, x0, y0, across, int(s.u) + x, int(s.v) + y)) % words]
			c.rgb.p[3 * i], c.rgb.p[3 * i + 1], c.rgb.p[3 * i + 2] = f32(v & 31) / 31, f32(v >> 5 & 31) / 31, f32(v >> 10 & 31) / 31
			if v != 0 {
				c.alpha.p[i] = 1
				solid[i] = true
			}
			if v & 0x8000 != 0 {
				c.stp.p[i] = 1
				c.any_stp = true
			}
		}
	}
	return c, true
}

@(private = "file")
Set :: struct {
	m:       ^Maker,
	files:   []Disc_File,
	sources: []Source,
	cuts:    []Cut,
	items:   []Item,
	big:     []Pic, // the network's, by source
	back:    Pic, // the backdrop's
	asks:    [dynamic]Ask,
	bad:     int,
}

// A picture to be made four times larger, and where it goes.
@(private = "file")
Ask :: struct {
	from: Pic,
	to:   ^Pic,
}

// Small pictures of many sizes sent on their own came back black or as noise
// from a real card (an RTX 5070) that did the movie's frames right: they go
// in sheets of a frame's size, each with a border of its own.
@(private = "file")
SHEET_W :: 320
@(private = "file")
SHEET_H :: 240
@(private = "file")
BORDER :: 10

@(private = "file")
part :: proc(a: Pic, x, y, w, h: int) -> Pic {
	o := pic(w, h, 3)
	for j in 0 ..< h {copy(o.p[j * w * 3:][:w * 3], a.p[((y + j) * a.w + x) * 3:][:w * 3])}
	return o
}

// Every piece looked at when it is back; what is wrong goes again, one sheet
// at a time, then through the other network, and is only smoothed at last.
@(private = "file")
asks_answer :: proc(m: ^Maker, asks: []Ask) -> bool {
	Spot :: struct {
		ask, sheet, x, y: int,
	}
	todo := make([dynamic]int)
	for a, i in asks {if a.from.p != nil {append(&todo, i)}}
	// tall ones first, for the shelves
	for i in 1 ..< len(todo) {
		for k := i; k > 0 && asks[todo[k]].from.h > asks[todo[k - 1]].from.h; k -= 1 {slice.swap(todo[:], k, k - 1)}
	}
	for try in 0 ..< 3 {
		if len(todo) == 0 {break}
		network_clean(m)
		spots: [dynamic]Spot
		sheets: [dynamic]Pic
		x, y, high := 0, 0, SHEET_H
		for id in todo {
			a := asks[id].from
			whole := a.w == SHEET_W && a.h == SHEET_H
			b := 0 if whole else BORDER
			w, h := a.w + 2 * b, a.h + 2 * b
			if x + w > SHEET_W {
				x = 0
				y += high
				high = 0
			}
			if len(sheets) == 0 || y + h > SHEET_H {
				s := pic(SHEET_W, SHEET_H, 3)
				for &v in s.p {v = 0.5}
				append(&sheets, s)
				x, y, high = 0, 0, 0
			}
			s := sheets[len(sheets) - 1]
			for j in 0 ..< h {
				for i in 0 ..< w {
					// its own texels turned over past the edge
					u, v := abs(i - b), abs(j - b)
					if u >= a.w {u = 2 * a.w - 2 - u}
					if v >= a.h {v = 2 * a.h - 2 - v}
					u, v = clamp(u, 0, a.w - 1), clamp(v, 0, a.h - 1)
					copy(s.p[((y + j) * SHEET_W + x + i) * 3:][:3], a.p[(v * a.w + u) * 3:][:3])
				}
			}
			append(&spots, Spot{id, len(sheets) - 1, x + b, y + b})
			x += w
			high = max(high, h)
		}
		to := "light" if try < 2 else "sharp"
		for s, i in sheets {
			png_write(fmt.tprintf("%s/in/%04d.png", m.work, i), s)
			if try == 1 {
				// one at a time
				if !network(m, "in", to, LIGHT) {return false}
				os.remove(fmt.tprintf("%s/in/%04d.png", m.work, i))
			}
		}
		if try != 1 && !network(m, "in", to, LIGHT if try == 0 else STRONG) {return false}
		clear(&todo)
		big := make([]Pic, len(sheets))
		for &b, i in big {b, _ = png_read(fmt.tprintf("%s/%s/%04d.png", m.work, to, i))}
		for q in spots {
			a, b := asks[q.ask].from, big[q.sheet]
			if b.w == SHEET_W * 4 && b.h == SHEET_H * 4 {
				o := part(b, q.x * 4, q.y * 4, a.w * 4, a.h * 4)
				if piece_sane(a, o) {
					asks[q.ask].to^ = o
					continue
				}
				pic_free(o)
			}
			append(&todo, q.ask)
		}
		for s in sheets {pic_free(s)}
		for b in big {pic_free(b)}
		if len(todo) > 0 {fmt.printfln("NOTE %d pieces came back wrong at try %d", len(todo), try + 1)}
	}
	for id in todo {asks[id].to^ = resize(asks[id].from, asks[id].from.w * 4, asks[id].from.h * 4, .Cubic)}
	return true
}

// Small pieces ask for more than a page's test: each texel's colour about
// what went in, on the whole, and no noise between neighbours.
@(private = "file")
piece_sane :: proc(a, big: Pic) -> bool {
	if !sane(a, big) {return false}
	d := shrink(big)
	defer pic_free(d)
	off, grain, own: f32
	for v, i in d.p {off += abs(v - a.p[i])}
	n: f32
	for y in 0 ..< big.h {
		for x in 1 ..< big.w {
			i := (y * big.w + x) * 3
			grain += abs(big.p[i] - big.p[i - 3])
			n += 1
		}
	}
	k: f32
	for y in 0 ..< a.h {
		for x in 1 ..< a.w {
			i := (y * a.w + x) * 3
			own += abs(a.p[i] - a.p[i - 3])
			k += 1
		}
	}
	return off / f32(len(d.p)) < 0.06 && grain / max(n, 1) < own / max(k, 1) * 0.8 + 0.02
}

portraits_make :: proc(m: ^Maker, recipe: string) -> bool {
	data, err := os.read_entire_file(recipe, context.allocator)
	if err != nil {return fail("the recipe %s does not read", recipe)}
	c := Cutter{d = data}
	if string(take_bytes(&c, 4)) != "HDRP" {return fail("the recipe %s is not one", recipe)}
	s := Set {
		m = m,
	}
	s.files = make([]Disc_File, int(take(&c, u32)))
	s.sources = make([]Source, int(take(&c, u32)))
	s.items = make([]Item, int(take(&c, u32)))
	take(&c, u32)
	for &f in s.files {f = disc_file(m.disc, string(take_bytes(&c, int(take(&c, u8)))))}
	for &q in s.sources {q = take(&c, Source)}
	for &it in s.items {
		it.way = Way_(take(&c, u8))
		it.source = int(take(&c, u16))
		it.mark = take(&c, Mark)
		#partial switch it.way {
		case .Small:
			it.flip = take(&c, u8) != 0
			it.m = take(&c, [4]f32)
		case .Backdrop:
			it.pages = make([]u16, int(take(&c, u8)))
			for &p in it.pages {p = take(&c, u16)}
			it.blocks = slice.reinterpret([][3]u8, take_bytes(&c, 40 * 30 * 3))
		}
	}
	if c.bad {return fail("the recipe %s is cut short", recipe)}
	progress(m, "portraits", 0, len(s.items))
	s.cuts = make([]Cut, len(s.sources))
	s.big = make([]Pic, len(s.sources))
	network_clean(m)
	used := make([]bool, len(s.sources))
	for it in s.items {if it.way != .Backdrop && it.way != .Scene {used[it.source] = true}}
	for q, i in s.sources {
		ok: bool
		if s.cuts[i], ok = cut(s.files, q); !ok {continue}
		if !used[i] {continue}
		a := s.cuts[i]
		solid := make([]bool, len(a.alpha.p), context.temp_allocator)
		// a shadow's texels are clear for the drawing's sake
		for &v, k in solid {v = a.alpha.p[k] > 0 && a.stp.p[k] == 0}
		bleed(a.rgb, solid)
		append(&s.asks, Ask{a.rgb, &s.big[i]})
		free_all(context.temp_allocator)
	}
	half: [2]Pic
	back: Pic
	for it in s.items {
		if it.way != .Backdrop {continue}
		if back = backdrop_picture(&s, it); back.p == nil {continue}
		// wider than a sheet: two, over one another in the middle
		for &h, i in half {append(&s.asks, Ask{part(back, i * (back.w - SHEET_W), 0, SHEET_W, SHEET_H), &h})}
	}
	if !asks_answer(m, s.asks[:]) {return false}
	if back.p != nil {
		s.back = pic(back.w * 4, back.h * 4, 3)
		off := (back.w - SHEET_W) * 4
		for y in 0 ..< s.back.h {
			for x in 0 ..< s.back.w {
				from := half[0].p[(y * SHEET_W * 4 + x) * 3:] if x < s.back.w / 2 else half[1].p[(y * SHEET_W * 4 + x - off) * 3:]
				copy(s.back.p[(y * s.back.w + x) * 3:][:3], from[:3])
			}
		}
	}

	marks: [dynamic]Mark
	art: [dynamic]u32
	shared: map[u64][3]u32
	under := make([]i32, len(s.items))
	for it, n in s.items {
		k := it.mark
		under[n] = -1
		if it.way == .Scene {
			if under[k.under] < 0 {continue}
			k.under = under[k.under]
			append(&marks, k)
			continue
		}
		if it.way == .Backdrop {
			if s.back.p == nil {continue}
		} else if s.big[it.source].p == nil || s.cuts[it.source].rgb.p == nil {
			s.bad += 1
			continue
		}
		// what the game will ask for: the texels' and the palette's hash
		if it.way != .Backdrop {if h, ok := mark_hash(&s, it); ok {k.hash = h}}
		key: u64
		if it.way == .Face {
			a := s.cuts[it.source]
			key = hash.fnv64a(slice.to_bytes(a.rgb.p)) ~ hash.fnv64a(slice.to_bytes(a.alpha.p)) * 3
			if q, ok := shared[key]; ok {
				k.at, k.sw, k.sh = q[0], u16(q[1]), u16(q[2])
				append(&marks, k)
				continue
			}
		}
		rgb, alpha := item_draw(&s, it)
		k.at, k.sw, k.sh = u32(len(art)), u16(rgb.w), u16(rgb.h)
		for i in 0 ..< rgb.w * rgb.h {
			a := clamp01(alpha.p[i] if alpha.p != nil else 1)
			v := u32(a * 255 + 0.5) << 24
			for c in 0 ..< 3 {v |= u32(clamp01(rgb.p[3 * i + c]) * a * 255 + 0.5) << uint(16 - 8 * c)}
			append(&art, v)
		}
		if key != 0 {shared[key] = {k.at, u32(k.sw), u32(k.sh)}}
		under[n] = i32(len(marks))
		append(&marks, k)
		free_all(context.temp_allocator)
	}
	network_clean(m)
	progress(m, "portraits", len(s.items), len(s.items))
	fmt.printfln("NOTE %d of %d pieces", len(marks), len(s.items))
	if len(marks) < len(s.items) / 2 {return fail("the portraits did not come out")}
	raw: bytes.Buffer
	head := [4]u32{0x31504448, u32(len(marks)), u32(len(art)), transmute(u32)f32(3.4)}
	bytes.buffer_write(&raw, slice.to_bytes(head[:]))
	bytes.buffer_write(&raw, slice.to_bytes(marks[:]))
	bytes.buffer_write(&raw, slice.to_bytes(art[:]))
	path := fmt.aprintf("%s/retratos.hd", m.out)
	return zlib_stored(path, raw.buf[:])
}

// A zlib file with nothing pressed: the game reads it the same.
@(private = "file")
zlib_stored :: proc(path: string, d: []u8) -> bool {
	z: bytes.Buffer
	defer bytes.buffer_destroy(&z)
	bytes.buffer_grow(&z, len(d) + len(d) / 65535 * 5 + 16)
	bytes.buffer_write(&z, []u8{0x78, 1})
	for at := 0; at < len(d); at += 65535 {
		n := min(65535, len(d) - at)
		bytes.buffer_write(&z, []u8{1 if at + n == len(d) else 0, u8(n), u8(n >> 8), u8(~n), u8(~n >> 8)})
		bytes.buffer_write(&z, d[at:][:n])
	}
	a := hash.adler32(d)
	bytes.buffer_write(&z, []u8{u8(a >> 24), u8(a >> 16), u8(a >> 8), u8(a)})
	tmp := fmt.tprintf("%s.new", path)
	if os.write_entire_file(tmp, z.buf[:]) != nil {return fail("no room for %s", path)}
	os.remove(path)
	if os.rename(tmp, path) != nil {return fail("%s cannot be written: is the game open?", path)}
	return true
}

@(private = "file")
mark_hash :: proc(s: ^Set, it: Item) -> (h: u32, ok: bool) {
	// The small faces' own texels are not the source's: the recipe's stands.
	if it.way == .Small {return}
	q := s.sources[it.source]
	f := s.files[q.file]
	head := f.data[16 + 16 * int(q.entry):][:16]
	to := (cast(^u32)&head[4])^
	x0, y0, across := int(to >> 24) * 32, int(to >> 16 & 255) * 32, max(int(to >> 8 & 255), 1)
	d := f.data[f.entries[q.entry].at:][:f.entries[q.entry].size]
	h = 2166136261
	for y in 0 ..< int(q.h) {
		for x in 0 ..< int(q.w) {
			u, v := int(q.u) + x, int(q.v) + y
			wx, wy := int(q.px) + (u / 4 if q.depth == 0 else u / 2), int(q.py) + v
			bx, by := (wx - x0) / 32, (wy - y0) / 32
			t: u8
			if wx >= x0 && wy >= y0 && bx < across {
				at := (by * across + bx) * 2048 + ((wy - y0) % 32 * 32 + (wx - x0) % 32) * 2
				if at + 2 <= len(d) {t = d[at + u % 4 / 2] >> uint(u % 2 * 4) & 15 if q.depth == 0 else d[at + u % 2]}
			}
			h = (h ~ u32(t)) * 16777619
		}
	}
	if it.mark.cx >= 0 {
		pal := entry_bytes(s.files, int(q.pal_file), int(q.pal_entry), int(q.pal_at), 512 if q.long else 32)
		for w in slice.reinterpret([]u16, pal) {h = (h ~ u32(w)) * 16777619}
	}
	return h, true
}

// A mask grown, its steps rounded and its edge made sharp again.
@(private = "file")
round_edge :: proc(a: Pic, k: int, sigma, hard: f32) -> Pic {
	context.allocator = context.temp_allocator
	P :: 2
	p := pic(a.w + 2 * P, a.h + 2 * P, 1)
	for y in 0 ..< a.h {copy(p.p[(y + P) * p.w + P:][:a.w], a.p[y * a.w:][:a.w])}
	u := gauss(resize(p, p.w * k, p.h * k, .Cubic), sigma)
	o := pic(a.w * k, a.h * k, 1)
	for y in 0 ..< o.h {
		for x in 0 ..< o.w {o.p[y * o.w + x] = clamp01((u.p[(y + P * k) * u.w + x + P * k] - 0.5) * hard + 0.5)}
	}
	return o
}

@(private = "file")
item_draw :: proc(s: ^Set, it: Item) -> (rgb, alpha: Pic) {
	context.allocator = context.temp_allocator
	if it.way == .Backdrop {
		o := s.back
		half := f32(o.w - 1) / 2
		for y in 0 ..< o.h {
			for x in 0 ..< o.w {
				d := abs(f32(x) / half - 1) * 214 / 160
				k := 1 - 0.45 * math.pow(clamp01((d - 1) / 0.34), 1.2)
				for c in 0 ..< 3 {o.p[(y * o.w + x) * 3 + c] = clamp01(o.p[(y * o.w + x) * 3 + c] * k * 1.06)}
			}
		}
		return o, {}
	}
	a, b := s.cuts[it.source], s.big[it.source]
	clear := slice.contains(a.alpha.p, 0)
	switch it.way {
	case .Portrait:
		return resize(b, b.w * 2, b.h * 2, .Cubic), round_edge(a.alpha, 8, 2.2, 5) if clear else {}
	case .Face:
		return b, round_edge(a.alpha, 4, 1.1, 3) if clear else {}
	case .Arrow:
		return b, round_edge(a.alpha, 4, 1.2, 2.4)
	case .Small:
		o := pic(192, 192, 3)
		for y in 0 ..< 192 {
			for x in 0 ..< 192 {
				u, v := it.m[0] * f32(x) + it.m[1], it.m[2] * f32(y) + it.m[3]
				if it.flip {u = f32(b.w - 1) - u}
				i, j := int(math.floor(u)), int(math.floor(v))
				fx, fy := u - f32(i), v - f32(j)
				for c in 0 ..< 3 {
					at :: #force_inline proc(b: Pic, x, y, c: int) -> f32 {return b.p[(clamp(y, 0, b.h - 1) * b.w + clamp(x, 0, b.w - 1)) * 3 + c]}
					t := at(b, i, j, c) * (1 - fx) + at(b, i + 1, j, c) * fx
					l := at(b, i, j + 1, c) * (1 - fx) + at(b, i + 1, j + 1, c) * fx
					o.p[(y * 192 + x) * 3 + c] = t * (1 - fy) + l * fy
				}
			}
		}
		return o, {}
	case .Ornament:
		o := pic_copy(b)
		for _ in 0 ..< 2 {
			d := shrink(o)
			for &v, i in d.p {v = a.rgb.p[i] - v}
			u := resize(d, o.w, o.h, .Cubic)
			for &v, i in o.p {v += 0.6 * u.p[i]}
		}
		solid := pic(a.alpha.w, a.alpha.h, 1)
		for &v, i in solid.p {v = a.alpha.p[i] * (1 - a.stp.p[i])}
		body := round_edge(solid, 4, 1.5, 2.4)
		if !a.any_stp {return o, body}
		shade := gauss(resize(a.alpha, o.w, o.h, .Linear), 3)
		dark := [3]f32{0.05, 0.035, 0.03}
		for &v, i in body.p {
			sh := shade.p[i] * 0.55 * (1 - v)
			al := v + sh
			for c in 0 ..< 3 {o.p[3 * i + c] = (o.p[3 * i + c] * v + dark[c] * sh) / max(al, 1e-4)}
			v = al
		}
		return o, body
	case .Backdrop, .Scene:
	}
	return
}

// The camp's picture put together from its pages, with sides for the wide
// screen.
@(private = "file")
backdrop_picture :: proc(s: ^Set, it: Item) -> Pic {
	EX :: 54
	for p in it.pages {if s.cuts[p].rgb.p == nil {return {}}}
	o := pic(320 + 2 * EX, 240, 3)
	for b, i in it.blocks {
		if b[0] == 255 {continue}
		q := s.cuts[it.pages[b[0] & 127]].rgb
		for y in 0 ..< 8 {
			for x in 0 ..< 8 {
				sx := int(b[1]) + (7 - x if b[0] & 128 != 0 else x)
				copy(o.p[((i / 40 * 8 + y) * o.w + EX + i % 40 * 8 + x) * 3:][:3], q.p[((int(b[2]) + y) * q.w + sx) * 3:][:3])
			}
		}
	}
	for y in 0 ..< 240 {
		at :: proc(o: Pic, x, y: int) -> []f32 {return o.p[(y * o.w + EX + x) * 3:][:3]}
		for x in 1 ..= EX {
			k := (x - 1) % 32
			from := k if k < 16 else 31 - k
			if y < 16 || y >= 224 {from = ((-x) %% 48)}
			copy(at(o, -x, y), at(o, from, y))
			copy(at(o, 319 + x, y), at(o, from, y))
		}
	}
	return o
}
