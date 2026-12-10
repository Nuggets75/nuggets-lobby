-- The option list in groups (Map / Game / Team / AI options, one group per mod in use), an
-- adaptive map's options shown with their defaults and editable, scrolling and search with
-- group titles.
--   lua5.1 -e "FA_HARNESS='.'; VER='rel'" t_groups.lua            (wider lobby, host)
--   lua5.1 -e "FA_HARNESS='.'; VER='rel'; W=1366; H=768; EXPECT_WIDE=false" t_groups.lua
SELECTED = { ['nuggets-lobby-v8'] = true, ['testui-uid'] = true }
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
Check(titles[1] == 'Team Options' and titles[2] == 'Game Options' and titles[3] == 'AI Options',
    'groups: Team, Game, AI options first')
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
    Check(not L.titles[2]:IsHidden() and L.titles[2].text._fc.text == 'Team Options', 'second row: the Team Options title')
    Check(L.view[3] and L.view[rows + 3] and L.view[3].group == L.view[rows + 3].group, 'its options in pairs, left and right')
else
    -- FAF's own list: a title row looks like one
    local header = nil
    for i, el in ipairs(GUI.OptionDisplay) do if el.nlHeader then header = el break end end
    Check(header ~= nil and header.text._fc.text == 'Team Options', 'the first title row is Team Options')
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

-- the one-column view: the toggle right of the search box, one-line rows, the Mods tab in one list
if wide then
    local c = GUI.OptionContainer
    local buttons = L.viewButtons or {}
    Check(table.getn(buttons) == 3 and buttons[1].view == 'two' and buttons[2].view == 'one' and buttons[3].view == 'small', 'three view buttons right of the search box')
    local bar = L.searchInput and L.searchInput:GetParent()
    Check(bar and buttons[1].Left() >= bar.Right() and buttons[2].Right() <= GUI.panel.Right(), 'they sit right of the search box, inside the panel')
    local function Press(ctrl) FA_Mouse(G, math.floor((ctrl.Left() + ctrl.Right()) / 2), math.floor((ctrl.Top() + ctrl.Bottom()) / 2)) FA_RUN(0.1) end
    Press(buttons[2])
    Check(L.oneCol == true, 'one column after a click')
    Check(G.GetPreference('profile.profiles.1.NuggetsLobby_OneColumn') == true, 'the choice is kept')
    Check(buttons[2]._fc.color == 'ff4a4a4a' and buttons[1]._fc.color ~= 'ff4a4a4a', 'the one-column button is lit')
    local rows = L.gridRows
    Check(table.getn(L.cells) == rows and rows >= 11, 'one column of ' .. rows .. ' rows')
    local cell = L.cells[1]
    Check(cell.Right() - cell.Left() > 600 * (UISCALE or 1), 'rows across the list (' .. math.floor(cell.Right() - cell.Left()) .. ' px)')
    local bad, group, seen = {}, nil, 0
    for top = 0, 6 do
        c:ScrollSetTop('Vert', top)
        group = nil   -- the title of the first rows may be above the visible ones
        for r = 1, rows do
            local it, el = L.view[r], L.cells[r]
            if not L.titles[r]:IsHidden() then
                group = L.titleRows[r]
                if it then table.insert(bad, 'row ' .. r .. ': a title and an option') end
            elseif it then
                seen = seen + 1
                if el.value.Top() ~= el.text.Top() then table.insert(bad, 'row ' .. r .. ': value not on the label\'s line') end
                if el.value.Left() <= el.text.Right() then table.insert(bad, 'row ' .. r .. ': value over the label') end
                if el.value.Right() > el.bg2.Right() or el.value.Left() < el.bg2.Left() then table.insert(bad, 'row ' .. r .. ': value outside its box') end
                if not it.mod and group and it.group ~= group then table.insert(bad, 'row ' .. r .. ' not under its title') end
            end
        end
    end
    c:ScrollSetTop('Vert', 0)
    Check(seen > 30 and table.getn(bad) == 0, 'every row: label left, value right on one line, under its title (' .. (bad[1] or seen .. ' rows') .. ')')
    Check(L.view[1] and L.view[1].mod and not L.titles[2]:IsHidden() and L.titles[2].text._fc.text == 'Team Options', 'mods line, then the Team Options title')
    local a, b, top, last = c:GetScrollValues('Vert')
    Check(last - top == rows, 'the scrollbar counts one option a row (' .. b .. ' rows)')
    -- the host edits an option by clicking its value box
    local unit = Row('Unit Cap')
    Check(unit ~= nil and unit.oneLine, 'Unit Cap on a one-line row')
    if unit then
        FA_Mouse(G, math.floor(unit.bg2.Left() + 20), math.floor(unit.Top() + 8))
        FA_RUN(0.1)
        local combo = L.editor
        Check(combo ~= nil and math.abs(combo.Left() - unit.bg2.Left()) < 1, 'its choices open on the value box')
        if combo then
            combo._list.OnClick(combo._list, 2)
            FA_RUN(1)
            local u2 = Row('Unit Cap')
            Check(u2 and u2.value.Top() == u2.text.Top() and string.find(u2.value._fc.text, '(default)', 1, true) == nil, 'set; the new value on the same line (' .. tostring(u2 and u2.value._fc.text) .. ')')
        end
    end
    -- the wheel over a title and over a row
    local failed = {}
    for r = 1, 3 do
        local y = math.floor(L.cells[r].Top() + 10 * (UISCALE or 1))
        for _, x in ipairs({ math.floor(L.cells[r].Left() + 30), math.floor((L.cells[r].Left() + L.cells[r].Right()) / 2) }) do
            c:ScrollSetTop('Vert', 0)
            FA_MoveMouse(G, 0, 0)
            FA_MoveMouse(G, x, y)
            for k = 1, 4 do FA_Wheel(G, -120) end
            if c.top ~= 4 then table.insert(failed, 'row ' .. r .. ' x ' .. x .. ': ' .. c.top) end
        end
    end
    FA_MoveMouse(G, 0, 0)
    c:ScrollSetTop('Vert', 0)
    Check(table.getn(failed) == 0, 'the wheel scrolls over titles and rows (' .. (failed[1] or 'ok') .. ')')
    -- search
    L.applySearch('crazy')
    Check(L.titleRows[1] and L.titleRows[1].text == 'Map Options' and L.view[2] and G.LOC(L.view[2].text) == 'Crazyrush' and not L.view[3], 'search: Map Options, Crazyrush')
    L.applySearch('')
    FA_Dump(G, string.format('%dx%d-onecol', W, H))
    -- the Mods tab: one list, both groups under their titles
    L.tabs.mods:OnClick({})
    FA_RUN(0.1)
    local mv = L.modsView
    Check(mv.all ~= nil and mv.game == nil, 'Mods tab: one list')
    local items = mv.all and mv.all.list.items or {}
    local heads = {}
    for i, it in ipairs(items) do if it.header then table.insert(heads, it.text .. '@' .. i) end end
    print('  mods list: ' .. table.concat(heads, ', ') .. ', ' .. table.getn(items) .. ' rows')
    Check(items[1] and items[1].header and items[1].text == 'Game mods (you pick, for everyone)', 'game mods first, under their title')
    local uiAt = nil
    for i, it in ipairs(items) do if it.header and it.text == 'My UI mods (only for me)' then uiAt = i end end
    Check(uiAt and uiAt > 1 and items[uiAt + 1] and not items[uiAt + 1].header, 'then my UI mods under theirs')
    local r1 = mv.all and mv.all.list.rows[1]
    Check(r1 and r1.isTitle and r1.check:IsHidden() and not r1.rule:IsHidden(), 'a title row: no checkbox, a line under it')
    local r2 = mv.all and mv.all.list.rows[2]
    Check(r2 and not r2.isTitle and not r2.check:IsHidden() and r2.rule:IsHidden() and r2.text._fc.font == 'Arial', 'a mod row: its checkbox, no line')
    Check(r2 and r2.check.Top() >= r2.Top() - 1 and r2.check.Bottom() <= r2.Bottom() + 1, 'the checkbox fits the row')
    L.applySearch('testui')
    items = mv.all.list.items
    Check(table.getn(items) == 2 and items[1].text == 'My UI mods (only for me)' and items[2].uid == 'testui-uid', 'mod search: only the UI mods title and the match')
    L.applySearch('')
    FA_Dump(G, string.format('%dx%d-onecol-mods', W, H))
    L.tabs.options:OnClick({})
    -- FAF's size: the options in FAF's narrow list at the right, chat and observers wider
    Press(buttons[3])
    local s = UISCALE or 1
    local function Near(a, b) return math.abs(a - b) <= 1.5 end
    Check(L.small == true and L.oneCol == false and L.viewMode == 'small', 'FAF size after a click')
    Check(G.GetPreference('profile.profiles.1.NuggetsLobby_LobbyView') == 'small' and G.GetPreference('profile.profiles.1.NuggetsLobby_OneColumn') == false, 'the choice is kept')
    Check(buttons[3]._fc.color == 'ff4a4a4a' and buttons[2]._fc.color ~= 'ff4a4a4a', 'the FAF-size button is lit')
    local op, ch, ob = GUI.optionsPanel, GUI.chatPanel, GUI.observerPanel
    Check(Near(op.Right() - op.Left(), 250 * s) and Near(op.Right(), GUI.panel.Right() - 13 * s), 'the options a little wider than FAF makes them, at the right (' .. math.floor(op.Right() - op.Left()) .. ' px)')
    Check(Near(ch.Left(), GUI.panel.Left() + 11 * s) and ch.Right() - ch.Left() > 700 * s and Near(ob.Left(), ch.Right() + 23 * s) and Near(op.Left(), ob.Right() + 23 * s),
          'chat and observers fill the rest (chat ' .. math.floor(ch.Right() - ch.Left()) .. ', observers ' .. math.floor(ob.Right() - ob.Left()) .. ' px)')
    if GUI.AIFillPanel then Check(Near(GUI.AIFillPanel.Right() - GUI.AIFillPanel.Left(), ob.Right() - ob.Left()), 'the AI panel as wide as the observers') end
    if GUI.chatEdit and GUI.chatBG then Check(Near(GUI.chatEdit.Right() - GUI.chatEdit.Left(), GUI.chatBG.Right() - GUI.chatBG.Left() - 4 * s), 'the chat box as wide as the chat') end
    if GUI.defaultOptions then
        Check(GUI.defaultOptions.Left() > ob.Left() + 50 * s, 'the buttons above the observers move to the middle')
    end
    rows = L.gridRows
    Check(table.getn(L.cells) == rows and rows >= 7 and not L.cells[1].oneLine and Near(L.cells[1].Bottom() - L.cells[1].Top(), 36 * s), 'one column of FAF\'s rows (' .. rows .. ')')
    local badS, groupS, seenS = {}, nil, 0
    for top = 0, 8 do
        c:ScrollSetTop('Vert', top)
        groupS = nil
        for r = 1, rows do
            local it, el = L.view[r], L.cells[r]
            if not L.titles[r]:IsHidden() then
                groupS = L.titleRows[r]
                local t = L.titles[r]
                if t.text.Right() > t.Right() + 1 or t.text.Left() < t.Left() - 1 then table.insert(badS, 'row ' .. r .. ': title wider than the row') end
            elseif it then
                seenS = seenS + 1
                if el.Right() > op.Right() then table.insert(badS, 'row ' .. r .. ' past the panel') end
                if not it.mod and groupS and it.group ~= groupS then table.insert(badS, 'row ' .. r .. ' not under its title') end
            end
        end
    end
    c:ScrollSetTop('Vert', 0)
    Check(seenS > 20 and table.getn(badS) == 0, 'every row in the narrow list, under its title (' .. (badS[1] or seenS .. ' rows') .. ')')
    Check(L.view[1] and L.view[1].mod and L.titles[2].text._fc.text == 'Team Options', 'mods line, then the Team Options title')
    FA_Dump(G, string.format('%dx%d-small', W, H))
    L.tabs.mods:OnClick({})
    FA_RUN(0.1)
    mv = L.modsView
    Check(mv.all ~= nil and mv.game == nil, 'Mods tab: one list')
    local m1, m2 = mv.all.list.rows[1], mv.all.list.rows[2]
    Check(m1 and m1.isTitle and not m1.oneLine and m1.check:IsHidden() and not m1.rule:IsHidden(), 'a title row in FAF\'s size')
    Check(m2 and not m2.isTitle and not m2.check:IsHidden() and m2.rule:IsHidden() and not m2.bg2:IsHidden(), 'a mod row: its checkbox')
    FA_Dump(G, string.format('%dx%d-small-mods', W, H))
    L.tabs.options:OnClick({})
    -- back to two columns
    Press(buttons[1])
    Check(L.oneCol == false and table.getn(L.cells) == 2 * L.gridRows and L.modsView.game ~= nil, 'back to two columns, the Mods tab side by side')
    Check(G.GetPreference('profile.profiles.1.NuggetsLobby_OneColumn') == false and G.GetPreference('profile.profiles.1.NuggetsLobby_LobbyView') == 'two', 'and that is kept')
    Check(Near(GUI.optionsPanel.Left(), GUI.panel.Left() + 813 * s) and Near(GUI.chatPanel.Right() - GUI.chatPanel.Left(), 478 * s) and Near(GUI.observerPanel.Left(), GUI.panel.Left() + 512 * s), 'chat, observers and options where they were')
    Check(not c:IsHidden() and L.modsView:IsHidden(), 'the options tab shows')
    Check(Count(Warnings(P, '[NuggetsLobby]')) == 0, 'no warnings after the switching')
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
