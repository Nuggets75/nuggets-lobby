-- Nuggets custom lobby: the Battleship window.
--
-- Your fleet on the left, the enemy waters on the right. First the fleet is placed: pick a
-- ship, then a square (right click turns it; a click on a placed ship picks it up again), or
-- RANDOM. Then the players take turns to fire: hits burn, misses splash, and a sunk ship is
-- announced and drawn on the sea. The fleets below the seas show what is still afloat.
--
-- The game is in net.lua (service) and rules.lua.

local ROOT = string.gsub(__moduleinfo.name, 'battleship/[^/]*$', '')
local UI    = import(ROOT .. 'ui.lua')
local Rules = import(ROOT .. 'battleship/rules.lua')
local Net   = import(ROOT .. 'battleship/net.lua')

local Bitmap = import('/lua/maui/bitmap.lua').Bitmap

local C = UI.COLORS
local ART = ROOT .. 'battleship/art/'
local PREF = 'NuggetsLobby_BattleshipWindow_v1'
local W, H = 800, 560
local CELL = 34
local N = Rules.SIZE
local LX, RX, BY = 42, 438, 86

local floor = math.floor

local win = nil
local challengeWin = nil

local function Sound(cue)
    if win and win.svc and not win.svc:Settings().sound then return end
    UI.PlayCue(cue)
end

local function Game()
    if not win then return nil end
    return win.svc.games[win.gid]
end

----------------------------------------------------------------------------
-- the seas
----------------------------------------------------------------------------

local function ShipTex(k, across, sunk)
    local tex = ART .. 'ship_' .. Rules.FLEET[k].key .. (across and '_h' or '_v')
    if sunk then tex = tex .. '_sunk' end
    return tex .. '.png'
end

local function PlaceShipBitmap(bmp, sea, ship)
    local len = Rules.FLEET[ship.k].len
    local w, h = len * CELL, CELL
    if not ship.across then w, h = CELL, len * CELL end
    UI.Place(bmp, sea, (ship.x - 1) * CELL, (ship.y - 1) * CELL, w, h)
end

-- a ship from the cells it covered (a sunk enemy ship)
local function ShipFromCells(k, cells)
    if type(cells) ~= 'table' or table.getn(cells) == 0 then return nil end
    local minI, maxI = cells[1], cells[1]
    for c = 1, table.getn(cells) do
        if cells[c] < minI then minI = cells[c] end
        if cells[c] > maxI then maxI = cells[c] end
    end
    local x1, y1 = Rules.XY(minI)
    local x2, y2 = Rules.XY(maxI)
    return { k = k, x = x1, y = y1, across = y1 == y2 and x2 > x1 }
end

local function Marker(list, sea, i, depth)
    local m = list[i]
    if not m then
        local x, y = Rules.XY(i)
        m = UI.Image(sea, ART .. 'miss.png', (x - 1) * CELL, (y - 1) * CELL, CELL, CELL, depth)
        list[i] = m
    end
    return m
end

local function DrawSeas()
    local G = Game()
    if not G then return end
    local placing = G.phase == 'place' and not G.ready
    -- my fleet
    local fleet = G.fleet or win.draft
    for k = 1, table.getn(Rules.FLEET) do
        local bmp = win.myShips[k]
        local ship = nil
        for s = 1, table.getn(fleet) do
            if fleet[s].k == k then ship = fleet[s] end
        end
        if ship then
            UI.Tex(bmp, ShipTex(k, ship.across, G.sunkMine[k]))
            PlaceShipBitmap(bmp, win.mySea, ship)
            UI.Show(bmp, true)
        else
            UI.Show(bmp, false)
        end
    end
    for _, shot in G.theirShots do
        local m = Marker(win.myMarks, win.mySea, shot.i, 6)
        UI.Tex(m, ART .. (shot.hit and 'hit.png' or 'miss.png'))
        UI.Show(m, true)
    end
    -- the ghost of the ship being placed
    local ghost = win.ghost
    if placing and win.hover and win.hoverSea == 'mine' and win.selected then
        local x, y = Rules.XY(win.hover)
        local ship = { k = win.selected, x = x, y = y, across = win.across }
        local ok = Rules.Fits(win.draft, ship)
        UI.Tex(ghost, ShipTex(win.selected, win.across, false))
        PlaceShipBitmap(ghost, win.mySea, ship)
        ghost:SetAlpha(ok and 0.8 or 0.35)
        UI.Show(ghost, true)
        local len = Rules.FLEET[win.selected].len
        local w, h = len * CELL, CELL
        if not win.across then w, h = CELL, len * CELL end
        UI.Place(win.ghostTint, win.mySea, (x - 1) * CELL, (y - 1) * CELL, w, h)
        UI.Col(win.ghostTint, ok and '3046d36a' or '50e04646')
        UI.Show(win.ghostTint, true)
    else
        UI.Show(ghost, false)
        UI.Show(win.ghostTint, false)
    end

    -- the enemy waters
    local sunkShips = {}
    for _, shot in G.myShots do
        if shot.k and shot.k > 0 then
            local ship = ShipFromCells(shot.k, shot.cells)
            if ship then sunkShips[shot.k] = ship end
        end
    end
    for k = 1, table.getn(Rules.FLEET) do
        local bmp = win.theirShips[k]
        local ship = sunkShips[k]
        local revealed = false
        if not ship and G.oppFleet and G.phase == 'over' then
            for s = 1, table.getn(G.oppFleet) do
                if G.oppFleet[s].k == k then ship = G.oppFleet[s] end
            end
            revealed = ship ~= nil
        end
        if ship then
            UI.Tex(bmp, ShipTex(k, ship.across, not revealed))
            PlaceShipBitmap(bmp, win.theirSea, ship)
            bmp:SetAlpha(revealed and 0.55 or 1)
            UI.Show(bmp, true)
        else
            UI.Show(bmp, false)
        end
    end
    for _, shot in G.myShots do
        local m = Marker(win.theirMarks, win.theirSea, shot.i, 6)
        UI.Tex(m, ART .. (shot.hit and 'hit.png' or 'miss.png'))
        UI.Show(m, true)
    end
    if G.pending then
        local m = Marker(win.theirMarks, win.theirSea, G.pending.i, 6)
        UI.Tex(m, ART .. 'aim.png')
        UI.Show(m, true)
    end
    -- aiming
    local svc = win.svc
    local aiming = svc:MyTurn(G) and win.hover and win.hoverSea == 'theirs'
    if aiming then
        for _, shot in G.myShots do
            if shot.i == win.hover then aiming = false end
        end
    end
    if aiming then
        local x, y = Rules.XY(win.hover)
        UI.Place(win.aim, win.theirSea, (x - 1) * CELL, (y - 1) * CELL, CELL, CELL)
        UI.Show(win.aim, true)
    else
        UI.Show(win.aim, false)
    end
end

----------------------------------------------------------------------------
-- the rest of the window
----------------------------------------------------------------------------

local function HitsOn(G, k, mine)
    local n = 0
    if mine then
        if not G.fleet then return 0 end
        for s = 1, table.getn(G.fleet) do
            if G.fleet[s].k == k then
                local cells = Rules.Cells(G.fleet[s])
                for c = 1, table.getn(cells) do
                    if G.hits[cells[c]] then n = n + 1 end
                end
            end
        end
    end
    return n
end

local function DrawFleets(G)
    for k = 1, table.getn(Rules.FLEET) do
        local def = Rules.FLEET[k]
        -- mine
        local row = win.myList[k]
        local sunk = G.sunkMine[k]
        UI.Tex(row.icon, ART .. 'mini_' .. def.key .. (sunk and '_sunk' or '') .. '.png')
        local hits = HitsOn(G, k, true)
        if sunk then
            UI.Txt(row.state, 'sunk')
            UI.Col(row.state, C.bad)
        elseif hits > 0 then
            UI.Txt(row.state, hits .. ' of ' .. def.len .. ' hit')
            UI.Col(row.state, C.accent)
        else
            UI.Txt(row.state, 'afloat')
            UI.Col(row.state, C.faint)
        end
        UI.Col(row.name, sunk and C.faint or C.text)
        -- theirs
        local trow = win.theirList[k]
        local tsunk = G.sunkTheirs[k]
        UI.Tex(trow.icon, ART .. 'mini_' .. def.key .. (tsunk and '_sunk' or '') .. '.png')
        UI.Txt(trow.state, tsunk and 'sunk' or 'afloat')
        UI.Col(trow.state, tsunk and C.good or C.faint)
        UI.Col(trow.name, tsunk and C.faint or C.text)
    end
end

local function StatusText(G)
    local svc = win.svc
    local opp = G.opp
    if G.role == 'bot' then opp = 'The computer' end
    if G.phase == 'place' then
        if not G.ready then return 'Place your fleet', 'Pick a ship, then a square. Right click turns it.' end
        return 'Waiting for ' .. opp .. ' to place their fleet', nil
    elseif G.phase == 'battle' then
        local shots = table.getn(G.myShots)
        local sunk = 0
        for k, _ in G.sunkTheirs do sunk = sunk + 1 end
        local line = shots .. ' shots fired, ' .. sunk .. ' of 5 ships sunk'
        if svc:MyTurn(G) then return 'Your turn: fire at the enemy waters', line end
        if G.pending then return 'Firing...', line end
        return opp .. ' is aiming...', line
    end
    if G.result == 'win' then
        local why = 'You sank the whole enemy fleet in ' .. table.getn(G.myShots) .. ' shots.'
        if G.why == 'resign' then why = opp .. ' resigned.' elseif G.why == 'abandon' then why = opp .. ' left the lobby.' end
        return 'Victory!', why
    end
    local why = opp .. ' sank your whole fleet.'
    if G.why == 'resign' then why = 'You resigned.' end
    return 'Defeat', why
end

local function Render()
    if not win or IsDestroyed(win.frame) then return end
    local G = Game()
    if not G then return end
    win.frame.close:SetShown(true)
    local svc = win.svc
    local title = 'Battleship: vs ' .. G.opp
    if G.role == 'bot' then title = 'Battleship: vs the computer' end
    UI.SetFitted(win.frame.title, title, W - 80)
    local s1, s2 = StatusText(G)
    UI.Txt(win.status, s1)
    local col = C.text
    if G.phase == 'battle' and svc:MyTurn(G) then col = C.accent end
    if G.result == 'win' then col = C.good elseif G.result == 'loss' then col = C.bad end
    UI.Col(win.status, col)
    local notice = svc:CurrentNotice()
    UI.Txt(win.status2, (notice and notice.text) or s2 or '')
    UI.SetFitted(win.theirTitle, (G.role == 'bot' and 'THE COMPUTER' or string.upper(G.opp)) .. "'S WATERS", 300)

    local placing = G.phase == 'place' and not G.ready
    UI.Show(win.placePanel, placing)
    UI.Show(win.theirGroup, not placing)
    if placing then
        local placed = {}
        for s = 1, table.getn(win.draft) do placed[win.draft[s].k] = true end
        for k = 1, table.getn(Rules.FLEET) do
            local row = win.placeRows[k]
            local sel = win.selected == k
            UI.Col(row.bg, sel and C.rowHi or C.row)
            row.border:SetColor(sel and C.accent or C.line)
            UI.Show(row.check, placed[k] == true)
        end
        win.ready:SetEnabled(table.getn(win.draft) == table.getn(Rules.FLEET))
        win.rotate:SetLabel(win.across and 'TURN (ACROSS)' or 'TURN (DOWN)')
    end
    UI.Show(win.fleetsGroup, not placing)
    if not placing then DrawFleets(G) end
    -- the button on the top right
    local over = G.phase == 'over'
    if over then
        win.topButton:SetLabel('CLOSE')
        win.topButton:SetStyle('normal')
    else
        win.topButton:SetLabel('RESIGN')
        win.topButton:SetStyle('danger')
    end
    -- the result (the last banner goes with it)
    if over and not win.resultHidden and win.bannerUntil then
        win.bannerUntil = nil
        UI.Show(win.bannerBg, false)
        UI.Show(win.bannerText, false)
        UI.Show(win.bannerSub, false)
    end
    UI.Show(win.result, over and not win.resultHidden)
    if over and not win.resultHidden then
        UI.Txt(win.resultTitle, s1)
        UI.Col(win.resultTitle, G.result == 'win' and C.good or C.bad)
        UI.SetFitted(win.resultLine, s2 or '', 340)
        win.again:SetLabel(G.role == 'bot' and 'PLAY AGAIN' or 'REMATCH')
    end
    DrawSeas()
end

-- a big line over one sea for a moment
local function Banner(side, text, sub, color)
    win.bannerUntil = CurrentTime() + 1.8
    local x = LX
    if side == 'theirs' then x = RX end
    UI.Place(win.bannerBg, win.frame.body, x, BY + 130, N * CELL, 76)
    UI.Txt(win.bannerText, text)
    UI.Col(win.bannerText, color or 'ffffffff')
    UI.CenterX(win.bannerText, win.frame.body, x, N * CELL)
    UI.SetY(win.bannerText, win.frame.body, BY + 138)
    UI.Txt(win.bannerSub, sub or '')
    UI.CenterX(win.bannerSub, win.frame.body, x, N * CELL)
    UI.SetY(win.bannerSub, win.frame.body, BY + 176)
    UI.Show(win.bannerBg, true)
    UI.Show(win.bannerText, true)
    UI.Show(win.bannerSub, sub ~= nil)
end

local function OnShot(G, extra)
    local name = extra.k and extra.k > 0 and Rules.FLEET[extra.k].name
    local opp = G.opp
    if G.role == 'bot' then opp = 'The computer' end
    local x, y = Rules.XY(extra.i)
    local cellName = Rules.CellName(x, y)
    if extra.mine then
        if name then
            Banner('theirs', 'SUNK!', 'You sank their ' .. name .. '.', C.good)
            Sound('UI_MFD_checklist')
        elseif extra.hit then
            Banner('theirs', 'HIT!', cellName, C.accent)
            Sound('UI_Economy_Click')
        else
            Banner('theirs', 'Miss', cellName, C.dim)
            Sound('UI_Tab_Click_01')
        end
    else
        if name then
            Banner('mine', 'SUNK!', opp .. ' sank your ' .. name .. '.', C.bad)
            Sound('UI_Menu_Error_01')
        elseif extra.hit then
            Banner('mine', 'HIT', opp .. ' hit your ship at ' .. cellName .. '.', C.bad)
            Sound('UI_Economy_Click')
        else
            Banner('mine', 'Miss', opp .. ' fired at ' .. cellName .. '.', C.dim)
            Sound('UI_Tab_Click_01')
        end
    end
end

----------------------------------------------------------------------------
-- the mouse
----------------------------------------------------------------------------

local function CellAt(sea, x, y)
    local cx = floor((x - sea.Left()) / UI.S(CELL))
    local cy = floor((y - sea.Top()) / UI.S(CELL))
    if cx < 0 or cy < 0 or cx >= N or cy >= N then return nil end
    return Rules.Index(cx + 1, cy + 1)
end

local function OnMyPress(event, i)
    local G = Game()
    if not G or G.phase ~= 'place' or G.ready then return end
    if event.Modifiers.Right then
        win.across = not win.across
        Render()
        return
    end
    -- a placed ship: pick it up
    local ship = Rules.ShipAt(win.draft, i)
    if ship then
        for s = table.getn(win.draft), 1, -1 do
            if win.draft[s] == ship then table.remove(win.draft, s) end
        end
        win.selected = ship.k
        win.across = ship.across
        Render()
        return
    end
    if not win.selected then return end
    local x, y = Rules.XY(i)
    local new = { k = win.selected, x = x, y = y, across = win.across }
    if Rules.Fits(win.draft, new) then
        table.insert(win.draft, new)
        Sound('UI_Opt_Mini_Button_Click')
        -- on to the next ship not placed yet
        win.selected = nil
        local placed = {}
        for s = 1, table.getn(win.draft) do placed[win.draft[s].k] = true end
        for k = 1, table.getn(Rules.FLEET) do
            if not placed[k] and not win.selected then win.selected = k end
        end
    else
        Sound('UI_Menu_Error_01')
    end
    Render()
end

local function OnTheirPress(event, i)
    local G = Game()
    if not G or event.Modifiers.Right then return end
    if win.svc:Fire(G.gid, i) then
        Sound('UI_Opt_Mini_Button_Click')
        Render()
    end
end

local function SeaEvents(sea, side)
    local hit = Bitmap(sea)
    hit:SetSolidColor('00000000')
    UI.Place(hit, sea, 0, 0, N * CELL, N * CELL)
    UI.Over(hit, sea, 20)
    hit.HandleEvent = function(self, event)
        local t = event.Type
        if t == 'ButtonPress' or t == 'ButtonDClick' then
            local i = CellAt(sea, event.MouseX, event.MouseY)
            if i then
                local ok, err = pcall(side == 'mine' and OnMyPress or OnTheirPress, event, i)
                if not ok then WARN('NuggetsLobby: Battleship failed: ' .. tostring(err)) end
            end
            return true
        elseif t == 'MouseMotion' or t == 'MouseEnter' then
            local i = CellAt(sea, event.MouseX, event.MouseY)
            if i ~= win.hover or win.hoverSea ~= side then
                win.hover = i
                win.hoverSea = side
                DrawSeas()
            end
        elseif t == 'MouseExit' then
            if win.hoverSea == side then
                win.hover = nil
                DrawSeas()
            end
        end
        return false
    end
    return hit
end

----------------------------------------------------------------------------
-- building the window
----------------------------------------------------------------------------

local function Coordinates(body, x)
    for k = 1, N do
        local letter = UI.Label(body, string.sub(Rules.COLUMNS, k, k), 11, C.dim, UI.FONT_BOLD, 0, BY - 16, 6)
        UI.CenterX(letter, body, x + (k - 1) * CELL, CELL)
        local num = UI.Label(body, tostring(k), 11, C.dim, UI.FONT_BOLD, 0, BY + (k - 1) * CELL + 10, 6)
        UI.RightAt(num, body, x - 6)
    end
end

local function FleetList(parent, x, y)
    local list = {}
    for k = 1, table.getn(Rules.FLEET) do
        local def = Rules.FLEET[k]
        local ry = y + (k - 1) * 17
        local row = {}
        row.icon = UI.Image(parent, ART .. 'mini_' .. def.key .. '.png', x, ry + 1, def.len * 14, 14, 3)
        row.name = UI.Label(parent, def.name, 11, C.text, UI.FONT_BOLD, x + 78, ry, 6)
        row.state = UI.Label(parent, '', 11, C.faint, UI.FONT, x + 170, ry, 6)
        list[k] = row
    end
    return list
end

local function Build(parent, svc)
    win = { svc = svc, gid = svc.active, myShips = {}, theirShips = {}, myMarks = {}, theirMarks = {},
            draft = {}, selected = 1, across = true, placeRows = {} }
    local frame = UI.Frame(parent, 'Battleship', PREF, W, H, function()
        local G = Game()
        if G and G.phase == 'over' then svc:Close(G.gid) end
        CloseWindow()
    end)
    win.frame = frame
    local body = frame.body

    -- status
    UI.Rect(body, C.bg2, 0, 0, W, 46, 1)
    UI.Rect(body, C.line, 0, 46, W, 1, 2)
    win.status = UI.Label(body, '', 16, C.text, UI.FONT_BIG, 18, 5, 6)
    win.status2 = UI.Label(body, '', 11, C.dim, UI.FONT, 18, 27, 6)
    win.topButton = UI.Button(body, 'RESIGN', 'danger', W - 124, 8, 110, 30, function()
        local G = Game()
        if not G then return end
        if G.phase == 'over' then
            svc:Close(G.gid)
            CloseWindow()
        else
            UI.Confirm(frame, 'Resign this game?', 'Resign', 'Cancel', function() svc:Resign(G.gid) end)
        end
    end, 12, 8)

    -- my sea
    UI.Label(body, 'YOUR FLEET', 11, C.dim, UI.FONT_BOLD, LX, 52, 6)
    Coordinates(body, LX)
    UI.Rect(body, 'ff0b1a2b', LX - 2, BY - 2, N * CELL + 4, N * CELL + 4, 1)
    win.mySea = UI.NewGroup(body, LX, BY, N * CELL, N * CELL, 2)
    UI.Image(win.mySea, ART .. 'sea.png', 0, 0, N * CELL, N * CELL, 1)
    for k = 1, table.getn(Rules.FLEET) do
        win.myShips[k] = UI.Image(win.mySea, ShipTex(k, true, false), 0, 0, CELL, CELL, 3)
    end
    win.ghostTint = UI.Rect(win.mySea, '00000000', 0, 0, CELL, CELL, 4)
    win.ghost = UI.Image(win.mySea, ShipTex(1, true, false), 0, 0, CELL, CELL, 5)
    SeaEvents(win.mySea, 'mine')

    -- their sea
    win.theirGroup = UI.NewGroup(body, 0, 0, W, H - 37, 2)
    win.theirTitle = UI.Label(win.theirGroup, '', 11, C.dim, UI.FONT_BOLD, RX, 52, 6)
    Coordinates(win.theirGroup, RX)
    UI.Rect(win.theirGroup, 'ff0b1a2b', RX - 2, BY - 2, N * CELL + 4, N * CELL + 4, 1)
    win.theirSea = UI.NewGroup(win.theirGroup, RX, BY, N * CELL, N * CELL, 2)
    UI.Image(win.theirSea, ART .. 'sea_enemy.png', 0, 0, N * CELL, N * CELL, 1)
    for k = 1, table.getn(Rules.FLEET) do
        win.theirShips[k] = UI.Image(win.theirSea, ShipTex(k, true, true), 0, 0, CELL, CELL, 3)
    end
    win.aim = UI.Image(win.theirSea, ART .. 'aim.png', 0, 0, CELL, CELL, 8)
    SeaEvents(win.theirSea, 'theirs')

    -- placing the fleet (where the enemy sea is during the battle)
    local pp = UI.NewGroup(body, 0, 0, W, H - 37, 3)
    win.placePanel = pp
    UI.Panel(pp, RX - 20, 52, 360, 380, C.panel, C.line, 1)
    UI.Label(pp, 'PLACE YOUR FLEET', 11, C.dim, UI.FONT_BOLD, RX - 6, 64, 6)
    for k = 1, table.getn(Rules.FLEET) do
        local def = Rules.FLEET[k]
        local y = 84 + (k - 1) * 46
        local row = {}
        row.bg = UI.Rect(pp, C.row, RX - 6, y, 332, 40, 2)
        row.border = UI.Border(pp, C.line, RX - 6, y, 332, 40, 3)
        UI.Image(pp, ART .. 'mini_' .. def.key .. '.png', RX + 4, y + 13, def.len * 14, 14, 4)
        UI.Label(pp, def.name, 13, C.text, UI.FONT_BOLD, RX + 84, y + 6, 6)
        UI.Label(pp, def.len .. ' squares', 11, C.dim, UI.FONT, RX + 84, y + 22, 6)
        row.check = UI.Label(pp, 'placed', 11, C.good, UI.FONT_BOLD, RX + 270, y + 13, 6)
        local index = k
        local hit = Bitmap(pp)
        hit:SetSolidColor('00000000')
        UI.Place(hit, pp, RX - 6, y, 332, 40)
        UI.Over(hit, pp, 8)
        hit.HandleEvent = function(self, event)
            if event.Type == 'ButtonPress' then
                -- a placed ship comes off the sea to be placed again
                for s = table.getn(win.draft), 1, -1 do
                    if win.draft[s].k == index then table.remove(win.draft, s) end
                end
                win.selected = index
                Render()
                return true
            end
            return false
        end
        win.placeRows[k] = row
    end
    win.rotate = UI.Button(pp, 'TURN', 'normal', RX - 6, 320, 160, 32, function()
        win.across = not win.across
        Render()
    end, 12, 8)
    UI.Button(pp, 'RANDOM', 'normal', RX + 166, 320, 160, 32, function()
        local fleet = Rules.RandomFleet(function() return math.random() end)
        if fleet then
            win.draft = fleet
            win.selected = nil
            Render()
        end
    end, 12, 8)
    win.ready = UI.Button(pp, 'READY', 'primary', RX - 6, 366, 332, 50, function()
        local G = Game()
        if G and svc:SetFleet(G.gid, win.draft) then
            Sound('UI_Announcement_Open')
            Render()
        end
    end, 15, 8)

    -- fleets below the seas
    win.fleetsGroup = UI.NewGroup(body, 0, 0, W, H - 37, 2)
    win.myList = FleetList(win.fleetsGroup, LX, BY + N * CELL + 12)
    win.theirList = FleetList(win.fleetsGroup, RX, BY + N * CELL + 12)

    -- the banner over a sea
    win.bannerBg = UI.Rect(body, 'c8000000', LX, BY + 130, N * CELL, 76, 30)
    win.bannerText = UI.Label(body, '', 26, 'ffffffff', UI.FONT_BIG, LX, BY + 138, 31)
    win.bannerSub = UI.Label(body, '', 12, C.text, UI.FONT, LX, BY + 176, 31)
    UI.Show(win.bannerBg, false)
    UI.Show(win.bannerText, false)
    UI.Show(win.bannerSub, false)

    -- the result
    win.result = UI.NewGroup(body, 0, 0, W, H - 37, 40)
    local rw, rh = 380, 150
    local rx, ry = floor((W - rw) / 2), 170
    UI.Panel(win.result, rx, ry, rw, rh, C.panelHi, C.accent, 2)
    win.resultTitle = UI.Label(win.result, '', 28, C.good, UI.FONT_BIG, 0, ry + 14, 6)
    UI.CenterX(win.resultTitle, win.result, rx, rw)
    win.resultLine = UI.Label(win.result, '', 12, C.text, UI.FONT, 0, ry + 58, 6)
    UI.CenterX(win.resultLine, win.result, rx, rw)
    win.again = UI.Button(win.result, 'REMATCH', 'primary', rx + 20, ry + 96, 160, 36, function()
        local G = Game()
        if not G then return end
        local opp, bot = G.opp, G.role == 'bot'
        svc:Close(G.gid)
        if bot then
            -- the new game opens its own window
            svc:PlayComputer()
            return
        end
        local ok, why = svc:Challenge(opp)
        if ok then
            svc:Notice('Rematch sent to ' .. opp .. '.')
        elseif why then
            svc:Notice(why)
        end
        CloseWindow()
    end, 13, 8)
    UI.Button(win.result, 'SEE THE SEAS', 'normal', rx + 200, ry + 96, 160, 36, function()
        win.resultHidden = true
        Render()
    end, 13, 8)

    UI.Toggle(body, 'Sound', W - 96, H - 37 - 30, svc:Settings().sound, function(on) svc:SetSetting('sound', on) end, 8)

    local frameRef = frame
    win.listener = svc:Listen(function(s, what, extra)
        if not win or win.frame ~= frameRef then return end
        local G = Game()
        if what == 'shot' and extra and G and extra.gid == G.gid then OnShot(G, extra) end
        if what == 'game' and extra and extra.over and G and extra.gid == G.gid then
            if G.result == 'win' then Sound('UI_END_Game_Victory') else Sound('UI_END_Game_Fail') end
        end
        if what == 'game' and extra and extra.battle then Sound('UI_Announcement_Open') end
        Render()
    end)
    ForkThread(function()
        while win and win.frame == frameRef and not IsDestroyed(frameRef) do
            if win.bannerUntil and CurrentTime() > win.bannerUntil then
                win.bannerUntil = nil
                UI.Show(win.bannerBg, false)
                UI.Show(win.bannerText, false)
                UI.Show(win.bannerSub, false)
            end
            local ok, err = pcall(Render)
            if not ok then WARN('NuggetsLobby: Battleship window failed: ' .. tostring(err)) end
            WaitSeconds(0.2)
        end
    end)
    frame.OnDestroy = function(self)
        if win and win.frame == frameRef then
            svc:Unlisten(win.listener)
            win = nil
        end
    end
    Render()
end

--- Opens the window on the service's active game (or raises it).
function Open(layer, svc)
    if not svc or not svc:Active() then return end
    if win and not IsDestroyed(win.frame) then
        if win.svc == svc and win.gid == svc.active then
            UI.Raise(win.frame)
            return
        end
        CloseWindow()
    end
    Build(layer, svc)
end

function CloseWindow()
    if win and not IsDestroyed(win.frame) then
        local frame = win.frame
        win = nil
        frame:Destroy()
    end
    win = nil
end

function IsOpen()
    return win ~= nil and not IsDestroyed(win.frame)
end

----------------------------------------------------------------------------
-- windows that open by themselves
----------------------------------------------------------------------------

local function Layer()
    local ok, Games = pcall(import, ROOT .. 'minigames.lua')
    if ok and Games then return Games.Layer() end
    return nil
end

function OnService(svc, what, extra)
    if not extra then return end
    if what == 'games' and extra.challenge then
        ShowChallenge(svc, extra.challenge)
    elseif what == 'game' and extra.started and extra.gid and svc.active == extra.gid then
        local layer = Layer()
        if layer then Open(layer, svc) end
    elseif what == 'shot' and not extra.mine and not IsOpen() then
        local layer = Layer()
        if layer then Open(layer, svc) end
    end
end

function ShowChallenge(svc, gid)
    local c = svc.incoming[gid]
    if not c then return end
    local layer = Layer()
    if not layer then return end
    if challengeWin and not IsDestroyed(challengeWin.frame) then challengeWin.frame:Destroy() end
    local cw = {}
    challengeWin = cw
    local frame = UI.Frame(layer, 'Battleship challenge', 'NuggetsLobby_BattleshipChallenge_v1', 400, 176, function()
        svc:Decline(gid)
        if not IsDestroyed(cw.frame) then cw.frame:Destroy() end
    end)
    cw.frame = frame
    local body = frame.body
    UI.Image(body, ART .. 'mini_battleship.png', 16, 24, 56, 14, 3)
    local who = UI.Label(body, '', 16, C.text, UI.FONT_BOLD, 84, 14, 6)
    UI.SetFitted(who, c.from .. ' challenges you', 300)
    local first = c.from .. ' fires first'
    if c.first == 'you' then first = 'You fire first' end
    UI.Label(body, 'Battleship  \194\183  ' .. first, 12, C.dim, UI.FONT, 84, 38, 6)
    local bar = UI.Bar(body, 16, 76, 368, 4, C.accent, 3)
    UI.Button(body, 'ACCEPT', 'primary', 16, 92, 176, 36, function()
        local ok = svc:Accept(gid)
        if not IsDestroyed(cw.frame) then cw.frame:Destroy() end
        if ok then Open(layer, svc) end
    end, 13, 8)
    UI.Button(body, 'DECLINE', 'normal', 208, 92, 176, 36, function()
        svc:Decline(gid)
        if not IsDestroyed(cw.frame) then cw.frame:Destroy() end
    end, 13, 8)
    UI.PlayCue('UI_Announcement_Open')
    ForkThread(function()
        while not IsDestroyed(frame) do
            local still = svc.incoming[gid]
            if not still then
                frame:Destroy()
                return
            end
            bar:SetValue(1 - (svc:Now() - still.at) / Net.OFFER_TIMEOUT)
            WaitSeconds(0.1)
        end
    end)
end
