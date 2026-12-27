# Draws port/src/qol/timed_art.png: the plate of a timed hit in its four states,
# its two marks, wings and gems, and the words, in the port's own menu letters
# (Overlock Black, SIL OFL, from Fontsource). python3, cairocffi, numpy, Pillow;
# from the repository root: tools/timed_art.py FONT.ttf
import sys, math, numpy as np, cairocffi as c
from PIL import Image, ImageDraw, ImageFilter, ImageFont
W, H, K = 1600, 760, 2
S = c.ImageSurface(c.FORMAT_ARGB32, W * K, H * K); g = c.Context(S); g.scale(K, K)
def lin(x0, y0, x1, y1, *st):
    p = c.LinearGradient(x0, y0, x1, y1)
    for k, r, gg, b, *a in st: p.add_color_stop_rgba(k, r / 255, gg / 255, b / 255, *(a or [1]))
    return p
def shape(x, y, w, h, r):
    # corners cut in small steps, as the game's windows have them
    g.move_to(x + r, y); g.line_to(x + w - r, y); g.curve_to(x + w - r, y + r * .7, x + w - r * .7, y + r, x + w, y + r); g.line_to(x + w, y + h - r); g.curve_to(x + w - r * .7, y + h - r, x + w - r, y + h - r * .7, x + w - r, y + h); g.line_to(x + r, y + h); g.curve_to(x + r, y + h - r * .7, x + r * .7, y + h - r, x, y + h - r); g.line_to(x, y + r); g.curve_to(x + r * .7, y + r, x + r, y + r * .7, x + r, y); g.close_path()
PW, PH = 520, 176; BX, BY, BW, BH = 26, 24, 468, 122
def plate(ox, oy, rim, face, dark, glow=None):
    g.save(); g.translate(ox, oy)
    for i in range(12): shape(BX - 11 + i, BY - 6 + i, BW + 22 - 2 * i, BH + 24 - 2 * i, 14); g.set_source_rgba(.06, .03, .03, .045); g.fill()
    if glow:
        for i in range(16): shape(BX - 16 + i, BY - 16 + i, BW + 32 - 2 * i, BH + 32 - 2 * i, 16); g.set_source_rgba(*glow, .035); g.fill()
    shape(BX, BY, BW, BH, 14); g.set_source_rgb(*dark); g.fill()
    shape(BX + 4, BY + 4, BW - 8, BH - 8, 12); g.set_source(lin(0, BY, 0, BY + BH, *rim)); g.fill()
    shape(BX + 13, BY + 13, BW - 26, BH - 26, 9); g.set_source_rgb(*dark); g.fill()
    shape(BX + 15.5, BY + 15.5, BW - 31, BH - 31, 8); g.set_source(lin(0, BY + 15, 0, BY + BH - 15, *face)); g.fill()
    shape(BX + 21, BY + 21, BW - 42, BH - 42, 6); g.set_source_rgba(*dark, .28); g.set_line_width(1.6); g.stroke()
    g.restore()
BRONZE = ((0, 226, 178, 128), (.3, 178, 122, 76), (.7, 122, 74, 46), (1, 168, 112, 70)); GOLD = ((0, 255, 246, 196), (.3, 246, 194, 84), (.65, 176, 104, 28), (1, 246, 190, 84)); SILVER = ((0, 252, 253, 255), (.3, 184, 196, 212), (.7, 108, 122, 144), (1, 196, 206, 220)); STONE = ((0, 132, 122, 118), (.4, 92, 84, 82), (1, 66, 58, 58))
plate(0, 0, BRONZE, ((0, 240, 224, 190), (.5, 226, 206, 166), (1, 202, 176, 132)), (.24, .13, .09))
plate(PW, 0, GOLD, ((0, 255, 232, 142), (.45, 246, 194, 74), (1, 196, 122, 34)), (.33, .16, .05), (1, .76, .28))
plate(0, PH, SILVER, ((0, 246, 240, 222), (.5, 232, 222, 198), (1, 204, 194, 172)), (.17, .18, .24))
plate(PW, PH, STONE, ((0, 118, 108, 104), (.5, 94, 85, 83), (1, 70, 62, 62)), (.12, .09, .09))
# the stone's cracks and stains
g.save(); g.translate(PW, PH); shape(BX + 4, BY + 4, BW - 8, BH - 8, 12); g.clip(); rng = np.random.default_rng(5)
for _ in range(26): x, y, r = rng.uniform(30, 490), rng.uniform(28, 142), rng.uniform(4, 22); g.arc(x, y, r, 0, 7); g.set_source_rgba(*((.42, .14, .11) if rng.random() < .3 else (.05, .04, .04)), .07); g.fill()
def crack(x, y, a, l, w):
    g.move_to(x, y); p = []
    while l > 0: a += rng.uniform(-.55, .55); d = rng.uniform(9, 18); x += d * math.cos(a); y += d * math.sin(a); l -= d; g.line_to(x, y); p.append((x, y, a, l))
    g.set_line_width(w); g.set_line_join(c.LINE_JOIN_MITER); g.set_source_rgba(.05, .03, .03, .95); g.stroke()
    if w > 1.5: [crack(q[0], q[1], q[2] + rng.choice((-1, 1)) * .9, q[3] * .55 + 12, w * .55) for q in p[1::3]]
crack(330, 22, 1.4, 128, 4); crack(120, 148, -1.1, 90, 3); crack(494, 96, 3.3, 100, 3); crack(214, 24, 1.9, 60, 2.4); g.restore()
# gem and wing
def gem(ox, oy, rim, a, b, d):
    g.save(); g.translate(ox + 60, oy + 34); r = 24
    for sgn in (-1, 1): g.move_to(sgn * 14, 8); g.curve_to(sgn * 34, -2, sgn * 44, 6, sgn * 54, 15); g.curve_to(sgn * 40, 14, sgn * 30, 18, sgn * 12, 20); g.close_path(); g.set_source(lin(0, -8, 0, 20, *rim)); g.fill_preserve(); g.set_source_rgb(.2, .12, .1); g.set_line_width(3); g.stroke()
    def di(k): g.move_to(0, -r * k); g.line_to(r * k, 0); g.line_to(0, r * k); g.line_to(-r * k, 0); g.close_path()
    di(1); g.set_source_rgb(.2, .12, .1); g.fill(); di(.86); g.set_source(lin(-14, -14, 14, 14, *rim)); g.fill(); di(.58); g.set_source_rgb(.2, .12, .1); g.fill(); di(.5); g.set_source(lin(-8, -8, 8, 8, a, b, d)); g.fill(); g.restore()
gem(1048, 0, GOLD, (0, 255, 252, 220), (.5, 255, 196, 70), (1, 206, 106, 20)); gem(1168, 0, SILVER, (0, 214, 252, 255), (.5, 86, 186, 236), (1, 30, 84, 168)); gem(1288, 0, SILVER, (0, 220, 255, 214), (.5, 98, 208, 110), (1, 30, 120, 60))
g.save(); g.translate(1048, 80)  # the right wing, its root at its left
for k, (l, a) in enumerate(((118, -1.02), (104, -.62), (84, -.20))):
    g.save(); g.translate(8, 88 + 5 * k); g.rotate(a); g.move_to(0, -9); g.curve_to(l * .4, -26, l * .8, -20, l, -4); g.curve_to(l * .8, 2, l * .5, 13, 0, 11); g.close_path(); g.set_source(lin(0, -20, 0, 12, (0, 255, 246, 196), (.5, 246, 194, 84), (1, 186, 112, 32))); g.fill_preserve(); g.set_source_rgb(.33, .16, .05); g.set_line_width(4.5); g.stroke(); g.move_to(8, 1); g.curve_to(l * .4, -8, l * .7, -8, l * .84, -5); g.set_line_width(2); g.set_source_rgba(.33, .16, .05, .6); g.stroke(); g.restore()
g.restore()
# light: a soft round, a star, a trail that thins to its left
q = c.RadialGradient(1264, 144, 0, 1264, 144, 63)
for i in range(17): k = i / 16; a = 1 - k; q.add_color_stop_rgba(k, 1, 1, 1, a * a * (3 - 2 * a))
g.set_source(q); g.rectangle(1200, 80, 128, 128); g.fill()
def ray(cx, cy, l, w):
    for a in range(4):
        g.save(); g.translate(cx, cy); g.rotate(a * math.pi / 2); g.move_to(0, -w); g.curve_to(l * .2, -w * .35, l * .5, -.6, l, 0); g.curve_to(l * .5, .6, l * .2, w * .35, 0, w); g.close_path(); g.set_source_rgb(1, 1, 1); g.fill(); g.restore()
ray(1400, 144, 62, 9)
# marks: a sword and a shield, plain
def rim(col, l=8): g.set_source_rgb(.17, .10, .08); g.set_line_width(l); g.set_line_join(c.LINE_JOIN_ROUND); g.stroke_preserve(); g.set_source(col); g.fill()
STEEL = ((0, 252, 254, 255), (.46, 206, 216, 228), (.54, 132, 146, 168), (1, 178, 190, 208))
g.save(); g.translate(1112, 268); g.rotate(math.pi / 4); g.move_to(0, -62); g.line_to(10, -48); g.line_to(8, 20); g.line_to(-8, 20); g.line_to(-10, -48); g.close_path(); rim(lin(-10, 0, 10, 0, *STEEL)); g.rectangle(-4.5, 28, 9, 22); rim(lin(0, 28, 0, 50, (0, 150, 70, 44), (1, 90, 34, 28))); g.move_to(-26, 18); g.line_to(26, 18); g.line_to(22, 28); g.line_to(-22, 28); g.close_path(); rim(lin(0, 18, 0, 28, *BRONZE)); g.arc(0, 55, 7, 0, 7); rim(lin(0, 48, 0, 62, *BRONZE)); g.restore()
g.save(); g.translate(1240, 268)
def sh(k): g.move_to(0, -54 * k); g.curve_to(16 * k, -44 * k, 32 * k, -42 * k, 45 * k, -42 * k); g.curve_to(47 * k, 4 * k, 32 * k, 38 * k, 0, 57 * k); g.curve_to(-32 * k, 38 * k, -47 * k, 4 * k, -45 * k, -42 * k); g.curve_to(-32 * k, -42 * k, -16 * k, -44 * k, 0, -54 * k); g.close_path()
sh(1); rim(lin(-45, -50, 45, 55, *BRONZE)); sh(.72); g.set_source_rgb(.17, .10, .08); g.fill(); sh(.65); g.set_source(lin(-30, 0, 30, 0, *STEEL)); g.fill(); g.restore()
b = np.frombuffer(S.get_data(), 'u1').reshape(H * K, W * K, 4)[..., [2, 1, 0, 3]].astype(np.float32)
b = b.reshape(H, K, W, K, 4).mean((1, 3)); a = b[..., 3:]; b[..., :3] = np.where(a > .5, b[..., :3] * 255 / np.maximum(a, 1), 255)
out = Image.fromarray(b.clip(0, 255).astype(np.uint8), 'RGBA')
f = ImageFont.truetype(sys.argv[1], 84 * 2)
def word(t, x, y, top, low, dark):
    w = int(f.getlength(t) / 2) + 24; m = Image.new('L', (w * 2, 224)); ImageDraw.Draw(m).text((24, 160), t, 255, f, anchor='ls')
    e = m.filter(ImageFilter.MaxFilter(17)).filter(ImageFilter.GaussianBlur(2)); m, e = (np.asarray(i.resize((w, 112), Image.LANCZOS), np.float32)[..., None] / 255 for i in (m, e))
    k = np.clip((np.arange(112) - 26) / 54, 0, 1)[:, None, None]; ink = np.array(top) * (1 - k) + np.array(low) * k; rgb = np.array(dark) * (1 - m) + ink * m
    out.paste(Image.fromarray(np.dstack([np.broadcast_to(rgb, (112, w, 3)), np.maximum(e, m) * 255]).clip(0, 255).astype(np.uint8), 'RGBA'), (x, y)); print(repr(t), [x, y, w, 112]); return x + w + 6
x = 0
for t in ('Perfeito!', 'Perfect!', 'Bom', 'Good'): x = word(t, x, 360, *(((255, 250, 220), (255, 224, 130), (92, 44, 14)) if t[0] == 'P' else ((255, 255, 255), (222, 230, 240), (44, 48, 70))))
x = 0
for t in ('Errou', 'Missed'): x = word(t, x, 480, (226, 216, 210), (166, 152, 148), (36, 26, 26))
out = out.crop((0, 0, W, 600)); out.save('port/src/qol/timed_art.png')
p = Image.new('RGBA', out.size, (178, 150, 96, 255)); p.alpha_composite(out); p.convert('RGB').save('/tmp/a.png')
