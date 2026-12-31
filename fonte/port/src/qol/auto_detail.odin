// The scene's look follows the machine (not a game feature).
//
// The game comes set to draw at 4x the PS1's resolution and with every light,
// which any gaming card does in a fraction of a vblank and a laptop's own
// graphics may not. When the card (or, without one, the processor) spends
// seconds on end short of time, the scene goes a step down: 4x to 2x, then
// without the shafts of light and the shade in corners. The config keeps it.
// A player who then puts the resolution back up means it: it is left alone
// from there ([window] auto_detail = false).
package qol

import "core:time"
import cpu "ps:psx/cpu"
import host "ps:psx/host"

// Seconds short of time, less those with some to spare, before a step down.
// Real ones: a card far too slow shows few pictures in them.
@(private = "file")
SHORT_SECONDS :: 5.0
// Seconds after a map or a mode begins that do not count: loads.
@(private = "file")
SETTLE_SECONDS :: 2.0
// The part of a vblank's time from which one is short of it.
@(private = "file")
SHORT_LOAD :: 0.92

@(private = "file")
auto_detail: struct {
	short, settle: f64,
	last:          time.Tick,
	place:         [2]u32,
	// The step this took, to know the player's own from it.
	left:          bool,
}

@(private)
auto_detail_step :: proc() {
	a := &auto_detail
	if !config.window_auto_detail {
		return
	}
	detail := config.window.detail
	if a.left && detail == .X4 {
		config.window_auto_detail = false
		config_write({{"window", "auto_detail", "false"}})
		return
	}
	now := time.tick_now()
	passed := min(a.last == {} ? 0 : time.duration_seconds(time.tick_diff(a.last, now)), 1)
	a.last = now
	place := [2]u32{cpu.lhu(MAP_ID), cpu.lhu(GAME_MODE)}
	if place != a.place {
		a.place, a.settle, a.short = place, SETTLE_SECONDS, a.short / 2
	}
	if a.settle > 0 {
		a.settle -= passed
		return
	}
	lights := config.window_light_shafts || config.window_ambient_occlusion
	if detail == .X1 || detail == .X2 && !lights {
		return
	}
	load, known := host.draw_load()
	if !known {
		return
	}
	a.short = max(a.short + (load > SHORT_LOAD ? passed : -passed), 0)
	if a.short < SHORT_SECONDS {
		return
	}
	a.short, a.settle = 0, SETTLE_SECONDS
	if detail == .X4 {
		a.left = true
		config.window.detail = .X2
		apply_window()
		config_write({{"window", "detail", "2"}})
		host.osd_toast(say("Cena em 2x para rodar liso (Setting, Extras)", "Scene at 2x to run smoothly (Setting, Extras)"))
		return
	}
	config.window_light_shafts, config.window_ambient_occlusion = false, false
	apply_window()
	config_write({{"window", "light_shafts", "false"}, {"window", "ambient_occlusion", "false"}})
	host.osd_toast(say("Luzes mais simples para rodar liso (Setting, Extras)", "Simpler lights to run smoothly (Setting, Extras)"))
}
