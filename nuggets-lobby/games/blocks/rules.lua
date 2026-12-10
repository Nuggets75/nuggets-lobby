-- Nuggets custom lobby: Block Drop rules (no UI).
--
-- The falling-block game in its modern form: a field of 10 columns and 20 rows (two more
-- above it, where new pieces appear), the seven pieces dealt from shuffled sets of all seven,
-- a hold slot, five pieces shown ahead, rotation with the usual wall kicks, half a second to
-- slide a piece that has landed (renewed by moving it, 15 times at most), T-spins,
-- back-to-back and combo bonuses. The speed follows the usual curve: level 1 falls a row a
-- second, level 15 a row every 7 ms, level 20 all the way at once.
--
-- Game:Update(dt) runs a game on real time. Keys go in as Press / Release (held left, right
-- and down repeat by themselves) and Rotate / HardDrop / Hold. In versus a clear makes an
-- attack: it first cancels the garbage waiting for you, the rest goes out (TakeAttack).
-- Waiting garbage comes up under the stack when a piece lands without clearing a line.
--
-- Rows count from the bottom (1) up; columns from the left (1).

local ROOT = string.gsub(__moduleinfo.name, 'blocks/[^/]*$', '')
local Rng = import(ROOT .. 'rng.lua')

local floor = math.floor

WIDTH  = 10
HEIGHT = 20     -- the field
SHOWN  = 22     -- rows drawn: the field and the two above it
ROWS   = 24     -- rows kept; a block pushed above them ends the game
QUEUE  = 5      -- pieces shown ahead

LOCK_DELAY    = 0.5
LOCK_RESETS   = 15
DAS           = 0.15     -- a held left or right waits this long, then repeats every ARR
ARR           = 0.033
SOFT_SPEED    = 20       -- soft drop: this many times the falling speed, 20 rows a second at least
GARBAGE_DELAY = 0.5      -- garbage can be cancelled this long before it can come up
GARBAGE_CAP   = 8        -- garbage rows that come up at once
MAX_LEVEL     = 20

SPRINT_LINES   = 40
MARATHON_LINES = 150
ULTRA_TIME     = 120

KINDS = { 'I', 'O', 'T', 'S', 'Z', 'J', 'L' }
GARBAGE = 8
CHARS = { 'I', 'O', 'T', 'S', 'Z', 'J', 'L', 'G' }
local CODE = { I = 1, O = 2, T = 3, S = 4, Z = 5, J = 6, L = 7, G = 8 }
local T_PIECE = 3

-- seconds per row for levels 1 to 20: (0.8 - (level - 1) * 0.007) ^ (level - 1)
GRAVITY = { 1, 0.793, 0.6178, 0.4727, 0.3552, 0.262, 0.1897, 0.1347, 0.09388, 0.06415,
            0.04298, 0.02822, 0.01815, 0.01144, 0.007059, 0.004264, 0.00252, 0.001457, 0.0008239, 0.0004554 }

-- the cells of each piece in its four rotations: x across and y down inside the piece's box
SHAPES = {
    { { 0,1, 1,1, 2,1, 3,1 }, { 2,0, 2,1, 2,2, 2,3 }, { 0,2, 1,2, 2,2, 3,2 }, { 1,0, 1,1, 1,2, 1,3 } },  -- I
    { { 0,0, 1,0, 0,1, 1,1 }, { 0,0, 1,0, 0,1, 1,1 }, { 0,0, 1,0, 0,1, 1,1 }, { 0,0, 1,0, 0,1, 1,1 } },  -- O
    { { 1,0, 0,1, 1,1, 2,1 }, { 1,0, 1,1, 2,1, 1,2 }, { 0,1, 1,1, 2,1, 1,2 }, { 1,0, 0,1, 1,1, 1,2 } },  -- T
    { { 1,0, 2,0, 0,1, 1,1 }, { 1,0, 1,1, 2,1, 2,2 }, { 1,1, 2,1, 0,2, 1,2 }, { 0,0, 0,1, 1,1, 1,2 } },  -- S
    { { 0,0, 1,0, 1,1, 2,1 }, { 2,0, 1,1, 2,1, 1,2 }, { 0,1, 1,1, 1,2, 2,2 }, { 1,0, 0,1, 1,1, 0,2 } },  -- Z
    { { 0,0, 0,1, 1,1, 2,1 }, { 1,0, 2,0, 1,1, 1,2 }, { 0,1, 1,1, 2,1, 2,2 }, { 1,0, 1,1, 0,2, 1,2 } },  -- J
    { { 2,0, 0,1, 1,1, 2,1 }, { 1,0, 1,1, 1,2, 2,2 }, { 0,1, 1,1, 2,1, 0,2 }, { 0,0, 1,0, 1,1, 1,2 } },  -- L
}
-- the box's left column when a piece appears (the box's top row is SHOWN)
SPAWN_X = { 4, 5, 4, 4, 4, 4, 4 }
-- the box's width (for drawing the pieces in the hold and the queue)
BOX = { 4, 2, 3, 3, 3, 3, 3 }

-- wall kicks: tried in order, x right and y up; key from * 4 + to (rotations 0 to 3)
local KICKS = {
    [1]  = { 0,0, -1,0, -1,1, 0,-2, -1,-2 },
    [4]  = { 0,0, 1,0, 1,-1, 0,2, 1,2 },
    [6]  = { 0,0, 1,0, 1,-1, 0,2, 1,2 },
    [9]  = { 0,0, -1,0, -1,1, 0,-2, -1,-2 },
    [11] = { 0,0, 1,0, 1,1, 0,-2, 1,-2 },
    [14] = { 0,0, -1,0, -1,-1, 0,2, -1,2 },
    [12] = { 0,0, -1,0, -1,-1, 0,2, -1,2 },
    [3]  = { 0,0, 1,0, 1,1, 0,-2, 1,-2 },
}
local KICKS_I = {
    [1]  = { 0,0, -2,0, 1,0, -2,-1, 1,2 },
    [4]  = { 0,0, 2,0, -1,0, 2,1, -1,-2 },
    [6]  = { 0,0, -1,0, 2,0, -1,2, 2,-1 },
    [9]  = { 0,0, 1,0, -2,0, 1,-2, -2,1 },
    [11] = { 0,0, 2,0, -1,0, 2,1, -1,-2 },
    [14] = { 0,0, -2,0, 1,0, -2,-1, 1,2 },
    [12] = { 0,0, 1,0, -2,0, 1,-2, -2,1 },
    [3]  = { 0,0, -1,0, 2,0, -1,2, 2,-1 },
}

-- the T's box corners (x, y down), and the two in front for each rotation
local CORNERS = { 0,0, 2,0, 0,2, 2,2 }
local FRONT = { { 0,0, 2,0 }, { 2,0, 2,2 }, { 0,2, 2,2 }, { 0,0, 0,2 } }

-- points per clear (times the level); index lines + 1
local POINTS        = { 0, 100, 300, 500, 800 }
local POINTS_TSPIN  = { 400, 800, 1200, 1600 }
local POINTS_MINI   = { 100, 200, 400 }
local POINTS_CLEAR  = { 800, 1200, 1800, 2000 }   -- a perfect clear, by lines

-- garbage sent per clear; index lines + 1
local ATTACK        = { 0, 0, 1, 2, 4 }
local ATTACK_TSPIN  = { 0, 2, 4, 6 }
local ATTACK_MINI   = { 0, 0, 1 }
local ATTACK_COMBO  = { 0, 0, 1, 1, 1, 2, 2, 3, 3, 4, 4, 4, 5 }   -- by combo (0 = the first clear)
local ATTACK_CLEAR  = 10

CLEAR_NAMES = { 'SINGLE', 'DOUBLE', 'TRIPLE', 'QUAD' }

--- Seconds per row at a level.
function Gravity(level)
    if level < 1 then level = 1 end
    if level > MAX_LEVEL then level = MAX_LEVEL end
    return GRAVITY[level]
end

local function EmptyRow()
    return { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
end

local function Mod4(n) return n - floor(n / 4) * 4 end

----------------------------------------------------------------------------
-- the game
----------------------------------------------------------------------------

Game = {}
Game.__index = Game

--- opts: mode ('marathon', 'sprint', 'ultra', 'endless' or 'versus'), level (1 to 15),
--- seed, rise (versus: the level goes up one every `rise` seconds; 0 or nil for never).
function NewGame(opts)
    opts = opts or {}
    local level = floor(tonumber(opts.level) or 1)
    if level < 1 then level = 1 end
    if level > MAX_LEVEL then level = MAX_LEVEL end
    local g = setmetatable({
        mode = opts.mode or 'marathon', startLevel = level, level = level, rise = opts.rise or 0,
        grid = {}, queue = {}, bag = {}, hold = 0, holdUsed = false, cur = nil,
        lines = 0, score = 0, combo = -1, b2b = false, pieces = 0, time = 0,
        fall = 0, lockTimer = 0, resets = 0, lowest = 0, lastRotate = false, lastKick = 0,
        held = { left = false, right = false, down = false }, dir = 0, das = 0, arr = 0,
        incoming = {}, events = {}, attackOut = 0, sent = 0, received = 0,
        over = false, result = nil, version = 0, lastClear = nil, clearId = 0,
    }, Game)
    g.rng = Rng.New(opts.seed or 1)
    for y = 1, ROWS do g.grid[y] = EmptyRow() end
    while table.getn(g.queue) < QUEUE do table.insert(g.queue, g:Deal()) end
    g:Spawn()
    return g
end

-- the next piece of the current shuffled set of seven
function Game.Deal(self)
    if table.getn(self.bag) == 0 then
        local set = { 1, 2, 3, 4, 5, 6, 7 }
        for i = 7, 2, -1 do
            local j = self.rng:Int(i)
            set[i], set[j] = set[j], set[i]
        end
        self.bag = set
    end
    return table.remove(self.bag, 1)
end

function Game.Event(self, name)
    table.insert(self.events, name)
    -- nobody takes them (no window): keep the newest only
    if table.getn(self.events) > 100 then table.remove(self.events, 1) end
end

--- Events since the last call: 'move', 'rotate', 'lock', 'drop' (hard), 'hold', 'clear',
--- 'level', 'garbage', 'over', 'done'.
function Game.TakeEvents(self)
    local list = self.events
    self.events = {}
    return list
end

--- Rows of garbage to send since the last call.
function Game.TakeAttack(self)
    local n = self.attackOut
    self.attackOut = 0
    return n
end

--- True when piece k in rotation r fits with its box's left column x and top row y.
function Game.Fits(self, k, r, x, y)
    local cells = SHAPES[k][r + 1]
    local grid = self.grid
    for i = 1, 7, 2 do
        local cx = x + cells[i]
        local cy = y - cells[i + 1]
        if cx < 1 or cx > WIDTH or cy < 1 then return false end
        if cy <= ROWS and grid[cy][cx] ~= 0 then return false end
    end
    return true
end

function Game.Spawn(self, kind)
    local k = kind or table.remove(self.queue, 1)
    if not kind then table.insert(self.queue, self:Deal()) end
    local p = { k = k, r = 0, x = SPAWN_X[k], y = SHOWN }
    self.cur = p
    self.fall = 0
    self.lockTimer = 0
    self.resets = 0
    self.lastRotate = false
    self.lastKick = 0
    if not self:Fits(k, 0, p.x, p.y) then
        self:End('topout')
        return
    end
    -- it comes down one row at once when it can
    if self:Fits(k, 0, p.x, p.y - 1) then p.y = p.y - 1 end
    self.lowest = p.y
end

function Game.End(self, result)
    if self.over then return end
    self.over = true
    self.result = result
    self.held.left, self.held.right, self.held.down = false, false, false
    if result == 'topout' then self:Event('over') else self:Event('done') end
end

-- a successful move or rotation while landed gives the piece more time, 15 times at most
function Game.Moved(self)
    local p = self.cur
    if self:Fits(p.k, p.r, p.x, p.y - 1) then
        -- in the air
        return
    end
    if self.resets < LOCK_RESETS then
        self.resets = self.resets + 1
        self.lockTimer = 0
    end
end

--- Moves the piece one column (dx = -1 or 1). True when it moved.
function Game.Move(self, dx)
    local p = self.cur
    if self.over or not p then return false end
    if not self:Fits(p.k, p.r, p.x + dx, p.y) then return false end
    p.x = p.x + dx
    self.lastRotate = false
    self:Moved()
    self:Event('move')
    return true
end

--- Rotates the piece: 1 clockwise, -1 the other way. True when it turned.
function Game.Rotate(self, dir)
    local p = self.cur
    if self.over or not p then return false end
    if p.k == 2 then return false end
    local to = Mod4(p.r + dir)
    local kicks = KICKS[p.r * 4 + to]
    if p.k == 1 then kicks = KICKS_I[p.r * 4 + to] end
    for i = 1, 9, 2 do
        local nx, ny = p.x + kicks[i], p.y + kicks[i + 1]
        if self:Fits(p.k, to, nx, ny) then
            p.x, p.y, p.r = nx, ny, to
            self.lastRotate = true
            self.lastKick = (i + 1) / 2
            if p.y < self.lowest then
                self.lowest = p.y
                self.resets = 0
                self.lockTimer = 0
            end
            self:Moved()
            self:Event('rotate')
            return true
        end
    end
    return false
end

-- one row down; soft: by the soft drop key (a point a row)
function Game.StepDown(self, soft)
    local p = self.cur
    if not self:Fits(p.k, p.r, p.x, p.y - 1) then return false end
    p.y = p.y - 1
    self.lastRotate = false
    if soft then self.score = self.score + 1 end
    if p.y < self.lowest then
        self.lowest = p.y
        self.resets = 0
        self.lockTimer = 0
    end
    return true
end

--- The row the piece would land on (its box's top row).
function Game.GhostY(self)
    local p = self.cur
    if not p then return nil end
    local y = p.y
    while self:Fits(p.k, p.r, p.x, y - 1) do y = y - 1 end
    return y
end

function Game.HardDrop(self)
    local p = self.cur
    if self.over or not p then return end
    local rows = 0
    while self:Fits(p.k, p.r, p.x, p.y - 1) do
        p.y = p.y - 1
        rows = rows + 1
    end
    if rows > 0 then self.lastRotate = false end
    self.score = self.score + 2 * rows
    self:Event('drop')
    self:Lock()
end

--- Puts the piece in the hold slot (once per piece) and takes out the one there.
function Game.Hold(self)
    local p = self.cur
    if self.over or not p or self.holdUsed then return false end
    local out = self.hold
    self.hold = p.k
    self.holdUsed = true
    self:Event('hold')
    if out == 0 then self:Spawn() else self:Spawn(out) end
    return true
end

-- the T-spin of the piece that just landed: nil, 'mini' or 'full'
function Game.TSpin(self)
    local p = self.cur
    if p.k ~= T_PIECE or not self.lastRotate then return nil end
    local function Filled(cx, cy)
        local x, y = p.x + cx, p.y - cy
        if x < 1 or x > WIDTH or y < 1 then return true end
        return y <= ROWS and self.grid[y][x] ~= 0
    end
    local count = 0
    for i = 1, 7, 2 do
        if Filled(CORNERS[i], CORNERS[i + 1]) then count = count + 1 end
    end
    if count < 3 then return nil end
    local f = FRONT[p.r + 1]
    if (Filled(f[1], f[2]) and Filled(f[3], f[4])) or self.lastKick == 5 then return 'full' end
    return 'mini'
end

-- clears the full rows; self.cleared has the rows they were on (for the window's flash)
function Game.ClearLines(self)
    local grid = self.grid
    local n = 0
    local y = 1
    self.cleared = {}
    while y <= ROWS do
        local row = grid[y]
        local full = true
        for x = 1, WIDTH do
            if row[x] == 0 then
                full = false
                break
            end
        end
        if full then
            table.remove(grid, y)
            table.insert(grid, EmptyRow())
            n = n + 1
            table.insert(self.cleared, y + n - 1)
        else
            y = y + 1
        end
    end
    return n
end

function Game.Empty(self)
    for y = 1, ROWS do
        local row = self.grid[y]
        for x = 1, WIDTH do
            if row[x] ~= 0 then return false end
        end
    end
    return true
end

function Game.Lock(self)
    local p = self.cur
    if not p then return end
    local cells = SHAPES[p.k][p.r + 1]
    local above = true
    for i = 1, 7, 2 do
        local x, y = p.x + cells[i], p.y - cells[i + 1]
        if y <= ROWS then self.grid[y][x] = p.k end
        if y <= HEIGHT then above = false end
    end
    local tspin = self:TSpin()
    self.cur = nil
    self.pieces = self.pieces + 1
    self.holdUsed = false
    self.version = self.version + 1
    self:Event('lock')
    local n = self:ClearLines()
    self:Score(n, tspin)
    if n == 0 then self:RaiseGarbage() end
    if self.over then return end
    -- a piece that lands entirely above the field ends the game
    if above and n == 0 then
        self:End('topout')
        return
    end
    if self.mode == 'sprint' and self.lines >= SPRINT_LINES then
        self:End('done')
        return
    end
    if self.mode == 'marathon' and self.lines >= MARATHON_LINES then
        self:End('done')
        return
    end
    self:Spawn()
end

function Game.Score(self, n, tspin)
    local level = self.level
    local difficult = n == 4 or (tspin ~= nil and n > 0)
    local points, attack
    if tspin == 'full' then
        points, attack = POINTS_TSPIN[n + 1], ATTACK_TSPIN[n + 1]
    elseif tspin == 'mini' then
        points, attack = POINTS_MINI[n + 1] or 400, ATTACK_MINI[n + 1] or 1
    else
        points, attack = POINTS[n + 1], ATTACK[n + 1]
    end
    local b2b = false
    if n > 0 then
        if difficult and self.b2b then
            b2b = true
            points = floor(points * 1.5)
            attack = attack + 1
        end
        self.b2b = difficult
        self.combo = self.combo + 1
        points = points + 50 * self.combo
        attack = attack + (ATTACK_COMBO[self.combo + 1] or 5)
    else
        self.combo = -1
    end
    local perfect = n > 0 and self:Empty()
    if perfect then
        points = points + POINTS_CLEAR[n]
        attack = attack + ATTACK_CLEAR
    end
    self.score = self.score + points * level
    if n > 0 or tspin then
        self.clearId = self.clearId + 1
        self.lastClear = { id = self.clearId, lines = n, tspin = tspin, b2b = b2b, combo = self.combo,
                           perfect = perfect, attack = attack, at = self.time }
        self:Event('clear')
    end
    if n > 0 then
        self.lines = self.lines + n
        self:Attack(attack)
        if self.mode == 'marathon' or self.mode == 'endless' then
            local want = self.startLevel + floor(self.lines / 10)
            if want > MAX_LEVEL then want = MAX_LEVEL end
            if want > self.level then
                self.level = want
                self:Event('level')
            end
        end
    end
end

-- a clear's garbage: first it cancels what waits for me, the rest goes out
function Game.Attack(self, n)
    if self.mode ~= 'versus' or n <= 0 then return end
    while n > 0 and table.getn(self.incoming) > 0 do
        local first = self.incoming[1]
        if first.n <= n then
            n = n - first.n
            table.remove(self.incoming, 1)
        else
            first.n = first.n - n
            n = 0
        end
    end
    if n > 0 then
        self.attackOut = self.attackOut + n
        self.sent = self.sent + n
    end
end

--- n rows of garbage for me, with the gap in column `hole` (1 to 10).
function Game.AddGarbage(self, n, hole)
    if self.over then return end
    n = floor(tonumber(n) or 0)
    hole = floor(tonumber(hole) or 1)
    if n <= 0 then return end
    if hole < 1 or hole > WIDTH then hole = 1 end
    table.insert(self.incoming, { n = n, hole = hole, wait = GARBAGE_DELAY })
    self.received = self.received + n
    self:Event('incoming')
end

--- Garbage rows waiting for me.
function Game.Waiting(self)
    local n = 0
    for i = 1, table.getn(self.incoming) do n = n + self.incoming[i].n end
    return n
end

-- the garbage that is ready comes up under the stack
function Game.RaiseGarbage(self)
    local raised = 0
    while table.getn(self.incoming) > 0 and raised < GARBAGE_CAP do
        local g = self.incoming[1]
        if g.wait > 0 then break end
        local take = math.min(g.n, GARBAGE_CAP - raised)
        for i = 1, take do
            local top = self.grid[ROWS]
            for x = 1, WIDTH do
                if top[x] ~= 0 then
                    self:End('topout')
                    return
                end
            end
            table.remove(self.grid, ROWS)
            local row = {}
            for x = 1, WIDTH do
                if x == g.hole then row[x] = 0 else row[x] = GARBAGE end
            end
            table.insert(self.grid, 1, row)
        end
        raised = raised + take
        g.n = g.n - take
        if g.n <= 0 then table.remove(self.incoming, 1) end
    end
    if raised > 0 then self:Event('garbage') end
end

--- Key held down: 'left', 'right' or 'down'.
function Game.Press(self, key)
    if self.over or self.held[key] == nil or self.held[key] then return end
    self.held[key] = true
    if key == 'left' or key == 'right' then
        local dx = -1
        if key == 'right' then dx = 1 end
        self.dir = dx
        self.das = 0
        self.arr = 0
        self:Move(dx)
    end
end

function Game.Release(self, key)
    if self.held[key] == nil then return end
    self.held[key] = false
    if key == 'left' or key == 'right' then
        -- the other one still held takes over
        if self.held.left then
            self.dir = -1
        elseif self.held.right then
            self.dir = 1
        else
            self.dir = 0
        end
        self.das = 0
        self.arr = 0
    end
end

function Game.ReleaseAll(self)
    self.held.left, self.held.right, self.held.down = false, false, false
    self.dir = 0
end

function Game.Update(self, dt)
    if self.over then return end
    if dt > 0.25 then dt = 0.25 end
    self.time = self.time + dt
    for i = 1, table.getn(self.incoming) do
        local g = self.incoming[i]
        if g.wait > 0 then g.wait = g.wait - dt end
    end
    if self.mode == 'ultra' and self.time >= ULTRA_TIME then
        self:End('done')
        return
    end
    if self.mode == 'versus' and self.rise > 0 then
        local want = self.startLevel + floor(self.time / self.rise)
        if want > MAX_LEVEL then want = MAX_LEVEL end
        if want > self.level then
            self.level = want
            self:Event('level')
        end
    end
    if not self.cur then self:Spawn() end
    if self.over then return end
    -- left and right held
    if self.dir ~= 0 then
        self.das = self.das + dt
        if self.das >= DAS then
            self.arr = self.arr + dt
            local moves = 0
            while self.arr >= ARR and moves < WIDTH do
                self.arr = self.arr - ARR
                moves = moves + 1
                if not self:Move(self.dir) then
                    self.arr = 0
                    break
                end
            end
        end
    end
    -- falling
    local p = self.cur
    local speed = 1 / Gravity(self.level)
    local soft = self.held.down
    if soft then speed = math.max(speed * SOFT_SPEED, 20) end
    if self:Fits(p.k, p.r, p.x, p.y - 1) then
        self.fall = self.fall + dt * speed
        while self.fall >= 1 do
            if self:StepDown(soft) then
                self.fall = self.fall - 1
            else
                self.fall = 0
            end
        end
    else
        self.fall = 0
    end
    -- landed
    if not self:Fits(p.k, p.r, p.x, p.y - 1) then
        self.lockTimer = self.lockTimer + dt
        if self.lockTimer >= LOCK_DELAY then self:Lock() end
    end
end

--- The cells of the falling piece: { x1, y1, x2, y2, ... } (y = row), or nil.
function Game.PieceCells(self, y)
    local p = self.cur
    if not p then return nil end
    return Cells(p.k, p.r, p.x, y or p.y)
end

function Cells(k, r, x, y)
    local shape = SHAPES[k][r + 1]
    local out = {}
    for i = 1, 7, 2 do
        out[i] = x + shape[i]
        out[i + 1] = y - shape[i + 1]
    end
    return out
end

----------------------------------------------------------------------------
-- the field as text (versus: the others' fields)
----------------------------------------------------------------------------

--- The shown rows as text, bottom row first: '.' empty, the piece letters, 'G' garbage.
function BoardText(g)
    local parts = {}
    for y = 1, SHOWN do
        local row = g.grid[y]
        local line = {}
        for x = 1, WIDTH do
            local v = row[x]
            if v == 0 then line[x] = '.' else line[x] = CHARS[v] end
        end
        parts[y] = table.concat(line)
    end
    return table.concat(parts)
end

--- { [y] = { [x] = code } } from BoardText; nil when the text is not a field.
function ParseBoard(text)
    if type(text) ~= 'string' or string.len(text) ~= SHOWN * WIDTH then return nil end
    local grid = {}
    for y = 1, SHOWN do
        local row = {}
        for x = 1, WIDTH do
            local i = (y - 1) * WIDTH + x
            row[x] = CODE[string.sub(text, i, i)] or 0
        end
        grid[y] = row
    end
    return grid
end

--- The falling piece as text: 'k,r,x,y' (empty when there is none).
function PieceText(g)
    local p = g.cur
    if not p or g.over then return '' end
    return p.k .. ',' .. p.r .. ',' .. p.x .. ',' .. p.y
end

function ParsePiece(text)
    if type(text) ~= 'string' or text == '' then return nil end
    local f = {}
    for part in string.gfind(text, '[^,]+') do table.insert(f, tonumber(part)) end
    local k, r, x, y = f[1], f[2], f[3], f[4]
    if not (k and r and x and y) or not SHAPES[k] or not SHAPES[k][r + 1] then return nil end
    return { k = k, r = r, x = x, y = y }
end

----------------------------------------------------------------------------
-- the computer player
----------------------------------------------------------------------------

BOT_NAMES = { 'Quadra', 'Tess', 'Brick', 'Stacker', 'Columbo', 'Slab', 'Gravel', 'Tumble', 'Lattice' }

-- think: before the first move of a piece; step: between moves; noise: how much its choice
-- wanders; attack: how much it likes clears that send garbage; hold: uses the hold slot
BOTS = {
    easy   = { think = 0.8, step = 0.2, noise = 2.0, attack = 0, hold = false },
    normal = { think = 0.4, step = 0.09, noise = 0.35, attack = 0.25, hold = false },
    hard   = { think = 0.15, step = 0.04, noise = 0, attack = 0.6, hold = true },
}

local function CopyGrid(grid)
    local out = {}
    for y = 1, ROWS do
        local row, src = {}, grid[y]
        for x = 1, WIDTH do row[x] = src[x] end
        out[y] = row
    end
    return out
end

-- how good a field is after placing piece k at (r, x): higher is better
local function Rate(grid, k, r, x, y, style, rand)
    local g = CopyGrid(grid)
    local shape = SHAPES[k][r + 1]
    for i = 1, 7, 2 do
        local cx, cy = x + shape[i], y - shape[i + 1]
        if cy > ROWS then return -1000 end
        g[cy][cx] = 1
    end
    -- full rows go
    local lines = 0
    local cy = 1
    while cy <= ROWS do
        local full = true
        for cx = 1, WIDTH do
            if g[cy][cx] == 0 then
                full = false
                break
            end
        end
        if full then
            table.remove(g, cy)
            table.insert(g, EmptyRow())
            lines = lines + 1
        else
            cy = cy + 1
        end
    end
    local heights = {}
    local holes, total, tallest = 0, 0, 0
    for cx = 1, WIDTH do
        local h = 0
        for cy2 = ROWS, 1, -1 do
            if g[cy2][cx] ~= 0 then
                h = cy2
                break
            end
        end
        heights[cx] = h
        total = total + h
        if h > tallest then tallest = h end
        for cy2 = 1, h - 1 do
            if g[cy2][cx] == 0 then holes = holes + 1 end
        end
    end
    local bumps = 0
    for cx = 1, WIDTH - 1 do bumps = bumps + math.abs(heights[cx] - heights[cx + 1]) end
    local value = -0.51 * total + 0.76 * lines - 0.36 * holes - 0.18 * bumps
    if tallest < 12 then value = value + style.attack * ATTACK[lines + 1] end
    if tallest > 16 then value = value - (tallest - 16) * 2 end
    if style.noise > 0 then value = value + style.noise * (rand() - 0.5) end
    return value
end

-- the best place for piece k: rotation, column, value
local function BestFor(game, k, style, rand)
    local best = nil
    local rots = 4
    if k == 2 then rots = 1 end
    for r = 0, rots - 1 do
        for x = -2, WIDTH do
            local y = SHOWN
            if game:Fits(k, r, x, y) then
                while game:Fits(k, r, x, y - 1) do y = y - 1 end
                local v = Rate(game.grid, k, r, x, y, style, rand)
                if not best or v > best.value then best = { r = r, x = x, value = v } end
            end
        end
    end
    return best
end

Bot = {}
Bot.__index = Bot

--- A computer player for `game`. level: a key of BOTS. rand(): 0 to below 1.
function NewBot(game, level, rand)
    return setmetatable({ game = game, style = BOTS[level] or BOTS.normal, rand = rand or math.random,
                          plan = nil, planFor = nil, wait = 0 }, Bot)
end

function Bot.Plan(self)
    local g = self.game
    local p = g.cur
    local style = self.style
    local plan = BestFor(g, p.k, style, self.rand)
    if style.hold and not g.holdUsed then
        local other = g.hold
        if other == 0 then other = g.queue[1] end
        if other and other ~= p.k then
            local alt = BestFor(g, other, style, self.rand)
            if alt and (not plan or alt.value > plan.value + 0.3) then
                plan = { hold = true }
            end
        end
    end
    self.plan = plan
    self.planFor = p
    self.wait = style.think
end

function Bot.Update(self, dt)
    local g = self.game
    if g.over then return end
    if not g.cur then return end
    if self.planFor ~= g.cur then self:Plan() end
    self.wait = self.wait - dt
    if self.wait > 0 then return end
    self.wait = self.style.step
    local plan = self.plan
    local p = g.cur
    if not plan then
        g:HardDrop()
        return
    end
    if plan.hold then
        if not g:Hold() then g:HardDrop() end
        return
    end
    local ok = true
    if p.r ~= plan.r then
        if Mod4(plan.r - p.r) == 3 then ok = g:Rotate(-1) else ok = g:Rotate(1) end
    elseif p.x < plan.x then
        ok = g:Move(1)
    elseif p.x > plan.x then
        ok = g:Move(-1)
    else
        g:HardDrop()
        return
    end
    if not ok then g:HardDrop() end
end
