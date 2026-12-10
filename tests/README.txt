Tests of the Nuggets lobby
==========================

What every build of the UI mod and the games went through. It is a snapshot of the
workspace the code was written in: the scripts use that workspace's absolute paths
(/home/claude/nuggets-lobby, /home/claude/nuggetslobby-mod = this repo's mod folder, and the
folder these files were in), so a new setup has to adjust them first.

harness/   FAF's real lobby code on a stand-in engine, under stock Lua 5.1
  run_all.sh      everything below; every line must say "all passed" / "0 failed"
  setup.sh        builds the test trees in /tmp/nltest (run it after every change): the UI
                  mod (mod/build.sh), installed-mod fixtures, the launch wrapper's hook on
                  FAF's lobby.lua as released (tag 1.0.0) and as it is now
  fa.lua          the engine: file system, import, threads, lobby messages between several
                  players in one process, prefs, sounds (recorded in FA_SOUNDS)
  fakeui.lua      the UI controls (layout, depth, hit tests, keyboard focus, text sizes);
                  engine_auto.lua the remaining engine functions
  fa_strict.lua   FA's differences from stock Lua 5.1: strict globals, table.concat of strings
                  only, Lua 5.0 table.getn, the GC hazard of debug.setupvalue
  fa2lua.py       FA's Lua dialect to stock Lua (for k, v in t do / != / continue);
                  mirror.py copies a tree through it
  t_*.lua         the tests: t_load / t_net / t_opts / t_games / t_edge / t_real (loading,
                  lobby messages, mod options), t_ui2 (the wide layout at 8 screen sizes),
                  t_groups / t_maps (option groups, the one-column view, map window),
                  t_onecol (a lobby opening in the one-column view), t_chessui, t_chessbot,
                  t_bomberui, t_shipsui, t_minesui, t_soloui, t_blocksui (the games' windows,
                  driven by clicks and keys; Dump() renders a screen to PNG with render.py)
  t_fa50.sh       what FA's Lua 5.0 refuses and stock Lua accepts: more than 32 upvalues,
                  closures over a for-loop variable, 5.1-only library functions
  f32tree.sh      rewrites the games for 32-bit float arithmetic (FA's numbers), with
                  ../lint/f32.py, for a second run
  mkmaps.py       fixture maps; fixtures/ the installed mods for the tests
headless/  the games without the lobby (glib.lua: lobby messages with delay and loss)
  perft.lua (chess move generation), t_chessnet, t_chess_stress, t_bomber_rules,
  t_bomber_net, t_bomber_sim (bot rounds), t_ships_net, t_stress, t_blocks_rules,
  t_blocks_net, item_stats / crate_stats (Blast Arena items), bottest (chess bot)
lint/      f32.py (float32 rewrite), loopcap.py (loop-variable closures)

Needed besides lua5.1, luac5.1 and Python 3 (Pillow for the screen renders):
- FAF's Lua: github.com/FAForever/fa, branch deploy/faf (the release) in /tmp/fa-rel and
  deploy/fafdevelop in /tmp/fa-src; /tmp/vfs-rel and /tmp/vfs-dev are their lua, loc and etc
  folders run through fa2lua.py. render.py reads textures from /tmp/fa-rel.
- harness/fixtures/scmp_009/: SCMP_009_scenario.lua and SCMP_009_save.lua of the game's map
  Seton's Clutch (game files, not kept here).
- t_fa50.sh's 32-upvalue rule comes from github.com/FAForever/faf-re (src/lua/LuaParser.h).
