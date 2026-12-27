// Which polygons are leaves and grass (not a PS1 feature), for the scene's
// finish to move in the wind (shaders/finish.comp).
//
// A tree's crown, a bush, a tuft of grass are map polygons whose texels are
// green and cut out: some of them are not there. Ground, walls and roofs have
// no such holes, so a green lawn stays still. The hi-res target marks the
// leaves' pixels (shaders/hi_draw.glsl).
package psx_render

import cpu "../cpu"

@(private = "file")
Leafy :: struct {
	key:   u64,
	gen:   u32,
	stamp: u64,
	yes:   bool,
}

@(private = "file")
SLOTS :: 2048

@(private = "file")
seen: [SLOTS]Leafy

// Vblanks a verdict holds though its page is written (water next to it).
@(private = "file")
HOLD :: 50

// Whether the texels u0 .. u1, v0 .. v1 under the draw state and mode m are
// leaves.
@(private)
leaves_at :: proc(m: ^Prim_Mode, u0, u1, v0, v1: i32) -> bool #no_bounds_check {
	if gpu.tp > 1 || gpu.tw_mask_x | gpu.tw_mask_y != 0 || m.semi || u1 - u0 < 4 || v1 - v0 < 4 {
		return false
	}
	page := u64(gpu.tex_x >> 6) | u64(gpu.tex_y >> 8) << 4 | u64(gpu.tp) << 5
	key := 1 << 63 | u64(u0) | u64(u1) << 8 | u64(v0) << 16 | u64(v1) << 24 | page << 32 | u64(m.clut_x >> 4) << 40 | u64(m.clut_y) << 46
	s := &seen[(key * 0x9e3779b97f4a7c15) >> 53]
	p := (gpu.tex_x >> 6 & 15) | (gpu.tex_y >> 8 & 1) << 4
	gen := hd.gen[p] + hd.gen[p & 16 | (p + 1) & 15] + hd.gen[(m.clut_x >> 6 & 15) | (m.clut_y >> 8 & 1) << 4]
	now := cpu.vblanks()
	if s.key == key && (s.gen == gen || now - s.stamp < HOLD) {
		return s.yes
	}
	s^ = {key, gen, now, green_and_cut(m, u0, u1, v0, v1)}
	return s.yes
}

@(private = "file")
green_and_cut :: proc(m: ^Prim_Mode, u0, u1, v0, v1: i32) -> bool #no_bounds_check {
	N :: 16
	n, gone, green: i32
	for y in i32(0) ..< N {
		for x in i32(0) ..< N {
			u, v := u0 + (u1 - u0) * (2 * x + 1) / (2 * N), v0 + (v1 - v0) * (2 * y + 1) / (2 * N)
			i: i32
			if gpu.tp == 0 {
				i = i32(vram_at(gpu.tex_x + u >> 2, gpu.tex_y + v)^ >> u32(u & 3 * 4) & 15)
			} else {
				i = i32(vram_at(gpu.tex_x + u >> 1, gpu.tex_y + v)^ >> u32(u & 1 * 8) & 255)
			}
			c := i32(vram_at(m.clut_x + i, m.clut_y)^)
			if c == 0 {
				gone += 1
				continue
			}
			n += 1
			r, g, b := c & 31, c >> 5 & 31, c >> 10 & 31
			if g > r && g * 8 > b * 9 {
				green += 1
			}
		}
	}
	return gone >= 5 && n >= 24 && green * 100 >= n * 55
}
