#!/bin/bash
# Rewrites the games in the UI-mod test tree for float32 arithmetic (see lint/f32.py).
T=/tmp/nltest/mods/nuggetslobby/games
H=$(cd "$(dirname "$0")" && pwd)
n=0
for f in $(find $T -name "*.lua" -not -path "*/minigames/*" -not -name openings.lua); do
    python3 $H/../lint/f32.py "$f" > "$f.f32" && mv "$f.f32" "$f" || { echo "f32 failed: $f"; exit 1; }
    n=$((n+1))
done
echo "float32 rewrite: $n files"
