# Draws port/src/qol/timed_art.png: the words of a timed hit and its two marks,
# flat, in the port's own menu letters (Overlock Black, SIL OFL, from
# Fontsource). python3, cairocffi, numpy, Pillow; run from the repository root.
import glob, sys, numpy as np, cairocffi as c
from PIL import Image, ImageDraw, ImageFilter, ImageFont
F = (sys.argv[1:] or glob.glob('fonts/**/overlock-latin-900-normal.*tf', recursive=True))[0]
W, H, ROW, UP = 1024, 512, 128, 2
GOLD, CREAM, DULL, DARK = (242, 189, 87), (247, 240, 219), (176, 160, 154), (33, 23, 26)
out = Image.new('RGBA', (W, H)); f = ImageFont.truetype(F, 112 * UP)
def flat(mask, ink, rim=7):
    # a flat colour and a dark rim, as the menus' labels have
    e = mask.filter(ImageFilter.MaxFilter(2 * rim * UP + 1 - 4)).filter(ImageFilter.GaussianBlur(1.6 * UP))
    e = e.point(lambda v: min(255, int(v * 1.7)))
    m, a = (np.asarray(x.resize((x.width // UP, x.height // UP), Image.LANCZOS), np.float32)[..., None] / 255 for x in (mask, e))
    rgb = np.array(DARK) * (1 - m) + np.array(ink) * m
    return Image.fromarray(np.dstack([rgb, np.maximum(a, m) * 255]).clip(0, 255).astype(np.uint8), 'RGBA')
def word(t, x, row, ink):
    w = int(f.getlength(t) / UP) + 24
    m = Image.new('L', (w * UP, ROW * UP)); ImageDraw.Draw(m).text((12 * UP, 98 * UP), t, 255, f, anchor='ls')
    out.paste(flat(m, ink), (x, row * ROW)); print(repr(t), [x, row * ROW, w, ROW]); return x + w + 8
x = word('Perfeito!', 0, 0, GOLD); word('Perfect!', x, 0, GOLD)
x = word('Bom', 0, 1, CREAM); x = word('Good', x, 1, CREAM)
x = word('Errou', 0, 2, DULL); word('Missed', x, 2, DULL)
def mark(x, draw):
    s = c.ImageSurface(c.FORMAT_A8, ROW * UP, ROW * UP); g = c.Context(s); g.scale(UP, UP); g.set_line_cap(c.LINE_CAP_ROUND); g.set_line_join(c.LINE_JOIN_ROUND); g.set_line_width(10); draw(g); g.stroke()
    m = Image.frombuffer('L', (s.get_stride(), ROW * UP), bytes(s.get_data()), 'raw', 'L', 0, 1).crop((0, 0, ROW * UP, ROW * UP))
    out.paste(flat(m, (255, 255, 255), 5), (x, 3 * ROW)); print([x, 3 * ROW, ROW, ROW])
def blade(g):
    g.move_to(100, 28); g.line_to(42, 86); g.move_to(34, 66); g.line_to(62, 94); g.move_to(42, 86); g.line_to(28, 100)
def shield(g):
    g.move_to(64, 24); g.curve_to(76, 32, 88, 35, 98, 35); g.curve_to(100, 70, 88, 92, 64, 106); g.curve_to(40, 92, 28, 70, 30, 35); g.curve_to(40, 35, 52, 32, 64, 24); g.close_path()
mark(0, blade); mark(ROW, shield)
out.save('port/src/qol/timed_art.png')
