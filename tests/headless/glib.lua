-- headless loader for the lobby games (FA dialect through fa2lua)
GAMES = '/home/claude/nuggets-lobby/nuggets-lobby/games/'
HARNESS = '/tmp/claude-0/-home-claude/8129d6c3-ac8d-54d3-8a1e-00d9c58c2a34/scratchpad/harness/'
function __ITER(a, b, c)
  if type(a) == 'table' then return next, a, nil end
  return a, b, c
end
local mods = {}
function WARN(x) print('WARN ' .. tostring(x)); WARNS = (WARNS or 0) + 1 end
function LOG(x) end
function load(path)
  if mods[path] then return mods[path] end
  local rel = string.gsub(path, '^/x/', '')
  local tmp = os.tmpname()
  assert(os.execute('python3 ' .. HARNESS .. 'fa2lua.py ' .. GAMES .. rel .. ' > ' .. tmp) == 0)
  if os.getenv('FA_F32') then
    -- FA's numbers are 32-bit floats: round every arithmetic result like the game
    local tmp2 = os.tmpname()
    assert(os.execute('python3 ' .. HARNESS .. '../lint/f32.py ' .. tmp .. ' > ' .. tmp2) == 0)
    os.remove(tmp)
    tmp = tmp2
  end
  local f = assert(loadfile(tmp)); os.remove(tmp)
  local env = setmetatable({__moduleinfo = {name = path}, import = function(p) return load(p) end}, {__index=_G})
  mods[path] = env
  setfenv(f, env); f()
  return env
end
dofile('/tmp/claude-0/-home-claude/8129d6c3-ac8d-54d3-8a1e-00d9c58c2a34/scratchpad/harness/fa_strict.lua')
-- virtual network
NET = { clock = 0, queue = {}, drop = 0, delay = 0.05, sent = 0 }
function NET.now() return NET.clock end
function NET.env(name, peersOf, extra)
  local e = {
    me = function() return name end,
    peers = function() return peersOf(name) end,
    send = function(payload, names)
      local targets = names
      if not targets then targets = peersOf(name) end
      for _, to in ipairs(targets) do
        NET.sent = NET.sent + 1
        if math.random() >= NET.drop then
          -- deep copy as the lobby would serialise it
          local function cp(v) if type(v) ~= 'table' then return v end local o = {} for k, x in pairs(v) do o[k] = cp(x) end return o end
          table.insert(NET.queue, { at = NET.clock + NET.delay + (NET.jitter or 0) * math.random(), from = name, to = to, p = cp(payload) })
        end
      end
    end,
    now = NET.now, seed = 12345 + string.len(name) * 77,
  }
  for k, v in pairs(extra or {}) do e[k] = v end
  return e
end
function NET.run(seconds, svcs, step)
  step = step or 0.05
  local stop = NET.clock + seconds
  while NET.clock < stop do
    NET.clock = NET.clock + step
    local due, rest = {}, {}
    for _, m in ipairs(NET.queue) do if m.at <= NET.clock then table.insert(due, m) else table.insert(rest, m) end end
    NET.queue = rest
    for _, m in ipairs(due) do if svcs[m.to] then svcs[m.to]:Receive(m.from, m.p) end end
    for _, s in pairs(svcs) do s:Tick() end
  end
end
PASS, FAIL = 0, 0
function Check(c, what) if c then PASS = PASS + 1 else FAIL = FAIL + 1; print('FAIL ' .. what) end end
