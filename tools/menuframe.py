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

Stood in for: the drawing, the reads off the disc, the pad's waits, the
turning model; and LOAD, the save's menu and QUIT GAME, which answer as if
cancelled as they come up -- the card and the way out are not a frame's.
"""
import mipsrun
import playframe as P
from tarc import TArc
import objload

GP = mipsrun.GP
PAD_LATCH, READ_A, GET_BUFFER, UI_SOUND = 0x800279A4, 0x80019CC4, 0x800194F0, 0x8002792C
# pad_wait_release, pad_drain_press, frame_begin, frame_end; the pages, the
# panel, the prompt's answers, the values, the plates, the labels, the frame
# and the primitives under them; the box; the model's read, its frame, its callbacks and its
# end; read_entry_c, menu_read_wait, the upload, free_resource, ClearImage;
# sub_80027198 and sub_80027310, the screen kept and put back
QUIET = (0x80027A40, 0x800279D8, 0x80026FE4, 0x800270F8, 0x800252F4, 0x800227EC, 0x80023300, 0x80023CE8, 0x80023FD4,
         0x800246BC, 0x80024A78, 0x80025468, 0x80025B24, 0x80025DB8, 0x80025E80, 0x80025F38, 0x800261DC, 0x8002636C,
         0x80026570, 0x800269C0, 0x80026ACC, 0x80027414, 0x80027494, 0x80027530, 0x80027560, 0x80027610, 0x8001BD48,
         0x8001EB3C, 0x80027AC0, 0x80025BE8, 0x80027BB4, 0x80027C8C, 0x80027D88, 0x80027E60, 0x80043B38, 0x80019518,
         0x80079D34, 0x80027198, 0x80027310)
PRIM, READING = GP + 0x160, GP + 0x1C              # the primitive in hand, and whether a read is under way
SCRATCH, BUFFER = 0x801F7000, 0x801F0000
SEQ_VOLUME, SOUND_PLAY = 0x800677E8, 0x80015790
MENU_LOAD, MENU_QUIT = 0x8001E710, 0x8001F8B4
NAMES = {0x8001A774: "pause", 0x80021114: "shop", 0x80021AAC: "sage", 0x80021D94: "smith", 0x8002200C: "inn"}      # pause_menu, menu_shop, sage_choose, smith_choose, menu_inn
OPTIONS, OPTIONS_SIZE = 0x801B25DB, 10             # the two volumes, OPTION 2's, the brightness, the two schemes, the boxes
CURSORS, SELL_CURSOR, SHOP0 = GP + 0x18, GP + 0x89, 0x80080718
UP, DOWN, LEFT, RIGHT, TRIANGLE, SELECT, START, L1, R1 = 0x1000, 0x4000, 0x8000, 0x2000, 0x10, 0x100, 0x800, 4, 8
EATEN = 9                                          # item_consume's own, player.gd's to play
MOST = 60                                          # the words before it is time to go


def kept(cpu):
    """What a menu may leave that no other comparison holds."""
    return {"options": [cpu.rd(OPTIONS + i, 1) for i in range(OPTIONS_SIZE)],
            "bind": [cpu.rd(P.BINDINGS + 2 * i, 2) for i in range(14)],
            "cursors": [cpu.rd(CURSORS + i, 1) for i in range(4)] + [cpu.rd(SELL_CURSOR, 1)],
            "shop": bytes(cpu.rd(SHOP0 + i, 1) for i in range(150)).hex()}


def install(cpu, st, rg):
    """The menus' own code let run under `cpu`: each that comes up goes into
    st["menus"] as it ends, {"menu", "words", "heard",
    "pages", **kept}."""
    up = []                                        # the menu that is up: one at a time
    fdat = TArc(objload.FDAT)

    def quiet(_c):
        return 0
    for a in QUIET:
        cpu.hooks[a] = quiet
    cpu.wr(PRIM, 4, SCRATCH)
    cpu.hooks[mipsrun.VSYNC] = lambda c: c.wr(READING, 4, 0) or 0            # and what is waited for is in

    def begin(c):
        if up:
            return                                 # menu_inn from inside itself: never
        ra = c.r[31]
        up.append({"menu": NAMES[c.pc], "words": [], "heard": [], "pages": []})
        c.wr(PRIM, 4, SCRATCH)

        def done(c2):
            del c2.watch[ra]
            m = up.pop()
            m.update(kept(c2))
            st["menus"].append(m)
            st["held"].append("menu")
        c.watch[ra] = done
    for a in NAMES:
        cpu.hooks.pop(a, None)
        cpu.watch[a] = begin

    def latch(c):
        words = up[-1]["words"]
        confirm, cancel = c.rd(GP + 0x38, 4), c.rd(GP + 0x3C, 4)
        if len(words) >= MOST:
            w = cancel
        else:
            w = rg.choice((UP, DOWN, DOWN, DOWN, confirm, confirm, confirm, confirm, cancel, LEFT, RIGHT, TRIANGLE,
                           rg.choice((SELECT, START, L1 | R1, L1, R1, 0x40 | 0x20, rg.randrange(0x10000))), 0))
        words.append(w)
        return w
    cpu.hooks[PAD_LATCH] = latch

    def heard(what):
        if up:
            up[-1]["heard"].append(what)
    cpu.hooks[UI_SOUND] = lambda c: heard(c.r[4]) if c.r[4] != EATEN else None
    cpu.hooks[SOUND_PLAY] = lambda c: heard(["play", c.r[4], c.r[5], c.r[6], c.r[7], c.rd(OPTIONS, 1)]) or 0
    cpu.hooks[SEQ_VOLUME] = lambda c: heard(["music", mipsrun.s32(c.r[5]), mipsrun.s32(c.r[6])]) or 0

    def read(c):
        if up and c.r[4] in (6, 8):                # ITEM.T: a description, a map, a paper; STALK.T: a line said before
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
    cpu.hooks[MENU_LOAD], cpu.hooks[MENU_QUIT] = away("load"), away("quit")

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
