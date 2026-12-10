dofile('bottest_lib.lua')
local R = load('/x/chess/rules.lua')
local B = load('/x/chess/bot.lua')
for _, fen in ipairs({R.START, 'r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP2BPPP/R2QKB1R w KQ - 0 8', '8/5pk1/6p1/8/3R4/6P1/5PK1/3r4 w - - 0 40'}) do
  for lvl = 5, 6 do
  local pos = R.FromFEN(fen)
  local t0 = os.clock()
  local m, s = B.Think(pos, {level = lvl, now = os.clock})
  print(lvl, R.MoveToUci(m), s, B.LastNodes(), string.format('%.2fs', os.clock()-t0))
  end
end
