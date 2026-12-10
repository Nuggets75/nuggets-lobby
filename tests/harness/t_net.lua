-- Playing together: UI-mod players with players on the published launch wrapper, and a player
-- on the stock lobby. Discovery, Liar's Dice games hosted by either side, switching the mod
-- off at the table, minigame messages.
dofile(FA_HARNESS .. '/tlib.lua')

local HOSTKIND = HOSTKIND or 'wrapper-old'

local Walt = NewPlayer('Walt', HOSTKIND, { host = true })
local Alice = NewPlayer('Alice', 'mod')
local Bob = NewPlayer('Bob', 'mod')
local Stan = NewPlayer('Stan', 'stock')
local Ida = NewPlayer('Ida', 'installed')
for _, P in ipairs(NET.players) do OpenLobby(P) end
ConnectAll()
FA_RUN(10)

local function Names(list)
    local t = {}
    for _, p in ipairs(list or {}) do t[p.name] = true end
    return t
end
local function LD(P) return P.lobby.NuggetsLobby_LiarsDicePeers() end
local function MG(P) return P.lobby.NuggetsLobby_MinigamePeers() end

print('== discovery (' .. HOSTKIND .. ' host)')
for _, P in ipairs({ Walt, Alice, Bob }) do
    local ld, mg = Names(LD(P)), Names(MG(P))
    local others = {}
    for _, Q in ipairs({ Walt, Alice, Bob }) do
        if Q ~= P then
            Check(ld[Q.name] == true, P.name .. ' sees ' .. Q.name .. " for Liar's Dice")
            Check(mg[Q.name] == true, P.name .. ' sees ' .. Q.name .. ' for minigames')
        end
    end
    Check(not ld.Stan and not mg.Stan, P.name .. ' does not list Stan (stock lobby)')
    Check(not ld.Ida and not mg.Ida, P.name .. ' does not list Ida (mod installed, not ticked)')
end
local unknown = Count(Warnings(Stan, 'Unknown message type: NuggetsLobbyHello'))
Check(unknown >= 3 and unknown <= 6, 'Stan drops at most two greetings per player (' .. unknown .. ')')
Check(Count(Warnings(Stan, 'NuggetsMinigames')) + Count(Warnings(Stan, 'NuggetsLiarsDice')) == 0, 'Stan gets no game messages')
Check(MinigamesButton(Alice) ~= nil, 'Alice has the Minigames button')
Check(MinigamesButton(Ida) == nil, 'Ida has none')
Check(Count(Warnings(Ida, 'Unknown message type')) == 0 and Ida.errors == 0, 'Ida drops the greetings quietly')

-- the Liar's Dice service of each player
local function Svc(P)
    local root = '/nuggetslobby/'
    if P.kind == 'mod' then root = '/mods/nuggetslobby/games/' end
    return P.G.import(root .. 'liarsdice/table.lua').Get()
end

-- every human plays: open with a bid of one 2, otherwise call liar
local function Play(players)
    for _, P in ipairs(players) do
        local svc = Svc(P)
        local snap = svc and svc.at and svc.at.snap
        if snap and snap.phase == 'bidding' and snap.you and snap.you.seat == snap.turn and not svc:Acting() then
            if snap.bid then svc:Act('liar') else svc:Act('bid', 1, 2) end
        end
    end
end

local function RunGame(host, members, label)
    print("== Liar's Dice, " .. label)
    local hs = Svc(host)
    Check(hs ~= nil, host.name .. "'s Liar's Dice service runs")
    Check(hs:OpenTable() == true, host.name .. ' opens a table')
    FA_RUN(3)
    for _, P in ipairs(members) do
        local svc = Svc(P)
        Check(svc.tables[host.name] ~= nil, P.name .. ' sees ' .. host.name .. "'s table")
        Check(svc:Join(host.name) == true, P.name .. ' joins')
    end
    FA_RUN(3)
    for _, P in ipairs(members) do
        local at = Svc(P).at
        Check(at and at.role == 'play' and at.snap and at.snap.phase == 'lobby', P.name .. ' is seated')
    end
    Check(hs:Start() == true, host.name .. ' starts the game')
    local everyone = { host }
    for _, P in ipairs(members) do table.insert(everyone, P) end
    local steps = 0
    local sawHidden, sawOwnHand = true, true
    while steps < 4000 do
        FA_RUN(0.5)
        Play(everyone)
        steps = steps + 1
        for _, P in ipairs(members) do
            local snap = Svc(P).at and Svc(P).at.snap
            local mine = snap and snap.you and snap.seats[snap.you.seat]
            if snap and snap.phase == 'bidding' and mine and not mine.o then
                if not (snap.you.hand and table.getn(snap.you.hand) == mine.d) then sawOwnHand = false end
                for i, seat in ipairs(snap.seats) do
                    if i ~= snap.you.seat and seat.hand ~= nil then sawHidden = false end
                end
            end
        end
        local g = hs.host and hs.host.game
        if g and g.phase == 'over' then break end
    end
    local g = hs.host.game
    Check(g.phase == 'over', 'the game ends (' .. steps .. ' half-seconds)')
    FA_RUN(2)
    local winner = g.players[g.winner].name
    for _, P in ipairs(members) do
        local snap = Svc(P).at.snap
        Check(snap.phase == 'over' and snap.seats[snap.win].n == winner, P.name .. ' sees ' .. winner .. ' win')
    end
    Check(sawOwnHand, 'every member in the game always had exactly their own dice while bidding')
    Check(sawHidden, "no member ever got another player's dice while bidding")
    -- a member's snapshot never holds another player's dice outside a reveal
    hs:NewGame()
    FA_RUN(2)
    hs:CloseTable()
    FA_RUN(2)
    for _, P in ipairs(members) do
        Check(Svc(P).at == nil, P.name .. ' is told the table closed')
    end
end

RunGame(Walt, { Alice, Bob }, 'wrapper host, two mod players')
RunGame(Alice, { Walt, Bob }, 'mod host, a wrapper player and a mod player')

print('== switching the mod off at the table')
local hs = Svc(Walt)
hs:OpenTable()
FA_RUN(3)
Svc(Alice):Join('Walt')
Svc(Bob):Join('Walt')
FA_RUN(3)
local function Seated(name)
    for _, s in ipairs(hs.host.seats) do if s.name == name then return true end end
    return false
end
Check(Seated('Alice') and Seated('Bob'), 'Alice and Bob are seated at Walt\'s table')
Alice.G.SetPreference('active_mods', { ['testui-uid'] = true })
Alice.lobby.OnModsChanged({}, { ['testui-uid'] = true }, true)
FA_RUN(3)
Check(not Seated('Alice'), 'unticking the mod takes Alice off the table')
Check(MinigamesButton(Alice) == nil, 'and removes her Minigames button')
Check(not Names(LD(Alice)).Walt, 'Alice lists nobody while the mod is off')
local before = Count(NET.log)
Svc(Walt):Send({ t = 'list', v = 1 }, nil)
FA_RUN(1)
local toAlice = 0
for i = before + 1, Count(NET.log) do if NET.log[i].to == 'Alice' then toAlice = toAlice + 1 end end
Check(toAlice >= 1, 'others still send to her (they do not know) ...')
Check(Alice.errors == 0 and Count(Warnings(Alice, 'Unknown message type')) == 0, '... and she drops it quietly')
-- and back on
Alice.G.SetPreference('active_mods', { ['testui-uid'] = true, ['nuggets-lobby-v8'] = true })
Alice.lobby.OnModsChanged({}, { ['testui-uid'] = true, ['nuggets-lobby-v8'] = true }, true)
FA_RUN(4)
Check(MinigamesButton(Alice) ~= nil, 'ticking it again brings the button back')
Check(Names(LD(Alice)).Walt and Names(LD(Alice)).Bob, 'Alice sees Walt and Bob again')
Check(Svc(Alice).tables.Walt ~= nil, "Alice sees Walt's table again")
Check(Svc(Alice):Join('Walt') == true, 'Alice joins again')
FA_RUN(3)
Check(Seated('Alice'), 'Alice is back at the table')
hs:CloseTable()
FA_RUN(2)

print('== minigame messages')
local got = {}
for _, P in ipairs({ Walt, Bob }) do
    local root = '/nuggetslobby/'
    if P.kind == 'mod' then root = '/mods/nuggetslobby/games/' end
    local M = P.G.import(root .. 'minigames.lua')
    local orig = M.Receive
    M.Receive = function(sender, payload) table.insert(got, { to = P.name, from = sender, payload = payload }) end
end
Alice.lobby.NuggetsLobby_SendMinigames({ type = 'chess_challenge', target = 'Walt', n = 1 }, { 'Walt' })
Alice.lobby.NuggetsLobby_SendMinigames({ type = 'lag_score', n = 2 }, nil)
FA_RUN(1)
local toWalt, toBob = 0, 0
for _, m in ipairs(got) do
    if m.to == 'Walt' then toWalt = toWalt + 1 end
    if m.to == 'Bob' then toBob = toBob + 1 end
    Check(m.from == 'Alice', 'from Alice: ' .. tostring(m.payload.type) .. ' to ' .. m.to)
end
Check(toWalt == 2 and toBob == 1, 'a challenge reaches only its target, a score everyone (Walt ' .. toWalt .. ', Bob ' .. toBob .. ')')

print('== chess over NuggetsGame messages')
local function Root(P)
    if P.kind == 'mod' then return '/mods/nuggetslobby/games/' end
    return '/nuggetslobby/'
end
local function Chess(P)
    -- no windows in this test (the lobby GUI is a stand-in)
    P.G.__modules[Root(P) .. 'chess/view.lua'] = { OnService = function() end }
    return P.G.import(Root(P) .. 'chess/net.lua').Get()
end
local function GP(P, game) local fn = rawget(P.lobby, 'NuggetsLobby_GamePeers') return fn and Names(fn(game)) or {} end
-- the published wrapper (and a mod player next to it, which leaves everything to it) has neither
local waltHas = HOSTKIND == 'mod' or HOSTKIND == 'wrapper-cur'
local bomber = Bob.G.exists(Root(Bob) .. 'bomber/net.lua')
Check((GP(Bob, 'chess').Walt == true) == waltHas, 'Bob sees Walt for chess: ' .. tostring(waltHas))
Check((GP(Bob, 'bomber').Walt == true) == (waltHas and bomber), 'Bob sees Walt for Blast Arena: ' .. tostring(waltHas and bomber))
local ships = Bob.G.exists(Root(Bob) .. 'battleship/net.lua')
Check((GP(Bob, 'battleship').Walt == true) == (waltHas and ships), 'Bob sees Walt for Battleship: ' .. tostring(waltHas and ships))
Check(not GP(Bob, 'chess').Stan and not GP(Bob, 'chess').Ida, 'Stan and Ida are not chess players')
if waltHas then
    Check(GP(Walt, 'chess').Bob == true, 'Walt sees Bob for chess')
    local cb, cw = Chess(Bob), Chess(Walt)
    Check(cb:Challenge('Walt', 60, 0, 'w') == true, 'Bob challenges Walt')
    FA_RUN(1)
    local inc = cw:Incoming()
    Check(table.getn(inc) == 1 and inc[1].from == 'Bob', 'Walt gets the challenge')
    if inc[1] then cw:Accept(inc[1].gid) end
    FA_RUN(1)
    local gb, gw = cb:Active(), cw:Active()
    Check(gb and gw and gb.gid == gw.gid, 'the game runs on both')
    if gb and gw then
        cb:Move(gb.gid, 'e2e4'); FA_RUN(1)
        cw:Move(gw.gid, 'c7c5'); FA_RUN(1)
        Check(table.getn(gb.g.moves) == 2 and table.getn(gw.g.moves) == 2, 'moves cross between ' .. Bob.kind .. ' and ' .. Walt.kind)
        cw:Resign(gw.gid); FA_RUN(1)
        Check(gb.result == '1-0', 'resignation arrives')
    end
end
Check(Count(Warnings(Stan, 'NuggetsGame')) == 0, 'Stan gets no NuggetsGame messages')

print('== no errors')
for _, P in ipairs(NET.players) do
    Check(P.errors == 0, P.name .. ': no handler errors')
    local w = Warnings(P, '[NuggetsLobby]')
    for _, line in ipairs(Warnings(P, 'NuggetsLobby:')) do table.insert(w, line) end
    Check(Count(w) == 0, P.name .. ': no NuggetsLobby warnings')
    for _, line in ipairs(w) do print('    ' .. string.sub(line, 1, 300)) end
end
Check(Count(FA_THREAD_ERRORS) == 0, 'no thread errors')
Done()
