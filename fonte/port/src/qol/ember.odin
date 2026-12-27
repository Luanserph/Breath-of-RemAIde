// What the port's own menus are drawn with, in the window over the game's
// picture (host.cover_hook) at the window's full size: letters, marks and
// strokes of ink from ember_art.png (tools/ember_art.py), and the game's own
// pixels large beside them. The options are in ember_options.odin, the camp
// menu in ember_camp.odin.
//
// Sizes are in 1/1440 of the window's height (em.u).
package qol

import "core:bytes"
import "core:image/png"
import "core:math"
import "core:strings"
import "core:time"
import sdl "vendor:sdl2"

import cpu "ps:psx/cpu"
import host "ps:psx/host"
import render "ps:psx/render"

@(private = "file", rodata)
ART := #load("ember_art.png")

@(private)
EM_INK :: [3]f32{0.055, 0.030, 0.038}
@(private)
EM_CREAM :: [3]f32{0.96, 0.91, 0.80}
@(private)
EM_DULL :: [3]f32{0.74, 0.66, 0.56}
@(private)
EM_EMBER :: [3]f32{0.94, 0.62, 0.23}
@(private)
EM_DARK :: [3]f32{0.17, 0.07, 0.05}

@(private)
em: struct {
	next_cover: proc(r: ^sdl.Renderer, w, h: i32),
	next_pad:   proc(held: u16) -> u16,
	next_key:   proc(k: sdl.KeyboardEvent) -> bool,
	tex:        ^sdl.Texture,
	failed:     bool,
	over:       bool,
	begun:      time.Tick,
	r:          ^sdl.Renderer,
	w, h, u:    f32,
	now:        f64,
	drawn_at:   f64,
	dt:         f32,
	held:       u16,
	repeat_at:  f64,
	// The field as last seen, blurred: smaller each, and back.
	back:       [5]^sdl.Texture,
	back_at:    f64,
	back_ok:    bool,
	faces:      [CHAR_COUNT]^sdl.Texture,
	faces_hash: u64,
	faces_hd:   [CHAR_COUNT]^sdl.Texture, // of the packs, when there
	pictures:   map[u64]^sdl.Texture,
}

@(private)
ember_init :: proc() -> bool {
	em.begun = time.tick_now()
	em.next_cover, em.next_pad, em.next_key = host.cover_hook, host.pad_hook, host.key_hook
	host.cover_hook, host.pad_hook, host.key_hook = ember_draw, ember_pad, ember_key
	return true
}

@(private)
ember_on :: proc() -> bool {
	return config.window_new_menu && ember_can()
}

// The options are drawn whichever menu is asked for.
@(private)
ember_can :: proc() -> bool {
	return host.draw_shape != nil && !em.failed
}

@(private)
ember_now :: proc() -> f64 {
	return autoplay_on() ? f64(cpu.vblanks()) / 60 : time.duration_seconds(time.tick_since(em.begun))
}

@(private = "file")
ember_key :: proc(k: sdl.KeyboardEvent) -> bool {
	if k.keysym.scancode == .F1 {
		if k.type == .KEYDOWN && k.repeat == 0 {
			hub_toggle()
		}
		return true
	}
	return em.next_key != nil && em.next_key(k)
}

@(private = "file")
ember_pad :: proc(held: u16) -> u16 {
	fresh := held & ~em.held
	em.held = held
	if !hub_open() {
		return camp_pad(em.next_pad != nil ? em.next_pad(held) : held)
	}
	// The ways repeat while held.
	WAYS :: host.PAD_UP | host.PAD_DOWN | host.PAD_LEFT | host.PAD_RIGHT
	now := ember_now()
	if fresh & WAYS != 0 {
		em.repeat_at = now + 0.36
	} else if held & WAYS != 0 && now >= em.repeat_at {
		em.repeat_at = now + 0.085
		fresh |= held & WAYS
	}
	return hub_pad(fresh, held)
}

@(private = "file")
ember_draw :: proc(r: ^sdl.Renderer, w, h: i32) {
	// The minimap's inset gives way too.
	if up := hub_shows() || hub_open() || ember_on() && camp_shows(); up != em.over {
		em.over = up
		host.osd_inset_covered = up || title_shows()
	}
	// The game's own picture is black under the new camp menu.
	host.cover_whole = ember_on() && camp_shows()
	if w >= 64 && h >= 64 && ember_can() {
		em.r, em.w, em.h, em.u = r, f32(w), f32(h), f32(h) / 1440
		em.now = ember_now()
		em.dt = f32(clamp(em.now - em.drawn_at, 0, 0.1))
		em.drawn_at = em.now
		back_keep()
		if (ember_on() && camp_shows() || hub_open() || hub_shows()) && em_load() {
			if ember_on() {
				camp_draw()
			}
			if em.next_cover != nil {
				em.next_cover(r, w, h)
			}
			hub_draw()
			return
		}
	}
	if em.next_cover != nil {
		em.next_cover(r, w, h)
	}
}

// The letters and marks are there, for others that draw in the window.
@(private)
em_ready :: proc() -> bool {
	return em.r != nil && ember_can() && em_load()
}

@(private = "file")
em_load :: proc() -> bool {
	if em.tex != nil || em.failed {
		return !em.failed
	}
	em.failed = true
	im, err := png.load_from_bytes(ART)
	if err != nil {
		return false
	}
	defer png.destroy(im)
	if im.channels < 1 || im.depth != 8 || im.width != EMBER_W || im.height != EMBER_H {
		return false
	}
	// White, as clear as the picture is dark.
	from := bytes.buffer_to_bytes(&im.pixels)
	px := make([][4]u8, EMBER_W * EMBER_H)
	defer delete(px)
	for &p, i in px {
		p = {255, 255, 255, from[i * im.channels]}
	}
	em.tex = sdl.CreateTexture(em.r, .ABGR8888, .STATIC, EMBER_W, EMBER_H)
	if em.tex == nil {
		return false
	}
	sdl.UpdateTexture(em.tex, nil, raw_data(px), EMBER_W * 4)
	sdl.SetTextureScaleMode(em.tex, .Linear)
	em.failed = false
	return true
}

// ------------------------------------------------------------------ the field

// Keep the field's picture while someone walks in it, blurred by drawing it
// ever smaller and back: it lies under the camp menu.
@(private = "file")
back_keep :: proc() {
	if hub_open() || !has_control() || em.now - em.back_at < 0.12 && em.back_ok {
		return
	}
	em.back_at = em.now
	SIZES :: [5][2]i32{{640, 360}, {320, 180}, {160, 90}, {320, 180}, {640, 360}}
	for size, i in SIZES {
		if em.back[i] == nil {
			em.back[i] = sdl.CreateTexture(em.r, .ABGR8888, .TARGET, size.x, size.y)
			if em.back[i] == nil {
				return
			}
			sdl.SetTextureScaleMode(em.back[i], .Linear)
		}
	}
	for size, i in SIZES {
		sdl.SetRenderTarget(em.r, em.back[i])
		if i == 0 {
			em.back_ok = host.picture_put({0, 0, size.x, size.y})
		} else {
			sdl.SetTextureBlendMode(em.back[i - 1], .NONE)
			sdl.RenderCopy(em.r, em.back[i - 1], nil, nil)
		}
	}
	sdl.SetRenderTarget(em.r, nil)
}

// The kept field over the window, darkened to `light`.
@(private)
em_back :: proc(light, a: f32) {
	if !em.back_ok || em.back[4] == nil {
		em_fill(0, 0, em.w, em.h, EM_INK, a)
		return
	}
	t := em.back[4]
	c := em_byte(light)
	sdl.SetTextureColorMod(t, c, em_byte(light * 0.92), em_byte(light * 0.90))
	sdl.SetTextureAlphaMod(t, em_byte(a))
	sdl.SetTextureBlendMode(t, .BLEND)
	// Filled, breathing a little.
	k := max(em.w / 640, em.h / 360) * (1.03 + 0.012 * f32(math.sin(em.now * 0.21)))
	d := sdl.FRect{(em.w - 640 * k) / 2, (em.h - 360 * k) / 2, 640 * k, 360 * k}
	sdl.RenderCopyF(em.r, t, nil, &d)
}

// ------------------------------------------------------------------- drawing

@(private)
em_byte :: proc(v: f32) -> u8 {
	return u8(clamp(v, 0, 1) * 255 + 0.5)
}

@(private)
em_ease :: proc(t: f32) -> f32 {
	t := clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
}

// Bring v toward `to`, near it in about 1 / rate seconds.
@(private)
em_toward :: proc(v: ^f32, to, rate: f32) {
	v^ += (to - v^) * (1 - math.exp(-rate * em.dt))
	if abs(to - v^) < 0.002 {
		v^ = to
	}
}

@(private)
em_fill :: proc(x0, y0, x1, y1: f32, col: [3]f32, a: f32) {
	if a <= 0.003 {
		return
	}
	sdl.SetRenderDrawBlendMode(em.r, .BLEND)
	sdl.SetRenderDrawColor(em.r, em_byte(col.r), em_byte(col.g), em_byte(col.b), em_byte(a))
	d := sdl.FRect{x0, y0, x1 - x0, y1 - y0}
	sdl.RenderFillRectF(em.r, &d)
}

// A shade over the box, a0 strong at its start and a1 at its end, eased.
@(private)
em_shade :: proc(x0, y0, x1, y1: f32, col: [3]f32, a0, a1: f32, down := false) {
	N :: 14
	v: [(N + 1) * 2]host.Shape_Vertex
	idx: [N * 6]i32
	for i in 0 ..= N {
		k := f32(i) / N
		c := sdl.Color{em_byte(col.r), em_byte(col.g), em_byte(col.b), em_byte(a0 + (a1 - a0) * em_ease(k))}
		if down {
			y := y0 + (y1 - y0) * k
			v[i * 2], v[i * 2 + 1] = {at = {x0, y}, color = c}, {at = {x1, y}, color = c}
		} else {
			x := x0 + (x1 - x0) * k
			v[i * 2], v[i * 2 + 1] = {at = {x, y0}, color = c}, {at = {x, y1}, color = c}
		}
		if i < N {
			b := i32(i * 2)
			copy(idx[i * 6:], []i32{b, b + 1, b + 2, b + 2, b + 1, b + 3})
		}
	}
	sdl.SetRenderDrawBlendMode(em.r, .BLEND)
	host.draw_shape(em.r, nil, raw_data(v[:]), len(v), raw_data(idx[:]), len(idx))
}

@(private)
em_piece :: proc(src: [4]f32, x, y, w, h: f32, col: [3]f32, a: f32, light := false, flip := false) {
	if a <= 0.003 {
		return
	}
	s := sdl.Rect{i32(src.x), i32(src.y), i32(src.z), i32(src.w)}
	d := sdl.FRect{x, y, w, h}
	sdl.SetTextureBlendMode(em.tex, light ? .ADD : .BLEND)
	sdl.SetTextureColorMod(em.tex, em_byte(col.r), em_byte(col.g), em_byte(col.b))
	sdl.SetTextureAlphaMod(em.tex, em_byte(a))
	sdl.RenderCopyExF(em.r, em.tex, &s, &d, 0, nil, flip ? .HORIZONTAL : .NONE)
}

// Mark m, `size` (units) high, its middle at x, y.
@(private)
em_mark :: proc(m: Ember_Mark, x, y, size: f32, col: [3]f32, a: f32, light := false, flip := false) {
	src := EMBER_MARKS[m]
	h := size * em.u
	w := h * src.z / src.w
	em_piece(src, x - w / 2, y - h / 2, w, h, col, a, light, flip)
}

// A stroke of ink over the box.
@(private)
em_band :: proc(x, y, w, h: f32, col: [3]f32, a: f32, m := Ember_Mark.Band) {
	em_piece(EMBER_MARKS[m], x, y, w, h, col, a)
}

@(private = "file")
glyph_of :: proc(face: Ember_Face, c: rune) -> Ember_Glyph {
	i := 0
	for k in EMBER_CHARS {
		if k == c {
			return EMBER_GLYPHS[face][i]
		}
		i += 1
	}
	return EMBER_GLYPHS[face]['?' - ' ']
}

@(private)
em_width :: proc(s: string, face: Ember_Face, size: f32) -> (w: f32) {
	for c in s {
		w += glyph_of(face, c).advance
	}
	return w * size * em.u / EMBER_SIZE[face]
}

// Text from x with its base line at y, `size` units high; how wide it was.
@(private)
em_text :: proc(s: string, face: Ember_Face, x, y, size: f32, col: [3]f32, a: f32, shade := true) -> f32 {
	k := size * em.u / EMBER_SIZE[face]
	drop := max(size * em.u / 28, 1)
	for pass in (shade ? 0 : 1) ..< 2 {
		pen := x
		for c in s {
			g := glyph_of(face, c)
			at := [2]f32{pen - 6 * k, y - EMBER_BASE[face] * k}
			src := [4]f32{f32(g.x), f32(g.y), f32(g.w), f32(g.h)}
			if pass == 0 {
				em_piece(src, at.x + drop, at.y + drop, src.z * k, src.w * k, {0.03, 0.01, 0.02}, a * 0.7)
			} else {
				em_piece(src, at.x, at.y, src.z * k, src.w * k, col, a)
			}
			pen += g.advance * k
		}
		if pass == 1 {
			return pen - x
		}
	}
	return 0
}

@(private)
em_text_right :: proc(s: string, face: Ember_Face, x, y, size: f32, col: [3]f32, a: f32, shade := true) {
	em_text(s, face, x - em_width(s, face, size), y, size, col, a, shade)
}

// Text broken into lines no wider than w; the base line under the last.
@(private)
em_paragraph :: proc(s: string, face: Ember_Face, x, y, w, size, step: f32, col: [3]f32, a: f32) -> f32 {
	y := y
	line := strings.builder_make(context.temp_allocator)
	rest := s
	for word in strings.split_iterator(&rest, " ") {
		had := strings.to_string(line)
		with := had == "" ? word : strings.concatenate({had, " ", word}, context.temp_allocator)
		if had != "" && em_width(with, face, size) > w {
			em_text(had, face, x, y, size, col, a)
			y += step * em.u
			with = word
		}
		strings.builder_reset(&line)
		strings.write_string(&line, strings.clone(with, context.temp_allocator))
	}
	em_text(strings.to_string(line), face, x, y, size, col, a)
	return y + step * em.u
}

// A number 0 .. 1 that is always the same for n.
@(private = "file")
chance :: proc(n: int) -> f32 {
	h := u32(n) * 374761393 + 668265263
	h = (h ~ (h >> 13)) * 1274126177
	return f32((h ~ (h >> 16)) & 0xffffff) / 16777216
}

// Embers that rise over the whole window.
@(private)
em_embers :: proc(n: int, a: f32) {
	for i in 0 ..< n {
		life := 7 + 8 * f64(chance(i * 7))
		at := em.now / life + f64(chance(i * 7 + 1))
		turn := int(math.floor(at))
		k := f32(at - math.floor(at))
		s := i * 131 + turn * 977
		x := chance(s) * em.w + math.sin(k * 5 + chance(s + 1) * 9) * 60 * em.u + k * 160 * em.u
		y := em.h * (1.04 - k * (0.5 + 0.5 * chance(s + 2)))
		size := 10 + 22 * chance(s + 3)
		bright := math.sin(k * math.PI) * (0.45 + 0.55 * math.sin(f32(em.now) * (3 + 4 * chance(s + 4)) + f32(i)))
		if bright > 0 {
			em_mark(.Glow, x, y, size * 2, {1, 0.42, 0.10}, bright * 0.45 * a, true)
			em_mark(.Glow, x, y, size * 0.7, {1, 0.85, 0.55}, bright * a, true)
		}
	}
}

// --------------------------------------------------------------- the portraits

FACE_PAGE_X :: 832
FACE_ROW_Y :: 192
FACE_CLUT_Y :: 511

// The party's portraits as the camp menu has them in VRAM, as they are: 40 x
// 48 pixels of sixteen colours.
@(private)
em_faces_read :: proc() {
	hash := u64(14695981039346656037)
	for y in i32(0) ..< 48 {
		for x in i32(0) ..< 62 { // and Fou-Lu's, above
			hash = (hash ~ u64(render.vram_at(FACE_PAGE_X + x, FACE_ROW_Y - 48 + y)^)) * 1099511628211
			hash = (hash ~ u64(render.vram_at(FACE_PAGE_X + x, FACE_ROW_Y + y)^)) * 1099511628211
		}
	}
	for i in i32(0) ..< 112 {
		hash = (hash ~ u64(render.vram_at(i, FACE_CLUT_Y)^)) * 1099511628211
	}
	if hash == em.faces_hash {
		return
	}
	em.faces_hash = hash
	for &t, i in em.faces {
		if t == nil {
			t = sdl.CreateTexture(em.r, .ABGR8888, .STATIC, 40, 48)
			if t == nil {
				return
			}
			sdl.SetTextureScaleMode(t, .Nearest)
			sdl.SetTextureBlendMode(t, .BLEND)
		}
		px: [40 * 48][4]u8
		for y in i32(0) ..< 48 {
			for x in i32(0) ..< 40 {
				u := 8 + 40 * i32(i % 6) + x
				k := render.vram_at(FACE_PAGE_X + u >> 2, FACE_ROW_Y - (i == 6 ? 48 : 0) + y)^ >> u32(u & 3 * 4) & 15
				c := render.vram_at(i32(i) * 16 + i32(k), FACE_CLUT_Y)^
				five :: proc(v: u16) -> u8 {
					return u8(v & 31 << 3 | v & 31 >> 2)
				}
				px[y * 40 + x] = {five(c), five(c >> 5), five(c >> 10), c == 0 ? 0 : 255}
			}
		}
		sdl.UpdateTexture(t, nil, raw_data(px[:]), 40 * 4)
		em.faces_hd[i] = nil
		if art, ok := render.hd_art_at(FACE_PAGE_X, 0, 8 + 40 * i32(i % 6), FACE_ROW_Y - (i == 6 ? 48 : 0), 40, 48, i32(i) * 16, FACE_CLUT_Y); ok {
			em.faces_hd[i] = em_art(art)
		}
	}
}

// A picture as a texture, kept by its hash; smooth or each pixel as it is.
@(private)
em_picture :: proc(hash: u64, px: [][4]u8, w, h: i32, smooth: bool) -> ^sdl.Texture {
	if tex, ok := em.pictures[hash]; ok {
		return tex
	}
	tex := sdl.CreateTexture(em.r, .ABGR8888, .STATIC, w, h)
	if tex == nil {
		return nil
	}
	sdl.UpdateTexture(tex, nil, raw_data(px), w * 4)
	sdl.SetTextureScaleMode(tex, smooth ? .Linear : .Nearest)
	sdl.SetTextureBlendMode(tex, .BLEND)
	em.pictures[hash] = tex
	return tex
}

// One of the packs' pictures (render.hd_art_at).
@(private)
em_art :: proc(art: render.Hd_Art) -> ^sdl.Texture {
	hash := u64(art.at) | 1 << 62
	if tex, ok := em.pictures[hash]; ok {
		return tex
	}
	w, h := art.w, art.h
	px := make([][4]u8, int(w * h), context.temp_allocator)
	for t, i in art.texels {
		a := t >> 24
		if a == 0 {
			continue
		}
		px[i] = {u8(min((t >> 16 & 255) * 255 / a, 255)), u8(min((t >> 8 & 255) * 255 / a, 255)), u8(min((t & 255) * 255 / a, 255)), u8(a)}
	}
	return em_picture(hash, px, w, h, true)
}

// Portrait i at x, y, each of its pixels `size` window pixels.
@(private)
em_face :: proc(i: int, x, y, size, light, a: f32, flip := false) {
	if i < 0 || i >= len(em.faces) || em.faces[i] == nil {
		return
	}
	c := em_byte(light)
	t := em.faces_hd[i] != nil ? em.faces_hd[i] : em.faces[i]
	sdl.SetTextureColorMod(t, c, c, c)
	sdl.SetTextureAlphaMod(t, em_byte(a))
	d := sdl.FRect{math.round(x), math.round(y), 40 * size, 48 * size}
	sdl.RenderCopyExF(em.r, t, nil, &d, 0, nil, flip ? .HORIZONTAL : .NONE)
}

// What is pressed for a console button on the device in use: its sign, the
// letter or the key, from x with its middle at y, `size` high. Returns where
// it ends.
@(private)
em_button :: proc(bit: u16, x, y, size: f32, a: f32) -> f32 {
	u := em.u
	bit := bit & (~bit + 1)
	face := ""
	switch device := host.input_device(); device {
	case .Keyboard:
		names: [1]string
		if host.key_sources(bit, names[:]) > 0 {
			face = names[0]
			switch face {
			case "Return":
				face = "Enter"
			case "Left Shift", "Right Shift":
				face = "Shift"
			case "Left Ctrl", "Right Ctrl":
				face = "Ctrl"
			case "Backspace":
				face = "Back"
			}
		}
	case .Xbox, .Nintendo, .PlayStation:
		if c, ok := host.pad_source(bit); ok {
			if device == .PlayStation && c <= .Y {
				SIGNS := [4]Ember_Mark{.Cross, .Circle, .Square, .Triangle}
				em_mark(SIGNS[int(c)], x + size / 2 * u, y, size, EM_CREAM, 0.9 * a)
				return x + size * u
			}
			face = PAD_CONTROL_NAMES[device][c]
			switch face {
			case "Minus":
				face = "-"
			case "Plus":
				face = "+"
			}
		}
	}
	if face == "" {
		switch bit {
		case host.PAD_CROSS, host.PAD_CIRCLE, host.PAD_SQUARE, host.PAD_TRIANGLE:
			m := bit == host.PAD_CROSS ? Ember_Mark.Cross : bit == host.PAD_CIRCLE ? .Circle : bit == host.PAD_SQUARE ? .Square : .Triangle
			em_mark(m, x + size / 2 * u, y, size, EM_CREAM, 0.9 * a)
			return x + size * u
		case host.PAD_L1:
			face = "L1"
		case host.PAD_R1:
			face = "R1"
		case host.PAD_L2:
			face = "L2"
		case host.PAD_R2:
			face = "R2"
		case:
			face = "Select"
		}
	}
	letter := size * 0.66
	tw := em_width(face, .Bold, letter)
	if len(face) == 1 {
		em_mark(.Dot, x + size / 2 * u, y, size * 1.12, EM_CREAM, 0.92 * a)
		em_text(face, .Bold, x + (size * u - tw) / 2, y + letter * 0.36 * u, letter, EM_DARK, a, false)
		return x + size * u
	}
	w := tw + size * 0.55 * u
	em_fill(x, y - size * 0.46 * u, x + w, y + size * 0.46 * u, EM_CREAM, 0.92 * a)
	em_text(face, .Bold, x + (w - tw) / 2, y + letter * 0.36 * u, letter, EM_DARK, a, false)
	return x + w
}

// A button and what it does, along a line; where the next goes.
@(private)
em_hint :: proc(bit: u16, s: string, x, y, a: f32) -> f32 {
	x := em_button(bit, x, y, 42, a) + 14 * em.u
	return x + em_text(s, .Bold, x, y + 11 * em.u, 32, EM_DULL, a) + 42 * em.u
}

// The kept field behind the game's own pages.
@(private)
em_wall :: proc() {
	W, H :: 320, 180
	if !em.back_ok || em.back[3] == nil {
		return
	}
	px := make([][4]u8, W * H, context.temp_allocator)
	sdl.SetRenderTarget(em.r, em.back[3])
	ok := sdl.RenderReadPixels(em.r, nil, u32(sdl.PixelFormatEnum.ABGR8888), raw_data(px), W * 4) == 0
	sdl.SetRenderTarget(em.r, nil)
	if ok {
		render.hd_wall_put(px, W, H, 0.42)
	}
}
