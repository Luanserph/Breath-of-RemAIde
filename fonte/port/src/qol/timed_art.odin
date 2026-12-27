// The timed hits' picture (timed.odin), drawn in the window over the game's
// (host.cover_hook) at its full size: a small plate with a sword or a shield,
// and a light that flies to its middle and gets there as the blow lands. The
// nearer the light, the more golden the plate. Pressed in time, it turns gold
// or silver and the word springs up in it; let by, the light goes on past and
// the plate goes to stone, cracks and falls apart.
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
ART_W :: 1600
@(private = "file")
ART_H :: 600
// Pieces of it: x, y, w, h.
@(private = "file")
Plate :: enum u8 {
	Wait,
	Gold,
	Silver,
	Stone,
}
@(private = "file", rodata)
PLATES := [Plate][4]f32{.Wait = {0, 0, 520, 176}, .Gold = {520, 0, 520, 176}, .Silver = {0, 176, 520, 176}, .Stone = {520, 176, 520, 176}}
// The plate itself within its piece, without its shade.
@(private = "file")
BODY :: [4]f32{26, 24, 468, 122}
@(private = "file")
GLOW :: [4]f32{1200, 80, 128, 128}
@(private = "file")
STAR :: [4]f32{1336, 80, 128, 128}
@(private = "file")
SWORD :: [4]f32{1050, 208, 124, 124}
@(private = "file")
SHIELD :: [4]f32{1178, 206, 124, 124}
@(private = "file", rodata)
WORDS := [2][Timed_Grade][4]f32 {
	{.Perfect = {0, 360, 348, 112}, .Good = {680, 360, 186, 112}, .Miss = {0, 480, 226, 112}},
	{.Perfect = {354, 360, 320, 112}, .Good = {872, 360, 215, 112}, .Miss = {232, 480, 274, 112}},
}

// Game pixels (240 to the window's height) a pixel of the art.
@(private = "file")
SCALE :: 80.0 / 468
@(private = "file")
SPOT :: [2]f32{0, -104} // from the window's middle: over the fight
// The whole, small enough to leave the fight in sight.
@(private = "file")
SMALL :: 0.52

@(private = "file")
art: struct {
	next:    proc(r: ^sdl.Renderer, w, h: i32),
	tex:     ^sdl.Texture,
	failed:  bool,
	begun:   time.Tick,
	attack:  bool,
	barred:  bool,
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
	art.barred = false
}

// A blow nobody can parry landed.
@(private)
timed_art_barred :: proc() {
	art.at, art.shown, art.barred, art.attack = now(), true, true, false
}

// Once a game frame: how many are left to the next blow, -1 for none.
@(private)
timed_art_cue :: proc(left: int, attack, barred: bool, frame: u32) {
	if frame != art.frame || left != art.left {
		art.left, art.left_at, art.frame = left, now(), frame
		if left >= 0 {
			art.attack, art.barred = attack, barred
		}
	}
}

// Seconds a result shows.
@(private = "file")
RESULT_S :: 1.2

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
	art.u = f32(h) / 240 * SMALL
	art.mid = {f32(w) / 2, f32(h) / 2} + SPOT * f32(h) / 240
	if art.shown && art.barred {
		barred_draw(1, 1 - smoothed((s - 0.5) / 0.3))
	} else if art.shown {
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
byte_of :: proc(v: f32) -> u8 {
	return u8(clamp(v, 0, 1) * 255 + 0.5)
}

// Piece `src` with its point `pin` (0 .. 1 of it) at `at`, game pixels from the
// plate's middle, `grow` times its size, turned about the pin.
@(private = "file")
piece :: proc(src: [4]f32, at: [2]f32, grow: f32, a: f32, col := [3]f32{1, 1, 1}, light := false, flip := false, pin := [2]f32{0.5, 0.5}, turn: f32 = 0) {
	if a <= 0.004 {
		return
	}
	s := sdl.Rect{i32(src.x), i32(src.y), i32(src.z), i32(src.w)}
	w, h := src.z * SCALE * grow * art.u, src.w * SCALE * grow * art.u
	p := art.mid + at * art.u
	px := flip ? 1 - pin.x : pin.x
	d := sdl.FRect{p.x - w * px, p.y - h * pin.y, w, h}
	about := sdl.FPoint{w * px, h * pin.y}
	sdl.SetTextureBlendMode(art.tex, light ? .ADD : .BLEND)
	sdl.SetTextureColorMod(art.tex, byte_of(col.r), byte_of(col.g), byte_of(col.b))
	sdl.SetTextureAlphaMod(art.tex, byte_of(a))
	sdl.RenderCopyExF(art.r, art.tex, &s, &d, f64(turn), &about, flip ? .HORIZONTAL : .NONE)
}

@(private = "file")
glow :: proc(at: [2]f32, radius: f32, col: [3]f32, a: f32) {
	piece(GLOW, at, radius * 2 / (128 * SCALE), a, col, true)
}

@(private = "file")
star :: proc(at: [2]f32, radius: f32, col: [3]f32, a: f32) {
	piece(STAR, at, radius * 2 / (128 * SCALE), a, col, true)
}

@(private = "file")
eased :: proc(t: f32) -> f32 {
	k := 1 - clamp(t, 0, 1)
	return 1 - k * k * k
}

@(private = "file")
smoothed :: proc(t: f32) -> f32 {
	t := clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
}

// Past its end and back.
@(private = "file")
sprung :: proc(t: f32) -> f32 {
	t := clamp(t, 0, 1) - 1
	return 1 + 2.7 * t * t * t + 1.7 * t * t
}

@(private = "file")
WARM :: [3]f32{1, 0.90, 0.62}
@(private = "file")
AMBER :: [3]f32{1, 0.62, 0.20}

// Where the light is at p: 0 where it starts, by the attacker, 1 in the middle
// of the plate, and on past it.
@(private = "file")
flight :: proc(p: f32) -> [2]f32 {
	from, over := [2]f32{112, 14}, [2]f32{54, -9}
	if !art.attack {
		from.x, over.x = -from.x, -over.x
	}
	if p <= 1 {
		q := 1 - p
		return from * q * q + over * 2 * q * p
	}
	return -over * 2 * (p - 1) + [2]f32{0, 30} * (p - 1) * (p - 1)
}

// The light at p with what trails behind it.
@(private = "file")
light_draw :: proc(p, a: f32) {
	TAIL :: 30
	for i := TAIL; i > 0; i -= 1 {
		q := p - f32(i) * 0.014
		if q < 0 {
			continue
		}
		k := 1 - f32(i) / TAIL
		at := flight(q)
		glow(at, 1.2 + 5.2 * k * k, AMBER, 0.42 * k * a)
		glow(at, 0.6 + 2.2 * k * k, WARM, 0.75 * k * a)
	}
	at := flight(p)
	t := f32(now())
	glow(at, 15, AMBER, 0.55 * a)
	glow(at, 6, {1, 1, 0.92}, a)
	star(at, 13 + 2.5 * math.sin(t * 24), WARM, 0.95 * a)
}

@(private = "file")
mark :: proc(at: [2]f32, grow, a: f32, col := [3]f32{1, 1, 1}) {
	piece(art.attack ? SWORD : SHIELD, at, grow, a, col)
}

// The plate of a blow that cannot be parried: no light flies to it.
@(private = "file")
barred_draw :: proc(come, a: f32) {
	RED :: [3]f32{1, 0.42, 0.34}
	beat := 0.5 + 0.5 * math.sin(f32(now()) * 14)
	glow({0, 0}, 54, {1, 0.18, 0.10}, (0.22 + 0.20 * beat) * a)
	grow := 0.8 + 0.2 * sprung(come)
	piece(PLATES[.Stone], {0, 0}, grow, a, RED)
	piece(SHIELD, {0, 0}, 0.78 * grow, a, {0.62, 0.52, 0.52})
	// A stroke across the shield.
	size := [2]f32{15, 1.7} * art.u
	c, n: f32 = 0.78, 0.62
	v: [4]host.Shape_Vertex
	for &p, i in v {
		d := [2]f32{i & 1 == 0 ? -size.x : size.x, i < 2 ? -size.y : size.y} / 2 * grow
		p = {at = {art.mid.x + d.x * c - d.y * n, art.mid.y + d.x * n + d.y * c}, color = {255, 70, 48, byte_of(a)}}
	}
	idx := [6]i32{0, 1, 2, 2, 1, 3}
	host.draw_shape(art.r, nil, raw_data(v[:]), 4, raw_data(idx[:]), 6)
	if em_ready() {
		word := say("Indefensável", "Can't be parried")
		em_text(word, .Bold, art.mid.x - em_width(word, .Bold, 40) / 2, art.mid.y + 86 * em.u, 40, {1, 0.84, 0.74}, a)
	}
}

@(private = "file")
cue_draw :: proc(left: f32) {
	come := clamp((f32(TIMED_CUE) - left) / 3, 0, 1)
	if art.barred {
		barred_draw(come, come)
		return
	}
	p := clamp(1 - left / f32(TIMED_CUE), 0, 1)
	near := smoothed(1 - (left - TIMED_PERFECT + 0.5) / 7)
	grow := 0.8 + 0.2 * sprung(come) + 0.05 * near
	glow({0, 0}, 52, AMBER, 0.40 * near)
	piece(PLATES[.Wait], {0, 0}, grow, come)
	piece(PLATES[.Gold], {0, 0}, grow, near)
	mark({0, 0}, 0.78 * grow, come)
	light_draw(p, come)
}

// The plate in five pieces: their edges across its top, middle and foot.
@(private = "file", rodata)
CRACKS := [6][3]f32{{0, 0, 0}, {0.24, 0.17, 0.22}, {0.38, 0.45, 0.40}, {0.63, 0.58, 0.66}, {0.80, 0.86, 0.78}, {1, 1, 1}}

@(private = "file")
fall_draw :: proc(q, a: f32) {
	src := PLATES[.Stone]
	size := [2]f32{src.z, src.w} * SCALE * art.u
	sdl.SetTextureBlendMode(art.tex, .BLEND)
	sdl.SetTextureColorMod(art.tex, 255, 255, 255)
	sdl.SetTextureAlphaMod(art.tex, 255)
	for i in 0 ..< 5 {
		l, r := CRACKS[i], CRACKS[i + 1]
		mid := [2]f32{(l[1] + r[1]) / 2, 0.5}
		way := f32(i) - 2
		late := max(q - 0.03 * abs(way), 0)
		off := [2]f32{way * 34 * late, 110 * late * late - 16 * late} * art.u
		s, c := math.sincos((way * 1.3 + (i & 1 == 0 ? 0.6 : -0.6)) * late)
		v: [6]host.Shape_Vertex
		for &p, k in v {
			at := [2]f32{k & 1 == 0 ? l[k / 2] : r[k / 2], f32(k / 2) / 2}
			d := (at - mid) * size
			to := art.mid + (mid - 0.5) * size + {d.x * c - d.y * s, d.x * s + d.y * c} + off
			p = {at = {to.x, to.y}, color = {255, 255, 255, byte_of(a)}, tex = {(src.x + src.z * at.x) / ART_W, (src.y + src.w * at.y) / ART_H}}
		}
		idx := [12]i32{0, 1, 2, 2, 1, 3, 2, 3, 4, 4, 3, 5}
		host.draw_shape(art.r, art.tex, raw_data(v[:]), 6, raw_data(idx[:]), 12)
	}
}

// How large what springs up is drawn after each game frame, as the damage is
// (popup.odin), and how high it hops.
@(private = "file", rodata)
SWELL := [?]f32{0.6, 1.5, 1.42, 1.28, 1.16, 1.08, 1.03, 1}
@(private = "file", rodata)
HOP := [?]f32{0, -5, -8, -9, -9, -8, -5, 0, -2, -3, -3, -2, 0}

@(private = "file")
along :: proc(v: []f32, at: f32) -> f32 {
	at := clamp(at, 0, f32(len(v) - 1))
	i := min(int(at), len(v) - 2)
	return v[i] + (v[i + 1] - v[i]) * (at - f32(i))
}

// The mark gives way to the left and the word springs up at its right.
@(private = "file")
word_draw :: proc(s, a: f32, down: f32 = 0) {
	src := WORDS[say("pt", "en") == "en" ? 1 : 0][art.grade]
	wide := (src.z - 24 + 96) * SCALE
	x := -wide / 2
	k := eased(s / 0.14)
	mark({(x + 8) * k, down}, 0.78, a)
	hop := along(HOP[:], (s - 0.05) * 30)
	piece(src, {x + (96 + (src.z - 24) / 2) * SCALE, hop + down + 0.4}, along(SWELL[:], (s - 0.05) * 30), a * clamp(s / 0.05, 0, 1))
}

@(private = "file")
result_draw :: proc(s: f32) {
	gone := smoothed((s - RESULT_S + 0.22) / 0.22)
	a := 1 - gone
	rise := [2]f32{0, -5 * gone}
	switch art.grade {
	case .Perfect:
		beat := 1 + 0.12 * math.sin(clamp(s / 0.20, 0, 1) * math.PI)
		glow(rise, 62, AMBER, 0.60 * a * (1 - 0.5 * smoothed(s / 0.6)))
		piece(PLATES[.Gold], rise, beat, a)
		word_draw(s, a, rise.y)
		if white := 1 - clamp(s / 0.16, 0, 1); white > 0 {
			piece(PLATES[.Gold], rise, beat, white, {1, 0.95, 0.8}, true)
			glow({0, 0}, 44, 1, white)
			star({0, 0}, 40 + 40 * (1 - white), WARM, white)
		}
		// Glints round it.
		for i in 0 ..< 9 {
			begin := 0.08 + 0.085 * f32(i)
			q := (s - begin) / 0.34
			if q <= 0 || q >= 1 {
				continue
			}
			n := f32(i)
			at := [2]f32{math.sin(n * 2.4) * 47, math.cos(n * 3.9) * 13}
			star(rise + at, 7 * math.sin(q * math.PI), WARM, a)
		}
	case .Good:
		beat := 1 + 0.07 * math.sin(clamp(s / 0.20, 0, 1) * math.PI)
		glow(rise, 48, {0.55, 0.75, 1}, 0.45 * a * (1 - smoothed(s / 0.5)))
		piece(PLATES[.Silver], rise, beat, a)
		word_draw(s, a, rise.y)
	case .Miss:
		// The light goes on by, and the plate to stone.
		p := 1 + s * 2
		if past := 1 - s / 0.30; past > 0 {
			light_draw(p, past)
		}
		stone := smoothed(s / 0.16)
		BREAK :: 0.46
		if s < BREAK {
			shake := math.sin(s * 80) * 1.4 * max(1 - s / 0.2, 0)
			piece(PLATES[.Gold], {shake, 0}, 1, 1 - stone)
			piece(PLATES[.Stone], {shake, 0}, 1, stone)
			if art.pressed {
				word_draw(s, 1)
			} else {
				mark({shake, 0}, 0.78, 1, [3]f32{1, 1, 1} * (1 - 0.35 * stone))
			}
			return
		}
		q := s - BREAK
		out := 1 - smoothed(q / 0.42)
		fall_draw(q, out)
		if art.pressed {
			word_draw(s, 1 - smoothed(q / 0.25), 30 * q * q * 4)
		}
	}
}
