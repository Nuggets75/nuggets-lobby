local G = '/home/claude/nuggets-lobby/nuggets-lobby/games/'
local mods = {}
function load(path)
  if mods[path] then return mods[path] end
  local f = assert(loadfile(G .. string.gsub(path, '^/x/', '')))
  local env = setmetatable({__moduleinfo = {name = path}, import = function(p) return load(p) end}, {__index=_G})
  setfenv(f, env); f(); mods[path] = env; return env
end
local R = load('/x/chess/rules.lua')
