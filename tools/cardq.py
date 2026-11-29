#!/usr/bin/env python3
"""The card's question, as the game's own code draws and answers it.

    python3 tools/cardq.py                 its frames and runs over menu1
    python3 tools/cardq.py --export DIR    cardq.json, for godot/selftest.gd

`card_format_question` is what `save_to_slot` -- the save, "yes" on menu_save's
prompt -- runs when `card_state` answers 2: a card that takes no file,
which a new, unformatted card is. Its answer 0 has the card formatted
(`card_format`) and the save goes on; -1 puts up "cannot save if memory
card is not formatted" (`sub_80020b7c`).

It opens on "no" ($s1 1) and goes round a loop: `sub_800221e8($s1, 1, ...)`
reads one pad word -- UP and DOWN go round the two answers with
`ui_sound(0xc)`, the confirm chooses (0xd), the cancel cancels (0xe) -- and
two frames are drawn: the answers (`sub_80025b24`), the system page's line 5
on its plate, "memory card is not / formatted yet. do you / want to format
it?" at x 0x4c and y 0x7a, 0x89, 0x98, the frame (0x32, 0x68, 0xdc, 0x51),
and the confirm and cancel buttons with "select" and "return". The answer
chosen is 0 for "yes", -1 for "no", and the cancel is -1.

Each case puts the pulse, the boxes' byte and a few words into menu1's RAM,
runs `card_format_question` with the pad stood in, and keeps the primitives of the
frame after the last word (`mipsrun.two_d`) and the pulses it was drawn with;
each run, the answer for scripted words, how many it took and the sounds.
Nothing of this project's in between: the self-test (`godot/selftest.gd
_card_question`) holds `menu.gd format_page` and `format_press` to them.
"""
import json
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mipsrun                                                       # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
QUESTION = 0x80020560
PAD_LATCH, PAD_DRAIN, PAD_WAIT = 0x800279A4, 0x800279D8, 0x80027A40
FRAME_END = 0x800270F8
CONFIRM_MASK, CANCEL_MASK = mipsrun.GP + 0x38, mipsrun.GP + 0x3C
CONFIRM_GLYPH, CANCEL_GLYPH = mipsrun.GP + 0x40, mipsrun.GP + 0x44
PULSE2 = mipsrun.GP + 0x50
UP, RIGHT, DOWN, LEFT = 0x1000, 0x2000, 0x4000, 0x8000
BOX_SEMI = 0x801B25E4            # OPTION 2's last byte: the menus' boxes clear (1) or solid (0)


class Done(Exception):
    pass


def _menu1():
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    return open(path, "rb").read() if os.path.exists(path) else None


def _cpu(ram, words):
    """menu1's machine with the pad stood in: pad_read_latch hands `words`
    in turn, then nothing; the waits and the drain do nothing."""
    cpu = mipsrun.menu_cpu(ram)
    left = list(words)
    cpu.hooks[mipsrun.VSYNC] = lambda c: (c.wr(mipsrun.GP + 0x1C, 4, 0), 0)[1]
    cpu.hooks[PAD_WAIT] = lambda c: 0
    cpu.hooks[PAD_DRAIN] = lambda c: 0
    cpu.hooks[PAD_LATCH] = lambda c: left.pop(0) if left else 0
    return cpu, left


def frame_case(ram, rng):
    """The frame after a few words that only turn between the answers: the
    question as it stands, its pulses, the glyphs and the boxes' byte."""
    import gpuframe
    words = [rng.choice((UP, DOWN, 0, 0x10, LEFT)) for _ in range(rng.randrange(0, 4))]
    cpu, _left = _cpu(ram, words)
    semi = rng.choice((0, 1))
    cpu.wr(BOX_SEMI, 1, semi)
    pulse = rng.randrange(0x60)
    cpu.wr(0x80000000 | mipsrun.PULSE, 4, (pulse - 1) % 0x60)
    cpu.wr(mipsrun.GP + 0x54, 4, 0xFFFFFFFF)          # not just moved
    got = {"frames": 0}
    want = 2 * max(len(words), 1) - 1                 # the first frame after the last word

    def frame_end(c):
        got["frames"] += 1
        if got["frames"] == want:
            buf = c.ram[0x1AEAE8]                        # draw_buffer_index
            got["prims"] = mipsrun.two_d(gpuframe.frame(c.ram, buf))
            got["pulse"] = c.rd(0x80000000 | mipsrun.PULSE, 4)
            got["pulse2"] = c.rd(PULSE2, 4)
            raise Done()
        return 0
    cpu.hooks[FRAME_END] = frame_end
    try:
        cpu.call(QUESTION)
    except Done:
        pass
    return {"screen": "question", "words": words, "semi": semi, "pulse": got.get("pulse"),
            "pulse2": got.get("pulse2"), "confirm": cpu.rd(CONFIRM_GLYPH, 4),
            "cancel": cpu.rd(CANCEL_GLYPH, 4), "prims": [[d, p] for d, p in got.get("prims", [])]}


def run_case(ram, rng):
    """The question run whole on a scripted pad: the words -- the four ways
    and others, then the confirm or the cancel -- what it answers, how many
    words it took and the sounds it asked for."""
    mipsrun.HEARD.clear()
    probe, _ = _cpu(ram, [])
    confirm, cancel = probe.rd(CONFIRM_MASK, 4), probe.rd(CANCEL_MASK, 4)
    words = [rng.choice((UP, DOWN, LEFT, RIGHT, 0, 0x10, UP | DOWN, UP | confirm))
             for _ in range(rng.randrange(0, 10))]
    words.append(rng.choice((confirm, confirm, cancel, confirm | cancel)))
    mipsrun.HEARD.clear()
    cpu, left = _cpu(ram, words)
    cpu.hooks[FRAME_END] = lambda c: 0                 # the GPU's, not the question's
    answer = cpu.call(QUESTION)
    answer = answer - (1 << 32) if answer & 0x80000000 else answer
    return {"screen": "question_run", "words": words, "used": len(words) - len(left),
            "answer": answer, "confirm": confirm, "cancel": cancel,
            "heard": list(mipsrun.HEARD)}


def cases(n=40, runs=100, seed=0x560):
    ram = _menu1()
    if ram is None:
        return [], []
    rng = random.Random(seed)
    return [frame_case(ram, rng) for _ in range(n)], [run_case(ram, rng) for _ in range(runs)]


def export(out_dir):
    cs, rs = cases()
    with open(os.path.join(out_dir, "cardq.json"), "w") as fh:
        json.dump({"_note": "tools/cardq.py: card_format_question's frames as the game's own draws them "
                            "over menu1, and its runs on scripted pads", "cases": cs, "runs": rs},
                  fh, separators=(",", ":"))
    return len(cs), len(rs)


def main():
    a = sys.argv[1:]
    if a and a[0] == "--export":
        n, r = export(a[1] if len(a) > 1 else os.path.join(ROOT, "out", "godot"))
        print(f"cardq.json: {n} frames, {r} runs")
        return 0
    cs, rs = cases()
    if not cs:
        print("  no menu1 snapshot to run the card's question over")
        return 0
    drawn = sum(1 for c in cs if c["prims"])
    answers = {}
    for r in rs:
        answers[r["answer"]] = answers.get(r["answer"], 0) + 1
    print(f"  the card's question (card_format_question) as the game's own draws it over menu1: "
          f"{drawn} of {len(cs)} frames caught, "
          f"{sum(len(c['prims']) for c in cs)} primitives; {len(rs)} runs on scripted pads, "
          f"answers {dict(sorted(answers.items()))}")
    return 0 if drawn == len(cs) else 1


if __name__ == "__main__":
    sys.exit(main())
