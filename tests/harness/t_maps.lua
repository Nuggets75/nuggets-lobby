-- The host's map window: maps read in the background, search, filters, preview with markers,
-- choosing a map (the old map's options go), Esc, FAF's window, the keyboard.
--   lua5.1 -e "FA_HARNESS='.'; VER='rel'" t_maps.lua
--   lua5.1 -e "FA_HARNESS='.'; VER='rel'; HOST=false" t_maps.lua   (a player: no map window)
dofile(FA_HARNESS .. '/t_ui.lua')
local G = P.G
local lobby = P.lobby
local function Upv(fn, name)
    local i = 1
    while true do
        local n, v = debug.getupvalue(fn, i)
        if not n then return nil end
        if n == name then return v end
        i = i + 1
    end
end
local info = GetLobbyLocal(lobby, 'gameInfo')
local maps = G.__modules['/mods/nuggetslobby/lobby/maps.lua']
local btn = GUI.gameoptionsButton

if not HOST then
    Check(maps == nil or not btn.NuggetsMaps, 'a player: the button is FAF\'s (Mod Manager), no map window')
    Check(Count(Warnings(P, '[NuggetsLobby]')) == 0, 'no warnings')
    Done()
    return
end

Check(maps ~= nil and btn.NuggetsMaps, 'the host\'s map button is hooked')
Check(btn.label and btn.label._fc.text == 'Change Map', 'it says Change Map')

-- escape handlers: every push has its pop
local esc = G.import('/lua/ui/dialogs/eschandler.lua')
local depth = 0
local push, pop = esc.PushEscapeHandler, esc.PopEscapeHandler
esc.PushEscapeHandler = function(h) depth = depth + 1 return push(h) end
esc.PopEscapeHandler = function() depth = depth - 1 return pop() end

-- the maps are read in the background after the lobby opened
local R = G.NuggetsLobbyMod
FA_RUN(1)
FA_RUN(4)
local cache = R.maps
Check(cache and cache.done and not cache.scanning, 'maps read in the background')
local names = {}
for _, s in ipairs(cache.list) do names[s.name] = (names[s.name] or 0) + 1 end
Check(table.getn(cache.list) == 48, 'the skirmish maps with start positions: 48 (' .. table.getn(cache.list) .. ')')
Check(names['A Campaign'] == nil and names['Broken'] == nil, 'no campaign map, no broken map')
Check(names['Adaptive Test'] == 2, 'both versions of a map are known')
-- FAF's own window gets the list
local ms = G.import('/lua/ui/dialogs/mapselect.lua')
local fafList = Upv(ms.LoadScenarios, 'scenarios')
Check(type(fafList) == 'table' and table.getn(fafList) == 48, 'FAF\'s map window has the list too (no second reading)')

-- open
btn.OnClick(btn, {})
local W = Upv(maps.IsOpen, 'W')
Check(maps.IsOpen() and W ~= nil, 'Change Map opens the map window')
Check(depth == 1, 'its Esc handler pushed')
local chat = GUI.chatEdit
Check(GetLobbyLocal(lobby, 'GUI') and Upv(G.import('/mods/nuggetslobby/lobby/lobby.lua').State, 'S').keyboard.control == W.edit, 'the search box has the keyboard')
Check(table.getn(W.list) == 47, 'list: every map but the older version (' .. table.getn(W.list) .. ')')
Check(W.sel and W.sel.name == "Seton's Clutch", 'the current map is selected (' .. tostring(W.sel and W.sel.name) .. ')')
local sorted = true
for i = 2, table.getn(W.list) do
    if string.upper(W.list[i - 1].name) > string.upper(W.list[i].name) then sorted = false end
end
Check(sorted, 'sorted by name')
local shownSel = false
for _, row in ipairs(W.rows) do if row.scen == W.sel and row.bg._fc.color ~= '00000000' then shownSel = true end end
Check(shownSel, 'the selected map is on screen and marked')
FA_RUN(0.1)
Check(W.preview._fc.texture ~= nil, 'its preview shows after a moment')
FA_RUN(0.5)
local function Used(pool) return W.icons[pool] and W.icons[pool].used or 0 end
print(string.format('  markers: %d mass, %d hydro, %d starts', Used('mass'), Used('hydro'), Used('start')))
Check(Used('mass') > 0 and Used('start') == 8, 'resource points and the 8 start positions drawn')
Check(string.find(W.lines[2]._fc.text or '', 'mass', 1, true) ~= nil, 'resource line: ' .. tostring(W.lines[2]._fc.text))
FA_Dump(G, 'maps-window')

-- search as you type
W.edit:SetText('adap')
W.edit.OnTextChanged(W.edit, 'adap', '')
Check(table.getn(W.list) == 1 and W.sel and W.sel.name == 'Adaptive Test' and W.sel.map_version == 2, 'search "adap": the newest Adaptive Test only')
Check(string.find(W.lines[3]._fc.text or '', 'Own options (3)', 1, true) ~= nil, 'its own options are mentioned: ' .. tostring(W.lines[3]._fc.text))
FA_RUN(0.1)
Check(string.find(string.lower(tostring(W.preview._fc.texture)), 'adaptive_test.v0002', 1, true) ~= nil, 'preview follows the selection')
-- older versions
local oldChip = nil
for _, c in ipairs(G.FA_CONTROLS) do
    if not rawget(c, '_destroyed') and c.label and c.label._fc and c.label._fc.text == 'Older versions' then oldChip = c end
end
oldChip.HandleEvent(oldChip, { Type = 'ButtonPress', Modifiers = { Left = true } })
Check(table.getn(W.list) == 2, 'with older versions: both')
Check(W.list[1].map_version == 2 and W.list[2].map_version == 1, 'the newest version first')
W.edit.OnNonTextKeyPressed(W.edit, 40)
Check(W.sel.map_version == 1, 'arrow down selects the next one')
Check(string.find(W.lines[4]._fc.text or '', 'Older version', 1, true) ~= nil, 'the older one says so: ' .. tostring(W.lines[4]._fc.text))
W.edit.OnNonTextKeyPressed(W.edit, 38)
Check(W.sel.map_version == 2, 'arrow up back')
oldChip.HandleEvent(oldChip, { Type = 'ButtonPress', Modifiers = { Left = true } })

-- filters
W.edit:SetText('')
W.edit.OnTextChanged(W.edit, '', 'adap')
local function Chip(text)
    for _, c in ipairs(G.FA_CONTROLS) do
        if not rawget(c, '_destroyed') and c.label and c.label._fc and c.label._fc.text == text and c.value ~= nil then return c end
    end
end
local two = Chip('2')
two.HandleEvent(two, { Type = 'ButtonPress', Modifiers = { Left = true } })
local okTwo = table.getn(W.list) > 0
for _, s in ipairs(W.list) do if table.getn(s.Configurations.standard.teams[1].armies) ~= 2 then okTwo = false end end
Check(okTwo, 'Players 2: only maps for 2 (' .. table.getn(W.list) .. ')')
local nine = Chip('9+')
nine.HandleEvent(nine, { Type = 'ButtonPress', Modifiers = { Left = true } })
local okNine = table.getn(W.list) > 0
for _, s in ipairs(W.list) do if table.getn(s.Configurations.standard.teams[1].armies) < 9 then okNine = false end end
Check(okNine, 'Players 9+: 9 and more (' .. table.getn(W.list) .. ')')
local all = Chip('All')
all.HandleEvent(all, { Type = 'ButtonPress', Modifiers = { Left = true } })
local size = Chip('40 km')
size.HandleEvent(size, { Type = 'ButtonPress', Modifiers = { Left = true } })
local okSize = table.getn(W.list) > 0
for _, s in ipairs(W.list) do if s.size[1] ~= 2048 then okSize = false end end
Check(okSize, 'Size 40 km (' .. table.getn(W.list) .. ')')
for _, c in ipairs(G.FA_CONTROLS) do
    if not rawget(c, '_destroyed') and c.label and c.label._fc and c.label._fc.text == 'All' and c.value == 0 then c.HandleEvent(c, { Type = 'ButtonPress', Modifiers = { Left = true } }) end
end
Check(table.getn(W.list) == 47, 'filters off: all again')

-- scrolling: the wheel and the keys keep the selection on screen
W.edit.OnNonTextKeyPressed(W.edit, 34)
W.edit.OnNonTextKeyPressed(W.edit, 34)
W.edit.OnNonTextKeyPressed(W.edit, 34)
local idx = nil
for i, s in ipairs(W.list) do if s == W.sel then idx = i end end
Check(idx and idx > W.top and idx <= W.top + 17, 'page down: the selection stays on screen (' .. tostring(idx) .. ', top ' .. W.top .. ')')
W.rows[1].bg.HandleEvent(W.rows[1].bg, { Type = 'WheelRotation', WheelRotation = 1, Modifiers = {} })
Check(W.top >= 0, 'wheel up')
local a, b, c, d = W.area:GetScrollValues('Vert')
Check(b == 47 and c == W.top, 'the scrollbar knows the list')

-- map generator maps: their real size from the description
W.edit:SetText('neroxis')
W.edit.OnTextChanged(W.edit, 'neroxis', '')
local sizes = {}
for _, r in ipairs(W.rows) do if r.scen then sizes[r.scen.name] = r.size._fc.text end end
Check(sizes['neroxis_map_generator_1.22.2_aaa111'] == '17.5 km' and sizes['neroxis_map_generator_1.22.2_bbb222'] == '16.25 km'
    and sizes['neroxis_map_generator_1.22.2_ccc333'] == '15 km', 'generated maps show their real size (' .. tostring(sizes['neroxis_map_generator_1.22.2_aaa111']) .. ', '
    .. tostring(sizes['neroxis_map_generator_1.22.2_bbb222']) .. ', ' .. tostring(sizes['neroxis_map_generator_1.22.2_ccc333']) .. ')')
for _, r in ipairs(W.rows) do if r.scen and r.scen.name == 'neroxis_map_generator_1.22.2_aaa111' then r.bg.HandleEvent(r.bg, { Type = 'ButtonPress', Modifiers = { Left = true } }) end end
Check(string.find(W.lines[1]._fc.text or '', '17.5 x 17.5 km', 1, true) ~= nil, 'and in the details: ' .. tostring(W.lines[1]._fc.text))
local c20, c10 = Chip('20 km'), Chip('10 km')
c20.HandleEvent(c20, { Type = 'ButtonPress', Modifiers = { Left = true } })
Check(table.getn(W.list) == 3, 'the 20 km filter has them (up to 20 km)')
c10.HandleEvent(c10, { Type = 'ButtonPress', Modifiers = { Left = true } })
Check(table.getn(W.list) == 0, 'the 10 km filter not')
all.HandleEvent(all, { Type = 'ButtonPress', Modifiers = { Left = true } })
for _, c2 in ipairs(G.FA_CONTROLS) do
    if not rawget(c2, '_destroyed') and c2.label and c2.label._fc and c2.label._fc.text == 'All' and c2.value == 0 then c2.HandleEvent(c2, { Type = 'ButtonPress', Modifiers = { Left = true } }) end
end
W.edit:SetText('')
W.edit.OnTextChanged(W.edit, '', 'neroxis')

-- random
local before = W.sel
W.select:Enable()
for _, b2 in ipairs(G.FA_CONTROLS) do
    if not rawget(b2, '_destroyed') and b2.label and b2.label._fc and b2.label._fc.text == 'Random' and b2.OnClick then b2.OnClick(b2, {}) end
end
Check(W.sel ~= nil and W.sel ~= before, 'Random picks another map')

-- choose the adaptive map: Enter in the search box
W.edit:SetText('adaptive')
W.edit.OnTextChanged(W.edit, 'adaptive', '')
W.edit.OnEnterPressed(W.edit, 'adaptive')
FA_RUN(0.5)
Check(not maps.IsOpen(), 'Enter takes the map and closes')
Check(depth == 0, 'Esc handler taken off')
Check(string.find(info.GameOptions.ScenarioFile, 'adaptive_test.v0002', 1, true) ~= nil, 'the map is set: ' .. tostring(info.GameOptions.ScenarioFile))
local St = Upv(G.import('/mods/nuggetslobby/lobby/lobby.lua').State, 'S')
Check(St.keyboard.control == nil and chat.OnLoseKeyboardFocus ~= nil, 'the chat has the keyboard back')
local full = St.context.Up('formattedOptions')
local hasMap = false
for _, it in ipairs(full) do if it.header and it.text == 'Map Options' then hasMap = true end end
Check(hasMap, 'the option list has the map\'s options')

-- the map's option set, then another map: the option goes
G.import('/lua/ui/lobby/lobby.lua').SetGameOption('spawn_mex', 3)
Check(info.GameOptions.spawn_mex == 3, 'map option set')
btn.OnClick(btn, {})
W = Upv(maps.IsOpen, 'W')
Check(W.sel and W.sel.name == 'Adaptive Test', 'reopened on the current map')
Check(W.players == 0 and W.size == 0, 'filters as they were left')
W.edit:SetText('seton')
W.edit.OnTextChanged(W.edit, 'seton', '')
-- a double click on the row
local row = nil
for _, r in ipairs(W.rows) do if r.scen and r.scen.name == "Seton's Clutch" then row = r end end
row.bg.HandleEvent(row.bg, { Type = 'ButtonDClick', Modifiers = { Left = true } })
FA_RUN(0.5)
Check(not maps.IsOpen() and string.find(info.GameOptions.ScenarioFile, 'scmp_009', 1, true) ~= nil, 'a double click takes the map')
Check(info.GameOptions.spawn_mex == nil, 'the old map\'s options are gone')
Check(depth == 0, 'Esc handlers balanced')

-- Esc closes, nothing changes
local file = info.GameOptions.ScenarioFile
btn.OnClick(btn, {})
W = Upv(maps.IsOpen, 'W')
W.edit.OnEscPressed(W.edit, '')
Check(not maps.IsOpen() and info.GameOptions.ScenarioFile == file and depth == 0, 'Esc closes without a change')
-- Esc through FAF's escape handler (no text box with the keyboard)
btn.OnClick(btn, {})
esc.HandleEsc()
Check(not maps.IsOpen() and depth == 0, 'Esc through FAF\'s handler: closed, its handler off once')
-- the shadow around the window
btn.OnClick(btn, {})
W = Upv(maps.IsOpen, 'W')
W.popup:OnShadowClicked()
Check(not maps.IsOpen() and depth == 0, 'a click outside closes')

-- FAF's window from the button
local fafOpened = 0
local create = ms.CreateDialog
ms.CreateDialog = function() fafOpened = fafOpened + 1 return { Destroy = function() end, Close = function() end } end
btn.OnClick(btn, {})
local fafBtn = 0
for _, b2 in ipairs(G.FA_CONTROLS) do
    if not rawget(b2, '_destroyed') and b2.label and b2.label._fc and b2.label._fc.text == 'FAF Window' and b2.OnClick then fafBtn = fafBtn + 1 end
end
print('  FAF Window buttons: ' .. fafBtn)
for _, b2 in ipairs(G.FA_CONTROLS) do
    if not rawget(b2, '_destroyed') and b2.label and b2.label._fc and b2.label._fc.text == 'FAF Window' and b2.OnClick then b2.OnClick(b2, {}) end
end
Check(fafOpened == 1 and not maps.IsOpen() and depth == 0, 'FAF Window opens FAF\'s map window instead')
ms.CreateDialog = create

-- a generated map chosen: the lobby's map details show its real size
btn.OnClick(btn, {})
W = Upv(maps.IsOpen, 'W')
W.edit:SetText('aaa111')
W.edit.OnTextChanged(W.edit, 'aaa111', '')
W.edit.OnEnterPressed(W.edit, 'aaa111')
FA_RUN(0.5)
local layout = G.import('/mods/nuggetslobby/lobby/layout.lua')
local LL = Upv(layout.IsWide, 'L')
local lines = LL and LL.details and LL.details._fc.items or {}
if LL and LL.wide then
    Check(lines[1] == 'Map Size: 17.5km x 17.5km', 'the lobby shows the generated map\'s real size (' .. tostring(lines[1]) .. ')')
end

-- the mod switched off: FAF's window
G.SetPreference('active_mods', {})
lobby.RefreshOptionDisplayData()
FA_RUN(0.1)
ms.CreateDialog = function() fafOpened = fafOpened + 1 return { Destroy = function() end } end
btn.OnClick(btn, {})
Check(fafOpened == 2 and not maps.IsOpen(), 'mod off: the button opens FAF\'s window')
ms.CreateDialog = create

Check(table.getn(FA_THREAD_ERRORS) == 0, 'no thread errors')
for _, w in ipairs(Warnings(P, '[NuggetsLobby]')) do print('  warn: ' .. w) end
Check(Count(Warnings(P, '[NuggetsLobby]')) == 0, 'no warnings')
Done()
