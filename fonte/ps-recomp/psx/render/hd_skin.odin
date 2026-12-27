// The looks of the menus' windows (not a PS1 feature). One set of art, whose
// paper is dyed when another look is asked for: the pieces are few (the paper
// repeats, its frame is eight corners) and the letters take their colour from
// the game's palettes, which hd_skin_ink turns light where the paper is dark.
package psx_render

Hd_Skin :: enum u8 {
	Classic, // paper and brass, as the game has them
	Night, // dark, with the brass kept
	Clear, // no frame, and what is behind shows through
	Ember, // warm ink and thin brass, with the choice in ember: the new menu's
}

hd_skin := Hd_Skin.Classic
@(private = "file")
dyed := Hd_Skin.Classic
// The paper's texels as they came, one entry after another.
@(private = "file")
plain: []u32

@(private = "file")
Part :: enum {
	None,
	Paper,
	Frame,
	Box, // paper with other things drawn on it
	Mark, // dark signs on paper
	Button, // a word on its plate, dull or chosen
	Wall, // what lies behind the menus
	Choice, // the bar on what is chosen
	Card, // the back of a card where no one is
	Plate, // light letters on a small plate
}

// What of an entry the looks change, by where it lies in the UI's sheets.
@(private = "file")
part_of :: proc(e: ^Hd_Entry) -> Part {
	if e.tx == max(u16) {
		return .Wrap_X in e.flags && .Wrap_Y in e.flags ? .Paper : e.flags == {} && e.scale == 4 ? .Wall : .None
	}
	if e.tp != 0 || e.ty != 0 || .Ink in e.flags {
		return .None
	}
	at := [4]i16{e.u, e.v, e.w, e.h}
	switch e.tx {
	case 832:
		if at.x < 32 && at.y < 48 && e.sw > 0 && e.clut_x < 0 {
			return .Frame
		}
		switch at {
		case {144, 0, 48, 13}, {144, 16, 48, 13}, {144, 32, 48, 13}, {144, 48, 48, 13}, {96, 0, 48, 35}:
			return .Button
		case {0, 128, 7, 8}, {8, 128, 8, 8}, {16, 128, 8, 7}, {24, 128, 8, 8}, {32, 128, 7, 7}:
			return .Choice
		case {208, 0, 42, 50}:
			return .Card
		case {16, 136, 16, 8}, {32, 136, 16, 8}, {48, 16, 12, 8}, {64, 16, 12, 8}, {80, 16, 16, 8}, {96, 16, 16, 8}, {88, 24, 24, 8}:
			return .Plate
		case {48, 0, 44, 82}, {96, 42, 48, 46}, {192, 88, 63, 30}:
			return .Box
		}
	case 960:
		switch at {
		case {168, 208, 8, 16}, {192, 208, 16, 16}, {208, 208, 16, 7}, {224, 208, 7, 16}, {232, 208, 2, 6}, {176, 210, 16, 14}:
			return .Box
		case {208, 217, 8, 5}, {240, 210, 8, 5}:
			return .Mark
		}
	}
	return .None
}

// Dye the art anew when the look changed. Between pictures.
hd_skin_apply :: proc() {
	if hd_skin == dyed || len(hd.entries) == 0 {
		return
	}
	n := 0
	for &e in hd.entries {
		n += part_of(&e) != .None ? int(e.sw) * int(e.sh) : 0
	}
	if plain == nil {
		plain = make([]u32, n)
		at := 0
		for &e in hd.entries {
			if part_of(&e) != .None {
				size := int(e.sw) * int(e.sh)
				copy(plain[at:], hd.texels[e.base:][:size])
				at += size
			}
		}
	}
	if n != len(plain) {
		return // a pack came since: leave it be
	}
	at := 0
	for &e in hd.entries {
		part := part_of(&e)
		if part == .None {
			continue
		}
		size := int(e.sw) * int(e.sh)
		for c, i in plain[at:][:size] {
			hd.texels[int(e.base) + i] = dye(c, part, hd_skin)
		}
		at += size
	}
	dyed = hd_skin
	hd.loads += 1
}

@(private = "file")
dye :: proc(c: u32, part: Part, skin: Hd_Skin) -> u32 {
	a := f32(c >> 24) / 255
	if skin == .Classic || a == 0 || skin != .Ember && part >= .Button {
		return c
	}
	v := [3]f32{f32(c >> 16 & 255), f32(c >> 8 & 255), f32(c & 255)} / (255 * a)
	light := v.r * 0.3 + v.g * 0.59 + v.b * 0.11
	// Paper is light and hardly yellow; the brass is yellower.
	yellow := v.r - v.b
	paper := part == .Paper ? 1 : smooth(0.34, 0.46, light) * (1 - smooth(0.20, 0.30, yellow))
	switch skin {
	case .Classic:
	case .Night:
		// The paper's grain, in the dark.
		k := clamp((light - 0.55) * 1.6 + 0.4, 0, 1)
		night := [3]f32{0.085, 0.085, 0.135} + [3]f32{0.075, 0.075, 0.105} * k
		if part == .Mark {
			night = {0.93, 0.88, 0.74} * (1 - smooth(0.25, 0.5, light)) + night * smooth(0.25, 0.5, light)
			paper = 1
		}
		v += (night - v) * paper
	case .Clear:
		if part == .Mark {
			v, a = {0.95, 0.93, 0.88}, a * (1 - smooth(0.25, 0.5, light))
		} else if part == .Frame {
			a = 0
		} else {
			v += ([3]f32{0.05, 0.045, 0.07} - v) * paper
			a *= 1 - 0.24 * paper
		}
	case .Ember:
		ink := [3]f32{0.080, 0.052, 0.060} + [3]f32{0.050, 0.036, 0.034} * clamp((light - 0.55) * 1.6 + 0.4, 0, 1)
		switch part {
		case .None:
		case .Paper:
			v = {0.100, 0.064, 0.070}
			a *= 0.74
		case .Mark:
			v = {0.95, 0.89, 0.77}
			a *= 1 - smooth(0.25, 0.5, light)
		case .Frame:
			// A thin line, no more.
			line := smooth(0.42, 0.72, light)
			v = {0.94, 0.62, 0.23}
			a *= 0.42 * line
		case .Choice:
			// Its edge whole; within it the words show through.
			edge := smooth(0.55, 0.85, a)
			v = {0.94, 0.56, 0.18}
			a = 0.30 + 0.62 * edge
		case .Card:
			a = 0
		case .Plate:
			v = {0.94, 0.70, 0.36}
			a *= smooth(0.50, 0.72, light)
		case .Wall:
			v = [3]f32{0.055, 0.032, 0.036} + v * 0.22
		case .Box:
			// Paper to ink; the plate round it, a dull violet, to a warmer dark.
			v += (ink - v) * paper
			dull := smooth(0.06, 0.16, light) * (1 - smooth(0.34, 0.46, light)) * (1 - smooth(0.16, 0.26, yellow))
			v += ([3]f32{0.115, 0.070, 0.072} - v) * dull * (1 - paper)
		case .Button:
			chosen := smooth(0.18, 0.30, v.r - v.b) * smooth(0.40, 0.55, v.r)
			dull := smooth(0.20, 0.28, light) * (1 - smooth(0.66, 0.78, light)) * (1 - chosen)
			v += ([3]f32{0.93, 0.56, 0.20} * (0.62 + 0.62 * light) - v) * chosen
			v += ([3]f32{0.125, 0.080, 0.080} * (0.7 + 0.9 * light) - v) * dull
		}
	}
	q := [4]u32{u32(clamp(v.r, 0, 1) * a * 255 + 0.5), u32(clamp(v.g, 0, 1) * a * 255 + 0.5), u32(clamp(v.b, 0, 1) * a * 255 + 0.5), u32(a * 255 + 0.5)}
	return q.a << 24 | q.r << 16 | q.g << 8 | q.b
}

// Whether the picture that lies behind the menus is there.
hd_has_wall :: proc() -> bool {
	for &e in hd.entries {
		if part_of(&e) == .Wall {
			return true
		}
	}
	return false
}

// Put a picture (RGBA, w x h) in the place of what lies behind the menus, as
// `light` as said: the field, for the new menu's pages.
hd_wall_put :: proc(px: [][4]u8, w, h: int, light: f32) {
	if hd_skin != .Ember || dyed != .Ember {
		return
	}
	for &e in hd.entries {
		if part_of(&e) != .Wall {
			continue
		}
		sw, sh := int(e.sw), int(e.sh)
		to := hd.texels[e.base:][:sw * sh]
		cols := make([][2]i32, sw, context.temp_allocator)
		for &c, x in cols {
			at := clamp((f32(x) + 0.5) / f32(sw) * f32(w) - 0.5, 0, f32(w - 1) - 0.01)
			c = {i32(at), i32((at - f32(int(at))) * 256)}
		}
		for y in 0 ..< sh {
			at := clamp((f32(y) + 0.5) / f32(sh) * f32(h) - 0.5, 0, f32(h - 1) - 0.01)
			row, fy := int(at), i32((at - f32(int(at))) * 256)
			// Darker toward its foot and its head.
			q := f32(y) / f32(sh) * 2 - 1
			k := i32(light * (1 - 0.35 * q * q) * 256)
			a, b := px[row * w:][:w], px[(row + 1) * w:][:w]
			for c, x in cols {
				v: [3]i32
				for i in 0 ..< 3 {
					p := i32(a[c.x][i]) * (256 - c.y) + i32(a[c.x + 1][i]) * c.y
					n := i32(b[c.x][i]) * (256 - c.y) + i32(b[c.x + 1][i]) * c.y
					v[i] = ((p * (256 - fy) + n * fy) >> 16) * k >> 8
				}
				to[y * sw + x] = 255 << 24 | u32(v.r + 5) << 16 | u32(v.g * 15 / 16 + 3) << 8 | u32(v.b * 15 / 16 + 4)
			}
		}
		hd.part_base, hd.part_n = int(e.base), sw * sh
		return
	}
}

@(private = "file")
smooth :: proc(lo, hi, x: f32) -> f32 {
	t := clamp((x - lo) / (hi - lo), 0, 1)
	return t * t * (3 - 2 * t)
}

// A letter's colours (its ink, and what is round it) on the paper as dyed:
// dark ones go light, and those that tell one word from the others brighter.
// shaders/hi_draw.glsl has it too.
@(private)
hd_skin_ink :: proc(ink, halo: [3]f32, figure: bool) -> ([3]f32, [3]f32) {
	light := ink.r * 0.3 + ink.g * 0.59 + ink.b * 0.11
	most, least := max(ink.r, ink.g, ink.b), min(ink.r, ink.g, ink.b)
	// The outlined figures, grey in battle: lighter over the scene.
	if figure && most - least < 0.16 {
		if halo.r * 0.3 + halo.g * 0.59 + halo.b * 0.11 < light {
			return {0.97, 0.96, 0.92}, halo
		}
	}
	if hd_skin == .Classic || light > 0.46 {
		return ink, halo
	}
	if most - least < 0.16 {
		return {0.94, 0.90, 0.79}, {0.05, 0.05, 0.08}
	}
	return ink / most * 0.62 + 0.34, {0.05, 0.05, 0.08}
}
