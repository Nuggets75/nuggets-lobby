FA_MOUNTS = { { '/', '/tmp/vfs-rel' }, { '/mods/', '/tmp/mods-empty' } }
FA_ECHO = true
dofile('fa.lua')
print('boot ok')
local ok, err = pcall(import, '/lua/ui/lobby/lobby.lua')
print(ok, err)
