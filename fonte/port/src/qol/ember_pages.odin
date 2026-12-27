// The camp menu's pages in the new menu's manner (ember_camp.odin has its front
// page): Items, Magic, Equip, Status and Change, laid out anew in the window
// from what the game's own pages say (ember_cast.odin). What is chosen, what
// can be, the lists and the figures are read there, never worked out here.
package qol

import "core:fmt"
import "core:math"
import "core:slice"
import "core:strings"
import sdl "vendor:sdl2"

import cpu "ps:psx/cpu"
import host "ps:psx/host"
import render "ps:psx/render"

// One of the game's windows: its body's box and what lies in it.
@(private = "file")
Pane :: struct {
	x, y, w, h: i32,
	things:     [dynamic]Cast_Thing,
}

@(private = "file")
Row :: struct {
	name, count: string,
	clut:        u16,
	icon:        Maybe(Cast_Thing),
	y:           i32,
	on:          bool, // the bar is on it
	set:         bool, // it was chosen, and something is asked about it
}

@(private = "file")
pages: struct {
	shown:    f32,
	of:       Camp_Command,
	panes:    [dynamic]Pane,
	boxes:    [dynamic][4]i32, // the frames round what is pointed at
	tabs:     [6]string,
	tab_n:    int,
	tab:      int,
	asking:   bool, // the tabs are being chosen from
	band:     f32,
	bar:      f32,
	list_a:   f32,
	mates_a:  f32,
	who:      int,
}

// The command whose screen is up, or .Setting for none this draws.
@(private = "file")
command :: proc() -> (c: Camp_Command, ok: bool) {
	if cpu.lbu(COMMAND_SCREEN) == 0 {
		return
	}
	rows, n := camp_rows()
	at := int(i8(cpu.lbu(COMMAND_WIN + 0xc)))
	if at < 0 || at >= n {
		return
	}
	#partial switch rows[at] {
	case .Item, .Special, .Equip, .Status, .Change:
		return rows[at], true
	}
	return
}

// Whether the game's own drawing of the camp menu is left out.
@(private)
pages_on :: proc() -> bool {
	if !ember_on() || cpu.lw(SLOT_MENU) != CAMP_ID || hub_wanting_game() {
		return false
	}
	if cpu.lbu(COMMAND_SCREEN) == 0 {
		return true // the front page
	}
	_, ok := command()
	return ok
}

@(private)
pages_shows :: proc() -> bool {
	_, ok := command()
	return ok && ember_on()
}

// ------------------------------------------------------------------ reading

// The letters of the Portuguese disc's font (debug.odin's pt, back).
@(private = "file")
word_of :: proc(t: Cast_Thing) -> string {
	return plain(string(troupe.shown.text[t.from:][:t.n]))
}

// The game's letters as everyone's.
@(private)
plain :: proc(s: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	for i in 0 ..< len(s) {
		c := s[i]
		r := rune(c)
		switch c {
		case 0x5b:
			r = 'ã'
		case 0x5c:
			r = 'â'
		case 0x5d:
			r = 'á'
		case 0x5e:
			r = 'à'
		case 0x5f:
			r = 'ê'
		case 0x60:
			r = 'é'
		case 0x7b:
			r = 'ç'
		case 0x7c:
			r = 'ó'
		case 0x7d:
			r = 'í'
		case 0x7e:
			r = 'ú'
		case 0x3c:
			r = 'ô'
		case 0x3e:
			r = 'õ'
		}
		strings.write_rune(&b, r)
	}
	return strings.to_string(b)
}

@(private = "file")
read :: proc() {
	clear(&pages.panes)
	clear(&pages.boxes)
	pages.panes.allocator = context.temp_allocator
	pages.panes = make([dynamic]Pane, context.temp_allocator)
	things := troupe.shown.things[:]
	for t in things {
		if t.kind == .Fill && t.color == 0 && t.w >= 30 && t.h >= 14 && t.x > -t.w / 2 && t.x + t.w / 2 < 320 {
			append(&pages.panes, Pane{t.x, t.y, t.w, t.h, make([dynamic]Cast_Thing, context.temp_allocator)})
		}
	}
	now := -1
	box := [4]i32{max(i32), max(i32), min(i32), min(i32)}
	sides := 0
	for t in things {
		if t.kind == .Fill && t.color == 0 && t.w >= 30 && t.h >= 14 {
			now = -1
			for p, i in pages.panes {
				if p.x == t.x && p.y == t.y && p.w == t.w && p.h == t.h {
					now = i
				}
			}
			continue
		}
		if t.kind == .Line && (t.w > 60 || t.h > 40) && t.color != 0x6888c8 && t.color != 0x708880 {
			box = {min(box[0], t.x), min(box[1], t.y), max(box[2], t.x + t.w), max(box[3], t.y + t.h)}
			if sides += 1; sides == 4 {
				append(&pages.boxes, box)
				sides, box = 0, {max(i32), max(i32), min(i32), min(i32)}
			}
			continue
		}
		if t.kind == .Sign && t.tx == 320 {
			continue
		}
		// The window it lies in: the one last drawn there.
		best := -1
		for p, i in pages.panes {
			if t.x >= p.x - 4 && t.x < p.x + p.w + 6 && t.y >= p.y - 8 && t.y < p.y + p.h + 16 {
				if best < 0 || i == now || pages.panes[best].w * pages.panes[best].h > p.w * p.h && best != now {
					best = i
				}
			}
		}
		if best >= 0 {
			append(&pages.panes[best].things, t)
		}
	}
}

@(private = "file")
pane :: proc(w, h: i32) -> ^Pane {
	for &p in pages.panes {
		if p.w == w && p.h == h {
			return &p
		}
	}
	return nil
}

// What a window's tab says, by where its picture is.
@(private = "file")
label_of :: proc(p: ^Pane) -> string {
	for t in p.things {
		if t.kind != .Sign || t.tx != 832 || t.y > p.y {
			continue
		}
		at := [2]u8{t.u, t.v}
		switch at {
		case {48, 112}:
			return say("Itens", "Items")
		case {96, 88}:
			return say("Armas", "Weapons")
		case {96, 96}:
			return say("Armaduras", "Armor")
		case {96, 104}:
			return say("Acessórios", "Accessories")
		case {96, 112}:
			return say("Magias", "Magic")
		case {144, 88}:
			return say("Habilidades", "Skills")
		case {192, 72}:
			return say("Itens-chave", "Key items")
		case {192, 80}:
			return say("Tesouros", "Treasure")
		case {0, 88}:
			return say("Dragões", "Dragons")
		case {48, 56}:
			return say("Peixes", "Fish")
		case {0, 120}:
			return "Slot"
		case {0, 104}:
			return say("Bloco", "Block")
		}
	}
	return ""
}

// The rows of a list window.
@(private = "file")
rows_of :: proc(p: ^Pane, foot: i32) -> []Row {
	out := make([dynamic]Row, context.temp_allocator)
	at :: proc(out: ^[dynamic]Row, y: i32) -> ^Row {
		for &r in out {
			if abs(r.y - y) <= 5 {
				return &r
			}
		}
		append(out, Row{y = y})
		return &out[len(out) - 1]
	}
	for t in p.things {
		if t.kind == .Word && t.y >= p.y && t.y < foot {
			r := at(&out, t.small ? t.y - 3 : t.y)
			s := word_of(t)
			if t.small || r.name != "" && t.x > p.x + p.w * 2 / 3 {
				r.count = strings.concatenate({r.count, s}, context.temp_allocator)
			} else {
				r.name = r.name == "" ? s : strings.concatenate({r.name, " ", s}, context.temp_allocator)
				r.clut = t.clut
			}
		} else if t.kind == .Sign && t.tx == 960 && t.sw == 12 && t.sh == 12 && t.y < foot {
			at(&out, t.y).icon = t
		}
	}
	// The bar: its corner's place, and its colour while something is asked.
	for t in p.things {
		if t.kind == .Sign && t.tx == 832 && t.u == 8 && t.v == 128 {
			for &r in out {
				if abs(r.y - t.y - 2) <= 5 {
					r.on = true
					r.set = t.clut & 0x3f == 0xc
				}
			}
		}
	}
	slice.sort_by(out[:], proc(a, b: Row) -> bool {return a.y < b.y})
	return out[:]
}

// The party's slots pointed at: a frame round their window.
@(private = "file")
pointed :: proc(p: ^Pane) -> bool {
	for b in pages.boxes {
		if abs(b[0] - p.x) <= 4 && abs(b[1] - p.y) <= 4 {
			return true
		}
	}
	return false
}

// ------------------------------------------------------------------ drawing

@(private = "file")
ink_of :: proc(clut: u16) -> [3]f32 {
	switch clut & 15 {
	case 1:
		return EM_DULL * 0.72
	case 2:
		return {0.95, 0.42, 0.32}
	case 3:
		return {0.56, 0.76, 1}
	case 4:
		return {0.56, 0.86, 0.50}
	case 6:
		return EM_EMBER
	case 7:
		return {0.86, 0.62, 0.96}
	}
	return EM_CREAM
}

// The game's picture for t, its corner at x, y and each of its pixels `size`
// units: from the packs when they have it, else as it is in VRAM.
@(private = "file")
picture :: proc(t: Cast_Thing, x, y, size, a: f32) {
	cx, cy := i32(t.clut & 0x3f) * 16, i32(t.clut >> 6)
	w, h := i32(t.sw), i32(t.sh)
	tex: ^sdl.Texture
	if art, ok := render.hd_art_at(i32(t.tx), i32(t.ty), i32(t.u), i32(t.v), w, h, cx, cy); ok {
		tex = em_art(art)
	}
	k := size * em.u
	if tex == nil {
		k = max(math.round(k), 1)
		hash := u64(14695981039346656037)
		px: [48 * 50][4]u8
		if w * h > len(px) || w == 0 || h == 0 {
			return
		}
		for j in 0 ..< h {
			for i in 0 ..< w {
				u, v := i32(t.u) + i, i32(t.v) + j
				k := render.vram_at(i32(t.tx) + u >> 2, i32(t.ty) + v)^ >> u32(u & 3 * 4) & 15
				c := render.vram_at(cx + i32(k), cy)^
				hash = (hash ~ u64(c)) * 1099511628211
				px[j * w + i] = {u8(c & 31 << 3), u8(c >> 5 & 31 << 3), u8(c >> 10 & 31 << 3), c == 0 ? 0 : 255}
			}
		}
		tex = em_picture(hash ~ u64(w) << 32, px[:w * h], w, h, false)
	}
	if tex == nil {
		return
	}
	sdl.SetTextureAlphaMod(tex, em_byte(a))
	d := sdl.FRect{math.round(x), math.round(y), f32(w) * k, f32(h) * k}
	sdl.RenderCopyF(em.r, tex, nil, &d)
}

// Text no wider than `most`.
@(private = "file")
fitted :: proc(s: string, face: Ember_Face, x, y, size, most: f32, col: [3]f32, a: f32, shade := true) -> f32 {
	w := em_width(s, face, size)
	return em_text(s, face, x, y, w > most ? size * most / w : size, col, a, shade)
}

@(private = "file")
rule :: proc(x0, x1, y: f32, a: f32) {
	em_fill(x0, y, x1, y + max(math.round(2 * em.u), 1), EM_EMBER, 0.55 * a)
}

// The chosen's card.
@(private = "file")
lit_draw :: proc(x, y, wide, tall, a: f32) {
	u := em.u
	em_mark(.Glow, x + wide / 2, y + tall / 2, wide / u * 1.1, EM_EMBER, 0.20 * a, true)
	em_fill(x - 10 * u, y - 8 * u, x + wide + 6 * u, y + tall + 8 * u, EM_EMBER, 0.97 * a)
	em_shade(x + wide * 0.4, y - 8 * u, x + wide + 6 * u, y + tall + 8 * u, {1, 0.80, 0.45}, 0, 0.35 * a)
}

@(private = "file")
heading :: proc(s: string, x, y, a: f32) -> f32 {
	return em_text(s, .Bold, x, y, 40, EM_EMBER, a)
}

@(private)
pages_draw :: proc() {
	c, on := command()
	on = on && !hub_open() && !book_on()
	was := pages.shown
	em_toward(&pages.shown, on ? 1 : 0, on ? 11 : 22)
	if pages.shown <= 0 {
		pages.tab_n = 0
		return
	}
	if on {
		if c != pages.of || was == 0 {
			pages.tab_n, pages.list_a, pages.mates_a = 0, 0, 0
			pages.who = max(int(cpu.lbu(PARTY_SLOTS)), 0)
		}
		pages.of = c
	}
	u, w, h := em.u, em.w, em.h
	a := em_ease(pages.shown)
	em_shade(0, 0, w, h, EM_INK, 0.62 * a, 0.20 * a)
	if !on {
		return
	}
	read()
	em_faces_read()

	// Its name, and what can be done here.
	x := 96 * u
	word := CAMP_WORDS[pages.of]
	em_mark(word.mark, x + 36 * u, 98 * u, 74, EM_EMBER, a)
	em_text(say(word.pt, word.en), .Black, x + 96 * u, 126 * u, 84, EM_CREAM, a)
	tabs_draw(x, 232 * u, a)

	#partial switch pages.of {
	case .Item, .Special:
		gap := 0.055 * w
		wide := min(1080 * u, w * 0.47)
		list_draw(pane(129, 133), x, 330 * u, wide, a)
		mates_draw(x + wide + gap, 330 * u, min(860 * u, w - x * 2 - wide - gap), a)
	case .Equip:
		equip_draw(x, 330 * u, a)
	case .Status:
		status_page_draw(x, a)
	case .Change:
		change_draw(x, 330 * u, a)
	}
	asked_draw(a)
	info_draw(x, a)
}

// The page's commands along a line; dull once one is chosen.
@(private = "file")
tabs_draw :: proc(x, y, a: f32) {
	u := em.u
	asking := false
	for &p in pages.panes {
		if p.w != 53 || p.x > 24 || p.y < 50 {
			continue
		}
		rows := rows_of(&p, p.y + p.h)
		if len(rows) == 0 {
			continue
		}
		asking = true
		for t in pages.tabs[:pages.tab_n] {
			delete(t)
		}
		pages.tab_n = min(len(rows), len(pages.tabs))
		for r, i in rows[:pages.tab_n] {
			pages.tabs[i] = strings.clone(r.name)
			if r.on {
				pages.tab = i
			}
		}
	}
	pages.asking = asking
	x := x
	for s, i in pages.tabs[:pages.tab_n] {
		tw := em_width(s, .Bold, 50)
		if i == pages.tab {
			if asking {
				em_band(x - 34 * u, y - 52 * u, tw + 110 * u, 76 * u, EM_EMBER, 0.96 * a, .Dab)
				em_text(s, .Bold, x, y, 50, EM_DARK, a, false)
			} else {
				em_text(s, .Bold, x, y, 50, EM_EMBER, a)
				em_fill(x, y + 14 * u, x + tw, y + 18 * u, EM_EMBER, a)
			}
		} else {
			em_text(s, .Bold, x, y, 50, EM_CREAM, (asking ? 0.9 : 0.38) * a)
		}
		x += tw + 76 * u
	}
}

@(private = "file")
STEP :: 92

@(private = "file")
list_draw :: proc(p: ^Pane, x, y, wide, a: f32) {
	u := em.u
	em_toward(&pages.list_a, p != nil ? 1 : 0, p != nil ? 13 : 24)
	if p == nil {
		return
	}
	a := a * em_ease(pages.list_a)
	x := x - 40 * (1 - em_ease(pages.list_a)) * u
	// Its name, the pages it has, and how many there are.
	end := x + heading(label_of(p), x, y, a) + 40 * u
	seen: [dynamic]i32
	seen.allocator = context.temp_allocator
	dots := 0
	for t in p.things {
		if t.kind == .Sign && t.tx == 832 && t.u == 8 && t.v == 136 && !slice.contains(seen[:], t.x) {
			append(&seen, t.x)
			dots += 1
		}
	}
	if dots > 1 {
		slice.sort(seen[:])
		end = em_button(host.PAD_L1, end, y - 14 * u, 34, a * 0.8) + 16 * u
		for sx in seen {
			lit := false
			for t in p.things {
				lit ||= t.kind == .Sign && t.tx == 832 && t.u == 8 && t.v == 136 && t.x == sx && t.clut & 0x3f == 5
			}
			em_mark(.Dot, end + 12 * u, y - 14 * u, lit ? 24 : 15, lit ? EM_EMBER : EM_DULL, a)
			end += 32 * u
		}
		em_button(host.PAD_R1, end + 6 * u, y - 14 * u, 34, a * 0.8)
	}
	foot := p.y + p.h - 2
	total := strings.builder_make(context.temp_allocator)
	parts := make([dynamic]Cast_Thing, context.temp_allocator)
	for t in p.things {
		if t.kind == .Word && t.y >= foot {
			append(&parts, t)
		}
	}
	slice.sort_by(parts[:], proc(a, b: Cast_Thing) -> bool {return a.x < b.x})
	for t in parts {
		strings.write_string(&total, word_of(t))
	}
	if s, _ := strings.replace_all(strings.to_string(total), "/", " / ", context.temp_allocator); s != "" {
		em_text_right(s, .Plain, x + wide, y, 36, EM_DULL, a)
	}
	rule(x, x + wide, y + 22 * u, a)

	rows := rows_of(p, foot)
	top := y + 44 * u
	if len(rows) == 0 {
		if pages.asking {
			return
		}
		em_text(say("Nada por aqui.", "Nothing here."), .Plain, x, top + 64 * u, 44, EM_DULL, 0.8 * a)
		return
	}
	for r in rows {
		if r.on {
			want := f32(r.y - p.y - 4) / 16
			em_toward(&pages.bar, want, abs(want - pages.bar) > 3 ? 60 : 24)
			by := top + pages.bar * STEP * u
			if r.set {
				em_fill(x - 14 * u, by + 4 * u, x + wide + 14 * u, by + (STEP - 4) * u, EM_EMBER, 0.20 * a)
				em_fill(x - 14 * u, by + 4 * u, x - 6 * u, by + (STEP - 4) * u, EM_EMBER, a)
			} else {
				em_band(x - 40 * u, by - 4 * u, wide + 190 * u, (STEP + 8) * u, EM_EMBER, 0.96 * a)
			}
		}
	}
	for r in rows {
		by := top + f32(r.y - p.y - 4) / 16 * STEP * u
		lit := r.on && !r.set
		col := lit ? EM_DARK : ink_of(r.clut)
		ax := x + 14 * u
		if t, ok := r.icon.?; ok {
			picture(t, ax, by + 16 * u, 5, (r.clut & 15 == 1 ? 0.45 : 1) * a)
			ax += 84 * u
		}
		fitted(r.name, .Bold, ax, by + 62 * u, 50, x + wide - ax - 150 * u, col, (r.clut & 15 == 1 && lit ? 0.6 : 1) * a, !lit)
		em_text_right(r.count, .Black, x + wide - 24 * u, by + 62 * u, 48, col, a, !lit)
	}
	// How far along the list this is.
	for t in p.things {
		if t.kind == .Sign && t.tx == 960 && t.u == 232 && t.v == 208 {
			at := clamp(f32(t.y - 101) / 88, 0, 1)
			sx, tall := x + wide + 34 * u, f32(8 * STEP) * u
			em_fill(sx, top, sx + 4 * u, top + tall, EM_CREAM, 0.16 * a)
			em_fill(sx - 1 * u, top + at * tall * 0.86, sx + 5 * u, top + (at * 0.86 + 0.14) * tall, EM_EMBER, a)
			break
		}
	}
}

// The slot each of the party's windows stands for: those in front at the left,
// each side from its top.
@(private = "file")
slots_of :: proc(w, h: i32) -> (out: [PARTY_SLOT_COUNT]^Pane, any: bool) {
	left := max(i32)
	for &p in pages.panes {
		if p.w == w && p.h == h {
			left = min(left, p.x)
		}
	}
	for &p in pages.panes {
		if p.w != w || p.h != h {
			continue
		}
		side := p.x > left + 20 ? 3 : 0
		n := 0
		for &q in pages.panes {
			if q.w == w && q.h == h && abs(q.x - p.x) < 20 && q.y < p.y {
				n += 1
			}
		}
		if n < 3 {
			out[side + n] = &p
			any = true
		}
	}
	return
}

// Who may be given it, in cards.
@(private = "file")
mates_draw :: proc(x, y, wide, a: f32) {
	u := em.u
	slots, any := slots_of(67, 45)
	em_toward(&pages.mates_a, any ? 1 : 0, any ? 12 : 24)
	if !any {
		return
	}
	a := a * em_ease(pages.mates_a)
	k := f32(0)
	heading(say("Grupo", "Party"), x, y, a)
	rule(x, x + wide, y + 22 * u, a)
	n := 0
	for i in 0 ..< PARTY_SLOT_COUNT {
		n += int(cpu.lbu(PARTY_SLOTS + u32(i))) < CHAR_COUNT ? 1 : 0
	}
	step := n > 4 ? f32(140) : 196
	for p, i in slots {
		who := int(cpu.lbu(PARTY_SLOTS + u32(i)))
		if who >= CHAR_COUNT {
			continue
		}
		lit := p != nil && pointed(p)
		if lit {
			pages.who = who
		}
		by := y + (50 + k * step) * u
		if lit {
			lit_draw(x, by, wide, (step - 22) * u, a)
		}
		camp_mate(who, x, by, wide, step - 22, i < 3, lit, a)
		k += 1
	}
}

@(private = "file")
number_in :: proc(p: ^Pane, x, y: i32, near: i32) -> string {
	for t in p.things {
		if t.kind == .Word && t.small && abs(t.y - y) <= 2 && t.x + t.w >= x - near && t.x <= x + near {
			return word_of(t)
		}
	}
	return ""
}

@(private = "file")
STAT_NAMES := [4][2]string{{"Força", "Power"}, {"Defesa", "Defense"}, {"Agilidade", "Agility"}, {"Sabedoria", "Wisdom"}}

// Whose window this is, by the portrait in it.
@(private = "file")
who_in :: proc(p: ^Pane) -> int {
	for t in p.things {
		if t.kind == .Sign && t.tx == 832 && t.sw >= 38 && t.sh >= 46 && t.clut >> 6 >= 480 {
			return clamp(int(t.clut & 0x3f), 0, CHAR_COUNT - 1)
		}
	}
	return pages.who
}

@(private = "file")
stats_draw :: proc(p: ^Pane, x, y, wide, a: f32) {
	u := em.u
	for names, i in STAT_NAMES {
		by := y + f32(i) * 78 * u
		// Its row: 20 (or 14) apart from the first.
		sy: i32 = -1
		n := 0
		icon: Cast_Thing
		for t in p.things {
			if t.kind == .Sign && t.tx == 960 && t.v == 232 && int(t.u) == i * 12 {
				sy, icon = t.y, t
			}
			n += 1
		}
		if sy < 0 {
			continue
		}
		picture(icon, x, by - 46 * u, 4, a)
		em_text(say(names[0], names[1]), .Plain, x + 68 * u, by, 44, EM_CREAM, 0.9 * a)
		above, below := number_in(p, 279, sy - 2, 400), number_in(p, 279, sy + 7, 400)
		if above == "" && below == "" {
			for t in p.things {
				if t.kind == .Word && abs(t.y - sy) <= 5 && t.x > icon.x + 40 {
					below = word_of(t)
				}
			}
			above = below
		}
		if above != below && above != "" && below != "" {
			more := number(above) > number(below)
			col := more ? [3]f32{0.56, 0.86, 0.50} : [3]f32{0.95, 0.42, 0.32}
			em_text_right(above, .Black, x + wide, by, 58, col, a)
			ax := x + wide - em_width(above, .Black, 58) - 40 * u
			em_mark(.Right, ax, by - 18 * u, 32, col, a)
			em_text_right(below, .Bold, ax - 30 * u, by, 44, EM_DULL, a)
		} else {
			em_text_right(below, .Black, x + wide, by, 58, EM_CREAM, a)
		}
		em_fill(x, by + 16 * u, x + wide, by + 17 * u, EM_CREAM, 0.12 * a)
	}
}

@(private = "file")
number :: proc(s: string) -> (n: int) {
	for c in s {
		if c >= '0' && c <= '9' {
			n = n * 10 + int(c - '0')
		}
	}
	return
}

@(private = "file")
gear_draw :: proc(p: ^Pane, x, y, wide, a: f32) {
	u := em.u
	for r, i in rows_of(p, p.y + p.h + 4) {
		by := y + f32(i) * 82 * u
		lit := r.on && !r.set
		if lit {
			em_band(x - 40 * u, by - 66 * u, wide + 190 * u, 92 * u, EM_EMBER, 0.96 * a)
		} else if r.set {
			em_fill(x - 14 * u, by - 60 * u, x + wide + 14 * u, by + 20 * u, EM_EMBER, 0.20 * a)
			em_fill(x - 14 * u, by - 60 * u, x - 6 * u, by + 20 * u, EM_EMBER, a)
		}
		if t, ok := r.icon.?; ok {
			picture(t, x + 6 * u, by - 50 * u, 5, a)
		}
		fitted(r.name, .Bold, x + 90 * u, by, 48, wide - 100 * u, lit ? EM_DARK : ink_of(r.clut), a, !lit)
	}
}

@(private = "file")
equip_draw :: proc(x, y, a: f32) {
	u, w := em.u, em.w
	wide := min(900 * u, w * 0.36)
	gap := 0.045 * w
	stats, gear, list := pane(125, 101), pane(125, 53), pane(129, 133)
	if stats != nil {
		pages.who = who_in(stats)
	}
	leader_draw(pages.who, a)
	if list != nil {
		list_draw(list, x, y, wide, a)
	} else {
		mates_draw(x, y, wide, a)
	}
	bx, wide2 := x + wide + gap, min(720 * u, w * 0.30)
	if stats != nil {
		person := camp_name(pages.who)
		heading(person, bx, y, a)
		rule(bx, bx + wide2, y + 22 * u, a)
		stats_draw(stats, bx, y + 104 * u, wide2, a)
	}
	if gear != nil {
		heading(say("Equipado", "Equipped"), bx, y + 470 * u, a)
		rule(bx, bx + wide2, y + 492 * u, a)
		gear_draw(gear, bx, y + 580 * u, wide2, a)
	}
}

// The windows of the whole party: who stands where.
@(private = "file")
change_draw :: proc(x, y, a: f32) {
	u, w := em.u, em.w
	slots, any := slots_of(133, 53)
	if !any {
		return
	}
	wide := min(1000 * u, w * 0.40)
	names := [2]string{say("Na frente", "In front"), say("Na reserva", "In reserve")}
	for side in 0 ..< 2 {
		sx := x + f32(side) * (wide + 0.05 * w)
		heading(names[side], sx, y, a)
		rule(sx, sx + wide, y + 22 * u, a)
		for j in 0 ..< 3 {
			i := side * 3 + j
			by := y + (56 + f32(j) * 262) * u
			lit := slots[i] != nil && pointed(slots[i])
			who := int(cpu.lbu(PARTY_SLOTS + u32(i)))
			if lit {
				lit_draw(sx, by, wide, 230 * u, a)
			}
			if who < CHAR_COUNT {
				if lit {
					pages.who = who
				}
				camp_mate(who, sx, by, wide, 230, j == 0 && side == 0, lit, a)
			} else {
				em_fill(sx, by, sx + wide, by + 230 * u, EM_INK, lit ? 0 : 0.35 * a)
				em_text(say("Lugar vago", "No one"), .Plain, sx + 40 * u, by + 130 * u, 42, lit ? EM_DARK : EM_DULL, (lit ? 1 : 0.7) * a, !lit)
			}
		}
	}
}

@(private = "file")
RECORD_NAMES := [?]struct {
	u, v:   u8,
	pt, en: string,
}{{88, 64, "Encontros", "Encounters"}, {88, 32, "Máximo de", "Most"}, {96, 56, "hits", "hits"}, {48, 72, "no combo", "in a combo"}, {48, 64, "dano", "damage"}, {112, 24, "Próximo nível", "Next level"}, {136, 40, "Total", "Total"}, {112, 32, "Mínimo de", "Least"}}

@(private = "file")
status_page_draw :: proc(x, a: f32) {
	u, w := em.u, em.w
	if sheet := pane(153, 115); sheet != nil {
		who := who_in(sheet)
		pages.who = who
		leader_draw(who, a)
		y := 250 * u
		wide := min(980 * u, w * 0.40)
		camp_mate(who, x, y, wide, 230, true, false, a)
		heading(say("Atributos", "Attributes"), x, y + 330 * u, a)
		half := wide
		rule(x, x + half, y + 352 * u, a)
		stats_draw(sheet, x, y + 434 * u, half, a)
		// Combo points, and whom they learn from.
		points, master := "", ""
		for t in sheet.things {
			if t.kind == .Word && t.small && abs(t.y - sheet.y - 47) <= 2 {
				points = word_of(t)
			}
			if t.kind == .Word && !t.small && t.y > sheet.y + 78 && t.x < sheet.x + 60 {
				master = word_of(t)
			}
		}
		more := [2][2]string{{say("Pontos de combo", "Combo points"), points}, {say("Mestre", "Master"), master}}
		for m, i in more {
			if m[1] != "" {
				by := y + (434 + f32(4 + i) * 78) * u
				em_text(m[0], .Plain, x + 68 * u, by, 44, EM_CREAM, 0.9 * a)
				em_text_right(m[1], .Black, x + half, by, 54, EM_CREAM, a)
				em_fill(x, by + 16 * u, x + half, by + 17 * u, EM_CREAM, 0.12 * a)
			}
		}
		bx, wide2 := x + wide + 0.045 * w, min(620 * u, w * 0.25)
		if exp := pane(65, 53); exp != nil {
			heading(say("Experiência", "Experience"), bx, 290 * u, a)
			rule(bx, bx + wide2, 312 * u, a)
			records_draw(exp, bx, 384 * u, wide2, a)
		}
		if rec := pane(85, 177); rec != nil {
			if who == 0 || who == CHAR_COUNT - 1 {
				// Ryu's and Fou-Lu's own: their dragons.
				heading(say("Dragões", "Dragons"), bx, 540 * u, a)
				rule(bx, bx + wide2, 562 * u, a)
				dragons_draw(rec, bx, 584 * u, wide2, a)
				records_line(x, y + 960 * u, a)
			} else {
				heading(say("Marcas do grupo", "Party records"), bx, 640 * u, a)
				rule(bx, bx + wide2, 662 * u, a)
				records_draw(rec, bx, 734 * u, wide2, a)
			}
		}
		if gear := pane(121, 53); gear != nil {
			heading(say("Equipado", "Equipped"), bx, 960 * u, a)
			rule(bx, bx + wide2, 982 * u, a)
			gear_draw(gear, bx, 1060 * u, wide2, a)
		}
		return
	}
	change_draw(x, 330 * u, a)
}

// The dragons a signature in their pane stands for.
@(private = "file")
DRAGONS := [?]struct {
	u, v: u8,
	name: string,
}{{0, 240, "Aura"}, {48, 240, "Kaiser"}, {96, 240, "Astral"}, {144, 240, "Tyrant"}, {192, 240, "Wyvern"}, {0, 248, "Weyr"}, {48, 248, "Myrmidon"}, {96, 248, "Knight"}, {144, 248, "Serpent"}, {192, 248, "Peist"}, {96, 120, "Behemoth"}, {144, 120, "Mammoth"}, {192, 96, "Mutant"}, {192, 104, "Punk"}}
// Six records of 6 bytes, Fou-Lu's after Ryu's: +0 bit 0 there, +2 and +4 u16
// strength left and at most.
@(private = "file")
DRAGON_RECORDS :: 0x8011b8d8

@(private = "file")
dragons_draw :: proc(p: ^Pane, x, y, wide, a: f32) {
	u := em.u
	base := u32(DRAGON_RECORDS)
	if pages.who != 0 {
		base += 36
	}
	half := (wide - 30 * u) / 2
	n := 0
	for i in u32(0) ..< 6 {
		at := base + i * 6
		if cpu.lbu(at) & 1 == 0 {
			continue
		}
		// Its line in the pane: 28 apart.
		name, face := "", Maybe(Cast_Thing)(nil)
		for t in p.things {
			if t.kind != .Sign || t.tx != 832 || t.y < p.y || (t.y - p.y - 4) / 28 != i32(i) {
				continue
			}
			if t.sw == 24 && t.sh == 24 {
				face = t
			}
			for d in DRAGONS {
				if d.u == t.u && d.v == t.v {
					name = d.name
				}
			}
		}
		cx, cy := x + f32(n & 1) * (half + 30 * u), y + f32(n >> 1) * 112 * u
		n += 1
		if t, ok := face.?; ok {
			picture(t, cx, cy, 4, a)
		}
		tx := cx + max(math.round(4 * u), 1) * 24 + 18 * u
		have, most := int(cpu.lhu(at + 2)), int(cpu.lhu(at + 4))
		fitted(name, .Bold, tx, cy + 38 * u, 38, cx + half - tx, EM_CREAM, a)
		em_text("HP", .Bold, tx, cy + 78 * u, 26, EM_DULL, a)
		em_text_right(fmt.tprintf("%d", have), .Black, cx + half, cy + 78 * u, 34, EM_CREAM, a)
		k := most > 0 ? clamp(f32(have) / f32(most), 0, 1) : 0
		em_fill(tx, cy + 88 * u, cx + half, cy + 94 * u, {0.02, 0.01, 0.02}, 0.75 * a)
		em_fill(tx, cy + 88 * u, tx + (cx + half - tx) * k, cy + 94 * u, {0.50, 0.78, 0.34}, a)
	}
	if n == 0 {
		em_paragraph(say("Nenhum dragão ainda. Eles acordam ao longo da jornada.", "No dragons yet. They wake along the journey."), .Plain, x, y + 60 * u, wide, 38, 52, EM_DULL, 0.9 * a)
	}
}

// The party's records along one line, where the pane has the dragons.
@(private = "file")
records_line :: proc(x, y, a: f32) {
	u := em.u
	pen := x
	put :: proc(pen: ^f32, name: string, v: u32, y, a: f32) {
		pen^ += em_text(name, .Plain, pen^, y, 34, EM_DULL, a) + 14 * em.u
		pen^ += em_text(fmt.tprintf("%d", v), .Black, pen^, y, 40, EM_CREAM, a) + 44 * em.u
	}
	put(&pen, say("Encontros", "Encounters"), cpu.lw(0x8011b67c), y, a)
	put(&pen, say("Máximo de hits", "Most hits"), cpu.lbu(0x8011b694), y, a)
	put(&pen, say("Maior dano", "Most damage"), cpu.lw(0x8011b734), y, a)
	_ = u
}

// Lines of small words, each with its figure under it.
@(private = "file")
records_draw :: proc(p: ^Pane, x, y, wide, a: f32) {
	u := em.u
	Line :: struct {
		y:     i32,
		label: string,
		value: string,
	}
	lines := make([dynamic]Line, context.temp_allocator)
	marks := make([dynamic]Cast_Thing, context.temp_allocator)
	for t in p.things {
		if t.kind == .Sign && t.tx == 832 && t.y > p.y {
			append(&marks, t)
		}
	}
	slice.sort_by(marks[:], proc(a, b: Cast_Thing) -> bool {return a.y != b.y ? a.y < b.y : a.x < b.x})
	for t in marks {
		for r in RECORD_NAMES {
			if r.u == t.u && r.v == t.v {
				s := say(r.pt, r.en)
				if n := len(lines); n > 0 && lines[n - 1].y == t.y {
					lines[n - 1].label = strings.concatenate({lines[n - 1].label, " ", s}, context.temp_allocator)
				} else {
					append(&lines, Line{y = t.y, label = s})
				}
			}
		}
	}
	for t in p.things {
		if t.kind == .Word {
			best := -1
			for l, i in lines {
				if l.y <= t.y + 2 {
					best = i
				}
			}
			if best >= 0 {
				lines[best].value = strings.concatenate({lines[best].value, word_of(t)}, context.temp_allocator)
			}
		}
	}
	k := f32(0)
	for l in lines {
		if l.value == "" {
			continue
		}
		by := y + k * 78 * u
		fitted(l.label, .Plain, x, by, 40, wide - 170 * u, EM_CREAM, 0.9 * a)
		em_text_right(l.value, .Black, x + wide, by, 50, EM_CREAM, a)
		em_fill(x, by + 18 * u, x + wide, by + 19 * u, EM_CREAM, 0.12 * a)
		k += 1
	}
}

// Any other window: a question over the page.
@(private = "file")
asked_draw :: proc(a: f32) {
	u := em.u
	for &p in pages.panes {
		size := [2]i32{p.w, p.h}
		switch size {
		case {129, 133}, {125, 101}, {125, 53}, {67, 45}, {133, 53}, {153, 115}, {121, 53}, {65, 53}, {85, 177}:
			continue
		}
		if p.w == 285 || p.w == 53 && p.x <= 24 && p.y >= 50 {
			continue
		}
		rows := rows_of(&p, p.y + p.h + 4)
		if len(rows) == 0 {
			continue
		}
		wide, tall := max(f32(p.w) * 7.4, 460) * u, (f32(len(rows)) * 84 + 70) * u
		x, y := (em.w - wide) / 2, (em.h - tall) / 2
		em_fill(0, 0, em.w, em.h, EM_INK, 0.5 * a)
		em_fill(x, y, x + wide, y + tall, EM_INK, 0.94 * a)
		em_fill(x, y, x + wide, y + 3 * u, EM_EMBER, a)
		for r, i in rows {
			by := y + (92 + f32(i) * 84) * u
			if r.on {
				em_band(x + 10 * u, by - 60 * u, wide, 84 * u, EM_EMBER, 0.96 * a)
			}
			ax := x + 50 * u
			if t, ok := r.icon.?; ok {
				picture(t, ax, by - 48 * u, 5, a)
				ax += 80 * u
			}
			fitted(r.name, .Bold, ax, by, 48, x + wide - ax - 60 * u, r.on ? EM_DARK : ink_of(r.clut), a, !r.on)
			em_text_right(r.count, .Black, x + wide - 50 * u, by, 48, r.on ? EM_DARK : EM_CREAM, a, !r.on)
		}
	}
}

// What the game says of it, and the buttons.
@(private = "file")
info_draw :: proc(x, a: f32) {
	u := em.u
	y := 1278 * u
	em_shade(0, 1180 * u, em.w, em.h, EM_INK, 0, 0.86 * a, true)
	for &p in pages.panes {
		if p.w != 285 {
			continue
		}
		words := make([dynamic]Cast_Thing, context.temp_allocator)
		for t in p.things {
			if t.kind == .Word && t.y < p.y + p.h {
				append(&words, t)
			}
		}
		pen, last := x, i32(-100)
		line := 0
		for t in words {
			if last >= 0 && t.y > last + 6 {
				line += 1
				pen = x
			} else if last >= 0 {
				pen += t.n == 1 && (word_of(t) == "." || word_of(t) == ",") ? 0 : 13 * u
			}
			last = t.y
			pen += em_text(word_of(t), .Plain, pen, y + f32(line) * 52 * u, 42, ink_of(t.clut), a)
		}
	}
	hx := em_hint(confirm_button(), say("Escolher", "Choose"), x, 1396 * u, a)
	em_hint(back_button(), say("Voltar", "Back"), hx, 1396 * u, a)
}
