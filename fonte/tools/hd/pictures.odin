// Float pictures and the filters the packs are made with.
package hd_maker

import "core:bytes"
import "core:hash"
import "core:image"
import "core:image/png"
import "core:math"
import "core:os"

Pic :: struct {
	w, h, c: int,
	p:       []f32,
}

pic :: proc(w, h, c: int) -> Pic {return {w, h, c, make([]f32, w * h * c)}}
pic_free :: proc(a: Pic) {delete(a.p)}
pic_copy :: proc(a: Pic) -> Pic {b := pic(a.w, a.h, a.c); copy(b.p, a.p); return b}

clamp01 :: #force_inline proc(x: f32) -> f32 {return min(max(x, 0), 1)}

// The border, mirrored without its own texel twice.
@(private = "file")
mirror :: #force_inline proc(i, n: int) -> int {
	i := i
	if n == 1 {return 0}
	for i < 0 || i >= n {
		if i < 0 {i = -i}
		if i >= n {i = 2 * n - 2 - i}
	}
	return i
}

// Convolved with a kernel along each side.
separable :: proc(a: Pic, k: []f32) -> Pic {
	r := len(k) / 2
	t := pic(a.w, a.h, a.c)
	defer pic_free(t)
	o := pic(a.w, a.h, a.c)
	n := a.w * a.c
	line := make([]f32, (a.w + 2 * r) * a.c)
	defer delete(line)
	for y in 0 ..< a.h {
		for x in -r ..< a.w + r {
			s := x if x >= 0 && x < a.w else mirror(x, a.w)
			for c in 0 ..< a.c {line[(x + r) * a.c + c] = a.p[(y * a.w + s) * a.c + c]}
		}
		row := t.p[y * n:][:n]
		for f, i in k {
			src := line[i * a.c:][:n]
			#no_bounds_check for x in 0 ..< n {row[x] += f * src[x]}
		}
	}
	for y in 0 ..< a.h {
		row := o.p[y * n:][:n]
		for f, i in k {
			src := t.p[mirror(y + i - r, a.h) * n:][:n]
			#no_bounds_check for x in 0 ..< n {row[x] += f * src[x]}
		}
	}
	return o
}

gauss :: proc(a: Pic, sx: f32, sy: f32 = 0) -> Pic {
	kernel :: proc(s: f32) -> []f32 {
		n := int(math.round(s * 8 + 1)) | 1
		k := make([]f32, n)
		sum: f32
		for i in 0 ..< n {
			d := f32(i - n / 2)
			k[i] = math.exp(-d * d / (2 * s * s))
			sum += k[i]
		}
		for &v in k {v /= sum}
		return k
	}
	assert(sy == 0 || sy == sx)
	k := kernel(sx)
	defer delete(k)
	return separable(a, k)
}

box :: proc(a: Pic, n: int) -> Pic {
	k := make([]f32, n)
	defer delete(k)
	for &v in k {v = 1 / f32(n)}
	return separable(a, k)
}

// The mean of each n by n.
shrink :: proc(a: Pic, n := 4) -> Pic {
	o := pic(a.w / n, a.h / n, a.c)
	f := 1 / f32(n * n)
	for y in 0 ..< o.h * n {
		src := a.p[y * a.w * a.c:]
		dst := o.p[y / n * o.w * o.c:]
		#no_bounds_check for x in 0 ..< o.w * n {
			for c in 0 ..< a.c {dst[x / n * a.c + c] += src[x * a.c + c] * f}
		}
	}
	return o
}

Way :: enum {
	Nearest,
	Linear,
	Cubic,
}

@(private = "file")
Tap :: struct {
	at: [4]int,
	f:  [4]f32,
}

@(private = "file")
taps :: proc(from, to: int, way: Way) -> []Tap {
	t := make([]Tap, to)
	k := f32(from) / f32(to)
	for &v, i in t {
		x := (f32(i) + 0.5) * k - 0.5
		i0 := int(math.floor(x))
		f := x - f32(i0)
		switch way {
		case .Nearest:
			i0 = i * from / to
			v.f = {0, 1, 0, 0}
		case .Linear:
			v.f = {0, 1 - f, f, 0}
		case .Cubic:
			A :: f32(-0.75)
			far :: proc(d: f32) -> f32 {return ((A * d - 5 * A) * d + 8 * A) * d - 4 * A}
			near :: proc(d: f32) -> f32 {return ((A + 2) * d - (A + 3)) * d * d + 1}
			v.f = {far(f + 1), near(f), near(1 - f), 0}
			v.f[3] = 1 - v.f[0] - v.f[1] - v.f[2]
		}
		for j in 0 ..< 4 {v.at[j] = clamp(i0 - 1 + j, 0, from - 1)}
	}
	return t
}

resize :: proc(a: Pic, w, h: int, way: Way) -> Pic {
	tx, ty := taps(a.w, w, way), taps(a.h, h, way)
	defer {delete(tx); delete(ty)}
	t := pic(w, a.h, a.c)
	defer pic_free(t)
	for y in 0 ..< a.h {
		src, dst := a.p[y * a.w * a.c:], t.p[y * w * a.c:]
		#no_bounds_check for q, x in tx {
			for c in 0 ..< a.c {
				dst[x * a.c + c] =
					src[q.at[0] * a.c + c] * q.f[0] +
					src[q.at[1] * a.c + c] * q.f[1] +
					src[q.at[2] * a.c + c] * q.f[2] +
					src[q.at[3] * a.c + c] * q.f[3]
			}
		}
	}
	o := pic(w, h, a.c)
	n := w * a.c
	for q, y in ty {
		r0, r1, r2, r3 := t.p[q.at[0] * n:][:n], t.p[q.at[1] * n:][:n], t.p[q.at[2] * n:][:n], t.p[q.at[3] * n:][:n]
		dst := o.p[y * n:][:n]
		#no_bounds_check for x in 0 ..< n {
			dst[x] = r0[x] * q.f[0] + r1[x] * q.f[1] + r2[x] * q.f[2] + r3[x] * q.f[3]
		}
	}
	return o
}

// The largest within r along each side.
grow :: proc(a: Pic, r: int) -> Pic {
	assert(a.c == 1)
	t, o := pic(a.w, a.h, 1), pic(a.w, a.h, 1)
	defer pic_free(t)
	for y in 0 ..< a.h {
		for x in 0 ..< a.w {
			m := a.p[y * a.w + x]
			for i in max(x - r, 0) ..= min(x + r, a.w - 1) {m = max(m, a.p[y * a.w + i])}
			t.p[y * a.w + x] = m
		}
	}
	for y in 0 ..< a.h {
		for x in 0 ..< a.w {
			m := t.p[y * a.w + x]
			for i in max(y - r, 0) ..= min(y + r, a.h - 1) {m = max(m, t.p[i * a.w + x])}
			o.p[y * a.w + x] = m
		}
	}
	return o
}

luma :: proc(a: Pic) -> Pic {
	o := pic(a.w, a.h, 1)
	for &v, i in o.p {v = 0.3 * a.p[3 * i] + 0.59 * a.p[3 * i + 1] + 0.11 * a.p[3 * i + 2]}
	return o
}

// The clear texels take the colour of the nearest solid one, so that the
// network sees no edge there.
bleed :: proc(a: Pic, solid: []bool) {
	w, h := a.w, a.h
	at := make([][2]i32, w * h)
	defer delete(at)
	FAR :: i32(1 << 14)
	any_solid, any_clear: bool
	for s, i in solid {
		at[i] = {0, 0} if s else {FAR, FAR}
		if s {any_solid = true} else {any_clear = true}
	}
	if !any_solid || !any_clear {return}
	look :: #force_inline proc(at: [][2]i32, w, h, x, y, dx, dy: int) {
		u, v := x + dx, y + dy
		if u < 0 || v < 0 || u >= w || v >= h {return}
		o := at[v * w + u]
		if o[0] >= FAR {return}
		n := [2]i32{o[0] + i32(dx), o[1] + i32(dy)}
		m := at[y * w + x]
		if n[0] * n[0] + n[1] * n[1] < m[0] * m[0] + m[1] * m[1] {at[y * w + x] = n}
	}
	for y in 0 ..< h {
		for x in 0 ..< w {
			look(at, w, h, x, y, -1, 0)
			look(at, w, h, x, y, 0, -1)
			look(at, w, h, x, y, -1, -1)
			look(at, w, h, x, y, 1, -1)
		}
		#reverse for _, x in at[y * w:][:w] {look(at, w, h, x, y, 1, 0)}
	}
	for y := h - 1; y >= 0; y -= 1 {
		for x := w - 1; x >= 0; x -= 1 {
			look(at, w, h, x, y, 1, 0)
			look(at, w, h, x, y, 0, 1)
			look(at, w, h, x, y, 1, 1)
			look(at, w, h, x, y, -1, 1)
		}
		for x in 0 ..< w {look(at, w, h, x, y, -1, 0)}
	}
	for y in 0 ..< h {
		for x in 0 ..< w {
			d := at[y * w + x]
			if d == {0, 0} {continue}
			s := ((y + int(d[1])) * w + x + int(d[0])) * 3
			copy(a.p[(y * w + x) * 3:][:3], a.p[s:][:3])
		}
	}
}

// ---------- files

to_bytes :: proc(a: Pic) -> []u8 {
	o := make([]u8, len(a.p))
	for v, i in a.p {o[i] = u8(clamp01(v) * 255 + 0.5)}
	return o
}

// An unpacked PNG: they live for a minute, between here and the network.
png_write :: proc(path: string, a: Pic) -> bool {
	px := to_bytes(a)
	defer delete(px)
	return png_write_bytes(path, px, a.w, a.h, a.c)
}

png_write_bytes :: proc(path: string, px: []u8, w, h, c: int) -> bool {
	b: bytes.Buffer
	defer bytes.buffer_destroy(&b)
	be :: proc(b: ^bytes.Buffer, v: u32) {bytes.buffer_write(b, []u8{u8(v >> 24), u8(v >> 16), u8(v >> 8), u8(v)})}
	chunk :: proc(b: ^bytes.Buffer, name: string, d: []u8) {
		be(b, u32(len(d)))
		at := len(b.buf)
		bytes.buffer_write_string(b, name)
		bytes.buffer_write(b, d)
		be(b, hash.crc32(b.buf[at:]))
	}
	bytes.buffer_write(&b, []u8{0x89, 'P', 'N', 'G', 13, 10, 26, 10})
	head := [13]u8{0, 0, u8(w >> 8), u8(w), 0, 0, u8(h >> 8), u8(h), 8, 2 if c == 3 else 6, 0, 0, 0}
	chunk(&b, "IHDR", head[:])
	raw := make([]u8, h * (1 + w * c))
	defer delete(raw)
	for y in 0 ..< h {copy(raw[y * (1 + w * c) + 1:], px[y * w * c:][:w * c])}
	z: bytes.Buffer
	defer bytes.buffer_destroy(&z)
	bytes.buffer_write(&z, []u8{0x78, 1})
	for at := 0; at < len(raw); at += 65535 {
		n := min(65535, len(raw) - at)
		bytes.buffer_write(&z, []u8{1 if at + n == len(raw) else 0, u8(n), u8(n >> 8), u8(~n), u8(~n >> 8)})
		bytes.buffer_write(&z, raw[at:][:n])
	}
	be(&z, hash.adler32(raw))
	chunk(&b, "IDAT", z.buf[:])
	chunk(&b, "IEND", {})
	return os.write_entire_file(path, b.buf[:]) == nil
}

png_read :: proc(path: string) -> (a: Pic, ok: bool) {
	img, err := png.load_from_file(path, {.alpha_drop_if_present})
	if err != nil {return}
	defer image.destroy(img)
	if img.depth != 8 || img.channels != 3 {return}
	a = pic(img.width, img.height, 3)
	for v, i in img.pixels.buf[:] {a.p[i] = f32(v) / 255}
	return a, true
}
