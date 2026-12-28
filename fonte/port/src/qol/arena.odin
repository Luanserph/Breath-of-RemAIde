// A battlefield's ground past its rim (not a game feature).
//
// The battlefields are small islands of ground whose outermost corners are
// black, just past the 4:3 picture. The wide views reach them: the picture's
// corners go dark. Here the ground goes on: the tiles at the rim are lit, and
// mirrored copies of them, fading out, are laid past it (scene World_Rim).
package qol

import cpu "ps:psx/cpu"
import render "ps:psx/render"
import "../scene"

@(private = "file")
Edge :: [2][3]i16

@(private = "file")
rims: struct {
	key:   u32,
	// The black edges met so far: the tile each belongs to, or SHARED.
	edges: map[Edge]u64,
	dark:  map[[3]i16]bool, // the corners on a rim
}

@(private = "file")
SHARED :: ~u64(0)
// How far a tile's corners differ in height at most (world units, 128 a cell).
@(private = "file")
LEVEL :: 64

// The rim of ground tile v, lit rgb: which of its sides are a battlefield's
// rim. rgb takes the light the corners shared with one have now.
@(private)
rim_tile :: proc(v: [4][3]i16, rgb: ^[4][3]u8) -> (rim: scene.World_Rim) {
	if !render.wide.on || cpu.lhu(GAME_MODE) != MODE_FIGHT || cinematic_scene() {
		return
	}
	black: [4]bool
	n := 0
	for c, i in rgb {
		black[i] = c == {}
		n += int(black[i])
	}
	if n == 0 || max(v[0][1], v[1][1], v[2][1], v[3][1]) - min(v[0][1], v[1][1], v[2][1], v[3][1]) > LEVEL {
		return
	}
	if n == 4 {
		return scene.WORLD_VOID
	}
	if key := u32(cpu.lhu(MAP_ID)) | u32(cpu.lbu(MAP_SECTION)) << 16; key != rims.key {
		rims.key = key
		clear(&rims.edges)
		clear(&rims.dark)
	}
	id: u64 = 14695981039346656037
	for c in v {
		for x in c {
			id = (id ~ u64(u16(x))) * 1099511628211
		}
	}
	id &= SHARED >> 1
	side :: proc(v: [4][3]i16, black: [4]bool, a, b: int, id: u64) -> bool {
		if !black[a] || !black[b] {
			return false
		}
		e := Edge{v[a], v[b]}
		if v[a][0] > v[b][0] || v[a][0] == v[b][0] && (v[a][2] > v[b][2] || v[a][2] == v[b][2] && v[a][1] > v[b][1]) {
			e = {v[b], v[a]}
		}
		was, known := rims.edges[e]
		if known && was != id {
			rims.edges[e] = SHARED
			return false
		}
		if !known {
			rims.edges[e] = id
		}
		rims.dark[v[a]], rims.dark[v[b]] = true, true
		return true
	}
	rim[0] = side(v, black, 0, 1, id) ? -1 : side(v, black, 2, 3, id) ? 1 : 0
	rim[1] = side(v, black, 0, 2, id) ? -1 : side(v, black, 1, 3, id) ? 1 : 0
	if rim == {} {
		// A corner alone on the rim, where it turns inwards.
		for i in 0 ..< 4 {
			if black[i] && rims.dark[v[i]] {
				from := !black[i ~ 1] ? i ~ 1 : i ~ 2
				for &c, k in rgb[i] {
					c = u8(f32(rgb[from][k]) * scene.RIM_LIGHT[1])
				}
			}
		}
	}
	return
}
