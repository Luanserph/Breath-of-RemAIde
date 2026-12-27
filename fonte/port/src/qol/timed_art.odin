// The timed hits' picture (timed.odin), drawn in the window over the game's
// (host.cover_hook) at its full size: a small box like the game's own, a sword
// or a shield on it, and four corners that close on it. They dock as the blow
// lands. Press then and the box bursts; a little early, it nods; too early or
// not at all, it breaks in two and falls. What is written springs out letter
// by letter, as the damage does.
//
// timed_art.png is ours (tools/timed_art.py); its letters are Almendra's
// (SIL OFL). With the HD art off timed.odin draws the plain squares.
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
ART_W :: 2176
@(private = "file")
ART_H :: 712
// Pieces of it: x, y, w, h.
@(private = "file")
BOX :: [4]f32{0, 0, 224, 224} // the parry's lies to its right
@(private = "file")
CORNER :: [4]f32{450, 2, 102, 102} // of the top left, its point at 6, 6
@(private = "file")
GLOW :: [4]f32{576, 0, 128, 128}
@(private = "file")
RAY :: [4]f32{704, 0, 64, 128}
@(private = "file")
LETTERS :: "PerfitocBmGdEuMs!"
@(private = "file", rodata)
ADVANCE := [17]f32{65.4, 53.6, 48.5, 40.7, 36.7, 41.8, 57.3, 46.7, 69.2, 97.3, 62.4, 61.2, 58.9, 67.2, 94.9, 46.9, 29.1}
@(private = "file")
CELL :: [2]f32{128, 156}
@(private = "file")
CELL_Y :: 232
@(private = "file")
CELL_STEP :: 158

// Sizes in the game's pixels, 240 to the window's height.
@(private = "file")
BOX_HALF :: 15.5
@(private = "file")
CLOSE_STEP :: 3.4 // how far a corner comes in a game frame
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

@(private = "file")
RESULT_S := [Timed_Grade]f32 {
	.Miss    = 0.95,
	.Good    = 1.05,
	.Perfect = 1.15,
}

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
	if s < 0 || s > RESULT_S[art.grade] {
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
		switch art.grade {
		case .Perfect:
			perfect_draw(s)
		case .Good:
			good_draw(s)
		case .Miss:
			miss_draw(s)
		}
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
tinted :: proc(c: [3]f32, a: f32) -> sdl.Color {
	return {u8(clamp(c.r, 0, 1) * 255), u8(clamp(c.g, 0, 1) * 255), u8(clamp(c.b, 0, 1) * 255), u8(clamp(a, 0, 1) * 255)}
}

@(private = "file")
turned :: proc(d: [2]f32, angle: f32) -> [2]f32 {
	s, c := math.sincos(angle)
	return {d.x * c - d.y * s, d.x * s + d.y * c}
}

// Piece `src` with its point `pin` (of its size, 0 .. 1) at `at`, `size` game
// pixels, turned about the pin.
@(private = "file")
piece :: proc(src: [4]f32, at: [2]f32, size: [2]f32, angle: f32, col: [3]f32, a: f32, light := false, pin := [2]f32{0.5, 0.5}) {
	if a <= 0.004 {
		return
	}
	v: [4]host.Shape_Vertex
	for &p, i in v {
		k := [2]f32{f32(i & 1), f32(i >> 1)}
		d := turned((k - pin) * size * art.u, angle)
		p = {at = {at.x + d.x, at.y + d.y}, color = tinted(col, a), tex = {(src.x + src.z * k.x) / ART_W, (src.y + src.w * k.y) / ART_H}}
	}
	idx := [6]i32{0, 1, 2, 2, 1, 3}
	sdl.SetTextureBlendMode(art.tex, light ? .ADD : .BLEND)
	host.draw_shape(art.r, art.tex, raw_data(v[:]), 4, raw_data(idx[:]), 6)
}

@(private = "file")
eased :: proc(t: f32) -> f32 {
	k := 1 - clamp(t, 0, 1)
	return 1 - k * k * k
}

@(private = "file")
box_src :: proc() -> [4]f32 {
	b := BOX
	b.x = art.attack ? 0 : BOX.z
	return b
}

@(private = "file")
BOX_SIZE :: [2]f32{BOX_HALF * 2 * 224 / 188, BOX_HALF * 2 * 224 / 188}

@(private = "file")
glow :: proc(at: [2]f32, radius: f32, col: [3]f32, a: f32) {
	piece(GLOW, at, {radius * 2, radius * 2}, 0, col, a, true)
}

// The four corners, `out` game pixels off the box, each turned by `spin`
// more and fallen by `fall`.
@(private = "file")
corners :: proc(out, spin: f32, col: [3]f32, a: f32, fall: f32 = 0) {
	for k in 0 ..< 4 {
		way := turned({-1, -1}, f32(k) * math.PI / 2)
		at := art.mid + (way * (BOX_HALF + 3 + out) + {0, fall * (1 + 0.35 * f32(k & 1))}) * art.u
		piece(CORNER, at, {15, 15}, f32(k) * math.PI / 2 + spin * (k & 1 == 0 ? 1 : -1), col, a, pin = {0.06, 0.06})
	}
}

@(private = "file")
PALE :: [3]f32{1, 0.95, 0.84}
@(private = "file")
GOLD :: [3]f32{1, 0.78, 0.30}
@(private = "file")
EMBER :: [3]f32{1, 0.46, 0.16}

@(private = "file")
cue_draw :: proc(left: f32) {
	come := clamp((f32(TIMED_CUE) - left) / 3, 0, 1)
	near := clamp(1 - (left - TIMED_PERFECT) / TIMED_GOOD, 0, 1) // the good frames
	hot := clamp(1 - (left - 0.5) / TIMED_PERFECT, 0, 1) // the perfect ones
	if near > 0 {
		glow(art.mid, 34 + 10 * hot, EMBER, 0.35 * near + 0.45 * hot)
	}
	grow := 0.86 + 0.14 * eased(come) + 0.05 * hot
	piece(box_src(), art.mid, BOX_SIZE * grow, 0, 1, come)
	col := PALE + (GOLD - PALE) * near
	col += (EMBER - col) * hot
	corners(left * CLOSE_STEP, 0, col, come)
}

// A number 0 .. 1 that is always the same for n.
@(private = "file")
luck :: proc(n: int) -> f32 {
	h := u32(n) * 374761393 + 668265263
	h = (h ~ (h >> 13)) * 1274126177
	return f32((h ~ (h >> 16)) & 0xffffff) / 16777216
}

@(private = "file")
sparks :: proc(s: f32, n: int, col: [3]f32, force: f32) {
	for i in 0 ..< n {
		life := 0.35 + 0.45 * luck(i * 3)
		if s >= life {
			continue
		}
		angle := (f32(i) + luck(i * 3 + 1)) / f32(n) * math.TAU
		drag := (1 - math.exp(-5 * s)) / 5
		far := (70 + 190 * luck(i * 3 + 2)) * force * drag
		at := art.mid + ([2]f32{math.cos(angle), math.sin(angle)} * (12 + far) + {0, 70 * s * s}) * art.u
		k := 1 - s / life
		glow(at, 4.2 * k + 1, col, k)
		glow(at, 1.6 * k + 0.5, 1, k)
	}
}

// A word under the box: letter after letter springs up and lands. In its
// last moments it goes up and out; with `sink`, it drops.
@(private = "file")
word :: proc(s: string, row: int, t, all, hop: f32, sink := false) {
	SIZE :: 0.235 // game pixels a pixel of the letters
	letter :: proc(c: rune) -> int {
		for k, i in LETTERS {
			if k == c {
				return i
			}
		}
		return -1
	}
	wide, n := f32(0), 0
	for c in s {
		if i := letter(c); i >= 0 {
			wide += ADVANCE[i]
			n += 1
		}
	}
	x := -wide * SIZE / 2
	at := 0
	for c in s {
		i := letter(c)
		if i < 0 {
			continue
		}
		q := t - f32(at) * 0.036
		at += 1
		w := ADVANCE[i] * SIZE
		if q > 0 {
			// Two bounces and a rest.
			up := abs(math.sin(q * 9.5)) * math.exp(-4.6 * q) * hop
			if q * 9.5 > 3 * math.PI {
				up = 0
			}
			grow := 1 + 0.75 * math.exp(-16 * q)
			a := clamp(q / 0.05, 0, 1)
			gone := clamp((t - (all - 0.24)) / 0.24, 0, 1)
			y := 33 - up
			turn := f32(0)
			if sink {
				drop := clamp((q - 0.30) / 0.45, 0, 1)
				y += drop * drop * 26
				turn = (luck(at) - 0.5) * 1.6 * drop
				a *= 1 - drop
			} else {
				y -= gone * gone * 7
				a *= 1 - gone
			}
			size := CELL * SIZE * grow
			mid := art.mid + {x + w / 2, y - 6} * art.u
			// The letter's own middle in its cell: 14 in, its height over 112.
			pin := [2]f32{(14 + ADVANCE[i] / 2) / CELL.x, 82.0 / CELL.y}
			piece({f32(i) * CELL.x, CELL_Y + f32(row) * CELL_STEP, CELL.x, CELL.y}, mid, size, turn, 1, a, pin = pin)
		}
		x += w
	}
}

@(private = "file")
perfect_draw :: proc(s: f32) {
	k := eased(s / 0.45)
	fade := 1 - clamp((s - 0.12) / 0.38, 0, 1)
	glow(art.mid, 46 + 40 * k, EMBER, 0.95 * fade)
	for i in 0 ..< 12 {
		angle := f32(i) * math.TAU / 12 + 0.5 * k + (i & 1 == 0 ? 0 : 0.12)
		long := (i & 1 == 0 ? f32(74) : 50) * (0.35 + 0.65 * k)
		way := turned({0, 1}, angle)
		piece(RAY, art.mid + way * (6 + 14 * k) * art.u, {15 * (1 - 0.4 * k), long}, angle, GOLD, fade, true, {0.5, 0})
	}
	corners(46 * k, 1.4 * k, GOLD, 1 - clamp(s / 0.36, 0, 1))
	size := BOX_SIZE * (1.05 + 0.42 * k)
	piece(box_src(), art.mid, size, 0, 1, fade)
	white := 1 - clamp(s / 0.16, 0, 1)
	piece(box_src(), art.mid, size, 0, {1, 0.9, 0.7}, white, true)
	glow(art.mid, 30, 1, white)
	sparks(s, 26, EMBER, 1)
	glow(art.mid + {0, 28 * art.u}, 44, EMBER, 0.30 * clamp(s / 0.1, 0, 1) * (1 - clamp((s - 0.7) / 0.4, 0, 1)))
	word(tr("Perfect!"), 0, s - 0.04, RESULT_S[.Perfect] - 0.04, 27)
}

@(private = "file")
good_draw :: proc(s: f32) {
	nod := 1 + 0.16 * math.sin(clamp(s / 0.22, 0, 1) * math.PI)
	fade := 1 - clamp((s - 0.34) / 0.26, 0, 1)
	COLD :: [3]f32{0.55, 0.76, 1}
	glow(art.mid, 40, COLD, 0.55 * (1 - clamp(s / 0.4, 0, 1)))
	piece(box_src(), art.mid, BOX_SIZE * nod, 0, 1, fade)
	corners(3 * (nod - 1) * 6, 0, {0.86, 0.93, 1}, fade)
	sparks(s, 10, COLD, 0.6)
	word(tr("Good"), 1, s - 0.03, RESULT_S[.Good] - 0.03, 16)
}

// Where the box cracks: how far across, down its height.
@(private = "file", rodata)
CRACK := [7][2]f32{{0.44, 0}, {0.52, 0.17}, {0.41, 0.33}, {0.57, 0.52}, {0.46, 0.68}, {0.55, 0.84}, {0.48, 1}}

@(private = "file")
miss_draw :: proc(s: f32) {
	jolt := math.sin(s * 70) * 2.2 * (1 - clamp(s / 0.16, 0, 1))
	q := max(s - 0.10, 0)
	fade := 1 - clamp((s - 0.30) / 0.36, 0, 1)
	grey := [3]f32{0.72, 0.66, 0.64}
	src := box_src()
	sdl.SetTextureBlendMode(art.tex, .BLEND)
	for side in 0 ..< 2 {
		way := side == 0 ? f32(-1) : 1
		off := [2]f32{jolt + way * (1.2 + 26 * q), 150 * q * q - 14 * q}
		angle := way * q * 1.5
		v: [14]host.Shape_Vertex
		idx: [36]i32
		for c, i in CRACK {
			for e in 0 ..< 2 {
				p := [2]f32{e == 0 ? c.x : f32(side), c.y}
				d := turned((p - 0.5) * BOX_SIZE, angle) + off
				v[i * 2 + e] = {at = {art.mid.x + d.x * art.u, art.mid.y + d.y * art.u}, color = tinted(grey, fade), tex = {(src.x + src.z * p.x) / ART_W, (src.y + src.w * p.y) / ART_H}}
			}
			if i < 6 {
				b := i32(i * 2)
				copy(idx[i * 6:], []i32{b, b + 1, b + 2, b + 2, b + 1, b + 3})
			}
		}
		host.draw_shape(art.r, art.tex, raw_data(v[:]), 14, raw_data(idx[:]), 36)
	}
	corners(2 + 20 * q, 2.2 * q, {0.62, 0.56, 0.54}, fade, 130 * q * q)
	if art.pressed {
		word(tr("Missed"), 2, s - 0.03, RESULT_S[.Miss] - 0.03, 7, true)
	}
}
