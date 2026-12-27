// The journal, the combos and the masters in the new menu's manner: the port's
// panel (menu_draw.odin), which answers the pad and turns its pages, drawn in
// the window instead of the game's windows.
package qol

import "core:fmt"
import "core:math"
import "core:strings"
import sdl "vendor:sdl2"

import host "ps:psx/host"
import render "ps:psx/render"

@(private)
Book_Line :: struct {
	kind: enum u8 {
		Head,
		Lead,
		Text,
		Note,
		Done,
		Dull,
	},
	text: string,
}

@(private = "file")
book: struct {
	shown: f32,
	page:  int,
	turn:  f32, // since the page was turned
	top:   f32, // how far down it is, eased
	tall:  f32,
	bar:   f32,
	of:    int, // the master shown
	since: f32,
}

// Whether the panel is drawn here.
@(private)
book_on :: proc() -> bool {
	return host.osd_panel_shown && ember_on()
}

@(private)
book_shows :: proc() -> bool {
	return book_on() || book.shown > 0
}

@(private)
book_draw :: proc(camp: bool) {
	on := book_on()
	was := book.shown
	em_toward(&book.shown, on ? 1 : 0, on ? 11 : 22)
	if book.shown <= 0 {
		return
	}
	u, w, h := em.u, em.w, em.h
	a := em_ease(book.shown)
	if !camp {
		// Over the field itself.
		em_back(0.55, a)
	}
	em_shade(0, 0, w, h, EM_INK, 0.72 * a, 0.40 * a)
	if !on {
		return
	}
	if was == 0 || book.page != host.osd_panel_page {
		book.page, book.turn, book.top, book.bar = host.osd_panel_page, 0, 0, -1
	}
	em_toward(&book.turn, 1, 12)
	x := 96 * u
	MARKS := [3]Ember_Mark{.Journal, .Magic, .Masters}
	NAMES := [3]string{say("Diário", "Journal"), "Combos", say("Mestres", "Masters")}
	page := clamp(book.page, 0, 2)
	em_mark(MARKS[page], x + 36 * u, 98 * u, 74, EM_EMBER, a)
	em_text(NAMES[page], .Black, x + 96 * u, 126 * u, 84, EM_CREAM, a)
	pen := x
	for s, i in NAMES[:clamp(host.osd_panel_pages, 0, 3)] {
		tw := em_width(s, .Bold, 50)
		em_text(s, .Bold, pen, 232 * u, 50, i == page ? EM_EMBER : EM_CREAM, (i == page ? 1 : 0.38) * a)
		if i == page {
			em_fill(pen, 246 * u, pen + tw, 250 * u, EM_EMBER, a)
		}
		pen += tw + 76 * u
	}
	in_ := a * em_ease(book.turn)
	slide := -30 * (1 - em_ease(book.turn)) * u
	if page == PANEL_MASTERS {
		masters_page(x + slide, in_)
	} else {
		lines_page(page == PANEL_JOURNAL ? journal_book() : combos_book(), page, x + slide, in_)
	}
	em_shade(0, 1240 * u, w, h, EM_INK, 0, 0.86 * a, true)
	hx := x
	em_mark(.Right, hx + 18 * u, 1396 * u, 34, EM_DULL, a, false, true)
	em_mark(.Right, hx + 52 * u, 1396 * u, 34, EM_DULL, a)
	hx += 86 * u
	hx += em_text(say("Virar a página", "Turn the page"), .Bold, hx, 1407 * u, 32, EM_DULL, a) + 42 * u
	em_hint(back_button(), say("Voltar", "Back"), hx, 1396 * u, a)
}

// How many lines `s` takes, and it drawn from y down when a > 0.
@(private = "file")
wrapped :: proc(s: string, face: Ember_Face, x, y, wide, size, step: f32, col: [3]f32, a, top, foot: f32) -> f32 {
	y := y
	rest := s
	line := ""
	put :: proc(s: string, face: Ember_Face, x, y, size: f32, col: [3]f32, a, top, foot: f32) {
		k := clamp(min((y - size * em.u - top) / (30 * em.u) + 1, (foot - y) / (40 * em.u) + 1), 0, 1)
		if k > 0 {
			em_text(s, face, x, y, size, col, a * k)
		}
	}
	for word in strings.split_iterator(&rest, " ") {
		with := line == "" ? word : strings.concatenate({line, " ", word}, context.temp_allocator)
		if line != "" && em_width(with, face, size) > wide {
			put(line, face, x, y, size, col, a, top, foot)
			y += step * em.u
			line = word
		} else {
			line = with
		}
	}
	put(line, face, x, y, size, col, a, top, foot)
	return y + step * em.u
}

@(private = "file")
lines_page :: proc(lines: []Book_Line, page: int, x, a: f32) {
	u := em.u
	wide := min(1500 * u, em.w * 0.62)
	top, foot := 300 * u, 1250 * u
	scroll := page == PANEL_JOURNAL ? journal_at() : combos_at()
	STEP :: 80
	most := max(book.tall - (foot - top), 0)
	scroll^ = clamp(scroll^, 0, int(math.ceil(most / (STEP * u))))
	em_toward(&book.top, min(f32(scroll^) * STEP * u, most), 16)
	y := top + 60 * u - book.top
	from := y
	// Set in two columns: the combos' names are short.
	two := page == PANEL_COMBOS
	cols := two ? wide / 2 : wide
	col, base, low := f32(0), y, y
	for l, i in lines {
		cx := x + col * cols
		switch l.kind {
		case .Head:
			if two && i > 0 {
				// Heads in pairs, side by side.
				if col == 0 && low > base && base != from {
					col = 1
				} else {
					col, base = 0, low + (base == from ? 26 : 44) * u
				}
				if base == from {
					base = low
				}
				y = base
				cx = x + col * cols
			} else if i > 0 {
				y += 34 * u
			}
			y = wrapped(l.text, .Bold, cx, y, cols - 40 * u, 40, 26, EM_EMBER, a, top, foot)
			if k := clamp((y - top) / (40 * u), 0, 1) * clamp((foot - y) / (40 * u), 0, 1); k > 0 {
				em_fill(cx, y, cx + cols - 40 * u, y + 2 * u, EM_EMBER, 0.55 * a * k)
			}
			y += 58 * u
		case .Lead:
			y = wrapped(l.text, .Bold, cx, y, cols - 40 * u, two ? 42 : 50, 62, EM_CREAM, a, top, foot)
		case .Text:
			y = wrapped(l.text, .Plain, cx, y, wide, 42, 58, EM_CREAM, 0.92 * a, top, foot) + 10 * u
		case .Note:
			y = wrapped(l.text, .Plain, cx, y - 14 * u, cols - 40 * u, 32, 46, EM_DULL, a, top, foot) + 6 * u
		case .Done:
			if y > top && y < foot {
				em_mark(.Dot, cx + 10 * u, y - 13 * u, 14, EM_EMBER, 0.7 * a)
			}
			y = wrapped(l.text, .Plain, cx + 44 * u, y, cols - 80 * u, 40, 56, EM_DULL, a, top, foot) + 8 * u
		case .Dull:
			y = wrapped(l.text, .Plain, cx, y, cols - 40 * u, two ? 40 : 44, 60, EM_DULL, 0.8 * a, top, foot)
		}
		low = max(low, y)
	}
	book.tall = low - from + 40 * u
	if most > 0 {
		sx, tall := x + wide + 40 * u, foot - top
		em_fill(sx, top, sx + 4 * u, top + tall, EM_CREAM, 0.16 * a)
		size := tall * (foot - top) / book.tall
		sy := top + (tall - size) * book.top / most
		em_fill(sx - 1 * u, sy, sx + 5 * u, sy + size, EM_EMBER, a)
	}
}

// Master i's portrait, from the packs when they have it.
@(private = "file")
master_picture :: proc(i: int) -> ^sdl.Texture {
	p := master_portrait(i)
	if p == nil {
		return nil
	}
	idx: [FACE_W * FACE_H]u8
	for y in 0 ..< FACE_H {
		for x in 0 ..< FACE_W {
			idx[y * FACE_W + x] = u8(p.texels[y][x / 4] >> uint(x & 3 * 4) & 15)
		}
	}
	if art, ok := render.hd_art_like(idx[:], p.clut[:], FACE_W, FACE_H); ok {
		return em_art(art)
	}
	px: [FACE_W * FACE_H][4]u8
	for k, n in idx {
		c := p.clut[k]
		px[n] = {u8(c & 31 << 3), u8(c >> 5 & 31 << 3), u8(c >> 10 & 31 << 3), c == 0 ? 0 : 255}
	}
	return em_picture(u64(i) | 1 << 61, px[:], FACE_W, FACE_H, false)
}

@(private = "file")
masters_page :: proc(x, a: f32) {
	u := em.u
	STEP :: 74
	top := 300 * u
	wide := min(520 * u, em.w * 0.24)
	chosen := 0
	cards := masters_cards()
	for c, i in cards {
		if c.chosen {
			chosen = i
		}
	}
	if book.bar < 0 {
		book.bar = f32(chosen)
	}
	em_toward(&book.bar, f32(chosen), abs(f32(chosen) - book.bar) > 3 ? 60 : 24)
	em_band(x - 40 * u, top + (book.bar * STEP - 4) * u, wide + 190 * u, (STEP + 8) * u, EM_EMBER, 0.96 * a)
	for c, i in cards {
		y := top + (f32(i) * STEP + 52) * u
		col := c.chosen ? EM_DARK : c.met ? EM_CREAM : EM_DULL
		em_text(c.name, .Bold, x + 14 * u, y, 48, col, (c.met || c.chosen ? 1 : 0.6) * a, !c.chosen)
		if c.ready {
			em_text_right(say("prêmio!", "reward!"), .Bold, x + wide, y - 2 * u, 34, c.chosen ? EM_DARK : [3]f32{0.56, 0.86, 0.50}, a, !c.chosen)
		} else if c.met && c.left == 0 {
			em_text_right(say("completo", "done"), .Plain, x + wide, y - 2 * u, 34, c.chosen ? EM_DARK : EM_DULL, a, !c.chosen)
		}
	}

	c := cards[chosen]
	if book.of != c.who {
		book.of, book.since = c.who, 0
	}
	em_toward(&book.since, 1, 12)
	a := a * em_ease(book.since)
	bx := x + wide + 0.06 * em.w
	wide2 := min(1080 * u, em.w * 0.48)
	if !c.met {
		em_text("???", .Black, bx, top + 60 * u, 66, EM_CREAM, a)
		em_paragraph(say("Você ainda não encontrou este mestre. Ele está em algum lugar do caminho.", "You have not met this master yet. They are somewhere along the way."), .Plain, bx, top + 130 * u, wide2, 42, 58, EM_DULL, a)
		return
	}
	name, pupil, counts, have, prizes, bonus := master_told(c.who)
	k := 5 * u
	line := max(math.round(4 * u), 1)
	em_fill(bx - line, top - line, bx + FACE_W * k + line, top + FACE_H * k + line, EM_EMBER, a)
	em_fill(bx, top, bx + FACE_W * k, top + FACE_H * k, EM_INK, a)
	if tex := master_picture(c.who); tex != nil {
		sdl.SetTextureAlphaMod(tex, em_byte(a))
		d := sdl.FRect{bx, top, FACE_W * k, FACE_H * k}
		sdl.RenderCopyF(em.r, tex, nil, &d)
	}
	tx, end := bx + FACE_W * k + 44 * u, bx + wide2
	em_text(name, .Black, tx, top + 54 * u, 66, EM_CREAM, a)
	fact :: proc(name, value: string, dull: bool, x, end, y, a: f32) {
		em_text(name, .Plain, x, y, 40, EM_DULL, a)
		em_text_right(value, .Bold, end, y, 42, dull ? EM_DULL : EM_CREAM, a)
		em_fill(x, y + 14 * em.u, end, y + 15 * em.u, EM_CREAM, 0.12 * a)
	}
	fact(say("Aprendiz", "Pupil"), pupil == "" ? say("ninguém", "no one") : pupil, pupil == "", tx, end, top + 132 * u, a)
	first := counts
	if len(counts) > 0 {
		// The counter's name begins the line.
		first = strings.concatenate({strings.to_upper(counts[:1], context.temp_allocator), counts[1:]}, context.temp_allocator)
	}
	fact(first, fmt.tprintf("%d", have), false, tx, end, top + 204 * u, a)

	y := top + 330 * u
	em_text(say("O que ensina", "What they teach"), .Bold, bx, y, 40, EM_EMBER, a)
	em_fill(bx, y + 22 * u, end, y + 24 * u, EM_EMBER, 0.55 * a)
	y += 92 * u
	GREEN :: [3]f32{0.56, 0.86, 0.50}
	for p in prizes {
		col := p.given ? EM_DULL : p.met ? GREEN : EM_CREAM
		em_text(p.name, .Bold, bx, y, 46, col, a)
		said := p.given ? say("aprendido", "learned") : p.met ? say("pode buscar", "ready") : fmt.tprintf("%d / %d", have, p.need)
		em_text_right(said, p.given || p.met ? .Plain : .Bold, end, y, 40, col, a)
		// How far along it is.
		em_fill(bx, y + 16 * u, end, y + 21 * u, {0.02, 0.01, 0.02}, 0.6 * a)
		part := p.met || p.given ? 1 : p.need > 0 ? clamp(f32(have) / f32(p.need), 0, 1) : 0
		em_fill(bx, y + 16 * u, bx + (end - bx) * part, y + 21 * u, p.given ? EM_DULL * 0.6 : p.met ? GREEN : EM_EMBER, a)
		y += 84 * u
	}
	y += 40 * u
	em_text(say("Bônus ao subir de nível", "Level-up bonus"), .Bold, bx, y, 40, EM_EMBER, a)
	em_fill(bx, y + 22 * u, end, y + 24 * u, EM_EMBER, 0.55 * a)
	y += 84 * u
	STAT := [6]string{"HP", "AP", say("Frç", "Pwr"), "Def", say("Agl", "Agl"), say("Sab", "Wis")}
	step := (end - bx) / 6
	for s, i in STAT {
		cx := bx + step * f32(i)
		pen := em_text(s, .Plain, cx, y, 36, EM_DULL, a)
		b := bonus[i]
		em_text(b == 0 ? "–" : fmt.tprintf("%+d", b), .Black, cx + pen + 12 * u, y, 44, b > 0 ? GREEN : b < 0 ? [3]f32{0.95, 0.42, 0.32} : EM_DULL, a)
	}
}
