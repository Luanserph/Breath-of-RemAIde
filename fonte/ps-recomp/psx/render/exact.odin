// Corners finer than a packet's whole pixels, for quads the game's side of
// the port lays itself (a sprite made smaller all at once): how far each
// corner is past its pixel, in sixteenths, for the hi-res target.
package psx_render

import cpu "../cpu"

@(private = "file")
Exact :: struct {
	xy:    [4]u32, // the packet's corners, to tell it is still that quad
	sub:   [4][2]i8,
	whole: [4]i32, // the quad at its own size: x, y, w, h
	over:  f32, // how far past its sides it is laid, in pixels
	stamp: u64,
}

@(private = "file")
exact: map[u32]Exact
@(private = "file")
EXACT_VBLANKS :: 8

// The quad packed at `at`: its corners' words, what each is past them, and
// where it lies before it was made smaller.
exact_add :: proc(at: u32, xy: [4]u32, sub: [4][2]i8, whole: [4]i32, over: f32) {
	if len(exact) > 4096 {
		clear(&exact)
	}
	exact[at & 0x1fffff] = {xy, sub, whole, over, cpu.vblanks()}
}

@(private)
exact_apply :: proc(at: u32, xy: [4]u32, vs: []Vertex) {
	if len(exact) == 0 {
		return
	}
	e, ok := exact[at & 0x1fffff]
	if !ok || e.xy != xy || cpu.vblanks() - e.stamp > EXACT_VBLANKS {
		return
	}
	for &v, i in vs {
		v.sx += i32(e.sub[i].x)
		v.sy += i32(e.sub[i].y)
	}
}

// Where the quad lies at its own size.
@(private)
exact_whole :: proc(at: u32, xy: [4]u32) -> (whole: [4]i32, over: f32, ok: bool) {
	e := exact[at & 0x1fffff] or_return
	return e.whole, e.over, e.xy == xy && cpu.vblanks() - e.stamp <= EXACT_VBLANKS
}
