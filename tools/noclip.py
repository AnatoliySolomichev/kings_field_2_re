#!/usr/bin/env python3
"""Whether the outside "walk through walls" code is for our disc.

    python3 tools/noclip.py                 over out/snap/a1.ram
    python3 tools/noclip.py out/snap/X.ram  over another level-0 snapshot

This is not a feature of the game: in the game a wall stops you. An Action
Replay list for the Japanese release gives "Walk Through/Climb Over Walls:
800297A6 1400", and EXTERNAL.md guessed what the same code would be on
SLUS-00255: kf2-60fps names the branch that refuses a step in
`player_horizontal` (`0x8002e3f8`) as `0x8002e4cc`, `bne $s5, $zero` on
`collide_query`'s mask, and `0x1400` written over that word's top half makes
it `bne $zero, $zero`, a branch never taken -- so `8002E4CE 1400`.

The disc says the guess is right. The word at `0x8002e4cc` is `0x16a00033`,
and the branch is the only way out of the step that keeps the player where
they were. This runs GAME.EXE's own `player_horizontal` (`tools/mipsrun.py`)
over a snapshot's RAM, walking each of 32 headings until three steps in a row
leave the player in place, then five steps more twice over: with the code as
it is and with the halfword at `0x8002e4ce` set to `0x1400`. Over `a1` four
headings meet a wall (0, 128, 1664, 3072), and in **4 of 4** the five steps
move the player 0 as the code is and on through the wall with the patch --
1005, 1004, 605 and 1005 units, about half a cell.

So the code is for our disc, and a session can use it to reach cells no log
has crossed (PLAYTEST.md, B7): `tile_collision` still runs and returns its
mask, only the refusal is gone. Whether it is the same code as the Japanese
one the disc cannot say.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mipsrun                                                       # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
PLAYER_HORIZONTAL = 0x8002E3F8
REFUSAL = 0x8002E4CC            # bne $s5, $zero -- 0x16a00033
PATCH_AT, PATCH = 0x8002E4CE, 0x1400
X, Z = 0x801B25F0, 0x801B25F8
SPEED = 201                     # the step player_horizontal is asked for
HEADINGS = 32                   # 4096 a turn, every 128
STILL = 3                       # steps in place that say a wall
LIMIT = 120                     # steps to look for one
AFTER = 5                       # steps taken at the wall, each way
THROUGH = 500                   # units that count as having gone on


def s32(v):
    return v - (1 << 32) if v & 0x80000000 else v


def pos(cpu):
    return s32(cpu.rd(X, 4)), s32(cpu.rd(Z, 4))


def steps(ram, angle, n, patched=False):
    cpu = mipsrun.CPU(ram)
    if patched:
        cpu.wr(PATCH_AT, 2, PATCH)
    for _ in range(n):
        cpu.call(PLAYER_HORIZONTAL, angle, SPEED)
    return cpu


def check(path, out=sys.stdout):
    ram = open(path, "rb").read()
    word = mipsrun.CPU(ram).rd(REFUSAL, 4)
    print(f"  {REFUSAL:#x} holds {word:#010x}", file=out)
    blocked = through = 0
    for k in range(HEADINGS):
        angle = k * (4096 // HEADINGS)
        cpu = mipsrun.CPU(ram)
        last, still = pos(cpu), 0
        for _ in range(LIMIT):
            cpu.call(PLAYER_HORIZONTAL, angle, SPEED)
            p = pos(cpu)
            still = still + 1 if p == last else 0
            last = p
            if still >= STILL:
                break
        if still < STILL:
            continue
        blocked += 1
        wall = bytes(cpu.ram)
        a, b = pos(steps(wall, angle, AFTER)), pos(steps(wall, angle, AFTER, True))
        stayed = (a[0] - last[0], a[1] - last[1])
        moved = (b[0] - last[0], b[1] - last[1])
        gone = abs(moved[0]) + abs(moved[1]) > THROUGH and stayed == (0, 0)
        through += gone
        print(f"  heading {angle:4d}: a wall at {last}; {AFTER} steps more move "
              f"{stayed} as the code is, {moved} with {PATCH_AT:08X} {PATCH:04X}",
              file=out)
    print(f"  {blocked} of {HEADINGS} headings meet a wall, and the patched code "
          f"walks on through {through} of them", file=out)
    return blocked > 0 and through == blocked


if __name__ == "__main__":
    path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "out", "snap", "a1.ram")
    if not os.path.exists(path):
        print(f"no snapshot at {path} (python3 tools/snap.py NAME makes one)")
        sys.exit(1)
    sys.exit(0 if check(path) else 1)
