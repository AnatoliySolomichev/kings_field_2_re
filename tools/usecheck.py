#!/usr/bin/env python3
"""Run godot/usecheck.gd over the levels built into out/godot and count the
script errors each raises, grouped by where.

    python3 tools/usecheck.py            every level with a worldNN.tscn
    python3 tools/usecheck.py 0 17       those levels
    python3 tools/usecheck.py --fight    the creatures instead: the player
                                         before each, attack and magic pressed
    python3 tools/usecheck.py --talk     the creatures with a conversation:
                                         USE and cancel, the lines and services

It is slow -- a minute and more a level, the player put before 25 of its
objects in turn with USE pressed -- so it is not one of build.py's steps;
run it after a change to how the port's parts hand rows to one another,
and after a handover. Exit 1 when any level raised a script error. A level
built before gridNN.bin and placeNN.bin existed runs without its grid; build
it again before believing an error there.
"""
import collections
import glob
import os
import re
import shutil
import subprocess
import sys

OUT = "out/godot"


def run(lv, godot, mode=""):
    r = subprocess.run([godot, "--headless", "--path", OUT, "--script", "res://usecheck.gd",
                        "--", str(lv)] + ([mode] if mode else []),
                       capture_output=True, text=True, timeout=900)
    lines = (r.stdout + r.stderr).splitlines()
    where = collections.Counter()
    for i, line in enumerate(lines):
        if "SCRIPT ERROR" in line:
            at = next((x.strip() for x in lines[i + 1:i + 3] if x.strip().startswith("at:")), "")
            where[(line.strip(), at)] += 1
    summary = next((x for x in lines if x.startswith("usecheck: level")), "usecheck: did not finish")
    return where, summary


def main():
    godot = shutil.which("godot-4") or shutil.which("godot")
    if not godot:
        print("godot not found")
        return 1
    shutil.copyfile("godot/usecheck.gd", f"{OUT}/usecheck.gd")
    mode = "fight" if "--fight" in sys.argv else "talk" if "--talk" in sys.argv else ""
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if args:
        levels = [int(a) for a in args]
    else:
        levels = sorted(int(re.search(r"world(\d\d)\.tscn", p).group(1))
                        for p in glob.glob(f"{OUT}/world[0-9][0-9].tscn"))
    bad = 0
    for lv in levels:
        where, summary = run(lv, godot, mode)
        n = sum(where.values())
        bad += n
        stale = "" if os.path.exists(f"{OUT}/grid{lv:02d}.bin") else " (an old build: no grid)"
        print(f"level {lv}: {n} script errors{stale}; {summary[len('usecheck: '):]}")
        for (msg, at), c in where.most_common(4):
            print(f"   {c} x {msg} {at}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
