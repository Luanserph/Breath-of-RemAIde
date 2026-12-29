// A texture's greens repainted leaf by leaf and blade by blade.
package hd_maker

import "core:math"

@(private = "file")
greens :: proc(og: Pic, solid: []bool) -> Pic {
	k := pic(og.w, og.h, 1)
	defer pic_free(k)
	for &v, i in k.p {
		r, g, b := og.p[3 * i], og.p[3 * i + 1], og.p[3 * i + 2]
		mx, mn := max(r, g, b), min(r, g, b)
		s := (mx - mn) / max(mx, 1e-3)
		m := max(mx, 0.05)
		hue := clamp01((g - r * 1.02) / m * 12)
		tip := clamp01((g - r * 0.90) / m * 12) * clamp01((s - 0.46) * 8)
		v = max(hue, tip) * clamp01((g - b * 1.10) / m * 7) * clamp01((s - 0.27) * 8) * clamp01((mx - 0.05) * 14)
	}
	o := gauss(k, 1)
	for s, i in solid {if !s {o.p[i] = 0}}
	return o
}

leaves :: proc(o, og: Pic, solid: []bool) {
	N :: 256
	context.allocator = context.temp_allocator // all of it goes with the page
	k := greens(og, solid)
	n := 0
	for v in k.p {if v > 0.5 {n += 1}}
	if f32(n) / (N * N) < 0.01 {return}
	L := luma(og)
	L15, L4, L08, L9 := gauss(L, 1.5), gauss(L, 4), gauss(L, 0.8), gauss(L, 9)
	act := pic(N, N, 1)
	for &v, i in act.p {v = abs(L.p[i] - L15.p[i])}
	act = gauss(act, 4)
	for &v, i in act.p {v /= L4.p[i] + 0.05}
	// how clear each 32 x 32 is
	q := pic(8, 8, 1)
	hole := pic(N, N, 1)
	for s, i in solid {
		if s {continue}
		q.p[i / N / 32 * 8 + i % N / 32] += 1.0 / 1024
		hole.p[i] = 1
	}
	irr := pic(8, 8, 1)
	for v, i in q.p {irr.p[i] = 1 if v > 0.02 && v < 0.98 else 0}
	wide := grow(irr, 1)
	for v, i in q.p {irr.p[i] = max(irr.p[i], 0.85 * wide.p[i] * (1 if v < 0.98 else 0))}
	edge := resize(irr, N, N, .Linear)
	hole = gauss(hole, 6)
	lawn := pic(N, N, 1)
	for &v, i in lawn.p {
		v = clamp01(1 - max(edge.p[i], hole.p[i] * 4) * 1.15 - min(max((act.p[i] - 0.16) * 7, 0), 0.6))
	}
	// leaves already drawn one by one, with clean edges, are left as they are
	hf, mf := pic(N, N, 1), pic(N, N, 1)
	for v, i in k.p {
		hf.p[i] = abs(L.p[i] - L08.p[i]) * v
		mf.p[i] = abs(L08.p[i] - L4.p[i]) * v
	}
	hf, mf = gauss(hf, 9), gauss(mf, 9)
	k9 := gauss(k, 9)
	rel := pic(N, N, 1)
	for &v, i in rel.p {v = mf.p[i] / max(k9.p[i] * (L9.p[i] + 0.05), 1e-4)}
	r3, r5 := gauss(rel, 3), gauss(rel, 5)
	own := pic(N, N, 1)
	for &v, i in own.p {v = clamp01((hf.p[i] / max(mf.p[i], 1e-5) - 0.62) / 0.14) * clamp01(r3.p[i] / 0.05 - 0.4)}
	near := gauss(grow(own, 14), 6)
	for &v, i in k.p {
		w := max(own.p[i], near.p[i] * 0.95)
		v = v * (1 - 0.6 * clamp01((act.p[i] - 0.24) * 8)) * (1 - w * (1 - lawn.p[i]))
	}
	for &v, i in lawn.p {v = max(v, 1 - clamp01((r5.p[i] - 0.022) / 0.022))}
	S :: 1024
	m, lw := resize(k, S, S, .Linear), resize(lawn, S, S, .Linear)
	ref := gauss(o, 1.6)
	// the way things run there
	g := gauss(luma(o), 1.5)
	xy, dif := pic(S, S, 1), pic(S, S, 1)
	edge_of :: #force_inline proc(i, n: int) -> int {return -i if i < 0 else 2 * n - 2 - i if i >= n else i}
	for y in 0 ..< S {
		a, b, c := g.p[edge_of(y - 1, S) * S:][:S], g.p[y * S:][:S], g.p[edge_of(y + 1, S) * S:][:S]
		for x in 0 ..< S {
			l, r := edge_of(x - 1, S), edge_of(x + 1, S)
			gx := a[r] - a[l] + 2 * (b[r] - b[l]) + c[r] - c[l]
			gy := c[l] - a[l] + 2 * (c[x] - a[x]) + c[r] - a[r]
			xy.p[y * S + x] = gx * gy
			dif.p[y * S + x] = gx * gx - gy * gy
		}
	}
	xy, dif = gauss(xy, 6), gauss(dif, 6)
	ax, ay := pic(S, S, 1), pic(S, S, 1)
	for i in 0 ..< S * S {
		t := 0.5 * math.atan2(2 * xy.p[i], dif.p[i]) + math.PI / 2
		c, s := math.cos(t), math.sin(t)
		if abs(s) < 1e-3 {s = 1e-3}
		sg: f32 = -1 if s > 0 else 1
		ax.p[i] = c * sg * (1 - lw.p[i])
		ay.p[i] = s * sg * (1 - lw.p[i]) - lw.p[i]
	}
	paint(o.p, ref.p, m.p, lw.p, ax.p, ay.p, S, S, 0.024, 0)
	paint(o.p, ref.p, m.p, lw.p, ax.p, ay.p, S, S, 0.022, 1)
	for _ in 0 ..< 2 {
		d := shrink(o)
		for &v, i in d.p {v = og.p[i] - v}
		u := resize(d, S, S, .Cubic)
		for &v, i in o.p {v = clamp01(v + 0.7 * u.p[i] * m.p[i / 3])}
	}
}

@(private = "file")
paint :: proc(o, ref, m, lawn, ax, ay: []f32, W, H: int, dens: f32, pass: u32) {
	Dice :: struct {
		s: u32,
	}
	rnd :: proc(d: ^Dice) -> f32 {
		d.s ~= d.s << 13
		d.s ~= d.s >> 17
		d.s ~= d.s << 5
		return f32(d.s & 0xffffff) / 16777216
	}
	d := Dice{2654435761 + 977 * pass + 1}
	for _ in 0 ..< int(f32(W * H) * dens) {
		x := int(rnd(&d) * f32(W))
		y := int(rnd(&d) * f32(H))
		i := y * W + x
		r1, r2, r3, r4 := rnd(&d), rnd(&d), rnd(&d), rnd(&d)
		if m[i] < 0.35 || r1 > m[i] {continue}
		L := lawn[i]
		len := (1 - L) * (5.2 + 3.2 * r2) + L * (4 + 4.5 * r2)
		wid := (1 - L) * (2.3 + 0.8 * r3) + L * (1 + 0.45 * r3)
		if pass == 1 {
			len *= 0.8
			wid *= 0.85
		}
		a := math.atan2(ay[i], ax[i]) + (r4 - 0.5) * ((1 - L) * 2.2 + L * 1.3)
		dx, dy := math.cos(a), math.sin(a)
		if dy > 0 {dx, dy = -dx, -dy}
		j := (rnd(&d) - 0.5) * 2
		k := 0.10 + 0.17 * abs(j) if pass == 1 else -0.12 - 0.13 * abs(j)
		k *= 1 - 0.62 * L
		c := ref[3 * i:][:3]
		lum := 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2]
		C: [3]f32
		for z in 0 ..< 3 {C[z] = c[z] * (1 + k * 1.7)}
		if pass == 1 {
			C[0] += k * 0.10 * lum
			C[1] += k * 0.10 * lum
		}
		R := int(len) + 2
		for v in max(y - R, 0) ..= min(y + R, H - 1) {
			for u in max(x - R, 0) ..= min(x + R, W - 1) {
				px, py := f32(u - x), f32(v - y)
				t := (px * dx + py * dy) / len
				w := (-px * dy + py * dx) / wid
				if t < -1 || t > 1 {continue}
				e := 1 - t * t
				e = (1 - t if t > 0 else 1) if L > 0.5 else e * (1 - 0.25 * t)
				if e <= 0 {continue}
				cov := clamp01((1 - abs(w) / e) * wid * e * 1.1)
				if cov <= 0 {continue}
				q := v * W + u
				g := ref[3 * q:][:3]
				dd := abs(g[0] - c[0]) + abs(g[1] - c[1]) + abs(g[2] - c[2])
				cov *= clamp01(1.35 - dd * 3.2) * clamp01(m[q] * 1.6) * 0.86
				sh := 1 + (0.10 if w < 0 else -0.10) * (1 - L) + (0.10 if abs(w) < 0.16 && L < 0.5 else 0)
				for z in 0 ..< 3 {o[3 * q + z] += (clamp01(C[z] * sh) - o[3 * q + z]) * cov}
			}
		}
	}
}
