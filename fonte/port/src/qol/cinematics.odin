// Skipping skill cinematics already seen (not a game feature).
//
// A few skills (the dragon transformations) play a long cinematic, loaded
// from a companion game file beside the skill's own (MAG###_0/_1 in
// BMAGIC). Once one has played through, later casts hurry past it: from the
// companion file's load until the battle loads MAGRET (the return to the
// battle that ends every skill), emulated time runs unpaced with the sound
// muted and the picture from before the cinematic held, fading to the battle
// after. The game itself runs every frame as usual, so the battle goes on
// exactly as if the cinematic had been watched.
package qol

import "core:slice"
import "core:strconv"

import cpu "ps:psx/cpu"
import host "ps:psx/host"
import mdec "ps:psx/mdec"
import render "ps:psx/render"
import spu "ps:psx/spu"

import "ps:core"

// Game files of the cinematics: MAG060_0 to MAG211_1.
@(private = "file")
FIRST_CINEMATIC :: 0x62
@(private = "file")
LAST_CINEMATIC :: 0x72
// Game file loaded after every skill, ending its cinematic.
@(private = "file")
MAGRET_FILE :: 0xf

// The skills with one, a bit each in the config's `scenes`, in order, then
// 211. Which skill plays is the game's to say, not its first file: the first
// file loaded is the same for several of them.
@(private = "file")
FIRST_SKILL :: 60
@(private = "file")
LAST_SKILL :: 75
@(private = "file")
OTHER_SKILL :: 211
// The config's `scenes` with every cinematic.
@(private)
CINEMATICS_ALL :: (1 << (LAST_SKILL - FIRST_SKILL + 2)) - 1

@(private = "file")
skill_bit :: proc() -> int {
	if cpu.lbu(ACTION_KIND) != 4 {
		return 0
	}
	switch s := cpu.lhu(ACTION_SKILL); s {
	case FIRST_SKILL ..= LAST_SKILL:
		return 1 << (s - FIRST_SKILL)
	case OTHER_SKILL:
		return 1 << (LAST_SKILL - FIRST_SKILL + 1)
	}
	return 0
}

// Longest a skip may run without reaching MAGRET (a minute at 60 a second),
// in case a cinematic ends some other way.
@(private = "file")
SKIP_LIMIT :: 3600

@(private)
cinematics: struct {
	// The cinematic playing (its bit in the config's `seen`), or 0.
	playing:  int,
	// Vblanks the current skip has run; -1 while not skipping.
	skipped:  int,
	// The battle loaded MAGRET since the last vblank.
	returned: bool,
	// A dragon's scene is on: not the battle's ground, air or weather.
	scene:    bool,
	// Vblanks since it began, and whether it shows as the console did, 4:3:
	// most have painted backdrops that end with the console's screen.
	since:    int,
	coming:   bool, // a skill that will play one
	// When the narrow view came, -1 once it is over.
	at:       int,
	narrow:   bool,
}

// The desert the story opens on, by night and by day: the sky and the sand of
// its level shots end at the console's screen, black past it on the left.
@(private = "file")
OPENING := [?]u32{0x081e, 0x0817}

// The dragon forms, Ryu's and Fou-Lu's: one scene for them all, whose wall of
// light the wide view goes on with (render/wide.odin, beam_draw).
@(private = "file")
FORM_FIRST :: 211
@(private = "file")
FORM_LAST :: 224
// The other skills whose scenes fill the wide view.
@(private = "file")
SCENES_WIDE := [?]u32{60, 64, 66, 69, 74, 245, 249}
// Vblanks the wide view waits at most for the flash that hides its change.
@(private = "file")
NARROW_WAIT :: 240
// The round's action: its kind and skill.
@(private = "file")
ACTION_KIND :: 0x8011e0c1
@(private = "file")
ACTION_SKILL :: 0x8011e0c2

@(private = "file")
scene_begin :: proc() {
	if !cinematics.scene {
		if !cinematics.coming {
			cinematics.since, cinematics.at = 0, 0
		}
		cinematics.scene = true
	}
}

// The wide view gives way under a scene's first flash, and comes back with
// the battle.
@(private = "file")
scene_view :: proc() {
	on := cinematic_scene() || cinematics.coming && cpu.lhu(GAME_MODE) == MODE_BATTLE
	cinematics.since += 1
	host.sides_lit = config.window.widescreen && (cinematics.narrow || mdec.movie_playing())
	if !on && config.window.widescreen && slice.contains(OPENING[:], cpu.lhu(MAP_ID)) {
		cinematics.narrow, host.sides_lit = true, true
		render.wide.on = false
		return
	}
	if !on || !config.window.widescreen {
		if cinematics.narrow {
			cinematics.narrow = false
			render.wide.on = config.window.widescreen
		}
		return
	}
	a := render.finish_average
	light := (a.r + a.g + a.b) / 3
	dark := light > 0 && light < 0.004
	skill := cpu.lhu(ACTION_SKILL)
	fills := skill >= FORM_FIRST && skill <= FORM_LAST || slice.contains(SCENES_WIDE[:], skill)
	if cinematics.narrow {
		// A scene that fills the wide view takes it back in the dark.
		if fills && cinematics.since - cinematics.at > 20 && (dark || cinematics.since - cinematics.at > NARROW_WAIT) {
			cinematics.narrow, cinematics.at = false, -1
			render.wide.on = true
			return
		}
		// (A setting changed meanwhile turns it on again.)
		render.wide.on = false
		return
	}
	if cinematics.at < 0 {
		return
	}
	// The battle freezes first, a copy of the console's screen.
	frozen := cpu.vblanks() - render.screen_copied < 120
	if frozen || !fills && cinematics.scene && (cinematics.since > 20 && dark || cinematics.since > NARROW_WAIT) {
		cinematics.narrow, cinematics.at = true, cinematics.since
		render.wide.on = false
	}
}

// Game files of the dragon attacks (MDEMO060 to MDEMO249), whose scenes have
// no companion file.
@(private = "file")
FIRST_DEMO :: 279
@(private = "file")
LAST_DEMO :: 293

// Game files of the battlefields and the bosses (BWORLD).
@(private = "file")
GROUND_FIRST :: 331
@(private = "file")
GROUND_LAST :: 331 + 130 + 32

// Whether the battle shows a skill's own scene.
@(private)
cinematic_scene :: proc() -> bool {
	return cinematics.scene && cpu.lhu(GAME_MODE) == MODE_BATTLE
}

@(private)
cinematics_init :: proc() -> bool {
	cinematics.skipped = -1
	spu.read_start_hook = cinematics_read
	return true
}

// A read starts at lba: note a cinematic's companion file or MAGRET.
@(private = "file")
cinematics_read :: proc(lba: u32) {
	if cpu.lhu(GAME_MODE) != MODE_BATTLE {
		return
	}
	if lba == cpu.lw(FILE_TABLE + MAGRET_FILE * 4) {
		cinematics.returned = true
		cinematics.scene, cinematics.coming = false, false
		return
	}
	for f in u32(FIRST_DEMO) ..= LAST_DEMO {
		if lba == cpu.lw(FILE_TABLE + f * 4) {
			scene_begin()
		}
	}
	// The battle's own ground is loaded again: the scene is over.
	if (cinematics.scene || cinematics.coming) && lba >= cpu.lw(FILE_TABLE + GROUND_FIRST * 4) && lba <= cpu.lw(FILE_TABLE + GROUND_LAST * 4) {
		cinematics.scene, cinematics.coming = false, false
	}
	// One of them has no such file.
	if cpu.lbu(ACTION_KIND) == 4 && !cinematics.scene && !cinematics.coming {
		switch cpu.lhu(ACTION_SKILL) {
		case 69:
			scene_begin()
		case 67 ..= 73:
			// The rest load it after the battle's picture has frozen.
			cinematics.coming, cinematics.since, cinematics.at = true, 0, 0
		}
	}
	if cinematics.playing != 0 {
		return
	}
	for f in u32(FIRST_CINEMATIC) ..= LAST_CINEMATIC {
		if lba == cpu.lw(FILE_TABLE + f * 4) {
			cinematics.playing = skill_bit()
			scene_begin()
			// One asked for in the debug menu is there to be watched.
			if config.battle_skip_seen && config.battle_seen & cinematics.playing != 0 && !debug_casting() {
				cinematics.skipped = 0
				host.osd_toast(say("Pulando a cena, que voce ja viu", "Skipping a scene you have seen"))
			}
			return
		}
	}
}

@(private)
cinematics_vblank :: proc() {
	scene_view()
	if cinematics.playing == 0 {
		cinematics.returned = false
		return
	}
	ended: bool = cinematics.returned || cpu.lhu(GAME_MODE) != MODE_BATTLE
	cinematics.returned = false
	if cinematics.skipped >= 0 {
		cinematics.skipped += 1
		ended ||= cinematics.skipped > SKIP_LIMIT
		host.skipping = !ended
		// Keep the picture held through the next present.
		host.hold_picture = ended ? 0 : 1
	}
	if !ended {
		return
	}
	if .Game in core.trace.active {
		core.tracef(.Game, "cinematic %x ended, %d vblanks skipped", cinematics.playing, cinematics.skipped)
	}
	if cinematics.skipped < 0 && config.battle_seen & cinematics.playing == 0 {
		config.battle_seen |= cinematics.playing
		buf: [16]u8
		config_write({{"battle", "scenes", strconv.write_int(buf[:], i64(config.battle_seen), 10)}})
	}
	cinematics.playing = 0
	cinematics.skipped = -1
}
