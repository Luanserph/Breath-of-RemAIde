// Host window presentation and pausing.
//
// The displayed area is drawn into a 640x480 logical canvas, so every PS1
// display mode keeps the console's 4:3 picture. Options set how that canvas
// reaches the window: desktop fullscreen, fit or whole-number scaling,
// and nearest or linear filtering.
//
// Pausing stops emulation between vblanks: the last frame stays on screen,
// dimmed, audio holds, and pacing restarts from the moment play resumes.
// Pause and resume with the Pause or P key or the controller's guide button,
// unless the config bound that key or button to the console pad. Alt+Enter
// and F11 toggle fullscreen. Closing the window quits; Esc is the console
// pad's Circle (input.odin).
package psx_host

import "base:runtime"
import "core:fmt"
import "core:image"
import "core:image/jpeg"
import "core:time"
import sdl "vendor:sdl2"

import "ps:core"
import io "../io"
import gpu "../gpu"
import cpu "../cpu"
import render "../render"

Scale_Mode :: enum u8 {
	Fit,     // largest picture the window holds
	Integer, // largest whole multiple of 640x480, for even pixels and lines
}

Filter :: enum u8 {
	Nearest,
	Linear,
}

// Resolution the scene is drawn at, in VRAM pixels' worth (render_scale).
Detail :: enum u8 {
	X1,
	X2,
	X4,
}

Window_Options :: struct {
	fullscreen:      bool,
	scale:           Scale_Mode,
	filter:          Filter,
	detail:          Detail,
	// Pause while the window does not have keyboard focus.
	pause_unfocused: bool,
	// Show 16:9, with more of the scene at the sides (render/wide.odin),
	// at detail 2 and 4.
	widescreen:      bool,
	// And that wider yet, for a 21:9 screen.
	ultrawide:       bool,
}

@(private)
window: struct {
	opts:          Window_Options,
	paused:        bool,
	// The pause came from losing focus, so regaining it resumes.
	focus_paused:  bool,
}

// Dimming over the picture while paused (alpha, 0..255).
@(private)
PAUSE_DIM :: 96

// Real time between redraws of the paused picture.
@(private)
PAUSE_REDRAW :: 50 * time.Millisecond

window_apply :: proc(o: Window_Options) -> bool {
	window.opts = o
	if !set_fullscreen(o.fullscreen) {
		return false
	}
	if sdl.RenderSetIntegerScale(host.renderer, o.scale == .Integer) != 0 {
		fmt.eprintln("SDL_RenderSetIntegerScale:", sdl.GetError())
		return false
	}
	if !texture_filter_apply() {
		return false
	}
	render_scale = i32(1) << uint(o.detail)
	render.wide.on = o.widescreen
	render.wide_shape(o.ultrawide ? .W21_9 : .W16_9)
	if sdl.SetRenderDrawBlendMode(host.renderer, .BLEND) != 0 {
		fmt.eprintln("SDL_SetRenderDrawBlendMode:", sdl.GetError())
		return false
	}
	return true
}

// Set the window textures' filter to the options'.
@(private)
texture_filter_apply :: proc() -> bool {
	// A picture larger than the console's, or stretched to 16:9, falls
	// between the screen's pixels: sharp there only means ragged letters.
	fine := window.opts.detail != .X1 || window.opts.widescreen
	mode: sdl.ScaleMode = window.opts.filter == .Linear || fine ? .Linear : .Nearest
	if sdl.SetTextureScaleMode(host.texture, mode) != 0 || sdl.SetTextureScaleMode(host.held, mode) != 0 {
		fmt.eprintln("SDL_SetTextureScaleMode:", sdl.GetError())
		return false
	}
	return true
}

// The options in effect, including fullscreen as last toggled.
window_options :: proc() -> Window_Options {
	return window.opts
}

@(private)
set_fullscreen :: proc(on: bool) -> bool {
	flags := on ? sdl.WINDOW_FULLSCREEN_DESKTOP : sdl.WindowFlags{}
	if sdl.SetWindowFullscreen(host.window, flags) != 0 {
		fmt.eprintln("SDL_SetWindowFullscreen:", sdl.GetError())
		return false
	}
	window.opts.fullscreen = on
	return true
}

// A feature's keys (the game's map editor), tried before the window's;
// reports whether the key was used.
key_hook: proc(k: sdl.KeyboardEvent) -> bool

// Window keys: fullscreen, pause and the debug snapshot. Reports whether the
// key was used.
@(private)
window_key :: proc(k: sdl.KeyboardEvent) -> bool {
	if k.repeat != 0 {
		return false
	}
	sc := k.keysym.scancode
	alt := k.keysym.mod & sdl.KMOD_ALT != {}
	if sc == .F11 || (sc == .RETURN && alt) {
		// A failed toggle leaves the window as it was; the error is printed.
		set_fullscreen(!window.opts.fullscreen)
		return true
	}
	if sc == .F12 && core.input.keys[sc] == {} {
		snapshot_request()
		return true
	}
	if (sc == .PAUSE || sc == .P) && core.input.keys[sc] == {} {
		set_paused(!window.paused, false)
		return true
	}
	return false
}

@(private)
window_button :: proc(b: sdl.GameControllerButton) {
	if b == .GUIDE && core.input.buttons[b] == {} {
		set_paused(!window.paused, false)
	}
	if button_hook != nil && !window.paused {
		button_hook(b)
	}
}

// A feature's controller buttons (the console has no use for the right
// stick's), told when pressed.
button_hook: proc(b: sdl.GameControllerButton)

@(private)
window_event :: proc(w: sdl.WindowEvent) {
	#partial switch w.event {
	case .FOCUS_LOST:
		mouse_focus(false, w.timestamp)
		if window.opts.pause_unfocused && !host.unpaced && !window.paused {
			set_paused(true, true)
		}
	case .FOCUS_GAINED:
		mouse_focus(true, w.timestamp)
		if window.focus_paused {
			set_paused(false, false)
		}
	}
}

@(private)
set_paused :: proc(on: bool, from_focus: bool) {
	window.paused = on
	window.focus_paused = on && from_focus
	if on {
		rumble_stop()
		mouse_release()
	}
	if core.audio.dev != 0 {
		sdl.PauseAudioDevice(core.audio.dev, sdl.bool(on))
	}
	if .Perf in core.trace.active {
		core.tracef(.Perf, "paused %v", on)
	}
}

// Hold emulation while paused, redrawing the dimmed picture; returns at once
// when not paused. Pacing restarts from the resume.
@(private)
pause_wait :: proc() {
	if !window.paused {
		return
	}
	draw()
	if host.dump_window {
		dump_window_picture("pause")
	}
	for window.paused && !host.quit {
		runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
		draw()
		time.sleep(PAUSE_REDRAW)
		poll_events()
	}
	pacing_rebase()
	core.audio_settle()
}

// Draw the current texture (or a held picture, and after the hold that
// picture fading out over it) with the window options, the pause dimming
// and the on-screen display. With vsync on a 120 or 240 Hz display the
// picture is presented once for each of the vblank's refreshes. Headless,
// the window is drawn only for a present that reads it back (a snapshot,
// DUMP_WINDOW, CAPTURE): nothing else sees it.
@(private)
draw :: proc() {
	record_log_alive()
	if core.headless && !window_read_due() {
		return
	}
	compose()
	osd_draw()
	if host.dump_window && !window.paused && core.dump_due(cpu.presents) {
		dump_window_picture("window")
	}
	snapshot_take()
	if !io.preload_child && core.capture_wanted(cpu.presents) {
		if pix, w, h, ok := window_pixels(); ok {
			core.capture_frame(pix, w, h, cpu.presents)
		}
	}
	shows := host.vsync ? host.vsync_shows - vsync_owed() : 1
	defer if host.vsync {
		vsync_note()
	}
	if shows <= 0 {
		return
	}
	sdl.RenderPresent(host.renderer)
	for _ in 1 ..< shows {
		// The back buffer is undefined after a present: draw it again.
		compose()
		osd_draw()
		sdl.RenderPresent(host.renderer)
	}
}

// How far the game is behind the display's own time, as each vblank takes
// vsync_shows of its refreshes.
@(private = "file")
late: struct {
	at:   time.Tick, // when the last vblank's picture was handed over
	by:   time.Duration,
	held: int, // vblanks it has been a refresh behind
}
// Not chased past this: a load is no lateness.
@(private = "file")
LATE_MOST :: 60 * time.Millisecond
// What the display's rate may be off its whole Hz by, a vblank.
@(private = "file")
LATE_SLACK :: 30 * time.Microsecond

@(private = "file")
refresh_time :: proc() -> time.Duration {
	return time.Second / time.Duration(60 * host.vsync_shows)
}

// The refreshes this vblank gives up to make up for late ones. Without it
// each late picture kept its lateness for good, waiting for the display like
// the rest: the game ran under its speed, and its sound with it.
@(private = "file")
vsync_owed :: proc() -> int {
	each := refresh_time()
	late.held = late.by > each * 3 / 4 ? late.held + 1 : 0
	// A picture or two may still be waiting its turn at the driver's.
	return late.held < 3 ? 0 : min(int((late.by + each / 4) / each), host.vsync_shows)
}

@(private = "file")
vsync_note :: proc() {
	now := time.tick_now()
	took := time.tick_diff(late.at, now)
	late.at = now
	if window.paused || took > 250 * time.Millisecond {
		late.by, late.held = 0, 0
		return
	}
	late.by = clamp(late.by + took - refresh_time() * time.Duration(host.vsync_shows) - LATE_SLACK, 0, LATE_MOST)
}

// Width of the picture area in the window's units (WINDOW_H tall): 4:3, or
// 16:9 in widescreen.
view_w: i32 = WINDOW_W

wide_w :: proc() -> i32 {
	w, h := render.wide_aspect()
	return WINDOW_H * w / h
}

// Take up widescreen turned on or off: the renderer's units, and the window's
// shape when it still has the other one's.
@(private)
view_fit :: proc() {
	w := i32(render.wide.on && render.target_count == 2 ? wide_w() : WINDOW_W)
	if w == view_w {
		return
	}
	ww, wh: i32
	sdl.GetWindowSize(host.window, &ww, &wh)
	flags := sdl.GetWindowFlags(host.window)
	// (A scene that is 4:3 for a while leaves the window as it is.)
	if !sides_lit && !window.opts.fullscreen && .MAXIMIZED not_in flags && abs(ww * WINDOW_H - wh * view_w) <= 2 * WINDOW_H {
		sdl.SetWindowSize(host.window, wh * w / WINDOW_H, wh)
		sdl.SetWindowPosition(host.window, sdl.WINDOWPOS_CENTERED, sdl.WINDOWPOS_CENTERED)
	}
	view_w = w
	sdl.RenderSetLogicalSize(host.renderer, view_w, WINDOW_H)
}

// The picture whose middle is the title's backdrop (render.hd_backdrop), for
// the window's sides.
@(private = "file")
sides: struct {
	texture: ^sdl.Texture,
	path:    string,
}

// The picture's file, read when first shown.
sides_file :: proc(path: string) {
	sides.path = path
}

@(private = "file")
sides_draw :: proc(at: sdl.Rect) {
	if at.x <= 0 || render.hd_back_at == 0 || cpu.vblanks() - render.hd_back_at > 2 {
		return
	}
	if sides.texture == nil {
		if sides.path == "" {
			return
		}
		im, err := jpeg.load_from_file(sides.path)
		sides.path = ""
		if err != nil {
			return
		}
		defer image.destroy(im)
		if im.channels != 3 || im.depth != 8 {
			return
		}
		px := make([]u32, im.width * im.height)
		defer delete(px)
		for &p, i in px {
			c := im.pixels.buf[i * 3:][:3]
			p = u32(c[0]) << 16 | u32(c[1]) << 8 | u32(c[2])
		}
		sides.texture = sdl.CreateTexture(host.renderer, .XRGB8888, .STATIC, i32(im.width), i32(im.height))
		if sides.texture == nil {
			return
		}
		sdl.UpdateTexture(sides.texture, nil, raw_data(px), i32(im.width) * 4)
		sdl.SetTextureScaleMode(sides.texture, .Linear)
	}
	light := u8(clamp(render.hd_back_light * 255, 0, 255))
	sdl.SetTextureColorMod(sides.texture, light, light, light)
	// Whole, under the game's: no seam shows between them.
	sdl.RenderCopy(host.renderer, sides.texture, nil, nil)
}

// The game says, each vblank, that a 4:3 picture is up in a view that is
// wide otherwise (a dragon's painted scene, a movie): the window's sides then
// take its light, soft and dim, instead of black.
sides_lit: bool

@(private = "file")
GLOW :: [2]int{32, 18}
// How bright it is, in 255ths.
@(private = "file")
GLOW_LIGHT :: 104

@(private = "file")
glow: struct {
	texture: ^sdl.Texture,
	at:      [GLOW.x * GLOW.y][3]f32,
	live:    bool,
}

@(private = "file")
glow_draw :: proc(fw, fh: i32) {
	if !sides_lit || fw < i32(GLOW.x) || fh < i32(GLOW.y) {
		glow.live = false
		return
	}
	r := host.renderer
	ow, oh: i32
	sdl.GetRendererOutputSize(r, &ow, &oh)
	if ow * 3 <= oh * 4 + 16 {
		return
	}
	if glow.texture == nil {
		glow.texture = sdl.CreateTexture(r, .XRGB8888, .STREAMING, i32(GLOW.x), i32(GLOW.y))
		if glow.texture == nil {
			return
		}
		sdl.SetTextureScaleMode(glow.texture, .Linear)
		sdl.SetTextureColorMod(glow.texture, GLOW_LIGHT, GLOW_LIGHT, GLOW_LIGHT)
	}
	// A few pixels of each part, taken over time: it follows the scene
	// without its flicker.
	px := frame_pixels()
	k: f32 = glow.live ? 0.12 : 1
	glow.live = true
	for y in 0 ..< GLOW.y {
		for x in 0 ..< GLOW.x {
			sum: [3]f32
			for j in 0 ..< 16 {
				sx := (x * 4 + j % 4) * int(fw) / (GLOW.x * 4)
				sy := (y * 4 + j / 4) * int(fh) / (GLOW.y * 4)
				c := px[sy * int(fw) + sx]
				sum += {f32(c >> 16 & 255), f32(c >> 8 & 255), f32(c & 255)}
			}
			g := &glow.at[y * GLOW.x + x]
			g^ += (sum / 16 - g^) * k
		}
	}
	out: [GLOW.x * GLOW.y]u32
	for y in 0 ..< GLOW.y {
		for x in 0 ..< GLOW.x {
			sum: [3]f32
			n: f32
			for dy in -2 ..= 2 {
				for dx in -2 ..= 2 {
					w := f32((3 - abs(dx)) * (3 - abs(dy)))
					sum += glow.at[clamp(y + dy, 0, GLOW.y - 1) * GLOW.x + clamp(x + dx, 0, GLOW.x - 1)] * w
					n += w
				}
			}
			c := sum / n
			out[y * GLOW.x + x] = u32(c.r) << 16 | u32(c.g) << 8 | u32(c.b)
		}
	}
	sdl.UpdateTexture(glow.texture, nil, &out[0], i32(GLOW.x) * 4)
	// The sides may lie outside the picture's own units.
	sdl.RenderSetLogicalSize(r, 0, 0)
	sdl.RenderCopy(r, glow.texture, nil, nil)
	sdl.RenderSetLogicalSize(r, view_w, WINDOW_H)
}

// Whether the display's picture is a wide one, to be stretched to 16:9.
frame_wide :: proc() -> bool {
	d := &gpu.display
	return !d.depth24 && render.wide_shows(d.x, d.y, d.w, d.h)
}

// Where a picture goes in the picture area: all of it, or a 4:3 one in its
// middle.
@(private)
picture_place :: proc(wide: bool) -> sdl.Rect {
	if wide || view_w == WINDOW_W {
		return {0, 0, view_w, WINDOW_H}
	}
	return {(view_w - WINDOW_W) / 2, 0, WINDOW_W, WINDOW_H}
}

// Whether this present reads the window's back buffer back (draw).
window_read_due :: proc() -> bool {
	return(
		snapshot_due() ||
		(host.dump_window && !window.paused && core.dump_due(cpu.presents)) ||
		(!io.preload_child && core.capture_wanted(cpu.presents)) \
	)
}

// The game's picture drawn into `at` of the renderer's target, cut to fill it
// (for cover_hook). False when there is none.
picture_put :: proc(at: sdl.Rect) -> bool {
	if host.holding || !gpu.display.enabled || gpu.display.w <= 0 || gpu.display.h <= 0 || at.h <= 0 {
		return false
	}
	fw, fh := frame_size()
	src := sdl.Rect{0, 0, fw, fh}
	// Its pixels need not be square: a wide picture is 16:9, any other 4:3.
	have := frame_wide() ? f32(16) / 9 : f32(4) / 3
	want := f32(at.w) / f32(at.h)
	if want > have {
		h := i32(f32(fh) * have / want)
		src.y, src.h = (fh - h) / 2, h
	} else {
		w := i32(f32(fw) * want / have)
		src.x, src.w = (fw - w) / 2, w
	}
	d := at
	sdl.SetTextureAlphaMod(host.texture, 255)
	return sdl.RenderCopy(host.renderer, host.texture, &src, &d) == 0
}

// Draws over the whole window, the game's picture under it (the port's own
// title screen), given the renderer in window pixels and their number.
cover_hook: proc(r: ^sdl.Renderer, w, h: i32)

// SDL_RenderGeometry (2.0.18), which the bindings lack; nil in an older SDL.
draw_shape: proc "c" (r: ^sdl.Renderer, t: ^sdl.Texture, v: [^]Shape_Vertex, count: i32, index: [^]i32, index_count: i32) -> i32

Shape_Vertex :: struct {
	at:    sdl.FPoint,
	color: sdl.Color,
	tex:   sdl.FPoint,
}

@(private = "file")
cover_draw :: proc() {
	if cover_hook == nil {
		return
	}
	r := host.renderer
	sdl.RenderSetLogicalSize(r, 0, 0)
	w, h: i32
	sdl.GetRendererOutputSize(r, &w, &h)
	cover_hook(r, w, h)
	sdl.RenderSetLogicalSize(r, view_w, WINDOW_H)
}

// The window's picture under the on-screen display.
@(private)
compose :: proc() {
	sdl.SetRenderDrawColor(host.renderer, 0, 0, 0, 255)
	sdl.RenderClear(host.renderer)
	view_fit()
	if host.holding {
		held := picture_place(host.held_wide)
		sdl.SetTextureAlphaMod(host.held, 255)
		sdl.RenderCopy(host.renderer, host.held, &host.held_area, &held)
	} else if gpu.display.enabled && gpu.display.w > 0 && gpu.display.h > 0 {
		fw, fh := frame_size()
		src := sdl.Rect{0, 0, fw, fh}
		sdl.SetTextureAlphaMod(host.texture, 255)
		at := picture_place(frame_wide())
		sides_draw(at)
		if !frame_wide() {
			glow_draw(fw, fh)
		} else {
			glow.live = false
		}
		sdl.RenderCopy(host.renderer, host.texture, &src, &at)
		if host.fade > 0 {
			// Eased both ends (smoothstep), so neither picture pops.
			t := f32(host.fade) / (HOLD_FADE + 1)
			sdl.SetTextureAlphaMod(host.held, u8(255 * t * t * (3 - 2 * t)))
			held := picture_place(host.held_wide)
			sdl.RenderCopy(host.renderer, host.held, &host.held_area, &held)
		}
	}
	if render.hd_back_at != 0 && cpu.vblanks() - render.hd_back_at <= 2 && render.hd_back_white > 0 {
		sdl.SetRenderDrawColor(host.renderer, 255, 255, 255, u8(render.hd_back_white * 255))
		sdl.RenderFillRect(host.renderer, nil)
	}
	cover_draw()
	if window.paused {
		sdl.SetRenderDrawColor(host.renderer, 0, 0, 0, PAUSE_DIM)
		sdl.RenderFillRect(host.renderer, nil)
	}
}

// Debug aid for DUMP_WINDOW: save the window's back buffer, as drawn
// with every option, to <DUMP>/<kind>_<presents>.ppm.
@(private)
dump_window_picture :: proc(kind: string) {
	pix, w, h, ok := window_pixels()
	if !ok {
		return
	}
	core.dump_ppm(kind, cpu.presents, int(w), int(h), pix)
}

// The window's back buffer as tightly packed RGB888, in temp memory.
@(private)
window_pixels :: proc() -> (pix: []u8, w, h: i32, ok: bool) {
	if sdl.GetRendererOutputSize(host.renderer, &w, &h) != 0 {
		fmt.eprintln("SDL_GetRendererOutputSize:", sdl.GetError())
		return
	}
	pix = make([]u8, int(w * h * 3), context.temp_allocator)
	if sdl.RenderReadPixels(host.renderer, nil, u32(sdl.PixelFormatEnum.RGB24), raw_data(pix), w * 3) != 0 {
		fmt.eprintln("SDL_RenderReadPixels:", sdl.GetError())
		return
	}
	return pix, w, h, true
}
