#!/usr/bin/env python3
"""The menus whole, inside the world's frame, for tools/worldframe.py --only menu.

pause_menu (0x8001a774) and every screen under it, a shop, an inn, the sage
and the smith run as the game's own code, one inside another, their pad words
drawn here a word at a time: a walk at random through the lists, and after a
while the cancel until the menu is gone. Each menu leaves the words it read,
what it sounded and which pages it had read off the disc, in order, and the
bytes it may have written that no other comparison holds: the options, the
bindings, the lists' cursors and shop 0's stock. godot/framecheck.gd hands
the port's menu the same words.

Every frame's picture is the game's own too: at each word read, a sum of the
sprites and quads the frame before it left in the ordering table ("shown"),
which the port's screen is held to -- and with them the thing the lists turn:
whose model it is, where it stands and its three angles, its own packets
being tools/menumodel.py's.

Stood in for: the drawing sync, the reads off the disc, each in by the next
frame, the pad's waits, the light and the pose of the turning model; and
LOAD, which answers as if cancelled as it comes up unless there is a card
(`card`): then it and the save's menu run whole, over the BIOS as
tools/memcard.py Bios has it. QUIT GAME runs to the end of its "please wait",
and the world goes on after it as after nothing chosen.
"""
import base64
import hashlib
import os
import zlib

import gpuframe
import memcard
import mipsrun
import playframe as P
from tarc import TArc
import objload

GP = mipsrun.GP
PAD_LATCH, READ_A, GET_BUFFER, UI_SOUND = 0x800279A4, 0x80019CC4, 0x800194F0, 0x8002792C
# pad_wait_release, pad_drain_press; the CD's callbacks as a list with a model comes up and
# those its end puts back; read_entry_c, menu_read_wait, the upload, free_resource, ClearImage;
# sub_80027198 and sub_80027310, the screen kept and put back; the turning model's CD stop, its
# pose, and the light, colours and matrix the GTE is handed for it
QUIET = (0x80027A40, 0x800279D8, 0x80027BB4, 0x80079310, 0x80079500, 0x800792F0, 0x80079580, 0x80079340, 0x80061DD0, 0x800795C0,
         0x80027D88, 0x80027E60, 0x80043B38, 0x80019518, 0x80079D34, 0x80027198, 0x80027310,
         0x80061E00, 0x80035C44, 0x80077C9C, 0x80074A64, 0x80074A94, 0x80074A34, 0x80074AC4)
MODEL_LOAD, READ_C, CHECKSUM, MODEL_DRAW = 0x80027AC0, 0x80027D88, 0x80019B68, 0x8004290C      # menu_model_load, read_entry_c, file_checksum, sub_8004290c
HELD = 0x8001A8F0                                  # where pause_menu asks what is held, for the cell's readout: the word just read, still down
MODEL = GP + 0x1C                                  # the turning model's words, KFMenuModel's window
FRAME_END = 0x800270F8                             # whose picture is kept, and nothing sent
BOXES = {0x8002090C: "probe", 0x8002098C: "no_card", 0x80020A84: "failed", 0x80020B7C: "unformatted", 0x80020C74: "full",
         0x80020D6C: "saving", 0x80020DEC: "loading", 0x80020E6C: "load_failed", 0x8001FE9C: "required", 0x8001FF94: "vacant"}      # who writes each of the card's boxes
ANSWERS = ((0x8001E710, 0x8001EA34), (0x800203C8, 0x80020560), (0x8001FA60, 0x8001FE9C))      # menu_load, save_to_slot and the title's, whose boxes stay until a button
GUIDE_TABLE = 0x80081780                           # what the guide tells of each thing, which the sage raises
PRIM, READING = GP + 0x160, GP + 0x1C              # the primitive in hand, and whether a read is under way
SCRATCH, BUFFER = 0x801F7000, 0x801F0000
SEQ_VOLUME, SOUND_PLAY = 0x800677E8, 0x80015790
MENU_LOAD = 0x8001E710
NAMES = {0x8001A774: "pause", 0x80021114: "shop", 0x80021AAC: "sage", 0x80021D94: "smith", 0x8002200C: "inn"}      # pause_menu, menu_shop, sage_choose, smith_choose, menu_inn
MENU_SAVE, ANY_BUTTON, STORE_IMAGE = 0x8002008C, 0x80027A70, 0x80079E2C      # menu_save, the wait for a button, and the header's icon out of VRAM
SET_ASIDE, PANEL_COLOURS = 0x80027198, 0x8001F274
TITLE_SCREEN, OVERLAY_ARG2, RES_WAIT = 0x8001FA60, 0x800102FA, 0x80019AB4      # read_overlay_arg2 and the byte it reads: the title menu's choice
OPTIONS, OPTIONS_SIZE = 0x801B25DB, 10             # the two volumes, OPTION 2's, the brightness, the two schemes, the boxes
CURSORS, SELL_CURSOR, SHOP0 = GP + 0x18, GP + 0x89, 0x80080718
UP, DOWN, LEFT, RIGHT, TRIANGLE, SELECT, START, L1, R1 = 0x1000, 0x4000, 0x8000, 0x2000, 0x10, 0x100, 0x800, 4, 8
EATEN = 9                                          # item_consume's own, player.gd's to play
PULSES = GP + 0x4C                                 # the chosen row's pulse, the second's, and 0 when the choice has just moved
MOST = 60                                          # the words before it is time to go
WAIT, DRAIN, MODEL_BEGIN = 0x80027A40, 0x800279D8, 0x80027BB4      # pad_wait_release and pad_drain_press, let run in a menu paced by blanks, and sub_80027bb4


def kept(cpu):
    """What a menu may leave that no other comparison holds."""
    return {"options": [cpu.rd(OPTIONS + i, 1) for i in range(OPTIONS_SIZE)],
            "bind": [cpu.rd(P.BINDINGS + 2 * i, 2) for i in range(14)],
            "cursors": [cpu.rd(CURSORS + i, 1) for i in range(4)] + [cpu.rd(SELL_CURSOR, 1)],
            "guide": bytes(cpu.rd(GUIDE_TABLE + i, 1) for i in range(150)).hex(),
            "shop": bytes(cpu.rd(SHOP0 + i, 1) for i in range(150)).hex()}


def picture(cpu):
    """The sprites and quads of the frame just built, a line each."""
    out = []
    for d, p in mipsrun.two_d(gpuframe.frame(cpu.ram, cpu.ram[mipsrun.DRAW_BUFFER & 0x1FFFFF])):
        if p["kind"] == "sprite":
            v = [d, p["x"], p["y"], p["w"], p["h"], p["u"], p["v"], p["clut"], p["rgb"], p["tpage"] or 0]
        else:
            v = [d, *(c for q in p["pts"] for c in q), *(c for q in p["uvs"] for c in q), p["clut"], p["tpage"], p["rgb"], int(p["semi"])]
        out.append(" ".join(map(str, v)))
    return out


def summed(lines):
    return hashlib.md5("\n".join(lines).encode()).hexdigest()[:12]


def packed(b):
    return base64.b64encode(zlib.compress(bytes(b), 9)).decode()


def _paced(cpu, st, rg, up):
    """The pad's own three routines let run -- pad_wait_release, pad_drain_press
    and pad_read_latch -- over buttons held for some blanks and let go: PadRead
    hands the word of the blank it is asked in; frame_end waits a blank,
    VSync(0) one and VSync(n) until n past the last, and pad_wait_release's own loop, which asks
    for none, until the next. Each menu's "looks": the blank, whose look it is
    (`w` the wait's, `d` the drain's, `r` the read) the word and the pulse as it stands; and its "pad", the first blank and the word of
    each from there."""
    pad, vsync, drawn = cpu.hooks[mipsrun.PAD_READ], cpu.hooks[mipsrun.VSYNC], cpu.hooks[FRAME_END]
    for a in (PAD_LATCH, WAIT, DRAIN):
        cpu.hooks.pop(a, None)
    now = {"blank": 0, "left": 0, "word": 0, "last": 0}

    def step(n):
        for _ in range(n):
            if up:
                up[-1].setdefault("pad", [now["blank"]]).append(now["word"])
            now["blank"] += 1
            if now["left"]:
                now["left"] -= 1
                continue
            c = cpu
            confirm, cancel = c.rd(GP + 0x38, 4), c.rd(GP + 0x3C, 4)
            late = len(up[-1]["looks"]) > 400 if up else True
            now["word"] = 0 if now["word"] and rg.random() < 0.7 else cancel if late else rg.choice(
                (UP, DOWN, DOWN, confirm, confirm, cancel, LEFT, RIGHT, TRIANGLE, SELECT, START, SELECT | RIGHT, START | DOWN))
            now["left"] = rg.choice((0, 1, 2, 3, 4, 7, 8, 9, 10, 12, 21))

    def asked(c):
        if not up:
            return pad(c)
        ra = c.r[31]
        if ra == HELD:
            return now["word"]
        kind = "w" if WAIT <= ra < WAIT + 0x30 else "d" if DRAIN <= ra < DRAIN + 0x68 else "r" if PAD_LATCH <= ra < PAD_LATCH + 0x34 else hex(ra)
        up[-1]["looks"].append([now["blank"], kind, now["word"], mipsrun.s32(c.rd(PULSES, 4))])
        w = now["word"]
        if kind == "w" and w:
            step(1)
        return w
    cpu.hooks[mipsrun.PAD_READ] = asked

    def waited(n):
        """VSync(0) or VSync(n), as 0x8007910c counts: at least a blank, and n from the last VSync's."""
        step(max(now["last"] + n - now["blank"], 1))
        now["last"] = now["blank"]

    def blank(c):
        vsync(c)
        if mipsrun.s32(c.r[4]) >= 0 and c.r[4] != 1:
            waited(c.r[4])
        return 0
    cpu.hooks[mipsrun.VSYNC] = blank
    cpu.hooks[FRAME_END] = lambda c: drawn(c) or waited(0) or 0
    cpu.hooks[MODEL_BEGIN] = lambda c: waited(4) or waited(4) or 0      # its last two calls, past the CD's callbacks


def title(cpu, rg, card, choice, script):
    """read_overlay_arg2 let run whole under `cpu`, as game_main calls it, over
    the `card` (memcard.Bios) and the title's `choice`; what it left comes back
    as `install` has it, once it has run, with "choice" and its "answer"."""
    st = {"menus": [], "held": [], "script": script}
    install(cpu, st, rg, card)
    cpu.hooks[RES_WAIT] = lambda c: 0
    cpu.watch[TITLE_SCREEN] = cpu.watch[MENU_SAVE]
    cpu.wr(OVERLAY_ARG2, 1, choice)
    return st["menus"]


def install(cpu, st, rg, card=None):
    """The menus' own code let run under `cpu`: each that comes up goes into
    st["menus"] as it ends, {"menu", "words", "heard",
    "pages", **kept}, and with a `card` (memcard.Bios) {"card", "event",
    "after"}: its image before and after and what _card_info brings. The words
    of st["script"] come first."""
    up = []                                        # the menu that is up: one at a time
    fdat = TArc(objload.FDAT)

    def quiet(_c):
        return 0
    for a in QUIET:
        cpu.hooks[a] = quiet
    cpu.hooks[mipsrun.CLEAR_OTAG_R] = mipsrun.clear_otag_r
    last = [[]]
    whole = os.environ.get("WF_SHOWN")             # the lines themselves, to see what differs

    turned, read_of = [], [None]                   # the turning model of the frame under way, and whose it is

    def drawn(c):
        last[0] = picture(c) + turned
        turned.clear()
        if c.rd(READING, 4) == 1:                  # the read is in by the next frame
            c.wr(READING, 4, 2)
        return 0
    cpu.hooks[FRAME_END] = drawn

    def model(c):
        """The turning model drawn: whose, where, its angles as they stand."""
        turned[:] = ["model %d %s" % (read_of[0], " ".join(str((c.rd(GP + o, 2) ^ 0x8000) - 0x8000) for o in (0x180, 0x182, 0x184, 0x188, 0x18A, 0x18C)))]
        return 0

    def begun(c):
        read_of[0] = c.rd(GP + 0x28, 1)
    cpu.hooks[MODEL_DRAW] = model
    cpu.watch[MODEL_LOAD] = begun
    cpu.hooks[READ_C] = lambda c: 1                # its sectors

    def aside(c):
        """Of sub_80027198 the music's volume as the menu comes up, for its slider and its end, and the look (panel_colours)."""
        c.wr(GP + 0x170, 1, c.rd(OPTIONS + 1, 1))
        keep, pc = list(c.r), c.pc
        c.call(PANEL_COLOURS)
        c.r[:], c.pc = keep, pc
        return 0
    cpu.hooks[SET_ASIDE] = aside
    cpu.wr(PRIM, 4, SCRATCH)
    cpu.hooks[mipsrun.VSYNC] = lambda c: c.wr(READING, 4, 0) or 0            # and what is waited for is in

    def begin(c):
        if up:
            return                                 # menu_inn from inside itself: never
        ra = c.r[31]
        up.append({"menu": NAMES[c.pc] if c.pc in NAMES else "title" if c.pc == TITLE_SCREEN else "save", "words": [], "heard": [], "pages": [], "shown": [], "looks": [],
                   "pulse": [mipsrun.s32(c.rd(PULSES + 4 * i, 4)) for i in range(3)],
                   "model": [read_of[0], bytes(c.ram[MODEL & 0x1FFFFF:][:0x178]).hex()]})
        if "styles" in st:                         # the world's frame it stands over
            up[-1]["styles"] = st.pop("styles")
        if card:
            up[-1].update(card=packed(card.image), event=card.event, lost=card.lost, boxes=[])
        c.wr(PRIM, 4, SCRATCH)
        was_sum = c.hooks.get(CHECKSUM)
        c.hooks[CHECKSUM] = lambda _c: 0           # the model's, good

        def done(c2):
            del c2.watch[ra]
            c2.hooks.pop(CHECKSUM)
            if was_sum:
                c2.hooks[CHECKSUM] = was_sum
            m = up.pop()
            m.update(kept(c2))
            if m["menu"] == "pause" and mipsrun.s32(c2.r[2]) == -2:      # QUIT GAME, its "please wait" gone by: the world goes on here
                m["quit"] = last[0] if whole else summed(last[0])
                c2.r[2] = 0xFFFFFFFF
            if m["menu"] == "title":
                m.update(choice=c2.rd(OVERLAY_ARG2, 1), answer=mipsrun.s32(c2.r[2]))
            if card:
                m["after"] = packed(card.image)
            st["menus"].append(m)
            st["held"].append("menu")
        c.watch[ra] = done
    for a in (*NAMES, MENU_SAVE) if card else NAMES:
        cpu.hooks.pop(a, None)
        cpu.watch[a] = begin

    def latch(c):
        words = up[-1]["words"]
        confirm, cancel = c.rd(GP + 0x38, 4), c.rd(GP + 0x3C, 4)
        if st.get("script"):
            w = st["script"].pop(0)
            w = {"confirm": confirm, "cancel": cancel}.get(w, w)
        elif len(words) >= MOST:
            w = cancel
        else:
            w = rg.choice((UP, DOWN, DOWN, DOWN, confirm, confirm, confirm, confirm, cancel, LEFT, RIGHT, TRIANGLE,
                           rg.choice((SELECT, START, rg.choice((SELECT, START)) | rg.choice((1, 2, 4, 8, 0x10, 0x80)),      # the thing turned and moved by hand
                                      L1 | R1, L1, R1, 0x40 | 0x20, rg.randrange(0x10000))), 0))
        words.append(w)
        up[-1]["shown"].append(last[0] if whole else summed(last[0]))
        return w
    cpu.hooks[PAD_LATCH] = latch
    pad = cpu.hooks[mipsrun.PAD_READ]
    if st.get("pace"):
        _paced(cpu, st, rg, up)
    if not st.get("pace"):
        cpu.hooks[mipsrun.PAD_READ] = lambda c: up[-1]["words"][-1] if up and c.r[31] == HELD else pad(c)

    def heard(what):
        if up:
            up[-1]["heard"].append(what)
    cpu.hooks[UI_SOUND] = lambda c: heard(c.r[4]) if c.r[4] != EATEN else None
    cpu.hooks[SOUND_PLAY] = lambda c: heard(["play", c.r[4], c.r[5], c.r[6], c.r[7], c.rd(OPTIONS, 1)]) or 0
    cpu.hooks[SEQ_VOLUME] = lambda c: heard(["music", mipsrun.s32(c.r[5]), mipsrun.s32(c.r[6])]) or 0

    def read(c):
        if up and c.r[4] in (6, 8) and c.r[31] != MODEL_LOAD + 0x20:                # ITEM.T: a description, a map, a paper; STALK.T: a line said before
            up[-1]["pages"].append([c.r[4], c.r[5]])
        c.wr(READING, 4, 0)
        return 0x2000
    cpu.hooks[READ_A] = read
    cpu.hooks[GET_BUFFER] = lambda c: BUFFER

    def away(what):
        def run(_c):
            heard(what)
            return 0xFFFFFFFF
        return run
    if not card:
        cpu.hooks[MENU_LOAD] = away("load")
    else:
        def says(name):
            return lambda c: up[-1]["boxes"].append(name if name != "load_failed" else "load_failed %d" % c.r[5])
        cpu.watch.update({a: says(name) for a, name in BOXES.items()})
        rect = memcard.head_rects()              # a save point may come up in a load too

        def button(c):
            if not any(lo <= c.r[31] < hi for lo, hi in ANSWERS):      # a view's, whose latch has read that very press
                return up[-1]["words"][-1]
            up[-1]["words"].append(rg.choice((UP, DOWN, TRIANGLE, 0x20, 0x40, START)))
            up[-1]["shown"].append(last[0] if whole else summed(last[0]))
            return up[-1]["words"][-1]

        def store(c):
            memcard.put(c, c.r[5], rect(*(c.rd(c.r[4] + 2 * i, 2) for i in range(4))))
            return 0
        cpu.hooks[ANY_BUTTON], cpu.hooks[STORE_IMAGE] = button, store

    def equipped(c):
        """equip_weapon's own reads: a bow's model where it is read to."""
        weapon, ra = c.r[4], c.r[31]

        def done(c2):
            del c2.watch[ra]
            if weapon in P.BOWS:
                keep, pc = list(c2.r), c2.pc
                buf = c2.rd(0x801B2598, 4)
                raw = fdat.raw(0x62 + weapon)
                c2.ram[buf & 0x1FFFFF:(buf & 0x1FFFFF) + len(raw)] = raw
                c2.r[29] -= 0x800
                c2.call(P.MODEL_INSTALL, 0x20, buf)
                c2.r[:], c2.pc = keep, pc
        c.watch[ra] = done
    cpu.watch[P.EQUIP_WEAPON] = equipped
    for a in P.WEAPON_STANDS:
        if a != P.MODEL_INSTALL:
            cpu.hooks.setdefault(a, quiet)
