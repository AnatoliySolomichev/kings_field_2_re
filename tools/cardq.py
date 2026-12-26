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

And on a pad that changes a blank at a time (`held_run`), the question's
loop with the pad's own two routines left in: `pad_drain_press` before each
read, while `pad_read_latch`'s latch says the last word held something,
looks at the pad a blank at a time until nothing is held or eight blanks
have gone, and gives up -- the read then takes the word still held, so a
button held on moves the answer again every ten blanks (the self-test holds
`menu.gd pad_blank` to every look, read and sound, at its blank).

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


# What card_format_question draws each frame: frame_begin, the answers
# (sub_80025b24), the plate, the labels, the frame, the buttons and their words.
DRAWN = (0x80026FE4, 0x80025B24, 0x80025F38, 0x800261DC, 0x80026ACC, 0x800269C0,
         0x80026570)


def held_run(ram, rng):
    """The question run whole with the pad's own two routines left in --
    `pad_drain_press` and `pad_read_latch` -- over a pad that changes a
    blank at a time: words held for a few blanks, some long enough for the
    drain to give up on, then the confirm or the cancel. PadRead hands the
    word of the blank it is asked in, VSync(0) and frame_end's wait move to
    the next blank, pad_wait_release waits blanks until nothing is held.
    Kept: every PadRead the two routines make, at its blank (`d` the drain's
    look, `r` the read); every sound at its blank; the answer, None when the
    pad ran out first (a press too short to fall on a read is missed)."""
    probe, _ = _cpu(ram, [])
    confirm, cancel = probe.rd(CONFIRM_MASK, 4), probe.rd(CANCEL_MASK, 4)
    script = []
    for _ in range(rng.randrange(1, 8)):
        w = rng.choice((UP, DOWN, DOWN, 0, 0, UP | DOWN, LEFT, 0x10, UP | confirm))
        script += [w] * rng.choice((1, 2, 3, 5, 8, 9, 10, 11, 12, 19, 21, 30))
    script += [rng.choice((confirm, confirm, cancel))] * rng.choice((1, 2, 3, 6, 12, 12, 16, 24))
    latch = rng.choice((0, 0, 1))
    cpu = mipsrun.menu_cpu(ram)
    blank = [0]
    pads, sounds = [], []
    limit = len(script) + 40

    def word():
        return script[blank[0]] if blank[0] < len(script) else 0

    def step(n):
        blank[0] += n
        if blank[0] > limit:
            raise Done()

    def vsync(c):
        mode = c.r[4] - (1 << 32) if c.r[4] & 0x80000000 else c.r[4]
        if mode == 0:
            step(1)
        elif mode > 1:
            step(mode)              # the blank after next, from the last VSync's
        return 0

    def pad(c):
        ra = c.r[31]
        kind = ("d" if PAD_DRAIN <= ra < PAD_DRAIN + 0x68 else
                "r" if PAD_LATCH <= ra < PAD_LATCH + 0x34 else "?")
        pads.append([blank[0], kind])
        return word()

    def wait(c):
        c.wr(mipsrun.GP + 0x34, 4, 0)
        while word() != 0:
            step(1)
        return 0

    def sound(c):
        sounds.append([blank[0], c.r[4]])
        return 0
    cpu.hooks[mipsrun.VSYNC] = vsync
    cpu.hooks[mipsrun.PAD_READ] = pad
    cpu.hooks[FRAME_END] = lambda c: step(1) or 0
    cpu.hooks[PAD_WAIT] = wait
    cpu.hooks[mipsrun.UI_SOUND] = sound
    for a in DRAWN:                   # the frames' drawing, which reads no pad
        cpu.hooks[a] = lambda c: 0
    cpu.wr(mipsrun.GP + 0x34, 4, latch)
    try:
        answer = cpu.call(QUESTION)
        answer = answer - (1 << 32) if answer & 0x80000000 else answer
    except Done:
        answer = None
    return {"screen": "question_held", "script": script, "latch": latch, "confirm": confirm,
            "cancel": cancel, "pads": pads, "sounds": sounds, "answer": answer}


# --- the title's screen -------------------------------------------------------

READ_OVERLAY_ARG2 = 0x8001FA60
OVERLAY_ARG2 = 0x800102FA        # the shell's byte: what the title menu chose
MESSAGE_BOX = 0x8001EB3C         # sub_8001eb3c (title, lines, n, x, y, w, h, legend)
TITLE_LIST = 0x8001FC5C          # sub_8001fc5c, the list of saves
CARD_STATE, CARD_LIST = 0x800280D4, 0x800281C4
WAIT_BUTTON = 0x80027A70


def title_run(ram, rng):
    """read_overlay_arg2 run whole over menu1 with the card stood in: the
    title menu's choice, card_state's answer (the same every time, as a file
    answers), sub_800281c4's -- 1 the card full -- and its count of saves,
    and what the list would answer. Kept: every box sub_8001eb3c is handed,
    with its lines' bytes; the button waits; the sounds; whether the list
    ran; the answer."""
    mipsrun.HEARD.clear()
    cpu, _left = _cpu(ram, [])
    arg2 = rng.choice((0, 1, 1, 1, 2))
    card = rng.choice((0, 0, 0, 2, 2, 1, 3))
    listed = rng.choice((0, 1))
    count = rng.choice((0, 0, 1, 3, 5))
    slot = rng.choice((-1, 0, 1, 4, 7))
    cpu.wr(OVERLAY_ARG2, 1, arg2)
    got = {"boxes": [], "waits": 0, "list": 0}

    def box(c):
        sp = c.r[29]
        n = c.r[6]
        got["boxes"].append([c.r[4], n, c.r[7]] + [c.rd(sp + o, 4) for o in (0x10, 0x14, 0x18, 0x1C)]
                            + [bytes(c.rd(c.r[5] + i, 1) for i in range(0x1C * n)).hex()])
        return 0

    def lister(c):
        c.wr(c.r[5], 4, count)
        return listed

    def the_list(c):
        got["list"] += 1
        return slot & 0xFFFFFFFF

    def wait(c):
        got["waits"] += 1
        return 1
    for a in (0x80027198, 0x80019AB4, 0x80028034, 0x80028090, 0x80027310):
        cpu.hooks[a] = lambda c: 0
    cpu.hooks[MESSAGE_BOX] = box
    cpu.hooks[CARD_STATE] = lambda c: card
    cpu.hooks[CARD_LIST] = lister
    cpu.hooks[TITLE_LIST] = the_list
    cpu.hooks[WAIT_BUTTON] = wait
    answer = cpu.call(READ_OVERLAY_ARG2)
    answer = answer - (1 << 32) if answer & 0x80000000 else answer
    return {"screen": "title", "arg2": arg2, "card": card, "listed": listed, "count": count,
            "slot": slot, "boxes": got["boxes"], "waits": got["waits"], "list": got["list"],
            "answer": answer, "heard": list(mipsrun.HEARD)}


def cases(n=40, runs=100, titles=120, seed=0x560):
    ram = _menu1()
    if ram is None:
        return [], [], []
    rng = random.Random(seed)
    return ([frame_case(ram, rng) for _ in range(n)], [run_case(ram, rng) for _ in range(runs)],
            [title_run(ram, rng) for _ in range(titles)])


def held_runs(n=300, seed=0x9D8):
    """`held_run` n times over menu1; [] without the snapshot."""
    ram = _menu1()
    if ram is None:
        return []
    rng = random.Random(seed)
    return [held_run(ram, rng) for _ in range(n)]


DATA_SCREEN, DATA_QUAD = 0x8003C9DC, 0x8003C868
DATA_STANDS = (0x80061E00, 0x80062284, 0x80062264, 0x80043B38)      # the seek, the read, its end, the TIM's upload


def data_card():
    """load_data_screen run whole, the disc and the screen stood in for: what it
    hands sub_8003c868 for each quad -- the corners, u, v, their extent, the
    page, the CLUT and the three colours."""
    with open(os.path.join(ROOT, "data", "symbols.json")) as fh:
        named = {v["name"]: int(a, 16) for a, v in json.load(fh).items() if a.startswith("0x") and "name" in v}
    import mips
    exe = mips.load("game")
    ram = bytearray(0x200000)
    ram[exe.base & 0x1FFFFF:(exe.base & 0x1FFFFF) + exe.size] = exe.bytes(exe.base, exe.size)
    cpu, quads = mipsrun.CPU(ram), []
    cpu.r[28] = mipsrun.GP
    cpu.hooks.update({a: lambda c: 0 for a in DATA_STANDS + tuple(
        named[k] for k in ("PutDispEnv", "PutDrawEnv", "SetDispMask", "DrawSync")) + (mipsrun.VSYNC,)})
    cpu.hooks[0x800648CC] = lambda c: 1                 # CdSearchFile: found
    cpu.hooks[DATA_QUAD] = lambda c: quads.append(
        list(c.r[4:8]) + [c.rd(c.r[29] + 0x10 + 4 * i, 4) for i in range(10)]) or 0
    cpu.call(DATA_SCREEN)
    return quads


def export(out_dir):
    cs, rs, ts = cases()
    hs = held_runs()
    with open(os.path.join(out_dir, "cardq.json"), "w") as fh:
        json.dump({"_note": "tools/cardq.py: card_format_question's frames as the game's own draws them "
                            "over menu1, and its runs on scripted pads, and on a pad that changes a "
                            "blank at a time with the drain and the latch the game's own; "
                            "read_overlay_arg2 run whole with the card stood in",
                   "cases": cs, "runs": rs, "titles": ts, "held": hs, "data_card": data_card()},
                  fh, separators=(",", ":"))
    return len(cs), len(rs) + len(ts) + len(hs)


def main():
    a = sys.argv[1:]
    if a and a[0] == "--export":
        n, r = export(a[1] if len(a) > 1 else os.path.join(ROOT, "out", "godot"))
        print(f"cardq.json: {n} frames, {r} runs")
        return 0
    print(f"  the Data Loading card, load_data_screen's own: {len(data_card())} quads handed to sub_8003c868")
    cs, rs, ts = cases()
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
    ways = {}
    for t in ts:
        k = (len(t["boxes"]), t["list"], t["answer"] >= 0)
        ways[k] = ways.get(k, 0) + 1
    print(f"  the title's screen (read_overlay_arg2) run whole over menu1, the card stood in: "
          f"{len(ts)} runs -- by (boxes, the list, a slot) {dict(sorted(ways.items()))}")
    hs = held_runs()
    gave_up = sum(1 for h in hs for i in range(1, len(h["pads"]))
                  if h["pads"][i][1] == "r" and h["pads"][i - 1][1] == "d"
                  and h["pads"][i][0] == h["pads"][i - 1][0]
                  and h["script"][h["pads"][i][0]:h["pads"][i][0] + 1] not in ([], [0]))
    print(f"  on a pad that changes a blank at a time, pad_drain_press and pad_read_latch the "
          f"game's own: {len(hs)} runs, {sum(1 for h in hs if h['answer'] is None)} with the "
          f"last press missed, {sum(len(h['pads']) for h in hs)} looks at the pad, "
          f"{gave_up} reads of a word held through the drain's eight blanks")
    return 0 if drawn == len(cs) else 1


if __name__ == "__main__":
    sys.exit(main())
