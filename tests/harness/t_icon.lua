dofile(FA_HARNESS .. '/tlib.lua')
local P = NewPlayer('Alice', 'mod')
local mod = P.G.import('/lua/mods.lua').AllMods()['nuggets-lobby-v7']
Check(mod and mod.icon == '/mods/NuggetsLobby/icon.png', 'mod_info icon path')
Check(P.G.DiskGetFileInfo(mod.icon) ~= false, 'the mod manager finds the icon (no fallback)')
Done()
