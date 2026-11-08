#!/usr/bin/env python3
"""What a barrel, a crate, a body or a grave gives: every level's entry 0, against the overlays' own.

    python3 tools/barrels.py            the twelve bodies and what each says
    python3 tools/barrels.py --check    the model against every level's own entry 0
    python3 tools/barrels.py --export D barrelcheck.json into D, for the self-test

**Entry 0** (`level_hooks + 0`) is what `object_interact` (`0x8005e2d0`)
calls last, every time USE is pressed: once its own walk of what
`find_object` offers ends -- nothing more offered (`.L46`), or a thing
taken -- it hands the level's code the same point (the player's, `0x1f4`
up) and the player's angles (`jalr` at `0x8005ea2c`). All 28 levels have
one, and it walks `find_object` again from slot 0 with the same reach
(`0x320` past the type's, `0x9c4` the point's height, within `0x200` of
the facing):

```
each object offered: use_answer 1; then by its type row's +0 --
  9 or 0x15 (a barrel, a crate, an urn, a body, a skeleton, a grave), its
  +0x3c not 0:
    +0x3a names a slot whose type is not 0xff -- what it holds: that
        object's +0x38 0xff and its +0 the container's +0x40 (2 on every
        one), object_give -- the flight, the spin, USE to take -- and then
        its +0 and +0x38 0 again; taken (its type 0xff), the container's
        +0x3a 0xffff
    else -- nothing in it, or taken: its +0x3f 0 says nothing at all;
        under 0x23 it is announced; then, either way, the banner of the
        container's type, by the body's table below, if it has one
  0xa6, on level 2 alone -- the lake's switch: at rest (+8 0), its +0x38
      (the position) one on, round by six, and +8 1 -- its entry 9 does
      the rest (tools/lake.py)
and on with the slot after, to the end.
```

Level 9's runs one thing first: with story flag `0x36` clear and the
moonlight sword (`0x7d`) carried or the player's level 50 or more, the flag
1 and `key_test_all(0xf1)` -- every "Sealed" lifted, as its entry 5 does
when the level comes in.

**Twelve bodies over 28 levels**: seventeen -- 0, 3, 5, 7, 8, 10, 13,
15..21, 25..27 -- run level 0's code (`0x801e83b0`, 130 instructions); the
other eleven their own, which differ in the types they announce for (and
level 2's switch, level 9's seals). Every body answers

```
0xd4, 0xd5, 0xf7      0x1a "Empty"          the barrels, crates and urns
0xb7                  0x1e "Dead"
0xf5                  0x0e "Broken"
0xba                  0x22 "Skeleton"
0xbe .. 0xc5          0x08 "Tombstone"
```

and some more (`MORE`): 0x1f "Dead Body", 0x20 "Soldier's Body", 0x21
"Skeleton" again (a second picture of the word), for the level's own
types, 300 and up. A type in no table says nothing even when empty; so
does a container whose `+0x3f` is 0 (25 of the 610 in the game).

**How it is held to the game.** `check()` runs each level's own entry 0 out
of its overlay with `tools/mipsrun.py` over the level as its loader leaves
it -- `find_object` the game's own -- with the player stood about one of the
level's containers (or level 2's switch) at a random distance, height and
facing, and the container's type (any of the level's of class 9 or 0x15,
or any in the body's table with its row made a container's), `+0x3a`,
`+0x3c`, `+0x3f` and `+0x40`, what it holds, the switch's state and
position, and level 9's flag, sword and level at random; `object_give` and
`announce` stood in for and logged -- a give with the thing's `+0` and
`+0x38` as object_give finds them, taking it (its type 0xff) or not by a
sequence: the model must make the same calls in order and leave the same
RAM, all of it but the stack.
"""
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import levelin                                                       # noqa: E402
import useitem                                                       # noqa: E402
from levelin import F, O, MASK, COUNT, Mem                           # noqa: E402

ENTRY = 0                          # level_hooks + 0
TYPES = 0x8018FB3C                 # object_type_table: 24 bytes a type, its class at +0
USE_ANSWER = 0x801BA984
USE_UP = 0x1F4                     # object_interact's point: the player's, 0x1f4 up
ADD, OWN, TOL = 0x320, 0x9C4, 0x200
CONTAINERS = (9, 0x15)
SWITCH_CLASS = 0xA6                # level 2's lake switch (tools/lake.py)
POSITIONS = 6
SAYS_OWN = 0x23                    # a +0x3f under this is announced as it is
NOTHING = 0xFFFF
GONE = 0xFF
SEALS_FLAG = 0x36                  # level 9: the seals lifted once
SWORD = 0x7D                       # the moonlight sword
SEALS_LEVEL = 0x32                 # or the player's level 50
SEALED = 0xF1
PLAYER_LEVEL = levelin.PLAYER_LEVEL

FIND_OBJECT = 0x80045C7C
OBJECT_GIVE = 0x8005DB30
ANNOUNCE = useitem.ANNOUNCE

# the banners (msgpage.png, 18 to a column)
TOMBSTONE, BROKEN, EMPTY, DEAD = 0x08, 0x0E, 0x1A, 0x1E
DEAD_BODY, SOLDIER, SKELETON_B, SKELETON = 0x1F, 0x20, 0x21, 0x22
NAMES = {TOMBSTONE: "Tombstone", BROKEN: "Broken", EMPTY: "Empty", DEAD: "Dead",
         DEAD_BODY: "Dead Body", SOLDIER: "Soldier's Body", SKELETON_B: "Skeleton",
         SKELETON: "Skeleton"}

# what every body announces, by the container's type
COMMON = {0xD4: EMPTY, 0xD5: EMPTY, 0xF7: EMPTY, 0xB7: DEAD, 0xF5: BROKEN, 0xBA: SKELETON}
COMMON.update({t: TOMBSTONE for t in range(0xBE, 0xC6)})
# and what each level's own body adds; the seventeen on level 0's add nothing
MORE = {
    1: {0x134: EMPTY},
    4: {0x12D: DEAD_BODY, 0x12E: SOLDIER, 0x12F: SKELETON, 0x130: SKELETON, 0x131: SKELETON_B},
    6: {0x133: EMPTY},
    9: {0x138: SKELETON_B, 0x139: SKELETON_B, 0x13A: SKELETON_B},
    11: {0x12D: SKELETON, 0x12E: SKELETON, 0x12F: SKELETON_B},
    12: {0x132: DEAD_BODY, 0x133: SOLDIER},
    14: {0x12E: SKELETON_B, 0x12F: SKELETON_B, 0x130: SKELETON_B},
    22: {0x141: DEAD_BODY, 0x142: SOLDIER, 0x13C: SKELETON_B, 0x13D: SKELETON_B,
         0x13E: SKELETON_B},
    23: {0x145: DEAD_BODY, 0x146: SOLDIER, 0x142: SKELETON, 0x143: SKELETON, 0x144: SKELETON},
    24: {0x13F: DEAD_BODY, 0x140: SOLDIER},
}
OWN_BODY = (1, 2, 4, 6, 9, 11, 12, 14, 22, 23, 24)   # the levels whose entry 0 is their own


def says(lv):
    """Level `lv`'s table: the container's type -> its banner."""
    t = dict(COMMON)
    t.update(MORE.get(lv, {}))
    return t


def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def s32(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def find_object(m, start, point, facing, add=ADD, own=OWN, tol=TOL):
    """find_object (0x80045c7c) over the RAM, as tools/useitem.py has it --
    held to the game's own there: from `start`, the first object whose type
    is not 0xff within `add` past its type's reach, `own` the point's
    height, and but for type 0x95 within `tol` of `facing`; a door asked
    from before or behind it along its own yaw, its record's +0xc its top."""
    import movement
    px, py, pz = point
    for k in range(max(start, 0), COUNT):
        r = O(k)
        t = m.rd(r + 6, 2)
        if t == 0xFF:
            continue
        row = TYPES + 24 * t
        cls = m.rd(row)
        door = cls in (0x1B, 0, 1)
        x, z = px, pz
        if door:
            off = 0x700 if cls == 0x1B else (-0x700 if cls == 0 else -0x400)
            yaw = s16(m.rd(r + 0x26, 2))
            x += (movement.game_cos(yaw) * off) >> 12
            z += (movement.game_sin(yaw) * off) >> 12
            top = m.rd(r + 0xC, 2)
        else:
            top = m.rd(row + 8, 2)
        ox, oy, oz = (s32(m.rd(r + off_, 4)) for off_ in (0x14, 0x18, 0x1C))
        if movement.in_range((ox, oy, oz), x, py, z, m.rd(row + 6, 2) + add, top, own) == -1:
            continue
        if not door and t == 0x95:
            return k
        ang = s16(movement.vec_angle(s32(ox - x), s32(oz - z)))
        d = (facing - ang) & 0xFFF
        if d <= tol or d >= 0x1000 - tol:
            return k
    return -1


def head(lv, m):
    """What level 9's entry 0 does before its walk: the seals, once."""
    if lv != 9 or m.rd(F(SEALS_FLAG)):
        return
    if s32(m.has(SWORD)) > 0 or m.rd(PLAYER_LEVEL) >= SEALS_LEVEL:
        m.wr(F(SEALS_FLAG), 1)
        levelin.key_test_all(m, SEALED)
        if hasattr(m, "said"):
            m.lifted = 1


def walk(lv, m, start, point, facing):
    """The walk from slot `start`: each object offered answered, to the end
    (-1) or to the first container with a thing in it -- whose slot is
    returned, the thing's +0x38 and +0 set and ("give", its slot) logged, for
    object_give to run and given() to finish."""
    table = says(lv)
    k = start
    while True:
        k = find_object(m, k, point, facing)
        if k < 0:
            return -1
        r = O(k)
        m.wr(USE_ANSWER, 1, 4)
        cls = m.rd(TYPES + 24 * m.rd(r + 6, 2))
        if cls in CONTAINERS:
            if m.rd(r + 0x3C):
                inner = m.rd(r + 0x3A, 2)
                if inner != NOTHING and m.rd(O(inner, 6), 2) != GONE:
                    m.wr(O(inner, 0x38), 0xFF)
                    m.wr(O(inner), m.rd(r + 0x40))
                    m.calls.append(("give", inner, m.rd(O(inner)), m.rd(O(inner, 0x38))))
                    return k
                a = m.rd(r + 0x3F)
                if a:
                    if a < SAYS_OWN:
                        m.calls.append(("announce", a))
                    t = table.get(m.rd(r + 6, 2))
                    if t is not None:
                        m.calls.append(("announce", t))
                        if hasattr(m, "said"):
                            m.said.add(m.rd(r + 6, 2))
        elif lv == 2 and cls == SWITCH_CLASS:
            if m.rd(r + 8, 2) == 0:
                m.wr(r + 8, 1, 2)
                m.wr(r + 0x38, (m.rd(r + 0x38) + 1) % POSITIONS)
                if hasattr(m, "said"):
                    m.turned = getattr(m, "turned", 0) + 1
        k += 1


def given(m, k):
    """After object_give: what container `k` held hidden again, and the
    container empty if it was taken."""
    r = O(k)
    inner = m.rd(r + 0x3A, 2)
    m.wr(O(inner), 0)
    m.wr(O(inner, 0x38), 0)
    if m.rd(O(inner, 6), 2) == GONE:
        m.wr(r + 0x3A, NOTHING, 2)


def entry0(lv, m, point, facing, give):
    """Level `lv`'s entry 0 whole over the RAM `m`: `point` and `facing`
    object_interact's; `give(m, slot)` stands for object_give."""
    head(lv, m)
    k = 0
    while True:
        k = walk(lv, m, k, point, facing)
        if k < 0:
            return
        give(m, m.rd(O(k, 0x3A), 2))
        given(m, k)
        k += 1


# --- against the overlays' own ---------------------------------------------------

POINT = 0x801FC100                 # where the check puts object_interact's point, in the stack's room
ANGLES = 0x801FC110


def overlay_entry(cpu, n=ENTRY):
    hooks = struct.unpack_from("<I", cpu.ram, useitem.LEVEL_HOOKS & MASK)[0]
    return struct.unpack_from("<I", cpu.ram, (hooks + 4 * n) & MASK)[0]


def game_run(cpu, point, facing, gives):
    """The overlay's own entry 0 over the machine's RAM: the calls it made of
    object_give and announce, in order. A give takes the thing (its type
    0xff) when the next of `gives` is true."""
    calls = []
    it = iter(gives)

    def give(c):
        k = (c.r[4] - levelin.OBJECTS) // levelin.OSTRIDE
        calls.append(("give", k, c.rd(O(k), 1), c.rd(O(k, 0x38), 1)))
        if next(it, False):
            c.wr(O(k, 6), 2, GONE)
    cpu.hooks = dict(cpu.hooks)
    cpu.hooks[OBJECT_GIVE] = give
    cpu.hooks[ANNOUNCE] = lambda c: calls.append(("announce", c.r[4]))
    for i, v in enumerate(point):
        cpu.wr(POINT + 4 * i, 4, v & 0xFFFFFFFF)
    cpu.wr(ANGLES, 2, 0)
    cpu.wr(ANGLES + 2, 2, facing & 0xFFFF)
    cpu.call(overlay_entry(cpu), POINT, ANGLES)
    return calls


def _class_of(ram, t):
    return ram[(TYPES + 24 * t) & MASK]


def cases(lv, n, rng, snap="a1"):
    """`n` runs of level `lv`'s entry 0: [(the machine, the point, the
    facing, the gives)], the player about one of the level's containers."""
    import movement
    import mipsrun
    base = mipsrun.level_cpu(lv, snap)
    ram0 = bytes(base.ram)
    m0 = Mem(ram0)
    kinds = [t for t in range(332) if _class_of(ram0, t) in CONTAINERS]
    targets = [k for k in range(COUNT) if m0.rd(O(k, 6), 2) != GONE
               and _class_of(ram0, m0.rd(O(k, 6), 2)) in CONTAINERS + ((SWITCH_CLASS,) if lv == 2 else ())]
    things = [k for k in range(COUNT) if m0.rd(O(k, 6), 2) != GONE
              and _class_of(ram0, m0.rd(O(k, 6), 2)) == 0x40]
    put = useitem._put
    table = sorted(says(lv))
    turn = rng.randrange(len(table))
    out = []
    for i in range(n):
        cpu = mipsrun.CPU(ram0)
        cpu.hooks.update(base.hooks)
        containers = [k for k in targets if _class_of(ram0, m0.rd(O(k, 6), 2)) in CONTAINERS]
        # stood squarely before a container: every fourth run, and every other
        # on a level whose code is its own, empty and of the next type in the
        # body's table, its row made a container's -- every line said; every
        # fourth after that with a thing in it to give
        say = bool(containers) and i % 4 in ((0, 2) if lv in OWN_BODY else (0,))
        hand = bool(containers) and i % 4 == 1
        switches = [k for k in targets if _class_of(ram0, m0.rd(O(k, 6), 2)) == SWITCH_CLASS]
        if say or hand:
            k = rng.choice(containers)
        elif switches and rng.random() < 0.5:
            k = rng.choice(switches)
        elif targets:
            k = rng.choice(targets)
        else:
            k = rng.randrange(COUNT)
        r = O(k)
        ox, oy, oz = (s32(m0.rd(r + o, 4)) for o in (0x14, 0x18, 0x1C))
        cls = _class_of(ram0, m0.rd(r + 6, 2))
        if say:
            t = table[turn % len(table)]
            turn += 1
            put(cpu, TYPES + 24 * t, 1, rng.choice(CONTAINERS))
            put(cpu, r + 6, 2, t)
            put(cpu, r + 0x3C, 1, rng.choice((0xFF, 1)))
            put(cpu, r + 0x3F, 1, rng.choice((0xFF, 0xFF, rng.randrange(1, SAYS_OWN),
                                              SAYS_OWN - 1, SAYS_OWN, SAYS_OWN + 1)))
            put(cpu, r + 0x3A, 2, NOTHING)
        elif hand:
            held = m0.rd(r + 0x3A, 2)
            inner = held if held != NOTHING and rng.random() < 0.5 else \
                rng.choice(things) if things else rng.randrange(COUNT)
            if struct.unpack_from("<H", cpu.ram, O(inner, 6) & MASK)[0] == GONE:
                put(cpu, O(inner, 6), 2, rng.choice(things and [m0.rd(O(t, 6), 2) for t in things]
                                                    or [0x68]))
            put(cpu, r + 0x3A, 2, inner)
            put(cpu, r + 0x3C, 1, rng.choice((0xFF, 1, rng.randrange(1, 0x100))))
            put(cpu, r + 0x40, 1, rng.choice((2, 0, 1, 0x80, rng.randrange(0x100))))
            put(cpu, O(inner), 1, rng.randrange(0x100))
            put(cpu, O(inner, 0x38), 1, rng.choice((0, 0xFF, rng.randrange(0x100))))
        elif cls in CONTAINERS:
            if rng.random() < 0.3:
                t = rng.choice(table)
                put(cpu, TYPES + 24 * t, 1, rng.choice(CONTAINERS))
                put(cpu, r + 6, 2, t)
            elif kinds and rng.random() < 0.6:
                put(cpu, r + 6, 2, rng.choice(kinds))
            put(cpu, r + 0x3C, 1, rng.choice((0xFF, 0xFF, 0xFF, 0, 1)))
            put(cpu, r + 0x3F, 1, rng.choice((0xFF, 0xFF, 0, rng.randrange(SAYS_OWN),
                                              SAYS_OWN, rng.randrange(0x100))))
            put(cpu, r + 0x40, 1, rng.choice((2, 0, 1, rng.randrange(0x100))))
            held = m0.rd(r + 0x3A, 2)
            inner = rng.choice((held, held, NOTHING, rng.choice(things) if things else NOTHING,
                                rng.randrange(COUNT)))
            put(cpu, r + 0x3A, 2, inner)
            if inner != NOTHING and rng.random() < 0.25:
                put(cpu, O(inner, 6), 2, GONE)
        elif cls == SWITCH_CLASS:
            put(cpu, r + 8, 2, rng.choice((0, 0, 0, 1, 2, 3, 4)))
            put(cpu, r + 0x38, 1, rng.choice((0, 1, 2, 3, 4, 5, rng.randrange(0x100))))
        if lv == 9:
            put(cpu, F(SEALS_FLAG), 1, rng.choice((0, 0, 1, rng.randrange(0x100))))
            put(cpu, levelin.INV_A + SWORD, 1, rng.choice((0, 0, 1)))
            put(cpu, levelin.INV_B + SWORD, 1, rng.choice((0, 0, 0, 1)))
            put(cpu, PLAYER_LEVEL, 1, rng.choice((1, 20, 49, 50, 51, 99)))
        t = struct.unpack_from("<H", cpu.ram, (r + 6) & MASK)[0]
        reach = struct.unpack_from("<H", cpu.ram, (TYPES + 24 * t + 6) & MASK)[0] + ADD
        a = rng.randrange(0x1000)
        if say or hand:
            d = rng.randrange(reach // 2 + 1)
        else:
            d = rng.choice((0, rng.randrange(reach // 2 + 1), rng.randrange(reach + 1),
                            rng.randrange(reach + 1), rng.randrange(reach + 0x400)))
        px = ox - ((movement.game_sin(a) * d) >> 12)
        pz = oz - ((movement.game_cos(a) * d) >> 12)
        # the point is the player's feet 0x1f4 down: in range from the object's
        # top above it to 0x9c4 below its foot
        py = oy + (USE_UP if say or hand else
                   rng.choice((USE_UP, USE_UP, 0, 0x800, rng.randrange(-0x800, 0xC00))))
        face = s16(movement.vec_angle(s32(ox - px), s32(oz - pz)))
        facing = s16(face + (rng.randrange(-TOL // 2, TOL // 2 + 1) if say or hand else
                             rng.choice((0, 0, rng.randrange(-TOL, TOL + 1),
                                         rng.randrange(-TOL, TOL + 1),
                                         rng.randrange(-0x800, 0x800)))))
        gives = [rng.random() < 0.5 for _ in range(6)]
        out.append((cpu, (px, py, pz), facing, gives))
    return out


def model_run(lv, ram, point, facing, gives):
    """The model over a copy of `ram`: the Mem it leaves, and in its `said`
    the types whose banner it announced."""
    m = Mem(ram)
    m.said = set()
    it = iter(gives)

    def give(mm, k):
        if next(it, False):
            mm.wr(O(k, 6), GONE, 2)
    entry0(lv, m, point, facing, give)
    return m


def compare(cpu, lv, point, facing, gives):
    """One run both ways: (what it did, None) when they agree, else what differs."""
    m = model_run(lv, bytes(cpu.ram), point, facing, gives)
    calls = game_run(cpu, point, facing, gives)
    what = (lv, tuple(m.calls))
    if [tuple(c) for c in m.calls] != [tuple(c) for c in calls]:
        return what, f"calls: model {m.calls}, game {calls}"
    a, b = m.ram, cpu.ram
    for lo, hi in ((0, levelin.STACK_LO), (levelin.STACK_HI, len(a))):
        if a[lo:hi] != b[lo:hi]:
            for i in range(lo, hi):
                if a[i] != b[i]:
                    return what, f"{0x80000000 | i:#x}: model {a[i]:#x}, game {b[i]:#x}" \
                        f" ({levelin._where(0x80000000 | i)})"
    return what, None


def check(out=sys.stdout, per_level=40, own_body=120, seed=83, verbose=False):
    """The model against every level's own entry 0: `own_body` runs on each
    of the eleven levels whose code is their own, so that every line of
    every table is reached, `per_level` on the others."""
    rng = random.Random(seed)
    ok = n = 0
    told = False
    kinds = {}
    seen, want = set(), set()
    turned = lifted = 0
    for lv in range(28):
        body = lv if lv in OWN_BODY else 0
        want.update((body, t) for t in says(lv))
        try:
            runs = cases(lv, own_body if lv in OWN_BODY else per_level, rng)
        except Exception as e:                                     # noqa: BLE001
            print(f"  level {lv}: no machine ({e})", file=out)
            continue
        for cpu, point, facing, gives in runs:
            n += 1
            m = model_run(lv, bytes(cpu.ram), point, facing, gives)
            seen.update((body, t) for t in m.said)
            turned += getattr(m, "turned", 0)
            lifted += getattr(m, "lifted", 0)
            what, why = compare(cpu, lv, point, facing, gives)
            if why is None:
                ok += 1
                for c in what[1]:
                    kinds[c[0]] = kinds.get(c[0], 0) + 1
            elif not told or verbose:
                told = True
                print(f"  level {lv}: {why}", file=out)
    said = ", ".join(f"{v} {k}s" for k, v in sorted(kinds.items()))
    lines = len(want & seen)
    print(f"entry 0, against the overlays' own over 28 levels: {ok} of {n} runs agree "
          f"({said}; {lines} of the {len(want)} lines of the twelve tables said, level 2's "
          f"switch turned {turned} times, level 9's seals lifted {lifted}) -- the calls in "
          f"order and all of RAM but the stack", file=out)
    if want - seen and verbose:
        print(f"  never said: {sorted(want - seen)}", file=out)
    return ok == n


NEAR = 0x2000                      # what the export keeps of a level about the player


def export(out_dir, per_level=5, seed=89):
    """barrelcheck.json: runs of the model on every level -- the bytes it
    read, the gives, the point and facing, the calls and the bytes it wrote
    -- which godot/selftest.gd holds godot/barrels.gd to. Objects more than
    NEAR from the point are taken off the level first (their type 0xff), and
    what a container kept holds stays, so that a case reads hundreds of bytes
    rather than thousands."""
    import json
    rng = random.Random(seed)
    rows = []
    for lv in range(28):
        for cpu, point, facing, gives in cases(lv, per_level, rng):
            ram = bytearray(cpu.ram)
            m0 = Mem(bytes(ram))
            keep = set()
            for k in range(COUNT):
                x, z = s32(m0.rd(O(k, 0x14), 4)), s32(m0.rd(O(k, 0x1C), 4))
                if abs(x - point[0]) <= NEAR and abs(z - point[2]) <= NEAR:
                    keep.add(k)
                    keep.add(m0.rd(O(k, 0x3A), 2))
            for k in range(COUNT):
                if k not in keep:
                    struct.pack_into("<H", ram, O(k, 6) & MASK, GONE)
            m = model_run(lv, bytes(ram), point, facing, gives)
            n = sum(1 for c in m.calls if c[0] == "give")
            rows.append({"level": lv, "point": list(point), "facing": facing,
                         "gives": [1 if g else 0 for g in gives[:n]],
                         "read": [[a, v] for a, v in sorted(m.read.items())],
                         "wrote": [[a, m.ram[a & MASK]] for a in sorted(m.written)],
                         "calls": [list(c) for c in m.calls]})
    path = os.path.join(out_dir, "barrelcheck.json")
    with open(path, "w") as fh:
        json.dump({"cases": rows}, fh, separators=(",", ":"))
    return path


def report(out=sys.stdout):
    """The twelve bodies, the levels on each and what each says."""
    import overlay
    bodies = {}
    for lv in range(28):
        raw, _p, _i = overlay.overlay(lv)
        if not raw:
            continue
        p0 = struct.unpack_from("<I", raw, 4)[0]
        key = lv if lv in OWN_BODY else 0
        bodies.setdefault(key, []).append((lv, p0))
    for key, lvs in sorted(bodies.items()):
        print(f"level {key}'s body at {lvs[0][1]:#x}, levels "
              f"{', '.join(str(lv) for lv, _ in lvs)}", file=out)
        extra = []
        if key == 2:
            extra.append("USE on class 0xa6 turns the lake's switch")
        if key == 9:
            extra.append("first, once: flag 0x36 and key_test_all(0xf1) with the sword or level 50")
        table = says(key)
        by = {}
        for t, b in sorted(table.items()):
            by.setdefault(b, []).append(t)
        for b, ts in sorted(by.items()):
            print(f"    {b:#04x} {NAMES[b]:15s} {' '.join(f'{t:#x}' for t in ts)}", file=out)
        for e in extra:
            print(f"    {e}", file=out)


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
