#!/usr/bin/env python3
"""The fairy's map view (thing 96), as the game's own code draws it.

    python3 tools/mapview.py                 its frames over menu1, by the game's own code,
                                             and the papers' (things 95, 97..100)
    python3 tools/mapview.py --export DIR    mapview.json and map/<level>.png for the port

`sub_8001babc` is what `menu_use_item` runs for thing 0x60, the fairy's map
("the map will automatically chart which roads have been traveled"). It
reads `ITEM.T[0x2d1 + level_loaded]` into VRAM (960, 256), runs
`map_mark_seen`, and then draws a frame until a button:

  * `ui_draw_map` (`0x8001bd48`): for each of the level's rectangles whose
    bit is set, from the last slot, a quad of the picture -- at (x + 0x50,
    0xc4 - z - h), UV (x, 0xa0 - z - h), its own size, grey 0x7f, page 0x1f,
    CLUT 0x7806, depth 0x1e: the picture uncovered where the player has been;
  * the player's arrow: page 0x1e, CLUT 0x7e45, 15 by 15, UV (0x80 + 16 * e,
    0x90) for the eighth `e` of the view's yaw, at ((x >> 10) + 0x48, 0xbc -
    (z >> 10)) -- a fixed (0x98, 0x70) on levels 25 and 27 -- its grey the
    pulse's triangle plus 0x80, depth 0x1d;
  * the box behind (`sub_80026e4c`, here (0x32, 0x1a, 0xdc, 0xb4)): one quad
    of page 0x1c under CLUT 0x7b05, UV (0, 0x30) to (0x80, 0xf8) stretched
    over it, grey 0x40, semi-transparent as the menus' boxes are set
    (0x801b25e4), depth 0x32; and the same again on page 0x3c, always
    semi-transparent, depth 0x31;
  * the cancel button at (0x80, 0xd6) and "return" at (0x8a, 0xd6).

Each case puts into menu1's RAM a level, its rectangles where level_load
puts them, the seen bits and the walked cells at random, the player's place
and the view's yaw, the pulse and the boxes' byte; runs `sub_8001babc` with
the disc, its wait, the picture's upload and the pad stood in for; and keeps
the primitives of its first frame (`mipsrun.two_d`) and the seen bits its
`map_mark_seen` left. Nothing of this project's in between: the self-test
(`godot/selftest.gd _map_view`) holds `menu.gd map_view` to them.
"""
import json
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mipsrun                                                       # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
MAP_VIEW = 0x8001BABC
PAPER_VIEW = 0x8001B5C4          # the papers' view: things 95, 97..100
BRIGHT = 0x801B25E1              # OPTION 1's brightness, which the papers are lit by
PAPERS = (0x5F, 0x61, 0x62, 0x63, 0x64)
KEY_VIEW = 0x8001C030            # Ichrius' key's choice of where to go (thing 0x85)
PAD_LATCH, PAD_DRAIN, PAD_WAIT = 0x800279A4, 0x800279D8, 0x80027A40
CONFIRM_MASK, CANCEL_MASK = mipsrun.GP + 0x38, mipsrun.GP + 0x3C
UP, RIGHT, DOWN, LEFT = 0x1000, 0x2000, 0x4000, 0x8000
LEVEL_LOADED, SEEN, WALKED, RECTS = 0x8018FADD, 0x801B56CC, 0x801B594C, 0x801BA6FC
POS_X, POS_Z, VIEW_YAW = 0x801B25F0, 0x801B25F8, 0x801B260A
BOX_SEMI = 0x801B25E4            # OPTION 2's last byte: the menus' boxes clear (1) or solid (0)
CANCEL = mipsrun.GP + 0x44       # the cancel button's glyph, as ui_button is handed it
PICTURE = 0x2D1                  # ITEM.T 0x2d1 + level


class Done(Exception):
    pass


def run(ram, rng, thing=0x60):
    """One case over a copy of `ram`: the map's view (thing 0x60) or a
    paper's (sub_8001b5c4), its first frame and the seen bits after."""
    import gpuframe
    import levelmap
    cpu = mipsrun.menu_cpu(ram)
    # the kingdom's map draws the player only on the first twelve levels
    lv = rng.randrange(12) if thing == 0x5F and rng.random() < 0.7 else rng.randrange(28)
    rects = levelmap.raw_rects(lv)
    cpu.ram[RECTS & 0x1FFFFF:(RECTS & 0x1FFFFF) + len(rects)] = rects
    cpu.wr(LEVEL_LOADED, 1, lv)
    seen = bytes(rng.randrange(256) if rng.random() < 0.5 else 0 for _ in range(32 * 20))
    cpu.ram[SEEN & 0x1FFFFF:(SEEN & 0x1FFFFF) + len(seen)] = seen
    density = rng.choice((0.0, 0.0, 0.01, 0.1))
    walked = bytes(sum(1 << b for b in range(8) if rng.random() < density) for _ in range(800))
    cpu.ram[WALKED & 0x1FFFFF:(WALKED & 0x1FFFFF) + len(walked)] = walked
    px = rng.choice((rng.randrange(80 << 11), rng.randrange(-0x2000, 0x2000)))
    pz = rng.choice((rng.randrange(80 << 11), rng.randrange(-0x2000, 0x2000)))
    cpu.wr(POS_X, 4, px & 0xFFFFFFFF)
    cpu.wr(POS_Z, 4, pz & 0xFFFFFFFF)
    yaw = rng.randrange(0x10000)
    cpu.wr(VIEW_YAW, 2, yaw)
    semi = rng.choice((0, 1))
    cpu.wr(BOX_SEMI, 1, semi)
    bright = rng.choice((0x80, 0x80, 0x60, 0x81, 0x84, 0xC0, 0xFF, rng.randrange(256)))
    cpu.wr(BRIGHT, 1, bright)
    pulse = rng.randrange(0x60)
    cpu.wr(0x80000000 | mipsrun.PULSE, 4, (pulse - 1) % 0x60)
    cpu.wr(mipsrun.GP + 0x54, 4, 0xFFFFFFFF)          # not just moved
    cancel = cpu.rd(CANCEL, 4)
    confirm_glyph = cpu.rd(mipsrun.GP + 0x40, 4)
    got = {}

    def vsync(c):
        c.wr(mipsrun.GP + 0x1C, 4, 0)                    # the read is done
        return 0

    def frame_end(c):
        buf = c.ram[0x1AEAE8]                            # draw_buffer_index
        got["prims"] = mipsrun.two_d(gpuframe.frame(c.ram, buf))
        raise Done()
    cpu.hooks[mipsrun.VSYNC] = vsync
    cpu.hooks[0x80019CC4] = lambda c: 0x2000             # read_entry_a: the entry's size
    cpu.hooks[0x800194F0] = lambda c: 0x801F0000          # the buffer it is read into
    cpu.hooks[0x80027D88] = lambda c: 0                  # read_entry_c: the read
    cpu.hooks[0x80043B38] = lambda c: 0                  # the picture into VRAM
    cpu.hooks[0x80019518] = lambda c: 0                  # free_resource
    cpu.hooks[0x80027A40] = lambda c: 0                  # pad_wait_release
    cpu.hooks[0x800279A4] = lambda c: 0                  # pad_read_latch
    cpu.hooks[0x800270F8] = frame_end
    try:
        if thing == 0x60:
            cpu.call(MAP_VIEW)
        elif thing == 0x85:
            cpu.call(KEY_VIEW)
        else:
            cpu.call(PAPER_VIEW, thing)
    except Done:
        pass
    after = bytes(cpu.ram[SEEN & 0x1FFFFF:(SEEN & 0x1FFFFF) + 32 * 20])
    case = {"screen": {0x60: "map", 0x85: "key"}.get(thing, "paper"), "thing": thing, "level": lv,
            "rects": rects.hex(), "seen": seen.hex(), "walked": walked.hex(), "x": px,
            "z": pz, "yaw": yaw, "semi": semi, "bright": bright, "pulse": pulse,
            "cancel": cancel, "confirm_glyph": confirm_glyph, "seen_after": after.hex(),
            "prims": [[d, p] for d, p in got.get("prims", [])]}
    return case


def cases(n=40, seed=0x60):
    """n frames of the map's view, then n of the papers', each paper n / 5."""
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        return []
    ram = open(path, "rb").read()
    rng = random.Random(seed)
    return [run(ram, rng) for _ in range(n)] + \
        [run(ram, rng, PAPERS[k % len(PAPERS)]) for k in range(n)] + \
        [run(ram, rng, 0x85) for _ in range(n // 2)]


def key_run(ram, rng):
    """Ichrius' key's choice run whole on a scripted pad: the level it opens
    on, the words pad_read_latch hands it -- the four ways and others, then
    the confirm or the cancel -- and what it answers, the words it took and
    the sounds it asked for."""
    mipsrun.HEARD.clear()
    cpu = mipsrun.menu_cpu(ram)
    lv = rng.randrange(28)
    cpu.wr(LEVEL_LOADED, 1, lv)
    confirm, cancel = cpu.rd(CONFIRM_MASK, 4), cpu.rd(CANCEL_MASK, 4)
    words = [rng.choice((UP, DOWN, LEFT, RIGHT, UP, DOWN, LEFT, RIGHT, 0, 0x10, UP | LEFT))
             for _ in range(rng.randrange(0, 40))]
    words.append(rng.choice((confirm, confirm, cancel)))
    left = list(words)

    def latch(c):
        return left.pop(0) if left else confirm
    cpu.hooks[mipsrun.VSYNC] = lambda c: (c.wr(mipsrun.GP + 0x1C, 4, 0), 0)[1]
    cpu.hooks[0x80019CC4] = lambda c: 0x2000
    cpu.hooks[0x800194F0] = lambda c: 0x801F0000
    cpu.hooks[0x80027D88] = lambda c: 0
    cpu.hooks[0x80043B38] = lambda c: 0
    cpu.hooks[0x80019518] = lambda c: 0
    cpu.hooks[PAD_WAIT] = lambda c: 0                    # pad_wait_release
    cpu.hooks[0x80027A70] = lambda c: 0
    cpu.hooks[PAD_LATCH] = latch
    cpu.hooks[PAD_DRAIN] = lambda c: 0                   # pad_drain_press
    cpu.hooks[0x800270F8] = lambda c: 0                  # frame_end: the GPU's, not the choice's
    answer = cpu.call(KEY_VIEW)
    answer = answer - (1 << 32) if answer & 0x80000000 else answer
    return {"screen": "key_run", "level": lv, "words": words, "used": len(words) - len(left),
            "answer": answer, "confirm": confirm, "cancel": cancel,
            "heard": list(mipsrun.HEARD)}


def key_runs(n=200, seed=0x85):
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        return []
    ram = open(path, "rb").read()
    rng = random.Random(seed)
    return [key_run(ram, rng) for _ in range(n)]


def paper_entry(thing):
    """sub_8001b5c4's ITEM.T entry for a paper: 95's 0x2f1, 99's 0x2f2, the rest 0x2f3."""
    return 0x2F1 if thing == 0x5F else (0x2F2 if thing == 0x63 else 0x2F3)


def view_model(thing, level, words):
    """The map's view (thing 0x60, sub_8001babc) or a paper's
    (sub_8001b5c4) on `words`: the ITEM.T entry it reads -- 0x2d1 + the
    level for the map, paper_entry for a paper -- then two frames, then a
    pad word each frame until one is not 0; 0x80027a70 and pad_wait_release
    after it, no sound, and the model's state word (gp+0x1c) left 0.
    (the entry, the words read, whether it returned)."""
    entry = PICTURE + level if thing == 0x60 else paper_entry(thing)
    for k, w in enumerate(words):
        if w:
            return entry, k + 1, True
    return entry, len(words), False


def view_run(ram, rng):
    """The map's view or a paper's run whole over `ram` on a scripted pad --
    words of nothing, then anything -- against view_model: the entry asked,
    the words read, whether it returned, gp+0x1c after and the sounds."""
    mipsrun.HEARD.clear()
    cpu = mipsrun.menu_cpu(ram)
    thing = rng.choice((0x60, 0x60) + PAPERS)
    lv = rng.randrange(28)
    rects = __import__("levelmap").raw_rects(lv)
    cpu.ram[RECTS & 0x1FFFFF:(RECTS & 0x1FFFFF) + len(rects)] = rects
    cpu.wr(LEVEL_LOADED, 1, lv)
    cpu.wr(mipsrun.GP + 0x1C, 4, rng.choice((0, 2, 3)))
    words = [0] * rng.randrange(0, 8) + [rng.choice((UP, 0x10, 0x20, 0x40, 0x800, 0x100, 0))
                                         for _ in range(rng.randrange(1, 4))]
    left = list(words)
    asked = []

    def latch(c):
        if not left:
            raise Done()
        return left.pop(0)

    def read_a(c):
        asked.append(c.r[5])
        return 0x2000
    cpu.hooks[mipsrun.VSYNC] = lambda c: (c.wr(mipsrun.GP + 0x1C, 4, 0), 0)[1]
    cpu.hooks[0x80019CC4] = read_a
    cpu.hooks[0x800194F0] = lambda c: 0x801F0000
    cpu.hooks[0x80027D88] = lambda c: 0
    cpu.hooks[0x80043B38] = lambda c: 0
    cpu.hooks[0x80019518] = lambda c: 0
    cpu.hooks[PAD_WAIT] = lambda c: 0
    cpu.hooks[0x80027A70] = lambda c: 0
    cpu.hooks[PAD_LATCH] = latch
    cpu.hooks[0x800270F8] = lambda c: 0
    try:
        if thing == 0x60:
            cpu.call(MAP_VIEW)
        else:
            cpu.call(PAPER_VIEW, thing)
        returned = True
    except Done:
        returned = False
    game = (asked, len(words) - len(left), returned, cpu.rd(mipsrun.GP + 0x1C, 4),
            list(mipsrun.HEARD))
    entry, used, ret = view_model(thing, lv, words)
    model = ([entry], used, ret, 0, [])
    return {"screen": "view_run", "thing": thing, "level": lv, "words": words, "entry": entry,
            "used": used, "returned": ret, "alike": game == model,
            "game": None if game == model else repr(game)}


def view_runs(n=200, seed=0x2D1):
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        return []
    ram = open(path, "rb").read()
    rng = random.Random(seed)
    return [view_run(ram, rng) for _ in range(n)]


def export_pictures(out_dir):
    """map/<level>.png: each level's ITEM.T[0x2d1 + level], 256 x 208, as it
    lies in VRAM from (960, 256) -- the page ui_draw_map's quads take from."""
    import readables
    import tim
    arc = readables.archive(6)
    os.makedirs(os.path.join(out_dir, "map"), exist_ok=True)
    made = 0
    for lv in range(28):
        entry = PICTURE + lv
        if entry + 1 >= len(arc.off):
            continue
        tim.write_png(os.path.join(out_dir, "map", f"{lv}.png"), readables.PAGE_W,
                      readables.PAGE_H, readables.page_entry(arc, entry))
        made += 1
    # and the papers' three pages, item/<entry>.png
    os.makedirs(os.path.join(out_dir, "item"), exist_ok=True)
    for entry in sorted({paper_entry(t) for t in PAPERS}):
        if entry + 1 < len(arc.off):
            tim.write_png(os.path.join(out_dir, "item", f"{entry}.png"), readables.PAGE_W,
                          readables.PAGE_H, readables.page_entry(arc, entry))
            made += 1
    return made


def export(out_dir):
    cs = cases()
    runs = key_runs()
    views = view_runs(60)
    with open(os.path.join(out_dir, "mapview.json"), "w") as fh:
        json.dump({"_note": "tools/mapview.py: the first frames of the fairy's map's view, the "
                            "papers' and Ichrius' key's as the game's own draws them over menu1, "
                            "the seen bits the map's map_mark_seen leaves, and the key's choice "
                            "run whole on scripted pads, and the map's and the papers' views "
                            "run whole", "cases": cs, "runs": runs, "views": views},
                  fh, separators=(",", ":"))
    return len(cs) + len(runs), export_pictures(out_dir)


def main():
    a = sys.argv[1:]
    if a and a[0] == "--export":
        n, pics = export(a[1] if len(a) > 1 else os.path.join(ROOT, "out", "godot"))
        print(f"mapview.json: {n} frames; map/: {pics} pictures")
        return 0
    cs = cases()
    if not cs:
        print("  no menu1 snapshot to run the map view over")
        return 0
    maps = [c for c in cs if c["screen"] == "map"]
    papers = [c for c in cs if c["screen"] == "paper"]
    prims = [len(c["prims"]) for c in maps]
    marked = sum(c["seen"] != c["seen_after"] for c in maps)
    print(f"  the fairy's map view, the game's own sub_8001babc over menu1: {len(maps)} first "
          f"frames, {min(prims)} to {max(prims)} primitives; {marked} of them marked more "
          f"rectangles seen as it opened; the papers' (sub_8001b5c4) {len(papers)} first "
          f"frames, {min(len(c['prims']) for c in papers)} to "
          f"{max(len(c['prims']) for c in papers)} primitives; Ichrius' key's "
          f"(sub_8001c030) {sum(c['screen'] == 'key' for c in cs)} first frames")
    runs = key_runs()
    print(f"  Ichrius' key's choice run whole on scripted pads: {len(runs)} runs, "
          f"{sum(r['answer'] >= 0 for r in runs)} answered a place, "
          f"{sum(r['answer'] < 0 for r in runs)} cancelled")
    views = view_runs()
    alike = sum(v["alike"] for v in views)
    print(f"  the map's and the papers' views (sub_8001babc, sub_8001b5c4) run whole on "
          f"scripted pads against view_model: {alike} of {len(views)} runs alike -- the entry, "
          f"the words read, the model's state word left 0, no sound")
    bad = next((v for v in views if not v["alike"]), None)
    if bad:
        print(f"  first difference: thing {bad['thing']:#x} level {bad['level']}: game "
              f"{bad['game']}, model {[bad['entry']]} {bad['used']} {bad['returned']}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
