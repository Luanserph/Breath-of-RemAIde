// What this run was like, in a file beside the game (record_log_open): the
// card and settings, where the time of the slow pictures went, the errors,
// and, should the game stop or fall, what it was doing. A few lines a minute;
// the run before stays in the "-antes" file.
package psx_host

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:sync"
import "core:thread"
import "core:time"

import core "ps:core"
import cpu "ps:psx/cpu"
import render "ps:psx/render"
import sdl "vendor:sdl2"

// Where the game is, in a word or two (the game's to say): map, battle.
where_hook: proc() -> string

@(private = "file")
SPAN :: 15 // seconds a line sums up
// A picture this many times its own time late gets a line of its own, up to
// SLOW_LINES of them a span.
@(private = "file")
SLOW :: 3
@(private = "file")
SLOW_LINES :: 4
@(private = "file")
STOPPED :: 4 * time.Second

@(private = "file")
rec: struct {
	file:       ^os.File,
	start:      time.Tick,
	mark:       time.Tick, // of the span
	n, late:    int,
	slow:       int,
	work, most: time.Duration,
	// Pictures that came half their time late or more, one after another, and
	// the longest wait.
	last:       time.Tick,
	missed:     int,
	gap:        time.Duration,
	sum:        [render.Spent]time.Duration,
	submits:    int,
	layers:     f64,
	// The vblanks run, for the watcher, and when each came.
	beats:      u64,
	at:         [64]u8,
	at_n:       int,
	screen:     [5]i32,
}

record_log_open :: proc(name, before: string, head: string) {
	os.remove(before)
	os.rename(name, before)
	f, err := os.open(name, {.Write, .Create, .Trunc})
	if err != nil {
		return
	}
	rec.file = f
	rec.start = time.tick_now()
	rec.mark = rec.start
	// What the program and the run-time say of a failure goes there too.
	os.stderr = f
	log_catch(f)
	card := render.hardware_drawing() ? core.vk_device_name() : "processor"
	fmt.fprintfln(f, "%s\n%s", head, card)
	thread.create_and_start(watch, runtime.default_context(), self_cleanup = true)
}

@(private = "file")
draw_part: f64
@(private = "file")
draw_known: int

// The part of a vblank's time drawing takes of late, and whether that is
// known: not while time is hurried, or just after.
draw_load :: proc() -> (part: f64, known: bool) {
	return draw_part, draw_known >= 64
}

// At a vblank's end, before its pause: `work` is the time it took of `field`.
@(private)
record_log_vblank :: proc(work, field: time.Duration) {
	spent, submits, layers := render.spent_take()
	if field > 0 && !host.fast && !host.unpaced && !window.paused {
		// A card drawing is waited for; without one the work is all ours.
		busy := render.hardware_drawing() ? spent[.Placa] : work - spent[.Tela]
		now := min(f64(busy) / f64(field), 4)
		// By the time it took: half a second a picture is known soon.
		k := clamp(int(now * 4), 1, 16)
		draw_part += (now - draw_part) * f64(k) / 32
		draw_known = min(draw_known + k, 64)
	} else {
		draw_known = 0
	}
	if rec.file == nil {
		return
	}
	rec.n += 1
	if rec.last != {} {
		gap := time.tick_since(rec.last)
		if field > 0 && gap > field * 3 / 2 && gap < STOPPED {
			rec.missed += 1
			rec.gap = max(rec.gap, gap)
		}
	}
	rec.last = time.tick_now()
	rec.work += work
	rec.most = max(rec.most, work)
	rec.submits += submits
	rec.layers += layers
	for d, k in spent {
		rec.sum[k] += d
	}
	where_ := where_hook != nil ? where_hook() : ""
	rec.at_n = copy(rec.at[:], where_)
	record_log_alive()
	if field > 0 && work > field {
		rec.late += 1
		if work > SLOW * field && (rec.slow < SLOW_LINES || work - spent[.Placa] > 60 * time.Millisecond) {
			rec.slow += 1
			fmt.fprintf(rec.file, "%.1f  lenta %.0f ms ", time.duration_seconds(time.tick_since(rec.start)), ms(work))
			spent_print(spent, 1)
			fmt.fprintfln(rec.file, " envios %d camadas %.0f  %s", submits, layers, where_)
		}
	}
	if s := time.duration_seconds(time.tick_since(rec.mark)); s >= SPAN {
		n := max(rec.n, 1)
		screen_note()
		fmt.fprintf(rec.file, "%.1f  %.1f/s  media %.2f ms  pior %.0f  atrasadas %d  puladas %d ate %.0f ms ", time.duration_seconds(time.tick_since(rec.start)), f64(rec.n) / s, ms(rec.work) / f64(n), ms(rec.most), rec.late, rec.missed, ms(rec.gap))
		rec.missed, rec.gap = 0, 0
		spent_print(rec.sum, n)
		fmt.fprintfln(rec.file, " envios %.1f camadas %.1f  %s", f64(rec.submits) / f64(n), rec.layers / f64(n), where_)
		rec.n, rec.late, rec.slow, rec.work, rec.most, rec.sum, rec.submits, rec.layers = 0, 0, 0, 0, 0, {}, 0, 0
		rec.mark = time.tick_now()
	}
}

// The window and the display's rate, when they are not as last noted.
@(private = "file")
screen_note :: proc() {
	mode: sdl.DisplayMode
	sdl.GetWindowDisplayMode(host.window, &mode)
	w, h: i32
	sdl.GetRendererOutputSize(host.renderer, &w, &h)
	now := [5]i32{w, h, mode.refresh_rate, i32(host.vsync), i32(render.targets[render.target_count - 1].shift)}
	if now == rec.screen {
		return
	}
	rec.screen = now
	info: sdl.RendererInfo
	sdl.GetRendererInfo(host.renderer, &info)
	fmt.fprintfln(rec.file, "tela %dx%d  %d Hz  vsync %v x%d  desenho x%d  janela %s", w, h, mode.refresh_rate, host.vsync, host.vsync_shows, 1 << uint(now[4]), info.name)
}

@(private = "file")
ms :: proc(d: time.Duration) -> f64 {
	return time.duration_milliseconds(d)
}

@(private = "file")
spent_print :: proc(spent: [render.Spent]time.Duration, n: int) {
	for d, k in spent {
		fmt.fprintf(rec.file, " %v %.2f", k, ms(d) / f64(n))
	}
}

// The window is drawn anew: a game paused, or in photo mode, has not stopped.
@(private)
record_log_alive :: proc() {
	sync.atomic_add(&rec.beats, 1)
}

// Samples of where the main thread is, once a picture has taken this long.
@(private = "file")
LONG :: 45 * time.Millisecond
@(private = "file")
Sample :: struct {
	at: uintptr,
	n:  int,
}

// Tell a game that stopped from one that ends: a line when no vblank came
// for STOPPED, with what was going on, and one when they come again. And of
// each picture long in coming, the places in the program it was found at.
@(private = "file")
watch :: proc() {
	seen: u64
	since := time.tick_now()
	told := false
	list: [48]Sample
	n, lines: int
	for {
		time.sleep(6 * time.Millisecond)
		b := sync.atomic_load(&rec.beats)
		took := time.tick_since(since)
		if b == seen {
			if took > LONG && took < STOPPED && render.doing == .Jogo && !window.paused {
				if at := log_sample(); at != 0 {
					k := 0
					for ; k < n && list[k].at != at; k += 1 {}
					if k < len(list) {
						list[k] = {at, list[k].n + 1}
						n = max(n, k + 1)
					}
				}
			}
			if !told && seen > 0 && took > STOPPED {
				told = true
				fmt.fprint(rec.file, "PAROU")
				record_log_doing()
			}
			continue
		}
		if told {
			fmt.fprintfln(rec.file, "VOLTOU depois de %.1f s", time.duration_seconds(took))
		}
		if n > 0 && lines < 60 {
			lines += 1
			slice.sort_by(list[:n], proc(a, b: Sample) -> bool {return a.n > b.n})
			fmt.fprintf(rec.file, "onde %.0f ms", ms(took))
			for x in list[:min(n, 12)] {
				fmt.fprintf(rec.file, " +%x*%d", x.at, x.n)
			}
			fmt.fprintln(rec.file)
		}
		list, n = {}, 0
		seen, told, since = b, false, time.tick_now()
	}
}

@(private)
record_log_doing :: proc() {
	fmt.fprintfln(rec.file, "  fazendo %v  ra %08x sp %08x  vblank %d  %s", render.doing, cpu.state.r[31], cpu.state.r[29], cpu.presents, string(rec.at[:rec.at_n]))
}
