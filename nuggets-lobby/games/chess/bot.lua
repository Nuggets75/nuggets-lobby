-- Nuggets custom lobby: the chess computer.
--
-- Alpha-beta search with iterative deepening, a quiet-position search over captures, null
-- moves, killer moves and a history table. The evaluation is material plus piece-square
-- tables (Tomasz Michniewski's "simplified evaluation function"), with a separate king and
-- pawn table for the endgame.
--
-- Think() can run in a coroutine: every opts.slice.nodes positions it gives the frame back
-- (opts.yield), so the lobby stays smooth while it thinks, and it stops when its time is up.
-- It is pure Lua: in FA an engine function called inside a coroutine made with
-- coroutine.create crashes the game, so its clock (opts.now) must not be one.
--
-- Levels 1 to 6. The low levels look at every move with a small search, add noise to the
-- scores and sometimes play a random move, so they make human-like mistakes.

local ROOT = string.gsub(__moduleinfo.name, 'chess/[^/]*$', '')
local Rules = import(ROOT .. 'chess/rules.lua')

local floor = math.floor
local Make, Unmake, Pseudo, Attacked = Rules.Make, Rules.Unmake, Rules.Pseudo, Rules.Attacked
local MakeNull, UnmakeNull = Rules.MakeNull, Rules.UnmakeNull

MATE = 100000
local INF = 1000000

LEVELS = {
    { name = 'Level 1', depth = 1, time = 0.6, noise = 250, random = 0.3,  quiet = false },
    { name = 'Level 2', depth = 1, time = 0.8, noise = 120, random = 0.12, quiet = true },
    { name = 'Level 3', depth = 2, time = 1.0, noise = 60,  random = 0.04, quiet = true },
    { name = 'Level 4', depth = 3, time = 1.5, noise = 25,  random = 0,    quiet = true },
    { name = 'Level 5', depth = 4, time = 2.5, noise = 0,   random = 0,    quiet = true },
    { name = 'Level 6', depth = 7, time = 4.0, noise = 0,   random = 0,    quiet = true },
}

----------------------------------------------------------------------------
-- evaluation tables
----------------------------------------------------------------------------

-- rank 8 first, as the board is drawn for White
local PST = {
    { -- pawn
         0,   0,   0,   0,   0,   0,   0,   0,
        50,  50,  50,  50,  50,  50,  50,  50,
        10,  10,  20,  30,  30,  20,  10,  10,
         5,   5,  10,  25,  25,  10,   5,   5,
         0,   0,   0,  20,  20,   0,   0,   0,
         5,  -5, -10,   0,   0, -10,  -5,   5,
         5,  10,  10, -20, -20,  10,  10,   5,
         0,   0,   0,   0,   0,   0,   0,   0 },
    { -- knight
       -50, -40, -30, -30, -30, -30, -40, -50,
       -40, -20,   0,   0,   0,   0, -20, -40,
       -30,   0,  10,  15,  15,  10,   0, -30,
       -30,   5,  15,  20,  20,  15,   5, -30,
       -30,   0,  15,  20,  20,  15,   0, -30,
       -30,   5,  10,  15,  15,  10,   5, -30,
       -40, -20,   0,   5,   5,   0, -20, -40,
       -50, -40, -30, -30, -30, -30, -40, -50 },
    { -- bishop
       -20, -10, -10, -10, -10, -10, -10, -20,
       -10,   0,   0,   0,   0,   0,   0, -10,
       -10,   0,   5,  10,  10,   5,   0, -10,
       -10,   5,   5,  10,  10,   5,   5, -10,
       -10,   0,  10,  10,  10,  10,   0, -10,
       -10,  10,  10,  10,  10,  10,  10, -10,
       -10,   5,   0,   0,   0,   0,   5, -10,
       -20, -10, -10, -10, -10, -10, -10, -20 },
    { -- rook
         0,   0,   0,   0,   0,   0,   0,   0,
         5,  10,  10,  10,  10,  10,  10,   5,
        -5,   0,   0,   0,   0,   0,   0,  -5,
        -5,   0,   0,   0,   0,   0,   0,  -5,
        -5,   0,   0,   0,   0,   0,   0,  -5,
        -5,   0,   0,   0,   0,   0,   0,  -5,
        -5,   0,   0,   0,   0,   0,   0,  -5,
         0,   0,   0,   5,   5,   0,   0,   0 },
    { -- queen
       -20, -10, -10,  -5,  -5, -10, -10, -20,
       -10,   0,   0,   0,   0,   0,   0, -10,
       -10,   0,   5,   5,   5,   5,   0, -10,
        -5,   0,   5,   5,   5,   5,   0,  -5,
         0,   0,   5,   5,   5,   5,   0,  -5,
       -10,   5,   5,   5,   5,   5,   0, -10,
       -10,   0,   5,   0,   0,   0,   0, -10,
       -20, -10, -10,  -5,  -5, -10, -10, -20 },
    { -- king, middle game
       -30, -40, -40, -50, -50, -40, -40, -30,
       -30, -40, -40, -50, -50, -40, -40, -30,
       -30, -40, -40, -50, -50, -40, -40, -30,
       -30, -40, -40, -50, -50, -40, -40, -30,
       -20, -30, -30, -40, -40, -30, -30, -20,
       -10, -20, -20, -20, -20, -20, -20, -10,
        20,  20,   0,   0,   0,   0,  20,  20,
        20,  30,  10,   0,   0,  10,  30,  20 },
}
local KING_END = {
   -50, -40, -30, -20, -20, -30, -40, -50,
   -30, -20, -10,   0,   0, -10, -20, -30,
   -30, -10,  20,  30,  30,  20, -10, -30,
   -30, -10,  30,  40,  40,  30, -10, -30,
   -30, -10,  30,  40,  40,  30, -10, -30,
   -30, -10,  20,  30,  30,  20, -10, -30,
   -30, -30,   0,   0,   0,   0, -30, -30,
   -50, -30, -30, -30, -30, -30, -30, -50 }
-- passed-pawn-ish bonus by rank in the endgame (rank 1..8)
local PAWN_END = { 0, 0, 5, 15, 30, 55, 90, 0 }

local VALUE_MG = { 100, 320, 330, 500, 900, 0 }
local VALUE_EG = { 120, 300, 330, 520, 920, 0 }
local PHASE = { 0, 1, 1, 2, 4, 0 }
-- for ordering captures
local VICTIM = { 1, 3, 3, 5, 9, 20 }

local MG, EG, PH = {}, {}, {}
local function BuildTables()
    for p = 0, 14 do
        MG[p] = {}
        EG[p] = {}
        PH[p] = 0
        for sq = 0, 119 do
            MG[p][sq] = 0
            EG[p][sq] = 0
        end
    end
    for t = 1, 6 do
        PH[t] = PHASE[t]
        PH[t + 8] = PHASE[t]
        for r = 1, 8 do
            for f = 1, 8 do
                local sq = Rules.Square(f, r)
                local wi = (8 - r) * 8 + f        -- White reads the table as drawn
                local bi = (r - 1) * 8 + f        -- Black reads it upside down
                local wmg, bmg = PST[t][wi], PST[t][bi]
                local weg, beg = wmg, bmg
                if t == 6 then weg, beg = KING_END[wi], KING_END[bi] end
                if t == 1 then weg, beg = PAWN_END[r], PAWN_END[9 - r] end
                MG[t][sq] = VALUE_MG[t] + wmg
                EG[t][sq] = VALUE_EG[t] + weg
                MG[t + 8][sq] = -(VALUE_MG[t] + bmg)
                EG[t + 8][sq] = -(VALUE_EG[t] + beg)
            end
        end
    end
end
BuildTables()

--- Gives `pos` the evaluation tables (Make and Unmake then keep the score).
function Prepare(pos)
    pos.MG, pos.EG, pos.PH = MG, EG, PH
    local mg, eg, phase = 0, 0, 0
    for sq = 21, 98 do
        local p = pos.b[sq]
        if p ~= Rules.EMPTY and p ~= Rules.OFF then
            mg = mg + MG[p][sq]
            eg = eg + EG[p][sq]
            phase = phase + PH[p]
        end
    end
    pos.mg, pos.eg, pos.phase = mg, eg, phase
    return pos
end

--- Score for the side to move, in centipawns.
function Evaluate(pos)
    local ph = pos.phase
    if ph > 24 then ph = 24 end
    local score = (pos.mg * ph + pos.eg * (24 - ph)) / 24
    if pos.side == Rules.BLACK then score = -score end
    return score + 10
end

----------------------------------------------------------------------------
-- search
----------------------------------------------------------------------------

local S = nil   -- the running search

local function TimeUp()
    S.nodes = S.nodes + 1
    S.count = S.count + 1
    if S.count >= 100 then
        S.count = 0
        if S.yield then
            S.sinceYield = S.sinceYield + 100
            if S.sinceYield >= S.budget.nodes then
                S.sinceYield = 0
                S.yield()
            end
        end
        if S.now() - S.started >= S.limit and S.depthDone >= S.minDepth then
            S.stop = true
            return true
        end
    end
    return S.stop
end

local function KingSafe(pos, side)
    if side == Rules.WHITE then return not Attacked(pos.b, pos.kw, Rules.BLACK) end
    return not Attacked(pos.b, pos.kb, Rules.WHITE)
end

-- move ordering scores into sc (1..n)
local function Order(pos, ml, n, sc, ply, best)
    local b = pos.b
    local k1, k2 = S.killers1[ply], S.killers2[ply]
    local hist = S.history
    for i = 1, n do
        local m = ml[i]
        local rest = floor(m / 128)
        local from = m - rest * 128
        local rest2 = floor(rest / 128)
        local to = rest - rest2 * 128
        local kind = floor(rest2 / 8)
        local promo = rest2 - kind * 8
        local s
        if m == best then
            s = 1000000
        else
            local cap = b[to]
            if cap ~= 0 or kind == 2 then
                local victim = 1
                if cap ~= 0 then victim = VICTIM[Rules.TypeOf(cap)] end
                s = 100000 + victim * 100 - VICTIM[Rules.TypeOf(b[from])]
            elseif promo > 0 then
                s = 90000 + promo
            elseif m == k1 then
                s = 80000
            elseif m == k2 then
                s = 79000
            else
                s = hist[from + to * 128] or 0
            end
        end
        sc[i] = s
    end
end

-- picks the best-ordered move left at position i (selection sort, one step)
local function Pick(ml, sc, i, n)
    local bi, bs = i, sc[i]
    for j = i + 1, n do
        if sc[j] > bs then bi, bs = j, sc[j] end
    end
    if bi ~= i then
        ml[i], ml[bi] = ml[bi], ml[i]
        sc[i], sc[bi] = sc[bi], sc[i]
    end
    return ml[i]
end

local Quiesce

Quiesce = function(pos, alpha, beta, qdepth)
    if TimeUp() then return 0 end
    local stand = Evaluate(pos)
    if stand >= beta then return beta end
    if stand > alpha then alpha = stand end
    if qdepth > 8 then return alpha end
    local ml, sc = {}, {}
    local n = Pseudo(pos, ml, true)
    Order(pos, ml, n, sc, 0, 0)
    local side = pos.side
    for i = 1, n do
        local m = Pick(ml, sc, i, n)
        Make(pos, m)
        if KingSafe(pos, side) then
            local score = -Quiesce(pos, -beta, -alpha, qdepth + 1)
            Unmake(pos)
            if S.stop then return 0 end
            if score >= beta then return beta end
            if score > alpha then alpha = score end
        else
            Unmake(pos)
        end
    end
    return alpha
end

local function Search(pos, depth, alpha, beta, ply, allowNull)
    local inCheck = Rules.InCheck(pos)
    if inCheck then depth = depth + 1 end
    if depth <= 0 then
        if S.quiet then return Quiesce(pos, alpha, beta, 0) end
        return Evaluate(pos)
    end
    if TimeUp() then return 0 end
    if ply > 0 and pos.half >= 100 then return 0 end

    -- null move: if passing still beats beta, this position is good enough
    if allowNull and not inCheck and depth >= 3 and ply > 0 and beta < MATE - 1000 then
        local own = 0
        for sq = 21, 98 do
            local p = pos.b[sq]
            if p ~= 0 and p ~= 7 and Rules.SideOf(p) == pos.side then
                local t = Rules.TypeOf(p)
                if t ~= 1 and t ~= 6 then own = own + 1 end
            end
        end
        if own > 0 then
            MakeNull(pos)
            local score = -Search(pos, depth - 3, -beta, -beta + 1, ply + 1, false)
            UnmakeNull(pos)
            if S.stop then return 0 end
            if score >= beta then return beta end
        end
    end

    local ml, sc = {}, {}
    local n = Pseudo(pos, ml, false)
    Order(pos, ml, n, sc, ply, 0)
    local side = pos.side
    local legal = 0
    for i = 1, n do
        local m = Pick(ml, sc, i, n)
        Make(pos, m)
        if KingSafe(pos, side) then
            legal = legal + 1
            local score = -Search(pos, depth - 1, -beta, -alpha, ply + 1, true)
            Unmake(pos)
            if S.stop then return 0 end
            if score >= beta then
                -- a quiet move that refutes: remember it for the siblings
                local rest = floor(m / 128)
                local to = rest - floor(rest / 128) * 128
                if pos.b[to] == 0 then
                    if S.killers1[ply] ~= m then
                        S.killers2[ply] = S.killers1[ply]
                        S.killers1[ply] = m
                    end
                    local key = (m - rest * 128) + to * 128
                    S.history[key] = math.min(70000, (S.history[key] or 0) + depth * depth)
                end
                return beta
            end
            if score > alpha then alpha = score end
        else
            Unmake(pos)
        end
    end
    if legal == 0 then
        if inCheck then return -MATE + ply end
        return 0
    end
    return alpha
end

-- every root move with its score (full window): for the noisy low levels
local function ScoreAll(pos, moves, depth)
    local scores = {}
    for i = 1, table.getn(moves) do
        Make(pos, moves[i])
        scores[i] = -Search(pos, depth - 1, -INF, INF, 1, false)
        Unmake(pos)
        if S.stop then break end
    end
    return scores
end

-- iterative deepening: the best move of the deepest finished search
local function Deepen(pos, moves, maxDepth)
    local best = moves[1]
    local bestScore = -INF
    for depth = 1, maxDepth do
        local alpha = -INF
        local iterBest, iterScore = nil, -INF
        -- the previous best first
        local order = { best }
        for i = 1, table.getn(moves) do
            if moves[i] ~= best then table.insert(order, moves[i]) end
        end
        for i = 1, table.getn(order) do
            local m = order[i]
            Make(pos, m)
            local score = -Search(pos, depth - 1, -INF, -alpha, 1, true)
            Unmake(pos)
            if S.stop then break end
            if score > alpha or iterBest == nil then
                alpha = score
                iterBest, iterScore = m, score
            end
        end
        if S.stop then
            -- a better move found in the unfinished search is still better
            if iterBest and iterScore > bestScore and iterBest ~= best then
                best, bestScore = iterBest, iterScore
            end
            break
        end
        best, bestScore = iterBest, iterScore
        S.depthDone = depth
        -- a forced mate found: no need to look deeper
        if bestScore > MATE - 1000 or bestScore < -MATE + 1000 then break end
    end
    return best, bestScore
end

--- Picks a move for the side to move in `pos` (a rules position, not changed).
--- opts = {
---   level = 1..6, now = fn() seconds, rand = fn() 0..1,
---   yield = fn() (optional) and slice = { nodes = positions between yields } (with yield),
---   limit = seconds at most (optional, from the clock), avoid = { [move] = true } (moves
---   that would repeat the position, avoided when the computer is ahead)
--- }
--- Returns the move number (nil when there is no legal move) and its score.
function Think(position, opts)
    local level = LEVELS[opts.level or 3] or LEVELS[3]
    local pos = Prepare(Rules.Copy(position))
    local moves = Rules.LegalList(pos)
    local n = table.getn(moves)
    if n == 0 then return nil, 0 end
    local rand = opts.rand or math.random
    local now = opts.now
    local limit = level.time
    if opts.limit and opts.limit < limit then limit = math.max(0.15, opts.limit) end
    S = {
        nodes = 0, count = 0, stop = false, now = now, yield = opts.yield,
        budget = opts.slice or { nodes = 300 }, sinceYield = 0,
        started = now(), limit = limit, depthDone = 0, minDepth = 1,
        quiet = level.quiet, killers1 = {}, killers2 = {}, history = {},
    }
    if n == 1 then return moves[1], 0 end

    -- not repeating a position while ahead
    if opts.avoid and Evaluate(pos) > 50 then
        local kept = {}
        for i = 1, n do
            if not opts.avoid[moves[i]] then table.insert(kept, moves[i]) end
        end
        if table.getn(kept) > 0 then moves = kept end
        n = table.getn(moves)
    end

    if level.random > 0 and rand() < level.random then
        return moves[floor(rand() * n) + 1], 0
    end

    if level.noise > 0 then
        S.minDepth = level.depth
        local scores = ScoreAll(pos, moves, level.depth)
        local best, bestScore = moves[1], -INF
        for i = 1, table.getn(scores) do
            local s = scores[i]
            -- mates are never blurred
            if s < MATE - 1000 and s > -MATE + 1000 then
                s = s + (rand() * 2 - 1) * level.noise
            end
            if s > bestScore then best, bestScore = moves[i], s end
        end
        return best, bestScore
    end
    return Deepen(pos, moves, level.depth)
end

--- Nodes searched by the last Think (tests).
function LastNodes()
    return S and S.nodes or 0
end
