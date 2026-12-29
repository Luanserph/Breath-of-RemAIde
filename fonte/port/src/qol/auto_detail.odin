// The scene's resolution follows the machine (not a game feature).
//
// The game comes set to draw at 4x the PS1's resolution, which any gaming
// card does in a fraction of a vblank and a laptop's own graphics may not.
// When the card (or, without one, the processor) spends seconds on end short
// of time, the scene goes one step down, 4x to 2x, and the config keeps it.
// A player who then puts it back up means it: it is left alone from there
// ([window] auto_detail = false).
package qol

import cpu "ps:psx/cpu"
import host "ps:psx/host"

// Vblanks short of time, less those with some to spare, before a step down.
@(private = "file")
SHORT_VBLANKS :: 360
// Vblanks after a map or a mode begins that do not count: loads.
@(private = "file")
SETTLE_VBLANKS :: 120
// The part of a vblank's time from which one is short of it.
@(private = "file")
SHORT_LOAD :: 0.92

@(private = "file")
auto_detail: struct {
	short, settle: int,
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
	place := [2]u32{cpu.lhu(MAP_ID), cpu.lhu(GAME_MODE)}
	if place != a.place {
		a.place, a.settle, a.short = place, SETTLE_VBLANKS, a.short / 2
	}
	if a.settle > 0 {
		a.settle -= 1
		return
	}
	if detail != .X4 {
		return
	}
	load, known := host.draw_load()
	if !known {
		return
	}
	a.short = max(a.short + (load > SHORT_LOAD ? 1 : -1), 0)
	if a.short < SHORT_VBLANKS {
		return
	}
	a.short, a.left = 0, true
	config.window.detail = .X2
	apply_window()
	config_write({{"window", "detail", "2"}})
	host.osd_toast(say("Cena em 2x para rodar liso (Setting, Extras)", "Scene at 2x to run smoothly (Setting, Extras)"))
}
