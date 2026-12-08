Nuggets custom lobby
====================

Your own lobby changes, running on top of FAF's lobby. Standalone: no mod is
needed. Other players need nothing: the changes only affect what your lobby
shows, and the game itself is identical for everyone.

Features
--------
- Lobby options of mods that are not active are hidden, both in the option
  summary on the lobby screen and in the host's Options dialog. "Active" means
  the sim mods the host enabled, plus your own UI mods. FAF's own options are
  always shown. Hidden options keep their values; nothing about the game
  settings changes.

- Minigames button (top bar, left of Settings) opens the Minigames window:

  Liar's Dice tab
    The tables in this lobby. HOST A TABLE opens yours; everyone here who runs
    this lobby gets a chat line about it. JOIN takes a seat (2 to 8 players),
    WATCH lets you look on. Joining a game that already started, or a full
    table, makes you a watcher until the next game.

  Chess tab
    NEW GAME: pick a time control (1+0 up to 30+20, or Custom: your own
    minutes and seconds added per move, or no clock), the opponent (a player
    here or the computer, levels 1 to 6) and your colour (White, Random,
    Black). A challenge pops up for that player with Accept and Decline.
    WATCH lists the games being played here.

  Blast Arena tab
    The rooms in this lobby. HOST A ROOM opens yours; JOIN takes a seat (2 to
    8 players), WATCH lets you look on.

  Block Drop tab
    PLAY SOLO, and the versus rooms in this lobby: HOST A ROOM opens yours;
    JOIN takes a seat (2 to 8 players), WATCH lets you look on.

  Battleship tab
    Pick a player from the list (only players here who run this lobby are
    listed) and CHALLENGE: only that player gets it, and it lapses after 30
    seconds. PLAY starts a game against the computer. The tick box turns
    incoming challenges off.

  Solo games tab
    Snake, Sudoku, Minesweeper, Dragonsweeper, Lag Clicker, Block Drop.
    Lag Clicker scores are shared with the players here who run this lobby.

  Games close when the lobby closes or the game launches.

Chess
-----
The board looks and works like lichess.org: drag a piece or click it and then
its square; dots and rings show where it can go. While the other side thinks
you can premove (shown in blue; right-click cancels it). Promotion asks for
the piece. The clocks start once both sides have moved; each side has 30
seconds for its first move or the game is aborted. Under 10 seconds the clock
shows tenths. Click a move in the list (or use |< < > >|) to look back; moves
are made on the newest position. TAKEBACK asks the opponent (the computer
always agrees), DRAW offers a draw, RESIGN asks first. Before both sides have
moved, ABORT ends the game without a result. After the game: REMATCH (colours
swap), NEW GAME, COPY PGN. Threefold repetition, fifty moves, stalemate and
too little material to mate are draws. A player who leaves the lobby loses
the game. The X hides the window of a running game; it comes back when it is
your turn.

Blast Arena
-----------
A Bomberman-style battle: arrows or WASD move, Space drops a bomb, E (or
Enter) drops a trap bomb, Esc gives the keyboard back to the chat (click the
arena to play again). Bombs blow up crates; crates hide items:
  extra bomb, fire up, full fire, speed up, kick (walk into a bomb to send it
  sliding), pierce (your blasts burn on through crates), trap bombs (rare;
  invisible to others, they go off when someone else
  steps on them), shield (survives one blast) and the skull (rare): a curse for a
  while (slow, too fast, reversed keys, no bombs, dropping bombs by itself,
  short fuse) that jumps to whoever you touch.
The last one standing wins the round; when the round time runs out (1 to 3
minutes), sudden death: walls fall from the outside in and bombs drop from the
sky, a red target shows where a moment before. Every round has a new random
arena (five layouts, five looks). The host sets the wins needed (1-5), the
round time, how many items the crates hide (per player: a full room finds as
much each as two) and how good the bots are (easy, normal, hard), adds bots
and starts the match. The host's lobby runs the match; every player moves
their own commander, so moving feels instant.

Block Drop
----------
Falling blocks: move and turn the pieces so they fill rows; a full row
clears. Seven pieces, dealt in shuffled sets of all seven; the next five are
shown on the right. Keys (click the field first; Esc gives the keyboard back
to the chat):
  Left, Right (A, D)      move          Down (S)      drop faster
  Space                   drop at once  Up (W, X, E)  turn
  Z, Y or Q (or Ctrl)     turn back     C or Shift    hold the piece for later
  P                       pause (solo)
Holding left or right repeats after a moment. A landed piece can still slide
for half a second (each move gives it another half second, 15 times at most).
Turns kick off walls and other blocks. The ghost at the bottom shows where the
piece will land.
Points: 100 / 300 / 500 / 800 for 1 / 2 / 3 / 4 lines (QUAD), times the level.
T-spins (a T turned into a slot so three of its corners touch blocks) score
more; a QUAD or T-spin clear right after another is back-to-back (half as much
again); clears in a row add a combo; emptying the whole field is a perfect
clear. Soft drop gives a point a row, hard drop two.
Solo modes, each from speed 1 to 15 (level 1 falls a row a second, level 15
nearly at once): Marathon (150 lines, a level faster every 10), Sprint (40
lines against the clock), Ultra (the best score in 2 minutes), Endless. The
best of each mode and speed is kept.
Versus: every player plays their own field with the same pieces. Clears send
garbage rows to another player still in (at random): 2 lines 1, 3 lines 2,
QUAD 4, T-spin double 4, plus back-to-back, combo and perfect clear bonuses.
Your own clears first cancel garbage on its way to you (the red bar beside
your field); what is left comes up under your stack when a piece lands
without clearing a line. Topping out puts you out; the last one in wins the
round. The host sets the round wins needed (1-5), the speed at the start, how
often it gets a level faster (never, every 60, 30 or 15 seconds) and the bots
(easy, normal, hard), adds bots and starts. The host's lobby deals the pieces,
passes the garbage on and runs the bots.
Music: our own chiptune arrangement of Korobeiniki, a Russian folk song from
the 19th century (public domain); it speeds up while your stack is high. Music
and sounds can be switched off at the bottom of the window, and the Volume
slider there sets how loud both are (click or drag on it, or turn the mouse
wheel over it; 20 percent at first, saved on this PC). Lag Clicker keeps its own
volume. They are in the NuggetsBlocks sound bank (games\blocks\sounds).

Battleship
----------
Place your five ships: pick one, then a square of your sea (right click or
TURN turns it; clicking a placed ship picks it up again), or RANDOM. Then
READY. Who fires first is drawn at random. Click
a square of the enemy sea to fire; a banner says hit, miss or which ship sank,
and the lists under the seas show what is still afloat. When it is over, the
enemy fleet is shown; REMATCH asks for another game.

Minesweeper, Snake, Sudoku
--------------------------
Minesweeper: Easy, Medium or Hard. Left click digs (the first dig is always
safe), right click flags, clicking a number whose flags are all placed digs
round it. The best time of each size is kept.
Snake: three boards and three speeds, best score for each. Click the board to
start; arrow keys or WASD steer, Space pauses, Escape gives the keyboard back
to the chat. Or tick "Steer with the mouse".
Sudoku: three levels, every puzzle has exactly one solution. Click a square,
then a number (or type it). Notes writes pencil marks; Undo, Erase and Hint
do what they say (a solve with hints does not count as a best time). Numbers
that clash turn red.

Liar's Dice
-----------
Everyone rolls their dice in secret. In turn, players bid how many dice on the
WHOLE table show a face ("7 fours"). Each bid must be higher: more dice, or as
many dice with a higher face. Instead of bidding you can call:
  LIAR!     everyone shows their dice. If the bid was too high, the bidder
            loses; if it holds, you lose.
  SPOT ON!  (Traditional rules) you say the bid is exactly right. If it is,
            everyone else loses; if not, you lose.
Traditional rules: the one is a gold STAR and is wild: it counts as every
face, except in a bid on stars. Basic rules: plain ones, nothing wild, no
Spot on.
A loss costs a life (default 3 lives) or a die, as the host sets. Out of lives
or dice and you are out; the last player in wins. Whoever lost starts the next
round.

The host sets, before the game: rules (Traditional / Basic), what a loss costs
(a life / a die), lives (1-5), dice (3-6), turn time (15-90 s), and can add
bots (up to 8 seats) or take seats off the table. START GAME needs 2 seats.
After a game, NEW GAME takes everyone back to the table.

At the table: your dice are at the bottom. Pick a face, set the number with
- and +, then BID. Faces you cannot bid are greyed out. When the timer runs
out, a move is made for you.
After a call everyone's dice are shown: gold-ringed dice show the bid's face,
blue-ringed stars are wild dice that count for it, grey dice do not count. Bids of this round and what happened at the table
are listed on the right.
Hide keeps your seat and closes the window; it comes back when it is your
turn. The X leaves the table (it asks first during a game; for the host it
closes the table for everyone).
A player who leaves the lobby is taken off the table after a few seconds; if
that happens during the bidding, everyone rolls again. If the host leaves,
the table closes.
The host's lobby rolls the dice and runs the table; every player's window only
receives their own dice until a call reveals them all.

Compatibility
-------------
Players on the normal lobby are unaffected: their game log shows at most two
"Unknown message type: NuggetsLobbyHello" lines per player here who runs this
lobby. Game messages only go to players who run it.

Check the game log for "NuggetsLobby" lines to see what loaded.

Install
-------
1. Copy init_nuggets.lua into  C:\ProgramData\FAForever\bin\
2. Copy this nuggets-lobby folder into  C:\ProgramData\FAForever\
   (so it sits next to bin)
3. Right-click nuggets-lobby\wrapper.exe > Properties > tick "Unblock" if shown.
4. Tell the client to start the game through wrapper.exe:

   FAF Rust client (the field is hidden on Windows, so edit the file):
   a. Quit the client completely, including from the tray.
   b. Open in Notepad:
      %APPDATA%\FAForever\FAForever Client\config\settings.json
   c. Find      "launchWrapper": ""
      Change to "launchWrapper": "C:\\ProgramData\\FAForever\\nuggets-lobby\\wrapper.exe"
      (double backslashes are required in this file)
      If "launchWrapper" is not in the file, add that line inside the "game": { } block.
   d. Save and start the client.

   FAF Java client:
   Settings > Forged Alliance > executable decorator. Replace  "%s"  with:
   "C:\ProgramData\FAForever\nuggets-lobby\wrapper.exe" %s

5. Host a custom game.

Updating
--------
Copy the new files over the old ones (init_nuggets.lua into bin when an
update includes it). Changes take effect the next time the game starts.
Everyone who should play the lobby's games together needs the same version.

If something does not work
--------------------------
Send these two files:
- C:\ProgramData\FAForever\nuggets-lobby\wrapper.log   (what the wrapper did)
- the game log of that launch. Search it for "NuggetsLobby".

Undo
----
Rust client: quit it, set "launchWrapper" back to "" in settings.json.
Java client: set the executable decorator back to "%s".
The game then starts exactly as before. Nothing of FAF's was modified.

Known limitation
----------------
The Rust client's "Borderless window" option does not apply while the wrapper
is in use: the client looks for the window of the process it started, which
is now wrapper.exe rather than the game.

What is in here
---------------
wrapper.exe   Started by the client instead of the game. If init_nuggets.lua
              sits next to the game, it writes init_nuggets_launch.lua there
              (the client's own init file first, then init_nuggets.lua) and
              starts the game with it. Every other argument is passed through
              unchanged. Waits for the game, passes its exit code back to the
              client, and closes the game if the client kills it. Replays pass
              through unchanged. Writes wrapper.log next to itself each launch.
hook\         Lobby code the game appends to its own files of the same path
              (mounted at /nuggetshook):
              lua\ui\lobby\lobby.lua         the lobby screen
              lua\ui\dialogs\mapselect.lua   the host's map and Options dialog
games\        The lobby's games (mounted at /nuggetslobby):
              hub.lua         the Minigames window
              ui.lua          the look shared by the Minigames and Liar's Dice
                              windows; art\ has their icons
              minigames.lua   opens the Solo games, runs the bundled ones below
              liarsdice\      Liar's Dice: rules.lua (the rules), bot.lua (the
                              bots, and moves for players whose time ran out),
                              table.lua (tables, joining, the host's game),
                              view.lua (the table window), art\
              chess\          Chess: rules.lua (the rules), bot.lua (the
                              computer), net.lua (challenges, games between
                              players, watching), view.lua (the board),
                              openings.lua (opening names), art\, CREDITS.txt
              bomber\         Blast Arena: rules.lua (the match, maps, bots),
                              net.lua (rooms, the host's match), view.lua (the
                              window), art\
              blocks\         Block Drop: rules.lua (the game, the bots), net.lua
                              (versus rooms, rounds, garbage), view.lua (the
                              window), art\, sounds\ (the NuggetsBlocks bank)
              battleship\     Battleship: rules.lua (the rules, the computer),
                              net.lua (challenges, games), view.lua (the
                              window), art\
              minesweeper.lua, snake.lua, sudoku.lua (art\ has their pictures)
              minigames\      a copy of the Minigames mod's game files
                              (Dragonsweeper and Lag Clicker; its chess,
                              Battleship and Minesweeper are not used) with
                              their paths pointed here. Changes to the mod do not reach
                              this copy by themselves. CREDITS.txt lists the
                              music licences.
              minigames\sounds and blocks\sounds are mounted at /sounds,
              each unless an installed mod already has sound banks with the
              same names.
source\       Go source of wrapper.exe. Build it yourself with:
              set GOOS=windows& go build -ldflags "-H=windowsgui" -o ..\wrapper.exe .
