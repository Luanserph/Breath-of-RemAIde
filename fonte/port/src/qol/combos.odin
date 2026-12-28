// The combos page (not a game feature): the panel's PANEL_COMBOS page lists
// the magic combos and how to make them, names hidden until seen.
//
// Two party members casting magic in a row may combo (the battle rolls it):
// the second spell becomes a combo spell picked by the two elements and the
// second spell's level (docs/battle.md, "Magic combos"). A few characters
// then turn a skill right after a combo into a special one. Whenever a party
// member's action becomes one of these, its bit goes into the config's
// [battle] combos.
package qol

import "core:fmt"
import "core:strconv"
import "core:strings"

import cpu "ps:psx/cpu"
import host "ps:psx/host"

import "ps:core"

@(private = "file")
ACTION_SKILL :: 0x8011e0c2

// Combo spells 13..28, four per element pair; specials 173..176.
@(private = "file")
FIRST_COMBO :: 13
@(private = "file")
LAST_COMBO :: 28
@(private = "file")
FIRST_SPECIAL :: 173
@(private = "file")
LAST_SPECIAL :: 176
@(private = "file")
SPECIALS_BIT :: LAST_COMBO - FIRST_COMBO + 1

// The config's `combos` with every combo and special.
@(private)
COMBOS_ALL :: (1 << (SPECIALS_BIT + LAST_SPECIAL - FIRST_SPECIAL + 1)) - 1

// The elements of each family's two spells, in skill order.
@(private = "file")
FAMILIES :: [4][2]string{{"Fire", "Wind"}, {"Wind", "Water"}, {"Water", "Earth"}, {"Earth", "Fire"}}
@(private = "file")
FAMILY_LEVELS :: 4

// A combo spell's name, as the disc has it; combo = skill - FIRST_COMBO.
@(private)
combo_name :: proc(combo: int) -> string {
	return skill_name(u8(FIRST_COMBO + combo), make([]u8, SKILL_LONGEST, context.temp_allocator))
}

// Skill 173 onward: who makes the special, after a combo of which family.
@(private)
Special :: struct {
	who:           string,
	first, second: string,
}
@(private = "file")
SPECIALS :: [4]Special{{"Nina", "Fire", "Wind"}, {"Cray", "Water", "Earth"}, {"Scias", "Wind", "Water"}, {"Ursula", "Earth", "Fire"}}

// Special n (0..3, skill FIRST_SPECIAL + n): its name, who makes it after
// which combos, and its bit in [battle] combos.
@(private)
special :: proc(n: int) -> (name: string, recipe: Special, bit: int) {
	specials := SPECIALS
	return skill_name(u8(FIRST_SPECIAL + n), make([]u8, SKILL_LONGEST, context.temp_allocator)), specials[n], 1 << uint(SPECIALS_BIT + n)
}

@(private)
COMBOS_INTRO :: "The second spell's element must follow the first's: Fire, Wind, Water, Earth, then Fire again. The second spell's level (1 to 3) sets the combo's; level 4 takes Fou-Lu's top spell second."

@(private = "file")
COMBOS_PAD :: 12
@(private = "file")
COMBOS_TEXT_W :: PANEL.z - 2 * COMBOS_PAD
@(private = "file")
COMBOS_ROWS :: (PANEL.w - 2 * COMBOS_PAD) / MENU_LINE_H - 1 // the last row is the footer
@(private = "file")
COMBOS_LINES :: 8 + 5 * len(FAMILIES) + 2 * len(SPECIALS) + 2

@(private = "file")
Combos_Line :: struct {
	text:   string,
	colour: int,
	indent: int,
}

@(private = "file")
combos: struct {
	top:  int, // first line shown
	last: u16, // the action skill last vblank
}

// Note a party action that became a combo or special.
@(private)
combos_vblank :: proc() {
	if cpu.lhu(GAME_MODE) != MODE_BATTLE {
		combos.last = 0
		return
	}
	skill := u16(cpu.lhu(ACTION_SKILL))
	if skill == combos.last {
		return
	}
	combos.last = skill
	if cpu.lbu(ACTION) >= 6 {
		return
	}
	bit := 0
	switch skill {
	case FIRST_COMBO ..= LAST_COMBO:
		bit = 1 << (skill - FIRST_COMBO)
		combo_count_use(int(skill - FIRST_COMBO))
	case FIRST_SPECIAL ..= LAST_SPECIAL:
		bit = 1 << (SPECIALS_BIT + skill - FIRST_SPECIAL)
	case:
		return
	}
	if config.battle_combos & bit != 0 {
		return
	}
	if .Game in core.trace.active {
		core.tracef(.Game, "combo %d seen", skill)
	}
	combos_add(bit)
}

// Mark combos as known (bits as in the config's `combos`) and save them.
@(private)
combos_add :: proc(bits: int) {
	config.battle_combos |= bits
	buf: [16]u8
	config_write({{"battle", "combos", strconv.write_int(buf[:], i64(config.battle_combos), 10)}})
}

@(private)
combos_at :: proc() -> ^int {
	return &combos.top
}

@(private)
combos_draws :: proc() -> bool {
	return host.osd_panel_shown && host.osd_panel_page == PANEL_COMBOS
}

// Up and Down scroll the page a line.
@(private)
combos_select :: proc(pressed: u16) {
	if !combos_draws() {
		return
	}
	if pressed & host.PAD_UP != 0 {
		combos.top = max(combos.top - 1, 0)
	}
	if pressed & host.PAD_DOWN != 0 {
		combos.top += 1 // combos_draw clamps it to the last screenful
	}
}

// The page's words for the new menu (ember_book.odin).
@(private)
combos_book :: proc() -> []Book_Line {
	out := make([dynamic]Book_Line, context.temp_allocator)
	seen := config.battle_combos
	append(&out, Book_Line{.Text, plain(tr(COMBOS_INTRO))})
	put :: proc(out: ^[dynamic]Book_Line, shown: bool, name: string, note := "") {
		append(out, Book_Line{shown ? .Lead : .Dull, shown ? plain(name) : "???"})
		if note != "" {
			append(out, Book_Line{.Note, plain(note)})
		}
	}
	families := FAMILIES
	for family, f in families {
		append(&out, Book_Line{.Head, plain(fmt.tprintf(tr("%s, then %s"), tr(family[0]), tr(family[1])))})
		for level in 0 ..< FAMILY_LEVELS {
			put(&out, seen & (1 << uint(FAMILY_LEVELS * f + level)) != 0, combo_name(FAMILY_LEVELS * f + level))
		}
	}
	append(&out, Book_Line{.Head, plain(tr("Skills right after a combo"))})
	specials := SPECIALS
	for _, i in specials {
		name, r, _ := special(i)
		put(&out, seen & (1 << uint(SPECIALS_BIT + i)) != 0, name, fmt.tprintf(tr("%s, after %s then %s"), r.who, tr(r.first), tr(r.second)))
	}
	// The game's letters have no capital with this accent.
	for &l in out {
		l.text, _ = strings.replace_all(l.text, "Agua", "Água", context.temp_allocator)
	}
	return out[:]
}

@(private)
combos_draw :: proc() {
	if book_on() {
		return
	}
	lines: [COMBOS_LINES]Combos_Line
	n := 0
	add := proc(lines: []Combos_Line, n: ^int, text: string, colour, indent: int) {
		wrapped: [8]string
		for line in wrapped[:text_wrap(text, COMBOS_TEXT_W - indent, wrapped[:])] {
			if n^ < len(lines) {
				lines[n^] = {line, colour, indent}
				n^ += 1
			}
		}
	}
	seen := config.battle_combos
	add(lines[:], &n, tr(COMBOS_INTRO), MENU_WHITE, 0)
	families := FAMILIES
	for family, f in families {
		n += 1 // a blank line between the parts
		add(lines[:], &n, fmt.tprintf(tr("%s, then %s"), tr(family[0]), tr(family[1])), MENU_YELLOW, 0)
		for level in 0 ..< FAMILY_LEVELS {
			shown := seen & (1 << uint(FAMILY_LEVELS * f + level)) != 0
			add(lines[:], &n, shown ? combo_name(FAMILY_LEVELS * f + level) : "???", shown ? MENU_WHITE : MENU_GREY, 8)
		}
	}
	n += 1
	add(lines[:], &n, tr("Skills right after a combo"), MENU_YELLOW, 0)
	specials := SPECIALS
	for _, i in specials {
		name, r, _ := special(i)
		shown := seen & (1 << uint(SPECIALS_BIT + i)) != 0
		add(lines[:], &n, shown ? name : "???", shown ? MENU_WHITE : MENU_GREY, 8)
		add(lines[:], &n, fmt.tprintf(tr("%s, after %s then %s"), r.who, tr(r.first), tr(r.second)), MENU_GREY, 16)
	}
	combos.top = clamp(combos.top, 0, max(n - COMBOS_ROWS, 0))
	menu_window(PANEL.x, PANEL.y, PANEL.z, PANEL.w)
	x := PANEL.x + COMBOS_PAD
	y := PANEL.y + COMBOS_PAD
	for line, row in lines[combos.top:min(n, combos.top + COMBOS_ROWS)] {
		menu_text(x + line.indent, y + row * MENU_LINE_H, line.text, line.colour)
	}
	foot := "Up/Down  Left/Right: Journal"
	if host.osd_panel_pages > PANEL_MASTERS {
		foot = "Up/Down  Left/Right: Journal, Masters"
	}
	menu_text(x, y + COMBOS_ROWS * MENU_LINE_H, tr(foot), MENU_GREY)
}
