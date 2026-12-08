dofile(FA_HARNESS .. '/uilib_head.lua')
local function View(P) return P.G.import('/nuggetslobby/battleship/view.lua') end
local function Svc(P) return P.G.import('/nuggetslobby/battleship/net.lua').Get() end
local function Win(P) return ModLocal(View(P), 'win') end
local R = A.G.import('/nuggetslobby/battleship/rules.lua')
local function SeaXY(P, sea, i)
    local w = Win(P)
    local s = (sea == 'mine') and w.mySea or w.theirSea
    local x, y = R.XY(i)
    local c = (s.Right() - s.Left()) / 10
    return math.floor(s.Left() + (x - 0.5) * c), math.floor(s.Top() + (y - 0.5) * c)
end
local function ClickSea(P, sea, i, right)
    local x, y = SeaXY(P, sea, i)
    if right then
        local by, first = FA_Mouse(P.G, x, y)
        return
    end
    return Click(P, x, y)
end

Run(1)
Hub(A).OpenTab('battleship')
Run(1)
local hs = HubState(A)
local p = hs.views[hs.tabIndex.battleship]
Dump(A, 'ships-hub')
Check(hs.playerRows[1] == 'Bob', 'Bob in the list: ' .. tostring(hs.playerRows[1]))
ClickCtrl(A, p.challenge)
Run(1)
Check(Svc(A).outgoing ~= nil, 'challenge out')
local cw = ModLocal(View(B), 'challengeWin')
Check(cw ~= nil, 'Bob has the challenge window')
Dump(B, 'ships-challenge')
local accept = nil
for _, c in ipairs(B.G.FA_CONTROLS) do
    if not rawget(c, '_destroyed') and c.label and c.label._fc and c.label._fc.text == 'ACCEPT' and not c._fc.hidden then accept = c end
end
ClickCtrl(B, accept)
Run(1)
Check(Win(A) ~= nil and Win(B) ~= nil, 'both windows open')
-- Alice places by hand: carrier at A1 across, then the rest at random
local wa = Win(A)
ClickSea(A, 'mine', R.Index(1, 1))
Run(0.2)
Check(table.getn(wa.draft) == 1 and wa.draft[1].k == 1, 'carrier placed by click')
-- hover a ghost for the next ship
FA_Mouse(A.G, SeaXY(A, 'mine', R.Index(3, 4)))
local x, y = SeaXY(A, 'mine', R.Index(3, 4))
local hitc = nil
Dump(A, 'ships-place')
local rnd = nil
for _, c in ipairs(A.G.FA_CONTROLS) do
    if not rawget(c, '_destroyed') and c.label and c.label._fc and c.label._fc.text == 'RANDOM' and not c._fc.hidden then rnd = c end
end
ClickCtrl(A, rnd)
Run(0.2)
Check(table.getn(wa.draft) == 5, 'random fleet')
ClickCtrl(A, wa.ready)
local wb = Win(B)
for _, c in ipairs(B.G.FA_CONTROLS) do
    if not rawget(c, '_destroyed') and c.label and c.label._fc and c.label._fc.text == 'RANDOM' and not c._fc.hidden then rnd = c end
end
ClickCtrl(B, rnd)
ClickCtrl(B, wb.ready)
Run(1)
local GA, GB = Svc(A):Active(), Svc(B):Active()
Check(GA.phase == 'battle' and GB.phase == 'battle', 'battle on')
-- fire until a ship sinks, by clicking the enemy sea; aim at Bob's real ships to sink one
local target = R.Cells(GB.fleet[5])   -- destroyer
local sunkShown = false
local guard = 0
local next = 1
while GA.phase == 'battle' and guard < 400 do
    guard = guard + 1
    local G = (Svc(A):MyTurn(GA) and 'A') or (Svc(B):MyTurn(GB) and 'B')
    if G == 'A' then
        local i = target[next]
        if not i then
            local shot = {}
            for _, m in ipairs(GA.myShots) do shot[m.i] = true end
            for k = 1, 100 do if not shot[k] then i = k break end end
        end
        next = next + 1
        ClickSea(A, 'theirs', i)
    elseif G == 'B' then
        local shot = {}
        for _, m in ipairs(GB.myShots) do shot[m.i] = true end
        local free = {}
        for k = 1, 100 do if not shot[k] then table.insert(free, k) end end
        ClickSea(B, 'theirs', free[math.random(table.getn(free))])
    end
    Run(0.3)
    if GA.sunkTheirs[5] and not sunkShown then
        sunkShown = true
        Dump(A, 'ships-sunk')
        Dump(B, 'ships-sunk-b')
    end
end
Check(sunkShown, 'a ship sank and showed')
Check(GA.phase == 'over' and GB.phase == 'over', 'game over')
Run(1)
Dump(A, 'ships-over')
Dump(B, 'ships-over-b')
-- against the computer from the hub
ClickCtrl(Cc, nil or (function() Hub(Cc).OpenTab('battleship') Run(1) local h = HubState(Cc) return h.views[h.tabIndex.battleship].computer end)())
Run(1)
Check(Win(Cc) ~= nil and Svc(Cc):Active().role == 'bot', 'Carol plays the computer')
local wc = Win(Cc)
for _, c in ipairs(Cc.G.FA_CONTROLS) do
    if not rawget(c, '_destroyed') and c.label and c.label._fc and c.label._fc.text == 'RANDOM' and not c._fc.hidden then rnd = c end
end
ClickCtrl(Cc, rnd)
ClickCtrl(Cc, wc.ready)
Run(3)
Dump(Cc, 'ships-bot')
for _, P in ipairs({ A, B, Cc }) do
    for _, l in ipairs(Errors(P)) do print('  ' .. P.name .. ' ' .. string.sub(l, 1, 300)) end
    Check(table.getn(Errors(P)) == 0, P.name .. ' has no warnings')
end
Check(table.getn(FA_THREAD_ERRORS) == 0, 'no thread errors')
Done()
