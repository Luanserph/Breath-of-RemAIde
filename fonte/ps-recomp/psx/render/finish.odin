// The scene's finish (not a PS1 feature): once a walk of the ordering table
// has drawn the world, and before it draws the menus and text over it
// (bucket 0), the hi-res picture is given air, light and a lens in the style
// of HD-2D (shaders/finish.comp): shade where things meet, light falling
// between clouds and showing in the air, particles standing in the scene, a
// lens that blurs what is far from the focus, and bright things blooming.
//
// It works in the hi-res frame buffer itself, once for each time the game
// clears it, so what the game draws after stays as sharp as it was, and VRAM
// never sees it. The game's port says what the scene is like (finish_hook).
// Only on the Vulkan target; without it the picture effects are post.odin's.
package psx_render

// What a particle looks like: a round mote; a streak of rain, sand or a
// spark; a leaf or a petal; a little square; a butterfly.
Finish_Shape :: enum u8 {
	Mote,
	Streak,
	Leaf,
	Square,
	Wings,
}

// A particle: its middle and radius in packet pixels, its view depth (0 in
// front of everything), its light in each channel (1 = white) and how flat
// its disc is (0 a soft mote, 1 what a lens makes of a point far out of
// focus). A shape has a way it lies in, how many times its radius it is long
// that way, and how much it hides what is behind it (0 only adds light); a
// butterfly's `flat` is how open its wings are.
Finish_Part :: struct {
	at:     [2]f32,
	z:      f32,
	radius: f32,
	light:  [3]f32,
	flat:   f32,
	way:    [2]f32,
	long:   f32,
	solid:  f32,
	shape:  Finish_Shape,
}

FINISH_PARTS :: 4096

// What the scene is like.
Finish_Look :: struct {
	// World to view, the projection's H and offset (packet pixels).
	rot:             [3][3]f32,
	tr:              [3]f32,
	h:               f32,
	of:              [2]f32,
	seconds:         f32,
	// Toward the light, its colour, and how strongly it shows in the air.
	sun, sun_col:    [3]f32,
	shafts:          f32,
	// Clouds' shadows: strength, size (world units), way they drift; and
	// how much leaves break the light up.
	clouds, size:    f32,
	wind:            [2]f32,
	dapple:          f32,
	// The lens: the depth in focus (0 no blur), the depths round it kept
	// sharp, those over which blur comes in, the most blur in packet pixels,
	// and how much the picture's top and bottom blur more.
	focus, band:     f32,
	ramp, blur:      f32,
	tilt:            f32,
	// Shade where things meet: strength and reach (view units).
	ao, reach:       f32,
	// How dark the shadow is that the scenery casts, away from the sun.
	shade:           f32,
	// The wind in leaves and grass (leaves.odin): how far it moves them, in
	// world units, and its way over the ground.
	leaves:          f32,
	// What shines lights what is round it: how much fire and lamps, how much
	// the daylight at a room's doors, and how far (world units).
	fires:           f32,
	daylight:        f32,
	fire_reach:      f32,
	fire_least:      f32,
	leaf_wind:       [2]f32,
	// Glow of bright things: strength, and from what brightness.
	bloom, bright:   f32,
	vignette, grain: f32,
	// The hour's light over the scene (1 leaves it), and a lantern at a
	// view-space point: its reach (0 none) and strength.
	day:             [3]f32,
	lamp:            [3]f32,
	lamp_reach:      f32,
	lamp_light:      f32,
	smooth:          bool,
	// What drifts over the ground, a mist or blown sand: its colour, how
	// thick, the way it goes (units a second), its size, and how many times
	// longer along the wind it is than across.
	haze_col:        [3]f32,
	haze:            f32,
	haze_wind:       [2]f32,
	haze_size:       f32,
	haze_long:       f32,
	// How hard it rains on the ground.
	rain:            f32,
	// Water's mirror and waves, 0 .. 1.
	water:           f32,
	// The sky it mirrors.
	water_sky:       [3]f32,
	// How high it lies (world), when its bed is what is drawn.
	water_level:     f32,
	water_leveled:   bool,
	// The picture's place, packet pixels off its own.
	shake:           [2]f32,
	// A flash: where (packet pixels), its reach there, its light.
	flash:           [2]f32,
	flash_reach:     f32,
	flash_light:     [3]f32,
	// A great blow, on when `punched`: where (packet pixels), its ring's
	// radius and breadth there, its light, how far it bends the picture, how
	// much the lens closes in on it, and the dark round it with its reach.
	punched:         bool,
	punch:           [2]f32,
	ring, ring_wide: f32,
	ring_light:      [3]f32,
	ring_bend:       f32,
	zoom:            f32,
	dim, dim_reach:  f32,
	// What spells light, and what they leave on the ground.
	casts:           [FINISH_CASTS]Finish_Light,
	cast_n:          int,
	marks:           [FINISH_MARKS]Finish_Mark,
	mark_n:          int,
	parts:           []Finish_Part,
}

// Fill in the look of the scene just drawn; false leaves the picture as is.
finish_hook: proc(look: ^Finish_Look) -> bool

// Asked for by the config.
finish_on := false
// The map in view has gaps in its ground to fill in (finish.comp crack_stage).
finish_cracks := false

@(private)
finish: struct {
	// The frame buffer was cleared since its last finish.
	due:   bool,
	look:  Finish_Look,
	// The queue being drawn is the scene's last: finish it after.
	now:   bool,
	top:   i32,
	// The last picture walked was finished: the conversion leaves its own
	// effects out.
	done:  bool,
}

// The scene's average colour (linear 0..1) as last finished, for a port that
// suits the scene to its map.
finish_average: [3]f32
// The mean view depth in the middle of it, 0 unknown.
finish_depth: f32

// Whether the conversion adds the glow of the pixels marked so: with the
// finish on the mark is also a square sprite's (hi_draw.glsl).
@(private)
glowing :: proc() -> bool {
	return bloom_effects && !finished() && !finish_on
}

// Whether pictures shown now had their effects here.
@(private)
finished :: proc() -> bool {
	return finish.done
}

// Whether a cleared picture waits for its finish.
finish_due :: #force_inline proc() -> bool {
	return finish.due
}

// The walk has drawn the scene: finish it, once a cleared picture. Call
// before bucket 0's packets and at the walk's end.
scene_finish :: proc() {
	if !finish.due {
		return
	}
	finish.due = false
	finish.done = false
	st := &gpu
	if !finish_on || !gpu_vk.on || finish_hook == nil || target_count != 2 || targets[1].shift == 0 || !wide_rows(st.y1, st.y2) || st.x1 < wide.x || st.x2 >= wide.x + wide.w {
		return
	}
	look := Finish_Look{day = 1}
	if !finish_hook(&look) || look.h <= 0 {
		return
	}
	finish.look = look
	finish.top = st.y1 >= wide.pitch ? wide.pitch : 0
	// Ghosts and door pictures lie in the scene.
	hi_touch(wide.x, finish.top, wide.w, wide.h)
	sync_cause = .Finish
	vk_finish()
	sync_cause = .Other
	finish.done = true
}

// Take the picture's average from a grid of its pixels, once they are back
// (vk_settle).
@(private)
finish_measure :: proc() #no_bounds_check {
	t := &targets[1]
	k := t.shift
	sum: [3]f32
	n, near, m: f32
	for y := i32(20); y < wide.h - 20; y += 12 {
		row := t.rgb[((finish.top + y) << k) * t.w:]
		for x := i32(4); x < wide.w; x += 12 {
			c := row[(wide.x + x) << k]
			if c & HI_DEPTH == 0 {
				continue
			}
			v := [3]f32{f32(c >> 16 & 255), f32(c >> 8 & 255), f32(c & 255)} / 255
			sum += v * v
			n += 1
			if abs(x - wide.w / 2) < wide.w / 5 && abs(y - wide.h / 2) < wide.h / 4 {
				near += f32(c >> HI_DEPTH_SHIFT & 63) * 64
				m += 1
			}
		}
	}
	if m > 6 {
		near /= m
		finish_depth += (near - finish_depth) * (finish_depth == 0 ? 1 : 0.12)
	}
	if n > 40 {
		sum /= n
		// Slowly, but at once from nothing (a map just entered).
		finish_average += (sum - finish_average) * (finish_average == {} ? 1 : 0.12)
	}
}
