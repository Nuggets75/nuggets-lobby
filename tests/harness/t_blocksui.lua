dofile(FA_HARNESS .. '/t_gamesui.lua')
math.randomseed(7)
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
local function View(P) return P.G.import('/nuggetslobby/blocks/view.lua') end
local function Svc(P) return P.G.import('/nuggetslobby/blocks/net.lua').Get() end
local function Win(P) return ModLocal(View(P), 'win') end
local function HubState(P) return ModLocal(Hub(P), 'hub') end
local function Center(c) return math.floor(c.Left() + (c.Right() - c.Left()) / 2), math.floor(c.Top() + (c.Bottom() - c.Top()) / 2) end
local function ClickCtrl(P, c) local x, y = Center(c) return Click(P, x, y) end
local function Key(P, kind, code)
    local w = Win(P)
    return w.hit.HandleEvent(w.hit, { Type = kind, KeyCode = code, Modifiers = {} })
end
local function Tap(P, code) Key(P, 'KeyDown', code); Key(P, 'KeyUp', code) end
local function Played(cue, since)
    for i = since or 1, table.getn(FA_SOUNDS) do
        local s = FA_SOUNDS[i]
        if s.Bank == 'NuggetsBlocks' and s.Cue == cue then return true end
    end
    return false
end
-- the big field's shown cells
local function ShownCells(w)
    local n = 0
    for y = 1, 22 do for x = 1, 10 do if not w.field.cells[y][x]:IsHidden() then n = n + 1 end end end
    return n
end
local function GridCells(grid)
    local n = 0
    for y = 1, 22 do for x = 1, 10 do if grid[y][x] ~= 0 then n = n + 1 end end end
    return n
end

Run(1)
-- solo from the hub's Block Drop tab
Hub(A).OpenTab('blocks')
Run(0.5)
local hs = HubState(A)
local page = hs.views[hs.tabIndex.blocks]
Dump(A, 'blocks-hub')
local soloBtn = nil
for _, c in ipairs(A.G.FA_CONTROLS) do
    if not rawget(c, '_destroyed') and c.label and c.label._fc and c.label._fc.text == 'PLAY SOLO' then soloBtn = c end
end
Check(soloBtn ~= nil, 'PLAY SOLO on the Block Drop tab')
ClickCtrl(A, soloBtn)
Run(0.5)
local w = Win(A)
Check(w ~= nil and w.svc == nil and w.state == 'menu', 'the solo window opens on its menu')
Dump(A, 'blocks-menu')
-- Sprint at speed 3
ClickCtrl(A, w.overlay.mode.plus)
ClickCtrl(A, w.overlay.level.plus)
ClickCtrl(A, w.overlay.level.plus)
Check(w.mode == 2 and w.level == 3, 'mode Sprint, speed 3')
local s0 = table.getn(FA_SOUNDS) + 1
ClickCtrl(A, w.overlay.first)
Run(0.2)
Check(w.state == 'running' and w.game and w.game.mode == 'sprint' and w.game.level == 3, 'a sprint runs at level 3')
Check(A.keyboard == w.hit, 'the window has the keyboard')
Check(w.overlay.group:IsHidden(), 'the menu is gone')
-- keys: right twice, turn, hard drop
local g = w.game
local x0 = g.cur.x
Tap(A, 318); Tap(A, 318)
Check(g.cur.x == x0 + 2 or g.cur.k == 2, 'right twice moves two columns')
local r0 = g.cur.r
Tap(A, 317)
Check(g.cur.r ~= r0 or g.cur.k == 2, 'up turns the piece')
Tap(A, 32)
Run(0.1)
Check(g.pieces == 1, 'space drops it')
Check(ShownCells(w) == GridCells(g.grid) + 4, 'the field shows the landed piece and the new one')
-- hold
local k = g.cur.k
Tap(A, 67)
Check(g.hold == k, 'C holds the piece')
-- held right repeats (DAS) until the key is let go
Key(A, 'KeyDown', 318)
Run(0.5)
local maxx = 0
for i = 1, 7, 2 do maxx = math.max(maxx, g:PieceCells()[i]) end
Check(maxx == 10, 'held right runs to the wall')
Key(A, 'KeyUp', 318)
-- without key-up events a key held repeats; when the repeats stop it counts as let go
w.keyUps = nil
Key(A, 'KeyDown', 316)
for i = 1, 4 do Run(0.1); Key(A, 'KeyDown', 316) end
Check(g.held.left == true, 'left held while it repeats')
Run(1)
Check(g.held.left == false, 'left let go when the repeats stop')
Run(0.3)
Check(Played('bd_music', s0), 'the music plays')
Check(Played('bd_drop', s0) and Played('bd_move', s0) and Played('bd_hold', s0), 'drop, move and hold sounds')
-- the volume slider: 20 percent at first; the sounds play at it
local vs = w.volumeSlider
local function Near(a, b) return a ~= nil and b ~= nil and math.abs(a - b) < 1e-6 end
Check(vs ~= nil and Near(vs.value, 0.2) and vs.text._fc.text == '20%', 'the volume starts at 20 percent')
Check(A.G.volumeSet.cat == 'Default' and Near(A.G.volumeSet.v, 0.2), 'the sounds play at the slider volume')
-- a click at 80 percent of the bar, while playing
local barW = vs.bar.Right() - vs.bar.Left()
Click(A, vs.bar.Left() + math.floor(barW * 0.8), math.floor((vs.hit.Top() + vs.hit.Bottom()) / 2))
Check(Near(vs.value, 0.8) and Near(w.volume, 0.8) and vs.text._fc.text == '80%', 'a click on the bar sets 80 percent: ' .. tostring(vs.value))
Check(Near(A.G.volumeSet.v, 0.8), 'the volume changes at once')
Check(Near(vs.knob.Left() - vs.bar.Left(), math.floor((barW - 6) * 0.8)), 'the knob moves to it')
local saved = A.G.GetPreference('profile.profiles.1.NuggetsLobby_BlockDrop_v1')
Check(saved and Near(saved.vol, 0.8) and saved.volume == nil, 'the volume is saved')
Check(w.state == 'running' and A.keyboard == w.hit, 'the game keeps the keyboard')
-- the wheel steps 5 percent; a drag goes to the end and no further
vs.hit.HandleEvent(vs.hit, { Type = 'WheelRotation', WheelRotation = -120, Modifiers = {} })
Check(Near(vs.value, 0.75), 'the wheel steps 5 percent')
vs.hit.HandleEvent(vs.hit, { Type = 'ButtonPress', MouseX = vs.bar.Left() + 2, MouseY = vs.hit.Top() + 5, Modifiers = { Left = true } })
DragTo(A, vs.bar.Right() + 200, vs.hit.Top() + 5)
Check(Near(vs.value, 1) and vs.text._fc.text == '100%', 'dragged past the end: 100 percent')
vs.hit.HandleEvent(vs.hit, { Type = 'ButtonPress', MouseX = vs.bar.Left() - 3, MouseY = vs.hit.Top() + 5, Modifiers = { Left = true } })
DragTo(A, vs.bar.Left() - 3, vs.hit.Top() + 5)
Check(Near(vs.value, 0) and vs.fill:IsHidden() and Near(A.G.volumeSet.v, 0), 'the left end: 0 percent, silent')
vs.hit.HandleEvent(vs.hit, { Type = 'WheelRotation', WheelRotation = 120, Modifiers = {} })
vs.hit.HandleEvent(vs.hit, { Type = 'WheelRotation', WheelRotation = 120, Modifiers = {} })
Click(A, vs.bar.Left() + math.floor(barW * 0.75), math.floor((vs.hit.Top() + vs.hit.Bottom()) / 2))
saved = A.G.GetPreference('profile.profiles.1.NuggetsLobby_BlockDrop_v1')
Check(Near(vs.value, 0.75) and Near(saved.vol, 0.75), 'back to 75 percent, saved')
Dump(A, 'blocks-solo')
-- pause and go on with P
Tap(A, 80)
Check(w.state == 'paused' and not w.overlay.group:IsHidden(), 'P pauses')
local t0 = g.time
Run(1)
Check(g.time == t0, 'paused: time stands still')
Tap(A, 80)
Check(w.state == 'running', 'P goes on')
-- a stack near the top plays the fast music
for y = 1, 15 do for x = 1, 9 do g.grid[y][x] = 8 end end
Run(0.3)
Check(w.musicCue == 'bd_music_fast', 'the fast music when the stack is high')
-- clear lines: a sprint ends at 40 lines with a time
g.lines = 39
for y = 1, 22 do for x = 1, 10 do g.grid[y][x] = 0 end end
for x = 1, 6 do g.grid[1][x] = 8 end
g.cur = { k = 1, r = 0, x = 7, y = 2 }
Tap(A, 32)
Run(0.3)
Check(g.over and w.state == 'over', 'sprint done')
Check(w.newBest and not w.overlay.group:IsHidden(), 'a new best, shown')
Check(A.keyboard == nil, 'the keyboard goes back to the chat')
Check(w.musicCue == nil, 'the music stops')
Dump(A, 'blocks-done')
local best = A.G.GetPreference('profile.profiles.1.NuggetsLobby_BlockDrop_v1')
Check(best and best.best and best.best.sprint_3 ~= nil, 'the best sprint time is kept')
-- Esc during a game pauses and hands the keys back
Run(1)
ClickCtrl(A, w.overlay.first)
Run(0.2)
Check(w.state == 'running', 'play again')
Tap(A, 27)
Check(w.state == 'paused' and A.keyboard == nil, 'Esc pauses and gives the keys back')
-- the field click goes on
ClickCtrl(A, w.hit)
Run(0.1)
Check(w.state == 'running' and A.keyboard == w.hit, 'a click on the field goes on')
-- end it from the pause menu
Tap(A, 80)
ClickCtrl(A, w.overlay.second)
Run(0.1)
Check(w.state == 'menu', 'END GAME goes back to the menu')
-- Bob has a solo game open; it closes when his versus round starts
-- Bob still has the first test build's 50 percent saved: it starts at 20 percent
B.G.import('/lua/user/prefs.lua').SetToCurrentProfile('NuggetsLobby_BlockDrop_v1', { volume = 0.5 })
Hub(B).OpenTab('solo')
Run(0.5)
Check(B.G.import('/nuggetslobby/minigames.lua').PlaySolo('blocks'), 'Solo games card opens Block Drop')
Run(0.2)
Check(Win(B) and Win(B).svc == nil, 'Bob has the solo window')
Check(Near(Win(B).volumeSlider.value, 0.2), 'an old saved 50 percent starts at 20 percent')

-- versus
Hub(A).OpenTab('blocks')
Run(0.5)
hs = HubState(A)
page = hs.views[hs.tabIndex.blocks]
ClickCtrl(A, page.host)
Run(1)
local wa = Win(A)
Check(Svc(A).host ~= nil and wa and wa.svc ~= nil, 'Alice hosts a versus room and has its window')
Hub(B).OpenTab('blocks')
Run(1)
local hb = HubState(B)
local pb = hb.views[hb.tabIndex.blocks]
Dump(B, 'blocks-hub-rooms')
ClickCtrl(B, pb.rows[1].join)
Run(1)
Check(Svc(B).at and Svc(B).at.role == 'play', 'Bob seated')
Hub(Cc).OpenTab('blocks')
Run(1)
local hc = HubState(Cc)
ClickCtrl(Cc, hc.views[hc.tabIndex.blocks].rows[1].watch)
Run(1)
Check(Svc(Cc).at and Svc(Cc).at.role == 'watch', 'Carol watches')
wa = Win(A)
Check(wa.volumeSlider and Near(wa.volumeSlider.value, 0.75), 'the versus window has the saved volume')
ClickCtrl(A, wa.room.addBot)
for i = 1, 9 do ClickCtrl(A, wa.room.settings.speed.plus) end
ClickCtrl(A, wa.room.settings.wins.minus)
Run(1)
Check(table.getn(Svc(B).at.seats) == 3 and Svc(B).at.set.speed == 10 and Svc(B).at.set.wins == 2,
      'Bob sees 3 seats, speed 10, 2 wins: ' .. tostring(Svc(B).at.set.speed))
Dump(A, 'blocks-room')
ClickCtrl(A, wa.room.start)
Run(0.5)
local wb = Win(B)
Check(wb and wb.svc ~= nil, "Bob's window is the versus one now")
Check(wb.banner:GetText() == '3' or wb.banner:GetText() == '2', 'countdown banner: ' .. tostring(wb.banner:GetText()))
Check(B.keyboard == wb.hit, 'Bob gets the keyboard for the round')
Dump(B, 'blocks-countdown')
Run(3)
Check(Svc(B):CanPlay(), 'Bob plays')
local gb = Svc(B):Game()
Tap(B, 316); Tap(B, 32)
Run(0.5)
Check(gb.pieces >= 1, 'Bob drops a piece')
-- Bob clicks into the chat box (another control takes the keyboard): the loan ends, so the
-- chat box takes the keyboard back again whenever it loses it (it stayed off: no chat after a
-- match until clicking into the box, and lost again on the next click)
FA_SetKeyboardFocus(B.G, B.gui.chatEdit)
Check(B.keyboard == nil and B.takeBack == true and B.lastLost == true and not Win(B).hasKeys,
      'a click into the chat ends the loan')
Run(0.5)
Check(B.keyboard == nil, 'the round does not take the keyboard again by itself')
ClickCtrl(B, Win(B).hit)
Check(B.keyboard == Win(B).hit and B.takeBack == false and rawget(B.G, 'FA_KEYBOARD') == Win(B).hit, 'a click on the field takes it again')
-- a click on anything else (the volume) leaves the field the keyboard (the engine only tells it)
local bvs = Win(B).volumeSlider
FA_Mouse(B.G, bvs.bar.Left() + 10, math.floor((bvs.hit.Top() + bvs.hit.Bottom()) / 2))
DragTo(B, bvs.bar.Left() + 10, math.floor((bvs.hit.Top() + bvs.hit.Bottom()) / 2))
Check(B.keyboard == Win(B).hit and rawget(B.G, 'FA_KEYBOARD') == Win(B).hit, 'a click on the volume keeps the keyboard with the field')
Run(0.5)
local M = Svc(A).host.M
Check(M.boards[2] ~= string.rep('.', 220), "the host has Bob's field")
local wc = Win(Cc)
Check(wc and wc.minis and table.getn(wc.minis) == 2, 'Carol sees two small fields and one big')
-- garbage for Bob shows as a bar
-- (the bot set aside for a moment, so Bob is the only target)
M.out[3] = true
Svc(A):Game().attackOut = 3
Run(0.6)
M.out[3] = nil
Check(gb.received >= 3, 'Bob gets garbage')
Check(not Win(B).garbage:IsHidden() or gb:Waiting() == 0, 'the red bar shows it')
Dump(B, 'blocks-versus-b')
Dump(Cc, 'blocks-versus-watch')
Dump(A, 'blocks-versus-a')
-- everyone idles; the bot plays: the match ends
local guard = 0
while Svc(A).host.M.phase ~= 'over' and guard < 900 do
    Run(1)
    guard = guard + 1
    if Svc(A).host.M.phase == 'roundover' and not dumped then
        dumped = true
        Dump(B, 'blocks-roundover')
    end
end
Check(Svc(A).host.M.phase == 'over', 'match over after ' .. guard .. ' s')
Run(1)
Check(Svc(B).view.phase == 'over' and Svc(Cc).view.phase == 'over', 'everyone sees the end')
Check(not Win(B).room.group:IsHidden(), 'Bob sees the room again')
Check(B.keyboard == nil and B.takeBack == true, 'Bob has his chat keyboard back')
Check(Win(B).musicCue == nil, 'no music after the match')
Dump(B, 'blocks-over-b')
-- a new match, Bob leaves in it
ClickCtrl(A, Win(A).room.start)
Run(4)
Check(Svc(B):CanPlay(), 'second match: Bob plays')
ClickCtrl(B, Win(B).leave)
Run(0.5)
local yes = nil
for _, c in ipairs(B.G.FA_CONTROLS) do
    if not rawget(c, '_destroyed') and c.label and c.label._fc and c.label._fc.text == 'Leave' and not c._fc.hidden then yes = c end
end
Check(yes ~= nil, 'leave asks first')
if yes then ClickCtrl(B, yes) end
Run(1)
Check(Svc(B).at == nil and Win(B) == nil, 'Bob is out of the room')
Check(B.keyboard == nil and B.takeBack == true and rawget(B.G, 'FA_KEYBOARD') == B.gui.chatEdit, 'Bob can chat after leaving')
Check(Svc(A).host.M.out[2] == true, 'the host has Bob out')
for _, P in ipairs({ A, B, Cc }) do
    for _, l in ipairs(Errors(P)) do print('  ' .. P.name .. ' ' .. string.sub(l, 1, 300)) end
    Check(table.getn(Errors(P)) == 0, P.name .. ' has no warnings')
end
Check(table.getn(FA_THREAD_ERRORS) == 0, 'no thread errors')
Done()
