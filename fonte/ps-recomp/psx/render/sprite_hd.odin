// Sprites redrawn at four times their size for the hi-res target (not a PS1
// feature): people, monsters and the like, made of a few pieces of a sheet
// each, in one of three styles (sprite_style). Pixel is the drawing itself,
// each of its pixels a sharp square. Fine and Smooth paint nothing anew
// either: the edges between the original's colours are
// turned from stairs into lines and curves by the pattern of the pixels round
// them, after Zenju's xBRZ (GPL-3), so a frame looks as the artist drew it and
// the frames of an animation agree with each other. Chequered dots, a third
// colour made of two, become that colour first; and a thin line of ink, a dark
// tone of the colour it is on, goes round the figure and where a light part of
// it meets a dark one, as in the game's drawings (sprite_ink). Smooth keeps
// that as it is; Fine sets it again in pixels half the size of the
// drawing's, each of one of the drawing's own colours (cel_repixel), so it
// reads as the same art drawn on a finer grid.
//
// The game's port says which packets make up one sprite (sprite_group_add).
// When the walk comes to one of them, it and those drawn after it in the same
// shade (another sprite's may come between) are put together as they stand on the screen, for a line
// to run on from one into the next, scaled, and kept under the hash of what
// they hold: a cel is worked out once.
// The pieces are then drawn as ever, depth, light, fading and all, with their
// texels looked up in the scaled cel (shaders/hi_draw.glsl, M_HD).
//
// A fighter, and some beasts on the field, have their shadow in their own drawing, a palette entry of
// black (shade_entry): it is taken out of the cel and laid on the ground as a
// shade with a soft edge (cel_shade).
//
// A sprite seen through is put together the same way, each of its texels drawn
// by one piece alone (ONCE), or where two pieces lie over each other it would
// show twice. The ring of coloured bars that goes round who casts a spell is
// made of light (cel_light).
//
// Only the Vulkan target has it: the software one keeps the pixels.
package psx_render

import "base:intrinsics"
import "core:math"
import "core:mem"
import "core:slice"
import "core:time"
import cpu "../cpu"

// Asked for by the config.
sprite_hd := false
sprite_ink := true
// How much light and shade gives a drawing its volume, 0 (as drawn) to 1.
sprite_depth := 0.8
// The side of the picture the light comes from: -1 left, 1 right.
sprite_light: i32 = -1
Sprite_Style :: enum u8 {
	Pixel,
	Fine,
	Smooth,
}
sprite_style := Sprite_Style.Fine

// The world map is shown: its traveller is a lone packet, half see-through for
// the sake of the shadow in it.
world_map := false

// Scaled pixels a texel.
@(private = "file")
UP :: 4
@(private = "file")
MAX_GROUPS :: 512
@(private = "file")
MAX_PARTS :: 384
// The largest sprite taken, in texels each way.
@(private = "file")
CEL_MOST :: 512
// Words the scaled cels are kept in, two halves: once one is full the other,
// whose cels were all last drawn long ago, is let go and filled. A cel met in
// the half not being filled is worked out again there.
@(private = "file")
KEEP :: #config(SPRITE_KEEP, 32 << 20)
@(private = "file")
HALF :: KEEP / 2
// Vblanks a filed group stands for.
@(private = "file")
GROUP_VBLANKS :: 10
// Links followed for one cel.
@(private = "file")
MAX_LINKS :: 2048
@(private = "file")
OP_QUAD :: 0x2c
@(private = "file")
QUAD_WORDS :: 9
// The row of the world map's traveller's palette.
@(private = "file")
LONE_CLUTS :: 497

// Colours of a palette and those between two of them.
@(private = "file")
COLORS :: 512

@(private = "file")
Group :: struct {
	lo, hi: u32,
	stamp:  u64,
	shade:  bool, // a fighter: its drawing has its shadow
	lone:   bool, // the world map's: the texels it blends are the shadow
}

// A piece: its packet, its texels' corner and size, its corner in the cel,
// and which ways it is turned over.
@(private = "file")
Part :: struct {
	at:         u32,
	u, v, w, h: i32,
	x, y:       i32,
	x1, y1:     i32, // on the screen, its far corner
	flip:       [2]bool,
	clut, page: u32,
}

// What the shader reads of a piece (hd_sprite).
@(private = "file")
Head :: struct #packed {
	base:   u32, // the cel's first pixel, in words
	size:   [2]u16,
	at, by: [2]f32, // cel pixel = at + by * texel
	shade:  u32, // the first word of its shadow, a word a texel, 0 none
	part:   u32, // the piece's number (a shadow's texel is one piece's), and CRISP
}
@(private = "file")
HEAD_WORDS :: size_of(Head) / 4
// In a head's part: pixels the finish is not to smooth again.
@(private = "file")
CRISP :: 1 << 31
// A texel is drawn by the piece that owns it alone; and it is light, added to
// what is behind.
@(private = "file")
ONCE :: 1 << 30
@(private = "file")
LIGHT :: 1 << 29

@(private = "file")
hd_cels: struct {
	groups: [MAX_GROUPS]Group,
	n:      int,
	keep:   []u32,
	used:   int, // up to where the half being filled is
	half:   int, // where it starts
	at:     map[u64]u32, // a cel's first head, by its hash
	gone:   [dynamic]u64,
	// The head + 1 of each packet seen in this walk, 0 none.
	walk:   u64,
	packets: map[u32]i32,
	// The cel being worked out.
	parts:  [MAX_PARTS]Part,
	part_n: int,
	head:   u32,
	ok:     bool,
	shaded: bool,
	// Scratch.
	index:  [CEL_MOST * CEL_MOST]u16,
	blend:  [CEL_MOST * CEL_MOST]u8,
	whole:  [CEL_MOST * CEL_MOST]u16,
	shade:  [CEL_MOST * CEL_MOST]u8,
	todo:   [CEL_MOST * CEL_MOST]u32, // shade_only's
	owner:  [CEL_MOST * CEL_MOST]u16,
	soft:   [2][CEL_MOST * CEL_MOST]f32,
	color:  [COLORS]u32,
	color_n: int,
	apart:  [COLORS * COLORS]f32,
	mixed:  map[u32]u16, // the colour between two, by their numbers
	big:    []u32,
	done:   []u32, // the redrawn cel, before it goes to the card
}

// Walks begun.
@(private)
sprite_walk: u64

// In a cel's head as Prim_Mode has it: the cel has a shadow.
@(private)
CEL_SHADE :: 1 << 30

// A palette's entry for the shadow in a fighter's drawing: the last of a
// sixteen in the sprites' rows, 2 or 3 of 31 of each colour.
@(private = "file")
shade_entry :: proc(clut: u32, i: int, t: u16) -> bool {
	r := t & 31
	return clut >> 6 >= 496 && i & 15 == 15 && (r == 2 || r == 3) && t >> 5 & 31 == r && t >> 10 & 31 == r
}

// The shadow is what of that black lies low, in one patch or in the many that
// legs and claws make of it: a figure that crouched had them so narrow that
// they were taken for its own, and its shadow blinked. What is above them all
// is the figure's: its eyes, for one. Give that back to the cel. False when no
// shadow is left.
@(private = "file")
shade_only :: proc(cel: []u16, dark: []u8, w, h: i32, black: u32) -> bool #no_bounds_check {
	LEAST :: 6 // texels of a patch, but for a crumb beside one
	PATCHES :: 200
	c := &hd_cels
	low: [PATCHES + 1]i32 // the row under each patch
	top, n := h, 0
	for start in 0 ..< w * h {
		if dark[start] != 255 {
			continue
		}
		if n == PATCHES {
			return true
		}
		n += 1
		id := u8(n)
		dark[start] = id
		c.todo[0] = u32(start)
		done, end := 0, 1
		first, last := h, i32(0)
		for done < end {
			at := i32(c.todo[done])
			done += 1
			x, y := at % w, at / w
			first, last = min(first, y), max(last, y)
			for v in max(y - 1, 0) ..= min(y + 1, h - 1) {
				for u in max(x - 1, 0) ..= min(x + 1, w - 1) {
					if dark[v * w + u] == 255 {
						dark[v * w + u] = id
						c.todo[end] = u32(v * w + u)
						end += 1
					}
				}
			}
		}
		low[n] = last + 1
		if end >= LEAST && f32(last + 1) > f32(h) * 0.62 {
			top = min(top, first)
		}
	}
	near := top - max(3, h * 2 / 25)
	k := u16(0)
	for i in 0 ..< w * h {
		if dark[i] == 0 {
			continue
		}
		if low[dark[i]] >= near {
			dark[i] = 255
			continue
		}
		if k == 0 {
			for k = 1; int(k) < c.color_n && c.color[k] != black; k += 1 {}
			if int(k) == c.color_n {
				if c.color_n >= COLORS {
					return true
				}
				c.color[k] = black
				c.color_n += 1
			}
		}
		cel[i], dark[i] = k, 0
	}
	return top < h
}

// Whether the shadow's entry is one in the drawing of someone on the field
// too, a beast's for the most part: there it can be a black as any other, so
// it has to lie wide and low.
@(private = "file")
shade_lies :: proc(parts: []Part, h: i32) -> bool #no_bounds_check {
	n, run_most, down: i32
	for p in parts {
		deep := p.page & 0x80 != 0
		tex_x, tex_y := i32(p.page & 15) * 64, i32(p.page >> 4 & 1) * 256
		entry: [256]bool
		some := false
		for i := 15; i < (deep ? 256 : 16); i += 16 {
			entry[i] = shade_entry(p.clut, i, vram_at(i32(p.clut & 63) * 16 + i32(i), i32(p.clut >> 6))^)
			some ||= entry[i]
		}
		if !some {
			continue
		}
		for y in 0 ..< p.h {
			run: i32
			for x in 0 ..< p.w {
				u, v := (p.u + x) & 255, (p.v + y) & 255
				i: u16
				if !deep {
					i = vram_at(tex_x + u >> 2, tex_y + v)^ >> u32(u & 3 * 4) & 15
				} else {
					i = vram_at(tex_x + u >> 1, tex_y + v)^ >> u32(u & 1 * 8) & 255
				}
				if entry[i] {
					run += 1
					n += 1
					down += p.y + (p.flip.y ? p.h - 1 - y : y)
					run_most = max(run_most, run)
				} else {
					run = 0
				}
			}
		}
	}
	return n >= 24 && run_most >= 8 && down * 5 > n * h * 3
}

// The packets lo ..< hi make up one sprite, for the picture drawn next; one
// with shade is a fighter's.
sprite_group_add :: proc(lo, hi: u32, shade := false) {
	if !sprite_hd || hi <= lo || !gpu_vk.on {
		return
	}
	c := &hd_cels
	g := Group{lo & 0x1fffff, hi & 0x1fffff, cpu.vblanks(), shade, false}
	kept := 0
	for q in c.groups[:c.n] {
		if g.stamp - q.stamp <= GROUP_VBLANKS && (q.hi <= g.lo || q.lo >= g.hi) {
			c.groups[kept] = q
			kept += 1
		}
	}
	c.n = kept
	if c.n < MAX_GROUPS {
		c.groups[c.n] = g
		c.n += 1
	}
}

// The head (index + 1) of the piece the packet at `a` draws under the state
// and mode m, 0 for none.
@(private)
sprite_part :: proc(packet: u32, m: ^Prim_Mode) -> i32 {
	c := &hd_cels
	if !sprite_hd || c.n == 0 && !world_map || gpu.tp > 1 || gpu.tw_mask_x != 0 || gpu.tw_mask_y != 0 {
		return 0
	}
	a := packet & 0x1fffff
	if c.walk != sprite_walk {
		c.walk = sprite_walk
		clear(&c.packets)
	}
	if head, ok := c.packets[a]; ok {
		return head
	}
	if world_map && m.semi && gpu.tp == 0 && gpu.tex_y == 0 && m.clut_y == LONE_CLUTS {
		cel_make({lo = a, hi = a + 4, shade = true, lone = true}, a)
		c.packets[a] = c.ok ? (i32(c.head) + 1) | (c.shaded ? CEL_SHADE : 0) : 0
		return c.packets[a]
	}
	for g in c.groups[:c.n] {
		if a >= g.lo && a < g.hi {
			cel_make(g, a)
			if c.part_n == 0 {
				c.packets[a] = 0
			}
			for p, i in c.parts[:c.part_n] {
				c.packets[p.at] = c.ok ? (i32(c.head) + i32(i * HEAD_WORDS) + 1) | (c.shaded ? CEL_SHADE : 0) : 0
			}
			return c.packets[a]
		}
	}
	return 0
}

// The words the shader reads, made at the first cel.
@(private)
sprite_keep :: proc() -> []u32 {
	return hd_cels.keep
}

// Work out the cel of the pieces of group g drawn from the packet `first` on.
@(private = "file")
cel_make :: proc(g: Group, first: u32) #no_bounds_check {
	c := &hd_cels
	c.ok, c.part_n, c.shaded = false, 0, false
	shade: u32
	lo, hi := [2]f32{max(f32), max(f32)}, [2]f32{}
	scale: [2]f32
	whole: [MAX_PARTS][2]i32
	told := true
	over: f32
	// The group's packets, to stop at the last.
	todo := 0
	for a := g.lo; a < g.hi; a += 4 * (cpu.lbu(0x80000000 | a + 3) + 1) {
		todo += 1
	}
	for a, left := first, MAX_LINKS; todo > 0 && left > 0; left -= 1 {
		tag := cpu.lw(0x80000000 | a)
		at, n := a, tag >> 24
		if tag & 0xffffff == 0xffffff {
			left = 1
		}
		a = tag & 0x1fffff
		if at < g.lo || at >= g.hi {
			continue
		}
		todo -= 1
		w: [QUAD_WORDS]u32
		if n != QUAD_WORDS {
			continue
		}
		for &x, i in w {
			x = cpu.lw(0x80000000 | (at + 4 + u32(i) * 4))
		}
		if w[0] >> 24 & 0xfc != OP_QUAD {
			continue
		}
		if c.part_n == 0 {
			shade = w[0]
		}
		if w[4] >> 16 & 0x100 != 0 || w[0] != shade || c.part_n == MAX_PARTS {
			if at == first {
				return
			}
			continue
		}
		x0, y0, x3, y3 := sx11(w[1]), sx11(w[1] >> 16), sx11(w[7]), sx11(w[7] >> 16)
		u0, v0, u3, v3 := i32(w[2] & 255), i32(w[2] >> 8 & 255), i32(w[8] & 255), i32(w[8] >> 8 & 255)
		p := Part{at = at, u = min(u0, u3), v = min(v0, v3), w = abs(u3 - u0), h = abs(v3 - v0)}
		p.flip = {(x3 < x0) != (u3 < u0), (y3 < y0) != (v3 < v0)}
		if p.w == 0 || p.h == 0 || x0 == x3 || y0 == y3 {
			if at == first {
				return
			}
			continue
		}
		p.clut, p.page = w[2] >> 16 & 0x7fff, w[4] >> 16 & 0x9f
		// Turned over, a side reads from one texel on.
		p.u += p.flip.x ? 1 : 0
		p.v += p.flip.y ? 1 : 0
		p.x, p.y, p.x1, p.y1 = min(x0, x3), min(y0, y3), max(x0, x3), max(y0, y3)
		s := [2]f32{f32(abs(x3 - x0)) / f32(p.w), f32(abs(y3 - y0)) / f32(p.h)}
		scale += s * f32(p.w * p.h)
		hi.x += f32(p.w * p.h)
		// Laid by the port, it says itself where it lies in texels.
		if q, past, ok := exact_whole(at, {w[1], w[3], w[5], w[7]}); ok && q[2] == p.w && q[3] == p.h {
			whole[c.part_n], over = {q[0], q[1]}, past
		} else {
			told = false
		}
		c.parts[c.part_n] = p
		c.part_n += 1
	}
	if c.part_n == 0 {
		return
	}
	scale /= hi.x
	for p in c.parts[:c.part_n] {
		lo = {min(lo.x, f32(p.x)), min(lo.y, f32(p.y))}
	}
	// In texels, one clear all round.
	size: [2]i32
	at: [2][MAX_PARTS]i32
	for k in 0 ..< 2 {
		if told {
			least := max(i32)
			for q in whole[:c.part_n] {least = min(least, q[k])}
			for q, i in whole[:c.part_n] {at[k][i] = q[k] - least + 1}
			continue
		}
		parts_place(c.parts[:c.part_n], k, lo[k], scale[k], at[k][:])
	}
	for &p, i in c.parts[:c.part_n] {
		p.x, p.y = at.x[i], at.y[i]
		size = {max(size.x, p.x + p.w + 1), max(size.y, p.y + p.h + 1)}
	}
	if size.x > CEL_MOST || size.y > CEL_MOST {
		return
	}
	// The texels as numbers of the palettes' distinct colours, 0 clear.
	number: [256]u16
	c.color[0], c.color_n = 0, 1
	have := max(u32)
	cel := c.index[:size.x * size.y]
	mem.zero_slice(cel)
	shaded := g.shade || shade_lies(c.parts[:c.part_n], size.y)
	dark, owner := c.shade[:size.x * size.y], c.owner[:size.x * size.y]
	if shaded {
		mem.zero_slice(dark)
	}
	SHADE :: max(u16)
	black: u32
	// Seen through: all of it, or it is left to the game.
	clear_ := !g.lone && shade >> 24 & 2 != 0
	solid: [256]bool
	bars := clear_ && c.part_n >= 16
	hash := u64(14695981039346656037)
	add :: #force_inline proc(h: ^u64, v: u64) {
		h^ = (h^ ~ v) * 1099511628211
	}
	// As the walk draws them, the later over the earlier.
	for p, part in c.parts[:c.part_n] {
		deep := p.page & 0x80 != 0
		tex_x, tex_y := i32(p.page & 15) * 64, i32(p.page >> 4 & 1) * 256
		if k := p.clut | p.page & 0x80 << 16; k != have {
			have = k
			number = {}
			for i in 0 ..< (deep ? 256 : 16) {
				t := vram_at(i32(p.clut & 63) * 16 + i32(i), i32(p.clut >> 6))^
				solid[i] = t != 0 && t & 0x8000 == 0
				if t == 0 {
					continue
				}
				if shaded && (g.lone ? t & 0x8000 != 0 : shade_entry(p.clut, i, t)) {
					number[i] = SHADE
					black = hi_pixel(t) & 0xffffff | 0xff000000
					continue
				}
				v := hi_pixel(t) & 0xffffff | 0xff000000
				n := 1
				for ; n < c.color_n && c.color[n] != v; n += 1 {}
				if n == c.color_n {
					if n == COLORS {
						return
					}
					c.color[n] = v
					c.color_n += 1
				}
				number[i] = u16(n)
			}
		}
		one: u16
		bars &&= p.w == 8 && p.h == 8
		for y in 0 ..< p.h {
			for x in 0 ..< p.w {
				u, v := (p.u + (p.flip.x ? p.w - 1 - x : x)) & 255, (p.v + (p.flip.y ? p.h - 1 - y : y)) & 255
				i: u16
				if !deep {
					i = vram_at(tex_x + u >> 2, tex_y + v)^ >> u32(u & 3 * 4) & 15
				} else {
					i = vram_at(tex_x + u >> 1, tex_y + v)^ >> u32(u & 1 * 8) & 255
				}
				to := (p.y + y) * size.x + p.x + x
				if shaded || clear_ {
					owner[to] = u16(part)
				}
				if clear_ && solid[i] {
					return
				}
				if k := number[i]; bars && k != 0 {
					bars = one == 0 || one == k
					one = k
				}
				if k := number[i]; k == SHADE {
					dark[to], c.shaded = 255, true
				} else if k != 0 {
					cel[to] = k
				}
			}
		}
		add(&hash, u64(p.u) | u64(p.v) << 16 | u64(p.x) << 32 | u64(p.y) << 48)
		add(&hash, u64(p.w) | u64(p.h) << 16 | (p.flip.x ? 1 << 32 : 0) | (p.flip.y ? 1 << 33 : 0))
	}
	if c.shaded && black != 0 {
		c.shaded = shade_only(cel, dark, size.x, size.y, black)
	}
	for i := 0; i < len(cel); i += 1 {
		add(&hash, u64(cel[i]) | (c.shaded ? u64(dark[i]) << 16 : 0))
	}
	for v in c.color[:c.color_n] {
		add(&hash, u64(v))
	}
	add(&hash, (sprite_ink ? 1 : 0) | u64(sprite_style) << 1 | (clear_ ? 8 : 0) | (bars ? 16 : 0) | (sprite_light > 0 ? 32 : 0) | u64(clamp(sprite_depth, 0, 1) * 100) << 8)
	if !told {
		over = 0
	}
	if over > 0 {
		add(&hash, u64(transmute(u32)scale.x) | u64(transmute(u32)scale.y) << 32)
	}
	if head, ok := c.at[hash]; ok && int(head) / HALF * HALF == c.half {
		c.head, c.ok = head, true
		return
	}
	// Many at once, as a battle begins, would hold the picture up: those past
	// a vblank's share are the game's own until their turn.
	if now := cpu.vblanks(); cel_day != now {
		cel_day, cel_spent = now, 0
	} else if cel_spent > CEL_SHARE {
		return
	}
	t0 := time.tick_now()
	defer {
		spent_add(.Bonecos, t0)
		cel_spent += time.tick_since(t0)
	}
	if c.keep == nil {
		c.keep = vk_sprites(KEEP)
		if c.keep == nil {
			sprite_hd = false
			return
		}
	}
	W, H := size.x * UP, size.y * UP
	need := c.part_n * HEAD_WORDS + int(W * H) + (c.shaded || clear_ ? len(cel) : 0)
	if c.used + need > c.half + HALF {
		c.half = HALF - c.half
		vk_settle()
		c.used = c.half
		for key, head in c.at {
			if int(head) / HALF * HALF == c.half {
				append(&c.gone, key)
			}
		}
		for key in c.gone {
			delete_key(&c.at, key)
		}
		clear(&c.gone)
	}
	c.head = u32(c.used)
	base := u32(c.used + c.part_n * HEAD_WORDS)
	c.used += need
	for p, i in c.parts[:c.part_n] {
		h := Head{base = base, size = {u16(W), u16(H)}, shade = c.shaded || clear_ ? base + u32(W * H) : 0, part = u32(i) | CRISP | (clear_ ? ONCE : 0) | (bars ? LIGHT : 0)}
		from, corner, wide := [2]i32{p.u, p.v}, [2]i32{p.x, p.y}, [2]i32{p.w, p.h}
		for k in 0 ..< 2 {
			// Texel t (its middle at t) of the piece lies at x of the cel:
			// from its left, or from its right turned over.
			// Laid past its sides, it goes on there into what lies beside
			// it, not stretched.
			n := f32(wide[k])
			e := over / max(n * scale[k], 1)
			more := 1 + 2 * e
			if p.flip[k] {
				h.at[k], h.by[k] = UP * (f32(corner[k]) + n + e * n - more * (0.5 - f32(from[k]))), -UP * more
			} else {
				h.at[k], h.by[k] = UP * (f32(corner[k]) - e * n + more * (0.5 - f32(from[k]))), UP * more
			}
		}
		mem.copy(&c.keep[int(c.head) + i * HEAD_WORDS], &h, size_of(Head))
	}
	if clear_ && !c.shaded {
		for &o, i in c.keep[base + u32(W * H):][:len(cel)] {
			o = u32(owner[i]) << 8
		}
	}
	if c.shaded {
		cel_shade(cel, dark, owner, size.x, size.y, c.keep[base + u32(W * H):][:len(cel)])
	}
	if c.big == nil {
		c.big = make([]u32, CEL_MOST * CEL_MOST * UP * UP)
		c.done = make([]u32, CEL_MOST * CEL_MOST * UP * UP)
	}
	// Drawn in memory of ours and handed over whole: the card's (keep) takes a
	// microsecond a line to read back.
	big, out := c.big[:W * H], c.done[:W * H]
	defer copy(c.keep[base:][:W * H], out)
	switch {
	case bars:
		cel_light(cel, size.x, size.y, out)
		c.at[hash] = c.head
		c.ok = true
		return
	}
	switch sprite_style {
	case .Pixel:
		cel_blow(cel, size.x, size.y, out)
	case .Fine:
		cel_undot(cel, size.x, size.y)
		cel_scale(cel, size.x, size.y, big)
		cel_repixel(cel, big, size.x, size.y, out)
	case .Smooth:
		cel_undot(cel, size.x, size.y)
		cel_scale(cel, size.x, size.y, big)
		if sprite_ink {
			cel_ink(big, W, H, out)
		} else {
			copy(out, big)
		}
	}
	if sprite_depth > 0 && !clear_ {
		cel_relief(out, W, H, sprite_style == .Pixel ? UP : sprite_style == .Fine ? UP / 2 : 1)
	}
	c.at[hash] = c.head
	c.ok = true
}

// The shadow a drawing had, gone on under the figure and soft at its edge, how
// dark each texel is with the piece that draws it at << 8.
@(private = "file")
cel_shade :: proc(cel: []u16, shade: []u8, owner: []u16, w, h: i32, out: []u32) #no_bounds_check {
	a, b := hd_cels.soft[0][:w * h], hd_cels.soft[1][:w * h]
	for y in 0 ..< h {
		first, last := w, i32(-1)
		for x in 0 ..< w {
			if shade[y * w + x] != 0 {
				first, last = min(first, x), x
			}
		}
		for x in 0 ..< w {
			i := y * w + x
			a[i] = shade[i] != 0 || cel[i] != 0 && x > first && x < last ? 1 : 0
		}
	}
	for _ in 0 ..< 2 {
		for y in 0 ..< h {
			for x in 0 ..< w {
				i := y * w + x
				b[i] = a[i] * 0.5 + ((x > 0 ? a[i - 1] : 0) + (x < w - 1 ? a[i + 1] : 0)) * 0.25
			}
		}
		for y in 0 ..< h {
			for x in 0 ..< w {
				i := y * w + x
				a[i] = b[i] * 0.5 + ((y > 0 ? b[i - w] : 0) + (y < h - 1 ? b[i + w] : 0)) * 0.25
			}
		}
	}
	// The pieces end where the drawing did: the edge softens inwards.
	for &o, i in out {
		k := clamp((a[i] - 0.3) / 0.6, 0, 1)
		o = u32(k * k * (3 - 2 * k) * 255 + 0.5) | u32(owner[i]) << 8
	}
}

// Put the colour between two in the place of dots of one among the other.
@(private = "file")
cel_undot :: proc(cel: []u16, w, h: i32) #no_bounds_check {
	c := &hd_cels
	clear(&c.mixed)
	from := c.whole[:w * h]
	copy(from, cel)
	for y in 1 ..< h - 1 {
		for x in 1 ..< w - 1 {
			i := y * w + x
			a := from[i]
			if a == 0 {
				continue
			}
			side := [4]u16{from[i - w], from[i + w], from[i - 1], from[i + 1]}
			b := side[0] == side[1] || side[0] == side[2] || side[0] == side[3] ? side[0] : side[1]
			if a == b || b == 0 {
				continue
			}
			n, m := 0, 0
			for v in side {
				n += v == b ? 1 : 0
			}
			for v in ([4]u16{from[i - w - 1], from[i - w + 1], from[i + w - 1], from[i + w + 1]}) {
				m += v == a ? 1 : 0
			}
			if n < 3 || m < 3 {
				continue
			}
			key := u32(min(a, b)) << 16 | u32(max(a, b))
			k, had := c.mixed[key]
			if !had {
				if c.color_n >= COLORS {
					continue
				}
				k = u16(c.color_n)
				p, q := c.color[a], c.color[b]
				c.color[k] = 0xff000000 | ((p ~ q) & 0xfefefe) >> 1 + (p & q) & 0xffffff
				c.color_n += 1
				c.mixed[key] = k
			}
			cel[i] = k
		}
	}
}

// A ring of bars, each of one colour, as shafts of light: soft across, white
// at the heart, strongest at the foot.
@(private = "file")
cel_light :: proc(cel: []u16, w, h: i32, out: []u32) #no_bounds_check {
	REACH :: 2.6 // texels
	c := &hd_cels
	W := w * UP
	for y in 0 ..< h * UP {
		up := 1 - (f32(y) + 0.5) / f32(h * UP)
		foot := math.pow(1 - up, 0.8) * 0.95 + 0.12
		for x in 0 ..< W {
			sum: [3]f32
			at := (f32(x) + 0.5) / UP
			for q in max(i32(at - REACH), 0) ..= min(i32(at + REACH), w - 1) {
				k := cel[y / UP * w + q]
				if k == 0 {
					continue
				}
				v := c.color[k]
				d := abs(f32(q) + 0.5 - at)
				glow := math.exp(-d * d * 0.55) * 0.30
				heart := math.exp(-d * d * 1.8) * 0.13
				colour := [3]f32{f32(v >> 16 & 255), f32(v >> 8 & 255), f32(v & 255)} / 255
				// Purer than the drawing's: light has no grey in it.
				low := min(colour.r, colour.g, colour.b)
				sum += (colour - low * 0.55) * glow + heart
			}
			sum *= foot * 255
			o := [3]u32{u32(min(sum.r, 255)), u32(min(sum.g, 255)), u32(min(sum.b, 255))}
			out[y * W + x] = o == {} ? 0 : 0xff000000 | o.r << 16 | o.g << 8 | o.b
		}
	}
}

// The time redrawing sprites may take of a vblank, and has.
@(private = "file")
CEL_SHARE :: 30 * time.Millisecond
@(private = "file")
cel_day: u64
@(private = "file")
cel_spent: time.Duration

// Volume: the drawing is taken for a relief, round at its outline and at the
// dark lines that part an arm from a body, and lit from above and one side. It
// goes in whole steps, a pixel (CELL of ours) at a time, so it stays a drawing.
@(private = "file")
cel_relief :: proc(out: []u32, W, H, CELL: i32) #no_bounds_check {
	@(static) far, high, soft, many: []f32
	w, h := W / CELL, H / CELL
	n := int(w * h)
	if w < 10 || h < 14 {
		return
	}
	if len(far) < n {
		delete(far)
		delete(high)
		delete(soft)
		delete(many)
		far, high, soft, many = make([]f32, n), make([]f32, n), make([]f32, n), make([]f32, n)
	}
	light :: #force_inline proc(c: u32) -> f32 {
		return f32((c >> 16 & 255) * 77 + (c >> 8 & 255) * 150 + (c & 255) * 29) / 256
	}
	mid := CELL / 2
	unit := f32(CELL) / UP // texels a cell
	reach := clamp(f32(min(W, H)) / UP / 4.5, 4, 13)
	FAR :: 1e6
	for y in 0 ..< h {
		for x in 0 ..< w {
			c := out[(y * CELL + mid) * W + x * CELL + mid]
			i := y * w + x
			if c >> 24 <= 127 {
				far[i] = 0
				continue
			}
			far[i] = FAR
			// A dark line inside.
			own, most := light(c), f32(0)
			if own < 80 {
				k := max(i32(1 / unit), 1)
				for q in ([4][2]i32{{-k, 0}, {k, 0}, {0, -k}, {0, k}}) {
					ax, ay := x + q.x, y + q.y
					if ax >= 0 && ay >= 0 && ax < w && ay < h {
						v := out[(ay * CELL + mid) * W + ax * CELL + mid]
						most = max(most, v >> 24 > 127 ? light(v) : 0)
					}
				}
				if most > own + 45 {
					far[i] = 1.1
				}
			}
		}
	}
	ONE, SLANT := unit, unit * 1.4142
	for y in 0 ..< h {
		for x in 0 ..< w {
			i := y * w + x
			if far[i] == 0 {
				continue
			}
			d := min(far[i], (x > 0 ? far[i - 1] : 0) + ONE, (y > 0 ? far[i - w] : 0) + ONE)
			d = min(d, (x > 0 && y > 0 ? far[i - w - 1] : 0) + SLANT, (x < w - 1 && y > 0 ? far[i - w + 1] : 0) + SLANT)
			far[i] = d
		}
	}
	for y := h - 1; y >= 0; y -= 1 {
		for x := w - 1; x >= 0; x -= 1 {
			i := y * w + x
			if far[i] == 0 {
				continue
			}
			d := min(far[i], (x < w - 1 ? far[i + 1] : 0) + ONE, (y < h - 1 ? far[i + w] : 0) + ONE)
			d = min(d, (x < w - 1 && y < h - 1 ? far[i + w + 1] : 0) + SLANT, (x > 0 && y < h - 1 ? far[i + w - 1] : 0) + SLANT)
			far[i] = d
			t := 1 - min(d / reach, 1)
			high[i] = math.sqrt(1 - t * t) * reach
		}
	}
	for i in 0 ..< n {
		if far[i] == 0 {
			high[i] = 0
		}
	}
	passes := n > 60000 ? 3 : CELL == UP ? 2 : CELL == 1 ? 14 : 6
	// Each with its neighbours that are drawn: how many never changes, and the
	// rest are 0 high. The edge's cells apart, for they lack some.
	share :: #force_inline proc(x, y, w, h: i32) -> f32 #no_bounds_check {
		i := y * w + x
		if far[i] == 0 {
			return 0
		}
		k: f32 = 2
		k += x > 0 && far[i - 1] != 0 ? 1 : 0
		k += x < w - 1 && far[i + 1] != 0 ? 1 : 0
		k += y > 0 && far[i - w] != 0 ? 1 : 0
		k += y < h - 1 && far[i + w] != 0 ? 1 : 0
		return 1 / k
	}
	for y in 0 ..< h {
		for x in 0 ..< w {
			many[y * w + x] = share(x, y, w, h)
		}
	}
	one :: #force_inline proc(x, y, w, h: i32) -> f32 #no_bounds_check {
		i := y * w + x
		sum := high[i] * 2
		sum += x > 0 ? high[i - 1] : 0
		sum += x < w - 1 ? high[i + 1] : 0
		sum += y > 0 ? high[i - w] : 0
		sum += y < h - 1 ? high[i + w] : 0
		return sum * many[i]
	}
	V :: #simd[8]f32
	load :: #force_inline proc(a: []f32, i: i32) -> V #no_bounds_check {
		return intrinsics.unaligned_load((^V)(&a[i]))
	}
	for _ in 0 ..< passes {
		for y in 0 ..< h {
			x := i32(0)
			if y > 0 && y < h - 1 {
				soft[y * w] = one(0, y, w, h)
				for x = 1; x + 8 < w; x += 8 {
					i := y * w + x
					sum := load(high, i) * 2 + load(high, i - 1) + load(high, i + 1) + load(high, i - w) + load(high, i + w)
					intrinsics.unaligned_store((^V)(&soft[i]), sum * load(many, i))
				}
			}
			for ; x < w; x += 1 {
				soft[y * w + x] = one(x, y, w, h)
			}
		}
		high, soft = soft, high
	}
	LX, LY, LZ :: 0.48, 0.58, 0.66
	side := f32(sprite_light)
	amount := f32(sprite_depth)
	at :: #force_inline proc(a: []f32, far: []f32, w, h, x, y, own: i32) -> f32 #no_bounds_check {
		i := y * w + x
		return x < 0 || y < 0 || x >= w || y >= h || far[i] == 0 ? a[own] - 0.6 : a[i]
	}
	for y in 0 ..< h {
		for x in 0 ..< w {
			i := y * w + x
			if far[i] == 0 {
				continue
			}
			gx := (at(high, far, w, h, x + 1, y, i) - at(high, far, w, h, x - 1, y, i)) / (2 * unit)
			gy := (at(high, far, w, h, x, y + 1, i) - at(high, far, w, h, x, y - 1, i)) / (2 * unit)
			l := 1 / math.sqrt(gx * gx + gy * gy + 1)
			s := (-gx * LX * side + gy * LY + LZ) * l - LZ
			// Steps: full shade, shade, as drawn, light.
			mul, add := [3]f32{1, 1, 1}, f32(0)
			if CELL == 1 {
				if s < 0 {
					k := clamp(-s * 1.1, 0, 1)
					mul = {1 - 0.55 * k, 1 - 0.62 * k, 1 - 0.42 * k}
				} else {
					add = min(s * 1.0, 0.3)
				}
			} else {
				switch {
				case s < -0.40:
					mul = {0.60, 0.53, 0.70}
				case s < -0.13:
					mul = {0.79, 0.74, 0.86}
				case s > 0.15 && far[i] < min(reach * 0.55, 3.2):
					add = 0.20
				}
			}
			for j in y * CELL ..< (y + 1) * CELL {
				for q in x * CELL ..< (x + 1) * CELL {
					o := &out[j * W + q]
					c := o^
					if c >> 24 == 0 {
						continue
					}
					v := [3]f32{f32(c >> 16 & 255), f32(c >> 8 & 255), f32(c & 255)}
					// Light deepens the drawing's own colour; a line stays a line.
					hold := clamp((light(c) - 26) / 60, 0, 1)
					v *= 1 - (1 - mul) * amount
					v *= 1 + [3]f32{1.25, 1.1, 0.75} * add * amount * hold
					o^ = c & 0xff000000 | u32(clamp(v.r, 0, 255)) << 16 | u32(clamp(v.g, 0, 255)) << 8 | u32(clamp(v.b, 0, 255))
				}
			}
		}
	}
}

// The cel's own pixels, each UP on a side.
@(private = "file")
cel_blow :: proc(cel: []u16, w, h: i32, out: []u32) #no_bounds_check {
	W := w * UP
	for y in 0 ..< h {
		row := out[y * UP * W:][:W]
		for x in 0 ..< w {
			slice.fill(row[x * UP:][:UP], hd_cels.color[cel[y * w + x]])
		}
		for k in i32(1) ..< UP {
			copy(out[(y * UP + k) * W:][:W], row)
		}
	}
}

// The scaled cel (big, w * UP by h * UP) in pixels half the size of the
// drawing's, each the one of the drawing's colours round there that comes
// nearest, with its lines of ink a pixel wide.
@(private = "file")
cel_repixel :: proc(cel: []u16, big: []u32, w, h: i32, out: []u32) #no_bounds_check {
	HALF_UP :: UP / 2
	c := &hd_cels
	W, H, WB := w * 2, h * 2, w * UP
	// Over the scaled cel, whose pixels are read before they are written.
	fine := big[:W * H]
	for y in 0 ..< H {
		for x in 0 ..< W {
			sum: [4]i32
			for j in 0 ..< i32(HALF_UP) {
				for i in 0 ..< i32(HALF_UP) {
					v := big[(y * HALF_UP + j) * WB + x * HALF_UP + i]
					a := i32(v >> 24)
					sum += {i32(v >> 16 & 255) * a, i32(v >> 8 & 255) * a, i32(v & 255) * a, a}
				}
			}
			// Half covered: the drawing's own.
			own := c.color[cel[(y / 2) * w + x / 2]]
			solid := sum.a > 128 * HALF_UP * HALF_UP || sum.a == 128 * HALF_UP * HALF_UP && own != 0
			best: u32
			if solid {
				mean := 0xff000000 | u32(sum.r / sum.a) << 16 | u32(sum.g / sum.a) << 8 | u32(sum.b / sum.a)
				least := max(f32)
				for dy in i32(-1) ..= 1 {
					for dx in i32(-1) ..= 1 {
						qx, qy := x / 2 + dx, y / 2 + dy
						if qx < 0 || qy < 0 || qx >= w || qy >= h {
							continue
						}
						v := c.color[cel[qy * w + qx]]
						if v == 0 {
							continue
						}
						d := color_apart(v, mean) - (dx == 0 && dy == 0 ? 1 : 0)
						if d < least {
							least, best = d, v
						}
					}
				}
			}
			fine[y * W + x] = best
		}
	}
	at :: #force_inline proc(fine: []u32, w, h, x, y: i32) -> u32 #no_bounds_check {
		return x < 0 || y < 0 || x >= w || y >= h ? 0 : fine[y * w + x]
	}
	light :: #force_inline proc(c: u32) -> i32 {
		return i32((c >> 16 & 255) * 77 + (c >> 8 & 255) * 150 + (c & 255) * 29) >> 8
	}
	RIM :: 0.62
	INNER :: 0.34
	for y in 0 ..< H {
		for x in 0 ..< W {
			v := fine[y * W + x]
			if sprite_ink && v != 0 {
				k: f32
				side := [4]u32{at(fine, W, H, x - 1, y), at(fine, W, H, x + 1, y), at(fine, W, H, x, y - 1), at(fine, W, H, x, y + 1)}
				if side[0] == 0 || side[1] == 0 || side[2] == 0 || side[3] == 0 {
					k = RIM
				} else {
					most: i32
					for q in side {
						most = max(most, light(q))
					}
					k = clamp(f32(most - light(v) - 60) / 80, 0, 1) * INNER
				}
				if k > 0 {
					r, g, b := f32(v >> 16 & 255), f32(v >> 8 & 255), f32(v & 255)
					v = 0xff000000 | u32(r * (1 - 0.65 * k) + 0.5) << 16 | u32(g * (1 - 0.72 * k) + 0.5) << 8 | u32(b * (1 - 0.6 * k) + 0.5)
				}
			}
			for j in 0 ..< i32(HALF_UP) {
				for i in 0 ..< i32(HALF_UP) {
					out[(y * HALF_UP + j) * WB + x * HALF_UP + i] = v
				}
			}
		}
	}
}

// Copy a scaled cel with its lines drawn in.
@(private = "file")
cel_ink :: proc(from: []u32, w, h: i32, out: []u32) #no_bounds_check {
	RIM :: 0.75
	INNER :: 0.5
	light :: #force_inline proc(c: u32) -> i32 {
		return c >> 24 > 127 ? i32((c >> 16 & 255) * 77 + (c >> 8 & 255) * 150 + (c & 255) * 29) >> 8 : 0
	}
	at :: #force_inline proc(from: []u32, w, h, x, y: i32) -> u32 #no_bounds_check {
		return x < 0 || y < 0 || x >= w || y >= h ? 0 : from[y * w + x]
	}
	clear_at :: #force_inline proc(from: []u32, w, h, x, y: i32) -> bool {
		return at(from, w, h, x, y) >> 24 <= 127
	}
	for y in 0 ..< h {
		for x in 0 ..< w {
			i := y * w + x
			c := from[i]
			if c >> 24 <= 127 {
				out[i] = c
				continue
			}
			k: f32
			switch {
			case clear_at(from, w, h, x - 1, y) || clear_at(from, w, h, x + 1, y) || clear_at(from, w, h, x, y - 1) || clear_at(from, w, h, x, y + 1):
				k = RIM
			case clear_at(from, w, h, x - 1, y - 1) || clear_at(from, w, h, x + 1, y - 1) || clear_at(from, w, h, x - 1, y + 1) || clear_at(from, w, h, x + 1, y + 1):
				k = RIM * 0.8
			case clear_at(from, w, h, x - 2, y) || clear_at(from, w, h, x + 2, y) || clear_at(from, w, h, x, y - 2) || clear_at(from, w, h, x, y + 2):
				k = RIM * 0.2
			case:
				most: i32
				for dy in i32(-1) ..= 1 {
					for dx in i32(-1) ..= 1 {
						most = max(most, light(from[(y + dy) * w + x + dx]))
					}
				}
				k = clamp(f32(most - light(c) - 60) / 80, 0, 1) * INNER
			}
			if k > 0 {
				r, g, b := f32(c >> 16 & 255), f32(c >> 8 & 255), f32(c & 255)
				c = c & 0xff000000 | u32(r * (1 - 0.65 * k) + 0.5) << 16 | u32(g * (1 - 0.72 * k) + 0.5) << 8 | u32(b * (1 - 0.6 * k) + 0.5)
			}
			out[i] = c
		}
	}
}

// Where the pieces lie in texels along axis k. A scaled sprite's corners are
// rounded to the screen's pixels, so a piece's own corner can be a texel off:
// pieces that touch on the screen are set side by side.
@(private = "file")
parts_place :: proc(parts: []Part, k: int, lo, scale: f32, at: []i32) {
	span :: proc(p: Part, k: int) -> (a, b, n: i32) {
		return k == 0 ? p.x : p.y, k == 0 ? p.x1 : p.y1, k == 0 ? p.w : p.h
	}
	if abs(scale - 1) < 0.01 {
		for p, i in parts {
			a, _, _ := span(p, k)
			at[i] = i32(math.round((f32(a) - lo) / scale)) + 1
		}
		return
	}
	placed: [MAX_PARTS]bool
	least := max(i32)
	for _ in parts {
		who, where_ := -1, i32(0)
		find: for p, i in parts {
			if placed[i] {
				continue
			}
			a, b, n := span(p, k)
			c, d, _ := span(p, 1 - k)
			guess := (f32(a) - lo) / scale + 1
			if who < 0 {
				who, where_ = i, i32(math.round(guess))
			}
			for q, j in parts {
				if !placed[j] {
					continue
				}
				qa, qb, qn := span(q, k)
				qc, qd, _ := span(q, 1 - k)
				if min(d, qd) - max(c, qc) < 2 {
					continue
				}
				to: i32
				if abs(qb - a) <= 1 {
					to = at[j] + qn
				} else if abs(qa - b) <= 1 {
					to = at[j] - n
				} else {
					continue
				}
				if abs(f32(to) - guess) < 1.6 {
					who, where_ = i, to
					break find
				}
			}
		}
		placed[who], at[who] = true, where_
		least = min(least, where_)
	}
	for &v in at[:len(parts)] {
		v += 1 - least
	}
}

// How far two colours look apart, 0 .. 255: brightness and the two hues'
// differences, by how opaque both are.
@(private = "file")
color_apart :: proc(a, b: u32) -> f32 {
	if a == b {
		return 0
	}
	if a == 0 || b == 0 {
		return 255
	}
	r := f32(i32(a >> 16 & 255) - i32(b >> 16 & 255))
	g := f32(i32(a >> 8 & 255) - i32(b >> 8 & 255))
	l := f32(i32(a & 255) - i32(b & 255))
	KB :: 0.0593
	KR :: 0.2627
	y := KR * r + (1 - KB - KR) * g + KB * l
	cb, cr := 0.5 / (1 - f32(KB)) * (l - y), 0.5 / (1 - f32(KR)) * (r - y)
	return math.sqrt(y * y + cb * cb + cr * cr)
}

// n / d of `over` on `back`, by their opacity.
@(private = "file")
color_mix :: proc(over, back: u32, n, d: i32) -> u32 {
	wo, wb := f32(over >> 24) * f32(n), f32(back >> 24) * f32(d - n)
	all := wo + wb
	if all <= 0 {
		return 0
	}
	o := u32(all / f32(d) + 0.5) << 24
	for s := u32(0); s < 24; s += 8 {
		o |= u32((f32(over >> s & 255) * wo + f32(back >> s & 255) * wb) / all + 0.5) << s
	}
	return o
}

// Scale the w x h cel of colour numbers by UP into out. Each corner where
// four pixels meet is blended along the diagonal the pixels round it follow
// more; how far the blend runs into a pixel (a line of slope 1, 1/2, 2 or a
// rounded corner) is told by its neighbours.
@(private = "file")
cel_scale :: proc(cel: []u16, w, h: i32, out: []u32) #no_bounds_check {
	c := &hd_cels
	N := c.color_n
	for i in 0 ..< N {
		for k in i ..< N {
			d := color_apart(c.color[i], c.color[k])
			c.apart[i * N + k], c.apart[k * N + i] = d, d
		}
	}
	at :: #force_inline proc(cel: []u16, w, h, x, y: i32) -> int #no_bounds_check {
		return x < 0 || y < 0 || x >= w || y >= h ? 0 : int(cel[y * w + x])
	}
	apart :: #force_inline proc(N, a, b: int) -> f32 #no_bounds_check {
		return hd_cels.apart[a * N + b]
	}
	SAME :: 30
	// Two bits a corner: left top, right top, right bottom, left bottom; 1 a
	// blend, 2 one that stands out.
	blend := c.blend[:w * h]
	mem.zero_slice(blend)
	note :: #force_inline proc(blend: []u8, w, h, x, y: i32, v: u8, shift: u32) #no_bounds_check {
		if v != 0 && x >= 0 && y >= 0 && x < w && y < h {
			blend[y * w + x] |= v << shift
		}
	}
	for y in i32(-1) ..< h {
		for x in i32(-1) ..< w {
			f, g, j, k := at(cel, w, h, x, y), at(cel, w, h, x + 1, y), at(cel, w, h, x, y + 1), at(cel, w, h, x + 1, y + 1)
			if f == g && j == k || f == j && g == k {
				continue
			}
			jg := apart(N, at(cel, w, h, x - 1, y + 1), f) + apart(N, f, at(cel, w, h, x + 1, y - 1)) + apart(N, at(cel, w, h, x, y + 2), k) + apart(N, k, at(cel, w, h, x + 2, y)) + 4 * apart(N, j, g)
			fk := apart(N, at(cel, w, h, x - 1, y), j) + apart(N, j, at(cel, w, h, x + 1, y + 2)) + apart(N, at(cel, w, h, x, y - 1), g) + apart(N, g, at(cel, w, h, x + 2, y + 1)) + 4 * apart(N, f, k)
			if jg < fk {
				v := u8(3.6 * jg < fk ? 2 : 1)
				note(blend, w, h, x, y, f != g && f != j ? v : 0, 4)
				note(blend, w, h, x + 1, y + 1, k != j && k != g ? v : 0, 0)
			} else if fk < jg {
				v := u8(3.6 * fk < jg ? 2 : 1)
				note(blend, w, h, x, y + 1, j != f && j != k ? v : 0, 2)
				note(blend, w, h, x + 1, y, g != f && g != k ? v : 0, 6)
			}
		}
	}
	for y in 0 ..< h {
		for x in 0 ..< w {
			e := at(cel, w, h, x, y)
			o: [UP][UP]u32
			for &row in o {
				row = c.color[e]
			}
			if marks := blend[y * w + x]; marks != 0 {
				for turn in 0 ..< 4 {
					corner_blend(cel, w, h, x, y, e, marks, turn, &o)
				}
			}
			for i in 0 ..< UP {
				copy(out[(y * UP + i32(i)) * w * UP + x * UP:][:UP], o[i][:])
			}
		}
	}

	corner_blend :: proc(cel: []u16, w, h, x, y: i32, e: int, marks: u8, turn: int, o: ^[UP][UP]u32) #no_bounds_check {
		N := hd_cels.color_n
		SHIFT := [4]u32{4, 2, 0, 6}
		mark := marks >> SHIFT[turn] & 3
		if mark == 0 {
			return
		}
		right, left := marks >> SHIFT[(turn + 1) & 3] & 3, marks >> SHIFT[(turn + 3) & 3] & 3
		// The pixel dx, dy away, with this corner turned to the right bottom.
		near :: #force_inline proc(cel: []u16, w, h, x, y: i32, turn: int, dx, dy: i32) -> int {
			switch turn {
			case 0:
				return at(cel, w, h, x + dx, y + dy)
			case 1:
				return at(cel, w, h, x + dy, y - dx)
			case 2:
				return at(cel, w, h, x - dx, y - dy)
			}
			return at(cel, w, h, x - dy, y + dx)
		}
		b, cc, d := near(cel, w, h, x, y, turn, 0, -1), near(cel, w, h, x, y, turn, 1, -1), near(cel, w, h, x, y, turn, -1, 0)
		f, g := near(cel, w, h, x, y, turn, 1, 0), near(cel, w, h, x, y, turn, -1, 1)
		hh, i := near(cel, w, h, x, y, turn, 0, 1), near(cel, w, h, x, y, turn, 1, 1)
		same :: #force_inline proc(N, a, b: int) -> bool {
			return apart(N, a, b) < SAME
		}
		line := true
		if mark < 2 {
			switch {
			case right != 0 && !same(N, e, g), left != 0 && !same(N, e, cc):
				line = false
			case !same(N, e, i) && same(N, g, hh) && same(N, hh, i) && same(N, i, f) && same(N, f, cc):
				line = false
			}
		}
		px := hd_cels.color[apart(N, e, f) <= apart(N, e, hh) ? f : hh]
		put :: #force_inline proc(o: ^[UP][UP]u32, turn: int, r, k: int, px: u32, n, d: i32) {
			p: ^u32
			switch turn {
			case 0:
				p = &o[r][k]
			case 1:
				p = &o[UP - 1 - k][r]
			case 2:
				p = &o[UP - 1 - r][UP - 1 - k]
			case:
				p = &o[k][UP - 1 - r]
			}
			p^ = n == d ? px : color_mix(px, p^, n, d)
		}
		if !line {
			put(o, turn, 3, 3, px, 68, 100)
			put(o, turn, 3, 2, px, 9, 100)
			put(o, turn, 2, 3, px, 9, 100)
			return
		}
		fg, hc := apart(N, f, g), apart(N, hh, cc)
		shallow := 2.2 * fg <= hc && e != g && d != g
		steep := 2.2 * hc <= fg && e != cc && b != cc
		if shallow {
			put(o, turn, 3, 0, px, 1, 4)
			put(o, turn, 3, 1, px, 3, 4)
			put(o, turn, 3, 2, px, 1, 1)
		}
		if steep {
			put(o, turn, 0, 3, px, 1, 4)
			put(o, turn, 1, 3, px, 3, 4)
			put(o, turn, 2, 3, px, 1, 1)
		}
		switch {
		case shallow && steep:
			put(o, turn, 2, 2, px, 1, 3)
		case shallow:
			put(o, turn, 2, 2, px, 1, 4)
			put(o, turn, 2, 3, px, 3, 4)
		case steep:
			put(o, turn, 2, 2, px, 1, 4)
			put(o, turn, 3, 2, px, 3, 4)
		case:
			put(o, turn, 3, 2, px, 1, 2)
			put(o, turn, 2, 3, px, 1, 2)
		}
		put(o, turn, 3, 3, px, 1, 1)
	}
}
