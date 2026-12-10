-- Nuggets custom lobby: the Block Drop window.
--
-- Solo: pick a mode (Marathon: 150 lines, faster every 10; Sprint: 40 lines against the clock;
-- Ultra: the best score in 2 minutes; Endless) and the speed to start at, then play.
-- Versus: the room (seats, bots, settings) until the host starts, then your field on the left
-- and everyone else's on the right; garbage on its way to you shows as a red bar beside your
-- field.
--
-- Keys (the window borrows the lobby's keyboard while you play; Esc gives it back): left and
-- right (or A and D) move, down (S) drops faster, Space drops at once, up (W, X or E) turns,
-- Z, Y or Q turns the other way, C or Shift holds, P pauses (solo).
--
-- Music: our own chiptune arrangement of Korobeiniki (a 19th-century folk song), faster when
-- the stack gets high. Music and sounds are in the NuggetsBlocks sound bank; the Volume slider
-- at the bottom sets how loud both are.

local ROOT = string.gsub(__moduleinfo.name, 'blocks/[^/]*$', '')
local UI    = import(ROOT .. 'ui.lua')
local Rules = import(ROOT .. 'blocks/rules.lua')
local Net   = import(ROOT .. 'blocks/net.lua')

local Bitmap = import('/lua/maui/bitmap.lua').Bitmap
local Group  = import('/lua/maui/group.lua').Group
local Prefs  = import('/lua/user/prefs.lua')

local C = UI.COLORS
local ART = ROOT .. 'blocks/art/'
local PREF_GAME = 'NuggetsLobby_BlockDrop_v1'
local PREF_SOLO = 'NuggetsLobby_BlockDropWin_v1'
local PREF_VS   = 'NuggetsLobby_BlockDropVsWin_v1'
local BANK = 'NuggetsBlocks'
local SOUND_CATEGORY = 'Default'
local VOLUME_DEFAULT = 0.2

local floor = math.floor

local CELL = 22
local BX, BY = 170, 12              -- the field's box, with the two rows above it
local FY = BY + 2 * CELL            -- the field's top
local FW, FH = 10 * CELL, 20 * CELL
local LX, LW = 12, 146              -- left column: hold and the numbers
local RX, RW = 402, 146             -- right column: the next pieces
local SOLO_W, VS_W, H = 560, 900, 575
local BODY_H = H - 37
local MX, MY, MW = 572, 8, 316      -- the others' fields (versus)

MODES = {
    { key = 'marathon', name = 'Marathon', text = 'Clear 150 lines; faster every 10.' },
    { key = 'sprint',   name = 'Sprint',   text = 'Clear 40 lines as fast as you can.' },
    { key = 'ultra',    name = 'Ultra',    text = 'The best score in 2 minutes.' },
    { key = 'endless',  name = 'Endless',  text = 'No end; faster every 10 lines.' },
}
local LEVELS = 15

-- the blocks' colours (blocks/art/block_N.png are the same), for the small fields
local KIND_HEX = { 'ffe85d75', 'fff2b632', 'ff4fb3e8', 'ff9b6ee8', 'ff5cc46e', 'ffef8a3c', 'ff3fd0c4', 'ff6b7480' }

-- the music loops: seconds until it starts again (the files ring on a little longer)
local MUSIC_LOOP = { bd_music = 38.4, bd_music_fast = 20.2105 }
-- the fast music while the stack reaches this row, back below the second
local DANGER_ON, DANGER_OFF = 15, 12

-- UI key events carry the engine's own key codes: arrows 316 to 319 (left, up, right, down),
-- number pad 326 to 335, Shift 306, Ctrl 308; letters are upper case.
local KEYS = {
    [316] = 'left', [65] = 'left', [330] = 'left',
    [318] = 'right', [68] = 'right', [332] = 'right',
    [319] = 'down', [83] = 'down', [328] = 'down',
    [32] = 'drop', [334] = 'drop',
    [317] = 'cw', [87] = 'cw', [88] = 'cw', [69] = 'cw', [331] = 'cw',
    [90] = 'ccw', [89] = 'ccw', [81] = 'ccw', [308] = 'ccw', [327] = 'ccw',
    [67] = 'hold', [306] = 'hold', [326] = 'hold',
    [80] = 'pause', [27] = 'esc', [13] = 'enter',
}
local HELD_KEYS = { left = true, right = true, down = true }

local win = nil

----------------------------------------------------------------------------
-- settings, sounds, music
----------------------------------------------------------------------------

local function Settings()
    local s = Prefs.GetFromCurrentProfile(PREF_GAME)
    if type(s) ~= 'table' then s = {} end
    if type(s.mode) ~= 'number' or not MODES[s.mode] then s.mode = 1 end
    if type(s.level) ~= 'number' or s.level < 1 or s.level > LEVELS then s.level = 1 end
    if type(s.best) ~= 'table' then s.best = {} end
    s.music = s.music ~= false
    s.sound = s.sound ~= false
    -- 'vol': the first test build saved 'volume' at 50 percent, which was too loud
    s.volume = nil
    if type(s.vol) ~= 'number' or s.vol < 0 or s.vol > 1 then s.vol = VOLUME_DEFAULT end
    return s
end

local function SaveSettings(s)
    Prefs.SetToCurrentProfile(PREF_GAME, s)
    SavePreferences()
end

local soundFailed = false

-- Our cues are in the sound category 'Default', as Lag Clicker's songs are (nothing of the
-- game uses it). Each game sets it to its own volume before it plays, so the two keep
-- their own sliders; the game's master volume applies on top.
local function ApplyVolume()
    if win and win.volume then pcall(SetVolume, SOUND_CATEGORY, win.volume) end
end

local function PlayBank(cue)
    ApplyVolume()
    local ok, handle = pcall(function() return PlaySound(Sound({ Bank = BANK, Cue = cue })) end)
    if not ok then
        if not soundFailed then
            soundFailed = true
            WARN('NuggetsLobby: Block Drop sound ' .. tostring(cue) .. ' failed: ' .. tostring(handle))
        end
        return nil
    end
    return handle
end

local function Sfx(cue)
    if not win or not win.sound then return end
    local now = CurrentTime()
    -- the same sound twice in a frame is one
    if win.lastCue == cue and now - (win.lastCueAt or 0) < 0.03 then return end
    win.lastCue, win.lastCueAt = cue, now
    PlayBank(cue)
end

local function StopMusic()
    if not win or not win.musicHandle then return end
    local h = win.musicHandle
    win.musicHandle = nil
    win.musicCue = nil
    pcall(StopSound, h, true)
end

-- cue: 'bd_music', 'bd_music_fast' or nil (silence)
local function Music(cue)
    if not win then return end
    if not win.music then cue = nil end
    local now = CurrentTime()
    if cue ~= win.musicCue then
        StopMusic()
        if cue then
            win.musicHandle = PlayBank(cue)
            win.musicCue = cue
            win.musicAt = now
        end
    elseif cue and now - win.musicAt >= MUSIC_LOOP[cue] then
        -- once round: the last notes of the old one ring out under the new one
        win.musicHandle = PlayBank(cue)
        win.musicAt = win.musicAt + MUSIC_LOOP[cue]
        if now - win.musicAt > 1 then win.musicAt = now end
    end
end

-- the highest row with a block in it
local function StackHeight(grid)
    if not grid then return 0 end
    for y = Rules.SHOWN, 1, -1 do
        local row = grid[y]
        if row then
            for x = 1, Rules.WIDTH do
                if row[x] ~= 0 then return y end
            end
        end
    end
    return 0
end

local function MusicFor(grid)
    local h = StackHeight(grid)
    if h >= DANGER_ON then win.danger = true end
    if h < DANGER_OFF then win.danger = false end
    if win.danger then return 'bd_music_fast' end
    return 'bd_music'
end

----------------------------------------------------------------------------
-- the keyboard
----------------------------------------------------------------------------

local function LobbyFn(name)
    local modules = rawget(_G, '__modules')
    local lobby = modules and modules['/lua/ui/lobby/lobby.lua']
    if lobby then return rawget(lobby, name) end
    return nil
end

local function TakeKeyboard()
    if not win or win.hasKeys then return end
    local fn = LobbyFn('NuggetsLobby_BorrowKeyboard')
    if fn then
        local ok, got = pcall(fn, win.hit)
        win.hasKeys = ok and got ~= false
    end
end

-- what the keys steer: my field (solo, while it runs), or the service (versus)
local function Target()
    if not win then return nil end
    if win.svc then
        if win.svc:Game() then return win.svc end
        return nil
    end
    if win.state == 'running' then return win.game end
    return nil
end

local function ReleaseKeys()
    if not win then return end
    win.held = {}
    local t = Target()
    if t then t:ReleaseAll() end
end

-- `lost`: another control has taken it already (OnKeyboardFocusChange)
local function GiveKeyboard(lost)
    if not win then return end
    ReleaseKeys()
    if not win.hasKeys then return end
    win.hasKeys = false
    local fn = LobbyFn('NuggetsLobby_ReturnKeyboard')
    if fn then pcall(fn, win.hit, lost) end
end

local Pause, Resume, StartSolo, ShowMenu, PlaceOverlay   -- solo, below

local function Act(action, down)
    local t = Target()
    if HELD_KEYS[action] then
        if t then
            if down then t:Press(action) else t:Release(action) end
        end
        return
    end
    if not down then return end
    if action == 'cw' then
        if t then t:Rotate(1) end
    elseif action == 'ccw' then
        if t then t:Rotate(-1) end
    elseif action == 'drop' then
        if t then t:HardDrop() end
    elseif action == 'hold' then
        if t then t:Hold() end
    elseif action == 'pause' then
        if not win.svc then
            if win.state == 'running' then Pause(false) elseif win.state == 'paused' then Resume() end
        end
    elseif action == 'enter' then
        if not win.svc and (win.state == 'menu' or win.state == 'over') then StartSolo() end
        if not win.svc and win.state == 'paused' then Resume() end
    elseif action == 'esc' then
        if not win.svc and win.state == 'running' then Pause(true) else GiveKeyboard() end
    end
end

-- another key held for the same action
local function StillHeld(action)
    for code, _ in win.held do
        if KEYS[code] == action then return true end
    end
    return false
end

local function OnKey(event)
    local code = event.KeyCode
    local action = KEYS[code]
    if not action then return false end
    if event.Type == 'KeyUp' then
        win.keyUps = true
        if win.held[code] then
            win.held[code] = nil
            if HELD_KEYS[action] and not StillHeld(action) then Act(action, false) end
        end
        return true
    end
    -- a key that repeats while held acts once
    local repeated = win.held[code] ~= nil
    win.held[code] = CurrentTime()
    if not repeated then Act(action, true) end
    return true
end

-- without key-up events (never seen one yet), a key counts as held while it repeats
local function ExpireKeys(now)
    if win.keyUps then return end
    for code, at in win.held do
        if now - at > 0.6 then
            win.held[code] = nil
            local action = KEYS[code]
            if HELD_KEYS[action] and not StillHeld(action) then Act(action, false) end
        end
    end
end

----------------------------------------------------------------------------
-- the field
----------------------------------------------------------------------------

local function CellXY(x, y)
    return BX + (x - 1) * CELL, BY + (Rules.SHOWN - y) * CELL
end

local function BuildField(body)
    local f = { cells = {}, ghost = {}, flash = {} }
    UI.Rect(body, C.lineHi, BX - 2, FY - 2, FW + 4, FH + 4, 1)
    UI.Rect(body, 'ff0b0e12', BX, FY, FW, FH, 2)
    for x = 1, Rules.WIDTH - 1 do UI.Rect(body, 'ff151a21', BX + x * CELL, FY, 1, FH, 3) end
    for y = 1, Rules.HEIGHT - 1 do UI.Rect(body, 'ff151a21', BX, FY + y * CELL, FW, 1, 3) end
    for y = 1, Rules.SHOWN do
        local row = {}
        for x = 1, Rules.WIDTH do
            local px, py = CellXY(x, y)
            local b = UI.Image(body, ART .. 'block_1.png', px, py, CELL, CELL, 6)
            UI.Show(b, false)
            row[x] = b
        end
        f.cells[y] = row
    end
    for i = 1, 4 do
        local g = UI.Image(body, ART .. 'ghost.png', BX, FY, CELL, CELL, 5)
        UI.Show(g, false)
        f.ghost[i] = g
    end
    for i = 1, 4 do
        local r = UI.Rect(body, 'ffffffff', BX, FY, FW, CELL, 7)
        UI.Show(r, false)
        f.flash[i] = r
    end
    return f
end

-- grid: rows of piece codes (nil: empty); piece { k, r, x, y } or nil; ghostY: the ghost's row
local function DrawField(f, grid, piece, ghostY)
    local pc = {}
    if piece then
        local cells = Rules.Cells(piece.k, piece.r, piece.x, piece.y)
        for i = 1, 7, 2 do pc[cells[i + 1] * 16 + cells[i]] = piece.k end
    end
    for y = 1, Rules.SHOWN do
        local row = grid and grid[y]
        local brow = f.cells[y]
        for x = 1, Rules.WIDTH do
            local v = pc[y * 16 + x] or (row and row[x]) or 0
            local b = brow[x]
            if v ~= 0 then
                UI.Tex(b, ART .. 'block_' .. v .. '.png')
                UI.Show(b, true)
            else
                UI.Show(b, false)
            end
        end
    end
    local showGhost = piece ~= nil and ghostY ~= nil and ghostY < piece.y
    if showGhost then
        local cells = Rules.Cells(piece.k, piece.r, piece.x, ghostY)
        for i = 1, 4 do
            local gx, gy = cells[i * 2 - 1], cells[i * 2]
            local g = f.ghost[i]
            local key = gx * 100 + gy
            if g._key ~= key then
                g._key = key
                local px, py = CellXY(gx, gy)
                UI.Place(g, win.body, px, py)
            end
            UI.Show(g, gy <= Rules.SHOWN)
        end
    else
        for i = 1, 4 do UI.Show(f.ghost[i], false) end
    end
end

-- the cleared rows light up for a moment
local function Flash(f, rows, now)
    f.flashAt = now
    for i = 1, 4 do
        local y = rows and rows[i]
        local r = f.flash[i]
        if y and y <= Rules.HEIGHT then
            local _, py = CellXY(1, y)
            UI.SetY(r, win.body, py)
            r._on = true
        else
            r._on = false
        end
    end
end

local function DrawFlash(f, now)
    local age = now - (f.flashAt or -10)
    for i = 1, 4 do
        local r = f.flash[i]
        local on = r._on and age < 0.25
        UI.Show(r, on)
        if on then r:SetAlpha(0.7 * (1 - age / 0.25)) end
    end
end

----------------------------------------------------------------------------
-- hold and next: a piece drawn small in a box
----------------------------------------------------------------------------

local function PreviewCells(body)
    local list = {}
    for i = 1, 4 do
        local b = UI.Image(body, ART .. 'block_1.png', 0, 0, 16, 16, 4)
        UI.Show(b, false)
        list[i] = b
    end
    return list
end

-- piece k centred on (cx, cy) with blocks of `size`; dim: greyed (hold used)
local function DrawPreview(list, k, cx, cy, size, dim)
    if not k or k == 0 then
        for i = 1, 4 do UI.Show(list[i], false) end
        return
    end
    local shape = Rules.SHAPES[k][1]
    local minx, maxx, miny, maxy = 9, -1, 9, -1
    for i = 1, 7, 2 do
        minx = math.min(minx, shape[i]); maxx = math.max(maxx, shape[i])
        miny = math.min(miny, shape[i + 1]); maxy = math.max(maxy, shape[i + 1])
    end
    local w, h = (maxx - minx + 1) * size, (maxy - miny + 1) * size
    local tex = ART .. 'block_' .. k .. '.png'
    if dim then tex = ART .. 'block_8.png' end
    for i = 1, 4 do
        local b = list[i]
        local px = cx - floor(w / 2) + (shape[i * 2 - 1] - minx) * size
        local py = cy - floor(h / 2) + (shape[i * 2] - miny) * size
        local key = px * 10000 + py * 10 + size
        if b._key ~= key then
            b._key = key
            UI.Place(b, win.body, px, py, size, size)
        end
        UI.Tex(b, tex)
        UI.Show(b, true)
    end
end

local function DrawSide(game)
    if not game then
        DrawPreview(win.holdCells, nil)
        for i = 1, Rules.QUEUE do DrawPreview(win.nextCells[i], nil) end
        return
    end
    DrawPreview(win.holdCells, game.hold, LX + floor(LW / 2), 69, 18, game.holdUsed)
    for i = 1, Rules.QUEUE do
        local k = game.queue[i]
        if i == 1 then
            DrawPreview(win.nextCells[i], k, RX + floor(RW / 2), 72, 20, false)
        else
            DrawPreview(win.nextCells[i], k, RX + floor(RW / 2), 72 + 38 + (i - 1) * 54, 14, false)
        end
    end
end

----------------------------------------------------------------------------
-- the numbers on the left, the clear names, the garbage bar, the banner
----------------------------------------------------------------------------

local function TimeText(t, hundredths)
    t = math.max(0, t)
    local m = floor(t / 60)
    local s = t - m * 60
    if hundredths then return string.format('%d:%05.2f', m, floor(s * 100) / 100) end
    return string.format('%d:%02d', m, floor(s))
end

local function Stat(i, caption, value, color)
    local st = win.stats[i]
    UI.Show(st.cap, caption ~= nil)
    UI.Show(st.val, caption ~= nil)
    if caption then
        UI.Txt(st.cap, caption)
        UI.Txt(st.val, value)
        UI.Col(st.val, color or C.text)
    end
end

local function ClearName(lc)
    local name = Rules.CLEAR_NAMES[lc.lines]
    if lc.tspin == 'full' then
        if lc.lines > 0 then name = 'T-SPIN ' .. name else name = 'T-SPIN' end
    elseif lc.tspin == 'mini' then
        if lc.lines > 0 then name = 'T-SPIN MINI ' .. name else name = 'T-SPIN MINI' end
    end
    return name or ''
end

local function DrawClear(game, now)
    local lc = game and game.lastClear
    if lc and lc.id ~= win.clearSeen then
        win.clearSeen = lc.id
        win.clearAt = now
    end
    local on = lc ~= nil and now - (win.clearAt or -10) < 1.6
    UI.Show(win.clearText, on)
    UI.Show(win.clearSub, on)
    if not on then return end
    UI.Txt(win.clearText, ClearName(lc))
    if lc.lines == 4 or lc.tspin then UI.Col(win.clearText, C.accent) else UI.Col(win.clearText, C.text) end
    local sub = {}
    if lc.perfect then table.insert(sub, 'PERFECT CLEAR') end
    if lc.b2b then table.insert(sub, 'BACK-TO-BACK') end
    if lc.combo and lc.combo > 0 then table.insert(sub, lc.combo .. ' COMBO') end
    UI.Txt(win.clearSub, table.concat(sub, '  '))
end

local function DrawGarbage(game)
    local n = 0
    if game then n = game:Waiting() end
    if n > Rules.HEIGHT then n = Rules.HEIGHT end
    UI.Show(win.garbage, n > 0)
    if n > 0 then
        local h = n * CELL
        if win.garbage._h ~= h then
            win.garbage._h = h
            UI.Place(win.garbage, win.body, BX - 9, FY + FH - h, 5, h)
        end
    end
end

local function Banner(text, sub)
    local short = text ~= nil and string.len(text) <= 6
    UI.Show(win.bannerBg, text ~= nil or sub ~= nil)
    UI.Show(win.banner, short)
    UI.Show(win.bannerMid, text ~= nil and not short)
    UI.Show(win.bannerSub, sub ~= nil)
    if short then UI.Txt(win.banner, text) elseif text then UI.SetFitted(win.bannerMid, text, FW - 12) end
    if sub then UI.SetFitted(win.bannerSub, sub, FW - 12) end
end

-- the sounds of what my field did
local function FieldSounds(game, now)
    if not game then return end
    local list = game:TakeEvents()
    local dropped = false
    for i = 1, table.getn(list) do
        if list[i] == 'drop' then dropped = true end
    end
    for i = 1, table.getn(list) do
        local e = list[i]
        if e == 'move' then
            -- a held key moves 30 times a second: a tick a tenth of a second at most
            if now - (win.moveSoundAt or 0) >= 0.1 then
                win.moveSoundAt = now
                Sfx('bd_move')
            end
        elseif e == 'rotate' then
            Sfx('bd_rotate')
        elseif e == 'drop' then
            Sfx('bd_drop')
        elseif e == 'lock' and not dropped then
            Sfx('bd_lock')
        elseif e == 'hold' then
            Sfx('bd_hold')
        elseif e == 'clear' then
            local lc = game.lastClear
            if lc then
                if lc.lines == 4 or lc.perfect then
                    Sfx('bd_quad')
                elseif lc.tspin then
                    Sfx('bd_tspin')
                elseif lc.lines > 0 then
                    Sfx('bd_clear')
                end
                if lc.lines > 0 then Flash(win.field, game.cleared, now) end
            end
        elseif e == 'level' then
            Sfx('bd_level')
        elseif e == 'garbage' then
            Sfx('bd_garbage')
        elseif e == 'over' then
            Sfx('bd_over')
        elseif e == 'done' then
            Sfx('bd_win')
        end
    end
end

----------------------------------------------------------------------------
-- the parts both windows have
----------------------------------------------------------------------------

local function BuildHit(body)
    local hit = Bitmap(body)
    hit:SetSolidColor('00000000')
    UI.Place(hit, body, BX, BY, FW, FH + 2 * CELL)
    UI.Over(hit, body, 20)
    win.hit = hit
    hit.HandleEvent = function(self, event)
        local t = event.Type
        if t == 'ButtonPress' or t == 'ButtonDClick' then
            win.wantKeys = true
            TakeKeyboard()
            if win and not win.svc then
                if win.state == 'paused' then Resume() end
            end
            return true
        elseif t == 'KeyDown' or t == 'KeyUp' then
            local ok, handled = pcall(OnKey, event)
            if not ok then WARN('NuggetsLobby: Block Drop keys failed: ' .. tostring(handled)) end
            return ok and handled
        end
        return false
    end
    -- Another control took the keyboard: a click into the chat box (or a search box). The
    -- borrow ends there, so the lobby gets it back as lost (the chat box takes it back again
    -- whenever it loses it; without this it stayed switched off). A click on anything else only
    -- calls OnLoseKeyboardFocus and leaves the field the keyboard (FA's control.lua).
    hit.OnKeyboardFocusChange = function(self)
        if win and win.hit == self and win.hasKeys then
            win.wantKeys = false
            if not win.svc and win.state == 'running' then Pause(false) end
            GiveKeyboard(true)
        end
    end
end

local function BuildColumns(body)
    UI.Label(body, 'HOLD', 10, C.dim, UI.FONT_BOLD, LX, 10, 6)
    UI.Panel(body, LX, 28, LW, 82, C.panel, C.line, 1)
    win.holdCells = PreviewCells(body)
    UI.Label(body, 'NEXT', 10, C.dim, UI.FONT_BOLD, RX, 10, 6)
    UI.Panel(body, RX, 28, RW, 318, C.panel, C.line, 1)
    win.nextCells = {}
    for i = 1, Rules.QUEUE do win.nextCells[i] = PreviewCells(body) end
    win.stats = {}
    for i = 1, 6 do
        local y = 124 + (i - 1) * 46
        win.stats[i] = { cap = UI.Label(body, '', 10, C.dim, UI.FONT_BOLD, LX, y, 6),
                         val = UI.Label(body, '', 19, C.text, UI.FONT_BIG, LX, y + 13, 6) }
    end
    win.clearText = UI.Label(body, '', 15, C.text, UI.FONT_BIG, LX, 410, 6)
    win.clearSub = UI.Label(body, '', 11, C.good, UI.FONT_BOLD, LX, 434, 6)
    local help = { 'Left, Right: move', 'Down: faster', 'Space: drop', 'Up, X: turn', 'Z, Y: turn back',
                   'C, Shift: hold', 'Esc: keys to the chat' }
    for i = 1, table.getn(help) do
        UI.Label(body, help[i], 11, C.faint, UI.FONT, RX + 4, 360 + (i - 1) * 17, 6)
    end
    win.garbage = UI.Rect(body, 'ffe5483e', BX - 9, FY + FH - CELL, 5, CELL, 4)
    UI.Show(win.garbage, false)
end

local function BuildBanner(body)
    win.bannerBg = UI.Rect(body, 'c0000000', BX, FY + 150, FW, 92, 30)
    win.banner = UI.Label(body, '', 30, 'ffffffff', UI.FONT_BIG, 0, FY + 160, 31)
    UI.CenterX(win.banner, body, BX, FW)
    win.bannerMid = UI.Label(body, '', 15, 'ffffffff', UI.FONT_BOLD, 0, FY + 172, 31)
    UI.CenterX(win.bannerMid, body, BX, FW)
    win.bannerSub = UI.Label(body, '', 12, C.dim, UI.FONT, 0, FY + 210, 31)
    UI.CenterX(win.bannerSub, body, BX, FW)
end

local function BuildToggles(body)
    local s = Settings()
    win.music = s.music
    win.sound = s.sound
    UI.Toggle(body, 'Music', LX, BODY_H - 30, s.music, function(on)
        local st = Settings()
        st.music = on
        SaveSettings(st)
        if win then
            win.music = on
            if not on then StopMusic() end
        end
    end, 8)
    UI.Toggle(body, 'Sounds', LX + 84, BODY_H - 30, s.sound, function(on)
        local st = Settings()
        st.sound = on
        SaveSettings(st)
        if win then win.sound = on end
    end, 8)
    win.volume = s.vol
    win.volumeSlider = UI.Slider(body, 'Volume', LX + 176, BODY_H - 30, 54, 120, s.vol, function(v, final)
        if not win then return end
        win.volume = v
        ApplyVolume()
        if final then
            local st = Settings()
            st.vol = v
            SaveSettings(st)
        end
    end, 8)
end

local function BuildFrame(parent, title, prefKey, w)
    local frame = UI.Frame(parent, title, prefKey, w, H, function() CloseWindow() end)
    win.frame = frame
    win.body = frame.body
    win.field = BuildField(win.body)
    BuildColumns(win.body)
    BuildBanner(win.body)
    BuildToggles(win.body)
    BuildHit(win.body)
    return frame
end

----------------------------------------------------------------------------
-- solo
----------------------------------------------------------------------------

local function BestKey(mode, level)
    return MODES[mode].key .. '_' .. level
end

local function BestText(mode, level)
    local best = Settings().best[BestKey(mode, level)]
    if best == nil then return 'no best yet' end
    if MODES[mode].key == 'sprint' then return 'best ' .. TimeText(best, true) end
    return 'best ' .. best
end

local function DrawOverlay()
    local o = win.overlay
    local state = win.state
    -- the best of the mode and speed (read here, not every frame)
    win.bestText = BestText(win.mode, win.level)
    UI.Show(o.group, state ~= 'running')
    if state == 'running' then return end
    local menu = state == 'menu'
    PlaceOverlay(menu)
    o.mode:SetShown(menu)
    o.level:SetShown(menu)
    UI.Show(o.modeCap, menu)
    UI.Show(o.levelCap, menu)
    UI.Show(o.modeText, menu)
    o.second:SetShown(not menu)
    if menu then
        UI.Txt(o.title, 'Block Drop')
        UI.Col(o.title, C.text)
        o.mode:SetValue(MODES[win.mode].name)
        o.level:SetValue('Level ' .. win.level)
        UI.Txt(o.modeText, MODES[win.mode].text)
        UI.Txt(o.line1, BestText(win.mode, win.level))
        UI.Txt(o.line2, '')
        o.first:SetLabel('PLAY')
    elseif state == 'paused' then
        UI.Txt(o.title, 'Paused')
        UI.Col(o.title, C.text)
        UI.Txt(o.line1, 'Click the field, or P, to go on.')
        UI.Txt(o.line2, '')
        o.first:SetLabel('GO ON')
        o.second:SetLabel('END GAME')
    else
        local g = win.game
        local done = g.result == 'done'
        local key = MODES[win.mode].key
        if done and key ~= 'ultra' and key ~= 'endless' then
            UI.Txt(o.title, 'Well done!')
            UI.Col(o.title, C.good)
        elseif done then
            UI.Txt(o.title, 'Time!')
            UI.Col(o.title, C.accent)
        else
            UI.Txt(o.title, 'Game over')
            UI.Col(o.title, C.bad)
        end
        local line = g.score .. ' points, ' .. g.lines .. ' lines'
        if key == 'sprint' and done then line = TimeText(g.time, true) .. ' for 40 lines' end
        UI.Txt(o.line1, line)
        if win.newBest then UI.Txt(o.line2, 'A new best!') else UI.Txt(o.line2, BestText(win.mode, win.level)) end
        o.first:SetLabel('PLAY AGAIN')
        o.second:SetLabel('MENU')
    end
end

local function SaveBest()
    local g = win.game
    local s = Settings()
    local key = BestKey(win.mode, win.level)
    local old = s.best[key]
    local better = false
    if MODES[win.mode].key == 'sprint' then
        better = g.result == 'done' and (old == nil or g.time < old)
        if better then s.best[key] = floor(g.time * 100) / 100 end
    else
        better = g.score > 0 and (old == nil or g.score > old)
        if better then s.best[key] = g.score end
    end
    if better then SaveSettings(s) end
    win.newBest = better
end

StartSolo = function()
    local s = Settings()
    s.mode, s.level = win.mode, win.level
    SaveSettings(s)
    win.game = Rules.NewGame({ mode = MODES[win.mode].key, level = win.level,
                               seed = floor(CurrentTime() * 1000) + math.random(1, 100000) })
    win.state = 'running'
    win.newBest = false
    win.danger = false
    win.held = {}
    TakeKeyboard()
    Sfx('bd_go')
    DrawOverlay()
end

Pause = function(release)
    if win.state ~= 'running' then return end
    win.state = 'paused'
    ReleaseKeys()
    win.game:ReleaseAll()
    if release then GiveKeyboard() end
    DrawOverlay()
end

Resume = function()
    if win.state ~= 'paused' then return end
    win.state = 'running'
    TakeKeyboard()
    DrawOverlay()
end

ShowMenu = function()
    win.state = 'menu'
    DrawOverlay()
end

local function EndSolo()
    win.state = 'over'
    win.overAt = CurrentTime()
    SaveBest()
    GiveKeyboard()
    DrawOverlay()
end

local function Cycle(value, dir, count)
    value = value + dir
    if value < 1 then value = count end
    if value > count then value = 1 end
    return value
end

-- the menu's panel and the smaller one for a pause or the end: (top, height)
local OVERLAY_MENU = { FY + 50, 330 }
local OVERLAY_SMALL = { FY + 110, 220 }

local function BuildOverlay(body)
    local o = {}
    local x, w = BX - 10, FW + 20
    local y = OVERLAY_MENU[1]
    o.group = UI.NewGroup(body, 0, 0, SOLO_W, BODY_H, 40)
    local g = o.group
    o.big = UI.Panel(g, x, y, w, OVERLAY_MENU[2], C.panelHi, C.accent, 2)
    o.small = UI.Panel(g, x, OVERLAY_SMALL[1], w, OVERLAY_SMALL[2], C.panelHi, C.accent, 2)
    o.title = UI.Label(g, '', 22, C.text, UI.FONT_BIG, 0, y + 14, 6)
    UI.CenterX(o.title, g, x, w)
    o.modeCap = UI.Label(g, 'MODE', 10, C.dim, UI.FONT_BOLD, x + 20, y + 54, 6)
    o.mode = UI.Stepper(g, x + 20, y + 70, w - 40, function(dir)
        win.mode = Cycle(win.mode, dir, table.getn(MODES))
        DrawOverlay()
    end, 8)
    o.modeText = UI.Label(g, '', 11, C.dim, UI.FONT, 0, y + 100, 6)
    UI.CenterX(o.modeText, g, x, w)
    o.levelCap = UI.Label(g, 'SPEED', 10, C.dim, UI.FONT_BOLD, x + 20, y + 126, 6)
    o.level = UI.Stepper(g, x + 20, y + 142, w - 40, function(dir)
        win.level = Cycle(win.level, dir, LEVELS)
        DrawOverlay()
    end, 8)
    o.line1 = UI.Label(g, '', 13, C.text, UI.FONT, 0, y + 182, 6)
    UI.CenterX(o.line1, g, x, w)
    o.line2 = UI.Label(g, '', 12, C.accent, UI.FONT_BOLD, 0, y + 204, 6)
    UI.CenterX(o.line2, g, x, w)
    o.first = UI.Button(g, 'PLAY', 'primary', x + 20, y + 232, w - 40, 38, function()
        if win.state == 'paused' then
            Resume()
        elseif win.state ~= 'over' or CurrentTime() - (win.overAt or 0) > 0.6 then
            StartSolo()
        end
    end, 14, 8)
    o.second = UI.Button(g, 'MENU', 'normal', x + 20, y + 280, w - 40, 32, function()
        if win.state == 'paused' then
            win.game:End('topout')
            win.game:TakeEvents()
            win.state = 'menu'
            GiveKeyboard()
            DrawOverlay()
        else
            ShowMenu()
        end
    end, 12, 8)
    return o
end

-- the overlay's parts where the state wants them
PlaceOverlay = function(menu)
    local o = win.overlay
    local g = o.group
    o.big:SetShown(menu)
    o.small:SetShown(not menu)
    if menu then
        local y = OVERLAY_MENU[1]
        UI.SetY(o.title, g, y + 14)
        UI.SetY(o.line1, g, y + 182)
        UI.SetY(o.line2, g, y + 204)
        UI.SetY(o.first, g, y + 232)
    else
        local y = OVERLAY_SMALL[1]
        UI.SetY(o.title, g, y + 16)
        UI.SetY(o.line1, g, y + 62)
        UI.SetY(o.line2, g, y + 86)
        UI.SetY(o.first, g, y + 118)
        UI.SetY(o.second, g, y + 166)
    end
end

local function DrawSoloStats(g)
    local key = MODES[win.mode].key
    if not g then
        Stat(1, 'MODE', MODES[win.mode].name)
        Stat(2, 'LEVEL', win.level)
        for i = 3, 6 do Stat(i, nil) end
        return
    end
    Stat(1, 'SCORE', g.score)
    Stat(2, 'LEVEL', g.level)
    if key == 'sprint' then
        Stat(3, 'LINES', g.lines .. ' / ' .. Rules.SPRINT_LINES)
        Stat(4, 'TIME', TimeText(g.time, true))
    elseif key == 'marathon' then
        Stat(3, 'LINES', g.lines .. ' / ' .. Rules.MARATHON_LINES)
        Stat(4, 'TIME', TimeText(g.time))
    elseif key == 'ultra' then
        Stat(3, 'LINES', g.lines)
        Stat(4, 'TIME LEFT', TimeText(Rules.ULTRA_TIME - g.time), (Rules.ULTRA_TIME - g.time < 10) and C.bad or C.text)
    else
        Stat(3, 'LINES', g.lines)
        Stat(4, 'TIME', TimeText(g.time))
    end
    Stat(5, 'PIECES', g.pieces)
    local best = win.bestText or ''
    if best == 'no best yet' then best = '-' else best = string.gsub(best, '^best ', '') end
    Stat(6, 'BEST', best, C.accent)
end

local function SoloFrame(dt, now)
    local g = win.game
    if win.state == 'running' then
        g:Update(dt)
        if g.over then EndSolo() end
    end
    FieldSounds(g, now)
    if g then
        local ghost = nil
        if g.cur then ghost = g:GhostY() end
        DrawField(win.field, g.grid, g.cur, ghost)
    else
        DrawField(win.field, nil, nil, nil)
    end
    DrawFlash(win.field, now)
    DrawSide(g)
    DrawClear(g, now)
    DrawSoloStats(g)
    DrawGarbage(nil)
    if win.state == 'running' and not win.hasKeys then
        Banner(nil, 'Click the field to play (the keys are with the chat).')
    else
        Banner(nil, nil)
    end
    if win.state == 'running' then Music(MusicFor(g.grid)) else Music(nil) end
end

local function BuildSolo(parent)
    local s = Settings()
    win = { held = {}, mode = s.mode, level = s.level, state = 'menu' }
    local frame = BuildFrame(parent, 'Block Drop', PREF_SOLO, SOLO_W)
    win.overlay = BuildOverlay(win.body)
    return frame
end

----------------------------------------------------------------------------
-- versus: the room
----------------------------------------------------------------------------

local SETTING_TEXT = {
    wins = function(v) if v == 1 then return '1 round' end return v .. ' rounds' end,
    speed = function(v) return 'Level ' .. v end,
    rise = function(v) if v == 0 then return 'Never' end return 'Every ' .. v .. ' s' end,
    bot = function(v) if v == 'easy' then return 'Easy' elseif v == 'hard' then return 'Hard' end return 'Normal' end,
}

local function Svc() return win and win.svc end

local function BuildRoomSeats(g, r)
    UI.Label(g, 'PLAYERS', 10, C.dim, UI.FONT_BOLD, 32, 86, 6)
    for k = 1, Net.MAX_SEATS do
        local y = 104 + (k - 1) * 40
        local row = {}
        UI.Rect(g, C.row, 32, y, 340, 34, 2)
        row.mark = UI.Rect(g, KIND_HEX[k] or C.accent, 32, y, 4, 34, 3)
        row.name = UI.Label(g, '', 14, C.text, UI.FONT_BOLD, 48, y + 4, 6)
        row.tag = UI.Label(g, '', 11, C.dim, UI.FONT, 48, y + 20, 6)
        row.empty = UI.Label(g, 'empty seat', 12, C.faint, UI.FONT, 48, y + 10, 6)
        local index = k
        row.remove = UI.Button(g, 'X', 'ghost', 338, y + 4, 28, 26, function()
            local svc = Svc()
            if svc then svc:RemoveSeat(index) end
        end, 12, 8)
        r.seats[k] = row
    end
end

local function BuildRoomSettings(g, r)
    UI.Label(g, 'SETTINGS', 10, C.dim, UI.FONT_BOLD, 420, 86, 6)
    local keys = { 'wins', 'speed', 'rise', 'bot' }
    local labels = { 'Round wins to take the match', 'Speed at the start', 'One level faster', 'Bots' }
    for i = 1, 4 do
        local key = keys[i]
        local y = 104 + (i - 1) * 58
        UI.Label(g, labels[i], 11, C.dim, UI.FONT, 420, y, 6)
        r.settings[key] = UI.Stepper(g, 420, y + 18, 260, function(dir)
            local svc = Svc()
            if svc then svc:StepSetting(key, dir) end
        end, 8)
    end
    r.addBot = UI.Button(g, 'ADD A BOT', 'normal', 420, 346, 260, 34, function()
        local svc = Svc()
        if svc then svc:AddBot() end
    end, 13, 8)
    r.start = UI.Button(g, 'START', 'primary', 420, 390, 260, 44, function()
        local svc = Svc()
        if svc then svc:Start() end
    end, 15, 8)
    r.sit = UI.Button(g, 'TAKE A SEAT', 'primary', 420, 390, 260, 44, function()
        local svc = Svc()
        if svc then svc:Sit() end
    end, 14, 8)
end

local function BuildRoom(body)
    local r = { seats = {}, settings = {} }
    local g = UI.NewGroup(body, 0, 0, VS_W, BODY_H - 36, 50)
    r.group = g
    UI.Rect(g, C.bg, 0, 0, VS_W, BODY_H - 36, 1)
    UI.Panel(g, 12, 12, VS_W - 24, BODY_H - 64, C.panel, C.line, 2)
    r.title = UI.Label(g, '', 20, C.text, UI.FONT_BIG, 32, 26, 6)
    r.result = UI.Label(g, '', 15, C.accent, UI.FONT_BOLD, 32, 56, 6)
    BuildRoomSeats(g, r)
    BuildRoomSettings(g, r)
    r.wait = UI.Label(g, '', 12, C.dim, UI.FONT, 420, 446, 6)
    return r
end

local function DrawRoom(V)
    local svc = win.svc
    local at = svc.at
    local r = win.room
    local show = at ~= nil and at.role ~= 'pending' and (V == nil or V.phase == 'over')
    UI.Show(r.group, show)
    if not show then return end
    local host = svc.host ~= nil
    UI.Txt(r.title, (at.host == svc:Me()) and 'Your room' or (at.host .. "'s room"))
    local result = nil
    if V and V.phase == 'over' and V.winner and V.names and V.names[V.winner] then
        result = V.names[V.winner] .. ' wins the match!'
    end
    UI.Show(r.result, result ~= nil)
    if result then UI.Txt(r.result, result) end
    local seats = at.seats or {}
    local bots = at.bots or {}
    for k = 1, Net.MAX_SEATS do
        local row = r.seats[k]
        local name = seats[k]
        local on = name ~= nil
        UI.Show(row.mark, on)
        UI.Show(row.name, on)
        UI.Show(row.tag, on)
        row.remove:SetShown(on and host and k > 1)
        UI.Show(row.empty, not on)
        if on then
            UI.SetFitted(row.name, name, 250)
            if bots[k] and bots[k] ~= '' then
                UI.Txt(row.tag, 'bot, ' .. SETTING_TEXT.bot(bots[k]))
            elseif k == 1 then
                UI.Txt(row.tag, 'host')
            else
                UI.Txt(row.tag, '')
            end
        end
    end
    local set = at.set or Net.DEFAULTS
    for _, key in { 'wins', 'speed', 'rise', 'bot' } do
        local st = r.settings[key]
        st:SetValue(SETTING_TEXT[key](set[key] or Net.DEFAULTS[key]))
        st:SetEnabled(host)
    end
    r.addBot:SetShown(host)
    r.addBot:SetEnabled(table.getn(seats) < Net.MAX_SEATS)
    r.start:SetShown(host)
    r.start:SetEnabled(svc:CanStart())
    if V then r.start:SetLabel('NEW MATCH') else r.start:SetLabel('START') end
    r.sit:SetShown(not host and at.role == 'watch' and not at.playing)
    local wait
    if not host then
        if at.role == 'watch' and at.playing then
            wait = 'A match is on. You watch it, and can take a seat after it.'
        elseif at.role == 'watch' then
            wait = 'You are watching.'
        else
            wait = 'Waiting for ' .. at.host .. ' to start the match.'
        end
    elseif table.getn(seats) < 2 then
        wait = 'Add a bot or wait for a player to start.'
    else
        wait = table.getn(seats) .. ' players. Start when everyone is here.'
    end
    UI.SetFitted(r.wait, wait, 440)
end

----------------------------------------------------------------------------
-- versus: the others' fields
----------------------------------------------------------------------------

-- cell size and columns for n small fields
local function MiniLayout(n)
    if n <= 1 then return 15, 1 end
    if n == 2 then return 12, 2 end
    if n == 3 then return 9, 3 end
    return 7, 4
end

local function BuildMini(body, x, y, cs)
    local m = { cells = {}, cs = cs }
    local w, h = 10 * cs, 20 * cs
    local g = Group(body)
    UI.Place(g, body, x, y, w, h + 36)
    UI.Over(g, body, 3)
    g:DisableHitTest()
    m.group = g
    m.name = UI.Label(g, '', 12, C.text, UI.FONT_BOLD, 0, 0, 6)
    m.edge = UI.Rect(g, C.lineHi, -1, 17, w + 2, h + 2, 1)
    UI.Rect(g, 'ff0b0e12', 0, 18, w, h, 2)
    for yy = 1, Rules.HEIGHT do
        local row = {}
        for xx = 1, Rules.WIDTH do
            local b = UI.Rect(g, KIND_HEX[1], (xx - 1) * cs, 18 + (Rules.HEIGHT - yy) * cs, cs, cs, 3)
            UI.Show(b, false)
            row[xx] = b
        end
        m.cells[yy] = row
    end
    m.shade = UI.Rect(g, 'a0000000', 0, 18, w, h, 5)
    m.status = UI.Label(g, '', 14, C.bad, UI.FONT_BIG, 0, 18 + floor(h / 2) - 10, 6)
    UI.CenterX(m.status, g, 0, w)
    m.info = UI.Label(g, '', 10, C.accent, UI.FONT_BOLD, 0, h + 21, 6)
    return m
end

local function BuildMinis(seats)
    if win.minis then
        for i = 1, table.getn(win.minis) do win.minis[i].group:Destroy() end
    end
    win.minis = {}
    win.miniSeats = seats
    local n = table.getn(seats)
    if n == 0 then return end
    local cs, cols = MiniLayout(n)
    local slotW = floor(MW / cols)
    local slotH = 20 * cs + 46
    for i = 1, n do
        local col = (i - 1) - floor((i - 1) / cols) * cols
        local row = floor((i - 1) / cols)
        local x = MX + col * slotW + floor((slotW - 10 * cs) / 2)
        local y = MY + row * slotH
        win.minis[i] = BuildMini(win.body, x, y, cs)
    end
end

local function DrawMini(m, V, seat)
    local grid = V.boards[seat]
    local piece = V.pieces[seat]
    local out = V.out[seat]
    local key = tostring(grid)
    if piece and not out then key = key .. ':' .. piece.k .. piece.r .. ',' .. piece.x .. ',' .. piece.y end
    if m.key ~= key then
        m.key = key
        local pc = {}
        if piece and not out then
            local cells = Rules.Cells(piece.k, piece.r, piece.x, piece.y)
            for i = 1, 7, 2 do pc[cells[i + 1] * 16 + cells[i]] = piece.k end
        end
        for y = 1, Rules.HEIGHT do
            local row = grid and grid[y]
            local mrow = m.cells[y]
            for x = 1, Rules.WIDTH do
                local v = pc[y * 16 + x] or (row and row[x]) or 0
                local b = mrow[x]
                if v ~= 0 then
                    UI.Col(b, KIND_HEX[v] or KIND_HEX[8])
                    UI.Show(b, true)
                else
                    UI.Show(b, false)
                end
            end
        end
    end
    local names = V.names or {}
    UI.SetFitted(m.name, names[seat] or '?', m.cs * 10)
    local wins = V.wins[seat] or 0
    local info = ''
    if wins == 1 then info = '1 win' elseif wins > 1 then info = wins .. ' wins' end
    if m.cs >= 9 then
        if info ~= '' then info = info .. '   ' end
        info = info .. 'sent ' .. (V.sent[seat] or 0)
    end
    UI.Txt(m.info, info)
    local status = nil
    if out then
        status = 'OUT'
        UI.Col(m.status, C.bad)
    elseif (V.phase == 'roundover' or V.phase == 'over') and V.roundWinner == seat then
        status = 'WINS'
        UI.Col(m.status, C.good)
    end
    UI.Show(m.shade, status ~= nil)
    UI.Show(m.status, status ~= nil)
    if status then UI.Txt(m.status, status) end
end

----------------------------------------------------------------------------
-- versus: every frame
----------------------------------------------------------------------------

-- the field shown big: mine, or (watching) the first one still in
local function FocusSeat(V)
    local mine = win.svc:MySeat()
    if mine > 0 then return mine end
    local n = table.getn(V.names or {})
    for i = 1, n do
        if not V.out[i] then return i end
    end
    return 1
end

local function VersusBanner(V, now)
    local svc = win.svc
    local mine = svc:MySeat()
    local names = V.names or {}
    if V.phase == 'countdown' or (mine > 0 and svc:StartsIn() > 0 and V.phase ~= 'roundover') then
        local left = math.max(svc:StartsIn(), (V.timerEnd or now) - now)
        local n = math.max(1, math.ceil(left))
        if win.beep ~= n then
            win.beep = n
            Sfx('bd_beep')
        end
        win.goAt = nil
        Banner(tostring(n), 'Round ' .. (V.round or 1))
        return
    end
    if V.phase == 'play' then
        if win.beep then
            win.beep = nil
            win.goAt = now
            Sfx('bd_go')
        end
        if win.goAt and now - win.goAt < 0.7 then
            Banner('GO!', nil)
        elseif mine > 0 and V.out[mine] then
            Banner('Out', 'Watch the others finish the round.')
        elseif mine > 0 and not win.hasKeys then
            Banner(nil, 'Click your field to play (the keys are with the chat).')
        else
            Banner(nil, nil)
        end
        return
    end
    if V.phase == 'roundover' then
        local w = V.roundWinner
        local text = 'Draw!'
        if w and w > 0 then
            if w == mine then text = 'You win the round!' else text = (names[w] or '?') .. ' wins the round' end
        end
        local sub = 'Next round in ' .. math.max(0, math.ceil((V.timerEnd or now) - now)) .. ' s'
        if V.winner then
            if V.winner == mine then sub = 'You win the match!' else sub = (names[V.winner] or '?') .. ' wins the match!' end
        end
        Banner(text, sub)
        return
    end
    Banner(nil, nil)
end

local function VersusStats(V)
    local svc = win.svc
    local mine = svc:MySeat()
    local game = svc:Game()
    local focus = FocusSeat(V)
    local need = (V.set and V.set.wins) or Net.DEFAULTS.wins
    Stat(1, 'ROUND', V.round or 1)
    if mine > 0 then
        Stat(2, 'YOUR WINS', (V.wins[mine] or 0) .. ' of ' .. need, C.accent)
    else
        Stat(2, 'WATCHING', (V.names and V.names[focus]) or '?', C.accent)
    end
    if game then
        Stat(3, 'LINES', game.lines)
        Stat(4, 'SENT', game.sent)
        Stat(5, 'LEVEL', game.level)
    else
        Stat(3, 'LINES', V.lines[focus] or 0)
        Stat(4, 'SENT', V.sent[focus] or 0)
        Stat(5, 'LEVEL', V.level[focus] or 1)
    end
    Stat(6, nil)
end

local function VersusSounds(V)
    local list = win.svc:TakeEvents()
    local mine = win.svc:MySeat()
    for i = 1, table.getn(list) do
        local e = list[i]
        local kind = string.sub(e, 1, 1)
        local seat = tonumber(string.sub(e, 2))
        if kind == 'K' and seat ~= mine then
            Sfx('bd_ko')
        elseif kind == 'R' and seat == mine and mine > 0 then
            Sfx('bd_win')
        end
    end
end

local function VersusFrame(dt, now)
    local svc = win.svc
    local V = svc.view
    DrawRoom(V)
    -- the room covers the match until a match starts, and after it
    local inMatch = V ~= nil and V.phase ~= 'over' and V.names ~= nil
    if not inMatch then
        Music(nil)
        FieldSounds(svc:Game(), now)
        VersusSounds(V)
        return
    end
    -- the others' fields
    local focus = FocusSeat(V)
    local others = {}
    for i = 1, table.getn(V.names) do
        if i ~= focus then table.insert(others, i) end
    end
    local key = ''
    for i = 1, table.getn(others) do key = key .. others[i] .. ',' end
    if win.miniKey ~= key then
        win.miniKey = key
        BuildMinis(others)
    end
    for i = 1, table.getn(others) do DrawMini(win.minis[i], V, others[i]) end
    -- the big field
    local game = svc:Game()
    if game then
        local ghost = nil
        if game.cur and not game.over then ghost = game:GhostY() end
        local piece = game.cur
        if game.over then piece = nil end
        DrawField(win.field, game.grid, piece, ghost)
    else
        DrawField(win.field, V.boards[focus], V.pieces[focus], nil)
    end
    DrawFlash(win.field, now)
    DrawSide(game)
    DrawClear(game, now)
    DrawGarbage(game)
    VersusStats(V)
    VersusBanner(V, now)
    FieldSounds(game, now)
    VersusSounds(V)
    -- the keyboard while my field runs
    local playing = svc:CanPlay() or (game ~= nil and svc:StartsIn() > 0)
    if playing and win.wantKeys and not win.hasKeys then TakeKeyboard() end
    if not playing and win.hasKeys and V.phase ~= 'countdown' then GiveKeyboard() end
    if not playing then win.wantKeys = true end
    if game and not game.over and (V.phase == 'play' or V.phase == 'countdown') then
        Music(MusicFor(game.grid))
    else
        Music(nil)
    end
end

local function BuildVersus(parent, svc)
    win = { held = {}, svc = svc, wantKeys = true }
    local frame = BuildFrame(parent, 'Block Drop', PREF_VS, VS_W)
    win.room = BuildRoom(win.body)
    win.leave = UI.Button(win.body, 'LEAVE ROOM', 'danger', VS_W - 172, BODY_H - 38, 160, 30, function()
        local s = Svc()
        if not s then return end
        local V = s.view
        local playing = V and V.phase ~= 'over'
        local function Go()
            local s2 = Svc()
            if s2 then s2:Leave() end
            CloseWindow()
        end
        if s.host and playing then
            UI.Confirm(win.frame, 'Close your room and end the match for everyone?', 'Close room', 'Cancel', Go)
        elseif playing and s:MySeat() > 0 then
            UI.Confirm(win.frame, 'Leave the match? Your field is out of it.', 'Leave', 'Stay', Go)
        else
            Go()
        end
    end, 12, 8)
    local frameRef = frame
    win.listener = svc:Listen(function(s, what)
        if win and win.frame == frameRef and not s.at then CloseWindow() end
    end)
    return frame
end

----------------------------------------------------------------------------
-- the window
----------------------------------------------------------------------------

local function Frame(dt)
    if not win or IsDestroyed(win.frame) then return end
    local now = CurrentTime()
    ExpireKeys(now)
    if win.svc then VersusFrame(dt, now) else SoloFrame(dt, now) end
end

local function Finish(frame)
    local frameRef = frame
    win.hit.OnFrame = function(self, delta)
        local ok, err = pcall(Frame, delta or 0.016)
        if not ok then WARN('NuggetsLobby: Block Drop frame failed: ' .. tostring(err)) end
    end
    win.hit:SetNeedsFrameUpdate(true)
    frame.OnDestroy = function(self)
        if win and win.frame == frameRef then
            StopMusic()
            GiveKeyboard()
            if win.svc and win.listener then win.svc:Unlisten(win.listener) end
            win = nil
        end
    end
    if win.svc then
        VersusFrame(0, CurrentTime())
    else
        SoloFrame(0, CurrentTime())
        DrawOverlay()
    end
end

--- Opens the solo window on `parent` (the lobby's minigame layer), or brings it up.
function OpenSolo(parent)
    if win and not IsDestroyed(win.frame) then
        if not win.svc then
            UI.Raise(win.frame)
            return win.frame
        end
        CloseWindow()
    end
    local frame = BuildSolo(parent)
    Finish(frame)
    return frame
end

--- Opens the versus window on my room (or raises it). A solo game closes.
function Open(layer, svc)
    if not svc or not svc.at then return end
    if win and not IsDestroyed(win.frame) then
        if win.svc == svc then
            UI.Raise(win.frame)
            return
        end
        CloseWindow()
    end
    local frame = BuildVersus(layer, svc)
    Finish(frame)
end

--- Every change of the service: the window opens when a round I am in starts.
function OnService(svc, what, extra)
    if what ~= 'match' or not extra or not extra.started or not svc.at then return end
    if win and not IsDestroyed(win.frame) and win.svc == svc then return end
    local ok, Games = pcall(import, ROOT .. 'minigames.lua')
    local layer = ok and Games and Games.Layer()
    if layer then Open(layer, svc) end
end

function CloseWindow()
    if win and not IsDestroyed(win.frame) then
        local frame = win.frame
        StopMusic()
        GiveKeyboard()
        frame:Destroy()
    end
    win = nil
end

function IsOpen()
    return win ~= nil and not IsDestroyed(win.frame)
end

--- True when the versus window is open.
function IsVersusOpen()
    return IsOpen() and win.svc ~= nil
end
