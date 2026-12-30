#!/usr/bin/env python3
"""A recorded playthrough gone on with by the game's own code, and the port
beside it.

    python3 tools/recorded.py                            the sessions, and how much of each level they are
    python3 tools/recorded.py --game SESSION KEY [N]     N frames of the game's own code from a keyframe on,
                                                         held to the recording
    python3 tools/recorded.py --port [SESSION[:KEY] ...] [--frames N] [--skip N] [--sample N] [--project DIR] [-j N]
                                                         the port beside them; --sample, from every N-th keyframe
    python3 tools/recorded.py --live [the same]          the port playing them by itself

Every other check of whole frames makes its own moment: a level as it comes in,
a player put down in it, buttons at random (tools/worldframe.py). A session of
emu/bp29.lua (TOOLS.md, "A playthrough") is somebody's play -- hours of it, the
pack and the story's flags and the half-dead creatures of a game under way --
and holds, every five minutes, the emulator's whole state, and for every game
frame between them the words the pad gave, the place, rand's state and a hash
of each of the game's tables.

`Play` takes a keyframe's memory and registers and runs the program on from
there with tools/mipsrun.py: game_main's own loop, its drawing but for the
walkers of the faces, its menus, its reads off the disc. At every frame_limit
the recording has a record, and what it is held to is all of it: the calls of
PadRead, rand's state, the place, the HP, and the six tables' hashes. What the
machine has not, and how it is stood in for:

* **the vertical blank.** The program runs PER instructions to a blank -- two
  cycles each, as the emulator counts them -- which is where the recording has
  the blanks fall inside a frame (the zones' clocks take the count as
  render_walk has it); a tile's walk, left out, is charged what the first of
  its kind took. At a frame's end the count is the recording's own;
* **the disc.** The image's own sectors, in the time the drive of the
  emulator they were recorded with takes for them (ANSWER, SEVENTY_FIFTH, NEAR):
  a change of level, some thirty reads long, ends at the very frame it ends at
  in the recording, or one from it where a fiftieth of a blank decided;
* **a movie**, which is nothing; the GPU, the chip and the card's BIOS calls
  (tools/memcard.py Bios over the keyframe's own card).

A sequence is a run of the loop's passes in the form of worldframe.py's, with
what the port needs to stand in the middle of a level: every table as it is,
and the save the game would write of that moment. godot/recordcheck.gd puts the
port there and holds it to every pass after. A menu that comes up in one -- a
shop's, a save's over the keyframe's own card -- is left as tools/menuframe.py
leaves its own: every word its latch gave, the picture that stood as it was
read, what it sounded, and the card after. A pass that a change of level or a
save read is inside ends one sequence, and the next begins after it; those of a
change are kept between the two, with level_load's own words, for `--live`. The
game's side of a keyframe is kept in out/recorded under a digest of the code that
made it.

`--live` gives the port none of what a pass went by but the words of the pad,
each at the vertical blank the game had it (godot/livecheck.gd): its nodes run
at their own sixty frames a second, its disc takes its own time, and its menus,
pages, flights and changes of level are gone through by itself. Every pass of a
change is held to the game's as the others are; a save read and a death to where
the player comes out of them.
"""
import argparse
import glob
import gzip
import hashlib
import json
import os
import re
import struct
import subprocess
import sys
import time
from collections import Counter
from concurrent.futures import ProcessPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import banks                                                         # noqa: E402
import build                                                         # noqa: E402
import memcard                                                       # noqa: E402
import menuframe                                                     # noqa: E402
import mipsrun                                                       # noqa: E402
import models                                                        # noqa: E402
import objectframe as O                                              # noqa: E402
import playframe as P                                                # noqa: E402
import playlog                                                       # noqa: E402
import routines as R                                                 # noqa: E402
import worldframe as W                                               # noqa: E402
import effects                                                       # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
IMAGE = os.path.join(ROOT, "emu", "kf2.img")
OUT = os.path.join(ROOT, "out", "recorded")
PROJECT = os.path.join(ROOT, "out", "godot")
GP = mipsrun.GP
PER = 282_199                        # instructions a vertical blank
# The drive the recordings were made with -- PCSX-Redux a415a98e, src/core/cdrom.cc -- in instructions: a command is
# answered in 0x400; the head goes further than NEAR sectors in four seventy-fifths of a second and nearer at once; a
# read's first sector takes one of them, its second fifteen more, and each after it half of one.
ANSWER, SEVENTY_FIFTH, NEAR = 0x400, 225_792, 16
SECTOR = 2048
FRAMES = 300                         # the passes of a sequence
LOOP, LOGIC_DONE = W.GAME_LOOP, 0x80014F94       # game_main's loop, and where it is through with the frame's logic
MAIN_RENDER = 0x80014FB0             # the loop's own render_frame returns here
FRAME_LIMIT, FRAME_VBLANKS, BLANKS, MINUTES = 0x80019614, 0x801C12EC, 0x801C12E8, W.MINUTES
RAND, SEED = R.RAND, 0x800085EC      # OpenBIOS's own place for it (emu/kfrec.lua)
CD_CONTROL, CD_READ, CD_READ_SYNC, CD_DONE = 0x80061E00, 0x80062284, 0x80062264, 0x800196E8
MASKED = 0x80079310, 0x800795C0      # EnterCriticalSection and ExitCriticalSection: no event of the drive's between them
RING_HEAD, ARCHIVES, REQUEST_WAIT = 0x801C1728, 0x801C172C, 0x80019B1C      # the last, through which everything asked of the drive goes
READ_C, READING, LEFT, INTO = 0x80027D88, GP + 0x1C, GP + 0x20, GP + 0x16C      # the menus' own reads, a sector an interrupt
RENDER_WALK, ZONE, CHANGE_STEP = 0x80040AE4, 0x1F, 0x8018FAD6      # and level_load's phase
THING_LOOKS, THINGS_DRAWN, COMING = (0x80040EE0, 0x80040FF0, 0x80041350), 0x8004154C, 3      # where model_ptr returns to in render_walk's loop over the objects, and models_keep after it; and the state of a model's block that is still being read
CHANGE = 0x8018FAD4, 0x1E            # level_load's own words: busy, the phase, the block in hand, the one pending, what the crossing shifts by, the music's fade
CONTROLLER_READ, PAGE_WAIT = 0x80031128, 0x800442E0        # where PadRead returns in player_controller, and in load_entry's wait
SPINS = PAGE_WAIT, 0x80027A54        # and in the loops that do nothing else but ask: that wait, and pad_wait_release
PLAIN_DRAW, PLAIN_DRAWN = 0x8003EEC4, 0x8003F2A4           # draw_model_plain past its pose, and past its faces
SOUND_ENDS, SENT = (0x80067718, 0x800728F0, 0x80071D5C), 0x80082E58      # SpuWrite, the chip's memory and whether a piece is sent; and the word that it is, without which no other bank is opened
QUIET = (0x80079BA0, 0x80079D34, 0x80079DC8, 0x80079E2C, 0x80079E90, 0x8007A0A4, 0x8007A104, 0x8007A178, 0x8007A274, 0x80079B04,
         0x80079500, 0x800792F0, 0x80079580, 0x80079340, 0x80061DD0,
         0x80074A34, 0x80074A64, 0x80074A94, 0x80074AC4, 0x80077C9C, 0x80043B38, 0x8004290C,
         0x800366A8, 0x80037BEC, 0x80038844, 0x80039428)      # the GPU, the events, the turning model, the faces' walkers
MODEL_PRIMS, BALL = 0x80035CA4, (0x8003C35C, 0x8003C868)      # the faces' walker again, whose packets are kept of the compass's ball alone (draw_model_cell_lit)
TABLES = [(n, a, dict(playlog.REGIONS)[n]) for n, a in (("objects", O.TABLE), ("actors", R.ACTOR_TABLE), ("effects", effects.SLOTS),
                                                        ("player", 0x801B24E4), ("state", 0x801BA984), ("grid", W.GRID))]
PLAYED = ("seed", "x", "y", "z", "facing", "hp", "level", "pstate", "player", "state", "grid", "calls")      # what a frame's record holds of the play itself
LEVEL_STATE, LEVEL_STATE_SIZE = 0x801BAA88, 0x5040      # every level's stream and the index after them
COLLIDED = 0x801E6470, 0x801E6474, 0x801E647C, 0x801E6480, 0x801E6484, 0x801E6488, 0x801E648C      # what the last question of the floor left
MESSAGES, TRAILS, SPELL_REGION = (0x801AEAD8, 0x22), (0x801E7594, 4 * 576), 0x801B09FC
ENDS = {0x8003DAEC: "capture", 0x80029188: "a level entered anew"}      # screen_capture, and level_enter_anew
MENUS = {**menuframe.NAMES, W.MENU_SAVE: "save", W.PAUSE_SCREEN: "still"}
GIVEN_UP = 0x80027A28                # pad_drain_press on its ninth look, the button still held: the pulse put back
LOADED, QUIT = -3, -2                # what pause_menu answers for LOAD and for QUIT GAME
STREAMS, FILM, MARK = 0x80061108, 0x801AAB54, 0x80019474      # str_play with its name made, its three buffers' words of model_table, and the state of a block of that heap written
PACKETS = 0x80199158, (0x8019915C, 0x1A000), (0x80199164, 0x1A000), (0x80199168, 0x34000)      # where a frame's packets go, half of it lent to the film
GRID_IN, GRID_OF = 0x80018458, 0x8018FADD      # level_load's phase 1: the other level's grid, and the player shifted onto it; and which level's lies there
WAITED = "a blank"
ON_ITS_WAY, ANOTHER = "a level on its way", "another level"      # the passes of a change of level from its shift to its end


class Over(Exception):
    """The recording ends."""


# --- the emulator's state -------------------------------------------------------

def _varint(b, i):
    v = s = 0
    while True:
        c = b[i]
        i += 1
        v |= (c & 127) << s
        s += 7
        if c < 128:
            return v, i


def _fields(b):
    """A protobuf message's fields: {number: the last value}."""
    i, out = 0, {}
    while i < len(b):
        k, i = _varint(b, i)
        kind = k & 7
        if kind == 0:
            v, i = _varint(b, i)
        elif kind == 2:
            n, i = _varint(b, i)
            v, i = b[i:i + n], i + n
        else:
            n = 4 if kind == 5 else 8
            v, i = b[i:i + n], i + n
        out[k >> 3] = v
    return out


def _words(b):
    out, i = [], 0
    while i < len(b):
        v, i = _varint(b, i)
        out.append(v & 0xFFFFFFFF)
    return out


def machine(path):
    """A CPU as PCSX-Redux's save state has it: the RAM's two megabytes, the
    scratchpad, the registers and the GTE's."""
    raw = open(path, "rb").read()                    # the first sessions' states are as the emulator gave them
    top = _fields(gzip.decompress(raw) if raw[:2] == b"\x1f\x8b" else raw)
    mem, reg = _fields(top[3]), _fields(top[4])
    cpu = mipsrun.CPU(mem[1][:0x200000])
    cpu.scratch[:] = mem[4][:0x400]
    gpr = _words(reg[1])
    cpu.r[:], cpu.lo, cpu.hi = gpr[:32], gpr[32], gpr[33]
    cpu.gd[:], cpu.gc[:], cpu.pc = _words(reg[3]), _words(reg[4]), reg[5] & 0xFFFFFFFF
    return cpu


def table_hash(ram, a, n):
    """emu/kfrec.lua's hash of n bytes."""
    h = 5381
    for w in struct.unpack_from(f"<{n // 4}I", ram, a & 0x1FFFFF):
        h = h * 33 & 0xFFFFFFFF ^ w
    return h


def sectors(lba, n):
    with open(IMAGE, "rb") as f:
        f.seek((lba - 150) * 2352)
        raw = f.read(2352 * n)
    return b"".join(raw[2352 * i + 24:2352 * i + 24 + SECTOR] for i in range(n))


def _reading(n):
    """The instructions from CdRead to the last of its n sectors."""
    return 2 * ANSWER + SEVENTY_FIFTH + (15 * SEVENTY_FIFTH + (n - 2) * SEVENTY_FIFTH // 2 if n > 1 else 0)


def _msf(cpu, p):
    return sum(((b >> 4) * 10 + (b & 15)) * k for b, k in zip(cpu.ram[p & 0x1FFFFF:(p & 0x1FFFFF) + 3], (4500, 75, 1)))


# --- the game, gone on with -----------------------------------------------------

class Play:
    """The program from keyframe `key` of session `s` on, a pass of its loop at
    a time. `held` is what each frame_limit made of the recording."""

    def __init__(self, s, key):
        self.s, self.base = s, os.path.join(playlog.RUNS, s, f"key-{key:04d}")
        k = next(t for t in playlog.keys(s) if t[0] == key)
        self.cpu = cpu = machine(self.base + (".state.gz" if os.path.exists(self.base + ".state.gz") else ".state"))
        self.frames, self.f, self.calls = playlog.frames(s), k[1] - 1, k[2]
        with open(os.path.join(playlog.RUNS, s, "pad.bin"), "rb") as f:
            raw = f.read()
        self.pads = list(struct.iter_unpack("<2I", raw[:len(raw) & ~7]))
        self._to_call(self.calls)
        self.same, self.differ, self.strays = 0, Counter(), 0
        self.last, self.tick, self.walked_at = cpu.rd(BLANKS, 4), cpu.steps + PER, 0
        self.ended = self.last                       # the count as the last frame ended
        self.passed, self.blanked = 0, cpu.steps     # the drive's clock: the instructions to the last blank, and where the program stood then
        self.busy = self.menu = self.since = None    # what the drive is at, and when it is through with it
        self.at, self.masked = 0, False              # the sector under its head
        self.spin = (0, 0, 0, 0, None)               # the last look at the pad: from where, the word, and when
        self.costs, self.stage = {}, None            # a tile's walk: [how many, their instructions]; and the step of the change of level they are of
        self.card = memcard.Bios(cpu, open(self.base + ".mc1", "rb").read(), takes=self._stands, runs=self.run)
        cpu.hooks.update({a: (lambda c: 0) for a in QUIET})
        cpu.hooks.update({RAND: self._rand, mipsrun.PAD_READ: self._pad, mipsrun.VSYNC: self._vsync, mipsrun.CLEAR_OTAG_R: mipsrun.clear_otag_r,
                          CD_CONTROL: self._control, CD_READ: self._read, CD_READ_SYNC: self._waited, READ_C: self._read_c,
                          MASKED[0]: self._mask, MASKED[1]: self._unmask,
                          SOUND_ENDS[0]: lambda c: c.r[5], SOUND_ENDS[1]: lambda c: 0, SOUND_ENDS[2]: lambda c: c.wr(SENT, 4, 1) or 1,
                          FRAME_LIMIT: self._arrive, W.STR_PLAY: self._movie,
                          W.DRAW_TILE: lambda c: self._charged(c, W.DRAW_TILE, c.ram[c.r[4] & 0x1FFFFF]),
                          W.DRAW_AT_EYE: lambda c: self._charged(c, W.DRAW_AT_EYE, 0x100)})
        cpu.watch[PLAIN_DRAW] = lambda c: setattr(c, "pc", PLAIN_DRAWN)
        cpu.watch[MODEL_PRIMS] = lambda c: None if BALL[0] <= c.r[31] < BALL[1] else setattr(c, "pc", c.r[31])
        cpu.watch[RENDER_WALK] = lambda c: setattr(self, "walked_at", c.rd(BLANKS, 4))
        head = cpu.rd(RING_HEAD, 4)                  # what the drive was at as the state was taken
        if cpu.rd(head, 1):
            self.at = _msf(cpu, head + 0x14)
            self.busy = ["read" if cpu.rd(head + 1, 1) else "seek", 0, cpu.rd(head + 0x1C, 4), cpu.rd(head + 0x20, 4)]

    # the pad: a word a call, as recorded
    def _to_call(self, n):
        self.pi = 0
        while self.pi < len(self.pads) and n >= self.pads[self.pi][1]:
            n -= self.pads[self.pi][1]
            self.pi += 1
        self.left = self.pads[self.pi][1] - n if self.pi < len(self.pads) else 0

    def _pad(self, c):
        self.calls += 1
        c.steps += 86                                # its own, stood in for: a page's wait comes out as long as the recording's
        if self.pi >= len(self.pads):
            raise Over
        w = self.pads[self.pi][0]
        self.left -= 1
        self._spun(c, w)
        if self.left == 0:
            self.pi += 1
            self.left = self.pads[self.pi][1] if self.pi < len(self.pads) else 0
        self.read(c.r[31], w)
        return w

    def _spun(self, c, w):
        """A loop that only asks for the pad, its turns gone by at once while the word stays and nothing else falls due:
        a page left standing asks some thousands of times a blank."""
        was, self.spin = self.spin, (c.r[31], w, c.steps, self.passed, self.busy)
        if c.r[31] not in SPINS or was[:2] != self.spin[:2] or was[3] != self.passed or was[4] is not self.busy or self.masked:
            return
        turn, due = c.steps - was[2], self.tick - c.steps
        if self.busy:
            due = min(due, self.busy[1] - self._now())
        n = min(self.left - 1, due // turn - 2)
        if n > 0:
            self.calls, self.left, c.steps = self.calls + n, self.left - n, c.steps + n * turn
            self.spin = (*self.spin[:2], c.steps, *self.spin[3:])

    def read(self, ra, word):
        """A word the pad gave, and who asked."""

    def _rand(self, c):
        v = (c.rd(SEED, 4) * 0x41C64E6D + 0x3039) & 0xFFFFFFFF
        c.wr(SEED, 4, v)
        return (v >> 16) & 0x7FFF

    # the vertical blanks
    def blank(self):
        """vblank_tick (0x80019570), and the drive's turn."""
        c = self.cpu
        for a in (FRAME_VBLANKS, BLANKS, BLANKS + 8):
            c.wr(a, 4, c.rd(a, 4) + 1)
        if c.rd(BLANKS, 4) % 3600 == 0:
            c.wr(MINUTES, 4, c.rd(MINUTES, 4) + 1)
        self.passed, self.blanked = self.passed + PER, c.steps
        self._drive()
        self._menu_read()

    def _stands(self, n):
        """A call of the card's BIOS, which goes by the vertical blank."""
        for _ in range(n):
            self.blank()
        self.tick = self.cpu.steps + PER

    def _vsync(self, c):
        """VSync (n): the next blank, or n from the last one waited for."""
        n = mipsrun.s32(c.r[4])
        if n < 0:
            return c.rd(BLANKS, 4)
        for _ in range(max(1, self.last + (n if n > 1 else 0) - c.rd(BLANKS, 4))):
            self.blank()
        self.last, self.tick = c.rd(BLANKS, 4), c.steps + PER
        return 0

    def until(self, ends):
        c = self.cpu
        while True:
            left = self.tick - c.steps
            if self.busy and not self.masked:
                left = min(left, self.busy[1] - self._now())
            try:
                return c.until(ends, max(1, left), WAITED)
            except mipsrun.Stop as e:
                if str(e) != WAITED:
                    raise
            self._drive()
            if c.steps >= self.tick:
                self.tick += PER
                if self.f + 1 >= len(self.frames) or c.rd(BLANKS, 4) < self.frames[self.f + 1]["vblank"]:
                    self.blank()

    def run(self, a, *args):
        """A routine of the program's own inside a call stood in for."""
        c = self.cpu
        keep, pc, hilo = list(c.r), c.pc, (c.hi, c.lo)
        c.r[29] = c.r[29] - 0x800 & ~7
        for i, v in enumerate(args):
            c.r[4 + i] = v & 0xFFFFFFFF
        c.r[31], c.pc = mipsrun.RETURN, a
        c.until(frozenset((mipsrun.RETURN,)))
        v = c.r[2]
        c.r[:], c.pc, (c.hi, c.lo) = keep, pc, hilo
        return v

    def _charged(self, c, a, kind):
        """A walk left out, and what the first two of its kind took charged for it: a tile's shape is another with every level."""
        if self.stage != (stage := c.rd(CHANGE_STEP, 2)):
            self.costs, self.stage = {}, stage
        cost = self.costs.setdefault(kind, [0, 0])
        if cost[0] < 2:
            fn = c.hooks.pop(a)
            at = [(c.rd(0x801A9174, 4) & 0x1FFFFF, 0x8000), (c.rd(0x80199170, 4) & 0x1FFFFF, 12)]      # the ordering table, and where the packets go
            walkers = {w: c.hooks.pop(w) for w in QUIET if w in (0x80039428,)}
            was, scratch, gte, n = [bytes(c.ram[o:o + n]) for o, n in at], bytes(c.scratch), (list(c.gd), list(c.gc)), c.steps
            regs = list(c.r[4:8])
            self.run(a, *regs)
            for (o, n_), b in zip(at, was):
                c.ram[o:o + n_] = b
            c.scratch[:], c.gd[:], c.gc[:] = scratch, *gte
            c.hooks[a] = fn
            c.hooks.update(walkers)
            cost[0] += 1
            cost[1] += c.steps - n
        else:
            c.steps += cost[1] // cost[0]
        return 0

    # the drive
    def _now(self):
        """The drive's clock: a blank is PER of it, whatever the program did in one; inside the event of a command's
        end, from that end on."""
        return self.since + self.cpu.steps if self.since is not None else self.passed + min(self.cpu.steps - self.blanked, PER - 1)

    def _control(self, c):
        what = c.r[4] & 0xFF
        if what in (0x02, 0x15):                     # CdlSetloc and CdlSeekL
            to = _msf(c, c.r[5])
            if what == 0x15:
                self.busy = ["seek", self._now() + 2 * ANSWER + (4 * SEVENTY_FIFTH if abs(to - self.at) > NEAR else ANSWER), 0, 0]
            self.at = to
        return 1

    def _read(self, c):
        self.busy = ["read", self._now() + _reading(c.r[4]), c.r[5], c.r[4]]
        return 1

    def _drive(self):
        c = self.cpu
        while self.busy and not self.masked and self.busy[1] <= self._now():
            self.since = self.busy[1] - c.steps
            self._through()
            o = c.r[29] - 0x1000 & 0x1FFFFF          # the drive's "complete" event, on a stack of its own
            below = bytes(c.ram[o:o + 0x1000])
            self.run(CD_DONE)
            c.ram[o:o + 0x1000] = below
            self.since = None

    def _through(self):
        """What the drive is at done with: a read's sectors in."""
        what, _, to, n = self.busy
        self.busy = None
        if what == "read":
            memcard.put(self.cpu, to, sectors(self.at, n))
            self.at += n

    def _waited(self, c):
        """CdReadSync: the read under way waited for, with the drive's events held (0x80019f60)."""
        while self.busy and self.busy[1] > self._now():
            left = self.tick - c.steps
            c.steps += min(left, self.busy[1] - self._now())
            if c.steps >= self.tick:
                self.tick += PER
                busy, self.busy = self.busy, None
                self.blank()
                self.busy = busy
        if self.busy:
            self._through()
        return 0

    def _mask(self, c):
        self.masked = True

    def _unmask(self, c):
        self.masked = False

    def _read_c(self, c):
        d, entry = ARCHIVES + 12 * (c.r[4] & 0xFFFF), c.r[5] & 0xFFFF
        at, end = (c.rd(c.rd(d, 4) + 2 * entry + 2 * i, 2) for i in (0, 1))
        self.menu = [_msf(c, d + 4) + at, self._now() + 4 * ANSWER + SEVENTY_FIFTH, 15 * SEVENTY_FIFTH]
        return end - at

    def _menu_read(self):
        c = self.cpu
        while self.menu and self.menu[1] <= self._now() and c.rd(READING, 4) == 1 and mipsrun.s32(c.rd(LEFT, 4)) > 0:
            to, left = c.rd(INTO, 4), c.rd(LEFT, 4) - 1
            memcard.put(c, to, sectors(self.menu[0], 1))
            self.menu = [self.menu[0] + 1, self.menu[1] + self.menu[2], SEVENTY_FIFTH // 2]
            c.wr(INTO, 4, to + SECTOR)
            c.wr(LEFT, 4, left)
            if left == 0:
                c.wr(READING, 4, 2)
                self.at, self.menu = self.menu[0], None

    def _movie(self, c):
        """str_play up to its file -- every model let go, three buffers taken for the film out of the models' heap, a dream's
        number drawn -- and those given back, as it ends; its streaming aside."""
        keep, pc, hilo = list(c.r), c.pc, (c.hi, c.lo)
        whole = c.hooks.pop(W.STR_PLAY)
        c.r[29], c.r[31], c.pc = c.r[29] - 0x800 & ~7, mipsrun.RETURN, W.STR_PLAY
        self.until(frozenset((mipsrun.RETURN, STREAMS)))
        c.hooks[W.STR_PLAY] = whole
        c.r[:], c.pc, (c.hi, c.lo) = keep, pc, hilo
        for i in range(3):
            if p := c.rd(FILM + 4 * i, 4):
                self.run(MARK, p, 1)
        for a, n in PACKETS[1:]:
            c.wr(a, 4, c.rd(PACKETS[0], 4) + n)
        return 0

    # the recording
    def record(self):
        """What the recording has of a frame, of this one: [the fields that differ]."""
        c, w = self.cpu, self.frames[self.f]
        got = {"seed": c.rd(SEED, 4), "facing": c.rd(0x801B2612, 2), "hp": c.rd(W.HP, 2), "level": c.rd(0x8018FAD9, 1),
               "pstate": c.rd(R.PLAYER_STATE, 1), "calls": self.calls,
               **{n: R.s32(c.rd(R.PLAYER_POS + 4 * i, 4)) for i, n in enumerate("xyz")},
               **{n: table_hash(c.ram, a, size) for n, a, size in TABLES}}
        return [n for n in got if got[n] != w[n]]

    def _clocks(self):
        """The objects' clocks put where the recording has them: the counts
        render_walk and object_interpreter read for the zones and for the
        opcodes 0x12 and 0x16, when a blank fell the other side of one than here."""
        ram, o = self.cpu.ram, O.TABLE & 0x1FFFFF
        keep = bytes(ram[o:o + O.STRIDE * O.COUNT])
        word = [struct.unpack_from("<I", keep, O.STRIDE * k + 0x40)[0] for k in range(O.COUNT)]
        zones = [k for k in range(O.COUNT) if word[k] - self.walked_at == 6 * struct.unpack_from("<H", keep, O.STRIDE * k + 0x3E)[0]]
        marks = [k for k in range(O.COUNT) if keep[O.STRIDE * k + 4] in (0x12, 0x16) and self.ended <= word[k] - 0x1E <= self.walked_at]
        by = [(a, b) for a in ((0, 1, -1, 2, -2, 3) if zones else (0,)) for b in ((0, 1, -1, 2, -2) if marks else (0,)) if a or b]
        for a, b in sorted(by, key=lambda e: abs(e[0]) + abs(e[1])):
            for k in range(O.COUNT):
                if k in zones or k in marks:
                    struct.pack_into("<I", ram, o + O.STRIDE * k + 0x40, word[k] + (a if k in zones else b))
            if table_hash(ram, *TABLES[0][1:]) == self.frames[self.f]["objects"]:
                self.walked_at += a
                self.moved = [[k, b, 1] for k in marks if b]
                return True
        ram[o:o + len(keep)] = keep
        return False

    def _arrive(self, c):
        """frame_limit, the end of every frame: the count of the blanks as the
        recording has it, the frame held to its record, and the wait for the fourth."""
        if self.f + 1 >= len(self.frames):
            raise Over
        self.f += 1
        want, now = self.frames[self.f]["vblank"], c.rd(BLANKS, 4)
        for _ in range(want - now):
            self.blank()
        if want < now:                               # a wait of a menu's or a page's shorter there than here
            c.wr(MINUTES, 4, c.rd(MINUTES, 4) - (now // 3600 - want // 3600))
            c.wr(BLANKS, 4, want)
        d, self.moved = self.record(), []            # the clocks of those opcodes put right, and by how much
        if d == ["objects"] and self._clocks():
            d = []
        self.differ.update(d)
        self.same += not d
        self.met = [n for n in d if n in PLAYED]
        if "calls" in d:
            self.strays += 1
            self.calls = self.frames[self.f]["calls"]
            self._to_call(self.calls)
        for _ in range(4 - c.rd(FRAME_VBLANKS, 4)):
            self.blank()
        c.wr(FRAME_VBLANKS, 4, 0)
        self.last, self.tick = c.rd(BLANKS, 4), c.steps + PER
        self.ended = self.last
        return 0

    def one(self):
        """A pass of the loop: from its head to its head."""
        if self.cpu.pc == LOOP:
            self.cpu.step()
        self.until(frozenset((LOOP,)))


class Passes(Play):
    """The same, and of each pass of the loop what godot/framecheck.gd holds the
    port to, as worldframe.py's `frame` leaves it: the pad's word, rand after
    the logic, what changed of every table by then, the pages, the things' flights
    and the lights inside it, and what the frame then draws and sounds."""

    def __init__(self, s, key):
        super().__init__(s, key)
        c = self.cpu
        self.word, self.inside, self.whose = None, [], None      # the controller's word, the routines under way that take the pad for themselves, and whose model the menus have
        self.shown, self.looked, self.lying, self.lows, self.was, self.began = {}, None, None, [], self.stands(), 0
        self.other, self.of = c.rd(W.BUSY, 2) != 0 and c.rd(GRID_OF, 1) != c.rd(W.IN_HAND, 1), ""      # the grid is another level's, and its change not done; and level_load's words as last given
        c.watch.update({LOGIC_DONE: self._logic, GRID_IN: lambda c: setattr(self, "other", True), W.LEVEL_LOAD: self._loads, REQUEST_WAIT: self._requests, W.MODEL_PTR: self._a_look, W.MODELS_KEEP: self._things_drawn, W.GIVE: self._flight, W.LOAD_ENTRY: self._page, W.FLASH: lambda c: self.held.append("light"),
                        W.RENDER_FRAME: self._renders, W.FRAME_END[0]: self._drawn, W.EFFECT_TICK: self._first_effect,
                        P.PLAYER_CONTROLLER: self._walks, W.DRIVER: self._walked,
                        W.SOUND_PLAY_3D: self._cue, W.SOUND_PLAY: lambda c: self._sound("play", 4), W.UI_SOUND: self._ui,
                        W.DRAW_HELD: lambda c: self.hand.append(W.in_hand(c)) if self.drawing else None,
                        W.BANKS_KEEP: lambda c: self.marks.append(bytes(c.scratch[W.MARKS:W.MARKS + c.r[7]]).hex()) if self.drawing else None,
                        menuframe.MODEL_LOAD: self._model, menuframe.READ_A: self._entry, menuframe.SEQ_VOLUME: self._music, menuframe.ANY_BUTTON: self._any_button,
                        menuframe.FRAME_END: self._menu_drawn, GIVEN_UP: lambda c: setattr(self, "held_on", True),
                        menuframe.MENU_LOAD: lambda c: self._card_in(), **{a: self._menu for a in MENUS},
                        **{a: (lambda c, name=name: self._box(c, name)) for a, name in menuframe.BOXES.items()},
                        **{a: (lambda c, how=how: self._asked(c, how)) for a, how in W.DRAWS.items()}})
        c.hooks[menuframe.MODEL_DRAW] = self._turned
        rect = memcard.head_rects()                  # a save's icon, out of what VRAM holds
        c.hooks[menuframe.STORE_IMAGE] = lambda c: self.up and memcard.put(c, c.r[5], rect(*(c.rd(c.r[4] + 2 * i, 2) for i in range(4)))) or 0
        for a, what in ENDS.items():
            if a not in c.hooks:
                c.watch[a] = lambda c, what=what: self.held.append(what)
        tile, eye = c.hooks[W.DRAW_TILE], c.hooks[W.DRAW_AT_EYE]

        def a_tile(c):
            if self.drawing:
                self.tiles.append(c.r[4] - W.GRID)
            return tile(c)

        def the_sky(c):
            if self.drawing:
                self.models["sky", (c.r[6] - O.TABLE) // O.STRIDE] = [2, c.r[4] & 0xFFFF]
            return eye(c)
        c.hooks[W.DRAW_TILE], c.hooks[W.DRAW_AT_EYE] = a_tile, the_sky
        self._fresh()

    def _fresh(self):
        self.held, self.pages, self.flights, self.flashes, self.sounds, self.stack, self.low = [], [], [], [], [], [], [None] * 3
        self.models, self.marks, self.tiles, self.hand, self.drawing, self.frame, self.quiet = {}, [], [], [], False, None, False
        self.word, self.missed, self.inner, self.walks, self.late, self.before, self.strokes = None, [], 0, [], [], [], []
        self.sure = 0, 0, 0, 0                       # the blank of the pass up to which the strokes, what was asked and what was drawn are the recording's, and how many of each (_on_time)
        self.into, self.vain = [None, None, [], []], None      # how far into the pass the loop comes to level_load with a change under way, looks at what is in with something asked for, asks, and draws the objects (_since)
        self.menus, self.up, self.picture, self.turned, self.held_on = [], None, ["", ""], "", False      # those gone by, the one that is up, its last frame's picture, the model turning in the next, and a button held on

    def _movie(self, c):
        self.held.append("movie")
        return super()._movie(c)

    def _arrive(self, c):
        now = c.rd(BLANKS, 4) - self.began
        v = super()._arrive(c)
        want = self.frames[self.f]["vblank"]
        self._on_time(now, want - self.began)
        self.missed += self.met
        self.walks.append(self.walked_at)
        self.late.append(self.moved)
        ram, most = c.ram, want - self.walked_at     # the zones it put forward, and the blanks gone by since it began
        for k in range(O.COUNT):
            o = (O.TABLE & 0x1FFFFF) + O.STRIDE * k
            if ram[o + 4] == ZONE and 0 <= (by := struct.unpack_from("<I", ram, o + 0x40)[0] - 6 * struct.unpack_from("<H", ram, o + 0x3E)[0] - self.walked_at) <= most:
                self.late[-1].append([k, by])
        return v

    def _on_time(self, now, want):
        """What the pad gave and what was asked of the drive since the last of the recording's frames, where the recording
        has it: this one is `want` blanks into the pass there and `now` here. A blank more than here is the drawing's, at
        the frame's end; those less are a menu's or a page's, whose waits have run some hundredth longer here: the strokes
        are drawn together over it, and the drive's own clock has gone by them all the same."""
        (a, i, *j), self.sure = self.sure, (want, len(self.strokes), len(self.into[2]), len(self.into[3]))
        if now <= a or now <= want:
            return
        for s in self.strokes[i:]:
            s[0] = a + round((s[0] - a) * (want - a) / (now - a))
        for of, n in zip(self.into[2:], j):
            of[n:] = [max(100 * a, v + 100 * (want - now)) for v in of[n:]]

    def _while(self, c, what):
        """`what` until the routine just entered returns."""
        ra = c.r[31]
        self.inside.append(what)

        def done(c2, was=c.watch.get(ra)):
            self.inside.remove(what)
            if was:
                c2.watch[ra] = was
                was(c2)
            else:
                del c2.watch[ra]
        c.watch[ra] = done

    # the pad's words, by who asks
    def read(self, ra, word):
        if not self.strokes or self.strokes[-1][1] != word:
            self.strokes.append([self.cpu.rd(BLANKS, 4) - self.began, word])
        if ra == CONTROLLER_READ:
            self.word = word
        elif self.up is not None:
            if menuframe.PAD_LATCH <= ra < menuframe.DRAIN:
                self._told(word)
        elif self.inside:
            what, words = self.inside[-1][:2]
            if not (what == "page" and ra == PAGE_WAIT and self.waits and words[-1] == word):      # the wait asks without end: what it is told anew
                words.append(word)
            self.waits = ra == PAGE_WAIT

    def _flight(self, c):
        self.held.append("thing")
        self.flights.append([0])                     # the frames its model is waited for, then the words
        self._while(c, ("thing", self.flights[-1]))

    def _page(self, c):
        self.held.append("page")
        self.waits = False
        self.pages.append([[], [], [c.r[4] & 0xFFFF, c.r[5] & 0xFFFF]])
        self._while(c, ("page", *self.pages[-1]))

    # a menu: every word its latch gave, the picture that stood as it was read, what it
    # sounded, the pages it had and the card, as tools/menuframe.py leaves its own
    def _menu(self, c):
        what, self.up = MENUS[c.pc], {"menu": MENUS[c.pc], "words": [], "heard": [], "pages": [], "shown": [], "looks": [],
                                      "pulse": [R.s32(c.rd(menuframe.PULSES + 4 * i, 4)) for i in range(3)],
                                      "model": [self.whose, bytes(c.ram[menuframe.MODEL & 0x1FFFFF:][:0x178]).hex()],
                                      "styles": self.styles}
        if what == "save":
            self._card_in()
        ra, was = c.r[31], c.watch.get(c.r[31])

        def done(c2):
            c2.watch.pop(ra)
            if was:
                c2.watch[ra] = was
            m, self.up = self.up, None
            m.update(menuframe.kept(c2))
            if "card" in m:
                m["after"] = menuframe.packed(self.card.image)
            if what == "pause" and R.s32(c2.r[2]) in (LOADED, QUIT):
                self.held.append("a save read" if R.s32(c2.r[2]) == LOADED else "the title")
            self.menus.append(m)
            if was:
                was(c2)
        c.watch[ra] = done

    def _card_in(self):
        if self.up is not None and "card" not in self.up:
            self.up.update(card=menuframe.packed(self.card.image), event=self.card.event, lost=self.card.lost, boxes=[])

    def _box(self, c, name):
        if self.up is not None:
            self.up["boxes"].append(name if name != "load_failed" else f"load_failed {c.r[5]}")
            if name == "saving":
                self.up["minutes"] = c.rd(MINUTES, 4)

    def _told(self, word):
        self.up["words"].append(word & 0xFFFF)
        self.up["shown"].append([*self.picture, self.held_on])
        self.held_on = False

    def _any_button(self, c):
        """The wait for a button under the card's boxes; a view's own, whose latch has read that very press, is none."""
        ra = c.r[31]
        if self.up is not None and any(lo <= ra < hi for lo, hi in menuframe.ANSWERS):
            def done(c2):
                c2.watch.pop(ra)
                self._told(c2.r[2])
            c.watch[ra] = done

    def _menu_drawn(self, c):
        if self.up is not None:
            lines = menuframe.picture(c)
            self.picture, self.turned = [lines if os.environ.get("WF_SHOWN") else menuframe.summed(lines), self.turned], ""

    def _model(self, c):
        self.whose = c.rd(GP + 0x28, 1)

    def _turned(self, c):
        """The menus' turning model drawn: whose, where, and its angles as they stand."""
        self.turned = "model %d %s" % (self.whose, " ".join(str(R.s16(c.rd(GP + o, 2))) for o in (0x180, 0x182, 0x184, 0x188, 0x18A, 0x18C)))
        return 0

    def _entry(self, c):
        if self.up is not None and c.r[4] in (6, 8) and c.r[31] != menuframe.MODEL_LOAD + 0x20:
            self.up["pages"].append([c.r[4], c.r[5]])

    def _music(self, c):
        if self.up is not None:
            self.up["heard"].append(["music", R.s32(c.r[5]), R.s32(c.r[6])])

    # what is heard
    def _sound(self, what, n):
        if self.up is not None and not self.quiet and what == "play":
            self.up["heard"].append(["play", *self.cpu.r[4:8], self.cpu.rd(menuframe.OPTIONS, 1)])
        elif not self.quiet:
            self.sounds.append([what] + [R.s32(self.cpu.r[4 + i]) for i in range(n)])

    def _cue(self, c):
        self.sounds.append(["at", c.r[4]] + [R.s32(c.rd(c.r[5] + 4 * i, 4)) for i in range(3)]
                           + [R.s32(v) for v in (c.r[7], c.rd(c.r[29] + 0x10, 4), c.rd(c.r[29] + 0x14, 4))])

    def _ui(self, c):
        if self.up is None or c.r[4] == menuframe.EATEN:
            self.sounds.append(["ui", c.r[4]])
        else:
            self.up["heard"].append(c.r[4])
        ra, self.quiet = c.r[31], True               # its own sound_play with it

        def done(c2, was=c.watch.get(ra)):
            self.quiet = False
            c2.watch.pop(ra)
            if was:
                c2.watch[ra] = was
        c.watch[ra] = done

    # what the walking leaves on the stack for the effects, as worldframe.py's frame has it
    def _walks(self, c):
        self.lows = [c.r[29] - 0x2E0 + o for o in (0x28, 0x50, 0x54)]
        self.were = [c.rd(a, 4) for a in self.lows]
        for a in self.lows:
            c.wr(a, 4, W.NOBODYS)

    def _walked(self, c):
        if not self.lows:                            # a frame come into behind its controller
            return
        self.low = [None if (v := c.rd(a, 4)) == W.NOBODYS else v for a in self.lows]
        for a, w, v in zip(self.lows, self.were, self.low):
            if v is None:
                c.wr(a, 4, w)

    def _first_effect(self, c):
        if not self.stack and any(c.rd(R.ACTOR_TABLE + R.ACTOR_STRIDE * k, 1) != 0xFF
                                  and c.rd(R.ACTOR_TABLE + R.ACTOR_STRIDE * k + 9, 1) == 1 for k in range(200)):
            self.stack = [R.s16(c.rd(c.r[29] - W.TICK_STACK + W.WALL + i, 2)) for i in (0, 2, 4)]

    # the frame: its logic done, and drawn
    def stands(self):
        return {k: W._seen(self.cpu, k) for k in (*W.WATCHED, *W.LOOK)}, W._grid(self.cpu), W._seen(self.cpu, "heard")

    def _raw(self, a, n):
        return bytes(self.cpu.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + n]).hex()

    def _logic(self, c):
        now, floor, said = self.stands()
        was, grid, had = self.was
        self.other = self.other and c.rd(W.BUSY, 2) != 0 and c.rd(W.PENDING, 1) != 0xFF      # entered anew, a level stands, its music alone to come
        self.leaves = self.other                     # not the frames the read of the grid takes, nor a crossing that keeps the level
        self.frame = [self.word or 0, c.rd(SEED, 4)] + [W._changed(was[k], now[k]) for k in W.WATCHED] \
            + [self.pages, self.stack, self.menus, W._changed(grid, floor), W._changed(had, said)]
        self.looks = W._changed(was["look"], now["look"])
        self.words = self._raw(*CHANGE)
        self.was = now, floor, said
        self.models_then = self.present()
        if self.into[0] is not None or self.into[2] or c.rd(c.rd(RING_HEAD, 4), 1):
            self.into[1] = self._since()

    # how far into a frame the drive is asked and looked at goes by how much the game had to do before it, and a read
    # just in is seen a pass sooner or later by it
    def _since(self):
        """The hundredths of a blank from the one the pass began in."""
        return 100 * (self.cpu.rd(BLANKS, 4) - self.began) + round(100 * (self._now() - self.passed) / PER)

    def _loads(self, c):
        if c.rd(W.BUSY, 2):
            self.into[0] = self._since()

    def _requests(self, c):
        self.into[2].append(self._since())

    # The objects of a frame ask for their models one after another: the first that is told its own is still being read
    # says which side of the read's end the frame was; with none such, the last of them.
    def _a_look(self, c):
        if self.vain is None and c.r[31] in THING_LOOKS and (p := c.rd(W.MODEL_TABLE + 4 * c.r[4], 4)) and c.ram[p - 0xC & 0x1FFFFF] == COMING:
            self.vain = self._since()

    def _things_drawn(self, c):
        if c.r[31] == THINGS_DRAWN:
            self.into[3].append(self._since() if self.vain is None else self.vain)
            self.vain = None

    def _renders(self, c):
        self.styles = [c.rd(a, 1) for a in W.LOOKS[:2]]              # the panel's and the compass's, which render_frame_bare has none of
        if c.r[31] == MAIN_RENDER:
            self.drawing = True
            return
        self.inner += 1
        here = self.present()
        self.before.append(here if not self.before or here != next(b for b in reversed(self.before) if b is not None) else None)
        if self.inside and self.inside[-1][0] == "thing" and len(self.inside[-1][1]) == 2:
            self.inside[-1][1][0] += 1
        if W.FLASH <= c.r[31] < W.FLASH + 0x140:
            self.flashes.append([W.hashlib.md5(W._seen(c, "look")).hexdigest()] + [c.rd(W.SCREEN + i, 1) for i in range(4)])

    def _asked(self, c, how):
        if self.drawing:
            whose, words = W.asked(c, how)
            self.models[whose] = words

    def _drawn(self, c):
        if self.inside and self.inside[-1][0] == "page":
            self.inside[-1][2].append(R.s32(c.r[18] - c.rd(c.r[29] + 0x10, 4)))
        if not self.drawing:
            return
        self.drawing = False
        view = W.seen_so(c, self.tiles, self.marks)
        flat = self.hand + [[c.rd(W.COMPASS[1], 2), R.s32(c.rd(W.BALL_SPEED, 4)), c.rd(W.SCROLLED, 2)]] + W._flat(c)
        self.frame += [[[*k, self.models.get(k)] for k in {**self.shown, **self.models} if self.models.get(k) != self.shown.get(k)],
                       view if view != self.looked else None, flat if flat != self.lying else None,
                       self.sounds, W.ear(c), self.looks, self.low, self.flashes, [f for f in self.flights if len(f) > 1], [self.began, self.walked_at, self.inner], [self.models_then, self.present(), self.before],
                       self.words if self.words != self.of else None]
        self.shown, self.looked, self.lying, self.of = self.models, view, flat, self.words

    def present(self):
        """The models model_ptr answers for: in memory, seen last frame or let go."""
        ram, o = self.cpu.ram, W.MODEL_TABLE & 0x1FFFFF
        return [m for m, p in enumerate(struct.unpack_from("<1577I", ram, o)) if m >= 0x68 and p and ram[p - 0xC & 0x1FFFFF] in (1, 2)]

    # a sequence
    def begins(self):
        """What the port is given to stand here: worldframe.py's, and what a level under way has besides."""
        c = self.cpu
        self.shown, self.looked, self.lying, self.was = {}, None, None, self.stands()
        copy = mipsrun.CPU(c.ram)                    # the save the game would write of this moment, made over a copy
        copy.scratch[:], copy.r[29] = c.scratch, c.r[29] - 0x1000
        copy.hooks.update({mipsrun.VSYNC: lambda c: 0, 0x80079310: lambda c: 0, 0x800795C0: lambda c: 0})
        copy.call(W.LEVEL_STATE_WRITE, c.rd(W.IN_HAND, 1))
        lv, raw = c.rd(W.IN_HAND, 1), self._raw
        self.of = raw(*CHANGE)
        s = W.given(c, lv, c.rd(SEED, 4))
        s.update(told=s["flags"], woken=False, base=W._saved(copy).hex(), session=self.s, at=self.f, midway={
            "ticks": c.rd(W.ACTOR_FRAMES, 4), "messages": raw(*MESSAGES), "sprites": raw(W.BANNERS, 120),
            "compass": [c.rd(a, 2) for a in W.COMPASS] + [R.s32(c.rd(W.BALL_SPEED, 4))], "scrolled": c.rd(W.SCROLLED, 2),
            "sky": [c.rd(W.SKY_ON, 1), c.rd(W.SKY_ON - 1, 1), c.rd(W.SKY_KEPT, 4)],
            "scene": [c.rd(W.CUT_NUMBER, 1), R.s16(c.rd(0x801E824C, 2)), R.s16(c.rd(0x801E824E, 2)), c.rd(W.CUT_RECORD, 4)],
            "screen": [c.rd(W.SCREEN + i, 1) for i in range(4)], "trails": raw(*TRAILS), "trail": c.rd(GP + 0x124, 4),
            "walked": raw(W.WALKED, 0x320), "hand": [c.rd(W.IN_HAND + i, 1) for i in range(5)],
            "found": [R.s32(c.rd(a, 4)) for a in COLLIDED] + [c.rd(effects.LAYER_OFFSET, 2)],
            "faced": [c.rd(GP + 0x1C0 + 4 * i, 4) for i in range(3)], "flicker": R.s32(c.rd(0x8009C21C, 4)),
            "minutes": c.rd(MINUTES, 4), "change": self.of, "memory": self._memory(), "streams": menuframe.packed(c.ram[LEVEL_STATE & 0x1FFFFF:][:LEVEL_STATE_SIZE])})
        return s

    def _memory(self):
        """The models' heap; what the drive has to do, where its head is and how many hundredths of a blank from the
        end of the first of it, the sectors counted from the first archive's; and the sound's banks."""
        c, ring, first = self.cpu, [], _msf(self.cpu, ARCHIVES + 4)
        r, st = c.rd(RING_HEAD, 4), banks._read_state(c.ram)
        while c.rd(r, 1) and len(ring) < 0x18:
            ring.append([c.rd(r, 1), c.rd(r + 0x1C, 4), c.rd(r + 0x20, 4), _msf(c, r + 0x14) - first, c.rd(r + 0x10, 1)])
            r = r + 0x2C if r + 0x2C < RING_HEAD - 4 else models.RING
        left = None                                  # a piece in, and not looked at yet
        if self.busy:
            left = self.busy[1] - self._now() + (_reading(ring[0][2]) if self.busy[0] == "seek" and ring else 0)
        return {"blocks": models.blocks(c.ram), "ring": ring, "left": None if left is None else round(100 * left / PER), "head": self.at - first,
                "banks": [[k, n] for k, n in sorted(st.chunk_of.items()) if n is not None], "chunks": st.status, "region": c.rd(SPELL_REGION, 1)}

    def one(self):
        """A pass of the loop, whole, and why it is no pass to hold the port to, or None."""
        self._fresh()
        self.began, self.leaves = self.cpu.rd(BLANKS, 4), False
        f, lv, under = self.f, self.cpu.rd(W.IN_HAND, 1), self.other
        super().one()
        why = next((h for h in self.held if h in (*ENDS.values(), "a save read", "the title")), None)
        if why is None and self.leaves:
            why = ON_ITS_WAY
        if why is None and (under or self.cpu.rd(W.IN_HAND, 1) != lv):      # or the same again, gone back to before the music was in
            why = ANOTHER
        if why is None and self.cpu.rd(R.PLAYER_STATE, 1) == W.WARPED and self.cpu.rd(W.CUT_NUMBER, 1) == 0xFF:
            why = "a warp"
        if why is None and len(self.frame) < 25:
            why = "a frame not drawn"
        self.ran = self.f - f
        if why in (None, ON_ITS_WAY, ANOTHER) and len(self.frame) == 25:
            self.frame[22][1:] = [self.walks[:-1] + [self.walked_at], self.inner, self.ran, self.late, self.strokes, self.into]      # as frame_limit has put it right, how many of the recording's frames it is, what the pad gave and when, and when the drive was asked and looked at
        return why


def sequences(job):
    """The sequences between a keyframe and the next, or `most` frames of it
    after `skip`: and what of the recording they are."""
    s, key, most, skip = job
    keys = {t[0]: t[1] for t in playlog.keys(s)}
    p = Passes(s, key)
    end = min(keys.get(key + 1, 1 << 30) + 1, keys[key] + skip + most)
    made, tally, seq = [], Counter(), None
    try:
        p.until(frozenset((LOOP,)))
        while p.f + 1 < keys[key] + skip or p.other:      # a change of level a keyframe lies in goes with the one before
            p.one()
        while p.f + 1 < end or p.other:
            if seq is None and not p.other:          # a change's passes go on from the last one's
                seq = p.begins()
            before = p.f
            why = p.one()
            tally["frames"] += p.ran
            if why is None:
                seq["frames"].append(p.frame)
                seq["held"] += p.held
                tally["given to the port"] += p.ran
                tally["not the recording's"] += p.ran if p.missed else 0
            else:
                tally[why] += p.ran
                if whose := seq if seq and seq["frames"] else made[-1] if made else None:      # what the hands did in it, for the port to go through by itself, and a change of level's own passes, or the card a save was read off
                    whose.setdefault("after", []).append([p.began, p.ran, p.strokes, why] + ([p.frame] if why in (ON_ITS_WAY, ANOTHER) and len(p.frame) == 25 else
                                                                                             [{k: m[k] for k in ("card", "event", "lost")} for m in p.menus if "card" in m]))
            if seq and (why or len(seq["frames"]) >= FRAMES):
                if seq["frames"]:
                    made.append(seq)
                seq = None
            assert p.f > before
    except Over:
        pass
    except (mipsrun.Stop, AssertionError) as e:
        tally["stopped"] += 1
        print(f"{s}, keyframe {key}: the run ends at frame {p.f}: {e}, pc {p.cpu.pc:#x} from {p.cpu.r[31]:#x}", file=sys.stderr)
    if seq and seq["frames"]:
        made.append(seq)
    return made, tally


def export(path, job):
    """A keyframe's sequences as godot/recordcheck.gd reads them, into `path`."""
    made, tally = sequences(job)
    part = f"{path}.{os.getpid()}"
    with gzip.open(part, "wt", compresslevel=4) as f:
        json.dump({**W.together(made), "tally": tally}, f, separators=(",", ":"))
    os.replace(part, path)
    return tally


def made_by():
    """The code that makes the game's side, as a digest: every top-level name
    `export` reaches through the tools' modules, by its bare text."""
    mods, texts, refs, seen, todo = build._tools(), {}, {}, set(), [("recorded", "export")]
    while todo:
        m, name = todo.pop()
        if (m, name) in seen:
            continue
        seen.add((m, name))
        if m not in texts:
            src = build._source(m)
            texts[m], refs[m] = build.module_names(src) or {}, build.references(m, src, mods) or {}
        todo += refs[m].get(name, ())
    return hashlib.md5("".join(texts[m].get(name, "") for m, name in sorted(seen)).encode()).hexdigest()[:8]


def beside(job):
    try:
        return _beside(job)
    except Exception as e:                           # one keyframe's, and the others' go on
        return job[0], {}, None, [], [f"{type(e).__name__}: {e}"]


def _beside(job):
    """The port beside the game over a keyframe: [the job, the game's tally, the
    port's counts, livecheck.gd's own after them, what differed, the errors of the scripts]."""
    (s, key, most, skip), project, code, live = job
    name = os.path.join(OUT, f"{s}-{key}-{skip}-{most}.")
    path = f"{name}{code}.json.gz"
    if os.path.exists(path):
        tally = json.loads(gzip.open(path, "rt").read())["tally"]
    else:
        for old in glob.glob(name + "*"):
            os.remove(old)
        tally = export(path, job[0])
    if not tally.get("given to the port"):
        return job[0], tally, None, [], []
    r = subprocess.run(["timeout", "900", "godot-4", "--headless", "--fixed-fps", "60", "--path", project,
                        "--script", f"res://{'livecheck' if live else 'recordcheck'}.gd", "--", os.path.abspath(path)],
                       capture_output=True, text=True, errors="replace")
    lines = (r.stdout + r.stderr).splitlines()
    counts, alone = (next(([int(v) for v in ln.split()[1:]] for ln in lines if ln.startswith(what)), None) for what in ("RECORDED ", "ALONE "))
    return job[0], tally, counts and counts + (alone or []), [ln[5:] for ln in lines if ln.startswith("DIFF ")], [ln for ln in lines if "SCRIPT ERROR" in ln]


def port(jobs, project, procs, each, live=False):
    """Every job, side by side; and what of the recordings the port does over."""
    good = whole = given = 0
    alone = [0, 0, 0]
    code = made_by()
    game, kinds, bad = Counter(), {}, 0
    with ProcessPoolExecutor(procs) as pool:
        for (s, key, _m, skip), tally, counts, diffs, errors in pool.map(beside, [(j, project, code, live) for j in jobs]):
            game.update(tally)
            if counts is None and tally.get("given to the port") or errors:
                bad += 1
                print(f"{s}:{key} from {skip}: the port's side came to nothing: {errors[:2]}")
            if counts:
                good, given, whole = good + counts[4], given + counts[5], whole + counts[2]
                alone = [a + b for a, b in zip(alone, counts[6:] or [0, 0, 0])]
                if each or errors:
                    print(f"{s}:{key} from {skip}: {counts[4]} of {counts[5]} frames, {len(diffs)} passes differ")
                    print(*("    " + d[:700] for d in diffs), sep="\n", end="\n" * bool(diffs), flush=True)
            for d in diffs:
                kinds.setdefault(re.sub(r"0x[0-9a-f]+|-?\d+(\.\d+)?", "#", d.split(": ", 1)[1])[:90], []).append(d)
    for k, ds in sorted(kinds.items(), key=lambda e: -len(e[1])):
        print(f"  {len(ds):5d} x {ds[0][:300 if not each else 700]}")
    left = {k: v for k, v in game.items() if k not in ("frames", "given to the port", "not the recording's")}
    off = game["not the recording's"]
    print(f"recorded: {good} of {given} frames of the recordings done over by the port, {given - good} not; "
          f"{game['frames'] - given} more with {', '.join(f'{k} ({v})' for k, v in sorted(left.items(), key=lambda e: -e[1])) or 'nothing'} in them not given to it; "
          f"the game's own code left the recording in {off}")
    if live:
        print(f"by itself: {alone[0]} of {alone[1]} changes of level and saves read come out of where the game does; "
              f"in {alone[2]} passes a model came a frame sooner or later than there")
    return good, given, bad or live and alone[0] < alone[1]


def play(s, key, most):
    """The game alone: `most` frames from a keyframe, and what of the recording they are."""
    p = Play(s, key)
    f0, t = p.f + 1, time.time()
    try:
        while p.f - f0 < most:
            p.one()
    except Over:
        pass
    n = p.f + 1 - f0
    return n, p.same, p.differ, p.strays, time.time() - t


def main(argv):
    if argv[:1] == ["--game"]:
        s, key, most = playlog.session(argv[1]), int(argv[2]), int(argv[3]) if len(argv) > 3 else 300
        n, same, differ, strays, t = play(s, key, most)
        print(f"{s}, from keyframe {key}: {same} of {n} frames the recording's to the last bit of its record, "
              f"{dict(differ)} otherwise; the pad put back in step {strays} times; {1000 * t / max(n, 1):.0f} ms a frame")
        return 0
    if argv[:1] in (["--port"], ["--live"]):
        a = argparse.ArgumentParser()
        a.add_argument("what", nargs="*")
        a.add_argument("--frames", type=int, default=300)
        a.add_argument("--skip", type=int, default=0)
        a.add_argument("--sample", type=int, default=1)
        a.add_argument("--project", default=PROJECT)
        a.add_argument("-j", type=int, default=12)
        a.add_argument("--each", action="store_true")
        a = a.parse_args(argv[1:])
        os.makedirs(OUT, exist_ok=True)
        jobs, without = [], Counter()
        for w in a.what or playlog.sessions():
            s, _, key = w.partition(":")
            s = playlog.session(s)
            frames = playlog.frames(s)
            for k, f, *_ in playlog.keys(s):
                if key in ("", str(k)):
                    lv = frames[min(f + a.skip, len(frames) - 1)]["level"]
                    if os.path.exists(os.path.join(a.project, f"world{lv:02d}.tscn")):
                        jobs.append((s, k, a.frames, a.skip))
                    else:
                        without[lv] += 1
        if without:
            print(f"left out: {sum(without.values())} keyframes of levels {sorted(without)}, not built in {a.project}")
        jobs = jobs[::a.sample]
        if not jobs:
            if not without:
                print('recorded: no session to go by (TOOLS.md, "A playthrough")')
            return 0
        good, given, bad = port(jobs, a.project, a.j, a.each, argv[0] == "--live")
        return 0 if good == given and not bad else 1
    if argv[:1] == ["--export"]:                     # PATH SESSION KEY [N [SKIP]]
        n = [int(a) for a in argv[3:]] + [1 << 30, 0][len(argv[3:]) - 1:]
        t = time.time()
        print(dict(export(argv[1], (playlog.session(argv[2]), n[0], n[1], n[2]))), f"{time.time() - t:.0f} s")
        return 0
    seen = Counter()
    for s in playlog.sessions():
        c = Counter(f["level"] for f in playlog.frames(s))
        seen.update(c)
        print(f"{s}: {sum(c.values())} frames, {len(playlog.keys(s))} keyframes, levels " + ", ".join(f"{k} ({v})" for k, v in sorted(c.items())))
    print(f"{sum(seen.values())} frames, {sum(seen.values()) / 15 / 3600:.1f} hours of the game, levels "
          + ", ".join(f"{k} ({v / 15 / 60:.0f} min)" for k, v in sorted(seen.items())))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
