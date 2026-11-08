#!/usr/bin/env python3
"""The fountains: USE on class 0x12 or 0x16, object_interact's .L40 and .L41.

    python3 tools/fountains.py            the ten in the game and their frames
    python3 tools/fountains.py --check    the model against GAME.EXE's own object_interact
    python3 tools/fountains.py --export D fountaincheck.json into D, for the self-test

`object_interact` (`0x8005e2d0`) answers an object of class `0x12` (`.L40`,
type 251: levels 1, 6 and 9) or `0x16` (`.L41`, type 254: levels 2, 3, 4,
5, 7, 10 and 11) that `find_object` offers -- ten in the game -- when two
more tests hold: the player faces it within `0x258` (`facing_test` against
`vec_angle` from the point to it) -- the bearing `find_object` has already
held to `0x200`, so this one never refuses -- and it faces the player within
`0x400` (`facing_test` of the facing plus `0x800` against its yaw plus
`0x400`). Then:

```
sub_8005d948(0x200, 0, 0, 0, colour)   the light up, frames of its own
HP to its most                          0x801b24fc from 0x801b24fa
  0x12 alone: MP to its most            0x801b2500 from 0x801b24fe
  0x12 alone: sub_8002aa54(7)           the curse, the darkness, the poison,
                                        the slowing and the paralysis cured
sub_8005d948(0x200, colour, 0, 0, 0)   the light back down
clear_movement_state                    and on with the slot after
```

The colour is `(0x80, 0xc8, 0xff)` for `0x12` and `(0x80, 0x80, 0xc8)` for
`0x16`. **sub_8005d948** (`step`, `r0, g0, b0`, `r1, g1, b1`) is a light
ramp in frames of its own: for t from 0 by `step` while under `0x1000` --
`light_table_reset`, `render_flags_reset`, `light_table_step`, the colour
`fixed_madd(c0, c1, t)` a channel added at half into render_frame's adding
record (`sub_8003d8ec(r, g, b, 0x800, 1)`), `status_tick` (`0x80030e14`),
`render_frame` -- and one frame more at `c1`. So eight frames and the colour
itself, nine up and nine down: a wash of blue light over the screen, the
healing between.

**How it is held to the game.** `check()` runs GAME.EXE's own object_interact
with `tools/mipsrun.py` over each fountain's level as its loader leaves it,
every other object about it taken away, the player stood about it at a
random distance, height and facing, its yaw, the HP, the MP and their most
at random; `actor_spot_taken` answering no one, `sub_8005d948`,
`sub_8002aa54`, `clear_movement_state` and the level's entry 0 stood in for
and logged: the model must make the same calls in order and leave the same
RAM, all of it but the stack. Of six one-line mutations of the model the
check catches five; the sixth, the `0x258`, cannot be seen, for the reason
above.
"""
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import barrels                                                       # noqa: E402
import levelin                                                       # noqa: E402
import useitem                                                       # noqa: E402
from levelin import O, MASK, COUNT, Mem                              # noqa: E402

ALL, HP_ONLY = 0x12, 0x16          # the classes: HP and MP, HP alone
COLOURS = {ALL: (0x80, 0xC8, 0xFF), HP_ONLY: (0x80, 0x80, 0xC8)}
STEP = 0x200
FACE_TOL = 0x258                   # the player facing it
TURN_TOL = 0x400                   # it facing the player
CURES = 7
HALF = 0x800                       # the share sub_8005d948 adds its colour at

HP_MAX, HP, MP_MAX, MP = 0x801B24FA, 0x801B24FC, 0x801B24FE, 0x801B2500
USE_ANSWER = barrels.USE_ANSWER
TYPES = barrels.TYPES

OBJECT_INTERACT = 0x8005E2D0
FLASH = 0x8005D948
CURE = 0x8002AA54
CLEAR = 0x8002B6F0                 # clear_movement_state
SPOT = 0x8004D644                  # actor_spot_taken


def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def s32(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def flash_frames(step, c0, c1):
    """sub_8005d948's frames: the colour each draws, its last at c1."""
    out = []
    t = 0
    while True:
        out.append(tuple(a + (((b - a) * t) >> 12) for a, b in zip(c0, c1)))
        t += step
        if t >= 0x1000:
            break
    out.append(tuple(c1))
    return out


def arm(m, k, point, facing):
    """.L40 / .L41 for object `k` offered: True when it ran -- the calls in
    m.calls, HP and MP written."""
    import ai
    import movement
    r = O(k)
    cls = m.rd(TYPES + 24 * m.rd(r + 6, 2))
    ox, oz = s32(m.rd(r + 0x14, 4)), s32(m.rd(r + 0x1C, 4))
    a = s16(movement.vec_angle(s32(ox - point[0]), s32(oz - point[2])))
    if not ai.facing_test(s16(facing), a, FACE_TOL):
        return False
    if not ai.facing_test(s16(facing + 0x800), s16(m.rd(r + 0x26, 2) + 0x400), TURN_TOL):
        return False
    c = COLOURS[cls]
    m.calls.append(("flash", STEP, 0, 0, 0) + c)
    m.wr(HP, m.rd(HP_MAX, 2), 2)
    if cls == ALL:
        m.wr(MP, m.rd(MP_MAX, 2), 2)
        m.calls.append(("cure", CURES))
    m.calls.append(("flash", STEP) + c + (0, 0, 0))
    m.calls.append(("clear",))
    return True


def interact(m, point, facing):
    """object_interact as these cases reach it: no one to talk to, nothing
    in reach but fountains -- use_answer, the walk, the arm, entry 0 last."""
    m.wr(USE_ANSWER, 0, 4)
    k = 0
    while True:
        k = barrels.find_object(m, k, point, facing)
        if k < 0:
            break
        m.wr(USE_ANSWER, 1, 4)
        if m.rd(TYPES + 24 * m.rd(O(k, 6), 2)) in COLOURS:
            arm(m, k, point, facing)
        k += 1
    m.calls.append(("entry0",))


# --- against GAME.EXE's own ------------------------------------------------------

POSITION = 0x801FC100              # the player's place and angles object_interact is handed
ANGLES = 0x801FC110


def where():
    """Every fountain: [(level, slot, class, type, cell)]."""
    import objload
    out = []
    for lv in range(28):
        ld = objload.Load(lv).first_frame()
        for k, o in sorted(ld.recs.items()):
            if o["cls"] in COLOURS:
                out.append((lv, k, o["cls"], o["type"], (o["x"] >> 11, o["z"] >> 11)))
    return out


def game_run(cpu, pos, facing):
    """GAME.EXE's object_interact over the machine's RAM: the calls it made
    past what it ran, in order."""
    calls = []

    def flash(c):
        st = c.r[29]
        calls.append(("flash", c.r[4], c.r[5], c.r[6], c.r[7],
                      c.rd(st + 0x10, 4), c.rd(st + 0x14, 4), c.rd(st + 0x18, 4)))
    cpu.hooks = dict(cpu.hooks)
    cpu.hooks.update({
        SPOT: lambda c: 0xFFFFFFFF,
        FLASH: flash,
        CURE: lambda c: calls.append(("cure", c.r[4])),
        CLEAR: lambda c: calls.append(("clear",)),
        barrels.overlay_entry(cpu): lambda c: calls.append(("entry0",)),
    })
    for i, v in enumerate(pos):
        cpu.wr(POSITION + 4 * i, 4, v & 0xFFFFFFFF)
    cpu.wr(ANGLES, 2, 0)
    cpu.wr(ANGLES + 2, 2, facing & 0xFFFF)
    cpu.call(OBJECT_INTERACT, POSITION, ANGLES)
    return calls


def cases(lv, slots, n, rng, snap="a1"):
    """`n` runs on level `lv` about its fountains `slots`: [(the machine, the
    player's place, the facing)], everything else within 0x3000 taken away."""
    import mipsrun
    import movement
    base = mipsrun.level_cpu(lv, snap)
    ram0 = bytes(base.ram)
    m0 = Mem(ram0)
    put = useitem._put
    out = []
    for i in range(n):
        k = slots[i % len(slots)]
        cpu = mipsrun.CPU(ram0)
        cpu.hooks.update(base.hooks)
        ox, oy, oz = (s32(m0.rd(O(k, o), 4)) for o in (0x14, 0x18, 0x1C))
        for j in range(COUNT):
            if j != k:
                x, z = s32(m0.rd(O(j, 0x14), 4)), s32(m0.rd(O(j, 0x1C), 4))
                if abs(x - ox) <= 0x3000 and abs(z - oz) <= 0x3000:
                    put(cpu, O(j, 6), 2, 0xFF)
        reach = m0.rd(TYPES + 24 * m0.rd(O(k, 6), 2) + 6, 2) + barrels.ADD
        a = rng.randrange(0x1000)
        d = rng.choice((rng.randrange(reach // 2 + 1), rng.randrange(reach + 1),
                        rng.randrange(reach + 0x400)))
        px = ox - ((movement.game_sin(a) * d) >> 12)
        pz = oz - ((movement.game_cos(a) * d) >> 12)
        py = oy + rng.choice((0, 0, -0x200, rng.randrange(-0x800, 0x800)))
        face = s16(movement.vec_angle(s32(ox - px), s32(oz - pz)))
        facing = s16(face + rng.choice((0, rng.randrange(-0x200, 0x201),
                                        rng.randrange(-0x280, 0x281), rng.randrange(-0x800, 0x800))))
        # its yaw about the way that faces the player: within 0x400 or not
        yaw = s16(facing + 0x800 - 0x400 + rng.choice((0, rng.randrange(-0x400, 0x401),
                                                         rng.randrange(-0x500, 0x501),
                                                         rng.randrange(-0x800, 0x800))))
        put(cpu, O(k, 0x26), 2, yaw)
        most = rng.choice((50, 100, 0x200, rng.randrange(1, 0x1000)))
        put(cpu, HP_MAX, 2, most)
        put(cpu, HP, 2, rng.randrange(0, most + 1))
        mmost = rng.choice((30, 80, rng.randrange(0, 0x400)))
        put(cpu, MP_MAX, 2, mmost)
        put(cpu, MP, 2, rng.randrange(0, mmost + 1))
        out.append((cpu, (px, py - barrels.USE_UP, pz), facing))
    return out


def model_run(ram, pos, facing):
    m = Mem(ram)
    interact(m, (pos[0], pos[1] + barrels.USE_UP, pos[2]), facing)
    return m


def check(out=sys.stdout, per_fountain=40, seed=97, verbose=False):
    """The model against GAME.EXE's own object_interact at every fountain."""
    rng = random.Random(seed)
    ok = n = 0
    told = False
    ran = {ALL: 0, HP_ONLY: 0}
    by_level = {}
    for lv, k, cls, _t, _c in where():
        by_level.setdefault(lv, []).append(k)
    for lv, slots in sorted(by_level.items()):
        for cpu, pos, facing in cases(lv, slots, per_fountain * len(slots), rng):
            n += 1
            m = model_run(bytes(cpu.ram), pos, facing)
            calls = game_run(cpu, pos, facing)
            why = None
            if [tuple(c) for c in m.calls] != [tuple(c) for c in calls]:
                why = f"calls: model {m.calls}, game {calls}"
            else:
                a, b = m.ram, cpu.ram
                for lo, hi in ((0, levelin.STACK_LO), (levelin.STACK_HI, len(a))):
                    if a[lo:hi] != b[lo:hi]:
                        i = next(i for i in range(lo, hi) if a[i] != b[i])
                        why = f"{0x80000000 | i:#x}: model {a[i]:#x}, game {b[i]:#x}"
                        break
            if why is None:
                ok += 1
                if any(c[0] == "flash" for c in m.calls):
                    cls = m.rd(TYPES + 24 * m.rd(O(slots[0], 6), 2))
                    ran[cls] = ran.get(cls, 0) + 1
            elif not told or verbose:
                told = True
                print(f"  level {lv}: {why}", file=out)
    print(f"the fountains, against GAME.EXE's own object_interact: {ok} of {n} runs agree "
          f"({ran[ALL]} healed at a 0x12, {ran[HP_ONLY]} at a 0x16) -- the calls in order and "
          f"all of RAM but the stack", file=out)
    return ok == n


def export(out_dir, per_fountain=6, seed=101):
    """fountaincheck.json: runs of the model -- the bytes it read, the place
    and the facing, the calls and the bytes it wrote -- for godot/selftest.gd
    to hold godot/fountains.gd to; and the frames of each colour's ramps."""
    import json
    rng = random.Random(seed)
    rows = []
    by_level = {}
    for lv, k, _cls, _t, _c in where():
        by_level.setdefault(lv, []).append(k)
    for lv, slots in sorted(by_level.items()):
        for cpu, pos, facing in cases(lv, slots, per_fountain * len(slots), rng):
            # the level taken away but for the fountains, so that a case reads
            # hundreds of bytes rather than thousands
            ram = bytearray(cpu.ram)
            for j in range(COUNT):
                if j not in slots:
                    struct.pack_into("<H", ram, O(j, 6) & MASK, 0xFF)
            m = model_run(bytes(ram), pos, facing)
            rows.append({"level": lv, "pos": list(pos), "facing": facing,
                         "read": [[a, v] for a, v in sorted(m.read.items())],
                         "wrote": [[a, m.ram[a & MASK]] for a in sorted(m.written)],
                         "calls": [list(c) for c in m.calls]})
    ramps = []
    for c in COLOURS.values():
        ramps.append({"step": STEP, "from": [0, 0, 0], "to": list(c),
                      "frames": [list(f) for f in flash_frames(STEP, (0, 0, 0), c)]})
        ramps.append({"step": STEP, "from": list(c), "to": [0, 0, 0],
                      "frames": [list(f) for f in flash_frames(STEP, c, (0, 0, 0))]})
    path = os.path.join(out_dir, "fountaincheck.json")
    with open(path, "w") as fh:
        json.dump({"cases": rows, "ramps": ramps}, fh, separators=(",", ":"))
    return path


def report(out=sys.stdout):
    for lv, k, cls, t, cell in where():
        what = "HP and MP, cured" if cls == ALL else "HP"
        print(f"level {lv:2d} slot {k:3d} type {t} class {cls:#04x} cell {cell}: {what}", file=out)
    for cls, c in COLOURS.items():
        up = flash_frames(STEP, (0, 0, 0), c)
        print(f"class {cls:#04x}: up {len(up)} frames {up[0]} .. {up[-1]}, "
              f"added at half: {tuple((v * HALF) >> 12 for v in c)} at the top", file=out)


def main():
    a = sys.argv[1:]
    if "--check" in a:
        sys.exit(0 if check(verbose="-v" in a) else 1)
    if "--export" in a:
        print(export(a[a.index("--export") + 1]))
        return
    report()


if __name__ == "__main__":
    main()
