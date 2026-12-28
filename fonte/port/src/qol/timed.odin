// Timed hits: a perfect attack and a perfect parry.
//
// An action runs in round sub-phase 3 (BATTLE_STATE reads ROUND_ACTION in its low
// half) with the round record at ACTION: the actor's id (below ENEMY_IDS a
// party member), its kind (KIND_ATTACK for a plain attack, for the party and
// enemies alike) and the skill id. Each hit ends in HP_APPLY (damage.odin),
// and a given attacker's attack lands the same number of game frames after
// its action starts every time (Ryu 23, a Cap 25, at 30 Hz), so the timing
// is known: timed_leads.txt holds those of the game's enemies, each hit's
// lead from the action start under its key (the character, or the enemy by
// its stats and skills, with the kind and skill), and one that is not there is
// learned the first time and kept in timed_leads.txt beside bof4.ini.
//
// The press is judged when the hit lands, from the confirm presses seen in
// the frames before it (presses are kept per game frame): the first press
// in the TIMED_CUE frames before the hit counts, so mashing fails. In the last
// TIMED_PERFECT frames it is perfect, in the TIMED_GOOD frames before those it is good,
// earlier it misses. With no learned cue the window is the same, the press
// just has no square to follow.
//
//   timed_attacks  the party's plain attacks on enemies: perfect x1.2,
//                  good x1.1
//   timed_parry    enemies' blows on the party, plain or a skill's: a
//                  perfect parry takes no damage, a good one half (as
//                  Guard). Magic and breath are not blows, and get no cue;
//                  the heaviest blows cannot be parried, and say so.
//
// The rate joins damage.odin's multipliers, so the damage number shows it.
package qol

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

import cpu "ps:psx/cpu"

import "ps:core"

@(private = "file")
ROUND_ACTION :: 0x0303 // phase 3 the round, sub-phase 3 an actor's action
@(private = "file")
ACTION_KIND :: 0x1 // u8
@(private = "file")
ACTION_SKILL :: 0x2 // u16
@(private = "file")
KIND_ATTACK :: 1
@(private = "file")
KIND_SKILL :: 4

@(private = "file")
PARTY_CHAR :: 0xa4 // u8 character id
@(private = "file")
ENEMY_NAME :: 0x9c // 8 bytes, NUL-padded
// What tells one enemy from another whatever the disc's language: its stats and
// resistances, and its eight skills.
@(private = "file")
ENEMY_MARKS :: [2][2]u32{{0xde, 22}, {0x12c, 8}}

@(private = "file", rodata)
KNOWN_LEADS := #load("timed_leads.txt", string)
@(private = "file")
LEADS_FILE :: "timed_leads.txt"

// Windows in game frames before the hit, the hit's own frame included.
@(private)
TIMED_CUE :: 15
@(private)
TIMED_PERFECT :: 3
@(private)
TIMED_GOOD :: 3

@(private = "file")
ATTACK_PERFECT :: 1.2
@(private = "file")
ATTACK_GOOD :: 1.1
@(private = "file")
PARRY_PERFECT :: 0.0
@(private = "file")
PARRY_GOOD :: 0.5

// Cue square in screen space: half sizes, the closing one shrinking by
// CUE_STEP a frame onto the target's.
@(private = "file")
CUE_X :: 160
@(private = "file")
CUE_Y :: 104
@(private = "file")
CUE_HALF :: 8
@(private = "file")
CUE_STEP :: 3
@(private = "file")
CUE_WHITE :: 0xffffff
@(private = "file")
CUE_YELLOW :: 0x00d0ff // GP0 colours are BGR
@(private = "file")
RESULT_FRAMES :: 20

@(private = "file")
TIMING_COUNT :: 1024
@(private = "file")
HIT_MAX :: 8
@(private = "file")
PRESS_COUNT :: 16

@(private = "file")
Timing :: struct {
	key:   u64,
	count: u8,
	leads: [HIT_MAX]u16, // game frames from the action start
}

@(private)
Timed_Grade :: enum u8 {
	Miss,
	Good,
	Perfect,
}

@(private = "file")
GRADE_TEXT := [Timed_Grade]string {
	.Miss    = "",
	.Good    = "Good",
	.Perfect = "Perfect!",
}

// What an action is to the options.
@(private = "file")
Blow :: enum u8 {
	None, // nothing to time
	Fair,
	Barred, // too heavy to parry
}

// The skills that are blows but cannot be parried: Devour, Giant, Soul Rend,
// Whirlwind, Smash, Super Combo, Risky Blow.
@(private = "file")
BARRED := [?]u32{187, 199, 209, 228, 58, 88, 85}

@(private = "file")
blow_of :: proc() -> Blow {
	kind := cpu.lbu(ACTION + ACTION_KIND)
	if kind == KIND_ATTACK {
		return .Fair
	}
	if kind != KIND_SKILL || cpu.lbu(ACTION) < ENEMY_IDS {
		return .None
	}
	skill := cpu.lhu(ACTION + ACTION_SKILL) & 0xff
	data := SKILL_DATA + skill * 12
	flags, way, element := cpu.lbu(data), cpu.lbu(data + 1), cpu.lbu(data + 6)
	// It harms, by strength and with no element; the dragons' breaths and the
	// like (60 to 75, 82) are not blows either.
	if flags & 0x88 != 0 || way & 9 != 1 || element != 0 || skill >= 60 && skill <= 75 || skill == 82 || skill >= 190 && skill <= 198 {
		return .None
	}
	for b in BARRED {
		if b == skill {
			return .Barred
		}
	}
	// One that sweeps the whole party.
	return flags & 0x63 == 3 ? .Barred : .Fair
}

@(private = "file")
leads_read :: proc(text: string) {
	text := text
	for line in strings.split_lines_iterator(&text) {
		words := strings.fields(line, context.temp_allocator)
		if len(words) < 2 || words[0][0] == '#' {
			continue
		}
		key, ok := strconv.parse_u64_of_base(words[0], 16)
		if !ok {
			continue
		}
		t := Timing{key = key}
		for w in words[1:] {
			if n, is := strconv.parse_int(w); is && t.count < HIT_MAX {
				t.leads[t.count] = u16(n)
				t.count += 1
			}
		}
		if t.count > 0 {
			timing_keep(t)
		}
	}
}

@(private = "file")
timing_keep :: proc(t: Timing) {
	for &old in timed.timings {
		if old.key == t.key && old.count != 0 {
			old = t
			return
		}
	}
	timed.timings[timed.next] = t
	timed.next = (timed.next + 1) % TIMING_COUNT
}

@(private = "file")
timed: struct {
	timings:     [TIMING_COUNT]Timing,
	next:        int, // the slot a new key takes
	acting:      bool,
	start:       u32, // GAME_FRAME the action started
	key:         u64,
	learned:     ^Timing, // nil while the action's timing is not known
	learning:    Timing,
	blow:        Blow,
	read:        bool,
	hits:        int, // distinct hit frames so far this action
	last_hit:    u32,
	last_grade:  Timed_Grade,
	chain:       int, // hits timed in a row in this action
	presses:     [PRESS_COUNT]u32,
	press_next:  int,
	result:      Timed_Grade,
	result_till: u32,
}

// Once per game frame, from the frame end (menu_draw.odin).
@(private)
timed_tick :: proc() {
	if !config.battle_timed_attacks && !config.battle_timed_parry {
		return
	}
	frame := cpu.lw(GAME_FRAME)
	if cpu.lhu(PAD_PRESSED) & cpu.lhu(CONFIRM_MASK) != 0 {
		press_note(frame)
	}
	defer timed_art_cue(cue_left(), cpu.lbu(ACTION) < ENEMY_IDS, timed.blow == .Barred, frame)
	acting := cpu.lhu(GAME_MODE) == MODE_BATTLE && cpu.lhu(BATTLE_STATE) == ROUND_ACTION
	if acting && !timed.acting {
		action_start(frame)
	} else if !acting && timed.acting {
		action_end()
	}
}

@(private = "file")
action_start :: proc(frame: u32) {
	if !timed.read {
		timed.read = true
		leads_read(KNOWN_LEADS)
		if data, err := os.read_entire_file(LEADS_FILE, context.temp_allocator); err == nil {
			leads_read(string(data))
		}
	}
	timed.blow = blow_of()
	timed.acting = true
	timed.start = frame
	timed.key = action_key()
	timed.learned = nil
	timed.learning = {key = timed.key}
	timed.hits = 0
	timed.chain = 0
	if .Game in core.trace.active {
		core.tracef(.Game, "timed: actor %d kind %d skill %d starts", cpu.lbu(ACTION), cpu.lbu(ACTION + ACTION_KIND), cpu.lhu(ACTION + ACTION_SKILL))
	}
	for &t in timed.timings {
		if t.key == timed.key && t.count != 0 {
			timed.learned = &t
		}
	}
	if timed.learned == nil && timed.blow != .None && cpu.lbu(ACTION + ACTION_KIND) == KIND_SKILL {
		// Another's: a skill comes much the same from anyone.
		skill := u64(cpu.lhu(ACTION + ACTION_SKILL))
		for &t in timed.timings {
			if t.count != 0 && t.key == skill_key(skill) {
				timed.learned = &t
			}
		}
	}
}

@(private = "file")
action_end :: proc() {
	timed.acting = false
	t := timed.learning
	if t.count == 0 || timed.blow == .None {
		return
	}
	// As it was known: nothing new. A target further off may be hit a little
	// later; the last time is the best guess at the next.
	if l := timed.learned; l != nil {
		same := l.count == t.count
		for lead, i in t.leads[:t.count] {
			same &&= abs(int(l.leads[i]) - int(lead)) <= 1
		}
		if same {
			return
		}
	}
	line := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&line, "%016x", t.key)
	for lead in t.leads[:t.count] {
		fmt.sbprintf(&line, " %d", lead)
	}
	if autoplay_on() {
		name: [8]u8
		actor := cpu.lbu(ACTION)
		for &c, i in name {
			c = u8(cpu.lbu(combatant(actor) + ENEMY_NAME + u32(i)))
		}
		fmt.eprintfln("TEMPO %s # %s %d %d %v %s", strings.to_string(line), actor < ENEMY_IDS ? "" : string(name[:]), cpu.lbu(ACTION + ACTION_KIND), cpu.lhu(ACTION + ACTION_SKILL), timed.blow, timed.learned != nil ? "outro" : "novo")
	}
	timing_keep(t)
	if cpu.lbu(ACTION + ACTION_KIND) == KIND_SKILL {
		t.key = skill_key(u64(cpu.lhu(ACTION + ACTION_SKILL)))
		timing_keep(t)
		fmt.sbprintf(&line, "\n%016x", t.key)
		for lead in t.leads[:t.count] {
			fmt.sbprintf(&line, " %d", lead)
		}
	}
	if file, err := os.open(LEADS_FILE, {.Write, .Create, .Append}); err == nil {
		fmt.fprintln(file, strings.to_string(line))
		os.close(file)
	}
}

// The attacker (character id, or the enemy's marks), kind and skill.
@(private = "file")
action_key :: proc() -> u64 {
	actor := cpu.lbu(ACTION)
	who: u64
	if actor < ENEMY_IDS {
		who = u64(cpu.lbu(party_combatant(actor) + PARTY_CHAR))
	} else {
		who = 14695981039346656037
		for m in ENEMY_MARKS {
			for i in 0 ..< m[1] {
				who = (who ~ u64(cpu.lbu(combatant(actor) + m[0] + i))) * 1099511628211
			}
		}
		who |= 1 << 63 // apart from character ids
	}
	// A plain attack leaves the last skill id in place.
	kind := cpu.lbu(ACTION + ACTION_KIND)
	skill := kind == KIND_ATTACK ? 0 : cpu.lhu(ACTION + ACTION_SKILL)
	return who ~ u64(kind) << 40 ~ u64(skill) << 48
}

// A skill's own key, whoever uses it.
@(private = "file")
skill_key :: proc(skill: u64) -> u64 {
	return 0x5717 << 48 | skill
}

@(private = "file")
press_note :: proc(frame: u32) {
	last := timed.presses[(timed.press_next + PRESS_COUNT - 1) % PRESS_COUNT]
	if last == frame {
		return
	}
	timed.presses[timed.press_next] = frame
	timed.press_next = (timed.press_next + 1) % PRESS_COUNT
}

// From HP_APPLY: the multiplier the press earns this hit on `target`, 1 when
// the hit is not one the options time.
@(private)
timed_rate :: proc(target: u32) -> f64 {
	actor := cpu.lbu(ACTION)
	if !timed.acting || timed.blow == .None {
		return 1
	}
	attack := actor < ENEMY_IDS && target >= ENEMY_IDS
	parry := actor >= ENEMY_IDS && target < ENEMY_IDS
	if !(attack && config.battle_timed_attacks) && !(parry && config.battle_timed_parry) {
		return 1
	}
	frame := cpu.lw(GAME_FRAME)
	// One judgement per hit frame; an attack on several targets at once
	// shares it.
	if timed.hits == 0 || frame != timed.last_hit {
		if cpu.lhu(PAD_PRESSED) & cpu.lhu(CONFIRM_MASK) != 0 {
			press_note(frame)
		}
		from := frame - TIMED_CUE + 1
		if timed.hits > 0 {
			from = max(from, timed.last_hit + 1)
		}
		before: int
		timed.last_grade, before = judge(from, frame)
		if timed.learning.count < HIT_MAX {
			timed.learning.leads[timed.learning.count] = u16(frame - timed.start)
			timed.learning.count += 1
		}
		timed.hits += 1
		timed.last_hit = frame
		timed.result = timed.last_grade
		timed.result_till = frame + RESULT_FRAMES
		// Nobody was told of the first of its kind: nothing was missed.
		if timed.blow == .Barred {
			timed.last_grade = .Miss
			timed_art_barred()
		} else if timed.last_grade != .Miss || timed.learned != nil {
			timed_art_result(timed.last_grade, before >= 0, attack)
			timed.chain = timed.last_grade == .Miss ? 0 : timed.chain + 1
			if timed.last_grade != .Miss {
				impact_timed(target, attack, timed.last_grade == .Perfect, timed.chain)
			}
		}
		if .Game in core.trace.active {
			core.tracef(.Game, "timed: actor %d target %d hit at +%d, press %d before, %v", actor, target, frame - timed.start, before, timed.last_grade)
		}
	}
	switch timed.last_grade {
	case .Perfect:
		return ATTACK_PERFECT if attack else PARRY_PERFECT
	case .Good:
		return ATTACK_GOOD if attack else PARRY_GOOD
	case .Miss:
	}
	return 1
}

// Whether the blow that just landed was a perfect attack, for its number.
@(private)
timed_perfect_now :: proc() -> bool {
	return timed.acting && timed.hits > 0 && timed.last_grade == .Perfect && cpu.lw(GAME_FRAME) - timed.last_hit <= 1 && cpu.lbu(ACTION) < ENEMY_IDS && config.battle_timed_attacks
}

// The first press in from..hit grades the hit; also returns how many frames
// before the hit it came, -1 for none.
@(private = "file")
judge :: proc(from, hit: u32) -> (Timed_Grade, int) {
	first: Maybe(u32)
	for p in timed.presses {
		if p - from <= hit - from && (first == nil || p < first.?) {
			first = p
		}
	}
	p, ok := first.?
	switch {
	case !ok:
		return .Miss, -1
	case hit - p < TIMED_PERFECT:
		return .Perfect, int(hit - p)
	case hit - p < TIMED_PERFECT + TIMED_GOOD:
		return .Good, int(hit - p)
	}
	return .Miss, int(hit - p)
}

@(private)
timed_draws :: proc() -> bool {
	if !config.battle_timed_attacks && !config.battle_timed_parry {
		return false
	}
	if timed_art_on() {
		return false
	}
	return cpu.lw(GAME_FRAME) < timed.result_till || cue_left() >= 0
}

// For autoplay's `pulse qte`.
@(private)
timed_acting :: proc() -> bool {
	return timed.acting
}

@(private)
timed_cue_left :: proc() -> int {
	return cue_left()
}

// Frames until the action's next learned hit, -1 when no cue is due.
@(private = "file")
cue_left :: proc() -> int {
	if !timed.acting || timed.learned == nil || timed.blow == .None {
		return -1
	}
	actor := cpu.lbu(ACTION)
	if actor < ENEMY_IDS ? !config.battle_timed_attacks : !config.battle_timed_parry {
		return -1
	}
	now := int(cpu.lw(GAME_FRAME) - timed.start)
	for lead in timed.learned.leads[:timed.learned.count] {
		left := int(lead) - now
		if left >= 0 && left < TIMED_CUE {
			return left
		}
	}
	return -1
}

@(private)
timed_draw :: proc() {
	if left := cue_left(); left >= 0 {
		cue_square(CUE_HALF, CUE_YELLOW)
		cue_square(CUE_HALF + left * CUE_STEP, CUE_WHITE)
	}
	if cpu.lw(GAME_FRAME) < timed.result_till && timed.result != .Miss {
		text := tr(GRADE_TEXT[timed.result])
		menu_text(CUE_X - menu_text_width(text) / 2, CUE_Y + CUE_HALF + 4, text, MENU_YELLOW if timed.result == .Perfect else MENU_WHITE)
	}
}

// A square outline of four flat lines.
@(private = "file")
cue_square :: proc(half: int, colour: u32) {
	l, t, r, b := CUE_X - half, CUE_Y - half, CUE_X + half, CUE_Y + half
	cue_line(l, t, r, t, colour)
	cue_line(r, t, r, b, colour)
	cue_line(r, b, l, b, colour)
	cue_line(l, b, l, t, colour)
}

@(private = "file")
cue_line :: proc(x0, y0, x1, y1: int, colour: u32) {
	LINE_TAG :: 0x03000000
	LINE :: 0x40000000
	LINE_BYTES :: 0x10
	prim := cpu.lw(SPRITE_PACKETS)
	cpu.sw(prim, LINE_TAG)
	cpu.sw(prim + 4, LINE | colour)
	cpu.sw(prim + 8, u32(x0) & 0xffff | u32(y0) << 16)
	cpu.sw(prim + 12, u32(x1) & 0xffff | u32(y1) << 16)
	game_routine(PRIM_COMMIT, {1, LINE_BYTES, 0, 0, 0})
}
