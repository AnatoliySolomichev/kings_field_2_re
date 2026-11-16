#!/usr/bin/env python3
"""The levels' own sounds of a place: the class-0x1f zones render_walk sounds.

    python3 tools/ambient.py --check     the model against the game's own
                                         stretch of render_walk, every level
    python3 tools/ambient.py --export D [N]  ambientNN.json for the port, and
                                         ambientcheck.json for the self-test

An object of class `0x1f` is no model: `render_walk` (`0x800410a8`) asks
`player_in_rect` of its cell and `+0x38` by `+0x39` cells, and while the
player is in it

```
the bank        sound record 0x1f0 + +0x3a's slot, if 0x93..0xb2, marked for
                sound_banks_keep(2, 0xf1, 0x93, 0x20) after the object loop
the clock       +0x40 against vblank_count (as render_walk read it): not yet
                come, nothing more; come, +0x40 = vblank + 6 * +0x3e and
the loudness    d, the least of the player's distances in from the
                rectangle's sides, x and z -- the centre the corner plus
                +0x38 << 10 (and +0x39 << 10); under +0x3c << 11, +0x3b * d /
                (+0x3c << 11) (nothing for a +0x3c of 0), else +0x3b; less
                +0x3b * |the player's y - +0x18| >> 13 while +0x3d has 1;
                sound_play_2d(0x1f0 + +0x3a, it) from 0x14 up
```

and while the player is outside, `+0x40 = vblank + 6 * +0x3e`: the zone sounds
as soon as it is entered, then every `+0x3e` tenths of a second. Sixteen
levels have them, 0 to 17 but 12 and 15: water, wind -- sounds 0x1f0 to
0x1f5, the banks in slots 0x93, 0x94, 0x96, 0x97 and 0x98.

**How it is held to the game** (`check`): the game's own stretch run by
`tools/mipsrun.py` over every level's own zones (`mipsrun.level_cpu`), the
player in and about each and the clock at random: the marks, the sound
asked with its loudness, the clock and all of RAM but the stack.
"""
import json
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ZONE = 0x1F
START, END, END_PLAYED = 0x800410A8, 0x80041514, 0x80041518
SOUND_PLAY_2D = 0x8001576C
SOUND_RECORDS = 0x801B0FEC        # 10 bytes a record: +0 the bank's slot
FIRST_SOUND = 0x1F0
PLAYER_POS = 0x801B25F0
SCRATCH = 0x1F800000
MARKS = 0x270                     # in the scratchpad, as the object loop leaves them
FIRST_SLOT, SLOTS = 0x93, 0x20
ANY_Y = 0x8000
CELL = 11


def s32(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def tdiv(a, b):
    q = abs(a) // abs(b)
    return -q if (a < 0) != (b < 0) else q


def in_rect(p, cx, cz, w, h):
    """player_in_rect (0x80046884) with y 0x8000: the player's cell in it."""
    px, pz = p[0] >> CELL, p[2] >> CELL
    return cx <= px < cx + w and cz <= pz < cz + h


def zone(z, p, vblank, slot_of):
    """One zone, one frame: z its fields ('x', 'y', 'z', 'w', 'h', 'sound',
    'loud', 'edge', 'flags', 'period', 'clock'), p the player's place,
    `slot_of(sound)` the record's bank slot. The clock in place; (the mark
    or None, (sound, loudness) or None)."""
    if not in_rect(p, z["x"] >> CELL, z["z"] >> CELL, z["w"], z["h"]):
        z["clock"] = (vblank + 6 * z["period"]) & 0xFFFFFFFF
        return None, None
    sound = FIRST_SOUND + z["sound"]
    k = (slot_of(sound) - FIRST_SLOT) & 0xFFFFFFFF
    mark = k if k < SLOTS else None
    if s32(z["clock"] - vblank) >= 0:
        return mark, None
    z["clock"] = (vblank + 6 * z["period"]) & 0xFFFFFFFF
    hx = z["w"] << 10
    dx = hx - abs(s32(p[0] - s32(z["x"] + hx)))
    hz = z["h"] << 10
    dz = hz - abs(s32(p[2] - s32(z["z"] + hz)))
    d = dz if dz < dx else dx
    edge = z["edge"] << CELL
    if d < edge:
        if edge == 0:
            return mark, None
        loud = tdiv(s32(z["loud"] * d), edge)
    else:
        loud = z["loud"]
    if z["flags"] & 1:
        loud -= s32(z["loud"] * abs(s32(p[1] - z["y"]))) >> 13
    if loud < 0x14:
        return mark, None
    return mark, (sound, loud)


FIELDS = {"x": (0x14, 4), "y": (0x18, 4), "z": (0x1C, 4), "w": (0x38, 1), "h": (0x39, 1),
          "sound": (0x3A, 1), "loud": (0x3B, 1), "edge": (0x3C, 1), "flags": (0x3D, 1),
          "period": (0x3E, 2), "clock": (0x40, 4)}


def of_record(raw):
    d = {f: int.from_bytes(raw[o:o + n], "little") for f, (o, n) in FIELDS.items()}
    for f in ("x", "y", "z"):
        d[f] = s32(d[f])
    return d


def zones(lv):
    """The level's class-0x1f records as load_object_placement leaves them
    (tools/mipsrun.py level_cpu): [(slot, fields)]."""
    import mipsrun
    cpu = mipsrun.level_cpu(lv)
    out = []
    for k in range(mipsrun.OBJECTS if hasattr(mipsrun, "OBJECTS") else 396):
        at = (mipsrun.OBJECT_TABLE & 0x1FFFFF) + mipsrun.OBJECT_STRIDE * k
        raw = cpu.ram[at:at + mipsrun.OBJECT_STRIDE]
        if struct.unpack_from("<H", raw, 6)[0] != 0xFF and raw[4] == ZONE:
            out.append((k, of_record(raw)))
    return cpu, out


def check(out=sys.stdout, per=24, seed=0x1F0):
    import effects
    import mipsrun
    rng = random.Random(seed)
    ok = n = 0
    first = None
    tally = {"played": 0, "marked": 0, "outside": 0, "quiet": 0}
    lo, hi = (mipsrun.STACK - 0x1000) & 0x1FFFFF, mipsrun.STACK & 0x1FFFFF
    for lv in range(28):
        try:
            base, zs = zones(lv)
        except Exception as e:                                       # noqa: BLE001
            print(f"  level {lv}: no machine ({e})", file=out)
            continue
        ram0 = bytes(base.ram)
        for slot, z0 in zs:
            for _ in range(per):
                ram = bytearray(ram0)
                at = (mipsrun.OBJECT_TABLE & 0x1FFFFF) + mipsrun.OBJECT_STRIDE * slot
                vblank = rng.randrange(0, 1 << 20)
                clock = rng.choice((0, vblank + rng.randrange(-300, 300), rng.randrange(1 << 20)))
                struct.pack_into("<I", ram, at + 0x40, clock & 0xFFFFFFFF)
                w, h = z0["w"], z0["h"]
                p = (z0["x"] + rng.randrange(-0x1000, (w << 11) + 0x1000),
                     z0["y"] + rng.randrange(-0x2000, 0x2000),
                     z0["z"] + rng.randrange(-0x1000, (h << 11) + 0x1000))
                for i, v in enumerate(p):
                    struct.pack_into("<i", ram, (PLAYER_POS & 0x1FFFFF) + 4 * i, v)
                cpu = effects._game(bytes(ram))
                cpu.scratch[MARKS:MARKS + SLOTS] = bytes(SLOTS)
                before = bytes(cpu.ram)
                played = []
                cpu.hooks[SOUND_PLAY_2D] = lambda c: played.append((c.r[4], s32(c.r[5]))) or 0
                cpu.r[16] = mipsrun.OBJECT_TABLE + mipsrun.OBJECT_STRIDE * slot + 3
                cpu.r[21] = SCRATCH
                cpu.r[29] = mipsrun.STACK - 0x200
                cpu.wr(cpu.r[29] + 0x60, 4, vblank)
                cpu.pc = START
                steps = 0
                while cpu.pc not in (END, END_PLAYED):
                    cpu.step()
                    steps += 1
                    if steps > 20000:
                        raise RuntimeError("the zone ran away")
                z = of_record(before[at:at + mipsrun.OBJECT_STRIDE])

                def slot_of(sound, ram=before):
                    return struct.unpack_from("<H", ram, (SOUND_RECORDS & 0x1FFFFF) + 10 * sound)[0]
                mark, sound = zone(z, p, vblank, slot_of)
                want = bytearray(before)
                struct.pack_into("<I", want, at + 0x40, z["clock"])
                marks = bytearray(SLOTS)
                if mark is not None:
                    marks[mark] = 1
                bad = [i for i in range(len(want)) if want[i] != cpu.ram[i] and not lo <= i < hi] \
                    if want != cpu.ram else []
                same = (not bad and bytes(cpu.scratch[MARKS:MARKS + SLOTS]) == bytes(marks)
                        and played == ([sound] if sound else []))
                n += 1
                ok += same
                inside = in_rect(p, z0["x"] >> CELL, z0["z"] >> CELL, w, h)
                tally["played" if sound else "quiet" if inside else "outside"] += 1
                tally["marked"] += mark is not None
                if not same and first is None:
                    first = (f"level {lv} slot {slot}: bytes {[hex(0x80000000 + i) for i in bad[:3]]}; "
                             f"game {played}, model {sound}; marks "
                             f"{list(cpu.scratch[MARKS:MARKS + SLOTS])} {list(marks)}")
    print(f"  the zones' sounds, against the game's own stretch of render_walk on every "
          f"level: {ok} of {n} runs -- the mark, the sound and its loudness, the clock and "
          f"all of RAM but the stack; {tally['played']} sounded, {tally['quiet']} inside and "
          f"not yet or too soft, {tally['outside']} outside, {tally['marked']} banks marked",
          file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def export(out_dir, lv=0, n=300, seed=0x1F1):
    """ambientNN.json for the level (the zones as the port reads them), and
    ambientcheck.json: zone's cases for the self-test, on levels 0's and 2's
    zones, with the sound records' slots the port's sound.json gives."""
    cpu, zs = zones(lv)
    path = os.path.join(out_dir, f"ambient{lv:02d}.json")
    with open(path, "w") as f:
        json.dump({"zones": [dict(z, slot=k) for k, z in zs]}, f, separators=(",", ":"))
    slots = [struct.unpack_from("<H", cpu.ram, (SOUND_RECORDS & 0x1FFFFF) + 10 * s)[0]
             for s in range(FIRST_SOUND, FIRST_SOUND + 16)]
    rng = random.Random(seed)
    cases = []
    pool = zones(0)[1] + zones(2)[1]
    for _ in range(n):
        _k, z0 = rng.choice(pool)
        z = dict(z0)
        z["flags"] = rng.choice((z["flags"], z["flags"] ^ 1))
        z["edge"] = rng.choice((z["edge"], 0, rng.randrange(8)))
        vblank = rng.randrange(0, 1 << 20)
        z["clock"] = rng.choice((0, vblank + rng.randrange(-300, 300))) & 0xFFFFFFFF
        p = (z["x"] + rng.randrange(-0x1000, (z["w"] << 11) + 0x1000),
             z["y"] + rng.randrange(-0x2000, 0x2000),
             z["z"] + rng.randrange(-0x1000, (z["h"] << 11) + 0x1000))
        before = dict(z)
        mark, sound = zone(z, p, vblank, lambda s: slots[s - FIRST_SOUND])
        cases.append({"zone": before, "player": list(p), "vblank": vblank, "clock": z["clock"],
                      "slot": slots[before["sound"]], "mark": -1 if mark is None else mark,
                      "sound": list(sound) if sound else []})
    check_path = os.path.join(out_dir, "ambientcheck.json")
    with open(check_path, "w") as f:
        json.dump({"_note": "tools/ambient.py zone, which the game's own render_walk holds",
                   "cases": cases}, f, separators=(",", ":"))
    return path, check_path


def main():
    a = sys.argv[1:]
    if a and a[0] == "--check":
        sys.exit(0 if check() else 1)
    if a and a[0] == "--export":
        for p in export(a[1] if len(a) > 1 else os.path.join(os.path.dirname(
                os.path.abspath(__file__)), "..", "out", "godot"),
                int(a[2]) if len(a) > 2 else 0):
            print(p)
        return
    for lv in range(28):
        try:
            _cpu, zs = zones(lv)
        except Exception:                                            # noqa: BLE001
            continue
        if zs:
            print(f"level {lv:2d}: " + ", ".join(
                f"{k} ({z['x'] >> CELL},{z['z'] >> CELL}) {z['w']}x{z['h']} sound {z['sound']}"
                for k, z in zs))


if __name__ == "__main__":
    main()
