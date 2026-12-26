#!/usr/bin/env python3
"""The objects' whole frame, sequence after sequence: the game's own
object_interpreter against the port's.

    python3 tools/objectframe.py                              level 0's sequences, and what they went through
    python3 tools/objectframe.py --export DIR [LEVEL ...]     objectframes.json, for godot/objectcheck.gd
                                 [--seed N] [--sequences N]

tools/against.py, seals.py, traps.py, levers.py, chests.py and the rest hold
one opcode's arm each, over a record strewn for it. This runs them together,
as tools/playframe.py does the player and tools/actorframe.py the creatures:
`object_interpreter` (0x80047010) as it stands over a level the game's own
loader made (mipsrun.level_cpu) and its overlay's own entry 5 set up, with a
new game's flags and an empty pack. Every FRAMES frames the player is set down
somewhere else -- where USE reaches a thing that answers it, and USE pressed
(object_interact, 0x8005e2d0), or by or on any object with an arm, or in the
rectangle of cells one names -- and the whole table of 396 records, rand and
the player's place are kept after every frame.

Stood in for: rand (the port's rule from a seed), the sounds, effect_spawn,
actor_attack_player's player_take_hit and what object_interact calls outside
the table (against.INTERACT_STAND). A USE that would hold the world -- a thing
taken, a sign read, a conversation, the save menu -- is not pressed: the game
stands still there and frames say nothing; tools/against.py has those. The
models the traps' vertices are asked of come off the disc (traps.load_models):
a level's memory here holds none, and without them every vertex is the
object's own place.

    godot-4 --headless --path DIR --script res://objectcheck.gd [-- LEVEL ...]

plays them in the levels' scenes. The build has level 0's; the other levels
want their scenes built (tools/level3d.py N --level-only) in DIR.
"""
import json
import os
import random
import sys
from concurrent.futures import ProcessPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import actorframe                                                    # noqa: E402
import against                                                       # noqa: E402
import ai                                                            # noqa: E402
import barrels                                                       # noqa: E402
import levelstate                                                    # noqa: E402
import mipsrun                                                       # noqa: E402
import movement                                                      # noqa: E402
import placement                                                     # noqa: E402
import routines as R                                                 # noqa: E402
import traps                                                         # noqa: E402

LEVELS = (0,)
SEED, SEQUENCES, USES, FRAMES = 0x0B1, 8, 4, 60
TABLE, STRIDE, COUNT = R.OBJECT_TABLE, R.OBJECT_STRIDE, 396
INTERPRETER, INTERACT, RESET_STORY_FLAGS = 0x80047010, 0x8005E2D0, 0x8005EA64
LEVEL_BLOCK = 0x8018FAD8
FLAGS, PACK = 0x801BA988, 0x800C85E8
EFFECT_SPAWN, BLOCK_ZERO = 0x80053C84, 0x80018FBC
HELD = ("object_give", "load_entry", "flash", "menu_save", "script_interpreter")
CLASSES = (0, 1, 2, 3, 4, 5, 6, 7, 8, 0x17, 0x1B, 0x40, 0x51, 0x52, 0x53, 0x57, 0xA5)


def _table(cpu):
    o = TABLE & 0x1FFFFF
    return bytes(cpu.ram[o:o + STRIDE * COUNT])


def _before(rg, cpu, k):
    """A place and a facing from which USE reaches slot k, as make_interact has it."""
    rec = TABLE + STRIDE * k
    t = cpu.rd(rec + 6, 2)
    cls = cpu.rd(R.OBJECT_TYPES + 24 * t, 1)
    ox, oy, oz = (R.s32(cpu.rd(rec + 0x14 + 4 * i, 4)) for i in range(3))
    reach = cpu.rd(R.OBJECT_TYPES + 24 * t + 6, 2) + barrels.ADD
    yaw = R.s16(cpu.rd(rec + 0x26, 2))
    a = rg.randrange(0x1000)
    if cls in (6, 8, 0x0D, 0x14):
        a = (yaw + 0x800 + rg.randrange(-0x100, 0x101)) & 0xFFF
    d = rg.randrange(reach // 2 + 1)
    qx = ox - ((movement.game_sin(a) * d) >> 12)
    qz = oz - ((movement.game_cos(a) * d) >> 12)
    off = {0x1B: 0x700, 0: -0x700, 1: -0x400}.get(cls, 0)
    px = qx - ((movement.game_cos(yaw) * off) >> 12)
    pz = qz - ((movement.game_sin(yaw) * off) >> 12)
    return [px, oy - barrels.USE_UP, pz], movement.vec_angle(R.s32(ox - qx), R.s32(oz - qz)) & 0xFFF


def _by(rg, cpu, k):
    """A place by slot k, or in the rectangle of cells its +0x39..+0x3c names."""
    rec = TABLE + STRIDE * k
    x, y, z = (R.s32(cpu.rd(rec + 0x14 + 4 * i, 4)) for i in range(3))
    a, b, c, d = (cpu.rd(rec + 0x39 + i, 1) for i in range(4))
    if rg.random() < 0.5 and 2 <= a < 78 and 2 <= b < 78:
        return [(a << 11) + rg.randrange(0x1000), y - barrels.USE_UP * rg.randrange(2), (b << 11) + rg.randrange(0x1000)]
    return [x + rg.randrange(-0x600, 0x601), y - barrels.USE_UP * rg.randrange(2), z + rg.randrange(-0x600, 0x601)]

KEYS = {0x101: (0x8D, 380, 16), 0x102: (0x88, 350, 10),     # a pedestal's type: the key it holds, and the ring
        0x13F: (0x86, 380, 16), 0x140: (0x85, 380, 16)}     # of slots the key's object is made in


def _comes_in(cpu, lv):
    """The level's entry 5, and the first pass, which level_load leaves to game_main."""
    try:
        cpu.call(barrels.overlay_entry(cpu, 5))
    except mipsrun.Stop as e:
        print(f"level {lv}: entry 5: {e}", file=sys.stderr)
        cpu.r[29] = mipsrun.STACK
    cpu.call(INTERPRETER)


def _taken_and_made(rg, cpu):
    """A few of the level's things taken -- the slot's type 0xff -- and a few
    made in slots with nothing in them, as a creature's drop is: the slots
    taken, and [slot, *apply_level_state's row] of each made."""
    things, free = [], []
    for k in range(COUNT):
        t = cpu.rd(TABLE + STRIDE * k + 6, 2)
        if t == 0xFF:
            free.append(k)
        elif cpu.rd(R.OBJECT_TYPES + 24 * t, 1) == 0x40:
            things.append(k)
    kinds = [t for t in range(0xFF) if cpu.rd(R.OBJECT_TYPES + 24 * t, 1) == 0x40]
    taken = sorted(rg.sample(things, min(len(things), rg.randrange(4))))
    for k in taken:
        cpu.wr(TABLE + STRIDE * k + 6, 2, 0xFF)
    made = []
    for k in sorted(rg.sample(free, min(len(free), rg.randrange(5)))):
        op = rg.choice((0xF0, 0xF1, 0xF2))
        typ = 0x95 if op == 0xF0 else rg.choice(kinds)
        x, z = (rg.randrange(0x400, 0x9C00) << 2 for _ in range(2))
        y, last = rg.randrange(-0x6000, 0x400), rg.randrange(0x100)
        r = TABLE + STRIDE * k
        for off, n, v in ((4, 1, levelstate.KINDS[op]), (6, 2, typ), (0x14, 4, x), (0x18, 4, y & 0xFFFFFFFF),
                          (0x1C, 4, z), (0x26, 2, last << 4), (0x38, 1, 0xFF), (0x3A, 2, last << 2)):
            cpu.wr(r + off, n, v)
        made.append([k, op, typ, x >> 2 & 0xFF, x >> 10, z >> 2 & 0xFF, z >> 10, y & 0xFF, y >> 8 & 0xFF, last])
    return taken, made


def _strewn(rg, cpu, made):
    """The locks (+0x38) and the bytes after them (+0x39) of a third of the
    level's records put to what the level's others hold, or none, or 0xff, so
    that every byte level_state_write keeps is some other than the disc's:
    [slot, +0x38, +0x39] of each. A pedestal has its key instead, as USE
    leaves one: the key (0x70) in a free slot of the ring, which `made` gets,
    the pedestal's +0x39 naming it and its lock the key's number."""
    here = [k for k in range(COUNT) if cpu.rd(TABLE + STRIDE * k + 6, 2) != 0xFF]
    some = [sorted({cpu.rd(TABLE + STRIDE * k + o, 1) for k in here} | {0, 1, 2, 3, 0xFF}) for o in (0x38, 0x39)]
    used = set(here)
    out = []
    for k in here:
        r = TABLE + STRIDE * k
        t = cpu.rd(r + 6, 2)
        pedestal = t in KEYS
        if rg.random() >= (0.6 if pedestal else 0.33):
            continue
        v = [rg.choice(x) for x in some]
        if pedestal:
            typ, first, n = KEYS[t]
            key = next((k for k in range(first, first + n) if k not in used), None)
            if key is None:
                continue
            used.add(key)
            lock = rg.choice((0, 0xFF))
            for off, size, x in ((4, 1, 0x70), (6, 2, typ), (0x38, 1, lock)):
                cpu.wr(TABLE + STRIDE * key + off, size, x)
            made.append([key, 0xF3, typ, lock])
            v = [typ, key - first]
        for o, x in zip((0x38, 0x39), v):
            cpu.wr(r + o, 1, x)
        out.append([k, *v])
    return out


def _in_hand(cpu, lv):
    """The level block in hand and the level loaded: what the level's own code
    and player_recalc_stats ask which level it is."""
    for i, v in enumerate((lv, lv, lv, 0xFF, 0xFF, lv)):
        cpu.wr(LEVEL_BLOCK + i, 1, v)


def _creatures(cpu, lv):
    """The level's creatures as level_load makes them: the kinds and the
    conversations, and actor_table_build over the level's records."""
    blob = ai.entity_blob(lv)
    o = ai.ENTITY_TABLE & 0x1FFFFF
    cpu.ram[o:o + len(blob)] = blob
    o = R.ACTOR_TABLE & 0x1FFFFF
    cpu.ram[o:o + R.ACTOR_STRIDE * 200] = bytes(R.ACTOR_STRIDE * 200)      # no other level's bytes
    cpu.call(actorframe.CLEAR)
    cpu.call(actorframe.BUILD, mipsrun.FDAT_BUFFER + cpu.rd(mipsrun.FDAT_BUFFER, 4) + 8)


def _back(cpu, lv, st, rg):
    """The level left and come back to: some of its creatures
    killed, level_state_write over that and what the sequence left, then the
    level as it comes off the disc, actor_table_build, load_object_placement,
    apply_level_state, entry 5 and the first pass. The stream, the seed, the
    table, what was taken and made, who was dead and the creatures' table."""
    dead = [k for k in range(200) if cpu.rd(R.ACTOR_TABLE + R.ACTOR_STRIDE * k, 1) != 0xFF and rg.random() < 0.2]
    for k in dead:
        cpu.wr(R.ACTOR_TABLE + R.ACTOR_STRIDE * k + 9, 1, 3)
    taken, made = _taken_and_made(rg, cpu)
    strewn = _strewn(rg, cpu, made)
    for a in (levelstate.WRITE, BLOCK_ZERO):       # what USE's cases stand in for is the game's here
        cpu.hooks.pop(a, None)
    cpu.call(levelstate.WRITE, lv)
    m = bytes(cpu.ram)
    kept = levelstate.stream_of(m[levelstate.LEVEL_STATE & 0x1FFFFF:][:0x5000],
                                m[levelstate.LEVEL_STATE_INDEX & 0x1FFFFF:][:0x40], lv)
    assert kept is not None and kept.startswith(levelstate.encode(m)), "level_state_write kept nothing"
    cpu.ram[:] = bytes(mipsrun.level_setup(lv).ram)
    for a, n in ((FLAGS, 0x100), (PACK, 300), (levelstate.LEVEL_STATE, 0x5040)):
        o = a & 0x1FFFFF
        cpu.ram[o:o + n] = m[o:o + n]
    for i in range(3):
        cpu.wr(R.PLAYER_POS + 4 * i, 4, 0)
    _in_hand(cpu, lv)
    _creatures(cpu, lv)
    seed = st["next"] = rg.randrange(1 << 32)
    cpu.call(mipsrun.LOAD_OBJECT_PLACEMENT, mipsrun.FDAT_BUFFER + placement.BLOCK)
    cpu.call(levelstate.APPLY, lv)
    _comes_in(cpu, lv)
    o = R.ACTOR_TABLE & 0x1FFFFF
    return [levelstate.encode(m).hex(), seed, _table(cpu).hex(), taken, made, dead,
            bytes(cpu.ram[o:o + R.ACTOR_STRIDE * 200]).hex(), strewn]


def _job(job):
    """One sequence, or None where the level has nothing to stand by."""
    lv, n, seed = job
    rg = random.Random((seed * 100 + lv) * 100 + n)
    cpu = mipsrun.level_cpu(lv)
    log = {"calls": []}
    st = {"next": 1}

    def rand(_c):
        st["next"] = (st["next"] * 0x41C64E6D + 0x3039) & 0xFFFFFFFF
        return (st["next"] >> 16) & 0x7FFF

    def stand(name, n=0):
        return lambda c: log["calls"].append([name] + [R.s32(x) for x in c.r[4:4 + n]]) or 0
    cpu.hooks[R.RAND] = rand
    for a in (0x8001576C, 0x80015410, 0x80015790, 0x80015654, 0x80015688):
        cpu.hooks[a] = lambda c: 0
    cpu.hooks[EFFECT_SPAWN] = stand("effect", 3)
    cpu.hooks[ai.PLAYER_TAKE_HIT] = stand("hit", 4)
    cpu.hooks[0x8002A6F4] = stand("damage", 1)
    cpu.hooks[0x80017C78] = stand("trigger", 2)
    for a, (name, _n) in against.INTERACT_STAND.items():
        cpu.hooks[a] = stand(name, 1)
    cpu.hooks[against.INTERACT_SPOT] = lambda c: 0xFFFFFFFF
    # the models the traps' strikes are asked of: the game's own model_vertex over them
    _models, where = traps.load_models(lv, cpu, traps.records(cpu.ram))

    def model_ptr(c):
        c.wr(c.r[5], 4, where.get(c.r[4] & 0xFFFF, 0))
        return 0
    cpu.hooks[traps.MODEL_PTR] = model_ptr
    # a new game's flags and level_state and an empty pack, then the level's own entry 5
    cpu.call(RESET_STORY_FLAGS)
    cpu.ram[PACK & 0x1FFFFF:(PACK & 0x1FFFFF) + 300] = bytes(300)
    cpu.wr(0x8018FAD4, 2, 0)
    _in_hand(cpu, lv)
    for i in range(3):                   # far from everything while the level comes in
        cpu.wr(R.PLAYER_POS + 4 * i, 4, 0)
    _creatures(cpu, lv)
    _comes_in(cpu, lv)
    answering, working = {}, {}
    for k in range(COUNT):
        op = cpu.rd(TABLE + STRIDE * k + 4, 1)
        if op != 0xFF:
            working.setdefault(op, []).append(k)
        t = cpu.rd(TABLE + STRIDE * k + 6, 2)
        if t != 0xFF:
            c = cpu.rd(R.OBJECT_TYPES + 24 * t, 1)
            if c in CLASSES:
                answering.setdefault(c, []).append(k)
    if not answering and not working:
        return None
    st["next"] = rg.randrange(1 << 32)
    now = _table(cpu)
    seq = {"level": lv, "seed": st["next"], "table": now.hex(), "frames": []}
    mark = None
    try:
        for f in range(USES * FRAMES):
            use = f % FRAMES == 0
            if use:
                if working and (not answering or rg.random() < 0.4):   # only stood by, or on
                    k, use = rg.choice(working[rg.choice(sorted(working))]), False
                    p, face = _by(rg, cpu, k), rg.randrange(0x1000)
                else:
                    k = rg.choice(answering[rg.choice(sorted(answering))])
                    p, face = _before(rg, cpu, k)
                if not (0x1000 <= p[0] < 0x27000 and 0x1000 <= p[2] < 0x27000):
                    p = [0x10000, 0, 0x10000]
                if mark:
                    cpu.call(ai.GRID_MARK, *mark, 0x320, 0xFFFFFFFF)
                mark = (p[0], p[2])
                cpu.call(ai.GRID_MARK, *mark, 0x320, 1)
                for i in range(3):
                    cpu.wr(R.PLAYER_POS + 4 * i, 4, p[i] & 0xFFFFFFFF)
                cpu.wr(0x801B2612, 2, face)
                cpu.wr(0x801B2610, 2, 0)
                # the view stands with the body, or off it as a knock-back tilts it
                look = face + (rg.randrange(-0x300, 0x301) if rg.random() < 0.5 else 0)
                for i, v in enumerate((0, look, 0)):
                    cpu.wr(0x801B2608 + 2 * i, 2, v)
                    cpu.wr(0x801AEC5C + 2 * i, 2, v)
            log["calls"] = []
            cpu.call(INTERPRETER)
            if use:
                keep, ncalls = (bytes(cpu.ram), st["next"]), len(log["calls"])
                cpu.call(INTERACT, R.PLAYER_POS, 0x801B2610)
                if any(c[0] in HELD for c in log["calls"][ncalls:]):   # one that holds the world: not pressed
                    cpu.ram[:], st["next"] = keep
                    del log["calls"][ncalls:]
                    use = False
            was, now = now, _table(cpu)
            seq["frames"].append([(p + [face, int(use), R.s16(look)]) if f % FRAMES == 0 else None,
                                  [v for i in range(len(now)) if now[i] != was[i] for v in (i, now[i])],
                                  st["next"], [R.s32(cpu.rd(R.PLAYER_POS + 4 * i, 4)) for i in range(3)]])
        seq["back"] = _back(cpu, lv, st, rg)
    except mipsrun.Stop as e:
        cpu.r[29] = mipsrun.STACK
        print(f"level {lv}: by slot {k}: the sequence ends at frame {len(seq['frames'])}: {e}",
              file=sys.stderr)
    return seq


def sequences(levels=LEVELS, seed=SEED, count=SEQUENCES):
    jobs = [(lv, n, seed) for lv in levels for n in range(count)]
    with ProcessPoolExecutor(12) as pool:
        return {"sequences": [s for s in pool.map(_job, jobs) if s]}


def export(out, levels=LEVELS, seed=SEED, count=SEQUENCES):
    made = sequences(levels, seed, count)
    with open(os.path.join(out, "objectframes.json"), "w") as f:
        json.dump(made, f, separators=(",", ":"))
    return made


def main(argv):
    out, levels, seed, count = None, [], SEED, SEQUENCES
    i = 0
    while i < len(argv):
        if argv[i] in ("--export", "--seed", "--sequences"):
            if argv[i] == "--export":
                out = argv[i + 1]
            elif argv[i] == "--seed":
                seed = int(argv[i + 1], 0)
            else:
                count = int(argv[i + 1])
            i += 1
        else:
            levels.append(int(argv[i]))
        i += 1
    levels = levels or LEVELS
    made = (export(out, levels, seed, count) if out else sequences(levels, seed, count))["sequences"]
    frames = [f for s in made for f in s["frames"]]
    print(f"{len(made)} sequences of the game's own object_interpreter over levels "
          f"{', '.join(map(str, levels))}, {len(frames)} frames: the table changed in "
          f"{sum(1 for f in frames if f[1])}, the player set down {sum(1 for f in frames if f[0])} times, "
          f"USE pressed {sum(1 for f in frames if f[0] and f[0][4])}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
