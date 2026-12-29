// HD art (not a PS1 feature): textures redrawn at many times the PS1's
// resolution, with 8-bit colour and real transparency, laid in the hi-res
// target where the game draws the originals. VRAM keeps the originals and
// the game knows nothing of it.
//
// A pack (hd_load) lists entries: a rectangle of a texture page, the hash of
// the texels the game's own art has there, and the art that stands for it.
// A sprite, or a quad square to the screen, that maps an entry's rectangle
// while VRAM holds those very texels is drawn from the art (hd_draw);
// anything else as it always was, so a page the game reuses for something
// else keeps showing what it holds.
//
// Kinds of art:
// - Colour: premultiplied colours, tinted as the PS1 tints texels.
// - Ink: a glyph. The art holds how much of each pixel is ink and how much
//   the halo round it; both colours come from the CLUT the game draws it
//   with, so every text colour of the game works.
// - A fill: a large picture an entry can name as lying `under` it, held still
//   on the screen and repeating only past its own size: the windows' paper,
//   without the PS1's 16-pixel pattern.
// - A backdrop: a picture for the plain rectangle a 640 x 480 screen is
//   cleared with, while the entry it names `under` is in VRAM: the title's.
//
// Figures that fly out of a hit can be drawn larger than they are, about
// their middle, and tinted (hd_pop_add).
//
// Text is set anew: the game steps its glyphs by whole pixels, 8 for nearly
// every letter. Glyphs that follow each other on a line (hd_pen) are drawn
// at the font's own advances from where the run began. A gap of more than
// one space ends a run, so columns stay where the game put them.
package psx_render

import "core:bytes"
import "core:compress/zlib"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import cpu "../cpu"

@(private)
HD_MAGIC :: 0x3150_4448 // "HDP1"

Hd_Flag :: enum u8 {
	Ink,
	Wrap_X, // repeats across (a window's edge)
	Wrap_Y,
	Glyph, // set by the run (advance)
	// Part of a picture of the whole screen (`under`, a fill that does not
	// repeat): one at a side of the screen takes the wide view's too. With
	// nothing under it: a sheet, of which the game may draw any piece.
	Scene,
	// Its own transparency, whatever the game blends the original with.
	Opaque,
	// Drawn whole however wide the game cuts the original (a label).
	Any_W,
	// Of a backdrop's screen, which the game fades by its palettes: as light
	// as the backdrop is.
	Back,
}

@(private)
Hd_Entry :: struct #packed {
	tx, ty, tp:     u16,
	flags:          bit_set[Hd_Flag;u8],
	ink, halo:      u8, // CLUT indices
	drop:           u8, // pixels the game draws this glyph lower
	u, v, w, h:     i16,
	clut_x, clut_y: i16, // -1: any
	hash:           u32, // of the index texels, and the CLUT when it has one
	base:           u32, // of the art in texels, sw across, sh down
	sw, sh:         u16,
	ox, oy:         f32, // the art's corner from the rectangle's, in PS1 pixels
	scale:          f32, // art texels a PS1 pixel
	advance:        f32,
	under:          i32, // entry index, -1 none
}
#assert(size_of(Hd_Entry) == 54)

hd: struct {
	on:      bool,
	entries: []Hd_Entry,
	texels:  []u32, // premultiplied, a << 24 | r << 16 | g << 8 | b
	// Entries by page and corner, chained (next, -1 ends).
	first:   map[u64]i32,
	next:    []i32,
	// Pages holding any (hd_page).
	pages:   [32]bool,
	// Bumped when VRAM in the page changes; an entry's texels were last
	// hashed at seen[i], to part[i].
	gen:     [32]u32,
	seen:    []u32,
	part:    []u32,
	// Changes when the texels do, for the GPU's copy.
	loads:   int,
	// Texels changed on their own since: a picture's, from part_base.
	part_base, part_n: int,
	space:   f32,
	// The sheets' entries, and the piece last found: its corner in the
	// sheet and its size, in texels.
	sheets:  [dynamic]i32,
	piece:   [4]i32,
	// The vblank a Scene was last drawn.
	scene_at: u64,
	// The backdrop's entry + 1.
	back:     i32,
}

// The vblank a backdrop was last drawn, how light (1 whole), and how much
// white the window lays over it all: it goes on with it at the picture's
// sides (host/window.odin).
hd_back_at: u64
hd_back_light: f32
hd_back_white: f32

// How large the letters and figures of the menus are drawn, of the art's own
// size.
hd_text: f32 = 1

@(private)
hd_digit :: #force_inline proc(e: ^Hd_Entry) -> bool {
	return e.v == 64 && e.u >= 128 && e.u < 208
}

// What a backdrop's entry has for a page, and the colour the game's
// rectangle has when it is all there and when it is white yet.
@(private)
BACK_PAGE :: 0xfffe
@(private)
BACK_FULL :: 224
@(private)
BACK_WHITE :: 248

// The packets lo ..< hi of the picture drawn next are a figure in flight.
@(private)
Hd_Pop :: struct {
	lo, hi: u32,
	a, b:   [2]f32, // its corners, packet pixels
	scale:  f32,
	tint:   [3]f32,
	stamp:  u64,
}
@(private = "file")
pops: struct {
	all: [48]Hd_Pop,
	n:   int,
	// The one hd_draw draws a letter of.
	now: ^Hd_Pop,
}

hd_pop_add :: proc(lo, hi: u32, a, b: [2]f32, scale: f32, tint: [3]f32) {
	p := Hd_Pop{lo & 0x1fffff, hi & 0x1fffff, a, b, scale, tint, cpu.vblanks()}
	kept := 0
	for q in pops.all[:pops.n] {
		if p.stamp - q.stamp <= 10 && (q.hi <= p.lo || q.lo >= p.hi) {
			pops.all[kept] = q
			kept += 1
		}
	}
	pops.n = kept
	if kept < len(pops.all) {
		pops.all[kept] = p
		pops.n += 1
	}
}

// The packet at `a` is drawn next, a picture whose corner is at x, y. It has
// to lie where the figure does: a later frame's packets, other letters, take
// the same place in memory.
@(private)
hd_pop_at :: #force_inline proc(a: u32, x, y: i32) {
	pops.now = nil
	for &p in pops.all[:pops.n] {
		if a & 0x1fffff >= p.lo && a & 0x1fffff < p.hi && f32(x) >= p.a.x - 1 && f32(x) < p.b.x && f32(y) >= p.a.y - 1 && f32(y) < p.b.y {
			pops.now = &p
		}
	}
}

@(private)
hd_pen: struct {
	y, next: i32,
	at:      f32,
}

// A picture from the art to draw.
@(private)
Hd_Blit :: struct {
	base, sw, sh:   i32,
	flags:          bit_set[Hd_Flag;u8],
	ink, halo:      u8,
	// One of the outlined figures: HP over the scene.
	figure:         bool,
	// Where the art's corner lies (VRAM pixels), and texels a pixel.
	x0, y0, sx, sy: f32,
	// VRAM pixels it covers, before the drawing area cuts it.
	x1, y1, x2, y2: f32,
	r, g, b:        i32,
}

@(private)
hd_page :: #force_inline proc(x, y: i32) -> i32 {
	return (x >> 6 & 15) | (y >> 8 & 1) << 4
}

@(private)
hd_key :: #force_inline proc(tx, ty, tp, u, v: i32) -> u64 {
	return u64(hd_page(tx, ty)) | u64(tp) << 8 | u64(u) << 16 | u64(v) << 32
}

// Read a pack, after those read before.
hd_load :: proc(path: string) -> bool {
	packed, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		return false
	}
	defer delete(packed)
	// The whole pack is a zlib stream.
	buf: bytes.Buffer
	if e := zlib.inflate(packed, &buf); e != nil {
		fmt.eprintln("hd: cannot unpack", path, e)
		return false
	}
	data := buf.buf[:]
	head := (^[4]u32)(raw_data(data))
	if len(data) < 16 || head[0] != HD_MAGIC || len(data) != 16 + int(head[1]) * size_of(Hd_Entry) + int(head[2]) * 4 {
		fmt.eprintln("hd: not an art pack:", path)
		bytes.buffer_destroy(&buf)
		return false
	}
	more := int(head[1])
	had := len(hd.entries)
	n := had + more
	entries := make([]Hd_Entry, n)
	copy(entries, hd.entries)
	copy(entries[had:], mem.slice_data_cast([]Hd_Entry, data[16:][:more * size_of(Hd_Entry)]))
	texels := make([]u32, len(hd.texels) + int(head[2]))
	copy(texels, hd.texels)
	mem.copy(raw_data(texels[len(hd.texels):]), raw_data(data[16 + more * size_of(Hd_Entry):]), int(head[2]) * 4)
	for &e in entries[had:] {
		e.base += u32(len(hd.texels))
		if e.under >= 0 {
			e.under += i32(had)
		}
	}
	// The first pack's are the letters.
	if had == 0 {
		hd.space = transmute(f32)head[3]
	}
	delete(hd.entries)
	delete(hd.texels)
	delete(hd.next)
	delete(hd.seen)
	delete(hd.part)
	bytes.buffer_destroy(&buf)
	hd.entries, hd.texels = entries, texels
	clear(&hd.first)
	clear(&hd.sheets)
	hd.next = make([]i32, n)
	hd.seen = make([]u32, n)
	hd.part = make([]u32, n)
	for &e, i in hd.entries {
		hd.next[i] = -1
		if e.tx == max(u16) {
			continue // a fill
		}
		if e.tx == BACK_PAGE {
			hd.back = i32(i) + 1
			continue
		}
		hd.pages[hd_page(i32(e.tx), i32(e.ty))] = true
		if hd_sheet(&e) {
			append(&hd.sheets, i32(i))
			continue
		}
		k := hd_key(i32(e.tx), i32(e.ty), i32(e.tp), i32(e.u), i32(e.v))
		if at, ok := hd.first[k]; ok {
			hd.next[i] = at
		}
		hd.first[k] = i32(i)
	}
	for &g in hd.gen {
		g = 1
	}
	hd.loads += 1
	return true
}

@(private = "file")
hd_sheet :: #force_inline proc(e: ^Hd_Entry) -> bool {
	return .Scene in e.flags && e.under < 0
}

// VRAM pixels x, y, w x h are about to change.
@(private)
hd_changed :: #force_inline proc(x, y, w, h: i32) {
	echo_changed(x, y, w, h)
	live_note(x, y, w, h)
	if PRIM_LOG {fmt.eprintln("V", cpu.presents, x, y, w, h)}
	if len(hd.entries) == 0 && !tex_loaded {
		return
	}
	for ty in y >> 8 ..= (y + h - 1) >> 8 {
		for tx in x >> 6 ..= (x + w - 1) >> 6 {
			hd.gen[(tx & 15) | (ty & 1) << 4] += 1
		}
	}
}

@(private)
hd_index :: proc(e: ^Hd_Entry, x, y: i32) -> u8 #no_bounds_check {
	u, v := (i32(e.u) + x) & 255, i32(e.v) + y
	if e.tp == 0 {
		return u8(vram_at(i32(e.tx) + u >> 2, i32(e.ty) + v)^ >> u32(u & 3 * 4) & 15)
	}
	return u8(vram_at(i32(e.tx) + u >> 1, i32(e.ty) + v)^ >> u32(u & 1 * 8) & 255)
}

// Whether VRAM holds the texels entry i stands for.
@(private)
hd_holds :: proc(i: i32) -> bool {
	e := &hd.entries[i]
	page := hd_page(i32(e.tx), i32(e.ty))
	gen := hd.gen[page]
	// An 8-bit page runs on into the next.
	if e.tp == 1 {
		gen += hd.gen[page & 16 | (page + 1) & 15]
	}
	if hd.seen[i] != gen {
		hd.seen[i] = gen
		h := u32(2166136261)
		for y in 0 ..< i32(e.h) {
			for x in 0 ..< i32(e.w) {
				h = (h ~ u32(hd_index(e, x, y))) * 16777619
			}
		}
		hd.part[i] = h
	}
	// The palette lies in another page, and may come after the texels (a
	// speaker's face): looked at every time, being short.
	h := hd.part[i]
	if e.clut_x >= 0 {
		for x in 0 ..< i32(e.tp == 0 ? 16 : 256) {
			h = (h ~ u32(vram_at(i32(e.clut_x) + x, i32(e.clut_y))^)) * 16777619
		}
	}
	return h == e.hash
}

// The entry for a w x h rectangle at texel u, v under the draw state, -1 for
// none.
@(private)
hd_find :: proc(m: ^Prim_Mode, u, v, w, h: i32) -> i32 {
	if !hd.on || target_count != 2 || gpu.tp > 1 || !hd.pages[hd_page(gpu.tex_x, gpu.tex_y)] {
		return -1
	}
	st := &gpu
	tu := i32(u32(u) &~ (st.tw_mask_x * 8) | (st.tw_off_x & st.tw_mask_x) * 8)
	tv := i32(u32(v) &~ (st.tw_mask_y * 8) | (st.tw_off_y & st.tw_mask_y) * 8)
	i, ok := hd.first[hd_key(st.tex_x, st.tex_y, i32(st.tp), tu, tv)]
	if !ok {
		i = -1
	}
	for ; i >= 0; i = hd.next[i] {
		e := &hd.entries[i]
		if .Wrap_X in e.flags {
			// Any width.
		} else if .Glyph in e.flags {
			if w > i32(e.w) {continue}
		} else if .Any_W not_in e.flags && w != i32(e.w) {
			continue
		}
		if .Wrap_Y not_in e.flags && h != i32(e.h) {
			continue
		}
		if e.clut_x >= 0 && (i32(e.clut_x) != m.clut_x || i32(e.clut_y) != m.clut_y) {
			continue
		}
		if hd_holds(i) {
			return i
		}
	}
	for s in hd.sheets {
		e := &hd.entries[s]
		if i32(e.tx) == st.tex_x && i32(e.ty) == st.tex_y && i32(e.tp) == i32(st.tp) &&
		   tu >= i32(e.u) && tv >= i32(e.v) && tu + w <= i32(e.u) + i32(e.w) && tv + h <= i32(e.v) + i32(e.h) &&
		   (e.clut_x < 0 || i32(e.clut_x) == m.clut_x && i32(e.clut_y) == m.clut_y) && hd_holds(s) {
			hd.piece = {tu - i32(e.u), tv - i32(e.v), w, h}
			return s
		}
	}
	return -1
}

// A picture of the packs, for what draws in the window itself.
Hd_Art :: struct {
	texels: []u32, // premultiplied, a << 24 | r << 16 | g << 8 | b
	w, h:   i32,
	at:     int, // tells pictures apart
}

@(private = "file")
hd_art_of :: proc(e: ^Hd_Entry) -> Hd_Art {
	return {hd.texels[e.base:][:int(e.sw) * int(e.sh)], i32(e.sw), i32(e.sh), int(e.base)}
}

// The one for the w x h texels at u, v of a 4-bit page, in VRAM now, with
// that palette.
hd_art_at :: proc(tx, ty, u, v, w, h, clut_x, clut_y: i32) -> (art: Hd_Art, ok: bool) {
	if !hd.on {
		return
	}
	i := hd.first[hd_key(tx, ty, 0, u, v)] or_else -1
	for ; i >= 0; i = hd.next[i] {
		e := &hd.entries[i]
		if .Ink not_in e.flags && e.under < 0 && e.sw > 0 && i32(e.w) == w && i32(e.h) == h && i32(e.clut_x) == clut_x && i32(e.clut_y) == clut_y && hd_holds(i) {
			return hd_art_of(e), true
		}
	}
	return
}

// The one for a picture not in VRAM, by its texels (indices) and palette.
hd_art_like :: proc(texels: []u8, clut: []u16, w, h: i32) -> (art: Hd_Art, ok: bool) {
	if !hd.on {
		return
	}
	k := u32(2166136261)
	for t in texels {
		k = (k ~ u32(t)) * 16777619
	}
	for c in clut {
		k = (k ~ u32(c)) * 16777619
	}
	for &e in hd.entries {
		if e.hash == k && i32(e.w) == w && i32(e.h) == h && e.sw > 0 && e.clut_x >= 0 {
			return hd_art_of(&e), true
		}
	}
	return
}

// Draw the backdrop in the place of a plain rectangle of colour r, g, b that
// covers a 640 x 480 screen; false if it is not its screen.
@(private)
hd_backdrop :: proc(env: ^Plot_Env, m: ^Prim_Mode, x, y, w, h, r, g, b: i32) -> bool {
	if hd.back == 0 || !hd.on || target_count != 2 || w != 640 || h != 480 || r != g || g != b {
		return false
	}
	e := &hd.entries[hd.back - 1]
	if e.under < 0 || !hd_holds(e.under) {
		return false
	}
	light := min(r * 128 / BACK_FULL, 128)
	for &t in drawn_targets() {
		if t.shift > 0 {
			hd_issue(&t, env, m, {
				base = i32(e.base), sw = i32(e.sw), sh = i32(e.sh),
				flags = {.Opaque},
				x0 = f32(x), y0 = f32(y), sx = e.scale, sy = e.scale,
				x1 = f32(x), y1 = f32(y), x2 = f32(x + w), y2 = f32(y + h),
				r = light, g = light, b = light,
			})
		} else {
			rect_issue(&t, env, m, x, y, w, h, r, g, b, 0, 0)
		}
	}
	hd_back_at, hd_back_light = cpu.vblanks(), f32(light) / 128
	hd_back_white = clamp(f32(r - BACK_FULL) / (BACK_WHITE - BACK_FULL), 0, 1)
	return true
}

// How large figures are: they keep their columns, so they shrink half as much
// as the letters, or a number falls apart.
@(private)
hd_figure :: proc() -> f32 {
	return hd_text < 1 ? (1 + hd_text) / 2 : hd_text
}

// Draw entry i over the rectangle x, y, w x h (VRAM pixels), the texture
// drawn turned over along an axis when flip says; tinted r, g, b.
@(private)
hd_draw :: proc(t: ^Target, env: ^Plot_Env, m: ^Prim_Mode, i: i32, x, y, w, h: i32, flip: [2]bool, r, g, b: i32, pen: f32) {
	e := &hd.entries[i]
	if e.under >= 0 {
		f := &hd.entries[e.under]
		left, right: i32
		if .Scene in e.flags && env.st.wide {
			env.st.tight = false
			hd.scene_at = cpu.vblanks()
			left = x == wide.x ? wide_margin() : 0
			right = x + w == wide.x + wide.w ? wide_margin() : 0
		}
		hd_issue(t, env, m, {
			base = i32(f.base), sw = i32(f.sw), sh = i32(f.sh),
			flags = f.flags,
			x0 = f32(env.st.off_x) + f.ox, y0 = f32(env.st.off_y) + f.oy, sx = f.scale, sy = f.scale,
			x1 = f32(x - left), y1 = f32(y), x2 = f32(x + w + right), y2 = f32(y + h),
			r = r, g = g, b = b,
		})
	}
	if e.sw == 0 {
		return
	}
	q := Hd_Blit {
		base = i32(e.base), sw = i32(e.sw), sh = i32(e.sh),
		flags = e.flags, ink = e.ink, halo = e.halo,
		figure = e.tx == 960 && e.v == 208 && e.h == 10 && .Ink in e.flags,
		r = r, g = g, b = b,
	}
	if .Back in e.flags {
		light := i32(hd_back_light * 128 + 0.5)
		q.r, q.g, q.b = light, light, light
		q.flags += {.Opaque}
	}
	if hd_sheet(e) {
		p := hd.piece
		kx, ky := f32(w) / f32(p[2]), f32(h) / f32(p[3])
		q.flags -= {.Scene}
		q.sx, q.sy = e.scale / kx, e.scale / ky
		q.x1, q.y1, q.x2, q.y2 = f32(x), f32(y), f32(x + w), f32(y + h)
		q.x0, q.y0 = q.x1 - f32(p[0]) * kx, q.y1 - f32(p[1]) * ky
		if flip.x {q.x0, q.sx = q.x2 + f32(p[0]) * kx, -q.sx}
		if flip.y {q.y0, q.sy = q.y2 + f32(p[1]) * ky, -q.sy}
	} else if .Glyph in e.flags {
		// About the line they stand on; a figure keeps its column.
		k, line := hd_digit(e) ? hd_figure() : hd_text, f32(y - i32(e.drop)) + 10
		q.x0, q.y0 = pen + e.ox * k, line + (e.oy - 10) * k
		if hd_digit(e) {
			q.x0 += e.advance * (1 - k) / 2
		}
		q.sx, q.sy = e.scale / k, e.scale / k
		if e.tx == 960 && e.v == 64 && e.u == 208 && pen == f32(x) {
			// The colon of the world map's clock, on its own between two
			// figures of 6 pixels: in the middle of the gap, and dark as they
			// are (the packet says see-through, its colours do not).
			q.x0 = f32(x) + 5 - f32(e.sw) / q.sx / 2
			q.flags += {.Opaque}
		}
		q.x1, q.y1, q.x2, q.y2 = q.x0, q.y0, q.x0 + f32(e.sw) / q.sx, q.y0 + f32(e.sh) / q.sy
	} else {
		// The rectangle takes the entry's, stretched, but along an axis it
		// repeats on.
		kx := .Wrap_X in e.flags || .Any_W in e.flags ? 1 : f32(w) / f32(e.w)
		ky := .Wrap_Y in e.flags ? 1 : f32(h) / f32(e.h)
		q.sx, q.sy = e.scale / kx, e.scale / ky
		q.x0, q.y0 = f32(x) + e.ox * kx, f32(y) + e.oy * ky
		q.x1, q.y1, q.x2, q.y2 = q.x0, q.y0, q.x0 + f32(e.sw) / q.sx, q.y0 + f32(e.sh) / q.sy
		if .Wrap_X in e.flags {q.x1, q.x2 = f32(x), f32(x + w)}
		if .Wrap_Y in e.flags {q.y1, q.y2 = f32(y), f32(y + h)}
		if hd_text != 1 && e.h <= 12 && (e.tx == 832 || e.tx == 960) && e.under < 0 && (.Ink in e.flags || e.tx == 960 && e.v == 208 && e.h == 10) {
			// Words from their left, figures about their middle.
			at := [2]f32{e.w > 24 ? f32(x) : f32(x) + f32(w) / 2, f32(y) + f32(h) / 2}
			if e.tx == 832 && e.u == 0 && e.v == 100 && e.w == 48 {
				// "Level up!" comes in two pieces: the second follows the first.
				at.x -= f32(w)
			}
			k := q.figure || e.w <= 8 ? hd_figure() : hd_text
			q.x0, q.x1, q.x2 = at.x + (q.x0 - at.x) * k, at.x + (q.x1 - at.x) * k, at.x + (q.x2 - at.x) * k
			q.y0, q.y1, q.y2 = at.y + (q.y0 - at.y) * k, at.y + (q.y1 - at.y) * k, at.y + (q.y2 - at.y) * k
			q.sx, q.sy = q.sx / k, q.sy / k
		}
		if flip.x {q.x0, q.sx = q.x2, -q.sx}
		if flip.y {q.y0, q.sy = q.y2, -q.sy}
	}
	if p := pops.now; p != nil {
		c := (p.a + p.b) / 2 + {f32(env.st.off_x), f32(env.st.off_y)}
		k := p.scale
		q.x0, q.x1, q.x2 = c.x + (q.x0 - c.x) * k, c.x + (q.x1 - c.x) * k, c.x + (q.x2 - c.x) * k
		q.y0, q.y1, q.y2 = c.y + (q.y0 - c.y) * k, c.y + (q.y1 - c.y) * k, c.y + (q.y2 - c.y) * k
		q.sx, q.sy = q.sx / k, q.sy / k
		q.r, q.g, q.b = i32(f32(q.r) * p.tint.r), i32(f32(q.g) * p.tint.g), i32(f32(q.b) * p.tint.b)
	}
	hd_issue(t, env, m, q)
}

@(private)
Hd_Quad :: struct {
	x, y, w, h: i32,
	flip:       [2]bool,
}

// The entry for a quad square to the screen, and where it lies.
@(private)
hd_quad :: proc(vs: []Vertex, m: ^Prim_Mode) -> (i32, Hd_Quad) {
	a, b, c, d := &vs[0], &vs[1], &vs[2], &vs[3]
	if !hd.on || a.y != b.y || c.y != d.y || a.x != c.x || b.x != d.x || a.v != b.v || c.v != d.v || a.u != c.u || b.u != d.u {
		return -1, {}
	}
	q := Hd_Quad{min(a.x, d.x), min(a.y, d.y), abs(d.x - a.x), abs(d.y - a.y), {(d.x < a.x) != (d.u < a.u), (d.y < a.y) != (d.v < a.v)}}
	u, v := min(a.u, d.u), min(a.v, d.v)
	// A side turned over reads from one texel lower.
	if q.flip.x {u += 1}
	if q.flip.y {v += 1}
	if q.w == 0 || q.h == 0 {
		return -1, {}
	}
	return hd_find(m, u, v, abs(d.u - a.u), abs(d.v - a.v)), q
}

// Where a glyph entry's pen stands for the game's glyph at x, y (its cell w
// wide), and move it on.
@(private)
hd_set :: proc(e: ^Hd_Entry, x, y, w: i32) -> f32 {
	p := &hd_pen
	gap := x - p.next
	row := y - i32(e.drop)
	switch {
	case row == p.y && gap == 0:
	case row == p.y && gap == 8:
		p.at += hd.space * hd_text
	case:
		p.at = f32(x)
	}
	at := p.at
	p.at += hd_digit(e) ? e.advance : e.advance * hd_text
	p.y, p.next = row, x + w
	return at
}

// The target pixels q covers in the drawing area, first and last.
@(private)
hd_box :: proc(t: ^Target, st: ^Draw_State, q: ^Hd_Blit) -> (x1, y1, x2, y2: i32) {
	k := t.shift
	n := f32(i32(1) << k)
	first :: proc(v: f32) -> i32 {return i32(math.ceil(v - 0.5))}
	if st.wide {
		c := f32(wide_mid())
		lo, hi := wide_clip(k, st)
		x1 = max(first((c + (q.x1 - c) * wide_squeeze()) * n), lo)
		x2 = min(first((c + (q.x2 - c) * wide_squeeze()) * n) - 1, hi)
	} else {
		x1 = max(first(q.x1 * n), st.x1 << k)
		x2 = min(first(q.x2 * n) - 1, ((st.x2 + 1) << k) - 1)
	}
	y1 = max(first(q.y1 * n), st.y1 << k)
	y2 = min(first(q.y2 * n) - 1, ((st.y2 + 1) << k) - 1)
	return
}

@(private)
hd_issue :: proc(t: ^Target, env: ^Plot_Env, m: ^Prim_Mode, q: Hd_Blit) {
	q := q
	d := Draw{kind = .Hd, env = env^, m = m^}
	d.hd.q = q
	x1, y1, x2, y2 := hd_box(t, &env.st, &q)
	if x1 > x2 || y1 > y2 {
		return
	}
	d.hd.box = {x1, y1, x2, y2}
	k := t.shift
	hi_touch(x1 >> k, y1 >> k, (x2 >> k) - (x1 >> k) + 1, (y2 >> k) - (y1 >> k) + 1)
	if raster.on || t.vk {
		raster_queue(t, &d, x1 >> k, y1 >> k, x2 >> k, y2 >> k)
		return
	}
	ra := raster_make(t, env)
	hd_rows(&ra, &d)
}

// The art's texel at x, y of q, held inside or repeating.
@(private)
hd_texel :: #force_inline proc(q: ^Hd_Blit, x, y: i32) -> [4]f32 #no_bounds_check {
	ax := .Wrap_X in q.flags ? math.floor_mod(x, q.sw) : clamp(x, 0, q.sw - 1)
	ay := .Wrap_Y in q.flags ? math.floor_mod(y, q.sh) : clamp(y, 0, q.sh - 1)
	c := hd.texels[q.base + ay * q.sw + ax]
	return {f32(c >> 16 & 255), f32(c >> 8 & 255), f32(c & 255), f32(c >> 24)}
}

// The software pass's rows of d (shaders/hi_draw.glsl's hd_main).
@(private)
hd_rows :: proc(ra: ^Raster, d: ^Draw) #no_bounds_check {
	q, st, t := &d.hd.q, &d.env.st, ra.t
	n := f32(i32(1) << t.shift)
	c := f32(wide_mid())
	ink, halo: [3]f32
	if .Ink in q.flags {
		ink = hd_colour(vram_at(d.m.clut_x + i32(q.ink), d.m.clut_y)^)
		halo = hd_colour(vram_at(d.m.clut_x + i32(q.halo), d.m.clut_y)^)
		ink, halo = hd_skin_ink(ink, halo, q.figure)
	}
	tint := [3]f32{f32(q.r), f32(q.g), f32(q.b)} / 128
	step := (st.wide ? wide_open() : 1) / n
	fx, fy := q.sx * step * 0.25, q.sy / n * 0.25
	for y in d.hd.box[1] ..= d.hd.box[3] {
		if !raster_mine(ra, y) {
			continue
		}
		ty := ((f32(y) + 0.5) / n - q.y0) * q.sy
		for x in d.hd.box[0] ..= d.hd.box[2] {
			px := (f32(x) + 0.5) / n
			if st.wide {
				px = c + (px - c) * wide_open()
			}
			tx := (px - q.x0) * q.sx
			s: [4]f32
			for i in 0 ..< 4 {
				ax := tx + (i & 1 != 0 ? fx : -fx) - 0.5
				ay := ty + (i & 2 != 0 ? fy : -fy) - 0.5
				ix, iy := i32(math.floor(ax)), i32(math.floor(ay))
				gx, gy := ax - f32(ix), ay - f32(iy)
				s += (hd_texel(q, ix, iy) * (1 - gx) + hd_texel(q, ix + 1, iy) * gx) * (1 - gy)
				s += (hd_texel(q, ix, iy + 1) * (1 - gx) + hd_texel(q, ix + 1, iy + 1) * gx) * gy
			}
			s /= 4 * 255
			if s.a <= 0.002 {
				continue
			}
			rgb := s.rgb
			if .Ink in q.flags {
				rgb = ink * s.r + halo * s.g
			}
			rgb *= tint
			o := &t.rgb[y * t.w + x]
			back := [3]f32{f32(o^ >> 16 & 255), f32(o^ >> 8 & 255), f32(o^ & 255)} / 255
			if d.m.semi && .Opaque not_in q.flags {
				front := rgb / s.a
				switch st.abr {
				case 0:
					front = (back + front) * 0.5
				case 1:
					front = back + front
				case 2:
					front = back - front
				case:
					front = back + front * 0.25
				}
				rgb = {clamp(front.r, 0, 1), clamp(front.g, 0, 1), clamp(front.b, 0, 1)} * s.a
			}
			v := (rgb + back * (1 - s.a)) * 255 + 0.5
			kept := s.a < 0.25 ? o^ & HI_KEPT_ALL : o^ & HI_MASK
			o^ = kept | u32(clamp(v.r, 0, 255)) << 16 | u32(clamp(v.g, 0, 255)) << 8 | u32(clamp(v.b, 0, 255))
		}
	}
}

@(private)
HI_KEPT_ALL :: 0xff00_0000

@(private)
hd_colour :: #force_inline proc(c: u16) -> [3]f32 {
	return [3]f32{f32(c & 31), f32(c >> 5 & 31), f32(c >> 10 & 31)} * (8.0 / 255)
}
