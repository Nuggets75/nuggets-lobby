dofile('glib.lua')
local seed = tonumber(arg and arg[1]) or 1
math.randomseed(seed)
local Net = load('/x/battleship/net.lua')
local R = load('/x/battleship/rules.lua')
local present = { A = true, B = true }
local function peersOf(me) local o = {} for n in pairs(present) do if n ~= me and present[n] then table.insert(o, n) end end return o end
local svcs = { A = Net.NewService(NET.env('A', peersOf)), B = Net.NewService(NET.env('B', peersOf)) }
local A, B = svcs.A, svcs.B
NET.drop, NET.delay, NET.jitter = 0.1, 0.05, 0.15
-- rules
local f = R.RandomFleet(math.random)
Check(R.Complete(f), 'random fleet complete')
Check(R.ParseFleet(R.FleetText(f)) ~= nil, 'fleet text round trip')
local games = 0
for round = 1, 4 do
  A:Challenge('B')
  local w = 0
  while not B:Incoming()[1] and w < 40 do NET.run(0.25, svcs); w = w + 1 end
  local c = B:Incoming()[1]
  if c then B:Accept(c.gid) end
  local w2 = 0
  repeat NET.run(0.5, svcs); w2 = w2 + 1 until (A:Active() and B:Active() and A:Active().gid == B:Active().gid) or w2 > 20
  local GA, GB = A:Active(), B:Active()
  Check(GA and GB and GA.gid == GB.gid, 'game ' .. round .. ' on both')
  if not (GA and GB and GA.gid == GB.gid) then break end
  A:SetFleet(GA.gid, R.RandomFleet(math.random))
  NET.run(1, svcs)
  B:SetFleet(GB.gid, R.RandomFleet(math.random))
  local steps = 0
  while (GA.phase ~= 'over' or GB.phase ~= 'over') and steps < 4000 do
    steps = steps + 1
    for _, s in ipairs({ A, B }) do
      local G = s:Active()
      if G and s:MyTurn(G) then
        local shot = {}
        for _, m in ipairs(G.myShots) do shot[m.i] = true end
        local free = {}
        for i = 1, 100 do if not shot[i] then table.insert(free, i) end end
        s:Fire(G.gid, free[math.random(table.getn(free))])
      end
    end
    NET.run(0.1, svcs)
    if round == 3 and steps == 30 then A:Resign(GA.gid) end
  end
  NET.drop = 0
  NET.run(12, svcs)
  NET.drop = 0.1
  Check(GA.phase == 'over' and GB.phase == 'over', 'game ' .. round .. ' over on both')
  Check((GA.result == 'win') ~= (GB.result == 'win'), 'one winner: ' .. tostring(GA.result) .. ' ' .. tostring(GB.result))
  -- the winner's shots all arrive; the loser's last one may stay unanswered (the game ended)
  local winner, loser = GA, GB
  if GB.result == 'win' then winner, loser = GB, GA end
  Check(round == 3 or table.getn(winner.myShots) == table.getn(loser.theirShots) and math.abs(table.getn(loser.myShots) - table.getn(winner.theirShots)) <= 1,
        'shot counts agree ' .. table.getn(GA.myShots) .. '/' .. table.getn(GB.theirShots) .. ' ' .. table.getn(GB.myShots) .. '/' .. table.getn(GA.theirShots))
  -- every answer matches the real fleet
  local okAns = true
  for _, m in ipairs(GA.myShots) do
    local hit = R.ShipAt(GB.fleet, m.i) ~= nil
    if hit ~= m.hit then okAns = false end
  end
  Check(okAns, 'A saw true hits')
  Check(GA.oppFleet ~= nil and GB.oppFleet ~= nil, 'fleets revealed at the end')
  if round == 3 then Check(GA.why == 'resign' and GB.why == 'resign' and GB.result == 'win', 'resignation reaches B') end
  games = games + 1
end
-- against the computer
local C = Net.NewService(NET.env('C', function() return {} end))
C:PlayComputer()
local G = C:Active()
C:SetFleet(G.gid, R.RandomFleet(math.random))
local t = 0
while G.phase ~= 'over' and t < 2000 do
  NET.clock = NET.clock + 0.1; t = t + 1
  C:Tick()
  if C:MyTurn(G) then
    local shot = {}
    for _, m in ipairs(G.myShots) do shot[m.i] = true end
    local free = {}
    for i = 1, 100 do if not shot[i] then table.insert(free, i) end end
    C:Fire(G.gid, free[math.random(table.getn(free))])
  end
end
Check(G.phase == 'over', 'computer game ends: ' .. tostring(G.result) .. ' after ' .. table.getn(G.theirShots) .. ' computer shots')
-- the computer is good: random shooter loses mostly; measure average computer shots to win
local total, n = 0, 0
for k = 1, 30 do
  local bot = R.NewBot(math.random)
  local fleet = R.RandomFleet(math.random)
  local hits = {}
  local shots = 0
  while true do
    local i = R.BotNext(bot)
    local hit, sk, over = R.Answer(fleet, hits, i)
    local cells = nil
    if sk > 0 then for _, s in ipairs(fleet) do if s.k == sk then cells = R.Cells(s) end end end
    R.BotLearn(bot, i, hit, cells)
    shots = shots + 1
    if over or shots > 100 then break end
  end
  total = total + shots; n = n + 1
end
print('computer needs ' .. string.format('%.1f', total / n) .. ' shots on average')
print(PASS .. ' passed, ' .. FAIL .. ' failed, warnings ' .. (WARNS or 0))
