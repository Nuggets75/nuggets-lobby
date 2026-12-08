# Blast Arena sprites (original art), drawn 4x and scaled down.
import math, random, os
from PIL import Image, ImageDraw, ImageFilter, ImageFont
OUT = os.path.join(os.path.dirname(os.path.realpath(__file__)), '..', '..', 'nuggets-lobby', 'games', 'bomber', 'art') + os.sep
os.makedirs(OUT, exist_ok=True)
S = 4
T = 32

def hexc(h, a=255):
    h = h.lstrip('#')
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)

def shade(c, f):
    return tuple(max(0, min(255, int(v * f))) for v in c[:3]) + (c[3] if len(c) > 3 else 255,)

def canvas(w=T, h=T):
    return Image.new('RGBA', (w * S, h * S), (0, 0, 0, 0))

def save(im, name, w=T, h=T):
    im.resize((w, h), Image.LANCZOS).save(OUT + name)

def over(im, fn):
    # semi-transparent paint blended over what is there (ImageDraw alone replaces pixels)
    layer = Image.new('RGBA', im.size, (0, 0, 0, 0))
    fn(ImageDraw.Draw(layer))
    im.alpha_composite(layer)

def rrect(d, box, r, fill, outline=None, width=0):
    d.rounded_rectangle(box, r, fill=fill, outline=outline, width=width)

THEMES = {
    'grass':  dict(f1='#5f9f3d', f2='#69aa45', hard='#8e939c', soft='#b5793a', softLine='#7a4d1f'),
    'desert': dict(f1='#d9b878', f2='#cfac6b', hard='#a7744a', soft='#c68a4c', softLine='#8a5a2a'),
    'snow':   dict(f1='#e3ecf4', f2='#d6e2ee', hard='#7da3c2', soft='#f3f7fb', softLine='#9ab6cc'),
    'lava':   dict(f1='#3b2f2d', f2='#342a29', hard='#26202b', soft='#6e3d2b', softLine='#ff8a2a'),
    'metal':  dict(f1='#5b6571', f2='#545e69', hard='#8d9094', soft='#4f7b53', softLine='#2f4d33'),
}

# floors: whole arenas for both sizes
for name, th in THEMES.items():
    for (W, H) in ((15, 13), (19, 15)):
        im = Image.new('RGBA', (W * T, H * T))
        d = ImageDraw.Draw(im)
        rnd = random.Random(hash(name) & 0xffff)
        for y in range(H):
            for x in range(W):
                c = hexc(th['f1'] if (x + y) % 2 == 0 else th['f2'])
                d.rectangle((x * T, y * T, x * T + T - 1, y * T + T - 1), fill=c)
                # a little texture
                for k in range(6):
                    px, py = x * T + rnd.randint(2, T - 3), y * T + rnd.randint(2, T - 3)
                    d.point((px, py), fill=shade(c, 0.92 if k % 2 else 1.06))
                if name == 'metal':
                    for (px, py) in ((3, 3), (T - 4, 3), (3, T - 4), (T - 4, T - 4)):
                        d.point((x * T + px, y * T + py), fill=shade(c, 0.7))
                if name == 'grass' and rnd.random() < 0.25:
                    gx, gy = x * T + rnd.randint(6, 24), y * T + rnd.randint(8, 24)
                    d.line((gx, gy, gx - 1, gy - 3), fill=shade(c, 1.2))
                    d.line((gx + 2, gy, gx + 3, gy - 3), fill=shade(c, 1.2))
        im.save(OUT + 'floor_%s_%dx%d.png' % (name, W, H))

    # hard wall: a bevelled block with a shadow edge
    im = canvas(); d = ImageDraw.Draw(im)
    c = hexc(th['hard'])
    rrect(d, (0, 0, T * S - 1, T * S - 1), 6 * S // 4, shade(c, 0.55))
    rrect(d, (0, 0, T * S - 1, (T - 4) * S - 1), 6 * S // 4, c)
    d.polygon([(2 * S, 2 * S), ((T - 2) * S, 2 * S), ((T - 5) * S, 5 * S), (5 * S, 5 * S)], fill=shade(c, 1.25))
    d.polygon([(2 * S, 2 * S), (5 * S, 5 * S), (5 * S, (T - 9) * S), (2 * S, (T - 6) * S)], fill=shade(c, 1.12))
    d.rectangle((5 * S, 5 * S, (T - 5) * S, (T - 9) * S), fill=shade(c, 1.02))
    if name == 'lava':
        over(im, lambda o: o.rectangle((5 * S, 5 * S, (T - 5) * S, (T - 9) * S), outline=hexc('#7a3cff', 140), width=S))
    if name == 'metal':
        for i in range(-4, 10):
            x0 = i * 6 * S
            d.polygon([(x0, (T - 4) * S), (x0 + 3 * S, (T - 4) * S), (x0 + 6 * S, (T - 7) * S), (x0 + 3 * S, (T - 7) * S)], fill=hexc('#d8b020'))
    save(im, 'hard_%s.png' % name)

    # crate / soft block
    im = canvas(); d = ImageDraw.Draw(im)
    c = hexc(th['soft']); line = hexc(th['softLine'])
    rrect(d, (1 * S, 2 * S, (T - 1) * S - 1, T * S - 1), 4 * S // 2, shade(c, 0.6))
    rrect(d, (1 * S, 1 * S, (T - 1) * S - 1, (T - 3) * S - 1), 4 * S // 2, c, outline=line, width=S)
    if name in ('grass', 'desert'):
        for k in (9, 16, 23):
            d.line((3 * S, k * S, (T - 3) * S, k * S), fill=shade(c, 0.78), width=S)
        d.line((3 * S, 3 * S, (T - 3) * S, (T - 5) * S), fill=line, width=2 * S)
        d.line(((T - 3) * S, 3 * S, 3 * S, (T - 5) * S), fill=line, width=2 * S)
    elif name == 'snow':
        d.ellipse((7 * S, 6 * S, 13 * S, 10 * S), fill=(255, 255, 255, 255))
        d.line((4 * S, 20 * S, 28 * S, 20 * S), fill=shade(c, 0.9), width=S)
    elif name == 'lava':
        for seg in [((6, 8), (12, 14), (10, 20)), ((20, 6), (18, 13), (24, 19)), ((14, 22), (19, 18))]:
            d.line([(px * S, py * S) for px, py in seg], fill=hexc('#ffa33a'), width=2 * S)
    elif name == 'metal':
        d.rectangle((5 * S, 5 * S, (T - 5) * S, (T - 7) * S), outline=line, width=2 * S)
        d.line((5 * S, 16 * S, (T - 5) * S, 16 * S), fill=line, width=S)
        d.text((10 * S, 7 * S), '', fill=line)
    save(im, 'soft_%s.png' % name)

# a crate on fire (any theme): flames over a dark block
im = canvas(); d = ImageDraw.Draw(im)
rrect(d, (1 * S, 1 * S, (T - 1) * S, (T - 2) * S), 3 * S, hexc('#3a2418'))
for k in range(18):
    cx, cy = random.Random(k).randint(5, 27) * S, random.Random(k + 50).randint(8, 28) * S
    r = random.Random(k + 99).randint(3, 7) * S
    col = [hexc('#ff4a1a', 220), hexc('#ff9a2a', 220), hexc('#ffd84a', 200)][k % 3]
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=col)
save(im.filter(ImageFilter.GaussianBlur(S)), 'burn.png')

# flames: centre, middles and ends
def flame(kind):
    im = canvas(); d = ImageDraw.Draw(im)
    layers = [(hexc('#ff3a10', 235), 13), (hexc('#ff9a1a', 245), 9.5), (hexc('#ffe46a', 255), 6), (hexc('#ffffff', 255), 3)]
    c = T * S / 2
    for col, w in layers:
        w = w * S
        if kind == 'c':
            d.ellipse((c - w * 1.1, c - w * 1.1, c + w * 1.1, c + w * 1.1), fill=col)
            d.rectangle((0, c - w, T * S, c + w), fill=col)
            d.rectangle((c - w, 0, c + w, T * S), fill=col)
        elif kind == 'h':
            d.rectangle((0, c - w, T * S, c + w), fill=col)
        elif kind == 'v':
            d.rectangle((c - w, 0, c + w, T * S), fill=col)
        else:
            # an end: open towards the blast, round at the tip
            tip = 5 * S
            far = T * S + 2 * w
            if kind == 'l':
                d.rounded_rectangle((tip, c - w, far, c + w), w, fill=col)
            elif kind == 'r':
                d.rounded_rectangle((-2 * w, c - w, T * S - tip, c + w), w, fill=col)
            elif kind == 'u':
                d.rounded_rectangle((c - w, tip, c + w, far), w, fill=col)
            else:
                d.rounded_rectangle((c - w, -2 * w, c + w, T * S - tip), w, fill=col)
    return im.filter(ImageFilter.GaussianBlur(S * 0.8))
for k in ('c', 'h', 'v', 'l', 'r', 'u', 'd'):
    save(flame(k), 'flame_%s.png' % k)

# bombs: round, a highlight, a fuse with a spark; flash frame
def bomb(flash, mine=False):
    im = canvas(); d = ImageDraw.Draw(im)
    body = hexc('#2b2d33') if not flash else hexc('#c8343a')
    d.ellipse((5 * S, 27 * S, 27 * S, 31 * S), fill=(0, 0, 0, 90))
    d.ellipse((5 * S, 8 * S, 27 * S, 30 * S), fill=body)
    d.ellipse((9 * S, 11 * S, 16 * S, 17 * S), fill=shade(body, 1.9) if not flash else hexc('#ff9a9a'))
    d.rectangle((14 * S, 5 * S, 18 * S, 10 * S), fill=hexc('#555a63'))
    d.line((16 * S, 5 * S, 19 * S, 2 * S), fill=hexc('#c9b37a'), width=S)
    d.ellipse((17 * S, 0, 23 * S, 6 * S), fill=hexc('#ffd84a'))
    d.ellipse((19 * S, 1 * S, 21 * S, 3 * S), fill=(255, 255, 255, 255))
    return im
save(bomb(False), 'bomb.png')
save(bomb(True), 'bomb_flash.png')

# trap bomb as the owner sees it: a flat disc with a red light
im = canvas(); d = ImageDraw.Draw(im)
d.ellipse((5 * S, 9 * S, 27 * S, 25 * S), fill=hexc('#3b3f47', 170), outline=hexc('#e0434a', 200), width=S)
d.ellipse((13 * S, 14 * S, 19 * S, 20 * S), fill=hexc('#ff4a4a', 220))
save(im, 'mine.png')

# items: an icon on a rounded tile
ITEM_BG = { 'b': '#3a4f8a', 'f': '#a8421f', 's': '#2f8a6a', 'k': '#6a4fa0', 't': '#8a6a2a', 'h': '#2f7fa0', 'm': '#c0302a', 'x': '#3b2f45' }
def item(kind):
    im = canvas(); d = ImageDraw.Draw(im)
    bg = hexc(ITEM_BG[kind])
    rrect(d, (2 * S, 3 * S, 30 * S, 31 * S), 6 * S, shade(bg, 0.55))
    rrect(d, (2 * S, 2 * S, 30 * S, 29 * S), 6 * S, bg, outline=shade(bg, 1.6), width=S)
    over(im, lambda o: o.rounded_rectangle((5 * S, 3 * S, 27 * S, 9 * S), 3 * S, fill=(255, 255, 255, 40)))
    w = (255, 255, 255, 255)
    if kind == 'b':
        d.ellipse((8 * S, 11 * S, 22 * S, 25 * S), fill=hexc('#1d1f24'))
        d.ellipse((10 * S, 13 * S, 14 * S, 17 * S), fill=hexc('#7a8090'))
        d.line((17 * S, 11 * S, 20 * S, 7 * S), fill=hexc('#e0c070'), width=S)
        d.ellipse((19 * S, 5 * S, 23 * S, 9 * S), fill=hexc('#ffd84a'))
        d.text((21 * S, 15 * S), '+', fill=w, font=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 11 * S))
    elif kind in ('f', 'm'):
        pts = [(16, 6), (21, 13), (23, 20), (16, 27), (9, 20), (11, 13), (14, 16)]
        d.polygon([(x * S, y * S) for x, y in pts], fill=hexc('#ffb02a'))
        pts2 = [(16, 13), (19, 18), (19, 22), (16, 25), (13, 22), (13, 18)]
        d.polygon([(x * S, y * S) for x, y in pts2], fill=hexc('#fff07a'))
        if kind == 'm':
            d.text((9 * S, 21 * S), 'MAX', fill=w, font=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 6 * S))
    elif kind == 's':
        # a running shoe with speed lines
        d.polygon([(9 * S, 20 * S), (13 * S, 11 * S), (18 * S, 12 * S), (19 * S, 17 * S), (25 * S, 19 * S), (25 * S, 23 * S), (9 * S, 23 * S)], fill=w)
        d.rectangle((9 * S, 23 * S, 25 * S, 25 * S), fill=hexc('#ffd84a'))
        for k, yy in enumerate((12, 16, 20)):
            d.line((3 * S, yy * S, (8 - k) * S, yy * S), fill=w, width=S)
    elif kind == 'k':
        # a boot kicking a bomb
        d.ellipse((18 * S, 9 * S, 28 * S, 19 * S), fill=hexc('#1d1f24'))
        d.polygon([(5 * S, 9 * S), (11 * S, 9 * S), (11 * S, 18 * S), (18 * S, 20 * S), (18 * S, 25 * S), (5 * S, 25 * S)], fill=hexc('#e8c070'))
    elif kind == 't':
        d.ellipse((7 * S, 14 * S, 25 * S, 25 * S), fill=hexc('#2b2d33'), outline=hexc('#ff5a5a'), width=S)
        d.ellipse((13 * S, 16 * S, 19 * S, 22 * S), fill=hexc('#ff4a4a'))
        d.text((19 * S, 3 * S), 'x2', fill=w, font=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 7 * S))
    elif kind == 'h':
        d.ellipse((7 * S, 6 * S, 25 * S, 26 * S), outline=w, width=2 * S)
        d.polygon([(16 * S, 10 * S), (22 * S, 12 * S), (21 * S, 19 * S), (16 * S, 23 * S), (11 * S, 19 * S), (10 * S, 12 * S)], fill=hexc('#9fe4ff'))
    elif kind == 'x':
        d.ellipse((8 * S, 6 * S, 24 * S, 21 * S), fill=hexc('#e9e4d6'))
        d.rectangle((11 * S, 18 * S, 21 * S, 25 * S), fill=hexc('#e9e4d6'))
        d.ellipse((10 * S, 11 * S, 15 * S, 16 * S), fill=hexc('#2a2230'))
        d.ellipse((17 * S, 11 * S, 22 * S, 16 * S), fill=hexc('#2a2230'))
        for xx in (13, 16, 19):
            d.line((xx * S, 20 * S, xx * S, 25 * S), fill=hexc('#2a2230'), width=S)
    return im
for k in ITEM_BG:
    save(item(k), 'item_%s.png' % k)

# players: little commanders in eight colours, four directions, two steps each
COLORS = { 'red': '#e2403f', 'blue': '#3f7fe6', 'green': '#3fbf55', 'yellow': '#ecca3a', 'orange': '#f08a2c',
           'purple': '#9b5be2', 'cyan': '#3ccbd9', 'pink': '#ec6cb2' }
def commander(colorhex, direction, step, dead=False):
    im = canvas(); d = ImageDraw.Draw(im)
    body = hexc(colorhex)
    if dead: body = hexc('#9a9a9a')
    dark = shade(body, 0.55)
    # shadow
    d.ellipse((7 * S, 27 * S, 25 * S, 31 * S), fill=(0, 0, 0, 80))
    # feet
    fl, fr = 0, 0
    if step == 1: fl, fr = -2, 1
    if step == 2: fl, fr = 1, -2
    if direction in (1, 2):
        d.rounded_rectangle((9 * S, (24 + fl) * S, 14 * S, (29 + fl) * S), 2 * S, fill=hexc('#2a2d33'))
        d.rounded_rectangle((18 * S, (24 + fr) * S, 23 * S, (29 + fr) * S), 2 * S, fill=hexc('#2a2d33'))
    else:
        d.rounded_rectangle((10 * S + fl * S, 25 * S, 16 * S + fl * S, 29 * S), 2 * S, fill=hexc('#2a2d33'))
        d.rounded_rectangle((16 * S + fr * S, 25 * S, 22 * S + fr * S, 29 * S), 2 * S, fill=hexc('#2a2d33'))
    # body
    d.ellipse((6 * S, 8 * S, 26 * S, 28 * S), fill=dark)
    d.ellipse((6 * S, 7 * S, 26 * S, 26 * S), fill=body)
    # antenna
    d.line((16 * S, 7 * S, 16 * S, 3 * S), fill=hexc('#2a2d33'), width=S)
    d.ellipse((14 * S, 1 * S, 18 * S, 5 * S), fill=hexc('#ffd84a') if not dead else hexc('#777777'))
    # visor
    vis = hexc('#1c2a3a')
    eye = hexc('#8af0ff') if not dead else hexc('#dddddd')
    if direction == 2:
        d.rounded_rectangle((9 * S, 12 * S, 23 * S, 19 * S), 3 * S, fill=vis)
        if dead:
            for ex in (12, 19):
                d.line(((ex - 1) * S, 14 * S, (ex + 1) * S, 17 * S), fill=eye, width=S)
                d.line(((ex + 1) * S, 14 * S, (ex - 1) * S, 17 * S), fill=eye, width=S)
        else:
            d.rectangle((11 * S, 14 * S, 13 * S, 17 * S), fill=eye)
            d.rectangle((19 * S, 14 * S, 21 * S, 17 * S), fill=eye)
        over(im, lambda o: o.ellipse((10 * S, 9 * S, 15 * S, 12 * S), fill=(255, 255, 255, 90)))
    elif direction == 1:
        d.rounded_rectangle((10 * S, 14 * S, 22 * S, 22 * S), 2 * S, fill=shade(body, 0.75))
        d.rectangle((12 * S, 16 * S, 20 * S, 17 * S), fill=shade(body, 0.55))
        d.rectangle((12 * S, 19 * S, 20 * S, 20 * S), fill=shade(body, 0.55))
    else:
        left = direction == 3
        x0 = 7 if left else 15
        d.rounded_rectangle((x0 * S, 12 * S, (x0 + 10) * S, 19 * S), 3 * S, fill=vis)
        ex = x0 + 2 if left else x0 + 6
        d.rectangle((ex * S, 14 * S, (ex + 2) * S, 17 * S), fill=eye)
        bx = 21 if left else 7
        d.rounded_rectangle((bx * S, 13 * S, (bx + 4) * S, 21 * S), 1 * S, fill=shade(body, 0.7))
    return im
for name, hx in COLORS.items():
    for direction in (1, 2, 3, 4):
        for step in (0, 1, 2):
            save(commander(hx, direction, step), 'p_%s_%d_%d.png' % (name, direction, step))
    save(commander(hx, 2, 0, dead=True), 'p_%s_dead.png' % name)
    # a small face for the scoreboard
    save(commander(hx, 2, 0), 'face_%s.png' % name, 24, 24)

# shield bubble and the curse mark
im = Image.new('RGBA', (40 * S, 40 * S), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
d.ellipse((1 * S, 1 * S, 39 * S, 39 * S), fill=(120, 220, 255, 50), outline=(170, 240, 255, 210), width=2 * S)
d.ellipse((8 * S, 5 * S, 18 * S, 11 * S), fill=(255, 255, 255, 120))
im.resize((40, 40), Image.LANCZOS).save(OUT + 'shield.png')
im = item('x').resize((14, 14), Image.LANCZOS); im.save(OUT + 'curse.png')
print(len(os.listdir(OUT)), 'files')

# the Minigames window's icon: the style of the other tiles, a bomb on red-orange
im = Image.new('RGBA', (256, 256), (0, 0, 0, 0))
grad = Image.new('RGBA', (256, 256))
gd = ImageDraw.Draw(grad)
for y in range(256):
    t = y / 255
    c1, c2 = (233, 112, 52), (176, 58, 36)
    gd.line((0, y, 255, y), fill=tuple(int(c1[k] + (c2[k] - c1[k]) * t) for k in range(3)) + (255,))
mask = Image.new('L', (256, 256), 0)
ImageDraw.Draw(mask).rounded_rectangle((4, 4, 251, 251), 56, fill=255)
im.paste(grad, (0, 0), mask)
d = ImageDraw.Draw(im)
d.rounded_rectangle((4, 4, 251, 251), 56, outline=(120, 40, 24, 255), width=6)
d.ellipse((58, 78, 190, 210), fill=(255, 255, 255, 255))
d.rectangle((112, 58, 140, 86), fill=(255, 255, 255, 255))
d.line((134, 60, 158, 34), fill=(255, 255, 255, 255), width=10)
d.ellipse((150, 18, 186, 54), fill=(255, 226, 110, 255))
over(im, lambda o: o.ellipse((84, 106, 112, 134), fill=(233, 112, 52, 120)))
im.resize((64, 64), Image.LANCZOS).save(os.path.join(OUT, '..', '..', 'art', 'ic_bomber.png'))
