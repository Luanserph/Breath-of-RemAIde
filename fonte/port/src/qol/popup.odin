// Battle damage numbers.
//
// The battle overlay (BWORLD/AREABnnn.EMI, overlay 0x32 at 0x801aa000) shows
// every number and short message that pops up over a combatant through
// POPUP_SPAWN(target, kind, value), which takes a free entry from the popup
// pool and starts its rise-and-fade animation. The popup tick draws `kind`
// as:
//   0x00 : `value` alone in digits (damage, or a heal when negative)
//   0x80 : the same with a marker drawn beside it
//   other: a message from the system text, with `value` formatted into it
//          where the message has a number (misses, status changes, ...)
//
// POPUP_TICK runs once per popup per frame: it steps the popup's animation
// through the state handlers in POPUP_STATES (indexed by phase +3 and step +1;
// the handlers move the popup, consume rand() and free it when done), then
// draws it. With `damage_numbers` off, number popups are still spawned and
// animated exactly as the game does, so battle timing and the random number
// sequence are unchanged; only their drawing is skipped. Messages still appear.
//
// With HD art the figures burst out larger than life and settle, a little
// larger the more they are worth, red when the party takes the blow and gold
// for a perfect attack (popup_burst).
//
// With quick idle (quick_battle.odin), a number whose settle is all the round
// still waits on runs the rest of its state handlers at once after this
// frame's draw, so it is freed and the round moves on.
package qol

import "core:fmt"

import cpu "ps:psx/cpu"

import "ps:core"
import render "ps:psx/render"

@(private = "file")
POPUP_TICK :: 0x801af9d8 // a0 = popup
@(private = "file")
POPUP_STATES :: 0x801aa314 // [3][3] handler addresses, by phase then step
@(private = "file")
POPUP_PHASES :: 3
@(private)
POPUP_STEP :: 0x1 // u8
@(private = "file")
POPUP_TARGET :: 0x2 // u8
@(private)
POPUP_PHASE :: 0x3 // u8
@(private)
POPUP_KIND :: 0x4 // u8
@(private = "file")
POPUP_VALUE :: 0x8 // i32

@(private)
POPUP_NUMBER :: 0x00
@(private)
POPUP_NUMBER_MARKED :: 0x80

// Longest popup life in game frames is ~29; a bound for finishing one.
@(private = "file")
MAX_POPUP_STEPS :: 64

@(private = "file")
POPUPS_AT :: 0x801caab0
@(private = "file")
POPUPS_MOST :: 24
@(private = "file")
POPUP_SIZE :: 0x10
@(private = "file")
PARTY_TARGETS :: 6 // targets below are the party's
// Where the next packet of text goes.
@(private = "file")
TEXT_PACKETS :: 0x80116cc0

// Where each fighter stands on the screen (s16 x, y at +8, +10; the target's
// from the ninth on), as the popups' handlers read it.
@(private = "file")
ACTOR_SPOTS :: 0x8011db9c
@(private = "file")
ACTOR_SPOT_SIZE :: 24

// How much larger a figure is drawn, by the frames since it sprang out.
@(private = "file")
BURST := [?]f32{0.75, 1.36, 1.30, 1.21, 1.13, 1.07, 1.03, 1.0}

@(private = "file")
popup: struct {
	tick: cpu.Func_Proc,
	age:  [POPUPS_MOST]int,
	gold: [POPUPS_MOST]bool, // of a perfect attack (timed.odin)
}

@(private)
popup_init :: proc() -> bool {
	original, ok := cpu.hook_overlay(POPUP_TICK, SLOT_MENU, BATTLE_ID, popup_tick)
	if !ok {
		fmt.eprintf("qol: battle function %08x not found\n", POPUP_TICK)
		return false
	}
	popup.tick = original
	return true
}

// The size of the HD letters, a little smaller in battle.
@(private)
letters_vblank :: proc() {
	render.hd_text = f32(config.window_letters) * (cpu.lhu(GAME_MODE) == MODE_BATTLE ? 0.95 : 1)
}

// Animate a number popup without drawing it; anything else runs as usual.
@(private = "file")
popup_tick :: proc() {
	c := &cpu.state
	p := c.r[4]
	kind := cpu.lbu(p + POPUP_KIND)
	number := kind == POPUP_NUMBER || kind == POPUP_NUMBER_MARKED
	if config.battle_damage_numbers || !number {
		slot := int(p - POPUPS_AT) / POPUP_SIZE
		fresh := cpu.lbu(p + POPUP_PHASE) == 0 && cpu.lbu(p + POPUP_STEP) == 0
		target, value := cpu.lbu(p + POPUP_TARGET), i32(cpu.lw(p + POPUP_VALUE))
		lo := cpu.lw(TEXT_PACKETS)
		popup.tick()
		if slot >= 0 && slot < POPUPS_MOST {
			popup.age[slot] = fresh ? 0 : popup.age[slot] + 1
			if fresh {
				popup.gold[slot] = number && value > 0 && target >= PARTY_TARGETS && timed_perfect_now()
			}
			popup_burst(lo, cpu.lw(TEXT_PACKETS), popup.age[slot], number, target < PARTY_TARGETS, value, popup.gold[slot])
			if fresh && number && value != 0 && config.window_hit_effects {
				spot := ACTOR_SPOTS + u32(target + 8) * ACTOR_SPOT_SIZE
				impact_add({f32(i16(cpu.lhu(spot + 8))) + 9, f32(i16(cpu.lhu(spot + 10))) + 6}, value, target < PARTY_TARGETS)
			}
		}
	} else {
		phase, step := cpu.lbu(p + POPUP_PHASE), cpu.lbu(p + POPUP_STEP)
		if .Game in core.trace.active && phase == 0 && step == 0 {
			core.tracef(.Game, "popup: hidden kind %02x target %d value %d",
				kind, cpu.lbu(p + POPUP_TARGET), i32(cpu.lw(p + POPUP_VALUE)))
		}
		popup_step(p)
	}
	if number && quick_idle() {
		popup_finish(p)
	}
}

// Tell the renderer how large to draw the packets lo ..< hi of a popup.
@(private = "file")
popup_burst :: proc(lo, hi: u32, age: int, number, party: bool, value: i32, gold: bool) {
	if hi <= lo || hi - lo > 0x1000 {
		return
	}
	a, b := [2]f32{max(f32), max(f32)}, [2]f32{min(f32), min(f32)}
	for at := lo; at < hi; at += 4 * (cpu.lbu(at + 3) + 1) {
		if cpu.lbu(at + 7) &~ 3 != 0x64 {
			continue
		}
		corner := [2]f32{f32(i16(cpu.lhu(at + 8))), f32(i16(cpu.lhu(at + 10)))}
		size := [2]f32{f32(cpu.lhu(at + 16)), f32(cpu.lhu(at + 18))}
		a = {min(a.x, corner.x), min(a.y, corner.y)}
		b = {max(b.x, corner.x + size.x), max(b.y, corner.y + size.y)}
	}
	if b.x <= a.x {
		return
	}
	scale := BURST[clamp(age, 0, len(BURST) - 1)]
	tint := [3]f32{1, 1, 1}
	if number {
		worth := abs(value)
		scale *= worth >= 1000 ? 1.04 : worth >= 100 ? 0.97 : 0.90
		if party && value > 0 {
			tint = {1, 0.56, 0.50}
		} else if gold {
			tint = {1, 0.80, 0.36}
		}
	} else {
		scale = 1 + (scale - 1) * 0.5
	}
	render.hd_pop_add(lo, hi, a, b, scale, tint)
}

// Run one animation step of popup p without drawing it.
@(private = "file")
popup_step :: proc(p: u32) {
	c := &cpu.state
	phase, step := cpu.lbu(p + POPUP_PHASE), cpu.lbu(p + POPUP_STEP)
	if phase >= POPUP_PHASES {
		return
	}
	ra := c.r[31]
	c.r[4] = p
	cpu.call(cpu.lw(POPUP_STATES + (phase * POPUP_PHASES + step) * 4))
	c.r[31] = ra
}

// Step popup p until its handlers free it.
@(private = "file")
popup_finish :: proc(p: u32) {
	for n in 0 ..< MAX_POPUP_STEPS {
		if cpu.lbu(p) & POPUP_ACTIVE == 0 {
			if .Game in core.trace.active {
				core.tracef(.Game, "quick idle: popup %08x finished, %d steps cut", p, n)
			}
			return
		}
		popup_step(p)
	}
	fmt.eprintf("qol: popup %08x still active after %d steps\n", p, MAX_POPUP_STEPS)
}
