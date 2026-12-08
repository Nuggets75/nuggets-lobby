-- Nuggets custom lobby: Minesweeper.
--
-- Three sizes (Easy 10 x 8 with 10 mines, Medium 18 x 14 with 40, Hard 24 x 20 with 99). The
-- first click is never a mine and always opens an area. Left click digs, right click puts a
-- flag (or takes it away), a click on a number whose flags are all placed digs the cells
-- around it. The numbers and pictures are sized to the cells. Best times are kept.

local ROOT = string.gsub(__moduleinfo.name, '[^/]*$', '')
local UI = import(ROOT .. 'ui.lua')
local Prefs = import('/lua/user/prefs.lua')
local Bitmap = import('/lua/maui/bitmap.lua').Bitmap

local C = UI.COLORS
local ART = ROOT .. 'art/mines/'
local PREF_WINDOW = 'NuggetsLobby_MinesweeperWindow_v2'
local PREF_GAME = 'NuggetsLobby_Minesweeper_v1'

local floor = math.floor

LEVELS = {
    { key = 'easy',   name = 'Easy',   w = 10, h = 8,  mines = 10 },
    { key = 'medium', name = 'Medium', w = 18, h = 14, mines = 40 },
    { key = 'hard',   name = 'Hard',   w = 24, h = 20, mines = 99 },
}

local BOARD_W, BOARD_H = 620, 520

-- the colours: closed cells steel blue, open ones dark, a dark grid line between them
local GRID   = 'ff0a2a3a'
local CLOSED = 'ff2a4a6a'
local HOVER  = 'ff3a6a9a'
local OPEN   = 'ff1a1a2a'
local MINE   = 'ffcc2200'
local NUMBER_COLORS = { 'ff4488ff', 'ff44bb44', 'ffdd4444', 'ff6f7fff', 'ffdd7733', 'ff44aaaa', 'ffaa44aa', 'ff999999' }

----------------------------------------------------------------------------
-- the game (no UI)
----------------------------------------------------------------------------

Logic = {}

--- A board of w x h with `mines` mines, placed at the first dig. rand(n) -> 1..n
function Logic.New(w, h, mines, rand)
    local g = { w = w, h = h, mines = mines, cells = {}, placed = false, state = 'ready',
                opened = 0, flags = 0, rand = rand or math.random }
    for i = 1, w * h do
        g.cells[i] = { mine = false, open = false, flag = false, n = 0 }
    end
    return g
end

local function Neighbours(g, i)
    local list = {}
    local x = i - floor((i - 1) / g.w) * g.w
    local y = floor((i - 1) / g.w) + 1
    for dy = -1, 1 do
        for dx = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                local nx, ny = x + dx, y + dy
                if nx >= 1 and ny >= 1 and nx <= g.w and ny <= g.h then
                    table.insert(list, (ny - 1) * g.w + nx)
                end
            end
        end
    end
    return list
end
Logic.Neighbours = Neighbours

-- mines anywhere but the first cell and its neighbours
local function Place(g, first)
    local keep = { [first] = true }
    local near = Neighbours(g, first)
    for k = 1, table.getn(near) do keep[near[k]] = true end
    local free = {}
    for i = 1, g.w * g.h do
        if not keep[i] then table.insert(free, i) end
    end
    -- a small board may not have room to keep the neighbours clear
    if table.getn(free) < g.mines then
        free = {}
        for i = 1, g.w * g.h do
            if i ~= first then table.insert(free, i) end
        end
    end
    for k = 1, math.min(g.mines, table.getn(free)) do
        local j = k - 1 + g.rand(table.getn(free) - k + 1)
        free[k], free[j] = free[j], free[k]
        g.cells[free[k]].mine = true
    end
    for i = 1, g.w * g.h do
        local n = 0
        local near2 = Neighbours(g, i)
        for k = 1, table.getn(near2) do
            if g.cells[near2[k]].mine then n = n + 1 end
        end
        g.cells[i].n = n
    end
    g.placed = true
end

--- Digs cell i. Returns the cells that opened (list), or nil.
function Logic.Dig(g, i)
    if g.state == 'won' or g.state == 'lost' then return nil end
    local cell = g.cells[i]
    if not cell or cell.open or cell.flag then return nil end
    if not g.placed then
        Place(g, i)
        g.state = 'playing'
    end
    if cell.mine then
        cell.open = true
        g.state = 'lost'
        return { i }
    end
    -- flood the empty area
    local opened = {}
    local stack = { i }
    while table.getn(stack) > 0 do
        local j = table.remove(stack)
        local c = g.cells[j]
        if not c.open and not c.flag and not c.mine then
            c.open = true
            g.opened = g.opened + 1
            table.insert(opened, j)
            if c.n == 0 then
                local near = Neighbours(g, j)
                for k = 1, table.getn(near) do
                    if not g.cells[near[k]].open then table.insert(stack, near[k]) end
                end
            end
        end
    end
    if g.opened == g.w * g.h - g.mines then
        g.state = 'won'
        -- every mine gets its flag
        for k = 1, g.w * g.h do
            if g.cells[k].mine and not g.cells[k].flag then
                g.cells[k].flag = true
                g.flags = g.flags + 1
            end
        end
    end
    return opened
end

--- A click on an open number with as many flags around it: digs the rest around it.
function Logic.Chord(g, i)
    local cell = g.cells[i]
    if not cell or not cell.open or cell.n == 0 or g.state ~= 'playing' then return nil end
    local near = Neighbours(g, i)
    local flags = 0
    for k = 1, table.getn(near) do
        if g.cells[near[k]].flag then flags = flags + 1 end
    end
    if flags ~= cell.n then return nil end
    local opened = {}
    for k = 1, table.getn(near) do
        local list = Logic.Dig(g, near[k])
        if list then
            for m = 1, table.getn(list) do table.insert(opened, list[m]) end
        end
        if g.state == 'lost' then break end
    end
    return opened
end

function Logic.Flag(g, i)
    local cell = g.cells[i]
    if not cell or cell.open or g.state == 'won' or g.state == 'lost' then return false end
    cell.flag = not cell.flag
    if cell.flag then g.flags = g.flags + 1 else g.flags = g.flags - 1 end
    return true
end

----------------------------------------------------------------------------
-- the window
----------------------------------------------------------------------------

local win = nil

local function Settings()
    local s = Prefs.GetFromCurrentProfile(PREF_GAME)
    if type(s) ~= 'table' then s = {} end
    if type(s.level) ~= 'number' or not LEVELS[s.level] then s.level = 1 end
    if type(s.best) ~= 'table' then s.best = {} end
    return s
end

local function SaveSettings(s)
    Prefs.SetToCurrentProfile(PREF_GAME, s)
    SavePreferences()
end

local function TimeText(t)
    t = floor(t)
    return floor(t / 60) .. ':' .. string.format('%02d', t - floor(t / 60) * 60)
end

local function IconSize(cell)
    if cell >= 40 then return 48 end
    if cell >= 29 then return 32 end
    return 24
end

-- one cell as it is now
local function DrawCell(i)
    local g = win.game
    local cell = g.cells[i]
    local v = win.cells[i]
    local over = g.state ~= 'won' and g.state ~= 'lost'
    local isize = IconSize(win.cell)
    local icon = nil
    if cell.open and not cell.mine then
        UI.Col(v.bg, OPEN)
        if cell.n > 0 then
            if not v.num then
                v.num = UI.Label(win.board, '', win.numSize, NUMBER_COLORS[cell.n], UI.FONT_BIG, 0, 0, 6)
                local cx, cy = v.x, v.y
                v.num.Left:Set(function() return win.board.Left() + UI.S(cx) + floor((UI.S(win.cell) - v.num.Width()) / 2) end)
                v.num.Top:Set(function() return win.board.Top() + UI.S(cy) + floor((UI.S(win.cell) - v.num.Height()) / 2) end)
            end
            UI.Txt(v.num, cell.n)
            UI.Col(v.num, NUMBER_COLORS[cell.n])
            UI.Show(v.num, true)
        end
    else
        local hover = over and win.hover == i and not cell.flag
        if cell.mine and g.state == 'lost' and not cell.flag then
            UI.Col(v.bg, MINE)
            icon = 'mine_' .. isize .. '.png'
        elseif hover then
            UI.Col(v.bg, HOVER)
        else
            UI.Col(v.bg, CLOSED)
        end
        if cell.flag then
            if g.state == 'lost' and not cell.mine then
                icon = 'cross_' .. isize .. '.png'
                v.under = true
            else
                icon = 'flag_' .. isize .. '.png'
            end
        end
        if v.num then UI.Show(v.num, false) end
    end
    -- a wrong flag shows the flag with a cross over it
    if icon then
        if not v.icon then
            local pad = floor(win.cell * 0.1)
            v.icon = UI.Image(win.board, ART .. 'flag_24.png', v.x + pad, v.y + pad, win.cell - 2 * pad, win.cell - 2 * pad, 4)
        end
        UI.Tex(v.icon, ART .. icon)
        UI.Show(v.icon, true)
    elseif v.icon then
        UI.Show(v.icon, false)
    end
    if v.under then
        if not v.flagUnder then
            local pad = floor(win.cell * 0.1)
            v.flagUnder = UI.Image(win.board, ART .. 'flag_' .. isize .. '.png', v.x + pad, v.y + pad, win.cell - 2 * pad, win.cell - 2 * pad, 3)
        end
        UI.Show(v.flagUnder, g.state == 'lost' and cell.flag and not cell.mine)
    end
end

local function DrawAll()
    for i = 1, win.game.w * win.game.h do DrawCell(i) end
end

local function DrawHeader()
    local g = win.game
    UI.Txt(win.flagText, tostring(g.mines - g.flags))
    local t = 0
    if win.started then
        if win.finished then t = win.finished - win.started else t = CurrentTime() - win.started end
    end
    UI.Txt(win.timeText, TimeText(t))
    local level = LEVELS[win.level]
    win.levelStep:SetValue(level.name)
    local best = Settings().best[level.key]
    if best then UI.Txt(win.bestText, 'Best ' .. TimeText(best)) else UI.Txt(win.bestText, '') end
end

local function ShowResult()
    local g = win.game
    local on = g.state == 'won' or g.state == 'lost'
    UI.Show(win.result, on)
    if not on then return end
    if g.state == 'won' then
        local t = win.finished - win.started
        local line = 'Cleared in ' .. TimeText(t)
        if win.newBest then line = line .. '  -  a new best!' end
        UI.Txt(win.resultTitle, 'You win!')
        UI.Col(win.resultTitle, C.good)
        UI.Txt(win.resultLine, line)
    else
        UI.Txt(win.resultTitle, 'Boom!')
        UI.Col(win.resultTitle, C.bad)
        UI.Txt(win.resultLine, 'You dug up a mine.')
    end
    win.again:SetShown(true)
end

local function Finish()
    local g = win.game
    win.finished = CurrentTime()
    if g.state == 'won' then
        local s = Settings()
        local key = LEVELS[win.level].key
        local t = floor(win.finished - win.started)
        if not s.best[key] or t < s.best[key] then
            s.best[key] = t
            win.newBest = true
            SaveSettings(s)
        end
        UI.PlayCue('UI_END_Game_Victory')
        DrawAll()
        ShowResult()
    else
        -- every mine shows at once, wrong flags are crossed out
        UI.PlayCue('UI_Menu_Error_01')
        DrawAll()
        ShowResult()
    end
end

local function CellAt(x, y)
    local bx = x - win.board.Left()
    local by = y - win.board.Top()
    local cx = floor(bx / UI.S(win.cell))
    local cy = floor(by / UI.S(win.cell))
    local g = win.game
    if cx < 0 or cy < 0 or cx >= g.w or cy >= g.h then return nil end
    return cy * g.w + cx + 1
end

local function OnPress(event)
    local g = win.game
    local i = CellAt(event.MouseX, event.MouseY)
    if not i or g.state == 'won' or g.state == 'lost' then return end
    local changed = nil
    if event.Modifiers.Right then
        if Logic.Flag(g, i) then
            changed = { i }
            UI.PlayCue('UI_Tab_Click_01')
        end
    else
        local cell = g.cells[i]
        if cell.open then
            changed = Logic.Chord(g, i)
        else
            changed = Logic.Dig(g, i)
        end
        if changed and table.getn(changed) > 0 then
            if not win.started then win.started = CurrentTime() end
            if g.state == 'playing' then UI.PlayCue('UI_Opt_Mini_Button_Click') end
        end
    end
    if changed then
        for k = 1, table.getn(changed) do DrawCell(changed[k]) end
    end
    if g.state == 'won' or g.state == 'lost' then Finish() end
    DrawHeader()
end

local Build

local function NewGame(level)
    local parent = win and win.parent
    local s = Settings()
    if level then
        s.level = level
        SaveSettings(s)
    end
    if win and not IsDestroyed(win.frame) then
        local frame = win.frame
        win = nil
        frame:Destroy()
    end
    if parent and not IsDestroyed(parent) then Build(parent) end
end

Build = function(parent)
    local s = Settings()
    local level = LEVELS[s.level]
    local cell = floor(math.min(BOARD_W / level.w, BOARD_H / level.h))
    if cell > 48 then cell = 48 end
    local bw, bh = cell * level.w, cell * level.h
    local W = math.max(bw + 24, 420)
    local H = 37 + 62 + bh + 12
    win = { parent = parent, level = s.level, cell = cell, cells = {}, numSize = math.max(11, floor(cell * 0.6)) }
    local frame = UI.Frame(parent, 'Minesweeper', PREF_WINDOW, W, H, function() CloseWindow() end)
    win.frame = frame
    local body = frame.body
    win.game = Logic.New(level.w, level.h, level.mines, function(n) return math.random(1, n) end)

    -- the bar above the board
    UI.Rect(body, C.bg2, 0, 0, W, 54, 1)
    UI.Rect(body, C.line, 0, 54, W, 1, 2)
    win.levelStep = UI.Stepper(body, 12, 14, 130, function(dir)
        local n = win.level + dir
        if n < 1 then n = table.getn(LEVELS) end
        if n > table.getn(LEVELS) then n = 1 end
        NewGame(n)
    end, 8)
    local mid = floor(W / 2)
    UI.Image(body, ART .. 'flag_icon.png', mid - 70, 13, 28, 28, 3)
    win.flagText = UI.Label(body, '', 18, C.text, UI.FONT_BIG, mid - 38, 15, 6)
    UI.Image(body, ART .. 'clock_icon.png', mid + 10, 13, 28, 28, 3)
    win.timeText = UI.Label(body, '', 18, C.text, UI.FONT_BIG, mid + 42, 15, 6)
    win.bestText = UI.Label(body, '', 11, C.dim, UI.FONT, 0, 19, 6)
    UI.RightAt(win.bestText, body, W - 122)
    UI.Button(body, 'NEW GAME', 'primary', W - 112, 12, 100, 30, function() NewGame(nil) end, 12, 8)

    -- the board: every cell 1 pixel in from its square, so a grid line shows between them
    local bx = floor((W - bw) / 2)
    UI.Rect(body, GRID, bx - 2, 60, bw + 4, bh + 4, 1)
    local board = UI.NewGroup(body, bx, 62, bw, bh, 2)
    win.board = board
    for y = 1, level.h do
        for x = 1, level.w do
            local i = (y - 1) * level.w + x
            local cx, cy = (x - 1) * cell, (y - 1) * cell
            local v = { x = cx, y = cy }
            v.bg = UI.Rect(board, CLOSED, cx + 1, cy + 1, cell - 2, cell - 2, 1)
            win.cells[i] = v
        end
    end
    local hit = Bitmap(board)
    hit:SetSolidColor('00000000')
    UI.Place(hit, board, 0, 0, bw, bh)
    UI.Over(hit, board, 10)
    hit.HandleEvent = function(self, event)
        local t = event.Type
        if t == 'ButtonPress' or t == 'ButtonDClick' then
            local ok, err = pcall(OnPress, event)
            if not ok then WARN('NuggetsLobby: Minesweeper failed: ' .. tostring(err)) end
            return true
        elseif t == 'MouseMotion' or t == 'MouseEnter' then
            local i = CellAt(event.MouseX, event.MouseY)
            if i ~= win.hover then
                local old = win.hover
                win.hover = i
                if old then DrawCell(old) end
                if i then DrawCell(i) end
            end
        elseif t == 'MouseExit' then
            local old = win.hover
            win.hover = nil
            if old then DrawCell(old) end
        end
        return false
    end

    -- the result over the board
    win.result = UI.NewGroup(body, 0, 0, W, H - 37, 20)
    local rw, rh = 300, 130
    local rx, ry = floor((W - rw) / 2), 62 + floor((bh - rh) / 2)
    UI.Panel(win.result, rx, ry, rw, rh, C.panelHi, C.accent, 2)
    win.resultTitle = UI.Label(win.result, '', 26, C.good, UI.FONT_BIG, 0, ry + 14, 6)
    UI.CenterX(win.resultTitle, win.result, rx, rw)
    win.resultLine = UI.Label(win.result, '', 13, C.text, UI.FONT, 0, ry + 54, 6)
    UI.CenterX(win.resultLine, win.result, rx, rw)
    win.again = UI.Button(win.result, 'PLAY AGAIN', 'primary', rx + 75, ry + 82, 150, 34, function() NewGame(nil) end, 13, 8)

    DrawAll()
    DrawHeader()
    UI.Show(win.result, false)
    local frameRef = frame
    ForkThread(function()
        while win and win.frame == frameRef and not IsDestroyed(frameRef) do
            DrawHeader()
            WaitSeconds(0.25)
        end
    end)
end

function Open(parent)
    if win and not IsDestroyed(win.frame) then
        UI.Raise(win.frame)
        return win.frame
    end
    Build(parent)
    return win.frame
end

function CloseWindow()
    if win and not IsDestroyed(win.frame) then
        local frame = win.frame
        win = nil
        frame:Destroy()
    end
    win = nil
end
