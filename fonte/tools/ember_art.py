# Draws port/src/qol/ember_art.png and writes ember_art.odin (where each piece
# is): the letters of the port's own menus (Overlock, SIL OFL, from Fontsource)
# and their marks. python3, cairocffi, numpy, Pillow; from the repository root:
# tools/ember_art.py FOLDER_OF_TTF
import sys, math, numpy as np, cairocffi as c
from PIL import Image, ImageDraw, ImageFilter, ImageFont
D = sys.argv[1]; W, H = 2048, 1536
A = Image.new('L', (W, H))
CH = ''.join(map(chr, range(32, 127))) + 'ÀÁÂÃÇÉÊÍÓÔÕÚÜàáâãçéêíóôõúüñªº°·–—…×%“”'
CH = ''.join(dict.fromkeys(CH))
x = y = 4; row = 0; G = {}
def room(w, h):
    global x, y, row
    if x + w + 4 > W: x, y, row = 4, y + row + 4, 0
    at = (x, y); x += w + 4; row = max(row, h); assert y + h < H, 'cheio'
    return at
FACES = (('Black', 'overlock-latin-900-normal', 76), ('Bold', 'overlock-latin-700-normal', 46), ('Plain', 'overlock-latin-400-normal', 40))
for name, file, size in FACES:
    f = ImageFont.truetype(f'{D}/{file}.ttf', size); up = int(size * 1.02); h = int(size * 1.36); L = []
    for ch in CH:
        a = f.getlength(ch); w = int(a) + 12; m = Image.new('L', (w, h)); ImageDraw.Draw(m).text((6, up), ch, 255, f, anchor='ls'); at = room(w, h); A.paste(m, at); L.append((at[0], at[1], w, h, a))
    G[name] = (size, up, L)
x, y, row = 4, y + row + 6, 0
P = {}
def put(name, m): at = room(*m.size); A.paste(m, at); P[name] = (*at, *m.size)
def cairo(w, h, draw, k=4):
    s = c.ImageSurface(c.FORMAT_A8, w * k, h * k); g = c.Context(s); g.scale(k, k); draw(g)
    return Image.frombuffer('L', (s.get_stride(), h * k), bytes(s.get_data()), 'raw', 'L', 0, 1).crop((0, 0, w * k, h * k)).resize((w, h), Image.LANCZOS)
# ink: a brush's stroke, solid at its left and dry at its right
rng = np.random.default_rng(11)
def stroke(w, h, dry=.55):
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32); v = (yy + .5) / h
    hair = np.repeat(rng.random((h, 1)), w, 1).astype(np.float32); hair = np.asarray(Image.fromarray((hair * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(.8)), np.float32) / 255
    n = np.asarray(Image.fromarray((rng.random((h // 3, w // 40)) * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC), np.float32) / 255
    edge = .10 + .05 * np.sin(xx / 97) + .05 * np.sin(xx / 41 + 2) + .06 * n
    body = np.clip((v - edge) / .05, 0, 1) * np.clip((1 - edge * .9 - v) / .05, 0, 1)
    end = np.clip((dry + (1 - dry) * (.15 + 1.1 * (hair * .75 + n * .25)) - xx / w) / .05, 0, 1); start = np.clip((xx - 6 - 16 * hair) / 7, 0, 1)
    return Image.fromarray((body * end * start * 255).clip(0, 255).astype(np.uint8))
put('Band', stroke(900, 120)); put('Dab', stroke(420, 74, .72))
x, y, row = 4, y + row + 6, 0
i = np.arange(256, dtype=np.float32) / 255
yy, xx = np.mgrid[0:128, 0:128]; r = np.hypot(xx - 63.5, yy - 63.5) / 64; a = np.clip(1 - r, 0, 1); put('Glow', Image.fromarray((a * a * (3 - 2 * a) * 255).astype(np.uint8)))
put('Dot', cairo(32, 32, lambda g: (g.arc(16, 16, 13, 0, 7), g.fill())))
def icon(name, f, w=5.0):
    def d(g): g.set_line_width(w); g.set_line_cap(c.LINE_CAP_ROUND); g.set_line_join(c.LINE_JOIN_ROUND); f(g); g.stroke()
    put(name, cairo(72, 72, d))
def poly(g, *p, close=False):
    g.move_to(*p[0]); [g.line_to(*q) for q in p[1:]]; close and g.close_path()
def dot(g, x, y, r): g.stroke(); g.arc(x, y, r, 0, 7); g.fill()
def ring(g, x, y, r): g.new_sub_path(); g.arc(x, y, r, 0, 2 * math.pi)
icon('Item', lambda g: (poly(g, (28, 10), (44, 10)), g.move_to(31, 10), g.line_to(31, 28), g.curve_to(10, 38, 12, 62, 36, 62), g.curve_to(60, 62, 62, 38, 41, 28), g.line_to(41, 10), g.move_to(20, 46), g.curve_to(28, 40, 42, 50, 52, 44)))
icon('Magic', lambda g: (g.move_to(38, 8), g.curve_to(42, 24, 60, 30, 56, 48), g.curve_to(52, 66, 20, 66, 16, 48), g.curve_to(13, 36, 23, 32, 25, 22), g.curve_to(31, 26, 32, 30, 33, 32), g.curve_to(38, 26, 38, 16, 38, 8), g.move_to(29, 54), g.curve_to(29, 46, 36, 46, 37, 40), g.curve_to(42, 46, 43, 50, 42, 54)))
icon('Equip', lambda g: (poly(g, (60, 12), (24, 48)), poly(g, (18, 36), (36, 54)), poly(g, (24, 48), (13, 59))))
icon('Status', lambda g: (ring(g, 36, 23, 12), g.move_to(12, 61), g.curve_to(14, 38, 58, 38, 60, 61)))
icon('Change', lambda g: (poly(g, (12, 26), (58, 26)), poly(g, (47, 15), (58, 26)), poly(g, (60, 47), (14, 47)), poly(g, (25, 58), (14, 47))))
def sliders(g):
    for yy, k in ((18, 46), (36, 24), (54, 40)): poly(g, (11, yy), (61, yy))
    for yy, k in ((18, 46), (36, 24), (54, 40)): dot(g, k, yy, 7.5)
icon('Options', sliders)
icon('Save', lambda g: (poly(g, (17, 10), (55, 10), (55, 62), (36, 48), (17, 62), close=True)))
icon('Masters', lambda g: (poly(g, (36, 8), (44, 27), (64, 28), (48, 41), (54, 61), (36, 49), (18, 61), (24, 41), (8, 28), (28, 27), close=True)))
icon('Journal', lambda g: (g.move_to(36, 18), g.curve_to(26, 11, 16, 12, 9, 14), g.line_to(9, 57), g.curve_to(18, 54, 28, 54, 36, 61), g.curve_to(44, 54, 54, 54, 63, 57), g.line_to(63, 14), g.curve_to(56, 12, 46, 11, 36, 18), g.line_to(36, 61)))
def layers(g):
    poly(g, (36, 10), (62, 24), (36, 38), (10, 24), close=True); poly(g, (10, 36), (36, 50), (62, 36)); poly(g, (10, 48), (36, 62), (62, 48))
icon('Image', layers)
def sun(g):
    ring(g, 36, 36, 12)
    for k in range(8): q = k * math.pi / 4; poly(g, (36 + 20 * math.cos(q), 36 + 20 * math.sin(q)), (36 + 28 * math.cos(q), 36 + 28 * math.sin(q)))
icon('Light', sun)
icon('Screen', lambda g: (poly(g, (8, 14), (64, 14), (64, 50), (8, 50), close=True), poly(g, (24, 62), (48, 62)), poly(g, (36, 50), (36, 62))))
def pad(g):
    g.move_to(20, 22); g.curve_to(4, 22, 2, 58, 14, 58); g.curve_to(22, 58, 22, 48, 30, 48); g.line_to(42, 48); g.curve_to(50, 48, 50, 58, 58, 58); g.curve_to(70, 58, 68, 22, 52, 22); g.close_path(); poly(g, (17, 35), (29, 35)); poly(g, (23, 29), (23, 41)); dot(g, 47, 39, 3.4); dot(g, 54, 32, 3.4)
icon('Pad', pad)
def scale(g):
    poly(g, (36, 10), (36, 61)); poly(g, (22, 61), (50, 61)); poly(g, (12, 20), (60, 20)); poly(g, (12, 20), (4, 42), (20, 42), close=True); poly(g, (60, 20), (52, 42), (68, 42), close=True)
icon('Scale', scale, 4.4)
icon('Compass', lambda g: (ring(g, 36, 36, 27), poly(g, (48, 24), (40, 40), (24, 48), (32, 32), close=True)))
icon('Text', lambda g: (poly(g, (9, 13), (63, 13), (63, 49), (34, 49), (20, 62), (20, 49), (9, 49), close=True), poly(g, (21, 26), (51, 26)), poly(g, (21, 37), (41, 37))))
icon('Clock', lambda g: (ring(g, 36, 36, 26), poly(g, (36, 20), (36, 37), (47, 44))))
icon('Coin', lambda g: (ring(g, 36, 36, 26), poly(g, (27, 26), (45, 26), (27, 47), (45, 47))))
icon('Cross', lambda g: (ring(g, 36, 36, 28), poly(g, (26, 26), (46, 46)), poly(g, (46, 26), (26, 46))), 4.4)
icon('Circle', lambda g: (ring(g, 36, 36, 28), ring(g, 36, 36, 12)), 4.4)
icon('Triangle', lambda g: (ring(g, 36, 36, 28), poly(g, (36, 22), (49, 45), (23, 45), close=True)), 4.4)
icon('Square', lambda g: (ring(g, 36, 36, 28), poly(g, (26, 26), (46, 26), (46, 46), (26, 46), close=True)), 4.4)
icon('Right', lambda g: poly(g, (28, 16), (48, 36), (28, 56)), 7)
out = Image.merge('RGBA', (Image.new('L', (W, H), 255),) * 3 + (A,)); H2 = y + row + 4
A.crop((0, 0, W, H2)).save('port/src/qol/ember_art.png')
o = ['// Written by tools/ember_art.py: where each piece of ember_art.png is.', 'package qol', '', f'@(private)\nEMBER_W :: {W}', f'@(private)\nEMBER_H :: {H2}', '', '@(private)\nEmber_Glyph :: struct {\n\tx, y, w, h: u16,\n\tadvance:    f32,\n}', '', '@(private)\nEmber_Face :: enum u8 {\n' + ''.join(f'\t{n},\n' for n, _, _ in FACES) + '}', '', '@(private)\nEMBER_CHARS :: ' + '"' + CH.replace('\\', '\\\\').replace('"', '\\"') + '"', f'@(private)\nEMBER_COUNT :: {len(CH)}', '', '@(private, rodata)\nEMBER_SIZE := [Ember_Face]f32{' + ', '.join(f'.{n} = {G[n][0]}' for n in G) + '}', '@(private, rodata)\nEMBER_BASE := [Ember_Face]f32{' + ', '.join(f'.{n} = {G[n][1]}' for n in G) + '}', '', '@(private, rodata)\nEMBER_GLYPHS := [Ember_Face][EMBER_COUNT]Ember_Glyph {']
for n in G: o += [f'\t.{n} = {{'] + ['\t\t' + ' '.join('{%d, %d, %d, %d, %.2f},' % t for t in G[n][2][k:k + 6]) for k in range(0, len(CH), 6)] + ['\t},']
o += ['}', '', '@(private)\nEmber_Mark :: enum u8 {\n' + ''.join(f'\t{n},\n' for n in P) + '}', '', '@(private, rodata)\nEMBER_MARKS := [Ember_Mark][4]f32 {\n' + ''.join('\t.%s = {%d, %d, %d, %d},\n' % (n, *P[n]) for n in P) + '}', '']
open('port/src/qol/ember_art.odin', 'w').write('\n'.join(o)); print(W, H2, len(CH), P.keys())
