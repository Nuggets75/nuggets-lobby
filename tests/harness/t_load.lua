-- Loading: the UI mod gets into the real lobby.lua, alone and next to the Medieval faction
-- picker in both load orders, and stays out of the way of the launch wrapper's hook.
dofile(FA_HARNESS .. '/tlib.lua')

local function Basics(P, label)
    local lobby = P.lobby
    local G = P.G
    local code = ModCode(P)
    Check(code ~= nil and code ~= false, label .. ': lobby code loaded')
    if not code then return end
    local S = code.State()
    Check(getmetatable(lobby) == G.__module_metatable, label .. ': catcher removed again (lobby env has the module metatable)')
    for name in pairs(code.Wants) do
        Check(S.caught[name] == true, label .. ': caught ' .. name)
    end
    Check(rawget(lobby, 'CreateUI') ~= S.orig.CreateUI and S.orig.CreateUI ~= nil, label .. ': CreateUI wrapped')
    Check(rawget(lobby, 'OnModsChanged') ~= S.orig.OnModsChanged and S.orig.OnModsChanged ~= nil, label .. ': OnModsChanged wrapped')
    Check(rawget(lobby, 'RefreshOptionDisplayData') ~= S.orig.RefreshOptionDisplayData, label .. ': RefreshOptionDisplayData wrapped')
    local h = Handlers(P)
    Check(h and h.NuggetsLobbyHello and h.NuggetsMinigames and h.NuggetsLiarsDice, label .. ': message handlers added')
    Check(h and h.PlayerOptions ~= nil, label .. ': lobby handlers still there')
    for _, name in ipairs({ 'GUI', 'lobbyComm', 'gameInfo', 'localPlayerName', 'ModOptionMapping' }) do
        local real, found = GetLobbyLocal(lobby, name)
        local sentinel = { name = name }
        SetLobbyLocal(lobby, name, sentinel)
        Check(code.Local(name) == sentinel, label .. ': reads lobby local ' .. name)
        SetLobbyLocal(lobby, name, real)
    end
    for _, name in ipairs({ 'NuggetsLobby_GUI', 'NuggetsLobby_MyName', 'NuggetsLobby_SendLiarsDice',
                            'NuggetsLobby_LiarsDicePeers', 'NuggetsLobby_MinigamePeers', 'NuggetsLobby_SendMinigames',
                            'NuggetsLobby_Chat', 'NuggetsLobby_BorrowKeyboard', 'NuggetsLobby_ReturnKeyboard' }) do
        Check(rawget(lobby, name) == S.api[name] and S.api[name] ~= nil, label .. ': ' .. name .. ' defined')
    end
    Check(Count(Warnings(P, '[NuggetsLobby]')) == 0, label .. ': no warnings from the mod')
end

print('== mod alone')
local A = NewPlayer('Alice', 'mod')
Basics(A, 'alone')

-- the Medieval picker installs its catcher too; both orders of the two lobbyoptions files
print('== mod and Medieval picker, both orders')
local all = {}
do
    local P = FA_NewClient('probe', Mounts('mod'))
    for uid in pairs(P.import('/lua/mods.lua').AllMods()) do table.insert(all, uid) end
end
local function OrderWith(first, second)
    local order = { first, second }
    for _, uid in ipairs(all) do
        if uid ~= first and uid ~= second then table.insert(order, uid) end
    end
    return order
end
for _, case in ipairs({ { 'medieval-faf-v7', 'nuggets-lobby-v8' }, { 'nuggets-lobby-v8', 'medieval-faf-v7' } }) do
    local label = case[1] .. ' first'
    local P = NewPlayer('M' .. case[1], 'mod', { order = OrderWith(case[1], case[2]),
        selected = { ['nuggets-lobby-v8'] = true, ['medieval-faf-v7'] = true } })
    Basics(P, label)
    local LFP = rawget(P.G, 'LobbyFactionPicker')
    Check(type(LFP) == 'table' and LFP.wrappers ~= nil, label .. ': Medieval picker built its wrappers')
    local pendingOk = LFP and LFP.pending == 0
    Check(pendingOk, label .. ': Medieval picker caught all six functions')
    -- the picker's InitHostUtils wrapper and ours are both in place
    Check(Count(Warnings(P, '[LobbyFactions]')) == 0, label .. ': no warnings from the picker')
end

print('== launch wrapper only (published hook)')
local W = NewPlayer('Walt', 'wrapper-old')
Check(ModCode(W) == nil, 'no UI mod code in a wrapper-only lobby')
Check(Handlers(W).NuggetsLobbyHello ~= nil, 'the hook added its handlers')
Check(Count(FA_Grep(W.G, 'NuggetsLobby: hook appended to lobby.lua')) == 1, 'the hook ran')

print('== launch wrapper and UI mod both')
local B = NewPlayer('Bob', 'both')
local code = ModCode(B)
Check(code ~= nil and code ~= false, 'UI mod code loaded next to the hook')
local S = code.State()
Check(rawget(B.lobby, 'NuggetsLobby_GUI') ~= S.api.NuggetsLobby_GUI, "the hook's lobby functions replaced the mod's")
local h = Handlers(B)
local hookHello = h.NuggetsLobbyHello
Check(hookHello ~= nil, 'a hello handler is there')
OpenLobby(B)
Check(B.fakeCreateUIRan == true, 'lobby window opened through both wrappers')
local buttons = 0
for _, b in ipairs(B.buttons or {}) do if b.label == 'Minigames' then buttons = buttons + 1 end end
Check(buttons == 1, 'exactly one Minigames button (the hook\'s), got ' .. buttons)
Check(S.on == false, 'the mod stays off')
Check(Count(FA_Grep(B.G, "the launch wrapper's lobby code is loaded")) == 1, 'the mod says once why it stays off')

print('== mod installed but not ticked')
local C = NewPlayer('Cid', 'mod', { selected = { ['testui-uid'] = true } })
OpenLobby(C)
Check(MinigamesButton(C) == nil, 'no Minigames button')
Check(ModCode(C).State().on == false, 'the mod is off')
-- tick it in the lobby's mod manager
C.G.SetPreference('active_mods', { ['testui-uid'] = true, ['nuggets-lobby-v8'] = true })
C.lobby.OnModsChanged({}, { ['testui-uid'] = true, ['nuggets-lobby-v8'] = true }, true)
Check(MinigamesButton(C) ~= nil and not MinigamesButton(C)._destroyed, 'ticking it in the lobby adds the button')
C.G.SetPreference('active_mods', { ['testui-uid'] = true })
C.lobby.OnModsChanged({}, { ['testui-uid'] = true }, true)
Check(MinigamesButton(C) == nil, 'unticking it removes the button')
-- a player who is not the host: the lobby's mod manager sets the mods and only refreshes the
-- option list (no OnModsChanged)
ModCode(C).State().orig.RefreshOptionDisplayData = function() end
C.G.import('/lua/mods.lua').SetSelectedMods({ ['testui-uid'] = true, ['nuggets-lobby-v8'] = true })
C.lobby.RefreshOptionDisplayData()
Check(MinigamesButton(C) ~= nil, 'non-host: ticking it adds the button')
C.G.import('/lua/mods.lua').SetSelectedMods({ ['testui-uid'] = true })
C.lobby.RefreshOptionDisplayData()
Check(MinigamesButton(C) == nil, 'non-host: unticking it removes the button')
Check(Count(FA_Grep(C.G, '[NuggetsLobby] on in this lobby')) == 2, 'switched on twice in all (no repeats)')

Done()
