// What a spell's own drawing gives off (not a PS1 feature). As the see-through
// pieces of an effect are drawn, how much light each has and where it stands
// is added up in cells of the screen; the scene's finish makes lights of them
// (Finish_Look.casts), so what flies over the ground lights it.
package psx_render

import cpu "../cpu"

// Asked for by the port, while there are effects worth it.
cast_watch := false

CAST_COLS :: 8
CAST_ROWS :: 6
@(private = "file")
CELL :: 40

Cast_Cell :: struct {
	light: [3]f32, // linear, times packet pixels
	at:    [2]f32, // packet pixels, times e
	z:     f32, // view depth, times e
	e:     f32,
}

@(private = "file")
cast_now: struct {
	stamp:   u64,
	cells:   [CAST_ROWS * CAST_COLS]Cast_Cell,
	// A piece's mean colour by its texels' place, kept for a moment.
	colours: map[u64][3]f32,
	kept:    u64,
}

@(private = "file")
KEPT :: 12 // presents

// The cells since they were last taken.
cast_take :: proc() -> (cells: [CAST_ROWS * CAST_COLS]Cast_Cell) {
	if cpu.presents - cast_now.stamp <= 2 {
		cells = cast_now.cells
	}
	cast_now.cells = {}
	return
}

// A piece of an effect is drawn, its corners in view.
@(private)
cast_note :: proc(vs: []Vertex, m: ^Prim_Mode) {
	c, mid: [2]f32
	z: f32
	shine: [3]f32
	lo, hi := [2]i32{255, 255}, [2]i32{}
	for v in vs {
		if v.z <= 0 {
			return
		}
		c += {f32(v.x - gpu.off_x), f32(v.y - gpu.off_y)}
		z += v.z
		shine += {f32(v.r), f32(v.g), f32(v.b)}
		lo = {min(lo.x, i32(v.u)), min(lo.y, i32(v.v))}
		hi = {max(hi.x, i32(v.u)), max(hi.y, i32(v.v))}
	}
	n := f32(len(vs))
	mid = c / n
	if mid.x < -40 || mid.x > 360 || mid.y < -10 || mid.y > 250 {
		return
	}
	cross :: proc(a, b, c: Vertex) -> f32 {
		return abs(f32(b.x - a.x) * f32(c.y - a.y) - f32(b.y - a.y) * f32(c.x - a.x)) / 2
	}
	area := cross(vs[0], vs[1], vs[2])
	if len(vs) == 4 {
		area += cross(vs[1], vs[2], vs[3])
	}
	if area < 2 {
		return
	}
	area = min(area, 16000)
	light := shine / n / (m.textured ? 128 : 255)
	if m.textured {
		light *= cast_colour(m, lo, hi)
	} else {
		light *= light
	}
	light *= gpu.abr == 1 ? 1 : gpu.abr == 3 ? 0.25 : 0.5
	e := area * (light.r * 0.3 + light.g * 0.5 + light.b * 0.2)
	if e <= 0 {
		return
	}
	if cast_now.stamp != cpu.presents {
		if cpu.presents - cast_now.stamp > 2 {
			cast_now.cells = {}
		}
		cast_now.stamp = cpu.presents
	}
	x, y := clamp(int(mid.x) / CELL, 0, CAST_COLS - 1), clamp(int(mid.y) / CELL, 0, CAST_ROWS - 1)
	q := &cast_now.cells[y * CAST_COLS + x]
	q.light += light * area
	q.at += mid * e
	q.z += z / n * e
	q.e += e
}

// The mean of a piece's texels, the clear ones dark: a grid of them stands
// for all.
@(private = "file")
cast_colour :: proc(m: ^Prim_Mode, lo, hi: [2]i32) -> [3]f32 {
	key := u64(lo.x) | u64(lo.y) << 8 | u64(hi.x) << 16 | u64(hi.y) << 24 | u64(gpu.tex_x >> 6) << 32 | u64(gpu.tex_y >> 8) << 36 | u64(gpu.tp) << 38 | u64(m.clut_x >> 4) << 40 | u64(m.clut_y) << 46
	if cpu.presents - cast_now.kept > KEPT {
		clear(&cast_now.colours)
		cast_now.kept = cpu.presents
	}
	if c, ok := cast_now.colours[key]; ok {
		return c
	}
	SIDE :: 6
	sum: [3]f32
	for j in i32(0) ..< SIDE {
		for i in i32(0) ..< SIDE {
			u := lo.x + (hi.x - lo.x) * (2 * i + 1) / (2 * SIDE)
			v := lo.y + (hi.y - lo.y) * (2 * j + 1) / (2 * SIDE)
			at :: #force_inline proc(x, y: i32) -> u16 {return vram[(y & (VRAM_H - 1)) * VRAM_W + x & (VRAM_W - 1)]}
			w: u16
			switch gpu.tp {
			case 0:
				w = at(gpu.tex_x + u >> 2, gpu.tex_y + v) >> uint(u & 3 * 4) & 15
				w = at(m.clut_x + i32(w), m.clut_y)
			case 1:
				w = at(gpu.tex_x + u >> 1, gpu.tex_y + v) >> uint(u & 1 * 8) & 255
				w = at(m.clut_x + i32(w), m.clut_y)
			case:
				w = at(gpu.tex_x + u, gpu.tex_y + v)
			}
			c := [3]f32{f32(w & 31), f32(w >> 5 & 31), f32(w >> 10 & 31)} / 31
			sum += c * c
		}
	}
	sum /= SIDE * SIDE
	cast_now.colours[key] = sum
	return sum
}

// A light of the finish: where it stands and what it gives.
Finish_Light :: struct {
	at:    [2]f32, // packet pixels
	z:     f32, // view depth
	reach: f32, // world units
	light: [3]f32,
}

Mark_Kind :: enum {
	Scorch,
	Frost,
	Bolt,
}

// What a spell leaves on the ground.
Finish_Mark :: struct {
	at:     [3]f32, // the world
	radius: f32,
	kind:   Mark_Kind,
	heat:   f32, // 1 as it is made .. 0
	keep:   f32, // how much of it is left to see
	seed:   f32,
}

FINISH_CASTS :: 6
FINISH_MARKS :: 6
