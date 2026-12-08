dofile(FA_HARNESS .. '/uilib_head.lua')
local M = A.G.import('/nuggetslobby/minesweeper.lua')
local Games = A.G.import('/nuggetslobby/minigames.lua')
local function Win() return ModLocal(M, 'win') end
-- logic
local L = M.Logic
local g = L.New(10, 8, 10, function(n) return math.random(1, n) end)
local opened = L.Dig(g, 45)
Check(g.state == 'playing' and table.getn(opened) >= 9, 'first dig opens an area: ' .. table.getn(opened))
local mines = 0
for i = 1, 80 do if g.cells[i].mine then mines = mines + 1 end end
Check(mines == 10, 'ten mines')
-- play to the end by digging every safe cell
for i = 1, 80 do if not g.cells[i].mine then L.Dig(g, i) end end
Check(g.state == 'won' and g.flags == 10, 'won with every mine flagged')

Run(0.5)
Check(Games.PlaySolo('minesweeper'), 'opens from the Solo tab')
Run(0.5)
local w = Win()
Check(w ~= nil and w.cell == 48, 'easy board, 48 px cells: ' .. tostring(w and w.cell))
local function CellXY(i)
    local gw = w.game.w
    local x = i - math.floor((i - 1) / gw) * gw
    local y = math.floor((i - 1) / gw) + 1
    local s = w.cell
    return math.floor(w.board.Left() + (x - 0.5) * s), math.floor(w.board.Top() + (y - 0.5) * s)
end
Click(A, CellXY(35))
Run(0.3)
Check(w.game.state == 'playing', 'playing after the first click')
-- flag every mine next to an opened number (right click), then win by digging the rest
local function Right(i)
    local x, y = CellXY(i)
    local hitc = nil
    w.board.HandleEvent = nil
    for _, c in ipairs(A.G.FA_CONTROLS) do end
    -- the board's hit layer: press with the right button
    local by, first = FA_Mouse(A.G, x, y)
end
for i = 1, w.game.w * w.game.h do
    if w.game.cells[i].mine and i < 40 then
        -- right click through the engine path
        local x, y = CellXY(i)
        local best = nil
        for _, c in ipairs(A.G.FA_CONTROLS) do
            if not rawget(c, '_destroyed') and c._fc.hit and not c._fc.hidden and c.HandleEvent and c ~= nil then
                local ok, l, t, r, b = pcall(function() return c.Left(), c.Top(), c.Right(), c.Bottom() end)
                if ok and x >= l and x < r and y >= t and y < b and (not best or c.Depth() > best.Depth()) then best = c end
            end
        end
        best.HandleEvent(best, { Type = 'ButtonPress', Modifiers = { Right = true }, MouseX = x, MouseY = y, KeyCode = 2 })
    end
end
Run(0.3)
Dump(A, 'mines-flags')
Check(w.game.flags > 0, 'flags placed: ' .. w.game.flags)
-- lose: dig a mine
local mineAt = nil
for i = 1, w.game.w * w.game.h do if w.game.cells[i].mine and not w.game.cells[i].flag then mineAt = i end end
Click(A, CellXY(mineAt))
Run(2)
Check(w.game.state == 'lost', 'lost on a mine')
Dump(A, 'mines-lost')
-- hard level, then win it by digging
ClickCtrl(A, w.levelStep.plus)
Run(0.2)
ClickCtrl(A, Win().levelStep.plus)
Run(0.3)
w = Win()
Check(w.level == 3 and w.cell == 25, 'hard board, 25 px cells: ' .. tostring(w.cell))
Click(A, CellXY(250))
Run(0.2)
for i = 1, w.game.w * w.game.h do if not w.game.cells[i].mine and not w.game.cells[i].open then Click(A, CellXY(i)) end end
Run(0.5)
Check(w.game.state == 'won', 'hard board won')
Dump(A, 'mines-won')
for _, l in ipairs(Errors(A)) do print('  ' .. string.sub(l, 1, 300)) end
Check(table.getn(Errors(A)) == 0, 'no warnings')
Check(table.getn(FA_THREAD_ERRORS) == 0, 'no thread errors')
Done()
