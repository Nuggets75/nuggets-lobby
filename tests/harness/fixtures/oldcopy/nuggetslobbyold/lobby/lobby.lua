-- Nuggets Lobby (UI mod): what the mod adds to the FAF lobby.
--
-- Loaded by lua/AI/LobbyOptions/lobbyoptions.lua while the lobby's lobby.lua loads. Catch() is
-- handed each lobby function named in Wants as lobby.lua defines it and returns the function to
-- use instead (or nil to keep it).
--
-- The same features as the lobby code of the Nuggets Lobby launch wrapper, and the same lobby
-- messages, so players with either one play together:
--   options  the lobby's option list and the Game Options window show only the options of mods
--            in use (the host's sim mods and your UI mods). Display only.
--   games    a Minigames button next to Settings (games\ in this mod). Players who have it find
--            each other with a NuggetsLobbyHello message: each connected player is greeted at
--            most twice, and a stock lobby drops it with one "Unknown message type" warning per
--            greeting. The games then talk over NuggetsMinigames and NuggetsLiarsDice messages.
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

-- the lobby's option list, on every player's lobby
local function OnRefreshOptionDisplayData(scenarioInfo)
    Repair()
    if FilterSafe() then
        WithVisibleOptions(S.orig.RefreshOptionDisplayData, scenarioInfo)
    else
        S.orig.RefreshOptionDisplayData(scenarioInfo)
    end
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
-- Players who have the games
----------------------------------------------------------------------------

-- capable[id]: that player runs this lobby (mod or launch wrapper); minigames[id] / liarsdice[id]:
-- ... with those games. Reset for every lobby connection.
local function Peers()
    local comm = Up('lobbyComm')
    if S.peers.comm ~= comm then
        S.peers = { comm = comm, capable = {}, minigames = {}, liarsdice = {}, tries = {} }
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

local function SendHello(peerId, reply)
    local comm = Up('lobbyComm')
    if not comm then return end
    local msg = {
        Type = 'NuggetsLobbyHello',
        Version = HELLO_VERSION,
        Reply = reply,
        Minigames = HasFile(S.root .. 'minigames/main.lua'),
        LiarsDice = HasFile(S.root .. 'liarsdice/table.lua'),
    }
    local ok, err = pcall(function() comm:SendData(peerId, msg) end)
    if not ok then WarnOnce('hello to ' .. tostring(peerId) .. ' failed: ' .. tostring(err)) end
end

-- { { id = peerId, name = playerName }, ... } of connected players with the games of `kind`
local function PeerList(kind)
    local list = {}
    if not S.on then return list end
    local state = Peers()
    local peers = Established()
    for i = 1, table.getn(peers) do
        local peer = peers[i]
        if state.capable[peer.id] and state[kind][peer.id] then
            table.insert(list, { id = peer.id, name = peer.name })
        end
    end
    return list
end

-- sends `payload` as a `msgType` message to the players named in `names` (a list), or to every
-- player with the games of `kind` when `names` is nil
local function SendTo(msgType, kind, payload, names)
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
            local ok, err = pcall(function() comm:SendData(peer.id, { Type = msgType, Payload = payload }) end)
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
end

----------------------------------------------------------------------------
-- The keyboard, lent to Snake
--
-- The lobby keeps the keyboard on its chat box: when the box loses it, it takes it straight
-- back. Snake borrows it for a run: the box's take-back is switched off, `control` takes the
-- keyboard, and returning restores both.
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
    control:AcquireKeyboardFocus(true)
    return true
end

local function ReturnKeyboard(control)
    local state = KeyboardState()
    if state.control == nil or state.control ~= control then return end
    state.control = nil
    if not IsDestroyed(control) then control:AbandonKeyboardFocus() end
    if state.chat ~= nil and not IsDestroyed(state.chat) then
        state.chat.OnLoseKeyboardFocus = state.handler
        state.chat:AcquireFocus()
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

local function Enable(copy)
    S.on = true
    S.root = copy.location .. '/games/'
    AddButton()
    LOG(TAG .. 'on in this lobby, games from ' .. S.root)
end

local function Disable()
    CloseGames()
    S.on = false
    RemoveButton()
    LOG(TAG .. 'switched off in this lobby')
end

-- brings the lobby in line with the mod manager
local function Sync()
    local copy = nil
    local gui = Up('GUI')
    if gui and not IsDestroyed(gui) and not WrapperActive() then copy = SelectedCopy() end
    if copy and not S.on then
        Enable(copy)
    elseif not copy and S.on then
        Disable()
    end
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
    -- a new lobby window: nothing of this mod is in it yet
    S.on = false
    local gui = Up('GUI')
    Sync()
    if gui then ForkThread(Discover, gui) end
end

local function OnCreateUI(maxPlayers)
    S.orig.CreateUI(maxPlayers)
    local ok, err = pcall(AfterCreateUI)
    if not ok then WarnOnce(err) end
end

local function AfterModsChanged()
    Repair()
    if WrapperActive() then return end
    Sync()
    RefreshGameOptions()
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
        warned = {},
        api = {},
        on = false,         -- the games are running in this lobby window
        root = nil,         -- the games folder of the copy in use
        peers = { comm = false },
        keyboard = { chat = false },
        swap = nil,         -- the full option list while a filtered one stands in for it
        map = nil,          -- the Game Options window's RefreshOptions
        baseKeys = nil,
        wrapperSeen = false,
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

-- test marker: this is the older copy
OLDCOPY = true
