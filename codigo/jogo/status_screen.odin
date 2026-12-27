// The camp menu's Status screen laid out for the wide view (not a game
// feature): the character's data at the left, the battle records at the
// right, and between them the character's own picture, from head to foot.
//
// The pictures are files of the player's, one a character, in the folder
// `personagens` beside bof4.ini, by the character's name (ryu.png, nina.png,
// cray.png, scias.png, ursula.png, ershin.png, foulu.png; .jpg does too).
// The folder's `retratos` holds portraits the same way, put in the place of
// the menus' own. With no picture at all, or without the wide view, the
// screen stays as the game has it.
//
// The screen's windows are drawn by one function a kind from their record:
// s16 x and y at +8, the party slot shown at +0xc. The second kind has the
// Exp window too, which goes left with the character's data: its prims are
// moved once drawn. They slide in from
// the sides; the picture rises between them by as much.
package qol

import "core:fmt"
import "core:os"

import cpu "ps:psx/cpu"
import render "ps:psx/render"

// The draws of window kinds 11 and 12 (no arguments, the window in
// WIN_CURRENT).
@(private = "file")
STATUS_DRAW :: 0x801b0218
@(private = "file")
RECORDS_DRAW :: 0x801b0cac
// Kind 3, the party's windows: they wait past the sides of the PS1's screen,
// where the wide view would show them.
@(private = "file")
PARTY_DRAW :: 0x801ac7d8
@(private = "file")
WIN_X :: 8
@(private = "file")
WIN_SLOT :: 0xc
// Where the status window comes from and rests.
@(private = "file")
SLIDE_FROM :: -72
@(private = "file")
SLIDE_TO :: 16

@(private = "file")
STATUS_WIN :: 0x8011dd4c // u8 1 in use, +2 u8 its kind
@(private = "file")
WIN_KIND :: 2
@(private = "file")
STATUS_KIND :: 11
// What the second window draws left of this from its x is the Exp window.
@(private = "file")
EXP_RIGHT :: 46

// How far apart the windows are moved.
@(private = "file")
LEFT_BY :: 44
@(private = "file")
RIGHT_BY :: 42
// The picture's middle and top.
@(private = "file")
PICTURE_AT :: [2]int{190, 41}
// Vblanks after the screen's last picture its layout still holds.
@(private = "file")
PARTY_AWAY_VBLANKS :: 8
// Frames a picture takes to come up when another character is chosen, and
// from how far below.
@(private = "file")
RISE_FRAMES :: 9
@(private = "file")
RISE :: 210

@(private = "file")
LAYER_ADD :: 0x8013ae34 // a0 = layer 0..5, a1 = bytes: commit the prim at SPRITE_PACKETS
@(private = "file")
MENU_LAYER :: 1

@(private = "file")
NAMES := [CHAR_COUNT]string{"ryu", "nina", "cray", "scias", "ursula", "ershin", "foulu"}
@(private = "file")
FOLDER :: "personagens"

@(private = "file")
status: struct {
	draw, records: cpu.Func_Proc,
	party:         cpu.Func_Proc,
	any:           bool,
	shown:         u32,
	since:         u32, // GAME_FRAME the character shown was chosen at
	last:          u32, // and the last one it was drawn at
	drawn:         bool, // for the picture being made
}

@(private)
status_screen_init :: proc() -> bool {
	ok: bool
	if status.draw, ok = cpu.hook_overlay(STATUS_DRAW, SLOT_MENU, CAMP_ID, status_draw); !ok {
		fmt.eprintf("qol: camp menu function %08x not found\n", STATUS_DRAW)
		return false
	}
	if status.records, ok = cpu.hook_overlay(RECORDS_DRAW, SLOT_MENU, CAMP_ID, records_draw); !ok {
		fmt.eprintf("qol: camp menu function %08x not found\n", RECORDS_DRAW)
		return false
	}
	if status.party, ok = cpu.hook_overlay(PARTY_DRAW, SLOT_MENU, CAMP_ID, party_draw); !ok {
		fmt.eprintf("qol: camp menu function %08x not found\n", PARTY_DRAW)
		return false
	}
	return true
}

// Read the player's pictures. Call once the HD pack is loaded.
@(private)
status_pictures_load :: proc() {
	find :: proc(folder, name: string) -> (path: string, ok: bool) {
		for ext in ([?]string{"png", "jpg", "jpeg"}) {
			path = fmt.tprintf("%s/%s.%s", folder, name, ext)
			if os.exists(path) {
				return path, true
			}
		}
		return "", false
	}
	for name, i in NAMES {
		if path, ok := find(FOLDER, name); ok {
			status.any |= render.hd_picture_load(i, path)
		}
		// The party's portraits: 40 x 48 in a row of the menu sheet.
		if path, ok := find(FOLDER + "/retratos", name); ok && i < 6 {
			render.hd_replace(832, 0, i16(8 + 40 * i), 192, 40, 48, path)
		}
	}
}

@(private = "file")
laid_out :: proc() -> bool {
	return status.any && render.hd.on && render.wide_margin() > 0
}

@(private = "file")
status_draw :: proc() {
	if !laid_out() {
		status.draw()
		return
	}
	if !status.drawn {
		picture_draw()
	}
	status.drawn = false
	win := cpu.lw(WIN_CURRENT)
	x := i32(i16(cpu.lhu(win + WIN_X)))
	cpu.sh(win + WIN_X, u32(x - LEFT_BY) & 0xffff)
	status.draw()
	cpu.sh(win + WIN_X, u32(x) & 0xffff)
}

@(private = "file")
records_draw :: proc() {
	if !laid_out() {
		status.records()
		return
	}
	// Behind every window: before the first to be drawn.
	picture_draw()
	status.drawn = true
	win := cpu.lw(WIN_CURRENT)
	x := i32(i16(cpu.lhu(win + WIN_X)))
	cpu.sh(win + WIN_X, u32(x + RIGHT_BY) & 0xffff)
	lo := cpu.lw(SPRITE_PACKETS)
	status.records()
	prims_move(lo, cpu.lw(SPRITE_PACKETS), x + RIGHT_BY + EXP_RIGHT, {-LEFT_BY - RIGHT_BY, 0})
	cpu.sh(win + WIN_X, u32(x) & 0xffff)
}

@(private = "file")
party_draw :: proc() {
	lo := cpu.lw(SPRITE_PACKETS)
	status.party()
	coming := cpu.lbu(STATUS_WIN) == 1 && cpu.lbu(STATUS_WIN + WIN_KIND) == STATUS_KIND
	if laid_out() && (coming || render.wide_use != 0 && cpu.vblanks() - render.wide_use <= PARTY_AWAY_VBLANKS) {
		// Out of the picture.
		prims_move(lo, cpu.lw(SPRITE_PACKETS), max(i32), {0, 480})
	}
}

// Move the prims of the packets in [lo, hi) that start left of `edge`.
@(private = "file")
prims_move :: proc(lo, hi: u32, edge: i32, by: [2]i32) {
	for a := lo; a < hi; {
		n := cpu.lbu(a + 3)
		for w := u32(0); w < n; {
			at := a + 4 + w * 4
			lay := command_layout(cpu.lw(at) >> 24)
			size := max(u32(lay.size), 1)
			if w + size > n {
				break
			}
			left := max(i32)
			for v in 0 ..< lay.verts {
				left = min(left, i32(i16(cpu.lhu(at + u32(lay.vert[v]) * 4))))
			}
			if lay.verts > 0 && left < edge {
				for v in 0 ..< lay.verts {
					p := at + u32(lay.vert[v]) * 4
					cpu.sh(p, u32(i32(i16(cpu.lhu(p))) + by.x) & 0xffff)
					cpu.sh(p + 2, u32(i32(i16(cpu.lhu(p + 2))) + by.y) & 0xffff)
				}
			}
			w += size
		}
		a += 4 * (n + 1)
	}
}

@(private = "file")
picture_draw :: proc() {
	render.wide_use = cpu.vblanks()
	slot := cpu.lbu(STATUS_WIN + WIN_SLOT)
	if slot >= PARTY_SLOT_COUNT {
		return
	}
	who := cpu.lbu(PARTY_SLOTS + slot)
	x := i32(i16(cpu.lhu(STATUS_WIN + WIN_X)))
	slid := clamp(f32(x - SLIDE_FROM) / (SLIDE_TO - SLIDE_FROM), 0, 1)
	now := cpu.lw(GAME_FRAME)
	if who != status.shown || now - status.last > 30 {
		status.shown, status.since = who, now
	}
	status.last = now
	if who >= CHAR_COUNT || !render.hd_picture_loaded(int(who)) {
		return
	}
	left := 1 - min(slid, min(f32(now - status.since) / RISE_FRAMES, 1))
	at := PICTURE_AT
	prim := cpu.lw(SPRITE_PACKETS)
	cpu.sw(prim, 0x01000000)
	cpu.sw(prim + 4, render.hd_picture_word(int(who), at.x, at.y + int(RISE * left * left)))
	game_routine(LAYER_ADD, {MENU_LAYER, 8, 0, 0, 0})
}
