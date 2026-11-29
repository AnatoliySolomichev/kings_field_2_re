#!/usr/bin/env python3
"""Level 3's smith's choice, as the game's own code draws and answers it.

    python3 tools/smith.py                 its frames and runs over menu1
    python3 tools/smith.py --export DIR    smith.json, for godot/selftest.gd

`smith_choose` (`0x80021d94`) is what level 3's entry 4, arm 1, asks for
(`["choose"]` in godot/talk.gd): over what is on the screen, with the
turning model off (0x801b25df 0 while it runs), `item_list` over the smith's
table (0x80080a06 -- five things on the disc, 40, 47, 59, 69 and 78), the
first five rows' counts made what is carried and stored of each (inventory_a
+ inventory_b), under page 8's line 1 as `ui_menu_label` places a list, in
`ui_panel` mode 0xc; `ui_sound(0xc)`, then `ui_menu_chrome` a word at a
time; a row chosen sounds `ui_sound(0xd)` and asks `ui_prompt(s, 9, 0xc)` --
"makeit" and "cancel" -- whose first answer answers the thing, and anything
else is the list again; the cancel answers -1. Chosen, one of thing 124 goes
-- out of the pack, else out of the storage, if either has one.

Each frame case strews the pack and the storage over menu1's RAM and keeps
the primitives of the frame after a few words that move the bar; each run,
scripted words, the answer, the words it took, the sounds and thing 124's
two counts after. The self-test (`godot/selftest.gd _smith`) holds
`menu.gd smith_list`, `panel` and `smith_press` to them.
"""
import json
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mipsrun                                                       # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SMITH = 0x80021D94
STOCK = 0x80080A06
INVENTORY_A, INVENTORY_B = 0x800C85E8, 0x800C867E
PAD_LATCH, PAD_DRAIN, PAD_WAIT = 0x800279A4, 0x800279D8, 0x80027A40
FRAME_END = 0x800270F8
CONFIRM_MASK, CANCEL_MASK = mipsrun.GP + 0x38, mipsrun.GP + 0x3C
CONFIRM_GLYPH, CANCEL_GLYPH = mipsrun.GP + 0x40, mipsrun.GP + 0x44
PULSE2 = mipsrun.GP + 0x50
UP, RIGHT, DOWN, LEFT = 0x1000, 0x2000, 0x4000, 0x8000
BOX_SEMI = 0x801B25E4
STOOD = (0x80027198, 0x80027BB4, 0x80027A9C, 0x80025BE8, 0x80027C8C, 0x80027310)


class Done(Exception):
    pass


def _menu1():
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    return open(path, "rb").read() if os.path.exists(path) else None


def _strew(cpu, rng):
    """The pack and the storage: the smith's five things and thing 124 now
    carried, now stored, now neither; the rest at random."""
    inv_a = [rng.choice((0, 0, 0, 1, 3)) if rng.random() < 0.4 else 0 for _ in range(150)]
    inv_b = [rng.choice((0, 0, 1, 2)) if rng.random() < 0.3 else 0 for _ in range(150)]
    for t in (40, 47, 59, 69, 78, 124):
        inv_a[t] = rng.choice((0, 0, 1, 2, 99))
        inv_b[t] = rng.choice((0, 0, 1, 5))
    for i in range(150):
        cpu.wr(INVENTORY_A + i, 1, inv_a[i])
        cpu.wr(INVENTORY_B + i, 1, inv_b[i])
    return inv_a, inv_b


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
    inv_a, inv_b = _strew(cpu, rng)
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
        cpu.call(SMITH)
    except Done:
        pass
    return {"screen": "smith", "words": words, "inventory_a": inv_a, "inventory_b": inv_b,
            "semi": semi, "pulse": got.get("pulse"), "pulse2": got.get("pulse2"),
            "confirm": cpu.rd(CONFIRM_GLYPH, 4), "cancel": cpu.rd(CANCEL_GLYPH, 4),
            "prims": [[d, p] for d, p in got.get("prims", [])]}


def run_case(ram, rng):
    """The choice run whole on a scripted pad, the prompt among it: the
    answer, the words it took, the sounds and thing 124's counts after."""
    probe, _ = _cpu(ram, [])
    confirm, cancel = probe.rd(CONFIRM_MASK, 4), probe.rd(CANCEL_MASK, 4)
    words = [rng.choice((UP, DOWN, DOWN, LEFT, RIGHT, 0, confirm, confirm, cancel | DOWN))
             for _ in range(rng.randrange(0, 14))]
    words.append(rng.choice((confirm, cancel)))
    words += [confirm, confirm]
    mipsrun.HEARD.clear()
    cpu, left = _cpu(ram, words)
    inv_a, inv_b = _strew(cpu, rng)
    cpu.hooks[FRAME_END] = lambda c: 0
    answer = cpu.call(SMITH)
    answer = answer - (1 << 32) if answer & 0x80000000 else answer
    return {"screen": "smith_run", "words": words, "used": len(words) - len(left),
            "inventory_a": inv_a, "inventory_b": inv_b, "answer": answer, "confirm": confirm,
            "cancel": cancel, "heard": list(mipsrun.HEARD),
            "after": [cpu.rd(INVENTORY_A + 124, 1), cpu.rd(INVENTORY_B + 124, 1)],
            "model": cpu.rd(0x801B25DF, 1)}


def cases(n=40, runs=100, seed=0x21D94):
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


def export(out_dir):
    cs, rs = cases()
    with open(os.path.join(out_dir, "smith.json"), "w") as fh:
        json.dump({"_note": "tools/smith.py: smith_choose's frames as the game's own draws them over "
                            "menu1, and its runs on scripted pads", "cases": cs, "runs": rs},
                  fh, separators=(",", ":"))
    return len(cs), len(rs)


def main():
    a = sys.argv[1:]
    if a and a[0] == "--export":
        n, r = export(a[1] if len(a) > 1 else os.path.join(ROOT, "out", "godot"))
        print(f"smith.json: {n} frames, {r} runs")
        return 0
    cs, rs = cases()
    if not cs:
        print("  no menu1 snapshot to run the smith's choice over")
        return 0
    drawn = sum(1 for c in cs if c["prims"])
    answers = {}
    for r in rs:
        k = "cancel" if r["answer"] == -1 else "thing"
        answers[k] = answers.get(k, 0) + 1
    print(f"  the smith's choice (smith_choose) as the game's own draws it over menu1: {drawn} of "
          f"{len(cs)} frames caught, {sum(len(c['prims']) for c in cs)} primitives; {len(rs)} "
          f"runs on scripted pads, answers {dict(sorted(answers.items()))}")
    return 0 if drawn == len(cs) else 1


if __name__ == "__main__":
    sys.exit(main())
