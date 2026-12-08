-- The lobby's real CreateUI on a fake engine (fakeui.lua), hosting Seton's Clutch, with the UI
-- mod on: no errors, and the controls end up where the mockups put them. Writes a snapshot of
-- every control to /tmp/nltest/ui-<W>x<H>.json for the renderer.
--   lua5.1 -e "FA_HARNESS='.'; W=1920; H=1080; HOST=true" t_ui.lua
dofile(FA_HARNESS .. '/tlib.lua')
dofile(FA_HARNESS .. '/fakeui.lua')

W = W or 1920
H = H or 1080
if HOST == nil then HOST = true end
local KIND = KIND or 'mod'

local P = { name = 'Nuggets', kind = KIND, id = 'peer-Nuggets', host = HOST, connected = {}, errors = 0 }
local mounts = Mounts(KIND)
table.insert(mounts, { '/maps/', '/tmp/nltest-maps/maps' })
P.G = FA_NewClient('Nuggets', mounts, rawget(_G, 'ECHO'))
local G = P.G
G.doscript('/lua/system/trashbag.lua')
G.SetPreference('active_mods', SELECTED or { ['nuggets-lobby-v7'] = true })
G.SetPreference('profile.profiles.1.LobbyChangelog', 999999) -- changelog seen
if UISCALE then G.SetPreference('profile.profiles.1.options.ui_scale', UISCALE) end
G.SetPreference('profile.profiles.1.LastScenario', '/maps/scmp_009/scmp_009_scenario.lua')
if ONE_COLUMN then G.SetPreference('profile.profiles.1.NuggetsLobby_OneColumn', true) end
for _, path in ipairs({ '/lua/ui/menus/main.lua', '/lua/maui/effecthelpers.lua' }) do
    G.__modules[path] = FA_STUB(path)
end
FA_FakeUI(G, W, H)
-- FA lets code index nil (gamedata.lua does)
do
    local mt = debug.getmetatable(nil) or {}
    rawset(mt, '__index', function() return nil end)
    debug.setmetatable(nil, mt)
    -- numbers too: every Bitmap's LazyVar Destroy indexes its 0 colour
    local nm = debug.getmetatable(0) or {}
    rawset(nm, '__index', function() return nil end)
    debug.setmetatable(0, nm)
end

-- engine values and functions the lobby's UI code uses (found by running it)
G.__language = 'us'
G.__installedlanguages = { { text = 'us', key = 'us' } }
G.GetOptions = function(key) if key == 'ui_scale' then return UISCALE or 1 end return nil end
local function noop() end
for _, name in ipairs({ 'SelectUnits', 'GetVolume', 'SetWindowedLobby', 'GpgNetSend', 'SetFrontEndData', 'StartSyncReplaySession',
                        'SessionRequestPause', 'IN_AddKeyMapTable', 'IN_RemoveKeyMapTable', 'IN_ClearKeyMap',
                        'AddInputCapture', 'RemoveInputCapture', 'SetCursor', 'ConExecute', 'SetFocusArmy' }) do
    if rawget(G, name) == nil then G[name] = noop end
end
-- DBGCOLOR
if rawget(_G,'DBGCOLOR') then local B = G.moho.bitmap_methods; local o = B.InternalSetSolidColor; B.InternalSetSolidColor = function(self, c) if type(c) ~= 'string' then print('SOLIDCOLOR ' .. type(c) .. ' ' .. tostring(c) .. '\n' .. debug.traceback()) end return o(self, c) end end
local okImport, lobbyOrErr = pcall(G.import, '/lua/ui/lobby/lobby.lua')
if not okImport then print('IMPORT ERROR ' .. tostring(lobbyOrErr)) os.exit(1) end
local lobby = lobbyOrErr
P.lobby = lobby

local function Try(label, fn)
    local ok, err = xpcall(fn, debug.traceback)
    if not ok then
        print('ERROR in ' .. label .. ': ' .. tostring(err))
        for _, l in ipairs(G.FA_LOG) do if string.find(l, 'WARNING') then print('   ' .. string.sub(l, 1, 300)) end end
        os.exit(1)
    end
end

Try('CreateLobby', function()
    lobby.CreateLobby('UDP', 0, 'Nuggets', nil, nil, G.GetFrame(0), function() end, true)
end)
local comm = GetLobbyLocal(lobby, 'lobbyComm')
Try('HostGame', function()
    if HOST then
        lobby.HostGame('test', '/maps/scmp_009/scmp_009_scenario.lua', false)
        comm:Hosting()
    else
        -- a player joining: the host's game state arrives, then the lobby builds its window
        comm._host = false
        SetLobbyLocal(lobby, 'hostID', 'peer-host')
        SetLobbyLocal(lobby, 'localPlayerID', 'peer-Nuggets')
        local info = GetLobbyLocal(lobby, 'gameInfo')
        info.GameOptions.ScenarioFile = '/maps/scmp_009/scmp_009_scenario.lua'
        -- the host's game options (FAF's defaults), as its game state brings them
        local opts = G.import('/lua/ui/lobby/lobbyoptions.lua')
        for _, list in ipairs({ opts.globalOpts, opts.teamOptions, opts.AIOpts }) do
            for _, o in ipairs(list or {}) do
                local v = o.values and o.values[o.default or 1]
                if v ~= nil then
                    if type(v) == 'table' then v = v.key end
                    if info.GameOptions[o.key] == nil then info.GameOptions[o.key] = v end
                end
            end
        end
        lobby.CreateUI(16)
        lobby.RefreshOptionDisplayData()
    end
end)
FA_RUN(1)
Try('UpdateGame', function()
    local upd = GetLobbyLocal(lobby, 'UpdateGame')
    upd()
end)
FA_RUN(1)

local warnings = {}
for _, l in ipairs(G.FA_LOG) do
    if string.find(l, 'WARNING') then table.insert(warnings, l) end
end
for _, l in ipairs(warnings) do print('  warn: ' .. string.sub(l, 1, 400)) end
Check(table.getn(FA_THREAD_ERRORS) == 0, 'no thread errors')
Check(Count(Warnings(P, '[NuggetsLobby]')) == 0, 'no warnings from the mod')

local GUI = GetLobbyLocal(lobby, 'GUI')
P.GUI = GUI
_G.P = P
_G.GUI = GUI

-- what the mod did
for _, l in ipairs(G.FA_LOG) do
    if string.find(l, '[NuggetsLobby]', 1, true) then print('  log: ' .. string.sub(l, 1, 200)) end
end
local okLayout, layout = pcall(G.import, '/mods/nuggetslobby/lobby/layout.lua')
local wide = okLayout and layout.IsWide()
local function Pos(c) return c.Left() - GUI.panel.Left(), c.Top() - GUI.panel.Top(), c.Width(), c.Height() end
if EXPECT_WIDE == false then
    Check(not wide, 'small screen: FAF layout stays')
    Check(GUI.panel.Width() == math.floor(1024 * (UISCALE or 1)), 'panel stays 1024 wide (' .. tostring(GUI.panel.Width()) .. ')')
else
    Check(wide, 'the wider lobby applied')
    local sc = UISCALE or 1
    local pw = math.floor(1560 * sc)
    local ph = math.floor(832 * sc)
    Check(math.abs(GUI.panel.Width() - pw) <= 1 and math.abs(GUI.panel.Height() - ph) <= 1,
        'panel ' .. pw .. 'x' .. ph .. ' (' .. GUI.panel.Width() .. 'x' .. GUI.panel.Height() .. ')')
    Check(math.abs(GUI.panel.Left() - (W - pw) / 2) <= 1, 'panel centered (' .. GUI.panel.Left() .. ')')
    Check(GUI.panel._fc.alpha == 0, 'FAF\'s panel texture invisible')
    Check(GUI.panelWideLeft._fc.alpha == 0 and GUI.panelWideRight._fc.alpha == 0, 'FAF\'s 768 px side pieces invisible')
    local cx0, cy0, cw0, ch0 = Pos(GUI.chatPanel)
    Check(cx0 == math.floor(11 * sc) and cw0 == math.floor(478 * sc) and ch0 == math.floor(309 * sc), 'chat FAF\'s width, 64 px taller (' .. cw0 .. 'x' .. ch0 .. ')')
    local ox0, oy0, ow0, oh0 = Pos(GUI.observerPanel)
    Check(math.abs(oy0 + oh0 - cy0 - ch0) <= 1, 'observers down to the chat\'s bottom (' .. oh0 .. ')')
    Check(GUI.slots[1].name.Width() == math.floor(257 * sc), 'the Nickname bar keeps FAF\'s width (' .. GUI.slots[1].name.Width() .. ')')
    local s1 = GUI.slots[1]
    local gaps = {}
    local fields = { 'ratingText', 'numGamesText', 'name', 'color', 'faction', 'team', 'CPUGroup', 'pingGroup', 'ready' }
    local okOrder = true
    for i = 2, table.getn(fields) do
        local a, b = s1[fields[i - 1]], s1[fields[i]]
        if b.Left() <= a.Left() then okOrder = false end
        table.insert(gaps, tostring(b.Left() - a.Left()))
    end
    print('  column steps: ' .. table.concat(gaps, ' '))
    Check(okOrder, 'slot columns in FAF\'s order, spread out')
    Check(math.abs(s1.ready.Left() - s1.Left() - math.floor((749 + 148) * sc)) <= 1, 'Ready at the slots\' right end')
    local x, y, w, h = Pos(GUI.mapPanel)
    print(string.format('  map %d,%d %dx%d', x, y, w, h))
    local mx, my, mw = Pos(GUI.mapView)
    print(string.format('  mapView %d,%d %d', mx, my, mw))
    local sx, sy, sw2 = Pos(GUI.slots[1])
    print(string.format('  slot1 %d,%d w%d   name w%d', sx, sy, sw2, GUI.slots[1].name.Width()))
    Check(x > sx + sw2, 'map right of the slots')
    Check(math.abs(x - (sx + sw2) - math.floor(10 * sc)) <= 2, 'map 10 px right of the slots (' .. (x - sx - sw2) .. ')')
    local ox, oy, ow, oh = Pos(GUI.optionsPanel)
    print(string.format('  options %d,%d %dx%d', ox, oy, ow, oh))
    Check(oy > y + h, 'options below the map')
    Check(oy >= sy + 16 * math.floor(22 * sc) - 2, 'options below the slots')
    local cx, cy, cw, ch = Pos(GUI.chatPanel)
    print(string.format('  chat %d,%d %dx%d', cx, cy, cw, ch))
    local bx, by, bw, bh = Pos(GUI.launchGameButton)
    print(string.format('  launch %d,%d %dx%d', bx, by, bw, bh))
    for _, n in ipairs({ 'restrictedUnitsOrPresetsBtn', 'gameoptionsButton', 'patchnotesButton', 'loadButton' }) do
        if GUI[n] then
            local a, b, c, d = Pos(GUI[n])
            print(string.format('  %s %d,%d %dx%d hidden=%s', n, a, b, c, d, tostring(GUI[n]:IsHidden())))
        end
    end
    -- options: FAF's container shows rows in 2 columns (1 in the one-column view)
    local rows = GUI.OptionDisplay or {}
    local xs = {}
    for _, r in ipairs(rows) do xs[r.Left()] = (xs[r.Left()] or 0) + 1 end
    local ncol = 0
    for k, v in pairs(xs) do ncol = ncol + 1; print('  option column x=' .. (k - GUI.panel.Left()) .. ' rows=' .. v) end
    if ONE_COLUMN then
        Check(ncol == 1, 'options in one column')
    else
        Check(ncol == 2, 'options in two columns')
    end
end

-- snapshot for the renderer
local snap = FA_Snapshot(G)
local out = io.open(string.format('/tmp/nltest/ui-%dx%d-%s.lua', W, H, HOST and 'host' or 'client'), 'w')
if out then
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

