const int F_RECT = 1 << 0, F_TEXTURED = 1 << 1, F_RAW = 1 << 2, F_SEMI = 1 << 3,
	F_GOURAUD = 1 << 4, F_WIDE = 1 << 5, F_DEPTH = 1 << 6, F_PERSP = 1 << 7,
	F_FLAT = 1 << 8, F_SPRITE = 1 << 9, F_SET_MASK = 1 << 10, F_CHECK_MASK = 1 << 11,
	F_SEE_ACTIVE = 1 << 12, F_SEE_DIRECT = 1 << 13, F_READ_OK = 1 << 14,
	F_FLIP_X = 1 << 15, F_FLIP_Y = 1 << 16, F_GHOST_ACC = 1 << 18, F_SMOOTH = 1 << 22,
	F_GLOW = 1 << 23, F_SMOOTH_ALL = 1 << 24, F_FOG = 1 << 25, F_Z_TEST = 1 << 26,
	F_Z_WRITE = 1 << 27, F_Z_PLANE = 1 << 28, F_Z_EXACT = 1 << 29, F_Z_DECAL = 1 << 30;
// depth_buffer.odin's Z_BIAS, Z_BIAS_SPRITE, Z_BIAS_SHIFT, Z_LIFT.
const uint Z_BIAS = 8u, Z_BIAS_SPRITE = 192u, Z_BIAS_SHIFT = 7u;
const float Z_LIFT = 4.0;
// gpu.odin's GLOW_FLOOR.
const int GLOW_FLOOR = 48;

// View depth z as a depth step (z_step).
uint z_step(float z) {
	precise float q = clamp(z * 4.0 + 0.5, 1.0, 65535.0);
	return uint(q);
}


int64_t edge(ivec2 a, ivec2 b, int64_t px, int64_t py) {
	return int64_t(b.x - a.x) * (py - int64_t(a.y)) - int64_t(b.y - a.y) * (px - int64_t(a.x));
}

// The quotients here are first taken in single precision, whose error at
// their size (below 1 << 18) is under one, and put right by the exact
// remainder: double division is a graphics card's slowest instruction.
// floor((w0 a0 + w1 a1 + w2 a2 + area / 2) / area), as attr_start.
int attr(int64_t w0, int64_t w1, int64_t w2, int a0, int a1, int a2, int64_t area) {
	int64_t n = w0 * int64_t(a0) + w1 * int64_t(a1) + w2 * int64_t(a2) + (area >> 1);
	int64_t q = int64_t(floor(float(n) / float(area)));
	int64_t r = n - q * area;
	if (r < 0) {
		q -= 1;
	} else if (r >= area) {
		q += 1;
	}
	return int(q);
}

// attr split for smoothing (smooth_split): the texel at or before the
// exact value, the one after, within lo ..= hi, and the place between them
// in 256ths.
ivec3 attr_split(int64_t w0, int64_t w1, int64_t w2, int a0, int a1, int a2, int64_t area, int lo, int hi) {
	int64_t n = w0 * int64_t(a0) + w1 * int64_t(a1) + w2 * int64_t(a2) + (area >> 1);
	int64_t q = int64_t(floor(float(n) / float(area)));
	int64_t r = n - q * area;
	if (r < 0) {
		q -= 1;
		r += area;
	} else if (r >= area) {
		q += 1;
		r -= area;
	}
	int64_t h = 2l * r - area;
	if (h < 0) {
		q -= 1;
		h += 2l * area;
	}
	int64_t fn = h * 128l;
	int64_t f = int64_t(floor(float(fn) / float(area)));
	int64_t fr = fn - f * area;
	if (fr < 0) {
		f -= 1;
	} else if (fr >= area) {
		f += 1;
	}
	return ivec3(clamp(int(q), lo, hi), clamp(int(q) + 1, lo, hi), int(f));
}

// persp_coord: n / d in 256ths, rounded down (gpu.odin).
int persp_coord(int64_t n, int64_t d) {
	if (d <= 0l) {
		return 0;
	}
	n *= 256l;
	if (n >= (d << 17)) {
		return 1 << 17;
	}
	if (n < -(d << 16)) {
		return -(1 << 16);
	}
	int64_t q = int64_t(floor(float(n) / float(d)));
	int64_t r = n - q * d;
	if (r < 0l) {
		q -= 1l;
	} else if (r >= d) {
		q += 1l;
	}
	return int(q);
}

// smooth_split_p: a coordinate t in 256ths split for smoothing.
ivec3 split_p(int t, int lo, int hi) {
	int q = t >> 8;
	return ivec3(clamp(q, lo, hi), clamp(q + 1, lo, hi), t & 255);
}

float smooth_step(float lo, float hi, float v) {
	precise float t = clamp((v - lo) / (hi - lo), 0.0, 1.0);
	precise float s = t * t * (3.0 - 2.0 * t);
	return s;
}

float see_cover_alpha(float x, float y, float z, float weight, bool sprite) {
	precise float near = smooth_step(see3.x, see3.y, z);
	if (weight <= 0.0 || near <= 0.0) {
		return near;
	}
	// As unproject (depth.odin): the GTE's divide stops at 0x1ffff.
	precise float k = max(z, see0.x * (65536.0 / 131071.0)) / see0.x;
	precise vec3 p = vec3((x - see0.y) * k, (y - see0.z) * k, z);
	precise float t = (p.x * see1.x + p.y * see1.y + p.z * see1.z) / see0.w;
	if (t >= see1.w) {
		return near;
	}
	t = max(t, 0.0);
	precise vec3 q = p - see1.xyz * t;
	precise float d = sqrt(q.x * q.x + q.y * q.y + q.z * q.z);
	precise float r = max(t, see4.z);
	precise float below = -(q.x * see2.x + q.y * see2.y + q.z * see2.z) - see2.w * r;
	precise float inside = weight * (1.0 - smooth_step(see3.z * r, see3.w * r, d)) * (1.0 - smooth_step(see4.x * r, see4.y * r, below));
	vec2 g = sprite ? see5.zw : see5.xy;
	precise float ghost = g.x + (g.y - g.x) * t / see1.w;
	precise float a = min(near, 1.0 - inside * (1.0 - ghost));
	return a;
}

float see_alpha(float x, float y, float z, vec4 e, bool sprite) {
	precise float a = see_cover_alpha(x, y, z, e.x, sprite) * (1.0 - e.z);
	return a;
}

vec2 port_corner(int pi, int i) {
	vec4 c = ports[pi].corner[i >> 1];
	return (i & 1) != 0 ? c.zw : c.xy;
}

bool portal_lets(int pi, vec2 at) {
	int n = int(ports[pi].info.x);
	float turn = ports[pi].info.y;
	bool holds = n >= 3;
	for (int i = 0; i < n && holds; i++) {
		vec2 a = port_corner(pi, i);
		vec2 b = port_corner(pi, (i + 1) % n);
		precise float c = ((b.x - a.x) * (at.y - a.y) - (b.y - a.y) * (at.x - a.x)) * turn;
		if (c < 0.0) {
			holds = false;
		}
	}
	return holds == (ports[pi].info.z != 0.0);
}

// An 8-bit color channel, kept at 8 bits (to8).
uint to8(int c) {
	return uint(clamp(c, 0, 255));
}

uint blend(int abr, uint back, uint front) {
	ivec3 b = ivec3(back & 255u, (back >> 8) & 255u, (back >> 16) & 255u);
	ivec3 f = ivec3(front & 255u, (front >> 8) & 255u, (front >> 16) & 255u);
	ivec3 o;
	if (abr == 0) {
		o = (b + f) >> 1;
	} else if (abr == 1) {
		o = b + f;
	} else if (abr == 2) {
		o = b - f;
	} else {
		o = b + (f >> 2);
	}
	o = clamp(o, 0, 255);
	return uint(o.r) | uint(o.g) << 8 | uint(o.b) << 16 | (front & HI_MASK);
}

uint texel(Prim P, int u_in, int v_in) {
	uint tw = uint(P.m.y);
	uint mx = tw & 31u, my = (tw >> 5) & 31u, ox = (tw >> 10) & 31u, oy = (tw >> 15) & 31u;
	uint u = (uint(u_in) & 0xffu & ~(mx * 8u)) | ((ox & mx) * 8u);
	uint v = (uint(v_in) & 0xffu & ~(my * 8u)) | ((oy & my) * 8u);
	int tp = P.m.x & 3;
	if (tp == 0) {
		uint w = vfetch(P.t.x + int(u >> 2), P.t.y + int(v));
		int idx = int((w >> ((u & 3u) * 4u)) & 0xfu);
		return vfetch(P.t.z + idx, P.t.w);
	}
	if (tp == 1) {
		uint w = vfetch(P.t.x + int(u >> 1), P.t.y + int(v));
		int idx = int((w >> ((u & 1u) * 8u)) & 0xffu);
		return vfetch(P.t.z + idx, P.t.w);
	}
	return vfetch(P.t.x + int(u), P.t.y + int(v));
}

// The four texels s (u0, u1, v0, v1) names mixed by weights f, as a hi-res
// pixel (smooth_texel).
uint smooth_texel(Prim P, ivec4 s, ivec2 f, uint near) {
	uint q[4] = uint[4](texel(P, s.x, s.z), texel(P, s.y, s.z), texel(P, s.x, s.w), texel(P, s.y, s.w));
	uint o = (near & 0x8000u) << 16;
	for (int i = 0; i < 3; i++) {
		int c[4];
		for (int j = 0; j < 4; j++) {
			uint t = q[j] == 0u ? near : q[j];
			c[j] = int((t >> (5 * i)) & 31u) << 3;
		}
		int top = c[0] * (256 - f.x) + c[1] * f.x;
		int bottom = c[2] * (256 - f.x) + c[3] * f.x;
		o |= uint((top * (256 - f.y) + bottom * f.y + 32768) >> 16) << (16 - 8 * i);
	}
	return o;
}

// The HD art's texel at q of P (hd_texel).
vec4 hd_texel(Prim P, ivec2 q) {
	int f = P.w.w;
	q.x = (f & 2) != 0 ? q.x - int(floor(float(q.x) / float(P.w.y))) * P.w.y : clamp(q.x, 0, P.w.y - 1);
	q.y = (f & 4) != 0 ? q.y - int(floor(float(q.y) / float(P.w.z))) * P.w.z : clamp(q.y, 0, P.w.z - 1);
	uint c = pc.u.hd.v[P.w.x + q.y * P.w.y + q.x];
	return vec4(c >> 16 & 255u, c >> 8 & 255u, c & 255u, c >> 24);
}

// How much a fighter's shadow takes of the light.
const float SHADE = 0.62;

// The scaled cel's pixel at the texel coordinate t, in 256ths, for the piece
// whose head is word `head` (sprite_hd.odin's Head); 0 for none, with how
// dark the shadow on the ground is there.
bool lit = false; // the cel is light
bool crisp = false; // the cel's pixels are to stay as they are
uint hd_sprite(int head, ivec2 t, out float shade) {
	shade = 0.0;
	uint part = pc.u.cels.v[head + 7];
	crisp = (part & 0x80000000u) != 0u;
	bool once = (part & 0x40000000u) != 0u;
	lit = (part & 0x20000000u) != 0u;
	part &= 0x1fffffffu;
	int base = int(pc.u.cels.v[head]);
	uint s = pc.u.cels.v[head + 1];
	ivec2 size = ivec2(s & 0xffffu, s >> 16);
	vec2 o = uintBitsToFloat(uvec2(pc.u.cels.v[head + 2], pc.u.cels.v[head + 3]));
	vec2 by = uintBitsToFloat(uvec2(pc.u.cels.v[head + 4], pc.u.cels.v[head + 5]));
	vec2 p = o + by * vec2(t) / 256.0 - 0.5;
	ivec2 q = ivec2(floor(p));
	vec2 f = p - vec2(q);
	if (once) {
		// Two pieces of it lie over each other here: one alone draws it.
		ivec2 all = size / 4;
		ivec2 own = clamp(ivec2(floor((p + 0.5) / 4.0)), ivec2(0), all - 1);
		if (pc.u.cels.v[int(pc.u.cels.v[head + 6]) + own.y * all.x + own.x] >> 8 != part) {
			return 0u;
		}
	}
	vec4 sum = vec4(0.0);
	for (int i = 0; i < 4; i++) {
		ivec2 at = clamp(q + ivec2(i & 1, i >> 1), ivec2(0), size - 1);
		uint c = pc.u.cels.v[base + at.y * size.x + at.x];
		float w = ((i & 1) != 0 ? f.x : 1.0 - f.x) * ((i & 2) != 0 ? f.y : 1.0 - f.y) * float(c >> 24) / 255.0;
		sum += vec4(c >> 16 & 255u, c >> 8 & 255u, c & 255u, 1.0) * w;
	}
	if (sum.w < 0.5) {
		uint dark = pc.u.cels.v[head + 6];
		if (dark != 0u) {
			ivec2 all = size / 4;
			ivec2 own = clamp(ivec2(floor((p + 0.5) / 4.0)), ivec2(0), all - 1);
			if (pc.u.cels.v[int(dark) + own.y * all.x + own.x] >> 8 == part) {
				p = (p + 0.5) / 4.0 - 0.5;
				q = ivec2(floor(p));
				f = p - vec2(q);
				for (int i = 0; i < 4; i++) {
					ivec2 at = clamp(q + ivec2(i & 1, i >> 1), ivec2(0), all - 1);
					shade += float(pc.u.cels.v[int(dark) + at.y * all.x + at.x] & 255u) / 255.0 * ((i & 1) != 0 ? f.x : 1.0 - f.x) * ((i & 2) != 0 ? f.y : 1.0 - f.y);
				}
			}
		}
		return 0u;
	}
	uvec3 v = uvec3(sum.rgb / sum.w + 0.5);
	return 0xff000000u | v.r << 16 | v.g << 8 | v.b;
}

// The texel coordinate of the point whose edge values are e, mapped with the
// weights w.
vec2 map_at(vec3 e, vec3 w, vec3 us, vec3 vs) {
	vec3 q = e * w;
	float d = q.x + q.y + q.z;
	return d > 0.0 ? vec2(dot(q, us), dot(q, vs)) / d : vec2(0.0);
}

// A square's texels go from the middle of its first to the middle of its last
// (0 .. 31): out to their edges, so that the next square's go on from there.
float map_whole(float t, float lo, float hi) {
	int n = int(hi - lo) + 1;
	return n > 1 && (int(lo) & 7) == 0 && (n & 7) == 0 ? lo - 0.5 + (t - lo) * float(n) / float(n - 1) : t;
}

// Level l (0 .. 2) of slot s's art at texel coordinate t, inside lo .. hi.
vec3 map_level(int s, int l, vec2 t, vec4 lo) {
	int side = 1024 >> l;
	int base = s * 1376256 + (l > 0 ? 1048576 : 0) + (l > 1 ? 262144 : 0);
	float n = float(4 >> l);
	vec2 p = clamp((t + 0.5) * n - 0.5, lo.xz * n, (lo.yw + 1.0) * n - 1.0);
	ivec2 q = ivec2(floor(p));
	vec2 f = p - vec2(q);
	vec3 c = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		ivec2 at = clamp(q + ivec2(i & 1, i >> 1), ivec2(0), ivec2(side - 1));
		uint v = pc.u.texs.v[base + at.y * side + at.x];
		c += vec3(v >> 16 & 255u, v >> 8 & 255u, v & 255u) * ((i & 1) != 0 ? f.x : 1.0 - f.x) * ((i & 2) != 0 ? f.y : 1.0 - f.y);
	}
	return c;
}

// The art's colour at t, `wide` texels a pixel.
vec3 map_colour(int s, vec2 t, float wide, vec4 lo) {
	float l = clamp(log2(max(wide * 4.0, 1.0)) - 0.4, 0.0, 2.0);
	int a = int(l);
	float f = smoothstep(0.15, 0.85, l - float(a));
	vec3 c = map_level(s, a, t, lo);
	return f > 0.0 && a < 2 ? mix(c, map_level(s, a + 1, t, lo), f) : c;
}

// The art of slot s under another palette than its own: the game's texels
// round t as they are now, each counting for as much as the art here is like
// the art there, and the art's grain over them.
vec3 map_tinted(Prim P, int s, vec2 t, float wide, vec4 lo) {
	vec3 art = map_colour(s, t, wide, lo);
	vec2 g = clamp(t, lo.xz, lo.yw);
	ivec2 q = ivec2(floor(g));
	vec2 f = g - vec2(q);
	vec3 now = vec3(0.0), own = vec3(0.0);
	float all = 0.0;
	for (int i = 0; i < 4; i++) {
		ivec2 at = min(q + ivec2(i & 1, i >> 1), ivec2(lo.yw));
		uint c = texel(P, at.x, at.y);
		if (c == 0u) {
			continue;
		}
		vec3 there = map_level(s, 2, vec2(at), lo), d = there - art;
		float w = (((i & 1) != 0 ? f.x : 1.0 - f.x) * ((i & 2) != 0 ? f.y : 1.0 - f.y) + 0.02) / (1.0 + dot(d, d) / 200.0);
		c = hi(c);
		now += vec3(c >> 16 & 255u, c >> 8 & 255u, c & 255u) * w;
		own += there * w;
		all += w;
	}
	if (all <= 0.0) {
		return vec3(0.0);
	}
	float grain = (dot(art, vec3(0.3, 0.59, 0.11)) + 12.0) / (dot(own / all, vec3(0.3, 0.59, 0.11)) + 12.0);
	return now / all * clamp(grain, 0.55, 1.7);
}

vec3 hd_colour(uint c) {
	return vec3(c & 31u, c >> 5 & 31u, c >> 10 & 31u) * (8.0 / 255.0);
}

// A picture of the HD art (hd_rows).
void hd_main(Prim P, int fl) {
	ivec2 xy = ivec2(gl_FragCoord.xy);
	float n = float(1 << k);
	vec2 at = (vec2(xy) + 0.5) / n;
	vec2 st = vec2(1.0 / n);
	if ((fl & F_WIDE) != 0) {
		float c = float(P.c.x);
		float w = float(pc.u.wide.y) / float(pc.u.wide.x);
		at.x = c + (at.x - c) * w;
		st.x *= w;
	}
	vec2 tx = (at - P.z.xy) * P.z.zw;
	vec2 f = P.z.zw * st * 0.25;
	vec4 s = vec4(0.0);
	for (int i = 0; i < 4; i++) {
		vec2 a = tx + vec2((i & 1) != 0 ? f.x : -f.x, (i & 2) != 0 ? f.y : -f.y) - 0.5;
		ivec2 q = ivec2(floor(a));
		vec2 g = a - vec2(q);
		s += mix(mix(hd_texel(P, q), hd_texel(P, q + ivec2(1, 0)), g.x),
			mix(hd_texel(P, q + ivec2(0, 1)), hd_texel(P, q + ivec2(1, 1)), g.x), g.y);
	}
	s /= 4.0 * 255.0;
	if (s.a <= 0.002) {
		discard;
	}
	vec3 rgb = s.rgb;
	if ((P.w.w & 1) != 0) {
		vec3 ink = hd_colour(vfetch(P.t.z + (P.w.w >> 8 & 255), P.t.w));
		vec3 halo = hd_colour(vfetch(P.t.z + (P.w.w >> 16 & 255), P.t.w));
		// The outlined figures, and letters on dark windows (hd_skin_ink).
		if ((P.w.w >> 25 & 1) != 0 && max(ink.r, max(ink.g, ink.b)) - min(ink.r, min(ink.g, ink.b)) < 0.16 && dot(halo - ink, vec3(0.3, 0.59, 0.11)) < 0.0) {
			ink = vec3(0.97, 0.96, 0.92);
		}
		if ((P.w.w >> 24 & 1) != 0 && dot(ink, vec3(0.3, 0.59, 0.11)) <= 0.46) {
			float most = max(ink.r, max(ink.g, ink.b));
			ink = most - min(ink.r, min(ink.g, ink.b)) < 0.16 ? vec3(0.94, 0.90, 0.79) : ink / most * 0.62 + 0.34;
			halo = vec3(0.05, 0.05, 0.08);
		}
		rgb = ink * s.r + halo * s.g;
	}
	rgb *= vec3(P.b.z & 255, P.b.z >> 8 & 255, P.b.z >> 16 & 255) / 128.0;
	uint o = main_at(xy);
	vec3 back = vec3(o >> 16 & 255u, o >> 8 & 255u, o & 255u) / 255.0;
	if ((fl & F_SEMI) != 0 && (P.w.w & 32) == 0) {
		vec3 front = rgb / s.a;
		int abr = (P.m.x >> 2) & 3;
		front = abr == 0 ? (back + front) * 0.5 : abr == 1 ? back + front : abr == 2 ? back - front : back + front * 0.25;
		rgb = clamp(front, 0.0, 1.0) * s.a;
	}
	uvec3 v = uvec3(clamp((rgb + back * (1.0 - s.a)) * 255.0 + 0.5, 0.0, 255.0));
	out_c = o & (s.a < 0.25 ? 0xff000000u : HI_MASK) | v.r << 16 | v.g << 8 | v.b;
	out_tag = (uint(P.m.x) >> 16) << 8 | ((uint(P.m.x) >> 8) & 255u);
}

void main() {
	Prim P = prims[pid];
	int fl = P.h.x;
	if ((fl & (F_RECT | F_READ_OK)) == (F_RECT | F_READ_OK)) {
		if (zpass != 0) {
			discard;
		}
		hd_main(P, fl);
		return;
	}
	if (zpass != 0 && (fl & F_Z_WRITE) == 0) {
		discard;
	}
	ivec2 xy = ivec2(gl_FragCoord.xy);
	int x = xy.x, y = xy.y;
	int r, g, b, u = 0, v = 0;
	float z = 0.0;
	bool soft = false;
	uint cel = 0u;
	float shade = 0.0;
	// The art of the world's textures: its slot (-1 none), the coordinate,
	// how many texels a pixel spans, and the polygon's reach.
	int map_s = -1;
	vec2 map_t = vec2(0.0);
	float map_w = 0.0;
	vec4 map_lo = vec4(0.0);
	ivec4 su;
	ivec2 sf;
	ivec2 sp = ivec2(0);
	if ((fl & F_RECT) == 0) {
		int st = 16 >> k;
		ivec2 p0 = P.a.xy, p1 = P.a.zw, p2 = P.b.xy;
		int64_t px = int64_t(x * st), py = int64_t(y * st);
		int64_t w0 = edge(p1, p2, px, py);
		int64_t w1 = edge(p2, p0, px, py);
		int64_t w2 = edge(p0, p1, px, py);
		int64_t b0 = (fl & (1 << 19)) != 0 ? -1l : 0l;
		int64_t b1 = (fl & (1 << 20)) != 0 ? -1l : 0l;
		int64_t b2 = (fl & (1 << 21)) != 0 ? -1l : 0l;
		if (w0 + b0 < 0l || w1 + b1 < 0l || w2 + b2 < 0l) {
			discard;
		}
		int64_t area = edge(p0, p1, int64_t(p2.x), int64_t(p2.y));
		int64_t o = int64_t(st / 2 - 8);
		int64_t ox = int64_t(st / 2 - ((fl & F_WIDE) != 0 ? 8 * pc.u.wide.x / pc.u.wide.y : 8));
		int64_t a0 = w0 + o * int64_t(p2.x - p1.x) - ox * int64_t(p2.y - p1.y);
		int64_t a1 = w1 + o * int64_t(p0.x - p2.x) - ox * int64_t(p0.y - p2.y);
		int64_t a2 = w2 + o * int64_t(p1.x - p0.x) - ox * int64_t(p1.y - p0.y);
		ivec3 c0 = ivec3(P.b.z & 255, (P.b.z >> 8) & 255, (P.b.z >> 16) & 255);
		// Laying down depths needs no colour or smoothing.
		if ((fl & F_GOURAUD) != 0 && zpass == 0) {
			ivec3 c1 = ivec3(P.b.w & 255, (P.b.w >> 8) & 255, (P.b.w >> 16) & 255);
			ivec3 c2 = ivec3(P.c.x & 255, (P.c.x >> 8) & 255, (P.c.x >> 16) & 255);
			r = attr(a0, a1, a2, c0.r, c1.r, c2.r, area);
			g = attr(a0, a1, a2, c0.g, c1.g, c2.g, area);
			b = attr(a0, a1, a2, c0.b, c1.b, c2.b, area);
		} else {
			r = c0.r;
			g = c0.g;
			b = c0.b;
		}
		ivec3 us = ivec3(P.c.y & 255, P.c.z & 255, P.c.w & 255);
		ivec3 vs = ivec3((P.c.y >> 8) & 255, (P.c.z >> 8) & 255, (P.c.w >> 8) & 255);
		// Mapped with perspective, u and v come below.
		if ((fl & F_TEXTURED) != 0 && (fl & (F_DEPTH | F_PERSP)) != (F_DEPTH | F_PERSP)) {
			u = attr(a0, a1, a2, us.x, us.y, us.z, area);
			v = attr(a0, a1, a2, vs.x, vs.y, vs.z, area);
		}
		if ((P.m.x & 64) != 0) {
			ivec3 a = attr_split(a0, a1, a2, us.x, us.y, us.z, area, -1024, 1024);
			ivec3 c = attr_split(a0, a1, a2, vs.x, vs.y, vs.z, area, -1024, 1024);
			cel = hd_sprite(P.w.w, ivec2(a.x, c.x) * 256 + ivec2(a.z, c.z), shade);
			if (cel == 0u && (shade <= 0.0 || zpass != 0)) {
				discard;
			}
		}
		if ((fl & F_DEPTH) != 0) {
			precise float fa = float(area);
			precise float iz = (float(w0) / P.z.x + float(w1) / P.z.y + float(w2) / P.z.z) / fa;
			z = iz > 0.0 ? 1.0 / iz : 0.0;
			if ((fl & F_PERSP) != 0) {
				int64_t q0 = (a0 >> P.w.w) * int64_t(P.w.x);
				int64_t q1 = (a1 >> P.w.w) * int64_t(P.w.y);
				int64_t q2 = (a2 >> P.w.w) * int64_t(P.w.z);
				int64_t pd = q0 + q1 + q2;
				sp = ivec2(persp_coord(q0 * int64_t(us.x) + q1 * int64_t(us.y) + q2 * int64_t(us.z), pd),
					persp_coord(q0 * int64_t(vs.x) + q1 * int64_t(vs.y) + q2 * int64_t(vs.z), pd));
				u = clamp((sp.x + 128) >> 8, min(us.x, min(us.y, us.z)), max(us.x, max(us.y, us.z)));
				v = clamp((sp.y + 128) >> 8, min(vs.x, min(vs.y, vs.z)), max(vs.x, max(vs.y, vs.z)));
			}
		}
		if ((fl & F_READ_OK) != 0) {
			u = clamp(u, (P.m.z << 16) >> 16, P.m.z >> 16);
			v = clamp(v, (P.m.w << 16) >> 16, P.m.w >> 16);
		}
		// A cast shadow (laid on the ground, black, part faded): its outline
		// runs smoothly between the texels.
		if ((fl & (F_TEXTURED | F_DEPTH | F_Z_DECAL)) == (F_TEXTURED | F_DEPTH | F_Z_DECAL) && P.b.z == 0 && P.e.z > 0.0 && zpass == 0 && (P.m.x & 64) == 0) {
			vec3 w = (fl & F_PERSP) != 0 ? vec3(P.w.xyz) : vec3(1.0);
			vec2 g = map_at(vec3(float(a0), float(a1), float(a2)), w, vec3(us), vec3(vs));
			ivec2 lo = ivec2(min(us.x, min(us.y, us.z)), min(vs.x, min(vs.y, vs.z))), hi_ = ivec2(max(us.x, max(us.y, us.z)), max(vs.x, max(vs.y, vs.z)));
			ivec2 q = ivec2(floor(g + 0.5));
			vec2 f = g - vec2(q);
			vec3 wx = vec3(0.5 * (0.5 - f.x) * (0.5 - f.x), 0.75 - f.x * f.x, 0.5 * (0.5 + f.x) * (0.5 + f.x));
			vec3 wy = vec3(0.5 * (0.5 - f.y) * (0.5 - f.y), 0.75 - f.y * f.y, 0.5 * (0.5 + f.y) * (0.5 + f.y));
			float solid = 0.0;
			ivec2 some = ivec2(-1);
			for (int i = 0; i < 9; i++) {
				ivec2 at = clamp(q + ivec2(i % 3 - 1, i / 3 - 1), lo, hi_);
				if (texel(P, at.x, at.y) != 0u) {
					solid += wx[i % 3] * wy[i / 3];
					some = at;
				}
			}
			if (solid < 0.5) {
				discard;
			}
			u = some.x;
			v = some.y;
		}
		if (P.z.w > 0.0 && (fl & F_TEXTURED) != 0) {
			map_s = int(P.z.w) - 1;
			int tile = (v >> 5) << 3 | u >> 5;
			Tex_Head h = pc.u.tex_heads.v[map_s];
			if ((h.valid[tile >> 5] >> (tile & 31) & 1u) == 0u) {
				map_s = -1;
			} else if (zpass == 0 || (h.holes[tile >> 5] >> (tile & 31) & 1u) != 0u) {
				vec3 e = vec3(float(a0), float(a1), float(a2));
				vec3 ex = vec3(float(edge(p1, p2, px + int64_t(st), py) - w0), float(edge(p2, p0, px + int64_t(st), py) - w1), float(edge(p0, p1, px + int64_t(st), py) - w2));
				vec3 ey = vec3(float(edge(p1, p2, px, py + int64_t(st)) - w0), float(edge(p2, p0, px, py + int64_t(st)) - w1), float(edge(p0, p1, px, py + int64_t(st)) - w2));
				vec3 w = (fl & (F_DEPTH | F_PERSP)) == (F_DEPTH | F_PERSP) ? vec3(P.w.xyz) : vec3(1.0);
				vec3 fu = vec3(us), fv = vec3(vs);
				map_t = map_at(e, w, fu, fv);
				vec2 dx = map_at(e + ex, w, fu, fv) - map_t, dy = map_at(e + ey, w, fu, fv) - map_t;
				map_w = max(length(dx), length(dy));
				map_lo = vec4(min(us.x, min(us.y, us.z)), max(us.x, max(us.y, us.z)), min(vs.x, min(vs.y, vs.z)), max(vs.x, max(vs.y, vs.z)));
				map_t = vec2(map_whole(map_t.x, map_lo.x, map_lo.y), map_whole(map_t.y, map_lo.z, map_lo.w));
				if ((h.holes[tile >> 5] >> (tile & 31) & 1u) != 0u) {
					// The cut-out's edge between the texels'.
					vec2 g = clamp(map_t, map_lo.xz, map_lo.yw);
					ivec2 q = ivec2(floor(g));
					vec2 f = g - vec2(q);
					float solid = 0.0;
					ivec2 some = ivec2(-1);
					for (int i = 0; i < 4; i++) {
						ivec2 at = min(q + ivec2(i & 1, i >> 1), ivec2(map_lo.yw));
						if (texel(P, at.x, at.y) != 0u) {
							solid += ((i & 1) != 0 ? f.x : 1.0 - f.x) * ((i & 2) != 0 ? f.y : 1.0 - f.y);
							some = at;
						}
					}
					if (solid < 0.5) {
						discard;
					}
					if (texel(P, u, v) == 0u) {
						u = some.x;
						v = some.y;
					}
				}
			}
		}
		if ((fl & (F_SMOOTH | F_TEXTURED)) == (F_SMOOTH | F_TEXTURED) && zpass == 0 && cel == 0u) {
			ivec4 lo = ivec4(min(us.x, min(us.y, us.z)), max(us.x, max(us.y, us.z)),
				min(vs.x, min(vs.y, vs.z)), max(vs.x, max(vs.y, vs.z)));
			if ((fl & F_READ_OK) != 0) {
				lo = ivec4((P.m.z << 16) >> 16, P.m.z >> 16, (P.m.w << 16) >> 16, P.m.w >> 16);
			}
			ivec3 a, c;
			if ((fl & F_PERSP) != 0) {
				a = split_p(sp.x, lo.x, lo.y);
				c = split_p(sp.y, lo.z, lo.w);
			} else {
				a = attr_split(a0, a1, a2, us.x, us.y, us.z, area, lo.x, lo.y);
				c = attr_split(a0, a1, a2, vs.x, vs.y, vs.z, area, lo.z, lo.w);
			}
			su = ivec4(a.xy, c.xy);
			sf = ivec2(a.z, c.z);
			soft = true;
		}
	} else {
		r = P.b.z & 255;
		g = (P.b.z >> 8) & 255;
		b = (P.b.z >> 16) & 255;
		int du = (fl & F_FLIP_X) != 0 ? -1 : 1;
		int dv = (fl & F_FLIP_Y) != 0 ? -1 : 1;
		int col = x >> k;
		if ((fl & F_WIDE) != 0) {
			// wide_col, with the division kept from below 0.
			int n = pc.u.wide.x << k;
			col = P.c.x + (((x - (P.c.x << k)) * 2 + 1) * (pc.u.wide.y / 2) + n * 1024) / n - 1024;
		}
		u = P.a.z + (col - P.a.x) * du;
		v = P.a.w + ((y >> k) - P.a.y) * dv;
	}
	// plot
	uint dst = 0u;
	bool have = false;
	if ((fl & F_CHECK_MASK) != 0) {
		dst = main_at(xy);
		have = true;
		if ((dst & HI_MASK) != 0u) {
			discard;
		}
	}
	precise float unit = 1.0 / float(1 << k);
	precise float sx = float(x) * unit - float(P.h.y);
	precise float sy = float(y) * unit - float(P.h.z);
	float across = 0.5 * unit;
	if ((fl & F_WIDE) != 0) {
		// wide_at.
		sx = (float(x) * unit * float(pc.u.wide.y) - float(P.h.y)) / float(pc.u.wide.x);
		across *= float(pc.u.wide.y) / float(pc.u.wide.x);
	}
	if (P.h.w >= 0 && !portal_lets(P.h.w, vec2(sx + across, sy + 0.5 * unit))) {
		discard;
	}
	// The depth buffer (plot, z_test).
	uint zw = 0u;
	if ((fl & F_Z_TEST) != 0) {
		float zd = z;
		if ((fl & F_Z_PLANE) != 0) {
			precise float iz = max(intBitsToFloat(P.w.x) * sy + intBitsToFloat(P.w.y), intBitsToFloat(P.w.z));
			zd = iz > 0.0 ? 1.0 / iz : 0.0;
		}
		if ((fl & F_Z_DECAL) != 0) {
			zd = max(zd - Z_LIFT, 0.5 * zd);
		}
		if (zd > 0.0) {
			// Below 0 the depths are only laid down (see.z_loose).
			uint key = uint(abs(P.e.y)) << 16;
			zw = key | z_step(zd);
			uint s = z_at(xy);
			uint d = s & 0xffffu;
			bool sprite = (fl & F_Z_PLANE) != 0;
			if (zpass == 0 && P.e.y > 0.0 && (s >> 16) == (key >> 16) &&
				(zw & 0xffffu) > d + (sprite ? Z_BIAS_SPRITE : Z_BIAS) + ((fl & F_Z_EXACT) != 0 ? 0u : d >> Z_BIAS_SHIFT)) {
				discard;
			}
		}
	}
	bool see_active = (fl & F_SEE_ACTIVE) != 0;
	float alpha = 1.0;
	if (z > 0.0 && see_active) {
		alpha = see_alpha(sx, sy, z, P.e, (fl & F_SPRITE) != 0);
		if (alpha <= 0.0) {
			discard;
		}
	}
	if (shade > 0.0) {
		// Only darkens what is there.
		if (!have) {
			dst = main_at(xy);
		}
		float left = 1.0 - SHADE * shade * alpha;
		uvec3 under = uvec3(vec3(dst >> 16 & 255u, dst >> 8 & 255u, dst & 255u) * left + 0.5);
		if ((dst & HI_GLOW) != 0u) {
			under.b = under.b & 254u | dst & 1u;
		}
		out_c = dst & 0xff000000u | under.r << 16 | under.g << 8 | under.b;
		out_tag = (uint(P.m.x) >> 16) << 8 | ((uint(P.m.x) >> 8) & 255u);
		return;
	}
	bool semi = (fl & F_SEMI) != 0;
	// Laying down depths: only solid pixels drawn in full, after the texel
	// (below) when textured.
	if (zpass != 0 && (alpha < 1.0 || (fl & F_TEXTURED) == 0)) {
		if (alpha >= 1.0 && !semi && zw != 0u) {
			z_min(xy, zw);
		}
		discard;
	}
#ifdef INTERLOCK
	// In queue order (draw.frag's interlock): a solid pixel drawn in full
	// lays its depth as it draws, as the software target's z_write.
	if ((fl & (F_Z_WRITE | F_TEXTURED)) == F_Z_WRITE && alpha >= 1.0 && !semi && zw != 0u) {
		z_min(xy, zw);
	}
#endif
	if (!have && (alpha < 1.0 || semi)) {
		dst = main_at(xy);
	}
	uint under = dst;
	bool ghost = false;
	if (alpha < 1.0 && (fl & F_FLAT) != 0) {
		uvec2 gv = ghost_at(xy);
		uint ga = gv.x >> 24;
		if (ga != 0u && uintBitsToFloat(gv.y) > z) {
			ghost_put(xy, uvec2(gv.x & 0xffffffu, gv.y));
			under = fade_mix(under, gv.x & 0xffffffu, float(ga) / 255.0) & 0xffffffu | under & HI_KEPT;
		}
	} else if (alpha < 1.0 && (fl & F_SEE_DIRECT) == 0) {
		uvec2 gv = ghost_at(xy);
		if ((gv.x >> 24) == 0u) {
			dst = under;
		} else if (z > uintBitsToFloat(gv.y)) {
			discard;
		} else {
			dst = gv.x & 0xffffffu;
		}
		ghost = true;
	}
	uint c;
	if ((fl & F_TEXTURED) != 0) {
		// The picture itself (Prim_Mode.mirror), not VRAM's.
		bool veil = (P.m.x & 3) == 3;
		uint tx = cel != 0u ? 0x8001u : veil ? 1u : texel(P, u, v);
		if (tx == 0u) {
			discard;
		}
		semi = semi && (tx & 0x8000u) != 0u;
		if (zpass != 0) {
			if (!semi && zw != 0u) {
				z_min(xy, zw);
			}
			discard;
		}
#ifdef INTERLOCK
		if ((fl & F_Z_WRITE) != 0 && alpha >= 1.0 && !semi && zw != 0u) {
			z_min(xy, zw);
		}
#endif
		uint t8;
		if (veil) {
			if ((P.m.x & 16) != 0) {
				ivec2 q = clamp(xy + P.t.xy - pc.u.echo_at, ivec2(0), pc.u.echo_size - 1);
				t8 = pc.u.echo.v[q.y * pc.u.echo_size.x + q.x];
			} else {
				t8 = main_at(xy);
			}
			t8 &= 0xffffffu | HI_MASK;
		} else if (cel != 0u) {
			t8 = cel & 0xffffffu;
		} else if (soft && (semi || (fl & F_SMOOTH_ALL) != 0)) {
			int sk = int(P.e.w);
			if (sk > 0) {
				sk <<= k;
				sf = clamp(((sf - 128) * sk >> 8) + 128, 0, 256);
			}
			t8 = smooth_texel(P, su, sf, tx);
		} else {
			t8 = hi(tx);
		}
		if (map_s >= 0) {
			vec4 gain = pc.u.tex_heads.v[map_s].gain;
			vec3 art = min(gain.r < 0.0 ? map_tinted(P, map_s, map_t, map_w, map_lo) : map_colour(map_s, map_t, map_w, map_lo) * gain.rgb, vec3(255.0));
			vec3 was = vec3(t8 >> 16 & 255u, t8 >> 8 & 255u, t8 & 255u);
			uvec3 o = uvec3(mix(was, art, gain.a) + 0.5);
			t8 = o.r << 16 | o.g << 8 | o.b | hi(tx) & HI_MASK;
		}
		// A filed sprite's additive texels less GLOW_FLOOR (glow_floor).
		if (semi && (fl & F_FLAT) != 0 && ((P.m.x >> 2) & 3) == 1) {
			uint o = t8 & HI_MASK;
			for (int i = 0; i < 3; i++) {
				o |= uint(max(int((t8 >> (8 * i)) & 255u) - GLOW_FLOOR, 0)) << (8 * i);
			}
			t8 = o;
		}
		if ((fl & F_RAW) != 0) {
			c = t8;
		} else {
			uint cr = to8((int((t8 >> 16) & 255u) * r) >> 7);
			uint cg = to8((int((t8 >> 8) & 255u) * g) >> 7);
			uint cb = to8((int(t8 & 255u) * b) >> 7);
			c = cr << 16 | cg << 8 | cb | t8 & HI_MASK;
		}
	} else {
		c = to8(r) << 16 | to8(g) << 8 | to8(b);
	}
	// A trail (echo.odin's trail_of) fades before the console's columns end.
	if ((P.m.x & 3) == 2 && P.t.z == -1) {
		float far = abs(sx - float(P.t.w));
		c = fade_mix(dst, c & 0xffffffu, 1.0 - smoothstep(100.0, 156.0, far)) & 0xffffffu | c & HI_MASK;
	}
	// Distance fog (fog_mix).
	if ((fl & F_FOG) != 0 && z > 0.0 && !semi) {
		precise float ft = clamp((z - fog0.x) * fog0.y, 0.0, 1.0);
		precise float fw = ft * fog0.z;
		int w = int(fw);
		if (w > 0) {
			uint o = c & HI_MASK;
			for (int i = 0; i < 3; i++) {
				int a = int((c >> (8 * i)) & 255u), b = int((fog_c >> (8 * i)) & 255u);
				o |= uint((a * (256 - w) + b * w + 128) >> 8) << (8 * i);
			}
			c = o;
		}
	}
	// A pixel without depth drawn after a ghost: the ghost is laid down
	// under it (ghost_settle).
	if (z <= 0.0 && see_active && (fl & F_GHOST_ACC) != 0 && (fl & F_SEE_DIRECT) == 0) {
		uvec2 gv = ghost_at(xy);
		uint ga = gv.x >> 24;
		if (ga != 0u) {
			ghost_put(xy, uvec2(gv.x & 0xffffffu, gv.y));
			if (semi) {
				dst = fade_mix(dst, gv.x & 0xffffffu, float(ga) / 255.0) & 0xffffffu | dst & HI_KEPT;
			}
		}
	}
	if (semi) {
		c = blend(cel != 0u && lit ? 1 : (P.m.x >> 2) & 3, dst, c);
		if ((fl & F_GLOW) != 0 && ((P.m.x >> 2) & 3) == 1) {
			c |= HI_GLOW;
		}
	}
	if ((fl & F_SET_MASK) != 0) {
		c |= HI_MASK;
	}
	if (ghost) {
		precise float fa = max(1.0, alpha * 255.0);
		ghost_put(xy, uvec2(c & 0xffffffu | uint(fa) << 24, floatBitsToUint(z)));
		discard;
	}
	if (alpha < 1.0) {
		c = fade_mix(under, c, alpha);
	} else if (z > 0.0 && see_active && (fl & F_GHOST_ACC) != 0) {
		uvec2 gv = ghost_at(xy);
		if ((gv.x >> 24) != 0u && uintBitsToFloat(gv.y) > z) {
			ghost_put(xy, uvec2(gv.x & 0xffffffu, gv.y));
		}
	}
	// Marks for the finish: a square sprite's pixel, whose edges it leaves
	// alone, and water's, which has the lowest bit of its blue set too. What
	// is seen through keeps the mark of what is behind it.
	if ((P.m.x & 32) != 0) {
		c |= HI_GLOW | 1u;
	} else if (cel != 0u && crisp && !semi) {
		c = c & ~1u | HI_GLOW;
	} else if ((semi || alpha < 1.0) && ((alpha < 1.0 ? under : dst) & HI_GLOW) != 0u) {
		c = c & ~1u | HI_GLOW | (alpha < 1.0 ? under : dst) & 1u;
	}
	// Leaves have the lowest bit of their green set and no such mark
	// (leaves.odin); what stands in the scene and is none has it clear.
	if (z > 0.0) {
		c = (P.m.x & 192) == 128 ? c | 0x100u : (semi || alpha < 1.0) ? c & ~0x100u | (alpha < 1.0 ? under : dst) & 0x100u : c & ~0x100u;
	}
	out_c = c & ~HI_DEPTH | (semi ? dst & HI_DEPTH : depth_bits(z));
	out_tag = (uint(P.m.x) >> 16) << 8 | ((uint(P.m.x) >> 8) & 255u);
}
