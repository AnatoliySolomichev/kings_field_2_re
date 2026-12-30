#!/usr/bin/env python3
"""The memory card, and the saves King's Field II keeps on it.

    python3 tools/memcard.py               every save on the emulator's cards
    python3 tools/memcard.py 3             slot 3's fields
    python3 tools/memcard.py --check       the reading against the game's own
                                           save_restore and save_serialise

**How the game finds a save.** `0x8002860c`, which the load screen calls with
the slot the player picked, builds a name out of `bu00:` (`0x80011758`),
`BASLUS-00255` (`0x80081818`) and the slot's digit (`slot + 0x30`), opens it
through the BIOS, reads **0x6000 bytes** -- three of the card's 8 KB blocks --
and believes them only if `0x80028c74`, the sum of the 0x5c00 bytes from
`+0x400`, equals the word at `+0x200`. Then `save_restore` (`0x8005ffd0`) is
handed `+0x400`. The writer, `0x80028750`, does the same backwards: it zeroes
the 0x6000 bytes, `save_serialise`s into `+0x400`, sums them, and copies over
the first 0x280 a header built on its own stack -- `SC`, `0x13` (an icon of
three frames), 3 (blocks), the title in Shift-JIS from `0x80081828` with the
slot, the experience and the level put in by `0x80028b70`, the icon's palette
and frames stored out of VRAM -- with the sum at `+0x200`. So `+0x204..+0x280`
is whatever that stack held, and means nothing.

**The card itself is the console's**, not the game's: 16 blocks of 8 KB, the
first a directory of 128-byte frames, each naming a file's first block (state
`0x51`, then `0x52` and `0x53` down the chain, the next block at `+8`, the name
at `+0xa`). The BIOS reads it for the game; this reads it the same way.

**What `save_restore` puts where** is below, read off its 524 instructions:
57 fields one at a time and ten blocks copied whole. The level's five bytes
come first, and the level the game loads is their *first* byte, copied to
`current_level` and `0x8018fada` -- the block is not re-read for it. Of the
ten blocks, four were not named until this was written:

    0x80198588  0x3c0  the table build_seq_index fills at boot
    0x801b56cc  0x280  map_mark_seen's bits: 20 bytes, 160 of the map's
                       rectangles, for each of 32 maps
    0x80081780  0x96   150 bytes, one an item id, initialised in GAME.EXE
    0x80080718  0x96   150 more, the same

and the spells are not a block but **byte 0 of each of spell_table's 96
records**, 24 bytes apart.

**Checked**, both ways round, by running the game's own code (tools/mipsrun.py)
over a snapshot's RAM: `save_restore` handed each save on the cards and
twenty buffers of random bytes -- where a misplaced field cannot hide behind a
zero -- writes exactly the bytes this table says, where it says; and
`save_serialise` over every snapshot in `out/snap` builds exactly the buffer
this table builds from the same RAM. `--check` prints the counts.
"""
import json
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
CARDS = [os.path.join(ROOT, "emu", "memcard1.mcd"), os.path.join(ROOT, "emu", "memcard2.mcd")]

CARD_SIZE = 0x20000
BLOCK = 0x2000
FRAME = 0x80
FIRST, MIDDLE, LAST = 0x51, 0x52, 0x53          # a directory frame's state
NAME = b"BASLUS-00255"                          # 0x80081818, then the slot's digit
FILE_SIZE = 0x6000                              # what 0x8002860c reads
SUM_AT = 0x200                                  # the word 0x80028c74's sum is held to
DATA_AT = 0x400                                 # what save_restore is handed
SUMMED = 0x5C00                                 # 0x80028c74's count
USED = 0x5ACE                                   # the last byte save_restore reads, + 1

SAVE_RESTORE = 0x8005FFD0
SAVE_SERIALISE = 0x8005F7BC
CURRENT_LEVEL, LEVEL_COPY = 0x8018FAD9, 0x8018FADA

# save_restore, one field at a time: (save offset, bytes, address, name).
# Runs of halves and bytes it moves one by one into consecutive addresses are
# one entry here; the loop of five that writes 0x801b2520 and 0x801b2512
# downwards is two.
FIELDS = [
    (0x0000, 5, 0x8018FAD8, "current_level_block"),
    (0x5694, 4, 0x801B25F0, "player_pos"),
    (0x5698, 4, 0x801B25F4, "player_y"),
    (0x569C, 4, 0x801B25F8, "player_pos+8"),
    (0x56A0, 4, 0x801B25FC, "player_pos+0xc"),
    (0x56A4, 4, 0x801B2610, "player_pitch, and the facing beside it"),
    (0x56A8, 4, 0x801B2614, "0x801b2614"),
    (0x56AC, 4, 0x801B2588, "play_minutes"),
    (0x56B0, 4, 0x801B24E4, "player_exp"),
    (0x56B4, 4, 0x801B24E8, "player_exp_next"),
    (0x56B8, 4, 0x801B2534, "player_gold"),
    (0x56BC, 4, 0x801B24EC, "0x801b24ec"),
    (0x56C0, 2, 0x801B2644, "0x801b2644"),
    (0x56C2, 2, 0x801B24FA, "player_hp_max"),
    (0x56C4, 2, 0x801B24FC, "player_hp"),
    (0x56C6, 2, 0x801B24FE, "player_mp_max"),
    (0x56C8, 2, 0x801B2500, "player_mp"),
    (0x56CA, 2, 0x801B2516, "player_stat_36"),
    (0x56CC, 10, 0x801B2518, "the five skills, 0x801b2518..0x801b2520"),
    (0x56D6, 2, 0x801B2522, "0x801b2522"),
    (0x56D8, 2, 0x801B2530, "0x801b2530"),
    (0x56DA, 2, 0x801B2508, "strong_blows"),
    (0x56DC, 10, 0x801B250A, "0x801b250a..0x801b2512"),
    (0x56E6, 2, 0x801B2514, "0x801b2514"),
    (0x56E8, 2, 0x801B255C, "poison_frames"),
    (0x56EA, 28, 0x801B255E, "the curse and the timers, 0x801b255e..0x801b2578"),
    (0x5706, 1, 0x801B24F0, "player_level"),
    (0x5707, 1, 0x801B24F1, "0x801b24f1"),
    (0x5708, 7, 0x801B25D4, "what is worn, 0x801b25d4..0x801b25da"),
    (0x570F, 3, 0x801B25AB, "the spells in hand and the button's thing"),
    (0x5712, 1, 0x801B25AF, "equipped_weapon"),
    (0x5713, 10, 0x801B25DB, "0x801b25db..0x801b25e4, hud_style and compass_style among them"),
]

# ...and the blocks it copies whole: (save offset, bytes, address, stride, name).
BLOCKS = [
    (0x0008, 0x100, 0x801BA988, 1, "story_flags"),
    (0x0108, 0x5000, 0x801BAA88, 1, "level_state"),
    (0x5108, 0x40, 0x801BFA88, 1, "level_state_index"),
    (0x5148, 0x3C0, 0x80198588, 1, "build_seq_index's table"),
    (0x5508, 0x12C, 0x800C85E8, 1, "inventory_a and inventory_b"),
    (0x5634, 0x60, 0x801B77EC, 24, "spell_table's byte 0, one a spell"),
    (0x571E, 0x280, 0x801B56CC, 1, "map_mark_seen's bits, 20 bytes a map"),
    (0x599E, 0x96, 0x80081780, 1, "150 bytes, one an item id"),
    (0x5A34, 0x96, 0x80080718, 1, "150 more"),
    (0x5ACA, 4, 0x8009C22C, 1, "four bytes"),
]


# --- the card ---------------------------------------------------------------

def directory(card):
    """[(frame, state, size, next block, name)] for every frame in use."""
    out = []
    for i in range(1, 16):
        f = card[i * FRAME:(i + 1) * FRAME]
        state, size, nxt = struct.unpack_from("<IIH", f, 0)
        if state & 0xF0 == 0x50:
            out.append((i, state, size, nxt, f[0xA:0xA + 21].split(b"\0")[0]))
    return out


def files(card):
    """{name: bytes} for every file, its blocks followed down the chain."""
    out = {}
    for i, state, size, _nxt, name in directory(card):
        if state != FIRST:
            continue
        data, b, seen = b"", i - 1, set()
        while b not in seen and 0 <= b < 15:
            seen.add(b)
            data += card[(b + 1) * BLOCK:(b + 2) * BLOCK]
            b = struct.unpack_from("<H", card, (b + 1) * FRAME + 8)[0]
        out[name.decode("ascii", "replace")] = data[:size]
    return out


class Bios:
    """The BIOS's file calls over a card's image, for the game's own code
    under tools/mipsrun.py: open, close, read, write, erase, format, firstfile
    and nextfile, _card_info's answer (`event`, card_event_wait's), and the
    library's string routines beside them, which are the BIOS's too. A file
    made takes the first free blocks in the directory's order, chained; a
    formatted card with no block free still makes card_state's TEMP, as the
    recorded save over a full one has it (20261111-190512, frame 40947). `takes` is told how many vertical blanks a
    call stands: the BIOS has a frame of a card, 128 bytes, read or written in
    two, and its files' calls look at the directory (clocked in the emulator over
    three of the recorded saves and loads, 2026-12-30). The 0x6000 bytes of a file
    are the menus' heap's, taken and given back with the program's own calls by
    `runs`, or at `buffer` where nothing else of that heap is looked at."""

    def __init__(self, cpu, image, event=0, buffer=0x801F0000, takes=lambda blanks: None, runs=None):
        self.image, self.event, self.at, self.fds, self.lost, self.made = bytearray(image), event, 0, {}, 0, False
        self.buffer, self.takes, self.runs = buffer, takes, runs
        for a, fn in ((0x80028034, self.start), (0x80028090, self.over), (0x80028C98, self.wait), (0x80028D0C, lambda c: 0), (0x80061BE4, lambda c: 0),
                      (0x80079600, self.first), (0x80079570, self.next), (0x800795E0, self.open), (0x80079320, lambda c: 0),
                      (0x80079590, self.read), (0x80079330, self.write), (0x80079350, self.erase), (0x80079370, self.format),
                      (0x80079650, self.memset), (0x80079660, self.strcat), (0x800796A0, self.strcpy),
                      (0x800796B0, self.strncmp), (0x800796D0, self.atoi)):
            cpu.hooks[a] = fn

    def start(self, c):
        self.takes(147)
        c.wr(c.r[28] + 0x1B4, 4, self.runs(0x800194F0, 0x6000) if self.runs else self.buffer)
        return 0

    def over(self, c):
        if self.runs:
            self.runs(0x80019518, c.rd(c.r[28] + 0x1B4, 4))      # free_resource
        return 0

    def wait(self, _c):
        self.takes(1)
        return self.event

    def erase(self, _c):
        self.takes(8 if self.made else 4)
        return 1

    def formatted(self):
        return self.image[:2] == b"MC"

    def _heads(self):
        return [d for d in directory(self.image) if d[1] == FIRST] if self.formatted() else []

    def _chain(self, i):
        out = []
        while 1 <= i < 16 and i not in out:
            out.append(i)
            i = struct.unpack_from("<H", self.image, i * FRAME + 8)[0] + 1
        return out

    def first(self, c):
        self.takes(2)
        self.at = 0
        return self.next(c, c.r[5])

    def next(self, c, to=None):
        to, heads = c.r[4] if to is None else to, self._heads()
        if self.at >= len(heads):
            return 0
        i, _state, size, _next, name = heads[self.at]
        self.at += 1
        put(c, to, name[:20].ljust(20, b"\0") + struct.pack("<IIII", 0x50, size, 0, i) + bytes(4))
        return to

    def open(self, c):
        name, mode = text(c, c.r[4]).removeprefix(b"bu00:"), c.r[5]
        have = next((h for h in self._heads() if h[4] == name), None)
        if mode & 0x200:
            blocks = mode >> 16
            free = [i for i in range(1, 16) if struct.unpack_from("<I", self.image, i * FRAME)[0] & 0xF0 == 0xA0]
            self.made = self.formatted() and not have and len(free) >= blocks
            self.takes(8 if self.made else 2)
            if not self.made:
                return 0xFFFFFFFF
            for k, i in enumerate(free[:blocks]):
                state = FIRST if k == 0 else LAST if k == blocks - 1 else MIDDLE
                f = struct.pack("<IIH", state, blocks * BLOCK if k == 0 else 0, free[k + 1] - 1 if k < blocks - 1 else 0xFFFF)
                self._frame(i, f + (name if k == 0 else b""))
                self.image[i * BLOCK:(i + 1) * BLOCK] = bytes(BLOCK)
            return 2
        self.takes(2)
        if have is None:
            return 0xFFFFFFFF
        self.fds[3] = have
        return 3

    def _frame(self, i, f):
        f = f.ljust(FRAME - 1, b"\0")
        x = 0
        for b in f:
            x ^= b
        self.image[i * FRAME:(i + 1) * FRAME] = f + bytes([x])

    def read(self, c):
        self.takes(2 * c.r[6] // FRAME)
        i, _state, size, _next, _name = self.fds[c.r[4]]
        data = b"".join(self.image[b * BLOCK:(b + 1) * BLOCK] for b in self._chain(i))[:size][:c.r[6]]
        put(c, c.r[5], data)
        return len(data)

    def write(self, c):
        self.takes(2 * c.r[6] // FRAME + 6)
        if self.lost:                              # a write a bad card spoils, or refuses
            self.lost -= 1
            if self.lost % 2 == 0:
                return 0xFFFFFFFF
            c.ram[(c.r[5] + 0x500) & 0x1FFFFF] ^= 1      # put right by the next try, which builds it anew
        n, blocks = c.r[6], self._chain(self.fds[c.r[4]][0])
        if len(blocks) * BLOCK < n:
            return 0xFFFFFFFF
        a = c.r[5] & 0x1FFFFF
        data = bytes(c.ram[a:a + n])
        for k in range((n + BLOCK - 1) // BLOCK):
            self.image[blocks[k] * BLOCK:(blocks[k] + 1) * BLOCK] = data[k * BLOCK:(k + 1) * BLOCK].ljust(BLOCK, b"\0")
        return n

    def format(self, _c):
        self.image[:] = blank()
        return 1

    def memset(self, c):
        put(c, c.r[4], bytes([c.r[5] & 0xFF]) * c.r[6])
        return c.r[4]

    def strcat(self, c):
        put(c, c.r[4] + len(text(c, c.r[4])), text(c, c.r[5]) + b"\0")
        return c.r[4]

    def strcpy(self, c):
        put(c, c.r[4], text(c, c.r[5]) + b"\0")
        return c.r[4]

    def strncmp(self, c):
        return int(text(c, c.r[4])[:c.r[6]] != text(c, c.r[5])[:c.r[6]])

    def atoi(self, c):
        s = text(c, c.r[4])
        return int(s) if s.isdigit() else 0


def text(c, a):
    s = bytearray()
    while c.rd(a + len(s), 1):
        s.append(c.rd(a + len(s), 1))
    return bytes(s)


def put(c, a, b):
    a &= 0x1FFFFF
    c.ram[a:a + len(b)] = b


def blank():
    """A card as the BIOS formats it (godot/card.gd blank)."""
    c = bytearray(CARD_SIZE)
    for f, head in [(0, b"MC"), (63, b"MC")] + [(f, struct.pack("<IIH", 0xA0, 0, 0xFFFF)) for f in range(1, 16)] \
            + [(f, struct.pack("<IIH", 0xFFFFFFFF, 0, 0xFFFF)) for f in range(16, 36)]:
        x = 0
        for b in head:
            x ^= b
        c[f * FRAME:(f + 1) * FRAME] = head.ljust(FRAME - 1, b"\0") + bytes([x])
    return c


def saves(paths=None):
    """[(card path, slot, the file's 0x6000 bytes)], the slots as the game
    names them."""
    out = []
    for path in paths or CARDS:
        if not os.path.exists(path):
            continue
        card = open(path, "rb").read()
        if len(card) != CARD_SIZE or card[:2] != b"MC":
            continue
        for name, data in sorted(files(card).items()):
            tail = name[len(NAME):]
            if name.startswith(NAME.decode()) and len(tail) == 1 and tail.isdigit():
                out.append((path, int(tail), data))
    return out


def checksum(f):
    """0x80028c74: the sum of the 0x5c00 bytes from +0x400."""
    return sum(f[DATA_AT:DATA_AT + SUMMED]) & 0xFFFFFFFF


def valid(f):
    return len(f) >= FILE_SIZE and checksum(f) == struct.unpack_from("<I", f, SUM_AT)[0]


def title(f):
    """The header's title, the Shift-JIS turned into plain text."""
    s = f[4:0x44].split(b"\0")[0].decode("shift_jis", "replace")
    out = []
    for ch in s:
        c = ord(ch)
        if 0xFF01 <= c <= 0xFF5E:
            out.append(chr(c - 0xFEE0))
        elif ch == "　":
            out.append(" ")
        else:
            out.append({"’": "'", "−": "-"}.get(ch, ch))
    return " ".join("".join(out).split())


# --- the fields ---------------------------------------------------------------

def restore(buf):
    """{address: byte}: what save_restore writes, handed `buf` (the file from
    +0x400)."""
    out = {}
    for off, n, addr, _name in FIELDS:
        for k in range(n):
            out[addr + k] = buf[off + k]
    out[CURRENT_LEVEL] = out[LEVEL_COPY] = buf[0]
    for off, n, addr, stride, _name in BLOCKS:
        for k in range(n):
            out[addr + k * stride] = buf[off + k]
    return out


def serialise(rd):
    """save_serialise's buffer, 0x5c00 bytes, from `rd(address) -> byte`."""
    buf = bytearray(SUMMED)
    for off, n, addr, _name in FIELDS:
        for k in range(n):
            buf[off + k] = rd(addr + k)
    for off, n, addr, stride, _name in BLOCKS:
        for k in range(n):
            buf[off + k] = rd(addr + k * stride)
    return bytes(buf)


def fields(buf):
    """The save as names and numbers, for reading."""
    def u(off, n, signed=False):
        return int.from_bytes(buf[off:off + n], "little", signed=signed)
    face = u(0x56A4, 4)
    idx = struct.unpack_from("<32H", buf, 0x5108)
    return {
        "level": buf[0], "block": list(buf[0:5]),
        "pos": [u(0x5694, 4, True), u(0x5698, 4, True), u(0x569C, 4, True)],
        "pitch": face & 0xFFFF, "facing": face >> 16,
        "minutes": u(0x56AC, 4), "exp": u(0x56B0, 4), "exp_next": u(0x56B4, 4),
        "gold": u(0x56B8, 4), "level_of_player": buf[0x5706],
        "hp": [u(0x56C4, 2), u(0x56C2, 2)], "mp": [u(0x56C8, 2), u(0x56C6, 2)],
        "stat36": u(0x56CA, 2),
        "skills": [u(0x56CC + 2 * k, 2) for k in range(5)],
        "worn": list(buf[0x5708:0x570F]), "weapon": buf[0x5712],
        "spell_a": buf[0x570F], "spell_b": buf[0x5710], "item_b": buf[0x5711],
        "inventory": {k: buf[0x5508 + k] for k in range(150) if buf[0x5508 + k]},
        "inventory_b": {k: buf[0x559E + k] for k in range(150) if buf[0x559E + k]},
        "spells": [k for k in range(96) if buf[0x5634 + k]],
        "flags": {k: buf[8 + k] for k in range(256) if buf[8 + k]},
        "levels_kept": [k for k in range(32) if idx[k] != 0xFFFF],
    }


# --- the check --------------------------------------------------------------

BUFFER = 0x801F0000             # free RAM in a snapshot, above the overlay's end


def _snapshots():
    """The snapshots with GAME.EXE in them: the code of both routines as the
    executable has it (one taken over another program has something else
    there)."""
    import mips
    snap = os.path.join(ROOT, "out", "snap")
    if not os.path.isdir(snap):
        return []
    exe = mips.load("game")
    code = [(a, exe.bytes(a, 0x40)) for a in (SAVE_RESTORE, SAVE_SERIALISE)]
    out = []
    for f in sorted(os.listdir(snap)):
        if f.endswith(".ram"):
            ram = open(os.path.join(snap, f), "rb").read()
            if all(ram[a & 0x1FFFFF:(a & 0x1FFFFF) + len(b)] == b for a, b in code):
                out.append(os.path.join(snap, f))
    return out


def check(out=sys.stdout):
    import mipsrun
    ok = True
    found = saves()
    good = sum(1 for _p, _s, f in found if valid(f))
    print(f"  saves on the cards: {len(found)}, {good} of them with the game's "
          f"checksum right", file=out)
    ok &= good == len(found)

    snaps = _snapshots()
    if not snaps:
        print("  no snapshots in out/snap: the game's own routines not run", file=out)
        return ok
    base = open(snaps[0], "rb").read()
    rng = random.Random(0x5A7E)
    cases = [(f"slot {s}", f[DATA_AT:DATA_AT + SUMMED]) for _p, s, f in found]
    cases += [(f"random {k}", bytes(rng.randrange(256) for _ in range(SUMMED)))
              for k in range(20)]
    total = same = 0
    for label, buf in cases:
        cpu = mipsrun.CPU(base)
        for k in range(0, SUMMED, 4):
            cpu.wr(BUFFER + k, 4, int.from_bytes(buf[k:k + 4], "little"))
        got = {}
        wr = cpu.wr

        def log(a, n, v, wr=wr, got=got):
            for k in range(n):
                got[(a + k) & 0x1FFFFFFF] = (v >> (8 * k)) & 0xFF
            wr(a, n, v)
        cpu.wr = log
        cpu.call(SAVE_RESTORE, BUFFER)
        want = {a & 0x1FFFFFFF: v for a, v in restore(buf).items()}
        keys = set(want) | set(got)
        n = sum(1 for a in keys if want.get(a) == got.get(a) and a in want and a in got)
        total += len(keys)
        same += n
        if n != len(keys):
            bad = sorted(a for a in keys if want.get(a) != got.get(a))[:4]
            print(f"  {label}: {n} of {len(keys)} -- e.g. "
                  + ", ".join(f"{0x80000000 | a:#x} game {got.get(a)} here {want.get(a)}"
                              for a in bad), file=out)
            ok = False
    print(f"  save_restore, the game's, handed {len(cases)} buffers ({len(found)} "
          f"saves, {len(cases) - len(found)} random): {same} of {total} bytes "
          f"written where and as this table says", file=out)

    total = same = 0
    for path in snaps:
        ram = open(path, "rb").read()
        cpu = mipsrun.CPU(ram)
        for k in range(0, SUMMED, 4):
            cpu.wr(BUFFER + k, 4, 0)
        cpu.call(SAVE_SERIALISE, BUFFER)
        game = bytes(cpu.ram[BUFFER & 0x1FFFFF:(BUFFER & 0x1FFFFF) + SUMMED])
        mine = serialise(lambda a: ram[a & 0x1FFFFF])
        n = sum(1 for x, y in zip(game, mine) if x == y)
        total += SUMMED
        same += n
        if n != SUMMED:
            k = next(i for i in range(SUMMED) if game[i] != mine[i])
            print(f"  {os.path.basename(path)}: {n} of {SUMMED}, first at +{k:#x}", file=out)
            ok = False
    print(f"  save_serialise, the game's, over {len(snaps)} snapshots: {same} of "
          f"{total} bytes as this table builds them", file=out)
    return ok


# What save_write_slot (0x80028750) lays over the front of a file besides its
# numbers: the title it copies from 0x80081828 into the header's +4, and the
# slot's icon -- StoreImage's rects, the palette row (0x50, 0x1ec + slot) and
# three 16x16 frames at x 0x324, 0x328 and 0x32c, y 0x120 + 16 * slot -- which
# entry 96 of FDAT.T puts into VRAM at game start (tools/rtim.py): all five
# saves on the emulator's card carry exactly that.
TITLE = 0x80081828
HEAD_TITLE = 0x40                # the header's title, +4..+0x43
HEAD_SLOTS = 16                  # the slots a digit after BASLUS-00255 can name
ICON = 0x20 + 3 * 0x80           # a slot's palette and three frames


def head_rects():
    """What StoreImage reads for a header out of VRAM: rect(x, y, w, h) -> bytes."""
    import rtim
    v = rtim.vram(rtim.RESIDENT, rtim.FDAT)

    def rect(x, y, w, h):
        b = b""
        for r in range(h):
            o = (((y + r) % rtim.VH) * rtim.VW + x) * 2
            b += bytes(v[o:o + w * 2])
        return b
    return rect


def export_head(out_dir):
    """savehead.bin -- the title as GAME.EXE has it, to its NUL and then
    zeroes, 0x40 bytes; then for each slot 0..15 its palette and frames as
    save_write_slot's StoreImage reads them, 0x1a0 bytes a slot -- for
    godot/card.gd's header. Out of the disc, as the export finds it."""
    import mips
    t = bytes(mips.load("game").bytes(TITLE, HEAD_TITLE)).split(b"\0")[0][:HEAD_TITLE - 1]
    out = bytearray(t + bytes(HEAD_TITLE - len(t)))
    rect = head_rects()
    for s in range(HEAD_SLOTS):
        out += rect(0x50, 0x1EC + s, 0x10, 1)
        for k in range(3):
            out += rect(0x324 + 4 * k, 0x120 + 16 * s, 4, 16)
    path = os.path.join(out_dir, "savehead.bin")
    with open(path, "wb") as fh:
        fh.write(out)
    return path


def export(out_dir):
    """cards.json -- the emulator's card files, by absolute path, which the
    port reads at the title (godot/card.gd) -- and savecheck.json, what this
    makes of them and its table, for godot/selftest.gd to hold the port's
    reading to; and savehead.bin (export_head), what the port writes a save
    with."""
    try:
        export_head(out_dir)
    except Exception as e:                    # no disc extracted: the port writes no save
        print(f"the save's header skipped: {e}")
    cards = [os.path.abspath(p) for p in CARDS]
    with open(os.path.join(out_dir, "cards.json"), "w") as fh:
        json.dump({"cards": cards}, fh, indent=1)
    rows = [{"path": os.path.abspath(p), "slot": s, "title": title(f), "sum": checksum(f),
             "valid": valid(f), "level": f[DATA_AT], "pos": fields(f[DATA_AT:])["pos"]}
            for p, s, f in saves()]
    path = os.path.join(out_dir, "savecheck.json")
    with open(path, "w") as fh:
        json.dump({"fields": [[o, n, a] for o, n, a, _nm in FIELDS],
                   "blocks": [[o, n, a, st] for o, n, a, st, _nm in BLOCKS],
                   "saves": rows}, fh, separators=(",", ":"))
    return path


def show(slot=None, out=sys.stdout):
    found = saves()
    if not found:
        print("no King's Field II saves on " + ", ".join(CARDS), file=out)
        return
    for path, s, f in found:
        if slot is not None and s != slot:
            continue
        buf = f[DATA_AT:]
        d = fields(buf)
        print(f"{os.path.relpath(path, ROOT)} slot {s}: {title(f)!r}"
              f"{'' if valid(f) else '  (the checksum is wrong: the game would refuse it)'}",
              file=out)
        print(f"  level {d['level']} at {d['pos']} facing {d['facing']:#x}, "
              f"{d['minutes']} minutes; HP {d['hp'][0]}/{d['hp'][1]} MP "
              f"{d['mp'][0]}/{d['mp'][1]}, level {d['level_of_player']}, "
              f"{d['exp']} exp, {d['gold']} gold", file=out)
        if slot is not None:
            for k in ("block", "pitch", "stat36", "skills", "worn", "weapon", "spell_a",
                      "spell_b", "item_b", "inventory", "inventory_b", "spells", "flags",
                      "levels_kept"):
                print(f"  {k:12s} {d[k]}", file=out)


if __name__ == "__main__":
    a = sys.argv[1:]
    if a and a[0] == "--check":
        sys.exit(0 if check() else 1)
    show(int(a[0]) if a else None)
