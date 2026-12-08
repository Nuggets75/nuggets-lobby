local f = assert(loadfile('/home/claude/nuggets-lobby/nuggets-lobby/games/chess/rules.lua'))
R = setmetatable({}, {__index=_G}); setfenv(f, R); f()
local tests = {
 {R.START, {20, 400, 8902, 197281}},
 {'r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1', {48, 2039, 97862}},
 {'8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1', {14, 191, 2812, 43238}},
 {'r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1', {6, 264, 9467}},
 {'rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8', {44, 1486, 62379}},
 {'r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10', {46, 2079, 89890}},
}
local t0 = os.clock()
local nodes = 0
for _, t in ipairs(tests) do
  local pos = assert(R.FromFEN(t[1]))
  assert(R.ToFEN(pos) == t[1], 'fen roundtrip '..R.ToFEN(pos))
  for d, want in ipairs(t[2]) do
    local got = R.Perft(pos, d)
    nodes = nodes + got
    print(d, got, want, got == want and 'ok' or 'FAIL')
  end
end
print('time', os.clock() - t0, 'nps', nodes / (os.clock() - t0))
local g = R.NewGame()
for _, u in ipairs({'e2e4','e7e5','g1f3','b8c6','f1b5','a7a6','b5c6','d7c6','e1g1','f7f6','d2d4','e5d4','f3d4','c6c5','d4e6','c8e6','d1d8','e8d8'}) do assert(R.Play(g,u), u) end
print(table.concat(g.san, ' '))
print(R.Pgn(g, {{'White','A'},{'Black','B'}}, '*'))
-- scholar's mate
g = R.FromMoves({'e2e4','e7e5','f1c4','b8c6','d1h5','g8f6','h5f7'})
print(g.san[7], R.Status(g).result, R.Status(g).reason)
-- stalemate
g = R.NewGame('7k/5Q2/6K1/8/8/8/8/8 b - - 0 1'); print(R.Status(g).reason)
g = R.NewGame('8/8/8/8/8/8/k7/2K1N3 w - - 0 1'); print(R.Status(g).reason)
-- repetition
g = R.FromMoves({'g1f3','g8f6','f3g1','f6g8','g1f3','g8f6','f3g1','f6g8'}); print(R.Status(g) and R.Status(g).reason)
-- promotion SAN and disambiguation
g = R.NewGame('1k6/4P3/8/8/8/8/8/R3K2R w KQ - 0 1'); R.Play(g,'e7e8q'); print(g.san[1])
g = R.NewGame('k7/8/8/8/8/8/8/R3K2R w KQ - 0 1'); R.Play(g,'a1d1'); print(g.san[1]); R.Undo(g); R.Play(g,'e1c1'); print(g.san[1])
g = R.NewGame('k7/8/8/3N1N2/8/8/8/4K3 w - - 0 1'); R.Play(g,'d5e7'); print(g.san[1])
