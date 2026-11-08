#!/usr/bin/env python3
"""The extra models a level places itself -- the flames -- and their frames.

    python3 tools/props.py            every level, one line each
    python3 tools/props.py 0          level 0 in full
    python3 tools/props.py --check    against a RAM snapshot
    python3 tools/props.py --godot    write them out for the port

**Block 4 of `FDAT.T` entry `3n + 1`** is 2048 bytes, and `level_load` hands
it to `level_props_init` (`0x80043a08`), which unpacks **128 records of 16
bytes into 128 of 24** at `level_props` (`0x80182968`). `render_walk` then
walks that table every frame and draws each one with `draw_model_lit`.

The 16-byte record on the disc:

    +0   u16  the model, 0xffff an empty slot (skipped, and the walk goes on;
              every level's are at the end). Bit 0x8000 picks the lit path
              -- `render_walk` adds 0x28 to `id & 0x7fff` for the model index
              -- and without it the draw is gated by `view_bits_at`
    +2   u8   copied to the live record's +3: how many frames
    +3   u8   copied to +4: how many frames a frame is shown
    +4   u8   copied to +2, and `render_walk` uses it as a draw flag mask
    +5   u8   the cell's Z
    +6   u8   the cell's X
    +10  s16  the Z offset inside the cell
    +12  s16  the X offset inside the cell
    +14  s16  added to the ground height under the point

and the live record it becomes:

    +0    u16  the model
    +2..4 the three bytes
    +5    u8   the frame: `rand() * record[+3] >> 15` at load, a random
               first one, then stepped by `render_walk`
    +8    s32  x = (cell x << 11) + the offset
    +0xc  s32  y = `collide_at_cell(x, z)` + the record's +14
    +0x10 s32  z = (cell z << 11) + the offset

So a prop is placed by cell and offset like an object, but its height is
taken from the terrain at load rather than stored.

**`+5` is a frame, not a brightness.** This said `render_walk` drew a prop
with `+5 + 0x80` as its brightness, rolled once. The eighth argument it hands
`draw_model_lit` (`0x8003f304`) and `draw_model_plain` is that `+5 + 0x80`,
and from 0x80 up the draw takes it as the TMD object to draw, `arg & 0x7f`
-- below 0x80 it animates the model instead (`model_animate`). Then
(`0x80041a04`) when `+4` is not 0 and `props_clock` (`0x80182964`, +1 a frame
at `0x80041a9c`) is a multiple of it, `+5` steps, back to 0 at `+3`. Every
one of the game's 389 props is model 40, 41 or 42, each four TMD objects,
with `+3` 4 (352 of them) or 3 (37) and `+4` 1 or 2: a flame of three or four
frames, cycled a frame or every other frame from a random start. kf3-enhanced
(`graphics.md`) and kf2-60fps read the same. `walk()` is that loop, held to
the game's own by `walk_check`; `godot/props.gd` draws them since 2026-11-08,
each turned to the eye's yaw as `hand_matrix` turns it (FORMATS.md, "The
flames").

`world_shift` moves the live positions when the world does, which is what
says they are world-space and not per-cell.

**Where a prop's mesh lives is settled, and it is not `MO.T`.**
`draw_model_lit` takes an index into `model_table` (`0x801a92b0`), and
`render_walk` hands it `(id & 0x7fff) + 0x28`. 0x28 is 40, which is exactly
where the resident model bank starts: `FDAT.T` entry 97 block 10, 102900
bytes of length-prefixed models becoming `model_table[40..109]`. So a prop's
mesh is `bank[id & 0x7fff]`, and level 0's nine props are its first two.
`tools/modelbank.py` has it, with 58 of 58 pointers checked against a RAM
snapshot.
"""
import json
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import entities                                                      # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
BLOCK = 4                      # of entry 3n+1
SRC_ROW, LIVE_ROW, SLOTS = 16, 24, 128
LIVE = 0x80182968
CELL = 11                      # the cell shift: 1 << 11 is 2048
END = 0xFFFF
LIT_BIT = 0x8000
MODEL_BASE = 0x28              # render_walk adds this to id & 0x7fff


def records(lv):
    """[(index, dict)] for one level, stopping at the terminator."""
    raw, bs = entities.blocks(lv)
    if len(bs) <= BLOCK:
        return []
    o, n = bs[BLOCK]
    out = []
    for i in range(min(SLOTS, n // SRC_ROW)):
        r = raw[o + SRC_ROW * i:o + SRC_ROW * (i + 1)]
        ident = struct.unpack_from("<H", r, 0)[0]
        if ident == END:
            break
        out.append((i, {"id": ident, "lit": bool(ident & LIT_BIT),
                        "model": (ident & 0x7FFF) + MODEL_BASE,
                        "frames": r[2], "period": r[3], "mask": r[4],
                        "cell": (r[6], r[5]),
                        "x": (r[6] << CELL) + struct.unpack_from("<h", r, 12)[0],
                        "z": (r[5] << CELL) + struct.unpack_from("<h", r, 10)[0],
                        "dy": struct.unpack_from("<h", r, 14)[0]}))
    return out


def check(ram=None, level=0, out=sys.stdout):
    """The unpack, against a RAM snapshot of that level."""
    ram = ram or os.path.join(ROOT, "out", "ram.bin")
    if not os.path.exists(ram):
        print(f"  no RAM snapshot at {ram}; the props are unchecked", file=out)
        return True
    d = open(ram, "rb").read()
    base = LIVE - 0x80000000
    ok = bad = 0
    for i, r in records(level):
        live = d[base + LIVE_ROW * i:base + LIVE_ROW * (i + 1)]
        for name, got, want in (
                ("id", r["id"], struct.unpack_from("<H", live, 0)[0]),
                ("+2", r["mask"], live[2]),
                ("+3", r["frames"], live[3]),
                ("+4", r["period"], live[4]),
                ("x", r["x"], struct.unpack_from("<i", live, 8)[0]),
                ("z", r["z"], struct.unpack_from("<i", live, 0x10)[0])):
            if got == want:
                ok += 1
            else:
                bad += 1
                print(f"  record {i} {name}: disc {got}, RAM {want}", file=out)
    print(f"  {ok} of {ok + bad} fields of {len(records(level))} props match "
          f"RAM at {LIVE:#x}", file=out)
    return bad == 0


# --- render_walk's last loop ---------------------------------------------------

WALK_START, WALK_END = 0x800418E4, 0x80041AA0
PROPS_CLOCK = 0x80182964
DRAW_LIT, DRAW_PLAIN, VIEW_BITS_AT = 0x8003F304, 0x8003E34C, 0x80040694
SCRATCH = 0x1F800000                       # render_walk's $s5
ANGLES = SCRATCH + 0x114                   # three halfwords it zeroes: no turn
IDENTITY = 0x8007E4C4                      # a static identity matrix
HAND_MATRIX = 0x801AEC0C                   # view_pose_set's rot_matrix_x(pitch)
# the stack words from 0x10 the two draws get: 0x18 the matrix the model is
# turned by, 0x1c the TMD object (frame + 0x80), 0x24 the second lighting
# class, 0x28 how far toward it, 0x2c the draw flags (bit 2 semi-transparent,
# & 3 the rate)
LIT_ARGS = (0, 0, IDENTITY, None, 0, 0x3C, 0x1000, 7, 0)
PLAIN_ARGS = (0, 0, HAND_MATRIX, None, 0, 0x36, 0x1000, 5, 0)


def _rem(a, b):
    """MIPS div's remainder: the sign of the dividend."""
    q = abs(a) // abs(b)
    q = -q if (a < 0) != (b < 0) else q
    return a - q * b


def walk(table, clock, view, calls):
    """render_walk's props loop (0x800418e4..0x80041aa0), one frame.

    `table` is the 128 live records as dicts ("id", "mask", "frames",
    "period", "frame"; None for a slot whose id is 0xffff); `view(slot)` stands
    for view_bits_at at the slot's position. Each draw goes into `calls` as
    (routine, +2, model, slot, the stack words); a plain one asks the view
    first, ("view", slot). The frames step in place; the clock after."""
    for k, r in enumerate(table):
        if r is None:
            continue
        if r["id"] & LIT_BIT:
            calls.append(("lit", r["mask"], (r["id"] & 0x7FFF) + MODEL_BASE, k)
                         + LIT_ARGS[:3] + ((r["frame"] + 0x80) & 0xFFFFFFFF,) + LIT_ARGS[4:])
        else:
            calls.append(("view", k))
            if view(k) & r["mask"]:
                calls.append(("plain", r["mask"], (r["id"] + MODEL_BASE) & 0xFFFF, k)
                             + PLAIN_ARGS[:3] + ((r["frame"] + 0x80) & 0xFFFFFFFF,)
                             + PLAIN_ARGS[4:])
        if r["period"] and _rem(_s32(clock), r["period"]) == 0:     # div: signed
            r["frame"] = (r["frame"] + 1) & 0xFF
            if r["frame"] >= r["frames"]:
                r["frame"] = 0
    return (clock + 1) & 0xFFFFFFFF


def _s32(v):
    return v - (1 << 32) if v & 0x80000000 else v


def _lay(cpu, table, clock):
    """The 128 live records and the clock into a machine's RAM."""
    for k, r in enumerate(table):
        a = LIVE + LIVE_ROW * k
        if r is None:
            cpu.wr(a, 2, END)
            continue
        cpu.wr(a, 2, r["id"])
        for o, f in ((2, "mask"), (3, "frames"), (4, "period"), (5, "frame")):
            cpu.wr(a + o, 1, r[f])
        for o, f in ((8, "x"), (0xC, "y"), (0x10, "z")):
            cpu.wr(a + o, 4, r[f])
    cpu.wr(PROPS_CLOCK, 4, clock)


def _case(rng):
    """A table and a clock: a level's own props, each from a random frame --
    now and then one past its count, a lit id or a period of 0 or 3 --
    in place, the rest of the 128 slots empty."""
    lv = rng.choice([lv for lv in range(28) if records(lv)])
    table = [None] * SLOTS
    for i, r in records(lv):
        t = {"id": r["id"], "mask": r["mask"], "frames": r["frames"],
             "period": r["period"], "frame": rng.randrange(r["frames"] or 1),
             "x": r["x"], "y": rng.randrange(-0x4000, 0x4000), "z": r["z"]}
        c = rng.random()
        if c < 0.05:
            t["frame"] = t["frames"] + rng.randrange(3)
        elif c < 0.1:
            t["id"] |= LIT_BIT
        elif c < 0.15:
            t["period"] = rng.choice((0, 3))
        table[i] = t
    clock = rng.choice((0, 1, 2, 3, rng.randrange(1 << 20), 0x7FFFFFFF,
                        0x80000000 + rng.randrange(8)))
    return lv, table, clock


def walk_check(out=sys.stdout, per=10):
    """The loop against the game's own over every snapshot: the calls with
    their stack words, the frames, the clock and all of RAM but the stack and
    the scratchpad, view_bits_at answering at random."""
    import random
    import memcard
    import mipsrun
    rng = random.Random(0x2964)
    ok = n = 0
    seen = {"plain": 0, "lit": 0, "unseen": 0, "steps": 0}
    first = None
    lo, hi = (mipsrun.STACK - 0x1000) & 0x1FFFFF, mipsrun.STACK & 0x1FFFFF
    for path in memcard._snapshots():
        base = bytearray(open(path, "rb").read())
        for _ in range(per):
            lv, table, clock = _case(rng)
            answers = [rng.choice((0, 1, 2, 3, 0x0D, 0x0E)) for _ in range(SLOTS)]
            cpu = mipsrun.CPU(base)
            _lay(cpu, table, clock)
            before = bytes(cpu.ram)
            g_calls = []
            asked = []

            def draw(c, kind):
                sp = c.r[29]
                words = tuple(c.rd(sp + 0x10 + 4 * i, 4) for i in range(9))
                g_calls.append((kind, c.r[4] & 0xFF, c.r[5] & 0xFFFF,
                                (c.r[6] - LIVE - 8) // LIVE_ROW) + words)
                return 0

            def view_bits(c):
                k = (c.r[4] - LIVE - 8) // LIVE_ROW
                asked.append(k)
                g_calls.append(("view", k))
                return answers[k]
            cpu.hooks[DRAW_LIT] = lambda c: draw(c, "lit")
            cpu.hooks[DRAW_PLAIN] = lambda c: draw(c, "plain")
            cpu.hooks[VIEW_BITS_AT] = view_bits
            cpu.r[21] = SCRATCH
            cpu.r[29] = mipsrun.STACK - 0x200
            cpu.pc = WALK_START
            steps = 0
            while cpu.pc != WALK_END:
                cpu.step()
                steps += 1
                if steps > 200000:
                    raise RuntimeError("the props loop ran away")
            m_table = [dict(r) if r else None for r in table]
            m_calls = []
            m_clock = walk(m_table, clock, lambda k: answers[k], m_calls)
            want = bytearray(before)
            for k, r in enumerate(m_table):
                if r is not None:
                    want[(LIVE & 0x1FFFFF) + LIVE_ROW * k + 5] = r["frame"]
            want[PROPS_CLOCK & 0x1FFFFF:(PROPS_CLOCK & 0x1FFFFF) + 4] = m_clock.to_bytes(4, "little")
            bad = [i for o in range(0, len(want), 0x1000)
                   if want[o:o + 0x1000] != cpu.ram[o:o + 0x1000]
                   for i in range(o, o + 0x1000)
                   if want[i] != cpu.ram[i] and not lo <= i < hi]
            scratch = [cpu.rd(ANGLES + 2 * i, 2) for i in range(3)] + [cpu.rd(SCRATCH + 0x84, 2)]
            same = not bad and g_calls == m_calls and scratch == [0, 0, 0, 0]
            n += 1
            ok += same
            seen["plain"] += sum(1 for c in m_calls if c[0] == "plain")
            seen["lit"] += sum(1 for c in m_calls if c[0] == "lit")
            seen["unseen"] += sum(1 for c in m_calls if c[0] == "view") \
                - sum(1 for c in m_calls if c[0] == "plain")
            seen["steps"] += sum(1 for a, b in zip(table, m_table) if a and a["frame"] != b["frame"])
            if not same and first is None:
                gd = [c for c in g_calls if c not in m_calls][:2]
                md = [c for c in m_calls if c not in g_calls][:2]
                first = (f"{os.path.basename(path)} level {lv} clock {clock:#x}: {len(bad)} "
                         f"bytes {[hex(0x80000000 + i) for i in bad[:4]]}; game {gd}, "
                         f"model {md}; scratch {scratch}")
    print(f"  render_walk's props loop against the game's own over every snapshot: "
          f"{ok} of {n} runs, the calls and their stack words, the frames, the clock "
          f"and all of RAM but the stack -- {seen['plain']} drawn plain, {seen['lit']} "
          f"lit, {seen['unseen']} out of view, {seen['steps']} frames stepped", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def export_check(out_dir, snap="a1", runs=40, frames=24):
    """propscheck.json for godot/selftest.gd: level 0's props with the height
    the game's own level_props_init left in `snap` (collide_at_cell + the
    record's +14), for the port's own collide_at_cell; and runs of walk()
    from random tables and clocks, the frame of every prop each frame."""
    import random
    path = os.path.join(ROOT, "out", "snap", snap + ".ram")
    heights = []
    if os.path.exists(path):
        d = open(path, "rb").read()
        for i, r in records(0):
            live = d[(LIVE & 0x1FFFFF) + LIVE_ROW * i:(LIVE & 0x1FFFFF) + LIVE_ROW * (i + 1)]
            heights.append([r["mask"], r["x"], r["z"], r["dy"],
                            struct.unpack_from("<i", live, 0xC)[0]])
    rng = random.Random(0x41A04)
    out_runs = []
    for _ in range(runs):
        _lv, table, clock = _case(rng)
        rows = [[k, r["id"], r["frames"], r["period"], r["frame"]]
                for k, r in enumerate(table) if r is not None]
        seq = []
        c = clock
        for _f in range(frames):
            calls = []
            c = walk(table, c, lambda k: 0xFF, calls)
            seq.append([r["frame"] for r in table if r is not None])
        out_runs.append({"props": rows, "clock": clock, "after": seq})
    out = os.path.join(out_dir, "propscheck.json")
    with open(out, "w") as fh:
        json.dump({"_note": "tools/props.py: level 0's heights as a1 holds them, "
                            "and runs of render_walk's props loop",
                   "heights": heights, "runs": out_runs}, fh, separators=(",", ":"))
    return out


def export(out_dir, levels=range(28)):
    doc = {"_note": "block 4 of FDAT.T entry 3n+1, unpacked by level_props_init "
                    "(0x80043a08) into level_props (0x80182968): the extra "
                    "models a level places itself -- the flames, a TMD object "
                    "a frame, `frames` of them shown `period` frames each from "
                    "a random first -- with a height taken from the terrain",
           "model_base": MODEL_BASE, "levels": {}}
    for lv in levels:
        try:
            doc["levels"][str(lv)] = [r for _i, r in records(lv)]
        except Exception:
            continue
    path = os.path.join(out_dir, "props.json")
    with open(path, "w") as fh:
        json.dump(doc, fh, separators=(",", ":"))
    return path


if __name__ == "__main__":
    a = sys.argv[1] if len(sys.argv) > 1 else None
    if a == "--check":
        sys.exit(0 if (check() and walk_check()) else 1)
    elif a == "--godot":
        print(export(os.path.join(ROOT, "godot")))
    elif a is not None:
        lv = int(a)
        for i, r in records(lv):
            print(f"  {i:3d} model {r['model']:5d}{'  lit' if r['lit'] else '     '}"
                  f"  cell {r['cell']}  ({r['x']}, {r['z']})  dy {r['dy']:+6d}"
                  f"  frames {r['frames']} every {r['period']}  mask {r['mask']:#04x}")
    else:
        print(__doc__)
        check()
        print()
        tot = 0
        for lv in range(28):
            n = len(records(lv))
            tot += n
            if n:
                print(f"  level {lv:2d}: {n:3d} props")
        print(f"\n{tot} placed props in the game")
