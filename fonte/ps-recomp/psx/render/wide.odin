// Widescreen (not a PS1 feature): the hi-res target's frame buffers hold a
// wider view than VRAM's, squeezed across by 3/4 about the screen's middle,
// which the host shows stretched back to 16:9. A frame buffer 320 pixels wide
// so holds 426 2/3 of them: the PS1's picture in the middle and, past its
// sides, what the game drew there and the PS1 cut off. VRAM itself, and every
// other part of the hi-res target, stay as the PS1 has them.
//
// Everything drawn into a frame buffer goes through the squeeze: polygons,
// rectangles and lines by their corners, uploads by the pixel (nothing at the
// sides: black). A fill of a frame buffer's whole width, and a flat polygon
// or rectangle across all of it (a fade, a letterbox bar), take the sides
// too. What a pixel samples (its texels, depth, masks, see-through) is worked
// out at its place before the squeeze (wide_at, shaders/hi_draw.glsl's
// F_WIDE).
package psx_render

import "core:math"
import cpu "../cpu"
import gte "../gte"

// The game's two frame buffers of w x h, at VRAM column x and rows 0 and
// `pitch`: set by the game's port. `on` asks for the wide picture; it applies
// with a hi-res target (wide_live).
wide: struct {
	on:         bool,
	x, w, h:    i32,
	pitch:      i32,
	// The display mode's width (gpu_io's update_display): in another than
	// w the area holds something else (640 across: one picture).
	shown:      i32,
	// How far the view is squeezed: num / den, den a power of two (1 << by).
	num, den:   i32,
	by:         u32,
} = {
	num = 3,
	den = 4,
	by  = 2,
}

// The shapes a wide picture comes in.
Wide_Shape :: enum u8 {
	W16_9, // 3 / 4 of 4:3
	W21_9, // 64:27, 9 / 16 of it
}

wide_shape :: proc(s: Wide_Shape) {
	switch s {
	case .W16_9:
		wide.num, wide.den, wide.by = 3, 4, 2
	case .W21_9:
		wide.num, wide.den, wide.by = 9, 16, 4
	}
}

// Width by height of the shape in use.
wide_aspect :: proc() -> (w, h: i32) {
	return wide.by == 2 ? 16 : 64, wide.by == 2 ? 9 : 27
}

// How many VRAM pixels across a squeezed one stands for, and back.
@(private)
wide_open :: #force_inline proc() -> f32 {
	return f32(wide.den) / f32(wide.num)
}
@(private)
wide_squeeze :: #force_inline proc() -> f32 {
	return f32(wide.num) / f32(wide.den)
}

// VRAM pixels past each side of a frame buffer the wide view shows, rounded
// up (320 / 6 at 16:9), 0 when it is off: for the game's culling.
wide_margin :: proc() -> i32 {
	return wide_live() ? (wide.w * (wide.den - wide.num) + 2 * wide.num - 1) / (2 * wide.num) : 0
}

wide_live :: #force_inline proc() -> bool {
	return wide.on && wide.shown == wide.w && wide.w > 0 && target_count == 2
}

// The vblank a menu was last laid out over the whole wide view: it is not cut
// at the PS1's sides for the next few.
wide_use: u64
@(private)
WIDE_USE_VBLANKS :: 4

// Whether the VRAM area x, y, w x h is one frame buffer, whole across, and
// shown wide.
wide_shows :: proc(x, y, w, h: i32) -> bool {
	return wide_live() && x == wide.x && w == wide.w && wide_rows(y, y + h - 1)
}

// Whether VRAM row y of the hi-res target is a wide frame buffer's between
// columns wide.x and wide.x + wide.w.
@(private)
wide_row :: #force_inline proc(y: i32) -> bool {
	return wide_live() && wide_rows(y, y)
}

// Whether VRAM rows y1 ..= y2 are one frame buffer's.
@(private)
wide_rows :: #force_inline proc(y1, y2: i32) -> bool {
	top := y1 >= wide.pitch ? wide.pitch : 0
	return y1 >= top && y2 < top + wide.h
}

// Whether the drawing area of st lies in the frame buffers.
@(private)
wide_draws :: #force_inline proc(st: ^Draw_State) -> bool {
	return(
		wide_live() &&
		st.x1 >= wide.x &&
		st.x2 < wide.x + wide.w &&
		wide_rows(st.y1, st.y2) \
	)
}

// The middle column the squeeze holds still.
@(private)
wide_mid :: #force_inline proc() -> i32 {
	return wide.x + wide.w / 2
}

// The first target pixel (at shift k) whose middle lies at or past VRAM
// column x's left edge.
@(private)
wide_px :: #force_inline proc(k: u32, x: i32) -> i32 {
	c := wide_mid()
	e := ((x - c) * wide.num) << k // den-ths of a target pixel
	return c << k - ((wide.den / 2 - e) >> wide.by)
}

// The VRAM column target pixel px's middle lies in (wide_px's inverse); it
// may lie past the frame buffer's sides.
@(private)
wide_col :: #force_inline proc(k: u32, px: i32) -> i32 {
	c := wide_mid()
	return c + math.floor_div((2 * (px - c << k) + 1) * (wide.den / 2), wide.num << k)
}

// Column sx in sixteenths, squeezed.
@(private)
wide_sx :: #force_inline proc(sx: i32) -> i32 {
	c := wide_mid() * 16
	return c + ((sx - c) * wide.num) >> wide.by
}

// VRAM column x (in pixels) of the pixel at squeezed column at.
@(private)
wide_at :: #force_inline proc(at: f32) -> f32 {
	c := f32(wide_mid())
	return c + (at - c) * wide_open()
}

// The target pixels a drawing area's columns x1 ..= x2 take: one reaching a
// side of the frame buffer takes what the wide view shows past it.
// A screen of the game's own width is up, with no picture to fill the sides.
wide_shut: bool

@(private)
wide_clip :: #force_inline proc(k: u32, st: ^Draw_State) -> (i32, i32) {
	if st.tight {
		return wide_px(k, st.x1), wide_px(k, st.x2 + 1) - 1
	}
	return wide_sides(k, st)
}

// The VRAM columns a line may be drawn at: past the frame buffer's sides
// where the drawing area takes them.
@(private)
wide_line :: #force_inline proc(st: ^Draw_State) -> (i32, i32) {
	lo, hi := st.x1, st.x2
	if st.wide && !st.tight {
		if lo <= wide.x {lo = wide.x - wide_margin() + 1}
		if hi >= wide.x + wide.w - 1 {hi = wide.x + wide.w + wide_margin() - 2}
	}
	return lo, hi
}

// wide_clip for what always takes the sides.
@(private)
wide_sides :: #force_inline proc(k: u32, st: ^Draw_State) -> (i32, i32) {
	x1, x2 := st.x1, st.x2
	a := x1 <= wide.x ? wide.x << k : wide_px(k, x1)
	b := x2 >= wide.x + wide.w - 1 ? (wide.x + wide.w) << k - 1 : wide_px(k, x2 + 1) - 1
	return a, b
}

// Whether columns x1 ..= x2 run across a whole frame buffer.
@(private)
wide_across :: #force_inline proc(x1, x2: i32) -> bool {
	return x1 <= wide.x && x2 >= wide.x + wide.w - 1
}

// The VRAM column hi-res pixel px of VRAM row vy copies when the target is
// made from VRAM; false for a wide view's empty sides.
@(private)
wide_from :: #force_inline proc(k: u32, px, vy: i32) -> (x: i32, ok: bool) {
	if !wide_row(vy) || px < wide.x << k || px >= (wide.x + wide.w) << k {
		return px >> k, true
	}
	x = wide_col(k, px)
	return x, x >= wide.x && x < wide.x + wide.w
}

// Write VRAM pixels px, uploaded to row y from column x, into the hi-res
// target's wide frame buffer; x ..< x + len(px) lies in it. An upload of
// the buffer's whole width blacks out the sides.
@(private)
wide_put :: proc(t: ^Target, x, y: i32, px: []u16) #no_bounds_check {
	k := t.shift
	n := i32(1) << k
	row := (y << k) * t.w
	for dy in 0 ..< n {
		line := t.rgb[row + dy * t.w:][:t.w]
		if x == wide.x && i32(len(px)) >= wide.w {
			for i in wide.x << k ..< wide_px(k, x) {line[i] = 0}
			for i in wide_px(k, x + wide.w) ..< (wide.x + wide.w) << k {line[i] = 0}
		}
		at := wide_px(k, x)
		for c, i in px {
			end := wide_px(k, x + i32(i) + 1)
			h := hi_pixel(c)
			for ; at < end; at += 1 {
				line[at] = h
			}
		}
	}
}

// The frame buffers' first and last columns.
@(private)
wide_area :: #force_inline proc() -> [2]i32 {
	return {wide.x, wide.x + wide.w - 1}
}

// Carry the corners of a flat polygon without depth that runs across the
// whole screen (a fade, a menu's backdrop) past the wide view's sides;
// whether it does.
@(private)
wide_spread :: proc(vs: []Vertex) -> bool {
	lo, hi := max(i32), min(i32)
	for v in vs {
		lo, hi = min(lo, v.x), max(hi, v.x)
	}
	// A polygon's right edge is not drawn: one ending on the last column
	// leaves that to the border.
	if lo > wide.x || hi < wide.x + wide.w - 1 {
		return false
	}
	for &v in vs {
		if v.x <= wide.x {
			v.x = min(v.x, wide.x - wide_margin())
		} else if v.x >= wide.x + wide.w - 1 {
			v.x = max(v.x, wide.x + wide.w + wide_margin())
		} else {
			continue
		}
		v.sx = v.x * gte.SUB_PIXEL
	}
	return true
}

// The light round a dragon taking shape: a round wall seen from inside, laid
// as columns of one pattern side by side over the middle of the screen, the
// pattern lower the farther out, the first and the last column dying to black
// at BEAM_SIDES. In the wide view that dark would be a margin with a bright
// scene in it, so there the wall goes on past it; and its columns, each flat
// on the console, take the curve.
@(private = "file")
BEAM_SIDES :: [2]i32{48, 272}
@(private = "file")
BEAM_COLUMN :: 14
// The pattern repeats after as many texels, a column's height; it lies there
// twice.
@(private = "file")
BEAM_TALL :: 64
// How much lower the pattern lies in each column than in the middle one.
@(private = "file")
BEAM_LOWER := [16]i32{8, 6, 4, 3, 2, 1, 0, 0, 0, 0, 0, 1, 2, 3, 4, 6}

@(private = "file")
beam_seen: u64

// Whether the polygon is a column of that wall.
@(private)
beam_part :: proc(vs: ^[4]Vertex) -> bool {
	a, b := vs[0].x - gpu.off_x, vs[1].x - gpu.off_x
	if b - a != BEAM_COLUMN || a < BEAM_SIDES[0] || b > BEAM_SIDES[1] || (a - BEAM_SIDES[0]) % BEAM_COLUMN != 0 {
		return false
	}
	if vs[2].x != vs[0].x || vs[3].x != vs[1].x || vs[0].y != vs[1].y || vs[2].y != vs[3].y || vs[2].y - vs[0].y != BEAM_TALL {
		return false
	}
	if vs[0].v != vs[1].v || vs[2].v != vs[3].v || vs[0].r != vs[2].r || vs[1].r != vs[3].r {
		return false
	}
	l, r := vs[0].r | vs[0].g | vs[0].b <= 1, vs[1].r | vs[1].g | vs[1].b <= 1
	if a == BEAM_SIDES[0] && l && !r || b == BEAM_SIDES[1] && r && !l {
		beam_seen = cpu.vblanks()
		return true
	}
	return beam_seen != 0 && cpu.vblanks() - beam_seen <= 4 && !l && !r && a > BEAM_SIDES[0] && b < BEAM_SIDES[1]
}

// Draw a column of it, and the wall on from the first and the last past the
// wide view's sides.
@(private)
beam_draw :: proc(t: ^Target, e: ^Plot_Env, m: ^Prim_Mode, vs: [4]Vertex) {
	ps := vs
	a := vs[0].x - gpu.off_x
	base := vs[0].v - BEAM_LOWER[(a - BEAM_SIDES[0]) / BEAM_COLUMN]
	side: i32
	switch a {
	case BEAM_SIDES[0]:
		side = -1
	case BEAM_SIDES[1] - BEAM_COLUMN:
		side = 1
	}
	if side != 0 {
		near, far := side < 0 ? 1 : 0, side < 0 ? 0 : 1
		for k in ([2]int{0, 2}) {
			ps[far + k].r, ps[far + k].g, ps[far + k].b = ps[near + k].r, ps[near + k].g, ps[near + k].b
		}
	}
	for _ in 0 ..< 64 {
		top: [2]i32
		for &v, i in top {
			d := f32(ps[i].x - gpu.off_x - (BEAM_SIDES[0] + BEAM_SIDES[1]) / 2)
			v = base + i32(d * d * (8.0 / (105 * 105)) + 0.5)
		}
		// In halves, each taken from where the pattern has all of it: it is
		// two repeats tall.
		mid := (ps[0].y + ps[2].y) / 2
		for half in i32(0) ..< 2 {
			at := top + half * BEAM_TALL / 2
			for max(at[0], at[1]) >= BEAM_TALL * 3 / 2 {
				at -= BEAM_TALL
			}
			qs := ps
			for &v, i in qs {
				low := i32(i >> 1)
				v.v = at[i & 1] + low * BEAM_TALL / 2
				if low != half {
					v.y, v.sy = mid, mid * gte.SUB_PIXEL
				}
			}
			level_group(t.vk)
			draw_triangle(t, e, m, qs[0], qs[1], qs[2])
			draw_triangle(t, e, m, qs[1], qs[2], qs[3])
			level_group(false)
		}
		if side == 0 || side < 0 && ps[0].x < wide.x - wide_margin() || side > 0 && ps[1].x > wide.x + wide.w + wide_margin() {
			return
		}
		for &v in ps {
			v.x += side * BEAM_COLUMN
			v.sx += side * BEAM_COLUMN * gte.SUB_PIXEL
		}
	}
}

// The vblank a frame buffer was last filled across.
@(private)
wide_cleared: u64

// Vblanks after which a game that clears each picture just before drawing it
// did not clear this one.
@(private)
WIDE_FEED_VBLANKS :: 1

// Whether a draw under st takes its texels from a frame buffer while the
// pictures are no longer cleared: each is then made from the one before, as
// the swirl into a battle, over the whole screen. Its picture is the PS1's
// 4:3, which is stretched over the wide view instead of squeezed, or the
// sides would keep the scene it swept away.
@(private)
wide_feeds :: proc(st: ^Draw_State) -> bool {
	return st.tp == 2 && st.tex_x < wide.x + wide.w && cpu.vblanks() - wide_cleared > WIDE_FEED_VBLANKS
}

// VRAM pixels after which a sky repeats: the game lays it as sprites over
// 256 columns and again from there to the screen's right side.
@(private)
WIDE_SKY :: 256
// Vblanks a sky is still taken for one after its last band.
@(private = "file")
SKY_VBLANKS :: 30

// The page and palette of the sky drawn last, and when.
@(private = "file")
sky: struct {
	at, clut: [2]i32,
	seen:     u64,
}

// A painted view behind the map (mountains, a sea) that starts at the screen's
// left side: a large sprite of a page of its own, and the small ones under it.
@(private = "file")
scenery: struct {
	at, clut: [2]i32,
	seen:     u64,
}

// How the wide view goes on past the screen's left side with the sprite m, a
// part of such a view: 0 not at all, 1 turned over at the edge, 2 repeated.
@(private)
wide_scenery :: proc(st: ^Draw_State, m: ^Prim_Mode, x, w, h: i32) -> int {
	if m.semi || x != wide.x || st.tw_mask_x != 0 || st.tp != 1 {
		return 0
	}
	at, clut := [2]i32{st.tex_x, st.tex_y}, [2]i32{m.clut_x, m.clut_y}
	if w >= 200 && h >= 80 {
		scenery.at, scenery.clut, scenery.seen = at, clut, cpu.vblanks()
		return 1
	}
	if w > 64 || scenery.seen == 0 || scenery.at != at || scenery.clut != clut || cpu.vblanks() - scenery.seen >= SKY_VBLANKS {
		return 0
	}
	return 2
}

// Whether the sprite m of columns x ..< x + w is part of a sky, which the
// wide view then repeats past the screen's sides. One shows by its bands: a
// 16 texel pattern repeated by the texture window over a whole period from
// the screen's left side. Its clouds, sprites of the same page and palette,
// come before them in the picture, so what one picture shows serves the next.
@(private)
wide_sky :: proc(st: ^Draw_State, m: ^Prim_Mode, x, w: i32) -> bool {
	at, clut := [2]i32{st.tex_x, st.tex_y}, [2]i32{m.clut_x, m.clut_y}
	if x == wide.x && w == WIDE_SKY && st.tw_mask_x == 0x1e && !m.semi {
		sky.at, sky.clut, sky.seen = at, clut, cpu.vblanks()
		return true
	}
	return sky.seen != 0 && sky.at == at && sky.clut == clut && cpu.vblanks() - sky.seen < SKY_VBLANKS
}
