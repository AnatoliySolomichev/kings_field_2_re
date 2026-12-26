#!/usr/bin/env python3
"""A frame of the world drawn again, packet for packet.

    python3 tools/worlddraw.py --check         every snapshot of the world
    python3 tools/worlddraw.py door1           one, and what is left over

A snapshot of the world holds the buffer the console last sent whole
(tools/gpuframe.py) and the state it was drawn from. `mipsrun.world` runs the
game's own drawing over that state -- the compass, the panel, the banner,
draw_terrain, render_walk, the planes' tints, the fade and the two
rectangles, the GTE's commands in Python -- and every packet it files must be
one the console sent: the place, the picture, the colour, the page, the
CLUT, to the unit.

What does not move between two frames is held exactly: the terrain, the
panel and the compass on every snapshot, everything on those where nothing
walks. The creatures and the flames are a frame further on in the state than
in the picture, and the sky is not drawn again: render_walk puts sky_on out
once it has drawn it.
"""
import collections
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gpuframe
import mipsrun

COMPASS, PANEL, BANNER, TERRAIN, WALK = 0x8003C35C, 0x80041E68, 0x80041D9C, 0x8003BFD0, 0x80040AE4
OVER = (0x8003D280, 0x8003D38C, 0x8003D41C, 0x8003D568, 0x8003D64C, 0x8003D79C)
WORLD = ("a1", "a2", "b", "c", "chest1", "chest2", "door1", "door2", "lvl2", "save0", "silv1", "silv2")
STILL = ("door1", "door2", "save0")            # nothing in them walks
SKY_DEPTH = 0x1FFE


def key(p):
    return (p["kind"],) + tuple(str(p.get(k)) for k in ("pts", "x", "y", "w", "h", "uvs", "u", "v", "clut", "tpage",
                                                        "rgb", "rgbs", "semi", "abr"))


def again(name, calls):
    """[the packets drawn again, those of them the console sent, those it sent]"""
    ram = gpuframe.load(name)
    sent = gpuframe.frame(ram, ram[mipsrun.DRAW_BUFFER & 0x1FFFFF] ^ 1)
    cpu = mipsrun.world(ram, calls)
    ours = gpuframe.frame(cpu.ram, cpu.ram[mipsrun.DRAW_BUFFER & 0x1FFFFF])
    a, b = (collections.Counter(key(p) for _d, p in f) for f in (sent, ours))
    return sum(b.values()), sum((a & b).values()), [(d, p) for d, p in sent if d != SKY_DEPTH], a, b


def check(out=sys.stdout):
    good = True
    for what, names, calls in (("the terrain, the panel and the compass", WORLD, (COMPASS, PANEL, TERRAIN)),
                               ("the whole of a frame nothing walks in, but the sky", STILL,
                                (COMPASS, PANEL, BANNER, TERRAIN, WALK) + OVER)):
        n = ok = sent = seen = 0
        for name in names:
            if not os.path.exists(os.path.join(gpuframe.ROOT, "out", "snap", name + ".ram")):
                continue
            drawn, alike, theirs, _a, _b = again(name, calls)
            n, ok, sent, seen = n + drawn, ok + alike, sent + len(theirs), seen + 1
        whole = "" if names is WORLD else f", of the {sent} it sent"
        print(f"  {what}: {ok} of {n} packets as the console sent them{whole}, {seen} snapshots", file=out)
        good = good and ok == n and (names is WORLD or sent == n)
    return good


if __name__ == "__main__":
    if "--check" in sys.argv:
        sys.exit(0 if check() else 1)
    n, ok, _sent, a, b = again(sys.argv[1], (COMPASS, PANEL, BANNER, TERRAIN, WALK) + OVER)
    print(f"{n} drawn, {ok} of them sent, {sum(a.values())} sent; left of each, by kind: "
          f"{collections.Counter(k[0] for k in (a - b).elements())} {collections.Counter(k[0] for k in (b - a).elements())}")
