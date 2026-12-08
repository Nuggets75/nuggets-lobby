-- Nuggets custom lobby: the chess window, made to look and feel like lichess.org.
--
-- The board in lichess's brown with its coordinates, cburnett pieces, the last move, the
-- selected piece, legal moves as dots and rings, a red glow on a king in check, premoves in
-- blue. Pieces move by drag and drop or by two clicks, and slide when the other side moves.
-- On the right: both clocks, names and material, the moves (click one to look back), and the
-- buttons: take back, offer a draw, resign / abort, and after the game rematch and copy PGN.
-- Under the board: the time control and the opening (lichess's list of opening names).
--
-- The game itself is in net.lua (service) and rules.lua.

local ROOT = string.gsub(__moduleinfo.name, 'chess/[^/]*$', '')
local UI    = import(ROOT .. 'ui.lua')
local Rules = import(ROOT .. 'chess/rules.lua')
local Net   = import(ROOT .. 'chess/net.lua')

local Bitmap  = import('/lua/maui/bitmap.lua').Bitmap
local Group   = import('/lua/maui/group.lua').Group
local Dragger = import('/lua/maui/dragger.lua').Dragger

local C = UI.COLORS
local ART = ROOT .. 'chess/art/'
local PREF = 'NuggetsLobby_ChessWindow_v1'
local W, H = 820, 600
local SQ = 64
local BX, BY = 12, 12
local RX, RW = 536, 272
local LIST_ROWS = 8
local LIST_Y = 144
local ROW_H = 24

local floor = math.floor
local LETTER = { 'P', 'N', 'B', 'R', 'Q', 'K' }
local VALUE = { 1, 3, 3, 5, 9, 0 }

-- lichess's colours
local LAST_MOVE = '699bc700'
local SELECTED  = '8014551e'
local HOVER     = '4d14551e'
local PREMOVE   = '66141e55'

local CLOCK_BG     = 'ff262a2f'
local CLOCK_RUN    = 'ff3b5a2c'
local CLOCK_LOW    = 'ff7d2a25'
local CLOCK_TEXT   = 'ff9aa3ad'
local MOVE_ACTIVE  = 'ff2c4f74'
local NUM_BG       = 'ff1b2027'

local win = nil
local challengeWin = nil

local function S(n) return UI.S(n) end

local function PieceTex(p, prefix)
    local side, t = 'w', p
    if p > 8 then side, t = 'b', p - 8 end
    return ART .. (prefix or '') .. side .. LETTER[t] .. '.png'
end

local function Sound(cue)
    if not win or not win.svc then return end
    if not win.svc:Settings().sound then return end
    UI.PlayCue(cue)
end

----------------------------------------------------------------------------
-- squares on the screen
----------------------------------------------------------------------------

-- visual index 1..64 (row 0 at the top) -> board square
local function SqOf(v)
    local row = floor((v - 1) / 8)
    local col = v - 1 - row * 8
    if win.flipped then return Rules.Square(8 - col, row + 1) end
    return Rules.Square(col + 1, 8 - row)
end

local function VisOf(sq)
    local f, r = Rules.FileOf(sq), Rules.RankOf(sq)
    local col, row
    if win.flipped then col, row = 8 - f, r - 1 else col, row = f - 1, 8 - r end
    return row * 8 + col + 1, col, row
end

-- the square under a screen point, or nil
local function SqAt(x, y)
    local b = win.board
    local col = floor((x - b.Left()) / S(SQ))
    local row = floor((y - b.Top()) / S(SQ))
    if col < 0 or col > 7 or row < 0 or row > 7 then return nil end
    return SqOf(row * 8 + col + 1)
end

----------------------------------------------------------------------------
-- what is shown
----------------------------------------------------------------------------

local function Game()
    if not win or not win.svc then return nil end
    return win.svc.games[win.gid]
end

-- the position shown: the game now, or an earlier move while looking back
local function Shown(G)
    local n = Rules.Ply(G.g)
    local ply = win.viewPly
    if ply == nil or ply >= n then return G.g.pos, n, true end
    local cache = win.posCache
    if cache.key ~= G.gid .. ':' .. ply .. ':' .. n then
        cache.key = G.gid .. ':' .. ply .. ':' .. n
        cache.pos = Rules.PositionAt(G.g, ply)
    end
    return cache.pos, ply, false
end

-- legal moves of the live position, kept per ply
local function LegalNow(G)
    local key = G.gid .. ':' .. Rules.Ply(G.g) .. ':' .. table.getn(G.g.keys)
    if win.legalKey ~= key then
        win.legalKey = key
        win.legal = Rules.LegalList(G.g.pos)
    end
    return win.legal
end

local function MyTurn(G)
    return G.role ~= 'watch' and not G.result and Rules.Turn(G.g) == G.mine
end

local function CanMovePieces(G)
    if not G or G.role == 'watch' or G.result then return false end
    if win.viewPly ~= nil and win.viewPly < Rules.Ply(G.g) then return false end
    return true
end

-- destinations of the piece on `from`: { [to] = { move, ... } }; premove destinations when
-- it is not my turn
local function Dests(G, from)
    local out = {}
    if MyTurn(G) then
        local legal = LegalNow(G)
        for i = 1, table.getn(legal) do
            local f, t = Rules.Decode(legal[i])
            if f == from then
                out[t] = out[t] or {}
                table.insert(out[t], legal[i])
            end
        end
        return out, false
    end
    -- premove: where the piece could go on the board as it is, captures of own pieces
    -- and empty diagonals for pawns included (the opponent may put something there)
    local pos = Rules.Copy(G.g.pos)
    pos.side = G.mine
    pos.ep = 0
    local p = pos.b[from]
    if p == Rules.EMPTY or Rules.SideOf(p) ~= G.mine then return out, true end
    local t = Rules.TypeOf(p)
    local function Add(sq) out[sq] = out[sq] or { 0 } end
    if t == Rules.PAWN then
        local fwd = 10
        if G.mine == Rules.BLACK then fwd = -10 end
        local r = Rules.RankOf(from)
        if pos.b[from + fwd] ~= Rules.OFF then Add(from + fwd) end
        if (G.mine == Rules.WHITE and r == 2) or (G.mine == Rules.BLACK and r == 7) then Add(from + 2 * fwd) end
        if pos.b[from + fwd - 1] ~= Rules.OFF then Add(from + fwd - 1) end
        if pos.b[from + fwd + 1] ~= Rules.OFF then Add(from + fwd + 1) end
        return out, true
    end
    -- other pieces: their moves on an empty board, plus castling
    local empty = {}
    for i = 0, 119 do empty[i] = pos.b[i] end
    for sq = 21, 98 do
        if empty[sq] ~= Rules.OFF and sq ~= from then empty[sq] = Rules.EMPTY end
    end
    local saved = pos.b
    pos.b = empty
    local ml = {}
    local n = Rules.Pseudo(pos, ml, false)
    pos.b = saved
    for i = 1, n do
        local f, to = Rules.Decode(ml[i])
        if f == from then Add(to) end
    end
    if t == Rules.KING then
        local home = 25
        if G.mine == Rules.BLACK then home = 95 end
        if from == home then
            if (G.mine == Rules.WHITE and G.g.pos.wk) or (G.mine == Rules.BLACK and G.g.pos.bk) then Add(home + 2) end
            if (G.mine == Rules.WHITE and G.g.pos.wq) or (G.mine == Rules.BLACK and G.g.pos.bq) then Add(home - 2) end
        end
    end
    return out, true
end

----------------------------------------------------------------------------
-- drawing the board
----------------------------------------------------------------------------

local function PlaceSquare(ctrl, col, row)
    UI.Place(ctrl, win.board, col * SQ, row * SQ, SQ, SQ)
end

local function DrawBoard()
    local G = Game()
    if not G then return end
    local pos, ply, live = Shown(G)
    UI.Tex(win.boardTex, ART .. (win.flipped and 'board_b.png' or 'board_w.png'))

    local lastFrom, lastTo = nil, nil
    if ply > 0 then
        local m = G.g.moves[ply]
        lastFrom, lastTo = Rules.Decode(m)
    end
    local dests = win.dests or {}
    local hover = win.hover
    for v = 1, 64 do
        local sq = SqOf(v)
        local cell = win.cells[v]
        local p = pos.b[sq]
        -- highlight
        local hl = nil
        if win.premove and (sq == win.premove.from or sq == win.premove.to) then
            hl = PREMOVE
        elseif win.selected == sq then
            hl = SELECTED
        elseif sq == lastFrom or sq == lastTo then
            hl = LAST_MOVE
        end
        if hover and hover == sq and dests[sq] then hl = HOVER end
        if hl then
            UI.Col(cell.hl, hl)
            UI.Show(cell.hl, true)
        else
            UI.Show(cell.hl, false)
        end
        -- legal move marker
        local mark = nil
        if dests[sq] and not (hover and hover == sq) then
            local occupied = p ~= Rules.EMPTY
            if win.destsPremove then
                if occupied then mark = 'pring.png' else mark = 'pdot.png' end
            else
                if occupied then mark = 'ring.png' else mark = 'dot.png' end
            end
        end
        if mark then
            UI.Tex(cell.mark, ART .. mark)
            UI.Show(cell.mark, true)
        else
            UI.Show(cell.mark, false)
        end
        -- piece
        if p ~= Rules.EMPTY then
            UI.Tex(cell.piece, PieceTex(p))
            UI.Show(cell.piece, true)
            local ghost = win.drag and win.drag.from == sq
            if cell.piece._nlAlpha ~= ghost then
                cell.piece._nlAlpha = ghost
                if ghost then cell.piece:SetAlpha(0.35) else cell.piece:SetAlpha(1) end
            end
        else
            UI.Show(cell.piece, false)
        end
    end
    -- check
    local inCheck = Rules.InCheck(pos)
    if inCheck then
        local king = pos.kw
        if pos.side == Rules.BLACK then king = pos.kb end
        local v, col, row = VisOf(king)
        if win.checkAt ~= v then
            win.checkAt = v
            PlaceSquare(win.check, col, row)
        end
        UI.Show(win.check, true)
    else
        UI.Show(win.check, false)
    end
end

-- slides the piece now on `to` from `from` (a move just played)
local StopAnim

local function Animate(from, to)
    StopAnim()
    local vt, tc, tr = VisOf(to)
    local vf, fc, fr = VisOf(from)
    local cell = win.cells[vt]
    win.anim = { cell = cell, fc = fc, fr = fr, tc = tc, tr = tr, t0 = CurrentTime(), col = tc, row = tr }
    cell.piece.Left:Set(win.board.Left() + S(fc * SQ))
    cell.piece.Top:Set(win.board.Top() + S(fr * SQ))
end

local function AnimFrame()
    local a = win and win.anim
    if not a then return end
    local t = (CurrentTime() - a.t0) / 0.14
    if t >= 1 or IsDestroyed(a.cell.piece) then
        win.anim = nil
        if not IsDestroyed(a.cell.piece) then PlaceSquare(a.cell.piece, a.tc, a.tr) end
        return
    end
    -- ease out
    local e = 1 - (1 - t) * (1 - t)
    local x = a.fc + (a.tc - a.fc) * e
    local y = a.fr + (a.tr - a.fr) * e
    a.cell.piece.Left:Set(win.board.Left() + S(x * SQ))
    a.cell.piece.Top:Set(win.board.Top() + S(y * SQ))
end

StopAnim = function()
    local a = win and win.anim
    if a then
        win.anim = nil
        if not IsDestroyed(a.cell.piece) then PlaceSquare(a.cell.piece, a.tc, a.tr) end
    end
end

----------------------------------------------------------------------------
-- the panel on the right
----------------------------------------------------------------------------

local function ClockText(t)
    if t < 0 then t = 0 end
    if t < 10 then
        local tenths = floor(t * 10)
        return string.format('0:%02d.%d', floor(tenths / 10), tenths - floor(tenths / 10) * 10)
    end
    local s = floor(t)
    local h = floor(s / 3600)
    local m = floor((s - h * 3600) / 60)
    local sec = s - h * 3600 - m * 60
    if h > 0 then return string.format('%d:%02d:%02d', h, m, sec) end
    return string.format('%02d:%02d', m, sec)
end

local function DrawClock(box, G, side)
    if G.base <= 0 then
        box:SetShown(false)
        return
    end
    box:SetShown(true)
    local left = win.svc:ClockLeft(G, side)
    local running = win.svc:Running(G) and Rules.Turn(G.g) == side
    local low = left < math.min(20, G.base * 0.1 + 1)
    local bg = CLOCK_BG
    local fg = CLOCK_TEXT
    if running then
        bg = CLOCK_RUN
        fg = 'ffffffff'
        if low then bg = CLOCK_LOW end
    elseif low and left <= 0 then
        bg = CLOCK_LOW
        fg = 'ffffffff'
    end
    UI.Col(box.bg, bg)
    UI.Col(box.text, fg)
    UI.Txt(box.text, ClockText(left))
end

-- material: the pieces one side is up, lichess style
local function Material(pos)
    local counts = { [0] = { 0, 0, 0, 0, 0, 0 }, [8] = { 0, 0, 0, 0, 0, 0 } }
    for sq = 21, 98 do
        local p = pos.b[sq]
        if p ~= Rules.EMPTY and p ~= Rules.OFF then
            local side = Rules.SideOf(p)
            local t = Rules.TypeOf(p)
            counts[side][t] = counts[side][t] + 1
        end
    end
    local up = { [0] = {}, [8] = {} }
    local score = 0
    for _, t in { 5, 4, 3, 2, 1 } do
        local d = counts[0][t] - counts[8][t]
        score = score + d * VALUE[t]
        -- White is up d pieces of type t: shown next to White as Black pieces taken
        for i = 1, math.abs(d) do
            if d > 0 then table.insert(up[0], t + 8) else table.insert(up[8], t) end
        end
    end
    return up, score
end

local function DrawMaterial(row, list, plus)
    local x = 0
    for i = 1, table.getn(row.icons) do
        local icon = row.icons[i]
        local p = list[i]
        if p then
            UI.Tex(icon, PieceTex(p, 's_'))
            -- the same kind overlaps (lichess groups them)
            if i > 1 and list[i - 1] == p then x = x + 9 elseif i > 1 then x = x + 18 end
            if icon._nlX ~= x then
                icon._nlX = x
                UI.Place(icon, win.body, RX + x, row.y, 22, 22)
            end
            UI.Show(icon, true)
        else
            UI.Show(icon, false)
        end
    end
    local width = x
    if table.getn(list) > 0 then width = x + 24 end
    if plus > 0 then
        UI.Txt(row.plus, '+' .. plus)
        if row.plus._nlX ~= width then
            row.plus._nlX = width
            UI.Place(row.plus, win.body, RX + width + 2, row.y + 3)
        end
        UI.Show(row.plus, true)
    else
        UI.Show(row.plus, false)
    end
end

local function NameText(G, side)
    local name = G.white
    if side == Rules.BLACK then name = G.black end
    if name == Net.COMPUTER and G.botLevel then
        return 'Computer, level ' .. G.botLevel
    end
    return name
end

local function DrawPlayers(G, pos)
    local bottom = Rules.WHITE
    if win.flipped then bottom = Rules.BLACK end
    local top = 8 - bottom
    DrawClock(win.clockTop, G, top)
    DrawClock(win.clockBottom, G, bottom)
    UI.SetFitted(win.nameTop, NameText(G, top), RW - 30)
    UI.SetFitted(win.nameBottom, NameText(G, bottom), RW - 30)
    UI.Tex(win.pawnTop, PieceTex(top + 1, 's_'))
    UI.Tex(win.pawnBottom, PieceTex(bottom + 1, 's_'))
    local up, score = Material(pos)
    local topScore, bottomScore = 0, 0
    if score > 0 then
        if bottom == Rules.WHITE then bottomScore = score else topScore = score end
    elseif score < 0 then
        if bottom == Rules.BLACK then bottomScore = -score else topScore = -score end
    end
    DrawMaterial(win.matTop, up[top], topScore)
    DrawMaterial(win.matBottom, up[bottom], bottomScore)
end

local function DrawMoves(G)
    local n = Rules.Ply(G.g)
    local rows = floor((n + 1) / 2)
    local shownPly = win.viewPly
    if shownPly == nil or shownPly > n then shownPly = n end
    -- keep the shown move in view
    local first = win.listTop or 1
    local wantRow = floor((math.max(shownPly, 1) + 1) / 2)
    if win.follow then
        first = math.max(1, wantRow - LIST_ROWS + 1)
        if shownPly == n then first = math.max(1, rows - LIST_ROWS + 1) end
        win.follow = false
    end
    first = math.max(1, math.min(first, math.max(1, rows - LIST_ROWS + 1)))
    win.listTop = first
    for i = 1, LIST_ROWS do
        local slot = win.moveRows[i]
        local r = first + i - 1
        local on = r <= rows
        UI.Show(slot.numBg, on)
        UI.Show(slot.num, on)
        for k = 1, 2 do
            local cell = slot.cells[k]
            local ply = (r - 1) * 2 + k
            local has = on and ply <= n
            cell.ply = nil
            if has then
                cell.ply = ply
                UI.Txt(cell.text, G.g.san[ply])
                local active = ply == shownPly
                if active then
                    UI.Col(cell, MOVE_ACTIVE)
                elseif cell.over then
                    UI.Col(cell, 'ff2a3139')
                else
                    UI.Col(cell, '00000000')
                end
                UI.Col(cell.text, active and 'ffffffff' or C.text)
                UI.Show(cell, true)
                UI.Show(cell.text, true)
            else
                UI.Show(cell, false)
                UI.Show(cell.text, false)
            end
        end
        if on then UI.Txt(slot.num, r) end
    end
    UI.Show(win.noMoves, n == 0)
end

-- the box under the moves: whose turn, offers, the result
local function StatusLines(G)
    local svc = win.svc
    local me = svc:Me()
    local notice = svc:CurrentNotice()
    local live = win.viewPly == nil or win.viewPly >= Rules.Ply(G.g)
    if G.result then
        local head, why = Net.ResultText(G)
        local score = G.result
        if score == '1/2-1/2' then score = '\194\189-\194\189' end
        if G.why == 'aborted' then score = '' end
        if G.rematch and G.rematch.by ~= me and G.role == 'play' then
            return G.rematch.by .. ' wants a rematch', head .. (why and (', ' .. string.lower(why)) or ''), 'rematch'
        end
        if G.rematch and G.rematch.by == me then
            return 'Rematch offer sent', 'Waiting for ' .. ((G.white == me) and G.black or G.white), nil
        end
        local line1 = head
        if score ~= '' then line1 = score .. '   ' .. head end
        return line1, why, nil, true
    end
    if notice then return notice.text, nil end
    if G.backLock then return 'Taking back...', nil end
    if G.drawOffer and G.drawOffer.by ~= me and G.role ~= 'watch' then
        return G.drawOffer.by .. ' offers a draw', nil, 'draw'
    end
    if G.backOffer and G.backOffer.by ~= me and G.role ~= 'watch' then
        return G.backOffer.by .. ' asks to take back a move', nil, 'back'
    end
    if not live then
        return 'Looking at move ' .. win.viewPly, 'Moves are played on the newest position', 'live'
    end
    local first = svc:FirstMoveLeft(G)
    local turnName = (Rules.Turn(G.g) == Rules.WHITE) and G.white or G.black
    local line2 = nil
    if G.drawOffer and G.drawOffer.by == me then line2 = 'Draw offer sent' end
    if G.backOffer and G.backOffer.by == me then line2 = 'Takeback request sent' end
    if G.role == 'watch' then
        if G.drawOffer then line2 = G.drawOffer.by .. ' offers a draw' end
        return 'Watching', turnName .. ' to move', nil
    end
    if first and first > 0 then
        local who = 'You have'
        if not MyTurn(G) then who = turnName .. ' has' end
        return who .. ' ' .. math.ceil(first) .. ' s to make the first move', line2, nil
    end
    if MyTurn(G) then
        if Rules.InCheck(G.g.pos) then return 'Your turn: check!', line2, nil end
        return 'Your turn', line2, nil
    end
    if G.role == 'bot' then return 'The computer is thinking...', line2, nil end
    return 'Waiting for ' .. turnName, line2, nil
end

local function DrawStatus(G)
    local l1, l2, prompt, isResult = StatusLines(G)
    UI.SetFitted(win.status1, l1 or '', RW - 20)
    UI.SetFitted(win.status2, l2 or '', RW - 20)
    UI.Col(win.status1, isResult and C.accent or C.text)
    local yes, no = win.promptYes, win.promptNo
    if prompt == 'draw' or prompt == 'back' or prompt == 'rematch' then
        yes:SetLabel('ACCEPT')
        no:SetLabel('DECLINE')
        yes:SetShown(true)
        no:SetShown(true)
        win.prompt = prompt
    elseif prompt == 'live' then
        yes:SetLabel('BACK TO GAME')
        yes:SetShown(true)
        no:SetShown(false)
        win.prompt = prompt
    else
        yes:SetShown(false)
        no:SetShown(false)
        win.prompt = nil
    end
    UI.Show(win.status2, win.prompt == nil)
end

local function DrawButtons(G)
    local svc = win.svc
    local a = win.actions
    local playing = G.role ~= 'watch' and not G.result
    for i = 1, 3 do a[i]:SetShown(false) end
    if playing then
        if svc:CanAbort(G) then
            a[1]:SetLabel('ABORT')
            a[1]:SetStyle('normal')
            a[1].action = 'abort'
            a[1]:SetShown(true)
            a[1]:SetEnabled(true)
        else
            a[1]:SetLabel('TAKEBACK')
            a[1]:SetStyle('normal')
            a[1].action = 'back'
            a[1]:SetShown(true)
            a[1]:SetEnabled(svc:CanTakeBack(G) and not (G.backOffer and G.backOffer.by == svc:Me()))
            a[2]:SetLabel('DRAW')
            a[2]:SetStyle('normal')
            a[2].action = 'draw'
            a[2]:SetShown(true)
            a[2]:SetEnabled(not (G.drawOffer and G.drawOffer.by == svc:Me()))
            a[3]:SetLabel('RESIGN')
            a[3]:SetStyle('danger')
            a[3].action = 'resign'
            a[3]:SetShown(true)
            a[3]:SetEnabled(true)
        end
    elseif G.role ~= 'watch' then
        a[1]:SetLabel('REMATCH')
        a[1]:SetStyle('primary')
        a[1].action = 'rematch'
        a[1]:SetShown(true)
        local waiting = G.rematch and G.rematch.by == svc:Me()
        local opponentHere = G.role == 'bot' or svc:PeerSet()[(G.white == svc:Me()) and G.black or G.white]
        a[1]:SetEnabled(not waiting and opponentHere and svc:Playing() == nil)
        a[2]:SetLabel('NEW GAME')
        a[2]:SetStyle('normal')
        a[2].action = 'new'
        a[2]:SetShown(true)
        a[2]:SetEnabled(true)
        a[3]:SetLabel('COPY PGN')
        a[3]:SetStyle('normal')
        a[3].action = 'pgn'
        a[3]:SetShown(true)
        a[3]:SetEnabled(true)
    else
        a[1]:SetLabel('COPY PGN')
        a[1]:SetStyle('normal')
        a[1].action = 'pgn'
        a[1]:SetShown(true)
        a[1]:SetEnabled(true)
        a[2]:SetLabel('STOP WATCHING')
        a[2]:SetStyle('normal')
        a[2].action = 'unwatch'
        a[2]:SetShown(true)
        a[2]:SetEnabled(true)
    end
    local n = Rules.Ply(G.g)
    local shown = win.viewPly or n
    win.nav[1]:SetEnabled(shown > 0)
    win.nav[2]:SetEnabled(shown > 0)
    win.nav[3]:SetEnabled(shown < n)
    win.nav[4]:SetEnabled(shown < n)
end

local Openings = nil
local function OpeningKey(pos)
    local fen = Rules.ToFEN(pos)
    -- pieces, side to move and castling: the first three fields
    local s1 = string.find(fen, ' ', 1, true)
    local s2 = string.find(fen, ' ', s1 + 1, true)
    local s3 = string.find(fen, ' ', s2 + 1, true)
    return string.sub(fen, 1, s3 - 1)
end

-- the opening of the moves up to `ply`: the newest known position on the way
local function OpeningName(G, ply)
    if not Openings then
        local ok, mod = pcall(import, ROOT .. 'chess/openings.lua')
        if ok then Openings = mod.NAMES else Openings = {} end
    end
    local cacheKey = G.gid .. ':' .. ply .. ':' .. table.concat(G.g.uci, ' ', 1, math.min(ply, 30))
    if win.openingKey == cacheKey then return win.openingName end
    local name = nil
    if ply <= 30 and G.g.startFen == Rules.START then
        local pos = Rules.FromFEN(Rules.START)
        for i = 1, ply do
            Rules.Make(pos, G.g.moves[i])
            name = Openings[OpeningKey(pos)] or name
        end
    elseif win.openingName then
        name = win.openingName
    end
    win.openingKey = cacheKey
    win.openingName = name
    return name
end

local function DrawInfo(G, ply)
    local mode = 'Casual'
    if G.role == 'bot' then mode = 'Against the computer' end
    if G.role == 'watch' then mode = 'Watching' end
    local tc = Net.TimeText(G.base, G.inc)
    local speed = Net.Speed(G.base, G.inc)
    if speed == 'Unlimited' then
        UI.Txt(win.info, 'Unlimited  \194\183  ' .. mode)
    else
        UI.Txt(win.info, tc .. '  \194\183  ' .. speed .. '  \194\183  ' .. mode)
    end
    local name = OpeningName(G, math.min(ply, Rules.Ply(G.g)))
    UI.SetFitted(win.opening, name or '', 360)
end

local function Render()
    if not win or IsDestroyed(win.frame) then return end
    local G = Game()
    if not G then return end
    win.frame.close:SetShown(true)
    local pos, ply = Shown(G)
    DrawBoard()
    DrawPlayers(G, pos)
    DrawMoves(G)
    DrawStatus(G)
    DrawButtons(G)
    DrawInfo(G, ply)
    UI.Show(win.picker, win.promo ~= nil)
    if win.promo then
        for i = 1, 4 do
            UI.Show(win.pickerItems[i].bg, true)
            UI.Show(win.pickerItems[i].piece, true)
        end
    end
    local title = G.white .. ' vs ' .. G.black
    UI.SetFitted(win.frame.title, 'Chess: ' .. title, W - 80)
end

----------------------------------------------------------------------------
-- moving pieces
----------------------------------------------------------------------------

local function ClearSelection()
    win.selected = nil
    win.dests = nil
    win.destsPremove = false
    win.hover = nil
end

local function Select(G, sq)
    win.selected = sq
    win.dests, win.destsPremove = Dests(G, sq)
end

local OpenPromotion

-- plays from -> to (a promotion asks for the piece first)
local function TryMove(G, from, to, fromDrag)
    local dests = win.dests or {}
    local list = dests[to]
    local premove = win.destsPremove
    ClearSelection()
    if not list then return false end
    if premove then
        win.premove = { from = from, to = to }
        Render()
        return true
    end
    local _, _, promo = Rules.Decode(list[1])
    if promo > 0 then
        OpenPromotion(G, from, to)
        Render()
        return true
    end
    local uci = Rules.MoveToUci(list[1])
    win.ownMove = { animate = not fromDrag }
    if win.svc:Move(G.gid, uci) then
        if not fromDrag then Animate(from, to) end
    end
    win.ownMove = nil
    Render()
    return true
end

local function PlayPremove(G)
    local pm = win.premove
    if not pm or not MyTurn(G) then return end
    win.premove = nil
    local legal = LegalNow(G)
    local chosen = nil
    for i = 1, table.getn(legal) do
        local f, t, promo = Rules.Decode(legal[i])
        if f == pm.from and t == pm.to and (promo == 0 or promo == Rules.QUEEN) then chosen = legal[i] end
    end
    if chosen then
        win.svc:Move(G.gid, Rules.MoveToUci(chosen))
        Animate(pm.from, pm.to)
    end
end

OpenPromotion = function(G, from, to)
    local v, col, row = VisOf(to)
    local down = row == 0
    local side = G.mine
    local kinds = { Rules.QUEEN, Rules.KNIGHT, Rules.ROOK, Rules.BISHOP }
    win.promo = { from = from, to = to }
    for i = 1, 4 do
        local item = win.pickerItems[i]
        local r = row + (i - 1)
        if not down then r = row - (i - 1) end
        UI.Place(item.bg, win.board, col * SQ, r * SQ, SQ, SQ)
        UI.Place(item.piece, win.board, col * SQ, r * SQ, SQ, SQ)
        UI.Tex(item.piece, PieceTex(kinds[i] + side))
        UI.Tex(item.bg, ART .. 'promo.png')
        item.kind = kinds[i]
    end
end

local function ChoosePromotion(kind)
    local G = Game()
    local pr = win.promo
    win.promo = nil
    if not G or not pr then
        Render()
        return
    end
    local uci = Rules.SquareName(pr.from) .. Rules.SquareName(pr.to) .. string.lower(LETTER[kind])
    win.svc:Move(G.gid, uci)
    Render()
end

-- the mouse on the board
local function OnBoardPress(event)
    local G = Game()
    if not G then return end
    if win.promo then
        win.promo = nil
        Render()
        return
    end
    if event.Modifiers.Right then
        win.premove = nil
        ClearSelection()
        Render()
        return
    end
    local sq = SqAt(event.MouseX, event.MouseY)
    if not sq then return end
    if not CanMovePieces(G) then
        ClearSelection()
        Render()
        return
    end
    -- a second click on a destination
    if win.selected and win.dests and win.dests[sq] then
        TryMove(G, win.selected, sq, false)
        return
    end
    local pos = G.g.pos
    local p = pos.b[sq]
    if p == Rules.EMPTY or Rules.SideOf(p) ~= G.mine then
        if win.premove then win.premove = nil end
        ClearSelection()
        Render()
        return
    end
    local again = win.selected == sq
    Select(G, sq)
    -- drag
    win.drag = { from = sq, again = again, moved = false }
    UI.Tex(win.dragPiece, PieceTex(p))
    local half = S(SQ) / 2
    win.dragPiece.Left:Set(event.MouseX - half)
    win.dragPiece.Top:Set(event.MouseY - half)
    Render()
    local dragger = Dragger()
    dragger.OnMove = function(d, x, y)
        if not win or not win.drag or IsDestroyed(win.dragPiece) then return end
        if not win.drag.moved then
            win.drag.moved = true
            UI.Show(win.dragPiece, true)
        end
        win.dragPiece.Left:Set(x - half)
        win.dragPiece.Top:Set(y - half)
        local over = SqAt(x, y)
        if over ~= win.hover then
            win.hover = over
            DrawBoard()
        end
    end
    dragger.OnRelease = function(d, x, y)
        d:Destroy()
        if not win or not win.drag then return end
        local drag = win.drag
        win.drag = nil
        win.hover = nil
        UI.Show(win.dragPiece, false)
        local G2 = Game()
        if not G2 then return end
        local to = SqAt(x, y)
        if to == nil or to == drag.from then
            -- a click on the piece: it stays selected (a click on a selected one drops it)
            if drag.again and not drag.moved then ClearSelection() end
            Render()
            return
        end
        if not TryMove(G2, drag.from, to, true) then Render() end
    end
    dragger.OnCancel = function(d)
        d:Destroy()
        if not win then return end
        win.drag = nil
        win.hover = nil
        UI.Show(win.dragPiece, false)
        Render()
    end
    PostDragger(win.frame:GetRootFrame(), event.KeyCode, dragger)
end

----------------------------------------------------------------------------
-- buttons
----------------------------------------------------------------------------

local function SetView(ply)
    local G = Game()
    if not G then return end
    local n = Rules.Ply(G.g)
    if ply ~= nil then ply = math.max(0, math.min(n, ply)) end
    if ply == n then ply = nil end
    local before = win.viewPly or n
    local after = ply or n
    win.viewPly = ply
    win.follow = true
    ClearSelection()
    StopAnim()
    Render()
    -- one step forward slides the piece
    if after == before + 1 and after > 0 then
        local from, to = Rules.Decode(G.g.moves[after])
        Animate(from, to)
        local cap = G.g.captured[after] ~= Rules.EMPTY
        if cap then Sound('UI_Economy_Click') else Sound('UI_Opt_Mini_Button_Click') end
    end
end

local function OnAction(action)
    local G = Game()
    if not G then return end
    local svc = win.svc
    if action == 'abort' then
        svc:Abort(G.gid)
    elseif action == 'back' then
        svc:ProposeTakeBack(G.gid)
    elseif action == 'draw' then
        if G.drawOffer and G.drawOffer.by ~= svc:Me() then
            svc:OfferDraw(G.gid)
        else
            UI.Confirm(win.frame, 'Offer a draw?', 'Offer draw', 'Cancel', function() svc:OfferDraw(G.gid) end, 'primary')
        end
    elseif action == 'resign' then
        UI.Confirm(win.frame, 'Resign this game?', 'Resign', 'Cancel', function() svc:Resign(G.gid) end)
    elseif action == 'rematch' then
        svc:OfferRematch(G.gid)
    elseif action == 'new' then
        local gid = G.gid
        svc:Close(gid)
        local ok = pcall(function() import(ROOT .. 'hub.lua').OpenTab('chess') end)
        CloseWindow()
        return
    elseif action == 'pgn' then
        local head, why = Net.ResultText(G)
        local res = G.result or '*'
        if res == '*' then res = '*' end
        local tags = {
            { 'Event', 'Nuggets lobby game' }, { 'White', G.white }, { 'Black', G.black },
            { 'Result', res }, { 'TimeControl', (G.base > 0) and (G.base .. '+' .. G.inc) or '-' },
        }
        local text = Rules.Pgn(G.g, tags, res)
        local copy = rawget(_G, 'CopyToClipboard')
        local ok, done = false, false
        if copy then ok, done = pcall(copy, text) end
        if ok and done ~= false then
            svc:Notice('PGN copied to the clipboard.')
        else
            svc:Notice('Could not copy the PGN.')
        end
    elseif action == 'unwatch' then
        svc:Close(G.gid)
        CloseWindow()
        return
    end
    Render()
end

local function OnPrompt(yes)
    local G = Game()
    if not G then return end
    local svc = win.svc
    local p = win.prompt
    if p == 'draw' then
        if yes then svc:OfferDraw(G.gid) else svc:DeclineDraw(G.gid) end
    elseif p == 'back' then
        svc:AnswerTakeBack(G.gid, yes)
    elseif p == 'rematch' then
        if yes then svc:OfferRematch(G.gid) else svc:DeclineRematch(G.gid) end
    elseif p == 'live' then
        SetView(nil)
        return
    end
    Render()
end

----------------------------------------------------------------------------
-- the window
----------------------------------------------------------------------------

local function OnServiceChange(svc, what, extra)
    if not win or IsDestroyed(win.frame) or win.svc ~= svc then return end
    -- a rematch moves the window to the new game
    if svc.active and svc.active ~= win.gid and svc.games[svc.active] then
        win.gid = svc.active
        win.viewPly = nil
        win.premove = nil
        win.legalKey = nil
        ClearSelection()
        local G = Game()
        win.flipped = G.mine == Rules.BLACK
    end
    local G = Game()
    if not G then return end
    if what == 'move' and extra and extra.gid == win.gid then
        local n = Rules.Ply(G.g)
        -- a selection made before the move may not be legal any more
        if win.selected and not win.drag then
            if MyTurn(G) or win.destsPremove then Select(G, win.selected) else ClearSelection() end
        end
        if win.viewPly ~= nil and win.viewPly >= n then win.viewPly = nil end
        win.follow = true
        Render()
        if not extra.back and not extra.jump and n > 0 and win.viewPly == nil and not win.ownMove then
            local from, to = Rules.Decode(G.g.moves[n])
            Animate(from, to)
        end
        if extra.back then
            Sound('UI_Tab_Click_01')
        elseif extra.over then
            -- the result sound follows
        elseif extra.check then
            Sound('UI_Tab_Click_02')
        elseif extra.capture then
            Sound('UI_Economy_Click')
        else
            Sound('UI_Opt_Mini_Button_Click')
        end
        if MyTurn(G) and win.premove then
            ForkThread(function()
                WaitFrames(1)
                if win and Game() == G then
                    PlayPremove(G)
                    Render()
                end
            end)
        end
    elseif what == 'game' and extra and extra.over then
        Render()
        local res = G.result
        if G.role == 'watch' or res == '*' or res == '1/2-1/2' then
            Sound('UI_Announcement_Close')
        elseif (res == '1-0' and G.mine == Rules.WHITE) or (res == '0-1' and G.mine == Rules.BLACK) then
            Sound('UI_END_Game_Victory')
        else
            Sound('UI_END_Game_Fail')
        end
    else
        Render()
    end
end

-- Build is split in parts: a function in FA's Lua may use at most 32 variables of the
-- functions around it (upvalues).

-- the board, the promotion choice and the piece being dragged
local function BuildBoard(body, frame)
    -- board
    UI.Rect(body, 'ff0c0e10', BX - 2, BY - 2, SQ * 8 + 4, SQ * 8 + 4, 1)
    local board = UI.NewGroup(body, BX, BY, SQ * 8, SQ * 8, 2)
    win.board = board
    win.boardTex = UI.Image(board, ART .. 'board_w.png', 0, 0, SQ * 8, SQ * 8, 1)
    win.check = UI.Image(board, ART .. 'check.png', 0, 0, SQ, SQ, 3)
    for v = 1, 64 do
        local row = floor((v - 1) / 8)
        local col = v - 1 - row * 8
        local cell = {}
        cell.hl = UI.Rect(board, LAST_MOVE, col * SQ, row * SQ, SQ, SQ, 2)
        cell.piece = UI.Image(board, ART .. 'wP.png', col * SQ, row * SQ, SQ, SQ, 4)
        cell.mark = UI.Image(board, ART .. 'dot.png', col * SQ, row * SQ, SQ, SQ, 5)
        win.cells[v] = cell
    end
    -- the mouse over the board
    local hit = Bitmap(board)
    hit:SetSolidColor('00000000')
    UI.Place(hit, board, 0, 0, SQ * 8, SQ * 8)
    UI.Over(hit, board, 8)
    hit.HandleEvent = function(self, event)
        if event.Type == 'ButtonPress' or event.Type == 'ButtonDClick' then
            local ok, err = pcall(OnBoardPress, event)
            if not ok then WARN('NuggetsLobby: chess board failed: ' .. tostring(err)) end
            return true
        end
        return false
    end
    -- promotion choice (over everything on the board)
    win.picker = UI.NewGroup(board, 0, 0, SQ * 8, SQ * 8, 12)
    local shade = Bitmap(win.picker)
    shade:SetSolidColor('80000000')
    UI.Place(shade, win.picker, 0, 0, SQ * 8, SQ * 8)
    UI.Over(shade, win.picker, 1)
    shade.HandleEvent = function(self, event)
        if event.Type == 'ButtonPress' then
            win.promo = nil
            Render()
            return true
        end
        return false
    end
    win.pickerItems = {}
    for i = 1, 4 do
        local item = {}
        item.bg = Bitmap(win.picker, ART .. 'promo.png')
        UI.Place(item.bg, board, 0, i * SQ, SQ, SQ)
        UI.Over(item.bg, win.picker, 3)
        item.piece = UI.Image(win.picker, ART .. 'wQ.png', 0, i * SQ, SQ, SQ, 4)
        local index = i
        item.bg.HandleEvent = function(self, event)
            if event.Type == 'MouseEnter' then
                UI.Tex(self, ART .. 'promo_hi.png')
            elseif event.Type == 'MouseExit' then
                UI.Tex(self, ART .. 'promo.png')
            elseif event.Type == 'ButtonPress' then
                local kind = win.pickerItems[index].kind
                ChoosePromotion(kind)
                return true
            end
            return false
        end
        win.pickerItems[i] = item
    end
    UI.Show(win.picker, false)
    -- the piece being dragged follows the mouse above the window
    win.dragPiece = Bitmap(frame, ART .. 'wP.png')
    win.dragPiece:DisableHitTest()
    win.dragPiece.Width:Set(S(SQ))
    win.dragPiece.Height:Set(S(SQ))
    win.dragPiece.Left:Set(0)
    win.dragPiece.Top:Set(0)
    UI.Over(win.dragPiece, frame, 40)
    UI.Show(win.dragPiece, false)
    return board
end

-- clocks, players, moves, status, actions
local function BuildSide(body, svc)
    -- under the board
    win.info = UI.Label(body, '', 12, C.dim, UI.FONT, BX, BY + SQ * 8 + 10, 6)
    win.opening = UI.Label(body, '', 12, C.dim, UI.FONT, 0, BY + SQ * 8 + 10, 6)
    UI.RightAt(win.opening, body, BX + SQ * 8)

    -- clocks and players
    local function Clock(y)
        local box = {}
        box.bg = UI.Rect(body, CLOCK_BG, RX, y, 168, 48, 3)
        box.text = UI.Label(body, '', 30, CLOCK_TEXT, UI.FONT_BIG, 0, y + 4, 6)
        UI.RightAt(box.text, body, RX + 158)
        box.SetShown = function(self, on)
            UI.Show(self.bg, on)
            UI.Show(self.text, on)
        end
        return box
    end
    win.clockTop = Clock(12)
    win.clockBottom = Clock(494)
    win.pawnTop = UI.Image(body, ART .. 's_bP.png', RX, 64, 22, 22, 4)
    win.nameTop = UI.Label(body, '', 15, C.text, UI.FONT_BOLD, RX + 26, 66, 6)
    win.pawnBottom = UI.Image(body, ART .. 's_wP.png', RX, 466, 22, 22, 4)
    win.nameBottom = UI.Label(body, '', 15, C.text, UI.FONT_BOLD, RX + 26, 467, 6)
    local function MatRow(y)
        local row = { y = y, icons = {} }
        for i = 1, 16 do
            row.icons[i] = UI.Image(body, ART .. 's_wP.png', RX, y, 22, 22, 4)
        end
        row.plus = UI.Label(body, '', 12, C.dim, UI.FONT_BOLD, RX, y + 3, 6)
        return row
    end
    win.matTop = MatRow(88)
    win.matBottom = MatRow(440)

    -- moves
    UI.Panel(body, RX, 112, RW, 288, C.panel, C.line, 2)
    local navLabels = { '|<', '<', '>', '>|' }
    win.nav = {}
    for i = 1, 4 do
        local index = i
        win.nav[i] = UI.Button(body, navLabels[i], 'ghost', RX + 4 + (i - 1) * 50, 116, 46, 24, function()
            local G2 = Game()
            if not G2 then return end
            local n = Rules.Ply(G2.g)
            local shown = win.viewPly or n
            if index == 1 then SetView(0)
            elseif index == 2 then SetView(shown - 1)
            elseif index == 3 then SetView(shown + 1)
            else SetView(nil) end
        end, 13, 8)
    end
    win.flip = UI.Button(body, 'FLIP', 'ghost', RX + RW - 62, 116, 58, 24, function()
        win.flipped = not win.flipped
        StopAnim()
        Render()
    end, 12, 8)
    UI.Rect(body, C.line, RX + 1, 142, RW - 2, 1, 4)
    for i = 1, LIST_ROWS do
        local y = LIST_Y + (i - 1) * ROW_H
        local slot = { cells = {} }
        slot.numBg = UI.Rect(body, NUM_BG, RX + 1, y, 40, ROW_H, 4)
        slot.num = UI.Label(body, '', 12, C.faint, UI.FONT, 0, y + 5, 6)
        UI.CenterX(slot.num, body, RX + 1, 40)
        for k = 1, 2 do
            local x = RX + 42 + (k - 1) * 114
            local cell = Bitmap(body)
            cell:SetSolidColor('00000000')
            UI.Place(cell, body, x, y, 113, ROW_H)
            UI.Over(cell, body, 5)
            cell.text = UI.Label(body, '', 14, C.text, UI.FONT_BOLD, x + 10, y + 3, 7)
            cell.HandleEvent = function(self, event)
                if event.Type == 'MouseEnter' then
                    self.over = true
                    Render()
                elseif event.Type == 'MouseExit' then
                    self.over = false
                    Render()
                elseif event.Type == 'ButtonPress' then
                    if self.ply then SetView(self.ply) end
                    return true
                elseif event.Type == 'WheelRotation' then
                    win.listTop = (win.listTop or 1) + ((event.WheelRotation > 0) and -1 or 1)
                    Render()
                    return true
                end
                return false
            end
            slot.cells[k] = cell
        end
        win.moveRows[i] = slot
    end
    win.noMoves = UI.Label(body, 'No moves yet', 12, C.faint, UI.FONT, 0, LIST_Y + 80, 6)
    UI.CenterX(win.noMoves, body, RX, RW)

    -- status and offers
    UI.Rect(body, C.line, RX + 1, 338, RW - 2, 1, 4)
    win.status1 = UI.Label(body, '', 13, C.text, UI.FONT_BOLD, RX + 10, 345, 6)
    win.status2 = UI.Label(body, '', 12, C.dim, UI.FONT, RX + 10, 368, 6)
    win.promptYes = UI.Button(body, 'ACCEPT', 'primary', RX + 10, 365, 122, 28, function() OnPrompt(true) end, 12, 9)
    win.promptNo = UI.Button(body, 'DECLINE', 'normal', RX + 140, 365, 122, 28, function() OnPrompt(false) end, 12, 9)

    -- actions
    win.actions = {}
    for i = 1, 3 do
        local index = i
        win.actions[i] = UI.Button(body, '', 'normal', RX + (i - 1) * 92, 405, 88, 30, function(self)
            OnAction(win.actions[index].action)
        end, 11, 8)
    end

    win.sound = UI.Toggle(body, 'Sound', RX + 184, 509, svc:Settings().sound, function(on)
        svc:SetSetting('sound', on)
    end, 8)
end

-- the clock ticker, the animation and the service listener
local function StartTicker(frame, board, svc)
    -- clocks tick: redraw ten times a second
    local frameRef = frame
    ForkThread(function()
        while win and win.frame == frameRef and not IsDestroyed(frameRef) do
            local G2 = Game()
            if G2 then
                local ok, err = pcall(function()
                    local bottom = Rules.WHITE
                    if win.flipped then bottom = Rules.BLACK end
                    DrawClock(win.clockTop, G2, 8 - bottom)
                    DrawClock(win.clockBottom, G2, bottom)
                    DrawStatus(G2)
                    -- a low clock warns once
                    if G2.role ~= 'watch' and G2.base > 0 and not G2.result and MyTurn(G2) then
                        local left = svc:ClockLeft(G2, G2.mine)
                        if left < 10 and not win.lowWarned then
                            win.lowWarned = G2.gid
                            Sound('UI_Menu_Error_01')
                        end
                    end
                end)
                if not ok then WARN('NuggetsLobby: chess clock failed: ' .. tostring(err)) end
            end
            WaitSeconds(0.1)
        end
    end)
    board.OnFrame = function(self, delta) AnimFrame() end
    board:SetNeedsFrameUpdate(true)

    win.listener = svc:Listen(OnServiceChange)
    frame.OnDestroy = function(self)
        if win and win.frame == frameRef then
            svc:Unlisten(win.listener)
            win = nil
        end
    end
end

local function Build(parent, svc)
    win = {
        svc = svc, gid = svc.active, cells = {}, posCache = {}, moveRows = {},
        flipped = false, viewPly = nil, follow = true,
    }
    local G = Game()
    win.flipped = G and G.mine == Rules.BLACK
    -- the X: a finished or watched game is let go; my running game goes on without the window
    local frame = UI.Frame(parent, 'Chess', PREF, W, H, function()
        local G2 = Game()
        if G2 and (G2.result or G2.role == 'watch') then svc:Close(G2.gid) end
        CloseWindow()
    end)
    win.frame = frame
    local body = frame.body
    win.body = body

    local board = BuildBoard(body, frame)
    BuildSide(body, svc)
    StartTicker(frame, board, svc)
    Render()
end

--- Opens the window on the service's active game (or raises it).
function Open(layer, svc)
    if not svc or not svc:Active() then return end
    if win and not IsDestroyed(win.frame) then
        if win.svc == svc and win.gid == svc.active then
            UI.Raise(win.frame)
            return
        end
        CloseWindow()
    end
    Build(layer, svc)
    Sound('UI_Announcement_Open')
end

function CloseWindow()
    if win and not IsDestroyed(win.frame) then
        local frame = win.frame
        win = nil
        frame:Destroy()
    end
    win = nil
end

function IsOpen()
    return win ~= nil and not IsDestroyed(win.frame)
end

----------------------------------------------------------------------------
-- a challenge to me: a small window with Accept and Decline
----------------------------------------------------------------------------

local function Layer()
    local ok, Games = pcall(import, ROOT .. 'minigames.lua')
    if ok and Games then return Games.Layer() end
    return nil
end

--- Every change of the service: opens the windows that open by themselves.
function OnService(svc, what, extra)
    if not extra then return end
    if what == 'games' and extra.challenge then
        ShowChallenge(svc, extra.challenge)
    elseif what == 'game' and extra.started and extra.gid and svc.active == extra.gid then
        local layer = Layer()
        if layer then Open(layer, svc) end
    elseif what == 'move' and extra.gid and not IsOpen() then
        local G = svc.games[extra.gid]
        if G and G.role == 'play' and not G.result and svc.active == extra.gid and MyTurn(G) then
            local layer = Layer()
            if layer then Open(layer, svc) end
        end
    end
end

function ShowChallenge(svc, gid)
    local c = svc.incoming[gid]
    if not c then return end
    local layer = Layer()
    if not layer then return end
    if challengeWin and not IsDestroyed(challengeWin.frame) then challengeWin.frame:Destroy() end
    local cw = { gid = gid }
    challengeWin = cw
    local frame = UI.Frame(layer, 'Chess challenge', 'NuggetsLobby_ChessChallenge_v1', 400, 176, function()
        svc:Decline(gid)
        if not IsDestroyed(cw.frame) then cw.frame:Destroy() end
    end)
    cw.frame = frame
    local body = frame.body
    local myColor = 'White'
    if c.color == 'b' then myColor = 'Black' end
    if c.random then myColor = myColor .. ' (picked at random)' end
    local tex = 'm_wK.png'
    if c.color == 'b' then tex = 'm_bK.png' end
    UI.Rect(body, 'ff5a6573', 14, 14, 48, 48, 2)
    UI.Image(body, ART .. tex, 16, 16, 44, 44, 3)
    local who = UI.Label(body, '', 16, C.text, UI.FONT_BOLD, 72, 14, 6)
    UI.SetFitted(who, c.from .. ' challenges you', 310)
    local tc = Net.TimeText(c.base, c.inc)
    local speed = Net.Speed(c.base, c.inc)
    local line = tc .. ' ' .. speed
    if speed == 'Unlimited' then line = 'No clock' end
    UI.Label(body, line .. '  \194\183  you play ' .. myColor, 12, C.dim, UI.FONT, 72, 38, 6)
    local bar = UI.Bar(body, 16, 76, 368, 4, C.accent, 3)
    UI.Button(body, 'ACCEPT', 'primary', 16, 92, 176, 36, function()
        local ok = svc:Accept(gid)
        if not IsDestroyed(cw.frame) then cw.frame:Destroy() end
        if ok then Open(layer, svc) end
    end, 13, 8)
    UI.Button(body, 'DECLINE', 'normal', 208, 92, 176, 36, function()
        svc:Decline(gid)
        if not IsDestroyed(cw.frame) then cw.frame:Destroy() end
    end, 13, 8)
    UI.PlayCue('UI_Announcement_Open')
    ForkThread(function()
        while not IsDestroyed(frame) do
            local still = svc.incoming[gid]
            if not still then
                frame:Destroy()
                return
            end
            bar:SetValue(1 - (svc:Now() - still.at) / Net.OFFER_TIMEOUT)
            WaitSeconds(0.1)
        end
    end)
end
