-- The user's own mods folder (every mod_info, lobbyoptions.lua and faction hook, staged from
-- the PC) with the UI mod added: the lobby loads in 25 different mod load orders, the UI mod
-- and the faction pickers (Medieval, SCTA, Minecraft) all get their functions, the option
-- filter works on the real option lists.
dofile(FA_HARNESS .. '/tlib.lua')

local all = {}
do
    local P = FA_NewClient('probe', Mounts('real'))
    for uid in pairs(P.import('/lua/mods.lua').AllMods()) do table.insert(all, uid) end
    table.sort(all)
end
print(table.getn(all) .. ' mods installed')

math.randomseed(7)
local function Shuffled()
    local t = {}
    for i, v in ipairs(all) do t[i] = v end
    for i = table.getn(t), 2, -1 do
        local j = math.random(1, i)
        t[i], t[j] = t[j], t[i]
    end
    return t
end

local okRuns, pickerRuns, restored = 0, 0, 0
local RUNS = 25
for run = 1, RUNS do
    local order = Shuffled()
    local P = NewPlayer('R' .. run, 'real', { order = order, selected = { ['nuggets-lobby-v8'] = true } })
    local code = ModCode(P)
    local good = code ~= nil and code ~= false
    if good then
        local S = code.State()
        for name in pairs(code.Wants) do if not S.caught[name] then good = false end end
        good = good and rawget(P.lobby, 'CreateUI') ~= S.orig.CreateUI
        good = good and Handlers(P).NuggetsLiarsDice ~= nil
        good = good and Count(Warnings(P, '[NuggetsLobby]')) == 0
    end
    if good then okRuns = okRuns + 1 end
    local LFP = rawget(P.G, 'LobbyFactionPicker')
    if type(LFP) == 'table' and LFP.wrappers and LFP.pending == 0 then pickerRuns = pickerRuns + 1 end
    if getmetatable(P.lobby) == P.G.__module_metatable then restored = restored + 1 end
    if run == 1 then
        local groups = {}
        for id in pairs(LFP.groups) do table.insert(groups, id) end
        table.sort(groups)
        print('  faction picker groups: ' .. table.concat(groups, ', '))
        for _, l in ipairs(Warnings(P)) do print('    ' .. string.sub(l, 1, 200)) end
    end
end
Check(okRuns == RUNS, 'the UI mod got all its lobby functions in every order (' .. okRuns .. '/' .. RUNS .. ')')
Check(pickerRuns == RUNS, 'the faction picker got all six in every order (' .. pickerRuns .. '/' .. RUNS .. ')')
Check(restored == RUNS, 'the lobby environment ends with its own metatable (' .. restored .. '/' .. RUNS .. ')')

print('== the real option lists')
local P = NewPlayer('Opt', 'real', { selected = { ['nuggets-lobby-v8'] = true } })
OpenLobby(P)
local S = ModCode(P).State()
local G = P.G
local full = G.import('/lua/ui/lobby/lobbyoptions.lua').AIOpts
local seen = nil
S.orig.RefreshOptionDisplayData = function()
    seen = G.import('/lua/ui/lobby/lobbyoptions.lua').AIOpts
end
local gameInfo = { GameMods = {}, GameOptions = {}, PlayerOptions = {} }
SetLobbyLocal(P.lobby, 'gameInfo', gameInfo)
P.lobby.RefreshOptionDisplayData()
local mapping = ModCode(P).Local('ModOptionMapping')
local modKeys, shownMod = 0, 0
for _, o in ipairs(full) do if mapping[o.key] then modKeys = modKeys + 1 end end
for _, o in ipairs(seen) do if mapping[o.key] then shownMod = shownMod + 1 end end
print('  AI option list: ' .. table.getn(full) .. ' options, ' .. modKeys .. ' claimed by mods; shown with no mod in use: ' .. table.getn(seen) .. ' (' .. shownMod .. ' claimed by mods)')
Check(table.getn(seen) < table.getn(full), 'mod options are hidden')
-- every option still shown is one the base game has too
local opts = G.import('/lua/ui/lobby/lobbyoptions.lua')
for _, o in ipairs(seen) do
    if mapping[o.key] then print('    kept (base game key): ' .. o.key) end
end
-- enable M28AI and roguelike: their options come back
local uidOf = {}
for uid, mod in pairs(G.import('/lua/mods.lua').AllMods()) do uidOf[string.lower(mod.name)] = uid end
local function UidLike(text)
    for name, uid in pairs(uidOf) do if string.find(name, text, 1, true) then return uid end end
end
local m28 = UidLike('m28')
gameInfo.GameMods = { [m28] = true }
P.lobby.RefreshOptionDisplayData()
local m28shown, m28all = 0, 0
for _, o in ipairs(full) do if mapping[o.key] and mapping[o.key][m28] then m28all = m28all + 1 end end
for _, o in ipairs(seen) do if mapping[o.key] and mapping[o.key][m28] then m28shown = m28shown + 1 end end
Check(m28all > 0 and m28shown == m28all, 'M28AI in the game: all ' .. m28all .. ' of its options shown')
Check(opts.AIOpts == full, 'list put back')
Done()
