#!/usr/bin/env python3
"""The sound banks a creature or a level model brings: which are kept in the
chip and which are let go, as render_walk asks for them every frame.

    python3 tools/banks.py --check     the model against the game's own
                                       sound_banks_keep, every snapshot
    python3 tools/banks.py --export D  bankcheck.json for the self-test

`render_walk` marks, for every creature it draws, the kind's two sound bytes
`+7` and `+8` (`0xff` none) in a table of 0x60 bytes in the scratchpad
(`0x1f800270`), and after the creature loop hands it to
**`sound_banks_keep`** (`0x800408d0`, `(2, 0x91, 0x33, 0x60)`): for each of
the 0x60 slots from 0x33, `sound_banks[slot]` (`0x801b0a2c` + 8 slot: +0 the
chunk of the chip it is in, +4 the vab id) --

```
marked, no chunk          vab_load(2, 0x91 + i, slot): VAB.T's pair into it
marked, its chunk's +4 2  1: wanted again
not marked, +4 1          2: not wanted -- the chunk may be taken
```

**`vab_load`**'s arm for the slots 0x33 to 0x92 asks **`sound_pool_take`**
(`0x80015b9c`, `(0x33, 0x60, 2, 4)`) for one of the four chunks 2 to 5 of
the table at `0x801b248c` (+0 the buffer the bank is read into, +4 its
state): the first free one (+4 0), else the first not wanted (2) -- whose
slot among the 0x60 is closed (`0x80072808`) and emptied (+4 -1, +0 0) and
the chunk made free -- else none, and nothing is loaded. Chunk k of the
pool is the chip from `0x52000 + 0x9c00 k`. The slots 0x93 to 0xb2, the
level models' banks, take chunks 6 and 7 the same way, from
`0x4a800 + 0x3c00 k`. A chunk taken: the slot's vab id 0xfe, its +0 the
chunk, the chunk's +4 3 (on its way), the one request (`[0x801c1724]`)
waited for (`request_wait`, `0x80019b1c`) and filled -- +0x10 0, +8 the
chunk, +4 the slot, +0xc the chip's address -- and the archive read queued
(`0x80019df0`, entry pair << 1 into the chunk's buffer, `vab_load_step` to
follow); `res_upload_spu` makes the chunk's +4 1 as the last piece goes.

**How it is held to the game** (`check`): the game's own sound_banks_keep
run by `tools/mipsrun.py` over every snapshot, the 0x60 marks and the
slots' and chunks' states at random -- free, wanted, not, on its way, a slot
pointing at a chunk of another pool -- the request's wait and the archive
read stood in for: the closes and the reads asked, in order, and all of RAM
but the stack.
"""
import json
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

SOUND_BANKS = 0x801B0A2C          # 8 a slot: +0 the chunk, +4 the vab id
CHUNKS = 0x801B248C               # 8 a chunk: +0 the buffer, +4 the state
NCHUNKS = 11                      # 0, 1 the spells' regions .. 8, 9, 10 slots 2, 1, 0
REQUEST = 0x801C1724              # the word: the one request
MARKS = 0x1F800270                # render_walk's, [0x1f800120] when the creatures' are asked
KEEP = 0x800408D0                 # sound_banks_keep
REQUEST_WAIT = 0x80019B1C
ARCHIVE_READ = 0x80019DF0
VAB_CLOSE = 0x80072808
VAB_LOAD_STEP = 0x80015908

FREE, WANTED, UNWANTED, COMING = 0, 1, 2, 3
CREATURES = (0x33, 0x60, 2, 4, 0x52000, 0x9C00)   # first slot, slots, first chunk, chunks, chip, step
MODELS = (0x93, 0x20, 6, 2, 0x4A800, 0x3C00)
CREATURE_PAIR, MODEL_PAIR = 0x91, 0xF1


class State:
    """The slots' vab ids and chunks and the chunks' states, as the game's
    two tables hold them: chunk_of[slot] a chunk index, None for +0 0."""

    def __init__(self):
        self.vab = {}
        self.chunk_of = {}
        self.status = [FREE] * NCHUNKS
        self.calls = []

    def copy(self):
        s = State()
        s.vab, s.chunk_of, s.status = dict(self.vab), dict(self.chunk_of), list(self.status)
        return s


def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def pool_take(st, first, n, c0, nc):
    """sound_pool_take (0x80015b9c): the pool's first free chunk, else its
    first not wanted -- the slot among first..first+n-1 that holds it, unless
    its vab id is -1, closed and emptied -- with its index in the pool; None
    when every chunk is wanted or on its way."""
    for i in range(nc):
        if st.status[c0 + i] == FREE:
            return c0 + i, i
    for i in range(nc):
        c = c0 + i
        if st.status[c] != UNWANTED:
            continue
        for s in range(first, first + n):
            if st.vab.get(s, -1) != -1 and st.chunk_of.get(s) == c:
                st.calls.append(("close", st.vab[s] & 0xFFFF))
                st.vab[s] = -1
                st.chunk_of[s] = None
                break
        st.status[c] = FREE
        return c, i
    return None, 0


def vab_load(st, pair, slot):
    """vab_load's arm for a slot from 0x33 (0x80015e18): a chunk of the
    slot's pool, the slot on its way in it, and the read asked -- (slot,
    pair, the chip's address), or nothing without a chunk."""
    first, n, c0, nc, chip, step = CREATURES if slot < 0x93 else MODELS
    if slot >= 0xB3:
        return None
    c, k = pool_take(st, first, n, c0, nc)
    if c is None:
        return None
    st.vab[slot] = 0xFE
    st.chunk_of[slot] = c
    st.status[c] = COMING
    st.calls.append(("read", pair, slot, chip + step * k, c))
    return chip + step * k


def keep(st, marks, first_pair=CREATURE_PAIR, first=0x33, count=0x60):
    """sound_banks_keep (0x800408d0): for each slot from `first`, by its
    mark, the bank loaded, wanted again or let go."""
    for i in range(count):
        slot = first + i
        c = st.chunk_of.get(slot)
        if marks[i]:
            if c is None:
                vab_load(st, first_pair + i, slot)
            elif st.status[c] == UNWANTED:
                st.status[c] = WANTED
        elif c is not None and st.status[c] == WANTED:
            st.status[c] = UNWANTED


# --- the game's own --------------------------------------------------------

def _lay(ram, st, marks):
    for slot in range(0xB3):
        o = (SOUND_BANKS & 0x1FFFFF) + 8 * slot
        c = st.chunk_of.get(slot)
        struct.pack_into("<I", ram, o, 0 if c is None else CHUNKS + 8 * c)
        struct.pack_into("<h", ram, o + 4, s16(st.vab.get(slot, -1)))
    for c in range(NCHUNKS):
        struct.pack_into("<h", ram, (CHUNKS & 0x1FFFFF) + 8 * c + 4, st.status[c])


def _random_state(rng):
    st = State()
    st.status = [rng.choice((FREE, WANTED, UNWANTED, COMING, FREE, UNWANTED))
                 for _ in range(NCHUNKS)]
    for slot in range(0x33, 0xB3):
        st.vab[slot] = -1
    owners = list(range(0x33, 0xB3))
    rng.shuffle(owners)
    for c in range(NCHUNKS):
        if st.status[c] != FREE or rng.random() < 0.2:
            slot = owners.pop()
            st.chunk_of[slot] = c
            st.vab[slot] = rng.choice((rng.randrange(16), 0xFE, -1, rng.randrange(16)))
    for _ in range(rng.choice((0, 0, 1, 3))):            # a slot pointing at a chunk not its own
        slot = owners.pop()
        st.chunk_of[slot] = rng.randrange(NCHUNKS)
        st.vab[slot] = rng.randrange(16)
    return st


def run_game(ram0, st, marks, rng):
    import mipsrun
    ram = bytearray(ram0)
    _lay(ram, st, marks)
    cpu = mipsrun.CPU(ram)
    cpu.scratch[0x120:0x124] = struct.pack("<I", MARKS)
    cpu.scratch[0x270:0x270 + 0x60] = bytes(marks)
    calls = []

    def close(c):
        calls.append(("close", c.r[4] & 0xFFFF))
        return 0

    def read(c):
        calls.append(("read", c.r[4], c.r[5], c.r[6], c.r[7]))
        return 0
    cpu.hooks[VAB_CLOSE] = close
    cpu.hooks[ARCHIVE_READ] = read
    cpu.hooks[REQUEST_WAIT] = lambda c: 0
    before = bytes(cpu.ram)
    cpu.call(KEEP, 2, CREATURE_PAIR, 0x33, 0x60)
    return before, cpu, calls


def check(out=sys.stdout, per=60, seed=0x91):
    import memcard
    import mipsrun
    rng = random.Random(seed)
    ok = n = 0
    first = None
    tally = {"read": 0, "close": 0, "none": 0}
    lo, hi = (mipsrun.STACK - 0x1000) & 0x1FFFFF, mipsrun.STACK & 0x1FFFFF
    for path in memcard._snapshots():
        ram0 = open(path, "rb").read()
        req = struct.unpack_from("<I", ram0, REQUEST & 0x1FFFFF)[0]
        for _ in range(per):
            st = _random_state(rng)
            marks = [1 if rng.random() < rng.choice((0.02, 0.05, 0.2)) else 0
                     for _ in range(0x60)]
            before, cpu, g_calls = run_game(ram0, st, marks, rng)
            m = st.copy()
            keep(m, marks)
            want = bytearray(before)
            _lay(want, m, marks)
            m_calls = []
            for c in m.calls:
                if c[0] == "close":
                    m_calls.append(c)
                else:
                    _tag, pair, slot, chip, chunk = c
                    m_calls.append(("read", 2, pair << 1,
                                    struct.unpack_from("<I", want, (CHUNKS & 0x1FFFFF) + 8 * chunk)[0],
                                    VAB_LOAD_STEP))
                    r = req & 0x1FFFFF
                    want[r + 0x10] = 0
                    struct.pack_into("<I", want, r + 8, CHUNKS + 8 * chunk)
                    struct.pack_into("<H", want, r + 4, slot)
                    struct.pack_into("<I", want, r + 0xC, chip)
            bad = [i for i in range(len(want)) if want[i] != cpu.ram[i] and not lo <= i < hi] \
                if want != cpu.ram else []
            same = not bad and g_calls == m_calls
            n += 1
            ok += same
            tally["read"] += sum(1 for c in m_calls if c[0] == "read")
            tally["close"] += sum(1 for c in m_calls if c[0] == "close")
            tally["none"] += sum(1 for i, k in enumerate(marks)
                                 if k and m.chunk_of.get(0x33 + i) is None)
            if not same and first is None:
                first = (f"{os.path.basename(path)}: {len(bad)} bytes "
                         f"{[hex(0x80000000 + i) for i in bad[:4]]}; game {g_calls[:3]}, "
                         f"model {m_calls[:3]}")
    print(f"  sound_banks_keep, against the game's own over every snapshot: {ok} of {n} "
          f"runs -- the closes and the reads asked, in order, and all of RAM but the "
          f"stack; {tally['read']} banks read, {tally['close']} closed to make room, "
          f"{tally['none']} marked and left without a chunk", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


def export(out_dir, n=120, seed=0x92):
    """bankcheck.json for godot/selftest.gd: states and marks, and the
    state keep leaves with the reads and closes it asks."""
    rng = random.Random(seed)
    runs = []
    for _ in range(n):
        st = _random_state(rng)
        marks = [1 if rng.random() < rng.choice((0.02, 0.05, 0.2)) else 0 for _ in range(0x60)]
        m = st.copy()
        keep(m, marks)

        def flat(s):
            return {"vab": {str(k): v for k, v in sorted(s.vab.items())},
                    "chunk_of": {str(k): v for k, v in sorted(s.chunk_of.items()) if v is not None},
                    "status": s.status}
        runs.append({"before": flat(st), "marks": marks, "after": flat(m),
                     "calls": [list(c) for c in m.calls]})
    path = os.path.join(out_dir, "bankcheck.json")
    with open(path, "w") as f:
        json.dump({"_note": "tools/banks.py keep, which the game's own sound_banks_keep holds",
                   "runs": runs}, f, separators=(",", ":"))
    return path


def main():
    a = sys.argv[1:]
    if a and a[0] == "--check":
        sys.exit(0 if check() else 1)
    if a and a[0] == "--export":
        print(export(a[1] if len(a) > 1 else os.path.join(os.path.dirname(
            os.path.abspath(__file__)), "..", "out", "godot")))
        return
    print(__doc__.strip().splitlines()[0])


if __name__ == "__main__":
    main()
