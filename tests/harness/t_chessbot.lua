-- Games against the computer through the real thread path (the way the lobby runs it):
-- every level, with and without a clock; the computer must answer every move, no warnings,
-- no engine function inside the search coroutine.
dofile(FA_HARNESS .. '/t_gamesui.lua')
math.randomseed(7)
local Cc = GamePlayer('Carol')
local function Svc(P) return P.G.import('/nuggetslobby/chess/net.lua').Get() end
local Rules = Cc.G.import('/nuggetslobby/chess/rules.lua')
local function View(P) return P.G.import('/nuggetslobby/chess/view.lua') end
local Games = Cc.G.import('/nuggetslobby/minigames.lua')
local setups = {
    { 1, 60, 0, 'w' }, { 2, 60, 0, 'b' }, { 3, 180, 2, 'w' }, { 4, 0, 0, 'b' }, { 5, 60, 0, 'w' }, { 6, 300, 3, 'b' },
}
local totalBot, slowest = 0, 0
for s = 1, table.getn(setups) do
    local lvl, base, inc, col = setups[s][1], setups[s][2], setups[s][3], setups[s][4]
    local svc = Svc(Cc)
    local old = svc:Active()
    if old then
        if not old.result then svc:Resign(old.gid) end
        svc:Close(old.gid)
    end
    svc:PlayComputer(lvl, base, inc, col)
    View(Cc).Open(Games.Layer(), svc)
    local G = svc:Active()
    local botMoves, waited, stuck = 0, 0, false
    local lastPly = Rules.Ply(G.g)
    local t0 = FA_CLOCK
    while not G.result and Rules.Ply(G.g) < 60 do
        local turn = Rules.Turn(G.g)
        if turn == G.mine then
            local legal = Rules.LegalList(G.g.pos)
            local m = legal[math.random(1, table.getn(legal))]
            svc:Move(G.gid, Rules.MoveToUci(m))
            Run(0.05)
            t0 = FA_CLOCK
        else
            Run(0.05)
            if Rules.Ply(G.g) ~= lastPly then
                botMoves = botMoves + 1
                local took = FA_CLOCK - t0
                if took > slowest then slowest = took end
            elseif FA_CLOCK - t0 > 30 then
                stuck = true
                break
            end
        end
        lastPly = Rules.Ply(G.g)
    end
    totalBot = totalBot + botMoves
    Check(not stuck, string.format('level %d %d+%d as %s: the computer answered every move (%d moves, ply %d, result %s)',
        lvl, base / 60, inc, col, botMoves, Rules.Ply(G.g), tostring(G.result)))
end
print(string.format('  computer moves %d, slowest %.1f s', totalBot, slowest))
Check(table.getn(FA_ENGINE_IN_COROUTINE) == 0, 'no engine function inside the search coroutine')
for _, l in ipairs(Errors(Cc)) do print('  ' .. string.sub(l, 1, 300)) end
Check(table.getn(Errors(Cc)) == 0, 'no warnings')
Check(table.getn(FA_THREAD_ERRORS) == 0, 'no thread errors')
Done()
