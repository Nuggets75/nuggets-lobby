-- Nuggets custom lobby: Blast Arena, the rules (no UI, no network).
--
-- A Bomberman-style arena: drop bombs, blow up the crates, collect what they hide, and be
-- the last one standing. A match is several rounds on a new random map each; the first to
-- win the set number of rounds wins the match.
--
-- The host's copy runs the match (Match below): bombs, flames, pickups, deaths, the bots and
-- sudden death. Every player moves their own commander on their own copy (Move, with the
-- arena they were last sent) and tells the host where they are; the host decides the rest.
--
-- Cells are numbered i = (y - 1) * W + x, x = 1..W from the left, y = 1..H from the top.
-- Directions: 1 up, 2 down, 3 left, 4 right.

local floor = math.floor

HARD, SOFT, FLOOR = '#', '*', '.'

FUSE          = 2.4     -- seconds from drop to blast
FLAME_TIME    = 0.55    -- a blast burns this long
BURN_TIME     = 0.55    -- a crate burns this long before what it hid shows
SLIDE_SPEED   = 9       -- tiles a second for a kicked bomb
SPEED_BASE    = 3.6     -- tiles a second
SPEED_STEP    = 0.55
SPEED_MAX     = 7.0
MAX_BOMBS     = 8
MAX_FIRE      = 10
CURSE_TIME    = 12
SHIELD_GRACE  = 1.2     -- unhurt after the shield takes a hit
MINE_ARM      = 0.6
MINE_FUSE     = 0.15
COUNTDOWN     = 3
END_DELAY     = 1.5     -- after the last but one dies (a draw if the last one dies too)
ROUND_PAUSE   = 4.5
WALL_STEP     = 0.16    -- sudden death: a wall falls this often
-- sudden death also drops bombs from the sky: a shadow shows where, FALL_TIME before it lands
RAIN_START    = 1.3     -- seconds between drops when sudden death starts
RAIN_FASTEST  = 0.45
RAIN_SPEEDUP  = 0.03    -- the gap shrinks by this much every second
FALL_TIME     = 1.0
RAIN_FUSE     = 1.5
RAIN_RANGE    = 2

DX = { 0, 0, -1, 1 }
DY = { -1, 1, 0, 0 }
OPPOSITE = { 2, 1, 4, 3 }

-- what the crates hide: letter, weight (mostly power-ups; trap bombs and skulls are rare)
ITEMS = {
    { 'b', 27 },    -- one more bomb
    { 'f', 27 },    -- one more fire
    { 's', 15 },    -- faster
    { 'k', 7 },     -- kick bombs
    { 'p', 6 },     -- pierce: blasts go through crates
    { 'h', 6 },     -- shield: survives one blast
    { 'm', 3 },     -- full fire
    { 't', 4 },     -- two trap bombs (mines)
    { 'x', 4 },     -- skull: a curse for a while
}
-- how many items the crates hide, per player in the match (so 8 players find as much each as 2)
ITEMS_PER_PLAYER = { few = 6, normal = 9, many = 13 }
ITEMS_MAX_SHARE  = 0.85   -- at most this share of the crates hides something
CRATE_DENSITY    = 0.70   -- the share of free cells that get a crate (less in open layouts)

ITEM_NAMES = { b = 'Extra bomb', f = 'Fire up', s = 'Speed up', k = 'Kick', p = 'Pierce', t = 'Trap bombs', h = 'Shield', m = 'Full fire', x = 'Skull' }

-- curses: slow, fast, reverse (controls), nobomb, drop (drops bombs by itself), short (fuse)
CURSES = { 'slow', 'fast', 'reverse', 'nobomb', 'drop', 'short' }
CURSE_NAMES = { slow = 'Slow', fast = 'Too fast', reverse = 'Reversed', nobomb = 'No bombs', drop = 'Bomb drop', short = 'Short fuse' }

THEMES = { 'grass', 'desert', 'snow', 'lava', 'metal' }
LAYOUTS = { 'classic', 'scatter', 'rooms', 'open', 'arena' }

BOT_LEVELS = {
    easy   = { think = 0.45, mistake = 0.22, items = 0.6, chase = 0.3, margin = 0.15 },
    normal = { think = 0.3,  mistake = 0.09, items = 0.85, chase = 0.55, margin = 0.25 },
    hard   = { think = 0.18, mistake = 0.025, items = 1.0, chase = 0.8, margin = 0.35 },
}

BOT_NAMES = { 'Blaster Bot', 'Fuse Bot', 'Boom Bot', 'Spark Bot', 'Rumble Bot', 'Kaboom Bot', 'Crater Bot', 'Dyna Bot' }

----------------------------------------------------------------------------
-- arenas: the cells, the bombs on them, and moving through them
----------------------------------------------------------------------------

function Index(W, x, y) return (y - 1) * W + x end

--- Sizes and spawn points for n players.
function Size(n)
    if n > 4 then return 19, 15 end
    return 15, 13
end

function Spawns(W, H)
    local mx, my = floor((W + 1) / 2), floor((H + 1) / 2)
    -- the middle of an edge must be a corridor (even), not a pillar
    if mx - floor(mx / 2) * 2 == 1 then mx = mx + 1 end
    if my - floor(my / 2) * 2 == 1 then my = my + 1 end
    return {
        { 2, 2 }, { W - 1, H - 1 }, { W - 1, 2 }, { 2, H - 1 },
        { mx, 2 }, { mx, H - 1 }, { 2, my }, { W - 1, my },
    }
end

local function InRange(A, x, y) return x >= 1 and y >= 1 and x <= A.W and y <= A.H end

function CellAt(A, x, y)
    if not InRange(A, x, y) then return HARD end
    return A.grid[Index(A.W, x, y)]
end

--- A bomb on cell (x, y), or nil.
function BombAt(A, x, y)
    local bombs = A.bombs
    for i = 1, table.getn(bombs) do
        local b = bombs[i]
        if b.x == x and b.y == y then return b end
    end
    return nil
end

-- can an actor step onto (x, y)? From (cx, cy), its own cell: a bomb it stands on lets it out
local function Passable(A, x, y, cx, cy)
    local c = CellAt(A, x, y)
    if c == HARD or c == SOFT then return false end
    if A.burn and A.burn[Index(A.W, x, y)] then return false end
    if x == cx and y == cy then return true end
    if BombAt(A, x, y) then return false end
    return true
end

--- The cell an actor counts as standing on.
function TileOf(P)
    if P.moving and P.t >= 0.5 then return P.tx, P.ty end
    if P.moving then return P.fx, P.fy end
    return P.fx, P.fy
end

--- Puts an actor on cell (x, y), standing.
function Place(P, x, y)
    P.fx, P.fy, P.tx, P.ty = x, y, x, y
    P.x, P.y = x, y
    P.t = 0
    P.moving = false
end

function Speed(P)
    local s = SPEED_BASE + (P.sp or 0) * SPEED_STEP
    if s > SPEED_MAX then s = SPEED_MAX end
    if P.curse == 'slow' then s = 2.2 elseif P.curse == 'fast' then s = 8.5 end
    return s
end

--- Moves actor P through arena A for dt seconds, wanting direction `want` (0 = stand).
--- arrive(P), when given, is asked for the direction again at every cell reached (bots).
--- Returns the cell and direction of a bomb it walked into, when it can kick.
function Move(A, P, dt, want, arrive)
    local kickX, kickY, kickDir = nil, nil, nil
    if want ~= 0 and P.curse == 'reverse' and not P.bot then want = OPPOSITE[want] end
    local left = dt * Speed(P)
    local guard = 0
    while left > 0.000001 and guard < 8 do
        guard = guard + 1
        if not P.moving then
            if want == 0 then break end
            P.dir = want
            local nx, ny = P.fx + DX[want], P.fy + DY[want]
            if Passable(A, nx, ny, P.fx, P.fy) then
                P.tx, P.ty = nx, ny
                P.t = 0
                P.moving = true
            else
                if P.kick and BombAt(A, nx, ny) and not kickX then
                    kickX, kickY, kickDir = nx, ny, want
                end
                break
            end
        else
            if want ~= 0 and want == OPPOSITE[P.dir] then
                -- turning round half way
                P.fx, P.tx = P.tx, P.fx
                P.fy, P.ty = P.ty, P.fy
                P.t = 1 - P.t
                P.dir = want
            end
            local need = 1 - P.t
            if left >= need then
                left = left - need
                P.fx, P.fy = P.tx, P.ty
                P.t = 0
                P.moving = false
                if arrive then want = arrive(P) end
            else
                P.t = P.t + left
                left = 0
            end
        end
    end
    P.x = P.fx + (P.tx - P.fx) * P.t
    P.y = P.fy + (P.ty - P.fy) * P.t
    return kickX, kickY, kickDir
end

----------------------------------------------------------------------------
-- random maps
----------------------------------------------------------------------------

local function Weighted(rand, list)
    local total = 0
    for i = 1, table.getn(list) do total = total + list[i][2] end
    local r = rand() * total
    for i = 1, table.getn(list) do
        r = r - list[i][2]
        if r <= 0 then return list[i][1] end
    end
    return list[1][1]
end

-- cells that every non-wall cell can be reached from spawn 1 (crates count as open)
local function Connected(grid, W, H, spawns)
    local seen = {}
    local queue = { Index(W, spawns[1][1], spawns[1][2]) }
    seen[queue[1]] = true
    local head = 1
    while head <= table.getn(queue) do
        local i = queue[head]
        head = head + 1
        local x = i - floor((i - 1) / W) * W
        local y = floor((i - 1) / W) + 1
        for d = 1, 4 do
            local nx, ny = x + DX[d], y + DY[d]
            if nx >= 1 and ny >= 1 and nx <= W and ny <= H then
                local j = Index(W, nx, ny)
                if not seen[j] and grid[j] ~= HARD then
                    seen[j] = true
                    table.insert(queue, j)
                end
            end
        end
    end
    for k = 1, W * H do
        if grid[k] ~= HARD and not seen[k] then return false end
    end
    return true
end

--- A new random arena for n players: { W, H, grid, hidden (crate -> item), spawns, theme,
--- layout }. items: 'few' | 'normal' | 'many'.
function GenerateMap(n, rand, items)
    local W, H = Size(n)
    local spawns = Spawns(W, H)
    local layout = LAYOUTS[floor(rand() * table.getn(LAYOUTS)) + 1]
    local theme = THEMES[floor(rand() * table.getn(THEMES)) + 1]
    local grid
    for attempt = 1, 30 do
        -- a layout that keeps closing parts off falls back to the classic one
        if attempt > 25 then layout = 'classic' end
        grid = {}
        for y = 1, H do
            for x = 1, W do
                local c = FLOOR
                if x == 1 or y == 1 or x == W or y == H then c = HARD end
                grid[Index(W, x, y)] = c
            end
        end
        local function Pillar(x, y) return x - floor(x / 2) * 2 == 1 and y - floor(y / 2) * 2 == 1 end
        local cx, cy = floor((W + 1) / 2), floor((H + 1) / 2)
        if layout == 'scatter' then
            -- loose pillars, the same in all four quarters
            for y = 2, cy do
                for x = 2, cx do
                    if rand() < 0.2 then
                        local pts = { { x, y }, { W + 1 - x, y }, { x, H + 1 - y }, { W + 1 - x, H + 1 - y } }
                        for k = 1, 4 do grid[Index(W, pts[k][1], pts[k][2])] = HARD end
                    end
                end
            end
        else
            for y = 2, H - 1 do
                for x = 2, W - 1 do
                    if Pillar(x, y) then grid[Index(W, x, y)] = HARD end
                end
            end
            if layout == 'rooms' then
                -- some pillars joined into short walls, mirrored
                for y = 3, cy, 2 do
                    for x = 3, cx - 1, 2 do
                        if rand() < 0.3 then
                            local horizontal = rand() < 0.5
                            local wx, wy = x + 1, y
                            if not horizontal then wx, wy = x, y + 1 end
                            local pts = { { wx, wy }, { W + 1 - wx, wy }, { wx, H + 1 - wy }, { W + 1 - wx, H + 1 - wy } }
                            for k = 1, 4 do grid[Index(W, pts[k][1], pts[k][2])] = HARD end
                        end
                    end
                end
            elseif layout == 'arena' then
                -- an open square in the middle
                for y = cy - 2, cy + 2 do
                    for x = cx - 2, cx + 2 do
                        if x > 1 and y > 1 and x < W and y < H then grid[Index(W, x, y)] = FLOOR end
                    end
                end
            end
        end
        -- spawn corners stay clear of walls
        for s = 1, table.getn(spawns) do
            local sx, sy = spawns[s][1], spawns[s][2]
            grid[Index(W, sx, sy)] = FLOOR
            for d = 1, 4 do
                local nx, ny = sx + DX[d], sy + DY[d]
                if nx > 1 and ny > 1 and nx < W and ny < H then
                    -- next to a corner spawn: always open
                    grid[Index(W, nx, ny)] = FLOOR
                end
            end
        end
        if Connected(grid, W, H, spawns) then break end
    end

    -- crates
    local density = CRATE_DENSITY
    if layout == 'open' then density = density - 0.23 elseif layout == 'scatter' then density = density - 0.08 end
    density = density + (rand() - 0.5) * 0.1
    -- the spawns in use (players take spawns 1 to n) keep room around them
    local keep = {}
    for s = 1, math.min(n, table.getn(spawns)) do
        local sx, sy = spawns[s][1], spawns[s][2]
        keep[Index(W, sx, sy)] = true
        -- two cells along each open way out stay empty, room for the first bomb
        for d = 1, 4 do
            for step = 1, 2 do
                local nx, ny = sx + DX[d] * step, sy + DY[d] * step
                if nx >= 1 and ny >= 1 and nx <= W and ny <= H and grid[Index(W, sx + DX[d], sy + DY[d])] == FLOOR then
                    keep[Index(W, nx, ny)] = true
                end
            end
        end
    end
    local crates = {}
    for i = 1, W * H do
        if grid[i] == FLOOR and not keep[i] and rand() < density then
            grid[i] = SOFT
            table.insert(crates, i)
        end
    end
    -- the items go into crates picked at random
    local want = floor((ITEMS_PER_PLAYER[items or 'normal'] or ITEMS_PER_PLAYER.normal) * math.max(2, n) + 0.5)
    want = math.min(want, floor(table.getn(crates) * ITEMS_MAX_SHARE))
    local hidden = {}
    for k = 1, want do
        local j = k + floor(rand() * (table.getn(crates) - k + 1))
        crates[k], crates[j] = crates[j], crates[k]
        hidden[crates[k]] = Weighted(rand, ITEMS)
    end
    return { W = W, H = H, grid = grid, hidden = hidden, spawns = spawns, theme = theme, layout = layout }
end

----------------------------------------------------------------------------
-- blasts
----------------------------------------------------------------------------

--- The cells a blast of `range` at (x, y) reaches in arena A: list of { x, y, kind } with kind
--- c (centre), h / v (middle), l / r / u / d (ends). A wall stops it before, a crate, a bomb
--- or an item on the cell it reaches (with pierce only a bomb).
function BlastCells(A, x, y, range, pierce)
    local cells = { { x, y, 'c' } }
    local ends = { 'u', 'd', 'l', 'r' }
    local mids = { 'v', 'v', 'h', 'h' }
    for d = 1, 4 do
        for step = 1, range do
            local nx, ny = x + DX[d] * step, y + DY[d] * step
            local c = CellAt(A, nx, ny)
            if c == HARD then break end
            local kind = mids[d]
            if step == range then kind = ends[d] end
            local i = Index(A.W, nx, ny)
            -- a pierce blast burns on through crates and items; another bomb always stops it
            local stop = BombAt(A, nx, ny) ~= nil
            if not pierce then
                stop = stop or c == SOFT or (A.burn and A.burn[i]) or (A.items and A.items[i])
            end
            if stop then kind = ends[d] end
            table.insert(cells, { nx, ny, kind })
            if stop then break end
        end
    end
    return cells
end

----------------------------------------------------------------------------
-- the match (host)
----------------------------------------------------------------------------

local Match = {}
Match.__index = Match

--- seats: list of { name, bot = 'easy'|'normal'|'hard' or nil, remote = true for players on
--- another copy }. set = { wins, time (seconds), items, bot }. rand() -> 0..1.
function NewMatch(seats, set, rand)
    local M = setmetatable({
        set = set, rand = rand, round = 0, phase = 'start', timer = 0,
        players = {}, events = {}, mapVersion = 0, nextBomb = 0, winner = nil, roundWinner = nil,
        clock = 0,
    }, Match)
    for i = 1, table.getn(seats) do
        local s = seats[i]
        M.players[i] = { seat = i, name = s.name, bot = s.bot, remote = s.remote, wins = 0, alive = false, left = false,
                         want = 0, dir = 2, fx = 1, fy = 1, tx = 1, ty = 1, x = 1, y = 1, t = 0, moving = false }
    end
    return M
end

function Match.Event(M, text)
    table.insert(M.events, text)
end

function Match.Changed(M)
    M.mapVersion = M.mapVersion + 1
end

function Match.Alive(M)
    local list = {}
    for i = 1, table.getn(M.players) do
        local P = M.players[i]
        if P.alive and not P.left then table.insert(list, P) end
    end
    return list
end

function Match.InPlay(M)
    local n = 0
    for i = 1, table.getn(M.players) do
        if not M.players[i].left then n = n + 1 end
    end
    return n
end

--- A new round on a new random map.
function Match.StartRound(M)
    M.round = M.round + 1
    local map = GenerateMap(table.getn(M.players), M.rand, M.set.items)
    M.W, M.H, M.grid, M.hidden = map.W, map.H, map.grid, map.hidden
    M.theme, M.layout = map.theme, map.layout
    M.items, M.burn, M.flames, M.bombs, M.mines = {}, {}, {}, {}, {}
    M.timeLeft = M.set.time
    M.sudden = false
    M.wallOrder, M.wallNext, M.wallTimer = nil, 1, 0
    M.falls, M.rainTimer, M.suddenFor = {}, 0.6, 0
    M.roundWinner = nil
    -- seats to spawn points, shuffled
    local order = {}
    for i = 1, table.getn(M.players) do order[i] = i end
    for i = table.getn(order), 2, -1 do
        local j = floor(M.rand() * i) + 1
        order[i], order[j] = order[j], order[i]
    end
    for i = 1, table.getn(M.players) do
        local P = M.players[i]
        local sp = map.spawns[order[i]]
        Place(P, sp[1], sp[2])
        P.alive = not P.left
        P.want = 0
        P.dir = 2
        P.bombs, P.fire, P.sp, P.kick, P.traps, P.pierce = 1, 2, 0, false, 0, false
        P.shield, P.grace, P.curse, P.curseLeft = false, 0, nil, 0
        P.placed = 0
        P.dropKey = 0
        P.ai = nil
        P.deathAt = nil
    end
    M.phase = 'countdown'
    M.timer = COUNTDOWN
    M:Changed()
    M:Event('R')
end

function Match.ItemAt(M, x, y) return M.items[Index(M.W, x, y)] end

local function MineAt(M, x, y)
    for i = 1, table.getn(M.mines) do
        local m = M.mines[i]
        if m.x == x and m.y == y then return m end
    end
    return nil
end

--- A bomb (or a mine: trap = true) dropped by seat on its cell. Returns the bomb or nil.
function Match.Drop(M, seat, x, y, trap)
    local P = M.players[seat]
    if M.phase ~= 'play' or not P or not P.alive then return nil end
    if type(x) ~= 'number' or type(y) ~= 'number' then return nil end
    if CellAt(M, x, y) ~= FLOOR or M.burn[Index(M.W, x, y)] then return nil end
    -- the cell must be where the player is (one cell of slack for lag)
    local tx, ty = TileOf(P)
    if math.abs(tx - x) + math.abs(ty - y) > 1 then return nil end
    if BombAt(M, x, y) or MineAt(M, x, y) then return nil end
    if trap then
        if P.traps <= 0 then return nil end
        P.traps = P.traps - 1
        local mine = { x = x, y = y, owner = seat, arm = MINE_ARM, mine = true }
        table.insert(M.mines, mine)
        M:Event('T' .. seat)
        return mine
    end
    if P.curse == 'nobomb' or P.placed >= P.bombs then return nil end
    M.nextBomb = M.nextBomb + 1
    local fuse = FUSE
    if P.curse == 'short' then fuse = 1.2 end
    local b = { id = M.nextBomb, x = x, y = y, owner = seat, timer = fuse, range = P.fire, pierce = P.pierce, slide = nil, off = 0 }
    table.insert(M.bombs, b)
    P.placed = P.placed + 1
    M:Event('B' .. Index(M.W, x, y))
    return b
end

--- A kick by seat at the bomb on (x, y), towards dir.
function Match.Kick(M, seat, x, y, dir)
    local P = M.players[seat]
    if M.phase ~= 'play' or not P or not P.alive or not P.kick then return end
    if type(dir) ~= 'number' or dir < 1 or dir > 4 then return end
    local b = BombAt(M, x, y)
    if b and not b.slide then
        b.slide = dir
        b.off = 0
        M:Event('K')
    end
end

--- Where a player on another copy says they are.
function Match.Report(M, seat, dir, moving, fx, fy, tx, ty, t)
    local P = M.players[seat]
    if not P or not P.alive or M.phase == 'start' or M.phase == 'countdown' then return end
    if type(fx) ~= 'number' or type(fy) ~= 'number' or type(tx) ~= 'number' or type(ty) ~= 'number' then return end
    if fx < 1 or fy < 1 or tx < 1 or ty < 1 or fx > M.W or tx > M.W or fy > M.H or ty > M.H then return end
    if math.abs(fx - tx) + math.abs(fy - ty) > 1 then return end
    P.fx, P.fy, P.tx, P.ty, P.t = fx, fy, tx, ty, t
    P.moving = moving and true or false
    P.dir = dir
    P.x = fx + (tx - fx) * t
    P.y = fy + (ty - fy) * t
end

-- the blast of bomb b; bombs it reaches go off at once
-- a trap bomb blasts as far as its owner's fire, at least 2
function MineRange(M, m)
    local owner = M.players[m.owner]
    if owner then return math.max(2, owner.fire) end
    return 2
end

function Match.Explode(M, b)
    for i = 1, table.getn(M.bombs) do
        if M.bombs[i] == b then
            table.remove(M.bombs, i)
            break
        end
    end
    local owner = M.players[b.owner]
    if owner and not b.mine then owner.placed = math.max(0, owner.placed - 1) end
    local cells = BlastCells(M, b.x, b.y, b.range, b.pierce)
    M:Event('X' .. Index(M.W, b.x, b.y))
    local chain = {}
    for k = 1, table.getn(cells) do
        local x, y, kind = cells[k][1], cells[k][2], cells[k][3]
        local i = Index(M.W, x, y)
        local f = M.flames[i]
        if f then
            if f.kind ~= kind and f.kind ~= 'c' then
                -- crossing blasts
                if (f.kind == 'h' or f.kind == 'l' or f.kind == 'r') ~= (kind == 'h' or kind == 'l' or kind == 'r') then kind = 'c' end
                if kind == 'h' or kind == 'v' then f.kind = kind elseif kind == 'c' then f.kind = 'c' end
            end
            f.t = FLAME_TIME
            f.owner = b.owner
        else
            M.flames[i] = { t = FLAME_TIME, kind = kind, owner = b.owner }
        end
        if M.grid[i] == SOFT then
            M.grid[i] = FLOOR
            M.burn[i] = BURN_TIME
            M:Changed()
        elseif M.items[i] then
            M.items[i] = nil
            M:Changed()
        end
        local other = BombAt(M, x, y)
        if other then table.insert(chain, other) end
        local mine = MineAt(M, x, y)
        if mine then table.insert(chain, mine) end
    end
    for k = 1, table.getn(chain) do
        local c = chain[k]
        if c.mine then
            for i = 1, table.getn(M.mines) do
                if M.mines[i] == c then
                    table.remove(M.mines, i)
                    break
                end
            end
            M:Explode({ x = c.x, y = c.y, owner = c.owner, range = MineRange(M, c), mine = true })
        else
            -- still on the board (not gone off in this chain already)
            local still = false
            for i = 1, table.getn(M.bombs) do
                if M.bombs[i] == c then still = true end
            end
            if still then M:Explode(c) end
        end
    end
end

function Match.Kill(M, P, why, by)
    if not P.alive then return end
    P.alive = false
    P.moving = false
    P.deathAt = M.clock
    P.killedBy = by
    P.deathWhy = why
    M:Event('D' .. P.seat)
end

function Match.Pickup(M, P, item)
    if item == 'b' then P.bombs = math.min(MAX_BOMBS, P.bombs + 1)
    elseif item == 'f' then P.fire = math.min(MAX_FIRE, P.fire + 1)
    elseif item == 's' then P.sp = math.min(6, P.sp + 1)
    elseif item == 'k' then P.kick = true
    elseif item == 'p' then P.pierce = true
    elseif item == 't' then P.traps = P.traps + 2
    elseif item == 'h' then P.shield = true
    elseif item == 'm' then P.fire = MAX_FIRE
    elseif item == 'x' then
        P.curse = CURSES[floor(M.rand() * table.getn(CURSES)) + 1]
        P.curseLeft = CURSE_TIME
    end
    M:Event('P' .. P.seat .. item)
end

-- the walls of sudden death: every cell in a spiral from the outside in
local function SpiralOrder(W, H)
    local order = {}
    local x0, y0, x1, y1 = 2, 2, W - 1, H - 1
    while x0 <= x1 and y0 <= y1 do
        for x = x0, x1 do table.insert(order, { x, y0 }) end
        for y = y0 + 1, y1 do table.insert(order, { x1, y }) end
        if y1 > y0 then for x = x1 - 1, x0, -1 do table.insert(order, { x, y1 }) end end
        if x1 > x0 then for y = y1 - 1, y0 + 1, -1 do table.insert(order, { x0, y }) end end
        x0, y0, x1, y1 = x0 + 1, y0 + 1, x1 - 1, y1 - 1
    end
    return order
end

function Match.SuddenDeath(M, dt)
    if not M.wallOrder then
        M.wallOrder = SpiralOrder(M.W, M.H)
        M.wallNext = 1
        M.wallTimer = 0
        M:Event('S')
    end
    M.wallTimer = M.wallTimer - dt
    while M.wallTimer <= 0 and M.wallNext <= table.getn(M.wallOrder) do
        M.wallTimer = M.wallTimer + WALL_STEP
        local c = M.wallOrder[M.wallNext]
        M.wallNext = M.wallNext + 1
        local x, y = c[1], c[2]
        local i = Index(M.W, x, y)
        if M.grid[i] ~= HARD then
            M.grid[i] = HARD
            M.items[i] = nil
            M.burn[i] = nil
            M.hidden[i] = nil
            M:Changed()
            for k = table.getn(M.bombs), 1, -1 do
                local b = M.bombs[k]
                if b.x == x and b.y == y then
                    table.remove(M.bombs, k)
                    local owner = M.players[b.owner]
                    if owner then owner.placed = math.max(0, owner.placed - 1) end
                end
            end
            for k = table.getn(M.mines), 1, -1 do
                if M.mines[k].x == x and M.mines[k].y == y then table.remove(M.mines, k) end
            end
            for k = 1, table.getn(M.players) do
                local P = M.players[k]
                -- anyone on the cell, or on the way into it or out of it
                local hit = (P.fx == x and P.fy == y) or (P.moving and P.tx == x and P.ty == y)
                if P.alive and hit then M:Kill(P, 'wall') end
            end
            M:Event('W' .. i)
        end
    end
    -- bombs from the sky, coming faster and faster
    M.suddenFor = M.suddenFor + dt
    M.rainTimer = M.rainTimer - dt
    if M.rainTimer <= 0 then
        M.rainTimer = math.max(RAIN_FASTEST, RAIN_START - M.suddenFor * RAIN_SPEEDUP)
        local alive = M:Alive()
        local n = 1
        if table.getn(alive) >= 4 then n = 2 end
        for k = 1, n do M:RainTarget(alive) end
    end
    for k = table.getn(M.falls), 1, -1 do
        local f = M.falls[k]
        f.t = f.t - dt
        if f.t <= 0 then
            table.remove(M.falls, k)
            if CellAt(M, f.x, f.y) == FLOOR and not BombAt(M, f.x, f.y) then
                M.nextBomb = M.nextBomb + 1
                table.insert(M.bombs, { id = M.nextBomb, x = f.x, y = f.y, owner = 0, timer = RAIN_FUSE,
                                        range = RAIN_RANGE, slide = nil, off = 0 })
                M:Event('A' .. Index(M.W, f.x, f.y))
            end
        end
    end
end

-- where the next bomb from the sky lands: mostly near someone still in, else anywhere free
function Match.RainTarget(M, alive)
    local function Free(x, y)
        if CellAt(M, x, y) ~= FLOOR or BombAt(M, x, y) then return false end
        for k = 1, table.getn(M.falls) do
            if M.falls[k].x == x and M.falls[k].y == y then return false end
        end
        return true
    end
    local x, y = nil, nil
    if table.getn(alive) > 0 and M.rand() < 0.6 then
        local P = alive[floor(M.rand() * table.getn(alive)) + 1]
        local px, py = TileOf(P)
        for try = 1, 8 do
            local cx = px + floor(M.rand() * 5) - 2
            local cy = py + floor(M.rand() * 5) - 2
            if Free(cx, cy) then
                x, y = cx, cy
                break
            end
        end
    end
    if not x then
        for try = 1, 40 do
            local cx = floor(M.rand() * M.W) + 1
            local cy = floor(M.rand() * M.H) + 1
            if Free(cx, cy) then
                x, y = cx, cy
                break
            end
        end
    end
    if x then table.insert(M.falls, { x = x, y = y, t = FALL_TIME }) end
end

-- kicked bombs slide until something is in the way
function Match.Slide(M, b, dt)
    local d = b.slide
    if b.off == 0 then
        local nx, ny = b.x + DX[d], b.y + DY[d]
        local blocked = CellAt(M, nx, ny) ~= FLOOR or M.burn[Index(M.W, nx, ny)] or BombAt(M, nx, ny) ~= nil
            or M.items[Index(M.W, nx, ny)] ~= nil
        if not blocked then
            for k = 1, table.getn(M.players) do
                local P = M.players[k]
                local px, py = TileOf(P)
                if P.alive and px == nx and py == ny then blocked = true end
            end
        end
        if blocked then
            b.slide = nil
            return
        end
    end
    b.off = b.off + dt * SLIDE_SPEED
    if b.off >= 1 then
        b.x, b.y = b.x + DX[d], b.y + DY[d]
        b.off = 0
        if M.flames[Index(M.W, b.x, b.y)] then b.timer = 0 end
    end
end

--- The match after dt more seconds. `inputs[seat]` = wanted direction for the players and
--- bots this copy moves (bots choose their own).
function Match.Step(M, dt)
    M.clock = M.clock + dt
    if M.phase == 'start' then return end
    if M.phase == 'countdown' then
        M.timer = M.timer - dt
        if M.timer <= 0 then
            M.phase = 'play'
            M:Event('G')
        end
        return
    end
    if M.phase == 'roundover' then
        M.timer = M.timer - dt
        if M.timer <= 0 then
            if M.winner then
                M.phase = 'over'
                M:Event('O')
            else
                M:StartRound()
            end
        end
        return
    end
    if M.phase == 'over' then return end

    -- play (or the short wait after the last death)
    M.timeLeft = M.timeLeft - dt
    if M.timeLeft <= 0 then
        M.timeLeft = 0
        M.sudden = true
        M:SuddenDeath(dt)
    end

    -- bots and local players move (bots do not kick)
    for k = 1, table.getn(M.players) do
        local P = M.players[k]
        if P.alive and not P.remote then
            local arrive = nil
            if P.bot then
                Bot(M, P, dt)
                arrive = BotArrive
            end
            local kx, ky, kd = Move(M, P, dt, P.want, arrive)
            if kx and not P.bot then M:Kick(P.seat, kx, ky, kd) end
        end
        -- under a fallen wall
        if P.alive then
            local x, y = TileOf(P)
            if CellAt(M, x, y) == HARD then M:Kill(P, 'wall') end
        end
    end

    -- curses
    for k = 1, table.getn(M.players) do
        local P = M.players[k]
        if P.alive and P.curse then
            P.curseLeft = P.curseLeft - dt
            if P.curseLeft <= 0 then
                P.curse = nil
            elseif P.curse == 'drop' then
                local x, y = TileOf(P)
                M:Drop(P.seat, x, y, false)
            end
        end
        if P.grace > 0 then P.grace = P.grace - dt end
    end
    -- a curse jumps to whoever it touches
    for a = 1, table.getn(M.players) do
        local P = M.players[a]
        if P.alive and P.curse then
            local ax, ay = TileOf(P)
            for c = 1, table.getn(M.players) do
                local Q = M.players[c]
                if Q ~= P and Q.alive and not Q.curse then
                    local qx, qy = TileOf(Q)
                    if qx == ax and qy == ay then
                        Q.curse, Q.curseLeft = P.curse, P.curseLeft
                        M:Event('C' .. Q.seat)
                    end
                end
            end
        end
    end

    -- bombs
    local due = {}
    for k = 1, table.getn(M.bombs) do
        local b = M.bombs[k]
        if b.slide then M:Slide(b, dt) end
        b.timer = b.timer - dt
        if b.timer <= 0 then table.insert(due, b) end
    end
    for k = 1, table.getn(due) do
        local still = false
        for i = 1, table.getn(M.bombs) do
            if M.bombs[i] == due[k] then still = true end
        end
        if still then M:Explode(due[k]) end
    end
    -- mines: armed after a moment, go off under anyone but their owner (a list copy: one
    -- going off can set off others, which leave the list)
    local mines = {}
    for k = 1, table.getn(M.mines) do mines[k] = M.mines[k] end
    for k = 1, table.getn(mines) do
        local m = mines[k]
        local at = nil
        for i = 1, table.getn(M.mines) do
            if M.mines[i] == m then at = i end
        end
        if not at then
            -- gone off in a chain already
        elseif m.arm > 0 then
            m.arm = m.arm - dt
        elseif m.fuse then
            m.fuse = m.fuse - dt
            if m.fuse <= 0 then
                table.remove(M.mines, at)
                M:Explode({ x = m.x, y = m.y, owner = m.owner, range = MineRange(M, m), mine = true })
            end
        else
            for c = 1, table.getn(M.players) do
                local P = M.players[c]
                local px, py = TileOf(P)
                if P.alive and P.seat ~= m.owner and px == m.x and py == m.y then
                    m.fuse = MINE_FUSE
                    M:Event('M' .. Index(M.W, m.x, m.y))
                end
            end
        end
    end
    -- flames die down, burnt crates show what they hid
    for i, f in M.flames do
        f.t = f.t - dt
        if f.t <= 0 then M.flames[i] = nil end
    end
    for i, t in M.burn do
        local left = t - dt
        if left <= 0 then
            M.burn[i] = nil
            if M.hidden[i] then
                M.items[i] = M.hidden[i]
                M.hidden[i] = nil
            end
            M:Changed()
        else
            M.burn[i] = left
        end
    end

    -- the players: burnt, or picking something up
    for k = 1, table.getn(M.players) do
        local P = M.players[k]
        if P.alive then
            local x, y = TileOf(P)
            local i = Index(M.W, x, y)
            if M.flames[i] then
                if P.shield then
                    P.shield = false
                    P.grace = SHIELD_GRACE
                    M:Event('H' .. P.seat)
                elseif P.grace <= 0 then
                    M:Kill(P, 'flame', M.flames[i].owner)
                end
            elseif M.items[i] then
                local item = M.items[i]
                M.items[i] = nil
                M:Changed()
                M:Pickup(P, item)
            end
        end
    end

    -- the end of the round: the last one standing (or nobody)
    local alive = M:Alive()
    if M.phase == 'play' and table.getn(alive) <= 1 then
        M.phase = 'ending'
        M.timer = END_DELAY
    elseif M.phase == 'ending' then
        M.timer = M.timer - dt
        if M.timer <= 0 then
            local winner = nil
            if table.getn(alive) == 1 then winner = alive[1] end
            M.roundWinner = winner and winner.seat or 0
            if winner then
                winner.wins = winner.wins + 1
                if winner.wins >= M.set.wins then M.winner = winner.seat end
            end
            -- only one player left in the match: it is over
            if not M.winner and M:InPlay() <= 1 then
                local last = nil
                for k = 1, table.getn(M.players) do
                    if not M.players[k].left then last = M.players[k] end
                end
                M.winner = last and last.seat or 0
            end
            M.phase = 'roundover'
            M.timer = ROUND_PAUSE
            M:Event('E' .. M.roundWinner)
        end
    end
end

--- A player left the match (their commander dies).
function Match.Leave(M, seat)
    local P = M.players[seat]
    if not P or P.left then return end
    P.left = true
    if P.alive then M:Kill(P, 'left') end
end

----------------------------------------------------------------------------
-- bots
----------------------------------------------------------------------------

-- seconds until each cell burns: from the bombs (a chain goes off with the first) and the
-- flames now (0). extra = { x, y, range, timer } as if one more bomb were dropped.
function Danger(M, extra)
    local bombs = {}
    for k = 1, table.getn(M.bombs) do
        local b = M.bombs[k]
        table.insert(bombs, { x = b.x, y = b.y, range = b.range, pierce = b.pierce, timer = b.timer })
    end
    -- bombs still falling from the sky
    for k = 1, table.getn(M.falls or {}) do
        local f = M.falls[k]
        table.insert(bombs, { x = f.x, y = f.y, range = RAIN_RANGE, timer = f.t + RAIN_FUSE })
    end
    if extra then table.insert(bombs, extra) end
    -- chains: a bomb in another's blast goes with the earlier one
    local cellsOf = {}
    for k = 1, table.getn(bombs) do cellsOf[k] = BlastCells(M, bombs[k].x, bombs[k].y, bombs[k].range, bombs[k].pierce) end
    local changed = true
    local guard = 0
    while changed and guard < 20 do
        changed = false
        guard = guard + 1
        for a = 1, table.getn(bombs) do
            for c = 1, table.getn(cellsOf[a]) do
                local cx, cy = cellsOf[a][c][1], cellsOf[a][c][2]
                for o = 1, table.getn(bombs) do
                    if o ~= a and bombs[o].x == cx and bombs[o].y == cy and bombs[o].timer > bombs[a].timer then
                        bombs[o].timer = bombs[a].timer
                        changed = true
                    end
                end
            end
        end
    end
    local danger = {}
    for a = 1, table.getn(bombs) do
        for c = 1, table.getn(cellsOf[a]) do
            local i = Index(M.W, cellsOf[a][c][1], cellsOf[a][c][2])
            if danger[i] == nil or danger[i] > bombs[a].timer then danger[i] = bombs[a].timer end
        end
    end
    for i, f in M.flames do danger[i] = 0 end
    return danger
end

-- breadth-first search from the bot's cell; visit(i, x, y, steps) returns true to stop.
-- A cell is entered only when it will not burn while the bot is in it.
local function Search(M, P, danger, margin, visit)
    local sx, sy = TileOf(P)
    local speed = Speed(P)
    local start = Index(M.W, sx, sy)
    local prev = { [start] = 0 }
    local steps = { [start] = 0 }
    local queue = { start }
    local head = 1
    if visit(start, sx, sy, 0) then return start, prev end
    while head <= table.getn(queue) do
        local i = queue[head]
        head = head + 1
        local x = i - floor((i - 1) / M.W) * M.W
        local y = floor((i - 1) / M.W) + 1
        for d = 1, 4 do
            local nx, ny = x + DX[d], y + DY[d]
            local j = Index(M.W, nx, ny)
            if prev[j] == nil and Passable(M, nx, ny, sx, sy) and not (nx == sx and ny == sy) then
                local s = steps[i] + 1
                local arrive = s / speed
                local burns = danger[j]
                -- not into a cell that burns while we would be there
                local ok = burns == nil or burns > arrive + 1 / speed + margin or burns + FLAME_TIME < arrive - margin
                if ok then
                    prev[j] = i
                    steps[j] = s
                    if visit(j, nx, ny, s) then return j, prev end
                    if s < 30 then table.insert(queue, j) end
                end
            end
        end
    end
    return nil, prev
end

-- the path (list of cells, first step first) to cell `goal`
local function PathTo(prev, goal)
    local path = {}
    local i = goal
    while prev[i] and prev[i] ~= 0 do
        table.insert(path, 1, i)
        i = prev[i]
    end
    return path
end

local function NextDir(M, P, path)
    local x, y = TileOf(P)
    local j = path[1]
    if not j then return 0 end
    local nx = j - floor((j - 1) / M.W) * M.W
    local ny = floor((j - 1) / M.W) + 1
    for d = 1, 4 do
        if x + DX[d] == nx and y + DY[d] == ny then return d end
    end
    return 0
end

-- something worth a bomb here: a crate next to the cell, or another player in the blast
local function WorthBombing(M, P, x, y)
    for d = 1, 4 do
        if CellAt(M, x + DX[d], y + DY[d]) == SOFT then return true end
    end
    local cells = BlastCells(M, x, y, P.fire, P.pierce)
    for c = 1, table.getn(cells) do
        for k = 1, table.getn(M.players) do
            local Q = M.players[k]
            if Q ~= P and Q.alive then
                local qx, qy = TileOf(Q)
                if qx == cells[c][1] and qy == cells[c][2] then return true end
            end
        end
    end
    return false
end

-- a safe cell can be reached after dropping a bomb here
local function CanEscape(M, P, x, y, margin)
    local extra = { x = x, y = y, range = P.fire, pierce = P.pierce, timer = FUSE }
    if P.curse == 'short' then extra.timer = 1.2 end
    local danger = Danger(M, extra)
    -- the new bomb blocks its cell for everyone but the bot standing on it
    table.insert(M.bombs, { x = x, y = y, range = P.fire, pierce = P.pierce, timer = extra.timer, ghost = true })
    local goal = Search(M, P, danger, margin, function(i, cx, cy, s)
        return danger[i] == nil
    end)
    table.remove(M.bombs)
    return goal ~= nil, danger
end

-- a bot reached a cell: the next step of its path
function BotArrive(P)
    local ai = P.ai
    local M = P.match
    if not ai or not M then return 0 end
    local x, y = TileOf(P)
    if ai.path[1] == Index(M.W, x, y) then table.remove(ai.path, 1) end
    P.want = NextDir(M, P, ai.path)
    return P.want
end

--- A bot's turn: where to go, and when to drop a bomb.
function Bot(M, P, dt)
    P.match = M
    if M.phase ~= 'play' and M.phase ~= 'ending' then
        P.want = 0
        return
    end
    local L = BOT_LEVELS[P.bot] or BOT_LEVELS.normal
    P.ai = P.ai or { think = 0, path = {}, goal = nil }
    local ai = P.ai
    ai.think = ai.think - dt
    -- follow the path between thoughts
    if not P.moving then
        local x, y = TileOf(P)
        if ai.path[1] == Index(M.W, x, y) then table.remove(ai.path, 1) end
        P.want = NextDir(M, P, ai.path)
        if ai.bombHere and table.getn(ai.path) == 0 then ai.bombHere = false end
    end
    if ai.think > 0 then return end
    ai.think = L.think * (0.7 + M.rand() * 0.6)
    if P.moving then return end

    local x, y = TileOf(P)
    local here = Index(M.W, x, y)
    local danger = Danger(M)
    local margin = L.margin

    -- in danger: run to the nearest safe cell
    if danger[here] ~= nil then
        local goal, prev = Search(M, P, danger, margin, function(i) return danger[i] == nil end)
        if goal then
            ai.path = PathTo(prev, goal)
        else
            -- nowhere safe: the cell that burns last
            local best, bestT = nil, -1
            local _, prev2 = Search(M, P, danger, -1, function(i)
                local t = danger[i] or 99
                if t > bestT then best, bestT = i, t end
                return false
            end)
            if best then ai.path = PathTo(prev2, best) end
        end
        P.want = NextDir(M, P, ai.path)
        return
    end

    -- a bomb here?
    local canDrop = P.placed < P.bombs and P.curse ~= 'nobomb' and not BombAt(M, x, y)
    if canDrop and WorthBombing(M, P, x, y) then
        local careless = M.rand() < L.mistake
        local ok = careless or CanEscape(M, P, x, y, margin)
        if ok then
            M:Drop(P.seat, x, y, false)
            -- then away from it
            local danger2 = Danger(M)
            local goal, prev = Search(M, P, danger2, margin, function(i) return danger2[i] == nil end)
            if goal then ai.path = PathTo(prev, goal) else ai.path = {} end
            P.want = NextDir(M, P, ai.path)
            ai.think = L.think * 0.5
            return
        end
    end
    -- a trap for a chaser
    if P.traps > 0 and M.rand() < 0.08 then M:Drop(P.seat, x, y, true) end

    -- somewhere to go: an item, a crate to blast, or another player
    local bestGoal, bestScore, bestPrev = nil, -1, nil
    local wantItems = M.rand() < L.items
    local _, prev = Search(M, P, danger, margin, function(i, cx, cy, s)
        if danger[i] ~= nil then return false end
        local score = 0
        local item = M.items[i]
        if item and wantItems and (item ~= 'x' or P.bot == 'easy') then score = 60 - s * 3 end
        if score <= 0 and canDrop and s > 0 and WorthBombing(M, P, cx, cy) then
            score = 30 - s * 2
            -- chasing players instead of crates
            for k = 1, table.getn(M.players) do
                local Q = M.players[k]
                if Q ~= P and Q.alive then
                    local qx, qy = TileOf(Q)
                    if math.abs(qx - cx) + math.abs(qy - cy) <= P.fire then score = score + 20 * L.chase end
                end
            end
        end
        if score > 0 then
            score = score + M.rand() * 8
            if score > bestScore then bestGoal, bestScore = i, score end
        end
        return false
    end)
    if bestGoal then
        ai.path = PathTo(prev, bestGoal)
    else
        -- nothing in reach: wander a step
        local dirs = {}
        for d = 1, 4 do
            local nx, ny = x + DX[d], y + DY[d]
            local j = Index(M.W, nx, ny)
            if Passable(M, nx, ny, x, y) and danger[j] == nil then table.insert(dirs, j) end
        end
        if table.getn(dirs) > 0 then ai.path = { dirs[floor(M.rand() * table.getn(dirs)) + 1] } else ai.path = {} end
    end
    P.want = NextDir(M, P, ai.path)
end

----------------------------------------------------------------------------
-- what the host sends: the match in text
----------------------------------------------------------------------------

--- The arena as one character per cell: walls, crates, burning crates (~), items.
function MapText(M)
    local parts = {}
    for i = 1, M.W * M.H do
        local c = M.grid[i]
        if c == FLOOR then
            if M.burn[i] then c = '~' elseif M.items[i] then c = M.items[i] end
        end
        parts[i] = c
    end
    return table.concat(parts)
end

local function R1(v) return floor(v * 100 + 0.5) end

-- FA's table.concat takes strings only, a number in the list is an error there
local function Join(list, sep)
    local out = {}
    for k = 1, table.getn(list) do out[k] = tostring(list[k]) end
    return table.concat(out, sep)
end

--- The moving parts of the match for one player (`seat`, or 0 for a watcher).
function Snapshot(M, seat)
    local p = {}
    for k = 1, table.getn(M.players) do
        local P = M.players[k]
        local flags = 0
        if P.alive then flags = flags + 1 end
        if P.moving then flags = flags + 2 end
        if P.shield then flags = flags + 4 end
        if P.grace > 0 then flags = flags + 8 end
        if P.kick then flags = flags + 16 end
        if P.pierce then flags = flags + 64 end
        if P.left then flags = flags + 32 end
        local curse = '-'
        if P.curse then curse = P.curse end
        p[k] = Join({ P.fx, P.fy, P.tx, P.ty, R1(P.t), P.dir, flags, P.bombs, P.fire, P.sp, P.traps, P.wins, curse, R1(P.curseLeft or 0) }, ',')
    end
    local b = {}
    for k = 1, table.getn(M.bombs) do
        local bomb = M.bombs[k]
        b[k] = Join({ bomb.x, bomb.y, R1(bomb.off), bomb.slide or 0, R1(bomb.timer), bomb.owner }, ',')
    end
    local f = {}
    for i, fl in M.flames do table.insert(f, i .. fl.kind) end
    local mines = {}
    for k = 1, table.getn(M.mines) do
        local m = M.mines[k]
        if m.owner == seat then table.insert(mines, Index(M.W, m.x, m.y)) end
    end
    return {
        ph = M.phase, rd = M.round, tm = R1(M.timer), tl = R1(M.timeLeft or 0), sd = M.sudden and 1 or 0,
        p = table.concat(p, ';'), b = table.concat(b, ';'), f = table.concat(f, ','),
        mi = Join(mines, ','), mv = M.mapVersion, ev = Join(M.events, ','), fa = FallsText(M),
        rw = M.roundWinner, win = M.winner,
    }
end

--- Cells where bombs from the sky are about to land, as text.
function FallsText(M)
    local list = {}
    for k = 1, table.getn(M.falls or {}) do
        local f = M.falls[k]
        table.insert(list, Index(M.W, f.x, f.y))
    end
    return Join(list, ',')
end

--- Cells of seat's trap bombs, as text (only their owner sees them).
function MinesOf(M, seat)
    local mines = {}
    for k = 1, table.getn(M.mines) do
        local m = M.mines[k]
        if m.owner == seat then table.insert(mines, Index(M.W, m.x, m.y)) end
    end
    return Join(mines, ',')
end

--- The parts that change only per round: size, theme, the seats.
function RoundInfo(M)
    local names, bots = {}, {}
    for k = 1, table.getn(M.players) do
        names[k] = M.players[k].name
        bots[k] = M.players[k].bot or ''
    end
    return { w = M.W, h = M.H, th = M.theme, lay = M.layout, rd = M.round, names = names, bots = bots,
             wins = M.set.wins }
end
