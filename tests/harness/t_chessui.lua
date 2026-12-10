dofile(FA_HARNESS .. '/t_gamesui.lua')
math.randomseed(3)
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
local function View(P) return P.G.import('/nuggetslobby/chess/view.lua') end
local function Svc(P) return P.G.import('/nuggetslobby/chess/net.lua').Get() end
local function Win(P) return ModLocal(View(P), 'win') end
local function HubState(P) return ModLocal(Hub(P), 'hub') end
local function Center(c) return math.floor(c.Left() + (c.Right() - c.Left()) / 2), math.floor(c.Top() + (c.Bottom() - c.Top()) / 2) end
local function ClickCtrl(P, c) local x, y = Center(c) return Click(P, x, y) end
local Rules = A.G.import('/nuggetslobby/chess/rules.lua')
-- screen point of a square on P's board
local function SqXY(P, name)
    local w = Win(P)
    local f = string.byte(name, 1) - 96
    local r = tonumber(string.sub(name, 2, 2))
    local col, row
    if w.flipped then col, row = 8 - f, r - 1 else col, row = f - 1, 8 - r end
    local s = (w.board.Right() - w.board.Left()) / 8
    return math.floor(w.board.Left() + col * s + s / 2), math.floor(w.board.Top() + row * s + s / 2)
end
local function ClickSq(P, name) local x, y = SqXY(P, name) return Click(P, x, y) end
local function DragSq(P, from, to)
    local x, y = SqXY(P, from)
    FA_Mouse(P.G, x, y)
    local x2, y2 = SqXY(P, to)
    return DragTo(P, x2, y2)
end

Run(1)
Hub(A).OpenTab('chess')
Run(0.5)
local hs = HubState(A)
Check(hs ~= nil, 'hub open')
local p = hs.views[hs.tabIndex.chess]
Dump(A, 'chess-hub')
-- pick Bob, white, 3+2
ClickCtrl(A, p.opponent.plus)
Run(0.2)
Check(hs.chessOpponent == 'Bob', 'opponent Bob: ' .. tostring(hs.chessOpponent))
ClickCtrl(A, p.colors[1])
ClickCtrl(A, p.presets[4])
Run(0.2)
Check(Svc(A):Settings().preset == 4 and Svc(A):Settings().color == 'w', 'settings picked')
Dump(A, 'chess-hub2')
ClickCtrl(A, p.play)
Run(0.5)
Check(Svc(A).outgoing ~= nil, 'challenge out')
Dump(A, 'chess-hub3')
local inc = Svc(B):Incoming()
Check(table.getn(inc) == 1, 'Bob got it')
Dump(B, 'chess-challenge')
local cw = ModLocal(View(B), 'challengeWin')
Check(cw ~= nil, 'challenge window open on Bob')
-- the ACCEPT button: find by label
local accept = nil
for _, c in ipairs(B.G.FA_CONTROLS) do
    if not rawget(c, '_destroyed') and c.label and c.label._fc and c.label._fc.text == 'ACCEPT' and not c._fc.hidden then accept = c end
end
Check(accept ~= nil, 'accept button')
ClickCtrl(B, accept)
Run(1)
Check(Win(A) ~= nil and Win(B) ~= nil, 'both chess windows open')
Dump(A, 'chess-start-a')
-- Alice plays e2-e4 by clicks, Bob e7-e5 by drag
ClickSq(A, 'e2')
Run(0.1)
Check(Win(A).selected ~= nil, 'e2 selected')
Dump(A, 'chess-select')
ClickSq(A, 'e4')
Run(0.5)
local GA = Svc(A):Active()
Check(Rules.Ply(GA.g) == 1, 'e4 played: ' .. Rules.Ply(GA.g))
Check(DragSq(B, 'e7', 'e5'), 'drag posted')
Run(0.5)
Check(Rules.Ply(GA.g) == 2, 'e5 arrived: ' .. Rules.Ply(GA.g))
-- a few more moves
local line = { 'g1f3', 'b8c6', 'f1c4', 'g8f6', 'f3g5', 'd7d5', 'e4d5', 'f6d5', 'g5f7' }
for i, u in ipairs(line) do
    local P = (i % 2 == 1) and A or B
    ClickSq(P, string.sub(u, 1, 2))
    ClickSq(P, string.sub(u, 3, 4))
    Run(0.4)
end
Check(Rules.Ply(GA.g) == 11, 'line played: ' .. Rules.Ply(GA.g))
Run(5)
Dump(A, 'chess-mid-a')
Dump(B, 'chess-mid-b')
-- Carol watches
Hub(Cc).OpenTab('chess')
Run(0.5)
local hc = HubState(Cc)
local pc = hc.views[hc.tabIndex.chess]
ClickCtrl(Cc, pc.tabWatch)
Run(1)
Dump(Cc, 'chess-watchlist')
ClickCtrl(Cc, pc.rows[1].button)
Run(1)
Check(Win(Cc) ~= nil and Rules.Ply(Svc(Cc):Active().g) == 11, 'Carol watches at ply 11')
Dump(Cc, 'chess-watch')
-- review: Alice clicks move 3
local wa = Win(A)
ClickCtrl(A, wa.moveRows[2].cells[1])
Run(0.3)
Check(wa.viewPly == 3, 'review ply 3: ' .. tostring(wa.viewPly))
Dump(A, 'chess-review')
ClickCtrl(A, wa.nav[4])
Run(0.3)
Check(wa.viewPly == nil, 'back to live')
-- Bob offers a draw; Alice sees the prompt
Svc(B):OfferDraw(Svc(B):Active().gid)
Run(0.5)
Dump(A, 'chess-drawoffer')
ClickCtrl(A, wa.promptNo)
Run(0.5)
Check(Svc(B):Active().drawOffer == nil, 'draw declined via button')
-- Bob resigns
Svc(B):Resign(Svc(B):Active().gid)
Run(0.5)
Dump(A, 'chess-over')
Check(Svc(A):Active().result == '1-0', 'resigned')
-- copy pgn
ClickCtrl(A, wa.actions[3])
Run(0.2)
Check(A.clipboard and string.find(A.clipboard, '1. e4 e5'), 'pgn copied')
-- computer game on Carol, then promotion on Alice vs computer? use Alice vs Bob new game
Svc(Cc):Close(Svc(Cc):Active().gid)
View(Cc).CloseWindow()
Svc(Cc):PlayComputer(3, 300, 3, 'b')
View(Cc).Open(Cc.G.import('/nuggetslobby/minigames.lua').Layer(), Svc(Cc))
Run(2)
Check(Rules.Ply(Svc(Cc):Active().g) == 1, 'computer opened as white')
Dump(Cc, 'chess-bot')
-- promotion picker: rematch Alice/Bob (Bob white now)
ClickCtrl(A, wa.actions[1])
Run(0.5)
Dump(B, 'chess-rematch')
local wb = Win(B)
ClickCtrl(B, wb.promptYes)
Run(1)
local N = Svc(A):Active()
Check(N and N.white == 'Bob' and not N.result, 'rematch started')
wa = Win(A)
Check(wa.flipped == true, 'Alice board flipped (black)')
local moves = { 'h2h4', 'g7g5', 'h4g5', 'h7h6', 'g5h6', 'f8g7', 'h6g7', 'b7b6' }
for i, u in ipairs(moves) do
    local P = (i % 2 == 1) and B or A
    ClickSq(P, string.sub(u, 1, 2))
    ClickSq(P, string.sub(u, 3, 4))
    Run(0.4)
end
Check(Rules.Ply(N.g) == 8, 'before promotion: ' .. Rules.Ply(N.g))
DragSq(B, 'g7', 'h8')
Run(0.2)
wb = Win(B)
Check(wb.promo ~= nil, 'promotion picker open')
Dump(B, 'chess-promo')
ClickCtrl(B, wb.pickerItems[2].bg)
Run(0.5)
Check(N.g.san[9] == 'gxh8=N', 'knight promotion: ' .. tostring(N.g.san[9]))
-- premove: Alice (black) premoves while it is Bob's... it is Alice's turn now; Alice moves, then premoves
ClickSq(A, 'c8'); ClickSq(A, 'b7')
Run(0.4)
print('PLY', Rules.Ply(N.g), N.g.uci[10]); ClickSq(A, 'b7'); local w=Win(A); local n=0 for k in pairs(w.dests or {}) do n=n+1 end print('SEL', w.selected, n, w.destsPremove, w.dests and w.dests[Rules.ParseSquare('g2')]); ClickSq(A, 'g2')
Run(0.1)
Check(wa.premove ~= nil, 'premove set')
Dump(A, 'chess-premove')
ClickSq(B, 'h8'); ClickSq(B, 'g6')
Run(0.5)
Check(N.g.uci[12] == 'b7g2', 'premove played: ' .. tostring(N.g.uci[12]))
for _, P in ipairs({ A, B, Cc }) do
    for _, l in ipairs(Errors(P)) do print('  ' .. P.name .. ' ' .. string.sub(l, 1, 300)) end
    Check(table.getn(Errors(P)) == 0, P.name .. ' has no warnings')
end
Check(table.getn(FA_THREAD_ERRORS) == 0, 'no thread errors')
Done()
