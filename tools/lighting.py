#!/usr/bin/env python3
"""The 64 lighting records at `tile_look`, built off the disc as the game does.

    python3 tools/lighting.py --check    against out/tile_look.bin and every snapshot
    python3 tools/lighting.py --light    model_light against the game's own
                                         draw_model_plain and draw_held_item,
                                         every snapshot
    python3 tools/lighting.py --objects  object_light against the game's own
                                         render_walk object loop, every level
    python3 tools/lighting.py --faces    a model's corners, --tiles a tile's and
                                         --sky the sky's, their colours against
                                         the game's own drawing

`tile_look` (`0x801aeefc`) is 64 records of 108 bytes, one per lighting class
-- `cell[+9] & 0x3f` picks one -- and the port bakes its vertex colours from
it. It is zero in GAME.EXE, so the port read it out of a RAM snapshot,
`out/tile_look.bin`. Two routines fill it, and both are short:

**`light_table_reset`** (`0x800341e8`), the first call of every frame, copies
64 sources of 48 bytes from `light_table_source` (`0x80081c8c`):

    record[0x00:0x14] = source[0x00:0x14]    the light direction matrix
    record[0x50:0x6c] = source[0x14:0x30]    the colour matrix, the background
                                             colour and two arguments

leaving `record[0x14:0x50]` alone, and sets the flag at `0x801aeef8`. Its
earlier description, "twice per entry, the near and far copies", read the two
halves of one copy as two copies.

**`light_table_step`** (`0x80034300`), when that flag is set, calls
`light_matrix_turn` (`0x80016290`) three times per record, writing the
direction matrix turned a quarter, a half and three quarters about Y into
`+0x14`, `+0x28` and `+0x3c` -- the orientations `draw_tile` picks by
`cell[+7] & 3`. Each row `(a, b, c)` becomes `(-c, b, a)`, `(-a, b, -c)` and
`(c, b, -a)`. It was described as "the interpolation that moves torchlight";
it is a rotation, run whenever the table is reset.

The sources: `init_level_state` copies `FDAT.T` entry 97 block 5, 2304 bytes,
over the first 48, and the last 16 are GAME.EXE's own data behind it. Nothing
here depends on the level, and the check says so: **6912 of 6912 bytes** on
level 0's snapshots and on level 4's.
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fdat                                                           # noqa: E402
from tarc import TArc                                                 # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SOURCE = 0x80081C8C              # light_table_source
TILE_LOOK = 0x801AEEFC
RECORDS, SRC, REC = 64, 48, 108
BLOCK = 5                        # of FDAT.T entry 97


def _s16(v):
    return ((v + 0x8000) & 0xFFFF) - 0x8000


def turn(m, r):
    """`light_matrix_turn`: nine halfwords turned r quarter turns about Y."""
    v = struct.unpack_from("<9h", m, 0)
    out = []
    for row in range(3):
        a, b, c = v[3 * row:3 * row + 3]
        out += {1: (-c, b, a), 2: (-a, b, -c), 3: (c, b, -a)}[r]
    return struct.pack("<9h", *(_s16(x) for x in out))


def source():
    """The 64 sources: entry 97 block 5, then GAME.EXE's own 16."""
    import mips
    raw = TArc(fdat.FDAT).raw(97)
    o, n = fdat.chain(raw)[BLOCK]
    rest = mips.load("game").bytes(SOURCE + n, RECORDS * SRC - n)
    return raw[o:o + n] + rest


def table():
    """The 6912 bytes `tile_look` holds after a reset and a step."""
    src = source()
    out = bytearray()
    for i in range(RECORDS):
        s = src[SRC * i:SRC * (i + 1)]
        rec = bytearray(REC)
        rec[0x00:0x14] = s[0x00:0x14]
        for r in (1, 2, 3):
            rec[0x14 * r:0x14 * r + 18] = turn(s, r)
        rec[0x50:0x6C] = s[0x14:0x30]
        out += rec
    return bytes(out)


def check():
    import glob
    mine = table()
    path = os.path.join(ROOT, "out", "tile_look.bin")
    if os.path.exists(path):
        old = open(path, "rb").read()
        print(f"out/tile_look.bin: {sum(a == b for a, b in zip(mine, old))} of "
              f"{len(old)} bytes")
    agree = total = 0
    for ram in sorted(glob.glob(os.path.join(ROOT, "out", "snap", "*.ram"))):
        r = open(ram, "rb").read()
        if r[0x191A5C + 6] == 0:          # no level ever loaded
            continue
        base = TILE_LOOK & 0x1FFFFF
        t = r[base:base + RECORDS * REC]
        same = sum(a == b for a, b in zip(mine, t))
        agree, total = agree + same, total + len(t)
        print(f"{os.path.basename(ram)}  level {r[0x18FAD9]}: {same} of {len(t)} bytes")
    print(f"over every snapshot: {agree} of {total} bytes")


# --- the light a model is drawn with ---------------------------------------

DRAW_PLAIN = 0x8003E34C
LIGHT_SET = 0x8003EC78           # draw_model_plain past its last light register
FOG_RANGE_SET = 0x80035358
MATRIX_FROM_ANGLES = 0x800166F4
LEVEL_GRID = 0x801D4464
VIEW_MATRIX = 0x801AEB4C
NONE = 0xFF


def cell_class(grid, x, z, floor):
    """draw_model_plain's class for a model at (x, z) (0x8003e584): the cell's
    byte +4 on floor 1 -- the first layer -- else +9, & 0x3f."""
    o = 800 * (z >> 11) + 10 * (x >> 11)
    return grid[o + (4 if floor == 1 else 9)] & 0x3F


def _hw(look, cls, off, n):
    return list(struct.unpack_from(f"<{n}h", look, REC * cls + off))


def _madd(a, b, t):
    """fixed_madd (0x80017158): a + ((b - a) * t >> 12)."""
    return a + (((b - a) * t) >> 12)


def blend(a, b, t):
    """sub_800171b0: nine halfwords, each a + ((b - a) * t >> 12), as halfwords."""
    return [_s16(x + (((_s16(y) - _s16(x)) * t) >> 12)) for x, y in zip(a, b)]


def model_light(look, cls, tint, fade, rot):
    """The light draw_model_plain draws a model with (0x8003e690..0x8003ec74),
    its class `cls` (cell_class) and the second class `tint` (0xff none) taken
    `fade` / 4096 of the way: the colour matrix blended unless the second's
    +0x50 is -1; the second's light matrix, unless its +0 is -1, else the
    first's -- turned by the model's own (`rot`, matrix_from_angles); the
    near and far blended unless either of the second's is 0xffff; the
    background blended unless its +0x64 is 0xff. (light matrix, colour
    matrix, background *16, (near, far)), each matrix nine halfwords."""
    t = _s16(fade)
    lcm = _hw(look, cls, 0x50, 9)
    llm = _hw(look, cls, 0, 9)
    near, far = struct.unpack_from("<2H", look, REC * cls + 0x68)
    bk = list(look[REC * cls + 0x64:REC * cls + 0x67])
    if tint != NONE:
        if _hw(look, tint, 0x50, 1)[0] != -1:
            lcm = blend(lcm, _hw(look, tint, 0x50, 9), t)
        if _hw(look, tint, 0, 1)[0] != -1:
            llm = _hw(look, tint, 0, 9)
        n2, f2 = struct.unpack_from("<2H", look, REC * tint + 0x68)
        if n2 != 0xFFFF and f2 != 0xFFFF:
            near, far = _madd(near, n2, t), _madd(far, f2, t)
        b2 = look[REC * tint + 0x64:REC * tint + 0x67]
        if b2[0] != 0xFF:
            bk = [_madd(a, b, t) for a, b in zip(bk, b2)]
    lm = [0] * 9
    for c in range(3):
        for r in range(3):
            v = sum(llm[3 * r + k] * rot[3 * k + c] for k in range(3)) >> 12
            lm[3 * r + c] = max(-0x8000, min(0x7FFF, v))
    return lm, lcm, [(b << 4) & 0xFFFFFFFF for b in bk], (near & 0xFFFF, far & 0xFFFF)


WALKERS = {0x800366A8: "near", 0x80037BEC: "semi", 0x80035CA4: "plain"}
FORK = 0x8003EEC4                # where the flags in $s6 choose the walker
CURRENT_DRAW_SLOT = 0x80199170


def walker(flags, full=False):
    """Which of its three primitive walkers draw_model_plain hands a model
    to by the draw flags (+0x13 of a creature, +2 of an object): bit 0x40
    the near one (model_prims_flag40) -- unless the primitive buffer has
    come within 0x7800 of its end (`full`, 0x8003e440), which clears it --
    else bit 4 model_prims_semi, every primitive semi-transparent at the
    GPU's rate flags & 3, else model_prims. ("near" | "plain", None) or
    ("semi", rate)."""
    if flags & 0x40 and not full:
        return ("near", None)
    if flags & 4:
        return ("semi", flags & 3)
    return ("plain", None)


def _gte_matrix(cpu, first):
    """Nine halfwords out of five GTE control registers from `first`."""
    out = []
    for i in range(5):
        w = cpu.gc[first + i] & 0xFFFFFFFF
        out += [_s16(w & 0xFFFF), _s16(w >> 16)]
    return out[:9]


def light_check(out=sys.stdout, per=40, seed=0x6C):
    """model_light against the game's own draw_model_plain, run by
    tools/mipsrun.py over every snapshot to the instruction after its last
    light register: a model's floor, place, angles, second class and how far
    at random, the grid and tile_look the snapshot's -- the light matrix, the
    colour matrix and the background in the GTE, and the near and far
    fog_range_set is handed."""
    import random
    import memcard
    import mipsrun
    rng = random.Random(seed)
    ok = n = 0
    first = None
    tally = {"tinted": 0, "plain": 0}
    for path in memcard._snapshots():
        ram0 = open(path, "rb").read()
        if ram0[0x191A5C + 6] == 0:
            continue
        look = ram0[TILE_LOOK & 0x1FFFFF:(TILE_LOOK & 0x1FFFFF) + RECORDS * REC]
        grid = ram0[LEVEL_GRID & 0x1FFFFF:(LEVEL_GRID & 0x1FFFFF) + 64000]
        for _ in range(per):
            cpu = mipsrun.CPU(ram0)
            S = 0x801FF000
            x, z = rng.randrange(0, 80 << 11), rng.randrange(0, 80 << 11)
            floor = rng.choice((2, 2, 1, 0))
            angles = [rng.choice((0, rng.randrange(0x1000), rng.randrange(0x10000))) for _ in range(3)]
            tint = rng.choice((NONE, NONE, 0x3B, 0x32, 0x37, 0x36, rng.randrange(64)))
            fade = rng.choice((0, 0x1000, 0x800, rng.randrange(0x10000)))
            for i, v in enumerate((x, -rng.randrange(0x1000), z)):
                cpu.wr(S + 4 * i, 4, v & 0xFFFFFFFF)
            for i, v in enumerate(angles):
                cpu.wr(S + 0x10 + 2 * i, 2, v)
            for i in range(3):
                cpu.wr(S + 0x20 + 2 * i, 2, 0x1000)       # the scale
            fogs = []

            def fog(c):
                fogs.append((c.r[4] & 0xFFFF, c.r[5] & 0xFFFF))
                return 0
            cpu.hooks[FOG_RANGE_SET] = fog

            sp = mipsrun.STACK - 0x400
            stack = [S + 0x20, 0, VIEW_MATRIX, 0x80, 0, tint, fade & 0xFFFF,
                     rng.choice((0, 5, 7, 4, 6, 0x40, 0x44, 0x85, 3, rng.randrange(256))), 0]
            for i, v in enumerate(stack):
                cpu.wr(sp + 0x10 + 4 * i, 4, v & 0xFFFFFFFF)
            cpu.r[29] = sp
            cpu.r[4], cpu.r[5], cpu.r[6], cpu.r[7] = floor, 0x80, S, S + 0x10
            cpu.r[31] = mipsrun.RETURN
            flags = stack[7]
            cpu.pc = DRAW_PLAIN
            steps = 0
            while cpu.pc != LIGHT_SET:
                cpu.step()
                steps += 1
                if steps > 20000:
                    raise RuntimeError("draw_model_plain ran away")
            regs = (_gte_matrix(cpu, 8), _gte_matrix(cpu, 16),
                    [cpu.gc[13 + i] & 0xFFFFFFFF for i in range(3)])
            while cpu.pc != FORK and cpu.pc != mipsrun.RETURN and steps < 2_000_000:
                cpu.step()
                steps += 1
            walked = [walker(cpu.r[22] & 0xFF)] if cpu.pc == FORK else []
            slot = struct.unpack_from("<I", ram0, CURRENT_DRAW_SLOT & 0x1FFFFF)[0] & 0x1FFFFF
            end, at = struct.unpack_from("<II", ram0, slot + 4)
            full = ((end - 0x7800) & 0xFFFFFFFF) < at
            m = mipsrun.CPU(ram0)
            for i, v in enumerate(angles):
                m.wr(S + 0x10 + 2 * i, 2, v)
            m.call(MATRIX_FROM_ANGLES, S + 0x10, S + 0x40)
            rot = [_s16(m.rd(S + 0x40 + 2 * i, 2)) for i in range(9)]
            want = model_light(look, cell_class(grid, x, z, floor), tint, fade, rot)
            got = regs + (fogs[-1] if fogs else None,)
            same = (list(got[:3]) == list(want[:3]) and got[3] == want[3]
                    and walked[:1] == [walker(flags, full)])
            tally[walker(flags, full)[0]] = tally.get(walker(flags, full)[0], 0) + 1
            n += 1
            ok += same
            tally["tinted" if tint != NONE else "plain"] += 1
            if not same and first is None:
                first = (f"{os.path.basename(path)} cls {cell_class(grid, x, z, floor)} tint "
                         f"{tint:#x} fade {fade:#x} flags {flags:#x}: game {got} {walked[:1]}, "
                         f"model {want} {walker(flags, full)}")
    print(f"  the light a model is drawn with, against the game's own draw_model_plain over "
          f"every snapshot: {ok} of {n} runs -- the light and colour matrices and the "
          f"background in the GTE, the fog's near and far, and the walker it is drawn by "
          f"with its rate; {tally['tinted']} with a second class; "
          f"{tally.get('semi', 0)} semi-transparent, {tally.get('near', 0)} near", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


MODEL_TABLE, VIEW_POSE_SET, OT_POINTER = 0x801A92B0, 0x800357E8, 0x801A9174
TMD_INDICES = 0x8003591C         # the walk over a file's primitives as it is loaded


def faces_check(out=sys.stdout, models=None, seed=0x6F, turns=2):
    """The colour of every corner of a model's faces: draw_model_plain, the
    game's own with its walker, over models of the disc in still poses,
    turned at random before the eye -- each packet it files against the
    triangles tools/level3d.py emit_object makes of the model, coloured by
    the light left in the GTE and each corner's own normal. The fog is out of
    it (tools/routines.py and FORMATS.md, "The depth cue"). The near walker,
    model_prims_flag40, has each face cut in four by the library: the plain
    one's corners on the screen have to be among its pieces', places, texels and colours."""
    import collections
    import random
    import anim
    import gpuframe
    import level3d
    import mipsrun
    import tmd
    rng = random.Random(seed)
    ram0 = open(os.path.join(ROOT, "out", "snap", "a1.ram"), "rb").read()
    models = models or list(range(3, 420, 3)) + list(range(556, 1420, 11))
    S, HEAP = 0x801FF000, 0x80100000                      # the packets are built from 0x80130000
    n = ok = seen = smooth = near = found = 0
    first = None
    def drawn(raw, m, at, angles, tint, flags):
        """The machine after draw_model_plain drew the model: by model_prims, or with flags 0x40 by the near walker."""
        cpu = mipsrun.menu_cpu(ram0)
        mipsrun.geom(cpu)
        cpu.call(0x80035630)                  # frame_begin_3d
        cpu.ram[HEAP & 0x1FFFFF:(HEAP & 0x1FFFFF) + len(raw)] = raw
        cpu.wr(MODEL_TABLE + 4 * (0x80 + m), 4, HEAP)
        cpu.call(TMD_INDICES, HEAP + struct.unpack_from("<I", raw, 8)[0])      # plain indices to byte offsets
        cpu.call(FOG_RANGE_SET, 18000, 22000)
        cpu.hooks[FOG_RANGE_SET] = lambda c: 0
        for i, v in enumerate((0, 0, 0, 0)):
            cpu.wr(S + 4 * i, 4, v)
        for i in range(3):
            cpu.wr(S + 0x10 + 2 * i, 2, 0)
        cpu.call(VIEW_POSE_SET, S, S + 0x10)
        for i, v in enumerate(at):
            cpu.wr(S + 4 * i, 4, v & 0xFFFFFFFF)
        for i in range(3):
            cpu.wr(S + 0x10 + 2 * i, 2, angles[i])
            cpu.wr(S + 0x20 + 2 * i, 2, 0x1000)
        sp = mipsrun.STACK - 0x400
        for i, v in enumerate((S + 0x20, 0, VIEW_MATRIX, 0x80, 0, tint, 0x800, flags, 0)):
            cpu.wr(sp + 0x10 + 4 * i, 4, v)
        cpu.wr(0x1F800008, 4, cpu.rd(OT_POINTER, 4))      # render_walk's, where the walkers file
        cpu.r[29], cpu.r[31], cpu.pc = sp, mipsrun.RETURN, DRAW_PLAIN
        cpu.r[4], cpu.r[5], cpu.r[6], cpu.r[7] = 2, 0x80 + m, S, S + 0x10
        cpu.until(frozenset((mipsrun.RETURN,)), 20_000_000)
        return cpu

    def corners(cpu):
        """[(texture page, palette, its corners -- place, texel, colour)] of the packets filed."""
        for _d, p in gpuframe.frame(cpu.ram, cpu.ram[mipsrun.DRAW_BUFFER & 0x1FFFFF]):
            if p["kind"] != "sprite" and "uvs" in p:
                words = p.get("rgbs") or [p["rgb"]]
                words = words if len(words) == len(p["uvs"]) else words[:1] * len(p["uvs"])
                yield (p["tpage"] & 0x1F, p["clut"],
                       [(xy, tuple(uv), (w & 255, w >> 8 & 255, w >> 16 & 255)) for xy, uv, w in zip(p["pts"], p["uvs"], words)])

    for m in models:
        try:
            raw = anim.load(m).raw
            objs = (tmd.load("MO", m) if m < tmd.MO_COUNT else tmd.load("MOF", m - tmd.MO_COUNT))[1]
        except (ValueError, IndexError, struct.error):
            continue
        if max((max(map(abs, v)) for v in objs[0].verts), default=0) > 8000 or len(raw) > 0x30000:
            continue                              # reaches into the fog, or into the packets
        for turn in range(turns):
            pose = ([rng.randrange(-0x200, 0x200), rng.randrange(-0x200, 0x600), rng.randrange(0x1000, 0x2000)],
                    [rng.randrange(0x1000) for _ in range(3)], rng.choice((NONE, NONE, rng.randrange(64))))
            cpu = drawn(raw, m, *pose, 0)
            llm, lcm = _gte_matrix(cpu, 8), _gte_matrix(cpu, 16)
            bk = [cpu.gc[13 + i] & 0xFFFFFFFF for i in range(3)]

            def colour(v, llm=llm, lcm=lcm, bk=bk):
                ir = [max(0, min(0x7FFF, sum(llm[3 * r + k] * v[k] for k in range(3)) >> 12)) for r in range(3)]
                lit = [max(0, min(0x7FFF, (bk[r] * 4096 + sum(lcm[3 * r + k] * ir[k] for k in range(3))) >> 12)) for r in range(3)]
                return tuple(min(255, (0x800 * c >> 12) >> 4) for c in lit)
            groups = {}
            level3d.emit_object(objs[:1], lambda v: v, colour, groups)
            have = collections.defaultdict(set)
            for (page, clut, _semi), bag in groups.items():
                for t in range(0, len(bag[0]), 3):
                    uv = tuple((round(u * 256), round(v * 256)) for u, v in bag[2][t:t + 3])
                    have[page & 0x1F, clut, uv].add(tuple(c[:3] for c in bag[3][t:t + 3]))
            plain = list(corners(cpu))
            for page, clut, cs in plain:
                for tri in level3d.FRONT[:1 + (len(cs) == 4)]:
                    n += 1
                    want = have.get((page, clut, tuple(cs[i][1] for i in tri)), set())
                    got = tuple(cs[i][2] for i in tri)
                    smooth += len(set(got)) > 1
                    ok += got in want
                    if got not in want and first is None:
                        first = f"model {m}: the game {got}, the port {sorted(want)[:3]}"
            if turn == 0:
                pieces = {(page, clut, c) for page, clut, cs in corners(drawn(raw, m, *pose, 0x40)) for c in cs}
                for page, clut, cs in plain:
                    if any(not (0 <= x < 320 and 0 <= y < 240) for (x, y), _uv, _rgb in cs):
                        continue                  # the library leaves out the pieces off the screen
                    near += len(cs)
                    found += sum((page, clut, c) in pieces for c in cs)
        seen += 1
    print(f"  the colour of every corner a model is drawn with, against the game's own walker over "
          f"{seen} models of the disc: {ok} of {n} triangles, {smooth} of them of more than one colour; "
          f"and the near walker's pieces have {found} of {near} corners of the plain one's faces", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return n > 0 and ok == n and found == near


DRAW_AT_EYE = 0x800400AC
SIDE_OT = 0x801A91B8             # the word that names the small ordering table of the frame in hand
SKY_BASE = 0xDD                  # render_walk hands draw_model_at_eye type - 0xdd


def sky_check(out=sys.stdout, seed=0x51, turns=12):
    """The colour of every corner of the sky: draw_model_at_eye with its own
    walker (0x80039428) over the dome of every level that has one, as
    render_walk hands it, the eye turned at random -- each packet against the
    triangles tools/level3d.py build_sky_gltf bakes, lit by the class at the
    record's +0x3b, and every other time by a class at random: the disc's own
    lights the dome evenly, one colour all over."""
    import collections
    import random
    import gpuframe
    import level3d
    import mipsrun
    import modelbank
    import objload
    rng = random.Random(seed)
    ram0 = open(os.path.join(ROOT, "out", "snap", "a1.ram"), "rb").read()
    S = 0x801FF000
    look = table()
    n = ok = 0
    levels, colours = [], set()
    first = None
    for lv in range(28):
        o = next((r for r in objload.Load(lv).recs.values() if r["cls"] == level3d.SKY_CLASS), None)
        if o is None:
            continue
        levels.append(lv)
        index, tail = o["type"] - SKY_BASE, o["tail"]
        for turn in range(turns):
            cls = tail[3] & 0x7F if turn % 2 == 0 else rng.randrange(64)
            groups = {}
            light = level3d.light_class(look, cls, 0)
            level3d.emit_object(modelbank.load(index)[1], lambda v: v, lambda raw, light=light: level3d.shade(raw, *light), groups)
            have = collections.defaultdict(set)
            for (page, clut, _semi), bag in groups.items():
                for t in range(0, len(bag[0]), 3):
                    uv = tuple((round(u * 256), round(v * 256)) for u, v in bag[2][t:t + 3])
                    have[page & 0x1F, clut, uv].add(tuple(tuple(min(255, int(4 * x * x * 0x80 + 1e-6)) for x in c[:3])
                                                          for c in bag[3][t:t + 3]))
            cpu = mipsrun.menu_cpu(ram0)
            mipsrun.geom(cpu)
            cpu.call(0x80035630)                  # frame_begin_3d
            cpu.ram[TILE_LOOK & 0x1FFFFF:(TILE_LOOK & 0x1FFFFF) + len(look)] = look
            for i in range(4):
                cpu.wr(S + 4 * i, 4, 0)
            for i, v in enumerate((rng.randrange(-0x300, 0x300), rng.randrange(0x1000), 0)):
                cpu.wr(S + 0x10 + 2 * i, 2, v)
            cpu.call(VIEW_POSE_SET, S, S + 0x10)
            for i, v in enumerate(o["angles"]):
                cpu.wr(S + 0x20 + 2 * i, 2, v)
                cpu.wr(S + 0x28 + 2 * i, 2, 0x1000)
            sp = mipsrun.STACK - 0x400
            for i, v in enumerate((0, tail[4], cls, 0x1FFF - tail[2])):
                cpu.wr(sp + 0x10 + 4 * i, 4, v)
            side = cpu.rd(SIDE_OT, 4)
            cpu.wr(0x1F80000C, 4, side)            # render_walk's: the eight entries the farthest are filed in
            cpu.r[29], cpu.r[31], cpu.pc = sp, mipsrun.RETURN, DRAW_AT_EYE
            cpu.r[4], cpu.r[5], cpu.r[6], cpu.r[7] = index, S + 0x20, S + 0x28, 0
            cpu.until(frozenset((mipsrun.RETURN,)), 20_000_000)
            for p in (p for _d, _a, words in gpuframe.walk(cpu.ram, side, 8) for p in gpuframe.decode(words)):
                words = p.get("rgbs") or [p["rgb"]]
                words = words if len(words) == len(p["uvs"]) else words[:1] * len(p["uvs"])
                cs = [(w & 255, w >> 8 & 255, w >> 16 & 255) for w in words]
                for tri in level3d.FRONT[:1 + (len(p["uvs"]) == 4)]:
                    n += 1
                    k = p["tpage"] & 0x1F, p["clut"], tuple(tuple(p["uvs"][i]) for i in tri)
                    got = tuple(cs[i] for i in tri)
                    ok += got in have.get(k, ())
                    colours |= set(got)
                    if got not in have.get(k, ()) and first is None:
                        first = f"level {lv}: the game {got}, the port {sorted(have.get(k, ()))[:3]}"
    print(f"  the sky's corners, against the game's own draw_model_at_eye over the domes of {len(levels)} levels: "
          f"{ok} of {n} triangles, {len(colours)} colours", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return n > 0 and ok == n


DRAW_TILE, DRAW_SLOT, FOG_KEPT = 0x8003BB04, 0x80199170, 0x801AEC7C


def tiles_check(out=sys.stdout, seed=0x71, per=2, tiles=8):
    """The colour of every corner of a tile, the fog in it: draw_tile with its
    own two walkers over the tiles of every level, a class of those the
    levels' cells name, a turn and a place before the eye at random -- each
    packet against the face tools/level3d.py lights by its normal and
    godot/scroll.gd's shader fogs corner by corner.
    tile_prims (the view's byte without 4) does the same; draw_tmd_object, for
    the tiles beside the eye, takes the corners' mean, which is worked out here
    so, as the shader does it for them, and how far a corner's own is from it is told. (Past eight times the
    fog's depth from its near the game's cue runs over its halfword and the face
    comes back lit: class 63 at 24 320, and no cell has it.)"""
    import collections
    import random
    import gpuframe
    import level3d
    import mipsrun
    import tmd
    rng = random.Random(seed)
    ram0 = open(os.path.join(ROOT, "out", "snap", "a1.ram"), "rb").read()
    look = table()
    S, HEAP = 0x801FF000, 0x80150000                      # past both of the frame's packet buffers
    placed = (0, 2, 3, 4, 5, 6, 41, 42, 43, 44, 47)       # the classes the levels' cells name
    n, ok, fogged, apart, first = [0, 0], [0, 0], [0, 0], 0, None

    def cued(c, t):
        return max(0.0, min(255.0, c + t * (5 - c)))

    for lv in range(28):
        data = tmd.TArc(tmd.ARCHIVES["RTMD"]).raw(lv)
        data = data[tmd.find_tmd(data):]
        objs = tmd.load("RTMD", lv)[1]
        some = [i for i, o in enumerate(objs[:0xF0]) if o.prims]
        cpu = mipsrun.menu_cpu(ram0)
        mipsrun.geom(cpu)
        cpu.ram[HEAP & 0x1FFFFF:(HEAP & 0x1FFFFF) + min(len(data), 0x30000)] = data[:0x30000]
        cpu.ram[TILE_LOOK & 0x1FFFFF:(TILE_LOOK & 0x1FFFFF) + len(look)] = look
        cpu.wr(0x8018FAD4, 2, 0)                  # no level change under way
        for sid in rng.sample(some, min(len(some), tiles)):
            for k in range(per):
                cpu.call(0x80035630)              # frame_begin_3d
                slot = cpu.rd(DRAW_SLOT, 4)       # and what draw_terrain lays out for its walkers
                for a, v in ((8, cpu.rd(OT_POINTER, 4) + 0x3C0), (0x10, HEAP), (0x14, cpu.rd(slot + 8, 4)),
                             (0x18, cpu.rd(slot + 4, 4)), (0x44, 0x801AAC54), (0x54, 0x808080)):
                    cpu.wr(0x1F800000 + a, 4, v)
                cpu.wr(0x1F800066, 2, 0x64)
                near = k & 1
                cls, turn = rng.choice(placed), rng.randrange(4)
                for i in range(4):
                    cpu.wr(S + 4 * i, 4, 0)
                for i, v in enumerate((rng.randrange(-0x200, 0x200), rng.randrange(0x1000), 0)):
                    cpu.wr(S + 0x10 + 2 * i, 2, v)
                cpu.call(VIEW_POSE_SET, S, S + 0x10)
                # a place in view, turned back from the eye's space
                m = [(cpu.rd(VIEW_MATRIX + 2 * i, 2) ^ 0x8000) - 0x8000 for i in range(9)]
                z = rng.randrange(3000, 7500) if near else rng.randrange(6000, 26000)
                e = (rng.randrange(-z // 3, z // 3), rng.randrange(-z // 4, z // 4), z)
                at = [sum(m[3 * r + c] * e[r] for r in range(3)) >> 12 for c in range(3)]
                for i, v in enumerate((sid, 0, turn, 0, cls)):
                    cpu.wr(S + 0x20 + i, 1, v)
                for i, v in enumerate(at):
                    cpu.wr(S + 0x30 + 2 * i, 2, v)
                cpu.call(DRAW_TILE, S + 0x20, S + 0x30, 0x1E if near else 0x1A)
                rot, tr = _gte_matrix(cpu, 0), [cpu.gc[5 + i] for i in range(3)]
                lo, hi = cpu.rd(FOG_KEPT, 4), cpu.rd(FOG_KEPT + 4, 4)
                tz = tr[2] - (1 << 32) if tr[2] >> 31 else tr[2]
                o, light = objs[sid], level3d.light_class(look, cls, turn)
                sz = [((tz << 12) + sum(rot[6 + i] * v[i] for i in range(3))) >> 12 for v in o.verts]
                t = [0.0 if lo >= 0x7D00 else max(0.0, min(0x1F0F / 4096.0, (max(0, z) - lo) / (hi - lo))) for z in sz]
                have = collections.defaultdict(list)
                for pr in o.prims:
                    c = level3d.shade(o.normals[pr.norms[0]], *light)
                    c = [min(255, int(4 * x * x * 0x80 + 1e-6)) for x in c[:3]]
                    mean = sum(t[i] for i in pr.verts) / len(pr.verts)
                    have[pr.tpage & 0x1F, pr.clut, tuple(map(tuple, pr.uvs))].append(
                        ([[cued(x, mean if near else t[i]) for x in c] for i in pr.verts], [[cued(x, t[i]) for x in c] for i in pr.verts]))
                if near:
                    apart = max([apart] + [abs(a - b) for ws in have.values() for x, own in ws for g, w in zip(x, own) for a, b in zip(g, w)])
                for _d, p in gpuframe.frame(cpu.ram, cpu.ram[mipsrun.DRAW_BUFFER & 0x1FFFFF]):
                    if p["kind"] == "sprite" or "uvs" not in p:
                        continue
                    words = p.get("rgbs") or [p["rgb"]]
                    words = words if len(words) == len(p["uvs"]) else words[:1] * len(p["uvs"])
                    cs = [(w & 255, w >> 8 & 255, w >> 16 & 255) for w in words]
                    n[near] += 1
                    page, uvs = (p["tpage"] & 0x1F, p["clut"]), tuple(map(tuple, p["uvs"]))
                    want = have.get(page + (uvs,), [])
                    if near:                      # a face or a piece of it: one colour, its texels inside the face's
                        want = [(x[:1] * len(uvs), own) for q, ws in have.items() if q[:2] == page and all(
                            min(u[a] for u in q[2]) <= g[a] <= max(u[a] for u in q[2]) for g in uvs for a in (0, 1)) for x, own in ws]
                    off = min((max(abs(a - b) for g, w in zip(cs, x) for a, b in zip(g, w)) for x, _own in want), default=999)
                    ok[near] += off <= 2
                    fogged[near] += any(x > 0 for x in t)
                    if off > 2 and first is None:
                        first = f"level {lv}, tile {sid}, class {cls}, near {near}: the game {cs}, the port {want[:1]}, fog {lo} {hi} {t[:4]}"
    print(f"  the tiles' corners, against the game's own draw_tile over 28 levels: tile_prims {ok[0]} of {n[0]} faces "
          f"({fogged[0]} of them in the fog), draw_tmd_object {ok[1]} of {n[1]} ({fogged[1]}), "
          f"where a corner by itself would be up to {apart:.0f} of 255 from the face's mean", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return all(n) and ok == n


DRAW_HELD = 0x8003DF50
HELD_LIGHT_SET = 0x8003E0A8      # draw_held_item past BBK, its last light register
SWING_CLOCK, PLAYER_POS, PLAYER_Z, PLAYER_LAYER = 0x801B25A4, 0x801B25F0, 0x801B25F8, 0x801B2644


def held_light_check(out=sys.stdout, per=40, seed=0x8D):
    """draw_held_item's light against the game's own, run by
    tools/mipsrun.py over every snapshot to the instruction after its last
    light register (0x8003e0a8): the player's place and layer (0 or 5) at
    random -- half of them on a cell whose two layers' classes differ -- the
    swing under way, the grid and tile_look the snapshot's. The model: the class of the player's cell at its layer -- the byte +4
    for layer 0, +9 for 5, cell_class's floor 1 and 2 -- and model_light
    with no second class and no turn: the light matrix as the class has it,
    the weapon being drawn in the eye's space."""
    import random
    import memcard
    import mipsrun
    rng = random.Random(seed)
    ok = n = 0
    first = None
    for path in memcard._snapshots():
        ram0 = open(path, "rb").read()
        if ram0[0x191A5C + 6] == 0:
            continue
        look = ram0[TILE_LOOK & 0x1FFFFF:(TILE_LOOK & 0x1FFFFF) + RECORDS * REC]
        grid = ram0[LEVEL_GRID & 0x1FFFFF:(LEVEL_GRID & 0x1FFFFF) + 64000]
        # the cells whose two layers have classes apart, where the layer tells
        apart = [(cx, cz) for cz in range(80) for cx in range(80)
                 if (grid[800 * cz + 10 * cx + 4] ^ grid[800 * cz + 10 * cx + 9]) & 0x3F]
        for _ in range(per):
            cpu = mipsrun.CPU(ram0)
            x, z = rng.randrange(0, 80 << 11), rng.randrange(0, 80 << 11)
            if apart and rng.random() < 0.5:
                cx, cz = rng.choice(apart)
                x, z = (cx << 11) + rng.randrange(0x800), (cz << 11) + rng.randrange(0x800)
            layer = rng.choice((0, 5, 5))
            cpu.wr(PLAYER_POS, 4, x)
            cpu.wr(PLAYER_Z, 4, z)
            cpu.wr(PLAYER_LAYER, 2, layer)
            cpu.wr(SWING_CLOCK, 2, rng.randrange(0x1000))
            fogs = []

            def fog(c):
                fogs.append((c.r[4] & 0xFFFF, c.r[5] & 0xFFFF))
                return 0
            cpu.hooks[FOG_RANGE_SET] = fog
            cpu.r[31] = mipsrun.RETURN
            cpu.pc = DRAW_HELD
            steps = 0
            while cpu.pc != HELD_LIGHT_SET:
                cpu.step()
                steps += 1
                if steps > 20000:
                    raise RuntimeError("draw_held_item ran away")
            got = (_gte_matrix(cpu, 8), _gte_matrix(cpu, 16),
                   [cpu.gc[13 + i] & 0xFFFFFFFF for i in range(3)], fogs[-1] if fogs else None)
            cls = cell_class(grid, x, z, 1 if layer == 0 else 2)
            want = model_light(look, cls, NONE, 0, [0x1000, 0, 0, 0, 0x1000, 0, 0, 0, 0x1000])
            same = list(got[:3]) == list(want[:3]) and got[3] == want[3]
            n += 1
            ok += same
            if not same and first is None:
                first = f"{os.path.basename(path)} layer {layer} cls {cls}: game {got}, model {want}"
    print(f"  the light a model is drawn with, against the game's own draw_held_item over every "
          f"snapshot: {ok} of {n} runs -- the class of the player's cell at its layer, the light "
          f"and colour matrices unturned and the background in the GTE, the fog's near and far",
          file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def matrix_from_angles(ax, ay, az):
    """matrix_from_angles (0x800166f4): Ry(ay) . Rx(ax) . Rz(az), each
    product >> 12 (tools/weapon.py's, as vec_rotate builds it)."""
    import movement
    import weapon
    m = weapon.mat_mul(movement.rot_matrix_x(ax), weapon.rot_z(az))
    return list(weapon.mat_mul(movement.rot_matrix_y(ay), m))


# --- the light an object is drawn with -------------------------------------

DRAW_LIT = 0x8003F304            # draw_model_lit
LIT_SET = 0x8003FC0C             # draw_model_lit past its last light register
IDENTITY = [0x1000, 0, 0, 0, 0x1000, 0, 0, 0, 0x1000]


def object_light(look, grid, b0, flags3, tint, fade, angles, x, z):
    """What render_walk's object loop (0x80041360..0x800414a4) draws an
    object with, and by which routine: its record's +0 the floor, its place
    (+0x14, +0x1c), its angles +0x24, +0x26 + 0x800 and +0x28, its second
    class +5 and how far +0x10 (a signed halfword). A type whose +3 has 0x40
    -- the trees -- goes to draw_model_plain with its angles zeroed, so with
    no turn; one with 8 to draw_model_lit, whose first class is always record
    0 (0x8003f458, 0x8003f600: tile_look itself, never the cell's); any other to
    draw_model_plain, by its cell's class (cell_class). ("plain" | "lit",
    model_light's answer)."""
    return object_light_cls(look, cell_class(grid, x, z, b0), flags3, tint, fade, angles)


def object_light_cls(look, cls, flags3, tint, fade, angles):
    """object_light past the cell: `cls` its cell's class (cell_class)."""
    if flags3 & 0x40:
        return "plain", model_light(look, cls, tint, fade, IDENTITY)
    rot = matrix_from_angles(angles[0] & 0xFFFF, (angles[1] + 0x800) & 0xFFFF, angles[2] & 0xFFFF)
    if flags3 & 8:
        return "lit", model_light(look, 0, tint, fade, rot)
    return "plain", model_light(look, cls, tint, fade, rot)


def object_light_of(look, grid, rec):
    """object_light for an object record as RAM holds it (0x44 bytes)."""
    x, _y, z = struct.unpack_from("<iii", rec, 0x14)
    return object_light(look, grid, rec[0], rec[3], rec[5],
                        struct.unpack_from("<h", rec, 0x10)[0],
                        list(struct.unpack_from("<3H", rec, 0x24)), x, z)


def object_check(out=sys.stdout, per_level=4, seed=0x6E):
    """object_light against the game's own: render_walk's object loop run
    by tools/mipsrun.py over every level as load_object_placement leaves it
    (tools/view.py cases), the table the game's own view_table_build leaves,
    and a share of the records strewn about the eye with their floor, +2, the
    tree and draw-regardless bits of +3, their second class, how far and
    their angles at random; at each draw_model_plain or draw_model_lit the
    loop calls, that routine run on to past its last light register -- the
    light and colour matrices and the background in the GTE, and the near
    and far fog_range_set is handed -- and the machine put back as it was."""
    import random
    import effects
    import mipsrun
    import view
    rng = random.Random(seed)
    ok = n = 0
    first = None
    tally = {"plain": 0, "lit": 0, "trees": 0, "tinted": 0, "turned": 0, "behind": 0}
    stride, table = view.OBJECT_STRIDE, view.OBJECT_TABLE & 0x1FFFFF
    for lv in range(28):
        try:
            runs = view.cases(lv, per_level, rng)
        except Exception as e:                                     # noqa: BLE001
            print(f"  level {lv}: no machine ({e})", file=out)
            continue
        for ram in runs:
            ram = bytearray(ram)
            ex = struct.unpack_from("<i", ram, view.EYE_X & 0x1FFFFF)[0]
            ez = struct.unpack_from("<i", ram, view.EYE_Z & 0x1FFFFF)[0]
            for k in range(view.OBJECTS):
                at = table + stride * k
                if struct.unpack_from("<H", ram, at + 6)[0] == 0xFF or ram[at + 4] == view.ZONE:
                    continue
                if rng.random() < 0.6:
                    ram[at] = rng.choice((2, 2, 1, 3, rng.randrange(256)))
                    ram[at + 2] = rng.randrange(256)
                    ram[at + 3] = (ram[at + 3] & ~0x49 & 0xFF) | rng.choice((0, 0, 0x40, 8, 1, 0x41, 9))
                    ram[at + 5] = rng.choice((NONE, NONE, 0x32, 0x3B, 0x37, rng.randrange(64)))
                    struct.pack_into("<H", ram, at + 0x10,
                                     rng.choice((0, 0x800, 0x1000, rng.randrange(0x10000))))
                    struct.pack_into("<3H", ram, at + 0x24,
                                     *(rng.choice((0, rng.randrange(0x1000), rng.randrange(0x10000)))
                                       for _ in range(3)))
                    # about the eye, on the grid: nothing stands off it
                    struct.pack_into("<i", ram, at + 0x14, (min(79, max(0, ex + rng.randrange(
                        -15, 16))) << 11) + rng.randrange(2048))
                    struct.pack_into("<i", ram, at + 0x1C, (min(79, max(0, ez + rng.randrange(
                        -15, 16))) << 11) + rng.randrange(2048))
            look = bytes(ram[TILE_LOOK & 0x1FFFFF:(TILE_LOOK & 0x1FFFFF) + RECORDS * REC])
            grid = bytes(ram[LEVEL_GRID & 0x1FFFFF:(LEVEL_GRID & 0x1FFFFF) + 64000])
            before = bytes(ram)
            cpu = effects._game(before)
            effects._call(cpu, view.BUILD, [])
            got = []

            def capture(c, routine, end, name):
                saved = (list(c.r), c.hi, c.lo, list(c.gd), list(c.gc), bytes(c.scratch), c.pc)
                fogs = []
                hook = c.hooks.pop(routine)
                c.hooks[FOG_RANGE_SET] = lambda cc: fogs.append(
                    (cc.r[4] & 0xFFFF, cc.r[5] & 0xFFFF)) or 0
                steps, back = 0, saved[0][31]
                while c.pc != end and c.pc != back:
                    c.step()
                    steps += 1
                    if steps > 20000:
                        raise RuntimeError(f"{name} ran away")
                # draw_model_lit returns before its light for a model behind
                # the eye (its bearing against the view's yaw, ratan2)
                regs = None if c.pc == back else (
                    _gte_matrix(c, 8), _gte_matrix(c, 16),
                    [c.gc[13 + i] & 0xFFFFFFFF for i in range(3)], fogs[-1] if fogs else None)
                c.r[:], c.hi, c.lo = saved[0], saved[1], saved[2]
                c.gd[:], c.gc[:] = saved[3], saved[4]
                c.scratch[:] = saved[5]
                c.pc = saved[6]
                c.hooks[routine] = hook
                del c.hooks[FOG_RANGE_SET]
                got.append(((saved[0][6] - 0x14 - view.OBJECT_TABLE) // stride, name, regs))
                return 0
            cpu.hooks[view.MODEL_PTR] = lambda c: c.wr(c.r[5], 4, 0x80100000) or 0
            cpu.hooks[DRAW_PLAIN] = lambda c: capture(c, DRAW_PLAIN, LIGHT_SET, "plain")
            cpu.hooks[DRAW_LIT] = lambda c: capture(c, DRAW_LIT, LIT_SET, "lit")
            cpu.hooks[view.DRAW_AT_EYE] = lambda c: 0
            cpu.hooks[view.OBJECT_IN_VIEW] = lambda c: 0
            cpu.hooks[view.SOUND_PLAY_2D] = lambda c: 0
            cpu.wr(mipsrun.STACK - 0x200 + 0x60, 4, rng.randrange(1 << 20))
            view._run_to(cpu, view.OBJECT_LOOP, view.OBJECT_END,
                         ((21, view.SCRATCH), (23, 0x18B)))
            for k, name, regs in got:
                if regs is None:
                    tally["behind"] += 1
                    continue
                rec = before[table + stride * k:table + stride * (k + 1)]
                mine, (lm, lcm, bk, fog) = object_light_of(look, grid, rec)
                same = (mine == name and regs[0] == lm and regs[1] == lcm
                        and regs[2] == bk and regs[3] == fog)
                n += 1
                ok += same
                tally[name] += 1
                tally["trees"] += bool(rec[3] & 0x40)
                tally["tinted"] += rec[5] != NONE
                tally["turned"] += any(struct.unpack_from("<3H", rec, 0x24))
                if not same and first is None:
                    first = (f"level {lv} object {k} (+0 {rec[0]:#x} +3 {rec[3]:#x} +5 "
                             f"{rec[5]:#x}): game {name} {regs}, model {mine} {(lm, lcm, bk, fog)}")
    print(f"  the light an object is drawn with, against the game's own render_walk object "
          f"loop and the draw it calls, on every level: {ok} of {n} draws -- the routine, "
          f"the light and colour matrices and the background in the GTE, the fog's near "
          f"and far; {tally['plain']} by draw_model_plain ({tally['trees']} trees), "
          f"{tally['lit']} by draw_model_lit (and {tally['behind']} it left unlit, behind "
          f"the eye), {tally['turned']} turned, "
          f"{tally['tinted']} with a second class", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def export(out_dir, n=200, seed=0x6D):
    """lightcheck.json for godot/selftest.gd: model_light over random classes,
    second classes, fades and angles, on table()."""
    import json
    import random
    rng = random.Random(seed)
    look = table()
    cases = []
    for _ in range(n):
        cls = rng.randrange(64)
        tint = rng.choice((NONE, NONE, 0x3B, 0x32, 0x37, 0x36, rng.randrange(64)))
        fade = rng.choice((0, 0x1000, 0x800, rng.randrange(0x10000)))
        ang = [rng.randrange(0x1000) for _ in range(3)]
        rot = matrix_from_angles(*ang)
        lm, lcm, bk, nf = model_light(look, cls, tint, fade, rot)
        cases.append({"cls": cls, "tint": tint, "fade": fade, "angles": ang, "rot": rot,
                      "light": lm, "colour": lcm, "bk": bk, "fog": list(nf)})
    # an object's, by object_light past its cell: the tree, the draw-regardless
    # bit and the rest, its second class, how far (signed) and its angles
    objects = []
    for _ in range(n):
        cls = rng.randrange(64)
        flags3 = rng.choice((0, 0, 0x40, 8, 0x48, 1, rng.randrange(256)))
        tint = rng.choice((NONE, NONE, 0x3B, 0x32, 0x37, rng.randrange(64)))
        fade = rng.choice((0, 0x800, 0x1000, 0xFFF, rng.randrange(-0x8000, 0x8000)))
        ang = [rng.choice((0, rng.randrange(0x1000), rng.randrange(0x10000))) for _ in range(3)]
        how, (lm, lcm, bk, nf) = object_light_cls(look, cls, flags3, tint, fade, ang)
        objects.append({"cls": cls, "flags3": flags3, "tint": tint, "fade": fade, "angles": ang,
                        "how": how, "light": lm, "colour": lcm, "bk": bk, "fog": list(nf)})
    path = os.path.join(out_dir, "lightcheck.json")
    with open(path, "w") as f:
        rates = [walker(f)[1] if walker(f)[0] == "semi" else -1 for f in range(256)]
        json.dump({"_note": "tools/lighting.py model_light, which the game's own "
                            "draw_model_plain holds (light_check)", "cases": cases,
                   "rates": rates, "objects": objects},
                  f, separators=(",", ":"))
    return path


if __name__ == "__main__":
    if "--light" in sys.argv:
        sys.exit(0 if light_check() & held_light_check() else 1)
    if "--objects" in sys.argv:
        sys.exit(0 if object_check() else 1)
    if "--faces" in sys.argv:
        sys.exit(0 if faces_check() else 1)
    if "--tiles" in sys.argv:
        sys.exit(0 if tiles_check() else 1)
    if "--sky" in sys.argv:
        sys.exit(0 if sky_check() else 1)
    check()
