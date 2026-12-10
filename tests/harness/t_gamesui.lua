-- The lobby games' windows on the fake engine: two (or more) players whose lobby is a stand-in
-- that routes NuggetsGame messages between them. Writes snapshots for render.py.
--   lua5.1 -e "FA_HARNESS='.'; VER='rel'" t_gamesui.lua
dofile(FA_HARNESS .. '/tlib.lua')
dofile(FA_HARNESS .. '/fakeui.lua')
W, H = W or 1920, H or 1080

do
    local mt = debug.getmetatable(nil) or {}
    rawset(mt, '__index', function() return nil end)
    debug.setmetatable(nil, mt)
    local nm = debug.getmetatable(0) or {}
    rawset(nm, '__index', function() return nil end)
    debug.setmetatable(0, nm)
end

GPLAYERS = {}
local present = {}

local function Peers(me, game)
    local list = {}
    for _, Q in ipairs(GPLAYERS) do
        if Q.name ~= me and present[Q.name] then table.insert(list, { id = 'peer-' .. Q.name, name = Q.name }) end
    end
    return list
end

function GamePlayer(name)
    local P = { name = name, chat = {}, sent = 0 }
    local mounts = { { '/', '/tmp/vfs-' .. (VER == 'dev' and 'dev' or 'rel') }, { '/nuggetslobby/', '/tmp/nltest/games-new' } }
    P.G = FA_NewClient(name, mounts, rawget(_G, 'ECHO'))
    local G = P.G
    G.doscript('/lua/system/trashbag.lua')
    G.SetPreference('profile.profiles.1.LobbyChangelog', 999999)
    for _, path in ipairs({ '/lua/ui/menus/main.lua', '/lua/maui/effecthelpers.lua' }) do G.__modules[path] = FA_STUB(path) end
    FA_FakeUI(G, W, H)
    G.__language = 'us'
    G.GetOptions = function(key) if key == 'ui_scale' then return 1 end return nil end
    local function noop() end
    for _, n in ipairs({ 'AddInputCapture', 'RemoveInputCapture', 'SetCursor', 'IN_AddKeyMapTable', 'IN_RemoveKeyMapTable' }) do
        if rawget(G, n) == nil then G[n] = noop end
    end
    G.drags = {}
    G.STR_Utf8Len = function(t) return string.len(t) end
    G.Random = function(a, b) if a == nil then return math.random() end return a + math.random() * (b - a) end
    G.volumeSet = {}
    G.SetVolume = function(cat, v) G.volumeSet.cat, G.volumeSet.v = cat, v end
    G.GetVolume = function() return 1 end
    G.STR_Utf8SubString = function(t, i, n) return string.sub(t, i, i + n - 1) end
    G.PostDragger = function(root, key, d) table.insert(G.drags, d) end
    G.CopyToClipboard = function(t) P.clipboard = t return true end
    FA_GuardEngine(G)
    local Group = G.import('/lua/maui/group.lua').Group
    local LH = G.import('/lua/maui/layouthelpers.lua')
    local gui = Group(G.GetFrame(0), 'FakeLobbyGUI')
    LH.FillParent(gui, G.GetFrame(0))
    gui:DisableHitTest()
    P.gui = gui
    local chatEdit = Group(gui, 'chatEdit')
    gui.chatEdit = chatEdit
    local lobby = {
        NuggetsLobby_GUI = function() return gui end,
        NuggetsLobby_MyName = function() return name end,
        NuggetsLobby_Chat = function(text) table.insert(P.chat, text) end,
        NuggetsLobby_GamePeers = function(game) return Peers(name, game) end,
        NuggetsLobby_SendGame = function(game, payload, names)
            local wanted = nil
            if names then wanted = {} for _, n in ipairs(names) do wanted[n] = true end end
            for _, Q in ipairs(GPLAYERS) do
                if Q.name ~= name and present[Q.name] and (wanted == nil or wanted[Q.name]) and present[name] then
                    P.sent = P.sent + 1
                    local function cp(v) if type(v) ~= 'table' then return v end local o = {} for k, x in pairs(v) do o[k] = cp(x) end return o end
                    local copy = cp(payload)
                    if not (DROP and math.random() < DROP) then
                        Q.G.ForkThread(function()
                            Q.G.WaitSeconds(LATENCY or 0.05)
                            local ok, err = pcall(function() Q.G.import('/nuggetslobby/' .. game .. '/net.lua').Receive(name, copy) end)
                            if not ok then print('RECEIVE ERROR ' .. Q.name .. ': ' .. tostring(err)) end
                        end)
                    end
                end
            end
        end,
        NuggetsLobby_LiarsDicePeers = function() return {} end,
        NuggetsLobby_MinigamePeers = function() return {} end,
        NuggetsLobby_SendLiarsDice = function() end,
        NuggetsLobby_SendMinigames = function() end,
        -- as the lobby does it (lobby.lua BorrowKeyboard / ReturnKeyboard): while a game has the
        -- keyboard the chat box does not take it back (P.takeBack false)
        NuggetsLobby_BorrowKeyboard = function(c)
            P.keyboard = c
            P.takeBack = false
            c:AcquireKeyboardFocus(true)
            return true
        end,
        NuggetsLobby_ReturnKeyboard = function(c, lost)
            if P.keyboard ~= c then return end
            P.keyboard = nil
            P.takeBack = true
            P.lastLost = lost
            if not lost then
                c:AbandonKeyboardFocus()
                FA_SetKeyboardFocus(G, chatEdit)
            end
        end,
    }
    G.__modules['/lua/ui/lobby/lobby.lua'] = lobby
    P.lobby = lobby
    present[name] = true
    table.insert(GPLAYERS, P)
    return P
end

function Leave(P) present[P.name] = false end

-- the engine calls OnFrame every frame on controls that asked for it
function Frames(P, dt)
    for _, c in ipairs(P.G.FA_CONTROLS) do
        if not rawget(c, '_destroyed') and c._fc.frameUpdate and c.OnFrame then c.OnFrame(c, dt or 0.05) end
    end
end

-- runs every state's threads and frame updates
function Run(seconds)
    local stop = FA_CLOCK + seconds
    repeat
        FA_RUN(0.05)
        for _, P in ipairs(GPLAYERS) do Frames(P, 0.05) end
    until FA_CLOCK >= stop
end

function Dump(P, tag)
    Frames(P, 0.05)
    local snap = FA_Snapshot(P.G)
    local path = string.format('/tmp/nltest/games-%s.lua', tag)
    local out = io.open(path, 'w')
    out:write('return {\n')
    for _, s in ipairs(snap) do
        if not s.hidden and s.w and s.h and s.w > 0 and s.h > 0 then
            local function q(v) return v == nil and 'nil' or string.format('%q', tostring(v)) end
            out:write(string.format('{kind=%s,x=%s,y=%s,w=%s,h=%s,d=%s,tex=%s,color=%s,text=%s,size=%s,font=%s,alpha=%s},\n',
                q(s.kind), s.x, s.y, s.w, s.h, s.d or 0, q(s.tex), q(s.color), q(s.text), q(s.size), q(s.font), q(s.alpha)))
        end
    end
    out:write('}\n')
    out:close()
    os.execute(string.format('cd %s && lua5.1 snap2json.lua %s > /tmp/nltest/games-%s.json && python3 render.py /tmp/nltest/games-%s.json /tmp/nltest/games-%s.png %d %d', FA_HARNESS, path, tag, tag, tag, W, H))
end

-- the drag the window posted last: move it and release it at x, y
function DragTo(P, x, y)
    local d = table.remove(P.G.drags)
    if not d then return false end
    if d.OnMove then d.OnMove(d, x, y) end
    if d.OnRelease then d.OnRelease(d, x, y) end
    return true
end

function Click(P, x, y)
    local by, first = FA_Mouse(P.G, x, y)
    -- buttons act on release over them
    DragTo(P, x, y)
    return by, first
end

function Errors(P)
    local list = {}
    for _, line in ipairs(P.G.FA_LOG) do
        if string.sub(line, 1, 8) == 'WARNING:' then table.insert(list, line) end
    end
    return list
end
