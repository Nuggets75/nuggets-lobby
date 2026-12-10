# games/chess/openings.lua from the lichess chess-openings TSV files (CC0):
#   python3 chess_openings.py <folder with a.tsv ... e.tsv>   (needs python-chess)
import chess, chess.pgn, io, sys, glob
def key(board):
    f = board.fen().split(' ')
    return ' '.join(f[:3])
out = {}
for path in sorted(glob.glob(sys.argv[1] + '/*.tsv')):
    for line in open(path, encoding='utf-8').read().splitlines()[1:]:
        eco, name, pgn = line.split('\t')
        game = chess.pgn.read_game(io.StringIO(pgn))
        b = game.board()
        for mv in game.mainline_moves():
            b.push(mv)
        k = key(b)
        plies = len(list(game.mainline_moves()))
        if k not in out or plies < out[k][2]:
            out[k] = (eco, name, plies)
def q(s):
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'") + "'"
print('-- Opening names by position, from the lichess.org chess-openings list (CC0 1.0):')
print('-- https://github.com/lichess-org/chess-openings. Generated: the key is the first three')
print("-- fields of the position's FEN: pieces, side to move and castling rights (OpeningKey in")
print('-- view.lua). Text, not a number: FA\'s numbers are 32-bit floats.')
print('NAMES = {')
for k in sorted(out):
    eco, name, _ = out[k]
    print('    [%s] = %s,' % (q(k), q(eco + ' ' + name)))
print('}')
