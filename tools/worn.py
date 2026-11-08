#!/usr/bin/env python3
"""What a thing does by being held or worn, every frame.

    python3 tools/worn.py            the records that carry a period
    python3 tools/worn.py --check    the model against GAME.EXE's own code
                                     over every snapshot

`player_controller`'s last stretch (`0x80032158..0x800324d0`), after
`held_item_tick`, whatever state the player is in -- nothing in the routine
branches past it, and its one `jr $ra` is after it. In order:

1. **The weapon's two periods.** With a weapon in hand (`equipped_weapon`,
   `0x801b25af`, not `0xff`), its record (`held_item_record`, which
   `equip_weapon` sets to `weapon_table + 68 * id` at `0x8002bee4`): one HP
   by `hp_add_capped` when `player_clock` (`0x801b2580`) is a multiple of the
   record's u16 `+0x16`, one MP by `mp_add_capped` when it is of `+0x18`; 0
   is never. `divu` and `mfhi`: the clock is unsigned.
2. **The earth shield** (`0x35` in `0x801b25d6`): one MP when the clock is a
   multiple of 900 (a multiply by `0x91a2b3c5`, the high word `>> 9`) and
   `sky_on` (`0x801aeaea`) is set. It sits inside the weapon's branch, so
   with no weapon in hand it does nothing.
3. **The seven worn pieces.** For each of `0x801b25d4..0x801b25da` not `0xff`,
   `regen_hp` and `regen_mp` (`0x80030cbc`, `0x80030d68`) on the pointer
   `equip_armour` keeps for it at `0x801b25b8 + 4k` -- `0x801e6078 + 32 *
   id`, the armour table's record, or 0 for nothing: one HP gained on `+0x14`,
   lost on `+0x16`, one MP gained on `+0x18`, lost on `+0x1a`.
4. **The evil crescent** (weapon `0x16`): when the clock is a multiple of
   150, `rand() >> 12` -- and only then is `rand` called -- and at 0, one time
   in eight, `paralysis_time` (`0x801b2568`) 200.
5. **The groundal shield** (`0x3a` in `0x801b25d6`): `sub_8003456c(10, 10,
   10, 0xd05, 6000, 0x800)` -- the 48 lighting records' background, near and
   far moved half way toward (10, 10, 10), 0xd05 and 6000, every frame.
6. **The evil ring** (`0x52` in `0x801b25d9` or `0x801b25da`): `rand() >> 7`
   every frame, and at 0, one frame in 256, `poison_frames` (`0x801b255c`)
   0x384.
7. `player_clock` + 1. `place_player_on_terrain` sets it to 0 as a level
   is entered (`0x8002b774`), and nothing else writes it.

`hp_add_capped` (`0x80030be0`): the HP, a u16, plus the delta; at 0 or under,
0 and `player_throw(0)`; over `player_hp_max`, the most; else the sum.
`mp_add_capped` (`0x80030c6c`) the same for the MP without the throw. Both
compare signed words, which a u16 and a delta of one never wrap.

**Against the game's own code** (`--check`): over every snapshot, a hundred
cases each -- the weapon, what is worn in every slot, the clock (on and off
the periods), HP and MP against their most (at 1, at the most, over it),
`sky_on`, the two timers and the LCG's seed laid in, the pointers made by the
game's own `equip_armour` -- the stretch run from `0x80032158` to
`0x800324d0` with `rand`, `sub_8003456c` and `player_throw` stood in for:
the fields, the calls in order, the draws and all of RAM but the stack.
And the snapshots' own pointers, held against `equip_weapon`'s and
`equip_armour`'s rule.
"""
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")

START, END = 0x80032158, 0x800324D0       # player_controller's last stretch
RAND = 0x800796C0
BLEND = 0x8003456C                        # sub_8003456c, the lighting blend
PLAYER_THROW = 0x80030A6C
EQUIP_ARMOUR = 0x8002BB84

HP_MAX, HP, MP_MAX, MP = 0x801B24FA, 0x801B24FC, 0x801B24FE, 0x801B2500
POISON = 0x801B255C                       # poison_frames
PARALYSIS = 0x801B2568                    # paralysis_time
CLOCK = 0x801B2580                        # player_clock
HELD_RECORD = 0x801B2594                  # held_item_record
WEAPON = 0x801B25AF                       # equipped_weapon
RECORDS = 0x801B25B8                      # the seven worn pieces' records
WORN = 0x801B25D4                         # the seven worn bytes
SKY_ON = 0x801AEAEA

WEAPON_TABLE = 0x801D37A4                 # FDAT 97 block 1, 68 a record
ARMOUR_BASE = 0x801E6078                  # its block 2 less 34 records of 32
ARMOUR_FIRST = 34
NONE = 0xFF

EARTH_SHIELD, GROUNDAL_SHIELD = 0x35, 0x3A
EVIL_CRESCENT, EVIL_RING = 0x16, 0x52
SHIELD_SLOT = 2                           # 0x801b25d6 among the seven
RING_SLOTS = (5, 6)                       # 0x801b25d9, 0x801b25da
GROUNDAL_BLEND = (10, 10, 10, 0xD05, 6000, 0x800)

# the item ids each worn byte holds in play: the equipment screen's ranges,
# less the unnamed ids at their ends (tools/equip.py, the names)
KINDS = {0: range(0x22, 0x2A), 1: range(0x2A, 0x32), 2: range(0x33, 0x3D),
         3: range(0x3F, 0x47), 4: range(0x48, 0x50), 5: range(0x51, 0x5D),
         6: range(0x51, 0x5D)}


def _u16(rec, at):
    return struct.unpack_from("<H", rec, at)[0]


def tables():
    """(the 48 weapon records, the 66 armour records), off the disc."""
    import equip
    return equip.tables()


# --- the model -----------------------------------------------------------------

def hp_add_capped(st, d, calls):
    v = st["hp"] + d
    if v <= 0:
        st["hp"] = 0
        calls.append(("throw", 0))
    elif st["hp_max"] < v:
        st["hp"] = st["hp_max"]
    else:
        st["hp"] = v


def mp_add_capped(st, d, calls):
    v = st["mp"] + d
    if v <= 0:
        st["mp"] = 0
    elif st["mp_max"] < v:
        st["mp"] = st["mp_max"]
    else:
        st["mp"] = v


def _on(clock, period):
    return period != 0 and clock % period == 0


def tick(st, weapons, armour, rand, calls):
    """The stretch, one frame. `st` as state_of() gives it; `rand` the
    BIOS's; `calls` gets ("throw", 0) and ("blend", r, g, b, near, far, k)."""
    clock = st["clock"]
    if st["weapon"] != NONE:
        rec = weapons[st["weapon"]]
        if _on(clock, _u16(rec, 0x16)):
            hp_add_capped(st, 1, calls)
        if _on(clock, _u16(rec, 0x18)):
            mp_add_capped(st, 1, calls)
        if st["worn"][SHIELD_SLOT] == EARTH_SHIELD and st["sky"] and clock % 900 == 0:
            mp_add_capped(st, 1, calls)
    for k in range(7):
        if st["worn"][k] == NONE:
            continue
        rec = armour[st["worn"][k] - ARMOUR_FIRST]
        if _on(clock, _u16(rec, 0x14)):              # regen_hp
            hp_add_capped(st, 1, calls)
        if _on(clock, _u16(rec, 0x16)):
            hp_add_capped(st, -1, calls)
        if _on(clock, _u16(rec, 0x18)):              # regen_mp
            mp_add_capped(st, 1, calls)
        if _on(clock, _u16(rec, 0x1A)):
            mp_add_capped(st, -1, calls)
    if st["weapon"] == EVIL_CRESCENT and clock % 150 == 0:
        if rand() >> 12 == 0:
            st["paralysis"] = 200
    if st["worn"][SHIELD_SLOT] == GROUNDAL_SHIELD:
        calls.append(("blend",) + GROUNDAL_BLEND)
    if EVIL_RING in (st["worn"][5], st["worn"][6]):
        if rand() >> 7 == 0:
            st["poison"] = 0x384
    st["clock"] = (clock + 1) & 0xFFFFFFFF


# --- state ---------------------------------------------------------------------

def _at(a):
    return a - 0x80000000


def state_of(ram):
    h = lambda a: struct.unpack_from("<H", ram, _at(a))[0]
    return {"clock": struct.unpack_from("<I", ram, _at(CLOCK))[0],
            "weapon": ram[_at(WEAPON)], "worn": list(ram[_at(WORN):_at(WORN) + 7]),
            "hp": h(HP), "hp_max": h(HP_MAX), "mp": h(MP), "mp_max": h(MP_MAX),
            "sky": ram[_at(SKY_ON)], "paralysis": h(PARALYSIS), "poison": h(POISON)}


def put(ram, st):
    """What the stretch writes, back into a RAM image."""
    struct.pack_into("<I", ram, _at(CLOCK), st["clock"])
    for a, k in ((HP, "hp"), (MP, "mp"), (PARALYSIS, "paralysis"), (POISON, "poison")):
        struct.pack_into("<H", ram, _at(a), st[k] & 0xFFFF)


def pointers_check(out=sys.stdout):
    """The snapshots' held_item_record and seven armour pointers against
    equip_weapon's (0x8002bee4) and equip_armour's (0x8002bc20..) rule."""
    import memcard
    ok = n = 0
    for path in memcard._snapshots():
        d = open(path, "rb").read()
        w = d[_at(WEAPON)]
        if w != NONE:
            n += 1
            ok += struct.unpack_from("<I", d, _at(HELD_RECORD))[0] == WEAPON_TABLE + 68 * w
        for k in range(7):
            b = d[_at(WORN) + k]
            p = struct.unpack_from("<I", d, _at(RECORDS) + 4 * k)[0]
            n += 1
            ok += p == (0 if b == NONE else ARMOUR_BASE + 32 * b)
    print(f"  the snapshots' record pointers as equip_weapon and equip_armour "
          f"make them: {ok} of {n}", file=out)
    return ok == n


# --- against the game ----------------------------------------------------------

def _vary(ram, rng, weapons):
    """A case laid into a snapshot: the weapon, the seven worn bytes, the
    clock, HP and MP, sky_on, the two timers. Returns the LCG's seed."""
    r = rng.random()
    if r < 0.25:
        w = NONE
    elif r < 0.5:
        w = rng.choice([0x0F, 0x10, 0x11, EVIL_CRESCENT])
    else:
        w = rng.randrange(34)
    ram[_at(WEAPON)] = w
    if w != NONE:                     # equip_weapon's store, 0x8002bee4
        struct.pack_into("<I", ram, _at(HELD_RECORD), WEAPON_TABLE + 68 * w)
    special = {2: [EARTH_SHIELD, GROUNDAL_SHIELD, 0x39], 5: [EVIL_RING, 0x54, 0x58, 0x5C],
               6: [EVIL_RING, 0x54, 0x58, 0x5C]}
    for k in range(7):
        r = rng.random()
        if r < 0.35:
            b = NONE
        elif r < 0.65 and k in special:
            b = rng.choice(special[k])
        elif r < 0.93:
            b = rng.choice(KINDS[k])
        else:
            b = rng.randrange(ARMOUR_FIRST, 100)
        ram[_at(WORN) + k] = b
    periods = [60, 90, 150, 240, 900]
    c = rng.random()
    if c < 0.5:
        clock = rng.choice(periods) * rng.randrange(0, 200)
    elif c < 0.55:
        clock = (0xFFFFFFFF - rng.randrange(0, 4)) & 0xFFFFFFFF
    else:
        clock = rng.randrange(0, 40000)
    struct.pack_into("<I", ram, _at(CLOCK), clock)
    for at_max, at_now in ((HP_MAX, HP), (MP_MAX, MP)):
        most = rng.choice([30, 50, 57, rng.randrange(1, 1000)])
        now = rng.choice([0, 1, 2, most, most - 1, most + 1, rng.randrange(0, most + 1)])
        struct.pack_into("<H", ram, _at(at_max), most)
        struct.pack_into("<H", ram, _at(at_now), max(now, 0))
    ram[_at(SKY_ON)] = rng.choice([0, 1, 1])
    struct.pack_into("<H", ram, _at(PARALYSIS), rng.choice([0, 0, 5, 200]))
    struct.pack_into("<H", ram, _at(POISON), rng.choice([0, 0, 31, 0x384]))
    if rng.random() < 0.3:            # a first draw under 128: the ring's and
        return seed_for(rng.randrange(0, 128) | rng.choice([0, 0x8000]))   # the crescent's
    return rng.randrange(1, 1 << 32)


LCG_A, LCG_C = 0x41C64E6D, 0x3039
LCG_INV = pow(LCG_A, -1, 1 << 32)


def seed_for(top):
    """A seed whose first rand() is `top` & 0x7fff: the LCG run back a step."""
    nxt = (top << 16) | 0x1234
    return ((nxt - LCG_C) * LCG_INV) & 0xFFFFFFFF


def _game(ram, seed):
    """The game's own stretch over `ram`: (the RAM after, the calls, the LCG)."""
    import levelstate
    import magic
    import mipsrun
    cpu = mipsrun.CPU(ram)
    # the seven pointers as the game's own equip_armour makes them, from the
    # worn bytes laid in (its first slot written back as it was)
    cpu.call(EQUIP_ARMOUR, ram[_at(WORN)], 0)
    before = bytearray(cpu.ram)
    lcg = levelstate.Lcg(seed)
    calls = []
    cpu.hooks[RAND] = lambda c: lcg()

    def blend(c):
        sp = c.r[29]
        calls.append(("blend", c.r[4] & 0xFF, c.r[5] & 0xFF, c.r[6] & 0xFF,
                      c.r[7] & 0xFFFF, c.rd(sp + 0x10, 4) & 0xFFFF, c.rd(sp + 0x14, 4)))
    cpu.hooks[BLEND] = blend
    cpu.hooks[PLAYER_THROW] = lambda c: calls.append(("throw", c.r[4]))
    magic._stretch(cpu, START, END)
    return before, cpu.ram, calls, lcg


def _diff(a, b):
    """Offsets that differ, outside the 4 KB of stack below mipsrun's."""
    import mipsrun
    lo, hi = _at(mipsrun.STACK - 0x1000), _at(mipsrun.STACK)
    out = []
    for o in range(0, len(a), 0x1000):
        if a[o:o + 0x1000] != b[o:o + 0x1000]:
            out += [i for i in range(o, min(o + 0x1000, len(a)))
                    if a[i] != b[i] and not lo <= i < hi]
    return out


def check(out=sys.stdout, per=200, rows=None):
    import levelstate
    import memcard
    weapons, armour = tables()
    rng = random.Random(0x2580)
    ok = n = 0
    seen = {"hp+": 0, "hp-": 0, "mp+": 0, "mp-": 0, "throw": 0, "blend": 0,
            "paralysis": 0, "poison": 0, "earth": 0, "rand": 0}
    first = None
    for path in memcard._snapshots():
        base = bytearray(open(path, "rb").read())
        for _ in range(per):
            ram = bytearray(base)
            seed = _vary(ram, rng, weapons)
            before, after, g_calls, g_lcg = _game(ram, seed)
            st = state_of(before)
            st0 = dict(st, worn=list(st["worn"]))
            lcg = levelstate.Lcg(seed)
            drawn = []

            def rand():
                v = lcg()
                drawn.append(v)
                return v
            m_calls = []
            tick(st, weapons, armour, rand, m_calls)
            want = bytearray(before)
            put(want, st)
            bad = _diff(want, after)
            same = not bad and [tuple(c) for c in m_calls] == g_calls \
                and lcg.next == g_lcg.next
            n += 1
            ok += same
            if not same and first is None:
                first = (f"{os.path.basename(path)}: {len(bad)} bytes "
                         f"{[hex(0x80000000 + i) for i in bad[:6]]}; calls game "
                         f"{g_calls} model {m_calls}; state {st0}")
            seen["hp+"] += st["hp"] > st0["hp"]
            seen["hp-"] += st["hp"] < st0["hp"]
            seen["mp+"] += st["mp"] > st0["mp"]
            seen["mp-"] += st["mp"] < st0["mp"]
            seen["throw"] += any(c[0] == "throw" for c in m_calls)
            seen["blend"] += any(c[0] == "blend" for c in m_calls)
            crescent = st0["weapon"] == EVIL_CRESCENT and st0["clock"] % 150 == 0
            ring = EVIL_RING in st0["worn"][5:7]
            seen["paralysis"] += bool(crescent and drawn and drawn[0] >> 12 == 0)
            seen["poison"] += bool(ring and drawn and drawn[-1] >> 7 == 0)
            seen["earth"] += st0["weapon"] != NONE and st0["sky"] != 0 \
                and st0["worn"][SHIELD_SLOT] == EARTH_SHIELD and st0["clock"] % 900 == 0
            seen["rand"] += bool(drawn)
            if rows is not None:
                rows.append({"before": st0, "rands": drawn, "after": st,
                             "calls": [list(c) for c in m_calls]})
    print(f"  the stretch against the game's own (0x80032158..0x800324d0): "
          f"{ok} of {n} runs -- fields, calls, draws and all of RAM but the stack",
          file=out)
    print("  of them: " + ", ".join(f"{v} {k}" for k, v in seen.items()), file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def export(out_dir, per=10):
    """worncheck.json: cases over every snapshot and what the model makes of
    each -- the state before, the rand values drawn, after, the calls -- for
    godot/selftest.gd. Only the model runs here; --check holds it to the game."""
    import json
    import memcard
    weapons, armour = tables()
    rng = random.Random(0x25D4)
    rows = []
    import levelstate
    for path in memcard._snapshots():
        base = bytearray(open(path, "rb").read())
        for _ in range(per):
            ram = bytearray(base)
            seed = _vary(ram, rng, weapons)
            st = state_of(ram)
            st0 = dict(st, worn=list(st["worn"]))
            lcg = levelstate.Lcg(seed)
            drawn = []

            def rand():
                v = lcg()
                drawn.append(v)
                return v
            calls = []
            tick(st, weapons, armour, rand, calls)
            rows.append({"before": st0, "rands": drawn, "after": st,
                         "calls": [list(c) for c in calls]})
    out = os.path.join(out_dir, "worncheck.json")
    with open(out, "w") as fh:
        json.dump({"_note": "tools/worn.py's player_controller tail over the snapshots",
                   "rows": rows}, fh, separators=(",", ":"))
    return out


def show(out=sys.stdout):
    import equip
    names = equip.item_names()
    for i, p in equip.regen():
        what = "  ".join(f"{k} every {v}" for k, v in p.items())
        print(f"  {i:#04x} {names.get(i, ''):<20s} {what}", file=out)


if __name__ == "__main__":
    if "--check" in sys.argv:
        a = pointers_check()
        b = check()
        sys.exit(0 if a and b else 1)
    print(__doc__)
    show()
