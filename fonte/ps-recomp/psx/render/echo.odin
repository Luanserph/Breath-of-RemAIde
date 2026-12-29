// Polygons textured with the picture itself (not a PS1 feature): the game
// makes something see-through by drawing it with what lies behind it, taken
// from the frame buffer. Two ways:
//
// - a veil samples the frame buffer it is drawn into, each pixel at its own
//   place, dimmed: what shows a dragon taking shape;
// - an echo samples a copy of the screen the game moved into a texture page,
//   a few pixels off its place, as through glass: a dragon not yet seen.
//
// From VRAM both show the PS1's pixels, a veil makes each polygon wait for
// all before it, and the copy holds whatever lies beside the frame buffer
// where the wide view shows more. So the hi-res target takes them from its
// own picture: a veil the pixel under it, an echo a copy taken as the game
// moved its own. VRAM itself is drawn as ever.
package psx_render

import "core:math"

import cpu "../cpu"

@(private)
Mirror :: enum u8 {
	None,
	Veil,
	Echo,
}

// How far off its place an echo may be, in VRAM pixels.
@(private = "file")
ECHO_FAR :: 32

// How much its corners may differ in that.
@(private = "file")
ECHO_WARP :: 2

// The last copy of the screen: where it came from (a column left of the
// frame buffer is negative) and lies in VRAM, and the hi-res frame buffer
// then: w x h pixels at x, y of the target.
@(private)
echo: struct {
	live:       bool,
	from, at:   [2]i32,
	size:       [2]i32,
	x, y, w, h: i32,
	px:         []u32,
	own:        []u32, // px's memory without a GPU
}

// How a polygon under st takes its texels from the picture, and for an echo
// how far off, in quarters of a VRAM pixel.
@(private)
mirror_of :: proc(vs: []Vertex, m: ^Prim_Mode, st: ^Draw_State) -> (Mirror, [2]i32) {
	if target_count != 2 || !m.textured || m.semi || st.tp != 2 || st.tw_mask_x | st.tw_mask_y != 0 || st.check_mask || !wide_rows(st.y1, st.y2) || st.x1 < wide.x || st.x2 >= wide.x + wide.w {
		return .None, {}
	}
	if st.tex_x < wide.x + wide.w {
		for v in vs {
			// A page is 256 texels a side: past it they wrap.
			if (v.u + st.tex_x - v.x) & 255 != 0 || (v.v + st.tex_y - v.y) & 255 != 0 {
				return .None, {}
			}
		}
		return .Veil, {}
	}
	if !echo.live || echo.h != wide.h << targets[1].shift || st.tex_x != echo.at.x || st.tex_y != echo.at.y || cpu.vblanks() - echo_seen > 30 {
		return .None, {}
	}
	off := [2]i32{vs[0].u + echo.from.x - vs[0].x, vs[0].v + echo.from.y - vs[0].y}
	if abs(off.x) > ECHO_FAR || abs(off.y) > ECHO_FAR {
		return .None, {}
	}
	sum: [2]i32
	for v in vs {
		at := [2]i32{v.u + echo.from.x - v.x, v.v + echo.from.y - v.y}
		if abs(at.x - off.x) > ECHO_WARP || abs(at.y - off.y) > ECHO_WARP {
			return .None, {}
		}
		sum += at
	}
	// The air over a fire: a grid of small squares whose corners tremble by a
	// pixel. Each is moved whole by the mean of its corners.
	n := i32(len(vs))
	return .Echo, {math.floor_div(sum.x * 4 + n / 2, n), math.floor_div(sum.y * 4 + n / 2, n)}
}

@(private = "file")
echo_seen: u64

// When the game last copied its whole screen into a texture page.
screen_copied: u64

// The game is about to move VRAM pixels sx, sy, w x h to dx, dy: keep the
// hi-res frame buffer when they are its own. Call with the queues drawn.
@(private)
echo_take :: proc(sx, sy, dx, dy, w, h: i32) -> bool {
	echo.live = false
	if h >= 200 && sx < wide.x + wide.w && dx >= wide.x + wide.w {
		screen_copied = cpu.vblanks()
	}
	if target_count != 2 || wide.w <= 0 || w < 8 || h < 8 || dx < wide.x + wide.w || !wide_rows(sy, sy) {
		return false
	}
	// A shape past the screen's left side is copied from columns that wrap.
	x := sx >= VRAM_W / 2 ? sx - VRAM_W : sx
	if x >= wide.x + wide.w || x + w < wide.x - 64 {
		return false
	}
	t := &targets[1]
	k := t.shift
	top := sy >= wide.pitch ? wide.pitch : 0
	echo.from, echo.at, echo.size = {x, sy}, {dx, dy}, {w, h}
	echo.x, echo.y, echo.w, echo.h = wide.x << k, top << k, wide.w << k, wide.h << k
	n := int(echo.w * echo.h)
	if gpu_vk.on {
		echo.px = vk_echo(n)
	} else {
		if len(echo.own) < n {
			delete(echo.own)
			echo.own = make([]u32, n)
		}
		echo.px = echo.own
	}
	for y in 0 ..< echo.h {
		at := (echo.y + y) * t.w + echo.x
		copy(echo.px[y * echo.w:][:echo.w], t.rgb[at:][:echo.w])
	}
	echo.live, echo_seen = true, cpu.vblanks()
	return true
}

// VRAM pixels x, y, w x h change: a copy of the screen there is gone.
@(private)
echo_changed :: #force_inline proc(x, y, w, h: i32) {
	if echo.live && x < echo.at.x + echo.size.x && x + w > echo.at.x && y < echo.at.y + echo.size.y && y + h > echo.at.y {
		echo.live = false
	}
}

// Target pixels an echo off quarters of a VRAM pixel away lies from its place.
@(private)
echo_step :: #force_inline proc(off: [2]i32, k: u32, squeezed: bool) -> [2]i32 {
	x := squeezed ? ((off.x * wide.num) << k + wide.den * 2) >> (wide.by + 2) : (off.x << k + 2) >> 2
	return {x, (off.y << k + 2) >> 2}
}

// The copy's pixel at target pixel x, y, its edge's past it.
@(private)
echo_pixel :: #force_inline proc(x, y: i32) -> u32 #no_bounds_check {
	return echo.px[clamp(y - echo.y, 0, echo.h - 1) * echo.w + clamp(x - echo.x, 0, echo.w - 1)]
}

// Whether a polygon under st is a trail: the picture before it, turned a
// little and laid under this one, frame after frame. Its texels are the
// console's columns, so in the wide view it would end in a straight line at
// their sides: there it fades (P.t.z in shaders/hi_draw.glsl).
@(private)
trail_of :: #force_inline proc(m: ^Prim_Mode, st: ^Draw_State) -> bool {
	return m.textured && m.semi && st.wide && st.tp == 2 && st.tex_x < wide.x + wide.w && m.mirror == .None && (st.tex_y >= wide.pitch) != (st.y1 >= wide.pitch)
}
