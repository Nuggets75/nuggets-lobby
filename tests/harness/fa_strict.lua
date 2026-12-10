-- What FA's Lua (a Lua 5.0 fork, see FAForever/faf-re src/lua) does differently from stock
-- Lua 5.1, so the tests run the games the way the game does:
--  * table.concat takes strings only: lua_isstring is true for strings alone in the fork, so a
--    number in the list is "table contains non-strings".
--  * a list's length (table.getn, and everything built on it: insert, remove, concat, sort,
--    unpack) is Lua 5.0's luaL_getn: a numeric field `n` first, then the size table.insert /
--    table.remove / table.setn last recorded, and only then a count from 1 to the first nil.
--    So after an insert, t[k] = v past the end is not counted, and t[last] = nil does not
--    shorten the list.
if not FA_STRICT_DONE then
    FA_STRICT_DONE = true
    local floor = math.floor
    local rawget, rawset, type, tonumber = rawget, rawset, type, tonumber
    local sizes = setmetatable({}, { __mode = 'k' })

    local function Int(v) -- static_cast<int>: towards zero
        if v >= 0 then return floor(v) end
        return -floor(-v)
    end

    local function GetN(t)
        local n = tonumber(rawget(t, 'n'))
        if n ~= nil and Int(n) >= 0 then return Int(n) end
        local s = sizes[t]
        if s ~= nil and s >= 0 then return s end
        local k = 1
        while rawget(t, k) ~= nil do k = k + 1 end
        return k - 1
    end

    local function SetN(t, n)
        local cur = tonumber(rawget(t, 'n'))
        if cur ~= nil and Int(cur) >= 0 then
            rawset(t, 'n', n)
        else
            sizes[t] = n
        end
    end

    local function CheckTable(t, fn)
        if type(t) ~= 'table' then error('bad argument #1 to `' .. fn .. '\' (table expected, got ' .. type(t) .. ')', 3) end
    end

    table.getn = function(t)
        CheckTable(t, 'getn')
        return GetN(t)
    end
    table.setn = function(t, n)
        CheckTable(t, 'setn')
        SetN(t, Int(n))
    end
    table.insert = function(t, ...)
        CheckTable(t, 'insert')
        local count = GetN(t)
        local newCount = count + 1
        local position, value
        if select('#', ...) == 1 then
            position = count + 1
            value = ...
        else
            position, value = ...
            position = Int(position)
            if position > newCount then newCount = position end
        end
        SetN(t, newCount)
        for slot = newCount - 1, position, -1 do
            rawset(t, slot + 1, rawget(t, slot))
        end
        rawset(t, position, value)
    end
    table.remove = function(t, pos)
        CheckTable(t, 'remove')
        local count = GetN(t)
        local position = count
        if pos ~= nil then position = Int(pos) end
        if count <= 0 then return end
        SetN(t, count - 1)
        local removed = rawget(t, position)
        for slot = position, count - 1 do
            rawset(t, slot, rawget(t, slot + 1))
        end
        rawset(t, count, nil)
        return removed
    end
    local stockConcat = table.concat
    table.concat = function(t, sep, i, j)
        CheckTable(t, 'concat')
        i = Int(i or 1)
        if j == nil or j == 0 then j = GetN(t) else j = Int(j) end
        for k = i, j do
            if type(rawget(t, k)) ~= 'string' then
                error('bad argument #1 to `concat\' (table contains non-strings: ' .. type(rawget(t, k)) .. ' at ' .. k .. ')', 2)
            end
        end
        return stockConcat(t, sep or '', i, j)
    end
    local stockSort = table.sort
    table.sort = function(t, cmp)
        CheckTable(t, 'sort')
        -- the fork sorts 1..getn; stock 5.1 sorts 1..#t: sort a copy of the counted part
        local n = GetN(t)
        local copy = {}
        for k = 1, n do copy[k] = rawget(t, k) end
        stockSort(copy, cmp)
        for k = 1, n do rawset(t, k, copy[k]) end
    end
    unpack = function(t)
        CheckTable(t, 'unpack')
        local n = GetN(t)
        local function Rest(k)
            if k > n then return end
            return rawget(t, k), Rest(k + 1)
        end
        return Rest(1)
    end
end

-- FA's lua_Number is a 32-bit float. With FA_F32 set, the game files are rewritten (lint/f32.py)
-- so every arithmetic result and literal goes through __F32: rounded to the nearest float
-- (24-bit mantissa, ties to even), as the game computes it.
do
    local frexp, ldexp, floor = math.frexp, math.ldexp, math.floor
    function __F32(x)
        if type(x) ~= 'number' or x ~= x or x == 0 or x == 1 / 0 or x == -1 / 0 then return x end
        local m, e = frexp(x)
        local s = m * 16777216
        local r = floor(s + 0.5)
        if r - s == 0.5 and r - floor(r / 2) * 2 == 1 then r = r - 1 end
        return ldexp(r, e - 24)
    end
end
