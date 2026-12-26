#!/usr/bin/env python3
"""Run godot/usecheck.gd over the levels built into out/godot and count the
script errors each raises, grouped by where.

    python3 tools/usecheck.py            every level with a worldNN.tscn
    python3 tools/usecheck.py 0 17       those levels
    python3 tools/usecheck.py --fight    the creatures instead: the player
                                         before each, attack and magic pressed
    python3 tools/usecheck.py --talk     the creatures with a conversation:
                                         USE and cancel, the lines and services
    python3 tools/usecheck.py --play 1   the game played by nobody instead
                                         (godot/playcheck.gd): a pad at random,
                                         by that seed, ten minutes of the game's
                                         time a level, the menus, the pads and
                                         the deaths as they come; a world that
                                         stands a minute counts as an error
    python3 tools/usecheck.py -j 6       six levels side by side (about 650 MB
                                         of memory each)
    python3 tools/usecheck.py --out DIR  over a copy of out/godot, so that
                                         build.py may rebuild level 0 meanwhile

It is slow -- a minute and more a level, the player put before 25 of its
objects in turn with USE pressed -- so it is not one of build.py's steps;
run it after a change to how the port's parts hand rows to one another,
and after a handover. Exit 1 when any level raised a script error. A level
built before gridNN.bin and placeNN.bin existed runs without its grid; build
it again before believing an error there.
"""
import collections
import concurrent.futures
import glob
import os
import re
import shutil
import subprocess
import sys

OUT = "out/godot"
FRAMES = 36000                       # of --play, sixty a second


def run(lv, godot, mode="", out=OUT, play=None):
    of = "usecheck" if play is None else "playcheck"
    try:
        r = subprocess.run([godot, "--headless", *(["--fixed-fps", "60"] if play is not None else []), "--path", out,
                            "--script", f"res://{of}.gd", "--", str(lv)] + ([mode] if mode else [])
                           + ([play, str(FRAMES)] if play is not None else []),
                           capture_output=True, text=True, timeout=1800 if play is not None else 900)
    except (subprocess.TimeoutExpired, OSError) as e:   # one level, not the whole run
        return collections.Counter({(f"SCRIPT ERROR: the run did not end: {e}", ""): 1}), \
            "usecheck: did not finish"
    lines = (r.stdout + r.stderr).splitlines()
    where = collections.Counter()
    for i, line in enumerate(lines):
        if "SCRIPT ERROR" in line:
            at = next((x.strip() for x in lines[i + 1:i + 3] if x.strip().startswith("at:")), "")
            where[(line.strip(), at)] += 1
        elif line.startswith("playcheck "):      # STUCK, OUT
            where[(line, "")] += 1
    summary = next((x for x in lines if x.startswith(of + ": level")), of + ": did not finish")
    return where, summary


def main():
    godot = shutil.which("godot-4") or shutil.which("godot")
    if not godot:
        print("godot not found")
        return 1
    a = sys.argv[1:]
    out, jobs, levels, play = OUT, 1, [], None
    while a:
        x = a.pop(0)
        if x == "--out":
            out = a.pop(0)
        elif x == "-j":
            jobs = int(a.pop(0))
        elif x == "--play":
            play = a.pop(0)
        elif not x.startswith("--"):
            levels.append(int(x))
    for f in ("usecheck.gd", "playcheck.gd"):
        shutil.copyfile(f"godot/{f}", f"{out}/{f}")
    mode = "fight" if "--fight" in sys.argv else "talk" if "--talk" in sys.argv else ""
    if not levels:
        levels = sorted(int(re.search(r"world(\d\d)\.tscn", p).group(1))
                        for p in glob.glob(f"{out}/world[0-9][0-9].tscn"))
    bad = 0
    # each level a Godot of its own; the threads only wait on them
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, jobs)) as ex:
        runs = ex.map(lambda lv: run(lv, godot, mode, out, play), levels)
        for lv, (where, summary) in zip(levels, runs):
            n = sum(where.values())
            bad += n
            stale = "" if os.path.exists(f"{out}/grid{lv:02d}.bin") else " (an old build: no grid)"
            print(f"level {lv}: {n} script errors{stale}; {summary.split(': ', 1)[1]}", flush=True)
            for (msg, at), c in where.most_common(4):
                print(f"   {c} x {msg} {at}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
