// Photo mode (not a PS1 feature): F9 on the field stops the game and lets the
// camera go. The game is held inside the present hook, where nothing of it
// runs; every picture is a frozen-time pass (inbetween.odin) that draws the
// last game frame again from another camera and puts the machine back, so
// leaving photo mode goes on from the very frame it was entered on.
//
// Keys, while in it: mouse or arrows turn, W A S D move, Q E down and up,
// + - zoom, H the game's menus and text, 1..4 focus, glow,
// colour and vignette, R the camera as it was, Enter or Space takes the
// picture (photos/bof4_NNNN.png), F9 or Escape leaves. On a controller:
// right stick, left stick, triggers down and up, L1 R1 zoom, Y the menus,
// A the picture, B leaves.
//
// It also sets the light of the map it is in (light.odin): 5..9 morning, noon,
// sunset, night, cloudy; Z X turn the shadows, C V their length, B N how
// dark, F G how soft; L saves it for the map, K gives back the usual one.
// Light changed and not saved lasts until the game closes.
//
// It draws through smooth motion's notes, so smooth_motion and the
// third-person camera must be on. People are flat sprites drawn for the
// camera the game had: going round them they keep facing the lens.
package qol

import "core:fmt"
import "core:math"

import host "ps:psx/host"
import io "ps:psx/io"
import render "ps:psx/render"
import sdl "vendor:sdl2"

import "ps:core"

@(private = "file")
DIR :: "photos"
@(private = "file")
TURN :: 0x1000 // a full circle
@(private = "file")
TURN_PER_S :: 0x300
@(private = "file")
TURN_PER_PIXEL :: 2.0
@(private = "file")
PER_CELL :: 256 // CAM_TARGET units
@(private = "file")
MOVE_PER_S :: 5 * PER_CELL
// How far from where it was the camera may look: the game has only drawn the
// map's tiles round there.
@(private = "file")
MOVE_MOST :: 12 * PER_CELL
@(private = "file")
RISE_MOST :: 6 * PER_CELL
// Level is 0x800; larger looks further down.
@(private = "file")
PITCH_MIN :: 0x7a0
@(private = "file")
PITCH_MAX :: 0xbe0
@(private = "file")
ZOOM_LEAST :: 0.05
@(private = "file")
ZOOM_MOST :: 2.0
// Presents a photo waits for a frame it can hold.
@(private = "file")
PHOTO_TRIES :: 60
@(private = "file")
STICK_DEAD :: 0.15

// The camera, against the game's own at the frame held.
@(private)
Photo_Camera :: struct {
	yaw, pitch: f64, // added
	move:       [3]f64, // added to the point looked at, x, y (up), z
	zoom:       f64, // the third-person camera's
	menus:      bool, // draw the game's menus and text
}

@(private = "file")
Action :: enum {
	Leave,
	Shoot,
	Reset,
	Menus,
	Focus,
	Glow,
	Grade,
	Vignette,
	Preset_1,
	Preset_2,
	Preset_3,
	Preset_4,
	Preset_5,
	Usual_Light,
	Save_Light,
}

@(private = "file")
photo: struct {
	asked, on: bool,
	next_key:  proc(k: sdl.KeyboardEvent) -> bool,
	actions:   bit_set[Action],
	buttons:   [sdl.GameControllerButton.MAX]bool,
	// A photo an autoplay script asks for: taken at once, without the loop.
	script:    bool,
	tries:     int,
	script_cam: Photo_Camera,
	script_light: int,
}

@(private)
photo_init :: proc() -> bool {
	photo.next_key = host.key_hook
	host.key_hook = photo_key
	return true
}

@(private = "file")
photo_key :: proc(k: sdl.KeyboardEvent) -> bool {
	sc := k.keysym.scancode
	if !photo.on {
		if sc == .F9 {
			if k.type == .KEYDOWN && k.repeat == 0 {
				photo.asked = true
			}
			return true
		}
		return photo.next_key != nil && photo.next_key(k)
	}
	if k.repeat != 0 {
		return true
	}
	#partial switch sc {
	case .F11:
		return false // fullscreen stays the window's
	case .F9, .ESCAPE:
		photo.actions += {.Leave}
	case .RETURN, .SPACE:
		if k.keysym.mod & sdl.KMOD_ALT != {} {
			return false
		}
		photo.actions += {.Shoot}
	case .R:
		photo.actions += {.Reset}
	case .H:
		photo.actions += {.Menus}
	case .NUM1:
		photo.actions += {.Focus}
	case .NUM2:
		photo.actions += {.Glow}
	case .NUM3:
		photo.actions += {.Grade}
	case .NUM4:
		photo.actions += {.Vignette}
	case .NUM5 ..= .NUM9:
		photo.actions += {Action(int(Action.Preset_1) + int(sc) - int(sdl.Scancode.NUM5))}
	case .K:
		photo.actions += {.Usual_Light}
	case .L:
		photo.actions += {.Save_Light}
	}
	return true
}

// The camera moved by `dt` seconds of what is held: `turn` and `walk` -1..1
// right and up (forward), `rise` up, `zoom` in; `facing` the yaw the
// picture had last.
@(private)
photo_move :: proc(c: ^Photo_Camera, facing, pitch: f64, turn, walk: [2]f64, rise, zoom, dt: f64) {
	c.yaw = math.mod(c.yaw + turn.x * TURN_PER_S * dt, TURN)
	c.pitch = clamp(pitch + c.pitch - turn.y * TURN_PER_S * dt, PITCH_MIN, PITCH_MAX) - pitch
	c.zoom = clamp(c.zoom * math.pow(3, -zoom * dt), ZOOM_LEAST, ZOOM_MOST)
	// Direction a points at (sin a, -cos a) in x, z. Closer in, slower.
	s, k := math.sincos(facing * 2 * math.PI / TURN)
	step := MOVE_PER_S * dt * clamp(c.zoom, 0.2, 1)
	c.move.x = clamp(c.move.x + (k * walk.x + s * walk.y) * step, -MOVE_MOST, MOVE_MOST)
	c.move.z = clamp(c.move.z + (s * walk.x - k * walk.y) * step, -MOVE_MOST, MOVE_MOST)
	c.move.y = clamp(c.move.y + rise * step, -RISE_MOST, RISE_MOST)
}

// A photo from an autoplay script: turned and pitched by game units from the
// game's camera, at a zoom, in light preset 1..5 (0 as it is).
@(private)
photo_ask :: proc(yaw, pitch, zoom: f64, light: int) {
	photo.script = true
	photo.script_cam = {yaw = yaw, pitch = pitch, zoom = zoom}
	photo.script_light = light
	photo.asked = true
}

@(private)
photo_asked :: proc() -> bool {
	return photo.asked
}

// Called at every present (inbetween.odin): holds the game here while photo
// mode is on.
@(private)
photo_present :: proc() {
	if !photo.asked || io.events_frozen {
		return
	}
	photo.asked = false
	if !config.window_smooth_motion || !config.camera_third_person {
		host.osd_toast(say("Modo foto: ligue Smooth motion e 3rd cam em Setting > Extras", "Photo mode: turn on Smooth motion and 3rd cam in Setting > Extras"))
		return
	}
	start, ready := photo_frame()
	if !ready {
		// Only some presents can be held (a frame shown again, none being
		// drawn): try the next ones before giving up.
		photo.tries += 1
		if photo.script || photo.tries < PHOTO_TRIES {
			photo.asked = true
			return
		}
		photo.tries = 0
		host.osd_toast(say("Modo foto: so no campo, com a imagem ja parada", "Photo mode: only on the field, with the picture at rest"))
		return
	}
	photo.tries = 0
	if photo.script {
		if l := photo.script_light; l > 0 && l <= len(LIGHT_PRESETS) {
			light_set(LIGHT_PRESETS[l - 1].light)
		}
		if !photo_draw(photo.script_cam) {
			photo.asked = true
			return
		}
		photo.script = false
		path := host.photo_path(DIR)
		saved := host.photo_show(path)
		fmt.eprintfln("photo: %s %v", path, saved)
		return
	}
	cam := Photo_Camera{zoom = start.zoom}
	if !photo_draw(cam) {
		// The GPU is mid-transfer: at the next present.
		photo.asked = true
		return
	}
	focus, glow, vignette, graded := render.depth_of_field, render.bloom_effects, render.vignette, config.window_color_grade
	defer {
		render.depth_of_field, render.bloom_effects, render.vignette = focus, glow, vignette
		config.window_color_grade = graded
	}
	photo.on, photo.actions = true, {}
	defer photo.on = false
	// Buttons held on the way in are no presses.
	buttons_read()
	photo.actions = {}
	host.photo_begin()
	defer host.photo_end()
	mouse: [2]i32
	sdl.GetRelativeMouseState(&mouse.x, &mouse.y)
	sdl.SetRelativeMouseMode(true)
	defer sdl.SetRelativeMouseMode(false)
	host.osd_toast(say("Mouse gira, WASD move, Q/E altura, +/- zoom, Enter foto, F9 sai", "Mouse turns, WASD moves, Q/E height, +/- zoom, Enter photo, F9 leaves"))
	host.osd_toast(say("Luz: 5 manha 6 meio-dia 7 por do sol 8 noite 9 nublado, L salva", "Light: 5 morning 6 noon 7 sunset 8 night 9 cloudy, L saves"))
	host.osd_toast(say("Sombra: Z/X direcao, C/V tamanho, B/N forca, F/G borda, K padrao", "Shadow: Z/X way, C/V length, B/N strength, F/G edge, K default"))
	for {
		dt, running := host.photo_poll()
		buttons_read()
		if !running || .Leave in photo.actions {
			return
		}
		a := photo.actions
		photo.actions = {}
		if .Reset in a {cam = {zoom = start.zoom, menus = cam.menus}}
		if .Menus in a {cam.menus = !cam.menus}
		if .Focus in a {render.depth_of_field = !render.depth_of_field}
		if .Glow in a {render.bloom_effects = !render.bloom_effects}
		if .Grade in a {config.window_color_grade = !config.window_color_grade}
		if .Vignette in a {render.vignette = !render.vignette}

		light_edit(a, dt)
		turn, walk, rise, zoom := held()
		photo_move(&cam, start.yaw + cam.yaw, start.pitch, turn, walk, rise, zoom, dt)
		sdl.GetRelativeMouseState(&mouse.x, &mouse.y)
		if mouse != {} {
			by := TURN_PER_PIXEL / f64(TURN_PER_S)
			photo_move(&cam, start.yaw + cam.yaw, start.pitch, {f64(mouse.x) * by, -f64(mouse.y) * by}, {}, 0, 0, 1)
		}
		if !photo_draw(cam) {
			return
		}
		path := .Shoot in a ? host.photo_path(DIR) : ""
		saved := host.photo_show(path)
		if .Shoot in a {
			host.osd_toast(saved ? fmt.tprintf(say("Foto salva: %s", "Photo saved: %s"), path) : say("Nao consegui salvar a foto", "The photo could not be saved"))
		}
	}
}

// What the keys and controllers hold.
@(private = "file")
held :: proc() -> (turn, walk: [2]f64, rise, zoom: f64) {
	n: i32
	keys := sdl.GetKeyboardState(&n)
	axis :: proc(keys: [^]u8, less, more: sdl.Scancode) -> f64 {
		return f64(keys[more]) - f64(keys[less])
	}
	turn = {axis(keys, .LEFT, .RIGHT), axis(keys, .DOWN, .UP)}
	walk = {axis(keys, .A, .D), axis(keys, .S, .W)}
	rise = axis(keys, .Q, .E)
	zoom = clamp(axis(keys, .MINUS, .EQUALS) + axis(keys, .KP_MINUS, .KP_PLUS), -1, 1)
	for pad in core.input.pads {
		if pad == nil {
			continue
		}
		stick :: proc(pad: ^sdl.GameController, a: sdl.GameControllerAxis) -> f64 {
			v := f64(sdl.GameControllerGetAxis(pad, a)) / 32767
			return abs(v) < STICK_DEAD ? 0 : v
		}
		turn += {stick(pad, .RIGHTX), -stick(pad, .RIGHTY)}
		walk += {stick(pad, .LEFTX), -stick(pad, .LEFTY)}
		rise += stick(pad, .TRIGGERRIGHT) - stick(pad, .TRIGGERLEFT)
		zoom += f64(sdl.GameControllerGetButton(pad, .RIGHTSHOULDER)) - f64(sdl.GameControllerGetButton(pad, .LEFTSHOULDER))
	}
	return
}

// Controller buttons gone down since the last call, as actions.
@(private = "file")
buttons_read :: proc() {
	does := [?]struct {
		b: sdl.GameControllerButton,
		a: Action,
	}{{.A, .Shoot}, {.B, .Leave}, {.Y, .Menus}}
	for d in does {
		down := false
		for pad in core.input.pads {
			down ||= pad != nil && sdl.GameControllerGetButton(pad, d.b) != 0
		}
		if down && !photo.buttons[d.b] {
			photo.actions += {d.a}
		}
		photo.buttons[d.b] = down
	}
}

// The light keys: presets and save (a), and what is held, over dt seconds.
@(private = "file")
light_edit :: proc(a: bit_set[Action], dt: f64) {
	for &p, i in LIGHT_PRESETS {
		if Action(int(Action.Preset_1) + i) in a {
			light_set(p.light)
			host.osd_toast(fmt.tprintf(say("Luz: %s", "Light: %s"), say(p.name, p.en)))
		}
	}
	if .Usual_Light in a {
		light_clear()
		host.osd_toast(say("Luz: padrao (L salva)", "Light: default (L saves)"))
	}
	if .Save_Light in a {
		host.osd_toast(light_save() ? say("Luz deste mapa salva", "This map's light saved") : say("Nao consegui salvar a luz", "The light could not be saved"))
	}
	n: i32
	keys := sdl.GetKeyboardState(&n)
	by :: proc(keys: [^]u8, less, more: sdl.Scancode, dt: f64) -> f32 {
		return f32((f64(keys[more]) - f64(keys[less])) * dt)
	}
	d := [4]f32{by(keys, .Z, .X, dt), by(keys, .C, .V, dt), by(keys, .B, .N, dt), by(keys, .F, .G, dt)}
	if d == {} {
		return
	}
	l, _ := light_now()
	l.angle += d[0] * 90
	l.length += d[1] * 0.8
	l.dark += d[2] * 0.4
	l.soft += d[3] * 2
	light_set(l)
}
