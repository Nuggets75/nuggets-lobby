-- Nuggets Lobby: the host's map window (the Change Map button).
--
-- FAF's map window reads a map's whole save file three times for every map it shows (map info,
-- preview markers, start positions), also for every letter typed in its name filter, and checks
-- every map against every other one for old versions on each redraw. This window:
--   * reads the list of maps once per game start, a few maps per frame in the background (from
--     the moment the host's lobby opens), and only new maps after that; FAF's own list is used
--     when FAF's window read it already, and FAF's window gets this one's when it has none
--   * shows a map's preview image right away and reads its save file once, after a short pause
--     on the map, for the resource points and start positions; kept for the rest of the session
--   * search as you type, player count and size filters, older versions of a map hidden
--   * Select (Enter, double click), Random, and FAF's own window (every option, its filters)
-- Choosing a map does what FAF's window does: the old map's own options go, then
-- SetGameOptions{ ScenarioFile }.

local UIUtil = import('/lua/ui/uiutil.lua')
local LayoutHelpers = import('/lua/maui/layouthelpers.lua')
local Group = import('/lua/maui/group.lua').Group
local Bitmap = import('/lua/maui/bitmap.lua').Bitmap
local Tooltip = import('/lua/ui/game/tooltip.lua')

local C = nil   -- the lobby glue's context (lobby.lua Setup)
local W = nil   -- the open window, nil when closed

local WIDTH, HEIGHT = 1000, 640
local ROWS, ROW_H = 17, 24
local LIST_X, LIST_Y, LIST_W = 20, 174, 562
local PREVIEW = 320
local PREVIEW_X, PREVIEW_Y = 640, 54
local STEP = 10                      -- maps read per frame while the list is read

local PLAYERS = { { 'All', 0 }, { '2', 2 }, { '3', 3 }, { '4', 4 }, { '5', 5 }, { '6', 6 }, { '7', 7 }, { '8', 8 }, { '9+', 9 } }
local SIZES = { { 'All', 0 }, { '5 km', 256 }, { '10 km', 512 }, { '20 km', 1024 }, { '40 km', 2048 }, { '81 km', 4096 } }

local SEL_COLOR = 'ff2d4a63'
local CURRENT_COLOR = 'ffffd36a'
local TAG_COLOR = 'ff8fc4ff'
local HOVER_COLOR = 'ff262f38'
local CHIP_COLOR = 'ff262626'
local CHIP_HOVER = 'ff363636'

local function Callable(f)
    local t = type(f)
    return t == 'function' or t == 'cfunction'
end

local function MapUtil() return import('/lua/ui/maputil.lua') end

local function UpvalueOf(fn, name)
    if type(fn) ~= 'function' then return nil, nil end
    local dbg = rawget(_G, 'debug')
    local info = dbg.getinfo(fn)
    for i = 1, (info and info.nups) or 0 do
        local n, v = dbg.getupvalue(fn, i)
        if n == name then return v, i end
    end
    return nil, nil
end

----------------------------------------------------------------------------
-- The list of maps, kept for the whole front end (in the mod's registry)
----------------------------------------------------------------------------

local function Cache()
    local reg = C.registry
    if type(reg.maps) ~= 'table' then
        reg.maps = { list = {}, byFile = {}, version = 0, sorted = true, scanning = false, done = false,
                     saves = {}, newest = nil }
    end
    return reg.maps
end

local function Name(scen) return tostring(scen.name or scen.file or '?') end

local function Armies(scen)
    local conf = scen.Configurations and scen.Configurations.standard
    local teams = conf and conf.teams
    if type(teams) ~= 'table' then return {} end
    for _, team in teams do
        if type(team) == 'table' and team.name == 'FFA' and type(team.armies) == 'table' then return team.armies end
    end
    local first = teams[1]
    return (type(first) == 'table' and type(first.armies) == 'table') and first.armies or {}
end

local function PlayerCount(scen) return table.getn(Armies(scen)) end

-- what FAF's map window lists: skirmish maps with start positions
local function Playable(scen)
    if type(scen) ~= 'table' or scen.type ~= 'skirmish' then return false end
    local ok, playable = pcall(MapUtil().IsScenarioPlayable, scen)
    return ok and playable and true or false
end

local function Add(cache, scen)
    table.insert(cache.list, scen)
    cache.version = cache.version + 1
    cache.sorted = false
    cache.newest = nil
end

-- reads maps first to last into the cache (each one once)
local function LoadSome(cache, files, first, last)
    local MU = MapUtil()
    for i = first, last do
        local file = files[i]
        local key = string.lower(file)
        if cache.byFile[key] == nil then
            cache.byFile[key] = false
            local ok, scen = pcall(MU.LoadScenario, file)
            if ok and Playable(scen) then
                cache.byFile[key] = scen
                Add(cache, scen)
            end
        end
    end
end

-- the scenario files of the maps folder and of the mods (as FAF's EnumerateSkirmishScenarios)
local function MapFiles()
    local files = {}
    for _, f in DiskFindFiles('/maps', '*_scenario.lua') do table.insert(files, f) end
    local ok, mods = pcall(function() return import('/lua/mods.lua').AllSelectableMods() end)
    if ok and type(mods) == 'table' then
        for _, mod in mods do
            if type(mod) == 'table' and type(mod.location) == 'string' then
                local okF, list = pcall(DiskFindFiles, mod.location .. '/maps', '*_scenario.lua')
                if okF and type(list) == 'table' then
                    for _, f in list do table.insert(files, f) end
                end
            end
        end
    end
    return files
end

-- FAF's map window keeps its list in a local of mapselect.lua once it has read the maps
local function FafScenarios()
    local ms = rawget(rawget(_G, '__modules'), '/lua/ui/dialogs/mapselect.lua')
    if type(ms) ~= 'table' then return nil, nil, nil end
    local fn = rawget(ms, 'LoadScenarios')
    local list, index = UpvalueOf(fn, 'scenarios')
    return list, fn, index
end

-- by name as FAF sorts its list (upper case), the newest version of a map first
local function Sort(cache)
    if cache.sorted then return end
    local keys = {}
    for _, scen in cache.list do
        keys[scen] = { string.upper(Name(scen)), tonumber(scen.map_version) or 0, string.lower(tostring(scen.file)) }
    end
    table.sort(cache.list, function(a, b)
        local ka, kb = keys[a], keys[b]
        if ka[1] ~= kb[1] then return ka[1] < kb[1] end
        if ka[2] ~= kb[2] then return ka[2] > kb[2] end
        return ka[3] < kb[3]
    end)
    cache.sorted = true
end

-- FAF's map window has not read the maps yet: it gets this list (a copy, in its order)
local function ShareWithFaf(cache)
    local list, fn, index = FafScenarios()
    if list ~= nil or not index then return end
    Sort(cache)
    local copy = {}
    for i = 1, table.getn(cache.list) do copy[i] = cache.list[i] end
    cache.fafCopy = copy    -- kept in a table as well (see lobby.lua SetUp)
    rawget(_G, 'debug').setupvalue(fn, index, copy)
end

local Changed   -- the open window redraws its list (below)

-- reads the maps not read yet, a few per frame
local function Scan()
    local cache = Cache()
    if cache.scanning then return end
    cache.scanning = true
    -- FAF's window read them already: those are taken as they are
    local okF, faf = pcall(FafScenarios)
    if okF and type(faf) == 'table' then
        for _, scen in faf do
            if type(scen) == 'table' and scen.file then
                local key = string.lower(scen.file)
                if cache.byFile[key] == nil then
                    cache.byFile[key] = scen
                    Add(cache, scen)
                end
            end
        end
    end
    ForkThread(function()
        local ok, files = pcall(MapFiles)
        if not ok then
            C.WarnOnce('map list: ' .. tostring(files))
            files = {}
        end
        local n = table.getn(files)
        local i = 1
        local frames = 0
        while i <= n do
            local last = math.min(n, i + STEP - 1)
            local okL, err = pcall(LoadSome, cache, files, i, last)
            if not okL then C.WarnOnce('map list: ' .. tostring(err)) end
            i = last + 1
            -- an open window shows the maps read so far, redrawn every few frames
            frames = frames + 1
            if W and W.version ~= cache.version and (frames >= 8 or W.version < 0) then
                frames = 0
                Changed()
            end
            WaitSeconds(0)
        end
        cache.scanning = false
        cache.done = true
        local okS, errS = pcall(ShareWithFaf, cache)
        if not okS then C.WarnOnce(errS) end
        if W then Changed() end
    end)
end

-- the newest version of each map (by name); FAF never calls its own maps old
local function Newest(cache)
    if cache.newest then return cache.newest end
    local newest = {}
    for _, scen in cache.list do
        local v = tonumber(scen.map_version) or 0
        local name = Name(scen)
        if newest[name] == nil or v > newest[name] then newest[name] = v end
    end
    cache.newest = newest
    return newest
end

local function IsOfficial(scen)
    local ok, official = pcall(function() return import('/lua/ui/dialogs/mapselect.lua').CheckMapIsOfficial(scen) end)
    return ok and official
end

local function IsOld(scen)
    local newest = Newest(Cache())[Name(scen)]
    local v = tonumber(scen.map_version) or 0
    return newest ~= nil and v < newest and not IsOfficial(scen)
end

----------------------------------------------------------------------------
-- A map's save file: resource points, start positions, AI markers (read once)
----------------------------------------------------------------------------

local function ReadSave(scen)
    local cache = Cache()
    local file = scen.save
    if type(file) ~= 'string' then return nil end
    local key = string.lower(file)
    if cache.saves[key] then return cache.saves[key] end
    local info = { mass = {}, hydro = {}, starts = {}, ai = false }
    if DiskGetFileInfo(file) then
        local data = {}
        local ok = pcall(function()
            doscript('/lua/dataInit.lua', data)
            doscript(file, data)
        end)
        local chain = ok and data.Scenario and data.Scenario.MasterChain
        local markers = chain and chain['_MASTERCHAIN_'] and chain['_MASTERCHAIN_'].Markers
        if type(markers) == 'table' then
            for _, m in markers do
                if type(m) == 'table' and type(m.position) == 'table' then
                    if m.type == 'Mass' then
                        table.insert(info.mass, { m.position[1], m.position[3] })
                    elseif m.type == 'Hydrocarbon' then
                        table.insert(info.hydro, { m.position[1], m.position[3] })
                    end
                end
                if type(m) == 'table' and type(m.adjacentTo) == 'string' and string.find(m.adjacentTo, ' ', 1, true) then
                    info.ai = true
                end
            end
            local armies = Armies(scen)
            for i = 1, table.getn(armies) do
                local m = markers[armies[i]]
                if type(m) == 'table' and type(m.position) == 'table' then
                    info.starts[i] = { m.position[1], m.position[3] }
                end
            end
        end
    end
    cache.saves[key] = info
    return info
end

----------------------------------------------------------------------------
-- The window: filtering and the list
----------------------------------------------------------------------------

local function CurrentFile()
    local info = C.Up('gameInfo')
    local file = info and info.GameOptions and info.GameOptions.ScenarioFile
    return type(file) == 'string' and string.lower(file) or ''
end

----------------------------------------------------------------------------
-- A map's size. The map generator (Neroxis) makes its maps at a standard size and plays them on
-- a smaller area in the middle; its description says how big ("Map Size: 896").
----------------------------------------------------------------------------

local function RealSize(scen)
    local cache = Cache()
    cache.real = cache.real or setmetatable({}, { __mode = 'k' })
    local known = cache.real[scen]
    if known then return known[1], known[2], known[3] end
    local w, h, generated = nil, nil, false
    if type(scen.size) == 'table' then w, h = scen.size[1], scen.size[2] end
    local name = string.lower(tostring(scen.name or ''))
    if string.find(name, 'neroxis_map_generator', 1, true) and type(scen.description) == 'string' then
        local _, _, n = string.find(scen.description, 'Map Size:%s*(%d+)')
        n = tonumber(n)
        if n and n > 0 then w, h, generated = n, n, true end
    end
    cache.real[scen] = { w, h, generated }
    return w, h, generated
end

-- kilometres as FAF writes them (1024 = 20 km); a generated map's area exactly (896 = 17.5 km)
local function Km(units, generated)
    if not generated then return tostring(math.floor(units / 50)) end
    local text = string.format('%.2f', units * 5 / 256)
    text = string.gsub(text, '0+$', '')
    text = string.gsub(text, '%.$', '')
    return text
end

local function SizeKm(scen)
    local w, h, generated = RealSize(scen)
    if not w or not h then return nil, nil end
    return Km(w, generated), Km(h, generated)
end

--- A generated map's size line in FAF's words ("Map Size: 17.5km x 17.5km"); nil for other maps.
function SizeLine(scen)
    local w, h, generated = RealSize(scen)
    if not generated then return nil end
    local text = string.gsub(LOC('<LOC map_select_0000>Map Size: %dkm x %dkm'), '%%d', '%%s')
    return string.format(text, Km(w, true), Km(h, true))
end

-- the size class of the filter: the smallest of 5, 10, 20, 40, 81 km the map fits in
local function SizeClass(scen)
    local w = RealSize(scen)
    if not w then return nil end
    for i = 2, table.getn(SIZES) do
        if w <= SIZES[i][2] then return SIZES[i][2] end
    end
    return SIZES[table.getn(SIZES)][2]
end

local function Passes(scen, current)
    local isCurrent = string.lower(tostring(scen.file)) == current
    if W.search ~= '' then
        local hay = string.lower(Name(scen) .. ' ' .. tostring(scen.file))
        if not string.find(hay, W.search, 1, true) then return false end
    end
    if W.players ~= 0 then
        local n = PlayerCount(scen)
        if W.players == 9 then
            if n < 9 then return false end
        elseif n ~= W.players then
            return false
        end
    end
    if W.size ~= 0 and SizeClass(scen) ~= W.size then return false end
    if not W.showOld and not isCurrent and IsOld(scen) then return false end
    return true
end

local function SizeText(scen)
    local a, b = SizeKm(scen)
    if not a then return '' end
    if a == b then return a .. ' km' end
    return a .. 'x' .. b .. ' km'
end

-- cut at a whole character (names can be UTF-8)
local function Short(text, max)
    if string.len(text) <= max then return text end
    local cut = max - 3
    while cut > 1 do
        local b = string.byte(text, cut + 1)
        if not b or b < 128 or b >= 192 then break end
        cut = cut - 1
    end
    return string.sub(text, 1, cut) .. '...'
end

local function DrawRows()
    local current = CurrentFile()
    for r = 1, ROWS do
        local row = W.rows[r]
        local scen = W.list[W.top + r]
        row.scen = scen
        if scen then
            row.name:SetText(Short(Name(scen), 52))
            -- the map the lobby has now
            row.name:SetColor(string.lower(tostring(scen.file)) == current and CURRENT_COLOR or UIUtil.fontColor)
            row.players:SetText(tostring(PlayerCount(scen)))
            row.size:SetText(SizeText(scen))
            local opts = scen.options
            if type(opts) == 'table' and table.getn(opts) > 0 then row.tag:SetText('options') else row.tag:SetText('') end
            if scen == W.sel then
                row.bg:SetSolidColor(SEL_COLOR)
            elseif row.hover then
                row.bg:SetSolidColor(HOVER_COLOR)
            else
                row.bg:SetSolidColor('00000000')
            end
        else
            row.name:SetText('')
            row.players:SetText('')
            row.size:SetText('')
            row.tag:SetText('')
            row.bg:SetSolidColor('00000000')
        end
    end
end

local function CountText()
    local cache = Cache()
    local n = table.getn(W.list)
    local text = n == 1 and '1 map' or (n .. ' maps')
    if cache.scanning then text = text .. ', reading...' end
    W.count:SetText(text)
end

-- the list scrolled so that row `index` shows
local function ShowIndex(index)
    if not index then return end
    if index <= W.top then
        W.top = index - 1
    elseif index > W.top + ROWS then
        W.top = index - ROWS
    end
    local maxTop = math.max(0, table.getn(W.list) - ROWS)
    W.top = math.max(0, math.min(maxTop, W.top))
end

local SelectionChanged   -- below

local function IndexOf(scen)
    if not scen then return nil end
    for i = 1, table.getn(W.list) do
        if W.list[i] == scen then return i end
    end
    return nil
end

local function Refilter()
    local cache = Cache()
    Sort(cache)
    W.version = cache.version
    local current = CurrentFile()
    local list = {}
    for _, scen in cache.list do
        if Passes(scen, current) then table.insert(list, scen) end
    end
    W.list = list
    local old = W.sel
    local index = IndexOf(old)
    if not index then
        -- the current map when it is in the list, else the first one
        for i = 1, table.getn(list) do
            if string.lower(tostring(list[i].file)) == current then index = i end
        end
        if not index and list[1] then index = 1 end
    end
    W.sel = index and list[index] or nil
    local maxTop = math.max(0, table.getn(list) - ROWS)
    W.top = math.max(0, math.min(maxTop, W.top))
    ShowIndex(index)
    DrawRows()
    CountText()
    if W.sel ~= old then SelectionChanged() end
end

Changed = function()
    if not W then return end
    local ok, err = pcall(Refilter)
    if not ok then C.WarnOnce(err) end
end

local function Select(index)
    local scen = W.list[index]
    if not scen then return end
    W.sel = scen
    ShowIndex(index)
    DrawRows()
    SelectionChanged()
end

local function Move(delta)
    local index = IndexOf(W.sel) or 0
    local n = table.getn(W.list)
    if n == 0 then return end
    index = math.max(1, math.min(n, index + delta))
    Select(index)
end

local function Scroll(delta)
    local maxTop = math.max(0, table.getn(W.list) - ROWS)
    W.top = math.max(0, math.min(maxTop, W.top + delta))
    DrawRows()
end

----------------------------------------------------------------------------
-- The preview and the map's details
----------------------------------------------------------------------------

local function Icons(pool, texture, w, h)
    local list = W.icons[pool]
    if not list then
        list = { used = 0 }
        W.icons[pool] = list
    end
    list.used = list.used + 1
    local icon = list[list.used]
    if not icon then
        icon = Bitmap(W.preview, texture)
        LayoutHelpers.SetDimensions(icon, w, h)
        icon:DisableHitTest()
        icon.Depth:Set(function() return W.preview.Depth() + 2 end)
        list[list.used] = icon
    end
    icon:Show()
    return icon
end

local function ClearMarkers()
    for _, list in W.icons do
        for i = 1, table.getn(list) do list[i]:Hide() end
        list.used = 0
    end
    for i = 1, table.getn(W.startLabels) do W.startLabels[i]:Hide() end
end

-- map position (x, z) to the preview (FAF centres a map that is not square)
local function Spot(scen, x, z, half)
    local w, h = scen.size[1], scen.size[2]
    local xo, yo, xf, yf = 0, 0, 1, 1
    if w > h then
        yf = h / w
        yo = PREVIEW * (1 - yf) / 2
    elseif h > w then
        xf = w / h
        xo = PREVIEW * (1 - xf) / 2
    end
    return xo + (x / w) * PREVIEW * xf - half, yo + (z / h) * PREVIEW * yf - half
end

local function DrawMarkers(scen, save)
    ClearMarkers()
    if type(scen.size) ~= 'table' or not scen.size[1] or not scen.size[2] then return end
    local massTex = UIUtil.SkinnableFile('/game/build-ui/icon-mass_bmp.dds')
    local hydroTex = UIUtil.SkinnableFile('/game/build-ui/icon-energy_bmp.dds')
    for _, p in save.mass do
        local icon = Icons('mass', massTex, 8, 8)
        local x, y = Spot(scen, p[1], p[2], 4)
        LayoutHelpers.AtLeftTopIn(icon, W.preview, x, y)
    end
    for _, p in save.hydro do
        local icon = Icons('hydro', hydroTex, 12, 12)
        local x, y = Spot(scen, p[1], p[2], 6)
        LayoutHelpers.AtLeftTopIn(icon, W.preview, x, y)
    end
    local acu = UIUtil.UIFile('/dialogs/mapselect02/commander_alpha.dds')
    for i, p in save.starts do
        local icon = Icons('start', acu, 8, 10)
        local x, y = Spot(scen, p[1], p[2], 4)
        LayoutHelpers.AtLeftTopIn(icon, W.preview, x, y)
        local label = W.startLabels[i]
        if not label then
            label = UIUtil.CreateText(W.preview, tostring(i), 10, 'Arial Bold', true)
            label:DisableHitTest()
            label.Depth:Set(function() return W.preview.Depth() + 3 end)
            W.startLabels[i] = label
        end
        label:Show()
        LayoutHelpers.CenteredAbove(label, icon, 1)
    end
end

local function SetLines(scen, save)
    local lines = W.lines
    if not scen then
        W.title:SetText(Cache().scanning and 'Reading maps...' or 'No map')
        for i = 1, table.getn(lines) do lines[i]:SetText('') end
        W.description:DeleteAllItems()
        return
    end
    W.title:SetText(Short(Name(scen), 40))
    local n = PlayerCount(scen)
    local parts = { n == 1 and '1 player' or (n .. ' players') }
    local a, b = SizeKm(scen)
    if a then table.insert(parts, a .. ' x ' .. b .. ' km') end
    if scen.map_version then table.insert(parts, 'version ' .. tostring(scen.map_version)) end
    lines[1]:SetText(table.concat(parts, ', '))
    if save then
        lines[2]:SetText(table.getn(save.mass) .. ' mass, ' .. table.getn(save.hydro) .. ' hydrocarbon, AI markers ' .. (save.ai and 'yes' or 'no'))
    else
        lines[2]:SetText('')
    end
    local opts = scen.options
    if type(opts) == 'table' and table.getn(opts) > 0 then
        local m = table.getn(opts)
        lines[3]:SetText('Own options (' .. m .. '): set them in the option list under Map Options')
    else
        lines[3]:SetText('')
    end
    if IsOld(scen) then
        lines[4]:SetText('Older version: version ' .. tostring(Newest(Cache())[Name(scen)]) .. ' is installed too')
    else
        lines[4]:SetText('')
    end
    W.description:DeleteAllItems()
    if scen.description then
        local okW, wrapped = pcall(function()
            return import('/lua/maui/text.lua').WrapText(LOC(scen.description), W.description.Width(),
                function(text) return W.description:GetStringAdvance(text) end)
        end)
        if okW and type(wrapped) == 'table' then
            for _, line in wrapped do W.description:AddItem(line) end
        end
    end
end

-- right away: the texts; after a moment on the map: the image; after a longer one: the save file
SelectionChanged = function()
    local scen = W.sel
    local token = (W.token or 0) + 1
    W.token = token
    W.select:Enable()
    if not scen then W.select:Disable() end
    local save = scen and scen.save and Cache().saves[string.lower(tostring(scen.save))]
    SetLines(scen, save)
    ClearMarkers()
    if not scen then
        W.preview:ClearTexture()
        return
    end
    local mine = W
    ForkThread(function()
        WaitSeconds(0.05)
        if W ~= mine or W.token ~= token then return end
        local ok, err = pcall(function()
            if not W.preview:SetTexture(scen.preview) then W.preview:SetTextureFromMap(scen.map) end
        end)
        if not ok then C.WarnOnce(err) end
        if not save then WaitSeconds(0.3) end
        if W ~= mine or W.token ~= token then return end
        local okS, info = pcall(ReadSave, scen)
        if not okS then
            C.WarnOnce(info)
            return
        end
        if info and W == mine and W.token == token then
            local okD, errD = pcall(function()
                SetLines(scen, info)
                DrawMarkers(scen, info)
            end)
            if not okD then C.WarnOnce(errD) end
        end
    end)
end

----------------------------------------------------------------------------
-- Choosing the map (as FAF's map window does it)
----------------------------------------------------------------------------

local function Apply(scen)
    local info = C.Up('gameInfo')
    local current = info and info.GameOptions and info.GameOptions.ScenarioFile
    if type(current) == 'string' and string.lower(current) == string.lower(scen.file) then return end
    -- the old map's own options go with it
    if type(current) == 'string' and current ~= '' then
        local ok, old = pcall(MapUtil().LoadScenario, current)
        if ok and type(old) == 'table' and type(old.options) == 'table' then
            for _, opt in old.options do
                if type(opt) == 'table' and opt.key then info.GameOptions[opt.key] = nil end
            end
        end
    end
    local clear = rawget(C.lobby, 'ClearBadMapFlags')
    if Callable(clear) then clear() end
    local hostUtils = C.Up('HostUtils')
    if type(hostUtils) == 'table' and Callable(hostUtils.UpdateMods) then hostUtils.UpdateMods() end
    local set = rawget(C.lobby, 'SetGameOptions')
    set({ ScenarioFile = scen.file })
end

local Close

local function Confirm()
    local scen = W and W.sel
    if not scen then return end
    Close()
    Apply(scen)
end

local function RandomMap()
    local n = table.getn(W.list)
    if n == 0 then return end
    local index = IndexOf(W.sel)
    local pick = math.random(1, n)
    if n > 1 then
        while pick == index do pick = math.random(1, n) end
    end
    Select(pick)
end

----------------------------------------------------------------------------
-- Building the window
----------------------------------------------------------------------------

local function Text(parent, text, size, color, font)
    local t = UIUtil.CreateText(parent, text, size, font or UIUtil.bodyFont)
    if color then t:SetColor(color) end
    t:DisableHitTest()
    return t
end

local function Place(control, x, y)
    LayoutHelpers.AtLeftTopIn(control, W.content, x, y)
end

-- the keyboard stays in the search box: a click in the window puts it back there
local function Refocus()
    if W and W.edit and not IsDestroyed(W.edit) then W.edit:AcquireFocus() end
end

local function MakeRow(r)
    local row = Group(W.content)
    Place(row, LIST_X, LIST_Y + (r - 1) * ROW_H)
    LayoutHelpers.SetDimensions(row, LIST_W, ROW_H)
    row.bg = Bitmap(row)
    row.bg:SetSolidColor('00000000')
    LayoutHelpers.FillParent(row.bg, row)
    row.name = Text(row, '', 14, UIUtil.fontColor)
    LayoutHelpers.AtLeftIn(row.name, row, 8)
    LayoutHelpers.AtVerticalCenterIn(row.name, row)
    row.tag = Text(row, '', 11, TAG_COLOR)
    LayoutHelpers.AtLeftIn(row.tag, row, LIST_W - 190)
    LayoutHelpers.AtVerticalCenterIn(row.tag, row)
    row.players = Text(row, '', 14, UIUtil.fontColor)
    LayoutHelpers.AtLeftIn(row.players, row, LIST_W - 116)
    LayoutHelpers.AtVerticalCenterIn(row.players, row)
    row.size = Text(row, '', 14, UIUtil.fontColor)
    LayoutHelpers.AtLeftIn(row.size, row, LIST_W - 68)
    LayoutHelpers.AtVerticalCenterIn(row.size, row)
    local index = r
    row.bg.HandleEvent = function(self, event)
        if not W then return false end
        if event.Type == 'MouseEnter' then
            row.hover = true
            if row.scen and row.scen ~= W.sel then self:SetSolidColor(HOVER_COLOR) end
        elseif event.Type == 'MouseExit' then
            row.hover = false
            if row.scen ~= W.sel then self:SetSolidColor('00000000') end
        elseif event.Type == 'ButtonPress' and row.scen then
            Select(W.top + index)
            Refocus()
            return true
        elseif event.Type == 'ButtonDClick' and row.scen then
            Select(W.top + index)
            Confirm()
            return true
        elseif event.Type == 'WheelRotation' then
            Scroll(event.WheelRotation > 0 and -3 or 3)
            return true
        end
        return false
    end
    return row
end

-- the list area answers the scrollbar
local function ListArea()
    local area = Group(W.content)
    Place(area, LIST_X, LIST_Y)
    LayoutHelpers.SetDimensions(area, LIST_W, ROWS * ROW_H)
    area:DisableHitTest()
    area.GetScrollValues = function(self, axis)
        local n = table.getn(W.list)
        return 0, n, W.top, math.min(W.top + ROWS, n)
    end
    area.ScrollLines = function(self, axis, delta) Scroll(math.floor(delta)) end
    area.ScrollPages = function(self, axis, delta) Scroll(math.floor(delta) * ROWS) end
    area.ScrollSetTop = function(self, axis, top) Scroll(math.floor(top) - W.top) end
    area.IsScrollable = function(self, axis) return true end
    UIUtil.CreateLobbyVertScrollbar(area, 0, 0, 0)
    W.area = area
    W.rows = {}
    for r = 1, ROWS do W.rows[r] = MakeRow(r) end
    local heads = { { 'Map', 8 }, { 'Players', LIST_W - 116 }, { 'Size', LIST_W - 68 } }
    for _, h in heads do
        local t = Text(W.content, h[1], 12, 'ff8a8a8a')
        Place(t, LIST_X + h[2], LIST_Y - 18)
    end
end

-- a row of small toggle buttons; `pick(value)` on a click
local function Chips(label, x, y, defs, width, current, pick)
    local caption = Text(W.content, label, 13, 'ffb0b0b0')
    Place(caption, x, y + 3)
    local chips = {}
    local cx = x + 62
    for i, def in defs do
        local chip = Bitmap(W.content)
        chip:SetSolidColor(CHIP_COLOR)
        LayoutHelpers.SetDimensions(chip, width, 22)
        Place(chip, cx, y)
        chip.label = Text(chip, def[1], 12, UIUtil.fontColor)
        LayoutHelpers.AtCenterIn(chip.label, chip)
        chip.value = def[2]
        cx = cx + width + 4
        table.insert(chips, chip)
    end
    local function Paint(value)
        for _, chip in chips do
            local on = chip.value == value
            chip:SetSolidColor(on and SEL_COLOR or CHIP_COLOR)
            chip.label:SetColor(on and 'ffffffff' or UIUtil.fontColor)
            chip.on = on
        end
    end
    for _, chip in chips do
        local c = chip
        c.HandleEvent = function(self, event)
            if event.Type == 'MouseEnter' and not c.on then
                self:SetSolidColor(CHIP_HOVER)
            elseif event.Type == 'MouseExit' and not c.on then
                self:SetSolidColor(CHIP_COLOR)
            elseif event.Type == 'ButtonPress' then
                pick(c.value)
                Paint(c.value)
                Refocus()
                return true
            end
            return false
        end
    end
    Paint(current)
    return cx
end

local function Filters()
    local cx = Chips('Players', LIST_X, 90, PLAYERS, 34, W.players, function(v)
        W.players = v
        Changed()
    end)
    Chips('Size', LIST_X, 120, SIZES, 52, W.size, function(v)
        W.size = v
        Changed()
    end)
    -- older versions of a map: hidden unless asked for
    local old = Bitmap(W.content)
    LayoutHelpers.SetDimensions(old, 116, 22)
    Place(old, LIST_X + LIST_W - 116, 120)
    old.label = Text(old, 'Older versions', 12, UIUtil.fontColor)
    LayoutHelpers.AtCenterIn(old.label, old)
    local function Paint()
        old:SetSolidColor(W.showOld and SEL_COLOR or CHIP_COLOR)
        old.label:SetColor(W.showOld and 'ffffffff' or UIUtil.fontColor)
    end
    old.HandleEvent = function(self, event)
        if event.Type == 'ButtonPress' then
            W.showOld = not W.showOld
            Paint()
            Changed()
            Refocus()
            return true
        end
        return false
    end
    Tooltip.AddControlTooltip(old, { text = 'Older versions', body = 'Show the older versions of maps that are installed in a newer version too.' })
    Paint()
    return cx
end

local function SearchBox()
    local bar = Bitmap(W.content)
    bar:SetSolidColor('FF292828')
    Place(bar, LIST_X, 54)
    LayoutHelpers.SetDimensions(bar, 440, 26)
    local icon = Bitmap(bar, '/textures/ui/common/mods/mod_search.dds')
    LayoutHelpers.SetDimensions(icon, 16, 16)
    LayoutHelpers.AtLeftIn(icon, bar, 6)
    LayoutHelpers.AtVerticalCenterIn(icon, bar)
    icon:DisableHitTest()
    local hint = Text(bar, 'Search maps', 14, 'FF727171')
    LayoutHelpers.AnchorToRight(hint, icon, 6)
    LayoutHelpers.AtVerticalCenterIn(hint, bar)
    local Edit = import('/lua/maui/edit.lua').Edit
    local edit = Edit(bar)
    edit:SetForegroundColor('FFF1ECEC')
    edit:SetBackgroundColor('00000000')
    edit:SetHighlightForegroundColor(UIUtil.highlightColor)
    edit:SetHighlightBackgroundColor('880085EF')
    LayoutHelpers.AnchorToRight(edit, icon, 5)
    LayoutHelpers.AtRightIn(edit, bar, 6)
    LayoutHelpers.AtTopIn(edit, bar, 4)
    LayoutHelpers.AtBottomIn(edit, bar, 2)
    edit:SetFont(UIUtil.bodyFont, 15)
    edit:SetMaxChars(40)
    bar.HandleEvent = function(self, event)
        if event.Type == 'ButtonPress' then Refocus() return true end
        return false
    end
    local utf = import('/lua/utf.lua')
    edit.OnTextChanged = function(self, newText, oldText)
        if not W then return end
        local raw = tostring(newText or '')
        if raw ~= '' then hint:Hide() else hint:Show() end
        local needle = string.lower(string.gsub(string.gsub(raw, '^%s+', ''), '%s+$', ''))
        if needle == W.search then return end
        W.search = needle
        Changed()
    end
    -- arrows and page keys move in the list, Enter takes the map, Esc closes
    edit.OnNonTextKeyPressed = function(self, keyCode, event)
        if utf.AddUnicodeCharToEditText(self, keyCode) then return end
        if not W then return end
        if keyCode == 38 then Move(-1)
        elseif keyCode == 40 then Move(1)
        elseif keyCode == 33 then Move(-ROWS)
        elseif keyCode == 34 then Move(ROWS)
        end
    end
    edit.OnEnterPressed = function(self, text)
        Confirm()
        return true
    end
    edit.OnEscPressed = function(self, text)
        Close()
        return true
    end
    W.edit = edit
    W.count = Text(W.content, '', 13, 'ffb0b0b0')
    Place(W.count, LIST_X + 452, 59)
end

local function Details()
    local preview = import('/lua/ui/controls/mappreview.lua').MapPreview(W.content)
    LayoutHelpers.SetDimensions(preview, PREVIEW, PREVIEW)
    Place(preview, PREVIEW_X, PREVIEW_Y)
    preview:DisableHitTest()
    UIUtil.SurroundWithBorder(preview, '/scx_menu/lan-game-lobby/frame/')
    W.preview = preview
    W.icons = {}
    W.startLabels = {}
    W.title = Text(W.content, '', 18, 'ffffffff')
    Place(W.title, PREVIEW_X, PREVIEW_Y + PREVIEW + 12)
    W.lines = {}
    local colors = { UIUtil.fontColor, UIUtil.fontColor, TAG_COLOR, 'ffe0904a' }
    for i = 1, 4 do
        local t = Text(W.content, '', 13, colors[i])
        Place(t, PREVIEW_X, PREVIEW_Y + PREVIEW + 36 + (i - 1) * 18)
        W.lines[i] = t
    end
    local ItemList = import('/lua/maui/itemlist.lua').ItemList
    local desc = ItemList(W.content)
    desc:SetFont(UIUtil.bodyFont, 13)
    desc:SetColors(UIUtil.fontColor, '00000000', UIUtil.fontColor, '00000000', UIUtil.fontColor, '00000000')
    LayoutHelpers.SetDimensions(desc, PREVIEW + 10, 96)
    Place(desc, PREVIEW_X, PREVIEW_Y + PREVIEW + 110)
    desc:DisableHitTest()
    W.description = desc
end

local function Buttons(openFaf)
    local function Button(label, x, fn, tip)
        local btn = UIUtil.CreateButtonWithDropshadow(W.content, '/BUTTON/medium/', label)
        Place(btn, x, HEIGHT - 50)
        btn.OnClick = function(self, modifiers)
            local ok, err = pcall(fn)
            if not ok then C.WarnOnce(err) end
            Refocus()
        end
        if tip then Tooltip.AddButtonTooltip(btn, tip) end
        return btn
    end
    Button('Random', LIST_X - 10, RandomMap, { text = 'Random', body = 'Picks a random map from the list as it is filtered now.' })
    Button('FAF Window', LIST_X + 130, function()
        Close()
        openFaf()
    end, { text = 'FAF Window', body = "FAF's own map window, with its filters, the unit manager and every game option." })
    Button('Cancel', WIDTH - 290, function() Close() end)
    W.select = Button('Select', WIDTH - 150, Confirm)
end

local function Build(gui, openFaf)
    local content = Group(gui)
    LayoutHelpers.SetDimensions(content, WIDTH, HEIGHT)
    W.content = content
    local Popup = import('/lua/ui/controls/popups/popup.lua').Popup
    local popup = Popup(gui, content)
    W.popup = popup
    -- FAF's Popup takes its Esc handler off twice when Esc closes it; once is enough
    popup.OnEscapePressed = function(self)
        W.escPopped = true
        Close()
    end
    popup.OnShadowClicked = function(self) Close() end
    local title = UIUtil.CreateText(content, 'Change Map', 22, UIUtil.titleFont)
    LayoutHelpers.AtTopIn(title, content, 12)
    LayoutHelpers.AtHorizontalCenterIn(title, content)
    title:DisableHitTest()
    SearchBox()
    Filters()
    ListArea()
    Details()
    Buttons(openFaf)
end

----------------------------------------------------------------------------
-- Opening and closing
----------------------------------------------------------------------------

Close = function()
    local w = W
    if not w then return end
    W = nil
    -- the filters are kept for the next time the window opens
    Cache().windowState = { players = w.players, size = w.size, showOld = w.showOld }
    if w.edit and not IsDestroyed(w.edit) then pcall(C.ReturnKeyboard, w.edit) end
    if w.popup and not IsDestroyed(w.popup) then
        local EscapeHandler = import('/lua/ui/dialogs/eschandler.lua')
        if not w.escPopped then EscapeHandler.PopEscapeHandler() end
        w.popup:Destroy()
    end
    if w.content and not IsDestroyed(w.content) then w.content:Destroy() end
    local gui = C.Up('GUI')
    if gui and gui.chatEdit and not IsDestroyed(gui.chatEdit) then gui.chatEdit:AcquireFocus() end
end

--- Opens the window; `openFaf()` opens FAF's own map window instead.
function Open(openFaf)
    local gui = C.Up('GUI')
    if not gui or IsDestroyed(gui) then return end
    if W then Close() end
    local keep = Cache().windowState or {}
    W = { search = '', players = keep.players or 0, size = keep.size or 0, showOld = keep.showOld or false,
          list = {}, top = 0, sel = nil, version = -1 }
    local ok, err = pcall(Build, gui, openFaf)
    if not ok then
        local w = W
        W = nil
        if w and w.popup and not IsDestroyed(w.popup) then
            w.popup:Destroy()
            pcall(function() import('/lua/ui/dialogs/eschandler.lua').PopEscapeHandler() end)
        elseif w and w.content and not IsDestroyed(w.content) then
            w.content:Destroy()
        end
        error(err, 0)
    end
    C.BorrowKeyboard(W.edit)
    Changed()
    -- the current map in the middle of the list
    local index = IndexOf(W.sel)
    if index then
        local maxTop = math.max(0, table.getn(W.list) - ROWS)
        W.top = math.max(0, math.min(maxTop, index - math.floor(ROWS / 2) - 1))
        DrawRows()
    end
    Scan()
end

function IsOpen() return W ~= nil end

--- The host's lobby opened: the maps are read in the background, so the window opens at once.
function Prefetch()
    local gui = C.Up('GUI')
    ForkThread(function()
        WaitSeconds(2)
        if C.Up('GUI') == gui and gui and not IsDestroyed(gui) and C.IsOn() and C.IsHost() then
            local ok, err = pcall(Scan)
            if not ok then C.WarnOnce(err) end
        end
    end)
end

--- The host's map button (FAF's Options button) opens this window instead of FAF's.
function Hook(gui)
    local btn = gui and gui.gameoptionsButton
    if not btn or btn.NuggetsMaps or not C.IsHost() then return end
    local faf = btn.OnClick
    if not Callable(faf) then return end
    btn.NuggetsMaps = true
    if btn.label then btn.label:SetText('Change Map') end
    btn.OnClick = function(self, modifiers)
        if C.IsOn() then
            local ok, err = pcall(Open, function() faf(self, modifiers) end)
            if ok then return end
            C.WarnOnce('map window failed, FAF\'s opens: ' .. tostring(err))
        end
        faf(self, modifiers)
    end
end

function Init(context)
    C = context
end
