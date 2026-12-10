-- Nuggets custom lobby: Snake (singleplayer).
--
-- Arrow keys or WASD steer, Space pauses, Escape pauses and gives the keyboard back to the
-- chat. Eat the apples to grow; hitting a wall or yourself ends the run. Three board sizes
-- and three speeds, a best score for each pair.
-- The lobby normally keeps the keyboard on its chat box; while a run is going the board
-- borrows it (NuggetsLobby_BorrowKeyboard in the lobby) and gives it back when the run ends,
-- pauses or the window closes. With "Steer with the mouse" on, the snake turns toward the
-- cursor instead.
-- Moves on wall-clock time from the board's frame updates (CurrentTime).

local Bitmap = import('/lua/maui/bitmap.lua').Bitmap
local Prefs  = import('/lua/user/prefs.lua')

-- this file's folder, wherever the lobby loads the games from (the mod's games folder,
-- or /nuggetslobby/ with the launch wrapper)
local ROOT = string.gsub(__moduleinfo.name, '[^/]*$', '')
local UI   = import(ROOT .. 'ui.lua')
local ART  = ROOT .. 'art/snake/'
local C    = UI.COLORS

local floor = math.floor

local PREF_GAME   = 'NuggetsLobby_Snake_v2'
local PREF_WINDOW = 'NuggetsLobby_SnakeWin_v2'

SIZES = {
    { key = 'small',  name = 'Small',  w = 10, h = 9 },
    { key = 'normal', name = 'Normal', w = 17, h = 15 },
    { key = 'large',  name = 'Large',  w = 24, h = 21 },
}
SPEEDS = {
    { key = 'slow',   name = 'Slow',   start = 0.19, fastest = 0.11 },
    { key = 'normal', name = 'Normal', start = 0.14, fastest = 0.075 },
    { key = 'fast',   name = 'Fast',   start = 0.095, fastest = 0.05 },
}
local FASTER   = 0.002     -- each apple makes moves this much quicker
local BOARD_W  = 560
local BOARD_H  = 480

local GRASS    = { 'ffaad751', 'ffa2d149' }
local EDGE     = 'ff578a34'
local HEAD_COL = { 78, 124, 246 }    -- the body gets a little darker toward the tail
local TAIL_COL = { 40, 78, 190 }
local DEAD_COL = 'ff6f7f99'

local UP, DOWN, LEFT, RIGHT = 1, 2, 3, 4
local DR = { -1, 1, 0, 0 }
local DC = { 0, 0, -1, 1 }
local OPPOSITE = { DOWN, UP, RIGHT, LEFT }
local DIR_NAME = { 'up', 'down', 'left', 'right' }

-- UI key events carry the engine's own key codes: the arrows are 316 to 319 (left, up, right,
-- down). 37 to 40 are the Windows codes, kept in case an event ever carries those.
local KEYS = { [317] = UP, [38] = UP, [87] = UP, [319] = DOWN, [40] = DOWN, [83] = DOWN,
               [316] = LEFT, [37] = LEFT, [65] = LEFT, [318] = RIGHT, [39] = RIGHT, [68] = RIGHT }
local KEY_SPACE  = 32
local KEY_ESCAPE = 27

----------------------------------------------------------------------------
-- Rules (no UI). Cells are r = 1..h (rows), c = 1..w (columns).
----------------------------------------------------------------------------

Logic = {}

-- rand(n) returns a whole number from 1 to n
function Logic.New(w, h, rand)
    local g = {
        w = w, h = h, snake = {}, occupied = {}, dir = RIGHT, queue = {},
        alive = true, score = 0, rand = rand or math.random,
    }
    for r = 1, h do g.occupied[r] = {} end
    local mr = floor(h / 2) + 1
    local mc = floor(w / 3) + 1
    for i = 0, 2 do
        local seg = { r = mr, c = mc - i }
        table.insert(g.snake, seg)
        g.occupied[seg.r][seg.c] = true
    end
    -- the first apple straight ahead, like the classic
    if mc + floor(w / 3) <= w then
        g.food = { r = mr, c = mc + floor(w / 3) }
    else
        Logic.PlaceFood(g)
    end
    return g
end

function Logic.PlaceFood(g)
    local free = {}
    for r = 1, g.h do
        for c = 1, g.w do
            if not g.occupied[r][c] then table.insert(free, { r = r, c = c }) end
        end
    end
    local n = table.getn(free)
    if n == 0 then
        g.food = nil
    else
        g.food = free[g.rand(n)]
    end
end

-- Queues a turn. Up to two turns wait, so a quick double press is not lost; turning
-- back into yourself and repeating the current direction are ignored.
function Logic.Turn(g, dir)
    local n = table.getn(g.queue)
    local last = g.queue[n] or g.dir
    if dir == last or dir == OPPOSITE[last] or n >= 2 then return false end
    table.insert(g.queue, dir)
    return true
end

-- One move. Returns 'move', 'eat', 'win' or 'dead'.
function Logic.Step(g)
    if not g.alive then return 'dead' end
    if table.getn(g.queue) > 0 then
        g.dir = table.remove(g.queue, 1)
    end
    local head = g.snake[1]
    local nr = head.r + DR[g.dir]
    local nc = head.c + DC[g.dir]
    if nr < 1 or nr > g.h or nc < 1 or nc > g.w then
        g.alive = false
        return 'dead'
    end
    local eating = g.food ~= nil and nr == g.food.r and nc == g.food.c
    -- the tail moves away first, so following your own tail is allowed
    local tail = nil
    if not eating then
        tail = table.remove(g.snake)
        g.occupied[tail.r][tail.c] = nil
    end
    if g.occupied[nr][nc] then
        g.alive = false
        if tail then
            table.insert(g.snake, tail)
            g.occupied[tail.r][tail.c] = true
        end
        return 'dead'
    end
    table.insert(g.snake, 1, { r = nr, c = nc })
    g.occupied[nr][nc] = true
    if eating then
        g.score = g.score + 1
        Logic.PlaceFood(g)
        if g.food == nil then
            g.alive = false
            return 'win'
        end
        return 'eat'
    end
    return 'move'
end

function Logic.StepTime(speed, score)
    return math.max(speed.fastest, speed.start - score * FASTER)
end

-- The direction from the head toward a point given in cells (row, column; the centre
-- of cell r is r). Never straight back; nil when the point is on the head.
function Logic.Toward(g, pr, pc)
    local head = g.snake[1]
    local dr = pr - head.r
    local dc = pc - head.c
    if math.abs(dr) < 0.5 and math.abs(dc) < 0.5 then return nil end
    local primary, secondary
    if math.abs(dc) >= math.abs(dr) then
        if dc > 0 then primary = RIGHT else primary = LEFT end
        if dr > 0 then secondary = DOWN else secondary = UP end
    else
        if dr > 0 then primary = DOWN else primary = UP end
        if dc > 0 then secondary = RIGHT else secondary = LEFT end
    end
    if primary == OPPOSITE[g.dir] then return secondary end
    return primary
end

----------------------------------------------------------------------------
-- Keyboard: borrowed from the lobby's chat box during a run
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
        if not ok then WARN('NuggetsLobby: Snake could not take the keyboard: ' .. tostring(got)) end
    end
end

-- `lost`: another control has taken it already (OnKeyboardFocusChange)
local function GiveKeyboard(lost)
    if not win or not win.hasKeys then return end
    win.hasKeys = false
    local fn = LobbyFn('NuggetsLobby_ReturnKeyboard')
    if fn then
        local ok, err = pcall(fn, win.hit, lost)
        if not ok then WARN('NuggetsLobby: Snake could not return the keyboard: ' .. tostring(err)) end
    end
end

----------------------------------------------------------------------------
-- Window
----------------------------------------------------------------------------

local function Settings()
    local s = Prefs.GetFromCurrentProfile(PREF_GAME)
    if type(s) ~= 'table' then s = {} end
    if type(s.size) ~= 'number' or not SIZES[s.size] then s.size = 2 end
    if type(s.speed) ~= 'number' or not SPEEDS[s.speed] then s.speed = 2 end
    if type(s.best) ~= 'table' then s.best = {} end
    s.mouse = s.mouse == true
    return s
end

local function SaveSettings(s)
    Prefs.SetToCurrentProfile(PREF_GAME, s)
    SavePreferences()
end

local function BestKey(s)
    return SIZES[s.size].key .. '_' .. SPEEDS[s.speed].key
end

local function Hex(v)
    return string.format('%02x', math.max(0, math.min(255, floor(v + 0.5))))
end

local function BodyColor(k, n)
    if not win.game.alive and not win.won then return DEAD_COL end
    local t = 0
    if n > 1 then t = (k - 1) / (n - 1) end
    -- eight shades are plenty, and most segments keep theirs from one move to the next
    t = floor(t * 7 + 0.5) / 7
    return 'ff' .. Hex(HEAD_COL[1] + (TAIL_COL[1] - HEAD_COL[1]) * t)
        .. Hex(HEAD_COL[2] + (TAIL_COL[2] - HEAD_COL[2]) * t)
        .. Hex(HEAD_COL[3] + (TAIL_COL[3] - HEAD_COL[3]) * t)
end

local function CellIndex(r, c) return (r - 1) * win.game.w + c end

-- the snake's squares and the bridges between them are made when first needed
local function Seg(i)
    local v = win.cells[i]
    if not v.seg then
        local p = win.pad
        v.seg = UI.Rect(win.board, 'ffffffff', v.x + p, v.y + p, win.cell - 2 * p, win.cell - 2 * p, 3)
    end
    return v.seg
end

-- kind 'r': between cell i and the one to its right; 'd': between i and the one below
local function Bridge(i, kind)
    local v = win.cells[i]
    local key = 'b' .. kind
    if not v[key] then
        local p, s = win.pad, win.cell
        if kind == 'r' then
            v[key] = UI.Rect(win.board, 'ffffffff', v.x + s - p, v.y + p, 2 * p, s - 2 * p, 3)
        else
            v[key] = UI.Rect(win.board, 'ffffffff', v.x + p, v.y + s - p, s - 2 * p, 2 * p, 3)
        end
    end
    return v[key]
end

local function DrawSnake()
    local g = win.game
    local n = table.getn(g.snake)
    local segs, bridges = {}, {}
    for k = 1, n do
        local s = g.snake[k]
        local i = CellIndex(s.r, s.c)
        local color = BodyColor(k, n)
        segs[i] = true
        local seg = Seg(i)
        UI.Col(seg, color)
        UI.Show(seg, true)
        local nxt = g.snake[k + 1]
        if nxt then
            local kind, owner
            if nxt.r == s.r then
                kind = 'r'
                owner = CellIndex(s.r, math.min(s.c, nxt.c))
            else
                kind = 'd'
                owner = CellIndex(math.min(s.r, nxt.r), s.c)
            end
            local b = Bridge(owner, kind)
            bridges[owner .. kind] = b
            UI.Col(b, color)
            UI.Show(b, true)
        end
    end
    for i, _ in win.segs do
        if not segs[i] then UI.Show(win.cells[i].seg, false) end
    end
    for key, b in win.bridges do
        if not bridges[key] then UI.Show(b, false) end
    end
    win.segs = segs
    win.bridges = bridges
    -- the eyes on the head, looking where it goes
    local head = g.snake[1]
    local hv = win.cells[CellIndex(head.r, head.c)]
    local name = 'eyes_'
    if not g.alive and not win.won then name = 'dead_' end
    UI.Tex(win.eyes, ART .. name .. DIR_NAME[g.dir] .. '.png')
    UI.Place(win.eyes, win.board, hv.x, hv.y)
    UI.Show(win.eyes, true)
    -- the apple
    if g.food then
        local fv = win.cells[CellIndex(g.food.r, g.food.c)]
        local m = floor(win.cell * 0.06)
        UI.Place(win.apple, win.board, fv.x + m, fv.y + m)
        UI.Show(win.apple, true)
    else
        UI.Show(win.apple, false)
    end
end

local function DrawHeader()
    local s = Settings()
    win.sizeStep:SetValue(SIZES[win.size].name)
    win.speedStep:SetValue(SPEEDS[win.speed].name)
    UI.Txt(win.scoreText, win.game.score)
    UI.Txt(win.bestText, s.best[BestKey(s)] or 0)
end

local function ShowOverlay()
    local state = win.state
    local on = state ~= 'running'
    UI.Show(win.overlay, on)
    if not on then return end
    win.playBtn:SetShown(state == 'over')
    if state == 'ready' then
        UI.Txt(win.ovTitle, 'Snake')
        UI.Col(win.ovTitle, C.text)
        UI.Txt(win.ovLine, 'Click the board to start.')
        UI.Txt(win.ovLine2, 'Arrow keys or WASD steer, Space pauses.')
    elseif state == 'paused' then
        UI.Txt(win.ovTitle, 'Paused')
        UI.Col(win.ovTitle, C.text)
        UI.Txt(win.ovLine, 'Click the board to go on.')
        UI.Txt(win.ovLine2, '')
    else
        local apples = win.game.score .. ' apple'
        if win.game.score ~= 1 then apples = apples .. 's' end
        if win.won then
            UI.Txt(win.ovTitle, 'You filled the board!')
            UI.Col(win.ovTitle, C.good)
        else
            UI.Txt(win.ovTitle, 'Game over')
            UI.Col(win.ovTitle, C.bad)
        end
        if win.newBest then
            UI.Txt(win.ovLine, apples .. '  -  a new best!')
        else
            UI.Txt(win.ovLine, apples)
        end
        UI.Txt(win.ovLine2, '')
    end
    if win.mouseSteer and state == 'ready' then UI.Txt(win.ovLine2, 'The snake follows the mouse; Space pauses.') end
end

local function Start()
    if win.state == 'over' then
        win.game = Logic.New(SIZES[win.size].w, SIZES[win.size].h)
        win.won = false
        win.newBest = false
        DrawSnake()
        DrawHeader()
    end
    win.state = 'running'
    win.nextAt = CurrentTime() + Logic.StepTime(SPEEDS[win.speed], win.game.score)
    TakeKeyboard()
    ShowOverlay()
end

local function Pause(release)
    if win.state ~= 'running' then return end
    win.state = 'paused'
    if release then GiveKeyboard() end
    ShowOverlay()
end

local function End(won)
    win.state = 'over'
    win.won = won
    win.overAt = CurrentTime()
    GiveKeyboard()
    local s = Settings()
    local key = BestKey(s)
    if win.game.score > (s.best[key] or 0) then
        s.best[key] = win.game.score
        SaveSettings(s)
        win.newBest = true
    end
    if won then UI.PlayCue('UI_END_Game_Victory') else UI.PlayCue('UI_Menu_Error_01') end
    DrawSnake()
    DrawHeader()
    ShowOverlay()
end

local function SteerToMouse()
    if not win.mouseSteer or win.mouseX == nil then return end
    local size = UI.S(win.cell)
    local pr = (win.mouseY - win.board.Top()) / size + 0.5
    local pc = (win.mouseX - win.board.Left()) / size + 0.5
    local g = win.game
    local dir = Logic.Toward(g, pr, pc)
    g.queue = {}
    if dir ~= nil and dir ~= g.dir then
        table.insert(g.queue, dir)
    end
end

local function Step()
    SteerToMouse()
    local result = Logic.Step(win.game)
    if result == 'dead' then
        End(false)
    elseif result == 'win' then
        End(true)
    else
        if result == 'eat' then
            UI.PlayCue('UI_Opt_Mini_Button_Click')
            DrawHeader()
        end
        DrawSnake()
    end
end

local function OnKey(event)
    local code = event.KeyCode
    if KEYS[code] then
        if win.state == 'running' and not win.mouseSteer then Logic.Turn(win.game, KEYS[code]) end
        return true
    elseif code == KEY_SPACE then
        if win.state == 'running' then
            Pause(false)
        elseif win.state ~= 'over' then
            Start()
        end
        return true
    elseif code == KEY_ESCAPE then
        if win.state == 'running' then Pause(true) else GiveKeyboard() end
        return true
    end
    return false
end

local Build

local function Rebuild(changes)
    local parent = win and win.parent
    local s = Settings()
    for key, value in changes do s[key] = value end
    SaveSettings(s)
    if win and not IsDestroyed(win.frame) then
        GiveKeyboard()
        local frame = win.frame
        win = nil
        frame:Destroy()
    end
    if parent and not IsDestroyed(parent) then Build(parent) end
end

local function Cycle(value, dir, count)
    value = value + dir
    if value < 1 then value = count end
    if value > count then value = 1 end
    return value
end

Build = function(parent)
    local s = Settings()
    local size = SIZES[s.size]
    local cell = floor(math.min(BOARD_W / size.w, BOARD_H / size.h))
    if cell > 48 then cell = 48 end
    local bw, bh = cell * size.w, cell * size.h
    local W = math.max(bw + 28, 540)
    local H = 37 + 62 + bh + 4 + 44
    win = { parent = parent, size = s.size, speed = s.speed, cell = cell, cells = {}, segs = {}, bridges = {},
            pad = math.max(2, floor(cell * 0.12)), state = 'ready', mouseSteer = s.mouse, hasKeys = false }
    local frame = UI.Frame(parent, 'Snake', PREF_WINDOW, W, H, function() CloseWindow() end)
    win.frame = frame
    local body = frame.body
    win.game = Logic.New(size.w, size.h)

    -- the bar above the board
    UI.Rect(body, C.bg2, 0, 0, W, 54, 1)
    UI.Rect(body, C.line, 0, 54, W, 1, 2)
    UI.Label(body, 'Board', 12, C.dim, UI.FONT, 12, 20, 6)
    win.sizeStep = UI.Stepper(body, 56, 14, 110, function(dir)
        Rebuild({ size = Cycle(win.size, dir, table.getn(SIZES)) })
    end, 8)
    UI.Label(body, 'Speed', 12, C.dim, UI.FONT, 180, 20, 6)
    win.speedStep = UI.Stepper(body, 224, 14, 110, function(dir)
        Rebuild({ speed = Cycle(win.speed, dir, table.getn(SPEEDS)) })
    end, 8)
    UI.Image(body, ART .. 'apple_icon.png', W - 186, 13, 28, 28, 3)
    win.scoreText = UI.Label(body, '', 18, C.text, UI.FONT_BIG, W - 152, 15, 6)
    UI.Image(body, ART .. 'trophy.png', W - 96, 13, 28, 28, 3)
    win.bestText = UI.Label(body, '', 18, C.accent, UI.FONT_BIG, W - 62, 15, 6)

    -- the board: grass in two shades with a darker edge
    local bx = floor((W - bw) / 2)
    UI.Rect(body, EDGE, bx - 4, 58, bw + 8, bh + 8, 1)
    local board = UI.NewGroup(body, bx, 62, bw, bh, 2)
    win.board = board
    for r = 1, size.h do
        for c = 1, size.w do
            local i = (r - 1) * size.w + c
            local v = { x = (c - 1) * cell, y = (r - 1) * cell }
            local k = r + c
            v.bg = UI.Rect(board, GRASS[k - floor(k / 2) * 2 + 1], v.x, v.y, cell, cell, 1)
            win.cells[i] = v
        end
    end
    win.apple = UI.Image(board, ART .. 'apple.png', 0, 0, cell - 2 * floor(cell * 0.06), cell - 2 * floor(cell * 0.06), 5)
    win.eyes = UI.Image(board, ART .. 'eyes_right.png', 0, 0, cell, cell, 6)

    -- the mouse and the keyboard
    local hit = Bitmap(body)
    hit:SetSolidColor('00000000')
    UI.Place(hit, body, bx, 62, bw, bh)
    UI.Over(hit, body, 12)
    win.hit = hit
    hit.HandleEvent = function(self, event)
        local t = event.Type
        if t == 'ButtonPress' or t == 'ButtonDClick' then
            if win.state == 'running' then
                if win.mouseSteer then Pause(false) else TakeKeyboard() end
            elseif win.state == 'over' then
                -- a click meant for the snake that just died does not start the next run
                if CurrentTime() - (win.overAt or 0) > 0.8 then Start() end
            else
                Start()
            end
            return true
        elseif t == 'MouseMotion' or t == 'MouseEnter' then
            win.mouseX, win.mouseY = event.MouseX, event.MouseY
        elseif t == 'MouseExit' then
            win.mouseX, win.mouseY = nil, nil
        elseif t == 'KeyDown' then
            local ok, handled = pcall(OnKey, event)
            if not ok then WARN('NuggetsLobby: Snake keys failed: ' .. tostring(handled)) end
            return ok and handled
        end
        return false
    end
    -- Another control took the keyboard: a click into the chat box (or a search box). The
    -- borrow ends there, so the lobby gets it back as lost (the chat box takes it back again
    -- whenever it loses it; without this it stayed switched off). A click on anything else only
    -- calls OnLoseKeyboardFocus and leaves the field the keyboard (FA's control.lua).
    -- (pause: the arrows no longer reach us)
    hit.OnKeyboardFocusChange = function(self)
        if win and win.hit == self and win.hasKeys then
            if win.state == 'running' and not win.mouseSteer then
                win.state = 'paused'
                ShowOverlay()
            end
            GiveKeyboard(true)
        end
    end
    hit.OnFrame = function(self, delta)
        if not win or win.hit ~= self or win.state ~= 'running' then return end
        local now = CurrentTime()
        if now < win.nextAt then return end
        local ok, err = pcall(Step)
        if not ok then
            WARN('NuggetsLobby: Snake failed: ' .. tostring(err))
            win.state = 'over'
            GiveKeyboard()
            ShowOverlay()
            return
        end
        win.nextAt = now + Logic.StepTime(SPEEDS[win.speed], win.game.score)
    end
    hit:SetNeedsFrameUpdate(true)
    local oldOnDestroy = hit.OnDestroy
    hit.OnDestroy = function(self)
        if win and win.hit == self then GiveKeyboard() end
        if oldOnDestroy then oldOnDestroy(self) end
    end

    -- below the board
    UI.Toggle(body, 'Steer with the mouse', 12, 62 + bh + 14, s.mouse, function(on)
        win.mouseSteer = on
        local st = Settings()
        st.mouse = on
        SaveSettings(st)
        ShowOverlay()
    end, 8)
    local tip = UI.Label(body, 'Escape gives the keyboard back to the chat.', 11, C.faint, UI.FONT, 0, 62 + bh + 16, 6)
    UI.RightAt(tip, body, W - 14)

    -- the message over the board
    win.overlay = UI.NewGroup(body, 0, 0, W, H - 37, 20)
    local ow, oh = math.min(340, bw - 20), 136
    local ox, oy = floor((W - ow) / 2), 62 + floor((bh - oh) / 2)
    UI.Panel(win.overlay, ox, oy, ow, oh, C.panelHi, C.accent, 2)
    win.ovTitle = UI.Label(win.overlay, '', 24, C.text, UI.FONT_BIG, 0, oy + 14, 6)
    UI.CenterX(win.ovTitle, win.overlay, ox, ow)
    win.ovLine = UI.Label(win.overlay, '', 13, C.text, UI.FONT, 0, oy + 56, 6)
    UI.CenterX(win.ovLine, win.overlay, ox, ow)
    win.ovLine2 = UI.Label(win.overlay, '', 12, C.dim, UI.FONT, 0, oy + 80, 6)
    UI.CenterX(win.ovLine2, win.overlay, ox, ow)
    win.playBtn = UI.Button(win.overlay, 'PLAY AGAIN', 'primary', ox + floor((ow - 150) / 2), oy + 84, 150, 34, function()
        if win.state == 'over' then Start() end
    end, 13, 8)

    DrawSnake()
    DrawHeader()
    ShowOverlay()
end

--- Opens the Snake window on `parent` (the lobby's minigame layer), or brings the open one up.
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
