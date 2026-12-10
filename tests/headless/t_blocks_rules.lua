-- Block Drop rules: bag, spawn, kicks, T-spins, scoring, garbage, timing, bots.
dofile('glib.lua')
local R = load('/x/blocks/rules.lua')
local pass, failc = 0, 0
local function Check(c, what) if c then pass = pass + 1 print('  ok    ' .. what) else failc = failc + 1 print('  FAIL  ' .. what) end end

local function Fill(g, y, holes)
  local skip = {}
  for _, x in ipairs(holes or {}) do skip[x] = true end
  for x = 1, R.WIDTH do if skip[x] then g.grid[y][x] = 0 else g.grid[y][x] = R.GARBAGE end end
end
local function Clear(g) for y = 1, R.ROWS do for x = 1, R.WIDTH do g.grid[y][x] = 0 end end end
local function Run(g, s, step) step = step or 1 / 60; local n = math.floor(s / step + 0.5); for i = 1, n do g:Update(step) end end

-- the bag: every 7 pieces in a row are the 7 pieces
local g = R.NewGame({ mode = 'endless', seed = 7 })
local seq = { g.cur.k }
for i = 1, 27 do g.cur = nil; g:Spawn(); table.insert(seq, g.cur.k) end
local okBag = true
for b = 0, 3 do
  local seen = {}
  for i = 1, 7 do seen[seq[b * 7 + i]] = true end
  for k = 1, 7 do if not seen[k] then okBag = false end end
end
Check(okBag, 'four bags of seven hold every piece once')
local g2 = R.NewGame({ mode = 'endless', seed = 7 })
Check(g2.cur.k == seq[1] and g2.queue[1] == seq[2] and g2.queue[5] == seq[6], 'the same seed deals the same pieces')

-- spawn: a T comes in on columns 4 to 6, flat side on row 20
g = R.NewGame({ mode = 'endless', seed = 1 })
g.cur = nil; g:Spawn(3)
local c = g:PieceCells()
local cols, rows = {}, {}
for i = 1, 7, 2 do cols[c[i]] = true; rows[c[i + 1]] = (rows[c[i + 1]] or 0) + 1 end
Check(cols[4] and cols[5] and cols[6] and not cols[3] and not cols[7], 'T spawns on columns 4-6')
Check(rows[20] == 3 and rows[21] == 1, 'T spawns flat on row 20, nub on 21')
g.cur = nil; g:Spawn(1)
c = g:PieceCells()
Check(c[1] == 4 and c[7] == 7 and c[2] == 20, 'I spawns on columns 4-7, row 20')

-- moving to the walls
g.cur = nil; g:Spawn(3)
for i = 1, 10 do g:Move(-1) end
c = g:PieceCells()
Check(math.min(c[1], c[3], c[5], c[7]) == 1, 'T moves to the left wall')
for i = 1, 10 do g:Move(1) end
c = g:PieceCells()
Check(math.max(c[1], c[3], c[5], c[7]) == 10, 'T moves to the right wall')

-- wall kick: a vertical I against the right wall turns flat by kicking left
g.cur = nil; g:Spawn(1)
g:Rotate(1)
for i = 1, 10 do g:Move(1) end
c = g:PieceCells()
Check(c[1] == 10, 'vertical I at the right wall')
Check(g:Rotate(1), 'I turns at the wall (kick)')
c = g:PieceCells()
local maxx = math.max(c[1], c[3], c[5], c[7])
Check(maxx == 10 and math.min(c[1], c[3], c[5], c[7]) == 7, 'kicked I sits on columns 7-10')

-- T-spin double
g = R.NewGame({ mode = 'versus', seed = 3 })
Clear(g)
Fill(g, 1, { 5 })
Fill(g, 2, { 4, 5, 6 })
g.grid[3][4] = R.GARBAGE
g.cur = { k = 3, r = 1, x = 4, y = 3 }
Check(g:Rotate(1), 'T turns into the slot')
local before = g.score
g:HardDrop()
Check(g.lastClear and g.lastClear.tspin == 'full' and g.lastClear.lines == 2, 'T-spin double recognised')
Check(g.score - before == 1200, 'T-spin double scores 1200 at level 1: ' .. (g.score - before))
Check(g:TakeAttack() == 4, 'T-spin double sends 4')
Check(g.b2b == true, 'back-to-back armed')

-- back-to-back quad
Clear(g)
for y = 1, 4 do Fill(g, y, { 1 }) end
g.cur = { k = 1, r = 3, x = 0, y = 6 }
before = g.score
g:HardDrop()
Check(g.lastClear.lines == 4 and g.lastClear.b2b, 'quad after a T-spin is back-to-back')
-- b2b 800*1.5 = 1200, combo 1 (50), perfect clear 2000
Check(g.lastClear.perfect, 'that quad is a perfect clear')
Check(g.score - before == 1200 + 50 + 2000 + 4, 'b2b quad + combo + perfect clear score: ' .. (g.score - before))
Check(g:TakeAttack() == 4 + 1 + 0 + 10, 'b2b quad + perfect clear attack 15')

-- a single breaks back-to-back; combo grows
Clear(g)
g.b2b = true; g.combo = -1
Fill(g, 1, { 1, 2, 3, 4 }); Fill(g, 2, { 1, 2, 3, 4, 5, 6, 7, 8 })
g.grid[3][10] = R.GARBAGE
g.cur = { k = 1, r = 0, x = 1, y = 2 }
g:HardDrop()
Check(g.lines > 0 and g.b2b == false and g.combo == 0, 'single: b2b off, combo 0')

-- garbage: waits half a second, then comes up when a piece lands without a clear
g = R.NewGame({ mode = 'versus', seed = 5 })
g:AddGarbage(3, 6)
Check(g:Waiting() == 3, '3 rows waiting')
g:HardDrop()
Check(g.grid[1][1] == 0, 'garbage not up before its delay')
Run(g, 0.6)
g:HardDrop()
local gok = true
for y = 1, 3 do for x = 1, 10 do
  local want = R.GARBAGE; if x == 6 then want = 0 end
  if g.grid[y][x] ~= want then gok = false end
end end
Check(gok, 'three garbage rows with the gap in column 6')
Check(g:Waiting() == 0, 'nothing waits any more')

-- cancelling: a double (1) takes one off 4 waiting
g = R.NewGame({ mode = 'versus', seed = 5 })
Clear(g)
g:AddGarbage(4, 2)
Fill(g, 1, { 1, 2 }); Fill(g, 2, { 1, 2 })
g.grid[3][10] = R.GARBAGE
g.cur = { k = 2, r = 0, x = 1, y = 2 }
g:HardDrop()
Check(g.lastClear and g.lastClear.lines == 2, 'O clears a double')
Check(g:Waiting() == 3 and g:TakeAttack() == 0, 'the double cancels one waiting row and sends nothing')

-- the cap: 8 rows come up at once
g = R.NewGame({ mode = 'versus', seed = 5 })
g:AddGarbage(12, 3)
Run(g, 0.6)
local k = g.cur.k
g:HardDrop()
local rowsUp = 0
for y = 1, 12 do if g.grid[y][3] == 0 and g.grid[y][4] == R.GARBAGE then rowsUp = rowsUp + 1 end end
Check(rowsUp == 8 and g:Waiting() == 4, '8 garbage rows up, 4 still waiting: ' .. rowsUp)

-- gravity: level 1 falls a row a second
g = R.NewGame({ mode = 'marathon', seed = 9, level = 1 })
local y0 = g.cur.y
Run(g, 1.02)
Check(g.cur.y == y0 - 1, 'level 1: one row in a second')
g = R.NewGame({ mode = 'marathon', seed = 9, level = 10 })
y0 = g.cur.y
Run(g, 0.5)
Check(y0 - g.cur.y >= 7 and y0 - g.cur.y <= 8, 'level 10: about 7.8 rows in half a second: ' .. (y0 - g.cur.y))
-- soft drop: 20 rows a second at level 1, a point a row
g = R.NewGame({ mode = 'marathon', seed = 9, level = 1 })
y0 = g.cur.y
g:Press('down'); Run(g, 0.5); g:Release('down')
Check(y0 - g.cur.y >= 9 and y0 - g.cur.y <= 11 and g.score == y0 - g.cur.y, 'soft drop 20 rows a second, a point each')

-- lock delay: half a second on the floor, renewed by moving
local function Land(g)
  local p = g.cur
  g:Press('down')
  while g:Fits(p.k, p.r, p.x, p.y - 1) do g:Update(1 / 60) end
  g:Release('down')
end
g = R.NewGame({ mode = 'marathon', seed = 9, level = 1 })
Land(g)
local piece = g.cur
Check(not g:Fits(piece.k, piece.r, piece.x, piece.y - 1), 'piece on the floor')
Run(g, 0.3)
g:Move(1); g:Move(-1)
Run(g, 0.3)
Check(g.cur == piece, 'moving renewed the lock delay')
Run(g, 0.3)
Check(g.cur ~= piece and g.pieces == 1, 'locked half a second after the last move')
-- 15 renewals at most
g = R.NewGame({ mode = 'marathon', seed = 9, level = 1 })
Land(g)
piece = g.cur
for i = 1, 40 do
  if g.cur ~= piece then break end
  if i % 2 == 0 then g:Move(1) else g:Move(-1) end
  Run(g, 0.1)
end
Check(g.cur ~= piece, 'moving forever does not stop it locking')

-- held left and right repeat after the delay
g = R.NewGame({ mode = 'marathon', seed = 9, level = 1 })
g.cur = nil; g:Spawn(2)  -- O on columns 5-6
local x0 = g.cur.x
g:Press('left')
Check(g.cur.x == x0 - 1, 'a press moves once at once')
Run(g, 0.1)
Check(g.cur.x == x0 - 1, 'nothing more before the delay')
Run(g, 0.2)
Check(g.cur.x == 1, 'then it runs to the wall: ' .. g.cur.x)
g:Press('right'); Run(g, 0.05)
Check(g.cur.x == 2, 'right while left is held takes over')
g:Release('right'); Run(g, 0.3)
Check(g.cur.x == 1, 'releasing right hands back to the held left')
g:Release('left')

-- hold: once per piece
g = R.NewGame({ mode = 'marathon', seed = 9 })
local first, nextK = g.cur.k, g.queue[1]
Check(g:Hold() and g.hold == first and g.cur.k == nextK, 'hold puts the piece away and takes the next')
Check(not g:Hold(), 'hold only once per piece')
g:HardDrop()
local cur2 = g.cur.k
Check(g:Hold() and g.cur.k == first and g.hold == cur2, 'after a landing, hold swaps')

-- topping out
g = R.NewGame({ mode = 'marathon', seed = 9 })
for y = 1, 21 do Fill(g, y, { ((y - 1) % 10) + 1 }) end
g:HardDrop()
Check(g.over and g.result == 'topout', 'a full field ends the game')

-- sprint ends at 40 lines; marathon levels up every 10
g = R.NewGame({ mode = 'sprint', seed = 9 })
g.lines = 39
Clear(g); Fill(g, 1, { 1, 2, 3, 4 }); g.cur = { k = 1, r = 0, x = 1, y = 2 }
g:HardDrop()
Check(g.over and g.result == 'done', 'sprint done at 40 lines')
g = R.NewGame({ mode = 'marathon', seed = 9, level = 3 })
g.lines = 9
Clear(g); Fill(g, 1, { 1, 2, 3, 4 }); g.cur = { k = 1, r = 0, x = 1, y = 2 }
g:HardDrop()
Check(g.level == 4, 'marathon from level 3 is level 4 after 10 lines')
g = R.NewGame({ mode = 'ultra', seed = 9 })
Run(g, 121, 0.25)
Check(g.over and g.result == 'done', 'ultra ends after 2 minutes')

-- the field as text and back
g = R.NewGame({ mode = 'versus', seed = 2 })
g:HardDrop(); g:HardDrop()
local text = R.BoardText(g)
local back = R.ParseBoard(text)
local same = string.len(text) == 220
for y = 1, R.SHOWN do for x = 1, 10 do if back[y][x] ~= g.grid[y][x] then same = false end end end
Check(same, 'board text round trip')
local pc = R.ParsePiece(R.PieceText(g))
Check(pc and pc.k == g.cur.k and pc.y == g.cur.y, 'piece text round trip')

-- bots play: a normal bot clears plenty of lines on level 1
local rng = load('/x/rng.lua').New(99)
local function rand() return rng:Next() end
for _, lvl in ipairs({ 'easy', 'normal', 'hard' }) do
  g = R.NewGame({ mode = 'endless', seed = 11, level = 1 })
  local bot = R.NewBot(g, lvl, rand)
  local t = 0
  while t < 240 and not g.over do bot:Update(1 / 30); g:Update(1 / 30); t = t + 1 / 30 end
  print(string.format('    %s bot: %d pieces, %d lines, over=%s', lvl, g.pieces, g.lines, tostring(g.over)))
  Check(g.lines >= 20, lvl .. ' bot clears lines in 4 minutes (' .. g.lines .. ')')
end
-- a hard bot on level 15 still places pieces
g = R.NewGame({ mode = 'endless', seed = 12, level = 15 })
local bot = R.NewBot(g, 'hard', rand)
local t = 0
while t < 60 and not g.over do bot:Update(1 / 30); g:Update(1 / 30); t = t + 1 / 30 end
print(string.format('    hard bot level 15: %d pieces, %d lines, over=%s', g.pieces, g.lines, tostring(g.over)))
Check(g.pieces > 30, 'hard bot keeps up at level 15')

print(string.format('%d passed, %d failed, warnings %d', pass, failc, WARNS or 0))
