#!/bin/bash
# Rebuilds the test trees and runs every test on FAF 3841 (release) and develop.
cd "$(dirname "$0")"
./setup.sh >/dev/null || exit 1
fail=0
./t_fa50.sh || fail=1
for t in t_load t_net t_opts t_games t_edge t_real; do
  for v in rel dev; do
    r=$(lua5.1 -e "FA_HARNESS='.'; VER='$v'" $t.lua 2>&1)
    last=$(echo "$r" | tail -1)
    echo "$t/$v: $(echo "$r" | grep -c '  ok  ') ok, $last"
    [ "$last" = "all passed" ] || { fail=1; echo "$r" | grep "FAIL\|ERROR\|lua5.1:" | head; }
  done
done
for h in wrapper-new wrapper-cur both mod; do
  r=$(lua5.1 -e "FA_HARNESS='.'; HOSTKIND='$h'" t_net.lua 2>&1); last=$(echo "$r" | tail -1)
  echo "t_net host=$h: $(echo "$r" | grep -c '  ok  ') ok, $last"; [ "$last" = "all passed" ] || fail=1
done
for cfg in "W=1920;H=1080;HOST=true" "W=1920;H=1080;HOST=false" "W=2560;H=1440;HOST=true" "W=2560;H=1440;HOST=false" "W=1600;H=900;HOST=true" "W=2560;H=1440;UISCALE=1.5;HOST=true" "W=1366;H=768;HOST=true;EXPECT_WIDE=false" "W=1920;H=1080;UISCALE=1.25;HOST=true;EXPECT_WIDE=false"; do
  for v in rel dev; do
    r=$(lua5.1 -e "FA_HARNESS='.'; VER='$v'; $cfg" t_ui2.lua 2>&1); last=$(echo "$r" | tail -1)
    echo "t_ui2 $v $cfg: $(echo "$r" | grep -c '  ok  ') ok, $last"; [ "$last" = "all passed" ] || { fail=1; echo "$r" | grep "FAIL\|ERROR\|lua5.1:" | head; }
  done
done
for cfg in "W=1920;H=1080" "W=1366;H=768;EXPECT_WIDE=false" "W=2560;H=1440;UISCALE=1.5"; do
  for t in t_groups t_maps; do
    for v in rel dev; do
      r=$(lua5.1 -e "FA_HARNESS='.'; VER='$v'; $cfg" $t.lua 2>&1 | grep -v '^missing textures'); last=$(echo "$r" | tail -1)
      echo "$t $v $cfg: $(echo "$r" | grep -c '  ok  ') ok, $last"; [ "$last" = "all passed" ] || { fail=1; echo "$r" | grep "FAIL\|ERROR\|lua5.1:" | head; }
    done
  done
done
for v in rel dev; do
  for cfg in "W=1920;H=1080" "W=2560;H=1440;UISCALE=1.5;HOST=false"; do
    r=$(lua5.1 -e "FA_HARNESS='.'; VER='$v'; $cfg" t_onecol.lua 2>&1 | grep -v '^missing textures'); last=$(echo "$r" | tail -1)
    echo "t_onecol $v $cfg: $(echo "$r" | grep -c '  ok  ') ok, $last"; [ "$last" = "all passed" ] || { fail=1; echo "$r" | grep "FAIL\|ERROR\|lua5.1:" | head; }
  done
done
r=$(lua5.1 -e "FA_HARNESS='.'; VER='rel'; HOST=false" t_maps.lua 2>&1); last=$(echo "$r" | tail -1)
echo "t_maps player: $last"; [ "$last" = "all passed" ] || fail=1
for t in t_chessui t_chessbot t_bomberui t_shipsui t_minesui t_soloui t_blocksui; do
  for v in rel dev; do
    r=$(lua5.1 -e "FA_HARNESS='.'; VER='$v'" $t.lua 2>&1 | grep -v '^missing textures'); last=$(echo "$r" | tail -1)
    echo "$t/$v: $(echo "$r" | grep -c '  ok  ') ok, $last"; [ "$last" = "all passed" ] || { fail=1; echo "$r" | grep "FAIL\|ERROR\|lua5.1:" | head; }
  done
done
# the games without the lobby: chess rules (perft), chess and Blast Arena services, Blast Arena bots
cd /tmp/claude-0/-home-claude/8129d6c3-ac8d-54d3-8a1e-00d9c58c2a34/scratchpad/chess
r=$(lua5.1 perft.lua | grep -c FAIL); echo "chess perft: $r failures"; [ "$r" = 0 ] || fail=1
for t in t_chessnet t_bomber_net t_ships_net t_bomber_rules t_blocks_rules t_blocks_net; do r=$(lua5.1 $t.lua 2>&1 | tail -1); echo "$t: $r"; echo "$r" | grep -q " 0 failed, warnings 0" || fail=1; done
r=$(lua5.1 t_bomber_sim.lua 3 | tail -3 | head -1); echo "bomber bots: $r"
for seed in 1 2 3; do
  for t in t_stress t_chess_stress; do r=$(lua5.1 $t.lua $seed 2>&1 | tail -1); echo "$t $seed: $r"; echo "$r" | grep -q " 0 failed, warnings 0" || fail=1; done
done
# again with FA's arithmetic: its Lua numbers are 32-bit floats (lint/f32.py rounds every result)
for seed in 4 5; do
  for t in t_stress t_chess_stress; do r=$(FA_F32=1 lua5.1 $t.lua $seed 2>&1 | tail -1); echo "f32 $t $seed: $r"; echo "$r" | grep -q " 0 failed, warnings 0" || fail=1; done
done
for t in t_chessnet t_bomber_net t_ships_net t_bomber_rules t_blocks_rules t_blocks_net; do r=$(FA_F32=1 lua5.1 $t.lua 2>&1 | tail -1); echo "f32 $t: $r"; echo "$r" | grep -q " 0 failed, warnings 0" || fail=1; done
r=$(FA_F32=1 lua5.1 perft.lua | grep -c FAIL); echo "f32 chess perft: $r failures"; [ "$r" = 0 ] || fail=1
r=$(FA_F32=1 lua5.1 item_stats.lua | head -8 | tr '\n' ' '); echo "f32 crate items: $r"
cd - >/dev/null
./f32tree.sh >/dev/null
for t in t_net t_games t_groups t_maps t_chessui t_chessbot t_bomberui t_shipsui t_minesui t_soloui t_blocksui; do
  r=$(lua5.1 -e "FA_HARNESS='.'; VER='rel'; HOSTKIND='mod'" $t.lua 2>&1 | grep -v '^missing textures'); last=$(echo "$r" | tail -1)
  echo "f32 $t: $(echo "$r" | grep -c '  ok  ') ok, $last"; [ "$last" = "all passed" ] || { fail=1; echo "$r" | grep "FAIL\|ERROR\|lua5.1:\|long decimals" | head; }
done
./setup.sh >/dev/null
exit $fail
