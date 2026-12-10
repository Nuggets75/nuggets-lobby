-- Nuggets custom lobby: Sudoku (singleplayer).
--
-- Click a square, then a number on the right (or type it: the board borrows the keyboard
-- from the chat while you play; Escape gives it back). Right click or Erase clears a square.
-- Notes mode writes small pencil marks instead; a number put in a square takes that mark
-- out of its row, column and box. Undo takes back the last change, Hint fills in one
-- square. Numbers that clash with another in the same row, column or box turn red.
-- Every puzzle has exactly one solution: a full grid is filled at random, then numbers
-- are taken out one by one as long as the solution stays unique. That runs in a thread
-- that pauses now and then, so the lobby does not freeze while a puzzle is made.

local Bitmap = import('/lua/maui/bitmap.lua').Bitmap
local Prefs  = import('/lua/user/prefs.lua')

-- this file's folder, wherever the lobby loads the games from (the mod's games folder,
-- or /nuggetslobby/ with the launch wrapper)
local ROOT = string.gsub(__moduleinfo.name, '[^/]*$', '')
local UI   = import(ROOT .. 'ui.lua')
local ART  = ROOT .. 'art/sudoku/'
local C    = UI.COLORS

local floor = math.floor

-- numbers left on the board per level; the digging stops earlier if taking out one more
-- would allow a second solution
LEVELS = {
    { name = 'Easy',   clues = 38 },
    { name = 'Medium', clues = 31 },
    { name = 'Hard',   clues = 26 },
}

local PREF_GAME   = 'NuggetsLobby_Sudoku_v2'
local PREF_OLD    = 'NuggetsLobby_SudokuBest'
local PREF_WINDOW = 'NuggetsLobby_SudokuWin_v2'

local CELL, THIN, THICK = 50, 1, 3
local BOARD = 9 * CELL + 6 * THIN + 4 * THICK     -- 468
local W, H = 824, 37 + 62 + BOARD + 14
local BX, BY = 12, 62                             -- the board in the window's body
local PX, PW = BX + BOARD + 20, 312               -- the panel on the right

local LINE_THIN  = 'ffc4cdd8'
local LINE_THICK = 'ff3c4a5c'
local CELL_BG    = 'ffffffff'
local PEER_BG    = 'ffe4ebf4'
local SAME_BG    = 'ffc8daef'
local SEL_BG     = 'ffa8ccf4'
local BAD_BG     = 'fff9d9dc'
local TXT_GIVEN  = 'ff26313f'
local TXT_ENTRY  = 'ff2c62cc'
local TXT_BAD    = 'ffd63c3a'
local TXT_NOTE   = 'ff667487'

-- UI key events carry the engine's own key codes: arrows 316 to 319 (left, up, right, down),
-- the number pad's 1 to 9 are 327 to 335, Delete 127
local KEY_DIGIT = { [49] = 1, [50] = 2, [51] = 3, [52] = 4, [53] = 5, [54] = 6, [55] = 7, [56] = 8, [57] = 9,
                    [327] = 1, [328] = 2, [329] = 3, [330] = 4, [331] = 5, [332] = 6, [333] = 7, [334] = 8, [335] = 9 }
local KEY_CLEAR = { [8] = true, [127] = true, [46] = true, [48] = true, [326] = true }
local KEY_MOVE  = { [316] = { 0, -1 }, [37] = { 0, -1 }, [318] = { 0, 1 }, [39] = { 0, 1 },
                    [317] = { -1, 0 }, [38] = { -1, 0 }, [319] = { 1, 0 }, [40] = { 1, 0 } }
local KEY_NOTES, KEY_UNDO, KEY_ESCAPE = 78, 90, 27

----------------------------------------------------------------------------
-- Rules (no UI). A grid is a list of 81 numbers, 0 = empty, row by row.
----------------------------------------------------------------------------

Logic = {}

local function Index(r, c) return (r - 1) * 9 + c end
local function RowOf(i) return math.floor((i - 1) / 9) + 1 end
local function ColOf(i) return i - (RowOf(i) - 1) * 9 end
local function BoxStart(n) return math.floor((n - 1) / 3) * 3 + 1 end

-- can `v` go in cell i (ignoring what is in cell i itself)?
function Logic.Allowed(grid, i, v)
    local r, c = RowOf(i), ColOf(i)
    for k = 1, 9 do
        local ri = Index(r, k)
        if ri ~= i and grid[ri] == v then return false end
        local ci = Index(k, c)
        if ci ~= i and grid[ci] == v then return false end
    end
    local br, bc = BoxStart(r), BoxStart(c)
    for rr = br, br + 2 do
        for cc = bc, bc + 2 do
            local bi = Index(rr, cc)
            if bi ~= i and grid[bi] == v then return false end
        end
    end
    return true
end

local function Candidates(grid, i)
    local list = {}
    for v = 1, 9 do
        if Logic.Allowed(grid, i, v) then table.insert(list, v) end
    end
    return list
end

-- the empty cell with the fewest candidates; nil when the grid is full,
-- false when some empty cell has none
local function MostConstrained(grid)
    local best, bestList = nil, nil
    for i = 1, 81 do
        if grid[i] == 0 then
            local list = Candidates(grid, i)
            local n = table.getn(list)
            if n == 0 then return false, nil end
            if best == nil or n < table.getn(bestList) then
                best, bestList = i, list
                if n == 1 then break end
            end
        end
    end
    return best, bestList
end

local function Shuffle(list, rand)
    for i = table.getn(list), 2, -1 do
        local j = rand(i)
        list[i], list[j] = list[j], list[i]
    end
    return list
end

-- fills every empty cell with a random valid number; true on success
function Logic.Fill(grid, rand)
    local i, list = MostConstrained(grid)
    if i == nil then return true end
    if i == false then return false end
    Shuffle(list, rand)
    for k = 1, table.getn(list) do
        grid[i] = list[k]
        if Logic.Fill(grid, rand) then return true end
    end
    grid[i] = 0
    return false
end

-- number of solutions, counting no further than `limit`. Leaves the grid as it was.
function Logic.CountSolutions(grid, limit)
    local i, list = MostConstrained(grid)
    if i == nil then return 1 end
    if i == false then return 0 end
    local count = 0
    for k = 1, table.getn(list) do
        grid[i] = list[k]
        count = count + Logic.CountSolutions(grid, limit - count)
        if count >= limit then break end
    end
    grid[i] = 0
    return count
end

-- Returns puzzle, solution and the number of clues left. `pause(k)` is called after
-- each of the 81 attempts to take a number out (the window passes one that waits).
function Logic.Generate(clues, rand, pause)
    local solution = {}
    for i = 1, 81 do solution[i] = 0 end
    Logic.Fill(solution, rand)
    local puzzle = {}
    for i = 1, 81 do puzzle[i] = solution[i] end
    local order = {}
    for i = 1, 81 do order[i] = i end
    Shuffle(order, rand)
    local left = 81
    for k = 1, 81 do
        if left <= clues then break end
        local i = order[k]
        local keep = puzzle[i]
        puzzle[i] = 0
        if Logic.CountSolutions(puzzle, 2) == 1 then
            left = left - 1
        else
            puzzle[i] = keep
        end
        if pause then pause(k) end
    end
    return puzzle, solution, left
end

-- set of cell indices whose number clashes with another in its row, column or box
function Logic.Conflicts(grid)
    local bad = {}
    for i = 1, 81 do
        local v = grid[i]
        if v ~= 0 and not Logic.Allowed(grid, i, v) then bad[i] = true end
    end
    return bad
end

function Logic.Solved(grid, solution)
    for i = 1, 81 do
        if grid[i] ~= solution[i] then return false end
    end
    return true
end

local function TimeText(seconds)
    seconds = math.floor(seconds)
    local m = math.floor(seconds / 60)
    local s = seconds - m * 60
    if s < 10 then return m .. ':0' .. s end
    return m .. ':' .. s
end
Logic.TimeText = TimeText

----------------------------------------------------------------------------
-- Keyboard: borrowed from the lobby's chat box while a square is picked
----------------------------------------------------------------------------

local function LobbyFn(name)
    local modules = rawget(_G, '__modules')
    local lobby = modules and modules['/lua/ui/lobby/lobby.lua']
    if lobby then return rawget(lobby, name) end
    return nil
end

local win = nil

local function TakeKeyboard()
    if not win or win.hasKeys then return end
    local fn = LobbyFn('NuggetsLobby_BorrowKeyboard')
    if fn then
        local ok, got = pcall(fn, win.hit)
        win.hasKeys = ok and got ~= false
        if not ok then WARN('NuggetsLobby: Sudoku could not take the keyboard: ' .. tostring(got)) end
    end
end

-- `lost`: another control has taken it already (OnKeyboardFocusChange)
local function GiveKeyboard(lost)
    if not win or not win.hasKeys then return end
    win.hasKeys = false
    local fn = LobbyFn('NuggetsLobby_ReturnKeyboard')
    if fn then
        local ok, err = pcall(fn, win.hit, lost)
        if not ok then WARN('NuggetsLobby: Sudoku could not return the keyboard: ' .. tostring(err)) end
    end
end

----------------------------------------------------------------------------
-- Window
----------------------------------------------------------------------------

local function Settings()
    local s = Prefs.GetFromCurrentProfile(PREF_GAME)
    if type(s) ~= 'table' then
        s = {}
        -- best times of the first version
        local old = Prefs.GetFromCurrentProfile(PREF_OLD)
        if type(old) == 'table' then
            s.best = {}
            for i = 1, table.getn(LEVELS) do
                local v = tonumber(old[LEVELS[i].name])
                if v and v > 0 then s.best[LEVELS[i].name] = v end
            end
        end
    end
    if type(s.level) ~= 'number' or not LEVELS[s.level] then s.level = 2 end
    if type(s.best) ~= 'table' then s.best = {} end
    return s
end

local function SaveSettings(s)
    Prefs.SetToCurrentProfile(PREF_GAME, s)
    SavePreferences()
end

-- the left of column n (or the top of row n) inside the board
local function Pos(n)
    return THICK + (n - 1) * (CELL + THIN) + floor((n - 1) / 3) * (THICK - THIN)
end

local function Note(i, d)
    local v = win.cells[i]
    if not v.notes then v.notes = {} end
    if not v.notes[d] then
        local sub = CELL / 3
        local k = d - 1
        local cx = v.x + (k - floor(k / 3) * 3) * sub + sub / 2
        local cy = v.y + floor(k / 3) * sub + sub / 2
        local label = UI.Label(win.board, tostring(d), 11, TXT_NOTE, UI.FONT_BOLD, 0, 0, 6)
        label.Left:Set(function() return win.board.Left() + floor(UI.S(cx) - label.Width() / 2) end)
        label.Top:Set(function() return win.board.Top() + floor(UI.S(cy) - label.Height() / 2) end)
        v.notes[d] = label
    end
    return v.notes[d]
end

local function DrawBoard()
    local grid = win.grid
    for i = 1, 81 do
        local v = win.cells[i]
        if not grid then
            UI.Col(v.bg, CELL_BG)
            UI.Show(v.num, false)
            if v.notes then for _, label in v.notes do UI.Show(label, false) end end
        end
    end
    if not grid then return end
    local bad = Logic.Conflicts(grid)
    local sel = win.selected
    local selValue, sr, sc, sbr, sbc = 0, nil, nil, nil, nil
    if sel then
        selValue = grid[sel]
        sr, sc = RowOf(sel), ColOf(sel)
        sbr, sbc = BoxStart(sr), BoxStart(sc)
    end
    for i = 1, 81 do
        local v = win.cells[i]
        local r, c = RowOf(i), ColOf(i)
        local color = CELL_BG
        if sel then
            if i == sel then
                color = SEL_BG
            elseif selValue ~= 0 and grid[i] == selValue then
                color = SAME_BG
            elseif r == sr or c == sc or (BoxStart(r) == sbr and BoxStart(c) == sbc) then
                color = PEER_BG
            end
        end
        if bad[i] and win.puzzle[i] == 0 and i ~= sel then color = BAD_BG end
        UI.Col(v.bg, color)
        local value = grid[i]
        if value == 0 then
            UI.Show(v.num, false)
        else
            UI.Txt(v.num, value)
            if bad[i] and win.puzzle[i] == 0 then
                UI.Col(v.num, TXT_BAD)
            elseif win.puzzle[i] ~= 0 then
                UI.Col(v.num, TXT_GIVEN)
            else
                UI.Col(v.num, TXT_ENTRY)
            end
            UI.Show(v.num, true)
        end
        local marks = win.notes[i]
        if marks and value == 0 then
            for d = 1, 9 do
                if marks[d] then
                    local label = Note(i, d)
                    -- the mark of the picked number stands out
                    if selValue ~= 0 and d == selValue then UI.Col(label, TXT_ENTRY) else UI.Col(label, TXT_NOTE) end
                    UI.Show(label, true)
                elseif v.notes and v.notes[d] then
                    UI.Show(v.notes[d], false)
                end
            end
        elseif v.notes then
            for _, label in v.notes do UI.Show(label, false) end
        end
    end
end

local function TimeNow()
    if not win.startedAt then return 0 end
    if win.finishedAt then return win.finishedAt - win.startedAt end
    return CurrentTime() - win.startedAt
end

local function DrawPanel()
    local grid = win.grid
    for d = 1, 9 do
        local btn = win.pad[d]
        local left = 9
        if grid then
            for i = 1, 81 do if grid[i] == d then left = left - 1 end end
        end
        if left <= 0 then
            UI.Txt(btn.count, 'all placed')
            btn:SetStyle('ghost')
        else
            UI.Txt(btn.count, left .. ' left')
            btn:SetStyle('normal')
        end
        btn:SetEnabled(win.state == 'playing')
    end
    local playing = win.state == 'playing'
    win.undoBtn:SetEnabled(playing and table.getn(win.undo) > 0)
    win.eraseBtn:SetEnabled(playing)
    win.hintBtn:SetEnabled(playing)
    win.notesBtn:SetEnabled(playing)
    if win.notesOn then
        win.notesBtn:SetStyle('gold')
        win.notesBtn:SetLabel('Notes: on')
    else
        win.notesBtn:SetStyle('normal')
        win.notesBtn:SetLabel('Notes: off')
    end
    if win.hints > 0 then
        UI.Txt(win.hintText, 'Hints used: ' .. win.hints)
    else
        UI.Txt(win.hintText, '')
    end
end

local function DrawHeader()
    local level = LEVELS[win.level]
    win.levelStep:SetValue(level.name)
    UI.Txt(win.timeText, Logic.TimeText(TimeNow()))
    local best = Settings().best[level.name]
    if best then UI.Txt(win.bestText, 'Best ' .. Logic.TimeText(best)) else UI.Txt(win.bestText, '') end
end

local function ShowOverlay()
    local state = win.state
    local on = state == 'making' or state == 'solved'
    UI.Show(win.overlay, on)
    if not on then return end
    win.againBtn:SetShown(state == 'solved')
    if state == 'making' then
        UI.Txt(win.ovTitle, 'Sudoku')
        UI.Col(win.ovTitle, C.text)
        UI.Txt(win.ovLine, 'Making a ' .. LEVELS[win.level].name .. ' puzzle...')
    else
        UI.Txt(win.ovTitle, 'Solved!')
        UI.Col(win.ovTitle, C.good)
        local line = LEVELS[win.level].name .. ' in ' .. Logic.TimeText(TimeNow())
        if win.newBest then line = line .. '  -  a new best!' end
        if win.hints > 0 then
            local h = win.hints .. ' hint'
            if win.hints ~= 1 then h = h .. 's' end
            line = line .. '  (' .. h .. ')'
        end
        UI.Txt(win.ovLine, line)
    end
end

local function Redraw()
    DrawBoard()
    DrawPanel()
    DrawHeader()
    ShowOverlay()
end

local function CopyNotes(i)
    local marks = win.notes[i]
    if not marks then return nil end
    local copy = {}
    for d = 1, 9 do copy[d] = marks[d] end
    return copy
end

local function Finish()
    win.state = 'solved'
    win.finishedAt = CurrentTime()
    win.selected = nil
    GiveKeyboard()
    local s = Settings()
    local name = LEVELS[win.level].name
    local t = floor(TimeNow())
    -- a time with hints does not count as a best
    if win.hints == 0 and (not s.best[name] or t < s.best[name]) then
        s.best[name] = t
        SaveSettings(s)
        win.newBest = true
    end
    UI.PlayCue('UI_END_Game_Victory')
end

-- puts value v (0 clears) in square i, with an undo step
local function Put(i, v)
    if win.puzzle[i] ~= 0 then return false end
    local old = win.grid[i]
    if old == v and not (v == 0 and win.notes[i]) then return false end
    local step = { i = i, v = old, notes = CopyNotes(i), cleared = {} }
    win.grid[i] = v
    win.notes[i] = nil
    if v ~= 0 then
        -- the number leaves the pencil marks of its row, column and box
        local r, c = RowOf(i), ColOf(i)
        local br, bc = BoxStart(r), BoxStart(c)
        for j = 1, 81 do
            local rj, cj = RowOf(j), ColOf(j)
            if j ~= i and (rj == r or cj == c or (BoxStart(rj) == br and BoxStart(cj) == bc)) then
                local marks = win.notes[j]
                if marks and marks[v] then
                    marks[v] = nil
                    table.insert(step.cleared, j)
                end
            end
        end
    end
    table.insert(win.undo, step)
    if v ~= 0 and Logic.Solved(win.grid, win.solution) then Finish() end
    return true
end

local function ToggleNote(i, d)
    if win.puzzle[i] ~= 0 or win.grid[i] ~= 0 then return false end
    table.insert(win.undo, { i = i, v = 0, notes = CopyNotes(i), cleared = {} })
    local marks = win.notes[i] or {}
    if marks[d] then marks[d] = nil else marks[d] = true end
    win.notes[i] = marks
    return true
end

local function Number(d)
    if win.state ~= 'playing' or not win.selected then return end
    local done
    if win.notesOn then done = ToggleNote(win.selected, d) else done = Put(win.selected, d) end
    if done then UI.PlayCue('UI_Opt_Mini_Button_Click') end
    Redraw()
end

local function Erase()
    if win.state ~= 'playing' or not win.selected then return end
    Put(win.selected, 0)
    Redraw()
end

local function Undo()
    if win.state ~= 'playing' then return end
    local step = table.remove(win.undo)
    if not step then return end
    -- the number that comes out goes back into the pencil marks it cleared
    local placed = win.grid[step.i]
    win.grid[step.i] = step.v
    win.notes[step.i] = step.notes
    for k = 1, table.getn(step.cleared) do
        local j = step.cleared[k]
        win.notes[j] = win.notes[j] or {}
        win.notes[j][placed] = true
    end
    win.selected = step.i
    Redraw()
end

local function Hint()
    if win.state ~= 'playing' then return end
    local target = nil
    local sel = win.selected
    if sel and win.puzzle[sel] == 0 and win.grid[sel] ~= win.solution[sel] then
        target = sel
    else
        local list = {}
        for i = 1, 81 do
            if win.grid[i] ~= win.solution[i] then table.insert(list, i) end
        end
        if table.getn(list) > 0 then target = list[math.random(1, table.getn(list))] end
    end
    if not target then return end
    win.hints = win.hints + 1
    win.selected = target
    Put(target, win.solution[target])
    UI.PlayCue('UI_Opt_Mini_Button_Click')
    Redraw()
end

local function Select(i)
    if win.state ~= 'playing' then return end
    win.selected = i
    DrawBoard()
end

local function CellAt(x, y)
    local bx = (x - win.board.Left()) / UI.S(1)
    local by = (y - win.board.Top()) / UI.S(1)
    local r, c = nil, nil
    for n = 1, 9 do
        local p = Pos(n)
        if bx >= p - 1 and bx < p + CELL + 1 then c = n end
        if by >= p - 1 and by < p + CELL + 1 then r = n end
    end
    if r and c then return Index(r, c) end
    return nil
end

local function OnKey(event)
    local code = event.KeyCode
    if win.state ~= 'playing' then
        if code == KEY_ESCAPE then GiveKeyboard() return true end
        return false
    end
    if KEY_DIGIT[code] then
        Number(KEY_DIGIT[code])
        return true
    elseif KEY_CLEAR[code] then
        Erase()
        return true
    elseif KEY_MOVE[code] then
        local sel = win.selected or 41
        local r = RowOf(sel) + KEY_MOVE[code][1]
        local c = ColOf(sel) + KEY_MOVE[code][2]
        if r < 1 then r = 9 end
        if r > 9 then r = 1 end
        if c < 1 then c = 9 end
        if c > 9 then c = 1 end
        Select(Index(r, c))
        return true
    elseif code == KEY_NOTES or code == KEY_NOTES + 32 then
        win.notesOn = not win.notesOn
        DrawPanel()
        return true
    elseif code == KEY_UNDO and event.Modifiers and event.Modifiers.Ctrl then
        Undo()
        return true
    elseif code == KEY_ESCAPE then
        GiveKeyboard()
        return true
    end
    return false
end

local function NewPuzzle(level)
    win.level = level
    local s = Settings()
    if s.level ~= level then
        s.level = level
        SaveSettings(s)
    end
    win.token = win.token + 1
    local token = win.token
    win.state = 'making'
    win.selected = nil
    win.grid = nil
    win.notes = {}
    win.undo = {}
    win.hints = 0
    win.newBest = false
    win.startedAt = nil
    win.finishedAt = nil
    Redraw()
    local frame = win.frame
    ForkThread(function()
        local made, answer = Logic.Generate(LEVELS[level].clues, function(n) return math.random(1, n) end, function(k)
            if k - floor(k / 3) * 3 == 0 then WaitSeconds(0.01) end
        end)
        if not win or win.frame ~= frame or win.token ~= token then return end
        win.puzzle = made
        win.solution = answer
        win.grid = {}
        for i = 1, 81 do win.grid[i] = made[i] end
        win.state = 'playing'
        win.startedAt = CurrentTime()
        Redraw()
    end)
end

local function Started()
    if not win.grid or win.state ~= 'playing' then return false end
    for i = 1, 81 do
        if win.grid[i] ~= win.puzzle[i] then return true end
    end
    return false
end

-- a new puzzle, asking first when this one has numbers in it
local function AskNew(level)
    if Started() then
        UI.Confirm(win.frame, 'Start a new puzzle? This one will be lost.', 'NEW PUZZLE', 'KEEP PLAYING', function()
            if win then NewPuzzle(level) end
        end, 'primary')
    else
        NewPuzzle(level)
    end
end

-- a button with a picture above its label
local function ActionButton(parent, icon, label, x, y, fn)
    local btn = UI.Button(parent, label, 'normal', x, y, 72, 70, fn, 11, 8)
    btn.label.Top:Set(function() return btn.Top() + UI.S(48) end)
    btn.icon = UI.Image(btn, ART .. icon, 20, 10, 32, 32, 3)
    return btn
end

-- Build is split in parts: a function in FA's Lua may use at most 32 variables of the
-- functions around it (upvalues).

-- the bar above the board
local function BuildBar(body)
    UI.Rect(body, C.bg2, 0, 0, W, 54, 1)
    UI.Rect(body, C.line, 0, 54, W, 1, 2)
    win.levelStep = UI.Stepper(body, 12, 14, 150, function(dir)
        local n = win.level + dir
        if n < 1 then n = table.getn(LEVELS) end
        if n > table.getn(LEVELS) then n = 1 end
        AskNew(n)
    end, 8)
    local mid = BX + floor(BOARD / 2)
    UI.Image(body, ROOT .. 'art/mines/clock_icon.png', mid - 44, 13, 28, 28, 3)
    win.timeText = UI.Label(body, '', 18, C.text, UI.FONT_BIG, mid - 10, 15, 6)
    win.bestText = UI.Label(body, '', 11, C.dim, UI.FONT, 0, 19, 6)
    UI.RightAt(win.bestText, body, W - 122)
    UI.Button(body, 'NEW GAME', 'primary', W - 112, 12, 100, 30, function() AskNew(win.level) end, 12, 8)

end

-- the board: dark lines round the boxes, light ones between the squares
local function BuildBoard(body)
    local board = UI.NewGroup(body, BX, BY, BOARD, BOARD, 2)
    win.board = board
    UI.Rect(board, LINE_THICK, 0, 0, BOARD, BOARD, 1)
    for b = 0, 2 do
        for a = 0, 2 do
            local x, y = Pos(a * 3 + 1), Pos(b * 3 + 1)
            UI.Rect(board, LINE_THIN, x, y, 3 * CELL + 2 * THIN, 3 * CELL + 2 * THIN, 2)
        end
    end
    for i = 1, 81 do
        local v = { x = Pos(ColOf(i)), y = Pos(RowOf(i)) }
        v.bg = UI.Rect(board, CELL_BG, v.x, v.y, CELL, CELL, 3)
        v.num = UI.Label(board, '', 26, TXT_GIVEN, UI.FONT_BOLD, 0, 0, 6)
        local num, cx, cy = v.num, v.x, v.y
        num.Left:Set(function() return board.Left() + UI.S(cx) + floor((UI.S(CELL) - num.Width()) / 2) end)
        num.Top:Set(function() return board.Top() + UI.S(cy) + floor((UI.S(CELL) - num.Height()) / 2) end)
        win.cells[i] = v
    end
    local hit = Bitmap(body)
    hit:SetSolidColor('00000000')
    UI.Place(hit, body, BX, BY, BOARD, BOARD)
    UI.Over(hit, body, 12)
    win.hit = hit
    hit.HandleEvent = function(self, event)
        local t = event.Type
        if t == 'ButtonPress' or t == 'ButtonDClick' then
            local i = CellAt(event.MouseX, event.MouseY)
            if i and win.state == 'playing' then
                Select(i)
                TakeKeyboard()
                if event.Modifiers.Right then Erase() end
            end
            return true
        elseif t == 'KeyDown' then
            local ok, handled = pcall(OnKey, event)
            if not ok then WARN('NuggetsLobby: Sudoku keys failed: ' .. tostring(handled)) end
            return ok and handled
        end
        return false
    end
    -- Another control took the keyboard: a click into the chat box (or a search box). The
    -- borrow ends there, so the lobby gets it back as lost (the chat box takes it back again
    -- whenever it loses it; without this it stayed switched off). A click on anything else only
    -- calls OnLoseKeyboardFocus and leaves the field the keyboard (FA's control.lua).
    hit.OnKeyboardFocusChange = function(self)
        if win and win.hit == self and win.hasKeys then GiveKeyboard(true) end
    end
    local oldOnDestroy = hit.OnDestroy
    hit.OnDestroy = function(self)
        if win and win.hit == self then GiveKeyboard() end
        if oldOnDestroy then oldOnDestroy(self) end
    end

end

-- the panel on the right: tools, then the numbers
local function BuildPanel(body)
    win.undoBtn = ActionButton(body, 'undo.png', 'Undo', PX, BY, Undo)
    win.eraseBtn = ActionButton(body, 'erase.png', 'Erase', PX + 80, BY, Erase)
    win.notesBtn = ActionButton(body, 'notes.png', 'Notes: off', PX + 160, BY, function()
        win.notesOn = not win.notesOn
        DrawPanel()
    end)
    win.hintBtn = ActionButton(body, 'hint.png', 'Hint', PX + 240, BY, Hint)
    for d = 1, 9 do
        local k = d - 1
        local x = PX + (k - floor(k / 3) * 3) * 107
        local y = BY + 84 + floor(k / 3) * 95
        local digit = d
        local btn = UI.Button(body, tostring(d), 'normal', x, y, 98, 86, function() Number(digit) end, 30, 8)
        btn.label:SetFont(UI.FONT_BIG, 30)
        btn.label.Top:Set(function() return btn.Top() + UI.S(14) end)
        btn.count = UI.Label(btn, '', 11, C.dim, UI.FONT, 0, 62, 3)
        UI.CenterX(btn.count, btn, 0, 98)
        win.pad[d] = btn
    end
    win.hintText = UI.Label(body, '', 12, C.dim, UI.FONT, PX, BY + 382, 6)
    UI.Label(body, 'Click a square, then a number.', 12, C.dim, UI.FONT, PX, BY + 410, 6)
    UI.Label(body, 'Keys: 1-9, arrows, Delete, N for notes,', 12, C.faint, UI.FONT, PX, BY + 430, 6)
    UI.Label(body, 'Ctrl+Z to undo, Escape to type in the chat.', 12, C.faint, UI.FONT, PX, BY + 448, 6)

end

-- the message over the board
local function BuildOverlay(body)
    win.overlay = UI.NewGroup(body, 0, 0, W, H - 37, 20)
    local ow, oh = 360, 136
    local ox, oy = BX + floor((BOARD - ow) / 2), BY + floor((BOARD - oh) / 2)
    UI.Panel(win.overlay, ox, oy, ow, oh, C.panelHi, C.accent, 2)
    win.ovTitle = UI.Label(win.overlay, '', 26, C.text, UI.FONT_BIG, 0, oy + 14, 6)
    UI.CenterX(win.ovTitle, win.overlay, ox, ow)
    win.ovLine = UI.Label(win.overlay, '', 13, C.text, UI.FONT, 0, oy + 56, 6)
    UI.CenterX(win.ovLine, win.overlay, ox, ow)
    win.againBtn = UI.Button(win.overlay, 'PLAY AGAIN', 'primary', ox + floor((ow - 150) / 2), oy + 86, 150, 34, function()
        NewPuzzle(win.level)
    end, 13, 8)
end

local function Build(parent)
    local s = Settings()
    win = { parent = parent, level = s.level, cells = {}, pad = {}, notes = {}, undo = {}, hints = 0,
            token = 0, state = 'making', hasKeys = false }
    local frame = UI.Frame(parent, 'Sudoku', PREF_WINDOW, W, H, function() CloseWindow() end)
    win.frame = frame
    local body = frame.body
    BuildBar(body)
    BuildBoard(body)
    BuildPanel(body)
    BuildOverlay(body)

    pcall(function() math.randomseed(floor(GetSystemTimeSeconds() * 1000)) end)
    NewPuzzle(win.level)
    local frameRef = frame
    ForkThread(function()
        while win and win.frame == frameRef and not IsDestroyed(frameRef) do
            if win.state == 'playing' then DrawHeader() end
            WaitSeconds(0.25)
        end
    end)
end

--- Opens the Sudoku window on `parent` (the lobby's minigame layer), or brings the open one up.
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
        GiveKeyboard()
        local frame = win.frame
        win = nil
        frame:Destroy()
    end
    win = nil
end
