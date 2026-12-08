dofile('glib.lua')
local R = load('/x/bomber/rules.lua')
-- the lobby's generator (rng.lua), seeded like in the lobby
local Rng = load('/x/rng.lua')
local gen = Rng.New(1)
local function Seed(s) gen = Rng.New(s) end
local function rand() return gen:Next() end
local counts, total = {}, 0
for k = 1, 300 do
  Seed(12345.678 * k * 1000 + math.random(1, 1000000))
  local map = R.GenerateMap(2, rand, 'normal')
  for i, c in pairs(map.hidden) do counts[c] = (counts[c] or 0) + 1; total = total + 1 end
end
for _, it in ipairs({'b','f','s','k','p','t','h','m','x'}) do
  print(it, counts[it] or 0, string.format('%.1f%%', 100 * (counts[it] or 0) / total))
end
-- picked up in bot matches
local picks, ptotal = {}, 0
Seed(987654321)
local seats = { { name = 'A', bot = 'normal' }, { name = 'B', bot = 'normal' }, { name = 'C', bot = 'normal' }, { name = 'D', bot = 'normal' } }
local M = R.NewMatch(seats, { wins = 3, time = 150, items = 'normal' }, rand)
M:StartRound()
local t = 0
while M.phase ~= 'over' and t < 3600 do
  M:Step(1 / 30); t = t + 1 / 30
  for _, e in ipairs(M.events) do
    if string.sub(e, 1, 1) == 'P' then local it = string.sub(e, -1); picks[it] = (picks[it] or 0) + 1; ptotal = ptotal + 1 end
  end
  M.events = {}
end
print('picked', ptotal)
for _, it in ipairs({'b','f','s','k','t','h','m','x'}) do print(' ', it, picks[it] or 0) end
