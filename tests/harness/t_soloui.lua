dofile(FA_HARNESS .. '/uilib_head.lua')
local Games = A.G.import('/nuggetslobby/minigames.lua')
local SN = A.G.import('/nuggetslobby/snake.lua')
local SU = A.G.import('/nuggetslobby/sudoku.lua')
local function Key(P, ctrl, code, mods)
    return ctrl.HandleEvent(ctrl, { Type = 'KeyDown', KeyCode = code, Modifiers = mods or {} })
end

print('== Snake rules')
do
    local g = SN.Logic.New(10, 9, function(n) return 1 end)
    Check(table.getn(g.snake) == 3 and g.food ~= nil, 'new game: 3 long, an apple')
    local head = g.snake[1]
    g.food = { r = head.r, c = head.c + 1 }
    Check(SN.Logic.Step(g) == 'eat' and table.getn(g.snake) == 4 and g.score == 1, 'eats and grows')
    Check(SN.Logic.Turn(g, 1) and not SN.Logic.Turn(g, 2), 'turns up, no turning straight back')
    for k = 1, 10 do SN.Logic.Step(g) end
    Check(not g.alive, 'dies on the wall')
end

print('== Snake window')
Run(0.3)
Check(Games.PlaySolo('snake'), 'opens from the Solo tab')
Run(0.3)
local w = ModLocal(SN, 'win')
Check(w and w.state == 'ready' and not w.overlay:IsHidden(), 'ready, with the start message')
Dump(A, 'snake-ready')
ClickCtrl(A, w.hit)
Run(0.1)
Check(w.state == 'running' and A.keyboard == w.hit, 'a click starts it and borrows the keyboard')
-- a click into the chat box: Snake pauses and ends the loan (the chat box takes the keyboard
-- back again); a click on the board goes on
FA_SetKeyboardFocus(A.G, A.gui.chatEdit)
Check(w.state == 'paused' and A.keyboard == nil and A.takeBack == true and A.lastLost == true, 'a click into the chat: paused, the loan ends')
ClickCtrl(A, w.hit)
Run(0.1)
Check(w.state == 'running' and A.keyboard == w.hit and A.takeBack == false, 'a click on the board goes on with the keyboard')
-- grow it: apples straight ahead, then a turn down (engine key code) and more apples
local function FeedAhead(n)
    for k = 1, n do
        local g = w.game
        local h = g.snake[1]
        local dr = ({ -1, 1, 0, 0 })[g.dir]
        local dc = ({ 0, 0, -1, 1 })[g.dir]
        if h.r + dr >= 1 and h.r + dr <= g.h and h.c + dc >= 1 and h.c + dc <= g.w and not g.occupied[h.r + dr][h.c + dc] then
            g.food = { r = h.r + dr, c = h.c + dc }
        end
        Run(0.16)
    end
end
FeedAhead(4)
Key(A, w.hit, 319)
FeedAhead(3)
Key(A, w.hit, 316)
FeedAhead(3)
Key(A, w.hit, 317)
Run(0.16)
w.game.food = { r = 2, c = 3 }
Check(w.game.score >= 8 and w.game.dir == 1, 'arrow keys steer (engine codes), score ' .. w.game.score)
Dump(A, 'snake-run')
Key(A, w.hit, 32)
Check(w.state == 'paused', 'Space pauses')
Key(A, w.hit, 32)
Check(w.state == 'running', 'Space goes on')
Run(5)
Check(w.state == 'over' and A.keyboard == nil, 'dies, keyboard returned')
Dump(A, 'snake-over')
Check(not w.playBtn:IsHidden(), 'PLAY AGAIN shown')
ClickCtrl(A, w.playBtn)
Run(0.1)
Check(w.state == 'running' and w.game.score == 0, 'plays again')
ClickCtrl(A, w.sizeStep.plus)
Run(0.2)
w = ModLocal(SN, 'win')
Check(w.size == 3 and w.cell == 22 and w.state == 'ready', 'large board, 22 px squares')
ClickCtrl(A, w.hit)
Run(1)
Dump(A, 'snake-large')
SN.CloseWindow()
Run(0.1)
Check(A.keyboard == nil, 'closing gives the keyboard back')

print('== Sudoku')
Check(Games.PlaySolo('sudoku'), 'opens from the Solo tab')
local s = ModLocal(SU, 'win')
Check(s.state == 'making', 'making a puzzle')
Dump(A, 'sudoku-making')
Run(4)
Check(s.state == 'playing', 'puzzle ready')
local empty = {}
for i = 1, 81 do if s.puzzle[i] == 0 then table.insert(empty, i) end end
local function CellXY(i)
    local r = math.floor((i - 1) / 9) + 1
    local c = i - (r - 1) * 9
    local function Pos(n) return 3 + (n - 1) * 51 + math.floor((n - 1) / 3) * 2 end
    return s.board.Left() + Pos(c) + 25, s.board.Top() + Pos(r) + 25
end
-- a right number through the pad
local i1 = empty[1]
Click(A, CellXY(i1))
Check(s.selected == i1 and A.keyboard == s.hit, 'square picked, keyboard borrowed')
FA_SetKeyboardFocus(A.G, A.gui.chatEdit)
Check(A.keyboard == nil and A.takeBack == true and A.lastLost == true, 'a click into the chat ends the loan')
Click(A, CellXY(i1))
Check(s.selected == i1 and A.keyboard == s.hit, 'the square again: keyboard borrowed')
ClickCtrl(A, s.pad[s.solution[i1]])
Check(s.grid[i1] == s.solution[i1], 'number from the pad')
-- notes by keyboard
local i2 = empty[2]
Click(A, CellXY(i2))
Key(A, s.hit, 78)
Check(s.notesOn, 'N: notes on')
Key(A, s.hit, 49) Key(A, s.hit, 50) Key(A, s.hit, 331)
Check(s.notes[i2] and s.notes[i2][1] and s.notes[i2][2] and s.notes[i2][5], 'notes 1, 2 and 5 (number pad)')
Key(A, s.hit, 78)
-- a clash
local i3 = empty[3]
Click(A, CellXY(i3))
local r3 = math.floor((i3 - 1) / 9) + 1
local clash = nil
for c = 1, 9 do local j = (r3 - 1) * 9 + c if s.puzzle[j] ~= 0 then clash = s.puzzle[j] end end
Key(A, s.hit, 48 + clash)
Check(s.grid[i3] == clash, 'a clashing number')
-- a number put next to the notes takes the mark out
Click(A, CellXY(empty[4]))
Dump(A, 'sudoku-play')
Key(A, s.hit, 90, { Ctrl = true })
Check(s.grid[i3] == 0, 'Ctrl+Z takes it back')
ClickCtrl(A, s.hintBtn)
Check(s.hints == 1, 'hint used')
-- solve the rest by keyboard
for i = 1, 81 do
    if s.grid[i] ~= s.solution[i] and s.state == 'playing' then
        Click(A, CellXY(i))
        Key(A, s.hit, 48 + s.solution[i])
    end
end
Run(0.3)
Check(s.state == 'solved' and A.keyboard == nil, 'solved, keyboard returned')
Check(not s.newBest, 'no best time with a hint')
Dump(A, 'sudoku-solved')
for _, l in ipairs(Errors(A)) do print('  ' .. string.sub(l, 1, 300)) end
Check(table.getn(Errors(A)) == 0, 'no warnings')
Check(table.getn(FA_THREAD_ERRORS) == 0, 'no thread errors')
Done()
