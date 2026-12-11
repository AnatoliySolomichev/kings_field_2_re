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

**Held to OPEN.EXE's own** (`layer_check`, `confirm_check`): its own
`title_layer_c` over runs of random arguments from a strewn pulse,
direction and fade, the primitives it adds caught at `sub_8001a2d0`
(AddPrim) with their colours, and the answer; its own `title_confirm_fade`
with the layers and the sound stood in for and logged.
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


def check(out=sys.stdout):
    a = layer_check(out)
    b = confirm_check(out)
    return a and b


def export(out_dir):
    """title.json: OPEN.EXE's own runs, for the self-test to hold
    godot/opening.gd to."""
    doc = {"_note": "tools/title.py: OPEN.EXE's own title_layer_c and title_confirm_fade",
           "layer_runs": layer_runs(60), "confirm": confirm_runs()}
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
