// What a blow looks like where it lands (not a game feature): sparks fly, the
// spot flashes and the picture jolts, the more the blow is worth; lights rise
// from who is healed. All of it is laid on the scene's finish
// (ambience.odin), so the game's own strike is drawn as it always was. One
// struck or parried in time (timed.odin) sends out a ring, the lens closes in
// on it and time holds a moment. Like
// the air's particles, it follows from the time alone.
package qol

import "core:math"
import "core:math/linalg"

import cpu "ps:psx/cpu"
import host "ps:psx/host"
import render "ps:psx/render"

@(private = "file")
Blow :: struct {
	at:      [2]f32, // on the screen
	seconds: f32, // when, on the view's clock
	force:   f32, // 0 .. 1
	heal:    bool,
	party:   bool, // who takes it
	set:     bool,
}

@(private = "file")
blows: struct {
	all:  [12]Blow,
	next: int,
}

@(private = "file")
SPARKS_S :: 0.42
@(private = "file")
HEAL_S :: 1.1
@(private = "file")
FLASH_S :: 0.20
@(private = "file")
JOLT_S :: 0.26

// A number `value` sprang out of a target at `at` (below 0 heals).
@(private)
impact_add :: proc(at: [2]f32, value: i32, party: bool) {
	if value == 0 {
		return
	}
	worth := f32(abs(value))
	blows.all[blows.next] = {
		at      = at,
		seconds = view_seconds(),
		force   = clamp(math.log10(worth + 1) / 3.6, 0.15, 1),
		heal    = value < 0,
		party   = party,
		set     = true,
	}
	blows.next = (blows.next + 1) % len(blows.all)
}

// The last blow struck or parried in time (timed.odin).
@(private = "file")
great: struct {
	set, attack, perfect: bool,
	at:      [2]f32,
	seconds: f32,
	chain:   int, // how many in a row, in one action
	hold:    int, // vblanks time still holds
}

@(private = "file")
GREAT_S :: 0.55
// How long time holds at a perfect one, in vblanks of the slowed clock, and
// how slow it runs then.
@(private = "file")
HOLD_VBLANKS :: 5
@(private = "file")
HOLD_SPEED :: 0.3

// A blow at `target` was timed: the chain-th in a row.
@(private)
impact_timed :: proc(target: u32, attack, perfect: bool, chain: int) {
	if !config.window_hit_effects || !render.finish_on {
		return
	}
	spot := ACTOR_SPOTS + (target + 8) * ACTOR_SPOT_SIZE
	great.set, great.attack, great.perfect, great.chain = true, attack, perfect, chain
	great.at = {f32(i16(cpu.lhu(spot + 8))) + 9, f32(i16(cpu.lhu(spot + 10))) + 6}
	great.seconds = view_seconds()
	great.hold = perfect ? HOLD_VBLANKS : 0
	title_sound(perfect ? (attack ? .Struck : .Parried) : .Blocked)
}

// Once a vblank: how fast time runs, for the weight of a perfect blow.
@(private)
impact_pace :: proc() -> f64 {
	if great.hold <= 0 {
		return 1
	}
	great.hold -= 1
	return great.hold > 0 && host.turbo == 1 ? HOLD_SPEED : 1
}

// Lay it on the look.
@(private)
impact_great :: proc(l: ^render.Finish_Look, seconds: f32) {
	t := seconds - great.seconds
	if !great.set || t < -0.1 || t > GREAT_S {
		great.set = great.set && t >= -0.1 && t <= GREAT_S
		return
	}
	t = max(t, 0)
	k := 1 - t / GREAT_S
	more := 1 + 0.18 * f32(min(great.chain - 1, 4))
	open := 1 - math.pow(1 - t / GREAT_S, 2.6)
	l.punched, l.punch = true, great.at
	l.ring = 8 + (great.perfect ? f32(64) : 38) * more * open
	l.ring_wide = (great.perfect ? f32(2.2) : 1.5) + 3.5 * open
	l.ring_light = (great.attack ? [3]f32{1.5, 1.02, 0.42} : [3]f32{0.55, 1.05, 1.6}) * (great.perfect ? f32(1.25) : 0.55) * k * k
	l.ring_bend = (great.perfect ? f32(5) : 2) * k
	if !great.perfect {
		return
	}
	// In at once, out slowly.
	near := min(t / 0.04, 1) * math.pow(k, 1.6)
	l.zoom = 0.075 * more * near
	l.dim, l.dim_reach = 0.5 * near, 150
	l.flash, l.flash_reach = great.at, 58 * more
	l.flash_light += (great.attack ? [3]f32{1.6, 1.15, 0.6} : [3]f32{0.7, 1.15, 1.7}) * max(1 - t / 0.18, 0) * 0.55
}

// Lay the blows standing at `seconds` on the look, their sparks into parts
// from n on; how many there are then.
@(private)
impact_look :: proc(l: ^render.Finish_Look, parts: []render.Finish_Part, n: int, seconds: f32) -> int {
	n := n
	for &b, which in blows.all {
		t := seconds - b.seconds
		if !b.set || t < -0.1 || t > HEAL_S {
			b.set = b.set && t >= -0.1 && t <= HEAL_S
			continue
		}
		t = max(t, 0)
		if b.heal {
			for i in 0 ..< 26 {
				p, q := seed(u32(i), u32(which) + 900), seed(u32(i), u32(which) + 950)
				k := t / HEAL_S - p.z * 0.35
				if k <= 0 || k >= 1 || n == len(parts) {
					continue
				}
				parts[n] = {
					at     = b.at + {(p.x - 0.5) * 34 + 3 * math.sin(t * 5 + q.x * 6), 18 - k * (34 + 22 * p.y)},
					radius = 1.0 + 1.6 * q.y,
					light  = [3]f32{0.35, 1.25, 0.55} * math.sin(k * math.PI) * 1.3,
				}
				n += 1
			}
			continue
		}
		if k := 1 - t / FLASH_S; k > 0 {
			l.flash, l.flash_reach = b.at, 34 + 46 * b.force
			l.flash_light += (b.party ? [3]f32{1.5, 0.62, 0.42} : [3]f32{1.35, 1.12, 0.78}) * k * k * (0.7 + 1.5 * b.force)
		}
		if k := 1 - t / JOLT_S; k > 0 && (b.party || b.force > 0.5) {
			reach := (b.party ? f32(2.6) : 1.9) * b.force * k * k
			l.shake += {math.sin(t * 95) * reach, math.cos(t * 78) * reach * 0.7}
		}
		if t > SPARKS_S {
			continue
		}
		for i in 0 ..< int(10 + 22 * b.force) {
			p, q := seed(u32(i), u32(which) + u32(b.seconds * 30) + 300), seed(u32(i), u32(which) + u32(b.seconds * 30) + 340)
			life := SPARKS_S * (0.45 + 0.55 * p.z)
			if t > life || n == len(parts) {
				continue
			}
			angle := p.x * 2 * math.PI
			go := [2]f32{math.cos(angle), math.sin(angle) * 0.8 - 0.35} * (70 + 170 * p.y) * (0.6 + 0.6 * b.force)
			// Slowed by the air, drawn down.
			drag := (1 - math.exp(-6 * t)) / 6
			at := b.at + go * drag + {0, 95 * t * t}
			way := go * math.exp(-6 * t) + {0, 190 * t}
			speed := linalg.length(way)
			k := 1 - t / life
			hot := linalg.lerp([3]f32{1.3, 0.42, 0.10}, [3]f32{1.5, 1.35, 1.0}, [3]f32{k, k, k})
			parts[n] = {
				at     = at,
				radius = 0.55 + 0.5 * q.y,
				light  = hot * math.sqrt(k) * 1.5,
				shape  = .Streak,
				way    = speed > 1 ? way / speed : {1, 0},
				long   = 2 + speed * 0.055,
			}
			n += 1
		}
	}
	return n
}
