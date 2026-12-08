#!/bin/bash
# Static checks for what FA's Lua 5.0 fork refuses and stock Lua 5.1 accepts:
#  - at most 32 upvalues per function (MAXUPVALUES 0x20 in faf-re src/lua/LuaParser.h)
#  - no closure capturing a for-loop variable (5.0 shares one variable across iterations)
#  - no Lua 5.1-only library functions
SP=/tmp/claude-0/-home-claude/8129d6c3-ac8d-54d3-8a1e-00d9c58c2a34/scratchpad
ROOTS="/home/claude/nuggets-lobby/nuggets-lobby/games /home/claude/nuggetslobby-mod/NuggetsLobby /home/claude/nuggets-lobby/nuggets-lobby/hook"
FILES=$(find $ROOTS -name "*.lua" -not -path "*/games/minigames/*" -not -name openings.lua | sort)
fail=0
for f in $FILES; do
    sed -E 's/\bfor ([^=]+) in ([A-Za-z_][A-Za-z0-9_.]*(\[[^]]*\])?(\.[A-Za-z_]+)?) do/for \1 in pairs(\2) do/g' "$f" > /tmp/fa50.lua
    if ! luac5.1 -o /dev/null -p /tmp/fa50.lua 2>/tmp/fa50.err; then echo "FAIL syntax $f: $(cat /tmp/fa50.err)"; fail=1; continue; fi
    over=$(luac5.1 -o /dev/null -l /tmp/fa50.lua | grep -oE "^(function|main) <[^>]*>|[0-9]+ upvalues?" | paste - - | awk -F'\t' '{split($2,a," "); if (a[1]+0 > 32) print $1" "a[1]" upvalues"}')
    if [ -n "$over" ]; then echo "FAIL upvalues $f: $over"; fail=1; fi
done
cap=$(python3 $SP/lint/loopcap.py $FILES | grep -v "^hits")
if [ -n "$cap" ]; then echo "FAIL loop variable captured:"; echo "$cap"; fail=1; fi
api=$(grep -nE "string\.gmatch|\bselect\(|math\.huge|math\.fmod|table\.maxn|\b0x[0-9a-fA-F]|%f\[|table\.unpack|table\.pack" $FILES | grep -vE ":\s*--")
if [ -n "$api" ]; then echo "FAIL Lua 5.1-only:"; echo "$api"; fail=1; fi
n=$(echo "$FILES" | wc -w)
if [ $fail = 0 ]; then echo "t_fa50: $n files ok, all passed"; else echo "t_fa50: FAILED"; exit 1; fi
