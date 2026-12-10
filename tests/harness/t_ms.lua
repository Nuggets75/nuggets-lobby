dofile(FA_HARNESS .. '/tlib.lua')
local A = NewPlayer('Alice', 'mod')
local ok, err = pcall(A.G.import, '/lua/ui/dialogs/mapselect.lua')
print('mapselect', ok)
for _, l in ipairs(Warnings(A)) do print(string.sub(l, 1, 300)) end
