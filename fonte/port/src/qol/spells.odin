// What spells do to the place they are cast in (not a game feature). Their
// own drawing is the game's; what it gives off lights the arena, the fighters
// and the ground round it (render.cast_light), the day dims a little while it
// lasts, and fire, ice and lightning leave their mark under who they hit:
// embers in burnt ground, frost, the last of the current. All of it follows
// the hit effects' option.
package qol

import "core:math"
import "core:math/linalg"

import cpu "ps:psx/cpu"
import render "ps:psx/render"

// Not ready to be shown yet: marks and lights are still being tuned.
@(private)
SPELLS_ON :: false

@(private = "file")
ACTION_KIND :: 0x8011e0c1 // u8: 4 a spell
@(private = "file")
ACTION_MAGIC :: 4
@(private = "file")
ACTION_ID :: 0x8011e0c2 // u16
@(private = "file")
SKILL_BITS :: 6 // u8 of the skill's data: fire, wind, water, earth, holy

// How bright packet pixels full of light are to be for most of a light.
@(private = "file")
FULL :: 1500
// Two cells of light nearer than this are one.
@(private = "file")
NEAR :: 52
@(private = "file")
DIM :: 0.20

@(private = "file")
Lit :: struct {
	at:    [2]f32,
	z:     f32,
	light: [3]f32,
	force: f32,
}

@(private = "file")
Mark :: struct {
	set:     bool,
	at:      [3]f32,
	seconds: f32,
	kind:    render.Mark_Kind,
	radius:  f32,
	seed:    f32,
}

@(private = "file")
spells: struct {
	lit:   [render.FINISH_CASTS]Lit,
	dim:   f32,
	last:  f32, // the view's clock
	marks: [render.FINISH_MARKS]Mark,
	next:  int,
}

@(private = "file")
MARK_S := [render.Mark_Kind]f32 {
	.Scorch = 5.5,
	.Frost  = 6.5,
	.Bolt   = 3.6,
}

// A blow of `value` landed at `at` (packet pixels): a spell of an element
// leaves its mark on the ground there.
@(private)
spells_hit :: proc(at: [2]f32, value: i32) {
	if value <= 0 || !config.window_hit_effects || cpu.lbu(ACTION_KIND) != ACTION_MAGIC {
		return
	}
	skill := u32(cpu.lhu(ACTION_ID))
	if skill >= 256 {
		return
	}
	bits := cpu.lbu(SKILL_DATA + skill * 12 + SKILL_BITS)
	power := f32(cpu.lbu(SKILL_DATA + skill * 12 + 3))
	kind: render.Mark_Kind
	switch {
	case bits & 1 != 0:
		kind = .Scorch
	case bits & 6 == 6:
		kind = .Bolt
	case bits & 4 != 0:
		kind = .Frost
	case:
		return
	}
	place, ok := view_ground(at + {0, 14})
	if !ok {
		return
	}
	q := &spells.marks[spells.next]
	spells.next = (spells.next + 1) % len(spells.marks)
	q^ = {
		set     = true,
		at      = place,
		seconds = view_seconds(),
		kind    = kind,
		radius  = 70 + 60 * clamp(power / 80, 0, 1),
		seed    = f32(spells.next) * 1.37 + f32(skill) * 0.31,
	}
}

// Lay the light and the marks on the look, their particles into parts from n
// on; how many there are then.
@(private)
spells_look :: proc(l: ^render.Finish_Look, parts: []render.Finish_Part, n: int, seconds: f32) -> int {
	s := &spells
	n := n
	step := seconds - s.last
	s.last = seconds
	if step < 0 || step > 1 {
		// Another battle's.
		s.lit, s.dim, s.marks = {}, 0, {}
		step = 0
	}
	cells := render.cast_take()
	now: [render.FINISH_CASTS]Lit
	count := 0
	for count < len(now) {
		best := -1
		for c, i in cells {
			if c.e > (best < 0 ? 30 : cells[best].e) {
				best = i
			}
		}
		if best < 0 {
			break
		}
		sum := cells[best]
		cells[best] = {}
		mid := sum.at / sum.e
		for &c in cells {
			if c.e > 0 && linalg.length(c.at / c.e - mid) < NEAR {
				sum.light += c.light
				sum.at += c.at
				sum.z += c.z
				sum.e += c.e
				c = {}
			}
		}
		most := max(sum.light.r, sum.light.g, sum.light.b, 1e-3)
		force := 1 - math.exp(-most / FULL)
		now[count] = {sum.at / sum.e, sum.z / sum.e, sum.light / most * force, force}
		count += 1
	}
	// Each goes on from the one that stood nearest, so that none flickers.
	up, down := 1 - math.exp(-step * 26), 1 - math.exp(-step * 9)
	taken: [render.FINISH_CASTS]bool
	most: f32
	for &o in s.lit {
		to := -1
		if o.force > 0.004 {
			for q, i in now[:count] {
				if !taken[i] && linalg.length(q.at - o.at) < NEAR * 1.3 && (to < 0 || linalg.length(q.at - o.at) < linalg.length(now[to].at - o.at)) {
					to = i
				}
			}
		}
		if to < 0 {
			o.light *= 1 - down
			o.force *= 1 - down
			continue
		}
		taken[to] = true
		q := now[to]
		k := q.force > o.force ? up : down
		o = {o.at + (q.at - o.at) * up, o.z + (q.z - o.z) * up, o.light + (q.light - o.light) * k, o.force + (q.force - o.force) * k}
	}
	for q, i in now[:count] {
		if taken[i] {
			continue
		}
		for &o in s.lit {
			if o.force <= 0.004 {
				o = q
				o.light *= up
				o.force *= up
				break
			}
		}
	}
	for o in s.lit {
		if o.force <= 0.004 {
			continue
		}
		l.casts[l.cast_n] = {
			at    = o.at,
			z     = o.z,
			reach = 260 + 420 * o.force,
			light = o.light * 1.5,
		}
		l.cast_n += 1
		most = max(most, o.force)
	}
	// The day gives way to a spell of the elements alone, not to every glint.
	if cpu.lbu(ACTION_KIND) != ACTION_MAGIC || cpu.lbu(SKILL_DATA + u32(cpu.lhu(ACTION_ID) & 255) * 12 + SKILL_BITS) & 0x1f == 0 {
		most = 0
	}
	most = math.smoothstep(f32(0.12), f32(0.7), most)
	s.dim += (most - s.dim) * (1 - math.exp(-step * (most > s.dim ? 7 : 2.5)))
	l.day *= 1 - DIM * s.dim
	for &q, which in s.marks {
		t := seconds - q.seconds
		long := MARK_S[q.kind]
		if !q.set || t < -0.1 || t > long {
			q.set = q.set && t >= -0.1 && t <= long
			continue
		}
		t = max(t, 0)
		k := t / long
		l.marks[l.mark_n] = {
			at     = q.at,
			radius = q.radius * (0.55 + 0.45 * min(t / 0.22, 1)),
			kind   = q.kind,
			heat   = math.pow(1 - k, q.kind == .Bolt ? 2.4 : 1.5),
			keep   = min(t / 0.10, 1) * (1 - math.smoothstep(f32(0.6), f32(1), k)),
			seed   = q.seed,
		}
		l.mark_n += 1
		n = mark_parts(q, t, which, l, parts, n)
	}
	return n
}

@(private = "file")
mark_parts :: proc(q: Mark, t: f32, which: int, l: ^render.Finish_Look, parts: []render.Finish_Part, n: int) -> int {
	n := n
	salt := u32(which) * 40 + u32(q.seconds * 30) + 2000
	put :: proc(l: ^render.Finish_Look, w: [3]f32) -> (at: [2]f32, z, zoom: f32) {
		v: [3]f32
		for r in 0 ..< 3 {
			v[r] = l.rot[r][0] * w.x + l.rot[r][1] * w.y + l.rot[r][2] * w.z + l.tr[r]
		}
		if v.z < 40 {
			return {}, 0, 0
		}
		zoom = l.h / v.z
		return l.of + v.xy * zoom, v.z, zoom
	}
	switch q.kind {
	case .Scorch:
		// Embers go up from it, swaying, for as long as it is hot.
		for i in 0 ..< 34 {
			if n == len(parts) {
				break
			}
			a, b := seed(u32(i), salt), seed(u32(i), salt + 1)
			life := 0.9 + 1.3 * a.z
			from := b.z * 2.6
			k := (t - from) / life
			if k <= 0 || k >= 1 {
				continue
			}
			turn := a.x * 2 * math.PI
			r := q.radius * 0.8 * math.sqrt(a.y)
			w := q.at + {math.cos(turn) * r + 14 * math.sin(t * 3 + b.x * 6), -(20 + 190 * b.y) * k, math.sin(turn) * r + 10 * math.cos(t * 2.3 + b.y * 6)}
			at, z, zoom := put(l, w)
			if zoom <= 0 {
				continue
			}
			parts[n] = {
				at     = at,
				z      = z,
				radius = max((2.0 + 2.4 * b.x) * zoom, 0.5),
				light  = linalg.lerp([3]f32{2.4, 0.55, 0.10}, [3]f32{2.6, 1.5, 0.5}, [3]f32{1 - k, 1 - k, 1 - k}) * math.sin(k * math.PI),
			}
			n += 1
		}
	case .Frost:
		// Shards fly at first; then glitter hangs over it and sinks.
		for i in 0 ..< 40 {
			if n == len(parts) {
				break
			}
			a, b := seed(u32(i), salt), seed(u32(i), salt + 1)
			turn := a.x * 2 * math.PI
			if i < 18 {
				life := 0.35 + 0.35 * a.z
				if t > life {
					continue
				}
				go := [3]f32{math.cos(turn) * (120 + 260 * a.y), -(180 + 260 * b.x), math.sin(turn) * (120 + 260 * a.y)}
				w := q.at + go * t + {0, 520 * t * t, 0}
				at, z, zoom := put(l, w)
				ahead, _, _ := put(l, w + (go + {0, 1040 * t, 0}) * 0.02)
				way := ahead - at
				if zoom <= 0 || linalg.length(way) < 1e-3 {
					continue
				}
				parts[n] = {
					at     = at,
					z      = z,
					radius = max((2.6 + 2.4 * b.y) * zoom, 0.5),
					way    = linalg.normalize(way),
					long   = 4.5,
					shape  = .Streak,
					light  = [3]f32{0.8, 1.35, 1.9} * (1 - t / life),
				}
				n += 1
				continue
			}
			life := 1.6 + 1.8 * a.z
			k := (t - 0.1 - b.z * 1.4) / life
			if k <= 0 || k >= 1 {
				continue
			}
			r := q.radius * 1.05 * math.sqrt(a.y)
			w := q.at + {math.cos(turn + k) * r, -(30 + 130 * b.x) * (1 - 0.7 * k), math.sin(turn + k) * r}
			at, z, zoom := put(l, w)
			if zoom <= 0 {
				continue
			}
			twinkle := 0.35 + 0.65 * max(math.sin(t * (5 + 6 * b.y) + a.x * 40), 0)
			parts[n] = {
				at     = at,
				z      = z,
				radius = max((1.8 + 1.8 * b.y) * zoom, 0.45),
				light  = [3]f32{0.75, 1.15, 1.6} * math.sin(k * math.PI) * twinkle,
			}
			n += 1
		}
	case .Bolt:
		// Sparks jump off the ground and fall back.
		for i in 0 ..< 30 {
			if n == len(parts) {
				break
			}
			a, b := seed(u32(i), salt), seed(u32(i), salt + 1)
			life := 0.35 + 0.45 * a.z
			k := (t - b.z * 0.9) / life
			if k <= 0 || k >= 1 {
				continue
			}
			s := k * life
			turn := a.x * 2 * math.PI
			go := [3]f32{math.cos(turn) * (60 + 220 * a.y), -(140 + 300 * b.x), math.sin(turn) * (60 + 220 * a.y)}
			w := q.at + go * s + {0, 620 * s * s, 0}
			at, z, zoom := put(l, w)
			ahead, _, _ := put(l, w + (go + {0, 1240 * s, 0}) * 0.02)
			way := ahead - at
			if zoom <= 0 || linalg.length(way) < 1e-3 {
				continue
			}
			parts[n] = {
				at     = at,
				z      = z,
				radius = max(1.9 * zoom, 0.45),
				way    = linalg.normalize(way),
				long   = 5 + 3 * b.y,
				shape  = .Streak,
				light  = [3]f32{1.1, 1.35, 2.2} * (1 - k) * 1.2,
			}
			n += 1
		}
	}
	return n
}
