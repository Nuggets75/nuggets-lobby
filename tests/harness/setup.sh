#!/bin/bash
# Builds the test trees under /tmp/nltest (run after any change to the mod or the games).
set -e
H=$(cd "$(dirname "$0")" && pwd)
T=/tmp/nltest
REPO=/home/claude/nuggets-lobby
rm -rf $T && mkdir -p $T
python3 $H/mkmaps.py >/dev/null
/home/claude/nuggetslobby-mod/build.sh $T/build >/dev/null
M() { python3 $H/mirror.py "$1" "$2" . | grep -v "^fails 0$" || true; }
# installed mods for UI-mod players
M $T/build/NuggetsLobby $T/mods/nuggetslobby
M $H/fixtures/mods $T/mods
# two copies of the UI mod installed (an older one under another uid)
M $T/build/NuggetsLobby $T/mods-two/nuggetslobby
M $H/fixtures/oldcopy $T/mods-two
M $H/fixtures/mods $T/mods-two
# the user's own mods folder (mod_info, lobbyoptions and faction hooks staged from the PC) plus the UI mod
if [ -d /mnt/user-data/uploads/mods ]; then
  M /mnt/user-data/uploads/mods $T/mods-real
  M $T/build/NuggetsLobby $T/mods-real/nuggetslobby
fi
# players without the UI mod
M $H/fixtures/mods $T/mods-stock
# the launch wrapper: games (the published release 1.0.0, and current) and lobby.lua / mapselect.lua with the hook appended
mkdir -p $T/src-old && (cd $REPO && git archive 1.0.0 nuggets-lobby/games nuggets-lobby/hook) | tar -x -C $T/src-old
M $T/src-old/nuggets-lobby/games $T/games-old
M $REPO/nuggets-lobby/games $T/games-new
for V in rel dev; do
  for F in lua/ui/lobby/lobby.lua lua/ui/dialogs/mapselect.lua; do
    mkdir -p $T/wrapper-$V/$(dirname $F)
    cat /tmp/fa-$([ $V = rel ] && echo rel || echo src)/$F > $T/wrapper-$V/$F.tmp
    printf '\n' >> $T/wrapper-$V/$F.tmp
    cat $T/src-old/nuggets-lobby/hook/$F >> $T/wrapper-$V/$F.tmp
    python3 $H/fa2lua.py $T/wrapper-$V/$F.tmp > $T/wrapper-$V/$F && rm $T/wrapper-$V/$F.tmp
  done
done
# the launch wrapper as it is now (the hook in the working tree) with the current games
for V in rel dev; do
  for F in lua/ui/lobby/lobby.lua lua/ui/dialogs/mapselect.lua; do
    mkdir -p $T/wrapper-cur-$V/$(dirname $F)
    cat /tmp/fa-$([ $V = rel ] && echo rel || echo src)/$F > $T/wrapper-cur-$V/$F.tmp
    printf '\n' >> $T/wrapper-cur-$V/$F.tmp
    cat $REPO/nuggets-lobby/hook/$F >> $T/wrapper-cur-$V/$F.tmp
    python3 $H/fa2lua.py $T/wrapper-cur-$V/$F.tmp > $T/wrapper-cur-$V/$F && rm $T/wrapper-cur-$V/$F.tmp
  done
done
echo "test trees ready in $T"
