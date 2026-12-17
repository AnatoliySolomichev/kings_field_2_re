#!/usr/bin/env python3
"""The thing the menus' lists turn, as the game draws it.

    python3 tools/menumodel.py              the check: this reading against
                                            every snapshot that has a model up
    python3 tools/menumodel.py --godot DIR  menumodel.json, the cases and the
                                            texture pages, for godot/menumodel.gd

**What it draws.** `sub_80025be8` (FORMATS.md, "The thing the lists turn")
hands the GTE `RotMatrix` of the angles at `gp+0x188` with the place at
`gp+0x180` as its translation, a light matrix `L R` -- L = [[0x800, 0x800,
-0x800], [0, 0, -0x800], [0x1000, 0, -0x800]], turned by R with the
library's `MulMatrix0`, so the light stays put on the screen as the thing
turns -- and a colour matrix all `0xc00`; then `sub_8004290c` sets the
background colour to `0x3c0` each, H to 200 (OFX 160, OFY 120 from
`sub_80035394`, which game_main runs once), the fog's range to 0x4e20 and
0x5dc0, and puts object 0 of the posed model (slot 3, `0x801a92a8`) through:

* **every vertex by RTPS**, into a table of eight bytes a vertex at
  `0x801aac54`: SXY, SZ >> 2 as a halfword, and a depth cue,
  `((SZ >> 2) - (near >> 2)) << 14 / (far - near)`, 0 below 0 and, at
  0x1f10 and over, both halfwords 0x1f0f -- at z near 0x3e8 it is always
  0, so the fog does nothing to the thing;
* **then `model_prims(0, 0x64)`** (`0x80035ca4`), over the object's
  primitives: only the textured ones it knows -- FT3 (0x24), FT4 (0x2c),
  GT3 (0x34), GT4 (0x3c), the semi-transparent bit apart -- the rest (an
  untextured F3, F4 or G3, which ITEM.T has 2108 of) drawn not at all.
  Each is dropped unless NCLIP over its first three corners is positive;
  its colour is the GTE's NCDS of its first normal (flat) or NCDT of its
  three (and NCDS of a quad's fourth) on the word at `gp+0xcc`, 0x808080,
  IR0 the depth cue -- the mean of the corners' for a flat face, the first
  corner's for a gouraud one; it goes into the ordering table at the mean
  of the corners' SZ >> 2 (a third by the multiply, a quarter by the
  shift) plus 0x64, unless that mean is not above 0 or the sum is 0x2000
  or more.

**The check.** Five snapshots catch a list with the model up -- inv1, inv2,
inv3 (USE ITEM), equip2 and equip3 (the equipment's list) -- and each holds
the two buffers the GPU was last handed, the model's packets among the
menu's: the console's own GTE's answer, which no reading of this project's
made. The thing in slot 3 is told by its vertices (an ITEM.T entry's own,
byte for byte); the buffer `draw_buffer_index` names was drawn with the
angles in RAM, the other a frame before, the yaw less the turn -- in all
five, both ways round among them. `check` holds this reading to every packet of both:
the corners, the colours, the UVs, the CLUT and page, the command and the
depth, in drawing order. godot/menumodel.gd is held to the same packets by
the self-test (the cases `--godot` writes).
"""
import json
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
GP = 0x8009C214
MODEL_SLOT = 0x801A92A8          # model slot 3: the posed thing
DRAW_BUFFER = 0x801AEAE8         # draw_buffer_index: the buffer the RAM's angles drew
SNAPS = ("inv1", "inv2", "inv3", "equip2", "equip3")
LIGHT = [[0x800, 0x800, -0x800], [0, 0, -0x800], [0x1000, 0, -0x800]]
COLOUR = 0xC00
BACK = 0x3C0
H, OFX, OFY = 200, 160 << 16, 120 << 16
NEAR, FAR = 0x4E20, 0x5DC0
DEPTH = 0x64                     # model_prims' second argument: the bias into the table
RGBC = 0x808080                  # gp+0xcc, the colour every face is lit from
KINDS = {0x24: "ft3", 0x2C: "ft4", 0x34: "gt3", 0x3C: "gt4"}
ITEMS = 150


def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def sat(v, lo, hi):
    return lo if v < lo else hi if v > hi else v


# --- the model -----------------------------------------------------------

_models = {}


def model(n):
    """ITEM.T[n]'s object 0 as model_prims walks it: the vertices, the
    normals, and the primitives it draws -- mode (the semi bit kept), the
    corners, the normals, the UVs, CLUT and page -- in the object's order."""
    if n not in _models:
        import tmd
        _flags, objs = tmd.load("ITEM", n)
        o = objs[0]
        prims = []
        for p in o.prims:
            if p.mode & 0xFD not in KINDS:
                continue
            prims.append({"mode": p.mode, "v": list(p.verts), "n": list(p.norms),
                          "uv": [list(t) for t in p.uvs], "tpage": p.tpage,
                          "clut": p.clut})
        _models[n] = {"verts": [list(v) for v in o.verts],
                      "normals": [list(v) for v in o.normals], "prims": prims}
    return _models[n]


def ram_model(ram):
    """Which ITEM.T entry is posed in slot 3 of `ram`: the one whose object 0
    has the same vertices, byte for byte. None when none has."""
    base = struct.unpack_from("<I", ram, MODEL_SLOT & 0x1FFFFF)[0]
    if not base & 0x80000000:
        return None
    o = (base & 0x1FFFFF) + 12
    vt, nv = struct.unpack_from("<2I", ram, o)
    if nv > 4096:
        return None
    got = [list(struct.unpack_from("<3h", ram, (vt & 0x1FFFFF) + 8 * i
                                    if vt & 0x80000000 else o - 12 + 12 + vt + 8 * i))
           for i in range(nv)]
    for n in range(ITEMS):
        try:
            if model(n)["verts"] == got:
                return n
        except Exception:
            continue
    return None


# --- the arithmetic ------------------------------------------------------

_T = None


def trig():
    import compass
    return compass.trig()


def rot_matrix(ax, ay, az):
    import compass
    return compass.rot_matrix(ax, ay, az)


def mul_matrix0(a, b):
    """MulMatrix0 (0x80077c9c): a b by MVMVA, each sum >> 12 kept to 16 bits."""
    return [[sat((a[i][0] * b[0][j] + a[i][1] * b[1][j] + a[i][2] * b[2][j]) >> 12,
                 -0x8000, 0x7FFF) for j in range(3)] for i in range(3)]


def _unr():
    return [max(0, (0x40000 // (i + 0x100) + 1) // 2 - 0x101) for i in range(0x101)]


UNR = _unr()


def divide(h, sz):
    """The GTE's H / SZ3, by its own table and Newton's step, 17 bits."""
    if h >= sz * 2:
        return 0x1FFFF
    z = 0
    while z < 16 and not (sz << z) & 0x8000:
        z += 1
    n = h << z
    d = sz << z
    u = UNR[(d - 0x7FC0) >> 7] + 0x101
    d = (0x2000080 - d * u) >> 8
    d = (0x80 + d * u) >> 8
    return min(0x1FFFF, (n * d + 0x8000) >> 16)


def rtps(r, t, v):
    """RTPS, sf 1: (sx, sy, sz) of one vertex."""
    mac = [((t[i] << 12) + r[i][0] * v[0] + r[i][1] * v[1] + r[i][2] * v[2]) >> 12
           for i in range(3)]
    ir1, ir2 = sat(mac[0], -0x8000, 0x7FFF), sat(mac[1], -0x8000, 0x7FFF)
    sz = sat(mac[2], 0, 0xFFFF)
    q = divide(H, sz)
    sx = sat((q * ir1 + OFX) >> 16, -0x400, 0x3FF)
    sy = sat((q * ir2 + OFY) >> 16, -0x400, 0x3FF)
    return sx, sy, sz


def nc(llm, n, rgbc, ir0, fc=(0, 0, 0)):
    """NCDS for one normal: the light matrix, the colour matrix all 0xc00
    over the background 0x3c0, the colour, cued towards the far colour by
    IR0 -- (r, g, b), each 0..255."""
    ir = [sat((llm[i][0] * n[0] + llm[i][1] * n[1] + llm[i][2] * n[2]) >> 12, 0, 0x7FFF)
          for i in range(3)]
    ir = [sat(((BACK << 12) + COLOUR * (ir[0] + ir[1] + ir[2])) >> 12, 0, 0x7FFF)
          for _ in range(3)]
    col = [(rgbc >> (8 * i)) & 0xFF for i in range(3)]
    out = []
    for i in range(3):
        mac = (col[i] * ir[i]) << 4
        t = sat(((fc[i] << 12) - mac) >> 12, -0x8000, 0x7FFF)
        mac = (t * ir0 + mac) >> 12
        out.append(sat(mac >> 4, 0, 0xFF))
    return out


def draw(m, angles, place, rgbc=RGBC):
    """sub_8004290c and model_prims over model `m`: the packets as the GPU
    gets them, [(depth, {"cmd", "pts", "rgb", "uv", "clut", "tpage"})], in
    drawing order -- the deepest first, and within a depth the last filed."""
    r = rot_matrix(*angles)
    t = [s16(place[0]), s16(place[1]), s16(place[2])]
    llm = mul_matrix0(LIGHT, r)
    table = []
    for v in m["verts"]:
        sx, sy, sz = rtps(r, t, v)
        z = s16(sz >> 2)
        if NEAR == FAR:
            cue = 0
        else:
            q = ((z - (NEAR >> 2)) << 14)
            cue = int(q / (FAR - NEAR))            # div: toward zero
            cue = s16(cue)
        if cue >= 0x1F10:
            cue = z = 0x1F0F
        if cue < 0:
            cue = 0
        table.append((sx, sy, z, cue))
    ot = {}
    for p in m["prims"]:
        kind = p["mode"] & 0xFD
        vs = p["v"]
        a, b, c = table[vs[0]], table[vs[1]], table[vs[2]]
        if a[0] * b[1] + b[0] * c[1] + c[0] * a[1] - a[0] * c[1] - b[0] * a[1] - c[0] * b[1] <= 0:
            continue
        ns = [m["normals"][k] for k in p["n"]]
        corners = [table[k] for k in vs]
        if kind in (0x24, 0x2C):
            cue = sum(x[3] for x in corners)
            cue = int(cue / 3) if kind == 0x24 else cue >> 2
            rgb = [nc(llm, ns[0], rgbc, cue)] * len(vs)
        else:
            cue = corners[0][3]
            rgb = [nc(llm, ns[i], rgbc, cue) for i in range(len(vs))]
        zs = sum(x[2] for x in corners)
        mean = int(zs / 3) if len(vs) == 3 else zs >> 2
        if mean <= 0 or mean + DEPTH >= 0x2000:
            continue
        pk = {"cmd": p["mode"], "pts": [[x[0], x[1]] for x in corners],
              "rgb": [x[0] | x[1] << 8 | x[2] << 16 for x in rgb],
              "uv": p["uv"], "clut": p["clut"], "tpage": p["tpage"]}
        ot.setdefault(mean + DEPTH, []).insert(0, pk)
    return [(d, pk) for d in sorted(ot, reverse=True) for pk in ot[d]]


# --- the snapshots -------------------------------------------------------

def packets(ram, buf):
    """The model's packets in buffer `buf` as the GPU draws them -- the
    textured triangles and quads at depth 0x64 and over, where the menus
    file nothing of their own -- in draw()'s form."""
    import gpuframe
    out = []
    for depth, _a, words in gpuframe.walk(ram, gpuframe.OT_BASE + gpuframe.OT_SPAN * buf):
        cmd = words[0] >> 24
        if cmd & 0xFD not in KINDS or depth < DEPTH:
            continue
        n = 4 if cmd & 8 else 3
        shaded = bool(cmd & 0x10)
        pts, rgb, uv = [], [], []
        clut = tpage = 0
        i = 0
        for k in range(n):
            if k == 0 or shaded:
                c = words[i] & 0xFFFFFF
                i += 1
            rgb.append(c)
            x, y = struct.unpack("<hh", struct.pack("<I", words[i]))
            u = words[i + 1]
            i += 2
            pts.append([x, y])
            uv.append([u & 0xFF, (u >> 8) & 0xFF])
            if k == 0:
                clut = u >> 16
            if k == 1:
                tpage = u >> 16
        out.append((depth, {"cmd": cmd, "pts": pts, "rgb": rgb, "uv": uv,
                            "clut": clut, "tpage": tpage}))
    return out


def snapshot_cases():
    """[{snap, buf, id, angles, place, rgbc, packets}] -- both buffers of
    every snapshot with a model posed, the angles each was drawn at: the
    RAM's for the buffer draw_buffer_index names, the yaw less the turn for
    the other."""
    out = []
    for s in SNAPS:
        path = os.path.join(ROOT, "out", "snap", s + ".ram")
        if not os.path.exists(path):
            continue
        ram = open(path, "rb").read()
        g = lambda off, n=2: struct.unpack_from("<h" if n == 2 else "<i", ram,
                                                (GP + off) & 0x1FFFFF)[0]
        if g(0x24, 4) != 1:
            continue
        n = ram_model(ram)
        if n is None:
            continue
        place = [g(0x180), g(0x182), g(0x184)]
        angles = [g(0x188) & 0xFFF, g(0x18A) & 0xFFF, g(0x18C) & 0xFFF]
        spin = g(0x190, 4)
        rgbc = struct.unpack_from("<I", ram, (GP + 0xCC) & 0x1FFFFF)[0] & 0xFFFFFF
        last = ram[DRAW_BUFFER & 0x1FFFFF]
        for buf in (0, 1):
            a = list(angles) if buf == last else \
                [angles[0], (angles[1] - spin) & 0xFFF, angles[2]]
            out.append({"snap": s, "buf": buf, "id": n, "place": place,
                        "angles": a, "rgbc": rgbc, "packets": packets(ram, buf)})
    return out


def _same(a, b):
    return json.loads(json.dumps(a)) == json.loads(json.dumps(b))


def check(out=sys.stdout):
    cases = snapshot_cases()
    ok = 0
    n = 0
    first = None
    for c in cases:
        n += 1
        d = draw(model(c["id"]), c["angles"], c["place"], c["rgbc"])
        if _same(d, c["packets"]):
            ok += 1
        elif first is None:
            k = next((i for i in range(min(len(d), len(c["packets"])))
                      if not _same(d[i], c["packets"][i])), min(len(d), len(c["packets"])))
            first = (f"{c['snap']} buffer {c['buf']} (ITEM.T[{c['id']}]): {len(d)} packets "
                     f"against {len(c['packets'])}; first apart at {k}: "
                     f"{d[k] if k < len(d) else None} / "
                     f"{c['packets'][k] if k < len(c['packets']) else None}")
    print(f"  the turning model, sub_8004290c and model_prims as read here, against the "
          f"buffers the console drew: {ok} of {n} buffers packet for packet "
          f"({sum(len(c['packets']) for c in cases)} packets)", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n and n > 0


def export(out_dir):
    """menumodel.json -- ITEM.T 0..149's object 0 as model() has them, and
    RotMatrix's table -- their texture pages into ui/ the way tools/ui.py
    writes the menus' own (the texels drawn solid apart from the STP ones a
    semi-transparent face blends), and menumodel_cases.json, the snapshots'
    packets, for the self-test."""
    import rtim
    import tim
    items, pages = [], set()
    for n in range(ITEMS):
        try:
            m = model(n)
        except Exception:
            m = {"verts": [], "normals": [], "prims": []}
        items.append(m)
        for p in m["prims"]:
            pages.add((p["tpage"], p["clut"]))
    vram = rtim.level_vram(0)
    os.makedirs(os.path.join(out_dir, "ui"), exist_ok=True)
    keys = []
    for tpage, clut in sorted(pages):
        key = f"{tpage & 0x7FF}_{clut:04x}"
        if tpage & 0x180:
            continue                            # not a 4-bit page: none of ITEM.T's is
        stp = [q[3] == 128 for q in rtim.page4(vram, tpage & ~0x60, clut, semi=True)]
        plain = rtim.page4(vram, tpage & ~0x60, clut, semi=False)
        clear = (0, 0, 0, 0)
        tim.write_png(os.path.join(out_dir, "ui", key + "_solid.png"), 256, 256,
                      [clear if t else q for q, t in zip(plain, stp)])
        tim.write_png(os.path.join(out_dir, "ui", key + "_semi.png"), 256, 256,
                      [q if t else clear for q, t in zip(plain, stp)])
        keys.append(key)
    doc = {"_note": "ITEM.T 0..149, object 0, as model_prims draws it; see tools/menumodel.py",
           "items": items, "pages": keys,
           "trig": [c for pair in trig() for c in pair]}
    path = os.path.join(out_dir, "menumodel.json")
    with open(path, "w") as f:
        json.dump(doc, f, separators=(",", ":"))
    cases = [dict(c, packets=[[d, p] for d, p in c["packets"]]) for c in snapshot_cases()]
    with open(os.path.join(out_dir, "menumodel_cases.json"), "w") as f:
        json.dump(cases, f, separators=(",", ":"))
    return path


def main():
    a = sys.argv[1:]
    if a and a[0] == "--godot":
        print(export(a[1] if len(a) > 1 else os.path.join(ROOT, "out", "godot")))
        return 0
    return 0 if check() else 1


if __name__ == "__main__":
    sys.exit(main())
