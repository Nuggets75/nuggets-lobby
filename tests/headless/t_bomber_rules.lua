-- Blast Arena rules: pierce, trap bombs set off by a blast, the crate items.
dofile('glib.lua')
local R = load('/x/bomber/rules.lua')
local Rng = load('/x/rng.lua')
local pass, failc = 0, 0
local function Check(c, what) if c then pass = pass + 1 print('  ok    ' .. what) else failc = failc + 1 print('  FAIL  ' .. what) end end
local gen = Rng.New(42)
local function rand() return gen:Next() end
local function Fresh()
  local seats = { { name = 'A' }, { name = 'B' } }
  local M = R.NewMatch(seats, { wins = 3, time = 150, items = 'normal' }, rand)
  M:StartRound()
  while M.phase ~= 'play' do M:Step(1 / 30) end
  -- an empty arena with walls round it
  for y = 1, M.H do for x = 1, M.W do
    local i = (y - 1) * M.W + x
    if x == 1 or y == 1 or x == M.W or y == M.H then M.grid[i] = R.HARD else M.grid[i] = R.FLOOR end
  end end
  M.hidden, M.items, M.burn, M.flames, M.bombs, M.mines = {}, {}, {}, {}, {}, {}
  R.Place(M.players[1], 2, 2)
  R.Place(M.players[2], M.W - 1, M.H - 1)
  return M
end
local function I(M, x, y) return (y - 1) * M.W + x end
local function Run(M, s) for k = 1, math.floor(s * 30) do M:Step(1 / 30) end end

-- without pierce the first crate stops the blast
local M = Fresh()
M.grid[I(M, 4, 2)] = R.SOFT
M.grid[I(M, 5, 2)] = R.SOFT
M.players[1].fire = 4
R.Place(M.players[1], 3, 2)
M:Drop(1, 3, 2)
R.Place(M.players[1], 3, 4)
Run(M, R.FUSE + 0.1)
Check(M.burn[I(M, 4, 2)] ~= nil and M.grid[I(M, 5, 2)] == R.SOFT, 'a plain blast stops at the first crate')
-- with pierce it burns through both
M = Fresh()
M.grid[I(M, 4, 2)] = R.SOFT
M.grid[I(M, 5, 2)] = R.SOFT
M.players[1].fire = 4
M:Pickup(M.players[1], 'p')
Check(M.players[1].pierce == true, 'the pierce item gives pierce')
R.Place(M.players[1], 3, 2)
M:Drop(1, 3, 2)
R.Place(M.players[1], 3, 4)
Run(M, R.FUSE + 0.1)
Check(M.burn[I(M, 4, 2)] ~= nil and M.burn[I(M, 5, 2)] ~= nil, 'a pierce blast burns through both crates')
local snap = R.Snapshot(M, 1)
Check(string.find(snap.p, ',', 1, true) ~= nil, 'snapshot made')
-- a trap bomb in a blast goes off too (it had no range before)
M = Fresh()
M.players[2].traps = 1
R.Place(M.players[2], 6, 2)
M:Drop(2, 6, 2, true)
R.Place(M.players[2], M.W - 1, M.H - 1)
R.Place(M.players[1], 4, 2)
M.players[1].fire = 3
M:Drop(1, 4, 2)
R.Place(M.players[1], 4, 4)
local ok, err = pcall(Run, M, R.FUSE + 0.2)
Check(ok, 'a blast that reaches a trap bomb runs: ' .. tostring(err))
Check(table.getn(M.mines) == 0 and M.flames[I(M, 8, 2)] ~= nil, 'the trap bomb went off with its own blast')
-- a trap bomb going off sets off the next one (the list shrinks by two in one step)
M = Fresh()
M.players[2].traps = 2
R.Place(M.players[2], 6, 2)
M:Drop(2, 6, 2, true)
R.Place(M.players[2], 7, 2)
M:Drop(2, 7, 2, true)
R.Place(M.players[2], M.W - 1, M.H - 1)
Run(M, 1)
R.Place(M.players[1], 6, 2)
ok, err = pcall(Run, M, 0.5)
Check(ok, 'two trap bombs going off together run: ' .. tostring(err))
Check(table.getn(M.mines) == 0, 'both trap bombs went off')
-- sudden death: bombs fall from the sky, and the round ends even if nobody moves
M = Fresh()
R.Place(M.players[1], 6, 6)
R.Place(M.players[2], 9, 8)
M.timeLeft = 0.1
local sawFall, sawSky, t = false, false, 0
while M.phase == 'play' and t < 120 do
  M:Step(1 / 30)
  t = t + 1 / 30
  if table.getn(M.falls) > 0 then sawFall = true end
  for k = 1, table.getn(M.bombs) do if M.bombs[k].owner == 0 then sawSky = true end end
  if t > 3 and not sawFall then break end
end
print(string.format('  (players died by: %s, %s)', tostring(M.players[1].deathWhy), tostring(M.players[2].deathWhy)))
local snapF = R.Snapshot(M, 1)
Check(sawFall and sawSky, 'shadows, then bombs from the sky')
Check(M.phase ~= 'play', string.format('the round ends in sudden death after %.0f s', t))
-- the snapshot carries the shadows
M = Fresh()
M.timeLeft = 0.1
for k = 1, 40 do M:Step(1 / 30) end
Check(string.len(R.Snapshot(M, 1).fa or '') > 0, 'the snapshot carries where bombs will land')
-- the crate items: mostly power-ups
local counts, total = {}, 0
for k = 1, 200 do
  local map = R.GenerateMap(4, rand, 'normal')
  for _, c in pairs(map.hidden) do counts[c] = (counts[c] or 0) + 1 total = total + 1 end
end
-- the items scale with the players: about as many each with 8 players as with 2
local function PerPlayer(n)
  local items = 0
  for k = 1, 100 do
    local map = R.GenerateMap(n, rand, 'normal')
    for _ in pairs(map.hidden) do items = items + 1 end
  end
  return items / 100 / n
end
local p2, p4, p8 = PerPlayer(2), PerPlayer(4), PerPlayer(8)
Check(p4 > p2 * 0.85 and p8 > p2 * 0.8, string.format('items per player: %.1f (2), %.1f (4), %.1f (8)', p2, p4, p8))
local bad = (counts.t or 0) + (counts.x or 0)
Check(total > 0 and bad / total < 0.12, string.format('traps and skulls are rare: %.1f percent of %d items', 100 * bad / total, total))
Check((counts.p or 0) > 0, 'pierce shows up in crates')
print(string.format('%d passed, %d failed, warnings 0', pass, failc))
