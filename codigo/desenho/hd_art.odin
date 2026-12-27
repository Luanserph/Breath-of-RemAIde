// Pictures of the player's own for the HD art (hd.odin): files beside the
// pack, read when the game starts, for the game's port to draw behind a
// menu (hd_picture) or to put in the place of an entry (hd_replace).
//
// A picture comes as anyone has it: on a white page or cut out, of any size.
// One without transparency on a light page has the page taken away from its
// borders in, its edge kept soft; it is cut to what is left, brought to the
// size it is drawn at, and laid over a soft shadow of itself.
package psx_render

import "core:fmt"
import "core:image"
import _ "core:image/jpeg"
import _ "core:image/png"
import "core:math"

HD_PICTURES :: 8

// Rows a picture is kept at: what a detail 4 picture shows of it and a
// little more.
@(private = "file")
PICTURE_H :: 900
// Texels clear round it, for its shadow.
@(private = "file")
SHADOW :: 28
@(private = "file")
SHADOW_DARK :: 0.62
// The dimmest a channel of the page is, and how much its colour may stray.
@(private = "file")
PAGE_LIGHT :: 228

@(private = "file")
Picture :: struct {
	base, w, h: i32,
}

@(private = "file")
pictures: [HD_PICTURES]Picture

// Straight colours and opacity, 0..1.
@(private = "file")
Image4 :: struct {
	px:   [][4]f32,
	w, h: int,
}

hd_picture_loaded :: proc(slot: int) -> bool {
	return pictures[slot].h > 0
}

// The GP0 word (a no-op to the PS1) that draws picture `slot` where the
// ordering table comes to it: its middle at column x, its top at row y.
hd_picture_word :: proc(slot: int, x, y: int) -> u32 {
	return 1 << 23 | u32(slot & 7) << 20 | u32(clamp(x + 256, 0, 1023)) << 10 | u32(clamp(y + 256, 0, 1023))
}

// Rows of the screen a picture takes, and the most columns: a wider one is
// made smaller, its foot where it was.
HD_PICTURE_ROWS :: 196
HD_PICTURE_COLUMNS :: 146

// Draw what a no-op word asks for.
hd_picture :: proc(w: u32) {
	if w >> 23 != 1 || !hd.on {
		return
	}
	p := &pictures[w >> 20 & 7]
	if p.h == 0 {
		return
	}
	scale := f32(p.h - 2 * SHADOW) / HD_PICTURE_ROWS
	if s := f32(p.w - 2 * SHADOW) / HD_PICTURE_COLUMNS; s > scale {
		scale = s
	}
	lower := HD_PICTURE_ROWS - f32(p.h - 2 * SHADOW) / scale
	x := f32(gpu.off_x) + f32(i32(w >> 10 & 1023) - 256)
	y := f32(gpu.off_y) + f32(i32(w & 1023) - 256)
	q := Hd_Blit {
		base = p.base, sw = p.w, sh = p.h,
		flags = {.Opaque},
		sx = scale, sy = scale,
		r = 128, g = 128, b = 128,
	}
	q.x0, q.y0 = x - f32(p.w) / scale / 2, y - SHADOW / scale + lower
	q.x1, q.y1, q.x2, q.y2 = q.x0, q.y0, q.x0 + f32(p.w) / scale, q.y0 + f32(p.h) / scale
	e := plot_env()
	m := Prim_Mode{}
	for &t in drawn_targets() {
		if t.shift > 0 {
			hd_issue(&t, &e, &m, q)
		}
	}
}

// Read the picture at `path` into a slot.
hd_picture_load :: proc(slot: int, path: string) -> bool {
	im, ok := image_read(path)
	if !ok {
		return false
	}
	defer delete(im.px)
	cut := image_cut(im)
	defer delete(cut.px)
	h := PICTURE_H
	w := max(cut.w * h / max(cut.h, 1), 1)
	if w > 2 * PICTURE_H {
		w = 2 * PICTURE_H
		h = max(cut.h * w / cut.w, 1)
	}
	big := image_size(cut, w, h)
	defer delete(big.px)
	base := i32(len(hd.texels))
	out := texels_more((w + 2 * SHADOW) * (h + 2 * SHADOW))
	image_shadowed(big, out)
	pictures[slot] = {base, i32(w + 2 * SHADOW), i32(h + 2 * SHADOW)}
	return true
}

// Put the picture at `path` in the place of the entries of the w x h
// rectangle at u, v of page tx, ty: filled, its middle kept.
hd_replace :: proc(tx, ty: u16, u, v, w, h: i16, path: string) -> bool {
	im, ok := image_read(path)
	if !ok {
		return false
	}
	defer delete(im.px)
	K :: 8
	W, H := int(w) * K, int(h) * K
	// The widest part of it with the rectangle's shape, from the top when
	// it is too tall: a face stands high in a portrait.
	cw, ch := im.w, im.w * H / W
	if ch > im.h {
		cw, ch = im.h * W / H, im.h
	}
	part := Image4{make([][4]f32, cw * ch), cw, ch}
	defer delete(part.px)
	x0 := (im.w - cw) / 2
	for y in 0 ..< ch {
		copy(part.px[y * cw:][:cw], im.px[y * im.w + x0:][:cw])
	}
	art := image_size(part, W, H)
	defer delete(art.px)
	base := u32(len(hd.texels))
	done := false
	for &e in hd.entries {
		if e.tx == tx && e.ty == ty && e.u == u && e.v == v && e.w == w && e.h == h {
			if !done {
				for &t, i in texels_more(W * H) {
					t = texel(art.px[i])
				}
				done = true
			}
			e.base, e.sw, e.sh, e.scale, e.ox, e.oy = base, u16(W), u16(H), K, 0, 0
		}
	}
	return done
}

@(private = "file")
texels_more :: proc(n: int) -> []u32 {
	was := hd.texels
	hd.texels = make([]u32, len(was) + n)
	copy(hd.texels, was)
	delete(was)
	hd.loads += 1
	return hd.texels[len(hd.texels) - n:]
}

// Premultiplied, as the pack's.
@(private = "file")
texel :: proc(c: [4]f32) -> u32 {
	a := clamp(c.a, 0, 1)
	v := [3]f32{clamp(c.r, 0, 1), clamp(c.g, 0, 1), clamp(c.b, 0, 1)} * a * 255 + 0.5
	return u32(a * 255 + 0.5) << 24 | u32(v.r) << 16 | u32(v.g) << 8 | u32(v.b)
}

@(private = "file")
image_read :: proc(path: string) -> (im: Image4, ok: bool) {
	src, err := image.load_from_file(path, {.alpha_add_if_missing})
	if err != nil {
		fmt.eprintln("hd: cannot read", path, err)
		return
	}
	defer image.destroy(src)
	if src.depth != 8 || src.channels != 4 || src.width < 8 || src.height < 8 || src.width * src.height > 64 << 20 {
		fmt.eprintln("hd: not a picture for here (8 bits a channel, colour):", path)
		return
	}
	im = {make([][4]f32, src.width * src.height), src.width, src.height}
	for &p, i in im.px {
		c := src.pixels.buf[i * 4:][:4]
		p = [4]f32{f32(c[0]), f32(c[1]), f32(c[2]), f32(c[3])} / 255
	}
	return im, true
}

// The picture without its page, cut to what is left.
@(private = "file")
image_cut :: proc(im: Image4) -> Image4 {
	w, h := im.w, im.h
	opaque := true
	for p in im.px {
		opaque &&= p.a > 0.99
	}
	light :: #force_inline proc(c: [4]f32) -> bool {
		return min(c.r, c.g, c.b) * 255 >= PAGE_LIGHT
	}
	if opaque && light(im.px[0]) && light(im.px[w - 1]) {
		page := im.px[0]
		// From the borders in, over what is as light as the page.
		seen := make([]bool, w * h)
		defer delete(seen)
		todo: [dynamic]int
		defer delete(todo)
		for i in 0 ..< w * h {
			x, y := i % w, i / w
			if (x == 0 || y == 0 || x == w - 1 || y == h - 1) && light(im.px[i]) {
				seen[i] = true
				append(&todo, i)
			}
		}
		for len(todo) > 0 {
			i := pop(&todo)
			x, y := i % w, i / w
			for d in ([4][2]int{{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) {
				a, b := x + d.x, y + d.y
				if a < 0 || b < 0 || a >= w || b >= h || seen[b * w + a] || !light(im.px[b * w + a]) {
					continue
				}
				seen[b * w + a] = true
				append(&todo, b * w + a)
			}
		}
		for i in 0 ..< w * h {
			if seen[i] {
				im.px[i] = {0, 0, 0, 0}
				continue
			}
			x, y := i % w, i / w
			edge := false
			for dy in -1 ..= 1 {
				for dx in -1 ..= 1 {
					a, b := x + dx, y + dy
					edge ||= a >= 0 && b >= 0 && a < w && b < h && seen[b * w + a]
				}
			}
			if edge {
				// Ink over the page: how dark it is says how much of it.
				c := &im.px[i]
				a := clamp(1 - (min(c.r, c.g, c.b) - 0.25) / 0.7, 0.05, 1)
				c^ = {clamp((c.r - page.r * (1 - a)) / a, 0, 1), clamp((c.g - page.g * (1 - a)) / a, 0, 1), clamp((c.b - page.b * (1 - a)) / a, 0, 1), a}
			}
		}
	}
	x0, y0, x1, y1 := w, h, -1, -1
	for p, i in im.px {
		if p.a > 0.1 {
			x0, x1 = min(x0, i % w), max(x1, i % w)
			y0, y1 = min(y0, i / w), max(y1, i / w)
		}
	}
	if x1 < x0 {
		x0, y0, x1, y1 = 0, 0, w - 1, h - 1
	}
	out := Image4{make([][4]f32, (x1 - x0 + 1) * (y1 - y0 + 1)), x1 - x0 + 1, y1 - y0 + 1}
	for y in 0 ..< out.h {
		copy(out.px[y * out.w:][:out.w], im.px[(y + y0) * w + x0:][:out.w])
	}
	return out
}

// The picture w x h large: smaller by the mean of what each texel covers,
// larger by a cubic through its neighbours.
@(private = "file")
image_size :: proc(im: Image4, w, h: int) -> Image4 {
	line :: proc(from: [][4]f32, n, stride: int, to: [][4]f32, m, step: int) {
		scale := f32(n) / f32(m)
		wide := max(scale, 1)
		for k in 0 ..< m {
			at := (f32(k) + 0.5) * scale - 0.5
			lo, hi := int(math.ceil(at - 2 * wide)), int(math.floor(at + 2 * wide))
			sum: [4]f32
			all: f32
			for i in lo ..= hi {
				t := abs(f32(i) - at) / wide
				c := t < 1 ? (1.5 * t - 2.5) * t * t + 1 : t < 2 ? ((-0.5 * t + 2.5) * t - 4) * t + 2 : 0
				sum += from[clamp(i, 0, n - 1) * stride] * c
				all += c
			}
			to[k * step] = sum / all
		}
	}
	// Premultiplied while it is mixed.
	src := make([][4]f32, len(im.px))
	defer delete(src)
	for p, i in im.px {
		src[i] = {p.r * p.a, p.g * p.a, p.b * p.a, p.a}
	}
	half := make([][4]f32, w * im.h)
	defer delete(half)
	for y in 0 ..< im.h {
		line(src[y * im.w:], im.w, 1, half[y * w:], w, 1)
	}
	out := Image4{make([][4]f32, w * h), w, h}
	for x in 0 ..< w {
		line(half[x:], im.h, w, out.px[x:], h, w)
	}
	for &p in out.px {
		a := clamp(p.a, 0, 1)
		p = a > 0.002 ? {clamp(p.r / a, 0, 1), clamp(p.g / a, 0, 1), clamp(p.b / a, 0, 1), a} : {}
	}
	return out
}

// The picture over its shadow, SHADOW clear round it.
@(private = "file")
image_shadowed :: proc(im: Image4, out: []u32) {
	w, h := im.w + 2 * SHADOW, im.h + 2 * SHADOW
	a, b := make([]f32, w * h), make([]f32, w * h)
	defer delete(a)
	defer delete(b)
	for y in 0 ..< im.h {
		for x in 0 ..< im.w {
			a[(y + SHADOW) * w + x + SHADOW] = im.px[y * im.w + x].a
		}
	}
	// Three means one after the other are near enough a bell.
	R :: SHADOW / 3 - 1
	for _ in 0 ..< 3 {
		for y in 0 ..< h {
			mean_line(a[y * w:], b[y * w:], w, 1, R)
		}
		for x in 0 ..< w {
			mean_line(b[x:], a[x:], h, w, R)
		}
	}
	for y in 0 ..< h {
		for x in 0 ..< w {
			dark := min(a[y * w + x] * 1.35, 1) * SHADOW_DARK
			c: [4]f32
			i, j := x - SHADOW, y - SHADOW
			if i >= 0 && j >= 0 && i < im.w && j < im.h {
				c = im.px[j * im.w + i]
			}
			over := c.a + dark * (1 - c.a)
			if over > 0 {
				ink := [3]f32{0.05, 0.03, 0.03}
				rgb := (c.rgb * c.a + ink * dark * (1 - c.a)) / over
				out[y * w + x] = texel({rgb.r, rgb.g, rgb.b, over})
			} else {
				out[y * w + x] = 0
			}
		}
	}
}

@(private = "file")
mean_line :: proc(from, to: []f32, n, stride, r: int) {
	sum: f32
	for i in 0 ..< min(r, n) {
		sum += from[i * stride]
	}
	for i in 0 ..< n {
		if i + r < n {sum += from[(i + r) * stride]}
		if i - r - 1 >= 0 {sum -= from[(i - r - 1) * stride]}
		to[i * stride] = sum / f32(2 * r + 1)
	}
}
