-- Block Drop versus: rooms, rounds, garbage between players, bots, KOs, lost messages.
dofile('glib.lua')
math.randomseed(tonumber(arg and arg[1]) or 11)
local Net = load('/x/blocks/net.lua')
local R = load('/x/blocks/rules.lua')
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
Check(B.at and B.at.role == 'play' and B.at.seat == 2, 'Bob seated 2')
Check(C.at and C.at.role == 'watch', 'Carol watching')
A:AddBot()
A:SetSetting('wins', 2); A:SetSetting('speed', 4); A:SetSetting('rise', 15); A:SetSetting('bot', 'normal')
NET.run(0.5, svcs)
Check(table.getn(B.at.seats) == 3 and B.at.set.speed == 4, 'Bob sees 3 seats and the settings')
Check(A:Start(), 'start')

-- the humans' fields are played by bots too (driven through the service's game)
local rng = load('/x/rng.lua').New(5)
local players = {}
local function Drive(svc, dt)
  local g = svc:Game()
  if not g then return end
  local d = players[svc]
  if not d or d.game ~= g then
    d = { game = g, bot = R.NewBot(g, 'normal', function() return rng:Next() end) }
    players[svc] = d
  end
  if svc:CanPlay() then d.bot:Update(dt) end
end

NET.drop = 0.05
local t, dt = 0, 1 / 30
local firstPieces = {}
local rounds, garbageIn, ends = {}, 0, {}
local maxBoardsSeen = 0
local phases = {}
while t < 900 do
  NET.clock = NET.clock + dt
  t = t + dt
  local due, rest = {}, {}
  for _, m in ipairs(NET.queue) do if m.at <= NET.clock then table.insert(due, m) else table.insert(rest, m) end end
  NET.queue = rest
  for _, m in ipairs(due) do svcs[m.to]:Receive(m.from, m.p) end
  for _, s in pairs(svcs) do Drive(s, dt); s:Frame(dt) end
  if math.floor(t * 10) ~= math.floor((t - dt) * 10) then for _, s in pairs(svcs) do s:Tick() end end
  for _, n in ipairs(names) do
    local s = svcs[n]
    local g = s:Game()
    if g and s.play and not firstPieces[n .. s.play.rd] then
      firstPieces[n .. s.play.rd] = g.pieces == 0 and g.cur and (g.cur.k .. ',' .. g.queue[1] .. ',' .. g.queue[2]) or '?'
    end
  end
  if C.view and C.view.boards then
    local nb = 0
    for k, v in pairs(C.view.boards) do nb = nb + 1 end
    if nb > maxBoardsSeen then maxBoardsSeen = nb end
  end
  local ph = A.host and A.host.M and A.host.M.phase
  if ph ~= phases[#phases] then table.insert(phases, ph) end
  if ph == 'over' then break end
end
for k = 1, 30 do
  NET.clock = NET.clock + dt; t = t + dt
  local due, rest = {}, {}
  for _, m in ipairs(NET.queue) do if m.at <= NET.clock then table.insert(due, m) else table.insert(rest, m) end end
  NET.queue = rest
  for _, m in ipairs(due) do svcs[m.to]:Receive(m.from, m.p) end
  for _, s in pairs(svcs) do s:Frame(dt) end
end
local M = A.host.M
print(string.format('  match over after %.0f s, %d rounds, phases %s', t, M.round, table.concat(phases, ' ')))
Check(M.phase == 'over' and M.winner ~= nil, 'the match ends with a winner')
Check(M.wins[M.winner] == 2, 'the winner has 2 wins')
for r = 1, M.round do
  local a, b = firstPieces['Alice' .. r], firstPieces['Bob' .. r]
  Check(a ~= nil and a == b, 'round ' .. r .. ': Alice and Bob get the same pieces (' .. tostring(a) .. ' / ' .. tostring(b) .. ')')
end
for _, s in ipairs({ B, C }) do
  Check(s.view and s.view.phase == 'over' and s.view.winner == M.winner, s:Me() .. ' sees the same winner')
end
Check(maxBoardsSeen == 3, 'Carol (watching) sees all three fields: ' .. maxBoardsSeen)
local sentTotal = 0
for i = 1, 3 do sentTotal = sentTotal + (M.sent[i] or 0) end
print('  garbage routed in the last round: ' .. sentTotal .. ', sent by seat: ' .. tostring(M.sent[1]) .. ',' .. tostring(M.sent[2]) .. ',' .. tostring(M.sent[3]))
Check(B.at and B.at.role == 'play' and not B.at.playing, 'Bob is back in the room after the match')

-- the garbage arrives in full, despite lost messages: a fresh round, Alice's field sends to Bob only
A:Start()
NET.drop = 0.3
local function Step(seconds)
  local stop = t + seconds
  while t < stop do
    NET.clock = NET.clock + dt; t = t + dt
    local due, rest = {}, {}
    for _, m in ipairs(NET.queue) do if m.at <= NET.clock then table.insert(due, m) else table.insert(rest, m) end end
    NET.queue = rest
    for _, m in ipairs(due) do svcs[m.to]:Receive(m.from, m.p) end
    for _, s in pairs(svcs) do s:Frame(dt) end
    if math.floor(t * 10) ~= math.floor((t - dt) * 10) then for _, s in pairs(svcs) do s:Tick() end end
  end
end
Step(4)
-- the bot is out at once, so Bob is the only target
A.host.M.out[3] = true
Check(A:CanPlay() and B:CanPlay(), 'both can play in the new round')
local bg = B:Game()
local before = bg.received
for i = 1, 6 do A:Game().attackOut = A:Game().attackOut + 2 end
Step(6)
Check(bg.received - before == 12, '12 rows of garbage reach Bob with 30 percent of messages lost: ' .. (bg.received - before))
-- Bob attacks back
before = A:Game().received
B:Game().attackOut = 5
Step(5)
Check(A:Game().received - before == 5, "Bob's 5 rows reach Alice: " .. (A:Game().received - before))
NET.drop = 0

-- Bob leaves the lobby mid-round: he is out, Alice wins the round
present.Bob = false
Step(6)
Check(A.host.M.out[2] == true, 'Bob is out after leaving')
Check(A.host.M.phase == 'roundover' or A.host.M.round > 1, 'the round ended: ' .. A.host.M.phase)

print(string.format('%d passed, %d failed, warnings %d', PASS, FAIL, WARNS or 0))
