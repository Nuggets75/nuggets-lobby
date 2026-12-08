# python3 render.py snap.json out.png W H
import json, sys, os
from PIL import Image, ImageDraw, ImageFont
snap = json.load(open(sys.argv[1]))
W, H = int(sys.argv[3]), int(sys.argv[4])
TEX = '/tmp/fa-rel'
img = Image.new('RGBA', (W, H), (0, 0, 0, 255))
cache = {}
NAMED = {'black': 'ff000000', 'white': 'ffffffff', 'gray': 'ff808080', 'grey': 'ff808080', 'red': 'ffff0000', 'green': 'ff00ff00', 'yellow': 'ffffff00', 'orange': 'ffffa500', 'blue': 'ff0000ff'}
def col(c, alpha=1.0):
    if c is None: return None
    c = NAMED.get(c.lower(), c)
    c = c.lstrip('#')
    if len(c) == 6: c = 'ff' + c
    if len(c) != 8: return None
    try:
        a, r, g, b = int(c[0:2], 16), int(c[2:4], 16), int(c[4:6], 16), int(c[6:8], 16)
    except ValueError:
        return None
    return (r, g, b, int(a * alpha))
def tex(path):
    if path in cache: return cache[path]
    im = None
    full = None
    p = path.lower()
    for dp in [TEX]:
        cand = dp + path
        if os.path.exists(cand): full = cand
    for prefix, base in (('/nuggetslobby/', '/tmp/nltest/games-new/'), ('/mods/', '/tmp/nltest/mods/')):
        if path.lower().startswith(prefix):
            cand = base + path[len(prefix):].lower()
            if os.path.exists(cand): full = cand
    if full is None:
        # case-insensitive lookup
        idx = cache.setdefault('__idx', {})
        if not idx:
            for dp, dn, fn in os.walk(TEX + '/textures'):
                for f in fn: idx[os.path.join(dp, f).lower()] = os.path.join(dp, f)
        full = idx.get((TEX + path).lower())
    if full:
        try: im = Image.open(full).convert('RGBA')
        except Exception: im = None
    cache[path] = im
    return im
fonts = {}
def font(size, bold):
    key = (size, bold)
    if key not in fonts:
        f = '/usr/share/fonts/truetype/liberation/LiberationSans-%s.ttf' % ('Bold' if bold else 'Regular')
        fonts[key] = ImageFont.truetype(f, max(6, int(size)))
    return fonts[key]
order = sorted(range(len(snap)), key=lambda i: (snap[i]['d'], i))
missing = set()
for i in order:
    s = snap[i]
    x, y, w, h = int(round(s['x'])), int(round(s['y'])), int(round(s['w'])), int(round(s['h']))
    alpha = float(s['alpha']) if s.get('alpha') not in (None, 'nil') else 1.0
    if s.get('items'):
        size = float(s.get('size') or 13)
        f = font(size, False)
        d = ImageDraw.Draw(img)
        rowh = int(size * 1.25)
        for k, t in enumerate(s['items']):
            ty = y + k * rowh
            if ty + rowh > y + h: break
            d.text((x + 1, ty + 1), t, font=f, fill=(0, 0, 0, 255))
            d.text((x, ty), t, font=f, fill=(0xba, 0xdb, 0xdb, 255))
        continue
    if s['kind'] in ('Text',):
        t = s.get('text')
        if not t: continue
        fnt = s.get('font') or ''
        bold = ('Bold' in fnt or 'Gras' in fnt or 'Zeroes' in fnt)
        size = float(s.get('size') or 12)
        c = col(s.get('color') or 'ffffffff', alpha) or (255, 255, 255, 255)
        d = ImageDraw.Draw(img)
        f = font(size, bold)
        d.text((x + 1, y + 1), t, font=f, fill=(0, 0, 0, c[3]))
        d.text((x, y), t, font=f, fill=c)
        continue
    if w <= 0 or h <= 0 or w > 5000 or h > 5000: continue
    if s.get('tex'):
        im = tex(s['tex'])
        if im is None:
            missing.add(s['tex']); continue
        uv = s.get('uv')
        if uv:
            iw, ih = im.size
            box = (int(round(uv[0] * iw)), int(round(uv[1] * ih)), int(round(uv[2] * iw)), int(round(uv[3] * ih)))
            if box[2] > box[0] and box[3] > box[1]: im = im.crop(box)
        im = im.resize((w, h))
        if alpha < 1:
            a = im.getchannel('A').point(lambda v: int(v * alpha)); im.putalpha(a)
        img.alpha_composite(im, (x, y)) if x >= 0 and y >= 0 else img.paste(im, (x, y), im)
    elif s.get('color'):
        c = col(s['color'], alpha)
        if c and c[3] > 0:
            layer = Image.new('RGBA', (w, h), c)
            img.alpha_composite(layer, (max(0, x), max(0, y))) if x >= 0 and y >= 0 else None
img.convert('RGB').save(sys.argv[2])
if missing: print('missing textures:', len(missing), sorted(missing)[:10])
