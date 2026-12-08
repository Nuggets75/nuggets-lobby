-- The option list in groups (Map / Game / Team / AI options, one group per mod in use), an
-- adaptive map's options shown with their defaults and editable, scrolling and search with
-- group titles.
--   lua5.1 -e "FA_HARNESS='.'; VER='rel'" t_groups.lua            (wider lobby, host)
--   lua5.1 -e "FA_HARNESS='.'; VER='rel'; W=1366; H=768; EXPECT_WIDE=false" t_groups.lua
SELECTED = { ['nuggets-lobby-v7'] = true, ['testui-uid'] = true }
dofile(FA_HARNESS .. '/t_ui.lua')
local G = P.G
local lobby = P.lobby
local layout = G.import('/mods/nuggetslobby/lobby/layout.lua')
local function Upv(fn, name)
    local i = 1
    while true do
        local n, v = debug.getupvalue(fn, i)
        if not n then return nil end
        if n == name then return v end
        i = i + 1
    end
end
local L = Upv(layout.IsWide, 'L')
local CTX = Upv(layout.Init, 'C') or Upv(layout.IsWide, 'C')
local info = GetLobbyLocal(lobby, 'gameInfo')
local wide = L.wide
-- a row's middle, scaled (rows are 36 lobby pixels)
ROW_MID = 18 * (UISCALE or 1)
local ADAPTIVE = '/maps/adaptive_test.v0002/adaptive_test_scenario.lua'

local function Titles(list)
    local out = {}
    for _, it in ipairs(list) do if it.header then table.insert(out, G.LOC(it.text)) end end
    return out
end
local function Find(list, label)
    for i, it in ipairs(list) do
        if not it.header and G.LOC(it.text) == label then return it, i end
    end
end
local function HasTitle(list, title)
    for _, t in ipairs(Titles(list)) do if t == title then return true end end
    return false
end
local function CountLabel(list, label)
    local n = 0
    for _, it in ipairs(list) do if not it.header and G.LOC(it.text) == label then n = n + 1 end end
    return n
end
-- the row showing an option (label), and the item it shows
local function Row(label)
    for i, el in ipairs(GUI.OptionDisplay) do
        if el.text._fc.text == label and not el.nlHeader then return el, i end
    end
end

-- the host enables the sim mod and picks the adaptive map
info.GameMods = { ['testsim-uid'] = true }
info.GameOptions.ScenarioFile = ADAPTIVE
lobby.RefreshOptionDisplayData()
FA_RUN(0.2)
Check(Count(Warnings(P, '[NuggetsLobby]')) == 0, 'no warnings')

local full = CTX.Up('formattedOptions')
local nonDefault = CTX.Up('nonDefaultFormattedOptions')
local titles = Titles(full)
print('  groups: ' .. table.concat(titles, ' | '))
Check(titles[1] == 'Game Options' and titles[2] == 'Team Options' and titles[3] == 'AI Options',
    'groups: Game, Team, AI options first')
Check(titles[4] == 'testsim' and titles[5] == 'testui', 'then one group per mod in use, by name (testsim, testui), none for mods not in use')
Check(titles[6] == 'Map Options' and titles[7] == nil, 'the map\'s own options last, as in FAF')
Check(full[1].mod and not full[1].header, 'FAF\'s mods line stays at the top')

-- the map's options, with the defaults the game starts with
local spawn = Find(full, 'Spawn Mex')
local crazy = Find(full, 'Crazyrush')
local reclaim = Find(full, 'Expansion Reclaim')
Check(spawn and G.LOCF(spawn.value, spawn.key) == 'Standard (default)' and crazy and G.LOCF(crazy.value, crazy.key) == 'Off (default)',
    'map options show their defaults before the host sets them, marked (default)')
Check(reclaim and G.LOCF(reclaim.value, reclaim.key) == '100 percent (default)', 'a map option with plain values shows FAF\'s text (' .. tostring(reclaim and G.LOCF(reclaim.value, reclaim.key)) .. ')')
local marked, unmarked = 0, 0
for _, it in ipairs(full) do
    if it.opt then
        local shown = G.LOCF(it.value, it.key)
        local hasMark = string.find(shown, '(default)', 1, true) ~= nil
        if it.isDefault and hasMark then marked = marked + 1 end
        if not it.isDefault and hasMark then unmarked = unmarked + 1 end
    end
end
Check(marked > 10 and unmarked == 0, 'every option at its default says (default), no other one (' .. marked .. ', ' .. unmarked .. ')')
Check(spawn and spawn.group and G.LOC(spawn.group.text) == 'Map Options', 'they are in the Map Options group')
Check(not HasTitle(nonDefault, 'Map Options') and Find(nonDefault, 'Crazyrush') == nil and Find(nonDefault, 'Share Conditions') == nil,
    'Hide default options hides map options at their defaults too')
Check(Find(full, 'TestSimOpt') and Find(full, 'TestSimOpt').group.text == 'testsim', 'the sim mod\'s options in its group')
Check(Find(full, 'TestUiOpt') and Find(full, 'TestUiOpt').group.text == 'testui', 'the UI mod\'s options in its group')
Check(Find(full, 'TestRedeclareOwn') == nil, 'options of a mod not in use stay hidden')
local victory = 0
for _, it in ipairs(full) do if it.opt and it.opt.key == 'Victory' then victory = victory + 1 end end
Check(victory == 1, 'an option a mod declares again is listed once (' .. victory .. ')')

-- the grid: a title across both columns, its options in pairs below it, in every scroll position
local function Shown() return CTX.Up('HideDefaultOptions') and CTX.Up('nonDefaultFormattedOptions') or CTX.Up('formattedOptions') end
if wide then
    local rows = L.gridRows
    local c = GUI.OptionContainer
    c:ScrollSetTop('Vert', 100000)
    local maxTop = c.top
    local list = Shown()
    local lastShown = false
    for _, it in pairs(L.view) do if it == list[table.getn(list)] then lastShown = true end end
    Check(lastShown, 'scrolled to the end: the last option is shown (top ' .. maxTop .. ')')
    local bad, titlesSeen, lastRowTitle = {}, 0, 0
    for top = 0, maxTop do
        c:ScrollSetTop('Vert', top)
        local group = nil
        for r = 1, rows do
            local t = L.titles[r]
            local left, right = L.view[r], L.view[rows + r]
            if not t:IsHidden() then
                titlesSeen = titlesSeen + 1
                if r == rows then lastRowTitle = lastRowTitle + 1 end
                if left or right then table.insert(bad, 'title row ' .. r .. ' has options in it') end
                if t.text._fc.text == '' or t.rule:IsHidden() then table.insert(bad, 'title row ' .. r .. ' without text or line') end
                group = L.titleRows[r]
            elseif left then
                if left.header or (right and right.header) then table.insert(bad, 'a title in a cell') end
                if right and right.group ~= left.group then table.insert(bad, 'row ' .. r .. ' mixes two groups') end
                if group and left.group ~= group then table.insert(bad, 'row ' .. r .. ' is not of the title above it') end
            elseif right then
                table.insert(bad, 'row ' .. r .. ': right without left')
            end
        end
    end
    Check(table.getn(bad) == 0, 'titles across both columns, each row one group, under its title (' .. (bad[1] or 'ok') .. ')')
    Check(titlesSeen > 0 and lastRowTitle == 0, 'no title alone in the last row')
    local a, b, top, last = c:GetScrollValues('Vert')
    Check(top == maxTop and last == b and b - top == rows, 'the scrollbar counts the grid\'s rows (' .. b .. ', ' .. top .. '..' .. last .. ')')
    c:ScrollSetTop('Vert', 0)
    Check(L.titles[1]:IsHidden() and L.view[1] and L.view[1].mod, 'first row: FAF\'s mods line')
    Check(not L.titles[2]:IsHidden() and L.titles[2].text._fc.text == 'Game Options', 'second row: the Game Options title')
    Check(L.view[3] and L.view[rows + 3] and L.view[3].group == L.view[rows + 3].group, 'its options in pairs, left and right')
else
    -- FAF's own list: a title row looks like one
    local header = nil
    for i, el in ipairs(GUI.OptionDisplay) do if el.nlHeader then header = el break end end
    Check(header ~= nil and header.text._fc.text == 'Game Options', 'the first title row is Game Options')
    if header then
        Check(header.bg2:IsHidden() and (header.value._fc.text or '') == '', 'title row: no value box')
        if header.hitLabel then
            header.hitLabel.HandleEvent(header.hitLabel, { Type = 'MouseEnter', Modifiers = {} })
            Check(header.bg._fc.color == '00000000', 'title row does not light up')
            header.hitLabel.HandleEvent(header.hitLabel, { Type = 'MouseExit', Modifiers = {} })
            Check(header.bg._fc.color == '00000000', 'and stays clear after the mouse leaves')
        end
    end
end

-- the mouse wheel scrolls over every part of the list: a title row, an option, an empty cell
do
    local c = GUI.OptionContainer
    local spots = {}
    if wide then
        local rows = L.gridRows
        for r = 1, rows do
            local cell = L.cells[r]
            local y = math.floor(cell.Top() + ROW_MID)
            if not L.titles[r]:IsHidden() then table.insert(spots, { 'title row ' .. r, math.floor(cell.Left() + 30), y }) end
            if L.view[r] then table.insert(spots, { 'option row ' .. r, math.floor(cell.Left() + 30), y }) end
            if L.view[r] and not L.view[rows + r] then table.insert(spots, { 'empty cell ' .. r, math.floor(L.cells[rows + r].Left() + 30), y }) end
            -- between the two columns: where a title's text sits
            local gap = math.floor((cell.Right() + L.cells[rows + r].Left()) / 2)
            table.insert(spots, { (L.titles[r]:IsHidden() and 'gap of row ' or 'gap under the title in row ') .. r, gap, y })
        end
    else
        for i, el in ipairs(GUI.OptionDisplay) do
            table.insert(spots, { (el.nlHeader and 'title row ' or 'row ') .. i, math.floor(el.Left() + 30), math.floor(el.Top() + ROW_MID) })
        end
    end
    -- the mouse rests on the spot and the wheel turns several times: the rows move under it
    local failed = {}
    for _, spot in ipairs(spots) do
        c:ScrollSetTop('Vert', 0)
        FA_MoveMouse(G, 0, 0)
        FA_MoveMouse(G, spot[2], spot[3])
        for k = 1, 4 do FA_Wheel(G, -120) end
        if c.top ~= 4 then table.insert(failed, spot[1] .. ' down ' .. c.top .. ' of 4') end
        for k = 1, 4 do FA_Wheel(G, 120) end
        if c.top ~= 0 then table.insert(failed, spot[1] .. ' up, left at ' .. c.top) end
    end
    FA_MoveMouse(G, 0, 0)
    print('  wheel tried over ' .. table.getn(spots) .. ' spots')
    Check(table.getn(spots) > 3 and table.getn(failed) == 0, 'the wheel keeps scrolling with the mouse resting on a title, an option or an empty cell (' .. (failed[1] or 'ok') .. ')')
    c:ScrollSetTop('Vert', 0)
end

-- scrolling: the rows look right again (the mods line's text was left half a row down after
-- its row had shown a title)
do
    local c = GUI.OptionContainer
    local wrong = {}
    for _, top in ipairs({ 0, 1, 2, 1, 0, 3, 0 }) do
        c:ScrollSetTop('Vert', top)
        for i, el in ipairs(GUI.OptionDisplay) do
            local it = nil
            if wide then it = L.view[i] else it = Shown()[i + (c.top or 0)] end
            if it and not it.header then
                if el.text.Top() ~= el.Top() then table.insert(wrong, 'row ' .. i .. ' text ' .. (el.text.Top() - el.Top()) .. ' px down') end
                if el.bg2:IsHidden() or el.text._fc.font ~= 'Arial' then table.insert(wrong, 'row ' .. i .. ' still styled as a title (top ' .. tostring(c.top) .. ', bg2 hidden ' .. tostring(el.bg2:IsHidden()) .. ', font ' .. tostring(el.text._fc.font) .. ', ' .. tostring(it.text) .. ')') end
            end
        end
    end
    Check(table.getn(wrong) == 0, 'after scrolling every option row and the mods line look as FAF draws them (' .. (wrong[1] or 'ok') .. ')')
    c:ScrollSetTop('Vert', 0)
end

-- the host changes a map option by clicking it (at the end of the list)
GUI.OptionContainer:ScrollSetTop('Vert', 100000)
local topBefore = GUI.OptionContainer.top
local row = Row('Spawn Mex')
Check(row ~= nil, 'Spawn Mex row on screen')
if row then
    FA_Mouse(G, math.floor(row.Left() + 20), math.floor(row.Top() + 5))
    FA_RUN(0.1)
    local combo = L.editor
    Check(combo ~= nil, 'clicking a map option opens its choices')
    if combo then
        Check(combo._list:GetItemCount() == 3, 'three choices')
        combo._list.OnClick(combo._list, 2)
        FA_RUN(1)
        Check(info.GameOptions.spawn_mex == 3, 'the map option is set (' .. tostring(info.GameOptions.spawn_mex) .. ')')
        Check(GUI.OptionContainer.top == topBefore, 'the list stays where it was scrolled (' .. tostring(GUI.OptionContainer.top) .. ', was ' .. tostring(topBefore) .. ')')
        local r2 = Row('Spawn Mex')
        Check(r2 and r2.value._fc.text == 'All', 'the row shows the new value (' .. tostring(r2 and r2.value._fc.text) .. ')')
        local nd = CTX.Up('nonDefaultFormattedOptions')
        Check(HasTitle(nd, 'Map Options') and Find(nd, 'Spawn Mex') ~= nil and Find(nd, 'Crazyrush') == nil, 'Hide default options: the changed map option shows under its title, the others not')
    end
end


FA_Dump(G, string.format('%dx%d-groups', W, H))

-- search: a mod's name brings its group; matches keep their title
if wide then
    local function Visible()
        local out = {}
        for r = 1, L.gridRows do
            if L.titleRows[r] then table.insert(out, L.titleRows[r]) end
            if L.view[r] then table.insert(out, L.view[r]) end
            if L.view[L.gridRows + r] then table.insert(out, L.view[L.gridRows + r]) end
        end
        return out
    end
    L.applySearch('testsim')
    local view = Visible()
    local texts = {}
    for _, it in ipairs(view) do table.insert(texts, G.LOC(it.text)) end
    print('  "testsim": ' .. table.concat(texts, ', '))
    Check(view[1] and view[1].header and view[1].text == 'testsim' and table.getn(view) == 3, 'searching a mod\'s name shows its group')
    L.applySearch('crazy')
    view = Visible()
    Check(table.getn(view) == 2 and view[1].header and view[1].text == 'Map Options', 'a match keeps its group title')
    L.applySearch('')
end

-- another map: its options go, the old map's settings are not shown
info.GameOptions.ScenarioFile = '/maps/scmp_009/scmp_009_scenario.lua'
lobby.RefreshOptionDisplayData()
Check(not HasTitle(CTX.Up('formattedOptions'), 'Map Options') and Find(CTX.Up('formattedOptions'), 'Spawn Mex') == nil, 'a map without options: no Map Options group')

-- the mod switched off: FAF's own list
G.SetPreference('active_mods', { ['testui-uid'] = true })
lobby.RefreshOptionDisplayData()
FA_RUN(0.1)
Check(table.getn(Titles(CTX.Up('formattedOptions'))) == 0, 'mod off: FAF\'s list, no titles')
Check(Count(Warnings(P, '[NuggetsLobby]')) == 0, 'no warnings at the end')
Done()
