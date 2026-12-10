-- Nuggets Lobby: the wider lobby.
--
-- FAF's lobby is a 1024x768 panel in a band that runs across the screen. This makes the panel
-- 1560x832 and keeps FAF's parts: the same band, the slots (FAF's columns, a little more space
-- between them), chat, AI and observer panels where FAF puts them (chat and observers 64 px
-- taller). Next to the slots the map (bigger than FAF's) and right of it the map's numbers and
-- Game Options / Mods / Unit Restrictions; below the slots, next to the observers, the game
-- options with Hide default options, a search box and the view toggle above them: two columns
-- of FAF's rows (the label above the value), or one column with label and value on one line, or
-- FAF's own size: the options in FAF's narrow list at the right, chat and observers wider so they
-- fill the rest (the toggle's choice is kept). The Mods tab follows the toggle: game mods and UI
-- mods side by side, or one list with both. Patchnotes, the host's map button and Presets sit
-- next to each other in the bottom bar. The random map button is gone.
--
-- Also (any screen size): the host changes a game option by clicking its row; the option list's
-- groups (lobby.lua) get titles: across the whole width, with the group's options below it.
--
-- FAF's controls are moved, not rebuilt. New: the panel's texture cut into pieces (FAF's own
-- lobby.dds, so the wider panel looks the same), the tab buttons, the map details, the option
-- rows (copies of FAF's, or one-line ones), the view toggle and the Mods list.
--
-- Positions are in FAF's unscaled lobby pixels (LayoutHelpers scales them).

local UIUtil = import('/lua/ui/uiutil.lua')
local LayoutHelpers = import('/lua/maui/layouthelpers.lua')
local Group = import('/lua/maui/group.lua').Group
local Bitmap = import('/lua/maui/bitmap.lua').Bitmap
local ItemList = import('/lua/maui/itemlist.lua').ItemList
local Tooltip = import('/lua/ui/game/tooltip.lua')

local C = nil      -- the lobby glue's context (lobby.lua Setup)
local L = nil      -- this lobby window's layout state

local LOBBY_TEX = '/scx_menu/lan-game-lobby/lobby.dds'
local EDGE = 17          -- rows of lobby.dds that are the top / bottom edge
local ROW = 36           -- height of one of FAF's option rows
local LINE = 24          -- height of a one-line row (the one-column view)
local LINE_SPLIT = 0.58  -- where a one-line row's value box starts (share of the row's width)
local PREF_ONE_COLUMN = 'NuggetsLobby_OneColumn'   -- true for the one-column view (older builds)
local PREF_VIEW = 'NuggetsLobby_LobbyView'         -- 'two', 'one' or 'small'
local VIEWS = { 'two', 'one', 'small' }
local TOGGLE_W = 78      -- the view toggle right of the search box: three buttons of 26
local SMALL_OPT_W = 302  -- the options in the 'small' view (FAF's panel is 198, a little wider)
local FAF_CHAT_W = 478   -- FAF's chat and observer panels, 23 px apart
local FAF_OBS_W = 278
local GAP = 23

local WIDTH = 1560       -- the panel (FAF: 1024 x 768)
local HEIGHT = 832
local SLOTS_EXTRA = 148  -- what the slots get on top of FAF's 792, as space between the columns
local MAP = 310          -- the map (FAF: 198), next to the slots
local RX = 813           -- the options: FAF's x, 10 px right of FAF's slots

local function Floor(x) return math.floor(x) end
local function Mod(a, b) return a - math.floor(a / b) * b end

-- left/top of `control` at x, y of the panel, the other edges following its size
local function Place(control, x, y)
    LayoutHelpers.AtLeftTopIn(control, C.Up('GUI').panel, x, y)
    LayoutHelpers.ResetRight(control)
    LayoutHelpers.ResetBottom(control)
end

local function ScreenSize(gui)
    local scale = LayoutHelpers.GetPixelScaleFactor()
    return gui.Width() / scale, gui.Height() / scale
end

----------------------------------------------------------------------------
-- Geometry
----------------------------------------------------------------------------

-- nil when the screen (in lobby pixels) is too narrow: the lobby stays as FAF made it
local function Geometry(gui)
    local sw, sh = ScreenSize(gui)
    if sw < WIDTH + 40 or sh < HEIGHT + 40 then return nil end
    local g = { sw = sw, sh = sh, pw = WIDTH, ph = HEIGHT, map = MAP, rx = RX }
    g.extra = SLOTS_EXTRA
    g.mapX = 803 + g.extra + 10                -- 10 px right of the slots, as in FAF
    g.infoX = g.mapX + MAP + 12                -- right of the map, to the panel's right edge:
    g.infoW = WIDTH - 13 - g.infoX             --   the map's numbers at the top, the tabs below
    g.optTop = 459                             -- the options: next to the observers, below the slots
    g.searchY = g.optTop - 34                  -- Hide default options and the search box above
                                               -- the options, under the map
    g.rw = WIDTH - 13 - RX
    g.chatW, g.obsX, g.obsW = FAF_CHAT_W, 512, FAF_OBS_W
    return g
end

-- the bottom row for the view: chat, observers, options. 'small': the options a little wider than
-- FAF makes them (302, FAF 198) at the panel's right edge; chat and observers share the rest as
-- FAF's 478 : 278.
local function ViewGeometry(g)
    if L.small then
        g.rw = SMALL_OPT_W
        g.rx = WIDTH - 13 - SMALL_OPT_W
        local both = g.rx - GAP - 11 - GAP
        g.chatW = Floor(both * FAF_CHAT_W / (FAF_CHAT_W + FAF_OBS_W))
        g.obsW = both - g.chatW
        g.obsX = 11 + g.chatW + GAP
    else
        g.rx = RX
        g.rw = WIDTH - 13 - RX
        g.chatW, g.obsX, g.obsW = FAF_CHAT_W, 512, FAF_OBS_W
    end
end

----------------------------------------------------------------------------
-- The panel: FAF's lobby.dds, cut so the wider panel has FAF's edges and body
----------------------------------------------------------------------------

-- lobby.dds is 179/255 black between its edges (rows 17..750); the edge rows have three
-- recesses (columns 45..175, 366..657, 849..979) and are plain elsewhere, the same in every skin.
-- FAF's wide.dds pieces carry the band to the screen's edges at 768 px; the band here is drawn
-- to the screen's edges in the same way at the panel's height.

-- a piece of lobby.dds' edge rows: columns u0..u1 at panel x, width w
local function EdgePiece(gui, u0, u1, top, x, w)
    local panel = gui.panel
    local v0 = top and 0 or 768 - EDGE
    local b = Bitmap(gui, UIUtil.SkinnableFile(LOBBY_TEX))
    b:SetUV(u0 / 1024, v0 / 768, (u1 + 1) / 1024, (v0 + EDGE) / 768)
    LayoutHelpers.SetDimensions(b, w, EDGE)
    LayoutHelpers.AtLeftIn(b, panel, x)
    LayoutHelpers.ResetRight(b)
    if top then
        LayoutHelpers.AtTopIn(b, panel, 0)
        LayoutHelpers.ResetBottom(b)
    else
        LayoutHelpers.AtBottomIn(b, panel, 0)
        LayoutHelpers.ResetTop(b)
    end
    b.Depth:Set(function() return panel.Depth() end)
    b:DisableHitTest()
    table.insert(L.band, b)
    return b
end

-- the plain edge (column 700) from panel x a to b
local function Plain(gui, top, a, b)
    if b > a then EdgePiece(gui, 700, 700, top, a, b - a) end
end

-- the plain edge between two screen positions (functions), outside the panel
local function PlainOut(gui, top, left, right)
    local b = EdgePiece(gui, 700, 700, top, 0, 1)
    b.Left:Set(left)
    b.Right:Set(right)
    LayoutHelpers.ResetWidth(b)
end

local function Band(gui, g)
    local panel = gui.panel
    local W = g.pw
    L.band = {}
    -- the panel's own texture would stretch: it is made invisible (alpha: FAF's skin changes set
    -- the texture again) and drawn in pieces instead; FAF's 768 px side pieces likewise
    LayoutHelpers.SetDimensions(panel, W, g.ph)
    panel:SetAlpha(0, false)
    if gui.panelWideLeft then gui.panelWideLeft:SetAlpha(0, false) end
    if gui.panelWideRight then gui.panelWideRight:SetAlpha(0, false) end

    local body = Bitmap(gui)
    body:SetSolidColor('b3000000')
    body.Left:Set(gui.Left)
    body.Right:Set(gui.Right)
    body.Top:Set(function() return panel.Top() + LayoutHelpers.ScaleNumber(EDGE) end)
    body.Bottom:Set(function() return panel.Bottom() - LayoutHelpers.ScaleNumber(EDGE) end)
    LayoutHelpers.ResetWidth(body)
    LayoutHelpers.ResetHeight(body)
    body.Depth:Set(function() return panel.Depth() end)
    body:DisableHitTest()
    table.insert(L.band, body)

    for _, top in { true, false } do
        PlainOut(gui, top, gui.Left, panel.Left)
        PlainOut(gui, top, panel.Right, gui.Right)
    end

    -- top: as FAF's up to column 657 (game version, faction icons), the right recess at the
    -- right end (Settings)
    EdgePiece(gui, 0, 657, true, 0, 658)
    Plain(gui, true, 658, W - 175)
    EdgePiece(gui, 849, 1023, true, W - 175, 175)

    -- bottom: Exit as FAF's, the middle recess under Launch Game (centred, as the button), the
    -- right recess widened in its flat middle for Patchnotes / map / Presets in a row
    local mid = Floor(W / 2) - 146
    local r3 = W - 175 - 244
    EdgePiece(gui, 0, 365, false, 0, 366)
    Plain(gui, false, 366, mid)
    EdgePiece(gui, 366, 657, false, mid, 292)
    Plain(gui, false, mid + 292, r3)
    EdgePiece(gui, 849, 871, false, r3, 23)
    EdgePiece(gui, 900, 900, false, r3 + 23, 375 - 23 - 21)
    EdgePiece(gui, 959, 1023, false, r3 + 375 - 21, W - (r3 + 375 - 21))

    -- the slots' backgrounds hang on the lobby window at the panel's depth, drawn over FAF's panel
    -- because they are made after it: keep them over the band drawn here
    for _, slot in gui.slots or {} do
        local bg = slot.SlotBackground
        if bg then bg.Depth:Set(function() return panel.Depth() + 1 end) end
    end
end

----------------------------------------------------------------------------
-- Slots: FAF's columns at FAF's widths, the extra width as space between them
----------------------------------------------------------------------------

local COLUMN_POSITIONS = { 1, 21, 47, 91, 133, 395, 465, 535, 605, 677, 749 }
-- how far each column moves for 148 px of extra width: 10 px more before Rating, Games and
-- Nickname, 28 after the Nickname, 18 more between the columns after it
local COLUMN_SHIFT = { 0, 0, 10, 20, 30, 58, 76, 94, 112, 130, 148 }
local SLOT_FIELDS = { 'slotNumber', 'KinderCountry', 'ratingText', 'numGamesText', 'name', 'color',
                      'faction', 'team', 'CPUGroup', 'pingGroup', 'ready' }

local function ColumnX(i, extra)
    return COLUMN_POSITIONS[i] + Floor(COLUMN_SHIFT[i] * extra / 148)
end

local function Slots(gui, g)
    local extra = g.extra
    for _, slot in gui.slots or {} do
        if slot.SlotBackground then LayoutHelpers.SetWidth(slot.SlotBackground, 792 + extra) end
        for i = 3, 11 do
            local ctrl = slot[SLOT_FIELDS[i]]
            if ctrl then LayoutHelpers.AtLeftIn(ctrl, slot, ColumnX(i, extra)) end
        end
    end
    -- FAF's column labels, caught as the lobby made them (lobby.lua), follow their columns
    local group = gui.labelGroup
    local labels = C.captured.columns
    if not group or type(labels) ~= 'table' then return end
    for i = 1, table.getn(labels) do
        local label, col = labels[i].control, labels[i].column
        if label and not IsDestroyed(label) and type(col) == 'number' and col >= 3 and col <= 11 then
            LayoutHelpers.AtLeftIn(label, group, ColumnX(col, extra))
            LayoutHelpers.ResetRight(label)
        end
    end
end

----------------------------------------------------------------------------
-- The map, its details, and the bottom bar
----------------------------------------------------------------------------

-- chat, observers and options for the view (ViewGeometry); again when the view is switched
local function Bottom(gui, g)
    local panel = gui.panel
    -- chat and observers: FAF's places, down to the panel's bottom
    local bottom = g.ph - 64
    LayoutHelpers.SetDimensions(gui.chatPanel, g.chatW, bottom - 459)
    -- FAF sets the chat's edit box to a fixed width once
    if gui.chatEdit and gui.chatBG then
        local chatBG = gui.chatBG
        gui.chatEdit.Width:Set(function() return chatBG.Width() - LayoutHelpers.ScaleNumber(4) end)
    end
    local obsTop = C.IsHost() and 620 or 498
    LayoutHelpers.AtLeftTopIn(gui.observerPanel, panel, g.obsX, obsTop)
    LayoutHelpers.SetDimensions(gui.observerPanel, g.obsW, bottom - obsTop)
    -- the host's AI panel as wide as the observers, FAF's buttons above them in the middle
    if gui.AIFillPanel then LayoutHelpers.SetWidth(gui.AIFillPanel, g.obsW) end
    if gui.defaultOptions then
        LayoutHelpers.AtLeftTopIn(gui.defaultOptions, gui.observerPanel, 11 + Floor((g.obsW - FAF_OBS_W) / 2), -94)
    end
    if gui.chatDisplay then gui.chatDisplay:ReflowLines() end

    -- the options below the map, down to FAF's bottom (the chat's)
    LayoutHelpers.AtLeftTopIn(gui.optionsPanel, panel, g.rx, g.optTop)
    LayoutHelpers.SetDimensions(gui.optionsPanel, g.rw, g.ph - 64 - g.optTop)
end

local function MapAndBar(gui, g)
    local panel = gui.panel
    local S = g.map
    LayoutHelpers.AtLeftTopIn(gui.mapPanel, panel, g.mapX, 88)
    LayoutHelpers.SetDimensions(gui.mapPanel, S, S)
    local view = gui.mapView
    if view then
        -- the preview draws at view.size; FAF makes it 2 px larger than its panel
        view.size = S + 2
        LayoutHelpers.SetDimensions(view, S + 2, S + 2)
        if view.mapPreview then LayoutHelpers.SetDimensions(view.mapPreview, S + 2, S + 2) end
    end
    if gui.randMap then gui.randMap:Hide() end
    if gui.autoTeams and gui.defaultOptions then LayoutHelpers.RightOf(gui.autoTeams, gui.defaultOptions, -19) end
    Bottom(gui, g)

    -- the bottom bar: Patchnotes (or Briefing), the host's map button (FAF's Options button,
    -- which opens the map window) or a player's Mod Manager, Presets / Unit Manager
    local isHost = C.IsHost()
    local function Bar(btn, x)
        if not btn or not gui.launchGameButton then return end
        LayoutHelpers.AtLeftIn(btn, panel, x)
        LayoutHelpers.ResetRight(btn)
        LayoutHelpers.AtVerticalCenterIn(btn, gui.launchGameButton, 7)
        LayoutHelpers.ResetBottom(btn)
    end
    Bar(gui.restrictedUnitsOrPresetsBtn, g.pw - 178)
    Bar(gui.gameoptionsButton, g.pw - 300)
    Bar(gui.patchnotesButton, g.pw - 422)
    Bar(gui.briefingButton, g.pw - 422)
    Bar(gui.loadButton, g.pw - 544)
    if isHost and gui.gameoptionsButton and gui.gameoptionsButton.label then
        gui.gameoptionsButton.label:SetText('Change Map')
    end
end

-- the map's resource markers, per save file: { mass = n, hydro = n }
local saveInfo = {}

local function SaveInfo(scen)
    local file = scen and scen.save
    if type(file) ~= 'string' then return nil end
    if saveInfo[file] then return saveInfo[file] end
    local info = { mass = 0, hydro = 0 }
    if DiskGetFileInfo(file) then
        -- read as FAF's map window reads it (MapUtil.CheckMapHasMarkers)
        local data = {}
        local ok = pcall(function()
            doscript('/lua/dataInit.lua', data)
            doscript(file, data)
        end)
        local chain = ok and data.Scenario and data.Scenario.MasterChain
        local markers = chain and chain['_MASTERCHAIN_'] and chain['_MASTERCHAIN_'].Markers
        if type(markers) == 'table' then
            for _, m in markers do
                if type(m) == 'table' then
                    if m.type == 'Mass' then info.mass = info.mass + 1
                    elseif m.type == 'Hydrocarbon' then info.hydro = info.hydro + 1 end
                end
            end
        end
    end
    saveInfo[file] = info
    return info
end

-- the numbers FAF's map window shows, and the map's resource points
local function FillDetails(scen, save)
    local list = L.details
    if not list or IsDestroyed(list) then return end
    list:DeleteAllItems()
    if type(scen) ~= 'table' then return end
    if scen.size then
        -- a generated map's real size (maps.lua), else FAF's line
        local ok, line = pcall(function() return C.Module('maps').SizeLine(scen) end)
        if ok and line then
            list:AddItem(line)
        else
            list:AddItem(LOCF("<LOC map_select_0000>Map Size: %dkm x %dkm", scen.size[1] / 50, scen.size[2] / 50))
        end
    end
    local conf = scen.Configurations and scen.Configurations.standard
    local armies = conf and conf.teams and conf.teams[1] and conf.teams[1].armies
    if type(armies) == 'table' then
        list:AddItem(LOCF("<LOC map_select_0001>Max Players: %d", table.getsize(armies)))
    end
    if scen.map_version then
        list:AddItem(LOC("<LOC MAINMENU_0007>Version: ") .. tostring(scen.map_version))
    end
    if save then
        list:AddItem('Mass Points: ' .. tostring(save.mass))
        list:AddItem('Hydrocarbon Points: ' .. tostring(save.hydro))
    end
end

local function RefreshDetails()
    local info = C.Up('gameInfo')
    local file = info and info.GameOptions and info.GameOptions.ScenarioFile
    if not L.details or file == L.detailsFile then return end
    L.detailsFile = file
    local scen = nil
    if file and file ~= '' then scen = import('/lua/ui/maputil.lua').LoadScenario(file) end
    local save = scen and scen.save and saveInfo[scen.save]
    FillDetails(scen, save)
    if scen and not save then
        -- reading the save file takes a moment on big maps: after the lobby has drawn
        local token = (L.detailsToken or 0) + 1
        L.detailsToken = token
        local mine = L
        ForkThread(function()
            WaitSeconds(0.2)
            if L ~= mine or L.detailsToken ~= token or IsDestroyed(L.details) then return end
            local ok, s = pcall(SaveInfo, scen)
            if ok and s and L == mine and L.detailsToken == token then FillDetails(scen, s) end
        end)
    end
end

-- right of the map (FAF's map name and game quality stay at the top right, where FAF puts them)
local function MapDetails(gui, g)
    local list = ItemList(gui.panel)
    list:SetFont(UIUtil.bodyFont, 13)
    list:SetColors(UIUtil.fontColor, "00000000", UIUtil.fontColor, "00000000", UIUtil.fontColor, "00000000")
    Place(list, g.infoX, 88)
    LayoutHelpers.SetDimensions(list, g.infoW, 100)
    list:DisableHitTest()
    L.details = list
end

----------------------------------------------------------------------------
-- FAF's option rows, in two columns
----------------------------------------------------------------------------

-- the same row as FAF's CreateOptionElements makes
local function OptionRow(parent)
    local element = Group(parent)

    element.bg = Bitmap(element)
    element.bg:SetSolidColor('ff333333')
    element.bg.Left:Set(element.Left)
    element.bg.Right:Set(element.Right)
    element.bg.Bottom:Set(function() return element.value.Bottom() + 2 end)
    element.bg.Top:Set(element.Top)

    element.bg2 = Bitmap(element)
    element.bg2:SetSolidColor('ff000000')
    element.bg2.Left:Set(function() return element.bg.Left() + 1 end)
    element.bg2.Right:Set(function() return element.bg.Right() - 1 end)
    element.bg2.Bottom:Set(function() return element.bg.Bottom() - 1 end)
    element.bg2.Top:Set(function() return element.value.Top() + 0 end)

    LayoutHelpers.SetHeight(element, ROW)
    element:DisableHitTest()

    element.text = UIUtil.CreateText(element, '', 14, "Arial")
    element.text:SetColor(UIUtil.fontColor)
    element.text:DisableHitTest()
    LayoutHelpers.AtLeftTopIn(element.text, element, 5)

    element.value = UIUtil.CreateText(element, '', 14, "Arial")
    element.value:SetColor(UIUtil.fontOverColor)
    element.value:DisableHitTest()
    LayoutHelpers.AtRightTopIn(element.value, element, 5, 16)

    return element
end

-- FAF's redraw puts the value under the label (and the mods line's texts in the middle); a
-- one-line row puts the label on the left and the value on the right again
local function LineText(el)
    LayoutHelpers.AtLeftTopIn(el.text, el, 6, 2)
    LayoutHelpers.AtRightTopIn(el.value, el, 8, 2)
    LayoutHelpers.ResetLeft(el.value)
end

-- a row of the one-column view: the label on the left, the value in a black box on the right
local function LineRow(parent)
    local element = Group(parent)
    element.oneLine = true

    element.bg = Bitmap(element)
    element.bg:SetSolidColor('ff333333')
    element.bg.Left:Set(element.Left)
    element.bg.Right:Set(element.Right)
    element.bg.Top:Set(element.Top)
    element.bg.Bottom:Set(function() return element.Bottom() - 2 end)

    element.bg2 = Bitmap(element)
    element.bg2:SetSolidColor('ff000000')
    element.bg2.Left:Set(function() return element.Left() + Floor((element.Right() - element.Left()) * LINE_SPLIT) end)
    element.bg2.Right:Set(function() return element.bg.Right() - 1 end)
    element.bg2.Top:Set(function() return element.bg.Top() + 1 end)
    element.bg2.Bottom:Set(function() return element.bg.Bottom() - 1 end)

    LayoutHelpers.SetHeight(element, LINE)
    element:DisableHitTest()

    element.text = UIUtil.CreateText(element, '', 14, "Arial")
    element.text:SetColor(UIUtil.fontColor)
    element.text:DisableHitTest()
    element.value = UIUtil.CreateText(element, '', 14, "Arial")
    element.value:SetColor(UIUtil.fontOverColor)
    element.value:DisableHitTest()
    LineText(element)

    return element
end

-- `cols` columns of rows `rowH` high filling `container` (unscaled width w, height h); column
-- by column
local function RowGrid(container, w, h, cols, make, rowH)
    local gap = 14
    local colW = Floor((w - gap * (cols - 1)) / cols)
    local rows = math.max(1, Floor(h / rowH))
    local list = {}
    for i = 1, rows * cols do
        local c = Floor((i - 1) / rows)
        local r = Mod(i - 1, rows)
        local el = make(container)
        LayoutHelpers.SetWidth(el, colW)
        LayoutHelpers.AtLeftTopIn(el, container, c * (colW + gap), r * rowH)
        list[i] = el
    end
    return list, rows
end


local AddClickers

-- The mouse wheel scrolls the list wherever it is over it. The engine sends the wheel to the
-- topmost control under the mouse and then to that control's parents. FAF puts its option list
-- under its panel (DepthOverParent -1) and the panel's frame (SurroundWithBorder, its middle
-- piece takes the mouse) over it, so where no row is (the gap between the two columns, right
-- where a title's text sits) the frame got the wheel and the list never did. A clear layer over
-- the whole list, above the frame and under the rows' click layers, takes it there.
local function Wheel(container, event)
    if container and not IsDestroyed(container) and container.ScrollLines then
        container:ScrollLines(nil, event.WheelRotation > 0 and -1 or 1)
    end
    return true
end

local function WheelCatcher(gui)
    local container = gui.OptionContainer
    if not container or container.NuggetsWheel then return end
    local catcher = Bitmap(container)
    catcher:SetSolidColor('00000000')
    LayoutHelpers.FillParent(catcher, container)
    -- the rows are list + 1, their click layers list + 6, the frame's middle piece list + 4
    catcher.Depth:Set(function() return container.Depth() + 5 end)
    catcher.HandleEvent = function(self, event)
        if event.Type == 'WheelRotation' then return Wheel(container, event) end
        return false
    end
    container.NuggetsWheel = catcher
end

-- a group's title in `text` (FAF's title font) within `row`: 14 px, 12 when that is too wide (a
-- long mod name in FAF's narrow list), cut with ... when even that is
local function FitTitle(text, row, s)
    local maxW = row.Width() - LayoutHelpers.ScaleNumber(8)
    local size = 14
    text:SetFont(UIUtil.titleFont, 14)
    if text:GetStringAdvance(s) > maxW then
        size = 12
        text:SetFont(UIUtil.titleFont, 12)
    end
    local shown = s
    local n = string.len(s)
    while n > 1 and text:GetStringAdvance(shown) > maxW do
        n = n - 1
        shown = string.sub(s, 1, n) .. '...'
    end
    text:SetText(shown)
end

-- a group's title across the list: FAF's title look (as in its Game Options window), a line
-- under it; rows `rowH` high
local function TitleRow(container, w, r, rowH)
    local t = Group(container)
    LayoutHelpers.SetDimensions(t, w, rowH)
    LayoutHelpers.AtLeftTopIn(t, container, 0, (r - 1) * rowH)
    t:DisableHitTest()
    t.text = UIUtil.CreateText(t, '', 14, UIUtil.titleFont)
    t.text:SetColor(UIUtil.fontOverColor)
    t.text:DisableHitTest()
    LayoutHelpers.AtHorizontalCenterIn(t.text, t)
    LayoutHelpers.AtTopIn(t.text, t, rowH == LINE and 3 or 11)
    t.rule = Bitmap(t)
    t.rule:SetSolidColor('ff5c5235')
    LayoutHelpers.AtLeftIn(t.rule, t, 0)
    LayoutHelpers.AtRightIn(t.rule, t, 0)
    LayoutHelpers.AtBottomIn(t.rule, t, rowH == LINE and 2 or 5)
    LayoutHelpers.SetHeight(t.rule, 1)
    LayoutHelpers.ResetWidth(t.rule)
    LayoutHelpers.ResetTop(t.rule)
    t.rule:DisableHitTest()
    t:Hide()
    return t
end

-- the option rows: two columns of FAF's rows, one column of one-line rows (L.oneCol), or one
-- column of FAF's rows (L.small, FAF's own list); called again when the view is switched
local function OptionGrid(gui, g)
    local container = gui.OptionContainer
    if not container or type(gui.OptionDisplay) ~= 'table' then return end
    for _, el in gui.OptionDisplay do
        if el and not IsDestroyed(el) then el:Destroy() end
    end
    for _, t in L.titles or {} do
        if not IsDestroyed(t) then t:Destroy() end
    end
    local w = g.rw - 18
    local h = g.ph - 64 - g.optTop - 1
    local rowH = ROW
    local list, rows
    if L.oneCol then
        rowH = LINE
        list, rows = RowGrid(container, w, h, 1, LineRow, LINE)
    elseif L.small then
        list, rows = RowGrid(container, w, h, 1, OptionRow, ROW)
    else
        list, rows = RowGrid(container, w, h, 2, OptionRow, ROW)
    end
    for i = 1, table.getn(list) do AddClickers(list[i], i) end
    L.cells = list
    L.gridRows = rows
    -- a group's title across the list, one per row of the grid (shown when a title is there)
    L.titles = {}
    for r = 1, rows do L.titles[r] = TitleRow(container, w, r, rowH) end
    gui.OptionDisplay = list
    container.top = 0
    container:CalcVisible()
end

----------------------------------------------------------------------------
-- The host changes an option by clicking its row
----------------------------------------------------------------------------

local function OptionLists()
    local opts = import('/lua/ui/lobby/lobbyoptions.lua')
    local lists = { opts.globalOpts, opts.teamOptions, opts.AIOpts }
    local info = C.Up('gameInfo')
    local file = info and info.GameOptions and info.GameOptions.ScenarioFile
    if file and file ~= '' then
        if L.scenFile ~= file then
            L.scenFile = file
            L.scenOpts = nil
            local scenario = import('/lua/ui/maputil.lua').LoadScenario(file)
            if scenario and type(scenario.options) == 'table' then L.scenOpts = scenario.options end
        end
        if L.scenOpts then table.insert(lists, L.scenOpts) end
    end
    return lists
end

-- the option definition shown in a row (FAF's rows carry the label, not the option's key)
local function FindOption(data)
    if type(data) ~= 'table' or data.mod or data.header or not data.text then return nil end
    -- the grouped list's rows carry their option
    local opt = data.opt
    if type(opt) == 'table' and opt.key and type(opt.values) == 'table' then return opt end
    local lists = OptionLists()
    for i = 1, table.getn(lists) do
        if type(lists[i]) == 'table' then
            for _, opt in lists[i] do
                if type(opt) == 'table' and opt.label == data.text and opt.key and type(opt.values) == 'table' then
                    return opt
                end
            end
        end
    end
    return nil
end

local function CanEdit()
    if not C.IsOn() or not C.IsHost() then return false end
    local gui = C.Up('GUI')
    local btn = gui and gui.gameoptionsButton
    -- FAF disables its own Options button while the host is ready
    if btn and btn.IsDisabled and btn:IsDisabled() then return false end
    return true
end

local function CloseEditor()
    local combo = L and L.editor
    if not combo then return end
    L.editor = nil
    ForkThread(function()
        WaitSeconds(0.05)
        if not IsDestroyed(combo) then combo:Destroy() end
    end)
end

local function SetOption(opt, value)
    local set = rawget(C.lobby, 'SetGameOption')
    if type(set) ~= 'function' then return end
    set(opt.key, value)
    if opt.key == 'AutoTeams' then
        local assign = C.Up('AssignAutoTeams')
        if type(assign) == 'function' then assign() end
    end
end

local function OpenEditor(element, opt)
    CloseEditor()
    local Combo = import('/lua/ui/controls/combo.lua').Combo
    local gui = C.Up('GUI')
    local info = C.Up('gameInfo')
    local current = info and info.GameOptions and info.GameOptions[opt.key]
    local items, selected = {}, nil
    for index, val in opt.values do
        local key = val.key
        if key == nil then key = val end
        items[index] = LOCF(val.text or opt.value_text, key)
        if key == current then selected = index end
    end
    local combo = Combo(gui.panel, 14, 12, false, nil, "UI_Tab_Rollover_01", "UI_Tab_Click_01")
    combo.Left:Set(element.bg2.Left)
    combo.Width:Set(function() return element.bg2.Right() - element.bg2.Left() end)
    LayoutHelpers.ResetRight(combo)
    combo.Top:Set(element.bg2.Top)
    LayoutHelpers.ResetBottom(combo)
    combo.Depth:Set(function() return element.Depth() + 10 end)
    combo:AddItems(items, selected or opt.default or 1, opt.default)
    -- only the list shows: the combo's own face (its art and its left-aligned text, black while
    -- the list is open) is see-through, so the row keeps showing its value where it is and
    -- nothing jumps when the list opens or a choice is made
    for _, part in { combo._btnLeft, combo._btnMid, combo._btnRight, combo._text } do
        if part then part:SetAlpha(0, false) end
    end
    combo.OnClick = function(self, index, text)
        local value = opt.values[index].key
        if value == nil then value = opt.values[index] end
        CloseEditor()
        if CanEdit() and value ~= current then SetOption(opt, value) end
    end
    combo.OnHide = function(self, hidden)
        -- the list closed (clicked elsewhere): the combo goes too
        if L and L.editor == self then CloseEditor() end
    end
    L.editor = combo
    -- the list opens after this click is done: the lobby's global click handlers would
    -- otherwise see the click (outside the list) and close it again
    local mine = L
    ForkThread(function()
        WaitSeconds(0)
        if L == mine and L.editor == combo and not IsDestroyed(combo) then
            combo:HandleEvent({ Type = 'ButtonPress', Modifiers = { Left = true } })
        end
    end)
end


local SelectTab, OpenUnitManager

-- the search box's text for a tab, lower case ('' = no search)
local function SearchText(tab)
    return (L and L.search and L.search[tab]) or ''
end

local function Matches(text, needle)
    return string.find(string.lower(tostring(text or '')), needle, 1, true) ~= nil
end

local function ItemText(item)
    local ok, label = pcall(LOCF, item.text, item.key)
    local ok2, value = pcall(LOCF, item.value, item.key)
    return (ok and tostring(label) or tostring(item.text)) .. ' ' .. (ok2 and tostring(value) or tostring(item.value))
end

-- `list` (one of FAF's formatted option lists) with only what the search matches
local function Filtered(list)
    local needle = SearchText('options')
    if needle == '' or L.filterBroken or type(list) ~= 'table' then return list end
    L.filterCache = L.filterCache or setmetatable({}, { __mode = 'k' })
    local cached = L.filterCache[list]
    if cached and cached.needle == needle then return cached.out end
    -- a group's title stays with the options of the group that match; a title that matches
    -- (a mod's name) brings its whole group
    local out = {}
    local header, headerIn, wholeGroup = nil, false, false
    for i = 1, table.getn(list) do
        local item = list[i]
        if type(item) == 'table' then
            if item.header then
                header, headerIn = item, false
                wholeGroup = Matches(LOC(item.text), needle)
            elseif wholeGroup or Matches(ItemText(item), needle) then
                if header and not headerIn and item.group == header then
                    headerIn = true
                    table.insert(out, header)
                end
                table.insert(out, item)
            end
        end
    end
    L.filterCache[list] = { needle = needle, out = out }
    return out
end

-- runs one of FAF's option list functions with its lists filtered by the search: the lists are
-- locals of lobby.lua, set to the filtered ones for the call and set back right after
local function WithFilter(fn, a, b, c)
    if SearchText('options') == '' or L.filterBroken then return fn(a, b, c) end
    local full = C.Up('formattedOptions')
    local nonDefault = C.Up('nonDefaultFormattedOptions')
    local set1 = C.SetUp('formattedOptions', Filtered(full))
    local set2 = C.SetUp('nonDefaultFormattedOptions', Filtered(nonDefault))
    if not set1 or not set2 then
        -- this lobby's lists were not found: no option search (rows and clicks stay in step)
        if set1 then C.SetUp('formattedOptions', full) end
        if set2 then C.SetUp('nonDefaultFormattedOptions', nonDefault) end
        L.filterBroken = true
        C.WarnOnce('the option search could not find the lobby\'s option lists')
        return fn(a, b, c)
    end
    local ok, r1, r2, r3, r4 = pcall(fn, a, b, c)
    if set1 then C.SetUp('formattedOptions', full) end
    if set2 then C.SetUp('nonDefaultFormattedOptions', nonDefault) end
    if not ok then error(r1, 0) end
    return r1, r2, r3, r4
end

-- the option list as it is shown: Hide default options and the search applied
local function ShownList()
    local hide = C.Up('HideDefaultOptions')
    local data = hide and C.Up('nonDefaultFormattedOptions') or C.Up('formattedOptions')
    if type(data) ~= 'table' then return nil end
    return Filtered(data)
end

-- what row `index` of the option list shows now (nil when empty). The wider lobby's grid shows
-- the cells it placed (L.view); FAF's list shows the rows from its scroll position on.
local function RowItem(index)
    if L.wide and L.view then return L.view[index] end
    local gui = C.Up('GUI')
    local container = gui and gui.OptionContainer
    local data = ShownList()
    if not data or not container then return nil end
    return data[index + (container.top or 0)]
end

local function RowAction(item)
    if not item or item.header or not C.IsOn() then return nil end
    if item.mod then
        if item.tooltip == 'Lobby_BuildRestrict_Option' then return 'units' end
        if L.wide then return 'mods' end
        return nil
    end
    local opt = FindOption(item)
    if opt and CanEdit() then return 'edit', opt end
    return nil
end

-- FAF shows the option's tooltip on the label part and the value's on the value part; the rows
-- here get a transparent layer on top of each part that does the same, takes the clicks, and
-- lights the row up when it can be clicked. FAF's own handlers on the row stay as they are.
AddClickers = function(element, index)
    element.slotIndex = index
    -- FAF's backgrounds are hidden on an empty row: they take no mouse (the layers below show
    -- their tooltips)
    element.bg:DisableHitTest()
    element.bg2:DisableHitTest()
    local function Make(valuePart)
        local hit = Bitmap(element)
        hit:SetSolidColor('00000000')
        if element.oneLine then
            -- the label part left of the value box, the value part the box
            hit.Top:Set(element.bg.Top)
            hit.Bottom:Set(element.bg.Bottom)
            if valuePart then
                hit.Left:Set(element.bg2.Left)
                hit.Right:Set(element.bg.Right)
            else
                hit.Left:Set(element.bg.Left)
                hit.Right:Set(element.bg2.Left)
            end
        else
            hit.Left:Set(element.bg.Left)
            hit.Right:Set(element.bg.Right)
            if valuePart then
                hit.Top:Set(element.bg2.Top)
                hit.Bottom:Set(element.bg.Bottom)
            else
                hit.Top:Set(element.bg.Top)
                hit.Bottom:Set(element.bg2.Top)
            end
        end
        LayoutHelpers.ResetWidth(hit)
        LayoutHelpers.ResetHeight(hit)
        hit.Depth:Set(function() return element.Depth() + 5 end)
        hit.HandleEvent = function(self, event)
            if event.Type == 'WheelRotation' then return Wheel(element:GetParent(), event) end
            local ok, handled = pcall(function()
                local item = RowItem(element.slotIndex)
                if not item or item.header then
                    if event.Type == 'MouseExit' then Tooltip.DestroyMouseoverDisplay() end
                    return false
                end
                if event.Type == 'MouseEnter' then
                    local tip = nil
                    if item.manualTooltipTitle then
                        tip = { text = item.manualTooltipTitle, body = item.manualTooltipDescription }
                    elseif valuePart then
                        tip = item.valueTooltip
                    else
                        tip = item.tooltip
                    end
                    if tip then Tooltip.CreateMouseoverDisplay(self, tip, nil, true) end
                    if RowAction(item) then
                        element.bg:SetSolidColor('ff4a4a4a')
                        element.bg2:SetSolidColor('ff1e1e1e')
                    end
                elseif event.Type == 'MouseExit' then
                    Tooltip.DestroyMouseoverDisplay()
                    element.bg:SetSolidColor('ff333333')
                    element.bg2:SetSolidColor('ff000000')
                elseif event.Type == 'ButtonPress' and event.Modifiers and event.Modifiers.Left then
                    local action, opt = RowAction(item)
                    if action == 'edit' then
                        Tooltip.DestroyMouseoverDisplay()
                        OpenEditor(element, opt)
                        return true
                    elseif action == 'mods' then
                        SelectTab('mods')
                        return true
                    elseif action == 'units' then
                        OpenUnitManager()
                        return true
                    end
                end
                return false
            end)
            if not ok then C.WarnOnce(handled) end
            return ok and handled or false
        end
        return hit
    end
    element.hitLabel = Make(false)
    element.hitValue = Make(true)
end

----------------------------------------------------------------------------
-- Unit restrictions: FAF's Unit Manager, editable for the host
----------------------------------------------------------------------------

OpenUnitManager = function()
    local gui = C.Up('GUI')
    local info = C.Up('gameInfo')
    local current = info and info.GameOptions and info.GameOptions.RestrictedCategories
    local manager = import('/lua/ui/lobby/unitsmanager.lua')
    if CanEdit() then
        manager.CreateDialog(gui.panel, current, function(rc)
            if CanEdit() then
                local set = rawget(C.lobby, 'SetGameOption')
                if type(set) == 'function' then set('RestrictedCategories', rc) end
            end
        end, function() end, true)
    else
        manager.CreateDialog(gui.panel, current, function() end, function() end, false)
    end
end


----------------------------------------------------------------------------
-- Mods: game mods (the host picks) and this player's UI mods, with FAF's checkboxes
----------------------------------------------------------------------------

local GAME_MODS_HOST, GAME_MODS_PLAYER = 'Game mods (you pick, for everyone)', "Game mods (the host's choice)"
local UI_MODS = 'My UI mods (only for me)'

local function GameModsTitle()
    if C.IsHost() then return GAME_MODS_HOST end
    return GAME_MODS_PLAYER
end

local function ModRow(parent)
    local element = OptionRow(parent)
    element.sub = UIUtil.CreateText(element, '', 12, "Arial")
    element.sub:SetColor('8f9397')
    element.sub:DisableHitTest()
    LayoutHelpers.AtLeftTopIn(element.sub, element, 5, 17)
    local check = UIUtil.CreateCheckbox(element, '/CHECKBOX/')
    LayoutHelpers.AtRightIn(check, element, 2)
    LayoutHelpers.AtVerticalCenterIn(check, element, -1)
    element.check = check
    -- for a group's title (the FAF-size view's one list)
    element.rule = Bitmap(element)
    element.rule:SetSolidColor('ff5c5235')
    LayoutHelpers.AtLeftIn(element.rule, element, 0)
    LayoutHelpers.AtRightIn(element.rule, element, 0)
    LayoutHelpers.AtBottomIn(element.rule, element, 5)
    LayoutHelpers.SetHeight(element.rule, 1)
    LayoutHelpers.ResetWidth(element.rule)
    LayoutHelpers.ResetTop(element.rule)
    element.rule:DisableHitTest()
    element.rule:Hide()
    return element
end

-- a mod in the one-column view: its name on the left, what it is in the box, the checkbox at the
-- end; the list's group titles use the same rows (ModTitle)
local function LineModRow(parent)
    local element = LineRow(parent)
    element.sub = element.value
    element.sub:SetFont('Arial', 12)
    LayoutHelpers.AtRightTopIn(element.sub, element, 36, 4)
    element.rule = Bitmap(element)
    element.rule:SetSolidColor('ff5c5235')
    LayoutHelpers.AtLeftIn(element.rule, element, 0)
    LayoutHelpers.AtRightIn(element.rule, element, 0)
    LayoutHelpers.AtBottomIn(element.rule, element, 2)
    LayoutHelpers.SetHeight(element.rule, 1)
    LayoutHelpers.ResetWidth(element.rule)
    LayoutHelpers.ResetTop(element.rule)
    element.rule:DisableHitTest()
    element.rule:Hide()
    local check = UIUtil.CreateCheckbox(element, '/CHECKBOX/')
    LayoutHelpers.SetDimensions(check, 20, 20)
    LayoutHelpers.AtRightIn(check, element, 4)
    LayoutHelpers.AtVerticalCenterIn(check, element, -1)
    element.check = check
    return element
end

-- a mod row of a one-list view as a group's title (FAF's title look, a line under it), or back
-- to a mod
local function ModTitle(el, on)
    if on then
        el.bg:SetSolidColor('00000000')
        el.bg2:Hide()
        el.check:Hide()
        el.sub:SetText('')
        el.text:SetFont(UIUtil.titleFont, 14)
        el.text:SetColor(UIUtil.fontOverColor)
        LayoutHelpers.AtHorizontalCenterIn(el.text, el)
        LayoutHelpers.AtTopIn(el.text, el, el.oneLine and 3 or 11)
        el.rule:Show()
    else
        el.bg:SetSolidColor('ff333333')
        el.text:SetFont('Arial', 14)
        if el.oneLine then
            LayoutHelpers.AtLeftTopIn(el.text, el, 6, 2)
        else
            LayoutHelpers.AtLeftTopIn(el.text, el, 5, 0)
        end
        el.rule:Hide()
    end
    el.isTitle = on
end

local function ModName(uid)
    local all = import('/lua/mods.lua').AllMods()
    local mod = all[uid]
    return (mod and mod.name) or tostring(uid), mod
end

local function SortMods(list)
    table.sort(list, function(a, b)
        if a.on ~= b.on then return a.on end
        return string.lower(a.name) < string.lower(b.name)
    end)
end

-- Mods.GetDependencies walks every installed mod; installed mods don't change in the lobby
local function Deps(uid)
    L.deps = L.deps or {}
    local d = L.deps[uid]
    if not d then
        d = import('/lua/mods.lua').GetDependencies(uid)
        L.deps[uid] = d
    end
    return d
end

local function Blacklist()
    local ok, bl = pcall(function() return import('/etc/faf/blacklist.lua').Blacklist end)
    if ok and type(bl) == 'table' then return bl end
    return {}
end

-- what the Mods list shows: { game = {...}, ui = {...} } of { uid, name, on, sub, enabled }
local function ModData()
    local Mods = import('/lua/mods.lua')
    local selectable = Mods.AllSelectableMods()
    local selected = Mods.GetSelectedMods()
    local blacklist = Blacklist()
    local isHost = C.IsHost()
    local canEditSim = isHost and CanEdit()
    local available = C.Up('availableMods') or {}
    local simOn = C.Up('selectedSimMods') or {}
    local game, ui = {}, {}
    for uid, mod in selectable do
        if not blacklist[uid] and mod.enabled ~= false then
            local deps = Deps(uid)
            if not deps.missing then
                if mod.ui_only then
                    table.insert(ui, { uid = uid, name = mod.name or uid, on = selected[uid] and true or false,
                                       sub = 'UI mod', enabled = true, author = mod.author })
                elseif isHost then
                    local everyone = true
                    for _, peerMods in available do
                        if type(peerMods) == 'table' and not peerMods[uid] then everyone = false end
                    end
                    local on = simOn[uid] and true or false
                    table.insert(game, { uid = uid, name = mod.name or uid, on = on, author = mod.author,
                                         sub = everyone and 'Game mod' or 'Not every player has it',
                                         enabled = canEditSim and (everyone or on), problem = not everyone })
                end
            end
        end
    end
    if not isHost then
        local info = C.Up('gameInfo')
        local mods = info and info.GameMods
        if type(mods) == 'table' then
            for k, v in mods do
                local uid = (type(v) == 'table' and v.uid) or k
                local name = ModName(uid)
                table.insert(game, { uid = uid, name = name, on = true, sub = "The host's choice", enabled = false })
            end
        end
    end
    SortMods(game)
    SortMods(ui)
    return { game = game, ui = ui }
end

local function ApplyMods(active)
    local Mods = import('/lua/mods.lua')
    local all = Mods.AllMods()
    if C.IsHost() then
        local sim, uiSet = {}, {}
        for uid in active do
            if all[uid] then
                if all[uid].ui_only then uiSet[uid] = true else sim[uid] = true end
            end
        end
        local changed = rawget(C.lobby, 'OnModsChanged')
        if type(changed) == 'function' then changed(sim, uiSet) end
    else
        Mods.SetSelectedMods(active)
        C.LobbyCall('RefreshOptionDisplayData')
    end
end

-- turns `uid` on or off with FAF's rules: what it needs comes on, what conflicts goes off
-- (after asking), what needs it goes off
local function ToggleMod(uid, on, revert)
    local Mods = import('/lua/mods.lua')
    local all = Mods.AllMods()
    local active = {}
    for k in Mods.GetSelectedMods() do active[k] = true end
    if C.IsHost() then
        -- the host's sim mods are the lobby's
        for k in active do if all[k] and not all[k].ui_only then active[k] = nil end end
        for k in C.Up('selectedSimMods') or {} do active[k] = true end
    end
    if not on then
        local function Off(id)
            if not active[id] then return end
            active[id] = nil
            for other in active do
                local deps = Deps(other)
                if deps.requires and deps.requires[id] then Off(other) end
            end
        end
        Off(uid)
        ApplyMods(active)
        return
    end
    local deps = Deps(uid)
    if deps.missing then
        revert()
        return
    end
    local conflicting = {}
    if deps.conflicts then
        for other in deps.conflicts do
            if active[other] then table.insert(conflicting, other) end
        end
    end
    local function Enable()
        for i = 1, table.getn(conflicting) do active[conflicting[i]] = nil end
        active[uid] = true
        if deps.requires then
            for req in deps.requires do active[req] = true end
        end
        ApplyMods(active)
    end
    if table.getn(conflicting) > 0 then
        local names = {}
        for i = 1, table.getn(conflicting) do table.insert(names, (ModName(conflicting[i]))) end
        UIUtil.QuickDialog(C.Up('GUI'),
            LOC("<LOC uimod_0010>This mod conflicts with some of the other mods you have active. Shall we turn those mods off and this one on?")
                .. '\n\n' .. table.concat(names, '\n'),
            "<LOC _Yes>", function() Enable() end,
            "<LOC _No>", function() revert() end)
    else
        Enable()
    end
end

-- one scrolling column of rows: with a head (`title`) and FAF's two-line rows, or (`line`) one-line
-- rows and the groups' titles in the list (items { header = true, text })
local function ModColumn(parent, w, h, title, line)
    local col = Group(parent)
    LayoutHelpers.SetDimensions(col, w, h)
    local top = 0
    if title then
        local head = OptionRow(col)
        LayoutHelpers.SetWidth(head, w)
        LayoutHelpers.AtLeftTopIn(head, col, 0, 0)
        head.text:SetText(title)
        head.text:SetColor('ffffffff')
        LayoutHelpers.AtHorizontalCenterIn(head.text, head)
        LayoutHelpers.AtTopIn(head.text, head, 8)
        head.value:SetText('')
        top = ROW
    end

    local list = Group(col)
    LayoutHelpers.AtLeftTopIn(list, col, 0, top)
    LayoutHelpers.SetDimensions(list, w - 18, h - top)
    list.top = 0
    list.items = {}
    local rows
    if line then
        rows = RowGrid(list, w - 18, h - top, 1, LineModRow, LINE)
    else
        rows = RowGrid(list, w - 18, h - top, 1, ModRow, ROW)
    end
    list.rows = rows

    list.Render = function(self)
        for i, el in self.rows do
            local item = self.items[i + self.top]
            if item and item.header then
                el:Show()
                ModTitle(el, true)
                FitTitle(el.text, el, item.text)
            elseif item then
                el:Show()
                if el.isTitle then ModTitle(el, false) end
                -- showing the row showed its title line too
                if el.rule then el.rule:Hide() end
                el.text:SetText(item.name)
                el.text:SetColor(item.problem and 'ff767676' or UIUtil.fontColor)
                el.sub:SetText(item.sub)
                el.sub:SetColor(item.problem and 'f0a080' or '8f9397')
                el.check:SetCheck(item.on, true)
                if item.enabled then el.check:Enable() else el.check:Disable() end
                local uid = item.uid
                local check = el.check
                el.check.OnCheck = function(ctrl, checked)
                    local ok, err = pcall(ToggleMod, uid, checked, function()
                        if not IsDestroyed(check) then check:SetCheck(not checked, true) end
                    end)
                    if not ok then C.WarnOnce(err) end
                end
            else
                el:Hide()
            end
        end
    end
    list.GetScrollValues = function(self, axis)
        local size = table.getn(self.items)
        return 0, size, self.top, math.min(self.top + table.getn(self.rows), size)
    end
    list.ScrollLines = function(self, axis, delta) self:ScrollSetTop(axis, self.top + Floor(delta)) end
    list.ScrollPages = function(self, axis, delta) self:ScrollSetTop(axis, self.top + Floor(delta) * table.getn(self.rows)) end
    list.ScrollSetTop = function(self, axis, top)
        top = Floor(top)
        local size = table.getn(self.items)
        top = math.max(math.min(size - table.getn(self.rows), top), 0)
        if top == self.top then return end
        self.top = top
        self:Render()
    end
    list.IsScrollable = function(self, axis) return true end
    list.HandleEvent = function(self, event)
        if event.Type == 'WheelRotation' then
            self:ScrollLines(nil, event.WheelRotation > 0 and -1 or 1)
            return true
        end
        return false
    end
    UIUtil.CreateLobbyVertScrollbar(list, 2)
    col.list = list
    return col
end

-- the Mods tab: game mods and UI mods side by side, or (one-column and FAF-size views) one list
-- with both
local function BuildMods(gui, g)
    local view = Group(gui.optionsPanel)
    LayoutHelpers.AtLeftTopIn(view, gui.optionsPanel, 1, 1)
    local w = g.rw - 2
    local h = g.ph - 64 - g.optTop - 2
    LayoutHelpers.SetDimensions(view, w, h)
    if L.oneCol or L.small then
        view.all = ModColumn(view, w, h, nil, L.oneCol)
        LayoutHelpers.AtLeftTopIn(view.all, view, 0, 0)
        view.lists = { view.all.list }
    else
        local gap = 14
        local colW = Floor((w - gap) / 2)
        view.game = ModColumn(view, colW, h, GameModsTitle())
        LayoutHelpers.AtLeftTopIn(view.game, view, 0, 0)
        view.ui = ModColumn(view, colW, h, UI_MODS)
        LayoutHelpers.AtLeftTopIn(view.ui, view, colW + gap, 0)
        view.lists = { view.game.list, view.ui.list }
    end
    view.OnHide = function(self, hidden)
        if not hidden and L and L.tab ~= 'mods' then return true end
    end
    view:Hide()
    L.modsView = view
end

local function RefreshMods()
    local view = L and L.modsView
    if not view or IsDestroyed(view) or view:IsHidden() then return end
    local data = ModData()
    local needle = SearchText('mods')
    if needle ~= '' then
        for _, key in { 'game', 'ui' } do
            local out = {}
            for _, item in data[key] do
                if Matches(item.name .. ' ' .. tostring(item.author or ''), needle) then table.insert(out, item) end
            end
            data[key] = out
        end
    end
    if view.all then
        -- both groups under their titles; while searching, a group without a match goes
        local items = {}
        for _, part in { { GameModsTitle(), data.game }, { UI_MODS, data.ui } } do
            if needle == '' or table.getn(part[2]) > 0 then
                table.insert(items, { header = true, text = part[1] })
                for _, item in part[2] do table.insert(items, item) end
            end
        end
        view.all.list.items = items
    else
        view.game.list.items = data.game
        view.ui.list.items = data.ui
    end
    for _, col in view.lists do
        col.top = math.max(0, math.min(col.top, table.getn(col.items) - table.getn(col.rows)))
        col:Render()
    end
end

----------------------------------------------------------------------------
-- Tabs right of the map
----------------------------------------------------------------------------

local function TabTextures(on)
    local p = '/BUTTON/medium/'
    if on then
        return UIUtil.SkinnableFile(p .. '_btn_down.dds'), UIUtil.SkinnableFile(p .. '_btn_down.dds'),
               UIUtil.SkinnableFile(p .. '_btn_down.dds'), UIUtil.SkinnableFile(p .. '_btn_dis.dds')
    end
    return UIUtil.SkinnableFile(p .. '_btn_up.dds'), UIUtil.SkinnableFile(p .. '_btn_down.dds'),
           UIUtil.SkinnableFile(p .. '_btn_over.dds'), UIUtil.SkinnableFile(p .. '_btn_dis.dds')
end

SelectTab = function(name)
    local gui = C.Up('GUI')
    if not L or not L.wide or L.gui ~= gui then return end
    L.tab = name
    for key, btn in L.tabs do
        local on = (key == name)
        btn:SetNewTextures(TabTextures(on))
        btn:ApplyTextures()
        if btn.label then btn.label:SetColor(on and 'ffffffff' or UIUtil.fontColor) end
    end
    local options = name == 'options'
    if gui.OptionContainer then
        if options then
            gui.OptionContainer:Show()
            -- showing the list shows every row, the empty ones too: FAF's redraw hides those
            gui.OptionContainer:CalcVisible()
        else
            gui.OptionContainer:Hide()
        end
    end
    if L.hideDefault then
        if options then L.hideDefault:Show() else L.hideDefault:Hide() end
    end
    if L.modManager then
        if options then L.modManager:Hide() else L.modManager:Show() end
    end
    if L.searchInput then
        -- each tab keeps its own search
        local raw = L.searchRaw[name] or ''
        L.searchHint:SetText(options and 'Search options' or 'Search mods')
        if raw ~= '' then L.searchHint:Hide() else L.searchHint:Show() end
        L.searchInput:SetText(raw)
    end
    if L.modsView then
        if options then
            L.modsView:Hide()
        else
            L.modsView:Show()
            RefreshMods()
        end
    end
end


local function Tabs(gui, g)
    -- one above the other right of the map, the last one's art ending level with the map's
    -- bottom; the art starts 20 px into a button: its left edge in line with the numbers
    local x0 = g.infoX - 20
    local yLast = 88 + g.map - 38
    L.tabs = {}
    local defs = { { 'options', 'Game Options' }, { 'mods', 'Mods' }, { 'units', 'Unit Restrictions' } }
    for i = 1, table.getn(defs) do
        local key, label = defs[i][1], defs[i][2]
        local btn = UIUtil.CreateButtonWithDropshadow(gui.panel, '/BUTTON/medium/', label)
        LayoutHelpers.SetWidth(btn, 150)
        Place(btn, x0, yLast - 42 * (table.getn(defs) - i))
        if key == 'units' then
            btn.OnClick = function(self, modifiers)
                local ok, err = pcall(OpenUnitManager)
                if not ok then C.WarnOnce(err) end
            end
            Tooltip.AddButtonTooltip(btn, C.IsHost() and 'lob_RestrictedUnits' or 'lob_RestrictedUnitsClient')
        else
            L.tabs[key] = btn
            btn.OnClick = function(self, modifiers)
                local ok, err = pcall(SelectTab, key)
                if not ok then C.WarnOnce(err) end
            end
        end
    end
    -- FAF's "Hide default options" (above the options in FAF) next to the search box; it only
    -- belongs to the Game Options tab
    local cb = C.captured.hideDefault
    if cb and not IsDestroyed(cb) then
        L.hideDefault = cb
        Place(cb, g.mapX, g.searchY + 2)
    end
end

-- FAF's mod manager window (icons, descriptions, its own search and filters), as FAF opens it:
-- the host's from the map window, a player's from the Mod Manager button
local function OpenModManager()
    local gui = C.Up('GUI')
    local manager = import('/lua/ui/lobby/modsmanager.lua')
    if C.IsHost() then
        if not CanEdit() then return end
        manager.CreateDialog(gui, true, C.Up('availableMods'), rawget(C.lobby, 'OnModsChanged'))
    else
        manager.CreateDialog(gui, false, nil, function(simMods, uiMods)
            local SetUtils = import('/lua/system/setutils.lua')
            import('/lua/mods.lua').SetSelectedMods(SetUtils.Union(simMods, uiMods))
            C.LobbyCall('RefreshOptionDisplayData')
            if gui.chatEdit then gui.chatEdit:AcquireFocus() end
        end)
    end
end

local function ModManagerButton(gui, g)
    local group = Group(gui.panel)
    Place(group, g.mapX, g.searchY - 2)
    LayoutHelpers.SetDimensions(group, 200, 28)
    group:DisableHitTest()
    local btn = UIUtil.CreateButtonWithDropshadow(group, '/BUTTON/zoom/', '')
    LayoutHelpers.SetDimensions(btn, 26, 26)
    LayoutHelpers.AtLeftIn(btn, group, 0)
    LayoutHelpers.AtVerticalCenterIn(btn, group)
    local label = UIUtil.CreateText(group, 'Mod Manager', 11, 'Arial', true)
    LayoutHelpers.AnchorToRight(label, btn, 4)
    LayoutHelpers.AtVerticalCenterIn(label, group)
    local function Open()
        local ok, err = pcall(OpenModManager)
        if not ok then C.WarnOnce(err) end
    end
    btn.OnClick = function(self, modifiers) Open() end
    label.HandleEvent = function(self, event)
        if event.Type == 'ButtonPress' then Open() return true end
        return false
    end
    Tooltip.AddButtonTooltip(btn, { text = 'Mod Manager', body = "FAF's mod manager: every mod with its icon and description, with search and filters." })
    group.OnHide = function(self, hidden)
        if not hidden and L and L.tab ~= 'mods' then return true end
    end
    group:Hide()
    L.modManager = group
end

-- one search box for both tabs (each keeps its own text), in the look of FAF's mod manager search
local function SearchBar(gui, g)
    local x = g.mapX + 160
    local bar = Bitmap(gui.panel)
    bar:SetSolidColor('FF292828')
    Place(bar, x, g.searchY)
    LayoutHelpers.SetDimensions(bar, g.pw - 13 - TOGGLE_W - 6 - x, 24)
    local icon = Bitmap(bar, '/textures/ui/common/mods/mod_search.dds')
    LayoutHelpers.SetDimensions(icon, 16, 16)
    LayoutHelpers.AtLeftIn(icon, bar, 5)
    LayoutHelpers.AtVerticalCenterIn(icon, bar)
    icon:DisableHitTest()
    local hint = UIUtil.CreateText(bar, 'Search options', 13, UIUtil.bodyFont)
    hint:SetColor('FF727171')
    hint:DisableHitTest()
    LayoutHelpers.AnchorToRight(hint, icon, 6)
    LayoutHelpers.AtVerticalCenterIn(hint, bar)
    local Edit = import('/lua/maui/edit.lua').Edit
    local input = Edit(bar)
    input:SetForegroundColor('FFF1ECEC')
    input:SetBackgroundColor('00000000')
    input:SetHighlightForegroundColor(UIUtil.highlightColor)
    input:SetHighlightBackgroundColor('880085EF')
    LayoutHelpers.AnchorToRight(input, icon, 5)
    LayoutHelpers.AtRightIn(input, bar, 24)
    LayoutHelpers.AtTopIn(input, bar, 3)
    LayoutHelpers.AtBottomIn(input, bar, 2)
    input:SetFont(UIUtil.bodyFont, 14)
    input:SetMaxChars(30)
    local clear = UIUtil.CreateText(bar, 'X', 14, 'Arial Bold')
    clear:SetColor('FF8A8A8A')
    LayoutHelpers.AtRightIn(clear, bar, 7)
    LayoutHelpers.AtVerticalCenterIn(clear, bar, 1)
    L.search = { options = '', mods = '' }
    L.searchRaw = { options = '', mods = '' }
    L.searchInput = input
    L.searchHint = hint

    -- FAF keeps the keyboard on the chat (it takes it back whenever something else is clicked);
    -- while the search box is in use, it may keep it
    local chat = gui.chatEdit
    if chat and not chat.NuggetsSearchHook then
        chat.NuggetsSearchHook = true
        local lose = chat.OnLoseKeyboardFocus
        chat.OnLoseKeyboardFocus = function(self)
            if L and L.searching then return end
            if lose then return lose(self) end
        end
    end
    local function Done()
        L.searching = false
        if chat and not IsDestroyed(chat) then chat:AcquireFocus() end
    end
    -- a click anywhere on the box puts the keyboard in it
    local catcher = Bitmap(bar)
    catcher:SetSolidColor('00000000')
    LayoutHelpers.FillParent(catcher, bar)
    catcher.Depth:Set(function() return input.Depth() + 1 end)
    catcher.HandleEvent = function(self, event)
        if event.Type == 'ButtonPress' then
            L.searching = true
            input:AcquireFocus()
            return true
        end
        return false
    end
    clear.Depth:Set(function() return catcher.Depth() + 1 end)
    clear.HandleEvent = function(self, event)
        if event.Type == 'MouseEnter' then
            self:SetColor('FFC9C7C7')
        elseif event.Type == 'MouseExit' then
            self:SetColor('FF8A8A8A')
        elseif event.Type == 'ButtonPress' or event.Type == 'ButtonDClick' then
            input:SetText('')
            L.applySearch('')
            Done()
        end
        return true
    end
    input.OnLoseKeyboardFocus = function(self)
        if L and L.searching then Done() end
    end
    input.OnEnterPressed = function(self, text)
        local keep = text
        Done()
        -- the text stays (FA may clear an edit on Enter)
        ForkThread(function()
            WaitSeconds(0)
            if not IsDestroyed(input) and input:GetText() ~= keep then input:SetText(keep) end
        end)
        return true
    end
    input.OnEscPressed = function(self, text)
        Done()
        return true
    end
    -- the current tab's list, filtered by `raw`
    local function Apply(raw)
        local tab = L.tab or 'options'
        raw = tostring(raw or '')
        if raw ~= '' then hint:Hide() else hint:Show() end
        L.searchRaw[tab] = raw
        local needle = string.lower(string.gsub(raw, '^%s+', ''))
        needle = string.gsub(needle, '%s+$', '')
        if needle == L.search[tab] then return end
        L.search[tab] = needle
        if tab == 'options' then
            local container = gui.OptionContainer
            if container then
                container.top = 0
                container:CalcVisible()
            end
        else
            for _, col in L.modsView.lists do col.top = 0 end
            RefreshMods()
        end
    end
    L.applySearch = function(raw)
        local ok, err = pcall(Apply, raw)
        if not ok then C.WarnOnce(err) end
    end
    input.OnTextChanged = function(self, newText, oldText)
        L.applySearch(newText)
    end
end

-- The view toggle right of the search box: two columns (FAF's rows) or one column (one-line
-- rows), for the options and the Mods tab. The choice is kept for the next lobby.
local function DrawToggle()
    for _, btn in L.viewButtons or {} do
        local on = btn.view == L.viewMode
        local bg = 'ff292828'
        if on then bg = 'ff4a4a4a' elseif btn.over then bg = 'ff383838' end
        btn:SetSolidColor(bg)
        for _, bar in btn.bars do bar:SetSolidColor(on and 'fff1ecec' or 'ff8a8a8a') end
    end
end

local function UseView(view)
    L.viewMode = view
    L.oneCol = view == 'one'
    L.small = view == 'small'
end

-- the view the player picked last ('two' unless they picked another; older builds kept only
-- whether it was one column)
local function SavedView()
    local view, one
    pcall(function()
        local prefs = import('/lua/user/prefs.lua')
        view = prefs.GetFromCurrentProfile(PREF_VIEW)
        one = prefs.GetFromCurrentProfile(PREF_ONE_COLUMN)
    end)
    for _, v in VIEWS do
        if view == v then return v end
    end
    if one == true then return 'one' end
    return 'two'
end

local function SetView(view)
    if not L or not L.wide or L.viewMode == view then return end
    UseView(view)
    local ok, err = pcall(function()
        local prefs = import('/lua/user/prefs.lua')
        prefs.SetToCurrentProfile(PREF_VIEW, view)
        prefs.SetToCurrentProfile(PREF_ONE_COLUMN, view == 'one')
        SavePreferences()
    end)
    if not ok then C.WarnOnce(err) end
    -- an open editor sits on a row that goes
    local combo = L.editor
    L.editor = nil
    if combo and not IsDestroyed(combo) then combo:Destroy() end
    Tooltip.DestroyMouseoverDisplay()
    local gui = C.Up('GUI')
    ViewGeometry(L.g)
    Bottom(gui, L.g)
    OptionGrid(gui, L.g)
    if L.modsView and not IsDestroyed(L.modsView) then L.modsView:Destroy() end
    BuildMods(gui, L.g)
    SelectTab(L.tab or 'options')
    DrawToggle()
end

local TOGGLE_TIPS = {
    two = { text = 'Two columns', body = 'Options in two columns, each name above its value. Game mods and UI mods side by side.' },
    one = { text = 'One column', body = 'Options in one column, each name and value on one line. Game mods and UI mods in one list.' },
    small = { text = 'FAF size', body = 'Options in a narrow list at the right (FAF\'s, a little wider), each name above its value. Chat and observers wider.' },
}

-- the buttons' pictures: two stacks of short lines; long lines; a block (the chat) and a short
-- stack at the right
local TOGGLE_BARS = {
    two = { { 5, 7 }, { 14, 7 } },
    one = { { 5, 16 } },
    small = { { 15, 6 } },
}

local function ViewToggle(gui, g)
    L.viewButtons = {}
    local x0 = g.pw - 13 - TOGGLE_W
    for i, view in VIEWS do
        local btn = Bitmap(gui.panel)
        btn:SetSolidColor('ff292828')
        Place(btn, x0 + (i - 1) * 26, g.searchY)
        LayoutHelpers.SetDimensions(btn, 26, 24)
        btn.view = view
        btn.bars = {}
        for k = 0, 2 do
            for _, span in TOGGLE_BARS[view] do
                local bar = Bitmap(btn)
                LayoutHelpers.SetDimensions(bar, span[2], 2)
                LayoutHelpers.AtLeftTopIn(bar, btn, span[1], 7 + k * 4)
                bar:DisableHitTest()
                table.insert(btn.bars, bar)
            end
        end
        if view == 'small' then
            local block = Bitmap(btn)
            LayoutHelpers.SetDimensions(block, 7, 10)
            LayoutHelpers.AtLeftTopIn(block, btn, 5, 7)
            block:DisableHitTest()
            table.insert(btn.bars, block)
        end
        local tip = TOGGLE_TIPS[view]
        btn.HandleEvent = function(self, event)
            if event.Type == 'MouseEnter' then
                self.over = true
                Tooltip.CreateMouseoverDisplay(self, tip, nil, true)
                DrawToggle()
            elseif event.Type == 'MouseExit' then
                self.over = false
                Tooltip.DestroyMouseoverDisplay()
                DrawToggle()
            elseif event.Type == 'ButtonPress' and event.Modifiers and event.Modifiers.Left then
                local ok, err = pcall(SetView, self.view)
                if not ok then C.WarnOnce(err) end
                return true
            end
            return false
        end
        table.insert(L.viewButtons, btn)
    end
    DrawToggle()
end

-- The grid in rows: a group's title across both columns, then the group's options in pairs
-- (left, right) up to the next title, so everything under a title belongs to it. FAF's mods and
-- unit restriction lines share the first row. The one-column and FAF-size views: an option a row.
local function GridRows(data)
    local rows, pending = {}, nil
    for i = 1, table.getn(data) do
        local item = data[i]
        if type(item) == 'table' then
            if L.oneCol or L.small then
                if item.header then
                    table.insert(rows, { title = item })
                else
                    table.insert(rows, { left = item })
                end
            elseif item.header then
                if pending then table.insert(rows, { left = pending }) end
                pending = nil
                table.insert(rows, { title = item })
            elseif pending then
                table.insert(rows, { left = pending, right = item })
                pending = nil
            else
                pending = item
            end
        end
    end
    if pending then table.insert(rows, { left = pending }) end
    return rows
end

local function MaxTop(rows) return math.max(0, table.getn(rows) - L.gridRows) end

-- the cells' items (FAF fills the cells) and the titles, for the grid rows from `top` on; a title
-- in the last row with its options all below it waits for the next scroll step
local function PlaceRows(rows, top)
    local n = L.gridRows
    local view, titles = {}, {}
    for r = 1, n do
        local row = rows[top + r]
        if row and row.title then
            if r < n or rows[top + r + 1] == nil then titles[r] = row.title end
        elseif row then
            view[r] = row.left
            view[n + r] = row.right
        end
    end
    return view, titles
end

-- FAF's redraw on the grid: FAF fills cell i with list[i + top], so it is handed the placed
-- cells (from the top) for the call
local function ShowGrid(gui, container, orig)
    local rows = GridRows(ShownList() or {})
    local top = math.max(0, math.min(container.top or 0, MaxTop(rows)))
    container.top = top
    local view, titles = PlaceRows(rows, top)
    local full, nonDefault = C.Up('formattedOptions'), C.Up('nonDefaultFormattedOptions')
    if not C.SetUp('formattedOptions', view) or not C.SetUp('nonDefaultFormattedOptions', view) then
        C.SetUp('formattedOptions', full)
        return false
    end
    L.view = view
    L.titleRows = titles
    gui.OptionDisplay = L.cells
    container.top = 0
    local ok, err = pcall(orig, container)
    container.top = top
    C.SetUp('formattedOptions', full)
    C.SetUp('nonDefaultFormattedOptions', nonDefault)
    if not ok then error(err, 0) end
    return true
end

-- the grid's titles; in FAF's own list (the narrow layout) a title row gets FAF's title look.
-- FAF's mods line says "Check Mod Manager", here it opens the Mods tab.
local function StyleRows(gui)
    for i, el in gui.OptionDisplay do
        local item = RowItem(i)
        if item and item.header then
            el.value:SetText('')
            -- (FAF's narrow list: a long mod name gets smaller or cut)
            FitTitle(el.text, el, (string.gsub(LOC(item.text), '%%%%', '%%')))
            el.text:SetColor(UIUtil.fontOverColor)
            LayoutHelpers.AtHorizontalCenterIn(el.text, el)
            LayoutHelpers.AtTopIn(el.text, el, 11)
            el.bg:SetSolidColor('00000000')
            el.bg2:Hide()
            el.nlHeader = true
        else
            if el.nlHeader then
                -- back to a plain row (FAF's redraw sets neither the font nor, for the mods
                -- line, the text's height)
                el.nlHeader = false
                el.text:SetFont('Arial', 14)
                LayoutHelpers.AtTopIn(el.text, el, 0)
                el.bg:SetSolidColor('ff333333')
                el.bg2:SetSolidColor('ff000000')
            end
            if item and item.mod and item.tooltip ~= 'Lobby_BuildRestrict_Option' and L.wide and C.IsOn() then
                el.value:SetText('Show the mods')
            end
            if el.oneLine then LineText(el) end
        end
    end
    if L.wide and L.titles then
        for r, t in L.titles do
            local header = L.view and L.titleRows and L.titleRows[r]
            if header then
                -- the list's text is for FAF's LOCF: a doubled % is one
                FitTitle(t.text, t, (string.gsub(LOC(header.text), '%%%%', '%%')))
                t:Show()
            else
                t:Hide()
            end
        end
    end
end

local function HookCalcVisible(gui)
    local container = gui.OptionContainer
    if not container or container.NuggetsHooked then return end
    local orig = container.CalcVisible
    if type(orig) ~= 'function' then return end
    container.NuggetsHooked = true
    local function Grid()
        return L and L.gui == gui and L.wide and L.cells and not L.gridBroken
    end
    -- the options stay hidden on the Mods tab when the whole lobby is shown again
    local onHide = container.OnHide
    container.OnHide = function(self, hidden)
        if not hidden and L and L.gui == gui and L.wide and L.tab == 'mods' then return true end
        if onHide then return onHide(self, hidden) end
    end
    local origValues = container.GetScrollValues
    if type(origValues) == 'function' then
        container.GetScrollValues = function(self, axis)
            if not Grid() then return WithFilter(origValues, self, axis) end
            local rows = GridRows(ShownList() or {})
            local top = self.top or 0
            return 0, table.getn(rows), top, math.min(top + L.gridRows, table.getn(rows))
        end
    end
    local origTop = container.ScrollSetTop
    if type(origTop) == 'function' then
        container.ScrollSetTop = function(self, axis, top)
            if not Grid() then return WithFilter(origTop, self, axis, top) end
            local rows = GridRows(ShownList() or {})
            top = math.max(0, math.min(MaxTop(rows), math.floor(top)))
            if top == self.top then return end
            self.top = top
            self:CalcVisible()
        end
    end
    container.CalcVisible = function(self)
        local shown = false
        if Grid() then
            local ok, res = pcall(ShowGrid, gui, self, orig)
            if not ok then C.WarnOnce(res) end
            shown = ok and res
            if not shown then
                -- FAF's lists were not found: FAF's own redraw, cell by cell in order
                L.gridBroken = true
                L.view = nil
            end
        end
        if not shown then
            if L and L.gui == gui then L.view = nil end
            WithFilter(orig, self)
        end
        if L and L.gui == gui then
            local ok, err = pcall(StyleRows, gui)
            if not ok then C.WarnOnce(err) end
        end
        -- FAF's redraw shows the backgrounds of the rows it fills; on the Mods tab the list is
        -- hidden, and in the engine a control shown inside a hidden one is drawn all the same
        if L and L.gui == gui and L.wide and L.tab ~= 'options' then
            for _, el in gui.OptionDisplay do el:Hide() end
            for _, t in L.titles or {} do t:Hide() end
        end
    end
end

----------------------------------------------------------------------------
-- Entry points (from lobby.lua)
----------------------------------------------------------------------------

function Init(context)
    C = context
end

--- After FAF's CreateUI, with the mod on. `wide` false: only the clickable option rows.
function Apply(gui)
    L = { gui = gui, wide = false, tabs = {}, band = {}, viewMode = 'two', oneCol = false, small = false }
    local g = Geometry(gui)
    if not g then
        for i, el in gui.OptionDisplay or {} do
            if el.bg and el.bg2 and not el.hitLabel then AddClickers(el, i) end
        end
        -- the group titles in FAF's list
        HookCalcVisible(gui)
        WheelCatcher(gui)
        if gui.OptionContainer then gui.OptionContainer:CalcVisible() end
        LOG('[NuggetsLobby] the screen is too narrow for the wider lobby; FAF\'s layout stays')
        return
    end
    L.g = g
    L.wide = true
    UseView(SavedView())
    ViewGeometry(g)
    HookCalcVisible(gui)
    WheelCatcher(gui)
    Band(gui, g)
    Slots(gui, g)
    MapAndBar(gui, g)
    MapDetails(gui, g)
    OptionGrid(gui, g)
    BuildMods(gui, g)
    Tabs(gui, g)
    ModManagerButton(gui, g)
    SearchBar(gui, g)
    ViewToggle(gui, g)
    SelectTab('options')
    Refresh()
    LOG(string.format('[NuggetsLobby] wider lobby: %dx%d lobby pixels, panel %dx%d, map %d', Floor(g.sw), Floor(g.sh), g.pw, g.ph, g.map))
end

--- After the lobby refreshes its options (map or mods changed)
function Refresh()
    if not L or L.gui ~= C.Up('GUI') or not L.wide then return end
    RefreshDetails()
    RefreshMods()
end

function IsWide()
    return L ~= nil and L.wide and L.gui == C.Up('GUI')
end
