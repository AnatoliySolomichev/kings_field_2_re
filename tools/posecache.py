#!/usr/bin/env python3
"""Which models are posed: the twelve slots model_animate keeps them in.

    python3 tools/posecache.py --check      the game's own frames of it, whole
    python3 tools/posecache.py --export D   posecheck.json for the self-test

`model_animate` (`0x800431e8`) keeps the vertices of each model it poses in
one of twelve slots (0x14 bytes at `0x801aab64`: +0 the age, +2 the model, +4
the animation, +6 the segment, +8 the pose it goes to, +0xc the vertices, +0x10
the owner's word, which points back). `render_frame` ages them all to 1 before
it draws (`pose_cache_age`), a model posed makes its own 2, taking the first
free one if it has none, and `resource_sweep`, the frame's last call, frees
what is still 1. So a slot is held through the frame after the one it was last
drawn in, and past twelve a model asks in vain: it is drawn as it stands, off
its own vertices, and the weapon in the hand not at all.

**`--check`** runs the four routines as render_frame and the draws call them,
the vertices' memory the game's own malloc over a snapshot's heap: strewn
owners that come and go, some with models of no animation, a model changed
under an owner now and then. `--export` writes the runs, by which the
self-test holds `godot/posecache.gd` answer by answer and slot by slot.
"""
import json
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ANIMATE, AGE, SWEEP, FLUSH = 0x800431E8, 0x80043858, 0x80043940, 0x800438E0
SLOTS, TABLE, OBJECT = 0x801AAB64, 0x801A92B0, 0x1F800010
ACTOR_OWNER, STRIDE, HELD_OWNER = 0x80185DA8 + 0x5C, 0x88, 0x801B259C


def models(ram):
    """The models in a snapshot's memory: (number, whether it has animations,
    its first object's vertices)."""
    out = []
    for n in range(0x28, 0x100):
        p = struct.unpack_from("<I", ram, (TABLE + 4 * n) & 0x1FFFFF)[0]
        if not 0x80010000 <= p < 0x80200000:
            continue
        if n >= 0x80 and ram[(p - 0xC) & 0x1FFFFF] not in (1, 2):
            continue
        anims, _tmd = struct.unpack_from("<II", ram, (p + 4) & 0x1FFFFF)
        if anims < 0x40:
            out.append((n, anims))
    return out


def runs(n=120, frames=12, seed=0x5C):
    import memcard
    import mipsrun
    rng = random.Random(seed)
    snaps = [open(p, "rb").read() for p in memcard._snapshots()]
    snaps = [r for r in snaps if sum(1 for _n, a in models(r) if a) >= 3]
    out = []
    for i in range(n):
        ram = snaps[i % len(snaps)]
        cpu = mipsrun.CPU(bytearray(ram))
        cpu.call(FLUSH)
        have = models(ram)
        moving = [m for m in have if m[1]]
        still = [m for m in have if not m[1]]
        owners = {k: rng.choice(moving) for k in range(rng.choice((4, 11, 13, 20)))}
        if still:
            owners[len(owners)] = rng.choice(still)
        steps = []
        for _f in range(frames):
            if rng.random() < 0.15:
                owners[rng.choice(sorted(owners))] = rng.choice(have)
            chance = rng.choice((0.4, 0.8, 1.0))
            asks = []
            cpu.call(AGE)
            for k in sorted(owners):
                if rng.random() > chance:
                    continue
                m, anims = owners[k]
                p = struct.unpack_from("<I", cpu.ram, (TABLE + 4 * m) & 0x1FFFFF)[0]
                obj = p + struct.unpack_from("<I", cpu.ram, (p + 8) & 0x1FFFFF)[0]
                struct.pack_into("<I", cpu.scratch, OBJECT - 0x1F800000, obj)
                verts = struct.unpack_from("<I", cpu.ram, (obj + 0x10) & 0x1FFFFF)[0]
                at = HELD_OWNER if k == 0 else ACTOR_OWNER + STRIDE * k
                got = cpu.call(ANIMATE, at, m, rng.randrange(anims) if anims else 0,
                               rng.randrange(0x200), verts)
                asks.append([k, m, 1 if anims else 0, got if got < 2 else 2])
            cpu.call(SWEEP)
            slots = []
            for s in range(12):
                o = (SLOTS + 0x14 * s) & 0x1FFFFF
                age, model = struct.unpack_from("<hH", cpu.ram, o)
                own = struct.unpack_from("<I", cpu.ram, o + 0x10)[0]
                slots.append([age, model, 0 if own == HELD_OWNER else (own - ACTOR_OWNER) // STRIDE]
                             if age else [0, 0, 0])
            steps.append({"asks": asks, "slots": slots})
        out.append(steps)
    return out


def check(out=sys.stdout, n=120):
    rs = runs(n)
    asks = [a for r in rs for s in r for a in s["asks"]]
    vain = sum(1 for a in asks if a[3] == 0)
    ok = 0
    for r in rs:
        good = True
        for s in r:
            posed = {a[0] for a in s["asks"] if a[3] == 2}
            held = {x[2] for x in s["slots"] if x[0]}
            good &= posed == held and all(x[0] in (0, 2) for x in s["slots"])
        ok += good
    print(f"  the twelve poses, the game's own frames: {ok} of {n} runs whole, {len(asks)} models "
          f"asked for, {vain} with no slot left", file=out)
    return ok == n


def export(out_dir):
    path = os.path.join(out_dir, "posecheck.json")
    with open(path, "w") as f:
        json.dump({"_note": "tools/posecache.py: the game's own model_animate and its cache",
                   "runs": runs()}, f, separators=(",", ":"))
    return path


def main():
    a = sys.argv[1:]
    if a and a[0] == "--check":
        sys.exit(0 if check() else 1)
    if a and a[0] == "--export":
        print(export(a[1] if len(a) > 1 else os.path.join(
            os.path.dirname(os.path.abspath(__file__)), "..", "out", "godot")))
        return
    print(__doc__.strip().splitlines()[0])


if __name__ == "__main__":
    main()
