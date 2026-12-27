// Cast shadows on the third-person field (not a PS1 feature). The game puts
// the same round blob under everyone. Here each person casts their own shape:
// right after a sprite the game draws its shadow record (SHADOW_SET), and
// third_person.odin's sprite hook calls cast_shadow there instead. It has the
// game draw the person's sprite once more, so the shadow holds the same
// frame of animation, turns the packets black and files each one's corners as
// a world quad (scene.world_quad_add) laid flat on the ground: height above
// the feet becomes length along the way the light falls.
//
// The quad is faded (clear) through the renderer's ghost layer, which keeps
// one ghost a pixel, so a sprite's overlapping parts darken the ground once,
// and is depth tested, so walls and people stand before it. The ground is
// taken as level at the feet: on stairs and slopes the far end can sink into
// or stand off the steps.
package qol

import "core:math"

import cpu "ps:psx/cpu"
import gte "ps:psx/gte"
import render "ps:psx/render"

import "../scene"

// Sprite record fields (third_person.odin has their full list).
@(private = "file")
AT :: 4 // s16 x, y, the anchor's screen pixel: the feet
@(private = "file")
SCALED :: 15
@(private = "file")
SCALE :: 16
// A sprite part: tag, colour, then x y and u v for each corner.
@(private = "file")
QUAD_WORDS :: 9
@(private = "file")
OP_QUAD :: 0x2c
@(private = "file")
OP_BITS :: 0xfc // without semi-transparent and raw
// How far a shadow's edge spreads at softness 1: view units at the feet, and
// more per unit of height above them.
@(private = "file")
SPREAD_FEET :: 0.8
@(private = "file")
SPREAD_RISE :: 0.04
// Most sprite parts that cast in a frame: they come out of the same prim pool
// (0x9000 bytes, 40 a part) as everything else on screen.
@(private = "file")
MAX_PARTS :: 240

@(private = "file")
budget: struct {
	stamp: u64,
	parts: int,
}

// The ground under a shadow in view space: the feet, and what a unit of the
// sprite's width and height move along it.
@(private)
Shadow_Ground :: struct {
	feet, side, along: [3]f32,
}

// Where a sprite's corner `d` (view units right of and below the feet)
// falls on the ground.
@(private)
shadow_corner :: proc(g: Shadow_Ground, d: [2]f32) -> [3]f32 {
	return g.feet + g.side * d.x - g.along * d.y
}

// The ground axes for a light falling toward `angle` degrees over the map,
// `length` along the ground per unit of height, from the view's rotation m
// (rows, world to view). The width lies square to the fall, on the side that
// keeps the sprite's right on the picture's right.
@(private)
shadow_ground :: proc(m: [3][3]f32, feet: [3]f32, angle, length: f32) -> Shadow_Ground {
	s, c := math.sincos(math.to_radians(angle))
	on_ground :: proc(m: [3][3]f32, x, z: f32) -> [3]f32 {
		return {m[0][0] * x + m[0][2] * z, m[1][0] * x + m[1][2] * z, m[2][0] * x + m[2][2] * z}
	}
	side := on_ground(m, c, s)
	if side.x < 0 {
		side = -side
	}
	return {feet, side, on_ground(m, s, -c) * length}
}

// Draw `sprite`'s shadow, `draw` being the game's sprite draw, `scale` what
// the sprite was drawn at, `full` where its feet stand in the view as the GTE
// gives it, `faded` the share of the person faded out. False when the
// game's own blob should be drawn instead.
@(private)
cast_shadow :: proc(draw: cpu.Func_Proc, sprite: u32, scale: [2]u32, full: [3]i64, faded: f32) -> bool {
	h, _ := scene.world_lens()
	if !config.window_cast_shadows || !render.see_through_live() || !scene.world_on() || full[2] <= 0 || h <= 0 {
		return false
	}
	now := cpu.vblanks()
	if budget.stamp != now {
		budget = {stamp = now}
	}
	if budget.parts >= MAX_PARTS {
		return false
	}
	// The view, as the exact one when on (scene.world_view).
	m: [3][3]f32
	feet: [3]f64
	for r in 0 ..< 3 {
		for k in 0 ..< 3 {
			m[r][k] = f32(i16(cpu.lhu(CAM_MATRIX + u32(6 * r + 2 * k)))) / 0x1000
		}
		feet[r] = f64(full[r]) / 0x1000
	}
	if gte.exact_on() {
		e := &gte.exact_view
		at, was := feet, m
		for r in 0 ..< 3 {
			feet[r] = e.m[r][0] * at[0] + e.m[r][1] * at[1] + e.m[r][2] * at[2] + e.t[r]
			for k in 0 ..< 3 {
				m[r][k] = f32(e.m[r][0]) * was[0][k] + f32(e.m[r][1]) * was[1][k] + f32(e.m[r][2]) * was[2][k]
			}
		}
	}
	light_fall_note()
	light, _ := light_now()
	ground := shadow_ground(m, {f32(feet[0]), f32(feet[1]), f32(feet[2])}, light.angle, light.length)
	// A screen pixel in view units at the feet's depth.
	unit := f32(feet[2]) / h
	anchor := [2]i32{i32(i16(cpu.lhu(sprite + AT))), i32(i16(cpu.lhu(sprite + AT + 2)))}

	scaled := cpu.lbu(sprite + SCALED)
	sx, sy := cpu.lw(sprite + SCALE), cpu.lw(sprite + SCALE + 4)
	cpu.sb(sprite + SCALED, 1)
	cpu.sw(sprite + SCALE, scale.x)
	cpu.sw(sprite + SCALE + 4, scale.y)
	cpu.state.r[4] = sprite
	lo := cpu.lw(SPRITE_PACKETS)
	draw()
	hi := cpu.lw(SPRITE_PACKETS)
	cpu.sb(sprite + SCALED, scaled)
	cpu.sw(sprite + SCALE, sx)
	cpu.sw(sprite + SCALE + 4, sy)

	clear := 1 - light.dark * (1 - faded)
	soft := scene.World_Soft{a = ground.side, b = ground.along / light.length}
	for a := lo; a < hi; {
		n := cpu.lw(a) >> 24
		if n == QUAD_WORDS && cpu.lbu(a + 7) & OP_BITS == OP_QUAD {
			cpu.sw(a + 4, OP_QUAD << 24)
			// Laid at an angle, the quad's far edges reach the texels past its
			// own, a neighbour's pixels on the sheet: a thin stray line. So
			// its texels stop one short, stretched over the whole quad: parts
			// that touch still touch.
			uv: [4][2]i32
			lo_uv, hi_uv := [2]i32{255, 255}, [2]i32{0, 0}
			for &t, k in uv {
				w := cpu.lw(a + 12 + 8 * u32(k))
				t = {i32(w & 0xff), i32(w >> 8 & 0xff)}
				lo_uv = {min(lo_uv.x, t.x), min(lo_uv.y, t.y)}
				hi_uv = {max(hi_uv.x, t.x), max(hi_uv.y, t.y)}
			}
			xy: [4][2]f32
			for &c, k in xy {
				w := cpu.lw(a + 8 + 8 * u32(k))
				d := [2]i32{i32(i16(w)), i32(i16(w >> 16))} - anchor
				c = {f32(d.x), f32(d.y)}
			}
			for t, k in uv {
				for axis in 0 ..< 2 {
					if hi_uv[axis] > lo_uv[axis] && t[axis] == hi_uv[axis] {
						uv[k][axis] -= 1
					}
				}
				w := cpu.lw(a + 12 + 8 * u32(k))
				cpu.sw(a + 12 + 8 * u32(k), w & 0xffff0000 | u32(uv[k].y) << 8 | u32(uv[k].x))
			}
			p: [4][3]f32
			for &corner, k in p {
				at := xy[k] * unit
				corner = shadow_corner(ground, at)
				soft.spread[k] = light.soft * (SPREAD_FEET + SPREAD_RISE * max(-at.y, 0))
			}
			scene.world_quad_add(a, p, clear, soft)
			budget.parts += 1
		}
		a += 4 * (n + 1)
	}
	return true
}
