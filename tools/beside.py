#!/usr/bin/env python3
"""The emulator and the port in two windows over one recorded playthrough, the
port given the pad and nothing else.

    python3 tools/beside.py                          the sessions, and their keyframes
    python3 tools/beside.py SESSION[:KEY] [--frames N] [--project DIR] [--quiet]
    python3 tools/beside.py SESSION[:KEY] --on       to the session's end, from one keyframe into the next
    python3 tools/beside.py SESSION[:KEY] --alone    no emulator, no window: how far the port gets

Both begin at a keyframe (one every five minutes of the play, 0 the first): the
emulator from its saved state, the port put where that state stands. From there
the emulator is given the session's own words of the pad (emu/replay.lua) and
the port the same, each at the vertical blank the game had it (godot/beside.gd);
the port's creatures, doors, chances, menus and changes of level are its own.
Nothing in it is put right at once, so a difference stays and grows; a panel in its
window says which frame first differed, in what, and how far apart the two are.
Home puts it where the emulator is, and so does it itself after ten seconds.
emu/side.sh is the other way about: there the port shows what the emulator has,
and only the drawing is its own.

The game's side of N frames (900, a minute of play) is run by tools/recorded.py
first and kept in out/recorded, so the first start of a place takes a while; with
`--on` a keyframe's whole five minutes, the next ones' made while it plays. The
session is only read, and the emulator runs in the session's `replay/`, with
settings and memory cards of its own (tools/playlog.py).
"""
import argparse
import functools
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
WHOLE = 100000                       # more frames than any keyframe has to the next


@functools.cache
def made_by():
    return recorded.made_by()


def path_of(s, key, n):
    return os.path.abspath(os.path.join(recorded.OUT, f"{s}-{key}-0-{n}.{made_by()}.json.gz"))


def sequences(s, key, n):
    """The game's side of n frames from a keyframe, made if it is not there."""
    os.makedirs(recorded.OUT, exist_ok=True)
    path = path_of(s, key, n)
    if not os.path.exists(path):
        print(f"готовлю {n} кадров записи (один раз для этого места)...", flush=True)
        t = time.time()
        recorded.export(path, (s, key, n, 0))
        print(f"готово за {time.time() - t:.0f} с", flush=True)


def the_rest(s, ks):
    """The keyframes after the first, while that one plays."""
    os.nice(10)
    for k in ks:
        sequences(s, k, WHOLE)


def stopped(fr, live):
    """Whether the emulator has stood at a frame far longer than the player did: a replay gone from the recording may
    end in an exception of its own, its window still up."""
    try:
        with open(live) as f:
            n = int(f.read(12).split()[0])       # frame n is fr[n - 1]
        return 0 < n < len(fr) and time.time() - os.path.getmtime(live) > 20 + 4 * (fr[n]["vblank"] - fr[n - 1]["vblank"]) / 60
    except (OSError, ValueError, IndexError):
        return False


def emulator(s, keys, until, live, quiet):
    """The emulator in a window over the session, in a group of its own: from each keyframe to the next, for over a
    longer way it may leave the recording."""
    os.setsid()
    signal.signal(signal.SIGTERM, signal.SIG_DFL)        # main's own is not for this one
    os.environ["KF_LIVE"] = live
    start, fr = {t[0]: t[1] for t in playlog.keys(s)}, playlog.frames(s)
    for k, end in zip(keys, [start[k] for k in keys[1:]] + [until]):
        try:
            said = playlog.replay(s, k, end, window=True, quiet=quiet, stands=lambda: stopped(fr, live))
        except SystemExit as e:              # it stood, and was ended before its report
            said = str(e)
        print(said.rstrip().rpartition("\n")[2], flush=True)
    with open(live, "w") as f:               # the port plays the rest by itself
        f.write("gone")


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
    a.add_argument("--on", action="store_true")
    a.add_argument("--quiet", action="store_true")
    a = a.parse_args(argv)
    s, _, key = a.what.partition(":")
    s, key = playlog.session(s), int(key or 0)
    start = {t[0]: t[1] for t in playlog.keys(s)}
    keys = [k for k in sorted(start) if k >= key] if a.on else [key]
    files = [path_of(s, k, WHOLE if a.on else a.frames) for k in keys]
    sequences(s, key, WHOLE if a.on else a.frames)
    if a.on:
        multiprocessing.Process(target=the_rest, args=(s, keys[1:]), daemon=True).start()
    shutil.copy(os.path.join(ROOT, "godot", "beside.gd"), a.project)
    os.makedirs(SIDE, exist_ok=True)
    live = os.path.join(SIDE, "live.txt")
    if os.path.exists(live):
        os.remove(live)
    port = subprocess.Popen(["godot-4", "--fixed-fps", "60", "--path", a.project]
                            + (["--headless"] if a.alone else ["--disable-vsync", "--audio-driver", "Dummy"])
                            + ["--script", "res://beside.gd", "--", *files], env=dict(os.environ, KF_LIVE="" if a.alone else live),
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    emu = None
    for stop in (signal.SIGINT, signal.SIGTERM):     # begun in the background it is told by either
        signal.signal(stop, signal.default_int_handler)
    try:
        for line in port.stdout:
            if line.startswith("READY"):
                emu = multiprocessing.Process(target=emulator, args=(s, keys, 0 if a.on else start[key] + a.frames, live, a.quiet))
                emu.start()
            elif line.startswith(("DIFF ", "BESIDE ")) or "ERROR" in line:
                print(line.rstrip(), flush=True)
    except KeyboardInterrupt:
        pass
    finally:
        if emu and emu.is_alive():
            os.killpg(emu.pid, signal.SIGTERM)
            emu.join()
        with open(live, "w") as f:           # the port goes at this: a Godot out of a snap takes no signal
            f.write("end")
        port.wait()
        os.remove(live)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
