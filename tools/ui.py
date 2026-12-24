#!/usr/bin/env python3
"""The menus' drawing, primitive for primitive.

    python3 tools/ui.py            the "use item" screen against inv1 and inv2
    python3 tools/ui.py --check    the counts alone

Every menu screen is built out of a handful of routines that file sprites and
POLY_FT4s into the ordering table (`tools/gpuframe.py` reads a frame of them
back out of a snapshot). With GAME.EXE's `$gp` at **0x8009c214** -- found in
the menu snapshots, where gp + 0x58..0x68 hold the colours the frame was drawn
in and gp + 0x38..0x44 what the menu's opening wrote there -- they are:

    ui_draw_label (0x800261dc)  a label: a DR_TPAGE at depth 4, then per glyph
        a sprite at (x - 1, y - 1) in the text colour (gp + 0x5c..0x64) at
        depth 2 and one at (x, y) in the shadow's (gp + 0x68) at depth 3;
        7 to a glyph, the cell u = (g & 15) * 8, v = (g >> 4) * 15
    sub_8002636c                a number the same way, from the style's
        column: a code under 11 at v = 15 * code, the rest 7 to the right
    sub_80025f38                a label's plate: a quad (x - 6, y - 6) the
        record's size, at depth 50
    sub_80026acc                a frame: corners 33 square, edges 28 long,
        out of records 9 to 17 at 0x8007e588, at depth 50 -- and a frame lower
        than 66 draws its middle row at a negative height, as the game does
    ui_panel (0x80025468)       a list: its title, its rows from x + 13 and
        y + 8 + 16 * row, the columns its mode asks for, the frame, the
        selected row's bar (record 8, depth 49, its colour pulsing with
        gp + 0x4c) and the button legend
    sub_800269c0, sub_80026570  the legend: a 16-square button at depth 6, and
        8-square ASCII letters at depth 5

The "use item" screen (`0x8001aa84`) lists the things 95..149 carried in
inventory_a (`0x8001aea4`), and `ui_menu_label` (`0x80027688`) sets the list
to x 27, y 147, 3 rows of 24-letter names.
"""
import os
import struct
import sys
from collections import defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
GP = 0x8009C214
NAMES = 0x8007F620            # 24-byte rows of glyph codes, item by item
INVENTORY_A = 0x800C85E8
LABEL_STYLE = 0x8007E570      # page 29, the 7 x 15 font
NUMBER_STYLE = 0x8007E564     # page 29, the digits' column
SMALL_STYLE = 0x8007E57C      # page 28, the 8 x 8 letters
RECORDS = 0x8007E588          # 12-byte pieces: tpage, clut, u, v, w, h


def exe():
    import mips
    return mips.load("game")


def record(e, a):
    """(tpage, clut, u, v, w, h) of a 12-byte descriptor."""
    return struct.unpack("<6h", e.bytes(a, 12))


class Frame:
    """An ordering table being filled: add() files at the head of a depth's
    list, as AddPrim does, and order() is the order the GPU draws them."""

    def __init__(self):
        self.ot = defaultdict(list)

    def add(self, depth, prim):
        self.ot[depth].append(prim)

    def tpage(self, depth, tpage):
        self.ot[depth + 1].append({"kind": "tpage", "tpage": tpage})

    def order(self):
        out = []
        tp = None
        for depth in sorted(self.ot, reverse=True):
            for p in reversed(self.ot[depth]):
                if p["kind"] == "tpage":
                    tp = p["tpage"]
                    continue
                q = dict(p)
                if q["kind"] == "sprite":
                    q["tpage"] = tp
                out.append((depth, q))
        return out


class Look:
    """The colours and switches the drawing reads: gp + 0x58 the boxes, + 0x5c
    the text, + 0x68 the shadow, + 0x4c the bar's pulse, + 0x50 a second
    pulse frame_begin steps beside it and never puts back (OPTION 2's values
    light with it), + 0x40 and + 0x44 the confirm and cancel buttons;
    0x801b25e4 the boxes' semi-transparency, 0x801b25e1 the brightness."""

    def __init__(self, ram=None):
        def w(off):
            return struct.unpack_from("<I", ram, (GP + off) & 0x1FFFFF)[0]
        if ram is None:
            self.box, self.text, self.shadow, self.pulse = 0x78, 0x80, 0x30, 0
            self.confirm, self.cancel, self.semi, self.bright = 3, 1, 1, 0x80
            self.pulse2 = 0
            return
        self.box, self.text, self.shadow = w(0x58) & 0xFF, w(0x5C) & 0xFF, w(0x68) & 0xFF
        self.pulse = w(0x4C)
        self.pulse2 = w(0x50)
        self.confirm, self.cancel = w(0x40), w(0x44)
        self.semi = ram[0x801B25E4 & 0x1FFFFF]
        self.bright = ram[0x801B25E1 & 0x1FFFFF]


def rgb(v):
    return v | (v << 8) | (v << 16)


def sprite(x, y, w, h, u, v, clut, colour):
    return {"kind": "sprite", "x": x, "y": y, "w": w, "h": h, "u": u & 0xFF,
            "v": v & 0xFF, "clut": clut, "rgb": colour}


def quad(x, y, w, h, u, v, uw, vh, tpage, clut, colour, semi):
    """ui_prim_quad's corners (x, y) (x+w, y) (x, y+h) (x+w, y+h)."""
    return {"kind": "quad", "pts": [(x, y), (x + w, y), (x, y + h), (x + w, y + h)],
            "uvs": [(u & 0xFF, v & 0xFF), ((u + uw) & 0xFF, v & 0xFF),
                    (u & 0xFF, (v + vh) & 0xFF), ((u + uw) & 0xFF, (v + vh) & 0xFF)],
            "tpage": tpage, "clut": clut, "rgb": colour, "semi": bool(semi)}


def draw_label(f, look, style, x, y, glyphs):
    """ui_draw_label (0x800261dc)."""
    tpage, clut, _u, _v, w, h = style
    f.tpage(3, tpage)
    for i, g in enumerate(glyphs):
        if g == 0xFF:
            break
        u, v = (g & 0xF) << 3, (g >> 4) * 15
        f.add(2, sprite(x + 7 * i - 1, y - 1, w, h, u, v, clut, rgb(look.text)))
        f.add(3, sprite(x + 7 * i, y, w, h, u, v, clut, rgb(look.shadow)))


def draw_number(f, look, style, x, y, chars):
    """sub_8002636c: a number, its codes from the style's column."""
    tpage, clut, su, _v, w, h = style
    f.tpage(3, tpage)
    for i, c in enumerate(chars):
        if c == 0xFF:
            break
        u, v = (su, c * 15) if c < 0xB else (su + 7, (c - 0xB) * 15)
        f.add(2, sprite(x + 7 * i - 1, y - 1, w, h, u, v, clut, rgb(look.text)))
        f.add(3, sprite(x + 7 * i, y, w, h, u, v, clut, rgb(look.shadow)))


def number_digits(value, n, fill, mode):
    """number_digits (0x800277c0): value as n digits right-aligned, the rest
    0xa (fill 0) or 0, with mode 1's 'x' in front, mode 2's 0xd behind and
    the prefixes of modes 3 to 5. A negative value's digits are its
    remainders towards 0 as bytes: -1 is one 0xff, which ends the string."""
    ln = n + {1: 1, 2: 1, 3: 2, 5: 2, 4: 3}.get(mode, 0)
    out = [0xA if fill == 0 else 0] * ln + [0xFF]
    last = ln - 1
    if mode == 1:
        out[0] = 0x13
    elif mode == 2:
        out[ln - 1] = 0xD
        last = ln - 2
    elif mode == 3:
        out[0], out[1] = 0xF, 0x10
    elif mode == 4:
        out[0], out[1], out[2] = 0xC, 0x12, 0x10
    elif mode == 5:
        out[0], out[1] = 0xE, 0x11
    # the division is the CPU's, towards 0, and the digit a byte: -1 leaves
    # 0xff, which ends the string there
    i = last
    while i >= 0:
        q = value // 10 if value >= 0 else -((-value) // 10)
        out[i] = (value - 10 * q) & 0xFF
        value = q
        if value == 0:
            break
        i -= 1
    return out


def title_plate(f, look, rec, x, y):
    """sub_80025f38: the plate under a label."""
    tpage, clut, u, v, w, h = rec
    f.add(50, quad(x - 6, y - 6, w, h, u, v, w, h, tpage, clut, rgb(look.box), look.semi))


def frame(f, look, e, x, y, w, h):
    """sub_80026acc: a frame of w x h out of records 9..17 at 0x8007e588."""
    def rec(k):
        return record(e, RECORDS + 12 * k)
    s5, s6 = x, y
    t0 = h - 0x42
    k = 9
    for s4 in range(6):
        if s4 == 3:
            s5 = x
            k += 3
            s6 = s6 + 0x21 + (t0 if t0 >= 0 else 0)
        tpage, clut, u, v, rw, rh = rec(k)
        if s4 >= 3 and t0 < 0:
            s3, fv = h - 0x21, v + 0x42 - h
        else:
            s3, fv = rh, v
        s0 = rw
        s2 = w - 0x42
        while True:
            f.add(50, quad(s5, s6, s0, s3, u, fv, s0, s3, tpage, clut, rgb(look.box),
                           look.semi))
            s5 += s0
            if s4 not in (1, 4):
                break
            s2 -= s0
            if s2 == 0:
                break
            if s2 < s0:
                s0 = s2
        k += 1
    # the middle rows: records 12, 13, 14, 28 high, the last what is left --
    # which, for a frame lower than 66, is a negative height
    left = t0
    s6 = y + 0x21
    while True:
        for k in (12, 13, 14):
            tpage, clut, u, v, rw, rh = rec(k)
            s3 = rh if not left < rh else left
            s0 = rw
            s2 = w - 0x42
            s5 = x if k == 12 else s5
            while True:
                f.add(50, quad(s5, s6, s0, s3, u, v, s0, s3, tpage, clut, rgb(look.box),
                               look.semi))
                s5 += s0
                if k != 13:
                    break
                s2 -= s0
                if s2 == 0:
                    break
                if s2 < s0:
                    s0 = s2
        s6 += 0x1C
        left -= s3
        if left == 0:
            break


def button(f, look, e, x, y, b):
    """sub_800269c0: a 16-square button, the brightness above 0x80 adding half."""
    tpage, clut, u, v, w, h = record(e, RECORDS + 12 * 3)
    f.tpage(6, tpage)
    s0 = ((look.bright - 0x80) >> 1) if look.bright > 0x80 else 0
    f.add(6, sprite(x, y, w, h, u + (b << 4), v, clut, rgb(s0 + 0x70)))


def small_text(f, look, e, x, y, text, shadow=0, row=0):
    """sub_80026570: ASCII a..z in 8 x 8 letters."""
    tpage, clut, su, sv, w, h = record(e, SMALL_STYLE)
    f.tpage(6, tpage)
    s0 = (((look.bright - 0x80) >> 1) if look.bright > 0x80 else 0) + 0x70
    s6 = 16 if row > 0 else 0
    for i, ch in enumerate(text):
        u = su + (ch - 0x61) * w
        if shadow == 0:
            f.add(5, sprite(x + 8 * i, y, w, h, u, sv + s6, clut, rgb(s0)))
        else:
            f.add(5, sprite(x + 8 * i - 1, y - 1, w, h, u, sv + s6, clut, rgb(look.text)))
            f.add(6, sprite(x + 8 * i, y, w, h, u, sv + s6, clut, rgb(look.shadow)))


def gp_string(e, off):
    raw = e.bytes(GP + off, 16)
    return list(raw[:raw.index(0)])


def bar_colour(look):
    """ui_panel's .L18-.L19: the selected row's bar pulses with gp + 0x4c."""
    a = look.pulse
    if a < 0x30:
        return a + look.box, (a >> 1) + look.box
    return look.box + 0x5F - a, look.box + 0x2F - (a >> 1)


# ui_panel's modes with no count column: 2 and 3 (.L11), 4, 8 and 9 (the
# flag at sp+0x48) and 0x10, which has its own
NO_COUNTS = (2, 3, 4, 8, 9, 0x10)


def panel(f, look, e, s, mode):
    """ui_panel (0x80025468) for `s` -- title (x, y, glyphs), x, y, count,
    rows, first, selected row, label length, names, counts -- in modes 1, 2,
    3, 4, 5 and 0x10: mode 3 a second name 0x54 to the right of the first
    ("names2", 24 bytes and an end), modes 1 and 5 the count "x N" at x +
    0xe9, modes 2 and 4 the cost behind the MP sign, 0x10 both."""
    style = record(e, LABEL_STYLE)
    m = mode & 0xFFF
    if s["title"]:
        title_plate(f, look, record(e, RECORDS + 12 * 2), s["tx"], s["ty"])
        draw_label(f, look, style, s["tx"], s["ty"], s["title"])
    for row in range(s["rows"]):
        if row >= s["count"]:
            break
        k = s["first"] + row
        x, y = s["x"] + 0xD, s["y"] + 8 + (row << 4)
        draw_label(f, look, style, x, y, s["names"][k][:s["length"]])
        if m == 3:
            draw_label(f, look, style, x + 0x54, y, list(s["names2"][k][:0x18]) + [0xFF])
        if m in (2, 4) and s["costs"][k] != -1:
            # .L8, for modes 2 and 4 alike: the u32 column (+0x30), three
            # digits behind the MP sign
            x += 0xCE
            draw_number(f, look, record(e, NUMBER_STYLE), x, y,
                        number_digits(s["costs"][k], 3, 0, 3))
        if m in (0xA, 0xB, 0xD, 0xE, 0xF):
            # .L6, the shops' modes: the u32 column (+0x30), the price, in six
            # digits and the G behind at x + 0xa1 -- with no -1 test
            x += 0xA1
            draw_number(f, look, record(e, NUMBER_STYLE), x, y,
                        number_digits(s["costs"][k], 6, 0, 2))
        if m in (8, 9):
            # .L9: the u32 column (+0x30) in seven digits behind its prefix at
            # x + 0x73 unless -1, then the u8 one (+0x2c) in three at 0x5b on
            # unless 0xff -- LOAD's EXP and LV
            if s["costs"][k] != -1:
                x += 0x73
                draw_number(f, look, record(e, NUMBER_STYLE), x, y,
                            number_digits(s["costs"][k], 7, 0, 4))
            if s["counts"][k] != 0xFF:
                x += 0x5B
                draw_number(f, look, record(e, NUMBER_STYLE), x, y,
                            number_digits(s["counts"][k], 3, 0, 5))
        if m == 0x10:
            # .L14: the thing's count, then a spell's cost, each moving the
            # place on from where the last left it
            if s["counts"][k] != 0xFF:
                x += 0xDC
                draw_number(f, look, record(e, NUMBER_STYLE), x, y,
                            number_digits(s["counts"][k], 2, 0, 1))
            if s["costs"][k] != -1:
                x += 0xCE
                draw_number(f, look, record(e, NUMBER_STYLE), x, y,
                            number_digits(s["costs"][k], 3, 0, 3))
        if m not in NO_COUNTS and s["counts"][k] != 0xFF:
            draw_number(f, look, record(e, NUMBER_STYLE), s["x"] + 0xE9, y,
                        number_digits(s["counts"][k], 2, 0, 1))
    frame(f, look, e, s["x"], s["y"], 0x10A, (s["rows"] << 4) | 0xC)
    for row in range(s["rows"]):
        if row != s["sel_row"]:
            continue
        c0, c1 = bar_colour(look)
        tpage, clut, u, v, w, h = record(e, RECORDS + 12 * 8)
        f.add(49, quad(s["x"] + 6, s["y"] + (row << 4) + 5, w, h, u, v, w, h,
                       tpage, clut, c0 | (c0 << 8) | (c1 << 16), 1))
    if m == 7:
        quantity(f, look, e, s.get("qty", 1))
    elif m in (0xA, 0xB, 0xE):
        quantity(f, look, e, s.get("qty", 1), s.get("gold", 0))
    elif m == 0xD:
        gold_readout(f, look, e, s.get("gold", 0))
    legend(f, look, e, mode)


QTY_WORD = [0x10, 0x13, 0x18, 0xFF]              # "qty"


def quantity(f, look, e, qty, gold=None):
    """ui_quantity (0x80025db8), ui_panel's after the bar: a plate at (0xb7,
    0x2e) with "QTY" on it and the quantity (gp+0x48) in two digits 0x54 to
    the right -- its 0, mode 7's; its 1, the shops' modes 0xa, 0xb and 0xe,
    draws the gold first (sub_80025e80) and the plate at y 0x4a."""
    y = 0x2E
    if gold is not None:
        gold_readout(f, look, e, gold)
        y = 0x4A
    title_plate(f, look, record(e, RECORDS + 12 * 2), 0xB7, y)
    draw_label(f, look, record(e, LABEL_STYLE), 0xB7, y, QTY_WORD)
    draw_number(f, look, record(e, NUMBER_STYLE), 0xB7 + 0x54, y,
                number_digits(qty, 2, 0, 1))


GOLD_WORD = [0x06, 0x0E, 0x0B, 0x03, 0xFF]          # "gold"


def gold_readout(f, look, e, gold):
    """sub_80025e80: a plate at (0xb7, 0x2e) with "GOLD" on it and
    player_gold in seven digits behind its G, 0x31 to the right -- ui_panel's
    for mode 0xd, and ui_quantity(1)'s first."""
    title_plate(f, look, record(e, RECORDS + 12 * 2), 0xB7, 0x2E)
    draw_label(f, look, record(e, LABEL_STYLE), 0xB7, 0x2E, GOLD_WORD)
    draw_number(f, look, record(e, NUMBER_STYLE), 0xB7 + 0x31, 0x2E,
                number_digits(gold, 7, 0, 2))


def legend(f, look, e, mode, two=None):
    """ui_panel's tail (0x80025a2c): the buttons along the bottom -- confirm
    "select", triangle "guide" and cancel "return", or for modes 3, 8, 9, 12
    and the 0x8000 flag only the first and the last."""
    if two is None:
        two = mode in (3, 8, 9, 0xC) or bool(mode & 0x8000)
    if two:
        button(f, look, e, 0x5F, 0xD6, look.confirm)
        small_text(f, look, e, 0x69, 0xD6, gp_string(e, 0x7C))
        button(f, look, e, 0xA0, 0xD6, look.cancel)
        small_text(f, look, e, 0xAA, 0xD6, gp_string(e, 0x74))
        return
    button(f, look, e, 0x42, 0xD6, look.confirm)
    small_text(f, look, e, 0x4C, 0xD6, gp_string(e, 0x7C))
    button(f, look, e, 0x83, 0xD6, 0)
    small_text(f, look, e, 0x8D, 0xD6, gp_string(e, 0xA4))
    button(f, look, e, 0xBC, 0xD6, look.cancel)
    small_text(f, look, e, 0xC6, 0xD6, gp_string(e, 0x74))


def lit_plate(f, look, rec, x, y, pulse=None):
    """sub_80026020 (rec, label, pulse): a plate in the pulsing colour -- of
    the selection's pulse (gp+0x4c) for every caller but ui_display_values, which
    hands it the second (gp+0x50)."""
    c0, c1 = bar_colour(look) if pulse is None else bar_colour_with(look, pulse)
    tpage, clut, u, v, w, h = rec
    f.add(50, quad(x - 6, y - 6, w, h, u, v, w, h, tpage, clut,
                   c0 | (c0 << 8) | (c1 << 16), look.semi))


def dim_label(f, look, style, x, y, glyphs):
    """sub_80026158: a label not chosen -- the text colour 0x57 (0x47 and 0x57
    with the boxes opaque) while it is drawn."""
    keep = look.text
    tpage, clut, _u, _v, w, h = style
    f.tpage(3, tpage)
    if look.semi:
        col = 0x57 | (0x57 << 8) | (keep << 16)
    else:
        col = 0x47 | (0x47 << 8) | (0x57 << 16)
    for i, g in enumerate(glyphs):
        if g == 0xFF:
            break
        u, v = (g & 0xF) << 3, (g >> 4) * 15
        f.add(2, sprite(x + 7 * i - 1, y - 1, w, h, u, v, clut, col))
        f.add(3, sprite(x + 7 * i, y, w, h, u, v, clut, rgb(look.shadow)))


def options(f, look, e, one, two, sel):
    """sub_80025b24: a prompt's two answers, (x, y, glyphs) each -- the chosen
    one on a lit plate in the text colour, the other on a plain plate dimmed."""
    rec = record(e, RECORDS + 12 * 1)
    style = record(e, LABEL_STYLE)
    if sel == 0:
        lit_plate(f, look, rec, one[0], one[1])
        title_plate(f, look, rec, two[0], two[1])
        draw_label(f, look, style, *one)
        dim_label(f, look, style, *two)
    else:
        title_plate(f, look, rec, one[0], one[1])
        lit_plate(f, look, rec, two[0], two[1])
        dim_label(f, look, style, *one)
        draw_label(f, look, style, *two)


PROMPT_WORDS = {0: [0x14, 0x12, 0x04], 1: [0x12, 0x13, 0x0E, 0x11, 0x04],   # use, store
                0xA: [0x0C, 0x0E, 0x15, 0x04]}                             # move
CANCEL = [0x02, 0x00, 0x0D, 0x02, 0x04, 0x0B]                              # cancel


YES, NO = [0x18, 0x04, 0x12], [0x0D, 0x0E]                                  # yes, no
MAKEIT = [0x0C, 0x00, 0x0A, 0x04, 0x08, 0x13]                              # make it
PROMPT_AT = (0x8007E778, 0x8007E794)      # the two answers' places, halfwords x, y
YES_NO_KINDS = (2, 3, 4, 6, 7, 8)


def prompt_words(kind):
    """ui_prompt's switch on its kind (0x80024cd4..0x80024e7c): the first
    answer "USE" for kinds 0 and 5, "STORE" for 1, "YES" for 2, 3, 4, 6, 7
    and 8, "MAKE IT" for 9 and "MOVE" for any other; the second "NO" with
    "YES", "CANCEL" with the rest. The callers ask 0 (use item, use magic),
    1 (store), 3 and 4 (buy, sell), 5 (the equipment's three lists), 6
    (load), 7 (save), 9 (the smith) and 0xa (take out); 2 and 8 are asked by
    nobody. Each ends 0xff."""
    if kind in (0, 5):
        one = PROMPT_WORDS[0]
    elif kind == 1:
        one = PROMPT_WORDS[1]
    elif kind in YES_NO_KINDS:
        one = YES
    elif kind == 9:
        one = MAKEIT
    else:
        one = PROMPT_WORDS[0xA]
    two = NO if kind in YES_NO_KINDS else CANCEL
    return one + [0xFF], two + [0xFF]


def prompt_frame(f, look, e, s, kind, mode, sel):
    """One frame of ui_prompt(s, kind, mode, thing) (0x80024f18..): the list
    in mode | 0x8000, then the kind's two answers at 0x8007e778 and
    0x8007e794, the chosen one lit (sub_80025b24); the thing's model is the
    caller's (sub_80025be8)."""
    panel(f, look, e, s, mode | 0x8000)
    one, two = prompt_words(kind)
    (x1, y1), (x2, y2) = [struct.unpack("<hh", e.bytes(a, 4)) for a in PROMPT_AT]
    options(f, look, e, (x1, y1, one), (x2, y2, two), sel)


class _Drawn(Exception):
    """ui_prompt has drawn its first frame: the stop at frame_end."""


def game_prompt_frame(base, s, kind, mode, word, pulse):
    """ui_prompt(s, kind, mode, 0xff) run by tools/mipsrun.py over `base`
    with the list laid in, its first word `word`, to its first frame_end: the
    2D primitives of that frame, and the pulse frame_begin left."""
    import gpuframe
    import mipsrun
    ram = bytearray(base)
    at = _lay_list(ram, s)
    struct.pack_into("<I", ram, (GP + 0x48) & 0x1FFFFF, s["qty"])
    struct.pack_into("<I", ram, 0x1B2534, s["gold"])
    cpu = mipsrun.menu_cpu(ram)
    cpu.wr(0x80000000 | mipsrun.PULSE, 4, (pulse - 1) % 0x60)
    cpu.wr(GP + 0x54, 4, 0xFFFFFFFF)
    got = {}

    def drawn(c):
        got["prims"] = gpuframe.frame(c.ram, c.ram[0x1AEAE8])
        got["pulse"] = c.rd(0x80000000 | mipsrun.PULSE, 4)
        raise _Drawn

    cpu.hooks[0x800279A4] = lambda c: word
    for a in (0x80027A40, 0x800279D8, 0x80025BE8):
        cpu.hooks[a] = lambda c: 0
    cpu.hooks[0x800270F8] = drawn
    try:
        cpu.call(0x80024C70, at, kind, mode, 0xFF)
    except _Drawn:
        pass
    return mipsrun.two_d(got["prims"]), got["pulse"]


def prompt_check(out=sys.stdout, n=104):
    """ui_prompt's frame for every kind 0..0xc against the game's own over
    menu1: random lists (any_panel_list) in the callers' modes, the first
    word nothing or UP (the second answer lit, the pulse put back), the 2D
    primitives alike."""
    import random
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run ui_prompt over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    rng = random.Random(0x9F0A)
    ok = 0
    first = None
    for i in range(n):
        kind = i % 13
        s = any_panel_list(e, rng)
        s["count"] = max(s["count"], 1)
        mode = rng.choice((1, 2, 4, 5, 7, 8, 9, 0xB, 0xC, 0x10))
        word = UP if i & 1 else 0
        got, pulse = game_prompt_frame(base, s, kind, mode, word, rng.randrange(0x60))
        look = Look(base)
        look.pulse = pulse
        f = Frame()
        prompt_frame(f, look, e, s, kind, mode, 1 if word else 0)
        want = [(d, p) for d, p in f.order()]
        if got == want:
            ok += 1
        elif first is None:
            k = next((j for j, (a, b) in enumerate(zip(got, want)) if a != b), min(len(got), len(want)))
            first = (f"kind {kind} mode {mode:#x}: {len(got)} primitives, the model {len(want)}; at "
                     f"{k}: game {got[k] if k < len(got) else None} model "
                     f"{want[k] if k < len(want) else None}")
    print(f"  ui_prompt's frame, every kind 0..0xc and its two words, as the game's own draws it "
          f"over menu1: {ok} of {n} frames primitive for primitive", file=out)
    if first:
        print("  first difference: " + first, file=out)
    return ok == n


def menu_page(f, look, e, page, n, sel, legend_mode=0):
    """sub_800252f4: a page of the menu's labels -- its title (the line 8 of
    the page before, if it has a place), its n lines on plates, the chosen one
    lit, the others dimmed -- and the two-button legend."""
    style = record(e, LABEL_STYLE)
    plate = record(e, RECORDS + 12 * 2)
    base = 0x8007E660 + 252 * page

    def line(a):
        x, y = struct.unpack("<hh", e.bytes(a, 4))
        return x, y, list(e.bytes(a + 4, 16))
    tx, ty, tg = line(base)
    if tx != 0:
        title_plate(f, look, plate, tx, ty)
        draw_label(f, look, style, tx, ty, tg)
    for i in range(n):
        # ui_menu_label writes 31 and 32 whatever the record says; the menu's
        # lines are drawn where the record says
        x, y, g = line(base + 0x1C * (i + 1))
        if i == sel:
            lit_plate(f, look, plate, x, y)
            draw_label(f, look, style, x, y, g)
        else:
            title_plate(f, look, plate, x, y)
            dim_label(f, look, style, x, y, g)
    # the legend by the fourth argument (0x800253c4): 0 the confirm button at
    # 0x5f, 1 button 9 at 0x5b (OPTION 1 and 2), anything else none (no caller
    # passes one); "select", then the cancel button and "return", each time
    if legend_mode == 0:
        legend(f, look, e, 0, two=True)
        return
    if legend_mode == 1:
        button(f, look, e, 0x5B, 0xD6, 9)
    small_text(f, look, e, 0x69, 0xD6, gp_string(e, 0x7C))
    button(f, look, e, 0xA0, 0xD6, look.cancel)
    small_text(f, look, e, 0xAA, 0xD6, gp_string(e, 0x74))


STATUS_LABELS = {"experience": 0x8007F350, "level": 0x8007F368,
                 "condition": 0x8007F3B0, "gold": 0x8007F458}
# the condition line, the first that holds: paralysed (0x801b2568), cursed
# (0x801b255e), slowed (turn_slow_timer), poisoned (poison_frames), in the
# dark (0x801b2562), and otherwise normal
CONDITIONS = (("paralyze", 0x8007F3C8), ("curse", 0x8007F3E0), ("slow", 0x8007F3F8),
              ("poison", 0x8007F410), ("dark", 0x8007F428), (None, 0x8007F440))
# the five skills' icons: (working skill, u, CLUT), in the order drawn
SKILL_ICONS = ((4, 0x00, 0x7D04), (0, 0x10, 0x7D44), (1, 0x20, 0x7D84),
               (3, 0x30, 0x7DC4), (2, 0x40, 0x7E04))
ICON_PAGE, ICON_V, ICON_SIZE, ICON_DEPTH = 0x1D, 0xC0, 0xE, 0x1E


def status_page(f, look, e, ps):
    """ui_status_page (0x800227ec), behind the menu's main page every frame:
    experience, level, HP and MP over their maxima, the effective stat and
    0x801b2530 + 1, the five working skills under their icons, the condition
    and the gold, in a frame. `ps` holds the values: "exp", "level", "hp",
    "hp_max", "mp", "mp_max", "stat", "wis" (0x801b2530), "working" (five),
    the conditions by name, "gold"."""
    style, nstyle = record(e, LABEL_STYLE), record(e, NUMBER_STYLE)
    # the two records on the stack: a label at sp+0x20, a number at sp+0x40
    lx, ly = 0xA3, 0x24
    lg = list(e.bytes(STATUS_LABELS["experience"], 20))
    draw_label(f, look, style, lx, ly, lg)
    nx, ny = lx + 0x4D, ly
    draw_number(f, look, nstyle, nx, ny, number_digits(ps["exp"], 7, 0, 0))
    ly += 0x11
    lg[:20] = list(e.bytes(STATUS_LABELS["level"], 20))
    draw_label(f, look, style, lx, ly, lg)
    ny += 0x11
    draw_number(f, look, nstyle, nx, ny, number_digits(ps["level"], 7, 0, 0))
    for which, first in (("hp", 0x07), ("mp", 0x0C)):
        lg[0] = first
        if which == "hp":
            lg[1], lg[2] = 0x0F, 0xFF                  # "HP", then "MP" off it
        ly += 0x11
        draw_label(f, look, style, lx, ly, lg)
        nx, ny = lx + 0x3F, ny + 0x11
        draw_number(f, look, nstyle, nx, ny, number_digits(ps[which], 4, 0, 0))
        nx += 0x1C
        draw_number(f, look, nstyle, nx, ny, [0x14, 0xFF])         # the stroke
        nx += 7
        draw_number(f, look, nstyle, nx, ny, number_digits(ps[which + "_max"], 4, 0, 0))
    lg[:8] = [0x0F, 0x16, 0x11, 0x3B, 0x16, 0x08, 0x12, 0xFF]
    ly += 0x11
    draw_label(f, look, style, lx, ly, lg)
    nx, ny = lx + 0x46, ly
    draw_number(f, look, nstyle, nx, ny, number_digits(ps["stat"], 5, 0, 0))
    nx = lx + 0x62
    draw_number(f, look, nstyle, nx, ny, number_digits(ps["wis"] + 1, 4, 0, 0))
    lg[0], lg[1] = 0x3B, 0xFF
    lx += 0x69
    draw_label(f, look, style, lx, ly, lg)
    lx = 0xA3
    lg[:4] = [0x0C, 0x00, 0x06, 0xFF]
    ly += 0x11
    draw_label(f, look, style, lx, ly, lg)
    lx += 0x23
    for i, (k, u, clut) in enumerate(SKILL_ICONS):
        if i in (2, 4):
            lx, ly = 0xC6, ly + 0xF
        elif i:
            lx += 0x31
        f.add(ICON_DEPTH, quad(lx, ly - 1, ICON_SIZE, ICON_SIZE, u, ICON_V, ICON_SIZE,
                               ICON_SIZE, ICON_PAGE, clut, rgb(0x80), False))
        nx, ny = lx, ly
        draw_number(f, look, nstyle, nx, ny, number_digits(ps["working"][k], 6, 0, 0))
    lx = 0xA3
    ly += 0x11
    lg[:12] = list(e.bytes(STATUS_LABELS["condition"], 12))
    draw_label(f, look, style, lx, ly, lg)
    nx, ny = lx + 0x38, ny + 0x11
    text = next(a for name, a in CONDITIONS if name is None or ps.get(name))
    draw_label(f, look, style, nx, ny, list(e.bytes(text, 12)))
    ly += 0x11
    lg[:10] = list(e.bytes(STATUS_LABELS["gold"], 10))
    draw_label(f, look, style, lx, ly, lg)
    nx, ny = lx + 0x4D, ny + 0x11
    draw_number(f, look, nstyle, nx, ny, number_digits(ps["gold"], 7, 0, 0))
    frame(f, look, e, 0x9B, 0x1A, 0x8D, 0xB4)


def status_of(ram):
    """What ui_status_page reads, out of a RAM snapshot."""
    def u16(a):
        return struct.unpack_from("<H", ram, a & 0x1FFFFF)[0]
    def s16(a):
        return struct.unpack_from("<h", ram, a & 0x1FFFFF)[0]
    def u32(a):
        return struct.unpack_from("<I", ram, a & 0x1FFFFF)[0]
    return {"exp": u32(0x801B24E4), "level": ram[0x801B24F0 & 0x1FFFFF],
            "hp": u16(0x801B24FC), "hp_max": u16(0x801B24FA), "mp": u16(0x801B2500),
            "mp_max": u16(0x801B24FE), "stat": u16(0x801B2524), "wis": u16(0x801B2530),
            "working": [u16(0x801B2526 + 2 * k) for k in range(5)],
            "paralyze": s16(0x801B2568), "curse": s16(0x801B255E),
            "slow": s16(0x801B2566), "poison": s16(0x801B255C), "dark": s16(0x801B2562),
            "gold": u32(0x801B2534)}


def main_page(e, look, ps, sel):
    """pause_menu's frame on its main page: the status page, then the six
    lines of page 0 (sub_800252f4(0, 6, sel, 0))."""
    f = Frame()
    status_page(f, look, e, ps)
    menu_page(f, look, e, 0, 6, sel)
    return f.order()


# The card's boxes' words: the 24 glyphs at each address the builders copy
# a line from (godot/menu.gd CARD_BOXES says which builder puts which where,
# at x 0x4c; tools/against.py holds them to the game's own) -- the card
# looked at (sub_8002090c), required (sub_8001fe9c) and with too few blocks
# (sub_8001ff94), the write (sub_80020d6c) and the read (sub_80020dec) under
# way, no card in the slot (sub_8002098c), the save failed (sub_80020a84),
# the card not formatted (sub_80020b7c) or full (sub_80020c74), the load
# failed or the data wrong (sub_80020e6c), and sub_80020560's question
CARD_TEXTS = (0x8007F320, 0x8007F470, 0x8007F488, 0x8007F4A0, 0x8007F4B8, 0x8007F4D0,
              0x8007F4E8, 0x8007F500, 0x8007F518, 0x8007F530, 0x8007F548, 0x8007F560,
              0x8007F578, 0x8007F590, 0x8007F5A8, 0x8007F5C0, 0x8007F5D8, 0x8007F5F0,
              0x8007F608)
EQUIP_HEADINGS = 0x8007F230    # ten 24-byte rows: WEAPON, MAGIC .. ITEM 2, [] BUTTON
TAKE_OFF = 0x8007F338          # the chooser's last row, ten bytes
SPELL_NAMES = 0x80080430       # 24-byte rows, spell by spell
# ui_equip_page's line -> (first, last) of the things it lists, and the slot
# of equip_armour (0x8002bb84) it hands the choice to; line 0 is the weapon's
EQUIP_RANGES = {0: (0x00, 0x21), 2: (0x33, 0x3E), 3: (0x22, 0x29), 4: (0x2A, 0x32),
                5: (0x3F, 0x47), 6: (0x48, 0x50), 7: (0x51, 0x5E), 8: (0x51, 0x5E)}
ARMOUR_SLOT = {2: 4, 3: 0, 4: 1, 5: 2, 6: 3, 7: 5, 8: 6}
# equip_armour's slot -> the worn byte, 0x801b25d4 + n
WORN_OF_SLOT = {0: 0, 1: 1, 2: 3, 3: 4, 4: 2, 5: 5, 6: 6}


def equip_ids(st):
    """sub_8001c9c0's ten bytes: the weapon, magic A, then the shield, head,
    body, arms, feet and the two items (0x801b25d6, d4, d5, d7, d8, d9, da),
    and magic B or, with none, the button's item."""
    w = st["worn"]
    last = st["spell_b"] if st["spell_b"] != 0xFF else st["item_b"]
    return [st["weapon"], st["spell_a"], w[2], w[0], w[1], w[3], w[4], w[5], w[6], last]


def equip_names(e, st):
    """sub_8001c9c0 (0x8001c9c0): the ten lines' names -- a spell's from
    0x80080430 for magic A and for the button while it holds a spell, a
    thing's from 0x8007f620 otherwise, and 0xff for nothing."""
    out = []
    for i, ident in enumerate(equip_ids(st)):
        if ident == 0xFF:
            out.append([0xFF] + [0] * 23)
        elif i == 1 or (i == 9 and st["spell_b"] != 0xFF):
            out.append(list(e.bytes(SPELL_NAMES + 24 * ident, 24)))
        else:
            out.append(list(e.bytes(NAMES + 24 * ident, 24)))
    return out


def equipment_screen(e, look, st, sel):
    """sub_8001c7a8's frame: ui_panel(s, 3) -- no title, the ten headings
    from x 0x1b + 13 and the names beside them, from y 0x23."""
    s = {"tx": 0, "ty": 0x20, "title": [], "x": 0x1B, "y": 0x23, "rows": 10,
         "length": 0x18, "count": 10, "first": 0, "sel_row": sel,
         "names": [list(e.bytes(EQUIP_HEADINGS + 24 * i, 24)) for i in range(10)],
         "names2": equip_names(e, st), "counts": [0xFF] * 10}
    f = Frame()
    panel(f, look, e, s, 3)
    return f.order()


def equip_list(e, inventory, line, st):
    """ui_equip_page's list (0x8001cbb8) for one of the lines: what is
    carried in the line's range, and "TAKE OFF"; for an item line the other
    item line's thing counted one less. The answer has the place of what is
    worn now as "sel"."""
    inv = list(inventory)
    if line in (7, 8):
        other = st["worn"][6 if line == 7 else 5]
        if other != 0xFF:
            inv[other] -= 1
    first, last = EQUIP_RANGES[line]
    names, counts, ids = item_list(e, inv, first, last)
    names.append(list(e.bytes(TAKE_OFF, 10)) + [0] * 14)
    counts.append(0xFF)
    ids.append(0xFF)
    now = equip_ids(st)[line]
    sel = 0
    for i in range(len(ids) - 1):
        if ids[i] == now:
            sel = i
    lab = e.bytes(0x8007E67C + 2 * 28 + 4, 16)
    s = {"tx": 0x1F, "ty": 0x20, "title": list(lab), "x": 0x1B, "y": 0x93,
         "rows": 3, "length": 0x18, "count": len(ids), "names": names,
         "counts": counts, "ids": ids}
    place(s, sel)
    return s


SPELL_TABLE = 0x801B77EC
NO_SPELL = 0xFF


def spell_rows(e, table, first, last):
    """sub_8001c6c0: (names, costs, ids) of the spells first..last whose +0
    is 1 -- `table` the 96 records' bytes, a name off SPELL_NAMES and the
    cost off +0x16."""
    names, costs, ids = [], [], []
    for k in range(first, last + 1):
        rec = table[24 * k:24 * k + 24]
        if rec[0] == 1:
            names.append(list(e.bytes(SPELL_NAMES + 24 * k, 24)))
            costs.append(struct.unpack_from("<H", rec, 0x16)[0])
            ids.append(k)
    return names, costs, ids


def magic_list(e, table, st):
    """sub_8001d0c4's list: the attacking spells 0..0x16 unlocked, their MP
    beside them, and "TAKE OFF"; four rows from y 0x83, the selection on
    magic A."""
    names, costs, ids = spell_rows(e, table, 0, 0x16)
    names.append(list(e.bytes(TAKE_OFF, 10)) + [0] * 14)
    costs.append(-1)
    ids.append(NO_SPELL)
    lab = e.bytes(0x8007E67C + 2 * 28 + 4, 16)
    out = {"tx": 0x1F, "ty": 0x20, "title": list(lab), "x": 0x1B, "y": 0x83,
           "rows": 4, "length": 0x18, "count": len(ids), "names": names,
           "costs": costs, "counts": [0xFF] * len(ids), "ids": ids}
    sel = 0
    for i in range(len(ids) - 1):
        if ids[i] == st["spell_a"]:
            sel = i
            break
    place(out, sel)
    return out


def use_magic_list(e, table, selected=0):
    """menu_use_magic's list (0x8001c48c): the healing and protecting spells
    0x17..0x1e whose +0 is 1, their MP beside them, under ui_menu_label(0,
    1)'s title "USE MAGIC" -- four rows from y 0x83, no "TAKE OFF" -- the
    selection put back where gp+0x19 left it (list_place)."""
    names, costs, ids = spell_rows(e, table, 0x17, 0x1E)
    lab = e.bytes(0x8007E67C + 1 * 28 + 4, 16)
    out = {"tx": 0x1F, "ty": 0x20, "title": list(lab), "x": 0x1B, "y": 0x83,
           "rows": 4, "length": 0x18, "count": len(ids), "names": names,
           "costs": costs, "counts": [0xFF] * len(ids), "ids": ids}
    place(out, selected)
    return out


BUTTON_THINGS = (0x65, 0x92)


def button_list(e, inventory, table, st):
    """sub_8001d3a0's list: the things 0x65..0x92 carried (not 0x85), with
    their counts, then every spell unlocked with its MP, then "TAKE OFF"; the
    selection on the button's spell or, with none, its thing."""
    inv = list(inventory)
    inv[0x85] = 0
    names, counts, items = item_list(e, inv, *BUTTON_THINGS)
    spells = [NO_SPELL] * len(items)
    costs = [-1] * len(items)
    sn, sc, si = spell_rows(e, table, 0, 0x1E)
    names += sn
    counts += [0xFF] * len(si)
    costs += sc
    spells += si
    items += [0xFF] * len(si)
    names.append(list(e.bytes(TAKE_OFF, 10)) + [0] * 14)
    counts.append(0xFF)
    costs.append(-1)
    spells.append(NO_SPELL)
    items.append(0xFF)
    lab = e.bytes(0x8007E67C + 2 * 28 + 4, 16)
    out = {"tx": 0x1F, "ty": 0x20, "title": list(lab), "x": 0x1B, "y": 0x93,
           "rows": 3, "length": 0x18, "count": len(items), "names": names,
           "costs": costs, "counts": counts, "items": items, "spells": spells}
    sel = 0
    if not (st["spell_b"] == 0xFF and st["item_b"] == 0xFF):
        for i in range(len(items)):
            if (items[i] == st["item_b"]) if st["spell_b"] == 0xFF else (spells[i] == st["spell_b"]):
                sel = i
                break
    place(out, sel)
    return out


def list_screen(e, look, s, mode, prompt=None, word=0):
    """A chooser's frame: ui_panel(s, mode), or while ui_prompt(s, word,
    mode) asks, the list in mode | 0x8000 under the kind's word -- "USE",
    "STORE", "MOVE" -- and "CANCEL"."""
    f = Frame()
    if prompt is None:
        panel(f, look, e, s, mode)
    else:
        panel(f, look, e, s, mode | 0x8000)
        options(f, look, e, (45, 58, PROMPT_WORDS[word] + [0xFF]), (45, 84, CANCEL + [0xFF]),
                prompt)
    return f.order()


# --- the pad on a list: ui_menu_chrome and ui_prompt ----------------------

UP, DOWN, LEFT, RIGHT = 0x1000, 0x4000, 0x8000, 0x2000

# What the models ask to hear, in the game's order: ui_sound's mode (0xc a
# move, 0xd a choice, 0xe a refusal or the way out), or ("play", sound,
# left, right, note, the effects' volume as it is then) for sound_play, or
# ("music", left, right) for the music's volume -- against mipsrun.HEARD,
# which the game's own runs fill.
HEARD = []


def hear(c):
    HEARD.append(c)


def chrome(s, press, kind, confirm, cancel, picks=False):
    """ui_menu_chrome's pad (0x800222fc): one word read, one thing done, in
    this order -- an empty list goes at any button; UP and DOWN move the
    selection (wrapping, the rows shown moving only at their edge); with kind
    2 (the storage, selling) RIGHT raises the quantity (s["qty"], gp+0x48)
    while the chosen row's count holds one more, with kind 1 (buying) while
    the gold pays for one more at the row's price and what is carried stays
    under 100 with it, and with any kind LEFT lowers it to no less than 1;
    the confirm asks (mode 1), the cancel leaves (-1). Returns (mode,
    result): mode 0 or 1, result -0x63 for nothing or -1. The sounds: 0xc
    for a move and a quantity changed, 0xe for a quantity refused, the
    cancel and any button on an empty list; none for the confirm. A list
    whose rows name their things (`picks`, the game's a1 not 0: the storage
    and the shops) picks the new row's after a move, which puts the quantity
    back to 1 (menu_model_pick, 0x80027a9c) -- until 2026-12-17 the checks
    stood the pick in and this was missed."""
    n = s["count"]
    if n == 0:
        if press:
            hear(0xE)
            return 0, -1
        return 0, -0x63
    rows = s["rows"]
    if press & UP:
        hear(0xC)
        if s["sel"]:
            s["sel"] -= 1
            if s["sel_row"]:
                s["sel_row"] -= 1
            else:
                s["first"] -= 1
        else:
            s["sel"] = n - 1
            if n < rows:
                s["first"], s["sel_row"] = 0, n - 1
            else:
                s["first"], s["sel_row"] = n - rows, rows - 1
    elif press & DOWN:
        hear(0xC)
        if s["sel"] < n - 1:
            s["sel"] += 1
            if s["sel_row"] == rows - 1:
                s["first"] += 1
            else:
                s["sel_row"] += 1
        else:
            s["sel"] = s["first"] = s["sel_row"] = 0
    if press & (UP | DOWN):
        if picks:
            s["qty"] = 1
    elif press & RIGHT:
        if kind == 2:
            if s["counts"][s["sel"]] >= s["qty"] + 1:
                hear(0xC)
                s["qty"] += 1
            else:
                hear(0xE)
        elif kind == 1:
            if s["gold"] >= (s["qty"] + 1) * s["costs"][s["sel"]] \
                    and s["counts"][s["sel"]] + 1 + s["qty"] < 0x64:
                hear(0xC)
                s["qty"] += 1
            else:
                hear(0xE)
    elif press & LEFT:
        if kind and s["qty"] >= 2:
            hear(0xC)
            s["qty"] -= 1
    elif press & confirm:
        return 1, -0x63
    elif press & cancel:
        hear(0xE)
        return 0, -1
    return 0, -0x63


def prompt_press(sel, press, confirm, cancel):
    """One word of ui_prompt's loop (0x80024c70): UP or DOWN turns between
    its two answers, the confirm answers -- 0 for the first, -1 for the
    second -- and the cancel answers -1. (sel, answer or None)."""
    if press & (UP | DOWN):
        hear(0xC)
        return 1 - sel, None
    if press & confirm:
        hear(0xD)
        return sel, -sel
    if press & cancel:
        hear(0xE)
        return sel, -1
    return sel, None


# --- storage: item_menu, its two lists --------------------------------------

STORE_LAST = 0x95              # the two lists run over 0..0x95


def store_rows(e, inventory, st, first=0, last=STORE_LAST):
    """item_list_unheld (0x8001af88): item_list's (names, counts, ids), but a thing worn or
    held -- the weapon (0x801b25af), the seven worn bytes 0x801b25d4..da,
    the button's thing (0x801b25ad) -- counted one less, two less when both
    item slots (d9, da) hold it, and left out when that leaves none."""
    held = [st["weapon"]] + list(st["worn"]) + [st["item_b"]]
    names, counts, ids = [], [], []
    for i in range(first, last + 1):
        c = inventory[i]
        if c == 0:
            continue
        if i in held:
            c = (c - 2 if i == st["worn"][5] == st["worn"][6] else c - 1) & 0xFF
        if c == 0:
            continue
        names.append(list(e.bytes(NAMES + 24 * i, 24)))
        counts.append(c)
        ids.append(i)
    return names, counts, ids


def storage_list(e, which, inventory, st=None, cursor=0):
    """item_menu's two lists, under ui_menu_label(2, which): "STORE" (0,
    menu_store) the things carried as item_list_unheld counts them, "TAKE OUT"
    (1, menu_take_out) the things in storage (inventory_b) as item_list does;
    three rows from y 0x93, the selection where gp+0x1a or gp+0x1b left it,
    the quantity 1 as ui_menu_label leaves it."""
    if which == 0:
        names, counts, ids = store_rows(e, inventory, st)
    else:
        names, counts, ids = item_list(e, inventory, 0, STORE_LAST)
    lab = e.bytes(0x8007E67C + 252 * 2 + 28 * which + 4, 16)
    out = {"tx": 0x1F, "ty": 0x20, "title": list(lab), "x": 0x1B, "y": 0x93, "rows": 3,
           "length": 0x18, "count": len(ids), "names": names, "counts": counts,
           "costs": [-1] * len(ids), "ids": ids, "which": which, "qty": 1,
           "mode": 0, "prompt": 0}
    place(out, cursor)
    return out


def storage_press(s, press, inv_a, inv_b, confirm, cancel):
    """One pad word on the storage's list (menu_store for which 0,
    menu_take_out for 1): while the list is up (s["mode"] 0) the list's
    ui_menu_chrome with kind 2 -- its confirm refused, back to the list with
    sound 0xe, when the chosen row's count is under the quantity or the other
    side would reach 100 -- and while ui_prompt(s, 1 or 0xa, 7) asks (mode
    1, s["prompt"] the answer lit) "STORE" or "MOVE", and "CANCEL" back to
    the list. The first answer moves the quantity across; `inv_a`, `inv_b`
    change in place. None while the screen is up, -1 when it goes, or the id
    of the thing moved."""
    if s["mode"] == 1:
        s["prompt"], ans = prompt_press(s["prompt"], press, confirm, cancel)
        if ans is None:
            return None
        if ans == 0:
            i, q = s["ids"][s["sel"]], s["qty"]
            if s["which"] == 0:
                inv_a[i], inv_b[i] = (inv_a[i] - q) & 0xFF, (inv_b[i] + q) & 0xFF
            else:
                inv_a[i], inv_b[i] = (inv_a[i] + q) & 0xFF, (inv_b[i] - q) & 0xFF
            return i
        s["mode"] = 0
        return None
    mode, result = chrome(s, press, 2, confirm, cancel, picks=True)
    if result == -1:
        return -1
    if mode == 1:
        k = s["sel"]
        other = inv_b if s["which"] == 0 else inv_a
        if not (s["counts"][k] < s["qty"] or other[s["ids"][k]] + s["qty"] >= 0x64):
            hear(0xD)
            s["mode"], s["prompt"] = 1, 0
        else:
            hear(0xE)
    return None


def storage_run(s, presses, inv_a, inv_b, confirm, cancel):
    """storage_press over `presses` until the screen goes: (how it ended --
    None while still up, -1 left, or the id moved -- and the words read)."""
    used = 0
    for press in presses:
        used += 1
        end = storage_press(s, press, inv_a, inv_b, confirm, cancel)
        if end is not None:
            return end, used
    return None, used


def _lay_list(ram, s, at=0x801F0000):
    """A list record as ui_menu_label leaves it and the page fills it, in
    free RAM: the title, x, y, count, rows, first, selection, its row, the
    length, and the names, counts and costs it points at."""
    o = at & 0x1FFFFF
    rec = bytearray(0x34)
    struct.pack_into("<hh", rec, 0, s["tx"], s["ty"])
    rec[4:4 + len(s["title"])] = bytes(s["title"])
    rec[0x1C:0x24] = bytes([s["x"], s["y"], s["count"], s["rows"], s["first"],
                            s["sel"], s["sel_row"], s["length"]])
    names = o + 0x100
    counts = names + 24 * len(s["names"]) + 8
    costs = counts + len(s["counts"]) + 8
    costs += (-costs) & 3
    names2 = 0
    if "names2" in s:                    # mode 3's second column, 24 bytes a row, after the costs
        names2 = costs + 4 * len(s["costs"]) + 8
    struct.pack_into("<IIII", rec, 0x24, 0x80000000 | names, (0x80000000 | names2) if names2 else 0,
                     0x80000000 | counts, 0x80000000 | costs)
    ram[o:o + len(rec)] = rec
    for i, n in enumerate(s["names"]):
        ram[names + 24 * i:names + 24 * i + 24] = bytes(n[:24]) + bytes(24 - len(n[:24]))
    for i, n in enumerate(s.get("names2", [])):
        ram[names2 + 24 * i:names2 + 24 * i + 24] = bytes(n[:24]) + bytes(24 - len(n[:24]))
    ram[counts:counts + len(s["counts"])] = bytes(s["counts"])
    for i, c in enumerate(s["costs"]):
        struct.pack_into("<i", ram, costs + 4 * i, c)
    return at


class _Built(Exception):
    """menu_use_magic has built its list: the stop at its next call."""


def game_use_magic_list(ram, table, cursor):
    """menu_use_magic's own start (0x8001c48c up to its call of 0x80027bb4,
    after list_place), run by tools/mipsrun.py over `ram` with the spell
    table's records `table` and gp+0x19 = `cursor`: the list it built on
    its stack, read back as use_magic_list's fields."""
    import mipsrun
    cpu = mipsrun.menu_cpu(ram)
    cpu.ram[SPELL_TABLE & 0x1FFFFF:(SPELL_TABLE & 0x1FFFFF) + len(table)] = table
    cpu.wr(GP + 0x19, 1, cursor)
    got = {}

    def built(c):
        sp = c.r[29]
        r = bytes(c.rd(sp + 0x18 + i, 1) for i in range(0x34))
        n = r[0x1E]
        names_at, costs_at = struct.unpack_from("<I", r, 0x24)[0], struct.unpack_from("<I", r, 0x30)[0]
        got.update({
            "tx": struct.unpack_from("<h", r, 0)[0], "ty": struct.unpack_from("<h", r, 2)[0],
            "title": list(r[4:20]), "x": r[0x1C], "y": r[0x1D], "count": n,
            "rows": r[0x1F], "first": r[0x20], "sel": r[0x21], "sel_row": r[0x22],
            "length": r[0x23],
            "names": [[c.rd(names_at + 24 * k + i, 1) for i in range(24)] for k in range(n)],
            "costs": [mipsrun.s32(c.rd(costs_at + 4 * k, 4)) for k in range(n)],
            "ids": [c.rd(sp + 0x280 + k, 1) for k in range(n)]})
        raise _Built

    cpu.hooks[0x80027BB4] = built
    try:
        cpu.call(0x8001C48C)
    except _Built:
        pass
    return got


def panel_check(out=sys.stdout, n=40):
    """The MAGIC and BUTTON lists, ui_panel modes 4 and 0x10, and the USE
    MAGIC screen's, mode 2, with their prompts' 0x8000, against the game's
    own ui_panel run by tools/mipsrun.py over menu1's RAM with each list laid
    in: the 2D primitives alike."""
    import random
    import mipsrun
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run ui_panel over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    t = SPELL_TABLE & 0x1FFFFF
    tally = {}
    first = None

    def run(which, s, mode, pulse, cursor=None):
        # with a cursor, the game's own list_place puts the selection, the
        # first row and the bar's row before ui_panel draws -- over what the
        # model's place laid, which then has to agree with it
        nonlocal first
        ram = bytearray(base)
        at = _lay_list(ram, s)
        calls = [] if cursor is None else [(0x80027728, at, cursor)]
        prims, _cpu = mipsrun.frame(ram, calls + [(0x80025468, at, mode)], pulse)
        look = Look(ram)
        look.pulse = pulse
        f = Frame()
        panel(f, look, e, s, mode)
        got = mipsrun.two_d(prims)
        want = [(d, p) for d, p in f.order()]
        same = got == want
        ok, runs = tally.get(which, (0, 0))
        tally[which] = (ok + same, runs + 1)
        if not same and first is None:
            k = next((j for j, (a, b) in enumerate(zip(got, want)) if a != b), min(len(got), len(want)))
            first = (f"{which} mode {mode:#x}: {len(got)} primitives, the model {len(want)}; "
                     f"at {k}: game {got[k] if k < len(got) else None} model {want[k] if k < len(want) else None}")

    rng = random.Random(0x7A4E1)
    for i in range(n):
        table = bytearray(base[t:t + 24 * 96])
        for k in range(31):
            table[24 * k] = 1 if rng.randrange(3) else 0
        inv = [0] * 150
        for k in rng.sample(range(0x65, 0x93), rng.randrange(0, 12)):
            inv[k] = rng.randrange(1, 99)
        st = {"spell_a": rng.choice((0xFF, rng.randrange(0, 0x17))),
              "spell_b": rng.choice((0xFF, 0xFF, rng.randrange(0, 0x1F))),
              "item_b": rng.choice((0xFF, rng.randrange(0x65, 0x93)))}
        for which in ("magic", "button"):
            s = magic_list(e, table, st) if which == "magic" else button_list(e, inv, table, st)
            if s["count"] > s["rows"] and rng.randrange(2):
                place(s, rng.randrange(s["count"]))
            mode = 4 if which == "magic" else 0x10
            if rng.randrange(3) == 0:
                mode |= 0x8000
            run(which, s, mode, rng.randrange(0x60))
    # USE MAGIC on a generator of its own, so the lists above stay the ones
    # they were: eight spells 0x17..0x1e, each unlocked or not -- none, some
    # or all -- and the cursor anywhere gp+0x19 can hold it, placed by the
    # game's own list_place
    rng = random.Random(0x7A4E2)
    built_ok = 0
    first_built = None
    for i in range(n):
        table = bytearray(base[t:t + 24 * 96])
        p = (0, 0.5, 1)[i % 3]
        for k in range(0x17, 0x1F):
            table[24 * k] = 1 if rng.random() < p else 0
        cursor = rng.randrange(0x100) if i % 2 else rng.randrange(9)
        s = use_magic_list(e, table, cursor)
        g = game_use_magic_list(base, table, cursor)
        keys = [k for k in g if k != "counts"]
        built_ok += all(g[k] == s[k] for k in keys)
        if first_built is None and not all(g[k] == s[k] for k in keys):
            k = next(k for k in keys if g[k] != s[k])
            first_built = f"use magic's list, {k}: game {g[k]} model {s[k]}"
        mode = 2 | (0x8000 if rng.randrange(3) == 0 else 0)
        run("use magic", s, mode, rng.randrange(0x60), cursor)
    # the storage's lists, mode 7 -- the count and the quantity plate --
    # with the quantity (gp+0x48) laid in too
    rng = random.Random(0x7A4E3)
    for i in range(n):
        which = i & 1
        inv = [0] * 150
        for k in rng.sample(range(0x96), rng.randrange(0, 12)):
            inv[k] = rng.randrange(1, 100)
        st = {"weapon": 0xFF, "worn": [0xFF] * 7, "item_b": 0xFF}
        s = storage_list(e, which, inv, st, rng.randrange(8))
        s["qty"] = rng.choice((1, 2, rng.randrange(1, 100), 99))
        base_qty = bytearray(base)
        struct.pack_into("<I", base_qty, (GP + 0x48) & 0x1FFFFF, s["qty"])
        saved, base = base, base_qty
        run("storage", s, 7 | (0x8000 if rng.randrange(3) == 0 else 0), rng.randrange(0x60))
        base = saved
    ok = sum(v[0] for v in tally.values())
    runs = sum(v[1] for v in tally.values())
    print(f"  the MAGIC, BUTTON, USE MAGIC and storage lists, ui_panel's modes 4, 0x10, 2 and 7 as "
          f"the game's own draws them over menu1: {ok} of {runs} frames primitive for "
          f"primitive (" + ", ".join(f"{w} {a} of {b}" for w, (a, b) in tally.items()) + ")",
          file=out)
    if first:
        print("  first difference: " + first, file=out)
    print(f"  the USE MAGIC list as the game's own menu_use_magic builds it, up to "
          f"list_place: {built_ok} of {n}", file=out)
    if first_built:
        print("  first difference: " + first_built, file=out)
    return ok == runs and built_ok == n


# The modes ui_panel tells apart, and some it does not: every one from 0 to
# 0x12, for the check over all of them
PANEL_MODES = tuple(range(0x13))


def any_panel_list(e, rng):
    """A list for ui_panel in any mode: the MAGIC list's title and names
    (glyphs the label table has), a second name column (mode 3's) of the
    same names turned round, and the rest at random -- the count 0 to 12,
    rows 1 to 8, the first row and the bar's, the counts (0xff among them), the costs (-1 and large ones among them), the
    quantity and the gold. The label's length stays 0x18, as every list's."""
    import spells as _spells
    table = bytearray(b"".join(_spells.rows()))
    for k in range(0x17):
        table[24 * k] = 1 if rng.randrange(2) else 0
    s = magic_list(e, table, {"spell_a": 0xFF})
    names = s["names"]
    count = rng.randrange(0, 13)
    s["names"] = [names[rng.randrange(len(names))] for _ in range(max(count, 1))]
    # the label's length is 0x18 in every list the game makes: ui_panel steps
    # the names by it (+0x23), not by 24, so any other would read them askew
    s["length"] = 0x18
    s["names2"] = [list(n) for n in reversed(s["names"])]
    s["count"] = count
    s["rows"] = rng.randrange(1, 9)
    s["first"] = rng.randrange(max(count - s["rows"], 0) + 1) if count else 0
    s["sel_row"] = rng.choice((rng.randrange(s["rows"]), s["rows"], 0xFF))
    s["sel"] = (s["first"] + (s["sel_row"] if s["sel_row"] < s["rows"] else 0)) & 0xFF
    s["counts"] = [rng.choice((0xFF, 0, 1, 99, rng.randrange(256))) for _ in s["names"]]
    s["costs"] = [rng.choice((-1, 0, 5, 999, 123456, rng.randrange(10 ** 7))) for _ in s["names"]]
    s["qty"] = rng.choice((1, 2, 99, rng.randrange(1, 100)))
    s["gold"] = rng.choice((0, 50, 99999, rng.randrange(10 ** 7)))
    if rng.randrange(4) == 0:            # no title: the game asks +0 (tx), the model the glyphs
        s["title"] = []
        s["tx"] = s["ty"] = 0
    return s


def panel_modes_check(out=sys.stdout, n=380):
    """ui_panel in every mode from 0 to 0x12, now and then with 0x8000,
    over lists any_panel_list makes -- the quantity at gp+0x48 and the gold
    at 0x801b2534 laid in -- against the game's own run by tools/mipsrun.py
    over menu1: the 2D primitives alike."""
    import random
    import mipsrun
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run ui_panel over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    rng = random.Random(0x9A4E1)
    ok = 0
    first = None
    for i in range(n):
        s = any_panel_list(e, rng)
        mode = PANEL_MODES[i % len(PANEL_MODES)] | (0x8000 if rng.randrange(3) == 0 else 0)
        pulse = rng.randrange(0x60)
        ram = bytearray(base)
        at = _lay_list(ram, s)
        struct.pack_into("<I", ram, (GP + 0x48) & 0x1FFFFF, s["qty"])
        struct.pack_into("<I", ram, 0x1B2534, s["gold"])
        prims, _cpu = mipsrun.frame(ram, [(0x80025468, at, mode)], pulse)
        look = Look(ram)
        look.pulse = pulse
        f = Frame()
        panel(f, look, e, s, mode)
        got = mipsrun.two_d(prims)
        want = [(d, p) for d, p in f.order()]
        if got == want:
            ok += 1
        elif first is None:
            k = next((j for j, (a, b) in enumerate(zip(got, want)) if a != b), min(len(got), len(want)))
            first = (f"mode {mode:#x}: {len(got)} primitives, the model {len(want)}; at {k}: "
                     f"game {got[k] if k < len(got) else None} model {want[k] if k < len(want) else None}")
    print(f"  ui_panel in every mode 0..0x12, the 0x8000 flag among them, as the game's own draws "
          f"it over menu1: {ok} of {n} frames primitive for primitive", file=out)
    if first:
        print("  first difference: " + first, file=out)
    return ok == n


class _Out(Exception):
    """The scripted pad has no more words: the screen is still up."""


INVENTORY_B = 0x800C867E
STORAGE_SCREENS = (0x8001DEE4, 0x8001E1B4)      # "store", "take out"


def game_storage_run(base, which, inv_a, inv_b, st, cursor, presses):
    """menu_store (which 0) or menu_take_out (1) run whole by
    tools/mipsrun.py over `base`, the inventories, the worn and held bytes and
    the cursor (gp+0x1a, gp+0x1b) laid in, each pad_read_latch answered with
    the next of `presses` and the drawing, the models and the guide stood in
    for: (returned, words read, inventory_a, inventory_b, gp+0x48, the
    cursor)."""
    import mipsrun
    cpu = mipsrun.menu_cpu(base)
    a, b = INVENTORY_A & 0x1FFFFF, INVENTORY_B & 0x1FFFFF
    cpu.ram[a:a + 150] = bytes(inv_a)
    cpu.ram[b:b + 150] = bytes(inv_b)
    cpu.ram[0x1B25AF] = st["weapon"]
    cpu.ram[0x1B25AD] = st["item_b"]
    cpu.ram[0x1B25D4:0x1B25DB] = bytes(st["worn"])
    where = GP + 0x1A + which
    cpu.wr(where, 1, cursor)
    script = list(presses)
    read = [0]

    def latch(c):
        if not script:
            raise _Out
        read[0] += 1
        return script.pop(0)

    cpu.hooks[0x800279A4] = latch                      # pad_read_latch
    for at in (0x80027A40, 0x800279D8,                 # pad_wait_release, pad_drain_press
               0x80026FE4, 0x800270F8,                 # frame_begin, frame_end
               0x80025468, 0x80025B24,                 # ui_panel, the prompt's answers
               0x80025BE8, 0x80024F88):                # the model and the guide
        cpu.hooks[at] = lambda c: 0
    try:
        cpu.call(STORAGE_SCREENS[which])
        returned = True
    except _Out:
        returned = False
    return (returned, read[0], list(cpu.ram[a:a + 150]), list(cpu.ram[b:b + 150]),
            cpu.rd(GP + 0x48, 4), cpu.rd(where, 1))


STORAGE_ARRAYS = ((0x50, 0xE90, 0xF28), (0x50, 0x770, 0x808))   # names, counts, ids on each frame


def game_storage_list(base, which, inv_a, inv_b, st, cursor):
    """The list menu_store or menu_take_out builds, run by tools/mipsrun.py
    to its first ui_menu_chrome and read off its stack as storage_list's
    fields."""
    import mipsrun
    cpu = mipsrun.menu_cpu(base)
    a, b = INVENTORY_A & 0x1FFFFF, INVENTORY_B & 0x1FFFFF
    cpu.ram[a:a + 150] = bytes(inv_a)
    cpu.ram[b:b + 150] = bytes(inv_b)
    cpu.ram[0x1B25AF] = st["weapon"]
    cpu.ram[0x1B25AD] = st["item_b"]
    cpu.ram[0x1B25D4:0x1B25DB] = bytes(st["worn"])
    cpu.wr(GP + 0x1A + which, 1, cursor)
    got = {}
    names, counts, ids = STORAGE_ARRAYS[which]

    def built(c):
        sp = c.r[29]
        r = bytes(c.rd(sp + 0x18 + i, 1) for i in range(0x34))
        n = r[0x1E]
        got.update({
            "tx": struct.unpack_from("<h", r, 0)[0], "ty": struct.unpack_from("<h", r, 2)[0],
            "title": list(r[4:20]), "x": r[0x1C], "y": r[0x1D], "count": n,
            "rows": r[0x1F], "first": r[0x20], "sel": r[0x21], "sel_row": r[0x22],
            "length": r[0x23],
            "names": [[c.rd(sp + names + 24 * k + i, 1) for i in range(24)] for k in range(n)],
            "counts": [c.rd(sp + counts + k, 1) for k in range(n)],
            "ids": [c.rd(sp + ids + k, 1) for k in range(n)],
            "qty": c.rd(GP + 0x48, 4)})
        raise _Out

    cpu.hooks[0x800222FC] = built                     # ui_menu_chrome
    cpu.hooks[0x80027A9C] = lambda c: 0               # the model's load
    try:
        cpu.call(STORAGE_SCREENS[which])
    except _Out:
        pass
    return got


def storage_check(out=sys.stdout, n=200):
    """The storage's two screens, against the game's own run whole over
    menu1's RAM: random carried and stored things -- some worn or held, some
    in both item slots, some near 99 -- and a random run of pad words; how
    it ends, how many words it read, both inventories, the quantity and the
    cursor alike."""
    import random
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run the storage over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    confirm = struct.unpack_from("<I", base, (GP + 0x38) & 0x1FFFFF)[0]
    cancel = struct.unpack_from("<I", base, (GP + 0x3C) & 0x1FFFFF)[0]
    rng = random.Random(0x5704A6E)
    ok = 0
    first = None
    ends = {"left": 0, "moved": 0, "up": 0}
    built_ok = 0
    first_built = None
    for i in range(n):
        which = i & 1
        inv_a, inv_b = [0] * 150, [0] * 150
        for k in rng.sample(range(0x96), rng.randrange(0, 14)):
            inv_a[k] = rng.choice((1, 2, 3, rng.randrange(1, 100), 98, 99))
        for k in rng.sample(range(0x96), rng.randrange(0, 14)):
            inv_b[k] = rng.choice((1, 2, rng.randrange(1, 100), 97, 99))
        if rng.randrange(2):
            # the other side nearly full of one listed thing, for the refusal
            mine = [k for k in range(0x96) if (inv_b if which else inv_a)[k]]
            if mine:
                (inv_a if which else inv_b)[rng.choice(mine)] = rng.randrange(95, 100)
        carried = [k for k in range(0x96) if inv_a[k]] or [0xFF]
        worn = [rng.choice(carried + [0xFF] * 3) for _ in range(7)]
        if rng.randrange(4) == 0:
            worn[6] = worn[5]
        st = {"weapon": rng.choice(carried + [0xFF]), "worn": worn,
              "item_b": rng.choice(carried + [0xFF] * 3)}
        cursor = rng.randrange(0x100) if rng.randrange(4) == 0 else rng.randrange(6)
        words = [UP, DOWN, LEFT, RIGHT, RIGHT, confirm, confirm, cancel]
        presses = [rng.choice(words) for _ in range(rng.randrange(1, 16))]
        if rng.randrange(4) == 0:
            # the quantity raised on one row, then another chosen: the refusal
            presses = ([RIGHT] * rng.randrange(2, 7) + [rng.choice((UP, DOWN)), confirm]
                       + presses)
        import mipsrun
        mipsrun.HEARD.clear()
        g = game_storage_run(base, which, inv_a, inv_b, st, cursor, presses)
        g = g + (list(mipsrun.HEARD),)
        HEARD.clear()
        s = storage_list(e, which, inv_b if which else inv_a, st, cursor)
        gl = game_storage_list(base, which, inv_a, inv_b, st, cursor)
        keys = [k for k in gl if k in s]
        built_ok += all(gl[k] == s[k] for k in keys)
        if first_built is None and not all(gl[k] == s[k] for k in keys):
            k = next(k for k in keys if gl[k] != s[k])
            first_built = (f"case {i} ({'take out' if which else 'store'})'s list, {k}: "
                           f"game {gl[k]} model {s[k]}")
        ma, mb = list(inv_a), list(inv_b)
        end, used = storage_run(s, presses, ma, mb, confirm, cancel)
        m = (end is not None, used, ma, mb, s["qty"], s["sel"], list(HEARD))
        same = g == m
        ok += same
        ends["up" if end is None else "left" if end == -1 else "moved"] += 1
        if not same and first is None:
            k = next(j for j in range(7) if g[j] != m[j])
            name = ("returned", "words read", "inventory_a", "inventory_b", "quantity", "cursor",
                    "sounds")[k]
            first = f"case {i} ({'take out' if which else 'store'}), {name}: game {g[k]} model {m[k]}"
    print(f"  the storage's STORE and TAKE OUT, as the game's own menu_store and "
          f"menu_take_out run them press by press over menu1: {ok} of {n} runs alike, "
          f"the sounds among them "
          f"({ends['moved']} moved something, {ends['left']} left, {ends['up']} still up)",
          file=out)
    if first:
        print("  first difference: " + first, file=out)
    print(f"  their lists as the game's own builds them, to the first ui_menu_chrome: "
          f"{built_ok} of {n}", file=out)
    if first_built:
        print("  first difference: " + first_built, file=out)
    return ok == n and built_ok == n


# --- equipment: the three lists' loops ------------------------------------------

EQUIP_SCREENS = {"equip": 0x8001CBB8, "magic": 0x8001D0C4, "button": 0x8001D3A0}
UI_GUIDE = 0x80024F88
EQUIP_CALLS = {0x8002BDC0: "weapon", 0x8002BB84: "armour", 0x8002B928: "spell_a",
               0x8002BA38: "spell_b", 0x8002BB5C: "button_item"}


def equip_screen_press(s, press, screen, confirm, cancel):
    """One pad word on one of the equipment's three lists -- ui_equip_page's
    ("equip"), the MAGIC line's (sub_8001d0c4, "magic") or the BUTTON line's
    (sub_8001d3a0, "button") -- or on USE MAGIC's (menu_use_magic,
    "use_magic"), whose loop is MAGIC's but for its prompt's kind (0, not 5:
    the same words) and its cursor. While the list is up (s["mode"] 0) the list's
    ui_menu_chrome with kind 0 -- the rows' things handed to it by the
    equipment's and BUTTON's, none by MAGIC's -- its confirm heard 0xd and
    the prompt up (an empty list, USE MAGIC's alone, goes at any button);
    while ui_prompt asks (mode 1, s["prompt"] the answer lit)
    "USE" ends the screen with the row and "CANCEL" goes back to the list.
    TRIANGLE read on the list, with neither SELECT nor START, opens the guide
    at the loop's next turn on the chosen row -- kind 0 and the thing, or
    for a spell (MAGIC's rows, BUTTON's spell rows) kind 1 and the spell;
    "TAKE OFF" none -- heard here as ("guide", kind, id). None while the
    screen is up, -1 when it goes, or the row used."""
    if s["mode"] == 1:
        s["prompt"], ans = prompt_press(s["prompt"], press, confirm, cancel)
        if ans is None:
            return None
        if ans == 0:
            return s["sel"]
        s["mode"] = 0
        return None
    mode, result = chrome(s, press, 0, confirm, cancel, picks=screen not in ("magic", "use_magic"))
    if result == -1:
        return -1
    if mode == 1:
        hear(0xD)
        s["mode"], s["prompt"] = 1, 0
        return None
    if press & 0x10 and not press & 0x900:
        k = s["sel"]
        if screen in ("magic", "use_magic"):
            kind, ident = 1, s["ids"][k]
        elif screen == "button" and s["items"][k] == 0xFF:
            kind, ident = 1, s["spells"][k]
        else:
            kind, ident = 0, (s["items"] if screen == "button" else s["ids"])[k]
        if ident != 0xFF:
            hear(("guide", kind, ident))
    return None


def equip_screen_ends(s, screen, line, end):
    """What the screen does as it goes with `end` (equip_screen_press's -1 or
    row): ui_equip_page equip_weapon(id) for the weapon's line and
    equip_armour(id, slot) for the others', sub_8001d0c4 set_spell_a(id),
    sub_8001d3a0 set_spell_b(spell) and set_button_item(thing), and
    menu_use_magic the spell | 0x1000 it returns -- heard as (what,
    args...); nothing on the cancel."""
    if end == -1:
        return
    if screen == "equip":
        if line == 0:
            hear(("weapon", s["ids"][end]))
        else:
            hear(("armour", s["ids"][end], ARMOUR_SLOT[line]))
    elif screen == "magic":
        hear(("spell_a", s["ids"][end]))
    elif screen == "use_magic":
        hear(("cast", s["ids"][end] | 0x1000))     # what menu_use_magic returns
    else:
        hear(("spell_b", s["spells"][end]))
        hear(("button_item", s["items"][end]))


def equip_screen_list(e, screen, line, inv, table, st):
    """The list each screen builds, its mode 0 and prompt 0."""
    if screen == "equip":
        s = equip_list(e, inv, line, st)
    elif screen == "magic":
        s = magic_list(e, table, st)
    else:
        s = button_list(e, inv, table, st)
    s["mode"], s["prompt"], s["qty"] = 0, 0, 1
    return s


def equip_screen_run(s, screen, line, presses, confirm, cancel):
    """equip_screen_press over `presses` until the screen goes, and its end:
    (how it ended -- None while still up, -1 left, or the row used -- and the
    words read)."""
    used = 0
    for press in presses:
        used += 1
        end = equip_screen_press(s, press, screen, confirm, cancel)
        if end is not None:
            equip_screen_ends(s, screen, line, end)
            return end, used
    return None, used


EQUIPMENT_PAGE = 0x8001C7A8


def equipment_page_run(e, inv, table, st, presses, confirm, cancel):
    """menu_equipment (0x8001c7a8) over `presses`: the ten lines' list and
    its ui_menu_chrome with kind 0 and no things; the confirm heard 0xd and
    the line's screen run -- MAGIC's (1), BUTTON's (9), ui_equip_page(line)
    for the others -- on the words after it until it goes, its end done,
    and back to the lines; the cancel leaves. (how it ended -- None while up,
    -1 left -- the words read, and the screen up at the end: None or
    (screen, line))."""
    page = {"count": 10, "rows": 10, "sel": 0, "first": 0, "sel_row": 0, "qty": 1}
    sub = None
    used = 0
    for press in presses:
        used += 1
        if sub is None:
            mode, result = chrome(page, press, 0, confirm, cancel)
            if result == -1:
                return -1, used, None
            if mode == 1:
                hear(0xD)
                line = page["sel"]
                screen = "magic" if line == 1 else "button" if line == 9 else "equip"
                sub = (screen, line, equip_screen_list(e, screen, line, inv, table, st))
        else:
            screen, line, ss = sub
            end = equip_screen_press(ss, press, screen, confirm, cancel)
            if end is not None:
                equip_screen_ends(ss, screen, line, end)
                sub = None
    return None, used, None if sub is None else sub[:2]


def game_equip_screen(base, screen, line, inv, table, st, presses):
    """ui_equip_page(line), sub_8001d0c4, sub_8001d3a0 or the page of the
    ten lines before them, menu_equipment ("page"), run whole by
    tools/mipsrun.py over `base`, the inventory, the spell table and the
    worn and held bytes laid in, each pad_read_latch answered with the next
    of `presses`; the drawing, the model's frame and its read's opening and
    closing (sub_80027bb4, sub_80027c8c: critical sections) stood in for, ui_guide
    and the five routines that equip heard into mipsrun.HEARD with their
    arguments: (returned, words read, inventory_a)."""
    import mipsrun
    cpu = mipsrun.menu_cpu(base)
    a = INVENTORY_A & 0x1FFFFF
    cpu.ram[a:a + 150] = bytes(inv)
    t = SPELL_TABLE & 0x1FFFFF
    cpu.ram[t:t + len(table)] = bytes(table)
    cpu.ram[0x1B25AF] = st["weapon"]
    cpu.ram[0x1B25AB] = st["spell_a"]
    cpu.ram[0x1B25AC] = st["spell_b"]
    cpu.ram[0x1B25AD] = st["item_b"]
    cpu.ram[0x1B25D4:0x1B25DB] = bytes(st["worn"])
    script = list(presses)
    read = [0]

    def latch(c):
        if not script:
            raise _Out
        read[0] += 1
        return script.pop(0)

    cpu.hooks[0x800279A4] = latch
    for at in (0x80027A40, 0x800279D8, 0x80026FE4, 0x800270F8, 0x80025468, 0x80025B24,
               0x80025BE8,                         # the model's frame
               0x80027BB4, 0x80027C8C):            # its read opened and closed: the CD's
        cpu.hooks[at] = lambda c: 0
    cpu.hooks[UI_GUIDE] = lambda c: mipsrun.HEARD.append(("guide", c.r[5], c.r[6] & 0xFF))
    for at, what in EQUIP_CALLS.items():
        n = 2 if what == "armour" else 1
        cpu.hooks[at] = (lambda w, n: lambda c: mipsrun.HEARD.append(
            (w,) + tuple(c.r[4 + i] & 0xFF for i in range(n))))(what, n)
    try:
        if screen == "page":
            cpu.call(EQUIPMENT_PAGE)
        elif screen == "equip":
            cpu.call(EQUIP_SCREENS[screen], line)
        else:
            cpu.call(EQUIP_SCREENS[screen])
        returned = True
    except _Out:
        returned = False
    return returned, read[0], list(cpu.ram[a:a + 150])


USE_MAGIC = 0x8001C48C


def use_magic_run(s, presses, cursor, confirm, cancel):
    """menu_use_magic's loop (0x8001c540) over `presses`: equip_screen_press
    as MAGIC's, the cursor (gp+0x19) written with the selection after every
    ui_menu_chrome -- not while the prompt asks. (what it returns -- None
    while up, -1 left, or the spell | 0x1000 that pause_menu casts -- the
    words read, the cursor)."""
    used = 0
    for press in presses:
        used += 1
        asked = s["mode"] == 1
        end = equip_screen_press(s, press, "use_magic", confirm, cancel)
        if not asked:
            cursor = s["sel"] & 0xFF
        if end is not None:
            return (-1 if end == -1 else s["ids"][end] | 0x1000), used, cursor
    return None, used, cursor


def game_use_magic(base, table, cursor, presses):
    """menu_use_magic run whole over `base`, the spell table and gp+0x19 laid
    in, the pad scripted, the drawing and the model stood in for, ui_guide
    heard into mipsrun.HEARD: (what it returned or None, words read, gp+0x19)."""
    import mipsrun
    cpu = mipsrun.menu_cpu(base)
    t = SPELL_TABLE & 0x1FFFFF
    cpu.ram[t:t + len(table)] = bytes(table)
    cpu.wr(GP + 0x19, 1, cursor)
    script = list(presses)
    read = [0]

    def latch(c):
        if not script:
            raise _Out
        read[0] += 1
        return script.pop(0)

    cpu.hooks[0x800279A4] = latch
    for at in (0x80027A40, 0x800279D8, 0x80026FE4, 0x800270F8, 0x80025468, 0x80025B24,
               0x80025BE8, 0x80027BB4, 0x80027C8C):
        cpu.hooks[at] = lambda c: 0
    cpu.hooks[UI_GUIDE] = lambda c: mipsrun.HEARD.append(("guide", c.r[5], c.r[6] & 0xFF))
    try:
        got = mipsrun.s32(cpu.call(USE_MAGIC))
    except _Out:
        got = None
    return got, read[0], cpu.rd(GP + 0x19, 1)


def use_magic_check(out=sys.stdout, n=400):
    """USE MAGIC against the game's own menu_use_magic run whole over menu1:
    random unlocked spells (now and then none of 0x17..0x1e), cursors, and
    runs of words with TRIANGLE among them, both control types' masks; what
    it returns, the words read, the cursor, the sounds and the guide's
    calls alike."""
    import random
    import mipsrun
    import spells as _spells
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run USE MAGIC over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    confirm = struct.unpack_from("<I", base, (GP + 0x38) & 0x1FFFFF)[0]
    cancel = struct.unpack_from("<I", base, (GP + 0x3C) & 0x1FFFFF)[0]
    rows = b"".join(_spells.rows())
    rng = random.Random(0x05E3A6)
    ok = 0
    first = None
    ends = {"cast": 0, "left": 0, "up": 0}
    for i in range(n):
        table = bytearray(rows)
        for k in rng.sample(range(0x60), rng.randrange(0, 24)):
            table[24 * k] = 1
        if rng.randrange(5) == 0:
            for k in range(0x17, 0x1F):
                table[24 * k] = 0
        cursor = rng.randrange(0x100) if rng.randrange(4) == 0 else rng.randrange(8)
        words = [UP, DOWN, UP, DOWN, LEFT, RIGHT, confirm, confirm, cancel, 0x10, 0x10,
                 0x110, 0x810, 0, UP | 0x10, confirm | 0x10]
        presses = [rng.choice(words) for _ in range(rng.randrange(1, 18))]
        cbase, c, x = base, confirm, cancel
        if i & 1:
            cbase = bytearray(base)
            c, x = cancel, confirm
            struct.pack_into("<II", cbase, (GP + 0x38) & 0x1FFFFF, c, x)
        mipsrun.HEARD.clear()
        g = game_use_magic(cbase, table, cursor, presses)
        g = g + ([tuple(h) if isinstance(h, tuple) else h for h in mipsrun.HEARD],)
        HEARD.clear()
        s = use_magic_list(e, table, cursor)
        s["mode"], s["prompt"], s["qty"] = 0, 0, 1
        m = use_magic_run(s, presses, cursor, c, x) + (list(HEARD),)
        same = g == m
        ok += same
        ends["up" if m[0] is None else "left" if m[0] == -1 else "cast"] += 1
        if not same and first is None:
            k = next(j for j in range(4) if g[j] != m[j])
            first = (f"case {i}, {('returned', 'words read', 'cursor', 'heard')[k]}: "
                     f"game {g[k]} model {m[k]}")
    print(f"  USE MAGIC as the game's own menu_use_magic runs it press by press over menu1: "
          f"{ok} of {n} runs alike, the cursor, the sounds and the guide's calls among them "
          f"({ends['cast']} cast, {ends['left']} left, {ends['up']} still up)", file=out)
    if first:
        print("  first difference: " + first, file=out)
    return ok == n


EQUIP_LINES = (0, 2, 3, 4, 5, 6, 7, 8)


def equip_screens_check(out=sys.stdout, n=250):
    """The equipment's page and its three lists against the game's own run whole over
    menu1: random carried things and unlocked spells, random worn and held
    bytes (both item slots sometimes one thing), a random run of pad words
    with TRIANGLE, SELECT and START among them; how it ends, how many words
    it read, the inventory as it leaves it, and the sounds, the guide's
    calls and the equipping alike, in order."""
    import random
    import spells as _spells
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run the equipment over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    confirm = struct.unpack_from("<I", base, (GP + 0x38) & 0x1FFFFF)[0]
    cancel = struct.unpack_from("<I", base, (GP + 0x3C) & 0x1FFFFF)[0]
    rows = b"".join(_spells.rows())
    rng = random.Random(0xE901)
    ok = 0
    first = None
    ends = {"left": 0, "used": 0, "up": 0}
    guides = 0
    for i in range(n):
        screen = ("equip", "equip", "magic", "button", "page")[i % 5]
        line = rng.choice(EQUIP_LINES) if screen == "equip" else \
            {"magic": 1, "button": 9, "page": None}[screen]
        inv = [0] * 150
        for k in rng.sample(range(0x96), rng.randrange(0, 30)):
            inv[k] = rng.choice((1, 1, 2, rng.randrange(1, 100)))
        table = bytearray(rows)
        for k in rng.sample(range(0x60), rng.randrange(0, 20)):
            table[24 * k] = 1
        carried = [k for k in range(0x96) if inv[k]] or [0xFF]
        worn = [rng.choice(carried + [0xFF] * 2) for _ in range(7)]
        if rng.randrange(4) == 0:
            worn[6] = worn[5]
        if worn[5] != 0xFF and rng.randrange(3) == 0:
            inv[worn[5]] = max(inv[worn[5]], 2)
        unlocked = [k for k in range(0x60) if table[24 * k] == 1]
        st = {"weapon": rng.choice(carried + [0xFF]), "worn": worn,
              "spell_a": rng.choice(unlocked + [0xFF]) if rng.randrange(3) else rng.randrange(0x100),
              "spell_b": rng.choice(unlocked + [0xFF] * 2),
              "item_b": rng.choice(carried + [0xFF] * 2)}
        words = [UP, DOWN, UP, DOWN, LEFT, RIGHT, confirm, confirm, cancel, 0x10, 0x10,
                 0x110, 0x810, 0x80, 0, UP | 0x10, DOWN | 0x10, confirm | 0x10]
        presses = [rng.choice(words) for _ in range(rng.randrange(1, 18))]
        if screen == "page":
            # longer, and a line chosen more often than left
            presses = [confirm if p == cancel and rng.randrange(2) else p for p in presses] + \
                [rng.choice(words) for _ in range(rng.randrange(0, 18))]
        if i & 8:
            # the other control types' confirm and cancel (apply_control_scheme)
            run_confirm, run_cancel = cancel, confirm
        else:
            run_confirm, run_cancel = confirm, cancel
        import mipsrun
        mipsrun.HEARD.clear()
        cbase = base
        if i & 8:
            cbase = bytearray(base)
            struct.pack_into("<II", cbase, (GP + 0x38) & 0x1FFFFF, run_confirm, run_cancel)
        g = game_equip_screen(cbase, screen, line, inv, table, st, presses)
        g = g + ([tuple(h) if isinstance(h, tuple) else h for h in mipsrun.HEARD],)
        HEARD.clear()
        if screen == "page":
            end, used, up = equipment_page_run(e, inv, table, st, presses, run_confirm,
                                               run_cancel)
            if up is not None:
                line = up[1]
            screen_up = "page" if up is None else up[0]
        else:
            s = equip_screen_list(e, screen, line, inv, table, st)
            end, used = equip_screen_run(s, screen, line, presses, run_confirm, run_cancel)
            screen_up = screen
        held = list(inv)
        if end is None and screen_up == "equip" and line in (7, 8):
            # ui_equip_page holds the other item slot's thing one less in
            # inventory_a while it is up (0x8001cd10) and gives it back as it
            # goes (0x8001d07c); the port counts a copy (menu.gd equip_list)
            other = worn[6 if line == 7 else 5]
            if other != 0xFF:
                held[other] = (held[other] - 1) & 0xFF
        m = (end is not None, used, held, list(HEARD))
        same = g == m
        ok += same
        guides += sum(1 for h in HEARD if isinstance(h, tuple) and h[0] == "guide")
        ends["up" if end is None else "left" if end == -1 else "used"] += 1
        if not same and first is None:
            k = next(j for j in range(4) if g[j] != m[j])
            name = ("returned", "words read", "inventory_a", "heard")[k]
            first = f"case {i} ({screen} line {line}), {name}: game {g[k]} model {m[k]}"
    print(f"  the equipment's page and lists -- menu_equipment, ui_equip_page, MAGIC's "
          f"sub_8001d0c4, BUTTON's sub_8001d3a0 -- as the game's own run them press by press over menu1: {ok} of "
          f"{n} runs alike, the sounds, the guide's {guides} calls and the equipping among "
          f"them ({ends['used']} used a row, {ends['left']} left, {ends['up']} still up)",
          file=out)
    if first:
        print("  first difference: " + first, file=out)
    return ok == n


# --- the pages of lines: the main page, records, storage, system, the shop ---

# each page: its routine, its last line, the screens its lines open, and
# whether it sounds 0xc as it comes up
MENU_PAGES = {
    "main": (0x8001A774, 5, (0x8001AA84, 0x8001C48C, 0x8001C7A8, 0x8001D784, 0x8001DD94,
                             0x8001E484), True),
    "records": (0x8001D784, 1, (0x8001D8A4, 0x8001D944), False),
    "storage": (0x8001DD94, 1, (0x8001DEE4, 0x8001E1B4), False),
    "system": (0x8001E484, 4, (0x8001E710, 0x8001EC84, 0x8001F004, 0x8001F31C, 0x8001F8B4),
               False),
    "shop": (0x80021114, 1, (0x80021298, 0x80021724), True),
}
MUSIC_VOLUME = 0x801B25DC          # OPTION 1's music byte, which QUIT GAME's wait fades


def choice(sel, last, press, confirm, cancel):
    """sub_800221e8, one word: (sel, the line chosen or -1, cancelled)."""
    if press & UP:
        hear(0xC)
        return (last if sel == 0 else sel - 1), -1, False
    if press & DOWN:
        hear(0xC)
        return (0 if sel == last else sel + 1), -1, False
    if press & confirm:
        hear(0xD)
        return sel, sel, False
    if press & cancel:
        hear(0xE)
        return sel, -1, True
    return sel, -1, False


def page_run(page, presses, answers, confirm, cancel, volume=0):
    """One of the pages of lines run over `presses`, the screens its lines
    open heard as ("screen", line) and answering with the next of `answers`
    where the page reads what they return:
    * pause_menu ("main"): ui_sound(0xc) as it comes up; USE ITEM, USE MAGIC
      and SYSTEM answer, -1 being nothing; anything else ends the page --
      sub_80027310(1) after -2 and -3 (the world left), (0) else -- a spell
      | 0x1000 cast (cast_spell) and -1 returned;
    * menu_records, item_menu: their screens answer nothing; the cancel ends
      them;
    * menu_system: LOAD's 0 is -3, QUIT GAME's 0 is -2, any other answer of
      theirs but -1 ends the page with it; -2 first fades the music out over
      0x5a frames of "please wait", one step a frame (sub_800677e8);
    * menu_shop(n): ui_sound(0xc) as it comes up; the cancel ends it, then
      sub_80027310(0).
    (what it returned -- None while up -- the words read)."""
    _routine, last, screens, opens = MENU_PAGES[page]
    if opens:
        hear(0xC)
    sel, chosen, result = 0, -1, -0x63
    used = 0
    words = list(presses)
    while True:
        if chosen != -1:
            hear(("screen", chosen))
            if page == "main" and chosen in (0, 1, 5):
                v = answers.pop(0)
                result = -0x63 if v == -1 else v
            elif page == "system" and chosen in (0, 4):
                v = answers.pop(0)
                result = v if v != 0 else (-3 if chosen == 0 else -2)
                if result == -1:
                    result = -0x63
        if result != -0x63:
            break
        if not words:
            return None, used
        used += 1
        sel, chosen, cancelled = choice(sel, last, words.pop(0), confirm, cancel)
        if cancelled:
            result = -1
    if page == "main":
        hear(("restore", 1 if result in (-3, -2) else 0))
        if result not in (-1, -2, -3) and result & 0x1000:
            hear(("cast", result & 0xFFF))
            result = -1
    elif page == "system" and result == -2:
        for _ in range(0x5A):
            if volume > 0:
                volume -= 1
            hear(("music", volume, volume))
    elif page == "shop":
        hear(("restore", 0))
    return result, used


def game_page_run(base, page, presses, answers, volume=0, n=0):
    """The page's routine run whole over `base`, the pad scripted, its
    screens stood in for -- heard as ("screen", line) and answering with the
    next of `answers` -- and sub_80027310, cast_spell and the music's volume
    heard with their arguments; the drawing and the CD stood in for: (what
    it returned or None, the words read)."""
    import mipsrun
    routine, _last, screens, _opens = MENU_PAGES[page]
    cpu = mipsrun.menu_cpu(base)
    cpu.wr(MUSIC_VOLUME, 1, volume)
    script = list(presses)
    queue = list(answers)
    read = [0]

    def latch(c):
        if not script:
            raise _Out
        read[0] += 1
        return script.pop(0)

    answering = {"main": (0, 1, 5), "system": (0, 4)}.get(page, ())

    def screen(k):
        def run(c):
            mipsrun.HEARD.append(("screen", k))
            if k in answering:
                return queue.pop(0) & 0xFFFFFFFF
            return 0
        return run

    cpu.hooks[0x800279A4] = latch
    for k, a in enumerate(screens):
        cpu.hooks[a] = screen(k)
    cpu.hooks[0x80027310] = lambda c: mipsrun.HEARD.append(("restore", c.r[4]))
    cpu.hooks[0x8002DEEC] = lambda c: mipsrun.HEARD.append(("cast", c.r[4]))
    cpu.hooks[0x800677E8] = lambda c: mipsrun.HEARD.append(
        ("music", mipsrun.s32(c.r[5] << 16) >> 16, mipsrun.s32(c.r[6] << 16) >> 16))
    for a in (0x80027A40, 0x800279D8, 0x80026FE4, 0x800270F8, 0x800252F4, 0x800227EC,
              0x80027198, 0x80027BB4, 0x80027C8C, 0x8001EB3C, 0x80061E00):
        cpu.hooks[a] = lambda c: 0
    try:
        got = mipsrun.s32(cpu.call(routine, n))
    except _Out:
        got = None
    return got, read[0]


def pages_check(out=sys.stdout, n=500):
    """The five pages of lines against the game's own run whole over menu1,
    their screens stood in for with random answers -- -1, 0, a spell |
    0x1000, -2, -3, anything -- and random runs of words, both control
    types' masks, the music's byte anything: what each returns, the words
    read, and the sounds, the screens opened, the restores, the casts and
    the music's steps, in order."""
    import random
    import mipsrun
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run the pages over", file=out)
        return True
    base = bytearray(open(path, "rb").read())
    confirm = struct.unpack_from("<I", base, (GP + 0x38) & 0x1FFFFF)[0]
    cancel = struct.unpack_from("<I", base, (GP + 0x3C) & 0x1FFFFF)[0]
    rng = random.Random(0x9A6E5)
    names = list(MENU_PAGES)
    ok = 0
    first = None
    tally = dict.fromkeys(names, 0)
    for i in range(n):
        page = names[i % len(names)]
        c, x = (confirm, cancel) if i & 1 else (cancel, confirm)
        cbase = base
        if not i & 1:
            cbase = bytearray(base)
            struct.pack_into("<II", cbase, (GP + 0x38) & 0x1FFFFF, c, x)
        words = [UP, DOWN, UP, DOWN, c, c, x, 0x10, 0x80, 0]
        presses = [rng.choice(words) for _ in range(rng.randrange(1, 16))]
        answers = [rng.choice((-1, -1, -1, 0, -2, -3, 1, 0x1000 | rng.randrange(0x60),
                               rng.randrange(-0x100, 0x100))) for _ in range(20)]
        volume = rng.choice((0, 1, 0x40, 0x7F, rng.randrange(0x100)))
        mipsrun.HEARD.clear()
        g = game_page_run(cbase, page, presses, answers, volume, rng.randrange(5))
        g = g + ([tuple(h) if isinstance(h, tuple) else h for h in mipsrun.HEARD],)
        HEARD.clear()
        m = page_run(page, presses, list(answers), c, x, volume) + (list(HEARD),)
        if page in ("records", "storage", "shop"):
            # these return nothing: only whether they did
            g = (g[0] is not None,) + g[1:]
            m = (m[0] is not None,) + m[1:]
        same = g == m
        ok += same
        tally[page] += same
        if not same and first is None:
            k = next(j for j in range(3) if g[j] != m[j])
            first = (f"case {i} ({page}), {('returned', 'words read', 'heard')[k]}: "
                     f"game {g[k]} model {m[k]}")
    print(f"  the pages of lines -- pause_menu, menu_records, item_menu, menu_system, "
          f"menu_shop -- as the game's own run them press by press over menu1: {ok} of {n} "
          f"runs alike, the sounds, the screens, the casts and the music's fade among them ("
          + ", ".join(f"{k} {v}" for k, v in tally.items()) + ")", file=out)
    if first:
        print("  first difference: " + first, file=out)
    return ok == n


# --- system: BUTTON CONFIG ----------------------------------------------------

BUTTON_WORDS = 0x8001135C       # four 8-byte words: attack, event, magic, status
ACTION_WORDS = 0x8001137C       # nine 16-byte: move left .. turn right
SCHEME_NAMES = 0x8001140C       # seven 8-byte: type a .. type g
# options_screen's two switches, read with their delay slots: for each action
# scheme the word beside each of the four buttons, and for each movement
# scheme the action beside each of the six after them
OPTION_ACTIONS = ((0, 1, 2, 3), (2, 1, 0, 3), (0, 3, 2, 1), (2, 3, 0, 1))
OPTION_MOVES = ((0, 1, 2, 3, 4, 5), (1, 3, 0, 2, 4, 5), (0, 2, 1, 3, 4, 5),
                (7, 1, 8, 3, 4, 6), (1, 3, 7, 8, 4, 6), (7, 8, 1, 3, 4, 6),
                (3, 0, 1, 2, 4, 5))


def c_string(e, at, n):
    """The bytes at `at`, up to the first NUL within n."""
    b = bytes(e.bytes(at, n))
    return list(b.split(b"\0")[0])


def options_page(f, look, e, action, move, row):
    """options_screen (0x80023fd4), BUTTON CONFIG's page: buttons 0..3 at x
    0x89 from y 0x31, 14 apart, each with its word for the action scheme
    beside it at x 0x9b; buttons 4..9 from y 0x6f with their actions for the
    movement scheme; "action" and the action scheme's name at (0x32, 0x32)
    and (0x3a, 0x40), "move" and the movement scheme's at (0x32, 0x70) and
    (0x3a, 0x7e) -- all with their shadows; the pulsing bar 0x35 x 0xf at x
    0x37 on the row chosen (y 0x3c or 0x7a); the frame 0x102 x 0xb0 at
    (0x1f, 0x20); and its own legend, button 9 "select" and the cancel's
    "return"."""
    for i in range(4):
        button(f, look, e, 0x89, 0x31 + 14 * i, i)
        small_text(f, look, e, 0x9B, 0x32 + 14 * i,
                   c_string(e, BUTTON_WORDS + 8 * OPTION_ACTIONS[action][i], 8), 1, 0)
    for i in range(6):
        button(f, look, e, 0x89, 0x6F + 14 * i, 4 + i)
        small_text(f, look, e, 0x9B, 0x70 + 14 * i,
                   c_string(e, ACTION_WORDS + 16 * OPTION_MOVES[move][i], 16), 1, 0)
    small_text(f, look, e, 0x32, 0x32, c_string(e, 0x8009C2A8, 8), 1, 0)
    small_text(f, look, e, 0x3A, 0x40, c_string(e, SCHEME_NAMES + 8 * action, 8), 1, 0)
    small_text(f, look, e, 0x32, 0x70, c_string(e, 0x8009C2B0, 8), 1, 0)
    small_text(f, look, e, 0x3A, 0x7E, c_string(e, SCHEME_NAMES + 8 * move, 8), 1, 0)
    c0, c1 = bar_colour(look)
    tpage, clut, u, v, w, h = record(e, RECORDS + 12 * 8)
    f.add(49, quad(0x37, 0x7A if row else 0x3C, 0x35, 0xF, u, v, w, h,
                   tpage, clut, c0 | (c0 << 8) | (c1 << 16), 1))
    frame(f, look, e, 0x1F, 0x20, 0x102, 0xB0)
    button(f, look, e, 0x5B, 0xD6, 9)
    small_text(f, look, e, 0x69, 0xD6, c_string(e, 0x8009C290, 8), 0, 0)
    button(f, look, e, 0xA0, 0xD6, look.cancel)
    small_text(f, look, e, 0xAA, 0xD6, c_string(e, 0x8009C288, 8), 0, 0)


def button_config_press(st, press, cancel):
    """One pad word on BUTTON CONFIG (0x8001f31c): the cancel leaves; UP or
    DOWN turns between the two rows, the action scheme (0) and the movement
    scheme (1); LEFT lowers the row's scheme and RIGHT raises it, held to
    0..3 and 0..6. `st` holds "action", "move", "row"; True when it leaves,
    and then the caller stores the two and runs apply_control_scheme."""
    if press & cancel:
        hear(0xE)
        return True
    if press & (UP | DOWN):
        hear(0xC)
        st["row"] = 1 if st["row"] == 0 else 0
    elif press & LEFT:
        hear(0xC)
        k = "move" if st["row"] else "action"
        if st[k]:
            st[k] -= 1
    elif press & RIGHT:
        hear(0xC)
        k = "move" if st["row"] else "action"
        st[k] = min(st[k] + 1, 6 if st["row"] else 3)
    return False


def options_check(out=sys.stdout):
    """BUTTON CONFIG against the game's own code over menu1: options_screen
    drawn for every action scheme, movement scheme and row, at two pulses;
    and the screen (0x8001f31c) run whole on random runs of pad words, the
    two scheme bytes it leaves and the words it reads."""
    import random
    import mipsrun
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run the options over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    ok = runs = 0
    first = None
    for action in range(4):
        for move in range(7):
            for row in (0, 1):
                for pulse in (0x11, 0x47):
                    prims, _cpu = mipsrun.frame(base, [(0x80023FD4, action, move, row)], pulse)
                    look = Look(base)
                    look.pulse = pulse
                    f = Frame()
                    options_page(f, look, e, action, move, row)
                    got = mipsrun.two_d(prims)
                    want = [(d, p) for d, p in f.order()]
                    runs += 1
                    ok += got == want
                    if got != want and first is None:
                        k = next((j for j, (a, b) in enumerate(zip(got, want)) if a != b),
                                 min(len(got), len(want)))
                        first = (f"action {action} move {move} row {row}: {len(got)} primitives, "
                                 f"the model {len(want)}; at {k}: game "
                                 f"{got[k] if k < len(got) else None} model "
                                 f"{want[k] if k < len(want) else None}")
    print(f"  BUTTON CONFIG's page as the game's own options_screen draws it over menu1: "
          f"{ok} of {runs} frames primitive for primitive", file=out)
    if first:
        print("  first difference: " + first, file=out)
    cancel = struct.unpack_from("<I", base, (GP + 0x3C) & 0x1FFFFF)[0]
    confirm = struct.unpack_from("<I", base, (GP + 0x38) & 0x1FFFFF)[0]
    rng = random.Random(0xB077)
    ok2 = 0
    first2 = None
    n = 120
    for i in range(n):
        st = {"action": rng.randrange(4), "move": rng.randrange(7), "row": 0}
        words = [UP, DOWN, LEFT, RIGHT, LEFT, RIGHT, confirm, cancel]
        presses = [rng.choice(words[:-1]) for _ in range(rng.randrange(0, 20))]
        if rng.randrange(4):
            presses.append(cancel)
        import mipsrun
        mipsrun.HEARD.clear()
        g = game_button_config(base, st["action"], st["move"], presses)
        g = g + (list(mipsrun.HEARD),)
        HEARD.clear()
        used = 0
        left = False
        for p in presses:
            used += 1
            if button_config_press(st, p, cancel):
                left = True
                break
        m = (left, used, st["action"], st["move"], None if left else st["row"], list(HEARD))
        ok2 += g == m
        if g != m and first2 is None:
            first2 = f"run {i}: game {g} model {m}"
    print(f"  BUTTON CONFIG run whole by the game's own code, the pad scripted: {ok2} of {n} "
          f"runs end alike, read as many words and leave the two schemes (and, still up, "
          f"the row) alike, the sounds among them", file=out)
    if first2:
        print("  first difference: " + first2, file=out)
    return ok == runs and ok2 == n


def game_button_config(base, action, move, presses):
    """0x8001f31c run whole over `base` with 0x801b25e2 and e3 laid in and
    pad_read_latch answering `presses` a word at a time, the drawing and
    apply_control_scheme stood in for: (returned, words read, the action
    scheme, the movement scheme, the row) -- the two bytes it stored when it
    returned, and while it is still up the registers it keeps them in until
    then ($s1, $s2; the row $s3)."""
    import mipsrun
    cpu = mipsrun.menu_cpu(base)
    cpu.ram[0x1B25E2] = action
    cpu.ram[0x1B25E3] = move
    script = list(presses)
    read = [0]
    held = []

    def latch(c):
        if not script:
            held.extend((c.r[17] & 0xFF, c.r[18] & 0xFF, c.r[19]))
            raise _Out
        read[0] += 1
        return script.pop(0)

    cpu.hooks[0x800279A4] = latch
    for at in (0x80027A40, 0x800279D8, 0x80026FE4, 0x800270F8, 0x80023FD4, 0x8001F4C0):
        cpu.hooks[at] = lambda c: 0
    try:
        cpu.call(0x8001F31C)
    except _Out:
        return (False, read[0]) + tuple(held)
    return True, read[0], cpu.ram[0x1B25E2], cpu.ram[0x1B25E3], None


# --- system: OPTION 2, the display ----------------------------------------------

# the five bytes OPTION 2 sets, in its rows' order: the panel's style, the
# compass's (0..2 each), the turning model in the lists, the walking bob, and
# the menus' boxes clear or solid (0 or 1 each); a new character's (sub_8002b64c)
DISPLAY_BYTES = (0x801B25DD, 0x801B25DE, 0x801B25DF, 0x801B25E0, 0x801B25E4)
DISPLAY_DEFAULT = (2, 2, 1, 1, 1)
# ui_display_values's words, immediates in its code: three plates' letters for the
# two styles, and "on"/"off" -- "clear"/"solid" on the last row
STYLE_LETTERS = ([0x00, 0xFF], [0x01, 0xFF], [0x02, 0xFF])
WORD_ON = [0x7F, 0x7F, 0x0E, 0x0D, 0xFF]
WORD_OFF = [0x7F, 0x7F, 0x0E, 0x05, 0x05, 0xFF]
WORD_CLEAR = [0x02, 0x0B, 0x04, 0x00, 0x11, 0xFF]
WORD_SOLID = [0x12, 0x0E, 0x0B, 0x08, 0x03, 0xFF]


def display_values(f, look, e, values):
    """ui_display_values (0x800246bc): OPTION 2's five values beside its lines.
    The two styles, rows at y 0x3a and 0x54, are three plates (record 5) at x
    0xab, 0xc7 and 0xe3 lettered A, B, C -- A lit for 2, B for 1, C for 0 --
    each letter 4 to the right of its plate's place; the three switches, from
    y 0x6e, 26 apart, are two smaller plates (record 1) at 0xab and 0xe5,
    "on" and "off" ("clear" and "solid" on the last), the first lit for 1.
    A plate lit is sub_80026020's and its word ui_draw_label's; the others
    ui_label_plate's and sub_80026158's."""
    style = record(e, LABEL_STYLE)
    big = record(e, RECORDS + 12 * 5)
    small = record(e, RECORDS + 12 * 1)
    y = 0x3A
    for row in range(2):
        v = values[row]
        lit = 0 if v == 2 else 1 if v == 1 else 2
        for i, x in enumerate((0xAB, 0xC7, 0xE3)):
            if i == lit:
                lit_plate(f, look, big, x, y, look.pulse2)
                draw_label(f, look, style, x + 4, y, STYLE_LETTERS[i])
            else:
                title_plate(f, look, big, x, y)
                dim_label(f, look, style, x + 4, y, STYLE_LETTERS[i])
        y += 0x1A
    for row in range(3):
        one, two = (WORD_CLEAR, WORD_SOLID) if row == 2 else (WORD_ON, WORD_OFF)
        if values[2 + row] == 1:
            lit_plate(f, look, small, 0xAB, y, look.pulse2)
            draw_label(f, look, style, 0xAB, y, one)
            title_plate(f, look, small, 0xE5, y)
            dim_label(f, look, style, 0xE5, y, two)
        else:
            title_plate(f, look, small, 0xAB, y)
            dim_label(f, look, style, 0xAB, y, one)
            lit_plate(f, look, small, 0xE5, y, look.pulse2)
            draw_label(f, look, style, 0xE5, y, two)
        y += 0x1A


def display_page(f, look, e, values, row):
    """OPTION 2's frame: sub_800252f4(5, 5, row, 1) -- page 5's five lines,
    the row chosen lit -- and ui_display_values's values beside them."""
    menu_page(f, look, e, 5, 5, row, legend_mode=1)
    display_values(f, look, e, values)


def display_press(st, press, confirm, cancel):
    """One pad word on OPTION 2 (0x8001f004): UP and DOWN move round the five
    rows; the confirm, RIGHT or LEFT change the row's value -- the two styles
    stepping 2, 1, 0, 2 on the confirm and RIGHT and the other way on LEFT,
    the three switches turned over by any of them (v < 1) -- and the cancel
    leaves. `st` holds "values" (five) and "row"; True when it leaves, the
    caller then storing the five and running panel_colours."""
    v = st["values"]
    r = st["row"]
    if press & UP:
        hear(0xC)
        st["row"] = 4 if r == 0 else r - 1
    elif press & DOWN:
        hear(0xC)
        st["row"] = 0 if r == 4 else r + 1
    elif press & (confirm | RIGHT | LEFT):
        hear(0xD)
        if r >= 2:
            v[r] = 1 if v[r] < 1 else 0
        elif press & (confirm | RIGHT):
            v[r] = 2 if v[r] == 0 else v[r] - 1
        else:
            v[r] = 0 if v[r] == 2 else v[r] + 1
    elif press & cancel:
        hear(0xE)
        return True
    return False


def panel_look(semi, bright):
    """panel_colours (0x8001f274): the menus' colours for the panel's switch (0x801b25e4)
    and the brightness (0x801b25e1) -- clear (1): boxes 0x78, the shadow 0x30
    and the text 0x80 plus half of what the brightness is over 0x80; solid
    (0): boxes 0x57, the shadow 0x80 and the text 0x30 less that half. The
    halving rounds toward zero. {"box", "text", "shadow"} as gp+0x58, +0x5c
    (+0x60, +0x64 the same) and +0x68."""
    half = int((bright - 0x80) / 2)
    if semi == 0:
        text = 0x30 - half if bright >= 0x81 else 0x30
        return {"box": 0x57, "text": text & 0xFFFFFFFF, "shadow": 0x80}
    return {"box": 0x78, "text": (half + 0x80) & 0xFFFFFFFF, "shadow": 0x30}


def game_display(base, values, presses):
    """0x8001f004 run whole over `base` with the five bytes laid in and
    pad_read_latch answering `presses` a word at a time, the drawing stood in
    for: (returned, words read, the five values, the row) -- the bytes it
    stored when it returned, and while it is still up the five it keeps on
    its stack (sp+0x10) and the row ($s1)."""
    import mipsrun
    cpu = mipsrun.menu_cpu(base)
    for a, v in zip(DISPLAY_BYTES, values):
        cpu.ram[a & 0x1FFFFF] = v
    script = list(presses)
    read = [0]
    held = []

    def latch(c):
        if not script:
            held.append([c.rd(c.r[29] + 0x10 + k, 1) for k in range(5)])
            held.append(c.r[17])
            raise _Out
        read[0] += 1
        return script.pop(0)

    cpu.hooks[0x800279A4] = latch
    for at in (0x80027A40, 0x800279D8, 0x80026FE4, 0x800270F8, 0x800252F4, 0x800246BC):
        cpu.hooks[at] = lambda c: 0
    try:
        cpu.call(0x8001F004)
    except _Out:
        return False, read[0], held[0], held[1]
    return True, read[0], [cpu.ram[a & 0x1FFFFF] for a in DISPLAY_BYTES], None


def display_check(out=sys.stdout):
    """OPTION 2 against the game's own code over menu1: the page and its
    values drawn for every value of the five and a row each; the screen run
    whole on random runs of pad words; and the colours of panel_colours for both
    panels at brightnesses across the byte."""
    import random
    import mipsrun
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run the options over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    at = 0x801F0000
    ok = runs = 0
    first = None
    k = 0
    for a in range(3):
        for b in range(3):
            for c in range(2):
                for d in range(2):
                    for p in range(2):
                        values = [a, b, c, d, p]
                        row, pulse = k % 5, (0x0B, 0x33, 0x52)[k % 3]
                        pulse2 = (0x21, 0x44, 0x5F, 0x00)[k % 4]
                        k += 1
                        ram = bytearray(base)
                        ram[at & 0x1FFFFF:(at & 0x1FFFFF) + 5] = bytes(values)
                        # frame_begin steps gp+0x50 as it does gp+0x4c
                        struct.pack_into("<I", ram, (GP + 0x50) & 0x1FFFFF, (pulse2 - 1) % 0x60)
                        # every other frame with the panel solid, in the colours
                        # panel_colours gives it
                        if k % 2:
                            lk = panel_look(0, ram[0x1B25E1])
                            ram[0x1B25E4] = 0
                            for o, v in ((0x58, lk["box"]), (0x5C, lk["text"]), (0x60, lk["text"]),
                                         (0x64, lk["text"]), (0x68, lk["shadow"])):
                                struct.pack_into("<I", ram, (GP + o) & 0x1FFFFF, v)
                        prims, _cpu = mipsrun.frame(ram, [(0x800252F4, 5, 5, row, 1),
                                                          (0x800246BC, at)], pulse)
                        look = Look(ram)
                        look.pulse, look.pulse2 = pulse, pulse2
                        f = Frame()
                        display_page(f, look, e, values, row)
                        got = mipsrun.two_d(prims)
                        want = [(dd, pp) for dd, pp in f.order()]
                        runs += 1
                        ok += got == want
                        if got != want and first is None:
                            j = next((i for i, (x, y) in enumerate(zip(got, want)) if x != y),
                                     min(len(got), len(want)))
                            first = (f"values {values} row {row}: {len(got)} primitives, the "
                                     f"model {len(want)}; at {j}: game "
                                     f"{got[j] if j < len(got) else None} model "
                                     f"{want[j] if j < len(want) else None}")
    print(f"  OPTION 2's page and values as the game's own sub_800252f4 and ui_display_values "
          f"draw them over menu1: {ok} of {runs} frames primitive for primitive, half "
          f"with the panel solid", file=out)
    if first:
        print("  first difference: " + first, file=out)
    confirm = struct.unpack_from("<I", base, (GP + 0x38) & 0x1FFFFF)[0]
    cancel = struct.unpack_from("<I", base, (GP + 0x3C) & 0x1FFFFF)[0]
    rng = random.Random(0xD15)
    ok2, n = 0, 120
    first2 = None
    for i in range(n):
        values = [rng.randrange(3), rng.randrange(3), rng.randrange(2), rng.randrange(2),
                  rng.randrange(2)]
        presses = [rng.choice((UP, DOWN, LEFT, RIGHT, confirm, confirm, 0x10))
                   for _ in range(rng.randrange(0, 20))]
        if rng.randrange(4):
            presses.append(cancel)
        import mipsrun
        mipsrun.HEARD.clear()
        g = game_display(base, values, presses)
        g = g + (list(mipsrun.HEARD),)
        HEARD.clear()
        st = {"values": list(values), "row": 0}
        used, left = 0, False
        for p in presses:
            used += 1
            if display_press(st, p, confirm, cancel):
                left = True
                break
        m = (left, used, st["values"], None if left else st["row"], list(HEARD))
        ok2 += g == m
        if g != m and first2 is None:
            first2 = f"run {i}: game {g} model {m}"
    print(f"  OPTION 2 run whole by the game's own code, the pad scripted: {ok2} of {n} runs "
          f"end alike, read as many words and leave the five values (and, still up, the "
          f"row) alike, the sounds among them", file=out)
    if first2:
        print("  first difference: " + first2, file=out)
    ok3 = n3 = 0
    first3 = None
    for semi in (0, 1):
        for bright in (0x00, 0x40, 0x7F, 0x80, 0x81, 0x82, 0x83, 0xA0, 0xC0, 0xFF):
            cpu = mipsrun.menu_cpu(base)
            cpu.ram[0x1B25E4], cpu.ram[0x1B25E1] = semi, bright
            cpu.call(0x8001F274)
            g = [cpu.rd(GP + o, 4) for o in (0x58, 0x5C, 0x60, 0x64, 0x68)]
            lk = panel_look(semi, bright)
            m = [lk["box"], lk["text"], lk["text"], lk["text"], lk["shadow"]]
            n3 += 1
            ok3 += g == m
            if g != m and first3 is None:
                first3 = f"panel {semi} brightness {bright:#x}: game {g} model {m}"
    print(f"  panel_colours, the game's own, for both panels and {n3 // 2} "
          f"brightnesses: {ok3} of {n3} alike", file=out)
    if first3:
        print("  first difference: " + first3, file=out)
    return ok == runs and ok2 == n and ok3 == n3


# --- system: OPTION 1, the sound and the brightness ---------------------------

SOUND_BYTES = (0x801B25DB, 0x801B25DC, 0x801B25E1)


def sound_values(ram_bytes):
    """menu_sound's three sliders from the bytes it starts from: the sound
    effects' 0x801b25db as it is, the music's 0x801b25dc one more unless 0,
    the brightness 0x801b25e1 plus 0xc0 (0x40..0xc0 as 0..0x80)."""
    sfx, music, bright = ram_bytes
    return [sfx, 0 if music == 0 else (music + 1) & 0xFF, (bright + 0xC0) & 0xFF]


def sound_bytes(values):
    """menu_sound's end: the three bytes it stores back."""
    return [values[0] & 0xFF, 0 if values[1] == 0 else (values[1] - 1) & 0xFF,
            (values[2] + 0x40) & 0xFF]


def sound_sliders(f, look, e, values):
    """sub_80024a78: a slider for each of the three -- the track (record 7)
    at (0xa5, 0x34) at depth 0x32, the knob (record 6, its u 16 on with the
    panel clear) at x 0xac + 96 * v / 128, y 0x3c, at depth 0x31 -- 26
    apart, both in the boxes' grey."""
    tr = record(e, RECORDS + 12 * 7)
    kn = record(e, RECORDS + 12 * 6)
    f.tpage(0x32, tr[0])
    for i in range(3):
        f.add(0x32, sprite(0xA5, 0x34 + 0x1A * i, tr[4], tr[5], tr[2], tr[3], tr[1],
                           rgb(look.box)))
        f.add(0x31, sprite(0xAC + ((96 * values[i]) >> 7), 0x3C + 0x1A * i, kn[4], kn[5],
                           kn[2] + (look.semi << 4), kn[3], kn[1], rgb(look.box)))


def sound_page(f, look, e, values, row):
    """OPTION 1's frame: sub_800252f4(4, 3, row, 1) and the sliders."""
    menu_page(f, look, e, 4, 3, row, legend_mode=1)
    sound_sliders(f, look, e, values)


def sound_press(st, press, cancel):
    """One pad word on OPTION 1 (0x8001ec84): UP and DOWN round the three
    rows; RIGHT moves the row's slider 3 on, to 0x80 at most; LEFT 3 back, to
    0; the cancel leaves. True when it leaves. `st` may hold "music_on"
    (gp + 0x170) and keeps "sfx", what 0x801b25db is while the screen is up
    (the effects' slider, once it has moved)."""
    v, r = st["values"], st["row"]
    left = False
    if press & UP:
        hear(0xC)
        st["row"] = 2 if r == 0 else r - 1
    elif press & DOWN:
        hear(0xC)
        st["row"] = 0 if r == 2 else r + 1
    elif press & RIGHT:
        v[r] = min((v[r] + 3) & 0xFF, 0x80)
    elif press & LEFT:
        v[r] = v[r] - 3 if v[r] >= 3 else 0
    elif press & cancel:
        hear(0xE)
        left = True
    if press & (RIGHT | LEFT):
        # 0x8001ee30: whatever arm ran, by the row the cursor is on now --
        # the effects' slider sounds 0xc at its new volume, which stays in
        # 0x801b25db; the music's sounds it at the music's while no music
        # plays (gp + 0x170), else sets the music's volume; the brightness
        # makes the menu's noise
        r = st["row"]
        if r == 0:
            st["sfx"] = v[0]
            hear(("play", 0xC, 0x80, 0x80, 0, v[0]))
        elif r == 1 and not st.get("music_on"):
            hear(("play", 0xC, 0x80, 0x80, 0, v[1]))
        elif r == 1:
            m = 0 if v[1] == 0 else min(v[1] - 1, 0x7F)
            hear(("music", m, m))
        else:
            hear(0xC)
    return left


def game_sound(base, bytes_, presses):
    """0x8001ec84 run whole over `base` with the three bytes laid in, the pad
    scripted, the drawing and the sound stood in for: (returned, words read,
    the three values as sound_values has them, the row)."""
    import mipsrun
    cpu = mipsrun.menu_cpu(base)
    for a, v in zip(SOUND_BYTES, bytes_):
        cpu.ram[a & 0x1FFFFF] = v
    script = list(presses)
    read = [0]
    held = []

    def latch(c):
        if not script:
            held.append([c.rd(c.r[29] + 0x10 + k, 1) for k in range(3)])
            held.append(c.r[17])
            raise _Out
        read[0] += 1
        return script.pop(0)

    cpu.hooks[0x800279A4] = latch
    for at in (0x80027A40, 0x800279D8, 0x80026FE4, 0x800270F8, 0x800252F4, 0x80024A78):
        cpu.hooks[at] = lambda c: 0
    cpu.hooks[mipsrun.SOUND_PLAY] = lambda c: mipsrun.HEARD.append(
        ("play", c.r[4], c.r[5], c.r[6], c.r[7], c.ram[0x1B25DB]))
    cpu.hooks[0x800677E8] = lambda c: mipsrun.HEARD.append(
        ("music", mipsrun.s32(c.r[5]), mipsrun.s32(c.r[6])))
    try:
        cpu.call(0x8001EC84)
    except _Out:
        return False, read[0], held[0], held[1], None
    text = [cpu.rd(GP + o, 4) for o in (0x5C, 0x60, 0x64)]
    return True, read[0], [cpu.ram[a & 0x1FFFFF] for a in SOUND_BYTES], None, text


def sound_check(out=sys.stdout):
    """OPTION 1 against the game's own code over menu1: the page and its
    sliders drawn for values across the range, a row each, half with the
    panel solid; and the screen run whole on random runs of pad words --
    the three bytes it stores and the text colours it sets."""
    import random
    import mipsrun
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run the options over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    rng = random.Random(0x50D)
    at = 0x801F0000
    ok = n = 0
    first = None
    for k in range(48):
        values = [rng.choice((0, 1, 3, 0x40, 0x7F, 0x80, rng.randrange(0x81))) for _ in range(3)]
        row, pulse = k % 3, rng.randrange(0x60)
        ram = bytearray(base)
        ram[at & 0x1FFFFF:(at & 0x1FFFFF) + 3] = bytes(values)
        if k % 2:
            lk = panel_look(0, ram[0x1B25E1])
            ram[0x1B25E4] = 0
            for o, v in ((0x58, lk["box"]), (0x5C, lk["text"]), (0x60, lk["text"]),
                         (0x64, lk["text"]), (0x68, lk["shadow"])):
                struct.pack_into("<I", ram, (GP + o) & 0x1FFFFF, v)
        prims, _cpu = mipsrun.frame(ram, [(0x800252F4, 4, 3, row, 1), (0x80024A78, at)], pulse)
        look = Look(ram)
        look.pulse = pulse
        f = Frame()
        sound_page(f, look, e, values, row)
        got = mipsrun.two_d(prims)
        want = [(d, p) for d, p in f.order()]
        n += 1
        ok += got == want
        if got != want and first is None:
            j = next((i for i, (x, y) in enumerate(zip(got, want)) if x != y), min(len(got), len(want)))
            first = (f"values {values} row {row}: {len(got)} primitives, the model {len(want)}; "
                     f"at {j}: game {got[j] if j < len(got) else None} model "
                     f"{want[j] if j < len(want) else None}")
    print(f"  OPTION 1's page and sliders as the game's own sub_800252f4 and sub_80024a78 "
          f"draw them over menu1: {ok} of {n} frames primitive for primitive", file=out)
    if first:
        print("  first difference: " + first, file=out)
    cancel = struct.unpack_from("<I", base, (GP + 0x3C) & 0x1FFFFF)[0]
    ok2, n2 = 0, 160
    first2 = None
    for i in range(n2):
        bytes_ = [rng.randrange(0x81), rng.choice((0, rng.randrange(0x80))),
                  rng.randrange(0x40, 0xC1)]
        presses = [rng.choice((UP, DOWN, LEFT, RIGHT, RIGHT, 0x40)) for _ in range(rng.randrange(0, 40))]
        if rng.randrange(4):
            presses.append(cancel)
        semi = rng.randrange(2)
        b2 = bytearray(base)
        b2[0x1B25E4] = semi
        music_on = rng.randrange(2)
        b2[(GP + 0x170) & 0x1FFFFF] = music_on
        mipsrun.HEARD.clear()
        g = game_sound(b2, bytes_, presses)
        g = g + (list(mipsrun.HEARD),)
        HEARD.clear()
        st = {"values": sound_values(bytes_), "row": 0, "music_on": music_on}
        used, left = 0, False
        for p in presses:
            used += 1
            if sound_press(st, p, cancel):
                left = True
                break
        if left:
            stored = sound_bytes(st["values"])
            if semi:
                t = panel_look(1, stored[2])["text"]
                text = [t, t, t]
            else:
                text = [struct.unpack_from("<I", base, (GP + o) & 0x1FFFFF)[0] for o in (0x5C, 0x60, 0x64)]
            m = (True, used, stored, None, text)
        else:
            m = (False, used, st["values"], st["row"], None)
        m = m + (list(HEARD),)
        ok2 += g == m
        if g != m and first2 is None:
            first2 = f"run {i}: game {g} model {m}"
    print(f"  OPTION 1 run whole by the game's own code, the pad scripted: {ok2} of {n2} runs "
          f"end alike, read as many words and leave the three bytes, the text colours (and, "
          f"still up, the row) alike, the sounds and what the sliders play among them",
          file=out)
    if first2:
        print("  first difference: " + first2, file=out)
    return ok == n and ok2 == n2


# --- system: QUIT GAME ------------------------------------------------------------

QUIT_YES = (0xAB, 0xA2, [0x18, 0x04, 0x12, 0xFF])      # "yes", an immediate in its code
QUIT_NO = (0xE5, 0xA2, [0x0D, 0x0E, 0xFF])             # "no"


def quit_page(f, look, e, sel):
    """QUIT GAME's frame (0x8001f8b4): the system page with its last line
    lit, sub_800252f4(3, 5, 4, 0), and the two answers, sub_80025b24 -- "yes"
    at (0xab, 0xa2), "no" at (0xe5, 0xa2), the chosen one lit."""
    menu_page(f, look, e, 3, 5, 4, 0)
    options(f, look, e, QUIT_YES, QUIT_NO, sel)


def quit_press(sel, press, confirm, cancel):
    """One pad word on QUIT GAME: any of the four directions turns between
    the answers; the confirm answers 0 on "yes" -- which also sets
    0x800102f8, overlay_arg, to 1 -- and -1 on "no"; the cancel answers -1.
    (sel, the answer or None). It starts on "no", 1."""
    if press & (UP | DOWN | LEFT | RIGHT):
        hear(0xC)
        return 1 - sel, None
    if press & confirm:
        hear(0xD)
        return sel, 0 if sel == 0 else -1
    if press & cancel:
        hear(0xE)
        return sel, -1
    return sel, None


def game_quit(base, presses):
    """0x8001f8b4 run whole over `base`, the pad scripted, the drawing stood
    in for: (returned, its answer, words read, overlay_arg, the answer lit)."""
    import mipsrun
    cpu = mipsrun.menu_cpu(base)
    cpu.wr(0x800102F8, 1, 0)
    script = list(presses)
    read = [0]
    held = []

    def latch(c):
        if not script:
            held.append(c.r[18])
            raise _Out
        read[0] += 1
        return script.pop(0)

    cpu.hooks[0x800279A4] = latch
    for at in (0x80027A40, 0x800279D8, 0x80026FE4, 0x800270F8, 0x800252F4, 0x80025B24):
        cpu.hooks[at] = lambda c: 0
    try:
        v = cpu.call(0x8001F8B4)
    except _Out:
        return False, None, read[0], cpu.rd(0x800102F8, 1), held[0]
    return True, mipsrun.s32(v), read[0], cpu.rd(0x800102F8, 1), None


def quit_check(out=sys.stdout):
    """QUIT GAME against the game's own code over menu1: its frame for both
    answers lit at a few pulses, and the question run whole on scripted pad
    words -- its answer, the words read and overlay_arg."""
    import random
    import mipsrun
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run QUIT GAME over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    ok = n = 0
    first = None
    at = 0x801F0000
    for sel in (0, 1):
        for pulse in (0x03, 0x2F, 0x30, 0x5E):
            ram = bytearray(base)
            for k, (x, y, g) in enumerate((QUIT_YES, QUIT_NO)):
                o = (at & 0x1FFFFF) + 0x40 * k
                struct.pack_into("<hh", ram, o, x, y)
                ram[o + 4:o + 4 + len(g)] = bytes(g)
            prims, _cpu = mipsrun.frame(ram, [(0x800252F4, 3, 5, 4, 0),
                                              (0x80025B24, at, at + 0x40, sel)], pulse)
            look = Look(ram)
            look.pulse = pulse
            f = Frame()
            quit_page(f, look, e, sel)
            got = mipsrun.two_d(prims)
            want = [(d, p) for d, p in f.order()]
            n += 1
            ok += got == want
            if got != want and first is None:
                j = next((i for i, (a, b) in enumerate(zip(got, want)) if a != b), min(len(got), len(want)))
                first = f"sel {sel}: at {j}: game {got[j] if j < len(got) else None} model {want[j] if j < len(want) else None}"
    print(f"  QUIT GAME's frame as the game's own sub_800252f4 and sub_80025b24 draw it over "
          f"menu1: {ok} of {n} frames primitive for primitive", file=out)
    if first:
        print("  first difference: " + first, file=out)
    confirm = struct.unpack_from("<I", base, (GP + 0x38) & 0x1FFFFF)[0]
    cancel = struct.unpack_from("<I", base, (GP + 0x3C) & 0x1FFFFF)[0]
    rng = random.Random(0x0917)
    ok2, n2 = 0, 100
    first2 = None
    for i in range(n2):
        presses = [rng.choice((UP, DOWN, LEFT, RIGHT, 0x10, 0x80)) for _ in range(rng.randrange(0, 8))]
        if rng.randrange(5):
            presses.append(rng.choice((confirm, confirm, cancel)))
        import mipsrun
        mipsrun.HEARD.clear()
        g = game_quit(base, presses)
        g = g + (list(mipsrun.HEARD),)
        HEARD.clear()
        sel, used, ans = 1, 0, None
        for p in presses:
            used += 1
            sel, ans = quit_press(sel, p, confirm, cancel)
            if ans is not None:
                break
        m = ((True, ans, used, 1 if ans == 0 else 0, None) if ans is not None
             else (False, None, used, 0, sel)) + (list(HEARD),)
        ok2 += g == m
        if g != m and first2 is None:
            first2 = f"run {i}: game {g} model {m}"
    print(f"  QUIT GAME run whole by the game's own code, the pad scripted, its sounds among "
          f"what is compared: {ok2} of {n2} runs "
          f"answer alike, read as many words and leave overlay_arg alike", file=out)
    if first2:
        print("  first difference: " + first2, file=out)
    return ok == n and ok2 == n2


# --- the message box --------------------------------------------------------------

PLEASE_WAIT = (0x78, 0x70, [0x0F, 0x0B, 0x04, 0x00, 0x12, 0x04, 0x7F, 0x16, 0x00, 0x08,
                            0x13, 0xFF])     # menu_system's, an immediate in its code


def message_box(f, look, e, title, lines, x, y, w, h, legend):
    """One frame of sub_8001eb3c (title, lines, n, x, y, w, h, legend): the
    system page's line `title` -- under 8 -- on its plate where its record
    puts it, the lines (x, y, glyphs), ui_frame(x, y, w, h), and with legend
    1 the cancel button at (0x80, 0xd6) and "return" at 0x8a. The routine
    draws it two frames running."""
    style = record(e, LABEL_STYLE)
    if title < 8:
        a = 0x8007E970 + 28 * title
        tx, ty = struct.unpack("<hh", e.bytes(a, 4))
        title_plate(f, look, record(e, RECORDS + 12 * 2), tx, ty)
        draw_label(f, look, style, tx, ty, list(e.bytes(a + 4, 24)))
    for lx, ly, g in lines:
        draw_label(f, look, style, lx, ly, g)
    frame(f, look, e, x, y, w, h)
    if legend == 1:
        button(f, look, e, 0x80, 0xD6, look.cancel)
        small_text(f, look, e, 0x8A, 0xD6, gp_string(e, 0x74))


def box_check(out=sys.stdout):
    """The message box against the game's own sub_8001eb3c over menu1: the
    "please wait" QUIT GAME ends with, and the same box with other titles,
    two lines and its legend."""
    import mipsrun
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run the box over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    at = 0x801F0000
    other = (0x50, 0x88, [0x02, 0x00, 0x11, 0x03, 0xFF])
    cases = [(7, [PLEASE_WAIT], 0x46, 0x57, 0xB2, 0x42, 0),
             (6, [PLEASE_WAIT, other], 0x46, 0x57, 0xB2, 0x42, 1),
             (8, [other], 0x30, 0x40, 0xD0, 0x60, 1),
             (5, [], 0x46, 0x57, 0xB2, 0x42, 0)]
    ok = 0
    first = None
    for title, lines, x, y, w, h, legend in cases:
        ram = bytearray(base)
        for k, (lx, ly, g) in enumerate(lines):
            o = (at & 0x1FFFFF) + 28 * k
            struct.pack_into("<hh", ram, o, lx, ly)
            ram[o + 4:o + 4 + len(g)] = bytes(g)
        # the routine draws its two frames itself: frame_end (the BIOS's
        # PutDispEnv) stood in for, the buffer its last frame_begin chose read
        import gpuframe
        cpu = mipsrun.menu_cpu(ram)
        cpu.hooks[0x800270F8] = lambda c: 0
        cpu.call(0x8001EB3C, title, at, len(lines), x, y, w, h, legend)
        prims = gpuframe.frame(cpu.ram, cpu.ram[0x1AEAE8])
        look = Look(ram)
        look.pulse = cpu.rd(GP + 0x4C, 4)
        f = Frame()
        message_box(f, look, e, title, lines, x, y, w, h, legend)
        got = mipsrun.two_d(prims)
        want = [(d, p) for d, p in f.order()]
        ok += got == want
        if got != want and first is None:
            j = next((i for i, (a, b) in enumerate(zip(got, want)) if a != b), min(len(got), len(want)))
            first = (f"title {title}: {len(got)} primitives, the model {len(want)}; at {j}: game "
                     f"{got[j] if j < len(got) else None} model {want[j] if j < len(want) else None}")
    print(f"  the message box as the game's own sub_8001eb3c draws it over menu1: {ok} of "
          f"{len(cases)} boxes primitive for primitive", file=out)
    if first:
        print("  first difference: " + first, file=out)
    return ok == len(cases)


# --- system: LOAD -------------------------------------------------------------------

LOAD_PROMPT = ([0x18, 0x04, 0x12], [0x0D, 0x0E])      # ui_prompt's kind 6: "yes", "no"


def save_numbers(head):
    """sub_80028398's two numbers out of a save's first 0x280 bytes: the
    six full-width digits of its title at +0x2c (100000s down) and the two
    at +0x3e, each Shift-JIS 0x82 0x4f..0x58 adding its digit, a full-width
    space (0x81 0x40) adding nothing -- the title's EXP and LV."""
    out = []
    for at, n in ((0x2C, 6), (0x3E, 2)):
        v, k = 0, 10 ** (n - 1)
        for i in range(n):
            b0, b1 = head[at + 2 * i], head[at + 2 * i + 1]
            if not (b0 == 0x81 and b1 == 0x40):
                v += ((b1 if b1 < 0x80 else b1 - 0x100) - 0x4F) * k
            k //= 10
        out.append(v)
    return out


def load_list(e, saves):
    """menu_sound's neighbour LOAD (0x8001e710): ui_menu_label(3, 0)'s list,
    five rows from y 0x73, one for each save sub_8001ea34 finds in the
    card's directory order -- "data" and the slot's digit, its EXP behind the
    seven-digit column and its LV behind the three-digit one, ui_panel mode
    8. `saves` is [(slot, the file's first 0x280 bytes)]."""
    names, levels, exps, slots = [], [], [], []
    for slot, head in saves:
        exp, lv = save_numbers(head)
        names.append([0x03, 0x00, 0x13, 0x00, (slot + 0x20) & 0xFF, 0xFF] + [0] * 18)
        levels.append(lv & 0xFF)
        exps.append(exp)
        slots.append(slot)
    lab = e.bytes(0x8007E67C + 252 * 3 + 4, 16)
    out = {"tx": 0x1F, "ty": 0x20, "title": list(lab), "x": 0x1B, "y": 0x73, "rows": 5,
           "length": 0x18, "count": len(slots), "names": names, "counts": levels,
           "costs": exps, "ids": slots, "sel": 0, "first": 0, "sel_row": 0}
    return out


def game_save_numbers(base, name, head):
    """sub_80028398 run over `base` on a file `name` whose first 0x280 bytes
    are `head`, the BIOS's strncmp, strcat, open, read, close, memset and
    atoi stood in for: (its answer, the six-digit number, the two-digit
    one, the slot)."""
    import mipsrun
    cpu = mipsrun.menu_cpu(base)

    def cstr(c, a):
        s = bytearray()
        while c.rd(a + len(s), 1):
            s.append(c.rd(a + len(s), 1))
        return bytes(s)

    def put(c, a, b):
        for i, x in enumerate(b):
            c.wr(a + i, 1, x)

    def strncmp(c):
        a, b = cstr(c, c.r[4])[:c.r[6]], cstr(c, c.r[5])[:c.r[6]]
        return 0 if a == b else 1

    def strcat(c):
        put(c, c.r[4] + len(cstr(c, c.r[4])), cstr(c, c.r[5]) + b"\0")
        return c.r[4]

    def read(c):
        put(c, c.r[5], head[:c.r[6]])
        return c.r[6]

    def memset(c):
        put(c, c.r[4], bytes([c.r[5] & 0xFF]) * c.r[6])
        return c.r[4]

    def atoi(c):
        s = cstr(c, c.r[4])
        return int(s) if s.isdigit() else 0

    for at, fn in ((0x800796B0, strncmp), (0x80079660, strcat), (0x800795E0, lambda c: 3),
                   (0x80079590, read), (0x80079320, lambda c: 0), (0x80079650, memset),
                   (0x800796D0, atoi)):
        cpu.hooks[at] = fn
    at = 0x801F0000
    put(cpu, at, name + b"\0")
    v = cpu.call(0x80028398, at, at + 0x40, at + 0x44, at + 0x48)
    return (mipsrun.s32(v), cpu.rd(at + 0x40, 4), cpu.rd(at + 0x44, 4), cpu.rd(at + 0x48, 4))


def load_check(out=sys.stdout):
    """LOAD against the game's own code over menu1: sub_80028398 on the
    emulator's card's saves and on titles made up -- digits and full-width
    spaces in both numbers -- and ui_panel mode 8 drawing the list."""
    import random
    import mipsrun
    import memcard
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run LOAD over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    heads = [(slot, bytes(data[:0x280])) for _p, slot, data in memcard.saves()]
    rng = random.Random(0x10AD)
    for i in range(30):
        h = bytearray(heads[i % len(heads)][1]) if heads else bytearray(0x280)
        for at, n in ((0x2C, 6), (0x3E, 2)):
            for k in range(n):
                if rng.randrange(4) == 0:
                    h[at + 2 * k:at + 2 * k + 2] = b"\x81\x40"
                else:
                    h[at + 2 * k:at + 2 * k + 2] = bytes([0x82, 0x4F + rng.randrange(10)])
        heads.append((rng.randrange(1, 10), bytes(h)))
    ok = 0
    first = None
    for slot, head in heads:
        name = b"BASLUS-00255" + bytes([0x30 + slot])
        g = game_save_numbers(base, name, head)
        m = (0,) + tuple(save_numbers(head)) + (slot,)
        ok += g == m
        if g != m and first is None:
            first = f"slot {slot}: game {g} model {m}"
    g = game_save_numbers(base, b"BASLUS-00256" + b"1", heads[0][1] if heads else bytes(0x280))
    other = g[0] == 1
    print(f"  save_title_numbers, the game's own, on {len(heads) - 30} saves of the emulator's cards "
          f"and 30 titles made up: {ok} of {len(heads)} read alike (another game's file "
          f"{'refused' if other else 'NOT refused'})", file=out)
    if first:
        print("  first difference: " + first, file=out)
    ok2 = n2 = 0
    first2 = None
    for k in range(40):
        saves = [(rng.randrange(1, 10), heads[rng.randrange(len(heads))][1])
                 for _ in range(rng.randrange(0, 8))]
        s = load_list(e, saves)
        if s["count"] > s["rows"] and rng.randrange(2):
            place(s, rng.randrange(s["count"]))
        mode = 8 | (0x8000 if rng.randrange(3) == 0 else 0)
        pulse = rng.randrange(0x60)
        ram = bytearray(base)
        at = _lay_list(ram, s)
        prims, _cpu = mipsrun.frame(ram, [(0x80025468, at, mode)], pulse)
        look = Look(ram)
        look.pulse = pulse
        f = Frame()
        panel(f, look, e, s, mode)
        got = mipsrun.two_d(prims)
        want = [(d, p) for d, p in f.order()]
        n2 += 1
        ok2 += got == want
        if got != want and first2 is None:
            j = next((i for i, (a, b) in enumerate(zip(got, want)) if a != b), min(len(got), len(want)))
            first2 = f"list {k}: at {j}: game {got[j] if j < len(got) else None} model {want[j] if j < len(want) else None}"
    print(f"  LOAD's list, ui_panel mode 8, as the game's own draws it over menu1: {ok2} of "
          f"{n2} frames primitive for primitive", file=out)
    if first2:
        print("  first difference: " + first2, file=out)
    return ok == len(heads) and other and ok2 == n2


# --- the shops: shop_buy and shop_sell ------------------------------------------

SHOP_STOCK = 0x80080718     # 150 bytes a shop: what it has of each thing
SHOP_PRICE = 0x80080A9C     # 300 a shop: u16, what each costs
SHOP_PAYS = 0x800811A4      # 300 a shop: u16, what it pays for each
SHOP_START = 0x8009C298     # five bytes: the row each shop's list opens at
SHOP_SELL_CURSOR = GP + 0x89


def shop_prices(e, n):
    """Shop n's two price tables, 150 u16 each, as the disc has them."""
    buy = list(struct.unpack("<150H", e.bytes(SHOP_PRICE + 300 * n, 300)))
    pays = list(struct.unpack("<150H", e.bytes(SHOP_PAYS + 300 * n, 300)))
    return buy, pays


def shop_buy_list(e, n, stock, inv, gold):
    """shop_buy's list (0x80021298): item_list over shop n's stock 0..0x95,
    and sub_800216a4 beside it -- each row's count what the player carries,
    its price off the shop's table -- under ui_menu_label(6, 0), "BUY"; three
    rows from y 0x93, opening at the row the shop's byte at 0x8009c298 says."""
    names, _c, ids = item_list(e, stock, 0, 0x95)
    buy, _pays = shop_prices(e, n)
    lab = e.bytes(0x8007E67C + 252 * 6 + 4, 16)
    out = {"tx": 0x1F, "ty": 0x20, "title": list(lab), "x": 0x1B, "y": 0x93, "rows": 3,
           "length": 0x18, "count": len(ids), "names": names,
           "counts": [inv[i] for i in ids], "costs": [buy[i] for i in ids], "ids": ids,
           "qty": 1, "gold": gold, "mode": 0, "prompt": 0, "shop": n, "buy": True}
    place(out, e.bytes(SHOP_START + n, 1)[0])
    return out


def shop_sell_list(e, n, inv, st, gold, cursor):
    """shop_sell's list (0x80021724): item_list_unheld over the things
    carried, 0..0x95, each at shop n's paying price (sub_80021a4c), under
    ui_menu_label(6, 1), "SELL"; the selection where gp+0x89 left it."""
    names, counts, ids = store_rows(e, inv, st)
    _buy, pays = shop_prices(e, n)
    lab = e.bytes(0x8007E67C + 252 * 6 + 28 + 4, 16)
    out = {"tx": 0x1F, "ty": 0x20, "title": list(lab), "x": 0x1B, "y": 0x93, "rows": 3,
           "length": 0x18, "count": len(ids), "names": names, "counts": counts,
           "costs": [pays[i] for i in ids], "ids": ids, "qty": 1, "gold": gold,
           "mode": 0, "prompt": 0, "shop": n, "buy": False}
    place(out, cursor)
    return out


def shop_mode(s):
    """ui_panel's mode for a shop's list: 0xd buying from shop 0 (no
    quantity), 0xa buying from the others, 0xb selling."""
    return (0xD if s["shop"] == 0 else 0xA) if s["buy"] else 0xB


def shop_press(s, press, inv, stock0, confirm, cancel):
    """One pad word on a shop's list. Buying: ui_menu_chrome with kind 1
    (shop 0 kind 0, no quantity); the confirm refused -- sound 0xe, back to
    the list -- when the gold is short of the price (times the quantity) or
    what is carried would reach 100; ui_prompt(s, 3) "yes"/"no"; yes takes
    the gold, adds the quantity (shop 0 always one) and, at shop 0, takes
    one off its stock unless the thing is 0x6b. Selling: kind 2, refused
    when the row's count is under the quantity, ui_prompt(s, 4); yes adds
    the gold, takes the quantity, and puts it into shop 0's stock, held to
    99. `inv`, `stock0` change in place, s["gold"] with them. None while up,
    -1 when it goes, or the id bought or sold."""
    n = s["shop"]
    if s["mode"] == 1:
        s["prompt"], ans = prompt_press(s["prompt"], press, confirm, cancel)
        if ans is None:
            return None
        if ans != 0:
            s["mode"] = 0
            return None
        k = s["sel"]
        i = s["ids"][k]
        if s["buy"]:
            if n == 0:
                s["qty"] = 1
            s["gold"] -= s["costs"][k] * s["qty"]
            inv[i] = (inv[i] + s["qty"]) & 0xFF
            if n == 0 and i != 0x6B:
                stock0[i] = (stock0[i] - 1) & 0xFF
        else:
            s["gold"] += s["costs"][k] * s["qty"]
            inv[i] = (inv[i] - s["qty"]) & 0xFF
            v = (stock0[i] + s["qty"]) & 0xFF
            stock0[i] = v if v < 0x64 else 0x63
        return i
    kind = (1 if n > 0 else 0) if s["buy"] else 2
    mode, result = chrome(s, press, kind, confirm, cancel, picks=True)
    if result == -1:
        return -1
    if mode == 1:
        k = s["sel"]
        i = s["ids"][k]
        if s["buy"]:
            q = 1 if n == 0 else s["qty"]
            bad = s["gold"] < s["costs"][k] * q or inv[i] + q >= 0x64
        else:
            bad = s["counts"][k] < s["qty"]
        if not bad:
            hear(0xD)
            s["mode"], s["prompt"] = 1, 0
        else:
            hear(0xE)
    return None


SHOP_ROUTINES = {True: 0x80021298, False: 0x80021724}


def game_shop(base, buy, n, inv, gold, stocks, st, cursor, presses):
    """shop_buy(n) or shop_sell(n) run whole over `base`, with the
    inventory, the gold, the five shops' stock, the worn things and the sell
    cursor laid in, the pad scripted, the drawing, the models and the guide
    stood in for: (returned, words read, inventory_a, gold, the stock, the
    sell cursor)."""
    import mipsrun
    cpu = mipsrun.menu_cpu(base)
    a = INVENTORY_A & 0x1FFFFF
    cpu.ram[a:a + 150] = bytes(inv)
    cpu.wr(0x801B2534, 4, gold)
    o = SHOP_STOCK & 0x1FFFFF
    cpu.ram[o:o + len(stocks)] = bytes(stocks)
    cpu.ram[0x1B25AF] = st["weapon"]
    cpu.ram[0x1B25AD] = st["item_b"]
    cpu.ram[0x1B25D4:0x1B25DB] = bytes(st["worn"])
    cpu.wr(SHOP_SELL_CURSOR, 1, cursor)
    script = list(presses)
    read = [0]

    def latch(c):
        if not script:
            raise _Out
        read[0] += 1
        return script.pop(0)

    cpu.hooks[0x800279A4] = latch
    for at in (0x80027A40, 0x800279D8, 0x80026FE4, 0x800270F8, 0x80025468, 0x80025B24,
               0x80025BE8, 0x80024F88):
        cpu.hooks[at] = lambda c: 0
    try:
        cpu.call(SHOP_ROUTINES[buy], n)
        returned = True
    except _Out:
        returned = False
    return (returned, read[0], list(cpu.ram[a:a + 150]), cpu.rd(0x801B2534, 4),
            list(cpu.ram[o:o + len(stocks)]), cpu.rd(SHOP_SELL_CURSOR, 1))


def shop_check(out=sys.stdout, n=200):
    """The shops against the game's own code over menu1: the buy and sell
    lists drawn in modes 0xd, 0xa and 0xb with the gold and the quantity;
    and shop_buy and shop_sell run whole for each of the five shops on
    random inventories, gold and runs of pad words -- the gold, the
    inventory, the stock and the sell cursor after."""
    import random
    import mipsrun
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run the shops over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    stocks0 = list(e.bytes(SHOP_STOCK, 150 * 5))
    confirm = struct.unpack_from("<I", base, (GP + 0x38) & 0x1FFFFF)[0]
    cancel = struct.unpack_from("<I", base, (GP + 0x3C) & 0x1FFFFF)[0]
    rng = random.Random(0x5409)
    ok = runs = 0
    first = None
    for k in range(45):
        shop, buy = k % 5, (k // 5) % 3 != 2
        inv = [0] * 150
        for i in rng.sample(range(0x96), rng.randrange(0, 14)):
            inv[i] = rng.randrange(1, 100)
        stock = list(stocks0[150 * shop:150 * shop + 150])
        st = {"weapon": 0xFF, "worn": [0xFF] * 7, "item_b": 0xFF}
        gold = rng.choice((0, 50, 1234, 99999, rng.randrange(10 ** 7)))
        s = (shop_buy_list(e, shop, stock, inv, gold) if buy
             else shop_sell_list(e, shop, inv, st, gold, rng.randrange(8)))
        s["qty"] = rng.choice((1, 2, 9, 99))
        mode = shop_mode(s) | (0x8000 if rng.randrange(3) == 0 else 0)
        pulse = rng.randrange(0x60)
        ram = bytearray(base)
        at = _lay_list(ram, s)
        struct.pack_into("<I", ram, (GP + 0x48) & 0x1FFFFF, s["qty"])
        struct.pack_into("<I", ram, 0x1B2534, gold)
        prims, _cpu = mipsrun.frame(ram, [(0x80025468, at, mode)], pulse)
        look = Look(ram)
        look.pulse = pulse
        f = Frame()
        panel(f, look, e, s, mode)
        got = mipsrun.two_d(prims)
        want = [(d, p) for d, p in f.order()]
        runs += 1
        ok += got == want
        if got != want and first is None:
            j = next((i for i, (a, b) in enumerate(zip(got, want)) if a != b), min(len(got), len(want)))
            first = (f"shop {shop} mode {mode:#x}: {len(got)} primitives, the model {len(want)}; at {j}: "
                     f"game {got[j] if j < len(got) else None} model {want[j] if j < len(want) else None}")
    print(f"  the shops' lists, ui_panel modes 0xd, 0xa and 0xb with the gold and the "
          f"quantity, as the game's own draws them over menu1: {ok} of {runs} frames", file=out)
    if first:
        print("  first difference: " + first, file=out)
    ok2 = 0
    first2 = None
    tally = {"bought": 0, "sold": 0, "left": 0}
    for i in range(n):
        shop, buy = i % 5, (i // 5) % 2 == 0
        inv = [0] * 150
        for j in rng.sample(range(0x96), rng.randrange(0, 14)):
            inv[j] = rng.choice((1, 2, rng.randrange(1, 100), 98, 99))
        stocks = list(stocks0)
        for j in rng.sample(range(150), 20):
            stocks[j] = rng.choice((0, 1, 2, 98, 99))
        carried = [j for j in range(0x96) if inv[j]] or [0xFF]
        st = {"weapon": rng.choice(carried + [0xFF]), "worn": [rng.choice(carried + [0xFF] * 3)
                                                             for _ in range(7)],
              "item_b": rng.choice(carried + [0xFF] * 3)}
        gold = rng.choice((0, 30, 500, 5000, 99999, rng.randrange(100000)))
        cursor = rng.randrange(8)
        words = [UP, DOWN, LEFT, RIGHT, RIGHT, confirm, confirm, cancel]
        presses = [rng.choice(words) for _ in range(rng.randrange(1, 18))]
        if i % 3 == 0:
            # a quantity raised and the answer "yes": a purchase or a sale,
            # or a refusal when the gold or the count will not stand it
            presses = ([rng.choice((UP, DOWN))] * rng.randrange(3) + [RIGHT] * rng.randrange(6)
                       + [confirm, confirm])
        presses += [cancel, cancel]
        import mipsrun
        mipsrun.HEARD.clear()
        g = game_shop(base, buy, shop, inv, gold, stocks, st, cursor, presses)
        g = g + (list(mipsrun.HEARD),)
        HEARD.clear()
        ma, mstocks = list(inv), list(stocks)
        stock = mstocks[150 * shop:150 * shop + 150]
        s = (shop_buy_list(e, shop, stock, ma, gold) if buy
             else shop_sell_list(e, shop, ma, st, gold, cursor))
        stock0 = mstocks[0:150]
        used, end = 0, None
        for p in presses:
            used += 1
            end = shop_press(s, p, ma, stock0, confirm, cancel)
            if end is not None:
                break
        mstocks[0:150] = stock0
        m = (end is not None, used, ma, s["gold"] & 0xFFFFFFFF, mstocks,
             s["sel"] if not buy else cursor, list(HEARD))
        ok2 += g == m
        tally["left" if end in (None, -1) else ("bought" if buy else "sold")] += 1
        if g != m and first2 is None:
            j = next(j for j in range(7) if g[j] != m[j])
            first2 = (f"run {i} (shop {shop}, {'buy' if buy else 'sell'}), "
                      f"{('returned', 'words', 'inventory', 'gold', 'stock', 'cursor', 'sounds')[j]}: "
                      f"game {g[j] if j not in (2, 4) else [x for x in range(len(g[j])) if g[j][x] != m[j][x]][:6]} "
                      f"model {m[j] if j not in (2, 4) else ''}")
    # two paths the random runs seldom reach: buying 0x6b at shop 0, whose
    # stock it does not run down, and selling into a stock of shop 0's
    # already near 99, which holds at 99
    targeted = 0
    for buy, item, stock_v, qty in ((True, 0x6B, 5, 1), (True, 0x68, 3, 1),
                                    (False, 0x68, 98, 2), (False, 0x68, 97, 5),
                                    (False, 0x6B, 99, 3)):
        inv = [0] * 150
        inv[item] = 9
        inv[0x69] = 4
        stocks = list(stocks0)
        stocks[item] = stock_v
        st = {"weapon": 0xFF, "worn": [0xFF] * 7, "item_b": 0xFF}
        gold = 99999
        probe = (shop_buy_list(e, 0, stocks[0:150], inv, gold) if buy
                 else shop_sell_list(e, 0, inv, st, gold, 0))
        row = probe["ids"].index(item)
        presses = [DOWN] * row + [RIGHT] * (qty - 1) + [confirm, confirm, cancel, cancel]
        g = game_shop(base, buy, 0, inv, gold, stocks, st, 0, presses)
        ma, mstocks = list(inv), list(stocks)
        s = (shop_buy_list(e, 0, mstocks[0:150], ma, gold) if buy
             else shop_sell_list(e, 0, ma, st, gold, 0))
        stock0 = mstocks[0:150]
        used, end = 0, None
        for p in presses:
            used += 1
            end = shop_press(s, p, ma, stock0, confirm, cancel)
            if end is not None:
                break
        mstocks[0:150] = stock0
        m = (end is not None, used, ma, s["gold"] & 0xFFFFFFFF, mstocks, s["sel"] if not buy else 0)
        targeted += g == m
        if g != m and first2 is None:
            first2 = f"targeted {'buy' if buy else 'sell'} {item:#x}: game {g[4][item]} model {m[4][item]}"
    print(f"  ... and five runs aimed at shop 0's stock -- buying 0x6b, selling into 97..99: "
          f"{targeted} of 5", file=out)
    print(f"  shop_buy and shop_sell, the game's own run whole over menu1 for the five "
          f"shops: {ok2} of {n} runs alike -- gold, inventory, stock, the sell "
          f"cursor and the sounds ({tally['bought']} bought, {tally['sold']} sold, {tally['left']} left)",
          file=out)
    if first2:
        print("  first difference: " + first2, file=out)
    return ok == runs and ok2 == n and targeted == 5


# --- the inn and the night ----------------------------------------------------------

INN_PRICE = 0x96                 # 150 gold, inn 0's; inn 1 is free


def page_press(sel, last, press, confirm, cancel):
    """sub_800221e8 (sel, last, &line, &asked, &result): one pad word on a
    page of lines -- UP and DOWN round 0..last, the confirm choosing the
    line, the cancel leaving. (sel, the line chosen or -1, -1 on the cancel
    or None)."""
    if press & UP:
        hear(0xC)
        return (last if sel == 0 else sel - 1), -1, None
    if press & DOWN:
        hear(0xC)
        return (0 if sel == last else sel + 1), -1, None
    if press & confirm:
        hear(0xD)
        return sel, sel, None
    if press & cancel:
        hear(0xE)
        return sel, -1, -1
    return sel, -1, None


def inn_page(f, look, e, n, sel, gold):
    """The inn's frame (0x8002200c): page 7, "stay" and "do not stay", the
    chosen one lit -- sub_800252f4(7, 2, sel, 0) -- and at inn 0 the gold
    (ui_gold)."""
    menu_page(f, look, e, 7, 2, sel, 0)
    if n == 0:
        gold_readout(f, look, e, gold)


def inn_press(st, press, confirm, cancel):
    """One pad word on the inn (0x8002200c): sub_800221e8 over its two
    lines; "stay" at inn 0 takes 150 gold, or with less than that is refused
    (sound 0xe) and the choosing goes on; at another inn it is free. 0 for a
    night, -1 for "do not stay" or the cancel, None while it asks. `st`
    holds "n", "sel" and "gold"."""
    st["sel"], line, result = page_press(st["sel"], 1, press, confirm, cancel)
    if result == -1 or line == 1:
        return -1
    if line == 0:
        if st["n"] != 0:
            return 0
        if st["gold"] >= INN_PRICE:
            st["gold"] -= INN_PRICE
            return 0
        hear(0xE)
    return None


def night_heal(level, scene, hp, hp_max, mp, mp_max):
    """The level's own entry 7 (level_hooks + 0x1c), which cutscene_step's
    phase 8 calls with the scene after the dream: level 0's, for scene 0
    alone, the HP to its most and the MP 30 on, held to its most; level 1's
    the HP to its most, for any scene. (hp, mp)."""
    if level == 0 and scene & 0xFF == 0:
        mp = (mp + 0x1E) & 0xFFFF
        hp = hp_max
        if mp_max < mp:
            mp = mp_max
    elif level == 1:
        hp = hp_max
    return hp, mp


def game_inn(base, n, gold, presses):
    """0x8002200c run whole over `base` with the gold laid in, the pad
    scripted, the drawing stood in for: (returned, its answer, words read,
    the gold)."""
    import mipsrun
    cpu = mipsrun.menu_cpu(base)
    cpu.wr(0x801B2534, 4, gold)
    script = list(presses)
    read = [0]

    def latch(c):
        if not script:
            raise _Out
        read[0] += 1
        return script.pop(0)

    cpu.hooks[0x800279A4] = latch
    for at in (0x80027A40, 0x800279D8, 0x80026FE4, 0x800270F8, 0x800252F4, 0x80025E80,
               0x80027198, 0x80027310):
        cpu.hooks[at] = lambda c: 0
    try:
        v = cpu.call(0x8002200C, n)
    except _Out:
        return False, None, read[0], cpu.rd(0x801B2534, 4)
    return True, mipsrun.s32(v), read[0], cpu.rd(0x801B2534, 4)


def inn_check(out=sys.stdout):
    """The inn against the game's own code over menu1: its page for both
    inns and both lines; the inn run whole on scripted words with gold
    short and enough; and the two levels' own healing hooks, level 0's out
    of the snapshot's overlay and level 1's laid in from the disc."""
    import random
    import mipsrun
    import overlay
    from tarc import TArc
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run the inn over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    ok = n = 0
    first = None
    for inn in (0, 1):
        for sel in (0, 1):
            ram = bytearray(base)
            gold = 1234 + 1111 * sel
            struct.pack_into("<I", ram, 0x1B2534, gold)
            calls = [(0x800252F4, 7, 2, sel, 0)] + ([(0x80025E80,)] if inn == 0 else [])
            prims, _cpu = mipsrun.frame(ram, calls, 0x21)
            look = Look(ram)
            look.pulse = 0x21
            f = Frame()
            inn_page(f, look, e, inn, sel, gold)
            got = mipsrun.two_d(prims)
            want = [(d, p) for d, p in f.order()]
            n += 1
            ok += got == want
            if got != want and first is None:
                first = f"inn {inn} sel {sel}: {len(got)} primitives, the model {len(want)}"
    print(f"  the inn's page as the game's own sub_800252f4 and ui_gold draw it: {ok} of {n} frames",
          file=out)
    if first:
        print("  first difference: " + first, file=out)
    confirm = struct.unpack_from("<I", base, (GP + 0x38) & 0x1FFFFF)[0]
    cancel = struct.unpack_from("<I", base, (GP + 0x3C) & 0x1FFFFF)[0]
    rng = random.Random(0x1A4)
    ok2, n2 = 0, 100
    first2 = None
    for i in range(n2):
        inn = i % 2
        gold = rng.choice((0, 149, 150, 151, 9999))
        presses = [rng.choice((UP, DOWN, confirm, confirm, 0x10)) for _ in range(rng.randrange(1, 8))]
        if rng.randrange(3):
            presses.append(rng.choice((cancel, confirm)))
        import mipsrun
        mipsrun.HEARD.clear()
        g = game_inn(base, inn, gold, presses)
        g = g + (list(mipsrun.HEARD),)
        HEARD.clear()
        hear(0xC)                       # 0x8002209c: the page drawn, its noise
        st = {"n": inn, "sel": 0, "gold": gold}
        used, ans = 0, None
        for p in presses:
            used += 1
            ans = inn_press(st, p, confirm, cancel)
            if ans is not None:
                break
        m = (ans is not None, ans, used, st["gold"], list(HEARD))
        ok2 += g == m
        if g != m and first2 is None:
            first2 = f"run {i} (inn {inn}, gold {gold}): game {g} model {m}"
    print(f"  the inn run whole by the game's own code, the pad scripted: {ok2} of {n2} runs "
          f"answer alike, read as many words and leave the gold alike, the sounds among "
          f"them", file=out)
    if first2:
        print("  first difference: " + first2, file=out)
    ok3 = n3 = 0
    first3 = None
    for level in (0, 1):
        raw = TArc(overlay.FDAT).raw(level * 3 + 2)
        _h, ptrs = overlay.hooks(level)
        for k in range(12):
            scene = (0, 1, 2, 0)[k % 4]
            hp_max = rng.randrange(50, 999)
            mp_max = rng.randrange(30, 999)
            hp, mp = rng.randrange(0, hp_max + 1), rng.choice((0, mp_max - 29, mp_max - 30,
                                                                rng.randrange(mp_max + 1)))
            cpu = mipsrun.menu_cpu(base)
            o = overlay.BASE & 0x1FFFFF
            cpu.ram[o:o + len(raw)] = raw
            for a, v in ((0x801B24FC, hp), (0x801B24FA, hp_max), (0x801B2500, mp),
                         (0x801B24FE, mp_max)):
                cpu.wr(a, 2, v)
            cpu.call(ptrs[7], scene)
            g = (cpu.rd(0x801B24FC, 2), cpu.rd(0x801B2500, 2))
            m = night_heal(level, scene, hp, hp_max, mp, mp_max)
            n3 += 1
            ok3 += g == m
            if g != m and first3 is None:
                first3 = f"level {level} scene {scene}: game {g} model {m}"
    print(f"  the levels' own night hooks (entry 7, level_hooks + 0x1c), levels 0 and 1 run "
          f"from their overlays: {ok3} of {n3} alike", file=out)
    if first3:
        print("  first difference: " + first3, file=out)
    return ok == n and ok2 == n2 and ok3 == n3


# --- the guide: TRIANGLE's description -----------------------------------------

GUIDE_REQUIRE = 0x80081780      # 150 bytes: the wise fruits' count a thing's full description wants


def guide_entry(kind, ident, wis, require):
    """The ITEM.T entry sub_80024f88 (list, kind, id) loads: kind 0, a
    thing's description, 0x186 + id -- or 0x21c + id while the wise fruits'
    count (0x801b2530) is under the thing's byte at 0x80081780; kind 1 a
    spell's, 0x2b2 + id; kind 2 a thing's, 0x186 + id, whatever the count;
    any other kind 0x186 + id, and it sets the thing's byte to 4."""
    if kind == 0:
        return ident + (0x21C if wis < require[ident] else 0x186)
    if kind == 1:
        return ident + 0x2B2
    return ident + 0x186


def guide_frame(f, look, e, s):
    """One frame of the guide: the list's title on its plate (when the list
    has one), ui_frame(0x1b, 0x70, 0x10a, 0x5f), the description -- the top
    0xfe x 0x50 of the page it loaded at VRAM (960, 256), tpage 0x1f, CLUT
    0x7806 -- drawn twice, in the text colour at (0x20, 0x76) at depth 0x1d
    and in the shadow's a pixel down and right at depth 0x1e, and the cancel
    button with "return". The chosen thing's turning model (kinds but 1) is
    filed deeper than any of it and is not here."""
    style = record(e, LABEL_STYLE)
    if s["tx"] != 0:
        title_plate(f, look, record(e, RECORDS + 12 * 2), s["tx"], s["ty"])
        draw_label(f, look, style, s["tx"], s["ty"], s["title"])
    frame(f, look, e, 0x1B, 0x70, 0x10A, 0x5F)
    f.add(0x1D, quad(0x20, 0x76, 0xFE, 0x50, 0, 0, 0xFE, 0x50, 0x1F, 0x7806, rgb(look.text), 0))
    f.add(0x1E, quad(0x21, 0x77, 0xFE, 0x50, 0, 0, 0xFE, 0x50, 0x1F, 0x7806, rgb(look.shadow), 0))
    button(f, look, e, 0x80, 0xD6, look.cancel)
    small_text(f, look, e, 0x8A, 0xD6, gp_string(e, 0x74))


def game_guide(base, s, kind, ident, wis, require):
    """sub_80024f88 run over `base` with the list laid in and the pad
    answering the cancel at once, its read off the CD, upload and wait stood
    in for: the entry it asked for, and the 2D primitives of its last frame."""
    import gpuframe
    import mipsrun
    cpu = mipsrun.menu_cpu(base)
    cpu.wr(0x801B2530, 2, wis)
    o = GUIDE_REQUIRE & 0x1FFFFF
    cpu.ram[o:o + 150] = bytes(require)
    at = _lay_list(cpu.ram, s)
    asked = []
    cancel = cpu.rd(GP + 0x3C, 4)

    def read_a(c):
        asked.append(c.r[5])
        return 0x800

    def wait(c):
        c.wr(GP + 0x1C, 4, 0)
        return 0

    cpu.hooks[0x80019CC4] = read_a                    # read_entry_a
    cpu.hooks[0x8007910C] = wait                      # VSync: the read's wait ends
    cpu.hooks[0x800194F0] = lambda c: 0x801F8000      # the buffer it reads into
    for a in (0x80027D88, 0x80043B38, 0x80019518,     # read_entry_c, the upload, free_resource
              0x80079D34, 0x80027E60, 0x80025BE8,     # ClearImage, menu_read_wait, the model
              0x800270F8, 0x80027A40, 0x800279D8):    # frame_end, the pad's waits
        cpu.hooks[a] = lambda c: 0
    cpu.hooks[0x800279A4] = lambda c: cancel          # pad_read_latch: the cancel
    cpu.call(0x80024F88, at, kind, ident)
    return asked, mipsrun.two_d(gpuframe.frame(cpu.ram, cpu.ram[0x1AEAE8]))


def guide_check(out=sys.stdout):
    """The guide against the game's own code over menu1: the entry it loads
    for each kind, a thing and a spell, with the wise fruits' count under,
    at and over the thing's figure; and its frame, primitive for primitive."""
    import random
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run the guide over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    rng = random.Random(0x9D)
    require = list(e.bytes(GUIDE_REQUIRE, 150))
    inv = [0] * 150
    inv[0x68], inv[0x69] = 3, 1
    ok = n = 0
    first = None
    for k in range(12):
        kind = (0, 1, 2, 0)[k % 4]
        ident = rng.randrange(0x1F) if kind == 1 else rng.choice((0x68, 0x69, 0x2A, rng.randrange(0x96)))
        req = list(require)
        req[ident] = rng.choice((0, 1, 2, 4))
        wis = rng.choice((0, 1, 2, 3, 4))
        names, counts, ids = item_list(e, inv)
        lab = e.bytes(0x8007E67C + 4, 16)
        s = {"tx": 0x1F if k % 3 else 0, "ty": 0x20, "title": list(lab), "x": 0x1B, "y": 0x93,
             "rows": 3, "length": 0x18, "count": len(ids), "names": names,
             "counts": counts + [0xFF], "costs": [-1] * len(ids), "ids": ids, "sel": 0,
             "first": 0, "sel_row": 0}
        asked, got = game_guide(base, s, kind, ident, wis, req)
        look = Look(base)
        f = Frame()
        guide_frame(f, look, e, s)
        want = [(d, p) for d, p in f.order()]
        same = asked == [guide_entry(kind, ident, wis, req)] and got == want
        n += 1
        ok += same
        if not same and first is None:
            j = next((i for i, (a, b) in enumerate(zip(got, want)) if a != b), min(len(got), len(want)))
            first = (f"kind {kind} id {ident:#x} wis {wis} req {req[ident]}: asked {asked}, model "
                     f"{guide_entry(kind, ident, wis, req)}; {len(got)} primitives, the model "
                     f"{len(want)}; at {j}: game {got[j] if j < len(got) else None} model "
                     f"{want[j] if j < len(want) else None}")
    print(f"  the guide as the game's own ui_guide picks its page and draws it over "
          f"menu1: {ok} of {n} alike", file=out)
    if first:
        print("  first difference: " + first, file=out)
    return ok == n


def guide_run(kind, ident, wis, require, presses, cancel):
    """sub_80024f88 (list, kind, id) on `presses`: ui_sound(0xd) as it
    opens; the entry guide_entry picks -- any kind past 2 also setting the
    thing's byte in `require` to 4 (0x8002509c; no caller asks one) -- read
    and shown; then a pad word at a time, two frames after each with the
    thing's model turning (sub_80025be8(id), kinds but 1), until the cancel,
    heard 0xe. (left, words read, the entry, the model's things)."""
    hear(0xD)
    entry = guide_entry(kind, ident, wis, require)
    if kind not in (0, 1, 2):
        require[ident] = 4
    used = 0
    for p in presses:
        used += 1
        if p & cancel:
            hear(0xE)
            return True, used, entry, [ident] if kind != 1 else []
    return False, used, entry, [ident] if kind != 1 and used else []


def game_guide_run(base, s, kind, ident, wis, require, held, presses):
    """sub_80024f88 run whole over `base`, the list, the wise fruits' count,
    the requirement table and the model's read state (gp+0x1c = `held`) laid
    in, the pad scripted, the read and the drawing stood in for: (returned,
    words read, the entries asked, the model's things, the table after,
    gp+0x1c after)."""
    import mipsrun
    cpu = mipsrun.menu_cpu(base)
    cpu.wr(0x801B2530, 2, wis)
    o = GUIDE_REQUIRE & 0x1FFFFF
    cpu.ram[o:o + 150] = bytes(require)
    cpu.wr(GP + 0x1C, 4, held)
    at = _lay_list(cpu.ram, s)
    asked, things = [], []
    script = list(presses)
    read = [0]

    def read_a(c):
        asked.append(c.r[5])
        return 0x800

    def wait(c):
        if c.rd(GP + 0x1C, 4) == 1:
            c.wr(GP + 0x1C, 4, 2)                     # the read's callback: done
        return 0

    def latch(c):
        if not script:
            raise _Out
        read[0] += 1
        return script.pop(0)

    def model(c):
        if c.r[4] & 0xFF not in things:
            things.append(c.r[4] & 0xFF)
        return 0

    cpu.hooks[0x80019CC4] = read_a
    cpu.hooks[0x8007910C] = wait
    cpu.hooks[0x800194F0] = lambda c: 0x801F8000
    cpu.hooks[0x80025BE8] = model
    for a in (0x80027D88, 0x80043B38, 0x80019518,     # read_entry_c, the upload, free_resource
              0x80079D34, 0x80027E60,                 # ClearImage, the model's read waited
              0x800270F8, 0x80027A40, 0x800279D8):    # frame_end, the pad's waits
        cpu.hooks[a] = lambda c: 0
    cpu.hooks[0x800279A4] = latch
    try:
        cpu.call(0x80024F88, at, kind, ident)
        returned = True
    except _Out:
        returned = False
    return (returned, read[0], asked, things, list(cpu.ram[o:o + 150]), cpu.rd(GP + 0x1C, 4))


def guide_runs_check(out=sys.stdout, n=150):
    """The guide run whole against the game's own over menu1: every kind
    0..4, things and spells, the wise fruits' count about the thing's
    figure, the model's read state anything, runs of words; how it ends,
    the words read, the entry, the model's things, the requirement table and
    gp+0x1c after, and the sounds, alike."""
    import random
    import mipsrun
    path = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if not os.path.exists(path):
        print("  no menu1 snapshot to run the guide over", file=out)
        return True
    e = exe()
    base = bytearray(open(path, "rb").read())
    confirm = struct.unpack_from("<I", base, (GP + 0x38) & 0x1FFFFF)[0]
    cancel = struct.unpack_from("<I", base, (GP + 0x3C) & 0x1FFFFF)[0]
    require0 = list(e.bytes(GUIDE_REQUIRE, 150))
    rng = random.Random(0x9D0E)
    inv = [0] * 150
    inv[0x68], inv[0x69] = 3, 1
    names, counts, ids = item_list(e, inv)
    lab = e.bytes(0x8007E67C + 4, 16)
    s = {"tx": 0x1F, "ty": 0x20, "title": list(lab), "x": 0x1B, "y": 0x93, "rows": 3,
         "length": 0x18, "count": len(ids), "names": names, "counts": counts + [0xFF],
         "costs": [-1] * len(ids), "ids": ids, "sel": 0, "first": 0, "sel_row": 0}
    ok = 0
    first = None
    for i in range(n):
        kind = i % 5
        ident = rng.randrange(0x1F) if kind == 1 else rng.randrange(0x96)
        req = list(require0)
        req[ident] = rng.choice((0, 1, 2, 4, req[ident]))
        wis = rng.randrange(6)
        held = rng.choice((0, 2, 3))
        c, x = (confirm, cancel) if i & 1 else (cancel, confirm)
        cbase = base
        if not i & 1:
            cbase = bytearray(base)
            struct.pack_into("<II", cbase, (GP + 0x38) & 0x1FFFFF, c, x)
        words = [UP, DOWN, LEFT, RIGHT, c, 0x10, 0x100, 0, x]
        presses = [rng.choice(words) for _ in range(rng.randrange(1, 10))]
        mipsrun.HEARD.clear()
        g = game_guide_run(cbase, s, kind, ident, wis, req, held, presses)
        g = g + (list(mipsrun.HEARD),)
        HEARD.clear()
        mreq = list(req)
        left, used, entry, things = guide_run(kind, ident, wis, mreq, presses, x)
        m = (left, used, [entry], things, mreq, held, list(HEARD))
        same = g == m
        ok += same
        if not same and first is None:
            k = next(j for j in range(7) if g[j] != m[j])
            first = (f"case {i} kind {kind} id {ident:#x}, "
                     f"{('returned', 'words read', 'entry', 'model', 'table', 'gp+0x1c', 'heard')[k]}: "
                     f"game {g[k]} model {m[k]}")
    print(f"  the guide as the game's own ui_guide runs it press by press over menu1: {ok} of "
          f"{n} runs alike, the entry, the model's thing, the table, the read's state and the "
          f"sounds among them", file=out)
    if first:
        print("  first difference: " + first, file=out)
    return ok == n


def place(s, sel):
    """sub_80027728: the index held to the list, the first row shown and the
    bar's row."""
    n = s["count"]
    sel = min(sel, n - 1) if n else 0
    s["sel"] = sel
    if n - sel < s["rows"]:
        if n < s["rows"]:
            s["first"], s["sel_row"] = 0, sel
        else:
            s["first"] = n - s["rows"]
            s["sel_row"] = sel - s["first"]
    else:
        s["first"], s["sel_row"] = sel, 0


def equip_list_screen(e, look, s, prompt=None):
    """ui_equip_page's frame, ui_panel(s, 5): the list with its counts and
    three buttons -- or, while ui_prompt(s, 5, 5) asks, the list in mode
    5 | 0x8000 under "USE" and "CANCEL"."""
    f = Frame()
    if prompt is None:
        panel(f, look, e, s, 5)
    else:
        panel(f, look, e, s, 5 | 0x8000)
        options(f, look, e, (45, 58, PROMPT_WORDS[0] + [0xFF]), (45, 84, CANCEL + [0xFF]),
                prompt)
    return f.order()


def item_list(e, inventory, first=0x5F, last=0x95):
    """0x8001aea4: (names, counts, ids) of the things first..last carried."""
    names, counts, ids = [], [], []
    for i in range(first, last + 1):
        if inventory[i]:
            names.append(list(e.bytes(NAMES + 24 * i, 24)))
            counts.append(inventory[i])
            ids.append(i)
    return names, counts, ids


def use_item_screen(e, look, inventory, selected=0):
    """The "use item" screen's 2D part (0x8001aa84): ui_menu_label(0, 0) and
    the list, sub_80027728 placing the selection."""
    names, counts, ids = item_list(e, inventory)
    lab = e.bytes(0x8007E67C + 4, 16)
    s = {"tx": 0x1F, "ty": 0x20, "title": list(lab), "x": 0x1B, "y": 0x93,
         "rows": 3, "length": 0x18, "count": len(ids), "names": names,
         "counts": counts + [0xFF], "ids": ids}
    place(s, selected)
    f = Frame()
    panel(f, look, e, s, 1)
    return f.order()


def pages_used(e):
    """The (texture page, CLUT) pairs the menus draw from."""
    out = set()
    for a in (LABEL_STYLE, NUMBER_STYLE, SMALL_STYLE):
        t, c = record(e, a)[:2]
        out.add((t, c))
    for _k, _u, clut in SKILL_ICONS:                     # ui_status_page's icons
        out.add((ICON_PAGE, clut))
    for k in range(18):
        t, c = record(e, RECORDS + 12 * k)[:2]
        if t:
            out.add((t, c))
    # the fairy's map view's own (tools/mapview.py): its box, solid and
    # blended, and the player's arrow -- literals in sub_80026e4c and
    # sub_8001babc rather than descriptors
    out.update({(0x1C, 0x7B05), (0x3C, 0x7B05), (0x1E, 0x7E45)})
    return sorted(out)


def export_guide(out_dir):
    """guide/<entry>.png: every ITEM.T page the guide can load -- the
    things' descriptions (0x186 + id), their short ones (0x21c + id) and the
    spells' (0x2b2 + id) -- as load_entry lays each in VRAM at (960, 256),
    256 x 208, of which the guide draws the top 0xfe x 0x50."""
    import readables
    import tim
    arc = readables.archive(6)
    os.makedirs(os.path.join(out_dir, "guide"), exist_ok=True)
    made = 0
    for entry in list(range(0x186, 0x186 + 150)) + list(range(0x21C, 0x21C + 150)) + \
            list(range(0x2B2, 0x2B2 + 0x1F)):
        if entry + 1 >= len(arc.off):
            continue
        png = os.path.join(out_dir, "guide", f"{entry}.png")
        if not os.path.exists(png):
            tim.write_png(png, readables.PAGE_W, readables.PAGE_H, readables.page_entry(arc, entry))
            made += 1
    return made


def export(out_dir):
    """ui.json and ui/ for godot/menu.gd: the descriptors, the label table,
    the item names, the legend's words, and every page the menus draw from
    under each CLUT, split as hud.py splits them: the texels drawn solid, and
    the ones with STP that a semi-transparent primitive blends."""
    import json
    import records
    import rtim
    import sage
    import tim
    e = exe()
    vram = rtim.level_vram(0)
    os.makedirs(os.path.join(out_dir, "ui"), exist_ok=True)
    pages = {}
    for tpage, clut in pages_used(e):
        key = f"{tpage}_{clut:04x}"
        stp = [q[3] == 128 for q in rtim.page4(vram, tpage & ~0x60, clut, semi=True)]
        plain = rtim.page4(vram, tpage & ~0x60, clut, semi=False)
        clear = (0, 0, 0, 0)
        solid = [clear if t else p for p, t in zip(plain, stp)]
        blend = [p if t else clear for p, t in zip(plain, stp)]
        tim.write_png(os.path.join(out_dir, "ui", key + "_solid.png"), 256, 256, solid)
        tim.write_png(os.path.join(out_dir, "ui", key + "_semi.png"), 256, 256, blend)
        pages[key] = {"tpage": tpage, "clut": clut, "abr": (tpage >> 5) & 3}
    recs = {hex(a): list(record(e, a)) for a in
            [LABEL_STYLE, NUMBER_STYLE, SMALL_STYLE, 0x8007E778, 0x8007E794] +
            [RECORDS + 12 * k for k in range(18)]}
    labels = []
    for page in range(10):
        rows = []
        for line in range(9):
            a = 0x8007E67C + 252 * page + 28 * line
            x, y = struct.unpack("<hh", e.bytes(a, 4))
            rows.append([x, y, list(e.bytes(a + 4, 16))])
        labels.append(rows)
    doc = {"_note": "the menus' descriptors, labels and pages; tools/ui.py",
           "records": recs, "labels": labels, "page_minus": list(
               struct.unpack("<hh", e.bytes(0x8007E660, 4))),
           "names": [list(e.bytes(NAMES + 24 * i, 24)) for i in range(150)],
           "words": {"select": gp_string(e, 0x7C), "guide": gp_string(e, 0xA4),
                     "return": gp_string(e, 0x74),
                     # the PAUSE screen's (sub_8001a634, tools/pausescreen.py)
                     "pause": gp_string(e, 0x6C)},
           # Ichrius' key's twelve places on the kingdom's map (sub_8001c030):
           # the two tables of words it copies, x then z
           "key_places": [list(struct.unpack("<ii", e.bytes(0x800110B0 + 4 * k, 4)
                                             + e.bytes(0x800110E0 + 4 * k, 4))) for k in range(12)],
           # the guide's table: the wise fruits' count each thing's full
           # description wants
           "guide_require": list(e.bytes(GUIDE_REQUIRE, 150)),
           # the five shops: their stock, their prices, what they pay, the row
           # each list opens at
           "shops": {"stock": list(e.bytes(SHOP_STOCK, 750)),
                     "price": [shop_prices(e, n)[0] for n in range(5)],
                     "pays": [shop_prices(e, n)[1] for n in range(5)],
                     "start": list(e.bytes(SHOP_START, 5))},
           # BUTTON CONFIG's words: options_screen's three tables and two headings
           "options": {"buttons": [c_string(e, BUTTON_WORDS + 8 * k, 8) for k in range(4)],
                       "actions": [c_string(e, ACTION_WORDS + 16 * k, 16) for k in range(9)],
                       "schemes": [c_string(e, SCHEME_NAMES + 8 * k, 8) for k in range(7)],
                       "action": c_string(e, 0x8009C2A8, 8), "move": c_string(e, 0x8009C2B0, 8)},
           "pages": pages,
           # the smith's table, smith_choose's item_list (tools/smith.py)
           "smith_stock": list(e.bytes(0x80080A06, 150)),
           # CONVERSATION's names and the words beside its buttons (tools/records.py)
           "talk_records": records.names(e),
           # sage_choose's switch: the things with a page of their own (tools/sage.py)
           "sage_pages": {str(k): v for k, v in sage.pages(e).items()},
           # the card's boxes' words, by address (CARD_TEXTS)
           "card_texts": {hex(a): list(e.bytes(a, 0x18)) for a in CARD_TEXTS},
           # ui_status_page's words: its four labels and the six conditions
           # ui_ratings_page's two headings, OFFENSE and DEFENSE
           "ratings": {"offense": list(e.bytes(0x8007F380, 10)),
                       "defense": list(e.bytes(0x8007F398, 10))},
           # the equipment screens': the ten headings, "TAKE OFF", the spells' names
           "equip": {"headings": [list(e.bytes(EQUIP_HEADINGS + 24 * i, 24))
                                  for i in range(10)],
                     "take_off": list(e.bytes(TAKE_OFF, 10)),
                     "spells": [list(e.bytes(SPELL_NAMES + 24 * i, 24)) for i in range(31)]},
           "status": {"labels": {k: list(e.bytes(a, {"experience": 20, "level": 20,
                                                       "condition": 12, "gold": 10}[k]))
                                 for k, a in STATUS_LABELS.items()},
                      "conditions": [[name or "", list(e.bytes(a, 12))]
                                     for name, a in CONDITIONS]},
           # what the snapshots hold at gp + 0x58..0x68 and + 0x40, + 0x44
           "look": {"box": 0x78, "text": 0x80, "shadow": 0x30, "confirm": 3,
                    "cancel": 1, "semi": 1, "bright": 0x80},
           "cases": export_cases(e)}
    path = os.path.join(out_dir, "ui.json")
    with open(path, "w") as fh:
        json.dump(doc, fh, separators=(",", ":"))
    return path


def export_cases(e):
    """The primitive lists of a few screens, for godot/selftest.gd to match."""
    look = Look()
    inv = [0] * 150
    inv[104], inv[105], inv[107], inv[147] = 2, 1, 1, 12
    cases = []
    for sel in (0, 1, 3):
        for pulse in (0x10, 0x39):
            look.pulse = pulse
            cases.append({"screen": "use_item", "inventory": {"104": 2, "105": 1,
                          "107": 1, "147": 12}, "sel": sel, "pulse": pulse,
                          "prims": [[d, p] for d, p in use_item_screen(e, look, inv, sel)]})
    for sel in (0, 1):
        look.pulse = 0x22
        f = Frame()
        options(f, look, e, (45, 58, PROMPT_WORDS[0] + [0xFF]), (45, 84, CANCEL + [0xFF]), sel)
        cases.append({"screen": "prompt", "sel": sel, "pulse": 0x22,
                      "prims": [[d, p] for d, p in f.order()]})
    for sel in (0, 3, 5):
        look.pulse = 0x44
        f = Frame()
        menu_page(f, look, e, 0, 6, sel)
        cases.append({"screen": "menu", "sel": sel, "pulse": 0x44,
                      "prims": [[d, p] for d, p in f.order()]})
    for st, sel in EQUIP_CASES:
        look.pulse = 0x17
        cases.append({"screen": "equip", "equip": st, "sel": sel, "pulse": 0x17,
                      "prims": [[d, p] for d, p in equipment_screen(e, look, st, sel)]})
    inv = [0] * 150
    for k, v in EQUIP_INVENTORY.items():
        inv[int(k)] = v
    for line, prompt in ((0, None), (4, None), (7, None), (3, 0), (8, 1)):
        st = EQUIP_CASES[1][0]
        look.pulse = 0x31
        s = equip_list(e, inv, line, st)
        cases.append({"screen": "equip_list", "equip": st, "line": line,
                      "inventory": EQUIP_INVENTORY, "prompt": prompt, "pulse": 0x31,
                      "sel": s["sel"],
                      "prims": [[d, p] for d, p in equip_list_screen(e, look, s, prompt)]})
    # the MAGIC and BUTTON lines' lists (whose drawing the game's own ui_panel
    # holds, panel_check), from the disc's spell table with some unlocked
    import spells as _spells
    table = bytearray(b"".join(_spells.rows()))
    for k in (0, 6, 0xD, 0x13, 0x17, 0x1A, 0x1D, 0x1E):
        table[24 * k] = 1
    binv = [0] * 150
    for k, v in ((0x68, 3), (0x6B, 1), (0x85, 1), (0x92, 2)):
        binv[k] = v
    for st in ({"spell_a": 0xD, "spell_b": 0x1D, "item_b": 0xFF},
               {"spell_a": 0xFF, "spell_b": 0xFF, "item_b": 0x6B},
               {"spell_a": 0x13, "spell_b": 0xFF, "item_b": 0xFF}):
        for prompt in (None, 0):
            look.pulse = 0x2C
            ms = magic_list(e, table, st)
            cases.append({"screen": "magic_list", "table": table.hex(), "equip": st,
                          "prompt": prompt, "sel": ms["sel"], "pulse": 0x2C,
                          "prims": [[d, p] for d, p in list_screen(e, look, ms, 4, prompt)]})
            bs = button_list(e, binv, table, st)
            cases.append({"screen": "button_list", "table": table.hex(), "equip": st,
                          "inventory": {str(k): v for k, v in enumerate(binv) if v},
                          "prompt": prompt, "sel": bs["sel"], "pulse": 0x2C,
                          "prims": [[d, p] for d, p in list_screen(e, look, bs, 0x10, prompt)]})
    # ui_panel in every mode 0..0x12, two lists a mode, as panel_modes_check
    # makes them (which the game's own ui_panel holds, 380 of 380)
    import random as _random
    prng = _random.Random(0x9A4E2)
    for i in range(2 * len(PANEL_MODES)):
        ps = any_panel_list(e, prng)
        pmode = PANEL_MODES[i % len(PANEL_MODES)] | (0x8000 if prng.randrange(3) == 0 else 0)
        look.pulse = prng.randrange(0x60)
        pf = Frame()
        panel(pf, look, e, ps, pmode)
        cases.append({"screen": "panel", "mode": pmode, "pulse": look.pulse,
                      "sel": ps["sel"],
                      "list": {k: ps[k] for k in ("title", "tx", "ty", "x", "y", "count", "rows",
                                                  "first", "sel", "sel_row", "length", "names",
                                                  "names2", "counts", "costs", "qty", "gold")},
                      "prims": [[d, p] for d, p in pf.order()]})
    # ui_prompt's frame for every kind 0..0xc (which the game's own holds,
    # prompt_check), on lists any_panel_list makes
    for kind in range(13):
        ps = any_panel_list(e, prng)
        ps["count"] = max(ps["count"], 1)
        pmode = (1, 2, 4, 5, 7, 8, 9, 0xB, 0xC, 0x10)[kind % 10]
        look.pulse = prng.randrange(0x60)
        pf = Frame()
        prompt_frame(pf, look, e, ps, kind, pmode, kind & 1)
        cases.append({"screen": "prompt_frame", "kind": kind, "mode": pmode, "pulse": look.pulse,
                      "sel": kind & 1,
                      "list": {k: ps[k] for k in ("title", "tx", "ty", "x", "y", "count", "rows",
                                                  "first", "sel", "sel_row", "length", "names",
                                                  "names2", "counts", "costs", "qty", "gold")},
                      "prims": [[d, p] for d, p in pf.order()]})
    # the USE MAGIC screen's list, mode 2 (both of which the game's own
    # menu_use_magic and ui_panel hold, panel_check), at a few cursors
    for cursor, prompt in ((0, None), (2, None), (5, 0), (0xC8, 1)):
        look.pulse = 0x1B
        us = use_magic_list(e, table, cursor)
        cases.append({"screen": "use_magic", "table": table.hex(), "cursor": cursor,
                      "prompt": prompt, "sel": us["sel"], "pulse": 0x1B,
                      "prims": [[d, p] for d, p in list_screen(e, look, us, 2, prompt)]})
    # the storage's two lists, mode 7 (which the game's own ui_panel holds,
    # panel_check), their prompts, and runs of pad words through
    # storage_press (which the game's own two screens hold, storage_check)
    sinv_a, sinv_b = [0] * 150, [0] * 150
    for k, v in ((0, 1), (0x22, 1), (0x33, 2), (0x68, 5), (0x6B, 1), (0x6D, 98), (0x85, 1),
                 (0x92, 3)):
        sinv_a[k] = v
    for k, v in ((0x68, 96), (0x6D, 2), (0x77, 1), (0x8B, 1)):
        sinv_b[k] = v
    sst = {"weapon": 0, "worn": [0x22, 0xFF, 0x33, 0xFF, 0xFF, 0x6B, 0x6B], "item_b": 0x92}
    for which, cursor, qty, prompt in ((0, 0, 1, None), (0, 4, 3, None), (0, 1, 2, 0),
                                       (1, 0, 1, None), (1, 3, 12, 1)):
        look.pulse = 0x3A
        ss = storage_list(e, which, sinv_b if which else sinv_a, sst, cursor)
        ss["qty"] = qty
        cases.append({"screen": "storage", "which": which, "cursor": cursor, "qty": qty,
                      "inventory": {str(k): v for k, v in enumerate(sinv_b if which else sinv_a) if v},
                      "equip": sst, "prompt": prompt, "sel": ss["sel"], "pulse": 0x3A,
                      "prims": [[d, p] for d, p in list_screen(e, look, ss, 7, prompt,
                                                             0xA if which else 1)]})
    import random
    rng = random.Random(0x5704A6F)
    runs = []
    for i in range(40):
        which = i & 1
        words = [UP, DOWN, LEFT, RIGHT, RIGHT, 0x40, 0x40, 0x20]
        presses = [rng.choice(words) for _ in range(rng.randrange(1, 14))]
        if i % 4 == 0:
            presses = [RIGHT] * rng.randrange(2, 7) + [rng.choice((UP, DOWN)), 0x40] + presses
        cursor = rng.randrange(6)
        ma, mb = list(sinv_a), list(sinv_b)
        ss = storage_list(e, which, mb if which else ma, sst, cursor)
        HEARD.clear()
        end, used = storage_run(ss, presses, ma, mb, 0x40, 0x20)
        runs.append({"which": which, "cursor": cursor, "presses": presses,
                     "end": -0x63 if end is None else end, "used": used, "qty": ss["qty"],
                     "sel": ss["sel"], "inventory_a": ma, "inventory_b": mb, "heard": [list(h) if isinstance(h, tuple) else h for h in HEARD]})
    cases.append({"screen": "storage_runs", "inventory_a": sinv_a, "inventory_b": sinv_b,
                  "equip": sst, "runs": runs, "sel": 0, "pulse": 0, "prims": []})
    # runs of pad words through the equipment's three lists'
    # equip_screen_press (which the game's own three screens hold,
    # equip_screens_check), the guide's calls and the equipping among the sounds
    einv = [0] * 150
    for k, v in EQUIP_INVENTORY.items():
        einv[int(k)] = v
    for k, v in ((0x68, 3), (0x6B, 1), (0x85, 1), (0x92, 2)):
        einv[k] = v
    est = dict(EQUIP_CASES[1][0])
    est["worn"] = list(est["worn"])
    est["worn"][6] = 81
    eruns = []
    for i in range(80):
        screen = ("equip", "equip", "magic", "button", "use_magic")[i % 5]
        line = (0, 2, 3, 4, 5, 6, 7, 8)[(i // 5) % 8] if screen == "equip" else \
            {"magic": 1, "button": 9, "use_magic": i % 7}[screen]
        words = [UP, DOWN, UP, DOWN, LEFT, RIGHT, 0x40, 0x40, 0x20, 0x10, 0x10, 0x110, 0x810,
                 UP | 0x10, 0x40 | 0x10]
        presses = [rng.choice(words) for _ in range(rng.randrange(1, 16))]
        if screen == "use_magic":
            es = use_magic_list(e, table, line)        # the line the cursor
            es["mode"], es["prompt"], es["qty"] = 0, 0, 1
        else:
            es = equip_screen_list(e, screen, line, einv, table, est)
        HEARD.clear()
        end, used = equip_screen_run(es, screen, line, presses, 0x40, 0x20)
        eruns.append({"screen": screen, "line": line, "presses": presses,
                      "end": -0x63 if end is None else end, "used": used, "sel": es["sel"],
                      "mode": es["mode"], "prompt": es["prompt"],
                      "heard": [list(h) if isinstance(h, tuple) else h for h in HEARD]})
    cases.append({"screen": "equip_runs", "inventory": einv, "table": table.hex(), "equip": est,
                  "runs": eruns, "sel": 0, "pulse": 0, "prims": []})
    # runs of the guide (which the game's own ui_guide holds,
    # guide_runs_check): the entry, the table's byte after, the sounds
    grq = list(e.bytes(GUIDE_REQUIRE, 150))
    gruns = []
    for i in range(25):
        kind = i % 5
        ident = rng.randrange(0x1F) if kind == 1 else rng.randrange(0x96)
        req = list(grq)
        req[ident] = rng.choice((0, 1, 2, 4))
        wis = rng.randrange(6)
        presses = [rng.choice((UP, DOWN, 0x40, 0x10, 0, 0x20)) for _ in range(rng.randrange(1, 8))]
        before = req[ident]
        HEARD.clear()
        left, used, entry, _things = guide_run(kind, ident, wis, req, presses, 0x20)
        gruns.append({"kind": kind, "ident": ident, "wis": wis, "byte": before, "presses": presses,
                      "left": left, "used": used, "entry": entry, "after": req[ident],
                      "heard": list(HEARD)})
    cases.append({"screen": "guide_runs", "runs": gruns, "sel": 0, "pulse": 0, "prims": []})
    # BUTTON CONFIG's page (which the game's own options_screen holds,
    # options_check) and runs of pad words through button_config_press
    for action, move, row, pulse in ((0, 0, 0, 0x12), (3, 0, 1, 0x40), (1, 4, 0, 0x2B),
                                     (2, 6, 1, 0x05), (3, 3, 0, 0x5E)):
        look.pulse = pulse
        f = Frame()
        options_page(f, look, e, action, move, row)
        cases.append({"screen": "options", "action": action, "move": move, "row": row,
                      "sel": row, "pulse": pulse, "prims": [[d, p] for d, p in f.order()]})
    rng = random.Random(0xB078)
    oruns = []
    for i in range(40):
        st = {"action": rng.randrange(4), "move": rng.randrange(7), "row": 0}
        start = dict(st)
        presses = [rng.choice((UP, DOWN, LEFT, RIGHT, 0x40)) for _ in range(rng.randrange(0, 16))]
        if rng.randrange(3):
            presses.append(0x20)
        HEARD.clear()
        used, left = 0, False
        for p in presses:
            used += 1
            if button_config_press(st, p, 0x20):
                left = True
                break
        oruns.append({"start": start, "presses": presses, "left": left, "used": used,
                      "end": st, "heard": [list(h) if isinstance(h, tuple) else h for h in HEARD]})
    cases.append({"screen": "options_runs", "runs": oruns, "sel": 0, "pulse": 0, "prims": []})
    # OPTION 2's page (which the game's own sub_800252f4 and ui_display_values hold,
    # display_check), some with the panel solid, runs through display_press,
    # and the colours of panel_colours
    for values, row, pulse, pulse2, semi in (([2, 2, 1, 1, 1], 0, 0x12, 0x40, 1),
                                             ([0, 1, 0, 1, 0], 3, 0x4C, 0x07, 0),
                                             ([1, 0, 1, 0, 1], 4, 0x30, 0x5A, 1),
                                             ([2, 1, 0, 0, 0], 2, 0x01, 0x33, 0)):
        dlook = Look()
        dlook.pulse, dlook.pulse2 = pulse, pulse2
        if semi == 0:
            lk = panel_look(0, dlook.bright)
            dlook.box, dlook.text, dlook.shadow, dlook.semi = lk["box"], lk["text"], lk["shadow"], 0
        f = Frame()
        display_page(f, dlook, e, values, row)
        cases.append({"screen": "display", "values": values, "row": row, "sel": row,
                      "pulse": pulse, "pulse2": pulse2, "semi": semi,
                      "prims": [[d, p] for d, p in f.order()]})
    druns = []
    for i in range(40):
        st = {"values": [rng.randrange(3), rng.randrange(3), rng.randrange(2), rng.randrange(2),
                         rng.randrange(2)], "row": 0}
        start = {"values": list(st["values"]), "row": 0}
        presses = [rng.choice((UP, DOWN, LEFT, RIGHT, 0x40)) for _ in range(rng.randrange(0, 16))]
        if rng.randrange(3):
            presses.append(0x20)
        HEARD.clear()
        used, left = 0, False
        for p in presses:
            used += 1
            if display_press(st, p, 0x40, 0x20):
                left = True
                break
        druns.append({"start": start, "presses": presses, "left": left, "used": used,
                      "end": st, "heard": [list(h) if isinstance(h, tuple) else h for h in HEARD]})
    # LOAD's list, mode 8 (which the game's own ui_panel holds, load_check),
    # from made-up saves' first bytes
    lsaves = []
    for slot, exp, lv in ((1, 0, 1), (3, 123456, 17), (7, 99, 5)):
        h = bytearray(0x280)
        for at, v, n in ((0x2C, exp, 6), (0x3E, lv, 2)):
            for k, ch in enumerate(str(v).rjust(n)):
                h[at + 2 * k:at + 2 * k + 2] = b"\x81\x40" if ch == " " else bytes([0x82, 0x4F + int(ch)])
        lsaves.append((slot, bytes(h)))
    for prompt in (None, 1):
        llook = Look()
        llook.pulse = 0x21
        ls = load_list(e, lsaves)
        f = Frame()
        panel(f, llook, e, ls, 8 | (0x8000 if prompt is not None else 0))
        if prompt is not None:
            options(f, llook, e, (45, 58, LOAD_PROMPT[0] + [0xFF]), (45, 84, LOAD_PROMPT[1] + [0xFF]), prompt)
        cases.append({"screen": "load", "saves": [[s, h.hex()] for s, h in lsaves], "prompt": prompt,
                      "sel": 0, "pulse": 0x21, "prims": [[d, p] for d, p in f.order()]})
    # the shops' lists (which the game's own ui_panel holds, shop_check) and
    # runs through shop_press
    stocks0 = list(e.bytes(SHOP_STOCK, 750))
    sinv = [0] * 150
    for k, v in ((0, 1), (0x68, 5), (0x69, 98), (0x6B, 2), (0x76, 1), (0x22, 1)):
        sinv[k] = v
    sst = {"weapon": 0, "worn": [0x22, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF], "item_b": 0xFF}
    for shop, buy, gold, qty, prompt in ((1, True, 777, 3, None), (0, True, 50, 1, None),
                                         (2, False, 12345, 2, None), (4, True, 99999, 1, 0)):
        plook = Look()
        plook.pulse = 0x2E
        sl = (shop_buy_list(e, shop, stocks0[150 * shop:150 * shop + 150], sinv, gold) if buy
              else shop_sell_list(e, shop, sinv, sst, gold, 1))
        sl["qty"] = qty
        f = Frame()
        panel(f, plook, e, sl, shop_mode(sl) | (0x8000 if prompt is not None else 0))
        if prompt is not None:
            options(f, plook, e, (45, 58, LOAD_PROMPT[0] + [0xFF]), (45, 84, LOAD_PROMPT[1] + [0xFF]), prompt)
        cases.append({"screen": "shop", "shop": shop, "buy": buy, "gold": gold, "qty": qty,
                      "inventory": sinv, "equip": sst, "prompt": prompt, "sel": sl["sel"],
                      "pulse": 0x2E, "prims": [[d, p] for d, p in f.order()]})
    shruns = []
    for i in range(40):
        shop, buy = i % 5, (i // 5) % 2 == 0
        inv = list(sinv)
        stock0 = list(stocks0[0:150])
        gold = rng.choice((0, 40, 999, 99999))
        presses = [rng.choice((UP, DOWN, LEFT, RIGHT, RIGHT, 0x40, 0x40)) for _ in range(rng.randrange(1, 14))]
        presses += [0x20, 0x20]
        s = (shop_buy_list(e, shop, stocks0[150 * shop:150 * shop + 150] if shop else stock0, inv, gold)
             if buy else shop_sell_list(e, shop, inv, sst, gold, 2))
        start = {"inv": list(inv), "stock0": list(stock0), "gold": gold}
        HEARD.clear()
        used, end = 0, None
        for p in presses:
            used += 1
            end = shop_press(s, p, inv, stock0, 0x40, 0x20)
            if end is not None:
                break
        shruns.append({"shop": shop, "buy": buy, "start": start, "presses": presses,
                       "used": used, "end": -0x63 if end is None else end, "inv": inv,
                       "stock0": stock0, "gold": s["gold"], "sel": s["sel"], "heard": [list(h) if isinstance(h, tuple) else h for h in HEARD]})
    cases.append({"screen": "shop_runs", "runs": shruns, "equip": sst, "sel": 0, "pulse": 0,
                  "prims": []})
    # the inn's page and runs (which the game's own holds, inn_check), and the
    # levels' night hooks
    for inn, sel, gold in ((0, 0, 1234), (0, 1, 99), (1, 0, 0)):
        ilook = Look()
        ilook.pulse = 0x19
        f = Frame()
        inn_page(f, ilook, e, inn, sel, gold)
        cases.append({"screen": "inn", "inn": inn, "sel": sel, "gold": gold, "pulse": 0x19,
                      "prims": [[d, p] for d, p in f.order()]})
    iruns = []
    for i in range(30):
        st = {"n": i % 2, "sel": 0, "gold": rng.choice((0, 149, 150, 999))}
        start = dict(st)
        presses = [rng.choice((UP, DOWN, 0x40, 0x40)) for _ in range(rng.randrange(1, 6))] + [0x20]
        HEARD.clear()
        used, ans = 0, None
        for p in presses:
            used += 1
            ans = inn_press(st, p, 0x40, 0x20)
            if ans is not None:
                break
        iruns.append({"start": start, "presses": presses, "used": used, "answer": ans,
                      "end": st, "heard": [list(h) if isinstance(h, tuple) else h for h in HEARD]})
    heals = []
    for level, scene, hp, hp_max, mp, mp_max in ((0, 0, 10, 50, 5, 30), (0, 0, 50, 50, 25, 30),
                                                 (0, 1, 10, 50, 5, 30), (1, 1, 7, 80, 3, 40),
                                                 (1, 0, 80, 80, 40, 40), (2, 0, 1, 9, 1, 9)):
        heals.append([level, scene, hp, hp_max, mp, mp_max,
                      list(night_heal(level, scene, hp, hp_max, mp, mp_max))])
    cases.append({"screen": "inn_runs", "runs": iruns, "heals": heals, "sel": 0, "pulse": 0,
                  "prims": []})
    # the guide's frames and pages (which the game's own holds, guide_check)
    require = list(e.bytes(GUIDE_REQUIRE, 150))
    ginv = [0] * 150
    ginv[0x68], ginv[0x69], ginv[0x6B] = 2, 1, 1
    for kind, ident, wis, sel in ((0, 0x68, 0, 0), (0, 0x69, 4, 1), (1, 0x1D, 0, 0), (2, 0x6B, 2, 2)):
        glook = Look()
        names, counts, ids = item_list(e, ginv)
        lab = e.bytes(0x8007E67C + 4, 16)
        gl = {"tx": 0x1F, "ty": 0x20, "title": list(lab), "x": 0x1B, "y": 0x93, "rows": 3,
              "length": 0x18, "count": len(ids), "names": names, "counts": counts + [0xFF],
              "costs": [-1] * len(ids), "ids": ids, "sel": 0, "first": 0, "sel_row": 0}
        f = Frame()
        guide_frame(f, glook, e, gl)
        cases.append({"screen": "guide", "kind": kind, "id": ident, "wis": wis,
                      "entry": guide_entry(kind, ident, wis, require), "inventory": ginv,
                      "sel": 0, "pulse": 0, "prims": [[d, p] for d, p in f.order()]})
    # the message box (which the game's own sub_8001eb3c holds, box_check)
    for title, lines, legend in ((7, [PLEASE_WAIT], 0), (6, [PLEASE_WAIT], 1)):
        blook = Look()
        f = Frame()
        message_box(f, blook, e, title, lines, 0x46, 0x57, 0xB2, 0x42, legend)
        cases.append({"screen": "box", "title": title, "lines": [list(l) for l in lines],
                      "legend": legend, "sel": 0, "pulse": 0,
                      "prims": [[d, p] for d, p in f.order()]})
    # QUIT GAME's frame (which the game's own holds, quit_check) and runs
    for sel, pulse in ((0, 0x10), (1, 0x44)):
        qlook = Look()
        qlook.pulse = pulse
        f = Frame()
        quit_page(f, qlook, e, sel)
        cases.append({"screen": "quit", "sel": sel, "pulse": pulse,
                      "prims": [[d, p] for d, p in f.order()]})
    for i in range(20):
        presses = [rng.choice((UP, DOWN, LEFT, RIGHT, 0x10)) for _ in range(rng.randrange(0, 8))]
        presses.append(rng.choice((0x40, 0x20, 0x40)))
        HEARD.clear()
        sel, used, ans = 1, 0, None
        for p in presses:
            used += 1
            sel, ans = quit_press(sel, p, 0x40, 0x20)
            if ans is not None:
                break
        druns.append({"kind": "quit", "presses": presses, "used": used, "sel": sel,
                      "answer": ans, "start": {"values": [], "row": 0}, "left": True,
                      "end": {"values": [], "row": 0}, "heard": [list(h) if isinstance(h, tuple) else h for h in HEARD]})
    # OPTION 1's page (which the game's own sub_800252f4 and sub_80024a78
    # hold, sound_check) and runs through sound_press
    for values, row, pulse in (([0x80, 0x51, 0x80], 0, 0x12), ([0, 3, 0x7F], 2, 0x40),
                               ([0x40, 0x80, 0x01], 1, 0x5B)):
        slook = Look()
        slook.pulse = pulse
        f = Frame()
        sound_page(f, slook, e, values, row)
        cases.append({"screen": "sound", "values": values, "row": row, "sel": row,
                      "pulse": pulse, "prims": [[d, p] for d, p in f.order()]})
    for i in range(30):
        st = {"values": [rng.randrange(0x81), rng.randrange(0x81), rng.randrange(0x81)], "row": 0}
        start = {"values": list(st["values"]), "row": 0}
        presses = [rng.choice((UP, DOWN, LEFT, RIGHT, 0x40)) for _ in range(rng.randrange(0, 30))]
        if rng.randrange(3):
            presses.append(0x20)
        HEARD.clear()
        used, left = 0, False
        for p in presses:
            used += 1
            if sound_press(st, p, 0x20):
                left = True
                break
        druns.append({"kind": "sound", "start": start, "presses": presses, "left": left,
                      "used": used, "end": st, "heard": [list(h) if isinstance(h, tuple) else h for h in HEARD]})
    cases.append({"screen": "display_runs", "runs": druns,
                  "looks": [[semi, bright, panel_look(semi, bright)]
                            for semi in (0, 1) for bright in (0x40, 0x80, 0x81, 0xA0, 0xC0)],
                  "sel": 0, "pulse": 0, "prims": []})
    # ui_ratings_page as the game's own code draws it, run over menu1's RAM by
    # tools/mipsrun.py -- when that snapshot is here
    menu1 = os.path.join(ROOT, "out", "snap", "menu1.ram")
    if os.path.exists(menu1):
        import mipsrun
        ram = open(menu1, "rb").read()
        # apply_control_scheme, the game's own, for every movement and action
        # scheme: the fourteen slots it leaves
        schemes = []
        for move in range(7):
            for action in range(4):
                cpu = mipsrun.menu_cpu(ram)
                cpu.ram[0x1B25E2], cpu.ram[0x1B25E3] = action, move
                cpu.call(0x8001F4C0)
                schemes.append({"move": move, "action": action,
                                "slots": [cpu.rd(0x80081868 + 2 * k, 2) for k in range(14)],
                                # and the menus' confirm and cancel: their masks
                                # (gp+0x38, +0x3c) and icons (+0x40, +0x44)
                                "menu": [cpu.rd(GP + o, 4) for o in (0x38, 0x3C, 0x40, 0x44)]})
        cases.append({"screen": "schemes", "schemes": schemes, "sel": 0, "pulse": 0,
                      "prims": []})
        for off, dfn, prims in mipsrun.ratings_cases(ram):
            cases.append({"screen": "ratings", "offense": off, "defense": dfn,
                          "sel": 0, "pulse": 0, "prims": [[d, p] for d, p in prims],
                          "look": "menu1"})
        for page, n in ((1, 2), (2, 2), (3, 5)):
            for sel, pulse, prims in mipsrun.page_cases(ram, page, n):
                cases.append({"screen": "page", "page": page, "n": n, "sel": sel,
                              "pulse": pulse, "prims": [[d, p] for d, p in prims],
                              "look": "menu1"})
    for ps in STATUS_CASES:
        look.pulse = 0x2A
        cases.append({"screen": "main", "sel": 2, "pulse": 0x2A, "status": ps,
                      "prims": [[d, p] for d, p in main_page(e, look, ps, 2)]})
    return cases


# A fresh character's things, and a well-dressed one's, for the equipment
# screens; and what the second carries
EQUIP_CASES = [
    ({"weapon": 0, "spell_a": 0x1D, "spell_b": 0xFF, "item_b": 0xFF,
      "worn": [0xFF, 42, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]}, 0),
    ({"weapon": 5, "spell_a": 0x1D, "spell_b": 0xFF, "item_b": 0x68,
      "worn": [34, 43, 52, 63, 72, 81, 0xFF]}, 4),
    ({"weapon": 0xFF, "spell_a": 0xFF, "spell_b": 0x13, "item_b": 0x68,
      "worn": [0xFF] * 7}, 9),
]
EQUIP_INVENTORY = {"0": 1, "5": 1, "9": 1, "34": 1, "35": 1, "42": 1, "43": 1,
                   "52": 1, "63": 1, "72": 1, "81": 2, "83": 1, "104": 3}


# A fresh character (as the snapshots hold one), and one with everything up
# and each condition in turn, for the port's copy to draw alike.
STATUS_CASES = [
    {"exp": 0, "level": 1, "hp": 50, "hp_max": 50, "mp": 30, "mp_max": 30, "stat": 20,
     "wis": 0, "working": [0, 0, 0, 0, 10], "gold": 0},
    {"exp": 123456, "level": 27, "hp": 7, "hp_max": 412, "mp": 999, "mp_max": 999,
     "stat": 123, "wis": 3, "working": [999, 1, 22, 333, 45], "gold": 9876543,
     "poison": 1},
    {"exp": 48, "level": 2, "hp": 57, "hp_max": 57, "mp": 34, "mp_max": 34, "stat": 21,
     "wis": 4, "working": [0, 0, 0, 0, 11], "gold": 51, "paralyze": 1, "dark": 1},
    {"exp": 5, "level": 1, "hp": 1, "hp_max": 50, "mp": 0, "mp_max": 30, "stat": 10,
     "wis": 0, "working": [0, 0, 0, 0, 5], "gold": 0, "curse": 1},
    {"exp": 5, "level": 1, "hp": 1, "hp_max": 50, "mp": 0, "mp_max": 30, "stat": 10,
     "wis": 0, "working": [0, 0, 0, 0, 5], "gold": 0, "slow": 1},
    {"exp": 5, "level": 1, "hp": 1, "hp_max": 50, "mp": 0, "mp_max": 30, "stat": 10,
     "wis": 1, "working": [0, 0, 0, 0, 5], "gold": 0, "dark": 1},
]


MODEL_DEPTH = 0x100     # the thing's turning model is filed deeper than any 2D part


def snapshot_ui(name):
    """The frame's 2D primitives in drawing order, both buffers: [[prim]] --
    the sprites and textured quads above the turning model's depths."""
    import gpuframe
    ram = gpuframe.load(name)
    out = []
    for buf in (0, 1):
        prims = []
        for d, p in gpuframe.frame(ram, buf):
            if p["kind"] in ("sprite", "quad") and d < MODEL_DEPTH:
                q = {k: v for k, v in p.items() if k not in ("abr", "raw")}
                if q["kind"] == "sprite":
                    q.pop("semi", None)
                prims.append((d, q))
        out.append(prims)
    return ram, out


def stack_lists(ram):
    """The list records on the menus' stack: {address: record} -- found by
    what ui_menu_label leaves in them (x 0x1b, length 0x18) and the y and
    rows of the two kinds, three rows at 0x93 or the equipment's ten at
    0x23."""
    out = {}
    for a in range(0x1F0000, 0x200000 - 0x40, 2):
        if ram[a + 0x1C] == 0x1B and ram[a + 0x23] == 0x18 \
                and (ram[a + 0x1D], ram[a + 0x1F]) in ((0x93, 3), (0x23, 10)):
            out[0x80000000 | a] = {"count": ram[a + 0x1E], "rows": ram[a + 0x1F],
                                   "first": ram[a + 0x20], "sel": ram[a + 0x21],
                                   "sel_row": ram[a + 0x22]}
    return out


def equip_state(ram):
    """The slots equip_names reads, out of a snapshot."""
    return {"weapon": ram[0x1B25AF], "spell_a": ram[0x1B25AB], "spell_b": ram[0x1B25AC],
            "item_b": ram[0x1B25AD], "worn": list(ram[0x1B25D4:0x1B25DB])}


def snapshot_screens(e, ram, name):
    """What the model draws for a menu snapshot, for each way the frame could
    be -- [(what, primitives)] -- out of the snapshot's own state: the
    inventory, the player's slots and figures, and the list records on the
    stack (the selection and the rows shown, as ui_menu_chrome left them)."""
    look = Look(ram)
    lists = stack_lists(ram)
    inv = ram[INVENTORY_A & 0x1FFFFF:(INVENTORY_A & 0x1FFFFF) + 150]
    three = [r for r in lists.values() if r["rows"] == 3]
    ten = [r for r in lists.values() if r["rows"] == 10]
    out = []
    for pulse in range(0x60):
        look.pulse = pulse
        if name.startswith("inv") and three:
            r = three[0]
            names, counts, ids = item_list(e, inv)
            lab = e.bytes(0x8007E67C + 4, 16)
            s = {"tx": 0x1F, "ty": 0x20, "title": list(lab), "x": 0x1B, "y": 0x93,
                 "rows": 3, "length": 0x18, "count": len(ids), "names": names,
                 "counts": counts + [0xFF], "ids": ids,
                 "first": r["first"], "sel_row": r["sel_row"], "sel": r["sel"]}
            f = Frame()
            panel(f, look, e, s, 1)
            out.append((f"use item, row {r['sel_row']} of the rows from {r['first']}, "
                        f"pulse {pulse:#x}", f.order()))
        elif name.startswith("menu"):
            for sel in range(6):
                out.append((f"main page, line {sel}, pulse {pulse:#x}",
                            main_page(e, look, status_of(ram), sel)))
        elif name.startswith("equip") and ten:
            st = equip_state(ram)
            line = ten[0]["sel"]
            out.append((f"equipment, line {line}, pulse {pulse:#x}",
                        equipment_screen(e, look, st, line)))
            if three and line in EQUIP_RANGES:
                r = three[0]
                s = equip_list(e, list(inv), line, st)
                s["first"], s["sel_row"], s["sel"] = r["first"], r["sel_row"], r["sel"]
                for prompt in (None, 0, 1):
                    out.append((f"equipment list, line {line}, row {r['sel_row']}, "
                                f"prompt {prompt}, pulse {pulse:#x}",
                                equip_list_screen(e, look, s, prompt)))
    return out


def check_menus(out=sys.stdout, verbose=False, names=("menu1", "equip1", "equip2",
                                                     "equip3", "equip4", "inv3")):
    """The main page, the equipment screens and a scrolled "use item" list
    against the snapshots of them, frame for frame: each buffer has to be,
    primitive for primitive, one of the frames the model draws from the
    snapshot's own state."""
    e = exe()
    ok = bad = 0
    for name in names:
        path = os.path.join(ROOT, "out", "snap", name + ".ram")
        if not os.path.exists(path):
            continue
        ram, bufs = snapshot_ui(name)
        cands = snapshot_screens(e, ram, name)
        for b, game in enumerate(bufs):
            hit = next((what for what, prims in cands if prims == game), None)
            ok += hit is not None
            bad += hit is None
            if verbose or hit is None:
                print(f"  {name} buffer {b}: {len(game)} primitives -- "
                      f"{hit if hit else 'NO FRAME OF THE MODEL'}", file=out)
                if hit is None and cands:
                    best = max(cands, key=lambda c: sum(1 for x, y in zip(c[1], game) if x == y))
                    i = next((i for i, (x, y) in enumerate(zip(best[1], game)) if x != y),
                             min(len(best[1]), len(game)))
                    print(f"    nearest: {best[0]}, {len(best[1])} primitives, first "
                          f"difference at {i}:", file=out)
                    if i < len(game):
                        print(f"      game  {game[i]}", file=out)
                    if i < len(best[1]):
                        print(f"      model {best[1][i]}", file=out)
    print(f"  {ok} of {ok + bad} frames of the main page, the equipment screens and a "
          f"scrolled list drawn primitive for primitive as the game drew them", file=out)
    return bad == 0


def check(out=sys.stdout, verbose=False):
    menus = check_menus(out, verbose)
    menus = panel_check(out) and menus
    menus = panel_modes_check(out) and menus
    menus = storage_check(out) and menus
    menus = equip_screens_check(out) and menus
    menus = use_magic_check(out) and menus
    menus = pages_check(out) and menus
    menus = prompt_check(out) and menus
    menus = options_check(out) and menus
    menus = display_check(out) and menus
    menus = sound_check(out) and menus
    menus = quit_check(out) and menus
    menus = box_check(out) and menus
    menus = load_check(out) and menus
    menus = shop_check(out) and menus
    menus = inn_check(out) and menus
    menus = guide_check(out) and menus
    menus = guide_runs_check(out) and menus
    e = exe()
    ok = bad = 0
    for name in ("inv1", "inv2"):
        path = os.path.join(ROOT, "out", "snap", name + ".ram")
        if not os.path.exists(path):
            continue
        ram, bufs = snapshot_ui(name)
        inv = ram[INVENTORY_A & 0x1FFFFF:(INVENTORY_A & 0x1FFFFF) + 150]
        look = Look(ram)
        sel = ram[(GP + 0x18) & 0x1FFFFF]
        for b, game in enumerate(bufs):
            # the pulse moves between the two frames: take the bar's from it
            bar = [p for _d, p in game if p["kind"] == "quad" and p["uvs"][0] == (0, 88)]
            if bar:
                c = bar[0]["rgb"]
                look.pulse = next((a for a in range(0x60)
                                   if (lambda c0c1: c0c1[0] | (c0c1[0] << 8) | (c0c1[1] << 16))(
                                       bar_colour_with(look, a)) == c), look.pulse)
            model = use_item_screen(e, look, inv, sel)
            got = [(d, p) for d, p in model]
            good = got == game
            ok += good
            bad += not good
            if verbose or not good:
                print(f"  {name} buffer {b}: {len(game)} primitives, the model "
                      f"{len(got)} -- {'the same' if good else 'DIFFER'}", file=out)
                if not good:
                    for i, (g, m) in enumerate(zip(game, got)):
                        if g != m:
                            print(f"    first difference at {i}:\n      game  {g}\n      model {m}",
                                  file=out)
                            break
    print(f"  {ok} of {ok + bad} frames of the \"use item\" screen drawn primitive for "
          f"primitive as the game drew them (tools/ui.py)", file=out)
    return bad == 0 and menus


def bar_colour_with(look, a):
    keep = look.pulse
    look.pulse = a
    c = bar_colour(look)
    look.pulse = keep
    return c


if __name__ == "__main__":
    sys.exit(0 if check(verbose="--check" not in sys.argv) else 1)
