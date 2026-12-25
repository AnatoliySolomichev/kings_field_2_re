#!/usr/bin/env python3
"""mipsrun's machine, faster: the code it runs made into Python functions as
it runs, in memory and nowhere else.

    python3 tools/mipsfast.py          random stretches run both ways

mipsrun.CPU.exec takes an instruction apart every time it is met. This takes
a stretch apart once -- from an address to the first jump, through branches
not taken -- writes the Python that does the same to the same registers and
memory, compiles it, and calls it whenever the machine comes to that address
again. CPU.call goes through run() here; CPU.step stays the one-instruction
machine it was, for the callers that walk by it, and is what runs whatever
this does not make: an instruction that may stop the machine, a GTE command,
an address outside RAM.

What the caller may rely on is what step() promises:

* a hook or a watch is met at its address, whenever it was set -- a stretch
  ends short of one, and the set of them is looked at again after each call
  out, which alone can change it;
* the code is the code in RAM now: a stretch's own bytes are compared with
  RAM's each time it is entered, so an overlay, a level or a snapshot put in
  place of another is another stretch;
* a machine whose rd, wr, step or exec is not CPU's own (a trace of what a
  routine reads, a chip behind the hardware registers) runs by step() alone;
* `steps` counts the same instructions. The limit is looked at between
  stretches, so it may be passed by a few before Stop says so.

Nothing here is kept: no file holds what it makes.
"""
import os
import sys

M32 = 0xFFFFFFFF
SIGN = 0x80000000
MOST = 48                      # instructions in a stretch
WARM = 2                       # entered so often by step() before it is made
ROUNDS = 4096                  # times round a loop of one stretch before the limit is looked at
BIOS = frozenset(b | s for b in (0, 0x80000000, 0xA0000000) for s in (0xA0, 0xB0, 0xC0))

_made = {}                     # (address, code) -> function
_ways = {}                     # the stops -> address -> where its stretch is, compared with RAM at each entry; any machine's
SLOW = bool(os.environ.get("KF_SLOW_CPU"))


def _s(x):
    return f"(({x}^{SIGN})-{SIGN})"


class _Writer:
    """The Python of one stretch: registers as locals, loaded once and put
    back at each way out."""

    def __init__(self):
        self.lines = []
        self.first = {}            # register -> read before it is written
        self.dirty = set()

    def get(self, i):
        if i == 0:
            return "0"
        self.first.setdefault(i, True)
        return f"r{i}"

    def set(self, i, expr):
        if i == 0:
            return
        self.first.setdefault(i, False)
        self.dirty.add(i)
        self.lines.append(f"r{i}={expr}")

    def hilo(self, name, expr=None):
        if expr is None:
            self.first.setdefault(name, True)
            return name
        self.first.setdefault(name, False)
        self.dirty.add(name)
        self.lines.append(f"{name}={expr}")
        return name


def _plain(w):
    """Whether _emit makes this word: neither a jump nor one that may stop."""
    op, fn = w >> 26, w & 63
    if op == 0:
        return fn in _SPECIAL
    if op == 18:
        return not w & (1 << 25) and (w >> 21) & 31 in (0, 2, 4, 6)
    return 8 <= op <= 16 or op in _MEMORY


_SPECIAL = {0x00, 0x02, 0x03, 0x04, 0x06, 0x07, 0x10, 0x11, 0x12, 0x13, 0x18, 0x19, 0x1A, 0x1B,
            0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x2A, 0x2B}
_MEMORY = {0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x28, 0x29, 0x2A, 0x2B, 0x2E, 0x32, 0x3A}


def _jumps(w):
    op, fn = w >> 26, w & 63
    return op == 0 and fn in (8, 9) or 1 <= op <= 7


def _emit(o, w):
    """One plain instruction's lines, as mipsrun.CPU.exec does it."""
    op, rs, rt, rd = w >> 26, (w >> 21) & 31, (w >> 16) & 31, (w >> 11) & 31
    sa, fn, imm = (w >> 6) & 31, w & 63, w & 0xFFFF
    simm = imm - 0x10000 if imm & 0x8000 else imm
    if op == 0:
        if fn == 0 and rd == 0:
            return
        if fn in (0x10, 0x12):
            o.set(rd, o.hilo("hi" if fn == 0x10 else "lo"))
            return
        if fn in (0x11, 0x13):
            o.hilo("hi" if fn == 0x11 else "lo", o.get(rs))
            return
        a, b = o.get(rs), o.get(rt)
        if fn in (0x18, 0x19):
            o.lines.append(f"p={_s(a)}*{_s(b)}" if fn == 0x18 else f"p={a}*{b}")
            o.hilo("lo", f"p&{M32}")
            o.hilo("hi", f"(p>>32)&{M32}")
            return
        if fn in (0x1A, 0x1B):
            o.lines.append(f"p,q={'_div' if fn == 0x1A else '_divu'}({a},{b})")
            o.hilo("lo", "p")
            o.hilo("hi", "q")
            return
        o.set(rd, {
            0x00: lambda: f"({b}<<{sa})&{M32}" if sa else b,
            0x02: lambda: f"{b}>>{sa}",
            0x03: lambda: f"({_s(b)}>>{sa})&{M32}",
            0x04: lambda: f"({b}<<({a}&31))&{M32}",
            0x06: lambda: f"{b}>>({a}&31)",
            0x07: lambda: f"({_s(b)}>>({a}&31))&{M32}",
            0x20: lambda: a if rt == 0 else b if rs == 0 else f"({a}+{b})&{M32}",
            0x22: lambda: f"({a}-{b})&{M32}",
            0x24: lambda: f"{a}&{b}",
            0x25: lambda: a if rt == 0 else b if rs == 0 else f"{a}|{b}",
            0x26: lambda: f"{a}^{b}",
            0x27: lambda: f"({a}|{b})^{M32}",
            0x2A: lambda: f"1 if {a}^{SIGN}<{b}^{SIGN} else 0",
            0x2B: lambda: f"1 if {a}<{b} else 0",
        }[{0x21: 0x20, 0x23: 0x22}.get(fn, fn)]())
        return
    if op == 16:                                       # COP0: interrupts aside
        return
    if op == 18:
        if rs == 0:
            o.set(rt, f"cpu.gte_read({rd})&{M32}") if rt else o.lines.append(f"cpu.gte_read({rd})")
        elif rs == 2:
            v = f"cpu.gc[{rd}]"
            o.set(rt, f"((({v}&65535)^32768)-32768)&{M32}" if rd in (4, 12, 20, 26, 27, 29, 30)
                  else f"{v}&{M32}")
        elif rs == 4:
            o.lines.append(f"cpu.gte_write({rd},{o.get(rt)})")
        else:
            o.lines.append(f"cpu.gc[{rd}]={o.get(rt)}")
        return
    if op < 16:
        if op == 15:
            o.set(rt, str(imm << 16))
            return
        a = o.get(rs)
        o.set(rt, {
            8: lambda: str(simm & M32) if rs == 0 else a if simm == 0 else f"({a}+{simm})&{M32}",
            10: lambda: f"1 if {_s(a)}<{simm} else 0",
            11: lambda: f"1 if {a}<{simm & M32} else 0",
            12: lambda: f"{a}&{imm}",
            13: lambda: str(imm) if rs == 0 else f"{a}|{imm}",
            14: lambda: f"{a}^{imm}",
        }[8 if op == 9 else op]())
        return
    base = o.get(rs)
    o.lines.append(f"a=({base}+{simm})&536870911" if simm else f"a={base}&536870911")
    if op == 0x23:
        o.set(rt, "W[(a&2097151)>>2] if a<8388608 and not a&3 else rd(a,4)")
    elif op == 0x24:
        o.set(rt, "ram[a&2097151] if a<8388608 else rd(a,1)")
    elif op == 0x20:
        o.lines.append("v=ram[a&2097151] if a<8388608 else rd(a,1)")
        o.set(rt, f"((v^128)-128)&{M32}")
    elif op == 0x25:
        o.set(rt, "H[(a&2097151)>>1] if a<8388608 and not a&1 else rd(a,2)")
    elif op == 0x21:
        o.lines.append("v=H[(a&2097151)>>1] if a<8388608 and not a&1 else rd(a,2)")
        o.set(rt, f"((v^32768)-32768)&{M32}")
    elif op == 0x22:
        o.lines.append("k=a&3")
        o.set(rt, f"({o.get(rt)}&(16777215>>(8*k)))|((rd(a&~3,k+1)<<(24-8*k))&{M32})")
    elif op == 0x26:
        o.lines.append("k=a&3")
        o.set(rt, f"({o.get(rt)}&({M32}^({M32}>>(8*k))))|rd(a,4-k)")
    elif op == 0x2B:
        v = o.get(rt)
        o.lines += ["if a<8388608 and not a&3:", f" W[(a&2097151)>>2]={v}", "else:", f" wr(a,4,{v})"]
    elif op == 0x29:
        v = o.get(rt)
        o.lines += ["if a<8388608 and not a&1:", f" H[(a&2097151)>>1]={v}&65535", "else:", f" wr(a,2,{v})"]
    elif op == 0x28:
        v = o.get(rt)
        o.lines += ["if a<8388608:", f" ram[a&2097151]={v}&255", "else:", f" wr(a,1,{v})"]
    elif op == 0x2A:
        o.lines += ["k=a&3", f"wr(a&~3,k+1,{o.get(rt)}>>(8*(3-k)))"]
    elif op == 0x2E:
        o.lines.append(f"wr(a,4-(a&3),{o.get(rt)})")
    elif op == 0x32:
        o.lines.append(f"cpu.gte_write({rt},rd(a,4))")
    elif op == 0x3A:
        o.lines.append(f"wr(a,4,cpu.gte_read({rt}))")


def _div(a, b):
    sa, sb = (a ^ SIGN) - SIGN, (b ^ SIGN) - SIGN
    if sb == 0:
        return (1 if sa < 0 else M32), a
    q = abs(sa) // abs(sb) * (1 if (sa < 0) == (sb < 0) else -1)
    return q & M32, (sa - q * sb) & M32


def _divu(a, b):
    return (M32, a) if b == 0 else (a // b, a % b)


def _take(ram, pc, stops):
    """The words of the stretch at pc: to its first jump, a branch and its
    slot passed through, short of any stop, of what _emit does not make and of
    MOST."""
    p = pc & 0x1FFFFFFF
    if pc & 3 or p >= 0x800000:
        return b""
    o = p & 0x1FFFFF
    n = 0
    while n < MOST and o + 4 * n + 8 <= 0x200000 and (n == 0 or pc + 4 * n not in stops):
        w = int.from_bytes(ram[o + 4 * n:o + 4 * n + 4], "little")
        if _plain(w):
            n += 1
        elif _jumps(w) and _plain(int.from_bytes(ram[o + 4 * n + 4:o + 4 * n + 8], "little")):
            n += 2
            if w >> 26 in (0, 2, 3):
                break
        else:
            break
    return bytes(ram[o:o + 4 * n])


def _make(pc, code):
    """The function of a stretch: f(cpu, r, ram, H, W, rd, wr), which runs it,
    adds to cpu.steps and answers the address to go on from."""
    words = [int.from_bytes(code[i:i + 4], "little") for i in range(0, len(code), 4)]
    n = len(words)
    o = _Writer()
    outs = []                                 # the places in o.lines that leave: (line, dirty by then, steps, to)
    i = 0
    ended = loops = False
    while i < n:
        w, at = words[i], pc + 4 * i
        if not _jumps(w):
            _emit(o, w)
            i += 1
            continue
        op, rs, rt = w >> 26, (w >> 21) & 31, (w >> 16) & 31
        simm = (w & 0xFFFF) - 0x10000 if w & 0x8000 else w & 0xFFFF
        cond, to = None, None
        if op == 0:
            o.lines.append(f"t={o.get(rs)}")
            to = "t"
            if w & 63 == 9:
                o.set((w >> 11) & 31, str((at + 8) & M32))
        elif op in (2, 3):
            to = (at + 4) & 0xF0000000 | (w & 0x3FFFFFF) << 2
            if op == 3:
                o.set(31, str((at + 8) & M32))
        else:
            a = o.get(rs)
            to = (at + 4 + (simm << 2)) & M32
            if op == 1:
                cond = f"{a}>={SIGN}" if rt in (0x00, 0x10) else f"{a}<{SIGN}"
            elif op in (4, 5):
                b = o.get(rt)
                cond = f"{a}{'==' if op == 4 else '!='}{b}"
                if rs == rt:
                    cond = "True" if op == 4 else "False"
            else:
                cond = f"({a}==0 or {a}>={SIGN})" if op == 6 else f"0<{a}<{SIGN}"
            o.lines.append(f"c{i}={cond}")
            if op == 1 and rt in (0x10, 0x11):
                o.set(31, str((at + 8) & M32))
        _emit(o, words[i + 1])
        i += 2
        if cond is not None:
            o.lines.append(f"if c{i - 2}:")
            if to == pc:
                loops = True
            outs.append((len(o.lines), set(o.dirty), i, to))
            o.lines.append(None)
        else:
            outs.append((len(o.lines), set(o.dirty), i, to))
            o.lines.append(None)
            ended = True
    if not ended:
        outs.append((len(o.lines), set(o.dirty), n, (pc + 4 * n) & M32))
        o.lines.append(None)

    def store(d):
        return ";".join(f"cpu.{x}={x}" if isinstance(x, str) else f"r[{x}]=r{x}" for x in sorted(d, key=str))
    # round a loop everything written is held in locals, so a way out puts back all of it
    if loops:
        for x in o.dirty:
            o.first[x] = True
    body = []
    leave = {ln: (d, k, to) for ln, d, k, to in outs}
    for ln, text in enumerate(o.lines):
        if text is not None:
            body.append(text)
            continue
        d, k, to = leave[ln]
        d = o.dirty if loops else d
        pad = " " if o.lines[ln - 1] is not None and ln and o.lines[ln - 1].startswith("if c") else ""
        if loops and to == pc:
            body += [f"{pad}n+={k}", f"{pad}if n<{ROUNDS}*{n}: continue",
                     f"{pad}{store(d) or 'pass'}", f"{pad}cpu.steps+=n", f"{pad}return {pc}"]
        else:
            body += [f"{pad}{store(d) or 'pass'}", f"{pad}cpu.steps+={f'n+{k}' if loops else k}", f"{pad}return {to}"]
    head = [f"{x}=cpu.{x}" if isinstance(x, str) else f"r{x}=r[{x}]" for x, before in o.first.items() if before]
    if loops:
        head.append("n=0")
        body = ["while True:"] + [" " + x for x in body]
    text = "def f(cpu,r,ram,H,W,rd,wr):\n" + "\n".join(" " + x for x in head + body)
    names = {"_div": _div, "_divu": _divu}
    exec(compile(text, f"<{pc:#x}>", "exec"), names)
    return names["f"]


def able(cpu, own):
    """Whether the machine is `own`'s (mipsrun.CPU) through and through."""
    d, t = cpu.__dict__, type(cpu)
    return not SLOW and not ("rd" in d or "wr" in d or "step" in d or "exec" in d or "_hooked" in d) and (
        t is own or t.rd is own.rd and t.wr is own.wr and t.step is own.step and t.exec is own.exec
        and t._where is own._where and t._hooked is own._hooked and t.cop2 is own.cop2) and len(cpu.ram) == 0x200000


def run(cpu, ends, limit, own, stop, say):
    """Until cpu.pc is one of `ends` (a frozenset), as `while cpu.pc not in
    ends: cpu.step()`; past `limit` steps stop(say)."""
    n0 = cpu.steps
    seen = None
    while cpu.pc not in ends:                 # once round for every call out: what it may have changed is read again
        if not able(cpu, own):
            while cpu.pc not in ends:
                if cpu.steps - n0 > limit:
                    raise stop(say)
                cpu.step()
            return
        hooks, watch, ram, r = cpu.hooks, cpu.watch, cpu.ram, cpu.r
        if seen is None or hooks.keys() | watch.keys() != seen:
            seen = hooks.keys() | watch.keys()
            stops = BIOS | seen | ends
            ways = _ways.setdefault(frozenset(stops), {})
        if min(r) < 0 or max(r) > M32:
            r[:] = [v & M32 for v in r]
        r[0] = 0
        cpu.hi &= M32
        cpu.lo &= M32
        view = memoryview(ram)
        H, W, rd, wr = view.cast("H"), view.cast("I"), cpu.rd, cpu.wr
        pc = cpu.pc
        try:
            while pc not in stops:
                if cpu.steps - n0 > limit:
                    raise stop(say)
                way = ways.get(pc)
                if way is None:
                    way = ways[pc] = [0, 0, None, b"", 0]   # its place, its end, the function, its code, times met
                o, e, f, code, met = way
                if f is None or ram[o:e] != code:
                    f = None
                    if met >= WARM:
                        code = _take(ram, pc, stops)
                        if code:
                            f = _made.get((pc, code))
                            if f is None:
                                f = _made[pc, code] = _make(pc, code)
                            o = pc & 0x1FFFFF
                            way[:4] = [o, o + len(code), f, code]
                    if f is None:
                        way[4] = met + 1
                        cpu.pc = pc
                        cpu.step()
                        pc = cpu.pc
                        continue
                pc = f(cpu, r, ram, H, W, rd, wr)
        finally:
            H.release()
            W.release()
            view.release()
            cpu.pc = pc
        if pc not in ends:                                  # a hook, a watch, the BIOS
            if cpu.steps - n0 > limit:
                raise stop(say)
            cpu.step()


def check(rounds=3000, seed=1):
    """Random stretches, run by step() and by the function made of them, over
    random registers and memory: every register, hi and lo, the GTE's, all of
    RAM and the scratchpad, the steps and the address after."""
    import random
    import mipsrun
    global ROUNDS
    ROUNDS = 8
    rg = random.Random(seed)
    ops = ([(0, fn) for fn in sorted(_SPECIAL)] * 2 + [(op, None) for op in range(8, 17)] * 3
           + [(op, None) for op in sorted(_MEMORY)] * 3 + [(18, None)] * 2)
    at, base = 0x80020000, 0x80100000
    slow, fast = mipsrun.CPU(bytes(0x200000)), mipsrun.CPU(bytes(0x200000))
    bad = done = 0

    def plain():
        while True:
            op, fn = rg.choice(ops)
            rs, rt, rd = rg.choice((0, 1, 2, 3, 4, 5, 6)), rg.randrange(8), rg.randrange(8)
            if op == 0:
                w = rs << 21 | rt << 16 | rd << 11 | rg.randrange(32) << 6 | fn
            elif op == 18:
                w = op << 26 | rg.choice((0, 2, 4, 6)) << 21 | rt << 16 | rg.randrange(32) << 11
            elif op in _MEMORY:
                w = op << 26 | rg.choice((7, 7, 7, 6)) << 21 | rt % 7 << 16 | rg.choice((rg.randrange(256), rg.randrange(0x10000)))
            else:
                w = op << 26 | rs << 21 | rt % 7 << 16 | rg.randrange(0x10000)
            if _plain(w) and not (op == 0 and rd == 7):
                return w
    for _ in range(rounds):
        words = []
        size = rg.randrange(2, 20)
        while len(words) < size:
            if rg.random() < 0.2:
                op = rg.choice((1, 4, 5, 6, 7))
                back = -len(words) - 1 if rg.random() < 0.3 else rg.randrange(2, 9)
                words.append(op << 26 | rg.randrange(7) << 21 | (rg.choice((0, 1, 0x10, 0x11)) if op == 1 else rg.randrange(7)
                             if op < 6 else 0) << 16 | back & 0xFFFF)
            words.append(plain())
        words += [rg.choice((0x03E00008, 0x0C000000 | 0x30000 >> 2, 0x08000000 | 0x30000 >> 2, 0x00C0F809)), plain()]
        code = b"".join(w.to_bytes(4, "little") for w in words)
        regs = [0] + [rg.choice((rg.getrandbits(32), rg.randrange(40), M32 - rg.randrange(40))) for _ in range(31)]
        regs[7] = rg.choice((base + rg.randrange(0x1000) * rg.choice((1, 4)), 0x1F800000 + rg.randrange(0x80) * 4, 0x9F801000))
        regs[31] = 0x80040000
        hilo = rg.getrandbits(32), rg.getrandbits(32)
        gte = [rg.getrandbits(32) for _ in range(64)]
        page = rg.randbytes(0x400)
        fill = rg.randbytes(0x2000)
        ends = []
        for c in (slow, fast):
            c.ram[0x20000:0x20000 + len(code)] = code
            c.ram[0x100000:0x102000] = fill
            c.scratch[:] = page
            c.r[:], (c.hi, c.lo), c.gd[:], c.gc[:], c.steps, c.io_writes = regs, hilo, gte[:32], gte[32:], 0, 0
            c.pc = at
        got = _take(fast.ram, at, frozenset())
        view = memoryview(fast.ram)
        with view.cast("H") as H, view.cast("I") as W:
            fast.pc = _make(at, got)(fast, fast.r, fast.ram, H, W, fast.rd, fast.wr)
        view.release()
        while slow.steps < fast.steps:
            slow.step()
        ends = [(c.pc, c.r, c.hi, c.lo, c.gd, c.gc, c.steps, c.io_writes, c.scratch) for c in (slow, fast)]
        done += 1
        if ends[0] != ends[1] or slow.ram != fast.ram:
            bad += 1
            if bad <= 3:
                print("differs:", " ".join(f"{w:08x}" for w in words),
                      [(i, a, b) for i, (a, b) in enumerate(zip(ends[0], ends[1])) if a != b][:3])
            fast.ram[:] = slow.ram
    print(f"mipsfast: {done - bad} of {done} random stretches as mipsrun's own step leaves them, every register, "
          "the GTE's, the memory, the steps and the way out")
    return bad == 0


if __name__ == "__main__":
    sys.exit(0 if check() else 1)
