#!/usr/bin/env python3
"""The emulator and the port in two windows over one recorded playthrough, the
port given the pad and nothing else.

    python3 tools/beside.py                          the sessions, and their keyframes
    python3 tools/beside.py SESSION[:KEY] [--frames N] [--project DIR]
    python3 tools/beside.py SESSION[:KEY] --alone    no emulator, no window: how far the port gets

Both begin at a keyframe (one every five minutes of the play, 0 the first): the
emulator from its saved state, the port put where that state stands. From there
the emulator is given the session's own words of the pad (emu/replay.lua) and
the port the same, each at the vertical blank the game had it (godot/beside.gd);
the port's creatures, doors, chances, menus and changes of level are its own.
It is never put right, so a difference stays and grows; a panel in its window
says which frame first differed, in what, and how far apart the two are, and
Home puts it where the emulator is. emu/side.sh is the other way about: there the
port shows what the emulator has, and only the drawing is its own.

The game's side of N frames (900, a minute of play) is run by tools/recorded.py
first and kept in out/recorded, so the first start of a place takes a while. The
session is only read, and the emulator runs in the session's `replay/`, with
settings and memory cards of its own (tools/playlog.py).
"""
import argparse
import multiprocessing
import os
import shutil
import signal
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import playlog                                                       # noqa: E402
import recorded                                                      # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIDE = os.path.join(ROOT, "out", "side")


def sequences(s, key, n):
    """The game's side of n frames from a keyframe, made if it is not there."""
    os.makedirs(recorded.OUT, exist_ok=True)
    path = os.path.join(recorded.OUT, f"{s}-{key}-0-{n}.{recorded.made_by()}.json.gz")
    if not os.path.exists(path):
        print(f"готовлю {n} кадров записи (один раз для этого места)...", flush=True)
        t = time.time()
        recorded.export(path, (s, key, n, 0))
        print(f"готово за {time.time() - t:.0f} с", flush=True)
    return os.path.abspath(path)


def emulator(s, key, until, live):
    """The emulator in a window over the session, in a group of its own."""
    os.setsid()
    os.environ["KF_LIVE"] = live
    print(playlog.replay(s, key, until, window=True).rstrip(), flush=True)


def main(argv):
    if not argv:
        for s in playlog.sessions():
            print(f"{s}: точки от 0 до {playlog.keys(s)[-1][0]}")
        return 0
    a = argparse.ArgumentParser()
    a.add_argument("what")
    a.add_argument("--frames", type=int, default=900)
    a.add_argument("--project", default=recorded.PROJECT)
    a.add_argument("--alone", action="store_true")
    a = a.parse_args(argv)
    s, _, key = a.what.partition(":")
    s, key = playlog.session(s), int(key or 0)
    start = {t[0]: t[1] for t in playlog.keys(s)}[key]
    path = sequences(s, key, a.frames)
    shutil.copy(os.path.join(ROOT, "godot", "beside.gd"), a.project)
    os.makedirs(SIDE, exist_ok=True)
    live = os.path.join(SIDE, "live.txt")
    if os.path.exists(live):
        os.remove(live)
    port = subprocess.Popen(["godot-4", "--fixed-fps", "60", "--path", a.project]
                            + (["--headless"] if a.alone else ["--disable-vsync", "--audio-driver", "Dummy"])
                            + ["--script", "res://beside.gd", "--", path], env=dict(os.environ, KF_LIVE="" if a.alone else live),
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    emu = None
    try:
        for line in port.stdout:
            if line.startswith("READY"):
                emu = multiprocessing.Process(target=emulator, args=(s, key, start + a.frames, live))
                emu.start()
            elif line.startswith(("DIFF ", "BESIDE ")) or "ERROR" in line:
                print(line.rstrip(), flush=True)
    except KeyboardInterrupt:
        port.terminate()
    finally:
        port.wait()
        if emu and emu.is_alive():
            os.killpg(emu.pid, signal.SIGTERM)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
