"""Block Drop's pictures: the blocks (one per piece colour, garbage, the ghost) and the
Minigames icon.

    python3 blocks_art.py
"""
import os

from PIL import Image, ImageDraw

GAMES = os.path.join(os.path.dirname(os.path.realpath(__file__)), '..', '..', 'nuggets-lobby', 'games')
ART = os.path.join(GAMES, 'blocks', 'art')

# our own colours (index = piece: I O T S Z J L, then garbage); view.lua has the same list
COLORS = ['e85d75', 'f2b632', '4fb3e8', '9b6ee8', '5cc46e', 'ef8a3c', '3fd0c4', '6b7480']


def rgb(hexstr):
    return tuple(int(hexstr[i:i + 2], 16) for i in (0, 2, 4))


def mix(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def block(color, size=32):
    s = 4
    n = size * s
    base = rgb(color)
    light = mix(base, (255, 255, 255), 0.45)
    dark = mix(base, (0, 0, 0), 0.45)
    edge = mix(base, (0, 0, 0), 0.65)
    im = Image.new('RGBA', (n, n))
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, n - 1, n - 1], fill=edge + (255,))
    b = 1 * s
    bevel = 4 * s
    # the bevel: light top and left, dark bottom and right
    d.polygon([(b, b), (n - b, b), (n - b - bevel, b + bevel), (b + bevel, b + bevel), (b + bevel, n - b - bevel),
               (b, n - b)], fill=light + (255,))
    d.polygon([(n - b, n - b), (b, n - b), (b + bevel, n - b - bevel), (n - b - bevel, n - b - bevel),
               (n - b - bevel, b + bevel), (n - b, b)], fill=dark + (255,))
    # the face, a little lighter at the top
    top, bottom = mix(base, (255, 255, 255), 0.12), mix(base, (0, 0, 0), 0.08)
    for y in range(b + bevel, n - b - bevel):
        t = (y - b - bevel) / max(1, n - 2 * (b + bevel))
        d.line([(b + bevel, y), (n - b - bevel - 1, y)], fill=mix(top, bottom, t) + (255,))
    return im.resize((size, size), Image.LANCZOS)


def ghost(size=32):
    s = 4
    n = size * s
    im = Image.new('RGBA', (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, n - 1, n - 1], fill=(255, 255, 255, 34))
    w = 2 * s
    d.rectangle([s, s, n - 1 - s, n - 1 - s], outline=(255, 255, 255, 150), width=w)
    return im.resize((size, size), Image.LANCZOS)


def icon(size=64):
    s = 4
    n = size * s
    im = Image.new('RGBA', (n, n), (0, 0, 0, 0))
    grad = Image.new('RGBA', (n, n))
    gd = ImageDraw.Draw(grad)
    top, bottom = (118, 92, 226), (70, 48, 170)
    for y in range(n):
        gd.line([(0, y), (n, y)], fill=mix(top, bottom, y / n) + (255,))
    mask = Image.new('L', (n, n), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, n - 1, n - 1], radius=13 * s, fill=255)
    im.paste(grad, (0, 0), mask)
    d = ImageDraw.Draw(im)
    c = 9 * s      # one block
    g = 1 * s      # the gap between blocks
    white = (255, 255, 255, 255)
    soft = (255, 255, 255, 150)

    def sq(col, row, fill):
        x0 = 9 * s + col * c
        y0 = 9 * s + row * c
        d.rounded_rectangle([x0 + g, y0 + g, x0 + c - g, y0 + c - g], radius=2 * s, fill=fill)
    # a T coming down
    sq(1, 0, white)
    sq(2, 0, white)
    sq(3, 0, white)
    sq(2, 1, white)
    # the stack below, with the slot the T fits into
    for col in (0, 1, 3, 4):
        sq(col, 3, soft)
    for col in (0, 1, 2, 4):
        sq(col, 4, soft)
    return im.resize((size, size), Image.LANCZOS)


def main():
    os.makedirs(ART, exist_ok=True)
    for i, color in enumerate(COLORS):
        block(color).save(os.path.join(ART, 'block_%d.png' % (i + 1)))
    ghost().save(os.path.join(ART, 'ghost.png'))
    icon().save(os.path.join(GAMES, 'art', 'ic_blocks.png'))
    print('art written to', ART)


if __name__ == '__main__':
    main()
