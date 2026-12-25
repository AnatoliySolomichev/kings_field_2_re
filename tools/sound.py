#!/usr/bin/env python3
"""What the game asks the sound chip for, and when: GAME.EXE's own sound calls.

    python3 tools/sound.py              the record table, and the model against
                                        the game's own, run by run
    python3 tools/sound.py --check      the counts alone
    python3 tools/sound.py records      the 528 records, the ones in use

Every sound the game makes goes through **`sound_play(sound, left, right,
note)`** (`0x80015790`), and every one of its callers is a few instructions
over it. What it hands the library is the whole of the game's part; from
there it is libsnd's `SsUtKeyOn` (`0x8006dce8`), whose voices and registers
are the next layer (FORMATS.md, "The sounds played").

**The record table.** `init_level_state` copies FDAT entry 97's eighth
length-prefixed block -- 5280 bytes, **528 records of ten** -- to
`0x801b0fec`, after the scenes' table and before `seq_index`. A record is
five halfwords: `+0` the bank's slot (-1: no sound), `+2` the program, `+4`
the tone, `+6` the note, `+8` 0 in all 528. A sound number is its index.

**`sound_play`**:

```
nothing for sound 0xff, nor while the effects' volume (0x801b25db) is 0
r = record[sound & 0x3ff];          nothing when its slot is -1
bank = 0x801b0a2c + 8 * slot        -- but sounds 0x60..0x8f take slot 2's,
                                       the weapon's: their +0 is which weapon
                                       bank (equip_weapon loads pair +0 + 0x2f)
nothing when the bank's vab id (+4) is -1 (none) or 0xfe (still loading)
left, right = left * vol >> 7, right * vol >> 7
note = note + r[+6], held to 0..0x7f
SpuGetAllKeysStatus (0x800661b4); from voice 22 down to 0, the first whose
status is 0 -- off and silent -- and then, once:
SsUtKeyOn(vab, r[+2], r[+4], note, 0, left, right)
```

so a sound is dropped when voices 0 to 22 are all sounding or keyed; voice
23 is never looked at, and which voice the library takes is its own choice.

**`sound_play_2d(sound, v)`** (`0x8001576c`) is `sound_play(sound, v, v, 0)`.
**`sound_play_3d(sound, pos, -, far, fade, note)`** (`0x80015410`), against
the listener `audio_listener_set` keeps (`0x801b0a10`: the eye, and the
view's yaw at `0x801b0a24`):

```
d = isqrt(dx^2 + dy^2 + dz^2) << 3,  each of dx, dy, dz (pos - eye) >> 3
nothing unless d < far; g = ((fade - d) << 7) / fade, nothing unless > 0,
held to 0x7f
both = g + (0x7f - g) / 4,  or with 0x8000 in the sound
       g + 0x20 + (0x7f - g) / 2 held to 0x7f
a = vec_angle(dx, dz) - yaw, in 0..0xfff
s = ((both * sin(a)) >> 12) * (0x7f - g) / 128        (toward 0)
a below 0x800: right = both - s; else left = both + s
sound_play(sound & 0xfff, left, right, note); 1
```

The third argument is never read. **`sound_cue_at(sound, pos, -, note)`**
(`0x80015654`) passes far 0x5000 and fade 0x4800; **`sound_cue_far`** (`0x80015688`) passes
its own. **`object_sound(r, sound)`** (`0x8004482c`) is `sound_cue_at` at the
object's place (`r + 0x14`), note 0. **`landing_sound(v)`** (`0x8002ed1c`):
at 0x140 or faster, sound 7 at `min(v - 0x140, 0x380) >> 3` + 0x20.
**`sound_key_fits`** (`0x8005bd34`) is sound 0x10 at 0x64. **`ui_sound(m)`**
(`0x8002792c`), the menus': 0xc, 0xd and 0xe play sound m at 0x38 both
ears; 9 plays sound 9 at the right ear 0x48, waits two VSyncs and plays it
at the left; any other m nothing. **`actor_step_sound(a)`** (`0x80050010`):
sound `kind[+4] + 0xf0` at the creature's place (`+0x2c`), the note
`clamp(0x10 - (s16 a[+0x4a] >> 8), -12, 12) - 2 + (rand() * 5 >> 15)`
(`actor_step_note`, `0x8004ffa0`) -- higher the smaller it is drawn -- through `sound_cue_far`
far 0x6000 and fade 0x7800 when the creature's flags (`+0x28`) have
0x800000, else `sound_cue_at`.

**How it is held to the game.** `check()` runs GAME.EXE's own routines with
`tools/mipsrun.py` over every snapshot, with the effects' volume, the
listener, the banks' vab ids and the voices' status at random -- the two
library calls stood in for, their arguments logged -- and every call's
arguments must be the model's, in order: which sound, which bank, program,
tone, note and both levels, or nothing.
"""
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")

RECORDS = 0x801B0FEC           # 528 x 10, FDAT 97's eighth block
RECORD_COUNT = 528
RECORD_BLOCK = 7
BANKS = 0x801B0A2C             # 8 bytes a slot: +0 the region, +4 the vab id
WEAPON_BANK = 0x801B0A3C       # slot 2's
SFX_VOLUME = 0x801B25DB        # menu_sound's first slider, 0..0x80
LISTENER = 0x801B0A10          # x, y, z, w; the layer at +0x10
LISTENER_YAW = 0x801B0A24

SOUND_PLAY = 0x80015790
SOUND_PLAY_2D = 0x8001576C
SOUND_PLAY_3D = 0x80015410
SOUND_CUE_AT = 0x80015654
SOUND_CUE_FAR = 0x80015688     # sound_cue_far
OBJECT_SOUND = 0x8004482C
LANDING_SOUND = 0x8002ED1C
SOUND_KEY_FITS = 0x8005BD34
UI_SOUND = 0x8002792C
ACTOR_STEP_SOUND = 0x80050010
KEYS_STATUS = 0x800661B4       # libspu SpuGetAllKeysStatus
KEY_ON = 0x8006DCE8            # libsnd SsUtKeyOn
VSYNC = 0x8007910C
RAND = 0x800796C0

VOICES = 24
NONE, LOADING = -1, 0xFE


def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def s32(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def tdiv(a, b):
    """C's division: toward zero."""
    q = abs(a) // abs(b)
    return q if (a < 0) == (b < 0) else -q


_REC = None


def records():
    """The 528 records off the disc: (slot, program, tone, note, pad)."""
    global _REC
    if _REC is None:
        from tarc import TArc
        import fdat
        import placement
        raw = TArc(placement.FDAT).raw(97)
        o, n = fdat.chain(raw)[RECORD_BLOCK]
        t = raw[o:o + n]
        _REC = [struct.unpack_from("<5h", t, 10 * i) for i in range(n // 10)]
    return _REC


WEAPON_SOUNDS = 0x80011760      # a byte a weapon, equip_weapon copies it to its frame


def weapon_sounds():
    """The weapons' sound bytes (0x80011760, 32 of them, off GAME.EXE):
    equip_weapon loads pair sound_records[0x60 + b].slot + 0x2f into slot 2
    for a byte b not 0xff -- ten weapons have one."""
    import disasm
    import mips
    base, _e, text = disasm.load_text(mips.load("game").path)
    return list(text[WEAPON_SOUNDS - base:WEAPON_SOUNDS - base + 32])


def spell_sounds():
    """spell_table's +2 for each of the 96 spells (tools/spells.py): b, whose
    record 0x90 + b names the slot set_spell_a or set_spell_b loads (pair
    slot + 0x5e), 0xff none -- ten spells have one."""
    import spells
    return [r[2] for r in spells.rows()]


def type_tones():
    """Each level's object type rows' +0xf, the sound object_sound is handed
    by the doors' arms (and the lifts', the gate's): {level: [332 bytes]},
    the 300 shared rows and the 32 the level brings (tools/objops.py)."""
    import objops
    return {str(lv): [r[0xF] for r in objops.type_rows(level=lv)] for lv in range(28)}


# --- the model ----------------------------------------------------------------

class World:
    """What the routines read: the effects' volume, the banks' vab ids by
    slot, the voices' status (SpuGetAllKeysStatus' 24 bytes), the listener,
    and rand(). `calls` collects what reaches the library and the VSyncs."""

    def __init__(self, volume=0x80, banks=None, status=None, listener=(0, 0, 0),
                 yaw=0, rand=None):
        self.volume = volume
        self.banks = banks if banks is not None else {}
        self.status = status if status is not None else [0] * VOICES
        self.listener = listener
        self.yaw = yaw
        self.rand = rand
        self.calls = []

    def vab(self, slot):
        return self.banks.get(slot, NONE)


def sound_play(w, sound, left, right, note):
    """0x80015790."""
    if sound == 0xFF or w.volume == 0:
        return
    sound &= 0x3FF
    r = records()[sound]
    if r[0] == -1:
        return
    slot = 2 if 0x60 <= sound < 0x90 else r[0]
    vab = w.vab(slot)
    if vab in (NONE, LOADING):
        return
    left = s16((left * w.volume) >> 7)
    right = s16((right * w.volume) >> 7)
    note = min(max(note + r[3], 0), 0x7F)
    w.calls.append(("status",))
    for v in range(22, -1, -1):
        if w.status[v] == 0:
            w.calls.append(("key_on", vab, r[1], r[2], note, 0, left, right))
            return


def sound_play_2d(w, sound, v):
    """0x8001576c."""
    sound_play(w, sound, v, v, 0)


def sound_play_3d(w, sound, pos, far, fade, note):
    """0x80015410; 1 when it went on to sound_play, else 0."""
    from movement import game_isqrt, game_sin, vec_angle
    lx, ly, lz = w.listener
    dx, dy, dz = pos[0] - lx, pos[1] - ly, pos[2] - lz
    sq = s32(s32((dx >> 3) * (dx >> 3)) + s32((dy >> 3) * (dy >> 3))
             + s32((dz >> 3) * (dz >> 3)))
    d = s32(game_isqrt(sq) << 3)
    if not d < far:
        return 0
    g = tdiv(s32((fade - d) << 7), fade)
    if g <= 0:
        return 0
    g = min(g, 0x7F)
    if sound & 0x8000:
        both = min(g + 0x20 + tdiv(0x7F - g, 2), 0x7F)
    else:
        both = g + ((0x7F - g) >> 2)
    a = vec_angle(dx, dz) - w.yaw
    if a < 0:
        a += 0x1000
    s = tdiv(((both * game_sin(a)) >> 12) * (0x7F - g), 128)
    left = right = both
    if a < 0x800:
        right = both - s
    else:
        left = both + s
    sound_play(w, sound & 0xFFF, left, right, note)
    return 1


def sound_cue_at(w, sound, pos, note):
    """0x80015654."""
    return sound_play_3d(w, sound, pos, 0x5000, 0x4800, note)


def object_sound(w, pos, sound):
    """0x8004482c: at the object's +0x14, note 0."""
    return sound_cue_at(w, sound, pos, 0)


def landing_sound(w, v):
    """0x8002ed1c."""
    if v < 0x140:
        return
    sound_play_2d(w, 7, (min(v - 0x140, 0x380) >> 3) + 0x20)


def sound_key_fits(w):
    """0x8005bd34."""
    sound_play_2d(w, 0x10, 0x64)


def ui_sound(w, mode):
    """0x8002792c."""
    if mode in (0xC, 0xD, 0xE):
        sound_play(w, mode, 0x38, 0x38, 0)
    elif mode == 9:
        sound_play(w, 9, 0, 0x48, 0)
        w.calls.append(("vsync",))
        w.calls.append(("vsync",))
        sound_play(w, 9, 0x48, 0, 0)


def step_note(w, size):
    """0x8004ffa0: size the creature's +0x4a."""
    n = min(max(0x10 - (s16(size) >> 8), -12), 12)
    r = w.rand()
    w.calls.append(("rand", r))
    return n - 2 + ((r * 5) >> 15)


def actor_step_sound(w, kind_sound, pos, flags, size):
    """0x80050010: kind_sound the kind's +4."""
    note = step_note(w, size)
    if flags & 0x800000:
        sound_play_3d(w, kind_sound + 0xF0, pos, 0x6000, 0x7800, note)
    else:
        sound_cue_at(w, kind_sound + 0xF0, pos, note)


# --- the game's own -------------------------------------------------------------

def _machine(ram, w):
    """A CPU over the snapshot with `w` laid into RAM and the library stood in
    for, logging into w.calls as the model does."""
    import mipsrun
    cpu = mipsrun.CPU(ram)
    cpu.wr(SFX_VOLUME, 1, w.volume)
    for s in range(0xB3):
        cpu.wr(BANKS + 8 * s + 4, 2, w.vab(s))
    for i, v in enumerate(w.listener):
        cpu.wr(LISTENER + 4 * i, 4, v)
    cpu.wr(LISTENER_YAW, 2, w.yaw)
    got = []

    def status(m):
        got.append(("status",))
        for i, s in enumerate(w.status):
            m.wr(m.r[4] + i, 1, s)
        return 0

    def key_on(m):
        sp = m.r[29]
        got.append(("key_on", s16(m.r[4]), s16(m.r[5]), s16(m.r[6]), s16(m.r[7]),
                    s32(m.rd(sp + 0x10, 4)), s32(m.rd(sp + 0x14, 4)),
                    s32(m.rd(sp + 0x18, 4))))
        return 0

    def vsync(m):
        got.append(("vsync",))
        return 0

    def rand(m):
        r = w.rand()
        got.append(("rand", r))
        return r

    cpu.hooks[KEYS_STATUS] = status
    cpu.hooks[KEY_ON] = key_on
    cpu.hooks[VSYNC] = vsync
    cpu.hooks[RAND] = rand
    return cpu, got


def _world(rng):
    vol = rng.choice((0, 0x80, 0x40, rng.randrange(1, 0x81)))
    banks = {}
    for s in range(0xB3):
        banks[s] = rng.choice((NONE, LOADING, rng.randrange(16), rng.randrange(16),
                               rng.randrange(16)))
    status = [rng.choice((0, 0, 1, 2, 3)) if rng.random() < 0.6 else 1
              for _ in range(VOICES)]
    r = rng.random()
    if r < 0.12:
        status = [rng.choice((1, 2, 3)) for _ in range(VOICES)]
    elif r < 0.24:                      # only voice 23 free, which is never asked
        status = [rng.choice((1, 2, 3)) for _ in range(VOICES - 1)] + [0]
    lst = tuple(rng.randrange(0, 0x40000) for _ in range(3))
    return World(vol, banks, status, lst, rng.randrange(0x1000))


def _near(rng, w):
    """A place about the listener; one time in four turned so that its
    bearing is exactly 0, 0x400, 0x800 or 0xc00 from the view."""
    from movement import vec_angle
    lst = w.listener
    span = rng.choice((0x800, 0x2000, 0x5000, 0x8000))
    pos = tuple(c + rng.randrange(-span, span) for c in lst)
    if rng.random() < 0.25:
        a = vec_angle(pos[0] - lst[0], pos[2] - lst[2])
        w.yaw = (a - rng.choice((0, 0x400, 0x800, 0xC00))) & 0xFFF
    return pos


def _sound(rng):
    used = [i for i, r in enumerate(records()) if r[0] != -1]
    while True:
        s = rng.choice((rng.choice(used), rng.choice(used), rng.randrange(0x400),
                        0xFF, rng.randrange(0x60, 0x90), rng.randrange(0x10000)))
        if (s & 0x3FF) < RECORD_COUNT:      # past it is the bank regions' table
            return s


def _case(rng, w):
    """One routine and its arguments, at random: (name, game's args, model)."""
    k = rng.randrange(9)
    snd = _sound(rng)
    note = rng.randrange(-0x90, 0x90)
    if k == 0:
        lv, rv = rng.randrange(-0x100, 0x100), rng.randrange(-0x100, 0x100)
        return ("sound_play", (SOUND_PLAY, snd, lv, rv, note),
                lambda: sound_play(w, snd, lv, rv, note))
    if k == 1:
        v = rng.randrange(0x100)
        return ("sound_play_2d", (SOUND_PLAY_2D, snd, v),
                lambda: sound_play_2d(w, snd, v))
    pos = _near(rng, w)
    if k in (2, 3):
        far = rng.choice((0x5000, 0x6000, rng.randrange(1, 0x9000)))
        fade = rng.choice((0x4800, 0x7800, rng.randrange(1, 0x9000)))
        snd3 = snd | rng.choice((0, 0x8000))
        name, addr = (("sound_play_3d", SOUND_PLAY_3D) if k == 2
                      else ("sound_cue_far", SOUND_CUE_FAR))
        return (name, (addr, snd3, pos, rng.randrange(0x100), far, fade, note),
                lambda: sound_play_3d(w, snd3, pos, far, fade, note))
    if k == 4:
        return ("sound_cue_at", (SOUND_CUE_AT, snd, pos, 0x78, note),
                lambda: sound_cue_at(w, snd, pos, note))
    if k == 5:
        return ("object_sound", (OBJECT_SOUND, snd, pos),
                lambda: object_sound(w, pos, snd))
    if k == 6:
        v = rng.choice((rng.randrange(0x140), rng.randrange(0x140, 0x600),
                        rng.randrange(-0x200, 0x800)))
        return ("landing_sound", (LANDING_SOUND, v), lambda: landing_sound(w, v))
    if k == 7:
        m = rng.choice((9, 0xC, 0xD, 0xE, rng.randrange(0x20)))
        return ("ui_sound", (UI_SOUND, m), lambda: ui_sound(w, m))
    ks = rng.randrange(0x100)
    flags = rng.choice((0, 0x800000, rng.randrange(1 << 32)))
    size = rng.randrange(0x10000)
    return ("actor_step_sound", (ACTOR_STEP_SOUND, ks, pos, flags, size),
            lambda: actor_step_sound(w, ks, pos, flags, size))


def _run(cpu, args):
    """Lay a call's pointed-at bytes where the routine wants them and run it."""
    addr = args[0]
    POS, ACTOR, KIND, OBJ = 0x801FE000, 0x801FE100, 0x801FE200, 0x801FE300
    if addr in (SOUND_PLAY_3D, SOUND_CUE_FAR, SOUND_CUE_AT):
        snd, pos = args[1], args[2]
        for i, c in enumerate(pos):
            cpu.wr(POS + 4 * i, 4, c)
        rest = [a & 0xFFFFFFFF for a in args[3:]]
        if addr == SOUND_CUE_AT:
            cpu.call(addr, snd, POS, rest[0], rest[1])
        else:
            cpu.call(addr, snd, POS, rest[0], rest[1], rest[2], rest[3])
        return
    if addr == OBJECT_SOUND:
        snd, pos = args[1], args[2]
        for i, c in enumerate(pos):
            cpu.wr(OBJ + 0x14 + 4 * i, 4, c)
        cpu.call(addr, OBJ, snd)
        return
    if addr == ACTOR_STEP_SOUND:
        ks, pos, flags, size = args[1:]
        cpu.wr(KIND + 4, 1, ks)
        cpu.wr(ACTOR + 0x60, 4, KIND)
        cpu.wr(ACTOR + 0x28, 4, flags)
        cpu.wr(ACTOR + 0x4A, 2, size)
        for i, c in enumerate(pos):
            cpu.wr(ACTOR + 0x2C + 4 * i, 4, c)
        cpu.call(addr, ACTOR)
        return
    cpu.call(addr, *[a & 0xFFFFFFFF for a in args[1:]])


def game_check(out=sys.stdout, per=60, seed=0x50D):
    import memcard
    rng = random.Random(seed)
    ok = n = 0
    played = 0
    names = {}
    first = None
    for path in memcard._snapshots():
        ram = open(path, "rb").read()
        for _ in range(per):
            w = _world(rng)
            rs = random.Random(rng.randrange(1 << 30))
            seq = [rs.randrange(0x8000) for _ in range(4)]
            w.rand = iter(seq).__next__
            name, args, model = _case(rng, w)
            cpu, got = _machine(ram, w)
            w.rand = iter(seq).__next__
            _run(cpu, args)
            w.rand = iter(seq).__next__
            w.calls = []
            model()
            n += 1
            names[name] = names.get(name, 0) + 1
            if got == w.calls:
                ok += 1
                played += any(c[0] == "key_on" for c in got)
            elif first is None:
                first = f"{os.path.basename(path)} {name}{args[1:]}: game {got} model {w.calls}"
    print(f"  the sound calls, GAME.EXE's own over every snapshot: {ok} of {n} runs "
          f"alike -- every call to SpuGetAllKeysStatus, SsUtKeyOn (bank, program, "
          f"tone, note, both levels), VSync and rand, in order; {played} of them "
          f"keyed a voice on", file=out)
    print("  " + ", ".join(f"{k} {v}" for k, v in sorted(names.items())), file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def table_check(out=sys.stdout):
    """The 528 records against every snapshot's RAM at 0x801b0fec."""
    import memcard
    want = b"".join(struct.pack("<5h", *r) for r in records())
    ok = n = 0
    for path in memcard._snapshots():
        ram = open(path, "rb").read()
        o = RECORDS & 0x1FFFFF
        n += 1
        ok += ram[o:o + len(want)] == want
    print(f"  the record table off FDAT 97's eighth block, against every snapshot: "
          f"{ok} of {n} alike, {len(want)} bytes each", file=out)
    return ok == n


def check(out=sys.stdout):
    a = table_check(out)
    b = game_check(out)
    return a and b


def export(out_dir, n=400, seed=0x50D2):
    """sound.json -- the 528 records, for godot/sound.gd, and libsnd's pitch
    table with what is about it, for godot/audio.gd -- and
    soundcheck.json, for godot/selftest.gd: the model's runs of every routine
    with the world at random (as game_check draws them) and the calls each
    made."""
    import json
    import libsnd
    import spu
    with open(os.path.join(out_dir, "sound.json"), "w") as fh:
        json.dump({"records": [list(r) for r in records()],
                   "pitch": libsnd.pitch_table(),
                   "weapon_sound": weapon_sounds(), "spell_sound": spell_sounds(),
                   "type_tone": type_tones(),
                   "reverb": {e: spu.reverb_writes(e) for e in ("game", "open")}},
                  fh, separators=(",", ":"))
    rng = random.Random(seed)
    cases = []
    for _ in range(n):
        w = _world(rng)
        seq = [rng.randrange(0x8000) for _ in range(4)]
        name, args, model = _case(rng, w)
        w.rand = iter(seq).__next__
        w.calls = []
        model()
        cases.append({"name": name, "args": [list(a) if isinstance(a, tuple) else a
                                             for a in args[1:]],
                      "volume": w.volume, "banks": [w.vab(k) for k in range(0xB3)],
                      "status": w.status, "listener": list(w.listener), "yaw": w.yaw,
                      "rand": seq, "calls": [list(c) for c in w.calls]})
    path = os.path.join(out_dir, "soundcheck.json")
    with open(path, "w") as fh:
        json.dump({"cases": cases}, fh, separators=(",", ":"))
    return path


def show(out=sys.stdout):
    rec = records()
    used = [(i, r) for i, r in enumerate(rec) if r[0] != -1]
    print(f"{len(rec)} records, {len(used)} with a sound", file=out)
    for i, r in used:
        print(f"  {i:#05x}  slot {r[0]:3d}  program {r[1]}  tone {r[2]:2d}  note {r[3]}",
              file=out)


if __name__ == "__main__":
    if "records" in sys.argv[1:]:
        show()
        sys.exit(0)
    sys.exit(0 if check() else 1)
