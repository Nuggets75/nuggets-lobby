-- Nuggets custom lobby: the rules of chess (no UI, no network).
--
-- Board: a 10 x 12 mailbox. a1 = 21, h1 = 28, a8 = 91, h8 = 98: square = 10 + 10 * rank + file
-- (rank and file 1..8). The two rows above and below and the columns 0 and 9 are off the board.
-- Pieces: pawn 1, knight 2, bishop 3, rook 4, queen 5, king 6 for White; the same plus 8 for
-- Black (9..14). 0 is an empty square, 7 is off the board.
-- A side is WHITE (0) or BLACK (8): a piece of that side is side + type.
-- A move is a number: from + to * 128 + promotion * 16384 + kind * 131072, with kind 0 normal,
-- 1 a pawn's double step, 2 en passant, 3 castling, and promotion 0 or the piece type.
--
-- Position objects keep their own undo stack (Make / Unmake). When pos.MG is set (the bot's
-- piece-square tables), Make and Unmake also keep pos.mg, pos.eg and pos.phase up to date.

EMPTY, OFF = 0, 7
PAWN, KNIGHT, BISHOP, ROOK, QUEEN, KING = 1, 2, 3, 4, 5, 6
WHITE, BLACK = 0, 8

START = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1'

local floor = math.floor

local N_STEPS = { -21, -19, -12, -8, 8, 12, 19, 21 }
local K_STEPS = { -11, -10, -9, -1, 1, 9, 10, 11 }
local B_STEPS = { -11, -9, 9, 11 }
local R_STEPS = { -10, -1, 1, 10 }

local FILES = 'abcdefgh'
local LETTERS = { 'P', 'N', 'B', 'R', 'Q', 'K' }
local FEN_OF = { [1] = 'P', [2] = 'N', [3] = 'B', [4] = 'R', [5] = 'Q', [6] = 'K',
                 [9] = 'p', [10] = 'n', [11] = 'b', [12] = 'r', [13] = 'q', [14] = 'k' }
local PIECE_OF = { P = 1, N = 2, B = 3, R = 4, Q = 5, K = 6, p = 9, n = 10, b = 11, r = 12, q = 13, k = 14 }

----------------------------------------------------------------------------
-- squares and moves
----------------------------------------------------------------------------

function Square(file, rank) return 10 + 10 * rank + file end
function FileOf(sq) return sq - floor(sq / 10) * 10 end
function RankOf(sq) return floor(sq / 10) - 1 end

function SquareName(sq)
    local f = FileOf(sq)
    return string.sub(FILES, f, f) .. RankOf(sq)
end

function ParseSquare(text)
    if type(text) ~= 'string' or string.len(text) ~= 2 then return nil end
    local f = string.find(FILES, string.sub(text, 1, 1), 1, true)
    local r = tonumber(string.sub(text, 2, 2))
    if not f or not r or r < 1 or r > 8 then return nil end
    return Square(f, r)
end

function Encode(from, to, promo, kind)
    return from + to * 128 + (promo or 0) * 16384 + (kind or 0) * 131072
end

--- from, to, promotion, kind
function Decode(m)
    local rest = floor(m / 128)
    local from = m - rest * 128
    local rest2 = floor(rest / 128)
    local to = rest - rest2 * 128
    local kind = floor(rest2 / 8)
    return from, to, rest2 - kind * 8, kind
end

function TypeOf(p)
    if p > 8 then return p - 8 end
    return p
end

function SideOf(p)
    if p > 8 then return BLACK end
    return WHITE
end

----------------------------------------------------------------------------
-- positions
----------------------------------------------------------------------------

local function NewPosition()
    local b = {}
    for i = 0, 119 do b[i] = OFF end
    for r = 1, 8 do
        for f = 1, 8 do b[10 + 10 * r + f] = EMPTY end
    end
    return {
        b = b, side = WHITE, wk = false, wq = false, bk = false, bq = false,
        ep = 0, half = 0, full = 1, kw = 0, kb = 0,
        n = 0, uM = {}, uC = {}, uWK = {}, uWQ = {}, uBK = {}, uBQ = {}, uEp = {}, uHalf = {},
        uMg = {}, uEg = {}, uPh = {},
    }
end

--- A position from FEN, or nil and the reason.
function FromFEN(fen)
    if type(fen) ~= 'string' then return nil, 'no FEN' end
    local parts = {}
    local i = 1
    while true do
        local s, e = string.find(fen, '%S+', i)
        if not s then break end
        table.insert(parts, string.sub(fen, s, e))
        i = e + 1
    end
    if table.getn(parts) < 2 then return nil, 'FEN needs at least the board and the side' end
    local pos = NewPosition()
    local rank, file = 8, 1
    local board = parts[1]
    for k = 1, string.len(board) do
        local c = string.sub(board, k, k)
        if c == '/' then
            rank = rank - 1
            file = 1
        elseif tonumber(c) then
            file = file + tonumber(c)
        else
            local p = PIECE_OF[c]
            if not p or file > 8 or rank < 1 then return nil, 'bad board in FEN' end
            local sq = Square(file, rank)
            pos.b[sq] = p
            if p == 6 then pos.kw = sq elseif p == 14 then pos.kb = sq end
            file = file + 1
        end
    end
    if pos.kw == 0 or pos.kb == 0 then return nil, 'a king is missing' end
    if parts[2] == 'b' then pos.side = BLACK else pos.side = WHITE end
    local castle = parts[3] or '-'
    pos.wk = string.find(castle, 'K', 1, true) ~= nil and pos.b[25] == 6 and pos.b[28] == 4
    pos.wq = string.find(castle, 'Q', 1, true) ~= nil and pos.b[25] == 6 and pos.b[21] == 4
    pos.bk = string.find(castle, 'k', 1, true) ~= nil and pos.b[95] == 14 and pos.b[98] == 12
    pos.bq = string.find(castle, 'q', 1, true) ~= nil and pos.b[95] == 14 and pos.b[91] == 12
    pos.ep = ParseSquare(parts[4] or '-') or 0
    pos.half = tonumber(parts[5] or '0') or 0
    pos.full = tonumber(parts[6] or '1') or 1
    return pos
end

function ToFEN(pos)
    local rows = {}
    for r = 8, 1, -1 do
        local row = ''
        local gap = 0
        for f = 1, 8 do
            local p = pos.b[Square(f, r)]
            if p == EMPTY then
                gap = gap + 1
            else
                if gap > 0 then row = row .. gap end
                gap = 0
                row = row .. FEN_OF[p]
            end
        end
        if gap > 0 then row = row .. gap end
        table.insert(rows, row)
    end
    local castle = ''
    if pos.wk then castle = castle .. 'K' end
    if pos.wq then castle = castle .. 'Q' end
    if pos.bk then castle = castle .. 'k' end
    if pos.bq then castle = castle .. 'q' end
    if castle == '' then castle = '-' end
    local ep = '-'
    if pos.ep ~= 0 then ep = SquareName(pos.ep) end
    local side = 'w'
    if pos.side == BLACK then side = 'b' end
    return table.concat(rows, '/') .. ' ' .. side .. ' ' .. castle .. ' ' .. ep .. ' ' .. pos.half .. ' ' .. pos.full
end

function Copy(pos)
    return FromFEN(ToFEN(pos))
end

----------------------------------------------------------------------------
-- attacks
----------------------------------------------------------------------------

--- True when side `by` attacks square sq.
function Attacked(b, sq, by)
    if by == WHITE then
        if b[sq - 9] == 1 or b[sq - 11] == 1 then return true end
    else
        if b[sq + 9] == 9 or b[sq + 11] == 9 then return true end
    end
    local kn, kg, bi, ro, qu = by + 2, by + 6, by + 3, by + 4, by + 5
    for i = 1, 8 do
        if b[sq + N_STEPS[i]] == kn then return true end
    end
    for i = 1, 8 do
        if b[sq + K_STEPS[i]] == kg then return true end
    end
    for i = 1, 4 do
        local d = B_STEPS[i]
        local t = sq + d
        local p = b[t]
        while p == EMPTY do
            t = t + d
            p = b[t]
        end
        if p == bi or p == qu then return true end
    end
    for i = 1, 4 do
        local d = R_STEPS[i]
        local t = sq + d
        local p = b[t]
        while p == EMPTY do
            t = t + d
            p = b[t]
        end
        if p == ro or p == qu then return true end
    end
    return false
end

--- True when the side to move is in check.
function InCheck(pos)
    if pos.side == WHITE then return Attacked(pos.b, pos.kw, BLACK) end
    return Attacked(pos.b, pos.kb, WHITE)
end

----------------------------------------------------------------------------
-- move generation
----------------------------------------------------------------------------

--- Pseudo-legal moves of the side to move into list ml (1..n); returns n.
--- tactical: only captures and promotions (for the bot's quiet search).
function Pseudo(pos, ml, tactical)
    local b, side = pos.b, pos.side
    local n = 0
    local lo, hi = side + 1, side + 6
    local elo, ehi = 9 - side, 14 - side
    local fwd, startLo, startHi, promoLo, promoHi
    if side == WHITE then
        fwd, startLo, startHi, promoLo, promoHi = 10, 31, 38, 91, 98
    else
        fwd, startLo, startHi, promoLo, promoHi = -10, 81, 88, 21, 28
    end
    for sq = 21, 98 do
        local p = b[sq]
        if p >= lo and p <= hi then
            local t = p - side
            if t == 1 then
                local to = sq + fwd
                local promo = to >= promoLo and to <= promoHi
                if b[to] == EMPTY then
                    if promo then
                        n = n + 1; ml[n] = sq + to * 128 + 5 * 16384
                        if not tactical then
                            n = n + 1; ml[n] = sq + to * 128 + 2 * 16384
                            n = n + 1; ml[n] = sq + to * 128 + 4 * 16384
                            n = n + 1; ml[n] = sq + to * 128 + 3 * 16384
                        end
                    elseif not tactical then
                        n = n + 1; ml[n] = sq + to * 128
                        if sq >= startLo and sq <= startHi and b[to + fwd] == EMPTY then
                            n = n + 1; ml[n] = sq + (to + fwd) * 128 + 131072
                        end
                    end
                end
                for k = -1, 1, 2 do
                    local c = to + k
                    local q = b[c]
                    if q >= elo and q <= ehi then
                        if promo then
                            n = n + 1; ml[n] = sq + c * 128 + 5 * 16384
                            n = n + 1; ml[n] = sq + c * 128 + 2 * 16384
                            if not tactical then
                                n = n + 1; ml[n] = sq + c * 128 + 4 * 16384
                                n = n + 1; ml[n] = sq + c * 128 + 3 * 16384
                            end
                        else
                            n = n + 1; ml[n] = sq + c * 128
                        end
                    elseif c == pos.ep and pos.ep ~= 0 then
                        n = n + 1; ml[n] = sq + c * 128 + 2 * 131072
                    end
                end
            elseif t == 2 or t == 6 then
                local steps = N_STEPS
                if t == 6 then steps = K_STEPS end
                for i = 1, 8 do
                    local to = sq + steps[i]
                    local q = b[to]
                    if q == EMPTY then
                        if not tactical then n = n + 1; ml[n] = sq + to * 128 end
                    elseif q >= elo and q <= ehi then
                        n = n + 1; ml[n] = sq + to * 128
                    end
                end
            else
                local first, last = 1, 8
                local steps = K_STEPS
                if t == 3 then steps, last = B_STEPS, 4 elseif t == 4 then steps, last = R_STEPS, 4 end
                for i = first, last do
                    local d = steps[i]
                    local to = sq + d
                    local q = b[to]
                    while q == EMPTY do
                        if not tactical then n = n + 1; ml[n] = sq + to * 128 end
                        to = to + d
                        q = b[to]
                    end
                    if q >= elo and q <= ehi then
                        n = n + 1; ml[n] = sq + to * 128
                    end
                end
            end
        end
    end
    if not tactical then
        if side == WHITE then
            if pos.wk and b[26] == EMPTY and b[27] == EMPTY and b[25] == 6 and b[28] == 4
                and not Attacked(b, 25, BLACK) and not Attacked(b, 26, BLACK) and not Attacked(b, 27, BLACK) then
                n = n + 1; ml[n] = 25 + 27 * 128 + 3 * 131072
            end
            if pos.wq and b[24] == EMPTY and b[23] == EMPTY and b[22] == EMPTY and b[25] == 6 and b[21] == 4
                and not Attacked(b, 25, BLACK) and not Attacked(b, 24, BLACK) and not Attacked(b, 23, BLACK) then
                n = n + 1; ml[n] = 25 + 23 * 128 + 3 * 131072
            end
        else
            if pos.bk and b[96] == EMPTY and b[97] == EMPTY and b[95] == 14 and b[98] == 12
                and not Attacked(b, 95, WHITE) and not Attacked(b, 96, WHITE) and not Attacked(b, 97, WHITE) then
                n = n + 1; ml[n] = 95 + 97 * 128 + 3 * 131072
            end
            if pos.bq and b[94] == EMPTY and b[93] == EMPTY and b[92] == EMPTY and b[95] == 14 and b[91] == 12
                and not Attacked(b, 95, WHITE) and not Attacked(b, 94, WHITE) and not Attacked(b, 93, WHITE) then
                n = n + 1; ml[n] = 95 + 93 * 128 + 3 * 131072
            end
        end
    end
    return n
end

----------------------------------------------------------------------------
-- making and taking back moves
----------------------------------------------------------------------------

--- Plays move m (no legality check). Returns the captured piece (0 for none).
function Make(pos, m)
    local b = pos.b
    local rest = floor(m / 128)
    local from = m - rest * 128
    local rest2 = floor(rest / 128)
    local to = rest - rest2 * 128
    local kind = floor(rest2 / 8)
    local promo = rest2 - kind * 8
    local side = pos.side

    local n = pos.n + 1
    pos.n = n
    pos.uM[n] = m
    pos.uWK[n], pos.uWQ[n], pos.uBK[n], pos.uBQ[n] = pos.wk, pos.wq, pos.bk, pos.bq
    pos.uEp[n] = pos.ep
    pos.uHalf[n] = pos.half

    local p = b[from]
    local cap = b[to]
    local capSq = to
    if kind == 2 then
        if side == WHITE then capSq = to - 10 else capSq = to + 10 end
        cap = b[capSq]
        b[capSq] = EMPTY
    end
    pos.uC[n] = cap

    local MG = pos.MG
    if MG then
        pos.uMg[n], pos.uEg[n], pos.uPh[n] = pos.mg, pos.eg, pos.phase
        local EG, PH = pos.EG, pos.PH
        local placed = p
        if promo > 0 then placed = promo + side end
        pos.mg = pos.mg - MG[p][from] + MG[placed][to]
        pos.eg = pos.eg - EG[p][from] + EG[placed][to]
        pos.phase = pos.phase - PH[p] + PH[placed]
        if cap ~= EMPTY then
            pos.mg = pos.mg - MG[cap][capSq]
            pos.eg = pos.eg - EG[cap][capSq]
            pos.phase = pos.phase - PH[cap]
        end
        if kind == 3 then
            local rf, rt = from + 3, from + 1
            if to < from then rf, rt = from - 4, from - 1 end
            local rook = b[rf]
            pos.mg = pos.mg - MG[rook][rf] + MG[rook][rt]
            pos.eg = pos.eg - EG[rook][rf] + EG[rook][rt]
        end
    end

    b[to] = p
    b[from] = EMPTY
    if promo > 0 then b[to] = promo + side end
    if kind == 3 then
        if to > from then
            b[from + 1] = b[from + 3]
            b[from + 3] = EMPTY
        else
            b[from - 1] = b[from - 4]
            b[from - 4] = EMPTY
        end
    end
    if p == 6 then pos.kw = to elseif p == 14 then pos.kb = to end

    if pos.wk and (from == 25 or from == 28 or to == 28) then pos.wk = false end
    if pos.wq and (from == 25 or from == 21 or to == 21) then pos.wq = false end
    if pos.bk and (from == 95 or from == 98 or to == 98) then pos.bk = false end
    if pos.bq and (from == 95 or from == 91 or to == 91) then pos.bq = false end

    if kind == 1 then pos.ep = (from + to) / 2 else pos.ep = 0 end
    if p == 1 or p == 9 or cap ~= EMPTY then pos.half = 0 else pos.half = pos.half + 1 end
    if side == BLACK then pos.full = pos.full + 1 end
    pos.side = 8 - side
    return cap
end

function Unmake(pos)
    local n = pos.n
    if n < 1 then return end
    local b = pos.b
    local m = pos.uM[n]
    local rest = floor(m / 128)
    local from = m - rest * 128
    local rest2 = floor(rest / 128)
    local to = rest - rest2 * 128
    local kind = floor(rest2 / 8)
    local promo = rest2 - kind * 8
    local side = 8 - pos.side
    pos.side = side

    local p = b[to]
    if promo > 0 then p = 1 + side end
    b[from] = p
    local cap = pos.uC[n]
    if kind == 2 then
        b[to] = EMPTY
        if side == WHITE then b[to - 10] = cap else b[to + 10] = cap end
    else
        b[to] = cap
    end
    if kind == 3 then
        if to > from then
            b[from + 3] = b[from + 1]
            b[from + 1] = EMPTY
        else
            b[from - 4] = b[from - 1]
            b[from - 1] = EMPTY
        end
    end
    if p == 6 then pos.kw = from elseif p == 14 then pos.kb = from end
    pos.wk, pos.wq, pos.bk, pos.bq = pos.uWK[n], pos.uWQ[n], pos.uBK[n], pos.uBQ[n]
    pos.ep = pos.uEp[n]
    pos.half = pos.uHalf[n]
    if side == BLACK then pos.full = pos.full - 1 end
    if pos.MG then pos.mg, pos.eg, pos.phase = pos.uMg[n], pos.uEg[n], pos.uPh[n] end
    pos.n = n - 1
end

--- Passes the turn (the bot's null move).
function MakeNull(pos)
    local n = pos.n + 1
    pos.n = n
    pos.uM[n] = 0
    pos.uEp[n] = pos.ep
    pos.ep = 0
    pos.side = 8 - pos.side
end

function UnmakeNull(pos)
    local n = pos.n
    pos.ep = pos.uEp[n]
    pos.side = 8 - pos.side
    pos.n = n - 1
end

--- The legal moves into list `out`; returns their number.
function Legal(pos, out)
    local ml = {}
    local n = Pseudo(pos, ml, false)
    local count = 0
    local side = pos.side
    local other = 8 - side
    for i = 1, n do
        Make(pos, ml[i])
        local king = pos.kw
        if side == BLACK then king = pos.kb end
        if not Attacked(pos.b, king, other) then
            count = count + 1
            out[count] = ml[i]
        end
        Unmake(pos)
    end
    return count
end

function LegalList(pos)
    local out = {}
    local n = Legal(pos, out)
    for i = table.getn(out), n + 1, -1 do out[i] = nil end
    return out
end

--- Counts leaf positions (move generator test).
function Perft(pos, depth)
    if depth == 0 then return 1 end
    local ml = {}
    local n = Legal(pos, ml)
    if depth == 1 then return n end
    local total = 0
    for i = 1, n do
        Make(pos, ml[i])
        total = total + Perft(pos, depth - 1)
        Unmake(pos)
    end
    return total
end

----------------------------------------------------------------------------
-- notation
----------------------------------------------------------------------------

function MoveToUci(m)
    local from, to, promo = Decode(m)
    local text = SquareName(from) .. SquareName(to)
    if promo > 0 then text = text .. string.lower(LETTERS[promo]) end
    return text
end

--- The legal move written as `uci` (e2e4, e7e8q), or nil.
function UciToMove(pos, uci)
    if type(uci) ~= 'string' then return nil end
    local from = ParseSquare(string.sub(uci, 1, 2))
    local to = ParseSquare(string.sub(uci, 3, 4))
    if not from or not to then return nil end
    local promo = 0
    local letter = string.sub(uci, 5, 5)
    if letter ~= '' then
        local p = PIECE_OF[string.upper(letter)]
        if not p or p < 2 or p > 5 then return nil end
        promo = p
    end
    local list = LegalList(pos)
    for i = 1, table.getn(list) do
        local f, t, pr = Decode(list[i])
        if f == from and t == to and pr == promo then return list[i] end
    end
    return nil
end

--- Standard algebraic notation of legal move m in pos (Nf3, exd5, O-O, e8=Q+, Qxf7#).
function San(pos, m, legal)
    legal = legal or LegalList(pos)
    local from, to, promo, kind = Decode(m)
    local p = pos.b[from]
    local t = TypeOf(p)
    local text
    if kind == 3 then
        if to > from then text = 'O-O' else text = 'O-O-O' end
    else
        local capture = pos.b[to] ~= EMPTY or kind == 2
        if t == PAWN then
            text = ''
            if capture then text = string.sub(FILES, FileOf(from), FileOf(from)) .. 'x' end
            text = text .. SquareName(to)
            if promo > 0 then text = text .. '=' .. LETTERS[promo] end
        else
            text = LETTERS[t]
            local others, sameFile, sameRank = 0, false, false
            for i = 1, table.getn(legal) do
                local f2, t2 = Decode(legal[i])
                if t2 == to and f2 ~= from and pos.b[f2] == p then
                    others = others + 1
                    if FileOf(f2) == FileOf(from) then sameFile = true end
                    if RankOf(f2) == RankOf(from) then sameRank = true end
                end
            end
            if others > 0 then
                if not sameFile then
                    text = text .. string.sub(FILES, FileOf(from), FileOf(from))
                elseif not sameRank then
                    text = text .. RankOf(from)
                else
                    text = text .. SquareName(from)
                end
            end
            if capture then text = text .. 'x' end
            text = text .. SquareName(to)
        end
    end
    Make(pos, m)
    if InCheck(pos) then
        local reply = {}
        if Legal(pos, reply) == 0 then text = text .. '#' else text = text .. '+' end
    end
    Unmake(pos)
    return text
end

----------------------------------------------------------------------------
-- draws
----------------------------------------------------------------------------

--- True when `side` has too little left to ever checkmate (a lone king, or a king and one
--- knight or bishop).
function CannotMate(pos, side)
    local minors = 0
    for sq = 21, 98 do
        local p = pos.b[sq]
        if p ~= EMPTY and p ~= OFF and SideOf(p) == side then
            local t = TypeOf(p)
            if t == PAWN or t == ROOK or t == QUEEN then return false end
            if t == KNIGHT or t == BISHOP then minors = minors + 1 end
        end
    end
    return minors <= 1
end

--- True when neither side can checkmate: kings alone, a king and one minor piece against a
--- lone king, or kings and bishops all on squares of one colour.
function DeadPosition(pos)
    local knights, bishops = 0, 0
    local light, dark = 0, 0
    for sq = 21, 98 do
        local p = pos.b[sq]
        if p ~= EMPTY and p ~= OFF then
            local t = TypeOf(p)
            if t == PAWN or t == ROOK or t == QUEEN then return false end
            if t == KNIGHT then knights = knights + 1 end
            if t == BISHOP then
                bishops = bishops + 1
                local c = FileOf(sq) + RankOf(sq)
                if c - floor(c / 2) * 2 == 0 then dark = dark + 1 else light = light + 1 end
            end
        end
    end
    if knights + bishops <= 1 then return true end
    if knights == 0 and (light == 0 or dark == 0) then return true end
    return false
end

-- the position for the repetition rule: pieces, side, castling, and the en passant square
-- only when a capture there is possible
local function RepetitionKey(pos)
    local parts = {}
    for sq = 21, 98 do
        local p = pos.b[sq]
        if p ~= OFF then table.insert(parts, FEN_OF[p] or '.') end
    end
    local ep = 0
    if pos.ep ~= 0 then
        local pawn, d = 1, -10
        if pos.side == BLACK then pawn, d = 9, 10 end
        if pos.b[pos.ep + d - 1] == pawn or pos.b[pos.ep + d + 1] == pawn then ep = pos.ep end
    end
    local c = 0
    if pos.wk then c = c + 1 end
    if pos.wq then c = c + 2 end
    if pos.bk then c = c + 4 end
    if pos.bq then c = c + 8 end
    return table.concat(parts) .. pos.side .. ':' .. c .. ':' .. ep
end

----------------------------------------------------------------------------
-- games: a position and the moves that led there
----------------------------------------------------------------------------

--- A game from the start (or from `fen`).
function NewGame(fen)
    local pos = FromFEN(fen or START)
    local g = {
        startFen = fen or START,
        pos = pos,
        moves = {},     -- move numbers
        uci = {},       -- the same as text
        san = {},
        captured = {},  -- piece taken by each move (0 = none)
        keys = { RepetitionKey(pos) },
    }
    return g
end

function Ply(g) return table.getn(g.moves) end

--- Side to move: WHITE or BLACK.
function Turn(g) return g.pos.side end

--- Plays a move given as UCI text or a move number. Returns the move number, or nil when it
--- is not legal.
function Play(g, move)
    local m = move
    if type(move) == 'string' then
        m = UciToMove(g.pos, move)
    elseif type(move) == 'number' then
        local legal = LegalList(g.pos)
        local found = false
        for i = 1, table.getn(legal) do
            if legal[i] == move then found = true end
        end
        if not found then m = nil end
    else
        m = nil
    end
    if not m then return nil end
    local san = San(g.pos, m)
    local cap = Make(g.pos, m)
    table.insert(g.moves, m)
    table.insert(g.uci, MoveToUci(m))
    table.insert(g.san, san)
    table.insert(g.captured, cap)
    table.insert(g.keys, RepetitionKey(g.pos))
    return m
end

--- Takes back the last move.
function Undo(g)
    local n = table.getn(g.moves)
    if n == 0 then return end
    Unmake(g.pos)
    table.remove(g.moves)
    table.remove(g.uci)
    table.remove(g.san)
    table.remove(g.captured)
    table.remove(g.keys)
end

--- Plays a list of UCI moves from the start. Returns the game, or nil at the first illegal one.
function FromMoves(list, fen)
    local g = NewGame(fen)
    for i = 1, table.getn(list or {}) do
        if not Play(g, list[i]) then return nil end
    end
    return g
end

--- The position after `ply` moves (0 = the start), a separate copy.
function PositionAt(g, ply)
    local pos = FromFEN(g.startFen)
    for i = 1, math.min(ply, table.getn(g.moves)) do Make(pos, g.moves[i]) end
    return pos
end

--- nil while the game goes on, or { result = '1-0' | '0-1' | '1/2-1/2', reason = ... }:
--- checkmate, stalemate, repetition (threefold), fifty (the 50-move rule) or material.
function Status(g)
    local pos = g.pos
    local legal = {}
    if Legal(pos, legal) == 0 then
        if InCheck(pos) then
            if pos.side == WHITE then return { result = '0-1', reason = 'checkmate' } end
            return { result = '1-0', reason = 'checkmate' }
        end
        return { result = '1/2-1/2', reason = 'stalemate' }
    end
    if DeadPosition(pos) then return { result = '1/2-1/2', reason = 'material' } end
    if pos.half >= 100 then return { result = '1/2-1/2', reason = 'fifty' } end
    local n = table.getn(g.keys)
    local key = g.keys[n]
    local seen = 0
    for i = n, 1, -1 do
        if g.keys[i] == key then seen = seen + 1 end
    end
    if seen >= 3 then return { result = '1/2-1/2', reason = 'repetition' } end
    return nil
end

--- The PGN of a game: tags and the moves.
function Pgn(g, tags, result)
    local lines = {}
    for i = 1, table.getn(tags or {}) do
        table.insert(lines, '[' .. tags[i][1] .. ' "' .. tostring(tags[i][2]) .. '"]')
    end
    if table.getn(lines) > 0 then table.insert(lines, '') end
    local text = ''
    for i = 1, table.getn(g.san) do
        if i - floor(i / 2) * 2 == 1 then text = text .. floor((i + 1) / 2) .. '. ' end
        text = text .. g.san[i] .. ' '
    end
    text = text .. (result or '*')
    table.insert(lines, text)
    return table.concat(lines, '\n')
end

--- Material on the board per side (pawn 1, knight 3, bishop 3, rook 5, queen 9).
function Material(pos)
    local VALUE = { 1, 3, 3, 5, 9, 0 }
    local w, b = 0, 0
    for sq = 21, 98 do
        local p = pos.b[sq]
        if p ~= EMPTY and p ~= OFF then
            if p < 8 then w = w + VALUE[p] else b = b + VALUE[p - 8] end
        end
    end
    return w, b
end
