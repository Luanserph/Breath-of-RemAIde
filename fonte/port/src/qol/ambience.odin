// What the scene's finish is told of the scene (render finish.odin): the
// view it was drawn from, the map's light (light.odin), the lens, and what
// floats in the air. The particles stand in the world: each has a place that
// follows from its number and the time alone, wrapped into a box round the
// party, so pictures between two frames, or a scene held still by photo
// mode, need nothing remembered.
//
// The air suits the map (ambience_map.odin's table): leaves come down in the
// woods, sand runs over the desert, embers rise by the lava, it snows on the
// mountain, lights go up in the old tombs. Each kind has its own shape and
// way of moving, not just its colour. The hour, the party's choice of
// weather (window.weather) and the game's own rain change it.
package qol

import "core:math"
import "core:slice"
import "core:math/linalg"

import cpu "ps:psx/cpu"
import gte "ps:psx/gte"
import io "ps:psx/io"
import render "ps:psx/render"

// The hour the scene is lit for, outdoors.
@(private)
Time_Of_Day :: enum u8 {
	Map,
	Dawn,
	Day,
	Dusk,
	Night,
	Cycle,
}
@(private)
TIME_OF_DAY_KEYS := [Time_Of_Day]string {
	.Map   = "map",
	.Dawn  = "dawn",
	.Day   = "day",
	.Dusk  = "dusk",
	.Night = "night",
	.Cycle = "cycle",
}
@(private)
TIME_OF_DAY_TEXT := [Time_Of_Day]string {
	.Map   = "Map's",
	.Dawn  = "Dawn",
	.Day   = "Day",
	.Dusk  = "Dusk",
	.Night = "Night",
	.Cycle = "Cycle",
}
@(private)
TIME_OF_DAY_PT := [Time_Of_Day]string {
	.Map   = "Do mapa",
	.Dawn  = "Amanhecer",
	.Day   = "Dia",
	.Dusk  = "Entardecer",
	.Night = "Noite",
	.Cycle = "Ciclo",
}

// An hour: the light over everything, the sun's colour, how much of a
// night it is.
@(private = "file")
Hour :: struct {
	day, sun: [3]f32,
	night:    f32,
}

@(private = "file")
HOURS := [Time_Of_Day]Hour {
	.Map   = {1, {1.0, 0.90, 0.74}, 0},
	.Dawn  = {{0.98, 0.78, 0.76}, {1.0, 0.72, 0.58}, 0.15},
	.Day   = {{1.02, 1.0, 0.96}, {1.0, 0.92, 0.78}, 0},
	.Dusk  = {{1.08, 0.68, 0.46}, {1.0, 0.56, 0.28}, 0.2},
	.Night = {{0.17, 0.26, 0.52}, {0.42, 0.56, 1.0}, 1},
	.Cycle = {},
}

// The day's round: each hour's middle, as a share of it, by day's length.
@(private = "file")
DAY_SECONDS :: 24 * 60
@(private = "file")
ROUND := [?]struct {
	at:   f32,
	hour: Time_Of_Day,
}{{0, .Day}, {0.38, .Day}, {0.50, .Dusk}, {0.62, .Night}, {0.84, .Night}, {0.93, .Dawn}, {1, .Day}}

@(private = "file")
hour_now :: proc(seconds: f32) -> Hour {
	if config.window_time_of_day != .Cycle {
		return HOURS[config.window_time_of_day]
	}
	t := math.mod(seconds, DAY_SECONDS) / DAY_SECONDS
	for r, i in ROUND[1:] {
		if t <= r.at {
			was := ROUND[i]
			a, b := HOURS[was.hour], HOURS[r.hour]
			k := math.smoothstep(was.at, r.at, t)
			return {linalg.lerp(a.day, b.day, [3]f32{k, k, k}), linalg.lerp(a.sun, b.sun, [3]f32{k, k, k}), math.lerp(a.night, b.night, k)}
		}
	}
	return HOURS[.Day]
}

// The hour's light as last put on the scene: its average colour has it.
@(private = "file")
day_was := [3]f32{1, 1, 1}

@(private = "file")
map_was: u32
// The farthest a pixel's own depth says (render HI_DEPTH).
@(private = "file")
DEPTH_MOST :: 63 * 64

@(private = "file")
View :: struct {
	rot:     [3][3]f32,
	tr:      [3]f32,
	h:       f32,
	of:      [2]f32,
	// The depth in focus, and whether the port's own camera made the view.
	focus:   f32,
	ours:    bool,
	seconds: f32,
	stamp:   u64,
}

// The view last built: the game's frame's, and a frozen-time pass's.
@(private = "file")
views: [2]View

// Vblanks a view stands for the picture walked after it.
@(private = "file")
VIEW_VBLANKS :: 6
@(private = "file")
FRAMES_PER_S :: 30
@(private = "file")
MODE_FIELD :: 2
@(private = "file")
MODE_EVENT :: 4
@(private)
MODE_FIGHT :: 5
@(private = "file")
MODE_SHOP :: 7
@(private = "file")
ROOMS :: 0x0200

// The box round the party particles live in: across, up, and how far below
// the party's feet it starts (world units, 128 a cell).
@(private = "file")
BOX :: [3]f32{1900, 620, 1900}
@(private = "file")
BOX_BELOW :: 60
// Nearer the lens than this a particle fades out.
@(private = "file")
LENS_NEAR :: 110

@(private)
Kind :: enum {
	Mote, // hangs in a room's light
	Dust, // carried along by the wind
	Pollen,
	Firefly,
	Leaf,
	Autumn, // a leaf fallen brown and red
	Petal,
	Butterfly,
	Sand, // grains running with the wind, low
	Rain,
	Snow,
	Ember,
	Ash,
	Spray, // off a falls or the sea
	Drip, // a drop from a cave's ceiling
	Glim, // a light going up
	Square, // the same, in the spirits' places
}

@(private = "file")
Air :: struct {
	count:        int,
	light:        [3]f32,
	small, large: f32, // radius, world units
	wind:         [3]f32, // units a second
	sway:         f32, // units it wanders
	pulse:        f32, // how much its light comes and goes
	shape:        render.Finish_Shape,
	long:         f32, // times its radius, a streak along its way
	solid:        f32, // how much it hides
	high:         f32, // of the box's height, from its floor; 0 all of it
}

@(private = "file")
AIRS := [Kind]Air {
	.Mote = {count = 340, light = {0.34, 0.31, 0.26}, small = 1.8, large = 4.2, wind = {5, 3, 4}, sway = 26},
	.Dust = {count = 420, light = {0.36, 0.32, 0.24}, small = 1.6, large = 4.2, wind = {74, 5, 26}, sway = 30},
	.Pollen = {count = 420, light = {0.42, 0.45, 0.22}, small = 1.9, large = 4.6, wind = {17, 6, 11}, sway = 46},
	.Firefly = {count = 90, light = {0.75, 1.0, 0.30}, small = 1.3, large = 2.2, wind = {6, 2, 5}, sway = 90, pulse = 1},
	.Leaf = {count = 130, light = {1, 1, 1}, small = 5.4, large = 9.5, wind = {38, -44, 16}, sway = 62, shape = .Leaf, long = 1.9, solid = 1},
	.Autumn = {count = 230, light = {1, 1, 1}, small = 5.4, large = 10, wind = {52, -46, 22}, sway = 70, shape = .Leaf, long = 1.7, solid = 1},
	.Petal = {count = 130, light = {1, 1, 1}, small = 3.4, large = 5.4, wind = {44, -26, 20}, sway = 54, shape = .Leaf, long = 1.3, solid = 1},
	.Butterfly = {count = 9, light = {1, 1, 1}, small = 6.5, large = 9, wind = {14, 0, 9}, sway = 130, shape = .Wings, long = 0.9, solid = 1, high = 0.30},
	.Sand = {count = 720, light = {0.86, 0.72, 0.46}, small = 0.8, large = 1.7, wind = {560, -8, 190}, sway = 16, shape = .Streak, long = 16, solid = 0.5, high = 0.55},
	.Rain = {count = 1700, light = {0.56, 0.66, 0.80}, small = 0.62, large = 1.05, wind = {-150, -1500, 30}, sway = 0, shape = .Streak, long = 46, solid = 0.30},
	.Snow = {count = 1250, light = {0.92, 0.95, 1.0}, small = 2.6, large = 6.6, wind = {46, -84, 20}, sway = 46, solid = 0.95},
	.Ember = {count = 330, light = {1.6, 0.52, 0.12}, small = 1.8, large = 4.0, wind = {22, 92, 9}, sway = 44, pulse = 0.6},
	.Ash = {count = 210, light = {0.30, 0.28, 0.28}, small = 2.4, large = 4.8, wind = {30, -32, 12}, sway = 50, shape = .Leaf, long = 1.2, solid = 0.9},
	.Spray = {count = 100, light = {0.036, 0.043, 0.046}, small = 18, large = 44, wind = {52, 14, 24}, sway = 40, high = 0.35},
	.Drip = {count = 46, light = {0.62, 0.74, 0.84}, small = 0.8, large = 1.2, wind = {0, -620, 0}, sway = 0, shape = .Streak, long = 14, solid = 0.4},
	.Glim = {count = 220, light = {0.30, 0.95, 0.80}, small = 1.8, large = 4.4, wind = {4, 34, 3}, sway = 22, pulse = 0.8},
	.Square = {count = 150, light = {0.22, 0.62, 1.05}, small = 2.4, large = 6.0, wind = {3, 30, 2}, sway = 10, pulse = 0.6, shape = .Square, long = 1},
}

// The colours of what is solid, one for each of its kind in turn.
@(private = "file")
LEAVES := [?][3]f32{{0.16, 0.34, 0.06}, {0.26, 0.42, 0.08}, {0.38, 0.44, 0.09}, {0.12, 0.25, 0.05}}
@(private = "file")
BROWNS := [?][3]f32{{0.52, 0.22, 0.04}, {0.60, 0.36, 0.06}, {0.42, 0.10, 0.03}, {0.30, 0.17, 0.06}}
@(private = "file")
PETALS := [?][3]f32{{0.86, 0.66, 0.70}, {0.88, 0.84, 0.80}, {0.84, 0.72, 0.36}}
@(private = "file")
WINGS := [?][3]f32{{0.86, 0.84, 0.74}, {0.86, 0.62, 0.12}, {0.26, 0.46, 0.84}}

// Drops a round of the ground's rings shows, by the drops in the air.
@(private = "file")
GAME_RAIN_LINES :: 24

// How hard it rains, snows: eased, so weather sets in.
@(private = "file")
sky: struct {
	rain, snow: f32,
	stamp:      u64,
	env:        Env,
	map_id:     u32,
}

// The weather asked for, 0 .. 1 of each, over what the map has.
@(private = "file")
sky_now :: proc(env: Env, seconds: f32) -> (rain, snow: f32) {
	under := ENV_SKY[env]
	if under == .None {
		return
	}
	switch config.window_weather {
	case .Map:
	case .Clear:
		return 0, 0
	case .Rain:
		return 1, 0
	case .Snow:
		return 0, 1
	case .Changing:
		// Rounds of eleven minutes, wet for about three; never on sand.
		if under == .Open {
			n := math.mod(seconds, 660) / 660
			rain = math.smoothstep(f32(0.60), 0.66, n) * (1 - math.smoothstep(f32(0.90), 0.96, n))
		}
	}
	// Over sand the game's lines are the wind's, not rain.
	if under == .Open && render.lines_drawn >= GAME_RAIN_LINES {
		rain = max(rain, 0.7)
	}
	return
}

@(private = "file")
parts: [render.FINISH_PARTS]render.Finish_Part

@(private)
ambience_init :: proc() -> bool {
	render.finish_hook = finish_look
	render.finish_on = config.window_hd2d
	return true
}

// The camera has built a view (third_person_view): keep it. `focus` is the
// party's depth under the port's camera, 0 under the game's.
@(private)
ambience_view :: proc(focus: f32) {
	v := &views[io.events_frozen ? 1 : 0]
	m: [3][3]f32
	t: [3]f32
	for r in 0 ..< 3 {
		for k in 0 ..< 3 {
			m[r][k] = f32(i16(cpu.lhu(CAM_MATRIX + u32(6 * r + 2 * k)))) / 0x1000
		}
		t[r] = f32(i32(cpu.lw(CAM_TR + u32(4 * r))))
	}
	if gte.exact_on() {
		e := &gte.exact_view
		at, was := t, m
		for r in 0 ..< 3 {
			t[r] = f32(e.m[r][0]) * at[0] + f32(e.m[r][1]) * at[1] + f32(e.m[r][2]) * at[2] + f32(e.t[r])
			for k in 0 ..< 3 {
				m[r][k] = f32(e.m[r][0]) * was[0][k] + f32(e.m[r][1]) * was[1][k] + f32(e.m[r][2]) * was[2][k]
			}
		}
	}
	h, of := render.gte_projection()
	v^ = {
		rot     = m,
		tr      = t,
		h       = f32(h),
		of      = of,
		focus   = focus > 0 ? focus : f32(i32(cpu.lw(CAM_DISTANCE_AT))),
		ours    = focus > 0,
		seconds = (f32(cpu.lw(GAME_FRAME) & 0xfffff) + (inbetween_replaying ? inbetween_at - 1 : 0)) / FRAMES_PER_S,
		stamp   = cpu.vblanks(),
	}
}

@(private = "file")
CAM_DISTANCE_AT :: 0x8013819c

// Maps whose ground gapes when seen from behind the leader: the canyon after
// the crater, between its ramps and walls.
@(private = "file")
CRACKED := [?]u32{0x0414}

@(private = "file")
finish_look :: proc(l: ^render.Finish_Look) -> bool {
	v := &views[io.events_frozen ? 1 : 0]
	if io.events_frozen && cpu.vblanks() - v.stamp > VIEW_VBLANKS {
		// A pass that built no view of its own shows the frame's.
		v = &views[0]
	}
	mode := cpu.lhu(GAME_MODE)
	switch mode {
	case MODE_FIELD, MODE_EVENT, MODE_SHOP, MODE_FIGHT:
	case:
		return false
	}
	if v.stamp == 0 || cpu.vblanks() - v.stamp > VIEW_VBLANKS || interior_pass {
		return false
	}
	fight := mode == MODE_FIGHT
	render.cast_watch = SPELLS_ON && fight && config.window_hit_effects && !cinematic_scene()
	if here := u32(cpu.lhu(MAP_ID)) | u32(mode) << 16; here != map_was {
		map_was = here
		render.finish_average, render.finish_depth = {}, 0
	}
	room := !fight && (cpu.lhu(MAP_ID) & ROOMS != 0 || cave_part())
	render.finish_cracks = !fight && slice.contains(CRACKED[:], cpu.lhu(MAP_ID)) && !cave_part()
	light, _ := light_now()
	avg := render.finish_average / day_was
	total := max(avg.r + avg.g + avg.b, 1e-3)
	green := math.smoothstep(f32(-0.01), f32(0.05), (avg.g - avg.r) / total)
	lum := linalg.dot(avg, [3]f32{0.25, 0.65, 0.10})
	night := math.smoothstep(f32(1.15), f32(1.45), light.tint.b / max(light.tint.r, 0.1))
	// A cave: dark ground under no sky.
	open := room ? 0 : math.smoothstep(f32(0.02), f32(0.07), lum)
	hour := hour_now(v.seconds)
	day := linalg.lerp([3]f32{1, 1, 1}, hour.day, open * (1 - night * hour.night))
	if !io.events_frozen {
		day_was = day
	}
	l.day = day
	fall := hour.night * open
	night = max(night, fall)

	l.rot, l.tr, l.h, l.of, l.seconds = v.rot, v.tr, v.h, v.of, v.seconds
	s, c := math.sincos(math.to_radians(light.angle))
	l.sun = linalg.normalize([3]f32{-s * light.length, 1, c * light.length})
	// The people's volume is lit from the same side of the picture; near the
	// middle it stays as it was.
	if across := v.rot[0][0] * l.sun.x + v.rot[0][2] * l.sun.z; abs(across) > 0.18 && !fight {
		render.sprite_light = across > 0 ? 1 : -1
	} else if fight {
		render.sprite_light = -1
	}
	l.sun_col = linalg.lerp(hour.sun, [3]f32{0.42, 0.56, 1.0}, night) * light.tint * light.tint
	if fight && cinematic_scene() {
		// The void a dragon comes out of has no air of its own.
		l.day = 1
		if render.bloom_effects {
			l.bloom, l.bright = 0.34, 0.60
		}
		if render.vignette {
			l.vignette = 0.30
		}
		l.smooth = true
		return true
	}
	if config.window_light_shafts {
		l.shafts = 0.17 * open * (1 - 0.4 * night)
		l.clouds = 0.62 * open
		l.dapple = 0.55 * green * open
	}
	l.size = 760
	l.wind = {0.035, 0.018}
	if config.window_ambient_occlusion {
		l.ao, l.reach = 0.62, 72
	}
	if config.window_cast_shadows {
		l.shade = 0.62 * open * (1 - 0.7 * night)
	}
	if render.bloom_effects {
		// The darker the place, the more a fire does.
		dark := max(1 - open, fall, night)
		l.fires = math.lerp(f32(0.30), f32(1), dark)
		// By day a red roof is no ember.
		l.fire_least = math.lerp(f32(0.74), f32(0.52), dark)
		l.daylight = room ? 0.12 : 0
		l.fire_reach = 460
	}
	if fall > 0.3 && !fight {
		// By night the party carries a light.
		l.lamp = {0, 0, v.focus}
		l.lamp_reach = 420
		l.lamp_light = 0.85 * (fall - 0.3) / 0.7
	}
	if render.depth_of_field {
		// Never far from what fills the middle: a party hidden behind a
		// cliff would leave the whole picture blurred.
		at := v.focus
		if d := render.finish_depth; d > 0 {
			// (The picture's depths stop at DEPTH_MOST.)
			at = clamp(at, d * 0.85, d < DEPTH_MOST * 0.95 ? d * 1.1 : max(f32))
		}
		l.focus, l.band, l.ramp, l.blur, l.tilt = at, 190, 1100, 2.9, 0.75
		if !v.ours {
			// The game's own camera frames the whole stage.
			l.band, l.ramp, l.blur, l.tilt = at * 0.32, at * 0.9, 1.7, 0.6
			if fight {
				l.blur, l.tilt = 2.3, 0.9
			}
		}
	}
	if render.bloom_effects {
		l.bloom, l.bright = 0.20, 0.86
		if room || open < 0.5 {
			// Lamps and windows light up the dark.
			l.bloom, l.bright = 0.30, 0.58
		}
	}
	if render.vignette {
		l.vignette = 0.30
	}
	l.grain = 0.004
	l.smooth = true
	env := env_now(room, green, open)
	rain, snow := sky_now(env, v.seconds)
	if sky.map_id != map_was || sky.env != env {
		sky.map_id, sky.env, sky.rain, sky.snow = map_was, env, rain, snow
	}
	if !io.events_frozen && cpu.vblanks() != sky.stamp {
		sky.stamp = cpu.vblanks()
		sky.rain += clamp(rain - sky.rain, -0.008, 0.008)
		sky.snow += clamp(snow - sky.snow, -0.008, 0.008)
	}
	rain, snow = sky.rain, sky.snow
	l.rain = rain
	if rain + snow > 0 {
		// Clouds over it all: no sun, a cooler light.
		k := min(rain + snow * 0.6, 1)
		l.shafts *= 1 - 0.85 * k
		l.dapple *= 1 - k
		l.clouds *= 1 - 0.7 * k
		l.shade *= 1 - 0.8 * k
		l.day *= linalg.lerp([3]f32{1, 1, 1}, [3]f32{0.70, 0.78, 0.88}, [3]f32{k, k, k} * (snow > rain ? 0.35 : 1))
	}
	if config.window_particles {
		// The wind in the trees: stronger in the rain, none under a roof.
		l.leaves = 2.6 * open * (1 + 0.7 * rain)
		l.leaf_wind = {0.92, 0.39}
	}
	if config.window_water {
		l.water = 1
		l.water_level, l.water_leveled = water_level()
		// A cave has no sky to mirror.
		tone := avg / max(lum, 1e-3)
		l.water_sky = linalg.lerp([3]f32{1, 1, 1}, tone, [3]f32{0.35, 0.35, 0.35}) * linalg.lerp([3]f32{0.03, 0.05, 0.06}, [3]f32{0.30, 0.46, 0.54}, [3]f32{open, open, open}) * clamp(lum * 7, 0.3, 1)
		if env_now(room, green, open) == .Swamp {
			l.water_sky *= [3]f32{0.55, 0.70, 0.55}
		}
	}
	n := 0
	defer l.parts = parts[:n]
	if fight && config.window_hit_effects {
		n = impact_look(l, parts[:], n, v.seconds)
		impact_great(l, v.seconds)
		if SPELLS_ON {n = spells_look(l, parts[:], n, v.seconds)}
		if !io.events_frozen {
			day_was = l.day
		}
	}
	if config.window_particles {
		e := &ENVS[env]
		lit := l.day * (0.55 + 0.45 * clamp(lum * 6, 0, 1))
		for f in e.air {
			if f.share <= 0 {
				continue
			}
			share := f.share
			#partial switch f.kind {
			case .Butterfly, .Petal:
				share *= (1 - night) * (1 - rain) * (1 - snow)
			case .Pollen, .Dust, .Sand:
				share *= (1 - 0.6 * night) * (1 - 0.9 * rain) * (1 - 0.7 * snow)
			case .Firefly:
				share *= max(night, env == .Night_Woods || env == .Swamp ? 0.6 : 0) * (1 - rain)
			}
			n = air_fill(f.kind, n, share, v, l, lit)
		}
		if fall > 0 && ENV_SKY[env] == .Open && env != .Night_Woods && env != .Swamp {
			n = air_fill(.Firefly, n, max(green, 0.35) * fall * (1 - rain), v, l, lit)
		}
		if snow > 0 {
			n = air_fill(.Snow, n, snow, v, l, lit)
		}
		if rain > 0 {
			n = air_fill(.Rain, n, rain, v, l, lit)
		}
		if e.haze > 0 || rain > 0 {
			k := e.haze > 0 ? e.haze : 0
			l.haze_col = e.haze_col * lit
			l.haze_wind, l.haze_size, l.haze_long = e.haze_wind, e.haze_size, e.haze_long
			if rain * 0.22 > k {
				k = rain * 0.22
				l.haze_col = [3]f32{0.42, 0.48, 0.54} * lit
				l.haze_wind, l.haze_size, l.haze_long = {60, 20}, 420, 2
			}
			l.haze = k
		}
	}
	return true
}

// The clock of the view last built.
@(private)
view_seconds :: proc() -> f32 {
	return views[0].seconds
}

// Where the ground of the view last built is under a point of the screen
// (packet pixels), in the world.
@(private)
view_ground :: proc(at: [2]f32) -> (w: [3]f32, ok: bool) {
	v := &views[0]
	if v.h <= 0 || v.stamp == 0 {
		return
	}
	d := [3]f32{(at.x - v.of.x) / v.h, (at.y - v.of.y) / v.h, 1}
	way, eye: [3]f32
	for k in 0 ..< 3 {
		way[k] = v.rot[0][k] * d.x + v.rot[1][k] * d.y + v.rot[2][k] * d.z
		eye[k] = -(v.rot[0][k] * v.tr.x + v.rot[1][k] * v.tr.y + v.rot[2][k] * v.tr.z)
	}
	// Up is below 0; an arena's floor lies at 0.
	if way.y < 0.02 || eye.y >= 0 {
		return
	}
	return eye + way * (-eye.y / way.y), true
}

// Three numbers of 0 ..< 1 for particle i.
@(private)
seed :: proc(i: u32, salt: u32) -> [3]f32 {
	h := (i + 1) * 0x9e3779b1 ~ salt * 0x85ebca6b
	o: [3]f32
	for &x in o {
		h = (h ~ (h >> 15)) * 0x2c1b3c6d
		h = (h ~ (h >> 12)) * 0x297a2d39
		h ~= h >> 15
		x = f32(h & 0xffffff) / 0x1000000
	}
	return o
}

// The world's way `w` as the screen has it at a point c of the view.
@(private = "file")
way_on_screen :: proc(v: ^View, c, w: [3]f32) -> (way: [2]f32, foreshortened: f32) {
	d: [3]f32
	for r in 0 ..< 3 {
		d[r] = v.rot[r][0] * w.x + v.rot[r][1] * w.y + v.rot[r][2] * w.z
	}
	p := [2]f32{d.x - c.x / c.z * d.z, d.y - c.y / c.z * d.z}
	n := linalg.length(p)
	if n < 1e-4 {
		return {0, 1}, 0
	}
	return p / n, n
}

// Put `share` of a kind's particles in view into parts from n on; how many
// there are then. What is solid takes the light `lit`.
@(private = "file")
air_fill :: proc(kind: Kind, n: int, share: f32, v: ^View, l: ^render.Finish_Look, lit: [3]f32) -> int {
	a := &AIRS[kind]
	n := n
	// The middle of the box: the point in focus, on the party's ground.
	at := [3]f32{0, 0, v.focus} - v.tr
	mid: [3]f32
	for k in 0 ..< 3 {
		mid[k] = v.rot[0][k] * at.x + v.rot[1][k] * at.y + v.rot[2][k] * at.z
	}
	box := BOX
	if a.high > 0 {
		box.y *= a.high
	}
	low := mid - box / 2
	low.y = mid.y - BOX_BELOW
	t := v.seconds
	for i in 0 ..< int(f32(a.count) * clamp(share, 0, 2)) {
		if n == len(parts) {
			break
		}
		p, q := seed(u32(i), u32(kind) * 2 + 1), seed(u32(i), u32(kind) * 2 + 2)
		w := p * box + a.wind * t * (0.6 + 0.8 * q.x)
		turn := t * (0.25 + 0.5 * q.y) + q.z * 2 * math.PI
		w += [3]f32{math.sin(turn), 0.6 * math.sin(turn * 1.3 + q.x * 6), math.cos(turn * 0.8)} * a.sway
		// Into the box, wherever it now stands.
		edge := f32(1)
		for k in 0 ..< 3 {
			u := math.mod(w[k] - low[k], box[k])
			if u < 0 {
				u += box[k]
			}
			// It fades at the box's sides, where it would jump across.
			edge *= clamp(min(u, box[k] - u) / (box[k] * 0.08), 0, 1)
			w[k] = low[k] + u
		}
		c: [3]f32
		for r in 0 ..< 3 {
			c[r] = v.rot[r][0] * w.x + v.rot[r][1] * w.y + v.rot[r][2] * w.z + v.tr[r]
		}
		if c.z < LENS_NEAR * 0.5 || edge <= 0 {
			continue
		}
		zoom := v.h / c.z
		sx, sy := v.of.x + c.x * zoom, v.of.y + c.y * zoom
		if sx < -70 || sx > 390 || sy < -16 || sy > 256 {
			continue
		}
		size := math.lerp(a.small, a.large, q.y * q.y) * zoom
		near := clamp((c.z - LENS_NEAR * 0.5) / LENS_NEAR, 0, 1)
		if a.shape != .Mote {
			part := render.Finish_Part {
				at     = {sx, sy},
				z      = c.z,
				shape  = a.shape,
				long   = a.long,
				radius = size,
				way    = {1, 0},
				solid  = a.solid * edge * near,
			}
			colour := a.light
			#partial switch a.shape {
			case .Streak:
				speed := a.wind
				if a.sway > 0 {
					speed.y += 30 * math.sin(turn * 3)
				}
				short: f32
				part.way, short = way_on_screen(v, c, linalg.normalize(speed))
				part.long = max(a.long * short, 1)
				if kind == .Drip {
					// Now and then, not all at once.
					part.solid *= math.sin(t * 0.9 + q.z * 40) > 0.55 ? 1 : 0
				}
				colour *= lit
			case .Leaf:
				// It turns over as it falls: seen edge on, it is thin.
				spin := t * (1.6 + 2.4 * q.x) + q.z * 6.28
				flip := math.abs(math.cos(spin))
				angle := math.sin(turn * 1.7) * 1.4 + q.x * 6.28 + t * (q.z - 0.5) * 1.6
				part.way = {math.cos(angle), math.sin(angle) * 0.8}
				part.way = linalg.normalize(part.way)
				part.radius = size * (0.28 + 0.52 * flip)
				part.long = a.long * size / part.radius
				side := math.cos(spin) > 0 ? f32(1.15) : 0.82
				#partial switch kind {
				case .Leaf:
					colour = LEAVES[i % len(LEAVES)]
				case .Autumn:
					colour = BROWNS[i % len(BROWNS)]
				case .Petal:
					colour = PETALS[i % len(PETALS)]
				}
				colour *= lit * side
			case .Square:
				angle := q.z * 6.28 + t * (q.x - 0.5) * 0.9
				part.way = {math.cos(angle), math.sin(angle)}
				p := 0.5 + 0.5 * math.sin(t * (0.8 + q.x) + q.z * 6.28)
				colour *= math.lerp(1 - a.pulse, 1, p)
			case .Wings:
				// Where it heads: the way it sways.
				head := [3]f32{math.cos(turn), 0, -math.sin(turn * 0.8)} * a.sway * 0.4 + a.wind
				part.way, _ = way_on_screen(v, c, linalg.normalize(head))
				beat := math.abs(math.sin(t * (7 + 4 * q.x) + q.z * 6.28))
				// It sails now and then.
				if math.sin(t * 0.8 + q.z * 9) > 0.7 {
					beat = 1
				}
				part.flat = 0.18 + 0.82 * beat
				colour = WINGS[i % len(WINGS)] * lit
			}
			if part.radius < 0.32 {
				// Thinner than the picture shows: fainter instead.
				part.solid *= part.radius / 0.32
				colour *= part.radius / 0.32
				part.long *= part.radius / 0.32
				part.radius = 0.32
			}
			cover := edge * near
			if part.solid == 0 && kind != .Square {
				continue
			}
			part.light = colour * cover
			parts[n] = part
			n += 1
			continue
		}
		// Out of focus its light spreads over the lens's disc.
		coc := l.focus > 0 ? clamp((abs(c.z - l.focus) - l.band) / l.ramp, 0, 1) * l.blur * 1.5 : 0
		if c.z < l.focus * 0.45 {
			coc = max(coc, (l.focus * 0.45 / c.z - 1) * 3.2)
		}
		// A far one is a faint point, not a smaller one.
		faint := min(size / 0.5, 1)
		size = max(size, 0.5)
		radius := min(math.sqrt(size * size + coc * coc), 9)
		bright := (size * size) / (radius * radius) * edge * near
		// A disc keeps a little more than its share, as bokeh reads.
		bright = math.lerp(bright, math.sqrt(bright) * edge, f32(0.35))
		if a.solid > 0 {
			// A flake: white, not shining.
			k := bright * faint
			if k < 0.02 {
				continue
			}
			parts[n] = {
				at     = {sx, sy},
				z      = c.z,
				radius = radius * 1.25,
				light  = a.light * lit * k,
				flat   = 0.5,
				solid  = a.solid * k,
			}
			n += 1
			continue
		}
		if a.pulse >= 1 {
			p := max(math.sin(t * (0.7 + 0.6 * q.x) + q.z * 6.28), 0)
			bright = edge * p * p * 1.6
		} else if a.pulse > 0 {
			p := 0.5 + 0.5 * math.sin(t * (2.3 + 3.1 * q.x) + q.z * 6.28)
			bright *= math.lerp(1 - a.pulse, 1.5, p * p)
		} else {
			bright *= 0.55 + 0.45 * math.sin(t * (1.1 + 1.7 * q.x) + q.z * 6.28)
		}
		bright *= faint * faint
		if bright < 0.02 {
			continue
		}
		parts[n] = {
			at     = {sx, sy},
			z      = c.z,
			radius = radius,
			light  = a.light * bright * 2.6,
			flat   = clamp(coc / (coc + size) * 1.1, 0, 1),
		}
		n += 1
	}
	return n
}
