// The port's options, all of them, told in full (option_words.odin), at the
// left of the game as it runs: what is changed is seen as it changes. Opened
// by the camp menu's and the title's Options and by F1, on the field, in a
// battle or on the title. Holding Triangle shows the picture as the PS1 had
// it, for as long as it is held.
//
// The game's own options (sound, buttons, message speed) stay in its Setting
// screen, which the last chapter's last line opens.
package qol

import "core:fmt"
import "core:math"
import "core:strings"
import sdl "vendor:sdl2"

import cpu "ps:psx/cpu"
import host "ps:psx/host"

@(private = "file")
ROWS :: 8 // shown at once
@(private = "file")
LINE :: 72

@(private = "file")
hub: struct {
	open:     bool,
	shown:    f32,
	chapter:  int,
	row:      [len(OPTION_CHAPTERS)]int,
	top:      f32, // the first line shown, on its way
	band:     f32,
	page:     f32, // how far the chapter's lines have come in
	changed:  [OPTION_COUNT]bool,
	of:       [len(OPTION_WORDS)]int, // index into options
	ready:    bool,
	compare:  bool,
	kept:     Config,
	flash:    f32, // the value just changed
	note:     string,
	note_at:  f64,
	dark:     f32, // the kept field over a screen that is not the game's yet
	game:     bool, // the game's own Setting screen is asked for
}

@(private)
hub_open :: proc() -> bool {
	return hub.open
}

@(private)
hub_shows :: proc() -> bool {
	return hub.shown > 0
}

// Whether the camp menu is to go on into the game's Setting screen; asked
// once.
@(private)
hub_wants_game :: proc() -> bool {
	was := hub.game
	hub.game = false
	return was
}

@(private)
hub_wanting_game :: proc() -> bool {
	return hub.game
}

@(private = "file")
hub_ready :: proc() {
	if hub.ready {
		return
	}
	hub.ready = true
	for w, i in OPTION_WORDS {
		hub.of[i] = -1
		for o, k in options {
			if len(w.id) == len(o.section) + len(o.key) + 1 && strings.has_prefix(w.id, o.section) && strings.has_suffix(w.id, o.key) {
				hub.of[i] = k
			}
		}
		fmt.assertf(hub.of[i] >= 0, "no option %s", w.id)
	}
}

@(private)
hub_show :: proc() {
	hub_ready()
	config.window.fullscreen = host.window_options().fullscreen
	hub.open = true
	hub.page = 0
	hub.top = f32(top_wanted())
	hub.band = f32(hub.row[hub.chapter])
}

@(private)
hub_toggle :: proc() {
	if hub.open {
		hub_close()
	} else if ember_on() && (has_control() || cpu.lhu(GAME_MODE) == MODE_BATTLE_ || title_menu_up()) {
		hub_show()
	}
}

@(private = "file")
MODE_BATTLE_ :: 5

@(private = "file")
hub_close :: proc() {
	compare_end()
	hub.open = false
	dirty := false
	for c in hub.changed {
		dirty ||= c
	}
	if dirty && !options_save(hub.changed[:]) {
		host.osd_toast(say("Os ajustes nao foram salvos", "Settings not saved"))
		return
	}
	hub.changed = {}
}

// Lines of the chapter: its options, and in the last the game's own.
@(private = "file")
lines :: proc() -> int {
	return OPTION_CHAPTERS[hub.chapter].count + (hub.chapter == len(OPTION_CHAPTERS) - 1 ? 1 : 0)
}

@(private = "file")
option_at :: proc(row: int) -> ^Option {
	c := OPTION_CHAPTERS[hub.chapter]
	return row < c.count ? &options[hub.of[c.first + row]] : nil
}

@(private = "file")
top_wanted :: proc() -> int {
	return clamp(hub.row[hub.chapter] - ROWS / 2, 0, max(lines() - ROWS, 0))
}

// The buttons pressed since, and those held; the game sees none of them.
@(private)
hub_pad :: proc(fresh, held: u16) -> u16 {
	if hub.compare {
		if held & host.PAD_TRIANGLE == 0 {
			compare_end()
		}
		return 0
	}
	row := &hub.row[hub.chapter]
	switch {
	case fresh & host.PAD_TRIANGLE != 0:
		compare_begin()
	case fresh & (host.PAD_L1 | host.PAD_R1) != 0:
		n := len(OPTION_CHAPTERS)
		hub.chapter = (hub.chapter + (fresh & host.PAD_R1 != 0 ? 1 : n - 1)) % n
		hub.page = 0
		hub.top = f32(top_wanted())
		hub.band = f32(hub.row[hub.chapter])
		title_sound(.Move)
	case fresh & (host.PAD_UP | host.PAD_DOWN) != 0:
		row^ = (row^ + (fresh & host.PAD_DOWN != 0 ? 1 : lines() - 1)) % lines()
		title_sound(.Move)
	case fresh & (host.PAD_LEFT | host.PAD_RIGHT) != 0:
		change(fresh & host.PAD_RIGHT != 0 ? 1 : -1)
	case fresh & host.PAD_SQUARE != 0:
		back_to_first()
	case fresh & cancel_button() != 0:
		title_sound(.Move)
		hub_close()
	case fresh & (confirm_button() | host.PAD_START) != 0:
		if option_at(row^) == nil {
			title_sound(.Pick)
			hub_close()
			hub.game = true
		} else {
			change(1, true)
		}
	}
	return 0
}

@(private = "file")
cancel_button :: proc() -> u16 {
	return confirm_button() == host.PAD_CROSS ? host.PAD_CIRCLE : host.PAD_CROSS
}

// The next value; `round` begins again after the last.
@(private = "file")
change :: proc(dir: int, round := false) {
	o := option_at(hub.row[hub.chapter])
	if o == nil {
		return
	}
	moved := option_step(o^, dir)
	if !moved && round {
		for option_step(o^, -dir) {
			moved = true
		}
	}
	if moved {
		hub.changed[option_index(o)] = true
		hub.flash = 1
		title_sound(.Move)
	}
}

@(private = "file")
option_index :: proc(o: ^Option) -> int {
	return int(uintptr(o) - uintptr(&options[0])) / size_of(Option)
}

// The option as it is with no file: the same place in config_default.
@(private = "file")
first_value :: proc(o: ^Option) -> Option {
	was := o^
	move :: proc(p: ^$T) -> ^T {
		return (^T)(uintptr(&config_default) + (uintptr(p) - uintptr(&config)))
	}
	#partial switch v in o.value {
	case ^bool:
		was.value = move(v)
	case ^f64:
		was.value = move(v)
	case ^int:
		was.value = move(v)
	case:
		raw := (^rawptr)(&was.value)
		raw^ = rawptr(uintptr(&config_default) + (uintptr(raw^) - uintptr(&config)))
	}
	return was
}

@(private = "file")
back_to_first :: proc() {
	o := option_at(hub.row[hub.chapter])
	if o == nil {
		return
	}
	want := option_ini_text(first_value(o))
	if option_ini_text(o^) == want {
		return
	}
	// Down to its least, then up to it.
	if option_toggles(o^) {
		option_step(o^, 1)
	} else {
		for option_step(o^, -1) {}
		for option_ini_text(o^) != want && option_step(o^, 1) {}
	}
	hub.changed[option_index(o)] = true
	hub.flash = 1
	title_sound(.Pick)
}

// ------------------------------------------------------------- as it once was

@(private = "file")
compare_begin :: proc() {
	hub.compare = true
	hub.kept = config
	c := &config
	c.window_hd_art, c.window_hd_sprites, c.window_hd_maps, c.window_hd2d = false, false, false, false
	c.window_cast_shadows, c.window_smooth_effects, c.window_smooth_textures = false, false, false
	c.window_bloom_effects, c.window_depth_of_field, c.window_color_grade, c.window_vignette = false, false, false, false
	c.window_water, c.window_particles, c.window_hit_effects = false, false, false
	c.window_hud = .Classic
	c.window_time_of_day, c.window_weather = {}, {}
	compare_apply()
}

@(private = "file")
compare_end :: proc() {
	if !hub.compare {
		return
	}
	hub.compare = false
	config = hub.kept
	compare_apply()
}

@(private = "file")
compare_apply :: proc() {
	for o in options {
		if o.key == "hd_art" && o.apply != nil {
			o.apply()
		}
	}
}

// ------------------------------------------------------------------- drawing

@(private)
hub_draw :: proc() {
	em_toward(&hub.shown, hub.open ? 1 : 0, hub.open ? 11 : 16)
	if hub.shown <= 0 {
		return
	}
	em_toward(&hub.page, 1, 12)
	em_toward(&hub.top, f32(top_wanted()), 16)
	em_toward(&hub.band, f32(hub.row[hub.chapter]), 22)
	em_toward(&hub.flash, 0, 7)
	u, w, h := em.u, em.w, em.h
	a := em_ease(hub.shown)
	// Until the field is back under it, the field as it was.
	live := has_control() || cpu.lhu(GAME_MODE) == MODE_BATTLE_ || title_menu_up()
	em_toward(&hub.dark, live ? 0 : 1, live ? 5 : 40)
	// The game's picture moves over, for who stands in its middle to be seen.
	if part := (hub.compare ? 0 : a) * (title_menu_up() ? 0 : 0.19); part > 0.001 {
		em_fill(0, 0, w, h, EM_INK, 1)
		host.picture_put({i32(w * part), 0, i32(w), i32(h)})
		// Its edge lies under the ink.
		em_shade(w * part, 0, w * part + 520 * u, h, EM_INK, 1, 0)
	}
	if hub.dark > 0 && hub.open {
		em_back(0.8, hub.dark)
	}
	if hub.compare {
		// Out of the way, but for its name.
		s := say("Como era no PS1", "As the PS1 had it")
		tw := em_width(s, .Bold, 44)
		em_band(84 * u - 40 * u, h - 150 * u, tw + 220 * u, 84 * u, EM_EMBER, 0.95, .Dab)
		em_text(s, .Bold, 84 * u, h - 94 * u, 44, EM_DARK, 1, false)
		return
	}
	slide := -60 * (1 - a) * u
	x := 92 * u + slide
	wide := min(1090 * u, w * 0.62)
	right := x + wide

	em_shade(0, 0, right + 60 * u, h, EM_INK, (title_menu_up() ? 0.985 : 0.95) * a, (title_menu_up() ? 0.96 : 0.86) * a)
	em_shade(right + 60 * u, 0, right + 420 * u, h, EM_INK, (title_menu_up() ? 0.96 : 0.86) * a, 0)

	em_text(say("Opções", "Options"), .Black, x, 128 * u, 74, EM_CREAM, a)

	// The chapters.
	chapter := OPTION_CHAPTERS[hub.chapter]
	STEP :: 84
	cx := right - STEP * f32(len(OPTION_CHAPTERS) - 1) * u - 74 * u
	for c, i in OPTION_CHAPTERS {
		on := i == hub.chapter
		px := cx + f32(i) * STEP * u
		if on {
			em_mark(.Glow, px, 104 * u, 190, {1, 0.45, 0.12}, 0.35 * a, true)
		}
		em_mark(c.mark, px, 104 * u, on ? 62 : 50, on ? EM_EMBER : EM_DULL, (on ? 1 : 0.62) * a)
	}
	key(say("L1", "L1"), cx - 78 * u, 104 * u, a)
	key(say("R1", "R1"), right - 12 * u, 104 * u, a)
	em_fill(x, 176 * u, right, 176 * u + max(2 * u, 1), EM_EMBER, 0.55 * a)

	p := em_ease(hub.page) * a
	drift := 26 * (1 - em_ease(hub.page)) * u
	em_text(say(chapter.pt, chapter.en), .Black, x + drift, 252 * u, 54, EM_EMBER, p)
	em_text(say(chapter.about_pt, chapter.about_en), .Plain, x + drift, 306 * u, 36, EM_DULL, p)

	// The lines.
	y0 := 352 * u
	n := lines()
	row := hub.row[hub.chapter]
	band_y := y0 + (hub.band - hub.top) * LINE * u
	em_band(x - 56 * u, band_y - 8 * u, wide * 1.42, (LINE + 16) * u, EM_EMBER, 0.95 * p)
	for i in 0 ..< n {
		at := f32(i) - hub.top
		if at < -0.95 || at > ROWS - 0.05 {
			continue
		}
		edge := clamp(min(at + 1, ROWS - at), 0, 1)
		on := em_ease(1 - abs(hub.band - f32(i)) * 1.6)
		col := EM_CREAM + (EM_DARK - EM_CREAM) * on
		y := y0 + (at * LINE + 50) * u
		o := option_at(i)
		if o == nil {
			em_text(say("Som, botões e mensagens do jogo", "The game's sound, buttons and messages"), .Bold, x + drift, y, 44, col, p * edge, on < 0.5)
			em_mark(.Right, right - 22 * u, y - 15 * u, 40, col, p * edge)
			continue
		}
		words := OPTION_WORDS[chapter.first + i]
		em_text(say(words.pt, words.en), .Bold, x + drift, y, 44, col, p * edge, on < 0.5)
		value_draw(o^, right, y, col, on, p * edge)
	}
	if n > ROWS {
		// Where in the list.
		bar := f32(ROWS) * LINE * u
		em_fill(right + 34 * u, y0, right + 38 * u, y0 + bar, EM_DULL, 0.25 * p)
		em_fill(right + 32 * u, y0 + bar * hub.top / f32(n), right + 40 * u, y0 + bar * (hub.top + ROWS) / f32(n), EM_EMBER, 0.9 * p)
	}

	// What it does.
	y := y0 + (ROWS * LINE + 34) * u
	em_fill(x, y, right, y + max(2 * u, 1), EM_EMBER, 0.55 * a)
	y += 58 * u
	if o := option_at(row); o != nil {
		words := OPTION_WORDS[chapter.first + row]
		y = em_paragraph(say(words.about_pt, words.about_en), .Plain, x, y, wide, 40, 52, EM_CREAM, p)
		first := first_value(o)
		foot := fmt.tprintf("%s: %s", say("Padrão", "Default"), value_text(first))
		if o.restart != nil && o.restart() {
			foot = fmt.tprintf("%s   ·   %s", foot, say("Vale quando o jogo abrir de novo", "Takes effect when the game is opened again"))
		}
		em_text(foot, .Bold, x, max(y + 8 * u, 1262 * u), 32, EM_EMBER, p)
	} else {
		em_paragraph(say("Volume, som, botões do controle, velocidade das mensagens e o resto do que o jogo original deixava ajustar.", "Volume, sound, the pad's buttons, message speed and whatever else the original let you set."), .Plain, x, y, wide, 40, 52, EM_CREAM, p)
	}

	// The buttons.
	bx := x
	hint :: proc(m: Ember_Mark, s: string, x: ^f32, a: f32) {
		y := 1372 * em.u
		em_mark(m, x^ + 20 * em.u, y, 44, EM_CREAM, 0.9 * a)
		x^ += 54 * em.u
		x^ += em_text(s, .Bold, x^, y + 12 * em.u, 32, EM_DULL, a) + 40 * em.u
	}
	cross := confirm_button() == host.PAD_CROSS
	hint(cross ? .Cross : .Circle, say("Mudar", "Change"), &bx, a)
	hint(cross ? .Circle : .Cross, say("Voltar", "Back"), &bx, a)
	hint(.Square, say("Usar o padrão", "Use the default"), &bx, a)
	hint(.Triangle, say("Segure para ver como era", "Hold to see it as it was"), &bx, a)
}

// A small key's name.
@(private = "file")
key :: proc(s: string, x, y, a: f32) {
	u := em.u
	em_fill(x - 24 * u, y - 19 * u, x + 24 * u, y + 19 * u, EM_CREAM, 0.16 * a)
	em_text(s, .Bold, x - em_width(s, .Bold, 28) / 2, y + 10 * u, 28, EM_CREAM, 0.9 * a, false)
}

@(private = "file")
value_text :: proc(o: Option) -> string {
	if v, is := o.value.(^bool); is {
		return v^ ? say("Ligado", "On") : say("Desligado", "Off")
	}
	return tr_plain(option_text(o))
}

// The value, its right end at `right`: a switch, or what it is between the
// ways it can go.
@(private = "file")
value_draw :: proc(o: Option, right, y: f32, col: [3]f32, on, a: f32) {
	u := em.u
	if v, is := o.value.(^bool); is {
		// A switch.
		w, h := 74 * u, 36 * u
		x, top := right - w, y - 33 * u
		line := max(math.round(3 * u), 1)
		if v^ {
			em_fill(x, top, x + w, top + h, on > 0.5 ? EM_DARK : EM_EMBER, a)
			em_fill(x + w - h + 6 * u, top + 6 * u, x + w - 6 * u, top + h - 6 * u, on > 0.5 ? EM_EMBER : EM_DARK, a)
		} else {
			em_fill(x, top, x + w, top + line, col, 0.65 * a)
			em_fill(x, top + h - line, x + w, top + h, col, 0.65 * a)
			em_fill(x, top + line, x + line, top + h - line, col, 0.65 * a)
			em_fill(x + w - line, top + line, x + w, top + h - line, col, 0.65 * a)
			em_fill(x + 8 * u, top + 8 * u, x + h - 8 * u, top + h - 8 * u, col, 0.65 * a)
		}
		s := value_text(o)
		em_text_right(s, .Plain, x - 22 * u, y, 38, col, (v^ ? 1 : 0.75) * a, on < 0.5)
		return
	}
	s := value_text(o)
	x := right
	if on > 0.02 {
		em_mark(.Right, x - 12 * u, y - 14 * u, 34, EM_DARK, a * on)
		x -= 44 * u * on
	}
	em_text_right(s, .Bold, x, y, 40, col, a, on < 0.5)
	if on > 0.02 {
		em_mark(.Right, x - em_width(s, .Bold, 40) - 34 * u, y - 14 * u, 34, EM_DARK, a * on, flip = true)
	}
}
