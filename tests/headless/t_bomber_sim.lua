dofile('glib.lua')
local R = load('/x/bomber/rules.lua')
local seed = tonumber(arg and arg[1]) or 1
math.randomseed(seed)
local function rand() return math.random() end
local totals = { rounds = 0, self = 0, other = 0, wall = 0, draws = 0, time = 0, matches = 0, layouts = {} }
for _, cfg in ipairs({ { 2, 'normal' }, { 4, 'normal' }, { 4, 'easy' }, { 4, 'hard' }, { 8, 'normal' }, { 6, 'hard' } }) do
  local n, lvl = cfg[1], cfg[2]
  local seats = {}
  for i = 1, n do seats[i] = { name = 'Bot' .. i, bot = lvl } end
  local M = R.NewMatch(seats, { wins = 3, time = 120, items = 'normal' }, rand)
  M:StartRound()
  local t = 0
  local roundStart = 0
  local lastRound = M.round
  while M.phase ~= 'over' and t < 3600 do
    M:Step(1 / 30)
    t = t + 1 / 30
    M.events = {}
    if M.round ~= lastRound then lastRound = M.round end
    if M.phase == 'roundover' and not M.counted then
      M.counted = true
      totals.rounds = totals.rounds + 1
      totals.layouts[M.layout] = (totals.layouts[M.layout] or 0) + 1
      if M.roundWinner == 0 then totals.draws = totals.draws + 1 end
      for _, P in ipairs(M.players) do
        if P.deathWhy == 'flame' then
          if P.killedBy == P.seat then totals.self = totals.self + 1 else totals.other = totals.other + 1 end
        elseif P.deathWhy == 'wall' then totals.wall = totals.wall + 1 end
      end
      totals.time = totals.time + (M.clock - roundStart)
      roundStart = M.clock
    elseif M.phase ~= 'roundover' then M.counted = false end
  end
  totals.matches = totals.matches + 1
  local wins = {}
  for _, P in ipairs(M.players) do table.insert(wins, tostring(P.wins)) end
  print(string.format('%d %s bots: %s after %.0fs game time, rounds %d, winner %s', n, lvl, M.phase, t, M.round, tostring(M.winner)) .. '  wins ' .. table.concat(wins, ' '))
end
print(string.format('rounds %d, draws %d, deaths: own bomb %d, other bomb %d, sudden-death wall %d; avg round %.0fs', totals.rounds, totals.draws, totals.self, totals.other, totals.wall, totals.time / totals.rounds))
for k, v in pairs(totals.layouts) do io.write(k .. '=' .. v .. ' ') end print()
print('warnings', WARNS or 0)
