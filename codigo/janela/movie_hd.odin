// A movie redrawn at four times its size (not a PS1 feature). The pack
// (hd/filme.1, filme.2, ... one file cut in pieces) holds the frames as
// JPEGs and, for each frame of the disc's movie, a small picture of its
// brightness. While the movie plays, the picture the console shows is looked
// for among the frames near the one the drive is at, and its redrawn one is
// shown in its place: the movie keeps its own time, sound and end, and what
// the pack does not know is shown as ever.
//
// It has the lines spoken too, drawn under the picture (movie_lines).
//
// The pack, little-endian: "FILM", u32 frames, u32 pictures, u32 the movie's
// first sector and its length in sectors, u32 lines; a line's u32 first frame
// and the one after its last; a line's LINE_W x LINE_H bytes, the letters'
// cover in the low four bits and their edge's in the high ones; a frame's
// BLOCKS brightnesses; a
// frame's u32 picture; a picture's u32 offset from the end of the tables,
// and one more for the end; the JPEGs.
package psx_host

import "core:fmt"
import "core:image"
import "core:image/jpeg"
import "core:os"
import "core:sync"
import "core:thread"
import "ps:core"
import gpu "../gpu"
import mdec "../mdec"
import render "../render"
import spu "../spu"

// Asked for by the config: the movie, and its lines.
movie_hd := true
movie_lines := true

@(private = "file")
LINE_W :: 1280
@(private = "file")
LINE_H :: 96
// The strip's top in the picture, 960 rows high.
@(private = "file")
LINE_Y :: 828

@(private = "file")
MOVIE_W :: 320
@(private = "file")
MOVIE_H :: 240
// Pixels a side of what one brightness is the mean of.
@(private = "file")
BLOCK :: 16
@(private = "file")
BLOCKS :: MOVIE_W / BLOCK * MOVIE_H / BLOCK
// Frames looked at before and after the drive's.
@(private = "file")
NEAR :: 24
// The mean difference of the brightnesses up to which it is the frame.
@(private = "file")
ALIKE :: 3
// Pictures kept unpacked, from the one shown on.
@(private = "file")
AHEAD :: 10
@(private = "file")
WORKERS :: 2

@(private = "file")
Slot :: struct {
	picture: i32, // what it holds or is to hold, -1 nothing
	state:   Slot_State,
	px:      []u32,
}
@(private = "file")
Slot_State :: enum {
	Free,
	Asked,
	Busy,
	Ready,
}

@(private = "file")
film: struct {
	data:            []u8,
	frames, count:   int,
	lba, sectors:    u32,
	lines:           [][2]u32le,
	strips:          []u8,
	signs:           []u8,
	picture, offset: []u32le,
	jpegs:           []u8,
	lock:            sync.Mutex,
	wake:            sync.Cond,
	slots:           [AHEAD]Slot,
	started:         bool,
	w, h:            int,
	// The frame shown last, -1 none.
	last:            int,
	// Vblanks of it, those with a frame known and those shown redrawn.
	seen, known:     int,
	shown:           int,
}

// Read the pack whose pieces are path.1, path.2 and so on.
movie_hd_load :: proc(path: string) -> bool {
	all: [dynamic]u8
	for i := 1; ; i += 1 {
		name := fmt.tprintf("%s.%d", path, i)
		if !os.exists(name) {
			break
		}
		part, err := os.read_entire_file(name, context.allocator)
		if err != nil {
			fmt.eprintln("movie: cannot read", name)
			delete(all)
			return false
		}
		append(&all, ..part)
		delete(part)
	}
	f := &film
	d := all[:]
	if len(d) < 24 || string(d[:4]) != "FILM" {
		delete(all)
		return false
	}
	word :: proc(d: []u8, i: int) -> u32 {
		return u32((^u32le)(&d[i * 4])^)
	}
	f.frames, f.count, f.lba, f.sectors = int(word(d, 1)), int(word(d, 2)), word(d, 3), word(d, 4)
	lines := int(word(d, 5))
	at := 24
	if lines > 100 || len(d) < at + lines * (8 + LINE_W * LINE_H) {
		fmt.eprintln("movie: not a pack:", path)
		delete(all)
		return false
	}
	f.lines = ([^][2]u32le)(&d[at])[:lines]
	at += lines * 8
	f.strips = d[at:][:lines * LINE_W * LINE_H]
	at += len(f.strips)
	tables := f.frames * BLOCKS + (f.frames + f.count + 1) * 4
	if f.frames <= 0 || f.frames > 1 << 20 || f.count <= 0 || f.count > f.frames || len(d) < at + tables {
		fmt.eprintln("movie: not a pack:", path)
		delete(all)
		return false
	}
	f.signs = d[at:][:f.frames * BLOCKS]
	at += len(f.signs)
	f.picture = ([^]u32le)(&d[at])[:f.frames]
	at += f.frames * 4
	f.offset = ([^]u32le)(&d[at])[:f.count + 1]
	at += (f.count + 1) * 4
	f.jpegs = d[at:]
	if int(f.offset[f.count]) > len(f.jpegs) {
		fmt.eprintln("movie: a piece of the pack is missing:", path)
		delete(all)
		return false
	}
	f.data = d
	f.last = -1
	for &s in f.slots {
		s.picture = -1
	}
	return true
}

// Show the redrawn frame of the movie picture the console shows now, in
// host.converted at the shown target's resolution; false if there is none.
@(private)
movie_hd_show :: proc() -> bool {
	f := &film
	if !movie_hd || f.data == nil || !mdec.movie_playing() {
		if f.seen > 0 {
			core.tracef(.Perf, "movie: of %d vblanks %d known, %d redrawn", f.seen, f.known, f.shown)
			f.seen, f.known, f.shown = 0, 0, 0
		}
		f.last = -1
		return false
	}
	lba, drive := spu.movie_position()
	k := render.shown_target().shift
	if lba < f.lba || lba >= f.lba + f.sectors || k == 0 || gpu.display.w != MOVIE_W || gpu.display.h > MOVIE_H || gpu.display.h < MOVIE_H - 32 {
		return false
	}
	if !f.started {
		f.started = true
		for _ in 0 ..< WORKERS {
			thread.create_and_start(movie_worker, self_cleanup = true)
		}
	}
	at := movie_find(int(drive) - 1)
	from := at >= 0 ? at : clamp(int(drive) - 1, 0, f.frames - 1)
	movie_ask(int(f.picture[from]))
	f.last = at
	f.seen += 1
	if at < 0 {
		return false
	}
	f.known += 1
	want := i32(f.picture[at])
	px: []u32
	sync.lock(&f.lock)
	for s in f.slots {
		if s.picture == want && s.state == .Ready {
			px = s.px
		}
	}
	sync.unlock(&f.lock)
	if px == nil {
		return false
	}
	// A ready slot is only let go by movie_ask, on this thread.
	w, h := int(gpu.display.w) << k, int(gpu.display.h) << k
	top := (MOVIE_H << k - h) / 2
	step := f.w / (MOVIE_W << k)
	out := host.converted
	for y in 0 ..< h {
		row := out[y * w:][:w]
		if step <= 1 {
			line := px[(y + top) * f.w:][:f.w]
			for &p, x in row {
				p = line[x * f.w / w]
			}
			continue
		}
		a, b := px[(y + top) * step * f.w:][:f.w], px[((y + top) * step + step / 2) * f.w:][:f.w]
		for &p, x in row {
			i := x * step
			c := [4]u32{a[i], a[i + step / 2], b[i], b[i + step / 2]}
			rb, g: u32
			for v in c {
				rb += v & 0xff00ff
				g += v & 0xff00
			}
			p = (rb + 0x20002) >> 2 & 0xff00ff | (g + 0x200) >> 2 & 0xff00
		}
	}
	movie_line(at, out, w, h, top, k)
	f.shown += 1
	return true
}

// Whether the picture shown has its own lines.
movie_hd_shows :: proc() -> bool {
	return film.last >= 0
}

// Lay frame `at`'s line over the picture.
@(private = "file")
movie_line :: proc(at: int, out: []u32, w, h, top: int, k: u32) {
	f := &film
	if !movie_lines {
		return
	}
	for l, i in f.lines {
		if at < int(l[0]) || at >= int(l[1]) {
			continue
		}
		strip := f.strips[i * LINE_W * LINE_H:][:LINE_W * LINE_H]
		step := LINE_W / (MOVIE_W << k)
		for sy := 0; sy + step <= LINE_H; sy += step {
			y := (LINE_Y + sy) / step - top
			if y < 0 || y >= h {
				continue
			}
			for x in 0 ..< w {
				ink, edge: int
				for j in 0 ..< step * step {
					c := strip[(sy + j / step) * LINE_W + x * step + j % step]
					ink += int(c & 15)
					edge += int(c >> 4)
				}
				if edge | ink == 0 {
					continue
				}
				full := 15 * step * step
				p := &out[y * w + x]
				v: u32
				for s := u32(0); s < 24; s += 8 {
					c := int(p^ >> s & 255)
					c = c * (full - edge) / full
					c += (245 - c) * ink / full
					v |= u32(c) << s
				}
				p^ = v
			}
		}
	}
}

// The movie's frame the display holds, near `drive`; -1 none.
@(private = "file")
movie_find :: proc(drive: int) -> int #no_bounds_check {
	f := &film
	d := &gpu.display
	sign: [BLOCKS]i32
	top := (MOVIE_H - int(d.h)) / 2
	rows := MOVIE_H / BLOCK
	for y in 0 ..< int(d.h) {
		line := render.vram[((int(d.y) + y) & (render.VRAM_H - 1)) * render.VRAM_W:][:render.VRAM_W]
		out := sign[(y + top) / BLOCK * (MOVIE_W / BLOCK):]
		if d.depth24 {
			bytes := ([^]u8)(raw_data(line))[int(d.x) * 2:]
			if int(d.x) * 2 + MOVIE_W * 3 > render.VRAM_W * 2 {
				return -1
			}
			for x in 0 ..< MOVIE_W {
				out[x / BLOCK] += (i32(bytes[x * 3]) * 77 + i32(bytes[x * 3 + 1]) * 150 + i32(bytes[x * 3 + 2]) * 29) >> 8
			}
			continue
		}
		for x in 0 ..< MOVIE_W {
			c := i32(line[(int(d.x) + x) & (render.VRAM_W - 1)])
			out[x / BLOCK] += ((c & 31) * 77 + (c >> 5 & 31) * 150 + (c >> 10 & 31) * 29) >> 5
		}
	}
	// Rows of blocks the display cuts are left out.
	r0, r1 := (top + BLOCK - 1) / BLOCK, (top + int(d.h)) / BLOCK
	r1 = min(r1, rows)
	for &v in sign {
		v /= BLOCK * BLOCK
	}
	best, found := i32(max(i32)), -1
	for i in max(drive - NEAR, 0) ..= min(drive + NEAR, f.frames - 1) {
		have := f.signs[i * BLOCKS:][:BLOCKS]
		sum: i32
		for b in r0 * (MOVIE_W / BLOCK) ..< r1 * (MOVIE_W / BLOCK) {
			sum += abs(sign[b] - i32(have[b]))
		}
		// Of frames alike, the one after the last shown.
		if i < f.last {
			sum += 40
		}
		if sum < best {
			best, found = sum, i
		}
	}
	if best > ALIKE * i32((r1 - r0) * (MOVIE_W / BLOCK)) {
		return -1
	}
	return found
}

// Have the pictures from `first` on unpacked.
@(private = "file")
movie_ask :: proc(first: int) {
	f := &film
	sync.guard(&f.lock)
	any := false
	for i in first ..< min(first + AHEAD, f.count) {
		free: ^Slot
		have := false
		for &s in f.slots {
			if s.picture == i32(i) {
				have = true
			} else if s.state != .Busy && (s.picture < i32(first) || s.picture >= i32(first + AHEAD)) {
				free = &s
			}
		}
		if !have && free != nil {
			free.picture, free.state = i32(i), .Asked
			any = true
		}
	}
	if any {
		sync.broadcast(&f.wake)
	}
}

@(private = "file")
movie_worker :: proc() {
	f := &film
	for {
		mine: ^Slot
		sync.lock(&f.lock)
		for mine == nil {
			for &s in f.slots {
				if s.state == .Asked && (mine == nil || s.picture < mine.picture) {
					mine = &s
				}
			}
			if mine == nil {
				sync.wait(&f.wake, &f.lock)
			}
		}
		mine.state = .Busy
		i := int(mine.picture)
		sync.unlock(&f.lock)
		im, err := jpeg.load_from_bytes(f.jpegs[f.offset[i]:f.offset[i + 1]], image.Options{})
		ok := err == nil && im != nil && im.channels == 3 && im.depth == 8 && im.width >= MOVIE_W * 2 && im.width * 3 == im.height * 4 && (f.w == 0 || f.w == im.width)
		if ok {
			if len(mine.px) != im.width * im.height {
				delete(mine.px)
				mine.px = make([]u32, im.width * im.height)
			}
			b := im.pixels.buf[:]
			for &p, n in mine.px {
				c := b[n * 3:][:3]
				p = u32(c[0]) << 16 | u32(c[1]) << 8 | u32(c[2])
			}
		}
		sync.lock(&f.lock)
		if ok {
			f.w, f.h = im.width, im.height
		}
		// One that cannot be read stays with nothing to show.
		mine.state = ok ? .Ready : .Free
		sync.unlock(&f.lock)
		if im != nil {
			image.destroy(im)
		}
	}
}
