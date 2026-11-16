#!/usr/bin/env python3
"""Which cells the game sees: view_table_build and the two passes that shade it.

    python3 tools/view.py --check    the model against the game's own
                                     view_table_build, every level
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


def port_grid(lv):
    """The grid's byte +5 as the port reads it (godot/view.gd _upper): by the
    flat cell index 80 * row + col, which is the game's address arithmetic
    inside the grid, and 0 outside it, where the game reads other RAM."""
    import collision
    lvl = collision.Level(lv)
    upper = bytes(lvl.cell(i % 80, i // 80)[5] for i in range(6400))

    def byte(a):
        i = (a - LEVEL_GRID - 5) // 10
        return upper[i] if 0 <= i < 6400 else 0
    return byte


def export(out_dir, n=160, seed=0x5EF, lv=0):
    """viewcheck.json for godot/selftest.gd: the build on level 0's grid as
    the port reads it, at random pitch, yaw, eye, zone and state."""
    import json
    rng = random.Random(seed)
    grid = port_grid(lv)
    runs = []
    for _ in range(n):
        args = [rng.choice((0, 0x40, 0xFC0, 0x400, 0x801, rng.randrange(0x10000))),
                rng.randrange(0x10000), rng.randrange(80), rng.randrange(80),
                rng.choice((13, 12, 9, rng.randrange(0x20))), rng.choice((0, 0x11))]
        table, (ox, oz), words = build(*args, grid)
        runs.append({"args": args, "table": list(table[:COPIED]), "corner": [ox, oz],
                     "words": words})
    path = os.path.join(out_dir, "viewcheck.json")
    with open(path, "w") as f:
        json.dump({"_note": "tools/view.py build, which the game's own view_table_build "
                            "holds (check), on level %d's grid as the port reads it" % lv,
                   "level": lv, "runs": runs}, f, separators=(",", ":"))
    return path


def main():
    a = sys.argv[1:]
    if a and a[0] == "--check":
        sys.exit(0 if check(verbose="-v" in a) else 1)
    if a and a[0] == "--export":
        print(export(a[1] if len(a) > 1 else os.path.join(os.path.dirname(
            os.path.abspath(__file__)), "..", "out", "godot")))
        return
    print(__doc__.strip().splitlines()[0])


if __name__ == "__main__":
    main()
