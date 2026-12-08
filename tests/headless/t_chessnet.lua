dofile('glib.lua')
math.randomseed(7)
local Net = load('/x/chess/net.lua')
local R = load('/x/chess/rules.lua')
local names = { 'Alice', 'Bob', 'Carol' }
local present = { Alice = true, Bob = true, Carol = true }
local function peersOf(me) local o = {} for _, n in ipairs(names) do if n ~= me and present[n] then table.insert(o, n) end end return o end
local svcs = {}
for _, n in ipairs(names) do svcs[n] = Net.NewService(NET.env(n, peersOf)) end
local A, B, C = svcs.Alice, svcs.Bob, svcs.Carol
NET.run(1, svcs)
-- challenge
Check(A:Challenge('Bob', 180, 2, 'w'), 'challenge sent')
NET.run(0.5, svcs)
local inc = B:Incoming()
Check(table.getn(inc) == 1 and inc[1].from == 'Alice' and inc[1].color == 'b', 'Bob has the challenge')
Check(B:Accept(inc[1].gid), 'Bob accepts')
NET.run(0.5, svcs)
local GA, GB = A:Active(), B:Active()
Check(GA and GB and GA.gid == GB.gid, 'both have the game')
Check(GA.white == 'Alice' and GA.black == 'Bob', 'colours')
NET.run(6, svcs)
local w = C:Watchable()
Check(table.getn(w) == 1, 'Carol sees the game to watch: ' .. table.getn(w))
-- play a few moves, with drops
NET.drop = 0.3
local line = { 'e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'g8f6', 'd2d3', 'f8c5' }
for i, u in ipairs(line) do
  local svc = (i % 2 == 1) and A or B
  local G = svc:Active()
  local waited = 0
  while R.Turn(G.g) ~= G.mine and waited < 10 do NET.run(0.25, svcs); waited = waited + 0.25 end
  local ok = svc:Move(G.gid, u)
  Check(ok, 'move ' .. u .. ' accepted locally')
  NET.run(1.0, svcs)
  if i == 3 then Check(C:Watch(w[1].gid), 'Carol watches') end
end
NET.drop = 0
NET.run(5, svcs)
Check(R.Ply(GA.g) == 8 and R.Ply(GB.g) == 8, 'both at ply 8: ' .. R.Ply(GA.g) .. ' ' .. R.Ply(GB.g))
local GC = C:Active()
Check(GC and R.Ply(GC.g) == 8, 'Carol at ply 8: ' .. (GC and R.Ply(GC.g) or -1))
-- clocks: running for White (Alice) now
local la = A:ClockLeft(GA, R.WHITE); local lb = B:ClockLeft(GB, R.WHITE)
Check(math.abs(la - lb) < 2, 'clocks agree ' .. la .. ' ' .. lb)
-- takeback by Alice (her turn: takes back 2)
A:ProposeTakeBack(GA.gid)
NET.run(0.5, svcs)
Check(GB.backOffer and GB.backOffer.by == 'Alice', 'Bob sees takeback')
B:AnswerTakeBack(GB.gid, true)
NET.run(0.5, svcs)
Check(R.Ply(GA.g) == 6 and R.Ply(GB.g) == 6, 'takeback applied ' .. R.Ply(GA.g) .. ' ' .. R.Ply(GB.g))
NET.run(6, svcs)
Check(R.Ply(GC.g) == 6, 'watcher follows takeback ' .. R.Ply(GC.g))
-- draw offer declined, then resign
B:OfferDraw(GB.gid)  -- not Bob's turn, fine
NET.run(0.5, svcs)
Check(GA.drawOffer and GA.drawOffer.by == 'Bob', 'draw offer arrives')
A:DeclineDraw(GA.gid)
NET.run(0.5, svcs)
Check(GB.drawOffer == nil, 'draw declined')
A:Move(GA.gid, 'd2d3'); NET.run(0.5, svcs)
B:Resign(GB.gid); NET.run(0.5, svcs)
Check(GA.result == '1-0' and GA.why == 'resign' and GB.result == '1-0', 'resign result')
NET.run(6, svcs)
Check(GC.result == '1-0', 'watcher sees result')
-- rematch
A:OfferRematch(GA.gid); NET.run(0.5, svcs)
Check(GB.rematch and GB.rematch.by == 'Alice', 'rematch offered')
B:OfferRematch(GB.gid); NET.run(0.5, svcs)
local NA, NB = A:Active(), B:Active()
Check(NA and NB and NA.gid == NB.gid and NA.white == 'Bob', 'rematch started with swapped colours')
-- timeout: Bob moves, Alice moves, then Bob waits
B:Move(NB.gid, 'e2e4'); NET.run(0.5, svcs)
A:Move(NA.gid, 'e7e5'); NET.run(0.5, svcs)
NET.run(185, svcs, 0.25)
Check(NA.result == '0-1' and NB.result == '0-1' and NA.why == 'timeout', 'Bob lost on time: ' .. tostring(NA.result) .. ' ' .. tostring(NB.result) .. ' ' .. tostring(NA.why))
-- computer game
NET.run(1, svcs)
Check(C:PlayComputer(2, 0, 0, 'w'), 'computer game')
local GCC = C:Active()
C:Move(GCC.gid, 'e2e4')
NET.run(0.5, svcs)
Check(R.Ply(GCC.g) == 2, 'computer replied: ' .. R.Ply(GCC.g))
-- abandon: Alice plays Carol? Carol busy -> declined busy
A:Challenge('Carol', 60, 0, 'r'); NET.run(0.5, svcs)
Check(A.outgoing == nil and A:CurrentNotice() and string.find(A:CurrentNotice().text, 'playing'), 'busy decline')
-- leave lobby during game
C:Resign(GCC.gid)
A:Challenge('Carol', 60, 0, 'r'); NET.run(0.5, svcs)
C:Accept(C:Incoming()[1].gid); NET.run(0.5, svcs)
local X = A:Active()
local first = (X.white == 'Alice') and A or C
local second = (first == A) and C or A
first:Move(X.gid, 'd2d4'); NET.run(0.5, svcs)
second:Move(X.gid, 'd7d5'); NET.run(0.5, svcs)
present.Carol = false
NET.run(7, svcs)
Check(A:Active().result ~= nil and A:Active().why == 'abandon', 'Carol left: ' .. tostring(A:Active().why))
print(PASS .. ' passed, ' .. FAIL .. ' failed, warnings ' .. (WARNS or 0) .. ', messages ' .. NET.sent)
