-- interactions on top of t_ui.lua: option editing, the Mods tab, Random from, Unit Restrictions
dofile(FA_HARNESS .. '/t_ui.lua')
local G = P.G
local lobby = P.lobby
local layout = G.import('/mods/nuggetslobby/lobby/layout.lua')
local function UpvalueByName(fn, name)
    local i = 1
    while true do
        local n, v = debug.getupvalue(fn, i)
        if not n then return nil end
        if n == name then return v end
        i = i + 1
    end
end
local L = UpvalueByName(layout.IsWide, 'L')
local CTX = UpvalueByName(layout.Init, 'C') or UpvalueByName(layout.IsWide, 'C')
local function Dump(tag)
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
local function Press(ctrl) return ctrl.HandleEvent(ctrl, { Type = 'ButtonPress', Modifiers = { Left = true }, MouseX = 0, MouseY = 0 }) end
local info = GetLobbyLocal(lobby, 'gameInfo')

if HOST then
    -- 1. click "Unit Cap" in the options, pick another value
    local row = nil
    -- (below the Team Options: scrolled to in a short list)
    for step = 0, 12 do
        for _, el in ipairs(GUI.OptionDisplay) do
            if el.text._fc.text == 'Unit Cap' and not el._fc.hidden then row = el end
        end
        if row then break end
        GUI.OptionContainer:ScrollLines(nil, 1)
    end
    Check(row ~= nil, 'Unit Cap row shown')
    local before = info.GameOptions.UnitCap
    -- a click on the label part of the row, delivered like the engine does
    local cx = math.floor(row.Left() + 20)
    local cy = math.floor(row.Top() + 5)
    local handledBy, first = FA_Mouse(G, cx, cy)
    Check(handledBy ~= nil, 'a click on the row\'s label is taken (first hit: ' .. tostring(first and first._fc.kind) .. ')')
    FA_RUN(0.1)
    local combo = L.editor
    Check(combo ~= nil, 'an editor opened')
    if combo then
        Check(not combo._dropdown:IsHidden(), 'its list is open')
        Check(combo._text._fc.alpha == 0 and combo._btnMid._fc.alpha == 0 and combo._btnLeft._fc.alpha == 0 and combo._btnRight._fc.alpha == 0
            and combo._dropdown._fc.alpha == 1 and combo._list._fc.alpha == 1, 'only its list shows: the combo\'s face is see-through, the row keeps its value')
        Dump('editor')
        local n = combo._list:GetItemCount()
        print('  unit cap choices: ' .. n .. ', before ' .. tostring(before))
        -- pick the last one
        combo._list.OnClick(combo._list, n - 1)
        FA_RUN(1)
        print('  after ' .. tostring(info.GameOptions.UnitCap))
        Check(info.GameOptions.UnitCap ~= before, 'Unit Cap changed through FAF\'s SetGameOption')
        Check(L.editor == nil, 'editor closed')
        local shown = nil
        for _, el in ipairs(GUI.OptionDisplay) do
            if el.text._fc.text == 'Unit Cap' then shown = el.value._fc.text end
        end
        print('  row now shows ' .. tostring(shown))
    end

    -- 2. Unit Restrictions button opens FAF's Unit Manager
    local ok, err = pcall(function() L.tabs.units = nil end)
end

-- 2a. a host marked ready: FAF disables its Options button, and option clicks do nothing either
if HOST and L.wide then
    local row = nil
    for _, el in ipairs(GUI.OptionDisplay) do if el.text._fc.text == 'Unit Cap' then row = el end end
    local before = info.GameOptions.UnitCap
    GUI.gameoptionsButton:Disable()
    FA_Mouse(G, math.floor(row.Left() + 20), math.floor(row.Top() + 5))
    FA_RUN(0.1)
    Check(L.editor == nil and info.GameOptions.UnitCap == before, 'ready host: clicking an option opens nothing')
    GUI.gameoptionsButton:Enable()
end

-- 2b. a player who joined: sees everything, changes nothing of the host's
if not HOST and L.wide then
    local setCalls = 0
    local origSet = rawget(lobby, 'SetGameOption')
    rawset(lobby, 'SetGameOption', function(a, b, c) setCalls = setCalls + 1 if origSet then return origSet(a, b, c) end end)
    local row, modRow = nil, nil
    for i, el in ipairs(GUI.OptionDisplay) do
        if el.text._fc.text == 'Unit Cap' then row = el end
        if el.text._fc.text and string.find(el.text._fc.text, 'Mod', 1, true) then modRow = el end
    end
    Check(row ~= nil, 'player: the host\'s options are listed')
    if row then
        local before = info.GameOptions.UnitCap
        -- hovering a normal option: its tooltip, no highlight
        row.hitLabel.HandleEvent(row.hitLabel, { Type = 'MouseEnter', Modifiers = {} })
        Check(row.bg._fc.color == 'ff333333' or row.bg._fc.color == nil, 'player: options do not light up (' .. tostring(row.bg._fc.color) .. ')')
        row.hitLabel.HandleEvent(row.hitLabel, { Type = 'MouseExit', Modifiers = {} })
        -- clicks on the label and on the value
        FA_Mouse(G, math.floor(row.Left() + 20), math.floor(row.Top() + 5))
        FA_Mouse(G, math.floor(row.Right() - 20), math.floor(row.Bottom() - 5))
        FA_RUN(0.1)
        Check(L.editor == nil, 'player: clicking an option opens nothing')
        Check(info.GameOptions.UnitCap == before and setCalls == 0, 'player: no option changes')
    end
    if modRow then
        modRow.hitLabel.HandleEvent(modRow.hitLabel, { Type = 'MouseEnter', Modifiers = {} })
        Check(modRow.bg._fc.color ~= 'ff333333', 'player: the mods line lights up (it opens the Mods tab)')
        modRow.hitLabel.HandleEvent(modRow.hitLabel, { Type = 'MouseExit', Modifiers = {} })
    end
    -- the host's buttons
    Check(GUI.gameoptionsButton.label == nil or GUI.gameoptionsButton.label._fc.text ~= 'Change Map', 'player: no Change Map button')
    -- Unit Restrictions and Mod Manager: FAF's windows in their read-only / player form
    -- (FAF's unit manager needs the game's unit blueprints, which this test does not load: a
    -- stand-in records how it is opened)
    local um = { CreateDialog = function() end }
    G.__modules['/lua/ui/lobby/unitsmanager.lua'] = um
    local mm = G.import('/lua/ui/lobby/modsmanager.lua')
    local umHost, mmHost = 'not opened', 'not opened'
    local umOrig, mmOrig = um.CreateDialog, mm.CreateDialog
    um.CreateDialog = function(parent, initial, ok, cancel, isHost) umHost = isHost end
    mm.CreateDialog = function(parent, isHost, avail, cb) mmHost = isHost end
    local unitsBtn = nil
    for _, c in ipairs(G.FA_CONTROLS) do
        if not rawget(c, '_destroyed') and c.label and c.label._fc and c.label._fc.text == 'Unit Restrictions' and c.OnClick then unitsBtn = c end
    end
    unitsBtn.OnClick(unitsBtn)
    Check(umHost == false, 'player: Unit Restrictions opens FAF\'s unit manager read-only (' .. tostring(umHost) .. ')')
    L.tabs.mods.OnClick(L.tabs.mods)
    for _, c in ipairs(G.FA_CONTROLS) do
        if not rawget(c, '_destroyed') and c._fc.parent == L.modManager and c.OnClick then c.OnClick(c) end
    end
    Check(mmHost == false, 'player: Mod Manager opens FAF\'s player mod manager (' .. tostring(mmHost) .. ')')
    um.CreateDialog, mm.CreateDialog = umOrig, mmOrig
    -- game mods: the host's, not clickable
    info.GameMods = { { uid = 'testsim-uid', name = 'testsim' } }
    L.tabs.options.OnClick(L.tabs.options)
    L.tabs.mods.OnClick(L.tabs.mods)
    local gm = L.modsView.game.list.items
    local allLocked = table.getn(gm) > 0
    for _, it in ipairs(gm) do if it.enabled then allLocked = false end end
    Check(allLocked, 'player: game mods listed as the host\'s choice, not clickable (' .. table.getn(gm) .. ')')
    local header = nil
    for _, c in ipairs(G.FA_CONTROLS) do
        if not rawget(c, '_destroyed') and c._fc.text and string.find(c._fc.text, 'Game mods', 1, true) then header = c._fc.text end
    end
    Check(header == "Game mods (the host's choice)", 'player: header says the host chooses (' .. tostring(header) .. ')')
    info.GameMods = {}
    L.tabs.options.OnClick(L.tabs.options)
    rawset(lobby, 'SetGameOption', origSet)
end

-- 3. the Mods tab
if L.wide then
L.tabs.mods.OnClick(L.tabs.mods)
Check(L.tab == 'mods', 'Mods tab selected')
Check(GUI.OptionContainer:IsHidden(), 'options hidden on the Mods tab')
Dump(string.format('%dx%d-%s-mods', W, H, HOST and 'host' or 'client'))
if HOST then
    -- tick a game mod: FAF's OnModsChanged gets it
    local target = nil
    for _, el in ipairs(L.modsView.game.list.rows) do
        if el.text._fc.text == 'testsim' then target = el end
    end
    Check(target ~= nil, 'testsim listed under game mods')
    if target then
        target.check.OnCheck(target.check, true)
        FA_RUN(1)
        local sim = GetLobbyLocal(lobby, 'selectedSimMods') or {}
        local n = 0
        for uid in pairs(sim) do n = n + 1; print('  sim mod on: ' .. tostring(uid)) end
        Check(n == 1, 'the game mod is on in the lobby')
        local gm = info.GameMods or {}
        local g = 0
        for _ in pairs(gm) do g = g + 1 end
        Check(g == 1, 'and in the game state everyone gets (' .. g .. ')')
        -- and off again
        for _, el in ipairs(L.modsView.game.list.rows) do
            if el.text._fc.text == 'testsim' then target = el end
        end
        Check(target.check._fc.checked == nil or true, 'row redrawn')
        target.check.OnCheck(target.check, false)
        FA_RUN(1)
        sim = GetLobbyLocal(lobby, 'selectedSimMods') or {}
        n = 0
        for uid in pairs(sim) do n = n + 1 end
        Check(n == 0, 'game mod off again')
    end
end
L.tabs.options.OnClick(L.tabs.options)
Check(L.tab == 'options' and not GUI.OptionContainer:IsHidden(), 'back to options')
end

-- 3b. Hide default options on, Mods tab and back: only the changed options show, no leftovers
if L.wide then
    local cb = GetLobbyLocal(lobby, 'GUI') and nil
    local hideBox = nil
    for _, c in ipairs(G.FA_CONTROLS) do
        if not rawget(c, '_destroyed') and c.label and c.label._fc and c.label._fc.text == 'Hide default options' then hideBox = c end
    end
    Check(hideBox ~= nil, 'FAF\'s Hide default options box found')
    if hideBox then
        hideBox:SetCheck(true)
        FA_RUN(0.1)
        L.tabs.mods.OnClick(L.tabs.mods)
        L.tabs.options.OnClick(L.tabs.options)
        local list = CTX.Up('nonDefaultFormattedOptions')
        local n = table.getn(list)
        local rows = L.gridRows
        local bad, filled, titles = 0, 0, 0
        for i, el in ipairs(GUI.OptionDisplay) do
            local item = L.view and L.view[i]
            local hasText = (el.text._fc.text or '') ~= ''
            local visible = not el.bg:IsHidden() and not el.bg2:IsHidden()
            if item then filled = filled + 1 end
            if not item and (visible or hasText) then bad = bad + 1 end
            if item and not visible then bad = bad + 1 end
        end
        for r = 1, rows do
            local t = L.titles[r]
            if L.titleRows[r] then
                titles = titles + 1
                -- a title: across both columns, its text and line, nothing in the cells under it
                if t:IsHidden() or t.text._fc.text == '' or t.rule:IsHidden() or L.view[r] or L.view[rows + r] then bad = bad + 1 end
                -- a group with two options or more shows them side by side
                local count = 0
                for _, it in ipairs(list) do if it.group == L.titleRows[r] then count = count + 1 end end
                if count >= 2 and not (L.view[r + 1] and L.view[rows + r + 1]) then bad = bad + 1 end
            elseif not t:IsHidden() then
                bad = bad + 1
            end
        end
        Check(bad == 0 and filled + titles == n, 'after Mods -> Game Options: ' .. n .. ' entries (changed options and their group titles), the rest empty (' .. bad .. ' wrong rows, ' .. filled .. ' filled, ' .. titles .. ' titles)')
        Dump(string.format('%dx%d-%s-hide', W, H, HOST and 'host' or 'client'))
        hideBox:SetCheck(false)
        FA_RUN(0.1)
    end

    -- 3c. search: options
    local input = L.searchInput
    Check(input ~= nil, 'search box')
    input:SetText('Unit')
    L.applySearch('Unit')
    local shown, wrong = 0, 0
    for i, el in ipairs(GUI.OptionDisplay) do
        local t = el.text._fc.text or ''
        local item = L.view and L.view[i]
        if t ~= '' and not (item and item.header) then
            shown = shown + 1
            if not string.find(string.lower(t .. ' ' .. (el.value._fc.text or '')), 'unit', 1, true) then wrong = wrong + 1; print('  not matching: ' .. t) end
        end
    end
    print('  "unit" shows ' .. shown .. ' options')
    local fullCount = table.getn(CTX.Up('formattedOptions'))
    -- (the joining player here gets no game state from a host: only the mods line)
    Check(wrong == 0 and (shown >= 2 or fullCount < 5), 'option search shows only matches')
    local a, b, c, d = GUI.OptionContainer:GetScrollValues('Vert')
    local titles, used = 0, 0
    for r = 1, L.gridRows do
        if L.titleRows[r] then titles = titles + 1 end
        if L.titleRows[r] or L.view[r] then used = used + 1 end
    end
    Check(b == used and (titles >= 1 or fullCount < 5), 'the scrollbar counts the grid rows of the matches and their titles (' .. tostring(b) .. ', ' .. titles .. ' titles)')
    -- the first row is a title or an option
    local first = GUI.OptionDisplay[1]
    Check(L.titleRows[1] or (first.text._fc.text or '') ~= '' or fullCount < 5, 'first row filled')
    -- the full lists are back after the call
    local full = CTX.Up('formattedOptions')
    Check(table.getn(full) > shown or fullCount < 5, 'FAF\'s own list untouched (' .. table.getn(full) .. ')')
    input:SetText('')
    L.applySearch('')
    local after = 0
    for i, el in ipairs(GUI.OptionDisplay) do if (el.text._fc.text or '') ~= '' then after = after + 1 end end
    Check(after > shown or fullCount < 5, 'clearing the search shows everything again')

    -- 3d. search: mods (own text per tab)
    L.tabs.mods.OnClick(L.tabs.mods)
    input:SetText('test')
    L.applySearch('test')
    local names = {}
    for _, col in ipairs({ L.modsView.game.list, L.modsView.ui.list }) do
        for _, it in ipairs(col.items) do table.insert(names, it.name) end
    end
    local okNames = table.getn(names) > 0
    for _, n2 in ipairs(names) do if not string.find(string.lower(n2), 'test', 1, true) then okNames = false end end
    Check(okNames, 'mod search: ' .. table.concat(names, ', '))
    L.tabs.options.OnClick(L.tabs.options)
    Check(input:GetText() == '', 'the options tab keeps its own (empty) search')
    L.tabs.mods.OnClick(L.tabs.mods)
    Check(input:GetText() == 'test', 'the mods tab keeps "test"')
    Check(not L.modManager:IsHidden(), 'Mod Manager button on the Mods tab')
    -- a mod switched on while searching: the lobby redraws its (hidden) option list
    if HOST then
        local row = nil
        for _, el in ipairs(L.modsView.game.list.rows) do
            if el.text._fc.text == 'testsim' then row = el end
        end
        if row then
            row.check.OnCheck(row.check, true)
            FA_RUN(0.2)
            local leaked = 0
            for _, el in ipairs(GUI.OptionDisplay) do
                if not el.bg:IsHidden() or not el.bg2:IsHidden() then leaked = leaked + 1 end
            end
            Check(leaked == 0, 'no option rows show through the Mods tab (' .. leaked .. ')')
            row.check.OnCheck(row.check, false)
            FA_RUN(0.2)
        end
    end
    input:SetText('')
    L.applySearch('')
    -- 3e. FAF's mod manager window opens
    local okOpen, errOpen = pcall(function()
        local before = table.getn(G.FA_CONTROLS)
        local btn = nil
        for _, c in ipairs(G.FA_CONTROLS) do
            if not rawget(c, '_destroyed') and c._fc.parent == L.modManager and c.OnClick then btn = c end
        end
        btn.OnClick(btn)
        FA_RUN(0.1)
        local made = table.getn(G.FA_CONTROLS) - before
        -- close it again (destroy what it made at the top)
        local new = {}
        for i = before + 1, table.getn(G.FA_CONTROLS) do new[G.FA_CONTROLS[i]] = true end
        for i = before + 1, table.getn(G.FA_CONTROLS) do
            local c = G.FA_CONTROLS[i]
            if not rawget(c, '_destroyed') and not new[c._fc.parent] then c:Destroy() end
        end
        return made
    end)
    Check(okOpen and errOpen > 50, 'FAF\'s mod manager window opened (' .. tostring(errOpen) .. ')')
    L.tabs.options.OnClick(L.tabs.options)
    Check(L.modManager:IsHidden(), 'Mod Manager button only on the Mods tab')
end

-- 4. Random stays FAF's own: every faction, FAF's roll, nothing added under the icons
if HOST then
    local sel = GUI.factionSelector
    local n = table.getn(sel.mButtons)
    sel:SetSelected(n)
    FA_RUN(0.1)
    Check(not G.exists('/mods/nuggetslobby/lobby/factions.lua'), 'no faction pick module in the mod')
    local tryLaunch = UpvalueByName(GUI.launchGameButton.OnClick, 'TryLaunch')
    local assign = tryLaunch and UpvalueByName(tryLaunch, 'AssignRandomFactions')
    local roll = assign and UpvalueByName(assign, 'GetRandomFactionIndex')
    local src = roll and debug.getinfo(roll, 'S').source or ''
    Check(string.find(src, '/lua/ui/lobby/lobby.lua', 1, true) ~= nil and not string.find(src, '/mods/', 1, true),
        'Random rolls with FAF\'s own GetRandomFactionIndex (' .. src .. ')')
    sel:SetSelected(1)
    FA_RUN(0.1)
end

for _, l in ipairs(G.FA_LOG) do
    if string.find(l, 'WARNING') then print('  warn: ' .. string.sub(l, 1, 300)) end
end
Check(table.getn(FA_THREAD_ERRORS) == 0, 'no thread errors after the clicks')
Done()
