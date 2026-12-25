#!/usr/bin/env python3
"""What a creature does: its kind's behaviours, and the machine that runs them.

    python3 tools/ai.py 0            a level's kinds and their behaviours
    python3 tools/ai.py --check      the tables against every snapshot's RAM,
                                     and every check below
    python3 tools/ai.py --score [-v] actor_behaviour and actor_pick against
                                     the game's own, every level's kinds
    python3 tools/ai.py --arms [-v]  actor_tick's arms against the game's own,
                                     every level's creatures a frame at a time
    python3 tools/ai.py --vertical   actor_move_vertical against the game's own,
                                     its two queries answered from a script
    python3 tools/ai.py --anim-flag  why start_anim leaves the game's +2 out:
                                     nothing writes the switch it reads

## Where the behaviours are

`FDAT.T` entry `3n + 1`, link 0, is `block_copy`'d to `entity_table`
(`0x8018c7e8`): forty 120-byte records -- a creature's **kind** -- and after
them, at `entity_scripts` (`0x8018daa8`), the kinds' behaviour records. A kind
lists up to sixteen behaviours at +0x38, as offsets into that area on the disc
with 0xffffffff for none; `entity_table_init` (`0x80053084`) walks the kinds in
order to the first whose +0 is 0xff and turns each offset into an address and
each 0xffffffff into 0. Kinds past that one keep their raw words.

A behaviour record opens with its **opcode** -- which arm of `actor_tick`
(`0x800500a8`) runs it -- then the animation it starts (+1), a base score
(+2), a sound (+4), the rate its animation clock runs at (+8) and the
opcode's own parameters. Level 0's two monster kinds, models 50 and 51, list
the same seven: 6, 0, 5, 1, 4, 2, 3.

## How one is chosen

An awake actor (+9 == 1) carries the running behaviour at +0x60, its opcode at
+0xe and a phase at +0xf: 0 just switched in, 0xf0 running, 0xff finished.
`actor_tick_driver` runs `actor_choose` (`0x8004c01c`) on the frames where
`frame & 3 == slot & 3`, and `actor_tick` runs it again when a behaviour ends
(`0x8004c104`). It measures the distance to the player and hands it to
`actor_pick` (`0x8004bf1c`), which -- unless the phase is 0xf0 or 0 -- scores
every behaviour of the kind with `actor_behaviour` (`0x8004b984`, a 133-arm
switch on the opcode), keeps the best above -2, and switches to it with
`actor_switch` (`0x8004b94c`) if it is another one, or the running one has
finished: +0x10 = the old opcode, +0x60 = the record, +0xe = its opcode,
+0xf = 0.

The animation clock is +0x18, 0 to 0xfff: `actor_clock` (`0x8004db3c`) adds
the record's rate (+8) and keeps its size at +0x66, and `actor_clock_passed`
(`0x8004db98`) asks whether a given time was crossed in this frame's step.
`actor_start_anim` (`0x8004c130`) puts the animation at +0xc and the clock
at 0.
"""
import glob
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
ENTITY_TABLE = 0x8018C7E8
ENTITY_SCRIPTS = 0x8018DAA8
ENTITY, KINDS, SLOTS_PER_KIND = 120, 40, 16
LISTS = 0x38
ACTOR_TABLE, ACTOR_STRIDE, ACTORS = 0x80185DA8, 0x88, 200


def entity_blob(lv):
    """link 0 of the level, as entity_table_init leaves it in RAM."""
    import actors
    raw, ch = actors.links(lv)
    off, n = ch[0]
    blob = bytearray(raw[off:off + n])
    for k in range(KINDS):
        if blob[k * ENTITY] == 0xFF:
            break
        for i in range(SLOTS_PER_KIND):
            o = k * ENTITY + LISTS + 4 * i
            v = struct.unpack_from("<I", blob, o)[0]
            struct.pack_into("<I", blob, o, 0 if v == 0xFFFFFFFF else ENTITY_SCRIPTS + v)
    return blob


# How far into the area past a record its bytes are kept: an arm reads at
# most 0x2c of its own (0x18's +0x26, 0x17's +0x2a), but a volley's list at
# +0x1a runs to its own terminator, and a list that runs on past where the
# next record begins reads that record's bytes, as the game does.
RECORD_READ = 0x80


def kinds(lv, blob=None):
    """[kind] -- each {'kind', 'model', 'behaviours': [record]} for the used kinds.

    A record is {'addr', 'op', 'anim', 'score', 'raw'}: its bytes run to the next
    record the level holds.

    The behaviours are the list **to its first empty slot**: actor_pick
    (0x8004bf1c) and kind_behaviour_with_op (0x8004c068) both stop there. Two
    kinds hold a record in the sixteenth slot after ten empty ones -- level
    22's kind 4 and level 24's kind 2 -- which the game never reaches;
    'ptrs' keeps every slot's record, for where the records end.
    """
    blob = blob or entity_blob(lv)
    addrs = set()
    out = []
    for k in range(KINDS):
        e = blob[k * ENTITY:(k + 1) * ENTITY]
        if e[0] == 0xFF:
            break
        slots = struct.unpack_from("<16I", e, LISTS)
        ptrs = [p for p in slots if p]
        reached = list(slots[:slots.index(0)] if 0 in slots else slots)
        addrs.update(ptrs)
        out.append({"kind": k, "model": struct.unpack_from("<H", e, 0)[0] - 0x400,
                    "ptrs": ptrs, "reached": reached})
    order = sorted(addrs) + [ENTITY_TABLE + len(blob)]
    nxt = {a: b for a, b in zip(order, order[1:])}
    for kd in out:
        kd["behaviours"] = []
        for p in kd.pop("reached"):
            o = p - ENTITY_TABLE
            raw = bytes(blob[o:max(nxt[p] - ENTITY_TABLE, min(o + RECORD_READ, len(blob)))])
            kd["behaviours"].append({"addr": p, "op": raw[0], "anim": raw[1],
                                     "score": raw[2], "raw": raw})
    return out


# ---------------------------------------------------------------------------
# The machine: a creature as a dict of the actor fields actor_tick uses.
#
#   x y z      +0x2c +0x30 +0x34       yaw   +0x42     turn  +0x58
#   vx vz      +0x50 +0x54             vy    +0x52     vst   +0xd
#   rec        +0x60 (a behaviour record, or None)     op    +0xe
#   phase      +0xf   0 new, 0xf0 running, 0xff done   prev  +0x10
#   anim       +0xc   clock +0x18   step +0x66         aim   +0x64
#   sub        +0x70  (a behaviour's own state)        n72   +0x72
#   flee, cut  +0x70, +0x71 in opcode 5                 radius +0x1c, height +0x1e
#
# `kind` is the entity record's fields: 'accel' +3, 'turn_accel' +4, 'fall' +5,
# 'radius' +0x12, 'height' +0x14, and the behaviour list.

def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v >= 0x8000 else v


def u16f(raw, off):
    return struct.unpack_from("<H", raw, off)[0] if off + 2 <= len(raw) else 0


def s16f(raw, off):
    return struct.unpack_from("<h", raw, off)[0] if off + 2 <= len(raw) else 0


def rand_score(x, rand):
    """0x800170c0: ((rand() + rand()) * x) >> 15 -- 0 to 2x, most often x."""
    return _lo32((rand() + rand()) * x) >> 15        # mflo: the product's low word


def facing_test(a, b, tol):
    """0x80016a2c: a within tol of b either way, 0x1000 to the turn."""
    d = (a - b) & 0xFFF
    return d <= tol or d >= 0x1000 - tol


def clock(a, rate):
    """actor_clock (0x8004db3c): +0x18 += rate, 0..0xfff; |rate| at +0x66."""
    rate = s16(rate)
    a["step"] = abs(rate)
    t = s16(a["clock"] + rate)
    a["clock"] = 0xFFF if t >= 0x1000 else (0 if t < 0 else t)


def clock_loop(a, rate):
    """0x8004db08: the same, wrapping at 0x1000 instead of stopping."""
    rate = s16(rate)
    a["step"] = abs(rate)
    a["clock"] = (a["clock"] + rate) & 0xFFF


def clock_passed(a, t):
    """actor_clock_passed (0x8004db98): t crossed in this frame's step."""
    return t < a["clock"] and not t < a["clock"] - s16(a["step"])     # +0x66 read by lh


def start_anim(a, anim):
    """actor_start_anim (0x8004c130); its +2 for the actor at 0x80199148 is
    one nothing turns on (anim_flag_check)."""
    if anim != 0xFF:
        a["anim"], a["clock"] = anim, 0


def switch(a, rec):
    """actor_switch (0x8004b94c)."""
    a["prev"] = a["op"]
    if rec is None:
        a["rec"], a["op"], a["phase"] = None, 0xFF, 0xFF
    else:
        a["rec"], a["op"], a["phase"] = rec, rec["op"], 0


SWING_CLOCK = 0x801B25A4      # the player's swing, -1 when none (lh)
PARALYSIS = 0x801B2568        # the player's paralysis, frames (lh)
LEVEL_25_27 = (25, 27)        # the levels whose entries 16 and 17 are not jr $ra


def never(rec):
    """What actor_behaviour returns where it hands back actor_pick's own $s0
    -- the record's address, a word 0x8018.... and so far below -2 as a
    signed one that it never wins: opcode 9's two ways out, and the level's
    entry 16 answering 0."""
    v = rec.get("addr", 0x80000000) & 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def entry16(lv, rec, dist):
    """The level's entry 16 (level_hooks + 0x40), which actor_behaviour asks
    for an opcode of 0x80 and up: on 26 levels `jr $ra`, which leaves $v0 the
    entry's own address -- not 0, so the record scores as any other; on
    levels 25 and 27 the same 17 instructions (0x801e875c, 0x801e86ac): 1 for
    an opcode not 0x85, and for 0x85 1 only while the player is beyond the
    record's +0x12 and within its +0x10."""
    if lv not in LEVEL_25_27 or rec["op"] != 0x85:
        return 1
    raw = rec["raw"]
    return 1 if dist < u16f(raw, 0x10) and u16f(raw, 0x12) < dist else 0


def score(a, rec, dist, player, rand, env=None):
    """actor_behaviour (0x8004b984), every arm of its 133-arm switch: what a
    behaviour scores, `rand_score` of the record's +2 (+3 when it is the
    running one) where a test lets it through. `env` holds what it reads
    past the creature: 'swing' (swing_clock), 'paralysis' and 'lv' for the
    level's entry 16 -- by default no swing, none and level 0."""
    env = env or {}
    op, raw, cur = rec["op"], rec["raw"], rec is a["rec"]
    if op == 0xFF:
        return 0
    base = raw[3] if cur else raw[2]

    def toward():
        brg = s16(vec_angle(player[0] - a["x"], player[2] - a["z"]))
        return brg
    if op >= 0x85 or op in DEFAULT_SCORE:         # 0x8004be94
        if op < 0x80 or entry16(env.get("lv", 0), rec, dist):
            return rand_score(base, rand)
        return never(rec)
    if op == 9:                                   # 0x8004bb44: within +0xc, faced
        if u16f(raw, 0xC) < dist:
            return 0
        if (player[1] - a["y"] + 0x3FF) & 0xFFFFFFFF < 0x7FF and not rand() < 0x1000:
            return never(rec)
        if facing_test(s16(a["yaw"]), toward(), 0x140):
            return rand_score(base, rand)
        return never(rec)
    if op == 0x1F:                                # 0x8004bd94: nearer than +0xc
        return rand_score(base, rand) if dist < u16f(raw, 0xC) else 0
    if op == 0xB:                                 # 0x8004bda0: within +0x1a, faced
        if u16f(raw, 0x1A) < dist:
            return 0
        return rand_score(base, rand) if facing_test(s16(a["yaw"]), toward(), 0x140) else 0
    if op in (0x13, 0x14):                        # 0x8004bdfc: a swing, faced
        if u16f(raw, 0xE) < dist or s16(env.get("swing", -1)) == -1:
            return 0
        if facing_test(s16(a["yaw"]), toward(), raw[0xC] << 5):
            return rand_score(base, rand)
        return 0
    if op == 0x1B:                                # 0x8004be78: at +0xc or beyond
        return 0 if dist < u16f(raw, 0xC) else rand_score(base, rand)
    if op == 0x16:                                # 0x8004be8c, with 2 and 3
        return 0
    if op == 0:                                   # 0x8004b9e8: idle when far
        return rand_score(base, rand) if u16f(raw, 0xC) < dist else 0
    if op == 1:                                   # 0x8004ba34: wander at middling range
        if not u16f(raw, 0x10) < dist or u16f(raw, 0x12) < dist:
            return 0
        return rand_score(base, rand)
    if op in (5, 0xD):                            # 0x8004baa8: close in
        if cur:
            return 0 if u16f(raw, 0x12) < dist else rand_score(raw[3], rand)
        sc = 0 if u16f(raw, 0x10) < dist else rand_score(raw[2], rand)
        if a["op"] in (4, 0x12, 0x17, 0x18, 0x84):
            sc <<= 1
        return sc
    if op in (4, 0x12, 0x17, 0x18, 0x84):         # 0x8004bbd8: strike
        if a["flags"] & 0x100 or u16f(raw, 0x1A) < dist:
            return 0
        if not overlap_y(a["y"], a["height"], player[1] + 0xC8, 0x834):
            return 0
        brg = s16(vec_angle(player[0] - a["x"], player[2] - a["z"]))
        if not facing_test(s16(a["yaw"]), brg, raw[0x10] << 4):
            return 0
        if cur:
            return rand_score(raw[3], rand)
        sc, near = raw[2], raw[0xE] << 6
        if not dist < (near + u16f(raw, 0x1A)) >> 1:
            sc -= sc // 3
        elif not dist < near:
            sc -= sc // 6
        return rand_score(sc, rand)
    if op == 0x19:                                # 0x8004bcdc: at range, facing
        if a["flags"] & 0x100:
            # flag 0x100 (+0x28) holds it back; a record whose +0xc is 0x27
            # lifts it while the player is free to move (0x801b2568 is 0)
            if raw[0xC] == 0x27 and s16(env.get("paralysis", 0)) == 0:
                a["flags"] &= ~0x100
            return 0
        if u16f(raw, 0x16) < dist or dist < u16f(raw, 0x14):
            return 0
        brg = s16(vec_angle(player[0] - a["x"], player[2] - a["z"]))
        if not facing_test(s16(a["yaw"]), brg, raw[0xD] << 4):
            return 0
        return rand_score(base, rand)
    if op in (2, 3):                              # a hit and a death: forced
        return 0
    if op == 0x70:                                # 0x8004be70
        return -1
    raise AssertionError(f"opcode {op:#x} has no arm")


# The opcodes under 0x85 the switch sends to 0x8004be94 with those past it:
# under 0x80 the plain score, 0x80..0x83 the level's entry 16 (0x84 is a strike).
DEFAULT_SCORE = frozenset(range(0x85)) - {0, 1, 2, 3, 4, 5, 9, 0xB, 0xD, 0x12, 0x13, 0x14,
                                          0x16, 0x17, 0x18, 0x19, 0x1B, 0x1F, 0x70, 0x84}


def pick(a, kind, dist, player, rand, env=None):
    """actor_pick (0x8004bf1c): the best score above -2, switched to if new."""
    if a["phase"] in (0xF0, 0):
        return
    best, best_rec = -2, None
    for rec in kind["behaviours"]:
        sc = score(a, rec, dist, player, rand, env)
        if best < sc:
            best, best_rec = sc, rec
    if best_rec is not None and (best_rec is not a["rec"] or a["phase"] == 0xFF):
        switch(a, best_rec)


def entrance(kind):
    """0x8004c068 from actor_activate: 0x15, else 6, else 0x1a, or None."""
    for op in (0x15, 6, 0x1A):
        for rec in kind["behaviours"]:
            if rec["op"] == op:
                return rec
    return None


def overlap_y(y, top, y2, top2):
    """0x80016d0c (as far as opcode 4 needs it): two bodies share height."""
    return not (y - top > y2 or y2 - top2 > y)


def vec_angle(u, v):
    import movement
    return movement.vec_angle(u, v)


# -- moving -------------------------------------------------------------------

def facing_dir(yaw):
    """0x80016240: (-sin, cos) of the yaw, 4096 to one."""
    import movement
    return -movement.game_sin(s16(yaw)), movement.game_cos(s16(yaw))


def scale11(k, v):
    """0x800168f0: each part times k, >> 11."""
    return (s16(k) * v[0]) >> 11, (s16(k) * v[1]) >> 11


def approach(cur, target, step):
    """0x80015fdc: cur towards target by |step|, not past it."""
    if step > 0:
        if cur < target:
            return min(cur + step, target)
        if target < cur:
            return max(cur - step, target)
        return cur
    if target < cur:
        return max(cur + step, target)
    if cur < target:
        return min(cur - step, target)
    return cur


def turn(a, target, most, accel):
    """0x8004e928: the turn rate +0x58 towards +-most by accel, the yaw by it,
    and onto the target if it was crossed."""
    import movement
    target = s16(target)
    yaw = s16(a["yaw"])
    if ((yaw - target) & 0xFFF) == 0:
        a["turn"] = 0
        return
    # `most` as the caller loaded it -- a halfword unsigned (lhu), which
    # actor_walk_to hands on untouched: past 0x7fff no rate reaches it
    if ((target - yaw) & 0xFFF) < 0x801:
        r = s16(a["turn"] + accel)
        a["turn"] = s16(most) if most < r else r
    else:
        r = s16(a["turn"] - accel)
        a["turn"] = s16(-most) if r < -most else r
    old = yaw
    a["yaw"] = s16(old + a["turn"])

    def gt(p, q):
        return s16(((p + 0x800) & 0xFFF) - ((q + 0x800) & 0xFFF)) > 0
    if a["turn"] > 0:
        if gt(target, old) and not gt(target, a["yaw"]):
            a["yaw"] = target
    else:
        if gt(old, target) and not gt(a["yaw"], target):
            a["yaw"] = target


def drive(a, lvl, yaw, speed, accel, flags, others=(), player=None):
    """0x8004e824: the velocity towards speed along yaw, by accel an axis."""
    d = facing_dir(yaw)
    tx, tz = scale11(speed, d)
    ax, az = scale11(accel, d)
    a["vx"] = s16(approach(a["vx"], tx, ax))
    a["vz"] = s16(approach(a["vz"], tz, az))
    return move_horizontal(a, lvl, flags, others, player)


def walk_to(a, lvl, angle, speed, most, accel, turn_accel, flags, others=(),
            player=None):
    """0x8004ea7c: turn towards angle, then drive along the yaw."""
    turn(a, angle, most, turn_accel)
    return drive(a, lvl, a["yaw"], speed, accel, flags, others, player)


def brake(a, lvl, decel, flags, others=(), player=None):
    """0x8004e6f8: the velocity shrinks by 2 * decel along itself."""
    import movement
    if a["vst"] != 0:
        return move_horizontal(a, lvl, flags, others, player)
    n = movement.game_isqrt(a["vx"] * a["vx"] + a["vz"] * a["vz"])
    if n == 0:
        return 0
    sx = movement.trunc(_lo32((a["vx"] * decel) << 1), n)      # mflo, sll: a word
    sz = movement.trunc(_lo32((a["vz"] * decel) << 1), n)
    a["vx"] = s16(approach(a["vx"], 0, sx))
    a["vz"] = s16(approach(a["vz"], 0, sz))
    return move_horizontal(a, lvl, flags, others, player)


LOG_NEAR = 0x3000       # emu/bp16.lua NEAR as the recordings so far had it: the
                        # creatures it logs round the player (0x5000 from 2026-10-05,
                        # which only makes the edge here the more cautious)
FENCE = 0x40            # a layer's byte +4: no creature may stand on it
FENCED_SURFACE = -100000  # 0xfffe7960, what collide_query writes over the floor
CREATURE_LAYERS = 0x93  # collision_layers (0x8018faac) in play: 3 in two snapshots


def fenced(lvl, x, y, z, body):
    """collide_query's flag 2 (0x80033f94): the layer tile_collision looked at
    -- collision_cell_layer, 0x801e6468 -- has 0x40 at its byte +4. The
    player's 0x31 never asks; the creatures' 0x93 does, so these are walls to
    them alone: the fences that keep a level's creatures in their own ground.
    5006 of 5006 creature positions bp16 logged stand clear of them."""
    import collision
    import movement
    if not (0 <= x <= movement.GRID_MAX and 0 <= z <= movement.GRID_MAX):
        return False
    c = lvl.cell(x >> 11, z >> 11)
    ymid = y - (((body << 4) & 0xFFFFFFFF) >> 5)
    return bool(c[collision.layer_of(c, ymid) + 4] & FENCE)


def creature_body(a):
    """A creature's queries' fifth argument: its height, with its flags
    0xc000 in the top bits (andi 0xc000, sll 16) -- 0x80000000 makes the
    water's plane (0x18) a floor, 0x40000000 a ceiling."""
    return a["height"] | ((a.get("flags", 0) & 0xC000) << 16)


def creature_query(lvl, a, x, y, z):
    """collide_query for a creature, as far as the tiles go: its radius and
    height, and the fence."""
    import movement
    mask, cur = movement.query(lvl, x, y, z, radius=a["radius"],
                               body=creature_body(a))
    if CREATURE_LAYERS & 2 and fenced(lvl, x, y, z, a["height"]):
        mask, cur = mask | 1, FENCED_SURFACE
    return mask, cur


def _clear(a, lvl, x, z, others, player):
    """collide_query for an actor: the tiles at its own radius and height,
    the fence, then the other creatures (0x10) and the player (0x80) -- each
    asked whatever the one before found (0x80034038, 0x800340fc), so both
    bits can be set. Returns the mask and the thing hit, if any, as (x, z,
    radius): collide_target's, the player before a creature."""
    import movement
    mask, cur = creature_query(lvl, a, x, a["y"], z)
    thing = None
    if a["flags"] & 4:                  # collision_layers 3 (actor_tick, 0x800500fc)
        return mask, cur, thing
    for o in others:
        if o is a or o.get("st", 1) != 1:
            continue
        if movement.in_range((o["x"], o["y"], o["z"]), x, a["y"], z,
                             o["radius"] + a["radius"], o["height"],
                             a["height"]) != -1:
            mask |= 0x10
            thing = (o["x"], o["z"], o["radius"])
            break
    if player is not None:
        if movement.in_range(player, x, a["y"], z, 0x320 + a["radius"], 0x6A4,
                             a["height"]) != -1:
            mask |= 0x80
            thing = (player[0], player[2], 0x320)
    return mask, cur, thing


def move_horizontal(a, lvl, flags, others=(), player=None):
    """actor_move_horizontal (0x8004dbc8): one step of the velocity.

    Clear (or a step up of at most 0x320 over a wall, with no flag 0x10 and
    the actor's 0x4000 clear) it goes through the ledge test when the actor
    is grounded and flag 0x24 asks: the lowest floor under the target and
    under the points one diameter ahead of the actor on each axis, and a floor
    more than 0x44c below the feet sets 0x100 and, with flag 4, refuses the
    step as a wall does. A creature, the player or an object in the way is
    gone round: a quarter turn off the bearing to it, on the side the step
    leans, at half the step's length, twice at most. A wall: the X part is
    dropped (with flag 1 the Z part takes the whole length), then once more
    -- the Z part only without flag 1, which is the same step again, or the
    X part alone at full length with it -- and then it stops; a diagonal wall
    slides along its diagonal first. Flag 8 writes the step back into the
    velocity. Returns every mask met, with 0x100 for a ledge.
    """
    import movement
    sx, sz = s16(a["vx"]), s16(a["vz"])
    if sx == 0 and sz == 0:
        return 0
    s7, s6 = sx, sz
    seen = things = diag = second = 0

    def full():
        return movement.game_isqrt(s7 * s7 + s6 * s6)
    for _ in range(16):
        tx, tz = a["x"] + sx, a["z"] + sz
        mask, cur, thing = _clear(a, lvl, tx, tz, others, player)
        take = mask == 0
        slide = False
        if not take:                                        # .L11
            seen |= mask
            if flags & 3 == 0:
                break
            if mask & 0xB0:
                things += 1
                if things == 2:
                    break
                ox, oz, _r = thing
                b = vec_angle(ox - a["x"], oz - a["z"])
                step_dir = s16(vec_angle(sx, sz))
                side = b + 0x400 if ((step_dir - s16(b)) & 0xFFF) < 0x801 else b - 0x400
                side &= 0xFFF
                n = movement.game_isqrt(sx * sx + sz * sz)
                sx = (-movement.game_sin(side) * n) >> 13
                sz = (movement.game_cos(side) * n) >> 13
                continue
            if not flags & 0x10:                            # .L13
                if a["flags"] & 0x4000:
                    slide = True
                elif mask & ~0x205 == 0:
                    if cur + 0x320 < a["y"]:
                        slide = True
                    else:
                        take = True                         # a step up, via .L3
            if not take and not slide:                      # .L14
                if mask & 1:
                    slide = True
                elif mask & 2:                              # .L22
                    if diag:
                        slide = True
                    else:
                        cx, cz = tx >> 11, tz >> 11
                        c = lvl.cell(cx, cz) if 0 <= cx < 80 and 0 <= cz < 80 else bytes(10)
                        off, _b = _layer_base(lvl, tx, tz, a["y"] - (((a["height"] << 4) & 0xFFFFFFFF) >> 5))
                        if c[off + 2] & 3 in (0, 2):       # the layer the query stopped on
                            sx = sz = (s7 + s6) >> 1
                        else:
                            sx = (s7 - s6) >> 1
                            sz = -sx
                        diag = 1
                        continue
                else:
                    break
        if take:                                            # .L3
            if a["vst"] == 0 and flags & 0x24:
                lowest = cur
                az = (a["radius"] << 1) * (1 if sz > 0 else -1) if sz else 0
                ax = (a["radius"] << 1) * (1 if sx > 0 else -1) if sx else 0
                for px, pz in ((a["x"], a["z"] + az), (a["x"] + ax, a["z"])):
                    _m, c2 = movement.query(lvl, px, a["y"], pz, radius=a["radius"],
                                            body=creature_body(a))
                    lowest = max(lowest, c2)
                if a["y"] < lowest - 0x44C:
                    seen |= 0x100
                    if flags & 4:
                        slide = True
                        take = False
            if take:                                        # .L10
                a["x"], a["z"] = tx, tz
                break
        if slide:                                           # .L15
            if second:
                sx = sz = 0
                break
            if sx != 0:
                sx = 0
                if flags & 1:
                    n = full()
                    sz = n if s6 > 0 else -n
                else:
                    sz = s6
                continue
            if sz != 0:
                sz = 0
                if flags & 1:
                    n = full()
                    sx = n if s7 > 0 else -n
                else:
                    sz = s6
                second = 1
                continue
            break
    if flags & 8:
        a["vx"], a["vz"] = s16(sx), s16(sz)
    return seen


def _layer_base(lvl, x, z, ymid):
    """select_cell_layer (0x800324f0) as collide_surface and collide_query
    leave it: the layer's offset (0 or 5, collision_layer_offset) and its
    base, -(its height byte) << 7 (collision_scratch); 0 and 0 off the grid."""
    import collision
    import movement
    if not (0 <= x <= movement.GRID_MAX and 0 <= z <= movement.GRID_MAX):
        return 0, 0
    c = lvl.cell(x >> 11, z >> 11)
    off = collision.layer_of(c, ymid)
    return off, -(c[off + 1]) << 7


def v_surface(a, lvl):
    """collide_surface (0x80033b10) at the creature, its radius, height and
    flags: (the surface, its base, the layer's offset)."""
    import movement
    _m, surf = movement.query(lvl, a["x"], a["y"], a["z"], radius=a["radius"],
                              body=creature_body(a), ymid=a["y"] - 0x500)
    off, base = _layer_base(lvl, a["x"], a["z"], a["y"] - 0x500)
    return surf, base, off


def v_query(a, lvl, x, y, z, others=(), player=None):
    """collide_query (0x80033f38) at the creature's collision_layers: the
    tiles and the fence, the other creatures (0x10) and the player (0x80) --
    (the mask, the surface it leaves, the base, the layer's offset)."""
    import movement
    keep = a["y"]
    a["y"] = y
    try:
        mask, cur, _thing = _clear(a, lvl, x, z, others, player)
    finally:
        a["y"] = keep
    body = a["height"]
    off, base = _layer_base(lvl, x, z, y - (((body << 4) & 0xFFFFFFFF) >> 5))
    return mask, cur, base, off


FALL_HURTS = 0x29          # a fall onto the player hurts from this velocity on


def move_vertical(a, lvl, kind, others=(), player=None):
    """actor_move_vertical (0x8004e330), a state machine on +0xd. Each frame
    the floor first: collide_surface at the creature, its layer to +3 (2 the
    upper, else 1), and with entity flag 0x400 the layer's base taken for the
    surface (collision_scratch) -- a creature that stands on its cell's
    ground whatever is drawn over it.

    0 grounded: a surface above the feet starts a rise at -0x64 (0x20), one
    below a fall (0x10, the velocity 0). 0x20 rises by the velocity, which
    gains 5 a frame, until the feet are on the surface. 0x10 asks
    collide_query at the next height: clear, it falls on, the velocity
    gaining the kind's +5; struck on the player alone (0x80) at 0x29 or
    faster, the player takes a blow of the kind's +6 (player_take_hit(0,
    +6, 0, 0, ..., 0x1000, 0xa, the creature's place)); a floor (4) stands
    it on the query's surface -- with 0x400 on the base, unless the feet
    are still above it, when it falls on -- and grounds it; anything else
    grounds it, or with 0x400 lets it fall on. 0x30 is a ballistic arc,
    the clock t in +0x52: y = +0x3c - t * +0x6a + (t * t * +0x6c) / 2,
    clear and it goes there, t one more and its layer to +3; struck, on
    the player the same blow, and either way it falls (0x10) from rest.
    Returns the blow on the player, (0, +6, 0, 0, 0, 0, 0, 0, 0, 0x1000,
    0xa), or None."""
    blow = None
    surf, base, off = v_surface(a, lvl)
    a["floor"] = 2 if off else 1                                 # 0x8004e3b4
    if a["flags"] & 0x400:
        surf = base
    st = a["vst"]
    crush = (0, kind.get("crush", 0), 0, 0, 0, 0, 0, 0, 0, 0x1000, 0xA)

    def fall_on(ny):                                             # .L7
        a["y"] = ny
        a["vy"] = s16(a["vy"] + kind["fall"])
    if st == 0:
        d = s32w(surf - a["y"])
        if d < 0:
            a["vst"], a["vy"] = 0x20, -0x64
        elif d > 0:
            a["vst"], a["vy"] = 0x10, 0
    elif st == 0x20:
        a["y"] = s32w(a["y"] + a["vy"])
        a["vy"] = s16(a["vy"] + 5)
        if not (surf < a["y"] and a["vy"] < 0):
            a["y"], a["vst"] = surf, 0
    elif st == 0x10:
        ny = s32w(a["y"] + a["vy"])
        mask, cur, qbase, _off = v_query(a, lvl, a["x"], ny, a["z"], others, player)
        if mask == 0:
            fall_on(ny)
        else:
            if mask == 0x80 and a["vy"] >= FALL_HURTS:
                blow = crush
            if mask & 4:
                if a["flags"] & 0x400:
                    if a["y"] < qbase:
                        fall_on(ny)
                    else:
                        a["y"], a["vy"], a["vst"] = qbase, 0, 0
                else:
                    a["y"], a["vy"], a["vst"] = cur, 0, 0
            elif a["flags"] & 0x400:
                fall_on(ny)
            else:
                a["vst"] = 0
    elif st == 0x30:
        t = a["vy"]
        lo = s32w(s32w(a.get("arc_g", 0) * t) * t)
        ny = s32w(s32w(a.get("arc_y", 0) - s32w(a.get("arc_v", 0) * t)) + (lo >> 1))
        mask, _cur, _b, qoff = v_query(a, lvl, a["x"], ny, a["z"], others, player)
        if mask == 0:
            a["y"] = ny
            a["vy"] = s16(t + 1)
            a["floor"] = 2 if qoff else 1                        # 0x8004e680
        else:
            if mask == 0x80:
                blow = crush
            a["vst"], a["vy"] = 0x10, 0
    return blow


def tick(a, kind, lvl, player, others, rand, env=None):
    """One frame of actor_tick (0x800500a8): the head -- the running record's
    sound (actor_step_sound, a roll for its note) and the flash of flag
    0x200000 -- then the arm of the opcode, every one of the switch's 32, or
    the level's entry 17 for the rest, then the tail.

    `player` is (x, y, z); `rand` the BIOS rand, 0..0x7fff; `env` what the
    machine reads past the creature (head_and_env). Returns the blows the
    frame dealt -- each actor_blow's eight arguments as the arm hands them
    (blow_args) -- or None.
    """
    env = env or {}
    rec = a["rec"]
    blow = []
    if rec is None:
        return None
    raw = rec["raw"]
    _head(a, kind, raw, rand, env)
    op = a["op"]
    dist = _dist(a, player)
    if op == 0x18:                                      # 0x800516d4, the charge
        if a["phase"] == 0:
            a["phase"] = 0xF0
            start_anim(a, raw[1])
        clock(a, s16f(raw, 8))
        # three stretches of the clock: run at +0x1c with +0xd's grip, then
        # with +0x24's, then stand (speed 0) with +0x26's
        if a["clock"] < u16f(raw, 0x22):
            speed = u16f(raw, 0x1C)
            accel = raw[0xD] if a["clock"] < u16f(raw, 0x20) else s16f(raw, 0x24)
        else:
            speed, accel = 0, s16f(raw, 0x26)
        brg = vec_angle(player[0] - a["x"], player[2] - a["z"])
        a["aim"] = brg & 0xFFFF
        walk_to(a, lvl, s16(brg), speed, u16f(raw, 0x1E), accel, kind["turn_accel"], 4,
                others, player)
        if clock_passed(a, u16f(raw, 0x18)):
            blow.append(blow_args(raw))
        _finish_if_done(a, kind, player, rand, env)
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0x13:                                      # 0x80051d1c, a guard
        if a["phase"] == 0:
            a["phase"], a["sub"] = 0xF0, 0
            set_anim(a, raw[1])
        s = s16(a["sub"])
        if s == 0:                                      # up to +0x10 of the clock
            clock(a, s16f(raw, 8))
            if not a["clock"] < u16f(raw, 0x10):
                a["sub"] = 0x10
        elif s == 0x10:                                 # held while the player swings
            if s16(env.get("swing", -1)) == -1:
                a["sub"] = 0x20
        elif s == 0x20:                                 # the rest of it
            clock(a, s16f(raw, 8))
            _finish_if_done(a, kind, player, rand, env)
        brake(a, lvl, kind["accel"], 0xA, others, player)
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0x15:                                      # 0x80051ea8, out of the ground
        if a["phase"] == 0:
            a["phase"], a["sub"] = 0xF0, 0
            start_anim(a, raw[1])
            a["radius"], a["height"] = u16f(raw, 0x14), u16f(raw, 0x16)
        s = s16(a["sub"])
        if s == 0:                                      # waits for the player
            if dist < u16f(raw, 0xC):
                a["sub"] = 2
        elif s == 2:                                    # grows to the kind's size
            clock(a, s16f(raw, 8))
            a["radius"] = lerp(u16f(raw, 0x14), kind["radius"], a["clock"]) & 0xFFFF
            a["height"] = lerp(u16f(raw, 0x16), kind["height"], a["clock"]) & 0xFFFF
            if not a["clock"] < 0xFFF:
                a["radius"], a["height"] = kind["radius"], kind["height"]
                a["sub"], a["n72"] = 3, u16f(raw, 0x10)
                start_anim(a, raw[0x18])
            if not a["clock"] < u16f(raw, 0x12):        # 0x80052240, the objects
                walk_to(a, lvl, s16(a["aim"]), u16f(raw, 0xE), 0, 0xFF, 0, 5,   # bit off
                        others, player)
        elif s == 3:                                    # and walks out, +0x10 frames
            walk_to(a, lvl, s16(a["aim"]), u16f(raw, 0xE), 0, 0xFF, 0, 5, others, player)
            a["n72"] = s16(a["n72"] - 1)
            if a["n72"] == -1:
                finish(a, kind, player, rand, env)
            clock_loop(a, raw[0x19])                    # 0x80052700
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0x1A:                                      # 0x800522f8, out of an object
        if a["phase"] == 0:
            a["phase"], a["sub"] = 0xF0, 0
            start_anim(a, raw[1])
            a["scale3"] = [0, 0, 0]
        s = s16(a["sub"])
        if s == 0:
            # the object at +0x20 open: its state +8 past 1, its +0x24 1..0xbff
            o = env.get("objects", {}).get(a.get("obj", 0), {})
            st, lift = o.get("state", 0) & 0xFFFF, s16(o.get("lift", 0))
            if st >= 2 and lift != 0 and lift < 0xC00:
                a["sub"], a["n72"] = 2, 8
                a["radius"], a["height"] = kind["radius"], kind["height"]
                a["y"] = s32w(a["y"] + 0x800)
                a["scale3"] = [kind["scale"]] * 3
                a["yaw"] = s16(o.get("yaw", 0))
                s = 2
        if s == 2:                                      # 0x800523e0: up 0x100 a frame
            a["vst"] = 0
            a["y"] = s32w(a["y"] - 0x100)
            a["n72"] = s16(a["n72"] - 1)
            if a["n72"] == 0:
                finish(a, kind, player, rand, env)
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0x1F:                                      # 0x80052aac, fading away
        n = s16(a.get("c80", 0))
        if n == 0 and u16f(raw, 0xE) != 0:
            # first, turned from the view and into its volley (0x19)
            a["c80"] = 1
            a["yaw"] = s16(env.get("view_yaw", 0) + 0x800)
            switch(a, with_op(kind, 0x19))
        else:
            a["flags"] &= ~0x1000000
            a["c80"] = (a.get("c80", 0) + 1) & 0xFFFF
            if 0 < n < 0x26:
                _fade_out(a, n == 1)
            elif n >= 0x26:                             # 0x80052b7c: gone, by its
                a["vanish"] = True                      # category, entry 19 not asked
        brake(a, lvl, kind["accel"] << 1, 0xA, others, player)
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0xE:                                       # 0x80051b78, a part's
        if a["phase"] == 0:                             # wing by its leader's turn
            a["phase"], a["sub"] = 0xF1, 0
        s = s16(a["sub"])
        t = s16(env.get("leader_turn", 0))              # actor_leader's +0x58
        if s == 0:                                      # turning right, +0xd's
            if t > 0:                                   # animation; left, +0xc's
                start_anim(a, raw[0xD])
                a["sub"] = 1
            elif t < 0:
                start_anim(a, raw[0xC])
                a["sub"] = 2
        elif s in (1, 2):                               # the clock by hand, 0x80
            if a["clock"] < 0x800:                      # a frame to the half; held
                a["clock"] = (a["clock"] + 0x80) & 0xFFFF   # while the turn lasts
            elif not (t > 0 if s == 1 else t < 0):
                a["sub"] = 3
        elif s == 3:                                    # and back down to 0
            a["clock"] = (a["clock"] - 0x80) & 0xFFFF
            if a["clock"] == 0:
                a["sub"] = 0
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0xF:                                       # 0x80051ca8, on at its aim
        if a["phase"] == 0:
            a["phase"] = 0xF0
            set_anim(a, raw[1])
        walk_to(a, lvl, s16(a["aim"]), u16f(raw, 0xC), u16f(raw, 0xE), kind["accel"],
                kind["turn_accel"], 5, others, player)
        clock(a, s16f(raw, 8))
        _finish_if_done(a, kind, player, rand, env)
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0x12:                                      # 0x80051a74, a flier's dive
        if a["phase"] == 0:
            a["phase"] = 0xF0
            set_anim(a, raw[1])
        dx = s32w(player[0] - a["x"])
        dy = s32w(player[1] - a["y"] - 0x640)
        dz = s32w(player[2] - a["z"])
        import effects
        effects.vec_length_3d(dx, dy, dz)               # asked, its answer unused
        ang = effects.vec_to_angles(dx, dy, dz)
        a["n72"], a["c74"], a["c76"] = s16(ang[0]), s16(ang[1]), s16(ang[2])
        fly_to(a, lvl, (a["n72"], a["c74"]), u16f(raw, 0x1C), u16f(raw, 0x1E), raw[0xD],
               kind["turn_accel"], 6, others, player)
        clock(a, s16f(raw, 8))
        if clock_passed(a, u16f(raw, 0x18)):
            blow.append(blow_args(raw))
        _finish_if_done(a, kind, player, rand, env)
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0x14:                                      # 0x80051dd8, backing away
        if a["phase"] == 0:
            a["phase"] = 0xF0
            a["sub"] = s16(u16f(raw, 0x12))             # the loops it runs
            set_anim(a, raw[1])
        if drive(a, lvl, s16(a["yaw"] + 0x800), u16f(raw, 0x10), 0x3E8, 5, others, player):
            a["sub"] = 1                                # met something: this loop the last
        clock_loop(a, s16f(raw, 8))
        if not a["clock"] < 0xFFF - u16f(raw, 8):       # a loop's end
            a["sub"] = s16(a["sub"] - 1)
            if a["sub"] == 0:
                a["clock"] = 0xFFF
                finish(a, kind, player, rand, env)
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0x16:                                      # 0x80051e80, standing: 0's
        if a["phase"] == 0:                             # arm, the finish before
            a["phase"] = 0xF0                           # the brake
            start_anim(a, raw[1])
        clock(a, s16f(raw, 8))
        _finish_if_done(a, kind, player, rand, env)
        brake(a, lvl, kind["accel"], 0xA, others, player)
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0x17:                                      # 0x80051598, two blows
        if a["phase"] == 0:
            a["phase"] = 0xF0
            a["sub"] = s16(u16f(raw, 0x18))             # the first one's time
            start_anim(a, raw[1])
        clock(a, s16f(raw, 8))
        if clock_passed(a, a["sub"] & 0xFFFF):          # +0x28 apart, back to 0
            a["sub"] = s16(a["sub"] + u16f(raw, 0x28))  # past +0x26
            if u16f(raw, 0x26) < a["sub"]:
                a["sub"] = 0
            blow.append(blow_args(raw, 0xE, 0x80))
        t2 = u16f(raw, 0x2A)                            # the other at +0x2a, its
        if t2 and clock_passed(a, t2):                  # own from +0x1c
            blow.append(blow_args(raw, 0x1C))
        _finish_if_done(a, kind, player, rand, env)
        brake(a, lvl, raw[0xD], 0xA, others, player)
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0x1D:                                      # 0x800527d0, up and away,
        if a["phase"] == 0:                             # turning: 0x10 frames
            a["phase"] = 0xF0
            start_anim(a, raw[1])
            fly_state(a)
            a["n72"] = 0x10
        a["pitch"] = s16(a.get("pitch", 0) + 0x80)
        a["yaw"] = s16(a["yaw"] + 0x40)
        a["y"] = s32w(a["y"] - 0x100)
        a["n72"] = s16(a["n72"] - 1)
        if a["n72"] == 0:
            finish(a, kind, player, rand, env)
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0xB:                                       # 0x800517f8, a flier's
        if a["phase"] == 0:                             # lunge at the player
            a["phase"], a["sub"] = 0xF0, 0
            set_anim(a, raw[1])
            fly_state(a)
        s = s16(a["sub"])
        if s == 0:                                      # the clock, then the way
            clock(a, s16f(raw, 8))                      # to the player's feet
            if a["clock"] >= 0xFFF:                     # at +0x72..+0x76
                import effects
                import movement
                ang = effects.vec_to_angles(s32w(player[0] - a["x"]), s32w(player[1] - a["y"]),
                                            s32w(player[2] - a["z"]))
                d = movement.direction_from_angles(ang[0], ang[1])
                a["n72"], a["c74"], a["c76"] = s16(d[0]), s16(d[1]), s16(d[2])
                a["sub"] = 1
            move_3d(a, lvl, others, player)
        elif s == 1:                                    # flown along it, the
            dv = [s16(a["n72"]), s16(a.get("c74", 0)), s16(a.get("c76", 0))]
            t = vec_scale(s16f(raw, 0x14), dv)          # velocity towards +0x14
            st = vec_scale(s16f(raw, 0x18), dv)         # by +0x18, until it
            a["vx"] = s16(approach(s16(a["vx"]), t[0], st[0]))     # strikes
            a["vy"] = s16(approach(s16(a["vy"]), t[1], st[1]))     # something
            a["vz"] = s16(approach(s16(a["vz"]), t[2], st[2]))
            r = move_3d(a, lvl, others, player)
            if r:
                if r & 0x80:                            # the player
                    a.setdefault("hits", []).append(
                        (u16f(raw, 0xE), u16f(raw, 0x10), u16f(raw, 0x12), raw[0xD], 0, 0, 0, 0, 0,
                         0x1000, 0xA, a["x"], a["y"], a["z"]))
                a["sub"] = 2
            a["pitch"] = (a.get("pitch", 0) + 0x100) & 0xFFF   # tumbling
        elif s == 2:                                    # tumbling round to level
            a["pitch"] = (a.get("pitch", 0) + 0x100) & 0xFFF
            if a["pitch"] < 0x100:
                a["pitch"], a["sub"] = 0, 3
            move_3d(a, lvl, others, player)
        elif s == 3:                                    # the clock run back to 0
            clock(a, s16(-u16f(raw, 8)))
            if a["clock"] == 0:
                finish(a, kind, player, rand, env)
            move_3d(a, lvl, others, player)
        turn(a, vec_angle(s16(a["vx"]), s16(a["vz"])), u16f(raw, 0x16), kind["turn_accel"])
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0x84:                                      # 0x80051274, a sweep: a
        if a["phase"] == 0:                             # vertex a frame off the
            a["phase"] = 0xF0                           # record's list at +0x1c
            a["n72"], a["c74"] = 0, 0
            a["sub"] = s16(u16f(raw, 0x18))
            start_anim(a, raw[1])
        clock(a, s16f(raw, 8))
        # the list's 0x8000 (back to the start), 0x8001 (a count), 0x8002 (a
        # point) and 0x8003 (a skip) are compared with the entry read signed
        # (lh) against 0x8000.. as ori loads them: never equal, so every entry
        # is a vertex, one a frame, the index on past the list's end
        v = s16f(raw, 0x1C + 2 * s16(a["n72"]))
        a["n72"] = s16(a["n72"] + 1)
        p = env["vertex"](a, v)
        pt = (s32w(p[0] + a["x"]), s32w(p[1] + a["y"]), s32w(p[2] + a["z"]))
        import movement
        if movement.in_range(pt, player[0], player[1], player[2], raw[0xE], raw[0xF],
                             0x6A4) != -1:
            keep = a["clock"]                           # the vertex 4 steps back
            c = (keep - 4 * a["step"]) & 0xFFFF
            a["clock"] = 0 if c & 0x8000 else c
            p = env["vertex"](a, v)
            a.setdefault("hits", []).append(
                (u16f(raw, 0x12), u16f(raw, 0x14), u16f(raw, 0x16), raw[0x11], 0, 0, 0, 0, 0,
                 0x1000, 0xA, s32w(p[0] + a["x"]), s32w((raw[0xF] << 4) + a["y"] + p[1]),
                 s32w(p[2] + a["z"])))
            a["clock"] = keep
        _finish_if_done(a, kind, player, rand, env)
        brake(a, lvl, raw[0xD], 0xA, others, player)
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0x1B:                                      # 0x80052620, home and
        if a["phase"] == 0:                             # down: back to its
            a["phase"], a["sub"], a["n72"] = 0xF1, 0, -1    # placement, turned
            start_anim(a, raw[0x16])                    # as placed, shrunk to
        s = s16(a["sub"])                               # the record's size and
        if s == 0:                                      # into its 0x15
            if u16f(raw, 0xE) == 0:
                a["sub"] = 1
            else:
                x = (a.get("cx", 0) << 11) + s16(a.get("fx", 0))
                z = (a.get("cz", 0) << 11) + s16(a.get("fz", 0))
                a["n72"] = s16(walk_home(a, lvl, x, z, u16f(raw, 0xE), u16f(raw, 0x10),
                                         s16(a["n72"]), kind["accel"], kind["turn_accel"], 5,
                                         others, player))
                if a["n72"] == -1:
                    a["sub"] = 1
            clock_loop(a, raw[0x17])
        elif s == 1:                                    # turned to +0x20
            turn(a, a.get("obj", 0), u16f(raw, 0x10), kind["turn_accel"])
            if s16(a["yaw"]) == a.get("obj", 0) & 0xFFFF:
                start_anim(a, raw[1])
                a["sub"] = 2
        elif s == 2:                                    # from the kind's size to
            clock(a, s16f(raw, 8))                      # the record's +0x12, +0x14
            a["radius"] = lerp(kind["radius"], u16f(raw, 0x12), a["clock"]) & 0xFFFF
            a["height"] = lerp(kind["height"], u16f(raw, 0x14), a["clock"]) & 0xFFFF
            if a["clock"] >= 0xFFF:
                a["radius"], a["height"] = u16f(raw, 0x12), u16f(raw, 0x14)
                r15 = with_op(kind, 0x15)
                if r15 is not None:
                    switch(a, r15)
                else:
                    finish(a, kind, player, rand, env)
        return _tail(a, lvl, kind, blow, others, player)
    if op == 9:                                         # 0x80050e70, a leap at
        if a["phase"] == 0:                             # the player
            a["phase"], a["sub"] = 0xF0, 0
            start_anim(a, raw[0x14])
        s = s16(a["sub"])
        if s == 0:                                      # backing off the way it
            if drive(a, lvl, s16(a["yaw"] + 0x800), u16f(raw, 0x12), kind["accel"], 5,
                     others, player):                   # faces, until it meets
                a["sub"] = 1                            # something or the player
                start_anim(a, raw[1])                   # is +0xe away
            else:
                clock_loop(a, s16f(raw, 8))
                if not _dist(a, player) < u16f(raw, 0xE):
                    a["sub"] = 1
                    start_anim(a, raw[1])
        elif s == 1:                                    # crouched, then thrown
            clock(a, raw[0x16])                         # at the player's chest
            if a["clock"] >= 0xFFF:
                t = lob_to(a, 1, player[0], s32w(player[1] - 0x1F4), player[2], raw[0x17],
                           u16f(raw, 0x10))
                if t <= 0:                              # no throw: landed at once
                    a["sub"] = 3
                    start_anim(a, raw[0x15])
                    return _tail(a, lvl, kind, blow, others, player)
                a["sub"] = 2
            brake(a, lvl, kind["accel"] << 1, 0xA, others, player)
        elif s == 2:                                    # in the air, on at the
            if a["vst"] == 0:                           # throw's own speed
                a["sub"] = 3
                start_anim(a, raw[0x15])
            else:
                walk_to(a, lvl, s16(a["yaw"]), s16(a.get("arc_h", 0)), 0,
                        s16(a.get("arc_h", 0)), kind["turn_accel"], 0xA, others, player)
        elif s == 3:                                    # landed
            clock(a, raw[0x16])
            _finish_if_done(a, kind, player, rand, env)
            brake(a, lvl, s16(a.get("arc_h", 0)) >> 4, 0xA, others, player)
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0xA:                                       # 0x80051054, a flier
        if a["phase"] == 0:                             # buzzing about at random
            a["phase"] = 0xF1
            set_anim(a, raw[1])
            fly_state(a)
        top, step = u16f(raw, 0xC), u16f(raw, 0x10)
        for key in ("vx", "vz", "vy"):                  # each a roll: one in 16
            r = rand()                                  # faster by +0x10, one
            if r < 0x800:                               # slower, within +0xc
                a[key] = s16(a[key] + step)
                if top < a[key]:
                    a[key] = s16(top)
            elif r < 0x1000:
                a[key] = s16(a[key] - step)
                if a[key] < -top:
                    a[key] = s16(-top)
        move_3d(a, lvl, others, player)
        clock_loop(a, s16f(raw, 8))
        turn(a, vec_angle(s16(a["vx"]), s16(a["vz"])), u16f(raw, 0xE), kind["turn_accel"])
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0x1C:                                      # 0x80052840, thrown:
        if a["phase"] == 0:                             # tumbling on its
            a["phase"] = 0xF0                           # velocity until it
            start_anim(a, raw[1])                       # strikes something
            fly_state(a)
            a.setdefault("cued", []).append([0x32, 0])  # sound_cue_at(0x32, ...)
        a["pitch"] = s16(a.get("pitch", 0) + 0x80)
        a["yaw"] = s16(a["yaw"] + 0x40)
        r = move_3d(a, lvl, others, player)
        if r:
            if r & 0x80:                                # the player: struck
                a.setdefault("hits", []).append(hit_args(raw) + (a["x"], a["y"], a["z"]))
            switch(a, with_op(kind, 3))                 # and down, dying
            a["vx"] = a["vy"] = a["vz"] = 0
            a["vst"] = 0x10
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0x1E:                                      # 0x80052934, a bolt:
        if a["phase"] == 0:                             # through the player,
            a["phase"] = 0xF0                           # stopped by the rest
            start_anim(a, raw[1])
            fly_state(a)
        nx = s32w(s16(a["vx"]) + a["x"])
        ny = s32w(s16(a["vy"]) + a["y"])
        nz = s32w(s16(a["vz"]) + a["z"])
        r = fly_query(a, lvl, nx, ny, nz, others, player)
        if r == 0 or r & 0x80:
            if r & 0x80:
                a.setdefault("hits", []).append(hit_args(raw) + (a["x"], a["y"], a["z"]))
            a["x"], a["y"], a["z"] = nx, ny, nz
        else:
            a["vx"] = a["vy"] = a["vz"] = 0
        clock(a, s16f(raw, 8))
        if a["clock"] >= 0xFFF:
            switch(a, with_op(kind, 3))
            a["vst"] = 0x10
        return _tail(a, lvl, kind, blow, others, player)
    if op in (0xC, 0x10):                               # 0x80050978, a flier about
        _hover(a, kind, raw, lvl, player, others, rand, env)    # its home
        return _tail(a, lvl, kind, blow, others, player)
    if op in (0xD, 0x11):                               # 0x80050cf4, a flier at
        _swoop(a, kind, raw, lvl, player, others, rand, env)    # the player
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0xF0:                                      # 0x80052be8
        fly_state(a)
        return _tail(a, lvl, kind, blow, others, player)
    if op not in ARMS:                                  # 0x80052bf8: the level's
        entry17(env.get("lv", 0), a, kind, env, lvl, player, others, rand)   # entry 17
        return _tail(a, lvl, kind, blow, others, player)
    if op == 0:                                         # 0x800508b4
        if a["phase"] == 0:
            a["phase"] = 0xF0
            start_anim(a, raw[1])
        clock(a, s16f(raw, 8))
        brake(a, lvl, kind["accel"], 0xA, others, player)
        _finish_if_done(a, kind, player, rand, env)
    elif op == 1:                                       # 0x800508f4
        if a["phase"] == 0:
            a["phase"] = 0xF0
            start_anim(a, raw[1])
            a["aim"] = rand() >> 3
        else:
            hit = walk_to(a, lvl, s16(a["aim"]), u16f(raw, 0xC), u16f(raw, 0xE),
                          kind["accel"], kind["turn_accel"], 5, others, player)
            if hit or (rand() >> 5) < raw[0x14]:
                a["aim"] = rand() >> 3
        clock(a, s16f(raw, 8))
        _finish_if_done(a, kind, player, rand, env)
    elif op == 5:                                       # 0x80050b20
        if a["phase"] == 0:
            a["phase"] = 0xF0
            start_anim(a, raw[1])
            a["flee"] = 1 if a["prev"] in (4, 0x12, 0x17, 0x18) else 0
            a["cut"] = 0
        if rand() < 0x1770:
            if not dist < u16f(raw, 0x16):
                a["flee"] = 0
            elif not u16f(raw, 0x14) < dist:
                a["flee"] = 1
        brg = s16(vec_angle(player[0] - a["x"], player[2] - a["z"]))
        a["aim"] = brg
        fl = 0x21 if a["cut"] else 5
        if not a["flee"]:
            got = walk_to(a, lvl, brg, u16f(raw, 0xC), u16f(raw, 0xE),
                          kind["accel"], kind["turn_accel"], fl, others, player)
        else:
            got = drive(a, lvl, s16(brg + 0x800), u16f(raw, 0xC), kind["accel"],
                        fl, others, player)
        toggle = False
        if got & 0x100:                                  # a ledge ahead
            if not a["cut"]:
                if rand() < u16f(raw, 0x18):
                    a["cut"] = 1
                else:
                    toggle = True
        else:
            a["cut"] = 0
            toggle = bool(got)
        if toggle:
            a["flee"] = 0 if a["flee"] else 1
        a["sub"] = a["flee"] | (a["cut"] << 8)          # the two bytes of +0x70
        clock(a, s16f(raw, 8))
        _finish_if_done(a, kind, player, rand, env)
    elif op == 4:                                       # 0x800514f8
        if a["phase"] == 0:
            a["phase"] = 0xF0
            start_anim(a, raw[1])
        clock(a, s16f(raw, 8))
        if clock_passed(a, u16f(raw, 0x18)):
            blow.append(blow_args(raw))
        if a["clock"] >= 0xFFF:
            finish(a, kind, player, rand, env)
        brake(a, lvl, raw[0xD], 0xA, others, player)
    elif op == 6:                                       # 0x8005205c
        _burrowed(a, kind, raw, lvl, player, others, rand, dist, env)
    elif op == 0x19:                                    # 0x800523f0, a volley
        # the clock, and the fire times at +0x70 (+0xe, then +0x12 apart,
        # back to 0 past +0x10) that run the record's list from +0x1a through
        # actor_animation_effects -- the effects themselves are not here
        if a["phase"] == 0:
            a["phase"] = 0xF0
            start_anim(a, raw[1])
            a["sub"], a["n72"], a["c74"] = u16f(raw, 0xE), 0, 0
            if raw[7] == 1:
                a["vst"] = 0x10
        clock(a, s16f(raw, 8))
        if clock_passed(a, a["sub"]):
            a["sub"] = (a["sub"] + u16f(raw, 0x12)) & 0xFFFF
            if u16f(raw, 0x10) < s16(a["sub"]):
                a["sub"] = 0
            import effects
            a["fired"], a["n72"] = effects.volley(raw, a["n72"])
            a["c74"] = (a.get("c74", 0) + 1) & 0xFFFF   # 0x800525e0: the volleys fired
        if a["clock"] >= 0xFFF:
            finish(a, kind, player, rand, env)
        brake(a, lvl, kind["accel"], 0xA, others, player)    # 0x80052610
    elif op == 2:                                       # 0x80050400, a flinch
        if a["phase"] == 0:
            a["phase"], a["sub"] = 0xF0, 0
            start_anim(a, raw[1])
        s = s16(a["sub"])
        if s < 2 or not a["flags"] & HOLD:              # 0x80050424: held, the
            clock(a, s16f(raw, 8))                      # second half waits
        if s == 0:                                      # the tint: the record's
            a["b14"], a["fade"] = 0x3B, 0               # +0xe, faded in and out
            a["b13"] = (a.get("b13", 0) & 0xF8) | raw[0xE]
            a["sub"] = 1
        elif s == 1:
            if s16(a.get("fade", 0)) < 0x1000:
                a["fade"] = (a.get("fade", 0) + 0x200) & 0xFFFF
            if a["clock"] >= 0x7FF:
                a["sub"] = 2
        elif s == 2:
            if s16(a.get("fade", 0)) > 0:
                a["fade"] = (a.get("fade", 0) - 0x200) & 0xFFFF
            if a["clock"] >= 0xFFF:
                a["sub"] = 3
        elif s == 3:
            _untint(a, kind)
            finish(a, kind, player, rand, env)
        brake(a, lvl, kind["accel"] << 1, 0xA, others, player)   # 0x80052bd0
    elif op == 3:                                       # 0x800505a4, dying
        if a["phase"] == 0:
            a["phase"], a["sub"] = 0xF0, 0
            start_anim(a, raw[1])
            a["flags"] &= ~0x10000
            r2 = with_op(kind, 2)                       # the hit's tint, if any
            if r2 is not None:
                a["b14"], a["fade"] = 0x3B, 0
                a["b13"] = (a.get("b13", 0) & 0xF8) | r2["raw"][0xE]
        s = s16(a["sub"])
        if s == 0 and a["clock"] >= 0x400 and a["flags"] & HOLD:
            return _tail(a, lvl, kind, blow, others, player)            # 0x8005063c: held, nothing
                                                        # but the tail (0x80052c14)
        if s == 0:
            clock(a, s16f(raw, 8))
            if with_op(kind, 2) is not None:            # in under 0x800, out after
                f = s16(a.get("fade", 0))
                if a["clock"] < 0x800:
                    if f < 0x1000:
                        a["fade"] = (f + 0x200) & 0xFFFF
                elif f > 0:
                    a["fade"] = (f - 0x200) & 0xFFFF
            if clock_passed(a, 0x800):                  # 0x800506c0: what it leaves
                a["drop"] = drops(a, kind, raw, rand)
            if a["clock"] >= 0xFFF or s16f(raw, 8) == 0:
                a["sub"] = 0xF                          # 0x800507b0
                if with_op(kind, 2) is not None:
                    _untint(a, kind)
        elif s == 0x63:                                 # a part whose leader died
            return _tail(a, lvl, kind, blow, others, player)            # (the tail sets it)
        else:
            a["sub"] = (s + 1) & 0xFFFF                 # 0x80050828
            if s >= 0x26:                               # 0x80050868: gone -- the
                a["retire"] = True                      # level's entry 19, then by
            elif s >= 0x14:                             # its category -- and on
                _fade_out(a, s == 0x14)                 # through the brake; from
        brake(a, lvl, kind["accel"] << 1, 0xA, others, player)  # 0x14, fading
    return _tail(a, lvl, kind, blow, others, player)


# the opcodes actor_tick's switch has an arm for, besides the one 209 share
ARMS = frozenset(set(range(0x20)) - {7, 8} | {0x84, 0xF0})
# the arms this model has: every one of the switch's, and 0x85 of levels 25's
# and 27's entry 17
MODELLED = frozenset(set(range(0x20)) - {7, 8} | {0x84, 0x85, 0xF0})


# --- the fliers ----------------------------------------------------------------

def cell_floor(lvl, layer, x, z, radius, height):
    """collide_at_cell (0x80033b8c) as a flier asks it at its home: the
    nearest surface under (x, z) on the floor `layer` picks (2 the upper),
    queried from that floor's base (tools/actors.py floor_y, before
    stand_at_home keeps only a negative one)."""
    import collision
    c = lvl.cell(x >> 11, z >> 11)
    lay = 5 if layer == 2 else 0
    _m, cur = collision.collide(lvl, x, -128 * c[lay + 1], z, radius, arg5=height,
                                layer=lay, nearest=True)
    return cur


def fly_query(a, lvl, x, y, z, others=(), player=None):
    """collide_query as sub_8004ec08 asks it of a flier's next height: the
    tiles at its radius and height, the fence, the creatures and the
    player; not 0 is a no."""
    keep = a["y"]
    a["y"] = y
    try:
        mask, _cur, _thing = _clear(a, lvl, x, z, others, player)
    finally:
        a["y"] = keep
    return mask


def vec_scale(k, v):
    """vec_scale (0x80016928): each halfword times k (both signed) >> 12."""
    return [s16((s16(c) * s16(k)) >> 12) for c in v]


def fly_move(a, lvl, speed, accel, flags, others=(), player=None):
    """sub_8004ec08: the velocity, all three axes, towards `speed` along the
    direction of the creature's pitch (+0x40) and yaw by `accel` along the
    same; actor_move_horizontal for the ground plane (1 if it answers more
    than 0), then the height by the vertical velocity unless collide_query
    says no there (2)."""
    import movement
    d = movement.direction_from_angles(a.get("pitch", 0), a["yaw"])
    t, st = vec_scale(speed, d), vec_scale(accel, d)
    a["vx"] = s16(approach(s16(a["vx"]), t[0], st[0]))
    a["vy"] = s16(approach(s16(a["vy"]), t[1], st[1]))
    a["vz"] = s16(approach(s16(a["vz"]), t[2], st[2]))
    r = move_horizontal(a, lvl, flags, others, player)
    got = 1 if s32w(r) != 0 else 0          # sltu: any answer but 0
    ny = s32w(s16(a["vy"]) + a["y"])
    if fly_query(a, lvl, a["x"], ny, a["z"], others, player) == 0:
        a["y"] = ny
    else:
        got |= 2
    return got


def fly_to(a, lvl, target, speed, most, accel, turn_accel, flags, others=(), player=None):
    """sub_8004ed50: the yaw turned towards target's second angle (actor_turn,
    `most` as the caller loaded it), the pitch towards its first by 8
    (angle_approach), and fly_move."""
    import chests
    turn(a, s16(target[1]), most, turn_accel)
    a["pitch"] = s16(chests.approach_angle(s16(a.get("pitch", 0)), s16(target[0]), 8))
    return fly_move(a, lvl, speed, accel, flags, others, player)


def fly_anim(a, base, left, right, climb, dive, rate):
    """sub_8004f008: the animation by how the flier turns and climbs -- left
    or right by the turn's sign, climbing or diving when the vertical
    velocity (past 10 either way) is more than the turn -- the base one
    looping and switched at the loop's end, the others run to the half and
    then to their end before the next starts."""
    want, t = base, 0
    tr = s16(a["turn"])
    if tr > 0:
        want, t = right, tr
    elif tr < 0:
        want, t = left, -tr
    vy = s16(a["vy"])
    if vy >= 0xB:
        if t < vy:
            want = climb
    elif vy < 0xA and t < -vy:
        want = dive
    rate = s16(rate)
    an = a["anim"]
    if an == base:
        clock_loop(a, rate)
        if clock_passed(a, 0):
            set_anim(a, want & 0xFF)
    elif an in (left, right, climb, dive):
        if a["clock"] < 0x800:
            clock(a, rate)
        elif want != an:
            clock(a, rate)
            if not a["clock"] < 0xFFF:
                start_anim(a, want & 0xFF)


def _hover(a, kind, raw, lvl, player, others, rand, env):
    """Opcodes 0xc and 0x10 (0x80050978): a flier about its home. Coming in
    (phase 0xf1, which lets it be chosen out of): its cruising height +0x78
    the placement's +0x26 over collide_at_cell at home, the angles it steers
    by (+0x72 the pitch, +0x74 the yaw) and +0x76 0, flying state 0x60.
    Then each frame fly_to them at +0xc (most +0xe, the kind's grip and
    turn, flags 0x11); a roll of +0x13 or a knock (1) picks a new yaw, one or
    a climb refused (2) a new pitch, -0x200..0x1ff; kept within +0x10 of the
    cruising height by +0x12 on the vertical velocity. 0x10 animates by
    fly_anim (+0x14..+0x17), 0xc loops its clock."""
    if a["phase"] == 0:
        a["phase"] = 0xF1
        a["c76"] = a["c74"] = a["n72"] = 0
        x = (a.get("cx", 0) << 11) + s16(a.get("fx", 0))
        z = (a.get("cz", 0) << 11) + s16(a.get("fz", 0))
        f = env["cell_floor"](a.get("layer", 0), x, z, a["radius"], a["height"]) \
            if "cell_floor" in env else cell_floor(lvl, a.get("layer", 0), x, z,
                                                   a["radius"], a["height"])
        a["c78"] = (a.get("h", 0) + f) & 0xFFFF
        set_anim(a, raw[1])
        a["vst"] = 0x60
        got = 3
    else:
        got = fly_to(a, lvl, (a["n72"], a["c74"]), u16f(raw, 0xC), u16f(raw, 0xE),
                     kind["accel"], kind["turn_accel"], 0x11, others, player)
        if (rand() >> 5) < raw[0x13]:
            got |= 1
        if (rand() >> 5) < raw[0x13]:
            got |= 2
        cruise, band = s16(a.get("c78", 0)), u16f(raw, 0x10)
        if cruise + band < a["y"]:
            a["vy"] = s16(a["vy"] - raw[0x12])
        elif a["y"] < cruise - band:
            a["vy"] = s16(raw[0x12] + a["vy"])
    if got & 1:
        a["c74"] = rand() >> 3
    if got & 2:
        a["n72"] = s16((rand() >> 5) - 0x200)
    if a["op"] == 0x10:
        fly_anim(a, raw[1], raw[0x14], raw[0x15], raw[0x16], raw[0x17], u16f(raw, 8))
    else:
        clock_loop(a, s16f(raw, 8))


def _swoop(a, kind, raw, lvl, player, others, rand, env):
    """Opcodes 0xd and 0x11 (0x80050cf4): a flier at the player. The angles to
    the player's eye (0x640 above the feet) at +0x72..+0x76, the pitch held
    to 0x200 below the level (0xe00 past 0xe00); farther than +0x16 it is
    free to be chosen out of (phase 0xf1) and closes in, nearer than +0x14
    it turns away (+0x70 1, phase 0xf0): pitch -0x200, the yaw +0x800 off.
    fly_to that at +0xc (most +0xe, flags 0x11); 0x11 animates by fly_anim
    (+0x18..+0x1b), 0xd loops its clock."""
    if a["phase"] == 0:
        a["phase"] = 0xF0
        set_anim(a, raw[1])
        a["sub"] = 0
    dx = s32w(player[0] - a["x"])
    dy = s32w(player[1] - a["y"] - 0x640)
    dz = s32w(player[2] - a["z"])
    import effects
    d = effects.vec_length_3d(dx, dy, dz)
    ang = effects.vec_to_angles(dx, dy, dz)
    a["n72"], a["c74"], a["c76"] = s16(ang[0]), s16(ang[1]), s16(ang[2])
    p = s16(a["n72"])
    if not p < 0xE01:
        a["n72"] = 0xE00
    elif not p < 0x201:
        a["n72"] = 0x200
    if not d < u16f(raw, 0x16):
        a["sub"], a["phase"] = 0, 0xF1
    elif not u16f(raw, 0x14) < d:
        a["sub"], a["phase"] = 1, 0xF0
    if s16(a["sub"]) == 0:
        target = (a["n72"], a["c74"])
    else:
        target = (-0x200, (a["c74"] + 0x800) & 0xFFFF)
    fly_to(a, lvl, target, u16f(raw, 0xC), u16f(raw, 0xE), kind["accel"],
           kind["turn_accel"], 0x11, others, player)
    if a["op"] == 0x11:
        fly_anim(a, raw[1], raw[0x18], raw[0x19], raw[0x1A], raw[0x1B], u16f(raw, 8))
    else:
        clock_loop(a, s16f(raw, 8))


def s32w(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def set_anim(a, anim):
    """0x8004c184: actor_start_anim unless it is the animation already playing
    (the +2 left out with it: anim_flag_check)."""
    if anim != 0xFF and a["anim"] != anim:
        a["anim"], a["clock"] = anim, 0


def with_op(kind, op):
    """kind_behaviour_with_op (0x8004c068): the first record with the opcode."""
    return next((b for b in kind["behaviours"] if b["op"] == op & 0xFF), None)


def _lo32(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def entry17(lv, a, kind, env, lvl=None, player=(0, 0, 0), others=(), rand=None):
    """The level's entry 17 (level_hooks + 0x44), which actor_tick hands every
    opcode it has no arm for: jr $ra on 26 levels. On levels 25 and 27 it
    runs opcode 0x85 (0x801e87a0, 0x801e86f0 -- the same code but for the
    fade's step, 0x400 on 25 and 0x40 on 27): from +0x16 -0x2ee0 and the
    blend 0x32 it fades in by the step to 0xfff while the clock runs, walking
    at the player at +0xc (most +0xe, the kind's grip and turn) or, after a
    knock, driving straight away from it, turning about at the next; past
    0x5000 of the player (the squares against 0x19000000) or at the clock's
    end it comes on -- +0xc a frame straight at the player besides, the fade
    flickering by rand() >> 6 less 0x100 -- until within +0x14, then fades
    out by the step and, faded under 0x401 at the clock's end, finishes
    with the blend 0x37. Braking by the kind's +3 after each."""
    import movement
    if lv not in LEVEL_25_27 or a["op"] != 0x85:
        return
    raw = a["rec"]["raw"]
    step = 0x400 if lv == 25 else 0x40
    if a["phase"] == 0:
        a["phase"] = 0xF0
        a["fade"], a["b14"] = (-0x2EE0) & 0xFFFF, 0x32
        a["sub"], a["c74"], a["clock"], a["b13"] = 0, 0, 0, 7
        start_anim(a, raw[1])
    dx, dz = _lo32(player[0] - a["x"]), _lo32(player[2] - a["z"])
    ang = s16(movement.ratan2(dz, dx))
    speed = u16f(raw, 0xC)
    fx = _lo32(speed * movement.game_cos(ang)) >> 12
    fz = _lo32(speed * movement.game_sin(ang)) >> 12
    brg = vec_angle(dx, dz)
    a["aim"] = s16(brg)
    if s16(a.get("c74", 0)) == 0:
        got = walk_to(a, lvl, s16(brg), speed, u16f(raw, 0xE), kind["accel"],
                      kind["turn_accel"], 5, others, player)
    else:
        got = drive(a, lvl, s16(brg) + 0x800, speed, kind["accel"], 5, others, player)
    if got:
        a["c74"] = 1 if s16(a.get("c74", 0)) == 0 else 0
    d2 = _lo32(_lo32(dx * dx) + _lo32(dz * dz))
    r2 = _lo32(u16f(raw, 0x14) * u16f(raw, 0x14))
    s = s16(a["sub"])
    if s == 0:
        f = s16(a["fade"])
        a["fade"] = (f + step) & 0xFFFF if f < 0xFFF else 0xFFF
        clock(a, u16f(raw, 8))
        if 0x19000000 < d2 or a["clock"] >= 0xFFF:
            a["sub"], a["clock"] = 1, 0
    elif s == 1:
        clock(a, u16f(raw, 8))
        a["x"], a["z"] = _lo32(a["x"] + fx), _lo32(a["z"] + fz)
        a["fade"] = (a["fade"] - 0x100 + (rand() >> 6)) & 0xFFFF
        if d2 < r2 or a["clock"] >= 0xFFF:
            a["sub"], a["clock"] = 2, 0
    elif s == 2:
        clock(a, u16f(raw, 8))
        a["fade"] = (a["fade"] - step) & 0xFFFF
        if a["clock"] >= 0xFFF and s16(a["fade"]) < 0x401:
            a["b14"], a["b13"], a["fade"] = 0x37, 0, 0x800
            finish(a, kind, player, rand, env)
    else:
        return
    brake(a, lvl, kind["accel"], 0xA, others, player)


def _head(a, kind, raw, rand, env):
    """actor_tick before its switch (0x800500a8..0x800503d0): the running
    record's sound -- at +0xa's time on the clock (mode 0), on the frames a
    count picks (0x4000: the actor's slot, the frame 0x8018facc), or a roll
    (0x8000) -- through actor_step_sound, whose note is a roll too
    (tools/sound.py step_note); a record of 0x15 only in its sub 2. Then the
    flash of flag 0x200000, while the kind has a hit (op 2): +0x84 steps it,
    +0x16 up by 0x200 to 0xfff and back down, then the tints back and the
    flag cleared."""
    if raw[4] != 0xFF and not (raw[0] == 0x15 and s16(a["sub"]) != 2):
        t = u16f(raw, 0xA) & 0x3FFF
        mode = u16f(raw, 0xA) & 0xC000
        fire = False
        if mode == 0:
            fire = clock_passed(a, t)
        elif mode == 0x4000:
            fire = env.get("count", 0) % t == ((t * env.get("index", 0)) // 3) % t
        elif mode == 0x8000:
            fire = (rand() >> 3) < t
        if fire:
            n = min(max(0x10 - (s16(a.get("scale3", [kind["scale"]] * 3)[1]) >> 8), -12), 12)
            note = n - 2 + ((rand() * 5) >> 15)
            a.setdefault("heard", []).append([raw[4], note])
    if a["flags"] & 0x200000:
        r2 = with_op(kind, 2)
        if r2 is not None:
            st = a.get("b84", 0)
            if st == 0:
                a["b14"], a["fade"], a["b84"] = 0x3B, 0, 1
                a["b13"] = (a.get("b13", 0) & 0xF8) | r2["raw"][0xE]
            elif st == 1:
                a["fade"] = (a.get("fade", 0) + 0x200) & 0xFFFF
                if s16(a["fade"]) >= 0x1000:
                    a["fade"], a["b84"] = 0xFFF, 2
            elif st == 2:
                a["fade"] = (a.get("fade", 0) - 0x200) & 0xFFFF
                if s16(a["fade"]) < 0:
                    a["fade"], a["b84"] = 0, 3
            elif st == 3:
                _untint(a, kind)
                a["flags"] &= ~0x200000


def _untint(a, kind):
    """The tint taken off (0x80050574): the blend the actor wakes with -- 0x3e
    for a model under 0x32, else 0x37 -- its +0x13 by flag 0x80, +0x16 0x800."""
    a["b14"] = 0x3E if kind.get("model_byte", 0) < 0x32 else 0x37
    if a["flags"] & 0x80:
        a["b13"] = a.get("b13", 0) | 7
    else:
        a["b13"] = a.get("b13", 0) & 0xFB
    a["fade"] = 0x800


def _fade_out(a, first):
    """The fading a death and opcode 0x1f share (0x80052b24..0x80052b78): the
    first frame the blend 0x32 and +0x16 0x400, then +0x16 up by 0xc0 a
    frame while under 0x1000, and 0x1000 once there."""
    if first:
        a["b14"], a["fade"] = 0x32, 0x400
        a["b13"] = (a.get("b13", 0) & 7) | 5
    else:
        f = s16(a.get("fade", 0))
        a["fade"] = (f + 0xC0) & 0xFFFF if f < 0x1000 else 0x1000


def _tail(a, lvl, kind, blow, others=(), player=None):
    """0x80052c14: a part that follows its leader (+0x28 & 0x10) is placed by
    it (`follow`, which the arms' cases do not reach); else the vertical move
    unless +0x28 has 0x10000 -- a fall onto the player's blow left in
    "crushed"."""
    if not a["flags"] & 0x10 and not a["flags"] & 0x10000:
        crushed = move_vertical(a, lvl, kind, others, player)
        if crushed is not None:
            a["crushed"] = crushed
    return blow or None


def blow_args(raw, at=0xE, flag=0):
    """actor_blow's eight arguments as an arm hands them out of its record:
    near 0, then the reach, the lift and the arc at `at`, the three attacks
    at at + 4, + 6 and + 8, and the effect at at + 3 (with `flag` or'd in)
    -- 4, 0x12, 0x18 and 0x17's first blow at +0xe; 0x17's second at +0x1c."""
    b = lambda o: raw[o] if o < len(raw) else 0          # noqa: E731
    return (0, b(at), b(at + 1), b(at + 2), u16f(raw, at + 4), u16f(raw, at + 6),
            u16f(raw, at + 8), b(at + 3) | flag)


def hit_args(raw):
    """player_take_hit's eleven as 0x1c and 0x1e hand them out of their
    record: slash, blow and stab at +0xe, +0x10 and +0x12, the effect at
    +0xc, the five magic attacks at +0x14..+0x1c, the scales 0x1000 and 10;
    the place it comes from is the creature's."""
    return tuple(u16f(raw, o) for o in (0xE, 0x10, 0x12, 0xC, 0x14, 0x16, 0x18, 0x1A, 0x1C)) \
        + (0x1000, 0xA)


def lob_to(a, flag, tx, ty, tz, g, v):
    """sub_8004e27c (flag, x, y, z, g, v), through sub_8001749c: the creature
    thrown from its place onto (x, y, z) at speed v under a fall of g a frame
    -- lob_solve over vec_length_2d of the way and its height less y -- its
    speed along the ground v cos of the pitch at +0x68 and up v -sin at
    +0x6a; the arc (+0xd 0x30) from its height (+0x3c), its clock (+0x52)
    1 and g at +0x6c. The frames lob_solve found, or -1 and nothing written
    when there is no throw."""
    import effects
    import movement
    d = effects.vec_length_2d(s32w(tx - a["x"]), s32w(tz - a["z"]))
    r, t, ang = effects.lob_solve(flag, d, s32w(a["y"] - ty), g, v)
    if r != 0:
        return -1
    a["arc_h"] = s16((v * movement.game_cos(ang)) >> 12)
    a["arc_v"] = s16((v * -movement.game_sin(ang)) >> 12)
    a["vst"], a["vy"], a["arc_g"], a["arc_y"] = 0x30, 1, s16(g), a["y"]
    return s16(t)


def walk_home(a, lvl, x, z, speed, most, last, accel, turn_accel, flags, others=(),
              player=None):
    """sub_8004eaf0 (x, z, speed, most, last, accel, turn accel, flags): the
    bearing to (x, z); within 0x259 of it (|dx| + |dz|) and off `last` by
    more than 0x320 either way -- `last` not -1 -- it stops there and answers
    -1; else walk_to that bearing and answer it, 0..0xfff."""
    dx, dz = s32w(x - a["x"]), s32w(z - a["z"])
    h = vec_angle(dx, dz)
    if s16(last) != -1 and abs(dx) + abs(dz) < 0x259 \
            and not facing_test(s16(h), s16(last), 0x320):
        return -1
    walk_to(a, lvl, s16(h), speed, most, accel, turn_accel, flags, others, player)
    return h & 0xFFF


def move_3d(a, lvl, others=(), player=None):
    """actor_move_3d (0x8004e094) on the velocity +0x50..+0x54: the place
    moved by all three at once if collide_query lets it (the flier's query,
    fly_query); else each axis asked alone, x, then y, then z, and the first
    refused turned back. The first query's answer."""
    nx = s32w(s16(a["vx"]) + a["x"])
    ny = s32w(s16(a["vy"]) + a["y"])
    nz = s32w(s16(a["vz"]) + a["z"])
    r = fly_query(a, lvl, nx, ny, nz, others, player)
    if r == 0:
        a["x"], a["y"], a["z"] = nx, ny, nz
        return 0
    if fly_query(a, lvl, nx, a["y"], a["z"], others, player):
        a["vx"] = s16(-a["vx"])
    elif fly_query(a, lvl, a["x"], ny, a["z"], others, player):
        a["vy"] = s16(-a["vy"])
    elif fly_query(a, lvl, a["x"], a["y"], nz, others, player):
        a["vz"] = s16(-a["vz"])
    return r


def fly_state(a):
    """sub_8004e31c: the current actor's vertical state (+0xd) 0x60, a
    flier's, which actor_move_vertical leaves alone."""
    a["vst"] = 0x60


FOLLOWER, NO_FALL = 0x10, 0x10000


def follow(a, leader, offset, vertex, query, switch_op):
    """actor_tick's tail for a part (+0x28 & 0x10, 0x80052c28), the leader
    actor_select found in actor_leader (the slot its +0x22 names):

    category 3   its floor (+3) 0 -- never drawn; with the leader not awake
                 (+9 not 1) dormant itself (+9 0); with the leader dying (op
                 3) dying too: op 3, phase 0xf0, +0x70 0x63; else placed
    any other    the leader's floor; with the leader awake placed; else let
                 go: +0x28 loses 0x10 and gains 0x100, collide_query(its place,
                 radius, height, 0x81) -- 0x80 moves it 0x320 + its radius
                 along x, a bit of 0xf gives +0x28 0x400 -- +0x28 0x200
                 actor_switch_op(3), and the leader's velocity

    Placed: the leader's +0x40 and +0x44 (not its yaw), and the place
    leader + actor_vertex_point(leader, +0x24) - vec_rotate(the leader's three
    angles, the kind's SVECTOR at +0xc). `vertex(leader, n)` and
    `query(x, y, z, r, h, mask)` answer for the world, `switch_op(a, op)` acts."""
    import weapon
    if a["cat"] == 3:
        a["floor"] = 0
        if leader["st"] != 1:
            a["st"] = 0
            return
        if leader["op"] == 3:
            a["op"], a["phase"], a["sub"] = 3, 0xF0, 0x63
            return
    else:
        a["floor"] = leader["floor"]
        if leader["st"] != 1:
            a["flags"] = (a["flags"] & ~FOLLOWER & 0xFFFFFFFF) | 0x100
            q = query(a["x"], a["y"], a["z"], a["radius"], a["height"], 0x81)
            if q & 0x80:
                a["x"] = _lo32(a["x"] + 0x320 + a["radius"])
            if q & 0xF:
                a["flags"] |= 0x400
            if a["flags"] & 0x200:
                switch_op(a, 3)
            a["vx"], a["vy"], a["vz"] = leader["vx"], leader["vy"], leader["vz"]
            return
    a["pitch"], a["roll"] = leader["pitch"], leader["roll"]
    off = weapon.vec_rotate((leader["pitch"], leader["yaw"], leader["roll"]), offset)
    vp = vertex(leader, s16(a["vertex"]))
    for i, f in enumerate(("x", "y", "z")):
        a[f] = _lo32(leader[f] + vp[i] - off[i])


def tail_export(n=160, seed=0x3C4):
    """follow's cases for godot/selftest.gd: a part and its leader at random,
    the kind's offset, the vertex and the query's answer, and what the model
    leaves -- the part's fields and the calls."""
    import random
    rng = random.Random(seed)
    out = []
    for _ in range(n):
        pair = []
        for me in (True, False):
            pair.append({"cat": rng.choice((3, 3, 4, 0)) if me else rng.choice((0, 1)),
                         "st": rng.choice((1, 1, 1, 0, 2)),
                         "op": rng.choice((3, 2, 6, rng.randrange(0x40))),
                         "phase": 0, "sub": 0, "floor": rng.choice((1, 2, 0)),
                         "flags": 0x10 | rng.choice((0, 0x200, 0x100)) if me else 0,
                         "pitch": rng.randrange(0x10000), "yaw": rng.randrange(0x10000),
                         "roll": rng.choice((0, rng.randrange(0x10000))),
                         "vx": rng.randrange(-0x8000, 0x8000), "vy": rng.randrange(-0x8000, 0x8000),
                         "vz": rng.randrange(-0x8000, 0x8000),
                         "x": rng.randrange(0, 80 << 11), "y": -rng.randrange(0x2000),
                         "z": rng.randrange(0, 80 << 11), "radius": rng.randrange(0x800),
                         "height": rng.randrange(0x1000), "vertex": rng.randrange(0x200)})
        a, lead = pair
        offset = [rng.choice((0, rng.randrange(-0x400, 0x400))) for _ in range(3)]
        point = [rng.randrange(-0x800, 0x800) for _ in range(3)]
        answer = rng.choice((0, 0x80, 1, 0x81))
        before = dict(a)
        calls = []
        follow(a, lead, offset, lambda _l, v: point,
               lambda *q: answer, lambda _a, op: calls.append(["switch", op]))
        out.append({"part": before, "leader": lead, "offset": offset, "point": point,
                    "answer": answer, "after": a, "calls": calls})
    return out


# actor_tick's tail as the game's own runs it, from 0x80052c14 to 0x80052e2c
TAIL, TAIL_END = 0x80052C14, 0x80052E2C
VERTEX_POINT, SWITCH_OP = 0x8004EDE0, 0x8004C0B0
ACTOR_LEADER = 0x8018FABC
PART = {"cat": (0, 1), "floor": (3, 1), "st": (9, 1), "op": (0xE, 1), "phase": (0xF, 1),
        "radius": (0x1C, 2), "height": (0x1E, 2), "vertex": (0x24, 2), "flags": (0x28, 4),
        "x": (0x2C, 4), "y": (0x30, 4), "z": (0x34, 4), "pitch": (0x40, 2), "yaw": (0x42, 2),
        "roll": (0x44, 2), "vx": (0x50, 2), "vy": (0x52, 2), "vz": (0x54, 2), "sub": (0x70, 2)}


def _part_of(ram, at):
    d = {}
    for f, (o, n) in PART.items():
        v = int.from_bytes(ram[at + o:at + o + n], "little")
        if f in ("x", "y", "z"):
            v = _lo32(v)
        d[f] = v
    return d


def _part_into(ram, at, d):
    for f, (o, n) in PART.items():
        ram[at + o:at + o + n] = (d[f] & ((1 << (8 * n)) - 1)).to_bytes(n, "little")


def tail_check(out=sys.stdout, per=40, seed=0x3C3):
    """The tail against the game's own: actor_tick run from 0x80052c14 to
    0x80052e2c by tools/mipsrun.py over every snapshot with $s3 a part and
    $s6 its kind, actor_leader another slot, both strewn at random -- the
    category, the states, the opcodes, the flags, the angles, the kind's
    offset -- actor_vertex_point, collide_query and actor_switch_op stood in
    for and logged, actor_move_vertical and grid_mark logged: the part's
    every byte, the leader's, and the calls in order."""
    import memcard
    import mipsrun
    import effects
    import random
    rng = random.Random(seed)
    ok = n = 0
    first = None
    tally = {"placed": 0, "dormant": 0, "dying": 0, "let go": 0, "fall": 0}
    for path in memcard._snapshots():
        ram0 = open(path, "rb").read()
        for _ in range(per):
            ram = bytearray(ram0)
            k, j = rng.sample(range(ACTORS), 2)
            pa = (ACTOR_TABLE & 0x1FFFFF) + ACTOR_STRIDE * k
            la = (ACTOR_TABLE & 0x1FFFFF) + ACTOR_STRIDE * j
            for at, me in ((pa, True), (la, False)):
                d = _part_of(ram, at)
                d["cat"] = rng.choice((3, 3, 4, 0, 1)) if me else rng.choice((0, 1, 2))
                d["st"] = rng.choice((1, 1, 1, 0, 2))
                d["op"] = rng.choice((3, 2, 6, 0x19, rng.randrange(0x40)))
                d["floor"] = rng.choice((1, 2, 0))
                fl = d["flags"] & ~0x10710 & 0xFFFFFFFF
                if me:
                    fl |= rng.choice((0x10, 0x10, 0x10, 0x10010, 0))
                fl |= rng.choice((0, 0x200, 0x100, 0x400))
                d["flags"] = fl
                for f in ("pitch", "yaw", "roll"):
                    d[f] = rng.choice((0, rng.randrange(0x1000), rng.randrange(0x10000)))
                for f in ("vx", "vy", "vz"):
                    d[f] = rng.randrange(0x10000)
                d["x"] = rng.randrange(0, 80 << 11)
                d["y"] = -rng.randrange(0x2000)
                d["z"] = rng.randrange(0, 80 << 11)
                d["vertex"] = rng.choice((134, rng.randrange(0x200)))
                _part_into(ram, at, d)
            kind = ram[pa + 2]
            dfn = (ENTITY_TABLE & 0x1FFFFF) + ENTITY * kind
            offset = [rng.choice((0, rng.randrange(-0x400, 0x400))) for _ in range(3)]
            for i, v in enumerate(offset):
                struct.pack_into("<h", ram, dfn + 0xC + 2 * i, v)
            struct.pack_into("<I", ram, ACTOR_LEADER & 0x1FFFFF, ACTOR_TABLE + ACTOR_STRIDE * j)
            points = [[rng.randrange(-0x800, 0x800) for _ in range(3)] for _ in range(2)]
            answers = [rng.choice((0, 0, 0x80, 1, 0x81, 0x10)) for _ in range(2)]
            before = bytes(ram)
            cpu = effects._game(before)
            calls = []

            def vp(c):
                calls.append(("vertex", (c.r[4] - ACTOR_TABLE) // ACTOR_STRIDE, _s16(c.r[5])))
                for i, v in enumerate(points[0]):
                    c.wr(c.r[6] + 4 * i, 4, v & 0xFFFFFFFF)
                return 1

            def cq(c):
                sp = c.r[29]
                calls.append(("query", _s32w(c.r[4]), _s32w(c.r[5]), _s32w(c.r[6]), c.r[7] & 0xFFFF,
                              c.rd(sp + 0x10, 4) & 0xFFFF, c.rd(sp + 0x14, 4)))
                return answers[0]
            cpu.hooks[VERTEX_POINT] = vp
            cpu.hooks[COLLIDE_QUERY] = cq
            cpu.hooks[SWITCH_OP] = lambda c: calls.append(
                ("switch", (c.r[4] - ACTOR_TABLE) // ACTOR_STRIDE, c.r[5])) or 0
            cpu.hooks[MOVE_V] = lambda c: calls.append(("vertical",)) or 0
            cpu.hooks[GRID_MARK] = lambda c: calls.append(
                ("mark", _s32w(c.r[4]), _s32w(c.r[5]), c.r[6] & 0xFFFF, c.r[7])) or 0
            cpu.r[19] = ACTOR_TABLE + ACTOR_STRIDE * k
            cpu.r[22] = ENTITY_TABLE + ENTITY * kind
            cpu.r[29] = mipsrun.STACK - 0x200
            cpu.pc = TAIL
            steps = 0
            while cpu.pc != TAIL_END:
                cpu.step()
                steps += 1
                if steps > 100000:
                    raise RuntimeError("the tail ran away")
            want = bytearray(before)
            a, ld = _part_of(want, pa), _part_of(want, la)
            m_calls = []

            def m_vertex(l, v):
                m_calls.append(("vertex", j, v))
                return points[0]

            def m_query(x, y, z, r, h, mask):
                m_calls.append(("query", x, y, z, r, h, mask))
                return answers[0]
            was = dict(a)
            if a["flags"] & FOLLOWER:
                follow(a, ld, offset, m_vertex, m_query,
                       lambda me, op: m_calls.append(("switch", k, op)))
            elif not a["flags"] & NO_FALL:
                m_calls.append(("vertical",))
            if a["st"] == 1:
                m_calls.append(("mark", a["x"], a["z"], a["radius"], 1))
            _part_into(want, pa, a)
            lo, hi = (mipsrun.STACK - 0x1000) & 0x1FFFFF, mipsrun.STACK & 0x1FFFFF
            bad = [i for i in range(len(want)) if want[i] != cpu.ram[i] and not lo <= i < hi] \
                if want != cpu.ram else []
            same = not bad and calls == m_calls
            n += 1
            ok += same
            if was["flags"] & FOLLOWER:
                if was["cat"] == 3:
                    tally["dormant" if ld["st"] != 1 else "dying" if ld["op"] == 3
                          else "placed"] += 1
                else:
                    tally["placed" if ld["st"] == 1 else "let go"] += 1
            else:
                tally["fall"] += 1
            if not same and first is None:
                off = [hex(0x80000000 + i) for i in bad[:4]]
                first = (f"{os.path.basename(path)} part {k} leader {j}: bytes {off}; "
                         f"game {calls[:3]}, model {m_calls[:3]}")
    print(f"  actor_tick's tail, the game's own from 0x80052c14 over every snapshot: {ok} of "
          f"{n} runs -- the part's every byte, the leader's and the calls in order; "
          + ", ".join(f"{v} {k}" for k, v in tally.items()), file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def gold_spread(gold, rand):
    """random_spread (0x80017108): ((rand() + rand() - 0x8000) * gold) >> 15 -- the two rolls
    are made whatever the gold, a dying creature's at the clock's 0x800."""
    r = rand() + rand() - 0x8000
    v = (r * gold) & 0xFFFFFFFF
    v = v - 0x100000000 if v & 0x80000000 else v
    return v >> 15


def drops(a, kind, raw, rand):
    """What a dying creature leaves when its clock crosses 0x800 (0x800506c0..
    0x80050784): the gold -- its kind's +0x30 and the spread, two rolls made
    whatever the gold is -- through spawn_gold when it comes to more than 0;
    then a thing: for categories 0 and 4 the dying behaviour's +0xc, if it is
    not 0xff and rand() >> 7 is under its +0xd, and for category 1 the one
    the creature was placed with (+0xb, the placement's byte 6)."""
    out = []
    g = kind.get("gold", 0)
    amount = (g + gold_spread(g, rand)) & 0xFFFF
    if amount:
        out.append(drop_gold(a, amount, rand))
    cat = a.get("cat", 0)
    if cat in (0, 4):
        if raw[0xC] != 0xFF and (rand() >> 7) < raw[0xD]:
            out.append(drop_item(a, raw[0xC], rand, 0x168))
    elif cat == 1 and a.get("b6", 0xFF) != 0xFF:
        out.append(drop_item(a, a["b6"], rand, 0x172))
    return out


def drop_gold(a, amount, rand):
    """spawn_gold (0x80046294) as the dying arm calls it: the amount, at the
    creature's place half its height up, moved 600 along an angle rand() >> 3,
    turned by rand() >> 3; tools/chests.py's gold falls from there."""
    import movement
    ang = (rand() >> 3) & 0xFFFF
    x = a["x"] + ((600 * movement.game_sin(ang)) >> 12)
    z = a["z"] + ((600 * movement.game_cos(ang)) >> 12)
    y = a["y"] - (a["height"] >> 1)
    return {"type": 0x95, "amount": amount, "pos": [x, y, z], "ring": 0x15E,
            "yaw": (rand() >> 3) & 0xFFFF}


def drop_item(a, typ, rand, ring):
    """spawn_thing (0x800460bc) as the dying arm calls it: the thing at the creature's
    place half its height up, turned by rand() >> 3; `ring` the first of the
    ten slots it takes one of -- 360 for a dying behaviour's, 370 for what a
    category-1 creature carried (the gold's are 350)."""
    return {"type": typ, "amount": 0, "ring": ring,
            "pos": [a["x"], a["y"] - (a["height"] >> 1), a["z"]],
            "yaw": (rand() >> 3) & 0xFFFF}


def _dist(a, player):
    """vec_length_2d (0x80016c08) of the player less the creature, as the arms
    take it (0x6's and 0x15's waits), through the game's own root."""
    import movement
    dx, dz = (player[0] - a["x"]) >> 3, (player[2] - a["z"]) >> 3
    return movement.game_isqrt(dx * dx + dz * dz) << 3


def choose_dist(a, player):
    """The distance actor_choose (0x8004c01c) hands actor_pick: vec_length_2d
    of **the creature less the player** -- the other way round from the arms,
    and not the same number: each axis is shifted down by 3 first, which
    floors a negative one, so the two differ by up to 8 near any threshold
    (found by arm_check: a creature at 15015 of opcode 5's 15000)."""
    import movement
    dx, dz = (a["x"] - player[0]) >> 3, (a["z"] - player[2]) >> 3
    return movement.game_isqrt(dx * dx + dz * dz) << 3


def finish(a, kind, player, rand, env=None):
    """actor_finish (0x8004c104): done, and choose again at once."""
    a["phase"] = 0xFF
    pick(a, kind, choose_dist(a, player), player, rand, env)


def _finish_if_done(a, kind, player, rand, env=None):
    if a["clock"] >= 0xFFF:                             # .L173
        finish(a, kind, player, rand, env)


def _burrowed(a, kind, raw, lvl, player, others, rand, dist, env=None):
    """Opcode 6: under the ground until the player comes near, then up."""
    if a["phase"] == 0:
        a["phase"] = 0xF0
        a["sub"] = 0
        start_anim(a, raw[1])
        a["radius"], a["height"] = u16f(raw, 0x16), u16f(raw, 0x18)
        if u16f(raw, 0xE):
            a["aim"] = rand() >> 3
    sub = a["sub"]
    if sub == 0:
        clock_loop(a, s16f(raw, 8))
        if dist < u16f(raw, 0xC) and not a["clock"] < 0xFFF - u16f(raw, 8):
            a["sub"], a["clock"] = 2, 0
            start_anim(a, raw[0x1A])
        hit = walk_to(a, lvl, s16(a["aim"]), u16f(raw, 0xE), u16f(raw, 0x10),
                      kind["accel"], kind["turn_accel"], 5, others, player)
        if hit or (rand() >> 5) < raw[0x1C]:
            a["aim"] = rand() >> 3
    elif sub == 2:
        clock(a, s16f(raw, 8))
        a["radius"] = lerp(u16f(raw, 0x16), kind["radius"], a["clock"]) & 0xFFFF
        a["height"] = lerp(u16f(raw, 0x18), kind["height"], a["clock"]) & 0xFFFF
        if not a["clock"] < 0xFFF:
            a["radius"], a["height"] = kind["radius"], kind["height"]
            a["sub"], a["n72"] = 3, u16f(raw, 0x12)
        elif not a["clock"] < u16f(raw, 0x14):
            # 0x80052240: from +0x14 of the clock it walks out as it rises, as
            # sub 3 does (the objects bit out of collision_layers)
            walk_to(a, lvl, s16(a["aim"]), u16f(raw, 0xE), 0, 0xFF, 0, 5, others,
                    player)
    elif sub == 3:
        # 0x80052284: walk_to the aim with no turn of its own (most 0, turn
        # accel 0) -- a rate it already has still turns it while the aim is
        # behind -- and the objects bit out of collision_layers meanwhile
        walk_to(a, lvl, s16(a["aim"]), u16f(raw, 0xE), 0, 0xFF, 0, 5, others,
                player)
        a["n72"] = s16(a["n72"] - 1)
        if a["n72"] == -1:
            finish(a, kind, player, rand, env)
        clock(a, raw[0x1B])


def lerp(a, b, t):
    """fixed_madd (0x80017158): a + ((b - a) * t >> 12)."""
    return a + (((b - a) * t) >> 12)


def kind_of(lv, k, blob=None):
    """The fields of kind k the machine reads, with its behaviours."""
    blob = blob or entity_blob(lv)
    e = blob[k * ENTITY:(k + 1) * ENTITY]
    kd = [x for x in kinds(lv, blob) if x["kind"] == k][0]
    return {"accel": e[3], "turn_accel": e[4], "fall": e[5], "model_byte": e[0],
            "crush": e[6],          # the blow a fall onto the player deals
            "radius": u16f(e, 0x12), "height": u16f(e, 0x14),
            "behaviours": kd["behaviours"],
            # what a hit reads (actor_take_hit, held_item_tick): the push's
            # weight +2, the two arcs +0x16 and +0x18, the HP actor_copy_kind
            # copies from +0x1a, the experience +0x1e, the eight defences
            # +0x20..+0x2e and the gold +0x30
            "weight": e[2], "arc_face": s16f(e, 0x16), "arc_back": s16f(e, 0x18),
            "hp": u16f(e, 0x1A), "exp": s16f(e, 0x1E),
            "defence": [u16f(e, 0x20 + 2 * i) for i in range(8)],
            "gold": u16f(e, 0x30),
            # +0x32: the scale actor_copy_kind puts at +0x48..+0x4c, which
            # render_walk hands draw_model_plain's ScaleMatrix
            "scale": u16f(e, 0x32),
            # +0xc..+0x10: the mark sub_8004eee0 takes hold of a creature
            # by when its +0x28 & 3 is 1 (added to its place) or 2 (turned)
            "mark": [s16f(e, 0xC), s16f(e, 0xE), s16f(e, 0x10)]}


def new_actor(x, y, z, yaw, kind, flags=0):
    """What actor_wake leaves, with the entrance behaviour switched in."""
    a = {"x": x, "y": y, "z": z, "yaw": yaw, "turn": 0, "vx": 0, "vz": 0,
         "vy": 0, "vst": 0, "rec": None, "op": 0, "phase": 0xFF, "prev": 0,
         "anim": 0, "clock": 0, "step": 0, "aim": 0, "sub": 0, "n72": 0,
         "flee": 0, "cut": 0, "radius": kind["radius"],
         "height": kind["height"], "flags": flags, "st": 1}
    rec = entrance(kind)
    if rec is not None:
        switch(a, rec)
    return a


def check(out=sys.stdout):
    """The relocated table byte for byte, and every awake actor's behaviour."""
    same = total = awake = ok = snaps = 0
    blobs = {}
    for path in sorted(glob.glob(os.path.join(ROOT, "out", "snap", "*.ram"))):
        r = open(path, "rb").read()
        lv = r[0x18FAD9]
        if struct.unpack_from("<I", r, (ENTITY_TABLE & 0x1FFFFF) + LISTS)[0] == 0:
            continue                             # no level ever loaded
        snaps += 1
        if lv not in blobs:
            blobs[lv] = entity_blob(lv)
        blob = blobs[lv]
        base = ENTITY_TABLE & 0x1FFFFF
        live = r[base:base + len(blob)]
        # the kinds' own records and the behaviour area: the table as loaded
        same += sum(a == b for a, b in zip(blob, live))
        total += len(blob)
        ks = {kd["kind"]: kd for kd in kinds(lv, blob)}
        for s in range(ACTORS):
            a = r[(ACTOR_TABLE & 0x1FFFFF) + s * ACTOR_STRIDE:][:ACTOR_STRIDE]
            if a[0] == 0xFF or a[9] != 1:
                continue
            awake += 1
            p60 = struct.unpack_from("<I", a, 0x60)[0]
            kd = ks.get(a[2])
            recs = {b["addr"]: b for b in kd["behaviours"]} if kd else {}
            if p60 in recs and recs[p60]["op"] == a[0xE]:
                ok += 1
            else:
                print(f"  {os.path.basename(path)} actor {s}: +0x60 {p60:#x} "
                      f"op {a[0xE]:#x}", file=out)
    print(f"  {same} of {total} bytes of the kinds and their behaviours as "
          f"entity_table_init leaves them, over {snaps} snapshots; {ok} of "
          f"{awake} awake actors run one of their kind's behaviours, its "
          f"opcode at +0xe", file=out)
    return ok == awake and snaps > 0


def check_log(out=sys.stdout, path=None, lv=0):
    """What bp16's act= can hold the machine to without its hidden state.

    * **how long a behaviour runs**: to the end of its animation clock,
      ceil(0x1000 / rate) frames, and then actor_finish chooses again -- so
      every run of one opcode fully seen in the log is a whole number of
      cycles;
    * **how fast a creature walks**: drive's target is the record's speed
      (+0xc) times the unit facing >> 11, twice the speed, which a creature
      holds once it is up to it -- the most common step in the log.
    """
    import collections
    import math
    import replay
    rows, _ = replay.load(path) if path else replay.load()
    # one level's frames: a log that walked on to another carries its creatures
    # in the same slots, which are other creatures there
    rows = [r for r in rows if r.get("act") is not None and r["lv"] == lv]
    if not rows:
        print("  no bp16 frames with act= to check the machine against", file=out)
        return True
    ks = kinds(rows[0]["lv"])
    rate, speed = {}, {}
    for kd in ks:
        for b in kd["behaviours"]:
            # each kind its own rates: kinds 4 and 5 run opcode 5 at 0x100
            rate.setdefault((kd["kind"], b["op"]), s16f(b["raw"], 8))
            if b["op"] in (1, 5):
                speed.setdefault(b["op"], u16f(b["raw"], 0xC))
    table = __import__("actors").table(rows[0]["lv"])
    kind_at = {a["slot"]: a["kind"] for a in table if a}
    per = collections.defaultdict(list)
    for r in rows:
        for a in r["act"]:
            per[a["slot"]].append((r["f"], a["b0e"], a["pos"]))
    per = {k: v for k, v in per.items()}
    ok = bad = 0
    odd = []
    steps = collections.defaultdict(collections.Counter)
    for slot, seq in per.items():
        start = None
        for (f0, op0, p0), (f1, op1, p1) in zip(seq, seq[1:]):
            if f1 != f0 + 1:
                start = None
                continue
            if op0 == op1:
                steps[op0][round(math.hypot(p1[0] - p0[0], p1[2] - p0[2]))] += 1
            if op1 != op0:
                # a hit forces opcode 2 or 3 in mid-cycle (actor_take_hit):
                # those runs end when the blow lands, not with the clock
                r_ = rate.get((kind_at.get(slot), op0))
                if start is not None and r_ and op1 not in (2, 3):
                    cyc = -(-0x1000 // r_)
                    if (f1 - start) % cyc == 0:
                        ok += 1
                    else:
                        bad += 1
                        odd.append((op0, op1, f1 - start, cyc))
                start = f1
    walk = []
    for op in (5, 1):
        if steps.get(op) and op in speed:
            walk.append(f"opcode {op} at {steps[op].most_common(1)[0][0]} a frame "
                        f"for a speed of {speed[op]}")
    print(f"  level {lv}: {ok} of {ok + bad} runs of one behaviour last a whole "
          f"number of animation cycles; " + ", ".join(walk), file=out)
    return bad == 0


class NeedsRand(Exception):
    """A step that called rand(), which a recording cannot replay."""


def _no_rand():
    raise NeedsRand()


def sidestep(a0, a1):
    """Whether a creature's logged move is what actor_move_horizontal does
    with a thing in its way (.L11): the step turned a quarter off the bearing
    at half its length -- give or take the rounding of its two parts -- or,
    the way round blocked as well, no move at all."""
    import movement
    vx, vz = s16(a0["vel"][0]), s16(a0["vel"][1])
    n = movement.game_isqrt(vx * vx + vz * vz)
    dx, dz = a1["pos"][0] - a0["pos"][0], a1["pos"][2] - a0["pos"][2]
    d = movement.game_isqrt(dx * dx + dz * dz)
    return n > 0 and (abs(d - (n >> 1)) <= 1 or (dx, dz) == (0, 0))


def check_locked(out=sys.stdout, path=None, verbose=False, lv=0):
    """bp16's act= with the hidden fields (2026-09-28 on): each creature
    stepped once from what the log says it was, against the next frame.

    Only frames that keep the behaviour (the same record at +0x60) and run it
    (phase 0xf0) -- a switch is a choice, and a choice is rand(). The turn
    rate (+0x58) is not logged: it is taken from the yaw's last step, which
    is the rate unless that step snapped onto a target. A step that calls
    rand() is counted apart. Compared: the position, the yaw, the velocity,
    the clock."""
    import collections
    import movement
    import replay
    rows, _ = replay.load(path) if path else replay.load()
    rows = [r for r in rows if r.get("act") and "phase" in r["act"][0] and r["lv"] == lv]
    if not rows:
        print("  no bp16 frames with the full act= to lock the machine to",
              file=out)
        return True
    lv = rows[0]["lv"]
    lvl = movement.level(lv)
    kinds_by = {}
    blob = entity_blob(lv)
    for kd in kinds(lv, blob):
        kinds_by[kd["kind"]] = kind_of(lv, kd["kind"], blob)
    table = __import__("actors").table(lv)
    kind_of_slot = {a["slot"]: a["kind"] for a in table if a}
    by_addr = {}
    for k, kd in kinds_by.items():
        for rec in kd["behaviours"]:
            by_addr[rec["addr"]] = rec
    res = collections.defaultdict(lambda: [0, 0, 0])   # op -> ok, bad, rand
    firsts = []
    full, full_miss = [0, 0], []      # frames with every field logged
    try:
        doors_ = replay.doors(lv)
    except Exception:
        doors_ = []
    shoved = at_edge = edge_other = 0
    # the largest creature in the log, for how near its edge one may meet
    # another the log does not hold
    max_r = max((a["radius"] for r in rows for a in r["act"]), default=0)
    prev_yaw = {}
    hidden = {}             # slot -> what the log does not hold, from our step
    last_turn = {}          # slot -> the yaw's last step that was not 0
    for r0, r1 in zip(rows, rows[1:]):
        if r1["f"] != r0["f"] + 1:
            prev_yaw = {}
            hidden = {}
            continue
        after = {a["slot"]: a for a in r1["act"]}
        others = [{"x": a["pos"][0], "y": a["pos"][1], "z": a["pos"][2],
                   "radius": a["radius"], "height": a["height"], "st": 1,
                   "slot": a["slot"]} for a in r0["act"]]
        for a0 in r0["act"]:
            k = a0["slot"]
            a1 = after.get(k)
            py = prev_yaw.get(k)
            prev_yaw[k] = a0["yaw"]
            if py is not None and s16(a0["yaw"] - py):
                last_turn[k] = s16(a0["yaw"] - py)
            if a1 is None or a0["beh"] != a1["beh"] or a0["phase"] != 0xF0 \
                    or a1["phase"] != 0xF0 or a0["beh"] not in by_addr:
                last_turn.pop(k, None)
                hidden.pop(k, None)
                continue
            rec = by_addr[a0["beh"]]
            kind = kinds_by[kind_of_slot[k]]
            a = {"x": a0["pos"][0], "y": a0["pos"][1], "z": a0["pos"][2],
                 "yaw": a0["yaw"], "turn": last_turn.get(k, 0),
                 "vx": a0["vel"][0], "vz": a0["vel"][1], "vy": 0, "vst": 0,
                 "rec": rec, "op": rec["op"], "phase": a0["phase"], "prev": 0,
                 "anim": rec["anim"], "clock": a0["clock"],
                 "step": abs(s16f(rec["raw"], 8)), "aim": 0, "sub": a0["flee"],
                 "n72": 0, "flee": a0["flee"], "cut": a0["turn"],
                 "radius": a0["radius"], "height": a0["height"],
                 "flags": a0["flags"], "st": 1}
            h = hidden.pop(k, None)
            if "rate" in a0:
                # bp16 since 2026-09-29 logs them all: nothing to guess
                a.update({"turn": a0["rate"], "aim": a0["aim"],
                          "vst": a0["vst"], "vy": a0["vy"], "sub": a0["sub"],
                          "n72": a0["n72"]})
            elif h is not None:
                # the vertical state and speed, the turn rate and the aim, as
                # our own step of the frame before left them
                a.update(h)
            # actor_tick_driver walks the slots in order: the lower ones have
            # moved already this frame, the higher ones not yet
            me = []
            for o in others:
                if o["slot"] == k:
                    continue
                if o["slot"] < k and o["slot"] in after:
                    q = after[o["slot"]]
                    o = dict(o, x=q["pos"][0], y=q["pos"][1], z=q["pos"][2])
                me.append(o)
            if any(abs(o["x"] - r1["p"][0]) < replay.DOOR_REACH
                   and abs(o["z"] - r1["p"][2]) < replay.DOOR_REACH for o in doors_):
                # the player by a swinging door: its shove (object_interpreter,
                # before the next log line) moves them after the creature looked
                shoved += 1
                continue
            # bp16 logs the awake creatures within LOG_NEAR of the player: one
            # this near the edge may have another just beyond it in its way
            reach = a0["radius"] + max_r + abs(a0["vel"][0]) + abs(a0["vel"][1])
            edge = max(abs(a0["pos"][0] - r0["p"][0]),
                       abs(a0["pos"][2] - r0["p"][2])) > LOG_NEAR - reach
            want = (a1["pos"][0], a1["pos"][2], a1["yaw"] & 0xFFF, a1["vel"][0],
                    a1["vel"][1], a1["clock"])
            # rand(): the first try with none; a step that calls it is tried
            # with every call at 0 and at 0x7fff -- both sides of any one test
            tries, calls = [None], 0
            matched, last = False, None
            while tries:
                pick_ = tries.pop(0)
                b = dict(a)
                seq = []

                def rnd(pick_=pick_, seq=seq):
                    if pick_ is None:
                        seq.append(0)
                        raise NeedsRand()
                    i = len(seq)
                    seq.append(0)
                    return 0x7FFF if (pick_ >> i) & 1 else 0
                try:
                    tick(b, kind, lvl, r1["p"], me, rnd)
                except NeedsRand:
                    calls = 1
                    tries = list(range(1 << 1))
                    continue
                if pick_ is not None and len(seq) > calls and calls < 4:
                    calls = len(seq)
                    tries = list(range(1 << calls))
                    continue
                last = b
                got = (b["x"], b["z"], s16(b["yaw"]) & 0xFFF, b["vx"], b["vz"],
                       b["clock"])
                if got == want:
                    matched = True
                    break
            if last is not None:
                # +0x70 is in the log; these are not. The turn rate too, when
                # our step came out right; else the yaw's last step
                keep = ("vst", "vy", "aim", "n72") + (("turn",) if matched else ())
                hidden[k] = {kk: last[kk] for kk in keep}
            if not matched and edge and sidestep(a0, a1):
                # gone round a thing the log does not hold: actor_move_horizontal
                # (.L11) turns a step a quarter off the bearing to whatever is in
                # its way, at half its length, where the model walks straight on
                at_edge += 1
                continue
            edge_other += not matched and edge
            if "rate" in a0:
                full[0] += matched
                full[1] += 1
                if not matched and verbose and len(full_miss) < 12:
                    full_miss.append(f"  f={r0['f']} slot {k} op {rec['op']}: model "
                                     f"{(last or a)['x'], (last or a)['z'], s16((last or a)['yaw']) & 0xFFF, (last or a)['vx'], (last or a)['vz'], (last or a)['clock']}, "
                                     f"game {want}")
            if matched:
                res[rec["op"]][0] += 1
                if calls:
                    res[rec["op"]][2] += 1
            else:
                res[rec["op"]][1] += 1
                if verbose and len(firsts) < 12:
                    firsts.append(f"  f={r0['f']} slot {k} op {rec['op']}: "
                                  f"model {got}, game {want}")
    for line in (full_miss or firsts):
        print(line, file=out)
    if full[1]:
        print(f"  level {lv}, with every field logged (bp16 since 2026-09-29): "
              f"{full[0]} of {full[1]} creature frames exact", file=out)
    if shoved:
        print(f"  ({shoved} frames with the player by a swinging door set apart: "
              f"its shove moves them after the creature looked)", file=out)
    if at_edge:
        print(f"  ({at_edge} frames of a creature near the edge of what bp16 logs, "
              f"stepping round something at half its stride or stopped by it, set "
              f"apart: another just beyond the edge, unlogged)", file=out)
    if edge_other:
        print(f"  ({edge_other} of the frames that differ are of a creature as near "
              f"that edge: what such a neighbour changes besides -- the turn, the aim)",
              file=out)
    tot_ok = sum(v[0] for v in res.values())
    tot = sum(v[0] + v[1] for v in res.values())
    print(f"  level {lv}: {tot_ok} of {tot} creature frames stepped from the log land "
          f"where the game put them -- " + ", ".join(
              f"opcode {op}: {v[0]} of {v[0] + v[1]}" + (f" ({v[2]} of them with rand)" if v[2] else "")
              for op, v in sorted(res.items())), file=out)
    return tot_ok == tot


def bios_rand(seed=1):
    """rand() as the BIOS does it (A0:2F), from a seed: what actors.gd uses."""
    state = [seed]

    def rand():
        state[0] = (state[0] * 0x41C64E6D + 0x3039) & 0xFFFFFFFF
        return (state[0] >> 16) & 0x7FFF
    return rand


def run(lv=0, slot=20, frames=480, seed=1):
    """One creature woken at home and stepped with the player on a set path,
    for godot/selftest.gd to repeat: the start, the path, and every frame's
    position, yaw and opcode."""
    import json
    import movement
    lvl = movement.level(lv)
    rows = json.load(open(os.path.join(ROOT, "godot", "actors.json")))["levels"][str(lv)]
    home = [r for r in rows if r and r["slot"] == slot][0]
    kind = kind_of(lv, home["kind"])
    a = new_actor(home["x"], home["y"], home["z"], home["yaw"], kind,
                  flags=home["eflags"])
    rand = bios_rand(seed)
    path, out = [], []
    for f in range(frames):
        # the player stands off, then walks in, then steps back
        t = min(f, 360)
        p = (home["x"] + 9000 - t * 18, home["y"], home["z"] + 3000 - t * 6)
        path.append(list(p))
        if f & 3 == 0:
            pick(a, kind, choose_dist(a, p), p, rand)
        tick(a, kind, lvl, p, [a], rand)
        out.append([a["x"], a["y"], a["z"], a["yaw"] & 0xFFFF, a["op"]])
    return {"level": lv, "slot": slot, "kind": home["kind"], "seed": seed,
            "start": [home["x"], home["y"], home["z"], home["yaw"], home["eflags"]],
            "path": path, "frames": out}


def kinds_doc(lv, blob=None):
    """aiNN.json's body: each used kind's fields and behaviours."""
    blob = entity_blob(lv) if blob is None else blob
    doc = {"_note": "entity_table as entity_table_init leaves it: a kind's "
                    "accel (+3), turn accel (+4), fall (+5), its two sound banks "
                    "(+7, +8, 0xff none), a part's offset (the SVECTOR at +0xc), "
                    "radius (+0x12), height (+0x14) and "
                    "behaviour records, raw; tools/ai.py",
           "kinds": {}}
    for kd in kinds(lv, blob):
        k = kd["kind"]
        kf = kind_of(lv, k, blob)
        doc["kinds"][str(k)] = {
            "accel": kf["accel"], "turn_accel": kf["turn_accel"],
            "fall": kf["fall"], "crush": kf["crush"], "radius": kf["radius"],
            "height": kf["height"], "weight": kf["weight"], "arc_face": kf["arc_face"],
            "arc_back": kf["arc_back"], "hp": kf["hp"], "exp": kf["exp"],
            "defence": kf["defence"], "gold": kf["gold"], "scale": kf["scale"],
            "model_byte": kf["model_byte"],
            "banks": [blob[k * ENTITY + 7], blob[k * ENTITY + 8]],
            "offset": list(struct.unpack_from("<3h", blob, k * ENTITY + 0xC)),
            "behaviours": [list(b["raw"]) for b in kf["behaviours"]]}
    return doc


def export(out_dir, lv):
    """aiNN.json for godot/ai.gd: each used kind's fields and behaviours."""
    import json
    doc = kinds_doc(lv)
    if lv == 0:
        doc["run"] = run(lv)
        # and a kind-3 creature, whose volley (opcode 0x19) the first never uses
        doc["runs"] = [doc["run"], run(lv, 40)]
        doc["holds"] = holds(lv)
    path = os.path.join(out_dir, f"ai{lv:02d}.json")
    with open(path, "w") as f:
        json.dump(doc, f, separators=(",", ":"))
    return path


def _gd_kind(kind):
    return {"accel": kind["accel"], "turn_accel": kind["turn_accel"], "fall": kind["fall"],
            "crush": kind.get("crush", 0), "radius": kind["radius"], "height": kind["height"], "gold": kind.get("gold", 0),
            "behaviours": [list(b["raw"]) for b in kind["behaviours"]]}


def _gd_actor(m, kind):
    """The model's creature in ai.gd's keys; `rec` the record's index, -1 none."""
    recs = kind["behaviours"]
    ri = next((i for i, b in enumerate(recs) if b is m["rec"]), -1)
    return {"px": m["x"], "py": m["y"], "pz": m["z"], "ry": m["yaw"],
            "height": m["height"], "eflags": m["flags"] & 0xFFFFFFFF, "rec": ri,
            "op": m["op"], "phase": m["phase"], "prev": m["prev"]}


def score_export(per_level=8, seed=101):
    """aicheck.json's 'scores': runs of score_cases with the model's answers,
    the rand a BIOS one from a seed as the self-test's: every record's score
    (anything under -2 as -3: never chosen either way) and the flags after,
    then what actor_pick leaves -- the record's index, the opcode, the phase
    and the one before."""
    import random
    import hit
    rng = random.Random(seed)
    out = []
    for lv in range(28):
        try:
            cases = score_cases(lv, per_level, rng)
        except Exception:                                          # noqa: BLE001
            continue
        blob = entity_blob(lv)
        for ram, k, kk, dist, _rolls, patch in cases:
            kind = _patched(kind_of(lv, kk, blob), patch, blob)
            q = hit.Ram(bytearray(ram))
            a = ACTOR_TABLE + ACTOR_STRIDE * k
            player = (q.s32(PLAYER_POS), q.s32(PLAYER_POS + 4), q.s32(PLAYER_POS + 8))
            env = _env(q, lv)
            s = rng.randrange(1, 1 << 31)
            m = _model_actor(q, a, kind)
            before = _gd_actor(m, kind)
            rnd = bios_rand(s)
            scores = []
            for rec in kind["behaviours"]:
                v = score(m, rec, dist, player, rnd, env)
                scores.append(max(v, -3))
            flags = m["flags"] & 0xFFFFFFFF
            m = _model_actor(q, a, kind)
            pick(m, kind, dist, player, bios_rand(s), env)
            out.append({"lv": lv, "kind": _gd_kind(kind), "a": before,
                        "player": list(player), "dist": dist, "seed": s,
                        "swing": env["swing"], "paralysis": env["paralysis"],
                        "scores": scores, "flags": flags,
                        "pick": [_gd_actor(m, kind)[f] for f in ("rec", "op", "phase", "prev")]
                        + [m["flags"] & 0xFFFFFFFF]})
    return out


# the model's keys against ai.gd's, for the fields arm_check compares
GD_KEYS = {"x": "px", "y": "py", "z": "pz", "yaw": "ry", "flags": "eflags"}


def arm_export(per_level=5, frames=24, seed=127):
    """aicheck.json's 'arms': runs of arm_cases through the model alone, the
    world stood in for as arm_check stands it in -- the steps answering a
    script, the vertical move doing nothing -- with what each frame leaves:
    every field arm_check compares (masked to its size), the record's index,
    the steps asked (flags and velocity), the vertical moves, the sounds
    and notes, the volley's entries, whether a blow struck and the creature
    went, and the rolls drawn."""
    import random
    import hit
    global move_horizontal, move_vertical, fly_query
    rng = random.Random(seed)
    out = []
    keep = (move_horizontal, move_vertical, fly_query)
    # every other case each opcode the model has in turn, so that each is in
    # the file; between them the kind's own or one at random, as arm_check
    cycle, j = [x for op in sorted(MODELLED - {2, 3, 0x19}) for x in (op, None)], 0
    try:
        for lv in range(28):
            n = per_level * (5 if lv in LEVEL_25_27 else 1)
            try:
                # more on 25 and 27, whose entry 17 runs opcode 0x85
                cases = arm_cases(lv, n, rng,
                                  force=[cycle[(j + i) % len(cycle)] for i in range(n)])
                j += n
            except Exception:                                      # noqa: BLE001
                continue
            blob = entity_blob(lv)
            for ram, k, kk, patch in cases:
                kind = _patched(kind_of(lv, kk, blob), patch, blob)
                q = hit.Ram(bytearray(ram))
                a = ACTOR_TABLE + ACTOR_STRIDE * k
                m = _arm_actor(q, a, kind)
                rolls = [rng.randrange(0x8000) for _ in range(16 * frames)]
                answers = [rng.choice(STEP_ANSWERS) for _ in range(7)]
                mlog = {"mh": [], "mv": 0, "rolls": 0}

                def mrand(rolls=rolls, mlog=mlog):
                    mlog["rolls"] += 1
                    return rolls[mlog["rolls"] - 1]

                def mh(a_, lvl, flags, others=(), player=None, mlog=mlog, answers=answers):
                    mlog["mh"].append([flags, _s16(a_["vx"]), _s16(a_["vz"])])
                    return answers[(len(mlog["mh"]) - 1) % len(answers)]

                def mv(a_, lvl, kind_, others=(), player=None, mlog=mlog):
                    mlog["mv"] += 1
                fly = [rng.choice(FLY_ANSWERS) for _ in range(5)]
                floors = [rng.choice((0, -0x400, rng.randrange(-0x3000, 0))) for _ in range(2)]
                vertices = _vertex_script(rng, ram, a)
                mlog["cq"], mlog["cac"], mlog["vtx"] = [], [], []

                def mvtx(a_, v, mlog=mlog, vertices=vertices):
                    mlog["vtx"].append([v, a_["clock"] & 0xFFFF])
                    return vertices[(len(mlog["vtx"]) - 1) % len(vertices)]

                def mq(a_, lvl, x, y, z, others=(), player=None, mlog=mlog, fly=fly):
                    mlog["cq"].append([x, y, z])
                    return fly[(len(mlog["cq"]) - 1) % len(fly)]

                def mcell(layer, x, z, r, h, mlog=mlog, floors=floors):
                    mlog["cac"].append([layer, x, z])
                    return floors[(len(mlog["cac"]) - 1) % len(floors)]
                move_horizontal, move_vertical, fly_query = mh, mv, mq
                gd = {GD_KEYS.get(key, key): m[key] for key, _o, _n, _s in ARM_FIELDS}
                gd.update(rec=kind["behaviours"].index(m["rec"]), flee=m["flee"],
                          cut=m["cut"], scale3=m["scale3"], yaw=m["obj"], cat=m["cat"],
                          b6=m["b6"], st=m["st"], layer=m["layer"], cz=m["cz"], cx=m["cx"],
                          fz=m["fz"], fx=m["fx"], h=m["h"])
                env0 = _arm_env(q, lv, k, m)
                o = env0["objects"][m["obj"]]
                case = {"lv": lv, "kind": dict(_gd_kind(kind), model_byte=kind["model_byte"],
                                               scale=kind["scale"]),
                        "a": gd, "player": [q.s32(PLAYER_POS), q.s32(PLAYER_POS + 4),
                                            q.s32(PLAYER_POS + 8)],
                        "swing": env0["swing"], "paralysis": env0["paralysis"],
                        "view_yaw": env0["view_yaw"], "count": env0["count"], "index": k,
                        "leader_turn": env0["leader_turn"],
                        "object": [o["state"], o["lift"] & 0xFFFF, o["yaw"]],
                        "rolls": rolls, "answers": answers, "fly": fly, "floors": floors,
                        "vertices": [list(v) for v in vertices],
                        "frames": []}
                count = env0["count"]
                for _f in range(frames):
                    if m["op"] not in MODELLED or m["rec"] is None:
                        break
                    count = (count + 1) & 0xFFFFFFFF
                    env = dict(env0, count=count, cell_floor=mcell, vertex=mvtx)
                    nvtx = len(mlog["vtx"])
                    mlog["mh"], mlog["mv"] = [], 0
                    ncq, ncac = len(mlog["cq"]), len(mlog["cac"])
                    for key in ("heard", "fired", "drop", "retire", "vanish", "cued", "hits"):
                        m.pop(key, None)
                    b = tick(m, kind, None, tuple(case["player"]), [m], mrand, env)
                    dead = bool(m.pop("retire", False) or m.pop("vanish", False))
                    case["frames"].append({
                        "fields": [m.get(key, 0) & ((1 << (8 * n)) - 1)
                                   for key, _o, n, _s in ARM_FIELDS],
                        "rec": kind["behaviours"].index(m["rec"]) if m["rec"] else -1,
                        "steps": mlog["mh"], "mv": mlog["mv"],
                        "heard": [[int(h[0]), int(h[1])] for h in m.get("heard", [])],
                        "fired": len(m.get("fired", []) or []),
                        "blow": [list(t) for t in (b or [])],
                        "cued": [list(c) for c in m.get("cued", [])],
                        "hits": [[x & 0xFFFFFFFF for x in h] for h in m.get("hits", [])],
                        "dead": dead, "rolls": mlog["rolls"],
                        "asked": mlog["cq"][ncq:] + mlog["cac"][ncac:],
                        "vtx": mlog["vtx"][nvtx:]})
                    if dead:
                        break
                case["rolls"] = rolls[:mlog["rolls"] + 4]
                out.append(case)
    finally:
        move_horizontal, move_vertical, fly_query = keep
    return out


def _lob_cases(n=200):
    """lob_check's throws as the game's own sub_8004e27c answered them, for
    the self-test: [flag, x, y, z, tx, ty, tz, g, v, the answer, then +0xd,
    +0x52, +0x3c, +0x68, +0x6a and +0x6c after, then the same before]."""
    import io
    lob_check(io.StringIO(), n=n)
    return lob_check.cases


def export_cases(out_dir):
    """aicheck.json for godot/selftest.gd: actor_behaviour and actor_pick over
    every level's kinds (score_export), actor_tick's arms (arm_export) and
    the game's own throws (_lob_cases)."""
    import json
    doc = {"_note": "tools/ai.py score_export and arm_export: the model's "
                    "actor_behaviour, actor_pick and actor_tick, which the game's own "
                    "holds (score_check, arm_check)",
           "fields": [GD_KEYS.get(key, key) for key, _o, _n, _s in ARM_FIELDS],
           "sizes": [n for _k, _o, n, _s in ARM_FIELDS],
           "scores": score_export(), "arms": arm_export(), "tails": tail_export(),
           "verticals": vertical_export(), "lobs": _lob_cases()}
    path = os.path.join(out_dir, "aicheck.json")
    with open(path, "w") as f:
        json.dump(doc, f, separators=(",", ":"))
    return path


HOLD = 0x800            # +0x28: bortecth's hold (actor_attack_player's code bit 0x10000)
CURRENT, CURRENT_DEF = 0x8018FAB4, 0x8018FAB0
ACTOR_TICK = 0x800500A8


HOLD_CASES = ((2, 2, 0x900), (2, 2, 0xFF0), (2, 1, 0x300), (3, 0, 0x500), (3, 0, 0x300),
              (3, 0, 0xFF0))
"""A flinch or a death put in at (op, sub, clock): held past the first half
and not, held under 0x400 and past it."""


def holds(lv, seed=0x800):
    """hold_check's cases on the level's snapshots, in ai.gd's form, with what
    the model leaves -- the clock, sub, opcode, phase and step, and held and
    dying past 0x400 the velocity and place -- for godot/selftest.gd."""
    import hit
    import memcard
    import movement
    lvl = movement.level(lv)
    blob = entity_blob(lv)
    kinds_at = {kd["kind"]: kind_of(lv, kd["kind"], blob) for kd in kinds(lv, blob)}
    out = []
    for path in memcard._snapshots():
        base = open(path, "rb").read()
        if base[0x18FAD9] != lv or \
                struct.unpack_from("<I", base, (ENTITY_TABLE & 0x1FFFFF) + LISTS)[0] == 0:
            continue
        r = hit.Ram(bytearray(base))
        player = struct.unpack_from("<3i", base, 0x1B25F0)
        for k in range(ACTORS):
            a = ACTOR_TABLE + ACTOR_STRIDE * k
            if r.u8(a + 9) != 1 or r.u8(a) == 3 or r.u32(a + 0x28) & 0x10:
                continue
            kind = kinds_at.get(r.u8(a + 2))
            if kind is None:
                continue
            for op, sub, clk in HOLD_CASES:
                rec = r.with_op(hit.ENTITY + 120 * r.u8(a + 2), op)
                ri = [i for i, b in enumerate(kind["behaviours"]) if b["addr"] == rec]
                if not rec or not ri:
                    continue
                for hold in (0, HOLD):
                    m = _from_ram(r, a, kind["behaviours"][ri[0]], op, sub, clk, hold)
                    before = dict(m)
                    tick(m, kind, lvl, player, [m], bios_rand(seed))
                    want = _hold_result(m, op, clk, hold)
                    g = {"px": before["x"], "py": before["y"], "pz": before["z"],
                         "ry": before["yaw"], "turn": before["turn"], "vx": before["vx"],
                         "vy": before["vy"], "vz": before["vz"], "vst": before["vst"],
                         "rec": ri[0], "op": op, "phase": 0xF0, "prev": before["prev"],
                         "anim": before["anim"], "clock": clk, "step": before["step"],
                         "aim": before["aim"], "sub": sub, "n72": before["n72"], "flee": 0,
                         "cut": 0, "radius": before["radius"], "height": before["height"],
                         "eflags": before["flags"], "st": 1}
                    out.append({"a": g, "kind": r.u8(a + 2), "player": list(player),
                                "seed": seed, "want": want})
    return out


def _from_ram(q, a, brec, op, sub, clk, hold):
    """A creature in RAM as this model's dictionary, put into op/sub/clock."""
    return {"x": q.s32(a + 0x2C), "y": q.s32(a + 0x30), "z": q.s32(a + 0x34),
            "yaw": q.s16(a + 0x42), "turn": q.s16(a + 0x58), "vx": q.s16(a + 0x50),
            "vy": q.s16(a + 0x52), "vz": q.s16(a + 0x54), "vst": q.u8(a + 0xD),
            "rec": brec, "op": op, "phase": 0xF0, "prev": q.u8(a + 0x10),
            "anim": q.u8(a + 0xC), "clock": clk, "step": q.u16(a + 0x66),
            "aim": q.s16(a + 0x64), "sub": sub, "n72": q.s16(a + 0x72),
            "flee": 0, "cut": 0, "radius": q.u16(a + 0x1C),
            "height": q.u16(a + 0x1E), "flags": (q.u32(a + 0x28) & ~HOLD) | hold, "st": 1}


def _hold_result(m, op, clk, hold):
    out = [m["clock"], s16(m["sub"]), m["op"] & 0xFF, m["phase"] & 0xFF, m["step"]]
    if hold and op == 3 and clk >= 0x400:
        out += [m["vx"], m["vz"], m["x"], m["z"]]
    return out


def hold_check(out=sys.stdout, seed=0x800):
    """The hold (+0x28 bit 0x800) against the game's own actor_tick, run by
    tools/mipsrun.py on every snapshot's awake creatures put into a flinch
    (op 2) or dying (op 3) at a sub and clock, held and not: one frame each,
    the same rand on both sides. Compared: the clock, sub, opcode, phase and
    the clock's step (+0x66); held and dying past 0x400, the velocity and the
    place too, which the brake it skips would have moved."""
    import effects
    import hit
    import levelstate
    import memcard
    import movement
    cases = ok = held = 0
    first = None
    lvls, kinds_at = {}, {}
    for path in memcard._snapshots():
        base = bytearray(open(path, "rb").read())
        lv = base[0x18FAD9]
        if struct.unpack_from("<I", base, (ENTITY_TABLE & 0x1FFFFF) + LISTS)[0] == 0:
            continue
        if lv not in lvls:
            try:
                lvls[lv] = movement.level(lv)
            except Exception:
                continue
            blob = entity_blob(lv)
            kinds_at[lv] = {kd["kind"]: kind_of(lv, kd["kind"], blob) for kd in kinds(lv, blob)}
        r = hit.Ram(base)
        player = struct.unpack_from("<3i", base, 0x1B25F0)
        for k in range(ACTORS):
            a = ACTOR_TABLE + ACTOR_STRIDE * k
            if r.u8(a + 9) != 1 or r.u8(a) == 3 or r.u32(a + 0x28) & 0x10:
                continue
            kind = kinds_at[lv].get(r.u8(a + 2))
            if kind is None:
                continue
            kaddr = hit.ENTITY + 120 * r.u8(a + 2)
            for op, sub, clk in HOLD_CASES:
                rec = r.with_op(kaddr, op)
                brec = [b for b in kind["behaviours"] if b["addr"] == rec]
                if not rec or not brec:
                    continue
                for hold in (0, HOLD):
                    ram = bytearray(base)
                    q = hit.Ram(ram)
                    q.w32(a + 0x60, rec)
                    q.w8(a + 0xE, op)
                    q.w8(a + 0xF, 0xF0)
                    q.w16(a + 0x70, sub)
                    q.w16(a + 0x18, clk)
                    q.w32(a + 0x28, (q.u32(a + 0x28) & ~HOLD) | hold)
                    q.w32(CURRENT, a)
                    q.w32(CURRENT_DEF, kaddr)
                    cpu = effects._game(bytes(ram))
                    lcg = levelstate.Lcg(seed)
                    cpu.hooks[effects.RAND] = lambda c, lcg=lcg: lcg()
                    cpu.hooks[effects.SOUND_AT] = lambda c: 0
                    effects._call(cpu, ACTOR_TICK, [])
                    g = hit.Ram(cpu.ram)
                    m = _from_ram(q, a, brec[0], op, sub, clk, hold)
                    tick(m, kind, lvls[lv], player, [m], levelstate.Lcg(seed))
                    got = [g.u16(a + 0x18), g.s16(a + 0x70), g.u8(a + 0xE), g.u8(a + 0xF),
                           g.u16(a + 0x66)]
                    want = _hold_result(m, op, clk, hold)
                    if hold and op == 3 and clk >= 0x400:
                        held += 1
                        got += [g.s16(a + 0x50), g.s16(a + 0x54), g.s32(a + 0x2C), g.s32(a + 0x34)]
                    elif hold and op == 2 and sub >= 2:
                        held += 1
                    cases += 1
                    if got == want:
                        ok += 1
                    elif first is None:
                        first = (f"  {os.path.basename(path)} slot {k} op {op} sub {sub} clock "
                                 f"{clk:#x}{' held' if hold else ''}: game {got}, model {want}")
    if first:
        print(first, file=out)
    print(f"  the hold (+0x28 bit 0x800), the game's own actor_tick on every snapshot's awake "
          f"creatures: {ok} of {cases} frames of a flinch or a death as the model steps them, "
          f"{held} of them held", file=out)
    return ok == cases and cases > 0


BEHAVIOUR, PICK = 0x8004B984, 0x8004BF1C
RAND = 0x800796C0
PLAYER_POS = 0x801B25F0


def level_machine(lv, snap="a1"):
    """tools/mipsrun.py's machine with level `lv` put in a snapshot, and its
    kinds and behaviours where level_load and entity_table_init leave them."""
    import mipsrun
    cpu = mipsrun.level_cpu(lv, snap)
    blob = entity_blob(lv)
    o = ENTITY_TABLE & 0x1FFFFF
    cpu.ram[o:o + len(blob)] = blob
    return cpu


def _thresholds(kind):
    """The distances the kind's records test against, and each one off by one."""
    out = {0, 0x7FFF}
    for b in kind["behaviours"]:
        for off in (0xC, 0xE, 0x10, 0x12, 0x14, 0x16, 0x1A):
            v = u16f(b["raw"], off)
            out.update((v - 1, v, v + 1))
        out.add((b["raw"][0xE] << 6) if len(b["raw"]) > 0xE else 0)
    return sorted(x for x in out if 0 <= x < 0x10000)


def score_cases(lv, n, rng, snap="a1"):
    """`n` creatures of level `lv` put about a player at random: their kind,
    place, yaw, height, flags, running record, opcode and phase, the player's
    swing and paralysis, a distance at one of the kind's thresholds or
    anywhere, and the rolls. [(ram, slot, kind, dist, rolls)]."""
    cpu = level_machine(lv, snap)
    blob = entity_blob(lv)
    kd = [k for k in kinds(lv, blob) if k["behaviours"]]
    out = []
    if not kd:
        return out
    ram0 = bytes(cpu.ram)
    for _ in range(n):
        ram = bytearray(ram0)
        q = __import__("hit").Ram(ram)
        k = rng.randrange(ACTORS - 1)
        a = ACTOR_TABLE + ACTOR_STRIDE * k
        kind = rng.choice(kd)
        recs = kind["behaviours"]
        q.w8(a + 2, kind["kind"])
        px, py, pz = (rng.randrange(-0x40000, 0x40000) for _ in range(3))
        q.w32(PLAYER_POS, px & 0xFFFFFFFF)
        q.w32(PLAYER_POS + 4, py & 0xFFFFFFFF)
        q.w32(PLAYER_POS + 8, pz & 0xFFFFFFFF)
        reach = rng.choice((0x100, 0x1000, 0x4000, 0x10000))
        q.w32(a + 0x2C, (px + rng.randrange(-reach, reach)) & 0xFFFFFFFF)
        q.w32(a + 0x30, (py + rng.choice((0, rng.randrange(-0x900, 0x900),
                                              rng.randrange(-0x4000, 0x4000)))) & 0xFFFFFFFF)
        q.w32(a + 0x34, (pz + rng.randrange(-reach, reach)) & 0xFFFFFFFF)
        q.w16(a + 0x42, rng.randrange(0x10000))
        q.w16(a + 0x1E, rng.choice((0x400, 0x834, rng.randrange(0x1000))))
        q.w32(a + 0x28, rng.choice((0, 0, 0x100, rng.randrange(1 << 32))))
        run = rng.choice(recs + [None])
        q.w32(a + 0x60, run["addr"] if run else 0)
        q.w8(a + 0xE, run["op"] if run and rng.random() < 0.7 else
             rng.choice((0, 4, 0x12, 0x17, 0x18, 0x19, 0x84, rng.randrange(0x100))))
        q.w8(a + 0xF, rng.choice((0, 0xF0, 0xFF, 0xFF, 0xFF, rng.randrange(0x100))))
        q.w16(SWING_CLOCK, rng.choice((0xFFFF, 0xFFFF, 0, 3, rng.randrange(0x10000))))
        q.w16(PARALYSIS, rng.choice((0, 0, 0, 7, rng.randrange(0x10000))))
        q.w32(CURRENT, a)
        q.w32(CURRENT_DEF, ENTITY_TABLE + ENTITY * kind["kind"])
        dist = rng.choice(_thresholds(kind_of(lv, kind["kind"], blob)) + [rng.randrange(0x8000)])
        rolls = [rng.randrange(0x8000) for _ in range(4 * len(recs) + 4)]
        # the arms no record on the disc reaches, by a record's opcode put in
        patch = {}
        if rng.random() < 0.4:
            i = rng.randrange(len(recs))
            patch[i] = rng.choice(UNUSED_SCORE_OPS)
            q.w8(recs[i]["addr"], patch[i])
        out.append((bytes(ram), k, kind["kind"], dist, rolls, patch))
    return out


# opcodes actor_behaviour has an arm for that no record of the 28 levels holds
UNUSED_SCORE_OPS = (7, 8, 9, 0xA, 0xB, 0xE, 0x10, 0x12, 0x14, 0x16, 0x17, 0x1B, 0x1C,
                    0x20, 0x7F, 0x80, 0x83, 0x84, 0xC0, 0xFF)


def _patched(kind, patch, blob):
    """The kind with the opcodes score_cases put into its records -- each such
    record's bytes taken on past its end, as the game reads them, since the
    arm of an opcode it was not written for reads further."""
    if not patch:
        return kind
    kind = dict(kind)
    # every patch into one copy of the area first, as RAM has them: a record
    # read on past its end reads the next one's bytes as patched
    mem = bytearray(blob)
    for i, v in patch.items():
        op, put = v if isinstance(v, tuple) else (v, {})
        o = kind["behaviours"][i]["addr"] - ENTITY_TABLE
        mem[o] = op
        for at, x in put.items():
            mem[o + at] = x

    def long(b, i):
        o = b["addr"] - ENTITY_TABLE
        n = 0x100 if i in patch else len(b["raw"])
        return dict(b, op=mem[o], raw=bytes(mem[o:o + n]))
    kind["behaviours"] = [long(b, i) for i, b in enumerate(kind["behaviours"])]
    return kind


def _model_actor(q, a, kind):
    """The creature at `a` in RAM as the model's dictionary, for choosing."""
    run = q.u32(a + 0x60)
    rec = next((b for b in kind["behaviours"] if b["addr"] == run), None)
    if run and rec is None:
        rec = {"addr": run, "op": q.u8(run), "raw": bytes(q.m[run & 0x1FFFFF:][:0x40])}
    return {"x": q.s32(a + 0x2C), "y": q.s32(a + 0x30), "z": q.s32(a + 0x34),
            "yaw": q.s16(a + 0x42), "height": q.u16(a + 0x1E), "flags": q.u32(a + 0x28),
            "rec": rec, "op": q.u8(a + 0xE), "phase": q.u8(a + 0xF), "prev": q.u8(a + 0x10)}


def _env(q, lv):
    return {"swing": q.u16(SWING_CLOCK), "paralysis": q.u16(PARALYSIS), "lv": lv}


def score_check(out=sys.stdout, per_level=60, seed=97, verbose=False):
    """The model's actor_behaviour and actor_pick against the game's own, run
    by tools/mipsrun.py on every level's kinds (tools/ai.py score_cases):
    every record of the creature's kind scored at the distance, then
    actor_pick over all of them. Compared: each score, the rolls drawn and
    the creature's flags after (0x19's arm may lift 0x100); then what
    actor_pick leaves -- the running record, its opcode, the phase and the
    one before -- and all of RAM but the stack, the rolls drawn."""
    import random
    import hit
    import levelin
    rng = random.Random(seed)
    scores = sc_ok = picks = pk_ok = 0
    seen = {}
    told = 0
    for lv in range(28):
        try:
            cases = score_cases(lv, per_level, rng)
        except Exception as e:                                     # noqa: BLE001
            print(f"  level {lv}: no machine ({e})", file=out)
            continue
        blob = entity_blob(lv)
        for ram, k, kk, dist, rolls, patch in cases:
            kind = _patched(kind_of(lv, kk, blob), patch, blob)
            a = ACTOR_TABLE + ACTOR_STRIDE * k
            # every record, one call each, on one machine
            cpu = __import__("effects")._game(ram)
            drawn = [0]

            def rand_g(c, rolls=rolls, drawn=drawn):
                drawn[0] += 1
                return rolls[drawn[0] - 1]
            cpu.hooks[RAND] = rand_g
            q = hit.Ram(bytearray(ram))
            m = _model_actor(q, a, kind)
            mdrawn = [0]

            def rand_m(rolls=rolls, mdrawn=mdrawn):
                mdrawn[0] += 1
                return rolls[mdrawn[0] - 1]
            player = (q.s32(PLAYER_POS), q.s32(PLAYER_POS + 4), q.s32(PLAYER_POS + 8))
            env = _env(q, lv)
            for rec in kind["behaviours"]:
                cpu.r[16] = rec["addr"]           # actor_pick's $s0, the record
                g = __import__("mipsrun").s32(cpu.call(BEHAVIOUR, rec["addr"], dist))
                v = score(m, rec, dist, player, rand_m, env)
                gf = hit.Ram(cpu.ram).u32(a + 0x28)
                scores += 1
                if (g, drawn[0], gf) == (v, mdrawn[0], m["flags"] & 0xFFFFFFFF):
                    sc_ok += 1
                    seen[rec["op"]] = seen.get(rec["op"], 0) + 1
                elif told < (20 if verbose else 1):
                    told += 1
                    print(f"  level {lv} slot {k} kind {kk} op {rec['op']:#x} dist {dist:#x}: "
                          f"game {g} rolls {drawn[0]} flags {gf:#x}, model {v} rolls "
                          f"{mdrawn[0]} flags {m['flags'] & 0xFFFFFFFF:#x}", file=out)
            # actor_pick, whole, on a fresh machine
            cpu = __import__("effects")._game(ram)
            drawn[0] = 0
            cpu.hooks[RAND] = rand_g
            cpu.call(PICK, dist)
            m = _model_actor(q, a, kind)
            mdrawn[0] = 0
            pick(m, kind, dist, player, rand_m, env)
            mine = bytearray(ram)
            r2 = hit.Ram(mine)
            r2.w32(a + 0x28, m["flags"] & 0xFFFFFFFF)
            if m["rec"] is not (_model_actor(q, a, kind)["rec"]) or m["phase"] != q.u8(a + 0xF):
                r2.w8(a + 0x10, m["prev"])
                r2.w32(a + 0x60, m["rec"]["addr"] if m["rec"] else 0)
                r2.w8(a + 0xE, m["op"])
                r2.w8(a + 0xF, m["phase"])
            picks += 1
            why = None
            if drawn[0] != mdrawn[0]:
                why = f"rolls game {drawn[0]}, model {mdrawn[0]}"
            else:
                for lo, hi in ((0, levelin.STACK_LO), (levelin.STACK_HI, len(mine))):
                    if mine[lo:hi] != cpu.ram[lo:hi]:
                        i = next(i for i in range(lo, hi) if mine[i] != cpu.ram[i])
                        why = (f"{0x80000000 | i:#x}: model {mine[i]:#x}, game {cpu.ram[i]:#x} "
                               f"({levelin._where(0x80000000 | i)})")
                        break
            if why is None:
                pk_ok += 1
            elif told < (20 if verbose else 1):
                told += 1
                print(f"  level {lv} slot {k} kind {kk} actor_pick dist {dist:#x}: {why}",
                      file=out)
    print(f"  actor_behaviour, against the game's own on every level's kinds: {sc_ok} of "
          f"{scores} scores, the rolls and the flags; opcodes "
          + ", ".join(f"{op:#x} {n}" for op, n in sorted(seen.items())), file=out)
    print(f"  actor_pick, against the game's own: {pk_ok} of {picks} runs, the rolls and all "
          f"of RAM but the stack", file=out)
    return sc_ok == scores and pk_ok == picks and scores > 0


# --- actor_tick's arms against the game's own --------------------------------

MOVE_H, MOVE_V = 0x8004DBC8, 0x8004E330
BLOW, ANIM_FX = 0x8004D254, 0x8004F414
CUE_AT, CUE_FAR = 0x80015654, 0x80015688
RETIRE, HOME = 0x8004B770, 0x8004B560
SPAWN_GOLD, SPAWN_THING = 0x80046294, 0x800460BC
GRID_MARK = 0x80033C4C
LAYERS = 0x8018FAAC
COLLIDE_QUERY, COLLIDE_AT_CELL = 0x80033F38, 0x80033B8C
FLY_ANSWERS = (0,) * 6 + (1, 0x10, 0x80, 0x84)
VIEW_YAW = 0x801B260A
TICK_COUNT, ACTOR_INDEX = 0x8018FACC, 0x8018FAC0
OBJECT_TABLE, OBJECT_STRIDE = 0x80191A5C, 0x44
# what the stand-in for actor_move_horizontal answers, in turn: mostly clear
STEP_ANSWERS = (0,) * 10 + (1, 0x10, 0x100, 0x80, 0x101, 0x110)

# the creature's fields the arms read and write: (key, offset, size, signed)
ARM_FIELDS = (("x", 0x2C, 4, 1), ("y", 0x30, 4, 1), ("z", 0x34, 4, 1),
              ("yaw", 0x42, 2, 1), ("vx", 0x50, 2, 1), ("vy", 0x52, 2, 1),
              ("vz", 0x54, 2, 1), ("turn", 0x58, 2, 1), ("vst", 0xD, 1, 0),
              ("op", 0xE, 1, 0), ("phase", 0xF, 1, 0), ("prev", 0x10, 1, 0),
              ("anim", 0xC, 1, 0), ("clock", 0x18, 2, 0), ("step", 0x66, 2, 0),
              ("aim", 0x64, 2, 1), ("sub", 0x70, 2, 1), ("n72", 0x72, 2, 1),
              ("radius", 0x1C, 2, 0), ("height", 0x1E, 2, 0), ("flags", 0x28, 4, 0),
              ("c80", 0x80, 2, 0), ("b13", 0x13, 1, 0), ("b14", 0x14, 1, 0),
              ("fade", 0x16, 2, 0), ("b84", 0x84, 1, 0), ("c74", 0x74, 2, 0),
              ("pitch", 0x40, 2, 1), ("c76", 0x76, 2, 0), ("c78", 0x78, 2, 0),
              ("arc_y", 0x3C, 4, 1), ("arc_h", 0x68, 2, 1), ("arc_v", 0x6A, 2, 1),
              ("arc_g", 0x6C, 2, 1))


def _rd(q, a, size, signed):
    v = {1: q.u8, 2: q.u16, 4: q.u32}[size](a)
    if signed and v >= 1 << (8 * size - 1):
        v -= 1 << (8 * size)
    return v


def _arm_actor(q, a, kind):
    """The creature at `a` in RAM as the model's dictionary, every field."""
    m = {k: _rd(q, a + o, n, sg) for k, o, n, sg in ARM_FIELDS}
    run = q.u32(a + 0x60)
    m["rec"] = next((b for b in kind["behaviours"] if b["addr"] == run), None)
    m["flee"], m["cut"] = q.u8(a + 0x70), q.u8(a + 0x71)
    m["scale3"] = [q.u16(a + 0x48), q.u16(a + 0x4A), q.u16(a + 0x4C)]
    m["obj"], m["cat"], m["b6"], m["st"] = q.u16(a + 0x20), q.u8(a), q.u8(a + 0xB), q.u8(a + 9)
    # the placement's home, which a flier's cruising height is taken at
    m["layer"], m["cz"], m["cx"] = q.u8(a + 6), q.u8(a + 7), q.u8(a + 8)
    m["fz"], m["fx"], m["h"] = q.s16(a + 0x22), q.s16(a + 0x24), q.u16(a + 0x26)
    return m


def _arm_env(q, lv, k, m):
    o = OBJECT_TABLE + OBJECT_STRIDE * (m["obj"] % 396)
    return {"swing": q.u16(SWING_CLOCK), "paralysis": q.u16(PARALYSIS), "lv": lv,
            "leader_turn": q.s16((q.u32(ACTOR_LEADER) + 0x58) & 0xFFFFFFFF),
            "view_yaw": q.u16(VIEW_YAW), "count": q.u32(TICK_COUNT), "index": k,
            "objects": {m["obj"]: {"state": q.u16(o + 8), "lift": q.s16(o + 0x24),
                                   "yaw": q.u16(o + 0x26)}}}


def _strew_record(rng, q, addr, op, room=0x100):
    """The bytes of a record changed to `op` that its arm needs sane to go
    far, put into RAM at `addr` seven times in ten: opcode 9's distance
    +0xe, throw speed +0x10, crouching rate +0x16 and fall +0x17 -- another
    opcode's bytes there seldom let it leap -- and 0x84's reach and top;
    only within `room`, where the level's next record begins, which another
    kind may run. {offset: byte}."""
    put = {}
    if op == 0x1B and rng.random() < 0.3:               # no walk home
        put = {0xE: 0, 0xF: 0}
    if op == 0x84 and rng.random() < 0.7:               # its reach and top
        put = {0xE: rng.choice((0x80, 0xFF)), 0xF: rng.randrange(0x100)}
    if op == 9 and rng.random() < 0.7:
        d = rng.choice((0x800, 0x2000, rng.randrange(0x10000)))
        v = rng.choice((0x200, 0x300, rng.randrange(0x80, 0x800), rng.randrange(0x10, 0x80)))
        put = {0xE: d & 0xFF, 0xF: d >> 8, 0x10: v & 0xFF, 0x11: v >> 8,
               0x16: rng.choice((0x40, 0xFF, rng.randrange(1, 0x100))),
               0x17: rng.choice((4, 8, rng.randrange(1, 0x20)))}
    put = {o: b for o, b in put.items() if o < room}
    for o, b in put.items():
        q.w8(addr + o, b)
    return put


def arm_cases(lv, n, rng, snap="a1", force=()):
    """`n` creatures of level `lv` put into one of the behaviours the model has
    -- their kind's, or a record's opcode changed to one, so every arm runs on
    every level; with `force`, the n-th case's record changed to force[n %
    len] unless that is None -- at a random phase, sub, clock, counter and
    tint, with the
    flags of their kind and some at random (never 0x10, a part following its
    leader), the object +0x20 names open or not, about a player who swings or
    not. [(ram, slot, kind, patch)]."""
    import hit
    cpu = level_machine(lv, snap)
    blob = entity_blob(lv)
    kd = [k for k in kinds(lv, blob) if k["behaviours"]]
    out = []
    if not kd:
        return out
    ram0 = bytes(cpu.ram)
    # the opcodes put into records: not 0x19, whose list read off another
    # opcode's bytes can loop for ever (0x8000 back to the start, nothing fired)
    ops = sorted(MODELLED - {2, 3, 0x19})
    starts = sorted({p for k_ in kinds(lv, blob) for p in k_["ptrs"]})

    def room(addr):
        return next((b - addr for b in starts if b > addr), 0x100)
    for t in range(n):
        ram = bytearray(ram0)
        q = hit.Ram(ram)
        k = rng.randrange(ACTORS - 1)
        a = ACTOR_TABLE + ACTOR_STRIDE * k
        kind = rng.choice(kd)
        kf = kind_of(lv, kind["kind"], blob)
        recs = kind["behaviours"]
        patch = {}
        own = [i for i, b in enumerate(recs) if b["op"] in MODELLED]
        if force and force[t % len(force)] is not None:
            i = rng.randrange(len(recs))
            patch[i] = force[t % len(force)]
            q.w8(recs[i]["addr"], patch[i])
            put = _strew_record(rng, q, recs[i]["addr"], patch[i], room(recs[i]["addr"]))
            if put:
                patch[i] = (patch[i], put)
        elif own and rng.random() < 0.6:
            i = rng.choice(own)
        else:
            i = rng.randrange(len(recs))
            patch[i] = rng.choice(ops)
            q.w8(recs[i]["addr"], patch[i])
            put = _strew_record(rng, q, recs[i]["addr"], patch[i], room(recs[i]["addr"]))
            if put:
                patch[i] = (patch[i], put)
        rec = recs[i]
        px, py, pz = (rng.randrange(-0x40000, 0x40000) for _ in range(3))
        q.w32(PLAYER_POS, px & 0xFFFFFFFF)
        q.w32(PLAYER_POS + 4, py & 0xFFFFFFFF)
        q.w32(PLAYER_POS + 8, pz & 0xFFFFFFFF)
        reach = rng.choice((0x400, 0x1000, 0x4000, 0x10000))
        q.w8(a, rng.choice((0, 0, 1, 2, 4, 5)))
        q.w8(a + 2, kind["kind"])
        q.w8(a + 9, 1)
        q.w8(a + 1, kf["model_byte"])
        q.w32(a + 0x2C, (px + rng.randrange(-reach, reach)) & 0xFFFFFFFF)
        q.w32(a + 0x30, (py + rng.randrange(-0x800, 0x800)) & 0xFFFFFFFF)
        q.w32(a + 0x34, (pz + rng.randrange(-reach, reach)) & 0xFFFFFFFF)
        q.w16(a + 0x42, rng.randrange(0x10000))
        for o in (0x50, 0x54):
            q.w16(a + o, rng.choice((0, rng.randrange(-0x40, 0x40))) & 0xFFFF)
        q.w16(a + 0x52, rng.choice((0, 0, -0x64, 0x20)) & 0xFFFF)
        q.w16(a + 0x58, rng.choice((0, rng.randrange(-0x60, 0x60))) & 0xFFFF)
        q.w8(a + 0xD, rng.choice((0, 0, 0, 0x10, 0x20)))
        flags = struct.unpack_from("<I", blob, kind["kind"] * ENTITY + 0x34)[0]
        for bit in (0x4, 0x80, 0x100, 0x10000, 0x200000, 0x800000, 0x1000000, HOLD):
            if rng.random() < 0.15:
                flags ^= bit
        q.w32(a + 0x28, flags & ~0x10)
        q.w32(a + 0x60, rec["addr"])
        op_now = patch[i][0] if isinstance(patch.get(i), tuple) else patch.get(i, rec["op"])
        q.w8(a + 0xE, op_now)
        q.w8(a + 0xF, rng.choice((0, 0, 0xF0)))
        q.w8(a + 0x10, rng.choice((0, 4, 5, 0x18, 0x19)))
        q.w8(a + 0xC, rng.choice((0, rec["raw"][1], rng.randrange(0x20))))
        q.w16(a + 0x18, rng.choice((0, 0x7FF, 0xFF0, rng.randrange(0x1000))))
        q.w16(a + 0x66, rng.choice((0, 0x80, 0xA0, rng.randrange(0x200))))
        q.w16(a + 0x64, rng.randrange(0x10000))
        q.w16(a + 0x70, rng.choice((0, 2, 3, 0x10, 0x20, 1, 0x101, rng.randrange(0x40))))
        # +0x72: a count for 6 and 0x15, a volley's place in its list -- which
        # the game never leaves past the list's end, so 0 for 0x19
        q.w16(a + 0x72, 0 if rec["op"] == 0x19 else rng.choice((0, 1, 8, rng.randrange(0x40))))
        q.w16(a + 0x1C, rng.choice((kf["radius"], rng.randrange(0x800))))
        q.w16(a + 0x1E, rng.choice((kf["height"], rng.randrange(0x1000))))
        for o in (0x48, 0x4A, 0x4C):
            q.w16(a + o, kf["scale"])
        q.w16(a + 0x80, rng.choice((0, 0, 1, 2, 0x10, 0x25, 0x26)))
        q.w16(a + 0x74, rng.choice((0, 0, 1, 2, rng.randrange(0x10000))))
        q.w16(a + 0x40, rng.choice((0, rng.randrange(0x10000))))
        q.w16(a + 0x76, rng.choice((0, rng.randrange(0x10000))))
        q.w16(a + 0x78, rng.choice((0, rng.randrange(-0x4000, 0x4000) & 0xFFFF)))
        q.w8(a + 0x84, rng.randrange(4))
        q.w8(a + 0x13, rng.randrange(0x100))
        q.w8(a + 0x14, rng.choice((0x37, 0x3E, 0x32)))
        q.w16(a + 0x16, rng.choice((0x800, 0, 0x400, 0xFC0, 0x1000, rng.randrange(0x1000))))
        obj = rng.randrange(396)
        q.w16(a + 0x20, obj)
        o = OBJECT_TABLE + OBJECT_STRIDE * obj
        q.w16(o + 8, rng.choice((0, 1, 2, 3)))
        q.w16(o + 0x24, rng.choice((0, 0x100, 0xBFF, 0xC00, rng.randrange(0x10000))))
        q.w16(o + 0x26, rng.randrange(0x10000))
        q.w16(SWING_CLOCK, rng.choice((0xFFFF, 0xFFFF, 0, 5)))
        q.w16(PARALYSIS, rng.choice((0, 0, 7)))
        q.w16(VIEW_YAW, rng.randrange(0x10000))
        q.w32(TICK_COUNT, rng.randrange(0x10000))
        q.w32(ACTOR_INDEX, k)
        q.w32(CURRENT, a)
        q.w32(CURRENT_DEF, ENTITY_TABLE + ENTITY * kind["kind"])
        # actor_leader another slot, its turn (+0x58) either way or none: 0xe
        # opens a wing by it
        # +0x68, opcode 9's speed in the air and on landing; half the cases of
        # 9, 0xb and 0x1b running in one of their four stages -- 9 half of
        # those crouched at the end of the clock, about to leap; 0x1b half
        # turned near its placement's yaw (+0x20), half at home
        q.w16(a + 0x68, rng.choice((0, rng.randrange(-0x100, 0x100))) & 0xFFFF)
        if op_now in (9, 0xB, 0xE, 0x1B) and rng.random() < (0.8 if op_now == 0x1B else 0.5):
            q.w8(a + 0xF, 0xF0)
            q.w16(a + 0x70, rng.choice((0, 0, 1, 2, 3)) if op_now == 0x1B else rng.randrange(4))
            if op_now == 0xE:                           # the wing's clock on a step
                q.w16(a + 0x18, rng.choice((0x80, 0x100, 0x780, 0x800)))
            if op_now == 0x1B and q.u16(a + 0x70) == 2 and rng.random() < 0.7:
                # another of its records made its 0x15, to go into
                others_ = [x for x in range(len(recs)) if recs[x]["addr"] != recs[i]["addr"]]
                if others_:
                    j = rng.choice(others_)
                    patch[j] = 0x15
                    q.w8(recs[j]["addr"], 0x15)
            if op_now == 0x1B and q.u16(a + 0x70) == 0:
                q.w16(a + 0x72, rng.randrange(0x1000))  # the last bearing, and
                # at home: |dx| + |dz| about walk_home's bound 0x259 or within
                d = rng.choice((rng.randrange(0x1F0, 0x270), rng.randrange(0x200)))
                dx = rng.randrange(-d, d + 1)
                dz = rng.choice((1, -1)) * (d - abs(dx))
                q.w32(a + 0x2C, ((q.u8(a + 8) << 11) + q.s16(a + 0x24) - dx) & 0xFFFFFFFF)
                q.w32(a + 0x34, ((q.u8(a + 7) << 11) + q.s16(a + 0x22) - dz) & 0xFFFFFFFF)
            if op_now == 9 and rng.random() < 0.5:
                q.w16(a + 0x70, 1)
                q.w16(a + 0x18, rng.choice((0xF80, 0xFF0, 0xFFF)))
            if op_now == 0x1B and q.u16(a + 0x70) != 0:
                if rng.random() < 0.5:
                    q.w16(a + 0x42, (q.u16(a + 0x20) + rng.choice((0, rng.randrange(-0x40, 0x40))))
                          & 0xFFFF)
                if rng.random() < 0.5:
                    q.w32(a + 0x2C, ((q.u8(a + 8) << 11) + q.s16(a + 0x24)
                                     + rng.randrange(-0x200, 0x200)) & 0xFFFFFFFF)
                    q.w32(a + 0x34, ((q.u8(a + 7) << 11) + q.s16(a + 0x22)
                                     + rng.randrange(-0x200, 0x200)) & 0xFFFFFFFF)
        ld = ACTOR_TABLE + ACTOR_STRIDE * rng.choice([i for i in range(ACTORS - 1) if i != k])
        q.w32(ACTOR_LEADER, ld)
        q.w16(ld + 0x58, rng.choice((0, rng.randrange(1, 0x60), -rng.randrange(1, 0x60))) & 0xFFFF)
        out.append((bytes(ram), k, kind["kind"], patch))
    return out


def _s32w(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


VERTEX_POINT = 0x8004EDE0


def _vertex_script(rng, ram, a):
    """What actor_vertex_point answers in a case, in turn: offsets off the
    creature at `a` that put the point at the player's feet give or take a
    little, and others about the creature anywhere -- opcode 0x84 strikes
    with the first kind."""
    import hit
    q = hit.Ram(bytearray(ram))
    d = [s32w(q.u32(PLAYER_POS + 4 * i) - q.u32(a + 0x2C + 4 * i)) for i in range(3)]
    near = [tuple(d[i] + rng.randrange(-0x40, 0x40) for i in range(3)) for _ in range(2)]
    far = [tuple(rng.randrange(-0x800, 0x800) for _ in range(3)) for _ in range(2)]
    out = near + far
    rng.shuffle(out)
    return out


def _arm_game(ram, lv, rolls, answers, fly=(0,), floors=(0,), vertices=((0, 0, 0),)):
    """A machine to run actor_tick on, the world stood in for and logged."""
    import effects
    import overlay
    cpu = effects._game(ram)
    log = {"mh": [], "mv": 0, "blow": [], "heard": [], "fx": 0, "spawn": [], "death": [],
           "rolls": 0, "cq": [], "cac": [], "hits": [], "vtx": []}

    def rand(c):
        log["rolls"] += 1
        return rolls[log["rolls"] - 1]

    def mh(c):
        log["mh"].append((c.r[5], c.rd(LAYERS, 4), _s16(c.rd(c.r[4], 2)),
                          _s16(c.rd(c.r[4] + 4, 2))))
        return answers[(len(log["mh"]) - 1) % len(answers)]

    def mv(c):
        log["mv"] += 1
        return 0

    def blow(c):
        sp = c.r[29]
        log["blow"].append((c.r[4], c.r[5], c.r[6], c.r[7]) +
                           tuple(c.rd(sp + 0x10 + 4 * i, 4) for i in range(4)))
        return 0

    def cq(c):
        sp = c.r[29]
        log["cq"].append((_s32w(c.r[4]), _s32w(c.r[5]), _s32w(c.r[6]), c.r[7] & 0xFFFF))
        return fly[(len(log["cq"]) - 1) % len(fly)]

    def cac(c):
        log["cac"].append((c.r[4] & 0xFF, _s32w(c.r[5]), _s32w(c.r[6]), c.r[7] & 0xFFFF,
                           c.rd(c.r[29] + 0x10, 4) & 0xFFFF))
        return floors[(len(log["cac"]) - 1) % len(floors)] & 0xFFFFFFFF
    def pth(c):
        sp = c.r[29]
        p = c.rd(sp + 0x2C, 4)
        log["hits"].append(tuple(x & 0xFFFFFFFF for x in (c.r[4], c.r[5], c.r[6], c.r[7]))
                           + tuple(c.rd(sp + 0x10 + 4 * i, 4) for i in range(7))
                           + tuple(c.rd(p + 4 * i, 4) for i in range(3)))
        return 0
    def vtx(c):
        a_ = c.r[4]
        log["vtx"].append((_s32w(c.r[5]), c.rd(a_ + 0x18, 2)))
        p = vertices[(len(log["vtx"]) - 1) % len(vertices)]
        for i in range(3):
            c.wr(c.r[6] + 4 * i, 4, p[i] & 0xFFFFFFFF)
        return 0
    cpu.hooks[COLLIDE_QUERY] = cq
    cpu.hooks[COLLIDE_AT_CELL] = cac
    cpu.hooks[PLAYER_TAKE_HIT] = pth
    cpu.hooks[VERTEX_POINT] = vtx
    cpu.hooks[RAND] = rand
    cpu.hooks[MOVE_H] = mh
    cpu.hooks[MOVE_V] = mv
    cpu.hooks[BLOW] = blow
    cpu.hooks[GRID_MARK] = lambda c: 0
    cpu.hooks[ANIM_FX] = lambda c: log.__setitem__("fx", log["fx"] + 1) or 0
    cpu.hooks[CUE_AT] = lambda c: log["heard"].append((c.r[4] - 0xF0, _s16(c.r[7]))) or 0
    cpu.hooks[CUE_FAR] = lambda c: log["heard"].append(
        (c.r[4] - 0xF0, _s16(c.rd(c.r[29] + 0x14, 4)))) or 0
    # spawn_gold and spawn_thing run as the game's own: their rolls are the
    # model's drop_gold's and drop_item's, and the rolls are compared
    cpu.hooks[RETIRE] = lambda c: log["death"].append("retire") or 0
    cpu.hooks[HOME] = lambda c: log["death"].append("home") or 0
    _hdr, ptrs = overlay.hooks(lv)
    if ptrs and ptrs[19] not in cpu.hooks:
        cpu.hooks[ptrs[19]] = lambda c: log["death"].append("entry19") or 0
    return cpu, log


def _s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def arm_check(out=sys.stdout, per_level=80, frames=24, seed=113, verbose=False,
              levels=range(28)):
    """actor_tick's arms against the game's own, run by tools/mipsrun.py on
    every level (arm_cases): each creature a frame at a time while it runs
    an opcode the model has, actor_move_horizontal answering a script and
    moving nothing, actor_move_vertical, actor_blow, the sounds, the
    volley's effects, the drops and the death branch's calls stood in for
    and logged -- walk_to, drive, brake, the turn, the choosing and the
    rest the game's own. Compared every frame: every field of the creature
    the arms touch, the steps asked with their flags and velocity, the
    blows with their arguments, the sounds with their notes, the effects,
    the drops, the vertical moves and the rolls drawn."""
    import random
    import hit
    global move_horizontal, move_vertical, fly_query
    rng = random.Random(seed)
    runs = ok_runs = nframes = ok_frames = 0
    seen_sounds = seen_blows = seen_fx = seen_hits = trapped = 0
    import mipsrun
    per_op = {}
    told = 0
    keep = (move_horizontal, move_vertical, fly_query)
    try:
        for lv in levels:
            try:
                # every other case each opcode in turn (arm_export's way)
                cases = arm_cases(lv, per_level, rng, force=[
                    x for op_ in sorted(MODELLED - {2, 3, 0x19}) for x in (op_, None)][
                        (lv * per_level) % 60:] + [
                    x for op_ in sorted(MODELLED - {2, 3, 0x19}) for x in (op_, None)])
            except Exception as e:                                 # noqa: BLE001
                print(f"  level {lv}: no machine ({e})", file=out)
                continue
            blob = entity_blob(lv)
            for ram, k, kk, patch in cases:
                kind = _patched(kind_of(lv, kk, blob), patch, blob)
                a = ACTOR_TABLE + ACTOR_STRIDE * k
                rolls = [rng.randrange(0x8000) for _ in range(64 * frames)]
                answers = [rng.choice(STEP_ANSWERS) for _ in range(7)]
                fly = [rng.choice(FLY_ANSWERS) for _ in range(5)]
                floors = [rng.choice((0, -0x400, rng.randrange(-0x3000, 0))) for _ in range(2)]
                vertices = _vertex_script(rng, ram, a)
                cpu, log = _arm_game(ram, lv, rolls, answers, fly, floors, vertices)
                q = hit.Ram(cpu.ram)
                m = _arm_actor(q, a, kind)
                mlog = {"mh": [], "mv": 0, "rolls": 0, "cq": [], "cac": []}

                def mq(a_, lvl, x, y, z, others=(), player=None, mlog=mlog, fly=fly):
                    mlog["cq"].append((x, y, z, a_["radius"] & 0xFFFF))
                    return fly[(len(mlog["cq"]) - 1) % len(fly)]

                def mcell(layer, x, z, r, h, mlog=mlog, floors=floors):
                    mlog["cac"].append((layer & 0xFF, x, z, r & 0xFFFF, h & 0xFFFF))
                    return floors[(len(mlog["cac"]) - 1) % len(floors)]

                def mrand():
                    mlog["rolls"] += 1
                    return rolls[mlog["rolls"] - 1]

                mlog["vtx"] = []

                def mvtx(a_, v, mlog=mlog, vertices=vertices):
                    mlog["vtx"].append((v, a_["clock"] & 0xFFFF))
                    return vertices[(len(mlog["vtx"]) - 1) % len(vertices)]

                def mh(a_, lvl, flags, others=(), player=None):
                    mlog["mh"].append((flags, 3 if a_["flags"] & 4 else 0x93,
                                       _s16(a_["vx"]), _s16(a_["vz"])))
                    return answers[(len(mlog["mh"]) - 1) % len(answers)]

                def mv(a_, lvl, kind_, others=(), player=None):
                    mlog["mv"] += 1
                move_horizontal, move_vertical, fly_query = mh, mv, mq
                runs += 1
                good = True
                for f in range(frames):
                    op = m["op"]
                    if op not in MODELLED or m["rec"] is None or m.get("st", 1) != 1:
                        break
                    q.w32(TICK_COUNT, (q.u32(TICK_COUNT) + 1) & 0xFFFFFFFF)
                    env = _arm_env(q, lv, k, m)
                    env["cell_floor"] = mcell
                    env["vertex"] = mvtx
                    player = (q.s32(PLAYER_POS), q.s32(PLAYER_POS + 4), q.s32(PLAYER_POS + 8))
                    for key in ("mh", "blow", "heard", "spawn", "death", "hits"):
                        log[key] = []
                    log["mv"] = log["fx"] = 0
                    mlog["mh"], mlog["mv"] = [], 0
                    ncq, ncac = len(log["cq"]), len(log["cac"])
                    mcq, mcac = len(mlog["cq"]), len(mlog["cac"])
                    st9 = q.u8(a + 9)
                    try:
                        effects_call(cpu, ACTOR_TICK)
                    except mipsrun.Stop as e:
                        # a division by 0 the game traps (break) -- opcode 9's
                        # throw with a fall of 0: the model must divide by 0 too
                        try:
                            tick(m, kind, None, player, [m], mrand, env)
                            why = f"the game stopped ({e}), the model did not"
                        except ZeroDivisionError:
                            why = None
                            trapped += 1
                        nframes += 1
                        tot = per_op.setdefault(op, [0, 0])
                        tot[1] += 1
                        if why is None:
                            ok_frames += 1
                            tot[0] += 1
                        else:
                            good = False
                            print(f"  level {lv} slot {k} op {op:#x} frame {f}: {why}", file=out)
                        break
                    for key in ("heard", "fired", "drop", "retire", "vanish", "cued", "hits"):
                        m.pop(key, None)
                    b = tick(m, kind, None, player, [m], mrand, env)
                    nframes += 1
                    why = None
                    dead = m.pop("retire", False) or m.pop("vanish", False)
                    if dead:
                        if not (log["death"] or q.u8(a + 9) != st9):
                            why = "the model's creature went, the game's did not"
                    else:
                        for key, o, n, sg in ARM_FIELDS:
                            g = _rd(q, a + o, n, 0)
                            v = m.get(key, 0) & ((1 << (8 * n)) - 1)
                            if g != v:
                                why = f"{key} (+{o:#x}): game {g:#x}, model {v:#x}"
                                break
                        if why is None:
                            gr = q.u32(a + 0x60)
                            if gr != (m["rec"]["addr"] if m["rec"] else 0):
                                why = f"record: game {gr:#x}"
                        if why is None and log["death"]:
                            why = f"the game's creature went ({log['death']})"
                    if why is None:
                        mb = [] if b is None else [tuple(t) for t in b]
                        mine = (mlog["mh"], mlog["mv"],
                                [(int(h[0]), int(h[1])) for h in m.get("heard", [])]
                                + [(int(c[0]) - 0xF0, int(c[1])) for c in m.get("cued", [])],
                                len(m.get("fired", [])) if "fired" in m else 0,
                                mlog["rolls"])
                        theirs = (log["mh"], log["mv"], log["heard"], log["fx"],
                                  log["rolls"])
                        if b is not None or log["blow"]:
                            gb = [tuple(x & 0xFFFFFFFF for x in t) for t in log["blow"]]
                            if gb != mb:
                                why = f"blow: game {gb}, model {mb}"
                        mh_ = [tuple(x & 0xFFFFFFFF for x in h) for h in m.get("hits", [])]
                        if why is None and mh_ != log["hits"]:
                            why = f"player_take_hit: game {log['hits']}, model {mh_}"
                        if why is None and log["vtx"] != mlog["vtx"]:
                            why = f"actor_vertex_point: game {log['vtx']}, model {mlog['vtx']}"
                        if why is None and (log["cq"][ncq:] != mlog["cq"][mcq:]
                                            or log["cac"][ncac:] != mlog["cac"][mcac:]):
                            why = (f"collide_query/at_cell: game {log['cq'][ncq:]} "
                                   f"{log['cac'][ncac:]}, model {mlog['cq'][mcq:]} "
                                   f"{mlog['cac'][mcac:]}")
                        if why is None and mine != theirs:
                            names = ("steps", "vertical moves", "sounds", "effects", "rolls")
                            j = next(i for i in range(5) if mine[i] != theirs[i])
                            why = f"{names[j]}: game {theirs[j]}, model {mine[j]}"
                    seen_sounds += len(log["heard"])
                    seen_blows += len(log["blow"])
                    seen_hits += len(log["hits"])
                    seen_fx += log["fx"]
                    tag = op
                    tot = per_op.setdefault(tag, [0, 0])
                    tot[1] += 1
                    if why is None:
                        ok_frames += 1
                        tot[0] += 1
                    else:
                        good = False
                        if told < (25 if verbose else 1):
                            told += 1
                            print(f"  level {lv} slot {k} kind {kk} op {op:#x} frame {f}: {why}",
                                  file=out)
                        break
                    if dead:
                        break
                ok_runs += good
    finally:
        move_horizontal, move_vertical, fly_query = keep
    print(f"  actor_tick's arms, against the game's own on every level: {ok_runs} of {runs} "
          f"runs, {ok_frames} of {nframes} frames -- every field, the steps, blows, sounds, "
          f"effects, drops and rolls ({seen_sounds} sounds, {seen_blows} blows, {seen_hits} "
          f"player_take_hit of the arms' own, {seen_fx} volley entries, {trapped} frames the "
          f"game traps a division by 0 in, as the model does); by opcode "
          + ", ".join(f"{op:#x} {g}/{t}" for op, (g, t) in sorted(per_op.items())), file=out)
    return ok_runs == runs and runs > 0


LOB_TO = 0x8004E27C


def lob_check(out=sys.stdout, n=600, seed=0x10B):
    """lob_to against the game's own sub_8004e27c (and sub_8001749c,
    lob_solve under it), run by tools/mipsrun.py on level 0's machine: a
    creature anywhere about a target -- near and far, above and below --
    thrown at a speed and a fall at random, opcode 9's way (flag 1) and the
    other; compared: the answer, the arc's fields (+0xd, +0x52, +0x3c,
    +0x68, +0x6a, +0x6c), every byte of the creature."""
    import random
    import hit
    rng = random.Random(seed)
    cpu = level_machine(0)
    ram0 = bytes(cpu.ram)
    ok = thrown = trapped = 0
    told = 0
    cases = []
    for _ in range(n):
        cpu.ram[:] = ram0
        q = hit.Ram(cpu.ram)
        a = ACTOR_TABLE + ACTOR_STRIDE * rng.randrange(ACTORS - 1)
        for o in range(ACTOR_STRIDE):
            q.w8(a + o, rng.randrange(256))
        x, y, z = (rng.randrange(-0x40000, 0x40000) for _ in range(3))
        q.w32(a + 0x2C, x & 0xFFFFFFFF)
        q.w32(a + 0x30, y & 0xFFFFFFFF)
        q.w32(a + 0x34, z & 0xFFFFFFFF)
        reach = rng.choice((0x400, 0x1000, 0x4000, 0x10000))
        t = (x + rng.randrange(-reach, reach), y + rng.randrange(-0x1000, 0x1000),
             z + rng.randrange(-reach, reach))
        g = rng.choice((1, 4, 8, rng.randrange(1, 0x40)))
        v = rng.choice((0x200, 0x300, rng.randrange(0x40, 0x1000)))
        flag = rng.choice((0, 1, 1))
        q.w32(CURRENT, a)
        before = bytes(cpu.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + ACTOR_STRIDE])
        import mipsrun
        sp = mipsrun.STACK - 0x100
        cpu.r[4], cpu.r[5], cpu.r[6], cpu.r[7] = flag, t[0] & 0xFFFFFFFF, \
            t[1] & 0xFFFFFFFF, t[2] & 0xFFFFFFFF
        cpu.wr(sp + 0x10, 4, g)
        cpu.wr(sp + 0x14, 4, v)
        cpu.r[29] = sp
        cpu.r[31] = mipsrun.RETURN
        cpu.pc = LOB_TO
        k = 0
        try:
            while cpu.pc != mipsrun.RETURN and k < 200000:
                cpu.step()
                k += 1
        except mipsrun.Stop:
            # a division by 0 the game traps (break): lob_solve's root of a
            # time too long for its 32 bits -- the model must divide by 0 too
            m = {"x": x, "y": y, "z": z}
            try:
                lob_to(m, flag, t[0], t[1], t[2], g, v)
            except ZeroDivisionError:
                ok += 1
                trapped += 1
            continue
        got = s32w(cpu.r[2])
        after = bytes(cpu.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + ACTOR_STRIDE])
        m = {"x": x, "y": y, "z": z}
        for key, o, sz, sg in (("vst", 0xD, 1, 0), ("vy", 0x52, 2, 1), ("arc_y", 0x3C, 4, 1),
                               ("arc_h", 0x68, 2, 1), ("arc_v", 0x6A, 2, 1),
                               ("arc_g", 0x6C, 2, 1)):
            m[key] = int.from_bytes(before[o:o + sz], "little", signed=bool(sg))
        mine = lob_to(m, flag, t[0], t[1], t[2], g, v)
        want = bytearray(before)
        for key, o, sz in (("vst", 0xD, 1), ("vy", 0x52, 2), ("arc_y", 0x3C, 4),
                           ("arc_h", 0x68, 2), ("arc_v", 0x6A, 2), ("arc_g", 0x6C, 2)):
            want[o:o + sz] = (m[key] & ((1 << (8 * sz)) - 1)).to_bytes(sz, "little")
        good = s16(mine) == s16(got) and bytes(want) == after
        ok += good
        cases.append([flag, x, y, z, t[0], t[1], t[2], g, v, s16(got)]
                     + [int.from_bytes(after[o:o + sz], "little", signed=True)
                        for o, sz in ((0xD, 1), (0x52, 2), (0x3C, 4), (0x68, 2), (0x6A, 2),
                                      (0x6C, 2))]
                     + [int.from_bytes(before[o:o + sz], "little", signed=True)
                        for o, sz in ((0xD, 1), (0x52, 2), (0x3C, 4), (0x68, 2), (0x6A, 2),
                                      (0x6C, 2))])
        thrown += mine != -1
        if not good and told < 3:
            told += 1
            print(f"  lob: flag {flag} from {(x, y, z)} to {t} g {g} v {v:#x}: game {got} "
                  f"{after.hex()}, model {mine} {bytes(want).hex()}", file=out)
    print(f"  lob_to, against the game's own sub_8004e27c and sub_8001749c: {ok} of {n} "
          f"throws asked, {thrown} thrown, {trapped} trapped by a division by 0 both ways "
          f"-- the answer and every byte of the creature", file=out)
    lob_check.cases = cases
    return ok == n


WALK_HOME = 0x8004EAF0


def home_check(out=sys.stdout, n=600, seed=0x40E):
    """walk_home against the game's own sub_8004eaf0 on level 0's machine,
    actor_move_horizontal standing in as arm_check stands it in: a creature
    of a kind anywhere about a point -- the Manhattan way to it about the
    bound 0x259, within it or far -- the last bearing -1, near the bearing to
    the point or anywhere, its yaw and turn at random; compared: the answer,
    the yaw, the turn, the velocity and the step asked."""
    import random
    import hit
    import mipsrun
    rng = random.Random(seed)
    lv = 0
    cpu0 = level_machine(lv)
    ram0 = bytes(cpu0.ram)
    blob = entity_blob(lv)
    kd = [k_ for k_ in kinds(lv, blob)]
    global move_horizontal
    keep = move_horizontal
    ok = stopped = 0
    told = 0
    try:
        for _ in range(n):
            answers = [rng.choice(STEP_ANSWERS) for _ in range(3)]
            cpu, log = _arm_game(bytearray(ram0), lv, [0] * 8, answers)
            q = hit.Ram(cpu.ram)
            k = rng.randrange(ACTORS - 1)
            a = ACTOR_TABLE + ACTOR_STRIDE * k
            kind = rng.choice(kd)
            x0, z0 = rng.randrange(0x40000), rng.randrange(0x40000)
            q.w32(a + 0x2C, x0)
            q.w32(a + 0x34, z0)
            q.w16(a + 0x42, rng.randrange(0x10000))
            q.w16(a + 0x58, rng.choice((0, rng.randrange(-0x60, 0x60))) & 0xFFFF)
            for o in (0x50, 0x54):
                q.w16(a + o, rng.choice((0, rng.randrange(-0x40, 0x40))) & 0xFFFF)
            fl = struct.unpack_from("<I", blob, kind["kind"] * ENTITY + 0x34)[0] & ~0x10
            q.w32(a + 0x28, fl)
            q.w16(LAYERS, 3 if fl & 4 else 0x93)        # as actor_tick's head leaves it
            d = rng.choice((rng.randrange(0x1F0, 0x270), rng.randrange(0x259), rng.randrange(0x10000)))
            dx = rng.randrange(-d, d + 1)
            dz = rng.choice((1, -1)) * (d - abs(dx))
            x, z = x0 + dx, z0 + dz
            h = vec_angle(dx, dz) & 0xFFF
            last = rng.choice((-1, h, (h + rng.randrange(-0x400, 0x400)) & 0xFFF,
                               rng.randrange(0x1000)))
            speed, most = rng.randrange(0x200), rng.randrange(0x80)
            accel, turn_accel = rng.randrange(1, 0x40), rng.randrange(1, 0x20)
            q.w32(CURRENT, a)
            m = _arm_actor(q, a, kind_of(lv, kind["kind"], blob))
            sp = mipsrun.STACK - 0x100
            cpu.r[4], cpu.r[5], cpu.r[6], cpu.r[7] = x & 0xFFFFFFFF, z & 0xFFFFFFFF, speed, most
            for i, v in enumerate((last & 0xFFFF, accel, turn_accel, 5)):
                cpu.wr(sp + 0x10 + 4 * i, 4, v)
            cpu.r[29], cpu.r[31], cpu.pc = sp, mipsrun.RETURN, WALK_HOME
            steps = 0
            while cpu.pc != mipsrun.RETURN and steps < 400000:
                cpu.step()
                steps += 1
            got = s32w(cpu.r[2])
            mlog = []

            def mh(a_, lvl, flags, others=(), player=None, mlog=mlog, answers=answers):
                mlog.append((flags, 3 if a_["flags"] & 4 else 0x93, _s16(a_["vx"]), _s16(a_["vz"])))
                return answers[(len(mlog) - 1) % len(answers)]
            move_horizontal = mh
            mine = walk_home(m, None, x, z, speed, most, s16(last), accel, turn_accel, 5)
            fields = [(key, o, sz) for key, o, sz in (("yaw", 0x42, 2), ("turn", 0x58, 2),
                                                      ("vx", 0x50, 2), ("vz", 0x54, 2))]
            good = s16(mine) == s16(got) and mlog == log["mh"] and all(
                m[key] & 0xFFFF == q.u16(a + o) for key, o, _sz in fields)
            ok += good
            stopped += mine == -1
            if not good and told < 3:
                told += 1
                print(f"  home: game {got} {[hex(q.u16(a + o)) for _k, o, _s in fields]} "
                      f"{log['mh']}, model {mine} {[hex(m[k_] & 0xFFFF) for k_, _o, _s in fields]} "
                      f"{mlog}", file=out)
    finally:
        move_horizontal = keep
    print(f"  walk_home, against the game's own sub_8004eaf0: {ok} of {n} -- the answer, the "
          f"yaw, the turn, the velocity and the step asked; {stopped} stopped short (-1)",
          file=out)
    return ok == n


def effects_call(cpu, addr):
    """addr() on the machine, as effects._call runs it, stopped past two
    million instructions (one frame of actor_tick takes a few thousand)."""
    import mipsrun
    sp = mipsrun.STACK - 0x100
    cpu.r[29] = sp
    cpu.r[31] = mipsrun.RETURN
    cpu.pc = addr
    n = 0
    while cpu.pc != mipsrun.RETURN:
        cpu.step()
        n += 1
        if n > 2_000_000:
            raise mipsrun.Stop(f"{addr:#x} past {n} instructions")
    cpu.r[29] = mipsrun.STACK
    return cpu.r[2]


COLLIDE_SURFACE, PLAYER_TAKE_HIT = 0x80033B10, 0x8002AB18
COLLISION_SURFACE, COLLISION_SCRATCH = 0x801E6474, 0x801E6470
COLLISION_LAYER_OFFSET = 0x801E646E


def vertical_cases(lv, n, rng, snap="a1"):
    """`n` creatures of level `lv` for actor_move_vertical: a kind of the
    level, anywhere on the grid, in state 0, 0x10, 0x20, 0x30 or another,
    the velocity (the arc's clock in 0x30) about 0, -0x64 and the bound
    0x29 or at random, the kind's flags with 0x4 (collision_layers 3, as
    actor_tick's head leaves them, else 0x93), 0x400 and the two top bits
    the query carries either way, the arc's start and two rates, and a
    script for collide_surface and collide_query: each its surface, the
    layer's base and offset and the query's mask -- a floor (4), the player
    alone (0x80), the two, a wall, another creature, nothing.
    [(ram, slot, kind, script)]."""
    import hit
    cpu = level_machine(lv, snap)
    blob = entity_blob(lv)
    kd = kinds(lv, blob)
    out = []
    if not kd:
        return out
    ram0 = bytes(cpu.ram)
    for _ in range(n):
        ram = bytearray(ram0)
        q = hit.Ram(ram)
        k = rng.randrange(ACTORS - 1)
        a = ACTOR_TABLE + ACTOR_STRIDE * k
        kind = rng.choice(kd)["kind"]
        y = rng.randrange(-0x6000, 0x1000)
        q.w8(a + 2, kind)
        q.w32(a + 0x2C, rng.randrange(0x28000))
        q.w32(a + 0x30, y & 0xFFFFFFFF)
        q.w32(a + 0x34, rng.randrange(0x28000))
        q.w8(a + 0xD, rng.choice((0, 0, 0x10, 0x10, 0x20, 0x30, 0x30, rng.randrange(256))))
        q.w16(a + 0x52, rng.choice((0, -0x64, 0x28, 0x29, rng.randrange(-0x80, 0x100),
                                    rng.randrange(0x10000))) & 0xFFFF)
        flags = struct.unpack_from("<I", blob, kind * ENTITY + 0x34)[0]
        for bit in (0x4, 0x400, 0x4000, 0x8000):
            if rng.random() < 0.3:
                flags ^= bit
        q.w32(a + 0x28, flags & ~0x10)
        q.w16(a + 0x1C, rng.randrange(0x800))
        q.w16(a + 0x1E, rng.randrange(0x1000))
        q.w32(a + 0x3C, (y + rng.randrange(-0x800, 0x800)) & 0xFFFFFFFF)
        q.w16(a + 0x6A, rng.choice((0, rng.randrange(-0x100, 0x100), rng.randrange(0x10000))) & 0xFFFF)
        q.w16(a + 0x6C, rng.choice((0, rng.randrange(-0x40, 0x40), rng.randrange(0x10000))) & 0xFFFF)
        q.w8(a + 3, rng.randrange(256))
        q.w32(CURRENT, a)
        q.w32(CURRENT_DEF, ENTITY_TABLE + ENTITY * kind)
        q.w16(LAYERS, 3 if flags & 4 else 0x93)

        def answer(near):
            return (rng.choice((near, near + rng.randrange(-0x400, 0x400), 100000)),
                    rng.choice((near + rng.randrange(-0x400, 0x400), 0, -0x1000)),
                    rng.choice((0, 5)))
        script = {"surface": answer(y),
                  "query": (rng.choice((0, 0, 4, 4, 0x80, 0x84, 1, 0x10, 0x14, 2, 0x81, 0x90)),)
                  + answer(y)}
        out.append((bytes(ram), k, kind, script))
    return out


def _vertical_game(ram, script):
    """A machine to run actor_move_vertical on: collide_surface and
    collide_query answering from `script` and logged with their arguments,
    the surface, the base and the layer's offset left where the game's own
    leave them; player_take_hit logged with its twelve."""
    import mipsrun
    cpu = mipsrun.CPU(ram)
    log = {"calls": [], "hits": []}

    def leave(c, surf, base, off):
        c.wr(COLLISION_SURFACE, 4, surf & 0xFFFFFFFF)
        c.wr(COLLISION_SCRATCH, 4, base & 0xFFFFFFFF)
        c.wr(COLLISION_LAYER_OFFSET, 2, off)

    def surface(c):
        log["calls"].append(("surface", _s32w(c.r[4]), _s32w(c.r[5]), _s32w(c.r[6]),
                             c.r[7] & 0xFFFF, c.rd(c.r[29] + 0x10, 4)))
        surf, base, off = script["surface"]
        leave(c, surf, base, off)
        return surf & 0xFFFFFFFF

    def query(c):
        log["calls"].append(("query", _s32w(c.r[4]), _s32w(c.r[5]), _s32w(c.r[6]),
                             c.r[7] & 0xFFFF, c.rd(c.r[29] + 0x10, 4),
                             c.rd(c.r[29] + 0x14, 4) & 0xFFFF))
        mask, surf, base, off = script["query"]
        leave(c, surf, base, off)
        return mask

    def take_hit(c):
        log["hits"].append(tuple(c.r[4 + i] & 0xFFFFFFFF for i in range(4)) +
                           tuple(c.rd(c.r[29] + 0x10 + 4 * i, 4) for i in range(8)))
        return 0
    cpu.hooks[COLLIDE_SURFACE] = surface
    cpu.hooks[COLLIDE_QUERY] = query
    cpu.hooks[PLAYER_TAKE_HIT] = take_hit
    return cpu, log


V_FIELDS = (("y", 0x30, 4, 1), ("vy", 0x52, 2, 1), ("vst", 0xD, 1, 0), ("floor", 3, 1, 0))


def vertical_check(out=sys.stdout, per_level=60, seed=0x30E, levels=range(28),
                   export=None):
    """actor_move_vertical against the game's own, run by tools/mipsrun.py
    over every level's kinds (vertical_cases): collide_surface and
    collide_query stood in for by a script and player_take_hit logged; the
    model's move_vertical, its v_surface and v_query answering the same
    script. Compared: +0x30, +0x52, +0xd and +3, every call with its
    arguments, and the blow on the player with its twelve. With `export`
    a list, each case goes into it, the game's answer with it, for the
    self-test to hold godot/ai.gd to."""
    import random
    import hit
    global v_surface, v_query
    rng = random.Random(seed)
    n = ok = 0
    states, hits = {}, 0
    keep = (v_surface, v_query)
    first = None
    try:
        for lv in levels:
            try:
                cases = vertical_cases(lv, per_level, rng)
            except Exception as e:                                 # noqa: BLE001
                print(f"  level {lv}: no machine ({e})", file=out)
                continue
            blob = entity_blob(lv)
            for ram, k, kk, script in cases:
                a = ACTOR_TABLE + ACTOR_STRIDE * k
                cpu, log = _vertical_game(bytearray(ram), script)
                q = hit.Ram(cpu.ram)
                kind = kind_of(lv, kk, blob)
                m = {"x": q.s32(a + 0x2C), "y": q.s32(a + 0x30), "z": q.s32(a + 0x34),
                     "vy": q.s16(a + 0x52), "vst": q.u8(a + 0xD), "flags": q.u32(a + 0x28),
                     "radius": q.u16(a + 0x1C), "height": q.u16(a + 0x1E),
                     "arc_y": q.s32(a + 0x3C), "arc_v": q.s16(a + 0x6A),
                     "arc_g": q.s16(a + 0x6C), "floor": q.u8(a + 3)}
                before = dict(m)
                calls = []
                top = (m["flags"] & 0xC000) << 16

                def ms(a_, lvl, calls=calls, script=script, top=top):
                    calls.append(("surface", a_["x"], a_["y"], a_["z"], a_["radius"] & 0xFFFF,
                                  (a_["height"] | top) & 0xFFFFFFFF))
                    return script["surface"]

                def mq(a_, lvl, x, y, z, others=(), player=None, calls=calls, script=script,
                       top=top):
                    calls.append(("query", x, y, z, a_["radius"] & 0xFFFF,
                                  (a_["height"] | top) & 0xFFFFFFFF,
                                  3 if a_["flags"] & 4 else 0x93))
                    return script["query"]
                v_surface, v_query = ms, mq
                effects_call(cpu, MOVE_V)
                blow = move_vertical(m, None, kind)
                n += 1
                states[before["vst"]] = states.get(before["vst"], 0) + 1
                hits += len(log["hits"])
                game = {key: _rd(q, a + o, size, sg) for key, o, size, sg in V_FIELDS}
                why = None
                for key, _o, size, sg in V_FIELDS:
                    v = m[key]
                    if not sg:
                        v &= (1 << (8 * size)) - 1
                    if game[key] != v:
                        why = f"{key}: game {game[key]:#x}, model {v:#x}"
                        break
                if why is None and log["calls"] != calls:
                    why = f"calls: game {log['calls']}, model {calls}"
                mb = [] if blow is None else [tuple(blow) + (a + 0x2C,)]
                if why is None and log["hits"] != mb:
                    why = f"the blow: game {log['hits']}, model {mb}"
                if why is None:
                    ok += 1
                elif first is None:
                    first = f"level {lv} slot {k} kind {kk} from {before}: {why}"
                if export is not None:
                    export.append({"kind": {"fall": kind["fall"], "crush": kind["crush"]},
                                   "a": {key: before[key] for key in before},
                                   "script": {"surface": list(script["surface"]),
                                              "query": list(script["query"])},
                                   "want": game, "calls": [list(c) for c in log["calls"]],
                                   "hits": [list(h[:11]) for h in log["hits"]]})
    finally:
        v_surface, v_query = keep
    print(f"  actor_move_vertical, against the game's own: {ok} of {n} runs over every "
          f"level's kinds -- the height, the velocity, the state and the floor's layer, the "
          f"two queries with their arguments, {hits} blows on the player; from the states "
          + ", ".join(f"{s:#x} {states.get(s, 0)}" for s in (0, 0x10, 0x20, 0x30))
          + f", another {sum(c for s, c in states.items() if s not in (0, 0x10, 0x20, 0x30))}",
          file=out)
    if first:
        print("    first difference: " + first, file=out)
    return ok == n


def vertical_export(per_level=8, seed=0x30F):
    """vertical_check's cases with the game's own answers, for the self-test
    to hold godot/ai.gd move_vertical to: eight a level."""
    import io
    out = []
    vertical_check(io.StringIO(), per_level=per_level, seed=seed, export=out)
    return out


# -- actor_start_anim's +2, which nothing turns on --------------------------------

ANIM_ACTOR, ANIM_FLAG = 0x80199148, 0x80199150
ANIM_READERS = ((0x8004C130, 0x54), (0x8004C184, 0x6C))   # actor_start_anim, sub_8004c184


def anim_flag_check(out=sys.stdout):
    """Why start_anim and set_anim leave out the game's +2.

    actor_start_anim (0x8004c130) and sub_8004c184 add 2 to the animation they
    start while the byte at 0x80199150 is set and the word at 0x80199148 is the
    actor. Every instruction of the four executables and the 28 overlays whose
    immediate, over `lui 0x801a`, lands on 0x80199148..0x80199153 -- with any
    base register, so it can count too many and miss none built that way -- is
    one of those two routines' four loads: none stores there or makes the
    address, no word of them points there, and every snapshot holds 0 in both.
    A switch for debugging, which nothing but a debugger turns on."""
    import mips
    import overlay
    loads = (0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26)
    lo, hi = ANIM_ACTOR, ANIM_FLAG + 4
    reads, other, images = [], [], 0

    def scan(tag, base, text):
        for off in range(0, len(text) - 3, 4):
            w = struct.unpack_from("<I", text, off)[0]
            if lo <= w < hi:
                other.append(f"{tag} {base + off:#010x} the word {w:#010x}")
            op = w >> 26
            if op not in loads + (0x28, 0x29, 0x2A, 0x2B, 0x2E, 0x09, 0x0D):
                continue
            imm = w & 0xFFFF
            at = (0x801A0000 + (imm - 0x10000 if imm & 0x8000 else imm)) & 0xFFFFFFFF
            if lo <= at < hi:
                if op in loads:
                    reads.append((tag, base + off))
                else:
                    other.append(f"{tag} {base + off:#010x} {w:#010x}, {at:#010x}")

    for nick in ("boot", "open", "game", "end"):
        try:
            e = mips.load(nick)
        except Exception:                                          # noqa: BLE001
            continue
        images += 1
        scan(nick, e.base, e.text)
    overlays = 0
    for lv in range(28):
        try:
            raw = overlay.overlay(lv)[0]
        except Exception:                                          # noqa: BLE001
            raw = None
        if raw is not None:
            overlays += 1
            scan(f"level {lv}", overlay.BASE, raw)
    snaps = sorted(glob.glob(os.path.join(ROOT, "out", "snap", "*.ram")))
    zero = 0
    for p in snaps:
        b = open(p, "rb").read()
        zero += (b[ANIM_FLAG & 0x1FFFFF] == 0
                 and struct.unpack_from("<I", b, ANIM_ACTOR & 0x1FFFFF)[0] == 0)
    if not images:
        print("actor_start_anim's +2: no executables to read", file=out)
        return True
    inside = sum(1 for tag, at in reads
                 if tag == "game" and any(r <= at < r + n for r, n in ANIM_READERS))
    ok = not other and inside == len(reads) and zero == len(snaps)
    print(f"actor_start_anim's +2 (the byte 0x80199150, the actor 0x80199148): "
          f"{len(reads)} reads, {inside} of them in actor_start_anim and "
          f"sub_8004c184; {len(other)} stores, addresses made or words pointing "
          f"there over {images} executables and {overlays} overlays; 0 in "
          f"{zero} of {len(snaps)} snapshots", file=out)
    for o in other:
        print(f"  {o}", file=out)
    return ok


def main():
    a = sys.argv[1] if len(sys.argv) > 1 else "0"
    if a == "--vertical":
        sys.exit(0 if vertical_check() else 1)
    if a == "--anim-flag":
        sys.exit(0 if anim_flag_check() else 1)
    if a == "--arms":
        ok = arm_check(verbose="-v" in sys.argv)
        ok = lob_check() and ok
        sys.exit(0 if home_check() and ok else 1)
    if a == "--score":
        sys.exit(0 if score_check(verbose="-v" in sys.argv) else 1)
    if a == "--tail":
        sys.exit(0 if tail_check() else 1)
    if a == "--locked":
        sys.exit(0 if check_locked(verbose=True) else 1)
    if a == "--check":
        ok = check()
        ok = anim_flag_check() and ok
        ok = hold_check() and ok
        ok = score_check() and ok
        ok = arm_check() and ok
        ok = lob_check() and ok
        ok = home_check() and ok
        ok = tail_check() and ok
        ok = vertical_check() and ok
        # every level the log walked on, each with its own creatures in the slots
        import replay
        rows, _ = replay.load()
        for lv in sorted({r["lv"] for r in rows if r.get("act") is not None}) or [0]:
            ok = check_log(lv=lv) and ok
            check_locked(lv=lv)      # a report: the log still hides some fields
        sys.exit(0 if ok else 1)
    lv = int(a)
    for kd in kinds(lv):
        print(f"kind {kd['kind']:2d} model {kd['model']:3d}: " + ", ".join(
            f"{b['op']:#x}" for b in kd["behaviours"]))
    check()


if __name__ == "__main__":
    main()
