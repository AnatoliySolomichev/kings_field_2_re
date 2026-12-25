#!/usr/bin/env python3
"""The player's whole frame, sequence after sequence: the game's own
player_controller against the port's.

    python3 tools/playframe.py                 the sequences, and what they went through
    python3 tools/playframe.py --export DIR    playframes.json, for godot/selftest.gd

Every other check of the player holds one routine, or one arm, to the game
over a state strewn for it. This one asks what is left between them: the order
they run in, what one leaves the next, which words of the pad each reads, and
what goes on from frame to frame. `player_controller` (0x80030fcc) is run as it
stands, over a snapshot with a level put in it by the game's own loader
(mipsrun.level_cpu), SEQUENCES times on each level of LEVELS and FRAMES frames
each, PadRead answering with a scripted pad: the walk, the turn, the strafe and
the look held for stretches, ATTACK and ACTION tapped, USE held to run. The
player starts at a place strewn over the level, often beside something solid, on
a floor or some way above one; the weapon is one of WEAPONS, put in the hand by
the game's own equip_weapon -- the two bows among them, with a few arrows or
none: effect_spawn's stand-in answers the first slot, and what held_item_tick writes of
the arrow there, on its own model's vertices, goes with the sequence frame by
frame.

Stood in for: rand (the port's own rule from a seed), the sounds, which are
logged, effect_spawn, object_interact and pause_menu, which are other checks'
business. Nothing else: the queries, the sines, the falls' damage, the meters
and the timers are the game's. No creature is awake.

A sequence carries the player's block (0x801b24e0 to 0x801b2680) before it and
the bytes that changed in each frame. The self-test's `_player_frames` puts the
block into a player.gd, gives it the same pad, runs its `_tick`, and compares
every field the port keeps after every frame.
"""
import json
import os
import random
import sys
from concurrent.futures import ProcessPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mipsrun                                                       # noqa: E402
import objload                                                       # noqa: E402
import routines as R                                                 # noqa: E402
from against import WEAPON_STANDS                                    # noqa: E402
from tarc import TArc                                                # noqa: E402

LEVELS = (0, 2, 4, 7, 11, 13, 17, 23)
SEQUENCES, FRAMES = 4, 40
BLOCK, BLOCK_END = 0x801B24E0, 0x801B2680
PLAYER_CONTROLLER, EQUIP_WEAPON, EQUIP_ARMOUR, RECALC = 0x80030FCC, 0x8002BDC0, 0x8002BB84, 0x80029500
SOUND_PLAY_2D, SOUND_PLAY_3D, SOUND_PLAY = 0x8001576C, 0x80015410, 0x80015790
EFFECT_SPAWN, OBJECT_INTERACT, PAUSE_MENU = 0x80053C84, 0x8005E2D0, 0x8001A774
BINDINGS = 0x80081868
FORWARD, BACK, LEFT, RIGHT, ATTACK, ACTION, USE = 0, 1, 2, 3, 4, 6, 7
MAP = 12
STRAFE_L, LOOK_A, STRAFE_R, LOOK_B = 8, 9, 10, 11
WEAPONS = (0xFF, 0, 1, 3, 6, 9, 0x10, 0x16, 0x1B, 0x1C)
BOWS = (0x1B, 0x1C)
ARROWS = 0x800C85E8 + 0x93            # inventory_a's two kinds of arrow
MODEL_INSTALL = 0x80042C64
EFFECT_SLOT = 0x801B80EC              # the slot effect_spawn's stand-in answers: the arrow's


def _s16(v):
    return v - 0x10000 if v & 0x8000 else v


def pad_script(rg, bind, frames):
    """The pad's words: stretches of what is held, ATTACK and ACTION tapped
    over them, and USE held now and then for the run."""
    words, held, left, use, tap = [], 0, 0, 0, 0
    for _ in range(frames):
        if left == 0:
            left = rg.randrange(3, 16)
            held = rg.choice((bind[FORWARD],) * 4 + (bind[BACK], 0))
            if rg.random() < 0.4:
                held |= bind[rg.choice((LEFT, RIGHT))]
            if rg.random() < 0.25:
                held |= bind[rg.choice((STRAFE_L, STRAFE_R))]
            if rg.random() < 0.3:
                held |= bind[rg.choice((LOOK_A, LOOK_B))]
            if rg.random() < 0.1:
                held |= bind[LOOK_A] | bind[LOOK_B]
        left -= 1
        if tap == 0 and rg.random() < 0.12:
            tap = rg.randrange(1, 4) << 16 | bind[rg.choice((ATTACK, ATTACK, ACTION, MAP))]
        if use == 0 and rg.random() < 0.04:
            use = rg.randrange(1, 20)
        w = held
        if tap >> 16:
            w |= tap & 0xFFFF
            tap -= 0x10000
        else:
            tap = 0
        if use:
            w |= bind[USE]
            use -= 1
        words.append(w)
    return words


def _spawn_args(c):
    """An effect_spawn's: a0, a1, the kind, the point's three words, then its
    first seven stack words, a pointer's as the three halves it points at."""
    out = [c.r[4], c.r[5], c.r[6] & 0xFF] + [R.s32(c.rd(c.r[7] + 4 * i, 4)) for i in range(3)]
    for i in range(7):
        w = c.rd(c.r[29] + 0x10 + 4 * i, 4)
        p = w & 0x1FFFFFFF
        out.append([_s16(c.rd(w + 2 * k, 2)) for k in range(3)]
                   if w >> 28 in (8, 1) and w & 1 == 0 and (p < 0x200000 or 0x1F800000 <= p < 0x1F800400) else R.s32(w))
    return out


def _strew(rg, cpu):
    """What the player is, wears and suffers, strewn: the skills, the armour,
    HP and MP, the spells on the two buttons, and now and then each of the
    timers a hit or a spell leaves; then the game's own recalculation."""
    for i in range(5):
        cpu.wr(0x801B2518 + 2 * i, 2, rg.randrange(1, 200))
    for k in range(7):
        if rg.random() < 0.4:
            cpu.call(EQUIP_ARMOUR, rg.randrange(34, 90), k)
    for most, now in ((0x801B24FA, 0x801B24FC), (0x801B24FE, 0x801B2500)):
        top = rg.randrange(60, 500)
        cpu.wr(most, 2, top)
        cpu.wr(now, 2, rg.randrange(top // 2, top + 1))
    for a in (0x801B25AB, 0x801B25AC):
        cpu.wr(a, 1, rg.choice((0xFF, rg.randrange(0x20), rg.randrange(0x20))))
    for a, most in ((0x801B255C, 60), (0x801B255E, 40), (0x801B2560, 40), (0x801B2562, 40), (0x801B2564, 40),
                    (0x801B2566, 120), (0x801B2568, 20), (0x801B256A, 40), (0x801B256C, 40), (0x801B256E, 40),
                    (0x801B2570, 40), (0x801B2572, 40), (0x801B2576, 40), (0x801B2578, 40)):
        if rg.random() < 0.12:
            cpu.wr(a, 2, rg.randrange(1, most))
    cpu.wr(0x801B2580, 4, rg.randrange(1, 5000))
    cpu.call(RECALC)


def _job(job):
    """One level's sequences, each on the level's RAM as the loader left it."""
    li, lv, seed = job
    rg = random.Random(seed * 100 + li)
    cpu = mipsrun.level_cpu(lv)
    level = R.move_level(cpu, lv)
    for k in range(200):
        cpu.wr(R.ACTOR_TABLE + R.ACTOR_STRIDE * k + 9, 1, 0)
    fresh = bytes(cpu.ram)
    solid = []
    for k in range(396):
        a = R.OBJECT_TABLE + R.OBJECT_STRIDE * k
        t = cpu.rd(a + 6, 2)
        if t != 0xFF and cpu.rd(a, 1) and (cpu.rd(R.OBJECT_TYPES + 24 * t + 4, 2) or cpu.rd(a + 3, 1) & 4):
            solid.append(a)
    fdat = TArc(objload.FDAT)
    st = {}
    log, spawned = [], []

    def rand(_c):
        st["next"] = (st["next"] * 0x41C64E6D + 0x3039) & 0xFFFFFFFF
        return (st["next"] >> 16) & 0x7FFF
    cpu.hooks[R.RAND] = rand
    cpu.hooks[mipsrun.PAD_READ] = lambda c: st["pad"]
    cpu.hooks[SOUND_PLAY_2D] = lambda c: log.append([c.r[4], c.r[5]]) or 0
    cpu.hooks[SOUND_PLAY_3D] = lambda c: 0
    cpu.hooks[SOUND_PLAY] = lambda c: 0
    cpu.hooks[EFFECT_SPAWN] = lambda c: spawned.append(_spawn_args(c)) or (
        EFFECT_SLOT if c.r[6] & 0xFF in (0x51, 0x52) else 0)
    cpu.hooks[OBJECT_INTERACT] = lambda c: 0
    cpu.hooks[PAUSE_MENU] = lambda c: 0
    loads = {a: (lambda c: 0) for a in WEAPON_STANDS if a not in cpu.hooks}
    out = []
    while len(out) < SEQUENCES:
        cpu.ram[:] = fresh
        if solid and rg.random() < 0.5:
            a = rg.choice(solid)
            x = R.s32(cpu.rd(a + 0x14, 4)) + rg.randrange(-0xA00, 0xA00)
            z = R.s32(cpu.rd(a + 0x1C, 4)) + rg.randrange(-0xA00, 0xA00)
        else:
            x, z = rg.randrange(0x1000, 0x27000), rg.randrange(0x1000, 0x27000)
        if not (0x800 <= x < 0x27800 and 0x800 <= z < 0x27800):
            continue
        cell = R.LEVEL_GRID + (z >> 11) * 800 + (x >> 11) * 10
        lay = rg.choice((0, 5))
        if cpu.rd(cell + lay + 3, 1) == 0xFF:
            continue
        y = -(cpu.rd(cell + lay + 1, 1) << 7) - rg.choice((0, 0, 0x180, 0x900, 0x1800))
        weapon = rg.choice(WEAPONS)
        if weapon != 0xFF:
            cpu.hooks.update(loads)          # the bank and the model it reads off the disc
            cpu.call(EQUIP_WEAPON, weapon)
            for a in loads:
                del cpu.hooks[a]
            if weapon in BOWS:               # its model where equip_weapon reads it to, as weapon.py bow_runs
                buf = cpu.rd(0x801B2598, 4)
                raw = fdat.raw(0x62 + weapon)
                cpu.ram[buf & 0x1FFFFF:(buf & 0x1FFFFF) + len(raw)] = raw
                cpu.call(MODEL_INSTALL, 0x20, buf)
        _strew(rg, cpu)
        for i in range(2):
            cpu.wr(ARROWS + i, 1, rg.choice((0, 1, 2, 9)))
        if weapon in BOWS and rg.random() < 0.3:         # the second bow takes the last of it
            cpu.wr(0x801B24FC, 2, rg.randrange(1, 8))
        for i, v in enumerate((x, y, z)):
            cpu.wr(R.PLAYER_POS + 4 * i, 4, v & 0xFFFFFFFF)
        for a, w, v in ((R.PLAYER_STATE, 1, 0), (R.PLAYER_LAYER, 2, lay), (0x801B25E8, 1, 0), (0x801B2656, 2, 0),
                        (0x801B2654, 2, 0), (0x801B2628, 2, 0), (0x801B2612, 2, rg.randrange(0x1000)),
                        (0x801B25A4, 2, 0xFFFF), (0x801B265C, 2, 0), (0x801B265E, 2, 0),
                        ):
            cpu.wr(a, w, v)
        kind = rg.choice((0, 0, 0, 0, 5, 0x10, 0x10, 0x12))
        cpu.wr(R.PLAYER_STATE, 1, kind)
        if kind in (0x10, 0x12):              # knocked back or stunned: the push, and the view thrown
            for i in range(3):
                cpu.wr(R.PLAYER_VELOCITY + 2 * i, 2, rg.randrange(-0x1C2, 0x1C3) if i != 1 else 1)
                cpu.wr(0x801B2674 + 2 * i, 2, rg.randrange(-0x100, 0x101))
        cpu.call(R.GRID_MARK, x, z, 0x320, 1)
        bind = [cpu.rd(BINDINGS + 2 * i, 2) for i in range(14)]
        st["next"] = rg.randrange(1 << 32)
        words = pad_script(rg, bind, FRAMES)
        block = bytes(cpu.rd(BLOCK + i, 1) for i in range(BLOCK_END - BLOCK))
        seq = {"level": li, "weapon": weapon, "seed": st["next"], "bind": bind, "block": block.hex(), "frames": []}
        if weapon in BOWS:
            seq["arrows"] = [cpu.rd(ARROWS + i, 1) for i in range(2)]
            slot = EFFECT_SLOT & 0x1FFFFF
            cpu.ram[slot:slot + 0x4C] = bytes(0x4C)
        try:
            for w in words:
                st["pad"] = w
                del log[:], spawned[:]
                cpu.call(PLAYER_CONTROLLER, limit=1_500_000)
                now = bytes(cpu.rd(BLOCK + i, 1) for i in range(BLOCK_END - BLOCK))
                seq["frames"].append([w, [v for i in range(len(now)) if now[i] != block[i] for v in (i, now[i])],
                                      [list(s) for s in log], list(spawned)])
                if weapon in BOWS:                       # what the bow leaves of its arrow, and how many are left
                    seq["frames"][-1].append([bytes(cpu.ram[slot:slot + 0x4C]).hex(),
                                              [cpu.rd(ARROWS + i, 1) for i in range(2)]])
                block = now
        except mipsrun.Stop as e:
            cpu.r[29] = mipsrun.STACK
            print(f"level {lv}: a sequence left at its frame {len(seq['frames'])}: {e}", file=sys.stderr)
            if len(seq["frames"]) < 10:
                continue
        out.append(seq)
    return level, out


def sequences(seed=0x9F2):
    with ProcessPoolExecutor(8) as pool:
        made = list(pool.map(_job, [(li, lv, seed) for li, lv in enumerate(LEVELS)]))
    return {"base": BLOCK, "levels": [m[0] for m in made], "sequences": [s for m in made for s in m[1]]}


def tally(d):
    """What the sequences went through: frames walked, turned, falling, a
    swing under way, running, the frames the HP moved, the states met."""
    n = {"frames": 0, "moved": 0, "falling": 0, "swinging": 0, "running": 0, "HP changed": 0}
    states = set()
    for s in d["sequences"]:
        b = bytearray.fromhex(s["block"])
        g = lambda a, w: int.from_bytes(b[a - BLOCK:a - BLOCK + w], "little")
        for _w, ch, *_rest in s["frames"]:
            was = (g(0x801B25F0, 4), g(0x801B25F8, 4)), g(0x801B24FC, 2)
            for i, v in zip(ch[::2], ch[1::2]):
                b[i] = v
            n["frames"] += 1
            n["moved"] += (g(0x801B25F0, 4), g(0x801B25F8, 4)) != was[0]
            n["HP changed"] += g(0x801B24FC, 2) != was[1]
            n["falling"] += g(0x801B25E8, 1) != 0
            n["swinging"] += g(0x801B25A4, 2) != 0xFFFF
            n["running"] += g(0x801B24F6, 2) != 0
            states.add(g(0x801B25E5, 1))
    return n, sorted(states)


def export(out_dir):
    path = os.path.join(out_dir, "playframes.json")
    with open(path, "w") as fh:
        json.dump(sequences(), fh, separators=(",", ":"))
    return path


if __name__ == "__main__":
    if "--export" in sys.argv:
        print(export(sys.argv[sys.argv.index("--export") + 1]))
    else:
        made = sequences()
        count, met = tally(made)
        print(f"{len(made['sequences'])} sequences of the game's own player_controller on {len(LEVELS)} levels: "
              + ", ".join(f"{v} {k}" for k, v in count.items()) + f"; states {', '.join(map(hex, met))}")
