-- Nuggets custom lobby: a random number generator that stays exact in FA's Lua.
--
-- FA's Lua numbers are 32-bit floats (the engine builds Lua with a 4-byte lua_Number), exact
-- only up to 2^24. The usual Park-Miller generator multiplies up to 2^45 and falls apart
-- there: in Blast Arena nearly every crate held the same item. This is Wichmann and Hill's
-- generator (1982): three small generators whose products stay below 2^24, so the game and
-- stock Lua (the tests) compute exactly the same states.

local floor = math.floor

-- seeds and stirred-in numbers are brought below 2^22, so every sum and product below stays
-- exact and floor(x / m) is never off by one
local LIMIT = 4194304

local function Mod(x, m) return x - floor(x / m) * m end

local function Small(x)
    x = floor(math.abs(tonumber(x) or 0))
    while x >= LIMIT do x = floor(x / 7) end
    return x
end

local Gen = {}
Gen.__index = Gen

--- The next number, from 0 to below 1.
function Gen.Next(self)
    self.a = Mod(171 * self.a, 30269)
    self.b = Mod(172 * self.b, 30307)
    self.c = Mod(170 * self.c, 30323)
    local u = self.a / 30269 + self.b / 30307 + self.c / 30323
    return u - floor(u)
end

--- A whole number from 1 to n.
function Gen.Int(self, n)
    local v = floor(self:Next() * n) + 1
    if v > n then v = n end
    return v
end

--- Stirs a number (a seed, a time, a hash) into the generator. Each state stays 1 to m - 1.
function Gen.Mix(self, x)
    x = Small(x)
    self.a = Mod(self.a + x, 30268) + 1
    self.b = Mod(self.b + x + floor(x / 30268), 30306) + 1
    self.c = Mod(self.c + x + floor(x / 30306) * 13, 30322) + 1
    self:Next()
    self:Next()
    self:Next()
end

--- A new generator from a seed (any number).
function New(seed)
    local g = setmetatable({ a = 1, b = 1, c = 1 }, Gen)
    g:Mix(seed)
    return g
end

--- A number for a text (a name), below 65521, for Mix.
function Hash(text)
    local h = 0
    text = tostring(text)
    for i = 1, string.len(text) do
        h = Mod(h * 31 + string.byte(text, i), 65521)
    end
    return h
end
