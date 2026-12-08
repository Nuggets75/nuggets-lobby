-- Test helpers: players in one lobby, each in its own FA front-end state (fa.lua), joined by
-- a fake network that delivers lobby messages the way lobby.lua's DataReceived does.
--
-- kinds:
--   'mod'          FAF lobby + installed mods incl. the Nuggets Lobby UI mod
--   'wrapper-old'  the launch wrapper as published on GitHub (hook appended, games at /nuggetslobby)
--   'wrapper-new'  the launch wrapper with this change's games folder
--   'both'         the launch wrapper (published) AND the UI mod installed and ticked
--   'installed'    FAF lobby + the UI mod installed but not ticked (unless opts.selected ticks it)
--   'stock'        FAF lobby + the fixture mods, no Nuggets Lobby

FA_HARNESS = FA_HARNESS or '.'
dofile(FA_HARNESS .. '/fa.lua')

T = '/tmp/nltest'
VER = VER or 'rel'
local FA_DIR = { rel = '/tmp/vfs-rel', dev = '/tmp/vfs-dev' }

FAILS = 0
function Check(cond, what)
    if cond then
        print('  ok    ' .. what)
    else
        FAILS = FAILS + 1
        print('  FAIL  ' .. what)
    end
end
function Done()
    local ugly = rawget(_G, 'FA_UGLY_NUMBERS')
    if ugly and table.getn(ugly) > 0 then
        for i = 1, math.min(5, table.getn(ugly)) do print('  long decimals shown: ' .. ugly[i]) end
        FAILS = FAILS + 1
    end
    if FAILS > 0 then
        print(FAILS .. ' FAILED')
        os.exit(1)
    end
    print('all passed')
end

-- every Lua function in a table (one level), for finding lobby locals
local function Functions(env)
    local list = {}
    for k, v in pairs(env) do
        if type(v) == 'function' then table.insert(list, v) end
    end
    return list
end

--- Sets a local of lobby.lua (an upvalue shared by its functions).
function SetLobbyLocal(lobby, name, value)
    local n = 0
    for _, fn in ipairs(Functions(lobby)) do
        local i = 1
        while true do
            local un = debug.getupvalue(fn, i)
            if un == nil then break end
            if un == name then
                debug.setupvalue(fn, i, value)
                n = n + 1
            end
            i = i + 1
        end
    end
    return n
end

function GetLobbyLocal(lobby, name)
    for _, fn in ipairs(Functions(lobby)) do
        local i = 1
        while true do
            local un, v = debug.getupvalue(fn, i)
            if un == nil then break end
            if un == name then return v, true end
            i = i + 1
        end
    end
    return nil, false
end

--- The lobby's MessageHandlers table.
function Handlers(P)
    local h = GetLobbyLocal(P.lobby, 'MessageHandlers')
    if h == nil then
        -- not an upvalue of a top-level function: InitLobbyComm's closures hold it
        local fn = rawget(P.lobby, 'InitLobbyComm')
        local i = 1
        while true do
            local un, v = debug.getupvalue(fn, i)
            if un == nil then break end
            if un == 'MessageHandlers' then return v end
            i = i + 1
        end
    end
    return h
end

----------------------------------------------------------------------------
-- fake controls: enough for the lobby code of the mod and the wrapper
----------------------------------------------------------------------------

function FakeControl(label)
    local c = { label = label, hidden = false }
    function c:Destroy() rawset(self, '_destroyed', true) end
    function c:Hide() self.hidden = true end
    function c:Show() self.hidden = false end
    function c:AbandonFocus() self.focus = false end
    function c:AcquireFocus() self.focus = true end
    function c:AcquireKeyboardFocus() self.keyboard = true end
    function c:AbandonKeyboardFocus() self.keyboard = false end
    return c
end

----------------------------------------------------------------------------
-- network
----------------------------------------------------------------------------

NET = { players = {}, byId = {}, log = {}, delay = 0.05 }

local function Copy(v)
    if type(v) ~= 'table' then return v end
    local t = {}
    for k, x in pairs(v) do t[Copy(k)] = Copy(x) end
    return t
end

local function Deliver(P, from, data)
    if P.gone or not P.connected[from.id] then return end
    data.SenderID = from.id
    data.SenderName = from.name
    table.insert(NET.log, { from = from.name, to = P.name, type = data.Type })
    local h = Handlers(P)
    local handler = h[data.Type]
    if not handler then
        P.G.WARN('Unknown message type: ' .. tostring(data.Type))
        return
    end
    local ok, err = pcall(function()
        if not handler.Accept or handler.Accept(data) then handler.Handle(data) end
    end)
    if not ok then
        P.errors = P.errors + 1
        print('HANDLER ERROR at ' .. P.name .. ': ' .. tostring(err))
    end
end

local function MakeComm(P)
    local comm = { id = P.id }
    function comm:GetPeers()
        local list = {}
        for _, Q in ipairs(NET.players) do
            if Q ~= P and not Q.gone and P.connected[Q.id] then
                table.insert(list, { id = Q.id, name = Q.name, status = 'Established' })
            end
        end
        return list
    end
    function comm:SendData(peerId, data)
        local Q = NET.byId[peerId]
        if not Q then error('no peer ' .. tostring(peerId)) end
        local copy = Copy(data)
        ForkThread(function() WaitSeconds(NET.delay) Deliver(Q, P, copy) end)
    end
    function comm:BroadcastData(data)
        for _, Q in ipairs(NET.players) do
            if Q ~= P then self:SendData(Q.id, data) end
        end
    end
    function comm:IsHost() return P.host end
    function comm:GetLocalPlayerName() return P.name end
    return comm
end

----------------------------------------------------------------------------
-- players
----------------------------------------------------------------------------

local MOD_UID = 'nuggets-lobby-v7'

function Mounts(kind, opts)
    local m = { { '/', FA_DIR[VER] } }
    if kind == 'mod' or kind == 'both' or kind == 'installed' then
        table.insert(m, { '/mods/', T .. '/mods' })
    elseif kind == 'real' then
        table.insert(m, { '/mods/', T .. '/mods-real' })
    elseif kind == 'two' then
        table.insert(m, { '/mods/', T .. '/mods-two' })
    elseif kind == 'stock' then
        table.insert(m, { '/mods/', T .. '/mods-stock' })
    end
    if kind == 'wrapper-old' or kind == 'wrapper-new' or kind == 'both' or kind == 'wrapper-cur' then
        local hook = 'wrapper-'
        if kind == 'wrapper-cur' then hook = 'wrapper-cur-' end
        table.insert(m, { '/lua/ui/lobby/', T .. '/' .. hook .. VER .. '/lua/ui/lobby' })
        table.insert(m, { '/lua/ui/dialogs/', T .. '/' .. hook .. VER .. '/lua/ui/dialogs' })
        local games = 'games-old'
        if kind == 'wrapper-new' or kind == 'wrapper-cur' then games = 'games-new' end
        table.insert(m, { '/nuggetslobby/', T .. '/' .. games })
    end
    return m
end

--- A player in the lobby. opts: selected = set of ticked mod uids (default: the UI mod and
--- testui), order = list of uids (AllMods iteration order), host = true, echo = true
function NewPlayer(name, kind, opts)
    opts = opts or {}
    local P = { name = name, kind = kind, id = 'peer-' .. name, host = opts.host or false,
                connected = {}, errors = 0 }
    P.G = FA_NewClient(name, Mounts(kind, opts), opts.echo)
    local sel = opts.selected
    if sel == nil then
        sel = { ['testui-uid'] = true }
        if kind == 'mod' or kind == 'both' then sel[MOD_UID] = true end
    end
    P.G.SetPreference('active_mods', sel)
    -- modules that build UI as they load (the main menu): stand-ins, the lobby tests need none
    for _, path in ipairs({ '/lua/ui/menus/main.lua', '/lua/maui/effecthelpers.lua' }) do
        P.G.__modules[path] = FA_STUB(path)
    end
    if opts.order then
        local all = P.G.import('/lua/mods.lua').AllMods()
        setmetatable(all, { __fa_order = opts.order })
    end
    P.lobby = P.G.import('/lua/ui/lobby/lobby.lua')
    table.insert(NET.players, P)
    NET.byId[P.id] = P
    return P
end

function Connect(A, B)
    A.connected[B.id] = true
    B.connected[A.id] = true
end

function ConnectAll()
    for _, A in ipairs(NET.players) do
        for _, B in ipairs(NET.players) do
            if A ~= B then A.connected[B.id] = true end
        end
    end
end

--- The UI mod's lobby code in this player's state (nil if not loaded).
function ModCode(P)
    local R = rawget(P.G, 'NuggetsLobbyMod')
    if type(R) ~= 'table' then return nil end
    return R.code
end

--- Opens the lobby window: the lobby's own CreateUI is swapped for one that sets GUI and
--- lobbyComm (the real one needs the engine), then the lobby's CreateUI (wrappers and all)
--- runs. Button creation goes through fake UIUtil/LayoutHelpers functions.
function OpenLobby(P)
    local gui = FakeControl('GUI')
    gui.panel = FakeControl('panel')
    gui.LobbyOptions = FakeControl('Settings')
    gui.chatEdit = FakeControl('chatEdit')
    P.gui = gui
    P.comm = MakeComm(P)
    local UIUtil = P.G.import('/lua/ui/uiutil.lua')
    UIUtil.CreateButtonWithDropshadow = function(parent, path, label)
        local b = FakeControl(label)
        P.buttons = P.buttons or {}
        table.insert(P.buttons, b)
        return b
    end
    local LH = P.G.import('/lua/maui/layouthelpers.lua')
    LH.LeftOf = function() end
    local chat = {}
    P.chat = chat
    rawset(P.lobby, 'AddChatText', function(text) table.insert(chat, text) end)
    -- the lobby's real CreateUI needs the engine; this stands in for it
    local function FakeCreateUI(maxPlayers)
        SetLobbyLocal(P.lobby, 'GUI', gui)
        SetLobbyLocal(P.lobby, 'lobbyComm', P.comm)
        SetLobbyLocal(P.lobby, 'localPlayerName', P.name)
        SetLobbyLocal(P.lobby, 'hostID', 'peer-host')
        P.fakeCreateUIRan = true
    end
    local code = ModCode(P)
    if code and code.State().orig.CreateUI then
        code.State().orig.CreateUI = FakeCreateUI
    end
    if P.kind == 'wrapper-old' or P.kind == 'wrapper-new' or P.kind == 'both' or P.kind == 'wrapper-cur' then
        -- the hook's CreateUI wraps whatever CreateUI was (its upvalue oldCreateUI)
        local fn = rawget(P.lobby, 'CreateUI')
        local i = 1
        while true do
            local un, v = debug.getupvalue(fn, i)
            if un == nil then break end
            if un == 'oldCreateUI' then
                if P.kind ~= 'both' then debug.setupvalue(fn, i, FakeCreateUI) end
            end
            i = i + 1
        end
    end
    if P.kind == 'stock' then
        rawset(P.lobby, 'CreateUI', FakeCreateUI)
    end
    if P.kind == 'installed' or P.kind == 'two' or P.kind == 'real' then
        ModCode(P).State().orig.CreateUI = FakeCreateUI
    end
    P.lobby.CreateUI(16)
    return gui
end

function MinigamesButton(P)
    return P.gui and P.gui.NuggetsMinigamesButton
end

function Warnings(P, text)
    local list = {}
    for _, line in ipairs(P.G.FA_LOG) do
        if string.sub(line, 1, 8) == 'WARNING:' and (text == nil or string.find(line, text, 1, true)) then
            table.insert(list, line)
        end
    end
    return list
end

function Count(list) return table.getn(list) end

--- Writes every visible control to /tmp/nltest/ui-<tag>.lua for render.py (via snap2json.lua).
function FA_Dump(G, tag)
    local snap = FA_Snapshot(G)
    local out = io.open(string.format('/tmp/nltest/ui-%s.lua', tag), 'w')
    out:write('return {\n')
    for _, s in ipairs(snap) do
        if not s.hidden and s.w and s.h and s.w > 0 and s.h > 0 then
            local function q(v) return v == nil and 'nil' or string.format('%q', tostring(v)) end
            local uv = s.uv and string.format('{%s,%s,%s,%s}', s.uv[1], s.uv[2], s.uv[3], s.uv[4]) or 'nil'
            local items = 'nil'
            if s.items then
                local parts = {}
                for i, it in ipairs(s.items) do parts[i] = string.format('%q', tostring(it)) end
                items = '{' .. table.concat(parts, ',') .. '}'
            end
            out:write(string.format('{kind=%s,x=%s,y=%s,w=%s,h=%s,d=%s,tex=%s,color=%s,uv=%s,text=%s,size=%s,font=%s,alpha=%s,items=%s},\n',
                q(s.kind), s.x, s.y, s.w, s.h, s.d or 0, q(s.tex), q(s.color), uv, q(s.text), q(s.size), q(s.font), q(s.alpha), items))
        end
    end
    out:write('}\n')
    out:close()
end
