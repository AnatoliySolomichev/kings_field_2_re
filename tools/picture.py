#!/usr/bin/env python3
"""The picture on the screen: a frame the game's own code draws, turned into
pixels, beside the port's of the same frame.

    python3 tools/picture.py                          level 0, two frames
    python3 tools/picture.py 4 11 12 [--seed N] [--count N] [--frames N]
                             [--only fight|spell|creature|object|...] [--out DIR]
    python3 tools/picture.py --game 4                 the game's alone, no window
    python3 tools/picture.py 0 --count 6 --seed 61 --hold 40    a check: fails past 40 cells apart
    python3 tools/picture.py --ready                  every model of the disc as the game makes it ready

tools/worldframe.py holds what is drawn to the game's word for word -- the
model, its place, its light -- but stands in for the walkers of the faces and
the GPU, and nothing there looks at a texture. Here the frame a sequence of
worldframe.py ends with is drawn whole by the game's own render_frame: its
tiles, creatures, objects, effects, the hand, the panel. The packets go through
`paint`, a GPU of its own over the level's VRAM (tools/rtim.py level_vram), and
godot/picturecheck.gd takes the port through the same sequence, state for
state, and saves what its window shows.

The two are compared by their means over cells of 8 by 8 of the game's pixels
(tools/shots.py), since the console bends its textures and Godot does not. What
lies out is written into out/pictures, the game on the left, the port on the
right and what differs, by how much, under them.

It opens no window: kwin's virtual screen, as tools/shots.py --virtual.
"""
import array
import json
import os
import shutil
import struct
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import anim                                                           # noqa: E402
import gpuframe                                                       # noqa: E402
import mipsrun                                                        # noqa: E402
import rtim                                                           # noqa: E402
import shots                                                          # noqa: E402
import tim                                                            # noqa: E402
import tmd                                                            # noqa: E402
import worldframe as W                                                # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "out", "pictures")
WIDE, HIGH = 320, 240
TILE_MODELS, MODELS, MODELS_END = 0x8014F164, 0x80130954, 0x80182960      # the level's tiles, and where a model goes once they are drawn: the other buffer and on
BUFFER, BUFFER_END = 0x80116954, 0x80130954           # sub_80035394's first packet buffer
POSE_TAKE, POSE_SLOTS, HEAP_TAKE, HEAP_FREE = 0x800439B0, 0x801AAB64, 0x800194B0, 0x80019474
POSES, POSES_SIZE = 0x801A1174, 0x8000                # the other buffer's ordering table, which nothing uses here
HELD_POSE, OT, SIDE_OT = 0x801B259C, 0x80199174, 0x801A91B8
FRAME_ENDS = (0x80035700, 0x80019614, 0x80043940)
RATES = {0: lambda b, f: (b + f) >> 1, 1: lambda b, f: min(255, b + f), 2: lambda b, f: max(0, b - f), 3: lambda b, f: min(255, b + (f >> 2))}


def packets(ram, scratch):
    """render_frame whole over the state a frame's logic leaves: every
    primitive in the order the GPU has them."""
    cpu = mipsrun.menu_cpu(ram)
    cpu.scratch[:] = scratch
    mipsrun.geom(cpu)
    level = cpu.rd(W.IN_HAND, 1)
    data = tmd.TArc(tmd.ARCHIVES["RTMD"]).raw(level)
    at = TILE_MODELS & 0x1FFFFF
    cpu.ram[at:at + len(data)] = data
    for i in range(2):                               # as sub_80035394 has them
        cpu.wr(W.DRAW_SLOTS + 12 * i, 4, BUFFER)
        cpu.wr(W.DRAW_SLOTS + 12 * i + 4, 4, BUFFER_END)
    cpu.wr(mipsrun.DRAW_BUFFER, 1, 1)                # frame_begin_3d turns to the first
    for k in range(12):                              # no pose kept from before
        slot = POSE_SLOTS + 0x14 * k
        if cpu.rd(slot, 2) and cpu.rd(slot + 0x10, 4) >> 24 == 0x80:
            cpu.wr(cpu.rd(slot + 0x10, 4), 4, 0)
        cpu.wr(slot, 2, 0)
    cpu.wr(HELD_POSE, 4, 0)
    if cpu.rd(W.SWING, 2) != 0xFFFF:                 # the hand's, whichever weapon the sequence was given
        raw, at = tmd.TArc(W.objload.FDAT).raw(anim.WEAPON_ENTRY + cpu.rd(W.WEAPON, 1)), cpu.rd(W.BOW_MODEL, 4)
        cpu.ram[at & 0x1FFFFF:(at & 0x1FFFFF) + len(raw)] = raw
        cpu.call(W.P.MODEL_INSTALL, 0x20, at)
    there = [None]

    def model_ptr(c):
        m = c.r[4] & 0xFFFF
        if m >= 0x80 and m != there[0]:              # drawn at once, so one at a time is enough
            raw = anim.load(m - 0x80).raw
            assert MODELS + len(raw) <= MODELS_END, f"model {m} is {len(raw)} bytes"
            c.ram[MODELS & 0x1FFFFF:(MODELS & 0x1FFFFF) + len(raw)] = raw
            to, keep, pc = c.r[5], list(c.r), c.pc
            c.r[29] -= 0x800
            c.call(W.P.MODEL_INSTALL, m, MODELS)     # as the read's end does: the table, and the model made ready
            c.r[:], c.pc = keep, pc
            c.r[5], there[0] = to, m
        c.wr(c.r[5], 4, c.rd(W.MODEL_TABLE + 4 * m, 4))
        return 0

    def take(c):                                     # a slot for whoever asks: the port has as many as it wants
        c.wr(POSE_SLOTS, 2, 0)
        c.wr(POSE_SLOTS + 4, 2, 0xFF)
        c.wr(c.r[4], 4, POSE_SLOTS)
        return 0

    def heap(c):
        assert c.r[4] <= POSES_SIZE
        return POSES
    cpu.hooks.update({W.MODEL_PTR: model_ptr, POSE_TAKE: take, HEAP_TAKE: heap, HEAP_FREE: lambda c: 0,
                      W.MODELS_KEEP: lambda c: 0, W.BANKS_KEEP: lambda c: 0, **{a: lambda c: 0 for a in FRAME_ENDS}})
    for a in W.SCENERY:
        cpu.hooks.setdefault(a, lambda c: 0)
    cpu.call(W.CAMERA_POSE, mipsrun.STACK - 0x800, mipsrun.STACK - 0x7F0)
    cpu.call(W.RENDER_FRAME, mipsrun.STACK - 0x800, mipsrun.STACK - 0x7F0, limit=80_000_000)
    ot, side = OT + 0x8000 * cpu.ram[mipsrun.DRAW_BUFFER & 0x1FFFFF], cpu.rd(SIDE_OT, 4)      # frame_end_3d: the farthest put in behind the rest
    old = cpu.rd(ot + 0x7FF8, 4)
    cpu.wr(side, 4, cpu.rd(side, 4) & 0xFF000000 | old & 0xFFFFFF)
    cpu.wr(ot + 0x7FF8, 4, old & 0xFF000000 | side + 0x1C & 0xFFFFFF)
    out, page = [], 0
    for _d, _a, words in gpuframe.walk(cpu.ram, ot):
        for p in gpuframe.decode(words):
            if p["kind"] == "tpage":
                page = p["tpage"]
            else:
                p.setdefault("tpage", page)
                out.append(p)
    return level, out


def _faces(p):
    """A packet as triangles: three corners' (x, y), (u, v) and colour."""
    if p["kind"] in ("sprite", "tile"):
        x, y, w, h = p["x"], p["y"], p["w"], p["h"]
        u, v = p.get("u", 0), p.get("v", 0)
        pts = [(x, y), (x + w, y), (x, y + h), (x + w, y + h)]
        uvs = [(u, v), (u + w, v), (u, v + h), (u + w, v + h)]
    elif "pts" in p:
        pts, uvs = p["pts"], p.get("uvs") or [(0, 0)] * 4
    else:
        raise ValueError(p["kind"])
    cs = p.get("rgbs") or [p["rgb"]]
    cs = cs if len(cs) == len(pts) else cs[:1] * len(pts)
    cs = [(c & 255, c >> 8 & 255, c >> 16 & 255) for c in cs]
    for t in ((0, 1, 2), (1, 2, 3))[:len(pts) - 2]:
        yield [pts[i] for i in t], [uvs[i] for i in t], [cs[i] for i in t]


def paint(prims, vram):
    """What the GPU makes of them over black, its rows of (r, g, b): eight
    bits a colour where the console keeps five and strews the rest."""
    px = array.array("H", bytes(vram))
    out = [[0, 0, 0] * WIDE for _ in range(HIGH)]
    for p in prims:
        page, clut = p["tpage"], p.get("clut")
        plain = clut is None or p["kind"].startswith("flat") or p["kind"] == "tile"
        px0, py0, deep = (page & 15) * 64, (page >> 4 & 1) * 256, page >> 7 & 3
        cx, cy = ((clut & 63) * 16, clut >> 6 & 511) if not plain else (0, 0)
        rate, semi, raw = RATES[page >> 5 & 3], p["semi"], p.get("raw", False)
        for (a, b, c), (ta, tb, tc), (ca, cb, cc) in _faces(p):
            area = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])
            xs, ys = (a[0], b[0], c[0]), (a[1], b[1], c[1])
            if area == 0 or max(xs) - min(xs) > 1023 or max(ys) - min(ys) > 511:
                continue
            # what each of the five moves by to the right and down
            col = [(ta[k], tb[k], tc[k]) for k in (0, 1)] + [(ca[k], cb[k], cc[k]) for k in range(3)]
            step = [((q - o) * (c[1] - a[1]) - (r - o) * (b[1] - a[1])) / area for o, q, r in col], \
                   [((r - o) * (b[0] - a[0]) - (q - o) * (c[0] - a[0])) / area for o, q, r in col]
            for y in range(max(0, min(ys)), min(HIGH, max(ys))):
                cut = []
                for (x0, y0), (x1, y1) in ((a, b), (b, c), (c, a)):
                    if y0 != y1 and min(y0, y1) <= y < max(y0, y1):
                        cut.append(x0 + (y - y0) * (x1 - x0) / (y1 - y0))
                if len(cut) < 2:
                    continue
                left, right = max(0, -int(-min(cut) // 1)), min(WIDE, -int(-max(cut) // 1))
                if left >= right:
                    continue
                u, v, r, g, bl = (o + sx * (left - a[0]) + sy * (y - a[1]) for (o, _q, _r), sx, sy in zip(col, *step))
                du, dv, dr, dg, db = step[0]
                row = out[y]
                for x in range(left, right):
                    if plain:
                        cr, cg, cb_, stp = r, g, bl, True
                    else:
                        tu, tv = int(u + 1e-6) & 255, int(v + 1e-6) & 255
                        at = (py0 + tv) * 1024 + px0
                        if deep == 0:
                            t = px[cy * 1024 + cx + (px[at + (tu >> 2)] >> 4 * (tu & 3) & 15)]
                        elif deep == 1:
                            t = px[cy * 1024 + cx + (px[at + (tu >> 1)] >> 8 * (tu & 1) & 255)]
                        else:
                            t = px[at + tu]
                        if t == 0:
                            u += du; v += dv; r += dr; g += dg; bl += db                      # noqa: E702
                            continue
                        stp = t >> 15
                        cr, cg, cb_ = (t & 31) * 8.226, (t >> 5 & 31) * 8.226, (t >> 10 & 31) * 8.226
                        if not raw:
                            cr, cg, cb_ = min(255, cr * r / 128), min(255, cg * g / 128), min(255, cb_ * bl / 128)
                    o = 3 * x
                    if semi and stp:
                        row[o], row[o + 1], row[o + 2] = rate(row[o], int(cr)), rate(row[o + 1], int(cg)), rate(row[o + 2], int(cb_))
                    else:
                        row[o], row[o + 1], row[o + 2] = int(cr), int(cg), int(cb_)
                    u += du; v += dv; r += dr; g += dg; bl += db                              # noqa: E702
    return [bytes(r) for r in out]


def _job(job):
    """A sequence of worldframe.py's, and the picture its last frame ends in."""
    last, whole = [], W._drawing

    def drawing(cpu):
        draw = whole(cpu)

        def keeping():
            last[:] = [bytes(cpu.ram), bytes(cpu.scratch)]
            return draw()
        return keeping
    W._drawing = drawing
    try:
        s = W._job(job)
    finally:
        W._drawing = whole
    if not last or not s["frames"]:
        return s, None, {}
    lv, prims = packets(*last)
    kinds = {}
    for p in prims:
        kinds[p["kind"]] = kinds.get(p["kind"], 0) + 1
    return s, paint(prims, rtim.level_vram(lv)), kinds


def _ready(part):
    """[models, alike, faces, those whose rate it takes out] over `part` of the
    disc's models: the game's own model_install over each, what it leaves of
    every textured face's page and references against tmd.prepared's."""
    import modelbank
    cpu, got, first = mipsrun.CPU(open(os.path.join(ROOT, "out", "snap", "a1.ram"), "rb").read()), [0, 0, 0, 0], None
    for name, i in part:
        try:
            if name == "bank":
                raw, objs = anim.load_bank(i).raw, modelbank.load(i)[1]
            elif name == "weapon":
                raw = tmd.TArc(W.objload.FDAT).raw(anim.WEAPON_ENTRY + i)
                objs = tmd.prepared(_objects(raw))
            else:
                raw, objs = anim.load(i if name == "MO" else tmd.MO_COUNT + i).raw, tmd.load(name, i)[1]
        except (ValueError, struct.error, IndexError):
            continue
        at = MODELS & 0x1FFFFF
        cpu.ram[at:at + len(raw)] = raw
        cpu.call(W.P.MODEL_INSTALL, 0x20, MODELS)
        before, after = _objects(raw), _objects(bytes(cpu.ram[at:at + len(raw)]))
        same = len(objs) == len(after)
        for a, b, c in zip(before, after, objs):
            same = same and len(b.prims) == len(c.prims)
            for p, q, r in zip(a.prims, b.prims, c.prims):
                got[2] += 1
                got[3] += p.tex and bool(p.mode & 2) and p.tpage != q.tpage
                by = 1 if r.mode & 1 else 8           # only the sky nobody sees, bank 43 and MO.T 392, is unlit
                same = same and q.tpage == r.tpage and q.clut == r.clut and q.mode == r.mode \
                    and q.vrefs == [by * v & 0xFFFF for v in r.vrefs] and q.nrefs == [by * v & 0xFFFF for v in r.nrefs]
        got[0] += 1
        got[1] += same
        if not same and first is None:
            first = f"{name} {i}"
    return got, first


def _objects(raw):
    data = raw[struct.unpack_from("<I", raw, 8)[0]:]
    return [tmd.Obj(data, struct.unpack_from("<7i", data, tmd.HDR + 28 * k)) for k in range(struct.unpack_from("<I", data, 8)[0])]


def ready(out=sys.stdout):
    """tmd.prepared against 0x8003591c, the game's own, over every model it is
    called on: the creatures', the objects', the bank's and the weapons'."""
    every = [("MO", i) for i in range(tmd.MO_COUNT)] + [("MOF", i) for i in range(992)] + [("bank", i) for i in range(0x80)] \
        + [("weapon", i) for i in range(0x22)]
    with ProcessPoolExecutor(12) as pool:
        done = list(pool.map(_ready, [every[k::48] for k in range(48)]))
    n, ok, faces, cut = (sum(g[i] for g, _f in done) for i in range(4))
    print(f"  the models as the game makes them ready (0x8003591c): {ok} of {n}, {faces} faces, {cut} that blend and lose the rate the disc gives them", file=out)
    first = next((f for _g, f in done if f), None)
    if first:
        print(f"  first difference: {first}", file=out)
    return n > 0 and ok == n


def made(levels, seed, count, most, only, procs=12):
    jobs = [(lv, n, seed, most, only) for lv in levels for n in range(count)]
    with ProcessPoolExecutor(procs) as pool:
        return [(j, *r) for j, r in zip(jobs, pool.map(_job, jobs))]


def write(path, rows):
    tim.write_png(path, len(rows[0]) // 3, len(rows), [(r[i], r[i + 1], r[i + 2], 255) for r in rows for i in range(0, len(r), 3)])


PROJECT = os.path.join(ROOT, "out", "godot")
MIRROR = PROJECT + "_pic"


def _mirror(project):
    """`project` as it is built, by links, with the scripts of godot/ in it."""
    global MIRROR
    MIRROR = project + "_pic"
    os.makedirs(MIRROR, exist_ok=True)
    for f in os.listdir(project):
        to = os.path.join(MIRROR, f)
        if not f.endswith(".gd") and not f.startswith("zz_") and not os.path.lexists(to):
            os.symlink(os.path.realpath(os.path.join(project, f)), to)
    for f in os.listdir(os.path.join(ROOT, "godot")):
        if f.endswith(".gd"):
            shutil.copy(os.path.join(ROOT, "godot", f), MIRROR)


def _port(part):
    """The port's pictures of the sequences `part` holds, in a window of 640 by
    480 on a screen of its own: [(whether every frame was alike, its rows)]."""
    k, seqs = part
    name = f"zz_pictures{k}.json"
    with open(os.path.join(MIRROR, name), "w") as f:
        json.dump(W.together(seqs), f, separators=(",", ":"))
    kwin, screen = shots._virtual(f"wayland-pic{k}")
    try:
        ran = subprocess.run(["godot-4", "--display-driver", "wayland", "--rendering-driver", "opengl3", "--path", MIRROR, "--resolution", "640x480",
                              "--audio-driver", "Dummy", "--quit-after", "4000", "-s", "res://picturecheck.gd"],
                             capture_output=True, text=True, timeout=240, env={**os.environ, "WAYLAND_DISPLAY": screen, "DISPLAY": "", "KF_PICTURES": name})
    finally:
        os.killpg(kwin.pid, 15)
    said = [ln.split()[2] == "alike" for ln in ran.stdout.splitlines() if ln.startswith("picture ")]
    wrong = [ln for ln in (ran.stdout + ran.stderr).splitlines() if "SCRIPT ERROR" in ln or "first difference" in ln]
    if wrong:
        print("\n".join(wrong[:4]), file=sys.stderr)
    out = []
    for i in range(len(seqs)):
        path = os.path.join(MIRROR, f"zz_pictures{k}_{i}.png")
        if not os.path.exists(path):
            out.append((False, None))
            continue
        _w, _h, rows = shots.read_png(path)
        os.remove(path)
        out.append((i < len(said) and said[i], rows))
    os.remove(os.path.join(MIRROR, name))
    return out


CELL = 8


def apart(game, port):
    """How far each cell of 8 by 8 of the game's pixels is from the port's, the
    channels' means: rows of cells."""
    out = []
    for cy in range(0, HIGH, CELL):
        line = []
        for cx in range(0, WIDE, CELL):
            far = 0
            for k in range(3):
                g = sum(sum(game[y][3 * cx + k:3 * (cx + CELL) + k:3]) for y in range(cy, cy + CELL)) / CELL ** 2
                p = sum(port[y][x][k] for y in range(2 * cy, 2 * (cy + CELL)) for x in range(2 * cx, 2 * (cx + CELL))) / (4 * CELL ** 2)
                far = max(far, abs(g - p))
            line.append(far)
        out.append(line)
    return out


def beside(game, port, cells):
    """The game's, the port's and where they differ, one next to another."""
    rows = []
    for y in range(HIGH):
        far = b"".join(bytes([min(255, int(2 * c))] * 3) * CELL for c in cells[y // CELL])
        rows.append(bytes(game[y]) + bytes(12) + b"".join(bytes(port[2 * y][2 * x]) for x in range(WIDE)) + bytes(12) + far)
    return rows


def lean(game, port):
    """How much brighter the port's whole picture is than the game's, the
    channel furthest out: what a curve in the way does, cell by cell too
    little to see. The port's every fourth pixel."""
    out = [sum(b for ln in port[::2] for b in (px[k] for px in ln[::2])) / (WIDE * HIGH)
           - sum(sum(ln[k::3]) for ln in game) / (WIDE * HIGH) for k in range(3)]
    return max(out, key=abs)


FAR = 24                             # of 255: a cell further than this looks otherwise
LEAN = 2                             # and the picture as a whole


def _look(job):
    game, port = job
    return apart(game, port), lean(game, port)


def main(argv):
    if "--ready" in argv:
        return 0 if ready() else 1
    got, only, levels, out, alone, project = {"--seed": 1, "--count": 2, "--frames": 6, "-j": 4, "--hold": 0}, None, [], OUT, False, PROJECT
    it = iter(argv)
    for a in it:
        if a in got:
            got[a] = int(next(it), 0)
        elif a == "--only":
            only = next(it)
        elif a == "--out":
            out = next(it)
        elif a == "--project":
            project = os.path.abspath(next(it))
        elif a == "--game":
            alone = True
        else:
            levels.append(int(a))
    if got["--hold"] and not shutil.which("kwin_wayland"):
        print("the port's picture beside the game's: no kwin_wayland to give it a screen, not compared")
        return 0
    os.makedirs(out, exist_ok=True)
    frames = [m for m in made(levels or [0], got["--seed"], got["--count"], got["--frames"], only) if m[2]]
    if alone:
        for (lv, n, *_), s, rows, kinds in frames:
            print(f"level {lv}, sequence {n}: {len(s['frames'])} frames, {kinds}")
            write(os.path.join(out, f"game{lv:02d}_{n}.png"), rows)
        return 0
    _mirror(project)
    parts = [frames[k::got["-j"]] for k in range(got["-j"])]
    with ProcessPoolExecutor(len(parts)) as pool:
        ported = list(pool.map(_port, [(k, [m[1] for m in p]) for k, p in enumerate(parts) if p]))
    pairs = [(m, *r) for p, rs in zip([p for p in parts if p], ported) for m, r in zip(p, rs)]
    with ProcessPoolExecutor(12) as pool:
        cells = list(pool.map(_look, [(m[2], rows) for m, _a, rows in pairs if rows]))
    left, told = iter(cells), []
    for (job, s, game, kinds), alike, rows in pairs:
        if rows is None:
            told.append((999, f"level {job[0]}, sequence {job[1]}: no picture came out"))
            continue
        c, much = next(left)
        flat = [v for ln in c for v in ln]
        far, mean = sum(v > FAR for v in flat), sum(flat) / len(flat)
        name = f"{only or 'any'}_{job[2]}_{job[0]:02d}_{job[1]}.png"
        write(os.path.join(out, name), beside(game, rows, c))
        told.append((far + (999 if got["--hold"] and abs(much) > LEAN else 0), f"level {job[0]}, sequence {job[1]}: {far} of {len(flat)} cells past {FAR}, {mean:.1f} on the whole, {much:+.1f} the light"
                     + ("" if alike else ", the frames APART") + f" -> {name}"))
    for _far, line in sorted(told, reverse=True):
        print(line)
    if got["--hold"]:                          # a check: every frame alike, and no picture further apart than that
        good = sum(far <= got["--hold"] and "APART" not in line for far, line in told)
        print(f"the port's picture beside the game's: {good} of {len(told)} no more than {got['--hold']} cells apart and {LEAN} of 255 lighter or darker"
              + ("" if good == len(told) else " -- FAIL"))
        return 0 if good == len(told) else 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
