-- Nuggets custom lobby: Battleship, the rules (no UI, no network).
--
-- A 10 x 10 sea and five ships: Carrier (5), Battleship (4), Cruiser (3), Submarine (3) and
-- Destroyer (2). Ships lie across or down and may not overlap. The players take turns to fire
-- one shot; the one hit says "hit", "miss" or which ship sank. The first to sink the whole
-- enemy fleet wins.
--
-- A fleet is a list of { k = ship (index in FLEET), x, y (its first cell), across = true or
-- false }. Cells are x = 1..10 from the left, y = 1..10 from the top; i = (y - 1) * 10 + x.

local floor = math.floor

SIZE = 10
FLEET = {
    { key = 'carrier',    name = 'Carrier',    len = 5 },
    { key = 'battleship', name = 'Battleship', len = 4 },
    { key = 'cruiser',    name = 'Cruiser',    len = 3 },
    { key = 'submarine',  name = 'Submarine',  len = 3 },
    { key = 'destroyer',  name = 'Destroyer',  len = 2 },
}
COLUMNS = 'ABCDEFGHIJ'

function Index(x, y) return (y - 1) * SIZE + x end
function XY(i) return i - floor((i - 1) / SIZE) * SIZE, floor((i - 1) / SIZE) + 1 end

--- "C7": column letter and row number
function CellName(x, y) return string.sub(COLUMNS, x, x) .. y end

--- The cells of a ship as a list of indices.
function Cells(ship)
    local list = {}
    local len = FLEET[ship.k].len
    for n = 0, len - 1 do
        local x, y = ship.x, ship.y
        if ship.across then x = x + n else y = y + n end
        table.insert(list, Index(x, y))
    end
    return list
end

--- True when `ship` fits on the sea and does not overlap the other ships of `fleet`.
function Fits(fleet, ship)
    local len = FLEET[ship.k].len
    local x2, y2 = ship.x, ship.y
    if ship.across then x2 = x2 + len - 1 else y2 = y2 + len - 1 end
    if ship.x < 1 or ship.y < 1 or x2 > SIZE or y2 > SIZE then return false end
    local used = {}
    for i = 1, table.getn(fleet) do
        local other = fleet[i]
        if other.k ~= ship.k then
            local cells = Cells(other)
            for c = 1, table.getn(cells) do used[cells[c]] = true end
        end
    end
    local mine = Cells(ship)
    for c = 1, table.getn(mine) do
        if used[mine[c]] then return false end
    end
    return true
end

--- The ship of `fleet` on cell i, or nil.
function ShipAt(fleet, i)
    for s = 1, table.getn(fleet) do
        local cells = Cells(fleet[s])
        for c = 1, table.getn(cells) do
            if cells[c] == i then return fleet[s] end
        end
    end
    return nil
end

--- A complete fleet at random. rand() -> 0..1
function RandomFleet(rand)
    for attempt = 1, 100 do
        local fleet = {}
        local ok = true
        for k = 1, table.getn(FLEET) do
            local placed = false
            for try = 1, 200 do
                local ship = { k = k, across = rand() < 0.5, x = floor(rand() * SIZE) + 1, y = floor(rand() * SIZE) + 1 }
                if Fits(fleet, ship) then
                    table.insert(fleet, ship)
                    placed = true
                    break
                end
            end
            if not placed then
                ok = false
                break
            end
        end
        if ok then return fleet end
    end
    return nil
end

--- True when every ship of FLEET is placed exactly once and they all fit.
function Complete(fleet)
    if type(fleet) ~= 'table' or table.getn(fleet) ~= table.getn(FLEET) then return false end
    local seen = {}
    for i = 1, table.getn(fleet) do
        local s = fleet[i]
        if type(s) ~= 'table' or not FLEET[s.k] or seen[s.k] then return false end
        seen[s.k] = true
        if not Fits(fleet, s) then return false end
    end
    return true
end

--- Fleet as text ('k,x,y,a;...') and back.
function FleetText(fleet)
    local parts = {}
    for i = 1, table.getn(fleet) do
        local s = fleet[i]
        local a = 0
        if s.across then a = 1 end
        table.insert(parts, s.k .. ',' .. s.x .. ',' .. s.y .. ',' .. a)
    end
    return table.concat(parts, ';')
end

function ParseFleet(text)
    if type(text) ~= 'string' then return nil end
    local fleet = {}
    local start = 1
    while start <= string.len(text) do
        local e = string.find(text, ';', start, true) or (string.len(text) + 1)
        local part = string.sub(text, start, e - 1)
        local _, _, k, x, y, a = string.find(part, '^(%d+),(%d+),(%d+),(%d)$')
        if not k then return nil end
        table.insert(fleet, { k = tonumber(k), x = tonumber(x), y = tonumber(y), across = a == '1' })
        start = e + 1
    end
    if not Complete(fleet) then return nil end
    return fleet
end

----------------------------------------------------------------------------
-- a sea under fire: my fleet and the shots at it
----------------------------------------------------------------------------

--- The answer to a shot at cell i of `fleet` with `hits` (i -> true, the earlier hits; the
--- table is updated): hit (bool), the ship sunk (index in FLEET, or 0) and whether that was
--- the last one.
function Answer(fleet, hits, i)
    local ship = ShipAt(fleet, i)
    if not ship then return false, 0, false end
    hits[i] = true
    local cells = Cells(ship)
    local sunk = true
    for c = 1, table.getn(cells) do
        if not hits[cells[c]] then sunk = false end
    end
    if not sunk then return true, 0, false end
    for s = 1, table.getn(fleet) do
        local all = true
        local cs = Cells(fleet[s])
        for c = 1, table.getn(cs) do
            if not hits[cs[c]] then all = false end
        end
        if not all then return true, ship.k, false end
    end
    return true, ship.k, true
end

----------------------------------------------------------------------------
-- the computer: hunts on a checkerboard, then works along a hit ship
----------------------------------------------------------------------------

--- A new opponent. rand() -> 0..1
function NewBot(rand)
    return { rand = rand, shot = {}, hits = {}, open = {} }
end

-- cells around i not shot yet
local function Around(bot, i)
    local x, y = XY(i)
    local list = {}
    local steps = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
    for k = 1, 4 do
        local nx, ny = x + steps[k][1], y + steps[k][2]
        if nx >= 1 and ny >= 1 and nx <= SIZE and ny <= SIZE then
            local j = Index(nx, ny)
            if not bot.shot[j] then table.insert(list, j) end
        end
    end
    return list
end

--- The cell the computer fires at next.
function BotNext(bot)
    -- a hit ship not sunk yet: along its line first
    local open = {}
    for i, _ in bot.open do table.insert(open, i) end
    table.sort(open)
    if table.getn(open) >= 2 then
        local ax, ay = XY(open[1])
        local bx, by = XY(open[2])
        local candidates = {}
        if ay == by then
            local minx, maxx = SIZE, 1
            for k = 1, table.getn(open) do
                local x, y = XY(open[k])
                if y == ay then
                    if x < minx then minx = x end
                    if x > maxx then maxx = x end
                end
            end
            if minx > 1 and not bot.shot[Index(minx - 1, ay)] then table.insert(candidates, Index(minx - 1, ay)) end
            if maxx < SIZE and not bot.shot[Index(maxx + 1, ay)] then table.insert(candidates, Index(maxx + 1, ay)) end
        elseif ax == bx then
            local miny, maxy = SIZE, 1
            for k = 1, table.getn(open) do
                local x, y = XY(open[k])
                if x == ax then
                    if y < miny then miny = y end
                    if y > maxy then maxy = y end
                end
            end
            if miny > 1 and not bot.shot[Index(ax, miny - 1)] then table.insert(candidates, Index(ax, miny - 1)) end
            if maxy < SIZE and not bot.shot[Index(ax, maxy + 1)] then table.insert(candidates, Index(ax, maxy + 1)) end
        end
        if table.getn(candidates) > 0 then return candidates[floor(bot.rand() * table.getn(candidates)) + 1] end
    end
    for k = 1, table.getn(open) do
        local near = Around(bot, open[k])
        if table.getn(near) > 0 then return near[floor(bot.rand() * table.getn(near)) + 1] end
    end
    -- hunting: the checkerboard first (every ship covers one of its cells), now and then a
    -- cell off it, so it is not too sharp
    local list, rest = {}, {}
    for i = 1, SIZE * SIZE do
        if not bot.shot[i] then
            local x, y = XY(i)
            if (x + y) - floor((x + y) / 2) * 2 == 0 then table.insert(list, i) else table.insert(rest, i) end
        end
    end
    if table.getn(list) == 0 or (table.getn(rest) > 0 and bot.rand() < 0.15) then list = rest end
    return list[floor(bot.rand() * table.getn(list)) + 1]
end

--- What the shot at i did: hit, and the cells of the ship it sank (or nil).
function BotLearn(bot, i, hit, sunkCells)
    bot.shot[i] = true
    if hit then
        bot.hits[i] = true
        bot.open[i] = true
    end
    if sunkCells then
        for k = 1, table.getn(sunkCells) do bot.open[sunkCells[k]] = nil end
    end
end
