-- Nuggets custom lobby: Blast Arena rooms.
--
-- One player hosts a room; the others play or watch through the host. The host's copy runs
-- the match (rules.lua Match) and sends every member the moving parts about 12 times a
-- second. Each player moves their own commander on their own copy, so moving feels instant,
-- and tells the host where it is; bombs, blasts, pickups and deaths are the host's.
--
-- Messages (lobby message NuggetsGame with Game = 'bomber', field t; every message carries v
-- and, except list, the room id rid):
--   host -> everyone here   room   announcement: phase, seated names, settings (every 5 s)
--                           gone   the room closed
--   host -> a member        lobby  the seats and settings while nobody plays
--                           snap   the match (rules.Snapshot); with `info` and `map` when the
--                                  round or the arena changed, or every 2 s
--                           closed you were taken out of the room; refused (a join)
--   member -> host          join { as = 'play' | 'watch' }, leave
--                           pos  { rd, fx, fy, tx, ty, pt, d, m }: where my commander is (round,
--                                  the cells it goes from and to, how far, facing, moving)
--                           act  { k = 'bomb' | 'trap' | 'kick', x, y, d }
--                           sync the whole match again (a snapshot went missing)
--   anyone -> everyone      list   hosts answer with their room
--
-- No UI here: view.lua and the Minigames window read the service and call it.

local ROOT = string.gsub(__moduleinfo.name, 'bomber/[^/]*$', '')
local Rules = import(ROOT .. 'bomber/rules.lua')
local Rng = import(ROOT .. 'rng.lua')

VERSION        = 1
MAX_SEATS      = 8
ANNOUNCE_EVERY = 5
ROOM_TIMEOUT   = 16
GRACE          = 4
JOIN_TIMEOUT   = 8
SNAP_EVERY     = 0.08
FULL_EVERY     = 2
POS_EVERY      = 0.066
STEP           = 1 / 30
NOTICE_TIME    = 6
PENDING_BOMB   = 0.7    -- a bomb I dropped shows this long before the host's copy has it

SETTINGS = {
    wins  = { 1, 2, 3, 4, 5 },
    time  = { 60, 90, 120, 150, 180 },
    items = { 'few', 'normal', 'many' },
    bot   = { 'easy', 'normal', 'hard' },
}
DEFAULTS = { wins = 3, time = 120, items = 'normal', bot = 'normal' }

-- one colour per seat
COLORS = { 'red', 'blue', 'green', 'yellow', 'orange', 'purple', 'cyan', 'pink' }

local floor = math.floor

local function Copy(t)
    local out = {}
    for k, v in t do out[k] = v end
    return out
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

----------------------------------------------------------------------------
-- the service
----------------------------------------------------------------------------

local Service = {}
Service.__index = Service

--- env as in chess/net.lua: me, peers, send, now, seed, chat, fork, wait, loadSettings, saveSettings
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
        world = nil,        -- the match as I see it
        want = 0,           -- the direction I hold
        lastPos = -100,
        settings = nil,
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
    if not ok then WARN('NuggetsLobby: Blast Arena message failed: ' .. tostring(err)) end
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

--- what: 'rooms', 'room' (my room's seats or settings), 'match' (a new round, the end),
--- 'notice'
function Service.Notify(self, what, extra)
    local list = {}
    for key, fn in self.listeners do table.insert(list, fn) end
    for i = 1, table.getn(list) do
        local ok, err = pcall(list[i], self, what, extra)
        if not ok then WARN('NuggetsLobby: Blast Arena window update failed: ' .. tostring(err)) end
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
-- hosting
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

function Service.IsHosting(self) return self.host ~= nil end

function Service.Announcement(self, H)
    local playing = H.M ~= nil and H.M.phase ~= 'over'
    local ph = 'lobby'
    if playing then ph = 'play' end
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
                   playing = (H.M ~= nil and H.M.phase ~= 'over') and 1 or 0 }
    for _, name in Members(H, me) do
        local p = Copy(base)
        p.you = SeatOf(H, name) or 0
        self:Send(p, { name })
    end
    -- my own view of it
    self:ApplyLobby(me, base, SeatOf(H, me) or 0)
end

--- Opens a room with me in seat 1. Returns true, or false and why.
function Service.OpenRoom(self)
    if self.host then return true end
    if self.at then self:Leave() end
    self.ridBase = self.ridBase + 1
    local H = {
        rid = self.ridBase, seats = { { name = self:Me() } }, watchers = {}, set = Copy(self:Settings()),
        M = nil, missing = {}, sentMap = {}, lastFull = {}, lastSnap = 0, lastAnnounce = -100,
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
    self.world = nil
    self.rooms[self:Me()] = nil
    self:Notify('rooms')
    self:Notify('room')
end

function Service.SetSetting(self, key, value)
    local H = self.host
    if not H or (H.M and H.M.phase ~= 'over') then return end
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
    if not H or (H.M and H.M.phase ~= 'over') or table.getn(H.seats) >= MAX_SEATS then return false end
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
    if not H or (H.M and H.M.phase ~= 'over') then return end
    local s = H.seats[i]
    if not s or i == 1 then return end
    table.remove(H.seats, i)
    if not s.bot then
        H.watchers[s.name] = true
    end
    self:SendLobby(H)
    self:Announce(H)
end

function Service.CanStart(self)
    local H = self.host
    return H ~= nil and (H.M == nil or H.M.phase == 'over') and table.getn(H.seats) >= 2
end

--- Starts a match with everyone seated.
function Service.Start(self)
    if not self:CanStart() then return false end
    local H = self.host
    local me = self:Me()
    -- players who left since the last match
    for i = table.getn(H.seats), 1, -1 do
        if H.seats[i].gone then table.remove(H.seats, i) end
    end
    if table.getn(H.seats) < 2 then return false end
    local seats = {}
    for i = 1, table.getn(H.seats) do
        local s = H.seats[i]
        seats[i] = { name = s.name, bot = s.bot, remote = (not s.bot) and s.name ~= me }
    end
    local svc = self
    H.mid = (H.mid or 0) + 1
    H.M = Rules.NewMatch(seats, Copy(H.set), function() return svc:Rand() end)
    H.M:StartRound()
    H.sentMap = {}
    H.lastFull = {}
    H.lastStep = self:Now()
    H.acc = 0
    self:SendLobby(H)
    self:Announce(H)
    self:HostSnapshots(H, true)
    self:StartLoop(H)
    self:Notify('match', { started = true })
    return true
end

-- the host's match runs every frame in a thread of its own
function Service.StartLoop(self, H)
    if not self.env.fork then return end
    if H.loop then return end
    H.loop = true
    local svc = self
    self.env.fork(function()
        while svc.host == H and H.M ~= nil do
            local ok, err = pcall(svc.HostFrame, svc, H)
            if not ok then
                WARN('NuggetsLobby: Blast Arena host failed: ' .. tostring(err))
            end
            -- a finished match needs no more frames (its last snapshot went out)
            if H.M == nil or H.M.phase == 'over' then break end
            svc.env.wait()
        end
        H.loop = false
    end)
end

--- One frame of the host's match: fixed steps for the time gone, then the snapshots.
function Service.HostFrame(self, H)
    local M = H.M
    if not M then return end
    local now = self:Now()
    local dt = now - (H.lastStep or now)
    H.lastStep = now
    if dt > 0.25 then dt = 0.25 end
    H.acc = (H.acc or 0) + dt
    local round, phase = M.round, M.phase
    -- my own commander
    local mySeat = SeatOf(H, self:Me())
    if mySeat and M.players[mySeat] then M.players[mySeat].want = self.want end
    while H.acc >= STEP do
        H.acc = H.acc - STEP
        M:Step(STEP)
    end
    if now - H.lastSnap >= SNAP_EVERY or M.round ~= round or M.phase ~= phase then
        self:HostSnapshots(H, M.round ~= round)
    end
    if M.phase ~= phase then
        self:Notify('match', { phase = M.phase })
        if M.phase == 'over' then
            self:Announce(H)
            self:SendLobby(H)
        end
    end
end

function Service.HostSnapshots(self, H, newRound)
    local M = H.M
    local now = self:Now()
    H.lastSnap = now
    H.seq = (H.seq or 0) + 1
    local base = Rules.Snapshot(M, 0)
    base.t = 'snap'
    base.rid = H.rid
    base.seq = H.seq
    base.mid = H.mid
    M.events = {}
    local me = self:Me()
    local mapText = nil
    local info = nil
    local function Full(name)
        if newRound or H.sentMap[name] ~= M.mapVersion or now - (H.lastFull[name] or -100) >= FULL_EVERY then
            mapText = mapText or Rules.MapText(M)
            if not info then
                info = Rules.RoundInfo(M)
                info.mid = H.mid
            end
            H.sentMap[name] = M.mapVersion
            H.lastFull[name] = now
            return true
        end
        return false
    end
    for _, name in Members(H, me) do
        local p = Copy(base)
        local seat = SeatOf(H, name) or 0
        if seat > 0 then p.mi = Rules.MinesOf(M, seat) end
        if Full(name) then
            p.map = mapText
            p.info = info
        end
        self:Send(p, { name })
    end
    -- my own copy
    local own = Copy(base)
    local mySeat = SeatOf(H, me) or 0
    if mySeat > 0 then own.mi = Rules.MinesOf(M, mySeat) end
    if Full(me) then
        own.map = mapText
        own.info = info
    end
    self:ApplySnap(me, own)
end

-- a member's commander
function Service.HostPos(self, H, name, p)
    local seat = SeatOf(H, name)
    if not seat or not H.M then return end
    local num = function(x) return type(x) == 'number' end
    if not (num(p.fx) and num(p.fy) and num(p.tx) and num(p.ty) and num(p.pt) and num(p.d)) then return end
    if p.d < 1 or p.d > 4 or p.pt < 0 or p.pt > 1 then return end
    if p.rd ~= nil and p.rd ~= H.M.round then return end
    H.M:Report(seat, p.d, p.m == 1, p.fx, p.fy, p.tx, p.ty, p.pt)
end

function Service.HostAct(self, H, name, p)
    local seat = SeatOf(H, name)
    if not seat or not H.M then return end
    if p.k == 'bomb' then
        H.M:Drop(seat, p.x, p.y, false)
    elseif p.k == 'trap' then
        H.M:Drop(seat, p.x, p.y, true)
    elseif p.k == 'kick' then
        H.M:Kick(seat, p.x, p.y, p.d)
    end
end

function Service.HostJoin(self, H, name, want)
    local playing = H.M ~= nil and H.M.phase ~= 'over'
    local seat = SeatOf(H, name)
    if seat and H.seats[seat].gone then
        -- back after leaving: a new seat once the match is over
        if playing then want = 'watch' else table.remove(H.seats, seat) seat = nil end
    end
    if want == 'play' and not seat then
        if playing then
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
    if H.M then
        H.sentMap[name] = nil
        self:HostSnapshots(H, false)
    end
end

function Service.HostRemove(self, H, name, why)
    H.watchers[name] = nil
    local seat = SeatOf(H, name)
    if seat then
        if H.M and H.M.phase ~= 'over' then
            H.seats[seat].gone = true
            H.M:Leave(seat)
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
    local r = { rid = p.rid, ph = p.ph, n = p.n, max = p.max, names = p.names, set = p.set, w = p.w or 0,
                rd = p.rd or 0, heard = self:Now() }
    self.rooms[sender] = r
    -- the room I am in is still there
    local at = self.at
    if at and at.host == sender and at.rid == p.rid and at.role ~= 'pending' then at.heard = self:Now() end
    if new and sender ~= self:Me() then
        self:Chat('Blast Arena: ' .. sender .. ' opened a room. Join it in Minigames, Blast Arena.')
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
    self.world = nil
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
    self.world = nil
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

----------------------------------------------------------------------------
-- the match as I see it (the world), and my own commander in it
----------------------------------------------------------------------------

local function ParsePlayers(text)
    local list = {}
    local rows = Split(text, ';')
    for k = 1, table.getn(rows) do
        local f = Split(rows[k], ',')
        if table.getn(f) >= 14 then
            local flags = tonumber(f[7]) or 0
            local function Bit(v)
                return floor(flags / v) - floor(flags / (v * 2)) * 2 == 1
            end
            local P = {
                fx = tonumber(f[1]), fy = tonumber(f[2]), tx = tonumber(f[3]), ty = tonumber(f[4]),
                t = (tonumber(f[5]) or 0) / 100, dir = tonumber(f[6]) or 2,
                alive = Bit(1), moving = Bit(2), shield = Bit(4), grace = Bit(8), kick = Bit(16), left = Bit(32),
                pierce = Bit(64),
                bombs = tonumber(f[8]), fire = tonumber(f[9]), sp = tonumber(f[10]), traps = tonumber(f[11]),
                wins = tonumber(f[12]) or 0, curse = f[13], curseLeft = (tonumber(f[14]) or 0) / 100,
            }
            if P.curse == '-' then P.curse = nil end
            P.x = P.fx + (P.tx - P.fx) * P.t
            P.y = P.fy + (P.ty - P.fy) * P.t
            list[k] = P
        end
    end
    return list
end

local function ParseBombs(text)
    local list = {}
    local rows = Split(text, ';')
    for k = 1, table.getn(rows) do
        local f = Split(rows[k], ',')
        if table.getn(f) >= 6 then
            table.insert(list, { x = tonumber(f[1]), y = tonumber(f[2]), off = (tonumber(f[3]) or 0) / 100,
                                 slide = tonumber(f[4]) or 0, timer = (tonumber(f[5]) or 0) / 100, owner = tonumber(f[6]) })
        end
    end
    return list
end

-- the arena from the host's map text
local function ApplyMap(W, text)
    W.grid, W.items, W.burn = {}, {}, {}
    for i = 1, string.len(text) do
        local c = string.sub(text, i, i)
        if c == Rules.HARD or c == Rules.SOFT then
            W.grid[i] = c
        else
            W.grid[i] = Rules.FLOOR
            if c == '~' then W.burn[i] = true elseif c ~= Rules.FLOOR then W.items[i] = c end
        end
    end
end

function Service.ApplySnap(self, sender, p)
    local at = self.at
    if not at or at.host ~= sender or at.rid ~= p.rid then return end
    at.heard = self:Now()
    local W = self.world
    if p.info and type(p.info) == 'table' then
        if not W or W.round ~= p.info.rd or W.mid ~= p.info.mid then
            W = { round = p.info.rd, seq = 0, mapVersion = -1, pending = {}, bombs = {}, flames = {}, players = {},
                  grid = {}, items = {}, burn = {}, events = {}, me = nil }
            self.world = W
        end
        W.mid = p.info.mid
        W.W, W.H, W.theme, W.layout = p.info.w, p.info.h, p.info.th, p.info.lay
        W.names, W.bots, W.winsNeeded = p.info.names, p.info.bots, p.info.wins
    end
    if not W or not W.W or (p.mid ~= nil and W.mid ~= p.mid) then
        -- no arena yet, or that of an older match: ask for it
        self:RequestSync()
        return
    end
    if type(p.seq) == 'number' and p.seq <= W.seq then return end
    W.seq = p.seq or W.seq
    W.received = self:Now()
    if p.map and type(p.map) == 'string' and string.len(p.map) == W.W * W.H then
        ApplyMap(W, p.map)
        W.mapVersion = p.mv
    elseif p.mv ~= W.mapVersion then
        self:RequestSync()
    end
    local before = W.phase
    W.phase = p.ph
    W.timer = (p.tm or 0) / 100
    W.timeLeft = (p.tl or 0) / 100
    W.sudden = p.sd == 1
    W.roundWinner = p.rw
    W.winner = p.win
    W.players = ParsePlayers(p.p)
    W.bombs = ParseBombs(p.b)
    W.flames = {}
    for _, item in Split(p.f, ',') do
        local i = tonumber(string.sub(item, 1, -2))
        if i then W.flames[i] = string.sub(item, -1) end
    end
    W.mines = {}
    for _, item in Split(p.mi, ',') do
        local i = tonumber(item)
        if i then W.mines[i] = true end
    end
    W.falls = {}
    for _, item in Split(p.fa, ',') do
        local i = tonumber(item)
        if i then W.falls[i] = true end
    end
    for _, e in Split(p.ev, ',') do table.insert(W.events, e) end
    -- nobody took them (no window): keep the newest only
    if table.getn(W.events) > 200 then W.events = {} end
    -- pending bombs the host has now
    for k = table.getn(W.pending), 1, -1 do
        local pb = W.pending[k]
        if Rules.BombAt(W, pb.x, pb.y) or self:Now() - pb.at > PENDING_BOMB then table.remove(W.pending, k) end
    end
    self:SyncMe(W)
    if before ~= W.phase then self:Notify('match', { phase = W.phase }) end
end

function Service.RequestSync(self)
    local at = self.at
    if not at or self.host then return end
    local now = self:Now()
    if now - (at.lastSync or -100) < 1 then return end
    at.lastSync = now
    self:Send({ t = 'sync', rid = at.rid }, { at.host })
end

--- My seat in the match I see (0 when watching).
function Service.MySeat(self)
    local at = self.at
    if not at then return 0 end
    if self.host then return SeatOf(self.host, self:Me()) or 0 end
    return at.seat or 0
end

-- my commander: moved here (or, for the host, the match's own)
function Service.SyncMe(self, W)
    local seat = self:MySeat()
    if seat == 0 or not W.players[seat] then
        W.me = nil
        return
    end
    if self.host and self.host.M then
        W.me = self.host.M.players[seat]
        return
    end
    local S = W.players[seat]
    local me = W.me
    local fresh = me == nil or me.round ~= W.round or not S.alive or W.phase == 'countdown'
    if not fresh and S.alive and me then
        -- far from where the host has me: the host knows better
        if math.abs(me.x - S.x) + math.abs(me.y - S.y) > 3 then fresh = true end
    end
    if fresh then
        me = { round = W.round, dir = S.dir }
        Rules.Place(me, S.fx, S.fy)
        if S.moving then
            me.tx, me.ty, me.t, me.moving = S.tx, S.ty, S.t, true
        end
        W.me = me
    end
    -- what the host says about my powers
    me.alive = S.alive
    me.sp, me.kick, me.curse, me.bombs, me.fire, me.traps = S.sp, S.kick, S.curse, S.bombs, S.fire, S.traps
    me.pierce = S.pierce
    me.shield = S.shield
end

--- The direction I hold (0 for none), from the window's keys.
function Service.SetWant(self, dir)
    self.want = dir or 0
end

--- Every frame of the window: my commander moves, and the host hears where it is.
function Service.ClientFrame(self, dt)
    local W = self.world
    if not W or self.host then return end
    local me = W.me
    if not me or not me.alive or W.phase ~= 'play' and W.phase ~= 'ending' then return end
    local kx, ky, kd = Rules.Move(W, me, dt, self.want)
    if kx then self:Act('kick', kx, ky, kd) end
    local now = self:Now()
    if now - self.lastPos >= POS_EVERY then
        self.lastPos = now
        local m = 0
        if me.moving then m = 1 end
        self:Send({ t = 'pos', rid = self.at.rid, rd = W.round, fx = me.fx, fy = me.fy, tx = me.tx, ty = me.ty,
                    pt = floor(me.t * 100 + 0.5) / 100, d = me.dir or 2, m = m }, { self.at.host })
    end
end

function Service.Act(self, kind, x, y, d)
    local at = self.at
    if not at then return end
    if self.host then
        local H = self.host
        local seat = SeatOf(H, self:Me())
        if not seat or not H.M then return end
        if kind == 'bomb' then H.M:Drop(seat, x, y, false)
        elseif kind == 'trap' then H.M:Drop(seat, x, y, true)
        elseif kind == 'kick' then H.M:Kick(seat, x, y, d) end
        return
    end
    self:Send({ t = 'act', rid = at.rid, k = kind, x = x, y = y, d = d }, { at.host })
end

--- Drops a bomb (or a trap bomb) where my commander stands. True when it looks allowed
--- (the host has the last word).
function Service.Drop(self, trap)
    local W = self.world
    if not W or not W.me or not W.me.alive or W.phase ~= 'play' then return false end
    local x, y = Rules.TileOf(W.me)
    if trap then
        if (W.me.traps or 0) <= 0 then return false end
        self:Act('trap', x, y)
        return true
    end
    if Rules.BombAt(W, x, y) or W.me.curse == 'nobomb' then return false end
    local mine = 0
    for k = 1, table.getn(W.bombs) do
        if W.bombs[k].owner == self:MySeat() then mine = mine + 1 end
    end
    if mine + table.getn(W.pending or {}) >= (W.me.bombs or 1) then return false end
    if not self.host then
        -- shown at once; the host's bomb replaces it
        table.insert(W.pending, { x = x, y = y, at = self:Now() })
    end
    self:Act('bomb', x, y)
    return true
end

--- Events since the window last looked (sounds): list of event strings.
function Service.TakeEvents(self)
    local W = self.world
    if not W then return {} end
    local list = W.events
    W.events = {}
    return list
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
            self.world = nil
            self:Notice(sender .. ' closed the room.')
            self:Notify('room')
        end
    elseif kind == 'lobby' then
        if at and at.host == sender then self:ApplyLobby(sender, p, tonumber(p.you) or 0) end
    elseif kind == 'snap' then
        self:ApplySnap(sender, p)
    elseif kind == 'closed' or kind == 'refused' then
        if at and at.host == sender and (at.rid == p.rid or at.role == 'pending') then
            self.at = nil
            self.world = nil
            local why = 'You left the room.'
            if type(p.why) == 'string' then why = p.why end
            self:Notice(sender .. "'s room: " .. why)
            self:Notify('room')
        end
    elseif kind == 'info' then
        if at and at.host == sender and type(p.text) == 'string' then self:Notice(p.text) end
    elseif H and p.rid == H.rid then
        if kind == 'join' then
            local want = 'play'
            if p.as == 'watch' then want = 'watch' end
            self:HostJoin(H, sender, want)
        elseif kind == 'leave' then
            self:HostRemove(H, sender, nil)
        elseif kind == 'pos' then
            self:HostPos(H, sender, p)
        elseif kind == 'act' then
            self:HostAct(H, sender, p)
        elseif kind == 'sync' then
            H.sentMap[sender] = nil
            H.lastFull[sender] = nil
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
                self.world = nil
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
            -- asked again, in case the first one went missing
            at.lastJoin = now
            self:Send({ t = 'join', rid = at.rid, as = at.want }, { at.host })
        elseif at.role ~= 'pending' and now - at.heard > ROOM_TIMEOUT then
            self.at = nil
            self.world = nil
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
        -- the lobby screen keeps going without a match thread (tests drive HostFrame)
        if H.M and not self.env.fork then self:HostFrame(H) end
        -- a finished match: its end again now and then, for a member who missed it
        if H.M and H.M.phase == 'over' and now - H.lastSnap >= FULL_EVERY then self:HostSnapshots(H, false) end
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

local PREF_SETTINGS = 'NuggetsLobby_BlastArena_v1'

local function LobbyEnv()
    local Prefs = import('/lua/user/prefs.lua')
    return {
        me = function()
            local name = LobbyCall('NuggetsLobby_MyName')
            if type(name) == 'string' and name ~= '' then return name end
            return 'You'
        end,
        peers = function()
            local list = LobbyCall('NuggetsLobby_GamePeers', 'bomber') or {}
            local names = {}
            for i = 1, table.getn(list) do table.insert(names, list[i].name) end
            return names
        end,
        send = function(payload, names) LobbyCall('NuggetsLobby_SendGame', 'bomber', payload, names) end,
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
            if not ok then WARN('NuggetsLobby: Blast Arena tick failed: ' .. tostring(err)) end
            WaitSeconds(0.1)
        end
    end)
    svc:RequestRooms()
    -- the window opens by itself when a match starts
    svc:Listen(function(s, what, extra)
        local ok, err = pcall(function() import(ROOT .. 'bomber/view.lua').OnService(s, what, extra) end)
        if not ok then WARN('NuggetsLobby: Blast Arena window failed: ' .. tostring(err)) end
    end)
    return svc
end

--- Called by the lobby for every Blast Arena message.
function Receive(sender, payload)
    local svc = Get()
    if svc then svc:Receive(sender, payload) end
end
