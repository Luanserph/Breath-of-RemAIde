// The camp menu's front page, redrawn over the game's (ember.odin): what to
// do at the left, who is in the party with the game's own portraits, pixel by
// pixel, and the leader's picture (the player's, `personagens`) behind them.
// The game's menu runs under it and answers the pad as always; the pages it
// opens (items, equipment ...) are its own.
package qol

import "core:bytes"
import "core:fmt"
import "core:image"
import _ "core:image/png"
import "core:math"
import "core:os"
import "core:strings"
import "core:thread"
import sdl "vendor:sdl2"

import cpu "ps:psx/cpu"
import host "ps:psx/host"

@(private = "file")
MODE_CAMP :: 3
@(private = "file")
WIN_CURSOR :: 0xc

@(private)
Camp_Words :: struct {
	mark:               Ember_Mark,
	pt, en:             string,
	about_pt, about_en: string,
}
@(private, rodata)
CAMP_WORDS := [Camp_Command]Camp_Words {
	.Item    = {.Item, "Itens", "Items", "Usar e organizar o que o grupo carrega.", "Use and sort what the party carries."},
	.Special = {.Magic, "Magias", "Special", "Usar magias e escolher os golpes de cada um.", "Use spells and choose each one's skills."},
	.Equip   = {.Equip, "Equipar", "Equip", "Trocar armas, armaduras e acessórios.", "Change weapons, armor and accessories."},
	.Status  = {.Status, "Status", "Status", "Ver força, defesa, resistências e experiência.", "See strength, defense, resistances and experience."},
	.Change  = {.Change, "Alterar", "Change", "Mudar a ordem e quem fica na frente.", "Change the order and who stands in front."},
	.Setting = {.Options, "Opções", "Options", "Imagem, som, controles, batalha e dificuldade.", "Picture, sound, controls, battle and difficulty."},
	.Save    = {.Save, "Salvar", "Save", "Gravar a sua jornada.", "Record your journey."},
	.Masters = {.Masters, "Mestres", "Masters", "Os mestres que você encontrou e o que falta aprender.", "The masters you have met and what is left to learn."},
	.Journal = {.Journal, "Diário", "Journal", "Para onde ir e o que já aconteceu.", "Where to go and what has happened."},
}

@(private = "file")
NAMES := [CHAR_COUNT]string{"ryu", "nina", "cray", "scias", "ursula", "ershin", "foulu"}

@(private = "file")
camp: struct {
	ticked:  u64, // the vblank the front page last ran
	shown:   f32,
	cover:   f32, // the kept field over the menu's coming and going
	dim:     f32,
	band:    f32,
	cards:   f32,
	leader:  int,
	art:     [CHAR_COUNT]struct {
		image: ^image.Image,
		tex:   ^sdl.Texture,
		w, h:  i32,
		asked: bool,
		ready: bool, // the image is there, or never will be
	},
	art_a:   f32,
	art_of:  int,
	press:   u16,
	press_n: int,
	page:    Camp_Command, // last chosen
	paged:   f32,
}

// The front page runs this vblank (camp_menu.odin).
@(private)
camp_seen :: proc() {
	camp.ticked = cpu.vblanks()
}

@(private = "file")
camp_mode :: proc() -> bool {
	return cpu.lhu(GAME_MODE) == MODE_CAMP && cpu.lw(SLOT_MENU) == CAMP_ID
}

@(private = "file")
front :: proc() -> bool {
	return camp_mode() && cpu.vblanks() - camp.ticked < 6 && cpu.lbu(COMMAND_SCREEN) == 0
}

@(private)
camp_shows :: proc() -> bool {
	return camp_mode() || camp.shown > 0 || camp.cover > 0 || pages_shows() || book_shows()
}

// The pad on its way to the game: the menu's button pressed for the player,
// when the options lead on to the game's own.
@(private)
camp_pad :: proc(held: u16) -> u16 {
	if hub_wanting_game() && has_control() && camp.press_n == 0 {
		camp.press_n = 8
	}
	if camp.press_n > 0 {
		camp.press_n -= 1
		return camp.press_n > 3 ? action_mask(.Menu) : 0
	}
	// Backing out with the button that runs, where no one runs.
	switch cpu.lhu(GAME_MODE) {
	case MODE_CAMP, 5, 7:
		if run := action_mask(.Dash); held & run != 0 && run & (action_mask(.Confirm) | action_mask(.Cancel)) == 0 {
			return held &~ run | action_mask(.Cancel)
		}
	}
	return held
}

// The button that goes back.
@(private)
back_button :: proc() -> u16 {
	circle := u16(host.PAD_CIRCLE)
	return action_mask(.Dash) == circle && confirm_button() != circle ? circle : action_mask(.Cancel)
}

@(private)
camp_draw :: proc() {
	on := front() && !hub_open() && !book_on()
	was := camp.shown
	em_toward(&camp.shown, on ? 1 : 0, on ? 10 : 18)
	// The game draws nothing of these (pages_on): the field lies under them from
	// the first picture to the last, and gives way to the field itself.
	ours := camp_mode() && pages_on()
	if ours {
		camp.cover = 1
	} else {
		em_toward(&camp.cover, 0, camp_mode() ? 30 : 9)
	}
	em_toward(&camp.dim, ours ? 1 : 0, ours ? 9 : 14)
	if camp.cover > 0 {
		k := em_ease(camp.dim)
		em_back(1 - 0.45 * k, em_ease(camp.cover))
		side := em_ease(camp.shown)
		em_shade(0, 0, em.w * 0.80, em.h, EM_INK, 0.92 * side, 0)
		em_shade(0, em.h * 0.72, em.w, em.h, EM_INK, 0, 0.72 * side, true)
	}
	pages_draw()
	book_draw(ours)
	page_draw(!on && !hub_open() && camp_mode() && !ours && !book_on() && cpu.lbu(COMMAND_SCREEN) != 0)
	if camp.shown <= 0 {
		return
	}
	if was == 0 {
		em_wall()
		camp.cards = 0
	}
	em_toward(&camp.cards, 1, 7)
	em_faces_read()
	u, w, h := em.u, em.w, em.h
	a := em_ease(camp.shown)

	slots: [PARTY_SLOT_COUNT]int
	n := 0
	for &s, i in slots {
		v := int(cpu.lbu(PARTY_SLOTS + u32(i)))
		s = v < CHAR_COUNT ? v : -1
		n += s >= 0 ? 1 : 0
	}
	leader_draw(max(slots[0], 0), a)
	em_embers(26, 0.8 * a)

	// What to do.
	rows, count := camp_rows()
	cursor := clamp(int(i8(cpu.lbu(COMMAND_WIN + WIN_CURSOR))), 0, count - 1)
	em_toward(&camp.band, f32(cursor), 22)
	x := (96 - 70 * (1 - a)) * u
	STEP :: 100
	top := (f32(1440) - f32(count) * STEP) / 2 - 60
	em_band(x - 70 * u, (top + camp.band * STEP - 10) * u, 640 * u, (STEP + 12) * u, EM_EMBER, 0.96 * a)
	for c, i in rows[:count] {
		late := em_ease(camp.shown * 1.6 - f32(i) * 0.06)
		lit := em_ease(1 - abs(camp.band - f32(i)) * 1.5)
		col := EM_CREAM + (EM_DARK - EM_CREAM) * lit
		y := (top + f32(i) * STEP) * u
		px := x - 40 * (1 - late) * u
		em_mark(CAMP_WORDS[c].mark, px + 30 * u, y + 46 * u, 58, col, late * a)
		em_text(say(CAMP_WORDS[c].pt, CAMP_WORDS[c].en), .Black, px + 90 * u, y + 68 * u, 62, col, late * a, lit < 0.5)
	}
	about := CAMP_WORDS[rows[cursor]]
	camp.page = rows[cursor]
	em_text(say(about.about_pt, about.about_en), .Plain, x, (top + f32(count) * STEP + 66) * u, 38, EM_CREAM, 0.92 * a)

	// Time and money.
	by := h - 74 * u
	em_mark(.Clock, x + 22 * u, by - 13 * u, 46, EM_EMBER, a)
	pen := x + 62 * u
	pen += em_text(fmt.tprintf("%d:%02d", cpu.lw(PLAY_HOURS), cpu.lbu(PLAY_MINUTES)), .Bold, pen, by, 44, EM_CREAM, a) + 64 * u
	em_mark(.Coin, pen + 22 * u, by - 13 * u, 46, EM_EMBER, a)
	em_text(thousands(cpu.lw(ZENNY)), .Bold, pen + 62 * u, by, 44, EM_CREAM, a)

	// Who is there.
	cx := max(w * 0.40, 800 * u)
	front_n := 0
	for s in slots[:3] {
		front_n += s >= 0 ? 1 : 0
	}
	back_n := n - front_n
	step := back_n > 0 ? f32(280) : 312
	tall := f32(max(front_n, 1)) * step + (back_n > 0 ? 210 : 0)
	cy := (1440 - tall) / 2 * u - 10 * u
	k := 0
	for s in slots[:3] {
		if s < 0 {
			continue
		}
		late := em_ease(camp.cards * 1.5 - f32(k) * 0.16)
		card_draw(s, k == 0, cx + 90 * (1 - late) * u, cy + f32(k) * step * u, a * late)
		k += 1
	}
	if back_n > 0 {
		// Those who wait, in a row under them.
		y := cy + (f32(front_n) * step + 34) * u
		j := 0
		for s in slots[3:] {
			if s < 0 {
				continue
			}
			late := em_ease(camp.cards * 1.5 - 0.4 - f32(j) * 0.14)
			small_draw(s, cx + (f32(j) * 300 + 60 * (1 - late)) * u, y, a * late)
			j += 1
		}
	}
}

// Over one of the game's own pages: which it is, and the buttons.
@(private = "file")
page_draw :: proc(on: bool) {
	em_toward(&camp.paged, on ? 1 : 0, on ? 12 : 24)
	if camp.paged <= 0 {
		return
	}
	a, u := em_ease(camp.paged), em.u
	x := (em.w - em.h * 4 / 3) / 2 + 60 * u
	w := CAMP_WORDS[camp.page]
	em_mark(w.mark, x + 28 * u, 46 * u, 52, EM_EMBER, a)
	em_text(say(w.pt, w.en), .Black, x + 74 * u, 64 * u, 54, EM_CREAM, a)
	y := 1396 * u
	x = em_hint(confirm_button(), say("Escolher", "Choose"), x, y, a)
	em_hint(back_button(), say("Voltar", "Back"), x, y, a)
}

@(private = "file")
thousands :: proc(v: u32) -> string {
	s := fmt.tprintf("%d", v)
	b := strings.builder_make(context.temp_allocator)
	for c, i in s {
		if i > 0 && (len(s) - i) % 3 == 0 {
			strings.write_string(&b, say(".", ","))
		}
		strings.write_rune(&b, c)
	}
	return strings.to_string(b)
}

@(private = "file")
Person :: struct {
	name:                    string,
	level:                   int,
	hp, hp_most, ap, ap_most: int,
	exp:                     int,
}

@(private = "file")
person :: proc(i: int) -> (p: Person) {
	r := CHAR_RECORDS + u32(i) * CHAR_RECORD_SIZE
	b := strings.builder_make(context.temp_allocator)
	for k in u32(0) ..< 9 {
		c := cpu.lbu(r + k)
		if c == 0 {
			break
		}
		strings.write_byte(&b, u8(c))
	}
	p.name = strings.to_string(b)
	p.level = int(cpu.lhu(r + 0xa))
	p.exp = int(cpu.lw(r + 0xc))
	p.hp, p.ap = int(cpu.lw(r + 0x14)), int(cpu.lw(r + 0x18))
	p.hp_most, p.ap_most = int(cpu.lw(r + 0x38)), int(cpu.lw(r + 0x3c))
	return
}

@(private = "file")
GREEN :: [3]f32{0.50, 0.78, 0.34}
@(private = "file")
VIOLET :: [3]f32{0.70, 0.52, 0.94}
@(private = "file")
RED :: [3]f32{0.92, 0.36, 0.24}

// The portrait on a thin edge; its side in window pixels.
@(private = "file")
portrait :: proc(who: int, x, y: f32, size: f32, light, a: f32, edge: [3]f32) -> (w, h: f32) {
	k := max(math.round(size * em.u), 1)
	w, h = 40 * k, 48 * k
	line := max(math.round(4 * em.u), 1)
	x, y := math.round(x), math.round(y)
	em_fill(x - line, y - line, x + w + line, y + h + line, edge, a)
	em_fill(x, y, x + w, y + h, EM_INK, a)
	em_face(who, x, y, k, light, a)
	return
}

@(private = "file")
gauge :: proc(x, y, w: f32, have, most: int, col: [3]f32, a: f32) {
	h := max(math.round(8 * em.u), 2)
	k := most > 0 ? clamp(f32(have) / f32(most), 0, 1) : 0
	em_fill(x, y, x + w, y + h, {0.02, 0.01, 0.02}, 0.75 * a)
	em_fill(x, y, x + math.round(w * k), y + h, col, a)
	em_fill(x, y, x + math.round(w * k), y + max(h * 0.35, 1), {1, 1, 1}, 0.28 * a)
}

@(private = "file")
card_draw :: proc(who: int, first: bool, x, y, a: f32) {
	u := em.u
	p := person(who)
	down := p.hp == 0
	em_shade(x, y, x + 860 * u, y + 240 * u, EM_INK, 0.55 * a, 0)
	w, _ := portrait(who, x, y, 5, down ? 0.45 : 1, a, first ? EM_EMBER : EM_CREAM * 0.72)
	tx := x + w + 40 * u
	end := tx + 560 * u
	em_text(p.name, .Black, tx, y + 54 * u, 66, EM_CREAM, a)
	lv := fmt.tprintf("%s %d", say("Nv.", "Lv."), p.level)
	em_text_right(lv, .Bold, end, y + 50 * u, 46, EM_EMBER, a)

	row :: proc(name: string, have, most: int, col: [3]f32, x, end, y, a: f32, low: bool) {
		u := em.u
		em_text(name, .Bold, x, y, 36, EM_DULL, a)
		s := fmt.tprintf(" / %d", most)
		tw := em_width(s, .Plain, 38)
		em_text(s, .Plain, end - tw, y, 38, EM_DULL, a)
		em_text_right(fmt.tprintf("%d", have), .Black, end - tw, y, 54, low ? RED : EM_CREAM, a)
		gauge(x, y + 16 * u, end - x, have, most, low ? RED : col, a)
	}
	row("HP", p.hp, p.hp_most, GREEN, tx, end, y + 128 * u, a, p.hp * 4 <= p.hp_most)
	row("AP", p.ap, p.ap_most, VIOLET, tx, end, y + 212 * u, a, false)
}

@(private)
camp_name :: proc(who: int) -> string {
	return person(who).name
}

// Someone of the party on a line of a page, `tall` high: dark on the chosen's
// bar when lit.
@(private)
camp_mate :: proc(who: int, x, y, wide, tall: f32, first, lit: bool, a: f32) {
	u := em.u
	p := person(who)
	size := math.floor(tall / 48)
	if !lit {
		em_shade(x, y, x + wide, y + tall * u, EM_INK, 0.55 * a, 0)
	}
	w, h := portrait(who, x, y + (tall - size * 48) / 2 * u, size, p.hp == 0 ? 0.45 : 1, a, lit ? EM_DARK : first ? EM_EMBER : EM_CREAM * 0.6)
	_ = h
	k := tall / 230
	ink, dull := lit ? EM_DARK : EM_CREAM, lit ? EM_DARK : EM_DULL
	tx, end := x + w + 34 * u, x + wide - 20 * u
	name := 50 + 14 * k
	em_text(p.name, .Black, tx, y + (tall * 0.32) * u, name, ink, a, !lit)
	em_text_right(fmt.tprintf("%s %d", say("Nv.", "Lv."), p.level), .Bold, end, y + tall * 0.31 * u, 40, lit ? EM_DARK : EM_EMBER, a, !lit)
	half := (end - tx - 40 * u) / 2
	Bar :: struct {
		name:       string,
		have, most: int,
		col:        [3]f32,
		x:          f32,
	}
	low := p.hp * 4 <= p.hp_most
	bars := [2]Bar{{"HP", p.hp, p.hp_most, low ? RED : GREEN, tx}, {"AP", p.ap, p.ap_most, VIOLET, tx + half + 40 * u}}
	for b in bars {
		by := y + tall * 0.70 * u
		em_text(b.name, .Bold, b.x, by, 32, dull, a, !lit)
		s := fmt.tprintf(" / %d", b.most)
		tw := em_width(s, .Plain, 34)
		em_text(s, .Plain, b.x + half - tw, by, 34, dull, a, !lit)
		em_text_right(fmt.tprintf("%d", b.have), .Black, b.x + half - tw, by, 46, low && b.name == "HP" && !lit ? RED : ink, a, !lit)
		gauge(b.x, by + 14 * u, half, b.have, b.most, b.col, a)
	}
}

@(private = "file")
small_draw :: proc(who: int, x, y, a: f32) {
	u := em.u
	p := person(who)
	w, _ := portrait(who, x, y, 3, p.hp == 0 ? 0.45 : 0.86, a, EM_CREAM * 0.5)
	tx := x + w + 20 * u
	em_text(p.name, .Bold, tx, y + 38 * u, 38, EM_CREAM, a)
	em_text(fmt.tprintf("%s %d", say("Nv.", "Lv."), p.level), .Plain, tx, y + 80 * u, 32, EM_EMBER, a)
	gauge(tx, y + 104 * u, 130 * u, p.hp, p.hp_most, GREEN, a)
	gauge(tx, y + 126 * u, 130 * u, p.ap, p.ap_most, VIOLET, a)
}

// ---------------------------------------------------------------- the leader

@(private = "file")
art_read :: proc(data: rawptr) {
	i := int(uintptr(data))
	defer camp.art[i].ready = true
	file, err := os.read_entire_file(strings.concatenate({"personagens/", NAMES[i], ".png"}, context.temp_allocator), context.allocator)
	if err != nil {
		return
	}
	defer delete(file)
	im, ierr := image.load_from_bytes(file, {.alpha_add_if_missing})
	if ierr == nil && im.channels == 4 && im.depth == 8 {
		camp.art[i].image = im
	}
}

@(private)
leader_draw :: proc(who: int, a: f32) {
	art := &camp.art[who]
	if !art.asked {
		art.asked = true
		thread.create_and_start_with_data(rawptr(uintptr(who)), art_read, self_cleanup = true)
	}
	if camp.art_of != who {
		camp.art_of, camp.art_a = who, 0
	}
	if art.ready && art.image != nil && art.tex == nil {
		im := art.image
		art.w, art.h = i32(im.width), i32(im.height)
		art.tex = sdl.CreateTexture(em.r, .ABGR8888, .STATIC, art.w, art.h)
		if art.tex != nil {
			sdl.UpdateTexture(art.tex, nil, raw_data(bytes.buffer_to_bytes(&im.pixels)), art.w * 4)
			sdl.SetTextureScaleMode(art.tex, .Linear)
			sdl.SetTextureBlendMode(art.tex, .BLEND)
		}
		image.destroy(im)
		art.image = nil
	}
	if art.tex == nil {
		return
	}
	em_toward(&camp.art_a, 1, 6)
	k := em_ease(camp.art_a)
	h := em.h * 1.02
	w := h * f32(art.w) / f32(art.h)
	x := em.w - w * 0.86 + 90 * (1 - k) * em.u
	em_mark(.Glow, x + w * 0.5, em.h * 0.48, 1500, {1, 0.40, 0.12}, 0.16 * a * k, true)
	c := em_byte(0.92)
	sdl.SetTextureColorMod(art.tex, c, c, c)
	sdl.SetTextureAlphaMod(art.tex, em_byte(a * k))
	d := sdl.FRect{x, em.h * 0.03 + 6 * math.sin(f32(em.now) * 0.9) * em.u, w, h}
	sdl.RenderCopyF(em.r, art.tex, nil, &d)
}
