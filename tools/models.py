#!/usr/bin/env python3
"""Which models are in memory: the heap they are read into as they are seen.

    python3 tools/models.py              what each level asks of the heap
    python3 tools/models.py --check      the game's own frames of it, whole
    python3 tools/models.py --export D   models.json and modelcheck.json

`render_walk` marks the model of everything it would draw and after each of
its loops hands the marks to **`models_keep`** (`0x800409c8`): the creatures'
(`(0, 0, 0x80, 0x80)`: MO.T's entry i into `model_table[0x80 + i]`), the
objects' (`(0, 0x80, 0x100, 0x118)`: entry 0x80 + the type) and the level's
own (`(1, 32 level, 32 level + 0x22c, 0x20)`: MOF.T). A marked model with no
block is asked for -- a block of the heap at `0x800c8954` of its entry's size
(`0x8001939c`, godot/heap.gd), its state 3, the read queued -- and `model_ptr`
answers it only when the read is in (2). One no longer marked is let go (1):
still drawn if seen again, its block free to be taken by another.

**`--check`** runs the game's own `models_keep` as render_walk calls it, over
strewn marks that come and go, with its own heap, compaction and queue
(`tools/mipsrun.py`): the drive alone is stood in for, a read ended now and
then between the frames, and a level left (`0x800290d8`). `--export` writes the
sizes for the port (`models.json`) and the runs for its self-test
(`modelcheck.json`), which holds `godot/models.gd` to them.
"""
import json
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
COM = os.path.join(ROOT, "extract", "CD", "COM")
KEEP, LEAVE, HEAP_INIT = 0x800409C8, 0x800290D8, 0x8001937C
TABLE, HEAP, SIZE, COUNT = 0x801A92B0, 0x800C8954, 0x4D800, 0x62C
MARKS = 0x1F800124
RING, NEXT, HEAD = 0x801C1304, 0x801C1724, 0x801C1728
SEEK, CDREAD, DONE, READY = 0x80061E00, 0x80062284, 0x800196E8, 0x8003591C
CHECKSUM, UPLOADS = 0x80019B68, (0x80015A48, 0x80018CD0)
VSYNC = 0x8007910C


# the archives by the game's own numbers for them, 0 to 8, which is also how the disc has them, each where the last ends (tools/psxiso.py)
ARCHIVES = ("MO", "MOF", "VAB", "RTIM", "FDAT", "RTMD", "ITEM", "TALK", "STALK")


def sizes():
    """MO.T's entries' bytes and MOF.T's, as entry_extent reads them; and of
    every archive the sector each entry begins at, counted from MO.T's first,
    and the last one's end: what each read takes, and how far the drive is sent
    for it (godot/disc.gd)."""
    import vab
    arc = [vab._arc(os.path.join(COM, n + ".T")) for n in ARCHIVES]
    disc, at = [], 0
    for n, a in zip(ARCHIVES, arc):
        disc.append([at + o for o in a.off])
        at += os.path.getsize(os.path.join(COM, n + ".T")) // 2048
    return {**{to: [len(arc[n].raw(i)) for i in range(arc[n].count)] for to, n in (("objects", 0), ("level", 1))}, "disc": disc}


def blocks(ram):
    """The heap's blocks: (address of the bytes, state, size, owner)."""
    out, b = [], HEAP & 0x1FFFFF
    while ram[b] != 0xFF:
        n, owner = struct.unpack_from("<II", ram, b + 4)
        out.append([0x8000000C + b, ram[b], n, owner if ram[b] else 0])
        b += n + 0xC
    return out


def runs(n=200, frames=14, seed=0x51):
    """`n` runs of `frames` of the game's own: the marks of each frame, how
    many reads end after it, a level left now and then; and after every frame
    the heap's blocks and what was asked."""
    import memcard
    import mipsrun
    rng = random.Random(seed)
    sz = sizes()
    ram0 = bytearray(open(memcard._snapshots()[0], "rb").read())
    ram0[TABLE & 0x1FFFFF:(TABLE & 0x1FFFFF) + 4 * COUNT] = bytes(4 * COUNT)
    for r in range(0x18):
        ram0[(RING & 0x1FFFFF) + 0x2C * r] = 0
    struct.pack_into("<II", ram0, NEXT & 0x1FFFFF, RING, RING)
    out = []
    for _ in range(n):
        cpu = mipsrun.CPU(bytearray(ram0))
        asked = []

        def read(c):
            r = struct.unpack_from("<I", c.ram, HEAD & 0x1FFFFF)[0]
            asked.append([struct.unpack_from("<I", c.ram, (r & 0x1FFFFF) + 0x1C)[0], c.r[4]])
            return 1

        def one():
            """The head's read ended: the seek, then the sectors."""
            h = struct.unpack_from("<I", cpu.ram, HEAD & 0x1FFFFF)[0] & 0x1FFFFF
            if cpu.ram[h] == 0:
                return False
            cpu.call(DONE)
            cpu.call(DONE)
            return True

        def upload(c):
            regs, pc = list(c.r), c.pc     # res_wait's turn: time passes, a read ends
            c.r[29] -= 0x400
            sp = c.r[29]
            for _twice in range(2):
                h = struct.unpack_from("<I", c.ram, HEAD & 0x1FFFFF)[0] & 0x1FFFFF
                if c.ram[h]:
                    c.r[29], c.r[31], c.pc = sp, mipsrun.RETURN, DONE
                    c.until(frozenset((mipsrun.RETURN,)))
            c.r[:] = regs
            c.pc = pc
            return 0
        cpu.hooks.update({SEEK: lambda c: 1, CDREAD: read, READY: lambda c: 0, CHECKSUM: lambda c: 0,
                          UPLOADS[0]: lambda c: 0, UPLOADS[1]: upload, VSYNC: lambda c: 0,
                          0x80079310: lambda c: 0, 0x800795C0: lambda c: 0})
        cpu.call(HEAP_INIT, HEAP, SIZE)
        level = rng.randrange(28)
        here = {i: [k for k in range(c) if s(k)] for i, (c, s) in enumerate((
            (0x80, lambda k: sz["objects"][k]), (0x118, lambda k: sz["objects"][0x80 + k]),
            (0x20, lambda k: sz["level"][32 * level + k])))}
        many = [rng.choice((0, 1, 2, 4)), rng.choice((1, 3, 8)), rng.choice((2, 5, 12))]
        seen = [set(rng.sample(here[i], min(many[i], len(here[i])))) for i in range(3)]
        steps, hung = [], False
        for _f in range(frames):
            for i in range(3):
                if rng.random() < 0.5 and seen[i]:
                    seen[i].discard(rng.choice(sorted(seen[i])))
                if rng.random() < 0.6 and here[i]:
                    seen[i].add(rng.choice(here[i]))
                if rng.random() < 0.1:
                    seen[i] = set(rng.sample(here[i], min(many[i], len(here[i]))))
            asked.clear()
            args = ((0, 0, 0x80, 0x80), (0, 0x80, 0x100, 0x118),
                    (1, 32 * level, 32 * level + 0x22C, 0x20))
            for i, a in enumerate(args):
                m = bytearray(0x118)
                for k in seen[i]:
                    m[k] = 1
                cpu.scratch[MARKS - 0x1F800000:MARKS - 0x1F800000 + 0x118] = m
                struct.pack_into("<I", cpu.scratch, 0x11C, MARKS)
                try:
                    cpu.call(KEEP, *a, limit=4_000_000)
                except mipsrun.Stop:        # the heap full to the last byte: the game hangs
                    hung = True
                hung |= cpu.ram[(HEAP + SIZE - 4) & 0x1FFFFF] != 0xFF
                if hung:
                    break
            if hung:
                break
            ends = 0
            for _e in range(rng.choice((0, 0, 1, 1, 2, 5))):
                ends += one()
            left = rng.random() < 0.06
            if left:
                cpu.call(LEAVE, level)
            steps.append({"marks": [sorted(s) for s in seen], "ends": ends, "left": left,
                          "blocks": blocks(cpu.ram)})
        out.append({"level": level, "steps": steps, "hung": hung})
    return out


def check(out=sys.stdout, n=60):
    ok = steps = full = 0
    at = {TABLE + 4 * k for k in range(COUNT)}
    rs = runs(n)
    for r in rs:
        good = True
        for s in r["steps"]:
            steps += 1
            total = sum(b[2] + 0xC for b in s["blocks"]) + 4
            good &= total == SIZE and all(b[3] in at for b in s["blocks"] if b[1])
            held = {(b[3] - TABLE) // 4 for b in s["blocks"] if b[1]}
            want = ({0x80 + k for k in s["marks"][0]} | {0x100 + k for k in s["marks"][1]}
                    | {0x22C + 32 * r["level"] + k for k in s["marks"][2]})
            full += bool(want - held)
        ok += good
    print(f"  models_keep over a heap of its own, the game's: {ok} of {n} runs whole, {steps} "
          f"frames, {full} of them with something seen and no room for it; "
          f"{sum(r['hung'] for r in rs)} ended where the game hangs", file=out)
    return ok == n


def export(out_dir):
    with open(os.path.join(out_dir, "models.json"), "w") as f:
        json.dump(sizes(), f, separators=(",", ":"))
    path = os.path.join(out_dir, "modelcheck.json")
    with open(path, "w") as f:
        json.dump({"_note": "tools/models.py: the game's own models_keep, its heap and its queue",
                   "runs": runs()}, f, separators=(",", ":"))
    return path


def main():
    a = sys.argv[1:]
    if a and a[0] == "--check":
        sys.exit(0 if check() else 1)
    if a and a[0] == "--export":
        print(export(a[1] if len(a) > 1 else os.path.join(ROOT, "out", "godot")))
        return
    sz = sizes()
    print(f"the heap: {SIZE} bytes")
    for lv in range(28):
        mine = [x for x in sz["level"][32 * lv:32 * lv + 32] if x]
        print(f"level {lv:2}: {len(mine):2} models of its own, {sum(mine)} bytes")


if __name__ == "__main__":
    main()
