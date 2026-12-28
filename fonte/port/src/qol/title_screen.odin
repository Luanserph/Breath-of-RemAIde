// The port's own title screen: a painting under a menu, drawn over the game's
// in the window (host.cover_hook), with hd/titulo.capa.jpg and the rest beside
// it; without them, or with the HD art off, the game's own shows.
//
// The game's title still runs under it. TITLE_STATE is 1 at "press start", 2
// at its menu and 3 once an entry was chosen; the menu here answers the pad
// instead (title_pad), and an entry sets the game's cursor and presses confirm
// for it. "Continue" is the port's: the save written last is loaded through
// the game's own load screen, its presses made and unseen (host.skipping),
// while Fou-Lu gathers his strike; then he cuts the picture in two and the
// field shows through.
//
// Fou-Lu's pictures are his battle's (the disc's PLAYER/PL6FF.EMI). How strong
// he stands tells how near the cursor is to Continue: sword drawn on it, down
// on a knee far from it.
package qol

import "core:bytes"
import "core:fmt"
import "core:image"
import _ "core:image/jpeg"
import _ "core:image/png"
import "core:math"
import "core:os"
import "core:strings"
import "core:thread"
import "core:time"
import sdl "vendor:sdl2"

import "ps:core"
import bios "ps:psx/bios"
import cpu "ps:psx/cpu"
import host "ps:psx/host"
import render "ps:psx/render"

@(private = "file")
TITLE_KIND :: 0x801148d0 // u16, 1 on the title screen, 2 in the opening movie
@(private = "file")
TITLE_STATE :: 0x801148d2 // u16
@(private = "file")
TITLE_CURSOR :: 0x801148e6 // u8: 0 New game, 1 Load, 2 Option
@(private = "file")
LOAD_CARD :: 0x8011bfb1 // u8, the load screen's memory card
@(private = "file")
LOAD_BLOCK :: 0x8011bfb2 // u8, its save number 0..14
@(private = "file")
LOAD_READ :: 0x8011bfae // u8, 1 once the card's saves show

// Offsets into a save: the header, then the game region from GAME_REGION.
@(private = "file")
SAVE_HEADER :: 0x180
@(private = "file")
SAVE_REGION :: 0x8011a94c

@(private = "file")
LAST_SAVE_FILE :: "bof4_ultimo.txt"

@(private = "file")
Entry :: enum {
	Continue,
	Load,
	New,
	Options,
	Quit,
}

@(private = "file")
Phase :: enum {
	Off, // not drawn
	Start,
	Menu,
	Leaving, // the game's own screen takes over
	Loading,
	Cut,
}

@(private = "file")
Picture :: struct {
	tex:  ^sdl.Texture,
	w, h: i32,
}

@(private = "file")
Last_Save :: struct {
	ok:      bool,
	card:    int,
	number:  int, // 0..14
	name:    string,
	level:   int,
	minutes: int,
}

@(private = "file")
title: struct {
	next_pad:  proc(held: u16) -> u16,
	ready:     bool,
	tried:     bool,
	cover:     Picture,
	logo:      Picture,
	letters:   Picture,
	hero:      Picture,
	glow:      Picture,
	scene:     Picture,
	sound:     sdl.AudioDeviceID,
	phase:     Phase,
	since:     f64, // when the phase began
	now:       f64,
	begun:     time.Tick,
	shown:     f32, // 0 .. 1
	menu:      f32, // how far the menu is in, 0 .. 1
	entry:     Entry,
	band:      f32, // where the chosen line's band is, in lines
	last:      Last_Save,
	translated: bool,
	held:      u16,
	press:     u16, // buttons pressed for the player
	press_for: int,
	movie:     f64, // when the opening movie began, 0 when it does not play
	movie_let: bool, // a press of its own came to skip it
	// Fou-Lu: how strong he stands, the pictures on their way, and since when.
	pose:      int,
	queue:     [24]Shot,
	queue_n:   int,
	queue_at:  int,
	shot_at:   f64,
	shot:      int,
	charge:    f32,
	// Loading.
	step:      int,
	waited:    int,
	total:     int,
}

@(private = "file")
Shot :: struct {
	at: i8, // a picture of the strip
	ms: i16,
}

// The strip: 12 pictures a row, his feet at HERO_FOOT.
@(private = "file")
HERO_CELL :: [2]i32{144, 128}
@(private = "file")
HERO_FOOT :: [2]i32{78, 101}
@(private = "file")
HERO_COLUMNS :: 12

// From one strength to the next: 0 on a knee, 1 standing, 2 a light in his
// hand, 3 sword drawn.
@(private = "file", rodata)
RISE := [3][]Shot {
	{{6, 90}, {5, 90}, {4, 90}, {2, 80}, {1, 80}, {23, 60}},
	{{23, 80}, {11, 90}},
	{{24, 70}, {25, 70}, {26, 90}, {27, 60}, {28, 60}, {29, 70}, {30, 70}, {31, 80}},
}
@(private = "file", rodata)
FALL := [3][]Shot {
	{{1, 80}, {2, 90}, {3, 110}, {4, 90}, {5, 90}, {6, 110}},
	{{23, 80}},
	{{29, 60}, {27, 60}, {25, 60}, {24, 70}, {23, 60}},
}
@(private = "file", rodata)
STAND := [4][]Shot {
	{{7, 400}},
	{{23, 400}},
	{{11, 90}, {12, 90}, {13, 90}, {14, 90}, {15, 90}, {16, 90}, {17, 90}, {18, 90}, {19, 90}, {20, 90}},
	{{32, 90}, {33, 90}, {34, 90}, {33, 90}},
}

@(private)
title_screen_init :: proc() -> bool {
	title.next_pad = host.pad_hook
	host.pad_hook = title_pad
	host.cover_hook = title_draw
	bios.card_write_hook = last_save_note
	title.begun = time.tick_now()
	if config.window_hd_art {
		unpacked.worker = thread.create_and_start(unpack, context)
	}
	return true
}

// ------------------------------------------------------------------- saves

@(private = "file")
save_number :: proc(name: string) -> int {
	i := strings.index(name, "BOF4")
	if i < 0 || len(name) < i + 6 {
		return -1
	}
	a, b := int(name[i + 4]) - '0', int(name[i + 5]) - '0'
	return a >= 0 && a <= 9 && b >= 0 && b <= 9 && a * 10 + b < MAX_SAVE_SLOT ? a * 10 + b : -1
}

@(private = "file")
last_save_note :: proc(slot: int, name: string) {
	if save_number(name) >= 0 {
		_ = os.write_entire_file(LAST_SAVE_FILE, fmt.tprintf("%d %s\r\n", slot + 1, name))
	}
}

// The save written last; not known, the one played longest.
@(private = "file")
last_save_find :: proc() -> (last: Last_Save) {
	noted: string
	noted_card := -1
	if text, err := os.read_entire_file(LAST_SAVE_FILE, context.temp_allocator); err == nil {
		s := strings.trim_space(string(text))
		if len(s) > 2 && (s[0] == '1' || s[0] == '2') {
			noted_card, noted = int(s[0]) - '1', s[2:]
		}
	}
	word :: proc(data: []u8, addr: u32) -> u32 {
		o := int(addr - SAVE_REGION) + SAVE_HEADER
		return u32(data[o]) | u32(data[o + 1]) << 8 | u32(data[o + 2]) << 16 | u32(data[o + 3]) << 24
	}
	for card in 0 ..< 2 {
		for block in 1 ..= 15 {
			name, data := bios.card_file_at(card, block)
			number := save_number(name)
			if number < 0 {
				continue
			}
			minutes := int(min(word(data, PLAY_HOURS), 999)) * 60 + int(word(data, PLAY_MINUTES) & 0xff)
			is_noted := card == noted_card && name == noted
			if last.ok && minutes < last.minutes && !is_noted {
				continue
			}
			last = {ok = true, card = card, number = number, name = name, level = int(word(data, SAVE_REGION + RECORD_LEVEL) & 0xff), minutes = minutes}
			if is_noted {
				return
			}
		}
	}
	return
}

// ------------------------------------------------------------------- pace

@(private = "file")
go :: proc(p: Phase) {
	title.phase, title.since = p, title.now
	host.osd_inset_covered = p != .Off
	if autoplay_on() {
		fmt.eprintfln("title: %v (step %d) at %d", p, title.step, cpu.vblanks())
	}
}

@(private = "file")
tap :: proc(button: u16) {
	title.press, title.press_for = button, 4
}

// Whether the disc is NHOJR's Portuguese one, whose credit is written on the
// title this one covers: the same words in the same place of its picture.
@(private = "file")
TRANSLATED :: 0xe13c60c0
@(private = "file")
translated :: proc() -> bool {
	h: u32 = 2166136261
	for y in i32(446) ..< 486 {
		for x in i32(896) ..< 1024 {
			h = (h ~ u32(render.vram_at(x, y)^)) * 16777619
		}
	}
	return h == TRANSLATED
}

// Whether the game's title screen is what runs, and its state.
@(private = "file")
title_state :: proc() -> u32 {
	return title_loaded() ? cpu.lhu(TITLE_STATE) : 0
}

@(private = "file")
title_loaded :: proc() -> bool {
	return cpu.lw(SLOT_MENU) == TITLE_ID && cpu.lhu(TITLE_KIND) == 1 && cpu.lhu(GAME_MODE) == 0
}

@(private)
title_vblank :: proc() {
	t := &title
	t.now = autoplay_on() ? f64(cpu.vblanks()) / 60 : time.duration_seconds(time.tick_since(t.begun))
	if t.press_for > 0 {
		t.press_for -= 1
	}
	if autoplay_on() {
		pace_step(1.0 / 60)
	}
	state := title_state()
	switch t.phase {
	case .Off, .Leaving:
		// From its first frame (state 0, its picture fading in): the game's own
		// would show for a moment.
		early := t.phase == .Off && state == 0 && title_loaded()
		if (early || state == 1 || state == 2) && config.window_hd_art && pictures_ready() {
			t.last = last_save_find()
			t.translated = translated()
			if state != 2 || t.entry == .Continue && !t.last.ok {
				t.entry = t.last.ok ? .Continue : .New
			}
			t.band = f32(t.entry)
			t.pose = pose_wanted()
			t.queue_n, t.shot = 0, int(STAND[t.pose][0].at)
			t.menu = state == 2 ? 1 : 0
			go(state != 2 ? .Start : .Menu)
		} else if t.phase == .Leaving && t.shown <= 0 {
			go(.Off)
		}
	case .Start:
		if state == 2 {
			sound_play(&pick)
			t.translated = translated()
			go(.Menu)
		} else if state != 1 && !(state == 0 && title_loaded()) {
			go(.Leaving)
		}
	case .Menu:
		if state == 1 {
			go(.Start)
		} else if state != 2 {
			go(.Leaving)
		}
	case .Loading:
		load_step(state)
	case .Cut:
		if t.now - t.since > CUT_ALL {
			t.shown = 0
			go(.Off)
		}
	}
}

// The presses of the game's load screen, made one after another.
@(private = "file")
load_step :: proc(state: u32) {
	t := &title
	t.waited += 1
	t.total += 1
	next :: proc() {
		title.step += 1
		title.waited = 0
	}
	switch t.step {
	case 0:
		// Let him gather his strength where it can be seen.
		if t.now - t.since > 0.35 {
			host.skipping = true
			cpu.sb(TITLE_CURSOR, 1)
			tap(confirm_button())
			next()
		}
	case 1:
		if state == 3 && t.waited > 50 {
			cpu.sb(LOAD_CARD, u32(t.last.card))
			tap(confirm_button())
			next()
		}
	case 2:
		if cpu.lbu(LOAD_READ) == 1 && t.waited > 60 {
			cpu.sb(LOAD_BLOCK, u32(t.last.number))
			next()
		} else if t.waited % 90 == 0 {
			tap(confirm_button())
		}
	case 3:
		if t.waited == 8 {
			tap(confirm_button())
		} else if t.waited > 60 {
			tap(confirm_button())
			next()
		}
	case 4:
		if cpu.lhu(GAME_MODE) != 0 {
			next()
		} else if t.waited % 90 == 0 {
			tap(confirm_button())
		}
	case 5:
		// The field shows once someone can walk in it, or a scene plays.
		if has_control() && t.waited > 20 || t.waited > 400 {
			host.skipping = false
			next()
		}
	case 6:
		if t.now - t.since > 1.0 {
			sound_play(&cut)
			go(.Cut)
		}
	}
	if t.total > 3600 {
		// It never came: the game's screen, wherever it is.
		host.skipping = false
		go(.Leaving)
	}
}

@(private = "file")
title_pad :: proc(held: u16) -> u16 {
	t := &title
	held := t.next_pad != nil ? t.next_pad(held) : held
	#partial switch t.phase {
	case .Menu:
		pressed := held & ~t.held
		t.held = held
		if t.press_for > 0 {
			return t.press
		}
		if hub_wanting_game() {
			hub_wants_game()
			cpu.sb(TITLE_CURSOR, 2)
			tap(confirm_button())
		} else if t.now - t.since > 0.25 && title_state() == 2 {
			menu_pressed(pressed)
		}
		return t.press_for > 0 ? t.press : 0
	case .Loading, .Cut:
		t.held = held
		return t.press_for > 0 && t.phase == .Loading ? t.press : 0
	}
	fresh := held & ~t.held
	t.held = held
	if cpu.lw(SLOT_MENU) == TITLE_ID && cpu.lhu(TITLE_KIND) == 2 && cpu.lhu(GAME_MODE) == 0 {
		// The opening movie plays: the press that opened the game, or one
		// meant for the logo before it, does not skip it.
		if t.movie == 0 {
			t.movie = t.now
		}
		if t.now - t.movie < MOVIE_SURE || fresh == 0 && !t.movie_let {
			return 0
		}
		t.movie_let = true
	} else {
		t.movie, t.movie_let = 0, false
	}
	return held
}

// Seconds of the opening movie that no press skips.
@(private = "file")
MOVIE_SURE :: 2.0

@(private = "file")
menu_pressed :: proc(pressed: u16) {
	t := &title
	step := 0
	if pressed & host.PAD_UP != 0 {
		step = -1
	} else if pressed & host.PAD_DOWN != 0 {
		step = 1
	}
	if step != 0 {
		n := len(Entry)
		at := (int(t.entry) + step + n) % n
		if Entry(at) == .Continue && !t.last.ok {
			at = (at + step + n) % n
		}
		t.entry = Entry(at)
		sound_play(&move)
		return
	}
	if pressed & (confirm_button() | host.PAD_START) == 0 {
		return
	}
	sound_play(&pick)
	switch t.entry {
	case .Continue:
		t.step, t.waited, t.total = 0, 0, 0
		go(.Loading)
	case .Load:
		cpu.sb(TITLE_CURSOR, 1)
		tap(confirm_button())
	case .New:
		cpu.sb(TITLE_CURSOR, 0)
		tap(confirm_button())
	case .Options:
		if ember_on() {
			hub_show()
			return
		}
		cpu.sb(TITLE_CURSOR, 2)
		tap(confirm_button())
	case .Quit:
		host.quit_ask()
	}
}

@(private)
title_shows :: proc() -> bool {
	return title.phase != .Off
}

// The title's menu is up: the options open over it.
@(private)
title_menu_up :: proc() -> bool {
	return title.phase == .Menu
}

// ------------------------------------------------------------------ sound

@(private)
Menu_Sound :: enum u8 {
	Move,
	Pick,
	// A blow struck, parried or blocked in time (impact.odin).
	Struck,
	Parried,
	Blocked,
}

@(private)
title_sound :: proc(s: Menu_Sound) {
	switch s {
	case .Move:
		sound_play(&move)
	case .Pick:
		sound_play(&pick)
	case .Struck:
		sound_play(&struck)
	case .Parried:
		sound_play(&parried)
	case .Blocked:
		sound_play(&blocked)
	}
}

@(private = "file")
SOUND_HZ :: 22050
@(private = "file", rodata)
move := #load("title_move.pcm")
@(private = "file", rodata)
pick := #load("title_pick.pcm")
@(private = "file", rodata)
cut := #load("title_cut.pcm")
@(private = "file", rodata)
struck := #load("blow_struck.pcm")
@(private = "file", rodata)
parried := #load("blow_parried.pcm")
@(private = "file", rodata)
blocked := #load("blow_blocked.pcm")

@(private = "file")
sound_play :: proc(s: ^[]u8) {
	if autoplay_on() {
		return
	}
	if title.sound == 0 {
		want := sdl.AudioSpec{freq = SOUND_HZ, format = sdl.AUDIO_S16LSB, channels = 1, samples = 512}
		title.sound = sdl.OpenAudioDevice(nil, false, &want, nil, {})
		if title.sound == 0 {
			return
		}
		sdl.PauseAudioDevice(title.sound, false)
	}
	sdl.ClearQueuedAudio(title.sound)
	sdl.QueueAudio(title.sound, raw_data(s^), u32(len(s)))
}

// --------------------------------------------------------------- pictures

// The files, read and unpacked beside the opening movie: a third of a second's
// work that would stop the picture where the title comes in.
@(private = "file")
PICTURES :: [4]string{"hd/titulo.capa.jpg", "hd/titulo.foulu.png", "hd/titulo.logo.png", "hd/titulo.letras.png"}

@(private = "file")
unpacked: struct {
	images: [4]^image.Image,
	worker: ^thread.Thread,
}

@(private = "file")
unpack :: proc() {
	for path, i in PICTURES {
		data, err := os.read_entire_file(path, context.allocator)
		if err != nil {
			continue
		}
		defer delete(data)
		im, ierr := image.load_from_bytes(data, {.alpha_add_if_missing})
		if ierr != nil {
			fmt.eprintln("title:", path, ierr)
			continue
		}
		unpacked.images[i] = im
	}
}

@(private = "file")
picture_from :: proc(r: ^sdl.Renderer, i: int, sharp := false) -> (p: Picture, ok: bool) {
	im := unpacked.images[i]
	if im == nil || im.channels != 4 || im.depth != 8 {
		return
	}
	px := bytes.buffer_to_bytes(&im.pixels)
	p, ok = texture_of(r, raw_data(px), i32(im.width), i32(im.height), sharp)
	image.destroy(im)
	unpacked.images[i] = nil
	return
}

@(private = "file")
texture_of :: proc(r: ^sdl.Renderer, px: rawptr, w, h: i32, sharp := false) -> (p: Picture, ok: bool) {
	p = {sdl.CreateTexture(r, .ABGR8888, .STATIC, w, h), w, h}
	if p.tex == nil {
		return
	}
	sdl.UpdateTexture(p.tex, nil, px, w * 4)
	sdl.SetTextureBlendMode(p.tex, .BLEND)
	sdl.SetTextureScaleMode(p.tex, sharp ? .Nearest : .Linear)
	return p, true
}

// Whether the pictures are there to be loaded; the drawing loads them.
@(private = "file")
pictures_ready :: proc() -> bool {
	if !title.tried {
		title.ready = host.draw_shape != nil
		for f in PICTURES {
			title.ready &&= os.exists(f)
		}
		title.tried = true
	}
	return title.ready
}

@(private = "file")
pictures_load :: proc(r: ^sdl.Renderer) -> bool {
	t := &title
	if unpacked.worker != nil {
		thread.destroy(unpacked.worker) // waits for it
		unpacked.worker = nil
	}
	t.cover = picture_from(r, 0) or_return
	t.hero = picture_from(r, 1, true) or_return
	t.logo = picture_from(r, 2) or_return
	t.letters = picture_from(r, 3) or_return
	N :: 128
	px := make([][4]u8, N * N, context.temp_allocator)
	for y in 0 ..< N {
		for x in 0 ..< N {
			d := math.hypot(f32(x) - N / 2 + 0.5, f32(y) - N / 2 + 0.5) / (N / 2)
			a := max(1 - d, 0)
			px[y * N + x] = {255, 255, 255, u8(255 * a * a * (3 - 2 * a))}
		}
	}
	t.glow = texture_of(r, raw_data(px), N, N) or_return
	sdl.SetTextureBlendMode(t.glow.tex, .ADD)
	return true
}

// ---------------------------------------------------------------- drawing

// The window's size, and 1/1440 of its height.
@(private = "file")
view: struct {
	r:       ^sdl.Renderer,
	w, h, u: f32,
}

@(private = "file")
ease :: proc(t: f32) -> f32 {
	t := clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
}

@(private = "file")
toward :: proc(v: ^f32, to, rate, dt: f32) {
	v^ += (to - v^) * (1 - math.exp(-rate * dt))
	if abs(to - v^) < 0.002 {
		v^ = to
	}
}

@(private = "file")
put :: proc(p: Picture, src: sdl.Rect, x, y, w, h: f32, tint := [4]f32{1, 1, 1, 1}, flip := false) {
	s, d := src, sdl.FRect{x, y, w, h}
	c := [4]u8{}
	for &v, i in c {
		v = u8(clamp(tint[i], 0, 1) * 255 + 0.5)
	}
	sdl.SetTextureColorMod(p.tex, c.r, c.g, c.b)
	sdl.SetTextureAlphaMod(p.tex, c.a)
	sdl.RenderCopyExF(view.r, p.tex, &s, &d, 0, nil, flip ? .HORIZONTAL : .NONE)
}

@(private = "file")
glow_at :: proc(x, y, radius: f32, col: [3]f32, a: f32) {
	put(title.glow, {0, 0, title.glow.w, title.glow.h}, x - radius, y - radius, radius * 2, radius * 2, {col.r, col.g, col.b, a})
}

@(private = "file")
shape :: proc(tex: ^sdl.Texture, v: []host.Shape_Vertex, index: []i32) {
	host.draw_shape(view.r, tex, raw_data(v), i32(len(v)), raw_data(index), i32(len(index)))
}

@(private = "file")
colour :: proc(c: [3]f32, a: f32) -> sdl.Color {
	return {u8(clamp(c.r, 0, 1) * 255), u8(clamp(c.g, 0, 1) * 255), u8(clamp(c.b, 0, 1) * 255), u8(clamp(a, 0, 1) * 255)}
}

// A shade over the box x0 .. x1, y0 .. y1, `a` strong at its start and gone
// at its end, eased, along x or y.
@(private = "file")
shade :: proc(x0, y0, x1, y1: f32, c: [3]f32, a: f32, down: bool) {
	N :: 14
	v: [(N + 1) * 2]host.Shape_Vertex
	idx: [N * 6]i32
	for i in 0 ..= N {
		k := f32(i) / N
		col := colour(c, a * (1 - ease(k)))
		if down {
			y := y0 + (y1 - y0) * k
			v[i * 2] = {at = {x0, y}, color = col}
			v[i * 2 + 1] = {at = {x1, y}, color = col}
		} else {
			x := x0 + (x1 - x0) * k
			v[i * 2] = {at = {x, y0}, color = col}
			v[i * 2 + 1] = {at = {x, y1}, color = col}
		}
		if i < N {
			b := i32(i * 2)
			copy(idx[i * 6:], []i32{b, b + 1, b + 2, b + 2, b + 1, b + 3})
		}
	}
	sdl.SetRenderDrawBlendMode(view.r, .BLEND)
	shape(nil, v[:], idx[:])
}

@(private = "file")
glyph_of :: proc(c: rune, small: bool) -> Title_Glyph {
	i := 0
	for k in TITLE_CHARS {
		if k == c {
			return small ? title_small[i] : title_large[i]
		}
		i += 1
	}
	return small ? title_small[0] : title_large[0]
}

@(private = "file")
text_width :: proc(s: string, size: f32, small := false) -> (w: f32) {
	for c in s {
		w += glyph_of(c, small).advance
	}
	return w * size / (small ? TITLE_SMALL_SIZE : TITLE_LARGE_SIZE)
}

// Text from x with its base line at y, `size` pixels high.
@(private = "file")
text :: proc(s: string, x, y, size: f32, col: [3]f32, a: f32, small := false) {
	k := size / (small ? TITLE_SMALL_SIZE : TITLE_LARGE_SIZE)
	pen := x
	for c in s {
		g := glyph_of(c, small)
		put(title.letters, {g.x, g.y, g.w, g.h}, pen - 4 * k, y - (small ? TITLE_SMALL_BASE : TITLE_LARGE_BASE) * k, f32(g.w) * k, f32(g.h) * k, {col.r, col.g, col.b, a})
		pen += g.advance * k
	}
}

@(private = "file")
text_shaded :: proc(s: string, x, y, size: f32, col: [3]f32, a: f32, small := false) {
	d := max(size / 26, 1)
	text(s, x + d, y + d, size, {0.05, 0.02, 0.03}, a * 0.75, small)
	text(s, x, y, size, col, a, small)
}

// A number 0 .. 1 that is always the same for n.
@(private = "file")
chance :: proc(n: int) -> f32 {
	h := u32(n) * 374761393 + 668265263
	h = (h ~ (h >> 13)) * 1274126177
	return f32((h ~ (h >> 16)) & 0xffffff) / 16777216
}

@(private = "file")
embers :: proc(now: f64, a: f32) {
	for i in 0 ..< 46 {
		life := 6 + 7 * f64(chance(i * 7))
		at := now / life + f64(chance(i * 7 + 1))
		turn := int(math.floor(at))
		k := f32(at - math.floor(at))
		s := i * 131 + turn * 977
		x := chance(s) * view.w + math.sin(k * 5 + chance(s + 1) * 9) * 60 * view.u + k * 160 * view.u
		y := view.h * (1.04 - k * (0.5 + 0.5 * chance(s + 2)))
		size := (2.4 + 5 * chance(s + 3)) * view.u * 2.2
		bright := math.sin(k * math.PI) * (0.45 + 0.55 * math.sin(f32(now) * (3 + 4 * chance(s + 4)) + f32(i)))
		if bright <= 0 {
			continue
		}
		glow_at(x, y, size * 2.2, {1, 0.42, 0.10}, bright * 0.5 * a)
		glow_at(x, y, size * 0.8, {1, 0.85, 0.55}, bright * a)
	}
}

// ---------------------------------------------------------------- Fou-Lu

@(private = "file")
pose_wanted :: proc() -> int {
	if title.phase == .Loading {
		return 3
	}
	switch title.entry {
	case .Continue:
		return 3
	case .Load:
		return 2
	case .New:
		return 1
	case .Options, .Quit:
	}
	return 0
}

// Take him to the strength wanted, a step at a time, and find the picture for
// now.
@(private = "file")
hero_step :: proc() {
	t := &title
	q := t.queue[:t.queue_n]
	for t.queue_at < len(q) && t.now - t.shot_at >= f64(q[t.queue_at].ms) / 1000 {
		t.shot_at += f64(q[t.queue_at].ms) / 1000
		t.queue_at += 1
		if t.now - t.shot_at > 0.5 {
			t.shot_at = t.now
		}
	}
	if t.queue_at < len(q) {
		t.shot = int(q[t.queue_at].at)
		return
	}
	t.queue_n, t.queue_at = 0, 0
	if want := pose_wanted(); want != t.pose {
		from := want > t.pose ? RISE[t.pose] : FALL[t.pose - 1]
		t.pose += want > t.pose ? 1 : -1
		t.queue_n = copy(t.queue[:], from)
		t.shot_at = t.now
		t.shot = int(from[0].at)
		return
	}
	loop := STAND[t.pose]
	all := 0
	for s in loop {
		all += int(s.ms)
	}
	at := int((t.now - t.shot_at) * 1000) % all
	for s in loop {
		if at < int(s.ms) {
			t.shot = int(s.at)
			break
		}
		at -= int(s.ms)
	}
}

// Picture `shot` of him with his feet at x, y.
@(private = "file")
hero_put :: proc(shot: int, x, y: f32, tint := [4]f32{1, 1, 1, 1}) {
	k := math.round(6.6 * view.u * 2) / 2
	cell, foot := HERO_CELL, HERO_FOOT
	src := sdl.Rect{i32(shot % HERO_COLUMNS) * cell.x, i32(shot / HERO_COLUMNS) * cell.y, cell.x, cell.y}
	put(title.hero, src, x - f32(cell.x - foot.x) * k, y - f32(foot.y) * k, f32(cell.x) * k, f32(cell.y) * k, tint, true)
}

@(private = "file")
hero_draw :: proc(x, y, a: f32) {
	t := &title
	now := f32(t.now)
	u := view.u
	c := t.charge
	mid := y - 190 * u
	if c > 0.01 {
		beat := 0.85 + 0.15 * math.sin(now * 9)
		glow_at(x, mid, (300 + 90 * c) * u, {0.42, 0.30, 0.95}, 0.55 * c * beat * a)
		glow_at(x, y - 10 * u, 230 * u, {0.55, 0.45, 1}, 0.45 * c * beat * a)
		// What he draws in.
		for i in 0 ..< 26 {
			at := now * (0.7 + 0.6 * chance(i * 5)) + chance(i * 5 + 1)
			turn := math.floor(at)
			k := at - turn
			s := i * 71 + int(turn) * 353
			turn_ := chance(s) * math.TAU
			far := (1 - k) * (1 - k) * (260 + 260 * chance(s + 1)) * u
			px, py := x + math.cos(turn_) * far, mid + math.sin(turn_) * far * 0.8
			glow_at(px, py, (5 + 8 * k) * u * 1.6, {0.75, 0.65, 1}, math.sin(k * math.PI) * c * a)
		}
	}
	// A knee's breath.
	sink := t.pose == 0 && t.queue_n == 0 ? math.sin(now * 2.2) * 2 * u : 0
	dim := t.pose == 0 ? f32(0.80) : t.pose == 1 ? 0.9 : 1
	hero_put(t.shot, x, y + sink, {dim, dim, dim, a})
}

// ------------------------------------------------------------- the scene

@(private = "file")
INK :: [3]f32{0.075, 0.035, 0.055}

// The entries' words and where they stand.
@(private = "file")
entry_text :: proc(e: Entry) -> string {
	switch e {
	case .Continue:
		return say("Continuar", "Continue")
	case .Load:
		return say("Carregar", "Load game")
	case .New:
		return say("Novo jogo", "New game")
	case .Options:
		return say("Opções", "Options")
	case .Quit:
		return say("Sair", "Quit")
	}
	return ""
}

// Where Fou-Lu stands.
@(private = "file")
hero_place :: proc() -> [2]f32 {
	return {max(view.w * 0.335, 700 * view.u), view.h - 74 * view.u}
}

// What moves from one picture to the next.
@(private = "file")
pace_step :: proc(dt: f32) {
	t := &title
	in_menu := t.phase == .Menu || t.phase == .Loading || t.phase == .Cut || t.phase == .Leaving && t.menu > 0.5
	toward(&t.menu, in_menu ? 1 : 0, 7, dt)
	toward(&t.band, f32(t.entry), 18, dt)
	toward(&t.charge, t.phase == .Loading ? 1.35 : t.pose == 3 ? 1 : t.pose == 2 ? 0.35 : 0, 4, dt)
	if t.phase == .Leaving {
		t.shown = max(t.shown - dt / 0.22, 0)
	} else {
		t.shown = min(t.shown + dt / 0.6, 1)
	}
	if t.phase == .Menu || t.phase == .Loading {
		hero_step()
	}
}

@(private = "file")
scene_draw :: proc() {
	t := &title
	u, w, h := view.u, view.w, view.h
	now := f32(t.now)
	m := ease(t.menu)

	// The painting, breathing slowly; wider windows see more of its middle.
	sdl.SetRenderDrawColor(view.r, 10, 5, 8, 255)
	sdl.RenderClear(view.r)
	k := max(w / f32(t.cover.w), h / f32(t.cover.h)) * (1.025 + 0.02 * math.sin(now * 0.11))
	pw, ph := f32(t.cover.w) * k, f32(t.cover.h) * k
	px := (w - pw) / 2 + math.sin(now * 0.073) * 10 * u
	if pw > w * 1.1 {
		px = -(pw - w) * 0.42 // a narrow window keeps both faces
	}
	py := (h - ph) * (0.35 + 0.1 * math.sin(now * 0.09))
	put(t.cover, {0, 0, t.cover.w, t.cover.h}, px, py, pw, ph)
	// The dragon's eye wakes and sleeps, and light runs along the blade.
	wake := 0.5 + 0.5 * math.sin(now * 0.9)
	ex, ey := px + pw * 0.5463, py + ph * 0.342
	glow_at(ex, ey, 150 * u, {0.25, 0.95, 0.85}, (0.16 + 0.30 * wake * wake))
	run := math.mod(now * 0.23, 1.9)
	if run < 1 {
		glow_at(px + pw * 0.4995, py + ph * 0.50 * run, 70 * u, {0.85, 1, 1}, 0.75 * math.sin(run * math.PI))
	}

	// Dark where words stand.
	shade(0, 0, w * 0.47, h, INK, 0.96 * m, false)
	shade(0, h, w, h * 0.70, INK, 0.45 + 0.35 * m, true)
	embers(t.now, 0.9)

	lw := (760 - 60 * m) * u
	lh := lw * f32(t.logo.h) / f32(t.logo.w)
	lx := math.lerp(f32(70 * u), f32(84 * u), m)
	put(t.logo, {0, 0, t.logo.w, t.logo.h}, lx, 70 * u, lw, lh)

	if m < 1 && !hidden {
		// Press Start.
		s := say("Pressione Start", "Press Start")
		size := 74 * u
		tw := text_width(s, size)
		a := (1 - m) * (0.76 + 0.24 * math.sin(now * 2.6))
		text_shaded(s, (w - tw) / 2, h - 120 * u, size, {0.97, 0.91, 0.78}, a)
	}
	if m > 0 {
		x0 := (150 - 90 * (1 - m)) * u
		LINE :: 112
		y0 := 560 * u
		band := TITLE_BAND
		put(t.letters, {band.x, band.y, band.z, band.w}, x0 - 56 * u, y0 + t.band * LINE * u - 70 * u, f32(band.z) * u, f32(band.w) * u, {0.93, 0.63, 0.24, m * 0.95})
		y := y0
		for e in Entry {
			// What the band covers is written dark.
			on := ease(1 - abs(t.band - f32(e)) * 1.4)
			col := [3]f32{0.95, 0.89, 0.78} * (1 - on) + [3]f32{0.17, 0.07, 0.05} * on
			a := m * (e == .Continue && !t.last.ok ? 0.32 : 1)
			if on < 0.5 {
				text_shaded(entry_text(e), x0, y, 78 * u, col, a)
			} else {
				text(entry_text(e), x0, y, 78 * u, col, a)
			}
			y += LINE * u
		}
		if t.last.ok {
			// What Continue goes back to.
			s := fmt.tprintf("Ryu  %s %d   %d:%02d", say("Nv.", "Lv."), t.last.level, t.last.minutes / 60, t.last.minutes % 60)
			text_shaded(s, x0 + text_width(entry_text(.Continue), 78 * u) + 46 * u, y0 - 6 * u, 38 * u, {0.95, 0.89, 0.78}, m * 0.9 * ease(1 - abs(t.band) * 1.2), true)
		}
		if !hidden {
			at := hero_place()
			hero_draw(at.x + 120 * (1 - m) * u, at.y, m)
		}
	}
	mark := t.translated ? "Tradução do jogo: Nhojr, 2012  ·  Breath of Embers" : "Breath of Embers"
	text_shaded(mark, w - text_width(mark, 32 * u, true) - 44 * u, h - 40 * u, 32 * u, {0.95, 0.86, 0.72}, 0.65, true)
}

// ----------------------------------------------------------------- the cut

// Seconds into the cut: he is gone, the line crosses, the halves part.
@(private = "file")
CUT_DASH :: 0.16
@(private = "file")
CUT_LINE :: 0.30
@(private = "file")
CUT_PART :: 0.62
@(private = "file")
CUT_ALL :: 1.55

// The cut's ends, on the window's left and right sides.
@(private = "file")
cut_line :: proc() -> (a, b: [2]f32) {
	return {0, view.h * 0.83}, {view.w, view.h * 0.20}
}

// A blade of light along a .. b between s0 and s1 of it, `wide` at its middle.
@(private = "file")
blade :: proc(a, b: [2]f32, s0, s1, wide: f32, col: [3]f32, alpha: f32) {
	N :: 20
	d := b - a
	n := [2]f32{-d.y, d.x} / max(math.hypot(d.x, d.y), 1)
	v: [(N + 1) * 3]host.Shape_Vertex
	idx: [N * 12]i32
	for i in 0 ..= N {
		k := f32(i) / N
		p := a + d * (s0 + (s1 - s0) * k)
		half := wide * math.sin(k * math.PI)
		v[i * 3] = {at = {p.x + n.x * half, p.y + n.y * half}, color = colour(col, 0)}
		v[i * 3 + 1] = {at = {p.x, p.y}, color = colour(col, alpha)}
		v[i * 3 + 2] = {at = {p.x - n.x * half, p.y - n.y * half}, color = colour(col, 0)}
		if i < N {
			c := i32(i * 3)
			copy(idx[i * 12:], []i32{c, c + 1, c + 3, c + 3, c + 1, c + 4, c + 1, c + 2, c + 4, c + 4, c + 2, c + 5})
		}
	}
	sdl.SetRenderDrawBlendMode(view.r, .ADD)
	shape(nil, v[:], idx[:])
	sdl.SetRenderDrawBlendMode(view.r, .BLEND)
}

// Him in the picture that is cut: gone from his place, then at rest beyond
// the cut.
@(private = "file")
cut_hero :: proc(s: f32) {
	from := hero_place()
	to := [2]f32{view.w * 0.80, from.y}
	switch {
	case s < CUT_DASH:
		SHOTS := [4]int{35, 36, 37, 38}
		i := min(int(s / CUT_DASH * 4), 3)
		hero_put(SHOTS[i], from.x + f32(i) * 26 * view.u, from.y)
	case s < CUT_LINE:
		k := (s - CUT_DASH) / (CUT_LINE - CUT_DASH)
		for i in 0 ..< 4 {
			// What the eye keeps of him on the way.
			q := clamp(k - f32(i) * 0.09, 0, 1)
			hero_put(40, from.x + (to.x - from.x) * q, from.y, {0.75, 0.65, 1, 0.55 - 0.13 * f32(i)})
		}
	case:
		hero_put(s < CUT_LINE + 0.05 ? 43 : s < CUT_LINE + 0.11 ? 44 : 45, to.x, to.y)
	}
}

@(private = "file")
cut_draw :: proc() {
	t := &title
	s := f32(t.now - t.since)
	u := view.u
	a, b := cut_line()
	n := [2]f32{b.y - a.y, -(b.x - a.x)}
	n /= math.hypot(n.x, n.y) // up from the line
	along := [2]f32{-n.y, n.x}
	open := clamp((s - CUT_PART) / (CUT_ALL - CUT_PART), 0, 1)
	k := open * open
	// The upper half goes up and right, the lower one down and left.
	lift := n * (view.h * 0.95 * k + 5 * u * ease((s - CUT_LINE) / 0.2)) + along * (view.w * 0.22 * k)
	fade := 1 - ease((open - 0.55) / 0.45)
	c := colour({1, 1, 1}, fade)
	tex :: proc(p: [2]f32) -> sdl.FPoint {return {p.x / view.w, p.y / view.h}}
	corner :: proc(p, d: [2]f32, c: sdl.Color) -> host.Shape_Vertex {return {at = {p.x + d.x, p.y + d.y}, color = c, tex = tex(p)}}
	quad := [6]i32{0, 1, 2, 0, 2, 3}
	upper := [4]host.Shape_Vertex{corner({0, 0}, lift, c), corner({view.w, 0}, lift, c), corner(b, lift, c), corner(a, lift, c)}
	lower := [4]host.Shape_Vertex{corner(a, -lift, c), corner(b, -lift, c), corner({view.w, view.h}, -lift, c), corner({0, view.h}, -lift, c)}
	sdl.SetTextureBlendMode(t.scene.tex, .BLEND)
	shape(t.scene.tex, upper[:], quad[:])
	shape(t.scene.tex, lower[:], quad[:])
	if s > CUT_LINE {
		// The edges glow while they part.
		e := fade * (0.55 + 0.45 * (1 - open))
		blade(a + lift, b + lift, -0.05, 1.05, 16 * u, {0.80, 0.72, 1}, e)
		blade(a - lift, b - lift, -0.05, 1.05, 16 * u, {0.80, 0.72, 1}, e)
	}
	// The strike itself.
	if s > CUT_DASH && s < CUT_PART + 0.25 {
		tip := clamp((s - CUT_DASH) / (CUT_LINE - CUT_DASH), 0, 1)
		tail := ease((s - CUT_LINE) / 0.38)
		gone := 1 - ease((s - CUT_LINE) / (CUT_PART + 0.25 - CUT_LINE))
		blade(a, b, tail * 0.9 - 0.04, tip * 1.08 - 0.04, 74 * u * gone, {0.50, 0.36, 1}, 0.9 * gone)
		blade(a, b, tail * 0.9 - 0.04, tip * 1.08 - 0.04, 20 * u * gone, {1, 1, 1}, gone)
	}
	if flash := 1 - abs(s - CUT_LINE - 0.02) / 0.09; flash > 0 {
		sdl.SetRenderDrawBlendMode(view.r, .BLEND)
		sdl.SetRenderDrawColor(view.r, 235, 228, 255, u8(flash * 150))
		sdl.RenderFillRect(view.r, nil)
	}
}

@(private = "file")
drawn_at: f64

@(private = "file")
title_draw :: proc(r: ^sdl.Renderer, w, h: i32) {
	t := &title
	if t.phase == .Off || w < 64 || h < 64 || autoplay_on() && !host.window_read_due() {
		return
	}
	if !autoplay_on() {
		t.now = time.duration_seconds(time.tick_since(t.begun))
	}
	view = {r, f32(w), f32(h), f32(h) / 1440}
	if t.cover.tex == nil {
		if !pictures_load(r) {
			t.ready = false
			go(.Off)
			return
		}
		drawn_at = t.now
	}
	if t.scene.tex == nil || t.scene.w != w || t.scene.h != h {
		if t.scene.tex != nil {
			sdl.DestroyTexture(t.scene.tex)
		}
		t.scene = {sdl.CreateTexture(r, .ABGR8888, .TARGET, w, h), w, h}
		if t.scene.tex == nil {
			t.ready = false
			go(.Off)
			return
		}
		sdl.SetTextureScaleMode(t.scene.tex, .Linear)
	}
	dt := f32(clamp(t.now - drawn_at, 0, 0.1))
	drawn_at = t.now
	if !autoplay_on() {
		pace_step(dt)
	}
	s := f32(t.now - t.since)
	if t.phase != .Cut || s < CUT_PART {
		sdl.SetRenderTarget(r, t.scene.tex)
		if t.phase == .Cut {
			cut_scene(s)
		} else {
			scene_draw()
		}
		sdl.SetRenderTarget(r, nil)
	}
	if t.phase == .Cut {
		cut_draw()
		return
	}
	if t.phase != .Leaving {
		// It comes out of the dark, not out of the game's own.
		sdl.SetRenderDrawBlendMode(r, .NONE)
		sdl.SetRenderDrawColor(r, 0, 0, 0, 255)
		sdl.RenderFillRect(r, nil)
	}
	sdl.SetTextureBlendMode(t.scene.tex, .BLEND)
	put(t.scene, {0, 0, w, h}, 0, 0, view.w, view.h, {1, 1, 1, ease(t.shown)})
}

// The picture to be cut, with him on his way through it.
@(private = "file")
cut_scene :: proc(s: f32) {
	hidden = true
	scene_draw()
	hidden = false
	cut_hero(s)
}

// Fou-Lu is drawn by the cut, not the menu.
@(private = "file")
hidden: bool
