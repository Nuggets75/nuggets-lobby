-- Nuggets Lobby has no lobby options of its own; the lobby reads AIOpts from this file.
AIOpts = {}

--------------------------------------------------------------------------------------------------
-- How this UI mod gets into the lobby.
--
-- UI mods' hooks only load with a game, never in the lobby. But while lobby.lua loads, the lobby
-- imports this file from every installed mod (ImportModAIOptions), ticked or not. The code below
-- puts a catcher metatable on the lobby's module environment, so the lobby functions this mod
-- needs are handed to lobby/lobby.lua (in this mod) as lobby.lua defines them; it returns the
-- function to use instead. Every assignment is passed on unchanged otherwise, also to the catchers
-- of other mods doing the same (the lobby faction picker).
--
-- The code runs whether or not the mod is ticked: lobby/lobby.lua checks the mod manager each
-- time it does something, so ticking or unticking the mod switches it on and off, also inside
-- the lobby. Installed copies register in _G.NuggetsLobbyMod; the newest copy's code runs.
-- Anything going wrong leaves the lobby as FAF made it.
--------------------------------------------------------------------------------------------------
do
    local VERSION = 0
    local TAG = '[NuggetsLobby] '

    -- engine functions are of type 'cfunction' in FA, not 'function'
    local function Callable(f)
        local t = type(f)
        return t == 'function' or t == 'cfunction'
    end

    local ok, err = pcall(function()
        local modules = rawget(_G, '__modules')
        local lobby = modules and rawget(modules, '/lua/ui/lobby/lobby.lua')
        if type(lobby) ~= 'table' or type(rawget(_G, 'debug')) ~= 'table' then return end

        -- which installed mod this copy of the file belongs to
        local me = string.lower(__moduleinfo.name)
        local myMod = nil
        for _, mod in import('/lua/mods.lua').AllMods() do
            if type(mod) == 'table' and type(mod.location) == 'string' and mod.uid
                and string.lower(mod.location .. '/lua/AI/LobbyOptions/lobbyoptions.lua') == me then
                myMod = mod
            end
        end
        if not myMod then return end

        local R = rawget(_G, 'NuggetsLobbyMod')
        if type(R) ~= 'table' then
            R = { copies = {} }
            rawset(_G, 'NuggetsLobbyMod', R)
        end
        R.copies[myMod.uid] = { uid = myMod.uid, location = string.lower(myMod.location), version = VERSION }

        -- the first copy catches, once per load of lobby.lua, and only while it loads
        if R.lobby == lobby or rawget(lobby, 'CreateUI') ~= nil then return end
        R.lobby = lobby
        R.code = nil

        -- the newest copy's lobby code; every installed copy has registered by the time lobby.lua
        -- defines its first function after ImportModAIOptions
        local function LoadCode()
            local best = nil
            for _, copy in R.copies do
                if best == nil or copy.version > best.version then best = copy end
            end
            local code = import(best.location .. '/lobby/lobby.lua')
            code.Setup(R, lobby)
            return code
        end

        local prevMt = getmetatable(lobby)
        local prevNewIndex = prevMt and prevMt.__newindex
        local catcher = { __index = (prevMt and prevMt.__index) or _G }

        -- returns the value to store for lobby[k]
        local function Caught(t, k, v)
            if R.code == nil then
                local okLoad, res = pcall(LoadCode)
                if okLoad and type(res) == 'table' then
                    R.code = res
                else
                    R.code = false
                    WARN(TAG .. 'not loaded, the lobby stays as it is: ' .. tostring(res))
                end
            end
            local code = R.code
            if code and Callable(v) and code.Wants[k] then
                local replacement = code.Catch(k, v)
                if Callable(replacement) then v = replacement end
            end
            if (not code or code.Done()) and getmetatable(t) == catcher then
                setmetatable(t, prevMt)
            end
            return v
        end

        catcher.__newindex = function(t, k, v)
            local okC, res = pcall(Caught, t, k, v)
            if okC then
                v = res
            else
                WARN(TAG .. tostring(res))
            end
            if Callable(prevNewIndex) then
                prevNewIndex(t, k, v)
            else
                rawset(t, k, v)
            end
        end
        setmetatable(lobby, catcher)
    end)
    if not ok then WARN(TAG .. tostring(err)) end
end
