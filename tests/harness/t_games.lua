-- The games folder loads from wherever it is (the mod's games folder, or /nuggetslobby/ with
-- the launch wrapper), and every file it refers to is there.
dofile(FA_HARNESS .. '/tlib.lua')

local MODULES = { 'ui.lua', 'minigames.lua', 'snake.lua', 'sudoku.lua', 'minesweeper.lua', 'hub.lua',
                  'liarsdice/rules.lua', 'liarsdice/bot.lua', 'liarsdice/table.lua', 'liarsdice/view.lua',
                  'chess/rules.lua', 'chess/bot.lua', 'chess/net.lua', 'chess/view.lua', 'chess/openings.lua',
                  'bomber/rules.lua', 'bomber/net.lua', 'bomber/view.lua',
                  'battleship/rules.lua', 'battleship/net.lua', 'battleship/view.lua' }

local function Upvalue(fn, name)
    local i = 1
    while true do
        local n, v = debug.getupvalue(fn, i)
        if n == nil then return nil end
        if n == name then return v end
        i = i + 1
    end
end

local function Run(P, root)
    print('== games from ' .. root .. ' (' .. P.kind .. ')')
    local G = P.G
    local mods = {}
    for _, m in ipairs(MODULES) do
        local ok, mod = pcall(G.import, root .. m)
        Check(ok, 'loads ' .. m .. (ok and '' or (': ' .. string.sub(tostring(mod), 1, 300))))
        mods[m] = ok and mod or nil
    end
    local ui = mods['ui.lua']
    Check(ui and ui.ART == root .. 'art/', 'ui.ART is ' .. tostring(ui and ui.ART))
    for _, f in ipairs({ 'gloss.png', 'ic_chess.png', 'ic_battleship.png', 'ic_snake.png', 'ic_sudoku.png',
                         'ic_mines.png', 'ic_dragon.png', 'ic_lag.png', 'ic_bsbot.png', 'ic_liarsdice.png',
                         'ic_players.png', 'ic_solo.png' }) do
        Check(G.exists(ui.ART .. f), 'exists ' .. f)
    end
    -- every die picture the table window can ask for
    local view = mods['liarsdice/view.lua']
    -- locals of the module, found through its functions' upvalues (and theirs)
    local function Find(fn, name, depth)
        if depth > 3 or type(fn) ~= 'function' then return nil end
        local i = 1
        while true do
            local n, v = debug.getupvalue(fn, i)
            if n == nil then return nil end
            if n == name then return v end
            local deeper = Find(v, name, depth + 1)
            if deeper then return deeper end
            i = i + 1
        end
    end
    local art = nil
    for k, v in pairs(view) do
        if type(v) == 'function' then art = art or Find(v, 'ART', 0) end
    end
    Check(art == root .. 'liarsdice/art/', 'view ART is ' .. tostring(art))
    local missing = {}
    local DieTex = nil
    for k, v in pairs(view) do
        if type(v) == 'function' then DieTex = DieTex or Upvalue(v, 'DieTex') end
    end
    for k, v in pairs(view) do
        if type(v) == 'function' then DieTex = DieTex or Find(v, 'DieTex', 0) end
    end
    Check(DieTex ~= nil, 'found the die picture function')
    if DieTex then
        local n = 0
        for face = 1, 6 do
            for _, kind in ipairs({ 'n', 'h', 'w', 'x' }) do
                for _, small in ipairs({ false, true }) do
                    for _, wild in ipairs({ false, true }) do
                        local okK = true
                        -- 'w' only happens for a one with wild ones
                        if kind == 'w' and not (wild and face == 1) then okK = false end
                        if okK then
                            local tex = DieTex(face, kind, small, wild)
                            n = n + 1
                            if not G.exists(tex) then table.insert(missing, tex) end
                        end
                    end
                end
            end
        end
        Check(table.getn(missing) == 0, 'all ' .. n .. ' die pictures exist' .. (missing[1] and (' (missing ' .. missing[1] .. ')') or ''))
    end
    for _, f in ipairs({ 'table.png', 'sq.png', 'heart.png', 'heart0.png', 'crown.png', 's1.png' }) do
        Check(G.exists(art .. f), 'exists liarsdice/art/' .. f)
    end
    -- chess pictures
    local missingChess = {}
    for _, side in ipairs({ 'w', 'b' }) do
        for _, l in ipairs({ 'P', 'N', 'B', 'R', 'Q', 'K' }) do
            for _, pre in ipairs({ '', 's_', 'm_' }) do
                local f = root .. 'chess/art/' .. pre .. side .. l .. '.png'
                if not G.exists(f) then table.insert(missingChess, f) end
            end
        end
    end
    for _, f in ipairs({ 'board_w.png', 'board_b.png', 'dot.png', 'ring.png', 'pdot.png', 'pring.png', 'check.png', 'promo.png', 'promo_hi.png', 'm_rK.png' }) do
        if not G.exists(root .. 'chess/art/' .. f) then table.insert(missingChess, f) end
    end
    Check(table.getn(missingChess) == 0, 'chess pictures exist' .. (missingChess[1] and (' (missing ' .. missingChess[1] .. ')') or ''))
    local okO, op = pcall(G.import, root .. 'chess/openings.lua')
    local nOpen = 0
    if okO then for k in pairs(op.NAMES) do nOpen = nOpen + 1 end end
    Check(nOpen > 3000, 'opening names load: ' .. nOpen)
    -- every Blast Arena picture the window can ask for
    local missingB = {}
    local function NeedB(f) if not G.exists(root .. 'bomber/art/' .. f) then table.insert(missingB, f) end end
    for _, th in ipairs({ 'grass', 'desert', 'snow', 'lava', 'metal' }) do
        NeedB('hard_' .. th .. '.png'); NeedB('soft_' .. th .. '.png')
        NeedB('floor_' .. th .. '_15x13.png'); NeedB('floor_' .. th .. '_19x15.png')
    end
    for _, k in ipairs({ 'c', 'h', 'v', 'l', 'r', 'u', 'd' }) do NeedB('flame_' .. k .. '.png') end
    for _, k in ipairs({ 'b', 'f', 's', 'k', 't', 'h', 'm', 'x' }) do NeedB('item_' .. k .. '.png') end
    for _, c in ipairs({ 'red', 'blue', 'green', 'yellow', 'orange', 'purple', 'cyan', 'pink' }) do
        for d = 1, 4 do for st = 0, 2 do NeedB('p_' .. c .. '_' .. d .. '_' .. st .. '.png') end end
        NeedB('p_' .. c .. '_dead.png'); NeedB('face_' .. c .. '.png')
    end
    for _, f in ipairs({ 'bomb.png', 'bomb_flash.png', 'burn.png', 'mine.png', 'shield.png', 'curse.png' }) do NeedB(f) end
    Check(table.getn(missingB) == 0, 'Blast Arena pictures exist' .. (missingB[1] and (' (missing ' .. missingB[1] .. ')') or ''))
    Check(G.exists(root .. 'art/ic_bomber.png'), 'exists ic_bomber.png')
    -- Battleship, Minesweeper, Snake and Sudoku pictures
    local missingS = {}
    local function Need(f) if not G.exists(root .. f) then table.insert(missingS, f) end end
    for _, k in ipairs({ 'carrier', 'battleship', 'cruiser', 'submarine', 'destroyer' }) do
        for _, v in ipairs({ '_h', '_v', '_h_sunk', '_v_sunk' }) do Need('battleship/art/ship_' .. k .. v .. '.png') end
        Need('battleship/art/mini_' .. k .. '.png'); Need('battleship/art/mini_' .. k .. '_sunk.png')
    end
    for _, f in ipairs({ 'sea.png', 'sea_enemy.png', 'miss.png', 'hit.png', 'aim.png' }) do Need('battleship/art/' .. f) end
    for _, n in ipairs({ 24, 32, 48 }) do
        for _, k in ipairs({ 'flag_', 'mine_', 'cross_' }) do Need('art/mines/' .. k .. n .. '.png') end
    end
    Need('art/mines/flag_icon.png'); Need('art/mines/clock_icon.png')
    for _, d in ipairs({ 'up', 'down', 'left', 'right' }) do Need('art/snake/eyes_' .. d .. '.png'); Need('art/snake/dead_' .. d .. '.png') end
    for _, f in ipairs({ 'apple.png', 'apple_icon.png', 'trophy.png' }) do Need('art/snake/' .. f) end
    for _, f in ipairs({ 'undo.png', 'erase.png', 'notes.png', 'hint.png' }) do Need('art/sudoku/' .. f) end
    Check(table.getn(missingS) == 0, 'Battleship, Minesweeper, Snake and Sudoku pictures exist' .. (missingS[1] and (' (missing ' .. missingS[1] .. ')') or ''))
    -- the bundled Minigames copy
    local M = mods['minigames.lua']
    local okB, has = pcall(M.HasBundle)
    Check(okB and has, 'the bundled games load (' .. tostring(has) .. ')')
    for _, l in ipairs(Warnings(P, 'Minigames')) do print('    ' .. string.sub(l, 1, 400)) end
    local mroot = root .. 'minigames/'
    for _, f in ipairs({ 'pieces/wp.png', 'pieces/bk.png', 'dragon/bat.png', 'textures/ring.dds', 'textures/circle_00.dds',
                         'songs/library.lua', 'modules/net.lua', 'modules/game.lua' }) do
        Check(G.exists(mroot .. f), 'exists minigames/' .. f)
    end
    -- Lag Clicker's module, as the window would load it
    local Current = Upvalue(M.HasBundle, 'Session') and Find(M.HasBundle, 'Current', 0)
    local s = nil
    for k, v in pairs(M) do
        if type(v) == 'function' then s = s or Find(v, 'Current', 0) end
    end
    Check(s ~= nil and s.shims and s.shims.NuggetsLobbyMinigamesRoot == mroot, 'the bundled copy is told its folder: ' .. tostring(s and s.shims.NuggetsLobbyMinigamesRoot))
    if s then
        local LoadModule = Find(M.HasBundle, 'LoadModule', 0)
        local okG, game = pcall(LoadModule, s, mroot .. 'modules/game.lua')
        Check(okG, 'Lag Clicker loads' .. (okG and '' or (': ' .. string.sub(tostring(game), 1, 300))))
        local names = {}
        for name in pairs(s.actions) do table.insert(names, name) end
        table.sort(names)
        Check(table.getn(names) == 4, 'the bundled games register their actions: ' .. table.concat(names, ', '))
        local okL, lib = pcall(G.import, mroot .. 'songs/library.lua')
        Check(okL, 'the song library loads')
    end
end

local A = NewPlayer('Alice', 'mod')
OpenLobby(A)
Run(A, '/mods/nuggetslobby/games/')

local W = NewPlayer('Walt', 'wrapper-new')
OpenLobby(W)
Run(W, '/nuggetslobby/')
Done()
