dofile(FA_HARNESS .. '/t_gamesui.lua')
math.randomseed(5)
A = GamePlayer('Alice')
B = GamePlayer('Bob')
Cc = GamePlayer('Carol')
function FindUp(fn, name, depth)
    depth = depth or 0
    if depth > 4 or type(fn) ~= 'function' then return nil end
    local i = 1
    while true do
        local n, v = debug.getupvalue(fn, i)
        if n == nil then return nil end
        if n == name and v ~= nil then return v end
        local d = FindUp(v, name, depth + 1)
        if d ~= nil then return d end
        i = i + 1
    end
end
function ModLocal(mod, name)
    for k, v in pairs(mod) do
        if type(v) == 'function' then
            local r = FindUp(v, name)
            if r ~= nil then return r end
        end
    end
end
function Hub(P) return P.G.import('/nuggetslobby/hub.lua') end
function HubState(P) return ModLocal(Hub(P), 'hub') end
function Center(c) return math.floor(c.Left() + (c.Right() - c.Left()) / 2), math.floor(c.Top() + (c.Bottom() - c.Top()) / 2) end
function ClickCtrl(P, c) local x, y = Center(c) return Click(P, x, y) end
