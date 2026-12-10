dofile('glib.lua')
math.randomseed(11)
local Net = load('/x/bomber/net.lua')
local R = load('/x/bomber/rules.lua')
local names = { 'Alice', 'Bob', 'Carol' }
local present = { Alice = true, Bob = true, Carol = true }
local function peersOf(me) local o = {} for _, n in ipairs(names) do if n ~= me and present[n] then table.insert(o, n) end end return o end
local svcs = {}
for _, n in ipairs(names) do svcs[n] = Net.NewService(NET.env(n, peersOf)) end
local A, B, C = svcs.Alice, svcs.Bob, svcs.Carol
NET.run(1, svcs)
Check(A:OpenRoom(), 'Alice opens a room')
NET.run(1, svcs)
Check(B.rooms.Alice ~= nil and C.rooms.Alice ~= nil, 'others see the room')
Check(B:Join('Alice', false), 'Bob joins')
Check(C:Join('Alice', true), 'Carol watches')
NET.run(1, svcs)
Check(B.at and B.at.role == 'play' and B.at.seat == 2, 'Bob seated 2: ' .. tostring(B.at and B.at.seat))
Check(C.at and C.at.role == 'watch', 'Carol watching')
A:AddBot(); A:AddBot()
A:SetSetting('time', 90)
A:SetSetting('wins', 2)
NET.run(0.5, svcs)
Check(table.getn(B.at.seats) == 4, 'Bob sees 4 seats')
Check(A:Start(), 'start')
local stats = { bobBombs = 0, maxDiff = 0, frames = 0 }
NET.drop = 0.05
local t = 0
local wantTimer = 0
local lastPhase = nil
local phases = {}
while t < 600 do
  local dt = 1 / 30
  NET.clock = NET.clock + dt
  t = t + dt
  -- deliver
  local due, rest = {}, {}
  for _, m in ipairs(NET.queue) do if m.at <= NET.clock then table.insert(due, m) else table.insert(rest, m) end end
  NET.queue = rest
  for _, m in ipairs(due) do svcs[m.to]:Receive(m.from, m.p) end
  A:HostFrame(A.host)
  for _, s in pairs(svcs) do if s ~= A then s:ClientFrame(dt) end end
  if math.floor(t * 10) ~= math.floor((t - dt) * 10) then for _, s in pairs(svcs) do s:Tick() end end
  -- Alice and Bob wander and drop bombs
  wantTimer = wantTimer - dt
  if wantTimer <= 0 then
    wantTimer = 0.5
    A:SetWant(math.random(0, 4)); B:SetWant(math.random(0, 4))
    if math.random() < 0.3 then B:Drop(false); stats.bobBombs = stats.bobBombs + 1 end
    if math.random() < 0.2 then A:Drop(false) end
  end
  local M = A.host.M
  if M.phase ~= lastPhase then lastPhase = M.phase; table.insert(phases, M.phase .. M.round) end
  -- Bob's commander on the host and on Bob's copy
  local W = B.world
  if W and W.me and M.players[2].alive and M.phase == 'play' then
    local P = M.players[2]
    local d = math.abs(P.x - W.me.x) + math.abs(P.y - W.me.y)
    if d > stats.maxDiff then stats.maxDiff = d end
    if d > 1.5 then print(string.format("DIFF t=%.2f d=%.2f host %.2f,%.2f (%d,%d->%d,%d t%.2f mv %s) bob %.2f,%.2f (%d,%d->%d,%d t%.2f) wphase %s", t, d, P.x, P.y, P.fx, P.fy, P.tx, P.ty, P.t, tostring(P.moving), W.me.x, W.me.y, W.me.fx, W.me.fy, W.me.tx, W.me.ty, W.me.t, W.phase)) end
    stats.frames = stats.frames + 1
  end
  if M.phase == 'over' then break end
end
NET.drop = 0
NET.run(1, svcs)
local M = A.host.M
print('phases: ' .. table.concat(phases, ' '))
Check(M.phase == 'over', 'match over after ' .. math.floor(t) .. 's: ' .. M.phase)
Check(stats.maxDiff < 1.6, 'Bob on the host stays close to his own copy: ' .. stats.maxDiff)
Check(B.world and B.world.phase == 'over' and C.world and C.world.phase == 'over', 'Bob and Carol see the end')
Check(B.world.winner == M.winner and C.world.winner == M.winner, 'same winner ' .. tostring(M.winner))
local Wc = C.world
Check(Wc.W == M.W and Wc.grid and table.getn(Wc.grid) == M.W * M.H, 'Carol has the arena')
-- same map
local same = true
for i = 1, M.W * M.H do if (Wc.grid[i] or '?') ~= M.grid[i] then same = false end end
Check(same, 'Carol arena equals the host arena')
-- new match restarts; Bob leaves mid match
Check(A:Start(), 'second match')
NET.run(5, svcs, 1/30)
for i = 1, 30 do A:HostFrame(A.host); NET.run(1/30, svcs, 1/30) end
Check(B.world and B.world.round == 1 and B.world.mid == 2, 'Bob in match 2')
B:Leave()
NET.run(1, svcs)
for i = 1, 30 do A:HostFrame(A.host); NET.run(1/30, svcs, 1/30) end
Check(A.host.M.players[2].left, 'Bob left the match')
present.Carol = false
NET.run(6, svcs)
Check(A.host.watchers.Carol == nil, 'Carol gone from watchers')
A:CloseRoom()
NET.run(1, svcs)
Check(B.rooms.Alice == nil, 'room gone')
print(PASS .. ' passed, ' .. FAIL .. ' failed, warnings ' .. (WARNS or 0) .. ', messages ' .. NET.sent)
