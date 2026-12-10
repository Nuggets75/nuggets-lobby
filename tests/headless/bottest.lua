local G = '/home/claude/nuggets-lobby/nuggets-lobby/games/'
local mods = {}
function load(path)
  if mods[path] then return mods[path] end
  local f = assert(loadfile(G .. string.gsub(path, '^/x/', '')))
  local env = setmetatable({__moduleinfo = {name = path}, import = function(p) return load(p) end}, {__index=_G})
  setfenv(f, env); f(); mods[path] = env; return env
end
local R = load('/x/chess/rules.lua')
local B = load('/x/chess/bot.lua')
local function now() return os.clock() end
-- tactics: mate in 1, win queen
local tests = {
  {'6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1', 'd1d8'},  -- back rank mate
  {'r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR w KQkq - 0 1', 'f3f7'}, -- scholar
  {'4k3/8/8/3q4/8/8/3R4/3K4 w - - 0 1', 'd2d5'}, -- free queen
  {'k7/8/1K6/8/8/8/8/7R w - - 0 1', 'h1h8'},
}
for lvl = 3, 6 do
  for _, t in ipairs(tests) do
    local pos = R.FromFEN(t[1])
    local t0 = os.clock()
    local m, s = B.Think(pos, {level = lvl, now = now})
    print(lvl, R.MoveToUci(m), t[2], R.MoveToUci(m) == t[2] and 'ok' or 'MISS', s, B.LastNodes(), string.format('%.2fs', os.clock() - t0))
  end
end
-- self play level 2 vs level 5
math.randomseed(1)
for game = 1, 2 do
  local g = R.NewGame()
  local lv = {[0] = (game == 1) and 2 or 5, [8] = (game == 1) and 5 or 2}
  local res
  while true do
    local st = R.Status(g)
    if st then res = st break end
    if R.Ply(g) > 200 then res = {result='*', reason='long'} break end
    local m = B.Think(g.pos, {level = lv[g.pos.side], now = now})
    R.Play(g, m)
  end
  print('game', game, 'white L' .. lv[0], res.result, res.reason, R.Ply(g))
end
