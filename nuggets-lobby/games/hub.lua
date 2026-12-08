-- Nuggets custom lobby: the Minigames window.
--
-- Tabs: Liar's Dice (the tables in this lobby: host, join, watch), Chess (a new game against
-- a player here or the computer, with the time control; games to watch), Blast Arena (rooms:
-- host, join, watch), Block Drop (solo, and versus rooms: host, join, watch), Battleship
-- (against a player picked from the list, or the computer) and Solo games. The games
-- themselves live in minigames.lua (the bundled Minigames copy: Dragonsweeper, Lag Clicker),
-- snake.lua, sudoku.lua, minesweeper.lua, liarsdice\, chess\, bomber\, blocks\ and
-- battleship\.

-- this file's folder, wherever the lobby loads the games from (the mod's games folder,
-- or /nuggetslobby/ with the launch wrapper)
local ROOT = string.gsub(__moduleinfo.name, '[^/]*$', '')

local UI       = import(ROOT .. 'ui.lua')
local Games    = import(ROOT .. 'minigames.lua')
local LDTable  = import(ROOT .. 'liarsdice/table.lua')
local LDView   = import(ROOT .. 'liarsdice/view.lua')
local ChessNet  = import(ROOT .. 'chess/net.lua')
local ChessView = import(ROOT .. 'chess/view.lua')
local BomberNet  = import(ROOT .. 'bomber/net.lua')
local BomberView = import(ROOT .. 'bomber/view.lua')
local BlocksNet  = import(ROOT .. 'blocks/net.lua')
local BlocksView = import(ROOT .. 'blocks/view.lua')
local ShipsNet   = import(ROOT .. 'battleship/net.lua')
local ShipsView  = import(ROOT .. 'battleship/view.lua')

local C    = UI.COLORS
local ICON = UI.ART
local PREF = 'NuggetsLobby_MinigamesWindow_v2'
local W, H = 720, 480

local TABLE_ROWS  = 4
local PLAYER_ROWS = 8

local hub = nil
local lastTab = 1
local picked = nil       -- the player picked on the Battleship tab, kept while the lobby lasts

local SOLO = {
    { key = 'snake',         name = 'Snake',          icon = 'ic_snake.png',     bundle = false,
      text = { 'Eat apples and grow. Three', 'boards and three speeds.' } },
    { key = 'sudoku',        name = 'Sudoku',         icon = 'ic_sudoku.png',    bundle = false,
      text = { 'Three levels, with notes,', 'undo and hints.' } },
    { key = 'minesweeper',   name = 'Minesweeper',    icon = 'ic_mines.png',     bundle = false,
      text = { 'Three sizes. Clear the field', 'without digging up a mine.' } },
    { key = 'dragonsweeper', name = 'Dragonsweeper',  icon = 'ic_dragon.png',    bundle = true,
      text = { 'Minesweeper with monsters', 'and a dragon to slay.' } },
    { key = 'lagclicker',    name = 'Lag Clicker',    icon = 'ic_lag.png',       bundle = true,
      text = { 'Click fast. Scores are', 'shared with players here.' } },
    { key = 'blocks',        name = 'Block Drop',     icon = 'ic_blocks.png',    bundle = false,
      text = { 'Falling blocks: Marathon,', 'Sprint, Ultra or Endless.' } },
}

-- custom time control steps: minutes (0 = no clock) and seconds added per move
local CUSTOM_MINUTES = { 0, 0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4, 5, 6, 7, 8, 9, 10, 15, 20, 25, 30, 40, 45, 60, 75, 90, 120, 150, 180 }
local CUSTOM_INC = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 15, 20, 25, 30, 40, 45, 60 }
local WATCH_ROWS = 5
local chessPage = 'new'  -- 'new' or 'watch'

local function Svc() return LDTable.Get() end

local function Close()
    if hub and not IsDestroyed(hub.frame) then hub.frame:Destroy() end
    hub = nil
end

----------------------------------------------------------------------------
-- building
----------------------------------------------------------------------------

local Render   -- forward declarations
local SelectTab

local function Header(page, icon, title, sub1, sub2)
    UI.Image(page, ICON .. icon, 0, 0, 52, 52, 3)
    UI.Label(page, title, 20, C.text, UI.FONT_BIG, 66, 0, 6)
    UI.Label(page, sub1, 12, C.dim, UI.FONT, 66, 31, 6)
    if sub2 then UI.Label(page, sub2, 12, C.dim, UI.FONT, 66, 47, 6) end
end

local function OpenTableWindow()
    local layer = Games.Layer()
    if layer then LDView.Open(layer) end
    Close()
end

local function BuildLiarsDice(page)
    local p = {}
    Header(page, 'ic_liarsdice.png', "Liar's Dice",
        "Bluff about the dice under everyone's cups. 2 to 8 players,",
        'bots welcome. The rules are shown at the table.')
    p.host = UI.Button(page, 'HOST A TABLE', 'primary', 0, 70, 170, 36, function()
        local svc = Svc()
        if not svc then return end
        local ok, why = svc:OpenTable()
        if ok then
            OpenTableWindow()
        elseif why then
            UI.Txt(p.hostNote, why)
        end
    end, 13, 8)
    p.hostNote = UI.Label(page, '', 12, C.dim, UI.FONT, 184, 81, 6)

    -- "you are at ..." banner (instead of the host button)
    p.banner = UI.Panel(page, 0, 66, 512, 46, C.accentBg, C.accent, 2)
    p.bannerTitle = UI.Label(page, '', 13, C.text, UI.FONT_BOLD, 12, 71, 6)
    p.bannerLine = UI.Label(page, '', 11, C.dim, UI.FONT, 12, 90, 6)
    p.open = UI.Button(page, 'OPEN', 'primary', 372, 73, 64, 32, OpenTableWindow, 12, 8)
    p.leave = UI.Button(page, 'LEAVE', 'normal', 440, 73, 64, 32, function()
        local svc = Svc()
        if not svc or not svc.at or not hub then return end
        local at = svc.at
        local snap = at.snap
        local playing = snap ~= nil and snap.phase ~= 'lobby' and snap.phase ~= 'over'
        local stillIn = snap ~= nil and snap.you.seat > 0 and snap.seats[snap.you.seat] ~= nil and not snap.seats[snap.you.seat].o
        local function Go()
            local s = Svc()
            if not s or not s.at then return end
            if s.at.host == s:Me() then s:CloseTable() else s:Leave() end
            LDView.CloseWindow()
            Render()
        end
        -- same questions as the table window's X
        if at.host == svc:Me() and playing then
            UI.Confirm(hub.frame, 'Close your table and end the game for everyone?', 'Close table', 'Cancel', Go)
        elseif playing and stillIn then
            UI.Confirm(hub.frame, 'Leave the game? You are out of it, and everyone else rolls again.', 'Leave', 'Stay', Go)
        else
            Go()
        end
    end, 12, 8)

    UI.Label(page, 'TABLES IN THIS LOBBY', 10, C.dim, UI.FONT_BOLD, 0, 126, 6)
    p.rows = {}
    for r = 1, TABLE_ROWS do
        local y = 144 + (r - 1) * 52
        local row = {}
        row.panel = UI.Panel(page, 0, y, 512, 46, C.row, C.line, 2)
        row.name = UI.Label(page, '', 14, C.text, UI.FONT_BOLD, 12, y + 6, 6)
        row.info = UI.Label(page, '', 11, C.dim, UI.FONT, 12, y + 26, 6)
        row.state = UI.Label(page, '', 11, C.good, UI.FONT_BOLD, 0, y + 16, 6)
        UI.RightAt(row.state, page, 360)
        local rowIndex = r
        row.join = UI.Button(page, 'JOIN', 'primary', 370, y + 9, 66, 28, function()
            local svc = Svc()
            local entry = hub and hub.tableRows[rowIndex]
            if svc and entry then
                if entry.mine or (svc.at and svc.at.host == entry.host) then
                    -- my table, or the one I am at: the button says OPEN
                    OpenTableWindow()
                elseif svc:Join(entry.host, false) then
                    OpenTableWindow()
                end
            end
        end, 12, 8)
        row.watch = UI.Button(page, 'WATCH', 'normal', 440, y + 9, 66, 28, function()
            local svc = Svc()
            local entry = hub and hub.tableRows[rowIndex]
            if svc and entry and svc:Join(entry.host, true) then OpenTableWindow() end
        end, 12, 8)
        p.rows[r] = row
    end
    p.empty1 = UI.Label(page, 'No tables yet.', 14, C.text, UI.FONT_BOLD, 0, 210, 6)
    p.empty2 = UI.Label(page, 'Host one, and everyone here with this lobby gets a chat message.', 12, C.dim, UI.FONT, 0, 232, 6)
    UI.CenterX(p.empty1, page, 0, 512)
    UI.CenterX(p.empty2, page, 0, 512)
    p.more = UI.Label(page, '', 10, C.faint, UI.FONT_BOLD, 0, 126, 6)
    UI.RightAt(p.more, page, 512)

    -- the rules in short
    UI.Panel(page, 0, 358, 512, 60, C.panel, C.line, 1)
    UI.Label(page, 'HOW TO PLAY', 10, C.dim, UI.FONT_BOLD, 12, 366, 6)
    UI.Label(page, 'Bid how many dice on the whole table show a face. Raise the bid, or call LIAR!', 11, C.text, UI.FONT, 12, 382, 6)
    UI.Label(page, 'when you think it is too high. Whoever was wrong loses a life (or a die).', 11, C.text, UI.FONT, 12, 397, 6)
    return p
end

----------------------------------------------------------------------------
-- Chess
----------------------------------------------------------------------------

local function ChessSvc() return ChessNet.Get() end

local function OpenChessWindow()
    local layer = Games.Layer()
    local svc = ChessSvc()
    if layer and svc then ChessView.Open(layer, svc) end
    Close()
end

-- base and increment (seconds) of the time control picked in the window
local function ChessTime(set)
    if set.preset >= 1 and set.preset <= table.getn(ChessNet.PRESETS) then
        local pr = ChessNet.PRESETS[set.preset]
        return pr[1] * 60, pr[2]
    end
    if set.minutes <= 0 then return 0, 0 end
    return math.floor(set.minutes * 60 + 0.5), set.inc
end

local function StepIn(list, value, dir)
    local index = 1
    for i = 1, table.getn(list) do
        if list[i] <= value + 0.001 then index = i end
    end
    index = index + dir
    if index < 1 then index = table.getn(list) end
    if index > table.getn(list) then index = 1 end
    return list[index]
end

local function ChessOpponents(svc)
    local list = { ChessNet.COMPUTER }
    local names = {}
    if svc then
        local ok, peers = pcall(svc.env.peers)
        if ok and type(peers) == 'table' then
            for i = 1, table.getn(peers) do table.insert(names, peers[i]) end
        end
    end
    table.sort(names, function(a, b) return string.lower(a) < string.lower(b) end)
    for i = 1, table.getn(names) do table.insert(list, names[i]) end
    return list
end

local function ChessPlay()
    local svc = ChessSvc()
    if not svc or not hub then return end
    local p = hub.views[hub.tabIndex.chess]
    if svc:Playing() then
        OpenChessWindow()
        return
    end
    if svc.outgoing then
        svc:CancelChallenge()
        Render()
        return
    end
    local set = svc:Settings()
    local base, inc = ChessTime(set)
    local opponent = hub.chessOpponent or ChessNet.COMPUTER
    if opponent == ChessNet.COMPUTER then
        local ok, why = svc:PlayComputer(set.level, base, inc, set.color)
        if ok then OpenChessWindow() elseif why then svc:Notice(why) end
    else
        local ok, why = svc:Challenge(opponent, base, inc, set.color)
        if not ok and why then svc:Notice(why) end
        Render()
    end
end

local function BuildChess(page)
    local p = {}
    Header(page, 'ic_chess.png', 'Chess', 'Against a player here or the computer, with clocks.')
    p.tabNew = UI.Button(page, 'NEW GAME', 'tabOn', 0, 62, 254, 30, function()
        chessPage = 'new'
        SelectTab(lastTab)
    end, 12, 8)
    p.tabWatch = UI.Button(page, 'WATCH', 'tab', 258, 62, 254, 30, function()
        chessPage = 'watch'
        local svc = ChessSvc()
        if svc then svc:RequestGames() end
        SelectTab(lastTab)
    end, 12, 8)
    UI.Rect(page, C.line, 0, 92, 512, 1, 4)

    -- new game
    local n = UI.NewGroup(page, 0, 0, 512, 418, 2)
    p.new = n
    UI.Label(n, 'TIME CONTROL', 10, C.dim, UI.FONT_BOLD, 0, 102, 6)
    p.presets = {}
    local count = table.getn(ChessNet.PRESETS)
    for i = 1, count + 1 do
        local col = i - 1 - math.floor((i - 1) / 4) * 4
        local row = math.floor((i - 1) / 4)
        local x, y = col * 129, 118 + row * 46
        local index = i
        local b = UI.Button(n, '', 'normal', x, y, 124, 42, function()
            local svc = ChessSvc()
            if svc then svc:SetSetting('preset', index) end
            Render()
        end, 12, 8)
        local top, sub
        if i <= count then
            local pr = ChessNet.PRESETS[i]
            top = pr[1] .. '+' .. pr[2]
            sub = ChessNet.Speed(pr[1] * 60, pr[2])
        else
            top = 'Custom'
            sub = 'your own clock'
        end
        b.big = UI.Label(b, top, 16, 'ffffffff', UI.FONT_BIG, 0, 4, 3)
        UI.CenterX(b.big, b, 0, 124)
        b.small = UI.Label(b, sub, 10, 'ffffffff', UI.FONT, 0, 25, 3)
        UI.CenterX(b.small, b, 0, 124)
        p.presets[i] = b
    end
    p.customText = UI.Label(n, '', 12, C.dim, UI.FONT, 0, 262, 6)
    p.minLabel = UI.Label(n, 'Minutes', 12, C.text, UI.FONT_BOLD, 0, 262, 6)
    p.minutes = UI.Stepper(n, 64, 257, 120, function(dir)
        local svc = ChessSvc()
        if not svc then return end
        svc:SetSetting('minutes', StepIn(CUSTOM_MINUTES, svc:Settings().minutes, dir))
        Render()
    end, 8)
    p.incLabel = UI.Label(n, 'Increment', 12, C.text, UI.FONT_BOLD, 212, 262, 6)
    p.inc = UI.Stepper(n, 286, 257, 120, function(dir)
        local svc = ChessSvc()
        if not svc then return end
        svc:SetSetting('inc', StepIn(CUSTOM_INC, svc:Settings().inc, dir))
        Render()
    end, 8)

    UI.Label(n, 'OPPONENT', 10, C.dim, UI.FONT_BOLD, 0, 294, 6)
    p.opponent = UI.Stepper(n, 0, 310, 300, function(dir)
        local svc = ChessSvc()
        local list = ChessOpponents(svc)
        local index = 1
        for i = 1, table.getn(list) do
            if list[i] == hub.chessOpponent then index = i end
        end
        index = index + dir
        if index < 1 then index = table.getn(list) end
        if index > table.getn(list) then index = 1 end
        hub.chessOpponent = list[index]
        if svc then
            local keep = list[index]
            if keep == ChessNet.COMPUTER then keep = '' end
            svc:SetSetting('opponent', keep)
        end
        Render()
    end, 8)
    p.levelLabel = UI.Label(n, 'Strength', 12, C.text, UI.FONT_BOLD, 0, 349, 6)
    p.level = UI.Stepper(n, 64, 344, 140, function(dir)
        local svc = ChessSvc()
        if not svc then return end
        local lv = svc:Settings().level + dir
        if lv < 1 then lv = 6 end
        if lv > 6 then lv = 1 end
        svc:SetSetting('level', lv)
        Render()
    end, 8)
    p.levelText = UI.Label(n, '', 11, C.dim, UI.FONT, 214, 349, 6)
    p.accept = UI.Toggle(n, 'Accept chess challenges', 0, 382, true, function(on)
        local svc = ChessSvc()
        if svc then svc:SetSetting('accept', on) end
    end, 8)

    UI.Label(n, 'YOUR COLOUR', 10, C.dim, UI.FONT_BOLD, 330, 294, 6)
    p.colors = {}
    local colors = { { 'w', 'm_wK.png' }, { 'r', 'm_rK.png' }, { 'b', 'm_bK.png' } }
    for i = 1, 3 do
        local key = colors[i][1]
        local tex = ROOT .. 'chess/art/' .. colors[i][2]
        UI.Rect(n, 'ff5a6573', 334 + (i - 1) * 60, 310, 48, 48, 6)
        local b = UI.ImageButton(n, { up = tex, over = tex, off = tex }, 334 + (i - 1) * 60, 310, 48, 48, function()
            local svc = ChessSvc()
            if svc then svc:SetSetting('color', key) end
            Render()
        end, 8)
        b.key = key
        p.colors[i] = b
    end
    p.play = UI.Button(n, 'PLAY', 'primary', 330, 370, 182, 40, ChessPlay, 14, 8)
    p.note = UI.Label(n, '', 11, C.dim, UI.FONT, 0, 404, 6)

    -- watching
    local wv = UI.NewGroup(page, 0, 0, 512, 418, 2)
    p.watch = wv
    p.rows = {}
    for r = 1, WATCH_ROWS do
        local y = 104 + (r - 1) * 52
        local row = {}
        row.panel = UI.Panel(wv, 0, y, 512, 46, C.row, C.line, 2)
        row.name = UI.Label(wv, '', 14, C.text, UI.FONT_BOLD, 12, y + 6, 6)
        row.info = UI.Label(wv, '', 11, C.dim, UI.FONT, 12, y + 26, 6)
        local rowIndex = r
        row.button = UI.Button(wv, 'WATCH', 'primary', 420, y + 9, 84, 28, function()
            local svc = ChessSvc()
            local a = hub and hub.watchRows[rowIndex]
            if svc and a and svc:Watch(a.gid) then OpenChessWindow() end
        end, 12, 8)
        p.rows[r] = row
    end
    p.empty1 = UI.Label(wv, 'Nobody is playing right now.', 14, C.text, UI.FONT_BOLD, 0, 190, 6)
    p.empty2 = UI.Label(wv, 'Games of the players here show up in this list.', 12, C.dim, UI.FONT, 0, 212, 6)
    UI.CenterX(p.empty1, wv, 0, 512)
    UI.CenterX(p.empty2, wv, 0, 512)
    return p
end

local function TimeLine(base, inc)
    if base <= 0 then return 'No clock' end
    local m = base / 60
    local mins
    if m == 1 then mins = '1 minute'
    elseif m == math.floor(m) then mins = m .. ' minutes'
    else mins = string.format('%g', m) .. ' minutes' end
    if inc == 0 then return mins .. ' each' end
    if inc == 1 then return mins .. ' each, plus 1 second a move' end
    return mins .. ' each, plus ' .. inc .. ' seconds a move'
end

local function DrawChess(p)
    local svc = ChessSvc()
    -- showing the page shows the flat buttons' gloss again
    p.tabNew:SetShown(true)
    p.tabWatch:SetShown(true)
    UI.Show(p.new, chessPage == 'new')
    UI.Show(p.watch, chessPage == 'watch')
    p.tabNew:SetStyle(chessPage == 'new' and 'tabOn' or 'tab')
    p.tabWatch:SetStyle(chessPage == 'watch' and 'tabOn' or 'tab')
    local watchList = svc and svc:Watchable() or {}
    local live = 0
    for i = 1, table.getn(watchList) do
        if not watchList[i].res then live = live + 1 end
    end
    if live > 0 then p.tabWatch:SetLabel('WATCH (' .. live .. ')') else p.tabWatch:SetLabel('WATCH') end
    if not svc then return end
    local set = svc:Settings()

    if chessPage == 'watch' then
        hub.watchRows = {}
        for r = 1, WATCH_ROWS do
            local row = p.rows[r]
            local a = watchList[r]
            hub.watchRows[r] = a
            local on = a ~= nil
            row.panel:SetShown(on)
            UI.Show(row.name, on)
            UI.Show(row.info, on)
            row.button:SetShown(on)
            if on then
                local w, b = a.w, a.b
                if a.bot then
                    if w == ChessNet.COMPUTER then w = 'Computer ' .. a.bot end
                    if b == ChessNet.COMPUTER then b = 'Computer ' .. a.bot end
                end
                UI.SetFitted(row.name, w .. '  vs  ' .. b, 390)
                local info = ChessNet.TimeText(a.base, a.inc) .. ' ' .. ChessNet.Speed(a.base, a.inc)
                if a.base <= 0 then info = 'No clock' end
                if a.res then
                    local r2 = a.res
                    if r2 == '1/2-1/2' then r2 = '\194\189-\194\189' end
                    if r2 == '*' then info = info .. '  |  aborted' else info = info .. '  |  finished ' .. r2 end
                else
                    info = info .. '  |  move ' .. math.floor(a.ply / 2 + 1)
                end
                UI.Txt(row.info, info)
            end
        end
        local none = table.getn(watchList) == 0
        UI.Show(p.empty1, none)
        UI.Show(p.empty2, none)
        return
    end

    -- time control
    local count = table.getn(ChessNet.PRESETS)
    for i = 1, count + 1 do
        local b = p.presets[i]
        local on = set.preset == i or (i == count + 1 and (set.preset < 1 or set.preset > count))
        b:SetStyle(on and 'gold' or 'normal')
        local color = on and 'ff221804' or 'ffffffff'
        UI.Col(b.big, color)
        UI.Col(b.small, on and 'ff3d2c08' or C.dim)
    end
    local custom = set.preset < 1 or set.preset > count
    UI.Show(p.minLabel, custom)
    UI.Show(p.incLabel, custom)
    p.minutes:SetShown(custom)
    p.inc:SetShown(custom)
    UI.Show(p.customText, not custom)
    local base, inc = ChessTime(set)
    if custom then
        local m = set.minutes
        local text
        if m <= 0 then text = 'No clock'
        elseif m == math.floor(m) then text = m .. ' min'
        else text = string.format('%g', m) .. ' min' end
        p.minutes:SetValue(text)
        p.inc:SetValue(set.inc .. ' s')
        p.inc:SetEnabled(m > 0)
    else
        UI.Txt(p.customText, TimeLine(base, inc) .. '  (' .. ChessNet.Speed(base, inc) .. ')')
    end

    -- opponent
    local list = ChessOpponents(svc)
    local want = hub.chessOpponent
    if want == nil then
        want = set.opponent
        if want == '' then want = ChessNet.COMPUTER end
    end
    local found = false
    for i = 1, table.getn(list) do
        if list[i] == want then found = true end
    end
    if not found then want = ChessNet.COMPUTER end
    hub.chessOpponent = want
    local computer = want == ChessNet.COMPUTER
    if computer then p.opponent:SetValue('The computer') else p.opponent:SetValue(want) end
    UI.Show(p.levelLabel, computer)
    p.level:SetShown(computer)
    UI.Show(p.levelText, computer)
    if computer then
        p.level:SetValue('Level ' .. set.level)
        local words = { 'beginner', 'casual', 'club player', 'strong', 'very strong', 'strongest' }
        UI.Txt(p.levelText, words[set.level] or '')
    end
    p.accept:SetChecked(set.accept)
    for i = 1, 3 do
        p.colors[i]:SetSelected(p.colors[i].key == set.color)
        -- showing the page shows every ring again
        p.colors[i]:Refresh()
    end

    -- the button
    local playing = svc:Playing()
    local note = ''
    local noteColor = C.dim
    if playing then
        p.play:SetLabel('OPEN YOUR GAME')
        p.play:SetStyle('gold')
        local opp = playing.white
        if opp == svc:Me() then opp = playing.black end
        if opp == ChessNet.COMPUTER then opp = 'the computer' end
        note = 'You are playing ' .. opp .. '.'
    elseif svc.outgoing then
        p.play:SetLabel('CANCEL CHALLENGE')
        p.play:SetStyle('danger')
        local left = math.max(0, math.ceil(ChessNet.OFFER_TIMEOUT - (svc:Now() - svc.outgoing.at)))
        note = 'Waiting for ' .. svc.outgoing.to .. ' to answer (' .. left .. ' s).'
    else
        p.play:SetStyle('primary')
        if computer then p.play:SetLabel('PLAY') else p.play:SetLabel('CHALLENGE') end
        if table.getn(list) == 1 then note = 'Nobody else here has this lobby, so it is you against the computer.' end
    end
    local notice = svc:CurrentNotice()
    if notice and not playing then
        note = notice.text
        noteColor = C.accent
    end
    UI.SetFitted(p.note, note, 512)
    UI.Col(p.note, noteColor)
end

----------------------------------------------------------------------------
-- Blast Arena
----------------------------------------------------------------------------

local function BomberSvc() return BomberNet.Get() end

local function OpenBomberWindow()
    local layer = Games.Layer()
    local svc = BomberSvc()
    if layer and svc then BomberView.Open(layer, svc) end
    Close()
end

local ROOM_ROWS = 4

local function BuildBomber(page)
    local p = {}
    Header(page, 'ic_bomber.png', 'Blast Arena', 'Drop bombs, blow up the crates, grab what they hide.',
        'Last one standing wins the round. 2 to 8 players, bots too.')
    p.host = UI.Button(page, 'HOST A ROOM', 'primary', 0, 70, 170, 36, function()
        local svc = BomberSvc()
        if svc and svc:OpenRoom() then OpenBomberWindow() end
    end, 13, 8)
    p.hostNote = UI.Label(page, '', 12, C.dim, UI.FONT, 184, 81, 6)
    p.banner = UI.Panel(page, 0, 66, 512, 46, C.accentBg, C.accent, 2)
    p.bannerTitle = UI.Label(page, '', 13, C.text, UI.FONT_BOLD, 12, 71, 6)
    p.bannerLine = UI.Label(page, '', 11, C.dim, UI.FONT, 12, 90, 6)
    p.open = UI.Button(page, 'OPEN', 'primary', 372, 73, 64, 32, OpenBomberWindow, 12, 8)
    p.leave = UI.Button(page, 'LEAVE', 'normal', 440, 73, 64, 32, function()
        local svc = BomberSvc()
        if not svc or not svc.at or not hub then return end
        local playing = svc.world ~= nil and svc.world.phase ~= 'over'
        local function Go()
            local s = BomberSvc()
            if s then s:Leave() end
            BomberView.CloseWindow()
            Render()
        end
        if svc.host and playing then
            UI.Confirm(hub.frame, 'Close your room and end the match for everyone?', 'Close room', 'Cancel', Go)
        else
            Go()
        end
    end, 12, 8)
    UI.Label(page, 'ROOMS IN THIS LOBBY', 10, C.dim, UI.FONT_BOLD, 0, 126, 6)
    p.rows = {}
    for r = 1, ROOM_ROWS do
        local y = 144 + (r - 1) * 52
        local row = {}
        row.panel = UI.Panel(page, 0, y, 512, 46, C.row, C.line, 2)
        row.name = UI.Label(page, '', 14, C.text, UI.FONT_BOLD, 12, y + 6, 6)
        row.info = UI.Label(page, '', 11, C.dim, UI.FONT, 12, y + 26, 6)
        row.state = UI.Label(page, '', 11, C.good, UI.FONT_BOLD, 0, y + 16, 6)
        UI.RightAt(row.state, page, 360)
        local rowIndex = r
        row.join = UI.Button(page, 'JOIN', 'primary', 370, y + 9, 66, 28, function()
            local svc = BomberSvc()
            local entry = hub and hub.roomRows[rowIndex]
            if not svc or not entry then return end
            if entry.mine or (svc.at and svc.at.host == entry.host) then
                OpenBomberWindow()
            elseif svc:Join(entry.host, false) then
                OpenBomberWindow()
            end
        end, 12, 8)
        row.watch = UI.Button(page, 'WATCH', 'normal', 440, y + 9, 66, 28, function()
            local svc = BomberSvc()
            local entry = hub and hub.roomRows[rowIndex]
            if svc and entry and svc:Join(entry.host, true) then OpenBomberWindow() end
        end, 12, 8)
        p.rows[r] = row
    end
    p.empty1 = UI.Label(page, 'No rooms yet.', 14, C.text, UI.FONT_BOLD, 0, 210, 6)
    p.empty2 = UI.Label(page, 'Host one: add bots, or wait for players here to join.', 12, C.dim, UI.FONT, 0, 232, 6)
    UI.CenterX(p.empty1, page, 0, 512)
    UI.CenterX(p.empty2, page, 0, 512)
    UI.Panel(page, 0, 358, 512, 60, C.panel, C.line, 1)
    UI.Label(page, 'HOW TO PLAY', 10, C.dim, UI.FONT_BOLD, 12, 366, 6)
    UI.Label(page, 'Arrows or WASD move, Space drops a bomb, E a trap bomb. Crates hide more', 11, C.text, UI.FONT, 12, 382, 6)
    UI.Label(page, 'bombs, fire, speed, kick, pierce, shields... and now and then a skull.', 11, C.text, UI.FONT, 12, 397, 6)
    return p
end

local function DrawBomber(p)
    local svc = BomberSvc()
    local at = svc and svc.at
    local me = svc and svc:Me()
    local inRoom = at ~= nil
    p.host:SetShown(not inRoom)
    p.host:SetEnabled(svc ~= nil)
    UI.Show(p.hostNote, not inRoom)
    p.banner:SetShown(inRoom)
    UI.Show(p.bannerTitle, inRoom)
    UI.Show(p.bannerLine, inRoom)
    p.open:SetShown(inRoom)
    p.leave:SetShown(inRoom)
    if not inRoom then
        local notice = svc and svc:CurrentNotice()
        if notice then
            UI.SetFitted(p.hostNote, notice.text, 320)
            UI.Col(p.hostNote, C.accent)
        else
            UI.Col(p.hostNote, C.dim)
            local count = 0
            if svc then count = table.getn(svc.env.peers()) end
            if count == 1 then
                UI.Txt(p.hostNote, '1 other player here has this lobby.')
            else
                UI.Txt(p.hostNote, count .. ' other players here have this lobby.')
            end
        end
    else
        local title
        if at.host == me then title = 'You are hosting a room' else title = 'You are in ' .. at.host .. "'s room" end
        local W = svc.world
        local line
        if at.role == 'pending' then
            line = 'Joining...'
        elseif W and W.phase ~= 'over' then
            line = 'Round ' .. (W.round or 1) .. ' in progress'
        else
            line = table.getn(at.seats or {}) .. ' of 8 seats taken'
        end
        if at.role == 'watch' then line = line .. '  (watching)' end
        UI.Txt(p.bannerTitle, title)
        UI.Txt(p.bannerLine, line)
        if at.host == me then p.leave:SetLabel('CLOSE') else p.leave:SetLabel('LEAVE') end
    end
    local list = svc and svc:Rooms() or {}
    hub.roomRows = {}
    for r = 1, ROOM_ROWS do
        local row = p.rows[r]
        local t = list[r]
        hub.roomRows[r] = t
        local on = t ~= nil
        row.panel:SetShown(on)
        UI.Show(row.name, on)
        UI.Show(row.info, on)
        UI.Show(row.state, on)
        row.join:SetShown(on)
        row.watch:SetShown(on and not t.mine)
        if on then
            local name = t.host .. "'s room"
            if t.mine then name = 'Your room' end
            UI.SetFitted(row.name, name, 230)
            local set = t.set or {}
            local info = t.n .. '/' .. t.max .. ' seated  |  first to ' .. tostring(set.wins or 3)
            if (t.w or 0) > 0 then info = info .. '  |  ' .. t.w .. ' watching' end
            UI.Txt(row.info, info)
            if t.ph == 'play' then
                UI.Txt(row.state, 'Round ' .. (t.rd or 1))
                UI.Col(row.state, C.accent)
            elseif t.n >= t.max then
                UI.Txt(row.state, 'Full')
                UI.Col(row.state, C.dim)
            else
                UI.Txt(row.state, 'Waiting')
                UI.Col(row.state, C.good)
            end
            local mineNow = at and at.host == t.host
            if t.mine or mineNow then
                row.join:SetLabel('OPEN')
                row.join:SetEnabled(true)
                row.watch:SetShown(false)
                row.panel:SetColors(C.rowHi, C.accent)
            else
                row.join:SetLabel('JOIN')
                row.join:SetEnabled(at == nil and t.ph ~= 'play' and t.n < t.max)
                row.watch:SetEnabled(at == nil)
                row.panel:SetColors(C.row, C.line)
            end
        end
    end
    local none = table.getn(list) == 0
    UI.Show(p.empty1, none)
    UI.Show(p.empty2, none)
end

local function BlocksSvc() return BlocksNet.Get() end

local function OpenBlocksWindow()
    local layer = Games.Layer()
    local svc = BlocksSvc()
    if layer and svc then BlocksView.Open(layer, svc) end
    Close()
end

local function BuildBlocks(page)
    local p = {}
    Header(page, 'ic_blocks.png', 'Block Drop', 'Stack the falling blocks, clear lines.',
        'Versus: clears send garbage to the others. 2 to 8 players, bots too.')
    p.host = UI.Button(page, 'HOST A ROOM', 'primary', 0, 70, 170, 36, function()
        local svc = BlocksSvc()
        if svc and svc:OpenRoom() then OpenBlocksWindow() end
    end, 13, 8)
    p.hostNote = UI.Label(page, '', 12, C.dim, UI.FONT, 184, 81, 6)
    p.banner = UI.Panel(page, 0, 66, 512, 46, C.accentBg, C.accent, 2)
    p.bannerTitle = UI.Label(page, '', 13, C.text, UI.FONT_BOLD, 12, 71, 6)
    p.bannerLine = UI.Label(page, '', 11, C.dim, UI.FONT, 12, 90, 6)
    p.open = UI.Button(page, 'OPEN', 'primary', 372, 73, 64, 32, OpenBlocksWindow, 12, 8)
    p.leave = UI.Button(page, 'LEAVE', 'normal', 440, 73, 64, 32, function()
        local svc = BlocksSvc()
        if not svc or not svc.at or not hub then return end
        local playing = svc.view ~= nil and svc.view.phase ~= 'over'
        local function Go()
            local s = BlocksSvc()
            if s then s:Leave() end
            BlocksView.CloseWindow()
            Render()
        end
        if svc.host and playing then
            UI.Confirm(hub.frame, 'Close your room and end the match for everyone?', 'Close room', 'Cancel', Go)
        else
            Go()
        end
    end, 12, 8)
    UI.Label(page, 'VERSUS ROOMS IN THIS LOBBY', 10, C.dim, UI.FONT_BOLD, 0, 126, 6)
    p.rows = {}
    for r = 1, ROOM_ROWS do
        local y = 144 + (r - 1) * 52
        local row = {}
        row.panel = UI.Panel(page, 0, y, 512, 46, C.row, C.line, 2)
        row.name = UI.Label(page, '', 14, C.text, UI.FONT_BOLD, 12, y + 6, 6)
        row.info = UI.Label(page, '', 11, C.dim, UI.FONT, 12, y + 26, 6)
        row.state = UI.Label(page, '', 11, C.good, UI.FONT_BOLD, 0, y + 16, 6)
        UI.RightAt(row.state, page, 360)
        local rowIndex = r
        row.join = UI.Button(page, 'JOIN', 'primary', 370, y + 9, 66, 28, function()
            local svc = BlocksSvc()
            local entry = hub and hub.blockRows[rowIndex]
            if not svc or not entry then return end
            if entry.mine or (svc.at and svc.at.host == entry.host) then
                OpenBlocksWindow()
            elseif svc:Join(entry.host, false) then
                OpenBlocksWindow()
            end
        end, 12, 8)
        row.watch = UI.Button(page, 'WATCH', 'normal', 440, y + 9, 66, 28, function()
            local svc = BlocksSvc()
            local entry = hub and hub.blockRows[rowIndex]
            if svc and entry and svc:Join(entry.host, true) then OpenBlocksWindow() end
        end, 12, 8)
        p.rows[r] = row
    end
    p.empty1 = UI.Label(page, 'No rooms yet.', 14, C.text, UI.FONT_BOLD, 0, 210, 6)
    p.empty2 = UI.Label(page, 'Host one: add bots, or wait for players here to join.', 12, C.dim, UI.FONT, 0, 232, 6)
    UI.CenterX(p.empty1, page, 0, 512)
    UI.CenterX(p.empty2, page, 0, 512)
    UI.Panel(page, 0, 358, 512, 60, C.panel, C.line, 1)
    UI.Label(page, 'SOLO', 10, C.dim, UI.FONT_BOLD, 12, 366, 6)
    UI.Label(page, 'Marathon, Sprint (40 lines), Ultra (2 minutes) or Endless,', 11, C.text, UI.FONT, 12, 382, 6)
    UI.Label(page, 'from speed 1 to 15. With music.', 11, C.text, UI.FONT, 12, 397, 6)
    UI.Button(page, 'PLAY SOLO', 'gold', 372, 371, 128, 34, function()
        if Games.PlaySolo('blocks') then Close() end
    end, 12, 8)
    return p
end

local function DrawBlocks(p)
    local svc = BlocksSvc()
    local at = svc and svc.at
    local me = svc and svc:Me()
    local inRoom = at ~= nil
    p.host:SetShown(not inRoom)
    p.host:SetEnabled(svc ~= nil)
    UI.Show(p.hostNote, not inRoom)
    p.banner:SetShown(inRoom)
    UI.Show(p.bannerTitle, inRoom)
    UI.Show(p.bannerLine, inRoom)
    p.open:SetShown(inRoom)
    p.leave:SetShown(inRoom)
    if not inRoom then
        local notice = svc and svc:CurrentNotice()
        if notice then
            UI.SetFitted(p.hostNote, notice.text, 320)
            UI.Col(p.hostNote, C.accent)
        else
            UI.Col(p.hostNote, C.dim)
            local count = 0
            if svc then count = table.getn(svc.env.peers()) end
            if count == 1 then
                UI.Txt(p.hostNote, '1 other player here has this lobby.')
            else
                UI.Txt(p.hostNote, count .. ' other players here have this lobby.')
            end
        end
    else
        local title
        if at.host == me then title = 'You are hosting a room' else title = 'You are in ' .. at.host .. "'s room" end
        local V = svc.view
        local line
        if at.role == 'pending' then
            line = 'Joining...'
        elseif V and V.phase ~= 'over' then
            line = 'Round ' .. (V.round or 1) .. ' in progress'
        else
            line = table.getn(at.seats or {}) .. ' of 8 seats taken'
        end
        if at.role == 'watch' then line = line .. '  (watching)' end
        UI.Txt(p.bannerTitle, title)
        UI.Txt(p.bannerLine, line)
        if at.host == me then p.leave:SetLabel('CLOSE') else p.leave:SetLabel('LEAVE') end
    end
    local list = svc and svc:Rooms() or {}
    hub.blockRows = {}
    for r = 1, ROOM_ROWS do
        local row = p.rows[r]
        local t = list[r]
        hub.blockRows[r] = t
        local on = t ~= nil
        row.panel:SetShown(on)
        UI.Show(row.name, on)
        UI.Show(row.info, on)
        UI.Show(row.state, on)
        row.join:SetShown(on)
        row.watch:SetShown(on and not t.mine)
        if on then
            local name = t.host .. "'s room"
            if t.mine then name = 'Your room' end
            UI.SetFitted(row.name, name, 230)
            local set = t.set or {}
            local info = t.n .. '/' .. t.max .. ' seated  |  first to ' .. tostring(set.wins or 3) .. '  |  speed ' .. tostring(set.speed or 1)
            if (t.w or 0) > 0 then info = info .. '  |  ' .. t.w .. ' watching' end
            UI.SetFitted(row.info, info, 350)
            if t.ph == 'play' then
                UI.Txt(row.state, 'Round ' .. (t.rd or 1))
                UI.Col(row.state, C.accent)
            elseif t.n >= t.max then
                UI.Txt(row.state, 'Full')
                UI.Col(row.state, C.dim)
            else
                UI.Txt(row.state, 'Waiting')
                UI.Col(row.state, C.good)
            end
            local mineNow = at and at.host == t.host
            if t.mine or mineNow then
                row.join:SetLabel('OPEN')
                row.join:SetEnabled(true)
                row.watch:SetShown(false)
                row.panel:SetColors(C.rowHi, C.accent)
            else
                row.join:SetLabel('JOIN')
                row.join:SetEnabled(at == nil and t.ph ~= 'play' and t.n < t.max)
                row.watch:SetEnabled(at == nil)
                row.panel:SetColors(C.row, C.line)
            end
        end
    end
    local none = table.getn(list) == 0
    UI.Show(p.empty1, none)
    UI.Show(p.empty2, none)
end

local function ShipsSvc() return ShipsNet.Get() end

local function OpenShipsWindow()
    local layer = Games.Layer()
    local svc = ShipsSvc()
    if layer and svc then ShipsView.Open(layer, svc) end
    Close()
end

local function ShipsOpponents(svc)
    local names = {}
    if svc then
        local ok, peers = pcall(svc.env.peers)
        if ok and type(peers) == 'table' then
            for i = 1, table.getn(peers) do table.insert(names, peers[i]) end
        end
    end
    table.sort(names, function(a, b) return string.lower(a) < string.lower(b) end)
    return names
end

local function BuildBattleship(page)
    local p = {}
    Header(page, 'ic_battleship.png', 'Battleship', 'Hide your fleet, then take turns firing at theirs.',
        'Against a player here or the computer.')
    UI.Label(page, 'PLAYERS', 10, C.dim, UI.FONT_BOLD, 0, 72, 6)
    UI.Panel(page, 0, 90, 200, 232, C.panel, C.line, 1)
    p.players = {}
    for r = 1, PLAYER_ROWS do
        local rowIndex = r
        local b = UI.Button(page, '', 'ghost', 4, 94 + (r - 1) * 28, 192, 26, function()
            if hub and hub.playerRows[rowIndex] then
                picked = hub.playerRows[rowIndex]
                Render()
            end
        end, 13, 8)
        p.players[r] = b
    end
    p.nobody1 = UI.Label(page, 'Nobody here runs', 12, C.dim, UI.FONT, 0, 180, 6)
    p.nobody2 = UI.Label(page, 'this lobby yet.', 12, C.dim, UI.FONT, 0, 196, 6)
    UI.CenterX(p.nobody1, page, 0, 200)
    UI.CenterX(p.nobody2, page, 0, 200)

    UI.Panel(page, 212, 90, 300, 110, C.row, C.line, 1)
    UI.Image(page, ICON .. 'ic_players.png', 224, 102, 44, 44, 3)
    UI.Label(page, 'Against a player', 15, C.text, UI.FONT_BOLD, 280, 102, 6)
    UI.Label(page, 'Only the player you pick gets', 11, C.dim, UI.FONT, 280, 123, 6)
    UI.Label(page, 'the challenge.', 11, C.dim, UI.FONT, 280, 138, 6)
    p.challenge = UI.Button(page, 'CHALLENGE', 'primary', 362, 162, 140, 30, function()
        local svc = ShipsSvc()
        if not svc then return end
        if svc.outgoing then
            svc:CancelChallenge()
        elseif picked then
            local ok, why = svc:Challenge(picked)
            if not ok and why then svc:Notice(why) end
        end
        Render()
    end, 12, 8)
    p.who = UI.Label(page, '', 11, C.faint, UI.FONT, 224, 170, 6)

    UI.Panel(page, 212, 210, 300, 110, C.row, C.line, 1)
    UI.Image(page, ICON .. 'ic_bsbot.png', 224, 222, 44, 44, 3)
    UI.Label(page, 'Against the computer', 15, C.text, UI.FONT_BOLD, 280, 222, 6)
    UI.Label(page, 'It hunts square by square, then', 11, C.dim, UI.FONT, 280, 243, 6)
    UI.Label(page, 'works along what it hits.', 11, C.dim, UI.FONT, 280, 258, 6)
    p.computer = UI.Button(page, 'PLAY', 'primary', 362, 282, 140, 30, function()
        local svc = ShipsSvc()
        if not svc then return end
        local playing = svc:Playing()
        if playing then
            OpenShipsWindow()
            return
        end
        local ok, why = svc:PlayComputer()
        if ok then OpenShipsWindow() elseif why then svc:Notice(why) end
    end, 12, 8)

    p.accept = UI.Toggle(page, 'Accept Battleship challenges', 0, 336, true, function(on)
        local svc = ShipsSvc()
        if svc then svc:SetSetting('accept', on) end
    end, 8)
    p.note = UI.Label(page, '', 11, C.dim, UI.FONT, 0, 372, 6)
    p.open = UI.Button(page, 'OPEN YOUR GAME', 'gold', 212, 330, 300, 30, OpenShipsWindow, 12, 8)
    return p
end

local function BuildSolo(page)
    local p = {}
    Header(page, 'ic_solo.png', 'Solo games', 'Something to do while the lobby fills up.')
    p.cards = {}
    for i = 1, table.getn(SOLO) do
        local def = SOLO[i]
        local col = (i - 1) - math.floor((i - 1) / 3) * 3
        local row = math.floor((i - 1) / 3)
        local x, y = col * 174, 70 + row * 140
        local card = {}
        UI.Panel(page, x, y, 164, 130, C.row, C.line, 1)
        UI.Image(page, ICON .. def.icon, x + 12, y + 12, 40, 40, 3)
        UI.Label(page, def.name, 13, C.text, UI.FONT_BOLD, x + 58, y + 25, 6)
        UI.Label(page, def.text[1], 11, C.dim, UI.FONT, x + 12, y + 60, 6)
        UI.Label(page, def.text[2], 11, C.dim, UI.FONT, x + 12, y + 75, 6)
        local key = def.key
        card.button = UI.Button(page, 'PLAY', 'normal', x + 12, y + 96, 140, 26, function()
            if Games.PlaySolo(key) then Close() end
        end, 12, 8)
        card.def = def
        p.cards[i] = card
    end
    p.missing = UI.Label(page, 'Dragonsweeper and Lag Clicker did not load: games\\minigames is missing.', 11, C.bad, UI.FONT, 0, 396, 6)
    return p
end

local TABS = {
    { key = 'liarsdice',  name = "Liar's Dice", icon = 'ic_liarsdice.png', build = BuildLiarsDice },
    { key = 'chess',      name = 'Chess',       icon = 'ic_chess.png',     build = BuildChess },
    { key = 'bomber',     name = 'Blast Arena', icon = 'ic_bomber.png',    build = BuildBomber },
    { key = 'blocks',     name = 'Block Drop',  icon = 'ic_blocks.png',    build = BuildBlocks },
    { key = 'battleship', name = 'Battleship',  icon = 'ic_battleship.png', build = BuildBattleship },
    { key = 'solo',       name = 'Solo games',  icon = 'ic_solo.png',      build = BuildSolo },
}

SelectTab = function(i)
    lastTab = i
    if hub then
        for k = 1, table.getn(TABS) do
            UI.Show(hub.pages[k], k == i)
        end
        local ok, err = pcall(Render)
        if not ok then WARN('NuggetsLobby: Minigames window failed: ' .. tostring(err)) end
    end
end

local function Build(parent)
    hub = { pages = {}, tabs = {}, views = {}, tableRows = {}, playerRows = {}, watchRows = {}, roomRows = {}, blockRows = {},
            tabIndex = {} }
    local frame = UI.Frame(parent, 'Minigames', PREF, W, H, Close)
    hub.frame = frame
    local body = frame.body
    UI.Rect(body, C.nav, 1, 0, 176, H - 38, 1)
    UI.Rect(body, C.line, 177, 0, 1, H - 38, 1)
    for i = 1, table.getn(TABS) do
        local def = TABS[i]
        local y = 12 + (i - 1) * 50
        local tab = {}
        local index = i
        tab.button = UI.Button(body, '', 'tab', 8, y, 162, 44, function() SelectTab(index) end, 13, 8)
        tab.mark = UI.Rect(body, C.accent, 8, y, 3, 44, 9)
        tab.icon = UI.Image(body, ICON .. def.icon, 20, y + 8, 28, 28, 10)
        tab.label = UI.Label(body, def.name, 13, C.text, UI.FONT_BOLD, 58, y + 14, 10)
        hub.tabs[i] = tab
        local page = UI.NewGroup(body, 192, 12, 512, H - 38 - 24, 2)
        hub.pages[i] = page
        hub.tabIndex[def.key] = i
        hub.views[i] = def.build(page)
    end
    UI.Label(body, 'Nuggets lobby', 10, C.faint, UI.FONT, 16, H - 38 - 24, 6)

    local svc = Svc()
    if svc then
        hub.listener = svc:Listen(function(s, what) Render() end)
        svc:RequestTables()
    end
    local chess = ChessSvc()
    if chess then
        hub.chessListener = chess:Listen(function(s, what) Render() end)
        chess:RequestGames()
    end
    local bomber = BomberSvc()
    if bomber then
        hub.bomberListener = bomber:Listen(function(s, what) Render() end)
        bomber:RequestRooms()
    end
    local ships = ShipsSvc()
    if ships then hub.shipsListener = ships:Listen(function(s, what) Render() end) end
    local blocks = BlocksSvc()
    if blocks then
        hub.blocksListener = blocks:Listen(function(s, what) Render() end)
        blocks:RequestRooms()
    end
    local frameRef = frame
    frame.OnDestroy = function(self)
        local s = Svc()
        if s and hub and hub.frame == frameRef and hub.listener then s:Unlisten(hub.listener) end
        local c = ChessSvc()
        if c and hub and hub.frame == frameRef and hub.chessListener then c:Unlisten(hub.chessListener) end
        local b = BomberSvc()
        if b and hub and hub.frame == frameRef and hub.bomberListener then b:Unlisten(hub.bomberListener) end
        local sh = ShipsSvc()
        if sh and hub and hub.frame == frameRef and hub.shipsListener then sh:Unlisten(hub.shipsListener) end
        local bl = BlocksSvc()
        if bl and hub and hub.frame == frameRef and hub.blocksListener then bl:Unlisten(hub.blocksListener) end
        if hub and hub.frame == frameRef then hub = nil end
    end
    -- the player list and table states change without telling us
    ForkThread(function()
        while not IsDestroyed(frameRef) do
            local ok, err = pcall(Render)
            if not ok then WARN('NuggetsLobby: Minigames window failed: ' .. tostring(err)) end
            WaitSeconds(1)
        end
    end)
    SelectTab(lastTab)
end

----------------------------------------------------------------------------
-- drawing
----------------------------------------------------------------------------

local function TableState(t)
    if t.phase == 'lobby' then
        if t.n >= t.max then return 'Full', C.dim end
        return 'Waiting', C.good
    elseif t.phase == 'over' then
        return 'Game over', C.dim
    end
    return 'Round ' .. t.round, C.accent
end

local function TableInfo(t)
    local set = t.set
    local rules = 'Basic'
    if set.ruleset == 'traditional' then rules = 'Traditional' end
    local loss = set.lives .. ' lives'
    if set.lives == 1 then loss = '1 life' end
    if set.lose == 'dice' then loss = 'lose dice' end
    local text = t.n .. '/' .. t.max .. ' seated  |  ' .. rules .. ', ' .. loss .. ', ' .. set.timer .. ' s'
    if t.w > 0 then text = text .. '  |  ' .. t.w .. ' watching' end
    return text
end

local function DrawLiarsDice(p)
    local svc = Svc()
    local at = svc and svc.at
    local me = svc and svc:Me()
    -- my table, or the host button
    local atTable = at ~= nil
    p.host:SetShown(not atTable)
    p.host:SetEnabled(svc ~= nil)
    UI.Show(p.hostNote, not atTable)
    p.banner:SetShown(atTable)
    UI.Show(p.bannerTitle, atTable)
    UI.Show(p.bannerLine, atTable)
    p.open:SetShown(atTable)
    p.leave:SetShown(atTable)
    if not atTable then
        local count = 0
        if svc then count = table.getn(svc.env.peers()) end
        local notice = svc and svc:CurrentNotice()
        if notice then
            -- what just happened to my table (closed, no answer, ...)
            UI.SetFitted(p.hostNote, notice.text, 320)
            UI.Col(p.hostNote, C.accent)
        else
            UI.Col(p.hostNote, C.dim)
            if count == 1 then
                UI.Txt(p.hostNote, '1 other player here has this lobby.')
            else
                UI.Txt(p.hostNote, count .. ' other players here have this lobby.')
            end
        end
    else
        local title, line
        if at.host == me then title = 'You are hosting a table' else title = 'You are at ' .. at.host .. "'s table" end
        local snap = at.snap
        if at.role == 'pending' or not snap then
            line = 'Joining...'
        elseif snap.phase == 'lobby' then
            line = 'Waiting for players, ' .. table.getn(snap.seats) .. ' of 8 seats taken'
        elseif snap.phase == 'over' then
            line = 'Game over'
        else
            line = 'Round ' .. snap.round .. ' in progress'
        end
        if at.role == 'watch' then line = line .. '  (watching)' end
        UI.Txt(p.bannerTitle, title)
        UI.Txt(p.bannerLine, line)
        if at.host == me then p.leave:SetLabel('CLOSE') else p.leave:SetLabel('LEAVE') end
    end

    local list = svc and svc:Tables() or {}
    hub.tableRows = {}
    for r = 1, TABLE_ROWS do
        local row = p.rows[r]
        local t = list[r]
        hub.tableRows[r] = t
        local on = t ~= nil
        row.panel:SetShown(on)
        UI.Show(row.name, on)
        UI.Show(row.info, on)
        UI.Show(row.state, on)
        row.join:SetShown(on)
        row.watch:SetShown(on and not (t and t.mine))
        if on then
            local name = t.host .. "'s table"
            if t.mine then name = 'Your table' end
            UI.SetFitted(row.name, name, 230)
            UI.Txt(row.info, TableInfo(t))
            local state, color = TableState(t)
            UI.Txt(row.state, state)
            UI.Col(row.state, color)
            local mineNow = at and at.host == t.host
            if t.mine or mineNow then
                row.join:SetLabel('OPEN')
                row.join:SetStyle('primary')
                row.join:SetEnabled(true)
                row.watch:SetShown(false)
            else
                row.join:SetLabel('JOIN')
                row.join:SetEnabled(at == nil and t.phase == 'lobby' and t.n < t.max)
                row.watch:SetEnabled(at == nil)
            end
            if t.mine or mineNow then row.panel:SetColors(C.rowHi, C.accent) else row.panel:SetColors(C.row, C.line) end
        end
    end
    local none = table.getn(list) == 0
    UI.Show(p.empty1, none)
    UI.Show(p.empty2, none)
    local extra = table.getn(list) - TABLE_ROWS
    UI.Show(p.more, extra > 0)
    if extra > 0 then UI.Txt(p.more, extra .. ' MORE NOT SHOWN') end
end

local function DrawBattleship(p)
    local svc = ShipsSvc()
    local names = ShipsOpponents(svc)
    local stillHere = false
    for i = 1, table.getn(names) do
        if names[i] == picked then stillHere = true end
    end
    if not stillHere then picked = names[1] end
    hub.playerRows = {}
    for r = 1, PLAYER_ROWS do
        local b = p.players[r]
        local name = names[r]
        hub.playerRows[r] = name
        b:SetShown(name ~= nil)
        if name then
            b:SetLabel(name)
            if name == picked then b:SetStyle('tabOn') else b:SetStyle('ghost') end
        end
    end
    local nobody = table.getn(names) == 0
    UI.Show(p.nobody1, nobody)
    UI.Show(p.nobody2, nobody)
    if not svc then return end
    local playing = svc:Playing()
    local note, noteColor = '', C.dim
    if svc.outgoing then
        p.challenge:SetLabel('CANCEL')
        p.challenge:SetStyle('danger')
        p.challenge:SetEnabled(true)
        local left = math.max(0, math.ceil(ShipsNet.OFFER_TIMEOUT - (svc:Now() - svc.outgoing.at)))
        note = 'Waiting for ' .. svc.outgoing.to .. ' to answer (' .. left .. ' s).'
    else
        p.challenge:SetLabel('CHALLENGE')
        p.challenge:SetStyle('primary')
        p.challenge:SetEnabled(picked ~= nil and not playing)
    end
    if picked then UI.Txt(p.who, 'vs ' .. picked) else UI.Txt(p.who, 'pick a player') end
    p.computer:SetEnabled(not playing)
    p.open:SetShown(playing ~= nil)
    UI.Show(p.accept, playing == nil)
    UI.Show(p.accept.label, playing == nil)
    if playing == nil then p.accept:SetChecked(svc:Settings().accept) end
    if playing then
        local opp = playing.opp
        if playing.role == 'bot' then opp = 'the computer' end
        note = 'You are playing ' .. opp .. '.'
    end
    local notice = svc:CurrentNotice()
    if notice then
        note = notice.text
        noteColor = C.accent
    end
    UI.SetFitted(p.note, note, 512)
    UI.Col(p.note, noteColor)
end

local function DrawSolo(p)
    local bundle = Games.HasBundle()
    for i = 1, table.getn(p.cards) do
        local card = p.cards[i]
        card.button:SetEnabled(bundle or not card.def.bundle)
    end
    UI.Show(p.missing, not bundle)
end

Render = function()
    if not hub or IsDestroyed(hub.frame) then return end
    hub.frame.close:SetShown(true)
    for i = 1, table.getn(TABS) do
        local tab = hub.tabs[i]
        local on = (i == lastTab)
        tab.button:SetStyle(on and 'tabOn' or 'tab')
        UI.Show(tab.mark, on)
        UI.Col(tab.label, on and C.text or C.dim)
    end
    local key = TABS[lastTab].key
    local view = hub.views[lastTab]
    if key == 'liarsdice' then
        DrawLiarsDice(view)
    elseif key == 'chess' then
        DrawChess(view)
    elseif key == 'bomber' then
        DrawBomber(view)
    elseif key == 'blocks' then
        DrawBlocks(view)
    elseif key == 'battleship' then
        DrawBattleship(view)
    else
        DrawSolo(view)
    end
end

--- Opens the window on a tab ('liarsdice', 'chess', 'bomber', 'blocks', 'battleship', 'solo').
function OpenTab(key)
    for i = 1, table.getn(TABS) do
        if TABS[i].key == key then lastTab = i end
    end
    if key == 'chess' then chessPage = 'new' end
    if hub and not IsDestroyed(hub.frame) then
        UI.Raise(hub.frame)
        SelectTab(lastTab)
        return
    end
    local layer = Games.Layer()
    if not layer then return end
    Build(layer)
end

--- The lobby's Minigames button: opens the window, or closes it when it is open.
function Toggle()
    if hub and not IsDestroyed(hub.frame) then
        Close()
        return
    end
    local layer = Games.Layer()
    if not layer then return end
    Build(layer)
end

function IsOpen()
    return hub ~= nil and not IsDestroyed(hub.frame)
end
