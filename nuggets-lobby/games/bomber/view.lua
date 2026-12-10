-- Nuggets custom lobby: the Blast Arena window.
--
-- The room (seats, bots, settings) until the host starts, then the arena: floor, walls,
-- crates, items, bombs, blasts and the commanders, with the scoreboard and your powers on the
-- right. The keyboard is the game's while you play: arrows or WASD move, Space drops a bomb,
-- E (or Enter) a trap bomb, Esc gives the keyboard back to the lobby chat (click the arena to
-- play again).
--
-- The match itself is in net.lua (service) and rules.lua.

local ROOT = string.gsub(__moduleinfo.name, 'bomber/[^/]*$', '')
local UI    = import(ROOT .. 'ui.lua')
local Rules = import(ROOT .. 'bomber/rules.lua')
local Net   = import(ROOT .. 'bomber/net.lua')

local Bitmap = import('/lua/maui/bitmap.lua').Bitmap

local C = UI.COLORS
local ART = ROOT .. 'bomber/art/'
local PREF = 'NuggetsLobby_BlastArena_v1'
local W, H = 844, 570
local CELL = 32
local AX, AY, AW, AH = 12, 12, 608, 480
local RX, RW = 632, 200

local floor = math.floor

-- key codes
-- UI key events carry the engine's own key codes: the arrows are 316 to 319 (left, up, right,
-- down; the F-keys are 342 on, see FA's connectivity.lua: F11 = 352). 37 to 40 are the Windows
-- codes, kept in case an event ever carries those.
local KEY_DIRS = { [317] = 1, [38] = 1, [87] = 1, [319] = 2, [40] = 2, [83] = 2,
                   [316] = 3, [37] = 3, [65] = 3, [318] = 4, [39] = 4, [68] = 4 }
local KEY_SPACE, KEY_E, KEY_ENTER, KEY_ESC = 32, 69, 13, 27

local COLOR_HEX = { red = 'ffe2403f', blue = 'ff3f7fe6', green = 'ff3fbf55', yellow = 'ffecca3a',
                    orange = 'fff08a2c', purple = 'ff9b5be2', cyan = 'ff3ccbd9', pink = 'ffec6cb2' }

local win = nil

local function S(n) return UI.S(n) end

local function Svc() return win and win.svc end

local function Sound(cue)
    if not win then return end
    local svc = win.svc
    if svc and svc.soundOff then return end
    UI.PlayCue(cue)
end

local function SeatColor(i) return Net.COLORS[i] or 'red' end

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

-- `lost`: another control has taken it already (OnKeyboardFocusChange)
local function GiveKeyboard(lost)
    if not win then return end
    win.held = {}
    win.order = {}
    if win.svc then win.svc:SetWant(0) end
    if not win.hasKeys then return end
    win.hasKeys = false
    local fn = LobbyFn('NuggetsLobby_ReturnKeyboard')
    if fn then pcall(fn, win.hit, lost) end
end

-- the direction held last
local function Want()
    local now = CurrentTime()
    for i = table.getn(win.order), 1, -1 do
        local code = win.order[i]
        local at = win.held[code]
        -- without key-up events, a key counts as held while it repeats
        if at and (win.keyUps or now - at < 0.6) then return KEY_DIRS[code] end
        if not at or (not win.keyUps and now - at >= 0.6) then
            win.held[code] = nil
            table.remove(win.order, i)
        end
    end
    return 0
end

local function OnKey(event)
    local code = event.KeyCode
    if event.Type == 'KeyDown' then
        if KEY_DIRS[code] then
            if not win.held[code] then
                for i = table.getn(win.order), 1, -1 do
                    if win.order[i] == code then table.remove(win.order, i) end
                end
                table.insert(win.order, code)
            end
            win.held[code] = CurrentTime()
            return true
        elseif code == KEY_SPACE then
            if win.svc:Drop(false) then Sound('UI_Opt_Mini_Button_Click') end
            return true
        elseif code == KEY_E or code == KEY_ENTER then
            if win.svc:Drop(true) then Sound('UI_Opt_Mini_Button_Click') end
            return true
        elseif code == KEY_ESC then
            GiveKeyboard()
            return true
        end
    elseif event.Type == 'KeyUp' then
        win.keyUps = true
        if KEY_DIRS[code] then
            win.held[code] = nil
            for i = table.getn(win.order), 1, -1 do
                if win.order[i] == code then table.remove(win.order, i) end
            end
            return true
        end
    end
    return false
end

----------------------------------------------------------------------------
-- the arena
----------------------------------------------------------------------------

local function CellPos(x, y)
    return win.ox + (x - 1) * CELL, win.oy + (y - 1) * CELL
end

local function PlaceCell(ctrl, x, y, w, h, dx, dy)
    local px, py = CellPos(x, y)
    UI.Place(ctrl, win.arena, px + (dx or 0), py + (dy or 0), w or CELL, h or CELL)
end

-- a bitmap per cell and layer, made when first needed
local function CellBitmap(layer, i, depth)
    local list = win.cells[layer]
    local b = list[i]
    if b then return b end
    local Wd = win.svc.world
    local x = i - floor((i - 1) / Wd.W) * Wd.W
    local y = floor((i - 1) / Wd.W) + 1
    b = Bitmap(win.arena)
    b:DisableHitTest()
    PlaceCell(b, x, y)
    UI.Over(b, win.arena, depth)
    list[i] = b
    return b
end

local function ClearArena()
    for _, layer in { 'block', 'item', 'flame', 'mine', 'fall' } do
        for i, b in win.cells[layer] do
            if not IsDestroyed(b) then b:Destroy() end
        end
        win.cells[layer] = {}
    end
    for k = 1, table.getn(win.bombs) do
        if not IsDestroyed(win.bombs[k]) then win.bombs[k]:Destroy() end
    end
    win.bombs = {}
end

-- a new arena (a new round): the floor, and everything placed again
local function BuildArena(Wd)
    ClearArena()
    win.arenaKey = Wd.mid .. ':' .. Wd.round
    win.mapVersion = nil
    win.ox = floor((AW - Wd.W * CELL) / 2)
    win.oy = floor((AH - Wd.H * CELL) / 2)
    UI.Tex(win.floorTex, ART .. 'floor_' .. (Wd.theme or 'grass') .. '_' .. Wd.W .. 'x' .. Wd.H .. '.png')
    UI.Place(win.floorTex, win.arena, win.ox, win.oy, Wd.W * CELL, Wd.H * CELL)
    win.display = {}
    win.deaths = {}
end

local function DrawMap(Wd)
    if win.mapVersion == Wd.mapVersion and win.mapKey == win.arenaKey then return end
    win.mapVersion = Wd.mapVersion
    win.mapKey = win.arenaKey
    local theme = Wd.theme or 'grass'
    for i = 1, Wd.W * Wd.H do
        local c = Wd.grid[i]
        local tex = nil
        if c == Rules.HARD then tex = 'hard_' .. theme .. '.png'
        elseif c == Rules.SOFT then tex = 'soft_' .. theme .. '.png'
        elseif Wd.burn[i] then tex = 'burn.png' end
        if tex then
            local b = CellBitmap('block', i, 4)
            UI.Tex(b, ART .. tex)
            UI.Show(b, true)
        elseif win.cells.block[i] then
            UI.Show(win.cells.block[i], false)
        end
        local item = Wd.items[i]
        if item then
            local b = CellBitmap('item', i, 3)
            UI.Tex(b, ART .. 'item_' .. item .. '.png')
            UI.Show(b, true)
        elseif win.cells.item[i] then
            UI.Show(win.cells.item[i], false)
        end
    end
end

local function DrawFlames(Wd)
    local shown = win.cells.flame
    for i, b in shown do
        if not Wd.flames[i] then UI.Show(b, false) end
    end
    for i, kind in Wd.flames do
        local b = CellBitmap('flame', i, 6)
        UI.Tex(b, ART .. 'flame_' .. kind .. '.png')
        UI.Show(b, true)
    end
    for i, b in win.cells.mine do
        if not (Wd.mines and Wd.mines[i]) then UI.Show(b, false) end
    end
    for i, _ in (Wd.mines or {}) do
        local b = CellBitmap('mine', i, 2)
        UI.Tex(b, ART .. 'mine.png')
        UI.Show(b, true)
    end
    -- sudden death: a shadow where a bomb from the sky is about to land
    for i, b in win.cells.fall do
        if not (Wd.falls and Wd.falls[i]) then UI.Show(b, false) end
    end
    for i, _ in (Wd.falls or {}) do
        local b = CellBitmap('fall', i, 7)
        UI.Tex(b, ART .. 'fall.png')
        UI.Show(b, true)
    end
end

local function DrawBombs(Wd, now)
    local list = {}
    for k = 1, table.getn(Wd.bombs) do table.insert(list, Wd.bombs[k]) end
    for k = 1, table.getn(Wd.pending or {}) do
        local pb = Wd.pending[k]
        if not Rules.BombAt(Wd, pb.x, pb.y) then table.insert(list, { x = pb.x, y = pb.y, off = 0, slide = 0, timer = Rules.FUSE }) end
    end
    for k = 1, math.max(table.getn(list), table.getn(win.bombs)) do
        local b = list[k]
        local bmp = win.bombs[k]
        if b then
            if not bmp then
                bmp = Bitmap(win.arena, ART .. 'bomb.png')
                bmp:DisableHitTest()
                UI.Over(bmp, win.arena, 5)
                win.bombs[k] = bmp
            end
            local x, y = b.x, b.y
            if b.slide and b.slide > 0 then
                x = x + Rules.DX[b.slide] * b.off
                y = y + Rules.DY[b.slide] * b.off
            end
            -- breathing, and a red flash in the last moments
            local pulse = 1 + 0.07 * math.sin(now * 9 + k)
            local size = floor(28 * pulse)
            local px, py = CellPos(x, y)
            bmp.Left:Set(win.arena.Left() + S(px + (CELL - size) / 2))
            bmp.Top:Set(win.arena.Top() + S(py + (CELL - size) / 2 - 1))
            bmp.Width:Set(S(size))
            bmp.Height:Set(S(size))
            local flash = b.timer < 0.7 and floor(now * 12) - floor(now * 12 / 2) * 2 == 0
            UI.Tex(bmp, ART .. (flash and 'bomb_flash.png' or 'bomb.png'))
            UI.Show(bmp, true)
        elseif bmp then
            UI.Show(bmp, false)
        end
    end
end

-- where a commander is drawn: mine as I move it, the others eased towards the host's word
local function DrawPlayers(Wd, now, dt)
    local mySeat = win.svc:MySeat()
    for k = 1, Net.MAX_SEATS do
        local spr = win.players[k]
        local P = Wd.players[k]
        if not P or P.left and not P.alive then
            UI.Show(spr.body, false)
            UI.Show(spr.shield, false)
            UI.Show(spr.curse, false)
        else
            local d = win.display[k]
            local x, y = P.x, P.y
            local moving = P.moving
            local dir = P.dir or 2
            if k == mySeat and Wd.me and Wd.me.alive ~= false then
                x, y, moving, dir = Wd.me.x, Wd.me.y, Wd.me.moving, Wd.me.dir or dir
            elseif P.alive and P.moving and Wd.received then
                -- on along its way since the snapshot, not past the cell it goes to
                local age = math.min(0.15, now - Wd.received)
                local speed = Rules.SPEED_BASE + (P.sp or 0) * Rules.SPEED_STEP
                local t = math.min(1, P.t + age * speed)
                x = P.fx + (P.tx - P.fx) * t
                y = P.fy + (P.ty - P.fy) * t
            end
            if not d or math.abs(d.x - x) + math.abs(d.y - y) > 2 or k == mySeat then
                d = { x = x, y = y }
                win.display[k] = d
            else
                local f = math.min(1, dt * 18)
                d.x = d.x + (x - d.x) * f
                d.y = d.y + (y - d.y) * f
            end
            local color = SeatColor(k)
            local tex
            local alpha = 1
            if P.alive then
                win.deaths[k] = nil
                local step = 0
                if moving then
                    local phase = floor(now * 8) - floor(now * 8 / 4) * 4
                    if phase == 1 then step = 1 elseif phase == 3 then step = 2 end
                end
                tex = 'p_' .. color .. '_' .. dir .. '_' .. step .. '.png'
                if P.grace and floor(now * 10) - floor(now * 10 / 2) * 2 == 0 then alpha = 0.4 end
            else
                win.deaths[k] = win.deaths[k] or now
                local gone = now - win.deaths[k]
                tex = 'p_' .. color .. '_dead.png'
                alpha = math.max(0, 1 - gone / 1.2)
            end
            local px, py = CellPos(d.x, d.y)
            spr.body.Left:Set(win.arena.Left() + S(px))
            spr.body.Top:Set(win.arena.Top() + S(py - 5))
            UI.Tex(spr.body, ART .. tex)
            if spr.body._nlAlpha ~= alpha then
                spr.body._nlAlpha = alpha
                spr.body:SetAlpha(alpha)
            end
            UI.Show(spr.body, alpha > 0)
            local shield = P.alive and P.shield
            if shield then
                spr.shield.Left:Set(win.arena.Left() + S(px - 4))
                spr.shield.Top:Set(win.arena.Top() + S(py - 9))
            end
            UI.Show(spr.shield, shield)
            local cursed = P.alive and P.curse ~= nil
            if cursed then
                spr.curse.Left:Set(win.arena.Left() + S(px + 9))
                spr.curse.Top:Set(win.arena.Top() + S(py - 19 + math.sin(now * 6) * 2))
            end
            UI.Show(spr.curse, cursed)
            -- depth: lower on the screen draws over
            local depth = 8 + floor(d.y)
            if spr.depth ~= depth then
                spr.depth = depth
                UI.Over(spr.body, win.arena, depth)
                UI.Over(spr.shield, win.arena, depth + 1)
                UI.Over(spr.curse, win.arena, depth + 1)
            end
        end
    end
end

----------------------------------------------------------------------------
-- the panel on the right
----------------------------------------------------------------------------

local function TimeText(t)
    t = math.max(0, math.ceil(t))
    return floor(t / 60) .. ':' .. string.format('%02d', t - floor(t / 60) * 60)
end

local POWER_ITEMS = { { 'b', 'bombs' }, { 'f', 'fire' }, { 's', 'sp' }, { 't', 'traps' } }

local function DrawPanel(Wd)
    local svc = win.svc
    local at = svc.at
    local playing = Wd ~= nil and Wd.phase ~= 'over'
    -- round and time
    if Wd and Wd.phase == 'over' then
        UI.Txt(win.round, 'MATCH OVER')
        UI.Txt(win.timer, '')
    elseif Wd and Wd.round then
        UI.Txt(win.round, 'ROUND ' .. Wd.round)
        if Wd.sudden then
            UI.Txt(win.timer, 'HURRY UP!')
            UI.Col(win.timer, C.bad)
        elseif Wd.phase == 'countdown' then
            UI.Txt(win.timer, TimeText(Wd.timeLeft))
            UI.Col(win.timer, C.dim)
        else
            UI.Txt(win.timer, TimeText(Wd.timeLeft))
            UI.Col(win.timer, (Wd.timeLeft < 20) and C.accent or C.text)
        end
    else
        UI.Txt(win.round, 'ROOM')
        UI.Txt(win.timer, '')
    end
    -- the seats
    local names = (Wd and Wd.names) or (at and at.seats) or {}
    local bots = (Wd and Wd.bots) or (at and at.bots) or {}
    local winsNeeded = (Wd and Wd.winsNeeded) or (at and at.set and at.set.wins) or 3
    for k = 1, Net.MAX_SEATS do
        local row = win.rows[k]
        local name = names[k]
        local on = name ~= nil
        UI.Show(row.face, on)
        UI.Show(row.name, on)
        UI.Show(row.wins, on)
        UI.Show(row.bg, on)
        if on then
            UI.Tex(row.face, ART .. 'face_' .. SeatColor(k) .. '.png')
            UI.SetFitted(row.name, name, 120)
            local P = Wd and Wd.players and Wd.players[k]
            local wins = (P and P.wins) or 0
            UI.Txt(row.wins, wins .. ' / ' .. winsNeeded)
            local alive = not P or P.alive or not playing
            if P and P.left then alive = false end
            UI.Col(row.name, alive and C.text or C.faint)
            UI.Col(row.wins, (wins > 0) and C.accent or C.faint)
            local me = k == svc:MySeat()
            UI.Col(row.bg, me and C.rowHi or C.row)
        end
    end
    -- my powers
    local me = Wd and Wd.players and Wd.players[svc:MySeat()]
    local showPowers = me ~= nil and playing
    UI.Show(win.powersTitle, showPowers)
    for k = 1, table.getn(win.powers) do
        local pw = win.powers[k]
        UI.Show(pw.icon, showPowers)
        UI.Show(pw.text, showPowers)
        if showPowers then
            local value = me[pw.key] or 0
            if pw.key == 'sp' then value = value + 1 end
            UI.Txt(pw.text, tostring(value))
        end
    end
    local extras = {}
    if showPowers then
        if me.kick then table.insert(extras, 'Kick') end
        if me.pierce then table.insert(extras, 'Pierce') end
        if me.shield then table.insert(extras, 'Shield') end
        if me.curse then table.insert(extras, (Rules.CURSE_NAMES[me.curse] or me.curse) .. ' ' .. math.ceil(me.curseLeft or 0) .. ' s') end
    end
    UI.Show(win.extras, showPowers)
    UI.SetFitted(win.extras, table.concat(extras, ', '), RW - 8)
    UI.Col(win.extras, (showPowers and me.curse) and C.bad or C.good)
    -- the button
    if svc.host then win.leave:SetLabel('CLOSE ROOM') else win.leave:SetLabel('LEAVE ROOM') end
end

----------------------------------------------------------------------------
-- the room (before the match, and after it)
----------------------------------------------------------------------------

local SETTING_TEXT = {
    wins = function(v) if v == 1 then return '1 round' end return v .. ' rounds' end,
    time = function(v) return TimeText(v) .. ' a round' end,
    items = function(v) if v == 'few' then return 'Few items' elseif v == 'many' then return 'Many items' end return 'Normal items' end,
    bot = function(v) if v == 'easy' then return 'Easy bots' elseif v == 'hard' then return 'Hard bots' end return 'Normal bots' end,
}

local function ResultLine(Wd)
    if not Wd or Wd.phase ~= 'over' then return nil end
    local w = Wd.winner
    if w and w > 0 and Wd.names and Wd.names[w] then return Wd.names[w] .. ' wins the match!' end
    return 'The match is over.'
end

local function DrawRoom(Wd)
    local svc = win.svc
    local at = svc.at
    local r = win.room
    local inRoom = at ~= nil and at.role ~= 'pending'
    local show = inRoom and (Wd == nil or Wd.phase == 'over')
    UI.Show(r.group, show)
    if not show then return end
    local host = svc.host ~= nil
    local title = (at.host == svc:Me()) and 'Your room' or (at.host .. "'s room")
    UI.Txt(r.title, title)
    local result = ResultLine(Wd)
    UI.Show(r.result, result ~= nil)
    if result then UI.Txt(r.result, result) end
    local seats = at.seats or {}
    local bots = at.bots or {}
    for k = 1, Net.MAX_SEATS do
        local row = r.seats[k]
        local name = seats[k]
        local on = name ~= nil
        UI.Show(row.face, on)
        UI.Show(row.name, on)
        UI.Show(row.tag, on)
        row.remove:SetShown(on and host and k > 1)
        UI.Show(row.empty, not on)
        if on then
            UI.Tex(row.face, ART .. 'face_' .. SeatColor(k) .. '.png')
            UI.SetFitted(row.name, name, 150)
            if bots[k] and bots[k] ~= '' then
                UI.Txt(row.tag, 'bot, ' .. bots[k])
            elseif k == 1 then
                UI.Txt(row.tag, 'host')
            else
                UI.Txt(row.tag, '')
            end
        end
    end
    local set = at.set or Net.DEFAULTS
    for _, key in { 'wins', 'time', 'items', 'bot' } do
        local st = r.settings[key]
        st:SetValue(SETTING_TEXT[key](set[key]))
        st:SetEnabled(host)
    end
    r.addBot:SetShown(host)
    r.addBot:SetEnabled(table.getn(seats) < Net.MAX_SEATS)
    r.start:SetShown(host)
    r.start:SetEnabled(svc:CanStart())
    r.start:SetLabel(Wd and 'NEW MATCH' or 'START')
    r.sit:SetShown(not host and at.role == 'watch' and not at.playing)
    local wait = ''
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
    UI.SetFitted(r.wait, wait, 400)
end

----------------------------------------------------------------------------
-- banners over the arena
----------------------------------------------------------------------------

local function DrawBanner(Wd, now)
    local text, sub = nil, nil
    if Wd and Wd.phase == 'countdown' then
        text = tostring(math.max(1, math.ceil(Wd.timer)))
        sub = 'Round ' .. Wd.round
        win.goAt = nil
    elseif Wd and Wd.phase == 'play' then
        win.goAt = win.goAt or now
        if now - win.goAt < 0.8 then text = 'GO!' end
    elseif Wd and Wd.phase == 'roundover' then
        local w = Wd.roundWinner
        if w and w > 0 and Wd.names and Wd.names[w] then
            text = Wd.names[w] .. ' wins the round'
        else
            text = 'Draw!'
        end
        sub = 'Next round in ' .. math.max(0, math.ceil(Wd.timer)) .. ' s'
        if Wd.winner then sub = nil end
    end
    if Wd and Wd.phase == 'play' and Wd.sudden and Wd.timeLeft <= 0 and not win.hurryShown then
        win.hurryShown = now
    end
    if win.hurryShown and Wd and Wd.phase == 'play' and now - win.hurryShown < 2.5 and not text then
        text = 'HURRY UP!'
        sub = 'The walls close in and bombs fall from the sky.'
    end
    if Wd and Wd.phase ~= 'play' then win.hurryShown = nil end
    local mySeat = win.svc:MySeat()
    local me = Wd and Wd.players and Wd.players[mySeat]
    if not text and Wd and Wd.phase == 'play' and me and not me.alive then
        sub = 'You are out. Watch the others finish the round.'
    end
    if not text and Wd and Wd.phase == 'play' and not win.hasKeys and me and me.alive then
        sub = 'Click the arena to play (the keyboard is with the chat).'
    end
    UI.Show(win.bannerBg, text ~= nil)
    UI.Show(win.banner, text ~= nil)
    if text then
        UI.Txt(win.banner, text)
    end
    UI.Show(win.bannerSub, sub ~= nil)
    if sub then UI.Txt(win.bannerSub, sub) end
end

----------------------------------------------------------------------------
-- what a pickup gave, rising over the player who took it
----------------------------------------------------------------------------

local PICKUP_TEXT = { b = '+1 Bomb', f = '+1 Fire', s = 'Speed up', k = 'Kick', p = 'Pierce', h = 'Shield',
                      m = 'Full fire', t = '+2 Trap bombs', x = 'Skull!' }
local POPUP_TIME = 1.2
local POPUPS = 8

local function Popup(seat, item, now)
    local d = win.display[seat]
    local text = PICKUP_TEXT[item]
    if not d or not text then return end
    -- a free label, or the oldest one
    local pick = nil
    for k = 1, table.getn(win.popups) do
        local p = win.popups[k]
        if not pick or p.born < pick.born then pick = p end
    end
    if table.getn(win.popups) < POPUPS and (not pick or now - pick.born < POPUP_TIME) then
        pick = { born = 0, label = UI.Label(win.arena, '', 13, 'ffffffff', UI.FONT_BIG, 0, 0, 40) }
        pick.label:SetDropShadow(true)
        table.insert(win.popups, pick)
    end
    pick.born = now
    pick.x, pick.y = d.x, d.y
    UI.Txt(pick.label, text)
    if item == 'x' then UI.Col(pick.label, 'ffff6a5a') else UI.Col(pick.label, 'ffffffff') end
end

local function DrawPopups(now)
    for k = 1, table.getn(win.popups) do
        local p = win.popups[k]
        local age = now - p.born
        if age >= POPUP_TIME then
            UI.Show(p.label, false)
        else
            local px, py = CellPos(p.x, p.y)
            local label = p.label
            label.Left:Set(win.arena.Left() + S(px + CELL / 2) - floor(label.Width() / 2))
            label.Top:Set(win.arena.Top() + S(py - 16 - age * 20))
            label:SetAlpha(math.max(0, math.min(1, (POPUP_TIME - age) / 0.4)))
            UI.Show(label, true)
        end
    end
end

----------------------------------------------------------------------------
-- sounds of what happened
----------------------------------------------------------------------------

local function PlayEvents(Wd, now)
    local list = win.svc:TakeEvents()
    local mySeat = win.svc:MySeat()
    local boom = false
    for k = 1, table.getn(list) do
        local e = list[k]
        local kind = string.sub(e, 1, 1)
        if kind == 'X' then
            boom = true
        elseif kind == 'P' then
            local seat = tonumber(string.sub(e, 2, -2))
            if seat == mySeat then Sound('UI_MFD_checklist') end
            if seat then Popup(seat, string.sub(e, -1), now) end
        elseif kind == 'D' then
            if tonumber(string.sub(e, 2)) == mySeat then Sound('UI_Menu_Error_01') end
        elseif kind == 'G' then
            Sound('UI_Announcement_Open')
        elseif kind == 'S' then
            Sound('UI_Menu_Error_01')
        elseif kind == 'E' then
            local w = tonumber(string.sub(e, 2))
            if w and w > 0 and w == mySeat then Sound('UI_END_Game_Victory') else Sound('UI_Announcement_Close') end
        elseif kind == 'H' then
            Sound('UI_Tab_Click_02')
        elseif kind == 'A' then
            Sound('UI_Tab_Click_01')
        end
    end
    if boom and now - (win.lastBoom or 0) > 0.08 then
        win.lastBoom = now
        Sound('UI_Economy_Click')
    end
end

----------------------------------------------------------------------------
-- every frame
----------------------------------------------------------------------------

local function Frame(dt)
    if not win or IsDestroyed(win.frame) then return end
    local svc = win.svc
    local now = CurrentTime()
    if win.hasKeys then svc:SetWant(Want()) end
    svc:ClientFrame(dt)
    local Wd = svc.world
    local arenaOn = Wd ~= nil and Wd.W ~= nil and Wd.grid ~= nil and Wd.phase ~= 'over'
    -- showing the arena shows every bitmap in it again: everything is drawn anew after it
    if arenaOn and win.arena:IsHidden() then win.mapVersion = nil end
    UI.Show(win.arena, arenaOn)
    if arenaOn then
        if win.arenaKey ~= Wd.mid .. ':' .. Wd.round then BuildArena(Wd) end
        DrawMap(Wd)
        DrawFlames(Wd)
        DrawBombs(Wd, now)
        DrawPlayers(Wd, now, dt)
        PlayEvents(Wd, now)
        DrawPopups(now)
    end
    -- the keyboard while I play; back to the chat when I am out
    local mine = Wd and Wd.players and Wd.players[svc:MySeat()]
    local playing = arenaOn and mine and mine.alive and (Wd.phase == 'countdown' or Wd.phase == 'play')
    if not playing and win.hasKeys then GiveKeyboard() end
    if playing and win.wantKeys and not win.hasKeys then TakeKeyboard() end
    if not playing then win.wantKeys = true end
    DrawBanner(arenaOn and Wd or nil, now)
end

local function Render()
    if not win or IsDestroyed(win.frame) then return end
    local svc = win.svc
    if not svc.at then
        CloseWindow()
        return
    end
    win.frame.close:SetShown(true)
    local Wd = svc.world
    local title = 'Blast Arena'
    if svc.at then title = title .. ': ' .. ((svc.at.host == svc:Me()) and 'your room' or (svc.at.host .. "'s room")) end
    UI.SetFitted(win.frame.title, title, W - 80)
    DrawRoom(Wd)
    DrawPanel(Wd)
    local notice = svc:CurrentNotice()
    if notice then
        UI.SetFitted(win.help, notice.text, AW)
        UI.Col(win.help, C.accent)
    else
        UI.Txt(win.help, 'Arrows or WASD: move    Space: bomb    E or Enter: trap bomb    Esc: chat')
        UI.Col(win.help, C.dim)
    end
end

----------------------------------------------------------------------------
-- building the window
----------------------------------------------------------------------------

local function BuildRoom(body)
    local r = { seats = {}, settings = {} }
    local g = UI.NewGroup(body, AX, AY, AW, AH, 50)
    r.group = g
    UI.Panel(g, 0, 0, AW, AH, C.panel, C.line, 1)
    r.title = UI.Label(g, '', 20, C.text, UI.FONT_BIG, 20, 16, 6)
    r.result = UI.Label(g, '', 15, C.accent, UI.FONT_BOLD, 20, 46, 6)
    UI.Label(g, 'PLAYERS', 10, C.dim, UI.FONT_BOLD, 20, 76, 6)
    for k = 1, Net.MAX_SEATS do
        local y = 94 + (k - 1) * 40
        local row = {}
        UI.Rect(g, C.row, 20, y, 300, 34, 2)
        UI.Rect(g, COLOR_HEX[SeatColor(k)] or C.accent, 20, y, 4, 34, 3)
        row.face = UI.Image(g, ART .. 'face_red.png', 32, y + 5, 24, 24, 4)
        row.name = UI.Label(g, '', 14, C.text, UI.FONT_BOLD, 64, y + 4, 6)
        row.tag = UI.Label(g, '', 11, C.dim, UI.FONT, 64, y + 20, 6)
        row.empty = UI.Label(g, 'empty seat', 12, C.faint, UI.FONT, 64, y + 10, 6)
        local index = k
        row.remove = UI.Button(g, 'X', 'ghost', 286, y + 4, 28, 26, function()
            local svc = Svc()
            if svc then svc:RemoveSeat(index) end
        end, 12, 8)
        r.seats[k] = row
    end
    UI.Label(g, 'SETTINGS', 10, C.dim, UI.FONT_BOLD, 344, 76, 6)
    local keys = { 'wins', 'time', 'items', 'bot' }
    local labels = { 'Wins to take the match', 'Round time (then sudden death)', 'Items in the crates', 'Bots' }
    for i = 1, 4 do
        local key = keys[i]
        local y = 94 + (i - 1) * 58
        UI.Label(g, labels[i], 11, C.dim, UI.FONT, 344, y, 6)
        r.settings[key] = UI.Stepper(g, 344, y + 18, 244, function(dir)
            local svc = Svc()
            if svc then svc:StepSetting(key, dir) end
        end, 8)
    end
    r.addBot = UI.Button(g, 'ADD A BOT', 'normal', 344, 336, 244, 34, function()
        local svc = Svc()
        if svc then svc:AddBot() end
    end, 13, 8)
    r.start = UI.Button(g, 'START', 'primary', 344, 380, 244, 44, function()
        local svc = Svc()
        if svc then svc:Start() end
    end, 15, 8)
    r.sit = UI.Button(g, 'TAKE A SEAT', 'primary', 344, 380, 244, 44, function()
        local svc = Svc()
        if svc then svc:Sit() end
    end, 14, 8)
    r.wait = UI.Label(g, '', 12, C.dim, UI.FONT, 20, 446, 6)
    return r
end

local function Build(parent, svc)
    win = { svc = svc, cells = { block = {}, item = {}, flame = {}, mine = {}, fall = {} }, bombs = {}, players = {},
            display = {}, deaths = {}, held = {}, order = {}, ox = 0, oy = 0, wantKeys = true, rows = {}, powers = {},
            popups = {} }
    local frame = UI.Frame(parent, 'Blast Arena', PREF, W, H, function() OnCloseButton() end)
    win.frame = frame
    local body = frame.body

    -- the arena
    UI.Rect(body, 'ff0c0e10', AX, AY, AW, AH, 1)
    local arena = UI.NewGroup(body, AX, AY, AW, AH, 2)
    win.arena = arena
    win.floorTex = UI.Image(arena, ART .. 'floor_grass_15x13.png', 0, 0, AW, AH, 1)
    for k = 1, Net.MAX_SEATS do
        local spr = {}
        spr.body = UI.Image(arena, ART .. 'p_red_2_0.png', 0, 0, CELL, CELL, 8)
        spr.shield = UI.Image(arena, ART .. 'shield.png', 0, 0, 40, 40, 9)
        spr.curse = UI.Image(arena, ART .. 'curse.png', 0, 0, 14, 14, 9)
        win.players[k] = spr
    end
    -- the mouse and the keyboard
    local hit = Bitmap(body)
    hit:SetSolidColor('00000000')
    UI.Place(hit, body, AX, AY, AW, AH)
    UI.Over(hit, body, 20)
    win.hit = hit
    hit.HandleEvent = function(self, event)
        local t = event.Type
        if t == 'ButtonPress' then
            win.wantKeys = true
            TakeKeyboard()
            return true
        elseif t == 'KeyDown' or t == 'KeyUp' then
            local ok, handled = pcall(OnKey, event)
            if not ok then WARN('NuggetsLobby: Blast Arena keys failed: ' .. tostring(handled)) end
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
            GiveKeyboard(true)
        end
    end

    -- banners
    win.bannerBg = UI.Rect(body, 'b0000000', AX, AY + 190, AW, 90, 44)
    win.banner = UI.Label(body, '', 34, 'ffffffff', UI.FONT_BIG, 0, AY + 200, 45)
    UI.CenterX(win.banner, body, AX, AW)
    win.bannerSub = UI.Label(body, '', 13, C.dim, UI.FONT, 0, AY + 250, 45)
    UI.CenterX(win.bannerSub, body, AX, AW)

    -- the room (over the arena)
    win.room = BuildRoom(body)

    -- under the arena
    win.help = UI.Label(body, '', 12, C.dim, UI.FONT, AX, AY + AH + 12, 6)

    -- the right
    win.round = UI.Label(body, '', 11, C.dim, UI.FONT_BOLD, RX, 14, 6)
    win.timer = UI.Label(body, '', 26, C.text, UI.FONT_BIG, RX, 30, 6)
    UI.Label(body, 'SCORE', 10, C.dim, UI.FONT_BOLD, RX, 76, 6)
    for k = 1, Net.MAX_SEATS do
        local y = 92 + (k - 1) * 30
        local row = {}
        row.bg = UI.Rect(body, C.row, RX, y, RW, 27, 2)
        row.face = UI.Image(body, ART .. 'face_red.png', RX + 4, y + 2, 22, 22, 4)
        row.name = UI.Label(body, '', 12, C.text, UI.FONT_BOLD, RX + 32, y + 6, 6)
        row.wins = UI.Label(body, '', 12, C.accent, UI.FONT_BOLD, 0, y + 6, 6)
        UI.RightAt(row.wins, body, RX + RW - 8)
        win.rows[k] = row
    end
    win.powersTitle = UI.Label(body, 'YOUR POWERS', 10, C.dim, UI.FONT_BOLD, RX, 340, 6)
    for k = 1, table.getn(POWER_ITEMS) do
        local x = RX + (k - 1) * 50
        local pw = { key = POWER_ITEMS[k][2] }
        pw.icon = UI.Image(body, ART .. 'item_' .. POWER_ITEMS[k][1] .. '.png', x, 356, 28, 28, 4)
        pw.text = UI.Label(body, '', 14, C.text, UI.FONT_BOLD, x + 31, 362, 6)
        win.powers[k] = pw
    end
    win.extras = UI.Label(body, '', 12, C.good, UI.FONT_BOLD, RX, 392, 6)
    win.sound = UI.Toggle(body, 'Sound', RX, 440, not svc.soundOff, function(on) svc.soundOff = not on end, 8)
    win.leave = UI.Button(body, 'LEAVE ROOM', 'danger', RX, 474, RW, 34, function()
        local s = Svc()
        if not s then return end
        local Wd = s.world
        local playing = Wd and Wd.phase ~= 'over'
        local function Go()
            local s2 = Svc()
            if s2 then s2:Leave() end
            CloseWindow()
        end
        if s.host and playing then
            UI.Confirm(win.frame, 'Close your room and end the match for everyone?', 'Close room', 'Cancel', Go)
        elseif playing and s:MySeat() > 0 then
            UI.Confirm(win.frame, 'Leave the match? Your commander is out of it.', 'Leave', 'Stay', Go)
        else
            Go()
        end
    end, 13, 8)

    local frameRef = frame
    hit.OnFrame = function(self, delta)
        local ok, err = pcall(Frame, delta or 0.016)
        if not ok then
            WARN('NuggetsLobby: Blast Arena frame failed: ' .. tostring(err))
        end
    end
    hit:SetNeedsFrameUpdate(true)
    win.listener = svc:Listen(function(s, what) Render() end)
    ForkThread(function()
        while win and win.frame == frameRef and not IsDestroyed(frameRef) do
            local ok, err = pcall(Render)
            if not ok then WARN('NuggetsLobby: Blast Arena window failed: ' .. tostring(err)) end
            WaitSeconds(0.25)
        end
    end)
    frame.OnDestroy = function(self)
        if win and win.frame == frameRef then
            GiveKeyboard()
            svc:Unlisten(win.listener)
            win = nil
        end
    end
    Render()
end

-- the X: the window goes; you stay in the room (the hub shows it)
function OnCloseButton()
    CloseWindow()
end

--- Every change of the service: the window opens when a match I am in starts.
function OnService(svc, what, extra)
    if what ~= 'match' or not extra or IsOpen() or not svc.at then return end
    if extra.started or extra.phase == 'countdown' then
        local ok, Games = pcall(import, ROOT .. 'minigames.lua')
        local layer = ok and Games and Games.Layer()
        if layer then Open(layer, svc) end
    end
end

--- Opens the window on my room (or raises it).
function Open(layer, svc)
    if not svc or not svc.at then return end
    if win and not IsDestroyed(win.frame) then
        UI.Raise(win.frame)
        return
    end
    Build(layer, svc)
end

function CloseWindow()
    if win and not IsDestroyed(win.frame) then
        local frame = win.frame
        GiveKeyboard()
        frame:Destroy()
    end
    win = nil
end

function IsOpen()
    return win ~= nil and not IsDestroyed(win.frame)
end
