dofile(FA_HARNESS .. '/t_gamesui.lua')
local A = GamePlayer('Alice')
A.G.GetPreference = A.G.GetPreference
local Games = A.G.import('/nuggetslobby/minigames.lua')
Run(0.5)
for _, key in ipairs({ 'minesweeper', 'dragonsweeper', 'lagclicker', 'battleshipbot', 'snake', 'sudoku' }) do
    local ok, err = pcall(Games.PlaySolo, key)
    print(key, ok, err)
    Run(6)
    Dump(A, 'bundle-' .. key)
    -- close every window: destroy the layer's children
    local layer = Games.Layer()
    for _, c in ipairs(A.G.FA_CONTROLS) do
        if not rawget(c, '_destroyed') and c._fc.parent == layer then pcall(function() c:Destroy() end) end
    end
    Run(0.5)
end
for _, l in ipairs(Errors(A)) do print('  ' .. string.sub(l, 1, 300)) end
