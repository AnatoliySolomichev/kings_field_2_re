#!/usr/bin/env bash
# The game and the port side by side: play in the emulator, and the port beside
# it stands where the game stands and shows what the game has -- the creatures,
# the doors, every object and the flying effects -- with nothing of its own
# running, so a difference on the screen is a difference in how the two draw.
# The session is recorded as under bp29.lua.
#
# And the level map in the browser (tools/livemap.py): every thing to be had on
# the level the game is on -- lying about, in a chest, a barrel or a body, on a
# creature to be killed, from a person -- the player on it, and what has been
# taken already. It follows the emulator through out/livemap/ram.bin, which
# bp29.lua writes under KF_LIVE. A map page left open from the last time
# follows the new map, and no second one is opened. The map stays up when the
# port is closed: python3 tools/livemap.py stop.
#
#   ./emu/side.sh
set -euo pipefail
cd "$(dirname "$0")"
./run.sh stop >/dev/null 2>&1 || true
(cd .. && mkdir -p out && setsid nohup python3 tools/livemap.py --open > out/livemap.log 2>&1 < /dev/null &)
sleep 1
export KF_LIVE=1
./run.sh debug bp29.lua
cd ../out/godot
exec godot-4 --path . res://world00.tscn -- --follow
