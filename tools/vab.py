#!/usr/bin/env python3
"""The sounds: `VAB.T`'s banks and sequences.

    python3 tools/vab.py               every bank and sequence, one line each
    python3 tools/vab.py --check       every bank's sizes, every sample's
                                       blocks, every sequence's events, the
                                       checksums, and what the level blocks
                                       ask for
    python3 tools/vab.py --wav [DIR]   every sample as a 16-bit WAV, into
                                       out/sound/ unless told otherwise
    python3 tools/vab.py --godot [DIR] the headers and the samples as voices
                                       play them, for the port (out/godot/)

**`VAB.T` is 594 entries, and 349 of them are empty.** The rest are 111
banks, each a pair -- a header, `pBAV`, at the even entry `2k`, and its
samples at `2k + 1` -- and 23 sequences, `pQES`, at 546..568. The pairing is
the code's: `vab_load(archive, k, slot)` (`0x80015ce0`) hands `sub_80019df0`
the entry `k << 1` (`0x80015ee8`), its callback `vab_load_step` (`0x80015908`,
found by hand: nothing calls it or stores it as a word) opens it as a header at the slot's SPU address
(`vab_open_head`, libsnd's SsVabOpenHeadSticky) and the samples are sent after
it 0xa000 bytes at a time (`vab_send_part`, SsVabTransBodyPartly); and the
disc agrees, each header's size field being the header plus exactly the next
entry's samples.

**A bank** is libsnd's: a 32-byte head (`pBAV`, version 6 or 7, the size of
the whole, the counts of programs, tones and samples, the master volume and
pan), 128 programs of 16 bytes, 16 tones of 32 bytes for each program, and
256 halfwords, each sample's size over 8 -- the first 0. Entries are padded
to 2048 bytes. **A sample** is the SPU's ADPCM: blocks of 16 bytes, a shift
(low nibble) and a filter (high), a flag byte -- 1 the end, 2 repeat, 4 the
loop's start -- and 28 four-bit samples; `decode` is the SPU's five filters.
**A sequence** is libsnd's SEQ: `pQES`, version, ticks a quarter (big-endian
halfword), the tempo in microseconds a quarter (three bytes), the rhythm, then
MIDI events with running status to the end of track, `ff 2f 00`.

What loads what, off the code:

    pair 0        init_level_state, at boot     slot 0, SPU 0x1000
    pair n + 1    level_load, the level block's slot 1, SPU 0x19800
                  byte 3 (0x80018b78)
    pair t + 0x2f equip_weapon: t the +0 of the   slot 2, SPU 0x41800
                  row the weapon's sound byte
                  + 0x60 names at 0x801b0fec
    pair t + 0x5e set_spell_a and set_spell_b:  slot t
                  t the +0 of row spell + 0x90
    entry 0x222+n level_load, the block's byte 4, read whole and started
                  while n is under 100

`--check` holds all of it to the disc: the sizes, every block's filter and
shift and every sample's end, every sequence walked to its end, the archive
checksum (`tools/tsum.py`) on every header and sequence -- the samples carry
none -- and every sound and music byte of the 33 level blocks the crossings
carry (`tools/crossing.py`) naming a bank pair or a sequence. `--godot`
writes the headers and the samples as a voice plays them for the port
(godot/audio.gd, godot/spu.gd); the sequences are not played yet.
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
VAB = os.path.join(ROOT, "extract", "CD", "COM", "VAB.T")
SECTOR = 2048
HEAD, PROGRAMS, PROGRAM_ROW, TONES, TONE_ROW = 32, 128, 16, 16, 32
SEQ_FIRST = 0x222                 # level_load's music, 0x222 + n % 100
FILTERS = ((0, 0), (60, 0), (115, -52), (98, -55), (122, -60))
RATE = 44100                      # a sample played at its own pitch, 0x1000


def _arc(path=VAB):
    from tarc import TArc
    return TArc(path)


def _pad(n):
    return (n + SECTOR - 1) // SECTOR * SECTOR


def head(vh):
    """The bank's head as a dict."""
    (form, ver, ident, size, _r0, ps, ts, vs, mvol, pan, a1, a2,
     _r1) = struct.unpack_from("<4I4H4BI", vh, 0)
    return {"form": form, "version": ver, "id": ident, "size": size,
            "programs": ps, "tones": ts, "samples": vs, "volume": mvol, "pan": pan,
            "attr": (a1, a2)}


def layout(vh):
    """(the header's own length, the 256 sample sizes in bytes)."""
    ps = head(vh)["programs"]
    at = HEAD + PROGRAMS * PROGRAM_ROW + ps * TONES * TONE_ROW
    sizes = [8 * s for s in struct.unpack_from("<256H", vh, at)]
    return at + 512, sizes


def tones(vh):
    """[(program, tone, dict)] of every tone a program has: its priority,
    mode, volume, pan, centre note and fine tune, note range, the two ADSR
    words, its program and the sample it plays (1 up). The programs in use
    need not be the first: a bank's 128 program rows are by number, and the
    tone table holds 16 rows for each program in use, in order."""
    out = []
    used = [p for p in range(PROGRAMS) if vh[HEAD + PROGRAM_ROW * p]]
    for block, p in enumerate(used):
        n = vh[HEAD + PROGRAM_ROW * p]
        for t in range(n):
            o = HEAD + PROGRAMS * PROGRAM_ROW + (block * TONES + t) * TONE_ROW
            (prior, mode, vol, pan, centre, shift, lo, hi, _vw, _vt, _pw, _pt,
             pbmin, pbmax, _r1, _r2) = struct.unpack_from("<16B", vh, o)
            adsr1, adsr2, prog, vag = struct.unpack_from("<2H2h", vh, o + 16)
            out.append((p, t, {"priority": prior, "mode": mode, "volume": vol,
                               "pan": pan, "centre": centre, "fine": shift,
                               "notes": (lo, hi), "bend": (pbmin, pbmax),
                               "adsr": (adsr1, adsr2), "program": prog,
                               "sample": vag}))
    return out


def banks(path=VAB):
    """[(k, header, samples)] for every pair on the disc."""
    a = _arc(path)
    out = []
    for i in range(0, a.count - 1, 2):
        vh = a.raw(i)
        if vh[:4] == b"pBAV":
            out.append((i // 2, vh, a.raw(i + 1)))
    return out


def samples(vh, vb):
    """The bank's samples, 1 up, as raw ADPCM."""
    _n, sizes = layout(vh)
    out, at = [], 0
    for s in sizes[1:]:
        if not s:
            continue
        out.append(vb[at:at + s])
        at += s
    return out


def decode(vag):
    """The SPU's decoding of one sample to signed 16-bit PCM, up to the first
    block that ends without repeating (flags 1) or the last."""
    pcm = []
    old = older = 0
    for k in range(0, len(vag) - 15, 16):
        shift, filt = vag[k] & 15, min(vag[k] >> 4, 4)
        f0, f1 = FILTERS[filt]
        for b in vag[k + 2:k + 16]:
            for nib in (b & 15, b >> 4):
                s = (nib - 16 if nib & 8 else nib) << 12
                s >>= shift
                s += (old * f0 + older * f1 + 32) >> 6
                s = max(-0x8000, min(0x7FFF, s))
                pcm.append(s)
                older, old = old, s
        if vag[k + 1] & 3 == 1:
            break
    return pcm


def write_wav(path, pcm, rate=RATE):
    data = struct.pack(f"<{len(pcm)}h", *pcm)
    with open(path, "wb") as fh:
        fh.write(b"RIFF" + struct.pack("<I", 36 + len(data)) + b"WAVE")
        fh.write(b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, rate, rate * 2, 2, 16))
        fh.write(b"data" + struct.pack("<I", len(data)) + data)


def _vlq(d, p):
    v = 0
    while True:
        b = d[p]
        p += 1
        v = (v << 7) | (b & 0x7F)
        if not b & 0x80:
            return v, p


def sequence(d):
    """The SEQ's header and its events walked to the end of track: a dict,
    "end" the offset after `ff 2f 00` or None."""
    out = {"form": d[:4], "version": struct.unpack_from(">I", d, 4)[0],
           "resolution": struct.unpack_from(">H", d, 8)[0],
           "tempo": (d[10] << 16) | (d[11] << 8) | d[12], "rhythm": (d[13], d[14]),
           "notes": 0, "channels": set(), "ticks": 0, "end": None}
    p, status = 15, None
    try:
        while p < len(d):
            dt, p = _vlq(d, p)
            out["ticks"] += dt
            if d[p] & 0x80:
                status = d[p]
                p += 1
            if status is None:
                return out
            if status == 0xFF:
                kind, n = d[p], d[p + 1]
                p += 2 + n
                if kind == 0x2F:
                    out["end"] = p
                    return out
                continue
            hi = status >> 4
            out["channels"].add(status & 15)
            if hi in (0x8, 0x9, 0xA, 0xB, 0xE):
                if hi == 0x9 and d[p + 1]:
                    out["notes"] += 1
                p += 2
            elif hi in (0xC, 0xD):
                p += 1
            else:
                return out
    except IndexError:
        pass
    return out


def check(out=sys.stdout, path=VAB):
    import crossing
    import tsum
    a = _arc(path)
    good = n = 0
    for _k, vh, vb in banks(path):
        h = head(vh)
        hl, sizes = layout(vh)
        nz = [s for s in sizes[1:] if s]
        n += 1
        good += (h["size"] == hl + sum(nz) and len(vh) == _pad(hl) and len(vb) == _pad(sum(nz))
                 and sizes[0] == 0 and len(nz) == h["samples"]
                 and all(s == 0 for s in sizes[1 + h["samples"]:]))
    print(f"  the banks: {good} of {n} pairs whose size is the header and its samples, "
          f"padded to sectors, the samples counted alike", file=out)
    nb = okb = nt = okt = 0
    for _k, vh, _vb in banks(path):
        h = head(vh)
        ts = tones(vh)
        used = sum(1 for p in range(PROGRAMS) if vh[HEAD + PROGRAM_ROW * p])
        nb += 1
        okb += len(ts) == h["tones"] and used == h["programs"]
        for p, _t, d in ts:
            nt += 1
            okt += (1 <= d["sample"] <= h["samples"] and d["program"] == p
                    and d["notes"][0] <= d["notes"][1])
    print(f"  the programs: {okb} of {nb} banks whose programs in use and their tones "
          f"are the head's counts; {okt} of {nt} tones naming their own program, a "
          f"sample the bank has and a note range low to high", file=out)
    good += okb - nb
    good -= nt - okt
    ns = whole = ended = early = 0
    bad_blocks = 0
    for _k, vh, vb in banks(path):
        for vag in samples(vh, vb):
            ns += 1
            blocks = [vag[i:i + 16] for i in range(0, len(vag), 16)]
            whole += len(vag) % 16 == 0 and blocks[0] == bytes(16)
            bad_blocks += sum(1 for b in blocks if b[0] >> 4 > 4 or b[0] & 15 > 12)
            ends = [i for i, b in enumerate(blocks) if b[1] & 1]
            if ends:
                ended += 1
                early += ends[0] < len(blocks) - 2
    print(f"  the samples: {whole} of {ns} whole blocks from a silent first, "
          f"{bad_blocks} blocks with a filter past 4 or a shift past 12, {ended} of {ns} "
          f"with an end flag ({early} of them an end before the last two blocks)", file=out)
    seqs = [i for i in range(a.count) if a.raw(i)[:4] == b"pQES"]
    walked = sum(1 for i in seqs if sequence(a.raw(i))["end"] is not None)
    print(f"  the sequences: {walked} of {len(seqs)} walked to the end of track, "
          f"entries {seqs[0]}..{seqs[-1]}", file=out)
    sums = {"pBAV": [0, 0], "pQES": [0, 0], "samples": [0, 0]}
    for i in range(a.count):
        d = a.raw(i)
        if not d:
            continue
        k = d[:4].decode("latin1") if d[:4] in (b"pBAV", b"pQES") else "samples"
        sums[k][0] += bool(tsum.verify(d))
        sums[k][1] += 1
    print(f"  the checksum: {sums['pBAV'][0]} of {sums['pBAV'][1]} headers, "
          f"{sums['pQES'][0]} of {sums['pQES'][1]} sequences, {sums['samples'][0]} of "
          f"{sums['samples'][1]} sample entries", file=out)
    pairs = {k for k, _vh, _vb in banks(path)}
    blocks = set()
    for lv in range(28):
        for t in crossing.triggers(lv):
            blocks.add(tuple(t["block"]))
    sound = sorted({b[3] for b in blocks if b[3] != 0xFF})
    music = sorted({b[4] for b in blocks if b[4] != 0xFF})
    s_ok = sum(1 for v in sound if v + 1 in pairs)
    m_ok = sum(1 for v in music if v < 100 and a.raw(SEQ_FIRST + v % 100)[:4] == b"pQES")
    print(f"  the level blocks: {s_ok} of {len(sound)} sound bytes name a bank pair "
          f"(pairs {min(sound) + 1}..{max(sound) + 1}), {m_ok} of {len(music)} music bytes a "
          f"sequence", file=out)
    return (good == n and whole == ns and not bad_blocks and ended == ns
            and walked == len(seqs) and sums["pBAV"][0] == sums["pBAV"][1]
            and sums["pQES"][0] == sums["pQES"][1] and s_ok == len(sound)
            and m_ok == len(music))


def show(out=sys.stdout, path=VAB):
    a = _arc(path)
    for k, vh, vb in banks(path):
        h = head(vh)
        print(f"  pair {k:3d} (entries {2 * k}, {2 * k + 1})  version {h['version']}  "
              f"{h['programs']:2d} programs {h['tones']:2d} tones {h['samples']:2d} samples  "
              f"{sum(len(s) for s in samples(vh, vb)):6d} bytes of them", file=out)
    for i in range(a.count):
        d = a.raw(i)
        if d[:4] == b"pQES":
            s = sequence(d)
            print(f"  sequence {i} (0x222 + {i - SEQ_FIRST:2d})  {s['resolution']} a quarter, "
                  f"{60e6 / s['tempo']:5.1f} a minute, {s['rhythm'][0]}/{1 << s['rhythm'][1]}, "
                  f"{s['notes']:4d} notes on {len(s['channels']):2d} channels", file=out)


def wav(out_dir, path=VAB):
    os.makedirs(out_dir, exist_ok=True)
    n = 0
    for k, vh, vb in banks(path):
        for j, vag in enumerate(samples(vh, vb), 1):
            write_wav(os.path.join(out_dir, f"pair{k:03d}_{j:02d}.wav"), decode(vag))
            n += 1
    return n


def voice_decode(vag):
    """The sample as a voice plays it: decoded by the SPU's five filters up to
    the first block whose flags have the end (bit 0), and the loop -- with
    the repeat (bit 1) at that end, from the last block flagged as the loop's
    start (bit 2) at or before it, which is where the SPU's repeat address
    stands, else from the first block (the repeat address the voice had: not
    known here). (pcm, loop_begin or -1). The decoder's state at the loop is
    the first pass's, not the one coming round again: a few samples' worth."""
    pcm = []
    old = older = 0
    start = 0
    for k in range(0, len(vag) - 15, 16):
        flags = vag[k + 1]
        if flags & 4:
            start = len(pcm)
        shift, filt = vag[k] & 15, min(vag[k] >> 4, 4)
        f0, f1 = FILTERS[filt]
        for b in vag[k + 2:k + 16]:
            for nib in (b & 15, b >> 4):
                x = (nib - 16 if nib & 8 else nib) << 12
                x >>= shift
                x += (old * f0 + older * f1 + 32) >> 6
                x = max(-0x8000, min(0x7FFF, x))
                pcm.append(x)
                older, old = old, x
        if flags & 1:
            return pcm, (start if flags & 2 else -1)
    return pcm, -1


# The chip plays a sample back through four of its points weighed by a table of
# 512 (psx-spx, "4-Point Gaussian Interpolation"), whatever the pitch, which
# takes the top off it; Godot draws a straight line between two. What the one
# does over the other, as five weights on the sample itself: least squares over
# the sample's own band, both ways of playing it worked out at the table's 256
# places between two points. Of the chip's loudness at 0, 0.1 .. 0.4 of the
# sample's rate it is within 0.2 dB, and 1.1 dB over at 0.5 -- where without it
# Godot's is 0.2, 0.4, 1.1, 2.3, 3.9 and 6 dB over.
CHIP_FILTER = (-0.01538, 0.0998, 0.79958, 0.0998, -0.01538)


def as_played(pcm, loop):
    """The sample as Godot has to be handed it to sound as the chip plays it:
    CHIP_FILTER over it, silence before it, its loop's start after its end."""
    n = len(pcm)
    if not n:
        return pcm
    after = [pcm[loop + k % (n - loop)] for k in range(2)] if 0 <= loop < n else [0, 0]
    p = [0, 0, *pcm, *after]
    a, b, c, _b, _a = CHIP_FILTER
    return [max(-0x8000, min(0x7FFF, round(a * (v + z) + b * (w + y) + c * x)))
            for v, w, x, y, z in zip(p, p[1:], p[2:], p[3:], p[4:])]


def bank_files(d, stem, vh, vb):
    """One bank for the port, into `d`: its header as the disc has it
    (`stem`.vh), its samples as a voice plays them, signed 16-bit one after
    another (`stem`.pcm, through as_played); and its rows -- each sample by number from 1, its
    place and length in the .pcm, its loop's start (or -1) and its size in
    the SPU's memory, the header's halfword << 3, which open_head lays the
    addresses out by."""
    n, sizes = layout(vh)
    vs = head(vh)["samples"]
    rows, pcm, at = [], [], 0
    for j in range(1, vs + 1):
        sz = sizes[j]
        p, loop = voice_decode(vb[at:at + sz]) if sz else ([], -1)
        rows.append([len(pcm), len(p), loop, sz])
        pcm.extend(as_played(p, loop))
        at += sz
    with open(os.path.join(d, f"{stem}.vh"), "wb") as fh:
        fh.write(vh[:n])
    with open(os.path.join(d, f"{stem}.pcm"), "wb") as fh:
        fh.write(struct.pack(f"<{len(pcm)}h", *pcm))
    return rows


def godot(out_dir, path=VAB):
    """For the port (godot/audio.gd), into `out_dir`/sound/: each pair's
    header as the disc has it (`pairNNN.vh`), its samples as a voice plays
    them, signed 16-bit one after another (`pairNNN.pcm`), and `pairs.json`
    -- for each pair, each sample by number from 1 its place and length in
    the .pcm, its loop's start (or -1) and its size in the SPU's memory, the
    header's halfword << 3, which open_head lays the addresses out by, and the
    header's sectors on the disc -- and
    the 23 sequences, seqNN.seq, with seqs.json."""
    import json
    d = os.path.join(out_dir, "sound")
    os.makedirs(d, exist_ok=True)
    index = {}
    for k, vh, vb in banks(path):
        index[k] = {"head": (len(vh) + 0x7FF) >> 11,
                    "samples": bank_files(d, f"pair{k:03d}", vh, vb)}
    with open(os.path.join(d, "pairs.json"), "w") as fh:
        json.dump(index, fh, separators=(",", ":"))
    # The music: each sequence as the disc has it, seqNN.seq for level_load's
    # byte 4 = NN (entry 0x222 + NN), and what sequence() walks of each, for
    # godot/music.gd's reader to be held to (the self-test, _music).
    a = _arc(path)
    walks = {}
    for i in range(a.count):
        seq = a.raw(i)
        if seq[:4] != b"pQES":
            continue
        n = i - SEQ_FIRST
        w = sequence(seq)
        with open(os.path.join(d, f"seq{n:02d}.seq"), "wb") as fh:
            fh.write(seq[:w["end"]] if w["end"] else seq)
        walks[n] = {"resolution": w["resolution"], "tempo": w["tempo"], "rhythm": list(w["rhythm"]),
                    "notes": w["notes"], "channels": sorted(w["channels"]), "ticks": w["ticks"],
                    "end": w["end"]}
    with open(os.path.join(d, "seqs.json"), "w") as fh:
        json.dump(walks, fh, separators=(",", ":"))
    return len(index)


if __name__ == "__main__":
    a = sys.argv[1:]
    if a and a[0] == "--check":
        sys.exit(0 if check() else 1)
    if a and a[0] == "--godot":
        d = a[1] if len(a) > 1 else os.path.join(ROOT, "out", "godot")
        print(f"{godot(d)} pairs -> {d}/sound")
        sys.exit(0)
    if a and a[0] == "--wav":
        d = a[1] if len(a) > 1 else os.path.join(ROOT, "out", "sound")
        print(f"{wav(d)} samples -> {d}")
        sys.exit(0)
    print(__doc__)
    show()
