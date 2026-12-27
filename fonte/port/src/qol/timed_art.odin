// The timed hits' picture (timed.odin), drawn in the window over the game's
// (host.cover_hook) at its full size: a thin square with a blade or a shield
// in it, and another that closes on it and meets it as the blow lands. It
// turns gold when a press is good and full when it is perfect. The word, in
// the menus' letters, springs out as the damage does (popup.odin).
//
// timed_art.png is drawn by tools/timed_art.py. With the HD art off timed.odin
// draws the plain squares.
package qol

import "core:bytes"
import "core:image/png"
import "core:math"
import "core:time"
import sdl "vendor:sdl2"

import cpu "ps:psx/cpu"
import host "ps:psx/host"

@(private = "file", rodata)
ART := #load("timed_art.png")
@(private = "file")
ART_W :: 1024
@(private = "file")
ART_H :: 512
// Pieces of it: x, y, w, h.
@(private = "file")
BLADE :: [4]f32{0, 384, 128, 128}
@(private = "file")
SHIELD :: [4]f32{128, 384, 128, 128}
@(private = "file", rodata)
WORDS := [2][Timed_Grade][4]f32 {
	{.Perfect = {0, 0, 457, 128}, .Good = {0, 128, 240, 128}, .Miss = {0, 256, 294, 128}},
	{.Perfect = {465, 0, 419, 128}, .Good = {248, 128, 278, 128}, .Miss = {302, 256, 358, 128}},
}

// Sizes in the game's pixels, 240 to the window's height.
@(private = "file")
BOX_HALF :: 9
@(private = "file")
CLOSE_STEP :: 2.6 // how far the square comes in a game frame
@(private = "file")
SPOT :: [2]f32{0, -22} // from the window's middle

@(private = "file")
art: struct {
	next:    proc(r: ^sdl.Renderer, w, h: i32),
	tex:     ^sdl.Texture,
	failed:  bool,
	begun:   time.Tick,
	attack:  bool,
	// The blow judged.
	grade:   Timed_Grade,
	pressed: bool,
	shown:   bool,
	at:      f64,
	// The cue: frames left as of the game frame that began at left_at.
	left:    int,
	left_at: f64,
	frame:   u32,
	// The draw's.
	r:       ^sdl.Renderer,
	mid:     [2]f32,
	u:       f32,
}

@(private)
timed_art_init :: proc() -> bool {
	art.next = host.cover_hook
	host.cover_hook = art_draw
	art.begun = time.tick_now()
	art.left = -1
	return true
}

@(private)
timed_art_on :: proc() -> bool {
	return config.window_hd_art && host.draw_shape != nil && !art.failed
}

@(private = "file")
now :: proc() -> f64 {
	return autoplay_on() ? f64(cpu.vblanks()) / 60 : time.duration_seconds(time.tick_since(art.begun))
}

// The blow was judged.
@(private)
timed_art_result :: proc(grade: Timed_Grade, pressed, attack: bool) {
	art.grade, art.pressed, art.attack = grade, pressed, attack
	art.at, art.shown = now(), true
}

// Once a game frame: how many are left to the next blow, -1 for none.
@(private)
timed_art_cue :: proc(left: int, attack: bool, frame: u32) {
	if frame != art.frame || left != art.left {
		art.left, art.left_at, art.frame = left, now(), frame
		if left >= 0 {
			art.attack = attack
		}
	}
}

// Seconds a result shows.
@(private = "file")
RESULT_S :: 1.05

@(private = "file")
art_draw :: proc(r: ^sdl.Renderer, w, h: i32) {
	if art.next != nil {
		art.next(r, w, h)
	}
	if autoplay_on() && !host.window_read_due() || w < 64 || h < 64 || !timed_art_on() {
		return
	}
	t := now()
	s := f32(t - art.at)
	if s < 0 || s > RESULT_S {
		art.shown = false
	}
	// A cue whose frames stopped coming is over.
	cue := art.left >= 0 && t - art.left_at < 0.12
	if !art.shown && !cue || !art_load(r) {
		return
	}
	art.r = r
	art.u = f32(h) / 240
	art.mid = {f32(w) / 2, f32(h) / 2} + SPOT * art.u
	if art.shown {
		result_draw(s)
	}
	if cue {
		cue_draw(f32(art.left) - clamp(f32(t - art.left_at) * 30, 0, 1))
	}
}

@(private = "file")
art_load :: proc(r: ^sdl.Renderer) -> bool {
	if art.tex != nil || art.failed {
		return !art.failed
	}
	art.failed = true
	im, err := png.load_from_bytes(ART)
	if err != nil {
		return false
	}
	defer png.destroy(im)
	if im.channels != 4 || im.depth != 8 || im.width != ART_W || im.height != ART_H {
		return false
	}
	art.tex = sdl.CreateTexture(r, .ABGR8888, .STATIC, ART_W, ART_H)
	if art.tex == nil {
		return false
	}
	sdl.UpdateTexture(art.tex, nil, raw_data(bytes.buffer_to_bytes(&im.pixels)), ART_W * 4)
	sdl.SetTextureScaleMode(art.tex, .Linear)
	art.failed = false
	return true
}

// ---------------------------------------------------------------- drawing

@(private = "file")
CREAM :: [3]f32{0.97, 0.94, 0.86}
@(private = "file")
GOLD :: [3]f32{0.95, 0.74, 0.34}
@(private = "file")
DULL :: [3]f32{0.69, 0.63, 0.60}
@(private = "file")
DARK :: [3]f32{0.13, 0.09, 0.10}

@(private = "file")
byte_of :: proc(v: f32) -> u8 {
	return u8(clamp(v, 0, 1) * 255 + 0.5)
}

// Piece `src` in the middle of `at` (window pixels), h game pixels high.
@(private = "file")
piece :: proc(src: [4]f32, at: [2]f32, h: f32, col: [3]f32, a: f32) {
	s := sdl.Rect{i32(src.x), i32(src.y), i32(src.z), i32(src.w)}
	k := h * art.u / src.w
	d := sdl.FRect{at.x - src.z * k / 2, at.y - src.w * k / 2, src.z * k, src.w * k}
	sdl.SetTextureBlendMode(art.tex, .BLEND)
	sdl.SetTextureColorMod(art.tex, byte_of(col.r), byte_of(col.g), byte_of(col.b))
	sdl.SetTextureAlphaMod(art.tex, byte_of(a))
	sdl.RenderCopyF(art.r, art.tex, &s, &d)
}

@(private = "file")
fill :: proc(x0, y0, x1, y1: f32, col: [3]f32, a: f32) {
	sdl.SetRenderDrawBlendMode(art.r, .BLEND)
	sdl.SetRenderDrawColor(art.r, byte_of(col.r), byte_of(col.g), byte_of(col.b), byte_of(a))
	d := sdl.FRect{x0, y0, x1 - x0, y1 - y0}
	sdl.RenderFillRectF(art.r, &d)
}

// The outline of a square on whole pixels, `half` to its middle line, `wide`
// thick.
@(private = "file")
outline :: proc(at: [2]f32, half, wide: f32, col: [3]f32, a: f32) {
	x, y := math.round(at.x), math.round(at.y)
	o, i := math.round(half + wide / 2), math.round(half - wide / 2)
	fill(x - o, y - o, x + o, y - i, col, a)
	fill(x - o, y + i, x + o, y + o, col, a)
	fill(x - o, y - i, x - i, y + i, col, a)
	fill(x + i, y - i, x + o, y + i, col, a)
}

// A thin square, `half` game pixels to its side, on a dark edge.
@(private = "file")
square :: proc(at: [2]f32, half: f32, col: [3]f32, a: f32) {
	thin := max(math.round(0.8 * art.u), 1)
	edge := max(math.round(0.35 * art.u), 1)
	outline(at, half * art.u, thin + 2 * edge, DARK, a * 0.75)
	outline(at, half * art.u, thin, col, a)
}

@(private = "file")
box :: proc(at: [2]f32, half: f32, col: [3]f32, full, a: f32) {
	x, y, h := math.round(at.x), math.round(at.y), math.round(half * art.u)
	fill(x - h, y - h, x + h, y + h, DARK + (GOLD - DARK) * full, a * (0.42 + 0.58 * full))
	square(at, half, col, a)
	piece(art.attack ? BLADE : SHIELD, at, half * 1.75, col + (DARK - col) * full, a)
}

@(private = "file")
cue_draw :: proc(left: f32) {
	come := clamp((f32(TIMED_CUE) - left) / 3, 0, 1)
	near := clamp(1 - (left - TIMED_PERFECT) / TIMED_GOOD, 0, 1) // the good frames
	full := left <= TIMED_PERFECT - 0.5 ? f32(1) : 0 // the perfect ones
	col := CREAM + (GOLD - CREAM) * near
	box(art.mid, BOX_HALF, col, full, come)
	if left > 0.2 {
		square(art.mid, BOX_HALF + left * CLOSE_STEP, col, come)
	}
}

// Where a number is after each game frame from where it comes to rest, as the
// game throws them: up, down, and one bounce.
@(private = "file", rodata)
THROW := [?]f32{-21, -26, -30, -33, -35, -36, -36, -35, -33, -30, -26, -21, -15, -8, 0, -4, -7, -10, -12, -13, -13, -12, -10, -7, -4, 0}
// And how much larger it is drawn.
@(private = "file", rodata)
SWELL := [?]f32{0.75, 1.55, 1.46, 1.32, 1.20, 1.11, 1.04, 1}

@(private = "file")
along :: proc(v: []f32, at: f32) -> f32 {
	at := clamp(at, 0, f32(len(v) - 1))
	i := min(int(at), len(v) - 2)
	return v[i] + (v[i + 1] - v[i]) * (at - f32(i))
}

@(private = "file")
result_draw :: proc(s: f32) {
	switch art.grade {
	case .Perfect:
		k := clamp(s / 0.30, 0, 1)
		k = 1 - (1 - k) * (1 - k)
		box(art.mid, BOX_HALF, GOLD, 1, 1 - clamp((s - 0.08) / 0.16, 0, 1))
		square(art.mid, BOX_HALF * (1 + 1.1 * k), GOLD, 1 - k)
	case .Good:
		k := clamp(s / 0.24, 0, 1)
		box(art.mid, BOX_HALF, CREAM, 0, 1 - clamp((s - 0.08) / 0.16, 0, 1))
		square(art.mid, BOX_HALF * (1 + 0.4 * k), CREAM, 1 - k)
	case .Miss:
		shake := math.sin(s * 75) * 2 * max(1 - s / 0.18, 0) * art.u
		box(art.mid + {shake, 0}, BOX_HALF, DULL, 0, 1 - clamp((s - 0.12) / 0.20, 0, 1))
		if !art.pressed {
			return
		}
	}
	HIGH :: 15.0 // of a word's piece; its capitals are two thirds of it
	src := WORDS[say("pt", "en") == "en" ? 1 : 0][art.grade]
	at := art.mid + {0, 21 + along(THROW[:], s * 30)} * art.u
	piece(src, at, HIGH * along(SWELL[:], s * 30), 1, 1 - clamp((s - RESULT_S + 0.16) / 0.16, 0, 1))
}
