// Makes the high resolution packs on the player's own PC, from their own disc:
//
//   hd_maker <disc's BIN folder> <recipes> <upscaler's exe> <work folder> <hd folder> [strong|light] [limit=N] [only=portraits|scenery|movie] [lang=pt|en]
//
// What it says is for the launcher: "HD <part> <done> <total>", "NOTE ...",
// "FAIL ...", "DONE". It can be stopped at any time: what is made stays in the
// work folder and the next run goes on from it.
package hd_maker

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

LIGHT :: "realesr-animevideov3"
STRONG :: "realesrgan-x4plus"

Maker :: struct {
	disc, recipes, exe, work, out: string,
	threads, limit:                int,
	light, strong:                 bool,
	only, lang:                    string,
}

main :: proc() {
	put_context = context
	a := os.args
	if len(a) < 6 {
		fmt.println("hd_maker <disc BIN> <recipes> <upscaler> <work> <hd> [strong|light] [limit=N] [only=PART] [lang=pt|en]")
		os.exit(2)
	}
	m := Maker {
		disc    = a[1],
		recipes = a[2],
		exe     = a[3],
		work    = a[4],
		out     = a[5],
		threads = clamp(os.get_processor_core_count() - 1, 1, 6),
	}
	for s in a[6:] {
		switch {
		case s == "strong":
			m.strong = true
		case s == "light":
			m.light = true
		case strings.has_prefix(s, "limit="):
			m.limit = strconv.parse_int(s[6:]) or_else 0
		case strings.has_prefix(s, "only="):
			m.only = s[5:]
		case strings.has_prefix(s, "lang="):
			m.lang = s[5:]
		}
	}
	os.make_directory_all(m.work)
	os.make_directory_all(m.out)
	ok := true
	if m.only == "" || m.only == "portraits" {ok = portraits_make(&m, fmt.aprintf("%s/portraits.rec", m.recipes)) && ok}
	if m.only == "" || m.only == "scenery" {ok = scenery_make(&m, fmt.aprintf("%s/scenery.rec", m.recipes)) && ok}
	if m.only == "" || m.only == "movie" {ok = movie_make(&m, fmt.aprintf("%s/movie_%s.lines", m.recipes, m.lang)) && ok}
	if !ok {os.exit(1)}
	fmt.println("DONE")
}

progress :: proc(m: ^Maker, part: string, done, total: int) {
	fmt.printfln("HD %s %d %d", part, done, total)
}

fail :: proc(f: string, args: ..any) -> bool {
	fmt.print("FAIL ")
	fmt.printfln(f, ..args)
	return false
}

DIRS :: [?]string{"in", "strong", "light", "sharp"}

network_clean :: proc(m: ^Maker) {
	for d in DIRS {
		path := fmt.tprintf("%s/%s", m.work, d)
		os.remove_all(path)
		os.make_directory_all(path)
	}
}

// A folder's pictures through a network, four times the size.
network :: proc(m: ^Maker, from, to, model: string) -> bool {
	src := fmt.tprintf("%s/%s", m.work, from)
	list, err := os.read_all_directory_by_path(src, context.temp_allocator)
	if err != nil {return fail("%s does not read", src)}
	if len(list) == 0 {return true}
	exe, _ := os.get_absolute_path(m.exe, context.temp_allocator)
	full :: proc(p: string) -> string {q, _ := os.get_absolute_path(p, context.temp_allocator); return q}
	dir := exe[:max(strings.last_index_any(exe, "/\\"), 0)]
	cmd := []string{exe, "-i", full(src), "-o", full(fmt.tprintf("%s/%s", m.work, to)), "-m", "models", "-n", model, "-s", "4", "-f", "png"}
	state, _, said, perr := os.process_exec({command = cmd, working_dir = dir}, context.temp_allocator)
	if perr != nil {return fail("the upscaler does not start: %v", perr)}
	if state.exit_code != 0 {
		tail := string(said[max(0, len(said) - 400):])
		return fail("the upscaler stopped (%d): %s", state.exit_code, tail)
	}
	return true
}

// A pack cut in files of PIECE bytes, put in place when all of it is written.
Pieces :: struct {
	m:    ^Maker,
	name: string,
	buf:  [dynamic]u8,
	n:    int,
	bad:  bool,
}

pieces_put :: proc(w: ^Pieces, d: []u8) {
	d := d
	for len(d) > 0 {
		k := min(PIECE - len(w.buf), len(d))
		append(&w.buf, ..d[:k])
		d = d[k:]
		if len(w.buf) == PIECE {pieces_cut(w)}
	}
}

@(private = "file")
pieces_cut :: proc(w: ^Pieces) {
	w.n += 1
	if os.write_entire_file(fmt.tprintf("%s/%s.%d.new", w.m.out, w.name, w.n), w.buf[:]) != nil {w.bad = true}
	clear(&w.buf)
}

pieces_end :: proc(w: ^Pieces) -> bool {
	if len(w.buf) > 0 {pieces_cut(w)}
	if w.bad {return fail("no room for the pack in %s", w.m.out)}
	for i := 1; ; i += 1 {
		old := fmt.tprintf("%s/%s.%d", w.m.out, w.name, i)
		if i > w.n && !os.exists(old) {break}
		os.remove(old)
		if i <= w.n && os.rename(fmt.tprintf("%s.new", old), old) != nil {return fail("%s cannot be written: is the game open?", old)}
	}
	return true
}
