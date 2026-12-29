// The pieces of a scaled sprite, put edge to edge.
//
// The game lays a sprite as up to some dozens of quads and, scaled, rounds
// each one's corner and size down on its own: two pieces that touch in the
// sheet can end a pixel apart, and what is behind shows as a dark line
// through the figure (a big enemy under the wider battle lens, whose whole
// body is such pieces). A side a pixel short of another piece's is moved to
// it.
package qol

import "core:math"

import cpu "ps:psx/cpu"
import render "ps:psx/render"

@(private = "file")
WELD_MOST :: 96
@(private = "file")
WELD_QUAD :: 9 // words after the tag of a textured quad

@(private = "file")
Weld :: struct {
	at:             u32,
	x0, y0, x1, y1: i32,
}

// The quads packed from lo to hi, one sprite's.
@(private)
sprite_weld :: proc(lo, hi: u32) {
	all: [WELD_MOST]Weld
	n := 0
	for a := lo; a < hi && n < WELD_MOST; {
		words := cpu.lbu(a + 3)
		if words == WELD_QUAD && cpu.lbu(a + 7) & 0xfc == 0x2c {
			xy :: proc(a: u32) -> (i32, i32) {return i32(i16(cpu.lhu(a))), i32(i16(cpu.lhu(a + 2)))}
			ax, ay := xy(a + 8)
			bx, by := xy(a + 16)
			cx, cy := xy(a + 24)
			dx, dy := xy(a + 32)
			// square to the screen, whichever way round
			if ay == by && cy == dy && ax == cx && bx == dx && ax != bx && ay != cy {
				all[n] = {a, min(ax, bx), min(ay, cy), max(ax, bx), max(ay, cy)}
				n += 1
			}
		}
		a += 4 * (words + 1)
	}
	if n < 2 {
		return
	}
	was := all
	for &p, i in all[:n] {
		right, down: bool
		for q, j in was[:n] {
			if i == j {
				continue
			}
			right ||= q.x0 == p.x1 + 1 && q.y0 < p.y1 + 1 && p.y0 < q.y1 + 1
			down ||= q.y0 == p.y1 + 1 && q.x0 < p.x1 + 1 && p.x0 < q.x1 + 1
		}
		for k in ([4]u32{8, 16, 24, 32}) {
			at := p.at + k
			if right && i32(i16(cpu.lhu(at))) == p.x1 {
				cpu.sh(at, u32(p.x1 + 1) & 0xffff)
			}
			if down && i32(i16(cpu.lhu(at + 2))) == p.y1 {
				cpu.sh(at + 2, u32(p.y1 + 1) & 0xffff)
			}
		}
	}
}

// How far a piece is laid past each of its sides, in sixteenths of a pixel.
@(private = "file")
OVERLAP :: 3

// The quads packed from lo to hi, laid at the sprite's own size where every
// piece meets the next to the pixel, made k times the size about `anchor`:
// all by one measure, with the part of a pixel the packets cannot hold.
@(private)
sprite_shrink :: proc(lo, hi: u32, anchor: [2]i32, k: f64) {
	for a := lo; a < hi; {
		words := cpu.lbu(a + 3)
		if words == WELD_QUAD && cpu.lbu(a + 7) & 0xfc == 0x2c {
			xy: [4]u32
			sub: [4][2]i8
			corner :: proc(a: u32) -> [2]i32 {return {i32(i16(cpu.lhu(a))), i32(i16(cpu.lhu(a + 2)))}}
			first, last := corner(a + 8), corner(a + 32)
			// Solid ones a hair over each other: a piece's drawing often ends
			// short of its own cell, where the next one starts, and between
			// two measures of a sixteenth the ground would show.
			over := cpu.lbu(a + 7) & 2 != 0 ? i32(0) : OVERLAP
			for i in u32(0) ..< 4 {
				at := a + 8 + 8 * i
				p := corner(at)
				q: [2]i32
				for c in 0 ..< 2 {
					// sixteenths
					v := i32(math.round((f64(anchor[c]) + f64(p[c] - anchor[c]) * k) * 16))
					if first[c] != last[c] {
						v += p[c] == max(first[c], last[c]) ? over : -over
					}
					q[c] = (v + 8) >> 4
					sub[i][c] = i8(v - q[c] * 16)
				}
				xy[i] = u32(q.x) & 0xffff | u32(q.y) << 16
				cpu.sw(at, xy[i])
			}
			low, size := [2]i32{min(first.x, last.x), min(first.y, last.y)}, [2]i32{abs(last.x - first.x), abs(last.y - first.y)}
			render.exact_add(a, xy, sub, {low.x, low.y, size.x, size.y}, f32(over) / 16)
		}
		a += 4 * (words + 1)
	}
}
