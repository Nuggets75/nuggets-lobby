#!/bin/bash
# Assembles the Nuggets Lobby UI mod: the mod's own files (NuggetsLobby next to this script)
# plus the games from nuggets-lobby/games.
#   build.sh [outdir]   -> <outdir>/NuggetsLobby (default /tmp/nl-build)
set -e
HERE=$(cd "$(dirname "$0")" && pwd -P)
REPO=$(cd "$HERE/../nuggets-lobby" && pwd)
OUT=${1:-/tmp/nl-build}
rm -rf "$OUT" && mkdir -p "$OUT/NuggetsLobby"
cp -r "$HERE/NuggetsLobby/." "$OUT/NuggetsLobby/"
cp -r "$REPO/games" "$OUT/NuggetsLobby/games"
# the sound banks (Lag Clicker's, Block Drop's) go in the mod's sounds folder, which FAF
# mounts at /sounds
mkdir -p "$OUT/NuggetsLobby/sounds"
for dir in minigames/sounds blocks/sounds; do
  mv "$OUT/NuggetsLobby/games/$dir/"* "$OUT/NuggetsLobby/sounds/"
  rmdir "$OUT/NuggetsLobby/games/$dir"
done
# no mod_info.lua below the mod's own (FAF would list it as another mod)
test "$(find "$OUT/NuggetsLobby" -iname mod_info.lua | wc -l)" = 1
echo "built $OUT/NuggetsLobby"
