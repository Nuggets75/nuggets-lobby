dofile('glib.lua')
local seed = tonumber(arg and arg[1]) or 1
math.randomseed(seed)
local Net = load('/x/bomber/net.lua')
local R = load('/x/bomber/rules.lua')
local names = { 'Host', 'P2', 'P3', 'P4', 'P5', 'P6', 'W1' }
local present = {}
for _, n in ipairs(names) do present[n] = true end
local function peersOf(me) local o = {} for _, n in ipairs(names) do if n ~= me and present[n] then table.insert(o, n) end end return o end
local svcs = {}
for _, n in ipairs(names) do svcs[n] = Net.NewService(NET.env(n, peersOf)) end
local H = svcs.Host
NET.drop, NET.delay, NET.jitter = 0.08, 0.04, 0.12
local function Frame(dt)
  NET.clock = NET.clock + dt
  local due, rest = {}, {}
  for _, m in ipairs(NET.queue) do if m.at <= NET.clock then table.insert(due, m) else table.insert(rest, m) end end
  NET.queue = rest
  table.sort(due, function(a, b) return a.at < b.at end)
  for _, m in ipairs(due) do if present[m.to] then svcs[m.to]:Receive(m.from, m.p) end end
  if H.host and H.host.M then H:HostFrame(H.host) end
  for n, s in pairs(svcs) do if present[n] and s ~= H then s:ClientFrame(dt) end end
  if math.floor(NET.clock * 10) ~= math.floor((NET.clock - dt) * 10) then
    for n, s in pairs(svcs) do if present[n] then s:Tick() end end
  end
end
local function RunFor(sec) local t = 0 while t < sec do Frame(1/30) t = t + 1/30 end end
RunFor(1)
H:OpenRoom()
RunFor(1.5)
-- everyone joins once they know the room (an announcement may have gone missing)
local waited = 0
while waited < 12 do
  local all = true
  for _, n in ipairs({ 'P2', 'P3', 'P4', 'P5', 'P6', 'W1' }) do if not svcs[n].rooms.Host then all = false end end
  if all then break end
  RunFor(0.5); waited = waited + 0.5
end
for i = 2, 6 do Check(svcs['P' .. i]:Join('Host', false), 'P' .. i .. ' joins') end
Check(svcs.W1:Join('Host', true), 'W1 watches')
RunFor(6)
H:AddBot(); H:AddBot()
H:SetSetting('time', 90); H:SetSetting('wins', 2); H:SetSetting('items', 'many')
RunFor(1)
local seated = 0
for i = 2, 6 do if svcs['P' .. i].at and svcs['P' .. i].at.role == 'play' then seated = seated + 1 end end
Check(seated == 5, 'five players seated: ' .. seated)
Check(H:Start(), 'start with 8 seats')
local maxDiff, worst = 0, ''
local t = 0
local inputs = {}
local leftAt, rejoined = nil, false
while t < 900 do
  Frame(1/30); t = t + 1/30
  local M = H.host and H.host.M
  if not M then break end
  -- random play for the humans
  for i = 1, 6 do
    local n = (i == 1) and 'Host' or ('P' .. i)
    local s = svcs[n]
    if present[n] then
      inputs[n] = (inputs[n] or 0) - 1/30
      if inputs[n] <= 0 then
        inputs[n] = 0.2 + math.random() * 0.6
        s:SetWant(math.random(0, 4))
        if math.random() < 0.35 then s:Drop(false) end
        if math.random() < 0.05 then s:Drop(true) end
      end
    end
  end
  -- P3 leaves the lobby at 40 s and comes back later as a watcher
  if t > 12 and not leftAt then leftAt = t; present.P3 = false end
  if leftAt and t > leftAt + 20 and not rejoined then
    rejoined = true; present.P3 = true
    svcs.P3 = Net.NewService(NET.env('P3', peersOf))
    svcs.P3:RequestRooms()
  end
  if rejoined and svcs.P3.rooms.Host and not svcs.P3.at then svcs.P3:Join('Host', false) end
  -- distance between each player's own copy and the host's
  if M.phase == 'play' then
    for i = 2, 6 do
      local n = 'P' .. i
      local s = svcs[n]
      local W = s.world
      local seat = s:MySeat()
      if present[n] and W and W.me and seat > 0 and M.players[seat] and M.players[seat].alive and W.me.alive then
        local P = M.players[seat]
        local d = math.abs(P.x - W.me.x) + math.abs(P.y - W.me.y)
        if d > maxDiff then maxDiff = d; worst = n .. ' at ' .. math.floor(t) end
      end
    end
  end
  if M.phase == 'over' then break end
end
RunFor(2)
local M = H.host.M
Check(M.phase == 'over', 'the match ends: ' .. M.phase .. ' after ' .. math.floor(t) .. ' s, ' .. M.round .. ' rounds')
Check(maxDiff < 2.5, 'players stay near their host position (worst ' .. string.format('%.2f', maxDiff) .. ' ' .. worst .. ')')
local p3 = nil
for k, P in ipairs(M.players) do if P.name == 'P3' then p3 = P end end
Check(p3 == nil or p3.left, 'P3 marked as left')
if not rejoined then present.P3 = true; svcs.P3 = Net.NewService(NET.env('P3', peersOf)); svcs.P3:RequestRooms(); rejoined = true end
local w = 0
while not svcs.P3.at and w < 15 do
  if svcs.P3.rooms.Host then svcs.P3:Join('Host', false) end
  RunFor(1); w = w + 1
end
for _, n in ipairs({ 'P2', 'P4', 'P5', 'P6', 'W1' }) do
  local W = svcs[n].world
  Check(W and W.phase == 'over' and W.winner == M.winner, n .. ' sees the end, winner ' .. tostring(W and W.winner))
end
Check(svcs.P3.at ~= nil, 'P3 is back in the room: ' .. tostring(svcs.P3.at and svcs.P3.at.role))
-- the host closes the room in the middle of the next match
H:Start()
RunFor(8)
H:CloseRoom()
RunFor(18)
for _, n in ipairs({ 'P2', 'P4', 'P5', 'P6', 'W1', 'P3' }) do
  Check(svcs[n].at == nil and svcs[n].world == nil, n .. ' leaves the closed room')
end
print(PASS .. ' passed, ' .. FAIL .. ' failed, warnings ' .. (WARNS or 0) .. ', messages ' .. NET.sent .. ' (' .. math.floor(NET.sent / NET.clock) .. ' a second)')
