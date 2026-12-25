#!/usr/bin/env python3
"""The creatures' whole frame, sequence after sequence: the game's own
actor_tick_driver against the port's.

    python3 tools/actorframe.py                 the sequences, and what they went through
    python3 tools/actorframe.py --export DIR    actorframes.json, for godot/selftest.gd

tools/ai.py holds actor_tick's arms to the game's own one creature at a time,
the world stood in for; tools/routines.py the loop, the waking, the moves and
the queries, each over a state strewn for it. This runs them together, as
tools/playframe.py does the player: `actor_tick_driver` (0x80052e5c) as it
stands, on levels the game's own loader and actor_table_build made
(mipsrun.level_cpu), SEQUENCES times on each of LEVELS and FRAMES frames each.
The player is put within the ring of a creature and walked about it -- a path
of its own, without the player's collision -- and swings now and then; the
creatures wake, choose, turn, walk into walls and into each other, strike,
throw, fall and go to sleep again.

Stood in for: rand (the port's rule from a seed), the sounds,
player_take_hit and actor_animation_effects, logged with their arguments --
each has its own check -- and actor_vertex_point, which answers a point out of
the vertex's number (vertex_of): the models are not in a level's memory here.
The rest is the game's: the queries, the marks in the grid, the falls, the
drops' rolls.

A sequence carries the table of 200 creatures before it and the bytes that
changed in each frame; the self-test's `_actor_frames` puts the table into
actors.gd, moves the same player and holds every creature to the game's after
every frame.
"""
import json
import os
import random
import sys
from concurrent.futures import ProcessPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ai                                                            # noqa: E402
import mipsrun                                                       # noqa: E402
import routines as R                                                 # noqa: E402

LEVELS = (0, 3, 5, 9, 14, 16, 19, 24)
SEQUENCES, FRAMES = 4, 40
TABLE, STRIDE, SLOTS = 0x80185DA8, 0x88, 200
DRIVER, BUILD, CLEAR = 0x80052E5C, 0x800530F8, 0x8004B8FC
SPAWN_ANYWHERE = 0x801B24F2


def vertex_of(v):
    """The point actor_vertex_point's stand-in answers for vertex v."""
    return (v * 37 & 0x3FF) - 0x200, -(v * 53 & 0x3FF), (v * 71 & 0x3FF) - 0x200


def _job(job):
    li, lv, seed = job
    rg = random.Random(seed * 100 + li)
    cpu = ai.level_machine(lv)
    level = R.move_level(cpu, lv)
    blob = ai.entity_blob(lv)
    level["entities"] = bytes(blob[:0x12C0]).hex()
    level["kinds"] = ai.kinds_doc(lv, blob)["kinds"]
    level["recs"] = {k: [b["addr"] for b in ai.kind_of(lv, int(k), blob)["behaviours"]] for k in level["kinds"]}
    cpu.ram[TABLE & 0x1FFFFF:(TABLE & 0x1FFFFF) + STRIDE * SLOTS] = bytes(STRIDE * SLOTS)   # no last level's bytes
    cpu.call(CLEAR)
    cpu.call(BUILD, mipsrun.FDAT_BUFFER + cpu.rd(mipsrun.FDAT_BUFFER, 4) + 8)
    fresh = bytes(cpu.ram)
    st, log = {}, {"hits": [], "fx": [], "sounds": 0}

    def rand(_c):
        st["next"] = (st["next"] * 0x41C64E6D + 0x3039) & 0xFFFFFFFF
        return (st["next"] >> 16) & 0x7FFF

    def take_hit(c):
        sp = c.r[29]
        p = c.rd(sp + 0x2C, 4)
        log["hits"].append([R.s32(x) for x in c.r[4:8]] + [R.s32(c.rd(sp + 0x10 + 4 * i, 4)) for i in range(7)]
                           + [R.s32(c.rd(p + 4 * i, 4)) for i in range(3)])
        return 0

    def vertex(c):
        for i, v in enumerate(vertex_of(R.s32(c.r[5]))):
            c.wr(c.r[6] + 4 * i, 4, v & 0xFFFFFFFF)
        return 1

    def fx(c):
        log["fx"].append((c.rd(ai.CURRENT, 4) - TABLE) // STRIDE)
        return 0

    def sound(_c):
        log["sounds"] += 1
        return 0
    cpu.hooks[ai.RAND] = rand
    cpu.hooks[ai.PLAYER_TAKE_HIT] = take_hit
    cpu.hooks[ai.VERTEX_POINT] = vertex
    cpu.hooks[ai.ANIM_FX] = fx
    for a in (ai.CUE_AT, ai.CUE_FAR):
        cpu.hooks[a] = sound
    slots = [k for k in range(SLOTS) if cpu.rd(TABLE + STRIDE * k, 1) in (0, 1, 2, 5)]
    ghosts = [k for k in slots if cpu.rd(TABLE + STRIDE * k + 0x28, 4) & 4]      # they pass through the player
    out = []
    while slots and len(out) < SEQUENCES:
        cpu.ram[:] = fresh
        a = TABLE + STRIDE * rg.choice(ghosts if ghosts and len(out) == 0 else slots)
        chase = len(out) == 0 or rg.random() < 0.6            # the player keeps by the creature, or walks where it will
        reach = rg.choice((0x500, 0xC00, 0x1800, 0x2800))
        p = [R.s32(cpu.rd(a + 0x2C + 4 * i, 4)) for i in range(3)]
        p[0] += rg.randrange(-reach, reach)
        p[2] += rg.randrange(-reach, reach)
        if not (0x1000 <= p[0] < 0x27000 and 0x1000 <= p[2] < 0x27000):
            continue
        cpu.wr(SPAWN_ANYWHERE, 1, 1)
        cpu.wr(ai.PARALYSIS, 2, 0)
        cpu.wr(R.SKIP_MASK, 1, 0)
        for i in range(3):
            cpu.wr(R.PLAYER_POS + 4 * i, 4, p[i] & 0xFFFFFFFF)
        cpu.call(ai.GRID_MARK, p[0], p[2], 0x320, 1)
        st["next"] = rg.randrange(1 << 32)
        now = bytes(cpu.ram[TABLE & 0x1FFFFF:(TABLE & 0x1FFFFF) + STRIDE * SLOTS])
        seq = {"level": li, "seed": st["next"], "table": now.hex(), "frames": []}
        yaw, left, step, swing = rg.randrange(0x1000), 0, 0, 0xFFFF
        try:
            for f in range(FRAMES):
                if left == 0:
                    left, step = rg.randrange(4, 20), rg.choice((0, 0x60, 0xC8, 0x150))
                    yaw = rg.randrange(0x1000)
                    if chase:
                        left = rg.randrange(1, 6)
                        yaw = cpu.call(R.VEC_ANGLE, *[(R.s32(cpu.rd(a + 0x2C + o, 4)) - v) & 0xFFFFFFFF
                                                      for o, v in ((0, p[0]), (8, p[2]))]) & 0xFFF
                        if rg.random() < 0.3:
                            yaw = (yaw + 0x800) & 0xFFF
                    swing = 0 if rg.random() < 0.3 else 0xFFFF
                left -= 1
                was = list(p)
                cs = [R.s16(cpu.call(g, yaw)) for g in (R.GAME_SIN, R.GAME_COS)]
                p[0] = min(max(p[0] - (cs[0] * step >> 12), 0x1000), 0x27000)
                p[2] = min(max(p[2] + (cs[1] * step >> 12), 0x1000), 0x27000)
                cpu.call(ai.GRID_MARK, was[0], was[2], 0x320, 0xFFFFFFFF)
                cpu.call(ai.GRID_MARK, p[0], p[2], 0x320, 1)
                for i in range(3):
                    cpu.wr(R.PLAYER_POS + 4 * i, 4, p[i] & 0xFFFFFFFF)
                cpu.wr(ai.SWING_CLOCK, 2, swing)
                cpu.wr(ai.VIEW_YAW, 2, yaw)
                log["hits"], log["fx"], log["sounds"] = [], [], 0
                cpu.call(DRIVER, limit=6_000_000)
                cpu.wr(SPAWN_ANYWHERE, 1, 0)
                was, now = now, bytes(cpu.ram[TABLE & 0x1FFFFF:(TABLE & 0x1FFFFF) + STRIDE * SLOTS])
                seq["frames"].append([p + [yaw, R.s16(swing)],
                                      [v for i in range(len(now)) if now[i] != was[i] for v in (i, now[i])],
                                      log["hits"], log["fx"], log["sounds"], st["next"]])
        except mipsrun.Stop as e:
            cpu.r[29] = mipsrun.STACK
            print(f"level {lv}: a sequence left at its frame {len(seq['frames'])}: {e}", file=sys.stderr)
            if len(seq["frames"]) < 5:
                continue
        out.append(seq)
    return level, out


def sequences(seed=0xAC7):
    with ProcessPoolExecutor(8) as pool:
        made = list(pool.map(_job, [(li, lv, seed) for li, lv in enumerate(LEVELS)]))
    return {"levels": [m[0] for m in made], "sequences": [s for m in made for s in m[1]]}


def tally(d):
    """Frames, frames of a creature awake, the opcodes they ran, the blows
    that reached the player, the volleys."""
    frames = awake = hits = fx = 0
    ops = {}
    for s in d["sequences"]:
        b = bytearray.fromhex(s["table"])
        for fr in s["frames"]:
            for i, v in zip(fr[1][::2], fr[1][1::2]):
                b[i] = v
            frames += 1
            hits += len(fr[2])
            fx += len(fr[3])
            for k in range(SLOTS):
                if b[STRIDE * k] != 0xFF and b[STRIDE * k + 9] == 1:
                    awake += 1
                    ops[b[STRIDE * k + 0xE]] = ops.get(b[STRIDE * k + 0xE], 0) + 1
    return frames, awake, hits, fx, ops


def export(out_dir):
    path = os.path.join(out_dir, "actorframes.json")
    with open(path, "w") as fh:
        json.dump(sequences(), fh, separators=(",", ":"))
    return path


if __name__ == "__main__":
    if "--export" in sys.argv:
        print(export(sys.argv[sys.argv.index("--export") + 1]))
    else:
        made = sequences()
        n, up, struck, thrown, seen = tally(made)
        print(f"{len(made['sequences'])} sequences of the game's own actor_tick_driver on {len(LEVELS)} levels: "
              f"{n} frames, {up} of a creature awake, {struck} blows at the player, {thrown} volleys; by opcode "
              + ", ".join(f"{op:#x} {c}" for op, c in sorted(seen.items())))
