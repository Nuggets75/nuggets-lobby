-- Nuggets custom lobby: Block Drop versus rooms.
--
-- One player hosts a room (2 to 8 seats, bots too); the others play or watch through the host.
-- Every player runs their own field on their own copy (rules.lua Game), so the keys answer at
-- once. The host deals the same pieces to everyone (one seed a round), passes the garbage from
-- one player to another, runs the bots and decides who is out and who wins.
--
-- Messages (lobby message NuggetsGame with Game = 'blocks', field t; every message carries v
-- and, except list, the room id rid):
--   host -> everyone here   room   announcement: phase, seated names, settings (every 5 s)
--                           gone   the room closed
--   host -> a member        lobby  the seats and settings; you = your seat
--                           round  a round begins: mid, rd, seed, set, nm (names), bt (bots),
--                                  you, go (seconds to the start)
--                           snap   phase, wins, who is out, the fields that changed (all of
--                                  them every 2 s), ak (the last of my attacks it took)
--                           gb     garbage for you { id, n, h (the gap's column), from }
--                           closed you were taken out of the room; refused (a join); info
--   member -> host          join { as = 'play' | 'watch' }, leave, sync
--                           st     my field { mid, rd, b (board text, when it changed or every
--                                  second), p (the falling piece), out (1: I topped out),
--                                  sn (rows sent), ln (lines), gk (the last garbage I took) }
--                           atk    { mid, rd, id, n } garbage I send (again until taken)
--   anyone -> everyone      list   hosts answer with their room
--
-- Attacks and garbage carry numbers 1, 2, 3... per round; each side takes only the next one
-- and sends again what the other has not taken, so a lost message is only late.
--
-- No UI here: view.lua and the Minigames window read the service and call it.

local ROOT = string.gsub(__moduleinfo.name, 'blocks/[^/]*$', '')
local Rules = import(ROOT .. 'blocks/rules.lua')
local Rng = import(ROOT .. 'rng.lua')

VERSION        = 1
MAX_SEATS      = 8
ANNOUNCE_EVERY = 5
ROOM_TIMEOUT   = 16
GRACE          = 4
JOIN_TIMEOUT   = 8
NOTICE_TIME    = 6
COUNTDOWN      = 3
ROUND_PAUSE    = 4
SNAP_EVERY     = 0.2
FULL_EVERY     = 2
ST_EVERY       = 0.15
ST_KEEP        = 1
RESEND         = 0.6

SETTINGS = {
    wins  = { 1, 2, 3, 5 },
    speed = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 15 },
    rise  = { 0, 60, 30, 15 },
    bot   = { 'easy', 'normal', 'hard' },
}
DEFAULTS = { wins = 3, speed = 1, rise = 30, bot = 'normal' }

local floor = math.floor

local function Copy(t)
    local out = {}
    for k, v in t do out[k] = v end
    return out
end

local function Join(list)
    local parts = {}
    for i = 1, table.getn(list) do parts[i] = tostring(list[i]) end
    return table.concat(parts, ',')
end

local function Split(text, sep)
    local out = {}
    if type(text) ~= 'string' or text == '' then return out end
    local start = 1
    while true do
        local s, e = string.find(text, sep, start, true)
        if not s then
            table.insert(out, string.sub(text, start))
            break
        end
        table.insert(out, string.sub(text, start, s - 1))
        start = e + 1
    end
    return out
end

local function Num(x)
    return type(x) == 'number'
end

----------------------------------------------------------------------------
-- the service
----------------------------------------------------------------------------

local Service = {}
Service.__index = Service

--- env as in bomber/net.lua: me, peers, send, now, seed, chat, fork, wait, loadSettings, saveSettings
function NewService(env)
    local svc = setmetatable({
        env = env,
        rooms = {},         -- host -> announcement
        seen = {},          -- host .. '#' .. rid -> told in chat
        at = nil,           -- the room I am in (as a member)
        host = nil,         -- the room I host (H)
        listeners = {},
        nextListener = 0,
        notice = nil,
        noticeId = 0,
        lastPresence = -100,
        view = nil,         -- the match as I see it
        play = nil,         -- my own field in the current round
        events = {},
        settings = nil,
        looping = false,
    }, Service)
    svc.rng = Rng.New(env.seed or 1)
    -- room numbers stay below 2^24 (FA's numbers are 32-bit floats)
    svc.ridBase = floor(svc:Rand() * 90000) * 100
    return svc
end

function Service.Rand(self) return self.rng:Next() end

function Service.Now(self) return self.env.now() end
function Service.Me(self) return self.env.me() end

function Service.Send(self, payload, names)
    if names ~= nil and table.getn(names) == 0 then return end
    payload.v = VERSION
    local ok, err = pcall(self.env.send, payload, names)
    if not ok then WARN('NuggetsLobby: Block Drop message failed: ' .. tostring(err)) end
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

--- what: 'rooms', 'room' (my room's seats or settings), 'match' (a round starts or ends),
--- 'notice'
function Service.Notify(self, what, extra)
    local list = {}
    for key, fn in self.listeners do table.insert(list, fn) end
    for i = 1, table.getn(list) do
        local ok, err = pcall(list[i], self, what, extra)
        if not ok then WARN('NuggetsLobby: Block Drop window update failed: ' .. tostring(err)) end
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

function Service.Event(self, e)
    table.insert(self.events, e)
    if table.getn(self.events) > 100 then table.remove(self.events, 1) end
end

--- Things that happened in the match since the last call (sounds): 'K' .. seat (out),
--- 'R' .. seat (round won by, 0 nobody), 'M' .. seat (match won by), 'G' (garbage for me).
function Service.TakeEvents(self)
    local list = self.events
    self.events = {}
    return list
end

function Service.Settings(self)
    if self.settings then return self.settings end
    local s = Copy(DEFAULTS)
    if self.env.loadSettings then
        local ok, saved = pcall(self.env.loadSettings)
        if ok and type(saved) == 'table' then
            for key, list in SETTINGS do
                for i = 1, table.getn(list) do
                    if saved[key] == list[i] then s[key] = saved[key] end
                end
            end
        end
    end
    self.settings = s
    return s
end

function Service.SaveSettings(self, s)
    self.settings = Copy(s)
    if self.env.saveSettings then pcall(self.env.saveSettings, Copy(s)) end
end

----------------------------------------------------------------------------
-- hosting: the room
----------------------------------------------------------------------------

local function SeatNames(H)
    local names = {}
    for i = 1, table.getn(H.seats) do table.insert(names, H.seats[i].name) end
    return names
end

-- every human in the room but me: the seated ones and the watchers
local function Members(H, me)
    local list = {}
    for i = 1, table.getn(H.seats) do
        local s = H.seats[i]
        if not s.bot and s.name ~= me and not s.gone then table.insert(list, s.name) end
    end
    for name, _ in H.watchers do table.insert(list, name) end
    return list
end

local function SeatOf(H, name)
    for i = 1, table.getn(H.seats) do
        if H.seats[i].name == name and not H.seats[i].bot then return i end
    end
    return nil
end

local function Playing(H)
    return H.M ~= nil and H.M.phase ~= 'over'
end

function Service.IsHosting(self) return self.host ~= nil end

function Service.Announcement(self, H)
    local ph = 'lobby'
    if Playing(H) then ph = 'play' end
    local watchers = 0
    for name, _ in H.watchers do watchers = watchers + 1 end
    return { t = 'room', rid = H.rid, ph = ph, n = table.getn(H.seats), max = MAX_SEATS,
             names = SeatNames(H), set = Copy(H.set), w = watchers, rd = H.M and H.M.round or 0 }
end

function Service.Announce(self, H, names)
    local a = self:Announcement(H)
    self:Send(a, names)
    if names == nil then
        H.lastAnnounce = self:Now()
        self:OnRoom(self:Me(), a)
    end
end

-- the seats and settings to every member
function Service.SendLobby(self, H)
    local me = self:Me()
    local seats, bots = {}, {}
    for i = 1, table.getn(H.seats) do
        seats[i] = H.seats[i].name
        bots[i] = H.seats[i].bot or ''
    end
    local base = { t = 'lobby', rid = H.rid, seats = seats, bots = bots, set = Copy(H.set),
                   playing = Playing(H) and 1 or 0 }
    for _, name in Members(H, me) do
        local p = Copy(base)
        p.you = SeatOf(H, name) or 0
        self:Send(p, { name })
    end
    self:ApplyLobby(me, base, SeatOf(H, me) or 0)
end

--- Opens a room with me in seat 1.
function Service.OpenRoom(self)
    if self.host then return true end
    if self.at then self:Leave() end
    self.ridBase = self.ridBase + 1
    local H = {
        rid = self.ridBase, seats = { { name = self:Me() } }, watchers = {}, set = Copy(self:Settings()),
        M = nil, missing = {}, lastAnnounce = -100, mid = 0,
    }
    self.host = H
    self.at = { host = self:Me(), rid = H.rid, role = 'play', seat = 1, heard = self:Now(), since = self:Now() }
    self:SendLobby(H)
    self:Announce(H)
    self:Notify('rooms')
    self:Notify('room')
    return true
end

function Service.CloseRoom(self)
    local H = self.host
    if not H then return end
    self:Send({ t = 'gone', rid = H.rid }, nil)
    self.host = nil
    self.at = nil
    self.view = nil
    self.play = nil
    self.rooms[self:Me()] = nil
    self:Notify('rooms')
    self:Notify('room')
end

function Service.SetSetting(self, key, value)
    local H = self.host
    if not H or Playing(H) then return end
    local list = SETTINGS[key]
    if not list then return end
    local ok = false
    for i = 1, table.getn(list) do
        if list[i] == value then ok = true end
    end
    if not ok then return end
    H.set[key] = value
    if key == 'bot' then
        for i = 1, table.getn(H.seats) do
            if H.seats[i].bot then H.seats[i].bot = value end
        end
    end
    self:SaveSettings(H.set)
    self:SendLobby(H)
    self:Announce(H)
end

function Service.StepSetting(self, key, dir)
    local H = self.host
    if not H then return end
    local list = SETTINGS[key]
    if not list then return end
    local index = 1
    for i = 1, table.getn(list) do
        if list[i] == H.set[key] then index = i end
    end
    index = index + dir
    if index < 1 then index = table.getn(list) end
    if index > table.getn(list) then index = 1 end
    self:SetSetting(key, list[index])
end

function Service.AddBot(self)
    local H = self.host
    if not H or Playing(H) or table.getn(H.seats) >= MAX_SEATS then return false end
    local used = {}
    for i = 1, table.getn(H.seats) do used[H.seats[i].name] = true end
    local name = nil
    for i = 1, table.getn(Rules.BOT_NAMES) do
        if not used[Rules.BOT_NAMES[i]] and not name then name = Rules.BOT_NAMES[i] end
    end
    table.insert(H.seats, { name = name or ('Bot ' .. table.getn(H.seats)), bot = H.set.bot })
    self:SendLobby(H)
    self:Announce(H)
    return true
end

--- Takes seat i out (a bot, or a player: they stay as a watcher).
function Service.RemoveSeat(self, i)
    local H = self.host
    if not H or Playing(H) then return end
    local s = H.seats[i]
    if not s or i == 1 then return end
    table.remove(H.seats, i)
    if not s.bot then H.watchers[s.name] = true end
    self:SendLobby(H)
    self:Announce(H)
end

function Service.CanStart(self)
    local H = self.host
    return H ~= nil and not Playing(H) and table.getn(H.seats) >= 2
end

----------------------------------------------------------------------------
-- hosting: the match
----------------------------------------------------------------------------

--- Starts a match with everyone seated.
function Service.Start(self)
    if not self:CanStart() then return false end
    local H = self.host
    local me = self:Me()
    for i = table.getn(H.seats), 1, -1 do
        if H.seats[i].gone then table.remove(H.seats, i) end
    end
    if table.getn(H.seats) < 2 then return false end
    H.mid = H.mid + 1
    local M = { mid = H.mid, round = 0, set = Copy(H.set), seats = {}, wins = {}, names = {}, bots = {} }
    for i = 1, table.getn(H.seats) do
        local s = H.seats[i]
        M.seats[i] = { name = s.name, bot = s.bot, remote = (not s.bot) and s.name ~= me }
        M.wins[i] = 0
        M.names[i] = s.name
        M.bots[i] = s.bot or ''
    end
    H.M = M
    self:NewRound(H)
    self:SendLobby(H)
    self:Announce(H)
    self:StartLoop()
    return true
end

function Service.NewRound(self, H)
    local M = H.M
    local now = self:Now()
    M.round = M.round + 1
    M.seed = floor(self:Rand() * 4000000) + 1
    M.phase = 'countdown'
    M.phaseAt = now
    M.out, M.outOrder, M.boards, M.pieces, M.ver, M.sent, M.lines, M.level = {}, {}, {}, {}, {}, {}, {}, {}
    M.sentVer = {}
    M.roundWinner = nil
    M.winner = nil
    M.ai = {}
    M.gbSeq, M.gbAck, M.gbPending, M.atkTaken = {}, {}, {}, {}
    M.lastSnap = -100
    M.lastFull = -100
    local n = table.getn(M.seats)
    local empty = string.rep('.', Rules.SHOWN * Rules.WIDTH)
    for i = 1, n do
        M.boards[i] = empty
        M.pieces[i] = ''
        M.ver[i] = 1
        M.sent[i] = 0
        M.lines[i] = 0
        M.level[i] = M.set.speed
        M.gbSeq[i] = 0
        M.gbAck[i] = 0
        M.gbPending[i] = {}
        M.atkTaken[i] = 0
        if M.seats[i].bot then
            local game = Rules.NewGame({ mode = 'versus', level = M.set.speed, seed = M.seed, rise = M.set.rise })
            local svc = self
            M.ai[i] = { game = game, bot = Rules.NewBot(game, M.seats[i].bot, function() return svc:Rand() end) }
        end
    end
    local me = self:Me()
    for _, name in Members(H, me) do
        self:Send({ t = 'round', rid = H.rid, mid = M.mid, rd = M.round, seed = M.seed, set = Copy(M.set),
                    nm = M.names, bt = M.bots, you = SeatOf(H, name) or 0, go = COUNTDOWN }, { name })
    end
    self:BeginRound(M.mid, M.round, M.seed, M.set, M.names, M.bots, SeatOf(H, me) or 0, COUNTDOWN)
    self:HostSnapshots(H, true)
end

-- the seats still in the round
local function Alive(M)
    local list = {}
    for i = 1, table.getn(M.seats) do
        if not M.out[i] then table.insert(list, i) end
    end
    return list
end

function Service.KnockOut(self, H, seat)
    local M = H.M
    if not M or M.phase ~= 'play' and M.phase ~= 'countdown' or M.out[seat] then return end
    M.out[seat] = true
    table.insert(M.outOrder, seat)
    M.pieces[seat] = ''
    self:Event('K' .. seat)
    if table.getn(Alive(M)) <= 1 then self:EndRound(H) end
end

function Service.EndRound(self, H)
    local M = H.M
    local alive = Alive(M)
    M.phase = 'roundover'
    M.phaseAt = self:Now()
    M.roundWinner = 0
    if table.getn(alive) == 1 then
        local w = alive[1]
        M.roundWinner = w
        M.wins[w] = M.wins[w] + 1
        if M.wins[w] >= M.set.wins then M.winner = w end
    end
    self:Event('R' .. M.roundWinner)
    if M.winner then self:Event('M' .. M.winner) end
    self:HostSnapshots(H, true)
    self:Notify('match', { phase = 'roundover' })
end

-- garbage from seat `from`: to one of the others still in, at random
function Service.Route(self, H, from, n)
    local M = H.M
    if not M or M.phase ~= 'play' or n <= 0 then return end
    local targets = {}
    for _, i in Alive(M) do
        if i ~= from then table.insert(targets, i) end
    end
    local count = table.getn(targets)
    if count == 0 then return end
    local to = targets[floor(self:Rand() * count) + 1] or targets[1]
    local hole = floor(self:Rand() * Rules.WIDTH) + 1
    if hole > Rules.WIDTH then hole = Rules.WIDTH end
    M.sent[from] = (M.sent[from] or 0) + n
    local seat = M.seats[to]
    if seat.bot then
        M.ai[to].game:AddGarbage(n, hole)
    elseif not seat.remote then
        self:TakeGarbage(M.mid, M.round, n, hole)
    else
        M.gbSeq[to] = M.gbSeq[to] + 1
        local g = { id = M.gbSeq[to], n = n, h = hole, from = from, at = self:Now() }
        table.insert(M.gbPending[to], g)
        self:Send({ t = 'gb', rid = H.rid, mid = M.mid, rd = M.round, id = g.id, n = n, h = hole, from = from },
                  { seat.name })
    end
end

-- garbage a member has not taken yet goes again
function Service.ResendGarbage(self, H, now)
    local M = H.M
    for i = 1, table.getn(M.seats) do
        local list = M.gbPending[i]
        for k = table.getn(list), 1, -1 do
            if list[k].id <= M.gbAck[i] then table.remove(list, k) end
        end
        for k = 1, table.getn(list) do
            local g = list[k]
            if now - g.at >= RESEND then
                g.at = now
                self:Send({ t = 'gb', rid = H.rid, mid = M.mid, rd = M.round, id = g.id, n = g.n, h = g.h, from = g.from },
                          { M.seats[i].name })
            end
        end
    end
end

-- a field from a member (or my own, or a bot's)
function Service.HostState(self, H, seat, p)
    local M = H.M
    if not M or p.mid ~= M.mid or p.rd ~= M.round then return end
    if type(p.b) == 'string' and string.len(p.b) == Rules.SHOWN * Rules.WIDTH and p.b ~= M.boards[seat] then
        M.boards[seat] = p.b
        M.ver[seat] = M.ver[seat] + 1
    end
    if type(p.p) == 'string' and not M.out[seat] then M.pieces[seat] = p.p end
    if Num(p.sn) then M.sent[seat] = math.max(M.sent[seat] or 0, p.sn) end
    if Num(p.ln) then M.lines[seat] = p.ln end
    if Num(p.lv) then M.level[seat] = p.lv end
    if Num(p.gk) and p.gk > M.gbAck[seat] then M.gbAck[seat] = p.gk end
    if p.out == 1 then self:KnockOut(H, seat) end
end

function Service.HostAttack(self, H, seat, p)
    local M = H.M
    if not M or p.mid ~= M.mid or p.rd ~= M.round or not Num(p.id) or not Num(p.n) then return end
    -- only the next one; a later one comes again after the missing one
    if p.id ~= M.atkTaken[seat] + 1 then return end
    M.atkTaken[seat] = p.id
    local n = floor(p.n)
    if n > 0 and n <= 30 then self:Route(H, seat, n) end
end

-- the bots' fields
function Service.HostBots(self, H, dt)
    local M = H.M
    for i = 1, table.getn(M.seats) do
        local ai = M.ai[i]
        if ai and not M.out[i] then
            ai.bot:Update(dt)
            ai.game:Update(dt)
            local n = ai.game:TakeAttack()
            if n > 0 then self:Route(H, i, n) end
            if ai.game.version ~= ai.sentVersion then
                ai.sentVersion = ai.game.version
                local text = Rules.BoardText(ai.game)
                if text ~= M.boards[i] then
                    M.boards[i] = text
                    M.ver[i] = M.ver[i] + 1
                end
            end
            M.pieces[i] = Rules.PieceText(ai.game)
            M.lines[i] = ai.game.lines
            M.level[i] = ai.game.level
            if ai.game.over then self:KnockOut(H, i) end
            -- the round may have ended
            if M.phase ~= 'play' then return end
        end
    end
end

--- One frame of the host's match.
function Service.HostFrame(self, H, dt)
    local M = H.M
    if not M then return end
    local now = self:Now()
    if M.phase == 'countdown' and now - M.phaseAt >= COUNTDOWN then
        M.phase = 'play'
        M.phaseAt = now
        self:HostSnapshots(H, false)
    end
    if M.phase == 'play' then
        self:HostBots(H, dt)
        if M.phase == 'play' then self:ResendGarbage(H, now) end
    elseif M.phase == 'roundover' and now - M.phaseAt >= ROUND_PAUSE then
        if M.winner then
            M.phase = 'over'
            M.phaseAt = now
            self:HostSnapshots(H, true)
            self:Announce(H)
            self:SendLobby(H)
            self:Notify('match', { phase = 'over' })
        else
            self:NewRound(H)
        end
        return
    end
    if now - M.lastSnap >= SNAP_EVERY then self:HostSnapshots(H, false) end
end

local function Flags(M)
    local parts = {}
    for i = 1, table.getn(M.seats) do
        if M.out[i] then parts[i] = '1' else parts[i] = '0' end
    end
    return table.concat(parts)
end

function Service.HostSnapshots(self, H, full)
    local M = H.M
    local now = self:Now()
    if now - M.lastFull >= FULL_EVERY then full = true end
    M.lastSnap = now
    if full then M.lastFull = now end
    local timer = 0
    if M.phase == 'countdown' then timer = COUNTDOWN - (now - M.phaseAt) end
    if M.phase == 'roundover' then timer = ROUND_PAUSE - (now - M.phaseAt) end
    local base = { t = 'snap', rid = H.rid, mid = M.mid, rd = M.round, ph = M.phase,
                   tm = floor(math.max(0, timer) * 100), w = Join(M.wins), o = Flags(M), ko = Join(M.outOrder),
                   sn = Join(M.sent), ln = Join(M.lines), lv = Join(M.level), rw = M.roundWinner, win = M.winner }
    local pieces = {}
    for i = 1, table.getn(M.seats) do
        pieces[i] = M.pieces[i] or ''
        if full or M.sentVer[i] ~= M.ver[i] then
            base['b' .. i] = M.boards[i]
            M.sentVer[i] = M.ver[i]
        end
    end
    base.pc = table.concat(pieces, ';')
    if full then
        base.nm = M.names
        base.bt = M.bots
        base.set = Copy(M.set)
        base.sd = M.seed
    end
    local me = self:Me()
    for _, name in Members(H, me) do
        local p = Copy(base)
        local seat = SeatOf(H, name)
        if seat then
            p.ak = M.atkTaken[seat]
            p.you = seat
        end
        self:Send(p, { name })
    end
    self:ApplySnap(me, base)
end

function Service.HostJoin(self, H, name, want)
    local seat = SeatOf(H, name)
    if seat and H.seats[seat].gone then
        if Playing(H) then want = 'watch' else table.remove(H.seats, seat) seat = nil end
    end
    if want == 'play' and not seat then
        if Playing(H) then
            want = 'watch'
            self:Send({ t = 'info', rid = H.rid, text = 'A match is on: you watch, and get a seat when it ends.' }, { name })
        elseif table.getn(H.seats) >= MAX_SEATS then
            self:Send({ t = 'refused', rid = H.rid, why = 'The room is full.' }, { name })
            return
        else
            table.insert(H.seats, { name = name })
            H.watchers[name] = nil
        end
    end
    if want == 'watch' and not seat then H.watchers[name] = true end
    self:SendLobby(H)
    self:Announce(H)
    if H.M then self:HostSnapshots(H, true) end
end

function Service.HostRemove(self, H, name, why)
    H.watchers[name] = nil
    local seat = SeatOf(H, name)
    if seat then
        if Playing(H) then
            H.seats[seat].gone = true
            self:KnockOut(H, seat)
        else
            table.remove(H.seats, seat)
        end
    end
    if why then self:Send({ t = 'closed', rid = H.rid, why = why }, { name }) end
    self:SendLobby(H)
    self:Announce(H)
end

----------------------------------------------------------------------------
-- being in a room (every member, the host too)
----------------------------------------------------------------------------

function Service.Rooms(self)
    local list = {}
    local me = self:Me()
    for host, r in self.rooms do
        local e = Copy(r)
        e.host = host
        e.mine = host == me
        table.insert(list, e)
    end
    table.sort(list, function(a, b)
        if a.mine ~= b.mine then return a.mine end
        return string.lower(a.host) < string.lower(b.host)
    end)
    return list
end

function Service.OnRoom(self, sender, p)
    if type(p.rid) ~= 'number' or type(p.names) ~= 'table' or type(p.set) ~= 'table' then return end
    local key = sender .. '#' .. p.rid
    local new = not self.seen[key]
    self.seen[key] = true
    self.rooms[sender] = { rid = p.rid, ph = p.ph, n = p.n, max = p.max, names = p.names, set = p.set, w = p.w or 0,
                           rd = p.rd or 0, heard = self:Now() }
    local at = self.at
    if at and at.host == sender and at.rid == p.rid and at.role ~= 'pending' then at.heard = self:Now() end
    if new and sender ~= self:Me() then
        self:Chat('Block Drop: ' .. sender .. ' opened a versus room. Join it in Minigames, Block Drop.')
    end
    self:Notify('rooms')
end

function Service.Join(self, host, watch)
    local r = self.rooms[host]
    if not r or self.host then return false end
    if self.at then self:Leave() end
    local want = 'play'
    if watch then want = 'watch' end
    self.at = { host = host, rid = r.rid, role = 'pending', want = want, since = self:Now(), heard = self:Now(),
                lastJoin = self:Now() }
    self.view = nil
    self.play = nil
    self:Send({ t = 'join', rid = r.rid, as = want }, { host })
    self:Notify('room')
    return true
end

function Service.Leave(self)
    local at = self.at
    if not at then return end
    if self.host then
        self:CloseRoom()
        return
    end
    self:Send({ t = 'leave', rid = at.rid }, { at.host })
    self.at = nil
    self.view = nil
    self.play = nil
    self:Notify('room')
end

--- Asks for a seat (a watcher, while nobody plays).
function Service.Sit(self)
    local at = self.at
    if not at or self.host then return end
    self:Send({ t = 'join', rid = at.rid, as = 'play' }, { at.host })
end

function Service.ApplyLobby(self, sender, p, you)
    local at = self.at
    if not at or at.host ~= sender or at.rid ~= p.rid then return end
    if type(p.seats) ~= 'table' or type(p.set) ~= 'table' then return end
    at.heard = self:Now()
    at.seats = p.seats
    at.bots = p.bots or {}
    at.set = p.set
    at.playing = p.playing == 1
    at.seat = you or 0
    if at.seat > 0 then at.role = 'play' else at.role = 'watch' end
    self:Notify('room')
end

--- My seat in the match I see (0 when watching).
function Service.MySeat(self)
    local V = self.view
    if V and V.you then return V.you end
    return 0
end

----------------------------------------------------------------------------
-- the match as I see it
----------------------------------------------------------------------------

-- a new round: the view, and my own field (seated players)
function Service.BeginRound(self, mid, rd, seed, set, names, bots, you, go)
    local V = self.view
    if not V or V.mid ~= mid then
        V = { mid = mid, wins = {}, out = {}, boards = {}, pieces = {}, sent = {}, lines = {}, level = {}, ko = {} }
        self.view = V
    end
    V.round = rd
    V.phase = 'countdown'
    V.timerEnd = self:Now() + go
    V.names = names
    V.bots = bots
    V.set = set
    V.you = you
    V.out, V.boards, V.pieces, V.ko = {}, {}, {}, {}
    V.roundWinner = nil
    V.winner = nil
    self.play = nil
    if you > 0 then
        -- the field is there (and shows the pieces) from the countdown on; it runs from startAt
        local game = Rules.NewGame({ mode = 'versus', level = set.speed, seed = seed, rise = set.rise })
        self.play = { mid = mid, rd = rd, seed = seed, set = set, startAt = self:Now() + go, game = game,
                      lastSt = -100, lastFullSt = -100, sentVersion = -1, sentPiece = nil, atkSeq = 0, atkAcked = 0,
                      attacks = {}, gbTaken = 0, lastResend = -100 }
    end
    self:StartLoop()
    self:Notify('match', { started = true })
end

function Service.OnRoundMsg(self, sender, p)
    local at = self.at
    if not at or at.host ~= sender or at.rid ~= p.rid then return end
    if not Num(p.mid) or not Num(p.rd) or not Num(p.seed) or type(p.set) ~= 'table' or type(p.nm) ~= 'table' then return end
    at.heard = self:Now()
    local V = self.view
    if V and V.mid == p.mid and V.round == p.rd then return end
    self:BeginRound(p.mid, p.rd, p.seed, p.set, p.nm, p.bt or {}, tonumber(p.you) or 0, tonumber(p.go) or COUNTDOWN)
end

function Service.ApplySnap(self, sender, p)
    local at = self.at
    if not at or at.host ~= sender or at.rid ~= p.rid then return end
    at.heard = self:Now()
    local V = self.view
    if not V or V.mid ~= p.mid or p.rd > (V.round or 0) then
        -- a round I did not hear begin (or joined while a match is on): the full snapshot
        -- has the names, and the seed for a seated player
        if type(p.nm) ~= 'table' then
            self:RequestSync()
            return
        end
        local you = tonumber(p.you) or 0
        if Num(p.sd) and you > 0 and (p.ph == 'countdown' or p.ph == 'play') then
            local go = 0
            if p.ph == 'countdown' then go = (tonumber(p.tm) or 0) / 100 end
            self:BeginRound(p.mid, p.rd, p.sd, p.set or {}, p.nm, p.bt or {}, you, go)
        else
            self.view = { mid = p.mid, round = p.rd, wins = {}, out = {}, boards = {}, pieces = {}, sent = {},
                          lines = {}, level = {}, ko = {}, you = 0 }
            self.play = nil
        end
        V = self.view
    elseif p.rd < V.round then
        return
    end
    if type(p.nm) == 'table' then V.names = p.nm end
    if type(p.bt) == 'table' then V.bots = p.bt end
    if type(p.set) == 'table' then V.set = p.set end
    local before = V.phase
    V.phase = p.ph
    V.timerEnd = self:Now() + (tonumber(p.tm) or 0) / 100
    local wins = Split(p.w, ',')
    for i = 1, table.getn(wins) do V.wins[i] = tonumber(wins[i]) or 0 end
    local flags = p.o or ''
    local was = V.out
    V.out = {}
    for i = 1, string.len(flags) do
        if string.sub(flags, i, i) == '1' then
            V.out[i] = true
            if not was[i] and sender ~= self:Me() then self:Event('K' .. i) end
        end
    end
    V.ko = {}
    for _, s in Split(p.ko, ',') do table.insert(V.ko, tonumber(s)) end
    local sent, lines, level = Split(p.sn, ','), Split(p.ln, ','), Split(p.lv, ',')
    for i = 1, table.getn(sent) do V.sent[i] = tonumber(sent[i]) or 0 end
    for i = 1, table.getn(lines) do V.lines[i] = tonumber(lines[i]) or 0 end
    for i = 1, table.getn(level) do V.level[i] = tonumber(level[i]) or 1 end
    local pieces = Split(p.pc, ';')
    local n = table.getn(V.names or {})
    for i = 1, n do
        V.pieces[i] = Rules.ParsePiece(pieces[i])
        local text = p['b' .. i]
        if type(text) == 'string' then
            local grid = Rules.ParseBoard(text)
            if grid then V.boards[i] = grid end
        end
    end
    V.roundWinner = p.rw
    V.winner = p.win
    if Num(p.ak) and self.play and self.play.mid == p.mid and self.play.rd == p.rd and p.ak > self.play.atkAcked then
        self.play.atkAcked = p.ak
    end
    if before ~= V.phase then
        if sender ~= self:Me() then
            if V.phase == 'roundover' then self:Event('R' .. (V.roundWinner or 0)) end
            if V.winner and (V.phase == 'roundover' or V.phase == 'over') and before ~= 'roundover' then
                self:Event('M' .. V.winner)
            end
        end
        self:Notify('match', { phase = V.phase })
    end
end

function Service.RequestSync(self)
    local at = self.at
    if not at or self.host then return end
    local now = self:Now()
    if now - (at.lastSync or -100) < 1 then return end
    at.lastSync = now
    self:Send({ t = 'sync', rid = at.rid }, { at.host })
end

----------------------------------------------------------------------------
-- my own field
----------------------------------------------------------------------------

--- My field this round (nil when watching, and after the match).
function Service.Game(self)
    local P = self.play
    return P and P.game
end

--- True while my field takes keys: after the countdown, until I am out or the round ends.
function Service.CanPlay(self)
    local P = self.play
    local V = self.view
    return P ~= nil and not P.game.over and self:Now() >= P.startAt and V ~= nil
        and V.phase ~= 'roundover' and V.phase ~= 'over'
end

--- Seconds until my field starts (0 once it runs).
function Service.StartsIn(self)
    local P = self.play
    if not P then return 0 end
    return math.max(0, P.startAt - self:Now())
end

function Service.Press(self, key) if self:CanPlay() then self.play.game:Press(key) end end
function Service.Release(self, key) local g = self:Game() if g then g:Release(key) end end
function Service.ReleaseAll(self) local g = self:Game() if g then g:ReleaseAll() end end
function Service.Rotate(self, d) if self:CanPlay() then return self.play.game:Rotate(d) end return false end
function Service.HardDrop(self) if self:CanPlay() then self.play.game:HardDrop() end end
function Service.Hold(self) if self:CanPlay() then return self.play.game:Hold() end return false end

-- garbage for me (from the host's message, or straight from my own room)
function Service.TakeGarbage(self, mid, rd, n, hole)
    local P = self.play
    if not P or P.mid ~= mid or P.rd ~= rd then return end
    P.game:AddGarbage(n, hole)
    self:Event('G')
end

function Service.OnGarbage(self, sender, p)
    local at = self.at
    local P = self.play
    if not at or at.host ~= sender or at.rid ~= p.rid or not P then return end
    if p.mid ~= P.mid or p.rd ~= P.rd or not Num(p.id) or not Num(p.n) then return end
    -- only the next one (the host sends again what I have not taken)
    if p.id ~= P.gbTaken + 1 then return end
    P.gbTaken = p.id
    self:TakeGarbage(p.mid, p.rd, floor(p.n), floor(tonumber(p.h) or 1))
    -- the host hears it with my next field
    P.lastSt = -100
end

-- what my field sends: attacks (again until taken) and the field itself
function Service.ReportPlay(self, now)
    local P = self.play
    local g = P.game
    local at = self.at
    local H = self.host
    local n = g:TakeAttack()
    if n > 0 then
        P.atkSeq = P.atkSeq + 1
        table.insert(P.attacks, { id = P.atkSeq, n = n })
        P.lastResend = -100
    end
    local seat = self:MySeat()
    if H then
        -- my own room: straight in
        for _, a in P.attacks do self:HostAttack(H, seat, { mid = P.mid, rd = P.rd, id = a.id, n = a.n }) end
        P.attacks = {}
    else
        for k = table.getn(P.attacks), 1, -1 do
            if P.attacks[k].id <= P.atkAcked then table.remove(P.attacks, k) end
        end
        if table.getn(P.attacks) > 0 and now - P.lastResend >= RESEND then
            P.lastResend = now
            for _, a in P.attacks do
                self:Send({ t = 'atk', rid = at.rid, mid = P.mid, rd = P.rd, id = a.id, n = a.n }, { at.host })
            end
        end
    end
    local piece = Rules.PieceText(g)
    local changed = g.version ~= P.sentVersion or piece ~= P.sentPiece
    local due = (changed and now - P.lastSt >= ST_EVERY) or now - P.lastSt >= ST_KEEP
    if not due then return end
    P.lastSt = now
    local st = { t = 'st', rid = at.rid, mid = P.mid, rd = P.rd, p = piece, sn = g.sent, ln = g.lines, lv = g.level,
                 gk = P.gbTaken }
    if g.version ~= P.sentVersion or now - P.lastFullSt >= ST_KEEP then
        st.b = Rules.BoardText(g)
        P.sentVersion = g.version
        P.lastFullSt = now
    end
    P.sentPiece = piece
    if g.over then st.out = 1 end
    if H then
        self:HostState(H, seat, st)
    else
        self:Send(st, { at.host })
    end
end

--- One frame of my field.
function Service.PlayFrame(self, dt)
    local P = self.play
    local V = self.view
    if not P or not V or V.mid ~= P.mid or V.round ~= P.rd then return end
    local now = self:Now()
    -- the round goes on while the host says so; my field stops when it is over
    if V.phase == 'play' or V.phase == 'countdown' then
        if now >= P.startAt and not P.game.over then P.game:Update(dt) end
        self:ReportPlay(now)
    end
end

-- a thread runs the fields every frame while there is a match (the window may be closed)
function Service.StartLoop(self)
    if not self.env.fork or self.looping then return end
    self.looping = true
    local svc = self
    self.env.fork(function()
        local last = svc:Now()
        while (svc.host and svc.host.M and svc.host.M.phase ~= 'over') or svc.play do
            local now = svc:Now()
            local dt = now - last
            last = now
            local ok, err = pcall(svc.Frame, svc, dt)
            if not ok then WARN('NuggetsLobby: Block Drop failed: ' .. tostring(err)) end
            svc.env.wait()
        end
        svc.looping = false
    end)
end

function Service.Frame(self, dt)
    if dt > 0.25 then dt = 0.25 end
    if dt < 0 then dt = 0 end
    self:PlayFrame(dt)
    local H = self.host
    if H and H.M then self:HostFrame(H, dt) end
    -- a finished round: my field is done
    local V = self.view
    local P = self.play
    if P and V and (V.mid ~= P.mid or V.round ~= P.rd or V.phase == 'over') then self.play = nil end
end

----------------------------------------------------------------------------
-- messages and time
----------------------------------------------------------------------------

function Service.Receive(self, sender, p)
    if type(sender) ~= 'string' or type(p) ~= 'table' or type(p.t) ~= 'string' then return end
    if p.v ~= VERSION then return end
    local me = self:Me()
    if sender == me then return end
    local kind = p.t
    local H = self.host
    local at = self.at

    if kind == 'list' then
        if H then self:Announce(H, { sender }) end
        return
    end
    if type(p.rid) ~= 'number' then return end
    if kind == 'room' then
        self:OnRoom(sender, p)
    elseif kind == 'gone' then
        local r = self.rooms[sender]
        if r and r.rid == p.rid then
            self.rooms[sender] = nil
            self:Notify('rooms')
        end
        if at and at.host == sender and at.rid == p.rid then
            self.at = nil
            self.view = nil
            self.play = nil
            self:Notice(sender .. ' closed the room.')
            self:Notify('room')
        end
    elseif kind == 'lobby' then
        if at and at.host == sender then self:ApplyLobby(sender, p, tonumber(p.you) or 0) end
    elseif kind == 'round' then
        self:OnRoundMsg(sender, p)
    elseif kind == 'snap' then
        self:ApplySnap(sender, p)
    elseif kind == 'gb' then
        self:OnGarbage(sender, p)
    elseif kind == 'closed' or kind == 'refused' then
        if at and at.host == sender and (at.rid == p.rid or at.role == 'pending') then
            self.at = nil
            self.view = nil
            self.play = nil
            local why = 'You left the room.'
            if type(p.why) == 'string' then why = p.why end
            self:Notice(sender .. "'s room: " .. why)
            self:Notify('room')
        end
    elseif kind == 'info' then
        if at and at.host == sender and type(p.text) == 'string' then self:Notice(p.text) end
    elseif H and p.rid == H.rid then
        local seat = SeatOf(H, sender)
        if kind == 'join' then
            local want = 'play'
            if p.as == 'watch' then want = 'watch' end
            self:HostJoin(H, sender, want)
        elseif kind == 'leave' then
            self:HostRemove(H, sender, nil)
        elseif kind == 'st' then
            if seat then self:HostState(H, seat, p) end
        elseif kind == 'atk' then
            if seat then self:HostAttack(H, seat, p) end
        elseif kind == 'sync' then
            if H.M then self:HostSnapshots(H, true) end
        end
    elseif kind == 'join' then
        self:Send({ t = 'refused', rid = p.rid, why = 'That room is closed.' }, { sender })
    end
end

function Service.RequestRooms(self)
    self:Send({ t = 'list' }, nil)
end

function Service.CheckPresence(self, now)
    local peers = self:PeerSet()
    local me = self:Me()
    local changed = false
    for host, r in self.rooms do
        if host ~= me and (not peers[host] or now - r.heard > ROOM_TIMEOUT) then
            self.rooms[host] = nil
            changed = true
        end
    end
    if changed then self:Notify('rooms') end
    local at = self.at
    if at and at.host ~= me then
        if not peers[at.host] then
            at.missing = at.missing or now
            if now - at.missing >= GRACE then
                self.at = nil
                self.view = nil
                self.play = nil
                self:Notice(at.host .. ' left the lobby, so the room closed.')
                self:Notify('room')
                return
            end
        else
            at.missing = nil
        end
        if at.role == 'pending' and now - at.since > JOIN_TIMEOUT then
            self.at = nil
            self:Notice(at.host .. "'s room did not answer.")
            self:Notify('room')
        elseif at.role == 'pending' and now - (at.lastJoin or 0) >= 1.5 then
            at.lastJoin = now
            self:Send({ t = 'join', rid = at.rid, as = at.want }, { at.host })
        elseif at.role ~= 'pending' and now - at.heard > ROOM_TIMEOUT then
            self.at = nil
            self.view = nil
            self.play = nil
            self:Notice('Lost contact with ' .. at.host .. "'s room.")
            self:Notify('room')
        end
    end
    local H = self.host
    if H then
        local names = Members(H, me)
        for i = 1, table.getn(names) do
            local name = names[i]
            if peers[name] then
                H.missing[name] = nil
            else
                H.missing[name] = H.missing[name] or now
                if now - H.missing[name] >= GRACE then
                    H.missing[name] = nil
                    self:HostRemove(H, name, nil)
                end
            end
        end
    end
end

--- About ten times a second.
function Service.Tick(self)
    local now = self:Now()
    if now - self.lastPresence >= 1 then
        self.lastPresence = now
        self:CheckPresence(now)
    end
    local H = self.host
    if H then
        if now - H.lastAnnounce >= ANNOUNCE_EVERY then self:Announce(H) end
        -- a finished match: its end again now and then, for a member who missed it
        if H.M and H.M.phase == 'over' and now - H.M.lastSnap >= FULL_EVERY then self:HostSnapshots(H, true) end
    end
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

local PREF_SETTINGS = 'NuggetsLobby_BlockDropVersus_v1'

local function LobbyEnv()
    local Prefs = import('/lua/user/prefs.lua')
    return {
        me = function()
            local name = LobbyCall('NuggetsLobby_MyName')
            if type(name) == 'string' and name ~= '' then return name end
            return 'You'
        end,
        peers = function()
            local list = LobbyCall('NuggetsLobby_GamePeers', 'blocks') or {}
            local names = {}
            for i = 1, table.getn(list) do table.insert(names, list[i].name) end
            return names
        end,
        send = function(payload, names) LobbyCall('NuggetsLobby_SendGame', 'blocks', payload, names) end,
        now = function() return CurrentTime() end,
        seed = CurrentTime() * 1000 + math.random(1, 1000000),
        chat = function(text) LobbyCall('NuggetsLobby_Chat', text) end,
        fork = function(fn) ForkThread(fn) end,
        wait = function() WaitFrames(1) end,
        loadSettings = function() return Prefs.GetFromCurrentProfile(PREF_SETTINGS) end,
        saveSettings = function(s)
            Prefs.SetToCurrentProfile(PREF_SETTINGS, s)
            SavePreferences()
        end,
    }
end

local current = { gui = nil, svc = nil }

--- The service of the lobby that is open now (nil when there is none).
function Get()
    local gui = LobbyCall('NuggetsLobby_GUI')
    if not gui or IsDestroyed(gui) then return nil end
    if current.gui == gui and current.svc then return current.svc end
    local svc = NewService(LobbyEnv())
    current = { gui = gui, svc = svc }
    ForkThread(function()
        while current.svc == svc and not IsDestroyed(gui) do
            local ok, err = pcall(svc.Tick, svc)
            if not ok then WARN('NuggetsLobby: Block Drop tick failed: ' .. tostring(err)) end
            WaitSeconds(0.1)
        end
    end)
    svc:RequestRooms()
    -- the window opens by itself when a match starts
    svc:Listen(function(s, what, extra)
        local ok, err = pcall(function() import(ROOT .. 'blocks/view.lua').OnService(s, what, extra) end)
        if not ok then WARN('NuggetsLobby: Block Drop window failed: ' .. tostring(err)) end
    end)
    return svc
end

--- Called by the lobby for every Block Drop message.
function Receive(sender, payload)
    local svc = Get()
    if svc then svc:Receive(sender, payload) end
end
