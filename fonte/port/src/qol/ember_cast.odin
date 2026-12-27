// What the game's camp menu draws in a frame, as things instead of pixels:
// words, signs, bars and frames, each with the window it is of. The new menu's
// pages (ember_pages.odin) are laid out from them, and the game's own prims are
// left out of its picture while they are: every choice, list and number stays
// the game's.
//
// Each prim passes PRIM_COMMIT (a1 bytes at SPRITE_PACKETS) once built. A
// letter is a sprite of the menu font, 32 cells of 8 x 12 a row, codes from 32 at
// (0, 64).
package qol

import "core:fmt"
import "core:os"

import cpu "ps:psx/cpu"

@(private)
Cast_Kind :: enum u8 {
	Word, // text: chars, clut its colour
	Sign, // a sprite
	Fill, // a flat rectangle
	Line,
}

@(private)
Cast_Thing :: struct {
	kind:       Cast_Kind,
	win:        u32, // the window record drawn
	x, y, w, h: i32,
	tx, ty:     u16, // texture page
	u, v:       u8,
	sw, sh:     u8, // texels
	clut:       u16, // as in the prim; a word's colour
	color:      u32,
	from, n:    int, // a word's letters, in Cast.text
	small:      bool, // a word in the figures' little letters
}

@(private)
Cast :: struct {
	things: [dynamic]Cast_Thing,
	text:   [dynamic]u8,
	at:     u64, // vblank
}

@(private)
troupe: struct {
	commit:  cpu.Func_Proc,
	making:  Cast,
	shown:   Cast,
	page:    [2]u16, // the draw mode's texture page, by its last E1
	tp:      u16,
	log:     bool,
}

@(private = "file")
FONT_TX :: 960

@(private)
cast_init :: proc() -> bool {
	troupe.log = os.get_env("BOF4_MENULOG", context.temp_allocator) != ""
	ok: bool
	troupe.commit, ok = cpu.hook(PRIM_COMMIT, commit)
	return ok
}

// A frame of the game's ends (menu_draw.odin).
@(private)
cast_frame :: proc() {
	if len(troupe.making.things) > 0 {
		troupe.making.at = cpu.vblanks()
		troupe.making, troupe.shown = troupe.shown, troupe.making
		if troupe.log {
			dump()
		}
	}
	clear(&troupe.making.things)
	clear(&troupe.making.text)
}

@(private = "file")
dump :: proc() {
	@(static) last: u64
	sum: u64
	for t in troupe.shown.things {
		sum = (sum ~ u64(t.x) ~ u64(t.y) << 10 ~ u64(t.u) << 20 ~ u64(t.v) << 30 ~ u64(t.n) << 40) * 1099511628211
	}
	if sum == last {
		return
	}
	last = sum
	fmt.eprintln("CAST", cpu.vblanks())
	for t in troupe.shown.things {
		kind := t.win != 0 ? cpu.lbu(t.win + 2) : 99
		if t.kind == .Word {
			fmt.eprintfln("  %x k%d Word %d,%d c%d %q", t.win, kind, t.x, t.y, t.clut, string(troupe.shown.text[t.from:][:t.n]))
		} else {
			fmt.eprintfln("  %x k%d %v %d,%d %dx%d  %d %d uv %d,%d %dx%d clut %x col %x", t.win, kind, t.kind, t.x, t.y, t.w, t.h, t.tx, t.ty, t.u, t.v, t.sw, t.sh, t.clut, t.color)
		}
	}
}

@(private = "file")
commit :: proc() {
	if troupe.log || cpu.lhu(GAME_MODE) == 3 && cpu.lw(SLOT_MENU) == CAMP_ID && pages_on() {
		take(cpu.lw(SPRITE_PACKETS), cpu.state.r[5] & 0xff)
		if cpu.lhu(GAME_MODE) == 3 && pages_on() {
			return // the packet's room is the next one's
		}
	}
	troupe.commit()
}

@(private = "file")
take :: proc(at, bytes: u32) {
	for a := at; a < at + bytes; {
		n := cpu.lbu(a + 3)
		for w := u32(0); w < n; {
			p := a + 4 + w * 4
			word := cpu.lw(p)
			op := word >> 24
			if op == 0xe1 {
				troupe.page = {u16(word & 15) * 64, u16(word >> 4 & 1) * 256}
				troupe.tp = u16(word >> 7 & 3)
				w += 1
				continue
			}
			if op >> 5 == 2 && op & 8 != 0 {
				// A strip of lines, to its end mark.
				at0 := p + 4
				w += 2
				for w < n && cpu.lw(a + 4 + w * 4) & 0xf000f000 != 0x50005000 {
					if op & 0x10 != 0 {
						w += 1
					}
					at1 := a + 4 + w * 4
					x0, y0 := i32(i16(cpu.lhu(at0))), i32(i16(cpu.lhu(at0 + 2)))
					x1, y1 := i32(i16(cpu.lhu(at1))), i32(i16(cpu.lhu(at1 + 2)))
					append(&troupe.making.things, Cast_Thing{kind = .Line, win = cpu.lw(0x8011de24), color = word & 0xffffff, x = min(x0, x1), y = min(y0, y1), w = abs(x1 - x0), h = abs(y1 - y0)})
					at0 = at1
					w += 1
				}
				w += 1
				continue
			}
			lay := command_layout(op)
			size := max(u32(lay.size), 1)
			if w + size > n {
				break
			}
			thing(op, word & 0xffffff, p, lay)
			w += size
		}
		a += 4 * (n + 1)
	}
}

@(private = "file")
thing :: proc(op, color: u32, p: u32, lay: Layout) {
	xy :: proc(p: u32) -> (x, y: i32) {
		return i32(i16(cpu.lhu(p))), i32(i16(cpu.lhu(p + 2)))
	}
	t := Cast_Thing{win = cpu.lw(0x8011de24), color = color, tx = troupe.page.x, ty = troupe.page.y}
	switch op >> 5 {
	case 1:
		if lay.verts < 4 {
			return
		}
		x0, y0 := max(i32), max(i32)
		x1, y1 := min(i32), min(i32)
		u0, v0, u1, v1 := i32(255), i32(255), i32(0), i32(0)
		tex := op & 4 != 0
		for v in 0 ..< lay.verts {
			at := p + u32(lay.vert[v]) * 4
			x, y := xy(at)
			x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
			if tex {
				uv := cpu.lhu(at + 4)
				u0, v0, u1, v1 = min(u0, i32(uv & 255)), min(v0, i32(uv >> 8)), max(u1, i32(uv & 255)), max(v1, i32(uv >> 8))
			}
		}
		t.kind = tex ? .Sign : .Fill
		t.x, t.y, t.w, t.h = x0, y0, x1 - x0, y1 - y0
		if tex {
			t.u, t.v, t.sw, t.sh = u8(u0), u8(v0), u8(min(u1 - u0, 255)), u8(min(v1 - v0, 255))
			t.clut = u16(cpu.lhu(p + u32(lay.vert[0]) * 4 + 6))
			page := cpu.lhu(p + u32(lay.vert[1]) * 4 + 6)
			t.tx, t.ty = u16(page & 15) * 64, u16(page >> 4 & 1) * 256
		}
	case 2:
		if lay.verts < 2 {
			return
		}
		x0, y0 := xy(p + u32(lay.vert[0]) * 4)
		x1, y1 := xy(p + u32(lay.vert[1]) * 4)
		t.kind = .Line
		t.x, t.y, t.w, t.h = min(x0, x1), min(y0, y1), abs(x1 - x0), abs(y1 - y0)
	case 3:
		t.x, t.y = xy(p + 4)
		SIDES := [4]i32{0, 1, 8, 16}
		side := SIDES[op >> 3 & 3]
		t.w, t.h = side, side
		k := u32(8)
		if op & 4 != 0 {
			uv := cpu.lw(p + 8)
			t.u, t.v, t.clut = u8(uv), u8(uv >> 8), u16(uv >> 16)
			k = 12
		}
		if side == 0 {
			t.w, t.h = i32(cpu.lhu(p + k)), i32(cpu.lhu(p + k + 2))
		}
		t.sw, t.sh = u8(min(t.w, 255)), u8(min(t.h, 255))
		t.kind = op & 4 != 0 ? .Sign : .Fill
	case:
		return
	}
	c := &troupe.making
	code, step := 0, i32(0)
	if t.kind == .Sign && t.tx == FONT_TX && t.ty == 0 {
		switch {
		case t.sh == 12 && t.u % 8 == 0 && t.v >= 64 && (t.v - 52) % 12 == 0 && t.v < 148:
			code = int(t.u) / 8 + int(t.v - 52) / 12 * 32
			step = i32(cpu.lbu(FONT_WIDTHS + u32(code & 255)) & 15)
		case t.sw == 6 && t.sh == 8 && t.v == 224 && t.u % 6 == 0 && t.u <= 126:
			code = t.u < 60 ? int(t.u) / 6 + '0' : t.u == 126 ? '/' : t.u >= 66 ? int(t.u - 66) / 6 + '0' : 0
			step, t.small = 6, true
		case t.sw == 8 && t.sh == 12 && t.v == 208 && t.u >= 80 && t.u < 160:
			code = int(t.u - 80) / 8 + '0'
			step = 8
		}
	}
	if code != 0 {
		t.kind = .Word
		t.clut = t.clut & 0x3f
		// Along with the letter before it, across at most a space or two; the
		// letters that hang lie a pixel lower.
		if n := len(c.things); n > 0 {
			l := &c.things[n - 1]
			if l.kind == .Word && l.win == t.win && abs(l.y - t.y) <= 1 && l.clut == t.clut && l.small == t.small && t.x >= l.x + l.w - 4 && t.x <= l.x + l.w + (t.small ? 1 : 20) {
				for gap := t.x - (l.x + l.w); gap >= 5; gap -= 8 {
					append(&c.text, ' ')
					l.n += 1
				}
				append(&c.text, u8(code))
				l.n += 1
				l.w = t.x + step - l.x
				l.y = min(l.y, t.y)
				return
			}
		}
		t.from, t.n = len(c.text), 1
		append(&c.text, u8(code))
		t.w = step
	}
	append(&c.things, t)
}
