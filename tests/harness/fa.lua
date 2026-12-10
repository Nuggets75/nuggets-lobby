-- FAF front-end Lua states in stock Lua 5.1, for offline tests. Several can run side by side
-- in one process (one per player in a lobby), on one clock.
--
-- Files come from mirrors made by mirror.py (lowercase paths, FA dialect converted by
-- fa2lua.py, line numbers kept). Each state's _G is strict exactly as FA's
-- /lua/system/config.lua makes it (that file itself is run in it). Engine functions are
-- stand-ins defined here; anything else missing raises "access to nonexistent global
-- variable", as in the game.
--
--   local G = FA_NewClient('Alice', { { '/', '/tmp/vfs-rel' }, { '/mods/', '/tmp/mods-a' } })
--   G.import('/lua/ui/lobby/lobby.lua')
--   FA_RUN(5)     -- run every state's threads for 5 seconds of clock

-- iterate tables like FA's generic for (fa2lua turns `for k, v in t do` into this); a table
-- whose metatable has __fa_order iterates in that order (to test load orders)
function __ITER(a, b, c)
    if type(a) == 'table' then
        local mt = getmetatable(a)
        local order = mt and rawget(mt, '__fa_order')
        if order then
            local i = 0
            return function()
                i = i + 1
                local k = order[i]
                if k == nil then return nil end
                return k, a[k]
            end, a, nil
        end
        return next, a, nil
    end
    return a, b, c
end

-- a permissive stand-in: any field, any call, returns more stand-ins
function FA_STUB(name)
    local stub = {}
    setmetatable(stub, {
        __index = function(t, k)
            local v = FA_STUB(name .. '.' .. tostring(k))
            rawset(t, k, v)
            return v
        end,
        __call = function() return nil end,
    })
    return stub
end

dofile('/tmp/claude-0/-home-claude/8129d6c3-ac8d-54d3-8a1e-00d9c58c2a34/scratchpad/harness/fa_strict.lua')
-- threads on a manual clock, shared by every state
FA_CLOCK = 0
local threads = {}
FA_THREAD_ERRORS = {}
function CurrentTime() return FA_CLOCK end
function GetSystemTimeSeconds() return FA_CLOCK end
-- Engine threads (ForkThread) are made with the stock create; a coroutine the game makes with
-- coroutine.create is recorded: in FA it has no engine state, and any engine function called
-- inside it crashes the game (faf-re src/lua/LuaObjectBaseLib.inl BindCoroutineState: "The binary
-- leaves stateUserData null on a coroutine, so an engine function called inside one crashes on
-- that null"). FA_GuardEngine makes every engine stand-in fail loudly there instead.
local RAWCREATE = coroutine.create
FA_USER_CO = setmetatable({}, { __mode = 'k' })
FA_ENGINE_IN_COROUTINE = {}
function ForkThread(fn, a, b, c, d)
    local co = RAWCREATE(function() fn(a, b, c, d) end)
    local th = { co = co, wake = FA_CLOCK }
    table.insert(threads, th)
    return th
end
function KillThread(th) if th then th.dead = true end end
function WaitSeconds(s) coroutine.yield(FA_CLOCK + (s or 0)) end
function WaitFrames(n) coroutine.yield(FA_CLOCK + (n or 1) * 0.01) end
function FA_RUN(seconds, step)
    step = step or 0.05
    local stop = FA_CLOCK + seconds
    repeat
        local i = 1
        while i <= table.getn(threads) do
            local th = threads[i]
            if not th.dead and coroutine.status(th.co) ~= 'dead' and th.wake <= FA_CLOCK then
                local ok, wake = coroutine.resume(th.co)
                if not ok then
                    th.dead = true
                    table.insert(FA_THREAD_ERRORS, tostring(wake))
                    print('THREAD ERROR: ' .. tostring(wake))
                else
                    th.wake = wake or FA_CLOCK
                end
            end
            if th.dead or coroutine.status(th.co) == 'dead' then
                table.remove(threads, i)
            else
                i = i + 1
            end
        end
        FA_CLOCK = FA_CLOCK + step
    until FA_CLOCK >= stop
end

-- engine functions that are the same for every state
function HasCommandLineArg(name) return false end
function GetCommandLineArg(name, n) return false end
function IsDestroyed(x)
    if x == nil then return true end
    if type(x) == 'table' and rawget(x, '_destroyed') then return true end
    return false
end
function GetCurrentUIState() return 'frontend' end
function SessionIsActive() return false end
function GetVersion() return '1.5.3' end
function GetGameSpeed() return 0 end
-- sounds played (Sound tables), for the tests; a handle per sound
FA_SOUNDS = {}
function PlaySound(s)
  if type(s) == 'table' then table.insert(FA_SOUNDS, s) end
  if table.getn(FA_SOUNDS) > 5000 then table.remove(FA_SOUNDS, 1) end
  return { sound = s }
end
function StopSound(h, immediate) if type(h) == 'table' then h.stopped = true end end
function Sound(t) return t end
local vecmt = {}
function Vector(x, y, z) return setmetatable({ x, y, z }, vecmt) end
function Vector2(x, y) return setmetatable({ x, y }, vecmt) end
debug.trackallocations = function() end
-- Lua 5.1's incremental collector has no write barrier on an upvalue set by debug.setupvalue (it
-- marks the closure, not the shared upvalue): a fresh table stored in an upvalue that was marked
-- already can be freed while in use, and the test crashes at random. FAF's engine has the same
-- collector (faf-re LuaIncrementalGc, lua_setupvalue as in Lua 5.1.5), so the tests keep this
-- behaviour: the mod keeps every value it sets in a table of its own (lobby.lua SetUp).
-- FA_KEEP_SETUPVALUES = true keeps the last values here instead (to tell other crashes apart).
if rawget(_G, "FA_KEEP_SETUPVALUES") and not FA_SETUPVALUE_SAFE then
    FA_SETUPVALUE_SAFE = true
    local set = debug.setupvalue
    local keep, at = {}, 0
    debug.setupvalue = function(fn, i, v)
        at = at + 1
        if at > 4096 then at = 1 end
        keep[at] = v
        return set(fn, i, v)
    end
end
function EntityCategoryContains() return false end
local frame = FA_STUB('frame')
function GetFrame(i) return frame end
function FileCollapsePath(path)
    local parts = {}
    for part in string.gfind(path, '[^/]+') do
        if part == '..' then table.remove(parts)
        elseif part ~= '.' then table.insert(parts, part) end
    end
    return '/' .. table.concat(parts, '/')
end
function Basename(path, strip)
    local name = string.gsub(path, '^.*/', '')
    if strip then name = string.gsub(name, '%.[^%.]*$', '') end
    return name
end
function Dirname(path) return (string.gsub(path, '/[^/]*$', '')) end
function LOC(s)
    if type(s) ~= 'string' then return s end
    return (string.gsub(s, '^<LOC [^>]*>', ''))
end
function LOCF(s, a, b, c) return string.format(LOC(s), a, b, c) end
function SavePreferences() end

-- more engine functions, found missing while loading the lobby (all return nil)
dofile((rawget(_G, 'FA_HARNESS') or '.') .. '/engine_auto.lua')

-- LuaPlus gives nil, booleans, numbers and threads metatables; config.lua extends them
debug.setmetatable(nil, {})
debug.setmetatable(false, {})
debug.setmetatable(0, {})
debug.setmetatable(coroutine.create(function() end), {})
coroutine.create = function(fn)
    local co = RAWCREATE(fn)
    FA_USER_CO[co] = true
    return co
end

local HARNESS_G = _G
local WRAPPED = setmetatable({}, { __mode = 'k' })
local GUARDS = setmetatable({}, { __mode = 'k' })
function FA_GuardFunction(name, fn)
    if GUARDS[fn] then return fn end
    local w = WRAPPED[fn]
    if w then return w end
    w = function(...)
        if FA_USER_CO[coroutine.running()] then
            local msg = 'engine function ' .. tostring(name) .. ' called inside a coroutine made with coroutine.create (crashes FA)'
            table.insert(FA_ENGINE_IN_COROUTINE, msg)
            table.insert(FA_THREAD_ERRORS, msg)
            error(msg, 2)
        end
        return fn(...)
    end
    WRAPPED[fn] = w
    GUARDS[w] = true
    return w
end
-- every engine stand-in among the globals of G: a Lua function written here in the harness
-- (FA's own Lua runs in G or a module, the standard library is C)
function FA_GuardEngine(G)
    for k, v in pairs(G) do
        if type(v) == 'function' and type(k) == 'string' and not GUARDS[v]
            and string.sub(k, 1, 3) ~= 'FA_' and string.sub(k, 1, 2) ~= '__' then
            local info = debug.getinfo(v, 'S')
            if info.what == 'Lua' and getfenv(v) == HARNESS_G then
                rawset(G, k, FA_GuardFunction(k, v))
            end
        end
    end
end

-- everything above, copied into each state
local BASE = {}
for k, v in pairs(_G) do BASE[k] = v end

local function MakeDisk(mounts)
    local list = {}
    for i = 1, table.getn(mounts) do list[i] = mounts[i] end
    table.sort(list, function(a, b) return string.len(a[1]) > string.len(b[1]) end)
    local function Disk(path)
        path = string.lower(path)
        for i = 1, table.getn(list) do
            local prefix, dir = list[i][1], list[i][2]
            if string.sub(path, 1, string.len(prefix)) == prefix then
                local p = dir .. '/' .. string.sub(path, string.len(prefix) + 1)
                local f = io.open(p, 'rb')
                if f then f:close() return p end
            end
        end
        return nil
    end
    -- every file under `dir` whose name ends like the glob `pattern` ('*x.lua')
    local function Find(dir, pattern)
        dir = string.lower(dir)
        local suffix = string.lower((string.gsub(pattern, '^%*', '')))
        local found, seen = {}, {}
        for i = 1, table.getn(list) do
            local prefix, root = list[i][1], list[i][2]
            if string.sub(dir .. '/', 1, string.len(prefix)) == prefix then
                local base = root .. '/' .. string.sub(dir .. '/', string.len(prefix) + 1)
                local pipe = io.popen('cd "' .. base .. '" 2>/dev/null && find -L . -type f')
                for line in pipe:lines() do
                    local rel = string.sub(line, 3)
                    if string.sub(rel, -string.len(suffix)) == suffix then
                        local vpath = dir .. '/' .. rel
                        if not seen[vpath] then
                            seen[vpath] = true
                            table.insert(found, vpath)
                        end
                    end
                end
                pipe:close()
            end
        end
        table.sort(found)
        return found
    end
    return Disk, Find
end

--- A new FA front-end state. `mounts`: { { vfsPrefix, diskDir }, ... }.
function FA_NewClient(name, mounts, echo)
    local G = {}
    for k, v in pairs(BASE) do G[k] = v end
    G._G = G
    G.FA_NAME = name
    G.FA_LOG = {}
    local Disk, Find = MakeDisk(mounts)
    G.FA_DISK = Disk

    local function Out(kind, a, b, c, d, e)
        local s = tostring(a or '') .. tostring(b or '') .. tostring(c or '') .. tostring(d or '') .. tostring(e or '')
        table.insert(G.FA_LOG, kind .. ': ' .. s)
        if echo then print('[' .. name .. '] ' .. kind .. ': ' .. s) end
    end
    G.LOG = function(a, b, c, d, e) Out('INFO', a, b, c, d, e) end
    G.WARN = function(a, b, c, d, e) Out('WARNING', a, b, c, d, e) end
    G.SPEW = function(a, b, c, d, e) Out('DEBUG', a, b, c, d, e) end
    G._ALERT = function(a) Out('ALERT', a) end
    G.print = function(a) Out('PRINT', a) end

    G.doscript = function(path, env)
        local p = Disk(path)
        if not p then error('doscript: file not found: ' .. tostring(path), 2) end
        local f = io.open(p, 'rb')
        local src = f:read('*a')
        f:close()
        local fn, err = loadstring(src, '@' .. string.lower(path))
        if not fn then error(err, 2) end
        setfenv(fn, env or G)
        -- like FA, an error carries its stack traceback
        local ok, res = xpcall(fn, function(e)
            if type(e) == 'string' and not string.find(e, 'stack traceback', 1, true) then
                return debug.traceback(e, 2)
            end
            return e
        end)
        if not ok then error(res, 0) end
        return res
    end
    G.exists = function(path) return Disk(path) ~= nil end
    G.DiskGetFileInfo = function(path)
        if Disk(path) then return { SizeBytes = 1, IsFolder = false, IsReadOnly = false } end
        return false
    end
    G.DiskFindFiles = Find

    local prefs = { profile = { current = 1, profiles = { { Name = name, options = { ui_scale = 1 } } } } }
    G.FA_PREFS = prefs
    local function PrefPath(key)
        local t = prefs
        local parts = {}
        for part in string.gfind(key, '[^%.]+') do table.insert(parts, tonumber(part) or part) end
        for i = 1, table.getn(parts) - 1 do
            if type(t[parts[i]]) ~= 'table' then t[parts[i]] = {} end
            t = t[parts[i]]
        end
        return t, parts[table.getn(parts)]
    end
    G.GetPreference = function(key, default)
        local t, k = PrefPath(key)
        local v = t[k]
        if v == nil then return default end
        return v
    end
    G.SetPreference = function(key, value)
        local t, k = PrefPath(key)
        t[k] = value
    end

    G.moho = FA_STUB('moho')
    G.__diskwatch = {}
    FA_GuardEngine(G)

    -- FA's own system files: strict _G, import, utilities, repr, classes
    G.doscript('/lua/system/config.lua')
    G.doscript('/lua/system/import.lua')
    G.doscript('/lua/system/utils.lua')
    G.doscript('/lua/system/repr.lua')
    G.doscript('/lua/system/class.lua')

    -- uiutil calls UIFile while it loads, before uimain sets a skin (currentSkin() is 0 then)
    local skins = G.import('/lua/skins/skins.lua').skins
    skins[0] = skins.uef
    return G
end

--- Lines of a state's log containing `text`.
function FA_Grep(G, text)
    local found = {}
    for i = 1, table.getn(G.FA_LOG) do
        if string.find(G.FA_LOG[i], text, 1, true) then table.insert(found, G.FA_LOG[i]) end
    end
    return found
end
