-- Nuggets Lobby (UI mod): what the mod adds to the FAF lobby.
--
-- Loaded by lua/AI/LobbyOptions/lobbyoptions.lua while the lobby's lobby.lua loads. Catch() is
-- handed each lobby function named in Wants as lobby.lua defines it and returns the function to
-- use instead (or nil to keep it).
--
-- The same features as the lobby code of the Nuggets Lobby launch wrapper, and the same lobby
-- messages, so players with either one play together:
--   options  the lobby's option list and the Game Options window show only the options of mods
--            in use (the host's sim mods and your UI mods). The list is in groups: the game, team
--            and AI options, one group per mod, and last the map's own options (an adaptive
--            map's, shown with their defaults until the host sets them). Display only.
--   maps     the host's Change Map button opens the mod's map window (maps.lua)
--   layout   a wider lobby made of FAF's own parts (layout.lua), the host changes options in the
--            list, a Mods tab and a Unit Restrictions button
--   games    a Minigames button next to Settings (games\ in this mod). Players who have it find
--            each other with a NuggetsLobbyHello message: each connected player is greeted at
--            most twice, and a stock lobby drops it with one "Unknown message type" warning per
--            greeting. The games then talk over NuggetsMinigames and NuggetsLiarsDice messages,
--            and Chess, Blast Arena, Battleship and Block Drop over NuggetsGame messages
--            (Game = 'chess', 'bomber', 'battleship' or 'blocks').
--
-- On and off: the mod manager's checkbox for this mod, checked at every use. When the launch
-- wrapper's lobby code is loaded as well, this mod stays off and leaves everything to it.
--
-- The lobby's locals (GUI, lobbyComm, gameInfo, localPlayerName, MessageHandlers,
-- ModOptionMapping) are read as upvalues of the lobby's own functions at every use, because the
-- lobby reassigns some of them. FAF's functions are called directly, so their errors keep their
-- traceback; only this mod's own code runs under pcall.

local TAG = '[NuggetsLobby] '

-- the lobby protocol version in NuggetsLobbyHello; the launch wrapper sends the same
local HELLO_VERSION = 4

-- lobby functions this file wants: wrapped, or only read for the lobby's locals
Wants = {
    OnModsChanged = true,
    CreateUI = true,
    RefreshOptionDisplayData = true,
    GetLocalPlayerData = true,
    InitLobbyComm = true,
}

-- functions whose upvalues hold the lobby's locals, searched in this order
local SOURCES = { 'CreateUI', 'RefreshOptionDisplayData', 'OnModsChanged', 'GetLocalPlayerData',
                  'InitLobbyComm', 'ImportModAIOptions' }

-- names the launch wrapper's lobby code defines in the lobby
local WRAPPER_NAMES = { 'NuggetsLobby_VisibleOptions', 'NuggetsLobby_WithVisibleAIOpts',
                        'NuggetsLobby_GUI', 'NuggetsLobby_SendMinigames' }

-- this file's folder in the mod (/mods/<mod>/lobby)
local HERE = string.gsub(string.lower(__moduleinfo.name), '/[^/]*$', '')

local R = nil       -- the registry of installed copies (_G.NuggetsLobbyMod)
local lobby = nil   -- the lobby module's environment
local S = nil       -- everything else, reset for every load of lobby.lua (Setup)

local function Callable(f)
    local t = type(f)
    return t == 'function' or t == 'cfunction'
end

-- FA appends a traceback to error messages that differs per caller: one warning per first line
local function WarnOnce(err)
    local text = tostring(err)
    local first = string.gsub(text, '\n.*$', '')
    if S.warned[first] then return end
    S.warned[first] = true
    WARN(TAG .. text)
end

local function UpvalueOf(fn, name)
    local dbg = rawget(_G, 'debug')
    if type(fn) ~= 'function' then return nil, nil end
    local info = dbg.getinfo(fn)
    for i = 1, (info and info.nups) or 0 do
        local n, v = dbg.getupvalue(fn, i)
        if n == name then return v, i end
    end
    return nil, nil
end

-- a local of lobby.lua, read now
local function Up(name)
    local cached = S.ups[name]
    if cached then
        local n, v = rawget(_G, 'debug').getupvalue(cached.fn, cached.i)
        if n == name then return v end
    end
    for i = 1, table.getn(SOURCES) do
        local fn = S.src[SOURCES[i]]
        local v, index = UpvalueOf(fn, name)
        if index then
            S.ups[name] = { fn = fn, i = index }
            return v
        end
    end
    return nil
end

-- sets a local of lobby.lua (the variable itself: every function of lobby.lua sees it)
local function SetUp(name, value)
    if Up(name) == nil and not S.ups[name] then return false end
    local cached = S.ups[name]
    if not cached then return false end
    local n = rawget(_G, 'debug').getupvalue(cached.fn, cached.i)
    if n ~= name then return false end
    -- kept here as well: with FAF's incremental collector a value put into an upvalue the
    -- collector has passed already is only seen through a normal table (as in Lua 5.1, the
    -- barrier of setupvalue goes to the function, not to the shared upvalue)
    S.anchor[name] = value
    rawget(_G, 'debug').setupvalue(cached.fn, cached.i, value)
    return true
end

local function LobbyCall(name, a, b)
    local fn = rawget(lobby, name)
    if Callable(fn) then return fn(a, b) end
    return nil
end

local function Chat(text)
    local ok = pcall(LobbyCall, 'AddChatText', tostring(text))
    if not ok then LOG(TAG .. tostring(text)) end
end

----------------------------------------------------------------------------
-- On or off
----------------------------------------------------------------------------

-- the installed copy of this mod that is ticked (the newest if several), or nil
local function SelectedCopy()
    local ok, sel = pcall(function() return import('/lua/mods.lua').GetSelectedMods() end)
    if not ok or type(sel) ~= 'table' then return nil end
    local best = nil
    for uid, copy in R.copies do
        if sel[uid] and (best == nil or copy.version > best.version) then best = copy end
    end
    return best
end

-- true when the launch wrapper's lobby code is loaded: it does everything then
local function WrapperActive()
    for i = 1, table.getn(WRAPPER_NAMES) do
        local name = WRAPPER_NAMES[i]
        local v = rawget(lobby, name)
        if v ~= nil and v ~= S.api[name] then
            if not S.wrapperSeen then
                S.wrapperSeen = true
                LOG(TAG .. "the launch wrapper's lobby code is loaded, so this mod stays off")
            end
            return true
        end
    end
    return false
end

local function FilterOn()
    return not WrapperActive() and SelectedCopy() ~= nil
end

----------------------------------------------------------------------------
-- Options: only those of mods in use
----------------------------------------------------------------------------

-- option keys of the base game: its game and team options, and the AI options no mod added
local function BaseKeys(full)
    if S.baseKeys then return S.baseKeys end
    local owned = {}
    local modules = rawget(_G, '__modules')
    for _, mod in import('/lua/mods.lua').AllMods() do
        if type(mod) == 'table' and type(mod.location) == 'string' then
            local env = rawget(modules, string.lower(mod.location .. '/lua/AI/LobbyOptions/lobbyoptions.lua'))
            local list = type(env) == 'table' and rawget(env, 'AIOpts')
            if type(list) == 'table' then
                for _, option in list do owned[option] = true end
            end
        end
    end
    local opts = import('/lua/ui/lobby/lobbyoptions.lua')
    local base = {}
    local lists = { rawget(opts, 'globalOpts'), rawget(opts, 'teamOptions'), full }
    for i = 1, 3 do
        if type(lists[i]) == 'table' then
            for _, option in lists[i] do
                if type(option) == 'table' and option.key and not owned[option] then
                    base[option.key] = true
                end
            end
        end
    end
    S.baseKeys = base
    return base
end

-- uids of the mods in use: the game's sim mods (the host's choice) and this player's UI mods
local function ModsInUse()
    local inUse = {}
    local info = Up('gameInfo')
    local mods = type(info) == 'table' and info.GameMods
    if type(mods) == 'table' then
        for k, v in mods do
            -- uid -> true; at launch FAF turns it into a list of mod infos
            if type(v) == 'table' and v.uid then
                inUse[v.uid] = true
            else
                inUse[k] = true
            end
        end
    end
    local ok, uiMods = pcall(function() return import('/lua/mods.lua').GetUiMods() end)
    if ok and type(uiMods) == 'table' then
        for _, mod in uiMods do
            if type(mod) == 'table' and mod.uid then inUse[mod.uid] = true end
        end
    end
    return inUse
end

-- the options to show: the base game's, those no mod claims, and those of mods in use
local function VisibleOptions(full)
    local mapping = Up('ModOptionMapping')
    if type(mapping) ~= 'table' then error("the lobby's ModOptionMapping was not found") end
    local base = BaseKeys(full)
    local inUse = ModsInUse()
    local visible = {}
    for i = 1, table.getn(full) do
        local option = full[i]
        local key = type(option) == 'table' and option.key
        local keep = true
        if key and not base[key] and type(mapping[key]) == 'table' then
            keep = false
            for uid in mapping[key] do
                if inUse[uid] then keep = true end
            end
        end
        if keep then table.insert(visible, option) end
    end
    return visible
end

-- puts the full option list back if an earlier call stopped half-way (an error in FAF's code)
local function Repair()
    local swap = S.swap
    if swap then
        S.swap = nil
        swap.module.AIOpts = swap.full
    end
end

-- calls fn(arg) while lobbyoptions.lua's AIOpts holds only the visible options
local function WithVisibleOptions(fn, arg)
    local opts = import('/lua/ui/lobby/lobbyoptions.lua')
    local full = rawget(opts, 'AIOpts')
    local ok, visible = pcall(VisibleOptions, full)
    if not ok or type(visible) ~= 'table' then
        WarnOnce('option filter failed, all options shown: ' .. tostring(visible))
        fn(arg)
        return
    end
    if table.getn(visible) == table.getn(full) then
        fn(arg)
        return
    end
    S.swap = { module = opts, full = full }
    opts.AIOpts = visible
    fn(arg)
    Repair()
end

local function FilterSafe()
    local ok, on = pcall(FilterOn)
    if not ok then
        WarnOnce(on)
        return false
    end
    return on
end


-- the Game Options window (mapselect.lua) reads the option lists in RefreshOptions(true)
local function InstallGameOptions()
    local ok, ms = pcall(import, '/lua/ui/dialogs/mapselect.lua')
    if not ok or type(ms) ~= 'table' then
        WarnOnce('the Game Options window was not found: ' .. tostring(ms))
        return
    end
    local current = rawget(ms, 'RefreshOptions')
    if S.map and S.map.env == ms and current == S.map.wrap then return end
    if not Callable(current) then
        WarnOnce('mapselect.RefreshOptions was not found, the Game Options window shows every option')
        return
    end
    local map = { env = ms, orig = current }
    map.wrap = function(skipRefresh)
        Repair()
        if skipRefresh and FilterSafe() then
            WithVisibleOptions(map.orig, skipRefresh)
        else
            map.orig(skipRefresh)
        end
    end
    rawset(ms, 'RefreshOptions', map.wrap)
    S.map = map
end

-- after mods change: rebuild the option list of the open Game Options window (it has its own
-- Mods button); choices already made in it are kept
local function RefreshGameOptions()
    local map = S.map
    if not map then return end
    local container = UpvalueOf(rawget(map.env, 'SetupOptionsPanel'), 'OptionContainer')
    if container == nil then container = UpvalueOf(map.orig, 'OptionContainer') end
    if container == nil or IsDestroyed(container) then return end
    local refresh = rawget(map.env, 'RefreshOptions')
    refresh(true)
    container.top = 0
    container:CalcVisible()
end

----------------------------------------------------------------------------
-- The option list in groups: the game, team and AI options, one group per mod in use, and the
-- map's own options last (where FAF lists them). Display only, the same values FAF shows.
----------------------------------------------------------------------------

-- the options a map brings (an adaptive map's _options.lua), per scenario file
local function MapOptions(scenarioInfo)
    local info = Up('gameInfo')
    local file = info and info.GameOptions and info.GameOptions.ScenarioFile
    if type(scenarioInfo) == 'table' and scenarioInfo.file then file = scenarioInfo.file end
    if type(file) ~= 'string' or file == '' then return {} end
    local cache = S.mapOptions
    if cache and cache.file == file then return cache.list end
    local list = nil
    if type(scenarioInfo) == 'table' and scenarioInfo.file == file then list = scenarioInfo.options end
    if list == nil then
        local scen = import('/lua/ui/maputil.lua').LoadScenario(file)
        list = scen and scen.options
    end
    if type(list) ~= 'table' then list = {} end
    -- FAF's check: a default that is not one of the values gets a sane one
    pcall(function() import('/lua/ui/maputil.lua').ValidateScenarioOptions(list) end)
    S.mapOptions = { file = file, list = list }
    return list
end

-- the name of mod `uid` (FAF keeps it in ModOptionMapping; older versions keep true there)
local function ModName(uid, known)
    if type(known) == 'string' and known ~= '' then return known end
    local ok, mods = pcall(function() return import('/lua/mods.lua').AllMods() end)
    local mod = ok and type(mods) == 'table' and mods[uid]
    if type(mod) == 'table' and mod.name then return tostring(mod.name) end
    return tostring(uid)
end

-- one row of the list, as FAF's addFormattedOption makes it; an option without a value yet (a
-- map's options before the host sets them) shows its default, the value the game starts with
local function OptionItem(optData, current, group)
    if optData.mponly and Up('singlePlayer') then return nil end
    local values = optData.values
    if type(values) ~= 'table' or table.getn(values) <= 1 then return nil end
    for index, val in values do
        local key = val
        if type(val) == 'table' and val.key ~= nil then key = val.key end
        if (current == nil and index == optData.default) or (current ~= nil and key == current) then
            local text, help = optData.value_text, optData.value_help
            if type(val) == 'table' then
                text = val.text or text
                help = val.help or help
            end
            -- the default value says so, as in FAF's choice lists ("%s (default)"); FAF's redraw
            -- puts the value through LOCF, so it goes in finished, with any % doubled
            if index == optData.default and type(text) == 'string' then
                local ok, shown = pcall(function()
                    return string.format(LOC('<LOC gameui_0010>%s (default)'), LOCF(text, key))
                end)
                if ok and type(shown) == 'string' then text = string.gsub(shown, '%%', '%%%%') end
            end
            return {
                text = optData.label,
                tooltip = { text = optData.label, body = optData.help },
                key = key,
                value = text,
                valueTooltip = { text = optData.label, body = help },
                opt = optData,
                group = group,
                isDefault = (index == optData.default),
            }
        end
    end
    return nil
end

-- the full and the non-default list, in groups; `flat` is FAF's list (its mods and unit
-- restriction lines stay at the top)
local function GroupedOptions(scenarioInfo, flat)
    local info = Up('gameInfo')
    local current = info and info.GameOptions or {}
    local lists = import('/lua/ui/lobby/lobbyoptions.lua')
    local all, nonDefault = {}, {}
    for i = 1, table.getn(flat) do
        local item = flat[i]
        if type(item) ~= 'table' or not item.mod then break end
        table.insert(all, item)
        table.insert(nonDefault, item)
    end
    local seen = {}
    local function AddGroup(title, options)
        if type(options) ~= 'table' then return end
        -- FAF's redraw puts both texts through LOCF (string.format): a % in a mod's name is doubled
        local header = { header = true, text = string.gsub(title, '%%', '%%%%'), value = '' }
        local items = {}
        for _, optData in options do
            if type(optData) == 'table' and optData.key and not seen[optData.key] then
                local item = OptionItem(optData, current[optData.key], header)
                if item then
                    seen[optData.key] = true
                    table.insert(items, item)
                end
            end
        end
        if table.getn(items) == 0 then return end
        table.insert(all, header)
        local headed = false
        for i = 1, table.getn(items) do
            table.insert(all, items[i])
            if not items[i].isDefault then
                if not headed then
                    headed = true
                    table.insert(nonDefault, header)
                end
                table.insert(nonDefault, items[i])
            end
        end
    end
    -- Team Options above Game Options (Nuggets' call; FAF lists them the other way round)
    AddGroup(LOC('<LOC uilobby_0001>Team Options'), rawget(lists, 'teamOptions'))
    AddGroup(LOC('<LOC uilobby_0002>Game Options'), rawget(lists, 'globalOpts'))
    -- the AI options: the base game's in one group, each mod's in its own
    local full = rawget(lists, 'AIOpts') or {}
    local visible = VisibleOptions(full)
    local base = BaseKeys(full)
    local mapping = Up('ModOptionMapping') or {}
    local inUse = ModsInUse()
    local ai, perMod, names = {}, {}, {}
    for i = 1, table.getn(visible) do
        local optData = visible[i]
        local key = type(optData) == 'table' and optData.key
        local owner, ownerName = nil, nil
        if key and not base[key] and type(mapping[key]) == 'table' then
            -- the mod in use that brings it (by name: the same group on every player's lobby)
            for uid, known in mapping[key] do
                if inUse[uid] then
                    local name = ModName(uid, known)
                    if owner == nil or string.lower(name) < string.lower(ownerName) then
                        owner, ownerName = uid, name
                    end
                end
            end
        end
        if owner then
            if not perMod[owner] then
                perMod[owner] = {}
                table.insert(names, { uid = owner, name = ownerName })
            end
            table.insert(perMod[owner], optData)
        else
            table.insert(ai, optData)
        end
    end
    AddGroup(LOC('<LOC uilobby_0003>AI Options'), ai)
    table.sort(names, function(a, b) return string.lower(a.name) < string.lower(b.name) end)
    for i = 1, table.getn(names) do
        AddGroup(names[i].name, perMod[names[i].uid])
    end
    -- the map's own options last, where FAF lists them
    AddGroup('Map Options', MapOptions(scenarioInfo))
    return all, nonDefault
end

-- after FAF built its list: the grouped lists take the place of FAF's. `top` is where the list
-- was scrolled to before (FAF's redraw of its own, shorter list may have moved it).
local function GroupOptions(scenarioInfo, top)
    local flat = Up('formattedOptions')
    if type(flat) ~= 'table' then return end
    local ok, all, nonDefault = pcall(GroupedOptions, scenarioInfo, flat)
    if not ok then
        WarnOnce('option groups failed, FAF\'s list stays: ' .. tostring(all))
        return
    end
    if not SetUp('formattedOptions', all) then return end
    if not SetUp('nonDefaultFormattedOptions', nonDefault) then
        SetUp('formattedOptions', flat)
        return
    end
    local gui = Up('GUI')
    local container = gui and gui.OptionContainer
    if container and not IsDestroyed(container) then
        if type(top) == 'number' then container.top = top end
        container:CalcVisible()
    end
end

----------------------------------------------------------------------------
-- Players who have the games
----------------------------------------------------------------------------

-- capable[id]: that player runs this lobby (mod or launch wrapper); minigames[id] / liarsdice[id]:
-- ... with those games. Reset for every lobby connection.
local function Peers()
    local comm = Up('lobbyComm')
    if S.peers.comm ~= comm then
        S.peers = { comm = comm, capable = {}, minigames = {}, liarsdice = {}, games = {}, tries = {} }
    end
    return S.peers
end

local function Established()
    local comm = Up('lobbyComm')
    if not comm then return {} end
    local ok, peers = pcall(function() return comm:GetPeers() end)
    if not ok or type(peers) ~= 'table' then return {} end
    local list = {}
    for _, peer in peers do
        if peer.status == 'Established' then table.insert(list, peer) end
    end
    return list
end

local function HasFile(path)
    local ok, found = pcall(exists, path)
    return ok and found and true or false
end

-- the games that talk over NuggetsGame messages: games\<key>\net.lua
local GAME_KEYS = { 'chess', 'bomber', 'battleship', 'blocks' }

-- 'chess,bomber': the ones installed here
local function GameList()
    local list = {}
    for i = 1, table.getn(GAME_KEYS) do
        if HasFile(S.root .. GAME_KEYS[i] .. '/net.lua') then table.insert(list, GAME_KEYS[i]) end
    end
    return table.concat(list, ',')
end

local function KnownGame(key)
    for i = 1, table.getn(GAME_KEYS) do
        if GAME_KEYS[i] == key then return true end
    end
    return false
end

local function SendHello(peerId, reply)
    local comm = Up('lobbyComm')
    if not comm then return end
    local msg = {
        Type = 'NuggetsLobbyHello',
        Version = HELLO_VERSION,
        Reply = reply,
        Minigames = HasFile(S.root .. 'minigames/main.lua'),
        LiarsDice = HasFile(S.root .. 'liarsdice/table.lua'),
        Games = GameList(),
    }
    local ok, err = pcall(function() comm:SendData(peerId, msg) end)
    if not ok then WarnOnce('hello to ' .. tostring(peerId) .. ' failed: ' .. tostring(err)) end
end

-- { { id = peerId, name = playerName }, ... } of connected players with the games of `kind`
-- ('minigames', 'liarsdice', or 'game:' .. a key of GAME_KEYS)
local function PeerList(kind)
    local list = {}
    if not S.on then return list end
    local state = Peers()
    local peers = Established()
    local game = nil
    if string.sub(kind, 1, 5) == 'game:' then game = string.sub(kind, 6) end
    for i = 1, table.getn(peers) do
        local peer = peers[i]
        local has
        if game then
            has = state.games[peer.id] ~= nil and state.games[peer.id][game] == true
        else
            has = state[kind][peer.id]
        end
        if state.capable[peer.id] and has then
            table.insert(list, { id = peer.id, name = peer.name })
        end
    end
    return list
end

-- sends `payload` as a `msgType` message to the players named in `names` (a list), or to every
-- player with the games of `kind` when `names` is nil; `extra` fields go into the message too
local function SendTo(msgType, kind, payload, names, extra)
    if not S.on then return end
    local wanted = nil
    if names ~= nil then
        wanted = {}
        for i = 1, table.getn(names) do wanted[names[i]] = true end
    end
    local comm = Up('lobbyComm')
    local peers = PeerList(kind)
    for i = 1, table.getn(peers) do
        local peer = peers[i]
        if wanted == nil or wanted[peer.name] then
            local msg = { Type = msgType, Payload = payload }
            if extra then
                for k, v in extra do msg[k] = v end
            end
            local ok, err = pcall(function() comm:SendData(peer.id, msg) end)
            if not ok then WarnOnce(msgType .. ' message to ' .. tostring(peer.id) .. ' failed: ' .. tostring(err)) end
        end
    end
end

local function SenderName(data)
    if type(data.SenderName) == 'string' and data.SenderName ~= '' then return data.SenderName end
    return LobbyCall('FindNameForID', data.SenderID)
end

local function OnHello(data)
    local state = Peers()
    state.capable[data.SenderID] = true
    state.minigames[data.SenderID] = (data.Minigames == true)
    state.liarsdice[data.SenderID] = (data.LiarsDice == true)
    local games = {}
    if type(data.Games) == 'string' then
        for i = 1, table.getn(GAME_KEYS) do
            local key = GAME_KEYS[i]
            if string.find(',' .. data.Games .. ',', ',' .. key .. ',', 1, true) then games[key] = true end
        end
    end
    state.games[data.SenderID] = games
    if not data.Reply then SendHello(data.SenderID, true) end
end

local function OnMinigames(data)
    local state = Peers()
    state.capable[data.SenderID] = true
    state.minigames[data.SenderID] = true
    import(S.root .. 'minigames.lua').Receive(SenderName(data), data.Payload)
end

local function OnLiarsDice(data)
    local state = Peers()
    state.capable[data.SenderID] = true
    state.liarsdice[data.SenderID] = true
    import(S.root .. 'liarsdice/table.lua').Receive(SenderName(data), data.Payload)
end

local function OnGame(data)
    if type(data.Game) ~= 'string' or not KnownGame(data.Game) then return end
    local state = Peers()
    state.capable[data.SenderID] = true
    state.games[data.SenderID] = state.games[data.SenderID] or {}
    state.games[data.SenderID][data.Game] = true
    import(S.root .. data.Game .. '/net.lua').Receive(SenderName(data), data.Payload)
end

-- every message is dropped while the mod is off
local function Handle(fn, data)
    if not S.on then return end
    local ok, err = pcall(fn, data)
    if not ok then WarnOnce(err) end
end

local function InstallHandlers(handlers)
    handlers.NuggetsLobbyHello = { Handle = function(data) Handle(OnHello, data) end }
    handlers.NuggetsMinigames = { Handle = function(data) Handle(OnMinigames, data) end }
    handlers.NuggetsLiarsDice = { Handle = function(data) Handle(OnLiarsDice, data) end }
    handlers.NuggetsGame = { Handle = function(data) Handle(OnGame, data) end }
end

----------------------------------------------------------------------------
-- The keyboard, lent to Snake and Blast Arena
--
-- The lobby keeps the keyboard on its chat box: when the box loses it, it takes it straight
-- back. A game borrows it while it is played (a Snake run, a Blast Arena round): the box's
-- take-back is switched off, `control` takes the keyboard, and returning restores both.
-- A game returns it with `lost` when another control took it (a click into the chat box or a
-- search box: the game's OnKeyboardFocusChange): the box's take-back comes back, the keyboard
-- stays where it went.
----------------------------------------------------------------------------

local function KeyboardState()
    local gui = Up('GUI')
    local chat = gui and gui.chatEdit or nil
    if S.keyboard.chat ~= chat then
        S.keyboard = { chat = chat, control = nil, handler = nil }
    end
    return S.keyboard
end

local function BorrowKeyboard(control)
    local state = KeyboardState()
    if state.chat == nil or IsDestroyed(state.chat) or control == nil or IsDestroyed(control) then
        return false
    end
    if state.control == nil then
        state.handler = state.chat.OnLoseKeyboardFocus
        state.chat.OnLoseKeyboardFocus = function(self) end
    end
    state.control = control
    state.chat:AbandonFocus()
    -- a text box (the map window's search) types; anything else gets the keys
    if Callable(control.AcquireFocus) then
        control:AcquireFocus()
    else
        control:AcquireKeyboardFocus(true)
    end
    return true
end

local function ReturnKeyboard(control, lost)
    local state = KeyboardState()
    if state.control == nil or state.control ~= control then return end
    state.control = nil
    if not lost and not IsDestroyed(control) then
        if Callable(control.AbandonFocus) then
            control:AbandonFocus()
        else
            control:AbandonKeyboardFocus()
        end
    end
    if state.chat ~= nil and not IsDestroyed(state.chat) then
        state.chat.OnLoseKeyboardFocus = state.handler
        if not lost then state.chat:AcquireFocus() end
    end
    state.handler = nil
end

----------------------------------------------------------------------------
-- What the games call in the lobby (looked up by name in the lobby's environment, so the same
-- games run with the launch wrapper's lobby code)
----------------------------------------------------------------------------

local function DefineApi()
    local api = {
        NuggetsLobby_MinigamePeers = function() return PeerList('minigames') end,
        NuggetsLobby_LiarsDicePeers = function() return PeerList('liarsdice') end,
        NuggetsLobby_SendMinigames = function(payload, names) SendTo('NuggetsMinigames', 'minigames', payload, names) end,
        NuggetsLobby_SendLiarsDice = function(payload, names) SendTo('NuggetsLiarsDice', 'liarsdice', payload, names) end,
        NuggetsLobby_GamePeers = function(game) return PeerList('game:' .. tostring(game)) end,
        NuggetsLobby_SendGame = function(game, payload, names)
            if KnownGame(game) then SendTo('NuggetsGame', 'game:' .. game, payload, names, { Game = game }) end
        end,
        NuggetsLobby_MyName = function() return Up('localPlayerName') end,
        NuggetsLobby_GUI = function() return Up('GUI') end,
        NuggetsLobby_Chat = function(text) LobbyCall('AddChatText', text) end,
        NuggetsLobby_BorrowKeyboard = BorrowKeyboard,
        NuggetsLobby_ReturnKeyboard = ReturnKeyboard,
    }
    S.api = api
    for name, fn in api do
        if rawget(lobby, name) == nil then rawset(lobby, name, fn) end
    end
end

----------------------------------------------------------------------------
-- The lobby changes (layout.lua)
----------------------------------------------------------------------------

local function IsHost()
    local comm = Up('lobbyComm')
    if not comm then return false end
    local ok, host = pcall(function() return comm:IsHost() end)
    return ok and host and true or false
end

function Module(name)
    local m = import(HERE .. '/' .. name .. '.lua')
    if not S.inited[name] then
        S.inited[name] = true
        m.Init(S.context)
    end
    return m
end

-- once per lobby window, when the mod is on
local function ApplyChanges(gui)
    if S.applied == gui then return end
    S.applied = gui
    local ok, err = pcall(function() Module('layout').Apply(gui) end)
    if not ok then WarnOnce('wider lobby failed: ' .. tostring(err)) end
    -- the host's Change Map button opens the mod's map window; the maps are read beforehand
    local okM, errM = pcall(function()
        if not IsHost() then return end
        local maps = Module('maps')
        maps.Hook(gui)
        maps.Prefetch()
    end)
    if not okM then WarnOnce('map window: ' .. tostring(errM)) end
end

local function RefreshChanges()
    if S.applied == nil or S.applied ~= Up('GUI') then return end
    local ok, err = pcall(function() Module('layout').Refresh() end)
    if not ok then WarnOnce(err) end
end

----------------------------------------------------------------------------
-- The Minigames button, and switching on and off
----------------------------------------------------------------------------

local function OpenMinigames(anchor)
    local ok, err = pcall(function() import(S.root .. 'minigames.lua').ToggleMenu(anchor) end)
    if not ok then
        WarnOnce('Minigames window failed: ' .. tostring(err))
        Chat('Minigames window failed: ' .. tostring(err))
    end
end

local function AddButton()
    local gui = Up('GUI')
    if not gui or IsDestroyed(gui) or not gui.panel or not gui.LobbyOptions then return end
    local old = gui.NuggetsMinigamesButton
    if old and not IsDestroyed(old) then return end
    local UIUtil = import('/lua/ui/uiutil.lua')
    local LayoutHelpers = import('/lua/maui/layouthelpers.lua')
    local btn = UIUtil.CreateButtonWithDropshadow(gui.panel, '/BUTTON/medium/', 'Minigames')
    LayoutHelpers.LeftOf(btn, gui.LobbyOptions, -10)
    btn.OnClick = function(self, modifiers) OpenMinigames(self) end
    gui.NuggetsMinigamesButton = btn
end

local function RemoveButton()
    local gui = Up('GUI')
    if not gui or IsDestroyed(gui) then return end
    local btn = gui.NuggetsMinigamesButton
    gui.NuggetsMinigamesButton = nil
    if btn and not IsDestroyed(btn) then btn:Destroy() end
end

-- the mod was switched off in the lobby: close its windows, leave or close a Liar's Dice table
-- (the other players are told), give the keyboard back. Game windows already open stay.
local function CloseGames()
    local modules = rawget(_G, '__modules')
    local root = S.root
    local hub = rawget(modules, root .. 'hub.lua')
    if hub then
        local ok, err = pcall(function() if hub.IsOpen() then hub.Toggle() end end)
        if not ok then WarnOnce(err) end
    end
    local tables = rawget(modules, root .. 'liarsdice/table.lua')
    if tables then
        local ok, err = pcall(function()
            local svc = tables.Get()
            if svc and svc.host then
                svc:CloseTable()
            elseif svc and svc.at then
                svc:Leave()
            end
        end)
        if not ok then WarnOnce(err) end
    end
    local view = rawget(modules, root .. 'liarsdice/view.lua')
    if view then
        local ok, err = pcall(function() view.CloseWindow() end)
        if not ok then WarnOnce(err) end
    end
    if S.keyboard.control then
        local ok, err = pcall(ReturnKeyboard, S.keyboard.control)
        if not ok then WarnOnce(err) end
    end
end

local function Enable(copy, gui)
    S.on = true
    S.gui = gui
    S.root = copy.location .. '/games/'
    LOG(TAG .. 'on in this lobby, games from ' .. S.root)
end

local function Disable()
    CloseGames()
    S.on = false
    RemoveButton()
    LOG(TAG .. 'switched off in this lobby')
end

-- brings the lobby in line with the mod manager. Runs after every refresh of the lobby's
-- option list, after mod changes, and every few seconds.
local function Sync()
    local gui = Up('GUI')
    -- a new lobby window, or none: nothing of this mod is in it yet
    if S.on and S.gui ~= gui then S.on = false end
    local copy = nil
    if gui and not IsDestroyed(gui) and not WrapperActive() then copy = SelectedCopy() end
    if copy and not S.on then
        Enable(copy, gui)
    elseif not copy and S.on then
        Disable()
    end
    -- the button needs the lobby's Settings button, which may come later than the first call
    if S.on then AddButton() end
    if S.on and gui and gui.uiCreated then ApplyChanges(gui) end
end

-- greets every connected player who has not answered yet, at most twice each, for as long as
-- this lobby window exists
local function Greet()
    Sync()
    if not S.on then return end
    local state = Peers()
    local peers = Established()
    for i = 1, table.getn(peers) do
        local id = peers[i].id
        if not state.capable[id] then
            local tries = state.tries[id] or 0
            if tries < 2 then
                state.tries[id] = tries + 1
                SendHello(id, false)
            end
        end
    end
end

local function Discover(gui)
    while Up('lobbyComm') and Up('GUI') == gui and not IsDestroyed(gui) do
        local ok, err = pcall(Greet)
        if not ok then WarnOnce(err) end
        WaitSeconds(3)
    end
end

----------------------------------------------------------------------------
-- The lobby's functions
----------------------------------------------------------------------------

local function AfterCreateUI()
    if WrapperActive() then return end
    InstallGameOptions()
    Sync()
    local gui = Up('GUI')
    if gui then ForkThread(Discover, gui) end
end

-- FAF's "Hide default options" checkbox is a local of CreateUI: it is caught as it is made
local function CatchCheckbox()
    local UIUtil = import('/lua/ui/uiutil.lua')
    local make = UIUtil.CreateCheckbox
    if type(make) ~= 'function' then return function() end end
    S.captured.hideDefault = nil
    local catcher = function(parent, path, label, a, b, c, d)
        local box = make(parent, path, label, a, b, c, d)
        if type(label) == 'string' and string.find(label, 'Hide default options', 1, true) then
            S.captured.hideDefault = box
        end
        return box
    end
    UIUtil.CreateCheckbox = catcher
    return function()
        if UIUtil.CreateCheckbox == catcher then UIUtil.CreateCheckbox = make end
    end
end

-- FAF's column labels (Color, Faction, Team...) are locals of CreateSlotsUI, parented to the
-- panel and placed by the label group's AddChild: they are caught as they are added
local function CatchColumns()
    local okI, ColumnLayout = pcall(function() return import('/lua/ui/controls/columnlayout.lua').ColumnLayout end)
    S.captured.columns = {}
    if not okI or type(ColumnLayout) ~= 'table' then return function() end end
    local add = ColumnLayout.AddChild
    if type(add) ~= 'function' then return function() end end
    local list = S.captured.columns
    local catcher = function(self, control)
        add(self, control)
        local gui = Up('GUI')
        if gui and self == gui.labelGroup and table.getn(list) < 32 then
            table.insert(list, { control = control, column = self.numChildren })
        end
    end
    ColumnLayout.AddChild = catcher
    return function()
        if ColumnLayout.AddChild == catcher then ColumnLayout.AddChild = add end
    end
end

local function OnCreateUI(maxPlayers)
    local okC, release = pcall(CatchCheckbox)
    local okL, releaseL = pcall(CatchColumns)
    S.orig.CreateUI(maxPlayers)
    if okC then pcall(release) end
    if okL then pcall(releaseL) end
    local ok, err = pcall(AfterCreateUI)
    if not ok then WarnOnce(err) end
end

-- the lobby's option list, on every player's lobby. It is also refreshed when a player who is
-- not the host changes their UI mods (the lobby's mod manager does not call OnModsChanged then).
local function AfterRefresh()
    if WrapperActive() then return end
    Sync()
    RefreshChanges()
end

local function OnRefreshOptionDisplayData(scenarioInfo)
    Repair()
    if FilterSafe() then
        local gui = Up('GUI')
        local top = gui and gui.OptionContainer and gui.OptionContainer.top
        WithVisibleOptions(S.orig.RefreshOptionDisplayData, scenarioInfo)
        local okG, errG = pcall(GroupOptions, scenarioInfo, top)
        if not okG then WarnOnce(errG) end
    else
        S.orig.RefreshOptionDisplayData(scenarioInfo)
    end
    local ok, err = pcall(AfterRefresh)
    if not ok then WarnOnce(err) end
end

local function AfterModsChanged()
    Repair()
    if WrapperActive() then return end
    Sync()
    RefreshGameOptions()
    RefreshChanges()
end

local function OnModsChanged(simMods, UIMods, ignoreRefresh)
    S.orig.OnModsChanged(simMods, UIMods, ignoreRefresh)
    local ok, err = pcall(AfterModsChanged)
    if not ok then WarnOnce(err) end
end

local WRAPPERS = {
    CreateUI = OnCreateUI,
    OnModsChanged = OnModsChanged,
    RefreshOptionDisplayData = OnRefreshOptionDisplayData,
}

--- Called once per load of lobby.lua, before the first Catch.
function Setup(registry, env)
    R = registry
    lobby = env
    S = {
        src = { ImportModAIOptions = rawget(env, 'ImportModAIOptions') },
        orig = {},          -- the functions the wrappers call (FAF's, unless a test swaps them)
        caught = {},
        ups = {},
        anchor = {},        -- the values last put into lobby locals (SetUp)
        warned = {},
        api = {},
        on = false,         -- the games are running in the lobby window `gui`
        gui = nil,
        root = nil,         -- the games folder of the copy in use
        peers = { comm = false },
        keyboard = { chat = false },
        swap = nil,         -- the full option list while a filtered one stands in for it
        map = nil,          -- the Game Options window's RefreshOptions
        mapOptions = nil,   -- the current map's own options: { file, list }
        baseKeys = nil,
        wrapperSeen = false,
        inited = {},        -- layout.lua given the context
        applied = nil,      -- the lobby window the lobby changes were made in
        captured = {},      -- FAF controls caught while CreateUI runs
    }
    S.context = {
        lobby = env,
        Up = Up,
        SetUp = SetUp,
        LobbyCall = LobbyCall,
        WarnOnce = WarnOnce,
        Chat = Chat,
        IsOn = function() return S.on end,
        IsHost = IsHost,
        captured = S.captured,
        BorrowKeyboard = BorrowKeyboard,
        ReturnKeyboard = ReturnKeyboard,
        registry = registry,
        Module = Module,
    }
    DefineApi()
end

--- Returns the function to store under `name` instead of `fn`, or nil to keep `fn`.
function Catch(name, fn)
    S.caught[name] = true
    S.src[name] = fn
    if name == 'InitLobbyComm' then
        local handlers = UpvalueOf(fn, 'MessageHandlers')
        if type(handlers) == 'table' then
            InstallHandlers(handlers)
        else
            WARN(TAG .. "the lobby's message handlers were not found: no games with other players")
        end
        if not S.caught.CreateUI then
            WARN(TAG .. 'the lobby has no CreateUI: no Minigames button')
        end
        return nil
    end
    local wrapper = WRAPPERS[name]
    if wrapper then
        S.orig[name] = fn
        return wrapper
    end
    return nil
end

--- True when every function in Wants has been caught.
function Done()
    for name in Wants do
        if not S.caught[name] then return false end
    end
    return true
end

--- For tests: this file's state, and a lobby local read the way this file reads it.
function State() return S end
function Local(name) return Up(name) end
