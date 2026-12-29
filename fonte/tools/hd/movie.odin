// The opening movie: its frames read off the disc (the PlayStation's own
// format), taken through the light network and packed as hd/filme.N
// (psx/host/movie_hd.odin reads them).
package hd_maker

import "core:bytes"
import "core:compress/zlib"
import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"

@(private = "file")
W :: 320
@(private = "file")
H :: 240
@(private = "file")
MOVIE_QUALITY :: 84

@(private = "file")
Code :: struct {
	bits:       string,
	run, level: u8,
}

// MPEG-1's table of coefficients, the sign after each.
@(private = "file", rodata)
CODES := [?]Code {
	{"11", 0, 1}, {"011", 1, 1}, {"0100", 0, 2}, {"0101", 2, 1}, {"00101", 0, 3}, {"00111", 3, 1}, {"00110", 4, 1},
	{"000110", 1, 2}, {"000111", 5, 1}, {"000101", 6, 1}, {"000100", 7, 1},
	{"0000110", 0, 4}, {"0000100", 2, 2}, {"0000111", 8, 1}, {"0000101", 9, 1},
	{"00100110", 0, 5}, {"00100001", 0, 6}, {"00100101", 1, 3}, {"00100100", 3, 2}, {"00100111", 10, 1}, {"00100011", 11, 1}, {"00100010", 12, 1}, {"00100000", 13, 1},
	{"0000001010", 0, 7}, {"0000001100", 1, 4}, {"0000001011", 2, 3}, {"0000001111", 4, 2}, {"0000001001", 5, 2}, {"0000001110", 14, 1}, {"0000001101", 15, 1}, {"0000001000", 16, 1},
	{"000000011101", 0, 8}, {"000000011000", 0, 9}, {"000000010011", 0, 10}, {"000000010000", 0, 11}, {"000000011011", 1, 5}, {"000000010100", 2, 4}, {"000000011100", 3, 3}, {"000000010010", 4, 3},
	{"000000011110", 6, 2}, {"000000010101", 7, 2}, {"000000010001", 8, 2}, {"000000011111", 17, 1}, {"000000011010", 18, 1}, {"000000011001", 19, 1}, {"000000010111", 20, 1}, {"000000010110", 21, 1},
	{"0000000011010", 0, 12}, {"0000000011001", 0, 13}, {"0000000011000", 0, 14}, {"0000000010111", 0, 15}, {"0000000010110", 1, 6}, {"0000000010101", 1, 7}, {"0000000010100", 2, 5}, {"0000000010011", 3, 4},
	{"0000000010010", 5, 3}, {"0000000010001", 9, 2}, {"0000000010000", 10, 2}, {"0000000011111", 22, 1}, {"0000000011110", 23, 1}, {"0000000011101", 24, 1}, {"0000000011100", 25, 1}, {"0000000011011", 26, 1},
	{"00000000011111", 0, 16}, {"00000000011110", 0, 17}, {"00000000011101", 0, 18}, {"00000000011100", 0, 19}, {"00000000011011", 0, 20}, {"00000000011010", 0, 21}, {"00000000011001", 0, 22}, {"00000000011000", 0, 23},
	{"00000000010111", 0, 24}, {"00000000010110", 0, 25}, {"00000000010101", 0, 26}, {"00000000010100", 0, 27}, {"00000000010011", 0, 28}, {"00000000010010", 0, 29}, {"00000000010001", 0, 30}, {"00000000010000", 0, 31},
	{"000000000011000", 0, 32}, {"000000000010111", 0, 33}, {"000000000010110", 0, 34}, {"000000000010101", 0, 35}, {"000000000010100", 0, 36}, {"000000000010011", 0, 37}, {"000000000010010", 0, 38}, {"000000000010001", 0, 39}, {"000000000010000", 0, 40},
	{"000000000011111", 1, 8}, {"000000000011110", 1, 9}, {"000000000011101", 1, 10}, {"000000000011100", 1, 11}, {"000000000011011", 1, 12}, {"000000000011010", 1, 13}, {"000000000011001", 1, 14},
	{"0000000000010011", 1, 15}, {"0000000000010010", 1, 16}, {"0000000000010001", 1, 17}, {"0000000000010000", 1, 18}, {"0000000000010100", 6, 3},
	{"0000000000011010", 11, 2}, {"0000000000011001", 12, 2}, {"0000000000011000", 13, 2}, {"0000000000010111", 14, 2}, {"0000000000010110", 15, 2}, {"0000000000010101", 16, 2},
	{"0000000000011111", 27, 1}, {"0000000000011110", 28, 1}, {"0000000000011101", 29, 1}, {"0000000000011100", 30, 1}, {"0000000000011011", 31, 1},
}

@(private = "file", rodata)
QUANT := [64]u8 {
	2, 16, 19, 22, 26, 27, 29, 34, 16, 16, 22, 24, 27, 29, 34, 37, 19, 22, 26, 27, 29, 34, 34, 38, 22, 22, 26, 27, 29, 34, 37, 40,
	22, 26, 27, 29, 32, 35, 40, 48, 26, 27, 29, 32, 35, 40, 48, 58, 26, 27, 29, 34, 38, 46, 56, 69, 27, 29, 35, 38, 46, 56, 69, 83,
}

@(private = "file", rodata)
ZIGZAG := [64]u8 {
	0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, 12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28,
	35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63,
}

@(private = "file")
Slot :: struct {
	n, run, level: u8,
}
@(private = "file")
table: [1 << 16]Slot
@(private = "file")
waves: [8][8]f32

@(private = "file")
tables_make :: proc() {
	for c in CODES {
		v := 0
		for b in c.bits {v = v << 1 | int(b - '0')}
		n := len(c.bits)
		for i in 0 ..< 1 << uint(16 - n) {table[v << uint(16 - n) | i] = {u8(n), c.run, c.level}}
	}
	for x in 0 ..< 8 {
		for u in 0 ..< 8 {
			waves[x][u] = math.cos(f32(2 * x + 1) * f32(u) * math.PI / 16) * (0.5 if u > 0 else math.sqrt(f32(0.125)))
		}
	}
}

@(private = "file")
Bits :: struct {
	d:    []u8,
	at:   int, // in bits
	over: bool,
}

@(private = "file")
peek :: #force_inline proc(b: ^Bits, n: uint) -> u32 {
	// 16-bit words, little-endian, the high bit first
	i := b.at / 16 * 2
	if i + 6 > len(b.d) {
		b.over = true
		return 0
	}
	v := u64(b.d[i + 1]) << 40 | u64(b.d[i]) << 32 | u64(b.d[i + 3]) << 24 | u64(b.d[i + 2]) << 16 | u64(b.d[i + 5]) << 8 | u64(b.d[i + 4])
	return u32(v >> (48 - uint(b.at % 16) - n) & (1 << n - 1))
}

@(private = "file")
bits :: #force_inline proc(b: ^Bits, n: uint) -> u32 {
	v := peek(b, n)
	b.at += int(n)
	return v
}

// One frame of version 2, in 0..255 RGB.
@(private = "file")
frame_read :: proc(d: []u8, out: []u8) -> bool {
	if len(d) < 16 || u16(d[2]) | u16(d[3]) << 8 != 0x3800 || d[6] != 2 {return false}
	scale := f32(u16(d[4]) | u16(d[5]) << 8)
	b := Bits {
		d = d[8:],
	}
	luma := make([]f32, W * H, context.temp_allocator)
	chroma := [2]Pic{}
	for &c in chroma {c = Pic{W / 2, H / 2, 1, make([]f32, W * H / 4, context.temp_allocator)}}
	for mx in 0 ..< W / 16 {
		for my in 0 ..< H / 16 {
			for k in 0 ..< 6 {
				c: [64]f32
				c[0] = f32(i32(bits(&b, 10) << 22) >> 22) * 2
				at := 0
				for {
					if peek(&b, 2) == 2 {
						b.at += 2
						break
					}
					run, level: int
					if peek(&b, 6) == 1 {
						b.at += 6
						run = int(bits(&b, 6))
						level = int(i32(bits(&b, 10) << 22) >> 22)
					} else {
						t := table[peek(&b, 16)]
						if t.n == 0 {return false}
						b.at += int(t.n)
						run, level = int(t.run), int(t.level)
						if bits(&b, 1) == 1 {level = -level}
					}
					at += run + 1
					if at > 63 || b.over {return false}
					z := ZIGZAG[at]
					c[z] = f32(level) * f32(QUANT[z]) * scale / 8
				}
				t, p: [64]f32
				for y in 0 ..< 8 {
					for x in 0 ..< 8 {
						s: f32
						for u in 0 ..< 8 {s += c[y * 8 + u] * waves[x][u]}
						t[y * 8 + x] = s
					}
				}
				for y in 0 ..< 8 {
					for x in 0 ..< 8 {
						s: f32
						for v in 0 ..< 8 {s += t[v * 8 + x] * waves[y][v]}
						p[y * 8 + x] = s
					}
				}
				for y in 0 ..< 8 {
					if k < 2 {
						copy(chroma[k].p[(my * 8 + y) * W / 2 + mx * 8:][:8], p[y * 8:][:8])
					} else {
						copy(luma[(my * 16 + (k - 2) / 2 * 8 + y) * W + mx * 16 + (k - 2) % 2 * 8:][:8], p[y * 8:][:8])
					}
				}
			}
		}
	}
	context.allocator = context.temp_allocator
	cr, cb := resize(chroma[0], W, H, .Linear), resize(chroma[1], W, H, .Linear)
	for l, i in luma {
		y, r, u := l + 128, cr.p[i], cb.p[i]
		rgb := [3]f32{y + 1.402 * r, y - 0.3437 * u - 0.7143 * r, y + 1.772 * u}
		for v, c in rgb {out[3 * i + c] = u8(clamp(v + 0.5, 0, 255))}
	}
	return true
}

@(private = "file")
Movie :: struct {
	m:      ^Maker,
	frames: [][]u8, // as they are on the disc
	px:     [][]u8,
	ids:    []int,
	bad:    int,
}

movie_make :: proc(m: ^Maker, recipe: string) -> bool {
	path := fmt.aprintf("%s/XA/ZBOF4.STR", m.disc)
	d, err := os.read_entire_file(path, context.allocator)
	if err != nil {return fail("%s does not read", path)}
	tables_make()
	// sectors of video: 2048 bytes, a header of 32
	frames: [dynamic][]u8
	parts: map[int][dynamic]u8
	sizes: map[int]int
	last := 0
	for at := 0; at + 2048 <= len(d); at += 2048 {
		s := d[at:][:2048]
		if s[0] != 0x60 || s[1] != 1 || s[2] != 1 || s[3] != 0x80 {continue}
		n := int((cast(^u32)&s[8])^)
		if n < 1 || n > 1 << 14 {continue}
		if n not_in parts {parts[n] = {}}
		append(&parts[n], ..s[32:])
		sizes[n] = int((cast(^u32)&s[12])^)
		last = max(last, n)
	}
	for n in 1 ..= last {
		p := parts[n]
		for _ in 0 ..< 8 {append(&p, 0)} // the reader looks ahead
		append(&frames, p[:min(len(p), sizes[n] + 8)])
	}
	if len(frames) == 0 {return fail("%s has no movie", path)}
	dir := fmt.aprintf("%s/movie", m.work)
	os.make_directory_all(dir)
	b := Movie {
		m      = m,
		frames = frames[:],
		px     = make([][]u8, len(frames)),
	}
	each(len(frames), m.threads, &b, proc(data: rawptr, i: int) {
		b := cast(^Movie)data
		b.px[i] = make([]u8, W * H * 3)
		if !frame_read(b.frames[i], b.px[i]) {b.bad += 1}
	})
	if b.bad * 20 > len(frames) {return fail("%d of the movie's %d frames do not read", b.bad, len(frames))}
	// drawn on twos: a frame like the last takes its picture
	picture := make([]u32, len(frames))
	pics: [dynamic]int
	for i in 0 ..< len(frames) {
		if i == 0 || !alike(b.px[i], b.px[pics[len(pics) - 1]]) {append(&pics, i)}
		picture[i] = u32(len(pics) - 1)
	}
	todo: [dynamic]int
	for i in pics {if !os.exists(fmt.tprintf("%s/%04d.jpg", dir, i)) {append(&todo, i)}}
	total := len(pics)
	if m.limit > 0 {resize_dynamic_array(&todo, min(m.limit, len(todo)))}
	done := total - len(todo)
	progress(m, "movie", done, total)
	for at := 0; at < len(todo); at += 64 {
		b.ids = todo[at:min(at + 64, len(todo))]
		network_clean(m)
		each(len(b.ids), m.threads, &b, proc(data: rawptr, i: int) {
			b := cast(^Movie)data
			png_write_bytes(fmt.tprintf("%s/in/%04d.png", b.m.work, b.ids[i]), b.px[b.ids[i]], W, H, 3)
		})
		if !network(m, "in", "light", LIGHT) {return false}
		each(len(b.ids), m.threads, &b, proc(data: rawptr, i: int) {
			b := cast(^Movie)data
			id := b.ids[i]
			o, ok := png_read(fmt.tprintf("%s/light/%04d.png", b.m.work, id))
			defer pic_free(o)
			orig := pic(W, H, 3)
			defer pic_free(orig)
			for v, k in b.px[id] {orig.p[k] = f32(v) / 255}
			if !ok || !sane(orig, o) {
				q := resize(orig, W * 4, H * 4, .Cubic)
				defer pic_free(q)
				jpeg_write(fmt.tprintf("%s/movie/%04d.jpg", b.m.work, id), q, MOVIE_QUALITY)
				return
			}
			jpeg_write(fmt.tprintf("%s/movie/%04d.jpg", b.m.work, id), o, MOVIE_QUALITY)
		})
		done += len(b.ids)
		progress(m, "movie", done, total)
	}
	network_clean(m)
	if m.limit > 0 {return true}
	// the lines spoken, drawn beforehand: u32 lines, their frames, their strips
	lines: bytes.Buffer
	if z, zerr := os.read_entire_file(recipe, context.allocator); zerr != nil || zlib.inflate(z, &lines) != nil {
		bytes.buffer_reset(&lines)
		bytes.buffer_write(&lines, []u8{0, 0, 0, 0})
	}
	w := Pieces{m = m, name = "filme"}
	pieces_put(&w, transmute([]u8)string("FILM"))
	head := [4]u32{u32(len(frames)), u32(len(pics)), 259934, 13807}
	pieces_put(&w, slice.to_bytes(head[:]))
	pieces_put(&w, lines.buf[:])
	for px in b.px {
		sign: [W / 16 * H / 16]u8
		for by in 0 ..< H / 16 {
			for bx in 0 ..< W / 16 {
				sum := 0
				for y in by * 16 ..< by * 16 + 16 {
					for x in bx * 16 ..< bx * 16 + 16 {
						q := px[(y * W + x) * 3:][:3]
						sum += (int(q[0]) * 77 + int(q[1]) * 150 + int(q[2]) * 29) >> 8
					}
				}
				sign[by * W / 16 + bx] = u8(sum / 256)
			}
		}
		pieces_put(&w, sign[:])
	}
	pieces_put(&w, slice.to_bytes(picture))
	offsets := make([]u32, len(pics) + 1)
	jpegs := make([][]u8, len(pics))
	for id, i in pics {
		j, jerr := os.read_entire_file(fmt.tprintf("%s/%04d.jpg", dir, id), context.allocator)
		if jerr != nil {return fail("a frame of the movie is missing")}
		jpegs[i] = j
		offsets[i + 1] = offsets[i] + u32(len(j))
	}
	pieces_put(&w, slice.to_bytes(offsets))
	for j in jpegs {pieces_put(&w, j)}
	fmt.printfln("NOTE %d frames, %d pictures", len(frames), len(pics))
	return pieces_end(&w)
}

@(private = "file")
alike :: proc(a, b: []u8) -> bool {
	sum := 0
	for v, i in a {sum += abs(int(v) - int(b[i]))}
	if f32(sum) / f32(len(a)) >= 1.2 {return false}
	for by in 0 ..< H / 8 {
		for bx in 0 ..< W / 8 {
			d: [3]int
			for y in by * 8 ..< by * 8 + 8 {
				for x in bx * 8 ..< bx * 8 + 8 {
					for c in 0 ..< 3 {d[c] += int(a[(y * W + x) * 3 + c]) - int(b[(y * W + x) * 3 + c])}
				}
			}
			for v in d {if abs(v) >= 256 {return false}}
		}
	}
	return true
}
