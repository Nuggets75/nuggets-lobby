# The chess pieces and board as PNGs (pieces: cburnett, GPL v2+, see games/chess/CREDITS.txt),
# rendered from chess_svg/ with Playwright.
import base64, os, sys
from playwright.sync_api import sync_playwright
HERE = os.path.dirname(os.path.realpath(__file__))
OUT = os.path.join(HERE, '..', '..', 'nuggets-lobby', 'games', 'chess', 'art') + os.sep
os.makedirs(OUT, exist_ok=True)
svgs = {}
for color in ('white', 'black'):
    for kind, letter in (('pawn','P'),('knight','N'),('bishop','B'),('rook','R'),('queen','Q'),('king','K')):
        data = open(os.path.join(HERE, 'chess_svg', '%s_%s.svg' % (color, kind)), 'rb').read()
        svgs[color[0] + letter] = 'data:image/svg+xml;base64,' + base64.b64encode(data).decode()
LIGHT, DARK = '#f0d9b5', '#b58863'

def page(html, w, h, path, pw):
    p = pw.new_page(viewport={'width': w, 'height': h}, device_scale_factor=1)
    p.set_content('<html><body style="margin:0;background:transparent">' + html + '</body></html>')
    p.wait_for_timeout(50)
    p.screenshot(path=path, omit_background=True, clip={'x': 0, 'y': 0, 'width': w, 'height': h})
    p.close()

def board(flip):
    cells = []
    for row in range(8):
        for col in range(8):
            file = col if not flip else 7 - col
            rank = 7 - row if not flip else row
            light = (file + rank) % 2 == 1
            bg = LIGHT if light else DARK
            fg = DARK if light else LIGHT
            inner = ''
            if col == 7:
                inner += '<span style="position:absolute;right:3px;top:1px">%d</span>' % (rank + 1)
            if row == 7:
                inner += '<span style="position:absolute;left:3px;bottom:0px">%s</span>' % 'abcdefgh'[file]
            cells.append('<div style="position:absolute;left:%dpx;top:%dpx;width:64px;height:64px;background:%s;color:%s;font:bold 11px DejaVu Sans,sans-serif">%s</div>' % (col*64, row*64, bg, fg, inner))
    return '<div style="position:relative;width:512px;height:512px">' + ''.join(cells) + '</div>'

with sync_playwright() as p:
    br = p.chromium.launch()
    ctx = br
    page(board(False), 512, 512, OUT + 'board_w.png', ctx)
    page(board(True), 512, 512, OUT + 'board_b.png', ctx)
    for key, url in svgs.items():
        for size, prefix in ((64, ''), (22, 's_'), (44, 'm_')):
            page('<img src="%s" style="width:%dpx;height:%dpx;display:block">' % (url, size, size), size, size, OUT + prefix + key + '.png', ctx)
    sq = 'width:64px;height:64px;'
    page('<div style="%sbackground:radial-gradient(rgba(20,85,30,0.5) 22%%, #208530 0, rgba(0,0,0,0.3) 0, rgba(0,0,0,0) 0)"></div>' % sq, 64, 64, OUT + 'dot.png', ctx)
    page('<div style="%sbackground:radial-gradient(transparent 0%%, transparent 80%%, rgba(20,85,0,0.3) 80%%)"></div>' % sq, 64, 64, OUT + 'ring.png', ctx)
    page('<div style="%sbackground:radial-gradient(rgba(20,30,85,0.5) 22%%, #203085 0, rgba(0,0,0,0.3) 0, rgba(0,0,0,0) 0)"></div>' % sq, 64, 64, OUT + 'pdot.png', ctx)
    page('<div style="%sbackground:radial-gradient(transparent 0%%, transparent 80%%, rgba(20,30,85,0.2) 80%%)"></div>' % sq, 64, 64, OUT + 'pring.png', ctx)
    page('<div style="%sbackground:radial-gradient(ellipse at center, rgba(255,0,0,1) 0%%, rgba(231,0,0,1) 25%%, rgba(169,0,0,0) 89%%, rgba(158,0,0,0) 100%%)"></div>' % sq, 64, 64, OUT + 'check.png', ctx)
    # promotion choice: a grey disc that lights up on hover (lichess)
    page('<div style="%sborder-radius:50%%;background:radial-gradient(circle,#fff 25%%,#999 100%%)"></div>' % sq, 64, 64, OUT + 'promo.png', ctx)
    page('<div style="%sborder-radius:50%%;background:radial-gradient(circle,#fff 30%%,#d59020 100%%)"></div>' % sq, 64, 64, OUT + 'promo_hi.png', ctx)
    # random colour: half a white king, half a black king
    page('<div style="position:relative;width:44px;height:44px"><img src="%s" style="position:absolute;width:44px;height:44px;clip-path:inset(0 50%% 0 0)"><img src="%s" style="position:absolute;width:44px;height:44px;clip-path:inset(0 0 0 50%%)"></div>' % (svgs['wK'], svgs['bK']), 44, 44, OUT + 'm_rK.png', ctx)
    br.close()
print(sorted(os.listdir(OUT)))
