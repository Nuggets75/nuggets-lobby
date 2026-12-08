dofile('glib.lua')
local R = load('/x/bomber/rules.lua')
local Rng = load('/x/rng.lua')
local gen = Rng.New(99)
local function rand() return gen:Next() end
for _, n in ipairs({ 2, 3, 4, 5, 6, 8 }) do
  local crates, items, maps = 0, 0, 300
  for k = 1, maps do
    local m = R.GenerateMap(n, rand, 'normal')
    for i = 1, m.W * m.H do if m.grid[i] == R.SOFT then crates = crates + 1 end end
    for _ in pairs(m.hidden) do items = items + 1 end
  end
  print(string.format('%d players: %.0f crates, %.1f items, %.1f items a player', n, crates / maps, items / maps, items / maps / n))
end
