#!/usr/bin/env python3
"""The sage's service, as the game's own code draws and answers it.

    python3 tools/sage.py                 its frames and runs over menu1
    python3 tools/sage.py --export DIR    sage.json, for godot/selftest.gd

A conversation whose header's `+0x12` has the high nibble `0x30` ends, once
the wise fruits' count (`0x801b2530`) is 4, in `sage_choose` (`0x80021aac`):
over what is on the screen (`sub_80027198`), a list of the things carried
whose full description wants five fruits -- `sage_rows` (`0x8001b150`) over
inventory_a 0..0x95, the thing's count non-zero and its byte in the guide's
table (`0x80081780`) 5 -- under page 8's line 0, as `ui_menu_label` places a
list (x 0x1b, y 0x93, three rows), drawn by `ui_panel` mode 0xc with the
chosen thing's turning model; `ui_sound(0xc)`, then `ui_menu_chrome` a word
at a time, `ui_sound(0xd)` on the row chosen. The cancel answers -1.
Chosen, the thing's byte in the guide's table becomes 4 -- so from then on
its guide shows the full description -- and the answer is the thing's
page: its own number, or for nineteen things one of 300..318 (a switch over
the things 2..0x8f, `0x800114e8`, whose arms set it in a `j`'s delay slot).
`script_interpreter` then draws a frame (`render_frame`) and shows ITEM.T
`0x1e8` + the answer (`load_entry(6, ...)`).

Each frame case puts a pack and a guide's table at random into menu1's RAM,
the pulse and a few words that move the bar, runs `sage_choose` with the
turning model and the pad stood in for, and keeps the primitives of the
frame after the last word (`mipsrun.two_d`); each run, scripted words, the
answer, the words it took, the sounds and the guide's table after. Nothing
of this project's in between: the self-test (`godot/selftest.gd _sage`)
holds `menu.gd sage_list`, `panel` and `sage_press` to them.
"""
import json
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mipsrun                                                       # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SAGE = 0x80021AAC
INVENTORY_A, GUIDE_REQUIRE = 0x800C85E8, 0x80081780
PAGES = 0x800114E8               # the switch over the things 2..0x8f
PAD_LATCH, PAD_DRAIN, PAD_WAIT = 0x800279A4, 0x800279D8, 0x80027A40
FRAME_END = 0x800270F8
CONFIRM_MASK, CANCEL_MASK = mipsrun.GP + 0x38, mipsrun.GP + 0x3C
CONFIRM_GLYPH, CANCEL_GLYPH = mipsrun.GP + 0x40, mipsrun.GP + 0x44
PULSE2 = mipsrun.GP + 0x50
UP, RIGHT, DOWN, LEFT = 0x1000, 0x2000, 0x4000, 0x8000
BOX_SEMI = 0x801B25E4
# the turning model, the disc, the menus' buffers set aside and put back
STOOD = (0x80027198, 0x80027BB4, 0x80027A9C, 0x80025BE8, 0x80027C8C, 0x80027310)


class Done(Exception):
    pass


def pages(e=None):
    """The things the switch gives a page of their own: {thing: page}. Each
    arm is `j .L30` with the page in its delay slot, or the last, which
    falls into .L30 with it; the default, .L31, leaves the thing's own."""
    import mips
    e = e or mips.load("game")
    default = None
    out = {}
    for k in range(0x8E):
        t = struct.unpack("<I", e.bytes(PAGES + 4 * k, 4))[0]
        w = struct.unpack("<I", e.bytes(t, 4))[0]
        if w >> 26 == 2:                                  # j, the page in the slot
            d = struct.unpack("<I", e.bytes(t + 4, 4))[0]
            out[k + 2] = d & 0xFFFF
        elif (w >> 16) == 0x3402:                         # li $v0, the page, falling in
            out[k + 2] = w & 0xFFFF
        else:
            default = t if default is None else default
    return out


def _menu1():
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    return open(path, "rb").read() if os.path.exists(path) else None


def _strew(cpu, rng):
    """A pack and a guide's table: some things carried, some wanting five."""
    inv = [rng.choice((0, 0, 0, 1, 2, 9)) if rng.random() < 0.6 else 0 for _ in range(150)]
    req = [rng.choice((5, 5, 4, 0, 1, 3)) for _ in range(150)]
    if rng.random() < 0.15:
        req = [0] * 150                                   # nothing to read
    for i in range(150):
        cpu.wr(INVENTORY_A + i, 1, inv[i])
        cpu.wr(GUIDE_REQUIRE + i, 1, req[i])
    return inv, req


def _cpu(ram, words):
    cpu = mipsrun.menu_cpu(ram)
    left = list(words)
    cpu.hooks[mipsrun.VSYNC] = lambda c: (c.wr(mipsrun.GP + 0x1C, 4, 0), 0)[1]
    cpu.hooks[PAD_WAIT] = lambda c: 0
    cpu.hooks[PAD_DRAIN] = lambda c: 0
    cpu.hooks[PAD_LATCH] = lambda c: left.pop(0) if left else 0
    for a in STOOD:
        cpu.hooks[a] = lambda c: 0
    return cpu, left


def frame_case(ram, rng):
    """The frame after a few words that move the bar: the list as it stands."""
    import gpuframe
    words = [rng.choice((UP, DOWN, DOWN, 0, LEFT, RIGHT)) for _ in range(rng.randrange(0, 6))]
    cpu, _left = _cpu(ram, words)
    inv, req = _strew(cpu, rng)
    semi = rng.choice((0, 1))
    cpu.wr(BOX_SEMI, 1, semi)
    pulse = rng.randrange(0x60)
    cpu.wr(0x80000000 | mipsrun.PULSE, 4, (pulse - 1) % 0x60)
    cpu.wr(mipsrun.GP + 0x54, 4, 0xFFFFFFFF)
    got = {"frames": 0}
    want = 2 + 2 * len(words) - 1 if words else 1

    def frame_end(c):
        got["frames"] += 1
        if got["frames"] == want:
            buf = c.ram[0x1AEAE8]
            got["prims"] = mipsrun.two_d(gpuframe.frame(c.ram, buf))
            got["pulse"] = c.rd(0x80000000 | mipsrun.PULSE, 4)
            got["pulse2"] = c.rd(PULSE2, 4)
            raise Done()
        return 0
    cpu.hooks[FRAME_END] = frame_end
    try:
        cpu.call(SAGE)
    except Done:
        pass
    return {"screen": "sage", "words": words, "inventory": inv, "require": req, "semi": semi,
            "pulse": got.get("pulse"), "pulse2": got.get("pulse2"),
            "confirm": cpu.rd(CONFIRM_GLYPH, 4), "cancel": cpu.rd(CANCEL_GLYPH, 4),
            "prims": [[d, p] for d, p in got.get("prims", [])]}


def run_case(ram, rng):
    """The choice run whole on a scripted pad: the answer, the words it took,
    the sounds and the guide's table it leaves."""
    probe, _ = _cpu(ram, [])
    confirm, cancel = probe.rd(CONFIRM_MASK, 4), probe.rd(CANCEL_MASK, 4)
    words = [rng.choice((UP, DOWN, DOWN, LEFT, RIGHT, 0, 0x10))
             for _ in range(rng.randrange(0, 12))]
    words.append(rng.choice((confirm, confirm, cancel, confirm | cancel)))
    mipsrun.HEARD.clear()
    cpu, left = _cpu(ram, words)
    inv, req = _strew(cpu, rng)
    cpu.hooks[FRAME_END] = lambda c: 0
    answer = cpu.call(SAGE)
    answer = answer - (1 << 32) if answer & 0x80000000 else answer
    after = [cpu.rd(GUIDE_REQUIRE + i, 1) for i in range(150)]
    return {"screen": "sage_run", "words": words, "used": len(words) - len(left),
            "inventory": inv, "require": req, "answer": answer, "confirm": confirm,
            "cancel": cancel, "heard": list(mipsrun.HEARD), "require_after": after}


def cases(n=40, runs=80, seed=0x30):
    """n frames -- an empty list goes at the first button, before the frame
    after the words, so such a case is made again -- and the runs."""
    ram = _menu1()
    if ram is None:
        return [], []
    rng = random.Random(seed)
    frames = []
    while len(frames) < n:
        c = frame_case(ram, rng)
        if c["prims"]:
            frames.append(c)
    return frames, [run_case(ram, rng) for _ in range(runs)]


def export_pages(out_dir, e=None):
    """read/<n>.png for the pages the sage shows: ITEM.T 0x1e8 + each thing's
    page, as document.gd takes ITEM.T 0x96 + n. With the disc's guide table
    the nineteen things that want five fruits are the nineteen the switch
    gives a page, so only those are reached."""
    import readables
    import tim
    arc = readables.archive(6)
    os.makedirs(os.path.join(out_dir, "read"), exist_ok=True)
    made = 0
    for page in sorted(set(pages(e).values())):
        entry = 0x1E8 + page
        if entry + 1 < len(arc.off):
            tim.write_png(os.path.join(out_dir, "read", f"{entry - 0x96}.png"), readables.PAGE_W,
                          readables.PAGE_H, readables.page_entry(arc, entry))
            made += 1
    return made


def export(out_dir):
    export_pages(out_dir)
    cs, rs = cases()
    with open(os.path.join(out_dir, "sage.json"), "w") as fh:
        json.dump({"_note": "tools/sage.py: sage_choose's frames as the game's own draws them over "
                            "menu1, and its runs on scripted pads", "cases": cs, "runs": rs},
                  fh, separators=(",", ":"))
    return len(cs), len(rs)


def main():
    a = sys.argv[1:]
    if a and a[0] == "--export":
        n, r = export(a[1] if len(a) > 1 else os.path.join(ROOT, "out", "godot"))
        print(f"sage.json: {n} frames, {r} runs")
        return 0
    cs, rs = cases()
    if not cs:
        print("  no menu1 snapshot to run the sage's choice over")
        return 0
    drawn = sum(1 for c in cs if c["prims"])
    answers = {}
    for r in rs:
        k = "cancel" if r["answer"] == -1 else ("page" if r["answer"] >= 300 else "thing")
        answers[k] = answers.get(k, 0) + 1
    print(f"  the sage's choice (sage_choose) as the game's own draws it over menu1: {drawn} of "
          f"{len(cs)} frames caught, {sum(len(c['prims']) for c in cs)} primitives; {len(rs)} "
          f"runs on scripted pads, answers {dict(sorted(answers.items()))}; "
          f"{len(pages())} things with a page of their own")
    return 0 if drawn == len(cs) else 1


if __name__ == "__main__":
    sys.exit(main())
