#!/usr/bin/env python3
"""libsnd's voices as GAME.EXE links them: what SsUtKeyOn writes for the SPU.

    python3 tools/libsnd.py             the model against the library's own code,
                                        run by run
    python3 tools/libsnd.py --check     the counts alone

`sound_play` (tools/sound.py) ends in **`SsUtKeyOn(vab, program, tone,
note, fine, left, right)`** (`0x8006dce8`). This is what that does, read off
the library's code in GAME.EXE -- the Sony library, which the port's share
leaves out of its count, but whose numbers are the sound: which voice, its
pitch, both volumes, its envelope and its sample.

The library keeps its voices in RAM, and the model runs on the same bytes:

```
0x8009e9dc + 52 v   the voice table, 24 voices (0x801b2684 of them in use):
                    +0 the sample (the tone's vag), +2 its age, +4 the pitch,
                    +6 0x7fff at a key-on, +0xc the note, +0xe 0x21 (SsUtKeyOn's
                    mark; a sequence's channel otherwise), +0x10 the program's
                    index, +0x12 the program, +0x14 the tone, +0x16 the vab,
                    +0x18 the priority, +0x1b 0 off, 1 on, 2 noise
0x8009e844 + 16 v   the voice's registers as they will go to the SPU: +0 and
                    +2 the volumes, +4 the pitch, +6 the sample's address / 8,
                    +8 and +0xa the ADSR
0x8009e9c4 + v      which of them changed: 1 2 4 the volumes and pitch, 8 the
                    address, 0x10 0x20 the ADSR
0x8009f0f0/f8       the voices to key on (0..15, 16..23); 0x801e82f8/8300 the
                    ones to key off, which a key-on clears; 0x8009f100/108 the
                    reverb's
0x80185d90/7c/98    the open bank's header, programs and tones (per vab id at
                    0x800c88c4, 0x800c8728, 0x800c890c; open while 0x801b56bc
                    + id is 1)
```

**SsUtKeyOn**: nothing (-1) while another call is inside (`0x80185d68`),
for a vab id past 15 or not open, or a program at or past `0x80185d70`.
The pan and the level from the two volumes -- alike: pan 0x40 and the
level `left`; right the quieter: pan `(right << 6) / left`, level `left`;
else pan `0x7f - (left << 6) / right`, level `right`. The program's volume
(+1) and pan (+4); the tone -- `16 * the program's index (+8) + tone` in
the tone table -- its priority, mode, volume, pan, centre, shift and sample
(+0, +1, +2, +3, +4, +5, +0x16); no sample, nothing. Then the voice
(`sub_80069dbc`): the first in use whose state is off and whose +6 is 0,
else the lowest priority below the tone's -- among equals the smallest +6,
then the oldest -- and none if no voice's priority is at or below the
tone's; every voice ages a step, the chosen one to 0, its priority the
tone's, and a noise voice taken over turns the noise off everywhere
(`0x8006ed70`, the SPU's 0x1f801d94). Its table entry; the sample's address
from the program table (vag 2k + 1 at program k's +0xc, 2k + 2 at +0xe, as
SsVabOpenHead left them) and the ADSR off the tone (+0x10, +0x12 plus
`0x800c8904`) (`sub_8006a6d8`), the voice's bit out of sixteen masks at
`0x8009eec4`. Then for a sample of 0xff the noise (`sub_8006a910`), else
the pitch and the volumes (`sub_8006a060`):

```
pitch  sub_8006b0a8: f = fine + shift; o = f >> 3, past 15 o - 16 and a
       carry; n = note + 0x3c - centre + carry;  table[n % 12][o] at
       0x8008363c (16 halfwords a semitone) << (n / 12 - 5), or >> when
       below 0
level  v = level * 16383 * vab master volume / 0x3f01
       v = v * program volume * tone volume / 0x3f01
       both v (a sequence would take its own two volumes here; 0x21 skips)
       then three pans, the tone's, the program's and the call's: below 0x40
       the right times pan / 0x3f, else the left times (0x7f - pan) / 0x3f
       mono (0x8014f15c 1): both the louder
       left, right = l * l / 0x3fff, r * r / 0x3fff
```

-- written to the voice's registers, its bits 7 set, the pitch into the
table, the state 1, the voice into the key-on mask and out of the key-off
one, and into the reverb's or out by the tone's mode & 4.

**How it is held to the game.** `check()` runs the library's own
`SsUtKeyOn` with `tools/mipsrun.py` over every snapshot -- the banks the
snapshot has open, every voice's table entry at random -- and all of the
library's state above must come out byte for byte the model's, the SPU's
noise register written alike, and the answer.
"""
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

KEY_ON = 0x8006DCE8
VOICES_IN_USE = 0x801B2684
BUSY = 0x80185D68
VOICE = 0x8009E9DC                 # 52 bytes a voice
STRIDE = 52
REGS = 0x8009E844                  # 16 bytes a voice
DIRTY = 0x8009E9C4
MASKS16 = 0x8009EEC4               # sixteen words
KON_LO, KON_HI = 0x8009F0F0, 0x8009F0F8
KOFF_LO, KOFF_HI = 0x801E82F8, 0x801E8300
REV_LO, REV_HI = 0x8009F100, 0x8009F108
HDR_OF, PROG_OF, TONE_OF = 0x800C88C4, 0x800C8728, 0x800C890C
OPEN = 0x801B56BC
PROGS_MAX = 0x80185D70
CUR_HDR, CUR_PROG, CUR_TONE = 0x80185D90, 0x80185D7C, 0x80185D98
ADSR2_ADD = 0x800C8904
MONO = 0x8014F15C
PITCH_TABLE = 0x8008363C
SEQ_TABLE = 0x801E6CF8             # a sequence's record, by its number
SPU_BASE = 0x80082E28              # the word holding 0x1f801c00
NOISE_LO, NOISE_HI = 0x1F801D94, 0x1F801D96
SPUCNT = 0x1F801DAA

# the library's scratch record for the call ("_svm_cur"), 0x801b569c..
CUR = 0x801B569C


def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def s32(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v & 0x80000000 else v


def tdiv(a, b):
    q = abs(a) // abs(b)
    return q if (a < 0) == (b < 0) else -q


def tmod(a, b):
    return a - tdiv(a, b) * b


class Mem:
    """RAM to read and write, by address: a snapshot's bytes, and the SPU's
    registers kept apart (`io`, read as 0 as mipsrun has them, every write
    logged)."""

    def __init__(self, ram):
        self.ram = bytearray(ram)
        self.io = []

    def rd(self, a, n):
        p = a & 0x1FFFFFFF
        if p >= 0x800000:
            return 0
        p &= 0x1FFFFF
        return int.from_bytes(self.ram[p:p + n], "little")

    def wr(self, a, n, v):
        p = a & 0x1FFFFFFF
        if p >= 0x800000:
            self.io.append((a, n, v & ((1 << (8 * n)) - 1)))
            return
        p &= 0x1FFFFF
        self.ram[p:p + n] = (v & ((1 << (8 * n)) - 1)).to_bytes(n, "little")

    def u8(self, a):
        return self.rd(a, 1)

    def u16(self, a):
        return self.rd(a, 2)

    def h16(self, a):
        return s16(self.rd(a, 2))

    def u32(self, a):
        return self.rd(a, 4)


def _v(voice, off):
    return VOICE + STRIDE * voice + off


def vab_select(m, vab, prog):
    """0x8006ee9c: the bank's three tables and the program's index; False if
    the bank is not open or the program past its count."""
    if (vab & 0xFFFF) >= 0x10:
        return False
    a0 = s16(vab)
    if m.u8(OPEN + a0) != 1:
        return False
    a1 = s16(prog)
    if not a1 < m.h16(PROGS_MAX):
        return False
    hdr = m.u32(HDR_OF + 4 * a0)
    pr = m.u32(PROG_OF + 4 * a0)
    to = m.u32(TONE_OF + 4 * a0)
    m.wr(CUR + 0x1, 1, vab)            # 0x801b569d
    m.wr(CUR + 0x6, 1, prog)           # 0x801b56a2
    m.wr(CUR_HDR, 4, hdr)
    m.wr(CUR_PROG, 4, pr)
    m.wr(CUR_TONE, 4, to)
    m.wr(CUR + 0x7, 1, m.u8((pr + (a1 << 4) + 8) & 0xFFFFFFFF))   # 0x801b56a3, the index
    return True


def voice_alloc(m):
    """0x80069dbc: the voice the tone goes to, or the count in use for none."""
    n = m.u8(VOICES_IN_USE)
    s0, t1, t2, t3, t0 = 0x63, 0x63, 0, 0xFFFF, 0
    t4 = m.u8(CUR + 0xF)               # the tone's priority, 0x801b56ab
    a3 = 0
    while a3 < n:
        if m.u8(_v(a3, 0x1B)) == 0 and m.u16(_v(a3, 6)) == 0:
            s0 = a3
            break
        a2 = m.h16(_v(a3, 0x18))
        a0 = t4 & 0xFFFF
        if a2 < a0:
            t4 = a2
            t3 = m.u16(_v(a3, 6))
            t0 = m.u16(_v(a3, 2))
            t1 = a3
            t2 = 1
        elif a2 == a0:
            a0 = t3 & 0xFFFF
            a1 = m.u16(_v(a3, 6))
            t2 = (t2 + 1) & 0xFFFFFFFF
            if a1 < a0:
                t3 = a1
                t0 = m.u16(_v(a3, 2))
                t1 = a3
            elif a1 == a0:
                v = m.h16(_v(a3, 2))
                if s32(t0) < v:
                    t0 = v
                    t1 = a3
        a3 += 1
    if (s0 & 0xFF) == 0x63:
        s0 = t1
        if (t2 & 0xFF) == 0:
            s0 = m.u8(VOICES_IN_USE)
    n = m.u8(VOICES_IN_USE)
    if not (s0 & 0xFF) < n:
        return s0 & 0xFF
    for v in range(n):
        m.wr(_v(v, 2), 2, m.u16(_v(v, 2)) + 1)
    k = s0 & 0xFF
    m.wr(_v(k, 2), 2, 0)
    m.wr(_v(k, 0x18), 2, m.u8(CUR + 0xF))
    if m.u8(_v(k, 0x1B)) == 2:
        noise_off(m, 0xFFFFFF)
    return k


def noise_off(m, mask):
    """0x8006ed70(0, mask) through 0x8006ede8: the SPU's noise-on registers
    with `mask` taken out -- read as 0 here, as mipsrun has them."""
    base = m.u32(SPU_BASE)
    lo_at, hi_at = base + 0xCA * 2, base + 0xCB * 2
    lo = m.u16(lo_at)
    m.wr(lo_at, 2, lo & ~mask)
    hi = m.u16(hi_at)
    m.wr(hi_at, 2, hi & ~((mask >> 16) & 0xFF))


def _tone(m):
    return (m.u32(CUR_TONE) + ((m.u8(CUR + 0xC) + (m.u8(CUR + 0x7) << 4)) << 5)) & 0xFFFFFFFF


def voice_setup(m):
    """0x8006a6d8: the sample's address and the ADSR into the voice's
    registers, +6 0x7fff, the voice out of the sixteen masks."""
    v = m.h16(CUR + 0x1A)              # 0x801b56b6
    m.wr(CUR + 0x1C, 2, v << 3)        # 0x801b56b8
    m.wr(CUR + 0x1E, 2, m.u8(CUR + 0xC) + (m.u8(CUR + 0x7) << 4))   # 0x801b56ba
    m.wr(_v(v, 6), 2, 0x7FFF)
    for i in range(16):
        a = MASKS16 + 4 * i
        m.wr(a, 4, m.u32(a) & ~(1 << (m.h16(CUR + 0x1A) & 31)))
    vag = m.u16(CUR + 0x18)            # 0x801b56b4
    k = tdiv(s16(vag) - 1, 2)
    at = (m.u32(CUR_PROG) + (k << 4) + (0xC if vag & 1 else 0xE)) & 0xFFFFFFFF
    regs = REGS + 2 * m.h16(CUR + 0x1C)
    m.wr(regs + 6, 2, m.u16(at))
    vv = m.h16(CUR + 0x1A)
    m.wr(DIRTY + vv, 1, m.u8(DIRTY + vv) | 8)
    t = _tone(m)
    regs = REGS + 2 * m.h16(CUR + 0x1C)
    m.wr(regs + 8, 2, m.u16(t + 0x10))
    m.wr(regs + 0xA, 2, m.u16(t + 0x12) + m.u16(ADSR2_ADD))
    vv = m.h16(CUR + 0x1A)
    m.wr(DIRTY + vv, 1, m.u8(DIRTY + vv) | 0x30)


def note_pitch(m, note, fine):
    """0x8006b0a8: the SPU's pitch for `note` and `fine` on the tone."""
    t = _tone(m)
    f = (fine & 0xFFFF) + m.u8(t + 5)
    o = f >> 3
    carry = 0
    if not o < 0x10:
        carry = 1
        o -= 0x10
    n = s16(carry + (note + 0x3C - m.u8(t + 4)))
    q, r = tdiv(n, 12), tmod(n, 12)
    p = m.u16((PITCH_TABLE + 2 * ((r << 4) + s16(o))) & 0xFFFFFFFF)
    sh = s16(q - 5)
    if sh > 0:
        p = (p << sh) & 0xFFFFFFFF
    elif sh < 0:
        p = (p & 0xFFFF) >> (-sh)
    return p & 0xFFFF


def _pan(m, at, a1, a2, a3=None):
    """One of the three pans: below 0x40 the right scaled, else the left."""
    pan = m.u8(at)
    if pan < 0x40:
        a2 = ((a2 * pan) & 0xFFFFFFFF) // 0x3F
        if a3 is not None:
            a1 = a3
    else:
        a1 = (((a3 if a3 is not None else a1) * (0x7F - pan)) & 0xFFFFFFFF) // 0x3F
    return a1, a2


def voice_volume(m, pitch):
    """0x8006a060(1, pitch): the volumes and the pitch into the voice, its
    state on, the key-on, key-off and reverb masks."""
    hdr = m.u32(CUR_HDR)
    mv = m.u8(hdr + 0x18)
    v0 = s32(m.u8(CUR + 4) * ((mv << 14) - mv))
    a3 = tdiv(v0, 0x3F01) & 0xFFFFFFFF
    x = (a3 * m.u8(CUR + 0xA)) & 0xFFFFFFFF
    x = (x * m.u8(CUR + 0xD)) & 0xFFFFFFFF
    a2 = x // 0x3F01
    mark = m.u16(CUR + 0x16)           # 0x801b56b2
    a3 = a2
    if s16(mark) != 0x21:
        rec = (m.u32(SEQ_TABLE + 4 * (mark & 0xFF)) + 4 * 43 * ((mark >> 8) & 0xFF)) & 0xFFFFFFFF
        a3 = ((a2 * m.u16(rec + 0x74)) & 0xFFFFFFFF) // 0x7F
        a2 = ((a2 * m.u16(rec + 0x76)) & 0xFFFFFFFF) // 0x7F
    a1, a2 = _pan(m, CUR + 0xE, None, a2, a3)      # the tone's, 0x801b56aa
    a1, a2 = _pan(m, CUR + 0xB, a1, a2)           # the program's, 0x801b56a7
    a1, a2 = _pan(m, CUR + 0x5, a1, a2)           # the call's, 0x801b56a1
    if m.h16(MONO) == 1:
        if a1 < a2:
            a1 = a2
        else:
            a2 = a1
    left = ((a1 * a1) & 0xFFFFFFFF) // 0x3FFF
    right = ((a2 * a2) & 0xFFFFFFFF) // 0x3FFF
    v = m.h16(CUR + 0x1A)
    regs = REGS + 2 * ((v << 3) & 0xFFFF)
    m.wr(regs + 4, 2, pitch)
    m.wr(regs + 0, 2, left)
    m.wr(regs + 2, 2, right)
    v = m.h16(CUR + 0x1A)
    m.wr(DIRTY + v, 1, m.u8(DIRTY + v) | 7)
    m.wr(_v(m.h16(CUR + 0x1A), 4), 2, pitch)
    m.wr(_v(m.h16(CUR + 0x1A), 0x1B), 1, 1)
    v = m.h16(CUR + 0x1A)
    if v < 0x10:
        lo, hi = 1 << v, 0
    else:
        lo, hi = 0, 1 << (v - 0x10)
    if m.u8(CUR + 0x14) & 4:
        m.wr(REV_LO, 2, lo | m.u16(REV_LO))
        m.wr(REV_HI, 2, hi | m.u16(REV_HI))
    else:
        m.wr(REV_LO, 2, m.u16(REV_LO) & ~lo)
        m.wr(REV_HI, 2, m.u16(REV_HI) & ~hi)
    kl = lo | m.u16(KON_LO)
    kh = hi | m.u16(KON_HI)
    m.wr(KON_LO, 2, kl)
    m.wr(KON_HI, 2, kh)
    m.wr(KOFF_LO, 2, m.u16(KOFF_LO) & ~kl)
    m.wr(KOFF_HI, 2, m.u16(KOFF_HI) & ~kh)


def key_on(m, vab, prog, tone, note, fine, left, right):
    """0x8006dce8: the voice, or -1."""
    if m.u32(BUSY) == 1:
        return -1
    m.wr(BUSY, 4, 1)
    if not vab_select(m, s16(vab), s16(prog)):
        m.wr(BUSY, 4, 0)
        return -1
    m.wr(CUR + 0x16, 2, 0x21)          # 0x801b56b2
    m.wr(CUR + 0x2, 1, note)           # 0x801b569e
    m.wr(CUR + 0x3, 1, fine)           # 0x801b569f
    m.wr(CUR + 0xC, 1, tone)           # 0x801b56a8
    lv, rv = s16(left), s16(right)
    if lv == rv:
        m.wr(CUR + 0x5, 1, 0x40)
        m.wr(CUR + 0x4, 1, left)
    elif rv < lv:
        m.wr(CUR + 0x4, 1, left)
        m.wr(CUR + 0x5, 1, tdiv(s32(rv << 6), lv))
    else:
        m.wr(CUR + 0x4, 1, right)
        m.wr(CUR + 0x5, 1, 0x7F - tdiv(s32(lv << 6), rv))
    pr = (m.u32(CUR_PROG) + (s16(prog) << 4)) & 0xFFFFFFFF
    m.wr(CUR + 0xA, 1, m.u8(pr + 1))   # 0x801b56a6, its volume
    m.wr(CUR + 0xB, 1, m.u8(pr + 4))   # 0x801b56a7, its pan
    m.wr(CUR + 0x0, 1, m.u8(pr + 0))   # 0x801b569c, its tones
    t = _tone(m)
    m.wr(CUR + 0xF, 1, m.u8(t + 0))    # 0x801b56ab, priority
    vag = m.u16(t + 0x16)
    m.wr(CUR + 0x18, 2, vag)           # 0x801b56b4
    m.wr(CUR + 0xD, 1, m.u8(t + 2))    # 0x801b56a9, volume
    m.wr(CUR + 0xE, 1, m.u8(t + 3))    # 0x801b56aa, pan
    m.wr(CUR + 0x10, 1, m.u8(t + 4))   # 0x801b56ac, centre
    m.wr(CUR + 0x11, 1, m.u8(t + 5))   # 0x801b56ad, shift
    m.wr(CUR + 0x14, 1, m.u8(t + 1))   # 0x801b56b0, mode
    m.wr(CUR + 0x12, 1, m.u8(t + 6))   # 0x801b56ae, min
    m.wr(CUR + 0x13, 1, m.u8(t + 7))   # 0x801b56af, max
    if s16(vag) == 0:
        m.wr(BUSY, 4, 0)
        return -1
    v = voice_alloc(m)
    if v == m.u8(VOICES_IN_USE):
        m.wr(BUSY, 4, 0)
        return -1
    m.wr(CUR + 0x1A, 2, v)
    m.wr(_v(v, 0xE), 2, 0x21)
    m.wr(_v(v, 0x16), 2, vab)
    m.wr(_v(v, 0x12), 2, prog)
    m.wr(_v(v, 0x10), 2, m.u8(CUR + 0x7))
    m.wr(_v(v, 0), 2, m.u16(CUR + 0x18))
    m.wr(_v(v, 0xC), 2, note)
    m.wr(_v(v, 0x1B), 1, 1)
    m.wr(_v(v, 2), 2, 0)
    m.wr(_v(v, 0x14), 2, m.u8(CUR + 0xC))
    voice_setup(m)
    if m.h16(CUR + 0x18) == 0xFF:
        noise(m, v)
    else:
        voice_volume(m, note_pitch(m, s16(note), s16(fine)))
    m.wr(BUSY, 4, 0)
    return v


def noise(m, v):
    """0x8006a910: a tone whose sample is 0xff -- not read yet; no bank on the
    disc has one (tools/vab.py)."""
    raise NotImplementedError("the noise voice, 0x8006a910")


MASK_AT = 0x8009EEBC               # which of the sixteen masks is this tick's
HOLD = 0x801BA97C                  # set: no voice is let go
SPU_VOICES = 0x80083638            # the word holding the SPU's voice registers


def voice_tick(m, envx):
    """0x8006c720, snd_tick's first call, every vertical blank: each voice's
    envelope (ENVX, `envx[v]` -- the SPU's, read at its +0xc) into its +6,
    the silent ones into this tick's mask; a voice silent in all fifteen of
    the masks 0..14 let go (state 0; a noise voice turns the noise off); the
    key-on mask less the key-off one; then every changed register to the SPU
    and the four masks, which are cleared."""
    k = (m.u32(MASK_AT) + 1) & 0xF
    m.wr(MASK_AT, 4, k)
    here = MASKS16 + 4 * k
    m.wr(here, 4, 0)
    n = m.u8(VOICES_IN_USE)
    for v in range(n):
        m.wr(_v(v, 6), 2, envx[v])
        if envx[v] == 0:
            m.wr(here, 4, m.u32(here) | (1 << v))
    if m.u8(HOLD) == 0:
        quiet = 0xFFFFFFFF
        for i in range(15):
            quiet &= m.u32(MASKS16 + 4 * i)
        for v in range(m.u8(VOICES_IN_USE)):
            if quiet & (1 << v):
                if m.u8(_v(v, 0x1B)) == 2:
                    noise_off(m, 0xFFFFFF)
                m.wr(_v(v, 0x1B), 1, 0)
    m.wr(KON_LO, 2, m.u16(KON_LO) & ~m.u16(KOFF_LO))
    m.wr(KON_HI, 2, m.u16(KON_HI) & ~m.u16(KOFF_HI))
    for v in range(24):
        if m.h16(_v(v, 0x1C)) or m.h16(_v(v, 0x28)):
            raise NotImplementedError("a voice's vibrato or portamento, 0x8006b5b0, 0x8006bb54")
    base = m.u32(SPU_VOICES)
    for v in range(24):
        d = m.u8(DIRTY + v)
        r, spu = REGS + 16 * v, base + 16 * v
        if d & 1:
            m.wr(spu + 0, 2, m.u16(r + 0))
            m.wr(spu + 2, 2, m.u16(r + 2))
        if d & 4:
            m.wr(spu + 4, 2, m.u16(r + 4))
        if d & 8:
            m.wr(spu + 6, 2, m.u16(r + 6))
        if d & 0x10:
            m.wr(spu + 8, 2, m.u16(r + 8))
            m.wr(spu + 0xA, 2, m.u16(r + 0xA))
        m.wr(DIRTY + v, 1, 0)
    koff_lo, koff_hi = m.u16(KOFF_LO), m.u16(KOFF_HI)
    kon_lo, kon_hi = m.u16(KON_LO), m.u16(KON_HI)
    rev_lo, rev_hi = m.u16(REV_LO), m.u16(REV_HI)
    for a in (KOFF_LO, KOFF_HI, KON_LO, KON_HI):
        m.wr(a, 2, 0)
    for off, v in ((0x18C, koff_lo), (0x18E, koff_hi), (0x188, kon_lo),
                   (0x18A, kon_hi), (0x198, rev_lo), (0x19A, rev_hi)):
        m.wr(base + off, 2, v)


# --- the library's own ----------------------------------------------------------

# What the check compares after a call: every byte of the library's state.
STATE = [(VOICE, 24 * STRIDE), (REGS, 24 * 16), (DIRTY, 24), (MASKS16, 64), (MASK_AT, 4),
         (KON_LO, 2), (KON_HI, 2), (KOFF_LO, 2), (KOFF_HI, 2), (REV_LO, 2),
         (REV_HI, 2), (CUR, 0x20), (CUR_HDR, 4), (CUR_PROG, 4), (CUR_TONE, 4),
         (BUSY, 4)]


def open_banks(ram):
    m = Mem(ram)
    return [k for k in range(16) if m.u8(OPEN + k) == 1]


def _scramble(m, rng):
    """Every voice's table entry at random, as a game in play leaves them."""
    n = m.u8(VOICES_IN_USE)
    for v in range(24):
        if rng.random() < 0.5:
            m.wr(_v(v, 0x1B), 1, rng.choice((0, 0, 1, 1, 2)))
            m.wr(_v(v, 6), 2, rng.choice((0, 0, 0x7FFF, rng.randrange(0x10000))))
            m.wr(_v(v, 2), 2, rng.choice((0, 1, 5, rng.randrange(0x10000))))
            m.wr(_v(v, 0x18), 2, rng.choice((0, 1, 0x7F, rng.randrange(0x80),
                                             rng.randrange(0x10000))))
    if rng.random() < 0.3:              # all busy: a voice to take over, ties and all
        pri, e2 = rng.randrange(0x80), rng.choice((0x7FFF, 0, rng.randrange(0x10000)))
        for v in range(24):
            m.wr(_v(v, 0x1B), 1, rng.choice((1, 1, 2)))
            m.wr(_v(v, 0x18), 2, rng.choice((pri, pri, rng.randrange(0x80))))
            m.wr(_v(v, 6), 2, rng.choice((e2, e2, rng.randrange(0x10000))))
            m.wr(_v(v, 2), 2, rng.choice((3, 3, rng.randrange(0x10000))))
    if rng.random() < 0.05:
        m.wr(VOICES_IN_USE, 1, rng.randrange(0, 25))
    if rng.random() < 0.1:
        m.wr(ADSR2_ADD, 2, rng.randrange(0x10000))
    if rng.random() < 0.1:
        m.wr(MONO, 2, 1)
    if rng.random() < 0.05:
        m.wr(BUSY, 4, 1)
    return n


def _call(rng, banks):
    vab = rng.choice(banks + banks + [rng.randrange(0x14), -1])
    prog = rng.choice((0, 0, rng.randrange(4), rng.randrange(0x90)))
    tone = rng.choice((0, rng.randrange(6), rng.randrange(16)))
    note = rng.randrange(0x80)
    fine = rng.choice((0, 0, rng.randrange(0x80), rng.randrange(0x100)))
    lv = rng.choice((0x38, 0x48, 0, rng.randrange(0x80), rng.randrange(0x100)))
    rv = rng.choice((lv, lv, 0, rng.randrange(0x80), rng.randrange(0x100)))
    return vab, prog, tone, note, fine, lv, rv


def game_check(out=sys.stdout, per=60, seed=0x5501):
    import memcard
    import mipsrun
    rng = random.Random(seed)
    ok = n = keyed = 0
    first = None
    for path in memcard._snapshots():
        ram = open(path, "rb").read()
        banks = open_banks(ram)
        for _ in range(per):
            m = Mem(ram)
            _scramble(m, rng)
            args = _call(rng, banks)
            cpu = mipsrun.CPU(bytes(m.ram))
            io = []
            wr0 = cpu.wr

            def wr(a, k, v, wr0=wr0, io=io):
                if (a & 0x1FFFFFFF) >= 0x800000:
                    io.append((a, k, v & ((1 << (8 * k)) - 1)))
                wr0(a, k, v)

            cpu.wr = wr
            vab, prog, tone, note, fine, lv, rv = args
            got = s32(cpu.call(KEY_ON, vab & 0xFFFFFFFF, prog, tone, note,
                               fine, lv & 0xFFFFFFFF, rv & 0xFFFFFFFF))
            try:
                want = key_on(m, *args)
            except NotImplementedError:
                continue
            n += 1
            same = got == want and io == m.io and all(
                cpu.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + k] == m.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + k]
                for a, k in STATE)
            if same:
                ok += 1
                keyed += want >= 0
            elif first is None:
                diffs = [hex(a + i) for a, k in STATE for i in range(k)
                         if cpu.ram[(a & 0x1FFFFF) + i] != m.ram[(a & 0x1FFFFF) + i]]
                first = (f"{os.path.basename(path)} key_on{args}: game {got} model {want}, "
                         f"bytes {diffs[:8]}, io {io} / {m.io}")
    print(f"  SsUtKeyOn, the library's own over every snapshot: {ok} of {n} runs "
          f"alike -- the voice, the voice table, the registers for the SPU, the "
          f"masks and the call's record, byte for byte; {keyed} keyed a voice on",
          file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def open_head(vh, base):
    """sub_80068fdc, through vab_open_head (SsVabOpenHeadSticky): the bank's
    header as the library leaves it in place, with the SPU address `base`
    its samples go to -- (programs' count limit, the header's 0x20 bytes, the
    128 program rows, the tone rows) -- or None for a header that is not
    `pBAV` or has more programs than the limit. Each program row's word at
    +8 becomes the number of programs with tones before it (the index of its
    sixteen rows in the tone table), and sample k's address / 8 goes to row
    (k - 1) / 2's +0xc (k odd) or +0xe (k even): base plus the sizes of the
    samples before it, each the header's halfword << 3 (<< 2 before version
    5)."""
    form, ver = struct.unpack_from("<2I", vh, 0)
    if form >> 8 != 0x564142:
        return None
    limit = 0x80 if (form & 0xFF) == 0x70 and ver >= 5 else 0x40
    ps = struct.unpack_from("<H", vh, 0x12)[0]
    if limit < ps:
        return None
    prog = bytearray(vh[0x20:0x20 + 16 * limit])
    k = 0
    for i in range(limit):
        struct.pack_into("<I", prog, 16 * i + 8, k)
        if prog[16 * i]:
            k += 1
    tones_at = 0x20 + 16 * limit
    tone = bytes(vh[tones_at:tones_at + 512 * ps])
    vs = vh[0x16]
    sizes_at = tones_at + 512 * ps
    sizes = [struct.unpack_from("<H", vh, sizes_at + 2 * j)[0] << (2 if ver < 5 else 3)
             for j in range(vs + 1)]
    total = 0
    for j in range(vs + 1):
        total += sizes[j]
        a = ((base + total) >> 3) & 0xFFFF
        struct.pack_into("<H", prog, 16 * (j >> 1) + (0xE if j & 1 else 0xC), a)
    return limit, bytes(vh[:0x20]), bytes(prog), tone


def open_check(out=sys.stdout):
    """Every bank open in every snapshot, against open_head of the disc's
    pair whose header and tones it holds, at the SPU address its first
    sample has: the program rows byte for byte."""
    import memcard
    import vab
    pairs = vab.banks()
    ok = n = 0
    first = None
    for path in memcard._snapshots():
        m = Mem(open(path, "rb").read())
        for vid in range(16):
            if m.u8(OPEN + vid) != 1:
                continue
            hdr = m.u32(HDR_OF + 4 * vid)
            pr = m.u32(PROG_OF + 4 * vid)
            to = m.u32(TONE_OF + 4 * vid)
            head = bytes(m.ram[hdr & 0x1FFFFF:(hdr & 0x1FFFFF) + 0x20])
            ps = struct.unpack_from("<H", head, 0x12)[0]
            ram_tone = bytes(m.ram[to & 0x1FFFFF:(to & 0x1FFFFF) + 512 * ps])
            ram_prog = bytes(m.ram[pr & 0x1FFFFF:(pr & 0x1FFFFF) + 16 * 0x80])
            base = m.u16(pr + 0xC) << 3
            n += 1
            hit = None
            for k, vh, _vb in pairs:
                if vh[:0x20] == head and vh[0x820:0x820 + 512 * ps] == ram_tone:
                    hit = (k, open_head(vh, base))
                    break
            if hit and hit[1] and hit[1][2] == ram_prog and hit[1][0] == m.h16(PROGS_MAX):
                ok += 1
            elif first is None:
                first = f"{os.path.basename(path)} vab {vid}: pair {hit[0] if hit else None}"
    print(f"  the banks open, against open_head of the disc's pair: {ok} of {n} -- the "
          f"program rows, their tone indices and every sample's address, byte for "
          f"byte", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


VOICE_TICK = 0x8006C720


def tick_check(out=sys.stdout, per=60, seed=0x71C):
    """The library's own voice_tick over every snapshot -- the voices' state,
    the sixteen masks and the changed registers at random, every voice's
    envelope served from the SPU at random -- against the model: the library's
    state byte for byte and every write to the SPU, in order."""
    import memcard
    import mipsrun
    rng = random.Random(seed)
    ok = n = freed = 0
    first = None
    for path in memcard._snapshots():
        ram = open(path, "rb").read()
        for _ in range(per):
            m = Mem(ram)
            _scramble(m, rng)
            for v in range(24):
                m.wr(DIRTY + v, 1, rng.choice((0, 0, 0x3F, rng.randrange(0x40))))
                for o in range(0, 12, 2):
                    m.wr(REGS + 16 * v + o, 2, rng.randrange(0x10000))
            for i in range(16):
                if rng.random() < 0.5:
                    m.wr(MASKS16 + 4 * i, 4, rng.choice((0xFFFFFF, rng.randrange(1 << 24),
                                                          0xFFFFFFFF)))
            m.wr(MASK_AT, 4, rng.randrange(16))
            for a in (KON_LO, KON_HI, KOFF_LO, KOFF_HI, REV_LO, REV_HI):
                m.wr(a, 2, rng.choice((0, rng.randrange(0x10000))))
            if rng.random() < 0.1:
                m.wr(HOLD, 1, 1)
            envx = [rng.choice((0, 0, 0, rng.randrange(0x8000))) for _ in range(24)]
            before = sum(1 for v in range(24) if m.u8(_v(v, 0x1B)))
            cpu = mipsrun.CPU(bytes(m.ram))
            io = []
            wr0, rd0 = cpu.wr, cpu.rd
            base = m.u32(SPU_VOICES)

            def wr(a, k, v, wr0=wr0, io=io):
                if (a & 0x1FFFFFFF) >= 0x800000:
                    io.append((a, k, v & ((1 << (8 * k)) - 1)))
                wr0(a, k, v)

            def rd(a, k, rd0=rd0, base=base, envx=envx):
                if (a & 0x1FFFFFFF) >= 0x800000:
                    o = (a - base) & 0xFFFFFFFF
                    if o < 24 * 16 and o % 16 == 0xC and k == 2:
                        return envx[o // 16]
                    return 0
                return rd0(a, k)

            cpu.wr, cpu.rd = wr, rd
            cpu.call(VOICE_TICK)
            try:
                voice_tick(m, envx)
            except NotImplementedError:
                continue
            n += 1
            same = io == m.io and all(
                cpu.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + k] == m.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + k]
                for a, k in STATE)
            if same:
                ok += 1
                freed += before - sum(1 for v in range(24) if m.u8(_v(v, 0x1B)))
            elif first is None:
                diffs = [hex(a + i) for a, k in STATE for i in range(k)
                         if cpu.ram[(a & 0x1FFFFF) + i] != m.ram[(a & 0x1FFFFF) + i]]
                first = (f"{os.path.basename(path)}: bytes {diffs[:8]}, io {io[:6]} / {m.io[:6]}")
    print(f"  the voices' tick (0x8006c720), the library's own over every snapshot: "
          f"{ok} of {n} runs alike -- the voice table, the masks and every write to "
          f"the SPU in order; {freed} voices let go", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def _regions(m):
    """The library's state off `m`, as godot/libsnd.gd keeps it."""
    def b(a, n):
        o = a & 0x1FFFFF
        return bytes(m.ram[o:o + n]).hex()
    return {"voice": b(VOICE, 24 * STRIDE), "regs": b(REGS, 24 * 16), "dirty": b(DIRTY, 24),
            "masks": [m.u32(MASKS16 + 4 * i) for i in range(16)], "mask_at": m.u32(MASK_AT),
            "cur": b(CUR, 0x20), "kon": [m.u16(KON_LO), m.u16(KON_HI)],
            "koff": [m.u16(KOFF_LO), m.u16(KOFF_HI)], "rev": [m.u16(REV_LO), m.u16(REV_HI)],
            "busy": m.u32(BUSY), "mono": m.h16(MONO), "adsr2_add": m.u16(ADSR2_ADD),
            "progs_max": m.h16(PROGS_MAX), "in_use": m.u8(VOICES_IN_USE), "hold": m.u8(HOLD),
            # the bank vab_select chose last, whose tables a call that selects
            # none reads (0x80185d90/7c/98 left as they were)
            "bank": next((k for k in range(16) if m.u8(OPEN + k) == 1
                          and m.u32(HDR_OF + 4 * k) == m.u32(CUR_HDR)), -1)}


def _banks(m):
    out = {}
    for vid in range(16):
        if m.u8(OPEN + vid) != 1:
            continue
        hdr, pr, to = (m.u32(HDR_OF + 4 * vid), m.u32(PROG_OF + 4 * vid),
                       m.u32(TONE_OF + 4 * vid))
        ps = m.u16(hdr + 0x12)
        g = lambda a, n: bytes(m.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + n]).hex()   # noqa: E731
        out[vid] = {"hdr": g(hdr, 0x20), "prog": g(pr, 0x800), "tone": g(to, 512 * ps + 512)}
    return out


def _past_tones(m, args):
    """Whether a key-on would read a tone row past the bank's tone rows and
    the sample sizes after them -- RAM that is not the bank's, which the port
    does not keep (it reads 0 there)."""
    vab, prog = s16(args[0]), s16(args[1])
    if not 0 <= vab < 16 or m.u8(OPEN + vab) != 1 or not 0 <= prog < m.h16(PROGS_MAX):
        return False
    hdr, pr = m.u32(HDR_OF + 4 * vab), m.u32(PROG_OF + 4 * vab)
    idx = m.u8(pr + (prog << 4) + 8)
    return ((args[2] & 0xFF) + (idx << 4) + 1) * 32 > 512 * m.u16(hdr + 0x12) + 512


PITCH_BEFORE, PITCH_AFTER = 192, 256


def pitch_table():
    """0x8008363c: 12 semitones of 16 halfwords -- and the 192 halfwords
    before it and the 64 after, which a note far below a tone's centre, or a
    fine tune past an octave of steps, reads instead. Halfwords from 192
    before the table to 256 into it: GAME.EXE's, but for nine bytes libsnd's
    start-up writes there (0x80083614..0x80083632, the tick's mode among
    them), which are **borrowed from the snapshots**: all 21 hold the same."""
    import disasm
    import memcard
    import mips
    lo = PITCH_TABLE - 2 * PITCH_BEFORE
    n = PITCH_BEFORE + PITCH_AFTER
    snaps = memcard._snapshots()
    if snaps:
        ram = open(snaps[0], "rb").read()
        return list(struct.unpack_from(f"<{n}H", ram, lo & 0x1FFFFF))
    base, _e, text = disasm.load_text(mips.load("game").path)
    return list(struct.unpack_from(f"<{n}H", text, lo - base))


def export(out_dir, per=12, seed=0x5D):
    """libsndcheck.json for godot/selftest.gd: key-ons and ticks of the model
    over every snapshot, the library's state before and after, what went to
    the SPU, and the banks each snapshot has open; and the pitch table."""
    import json
    import memcard
    rng = random.Random(seed)
    cases = []
    snaps = {}
    for path in memcard._snapshots():
        ram = open(path, "rb").read()
        banks = open_banks(ram)
        name = os.path.basename(path)
        snaps[name] = _banks(Mem(ram))
        for i in range(per):
            m = Mem(ram)
            _scramble(m, rng)
            before = _regions(m)
            if i % 3 != 2:
                args = _call(rng, banks)
                if i % 3 == 1:              # one the bank has: its program 0, a low tone
                    args = (rng.choice(banks), 0, rng.randrange(4)) + args[3:]
                if _past_tones(m, args):
                    continue
                try:
                    r = key_on(m, *args)
                except NotImplementedError:
                    continue
                c = {"call": "key_on", "args": [int(a) for a in args], "ret": r}
            else:
                envx = [rng.choice((0, 0, rng.randrange(0x8000))) for _ in range(24)]
                try:
                    voice_tick(m, envx)
                except NotImplementedError:
                    continue
                c = {"call": "tick", "args": envx, "ret": 0}
            base = m.u32(SPU_VOICES)
            c.update({"before": before, "after": _regions(m), "snap": name,
                      "spu": [[(a - base) & 0xFFFFFFFF, v] for a, _n, v in m.io]})
            cases.append(c)
        for i in range(per):                     # a channel's volume, a sequence's voices off and volume
            m = Mem(ram)
            call, args = _vm2_case(m, rng, banks)
            before = _regions(m)
            seq = args[0] & 0xFF
            rec = _rec(m, seq)
            hexrec = bytes(m.ram[(rec & 0x1FFFFF):(rec & 0x1FFFFF) + SEQ_REC]).hex()
            r = VM2[call][1](m, *args)
            base = m.u32(SPU_VOICES)
            cases.append({"call": "vm_" + call, "args": [int(a) for a in args],
                          "ret": 0 if r is None else s16(r & 0xFFFF), "seq": seq, "rec": hexrec,
                          "rec_after": bytes(m.ram[(rec & 0x1FFFFF):(rec & 0x1FFFFF) + SEQ_REC]).hex(),
                          "before": before, "after": _regions(m), "snap": name,
                          "spu": [[(a - base) & 0xFFFFFFFF, v] for a, _n, v in m.io]})
        for i in range(per):                     # a sequence's key-ons and key-offs
            m = Mem(ram)
            off, args, seq = _vm_case(m, rng, banks)
            before = _regions(m)
            rec = _rec(m, seq)
            hexrec = bytes(m.ram[(rec & 0x1FFFFF):(rec & 0x1FFFFF) + SEQ_REC]).hex()
            r = vm_key_off(m, *args) if off else vm_key_on(m, *args)
            base = m.u32(SPU_VOICES)
            cases.append({"call": "vm_key_off" if off else "vm_key_on", "args": [int(a) for a in args],
                          "ret": r, "seq": seq, "rec": hexrec, "before": before,
                          "after": _regions(m), "snap": name,
                          "spu": [[(a - base) & 0xFFFFFFFF, v] for a, _n, v in m.io]})
    # the sequences opened: the data's start, the vab id, the open mask, the
    # tick rate and both records before; the number, the mask and both
    # records after, and how many messages
    srng = random.Random(seed + 1)
    seqs = _seqs()
    opens = []
    for path in memcard._snapshots():
        ram = open(path, "rb").read()
        for _ in range(per):
            d, vab, mask, rate = _seq_case(srng, seqs)
            m = Mem(ram)
            for i, b in enumerate(d[:0x40]):
                m.ram[(SEQ_DATA & 0x1FFFFF) + i] = b
            m.wr(SEQ_MASK, 4, mask)
            m.wr(TICK_RATE, 4, rate)
            recs = [_rec(m, k) for k in (0, 1)]

            def hexes(m=m, recs=recs):
                return [bytes(m.ram[(a & 0x1FFFFF):(a & 0x1FFFFF) + SEQ_REC]).hex() for a in recs]
            before = hexes()
            ret = seq_open(m, SEQ_DATA, vab)
            opens.append({"data": d[:0x40].hex(), "vab": vab, "mask": mask, "rate": rate,
                          "before": before, "ret": ret, "mask_after": m.u32(SEQ_MASK),
                          "after": hexes(), "said": len(m.io)})
    # the sequences played as play_check plays them: the data, the vab id,
    # the loops, the ticks and the record before; the record after and every
    # call to the voice manager
    plays = []
    paths = {os.path.basename(p)[:-4]: p for p in memcard._snapshots()}
    seqs = _seqs()
    for i, (d, loops) in enumerate([(d, 0) for d in seqs] + _synthetic(seqs)):
        snap = "silv1" if i == 15 and "silv1" in paths else "a1"
        ram = open(paths[snap], "rb").read()
        m = Mem(ram)
        for j, b in enumerate(d):
            m.ram[(SEQ_DATA & 0x1FFFFF) + j] = b
        m.wr(SEQ_MASK, 4, 0)
        vab = m.h16(0x801B0A38)
        r = _rec(m, 0)
        before = bytes(m.ram[(r & 0x1FFFFF):(r & 0x1FFFFF) + SEQ_REC]).hex()
        state = _regions(m)
        snaps.setdefault(snap + ".ram", _banks(m))
        seq = seq_open(m, SEQ_DATA, vab)
        seq_play(m, seq, 1, loops)
        done, t = None, 0
        for t in range(20000):
            if done is None and (m.u32(r + 0x90) & 4 if loops else m.u16(r + 0x48) >= 1):
                done = t
            if done is not None and t >= done + 300:
                break
            if loops and t == 40:
                seq_play(m, seq, 0, loops)
            if m.u32(r + 0x90) & 1:
                snd_play(m, seq, 0)
        plays.append({"data": bytes(d).hex(), "vab": vab, "loops": loops, "ticks": t,
                      "before": before, "snap": snap + ".ram", "state": state,
                      "after": bytes(m.ram[(r & 0x1FFFFF):(r & 0x1FFFFF) + SEQ_REC]).hex(),
                      "state_after": _regions(m),
                      "spu": len([x for x in m.io if isinstance(x[0], int)]),
                      "vm": [list(x[1:]) for x in m.io if x and x[0] == "vm"]})
    # the whole tick as tick_seq_check runs it: open, play, the tick every
    # tick with the events at their ticks; the state and records after
    ticked = []
    trng = random.Random(seed + 3)
    for i, d in enumerate(seqs):
        snap = "silv1" if i == 15 and "silv1" in paths else "a1"
        m = Mem(open(paths[snap], "rb").read())
        for j, b in enumerate(d):
            m.ram[(SEQ_DATA & 0x1FFFFF) + j] = b
        m.wr(SEQ_MASK, 4, 0)
        m.wr(BUSY, 4, 0)
        vab = m.h16(0x801B0A38)
        recs = [bytes(m.ram[(_rec(m, k) & 0x1FFFFF):(_rec(m, k) & 0x1FFFFF) + SEQ_REC]).hex() for k in (0, 1)]
        state = _regions(m)
        snaps.setdefault(snap + ".ram", _banks(m))
        seq = seq_open(m, SEQ_DATA, vab)
        seq_play(m, seq, 1, 0)
        vol_at, l, r = trng.randrange(50, 700), trng.choice((0x50, 0x7F, 0)), trng.choice((0x50, 0x7F))
        pause_at = trng.randrange(30, 600)
        replay_at = pause_at + trng.choice((1, 2, 30, trng.randrange(3, 150)))
        events = [["pause", pause_at], ["replay", replay_at], ["vol", vol_at, l, r], ["stop", 800],
                  ["close", 806]]
        start = len(m.io)
        for t in range(812):
            if t == pause_at:
                seq_pause(m, seq)
            if t == replay_at:
                seq_replay(m, seq)
            if t == vol_at:
                seq_set_vol(m, seq, l, r)
            if t == 800:
                seq_stop(m, seq)
            if t == 806:
                seq_close(m, seq)
            snd_tick(m, [0] * 24)
        base = m.u32(SPU_VOICES)
        ticked.append({"data": bytes(d).hex(), "vab": vab, "snap": snap + ".ram", "state": state,
                       "recs": recs, "events": events, "ticks": 812, "mask_after": m.u32(SEQ_MASK),
                       "recs_after": [bytes(m.ram[(_rec(m, k) & 0x1FFFFF):(_rec(m, k) & 0x1FFFFF) + SEQ_REC]).hex()
                                      for k in (0, 1)],
                       "state_after": _regions(m),
                       "spu": [[(a - base) & 0xFFFFFFFF, v] for a, _n, v in m.io[start:]
                               if isinstance(a, int)]})
    path = os.path.join(out_dir, "libsndcheck.json")
    with open(path, "w") as fh:
        json.dump({"pitch": pitch_table(), "snaps": snaps, "cases": cases, "seqs": opens,
                   "plays": plays, "ticked": ticked}, fh, separators=(",", ":"))
    return path


# --- the sequences: libsnd's SEQ player, as far as it is read ---------------
#
# A sequence's record is 0xac bytes, at the word 0x801e6cf8 + 4 * its number
# (SsSetTableSize's: two numbers, one record each, in the game -- 0x800c8768
# and 0x800c8814); 0x801b5694 has a bit for each number open, -1 none free.

SEQ_OPEN = 0x8006F488
SEQ_INIT = 0x8006F14C
READ_DELTA = 0x800711A0
SEQ_MASK = 0x801B5694
TICK_RATE = 0x801C12CC              # SsSetTickMode's ticks a second: 60
SEQ_REC = 0xAC
PRINTF = 0x80079670
SEQ_DATA = 0x801B268C               # where level_load reads the music


def _rec(m, seq, sep=0):
    return (m.u32(SEQ_TABLE + 4 * seq) + SEQ_REC * sep) & 0xFFFFFFFF


def read_delta(m, seq, sep=0):
    """0x800711a0 (_SsReadDeltaValue): the variable-length number at the
    record's cursor (+4), which it passes; 0 for a first byte of 0, else ten
    times the number, added to +0x80 too."""
    r = _rec(m, seq, sep)
    p = m.u32(r + 4)
    b = m.u8(p)
    p += 1
    m.wr(r + 4, 4, p)
    if b == 0:
        return 0
    v = b
    if b & 0x80:
        v = b & 0x7F
        while True:
            c = m.u8(p)
            p += 1
            m.wr(r + 4, 4, p)
            v = ((v << 7) + (c & 0x7F)) & 0xFFFFFFFF
            if not c & 0x80:
                break
    d = (v * 10) & 0xFFFFFFFF
    m.wr(r + 0x80, 4, m.u32(r + 0x80) + d)
    return d


def seq_init(m, seq, vab, at):
    """0x8006f14c (_SsInitSoundSeq): the record set for the SEQ at `at` --
    the vab id (+0x4c); the state bytes, words and halves 0; +0xa8 0x7f;
    channel c's program (+0x2c + c) c, pan (+0x17 + c) 0x40 and volume (the
    half at +0x4e + 2c) 0x7f; +0x6e 1. "pQES" (or an 'S' first) and version
    1, else -1 ("This is not SEQ Data") -- a first byte neither is 0 ("an old
    SEQ Data Format"). The ticks a quarter (+0x4a), the tempo in beats a
    minute (+0x84 and +0x8c: 60 000 000 over the microseconds a quarter, up
    by one past a half), the first delta time (+0x7c, +0x88; read_delta),
    the start of the track (+8, +0xc), and at the tick rate T: a quarter of
    R ticks at B a minute, R * B * 10 under T * 60 -- slower than a tick a
    call -- gives +0x6e and +0x70 T * 600 / (R * B), the calls a tick; else
    +0x6e -1 and +0x70 the ticks a call, (R * B * 10) / (T * 60), up by one
    past T * 30 over. +0x72 +0x70."""
    r = _rec(m, seq)
    for o in (0x13, 0x14, 0x29, 0x15, 0x16, 0x2A, 0x12, 0x2B, 0x27, 0x28, 0x10, 0x11):
        m.wr(r + o, 1, 0)
    for o in (0x7C, 0x80, 0x84, 0x88):
        m.wr(r + o, 4, 0)
    m.wr(r + 0x4C, 2, vab)
    m.wr(r + 0x4A, 2, 0)
    m.wr(r + 0x72, 2, 0)
    m.wr(r + 0x48, 2, 0)
    m.wr(r + 0xA8, 2, 0x7F)
    m.wr(r + 0xAA, 2, 0)
    for c in range(16):
        m.wr(r + 0x2C + c, 1, c)
        m.wr(r + 0x17 + c, 1, 0x40)
        m.wr(r + 0x4E + 2 * c, 2, 0x7F)
    m.wr(r + 0x6E, 2, 1)
    m.wr(r + 4, 4, at)
    first = m.u8(at)
    if first not in (0x53, 0x70):
        m.io.append(("printf", "old"))
        return 0
    m.wr(r + 4, 4, at + 8)
    if m.u8(at + 7) != 1:
        m.io.append(("printf", "not SEQ"))
        return -1
    m.wr(r + 4, 4, at + 0xA)
    m.wr(r + 0x4A, 2, (m.u8(at + 8) << 8) | m.u8(at + 9))
    tempo = (m.u8(at + 0xA) << 16) | (m.u8(at + 0xB) << 8) | m.u8(at + 0xC)
    q, rem = divmod(60000000, tempo)
    bpm = q + 1 if (tempo >> 1) < rem else q
    m.wr(r + 0x84, 4, bpm)
    m.wr(r + 0x8C, 4, bpm)
    m.wr(r + 4, 4, at + 0xF)
    d = read_delta(m, seq, 0)
    m.wr(r + 0x7C, 4, d)
    m.wr(r + 0x88, 4, d)
    cur = m.u32(r + 4)
    m.wr(r + 0xC, 4, cur)
    m.wr(r + 8, 4, cur)
    rate = m.u32(TICK_RATE)
    per = (s16(m.u16(r + 0x4A)) * bpm) & 0xFFFFFFFF
    t60 = (rate * 60) & 0xFFFFFFFF
    if (per * 10) & 0xFFFFFFFF < t60:
        calls = ((rate * 600) & 0xFFFFFFFF) // per
        m.wr(r + 0x6E, 2, calls)
        m.wr(r + 0x70, 2, calls)
    else:
        q, rem = divmod((per * 10) & 0xFFFFFFFF, t60)
        m.wr(r + 0x6E, 2, 0xFFFF)
        m.wr(r + 0x70, 2, q + 1 if ((rate * 30) & 0xFFFFFFFF) < rem else q)
    m.wr(r + 0x72, 2, m.u16(r + 0x70))
    return 0


def seq_open(m, at, vab):
    """0x8006f488 (SsSeqOpen): the lowest number whose bit in 0x801b5694 is
    clear, its bit set, its record set (seq_init); -1 when every bit is set
    ("Can't Open Sequence data any more") or the data is not a SEQ -- whose
    bit stays set."""
    mask = m.u32(SEQ_MASK)
    if mask == 0xFFFFFFFF:
        m.io.append(("printf", "full"))
        return -1
    seq = next(i for i in range(32) if not mask & (1 << i))
    m.wr(SEQ_MASK, 4, mask | (1 << seq))
    return -1 if seq_init(m, seq, s16(vab & 0xFFFF), at) == -1 else seq


def _seqs():
    import vab
    a = vab._arc()
    return [bytes(a.raw(i)) for i in range(a.count) if a.raw(i)[:4] == b"pQES"]


def _seq_case(rng, seqs):
    """A sequence, a vab id, the open numbers and the tick rate: the game's
    own (the music at 0x801b268c, number 1 free or 0, 60 a second) and
    others about them, the header bent now and then."""
    d = bytearray(rng.choice(seqs))
    if rng.random() < 0.08:
        d[7] = rng.choice((0, 2))                      # not version 1
    if rng.random() < 0.05:
        d[0] = rng.choice((0x53, 0x41))                # 'S', or neither
    if rng.random() < 0.15:
        d[8:10] = rng.randrange(1, 0x2000).to_bytes(2, "big")
    if rng.random() < 0.15:
        d[10:13] = rng.randrange(1, 0x1000000).to_bytes(3, "big")
    vab = rng.choice((1, 1, rng.randrange(16), rng.randrange(0x10000)))
    mask = rng.choice((1, 1, 0, 0xFFFFFFFF))
    rate = rng.choice((60, 60, 50, 240, rng.randrange(1, 2000)))
    return bytes(d), vab, mask, rate


def seq_check(out=sys.stdout, per=40, seed=0x5E9):
    """The library's own SsSeqOpen over every snapshot against the model:
    the number, the mask, both records byte for byte and the messages."""
    import memcard
    import mipsrun
    rng = random.Random(seed)
    seqs = _seqs()
    ok = n = opened = 0
    first = None
    for path in memcard._snapshots():
        ram = open(path, "rb").read()
        for _ in range(per):
            d, vab, mask, rate = _seq_case(rng, seqs)
            m = Mem(ram)
            for i, b in enumerate(d[:0x4000]):
                m.ram[(SEQ_DATA & 0x1FFFFF) + i] = b
            m.wr(SEQ_MASK, 4, mask)
            m.wr(TICK_RATE, 4, rate)
            cpu = mipsrun.CPU(bytes(m.ram))
            said = []
            cpu.hooks[PRINTF] = lambda c, said=said: said.append(c.r[4])
            got = s32(cpu.call(SEQ_OPEN, SEQ_DATA, vab & 0xFFFFFFFF))
            want = seq_open(m, SEQ_DATA, vab)
            n += 1
            span = [(SEQ_MASK, 4)] + [(_rec(m, k), SEQ_REC) for k in (0, 1)]
            same = got == want and len(said) == len(m.io) and all(
                cpu.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + k] == m.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + k]
                for a, k in span)
            if same:
                ok += 1
                opened += want >= 0
            elif first is None:
                diffs = [hex(o) for a, k in span for o in range(k)
                         if cpu.ram[(a & 0x1FFFFF) + o] != m.ram[(a & 0x1FFFFF) + o]]
                first = (f"{os.path.basename(path)} open(vab {vab}, mask {mask:#x}, rate {rate}): "
                         f"game {got} model {want}, bytes {diffs[:8]}")
    print(f"  SsSeqOpen, the library's own over every snapshot: {ok} of {n} runs alike -- "
          f"the number, the mask and both records byte for byte, the messages; {opened} "
          f"opened", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


# The player. snd_tick, for each number open and each of its sub-sequences
# whose +0x90 has bit 1, calls 0x80072b44 -> _SsSndPlay; the events are
# read by _SsGetSeqData and handed to their arms, which call the voice
# manager (vm_key_on, vm_key_off, vm_set_vol, vm_seq_off, vm_seq_vol, below).
# The next sequence (0x8007175c), which ff 2f starts only when the loops run
# out and +0x3c names one -- never in the game -- is logged into m.io as
# ("vm", "chain", args), not run.

SEQ_PLAY = 0x80071A7C
SEP_PLAY = 0x8007197C
SEQ_STEP = 0x80072B44
VM = {0x8006CAD4: ("key_on", 6), 0x8006D034: ("key_off", 4), 0x8006D770: ("set_vol", 5),
      0x8006D554: ("seq_off", 1), 0x8006D2BC: ("seq_vol", 4), 0x8007175C: ("chain", 2)}
# what no sequence on the disc reaches: pitch bend, and controllers 6, 11, 64,
# 65, 91, 98 to 101 and 121 (the 23 use notes, 7, 10, programs and ff 2f)
UNREACHED = {6, 11, 64, 65, 91, 98, 99, 100, 101, 121}


VM_KEY_ON = 0x8006CAD4
VM_KEY_OFF = 0x8006D034


def seq_tones(m):
    """0x8006a628: the program's tones (+0 of the call's record of them)
    whose range, +6 to +7, holds the note -- each one's sample (+0x16, a
    byte) and its index, in order."""
    vags, idxs = [], []
    for i in range(m.u8(CUR)):
        t = (m.u32(CUR_TONE) + (((m.u8(CUR + 7) << 4) + i) << 5)) & 0xFFFFFFFF
        note = m.u8(CUR + 2)
        if note < m.u8(t + 6) or m.u8(t + 7) < note:
            continue
        vags.append(m.u8(t + 0x16))
        idxs.append(i)
    return vags, idxs


def seq_pitch(m):
    """0x8006afec: a sequence voice's pitch -- the note + 0x3c - the tone's
    centre in octaves and semitones, the semitone's row of the table at
    0x8008363c at the tone's shift / 8 (15 at most), shifted by the octave
    less 5; no fine tune, no carry (SsUtKeyOn's note_pitch has both)."""
    v = m.u8(CUR + 2) + 0x3C - m.u8(CUR + 0x10)
    q, r = tdiv(v, 12), tmod(v, 12)
    o = m.u8(CUR + 0x11) >> 3
    if o >= 0x10:
        o = 0xF
    p = m.u16(PITCH_TABLE + 2 * (r * 16 + o))
    e = q - 5
    if e > 0:
        p = (p << (e & 31)) & 0xFFFFFFFF
    elif e < 0:
        p = (p & 0xFFFF) >> ((-e) & 31)
    return p & 0xFFFF


def voice_off(m):
    """0x8006a54c: the voice at the call's +0x1a off -- its state, pitch and
    sample 0 -- into the key-off masks, and the new key-off masks out of the
    key-on ones."""
    v = m.u16(CUR + 0x1A)
    lo, hi = (1 << v, 0) if v < 0x10 else (0, (1 << (v - 0x10)) & 0xFFFFFFFF)
    m.wr(_v(v, 0x1B), 1, 0)
    m.wr(_v(v, 4), 2, 0)
    m.wr(_v(v, 0), 2, 0)
    klo = (lo | m.u16(KOFF_LO)) & 0xFFFF
    khi = (hi | m.u16(KOFF_HI)) & 0xFFFF
    m.wr(KOFF_LO, 2, klo)
    m.wr(KOFF_HI, 2, khi)
    m.wr(KON_LO, 2, m.u16(KON_LO) & ~klo)
    m.wr(KON_HI, 2, m.u16(KON_HI) & ~khi)


def noise_off(m, v):
    """0x8006afa0: a noise voice off -- its state and pitch 0 -- and the
    chip's noise registers (0x1f801d94, 0x1f801d96) 0."""
    m.wr(_v(v & 0xFF, 0x1B), 1, 0)
    m.wr(_v(v & 0xFF, 4), 2, 0)
    base = m.u32(SPU_VOICES)
    m.wr(base + 0x194, 2, 0)
    m.wr(base + 0x196, 2, 0)


def vm_key_off(m, ss, vab, prog, note):
    """0x8006d034 (_SsVmKeyOff): every voice in use whose note, program,
    sequence mark (+0xe) and vab id are these let go -- a noise voice by
    noise_off, the others by voice_off; how many."""
    n = 0
    v = 0
    while v < m.u8(VOICES_IN_USE):
        if m.h16(_v(v, 0xC)) == (note & 0xFFFF) and m.h16(_v(v, 0x12)) == s16(prog) \
                and m.h16(_v(v, 0xE)) == s16(ss) and m.h16(_v(v, 0x16)) == s16(vab):
            if m.h16(_v(v, 0)) == 0xFF:
                noise_off(m, v)
            else:
                m.wr(CUR + 0x1A, 2, v)
                voice_off(m)
            n += 1
        v += 1
    return n


def vm_key_on(m, ss, vab, prog, note, vel, pan):
    """0x8006cad4 (_SsVmKeyOn), a sequence's note: the bank and program
    (vab_select, -1 when it will not); the call's record -- the mark (the
    number, and the sub-sequence << 8), the note, the volume (velocity times
    the channel's volume, +0x4e of the sequence's record, over 127), the pan,
    the program's volume, pan and tones -- -1 for a program index past the
    header's count; no velocity keys the note off. Else each tone whose range
    holds the note (seq_tones) gets a voice (voice_alloc): its table entry --
    on, age 0, the mark, the vab, the program and its index, the velocity
    (+8, but for SsUtKeyOn's mark), the pan (+0xa), the tone, the note, the
    priority, the sample -- its set-up, and the noise or the pitch
    (seq_pitch) and the volumes; the voices' bits, -1 once one has none."""
    ss &= 0xFFFFFFFF
    seq, sep = ss & 0xFF, (ss >> 8) & 0xFF
    rec = _rec(m, seq, sep)
    if not vab_select(m, s16(vab), s16(prog)):
        return -1
    m.wr(CUR + 0x16, 2, ss)
    m.wr(CUR + 2, 1, note)
    m.wr(CUR + 3, 1, 0)
    ch = m.u8(rec + 0x12)
    vol = tdiv(s32((vel & 0xFFFF) * m.h16(rec + 0x4E + 2 * ch)), 0x7F)
    pr = (m.u32(CUR_PROG) + (s16(prog) << 4)) & 0xFFFFFFFF
    m.wr(CUR + 5, 1, pan)
    m.wr(CUR + 4, 1, vol)
    m.wr(CUR + 0xA, 1, m.u8(pr + 1))
    m.wr(CUR + 0xB, 1, m.u8(pr + 4))
    m.wr(CUR + 0, 1, m.u8(pr + 0))
    if not m.u8(CUR + 7) < m.u16(m.u32(CUR_HDR) + 0x12):
        return -1
    if vel & 0xFFFF == 0:
        return vm_key_off(m, s16(ss & 0xFFFF), s16(vab), s16(prog), note & 0xFFFF)
    vags, idxs = seq_tones(m)
    keyed = 0
    for vag, i in zip(vags, idxs):
        m.wr(CUR + 0x18, 2, vag)
        m.wr(CUR + 0xC, 1, i)
        t = (m.u32(CUR_TONE) + (((m.u8(CUR + 7) << 4) + m.u8(CUR + 0xC)) << 5)) & 0xFFFFFFFF
        m.wr(CUR + 0xF, 1, m.u8(t + 0))
        m.wr(CUR + 0xD, 1, m.u8(t + 2))
        m.wr(CUR + 0xE, 1, m.u8(t + 3))
        m.wr(CUR + 0x10, 1, m.u8(t + 4))
        m.wr(CUR + 0x11, 1, m.u8(t + 5))
        m.wr(CUR + 0x14, 1, m.u8(t + 1))
        m.wr(CUR + 0x12, 1, m.u8(t + 6))
        m.wr(CUR + 0x13, 1, m.u8(t + 7))
        v = voice_alloc(m) & 0xFF
        m.wr(CUR + 0x1A, 2, v)
        if not v < m.u8(VOICES_IN_USE):
            keyed = -1
            continue
        m.wr(_v(v, 0x1B), 1, 1)
        m.wr(_v(v, 2), 2, 0)
        m.wr(_v(v, 0xE), 2, ss)
        m.wr(_v(v, 0x16), 2, m.u8(CUR + 1))
        m.wr(_v(v, 0x10), 2, m.u8(CUR + 7))
        m.wr(_v(v, 0x12), 2, prog)
        if s16(ss & 0xFFFF) != 0x21:
            m.wr(_v(v, 8), 2, vel)
        m.wr(_v(v, 0xA), 1, pan)
        m.wr(_v(v, 0x14), 2, m.u8(CUR + 0xC))
        m.wr(_v(v, 0xC), 2, note)
        m.wr(_v(v, 0x18), 2, m.u8(CUR + 0xF))
        m.wr(_v(v, 0), 2, m.u16(CUR + 0x18))
        voice_setup(m)
        if m.h16(CUR + 0x18) == 0xFF:
            noise(m, m.h16(CUR + 0x1A))
        else:
            voice_volume(m, seq_pitch(m))
        keyed = (keyed | (1 << m.h16(CUR + 0x1A))) & 0xFFFFFFFF
    return s32(keyed)


VM_SET_VOL = 0x8006D770
VM_SEQ_OFF = 0x8006D554
VM_SEQ_VOL = 0x8006D2BC


def vm_seq_off(m, ss):
    """0x8006d554: every voice in use with the sequence's mark (+0xe) let go
    (voice_off)."""
    v = 0
    while v < m.u8(VOICES_IN_USE):
        if m.h16(_v(v, 0xE)) == s16(ss):
            m.wr(CUR + 0x1A, 2, v)
            voice_off(m)
        v += 1


def vm_seq_vol(m, ss, left, right, mode):
    """0x8006d2bc: the sequence's two volumes (+0x74, +0x76), each held to
    0x7f; with mode 1 every voice in use with its mark (+0xe) gets 129 times
    the volumes as given into its registers; the mark, back."""
    ss &= 0xFFFFFFFF
    m.wr(CUR + 0x16, 2, ss)
    rec = _rec(m, ss & 0xFF, (ss >> 8) & 0xFF)
    m.wr(rec + 0x74, 2, left)
    m.wr(rec + 0x76, 2, right)
    if m.u16(rec + 0x74) >= 0x80:
        m.wr(rec + 0x74, 2, 0x7F)
    if m.u16(rec + 0x76) >= 0x80:
        m.wr(rec + 0x76, 2, 0x7F)
    l129 = ((left & 0xFFFF) * 129) & 0xFFFF
    r129 = ((right & 0xFFFF) * 129) & 0xFFFF
    if s16(mode) == 1:
        v = 0
        while v < m.u8(VOICES_IN_USE):
            if m.u16(_v(v, 0xE)) == (s16(ss) & 0xFFFF):
                m.wr(REGS + 16 * v + 0, 2, l129)
                m.wr(REGS + 16 * v + 2, 2, r129)
                m.wr(DIRTY + v, 1, m.u8(DIRTY + v) | 3)
            v += 1
    return m.h16(CUR + 0x16)


def vm_set_vol(m, ss, vab, prog, vol, pan):
    """0x8006d770, a channel's volume or pan (controllers 7 and 10): the bank
    and program selected (its answer not looked at), the mark; then every
    voice in use of this mark, program and vab -- the channel's volume (+0x4e)
    made 1 if it was 0 and is not the new one -- its velocity times the new
    volume over 127, times the bank's master volume, the program's volume
    (by the program's number) and the tone's (by that number's row and the
    voice's +0x14), the sequence's two volumes, then the tone's pan (by the
    voice's +0x14 alone: the row of program 0), the program's (by the voice's
    program index, +0x10) and the channel's `pan`, mono, and the squares
    over 0x3fff into the registers; how many."""
    ss &= 0xFFFFFFFF
    rec = _rec(m, ss & 0xFF, (ss >> 8) & 0xFF)
    vab_select(m, s16(vab), s16(prog))
    m.wr(CUR + 0x16, 2, ss)
    n = 0
    p = s16(prog)
    v = 0
    while v < m.u8(VOICES_IN_USE):
        if m.h16(_v(v, 0xE)) != s16(ss) or m.h16(_v(v, 0x12)) != p or m.h16(_v(v, 0x16)) != s16(vab):
            v += 1
            continue
        ch = m.u8(rec + 0x12)
        cv = m.h16(rec + 0x4E + 2 * ch)
        if cv != (vol & 0xFFFF) and cv == 0:
            m.wr(rec + 0x4E + 2 * ch, 2, 1)
        a0 = tdiv(s32(m.h16(_v(v, 8)) * (vol & 0xFFFF)), 0x7F)
        mv = m.u8(m.u32(CUR_HDR) + 0x18)
        a3 = tdiv(s32(a0 * ((mv << 14) - mv)), 0x3F01)
        pv = m.u8((m.u32(CUR_PROG) + (p << 4) + 1) & 0xFFFFFFFF)
        t = (m.u32(CUR_TONE) + (((p << 4) + m.h16(_v(v, 0x14))) << 5)) & 0xFFFFFFFF
        x = ((a3 * pv) & 0xFFFFFFFF) * m.u8(t + 2) & 0xFFFFFFFF
        x //= 0x3F01
        a3 = ((x * m.u16(rec + 0x74)) & 0xFFFFFFFF) // 0x7F
        t1 = ((x * m.u16(rec + 0x76)) & 0xFFFFFFFF) // 0x7F
        # the tone's pan off the row of the voice's +0x14 alone, the program's
        # sixteen left out -- as the code reads it (0x8006da70)
        tp = m.u8((m.u32(CUR_TONE) + (m.h16(_v(v, 0x14)) << 5) + 3) & 0xFFFFFFFF)
        if tp < 0x40:
            t1 = ((t1 * tp) & 0xFFFFFFFF) // 0x3F
            a1 = a3
        else:
            a1 = ((a3 * (0x7F - tp)) & 0xFFFFFFFF) // 0x3F
        pp = m.u8((m.u32(CUR_PROG) + (m.h16(_v(v, 0x10)) << 4) + 4) & 0xFFFFFFFF)
        if pp < 0x40:
            t1 = ((t1 * pp) & 0xFFFFFFFF) // 0x3F
        else:
            a1 = ((a1 * (0x7F - pp)) & 0xFFFFFFFF) // 0x3F
        cp = pan & 0xFF
        if cp < 0x40:
            t1 = ((t1 * cp) & 0xFFFFFFFF) // 0x3F
        else:
            a1 = ((a1 * (0x7F - cp)) & 0xFFFFFFFF) // 0x3F
        if m.h16(MONO) == 1:
            if a1 < t1:
                a1 = t1
            else:
                t1 = a1
        m.wr(REGS + 16 * v + 0, 2, ((a1 * a1) & 0xFFFFFFFF) // 0x3FFF)
        m.wr(REGS + 16 * v + 2, 2, ((t1 * t1) & 0xFFFFFFFF) // 0x3FFF)
        m.wr(DIRTY + v, 1, m.u8(DIRTY + v) | 3)
        n += 1
        v += 1
    return n


def _vm2_case(m, rng, banks):
    """A call of 0x8006d770, 0x8006d554 or 0x8006d2bc as the sequences make
    them, over the voices at random, some of them made the sequence's:
    (name, the arguments)."""
    _scramble(m, rng)
    seq = rng.choice((0, 0, 1))
    rec = _rec(m, seq)
    ch = rng.randrange(16)
    m.wr(rec + 0x12, 1, ch)
    m.wr(rec + 0x4E + 2 * ch, 2, rng.choice((0, 0x7F, rng.randrange(0x80))))
    m.wr(rec + 0x74, 2, rng.choice((0x7F, rng.randrange(0x80))))
    m.wr(rec + 0x76, 2, rng.choice((0x7F, rng.randrange(0x80))))
    vab = rng.choice(banks + banks + [rng.randrange(0x14)]) if banks else rng.randrange(0x14)
    prog = rng.choice((0, 0, rng.randrange(8)))
    for v in range(24):
        if m.u8(_v(v, 0x1B)) and rng.random() < 0.5:
            m.wr(_v(v, 0xE), 2, seq)
            if rng.random() < 0.8:
                m.wr(_v(v, 0x12), 2, prog)
                m.wr(_v(v, 0x16), 2, vab)
                m.wr(_v(v, 0x10), 2, rng.choice((prog, rng.randrange(8))))
                m.wr(_v(v, 0x14), 2, rng.randrange(4))
                m.wr(_v(v, 8), 2, rng.choice((0x7F, rng.randrange(0x80))))
    k = rng.randrange(3)
    if k == 0:
        return "set_vol", (seq, vab, prog, rng.choice((0x7F, 0, rng.randrange(0x80))),
                           rng.choice((0x40, rng.randrange(0x80))))
    if k == 1:
        return "seq_off", (seq,)
    return "seq_vol", (seq, rng.choice((0x7F, rng.randrange(0x100))), rng.choice((0x7F, rng.randrange(0x100))),
                       rng.choice((0, 1, 1)))


VM2 = {"set_vol": (VM_SET_VOL, vm_set_vol), "seq_off": (VM_SEQ_OFF, vm_seq_off),
       "seq_vol": (VM_SEQ_VOL, vm_seq_vol)}


def vm2_check(out=sys.stdout, per=60, seed=0x5EC):
    """The library's own 0x8006d770 (a channel's volume and pan), 0x8006d554
    (a sequence's voices off) and 0x8006d2bc (its volume) over every
    snapshot, the voices at random and some of them the sequence's, against
    the model: the answer, the library's state and both records byte for
    byte, every write to the chip."""
    import memcard
    import mipsrun
    rng = random.Random(seed)
    ok = n = 0
    first = None
    for path in memcard._snapshots():
        ram = open(path, "rb").read()
        banks = open_banks(ram)
        for _ in range(per):
            m = Mem(ram)
            name, args = _vm2_case(m, rng, banks)
            addr, fn = VM2[name]
            cpu = mipsrun.CPU(bytes(m.ram))
            io = []
            wr0 = cpu.wr

            def wr(a, k, v, wr0=wr0, io=io):
                if (a & 0x1FFFFFFF) >= 0x800000:
                    io.append((a, k, v & ((1 << (8 * k)) - 1)))
                wr0(a, k, v)
            cpu.wr = wr
            got = cpu.call(addr, *[a & 0xFFFFFFFF for a in args])   # a fifth on the stack
            want = fn(m, *args)
            n += 1
            span = STATE + [(_rec(m, k), SEQ_REC) for k in (0, 1)]
            same = (want is None or s16(got) == s16(want & 0xFFFF)) and io == m.io and all(
                cpu.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + k] == m.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + k]
                for a, k in span)
            if same:
                ok += 1
            elif first is None:
                diffs = [hex(a + i) for a, k in span for i in range(k)
                         if cpu.ram[(a & 0x1FFFFF) + i] != m.ram[(a & 0x1FFFFF) + i]]
                first = (f"{os.path.basename(path)} {name}{args}: game {s16(got)} model {want}, "
                         f"bytes {diffs[:8]}")
    print(f"  0x8006d770, 0x8006d554 and 0x8006d2bc -- a channel's volume and pan, a sequence's "
          f"voices off and its volume -- the library's own over every snapshot: {ok} of {n} runs "
          f"alike, the library's state and both records byte for byte", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def _vm_case(m, rng, banks):
    """A call of _SsVmKeyOn or _SsVmKeyOff as a sequence makes them, over the
    voices at random: the sequence's record's channel, its volume and the
    sequence's two volumes at random; a note some voice holds, now and then,
    for a key-off. (off, the arguments, the number)."""
    _scramble(m, rng)
    seq = rng.choice((0, 0, 1))
    rec = _rec(m, seq)
    ch = rng.randrange(16)
    m.wr(rec + 0x12, 1, ch)
    m.wr(rec + 0x4E + 2 * ch, 2, rng.choice((0x7F, 0x7F, 0, rng.randrange(0x80), rng.randrange(0x10000))))
    m.wr(rec + 0x74, 2, rng.choice((0x7F, rng.randrange(0x80))))
    m.wr(rec + 0x76, 2, rng.choice((0x7F, rng.randrange(0x80))))
    vab = rng.choice(banks + banks + [rng.randrange(0x14)]) if banks else rng.randrange(0x14)
    prog = rng.choice((0, 0, rng.randrange(8), rng.randrange(0x90)))
    note = rng.choice((0x3C, rng.randrange(0x80), rng.randrange(0x100)))
    ss = seq                                     # sub-sequence 0: the game's one
    off = rng.random() < 0.3
    if off:
        vs = [v for v in range(24) if m.u8(_v(v, 0x1B))]
        if vs and rng.random() < 0.7:
            v = rng.choice(vs)
            m.wr(_v(v, 0xE), 2, ss)
            m.wr(_v(v, 0xC), 2, note)
            m.wr(_v(v, 0x12), 2, prog)
            m.wr(_v(v, 0x16), 2, vab)
        return True, (ss, vab, prog, note), seq
    vel = rng.choice((0x7F, 0x40, rng.randrange(1, 0x80), 0))
    pan = rng.choice((0x40, rng.randrange(0x80)))
    return False, (ss, vab, prog, note, vel, pan), seq


def vm_check(out=sys.stdout, per=60, seed=0x5EB):
    """The library's own _SsVmKeyOn and _SsVmKeyOff over every snapshot, the
    voices at random as a game in play leaves them, against the model: the
    answer, the voice table, the registers for the SPU, the masks and the
    call's record byte for byte, and every write to the chip."""
    import memcard
    import mipsrun
    rng = random.Random(seed)
    ok = n = keyed = 0
    first = None
    for path in memcard._snapshots():
        ram = open(path, "rb").read()
        banks = open_banks(ram)
        for _ in range(per):
            m = Mem(ram)
            off, args, _seq = _vm_case(m, rng, banks)
            cpu = mipsrun.CPU(bytes(m.ram))
            io = []
            wr0 = cpu.wr

            def wr(a, k, v, wr0=wr0, io=io):
                if (a & 0x1FFFFFFF) >= 0x800000:
                    io.append((a, k, v & ((1 << (8 * k)) - 1)))
                wr0(a, k, v)
            cpu.wr = wr
            if off:
                got = s32(cpu.call(VM_KEY_OFF, *[a & 0xFFFFFFFF for a in args]))
                want = vm_key_off(m, *args)
            else:
                got = s32(cpu.call(VM_KEY_ON, *[a & 0xFFFFFFFF for a in args]))
                try:
                    want = vm_key_on(m, *args)
                except NotImplementedError:
                    continue
            n += 1
            same = got == want and io == m.io and all(
                cpu.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + k] == m.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + k]
                for a, k in STATE)
            if same:
                ok += 1
                keyed += (not off) and want not in (-1, 0)
            elif first is None:
                diffs = [hex(a + i) for a, k in STATE for i in range(k)
                         if cpu.ram[(a & 0x1FFFFF) + i] != m.ram[(a & 0x1FFFFF) + i]]
                first = (f"{os.path.basename(path)} {'key_off' if off else 'key_on'}{args}: game {got} "
                         f"model {want}, bytes {diffs[:8]}, io {io[:3]} / {m.io[:3]}")
    print(f"  _SsVmKeyOn and _SsVmKeyOff, the library's own over every snapshot: {ok} of {n} runs "
          f"alike -- the answer, the voice table, the registers for the SPU, the masks and the "
          f"call's record byte for byte, every write to the chip; {keyed} keyed a voice on",
          file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def _vm(m, name, *args):
    m.io.append(("vm", name) + tuple(a & 0xFFFF for a in args))


def sep_play(m, seq, sep, mode, loops):
    """0x8007197c (SsSepPlay): +0x90's 0x200 and 4 off, the loops (+0x46);
    mode 1 -- play -- its bit 1 on, +0x48 0, +0x2b 1 and the sequence's
    volume (0x8006d2bc with +0x74 and +0x76); mode 0 -- pause -- its bit 2."""
    r = _rec(m, seq, sep)
    m.wr(r + 0x90, 4, m.u32(r + 0x90) & ~0x200 & ~4)
    m.wr(r + 0x46, 2, loops)
    mode &= 0xFF
    if mode == 1:
        m.wr(r + 0x90, 4, m.u32(r + 0x90) | 1)
        m.wr(r + 0x48, 2, 0)
        m.wr(r + 0x2B, 1, 1)
        vm_seq_vol(m, (sep << 8) | seq, m.u16(r + 0x74), m.u16(r + 0x76), 0)
    elif mode == 0:
        m.wr(r + 0x90, 4, m.u32(r + 0x90) | 2)


def seq_play(m, seq, mode, loops):
    """0x80071a7c (SsSeqPlay): SsSepPlay of sub-sequence 0."""
    sep_play(m, s16(seq & 0xFFFF), 0, mode & 0xFF, s16(loops & 0xFFFF))


def note_arm(m, seq, sep, note, vel):
    """0x8006f8f4: nothing for a channel muted in +0xaa or a sequence whose
    left volume (+0x74) is 0; else a velocity keys the note on through the
    voice manager -- the vab id, the channel's program and pan -- and is kept
    at +0xa8, and none keys it off."""
    r = _rec(m, seq, sep)
    ch = m.u8(r + 0x12)
    pan = m.u8(r + 0x17 + ch)
    if (m.h16(r + 0xAA) >> ch) & 1 or m.u16(r + 0x74) == 0:
        return
    if vel:
        vm_key_on(m, (sep << 8) | seq, m.h16(r + 0x4C), m.u8(r + 0x2C + ch), note & 0xFF,
                  vel & 0xFF, pan)
        m.wr(r + 0xA8, 2, vel)
    else:
        vm_key_off(m, (sep << 8) | seq, m.h16(r + 0x4C), m.u8(r + 0x2C + ch), note & 0xFF)


def program_arm(m, seq, sep, prog):
    """0x8006f9d8: the channel's program, then the next delta time."""
    r = _rec(m, seq, sep)
    m.wr(r + 0x2C + m.u8(r + 0x12), 1, prog)
    m.wr(r + 0x88, 4, read_delta(m, seq, sep))


def control_arm(m, seq, sep, c):
    """0x8006fa50: the value after the controller; 0 the vab id, 7 the
    channel's volume and 10 its pan, each through the voice manager first
    (0x8006d770 with the volume and pan the voices are to have); past 0x79,
    and the controllers the table sends nowhere, nothing; then the next
    delta time."""
    r = _rec(m, seq, sep)
    q = m.u32(r + 4)
    m.wr(r + 4, 4, q + 1)
    val = m.u8(q)
    ch = m.u8(r + 0x12)
    if c <= 0x79 and c in UNREACHED:
        raise NotImplementedError(f"controller {c}")
    if c == 0:
        m.wr(r + 0x4C, 2, val)
    elif c == 7:
        vm_set_vol(m, (sep << 8) | seq, m.h16(r + 0x4C), m.u8(r + 0x2C + ch), val,
                   m.u8(r + 0x17 + ch))
        m.wr(r + 0x4E + 2 * ch, 2, val)
    elif c == 10:
        vm_set_vol(m, (sep << 8) | seq, m.h16(r + 0x4C), m.u8(r + 0x2C + ch),
                   m.h16(r + 0x4E + 2 * ch), val)
        m.wr(r + 0x17 + ch, 1, val)
    m.wr(r + 0x88, 4, read_delta(m, seq, sep))


def _speed(m, r, bpm):
    """+0x6e and +0x70 for a tempo of `bpm` at the tick rate, as
    _SsInitSoundSeq and the tempo event work them out."""
    rate = m.u32(TICK_RATE)
    per = (m.h16(r + 0x4A) * bpm) & 0xFFFFFFFF
    t60 = (rate * 60) & 0xFFFFFFFF
    if (per * 10) & 0xFFFFFFFF < t60:
        calls = ((rate * 600) & 0xFFFFFFFF) // per
        m.wr(r + 0x6E, 2, calls)
        m.wr(r + 0x70, 2, calls)
    else:
        q, rem = divmod((per * 10) & 0xFFFFFFFF, t60)
        m.wr(r + 0x6E, 2, 0xFFFF)
        m.wr(r + 0x70, 2, q + 1 if ((rate * 30) & 0xFFFFFFFF) < rem else q)


def meta_arm(m, seq, sep, k):
    """0x80070e38: ff 2f -- one more time round (+0x48); for loops 0 (the
    game's) or not yet done, back to the track's start, the sums and the
    delta 0 (no delta read: the next event is at once); done, the sequence
    stopped (+0x90's 1, 8 and 2 off, 0x200 and 4 on), its voices off, the
    next sequence (+0x3c) started when there is one, +0x88 the ticks a call.
    ff 51 -- the tempo: the beats a minute (+0x8c, not rounded), the speed
    again, the next delta. Anything else, nothing."""
    r = _rec(m, seq, sep)
    if k == 0x2F:
        n = (m.u16(r + 0x48) + 1) & 0xFFFF
        m.wr(r + 0x48, 2, n)
        loops = m.h16(r + 0x46)
        if loops == 0 or s16(n) < loops:
            m.wr(r + 4, 4, m.u32(r + 8))
            m.wr(r + 0x80, 4, 0)
            m.wr(r + 0x27, 1, 0)
            m.wr(r + 0x88, 4, 0)
            if loops != 0:
                m.wr(r + 0xC, 4, m.u32(r + 8))
            return
        f = m.u32(r + 0x90) & 0xFFFFFFFE & 0xFFFFFFF7 & 0xFFFFFFFD
        m.wr(r + 0x90, 4, f | 0x200 | 4)
        m.wr(r + 0x2B, 1, 0)
        m.wr(r + 0xC, 4, m.u32(r + 8))
        if m.u8(r + 0x3C) != 0xFF:
            _vm(m, "chain", m.u8(r + 0x3C), m.u8(r))
            m.wr(r + 0x2B, 1, 0)
            vm_seq_off(m, (sep << 8) | seq)
        vm_seq_off(m, (sep << 8) | seq)
        m.wr(r + 0x88, 4, m.h16(r + 0x70))
    elif k == 0x51:
        q = m.u32(r + 4)
        tempo = (m.u8(q) << 16) | (m.u8(q + 1) << 8) | m.u8(q + 2)
        m.wr(r + 4, 4, q + 3)
        bpm = 60000000 // tempo
        m.wr(r + 0x8C, 4, bpm)
        _speed(m, r, bpm)
        m.wr(r + 0x88, 4, read_delta(m, seq, sep))


def get_seq_data(m, seq, sep):
    """0x8006f65c (_SsGetSeqData): one event. A status byte sets the channel
    (+0x12) and the kind (+0x11, 0xff for any of 0xf0's); a data byte goes on
    in the kind before. A note reads its velocity and the next delta time
    (+0x88) before its arm; the others' arms read the delta themselves. A
    kind the arms do not take -- 0x80, 0xa0, 0xd0 -- is passed over."""
    r = _rec(m, seq, sep)
    p = m.u32(r + 4)
    m.wr(r + 4, 4, p + 1)
    b = m.u8(p)
    if b & 0x80:
        kind = b & 0xF0
        m.wr(r + 0x12, 1, b & 0xF)
        q = m.u32(r + 4)
        if kind == 0x90:
            m.wr(r + 0x11, 1, 0x90)
            m.wr(r + 4, 4, q + 2)
            note, vel = m.u8(q), m.u8(q + 1)
        elif kind == 0xB0:
            m.wr(r + 0x11, 1, 0xB0)
            m.wr(r + 4, 4, q + 1)
            return control_arm(m, seq, sep, m.u8(q))
        elif kind == 0xC0:
            m.wr(r + 0x11, 1, 0xC0)
            m.wr(r + 4, 4, q + 1)
            return program_arm(m, seq, sep, m.u8(q))
        elif kind == 0xE0:
            raise NotImplementedError("pitch bend")
        elif kind == 0xF0:
            m.wr(r + 0x11, 1, 0xFF)
            m.wr(r + 4, 4, q + 1)
            return meta_arm(m, seq, sep, m.u8(q))
        else:
            return
    else:
        kind = m.u8(r + 0x11)
        if kind == 0x90:
            m.wr(r + 4, 4, p + 2)
            note, vel = b, m.u8(p + 1)
        elif kind == 0xB0:
            return control_arm(m, seq, sep, b)
        elif kind == 0xC0:
            return program_arm(m, seq, sep, b)
        elif kind == 0xE0:
            raise NotImplementedError("pitch bend")
        elif kind == 0xFF:
            return meta_arm(m, seq, sep, b)
        else:
            return
    m.wr(r + 0x88, 4, read_delta(m, seq, sep))
    note_arm(m, seq, sep, note, vel)


def snd_play(m, seq, sep):
    """0x8006f54c (_SsSndPlay), a tick of a sequence playing: while what is
    left of the delta (+0x88) is more than the ticks a call (+0x70), either
    a call less to wait (+0x6e above 0), or at 0 the count again and a tick
    off the delta, or (+0x6e -1) the ticks a call off it; else the events,
    each with its delta, until a call's worth is spent, the rest left."""
    r = _rec(m, seq, sep)
    per = m.h16(r + 0x70)
    rem = s32(m.u32(r + 0x88))
    if rem - per > 0:
        calls = m.h16(r + 0x6E)
        if calls > 0:
            m.wr(r + 0x6E, 2, calls - 1)
        elif calls == 0:
            m.wr(r + 0x6E, 2, per)
            m.wr(r + 0x88, 4, rem - 1)
        else:
            m.wr(r + 0x88, 4, rem - per)
        return
    if per < rem:
        return
    total = rem
    while True:
        get_seq_data(m, seq, sep)
        d = s32(m.u32(r + 0x88))
        if d == 0:
            continue
        total += d
        if total < m.h16(r + 0x70):
            continue
        m.wr(r + 0x88, 4, total - m.h16(r + 0x70))
        return


def _hook_vm(cpu, said):
    for a, (name, n) in VM.items():
        if name != "chain":                      # the rest run as the library's own
            continue
        def fn(c, name=name, n=n):
            args = [c.r[4 + i] for i in range(min(n, 4))] + \
                   [c.rd(c.r[29] + 0x10 + 4 * i, 4) for i in range(max(0, n - 4))]
            said.append(("vm", name) + tuple(x & 0xFFFF for x in args))
        cpu.hooks[a] = fn
    cpu.hooks[PRINTF] = lambda c: said.append(("printf",))


def _events(d):
    """A SEQ's events as (delta, bytes after it), running status kept as the
    disc has it, to ff 2f 00."""
    import vab
    out, p, st = [], 15, None
    while p < len(d):
        dt, p = vab._vlq(d, p)
        start = p
        if d[p] & 0x80:
            st = d[p]
            p += 1
        if st == 0xFF:
            p += 2 + d[p + 1]
            out.append((dt, bytes(d[start:p])))
            if d[start + (1 if d[start] == 0xFF else 0)] == 0x2F:
                break
            continue
        p += 1 if (st >> 4) in (0xC, 0xD) else 2
        out.append((dt, bytes(d[start:p])))
    return out


def _vlq_bytes(v):
    b = [v & 0x7F]
    v >>= 7
    while v:
        b.append(0x80 | (v & 0x7F))
        v >>= 7
    return bytes(reversed(b))


def _synthetic(seqs):
    """Sequences the disc has none of, for the arms it does not reach: the
    first with a tempo event (ff 51) before every 40th event, slower and
    faster by turns; and its first 120 events alone, to be played with
    loops 2 -- twice round, then stopped."""
    d = seqs[0]
    ev = _events(d)
    out = bytearray(d[:15])
    k = 0
    for i, (dt, b) in enumerate(ev):
        if i % 40 == 39:
            k += 1
            t = (300000, 900000, 150000, 600000)[k % 4]
            out += _vlq_bytes(dt) + bytes([0xFF, 0x51, 3]) + t.to_bytes(3, "big")
            dt = 0
        out += _vlq_bytes(dt) + b
    short = bytearray(d[:15])
    for dt, b in ev[:120]:
        short += _vlq_bytes(dt) + b
    if short[-3:] != b"\xff\x2f\x00":
        short += _vlq_bytes(0) + b"\xff\x2f\x00"
    return [(bytes(out), 0), (bytes(short), 2)]


def play_check(out=sys.stdout, ticks=None, seed=0x5EA):
    """Each of the 23 sequences opened, played (loops 0, as the game does)
    and ticked past its end and round again -- 300 ticks past it, or `ticks`
    -- the library's own against the model, voice manager and all: after
    every tick the record and the library's voices, registers, masks and
    call record byte for byte, every write to the chip in order -- over a
    snapshot's RAM, with the music's bank (the vab id at 0x801b0a38): level
    4's for sequence 15, its music (silv1), level 0's for the rest (a1). A
    sequence not round once by then (+0x48) counts against it; and the two
    with their own bank, 0 and 15, must key voices."""
    import memcard
    import mipsrun
    seqs = _seqs()
    snaps = {os.path.basename(p)[:-4]: p for p in memcard._snapshots()}
    rams = {k: open(snaps[k], "rb").read() for k in ("a1", "silv1") if k in snaps}
    ok = n = keyed = total = 0
    first = None
    owned = set()
    runs = [(d, 0) for d in seqs] + _synthetic(seqs)
    for i, (d, loops) in enumerate(runs):
        ram = rams.get("silv1" if i == 15 else "a1") or next(iter(rams.values()))
        m = Mem(ram)
        for j, b in enumerate(d):
            m.ram[(SEQ_DATA & 0x1FFFFF) + j] = b
        m.wr(SEQ_MASK, 4, 0)
        vab = m.h16(0x801B0A38)
        cpu = mipsrun.CPU(bytes(m.ram))
        said, io = [], []
        _hook_vm(cpu, said)
        wr0 = cpu.wr

        def wr(a, k, v, wr0=wr0, io=io):
            if (a & 0x1FFFFFFF) >= 0x800000:
                io.append((a, k, v & ((1 << (8 * k)) - 1)))
            wr0(a, k, v)
        cpu.wr = wr
        seq = s32(cpu.call(SEQ_OPEN, SEQ_DATA, vab))
        cpu.call(SEQ_PLAY, seq & 0xFFFFFFFF, 1, loops)
        mseq = seq_open(m, SEQ_DATA, vab)
        seq_play(m, mseq, 1, loops)
        r = _rec(m, seq)
        span = [(r, SEQ_REC)] + STATE
        bad = None
        done = None
        ons = 0
        t = 0
        for t in range(ticks or 20000):
            if ticks is None and done is None and (
                    m.u32(r + 0x90) & 4 if loops else m.u16(r + 0x48) >= 1):
                done = t                         # round, or stopped: 300 more
            if done is not None and t >= done + 300:
                break
            if loops and t == 40:                # a pause asked for, and play again
                cpu.call(SEQ_PLAY, seq & 0xFFFFFFFF, 0, loops)
                seq_play(m, seq, 0, loops)
            if m.u32(r + 0x90) & 1:              # snd_tick's test of +0x90
                kon = m.u16(KON_LO) | m.u16(KON_HI)
                cpu.call(SEQ_STEP, seq, 0)
                snd_play(m, seq, 0)
                ons += (m.u16(KON_LO) | m.u16(KON_HI)) != kon
            mine_io = [x for x in m.io if isinstance(x[0], int)]
            mine_said = [x for x in m.io if not isinstance(x[0], int)]
            if io != mine_io or said != mine_said or any(
                    cpu.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + k] != m.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + k]
                    for a, k in span):
                bad = t
                break
        total += t + 1
        n += 1
        if bad is None and ticks is None and done is None:
            bad = "never round"
        if bad is None and ons == 0 and i in (0, 15):
            bad = "no voice keyed with its own bank"
        if bad is None:
            ok += 1
            keyed += ons
            if ons:
                owned.add(i)
        elif first is None:
            diffs = [hex(a + o) for a, k in span for o in range(k)
                     if cpu.ram[(a & 0x1FFFFF) + o] != m.ram[(a & 0x1FFFFF) + o]]
            first = (f"sequence {i} (vab {vab}) at tick {bad}: bytes {diffs[:8]}, "
                     f"chip {len(io)} / {len([x for x in m.io if isinstance(x[0], int)])} writes")
    print(f"  the sequences played, the library's own against the model: {ok} of {n} sequences "
          f"alike -- the disc's 23 and two of the check's own, with tempo events and with loops "
          f"2 and a pause -- {total} ticks in all, each past its end and round again, the voice "
          f"manager its own: after every tick the record, the voices, the registers, the masks "
          f"and the call's record byte for byte, every write to the chip; {keyed} ticks keyed "
          f"voices on, in {len(owned)} of the sequences", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


SEP_STOP = 0x80071E2C
SEQ_STOP = 0x80071F9C
SEQ_CLOSE = 0x80072CE8
SEQ_SET_VOL = 0x800677E8
SND_TICK = 0x80071FF0
SEQ_COUNT = 0x801E7578               # the numbers the table has (2)
SEP_COUNT = 0x801E7580               # sub-sequences a number (1)


def sep_stop(m, seq, sep):
    """0x80071e2c (SsSepStop): +0x90's 1, 2 and 8 off and 4 on, the
    sequence's voices let go, and the record back at the start -- the
    state 0, the first delta (+0x7c into +0x88), the tempo (+0x84 into
    +0x8c), the ticks a call (+0x72 into +0x70), the cursor at the track's
    start, each channel's program its number, pan 0x40 and volume 0x7f,
    +0x78 and +0x7a 0x7f."""
    r = _rec(m, seq, sep)
    m.wr(r + 0x90, 4, m.u32(r + 0x90) & 0xFFFFFFFE & 0xFFFFFFFD & 0xFFFFFFF7 | 4)
    vm_seq_off(m, (sep << 8) | seq)
    for o in (0x2B, 0x27, 0x13, 0x14, 0x29, 0x15, 0x16, 0x2A, 0x12, 0x28, 0x10, 0x11):
        m.wr(r + o, 1, 0)
    m.wr(r + 0x80, 4, 0)
    m.wr(r + 0x48, 2, 0)
    m.wr(r + 0x88, 4, m.u32(r + 0x7C))
    m.wr(r + 0x8C, 4, m.u32(r + 0x84))
    m.wr(r + 0x70, 2, m.u16(r + 0x72))
    m.wr(r + 4, 4, m.u32(r + 8))
    m.wr(r + 0xC, 4, m.u32(r + 8))
    for c in range(16):
        m.wr(r + 0x2C + c, 1, c)
        m.wr(r + 0x17 + c, 1, 0x40)
        m.wr(r + 0x4E + 2 * c, 2, 0x7F)
    m.wr(r + 0x78, 2, 0x7F)
    m.wr(r + 0x7A, 2, 0x7F)


def seq_stop(m, seq):
    """0x80071f9c (SsSeqStop): SsSepStop of sub-sequence 0."""
    sep_stop(m, s16(seq & 0xFFFF), 0)


def seq_close(m, seq):
    """0x80072b70, through 0x80072ce8 (SsSeqClose): the sequence's voices at
    volume 0 (0x8006d2bc, mode 1) and let go, its bit out of the open mask,
    and each of its records' +0x90, +0, +0x3e, +0x40, +0x42, +0x44, +0x94,
    +0x98, +0x9c, +0xa0 and +0xa4 0, +0x3c 0xff, +0x74 and +0x76 0x7f."""
    seq = s16(seq & 0xFFFF)
    vm_seq_vol(m, seq, 0, 0, 1)
    vm_seq_off(m, seq)
    m.wr(SEQ_MASK, 4, m.u32(SEQ_MASK) & ~(1 << seq))
    for sep in range(max(0, m.h16(SEP_COUNT))):
        r = _rec(m, seq, sep)
        m.wr(r + 0x90, 4, 0)
        m.wr(r + 0x3C, 1, 0xFF)
        m.wr(r + 0, 1, 0)
        for o in (0x3E, 0x40, 0x42, 0x44):
            m.wr(r + o, 2, 0)
        for o in (0x94, 0x98, 0xA4, 0xA0, 0x9C):
            m.wr(r + o, 4, 0)
        m.wr(r + 0x74, 2, 0x7F)
        m.wr(r + 0x76, 2, 0x7F)


def seq_set_vol(m, seq, left, right):
    """0x800677e8 (SsSeqSetVol), through 0x800677a4 (SsSepSetVol): the
    sequence's two volumes, mode 0 -- its voices left as they sound."""
    vm_seq_vol(m, s16(seq & 0xFFFF), s16(left & 0xFFFF), s16(right & 0xFFFF), 0)


SEQ_PAUSE = 0x8007311C              # cue_sound -> SsSepPause, 0x8007304c
SEQ_REPLAY = 0x80067ACC             # -> SsSepReplay, 0x80067a28


def vm_get_seq_vol(m, ss):
    """0x8006d43c: the mark into the call's record, the sequence's two
    volumes (+0x74, +0x76) back."""
    ss &= 0xFFFFFFFF
    m.wr(CUR + 0x16, 2, ss)
    rec = _rec(m, ss & 0xFF, (ss & 0xFF00) >> 8)
    return m.u16(rec + 0x74), m.u16(rec + 0x76)


def sep_pause(m, seq, sep):
    """0x8007304c (SsSepPause): the two volumes kept at +0x78 and +0x7a,
    +0x90's 1 and 8 off and 2 on -- the tick lets its voices go."""
    r = _rec(m, seq, sep)
    left, right = vm_get_seq_vol(m, (sep << 8) | seq)
    m.wr(r + 0x78, 2, left)
    m.wr(r + 0x7A, 2, right)
    m.wr(r + 0x90, 4, (m.u32(r + 0x90) & 0xFFFFFFFE & 0xFFFFFFF7) | 2)


def seq_pause(m, seq):
    """0x8007311c (cue_sound, SsSeqPause): SsSepPause of sub-sequence 0."""
    sep_pause(m, s16(seq & 0xFFFF), 0)


def sep_replay(m, seq, sep):
    """0x80067a28 (SsSepReplay): unless +0x90 has 0x204 or 0x100, its 2 off
    and 8 and 1 on -- the tick goes on from where it stood."""
    r = _rec(m, seq, sep)
    f = m.u32(r + 0x90)
    if f & 0x204 or f & 0x100:
        return
    m.wr(r + 0x90, 4, (f & 0xFFFFFFFD) | 8 | 1)


def seq_replay(m, seq):
    """0x80067acc (SsSeqReplay): SsSepReplay of sub-sequence 0."""
    sep_replay(m, s16(seq & 0xFFFF), 0)


def snd_tick(m, envx):
    """0x80071ff0, libsnd's whole tick: nothing while a call is inside
    (0x80185d68); the voices (voice_tick); then for every number open and
    each of its sub-sequences, by +0x90 -- 1, a tick of it (snd_play); 2
    (0x80072228), paused: its voices let go, +0x2b 0, the bit off; 8
    (0x800727a0), played again: +0x2b 1, the bit off; 4, SsSepStop and
    +0x90 0. The fades after a tick (0x10 to 0x80), which the game's music
    does not ask, are not read, and raise."""
    if m.u32(BUSY) == 1:
        return
    m.wr(BUSY, 4, 1)
    voice_tick(m, envx)
    for seq in range(max(0, m.h16(SEQ_COUNT))):
        if not m.u32(SEQ_MASK) & (1 << seq):
            continue
        for sep in range(max(0, m.h16(SEP_COUNT))):
            r = _rec(m, seq, sep)
            if m.u32(r + 0x90) & 1:
                snd_play(m, seq, sep)
                if m.u32(r + 0x90) & 0xF0:
                    raise NotImplementedError("a fade")
            if m.u32(r + 0x90) & 2:
                vm_seq_off(m, (sep << 8) | seq)
                m.wr(r + 0x2B, 1, 0)
                m.wr(r + 0x90, 4, m.u32(r + 0x90) & 0xFFFFFFFD)
            if m.u32(r + 0x90) & 8:
                m.wr(r + 0x2B, 1, 1)
                m.wr(r + 0x90, 4, m.u32(r + 0x90) & 0xFFFFFFF7)
            if m.u32(r + 0x90) & 4:
                sep_stop(m, seq, sep)
                m.wr(r + 0x90, 4, 0)
    m.wr(BUSY, 4, 0)


def tick_seq_check(out=sys.stdout, seed=0x5ED):
    """libsnd's whole tick, the library's own against the model, as the game
    plays its music: each of the 23 sequences opened and played with the
    music's bank of a snapshot (level 4's for 15, level 0's for the rest),
    then snd_tick every tick -- the voices' tick with the chip's envelopes as
    mipsrun reads them (0) and the sequence -- with SsSeqSetVol at random
    once, and SsSeqStop and SsSeqClose before the end, a few ticks after
    each: after every tick the library's state, the records and the open
    mask byte for byte, every write to the chip in order."""
    import memcard
    import mipsrun
    rng = random.Random(seed)
    seqs = _seqs()
    snaps = {os.path.basename(p)[:-4]: p for p in memcard._snapshots()}
    rams = {k: open(snaps[k], "rb").read() for k in ("a1", "silv1") if k in snaps}
    ok = n = ticks = 0
    first = None
    for i, d in enumerate(seqs):
        ram = rams.get("silv1" if i == 15 else "a1") or next(iter(rams.values()))
        m = Mem(ram)
        for j, b in enumerate(d):
            m.ram[(SEQ_DATA & 0x1FFFFF) + j] = b
        m.wr(SEQ_MASK, 4, 0)
        m.wr(BUSY, 4, 0)
        vab = m.h16(0x801B0A38)
        cpu = mipsrun.CPU(bytes(m.ram))
        said, io = [], []
        _hook_vm(cpu, said)
        wr0 = cpu.wr

        def wr(a, k, v, wr0=wr0, io=io):
            if (a & 0x1FFFFFFF) >= 0x800000:
                io.append((a, k, v & ((1 << (8 * k)) - 1)))
            wr0(a, k, v)
        cpu.wr = wr
        seq = s32(cpu.call(SEQ_OPEN, SEQ_DATA, vab))
        cpu.call(SEQ_PLAY, seq & 0xFFFFFFFF, 1, 0)
        seq_open(m, SEQ_DATA, vab)
        seq_play(m, seq, 1, 0)
        span = [(_rec(m, k), SEQ_REC) for k in (0, 1)] + STATE + [(SEQ_MASK, 4)]
        vol_at, stop_at, close_at, end = rng.randrange(50, 700), 800, 806, 812
        pause_at = rng.randrange(30, 600)
        replay_at = pause_at + rng.choice((1, 2, 30, rng.randrange(3, 150)))
        bad = None
        for t in range(end):
            if t == pause_at:
                cpu.call(SEQ_PAUSE, seq)
                seq_pause(m, seq)
            if t == replay_at:
                cpu.call(SEQ_REPLAY, seq)
                seq_replay(m, seq)
            if t == vol_at:
                l, r = rng.choice((0x50, 0x7F, 0, rng.randrange(0x80))), rng.choice((0x50, rng.randrange(0x80)))
                cpu.call(SEQ_SET_VOL, seq, l, r)
                seq_set_vol(m, seq, l, r)
            if t == stop_at:
                cpu.call(SEQ_STOP, seq)
                seq_stop(m, seq)
            if t == close_at:
                cpu.call(SEQ_CLOSE, seq)
                seq_close(m, seq)
            cpu.call(SND_TICK)
            snd_tick(m, [0] * 24)
            mine_io = [x for x in m.io if isinstance(x[0], int)]
            if io != mine_io or said != [x for x in m.io if not isinstance(x[0], int)] or any(
                    cpu.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + k] != m.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + k]
                    for a, k in span):
                bad = t
                break
        n += 1
        ticks += end
        if bad is None:
            ok += 1
        elif first is None:
            diffs = [hex(a + o) for a, k in span for o in range(k)
                     if cpu.ram[(a & 0x1FFFFF) + o] != m.ram[(a & 0x1FFFFF) + o]]
            first = f"sequence {i} at tick {bad}: bytes {diffs[:8]}, chip {len(io)} / {len(m.io)}"
    print(f"  snd_tick whole, the library's own against the model: {ok} of {n} sequences played "
          f"{ticks} ticks in all -- the voices' tick and the sequence's, a pause and a replay, "
          f"SsSeqSetVol, SsSeqStop and SsSeqClose among them -- the library's state, both "
          f"records and the open mask "
          f"byte for byte after every tick, every write to the chip", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def check(out=sys.stdout):
    a = game_check(out)
    b = tick_check(out)
    c = open_check(out)
    d = seq_check(out)
    e = play_check(out)
    f = vm_check(out)
    g = vm2_check(out)
    h = tick_seq_check(out)
    return a and b and c and d and e and f and g and h


if __name__ == "__main__":
    sys.exit(0 if check() else 1)
