#!/bin/bash
# add missing engine globals until the test script stops complaining about them
for i in $(seq 1 80); do
  out=$(lua5.1 -e "FA_HARNESS='.'" "$1" 2>&1 | grep -o 'nonexistent global variable "[A-Za-z_0-9]*"' | head -1 | sed 's/.*"\(.*\)"/\1/')
  [ -z "$out" ] && break
  grep -q "^function $out()" engine_auto.lua && { echo "stuck on $out"; break; }
  printf '%s ' "$out"
  echo "function $out() return nil end" >> engine_auto.lua
done; echo
lua5.1 -e "FA_HARNESS='.'" "$1" 2>&1 | grep -v "config.lua:58: in function" | tail -${2:-8}
