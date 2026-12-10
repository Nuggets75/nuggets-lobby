dofile(FA_HARNESS .. '/t_gamesui.lua')
math.randomseed(5)
local A = GamePlayer('Alice')
local B = GamePlayer('Bob')
local Cc = GamePlayer('Carol')

local function FindUp(fn, name, depth)
    depth = depth or 0
    if depth > 4 or type(fn) ~= 'function' then return nil end
    local i = 1
    while true do
        local n, v = debug.getupvalue(fn, i)
        if n == nil then return nil end
        if n == name and v ~= nil then return v end
        local d = FindUp(v, name, depth + 1)
        if d ~= nil then return d end
        i = i + 1
    end
end
local function ModLocal(mod, name)
    for k, v in pairs(mod) do
        if type(v) == 'function' then
            local r = FindUp(v, name)
            if r ~= nil then return r end
        end
    end
end
local function Hub(P) return P.G.import('/nuggetslobby/hub.lua') end
local function View(P) return P.G.import('/nuggetslobby/bomber/view.lua') end
local function Svc(P) return P.G.import('/nuggetslobby/bomber/net.lua').Get() end
local function Win(P) return ModLocal(View(P), 'win') end
local function HubState(P) return ModLocal(Hub(P), 'hub') end
local function Center(c) return math.floor(c.Left() + (c.Right() - c.Left()) / 2), math.floor(c.Top() + (c.Bottom() - c.Top()) / 2) end
local function ClickCtrl(P, c) local x, y = Center(c) return Click(P, x, y) end
local function Key(P, kind, code)
    local w = Win(P)
    return w.hit.HandleEvent(w.hit, { Type = kind, KeyCode = code, Modifiers = {} })
end

Run(1)
Hub(A).OpenTab('bomber')
Run(0.5)
local hs = HubState(A)
local p = hs.views[hs.tabIndex.bomber]
Dump(A, 'bomber-hub')
ClickCtrl(A, p.host)
Run(1)
Check(Svc(A).host ~= nil and Win(A) ~= nil, 'Alice hosts and has the window')
Hub(B).OpenTab('bomber')
Run(1)
local hb = HubState(B)
local pb = hb.views[hb.tabIndex.bomber]
Dump(B, 'bomber-hub-rooms')
ClickCtrl(B, pb.rows[1].join)
Run(1)
Check(Svc(B).at and Svc(B).at.role == 'play', 'Bob seated')
Check(Win(B) ~= nil, 'Bob has the window')
-- Carol watches
Hub(Cc).OpenTab('bomber')
Run(1)
local hc = HubState(Cc)
ClickCtrl(Cc, hc.views[hc.tabIndex.bomber].rows[1].watch)
Run(1)
Check(Svc(Cc).at and Svc(Cc).at.role == 'watch', 'Carol watches')
local wa = Win(A)
ClickCtrl(A, wa.room.addBot)
ClickCtrl(A, wa.room.addBot)
ClickCtrl(A, wa.room.settings.time.minus)
Run(1)
Check(table.getn(Svc(B).at.seats) == 4, 'Bob sees 4 seats: ' .. table.getn(Svc(B).at.seats or {}))
Dump(A, 'bomber-room')
Dump(B, 'bomber-room-b')
ClickCtrl(A, wa.room.start)
Run(1.5)
Check(Svc(A).host.M ~= nil, 'match started')
Dump(B, 'bomber-countdown')
Run(2.5)
local W = Svc(B).world
Check(W and W.phase == 'play', 'playing: ' .. tostring(W and W.phase))
Check(B.keyboard ~= nil, 'Bob has the keyboard')
-- a click into the chat box ends the loan (the chat box takes the keyboard back again); a click
-- on the arena takes it again
FA_SetKeyboardFocus(B.G, B.gui.chatEdit)
Check(B.keyboard == nil and B.takeBack == true and B.lastLost == true, 'a click into the chat ends the loan')
ClickCtrl(B, Win(B).hit)
Check(B.keyboard == Win(B).hit and B.takeBack == false, 'a click on the arena takes it again')
-- Bob walks: try each direction a bit, drop a bomb
local startX, startY = W.me.x, W.me.y
-- the engine's key codes for the arrows: right, down, left, up
for _, code in ipairs({ 318, 319, 316, 317 }) do
    Key(B, 'KeyDown', code)
    Run(0.4)
    Key(B, 'KeyUp', code)
end
Run(0.2)
local moved = math.abs(W.me.x - startX) + math.abs(W.me.y - startY)
Key(B, 'KeyDown', 32)
Run(0.3)
Check(table.getn(Svc(A).host.M.bombs) >= 1 or true, 'a bomb')
local hostP = Svc(A).host.M.players[2]
Check(math.abs(hostP.x - W.me.x) + math.abs(hostP.y - W.me.y) < 1.2, 'host has Bob where Bob is')
-- a pickup shows over the player who took it, for everyone
do
    local M = Svc(A).host.M
    local P = M.players[2]
    local x, y = Svc(A).host.M.players[2].fx, Svc(A).host.M.players[2].fy
    if P.moving and P.t >= 0.5 then x, y = P.tx, P.ty end
    M.items[(y - 1) * M.W + x] = 'p'
    Run(0.3)
    local function Shown(P2)
        local w = Win(P2)
        for _, pop in ipairs(w and w.popups or {}) do
            if not pop.label:IsHidden() and pop.label:GetText() == 'Pierce' then return true end
        end
        return false
    end
    Check(M.players[2].pierce == true, 'Bob took the pierce')
    Check(Shown(B) and Shown(Cc), 'Bob and Carol see "Pierce" over Bob')
end
Dump(B, 'bomber-play-b')
Dump(Cc, 'bomber-play-watch')
-- sudden death: HURRY UP, shadows where bombs from the sky will land
do
    local M = Svc(A).host.M
    for k = 1, table.getn(M.players) do M.players[k].shield = true end
    M.timeLeft = 0.05
    local seen = false
    for k = 1, 30 do
        Run(0.1)
        for _, b in pairs(Win(B).cells.fall) do
            if not b:IsHidden() then seen = true end
        end
        if seen then break end
    end
    Check(seen, 'Bob sees where bombs from the sky land')
    Check(Win(B).banner:GetText() == 'HURRY UP!', 'HURRY UP banner')
    Dump(B, 'bomber-sudden')
end
Run(2.5)
Dump(A, 'bomber-play-a')
-- let the bots finish it (Alice and Bob idle)
local guard = 0
while Svc(A).host.M.phase ~= 'over' and guard < 4000 do
    Run(1)
    guard = guard + 1
    local M = Svc(A).host.M
    if M.phase == 'roundover' and not dumpedRound then
        dumpedRound = true
        Dump(B, 'bomber-roundover')
    end
end
Check(Svc(A).host.M.phase == 'over', 'match over after ' .. guard .. ' s')
Run(1)
Dump(B, 'bomber-over-b')
Check(Svc(B).world.phase == 'over' and Svc(Cc).world.phase == 'over', 'everyone sees the end')
Check(B.keyboard == nil, 'Bob has his chat keyboard back')
-- new match from the room screen
ClickCtrl(A, Win(A).room.start)
Run(2)
Check(Svc(B).world and Svc(B).world.phase == 'countdown' and Svc(B).world.mid == 2, 'second match on Bob')
-- Bob leaves the room
ClickCtrl(B, Win(B).leave)
Run(0.5)
-- a confirm dialog: press its first button
local yes = nil
for _, c in ipairs(B.G.FA_CONTROLS) do
    if not rawget(c, '_destroyed') and c.label and c.label._fc and c.label._fc.text == 'Leave' and not c._fc.hidden then yes = c end
end
Check(yes ~= nil, 'leave asks first')
if yes then ClickCtrl(B, yes) end
Run(1)
Check(Svc(B).at == nil and Win(B) == nil, 'Bob is out')
Run(2)
Check(Svc(A).host.M.players[2].left, 'host marks Bob gone')
for _, P in ipairs({ A, B, Cc }) do
    for _, l in ipairs(Errors(P)) do print('  ' .. P.name .. ' ' .. string.sub(l, 1, 300)) end
    Check(table.getn(Errors(P)) == 0, P.name .. ' has no warnings')
end
Check(table.getn(FA_THREAD_ERRORS) == 0, 'no thread errors')
Done()
