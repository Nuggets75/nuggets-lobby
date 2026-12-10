-- A player who picked the one-column view: the next lobby opens in it.
--   lua5.1 -e "FA_HARNESS='.'; VER='rel'" t_onecol.lua
ONE_COLUMN = true
dofile(FA_HARNESS .. '/t_ui.lua')
local G = P.G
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
Check(L.wide and L.oneCol == true, 'the lobby opens in one column')
Check(table.getn(L.cells) == L.gridRows, 'one column of rows (' .. L.gridRows .. ')')
Check(L.viewButtons[2]._fc.color == 'ff4a4a4a', 'the one-column button is lit')
Check(L.view[1] and L.view[1].mod and L.cells[1].value.Top() == L.cells[1].text.Top(), 'the mods line on one line')
L.tabs.mods:OnClick({})
FA_RUN(0.1)
Check(L.modsView.all ~= nil and not L.modsView:IsHidden() and L.modsView.all.list.items[1].header, 'the Mods tab is one list')
L.tabs.options:OnClick({})
Check(Count(Warnings(P, '[NuggetsLobby]')) == 0, 'no warnings')
Done()
