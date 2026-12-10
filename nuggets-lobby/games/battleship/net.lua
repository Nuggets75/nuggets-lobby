-- Nuggets custom lobby: Battleship games between players here and against the computer.
--
-- Each player keeps their own fleet: it never leaves their copy until the game is over. A
-- shot goes to the other player, whose copy answers hit, miss or which ship sank.
--
-- Messages (lobby message NuggetsGame with Game = 'battleship', field t; every message
-- carries v and the game id gid):
--   challenger -> player   offer { first = 'you' | 'me' }, sent again every 3 s until answered;
--                          cancel
--   player -> challenger   accept, decline { why = 'declined' | 'busy' | 'off' }
--   both                   ready      my fleet is placed (again every 2 s until the first shot)
--                          shot       { n, i }: my n-th shot, at cell i (again until answered)
--                          res        { n, i, hit, k (ship sunk or 0), cells (its cells), over }
--                          reveal     { fleet, res, why }: my fleet and my result once the game
--                                     is over (again for a few seconds: a copy that missed the
--                                     end, a resignation for example, ends its game with it)
--                          resign
--
-- No UI here: view.lua and the Minigames window read the service and call it.

local ROOT = string.gsub(__moduleinfo.name, 'battleship/[^/]*$', '')
local Rules = import(ROOT .. 'battleship/rules.lua')
local Rng = import(ROOT .. 'rng.lua')

VERSION       = 1
GRACE         = 5
OFFER_TIMEOUT = 30
RESEND        = 1.5
NOTICE_TIME   = 6
COMPUTER      = 'Computer'

local floor = math.floor

local Service = {}
Service.__index = Service

--- env as in chess/net.lua: me, peers, send, now, seed, chat, loadSettings, saveSettings
function NewService(env)
    local svc = setmetatable({
        env = env, games = {}, incoming = {}, declined = {}, outgoing = nil, active = nil,
        listeners = {}, nextListener = 0, notice = nil, noticeId = 0, counter = 0, settings = nil,
    }, Service)
    svc.rng = Rng.New(env.seed or 1)
    return svc
end

function Service.Rand(self) return self.rng:Next() end

function Service.Now(self) return self.env.now() end
function Service.Me(self) return self.env.me() end

function Service.Send(self, payload, names)
    if names ~= nil and table.getn(names) == 0 then return end
    payload.v = VERSION
    local ok, err = pcall(self.env.send, payload, names)
    if not ok then WARN('NuggetsLobby: Battleship message failed: ' .. tostring(err)) end
end

function Service.PeerSet(self)
    local set = {}
    local ok, list = pcall(self.env.peers)
    if ok and type(list) == 'table' then
        for i = 1, table.getn(list) do set[list[i]] = true end
    end
    return set
end

function Service.Listen(self, fn)
    self.nextListener = self.nextListener + 1
    self.listeners[self.nextListener] = fn
    return self.nextListener
end

function Service.Unlisten(self, key) self.listeners[key] = nil end

--- what: 'games' (challenges), 'game' (a game changed), 'shot' (extra = { gid, mine, i, hit, k,
--- over }), 'notice'
function Service.Notify(self, what, extra)
    local list = {}
    for key, fn in self.listeners do table.insert(list, fn) end
    for i = 1, table.getn(list) do
        local ok, err = pcall(list[i], self, what, extra)
        if not ok then WARN('NuggetsLobby: Battleship window update failed: ' .. tostring(err)) end
    end
end

function Service.Notice(self, text)
    self.noticeId = self.noticeId + 1
    self.notice = { text = text, at = self:Now(), id = self.noticeId }
    self:Notify('notice')
end

function Service.CurrentNotice(self)
    local n = self.notice
    if n and self:Now() - n.at <= NOTICE_TIME then return n end
    return nil
end

function Service.Chat(self, text)
    if self.env.chat then pcall(self.env.chat, text) end
end

function Service.Settings(self)
    if self.settings then return self.settings end
    local s = { accept = true, sound = true }
    if self.env.loadSettings then
        local ok, saved = pcall(self.env.loadSettings)
        if ok and type(saved) == 'table' then
            if type(saved.accept) == 'boolean' then s.accept = saved.accept end
            if type(saved.sound) == 'boolean' then s.sound = saved.sound end
        end
    end
    self.settings = s
    return s
end

function Service.SetSetting(self, key, value)
    local s = self:Settings()
    s[key] = value
    if self.env.saveSettings then pcall(self.env.saveSettings, { accept = s.accept, sound = s.sound }) end
end

----------------------------------------------------------------------------
-- games
----------------------------------------------------------------------------

function Service.NewId(self)
    self.counter = self.counter + 1
    return self:Me() .. '#' .. floor(self:Rand() * 1000000) .. '.' .. self.counter
end

function Service.AddGame(self, gid, opp, first, role)
    -- my finished games are done with once a new one starts
    for old, O in self.games do
        if O.phase == 'over' then self.games[old] = nil end
    end
    local G = {
        gid = gid, opp = opp, first = first, role = role, phase = 'place',
        fleet = nil, ready = false, oppReady = false,
        hits = {},          -- my cells hit
        theirShots = {},    -- shots at me, in order: { i, hit, k }
        myShots = {},       -- my shots: { i, hit, k, cells }
        pending = nil,      -- my shot waiting for its answer: { n, i, sent }
        answers = {},       -- n -> my answer to their n-th shot (sent again when asked)
        sunkMine = {}, sunkTheirs = {},  -- ship index -> true
        oppFleet = nil, result = nil, why = nil,
        lastReady = -100, heard = self:Now(), missing = nil, started = self:Now(),
    }
    self.games[gid] = G
    self.active = gid
    return G
end

function Service.Active(self)
    if self.active then return self.games[self.active] end
    return nil
end

--- My game being placed or played, if any.
function Service.Playing(self)
    for gid, G in self.games do
        if G.phase ~= 'over' then return G end
    end
    return nil
end

--- True when it is my turn to fire.
function Service.MyTurn(self, G)
    if not G or G.phase ~= 'battle' or G.pending then return false end
    local total = table.getn(G.myShots) + table.getn(G.theirShots)
    local even = total - floor(total / 2) * 2 == 0
    if G.first == self:Me() then return even end
    return not even
end

-- whose turn it is by the shots so far: the name
function Service.TurnName(self, G)
    if self:MyTurn(G) or G.pending then return self:Me() end
    return G.opp
end

function Service.Finish(self, G, result, why)
    if G.phase == 'over' then return end
    G.phase = 'over'
    G.result = result
    G.why = why
    G.pending = nil
    G.endedAt = self:Now()
    if G.role == 'play' then self:SendReveal(G) end
    self:Notify('game', { gid = G.gid, over = true })
end

function Service.SendReveal(self, G)
    local fleet = nil
    if G.fleet then fleet = Rules.FleetText(G.fleet) end
    self:Send({ t = 'reveal', gid = G.gid, fleet = fleet, res = G.result, why = G.why }, { G.opp })
    G.revealSent = self:Now()
end

----------------------------------------------------------------------------
-- challenges
----------------------------------------------------------------------------

function Service.Challenge(self, to)
    if self:Playing() then return false, 'Finish your game first.' end
    if not self:PeerSet()[to] then return false, to .. ' is not here any more.' end
    if self.outgoing then self:CancelChallenge() end
    local first = 'you'
    if self:Rand() < 0.5 then first = 'me' end
    local gid = self:NewId()
    self.outgoing = { gid = gid, to = to, first = first, at = self:Now(), sent = self:Now() }
    self:Send({ t = 'offer', gid = gid, first = first }, { to })
    self:Notify('games')
    return true
end

function Service.CancelChallenge(self)
    local o = self.outgoing
    if not o then return end
    self.outgoing = nil
    self:Send({ t = 'cancel', gid = o.gid }, { o.to })
    self:Notify('games')
end

function Service.Incoming(self)
    local list = {}
    for gid, c in self.incoming do table.insert(list, c) end
    table.sort(list, function(a, b) return a.at < b.at end)
    return list
end

function Service.Accept(self, gid)
    local c = self.incoming[gid]
    if not c or self:Playing() then return false end
    self.incoming[gid] = nil
    if self.outgoing then self:CancelChallenge() end
    local first = c.from
    if c.first == 'you' then first = self:Me() end
    self:AddGame(gid, c.from, first, 'play')
    self:Send({ t = 'accept', gid = gid }, { c.from })
    for other, oc in self.incoming do
        self.declined[other] = 'busy'
        self:Send({ t = 'decline', gid = other, why = 'busy' }, { oc.from })
    end
    self.incoming = {}
    self:Notify('games')
    self:Notify('game', { gid = gid, started = true })
    return true
end

function Service.Decline(self, gid)
    local c = self.incoming[gid]
    if not c then return end
    self.incoming[gid] = nil
    self.declined[gid] = 'declined'
    self:Send({ t = 'decline', gid = gid, why = 'declined' }, { c.from })
    self:Notify('games')
end

--- A game against the computer.
function Service.PlayComputer(self)
    if self:Playing() then return false, 'Finish your game first.' end
    local first = self:Me()
    if self:Rand() < 0.5 then first = COMPUTER end
    local G = self:AddGame(self:NewId(), COMPUTER, first, 'bot')
    local svc = self
    local rand = function() return svc:Rand() end
    G.botFleet = Rules.RandomFleet(rand)
    G.botHits = {}
    G.bot = Rules.NewBot(rand)
    G.oppReady = true
    self:Notify('games')
    self:Notify('game', { gid = G.gid, started = true })
    return true
end

----------------------------------------------------------------------------
-- placing and firing
----------------------------------------------------------------------------

--- My fleet is placed: ready to fight.
function Service.SetFleet(self, gid, fleet)
    local G = self.games[gid]
    if not G or G.phase ~= 'place' or not Rules.Complete(fleet) then return false end
    G.fleet = fleet
    G.ready = true
    if G.role == 'play' then
        G.lastReady = self:Now()
        self:Send({ t = 'ready', gid = gid }, { G.opp })
    end
    self:CheckStart(G)
    self:Notify('game')
    return true
end

function Service.CheckStart(self, G)
    if G.phase == 'place' and G.ready and G.oppReady then
        G.phase = 'battle'
        G.battleAt = self:Now()
        self:Notify('game', { gid = G.gid, battle = true })
    end
end

--- Fires at cell i of the enemy sea. True when the shot went off.
function Service.Fire(self, gid, i)
    local G = self.games[gid]
    if not G or not self:MyTurn(G) or type(i) ~= 'number' or i < 1 or i > Rules.SIZE * Rules.SIZE then return false end
    for k = 1, table.getn(G.myShots) do
        if G.myShots[k].i == i then return false end
    end
    local n = table.getn(G.myShots) + 1
    G.pending = { n = n, i = i, sent = self:Now() }
    if G.role == 'play' then
        self:Send({ t = 'shot', gid = gid, n = n, i = i }, { G.opp })
    else
        G.botAnswerAt = self:Now() + 0.35
    end
    self:Notify('game')
    return true
end

-- the answer to my shot
function Service.OnResult(self, G, n, i, hit, k, cells, over)
    local p = G.pending
    if not p or p.n ~= n or p.i ~= i then return end
    G.pending = nil
    table.insert(G.myShots, { i = i, hit = hit, k = k, cells = cells })
    if k and k > 0 then G.sunkTheirs[k] = cells or true end
    self:Notify('shot', { gid = G.gid, mine = true, i = i, hit = hit, k = k, over = over })
    if over then self:Finish(G, 'win', 'fleet') else self:Notify('game') end
end

-- their shot at me: my answer
function Service.AnswerShot(self, G, i)
    local hit, k, over = Rules.Answer(G.fleet, G.hits, i)
    local cells = nil
    if k > 0 then
        for s = 1, table.getn(G.fleet) do
            if G.fleet[s].k == k then cells = Rules.Cells(G.fleet[s]) end
        end
        G.sunkMine[k] = true
    end
    table.insert(G.theirShots, { i = i, hit = hit, k = k })
    self:Notify('shot', { gid = G.gid, mine = false, i = i, hit = hit, k = k, over = over })
    return hit, k, cells, over
end

function Service.Resign(self, gid)
    local G = self.games[gid]
    if not G or G.phase == 'over' then return end
    if G.role == 'play' then self:Send({ t = 'resign', gid = gid }, { G.opp }) end
    self:Finish(G, 'loss', 'resign')
end

--- Forgets a finished game (or resigns a running one first).
function Service.Close(self, gid)
    local G = self.games[gid]
    if not G then return end
    if G.phase ~= 'over' then self:Resign(gid) end
    self.games[gid] = nil
    if self.active == gid then self.active = nil end
    self:Notify('games')
end

----------------------------------------------------------------------------
-- messages
----------------------------------------------------------------------------

local function CellsText(cells)
    if type(cells) ~= 'table' then return nil end
    -- FA's table.concat takes strings only, a number in the list is an error there
    local out = {}
    for k = 1, table.getn(cells) do out[k] = tostring(cells[k]) end
    return table.concat(out, ',')
end

local function ParseCells(text)
    if type(text) ~= 'string' then return nil end
    local list = {}
    local start = 1
    while start <= string.len(text) do
        local e = string.find(text, ',', start, true) or (string.len(text) + 1)
        local n = tonumber(string.sub(text, start, e - 1))
        if n then table.insert(list, n) end
        start = e + 1
    end
    return list
end

function Service.OnGameMessage(self, sender, p, G)
    if sender ~= G.opp then return end
    G.heard = self:Now()
    local kind = p.t
    if kind == 'ready' then
        G.oppReady = true
        self:CheckStart(G)
        self:Notify('game')
    elseif kind == 'shot' then
        local n, i = tonumber(p.n), tonumber(p.i)
        if not n or not i or i < 1 or i > Rules.SIZE * Rules.SIZE then return end
        -- a shot means they are ready
        if not G.oppReady then
            G.oppReady = true
            self:CheckStart(G)
        end
        local a = G.answers[n]
        if a then
            -- asked again: the same answer
            self:Send(a, { sender })
            return
        end
        if G.phase ~= 'battle' or n ~= table.getn(G.theirShots) + 1 or self:MyTurn(G) or G.pending then return end
        local hit, k, cells, over = self:AnswerShot(G, i)
        local res = { t = 'res', gid = G.gid, n = n, i = i, hit = hit, k = k, cells = CellsText(cells), over = over }
        G.answers[n] = res
        self:Send(res, { sender })
        if over then self:Finish(G, 'loss', 'fleet') else self:Notify('game') end
    elseif kind == 'res' then
        local n, i, k = tonumber(p.n), tonumber(p.i), tonumber(p.k) or 0
        if not n or not i then return end
        self:OnResult(G, n, i, p.hit == true, k, ParseCells(p.cells), p.over == true)
    elseif kind == 'reveal' then
        if p.fleet then G.oppFleet = Rules.ParseFleet(p.fleet) end
        if G.phase ~= 'over' and p.res == 'loss' and p.why == 'fleet' and G.pending and (G.pending.tries or 0) < 4 then
            -- my last shot sank them, and its answer went missing: ask for it again
            G.pending.tries = (G.pending.tries or 0) + 1
            G.pending.sent = self:Now()
            self:Send({ t = 'shot', gid = G.gid, n = G.pending.n, i = G.pending.i }, { G.opp })
            return
        end
        if G.phase ~= 'over' and (p.res == 'win' or p.res == 'loss') then
            -- their game is over and I missed how
            local mine = 'win'
            if p.res == 'win' then mine = 'loss' end
            if p.why == 'resign' then self:Notice(sender .. ' resigned.') end
            self:Finish(G, mine, tostring(p.why or 'fleet'))
        else
            self:Notify('game')
        end
    elseif kind == 'resign' then
        if G.phase ~= 'over' then
            self:Notice(sender .. ' resigned.')
            self:Finish(G, 'win', 'resign')
        end
    end
end

function Service.Receive(self, sender, p)
    if type(sender) ~= 'string' or type(p) ~= 'table' or type(p.t) ~= 'string' then return end
    if p.v ~= VERSION or type(p.gid) ~= 'string' then return end
    if sender == self:Me() then return end
    local kind = p.t
    if kind == 'offer' then
        if self.incoming[p.gid] then return end
        if self.games[p.gid] then
            self:Send({ t = 'accept', gid = p.gid }, { sender })
            return
        end
        if self.declined[p.gid] then
            self:Send({ t = 'decline', gid = p.gid, why = self.declined[p.gid] }, { sender })
            return
        end
        local why = nil
        if not self:Settings().accept then why = 'off' elseif self:Playing() then why = 'busy' end
        if why then
            self.declined[p.gid] = why
            self:Send({ t = 'decline', gid = p.gid, why = why }, { sender })
            return
        end
        for gid, c in self.incoming do
            if c.from == sender then self.incoming[gid] = nil end
        end
        local first = 'me'
        if p.first == 'you' then first = 'you' end
        self.incoming[p.gid] = { gid = p.gid, from = sender, first = first, at = self:Now() }
        self:Chat('Battleship: ' .. sender .. ' challenges you. Answer in Minigames, Battleship.')
        self:Notify('games', { challenge = p.gid })
    elseif kind == 'cancel' then
        local c = self.incoming[p.gid]
        if c and c.from == sender then
            self.incoming[p.gid] = nil
            self:Notify('games')
        end
    elseif kind == 'decline' then
        local o = self.outgoing
        if o and o.gid == p.gid and o.to == sender then
            self.outgoing = nil
            local why = sender .. ' declined the challenge.'
            if p.why == 'busy' then why = sender .. ' is playing another game.'
            elseif p.why == 'off' then why = sender .. ' does not take Battleship challenges.' end
            self:Notice(why)
            self:Notify('games')
        end
    elseif kind == 'accept' then
        self:OnAccept(sender, p.gid)
    else
        local G = self.games[p.gid]
        local o = self.outgoing
        if not G and o and o.gid == p.gid and o.to == sender then
            -- their accept went missing, but they play: the game is on
            self:OnAccept(sender, p.gid)
            G = self.games[p.gid]
        end
        if G then self:OnGameMessage(sender, p, G) end
    end
end

function Service.OnAccept(self, sender, gid)
    local o = self.outgoing
    if o and o.gid == gid and o.to == sender and not self:Playing() then
        self.outgoing = nil
        local first = self:Me()
        if o.first == 'you' then first = sender end
        self:AddGame(gid, sender, first, 'play')
        self:Notify('games')
        self:Notify('game', { gid = gid, started = true })
    elseif not self.games[gid] then
        self:Send({ t = 'resign', gid = gid }, { sender })
    end
end

----------------------------------------------------------------------------
-- time
----------------------------------------------------------------------------

function Service.TickGame(self, G, now, peers)
    if G.phase == 'over' then
        -- my fleet once more, in case the first went missing
        if G.role == 'play' and G.revealSent and now - G.revealSent >= 2 and now - G.endedAt < 10 then
            self:SendReveal(G)
        end
        return
    end
    if G.role == 'bot' then
        if G.pending and G.botAnswerAt and now >= G.botAnswerAt then
            local p = G.pending
            local hit, k, over = Rules.Answer(G.botFleet, G.botHits, p.i)
            local cells = nil
            if k > 0 then
                for s = 1, table.getn(G.botFleet) do
                    if G.botFleet[s].k == k then cells = Rules.Cells(G.botFleet[s]) end
                end
            end
            self:OnResult(G, p.n, p.i, hit, k, cells, over)
            if over then G.oppFleet = G.botFleet end
            G.botShotAt = now + 0.9 + self:Rand() * 0.8
        elseif G.phase == 'battle' and not self:MyTurn(G) and not G.pending then
            G.botShotAt = G.botShotAt or (now + 1)
            if now >= G.botShotAt then
                G.botShotAt = nil
                local i = Rules.BotNext(G.bot)
                local hit, k, cells, over = self:AnswerShot(G, i)
                Rules.BotLearn(G.bot, i, hit, cells)
                if over then
                    G.oppFleet = G.botFleet
                    self:Finish(G, 'loss', 'fleet')
                else
                    self:Notify('game')
                end
            end
        end
        return
    end
    -- the other player
    if peers[G.opp] then
        G.missing = nil
    else
        G.missing = G.missing or now
        if now - G.missing >= GRACE then
            self:Notice(G.opp .. ' left the lobby.')
            self:Finish(G, 'win', 'abandon')
            return
        end
    end
    if G.ready and (G.phase == 'place' or table.getn(G.theirShots) == 0) and now - G.lastReady >= 2 then
        G.lastReady = now
        self:Send({ t = 'ready', gid = G.gid }, { G.opp })
    end
    local p = G.pending
    if p and now - p.sent >= RESEND then
        p.sent = now
        self:Send({ t = 'shot', gid = G.gid, n = p.n, i = p.i }, { G.opp })
    end
end

function Service.Tick(self)
    local now = self:Now()
    local peers = self:PeerSet()
    for gid, G in self.games do self:TickGame(G, now, peers) end
    local changed = false
    local o = self.outgoing
    if o and now - o.at <= OFFER_TIMEOUT and now - o.sent >= 3 then
        o.sent = now
        self:Send({ t = 'offer', gid = o.gid, first = o.first }, { o.to })
    end
    if o and (now - o.at > OFFER_TIMEOUT or not peers[o.to]) then
        self.outgoing = nil
        self:Send({ t = 'cancel', gid = o.gid }, { o.to })
        self:Notice(o.to .. ' did not answer the challenge.')
        changed = true
    end
    for gid, c in self.incoming do
        if now - c.at > OFFER_TIMEOUT + 5 or not peers[c.from] then
            self.incoming[gid] = nil
            changed = true
        end
    end
    if changed then self:Notify('games') end
end

----------------------------------------------------------------------------
-- the service of the current lobby
----------------------------------------------------------------------------

local function LobbyFn(name)
    local modules = rawget(_G, '__modules')
    local lobby = modules and modules['/lua/ui/lobby/lobby.lua']
    if lobby then return rawget(lobby, name) end
    return nil
end

local function LobbyCall(name, a, b, c)
    local fn = LobbyFn(name)
    if fn == nil then return nil end
    local ok, result = pcall(fn, a, b, c)
    if ok then return result end
    WARN('NuggetsLobby: ' .. name .. ' failed: ' .. tostring(result))
    return nil
end

local PREF_SETTINGS = 'NuggetsLobby_Battleship_v1'

local function LobbyEnv()
    local Prefs = import('/lua/user/prefs.lua')
    return {
        me = function()
            local name = LobbyCall('NuggetsLobby_MyName')
            if type(name) == 'string' and name ~= '' then return name end
            return 'You'
        end,
        peers = function()
            local list = LobbyCall('NuggetsLobby_GamePeers', 'battleship') or {}
            local names = {}
            for i = 1, table.getn(list) do table.insert(names, list[i].name) end
            return names
        end,
        send = function(payload, names) LobbyCall('NuggetsLobby_SendGame', 'battleship', payload, names) end,
        now = function() return CurrentTime() end,
        seed = CurrentTime() * 1000 + math.random(1, 1000000),
        chat = function(text) LobbyCall('NuggetsLobby_Chat', text) end,
        loadSettings = function() return Prefs.GetFromCurrentProfile(PREF_SETTINGS) end,
        saveSettings = function(s)
            Prefs.SetToCurrentProfile(PREF_SETTINGS, s)
            SavePreferences()
        end,
    }
end

local current = { gui = nil, svc = nil }

function Get()
    local gui = LobbyCall('NuggetsLobby_GUI')
    if not gui or IsDestroyed(gui) then return nil end
    if current.gui == gui and current.svc then return current.svc end
    local svc = NewService(LobbyEnv())
    current = { gui = gui, svc = svc }
    ForkThread(function()
        while current.svc == svc and not IsDestroyed(gui) do
            local ok, err = pcall(svc.Tick, svc)
            if not ok then WARN('NuggetsLobby: Battleship tick failed: ' .. tostring(err)) end
            WaitSeconds(0.1)
        end
    end)
    svc:Listen(function(s, what, extra)
        local ok, err = pcall(function() import(ROOT .. 'battleship/view.lua').OnService(s, what, extra) end)
        if not ok then WARN('NuggetsLobby: Battleship window failed: ' .. tostring(err)) end
    end)
    return svc
end

function Receive(sender, payload)
    local svc = Get()
    if svc then svc:Receive(sender, payload) end
end
