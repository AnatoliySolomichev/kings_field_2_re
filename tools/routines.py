#!/usr/bin/env python3
"""GAME.EXE's small routines asked by GAME.EXE itself, for the port's copies.

    python3 tools/routines.py          each routine: how many calls, and a few

The port carries its own copies of the game's arithmetic -- the sine table,
the square root that comes back one short on a square, the bearings, the
range tests -- and most of them are held to the game only through what they
add up to: a creature's step, a door's swing. This asks the routines
themselves. `tools/mipsrun.py` runs each over a snapshot's RAM (the code is
in it) on a few hundred inputs drawn from a fixed seed -- the corners too:
zeros, signs, the octant edges, the limits of a range -- and writes what the
game answered to `routinecheck.json`, which `godot/selftest.gd` puts to the
port's functions one call at a time.

What takes a pointer is given one: the position or the angles are written to
a scratch area of RAM first. `player_in_rect` reads the player's position from
`player_pos`, so that is written too. `matrix_from_angles` answers nine
halfwords, the matrix every model is drawn by, which the port's float
`game_basis` is held to within 0.002. `actor_set_animation` draws frames
inside the call: `render_frame` is stood in and the clock it draws at logged.
"""
import json
import math
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SNAP = "a1"
SCRATCH = 0x801FF000          # above the stack mipsrun runs on
PLAYER_POS = 0x801B25F0

GAME_SIN, GAME_COS = 0x80076CC4, 0x80076DA0
ARCTAN_UNIT, VEC_ANGLE, RATAN2 = 0x800742AC, 0x80016AB8, 0x80074380
GAME_ISQRT = 0x80074508
IN_RANGE, IN_ORIENTED_RECT, IN_RANGE_3D = 0x80016EC8, 0x80016D3C, 0x80016FB4
FACING_TEST, APPROACH, FIXED_MADD = 0x80016A2C, 0x80015FDC, 0x80017158
ANGLE_APPROACH, SPRING_TO, ANGLE_LERP = 0x80015F18, 0x80016168, 0x80017170
VEC_LENGTH_2D, VEC_LENGTH_3D, VEC_TO_ANGLES = 0x80016C08, 0x80016C44, 0x80016C90
HAS_ITEM, KIND_WITH_OP = 0x8005D7BC, 0x8004C068
ANGLE_GT, VEC_SCALE, METER_GAIN, TYPE_DAMAGE = 0x80016A78, 0x80016928, 0x80029390, 0x8004C5EC
INV_A, INV_B = 0x800C85E8, 0x800C867E        # the pack's two arrays, a byte a thing
PLAYER_IN_RECT = 0x80046884
LOB_SOLVE, GAME_SQRT12 = 0x80017210, 0x8007458C
MATRIX_FROM_ANGLES = 0x800166F4
WITHIN, RANDOM_SPREAD, VEC_MADD_S16, RAND = 0x80016D0C, 0x80017108, 0x800175A8, 0x800796C0
ANGLE_DIFF, ANGLE_PAST = 0x80016A98, 0x80016A68
ACTOR_SET_ANIMATION, RENDER_FRAME = 0x8005C0D4, 0x800422B8
SCREEN_CAPTURE, FRAME_BEGIN_3D, FRAME_END_3D = 0x8003DAEC, 0x80035630, 0x80035700
DRAW_SYNC, LOAD_IMAGE, STORE_IMAGE, MOVE_IMAGE = 0x80079BA0, 0x80079DC8, 0x80079E2C, 0x80079E90
CURRENT_DRAW_SLOT, OT_POINTER = 0x80199170, 0x801A9174


def s32(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def _pos(cpu, at, p):
    for i, v in enumerate(p):
        cpu.wr(at + 4 * i, 4, v & 0xFFFFFFFF)


def cases(n=300, snap=SNAP):
    """{routine: [[args..., the game's answer], ...]}."""
    import mipsrun
    path = os.path.join(ROOT, "out", "snap", snap + ".ram")
    if not os.path.exists(path):
        return {}
    cpu = mipsrun.CPU(open(path, "rb").read())
    rng = random.Random(0x4B4632)
    out = {}

    def call(addr, *args):
        return s32(cpu.call(addr, *[a & 0xFFFFFFFF for a in args]))

    # the circle: every angle once, and some outside it either way
    angles = list(range(0x1000)) + [rng.randrange(-0x8000, 0x8000) for _ in range(n)]
    out["game_sin"] = [[a, call(GAME_SIN, a)] for a in angles]
    out["game_cos"] = [[a, call(GAME_COS, a)] for a in angles]
    out["arctan_unit"] = [[r, call(ARCTAN_UNIT, r)]
                          for r in list(range(0, 0x1001, 16)) + [rng.randrange(0, 0x1001) for _ in range(n)]]

    def pair(lim):
        k = rng.randrange(6)
        if k == 0:
            return 0, rng.randrange(-lim, lim)
        if k == 1:
            return rng.randrange(-lim, lim), 0
        if k == 2:
            v = rng.randrange(-lim, lim)
            return v, v * rng.choice((1, -1))
        return rng.randrange(-lim, lim), rng.randrange(-lim, lim)
    vecs = [pair(0x10000) for _ in range(n)] + [pair(0x400) for _ in range(n)] + [(0, 0)]
    out["vec_angle"] = [[u, v, call(VEC_ANGLE, u, v)] for u, v in vecs]
    out["ratan2"] = [[y, x, call(RATAN2, y, x)] for y, x in vecs]
    roots = [0, 1, 2, 3, 4, 40000, 0x7FFFFFFF] + [rng.randrange(0, 1 << rng.randrange(1, 31))
                                                  for _ in range(n * 2)]
    out["game_isqrt"] = [[x, call(GAME_ISQRT, x)] for x in roots]

    rows = []
    for _ in range(n * 2):
        p = (rng.randrange(-0x20000, 0x20000), rng.randrange(-0x8000, 0x2000),
             rng.randrange(-0x20000, 0x20000))
        r = rng.randrange(0, 0x2000)
        q = (p[0] + rng.randrange(-r - 0x400, r + 0x400), p[1] + rng.randrange(-0x1000, 0x1000),
             p[2] + rng.randrange(-r - 0x400, r + 0x400))
        top, own = rng.randrange(0, 0x1000), rng.randrange(0, 0x1000)
        if rng.randrange(8) == 0:
            q = (q[0], 0xFFFF, q[2])                    # the height test skipped
        _pos(cpu, SCRATCH, p)
        rows.append([*p, *q, r, top, own,
                     call(IN_RANGE, SCRATCH, q[0], q[1], q[2], r, top, own)])
    out["in_range"] = rows

    rows = []
    for _ in range(n * 2):
        p = (rng.randrange(-0x20000, 0x20000), rng.randrange(-0x8000, 0x2000),
             rng.randrange(-0x20000, 0x20000))
        r, own = rng.randrange(0, 0x2000), rng.randrange(0, 0x1000)
        h = rng.randrange(0, 0x1000)
        lim = r + own + 0x400
        q = (p[0] + rng.randrange(-lim, lim), p[1] + rng.randrange(-lim, lim),
             p[2] + rng.randrange(-lim, lim))
        if rng.randrange(4) == 0:                       # within its own radius
            q = (p[0] + rng.randrange(-own // 2 - 1, own // 2 + 1), p[1] + (h >> 1),
                 p[2] + rng.randrange(-own // 2 - 1, own // 2 + 1))
        _pos(cpu, SCRATCH, p)
        _pos(cpu, SCRATCH + 0x10, q)
        rows.append([*p, r, *q, own, h,
                     call(IN_RANGE_3D, SCRATCH, r, SCRATCH + 0x10, own, h)])
    out["in_range_3d"] = rows

    rows = []
    for _ in range(n * 2):
        p = (rng.randrange(-0x20000, 0x20000), rng.randrange(-0x8000, 0x2000),
             rng.randrange(-0x20000, 0x20000))
        a, b = rng.randrange(0x40, 0x1000), rng.randrange(0x40, 0x1000)
        q = (p[0] + rng.randrange(-0x1400, 0x1400), p[1] + rng.randrange(-0x1000, 0x1000),
             p[2] + rng.randrange(-0x1400, 0x1400))
        ang = rng.randrange(0, 0x1000)
        top, own = rng.randrange(0, 0x1000), rng.randrange(0, 0x1000)
        if rng.randrange(8) == 0:
            q = (q[0], 0xFFFF, q[2])                    # the height test skipped
        _pos(cpu, SCRATCH, p)
        cpu.wr(SCRATCH + 0x10, 2, 0)
        cpu.wr(SCRATCH + 0x12, 2, ang)
        cpu.wr(SCRATCH + 0x14, 2, 0)
        rows.append([ang, *p, *q, a, b, top, own,
                     call(IN_ORIENTED_RECT, SCRATCH + 0x10, SCRATCH, q[0], q[1], q[2],
                          a, b, top, own)])
    out["in_oriented_rect"] = rows

    out["facing_test"] = [[a, b, t, call(FACING_TEST, a, b, t)] for a, b, t in
                          ((rng.randrange(-0x2000, 0x2000), rng.randrange(-0x2000, 0x2000),
                            rng.randrange(0, 0x900)) for _ in range(n))]
    out["approach"] = [[c, t, s, call(APPROACH, c, t, s)] for c, t, s in
                       ((rng.randrange(-0x2000, 0x2000), rng.randrange(-0x2000, 0x2000),
                         rng.randrange(-0x400, 0x400)) for _ in range(n))]
    out["fixed_madd"] = [[a, b, t, call(FIXED_MADD, a, b, t)] for a, b, t in
                         ((rng.randrange(-0x40000, 0x40000), rng.randrange(-0x40000, 0x40000),
                           rng.randrange(0, 0x1001)) for _ in range(n))]

    out["game_sqrt12"] = [[x, call(GAME_SQRT12, x)] for x in
                          [0, 1, 4, 0x1000, 0x7FFFFFFF] + [rng.randrange(0, 1 << rng.randrange(1, 31))
                                                           for _ in range(n)]]
    rows = []
    for _ in range(n * 2):
        flag = rng.randrange(2)
        d = rng.randrange(0, 0x6000)
        h = rng.randrange(-0x3000, 0x3000)
        g = rng.choice((0xA, rng.randrange(1, 0x40)))
        v = rng.choice((0x320, rng.randrange(0x40, 0x800)))
        _pos(cpu, SCRATCH, (0x11111111, 0x22222222))   # left as they were when there is no throw
        ret = call(LOB_SOLVE, flag, d, h, g, v, SCRATCH, SCRATCH + 4)
        rows.append([flag, d, h, g, v, ret, s32(cpu.rd(SCRATCH, 4)), s32(cpu.rd(SCRATCH + 4, 4))])
    out["lob_solve"] = rows

    rows = []
    for _ in range(n * 2):
        p = (rng.randrange(0, 80 << 11), rng.randrange(-0x8000, 0), rng.randrange(0, 80 << 11))
        cx, cz = (p[0] >> 11) + rng.randrange(-3, 2), (p[2] >> 11) + rng.randrange(-3, 2)
        w, h = rng.randrange(1, 5), rng.randrange(1, 5)
        y = 0x8000 if rng.randrange(4) == 0 else p[1] + rng.randrange(-0x1000, 0x1000)
        _pos(cpu, PLAYER_POS, p)
        rows.append([*p, cx, cz, w, h, y, call(PLAYER_IN_RECT, cx, cz, w, h, y)])
    out["player_in_rect"] = rows

    # the turn every model is drawn by: (angles, out), the nine halfwords of
    # the matrix it builds -- the port's game_basis is float, so the self-test
    # takes it within 0.002 of the game's fixed point (the sine table's own
    # error is under 0.001; a sign or an order wrong is out by a whole one)
    rows = []
    for k in range(n):
        ang = [rng.randrange(-0x2000, 0x2000) for _ in range(3)]
        if k < 12:
            ang = [(0x400 * (k % 4)) if i == k // 4 else 0 for i in range(3)]
        for i, v in enumerate(ang):
            cpu.wr(SCRATCH + 2 * i, 2, v & 0xFFFF)
        cpu.call(MATRIX_FROM_ANGLES, SCRATCH, SCRATCH + 0x10)
        m = [cpu.rd(SCRATCH + 0x10 + 2 * i, 2) for i in range(9)]
        rows.append(ang + [v - 0x10000 if v & 0x8000 else v for v in m] + [1])
    out["matrix_from_angles"] = rows

    # Added on 2026-12-23 with a generator of its own, so that every case
    # above stays what it was.
    rg = random.Random(0x4B4633)

    def pair2(lim):
        k = rg.randrange(6)
        if k == 0:
            return 0, rg.randrange(-lim, lim)
        if k == 1:
            return rg.randrange(-lim, lim), 0
        if k == 2:
            v = rg.randrange(-lim, lim)
            return v, v * rg.choice((1, -1))
        return rg.randrange(-lim, lim), rg.randrange(-lim, lim)

    # The angles' four, each of which the port had two copies of until
    # 2026-12-23: a towards b by a step, the short way round (the steps the
    # callers take among them); the spring a lid and the view's tilt swing on,
    # landing within accel / 2 or pushed and slowed; a towards b by t / 0x1000.
    out["angle_approach"] = [[a, b, st, call(ANGLE_APPROACH, a, b, st)] for a, b, st in
                             ((rg.randrange(-0x2000, 0x2000), rg.randrange(-0x2000, 0x2000),
                               rg.choice((0x32, 0xA0, rg.randrange(0, 0x800))))
                              for _ in range(n))]
    rows = []
    for _ in range(n):
        acc = rg.choice((8, rg.randrange(1, 0x40)))
        fr = rg.choice((4, rg.randrange(0, 0x20)))
        tg = rg.choice((0, -0x400, rg.randrange(-0x1000, 0x1000)))
        k = rg.randrange(3)                            # near it, on it, anywhere
        cur = (tg + rg.randrange(-acc, acc + 1), tg, rg.randrange(-0x1000, 0x1000))[k]
        vel = rg.randrange(-2 * acc - 2, 2 * acc + 3) if k < 2 else rg.randrange(-0x100, 0x100)
        rows.append([tg, cur, vel, acc, fr, call(SPRING_TO, tg, cur, vel, acc, fr)])
    out["spring_to"] = rows
    out["angle_lerp"] = [[a, b, t, call(ANGLE_LERP, a, b, t)] for a, b, t in
                         ((rg.randrange(-0x2000, 0x2000), rg.randrange(-0x2000, 0x2000),
                           rg.randrange(0, 0x1001)) for _ in range(n))]

    # The lengths and the bearing of a vector, each axis >> 3 before it is
    # squared: the whole of a level's width (and past it, where the sum
    # overflows a word), and short ones
    lens = [pair2(0x40000) for _ in range(n)] + [pair2(0x800) for _ in range(n)]
    ys = [rg.choice((0, rg.randrange(-0x8000, 0x8000), rg.randrange(-0x400, 0x400)))
          for _ in lens]
    out["vec_length_2d"] = [[a, b, call(VEC_LENGTH_2D, a, b)] for a, b in lens]
    out["vec_length_3d"] = [[x, y, z, call(VEC_LENGTH_3D, x, y, z)]
                            for (x, z), y in zip(lens, ys)]
    rows = []
    for (x, z), y in zip(lens, ys):
        for i in range(3):
            cpu.wr(SCRATCH + 2 * i, 2, 0x5555)
        call(VEC_TO_ANGLES, x, y, z, SCRATCH)
        rows.append([x, y, z] + [cpu.rd(SCRATCH + 2 * i, 2) for i in range(3)] + [1])
    out["vec_to_angles"] = rows

    # has_item: a thing's two counts at random, none among them; and the
    # kind's first behaviour with an opcode, over sixteen slots of records
    # whose opcodes are drawn from the few the kinds hold, an empty slot
    # among them now and then with records after it the walk must not reach
    rows = []
    for _ in range(n):
        item = rg.randrange(0x96)
        a = rg.choice((0, 0, 1, rg.randrange(1, 100)))
        b = rg.choice((0, 0, 1, rg.randrange(1, 100)))
        cpu.wr(INV_A + item, 1, a)
        cpu.wr(INV_B + item, 1, b)
        rows.append([item, a, b, call(HAS_ITEM, item)])
    out["has_item"] = rows
    rows = []
    kind, recs = SCRATCH + 0x200, SCRATCH + 0x300
    for _ in range(n):
        ops = [rg.choice((0, 1, 2, 3, 5, 6, 0x15, 0x1A, 0x70)) for _ in range(16)]
        empty = rg.choice((16, 16, rg.randrange(16)))
        want = rg.choice(ops + [rg.randrange(0x100), rg.choice(ops) | rg.randrange(1, 0x100) << 8])
        for i in range(16):
            cpu.wr(recs + 0x20 * i, 1, ops[i])
            cpu.wr(kind + 0x38 + 4 * i, 4, 0 if i == empty else recs + 0x20 * i)
        got = call(KIND_WITH_OP, kind, want) & 0xFFFFFFFF
        rows.append(ops + [empty, want, -1 if got == 0 else (got - recs) // 0x20])
    out["kind_behaviour_with_op"] = rows

    # Four more the port had transcribed: the creatures' angle test
    # (sub_80016a78: 1 when p, half a turn on, lies past q), vec_scale on
    # three halfwords in place, the meters' refill (meter_gain) and a blow's
    # one type of damage against a creature (creature_type_damage)
    out["angle_greater"] = [[p, q, call(ANGLE_GT, p, q)] for p, q in
                            ((rg.randrange(-0x2000, 0x2000), rg.randrange(-0x2000, 0x2000))
                             for _ in range(n))]
    rows = []
    for _ in range(n):
        k = rg.choice((0x1000, 0x800, rg.randrange(-0x8000, 0x8000)))
        v = [rg.randrange(-0x8000, 0x8000) for _ in range(3)]
        for i in range(3):
            cpu.wr(SCRATCH + 2 * i, 2, v[i] & 0xFFFF)
        call(VEC_SCALE, k, SCRATCH)
        rows.append([k] + v + [cpu.rd(SCRATCH + 2 * i, 2) for i in range(3)] + [1])
    out["vec_scale"] = rows
    out["meter_gain"] = [[st, r, call(METER_GAIN, st, r)] for st, r in
                         ((rg.choice((0, 1, rg.randrange(0, 0x400))), rg.choice((0, rg.randrange(0, 0x100))))
                          for _ in range(n))]
    out["creature_type_damage"] = [[st, at, df, call(TYPE_DAMAGE, st, at, df)] for st, at, df in
                                   ((rg.randrange(0, 0x3E8), rg.choice((0, rg.randrange(0, 0x100))),
                                     rg.choice((0, rg.randrange(0, 0x400)))) for _ in range(n))]

    # Three the port had written inline: sub_80016d0c, whether b lies within
    # `below` under a or `above` over it (actor_behaviour's height test, the
    # bounds a unit either side); random_spread, rand stood in and its two
    # draws fed, the corners of rand's range among them and n past what a
    # word's product holds; and vec_madd_s16 over three words, three
    # halfwords as the game holds them and a k of any size, the words it
    # leaves read signed
    rows = []
    for _ in range(n):
        a = rg.randrange(-0x10000, 0x10000)
        below = rg.choice((0, 0x6A4, rg.randrange(0x2000), rg.randrange(0x10000)))
        above = rg.choice((0x834, 0, rg.randrange(0x2000)))
        b = a + rg.choice((-below, -below - 1, -below + 1, above, above + 1, above - 1, 0,
                           rg.randrange(-0x4000, 0x4000)))
        rows.append([a, below, b, above, call(WITHIN, a, below, b, above)])
    out["within"] = rows
    draws = []
    cpu.hooks[RAND] = lambda c: draws.pop(0)
    rows = []
    for _ in range(n):
        k = rg.choice((0, 1, 0x64, 0x3E8, 0xFFFF, rg.randrange(0x10000),
                       rg.randrange(-0x80000000, 0x80000000)))
        r1 = rg.choice((0, 0x7FFF, rg.randrange(0x8000)))
        r2 = rg.choice((0, 0x7FFF, rg.randrange(0x8000)))
        draws[:] = [r1, r2]
        rows.append([k, r1, r2, call(RANDOM_SPREAD, k)])
    del cpu.hooks[RAND]
    out["random_spread"] = rows
    rows = []
    for _ in range(n):
        a = [rg.randrange(-0x80000000, 0x80000000) for _ in range(3)]
        v = [rg.randrange(-0x8000, 0x8000) for _ in range(3)]
        k = rg.choice((0, 1, -1, rg.randrange(-0x100, 0x100), rg.randrange(-0x10000, 0x10000),
                       rg.randrange(-0x80000000, 0x80000000)))
        _pos(cpu, SCRATCH, a)
        for i in range(3):
            cpu.wr(SCRATCH + 0x10 + 2 * i, 2, v[i] & 0xFFFF)
        call(VEC_MADD_S16, SCRATCH, SCRATCH + 0x10, k, SCRATCH + 0x20)
        rows.append(a + [x & 0xFFFF for x in v] + [k]
                    + [s32(cpu.rd(SCRATCH + 0x20 + 4 * i, 4)) for i in range(3)] + [1])
    out["vec_madd_s16"] = rows
    # angle_diff and angle_past: two angles of any size, the half turn
    # between them a unit either side among them
    pairs = []
    for _ in range(n):
        a = rg.randrange(-0x10000, 0x10000)
        b = a + rg.choice((0x800, 0x801, 0x7FF, -0x800, -0x801, 0, 0x1000,
                           rg.randrange(-0x2000, 0x2000)))
        pairs.append((a, b))
    out["angle_diff"] = [[a, b, call(ANGLE_DIFF, a, b)] for a, b in pairs]
    out["angle_past"] = [[a, b, call(ANGLE_PAST, a, b)] for a, b in pairs]

    # actor_set_animation (0x8005c0d4), which script_interpreter plays the
    # talker's animation with: +0xc and +0x18 written, the clock stepped to
    # the target a frame at a time -- render_frame stood in and the clock it
    # draws at logged. Flat, for the self-test: anim, clock, target, step,
    # the actor's +0xc and +0x18 after, the frames and their clocks, 1.
    actor = SCRATCH + 0x400
    frames = []
    cpu.hooks[RENDER_FRAME] = lambda c: frames.append(c.rd(actor + 0x18, 2))
    rows = []
    for _ in range(n):
        anim = rg.randrange(0x100)
        clock = rg.choice((0, 0, rg.randrange(0x1000), rg.randrange(0x10000)))
        target = rg.choice((0, 0xFFF, 0xFFF, rg.randrange(0x1000)))
        step = rg.choice((0, 0x40, 0x80, 0x100, 0x200, rg.randrange(0x20, 0x800),
                          rg.randrange(0x10000)))
        cpu.wr(actor + 0xC, 1, 0x55)
        cpu.wr(actor + 0x18, 2, 0x1234)
        del frames[:]
        call(ACTOR_SET_ANIMATION, actor, anim, clock, target, step)
        rows.append([anim, clock, target, step, cpu.rd(actor + 0xC, 1), cpu.rd(actor + 0x18, 2),
                     len(frames)] + frames + [1])
    del cpu.hooks[RENDER_FRAME]
    out["actor_set_animation"] = rows
    out["screen_capture"] = capture_cases(open(path, "rb").read(), rg)
    out["effect_slots_free"] = effect_free_cases(cpu, rg)
    out["sound_end"] = sound_end_cases(cpu, rg)
    out["collide_target"] = target_cases()
    out["actor_spot"] = spot_cases(cpu, rg)
    out["step_distances"] = step_cases(cpu, rg)
    out["object_collide"] = object_cases(rg)
    out["object_dispatch"] = dispatch_cases()
    out["object_walk"] = [[li, len(lv["walk"]), 1] for li, lv in enumerate(_object_levels)]
    out["phantom_floor"] = phantom_cases(cpu, rg)
    out["object_in_view"] = in_view_cases(cpu, rg)
    out["half_back"] = half_back_cases(cpu, rg)
    out["sprite_digit"] = [[d, digit(cpu, d)] for d in range(256)]
    out["rot_matrix_z"] = rot_z_cases(cpu, rg)
    out["draw_matrix"] = draw_matrix_cases(cpu, rg)
    out["effect_object"] = effect_object_cases(cpu, rg)
    out["creature_draw"] = creature_draw_cases(cpu, rg)
    out["compass_spring"] = compass_cases(cpu, rg)
    out["held_matrix"] = held_cases(cpu, rg)
    out["message_tick"] = message_cases(cpu, rg)
    out["player_look"] = look_cases(cpu, rg)
    out["vec_rotate"] = vec_rotate_cases(cpu, rg)
    out["creature_damage"] = creature_damage_cases(cpu, rg)
    out["creature_knock"] = knock_cases(cpu, rg)
    out["fall_damage"] = fall_cases(cpu, rg)
    out["camera_pose"] = pose_cases(cpu, rg)
    out["actor_clocks"] = clock_cases(cpu, rg)
    out["blow_probe"] = probe_cases(cpu, rg)
    out["give_point"] = give_point_cases(cpu, rg)
    out["key_test"] = key_test_cases(cpu, rg)
    out["map_walk"] = map_walk_cases(cpu, rg)
    out["draw_tile"] = draw_tile_cases(cpu, rg)
    out["movie_name"] = movie_name_cases(cpu, rg)
    out["exit"] = exit_cases(cpu, rg)
    out["fly_anim"] = fly_anim_cases(cpu, rg)
    out["actor_switch"] = switch_cases(cpu, rg)
    out["entrance"] = entrance_cases(cpu, rg)
    out["item_list"] = item_list_cases(cpu, rg)
    out["flash_frames"] = flash_cases(cpu, rg)
    out["world_shift"] = shift_cases(rg)
    out["list_place"] = list_place_cases(cpu, rg)
    out["equip_names"] = equip_names_cases(cpu, rg)
    out["actor_turn"] = turn_cases(cpu, rg)
    out["rand_score"] = rand_score_cases(cpu, rg)
    out["actor_switch_op"] = switch_op_cases(rg)
    out["cell_layer"] = cell_layer_cases(cpu, rg)
    out["actor_moves"] = moves_cases(cpu, rg)
    out["flier_moves"] = flier_cases(cpu, rg)
    out["actor_move_3d"] = move3d_cases(cpu, rg)
    out["free_slot"] = free_slot_cases(rg)
    out["objects_clear"] = objects_clear_cases()
    out["announce"] = announce_cases(cpu, rg)
    out["actor_wake"] = wake_cases(rg)
    out["actor_tint"] = tint_cases(cpu, rg)
    out["volley"] = volley_cases(cpu, rg)
    out["collide_surface"] = surface_cases(rg)
    out["creature_surface"] = creature_surface_cases(rg)
    out["creature_probe"] = probe_floor_cases(rg)
    out["creature_query"] = creature_query_cases(rg)
    out["scene_state"] = scene_state_cases(cpu, rg)
    out["main_volume"] = main_volume_cases(cpu, random.Random(0x699D8))
    out["music_start"] = music_start_cases(cpu, random.Random(0x15240))
    out["scene_walk"] = scene_walk_cases(cpu, random.Random(0x315F4))
    out["creature_others"] = creature_others_cases(random.Random(0x33F38))
    out["let_go"] = let_go_cases(random.Random(0x52CCC))
    out["creature_step"] = creature_step_cases(random.Random(0x4DBC8))
    out["creature_point"] = creature_point_cases(random.Random(0x4EDE0))
    out["actor_blow"] = actor_blow_cases(cpu, random.Random(0x4D254))
    (out["player_step"], out["player_height"], out["player_push"],
     out["player_place"]) = player_move_cases(0x2E3F8)
    out["blow_struck"] = strike_cases(random.Random(0x2DCD8))
    out["world_query"] = world_query_cases(0x33F38)
    out["tile_answer"] = tile_answer_cases(13)
    out["drop"] = drop_cases(cpu, random.Random(0x46294))
    out["actor_activate"] = activate_cases(cpu, random.Random(0x4C1F0))
    out["actor_spawn"] = actor_spawn_cases(cpu, random.Random(0x4B868))
    out["strong_blow"] = strong_blow_cases(cpu, random.Random(0x2A074))
    out["state_arm"] = state_arm_cases(cpu, random.Random(0x31ADC))
    out["tick_driver"] = driver_cases(random.Random(0x52E5C))
    out["game_start"] = game_start_cases(random.Random(0x17664))
    out["opening_music"] = opening_music_cases(cpu, random.Random(0x14DDC))
    out["map_tables"] = map_tables_cases(rg)
    out["object_trigger"], out["level_load"], out["way_in"] = level_change_cases(rg)
    out["load"] = load_cases()
    return out


VIEW_POSE_SET, EFFECT_SLOTS, VIEW_BITS_AT = 0x800357E8, 0x801B80EC, 0x80040694
EFFECT_DRAWS, EFFECT_DRAWN, MATRIX_SET = 0x8004165C, 0x800418E4, 0x8003EE00
FOG_RANGE_SET, PLAYER_LAYER, LEVEL_GRID = 0x80035358, 0x801B2644, 0x801D4464
GRID_EDGE = 80 << 11          # the level's grid, 80 cells of 2048 a side


def draw_matrix_cases(cpu, rg, n=400):
    """render_walk's effect loop (0x8004165c) over one slot, the game's own
    as far as draw_model_plain has its matrix in the GTE (0x8003ee00): a
    view laid by view_pose_set (an eye anywhere on the level's grid, a pitch
    either way, any yaw, a roll now and then), and slot 0 drawn by each of
    the four matrices +8 & 0xc chooses -- at a place within 0x4000 of the eye
    and on the grid (the view's subtraction is in halfwords), or for 0xc a
    place in front of it; half the time the place, or for 0xc the eye, in a
    cell whose two floors' classes differ -- turned by any halfwords and scaled by the
    effects' scales or any up to two, its floor +0xa (the view's mask too,
    so not 0 where +8 & 3 asks the view), second class +0xc and how far
    +0x12 strewn and player_layer 0 or 5, view_bits_at answering every bit
    and fog_range_set stood in for. Each row: +8, the turn, the
    scale, the place, the eye, the view's pitch, yaw and roll, +0xa, +0xc,
    +0x12, player_layer, the GTE's rotation (nine) and translation
    (three), its light matrix (nine), colour matrix (nine) and background
    (three), the near and far fog_range_set was handed, and 1."""
    import mipsrun
    rows = []
    fogs = []

    def fog(c):
        fogs.append((c.r[4] & 0xFFFF, c.r[5] & 0xFFFF))
        return 0
    cpu.hooks[VIEW_BITS_AT] = lambda c: 0xFF
    cpu.hooks[FOG_RANGE_SET] = fog
    # the cells whose two floors' classes differ: on level 0 the lower is 0
    # everywhere and the upper in 166 cells not, so a place drawn anywhere
    # would ask neither the cell nor the floor
    marked = [(cx, cz) for cz in range(80) for cx in range(80)
              if (cpu.rd(LEVEL_GRID + cz * 800 + cx * 10 + 4, 1) ^ cpu.rd(LEVEL_GRID + cz * 800 + cx * 10 + 9, 1))
              & 0x3F]

    def in_marked():
        cx, cz = rg.choice(marked)
        return [(cx << 11) + rg.randrange(0x800), (cz << 11) + rg.randrange(0x800)]

    def on_grid(v):
        return max(0, min(GRID_EDGE - 1, v))
    for i in range(n):
        low = rg.choice((1, 1, 2, 3))          # 1 and 3 ask the view, 2 does not
        mode = low | (0, 4, 8, 0xC)[i % 4] | rg.choice((0, 0, 0x10, 0xF0))
        eye = [rg.randrange(0, GRID_EDGE), rg.randrange(-0x6000, 0x1000), rg.randrange(0, GRID_EDGE)]
        aim = marked and rg.randrange(2) == 0
        if aim and mode & 0xC == 0xC:          # the eye's own cell lights it
            eye[0], eye[2] = in_marked()
        elif aim:                              # the place's, the eye near it
            px, pz = in_marked()
            eye[0], eye[2] = on_grid(px + rg.randrange(-0x3000, 0x3000)), on_grid(pz + rg.randrange(-0x3000, 0x3000))
        view = [rg.choice((0, 0x100, -0x100, rg.randrange(-0x400, 0x400))),
                rg.randrange(0x1000), rg.choice((0, 0, 0, rg.randrange(-0x200, 0x200)))]
        _pos(cpu, SCRATCH, eye + [0])
        for k, a in enumerate(view + [0]):
            cpu.wr(SCRATCH + 0x10 + 2 * k, 2, a & 0xFFFF)
        call(cpu, VIEW_POSE_SET, SCRATCH, SCRATCH + 0x10)
        if mode & 0xC == 0xC:
            place = [rg.randrange(-0x400, 0x400), rg.randrange(-0x400, 0x400),
                     rg.randrange(-0x100, 0x1000)]
        elif aim:
            place = [px, eye[1] + rg.randrange(-0x4000, 0x4000), pz]
        else:
            place = [eye[k] + rg.randrange(-0x4000, 0x4000) for k in range(3)]
            place[0] = on_grid(place[0])
            place[2] = on_grid(place[2])
        turn = [rg.choice((0, 0x400, 0x800, rg.randrange(0x1000), rg.randrange(0x10000)))
                for _k in range(3)]
        scale = [rg.choice((0x100, 0x1000, 0x1800, rg.randrange(0x40, 0x2000))) for _k in range(3)]
        # +0xa is the view's mask as well as the floor: 0 is never drawn where
        # the view is asked
        floor = rg.choice((2, 2, 1, 0 if low == 2 else 4, rg.randrange(1, 256)))
        second = rg.choice((0x34, 0x34, 0x33, 0x32, 0x39, 0xFF, rg.randrange(64)))
        far = rg.choice((0x1000, 0x1000, 0x800, 0x400, 0, rg.randrange(0x10000)))
        layer = rg.choice((0, 5))
        s = EFFECT_SLOTS
        for k in range(0x4C):
            cpu.wr(s + k, 1, 0)
        cpu.wr(s + 3, 1, rg.choice((0x18, 0x24, 0x2F, 0x37)))
        cpu.wr(s + 8, 1, mode)
        cpu.wr(s + 0xA, 1, floor)
        cpu.wr(s + 0xC, 1, second)
        cpu.wr(s + 0x12, 2, far)
        cpu.wr(PLAYER_LAYER, 2, layer)
        for k in range(3):
            cpu.wr(s + 0x18 + 4 * k, 4, place[k] & 0xFFFFFFFF)
            cpu.wr(s + 0x28 + 2 * k, 2, turn[k])
            cpu.wr(s + 0x30 + 2 * k, 2, scale[k])
        cpu.r[21] = 0x1F800000             # render_walk's $s5, the scratchpad
        cpu.r[23] = 0                      # its count: slot 0 alone
        cpu.r[29] = mipsrun.STACK - 0x100   # its frame, the stack arguments it lays
        cpu.pc = EFFECT_DRAWS
        del fogs[:]
        steps = 0
        while cpu.pc not in (MATRIX_SET, EFFECT_DRAWN):
            cpu.step()
            steps += 1
            if steps > 200000:
                raise RuntimeError("the effect's draw ran away")
        if cpu.pc != MATRIX_SET or len(fogs) != 1:
            raise RuntimeError(f"slot 0 with +8 {mode:#x} was not drawn, or asked the fog {len(fogs)} times")
        c = cpu.gc

        def nine(base):
            return [s16(c[base + k // 2] >> (16 * (k & 1))) for k in range(9)]
        rows.append([mode] + turn + scale + place + eye + view + [floor, second, far, layer]
                    + nine(0) + [s32(c[5]), s32(c[6]), s32(c[7])]
                    + nine(8) + nine(16) + [c[13] & 0xFFFFFFFF, c[14] & 0xFFFFFFFF, c[15] & 0xFFFFFFFF]
                    + list(fogs[0]) + [1])
    del cpu.hooks[VIEW_BITS_AT]
    del cpu.hooks[FOG_RANGE_SET]
    cpu.r[29] = mipsrun.STACK
    return rows


DRAW_TILE, DRAW_TMD_OBJECT, TILE_PRIMS = 0x8003BB04, 0x8003AB04, 0x80039D50
TILE_MODEL, TILE_OBJECT = 0x1F800010, 0x1F800024


def draw_tile_cases(cpu, rg, n=300):
    """draw_tile itself, its two ways to the primitives (draw_tmd_object,
    tile_prims) caught as they are asked: a cell's five bytes strewn, a place
    beside the eye and the view's byte, under a view
    laid by view_pose_set, a pitch either way, any yaw, a roll now and then. Each
    row: the five bytes, the place, the view's three angles, the object it asks (the one of the
    tile's model it left at 0x1f800024), the GTE's rotation (nine) and
    translation (three), its light matrix (nine), colour matrix (nine) and
    background (three), the fog's near and far, and 1."""
    import mipsrun
    rows, fogs, asked = [], [], []
    keep = {a: cpu.hooks.get(a) for a in (FOG_RANGE_SET, DRAW_TMD_OBJECT, TILE_PRIMS)}
    busy = cpu.rd(LEVEL_CHANGE_BUSY, 2)
    cell, place, model = SCRATCH, SCRATCH + 0x10, SCRATCH + 0x20
    cpu.hooks[FOG_RANGE_SET] = lambda c: fogs.append([c.r[4] & 0xFFFF, c.r[5] & 0xFFFF]) or 0
    for a in (DRAW_TMD_OBJECT, TILE_PRIMS):
        cpu.hooks[a] = lambda c: asked.append((c.rd(TILE_OBJECT, 4) - model - 0xC) // 28) or 0
    cpu.wr(LEVEL_CHANGE_BUSY, 2, 0)
    for _ in range(n):
        b = [rg.randrange(0xF0)] + [rg.randrange(256) for _ in range(4)]
        at = [rg.randrange(-0x6800, 0x6800) for _ in range(3)]
        for k in range(5):
            cpu.wr(cell + k, 1, b[k])
        for k in range(3):
            cpu.wr(place + 2 * k, 2, at[k] & 0xFFFF)
        view = [rg.choice((0, 0, rg.randrange(-0x400, 0x400))), rg.choice((0, rg.randrange(0x1000))), rg.choice((0, 0, 0, rg.randrange(-0x200, 0x200)))]
        _pos(cpu, model, [0, 0, 0, 0])
        for k, a in enumerate(view + [0]):
            cpu.wr(model + 0x10 + 2 * k, 2, a & 0xFFFF)
        call(cpu, VIEW_POSE_SET, model, model + 0x10)      # the view and its four quarter turns
        cpu.wr(TILE_MODEL, 4, model)
        fogs.clear()
        asked.clear()
        call(cpu, DRAW_TILE, cell, place, rg.randrange(256))
        assert len(fogs) == 1 and len(asked) == 1, (b, fogs, asked)
        c = cpu.gc

        def nine(base):
            return [s16(c[base + k // 2] >> (16 * (k & 1))) for k in range(9)]
        rows.append(b + at + view + asked + nine(0) + [s32(c[5]), s32(c[6]), s32(c[7])] + nine(8) + nine(16)
                    + [c[13] & 0xFFFFFFFF, c[14] & 0xFFFFFFFF, c[15] & 0xFFFFFFFF] + fogs[0] + [1])
    cpu.wr(LEVEL_CHANGE_BUSY, 2, busy)
    for a, f in keep.items():
        cpu.hooks.pop(a, None)
        if f:
            cpu.hooks[a] = f
    return rows


OBJECT_CHOSEN = 0x8003EEC4
POSE_ASKED = 0x8003EE60                # draw_model_plain, model_animate just answered


def effect_object_cases(cpu, rg, n=300):
    """Which of its model's TMD objects an effect is drawn as: render_walk's
    loop over slot 0 as in draw_matrix_cases, run on into draw_model_plain
    until it has chosen (0x8003eec4) -- the object header it keeps at
    0x1f800024 for +4 from 0x80, or for +4 under it the first object's
    vertices from model_animate (not 0 at 0x8003ee60: posed where the model
    has animations, its own where not). The models: every one of the bank's
    that holds a TMD, the multi-object ones (0x28..0x2a, 0x31, 0x33, 0x63,
    0x6d) the oftener; +4 any byte whose object the model has, and under
    0x80 on the three animated (0x51, 0x5a, 0x5b) an animation they have
    (past either the game reads on past its tables). Each row: the model,
    +4, the model's count of objects, the object drawn, 1 if through
    model_animate, and 1."""
    import anim
    import mipsrun
    import modelbank
    counts, anims = {}, {}
    for m in range(0x28, 0x6E):
        try:
            counts[m] = len(modelbank.load(m)[1])
            anims[m] = anim.load_bank(m).nanim
        except ValueError:
            pass
    models = sorted(counts)
    multi = [m for m in models if counts[m] > 1]
    posed = []
    cpu.watch[POSE_ASKED] = lambda c: posed.append(c.r[2])
    cpu.hooks[VIEW_BITS_AT] = lambda c: 0xFF
    cpu.hooks[FOG_RANGE_SET] = lambda c: 0
    rows = []
    while len(rows) < n:
        model = rg.choice(multi) if rg.randrange(2) else rg.choice(models)
        anim = rg.choice((0x80, 0x81, 0x82, 0x83, 0, 1, rg.randrange(256)))
        if anim >= 0x80 and (anim & 0x7F) >= counts[model]:
            continue
        if anim < 0x80 and anims[model] and anim >= anims[model]:
            continue                       # an animation it has not: model_animate reads on
        s = EFFECT_SLOTS
        for k in range(0x4C):
            cpu.wr(s + k, 1, 0)
        cpu.wr(s + 3, 1, model - 0x28)
        cpu.wr(s + 4, 1, anim)
        cpu.wr(s + 8, 1, 2)                # drawn wherever it is, the view not asked
        cpu.wr(s + 0x14, 2, rg.randrange(0x1000))
        for k in range(3):
            cpu.wr(s + 0x30 + 2 * k, 2, 0x1000)
        cpu.r[21] = 0x1F800000
        cpu.r[23] = 0
        cpu.r[29] = mipsrun.STACK - 0x100
        cpu.pc = EFFECT_DRAWS
        del posed[:]
        steps = 0
        while cpu.pc not in (OBJECT_CHOSEN, EFFECT_DRAWN):
            cpu.step()
            steps += 1
            if steps > 400000:
                raise RuntimeError("the effect's draw ran away")
        if cpu.pc != OBJECT_CHOSEN:
            raise RuntimeError(f"model {model:#x} was not drawn")
        through = 1 if anim < 0x80 and posed and posed[-1] != 0 else 0
        if through:
            k = 0                          # model_animate poses the first object
        else:
            tmd = cpu.rd(0x1F800010, 4)
            k = (cpu.rd(0x1F800024, 4) - tmd - 0xC) // 28
        rows.append([model, anim, counts[model], k, through, 1])
    del cpu.watch[POSE_ASKED]
    del cpu.hooks[VIEW_BITS_AT]
    del cpu.hooks[FOG_RANGE_SET]
    cpu.r[29] = mipsrun.STACK
    return rows


CREATURE_DRAWS, ACTOR_TABLE, ACTOR_STRIDE = 0x80040B9C, 0x80185DA8, 0x88
MODEL_TABLE = 0x801A92B0


def creature_draw_cases(cpu, rg, n=300):
    """render_walk's creature loop (0x80040b9c) over one creature, the game's
    own as far as draw_model_plain has its matrix in the GTE (0x8003ee00):
    a1's first awake creature whose model is in memory, its +0x28 flag 0x20
    set or not (drawn against identity_matrix with its angles zeroed, or the
    view's with +0x40, +0x42 + 0x800 and +0x44), its angles any halfwords,
    its scale +0x48..+0x4c the kinds' or any up to two, its place within
    0x4000 of an eye anywhere and a view strewn as in draw_matrix_cases,
    view_bits_at answering every bit -- over a1 afresh, the cases before
    having left the creatures' table as they needed it -- and its floor +3,
    second class +0x14 and how far +0x16 strewn (+3 not 0, which masks the
    view's bits and is never drawn), half the places in the cells
    whose two floors' classes differ, fog_range_set stood in for. Each row:
    1 for the flag, the three angles, the scale, the place, the eye, the
    view's pitch, yaw and roll, +3, +0x14, +0x16, the GTE's rotation (nine)
    and translation (three), its light matrix (nine), colour matrix (nine)
    and background (three), the near and far fog_range_set was handed, and
    1."""
    import mipsrun
    # the snapshot as it was: the cases before this one leave the creatures'
    # table as they need it
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    slot = None
    for k in range(200):
        a = ACTOR_TABLE + ACTOR_STRIDE * k
        if cpu.rd(a + 9, 1) == 1 and cpu.rd(MODEL_TABLE + 4 * (cpu.rd(a + 1, 1) + 0x80), 4):
            slot = a
            break
    if slot is None:
        return []
    keep = bytes(cpu.rd(slot + i, 1) for i in range(ACTOR_STRIDE))
    fogs = []

    def fog(c):
        fogs.append((c.r[4] & 0xFFFF, c.r[5] & 0xFFFF))
        return 0
    cpu.hooks[VIEW_BITS_AT] = lambda c: 0xFF
    cpu.hooks[FOG_RANGE_SET] = fog
    marked = [(cx, cz) for cz in range(80) for cx in range(80)
              if (cpu.rd(LEVEL_GRID + cz * 800 + cx * 10 + 4, 1) ^ cpu.rd(LEVEL_GRID + cz * 800 + cx * 10 + 9, 1))
              & 0x3F]
    rows = []
    for _ in range(n):
        for i, b in enumerate(keep):
            cpu.wr(slot + i, 1, b)
        flag = rg.randrange(2)
        eye = [rg.randrange(0, GRID_EDGE), rg.randrange(-0x6000, 0x1000), rg.randrange(0, GRID_EDGE)]
        view = [rg.choice((0, 0x100, -0x100, rg.randrange(-0x400, 0x400))),
                rg.randrange(0x1000), rg.choice((0, 0, 0, rg.randrange(-0x200, 0x200)))]
        _pos(cpu, SCRATCH, eye + [0])
        for k, v in enumerate(view + [0]):
            cpu.wr(SCRATCH + 0x10 + 2 * k, 2, v & 0xFFFF)
        call(cpu, VIEW_POSE_SET, SCRATCH, SCRATCH + 0x10)
        turn = [rg.choice((0, 0x400, 0x800, rg.randrange(0x1000), rg.randrange(0x10000)))
                for _k in range(3)]
        scale = [rg.choice((0x1000, 0x1400, 0x1800, 0x1C00, rg.randrange(0x100, 0x2000)))] * 3
        if rg.randrange(4) == 0:
            scale = [rg.randrange(0x100, 0x2000) for _k in range(3)]
        place = [eye[k] + rg.randrange(-0x4000, 0x4000) for k in range(3)]
        if marked and rg.randrange(2) == 0:    # a cell whose floors differ, the eye near it
            cx, cz = rg.choice(marked)
            place[0], place[2] = (cx << 11) + rg.randrange(0x800), (cz << 11) + rg.randrange(0x800)
            eye[0] = max(0, min(GRID_EDGE - 1, place[0] + rg.randrange(-0x3000, 0x3000)))
            eye[2] = max(0, min(GRID_EDGE - 1, place[2] + rg.randrange(-0x3000, 0x3000)))
            _pos(cpu, SCRATCH, eye + [0])
            call(cpu, VIEW_POSE_SET, SCRATCH, SCRATCH + 0x10)
        place[0] = max(0, min(GRID_EDGE - 1, place[0]))
        place[2] = max(0, min(GRID_EDGE - 1, place[2]))
        floor = rg.choice((2, 2, 1, rg.randrange(1, 256)))   # +3 masks the view's bits: 0 is never drawn
        second = rg.choice((0x3E, 0x37, 0x3B, 0x32, 0xFF, rg.randrange(64)))
        far = rg.choice((0x800, 0x800, 0x1000, 0, rg.randrange(0x10000)))
        cpu.wr(slot + 3, 1, floor)
        cpu.wr(slot + 0x14, 1, second)
        cpu.wr(slot + 0x16, 2, far)
        cpu.wr(slot + 0x28, 4, (cpu.rd(slot + 0x28, 4) & ~0x2023) | (0x20 if flag else 0))
        for k in range(3):
            cpu.wr(slot + 0x2C + 4 * k, 4, place[k] & 0xFFFFFFFF)
            cpu.wr(slot + 0x40 + 2 * k, 2, turn[k])
            cpu.wr(slot + 0x48 + 2 * k, 2, scale[k])
        cpu.r[16] = slot + 3               # render_walk's $s0, $s2, $s3 and $s4 in its loop
        cpu.r[18] = slot
        cpu.r[19] = slot + 0x2C
        cpu.r[20] = 1
        cpu.r[21] = 0x1F800000
        cpu.r[23] = 0                      # its count: this creature alone
        cpu.r[29] = mipsrun.STACK - 0x100
        cpu.pc = CREATURE_DRAWS
        del fogs[:]
        steps = 0
        while cpu.pc != MATRIX_SET:
            cpu.step()
            steps += 1
            if steps > 200000 or cpu.pc == 0x80040DB0:
                raise RuntimeError("the creature was not drawn")
        c = cpu.gc

        def nine(base):
            return [s16(c[base + k // 2] >> (16 * (k & 1))) for k in range(9)]
        rows.append([flag] + turn + scale + place + eye + view + [floor, second, far]
                    + nine(0) + [s32(c[5]), s32(c[6]), s32(c[7])]
                    + nine(8) + nine(16) + [c[13] & 0xFFFFFFFF, c[14] & 0xFFFFFFFF, c[15] & 0xFFFFFFFF]
                    + list(fogs[0]) + [1])
    for i, b in enumerate(keep):
        cpu.wr(slot + i, 1, b)
    del cpu.hooks[VIEW_BITS_AT]
    del cpu.hooks[FOG_RANGE_SET]
    cpu.r[29] = mipsrun.STACK
    return rows


COMPASS_AT, COMPASS_END, COMPASS_STYLE, COMPASS_YAWS = 0x80042438, 0x80042518, 0x801B25DE, 0x80081C3A
VIEW_ANGLES = 0x801AEC5C


def compass_cases(cpu, rg, n=300):
    """render_frame's spring for the compass ball (0x80042438..0x80042518),
    the game's own stretch: the style 1 or 2 (its record the first or the
    second of the two, 0x24 apart), the velocity at $gp+0xd8, the record's
    yaw and the view's yaw (0x801aec5e) strewn -- the velocity small, large
    and either sign. Each row: the style, the velocity, the ball's yaw, the
    view's yaw, the velocity after, the yaw it writes to its record, and
    1."""
    import mipsrun
    rows = []
    for _ in range(n):
        style = rg.choice((1, 2))
        vel = rg.choice((0, 1, -1, 7, -7, 8, -8, rg.randrange(-0x400, 0x400), rg.randrange(-0x40000, 0x40000)))
        yaw = rg.choice((0, 0x800, 0xFFF, rg.randrange(0x1000), rg.randrange(0x10000)))
        view = rg.choice((0, 0x800, rg.randrange(0x1000), (yaw + rg.randrange(-0x20, 0x20)) & 0xFFFF))
        cpu.wr(COMPASS_STYLE, 1, style)
        cpu.wr(mipsrun.GP + 0xD8, 4, vel & 0xFFFFFFFF)
        cpu.wr(COMPASS_YAWS + 36 * (style - 1), 2, yaw)
        cpu.wr(VIEW_ANGLES + 2, 2, view)
        cpu.wr(VIEW_ANGLES, 2, rg.randrange(0x1000))
        cpu.r[29] = mipsrun.STACK - 0x100
        cpu.pc = COMPASS_AT
        steps = 0
        while cpu.pc != COMPASS_END:
            cpu.step()
            steps += 1
            if steps > 5000:
                raise RuntimeError("the compass's spring ran away")
        rows.append([style, vel, yaw, view, s32(cpu.rd(mipsrun.GP + 0xD8, 4)),
                     cpu.rd(COMPASS_YAWS + 36 * (style - 1), 2), 1])
    cpu.r[29] = mipsrun.STACK
    return rows


DRAW_HELD, HELD_SET, SWING_CLOCK, HELD_RECORD = 0x8003DF50, 0x8003E128, 0x801B25A4, 0x801B2594


def held_cases(cpu, rg, n=300):
    """draw_held_item (0x8003df50), the game's own as far as the hand's matrix
    is in the GTE (0x8003e128): the swing clock 0, held_item_record pointed
    at a record laid at scratch whose angles +0x3c..+0x40 (any halfwords)
    and place +0x34..+0x38 (either sign) are strewn, fog_range_set stood in
    for. Each row: the three angles, the place, the GTE's rotation (nine)
    and translation (three), and 1."""
    import mipsrun
    rec = SCRATCH + 0xC00
    cpu.hooks[FOG_RANGE_SET] = lambda c: 0
    rows = []
    for _ in range(n):
        ang = [rg.choice((0, 0x400, 0x800, 0xC00, rg.randrange(0x1000), rg.randrange(0x10000)))
               for _k in range(3)]
        place = [rg.choice((0, rg.randrange(-0x400, 0x400), rg.randrange(-0x8000, 0x8000))) for _k in range(3)]
        for k in range(3):
            cpu.wr(rec + 0x3C + 2 * k, 2, ang[k])
            cpu.wr(rec + 0x34 + 2 * k, 2, place[k] & 0xFFFF)
        cpu.wr(HELD_RECORD, 4, rec)
        cpu.wr(SWING_CLOCK, 2, 0)
        cpu.r[29] = mipsrun.STACK
        cpu.r[31] = mipsrun.RETURN
        cpu.pc = DRAW_HELD
        steps = 0
        while cpu.pc != HELD_SET:
            cpu.step()
            steps += 1
            if steps > 20000:
                raise RuntimeError("draw_held_item ran away")
        c = cpu.gc
        rot = [s16(c[k // 2] >> (16 * (k & 1))) for k in range(9)]
        rows.append(ang + place + rot + [s32(c[5]), s32(c[6]), s32(c[7]), 1])
    del cpu.hooks[FOG_RANGE_SET]
    cpu.r[29] = mipsrun.STACK
    return rows


MESSAGE_TICK, MESSAGE_RING, MESSAGE_AMOUNTS, MESSAGE_SPRITES = 0x80041F9C, 0x801AEAED, 0x801AEAD8, 0x80081928


def message_cases(cpu, rg, n=600):
    """message_tick (0x80041f9c), the game's own: its state (0..3), the ring's
    eight codes (0xff empty, the gold's 0x19, a run of one code), the take,
    the hold and the brightness about their edges, the eight amounts and the
    six sprites' +0, u and v strewn -- the digits' v their 238, which
    nothing writes. Each row: the state, the take, the hold, the brightness,
    the ring, the amounts, the sprites' +0, u and v; then after the call the
    state, the take, the hold, the brightness, the ring and the sprites' +0,
    u and v; and 1."""
    rows = []
    for _ in range(n):
        state = rg.choice((0, 0, 1, 2, 3, 3))
        code = rg.choice((0x19, rg.randrange(0x24), rg.randrange(0x24)))
        ring = [rg.choice((0xFF, 0xFF, code, code, 0x19, rg.randrange(0x24))) for _k in range(8)]
        take = rg.randrange(8)
        hold = rg.choice((0, 1, 2, 0xF, rg.randrange(256)))
        bright = rg.choice((0, 0x14, 0x50, 0x64, 0x78, rg.randrange(256)))
        amounts = [rg.choice((0, 1, 99, 999, 9999, rg.randrange(0x10000))) for _k in range(8)]
        spr = [[rg.randrange(256), rg.randrange(256), 238 if 2 <= i else rg.randrange(256)] for i in range(6)]
        cpu.wr(0x801AEAF7, 1, state)
        cpu.wr(0x801AEAF5, 1, take)
        cpu.wr(0x801AEAF8, 1, hold)
        cpu.wr(0x801AEAF9, 1, bright)
        for k in range(8):
            cpu.wr(MESSAGE_RING + k, 1, ring[k])
            cpu.wr(MESSAGE_AMOUNTS + 2 * k, 2, amounts[k])
        for i in range(6):
            o = MESSAGE_SPRITES + 0x14 * i
            cpu.wr(o, 1, spr[i][0])
            cpu.wr(o + 2, 1, spr[i][1])
            cpu.wr(o + 3, 1, spr[i][2])
        call(cpu, MESSAGE_TICK)
        after = [cpu.rd(0x801AEAF7, 1), cpu.rd(0x801AEAF5, 1), cpu.rd(0x801AEAF8, 1), cpu.rd(0x801AEAF9, 1)]
        after += [cpu.rd(MESSAGE_RING + k, 1) for k in range(8)]
        for i in range(6):
            o = MESSAGE_SPRITES + 0x14 * i
            after += [cpu.rd(o, 1), cpu.rd(o + 2, 1), cpu.rd(o + 3, 1)]
        rows.append([state, take, hold, bright] + ring + amounts + [b for s in spr for b in s] + after + [1])
    return rows


PLAYER_LOOK, BUTTONS = 0x8002F5C0, 0x801B265C
BIND_LEFT, BIND_RIGHT, BIND_LOOK_A, BIND_LOOK_B = 0x8008186C, 0x8008186E, 0x8008187A, 0x8008187E
TURN_MAX, TURN_RATE, FACING, PITCH, PITCH_RATE = 0x801B2668, 0x801B264C, 0x801B2612, 0x801B2610, 0x801B264E


def look_cases(cpu, rg, n=600):
    """player_look (0x8002f5c0), the game's own: which of left, right,
    look_a and look_b are held (the buttons word made of a1's own binds),
    frame_caps' turn cap, the turn's rate, the facing, the pitch (about its
    0x2bc and level) and the pitch's rate strewn. Each row: the four held, the
    cap, the rate, the facing, the pitch, the pitch's rate; then the facing,
    the rate, the pitch and the pitch's rate after; and 1."""
    binds = [cpu.rd(a, 2) for a in (BIND_LEFT, BIND_RIGHT, BIND_LOOK_A, BIND_LOOK_B)]
    rows = []
    for _ in range(n):
        held = [rg.randrange(2) if rg.randrange(3) else 0 for _k in range(4)]
        cap = rg.choice((0x10, 0x18, 0x20, 0x30, rg.randrange(0x100)))
        rate = rg.choice((0, cap, -cap, cap >> 2, rg.randrange(-cap - 8, cap + 9)))
        face = rg.randrange(0x1000)
        pitch = rg.choice((0, 0x2BC, 0xD44, 0x2B0, 0xD50, 4, 0xFFC, rg.randrange(-0x2BC, 0x2BD) & 0xFFF))
        prate = rg.choice((0, 0x20, -0x20, 3, -3, rg.randrange(-0x24, 0x25)))
        btn = 0
        for k in range(4):
            if held[k]:
                btn |= binds[k]
        cpu.wr(BUTTONS, 2, btn)
        cpu.wr(TURN_MAX, 4, cap)
        cpu.wr(TURN_RATE, 2, rate & 0xFFFF)
        cpu.wr(FACING, 2, face)
        cpu.wr(PITCH, 2, pitch)
        cpu.wr(PITCH_RATE, 2, prate & 0xFFFF)
        call(cpu, PLAYER_LOOK)
        rows.append(held + [cap, rate, face, pitch, prate, cpu.rd(FACING, 2), s16(cpu.rd(TURN_RATE, 2)),
                            cpu.rd(PITCH, 2), s16(cpu.rd(PITCH_RATE, 2)), 1])
    return rows


VEC_ROTATE = 0x800168A8


def vec_rotate_cases(cpu, rg, n=600):
    """vec_rotate (0x800168a8), the game's own: matrix_from_angles of three
    halfwords, then what the symbols call ApplyMatrixLV (0x80074840) -- which
    loads its vector as VXY0 and VZ0, three halfwords, and stores MAC1..3 as
    words -- the angles the quarter turns or any, the vector's halfwords
    small, large and either sign. Each row: the three angles, the vector,
    the three words it wrote, and 1."""
    rows = []
    for _ in range(n):
        ang = [rg.choice((0, 0x400, 0x800, 0xC00, rg.randrange(0x1000), rg.randrange(0x10000)))
               for _k in range(3)]
        vec = [rg.choice((0, 1, -1, rg.randrange(-0x400, 0x400), rg.randrange(-0x2000, 0x2000),
                          rg.randrange(-0x8000, 0x8000), 0x7FFF, -0x8000))
               for _k in range(3)]
        for k in range(3):
            cpu.wr(SCRATCH + 0x100 + 2 * k, 2, ang[k])
            cpu.wr(SCRATCH + 0x110 + 2 * k, 2, vec[k] & 0xFFFF)
        call(cpu, VEC_ROTATE, SCRATCH + 0x100, SCRATCH + 0x110, SCRATCH + 0x120)
        rows.append(ang + vec + [s32(cpu.rd(SCRATCH + 0x120 + 4 * k, 4)) for k in range(3)] + [1])
    return rows


ACTOR_TAKE_HIT, DAMAGE_MADE, ENTITY_TABLE = 0x8004C668, 0x8004C970, 0x8018C7E8


def creature_damage_cases(cpu, rg, n=400):
    """actor_take_hit (0x8004c668), the game's own as far as its damage is
    made (0x8004c970, before the level's hook is handed it at sp+0x30): a1's
    first awake creature hit, the stat, the eight attacks (most 0), the
    strength and its kind's eight defences (+0x20..+0x2e) strewn, the sum's
    cap and the meter's 5000 among them. Each row: the stat, the eight
    attacks, the eight defences, the strength, the damage, and 1."""
    import mipsrun
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    slot = None
    for k in range(200):
        a = ACTOR_TABLE + ACTOR_STRIDE * k
        if cpu.rd(a + 9, 1) == 1 and cpu.rd(a, 1) == 1 and cpu.rd(a + 1, 1) not in (0x6E, 1, 2, 0x1D, 0x16):
            slot = k
            break
    if slot is None:
        return []
    a = ACTOR_TABLE + ACTOR_STRIDE * slot
    kind = cpu.rd(a + 2, 1)
    pt = SCRATCH + 0x300
    for i in range(3):
        cpu.wr(pt + 4 * i, 4, cpu.rd(a + 0x2C + 4 * i, 4))
    rows = []
    for _ in range(n):
        stat = rg.choice((0, 20, 50, 99, rg.randrange(0x100)))
        attacks = [rg.choice((0, 0, 0, rg.randrange(1, 40), rg.randrange(0x100))) for _k in range(8)]
        defence = [rg.choice((0, 1, 50, 200, rg.randrange(0x100), rg.randrange(0x400))) for _k in range(8)]
        strength = rg.choice((5000, 5000, 0, 2500, rg.randrange(5001), rg.randrange(0x10000)))
        for i in range(8):
            cpu.wr(ENTITY_TABLE + 120 * kind + 0x20 + 2 * i, 2, defence[i])
        args = [slot, stat, attacks[0], attacks[1]] + attacks[2:] + [strength, 0, 0, pt]
        sp = mipsrun.STACK - 0x100
        for i, v in enumerate(args[4:]):
            cpu.wr(sp + 0x10 + 4 * i, 4, v & 0xFFFFFFFF)
        cpu.r[4], cpu.r[5], cpu.r[6], cpu.r[7] = args[0], args[1], args[2], args[3]
        cpu.r[29] = sp
        cpu.r[31] = mipsrun.RETURN
        cpu.pc = ACTOR_TAKE_HIT
        steps = 0
        while cpu.pc != DAMAGE_MADE:
            cpu.step()
            steps += 1
            if steps > 20000 or cpu.pc == mipsrun.RETURN:
                raise RuntimeError("actor_take_hit made no damage")
        rows.append([stat] + attacks + defence + [strength, s32(cpu.rd(cpu.r[29] + 0x30, 4)), 1])
    return rows


KNOCK_AT, KNOCK_END = 0x8004CCFC, 0x8004CE70


def knock_cases(cpu, rg, n=400):
    """actor_take_hit's push (0x8004ccfc..0x8004ce70), the game's own stretch
    over a creature laid at scratch: the weight (its kind's +2, under 0xf0
    to push), the damage at sp+0x30, the point the blow came from and the
    creature's place and height strewn, its +0x28 without 0x10 (no leader).
    Each row: the damage, the weight, the point, the place, the height, 1 if
    it pushed, the push at +0x50..+0x54 (0 when not), and 1."""
    import mipsrun
    rows = []
    act = SCRATCH + 0x400
    pt = SCRATCH + 0x4A0
    for _ in range(n):
        dmg = rg.choice((0, 1, 50, 200, 0x7FFF, rg.randrange(0x800), rg.randrange(0x10000)))
        weight = rg.choice((1, 0x10, 0x40, 0xEF, 0xF0, 0xFF, rg.randrange(1, 0x100)))
        place = [rg.randrange(-0x40000, 0x40000), rg.randrange(-0x8000, 0x1000), rg.randrange(-0x40000, 0x40000)]
        point = [place[k] + rg.randrange(-0x2000, 0x2000) for k in range(3)]
        height = rg.choice((0, 0x400, 0x800, rg.randrange(0x1000)))
        for k in range(3):
            cpu.wr(act + 0x2C + 4 * k, 4, place[k] & 0xFFFFFFFF)
            cpu.wr(pt + 4 * k, 4, point[k] & 0xFFFFFFFF)
            cpu.wr(act + 0x50 + 2 * k, 2, 0)
        cpu.wr(act + 0x1E, 2, height)
        cpu.wr(act + 0x28, 4, 0)
        sp = mipsrun.STACK - 0x200
        cpu.wr(sp + 0x30, 4, dmg)
        cpu.wr(sp + 0x60, 4, pt)
        cpu.r[16] = weight                 # $s0, the weight
        cpu.r[18] = act                    # $s2, the creature
        cpu.r[29] = sp
        cpu.pc = KNOCK_AT
        steps = 0
        while cpu.pc != KNOCK_END:
            cpu.step()
            steps += 1
            if steps > 20000:
                raise RuntimeError("the push ran away")
        pushed = 1 if weight < 0xF0 else 0
        rows.append([dmg, weight] + point + place + [height, pushed]
                    + [s16(cpu.rd(act + 0x50 + 2 * k, 2)) for k in range(3)] + [1])
    cpu.r[29] = mipsrun.STACK
    return rows


FALL_AT, APPLY_DAMAGE = 0x8002EF80, 0x8002A6F4


def fall_cases(cpu, rg):
    """player_vertical's fall damage (0x8002ef80), the game's own stretch: the
    landing's velocity in $v1 -- every one from 0x1e0, where it starts to
    hurt, to 0x7fff, a halfword's most -- to the damage it hands apply_damage
    (stood in for, its a1). Each row: the velocity, the damage, and 1."""
    import mipsrun
    got = []
    cpu.hooks[APPLY_DAMAGE] = lambda c: got.append(mipsrun.s32(c.r[5]))
    rows = []
    vels = list(range(0x1E0, 0x400)) + list(range(0x400, 0x8000, 0x3B)) + [0x7FFF]
    for v in vels:
        del got[:]
        cpu.r[3] = v
        cpu.r[29] = mipsrun.STACK
        cpu.r[31] = mipsrun.RETURN
        cpu.pc = FALL_AT
        steps = 0
        while not got:
            cpu.step()
            steps += 1
            if steps > 200:
                raise RuntimeError("the fall's damage ran away")
        rows.append([v, got[0], 1])
    del cpu.hooks[APPLY_DAMAGE]
    return rows


CAMERA_POSE, PLAYER_BOB, PLAYER_CROUCH, PLAYER_VIEW = 0x8002B330, 0x801B2650, 0x801B2654, 0x801B2608


def pose_cases(cpu, rg, n=300):
    """camera_pose (0x8002b330), the game's own: the player's place, its bob
    and crouch (signed halfwords) and the view's three angles (0x801b2608)
    strewn. Each
    row: the place, the bob, the crouch, the angles, the eye and the angles
    it wrote, and 1."""
    rows = []
    for _ in range(n):
        place = [rg.randrange(-0x40000, 0x40000), rg.randrange(-0x10000, 0x1000), rg.randrange(-0x40000, 0x40000)]
        bob = rg.choice((0, rg.randrange(-0x40, 0x40), rg.randrange(-0x8000, 0x8000)))
        crouch = rg.choice((0, rg.randrange(0, 0x200), rg.randrange(-0x8000, 0x8000)))
        ang = [rg.randrange(0x10000) for _k in range(3)]
        for k in range(3):
            cpu.wr(PLAYER_POS + 4 * k, 4, place[k] & 0xFFFFFFFF)
            cpu.wr(PLAYER_VIEW + 2 * k, 2, ang[k])
        cpu.wr(PLAYER_BOB, 2, bob & 0xFFFF)
        cpu.wr(PLAYER_CROUCH, 2, crouch & 0xFFFF)
        call(cpu, CAMERA_POSE, SCRATCH + 0x500, SCRATCH + 0x520)
        rows.append(place + [bob, crouch] + ang + [s32(cpu.rd(SCRATCH + 0x500 + 4 * k, 4)) for k in range(3)]
                    + [cpu.rd(SCRATCH + 0x520 + 2 * k, 2) for k in range(3)] + [1])
    return rows


ACTOR_CLOCK, CLOCK_LOOP, CLOCK_PASSED = 0x8004DB3C, 0x8004DB08, 0x8004DB98


def clock_cases(cpu, rg, n=300):
    """The creatures' clock, the game's own three: actor_clock (0x8004db3c) and
    its wrapping twin (0x8004db08) over a creature laid at scratch -- its
    clock +0x18 and a rate either side, the limits among them -- and
    actor_clock_passed (0x8004db98) over a clock, its step +0x66 and a time.
    Each row: which (0 actor_clock, 1 the twin, 2 passed), the clock, the
    rate or the step, the time (passed only), the clock and the step after
    (or the answer), and 1."""
    act = SCRATCH + 0x600
    rows = []
    for _ in range(n):
        for which in (0, 1, 2):
            clock = rg.choice((0, 0xFFF, 0x800, rg.randrange(0x1000), rg.randrange(0x10000)))
            if which < 2:
                rate = rg.choice((0, 1, -1, 0x40, -0x40, 0x7FFF, -0x8000, rg.randrange(-0x200, 0x200),
                                  rg.randrange(-0x8000, 0x8000)))
                cpu.wr(act + 0x18, 2, clock)
                call(cpu, ACTOR_CLOCK if which == 0 else CLOCK_LOOP, act, rate & 0xFFFFFFFF)
                rows.append([which, clock, rate, 0, cpu.rd(act + 0x18, 2), cpu.rd(act + 0x66, 2), 1])
            else:
                clock = clock & 0xFFF
                step = rg.choice((0, 1, 0x40, 0x100, rg.randrange(0x800), 0x8000, rg.randrange(0x10000)))
                t = rg.choice((clock, clock - 1, clock - step, clock - step - 1, rg.randrange(0x1000)))
                t &= 0xFFFF
                cpu.wr(act + 0x18, 2, clock)
                cpu.wr(act + 0x66, 2, step)
                rows.append([which, clock, step, t, call(cpu, CLOCK_PASSED, act, t), 0, 1])
    return rows


PROBE_AT, PROBE_END = 0x8002DBD8, 0x8002DCB4


def probe_cases(cpu, rg, n=400):
    """held_item_tick's probe step (0x8002dbd8..0x8002dcb4), the game's own
    stretch: the weapon record's reach +0x1a, the player's pitch and facing
    strewn -- the record laid at scratch as $s3. Each row: the pitch, the
    facing, the reach, the quarter step it keeps at sp+0x58..+0x60, and 1."""
    import mipsrun
    rec = SCRATCH + 0x700
    rows = []
    for _ in range(n):
        pitch = rg.choice((0, 0x2BC, 0xD44, rg.randrange(-0x2BC, 0x2BD) & 0xFFF, rg.randrange(0x1000)))
        facing = rg.choice((0, 0x400, 0x800, 0xC00, rg.randrange(0x1000)))
        reach = rg.choice((0x400, 0x600, 0x800, 0xA00, 0xE10, rg.randrange(0x100, 0xE10), rg.randrange(0x1000)))
        cpu.wr(rec + 0x1A, 2, reach)
        cpu.wr(PITCH, 2, pitch)
        cpu.wr(FACING, 2, facing)
        sp = mipsrun.STACK - 0x200
        cpu.r[19] = rec                    # $s3, the weapon's record
        cpu.r[29] = sp
        cpu.pc = PROBE_AT
        steps = 0
        while cpu.pc != PROBE_END:
            cpu.step()
            steps += 1
            if steps > 5000:
                raise RuntimeError("the probe ran away")
        rows.append([pitch, facing, reach] + [s32(cpu.rd(sp + 0x58 + 4 * k, 4)) for k in range(3)] + [1])
    cpu.r[29] = mipsrun.STACK
    return rows


STRIKE_END = 0x8002DDB8


def strike_cases(rg, n=600):
    """held_item_tick's blow from the probe on (0x8002dbd8..0x8002ddb8), the
    game's own with its own actor_spot_taken, on a machine of its own: up to
    five creatures strewn before the player -- up or not, dying or not, parts
    with a lift -- each kind's two arcs (+0x16, +0x18), the weapon's reach,
    the pitch, the facing and the view's yaw; actor_take_hit logged. Each
    row: the player's three, the pitch, the facing, the view's yaw, the
    reach, the count and eleven numbers a creature -- slot, +9, +0xe, flags,
    +0x26, x, y, z, radius, height, yaw -- and its arcs' two; the slot
    struck or -1, and 1."""
    import mipsrun
    import movement
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    for k in range(200):
        cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * k + 9, 1, 0)
    cpu.wr(SKIP_MASK, 1, 0)
    cpu.wr(CURRENT_ACTOR, 4, 0)
    cpu.wr(CURRENT_INDEX, 4, 200)
    rec = SCRATCH + 0x700
    met = []
    cpu.hooks[ACTOR_TAKE_HIT] = lambda c: met.append(c.r[4] & 0xFFFF)
    rows = []
    while len(rows) < n:
        p = [rg.randrange(0x4000, 0x24000), -rg.randrange(0x4000), rg.randrange(0x4000, 0x24000)]
        facing = rg.randrange(0x1000)
        pitch = rg.choice((0, 0, 0x100, 0xF00, rg.randrange(-0x2BC, 0x2BD) & 0xFFF))
        view = facing if rg.random() < 0.8 else rg.randrange(0x1000)
        reach = rg.choice((0x400, 0x600, 0x800, 0xA00, 0xE10, rg.randrange(0x100, 0xE10)))
        slots = sorted(rg.sample(range(200), rg.randrange(1, 6)))
        flat = []
        for i, k in enumerate(slots):
            a = ACTOR_TABLE + ACTOR_STRIDE * k
            # before the player, now and then to the side or behind
            turn = (facing + rg.choice((0, 0, rg.randrange(-0x200, 0x200), rg.randrange(0x1000)))) & 0xFFF
            far = rg.randrange(0x100, 0xE00)
            x = p[0] + ((-movement.game_sin(turn) * far) >> 12) + rg.randrange(-0x100, 0x100)
            z = p[2] + ((movement.game_cos(turn) * far) >> 12) + rg.randrange(-0x100, 0x100)
            c = [k, rg.choice((1, 1, 1, 0)), rg.choice((0, 0, 0, 3)), rg.choice((0, 0, 0, 0x10)),
                 rg.randrange(-0x400, 0x400), x, p[1] + rg.randrange(-0x700, 0x700), z,
                 rg.choice((0x100, 0x200, 0x320, 0x500)), rg.choice((0x400, 0x800, 0xC00)), rg.randrange(0x1000)]
            arcs = [rg.choice((0x100, 0x200, 0x400, 0x800)), rg.choice((0x800, 0x800, 0x400, 0x200))]
            for off, w, v in ((9, 1, c[1]), (0xE, 1, c[2]), (0x28, 4, c[3]), (0x26, 2, c[4]), (0x2C, 4, c[5]),
                              (0x30, 4, c[6]), (0x34, 4, c[7]), (0x1C, 2, c[8]), (0x1E, 2, c[9]), (0x42, 2, c[10]),
                              (0x22, 2, 0xFFFF), (2, 1, 0x60 + i), (1, 1, 0x30)):
                cpu.wr(a + off, w, v & ((1 << 8 * w) - 1))
            cpu.wr(ENTITY_TABLE + 120 * (0x60 + i) + 0x16, 2, arcs[0])
            cpu.wr(ENTITY_TABLE + 120 * (0x60 + i) + 0x18, 2, arcs[1])
            flat += c + arcs
        for i, v in enumerate(p):
            cpu.wr(PLAYER_POS + 4 * i, 4, v & 0xFFFFFFFF)
        cpu.wr(rec + 0x1A, 2, reach)
        cpu.wr(PITCH, 2, pitch)
        cpu.wr(FACING, 2, facing)
        cpu.wr(0x801B260A, 2, view)
        del met[:]
        sp = mipsrun.STACK - 0x200
        cpu.r[19], cpu.r[29], cpu.pc = rec, sp, PROBE_AT
        steps = 0
        while cpu.pc != STRIKE_END:
            cpu.step()
            steps += 1
            if steps > 400000:
                raise RuntimeError("the blow ran away")
        for k in slots:
            cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * k + 9, 1, 0)
        if not met and rg.random() < 0.6:
            continue
        rows.append(p + [pitch, facing, view, reach, len(slots)] + flat + [met[0] if met else -1, 1])
    return rows


GIVE_POINT = 0x8005BE28


def give_point_cases(cpu, rg, n=400):
    """object_give_point (0x8005be28), the game's own: the offset (x, y, z),
    the pitch, the facing, dy and dz and the player's place strewn -- the
    offsets object_give hands it (0, 0x1f4, 0x5dc and -0x1f4, 0x1f4, 0) and
    any, the sums within a halfword as the routine keeps them. Each row:
    x, y, z, the pitch, the facing, dy, dz, the player's place, the point it
    wrote, and 1."""
    rows = []
    for _ in range(n):
        off = rg.choice(([0, 0x1F4, 0x5DC], [-0x1F4, 0x1F4, 0],
                         [rg.randrange(-0x800, 0x800), rg.randrange(-0x800, 0x800), rg.randrange(-0x800, 0x800)]))
        dy, dz = rg.randrange(-0x400, 0x400), rg.randrange(-0x400, 0x400)
        pitch = rg.choice((0, 0xFFF, rg.randrange(0x1000)))
        facing = rg.randrange(0x1000)
        place = [rg.randrange(-0x40000, 0x40000), rg.randrange(-0x10000, 0x1000), rg.randrange(-0x40000, 0x40000)]
        for k in range(3):
            cpu.wr(PLAYER_POS + 4 * k, 4, place[k] & 0xFFFFFFFF)
        out = SCRATCH + 0x800 + 0x40
        call(cpu, GIVE_POINT, off[0], off[1], off[2], pitch, facing, dy, dz, out)
        rows.append(off + [pitch, facing, dy, dz] + place + [s32(cpu.rd(out + 4 * k, 4)) for k in range(3)] + [1])
    return rows


KEY_TEST = 0x80046608


def key_test_cases(cpu, rg, n=600):
    """key_test (0x80046608), the game's own: an object record laid at scratch,
    its opcode +4 any (the doors', chests', seals' and pedestals' among them),
    its state +8 0 or not, its lock +0x38 (a key's number, 0xfe, 0xff or any)
    and the key strewn. Each row: the opcode, the state, the lock, the key,
    the answer, the lock after, and 1."""
    rec = SCRATCH + 0x880
    rows = []
    for _ in range(n):
        op = rg.choice((0, 1, 2, 5, 6, 7, 8, 9, 0xF, 0x11, 0x12, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B, 0xA7,
                        0xFF, rg.randrange(256)))
        state = rg.choice((0, 0, 1, rg.randrange(0x10000)))
        key = rg.randrange(0x20)
        lock = rg.choice((key, key, 0xFE, 0xFF, rg.randrange(256)))
        cpu.wr(rec + 4, 1, op)
        cpu.wr(rec + 8, 2, state)
        cpu.wr(rec + 0x38, 1, lock)
        answer = call(cpu, KEY_TEST, rec, key)
        rows.append([op, state, lock, key, answer, cpu.rd(rec + 0x38, 1), 1])
    return rows


MAP_WALK_AT, MAP_WALK_END, MAP_WALKED = 0x80031010, 0x80031118, 0x801B594C
LEVEL_CHANGE_BUSY, LEVEL_CHANGE_PHASE = 0x8018FAD4, 0x8018FAD6


def map_walk_cases(cpu, rg, n=600):
    """player_controller's mark of the cell walked (0x80031010..0x80031118),
    the game's own stretch: level_change_busy and its phase (0 and 1 and the
    phases the gate names among them) and the player's place strewn over the
    level's grid and, one in three, up to eight cells past it west and south,
    where the byte is map_seen_bits' that lie before the table; both cleared
    first. Each row: busy, the phase, x, z, the byte it set off the table's
    start (1000 none), its value, and 1."""
    import mipsrun
    rows = []
    for _ in range(n):
        busy = rg.choice((0, 0, 0, 1, 1, 2, rg.randrange(-4, 8)))
        phase = rg.choice((0, 1, 2, 3, 4, 0xF0, 5, rg.randrange(0x100)))
        x, z = (rg.randrange(rg.choice((0, 0, -8)) << 11, rg.choice((80, 80, 4)) << 11) for _ in range(2))
        for k in range(-0x280, 800, 4):
            cpu.wr(MAP_WALKED + k, 4, 0)
        cpu.wr(LEVEL_CHANGE_BUSY, 2, busy & 0xFFFF)
        cpu.wr(LEVEL_CHANGE_PHASE, 2, phase & 0xFFFF)
        cpu.wr(PLAYER_POS, 4, x)
        cpu.wr(PLAYER_POS + 8, 4, z)
        cpu.r[16] = PLAYER_POS             # $s0, as player_controller keeps it
        cpu.r[29] = mipsrun.STACK
        cpu.pc = MAP_WALK_AT
        steps = 0
        while cpu.pc != MAP_WALK_END:
            cpu.step()
            steps += 1
            if steps > 500:
                raise RuntimeError("the map's mark ran away")
        set_at, value = 1000, 0
        for k in range(-0x280, 800):
            b = cpu.rd(MAP_WALKED + k, 1)
            if b:
                set_at, value = k, b
                break
        rows.append([busy, phase, x, z, set_at, value, 1])
    return rows


MOVIE_NAME, MOVIE_NAMED, MOVIE_RECORD = 0x80060FD4, 0x80061108, 0x801E825C
EXIT_TEST, EXIT_LEFT, EXIT_SHUT = 0x80014FB0, 0x80015044, 0x80015064


def exit_cases(cpu, rg):
    """game_main's test of the word at $gp+0x1e4 (0x80014fb0) and its three
    arms, for the words -2..12 and some far ones: sub_80015064 stood in and
    counted. Each row: the word, next_exe and overlay_arg after (-1: not
    written), and whether the machine is let go of -- 1, or 0 where the loop
    goes round."""
    import mipsrun
    rows, shut = [], [0]

    def gone(_c):
        shut[0] += 1
        return 0
    keep = cpu.hooks.get(EXIT_SHUT)
    cpu.hooks[EXIT_SHUT] = gone
    s2, s3 = cpu.r[18], cpu.r[19]
    was = [cpu.rd(a, 1) for a in (0x800102F0, 0x800102F8)]
    word_was = cpu.rd(mipsrun.GP + 0x1E4, 4)
    for w in [*range(-2, 13)] + [rg.randrange(-1 << 31, 1 << 31) for _ in range(25)]:
        cpu.wr(mipsrun.GP + 0x1E4, 4, w & 0xFFFFFFFF)
        cpu.wr(0x800102F0, 1, 0x5A)
        cpu.wr(0x800102F8, 1, 0x5B)
        shut[0] = 0
        cpu.r[29] = mipsrun.STACK
        cpu.r[28] = mipsrun.GP
        cpu.r[18], cpu.r[19] = 2, 3        # game_main keeps them there (0x80014efc, 0x80014f00)
        cpu.pc = EXIT_TEST
        for _ in range(100):
            if cpu.pc == EXIT_LEFT or cpu.pc < EXIT_TEST:
                break
            cpu.step()
        out = cpu.pc == EXIT_LEFT
        assert shut[0] == int(out) and (out or cpu.pc < EXIT_TEST), (w, shut[0], hex(cpu.pc))
        n, o = cpu.rd(0x800102F0, 1), cpu.rd(0x800102F8, 1)
        rows.append([w, -1 if n == 0x5A else n, -1 if o == 0x5B else o, int(out), 1])
    cpu.r[18], cpu.r[19] = s2, s3
    for a, v in zip((0x800102F0, 0x800102F8), was):
        cpu.wr(a, 1, v)
    cpu.wr(mipsrun.GP + 0x1E4, 4, word_was)
    cpu.hooks.pop(EXIT_SHUT, None)
    if keep:
        cpu.hooks[EXIT_SHUT] = keep
    return rows


def movie_name_cases(cpu, rg):
    """str_play's name of the movie it opens (0x80060fd4..0x80061108), the
    game's own stretch, for every first byte of a record and rand anywhere.
    Each row: the byte, where rand stands, 0 for \\STR or 1 for \\DRM, the
    number in the name, where rand stands after, and 1."""
    import mipsrun
    rows, st = [], [0]

    def rand(_c):
        st[0] = (st[0] * 0x41C64E6D + 0x3039) & 0xFFFFFFFF
        return st[0] >> 16 & 0x7FFF
    keep = cpu.hooks.get(RAND)
    cpu.hooks[RAND] = rand
    at = 0x801F0000
    cpu.wr(MOVIE_RECORD, 4, at)
    for n in [*range(256)] + [0xFF] * 100:
        cpu.wr(at, 1, n)
        seed = st[0] = rg.randrange(1 << 32)
        cpu.r[29] = mipsrun.STACK
        cpu.r[2] = at                      # cutscene_record, just read
        cpu.pc = MOVIE_NAME
        for _ in range(500):
            if cpu.pc == MOVIE_NAMED:
                break
            cpu.step()
        name = bytes(cpu.rd(cpu.r[29] + 0x30 + i, 1) for i in range(13)).split(b"\0")[0].decode()
        assert cpu.pc == MOVIE_NAMED and name[:6] in ("\\STR\\S", "\\DRM\\D") and name[8:] == ".S;1", name
        rows.append([n, seed, int(name[1:4] == "DRM"), int(name[6:8]), st[0], 1])
    cpu.hooks.pop(RAND, None)
    if keep:
        cpu.hooks[RAND] = keep
    return rows


FLY_ANIM, ANIM_PLUS2_ON = 0x8004F008, 0x80199150


def fly_anim_cases(cpu, rg, n=600):
    """sub_8004f008, a flier's animation by its turn and its climb, the
    game's own: a creature laid at scratch as the current actor -- its turn
    +0x58, vertical speed +0x52, animation +0xc, clock +0x18 and step +0x66
    strewn, the edges among them -- and the five animations and the rate it
    is handed, now and then two the same or 0xff. The byte 0x80199150 that
    would add 2 to the animation held at 0, as every snapshot has it (ai.gd
    start_anim). Each row: base, left, right, climb, dive, rate, turn, vy,
    anim, clock, step, the animation, the clock and the step after, and 1."""
    act = SCRATCH + 0x600
    keep_actor, keep_on = cpu.rd(CURRENT_ACTOR, 4), cpu.rd(ANIM_PLUS2_ON, 1)
    cpu.wr(CURRENT_ACTOR, 4, act)
    cpu.wr(ANIM_PLUS2_ON, 1, 0)
    rows = []
    for _ in range(n):
        five = rg.sample(range(1, 0x30), 5)
        if rg.random() < 0.15:
            i, j = rg.sample(range(5), 2)
            five[i] = five[j]
        if rg.random() < 0.05:
            five[rg.randrange(5)] = 0xFF
        base, left, right, climb, dive = five
        anim = rg.choice(five + five + [rg.randrange(0x30)])
        turn = rg.choice((0, 1, -1, rg.randrange(-0x40, 0x41), rg.randrange(-0x8000, 0x8000)))
        t = abs(turn)
        vy = rg.choice((9, 10, 11, 12, -9, -10, -11, 0, t + rg.choice((-1, 0, 1)), -t + rg.choice((-1, 0, 1)),
                        rg.randrange(-0x40, 0x41), rg.randrange(-0x8000, 0x8000)))
        vy = max(-0x8000, min(0x7FFF, vy))
        clock = rg.choice((0, 0x7FF, 0x800, 0xFFE, 0xFFF, rg.randrange(0x1000), rg.randrange(0x10000)))
        step = rg.choice((0, 1, 0x40, rg.randrange(0x800), rg.randrange(0x10000)))
        rate = rg.choice((0, 1, -1, 0x40, -0x40, 0x7FFF, -0x8000, rg.randrange(-0x200, 0x200),
                          rg.randrange(-0x8000, 0x8000)))
        cpu.wr(act + 0x58, 2, turn & 0xFFFF)
        cpu.wr(act + 0x52, 2, vy & 0xFFFF)
        cpu.wr(act + 0xC, 1, anim)
        cpu.wr(act + 0x18, 2, clock)
        cpu.wr(act + 0x66, 2, step)
        call(cpu, FLY_ANIM, base, left, right, climb, dive, rate)
        rows.append([base, left, right, climb, dive, rate, turn, vy, anim, clock, step,
                     cpu.rd(act + 0xC, 1), cpu.rd(act + 0x18, 2), cpu.rd(act + 0x66, 2), 1])
    cpu.wr(CURRENT_ACTOR, 4, keep_actor)
    cpu.wr(ANIM_PLUS2_ON, 1, keep_on)
    return rows


ACTOR_SWITCH, ITEM_LIST = 0x8004B94C, 0x8001AEA4
ENTRANCE_AT, ENTRANCE_SWITCH, ENTRANCE_PICK = 0x8004C3BC, 0x8004C3F8, 0x8004C408


def switch_cases(cpu, rg, n=300):
    """actor_switch (0x8004b94c), the game's own: a creature laid at scratch
    -- its opcode +0xe, phase +0xf and the opcode before +0x10 strewn --
    handed a record of a strewn opcode, or none. Each row: the opcode, the
    phase, the one before, 1 with a record (0 without), the record's opcode,
    then the opcode, the phase and the one before after, 1 when +0x60 holds
    the record (0 when it holds 0), and 1."""
    act, rec = SCRATCH + 0x600, SCRATCH + 0x700
    rows = []
    for _ in range(n):
        op, phase, prev = rg.randrange(0x100), rg.randrange(0x100), rg.randrange(0x100)
        has = rg.random() < 0.7
        rop = rg.choice((0, 1, 6, 0x15, 0x1A, 0x70, 0xFF, rg.randrange(0x100)))
        cpu.wr(act + 0xE, 1, op)
        cpu.wr(act + 0xF, 1, phase)
        cpu.wr(act + 0x10, 1, prev)
        cpu.wr(act + 0x60, 4, 0x12345678)
        cpu.wr(rec, 1, rop)
        call(cpu, ACTOR_SWITCH, act, rec if has else 0)
        held = cpu.rd(act + 0x60, 4)
        rows.append([op, phase, prev, int(has), rop, cpu.rd(act + 0xE, 1), cpu.rd(act + 0xF, 1),
                     cpu.rd(act + 0x10, 1), 1 if held == rec else (0 if held == 0 else -1), 1])
    return rows


def entrance_cases(cpu, rg, n=300):
    """actor_activate's stretch from 0x8004c3bc, the behaviour a woken
    creature enters by: kind_behaviour_with_op asked for 0x15, then 6, then
    0x1a, over a kind laid at scratch as $s3 -- sixteen slots of records
    whose opcodes are drawn from the few the kinds hold, the list now and
    then cut short by an empty slot. Each row: the sixteen opcodes, the
    empty slot (16 for none), the slot of the record it goes on to
    actor_switch with (-1 when it goes on to actor_pick), and 1."""
    import mipsrun
    kind, recs = SCRATCH + 0x200, SCRATCH + 0x300
    rows = []
    for _ in range(n):
        ops = [rg.choice((0, 1, 2, 3, 5, 6, 6, 0x15, 0x1A, 0x1A, 0x70)) for _ in range(16)]
        empty = rg.choice((16, rg.randrange(17), rg.randrange(6)))
        for i in range(16):
            cpu.wr(recs + 0x20 * i, 1, ops[i])
            cpu.wr(kind + 0x38 + 4 * i, 4, 0 if i == empty else recs + 0x20 * i)
        cpu.r[19] = kind                   # $s3, the kind's record
        cpu.r[29] = mipsrun.STACK - 0x200
        cpu.pc = ENTRANCE_AT
        steps = 0
        while cpu.pc not in (ENTRANCE_SWITCH, ENTRANCE_PICK):
            cpu.step()
            steps += 1
            if steps > 5000:
                raise RuntimeError("the entrance ran away")
        got = cpu.r[2] if cpu.pc == ENTRANCE_SWITCH else 0
        rows.append(ops + [empty, -1 if got == 0 else (got - recs) // 0x20, 1])
    cpu.r[29] = mipsrun.STACK
    return rows


def item_list_cases(cpu, rg, n=300):
    """item_list (0x8001aea4), the game's own: a pack of 150 counts laid at
    scratch -- most of them empty, now and then all full -- and the range
    first..last strewn, the use-item screen's 95..149, the shops' whole pack
    and empty ranges among them; the names go below the stack. Each row:
    first, last, the 150 counts, the answer, the ids and the counts it wrote,
    and 1."""
    import mipsrun
    inv, counts, ids, names = SCRATCH + 0x400, SCRATCH + 0x500, SCRATCH + 0x5A0, mipsrun.STACK + 0x100
    rows = []
    for _ in range(n):
        full = rg.random() < 0.1
        pack = [rg.choice((rg.randrange(1, 0x100), 1, 0xFF)) if full or rg.random() < 0.2 else 0
                for _ in range(150)]
        first, last = rg.choice(((0x5F, 0x95), (0, 0x95), (0x65, 0x92),
                                 tuple(sorted((rg.randrange(150), rg.randrange(150)))),
                                 (rg.randrange(150), rg.randrange(150))))
        for i, v in enumerate(pack):
            cpu.wr(inv + i, 1, v)
        k = call(cpu, ITEM_LIST, inv, names, counts, ids, first, last)
        rows.append([first, last] + pack + [k] + [cpu.rd(ids + i, 1) for i in range(k)]
                    + [cpu.rd(counts + i, 1) for i in range(k)] + [1])
    return rows


FLASH_FRAMES, TINT_ADD, STATUS_TICK = 0x8005D948, 0x8003D8EC, 0x80030E14
LIGHT_TABLE_RESET, RENDER_FLAGS_RESET, LIGHT_TABLE_STEP = 0x800341E8, 0x80034180, 0x80034300


def flash_cases(cpu, rg, n=300):
    """sub_8005d948, a fountain's flash, the game's own with each frame's
    work stood in for -- light_table_reset, render_flags_reset,
    light_table_step, status_tick and render_frame -- and its colour,
    sub_8003d8ec, caught: the step, the colour it starts from and the one it
    ends at strewn, the fountains' own (0x200 from black to theirs) among
    them. Each row: the step, the six channels, the frames, each frame's
    three channels, its share and its mode, and 1."""
    frames = []

    def tint(c):
        frames.append([s32(c.r[4]), s32(c.r[5]), s32(c.r[6]), s32(c.r[7]), s32(c.rd(c.r[29] + 0x10, 4))])

    stood = (LIGHT_TABLE_RESET, RENDER_FLAGS_RESET, LIGHT_TABLE_STEP, STATUS_TICK, RENDER_FRAME)
    keep = {a: cpu.hooks.get(a) for a in stood + (TINT_ADD,)}
    for a in stood:
        cpu.hooks[a] = lambda c: 0
    cpu.hooks[TINT_ADD] = tint
    rows = []
    for _ in range(n):
        step = rg.choice((0x200, 0x100, 0x400, 0xFFF, 0x1000, 0x2000, rg.randrange(0x10, 0x800),
                          rg.randrange(0x40, 0x1001)))
        c0 = rg.choice(([0, 0, 0], [rg.randrange(0x100) for _ in range(3)]))
        c1 = rg.choice(([0x80, 0xC8, 0xFF], [0x80, 0x80, 0xC8], [rg.randrange(0x100) for _ in range(3)],
                        [rg.randrange(-0x100, 0x200) for _ in range(3)]))
        frames.clear()
        call(cpu, FLASH_FRAMES, step, c0[0], c0[1], c0[2], c1[0], c1[1], c1[2])
        rows.append([step] + c0 + c1 + [len(frames)] + [v for f in frames for v in f] + [1])
    for a, f in keep.items():
        if f is None:
            cpu.hooks.pop(a, None)
        else:
            cpu.hooks[a] = f
    return rows


SHIFT_AT, SHIFT_END, CROSSING_SHIFT = 0x800184EC, 0x80018548, 0x8018FAED


def shift_cases(rg, n=300):
    """level_load's stretch from 0x800184ec through world_shift (0x80017aa4),
    the game's own, on a machine of its own (world_shift moves the level's
    objects too): crossing_shift's three bytes -- cells across and along and
    128s of height, either sign, 0x7f in the first for none -- and the
    player's place strewn; and effect_slots' 128, all but 24 of them free.
    Each row: the place, the three bytes, the place after, which 24, what
    world_shift asks for or writes of each (+0, +8, +0x18..+0x23) before and
    after, six bytes to a number, and 1. No other byte of the table may
    change."""
    import mipsrun
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    rows = []
    for _ in range(n):
        place = [rg.randrange(0, 80 << 11), rg.randrange(-0x8000, 0x4000), rg.randrange(0, 80 << 11)]
        sh = [rg.choice((0, 1, -1, rg.randrange(-80, 80), rg.randrange(-0x80, 0x80))) & 0xFF for _ in range(3)]
        if rg.random() < 0.1:
            sh[0] = 0x7F
        for k in range(3):
            cpu.wr(PLAYER_POS + 4 * k, 4, place[k] & 0xFFFFFFFF)
            cpu.wr(CROSSING_SHIFT + k, 1, sh[k])
        at = EFFECT_SLOTS & 0x1FFFFF
        slots = bytearray(rg.getrandbits(8) for _ in range(0x4C * 128))
        for k in range(128):
            slots[0x4C * k] = 0xFF
        used = sorted(rg.sample(range(128), 24))
        for k in used:
            slots[0x4C * k] = rg.choice((0xFE, 1, 0x43, 0xFF))
        cpu.ram[at:at + len(slots)] = slots
        cpu.r[29] = mipsrun.STACK - 0x200
        cpu.pc = SHIFT_AT
        steps = 0
        while cpu.pc != SHIFT_END:
            cpu.step()
            steps += 1
            if steps > 200000:
                raise RuntimeError("world_shift ran away")
        after = bytes(cpu.ram[at:at + len(slots)])
        told = [int.from_bytes(b[i:i + 6], "little") for t in (slots, after)
                for b in [bytes(t[0x4C * k + j] for k in used for j in (0, 8, *range(0x18, 0x24)))]
                for i in range(0, len(b), 6)]
        assert all(slots[i] == after[i] for i in range(len(slots))
                   if not (0x18 <= i % 0x4C < 0x24 and i // 0x4C in used))
        rows.append(place + sh + [s32(cpu.rd(PLAYER_POS + 4 * k, 4)) for k in range(3)] + used + told + [1])
    return rows


LOAD_AREA, SAVE_PLAYER = (0x801B24E0, 0x1A0), (0x5694, 0x8A)       # the player's block, and where a save has its fields


def load_cases(n=200, seed=0x10AD):
    """What a LOAD from the pause menu makes of the player: save_restore, then
    save_loaded_fixup and clear_movement_state, the game's own, over a player
    who stands otherwise -- the save the game's own save_serialise wrote of
    another strewn one. Each row, six bytes to a number: the block before,
    the save's fields of it, the block after; then story flags 39, 45 and
    0x61 and the level block's first byte as saved, and 1. What none of the three writes -- the magic meter, the
    flash, the push -- is what it was."""
    import against
    import memcard
    import mipsrun
    rg = random.Random(seed)
    base = open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read()
    at, size = LOAD_AREA
    pack = lambda b: [int.from_bytes(b[i:i + 6], "little") for i in range(0, len(b), 6)]
    rows = []
    for _ in range(n):
        cpu = mipsrun.CPU(base)
        for a in (against.READ_ENTRY_B, against.MODEL_INSTALL, against.VAB_LOAD, against.EFFECT_SPAWN):
            cpu.hooks[a] = lambda c: 0
        for save in (True, False):
            cpu.wr(0x8018FAD8, 1, rg.randrange(28))
            cpu.wr(0x801BA9E9, 1, rg.choice((0, 1)))
            against.make_restore(rg, cpu)
            against.make_save_fixup(rg, cpu)
            for a in (0x801B24E4, 0x801B24E8, 0x801B2534):
                cpu.wr(a, 4, rg.randrange(1 << 20))
            cpu.wr(0x801B24F0, 1, rg.randrange(1, 100))
            for a in (0x801B2506, 0x801B2646, 0x801B2648, 0x801B264C, 0x801B264E, 0x801B2644):
                cpu.wr(a, 2, rg.randrange(0x1389))
            if save:
                call(cpu, memcard.SAVE_SERIALISE, memcard.BUFFER)
                flags = [cpu.rd(a, 1) for a in (0x801BA9AF, 0x801BA9B5, 0x801BA9E9, 0x8018FAD8)]
                kept = bytes(cpu.rd(memcard.BUFFER + SAVE_PLAYER[0] + i, 1) for i in range(SAVE_PLAYER[1]))
        before = bytes(cpu.rd(at + i, 1) for i in range(size))
        call(cpu, memcard.SAVE_RESTORE, memcard.BUFFER)
        call(cpu, 0x80028F90)
        call(cpu, 0x8002B6F0)
        after = bytes(cpu.rd(at + i, 1) for i in range(size))
        rows.append(pack(before) + pack(kept) + pack(after) + flags + [1])
    return rows


LIST_PLACE = 0x80027728


def list_place_cases(cpu, rg, n=300):
    """list_place (0x80027728), the game's own: a list laid at scratch -- its
    count +0x1e, its rows +0x1f, and what it held before, the first row
    shown +0x20, the selection +0x21 and the bar's row +0x22 -- and the
    index strewn: an empty list, fewer things than rows, indices past the
    count, under 0 and past a byte among them. Each row: the count, the
    rows, the three before, the index, the three after, and 1."""
    s = SCRATCH + 0x600
    rows = []
    for _ in range(n):
        count = rg.choice((0, 1, 2, 3, 4, 5, 10, rg.randrange(0x100)))
        nrows = rg.choice((3, 4, 10, rg.randrange(1, 12)))
        before = [rg.randrange(0x100) for _ in range(3)]
        index = rg.choice((0, 1, count - 1, count, count + 1, rg.randrange(max(count, 1)), rg.randrange(0x100),
                           rg.randrange(-0x100, 0x200)))
        cpu.wr(s + 0x1E, 1, count)
        cpu.wr(s + 0x1F, 1, nrows)
        for k in range(3):
            cpu.wr(s + 0x20 + k, 1, before[k])
        call(cpu, LIST_PLACE, s, index)
        rows.append([count, nrows] + before + [index] + [cpu.rd(s + 0x20 + k, 1) for k in range(3)] + [1])
    return rows


EQUIP_NAMES = 0x8001C9C0
EQUIP_BYTES = (0x801B25AF, 0x801B25AB, 0x801B25AC, 0x801B25AD) + tuple(0x801B25D4 + k for k in range(7))


def equip_names_cases(cpu, rg, n=300):
    """equip_names (0x8001c9c0), the game's own: the weapon (0x801b25af),
    the three in hand (0x801b25ab..ad: magic A, the button's spell and its
    thing) and the seven worn (0x801b25d4..da) strewn, 0xff for none often;
    the ten names go to scratch, laid with 0xee first. Each row: the eleven
    bytes in that order, the 240 bytes of the ten names, and 1."""
    out = SCRATCH + 0x800
    rows = []
    for _ in range(n):
        vals = [rg.choice((0xFF, rg.randrange(0x96))), rg.choice((0xFF, rg.randrange(31))),
                rg.choice((0xFF, 0xFF, rg.randrange(31))), rg.choice((0xFF, rg.randrange(0x96)))]
        vals += [rg.choice((0xFF, rg.randrange(0x96))) for _ in range(7)]
        for a, v in zip(EQUIP_BYTES, vals):
            cpu.wr(a, 1, v)
        for i in range(240):
            cpu.wr(out + i, 1, 0xEE)
        call(cpu, EQUIP_NAMES, out)
        rows.append(vals + [cpu.rd(out + i, 1) for i in range(240)] + [1])
    return rows


ACTOR_TURN = 0x8004E928


def turn_cases(cpu, rg, n=600):
    """actor_turn (0x8004e928), the game's own: a creature laid at scratch --
    its yaw +0x42 and turn rate +0x58 strewn -- and the aim, the most and
    the step it is handed: the aim on the yaw, either side of it, half a
    turn off and past a halfword among them, the most and the step past a
    halfword's sign now and then. Each row: the yaw, the rate, the aim, the
    most, the step, the yaw and the rate after, and 1."""
    act = SCRATCH + 0x600
    rows = []
    for _ in range(n):
        yaw = rg.randrange(0x10000)
        rate = rg.choice((0, 1, -1, rg.randrange(-0x100, 0x100), rg.randrange(0x10000))) & 0xFFFF
        aim = rg.choice((yaw, yaw + 1, yaw - 1, yaw + rg.randrange(-0x80, 0x80), yaw + 0x800, rg.randrange(0x1000),
                         rg.randrange(0x10000), rg.randrange(1 << 32))) & 0xFFFFFFFF
        most = rg.choice((0x20, 0x40, 0x80, 0x100, rg.randrange(0x200), rg.randrange(0x10000)))
        step = rg.choice((4, 8, 0x10, 0x20, rg.randrange(-0x40, 0x40), rg.randrange(0x10000)))
        cpu.wr(act + 0x42, 2, yaw)
        cpu.wr(act + 0x58, 2, rate)
        call(cpu, ACTOR_TURN, act, aim, most, step)
        rows.append([yaw, rate, aim, most, step, cpu.rd(act + 0x42, 2), cpu.rd(act + 0x58, 2), 1])
    return rows


RAND_SCORE, RAND = 0x800170C0, 0x800796C0


def rand_score_cases(cpu, rg, n=300):
    """rand_score (0x800170c0), the game's own with rand stood in for by two
    strewn numbers under 0x8000: x a byte, as actor_behaviour hands it, and
    now and then past a halfword, where the product passes a word. Each row:
    the two numbers, x, the answer, and 1."""
    keep = cpu.hooks.get(RAND)
    rows = []
    for _ in range(n):
        r = [rg.randrange(0x8000), rg.randrange(0x8000)]
        x = rg.choice((0, 1, 0x80, 0xFF, rg.randrange(0x100), rg.randrange(0x100), rg.randrange(0x10000),
                       rg.randrange(1 << 31)))
        it = iter(r)
        cpu.hooks[RAND] = lambda c, it=it: next(it)
        rows.append(r + [x, call(cpu, RAND_SCORE, x), 1])
    if keep is None:
        cpu.hooks.pop(RAND, None)
    else:
        cpu.hooks[RAND] = keep
    return rows


ACTOR_SWITCH_OP, ENTITY_TABLE = 0x8004C0B0, 0x8018C7E8


def switch_op_cases(rg, n=300):
    """actor_switch_op (0x8004c0b0), the game's own, on a machine of its own
    (it lays kinds over the entity table): a creature laid at scratch whose
    +2 names a kind, the kind's sixteen slots of records of strewn opcodes,
    the list now and then cut short, and the opcode asked for, past a byte
    now and then. Each row: the kind, the sixteen opcodes, the empty slot
    (16 for none), the opcode asked, the creature's opcode, phase and opcode
    before, the three after, the slot of the record +0x60 holds (-1 for
    none), and 1."""
    import mipsrun
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    act, recs = SCRATCH + 0x600, SCRATCH + 0x300
    rows = []
    for _ in range(n):
        k = rg.randrange(0x20)
        kind = ENTITY_TABLE + 120 * k
        ops = [rg.choice((0, 1, 2, 3, 5, 6, 0x15, 0x1A, 0x70)) for _ in range(16)]
        empty = rg.choice((16, rg.randrange(17), rg.randrange(6)))
        for i in range(16):
            cpu.wr(recs + 0x20 * i, 1, ops[i])
            cpu.wr(kind + 0x38 + 4 * i, 4, 0 if i == empty else recs + 0x20 * i)
        op = rg.choice(ops + [rg.randrange(0x100), rg.choice(ops) | rg.randrange(1, 0x100) << 8])
        before = [rg.randrange(0x100) for _ in range(3)]
        cpu.wr(act + 2, 1, k)
        for j in range(3):
            cpu.wr(act + 0xE + j, 1, before[j])
        cpu.wr(act + 0x60, 4, 0x12345678)
        call(cpu, ACTOR_SWITCH_OP, act, op)
        held = cpu.rd(act + 0x60, 4)
        rows.append([k] + ops + [empty, op] + before + [cpu.rd(act + 0xE + j, 1) for j in range(3)]
                    + [-1 if held == 0 else (held - recs) // 0x20, 1])
    return rows


SELECT_CELL_LAYER, LEVEL_GRID = 0x800324F0, 0x801D4464
LAYER_OFFSET, LAYER_BASE = 0x801E646E, 0x801E6470


def cell_layer_cases(cpu, rg, n=600):
    """select_cell_layer (0x800324f0), the game's own: a place inside the
    grid and a height, and the cell's two layers' heights (+1 and +6)
    strewn -- either 0, the same, and the height at either of them or
    between among them; the cell is put back after. Each row: x, y, z, the
    two heights, the layer's offset (0 or 5), the base height it leaves,
    and 1."""
    rows = []
    for _ in range(n):
        x, z = rg.randrange(80 << 11), rg.randrange(80 << 11)
        cell = LEVEL_GRID + (z >> 11) * 800 + (x >> 11) * 10
        keep = [cpu.rd(cell + 1, 1), cpu.rd(cell + 6, 1)]
        ha = rg.choice((0, rg.randrange(0x100), rg.randrange(0x40)))
        hb = rg.choice((0, ha, rg.randrange(0x100), rg.randrange(0x40)))
        hu = rg.choice((ha, hb, ha - 1, hb - 1, ha + 1, hb + 1, rg.randrange(0x100), rg.randrange(-0x40, 0x140)))
        y = -(hu << 7) - rg.randrange(0x80)
        cpu.wr(cell + 1, 1, ha)
        cpu.wr(cell + 6, 1, hb)
        call(cpu, SELECT_CELL_LAYER, x, y, z)
        rows.append([x, y, z, ha, hb, cpu.rd(LAYER_OFFSET, 2), s32(cpu.rd(LAYER_BASE, 4)), 1])
        cpu.wr(cell + 1, 1, keep[0])
        cpu.wr(cell + 6, 1, keep[1])
    return rows


ACTOR_BRAKE, ACTOR_DRIVE, ACTOR_WALK_TO, ACTOR_MOVE_H = 0x8004E6F8, 0x8004E824, 0x8004EA7C, 0x8004DBC8


def moves_cases(cpu, rg, n=300):
    """actor_brake (0x8004e6f8), actor_drive (0x8004e824) and actor_walk_to
    (0x8004ea7c), the game's own with actor_move_horizontal stood in for --
    its flags caught, 0x55 answered: a creature laid at scratch as the
    current actor, its vertical state +0xd, velocity +0x50/+0x54, yaw +0x42
    and turn rate +0x58 strewn, and the arguments: the braking, the yaw,
    the speed, the step, the most, the turn's step and the flags, past a
    halfword now and then. Each row: which (0 brake, 1 drive, 2 walk_to),
    the state, vx, vz, yaw, rate, six arguments, vx, vz, yaw and rate after,
    how often the move was asked, its flags (-1 unasked), the answer, and 1."""
    act = SCRATCH + 0x600
    asked = []

    def move(c):
        asked.append(c.r[5])
        return 0x55

    keep_actor, keep_hook = cpu.rd(CURRENT_ACTOR, 4), cpu.hooks.get(ACTOR_MOVE_H)
    cpu.wr(CURRENT_ACTOR, 4, act)
    cpu.hooks[ACTOR_MOVE_H] = move
    rows = []

    def small():
        return rg.choice((0, 1, -1, rg.randrange(-0x40, 0x40), rg.randrange(-0x200, 0x200), rg.randrange(-0x8000, 0x8000)))

    for _ in range(n):
        for which in (0, 1, 2):
            vst = rg.choice((0, 0, 0, 0x30, 0x60, 1))
            vx, vz = small() & 0xFFFF, small() & 0xFFFF
            yaw, rate = rg.randrange(0x10000), small() & 0xFFFF
            flags = rg.choice((0x93, 3, 0, rg.randrange(0x100)))
            if which == 0:
                args = [rg.choice((8, 0x10, 0x20, 0x40, rg.randrange(0x100), rg.randrange(0x10000))), flags, 0, 0, 0, 0]
            elif which == 1:
                args = [rg.randrange(0x10000), rg.choice((0, 0x10, 0x30, rg.randrange(-0x100, 0x200), rg.randrange(0x10000))),
                        rg.choice((1, 4, 8, rg.randrange(0x40), rg.randrange(0x10000))), flags, 0, 0]
            else:
                args = [rg.randrange(0x10000), rg.choice((0, 0x10, 0x30, rg.randrange(-0x100, 0x200))),
                        rg.choice((0x20, 0x40, 0x80, rg.randrange(0x200))), rg.choice((1, 4, 8, rg.randrange(0x40))),
                        rg.choice((4, 8, 0x10, rg.randrange(0x40))), flags]
            cpu.wr(act + 0xD, 1, vst)
            cpu.wr(act + 0x50, 2, vx)
            cpu.wr(act + 0x54, 2, vz)
            cpu.wr(act + 0x42, 2, yaw)
            cpu.wr(act + 0x58, 2, rate)
            asked.clear()
            if which == 0:
                ans = call(cpu, ACTOR_BRAKE, args[0], args[1])
            elif which == 1:
                ans = call(cpu, ACTOR_DRIVE, *args[:4])
            else:
                ans = call(cpu, ACTOR_WALK_TO, *args)
            rows.append([which, vst, vx, vz, yaw, rate] + args
                        + [cpu.rd(act + 0x50, 2), cpu.rd(act + 0x54, 2), cpu.rd(act + 0x42, 2), cpu.rd(act + 0x58, 2),
                           len(asked), asked[0] if asked else -1, ans, 1])
    cpu.wr(CURRENT_ACTOR, 4, keep_actor)
    if keep_hook is None:
        cpu.hooks.pop(ACTOR_MOVE_H, None)
    else:
        cpu.hooks[ACTOR_MOVE_H] = keep_hook
    return rows


WALK_HOME, FLY_MOVE, FLY_TO, COLLIDE_QUERY = 0x8004EAF0, 0x8004EC08, 0x8004ED50, 0x80033F38


def flier_cases(cpu, rg, n=200):
    """sub_8004eaf0 (the walk home), sub_8004ec08 (a flier's move) and
    sub_8004ed50 (its flight to an aim), the game's own with
    actor_move_horizontal and collide_query stood in for -- each answering
    a strewn word, the move's flags and the query's place caught: a
    creature laid at scratch as the current actor, its place, vertical
    state, three velocities, pitch, yaw and turn rate strewn, and the
    arguments. Each row: which (0 home, 1 move, 2 flight), x, y, z, the
    state, vx, vy, vz, pitch, yaw, rate, the move's answer, the query's,
    eight arguments, then x, y, z, vx, vy, vz, pitch, yaw and rate after,
    how often the move was asked and its flags (-1), how often the query
    and its x, y, z (0s), the answer, and 1."""
    act, aim = SCRATCH + 0x600, SCRATCH + 0x700
    moved, asked = [], []
    answer = {"move": 0, "query": 0}

    def move(c):
        moved.append(c.r[5])
        return answer["move"]

    def query(c):
        asked.append([s32(c.r[4]), s32(c.r[5]), s32(c.r[6])])
        return answer["query"]

    keep = {a: cpu.hooks.get(a) for a in (ACTOR_MOVE_H, COLLIDE_QUERY)}
    keep_actor = cpu.rd(CURRENT_ACTOR, 4)
    cpu.wr(CURRENT_ACTOR, 4, act)
    cpu.hooks[ACTOR_MOVE_H] = move
    cpu.hooks[COLLIDE_QUERY] = query

    def small():
        return rg.choice((0, 1, -1, rg.randrange(-0x40, 0x40), rg.randrange(-0x200, 0x200), rg.randrange(-0x8000, 0x8000)))

    rows = []
    for _ in range(n):
        for which in (0, 1, 2):
            place = [rg.randrange(80 << 11), rg.randrange(-0x8000, 0x4000), rg.randrange(80 << 11)]
            vst = rg.choice((0, 0x60, 0x30))
            vel = [small() & 0xFFFF for _ in range(3)]
            pitch, yaw, rate = rg.randrange(0x10000), rg.randrange(0x10000), small() & 0xFFFF
            answer["move"] = rg.choice((0, 0, 1, 0x13, 0x100, -1, -0x80000000))
            answer["query"] = rg.choice((0, 0, 1, 0x10, 0x80, -1))
            flags = rg.choice((0x93, 3, rg.randrange(0x100)))
            if which == 0:
                near = rg.random() < 0.5
                x = place[0] + (rg.randrange(-0x180, 0x180) if near else rg.randrange(-0x4000, 0x4000))
                z = place[2] + (rg.randrange(-0x180, 0x180) if near else rg.randrange(-0x4000, 0x4000))
                args = [x, z, rg.choice((0x10, 0x30, rg.randrange(0x100))), rg.choice((0x40, 0x80, rg.randrange(0x200))),
                        rg.choice((-1, 0xFFFF, rg.randrange(0x1000), rg.randrange(0x10000))),
                        rg.choice((1, 4, 8, rg.randrange(0x40))), rg.choice((4, 8, 0x10, rg.randrange(0x40))), flags]
            elif which == 1:
                args = [rg.choice((0, 0x10, 0x30, rg.randrange(-0x100, 0x200), rg.randrange(0x10000))),
                        rg.choice((1, 4, 8, rg.randrange(0x40), rg.randrange(0x10000))), flags, 0, 0, 0, 0, 0]
            else:
                args = [rg.randrange(0x10000), rg.randrange(0x10000), rg.choice((0, 0x10, 0x30, rg.randrange(-0x100, 0x200))),
                        rg.choice((0x40, 0x80, rg.randrange(0x200))), rg.choice((1, 4, 8, rg.randrange(0x40))),
                        rg.choice((4, 8, 0x10, rg.randrange(0x40))), flags, 0]
            for k in range(3):
                cpu.wr(act + 0x2C + 4 * k, 4, place[k] & 0xFFFFFFFF)
            cpu.wr(act + 0xD, 1, vst)
            for k in range(3):
                cpu.wr(act + 0x50 + 2 * k, 2, vel[k])
            cpu.wr(act + 0x40, 2, pitch)
            cpu.wr(act + 0x42, 2, yaw)
            cpu.wr(act + 0x58, 2, rate)
            moved.clear()
            asked.clear()
            if which == 0:
                ans = call(cpu, WALK_HOME, *args)
            elif which == 1:
                ans = call(cpu, FLY_MOVE, act + 0x40, *args[:3])
            else:
                cpu.wr(aim, 2, args[0])
                cpu.wr(aim + 2, 2, args[1])
                ans = call(cpu, FLY_TO, aim, *args[2:7])
            q0 = asked[0] if asked else [0, 0, 0]
            rows.append([which] + place + [vst] + vel + [pitch, yaw, rate, answer["move"], answer["query"]] + args
                        + [s32(cpu.rd(act + 0x2C + 4 * k, 4)) for k in range(3)]
                        + [cpu.rd(act + 0x50 + 2 * k, 2) for k in range(3)]
                        + [cpu.rd(act + 0x40, 2), cpu.rd(act + 0x42, 2), cpu.rd(act + 0x58, 2),
                           len(moved), moved[0] if moved else -1, len(asked)] + q0 + [ans, 1])
    cpu.wr(CURRENT_ACTOR, 4, keep_actor)
    for a, f in keep.items():
        if f is None:
            cpu.hooks.pop(a, None)
        else:
            cpu.hooks[a] = f
    return rows


ACTOR_MOVE_3D = 0x8004E094


def move3d_cases(cpu, rg, n=400):
    """actor_move_3d (0x8004e094), the game's own with collide_query stood
    in for -- answering four strewn words in turn, each asking's place
    caught: a creature laid at scratch as the current actor, its place and
    its three velocities (+0x50..+0x54, handed as the triple) strewn. Each
    row: x, y, z, vx, vy, vz, the four answers, x, y, z, vx, vy, vz after,
    how often it asked, the four askings' places (0s past the last), the
    answer, and 1."""
    act = SCRATCH + 0x600
    asked = []
    script = []

    def query(c):
        asked.append([s32(c.r[4]), s32(c.r[5]), s32(c.r[6])])
        return script[(len(asked) - 1) % len(script)]

    keep_actor, keep_hook = cpu.rd(CURRENT_ACTOR, 4), cpu.hooks.get(COLLIDE_QUERY)
    cpu.wr(CURRENT_ACTOR, 4, act)
    cpu.hooks[COLLIDE_QUERY] = query
    rows = []
    for _ in range(n):
        place = [rg.randrange(80 << 11), rg.randrange(-0x8000, 0x4000), rg.randrange(80 << 11)]
        vel = [rg.choice((0, 1, -1, rg.randrange(-0x100, 0x100), rg.randrange(-0x8000, 0x8000))) & 0xFFFF for _ in range(3)]
        script[:] = [rg.choice((0, 0, 1, 0x10, 0x80, -1)) for _ in range(4)]
        for k in range(3):
            cpu.wr(act + 0x2C + 4 * k, 4, place[k] & 0xFFFFFFFF)
            cpu.wr(act + 0x50 + 2 * k, 2, vel[k])
        asked.clear()
        ans = call(cpu, ACTOR_MOVE_3D, act + 0x50)
        where = [v for q in asked[:4] for v in q] + [0] * (3 * (4 - min(4, len(asked))))
        rows.append(place + vel + list(script) + [s32(cpu.rd(act + 0x2C + 4 * k, 4)) for k in range(3)]
                    + [cpu.rd(act + 0x50 + 2 * k, 2) for k in range(3)] + [len(asked)] + where + [ans, 1])
    cpu.wr(CURRENT_ACTOR, 4, keep_actor)
    if keep_hook is None:
        cpu.hooks.pop(COLLIDE_QUERY, None)
    else:
        cpu.hooks[COLLIDE_QUERY] = keep_hook
    return rows


FIND_FREE_SLOT, OBJECT_TABLE = 0x80046034, 0x80191A5C


def free_slot_cases(rg, n=400):
    """find_free_slot (0x80046034), the game's own, on a machine of its own
    (it lays the object table): the start -- the rings the game asks, 350,
    360, 370 and 380, and others -- the count of slots, 10, 16 and others,
    and the counter, -1 (pedestal_put_key's) among them; each slot's type
    (+6) 0xff or not and its +0x3c strewn, about the counter. Each row: the
    start, the count, the counter, the types, the +0x3cs, the slot it
    answers (-1 for none), and 1."""
    import mipsrun
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    rows = []
    for _ in range(n):
        count = rg.choice((10, 10, 16, rg.randrange(1, 17)))
        start = rg.choice((0x15E, 0x168, 0x172, 0x17C, rg.randrange(0, 396 - count)))
        counter = rg.choice((-1, rg.randrange(0x10000), rg.randrange(0x10)))
        free = rg.random() < 0.4
        types = [0xFF if free and rg.random() < 0.2 else rg.choice((0, 1, 0x95, 0x1FF, rg.randrange(0x10000)))
                 for _ in range(count)]
        types = [0xFE if t == 0xFF and not free else t for t in types]
        ages = [rg.choice((counter & 0xFFFF, (counter - 1) & 0xFFFF, (counter + 1) & 0xFFFF, rg.randrange(0x10000)))
                for _ in range(count)]
        for i in range(count):
            r = OBJECT_TABLE + 0x44 * (start + i)
            cpu.wr(r + 6, 2, types[i])
            cpu.wr(r + 0x3C, 2, ages[i])
        got = call(cpu, FIND_FREE_SLOT, start, count, counter) & 0xFFFFFFFF
        rows.append([start, count, counter] + types + ages + [-1 if got == 0 else (got - OBJECT_TABLE) // 0x44, 1])
    return rows


OBJECTS_CLEAR, DROP_COUNTS = 0x8004485C, 0x8019839A


def objects_clear_cases():
    """sub_8004485c, the game's own, on a machine of its own: the 396 slots
    of object_table laid with a pattern -- byte i of the table (i * m + c)
    & 0xff, for three m and c -- and the three drop counters (0x8019839a,
    9c, 9e) not 0. Each row: m, c, how many bytes it changed, each as its
    offset in the table and the byte after, the three counters after, and
    1."""
    import mipsrun
    ram = open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read()
    rows = []
    for m, c in ((0x9D, 0x37), (1, 0), (0x45, 0xFF)):
        cpu = mipsrun.CPU(ram)
        size = 0x44 * 396
        for i in range(size):
            cpu.wr(OBJECT_TABLE + i, 1, (i * m + c) & 0xFF)
        for k, v in enumerate((0x1234, 0x5678, 0x9ABC)):
            cpu.wr(DROP_COUNTS + 2 * k, 2, v)
        call(cpu, OBJECTS_CLEAR)
        diff = []
        for i in range(size):
            b = cpu.rd(OBJECT_TABLE + i, 1)
            if b != (i * m + c) & 0xFF:
                diff += [i, b]
        rows.append([m, c, len(diff) // 2] + diff + [cpu.rd(DROP_COUNTS + 2 * k, 2) for k in range(3)] + [1])
    return rows


ANNOUNCE, MESSAGE_RING, MESSAGE_PUT, MESSAGE_AMOUNTS = 0x80041EEC, 0x801AEAED, 0x801AEAF6, 0x801AEAD8


def announce_cases(cpu, rg, n=400):
    """announce (0x80041eec), the game's own: the message ring's eight bytes
    (0x801aeaed, 0xff for empty), its put index (0x801aeaf6) and the gold
    amounts (0x801aead8) strewn, and the code and value handed it -- gold
    (0x19), the codes either side of 0xf0, under 0 and past a byte, values
    past a halfword among them; the three put back after. Each row: the
    code, the value, the put index, the ring, the amounts, the three after,
    and 1."""
    keep = [cpu.rd(MESSAGE_RING + i, 1) for i in range(8)] + [cpu.rd(MESSAGE_PUT, 1)] \
        + [cpu.rd(MESSAGE_AMOUNTS + 2 * i, 2) for i in range(8)]
    rows = []
    for _ in range(n):
        ring = [0xFF if rg.random() < 0.6 else rg.randrange(0xF0) for _ in range(8)]
        put = rg.randrange(8)
        amounts = [rg.randrange(0x10000) for _ in range(8)]
        code = rg.choice((0x19, 0x19, 0, 1, 0x10, 0xEF, 0xF0, 0xFF, rg.randrange(0xF0), rg.randrange(-5, 0),
                          rg.randrange(0x100, 0x10000)))
        value = rg.choice((0, 1, 100, 0xFFFF, rg.randrange(0x10000), rg.randrange(0x10000, 1 << 24)))
        for i in range(8):
            cpu.wr(MESSAGE_RING + i, 1, ring[i])
            cpu.wr(MESSAGE_AMOUNTS + 2 * i, 2, amounts[i])
        cpu.wr(MESSAGE_PUT, 1, put)
        call(cpu, ANNOUNCE, code, value)
        rows.append([code, value, put] + ring + amounts + [cpu.rd(MESSAGE_PUT, 1)]
                    + [cpu.rd(MESSAGE_RING + i, 1) for i in range(8)]
                    + [cpu.rd(MESSAGE_AMOUNTS + 2 * i, 2) for i in range(8)] + [1])
    for i in range(8):
        cpu.wr(MESSAGE_RING + i, 1, keep[i])
        cpu.wr(MESSAGE_AMOUNTS + 2 * i, 2, keep[9 + i])
    cpu.wr(MESSAGE_PUT, 1, keep[8])
    return rows


ACTOR_WAKE, GRID_MARK = 0x8004B698, 0x80033C4C
WAKE_FIELDS = (("anim", 0xC, 1), ("clock", 0x18, 2), ("vst", 0xD, 1), ("op", 0xE, 1), ("phase", 0xF, 1),
               ("rec", 0x60, 4), ("vx", 0x50, 2), ("vy", 0x52, 2), ("vz", 0x54, 2), ("turn", 0x58, 2),
               ("b14", 0x14, 1), ("fade", 0x16, 2), ("b13", 0x13, 1), ("radius", 0x1C, 2), ("height", 0x1E, 2),
               ("prev", 0x10, 1), ("step", 0x66, 2), ("aim", 0x64, 2), ("sub", 0x70, 2), ("n72", 0x72, 2))


def wake_cases(rg, n=300):
    """actor_wake (0x8004b698), the game's own, on a machine of its own (it
    lays kinds over the entity table), rand and grid_mark stood in for: a
    creature laid at scratch, every field it might touch strewn, and its
    kind's model byte, radius, height and flags (+0x34). Each row: the
    model byte, radius, height and flags, then each of WAKE_FIELDS before
    and after, in turn, and 1."""
    import mipsrun
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    cpu.hooks[RAND] = lambda c: 0x1234
    cpu.hooks[GRID_MARK] = lambda c: 0
    act = SCRATCH + 0x600
    rows = []
    for _ in range(n):
        k = rg.randrange(0x20)
        kind = ENTITY_TABLE + 120 * k
        model = rg.choice((0x31, 0x32, rg.randrange(0x100)))
        radius, height = rg.randrange(0x10000), rg.randrange(0x10000)
        flags = rg.choice((0, 0x80, 0x10, 0x90, rg.randrange(1 << 32)))
        cpu.wr(kind, 1, model)
        cpu.wr(kind + 0x12, 2, radius)
        cpu.wr(kind + 0x14, 2, height)
        cpu.wr(kind + 0x34, 4, flags)
        cpu.wr(act + 2, 1, k)
        cpu.wr(act + 5, 1, rg.randrange(0x100))
        before = []
        for name, off, size in WAKE_FIELDS:
            v = rg.randrange(1 << (8 * size))
            cpu.wr(act + off, size, v)
            before.append(v)
        call(cpu, ACTOR_WAKE, act)
        after = [cpu.rd(act + off, size) for name, off, size in WAKE_FIELDS]
        rows.append([model, radius, height, flags & 0xFFFFFFFF] + [v for pair in zip(before, after) for v in pair] + [1])
    return rows


UNTINT_AT, UNTINT_END = 0x80050534, 0x80050588
FADE_FIRST_AT, FADE_ON_AT, FADE_END = 0x80052B24, 0x80052B50, 0x80052BD0


def tint_cases(cpu, rg, n=200):
    """Two stretches of actor_tick, the game's own over a creature laid at
    scratch as $s3: the tint taken off (0x80050534 to 0x80050588) over its
    model byte (+1), flags (+0x28) and light bytes (+0x13, +0x14, +0x16),
    and the fading -- its first frame (0x80052b24) and the next ones
    (0x80052b50), both to 0x80052bd0 -- over the light bytes, the fade
    about 0x1000. Each row: which (0 the tint, 1 the fading's first frame,
    2 a later one), the model byte, the flags, +0x13, +0x14, +0x16, the
    three after, and 1."""
    import mipsrun
    act = SCRATCH + 0x600
    rows = []
    for _ in range(n):
        for which, at, end in ((0, UNTINT_AT, UNTINT_END), (1, FADE_FIRST_AT, FADE_END), (2, FADE_ON_AT, FADE_END)):
            model = rg.choice((0x31, 0x32, 0x33, rg.randrange(0x100)))
            flags = rg.choice((0, 0x80, rg.randrange(1 << 32)))
            b13, b14 = rg.randrange(0x100), rg.randrange(0x100)
            fade = rg.choice((0, 0x400, 0xF40, 0xFFF, 0x1000, 0x1001, 0x7FFF, 0x8000, rg.randrange(0x10000)))
            cpu.wr(act + 1, 1, model)
            cpu.wr(act + 0x28, 4, flags)
            cpu.wr(act + 0x13, 1, b13)
            cpu.wr(act + 0x14, 1, b14)
            cpu.wr(act + 0x16, 2, fade)
            cpu.r[19] = act                    # $s3, the creature
            cpu.r[29] = mipsrun.STACK - 0x200
            cpu.pc = at
            steps = 0
            while cpu.pc != end:
                cpu.step()
                steps += 1
                if steps > 1000:
                    raise RuntimeError("the tint ran away")
            rows.append([which, model, flags, b13, b14, fade, cpu.rd(act + 0x13, 1), cpu.rd(act + 0x14, 1),
                         cpu.rd(act + 0x16, 2), 1])
    cpu.r[29] = mipsrun.STACK
    return rows


VOLLEY_AT, VOLLEY_END, ANIM_EFFECTS = 0x80052484, 0x800525E0, 0x8004F414


def volley_cases(cpu, rg, n=300):
    """actor_tick's volley (0x80052484 to 0x800525e0), the game's own with
    actor_animation_effects stood in for -- each call caught: its code (an
    entry, -1 for an 0x8002, -2 for an 0x8004), its three arguments and the
    halfword two on from the pointer it is handed (0 for an 0x8004) -- over
    a record laid at scratch as $s4 whose list at +0x1a is strewn with
    plain entries, 0x8000, 0x8001 n (n 1 to 3), 0x8003 n with n words and
    0x8002/0x8004 with three, plain entries after it, and the creature's
    +0x72 at an entry's start. Each row: +0x72, the list's length, the
    list, how many calls, each call's five, +0x72 after, and 1."""
    import mipsrun
    act, rec = SCRATCH + 0x600, SCRATCH + 0x700
    fires = []

    def effects(c):
        code, sp = s32(c.r[6]), c.r[29]
        if code == -1:
            fires.append([-1, s32(c.r[7]), s32(c.rd(sp + 0x10, 4)), s32(c.rd(sp + 0x14, 4)),
                          c.rd(c.rd(sp + 0x18, 4) + 4, 2)])
        elif code == -2:
            fires.append([-2, c.r[7] & 0xFFFFFFFF, c.rd(sp + 0x10, 4), c.rd(sp + 0x14, 4), 0])
        else:
            fires.append([code, 0, 0, 0, c.rd(c.r[7] + 4, 2)])
        return 0

    keep = cpu.hooks.get(ANIM_EFFECTS)
    cpu.hooks[ANIM_EFFECTS] = effects
    rows = []
    while len(rows) < n:
        def plain():
            return rg.randrange(0x7FFF)
        lst, starts = [plain()], [0]
        length = rg.randrange(2, 20)
        while len(lst) < length:
            starts.append(len(lst))
            r = rg.random()
            if r < 0.4:
                lst.append(plain())
            elif r < 0.5:
                lst.append(0x8000)
            elif r < 0.62:
                lst += [0x8001, rg.randrange(1, 4)]
            elif r < 0.75:
                k = rg.randrange(0, 3)
                lst += [0x8003, k] + [plain() for _ in range(k)]
            else:
                lst += [rg.choice((0x8002, 0x8004))] + [rg.randrange(0x10000) for _ in range(3)]
        lst += [plain() for _ in range(16)]
        n72 = rg.choice(starts)
        for i, h in enumerate(lst):
            cpu.wr(rec + 0x1A + 2 * i, 2, h)
        cpu.wr(act + 0x72, 2, n72)
        fires.clear()
        cpu.r[19], cpu.r[20], cpu.r[17] = act, rec, 1       # $s3 the creature, $s4 the record, $s1 1
        cpu.r[29] = mipsrun.STACK - 0x200
        cpu.pc = VOLLEY_AT
        steps = 0
        while cpu.pc != VOLLEY_END and steps < 50000:
            cpu.step()
            steps += 1
        if cpu.pc != VOLLEY_END:
            continue
        rows.append([n72, len(lst)] + lst + [len(fires)] + [v for f in fires for v in f]
                    + [cpu.rd(act + 0x72, 2), 1])
    cpu.r[29] = mipsrun.STACK
    if keep is None:
        cpu.hooks.pop(ANIM_EFFECTS, None)
    else:
        cpu.hooks[ANIM_EFFECTS] = keep
    return rows


COLLIDE_SURFACE = 0x80033B10


def surface_cases(rg, n=600):
    """collide_surface (0x80033b10), the game's own -- select_cell_layer and
    tile_collision within -- over level 0's collision as the snapshot holds
    it, on a machine of its own: places strewn over the grid, heights about
    either layer's floor, and radii and heights the callers hand (the
    player's 0x320 and 0x6a4 among them). Each row: x, y, z, the radius,
    the height, the surface it answers, the layer it took (2 for the upper,
    collision_layer_offset not 0; else 1), and 1."""
    import mipsrun
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    rows = []
    for _ in range(n):
        x, z = rg.randrange(80 << 11), rg.randrange(80 << 11)
        cell = LEVEL_GRID + (z >> 11) * 800 + (x >> 11) * 10
        floor = -(cpu.rd(cell + rg.choice((1, 6)), 1) << 7)
        y = floor + rg.choice((0, -1, 1, rg.randrange(-0x800, 0x400), rg.randrange(-0x4000, 0x4000)))
        r = rg.choice((0x320, 0x100, 0x200, rg.randrange(0x40, 0x800)))
        h = rg.choice((0x6A4, 0x400, rg.randrange(0x100, 0x1000)))
        got = call(cpu, COLLIDE_SURFACE, x, y, z, r, h)
        rows.append([x, y, z, r, h, got, 2 if cpu.rd(LAYER_OFFSET, 2) != 0 else 1, 1])
    return rows


def creature_surface_cases(rg, n=600):
    """collide_surface (0x80033b10) as actor_move_vertical asks it for a
    creature: its height with the creature's flags 0xc000 in the top bits
    (0x80000000 makes the water's plane, shape opcode 0x18, a floor,
    0x40000000 a ceiling), the game's own over level 0's collision as the
    snapshot holds it, on a machine of its own -- at the cells whose shape
    has a water plane (coll00.json's), heights about the water and the
    floor, the four settings of the two bits. Each row: x, y, z, the
    radius, the height, the flags (0, 0x4000, 0x8000, 0xc000), the surface,
    collision_scratch, collision_layer_offset, and 1."""
    import mipsrun
    lvl = json.load(open(os.path.join(ROOT, "out", "godot", "coll00.json")))
    cells, shapes = lvl["cells"], lvl["shapes"]
    water = []
    for i in range(0, len(cells), 3):
        sh = shapes.get(str(cells[i]))
        if sh:
            for ins in sh.get("ins", []):
                if int(ins[0]) == 0x18:
                    water.append((i // 6, -128 * cells[i + 2], int(ins[1][0])))
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    rows = []
    for _ in range(n):
        cell, base, level = rg.choice(water)
        x = ((cell % 80) << 11) + rg.randrange(0x800)
        z = ((cell // 80) << 11) + rg.randrange(0x800)
        y = rg.choice((base + level, base)) + rg.choice((0, -1, 1, rg.randrange(-0x400, 0x400)))
        r = rg.choice((0x100, 0x200, 0x320, rg.randrange(0x40, 0x600)))
        h = rg.choice((0x400, 0x6A4, rg.randrange(0x100, 0x1000)))
        fl = rg.choice((0, 0x4000, 0x8000, 0xC000))
        got = call(cpu, COLLIDE_SURFACE, x, y, z, r, h | (fl << 16))
        rows.append([x, y, z, r, h, fl, got, s32(cpu.rd(LAYER_BASE, 4)), cpu.rd(LAYER_OFFSET, 2), 1])
    return rows


COLLIDE_WRAPPER_ACTOR, COLLISION_SURFACE = 0x80033D08, 0x801E6474


def probe_floor_cases(rg, n=600):
    """collide_wrapper_actor (0x80033d08) as actor_move_horizontal's two
    probes ask it and read collision_surface after: a creature's radius and
    its height with its flags' two bits in the top, the game's own over
    level 0's collision as the snapshot holds it, on a machine of its own --
    half the places at the water's cells, half strewn over the grid, heights
    about the floors. Each row: x, y, z, the radius, the height, the flags,
    the surface, and 1."""
    import mipsrun
    lvl = json.load(open(os.path.join(ROOT, "out", "godot", "coll00.json")))
    cells, shapes = lvl["cells"], lvl["shapes"]
    water = []
    for i in range(0, len(cells), 3):
        sh = shapes.get(str(cells[i]))
        if sh and any(int(ins[0]) == 0x18 for ins in sh.get("ins", [])):
            water.append(i // 6)
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    rows = []
    for _ in range(n):
        if rg.random() < 0.5:
            cell = rg.choice(water)
            x = ((cell % 80) << 11) + rg.randrange(0x800)
            z = ((cell // 80) << 11) + rg.randrange(0x800)
        else:
            x, z = rg.randrange(80 << 11), rg.randrange(80 << 11)
        grid = LEVEL_GRID + (z >> 11) * 800 + (x >> 11) * 10
        y = -(cpu.rd(grid + rg.choice((1, 6)), 1) << 7) + rg.choice((0, -1, 1, rg.randrange(-0x800, 0x400)))
        r = rg.choice((0x100, 0x200, 0x320, rg.randrange(0x40, 0x600)))
        h = rg.choice((0x400, 0x6A4, rg.randrange(0x100, 0x1000)))
        fl = rg.choice((0, 0, 0x4000, 0x8000, 0xC000))
        call(cpu, COLLIDE_WRAPPER_ACTOR, x, y, z, r, h | (fl << 16))
        rows.append([x, y, z, r, h, fl, s32(cpu.rd(COLLISION_SURFACE, 4)), 1])
    return rows


def creature_query_cases(rg, n=600):
    """collide_query (0x80033f38) as a creature asks it, collision_layers'
    0x93, the game's own over level 0's collision as the snapshot holds it,
    on a machine of its own with no creature in the actor table and the
    player far off -- so the tiles (1) and the fence (2) alone answer: half
    the places at the water's cells, half strewn, heights about the floors,
    a creature's radius and its height with its flags' two bits. Each row:
    x, y, z, the radius, the height, the flags, the mask, collision_surface,
    and 1."""
    import mipsrun
    lvl = json.load(open(os.path.join(ROOT, "out", "godot", "coll00.json")))
    cells, shapes = lvl["cells"], lvl["shapes"]
    water = []
    for i in range(0, len(cells), 3):
        sh = shapes.get(str(cells[i]))
        if sh and any(int(ins[0]) == 0x18 for ins in sh.get("ins", [])):
            water.append(i // 6)
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    for k in range(200):
        cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * k + 9, 1, 0)      # actor_spot_taken asks +9 alone
    for k, v in enumerate((-0x100000, 0, -0x100000)):
        cpu.wr(PLAYER_POS + 4 * k, 4, v & 0xFFFFFFFF)
    rows = []
    for _ in range(n):
        if rg.random() < 0.5:
            cell = rg.choice(water)
            x = ((cell % 80) << 11) + rg.randrange(0x800)
            z = ((cell // 80) << 11) + rg.randrange(0x800)
        else:
            x, z = rg.randrange(80 << 11), rg.randrange(80 << 11)
        grid = LEVEL_GRID + (z >> 11) * 800 + (x >> 11) * 10
        y = -(cpu.rd(grid + rg.choice((1, 6)), 1) << 7) + rg.choice((0, -1, 1, rg.randrange(-0x800, 0x400)))
        r = rg.choice((0x100, 0x200, 0x320, rg.randrange(0x40, 0x600)))
        h = rg.choice((0x400, 0x6A4, rg.randrange(0x100, 0x1000)))
        fl = rg.choice((0, 0, 0x4000, 0x8000, 0xC000))
        mask = call(cpu, COLLIDE_QUERY, x, y, z, r, h | (fl << 16), 0x93)
        rows.append([x, y, z, r, h, fl, mask, s32(cpu.rd(COLLISION_SURFACE, 4)), 1])
    return rows


GRID_MARK, COLLIDE_ACTOR = 0x80033C4C, 0x801E648C


def creature_others_cases(rg, n=600):
    """collide_query as a creature asks it (0x93) with others about: on a
    machine of its own every cell's count taken off, then up to six creatures
    strewn round the asker -- up or not, dying or not, parts (the asker's or
    another's) with a lift, radii past 0x800 now and then -- and the player;
    grid_mark the game's own for each that is up and for the player, the
    asker's own off, and one more on the cell asked about now and then for an
    object. Each row: x, y, z, the asker's slot, radius and height, the
    object's mark, the player's three, the count of the others and ten
    numbers each -- slot, +9, +0xe, flags, +0x22, +0x26, x, y, z, radius --
    their heights, the mask's 0x90, collide_actor when 0x10 is in it (else
    -1), and 1."""
    import mipsrun
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    for c in range(6400):
        a = LEVEL_GRID + 10 * c + 2
        cpu.wr(a, 1, cpu.rd(a, 1) & 3)
    for k in range(200):
        cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * k + 9, 1, 0)
    cpu.wr(SKIP_MASK, 1, 0)
    rows = []
    for _ in range(n):
        x, z = rg.randrange(0x4000, 0x24000), rg.randrange(0x4000, 0x24000)
        cell = LEVEL_GRID + (z >> 11) * 800 + (x >> 11) * 10
        y = -(cpu.rd(cell + 1, 1) << 7) + rg.choice((0, rg.randrange(-0x400, 0x100)))
        big = rg.random() < 0.5
        r = rg.choice((2400, 4096, rg.randrange(0x800, 0x1200))) if big else rg.choice((0x100, 0x320, rg.randrange(0x800)))
        h = rg.choice((0x400, 0x6A4, rg.randrange(0x100, 0x1000)))
        slots = rg.sample(range(200), rg.randrange(1, 8))
        me, rest = slots[0], sorted(slots[1:])
        reach = r + 0x900
        near = lambda: [x + rg.randrange(-reach, reach), y + rg.randrange(-0x500, 0x500), z + rg.randrange(-reach, reach)]
        player = near() if rg.random() < 0.7 else [-0x100000, 0, -0x100000]
        obj = 1 if rg.random() < 0.15 else 0
        if obj:
            cpu.wr(cell + 2, 1, cpu.rd(cell + 2, 1) + 4)
        for i, v in enumerate(player):
            cpu.wr(PLAYER_POS + 4 * i, 4, v & 0xFFFFFFFF)
        marked = [(player[0], player[2], 0x320)]
        flat, tall = [], []
        cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * me + 9, 1, 1)
        for i, v in enumerate((x, y, z)):       # the asker stands where it asks, which skips it
            cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * me + 0x2C + 4 * i, 4, v & 0xFFFFFFFF)
        cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * me + 0x28, 4, 0)
        cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * me + 0x1C, 2, r)
        cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * me + 0x1E, 2, h)
        for k in rest:
            a = ACTOR_TABLE + ACTOR_STRIDE * k
            at = near()
            f = [k, rg.choice((1, 1, 1, 0)), rg.choice((0, 0, 0, 3)), rg.choice((0, 0, 0x10)),
                 rg.choice((me, me, rg.randrange(200))), rg.choice((0, rg.randrange(-0x800, 0x800)))] + at \
                + [rg.choice((0x100, 0x200, rg.randrange(0x800), 2400))]
            tall.append(rg.choice((0x400, 0x800, rg.randrange(0x1000))))
            for off, w, v in ((9, 1, f[1]), (0xE, 1, f[2]), (0x28, 4, f[3]), (0x22, 2, f[4]), (0x26, 2, f[5]),
                              (0x2C, 4, at[0]), (0x30, 4, at[1]), (0x34, 4, at[2]), (0x1C, 2, f[9]),
                              (0x1E, 2, tall[-1])):
                cpu.wr(a + off, w, v & ((1 << 8 * w) - 1))
            if f[1] == 1:
                marked.append((at[0], at[2], f[9]))
            flat += f
        for m in marked:
            call(cpu, GRID_MARK, *m, 1)
        cpu.wr(CURRENT_ACTOR, 4, ACTOR_TABLE + ACTOR_STRIDE * me)
        cpu.wr(CURRENT_INDEX, 4, me)
        mask = call(cpu, COLLIDE_QUERY, x, y, z, r, h, 0x93)
        hit = s32(cpu.rd(COLLIDE_ACTOR, 4)) if mask & 0x10 else -1
        for m in marked:
            call(cpu, GRID_MARK, *m, -1)
        if obj:
            cpu.wr(cell + 2, 1, cpu.rd(cell + 2, 1) - 4)
        for k in slots:
            cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * k + 9, 1, 0)
        rows.append([x, y, z, me, r, h, obj] + player + [len(rest)] + flat + tall + [mask & 0x90, hit, 1])
    return rows


def let_go_cases(rg, n=600):
    """collide_query as a part let go asks it (actor_tick 0x80052ccc), 0x81:
    the tiles and the player, the game's own over level 0's collision, the
    cells' counts taken off, the player's marks grid_mark's and one more on
    the cell now and then. Each row: x, y, z, the radius and height, that
    mark, the player's three, the mask and 1."""
    import mipsrun
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    for c in range(6400):
        a = LEVEL_GRID + 10 * c + 2
        cpu.wr(a, 1, cpu.rd(a, 1) & 3)
    rows = []
    for _ in range(n):
        x, z = rg.randrange(0x1000, 0x27000), rg.randrange(0x1000, 0x27000)
        cell = LEVEL_GRID + (z >> 11) * 800 + (x >> 11) * 10
        y = -(cpu.rd(cell + rg.choice((1, 6)), 1) << 7) + rg.choice((0, -1, 1, rg.randrange(-0x800, 0x400)))
        r, h = rg.choice((0x100, 0x320, rg.randrange(0x900))), rg.choice((0x400, 0x6A4, rg.randrange(0x100, 0x1000)))
        reach = r + 0x500
        player = [v + rg.randrange(-reach, reach) for v in (x, y, z)] if rg.random() < 0.7 else [-0x100000, 0, -0x100000]
        obj = int(rg.random() < 0.3)
        cpu.wr(cell + 2, 1, cpu.rd(cell + 2, 1) + 4 * obj)
        for i, v in enumerate(player):
            cpu.wr(PLAYER_POS + 4 * i, 4, v & 0xFFFFFFFF)
        call(cpu, GRID_MARK, player[0], player[2], 0x320, 1)
        mask = call(cpu, COLLIDE_QUERY, x, y, z, r, h, 0x81)
        call(cpu, GRID_MARK, player[0], player[2], 0x320, -1)
        cpu.wr(cell + 2, 1, cpu.rd(cell + 2, 1) - 4 * obj)
        rows.append([x, y, z, r, h, obj] + player + [mask, 1])
    return rows


MOVE_HORIZONTAL = 0x8004DBC8


def creature_step_cases(rg, n=900):
    """actor_move_horizontal whole, the game's own with its own queries, over
    level 0's collision as creature_others_cases has it: a creature strewn,
    three times in four where a step or two takes it into something, its
    speed, size, flags' two bits, +0xd and the call's flags strewn; the
    player and one more creature near it now and then. Each row: x, y, z,
    the radius, the height, the flags, +0xd, the call's flags, the speed's x
    and z, the player's three, whether the other is there and its x, y, z,
    radius and height; then what it answers, the x and z it leaves, the
    speed's two, and 1."""
    import mipsrun
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    for c in range(6400):
        a = LEVEL_GRID + 10 * c + 2
        cpu.wr(a, 1, cpu.rd(a, 1) & 3)
    for k in range(200):
        cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * k + 9, 1, 0)
    cpu.wr(SKIP_MASK, 1, 0)
    me, it = ACTOR_TABLE, ACTOR_TABLE + ACTOR_STRIDE
    cpu.wr(CURRENT_ACTOR, 4, me)
    cpu.wr(CURRENT_INDEX, 4, 0)
    vel = 0x801FB000
    rows, seen = [], {}
    tries = 0
    while len(rows) < n:
        tries += 1
        x, z = rg.randrange(0x1000, 0x27000), rg.randrange(0x1000, 0x27000)
        cell = LEVEL_GRID + (z >> 11) * 800 + (x >> 11) * 10
        lay = rg.choice((1, 6))
        if cpu.rd(cell + lay + 2, 1) == 0xFF:
            continue
        y = -(cpu.rd(cell + lay, 1) << 7) + rg.choice((0, 0, 0, -0x10, rg.randrange(-0x400, 0x100)))
        r = rg.choice((0x100, 0x200, 0x320, rg.randrange(0x40, 0x600)))
        h = rg.choice((0x400, 0x6A4, rg.randrange(0x100, 0x1000)))
        fl = rg.choice((0, 0, 0, 0, 0x4000, 0x8000, 0xC000))
        vst = rg.choice((0, 0, 0, 0x10, 0x60))
        how = rg.choice((1, 3, 5, 7, 0xD, 0x13, 0x21, 0x29, rg.randrange(0x40)))
        top = rg.choice((0x60, 0x100, 0x300))
        vx, vz = rg.choice((0, rg.randrange(-top, top + 1))), rg.randrange(-top, top + 1)
        near = lambda: [x + rg.randrange(-0x700, 0x700), y + rg.randrange(-0x200, 0x200), z + rg.randrange(-0x700, 0x700)]
        player = near() if rg.random() < 0.25 else [-0x100000, 0, -0x100000]
        other = rg.random() < 0.2
        o = near() + [rg.choice((0x100, 0x320, 0x500)), rg.choice((0x400, 0x800))]
        for i, v in enumerate(player):
            cpu.wr(PLAYER_POS + 4 * i, 4, v & 0xFFFFFFFF)
        for a, up, q in ((me, 1, [x, y, z, r, h]), (it, int(other), o)):
            cpu.wr(a + 9, 1, up)
            cpu.wr(a + 0xE, 1, 0)
            for i in range(3):
                cpu.wr(a + 0x2C + 4 * i, 4, q[i] & 0xFFFFFFFF)
            cpu.wr(a + 0x1C, 2, q[3])
            cpu.wr(a + 0x1E, 2, q[4])
            cpu.wr(a + 0x28, 4, fl if a == me else 0)
            cpu.wr(a + 0x22, 2, 0xFFFF)
        cpu.wr(me + 0xD, 1, vst)
        for i, v in enumerate((vx, 0, vz)):
            cpu.wr(vel + 2 * i, 2, v & 0xFFFF)
        marked = [(player[0], player[2], 0x320)] + ([(o[0], o[2], o[3])] if other else [])
        for m in marked:
            call(cpu, GRID_MARK, *m, 1)
        try:
            got = s32(cpu.call(MOVE_HORIZONTAL, vel, how, limit=200_000))
        except mipsrun.Stop:                     # it goes round for ever
            cpu.r[29] = mipsrun.STACK
            got = None
        for m in marked:
            call(cpu, GRID_MARK, *m, -1)
        cpu.wr(it + 9, 1, 0)
        # a clear step now and then is enough, and a fence is worth more than a wall
        if got is None or rg.random() < (0.8 if got == 0 else 0 if got & 2 else 0.4):
            continue
        seen[got & 0x1FF] = seen.get(got & 0x1FF, 0) + 1
        rows.append([x, y, z, r, h, fl, vst, how, vx, vz] + player + [int(other)] + o
                    + [got, s32(cpu.rd(me + 0x2C, 4)), s32(cpu.rd(me + 0x34, 4)), s16(cpu.rd(vel, 2)),
                       s16(cpu.rd(vel + 4, 2)), 1])
    return rows


ACTOR_VERTEX_POINT, ACTOR_TARGET, ACTOR_BLOW = 0x8004EDE0, 0x8004EEE0, 0x8004D254
ENTITY_TABLE, PLAYER_TAKE_HIT = 0x8018C7E8, 0x8002AB18


def creature_point_cases(rg, n=400):
    """actor_vertex_point and sub_8004eee0, the game's own, over an actor with
    its model one of the snapshot's level's (or none loaded), its animation,
    clock, scales, angles, size and flags strewn, and the entity's mark.
    Each row: which (0 the vertex, 1 the target), the model, the animation,
    the clock, the vertex, the three scales, the three angles, the radius,
    the height, flags & 3, the actor's place and the mark's three; the point
    -- for a target the place it answers -- and 1. A target of flags 3,
    which the game answers with address 2, is left out."""
    import anim
    import mipsrun
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    there = {}
    for k in range(200):
        a = ACTOR_TABLE + ACTOR_STRIDE * k
        m = cpu.rd(a + 1, 1)
        p = cpu.rd(anim.MODEL_TABLE + 4 * (m + 0x80), 4)
        if cpu.rd(a + 9, 1) != 0xFF and 0x80000000 <= p < 0x80200000:
            there[m] = anim.Model(bytes(cpu.ram[p & 0x1FFFFF:]))
    used = {cpu.rd(ACTOR_TABLE + ACTOR_STRIDE * k + 1, 1) for k in range(200)}
    empty = [m for m in range(0x70) if m not in used and cpu.rd(anim.MODEL_TABLE + 4 * (m + 0x80), 4) == 0]
    me, out = ACTOR_TABLE, 0x801FB000
    ent = ENTITY_TABLE + 120 * 5
    rows = []
    for i in range(n):
        which = i & 1
        m = rg.choice(sorted(there)) if not empty or rg.random() < 0.9 else rg.choice(empty)
        md = there.get(m)
        an = rg.choice((0x80, rg.randrange(md.nanim) if md is not None and md.nanim else 0x80))
        clock, vx = rg.randrange(0x1000), rg.randrange(md.nvert) if md is not None else 0
        scale = [rg.choice((0x1000, rg.randrange(0x400, 0x1C00))) for _ in range(3)]
        ang = [rg.choice((0, rg.randrange(0x1000), rg.randrange(0x10000))) for _ in range(3)]
        r, h, fl = rg.randrange(0x40, 0x600), rg.randrange(0x100, 0x1000), rg.choice((0, 1, 1, 2, 2, 2))
        at = [rg.randrange(-0x8000, 0x28000) for _ in range(3)]
        mark = [rg.randrange(-0x600, 0x600) for _ in range(3)]
        cpu.wr(me + 1, 1, m)
        cpu.wr(me + 2, 1, 5)
        cpu.wr(me + 0xC, 1, an)
        cpu.wr(me + 0x18, 2, clock)
        cpu.wr(me + 0x1C, 2, r)
        cpu.wr(me + 0x1E, 2, h)
        cpu.wr(me + 0x28, 4, fl)
        for k in range(3):
            cpu.wr(me + 0x2C + 4 * k, 4, at[k] & 0xFFFFFFFF)
            cpu.wr(me + 0x40 + 2 * k, 2, ang[k])
            cpu.wr(me + 0x48 + 2 * k, 2, scale[k])
            cpu.wr(ent + 0xC + 2 * k, 2, mark[k] & 0xFFFF)
        p = out
        if which == 0:
            cpu.call(ACTOR_VERTEX_POINT, me, vx, out)
        else:
            p = cpu.call(ACTOR_TARGET, me, out)
        rows.append([which, m, an, clock, vx] + scale + ang + [r, h, fl] + at + mark
                    + [s32(cpu.rd(p + 4 * k, 4)) for k in range(3)] + [1])
    return rows


def actor_blow_cases(cpu, rg, n=400):
    """actor_blow, the game's own, player_take_hit stood in for and its
    arguments kept: the creature and the player strewn about each other, the
    creature's yaw, and the eight arguments an arm hands over. Each row: the
    creature's place and yaw, the player's place, the eight; the answer and,
    where it struck, player_take_hit's eleven and the place its twelfth
    points at; and 1."""
    me, hits = ACTOR_TABLE, []

    def take(c):
        sp = c.r[29]
        at = c.rd(sp + 0x2C, 4)
        hits.append([c.r[4 + k] & 0xFFFFFFFF for k in range(4)] + [c.rd(sp + 0x10 + 4 * k, 4) for k in range(7)]
                    + [s32(c.rd(at + 4 * k, 4)) for k in range(3)])
        return 0

    keep = bytes(cpu.ram[me & 0x1FFFFF:(me & 0x1FFFFF) + ACTOR_STRIDE])
    keep_at = [cpu.rd(PLAYER_POS + 4 * k, 4) for k in range(3)]
    keep_cur = cpu.rd(CURRENT_ACTOR, 4)
    cpu.wr(CURRENT_ACTOR, 4, me)
    cpu.hooks[PLAYER_TAKE_HIT] = take
    rows = []
    for _ in range(n):
        at = [rg.randrange(0x4000, 0x24000), rg.randrange(-0x5000, 0), rg.randrange(0x4000, 0x24000)]
        reach = rg.choice((0x18, 0x30, 0x40, rg.randrange(0x100)))
        to = [at[0] + rg.randrange(-0xC00, 0xC00), at[1] + rg.choice((0, rg.randrange(-0xA00, 0xA00))),
              at[2] + rg.randrange(-0xC00, 0xC00)]
        yaw = rg.randrange(0x1000)
        args = [rg.choice((0, 0, 0, rg.randrange(0x20))), reach, rg.choice((0, 0x10, 0x40, rg.randrange(0x100))),
                rg.choice((0x20, 0x40, 0x80, 0xFF, rg.randrange(0x100)))] + [rg.randrange(0x200) for _ in range(3)] \
            + [rg.randrange(0x100)]
        for k in range(3):
            cpu.wr(me + 0x2C + 4 * k, 4, at[k] & 0xFFFFFFFF)
            cpu.wr(PLAYER_POS + 4 * k, 4, to[k] & 0xFFFFFFFF)
        cpu.wr(me + 0x42, 2, yaw)
        del hits[:]
        got = cpu.call(ACTOR_BLOW, *args)
        rows.append(at + [yaw] + to + args + [got] + [v for h in hits for v in h] + [1])
    del cpu.hooks[PLAYER_TAKE_HIT]
    cpu.ram[me & 0x1FFFFF:(me & 0x1FFFFF) + ACTOR_STRIDE] = keep
    cpu.wr(CURRENT_ACTOR, 4, keep_cur)
    for k in range(3):
        cpu.wr(PLAYER_POS + 4 * k, 4, keep_at[k])
    return rows


PLAYER_VERTICAL, APPLY_DAMAGE, LANDING_SOUND, PLAYER_THROW = 0x8002ED60, 0x8002A6F4, 0x8002ED1C, 0x80030A6C
PLANE_DEPTH_CHECK, WALKING_EFFECT, PLAYER_STEP, PLAYER_STATE = 0x80028D54, 0x801B25E0, 0x801B2600, 0x801B25E5
PLAYER_VERTICAL_FIELDS = ((0x801B25E8, 1), (0x801B2656, 2), (0x801B2654, 2), (0x801B2628, 2), (0x801B2650, 2),
                          (0x801B2652, 2), (0x801B264A, 2))     # vstate, vvel, crouch, nod, bob, its phase, the step
PLAYER_MOVE, PLACE_PLAYER = 0x8002F320, 0x8002B760
PLAYER_VELOCITY, PLAYER_FELL, PLAYER_CLOCK = 0x801B266C, 0x801B25ED, 0x801B2580
MOVE_LEVELS = (0, 2, 4, 7, 11, 13, 17, 23)
_move_levels = []        # those levels as the loader leaves them, which player_move_cases' rows name


def move_level(cpu, lv):
    """A level_cpu's grid and tile shapes as godot/collision.gd holds them,
    with its object table and type rows."""
    import collision
    import tiles
    grid = [cpu.rd(LEVEL_GRID + i, 1) for i in range(64000)]
    cells, occ, fence = [], [], []
    for c in range(6400):
        g = grid[10 * c:10 * c + 10]
        cells += [g[3], g[2] & 3, g[1], g[8], g[7] & 3, g[6]]
        occ.append(g[2] >> 2)
        fence.append((1 if g[4] & 0x40 else 0) | (2 if g[9] & 0x40 else 0))
    tail, offs = tiles.table(lv)
    shapes = {}
    for sid in range(256):                   # every shape: what opens stamps some the grid has not
        hdr, ins = tiles.shape(tail, offs[sid], sid)
        if hdr is not None:
            shapes[str(sid)] = {"scale": hdr[2], "ins": [[op, [collision.s16(a) for a in args]] for op, args in ins]}
    return {"level": lv, "cells": cells, "occ": occ, "fence": fence, "shapes": shapes,
            "table": bytes(cpu.rd(OBJECT_TABLE + i, 1) for i in range(OBJECT_STRIDE * 396)).hex(),
            "types": bytes(cpu.rd(OBJECT_TYPES + i, 1) for i in range(24 * 332)).hex()}


def _move_job(job):
    """player_move_cases on one level: (the level, then its four rows' lists)."""
    import mipsrun
    seed, li, lv, per = job
    rg = random.Random(seed * 100 + li)
    steps, heights, pushes, places = [], [], [], []
    cpu = mipsrun.level_cpu(lv)
    level = move_level(cpu, lv)
    for k in range(200):
        cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * k + 9, 1, 0)
    cpu.wr(SKIP_MASK, 1, 4)
    cpu.wr(CURRENT_OBJECT, 4, 0)
    cpu.wr(CURRENT_ACTOR, 4, 0)
    cpu.wr(CURRENT_INDEX, 4, 0xFFFFFFFF)
    log = []
    cpu.hooks[APPLY_DAMAGE] = lambda c: log.extend((2, s32(c.r[5])))
    cpu.hooks[LANDING_SOUND] = lambda c: log.extend((1, s16(cpu.rd(0x801B2656, 2))))
    cpu.hooks[PLAYER_THROW] = lambda c: log.extend((3, c.r[4]))
    cpu.hooks[PLANE_DEPTH_CHECK] = lambda c: 0
    solid = []
    for k in range(396):
        a = OBJECT_TABLE + OBJECT_STRIDE * k
        t = cpu.rd(a + 6, 2)
        if t != 0xFF and cpu.rd(a, 1) and (cpu.rd(OBJECT_TYPES + 24 * t + 4, 2) or cpu.rd(a + 3, 1) & 4):
            solid.append(a)
    done = {0: 0, 1: 0, 2: 0, 3: per // 2}
    while min(done.values()) < per:
        which = next(k for k in done if done[k] < per)
        if solid and rg.random() < 0.65:
            a = rg.choice(solid)
            x = s32(cpu.rd(a + 0x14, 4)) + rg.randrange(-0x600, 0x600)
            z = s32(cpu.rd(a + 0x1C, 4)) + rg.randrange(-0x600, 0x600)
        else:
            x, z = rg.randrange(0x1000, 0x27000), rg.randrange(0x1000, 0x27000)
        if not (0x800 <= x < 0x27800 and 0x800 <= z < 0x27800):
            continue
        cell = LEVEL_GRID + (z >> 11) * 800 + (x >> 11) * 10
        lay = rg.choice((0, 5))
        if cpu.rd(cell + lay + 3, 1) == 0xFF:
            continue
        y = -(cpu.rd(cell + lay + 1, 1) << 7) + rg.choice((0, 0, -0x10, rg.randrange(-0x400, 0x100)))
        if which:
            y += rg.choice((0, 0x90, -0x90, -0x180, -0x300, -0x600, -0x6000, rg.randrange(-0x800, 0x500)))
        state = rg.choice((0, 0, 0, 0x10))
        crowd = []
        for i in range(rg.choice((0, 0, 0, 1, 2))):
            crowd.append([x + rg.randrange(-0x700, 0x700), y + rg.randrange(-0x400, 0x900 if which else 0x200),
                          z + rg.randrange(-0x700, 0x700), rg.choice((0x100, 0x320, 0x500)),
                          rg.choice((0x400, 0x800)), rg.choice((0, 0, 0, 0x404))])
        for i in range(2):
            a = ACTOR_TABLE + ACTOR_STRIDE * i
            cpu.wr(a + 9, 1, int(i < len(crowd)))
            if i < len(crowd):
                cpu.wr(a + 0xE, 1, 0)
                cpu.wr(a + 0x22, 2, 0xFFFF)
                for off, w, v in zip((0x2C, 0x30, 0x34, 0x1C, 0x1E, 0x28), (4, 4, 4, 2, 2, 4), crowd[i]):
                    cpu.wr(a + off, w, v & ((1 << 8 * w) - 1))
        for i, v in enumerate((x, y, z)):
            cpu.wr(PLAYER_POS + 4 * i, 4, v & 0xFFFFFFFF)
        cpu.wr(PLAYER_STATE, 1, state)
        cpu.wr(PLAYER_LAYER, 2, lay)
        head = [li, x, y, z, state, lay, len(crowd)] + [v for c in crowd for v in c]
        for m in crowd:
            call(cpu, GRID_MARK, m[0], m[2], m[3], 1)
        del log[:]
        if which == 0:
            head += [rg.randrange(0x1000), rg.choice((0, 0x30, 0xC9, 0x150, -0xC9, rg.randrange(-0x190, 0x190)))]
            run = (PLAYER_HORIZONTAL, head[-2], head[-1] & 0xFFFFFFFF)
        elif which == 2:
            v = [rg.randrange(-0x1C2, 0x1C3), rg.choice((1, 1, 0x21, -0xC8, 0x12C, rg.randrange(-0xC8, 0x600))),
                 rg.randrange(-0x1C2, 0x1C3)]
            if rg.random() < 0.1:
                v = [w // 12 for w in v]
            for i, w in enumerate(v):
                cpu.wr(PLAYER_VELOCITY + 2 * i, 2, w & 0xFFFF)
            cpu.wr(PLAYER_FELL, 1, 0)
            head += v
            run = (PLAYER_MOVE,)
        elif which == 3:
            fields = [rg.randrange(0x100), rg.randrange(-0x500, 0x500), rg.randrange(0x2000)]
            for (at, w), v in zip(PLAYER_VERTICAL_FIELDS, fields[:2]):
                cpu.wr(at, w, v & ((1 << 8 * w) - 1))
            cpu.wr(PLAYER_CLOCK, 4, fields[2])
            head += fields
            run = (PLACE_PLAYER,)
        else:
            fields = [rg.choice((0, 0, 0x10, 0x20, 0x40, 0x40, 0x50)), 0, 0, 0, rg.randrange(0x60),
                      rg.randrange(0x1000), rg.choice((0, 0xC8, 0xC9, 0x150))]
            if fields[0]:
                fields[1] = rg.choice((0x28, 0x1D8, 0x1E0, 0x200, rg.randrange(-0x12C, 0x500)))
            if fields[0] in (0x40, 0x50):
                fields[2], fields[3] = rg.choice((0, 1, rg.randrange(0x300))), rg.randrange(0x200)
            for (at, w), v in zip(PLAYER_VERTICAL_FIELDS, fields):
                cpu.wr(at, w, v & ((1 << 8 * w) - 1))
            walking = rg.choice((1, 1, 1, 0))
            cpu.wr(WALKING_EFFECT, 1, walking)
            head += fields + [walking]
            run = (PLAYER_VERTICAL,)
        try:
            answer = cpu.call(*run, limit=400_000)
            hang = False
        except mipsrun.Stop:
            cpu.r[29] = mipsrun.STACK
            hang = True
        for m in crowd:
            call(cpu, GRID_MARK, m[0], m[2], m[3], -1)
        if hang:
            continue
        p = [s32(cpu.rd(PLAYER_POS + 4 * i, 4)) for i in range(3)]
        sx, sy, sz = (s16(cpu.rd(PLAYER_STEP + 2 * i, 2)) for i in range(3))
        if which == 0:
            if (p[0] - x, p[2] - z) == (sx, sz) and len(crowd) == 0 and rg.random() < 0.6:
                continue                             # a clear step
            steps.append(head + [p[0], p[2], cpu.rd(PLAYER_LAYER, 2), sx, sz, 1])
        elif which == 2:
            pushes.append(head + [answer] + p + [s16(cpu.rd(PLAYER_VELOCITY + 2 * i, 2)) for i in range(3)]
                          + [cpu.rd(PLAYER_FELL, 1), len(log) // 2, 1])
        elif which == 3:
            call(cpu, GRID_MARK, x, z, 0x320, -1)        # the mark it leaves of the player
            places.append(head + p + [cpu.rd(at, w) for at, w in PLAYER_VERTICAL_FIELDS[:2]]
                          + [cpu.rd(PLAYER_STATE, 1), cpu.rd(PLAYER_CLOCK, 4), 1])
        else:
            after = [cpu.rd(at, w) if w == 1 else s16(cpu.rd(at, w)) for at, w in PLAYER_VERTICAL_FIELDS[:-1]]
            heights.append(head + [p[1], sy] + after + [len(log) // 2] + log + [1])
        done[which] += 1
    return level, steps, heights, pushes, places


def player_move_cases(seed, levels=MOVE_LEVELS, per=60):
    """player_horizontal and player_vertical whole, the game's own with their
    own queries, on eight levels as the game's own loader leaves them: the
    player strewn, two times in three beside a solid object, up to two
    creatures near, one of them now and then of the flag 4 that lets the
    player through. player_vertical's height, state, speed, crouch, nod and
    bob strewn too, apply_damage, landing_sound and player_throw stood in for
    and logged and plane_depth_check left out. player_move, thrown at a
    strewn velocity, and place_player_on_terrain the same way. (the steps'
    rows, the heights', the throws', the places'), each: the level's index in _move_levels, x, y, z,
    player_state, the layer, the count of creatures and six numbers each --
    x, y, z, radius, height, flags; then for a step the angle and the
    distance, and x, z, the layer and the two halves of 0x801b2600 after; for
    a height the seven fields and the walking effect, and after it y, the
    step's y, the seven fields but the last and the log's count and pairs --
    1 the sound's speed, 2 the damage, 3 a throw; for a throw the velocity,
    and what it answers, x, y, z, the velocity, 0x801b25ed and how many times
    player_throw after; for a place the state of the height, its velocity and
    player_clock, and x, y, z, those two, player_state and the clock after;
    and 1."""
    from concurrent.futures import ProcessPoolExecutor
    with ProcessPoolExecutor(4) as pool:
        made = list(pool.map(_move_job, [(seed, li, lv, per) for li, lv in enumerate(levels)]))
    _move_levels[:] = [m[0] for m in made]
    return tuple([r for m in made for r in m[k]] for k in (1, 2, 3, 4))


COLLISION_LAYER_OFFSET = 0x801E646E


def _query_job(job):
    """world_query_cases on one level."""
    import mipsrun
    seed, li, lv, per = job
    rg = random.Random(seed * 100 + li)
    cpu = mipsrun.level_cpu(lv)
    for k in range(200):
        cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * k + 9, 1, 0)
    cpu.wr(SKIP_MASK, 1, 0)
    cpu.wr(CURRENT_OBJECT, 4, 0)
    cpu.wr(CURRENT_ACTOR, 4, 0)
    cpu.wr(CURRENT_INDEX, 4, 0xFFFFFFFF)
    things = [a for a in (OBJECT_TABLE + OBJECT_STRIDE * k for k in range(396))
              if cpu.rd(a + 6, 2) != 0xFF and cpu.rd(a, 1)]
    rows = []
    while len(rows) < per:
        if things and rg.random() < 0.5:
            a = rg.choice(things)
            x = s32(cpu.rd(a + 0x14, 4)) + rg.randrange(-0x500, 0x500)
            z = s32(cpu.rd(a + 0x1C, 4)) + rg.randrange(-0x500, 0x500)
            y = s32(cpu.rd(a + 0x18, 4)) + rg.randrange(-0x800, 0x300)
        else:
            x, z = rg.randrange(-0x400, 0x28400), rg.randrange(-0x400, 0x28400)
            y = -rg.randrange(0x5000)
        if not (0 <= x < 0x28000 and 0 <= z < 0x28000):
            continue
        flags = rg.choice((0xA1, 0xA1, 0x31, 0xB1, 0x01, 0x30, 0xB0, 0x90, 0xC0, 0xC0))
        r = rg.choice((0xA, 0x64, 0x320, 0x400, 0x700, rg.randrange(0x1400)))
        h = rg.choice((0xA, 0x320, 0x2710, 0x6A4, rg.randrange(1, 0x1000))) | (rg.choice((0, 0, 0, 4, 8)) << 28)
        near = lambda w: [x + rg.randrange(-w, w), y + rg.randrange(-0x800, 0x800), z + rg.randrange(-w, w)]
        player = near(rg.choice((0x400, 0xC00, 0x1400)))
        crowd = []
        for i in range(rg.choice((0, 0, 1, 2, 3))):
            crowd.append(near(0xC00) + [rg.choice((0x100, 0x320, 0x500, 0x960)), rg.choice((0x400, 0x800)),
                                        rg.choice((0, 0, 0x404)), rg.choice((0, 0, 0, 3))])
        for i, c in enumerate(crowd):
            a = ACTOR_TABLE + ACTOR_STRIDE * i
            cpu.wr(a + 9, 1, 1)
            cpu.wr(a + 1, 1, 0)
            cpu.wr(a + 0x22, 2, 0xFFFF)
            for off, w, v in zip((0x2C, 0x30, 0x34, 0x1C, 0x1E, 0x28, 0xE), (4, 4, 4, 2, 2, 4, 1), c):
                cpu.wr(a + off, w, v & ((1 << 8 * w) - 1))
        for i, v in enumerate(player):
            cpu.wr(PLAYER_POS + 4 * i, 4, v & 0xFFFFFFFF)
        marks = [(player[0], player[2], 0x320)] + [(c[0], c[2], c[3]) for c in crowd]
        for m in marks:
            call(cpu, GRID_MARK, *m, 1)
        mask = call(cpu, COLLIDE_QUERY, x, y, z, r, h, flags)
        for m in marks:
            call(cpu, GRID_MARK, *m, -1)
        for i in range(len(crowd)):
            cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * i + 9, 1, 0)
        tiles = [s32(cpu.rd(COLLISION_SURFACE, 4)), int(cpu.rd(COLLISION_LAYER_OFFSET, 2) != 0)] if flags & 1 else [0, 0]
        rows.append([li, x, y, z, r, h, flags] + player + [len(crowd)] + [v for c in crowd for v in c]
                    + [mask] + tiles + [s32(cpu.rd(COLLIDE_ACTOR, 4)), 1])
    return rows


def _tile_job(job):
    """tile_answer_cases on one level."""
    import mipsrun
    import tiles
    seed, li, lv, per = job
    rg = random.Random(seed * 100 + li)
    cpu = mipsrun.level_cpu(lv)
    tail, offs = tiles.table(lv)
    shapes = [s for s in range(256) if tiles.shape(tail, offs[s])[0] is not None]
    with_op = {}
    for sh in shapes:
        for op, _ in tiles.shape(tail, offs[sh])[1]:
            with_op.setdefault(op, []).append(sh)
    cx, cz = 40, 40
    cell = LEVEL_GRID + 800 * cz + 10 * cx
    rows = []
    for _ in range(per):
        shape, rot = rg.choice(with_op[rg.choice(sorted(with_op))] if rg.random() < 0.8 else shapes), rg.randrange(4)
        base = rg.randrange(20, 200)
        for off, v in ((0, 0xFF), (1, 0), (2, 0), (3, 0xFF), (4, 0), (5, 0), (6, base), (7, rot), (8, shape), (9, 0)):
            cpu.wr(cell + off, 1, v)
        r, h = rg.choice((0xA, 0x64, 0x320, rg.randrange(0x700))), rg.choice((0xA, 0x6A4, rg.randrange(1, 0x1000)))
        edges = [v for _, ops in tiles.shape(tail, offs[shape])[1] for v in ops if 3 < v <= 0x800] or [0x400]
        at = [rg.randrange(0x800), rg.randrange(0x800)]
        for i in 0, 1:
            if rg.random() < 0.5:                  # at an edge the shape names, the radius off it, either way round
                v = rg.choice(edges) + rg.choice((-r, 0, r)) + rg.choice((-1, 0, 1))
                at[i] = max(0, min(0x7FF, rg.choice((v, 0x800 - v))))
        x, z = (cx << 11) + at[0], (cz << 11) + at[1]
        if rg.random() < 0.1:                      # off the map: GAME.EXE's own cell for it
            x, z = rg.choice(((rg.randrange(-0x3000, 0), z), (rg.randrange(0x28000, 0x2B000), z),
                              (x, rg.randrange(-0x3000, 0)), (x, rg.randrange(0x28000, 0x2B000))))
            base = 0
        y = -(base << 7) + rg.randrange(-0x900, 0x500)
        mask = call(cpu, COLLIDE_QUERY, x, y, z, r, h, 1)
        rows.append([li, shape, rot, base, x, y, z, r, h, mask]
                    + [s32(cpu.rd(a, 4)) for a in (0x801E6474, 0x801E6478, 0x801E6498, 0x801E649C)]
                    + [cpu.rd(0x801E646E, 2), 1])
    return rows


def tile_answer_cases(seed, levels=MOVE_LEVELS, per=750):
    """tile_collision whole, the game's own: any of a level's 256 shapes,
    turned any way, put in one cell's upper layer at a base of its own, a
    point anywhere over it, or one in ten off the map, where the cell is
    GAME.EXE's own -- four in five a shape with an opcode drawn first, so the
    rare ones (0x31's opening, 0x32..0x35's slopes) come as often as the plain
    walls, and a coordinate in two at an edge the shape names, a unit either
    side of it or of the radius off it. Each row: the level's index, the shape, the rotation, the base, x, y,
    z, the radius, the height; the mask, collision_surface,
    collision_ceiling, tile_push, tile_push_angle and
    collision_layer_offset, and 1."""
    from concurrent.futures import ProcessPoolExecutor
    with ProcessPoolExecutor(4) as pool:
        made = list(pool.map(_tile_job, [(seed, li, lv, per) for li, lv in enumerate(levels)]))
    return [r for m in made for r in m]


def world_query_cases(seed, levels=MOVE_LEVELS, per=150):
    """collide_query whole as the effects, the traps and the doors ask it --
    no creature acting and no mask: the flags effect_collide and the arms
    hand it (0xa1, 0x31, 0xb1, 1, 0x30, 0xb0, 0x90, 0xc0), on
    player_move_cases' levels as the game's own loader leaves them, half the
    points about an object, radii and heights strewn with the height's top
    bits now and then, the player and up to three creatures (dying ones too)
    near, each marked by the game's own grid_mark. Each row: the level's
    index, x, y, z, the radius, the height, the flags, the player's three,
    the count of the creatures and seven each -- x, y, z, radius, height,
    flags, +0xe; the mask, collision_surface and the layer (0s where the
    tiles were not asked), collide_actor, and 1."""
    from concurrent.futures import ProcessPoolExecutor
    with ProcessPoolExecutor(4) as pool:
        made = list(pool.map(_query_job, [(seed, li, lv, per) for li, lv in enumerate(levels)]))
    return [r for m in made for r in m]


CUTSCENE_RESET, PLAYER_IN_SCENE = 0x80061918, 0x800307F4
CUTSCENE_PENDING, CUTSCENE_PHASE, CUTSCENE_NUMBER = 0x801E824E, 0x801E824C, 0x801E8260
SCENE_BYTES = (0x801B25E5, 0x801B266C, 0x801B266D) + tuple(0x801B266E + i for i in range(8)) \
    + tuple(0x801B2610 + i for i in range(8))


def scene_state_cases(cpu, rg, n=200):
    """Two of the scenes' small routines, the game's own: cutscene_reset
    over a strewn number, phase and pending, and player_in_scene over a
    strewn scene number, past a byte now and then, with the player's state,
    the state's scene, the walk's count, the eight bytes kept and the
    view's eight strewn; all put back after. Each row: which (0 the reset,
    1 player_in_scene), the scene number (0 for the reset), the bytes
    before, the bytes after, and 1 -- for the reset the bytes are the
    number, the phase and the pending."""
    keep = [cpu.rd(a, 1) for a in SCENE_BYTES] + [cpu.rd(CUTSCENE_PENDING, 2), cpu.rd(CUTSCENE_PHASE, 2),
                                                 cpu.rd(CUTSCENE_NUMBER, 1)]
    rows = []
    for _ in range(n):
        number, phase, pending = rg.randrange(0x100), rg.randrange(0x10000), rg.randrange(0x10000)
        cpu.wr(CUTSCENE_NUMBER, 1, number)
        cpu.wr(CUTSCENE_PHASE, 2, phase)
        cpu.wr(CUTSCENE_PENDING, 2, pending)
        call(cpu, CUTSCENE_RESET)
        rows.append([0, 0, number, phase, pending, cpu.rd(CUTSCENE_NUMBER, 1), cpu.rd(CUTSCENE_PHASE, 2),
                     cpu.rd(CUTSCENE_PENDING, 2), 1])
        scene = rg.choice((0, 1, 7, rg.randrange(0x100), rg.randrange(0x10000)))
        before = [rg.randrange(0x100) for _ in SCENE_BYTES]
        for a, v in zip(SCENE_BYTES, before):
            cpu.wr(a, 1, v)
        call(cpu, PLAYER_IN_SCENE, scene)
        rows.append([1, scene] + before + [cpu.rd(a, 1) for a in SCENE_BYTES] + [1])
    for a, v in zip(SCENE_BYTES, keep):
        cpu.wr(a, 1, v)
    cpu.wr(CUTSCENE_PENDING, 2, keep[-3])
    cpu.wr(CUTSCENE_PHASE, 2, keep[-2])
    cpu.wr(CUTSCENE_NUMBER, 1, keep[-1])
    return rows


MAP_SEEN, MAP_RECTS, MAP_LEVEL = 0x801B56CC, 0x801BA6FC, 0x8018FADD
MAP_STRETCHES = ((0, 0x80017ED0, 0x80017EEC),      # object_trigger+0x258: map_mark_seen, the walked zeroed
                 (1, 0x80014CE0, 0x80014D08),      # game_main+0x10c: the walked and the seen zeroed
                 (2, 0x800184D8, 0x800184EC))      # level_load+0x180: the walked zeroed


def map_tables_cases(rg, n=8):
    """The map's tables where the game zeroes them, its own stretches on a
    machine of their own: as a level is left (object_trigger, 0x80017ed0 to
    0x80017eec: map_mark_seen, then the walked cells zeroed), as a game
    starts (game_main, 0x80014ce0 to 0x80014d08: the walked cells and
    map_seen_bits) and as a level comes in (level_load, 0x800184d8 to
    0x800184ec: the walked cells) -- over map_seen_bits (640 bytes), the
    walked cells (800), level_map_rects (640, each inside the grid) and
    level_loaded strewn. Each
    row: which (0 leave, 1 start, 2 in), the level, the three tables
    before, the seen and the walked after, and 1."""
    import mipsrun
    ram = open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read()
    rows = []
    for _ in range(n):
        for which, at, end in MAP_STRETCHES:
            cpu = mipsrun.CPU(ram)
            lv = rg.randrange(32)
            seen = [rg.randrange(0x100) if rg.random() < 0.3 else 0 for _ in range(640)]
            walked = [rg.randrange(0x100) if rg.random() < 0.1 else 0 for _ in range(800)]
            rects = []
            for _ in range(160):              # inside the grid, as a level's are: x, z, then the extent, in halves
                x0, z0 = rg.randrange(70), rg.randrange(70)
                w, h = rg.randrange(min(10, 80 - x0)), rg.randrange(min(10, 80 - z0))
                rects += [2 * x0 + rg.randrange(2), 2 * z0 + rg.randrange(2), 2 * w + rg.randrange(2),
                          2 * h + rg.randrange(2)]
            for i, v in enumerate(seen):
                cpu.wr(MAP_SEEN + i, 1, v)
            for i, v in enumerate(walked):
                cpu.wr(MAP_WALKED + i, 1, v)
            for i, v in enumerate(rects):
                cpu.wr(MAP_RECTS + i, 1, v)
            cpu.wr(MAP_LEVEL, 1, lv)
            cpu.r[29] = mipsrun.STACK - 0x200
            cpu.pc = at
            steps = 0
            while cpu.pc != end:
                cpu.step()
                steps += 1
                if steps > 2000000:
                    raise RuntimeError("the map's stretch ran away")
            rows.append([which, lv] + seen + walked + rects + [cpu.rd(MAP_SEEN + i, 1) for i in range(640)]
                        + [cpu.rd(MAP_WALKED + i, 1) for i in range(800)] + [1])
    return rows


OBJECT_TRIGGER, LEVEL_LOAD = 0x80017C78, 0x80018358
MUSIC_BYTE, SEQ_HANDLE, STORY_FLAGS = 0x801B25DC, 0x801B0A08, 0x801BA988
# godot/levelload.gd FIELDS: where the game keeps each and its width
LEVEL_FIELDS = ((0x8018FAD4, 2), (0x8018FAD6, 2), (0x8018FADD, 1), (0x8018FAE9, 1), (0x8018FAEA, 1),
                (0x8018FAEB, 1), (0x8018FAF0, 2), (0x801B0A04, 4), (0x801B0A0C, 4), (MUSIC_BYTE, 1),
                (STORY_FLAGS, 1))
LEVEL_BLOCKS = tuple(0x8018FAD8 + i for i in range(5)) + tuple(0x8018FAE4 + i for i in range(5)) \
    + tuple(0x8018FAED + i for i in range(3))
# the calls the two make, by the names levelload.gd logs them under
LEVEL_CALLS = ("music_start", "res_upload_wait", "map_mark_seen", "walked_zero", "level_state_write",
               "visited", "read", "grid", "shapes", "world_shift", "kinds", "entity_table_init",
               "actor_table_build", "type_rows", "load_object_placement", "level_props_init",
               "map_rects", "apply_level_state", "cutscene_reset", "entry5", "vram_stream", "seq_vol",
               "seq_stop", "seq_close", "vab_load", "tile_table", "res_wait", "vsync", "models_free",
               "place_player", "light_table_reset", "render_flags_reset", "light_table_step", "status",
               "fade_frames")
WAYS_IN = (0x8001796C, 0x80029188)              # enter_current_level, level_enter_anew
LEVEL_COPIES = {0x801D4464: "grid", 0x801E4464: "shapes", 0x8018C7E8: "kinds", 0x8019175C: "type_rows",
                0x801BA6FC: "map_rects"}
READ_LEADS = {0x800182E0: 1, 0x800182F8: 2, 0x80018310: 3, 0x80018328: 4, 0x80018340: 6}


def level_change_cases(rg, n=420):
    """A change of level, the game's own: object_trigger (0x80017c78) and
    level_load (0x80018358) on a machine of their own, what they call stood
    in for and logged in order -- the reads, the copies out of them by where
    they go, the loader's routines, the music's -- and a read's callback run
    when the machine next waits for it (res_upload_wait) or, between two
    calls of level_load, as a coin falls. A copy of the entry 3n + 1's
    chain of lengths is laid in the read's buffer. The other things freed
    (free_object_resource, free_resource, the models') are stood in for and
    not logged, being Godot's in the port, and so is grid_mark.

    A row of object_trigger's: the five bytes and the shift's three, the
    machine's row before (LEVEL_FIELDS, the read under way's phase, the
    blocks), then after, the calls' count and each as [name, how many
    arguments, them], and 1: at rest and at every phase of a change under
    way, the bytes asked drawn from those in hand, those pending, 0xff and
    others. A row of level_load's: the row before, the number of calls of
    it, for each whether the read came in first and the row after; then the
    calls and 1: whole changes from phase 0.

    And the two ways in, from a generator of their own: enter_current_level
    from any block in hand, and level_enter_anew over six bytes, at rest or
    with a change under way, `extra` 0xff half the time -- its last
    object_trigger's change left as begun. A row: which, the six arguments (0
    for the first), the row before, the row after, the calls and 1."""
    import mipsrun
    ram = open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read()
    cpu = mipsrun.CPU(ram)
    calls, due = [], [-1]

    def log(name, *args):
        calls.append([LEVEL_CALLS.index(name), len(args)] + [s32(a) for a in args])

    def arrive():
        if due[0] >= 0:
            cpu.wr(0x8018FAD6, 2, due[0])
            due[0] = -1

    def on(addr, fn):
        cpu.hooks[addr] = lambda c: (fn(c.r), 0)[1]

    def read(r):
        log("read", r[4], r[5])
        due[0] = READ_LEADS[r[7]]
    on(0x80019D48, read)
    on(0x80018F5C, lambda r: log(LEVEL_COPIES[r[4]]))
    on(0x80018FBC, lambda r: log("walked_zero") if (r[4], r[5], r[6]) == (MAP_WALKED, 0, 0xC8)
       else (_ for _ in ()).throw(RuntimeError("block_zero 0x%x" % r[4])))
    on(0x80019538, lambda r: (log("res_upload_wait"), arrive()))
    on(0x80017AA4, lambda r: log("world_shift", r[4], r[5], r[6]))
    on(0x8001BEA8, lambda r: log("map_mark_seen"))
    on(0x8005EFD4, lambda r: log("level_state_write", r[4]))
    on(0x8005F444, lambda r: log("apply_level_state", r[4]))
    on(0x80018C60, lambda r: log("vram_stream", r[4], r[5]))
    on(0x80015CE0, lambda r: log("vab_load", r[4], r[5], r[6]))
    on(0x80015240, lambda r: log("music_start"))
    on(0x800677E8, lambda r: log("seq_vol", r[5], r[6]))
    on(0x80071F9C, lambda r: log("seq_stop"))
    on(0x80072CE8, lambda r: log("seq_close"))
    for addr, name in ((0x80053084, "entity_table_init"), (0x800530F8, "actor_table_build"),
                       (0x80044D9C, "load_object_placement"), (0x80043A08, "level_props_init"),
                       (0x80061918, "cutscene_reset")):
        on(addr, lambda r, name=name: log(name))
    for addr in (0x80043894, 0x80019518, 0x80033C4C, 0x800795C0, 0x8001947C, 0x80019474):
        on(addr, lambda r: None)
    entry5 = SCRATCH + 0xF00                    # the level's hooks, their +0x14 this
    on(entry5, lambda r: log("entry5"))
    hooks = SCRATCH + 0xE00
    cpu.wr(hooks + 0x14, 4, entry5)
    for i in range(6):                          # the chain in the read's buffer: each link 4 bytes long
        cpu.wr(0x801C17A4 + 8 * i, 4, 4)

    def put(row):
        for (a, w), v in zip(LEVEL_FIELDS, row):
            cpu.wr(a, w, v)
        due[0] = row[len(LEVEL_FIELDS)]
        for a, v in zip(LEVEL_BLOCKS, row[len(LEVEL_FIELDS) + 1:]):
            cpu.wr(a, 1, v)
        cpu.wr(0x8018FAE0, 4, hooks)
        cpu.wr(0x8009C214 + 0x1E8, 4, hooks)
        for k in range(0x100):
            cpu.wr(STORY_FLAGS + 0x86 + k, 1, 0)

    def got():
        return [cpu.rd(a, w) for a, w in LEVEL_FIELDS] + due + [cpu.rd(a, 1) for a in LEVEL_BLOCKS]

    def fresh(phase, reading):
        pool = [0, 1, 4, 5, 12, 0x63]
        hand = [rg.choice(pool) for _ in range(5)]
        pend = [rg.choice(pool + [0xFF] * 4) for _ in range(5)]
        if rg.random() < 0.3:
            pend[4] = rg.choice((99, 100, 120, 200, 0xFE))
        sh = [0x7F, 0x7F, 0x7F] if rg.random() < 0.4 else [rg.randrange(0x100) for _ in range(3)]
        vol = rg.choice((0, 1, 2, 5, 9, rg.randrange(0x18)))
        return [1, 0xF0 if reading else phase, rg.choice(pool), rg.randrange(2), rg.randrange(2), rg.randrange(2),
                rg.choice((0, 3, 8, vol)), rg.randrange(2), rg.randrange(2), vol, rg.randrange(0x20),
                rg.choice((1, 2, 3, 4, 6)) if reading else -1] + hand + pend + sh

    trig, load = [], []
    for _ in range(n):
        reading = rg.random() < 0.4
        row = fresh(rg.randrange(6), reading)
        at = len(LEVEL_FIELDS) + 1
        hand, pend = row[at:at + 5], row[at + 5:at + 10]
        if rg.random() < 0.4:
            row[0], row[1], row[at - 1] = 0, rg.randrange(8), -1
        how = rg.randrange(5)
        if how == 0:
            ask = list(hand)
        elif how == 1:
            ask = list(pend)
        else:
            ask = [rg.choice((h, p, 0xFF, 0xFF, rg.choice((0, 1, 4, 13)))) for h, p in zip(hand, pend)]
        for i in range(5):
            if how < 2 and rg.random() < 0.25:
                ask[i] = rg.choice((0xFF, 0xFF, 2))
        if rg.random() < 0.05:
            ask[4] = 0xC8
        sh = [0x7F, 0x7F, 0x7F] if rg.random() < 0.6 else [rg.randrange(0x100) for _ in range(3)]
        del calls[:]
        put(row)
        # the eight arguments, four of them on the stack
        sp = mipsrun.STACK - 0x100
        for i, v in enumerate([ask[4]] + sh):
            cpu.wr(sp + 0x10 + 4 * i, 4, v)
        cpu.r[4:8] = ask[:4]
        cpu.r[29], cpu.r[31] = sp, 0x80000000
        cpu.pc = OBJECT_TRIGGER
        steps = 0
        while cpu.pc != 0x80000000:
            if cpu.pc in cpu.hooks:
                cpu.r[2] = cpu.hooks[cpu.pc](cpu)
                cpu.pc = cpu.r[31]
                continue
            cpu.step()
            steps += 1
            if steps > 3000000:
                raise RuntimeError("object_trigger ran away")
        seen = [k for k in range(0x100) if cpu.rd(STORY_FLAGS + 0x86 + k, 1)]
        if seen:                                # the one flag it sets, after the level left's calls
            calls.append([LEVEL_CALLS.index("visited"), 1, seen[0]])
        trig.append(ask + sh + row + got() + [len(calls)] + [v for c in calls for v in c] + [1])
    for _ in range(n // 3):
        row = fresh(0, False)
        del calls[:]
        put(row)
        frames = []
        while cpu.rd(0x8018FAD4, 2) and len(frames) < 200:
            came = 1 if rg.random() < 0.7 else 0
            if came:
                arrive()
            cpu.call(LEVEL_LOAD)
            frames.append([came] + got())
        load.append(row + [len(frames)] + [v for f in frames for v in f] + [len(calls)]
                    + [v for c in calls for v in c] + [1])

    for addr, name in ((0x80035C84, "tile_table"), (0x80019AB4, "res_wait"), (0x8002B760, "place_player"),
                       (0x800341E8, "light_table_reset"), (0x80034180, "render_flags_reset"),
                       (0x80034300, "light_table_step"), (0x80030E14, "status")):
        on(addr, lambda r, name=name: log(name))
    on(0x8007910C, lambda r: log("vsync", r[4]))
    on(0x800290D8, lambda r: log("models_free", r[4]))
    on(0x80046C00, lambda r: log("fade_frames", r[4], r[5], r[6], r[7]))
    # object_trigger's flag, noted as it is set: its place among the calls
    flags = (STORY_FLAGS + 0x86, STORY_FLAGS + 0x186)
    wr = cpu.wr

    def noted(a, w, v):
        if w == 1 and flags[0] <= a < flags[1] and v == 1:
            log("visited", a - flags[0])
        wr(a, w, v)
    ways = []
    rg = random.Random(0x1796C)
    for k in range(2 * (n // 7)):
        which = k & 1
        row = fresh(rg.randrange(6), rg.random() < 0.4)
        at = len(LEVEL_FIELDS) + 1
        if not which or rg.random() < 0.5:
            row[0], row[1], row[at - 1] = 0, rg.randrange(8), -1
        if row[at + 4] == 0x63:
            row[at + 4] = rg.choice((1, 99, 100, 120))
        args = [0] * 6 if not which else [rg.choice((0, 1, 4, 13)) for _ in range(3)] \
            + [rg.randrange(16), rg.choice((1, 6, 20, 100)), rg.choice((0xFF, 0xFF, 40, 41))]
        put(row)
        del calls[:]
        cpu.wr = noted
        try:
            sp = mipsrun.STACK - 0x200
            for i, v in enumerate(args[4:]):
                wr(sp + 0x10 + 4 * i, 4, v)
            cpu.r[4:8] = args[:4]
            cpu.r[29], cpu.r[31], cpu.pc, steps = sp, 0x80000000, WAYS_IN[which], 0
            while cpu.pc != 0x80000000:
                if cpu.pc in cpu.hooks:
                    cpu.r[2] = cpu.hooks[cpu.pc](cpu)
                    cpu.pc = cpu.r[31]
                    continue
                cpu.step()
                steps += 1
                if steps > 3000000:
                    raise RuntimeError("a way in ran away")
        finally:
            del cpu.wr
        ways.append([which] + args + row + got() + [len(calls)] + [v for c in calls for v in c] + [1])
    return trig, load, ways


SPAWN_GOLD, SPAWN_THING, FIND_FREE = 0x80046294, 0x800460BC, 0x80046034
TYPE_TABLE, RING_COUNTS = 0x8018FB3C, {0: 0x8019839E, 1: 0x8019839C, 2: 0x8019839A}


def drop_cases(cpu, rg, n=300):
    """spawn_gold and spawn_thing, the game's own, over a strewn record:
    find_free_slot stood in for and answering it, rand's draws fed. The
    amount or the type -- every one of the disc's 300 rows, those that fall
    more often -- the ring, the place, the height added, the count. Each
    row: 2 for gold or the ring (0, 1), the amount or type, x, y, z, the
    height, the count, the two draws (0 for one not made), the slot, the
    record's 0x44 bytes before and after, the count after, and 1."""
    rows, draws = [], []
    slot = 351
    rec = OBJECT_TABLE + 0x44 * slot
    keep = [cpu.rd(rec + i, 1) for i in range(0x44)] + [cpu.rd(a, 2) for a in RING_COUNTS.values()]
    old = {a: cpu.hooks.get(a) for a in (FIND_FREE, RAND)}
    cpu.hooks[FIND_FREE] = lambda c: rec
    fed = []

    def rand(c):
        fed.append(draws[len(fed)])
        return fed[-1]
    cpu.hooks[RAND] = rand
    falls = [t for t in range(256) if 0x10 <= cpu.rd(TYPE_TABLE + 24 * t + 1, 1) <= 0x20]
    at = SCRATCH + 0xD00
    for k in range(2 * n):
        ring = 2 if k < n else rg.randrange(2)
        what = rg.randrange(0x10000) if ring == 2 else rg.choice((rg.choice(falls), rg.choice(falls),
                                                                  0x5C, 0x86, 0x88, 0x8D, 0x8F, rg.randrange(256)))
        pos = [rg.randrange(80 << 11), -rg.randrange(0x4000), rg.randrange(80 << 11)]
        dy, count = -rg.randrange(0x1000), rg.choice((0, 0xFF, 0xFFFF, rg.randrange(0x10000)))
        draws[:] = [rg.randrange(0x8000), rg.randrange(0x8000)]
        del fed[:]
        before = [rg.randrange(0x100) for _ in range(0x44)]
        for i, v in enumerate(before):
            cpu.wr(rec + i, 1, v)
        for i, v in enumerate(pos):
            cpu.wr(at + 4 * i, 4, v & 0xFFFFFFFF)
        cpu.wr(RING_COUNTS[ring], 2, count)
        if ring == 2:
            call(cpu, SPAWN_GOLD, what, at, dy)
        else:
            call(cpu, SPAWN_THING, ring, what, at, dy)
        rows.append([ring, what] + pos + [dy, count] + (fed + [0, 0])[:2] + [slot] + before
                    + [cpu.rd(rec + i, 1) for i in range(0x44)] + [cpu.rd(RING_COUNTS[ring], 2), 1])
    for i in range(0x44):
        cpu.wr(rec + i, 1, keep[i])
    for a, v in zip(RING_COUNTS.values(), keep[0x44:]):
        cpu.wr(a, 2, v)
    for a, h in old.items():
        if h is None:
            del cpu.hooks[a]
        else:
            cpu.hooks[a] = h
    return rows


ACTOR_ACTIVATE, CURRENT_DEF, ACTOR_LEADER, ANYWHERE = 0x8004C1F0, 0x8018FAB0, 0x8018FABC, 0x801B24F2
ACTIVATE_CALLS = {0x8004B868: 1, 0x8004B560: 3, 0x8004B94C: 4, 0x8004BF1C: 2}


def activate_cases(cpu, rg, n=1500):
    """actor_activate, the game's own, a call each over a creature strewn: its
    state (+9, 0 to 3), category (0 to 4), chance (+0xa) and kind's two rings
    (+0xa, +0xb), its place about their edges from the player, spawn_anywhere,
    its leader up or not; in_range its own, rand's one draw fed,
    actor_spot_taken and kind_behaviour_with_op answered for, actor_spawn (+9
    made 1), actor_stand_at_home, actor_switch, actor_pick and grid_mark stood
    in for, all but the last logged. Each row: the state, the category, the
    chance, the two rings, x, y, z, the player's x and z, spawn_anywhere, the
    leader's +9, whether the spot is taken, whether there is an entrance, the
    draw; then the state after, whether rand was called, the calls' count and
    each as [1 spawn, 2 pick, 3 home, 4 switch; the distance picked with, else
    0]; and 1."""
    me, lead = ACTOR_TABLE + ACTOR_STRIDE * 7, ACTOR_TABLE + ACTOR_STRIDE * 8
    kind = ENTITY_TABLE + ENTITY_STRIDE * 5
    span = [(me, 2 * ACTOR_STRIDE), (kind, ENTITY_STRIDE), (CURRENT_DEF, 0x10), (PLAYER_POS, 12), (ANYWHERE, 1)]
    keep = [(a + i, cpu.rd(a + i, 1)) for a, m in span for i in range(m)]
    was = dict(cpu.hooks)
    log, st = [], {}

    def on(a, code):
        def hook(c):
            log.append([code, s32(c.r[4]) if code == 2 else 0])
            if code == 1:
                c.wr(me + 9, 1, 1)
            return 0
        cpu.hooks[a] = hook
    for a, code in ACTIVATE_CALLS.items():
        on(a, code)
    cpu.hooks[GRID_MARK] = lambda c: 0
    cpu.hooks[SPOT_TAKEN] = lambda c: 3 if st["taken"] else 0xFFFFFFFF
    cpu.hooks[0x8004C068] = lambda c: kind + 0x40 if st["entry"] == c.r[5] else 0

    def rand(c):
        st["rolled"] += 1
        return st["draw"]
    cpu.hooks[RAND] = rand
    rows = []
    for _ in range(n):
        state, cat = rg.choice((0, 0, 0, 1, 2, 3)), rg.randrange(5)
        chance = rg.choice((0, 0xFF, 0x80, rg.randrange(0x100)))
        act = rg.randrange(1, 12)
        deact = act + rg.randrange(0, 4)
        px, pz = rg.randrange(80 << 11), rg.randrange(80 << 11)
        d = rg.choice((act << 11, act + 1 << 11, deact << 11)) + rg.choice((-1, 0, 1, rg.randrange(-0x900, 0x900)))
        t = rg.random() * 2 * math.pi
        x, y, z = px + int(d * math.cos(t)), -rg.randrange(0x4000), pz + int(d * math.sin(t))
        st.update(taken=rg.random() < 0.3, entry=rg.choice((0, 0x15, 6, 0x1A)), draw=rg.randrange(0x8000), rolled=0)
        anywhere, up = rg.choice((0, 0, 1)), rg.choice((0, 1, 1, 2, 3))
        for a, w, v in ((me + 9, 1, state), (me, 1, cat), (me + 0xA, 1, chance), (me + 0x2C, 4, x), (me + 0x30, 4, y),
                        (me + 0x34, 4, z), (kind + 0xA, 1, act), (kind + 0xB, 1, deact), (lead + 9, 1, up),
                        (CURRENT_ACTOR, 4, me), (CURRENT_DEF, 4, kind), (ACTOR_LEADER, 4, lead),
                        (PLAYER_POS, 4, px), (PLAYER_POS + 8, 4, pz), (ANYWHERE, 1, anywhere)):
            cpu.wr(a, w, v & ((1 << 8 * w) - 1))
        del log[:]
        call(cpu, ACTOR_ACTIVATE)
        rows.append([state, cat, chance, act, deact, x, y, z, px, pz, anywhere, up, int(st["taken"]),
                     1 if st["entry"] else 0, st["draw"], cpu.rd(me + 9, 1), st["rolled"], len(log)]
                    + [v for c in log for v in c] + [1])
    cpu.hooks.clear()
    cpu.hooks.update(was)
    for a, v in keep:
        cpu.wr(a, 1, v)
    return rows


def actor_spawn_cases(cpu, rg, n=300):
    """actor_spawn, the game's own with actor_wake its own under it, over a
    creature's strewn category, layer (+6), yaw (+0x20), +5 and turn (+0x40
    to +0x44): actor_copy_kind, actor_stand_at_home and grid_mark stood in
    for, rand's draw fed. Each row: the category, the layer, the yaw, +5, the
    draw; then +3, +9 and +0x40 to +0x44 after; and 1."""
    me = ACTOR_TABLE + ACTOR_STRIDE * 7
    keep = [cpu.rd(me + i, 1) for i in range(ACTOR_STRIDE)]
    was, st = dict(cpu.hooks), {}
    for a in (0x8004B560, GRID_MARK, 0x8004B624):
        cpu.hooks[a] = lambda c: 0
    cpu.hooks[RAND] = lambda c: st["draw"]
    rows = []
    for _ in range(n):
        row = [rg.randrange(6), rg.choice((1, 2, rg.randrange(0x100))), rg.randrange(0x10000), rg.randrange(0x100),
               rg.randrange(0x8000)]
        st["draw"] = row[4]
        for o, w, v in ((0, 1, row[0]), (6, 1, row[1]), (0x20, 2, row[2]), (5, 1, row[3]), (3, 1, 0x77), (9, 1, 0),
                        (0x40, 2, rg.randrange(0x10000)), (0x42, 2, rg.randrange(0x10000)),
                        (0x44, 2, rg.randrange(0x10000))):
            cpu.wr(me + o, w, v)
        call(cpu, 0x8004B868, me)
        rows.append(row + [cpu.rd(me + 3, 1), cpu.rd(me + 9, 1)] + [cpu.rd(me + o, 2) for o in (0x40, 0x42, 0x44)] + [1])
    cpu.hooks.clear()
    cpu.hooks.update(was)
    for i, v in enumerate(keep):
        cpu.wr(me + i, 1, v)
    return rows


STRONG_BLOW, STRONG_BLOWS, STAT_36 = 0x8002A074, 0x801B2508, 0x801B2516


def strong_blow_cases(cpu, rg, n=300):
    """strong_blow, the game's own, over the count and stat 36 strewn, about
    100 and 999: announce and player_recalc_stats stood in for. Each row: the
    count and the stat before and after, the calls' count and each -- the
    banner announce is handed, or 0x100 for player_recalc_stats -- and 1."""
    keep = [(a, cpu.rd(a, 2)) for a in (STRONG_BLOWS, STAT_36)]
    was, log = dict(cpu.hooks), []
    cpu.hooks[ANNOUNCE] = lambda c: log.append(c.r[4]) or 0
    cpu.hooks[0x80029500] = lambda c: log.append(0x100) or 0
    rows = []
    for _ in range(n):
        row = [rg.choice((98, 99, 100, 0xFFFF, rg.randrange(100))), rg.choice((997, 998, 999, 1000, rg.randrange(999)))]
        cpu.wr(STRONG_BLOWS, 2, row[0])
        cpu.wr(STAT_36, 2, row[1])
        del log[:]
        call(cpu, STRONG_BLOW)
        rows.append(row + [cpu.rd(STRONG_BLOWS, 2), cpu.rd(STAT_36, 2), len(log)] + log + [1])
    cpu.hooks.clear()
    cpu.hooks.update(was)
    for a, v in keep:
        cpu.wr(a, 2, v)
    return rows


# player_controller's arms by the player's state, to where they all go on (.L45)
STATE_ARMS, STATE_SWITCH, STATE_JOIN = (0, 3, 4, 5, 0x10, 0x11, 0x12), 0x800313FC, (0x80031C04, 0x80031E78)
STATE_ARM_CALLS = {"player_turn": 1, "player_look": 2, "player_walk": 3, "player_move": 4, "player_vertical": 5}
STATE_ARM_FIELDS = ((0x801B25E5, 1), (0x801B2618, 2), (0x801B261A, 2), (0x801B261C, 2), (0x801B2674, 2),
                    (0x801B2676, 2), (0x801B2678, 2), (0x801B266C, 2), (0x801B266E, 2), (0x801B2650, 2),
                    (0x801B2624, 2), (0x801B2648, 2), (0x801B2646, 2), (0x801B2628, 2), (0x801B24FC, 2),
                    (0x801B261E, 2))


def state_arm_cases(cpu, rg, n=300):
    """player_controller's arms for the states 0 and 4 (walking), 3 (thrown), 5
    (the spin), 0x10 (knocked back), 0x11 (dying, to its 0x40th frame) and
    0x12 (stunned), a frame each of the game's own from
    the switch's target to where the arms go on together: player_turn,
    player_look, player_walk, player_move -- its answer strewn -- and
    player_vertical -- which leaves a bob of the case's -- stood in for and
    logged, screen_fade too (6 and its grey), player_tilt_spring, spring_to
    and player_state_reset the game's own. Each row: the state, the fifteen
    fields after it in STATE_ARM_FIELDS before, player_move's answer, the
    bob; then the sixteen after, the log's length and the log; and 1."""
    fns = json.load(open(os.path.join(ROOT, "out", "rdis", "game.json")))["functions"]
    at = {f["name"]: int(k, 16) for k, f in fns.items() if f["name"] in STATE_ARM_CALLS}
    keep = [(a, w, cpu.rd(a, w)) for a, w in STATE_ARM_FIELDS]
    was, st, log = dict(cpu.hooks), {}, []

    def on(name):
        def hook(c):
            log.append(STATE_ARM_CALLS[name])
            if name == "player_vertical":
                c.wr(0x801B2650, 2, st["bob"] & 0xFFFF)
            return st["moved"] if name == "player_move" else 0
        return hook
    for name, a in at.items():
        cpu.hooks[a] = on(name)
    cpu.hooks[0x8003D624] = lambda c: log.extend([6, c.r[5]]) or 0
    rows = []
    for state in STATE_ARMS:
        for _ in range(n):
            small = lambda: rg.choice((0, 0, rg.randrange(-9, 10), rg.randrange(-0x200, 0x200))) & 0xFFFF
            fields = [state] + [small() for _i in range(6)] \
                + [rg.choice((0, 0xF80, 0xF7F, rg.randrange(0x1000))), rg.randrange(0x10000), rg.randrange(0x600),
                   rg.randrange(0x10000), rg.randrange(0x10000), rg.randrange(0x10000), rg.randrange(0x10000),
                   rg.randrange(1000), rg.choice((0, 0x1E, 0x1F, 0x20, 0x3F, rg.randrange(0x40)))]
            st.update(moved=rg.randrange(2), bob=rg.randrange(-0x200, 0x600))
            for (a, w), v in zip(STATE_ARM_FIELDS, fields):
                cpu.wr(a, w, v)
            del log[:]
            cpu.r[3], cpu.r[29], cpu.pc, steps = state, 0x801FF000, STATE_SWITCH, 0
            while cpu.pc not in STATE_JOIN:
                if cpu.pc in cpu.hooks:
                    cpu.r[2] = cpu.hooks[cpu.pc](cpu)
                    cpu.pc = cpu.r[31]
                    continue
                cpu.step()
                steps += 1
                assert steps < 20000
            rows.append(fields + [st["moved"], st["bob"]] + [cpu.rd(a, w) for a, w in STATE_ARM_FIELDS]
                        + [len(log)] + log + [1])
    cpu.hooks.clear()
    cpu.hooks.update(was)
    for a, w, v in keep:
        cpu.wr(a, w, v)
    return rows


TICK_DRIVER, TICKS, FRAME_COUNT = 0x80052E5C, 0x8018FAC8, 0x8018FACC
DEATH_BRANCH, DEATH_END = 0x80052B7C, 0x80052BD0


def driver_cases(rg, n=400):
    """actor_tick_driver, the game's own on a machine of its own, a frame
    each: sixteen of the 200 slots strewn -- category, state, floor, model
    (the phantoms' 0x6e among them), the rest free -- the frame's count,
    spawn_anywhere, the two worn slots a phantom crown goes in and the MP.
    actor_activate stood in for (it wakes those the case says),
    actor_choose and actor_tick too, a creature the case says dies going
    through actor_tick's own death branch, actor_stand_at_home stood in for.
    Each row: the count, spawn_anywhere, worn 5 and 6, the MP, sixteen of
    [slot, category, state, floor, model, wakes, dies]; then the log's length
    and the log -- 1000 for an activation, 2000 a choosing, 3000 a tick, plus
    the slot -- the sixteen's category, state and floor after; and 1."""
    import mipsrun
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    for k in range(200):
        cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * k, 1, 0xFF)
        cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * k + 9, 1, 0)
    cpu.wr(ENTITY_TABLE + ENTITY_STRIDE * 5 + 0x34, 4, 0)
    log, wakes, dies = [], set(), set()

    def slot():
        return (cpu.rd(CURRENT_ACTOR, 4) - ACTOR_TABLE) // ACTOR_STRIDE

    def activate(c):
        k = slot()
        log.append(1000 + k)
        if k in wakes:
            c.wr(ACTOR_TABLE + ACTOR_STRIDE * k + 9, 1, 1)
        return 0

    def tick(c):
        k = slot()
        log.append(3000 + k)
        if k in dies:
            regs, pc = list(c.r), c.pc
            c.r[4], c.r[19], c.pc = 1, ACTOR_TABLE + ACTOR_STRIDE * k, DEATH_BRANCH
            while c.pc != DEATH_END:
                if c.pc in c.hooks:
                    c.r[2], c.pc = c.hooks[c.pc](c), c.r[31]
                    continue
                c.step()
            c.r[:], c.pc = regs, pc
        return 0
    cpu.hooks[ACTOR_ACTIVATE] = activate
    cpu.hooks[0x8004C01C] = lambda c: log.append(2000 + slot()) or 0
    cpu.hooks[0x800500A8] = tick
    cpu.hooks[0x8004B560] = lambda c: 0
    rows = []
    for _ in range(n):
        head = [rg.randrange(1 << 16), rg.choice((0, 0, 1)), rg.choice((0, 0x5C, 0xFF)), rg.choice((0, 0, 0x5C)),
                rg.choice((0, 0, 30))]
        slots = sorted(rg.sample(range(199), 16))
        body = []
        wakes.clear()
        dies.clear()
        for k in slots:
            f = [k, rg.choice((0, 1, 2, 3, 4, 5, 5, 0xFF)), rg.choice((0, 1, 1, 1, 2, 3)), rg.randrange(3),
                 rg.choice((0x6E, 0x6E, 0x10)), rg.randrange(2), 1 if rg.random() < 0.3 else 0]
            a = ACTOR_TABLE + ACTOR_STRIDE * k
            for o, v in ((0, f[1]), (9, f[2]), (3, f[3]), (1, f[4]), (2, 5)):
                cpu.wr(a + o, 1, v)
            cpu.wr(a + 0x28, 4, 0)
            if f[5]:
                wakes.add(k)
            if f[6]:
                dies.add(k)
            body += f
        cpu.wr(FRAME_COUNT, 4, head[0])
        cpu.wr(ANYWHERE, 1, head[1])
        cpu.wr(0x801B25D9, 1, head[2])
        cpu.wr(0x801B25DA, 1, head[3])
        cpu.wr(0x801B2500, 2, head[4])
        cpu.wr(0x801B25E5, 1, 0)
        del log[:]
        call(cpu, TICK_DRIVER)
        after = [cpu.rd(ACTOR_TABLE + ACTOR_STRIDE * k + o, 1) for k in slots for o in (0, 9, 3)]
        rows.append(head + body + [len(log)] + log + after + [1])
        for k in slots:
            cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * k, 1, 0xFF)
            cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * k + 9, 1, 0)
    return rows


GRAPHICS_INIT, INIT_LEVEL_STATE, LIGHT_SOURCE = 0x80035394, 0x80017664, 0x80081C8C
RING_STATE = tuple(0x801AEAED + i for i in range(8)) + (0x801AEAF5, 0x801AEAF6)


def game_start_cases(rg, n=20):
    """What a game's start leaves of the last one's, the game's own on a
    machine of its own. sub_80035394 over the message ring, its two places
    and its state strewn, the graphics library stood in for: rows of 0, the
    eleven bytes before, the eleven after, 1. And init_level_state once, over
    a light_table_source and an object_type_table strewn, with FDAT.T's entry
    97 read where read_entry_b would put it, the archives, the textures, the
    bank and the options stood in for: a row of 1, the light table's 48
    records and the 300 type rows after, 1."""
    import mipsrun
    import tarc
    cpu = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", SNAP + ".ram"), "rb").read())
    fns = json.load(open(os.path.join(ROOT, "out", "rdis", "game.json")))["functions"]
    for c in fns[f"{GRAPHICS_INIT:#x}"]["calls"]:       # all it calls is the library's or the fog's
        cpu.hooks[c["to"]] = lambda c: 0
    rows = []
    where = RING_STATE + (0x801AEAF7,)
    for _ in range(n):
        before = [rg.randrange(0x100) for _a in where]
        for a, v in zip(where, before):
            cpu.wr(a, 1, v)
        call(cpu, GRAPHICS_INIT)
        rows.append([0] + before + [cpu.rd(a, 1) for a in where] + [1])
    cpu.hooks.clear()
    arc = tarc.TArc(os.path.join(ROOT, "extract", "CD", "COM", "FDAT.T"))
    entry = arc.raw(97)

    def read(c):
        for i in range(0, len(entry) & ~3, 4):
            c.wr(c.r[6] + i, 4, int.from_bytes(entry[i:i + 4], "little"))
        return 0
    names = {f["name"]: int(f["start"]) for f in fns.values()}
    for name in ("archive_open", "vram_stream", "vab_load"):
        cpu.hooks[names[name]] = lambda c: 0
    cpu.hooks[names["read_entry_b"]] = read
    for a in (0x80042BA8, 0x8002B64C):
        cpu.hooks[a] = lambda c: 0
    spans = ((LIGHT_SOURCE, 48 * 48), (TYPE_TABLE, 24 * 300))
    for a, k in spans:
        for i in range(k):
            cpu.wr(a + i, 1, rg.randrange(0x100))
    call(cpu, INIT_LEVEL_STATE)
    rows.append([1] + [cpu.rd(a + i, 1) for a, k in spans for i in range(k)] + [1])
    return rows


OPENING_MUSIC = ((0, 0x80014DDC, 0x80014E1C), (1, 0x80014EB0, 0x80014EEC))    # game_main, either side of its scene


def opening_music_cases(cpu, rg, n=50):
    """game_main's two stretches either side of a new game's scene, the
    game's own: the music byte (0x801b25dc), the word that says the music
    plays (0x801b0a04), its number and, for the first, $s1 -- 1 for a new
    game -- strewn, cue_sound and 0x80067acc stood in for. Each row: which,
    $s1, the byte, the word, the number, the call made (0 none, 1 cue_sound,
    2 0x80067acc) and its argument, and 1."""
    rows, log = [], []
    keep = [(a, w, cpu.rd(a, w)) for a, w in ((MUSIC_BYTE, 1), (0x801B0A04, 4), (SEQ_HANDLE, 2))]
    for _ in range(n):
        for which, at, end in OPENING_MUSIC:
            s1 = 1 if which else rg.randrange(2)
            row = [rg.choice((0, 1, 0x50, 0xFF)), rg.choice((0, 1, 1, 2)), rg.choice((0, 1, rg.randrange(0x10000)))]
            for (a, w, _v), v in zip(keep, row):
                cpu.wr(a, w, v)
            del log[:]
            cpu.r[17], cpu.r[29], cpu.pc = s1, 0x801FF000, at
            while cpu.pc != end:
                if cpu.pc in (0x8007311C, 0x80067ACC):
                    log.append([1 if cpu.pc == 0x8007311C else 2, s16(cpu.r[4])])
                    cpu.pc = cpu.r[31]
                    continue
                cpu.step()
            assert len(log) < 2
            rows.append([which, s1] + row + (log[0] if log else [0, 0]) + [1])
    for a, w, v in keep:
        cpu.wr(a, w, v)
    return rows


SET_MVOL, MAIN_LEFT, MAIN_RIGHT = 0x800699D8, 0x1F801D80, 0x1F801D82


def main_volume_cases(cpu, rg, n=300):
    """SsSetMVol (0x800699d8), the library's own with libspu's
    SpuSetCommonAttr (0x80069a28) under it: 0 to 0x7f and any halfword each
    side, the two registers strewn before. Each row: the two sides, the two
    registers' halfwords after, and 1."""
    rows, regs = [], {}
    rd, wr = cpu.rd, cpu.wr
    cpu.wr = lambda a, w, v: regs.__setitem__(a & 0x1FFFFFFF, v & 0xFFFF) \
        if a & 0x1FFFF000 == 0x1F801000 else wr(a, w, v)
    cpu.rd = lambda a, w: regs.get(a & 0x1FFFFFFF, 0) if a & 0x1FFFF000 == 0x1F801000 else rd(a, w)
    try:
        for _ in range(n):
            lr = [rg.choice((0, 0x7F, rg.randrange(0x80), rg.randrange(-0x8000, 0x8000))) for _i in range(2)]
            regs.update({MAIN_LEFT: 0x5A5A, MAIN_RIGHT: 0x5A5A})
            call(cpu, SET_MVOL, *lr)
            rows.append(lr + [regs[MAIN_LEFT], regs[MAIN_RIGHT], 1])
    finally:
        del cpu.wr, cpu.rd
    return rows


MUSIC_START, MUSIC_STOP_AT = 0x80015240, 0x800152F8
# what the two call, by audio.gd music_plan's names, and how many arguments
MUSIC_CALLS = {0x8006F488: (1, "open", 2), 0x800677E8: (2, "set_vol", 3), 0x80071A7C: (3, "play", 3),
               0x800699D8: (4, "volume", 2), 0x80071F9C: (5, "stop", 1), 0x80072CE8: (6, "close", 1)}


def music_start_cases(cpu, rg, n=200):
    """sub_80015240 and sub_800152f8, the music started and stopped, the
    game's own with the library stood in for and logged: the music byte
    (0x801b25dc), the word that a sequence is read (0x801b0a0c), the level's
    bank (0x801b0a38), the word that the music plays (0x801b0a04), its
    number (0x801b0a08) and what SsSeqOpen answers, strewn. Each row: 1 for
    the start, 0 for the stop, those six, the playing and the number after,
    the calls' count and each as [code, three arguments, s16], and 1.
    SsSeqOpen's first argument is the buffer's address, 0 here."""
    log, answer = [], [0]
    at = ((MUSIC_BYTE, 1), (0x801B0A0C, 4), (0x801B0A38, 2), (0x801B0A04, 4), (SEQ_HANDLE, 2))
    keep = [(a, w, cpu.rd(a, w)) for a, w in at]

    def on(code, name, k):
        def hook(c):
            args = [s16(c.r[4 + i]) for i in range(k)]
            log.append([code] + ([0] + args[1:] if name == "open" else args) + [0] * (3 - k))
            return answer[0] if name == "open" else 0
        return hook
    for a, (code, name, k) in MUSIC_CALLS.items():
        cpu.hooks[a] = on(code, name, k)
    rows = []
    for _ in range(n):
        for start in (1, 0):
            vals = [rg.choice((0, 1, 0x50, 0xFF)), rg.choice((0, 1, 1)), rg.choice((0xFFFF, 0, 1, rg.randrange(16))),
                    rg.choice((0, 1, 1, 2)), rg.randrange(0x10000)]
            answer[0] = rg.choice((0, 1, 2, -1))
            for (a, w), v in zip(at, vals):
                cpu.wr(a, w, v)
            del log[:]
            call(cpu, MUSIC_START if start else MUSIC_STOP_AT)
            rows.append([start] + vals + [answer[0], cpu.rd(0x801B0A04, 4), cpu.rd(SEQ_HANDLE, 2), len(log)]
                        + [v for c in log for v in c] + [1])
    for a in MUSIC_CALLS:
        del cpu.hooks[a]
    for a, w, v in keep:
        cpu.wr(a, w, v)
    return rows


SCENE_WALKS = (0x800315F4, 0x80031874)          # player_controller's states 7 and 9
SCENE_WALK_END = 0x80031E78
SCENE_WALK_CALLS = {0x800699D8: ("volume", 2), 0x8007311C: ("cue_sound", 1), 0x80067ACC: ("replay", 1),
                    0x800307F4: ("player_in_scene", 1), 0x8003078C: ("player_state_reset", 0),
                    0x80046C00: ("fade_frames", 4)}


def scene_walk_cases(cpu, rg, n=400):
    """player_controller's state 7 and state 9, a frame each, the game's own
    stretches: the scene's record (52 bytes of seq_data), the frame's count
    (0x20 often, past it at times), the place, the angles kept, the player's
    three and the scene's three, the music's byte, word and number strewn.
    SsSetMVol, cue_sound, SsSeqReplay, player_in_scene and fade_frames stood
    in for and logged; player_state_reset logged and run. Each row: 0 or 1
    (the walk back), the record's 52 bytes, the count, x, y, z, the kept
    three, the player's three, the scene's three, the byte, the word, the
    number; then after: the count, the place, the player's three, the
    scene's three, the calls' count and each as [index into
    SCENE_WALK_CALLS, four arguments]; and 1."""
    seq, scene = 0x801E7EDC, 5
    rec = seq + 52 * scene
    half = [0x801B266E, 0x801B2670, 0x801B2672, 0x801B2610, 0x801B2612, 0x801B2614, 0x801B2620, 0x801B2622, 0x801B2624]
    words = [0x801B25F0, 0x801B25F4, 0x801B25F8]
    span = [(0x801B24E0, 0x1A0), (rec, 52), (0x801E824C, 4), (0x801B0A04, 8), (MUSIC_BYTE, 1)]
    keep = [(a + i, cpu.rd(a + i, 1)) for a, m in span for i in range(m)]
    names = list(SCENE_WALK_CALLS)
    rows = []
    for back, at in enumerate(SCENE_WALKS):
        for _ in range(n):
            body = [rg.randrange(0x100) for _i in range(52)]
            for o in (0x0C, 0x10, 0x14, 0x24, 0x28, 0x2C):
                body[o:o + 4] = (rg.choice((-1, rg.randrange(-0x4000, 80 << 11), rg.randrange(80 << 11)))
                                 & 0xFFFFFFFF).to_bytes(4, "little")
            for o in (4, 6, 8, 0xA, 0x1C, 0x1E, 0x20, 0x22):
                body[o:o + 2] = rg.choice((0xFFFF, 0, 1, 0x82, rg.randrange(0x1000), rg.randrange(0x10000))
                                          ).to_bytes(2, "little")
            count = rg.choice((0, 0x1F, 0x20, 0x20, rg.randrange(0x21), rg.randrange(0x100)))
            place = [rg.randrange(80 << 11), -rg.randrange(0x4000), rg.randrange(80 << 11)]
            angs = [rg.choice((rg.randrange(0x1000), rg.randrange(0x10000))) for _i in range(9)]
            music = [rg.choice((0, 1, 0x50)), rg.choice((0, 1, 1, 2)), rg.choice((0, 1, rg.randrange(0x8000)))]
            for i, v in enumerate(body):
                cpu.wr(rec + i, 1, v)
            cpu.wr(0x801B266C, 1, scene)
            cpu.wr(0x801B266D, 1, count)
            for a, v in zip(words, place):
                cpu.wr(a, 4, v & 0xFFFFFFFF)
            for a, v in zip(half, angs):
                cpu.wr(a, 2, v)
            for (a, w), v in zip(((MUSIC_BYTE, 1), (0x801B0A04, 4), (SEQ_HANDLE, 2)), music):
                cpu.wr(a, w, v)
            cpu.wr(0x801E824E, 2, 0)
            cpu.r[29], cpu.pc, log, steps = 0x801FF000, at, [], 0
            while cpu.pc != SCENE_WALK_END:
                if cpu.pc in SCENE_WALK_CALLS:
                    k = SCENE_WALK_CALLS[cpu.pc][1]
                    log.append([names.index(cpu.pc)] + [s32(cpu.r[4 + i]) for i in range(k)] + [0] * (4 - k))
                    if cpu.pc != 0x8003078C:
                        cpu.pc = cpu.r[31]
                        continue
                cpu.step()
                steps += 1
                assert steps < 20000
            assert cpu.rd(0x801E824E, 2) == (1 if count >= 0x20 else 0)
            rows.append([back] + body + [count] + place + angs + music + [cpu.rd(0x801B266D, 1)]
                        + [s32(cpu.rd(a, 4)) for a in words] + [cpu.rd(a, 2) for a in half[3:]]
                        + [len(log)] + [v for c in log for v in c] + [1])
    for a, v in keep:
        cpu.wr(a, 1, v)
    return rows


ROT_MATRIX_Z = 0x80016680


def rot_z_cases(cpu, rg, n=600):
    """rot_matrix_z (0x80016680), the game's own: an angle -- the quarter
    turns, either side of a halfword's limits, any word -- and the nine
    halfwords it writes, as signed. Each row: the angle, the nine, and 1."""
    rows = []
    for _ in range(n):
        a = rg.choice((0, 0x400, 0x800, 0xC00, 0xFFF, 0x7FFF, 0x8000, rg.randrange(0x1000),
                       rg.randrange(0x10000), rg.randrange(1 << 32)))
        call(cpu, ROT_MATRIX_Z, a, SCRATCH + 0xA00)
        rows.append([s32(a)] + [s16(cpu.rd(SCRATCH + 0xA00 + 2 * i, 2)) for i in range(9)] + [1])
    return rows


HALF_BACK, CURRENT_EFFECT, SPRITE_DIGIT = 0x80056840, 0x801BA6F0, 0x80041F8C


def half_back_cases(cpu, rg, n=300):
    """effect_half_back (0x80056840), the fire ball's step back, the game's own: an effect
    record laid at scratch and named at 0x801ba6f0, its place (+0x18, +0x1c,
    +0x20) and velocity (+0x38, +0x3a, +0x3c, halfwords: odd, even, either
    sign, the limits) strewn. Each row: the place, the velocity as
    halfwords, the place after, and 1."""
    rec = SCRATCH + 0x800
    rows = []
    for _ in range(n):
        place = [rg.choice((0, rg.randrange(-0x40000, 0x40000), rg.randrange(-(1 << 31), 1 << 31)))
                 for _i in range(3)]
        vel = [rg.choice((0, 1, -1, 3, -3, 0x7FFF, 0x8000, rg.randrange(0x10000))) & 0xFFFF
               for _i in range(3)]
        for i in range(3):
            cpu.wr(rec + 0x18 + 4 * i, 4, place[i] & 0xFFFFFFFF)
            cpu.wr(rec + 0x38 + 2 * i, 2, vel[i])
        cpu.wr(CURRENT_EFFECT, 4, rec)
        call(cpu, HALF_BACK)
        rows.append(place + vel + [s32(cpu.rd(rec + 0x18 + 4 * i, 4)) for i in range(3)] + [1])
    return rows


def digit(cpu, d):
    """sprite_digit (sprite, d), the game's own: the byte it leaves at the
    sprite's +2."""
    cpu.wr(SCRATCH + 0x900, 4, 0)
    call(cpu, SPRITE_DIGIT, SCRATCH + 0x900, d)
    return cpu.rd(SCRATCH + 0x902, 1)


OBJECT_IN_VIEW, EYE_X, EYE_Z = 0x800407CC, 0x801AEC64, 0x801AEC68


def in_view_cases(cpu, rg, n=600):
    """object_in_view (0x800407cc), the game's own: a place (x at +0, z at
    +8 of what it is handed), the two extents (+0x38, +0x39 as render_walk
    hands them, bytes) and the eye's cell (0x801aec64, 0x801aec68) strewn,
    the bounds and a cell either side of them among them. Each row: x, z,
    the extents, the eye's cell, the answer (0 or 1)."""
    rows = []
    for _ in range(n):
        cx, cz = rg.randrange(-4, 84), rg.randrange(-4, 84)
        w, h = rg.choice((0, 1, 3, 80, rg.randrange(256))), rg.choice((0, 1, 3, 80, rg.randrange(256)))
        ex = cx + rg.choice((0, w, -w, w + 1, -w - 1, rg.randrange(-100, 100)))
        ez = cz + rg.choice((0, h, -h, h + 1, -h - 1, rg.randrange(-100, 100)))
        x = (cx << 11) + rg.randrange(2048)
        z = (cz << 11) + rg.randrange(2048)
        cpu.wr(SCRATCH, 4, x & 0xFFFFFFFF)
        cpu.wr(SCRATCH + 8, 4, z & 0xFFFFFFFF)
        cpu.wr(EYE_X, 4, ex & 0xFFFFFFFF)
        cpu.wr(EYE_Z, 4, ez & 0xFFFFFFFF)
        got = call(cpu, OBJECT_IN_VIEW, SCRATCH, w, h)
        rows.append([x, z, w, h, ex, ez, 1 if got else 0])
    return rows


OBJECT_COLLIDE, CURRENT_OBJECT, OBJECT_STRIDE = 0x80045AC8, 0x80198394, 0x44
OBJECT_INTERPRETER = 0x80047010


def walk_trace(cpu0):
    """object_interpreter run for one frame, the game's own, over a copy of
    the machine (the level's table as its loader leaves it), its arms
    running as they do -- sound_play stood in -- and each slot's first arm
    kept: [slot, the arm's offset from the routine] for every slot whose +4
    is not 0xff, in the order the frame reaches them."""
    import mipsrun
    import objops
    table, _info = objops.table()
    arms = set(table.values())
    cpu = mipsrun.CPU(bytearray(cpu0.ram))
    cpu.hooks[mipsrun.SOUND_PLAY] = lambda c: 0
    live = {k for k in range(396) if cpu.rd(OBJECT_TABLE + OBJECT_STRIDE * k + 4, 1) != 0xFF}
    seen = set()
    out = []
    cpu.r[31] = mipsrun.RETURN
    cpu.r[29] = mipsrun.STACK
    cpu.pc = OBJECT_INTERPRETER
    steps = 0
    while cpu.pc != mipsrun.RETURN:
        if cpu.pc in arms:
            k = (cpu.r[21] - OBJECT_TABLE) // OBJECT_STRIDE
            if k in live and k not in seen:
                seen.add(k)
                out.append([k, cpu.pc - OBJECT_INTERPRETER])
        if cpu.pc in cpu.hooks:
            cpu.r[2] = (cpu.hooks[cpu.pc](cpu) or 0) & 0xFFFFFFFF
            cpu.pc = cpu.r[31]
            continue
        cpu.step()
        steps += 1
        if steps > 30_000_000:
            raise RuntimeError("object_interpreter ran away")
    return out


PHANTOM_AT, PHANTOM_END = 0x80052FD8, 0x80053028
WORN5, WORN6, PLAYER_MP = 0x801B25D9, 0x801B25DA, 0x801B2500


def phantom_cases(cpu, rg, n=300):
    """actor_tick_driver's phantoms (0x80052fd8 .. 0x80053028), the game's
    own stretch run over a creature laid at scratch ($s0 its +3): the model
    (0x6e or another), the two worn slots (the phantom crown 0x5c or not)
    and the MP strewn, its floor (+3) 2 before. Each row: the model, the two
    worn bytes, the MP, the floor after, and 1."""
    rows = []
    a = SCRATCH + 0xB00
    for _ in range(n):
        model = rg.choice((0x6E, 0x6E, 0x6D, 0x6F, rg.randrange(256)))
        w5 = rg.choice((0x5C, 0xFF, rg.randrange(256)))
        w6 = rg.choice((0x5C, 0xFF, rg.randrange(256)))
        mp = rg.choice((0, 0, 1, rg.randrange(0x10000)))
        cpu.wr(a + 1, 1, model)
        cpu.wr(a + 3, 1, 2)
        cpu.wr(WORN5, 1, w5)
        cpu.wr(WORN6, 1, w6)
        cpu.wr(PLAYER_MP, 2, mp)
        cpu.r[16] = a + 3
        cpu.r[29] = 0x801FFE00
        cpu.pc = PHANTOM_AT
        steps = 0
        while cpu.pc != PHANTOM_END:
            cpu.step()
            steps += 1
            if steps > 1000:
                raise RuntimeError("the phantoms' stretch ran away")
        rows.append([model, w5, w6, mp, cpu.rd(a + 3, 1), 1])
    return rows


def dispatch_cases():
    """object_interpreter's switch table, the game's own: [opcode, the
    arm's offset from the routine] for each of the 236."""
    import objops
    table, _info = objops.table()
    return [[op, table[op] - OBJECT_INTERPRETER] for op in sorted(table)]
_object_levels = []      # each level's table and type rows, which object_cases' rows name


def object_cases(rg, per=50):
    """object_collide (0x80045ac8), the game's own, over every level's object
    table as its own load_object_placement leaves it (mipsrun.level_cpu): a
    point near one of its objects with a shape -- a circle of its row's +4,
    scaled by +0x38 on the row's +3 & 0x10, or a rectangle on its own +3 & 4
    -- or anywhere, the asker's radius and height, current_object (none
    mostly, else a slot) and a few records changed first: hidden (+0 0),
    emptied (the type 0xff), rescaled (+0x38) or moved. Each row: the
    level's index into _object_levels, the point, the radius, the height,
    current_object's slot (-1 none), the count of changes and each (slot,
    offset, size, value), the slot it answered (-1 none), and 1."""
    import mipsrun
    rows = []
    del _object_levels[:]
    for lv in range(28):
        try:
            cpu = mipsrun.level_cpu(lv)
        except Exception:
            continue
        table = bytes(cpu.rd(OBJECT_TABLE + i, 1) for i in range(OBJECT_STRIDE * 396))
        types = bytes(cpu.rd(OBJECT_TYPES + i, 1) for i in range(24 * 332))
        li = len(_object_levels)
        _object_levels.append({"level": lv, "table": table.hex(), "types": types.hex(),
                               "walk": walk_trace(cpu)})

        def u16(b, o):
            return b[o] | (b[o + 1] << 8)

        shaped = []
        for k in range(396):
            r = table[OBJECT_STRIDE * k:OBJECT_STRIDE * (k + 1)]
            t = u16(r, 6)
            if t == 0xFF or r[0] == 0:
                continue
            row = types[24 * t:24 * t + 24]
            if u16(row, 4) or r[3] & 4:
                shaped.append(k)
        for _ in range(per):
            changes = []
            for _c in range(rg.choice((0, 0, 1, 2, 4))):
                k = rg.choice(shaped) if shaped and rg.random() < 0.8 else rg.randrange(396)
                change = rg.choice(((0, 1, 0), (0, 1, 2), (6, 2, 0xFF), (0x38, 1, rg.randrange(256)),
                                    (0x14, 4, None), (0x1C, 4, None), (3, 1, None)))
                off, size, value = change
                if value is None:
                    old = int.from_bytes(table[OBJECT_STRIDE * k + off:OBJECT_STRIDE * k + off + size], "little")
                    value = (old ^ 4) if off == 3 else (old + rg.randrange(-0x600, 0x600)) & 0xFFFFFFFF
                changes.append([k, off, size, value])
            c2 = mipsrun.CPU(bytearray(cpu.ram))
            for k, off, size, value in changes:
                c2.wr(OBJECT_TABLE + OBJECT_STRIDE * k + off, size, value)
            if shaped and rg.random() < 0.85:
                k = rg.choice(shaped)
                at = OBJECT_TABLE + OBJECT_STRIDE * k
                x = s32(c2.rd(at + 0x14, 4)) + rg.randrange(-0x600, 0x600)
                y = s32(c2.rd(at + 0x18, 4)) + rg.randrange(-0x400, 0x200)
                z = s32(c2.rd(at + 0x1C, 4)) + rg.randrange(-0x600, 0x600)
            else:
                x, y, z = rg.randrange(0, 80 << 11), rg.randrange(-0x8000, 0x1000), rg.randrange(0, 80 << 11)
            r = rg.choice((0, 0x100, 0x190, 0x200, rg.randrange(0x600)))
            own = rg.choice((0x6A4, 0x258, 0x2710, rg.randrange(0x2000)))
            me = rg.choice((-1, -1, -1, rg.choice(shaped) if shaped else -1))
            c2.wr(CURRENT_OBJECT, 4, OBJECT_TABLE + OBJECT_STRIDE * me if me >= 0 else 0)
            got = s32(c2.call(OBJECT_COLLIDE, x & 0xFFFFFFFF, y & 0xFFFFFFFF, z & 0xFFFFFFFF, r, own))
            rows.append([li, x, y, z, r, own, me, len(changes)] + [v for ch in changes for v in ch]
                        + [got, 1])
    return rows


STEP_DISTANCES, PLAYER_HORIZONTAL = 0x8002FC94, 0x8002E3F8
STRAFE_SPEED, FACING, SPEED_MAG = 0x801B2646, 0x801B2612, 0x801B264A


def step_cases(cpu, rg, n=600):
    """player_step_distances (0x8002fc94), the game's own: player_walk's
    tail, which has no frame of its own -- it is run on one laid as
    player_walk's, its $ra slot the return -- over the two speeds strewn
    (the walk's, the run's, the limits of a halfword, whose root and
    quotients the game takes as halfwords) and the facing; player_horizontal
    stood in and its two calls logged. Each row: the strafe speed, the
    forward speed, the facing, the two calls' angle and distance, the
    magnitude it wrote, and 1."""
    import mipsrun
    calls = []

    def horizontal(c):
        calls.append([c.r[4], s16(c.r[5])])
        return 0
    cpu.hooks[PLAYER_HORIZONTAL] = horizontal
    rows = []
    for _ in range(n):
        speeds = []
        for _k in range(2):
            speeds.append(rg.choice((0, 0, rg.randrange(-0xC8, 0xC9), rg.randrange(-0x150, 0x151),
                                     rg.choice((0xC8, -0xC8, 0x150, -0x150, 400, -400, 1, -1)),
                                     rg.randrange(-0x8000, 0x8000), rg.choice((0x7FFF, -0x8000)))))
        stf, fwd = speeds
        facing = rg.choice((0, 0x400, 0xC00, rg.randrange(0x1000), rg.randrange(0x10000)))
        cpu.wr(STRAFE_SPEED, 2, stf & 0xFFFF)
        cpu.wr(STRAFE_SPEED + 2, 2, fwd & 0xFFFF)
        cpu.wr(FACING, 2, facing)
        cpu.wr(SPEED_MAG, 2, 0xBEEF)
        del calls[:]
        sp = mipsrun.STACK - 0x100
        cpu.r[29] = sp
        cpu.wr(sp + 0x30, 4, mipsrun.RETURN)
        cpu.pc = STEP_DISTANCES
        steps = 0
        while cpu.pc != mipsrun.RETURN:
            cpu.step()
            steps += 1
            if steps > 100000:
                raise RuntimeError("player_step_distances ran away")
        cpu.r[29] = mipsrun.STACK
        rows.append([stf, fwd, facing] + [v for c in calls for v in c] + [cpu.rd(SPEED_MAG, 2), 1])
    del cpu.hooks[PLAYER_HORIZONTAL]
    return rows


SPOT_TAKEN, ACTOR_IN_RANGE, ACTOR_VERTEX_POINT = 0x8004D644, 0x8004D838, 0x8004EDE0
ACTOR_TABLE, ACTOR_STRIDE, ENTITY_TABLE, ENTITY_STRIDE = 0x80185DA8, 0x88, 0x8018C7E8, 120
SKIP_MASK, CURRENT_ACTOR, CURRENT_INDEX = 0x8018FAA8, 0x8018FAB4, 0x8018FAC0


def spot_cases(cpu, rg, n=600):
    """actor_spot_taken (0x8004d644) and actor_in_range (0x8004d838), the
    game's own, over the two hundred actor slots: all but a few put down
    (+9 0), those few strewn about a point -- up or not, dying (+0xe 3) or
    not, of model 0x6e now and then, the flags at random with 0x10 (a part:
    its leader's index, its lift +0x26) and 0x400000 (a vertex's place: its
    kind's +0 0x6a or not) turned often -- with actor_skip_mask,
    current_actor and current_actor_index strewn, and actor_vertex_point
    stood in by an offset each creature keeps (held on its own: tools/
    effects.py actor_vertex). Each row: the point, r, own, the mask, the
    creature acting (-1 none) and the index; the count of the slots strewn
    and 17 numbers each -- slot, +9, +0xe, model +1, kind +2, the kind's +0,
    flags +0x28, +0x22, +0x26, x, y, z, radius +0x1c, height +0x1e, the
    offset -- then for each routine its answer, the count of vertices it
    asked for and each (slot, vertex); and 1."""
    asked = []
    offsets = {}

    def vertex(c):
        k = (c.r[4] - ACTOR_TABLE) // ACTOR_STRIDE
        asked.append([k, c.r[5]])
        for i, v in enumerate(offsets.get(k, (0, 0, 0))):
            c.wr(c.r[6] + 4 * i, 4, v & 0xFFFFFFFF)
        return 0
    cpu.hooks[ACTOR_VERTEX_POINT] = vertex
    rows = []
    for _ in range(n):
        for k in range(200):
            cpu.wr(ACTOR_TABLE + ACTOR_STRIDE * k + 9, 1, 0)
        q = [rg.randrange(0x1000, 0x28000), rg.randrange(-0x4000, 0x4000), rg.randrange(0x1000, 0x28000)]
        r = rg.choice((0, 1, 0x64, 0x578, rg.randrange(0x800)))
        own = rg.choice((0, 0x6A4, 0xC80, 0x2710, rg.randrange(0x2000)))
        mask = rg.choice((0, 0, 4, rg.randrange(256)))
        slots = sorted(rg.sample(range(200), rg.randrange(1, 9)))
        me = rg.choice((-1, -1, rg.choice(slots), rg.randrange(200)))
        index = rg.choice((200, 200, rg.randrange(200), me if me >= 0 else 200))
        offsets.clear()
        kinds = {}
        strewn = []
        for k in slots:
            a = ACTOR_TABLE + ACTOR_STRIDE * k
            kind = rg.randrange(40)
            if kind not in kinds:
                kinds[kind] = rg.choice((0x6A, 0x6A, rg.randrange(256)))
                cpu.wr(ENTITY_TABLE + ENTITY_STRIDE * kind, 1, kinds[kind])
            flags = rg.randrange(1 << 32) & rg.choice((0, 0xFF, 0xFFFFFFFF))
            flags |= rg.choice((0, 0, 0x10, 0x400000, 0x400010, 0x400400))
            f = [k, rg.choice((1, 1, 1, 1, 0, 2)), rg.choice((0, 0, 3, rg.randrange(256))),
                 rg.choice((rg.randrange(256), 0x6E, 0x6A)), kind, kinds[kind], flags,
                 rg.choice((index if index < 0x8000 else 0, rg.randrange(-1, 200))),
                 rg.choice((0, rg.randrange(-0x800, 0x800))),
                 q[0] + rg.randrange(-0x700, 0x700), q[1] + rg.randrange(-0xA00, 0x600),
                 q[2] + rg.randrange(-0x700, 0x700),
                 rg.choice((0x100, 0x200, rg.randrange(0x800))), rg.choice((0x400, 0x800, rg.randrange(0x2000))),
                 rg.randrange(-0x400, 0x400), rg.randrange(-0x800, 0x200), rg.randrange(-0x400, 0x400)]
            cpu.wr(a + 9, 1, f[1])
            cpu.wr(a + 0xE, 1, f[2])
            cpu.wr(a + 1, 1, f[3])
            cpu.wr(a + 2, 1, f[4])
            cpu.wr(a + 0x28, 4, f[6])
            cpu.wr(a + 0x22, 2, f[7] & 0xFFFF)
            cpu.wr(a + 0x26, 2, f[8] & 0xFFFF)
            for i in range(3):
                cpu.wr(a + 0x2C + 4 * i, 4, f[9 + i] & 0xFFFFFFFF)
            cpu.wr(a + 0x1C, 2, f[12])
            cpu.wr(a + 0x1E, 2, f[13])
            offsets[k] = f[14:17]
            strewn.append(f)
        cpu.wr(SKIP_MASK, 1, mask)
        cpu.wr(CURRENT_ACTOR, 4, ACTOR_TABLE + ACTOR_STRIDE * me if me >= 0 else 0)
        cpu.wr(CURRENT_INDEX, 4, index)
        row = q + [r, own, mask, me, index, len(strewn)] + [v for f in strewn for v in f]
        for addr in (SPOT_TAKEN, ACTOR_IN_RANGE):
            del asked[:]
            got = call(cpu, addr, q[0], q[1], q[2], r, own)
            row += [got, len(asked)] + [v for p in asked for v in p]
        rows.append(row + [1])
    del cpu.hooks[ACTOR_VERTEX_POINT]
    return rows


COLLIDE_TARGET, COLLIDE_MASK, COLLIDE_ACTOR, COLLIDE_OBJECT = 0x80033D84, 0x801E6488, 0x801E648C, 0x801E6490
TARGET_POS, TARGET_RADIUS, TARGET_HEIGHT, TARGET_EXTRA = 0x801E64A0, 0x801E64B0, 0x801E64B2, 0x801E64B4
OBJECT_TABLE, OBJECT_TYPES = 0x80191A5C, 0x8018FB3C


def target_cases():
    """collide_target (0x80033d84), the game's own, for every solid object of
    every level -- movement.solids' list, the level loaded by the game's own
    load_object_placement (mipsrun.level_cpu) -- as player_horizontal asks it
    after collide_query ran into the object (the mask 0x20, no creature):
    each row the slot, its type, the record's 0x44 bytes and the type row's
    24, then what it left -- the place, the radius at 0x801e64b0, the height
    at 0x801e64b2 and the word at 0x801e64b4 (-1 when not written) -- and 1."""
    import mipsrun
    import movement
    rows = []
    for lv in range(28):
        try:
            cpu = mipsrun.level_cpu(lv)
            lvl = movement.level(lv)
        except Exception:
            continue
        for o in movement.solids(lvl):
            k = o["slot"]
            rec = OBJECT_TABLE + 0x44 * k
            t = cpu.rd(rec + 6, 2)
            cpu.wr(COLLIDE_MASK, 4, 0x20)
            cpu.wr(COLLIDE_ACTOR, 4, 0xFFFFFFFF)
            cpu.wr(COLLIDE_OBJECT, 4, k)
            cpu.wr(TARGET_EXTRA, 2, 0xBEEF)
            cpu.call(COLLIDE_TARGET)
            e = cpu.rd(TARGET_EXTRA, 2)
            rows.append([k, t] + [cpu.rd(rec + i, 1) for i in range(0x44)]
                        + [cpu.rd(OBJECT_TYPES + 24 * t + i, 1) for i in range(24)]
                        + [s32(cpu.rd(TARGET_POS + 4 * i, 4)) for i in range(3)]
                        + [cpu.rd(TARGET_RADIUS, 2), cpu.rd(TARGET_HEIGHT, 2),
                           -1 if e == 0xBEEF else e, 1])
    return rows


EFFECT_SLOTS_FREE, EFFECT_SLOTS, EFFECT_BYTES = 0x8005BBF4, 0x801B80EC, 128 * 0x4C


def effect_free_cases(cpu, rg, n=3):
    """sub_8005bbf4, the game's own, over the 128 effect slots strewn at
    random: each row the slots' bytes before and after, and 1."""
    rows = []
    for _ in range(n):
        before = [rg.randrange(256) for _ in range(EFFECT_BYTES)]
        for i, v in enumerate(before):
            cpu.wr(EFFECT_SLOTS + i, 1, v)
        cpu.call(EFFECT_SLOTS_FREE)
        rows.append(before + [cpu.rd(EFFECT_SLOTS + i, 1) for i in range(EFFECT_BYTES)] + [1])
    return rows


SOUND_END, MUSIC_PLAYING, MUSIC_SEQ, SOUND_BANKS = 0x80015354, 0x801B0A04, 0x801B0A08, 0x801B0A2C
SOUND_END_CALLS = ((0x800699D8, 1, 2), (0x800677E8, 2, 3), (0x80071F9C, 3, 1), (0x80072CE8, 4, 1),
                   (0x80072808, 5, 1), (0x80072A94, 6, 0))   # SsSetMVol, SsSeqSetVol, SsSeqStop, SsSeqClose, SsVabClose, SsEnd


def sound_end_cases(cpu, rg, n=40):
    """sub_80015354, the game's own, over the music's two words and the 0xb3
    slots' bank ids strewn -- -1 mostly, an id now and then, a 0xfe on its
    way -- the library stood in for and logged: each row the word that says
    the music plays, its number, the slots' ids before and after, the count
    of calls and each as [code, three arguments as signed halfwords], 1."""
    log = []
    for addr, code, nargs in SOUND_END_CALLS:
        cpu.hooks[addr] = (lambda code, nargs: lambda c: log.append(
            [code] + [s16(c.r[4 + i]) for i in range(nargs)] + [0] * (3 - nargs)) or 0)(code, nargs)
    rows = []
    for _ in range(n):
        playing = rg.choice((0, 1, 1, 2))
        seq = rg.choice((0, 1, rg.randrange(0x10000)))
        ids = [rg.choice((0xFFFF,) * 6 + (rg.randrange(16), 0xFE)) for _ in range(0xB3)]
        cpu.wr(MUSIC_PLAYING, 4, playing)
        cpu.wr(MUSIC_SEQ, 2, seq)
        for s, v in enumerate(ids):
            cpu.wr(SOUND_BANKS + 8 * s + 4, 2, v)
        del log[:]
        call(cpu, SOUND_END)
        after = [cpu.rd(SOUND_BANKS + 8 * s + 4, 2) for s in range(0xB3)]
        rows.append([playing, seq] + ids + after + [len(log)] + [v for c in log for v in c] + [1])
    for addr, _code, _n in SOUND_END_CALLS:
        del cpu.hooks[addr]
    return rows


def call(cpu, addr, *args):
    return s32(cpu.call(addr, *[a & 0xFFFFFFFF for a in args]))


def capture_cases(ram, rg, n=40):
    """screen_capture (0x8003daec), the kept frame opcode 0xe8 draws on
    either side of a teleport, on a machine of its own: DrawSync, StoreImage,
    MoveImage and LoadImage stood in, frame_begin_3d pointing the draw slot
    and the ordering table's first word at scratch, frame_end_3d taking the
    two POLY_FT4s the frame filled. The game's two calls -- the grey at
    0x8009c304, 320 by 240, dir 1 and -1 -- and colours, sizes and dirs
    strewn about. Flat, for the self-test: r, g, b, w, h, dir, the frames,
    each frame's two packets as [r, g, b, code, the four corners, the four
    UVs, CLUT, page], 1."""
    import mipsrun
    cpu = mipsrun.CPU(ram)
    prims, ot = SCRATCH + 0x800, SCRATCH + 0x900
    for a in (DRAW_SYNC, LOAD_IMAGE, STORE_IMAGE, MOVE_IMAGE):
        cpu.hooks[a] = lambda c: 0
    caught = []

    def begin(c):
        slot = c.rd(CURRENT_DRAW_SLOT, 4)
        c.wr(slot + 4, 4, prims + 0x100)          # the slot's end
        c.wr(slot + 8, 4, prims)                  # its next packet
        c.wr(OT_POINTER, 4, ot)
        c.wr(ot, 4, 0x00FFFFFF)

    def end(c):
        fr = []
        for q in (prims, prims + 0x28):
            fr += [c.rd(q + 4, 1), c.rd(q + 5, 1), c.rd(q + 6, 1), c.rd(q + 7, 1)]
            fr += [s16(c.rd(q + 8 + 8 * i + j, 2)) for i in range(4) for j in (0, 2)]
            fr += [c.rd(q + 0xC + 8 * i + j, 1) for i in range(4) for j in (0, 1)]
            fr += [c.rd(q + 0xE, 2), c.rd(q + 0x16, 2)]
        caught.append(fr)
    cpu.hooks[FRAME_BEGIN_3D] = begin
    cpu.hooks[FRAME_END_3D] = end
    args = [((0x80, 0x80, 0x80), 0x140, 0xF0, 1), ((0x80, 0x80, 0x80), 0x140, 0xF0, -1)]
    for _ in range(n - len(args)):
        args.append((tuple(rg.randrange(0x100) for _ in range(3)),
                     rg.choice((0x140, rg.randrange(-0x8000, 0x10000))),
                     rg.choice((0xF0, rg.randrange(-0x8000, 0x10000))),
                     rg.choice((1, -1, 0, 2, -3, rg.randrange(-0x100, 0x100)))))
    rows = []
    for rgb, w, h, d in args:
        for i in range(3):
            cpu.wr(SCRATCH + i, 1, rgb[i])
        del caught[:]
        cpu.call(SCREEN_CAPTURE, SCRATCH, w & 0xFFFFFFFF, h & 0xFFFFFFFF, d & 0xFFFFFFFF)
        rows.append([*rgb, w, h, d, len(caught)] + [v for fr in caught for v in fr] + [1])
    return rows


def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def export(out_dir):
    """routinecheck.json for godot/selftest.gd."""
    c = cases()
    if not c:
        return None
    path = os.path.join(out_dir, "routinecheck.json")
    with open(path, "w") as fh:
        json.dump({"snapshot": SNAP, "routines": c, "object_levels": _object_levels,
                   "move_levels": _move_levels}, fh,
                  separators=(",", ":"))
    return path


if __name__ == "__main__":
    for name, rows in cases().items():
        print(f"{name:18s} {len(rows):5d} calls, e.g. {rows[len(rows) // 2]}")
