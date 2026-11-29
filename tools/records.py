#!/usr/bin/env python3
"""status/records' CONVERSATION, as the game's own code draws and runs it.

    python3 tools/records.py                 its frames and runs over menu1
    python3 tools/records.py --export DIR    records.json, stalk/<entry>.png and
                                             stalk/face<id>.png for the port

`text_pager` (`0x8001d944`) is menu_records' second line. It counts the
talkers the records have (`records_talkers`) and lists them
(`records_talker`); with none it draws `sub_80023ce8(-1)` three frames and
waits for any button, `ui_sound(0xe)`. Else it fetches the first talker's
page (`text_fetch_page`: STALK.T `0x348` + the talker -- its portrait, an
8-bit picture at VRAM (960, 464) -- and the list of its lines heard) and
draws the first line (`text_draw_page`: the page cleared, STALK.T
`records_line(k, j)` loaded at (960, 256)), then a pad word at a time: the
cancel ends it with `ui_sound(0xe)`; UP and DOWN go through the talker's
lines, LEFT and RIGHT through the talkers -- each with `ui_sound(0xc)`, at
the ends too -- and two frames of `sub_80023ce8(talker)`: the frame (0x1f,
0x20, 0x102, 0xb0), buttons 8 and 9 with "talk" and "character", the cancel
with "return", and the talker's line page (0xf8 by 0xc8 at (0x2c, 0x24),
page 0x1f, CLUT 0x7806, the text's colour, depth 0x1e; with the boxes clear
its shadow a pixel down and right, grey 0x10, 0x1f), the portrait (0x40 by
0x2f at (0x28, 0x98), UV (0, 0xd0) of page 0xbf, CLUT 0x7f80, grey 0x60) and
the talker's name (0x80011110, twelve bytes a talker) at (0x6b, 0x9a).

Each case strews the table and seq_state over menu1's RAM as
build_seq_index lays them, the disc's reads stood in for; a frame case keeps
the primitives of the frame after a few words that move, a run the words it
took up to the cancel, the sounds, and the STALK.T entries it read, in
order. The self-test (`godot/selftest.gd _records`) holds `menu.gd
records_open`, `records_press` and `records_frame` to them.
"""
import json
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mipsrun                                                       # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
TEXT_PAGER = 0x8001D944
SEQ_TABLE, SEQ_STATE = 0x80198468, 0x80198588
PAD_LATCH, PAD_DRAIN, PAD_WAIT = 0x800279A4, 0x800279D8, 0x80027A40
FRAME_END = 0x800270F8
READ_ENTRY_A = 0x80019CC4
STOOD = (0x800194F0, 0x8001A154, 0x80043B38, 0x80079BA0, 0x80019518, 0x80079D34)
CONFIRM_MASK, CANCEL_MASK = mipsrun.GP + 0x38, mipsrun.GP + 0x3C
CANCEL_GLYPH = mipsrun.GP + 0x44
PULSE2 = mipsrun.GP + 0x50
UP, RIGHT, DOWN, LEFT = 0x1000, 0x2000, 0x4000, 0x8000
BOX_SEMI = 0x801B25E4
NAMES = 0x80011110
FACE = 0x348


class Done(Exception):
    pass


def _menu1():
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    return open(path, "rb").read() if os.path.exists(path) else None


def strew(cpu, rng):
    """The table and seq_state as build_seq_index lays them out, strewn: up
    to 0x2f records of talkers the names table has, each run of lines heard
    (3), passed over (0) or not yet (0xff), ending in 0xff; now and then no
    run, and now and then nothing heard at all."""
    n = rng.choice((0, 1, 2, 3, 6, 12, 20, rng.randrange(0x2F)))
    ids = [rng.choice((0x20, 0x21, 1, 2, 7, 0xF, 0x24, 0x25, 0, 3, rng.randrange(0x30)))
           for _ in range(n)]
    off = 0
    for i in range(0x3C0):
        cpu.wr(SEQ_STATE + i, 1, 0xFF)
    for k in range(n):
        t = SEQ_TABLE + 6 * k
        cpu.wr(t, 1, ids[k])
        cpu.wr(t + 1, 1, 0)
        cpu.wr(t + 2, 2, rng.choice((0, 0x40, 0x200, rng.randrange(0x340))))
        count = rng.randrange(0, 12)
        if rng.random() < 0.08 or off + count + 1 >= 0x3C0:
            cpu.wr(t + 4, 2, 0xFFFF)
            continue
        cpu.wr(t + 4, 2, off)
        # as seq_lookup leaves a run: the lines up to the last heard 0 or 3,
        # that last one 3, the rest not yet heard
        heard = rng.randrange(count + 1) if rng.random() < 0.8 else 0
        for i in range(count):
            v = (3 if i == heard - 1 else rng.choice((3, 3, 0))) if i < heard else 0xFF
            cpu.wr(SEQ_STATE + off + i, 1, v)
        cpu.wr(SEQ_STATE + off + count, 1, 0xFF)
        off += count + 1
    cpu.wr(SEQ_TABLE + 6 * n, 1, 0xFF)
    table = bytes(cpu.rd(SEQ_TABLE + i, 1) for i in range(0x120))
    state = bytes(cpu.rd(SEQ_STATE + i, 1) for i in range(0x3C0))
    return table.hex(), state.hex()


def _cpu(ram, words):
    cpu = mipsrun.menu_cpu(ram)
    left = list(words)
    reads = []
    cpu.hooks[mipsrun.VSYNC] = lambda c: (c.wr(mipsrun.GP + 0x1C, 4, 0), 0)[1]
    cpu.hooks[PAD_WAIT] = lambda c: 0
    cpu.hooks[PAD_DRAIN] = lambda c: 0
    cpu.hooks[PAD_LATCH] = lambda c: left.pop(0) if left else 0
    for a in STOOD:
        cpu.hooks[a] = lambda c: 0x801F0000

    def read_a(c):
        reads.append(c.r[5] & 0xFFFF)
        return 0x1000
    cpu.hooks[READ_ENTRY_A] = read_a
    return cpu, left, reads


def frame_case(ram, rng):
    """The frame after a few words that move through the lines and the
    talkers: the screen as it stands, and the entries read to get there."""
    import gpuframe
    words = [rng.choice((UP, DOWN, DOWN, LEFT, RIGHT, RIGHT, 0)) for _ in range(rng.randrange(1, 7))]
    cpu, _left, reads = _cpu(ram, words)
    table, state = strew(cpu, rng)
    semi = rng.choice((0, 1))
    cpu.wr(BOX_SEMI, 1, semi)
    pulse = rng.randrange(0x60)
    cpu.wr(0x80000000 | mipsrun.PULSE, 4, (pulse - 1) % 0x60)
    cpu.wr(mipsrun.GP + 0x54, 4, 0xFFFFFFFF)
    got = {"frames": 0}

    def frame_end(c):
        # the last frame drawn: with no talker the pager draws three and goes
        # at the first button, before the frame after the words
        got["frames"] += 1
        buf = c.ram[0x1AEAE8]
        got["prims"] = mipsrun.two_d(gpuframe.frame(c.ram, buf))
        got["pulse"] = c.rd(0x80000000 | mipsrun.PULSE, 4)
        got["pulse2"] = c.rd(PULSE2, 4)
        if got["frames"] == 2 * len(words) - 1:
            raise Done()
        return 0
    cpu.hooks[FRAME_END] = frame_end
    try:
        cpu.call(TEXT_PAGER)
    except Done:
        pass
    return {"screen": "records", "words": words, "table": table, "state": state, "semi": semi,
            "pulse": got.get("pulse"), "pulse2": got.get("pulse2"),
            "cancel": cpu.rd(CANCEL_GLYPH, 4), "reads": list(reads),
            "prims": [[d, p] for d, p in got.get("prims", [])]}


def run_case(ram, rng):
    """The pager run whole on scripted words ending in the cancel: the words
    it took, the sounds, and the STALK.T entries it read, in order."""
    probe, _, _ = _cpu(ram, [])
    confirm, cancel = probe.rd(CONFIRM_MASK, 4), probe.rd(CANCEL_MASK, 4)
    words = [rng.choice((UP, DOWN, LEFT, RIGHT, 0, 0x10, UP | LEFT, confirm))
             for _ in range(rng.randrange(0, 14))]
    words.append(rng.choice((cancel, cancel, cancel | UP)))
    mipsrun.HEARD.clear()
    cpu, left, reads = _cpu(ram, words)
    table, state = strew(cpu, rng)
    cpu.hooks[FRAME_END] = lambda c: 0
    cpu.call(TEXT_PAGER)
    return {"screen": "records_run", "words": words, "used": len(words) - len(left),
            "table": table, "state": state, "confirm": confirm, "cancel": cancel,
            "heard": list(mipsrun.HEARD), "reads": list(reads)}


def cases(n=40, runs=100, seed=0x1D944):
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


def names(e=None):
    """sub_80023ce8's names, twelve bytes a talker from 0x80011110, each to its
    NUL; and the two words beside buttons 8 and 9."""
    import mips
    e = e or mips.load("game")

    def c_string(at, n):
        return list(bytes(e.bytes(at, n)).split(b"\0")[0])
    return {"names": [c_string(NAMES + 12 * k, 12) for k in range(0x30)],
            "talk": c_string(0x8009C2A0, 8), "character": c_string(0x80011350, 16)}


def face(arc, entry):
    """RGBA rows, 64 x 256: the portrait an STALK.T entry loads -- an 8-bit
    picture with its 256 colours -- where page 0xbf's UV take it, from v 0xd0
    (VRAM (960, 464)); above it clear."""
    raw = arc.raw(entry)
    off, clut, pix = 0, [0] * 256, None
    while raw and off + 8 <= len(raw):
        magic, flags = struct.unpack_from("<II", raw, off)
        if magic != 0x10:
            break
        p = off + 8
        if flags & 8:
            ln, x, y, w, h = struct.unpack_from("<I4H", raw, p)
            clut = list(struct.unpack_from(f"<{w}H", raw, p + 12))
            p += ln
        ln, x, y, w, h = struct.unpack_from("<I4H", raw, p)
        pix = (x, y, w, h, raw[p + 12:p + 12 + 2 * w * h])
        off = p + ln
    out = [(0, 0, 0, 0)] * (64 * 256)
    if pix is None:
        return out
    x, y, w, h, data = pix
    for row in range(h):
        for col in range(2 * w):
            u, v = 2 * (x - 960) + col, (y - 256) + row
            if not (0 <= u < 64 and 0 <= v < 256):
                continue
            c = clut[data[row * 2 * w + col]]
            if c == 0:
                continue
            r, g, b = (c & 31) << 3, ((c >> 5) & 31) << 3, ((c >> 10) & 31) << 3
            out[v * 64 + u] = (r | r >> 5, g | g >> 5, b | b >> 5, 255)
    return out


def export_pages(out_dir):
    """stalk/<entry>.png for every STALK.T entry below 0x348 -- the lines, as
    text_draw_page lays one at (960, 256) -- and stalk/face<id>.png for the
    talkers' portraits, 0x348 + id. Kept when already there."""
    import readables
    import tim
    from tarc import TArc
    arc = TArc(os.path.join(ROOT, "extract", "CD", "COM", "STALK.T"))
    os.makedirs(os.path.join(out_dir, "stalk"), exist_ok=True)
    made = 0
    for entry in range(len(arc.off) - 1):
        if entry < FACE:
            png = os.path.join(out_dir, "stalk", f"{entry}.png")
            if not os.path.exists(png):
                tim.write_png(png, readables.PAGE_W, readables.PAGE_H, readables.page_entry(arc, entry))
                made += 1
        else:
            png = os.path.join(out_dir, "stalk", f"face{entry - FACE}.png")
            if not os.path.exists(png):
                tim.write_png(png, 64, 256, face(arc, entry))
                made += 1
    return made


def export(out_dir):
    export_pages(out_dir)
    cs, rs = cases()
    with open(os.path.join(out_dir, "records.json"), "w") as fh:
        json.dump({"_note": "tools/records.py: text_pager's frames as the game's own draws them "
                            "over menu1, and its runs on scripted pads", "cases": cs, "runs": rs},
                  fh, separators=(",", ":"))
    return len(cs), len(rs)


def main():
    a = sys.argv[1:]
    if a and a[0] == "--export":
        n, r = export(a[1] if len(a) > 1 else os.path.join(ROOT, "out", "godot"))
        print(f"records.json: {n} frames, {r} runs")
        return 0
    cs, rs = cases()
    if not cs:
        print("  no menu1 snapshot to run CONVERSATION over")
        return 0
    drawn = sum(1 for c in cs if c["prims"])
    reads = sum(len(r["reads"]) for r in rs)
    print(f"  status/records' CONVERSATION (text_pager) as the game's own draws it over menu1: "
          f"{drawn} of {len(cs)} frames caught, {sum(len(c['prims']) for c in cs)} primitives; "
          f"{len(rs)} runs on scripted pads, {reads} STALK.T entries read")
    return 0 if drawn == len(cs) else 1


if __name__ == "__main__":
    sys.exit(main())
