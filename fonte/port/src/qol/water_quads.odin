// Which of the map's polygons are still water, whose glints the game lays on
// top (render water.odin has the ones that move): flat ones of water's
// colours, where the party cannot walk to, no higher than the party's ground or so,
// in a place that has water at all. Where those are only glints over a bed,
// the flat ground nobody walks on under their level is water too.
package qol

import "core:math"

import cpu "ps:psx/cpu"
import render "ps:psx/render"

@(private = "file")
Key :: struct {
	a, b, uv, look: u32,
}

@(private = "file")
seen: struct {
	quads:  map[Key]bool,
	map_id: u32,
	party:  f32,
	stamp:  u64,
	// The water's level, once some is found.
	level:  f32,
	has:    bool,
	// The piece of open ground each cell is of (0 none): the sea is as open
	// as the quay, but there is no walking from one to the other.
	piece:  [GRID_MOST * GRID_MOST]u16,
	pieces: u16,
	here:   u16, // the party's
	stack:  [dynamic][2]i32,
	g:      Grid,
	gridded: bool,
}

@(private)
GRID_MOST :: 256

// Tell the pieces of open ground of the map's grid apart.
@(private)
pieces_find :: proc() {
	seen.piece = {}
	seen.pieces = 0
	g, ok := grid_of(0)
	seen.g, seen.gridded = g, ok && g.w <= GRID_MOST && g.h <= GRID_MOST
	if !seen.gridded {
		return
	}
	for z in 0 ..< g.h {
		for x in 0 ..< g.w {
			if seen.piece[z * GRID_MOST + x] != 0 || attr_at(g, x, z) != 0 {
				continue
			}
			seen.pieces += 1
			seen.piece[z * GRID_MOST + x] = seen.pieces
			append(&seen.stack, [2]i32{x, z})
			for len(seen.stack) > 0 {
				at := pop(&seen.stack)
				for d in ([4][2]i32{{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) {
					to := at + d
					if to.x < 0 || to.y < 0 || to.x >= g.w || to.y >= g.h || seen.piece[to.y * GRID_MOST + to.x] != 0 || attr_at(g, to.x, to.y) != 0 {
						continue
					}
					seen.piece[to.y * GRID_MOST + to.x] = seen.pieces
					append(&seen.stack, to)
				}
			}
		}
	}
}

// The piece of open ground of cell x, z as last told apart, 0 none.
@(private)
piece_of :: proc(x, z: i32) -> u16 {
	if !seen.gridded || x < 0 || z < 0 || x >= seen.g.w || z >= seen.g.h {
		return 0
	}
	return seen.piece[z * GRID_MOST + x]
}

// The piece of open ground at world x, z, 0 none.
@(private = "file")
piece_at :: proc(x, z: f32) -> u16 {
	return piece_of(i32(math.floor((x + 64) / 128)), i32(math.floor((z + 64) / 128)))
}

// How deep under it a bed lies at most.
@(private = "file")
DEEP :: 200

// The level of the map's water, for the finish to mirror the scene at; false
// where none was found.
@(private)
water_level :: proc() -> (f32, bool) {
	return seen.level, seen.has && u32(cpu.lhu(MAP_ID)) == seen.map_id & 0xffff
}

// The most a water's corners differ in height, and how far over the party's
// feet it can lie (world units, 128 a cell).
@(private = "file")
FLAT :: 24
@(private = "file")
OVER_PARTY :: 8

@(private)
water_quad :: proc(v: [4][3]i16, uv: [4]u16, rgb: [4][3]u8, clut, tpage: u16) -> bool {
	if !config.window_water || !render.finish_on {
		return false
	}
	lo, hi := min(v[0][1], v[1][1], v[2][1], v[3][1]), max(v[0][1], v[1][1], v[2][1], v[3][1])
	id := u32(cpu.lhu(MAP_ID)) | u32(cpu.lbu(MAP_SECTION)) << 16
	if id != seen.map_id {
		seen.map_id = id
		seen.has = false
		clear(&seen.quads)
		pieces_find()
	}
	if now := cpu.vblanks(); now != seen.stamp {
		seen.stamp = now
		obj := leader_obj() + 0xc
		// In cells, 16.16.
		party := f32(i32(cpu.lw(obj + 4))) / 65536 * 128
		// Just into a map the leader still stands where the last one left it,
		// and what was judged from there is wrong here.
		if abs(party - seen.party) > 64 {
			seen.has = false
			clear(&seen.quads)
		}
		seen.party = party
		here := piece_of((i32(cpu.lw(obj)) + 0x8000) >> 16, (i32(cpu.lw(obj + 8)) + 0x8000) >> 16)
		if here != 0 && here != seen.here {
			seen.here = here
			clear(&seen.quads)
		}
	}
	if f32(lo) > seen.party + OVER_PARTY {
		return false
	}
	// A lake's bed slopes away under its level.
	if int(hi) - int(lo) > FLAT && (!seen.has || f32(hi) > seen.level + 8) {
		return false
	}
	pack :: proc(v: [3]i16) -> u32 {return u32(u16(v[0])) | u32(u16(v[2])) << 16}
	key := Key{pack(v[0]), pack(v[3]), u32(uv[0]) | u32(uv[3]) << 16, u32(clut) | u32(tpage) << 16}
	if is, known := seen.quads[key]; known {
		return is
	}
	is := water_judge(v, uv, rgb, clut, tpage)
	seen.quads[key] = is
	return is
}

// Maps with no water at all whose stones are of its colours: the woods by the
// tomb, with their fallen green roofs.
@(private = "file")
DRY := [?]u32{0x041a}

@(private = "file")
water_judge :: proc(v: [4][3]i16, uv: [4]u16, rgb: [4][3]u8, clut, tpage: u16) -> bool {
	for id in DRY {
		if u32(cpu.lhu(MAP_ID)) == id {
			return false
		}
	}
	#partial switch env_now(false, 0, 1) {
	case .None, .Room, .Tomb, .Spirit, .Snow, .Fire:
		return false
	}
	u0, u1, v0, v1: i32 = 255, 0, 255, 0
	x, z: f32
	tint: [3]f32
	for i in 0 ..< 4 {
		tint += {f32(rgb[i][0]), f32(rgb[i][1]), f32(rgb[i][2])} / 512
		u, w := i32(uv[i] & 255), i32(uv[i] >> 8)
		u0, u1, v0, v1 = min(u0, u), max(u1, u), min(v0, w), max(v1, w)
		x += f32(v[i][0]) / 4
		z += f32(v[i][2]) / 4
	}
	level := f32(max(v[0][1], v[1][1], v[2][1], v[3][1]))
	env := env_now(false, 0, 1)
	// A harbour's sea lies open under the quay, and a swamp is waded.
	wet := env == .Swamp && level <= seen.party + 8 || env == .Water && level < seen.party - 40
	c, share := render.texels_mean(u32(tpage), u32(clut), u0, u1, v0, v1)
	c *= tint
	// The deep blue of a lake or the sea is nothing else by the water.
	deep := env == .Water && share > 0.9 && c.b > c.r * 1.6 && c.b > c.g
	if piece := seen.gridded ? piece_at(x, z) : 0; piece != 0 && !wet && !deep && (piece == seen.here || seen.here == 0 || level > seen.party - 16) {
		return false
	}
	// Bluer than it is red, and not a leaf's green.
	if share > 0.02 && c.b > c.r * 1.08 && c.b - c.r > 0.9 && c.g > c.r * 0.95 && c.b > c.g * (env == .Swamp ? 0.42 : 0.78) {
		// A pane or a roof tile is bluish too: only what glints under the
		// ground's level tells of a bed.
		tells := share <= 0.7 && level <= seen.party - 8 || env == .Water || env == .Swamp
		tells &&= max(v[0][1], v[1][1], v[2][1], v[3][1]) - min(v[0][1], v[1][1], v[2][1], v[3][1]) <= FLAT
		if tells && (!seen.has || seen.level != level && level > seen.level) {
			// The beds judged before it was known are to be judged again.
			seen.level, seen.has = level, true
			clear(&seen.quads)
		}
		// Glints alone lie on what is water.
		return share > 0.7
	}
	return seen.has && level < seen.level && level >= seen.level - DEEP
}
