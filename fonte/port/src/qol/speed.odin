// Battle speed and minigame slow motion.
//
// Battles run with emulated time sped up relative to real time, and
// minigames slowed down (host.set_speed), so every animation, timer and sound
// effect keeps its in-game length in ticks and only passes faster or slower
// on the wall clock. Nothing assumes a presentation rate: the speed is
// applied to the console's own vblank clock.
//
// Quick turns and quick idle (quick_battle.odin) do not touch the clock:
// they cut game frames instead, so nothing on screen changes pace.
//
// A minigame is recognised by its code overlay being resident: each overlay's
// first word is its global id (see cpu.Ovl_Entry), so reading the slot says
// which one is loaded.
package qol

import "core:fmt"

import cpu "ps:psx/cpu"
import host "ps:psx/host"
import render "ps:psx/render"
import sdl "vendor:sdl2"

@(private)
GAME_MODE_FIELD :: 2
@(private)
GAME_FRAME :: 0x80116b20 // u32, counts game frames

@(private)
MODE_BATTLE :: 5

@(private = "file")
Minigame :: struct {
	slot: u32,
	id:   u32,
}

// Minigame code overlays. Fishing: loaded by the fishing-spot maps (AREAE000
// etc.), the only code reading the fish records at 0x8011b920. Sandflier hunt:
// AREAE036 (map 0x0824), whose clock byte 0x801f7c07 is the one the known
// "clock stopped" cheat freezes. Kecak: SYSTEM/COMMU09B.EMI, the Faerie
// Village games house entry that carries its own instrument bank and a rising
// u16 beat table at 0x801eb000.
@(private = "file")
MINIGAMES :: [?]Minigame {
	{0x801aa000, 24},  // fishing
	{0x801f0800, 585}, // Sandflier hunt
	{0x801aa000, 37},  // Kecak
}

// Fast forward (not a PS1 feature): F8 or a press of the right stick runs the
// whole game config.fast_forward times faster until pressed again. F7 shows
// what draws and how fast (host.status_line).
@(private)
fast: struct {
	on:       bool,
	status:   bool,
	next_key: proc(k: sdl.KeyboardEvent) -> bool,
	// Vblanks since the status line was last written.
	age:      int,
}

@(private)
MAX_FAST_FORWARD :: 4

@(private)
fast_init :: proc() -> bool {
	fast.next_key = host.key_hook
	host.key_hook = fast_key
	host.button_hook = fast_button
	if !render.hardware_drawing() && config.window_hardware {
		host.osd_toast(say("Aviso: sem Vulkan 1.3, o processador esta desenhando", "Notice: without Vulkan 1.3, the processor is drawing"))
	}
	return true
}

@(private = "file")
fast_key :: proc(k: sdl.KeyboardEvent) -> bool {
	#partial switch k.keysym.scancode {
	case .F8:
		if k.repeat == 0 {
			fast_toggle()
		}
		return true
	case .F7:
		if k.repeat == 0 {
			fast.status = !fast.status
			fast.age = STATUS_VBLANKS
		}
		return true
	}
	return fast.next_key != nil && fast.next_key(k)
}

@(private = "file")
fast_button :: proc(b: sdl.GameControllerButton) {
	if b == .RIGHTSTICK {
		fast_toggle()
	}
}

@(private)
fast_toggle :: proc() {
	fast.on = !fast.on
	fast.age = STATUS_VBLANKS
}

@(private = "file")
STATUS_VBLANKS :: 30

@(private = "file")
fast_vblank :: proc() {
	host.turbo = fast.on ? int(config.fast_forward) : 1
	fast.age += 1
	if fast.age < STATUS_VBLANKS {
		return
	}
	fast.age = 0
	text := fast.on ? fmt.tprintf(">> x%d (F8)", host.turbo) : ""
	if fast.status {
		text = fmt.tprintf("%s%s%s", text, fast.on ? "  " : "", host.status_line())
	}
	host.osd_set_status(text)
}

// Set the speed for the current game mode; called every vblank.
@(private)
speed_follow_mode :: proc() {
	speed := 1.0
	if cpu.lhu(GAME_MODE) == MODE_BATTLE {
		speed = config.battle_speed
	} else if minigame_resident() {
		speed = config.minigame_speed
	}
	fast_vblank()
	host.set_speed(max(speed * f64(host.turbo) * impact_pace(), 0.25))
}

@(private = "file")
minigame_resident :: proc() -> bool {
	games := MINIGAMES
	for g in games {
		if cpu.lw(g.slot) == g.id {
			return true
		}
	}
	return false
}
