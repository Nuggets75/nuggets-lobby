-- Nuggets custom lobby: chess games between players here, against the computer, and
-- watching other players' games.
--
-- Two players run their game between themselves: each one's copy keeps the whole game and
-- checks every move it gets. Moves carry the mover's clock, so both copies show the same time.
--
-- Messages (lobby message NuggetsGame with Game = 'chess', field t; every message carries v
-- and, except list, the game id gid):
--   challenger -> player   offer   { base, inc, color = the player's colour 'w'/'b', shown = 'r'
--                                    when it was picked at random }
--                          cancel  the offer is taken back
--   player -> challenger   accept, decline { why = 'declined' | 'busy' | 'off' }
--   player -> opponent and watchers
--                          move    { ply, uci, clock = the mover's time left (seconds) }
--                          resign, abort, flag { who }, end { res, why }: every way a game
--                                  ends, with `ply`: the moves the sender had then
--                          draw { ply } (offer), drawyes { ply } (taken), drawno
--                          back { ply } (take back my last move); the answer backyes { ply,
--                                  to } or backno; then the asker takes back and confirms
--                                  with backdone { ply, to }, and the other side follows
--                          rematch { ngid }, rematchyes, rematchno
--   player -> opponent     sync    { list (every move), cw, cb, res, why, ep }: every 2 s, and
--                                  for a while after the end. A copy missing moves takes
--                                  them from it; if the two lists differ, Black takes
--                                  White's.
--   player -> everyone     game    { w, b, base, inc, ply, res, bot }: every 5 s, for the
--                                    list of games to watch (sent by White, or by the human
--                                    in a game against the computer)
--   watcher -> players     watch   every 5 s while watching; unwatch
--   player -> watcher      state   { w, b, base, inc, moves, cw, cb, gone (seconds of the
--                                    current turn), res, why, bot }
--   anyone -> everyone     list    players answer with their game
--
-- No UI here: the window (view.lua) and the Minigames window read the service and call it.

local ROOT = string.gsub(__moduleinfo.name, 'chess/[^/]*$', '')
local Rules = import(ROOT .. 'chess/rules.lua')
local Rng = import(ROOT .. 'rng.lua')
local Bot   = import(ROOT .. 'chess/bot.lua')

VERSION         = 1
ANNOUNCE_EVERY  = 5
LIST_TIMEOUT    = 16    -- a game not announced for this long is gone from the list
SYNC_EVERY      = 2
WATCH_EVERY     = 5
WATCHER_TIMEOUT = 16
GRACE           = 5     -- a player missing from the lobby this long has left
OFFER_TIMEOUT   = 30    -- a challenge without an answer
FIRST_MOVE      = 30    -- seconds for each side's first move, or the game is aborted
FLAG_GRACE      = 3     -- the opponent's clock this far below zero: they lost on time
NOTICE_TIME     = 6
COMPUTER        = 'Computer'

-- time controls offered in the Minigames window: { minutes, increment }
PRESETS = {
    { 1, 0 }, { 2, 1 }, { 3, 0 }, { 3, 2 },
    { 5, 0 }, { 5, 3 }, { 10, 0 }, { 10, 5 },
    { 15, 10 }, { 30, 0 }, { 30, 20 },
}

--- Bullet, Blitz, Rapid or Classical (lichess: minutes * 60 + increment * 40 seconds).
function Speed(base, inc)
    if base <= 0 then return 'Unlimited' end
    local total = base + inc * 40
    if total < 180 then return 'Bullet' end
    if total < 480 then return 'Blitz' end
    if total < 1500 then return 'Rapid' end
    return 'Classical'
end

--- "3+2", "½+0" or "Unlimited" (base and inc in seconds)
function TimeText(base, inc)
    if base <= 0 then return 'Unlimited' end
    local m = base / 60
    local text
    if m == math.floor(m) then text = tostring(m)
    elseif base == 30 then text = '\194\189'
    elseif base == 15 then text = '\194\188'
    elseif base == 45 then text = '\194\190'
    else text = string.format('%.1f', m) end
    return text .. '+' .. inc
end

local REASONS = {
    checkmate = 'Checkmate', stalemate = 'Stalemate', repetition = 'Threefold repetition',
    fifty = 'Fifty moves without a capture or pawn move', material = 'Insufficient material',
    resign = 'resigned', timeout = 'Time out', agreement = 'Draw by agreement',
    abandon = 'left the game', aborted = 'Game aborted', timeoutdraw = 'Time out, but the other side cannot win',
}

--- One line for the result: "White is victorious", "Checkmate"
function ResultText(G)
    if not G.result then return nil, nil end
    if G.why == 'aborted' then return 'Game aborted', G.abortText end
    local head = 'Draw'
    if G.result == '1-0' then head = 'White is victorious' elseif G.result == '0-1' then head = 'Black is victorious' end
    local why = REASONS[G.why] or G.why
    if G.why == 'resign' then
        if G.result == '1-0' then why = 'Black resigned' else why = 'White resigned' end
    elseif G.why == 'abandon' then
        if G.result == '1-0' then why = 'Black left the game' else why = 'White left the game' end
    end
    return head, why
end

local function Copy(list)
    local out = {}
    for i = 1, table.getn(list or {}) do out[i] = list[i] end
    return out
end

local function Round1(x)
    return math.floor(x * 10 + 0.5) / 10
end

----------------------------------------------------------------------------
-- the service
----------------------------------------------------------------------------

local Service = {}
Service.__index = Service

--- env = {
---   me(), peers() -> names, send(payload, names), now(), seed, chat(text) (optional),
---   fork(fn) (optional: runs fn as a thread; without it the computer thinks at once),
---   wait() (with fork: waits a frame inside that thread),
---   loadSettings(), saveSettings(t) (optional)
--- }
function NewService(env)
    local seed = env.seed or 1
    local svc = setmetatable({
        env = env,
        seed = seed,
        games = {},         -- gid -> game I play or watch
        list = {},          -- gid -> announced game (to watch)
        incoming = {},      -- gid -> challenge to me
        declined = {},      -- gid -> why, of challenges I turned down
        outgoing = nil,     -- my challenge
        active = nil,       -- gid of the game in the window
        listeners = {},
        nextListener = 0,
        counter = 0,
        notice = nil,
        noticeId = 0,
        lastPresence = -100,
        lastAnnounce = -100,
        settings = nil,
    }, Service)
    svc.rng = Rng.New(seed)
    return svc
end

function Service.Rand(self) return self.rng:Next() end

function Service.Now(self) return self.env.now() end
function Service.Me(self) return self.env.me() end

function Service.Send(self, payload, names)
    if names ~= nil and table.getn(names) == 0 then return end
    payload.v = VERSION
    local ok, err = pcall(self.env.send, payload, names)
    if not ok then WARN('NuggetsLobby: chess message failed: ' .. tostring(err)) end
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

--- what: 'games' (lists, challenges), 'game' (a game changed), 'move' (a move was played:
--- extra = { gid, capture, check }), 'notice'
function Service.Notify(self, what, extra)
    local list = {}
    for key, fn in self.listeners do table.insert(list, fn) end
    for i = 1, table.getn(list) do
        local ok, err = pcall(list[i], self, what, extra)
        if not ok then WARN('NuggetsLobby: chess window update failed: ' .. tostring(err)) end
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

----------------------------------------------------------------------------
-- settings (the Minigames window's choices, kept between lobbies)
----------------------------------------------------------------------------

local DEFAULTS = { minutes = 5, inc = 3, preset = 6, color = 'r', level = 3, opponent = '', accept = true, sound = true }

function Service.Settings(self)
    if self.settings then return self.settings end
    local s = {}
    local saved = nil
    if self.env.loadSettings then
        local ok, t = pcall(self.env.loadSettings)
        if ok then saved = t end
    end
    for key, default in DEFAULTS do
        s[key] = default
        if type(saved) == 'table' and type(saved[key]) == type(default) then s[key] = saved[key] end
    end
    if s.color ~= 'w' and s.color ~= 'b' then s.color = 'r' end
    s.level = math.max(1, math.min(table.getn(Bot.LEVELS), math.floor(s.level)))
    s.minutes = math.max(0, math.min(180, s.minutes))
    s.inc = math.max(0, math.min(180, math.floor(s.inc)))
    s.preset = math.floor(s.preset)
    self.settings = s
    return s
end

function Service.SetSetting(self, key, value)
    local s = self:Settings()
    if DEFAULTS[key] == nil or type(value) ~= type(DEFAULTS[key]) then return end
    s[key] = value
    if self.env.saveSettings then
        local copy = {}
        for k, v in s do copy[k] = v end
        pcall(self.env.saveSettings, copy)
    end
end

----------------------------------------------------------------------------
-- games
----------------------------------------------------------------------------

local function Opponent(G, name)
    if G.white == name then return G.black end
    return G.white
end

local function SideName(G, side)
    if side == Rules.WHITE then return G.white end
    return G.black
end

function Service.NewId(self)
    self.counter = self.counter + 1
    return self:Me() .. '#' .. math.floor(self:Rand() * 1000000) .. '.' .. self.counter
end

-- role: 'play' (against a player here), 'bot' (against the computer), 'watch'
function Service.AddGame(self, gid, white, black, base, inc, role, botLevel)
    local now = self:Now()
    local G = {
        gid = gid, white = white, black = black, base = base, inc = inc, role = role,
        botLevel = botLevel,
        g = Rules.NewGame(),
        clock = { [0] = base, [8] = base },
        turnStart = now,
        started = now,
        heard = now,
        watchers = {},          -- name -> time last asked
        result = nil, why = nil,
        drawOffer = nil,        -- { by, ply }
        backOffer = nil,        -- { by, ply }
        rematch = nil,          -- { by, ngid }
        lastSync = now,
        lastWatch = -100,
        thinking = false,
        missing = nil,
    }
    local me = self:Me()
    if role == 'play' or role == 'bot' then
        if white == me then G.mine = Rules.WHITE else G.mine = Rules.BLACK end
        -- my finished games are done with once a new one starts
        for old, O in self.games do
            if O.role ~= 'watch' and O.result then self.games[old] = nil end
        end
    end
    self.games[gid] = G
    return G
end

--- The game shown in the window (nil when there is none).
function Service.Active(self)
    if self.active then return self.games[self.active] end
    return nil
end

function Service.SetActive(self, gid)
    self.active = gid
    self:Notify('game')
end

--- My game that is still being played, if any.
function Service.Playing(self)
    for gid, G in self.games do
        if (G.role == 'play' or G.role == 'bot') and not G.result then return G end
    end
    return nil
end

-- true while the clocks run: a time control, no result, and both sides have moved once
function Service.Running(self, G)
    return G.base > 0 and not G.result and Rules.Ply(G.g) >= 2
end

--- Seconds left on `side`'s clock now.
function Service.ClockLeft(self, G, side)
    local left = G.clock[side]
    if self:Running(G) and Rules.Turn(G.g) == side then
        left = left - (self:Now() - G.turnStart)
    end
    return left
end

--- Seconds left for the first move (both sides get FIRST_MOVE), or nil.
function Service.FirstMoveLeft(self, G)
    if G.role ~= 'play' or G.result or Rules.Ply(G.g) >= 2 then return nil end
    return FIRST_MOVE - (self:Now() - G.turnStart)
end

-- names the moves of G go to: the opponent when human, and watchers
function Service.Audience(self, G)
    local names = {}
    if G.role == 'play' then table.insert(names, Opponent(G, self:Me())) end
    for name, at in G.watchers do table.insert(names, name) end
    return names
end

function Service.Finish(self, G, result, why, quiet)
    if G.result then return end
    G.result = result
    G.why = why
    G.drawOffer = nil
    G.backOffer = nil
    G.thinking = false
    -- the clock stops where it was
    if G.base > 0 and Rules.Ply(G.g) >= 2 then
        local side = Rules.Turn(G.g)
        G.clock[side] = math.max(0, G.clock[side] - (self:Now() - G.turnStart))
    end
    G.turnStart = self:Now()
    G.endedAt = self:Now()
    G.endPly = Rules.Ply(G.g)
    G.pendingEnd = nil
    G.backLock = nil
    if not quiet then self:Notify('game', { gid = G.gid, over = true }) end
end

--- The other side ended the game when it had `ply` moves: my moves after that never reached
--- it and go; if it had more than I have, the end waits for those moves (sync brings them).
function Service.EndAt(self, G, ply, res, why)
    if G.result then return end
    local n = Rules.Ply(G.g)
    if type(ply) == 'number' and ply < n and ply >= 0 then
        while Rules.Ply(G.g) > ply do Rules.Undo(G.g) end
        self:Notify('move', { gid = G.gid, back = true })
    elseif type(ply) == 'number' and ply > n then
        G.pendingEnd = { ply = ply, res = res, why = why }
        return
    end
    self:Finish(G, res, why)
end

-- applies a move to G at time `at`; `clock` is the mover's time left when it came from the
-- mover's copy. Returns the move number or nil.
function Service.ApplyMove(self, G, uci, clock, at)
    local before = Rules.Ply(G.g)
    local side = Rules.Turn(G.g)
    local m = Rules.Play(G.g, uci)
    if not m then return nil end
    if G.base > 0 then
        if clock ~= nil then
            G.clock[side] = clock
        elseif before >= 2 then
            G.clock[side] = G.clock[side] - (at - G.turnStart) + G.inc
        end
    end
    G.turnStart = at
    -- a draw offer stands until the side it was made to moves (lichess)
    if G.drawOffer and G.drawOffer.by ~= SideName(G, side) then G.drawOffer = nil end
    if G.backOffer and G.backOffer.ply ~= Rules.Ply(G.g) then G.backOffer = nil end
    local st = Rules.Status(G.g)
    if st then
        self:Finish(G, st.result, st.reason, true)
    elseif G.pendingEnd and Rules.Ply(G.g) >= G.pendingEnd.ply then
        local pe = G.pendingEnd
        self:Finish(G, pe.res, pe.why, true)
    end
    local n = Rules.Ply(G.g)
    local captured = G.g.captured[n] ~= Rules.EMPTY
    self:Notify('move', { gid = G.gid, capture = captured, check = Rules.InCheck(G.g.pos), over = G.result ~= nil })
    return m
end

--- My move in my game (UCI text). Returns true when it was played.
function Service.Move(self, gid, uci)
    local G = self.games[gid]
    if not G or G.result or G.role == 'watch' then return false end
    if Rules.Turn(G.g) ~= G.mine then return false end
    local now = self:Now()
    -- out of time already
    if self:Running(G) and self:ClockLeft(G, G.mine) <= 0 then return false end
    -- I said yes to a takeback: wait for it (a few seconds at most)
    if G.backLock then return false end
    local me = self:Me()
    if G.backOffer and G.backOffer.by == me then
        -- moving takes my takeback request back
        G.backOffer = nil
        self:Send({ t = 'backno', gid = gid }, self:Audience(G))
    end
    if not self:ApplyMove(G, uci, nil, now) then return false end
    local n = Rules.Ply(G.g)
    local clock = nil
    if G.base > 0 then clock = Round1(G.clock[G.mine]) end
    self:Send({ t = 'move', gid = gid, ply = n, uci = G.g.uci[n], clock = clock }, self:Audience(G))
    if G.result then self:SendEnd(G) end
    return true
end

function Service.SendEnd(self, G)
    self:Send({ t = 'end', gid = G.gid, res = G.result, why = G.why, ply = G.endPly or Rules.Ply(G.g) }, self:Audience(G))
end

----------------------------------------------------------------------------
-- challenges
----------------------------------------------------------------------------

--- Challenges `to` (a player here) with the time control base/inc (seconds) and my colour
--- 'w', 'b' or 'r' (random). Returns true, or false and why.
function Service.Challenge(self, to, base, inc, color)
    if self:Playing() then return false, 'Finish your game first.' end
    if not self:PeerSet()[to] then return false, to .. ' is not here any more.' end
    if self.outgoing then self:CancelChallenge() end
    local mine = color
    if mine ~= 'w' and mine ~= 'b' then
        if self:Rand() < 0.5 then mine = 'w' else mine = 'b' end
    end
    local theirs = 'b'
    if mine == 'b' then theirs = 'w' end
    local gid = self:NewId()
    self.outgoing = { gid = gid, to = to, base = base, inc = inc, color = mine, shown = color, at = self:Now() }
    local shown = nil
    if color == 'r' then shown = 'r' end
    self:Send({ t = 'offer', gid = gid, base = base, inc = inc, color = theirs, shown = shown }, { to })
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

--- Challenges sent to me, oldest first.
function Service.Incoming(self)
    local list = {}
    for gid, c in self.incoming do table.insert(list, c) end
    table.sort(list, function(a, b) return a.at < b.at end)
    return list
end

function Service.Accept(self, gid)
    local c = self.incoming[gid]
    if not c then return false end
    if self:Playing() then return false end
    self.incoming[gid] = nil
    if self.outgoing then self:CancelChallenge() end
    local me = self:Me()
    local white, black = c.from, me
    if c.color == 'w' then white, black = me, c.from end
    local G = self:AddGame(gid, white, black, c.base, c.inc, 'play')
    self:Send({ t = 'accept', gid = gid }, { c.from })
    -- every other challenge: busy now
    for other, oc in self.incoming do
        self.declined[other] = 'busy'
        self:Send({ t = 'decline', gid = other, why = 'busy' }, { oc.from })
    end
    self.incoming = {}
    self.active = gid
    self:Announce(G)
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

--- A game against the computer: level 1..6, my colour 'w', 'b' or 'r'.
function Service.PlayComputer(self, level, base, inc, color)
    if self:Playing() then return false, 'Finish your game first.' end
    local mine = color
    if mine ~= 'w' and mine ~= 'b' then
        if self:Rand() < 0.5 then mine = 'w' else mine = 'b' end
    end
    local me = self:Me()
    local white, black = me, COMPUTER
    if mine == 'b' then white, black = COMPUTER, me end
    local G = self:AddGame(self:NewId(), white, black, base, inc, 'bot', level)
    self.active = G.gid
    self:Announce(G)
    self:Notify('games')
    self:Notify('game', { gid = G.gid, started = true })
    return true
end

----------------------------------------------------------------------------
-- during a game
----------------------------------------------------------------------------

function Service.Resign(self, gid)
    local G = self.games[gid]
    if not G or G.result or G.role == 'watch' then return end
    if Rules.Ply(G.g) < 2 then
        self:Abort(gid)
        return
    end
    local res = '0-1'
    if G.mine == Rules.BLACK then res = '1-0' end
    self:Finish(G, res, 'resign')
    self:Send({ t = 'resign', gid = gid, ply = G.endPly }, self:Audience(G))
end

--- Abort: only before both sides have moved.
function Service.Abort(self, gid)
    local G = self.games[gid]
    if not G or G.result or G.role == 'watch' or Rules.Ply(G.g) >= 2 then return end
    G.abortText = self:Me() .. ' aborted the game'
    self:Finish(G, '*', 'aborted')
    self:Send({ t = 'abort', gid = gid, ply = G.endPly }, self:Audience(G))
end

function Service.CanAbort(self, G)
    return G and not G.result and G.role ~= 'watch' and Rules.Ply(G.g) < 2
end

--- Offer a draw, or accept the opponent's offer.
function Service.OfferDraw(self, gid)
    local G = self.games[gid]
    if not G or G.result or G.role == 'watch' then return end
    local me = self:Me()
    local ply = Rules.Ply(G.g)
    if G.drawOffer and G.drawOffer.by ~= me then
        self:Finish(G, '1/2-1/2', 'agreement')
        self:Send({ t = 'drawyes', gid = gid, ply = ply }, self:Audience(G))
        return
    end
    if G.role == 'bot' then
        -- the computer takes a draw when it stands worse
        local pos = Bot.Prepare(Rules.Copy(G.g.pos))
        local score = Bot.Evaluate(pos)
        if Rules.Turn(G.g) == G.mine then score = -score end
        if score < -150 then
            self:Finish(G, '1/2-1/2', 'agreement')
        else
            self:Notice('The computer declines the draw.')
        end
        return
    end
    G.drawOffer = { by = me, ply = ply }
    self:Send({ t = 'draw', gid = gid, ply = ply }, self:Audience(G))
    self:Notify('game')
end

function Service.DeclineDraw(self, gid)
    local G = self.games[gid]
    if not G or not G.drawOffer or G.drawOffer.by == self:Me() then return end
    G.drawOffer = nil
    self:Send({ t = 'drawno', gid = gid }, self:Audience(G))
    self:Notify('game')
end

-- plies a takeback by `by` removes: their last move (and the reply after it)
local function BackCount(G, byIsWhite)
    local n = Rules.Ply(G.g)
    local turnWhite = Rules.Turn(G.g) == Rules.WHITE
    if turnWhite == byIsWhite then return math.min(n, 2) end
    return math.min(n, 1)
end

function Service.CanTakeBack(self, G)
    if not G or G.result or G.role == 'watch' then return false end
    local mineWhite = G.mine == Rules.WHITE
    local n = Rules.Ply(G.g)
    -- I need a move of mine on the board
    if mineWhite then return n >= 1 end
    return n >= 2
end

function Service.TakeBack(self, G, count)
    for i = 1, count do Rules.Undo(G.g) end
    G.turnStart = self:Now()
    G.backOffer = nil
    G.backLock = nil
    G.drawOffer = nil
    self:Notify('move', { gid = G.gid, back = true })
end

--- Ask to take back my last move (against the computer: done at once).
function Service.ProposeTakeBack(self, gid)
    local G = self.games[gid]
    if not self:CanTakeBack(G) then return end
    local me = self:Me()
    if G.role == 'bot' then
        if G.thinking then G.thinking = false end
        self:TakeBack(G, BackCount(G, G.mine == Rules.WHITE))
        return
    end
    if G.backOffer and G.backOffer.by ~= me then
        -- they asked too: yes to theirs
        self:AnswerTakeBack(gid, true)
        return
    end
    G.backOffer = { by = me, ply = Rules.Ply(G.g) }
    self:Send({ t = 'back', gid = gid, ply = Rules.Ply(G.g) }, self:Audience(G))
    self:Notify('game')
end

function Service.AnswerTakeBack(self, gid, yes)
    local G = self.games[gid]
    if not G or G.result or not G.backOffer or G.backOffer.by == self:Me() then return end
    local offer = G.backOffer
    G.backOffer = nil
    if not yes or offer.ply ~= Rules.Ply(G.g) then
        self:Send({ t = 'backno', gid = gid }, self:Audience(G))
        self:Notify('game')
        return
    end
    local byWhite = offer.by == G.white
    local to = Rules.Ply(G.g) - BackCount(G, byWhite)
    -- the asker takes back first and confirms (backdone); until then I do not move
    G.backLock = { ply = offer.ply, to = to, at = self:Now() }
    self:Send({ t = 'backyes', gid = gid, ply = offer.ply, to = to }, { Opponent(G, self:Me()) })
    self:Notify('game')
end

function Service.OfferRematch(self, gid)
    local G = self.games[gid]
    if not G or not G.result or G.role == 'watch' then return end
    if G.role == 'bot' then
        local color = 'w'
        if G.mine == Rules.WHITE then color = 'b' end
        local ok = self:PlayComputer(G.botLevel, G.base, G.inc, color)
        return ok
    end
    local me = self:Me()
    if G.rematch and G.rematch.by ~= me then
        local ngid = G.rematch.ngid
        self:StartRematch(G, ngid)
        self:Send({ t = 'rematchyes', gid = gid, ngid = ngid }, { Opponent(G, me) })
        return
    end
    if self:Playing() then return end
    G.rematch = { by = me, ngid = self:NewId() }
    self:Send({ t = 'rematch', gid = gid, ngid = G.rematch.ngid }, { Opponent(G, me) })
    self:Notify('game')
end

function Service.DeclineRematch(self, gid)
    local G = self.games[gid]
    if not G or not G.rematch or G.rematch.by == self:Me() then return end
    G.rematch = nil
    self:Send({ t = 'rematchno', gid = gid }, { Opponent(G, self:Me()) })
    self:Notify('game')
end

function Service.StartRematch(self, G, ngid)
    G.rematch = nil
    if self.games[ngid] then return end
    local N = self:AddGame(ngid, G.black, G.white, G.base, G.inc, 'play')
    if self.active == G.gid then self.active = ngid end
    self:Announce(N)
    self:Notify('games')
    self:Notify('game', { gid = ngid, started = true })
end

--- Stops showing a game: leaves it when watching, forgets it when it is over.
function Service.Close(self, gid)
    local G = self.games[gid]
    if not G then return end
    if G.role == 'watch' then
        local names = { G.white, G.black }
        self:Send({ t = 'unwatch', gid = gid }, names)
        self.games[gid] = nil
    elseif G.result then
        if G.rematch and G.rematch.by ~= self:Me() then self:DeclineRematch(gid) end
        self.games[gid] = nil
    end
    if self.active == gid then self.active = nil end
    self:Notify('games')
end

----------------------------------------------------------------------------
-- watching
----------------------------------------------------------------------------

--- Games here that can be watched (not my own), newest first.
function Service.Watchable(self)
    local list = {}
    local me = self:Me()
    for gid, a in self.list do
        if a.w ~= me and a.b ~= me then table.insert(list, a) end
    end
    table.sort(list, function(a, b)
        if (a.res ~= nil) ~= (b.res ~= nil) then return a.res == nil end
        return a.first > b.first
    end)
    return list
end

function Service.Watch(self, gid)
    local a = self.list[gid]
    if not a then return false end
    local G = self.games[gid]
    if not G then
        G = self:AddGame(gid, a.w, a.b, a.base, a.inc, 'watch', a.bot)
        G.synced = false
    end
    G.lastWatch = self:Now()
    self.active = gid
    self:Send({ t = 'watch', gid = gid }, self:Players(a))
    self:Notify('game')
    return true
end

-- the humans of an announced game
function Service.Players(self, a)
    local names = {}
    if a.w ~= COMPUTER then table.insert(names, a.w) end
    if a.b ~= COMPUTER then table.insert(names, a.b) end
    return names
end

function Service.Announce(self, G, names)
    if G.role == 'watch' then return end
    -- White announces a game between two players; the human one against the computer
    if G.role == 'play' and G.mine ~= Rules.WHITE then return end
    local bot = nil
    if G.role == 'bot' then bot = G.botLevel end
    self:Send({ t = 'game', gid = G.gid, w = G.white, b = G.black, base = G.base, inc = G.inc,
                ply = Rules.Ply(G.g), res = G.result, bot = bot }, names)
end

function Service.StateFor(self, G)
    return {
        t = 'state', gid = G.gid, w = G.white, b = G.black, base = G.base, inc = G.inc,
        moves = Copy(G.g.uci), cw = Round1(G.clock[0]), cb = Round1(G.clock[8]),
        gone = Round1(self:Now() - G.turnStart), res = G.result, why = G.why, bot = G.botLevel,
    }
end

-- a watched game from a player's state
function Service.ApplyState(self, G, p)
    if type(p.moves) ~= 'table' then return end
    if G.synced and table.getn(p.moves) < Rules.Ply(G.g) then return end
    local g = Rules.FromMoves(p.moves)
    if not g then return end
    local before = Rules.Ply(G.g)
    G.g = g
    G.clock[0] = tonumber(p.cw) or G.clock[0]
    G.clock[8] = tonumber(p.cb) or G.clock[8]
    G.turnStart = self:Now() - (tonumber(p.gone) or 0)
    if p.res and not G.result then
        G.result = p.res
        G.why = p.why
    end
    G.synced = true
    if Rules.Ply(G.g) ~= before then
        self:Notify('move', { gid = G.gid, jump = true })
    else
        self:Notify('game')
    end
end

----------------------------------------------------------------------------
-- messages
----------------------------------------------------------------------------

local function ValidName(x) return type(x) == 'string' and x ~= '' end
local function ValidTime(x) return type(x) == 'number' and x >= 0 and x <= 10800 end

function Service.OnOffer(self, sender, p)
    if not ValidTime(p.base) or not ValidTime(p.inc) or (p.color ~= 'w' and p.color ~= 'b') then return end
    -- the same challenge again (sent again in case it went missing)
    if self.incoming[p.gid] then return end
    if self.games[p.gid] then
        self:Send({ t = 'accept', gid = p.gid }, { sender })
        return
    end
    if self.declined[p.gid] then
        self:Send({ t = 'decline', gid = p.gid, why = self.declined[p.gid] }, { sender })
        return
    end
    local s = self:Settings()
    if not s.accept then
        self.declined[p.gid] = 'off'
        self:Send({ t = 'decline', gid = p.gid, why = 'off' }, { sender })
        return
    end
    if self:Playing() then
        self.declined[p.gid] = 'busy'
        self:Send({ t = 'decline', gid = p.gid, why = 'busy' }, { sender })
        return
    end
    -- one challenge per player: a new one replaces their old one
    for gid, c in self.incoming do
        if c.from == sender then self.incoming[gid] = nil end
    end
    self.incoming[p.gid] = { gid = p.gid, from = sender, base = p.base, inc = p.inc, color = p.color,
                              random = p.shown == 'r', at = self:Now() }
    local speed = Speed(p.base, p.inc)
    self:Chat('Chess: ' .. sender .. ' challenges you to a game (' .. TimeText(p.base, p.inc) .. ' ' .. speed .. '). Answer in Minigames, Chess.')
    self:Notify('games', { challenge = p.gid })
end

function Service.OnGameMessage(self, sender, p, G)
    local kind = p.t
    local me = self:Me()
    local isPlayer = G.role ~= 'watch' and (sender == G.white or sender == G.black) and sender ~= me
    local fromPlayer = sender == G.white or sender == G.black
    if G.role == 'watch' and not fromPlayer then return end
    if G.role ~= 'watch' and not isPlayer and kind ~= 'watch' and kind ~= 'unwatch' then return end
    G.heard = self:Now()

    if kind == 'move' then
        if type(p.ply) ~= 'number' or type(p.uci) ~= 'string' then return end
        local n = Rules.Ply(G.g)
        -- a move out of turn or after a gap: the next sync brings everything in order
        if p.ply ~= n + 1 or G.result then return end
        local mover = SideName(G, Rules.Turn(G.g))
        if mover ~= sender and G.role ~= 'watch' then return end
        local clock = nil
        if type(p.clock) == 'number' then clock = p.clock end
        self:ApplyMove(G, p.uci, clock, self:Now())
    elseif kind == 'sync' then
        if G.role == 'play' then self:OnSync(G, p) end
    elseif kind == 'end' or kind == 'resign' or kind == 'abort' or kind == 'flag' then
        if G.result then return end
        local ply = tonumber(p.ply)
        if kind == 'end' then
            if p.res == '1-0' or p.res == '0-1' or p.res == '1/2-1/2' or p.res == '*' then
                self:EndAt(G, ply, p.res, tostring(p.why or ''))
            end
        elseif kind == 'resign' then
            local res = '1-0'
            if sender == G.white then res = '0-1' end
            self:EndAt(G, ply, res, 'resign')
        elseif kind == 'abort' then
            G.abortText = sender .. ' aborted the game'
            self:EndAt(G, ply, '*', 'aborted')
        else
            -- who ran out: the sender's own clock, or the claim that I did
            local loser = sender
            if p.who and p.who ~= sender then loser = p.who end
            local res, why = self:FlagResult(G, loser)
            local side = Rules.WHITE
            if loser == G.black then side = Rules.BLACK end
            G.clock[side] = 0
            self:EndAt(G, ply, res, why)
        end
    elseif kind == 'drawyes' then
        -- they took a draw offer (mine, or, for a watcher, the other player's)
        if G.result then return end
        self:EndAt(G, tonumber(p.ply), '1/2-1/2', 'agreement')
    elseif kind == 'draw' then
        if G.result then return end
        if G.drawOffer and G.drawOffer.by == me then
            -- both offered at once: a draw
            self:EndAt(G, tonumber(p.ply), '1/2-1/2', 'agreement')
            self:Send({ t = 'drawyes', gid = G.gid, ply = Rules.Ply(G.g) }, self:Audience(G))
            return
        end
        G.drawOffer = { by = sender, ply = p.ply }
        if G.role == 'watch' then self:Notify('game') else self:Notify('game', { drawOffer = true }) end
    elseif kind == 'drawno' then
        if G.drawOffer then
            G.drawOffer = nil
            if G.role ~= 'watch' then self:Notice(sender .. ' declined the draw.') end
            self:Notify('game')
        end
    elseif kind == 'back' then
        if G.result or G.role == 'watch' then return end
        G.backOffer = { by = sender, ply = tonumber(p.ply) or -1 }
        self:Notify('game', { backOffer = true })
    elseif kind == 'backyes' then
        -- yes to my takeback: I take back and confirm, unless I moved since
        local ply, to = tonumber(p.ply), tonumber(p.to)
        local mine = G.backOffer and G.backOffer.by == me
        if G.result or G.role == 'watch' or not ply or not to or to < 0 or to >= ply or not mine or ply ~= Rules.Ply(G.g) then
            self:Send({ t = 'backno', gid = G.gid }, { sender })
            return
        end
        self:TakeBack(G, ply - to)
        self:Send({ t = 'backdone', gid = G.gid, ply = ply, to = to }, self:Audience(G))
    elseif kind == 'backdone' then
        local ply, to = tonumber(p.ply), tonumber(p.to)
        if G.result or not ply or not to or to < 0 or to >= ply or ply ~= Rules.Ply(G.g) then return end
        if G.role ~= 'watch' then
            if not (G.backLock and G.backLock.ply == ply) then return end
        end
        self:TakeBack(G, ply - to)
    elseif kind == 'backno' then
        if G.backOffer and G.backOffer.by == me then
            G.backOffer = nil
            self:Notice(sender .. ' declined the takeback.')
            self:Notify('game')
        elseif G.backOffer and G.backOffer.by == sender then
            -- they moved instead: their request is off
            G.backOffer = nil
            self:Notify('game')
        end
        if G.backLock then
            G.backLock = nil
            self:Notify('game')
        end
    elseif kind == 'rematch' then
        if not G.result or G.role ~= 'play' or type(p.ngid) ~= 'string' then return end
        if G.rematch and G.rematch.by == me then
            -- both asked: the lower id wins, both start the same game
            local ngid = G.rematch.ngid
            if p.ngid < ngid then ngid = p.ngid end
            self:StartRematch(G, ngid)
            return
        end
        G.rematch = { by = sender, ngid = p.ngid }
        self:Notify('game', { rematch = true })
    elseif kind == 'rematchyes' then
        if G.rematch and G.rematch.by == me and p.ngid == G.rematch.ngid then
            self:StartRematch(G, G.rematch.ngid)
        end
    elseif kind == 'rematchno' then
        if G.rematch and G.rematch.by == me then
            G.rematch = nil
            self:Notice(sender .. ' declined the rematch.')
            self:Notify('game')
        end
    elseif kind == 'state' then
        if G.role == 'watch' then self:ApplyState(G, p) end
    elseif kind == 'watch' then
        if G.role == 'watch' then return end
        G.watchers[sender] = self:Now()
        self:Send(self:StateFor(G), { sender })
    elseif kind == 'unwatch' then
        G.watchers[sender] = nil
    end
end

-- the result when `loser` ran out of time: a draw when the other side cannot mate
function Service.FlagResult(self, G, loser)
    local loserSide = Rules.WHITE
    if loser == G.black then loserSide = Rules.BLACK end
    local winnerSide = 8 - loserSide
    if Rules.CannotMate(G.g.pos, winnerSide) then return '1/2-1/2', 'timeoutdraw' end
    if winnerSide == Rules.WHITE then return '1-0', 'timeout' end
    return '0-1', 'timeout'
end

-- `loser` ran out of time
function Service.FlagFall(self, G, loser)
    if G.result then return end
    local loserSide = Rules.WHITE
    if loser == G.black then loserSide = Rules.BLACK end
    G.clock[loserSide] = 0
    G.turnStart = self:Now()
    local res, why = self:FlagResult(G, loser)
    self:Finish(G, res, why)
end

-- the opponent's copy of the game: moves I am missing, a result I missed; when the two
-- lists differ (a rare crossing of messages), Black's copy takes White's
function Service.OnSync(self, G, p)
    local theirs = p.list
    if type(theirs) ~= 'table' then return end
    local n = Rules.Ply(G.g)
    local k = table.getn(theirs)
    local same = true
    for i = 1, math.min(n, k) do
        if G.g.uci[i] ~= theirs[i] then
            same = false
            break
        end
    end
    local function Clocks()
        if G.base > 0 then
            G.clock[0] = tonumber(p.cw) or G.clock[0]
            G.clock[8] = tonumber(p.cb) or G.clock[8]
        end
    end
    if not same then
        if G.mine == Rules.BLACK and not G.result then
            local g = Rules.FromMoves(theirs)
            if g then
                G.g = g
                G.backOffer, G.backLock, G.drawOffer = nil, nil, nil
                Clocks()
                G.turnStart = self:Now()
                self:Notify('move', { gid = G.gid, jump = true })
            end
        end
    elseif k > n and not G.result then
        for i = n + 1, k do
            if not self:ApplyMove(G, theirs[i], nil, self:Now()) then break end
        end
        Clocks()
    end
    if p.res and not G.result then
        if p.why == 'aborted' then G.abortText = 'Game aborted' end
        self:EndAt(G, tonumber(p.ep), p.res, tostring(p.why or ''))
    end
end

function Service.SendSync(self, G)
    local list = {}
    for i = 1, Rules.Ply(G.g) do list[i] = G.g.uci[i] end
    self:Send({ t = 'sync', gid = G.gid, list = list, cw = Round1(self:ClockLeft(G, 0)), cb = Round1(self:ClockLeft(G, 8)),
                res = G.result, why = G.why, ep = G.endPly }, { Opponent(G, self:Me()) })
end

--- A message from another player here.
function Service.Receive(self, sender, p)
    if type(sender) ~= 'string' or type(p) ~= 'table' or type(p.t) ~= 'string' then return end
    if p.v ~= VERSION then return end
    local me = self:Me()
    if sender == me then return end
    local kind = p.t

    if kind == 'list' then
        for gid, G in self.games do
            if G.role ~= 'watch' then self:Announce(G, { sender }) end
        end
        return
    end
    if type(p.gid) ~= 'string' then return end

    if kind == 'offer' then
        self:OnOffer(sender, p)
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
            elseif p.why == 'off' then why = sender .. ' does not take chess challenges.' end
            self:Notice(why)
            self:Notify('games')
        end
    elseif kind == 'accept' then
        local o = self.outgoing
        if o and o.gid == p.gid and o.to == sender and not self:Playing() then
            self.outgoing = nil
            local me2 = self:Me()
            local white, black = me2, sender
            if o.color == 'b' then white, black = sender, me2 end
            local G = self:AddGame(o.gid, white, black, o.base, o.inc, 'play')
            self.active = o.gid
            self:Announce(G)
            self:Notify('games')
            self:Notify('game', { gid = o.gid, started = true })
        else
            -- too late: the challenge was taken back
            self:Send({ t = 'abort', gid = p.gid }, { sender })
        end
    elseif kind == 'game' then
        if not ValidName(p.w) or not ValidName(p.b) or not ValidTime(p.base) or not ValidTime(p.inc) then return end
        local a = self.list[p.gid]
        if not a then
            a = { gid = p.gid, first = self:Now() }
            self.list[p.gid] = a
        end
        a.w, a.b, a.base, a.inc = p.w, p.b, p.base, p.inc
        a.ply = tonumber(p.ply) or 0
        a.res = p.res
        a.bot = p.bot
        a.heard = self:Now()
        a.from = sender
        self:Notify('games')
    else
        local G = self.games[p.gid]
        local o = self.outgoing
        if not G and o and o.gid == p.gid and o.to == sender and (kind == 'sync' or kind == 'move') then
            -- their accept went missing, but they play: the game is on
            self:Receive(sender, { t = 'accept', gid = p.gid, v = VERSION })
            G = self.games[p.gid]
        end
        if G then self:OnGameMessage(sender, p, G) end
    end
end

--- Asks every player here for their game (when the Minigames window opens).
function Service.RequestGames(self)
    self:Send({ t = 'list' }, nil)
end

----------------------------------------------------------------------------
-- time
----------------------------------------------------------------------------

function Service.ThinkFor(self, G)
    if G.thinking then return end
    G.thinking = true
    local ply = Rules.Ply(G.g)
    local gid = G.gid
    local svc = self
    local started = svc:Now()
    local limit = nil
    if G.base > 0 then
        local left = svc:ClockLeft(G, 8 - G.mine)
        limit = math.max(0.1, left / 30 + G.inc * 0.6)
    end
    local avoid = {}
    -- moves that would repeat a position already seen twice
    local legal = Rules.LegalList(G.g.pos)
    for i = 1, table.getn(legal) do
        Rules.Play(G.g, legal[i])
        local key = G.g.keys[table.getn(G.g.keys)]
        local seen = 0
        for k = 1, table.getn(G.g.keys) do
            if G.g.keys[k] == key then seen = seen + 1 end
        end
        Rules.Undo(G.g)
        if seen >= 2 then avoid[legal[i]] = true end
    end
    -- the move, when the game is still where it was
    local function Play(m)
        if svc.games[gid] ~= G or G.result or not G.thinking or Rules.Ply(G.g) ~= ply then return end
        G.thinking = false
        if not m then return end
        svc:ApplyMove(G, Rules.MoveToUci(m), nil, svc:Now())
        -- tell watchers
        local n = Rules.Ply(G.g)
        local clock = nil
        if G.base > 0 then clock = Round1(G.clock[8 - G.mine]) end
        svc:Send({ t = 'move', gid = gid, ply = n, uci = G.g.uci[n], clock = clock }, svc:Audience(G))
        if G.result then svc:SendEnd(G) end
    end
    local opts = { level = G.botLevel, rand = function() return svc:Rand() end, limit = limit, avoid = avoid }
    if not self.env.fork then
        opts.now = self.env.now
        Play(Bot.Think(G.g.pos, opts))
        G.thinking = false
        return
    end
    -- The search runs in a coroutine of its own and yields every few hundred positions, so the
    -- lobby keeps its frame rate (a game thread cannot yield inside pcall, a coroutine can
    -- fail without stopping the game). In FA a coroutine made with coroutine.create has no
    -- engine state: an engine function called inside it crashes the game. So only the pure
    -- search runs in it, its clock is a number set here before every resume, and the move is
    -- played here, in the game thread.
    local clock = started
    local result = nil
    opts.now = function() return clock end
    opts.yield = coroutine.yield
    opts.slice = { nodes = 300 }
    local pos = G.g.pos
    local co = coroutine.create(function() result = Bot.Think(pos, opts) end)
    self.env.fork(function()
        while true do
            clock = svc:Now()
            local ok, err = coroutine.resume(co)
            local spent = svc:Now() - clock
            if not ok then
                -- never leave the game waiting: a random legal move instead
                WARN('NuggetsLobby: the chess computer failed: ' .. tostring(err))
                local moves = Rules.LegalList(G.g.pos)
                if table.getn(moves) > 0 and Rules.Ply(G.g) == ply then
                    result = moves[math.floor(svc:Rand() * table.getn(moves)) + 1]
                end
                break
            end
            if coroutine.status(co) == 'dead' then break end
            -- about 6 ms of searching a frame
            if spent > 0.001 then
                local n = math.floor(opts.slice.nodes * 0.006 / spent)
                opts.slice.nodes = math.max(100, math.min(5000, n))
            end
            svc.env.wait()
        end
        -- a little thinking time, so the move does not land the instant mine does
        local pause = 0.5
        if limit then pause = math.min(pause, limit / 3) end
        while svc:Now() - started < pause do svc.env.wait() end
        Play(result)
    end)
end

SYNC_AFTER_END = 20   -- seconds the copies keep checking each other after the end

function Service.TickGame(self, G, now, peers)
    local me = self:Me()
    if G.result then
        -- the result again for a while, in case the other copy missed it
        if G.role == 'play' and G.endedAt and now - G.endedAt <= SYNC_AFTER_END and now - G.lastSync >= SYNC_EVERY then
            G.lastSync = now
            self:SendSync(G)
        end
        return
    end
    -- a takeback I said yes to, never confirmed
    if G.backLock and now - G.backLock.at > 4 then
        G.backLock = nil
        self:Notify('game')
    end
    -- first moves
    local firstLeft = self:FirstMoveLeft(G)
    if firstLeft and firstLeft <= 0 and G.role == 'play' then
        local who = SideName(G, Rules.Turn(G.g))
        G.abortText = who .. ' did not move'
        self:Finish(G, '*', 'aborted')
        self:Send({ t = 'abort', gid = G.gid, ply = G.endPly }, self:Audience(G))
        return
    end
    -- clocks
    if self:Running(G) and G.role ~= 'watch' then
        local side = Rules.Turn(G.g)
        local left = self:ClockLeft(G, side)
        local mover = SideName(G, side)
        if mover == me and left <= 0 then
            self:FlagFall(G, me)
            self:Send({ t = 'flag', gid = G.gid, who = me, ply = G.endPly }, self:Audience(G))
            return
        elseif mover == COMPUTER and G.role == 'bot' and left <= 0 then
            self:FlagFall(G, COMPUTER)
            self:SendEnd(G)
            return
        elseif mover ~= me and mover ~= COMPUTER and left <= -FLAG_GRACE then
            self:FlagFall(G, mover)
            self:Send({ t = 'flag', gid = G.gid, who = mover, ply = G.endPly }, self:Audience(G))
            return
        end
    end
    if G.role == 'play' then
        local opp = Opponent(G, me)
        if peers[opp] then
            G.missing = nil
        else
            G.missing = G.missing or now
            if now - G.missing >= GRACE then
                if Rules.Ply(G.g) < 2 then
                    G.abortText = opp .. ' left the lobby'
                    self:Finish(G, '*', 'aborted')
                else
                    local res = '1-0'
                    if opp == G.white then res = '0-1' end
                    self:Finish(G, res, 'abandon')
                end
                self:SendEnd(G)
                return
            end
        end
        if now - G.lastSync >= SYNC_EVERY then
            G.lastSync = now
            self:SendSync(G)
        end
    elseif G.role == 'bot' then
        if Rules.Turn(G.g) ~= G.mine then self:ThinkFor(G) end
    end
end

function Service.Tick(self)
    local now = self:Now()
    local peers = self:PeerSet()
    local me = self:Me()
    for gid, G in self.games do
        self:TickGame(G, now, peers)
        -- watchers who stopped asking
        for name, at in G.watchers do
            if now - at > WATCHER_TIMEOUT or not peers[name] then G.watchers[name] = nil end
        end
        if G.role == 'watch' then
            if now - G.lastWatch >= WATCH_EVERY then
                G.lastWatch = now
                local a = self.list[gid]
                if a then self:Send({ t = 'watch', gid = gid }, self:Players(a)) end
            end
            -- both players gone: nothing more will come
            if not G.result and not peers[G.white] and not peers[G.black] then
                G.abortText = 'The players left the lobby'
                self:Finish(G, '*', 'aborted')
            end
        elseif G.role == 'play' and G.result and G.rematch and not peers[Opponent(G, me)] then
            G.rematch = nil
            self:Notify('game')
        end
    end
    -- announcements of my games
    if now - self.lastAnnounce >= ANNOUNCE_EVERY then
        self.lastAnnounce = now
        for gid, G in self.games do
            if G.role ~= 'watch' then self:Announce(G) end
        end
    end
    -- the list of games to watch
    local changed = false
    for gid, a in self.list do
        if now - a.heard > LIST_TIMEOUT or not peers[a.from] then
            self.list[gid] = nil
            changed = true
        end
    end
    -- challenges: sent again every few seconds while unanswered
    local o = self.outgoing
    if o and now - o.at <= OFFER_TIMEOUT and now - (o.sent or o.at) >= 3 then
        o.sent = now
        local shown = nil
        if o.shown == 'r' then shown = 'r' end
        local theirs = 'b'
        if o.color == 'b' then theirs = 'w' end
        self:Send({ t = 'offer', gid = o.gid, base = o.base, inc = o.inc, color = theirs, shown = shown }, { o.to })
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

local PREF_SETTINGS = 'NuggetsLobby_Chess_v1'

local function LobbyEnv()
    local Prefs = import('/lua/user/prefs.lua')
    return {
        me = function()
            local name = LobbyCall('NuggetsLobby_MyName')
            if type(name) == 'string' and name ~= '' then return name end
            return 'You'
        end,
        peers = function()
            local list = LobbyCall('NuggetsLobby_GamePeers', 'chess') or {}
            local names = {}
            for i = 1, table.getn(list) do table.insert(names, list[i].name) end
            return names
        end,
        send = function(payload, names) LobbyCall('NuggetsLobby_SendGame', 'chess', payload, names) end,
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
            if not ok then WARN('NuggetsLobby: chess tick failed: ' .. tostring(err)) end
            WaitSeconds(0.1)
        end
    end)
    svc:RequestGames()
    -- windows that open by themselves: a challenge to me, my game when it starts, and my game
    -- when it is my turn while its window is closed
    svc:Listen(function(s, what, extra)
        local ok, err = pcall(function() import(ROOT .. 'chess/view.lua').OnService(s, what, extra) end)
        if not ok then WARN('NuggetsLobby: chess window failed: ' .. tostring(err)) end
    end)
    return svc
end

--- Called by the lobby for every chess message.
function Receive(sender, payload)
    local svc = Get()
    if svc then svc:Receive(sender, payload) end
end
