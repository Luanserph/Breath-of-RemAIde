// The host's side of a photo mode: the game's present hook holds emulated
// time still and calls these in a loop of its own, drawing pictures of the
// frozen scene (extra pictures, capture_extra_frame) and showing them.
package psx_host

import "core:fmt"
import "core:os"
import "core:time"

import gpu "../gpu"
import render "../render"
import sdl "vendor:sdl2"

import "ps:core"

@(private = "file")
photo_mark: time.Tick
@(private = "file")
photo_silent: bool

// Hold the sound and the motors while the loop runs.
photo_begin :: proc() {
	rumble_stop()
	mouse_release()
	photo_silent = core.audio.dev != 0
	if photo_silent {
		sdl.PauseAudioDevice(core.audio.dev, true)
	}
	photo_mark = time.tick_now()
}

// Emulated time goes on from here.
photo_end :: proc() {
	render.extra.ready = false
	if photo_silent {
		sdl.PauseAudioDevice(core.audio.dev, false)
	}
	pacing_rebase()
	core.audio_settle()
	// The time spent looking is no vblank's work.
	host.work_mark = {}
}

// Read the window's events; the seconds since the last call (0.1 at most),
// and whether the loop may go on (the window was not closed).
photo_poll :: proc() -> (dt: f64, running: bool) {
	poll_events()
	now := time.tick_now()
	dt = min(time.duration_seconds(time.tick_diff(photo_mark, now)), 0.1)
	photo_mark = now
	return dt, !host.quit
}

// Show extra picture 0; `save`, when not empty, also writes it there as a
// PNG at the resolution it was drawn (no window scaling, no on-screen text).
photo_show :: proc(save: string) -> (saved: bool) {
	if !render.extra.ready || gpu.display.w <= 0 || gpu.display.h <= 0 {
		return false
	}
	fw, fh := frame_size()
	if render.gpu_frames() {
		host.frame, host.frame_slot = nil, 0
	} else {
		host.frame, host.frame_slot = render.extra.frames[0][:fw * fh], -1
	}
	px := frame_pixels()[:fw * fh]
	if save != "" {
		if frame_wide() {
			// Squeezed in the target (render/wide.odin): stretched back.
			aw, ah := render.wide_aspect()
			w := fh * aw / ah
			saved = core.png_write(save, frame_rgb(photo_stretch(px, fw, fh, w)), int(w), int(fh), 3)
		} else {
			saved = core.png_write(save, frame_rgb(px), int(fw), int(fh), 3)
		}
	}
	src := sdl.Rect{0, 0, fw, fh}
	sdl.UpdateTexture(host.texture, &src, &px[0], fw * 4)
	host.shown_w, host.shown_h = fw, fh
	host.shown_wide = frame_wide()
	draw()
	// No faster than the display needs.
	if spent := time.tick_since(photo_mark); spent < PHOTO_FRAME {
		time.sleep(PHOTO_FRAME - spent)
	}
	return
}

@(private = "file")
PHOTO_FRAME :: 16 * time.Millisecond

// A name for the next photo in `dir` (made when missing), in temp memory; ""
// when the directory cannot be made.
photo_path :: proc(dir: string) -> string {
	if !os.is_dir(dir) {
		if err := os.make_directory(dir); err != nil {
			fmt.eprintln("photo mode: cannot make", dir, err)
			return ""
		}
	}
	for n in 1 ..< 10000 {
		path := fmt.tprintf("%s/bof4_%04d.png", dir, n)
		if !os.exists(path) {
			return path
		}
	}
	return ""
}

// Picture px of w x h pixels stretched to `wide` pixels across, linearly, in
// temp memory.
@(private = "file")
photo_stretch :: proc(px: []u32, w, h, wide: i32) -> []u32 {
	out := make([]u32, wide * h, context.temp_allocator)
	for x in 0 ..< wide {
		// The place of the column's middle between pixel middles, in 256ths.
		at := clamp((2 * x + 1) * w * 128 / wide - 128, 0, (w - 1) * 256)
		a, f := at >> 8, u32(at & 255)
		b := min(a + 1, w - 1)
		for y in 0 ..< h {
			p, q := px[y * w + a], px[y * w + b]
			c: u32
			for sh in ([3]u32{0, 8, 16}) {
				c |= ((p >> sh & 255) * (256 - f) + (q >> sh & 255) * f + 128) >> 8 << sh
			}
			out[y * wide + x] = c
		}
	}
	return out
}
