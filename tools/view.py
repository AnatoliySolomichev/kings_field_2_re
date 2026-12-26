#!/usr/bin/env python3
"""Which cells the game sees: view_table_build and the two passes that shade it.

    python3 tools/view.py --check    the model against the game's own
                                     view_table_build, every level
    python3 tools/view.py --walk     what render_walk asks of the table, the
                                     game's own creature and effects loops
    python3 tools/view.py --export D viewcheck.json for the self-test

`view_table_build` (`0x80034bf4`) runs every frame from `render_frame` and
fills `view_table` (`0x801aec84`), 25 by 25 bytes about the eye's cell, which
`render_walk` asks through `view_bits_at` before it draws a creature, an
object, a flame or an effect, and `draw_terrain` before a tile. No GTE: it
is integer arithmetic over the view's pitch and yaw (`0x801aec5c`,
`0x801aec5e`, as `view_pose_set` leaves them) and the eye's cell
(`0x801aec64`, `0x801aec68`: x and z `>> 11`).

**The cone.** The pitch folded into 0..0x400 gives the half-angle,
`0x1b8 + 584 * p >> 10`, about the yaw + 0x400. Its two edges are lines
through the window, whose sides come out of the cosines and sines in
eighths of a cell (`(-11 c + 0xc7ff) >> 12` and the like -- the eye's own
place in the window, about (12, 12)); a cell on the inner side of both is in
the cone. Then for each of the 625 cells, `d2` its square distance to the
eye's cell:

```
d2 < 5                  in the cone 0x1e, else 0
d2 < zone_view_byte^2   in the cone 0x1a, else 0     (the square times
                        cos(half / 2) >> 12 from a half-angle of 0x258 up)
d2 < 0x100              8
else                    0
```

A cross of five cells about the eye is 0x1e whatever the cone; a second
cross, about the cell the window's other corner names, is cleared unless
`player_state` is 0x11. The window's corner goes to `0x801aec74`,
`0x801aec78` (and their negations to `0x801aec6c`, `0x801aec70`).

**The shade.** By the yaw's half, `sub_800345f4` (yaw + 0x400 under 0x800)
or `sub_800348f4` walks the window -- the first from its first cell
forwards, the second from its last backwards -- and every seen cell whose
grid byte `+5` is 0xfd, 0xfe or 0xff (the cell's second layer: no drawn
tile) clears the run of cells beyond it, away from the eye, in one of eight
directions by `vec_angle` of the cell less the eye: down a column, a
diagonal, or along the row to its end. Both pass over 24 of the 25 rows and
columns, and the first steps a row outside the grid by 26 cells where it
steps one inside by 25 -- the game's own slips, kept. Both read the grid
outside its 80 by 80 cells near the edges (RAM before and after it).

`block_copy` takes 0x9c words into `view_table` -- 624 bytes of the 625: the
last cell of the window is never written.

**How it is held to the game** (`check`): the game's own view_table_build
run by tools/mipsrun.py over every level put into a snapshot
(`mipsrun.level_cpu`), the pitch, the yaw, the eye's cell, zone_view_byte
and player_state at random: the model must leave the same view_table and
the four words, and all of RAM but the stack.

**What render_walk asks of it** (`creature_seen`, `effect_seen`,
`walk_check`): a creature whose +9 is 1 is drawn while the byte at its place
has a bit of its +3 -- the floor it stands on, 2 or 1, of which the table's
values have the first and never the second -- or of 0x10 too for +0x28
0x2000; for +0x28 0x80000 the OR of the 7 by 7 cells about it against +3
alone. An effect: +8 & 3 of 2 everywhere, 1 or 3 while the byte at +0x18 has
a bit of +0xa. The game's own two loops are run over the table its own
view_table_build leaves, creatures and effects strewn about the eye.
"""
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

PITCH, YAW = 0x801AEC5C, 0x801AEC5E
EYE_X, EYE_Z = 0x801AEC64, 0x801AEC68
ORIGIN = 0x801AEC6C               # +0 -ox, +4 -oz, +8 ox, +0xc oz
VIEW_TABLE = 0x801AEC84
ZONE_VIEW = 0x801AEAE9
PLAYER_STATE = 0x801B25E5
LEVEL_GRID = 0x801D4464
BUILD = 0x80034BF4
W = 25                            # the window's side
CELLS = W * W                     # 625
COPIED = 0x9C * 4                 # 624: what block_copy takes


def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def s32(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def _edge(sn, k, base):
    """`((sn << 4) + k + 0xc7ff) << 4 >> 16` in 32 bits, the line's step."""
    return s32(s32((sn << 4) + k + 0xC7FF) << 4) >> 16


def cone(pitch, yaw, zone, player_state):
    """view_table_build's first part: the 625 bytes before the shade, the
    eye's place in the window (col, row) and the other cross's (col, row)."""
    import movement
    p = pitch & 0xFFF
    yaw = s16(yaw) + 0x400
    if not p < 0x801:
        p = 0x1000 - p
    if not p < 0x401:
        p = 0x800 - p
    v = ((((p << 3) + p) << 3) + p) << 3
    if v < 0:
        v += 0x3FF
    half = (v >> 10) + 0x1B8
    c, sn = movement.game_cos(yaw), movement.game_sin(yaw)
    c1, s1_ = movement.game_cos(yaw - half), movement.game_sin(yaw - half)
    c2, s2_ = movement.game_cos(yaw + half), movement.game_sin(yaw + half)
    kc, ks = c - 12 * c, sn - 12 * sn            # -11 cos, -11 sin
    t2 = (kc + 0xC7FF) >> 12
    t1 = (ks + 0xC7FF) >> 12
    t0, a3 = s16(t1), s16(t2)
    s6 = _edge(s1_, ks, 0) - t0                  # sin(yaw - half)'s row step
    s1 = _edge(c1, kc, 0) - a3                   # cos(yaw - half)'s
    s0 = _edge(s2_, ks, 0) - t0                  # sin(yaw + half)'s
    s2 = _edge(c2, kc, 0) - a3                   # cos(yaw + half)'s
    fp = s32(-s6 * a3) + s32(s1 * t0)
    s3 = s32(-s0 * a3) + s32(s2 * t0)
    col = ((0xC7FF - (c << 3)) & 0xFFFFFFFF) >> 12      # srl: the eye's column
    row = ((0xC7FF - (sn << 3)) & 0xFFFFFFFF) >> 12     # and row
    if half < 0x258:
        far = zone * zone
    else:
        far = s32(zone * zone * movement.game_cos(half >> 1)) >> 12
    t7, t6 = s16(col), s16(row)
    out = bytearray(CELLS)
    a2 = a3_ = t0_ = t1_ = t2_ = t4 = 0
    for i in range(CELLS):
        if not a2 < 0x19:
            t0_ = a3_ = a2 = 0
            t2_ += s2
            t1_ += s1
            t4 += 1
        dx, dz = a2 - t7, t4 - t6
        d2 = (s32(dx * dx) + s32(dz * dz)) & 0xFFFFFFFF
        e1 = s32(a3_ - t1_ + fp)
        e2 = s32(t0_ - t2_ + s3)
        inside = not e1 > 0 and not e2 < 0
        if d2 < 5:
            out[i] = 0x1E if inside else 0
        elif d2 < (far & 0xFFFFFFFF):
            out[i] = 0x1A if inside else 0
        elif d2 < 0x100:
            out[i] = 8
        else:
            out[i] = 0
        a2 += 1
        t0_ += s0
        a3_ += s6
    ec, er = s16(col), s16(row)
    for dc, dr in ((0, -1), (-1, 0), (0, 0), (1, 0), (0, 1)):
        out[(er + dr) * W + ec + dc] = 0x1E
    if player_state != 0x11:
        oc, orow = s16(t2), s16(t1)
        for dc, dr in ((0, -1), (-1, 0), (0, 0), (1, 0), (0, 1)):
            out[(orow + dr) * W + oc + dc] = 0
    return out, (ec, er), yaw


# the eight runs, by vec_angle of the cell less the eye: (the angle's start,
# the step through the window, and whether the run is along the row)
RUNS = ((0x100, 0x18, None), (0x300, -1, "left"), (0x500, -0x1A, None),
        (0x700, -0x19, None), (0x900, -0x18, None), (0xB00, 1, "right"),
        (0xD00, 0x1A, None))


def _blocks(b):
    """A cell the shade starts from: its grid byte +5 0xfd, 0xfe or 0xff."""
    return ((b + 2) & 0xFF) < 2 or b == 0xFD


def shade(out, ox, oz, ex, ez, forward, grid_byte):
    """sub_800345f4 (forward) and sub_800348f4: the runs cleared beyond the
    cells that block, over the window whose corner is (ox, oz) in cells,
    the eye at (ex, ez); grid_byte(address) reads RAM."""
    import movement
    lo, hi = 0, CELLS - 1                         # 0x1f800120 .. 0x1f800390
    p = 0 if forward else CELLS - 1
    step = 1 if forward else -1
    row = oz if forward else oz + 0x18
    for _r in range(0x18):
        row_ok = row < 0x50 if forward else row > 0
        if not row_ok:
            p += step * 0x1A
            row += step
            continue
        col = ox if forward else ox + 0x18
        for k in range(0x18, 0, -1):              # s4 from 0x18 down to 1
            col_ok = col < 0x50 if forward else col > 0
            if col_ok and 0 <= p < CELLS and out[p] != 0 and \
                    _blocks(grid_byte(LEVEL_GRID + 800 * row + 10 * col + 5)):
                ang = movement.vec_angle(col - ex, row - ez) & 0xFFFFFFFF
                _run(out, p, ang, k, forward, lo, hi)
            elif col_ok and not 0 <= p < CELLS:
                raise AssertionError("the walk left the window")
            col += step
            p += step
        p += step
        row += step
    return out


def _run(out, p, ang, k, forward, lo, hi):
    """One run cleared from p, the cell itself first, by the angle."""
    a0 = (ang - 0x100) & 0xFFFFFFFF
    if not a0 < 0xE00:
        d, n = 0x19, None
    else:
        for start, d, along in RUNS:
            if ((ang - start) & 0xFFFFFFFF) < 0x200:
                break
        else:
            return
        if along == "left":
            n = (0x19 - k) if forward else k
        elif along == "right":
            n = k if forward else (0x19 - k)
        else:
            n = None
    while True:
        out[p] = 0
        p += d
        if p < lo or hi < p:
            return
        if n is not None:
            n -= 1
            if n == 0:
                return


def build(pitch, yaw, ex, ez, zone, player_state, grid_byte):
    """view_table_build whole: (the 625 bytes in the scratchpad, of which
    view_table gets the first 624; the corner (ox, oz); the four words at
    0x801aec6c: -ox, -oz, ox, oz -- as it writes them: col - ex, row - ez,
    their negations)."""
    out, (col, row), yaw4 = cone(pitch, yaw, zone, player_state)
    ox, oz = -(col - ex), -(row - ez)
    shade(out, ox, oz, ex, ez, (yaw4 & 0xFFF) < 0x800, grid_byte)
    return out, (ox, oz), [s32(col - ex), s32(row - ez), s32(ox), s32(oz)]


def bits_at(table, ox, oz, x, z):
    """view_bits_at (0x80040694): the byte of the cell (x, z) is in, 0 outside
    the window (the corner from 0x801aec6c/70 as the build left it)."""
    c, r = (x >> 11) - ox, (z >> 11) - oz
    if 0 <= c < W and 0 <= r < W:
        return table[r * W + c]
    return 0


def bits_around(table, ox, oz, x, z, n):
    """view_bits_around (0x80040708): the OR of the (2n + 1)^2 cells about
    the one (x, z) is in, those outside the window left out."""
    c0, r0 = (x >> 11) - ox - n, (z >> 11) - oz - n
    v = 0
    for r in range(r0, r0 + 2 * n + 1):
        if not 0 <= r < W:
            continue
        for c in range(c0, c0 + 2 * n + 1):
            if 0 <= c < W:
                v |= table[r * W + c]
    return v & 0xFF


# --- against the game's own ------------------------------------------------------

def cases(lv, n, rng, snap="a1"):
    import mipsrun
    cpu = mipsrun.level_cpu(lv, snap)
    ram0 = bytes(cpu.ram)
    out = []
    for _ in range(n):
        ram = bytearray(ram0)

        def put(a, size, v, ram=ram):
            o = a & 0x1FFFFF
            ram[o:o + size] = (v & ((1 << (8 * size)) - 1)).to_bytes(size, "little")
        pitch = rng.choice((0, 0x40, 0xFC0, 0x400, 0x801, rng.randrange(0x10000)))
        yaw = rng.randrange(0x10000)
        ex = rng.choice((rng.randrange(80), rng.randrange(2, 78), 0, 79, 5))
        ez = rng.choice((rng.randrange(80), rng.randrange(2, 78), 0, 79, 5))
        put(PITCH, 2, pitch)
        put(YAW, 2, yaw)
        put(EYE_X, 4, ex)
        put(EYE_Z, 4, ez)
        put(ZONE_VIEW, 1, rng.choice((13, 12, 9, rng.randrange(0x20))))
        put(PLAYER_STATE, 1, rng.choice((0, 0, 0x11, 0x10)))
        out.append(bytes(ram))
    return out


def run_game(ram):
    import mipsrun
    import effects
    cpu = effects._game(ram)
    effects._call(cpu, BUILD, [])
    return cpu


def model_of(ram):
    def u(a, n):
        return int.from_bytes(ram[a & 0x1FFFFF:(a & 0x1FFFFF) + n], "little")
    return build(u(PITCH, 2), u(YAW, 2), s32(u(EYE_X, 4)), s32(u(EYE_Z, 4)),
                 u(ZONE_VIEW, 1), u(PLAYER_STATE, 1), lambda a: u(a, 1))


def check(out=sys.stdout, per_level=40, seed=0x5EE, verbose=False):
    import levelin
    rng = random.Random(seed)
    ok = n = 0
    told = 0
    seen = {0: 0, 8: 0, 0x1A: 0, 0x1E: 0}
    shaded = 0
    for lv in range(28):
        try:
            runs = cases(lv, per_level, rng)
        except Exception as e:                                     # noqa: BLE001
            print(f"  level {lv}: no machine ({e})", file=out)
            continue
        for ram in runs:
            cpu = run_game(ram)
            table, _corner, words = model_of(ram)
            want = bytearray(ram)
            o = VIEW_TABLE & 0x1FFFFF
            want[o:o + COPIED] = table[:COPIED]
            for i, w in enumerate(words):
                struct.pack_into("<i", want, (ORIGIN & 0x1FFFFF) + 4 * i, w)
            n += 1
            why = None
            for lo, hi in ((0, levelin.STACK_LO), (levelin.STACK_HI, len(want))):
                if want[lo:hi] != cpu.ram[lo:hi]:
                    i = next(i for i in range(lo, hi) if want[i] != cpu.ram[i])
                    a = 0x80000000 | i
                    where = (f"view_table cell {a - VIEW_TABLE}" if VIEW_TABLE <= a <
                             VIEW_TABLE + COPIED else f"{a:#x}")
                    why = f"{where}: model {want[i]:#x}, game {cpu.ram[i]:#x}"
                    break
            if why is None:
                ok += 1
                for b in table[:COPIED]:
                    seen[b] = seen.get(b, 0) + 1
                plain, _c, _y = cone(*[int.from_bytes(ram[(a & 0x1FFFFF):(a & 0x1FFFFF) + k],
                                                      "little")
                                       for a, k in ((PITCH, 2), (YAW, 2), (ZONE_VIEW, 1),
                                                    (PLAYER_STATE, 1))])
                shaded += sum(1 for x, y in zip(plain[:COPIED], table[:COPIED]) if x != y)
            elif told < (10 if verbose else 1):
                told += 1
                print(f"  level {lv}: {why}", file=out)
    print(f"  view_table_build, against the game's own on every level: {ok} of {n} runs -- "
          f"view_table, the corner and all of RAM but the stack; cells "
          + ", ".join(f"{k:#x} {v}" for k, v in sorted(seen.items()))
          + f"; {shaded} of them cleared by the shade", file=out)
    return ok == n and n > 0


# --- what render_walk asks of the table -------------------------------------

WALK = 0x80040AE4                  # render_walk
WALK_CREATURES_END = 0x80040DB4    # past its first loop, before the banks are asked
EFFECTS_LOOP, EFFECTS_END = 0x8004165C, 0x800418E4
MODEL_PTR, DRAW_PLAIN = 0x800405E8, 0x8003E34C
ACTOR_TABLE, ACTOR_STRIDE, ACTORS = 0x80185DA8, 0x88, 200
KIND_TABLE, KIND_STRIDE = 0x8018C7E8, 120
EFFECT_SLOTS, EFFECT_STRIDE, EFFECTS = 0x801B80EC, 0x4C, 128
SEEN_AROUND = 0x80000             # a creature's +0x28: the 7 by 7 cells about it
SEEN_ANY = 0x2000                 # and 0x10 with its +3: any cell in the cone
SCRATCH = 0x1F800000
MODEL_MARKS, BANK_MARKS = 0x124, 0x270   # in the scratchpad: 0x20 and 0x18 words


def creature_seen(table, ox, oz, x, z, floor, flags):
    """render_walk's test for a creature whose +9 is 1 (0x80040bac): the
    view's byte at its place has a bit of its +3 -- the floor it stands on,
    2 or 1, which the table's 0x1e and 0x1a have the first of and none the
    second -- or of 0x10 too while +0x28 has 0x2000; with +0x28 0x80000 the
    OR of the 7 by 7 cells about it (view_bits_around(3), 0x80040d80), and
    against +3 alone, read again: the 0x10 is not asked there."""
    if flags & SEEN_AROUND:
        return (bits_around(table, ox, oz, x, z, 3) & floor) != 0
    want = floor | (0x10 if flags & SEEN_ANY else 0)
    return (bits_at(table, ox, oz, x, z) & want) != 0


def effect_seen(table, ox, oz, x, z, mode, mask):
    """render_walk's test for an effect slot (0x8004167c): +8 & 3 of 0 is not
    drawn, 2 drawn wherever it is, 1 or 3 while the view's byte at +0x18
    has a bit of +0xa."""
    m = mode & 3
    if m == 0:
        return False
    if m == 2:
        return True
    return (bits_at(table, ox, oz, x, z) & mask) != 0


def _game_table(ram, table):
    """The table as the game holds it: the model's 624 cells and the last
    one RAM's, which block_copy never writes (0 in every snapshot)."""
    t = bytearray(table)
    o = VIEW_TABLE & 0x1FFFFF
    t[COPIED:CELLS] = ram[o + COPIED:o + CELLS]
    return t


def _scatter(ram, rng):
    """The 200 creature slots and the 128 effect slots laid about the eye at
    random: awake or not, the floor, the two flags, the place."""
    ex = struct.unpack_from("<i", ram, EYE_X & 0x1FFFFF)[0]
    ez = struct.unpack_from("<i", ram, EYE_Z & 0x1FFFFF)[0]

    def near():
        return (((ex + rng.randrange(-15, 16)) << 11) + rng.randrange(2048),
                ((ez + rng.randrange(-15, 16)) << 11) + rng.randrange(2048))
    for k in range(ACTORS):
        o = (ACTOR_TABLE & 0x1FFFFF) + ACTOR_STRIDE * k
        ram[o + 9] = rng.choice((1, 1, 1, 0, 2))
        ram[o + 3] = rng.choice((2, 2, 2, 1, 0, 3, 0x10, rng.randrange(256)))
        fl = struct.unpack_from("<I", ram, o + 0x28)[0] & ~(SEEN_AROUND | SEEN_ANY)
        fl |= rng.choice((0, 0, 0, SEEN_AROUND, SEEN_ANY, SEEN_AROUND | SEEN_ANY))
        struct.pack_into("<I", ram, o + 0x28, fl)
        x, z = near()
        struct.pack_into("<iii", ram, o + 0x2C, x, -rng.randrange(0x1000), z)
        ram[o + 2] = rng.randrange(32)
        ram[o + 1] = rng.randrange(0x80)
    for k in range(EFFECTS):
        o = (EFFECT_SLOTS & 0x1FFFFF) + EFFECT_STRIDE * k
        ram[o] = rng.choice((0xFF, rng.randrange(0x40), rng.randrange(0x40)))
        ram[o + 8] = rng.randrange(16)
        ram[o + 0xA] = rng.choice((2, 2, 1, 0x10, 8, 0, rng.randrange(256)))
        x, z = near()
        struct.pack_into("<iii", ram, o + 0x18, x, -rng.randrange(0x1000), z)


def _run_to(cpu, start, end, regs=()):
    import mipsrun
    for r, v in regs:
        cpu.r[r] = v
    cpu.r[29] = mipsrun.STACK - 0x200
    cpu.r[31] = mipsrun.RETURN
    cpu.pc = start
    steps = 0
    while cpu.pc != end:
        cpu.step()
        steps += 1
        if steps > 1000000:
            raise RuntimeError(f"render_walk ran away from {start:#x}")


def walk_check(out=sys.stdout, per_level=10, seed=0x3A1):
    """render_walk's creature loop and its effects loop, the game's own over
    the table the game's own view_table_build leaves, against the model: the
    creatures it asks model_ptr for (the draw) and the marks it leaves in the
    scratchpad -- the models' at 0x124 + mesh, the sound banks' at 0x270 +
    the kind's +7 and +8 -- and the effects it hands draw_model_plain."""
    import effects
    rng = random.Random(seed)
    ok = n = 0
    first = None
    tally = {"drawn": 0, "unseen": 0, "asleep": 0, "effects": 0, "effects unseen": 0}
    for lv in range(28):
        for ram in cases(lv, per_level, rng):
            ram = bytearray(ram)
            _scatter(ram, rng)
            table, (ox, oz), _w = model_of(ram)
            table = _game_table(ram, table)
            cpu = effects._game(bytes(ram))
            effects._call(cpu, BUILD, [])
            before = bytearray(cpu.scratch)
            asked = []

            def mp(c):
                asked.append(((c.r[18] - ACTOR_TABLE) // ACTOR_STRIDE, c.r[4] & 0xFFFF))
                c.wr(c.r[5], 4, 0)          # not resident: no draw, the marks still
                return 0
            cpu.hooks[MODEL_PTR] = mp
            _run_to(cpu, WALK, WALK_CREATURES_END)
            drawn = []
            cpu.hooks[DRAW_PLAIN] = lambda c: drawn.append(
                (c.r[20] - EFFECT_SLOTS) // EFFECT_STRIDE) or 0
            _run_to(cpu, EFFECTS_LOOP, EFFECTS_END, ((21, SCRATCH), (23, 0x7F)))
            want, sc = [], before
            sc[MODEL_MARKS:MODEL_MARKS + 0x80] = bytes(0x80)
            sc[BANK_MARKS:BANK_MARKS + 0x60] = bytes(0x60)
            for k in range(ACTORS):
                o = (ACTOR_TABLE & 0x1FFFFF) + ACTOR_STRIDE * k
                a = ram[o:o + ACTOR_STRIDE]
                if a[9] != 1:
                    tally["asleep"] += 1
                    continue
                fl = struct.unpack_from("<I", a, 0x28)[0]
                x, _y, z = struct.unpack_from("<iii", a, 0x2C)
                if not creature_seen(table, ox, oz, x, z, a[3], fl):
                    tally["unseen"] += 1
                    continue
                tally["drawn"] += 1
                want.append((k, a[1] + 0x80))
                kind = (KIND_TABLE & 0x1FFFFF) + KIND_STRIDE * a[2]
                sc[BANK_MARKS + ram[kind + 7]] = 1
                sc[BANK_MARKS + ram[kind + 8]] = 1
                sc[MODEL_MARKS + a[1]] = 1
            fx = []
            for k in range(EFFECTS):
                o = (EFFECT_SLOTS & 0x1FFFFF) + EFFECT_STRIDE * k
                x, _y, z = struct.unpack_from("<iii", ram, o + 0x18)
                if ram[o] == 0xFF or (ram[o + 8] & 3) == 0:
                    continue
                if not effect_seen(table, ox, oz, x, z, ram[o + 8], ram[o + 0xA]):
                    tally["effects unseen"] += 1
                    continue
                fx.append(k)
                tally["effects"] += 1
            marks = [MODEL_MARKS + i for i in range(0x80)] + [BANK_MARKS + i for i in range(0x100)]
            bad = [i for i in marks if i < len(sc) and sc[i] != cpu.scratch[i]]
            same = asked == want and drawn == fx and not bad
            n += 1
            ok += same
            if not same and first is None:
                first = (f"level {lv}: creatures game-only {[c for c in asked if c not in want][:3]} "
                         f"model-only {[c for c in want if c not in asked][:3]}; effects "
                         f"game-only {[k for k in drawn if k not in fx][:3]} model-only "
                         f"{[k for k in fx if k not in drawn][:3]}; marks "
                         f"{[hex(SCRATCH + i) for i in bad[:4]]}")
    print(f"  render_walk's creature and effects loops, the game's own over the table its "
          f"own view_table_build leaves, on every level: {ok} of {n} runs -- the creatures "
          f"drawn and the marks they leave, the effects drawn; {tally['drawn']} creatures "
          f"drawn, {tally['unseen']} out of view, {tally['asleep']} not awake; "
          f"{tally['effects']} effects drawn, {tally['effects unseen']} out of view", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n



# --- the object loop ------------------------------------------------------

OBJECT_LOOP, OBJECT_END = 0x80040E24, 0x80041530
OBJECT_TABLE, OBJECT_STRIDE, OBJECTS = 0x80191A5C, 0x44, 396
TYPE_TABLE, TYPE_STRIDE = 0x8018FB3C, 24
DRAW_LIT, DRAW_AT_EYE, OBJECT_IN_VIEW = 0x8003F304, 0x800400AC, 0x800407CC
SOUND_PLAY_2D = 0x8001576C
VBLANK_COUNT = 0x801C12E8
SKIPPED = (0xE9, 0xE5)
ZONE, SKY, AT_EYE = 0x1F, 0xF0, 0xF2
OBJECT_MARKS = 0x124              # + the type: the models'; 0x270 + type +2: the banks'


def object_seen(table, ox, oz, x, z, b0, flags3, n):
    """render_walk's test for an object of no class of its own (0x800412ac):
    the view's byte at +0x14 -- or, for +3 & 0xa of 2, the OR of the (2n+1)^2
    cells about it, n the type's +0xc -- against +0; +3 bit 8 drawn
    regardless."""
    if flags3 & 0xA == 2:
        bits = bits_around(table, ox, oz, x, z, n)
    else:
        bits = bits_at(table, ox, oz, x, z)
    return (bits & b0) != 0 or (flags3 & 8) != 0


def object_loop(ram, table, ox, oz, vblank, slot_of):
    """render_walk's object loop over RAM `ram` (changed in place): every
    slot's +3 losing 0x80; the zones (tools/ambient.py zone); the sky and
    the models at the eye as object_in_view answers 0; the rest by
    object_seen -- a drawn one's model and bank marked and +3 gaining 0x80.
    (drawn slots, the scratchpad's marks {offset: 1}, the sounds)."""
    import ambient
    drawn, marks, sounds = [], {}, []
    px, py, pz = struct.unpack_from("<iii", ram, ambient.PLAYER_POS & 0x1FFFFF)
    for k in range(OBJECTS):
        at = (OBJECT_TABLE & 0x1FFFFF) + OBJECT_STRIDE * k
        typ = struct.unpack_from("<H", ram, at + 6)[0]
        if typ == 0xFF:
            continue
        ram[at + 3] &= 0x7F
        cls = ram[at + 4]
        if cls in SKIPPED or cls in (SKY, AT_EYE):
            continue
        if cls == ZONE:
            z = ambient.of_record(ram[at:at + OBJECT_STRIDE])
            mark, sound = ambient.zone(z, (px, py, pz), vblank, slot_of)
            struct.pack_into("<I", ram, at + 0x40, z["clock"])
            if mark is not None:
                marks[ambient.MARKS + mark] = 1
            if sound:
                sounds.append(sound)
            continue
        row = (TYPE_TABLE & 0x1FFFFF) + TYPE_STRIDE * typ
        x, _y, zz = struct.unpack_from("<iii", ram, at + 0x14)
        if not object_seen(table, ox, oz, x, zz, ram[at], ram[at + 3], ram[row + 0xC]):
            continue
        marks[OBJECT_MARKS + typ] = 1
        marks[ambient.MARKS + ram[row + 2]] = 1
        drawn.append(k)
        ram[at + 3] |= 0x80
    return drawn, marks, sounds


def object_check(out=sys.stdout, per_level=8, seed=0x0B1):
    """render_walk's object loop against the game's own over every level's
    objects as load_object_placement leaves them (mipsrun.level_cpu), the
    table the game's own view_table_build leaves, the records' +0 and +3
    and places strewn about the eye: the objects drawn, the marks for the
    models and the banks, the zones' sounds and all of RAM but the stack."""
    import effects
    import ambient
    import mipsrun
    rng = random.Random(seed)
    ok = n = 0
    first = None
    tally = {"drawn": 0, "unseen": 0, "around": 0}
    lo, hi = (mipsrun.STACK - 0x1000) & 0x1FFFFF, mipsrun.STACK & 0x1FFFFF
    for lv in range(28):
        try:
            runs = cases(lv, per_level, rng)
        except Exception as e:                                     # noqa: BLE001
            print(f"  level {lv}: no machine ({e})", file=out)
            continue
        for ram in runs:
            ram = bytearray(ram)
            ex = struct.unpack_from("<i", ram, EYE_X & 0x1FFFFF)[0]
            ez = struct.unpack_from("<i", ram, EYE_Z & 0x1FFFFF)[0]
            for k in range(OBJECTS):
                at = (OBJECT_TABLE & 0x1FFFFF) + OBJECT_STRIDE * k
                if struct.unpack_from("<H", ram, at + 6)[0] == 0xFF or ram[at + 4] == ZONE:
                    continue
                if rng.random() < 0.5:
                    ram[at] = rng.choice((2, 2, 0, 1, 3, rng.randrange(256)))
                    ram[at + 3] = (ram[at + 3] & ~0xA & 0xFF) | rng.choice((0, 0, 2, 0xA, 8, 0x80))
                    struct.pack_into("<i", ram, at + 0x14,
                                     ((ex + rng.randrange(-15, 16)) << 11) + rng.randrange(2048))
                    struct.pack_into("<i", ram, at + 0x1C,
                                     ((ez + rng.randrange(-15, 16)) << 11) + rng.randrange(2048))
            p = ((ex << 11) + rng.randrange(2048), -rng.randrange(0x1000), (ez << 11) + rng.randrange(2048))
            struct.pack_into("<iii", ram, ambient.PLAYER_POS & 0x1FFFFF, *p)
            vblank = rng.randrange(1 << 20)
            table, (ox, oz), _w = model_of(ram)
            table = _game_table(ram, table)
            cpu = effects._game(bytes(ram))
            effects._call(cpu, BUILD, [])
            cpu.scratch[0x124:0x290] = bytes(0x290 - 0x124)
            before = bytes(cpu.ram)
            g_drawn, g_sounds = [], []

            def mp(c):
                c.wr(c.r[5], 4, 0x80100000)       # resident: the draw follows
                return 0

            def draw(c):
                g_drawn.append((c.r[20] - OBJECT_TABLE) // OBJECT_STRIDE)
                return 0
            cpu.hooks[MODEL_PTR] = mp
            cpu.hooks[DRAW_PLAIN] = draw
            cpu.hooks[DRAW_LIT] = draw
            cpu.hooks[DRAW_AT_EYE] = draw
            cpu.hooks[OBJECT_IN_VIEW] = lambda c: 0
            cpu.hooks[SOUND_PLAY_2D] = lambda c: g_sounds.append((c.r[4], ambient.s32(c.r[5]))) or 0
            cpu.wr(mipsrun.STACK - 0x200 + 0x60, 4, vblank)   # render_walk's frame word
            _run_to(cpu, OBJECT_LOOP, OBJECT_END, ((21, SCRATCH), (23, 0x18B)))
            want = bytearray(before)
            sb = lambda s, ram=before: struct.unpack_from(          # noqa: E731
                "<H", ram, (ambient.SOUND_RECORDS & 0x1FFFFF) + 10 * s)[0]
            m_drawn, m_marks, m_sounds = object_loop(want, table, ox, oz, vblank, sb)
            bad = mipsrun.differ(want, cpu.ram, lo, hi)
            g_marks = {i: 1 for i in range(0x124, 0x290) if cpu.scratch[i]}
            m_marks = {i: v for i, v in m_marks.items() if 0x124 <= i < 0x290}
            same = not bad and g_drawn == m_drawn and g_marks == m_marks and g_sounds == m_sounds
            n += 1
            ok += same
            tally["drawn"] += len(m_drawn)
            if not same and first is None:
                first = (f"level {lv}: bytes {[hex(0x80000000 + i) for i in bad[:3]]}; drawn "
                         f"game-only {[k for k in g_drawn if k not in m_drawn][:3]} model-only "
                         f"{[k for k in m_drawn if k not in g_drawn][:3]}; marks "
                         f"{sorted(set(g_marks) ^ set(m_marks))[:4]}; sounds {g_sounds} {m_sounds}")
    print(f"  render_walk's object loop, the game's own over the table its own "
          f"view_table_build leaves, on every level: {ok} of {n} runs -- the objects drawn, "
          f"the marks for the models and the banks, the zones' sounds and all of RAM but "
          f"the stack; {tally['drawn']} drawn", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def backdrop_check(out=sys.stdout, runs=12, seed=0xF2):
    """Class 0xf2's own path in render_walk (0x80040e9c) against the game's
    own over level 4 -- the one level that places it, thirteen records -- as
    its loader leaves the table, the eye strewn over the map and the view
    table its own view_table_build leaves: object_in_view the game's own,
    draw_model_lit stood in and what it is handed kept -- the record, the
    point (tools/level3d.py backdrop_place's) and the three angles (+0x24,
    +0x26 + 0x800, +0x28)."""
    import effects
    import level3d
    import mipsrun
    rng = random.Random(seed)
    base = bytes(mipsrun.level_cpu(4).ram)
    ok = n = 0
    first = None
    for ram in cases(4, runs, rng):
        cpu = effects._game(bytes(ram))
        effects._call(cpu, BUILD, [])
        cpu.scratch[0x124:0x290] = bytes(0x290 - 0x124)
        got = []

        def mp(c):
            c.wr(c.r[5], 4, 0x80100000)
            return 0

        def lit(c):
            k = (c.r[20] - OBJECT_TABLE) // OBJECT_STRIDE
            got.append([k] + [ambient_s32(c.rd(c.r[6] + 4 * i, 4)) for i in range(3)]
                       + [c.rd(c.r[7] + 2 * i, 2) for i in range(3)])
            return 0
        cpu.hooks[MODEL_PTR] = mp
        cpu.hooks[DRAW_PLAIN] = lambda c: 0
        cpu.hooks[DRAW_LIT] = lit
        cpu.hooks[DRAW_AT_EYE] = lambda c: 0
        cpu.hooks[SOUND_PLAY_2D] = lambda c: 0
        _run_to(cpu, OBJECT_LOOP, OBJECT_END, ((21, SCRATCH), (23, 0x18B)))
        want = []
        for k in range(OBJECTS):
            at = (OBJECT_TABLE & 0x1FFFFF) + OBJECT_STRIDE * k
            if base[at + 4] != 0xF2 or struct.unpack_from("<H", base, at + 6)[0] == 0xFF:
                continue
            o = {"x": struct.unpack_from("<i", base, at + 0x14)[0],
                 "y": struct.unpack_from("<i", base, at + 0x18)[0],
                 "z": struct.unpack_from("<i", base, at + 0x1C)[0],
                 "tail": base[at + 0x38:at + 0x44]}
            ang = struct.unpack_from("<3H", base, at + 0x24)
            want.append([k] + list(level3d.backdrop_place(o))
                        + [ang[0], (ang[1] + 0x800) & 0xFFFF, ang[2]])
        mine = [g for g in got if g[0] in {w[0] for w in want}]
        n += 1
        same = mine == want and len(want) > 0
        ok += same
        if not same and first is None:
            first = f"game {mine[:2]}, level3d.backdrop_place {want[:2]}"
    print(f"  render_walk's object loop, class 0xf2's own path, the game's own over level 4: "
          f"{ok} of {n} runs -- every record drawn by draw_model_lit at backdrop_place's point "
          f"and its angles (13 a run)", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def ambient_s32(v):
    v &= 0xFFFFFFFF
    return v - (1 << 32) if v & 0x80000000 else v


ABOVE, BELOW = 1200, 1100         # the cells round the grid the shades can reach: thirteen rows and a window's width


def edges(lv):
    """The bytes the shades take for +5 of the cells above the grid's first
    row and past its last, ABOVE and BELOW of them, by the flat index: what
    lies there never changes while a level is played -- before it the
    weapons' table (0x801d37a4) up to the grid itself, zeros, and the end of
    the level's own entry 3n as it was read; after it 0x600 zeros and the
    level's tile shapes (0x801e4464)."""
    import equip
    import objload
    from tarc import TArc
    raw = bytes(TArc(objload.FDAT).raw(3 * lv))
    buf, shapes = 0x801C17A4, 0x801E4464
    at = 4 + struct.unpack_from("<I", raw, 0)[0] + 4
    laid = ((buf, raw), (0x801D37A4, b"".join(bytes(w) for w in equip.tables()[0])), (shapes, raw[at:at + 0x2000]))

    def byte(i):
        a = LEVEL_GRID + 10 * i + 5
        return next((b[a - o] for o, b in laid if o <= a < o + len(b)), 0)
    return bytes(byte(i) for i in range(-ABOVE, 0)) + bytes(byte(6400 + i) for i in range(BELOW))


def unread(lv):
    """Which of edges()' cells the level's entry is too short to reach, below
    the weapons' table: the first and the one after the last. A longer entry
    read before leaves its own there."""
    import objload
    from tarc import TArc
    end = 0x801C17A4 + len(TArc(objload.FDAT).raw(3 * lv))
    return tuple(max(0, -((LEVEL_GRID + 5 - a) // 10) + ABOVE) for a in (end, 0x801D37A4))


def edges_check(out=sys.stdout):
    """edges against every snapshot's RAM."""
    import glob
    ok = n = 0
    for f in sorted(glob.glob(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "out", "snap", "*.ram"))):
        ram = open(f, "rb").read()
        g = LEVEL_GRID & 0x1FFFFF
        if not any(ram[g - 0x3C0:g - 0x300]):    # taken before the weapons' table was read
            continue
        want = edges(ram[0x18FADD])
        got = bytes(ram[g + 10 * i + 5] for i in range(-ABOVE, 0)) + bytes(ram[g + 10 * (6400 + i) + 5] for i in range(BELOW))
        far = ABOVE + (0x801E4464 + 0x2000 - LEVEL_GRID - 5) // 10 - 6400      # the collision's scratch past the shapes
        n += 1
        ok += got[:far] == want[:far]
    print(f"  what the shades read round the grid: {ok} of {n} snapshots as edges() has it", file=out)
    return ok == n


def port_grid(lv):
    """The grid's byte +5 as the port reads it (godot/view.gd _upper): by the
    flat cell index 80 * row + col, which is the game's address arithmetic,
    edges() outside the grid."""
    import collision
    lvl = collision.Level(lv)
    upper = bytes(lvl.cell(i % 80, i // 80)[5] for i in range(6400))
    round_ = edges(lv)

    def byte(a):
        i = (a - LEVEL_GRID - 5) // 10
        return upper[i] if 0 <= i < 6400 else round_[ABOVE + i] if -ABOVE <= i < 0 \
            else round_[ABOVE + i - 6400] if 6400 <= i < 6400 + BELOW else 0
    return byte


def export(out_dir, n=160, seed=0x5EF, lv=0):
    """viewcheck.json for godot/selftest.gd: the build on level 0's grid as
    the port reads it, at random pitch, yaw, eye, zone and state, and with
    each table sixteen of render_walk's tests, a creature's or an effect's,
    about the eye."""
    import json
    rng = random.Random(seed)
    grid = port_grid(lv)
    runs = []
    for _ in range(n):
        args = [rng.choice((0, 0x40, 0xFC0, 0x400, 0x801, rng.randrange(0x10000))),
                rng.randrange(0x10000), rng.randrange(80), rng.randrange(80),
                rng.choice((13, 12, 9, rng.randrange(0x20))), rng.choice((0, 0x11))]
        table, (ox, oz), words = build(*args, grid)
        t = bytearray(table)
        t[COPIED:] = bytes(CELLS - COPIED)        # never written: the port's 0
        seen = []
        for _ in range(16):
            x = ((args[2] + rng.randrange(-15, 16)) << 11) + rng.randrange(2048)
            z = ((args[3] + rng.randrange(-15, 16)) << 11) + rng.randrange(2048)
            if rng.random() < 0.25:
                b0 = rng.choice((2, 2, 0, 1, rng.randrange(256)))
                f3 = rng.choice((0, 0, 2, 0xA, 8, rng.randrange(256)))
                nn = rng.choice((1, 2, 3, rng.randrange(8)))
                seen.append(["o", x, z, b0, f3, nn,
                             int(object_seen(t, ox, oz, x, z, b0, f3, nn))])
            elif rng.random() < 0.6:
                fl = rng.choice((2, 2, 1, 0, 0x10, rng.randrange(256)))
                flags = rng.choice((0, 0, SEEN_AROUND, SEEN_ANY, SEEN_AROUND | SEEN_ANY))
                seen.append(["c", x, z, fl, flags,
                             int(creature_seen(t, ox, oz, x, z, fl, flags))])
            else:
                mode, mask = rng.randrange(16), rng.choice((2, 1, 0x10, 8, rng.randrange(256)))
                seen.append(["e", x, z, mode, mask, int(effect_seen(t, ox, oz, x, z, mode, mask))])
        runs.append({"args": args, "table": list(table[:COPIED]), "corner": [ox, oz],
                     "words": words, "seen": seen})
    path = os.path.join(out_dir, "viewcheck.json")
    with open(path, "w") as f:
        json.dump({"_note": "tools/view.py build, which the game's own view_table_build "
                            "holds (check), on level %d's grid as the port reads it" % lv,
                   "level": lv, "runs": runs}, f, separators=(",", ":"))
    return path


def main():
    a = sys.argv[1:]
    if a and a[0] == "--check":
        ok = check(verbose="-v" in a)
        sys.exit(0 if edges_check() and ok else 1)
    if a and a[0] == "--walk":
        ok = walk_check()
        ok = object_check() and ok
        ok = backdrop_check() and ok
        sys.exit(0 if ok else 1)
    if a and a[0] == "--export":
        print(export(a[1] if len(a) > 1 else os.path.join(os.path.dirname(
            os.path.abspath(__file__)), "..", "out", "godot")))
        return
    print(__doc__.strip().splitlines()[0])


if __name__ == "__main__":
    main()
