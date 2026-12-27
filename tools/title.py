#!/usr/bin/env python3
"""The title's menu, OPEN.EXE's: the two entries' pulse and the fade a choice
ends in, read whole and held to OPEN.EXE's own code.

    python3 tools/title.py --check      the model against OPEN.EXE's own
    python3 tools/title.py --export DIR title.json, for godot/selftest.gd

**`title_layer_c`** (`open:0x80012ea0`) draws NEW and CONTINUE out of the
text page, each through one POLY_FT4 whose colour modulates the texture
(0x80 is the texture as it is), added to the screen (`GetTPage(0, 1, ...)`,
the semi-transparency on). Its argument says which is lit, and it keeps a
pulse at gp+0x14 and its direction at gp+0x18:

    3     the pulse and its direction 0, nothing drawn, the answer 0
    4     the pulse put at 0x38 -- both entries dim
    else  rising, the pulse 4 up, and turning at 0x80; falling, 4 down while
          it is 0x39 or more, and at the bottom turning up again with the
          answer 1 -- a whole pulse done
    NEW is 0x38 when the argument is 1, else the pulse; CONTINUE 0x38 when
    it is 0, else the pulse -- so 2 pulses both, as the title's fade-in asks

and every primitive goes through `sub_8001333c`, which takes the fade at
gp+0xa4 off each of its three colour bytes, held at 0.

**`title_confirm_fade`** (`open:0x800123cc`), when a choice is made or the
title times out: 48 frames, the fade 0, 2 .. 0x5e, the three layers drawn
each frame -- the entries with the choice for the first 17 (fade up to
0x20), then with 4 -- and after each of the first 22 frames the CD's volume
(`sub_8002607c(0, v, v)`) at 0x7f, 0x79 .. 1, six down a frame; then the
volume 0 and `sub_8001b2a4(9)`, CdControl's pause.

`open_main` (`open:0x80011e14`) around them: the fade-in draws the entries
with 2; when there are saves the cursor starts on CONTINUE (1); the menu
asks `title_layer_c` with the choice every frame; the title's clock, counted
from the fade-in's first frame, at 0x178 ends in the same fade and then
`title_layer_c(3)`.

**The menu's sounds.** `title_menu` (`open:0x800131ac`) reads the pad
(`PadRead(1)`) against the word it kept last time (gp+0x1c, nothing else
writes it): a new press of CIRCLE, CROSS or START -- each button on its own,
so CROSS goes down under a held CIRCLE -- is `play_sound(note 0x3a, 0x70,
0x70)` and the answer 1; of UP or DOWN `play_sound(0x5a, 0x50, 0x50)`,
and the choice flipped only when there are saves (the sound either way);
then the word kept. `play_sound` (`open:0x8001362c`) is `SsUtKeyOn(vab,
program, tone, note, 0, left, right)` -- each a halfword's sign -- and
libsnd's tick at once, since OPEN.EXE ticks it nowhere else; nothing when
the program, the tone and the note are all 0. The bank is OP.D's VAB at
+0x1f240, which `sub_800126ac` opens with `SsVabOpenHead(-1)` after
`init_sound`: vab 0, its addresses from SpuMalloc's first block, SPU
0x1010, then the body sent (`SsVabTransBody`) and waited for. OPEN.EXE's
SsUtKeyOn and snd_tick are GAME.EXE's instruction for instruction, and its
pitch table too.

**Held to OPEN.EXE's own** (`layer_check`, `confirm_check`, `menu_check`,
`play_check`, `bank_check`): its own `title_layer_c` over runs of random
arguments from a strewn pulse, direction and fade, the primitives it adds
caught at `sub_8001a2d0` (AddPrim) with their colours, and the answer; its
own `title_confirm_fade` with the layers and the sound stood in for and
logged; its own `title_menu` over strewn pad words, words kept, choices and
save counts, `play_sound` stood in for; its own `play_sound` over strewn
arguments, SsUtKeyOn and the tick stood in for; and its own `init_sound`
and `sub_800126ac` over the disc's OP.D, what is the console's stood in for.

**`open_main` whole** (`main_runs`): from its entry to its return, a word of
the pad for each wait, the card asked anew each time, the movies a few frames
long. What the program does between two waits is a step; the self-test runs
godot/opening.gd's beside it, step by step. And its two card routines over
cards of every kind (`card_runs`), for godot/card.gd's count of the saves.
"""
import json
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

GP = 0x800403F4                     # lui/addiu at OPEN.EXE's entry (0x800136c8)
LAYER_A, LAYER_B, LAYER_C = 0x8001279C, 0x80012B0C, 0x80012EA0
CONFIRM = 0x800123CC
PULSE, FALLING, FADE, PRIM_PTR = GP + 0x14, GP + 0x18, GP + 0xA4, GP + 0xA8
ADD_PRIM, PRIM_INIT, TPAGE, SEMI = 0x8001A2D0, 0x8001A438, 0x8001A0A8, 0x8001A384
FRAME_BEGIN, FRAME_END = 0x800133C8, 0x80013418
CD_VOLUME, CD_CONTROL = 0x8002607C, 0x8001B2A4
PRIM = 0x80100000                   # where a run's primitive is put
DIM, TOP, STEP = 0x38, 0x80, 4
CONFIRM_FRAMES, CONFIRM_LIT = 48, 0x20
# the menu's sounds
TITLE_MENU, PLAY_SOUND, PAD_READ = 0x800131AC, 0x8001362C, 0x8001F9F0
UT_KEY_ON, SND_TICK = 0x80024E58, 0x8002624C   # GAME.EXE's SsUtKeyOn and snd_tick, linked again
INIT_SOUND, OPEN_BANK, TIM_UPLOAD = 0x80012644, 0x800126AC, 0x800135BC
VSYNC, DRAW_SYNC = 0x8001FE6C, 0x80016168
TRANS_BODY, TRANS_DONE = 0x80025FB4, 0x80026224  # SsVabTransBody, SsVabTransCompleted
PAD_PREV, VAB_ID, VAB_HEAD, OPD_PTR = GP + 0x1C, GP + 0x94, GP + 0x98, GP + 0xA0
CHOICE_AT = 0x801FF000              # open_main's choice word, for a run of title_menu
OPD_AT = 0x80100000                 # where a run puts OP.D (heap_init's heap)
HEAD_BYTES = 0xC20                  # the bank's header: one program's tones and the sizes
SPU_FIRST = 0x1010                  # SpuMalloc's first block: where SsVabOpenHead(-1) lays it


def layer_c(st, arg):
    """title_layer_c on the state {pulse, falling}: ([NEW, CONTINUE]'s
    colours, before the fade, or None when nothing is drawn; the answer)."""
    if arg == 3:
        st["pulse"], st["falling"] = 0, 0
        return None, 0
    done = 0
    if arg == 4:
        st["pulse"] = DIM
    elif not st["falling"]:
        st["pulse"] += STEP
        if st["pulse"] >= TOP:
            st["falling"] = 1
    elif st["pulse"] >= DIM + 1:
        st["pulse"] -= STEP
    else:
        st["falling"] = 0
        done = 1
    p = st["pulse"] & 0xFF
    return [DIM if arg == 1 else p, DIM if arg == 0 else p], done


def faded(colour, fade):
    """sub_8001333c's fade: off the colour, held at 0; none when it is 0."""
    return colour if fade == 0 else max(colour - fade, 0)


def confirm(choice):
    """title_confirm_fade(choice): [(the fade, the entries' argument, the
    volume after the frame or None)] for its 48 frames."""
    out = []
    lit, s1 = choice, 0
    for i in range(CONFIRM_FRAMES):
        fade = 2 * i
        vol = 0x7F - s1 if s1 < 0x7F else None
        out.append((fade, lit, vol))
        if fade == CONFIRM_LIT:
            lit = 4
        s1 += 6
    return out


# title_layer_a and title_layer_b: each a level and a hold flag in gp
# (a: gp+4 and gp+8; b: gp+0xc and gp+0x10). The argument: 2 zeroes both and
# draws nothing, the answer 0; 1 sets the hold and the level 0x60, then as
# any other: not holding, the level 4 up, and at its peak (a 0x90, b 0x80)
# the hold set; holding, 4 down while above 0x60, else the answer 1. Then the
# primitives, the level as it stands after the step. [colour, x0, y0, x3, y3,
# u0, v0, u3, v3, clut, semi] each, the colour before the fade; the page is
# GetTPage's, a's art (1, 0, 0x280, 0), its logos (1, 1, 0x280, 0x100), b's
# strips (0, 1, 0x380, 0).
A_LEVEL, A_HOLD, B_LEVEL, B_HOLD = GP + 4, GP + 8, GP + 0xC, GP + 0x10
LAYER_REST, A_PEAK, B_PEAK = 0x60, 0x90, 0x80
ART_COLOUR = 0x40
A_PRIMS = [[None, 0, 0, 0x280, 0xF0, 0, 0, 0xFF, 0xF0, 0x7800, 0],          # the art, at 0x40
           [0, 0x40, 0x2C, 0x140, 0x85, 0, 0, 0xFF, 0x59, 0x7840, 1],         # KING'S
           [0, 0x140, 0x2C, 0x240, 0x85, 0, 0x80, 0xFF, 0xD9, 0x7880, 1]]     # FIELD II
B_PRIMS = [[0, 0x7C, 0x9A, 0x17B, 0xA6, 0, 0, 0xFF, 0x0C, 0x7D00, 1],
           [0, 0x7C, 0xA8, 0x17B, 0xB4, 0, 0x18, 0xFF, 0x24, 0x7D00, 1],
           [0, 0x17C, 0xA8, 0x20C, 0xB4, 0, 0x28, 0x90, 0x34, 0x7D00, 1]]


def layer_ab(st, which, arg):
    """title_layer_a (which "a") or _b on the state {level, hold}: ([prims,
    each [colour before the fade, x0, y0, x3, y3, u0, v0, u3, v3, clut,
    semi]], the answer)."""
    if arg == 2:
        st["level"], st["hold"] = 0, 0
        return [], 0
    if arg == 1:
        st["hold"], st["level"] = 1, LAYER_REST
    done = 0
    if not st["hold"]:
        st["level"] += STEP
        if st["level"] >= (A_PEAK if which == "a" else B_PEAK):
            st["hold"] = 1
    elif st["level"] >= LAYER_REST + 1:
        st["level"] -= STEP
    else:
        done = 1
    lv = st["level"] & 0xFF
    prims = []
    for p in (A_PRIMS if which == "a" else B_PRIMS):
        q = list(p)
        q[0] = ART_COLOUR if p[0] is None else lv
        prims.append(q)
    return prims, done


# --- against OPEN.EXE's own ---------------------------------------------------------

def _cpu():
    import mips
    import mipsrun
    e = mips.load("open")
    ram = bytearray(0x200000)
    o = e.base & 0x1FFFFF
    ram[o:o + e.size] = e.bytes(e.base, e.size)
    cpu = mipsrun.CPU(ram)
    cpu.r[28] = GP
    return cpu


def layer_runs(n=200, steps=12, seed=0x7171):
    """`n` runs of OPEN.EXE's own title_layer_c, each `steps` calls from a
    strewn pulse, direction and fade: [{start, args, frames: [[colours drawn
    after the fade], answer, pulse, falling]}]."""
    rng = random.Random(seed)
    out = []
    for _ in range(n):
        cpu = _cpu()
        start = {"pulse": rng.choice((0, DIM, TOP, rng.randrange(0x30, 0x90), rng.randrange(256))),
                 "falling": rng.choice((0, 1)),
                 "fade": rng.choice((0, 0, rng.randrange(0x60), rng.randrange(256)))}
        cpu.wr(PULSE, 4, start["pulse"])
        cpu.wr(FALLING, 4, start["falling"])
        cpu.wr(FADE, 1, start["fade"])
        cpu.wr(PRIM_PTR, 4, PRIM)
        drawn = []
        # the primitive AddPrim is handed (sub_8001333c moves gp+0xa8 on
        # by 0x28 after each)
        cpu.hooks[ADD_PRIM] = lambda c: drawn.append(
            [c.rd(c.r[5] + 4, 1), c.rd(c.r[5] + 5, 1), c.rd(c.r[5] + 6, 1)]) or 0
        for a in (PRIM_INIT, TPAGE, SEMI):
            cpu.hooks[a] = lambda c: 0
        args = [rng.choice((0, 1, 2, 2, 3, 4, rng.randrange(256))) for _ in range(steps)]
        frames = []
        for arg in args:
            drawn.clear()
            ret = cpu.call(LAYER_C, arg)
            frames.append([[list(d) for d in drawn], ret & 0xFFFFFFFF,
                           cpu.rd(PULSE, 4), cpu.rd(FALLING, 4)])
        out.append({"start": start, "args": args, "frames": frames})
    return out


def layer_check(out=sys.stdout):
    runs = layer_runs()
    ok = calls = 0
    first = None
    for r in runs:
        st = {"pulse": r["start"]["pulse"], "falling": r["start"]["falling"]}
        fade = r["start"]["fade"]
        good = True
        for arg, (drawn, ret, pulse, falling) in zip(r["args"], r["frames"]):
            calls += 1
            cols, done = layer_c(st, arg)
            want = [] if cols is None else [[faded(c, fade)] * 3 for c in cols]
            if (want, done, st["pulse"] & 0xFFFFFFFF, st["falling"]) != (drawn, ret, pulse, falling):
                good = False
                if first is None:
                    first = (f"from {r['start']} arg {arg}: the game drew {drawn}, answered "
                             f"{ret}, left {pulse:#x} {falling}; the model {want} {done} "
                             f"{st['pulse']:#x} {st['falling']}")
                break
        ok += good
    print(f"  title_layer_c, OPEN.EXE's own: {ok} of {len(runs)} runs of 12 calls ({calls} "
          f"calls) -- the two entries' colours after the fade, the answer, the pulse and its "
          f"direction", file=out)
    if first:
        print(f"    first difference: {first}", file=out)
    return ok == len(runs)


def ab_runs(n=200, steps=60, seed=0x7172):
    """`n` runs of OPEN.EXE's own title_layer_a and title_layer_b, each
    `steps` calls of one of them from a strewn level, hold and fade, the
    arguments 0 mostly, as open_main gives them: [{which, start, args,
    frames: [[prims drawn, each [r, g, b, x0, y0, x3, y3, u0, v0, u3, v3,
    clut, semi]], answer, level, hold]}]. AddPrim is caught; SetPolyFT4,
    GetTPage and SetSemiTrans run as they are."""
    rng = random.Random(seed)
    out = []
    for i in range(n):
        which = "a" if i % 2 == 0 else "b"
        lvl, hold = (A_LEVEL, A_HOLD) if which == "a" else (B_LEVEL, B_HOLD)
        cpu = _cpu()
        start = {"level": rng.choice((0, 0, LAYER_REST, 0x8C, 0x90, 0x94, 0x7C, 0x80,
                                      rng.randrange(0x100))),
                 "hold": rng.choice((0, 0, 1)),
                 "fade": rng.choice((0, 0, 0, rng.randrange(0x40), rng.randrange(256)))}
        cpu.wr(lvl, 4, start["level"])
        cpu.wr(hold, 4, start["hold"])
        cpu.wr(FADE, 1, start["fade"])
        cpu.wr(PRIM_PTR, 4, PRIM)
        drawn = []

        def caught(c, drawn=drawn):
            a = c.r[5]
            h = lambda o: c.rd(a + o, 2)
            b = lambda o: c.rd(a + o, 1)
            drawn.append([b(4), b(5), b(6), h(8), h(0xA), h(0x20), h(0x22), b(0xC), b(0xD),
                          b(0x24), b(0x25), h(0xE), (b(7) >> 1) & 1, h(0x16)])
            return 0
        cpu.hooks[ADD_PRIM] = caught
        # as open_main asks: now and then reset (2), a run of 0s -- the
        # fade-in, up to the peak and down -- then 1s and anything
        args = ([2] if rng.randrange(4) else []) + [0] * rng.randrange(20, 56)
        args += [rng.choice((0, 0, 1, 1, 2, rng.randrange(256))) for _ in range(steps - len(args))]
        frames = []
        for arg in args:
            drawn.clear()
            ret = cpu.call(LAYER_A if which == "a" else LAYER_B, arg)
            frames.append([[list(d) for d in drawn], ret & 0xFFFFFFFF,
                           cpu.rd(lvl, 4), cpu.rd(hold, 4)])
        out.append({"which": which, "start": start, "args": args, "frames": frames})
    return out


def ab_want(prims, fade):
    """The model's primitives as ab_runs catches them: the colour after the
    fade three times, the rest as they are (the page aside)."""
    return [[faded(p[0], fade)] * 3 + p[1:] for p in prims]


def ab_check(out=sys.stdout):
    runs = ab_runs()
    ok = calls = 0
    first = None
    for r in runs:
        st = {"level": r["start"]["level"], "hold": r["start"]["hold"]}
        fade = r["start"]["fade"]
        good = True
        for arg, (drawn, ret, level, hold) in zip(r["args"], r["frames"]):
            calls += 1
            prims, done = layer_ab(st, r["which"], arg)
            got = [d[:13] for d in drawn]
            if (ab_want(prims, fade), done, st["level"] & 0xFFFFFFFF, st["hold"]) != \
                    (got, ret, level, hold):
                good = False
                if first is None:
                    first = (f"layer {r['which']} from {r['start']} arg {arg}: the game drew "
                             f"{got}, answered {ret}, left {level:#x} {hold}; the model "
                             f"{ab_want(prims, fade)} {done} {st['level']:#x} {st['hold']}")
                break
        ok += good
    print(f"  title_layer_a and title_layer_b, OPEN.EXE's own: {ok} of {len(runs)} runs of 60 "
          f"calls ({calls} calls) -- every primitive's colour after the fade, place, UVs, "
          f"CLUT and semi-transparency, the answer, the level and the hold", file=out)
    if first:
        print(f"    first difference: {first}", file=out)
    return ok == len(runs)


def confirm_runs():
    """OPEN.EXE's own title_confirm_fade for each choice: the frames, the
    layers' arguments, the fade each saw, the volumes and the pause."""
    out = []
    for choice in (0, 1, 2, 4):
        cpu = _cpu()
        log = []
        frames = [0]
        cpu.hooks[FRAME_BEGIN] = lambda c: 0
        cpu.hooks[FRAME_END] = lambda c: frames.__setitem__(0, frames[0] + 1) or 0
        cpu.hooks[LAYER_A] = lambda c: log.append(["a", c.r[4], c.rd(FADE, 1)]) or 0
        cpu.hooks[LAYER_B] = lambda c: log.append(["b", c.r[4], c.rd(FADE, 1)]) or 0
        cpu.hooks[LAYER_C] = lambda c: log.append(["c", c.r[4], c.rd(FADE, 1)]) or 0
        cpu.hooks[CD_VOLUME] = lambda c: log.append(["volume", c.r[4], c.r[5], c.r[6]]) or 0
        cpu.hooks[CD_CONTROL] = lambda c: log.append(["cd", c.r[4]]) or 0
        cpu.call(CONFIRM, choice)
        out.append({"choice": choice, "frames": frames[0], "log": log})
    return out


def confirm_log(choice):
    """The model's log of title_confirm_fade, in confirm_runs' form."""
    log = []
    for fade, lit, vol in confirm(choice):
        log += [["a", 1, fade & 0xFF], ["b", 1, fade & 0xFF], ["c", lit, fade & 0xFF]]
        if vol is not None:
            log.append(["volume", 0, vol, vol])
    return log + [["volume", 0, 0, 0], ["cd", 9]]


def confirm_check(out=sys.stdout):
    runs = confirm_runs()
    ok = 0
    first = None
    for r in runs:
        good = r["frames"] == CONFIRM_FRAMES and r["log"] == confirm_log(r["choice"])
        ok += good
        if not good and first is None:
            first = f"choice {r['choice']}: {r['frames']} frames, {r['log'][:8]}"
    print(f"  title_confirm_fade, OPEN.EXE's own: {ok} of {len(runs)} choices -- 48 frames, "
          f"the layers' arguments and the fade each frame, the 22 volumes and the pause",
          file=out)
    if first:
        print(f"    first difference: {first}", file=out)
    return ok == len(runs)


# --- the menu's sounds ---------------------------------------------------------------

def _s32(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def _s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def menu(st, now, saves):
    """title_menu: [the answer, play_sound's calls as [program, tone, note,
    left, right]]; st's choice and the word kept (prev) changed as it
    leaves them. A press is new when down now and not in the word kept, each
    button on its own."""
    prev = st["prev"]

    def fresh(b):
        return bool(now & b) and not prev & b
    ret, sounds = 0, []
    if fresh(0x20) or fresh(0x40) or fresh(0x800):
        sounds.append([0, 0, 0x3A, 0x70, 0x70])
        ret = 1
    if fresh(0x1000) or fresh(0x4000):
        sounds.append([0, 0, 0x5A, 0x50, 0x50])
        if saves:
            st["choice"] = 1 if st["choice"] == 0 else 0
    st["prev"] = now
    return [ret, sounds]


def play(args):
    """play_sound: the calls it makes, [["key_on", vab, program, tone, note,
    0, left, right], ["tick"]] -- each a halfword's sign -- or none when the
    program, the tone and the note are all 0."""
    vab, prog, tone, note, left, right = args
    if not (prog & 0xFFFF or tone & 0xFFFF or note & 0xFFFF):
        return []
    return [["key_on", _s16(vab), _s16(prog), _s16(tone), _s16(note), 0, _s16(left), _s16(right)],
            ["tick"]]


def _strew_word(rng):
    w = 0
    for b in (0x20, 0x40, 0x800, 0x1000, 0x4000, 0x10, 0x80, 0x2000, 0x8000, 0x100, 0x1, 0x8):
        if rng.random() < 0.3:
            w |= b
    if rng.random() < 0.1:
        w = rng.randrange(0x100000000)            # the second pad's half too
    return w


def menu_runs(n=400, seed=0x7173):
    """`n` calls of OPEN.EXE's own title_menu, PadRead and play_sound stood
    in for, each from a strewn pad word, the word kept (gp+0x1c), the
    choice, the save count and the bank's id (gp+0x94): the answer, the
    choice and the word it left, and play_sound's calls as [vab, program,
    tone, note, left, right]."""
    rng = random.Random(seed)
    cpu = _cpu()
    word = [0]
    sounds = []
    cpu.hooks[PAD_READ] = lambda c: word[0]
    cpu.hooks[PLAY_SOUND] = lambda c: sounds.append(
        [_s32(c.r[4]), c.r[5], c.r[6], c.r[7], c.rd(c.r[29] + 0x10, 4),
         c.rd(c.r[29] + 0x14, 4)]) or 0
    out = []
    for _ in range(n):
        now, prev = _strew_word(rng), _strew_word(rng)
        if rng.random() < 0.2:
            prev = now                            # held, nothing new
        choice = rng.choice((0, 1, 0, 1, 2, 0xFFFFFFFF))
        saves = rng.choice((0, 1, 2, 3, 15))
        vab = rng.choice((0, 0, 0, 0xFFFF))
        word[0] = now
        cpu.wr(PAD_PREV, 4, prev)
        cpu.wr(VAB_ID, 2, vab)
        cpu.wr(CHOICE_AT, 4, choice)
        sounds.clear()
        ret = cpu.call(TITLE_MENU, CHOICE_AT, saves)
        out.append({"now": now, "prev": prev, "choice": choice, "saves": saves, "vab": vab,
                    "answer": ret & 0xFFFFFFFF, "choice_after": cpu.rd(CHOICE_AT, 4),
                    "prev_after": cpu.rd(PAD_PREV, 4), "sounds": [list(s) for s in sounds]})
    return out


def menu_check(out=sys.stdout):
    runs = menu_runs()
    ok = 0
    first = None
    heard = 0
    for r in runs:
        st = {"choice": r["choice"], "prev": r["prev"]}
        ret, sounds = menu(st, r["now"], r["saves"])
        want = [[_s16(r["vab"])] + s for s in sounds]
        good = (ret == r["answer"] and st["choice"] == r["choice_after"]
                and st["prev"] == r["prev_after"] and want == r["sounds"])
        ok += good
        heard += len(r["sounds"])
        if not good and first is None:
            first = (f"now {r['now']:#x} prev {r['prev']:#x} choice {r['choice']} saves "
                     f"{r['saves']}: OPEN.EXE {r['answer']} {r['choice_after']} {r['sounds']}, "
                     f"the model {ret} {st['choice']} {want}")
    print(f"  title_menu, OPEN.EXE's own: {ok} of {len(runs)} calls ({heard} sounds) -- the "
          f"answer, the choice, the word kept and play_sound's calls", file=out)
    if first:
        print(f"    first difference: {first}", file=out)
    return ok == len(runs)


def play_runs(n=300, seed=0x7174):
    """`n` calls of OPEN.EXE's own play_sound, SsUtKeyOn and snd_tick stood
    in for: the six arguments strewn -- zeros, a zero halfword under other
    bits, the small and the whole word -- and the calls it made."""
    rng = random.Random(seed)
    cpu = _cpu()
    log = []
    cpu.hooks[UT_KEY_ON] = lambda c: log.append(
        ["key_on", _s32(c.r[4]), _s32(c.r[5]), _s32(c.r[6]), _s32(c.r[7]),
         _s32(c.rd(c.r[29] + 0x10, 4)), _s32(c.rd(c.r[29] + 0x14, 4)),
         _s32(c.rd(c.r[29] + 0x18, 4))]) or 0
    cpu.hooks[SND_TICK] = lambda c: log.append(["tick"]) or 0

    def v():
        r = rng.random()
        if r < 0.35:
            return 0
        if r < 0.45:
            return rng.choice((0x10000, 0x20000, 0xFFFF0000))
        if r < 0.7:
            return rng.randrange(0x80)
        return rng.randrange(0x100000000)
    out = []
    for _ in range(n):
        args = [v() for _ in range(6)]
        log.clear()
        cpu.call(PLAY_SOUND, *args)
        out.append({"args": args, "calls": [list(x) for x in log]})
    return out


def play_check(out=sys.stdout):
    runs = play_runs()
    ok = sum(1 for r in runs if play(r["args"]) == r["calls"])
    keyed = sum(1 for r in runs if r["calls"])
    first = next((f"{[hex(a) for a in r['args']]}: OPEN.EXE {r['calls']}, the model "
                  f"{play(r['args'])}" for r in runs if play(r["args"]) != r["calls"]), None)
    print(f"  play_sound, OPEN.EXE's own: {ok} of {len(runs)} calls ({keyed} keyed on) -- "
          f"SsUtKeyOn's arguments and the tick after it, or neither", file=out)
    if first:
        print(f"    first difference: {first}", file=out)
    return ok == len(runs)


def bank_run():
    """OPEN.EXE's own init_sound, then sub_800126ac over OP.D as
    load_opening_data leaves it (the whole file at gp+0xa0): the vab id it
    keeps (gp+0x94), where the header is (gp+0x98) and its bytes as
    SsVabOpenHead(-1) leaves them, and the calls that send the body. What
    is the console's -- the BIOS, the critical sections, VSync, DrawSync,
    the TIMs' upload, the DMA that SsVabTransBody starts and
    SsVabTransCompleted waits for -- stood in for."""
    import psxiso
    import str as strmod
    import mips
    disc = psxiso.Disc(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..",
                                    "emu", "kf2.img"))
    lba, size = strmod.find(disc, "/OP/OP.D")
    opd = disc.read(lba, size)
    cpu = _cpu()
    e = mips.load("open")
    for a in range(e.base, e.base + e.size, 4):   # EnterCriticalSection, ExitCriticalSection
        if cpu.rd(a, 4) == 0x0000000C:
            cpu.wr(a, 4, 0)
    for v in (0xA0, 0xB0, 0xC0):
        cpu.hooks[v] = lambda c: 0
    calls = []
    cpu.hooks[VSYNC] = lambda c: 0
    cpu.hooks[DRAW_SYNC] = lambda c: 0
    cpu.hooks[TIM_UPLOAD] = lambda c: calls.append(["tims", c.r[4]]) or 0
    cpu.hooks[TRANS_BODY] = lambda c: calls.append(["body", c.r[4], _s32(c.r[5])]) or c.r[5]
    cpu.hooks[TRANS_DONE] = lambda c: calls.append(["completed", c.r[4]]) or 1
    cpu.call(INIT_SOUND, limit=5_000_000)
    for i, x in enumerate(opd):
        cpu.wr(OPD_AT + i, 1, x)
    cpu.wr(OPD_PTR, 4, OPD_AT)
    cpu.call(OPEN_BANK, limit=5_000_000)
    at = cpu.rd(VAB_HEAD, 4)
    return {"id": _s16(cpu.rd(VAB_ID, 2)), "head_at": at - OPD_AT,
            "head": [cpu.rd(at + i, 1) for i in range(HEAD_BYTES)], "calls": calls,
            "disc": list(opd[at - OPD_AT:at - OPD_AT + HEAD_BYTES])}


def bank_check(out=sys.stdout):
    """The bank as OPEN.EXE's own code opens it: the header at OP.D +
    0x1f240, vab 0, the body sent to it and waited for; and the addresses it
    lays out in the program rows, the SPU's from SPU_FIRST."""
    import struct
    r = bank_run()
    head, disc = bytes(r["head"]), bytes(r["disc"])
    # the header's own sample sizes, << 3: where each sample ends from SPU_FIRST
    ps = struct.unpack_from("<H", disc, 0x12)[0]
    vs = disc[0x16]
    sizes_at = 0x20 + 16 * 0x80 + 512 * ps
    want = bytearray(disc)
    total, k = 0, 0
    for i in range(0x80):
        struct.pack_into("<I", want, 0x20 + 16 * i + 8, k)
        if disc[0x20 + 16 * i]:
            k += 1
    for j in range(vs + 1):
        total += struct.unpack_from("<H", disc, sizes_at + 2 * j)[0] << 3
        struct.pack_into("<H", want, 0x20 + 16 * (j >> 1) + (0xE if j & 1 else 0xC),
                         ((SPU_FIRST + total) >> 3) & 0xFFFF)
    good = (r["id"] == 0 and r["head_at"] == 0x1F240 and head == bytes(want)
            and r["calls"] == [["tims", OPD_AT], ["body", OPD_AT + 0x1F240 + HEAD_BYTES, 0],
                               ["completed", 1]])
    print(f"  the menu's bank, OPEN.EXE's own init_sound and sub_800126ac: vab {r['id']}, the "
          f"header at OP.D + {r['head_at']:#x}, its addresses from SPU {SPU_FIRST:#x} "
          f"({'as' if head == bytes(want) else 'not as'} SpuMalloc's first block lays them), "
          f"the body sent and waited for -- {'held' if good else 'NOT held'}", file=out)
    if not good:
        print(f"    first difference: {r['id']} {r['head_at']:#x} {r['calls']}", file=out)
    return good


MOVIE_RECT, MOVIE_ENV, MOVIE_ENV_SIZE = 0x80013B6C, 0x800A40A0, 0x30


def movie_rect_runs():
    """OPEN.EXE's own sub_80013b6c, play_movie's set-up of the decoder, for
    each movie index and a few past them: [the index, the 0x30 bytes at
    0x800a40a0 before it, strewn, and after it]; None for one that writes
    anywhere else."""
    import random
    rng = random.Random(0xB6C)
    out = []
    for i in (0, 1, 2, 3, 4, 5, 0xFF, 0x100):
        cpu = _cpu()
        o = MOVIE_ENV & 0x1FFFFF
        cpu.ram[o:o + MOVIE_ENV_SIZE] = was = rng.randbytes(MOVIE_ENV_SIZE)
        rest = bytes(cpu.ram)
        cpu.call(MOVIE_RECT, i)
        now = bytes(cpu.ram[o:o + MOVIE_ENV_SIZE])
        out.append([i, was.hex(), now.hex()] if rest[:o] + now + rest[o + MOVIE_ENV_SIZE:] == bytes(cpu.ram) else None)
    return out


def movie_env(i, was):
    """The 0x30 bytes at 0x800a40a0 as sub_80013b6c leaves them: the two
    run-length buffers and which is next, the pixels', the picture on each of
    two screens and which is next, the slice, the flag of a whole picture."""
    import struct
    y, h = (0, 0xF0) if i else (0x20, 0xB0)
    m = bytearray(was)
    struct.pack_into("<4I8HI4H", m, 0, 0x800404A0, 0x800684A0, 0, 0x800904A0, 0, y, 0x140, h, 0, 0xF0 + y, 0x140, h, 0, 0, y, 0x10, h)
    struct.pack_into("<I", m, 0x2C, 0)
    return bytes(m)


def movie_rect_check(out=sys.stdout):
    runs = movie_rect_runs()
    ok = sum(1 for r in runs if r and movie_env(r[0], bytes.fromhex(r[1])).hex() == r[2])
    print(f"  the movies' decoder set up, OPEN.EXE's own sub_80013b6c: {ok} of {len(runs)} indices, "
          f"every byte it writes (movie 0 176 lines from 32)", file=out)
    if ok != len(runs):
        print(f"    first difference: {next(r for r in runs if not r or movie_env(r[0], bytes.fromhex(r[1])).hex() != r[2])}", file=out)
    return ok == len(runs)


# --- the whole of open_main -----------------------------------------------------------
OPEN_MAIN, PLAY_MOVIE, FROM_GAME, CHOSEN_AT = 0x80011E14, 0x800136D8, 0x800102F8, 0x800102FA
TITLE_MUSIC, CARD_PROBE, CARD_LIST = 0x8001273C, 0x80014174, 0x80014264
FRAME_AT, MOVIE_IMAGE = GP + 0x40, 0x80013F50
ENV, ENV_B, PRIMS_AT = 0x800A6F00, 0x800A7374, 0x470
START, CIRCLE, CROSS, UP, DOWN, SQUARE, TRIANGLE = 0x800, 0x20, 0x40, 0x1000, 0x4000, 0x80, 0x10
HELD = (0x8001203C, 0x80013A54)         # where open_main and play_movie wait for the pad to be let go
# what is the console's or the disc's: the interrupts, the heap, the CD, the pad, the card, the
# sound and the graphics brought up, OP.D and its bank, the environments, the stream and its decoder
STANDS = (0x800136C0, 0x8001F21C, 0x80014B70, INIT_SOUND, OPEN_BANK, 0x80013E28, 0x80013C94, 0x80013B6C, 0x80014D30, 0x80014DAC,
          0x8001D880, 0x80026A64, 0x800140D4, DRAW_SYNC)
STANDS_NAMED = ("heap_init", "CdInit", "PadInit", "card_init", "init_graphics", "PutDrawEnv", "PutDispEnv", "load_opening_data",
                "card_start", "card_stop", "SetDefDrawEnv", "SetDefDispEnv", "PadStop", "ResetGraph", "ClearOTagR", "DrawOTag")


def _script(rng, quiet):
    """The pad, a word a step: nothing for a while, then a press held a few
    steps; or, `quiet`, START while the first movie's volume comes up or in it,
    and the title left alone a round or two."""
    out = [0] * rng.randrange(17) + [START] * rng.randrange(18, 40) + [0] * rng.randrange(700, 1700) if quiet else []
    while len(out) < 4000:
        out += [0] * rng.choice((1, 3, 20, 60, 150, 420))
        out += [rng.choice((START, CIRCLE, CROSS, UP, DOWN, SQUARE, TRIANGLE, 1, UP | START, DOWN | CIRCLE))] * rng.choice((1, 1, 2, 5))
        if rng.random() < 0.3:
            out += [rng.choice((UP, DOWN, CROSS, START))] * rng.choice((1, 2))
    return out


def main_runs(n=40, seed=0x7175, most=2600):
    """OPEN.EXE's own open_main whole, from its entry to its return: which way
    it was entered, what the card answers each time and the pad scripted, the
    movies two to nine frames long. A step is what the program does between
    two waits -- a frame (VSync(2)), a VSync(0), a read of the pad that is not
    let go yet -- and carries [the blanks it waits, the primitives put up, the
    CD's volume where it was set, and what else was called: a movie, the main
    volume, the music, its pause, the menu's sounds]."""
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "data", "symbols_open.json")) as fh:
        named = {v["name"]: int(a, 16) for a, v in json.load(fh).items() if a.startswith("0x")}
    out = []
    for i in range(n):
        rng = random.Random(seed * 100 + i)
        cpu = _cpu()
        back, cards = i % 2, [rng.choice((0, 0, 1, 3, -1)) for _ in range(8)]       # -1: no card in the slot
        pads, lens = _script(rng, i % 8 == 2), [rng.randrange(2, 10) for _ in range(60)]
        steps, cur, drawn, films, asked = [], {"cd": None, "did": []}, [], [], []
        cpu.wr(FROM_GAME, 1, back)
        cpu.wr(ENV + PRIMS_AT, 4, PRIM)
        cpu.wr(ENV_B + PRIMS_AT, 4, PRIM + 0x8000)
        cpu.wr(GP, 4, 0x800102FC)

        def step(blanks, shown=None):
            steps.append([blanks, shown, cur["cd"], cur["did"]])
            cur.update(cd=None, did=[])
            if len(steps) >= most:
                raise StopIteration

        def pad(c):
            w = pads[len(steps)]
            if w and c.r[31] in HELD:
                step(1)
            return w

        def vsync(c):
            step(1)
            return 0

        def caught(c):
            a = c.r[5]
            h, b = (lambda o: c.rd(a + o, 2)), (lambda o: c.rd(a + o, 1))
            drawn.append([b(4), b(5), b(6), h(8), h(0xA), h(0x20), h(0x22), b(0xC), b(0xD), b(0x24), b(0x25), h(0xE), (b(7) >> 1) & 1])
            return 0

        def did(what, *regs):
            return lambda c: cur["did"].append([what] + [c.r[r] if r < 32 else c.rd(c.r[29] + r - 32, 4) for r in regs]) or 0

        def films_in(c):
            cur["did"].append(["movie", c.r[4]])
            films.append(c.r[4])
            c.wr(FRAME_AT, 4, 0)
            cur["left"] = lens[len(films)]

        def image(c):                          # the stream's own frame number: its last, after so many
            cur["left"] -= 1
            c.wr(FRAME_AT, 4, 1 if cur["left"] > 0 else 0x7000)
            return 0

        cpu.hooks.update({a: lambda c: 0 for a in STANDS})
        cpu.hooks.update({named[k]: lambda c: 0 for k in STANDS_NAMED})
        cpu.hooks.update({
            ADD_PRIM: caught, PAD_READ: pad, VSYNC: vsync, MOVIE_IMAGE: image,
            named["CdSearchFile"]: lambda c: 1,
            FRAME_END: lambda c: step(2, [list(d) for d in drawn] if not PLAY_MOVIE <= c.r[31] < PLAY_MOVIE + 0x494 else None) or 0,
            named["spu_master_volume"]: did("main", 4), TITLE_MUSIC: lambda c: cur["did"].append(["music"]) or cur.update(cd=0x7F) or 0,
            CD_VOLUME: lambda c: cur.update(cd=c.r[5]) or 0, CD_CONTROL: did("pause"),
            PLAY_SOUND: did("sound", 5, 6, 7, 32 + 0x10, 32 + 0x14),
            CARD_PROBE: lambda c: asked.append(1) or (0 if cards[len(asked) - 1] >= 0 else 0xFFFFFFFF),
            CARD_LIST: lambda c: c.wr(c.r[5], 4, cards[len(asked) - 1]) or 0})
        cpu.watch[PLAY_MOVIE] = films_in
        cpu.watch[FRAME_BEGIN] = lambda c: drawn.clear()
        try:
            cpu.call(OPEN_MAIN)
            ended = True
        except StopIteration:
            ended = False
        if cur["did"]:
            step(0)
        out.append({"back": back, "cards": [max(c, 0) for c in cards], "pads": pads[:len(steps) + 2], "lens": lens, "ended": ended,
                    "choice": cpu.rd(CHOSEN_AT, 1), "steps": steps, "films": films})
    return out


# OPEN.EXE's own thunks into the BIOS for the card: the tests of its events, and the calls memcard.py Bios answers
CARD_EVENTS = {0x80014B60: "test", 0x800144AC: "clear", 0x8002C16C: "info"}
CARD_CALLS = {0x80014B90: "first", 0x80014B40: "next", 0x80014B80: "open", 0x80014BC0: "memset", 0x80014BD0: "strcat",
              0x80014BE0: "strncmp", 0x80014BF0: "atoi"}


def card_runs(n=60, seed=0x7176):
    """card_probe and card_list_saves run over cards of every kind -- saves of
    this game by their digits, other games' files, full or not formatted --
    as open_main runs them for the title: the card packed, and the saves it
    goes on with."""
    import base64
    import zlib

    import memcard
    import mipsrun
    rng, out = random.Random(seed), []
    for _ in range(n):
        maker = mipsrun.CPU(bytearray(0x200000))
        bios = memcard.Bios(maker, memcard.blank())
        names = [memcard.NAME + d.encode() for d in rng.sample("123456789", rng.randrange(6))]
        names += [b"BESLES-%05d%d" % (rng.randrange(100000), k) for k in range(rng.choice((0, 0, 1, 3, 9)))]
        names += [b"BASLUS-0025" + rng.choice((b"41", b"61", b"4X"))] * (rng.random() < 0.3)      # a neighbour's by one figure
        rng.shuffle(names)
        for name in names:
            memcard.put(maker, 0x80100000, b"bu00:" + name + b"\0")
            maker.r[4], maker.r[5] = 0x80100000, rng.choice((1, 3, 3)) << 16 | 0x200
            bios.open(maker)
        image = bytes(bios.image) if rng.random() < 0.85 else bytes(memcard.CARD_SIZE)
        cpu, event, asked = _cpu(), rng.choice((0, 0, 0, 2)), [0]
        own = memcard.Bios(maker, image)

        def test(_c, event=event, asked=asked):            # card_event_wait's four in turn: the one that has come
            asked[0] += 1
            return int((asked[0] - 1) % 4 == event)
        cpu.hooks.update({a: lambda c: 0 for a in (0x80014B10, 0x80014B30)})
        cpu.hooks.update({a: getattr(own, k) for a, k in CARD_CALLS.items()})
        cpu.hooks.update({a: test if k == "test" else (lambda c: 0) for a, k in CARD_EVENTS.items()})
        asked[0] = 0
        cpu.wr(CHOICE_AT, 4, 0)
        if cpu.call(CARD_PROBE) == 0:
            cpu.call(CARD_LIST, 0x80110000, CHOICE_AT)
        out.append({"card": base64.b64encode(zlib.compress(image, 9)).decode(), "saves": cpu.rd(CHOICE_AT, 4)})
    return out


def main_export(n=40):
    """main_runs for the self-test, the frames drawn once each: a step's is
    its place in `shown`, or -1 when it put none up."""
    shown, at = [], {}
    runs = main_runs(n)
    for r in runs:
        for st in r["steps"]:
            if st[1] is None:
                st[1] = -1
                continue
            k = str(st[1])
            if k not in at:
                at[k] = len(shown)
                shown.append([[p[0]] + p[3:] for p in st[1]])
            st[1] = at[k]
    return {"shown": shown, "runs": runs}


def main_check(out=sys.stdout):
    """What the runs reach: every movie, both ways in, both choices, a movie
    of each kind cut short, a press held into the menu -- the port is held to
    them by the self-test."""
    runs = main_runs()
    films = {f for r in runs for f in r["films"]}
    whole = sum(r["ended"] for r in runs)
    good = films == {0, 1, 2, 3, 4} and whole > len(runs) // 2 and {r["choice"] for r in runs if r["ended"]} == {0, 1} \
        and all(p[0] == p[1] == p[2] for r in runs for st in r["steps"] for p in st[1] or [])
    print(f"open_main whole: {len(runs)} runs, {whole} to their return, {sum(len(r['steps']) for r in runs)} waits, "
          f"{sum(st[1] is not None for r in runs for st in r['steps'])} frames of the title and the loading card, "
          f"{sum(len(r['films']) for r in runs)} movies, of all five: {'yes' if good else 'NO'}", file=out)
    return good


def check(out=sys.stdout):
    h = main_check(out)
    cards = card_runs()
    print(f"card_probe and card_list_saves, OPEN.EXE's own: {len(cards)} cards, {sum(c['saves'] for c in cards)} saves on "
          f"{sum(c['saves'] > 0 for c in cards)} of them", file=out)
    a = layer_check(out)
    b = confirm_check(out)
    c = ab_check(out)
    d = menu_check(out)
    e = play_check(out)
    f = bank_check(out)
    g = movie_rect_check(out)
    return a and b and c and d and e and f and g and h


def export(out_dir):
    """title.json: OPEN.EXE's own runs, for the self-test to hold
    godot/opening.gd to."""
    doc = {"_note": "tools/title.py: OPEN.EXE's own title_layer_c and title_confirm_fade, "
                    "title_menu, play_sound, the menu's bank and open_main whole",
           "layer_runs": layer_runs(60), "confirm": confirm_runs(), "ab_runs": ab_runs(40),
           "menu_runs": menu_runs(), "play_runs": play_runs(), "movie_rects": movie_rect_runs(),
           "main": main_export(), "cards": card_runs()}
    try:
        b = bank_run()
        doc["bank"] = {"id": b["id"], "spu": SPU_FIRST, "head": b["head"]}
    except Exception as e:                       # no disc image: no bank
        print(f"the menu's bank skipped: {e}")
    path = os.path.join(out_dir, "title.json")
    with open(path, "w") as fh:
        json.dump(doc, fh, separators=(",", ":"))
    return path


def main():
    a = sys.argv[1:]
    if a and a[0] == "--export":
        print(export(a[1] if len(a) > 1 else "out/godot"))
        return 0
    return 0 if check() else 1


if __name__ == "__main__":
    sys.exit(main())
