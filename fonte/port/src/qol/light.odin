// The light of each field map (not a PS1 feature): which way shadows fall
// (shadows.odin), how long, dark and soft they are, and the colour the light
// gives the picture (grade.odin). Maps not listed take the config's shadows
// and no colour. Photo mode (photo.odin) changes the light of the map it is
// in, live, and saves it to LIGHT_FILE beside bof4.ini, one map a line.
package qol

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:os"
import "core:strconv"
import "core:strings"

import cpu "ps:psx/cpu"

@(private)
Light :: struct {
	angle, length, dark, soft: f32,
	// What each channel is multiplied by, and the colours' strength.
	tint:                      [3]f32,
	saturation:                f32,
}

@(private = "file")
LIGHT_FILE :: "luz.tsv"
@(private = "file")
LIGHT_HEADER :: "# mapa\tdirecao\tcomprimento\tforca\tsuavidade\tvermelho\tverde\tazul\tsaturacao\n"
@(private = "file")
ROOM_MAPS :: 0x0200 // in MAP_ID: an interior (WORLD/AREAS)
// Rooms are lit from above: shorter shadows than under the sun.
@(private = "file")
ROOM_LENGTH :: 0.5

@(private)
Light_Preset :: struct {
	name, en: string,
	light: Light,
}

@(private)
LIGHT_PRESETS := [5]Light_Preset {
	{"Manha", "Morning", {250, 1.0, 0.35, 1, {1.05, 1.0, 0.92}, 1.02}},
	{"Meio-dia", "Noon", {20, 0.35, 0.5, 0.5, {1, 1, 1}, 1.05}},
	{"Por do sol", "Sunset", {80, 1.6, 0.45, 1.3, {1.14, 0.94, 0.78}, 1.08}},
	{"Noite", "Night", {300, 0.8, 0.35, 1.8, {0.62, 0.72, 1.0}, 0.85}},
	{"Nublado", "Cloudy", {20, 0.3, 0.22, 3, {0.94, 0.97, 1.0}, 0.85}},
}

@(private = "file")
lights: struct {
	maps: map[u16]Light,
}

// The least and most of angle (wraps), length, dark and soft.
@(private)
light_clamp :: proc(l: Light) -> Light {
	l := l
	for l.angle < 0 {l.angle += 360}
	for l.angle >= 360 {l.angle -= 360}
	l.length = clamp(l.length, 0.1, 2)
	l.dark = clamp(l.dark, 0.05, 0.9)
	l.soft = clamp(l.soft, 0, 4)
	for &t in l.tint {t = clamp(t, 0.2, 1.5)}
	l.saturation = clamp(l.saturation, 0, 2)
	return l
}

// Degrees of the config's shadow_angle that leave light_fall as it is.
@(private)
SHADOW_ANGLE :: 40
// Degrees the shadows come nearer than straight to the picture's right.
@(private = "file")
NEARER :: 25

@(private = "file")
fall: struct {
	place: u32, // the map's, once the player has walked it
	angle: f32,
}

// The way the light falls over the map loaded: to the right of the picture
// and a little nearer, as the shadows painted on the maps do, in the view the
// player is first given in it. Toward the back, a shadow would hide behind
// who casts it. It is the map's from then on: turning the camera turns it.
// Told by each shadow cast, when the view is the picture's.
@(private)
light_fall_note :: proc() {
	place := cpu.lhu(MAP_ID) << 16 | cpu.lhu(MAP_SECTION) & 0xff | 1 << 15
	if place == fall.place {
		return
	}
	at :: proc(k: u32) -> f32 {
		return f32(i16(cpu.lhu(CAM_MATRIX + 2 * k)))
	}
	right, ahead := [2]f32{at(0), at(2)}, [2]f32{at(6), at(8)}
	a, b := linalg.length(right), linalg.length(ahead)
	if a < 1 || b < 1 {
		return
	}
	s, c := math.sincos(math.to_radians(f32(NEARER)))
	d := right / a * c - ahead / b * s
	fall.angle = math.to_degrees(math.atan2(d.x, -d.y))
	if has_control() {
		fall.place = place
	}
}

// The light of the map loaded; `own` when it has one of its own.
@(private)
light_now :: proc() -> (l: Light, own: bool) {
	id := u16(cpu.lhu(MAP_ID))
	if l, own = lights.maps[id]; own {
		return
	}
	l = {
		angle      = fall.angle + f32(config.window_shadow_angle) - SHADOW_ANGLE,
		length     = f32(config.window_shadow_length),
		dark       = f32(config.window_shadow_dark),
		soft       = f32(config.window_shadow_soft),
		tint       = 1,
		saturation = 1,
	}
	if id & ROOM_MAPS != 0 {
		l.length *= ROOM_LENGTH
	}
	return light_clamp(l), false
}

// Give the map loaded the light l, or back the usual one.
@(private)
light_set :: proc(l: Light) {
	lights.maps[u16(cpu.lhu(MAP_ID))] = light_clamp(l)
}
@(private)
light_clear :: proc() {
	delete_key(&lights.maps, u16(cpu.lhu(MAP_ID)))
}

@(private)
light_init :: proc() -> bool {
	data, err := os.read_entire_file(LIGHT_FILE, context.temp_allocator)
	if err != nil {
		return true // none saved yet
	}
	text := string(data)
	for line in strings.split_lines_iterator(&text) {
		if id, l, ok := light_parse(line); ok {
			lights.maps[id] = l
		} else if s := strings.trim_space(line); s != "" && s[0] != '#' {
			fmt.eprintfln("%s: ignoring bad line: %s", LIGHT_FILE, line)
		}
	}
	return true
}

@(private)
light_parse :: proc(line: string) -> (id: u16, l: Light, ok: bool) {
	f := strings.fields(line, context.temp_allocator)
	if len(f) != 9 {
		return
	}
	m := strconv.parse_uint(f[0], 16) or_return
	if m > 0xffff {
		return
	}
	v: [8]f32
	for &x, i in v {
		x = strconv.parse_f32(f[i + 1]) or_return
		// Not a number, or absurd.
		if !(abs(x) <= 1000) {
			return
		}
	}
	return u16(m), light_clamp({v[0], v[1], v[2], v[3], {v[4], v[5], v[6]}, v[7]}), true
}

@(private)
light_line :: proc(id: u16, l: Light) -> string {
	return fmt.tprintf(
		"%04x\t%.1f\t%.2f\t%.2f\t%.2f\t%.3f\t%.3f\t%.3f\t%.2f\n",
		id, l.angle, l.length, l.dark, l.soft, l.tint.r, l.tint.g, l.tint.b, l.saturation,
	)
}

@(private)
light_save :: proc() -> bool {
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, LIGHT_HEADER)
	for id, l in lights.maps {
		strings.write_string(&b, light_line(id, l))
	}
	if err := os.write_entire_file(LIGHT_FILE, b.buf[:]); err != nil {
		fmt.eprintln(LIGHT_FILE, err)
		return false
	}
	return true
}
