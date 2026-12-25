#!/usr/bin/env python3
"""The world's whole frame, sequence after sequence: game_main's loop, the
game's own, against the port's.

    python3 tools/worldframe.py                              level 0's sequences, and what they went through
    python3 tools/worldframe.py --export DIR [LEVEL ...]     worldframes.json, for godot/framecheck.gd
                                [--seed N] [--sequences N] [--frames N]
                                [--only fight|spell|talk|use|creature|object]

tools/playframe.py runs the player's frame with no creature awake,
tools/actorframe.py the creatures' about a player on a path, and
tools/objectframe.py the objects' about one who stands. This runs what
game_main's loop runs (0x80014f24), in its order: light_table_reset,
object_interpreter, player_controller, actor_tick_driver, effect_driver,
level_overlay_tick, cutscene_step and light_table_step, over a level the
game's own loader, actor_table_build and entry 5 made, FRAMES frames at a
time. The player -- strewn as playframe's, a weapon in the hand and spells on
the buttons -- is put down by a creature, before an object USE has an arm for,
by an object with an arm or anywhere, or by one who talks, and a scripted pad walks, turns, strikes,
casts, shoots, runs and presses USE; what they strike dies and drops, what strikes
them does what it does.

Stood in for: rand (the port's rule from a seed), the sounds, PadRead, and
the menus -- a USE that would open the save's, a shop's, the sage's, the inn's
or the smith's (HOLDS) is not pressed, the frame run again without it, where a
thing taken, a page, a fountain or a conversation runs whole inside its own; and
a sequence ends where the level's code asks for a
scene, a warp or a page. level_load is not called:
nothing is asked of it. The models are the disc's, given to model_ptr as they
are asked for (_models), so the strikes' and the volleys' vertices are the
game's own.

A sequence carries what the port is given -- the player's block, the pack,
the table as it comes in -- and after every frame the bytes that changed in
the player's block, the object table, the creatures', the effects', the story
flags and the pack.
"""
import json
import os
import random
import sys
from concurrent.futures import ProcessPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import against                                                       # noqa: E402
import ai                                                            # noqa: E402
import anim                                                          # noqa: E402
import effects                                                       # noqa: E402
import level3d                                                       # noqa: E402
import mipsrun                                                       # noqa: E402
import movement                                                      # noqa: E402
import objectframe as O                                              # noqa: E402
import playframe as P                                                # noqa: E402
import objload                                                       # noqa: E402
import routines as R                                                 # noqa: E402
from tarc import TArc                                                # noqa: E402

LEVELS = (0,)
SEED, SEQUENCES, FRAMES = 0x3F1, 8, 60
LOOP = (0x800341E8, 0x80034180, O.INTERPRETER, P.PLAYER_CONTROLLER, 0x80052E5C, 0x8005BC50, None,
        0x8005EB20, 0x80061940, 0x80034300)
SPAWN_ANYWHERE, ACTOR_FRAMES = 0x801B24F2, 0x8018FAC8
MODEL_TABLE, MODEL_PTR, HEAP, HEAP_END = 0x801A92B0, 0x800405E8, 0x80120000, 0x8014F000
SOUNDS = (0x8001576C, 0x80015410, 0x80015790, 0x80015654, 0x80015688)
PACK = O.PACK
HOLDS = (0x8002008C, 0x80021114, 0x80021AAC, 0x8002200C, 0x80021D94)    # the menus of the save, the shop, the sage, the inn, the smith
GIVE, LOAD_ENTRY, SEQ_LOOKUP = 0x8005DB30, 0x800441D4, 0x800608EC      # run whole; the page shut at once; no speech
FLASH, RENDER_FRAME, UPLOADS = 0x8005D948, 0x800422B8, (0x80018CD0, 0x80015A48)
EXP, EXP_NEXT = 0x801B24E4, 0x801B24E8
BUTTONS = 0x801B265C
EFFECT_TICK, TICK_STACK, WALL = 0x800568BC, 0x2B8, 0x170      # its frame, and where in it a fire wall's offset is left
DROP_COUNTS = 0x8019839A             # how many the three rings of made things have had
ENTITY_TABLE = 0x8018C7E8
ONLY = {"fight": 0, "spell": 0, "talk": 0.4, "use": 0.5, "creature": 0.7, "object": 0.9}   # _job's ways to begin
ANSWER = O.CLASSES + (0x0D, 0x12, 0x16)      # objectframe's, a sign, the fountains
WARPED = 7                           # player_state while a pad or a scene has the player
WATCHED = {"player": (P.BLOCK, P.BLOCK_END - P.BLOCK), "objects": (O.TABLE, O.STRIDE * O.COUNT),
           "actors": (R.ACTOR_TABLE, R.ACTOR_STRIDE * 200), "effects": (effects.SLOTS, effects.STRIDE * effects.COUNT),
           "flags": (O.FLAGS, 128), "things": (PACK, 300)}


def _models(lv, cpu):
    """model_ptr's answers: the resident bank's as they stand, a creature's
    (0x80 and on) and an object's (0x100 and on) off the disc."""
    at = [HEAP]
    where = {}

    def model_ptr(c):
        m = c.r[4] & 0xFFFF
        if m >= 0x80 and m not in where:
            raw = anim.load(m - 0x80 if m < 0x100 else level3d.lift_model(m - 0x100, lv)).raw
            assert at[0] + len(raw) < HEAP_END, "no room for the models"
            where[m] = at[0]
            c.ram[at[0] & 0x1FFFFF:(at[0] & 0x1FFFFF) + len(raw)] = raw
            at[0] = at[0] + len(raw) + 3 & ~3
        c.wr(c.r[5], 4, where[m] if m >= 0x80 else c.rd(MODEL_TABLE + 4 * m, 4))
        return 0
    return model_ptr


def _says(cpu, a):
    """Whether the creature at a has a conversation, as script_interpreter looks."""
    if cpu.rd(a, 1) in (0xFF, 3, 4):
        return False
    at = cpu.rd(ENTITY_TABLE + 120 * cpu.rd(a + 2, 1) + 0x38, 4)
    return at >> 24 == 0x80 and cpu.rd(at, 1) == 0x70


def _at_them(cpu, bind, rg, magic=False):
    """A frame's word for a player after the nearest creature that is up:
    turned to it, walked at it, and ATTACK or ACTION tapped once it is near --
    ACTION alone, and from further off, for one who casts."""
    x, z, face = R.s32(cpu.rd(R.PLAYER_POS, 4)), R.s32(cpu.rd(R.PLAYER_POS + 8, 4)), cpu.rd(0x801B2612, 2)
    near = None
    for k in range(200):
        a = R.ACTOR_TABLE + R.ACTOR_STRIDE * k
        if cpu.rd(a, 1) == 0xFF or cpu.rd(a + 9, 1) != 1 or cpu.rd(a + 0xE, 1) == 3:
            continue
        dx, dz = R.s32(R.s32(cpu.rd(a + 0x2C, 4)) - x), R.s32(R.s32(cpu.rd(a + 0x34, 4)) - z)
        d = max(abs(dx), abs(dz)) - cpu.rd(a + 0x1C, 2)
        if near is None or d < near[0]:
            near = d, dx, dz
    if near is None or near[0] > 0x4000:
        return bind[P.FORWARD]
    off = (movement.vec_angle(near[1], near[2]) - face) & 0xFFF
    w = 0
    if 0x60 < off < 0xFA0:
        w |= bind[P.RIGHT if off < 0x800 else P.LEFT]
    if near[0] > 0x500 and (off < 0x300 or off > 0xD00):
        w |= bind[P.FORWARD]
    if rg.random() < (0.5 if near[0] < (0x2000 if magic else 0x900) else 0.12):
        w |= bind[P.ACTION if magic else rg.choice((P.ATTACK, P.ATTACK, P.ACTION))]
    return w


def _seen(cpu, k):
    a, n = WATCHED[k]
    return bytes(cpu.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + n])


def _job(job):
    lv, n, seed, most, only = job
    rg = random.Random((seed * 100 + lv) * 100 + n)
    cpu = mipsrun.level_cpu(lv)
    st = {"next": 1, "pad": 0, "held": [], "pages": [], "left": []}

    def rand(_c):
        st["next"] = (st["next"] * 0x41C64E6D + 0x3039) & 0xFFFFFFFF
        return (st["next"] >> 16) & 0x7FFF
    cpu.hooks[R.RAND] = rand
    for a in SOUNDS:
        cpu.hooks[a] = lambda c: 0
    inside = [0]                                # the pad's reads since a thing's flight began, 0 outside one

    def pad(_c):
        if not inside[0]:
            return st["pad"]
        inside[0] += 1
        return st["use"] if inside[0] % 60 == 0 else 0

    def give(c):
        ra, inside[0] = c.r[31], 1
        st["held"].append("thing")

        def done(c2):
            inside[0] = 0
            del c2.watch[ra]
        c.watch[ra] = done
    cpu.hooks[mipsrun.PAD_READ] = pad
    cpu.watch[GIVE] = give
    for a in (RENDER_FRAME,) + UPLOADS:
        cpu.hooks[a] = lambda c: 0
    cpu.hooks[SEQ_LOOKUP] = lambda c: 0xFFFFFFFF

    def page(c):
        """load_entry's one mark: USE in or out of the player's buttons by
        what shut it (0x80044300), or neither, a fade cut short."""
        word, was = rg.choice((st["use"], st["use"], 0x8000, 0)), c.rd(BUTTONS, 2)
        if word:
            c.wr(BUTTONS, 2, was | st["use"] if word & st["use"] else was & ~st["use"])
        st["held"].append("page")
        st["pages"].append(word)
        return 0
    cpu.hooks[LOAD_ENTRY] = page
    cpu.watch[FLASH] = lambda c: st["held"].append("light")

    def first_effect(c):
        """The three halfwords the frame's first effect finds left on the stack."""
        if not st["left"] and any(c.rd(R.ACTOR_TABLE + R.ACTOR_STRIDE * k, 1) != 0xFF
                                  and c.rd(R.ACTOR_TABLE + R.ACTOR_STRIDE * k + 9, 1) == 1 for k in range(200)):
            st["left"] = [R.s16(c.rd(c.r[29] - TICK_STACK + WALL + i, 2)) for i in (0, 2, 4)]
    cpu.watch[EFFECT_TICK] = first_effect
    cpu.hooks[MODEL_PTR] = _models(lv, cpu)
    cpu.call(O.RESET_STORY_FLAGS)
    cpu.wr(0x8018FAD4, 2, 0)
    O._in_hand(cpu, lv)
    for i in range(3):
        cpu.wr(R.PLAYER_POS + 4 * i, 4, 0)
    o = effects.SLOTS & 0x1FFFFF
    cpu.ram[o:o + effects.STRIDE * effects.COUNT] = bytes(effects.STRIDE * effects.COUNT)
    for k in range(effects.COUNT):
        cpu.ram[o + effects.STRIDE * k] = 0xFF
    O._creatures(cpu, lv)
    O._comes_in(cpu, lv)
    # the player: a weapon, what is worn, the skills and the meters, as playframe's
    weapon = rg.choice(P.WEAPONS)
    if weapon != 0xFF:
        loads = {a: (lambda c: 0) for a in P.WEAPON_STANDS if a not in cpu.hooks}
        cpu.hooks.update(loads)
        cpu.call(P.EQUIP_WEAPON, weapon)
        for a in loads:
            del cpu.hooks[a]
    if weapon in P.BOWS:                       # its model where equip_weapon reads it to, and a few arrows
        buf = cpu.rd(0x801B2598, 4)
        raw = TArc(objload.FDAT).raw(0x62 + weapon)
        cpu.ram[buf & 0x1FFFFF:(buf & 0x1FFFFF) + len(raw)] = raw
        cpu.call(P.MODEL_INSTALL, 0x20, buf)
        for i in range(2):
            cpu.wr(P.ARROWS + i, 1, rg.choice((0, 1, 2, 9)))
    P._strew(rg, cpu)
    # and now and then what a longer play has: a spell on each button and the MP
    # for it, a level an enemy away, or a blow away from death
    if only == "spell" or rg.random() < 0.6:
        for a in (0x801B25AB, 0x801B25AC):
            cpu.wr(a, 1, rg.randrange(0x20))
        for a in (0x801B24FE, 0x801B2500):
            cpu.wr(a, 2, 900)
    if rg.random() < 0.5:
        cpu.wr(EXP, 4, max(cpu.rd(EXP_NEXT, 4) - rg.randrange(1, 12), 0))
    if rg.random() < 0.15:
        cpu.wr(0x801B24FC, 2, rg.randrange(1, 12))
    if rg.random() < 0.4:                      # and a pack: the keys, and enough of a thing to have no room for more
        for i in range(150):
            if rg.random() < 0.4:
                cpu.wr(PACK + i, 1, rg.choice((1, 1, 2, 9, 99)))
    creatures = [k for k in range(200) if cpu.rd(R.ACTOR_TABLE + R.ACTOR_STRIDE * k, 1) in (0, 1, 2, 5)]
    working = [k for k in range(O.COUNT) if cpu.rd(O.TABLE + O.STRIDE * k + 4, 1) != 0xFF]
    answering = {}                             # by class, so that a level's many of one leave room for its few
    for k in range(O.COUNT):
        t = cpu.rd(O.TABLE + O.STRIDE * k + 6, 2)
        if t != 0xFF and cpu.rd(R.OBJECT_TYPES + 24 * t, 1) in ANSWER:
            answering.setdefault(cpu.rd(R.OBJECT_TYPES + 24 * t, 1), []).append(k)
    talkers = [k for k in range(200) if _says(cpu, R.ACTOR_TABLE + R.ACTOR_STRIDE * k)]
    how, face = rg.random() if only is None else ONLY[only], rg.randrange(0x1000)
    before = fight = talk = False
    if creatures and how < 0.4:                # face to face with one, and at it
        a = R.ACTOR_TABLE + R.ACTOR_STRIDE * rg.choice(creatures)
        x, y, z = (R.s32(cpu.rd(a + 0x2C + 4 * i, 4)) for i in range(3))
        far = cpu.rd(a + 0x1C, 2) + rg.randrange(0x340, 0x900)
        x, y, z = x - (movement.game_cos(face + 0x400) * far >> 12), y - 0x40, z - (movement.game_sin(face + 0x400) * far >> 12)
        face, fight = movement.vec_angle(R.s32(R.s32(cpu.rd(a + 0x2C, 4)) - x), R.s32(R.s32(cpu.rd(a + 0x34, 4)) - z)) & 0xFFF, True
    elif talkers and 0.4 <= how < 0.48:        # before one with something to say
        a = R.ACTOR_TABLE + R.ACTOR_STRIDE * rg.choice(talkers)
        x, y, z = (R.s32(cpu.rd(a + 0x2C + 4 * i, 4)) for i in range(3))
        far = cpu.rd(a + 0x1C, 2) + rg.randrange(0x330, 0x600)
        x, z = x - (movement.game_cos(face + 0x400) * far >> 12), z - (movement.game_sin(face + 0x400) * far >> 12)
        face, talk = movement.vec_angle(R.s32(R.s32(cpu.rd(a + 0x2C, 4)) - x), R.s32(R.s32(cpu.rd(a + 0x34, 4)) - z)) & 0xFFF, True
    elif answering and how < 0.6:
        (x, y, z), face = O._before(rg, cpu, rg.choice(answering[rg.choice(sorted(answering))]))
        before = True
    elif creatures and how < 0.85:
        a = R.ACTOR_TABLE + R.ACTOR_STRIDE * rg.choice(creatures)
        x, y, z = (R.s32(cpu.rd(a + 0x2C + 4 * i, 4)) for i in range(3))
        x, y, z = x + rg.randrange(-0x1000, 0x1000), y - 0x100, z + rg.randrange(-0x1000, 0x1000)
    elif working and how < 0.95:
        x, y, z = O._by(rg, cpu, rg.choice(working))
    else:
        x, y, z = rg.randrange(0x1000, 0x27000), -0x3000, rg.randrange(0x1000, 0x27000)
    x, z = min(max(x, 0x1000), 0x27000), min(max(z, 0x1000), 0x27000)
    for i, v in enumerate((x, y, z)):
        cpu.wr(R.PLAYER_POS + 4 * i, 4, v & 0xFFFFFFFF)
    for a, w, v in ((R.PLAYER_STATE, 1, 0), (R.PLAYER_LAYER, 2, rg.choice((0, 5))), (0x801B25E8, 1, 0),
                    (0x801B2656, 2, 0), (0x801B2654, 2, 0), (0x801B2628, 2, 0), (0x801B2612, 2, face),
                    (0x801B2608, 2, 0), (0x801B260A, 2, face), (0x801B260C, 2, 0), (0x801B2610, 2, 0),
                    (0x801B2614, 2, 0), (0x801AEC5E, 2, face), (0x801B25A4, 2, 0xFFFF), (0x801B265C, 2, 0),
                    (0x801B265E, 2, 0)):
        cpu.wr(a, w, v)
    cpu.call(R.GRID_MARK, x, z, 0x320, 1)
    bind = [cpu.rd(P.BINDINGS + 2 * i, 2) for i in range(14)]
    st["use"] = bind[P.USE]
    words = [w & ~bind[P.MAP] for w in P.pad_script(rg, bind, most)]
    if talk:                                   # USE, and again for the lines after
        words = [bind[P.USE] if f % 9 == 4 else 0 for f in range(most)]
    if before:                                 # stood still and USE pressed at once
        words[:5] = [0, bind[P.USE], bind[P.USE], 0, 0]
    st["next"] = rg.randrange(1 << 32)
    cpu.wr(ACTOR_FRAMES, 4, 0)
    anywhere = int(fight or talk) or rg.randrange(2)                 # 1 as a level has just come in, its every creature looked at
    cpu.wr(SPAWN_ANYWHERE, 1, anywhere)
    was = {k: _seen(cpu, k) for k in WATCHED}
    seq = {"level": lv, "weapon": weapon, "anywhere": anywhere, "seed": st["next"], "bind": bind, "block": was["player"].hex(),
           "speaker": cpu.rd(against.SCRIPT_SPEAKER, 1),
           "drops": [cpu.rd(DROP_COUNTS + 2 * i, 2) for i in range(3)],
           "table": was["objects"].hex(), "actors": was["actors"].hex(), "effects": was["effects"].hex(),
           "flags": was["flags"].hex(),
           "pack": bytes(cpu.ram[PACK & 0x1FFFFF:][:300]).hex(), "held": [], "frames": []}
    held, mute = [], False

    def frame(w):
        st["pad"] = w
        for a in LOOP:
            if a is None:
                cpu.wr(SPAWN_ANYWHERE, 1, 0)
            else:
                cpu.call(a, limit=3_000_000)
    try:
        for w in words:
            if fight:
                w = _at_them(cpu, bind, rg, only == "spell")
            mute = mute and w & bind[P.USE] != 0
            if mute:
                w &= ~bind[P.USE]
            if w & bind[P.USE]:
                keep, regs, scratch = (bytes(cpu.ram), st["next"]), list(cpu.r), bytes(cpu.scratch)
                for a in HOLDS:
                    cpu.hooks[a] = lambda c: held.append(1) or 0
                frame(w)
                for a in HOLDS:
                    del cpu.hooks[a]
                if held:                              # it would hold the world: not pressed, till let go
                    mute = True
                    cpu.ram[:], st["next"] = keep
                    cpu.r[:], cpu.scratch[:] = regs, scratch
                    del held[:], st["held"][:], st["pages"][:], st["left"][:]
                    inside[0] = 0
                    w &= ~bind[P.USE]
                    frame(w)
            else:
                frame(w)
            if cpu.rd(R.PLAYER_STATE, 1) == WARPED:       # a pad's or a scene's: the crossing's from here
                break
            now = {k: _seen(cpu, k) for k in WATCHED}
            seq["held"] += st["held"]
            pages, left, st["pages"], st["held"], st["left"] = st["pages"], st["left"], [], [], []
            seq["frames"].append([w, st["next"]] + [[v for i in range(len(now[k])) if now[k][i] != was[k][i]
                                                     for v in (i, now[k][i])] for k in WATCHED] + [pages, left])
            was = now
    except (mipsrun.Stop, AssertionError) as e:
        cpu.r[29] = mipsrun.STACK
        print(f"level {lv}: the sequence ends at frame {len(seq['frames'])}: {e}", file=sys.stderr)
    return seq


def sequences(levels=LEVELS, seed=SEED, count=SEQUENCES, most=FRAMES, only=None):
    jobs = [(lv, n, seed, most, only) for lv in levels for n in range(count)]
    with ProcessPoolExecutor(12) as pool:
        return {"player": P.BLOCK, "sequences": [s for s in pool.map(_job, jobs) if s["frames"]]}


def export(out, levels=LEVELS, seed=SEED, count=SEQUENCES, most=FRAMES, only=None):
    made = sequences(levels, seed, count, most, only)
    with open(os.path.join(out, "worldframes.json"), "w") as f:
        json.dump(made, f, separators=(",", ":"))
    return made


def tally(made):
    """What the sequences went through."""
    n = {"frames": 0, "with an effect": 0, "with a creature awake": 0, "the HP moved": 0, "USE pressed": 0,
         "a creature hurt": 0, "one dead": 0, "things taken": 0, "pages": 0, "lights": 0,
         "a flag moved": 0}
    for s in made["sequences"]:
        act = {}
        for k, name in (("things taken", "thing"), ("pages", "page"), ("lights", "light")):
            n[k] += s["held"].count(name)
        for f in s["frames"]:
            n["frames"] += 1
            n["a flag moved"] += bool(f[6])
            for i, v in zip(f[4][::2], f[4][1::2]):
                if i % R.ACTOR_STRIDE == 9:
                    act[i // R.ACTOR_STRIDE] = v
            n["with a creature awake"] += 1 in act.values()
            n["with an effect"] += bool(f[5])
            hurt = [i // R.ACTOR_STRIDE for i in f[4][::2] if i % R.ACTOR_STRIDE == 0x1A]
            n["a creature hurt"] += any(act.get(k) == 1 for k in hurt)
            n["one dead"] += any(i % R.ACTOR_STRIDE == 0xE and v == 3 for i, v in zip(f[4][::2], f[4][1::2]))
            n["USE pressed"] += f[0] & s["bind"][P.USE] != 0
            n["the HP moved"] += any(i in (0x1C, 0x1D) for i in f[2][::2])
    return n


def main(argv):
    out, levels, only, got = None, [], None, {"--seed": SEED, "--sequences": SEQUENCES, "--frames": FRAMES}
    it = iter(argv)
    for a in it:
        if a == "--export":
            out = next(it)
        elif a == "--only":
            only = next(it)
        elif a in got:
            got[a] = int(next(it), 0)
        else:
            levels.append(int(a))
    levels = levels or LEVELS
    asked = levels, got["--seed"], got["--sequences"], got["--frames"], only
    made = export(out, *asked) if out else sequences(*asked)
    print(f"{len(made['sequences'])} sequences of the game's own loop over levels {', '.join(map(str, levels))}: "
          + ", ".join(f"{v} {k}" for k, v in tally(made).items()))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
