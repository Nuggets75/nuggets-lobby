dofile('glib.lua')
local seed = tonumber(arg and arg[1]) or 1
math.randomseed(seed)
local Net = load('/x/chess/net.lua')
local R = load('/x/chess/rules.lua')
local names = { 'A', 'B', 'W' }
local present = { A = true, B = true, W = true }
local function peersOf(me) local o = {} for _, n in ipairs(names) do if n ~= me and present[n] then table.insert(o, n) end end return o end
local svcs = {}
for _, n in ipairs(names) do svcs[n] = Net.NewService(NET.env(n, peersOf)) end
local A, B, Wt = svcs.A, svcs.B, svcs.W
NET.drop, NET.delay, NET.jitter = 0.1, 0.05, 0.2
NET.run(1, svcs)
local games, mismatches = 0, 0
for round = 1, 6 do
  -- a game: A challenges B (or rematch)
  local ok = A:Challenge('B', (round % 2 == 0) and 0 or 60, 1, 'r')
  local w = 0
  while (not B:Incoming()[1]) and w < 40 do NET.run(0.25, svcs); w = w + 1
    if not A.outgoing and not B:Incoming()[1] then A:Challenge('B', 60, 1, 'r') end end
  local c = B:Incoming()[1]
  if c then B:Accept(c.gid) end
  local w2 = 0
  repeat NET.run(0.5, svcs); w2 = w2 + 1 until (A:Active() and B:Active() and A:Active().gid == B:Active().gid and not A:Active().result) or w2 > 20
  local GA, GB = A:Active(), B:Active()
  if GA and GB and GA.gid == GB.gid then
    games = games + 1
    if round == 2 then Wt:Watch(GA.gid) end
    local steps = 0
    while not GA.result and not GB.result and steps < 3000 do
      steps = steps + 1
      for _, s in ipairs({ A, B }) do
        local G = s:Active()
        if G and not G.result and R.Turn(G.g) == G.mine and math.random() < 0.5 then
          local legal = R.LegalList(G.g.pos)
          if table.getn(legal) > 0 then
            s:Move(G.gid, R.MoveToUci(legal[math.random(table.getn(legal))]))
          end
        end
        local r = math.random()
        if G and r < 0.004 then s:ProposeTakeBack(G.gid)
        elseif G and r < 0.008 then s:OfferDraw(G.gid)
        elseif G and r < 0.012 and G.backOffer and G.backOffer.by ~= s:Me() then s:AnswerTakeBack(G.gid, math.random() < 0.5)
        elseif G and r < 0.014 and G.drawOffer and G.drawOffer.by ~= s:Me() then s:DeclineDraw(G.gid) end
      end
      NET.run(0.15, svcs)
      if R.Ply(GA.g) > 300 then A:Resign(GA.gid) end
    end
    NET.drop = 0
    NET.run(8, svcs)
    NET.drop = 0.1
    local same = table.concat(GA.g.uci, ' ') == table.concat(GB.g.uci, ' ')
    if not same or GA.result ~= GB.result then
      mismatches = mismatches + 1
      print('MISMATCH game ' .. round, GA.result, GB.result, GA.why, GB.why, R.Ply(GA.g), R.Ply(GB.g))
    end
    if round == 2 then
      local GW = Wt.games[GA.gid]
      Check(GW and GW.result == GA.result and R.Ply(GW.g) == R.Ply(GA.g), 'watcher in step: ' .. tostring(GW and GW.result) .. ' ' .. (GW and R.Ply(GW.g) or -1) .. '/' .. R.Ply(GA.g))
    end
  else
    print('no game in round ' .. round, ok, A.outgoing and A.outgoing.gid, B:Incoming()[1] and B:Incoming()[1].gid, GA and GA.gid, GB and GB.gid, GA and GA.result, GB and GB.result, A:CurrentNotice() and A:CurrentNotice().text, A:Playing() and A:Playing().gid, B:Playing() and B:Playing().gid)
  end
end
Check(games >= 5, 'games played: ' .. games)
Check(mismatches == 0, 'both copies agree on every game (' .. mismatches .. ' differ)')
print(PASS .. ' passed, ' .. FAIL .. ' failed, warnings ' .. (WARNS or 0))
