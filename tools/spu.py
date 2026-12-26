#!/usr/bin/env python3
"""The sound chip's envelope, a sample at a time: the reference godot/spu.gd
is held to.

    python3 tools/spu.py                 a few envelopes, vertical blank by blank
    python3 tools/spu.py --reverb        the reverb's registers as each
                                         executable's own library writes them
    python3 tools/spu.py --check         the GAME.EXE banks' every tone's
                                         envelope runs to its end or a minute

**This is not the game.** The PlayStation's SPU runs a voice's ADSR envelope
in hardware, and what it does is its documentation's (psx-spx, "SPU ADSR
Envelope"), written out here sample by sample:

```
ADSR1  15 attack exponential  14-10 attack shift  9-8 attack step (+7 - n)
       7-4 decay shift (exponential, step -8)  3-0 sustain level, (n + 1) * 0x800
ADSR2  15 sustain exponential  14 sustain decreasing  12-8 sustain shift
       7-6 sustain step (+7 - n, or -8 + n decreasing)  5 release exponential
       4-0 release shift (step -8)

cycles = 1 << max(0, shift - 11);  step <<= max(0, 11 - shift)
exponential and rising, above 0x6000: cycles * 4
exponential and falling: step * level >> 15
wait cycles samples, then level += step, held to 0..0x7fff
```

-- both read off the level the wait began at. The attack ends at 0x7fff, the
decay at the sustain level, the release at 0, where the voice is off; the
sustain goes on until a key-off. ENVX is the level. A voice whose sample
ends without a repeat is silent at once.

The reverb is here too (`Reverb`, psx-spx's "SPU Reverb Formula"), the
reference godot/reverb.gd is held to; its registers are the game's --
`reverb_writes` runs GAME.EXE's and OPEN.EXE's own SsUtSetReverbType,
SsUtReverbOn and SsUtSetReverbDepth and keeps what they write to the chip.

What settles the envelope against the hardware is not here yet: libsnd copies every
voice's ENVX into its table's +6 every vertical blank (tools/libsnd.py), so a
session's RAM logged a blank at a time holds the chip's own envelopes
(BACKLOG.md, "Sound").
"""
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

VBLANK = 735
OFF, ATTACK, DECAY, SUSTAIN, RELEASE = range(5)


def rate(phase, a1, a2):
    """(shift, step, exponential, decreasing) of the phase."""
    if phase == ATTACK:
        return (a1 >> 10) & 0x1F, 7 - ((a1 >> 8) & 3), (a1 >> 15) & 1, False
    if phase == DECAY:
        return (a1 >> 4) & 0xF, -8, 1, True
    if phase == SUSTAIN:
        dec = bool((a2 >> 14) & 1)
        st = (a2 >> 6) & 3
        return (a2 >> 8) & 0x1F, (-8 + st) if dec else (7 - st), (a2 >> 15) & 1, dec
    if phase == RELEASE:
        return a2 & 0x1F, -8, (a2 >> 5) & 1, True
    return 0, 0, 0, False


class Voice:
    """One voice's envelope, from a key-on."""

    def __init__(self, a1, a2):
        self.a1, self.a2 = a1, a2
        self.phase, self.level = ATTACK, 0
        self._begin()

    def _begin(self):
        shift, step, expo, dec = rate(self.phase, self.a1, self.a2)
        cycles = 1 << max(0, shift - 11)
        step <<= max(0, 11 - shift)
        if expo and not dec and self.level > 0x6000:
            cycles *= 4
        if expo and dec:
            step = (step * self.level) >> 15
        self.wait, self.pending = cycles, step

    def key_off(self):
        if self.phase != OFF:
            self.phase = RELEASE
            self._begin()

    def sample(self):
        """One sample of the chip's clock."""
        if self.phase == OFF:
            return
        self.wait -= 1
        if self.wait > 0:
            return
        self.level = max(0, min(0x7FFF, self.level + self.pending))
        sustain = ((self.a1 & 0xF) + 1) * 0x800
        if self.phase == ATTACK and self.level >= 0x7FFF:
            self.phase = DECAY
        elif self.phase == DECAY and self.level <= sustain:
            self.phase = SUSTAIN
        elif self.phase == RELEASE and self.level <= 0:
            self.phase = OFF
        self._begin()


def run(a1, a2, blanks, off_at=-1, under=None):
    """ENVX after each of `blanks` vertical blanks, the key-off at blank
    `off_at` (before its samples) or never; with `under`, a list, the levels
    each blank's samples have, added up."""
    v = Voice(a1, a2)
    out = []
    for b in range(blanks):
        if b == off_at:
            v.key_off()
        lay = 0
        for _ in range(VBLANK):
            lay += v.level
            v.sample()
        out.append(v.level)
        if under is not None:
            under.append(lay)
    return out


# The reverb's registers, 0x1f801dc0 on, in their order.
REVERB = ("dAPF1 dAPF2 vIIR vCOMB1 vCOMB2 vCOMB3 vCOMB4 vWALL vAPF1 vAPF2 "
          "mLSAME mRSAME mLCOMB1 mRCOMB1 mLCOMB2 mRCOMB2 dLSAME dRSAME mLDIFF "
          "mRDIFF mLCOMB3 mRCOMB3 mLCOMB4 mRCOMB4 dLDIFF dRDIFF mLAPF1 mRAPF1 "
          "mLAPF2 mRAPF2 vLIN vRIN").split()
# SsUtSetReverbType, SsUtReverbOn and SsUtSetReverbDepth in each executable,
# with what its start hands them (GAME.EXE sub_8001509c, OPEN.EXE init_sound).
REVERB_CALLS = {"game": ((0x80067B60, 4), (0x80067B20,), (0x80067C10, 0x28, 0x28)),
                "open": ((0x800201E4, 5), (0x800201A4,), (0x80020294, 0x30, 0x30))}


def reverb_writes(exe):
    """What the executable's own library writes into the chip as its start
    sets the reverb: [offset from 0x1f801c00, value] in order."""
    import mipsrun
    if exe == "open":
        import title
        cpu = title._cpu()
    else:
        import routines
        with open(os.path.join(routines.ROOT, "out", "snap", routines.SNAP + ".ram"), "rb") as fh:
            cpu = mipsrun.CPU(fh.read())
    io, log = {}, []
    rd0, wr0 = cpu.rd, cpu.wr

    def rd(a, n):
        p = a & 0x1FFFFFFF
        return io.get(p, 0) if p >= 0x1F801000 else rd0(a, n)

    def wr(a, n, v):
        p = a & 0x1FFFFFFF
        if p < 0x1F801000:
            return wr0(a, n, v)
        io[p] = v & 0xFFFF
        log.append([p - 0x1F801C00, io[p]])

    cpu.rd, cpu.wr = rd, wr
    for c in REVERB_CALLS[exe]:
        cpu.call(*c)
    return log


def _s16(v):
    return ((v & 0xFFFF) ^ 0x8000) - 0x8000


def _sat(v):
    return max(-0x8000, min(0x7FFF, v))


class Reverb:
    """The chip's reverb as psx-spx writes it ("SPU Reverb Formula"), one
    sample of 22050 a second at a time; an address is mBASE and the
    register, in eights of bytes, and the place that moves on a halfword a
    sample and comes round at the end of the sound memory. `lead`: the combs
    read that many samples early (godot/reverb.gd `lead`)."""

    def __init__(self, writes, lead=0):
        io = dict((a, v) for a, v in writes)
        self.v = {n: io.get(0x1C0 + 2 * i, 0) for i, n in enumerate(REVERB)}
        self.base = io.get(0x1A2, 0)
        self.depth = _s16(io.get(0x184, 0)), _s16(io.get(0x186, 0))
        self.on = bool(io.get(0x1AA, 0) & 0x80)
        self.mem = [0] * ((0x10000 - self.base) * 4)
        self.at, self.lead = 0, lead

    def _a(self, name, off=0):
        return (self.at + self.v[name] * 4 + off) % len(self.mem)

    def sample(self, left, right):
        m, v, vol = self.mem, self.v, lambda n: _s16(self.v[n])
        into = {"L": vol("vLIN") * left >> 15, "R": vol("vRIN") * right >> 15}
        new = {}
        for side, other in (("L", "R"), ("R", "L")):
            for name, back in ((f"m{side}SAME", f"d{side}SAME"), (f"m{side}DIFF", f"d{other}DIFF")):
                was = m[self._a(name, -1)]
                x = _sat(into[side] + (m[self._a(back)] * vol("vWALL") >> 15) - was)
                new[self._a(name)] = _sat(was + (x * vol("vIIR") >> 15))
        for a, x in new.items():
            m[a] = x
        out = []
        for side, depth in zip("LR", self.depth):
            y = _sat(sum(vol(f"vCOMB{k}") * m[self._a(f"m{side}COMB{k}", self.lead)]
                         for k in (1, 2, 3, 4)) >> 15)
            for k in (1, 2):
                back = m[self._a(f"m{side}APF{k}", -4 * v[f"dAPF{k}"])]
                g = vol(f"vAPF{k}")
                t = _sat(y - (g * back >> 15))
                m[self._a(f"m{side}APF{k}")] = t
                y = _sat((t * g >> 15) + back)
            out.append(y * depth >> 15)
        self.at = (self.at + 1) % len(self.mem)
        return out


def reverb_cases(rng, n=8, length=6000):
    """Bursts and clicks of noise through each executable's room."""
    cases = []
    for i in range(n):
        exe = ("game", "open")[i % 2]
        lead = (0, 660, 0, 331)[i % 4]
        r = Reverb(reverb_writes(exe), lead)
        r.at = rng.randrange(len(r.mem))
        at0, loud = r.at, rng.choice((300, 8000, 0x7FFF))
        src, out = [], []
        for k in range(length):
            quiet = k % 2000 > rng.choice((1, 40, 900))
            pair = (0, 0) if quiet else (rng.randint(-loud, loud), rng.randint(-loud, loud))
            src += pair
            out += r.sample(*pair)
        cases.append({"exe": exe, "lead": lead, "at": at0, "in": src, "out": out,
                      "end": [r.at, sum((j + 1) * x for j, x in enumerate(r.mem)) & 0x7FFFFFFF]})
    return cases


def _words(rng):
    import vab
    tones = [d["adsr"] for _k, vh, _vb in vab.banks() for _p, _t, d in vab.tones(vh)]
    if rng.random() < 0.7:
        return rng.choice(tones)
    return rng.randrange(0x10000), rng.randrange(0x10000)


def export(out_dir, n=160, seed=0xAD5):
    """spucheck.json for godot/selftest.gd: envelopes off the banks' own ADSR
    words and random ones, a key-off somewhere or never, blank by blank."""
    import json
    rng = random.Random(seed)
    cases = []
    for _ in range(n):
        a1, a2 = _words(rng)
        blanks = rng.choice((30, 60, 120))
        off = rng.choice((-1, rng.randrange(blanks), rng.randrange(1, 20)))
        under = []
        cases.append({"adsr": [a1, a2], "off": off, "envx": run(a1, a2, blanks, off, under), "under": under})
    path = os.path.join(out_dir, "spucheck.json")
    with open(path, "w") as fh:
        json.dump({"cases": cases, "reverb": reverb_cases(rng)}, fh, separators=(",", ":"))
    return path


def check(out=sys.stdout):
    """Every tone's envelope on the disc, with a key-off after a second: the
    blanks until silent (a sustain that does not fall only ends at its
    key-off)."""
    import vab
    seen = {}
    for _k, vh, _vb in vab.banks():
        for _p, _t, d in vab.tones(vh):
            seen[d["adsr"]] = seen.get(d["adsr"], 0) + 1
    ended = 0
    longest = 0
    for (a1, a2) in seen:
        e = run(a1, a2, 600, 60)
        z = next((i for i, x in enumerate(e) if x == 0), None)
        if z is not None:
            ended += 1
            longest = max(longest, z)
    print(f"  the banks' {len(seen)} ADSR pairs, keyed off after 60 blanks: {ended} of "
          f"{len(seen)} silent within ten seconds, the last after {longest} blanks",
          file=out)
    return True


def parse_log(path):
    """emu/bp30.lua's VB lines: [(blank, envx[24], kon, koff, {voice: regs})]."""
    out = []
    with open(path) as fh:
        for line in fh:
            if not line.startswith("VB "):
                continue
            parts = line.split()
            blank = int(parts[1])
            env = [int(x, 16) for x in parts[2][4:].split(",")]
            kon = int(parts[3][4:], 16)
            koff = int(parts[4][5:], 16)
            regs = {}
            for p in parts[5:]:
                v, h = p.split(":")
                b = bytes.fromhex(h)
                regs[int(v)] = [int.from_bytes(b[i:i + 2], "little") for i in range(0, 12, 2)]
            out.append((blank, env, kon, koff, regs))
    return out


BASES = (0x1000, 0x19800, 0x41800, 0x44800, 0x47800) + tuple(
    0x52000 + 39 * 1024 * i for i in range(4)) + tuple(0x4A800 + 15 * 1024 * i for i in range(2))


def address_map():
    """Every sample of every pair at every address a bank slot puts one:
    address / 8 -> [(pair, sample, length, loop)]."""
    import vab
    out = {}
    for k, vh, vb in vab.banks():
        _n, sizes = vab.layout(vh)
        vs = vab.head(vh)["samples"]
        lengths, at = [], 0
        for j in range(1, vs + 1):
            sz = sizes[j]
            pcm, loop = vab.voice_decode(vb[at:at + sz]) if sz else ([], -1)
            lengths.append((len(pcm), loop))
            at += sz
        for base in BASES:
            a = base
            for j in range(1, vs + 1):
                out.setdefault(a >> 3, []).append((k, j) + lengths[j - 1])
                a += sizes[j]
    return out


def envelopes(log, per=VBLANK):
    """Each voice's life in the log, from its key-on to the next key-on or the
    log's end: (voice, adsr1, adsr2, pitch, address, envx after each blank,
    the blank of its key-off or -1)."""
    out = []
    life = {}
    for i, (_b, env, kon, koff, regs) in enumerate(log):
        for v, (start, r) in list(life.items()):
            if kon >> v & 1 or i == len(log) - 1:
                out.append((v, r, start, i))
                del life[v]
        for v in range(24):
            if kon >> v & 1 and v in regs:
                life[v] = (i, regs[v])
    lives = []
    for v, r, start, end in out:
        envx = [log[t][1][v] for t in range(start + 1, end)]
        off = next((t - start for t in range(start + 1, end) if log[t][3] >> v & 1), -1)
        lives.append((v, r[4], r[5], r[2], r[3], envx, off))
    return lives


def emu_check(path, out=sys.stdout, per=VBLANK):
    """The chip's own envelopes, as emu/bp30.lua logged them in play, against
    run(): every voice whose sample is known by its address (one pair's at
    one of the slots' addresses), blank by blank until its next key-on --
    the sample's end without a repeat silent at once, `per` samples a blank."""
    log = parse_log(path)
    amap = address_map()
    ok = n = unknown = 0
    blanks = 0
    first = None
    for v, a1, a2, pitch, addr, envx, off in envelopes(log, per):
        cands = {(c[2], c[3]) for c in amap.get(addr, [])}
        if len(cands) != 1 or not envx:
            unknown += 1
            continue
        length, loop = next(iter(cands))
        want = run_voice(a1, a2, len(envx), off, pitch, length, loop, per)
        n += 1
        blanks += len(envx)
        if want == envx:
            ok += 1
        elif first is None:
            bad = next(i for i in range(len(envx)) if envx[i] != want[i])
            first = (f"voice {v} adsr {a1:#06x} {a2:#06x} pitch {pitch:#x} length {length} "
                     f"loop {loop} off {off}: blank {bad}: chip {envx[max(0, bad - 2):bad + 4]} "
                     f"model {want[max(0, bad - 2):bad + 4]}")
    print(f"  the chip's envelopes in play (emu/bp30.lua), against the model at {per} "
          f"samples a blank: {ok} of {n} voices' lives alike, {blanks} blanks; {unknown} "
          f"whose sample the address does not settle", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def run_voice(a1, a2, blanks, off_at, pitch, length, loop, per=VBLANK):
    """run() with the sample: a voice whose sample ends without a repeat is
    silent from the blank its place passes the end."""
    v = Voice(a1, a2)
    out = []
    pos = 0.0
    step = min(pitch, 0x3FFF) / 4096.0
    for b in range(blanks):
        if b == off_at:
            v.key_off()
        for _ in range(int(per)):
            v.sample()
        pos += per * step
        if loop < 0 and pos >= length:
            v.phase, v.level = OFF, 0
        out.append(v.level)
    return out


if __name__ == "__main__":
    if "--emu" in sys.argv[1:]:
        a = sys.argv[1:]
        path = a[a.index("--emu") + 1]
        per = float(a[a.index("--per") + 1]) if "--per" in a else VBLANK
        sys.exit(0 if emu_check(path, per=per) else 1)
    if "--check" in sys.argv[1:]:
        sys.exit(0 if check() else 1)
    if "--reverb" in sys.argv[1:]:
        for exe in REVERB_CALLS:
            print(f"{exe}: " + " ".join(f"{a:#x}={v:#x}" for a, v in reverb_writes(exe)))
        sys.exit(0)
    print(__doc__)
    for a1, a2 in ((0x80FF, 0x5FC0), (0x000F, 0x1FC0), (0x8F00, 0x0005)):
        print(f"  {a1:#06x} {a2:#06x}: {run(a1, a2, 20, 10)}")
