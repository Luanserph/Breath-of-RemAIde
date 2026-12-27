// Which polygons are water (not a PS1 feature), for the scene's finish to
// give them a mirror and waves (shaders/finish.comp).
//
// The game moves its water by copying the next picture of it over a piece of
// a texture page every few frames, or lays glints like that over still
// polygons (those the port's map code tells: Prim_Shape.water). A rectangle of VRAM written over and over
// like that is alive; a polygon whose texels lie in one, and whose colours
// are water's and not a fire's, is water. The hi-res target marks its pixels
// (shaders/hi_draw.glsl), and the finish leaves those that stand upright (a
// falls) without the mirror.
package psx_render

import cpu "../cpu"

@(private = "file")
Live :: struct {
	x, y, w, h: i32,
	times:      int,
	stamp:      u64,
	// The verdict under a palette, good for a while.
	clut_x, clut_y: i32,
	tp:         i32,
	water:      bool,
	judged:     u64,
}

@(private = "file")
live: struct {
	all: [24]Live,
	n:   int,
}

// Writes before a rectangle counts, and vblanks it counts for after one.
@(private = "file")
LIVE_TIMES :: 5
@(private = "file")
LIVE_VBLANKS :: 90
@(private = "file")
JUDGED_VBLANKS :: 45

// VRAM's x, y, w x h is written.
@(private)
live_note :: proc(x, y, w, h: i32) {
	if x < 320 || w < 4 || w > 64 || h < 8 {
		return
	}
	now := cpu.vblanks()
	oldest := 0
	for &l, i in live.all[:live.n] {
		if l.x == x && l.y == y && l.w == w && l.h == h {
			l.times = now - l.stamp > LIVE_VBLANKS ? 1 : l.times + 1
			l.stamp = now
			return
		}
		if l.stamp < live.all[oldest].stamp {
			oldest = i
		}
	}
	if live.n < len(live.all) {
		oldest = live.n
		live.n += 1
	}
	live.all[oldest] = {x = x, y = y, w = w, h = h, times = 1, stamp = now}
}

// Whether the texels u0 .. u1, v0 .. v1 under the draw state and mode m are
// water's.
@(private)
water_at :: proc(m: ^Prim_Mode, u0, u1, v0, v1: i32) -> bool {
	if live.n == 0 || gpu.tp > 1 || gpu.tw_mask_x | gpu.tw_mask_y != 0 {
		return false
	}
	shift := u32(gpu.tp == 0 ? 2 : 1)
	x0, x1 := gpu.tex_x + u0 >> shift, gpu.tex_x + u1 >> shift
	y0, y1 := gpu.tex_y + v0, gpu.tex_y + v1
	now := cpu.vblanks()
	for &l in live.all[:live.n] {
		if l.times < LIVE_TIMES || now - l.stamp > LIVE_VBLANKS || (x0 + x1) / 2 < l.x || (x0 + x1) / 2 >= l.x + l.w || (y0 + y1) / 2 < l.y || (y0 + y1) / 2 >= l.y + l.h {
			continue
		}
		// Mostly in it.
		if x0 < l.x - 2 || x1 > l.x + l.w + 1 || y0 < l.y - 4 || y1 > l.y + l.h + 3 {
			continue
		}
		if l.judged == 0 || now - l.judged > JUDGED_VBLANKS || l.clut_x != m.clut_x || l.clut_y != m.clut_y || l.tp != i32(gpu.tp) {
			l.judged, l.clut_x, l.clut_y, l.tp = max(now, 1), m.clut_x, m.clut_y, i32(gpu.tp)
			l.water = water_colours(&l, m)
		}
		return l.water
	}
	return false
}

@(private = "file")
water_colours :: proc(l: ^Live, m: ^Prim_Mode) -> bool {
	sum: [3]i32
	n: i32
	for y := l.y; y < l.y + l.h; y += 5 {
		for x := l.x; x < l.x + l.w; x += 1 {
			w := vram_at(x, y)^
			i := l.tp == 0 ? i32(w >> u32(y & 3 * 4) & 15) : i32(w >> u32(y & 1 * 8) & 255)
			c := i32(vram_at(m.clut_x + i, m.clut_y)^)
			if c == 0 {
				continue
			}
			sum += {c & 31, c >> 5 & 31, c >> 10 & 31}
			n += 1
		}
	}
	if n < 8 {
		return false
	}
	return watery({f32(sum.r), f32(sum.g), f32(sum.b)} / f32(n))
}

// Whether the colour (0 .. 31 a channel) could be water's: a fire's, a lamp's
// and the lava's are not.
@(private = "file")
watery :: proc(sum: [3]f32) -> bool {
	return sum.b > sum.r * 0.88 && (sum.g > sum.r * 1.04 || sum.b > sum.r * 1.04)
}

// The mean colour (0 .. 31) of the texels u0 .. u1, v0 .. v1 of a texture page
// under a palette (a packet's words for them), and the share of them that
// shows; 0 for a page without one.
texels_mean :: proc(tpage, clut: u32, u0, u1, v0, v1: i32) -> (mean: [3]f32, share: f32) {
	tp := tpage >> 7 & 3
	if tp > 1 {
		return
	}
	tx, ty := i32(tpage & 15) * 64, i32(tpage >> 4 & 1) * 256
	cx, cy := i32(clut & 63) * 16, i32(clut >> 6 & 511)
	n: f32
	for y in 0 ..< i32(12) {
		for x in 0 ..< i32(12) {
			u, v := u0 + (u1 - u0) * (2 * x + 1) / 24, v0 + (v1 - v0) * (2 * y + 1) / 24
			i: i32
			if tp == 0 {
				i = i32(vram_at(tx + u >> 2, ty + v)^ >> u32(u & 3 * 4) & 15)
			} else {
				i = i32(vram_at(tx + u >> 1, ty + v)^ >> u32(u & 1 * 8) & 255)
			}
			c := vram_at(cx + i, cy)^
			if c == 0 {
				continue
			}
			mean += {f32(c & 31), f32(c >> 5 & 31), f32(c >> 10 & 31)}
			n += 1
		}
	}
	return mean / max(n, 1), n / 144
}
