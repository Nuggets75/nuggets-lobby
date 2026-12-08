-- Options: the lobby's option list and the Game Options window show only the options of mods
-- in use, the base game's always; the list is put back after every call.
dofile(FA_HARNESS .. '/tlib.lua')

local A = NewPlayer('Alice', 'mod', { host = true })
OpenLobby(A)
local G = A.G
local S = ModCode(A).State()
local opts = G.import('/lua/ui/lobby/lobbyoptions.lua')
local full = opts.AIOpts

local function KeySet(list)
    local t = {}
    for _, o in ipairs(list) do t[o.key] = (t[o.key] or 0) + 1 end
    return t
end

local fullKeys = KeySet(full)
print('== the lobby\'s AI option list (all installed mods)')
for _, k in ipairs({ 'TestSimOpt', 'TestSimOpt2', 'TestUiOpt', 'TestRedeclareOwn', 'Victory', 'CheatMult', 'BuildMult' }) do
    Check(fullKeys[k] ~= nil, 'has ' .. k)
end

-- what RefreshOptionDisplayData sees
local seen = nil
local realRefresh = S.orig.RefreshOptionDisplayData
S.orig.RefreshOptionDisplayData = function(scenarioInfo)
    seen = KeySet(G.import('/lua/ui/lobby/lobbyoptions.lua').AIOpts)
end
local gameInfo = { GameMods = {}, GameOptions = {}, PlayerOptions = {} }
SetLobbyLocal(A.lobby, 'gameInfo', gameInfo)

print('== no sim mods in the game, UI mod testui ticked')
A.lobby.RefreshOptionDisplayData()
Check(seen ~= nil, 'the lobby function ran')
Check(not seen.TestSimOpt and not seen.TestSimOpt2, 'sim mod options hidden')
Check(not seen.TestRedeclareOwn, "the redeclaring mod's own option hidden")
Check(seen.TestUiOpt == 1, 'ticked UI mod option shown')
Check(seen.CheatMult == 1 and seen.BuildMult == 1, 'base AI options shown (also one a mod redeclares)')
Check(seen.Victory == 1, 'a base game option a mod copied into the AI list stays (as the launch wrapper does)')
Check(opts.AIOpts == full, 'the full list is put back afterwards')

print('== the host enables testsim')
gameInfo.GameMods = { ['testsim-uid'] = true }
A.lobby.RefreshOptionDisplayData()
Check(seen.TestSimOpt == 1 and seen.TestSimOpt2 == 1, 'its options shown')
Check(not seen.TestRedeclareOwn, 'the other sim mod still hidden')

print('== at launch GameMods is a list of mod infos')
gameInfo.GameMods = { { uid = 'testredeclare-uid', name = 'x' } }
A.lobby.RefreshOptionDisplayData()
Check(seen.TestRedeclareOwn == 1 and not seen.TestSimOpt, 'read from the list')

print('== the mod unticked')
gameInfo.GameMods = {}
G.SetPreference('active_mods', { ['testui-uid'] = true })
A.lobby.RefreshOptionDisplayData()
Check(seen.TestSimOpt == 1 and seen.TestRedeclareOwn == 1, 'every option shown')
G.SetPreference('active_mods', { ['testui-uid'] = true, ['nuggets-lobby-v7'] = true })

print('== an error in the lobby function leaves the list filtered until the next call')
S.orig.RefreshOptionDisplayData = function() error('boom') end
local ok = pcall(A.lobby.RefreshOptionDisplayData)
Check(not ok, 'the error reaches the caller')
Check(opts.AIOpts ~= full, 'list still filtered right after')
S.orig.RefreshOptionDisplayData = function() seen = KeySet(G.import('/lua/ui/lobby/lobbyoptions.lua').AIOpts) end
A.lobby.RefreshOptionDisplayData()
Check(opts.AIOpts == full, 'the next call puts it back')

print("== FAF's own RefreshOptionDisplayData under the filter")
S.orig.RefreshOptionDisplayData = realRefresh
local gui = A.gui
gui.OptionContainer = FA_STUB('OptionContainer')
gameInfo.GameOptions = { TestSimOpt = 'b', TestUiOpt = 'b', CheatMult = '2.0' }
local okReal, errReal = pcall(A.lobby.RefreshOptionDisplayData, {})
Check(okReal, "runs (" .. tostring(errReal and string.sub(tostring(errReal), 1, 200)) .. ')')
local formatted = ModCode(A).Local('formattedOptions')
local text = ''
for _, o in ipairs(formatted or {}) do text = text .. ' ' .. tostring(o.text) end
print('    formatted:' .. string.sub(text, 1, 400))
Check(string.find(text, 'TestUiOpt', 1, true) ~= nil, 'the option list shows the ticked UI mod option set off its default')
Check(string.find(text, 'TestSimOpt', 1, true) == nil, 'but not the option of a sim mod not in the game')
Check(opts.AIOpts == full, 'list put back')

print('== the Game Options window')
local ms = G.import('/lua/ui/dialogs/mapselect.lua')
Check(rawget(ms, 'RefreshOptions') == S.map.wrap, 'mapselect.RefreshOptions wrapped')
local origRefresh = S.map.orig
local Options = nil
local i = 1
while true do
    local n, v = debug.getupvalue(origRefresh, i)
    if n == nil then break end
    if n == 'Options' then Options = i end
    i = i + 1
end
local function WindowKeys()
    local _, list = debug.getupvalue(origRefresh, Options)
    local t = {}
    for _, row in ipairs(list) do if row.type == 'option' then t[row.data.key] = true end end
    return t
end
-- opening the window
rawget(ms, 'RefreshOptions')(true)
local w = WindowKeys()
Check(w.TestUiOpt and not w.TestSimOpt and w.CheatMult, 'window: only options in use (and the base game\'s)')
Check(opts.AIOpts == full, 'list put back')
-- a map change keeps the filter
local container = FakeControl('OptionContainer')
local calc = 0
function container:CalcVisible() calc = calc + 1 end
local setupUp = nil
i = 1
while true do
    local n = debug.getupvalue(rawget(ms, 'SetupOptionsPanel'), i)
    if n == nil then break end
    if n == 'OptionContainer' then debug.setupvalue(rawget(ms, 'SetupOptionsPanel'), i, container) end
    i = i + 1
end
rawget(ms, 'RefreshOptions')(false)
w = WindowKeys()
Check(w.TestUiOpt and not w.TestSimOpt, 'map change: still filtered')
-- the host enables testsim from the window's own Mods button
SetLobbyLocal(A.lobby, 'HostUtils', { UpdateMods = function() end })
gameInfo.GameMods = { ['testsim-uid'] = true }
calc = 0
A.lobby.OnModsChanged({ ['testsim-uid'] = true }, { ['testui-uid'] = true, ['nuggets-lobby-v7'] = true }, true)
w = WindowKeys()
Check(w.TestSimOpt and w.TestSimOpt2, 'mods changed: the open window shows the new options')
Check(calc >= 1, 'and redraws')
-- window closed
container._destroyed = true
calc = 0
A.lobby.OnModsChanged({}, { ['testui-uid'] = true, ['nuggets-lobby-v7'] = true }, true)
Check(calc == 0, 'closed window left alone')

Check(Count(Warnings(A, '[NuggetsLobby]')) == 0, 'no warnings from the mod')
for _, l in ipairs(Warnings(A, '[NuggetsLobby]')) do print('    ' .. string.sub(l, 1, 300)) end
Done()
