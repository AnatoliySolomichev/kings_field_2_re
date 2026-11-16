#!/usr/bin/env python3
"""Export a level's collision so an engine can run the game's own model.

    python3 tools/gdcoll.py 0 out/godot

Writes `coll00.json`: the grid's collision fields per cell, and the tile shapes
they index, as instruction lists. `collision.gd` in the Godot project is a
transcription of `tools/collision.py`, which is itself a transcription of
`tile_collision` — so the engine ends up asking the same question the
PlayStation did and getting the same answer.

Handing the drawn mesh to a physics body is not the same thing and gets four
things visibly wrong: you cannot walk up a ramp, cannot step over a low wall,
cannot climb stairs, and do not fall into water. Every one of those is a
property of this model rather than of the geometry.

**Both layers are exported**, six fields per cell rather than three. A cell is
two five-byte records and `0x800324f0` picks between them by the height of the
query — so a bridge over a room needs both, and exporting only the second one
put the floor of the lower room under a player standing on the upper.

The player's own numbers are read off the code rather than fitted: **radius
0x320 = 800** and **body height 0x6a4 = 1700**, literals in both `player_move`
(`0x8002f398`, `0x8002f328`) and `player_vertical` (`0x8002ed64`, `0x8002ed94`).
The earlier pair reached the same values by a much longer route.

It also writes `movecheck00.json`: frames of `tools/movement.py`, so that
`selftest.gd` can prove the GDScript copy of the movement did not drift from the
Python one.
"""
import json
import os
import sys

sys.path.insert(0, "tools")
import collision as coll                                              # noqa: E402
import movement                                                       # noqa: E402
import tiles                                                          # noqa: E402

W, CELLB = 80, 10
PLAYER_RADIUS, PLAYER_BODY = 0x320, 0x6A4


def export(lv, out="out/godot"):
    import lighting
    lvl = coll.Level(lv)
    used = set()
    cells = []
    fence = []
    upper = []
    light = []
    for cz in range(W):
        for cx in range(W):
            c = lvl.cell(cx, cz)
            # byte +5, the upper layer's drawn tile: 0xfd..0xff shade the view
            # (tools/view.py, view_shade_forward)
            upper.append(c[5])
            # bytes +4 and +9 & 0x3f, each layer's lighting class: the one a
            # model on floor 1 or 2 is drawn with (lighting.py cell_class)
            light += [c[4] & 0x3F, c[9] & 0x3F]
            for layer in (0, 5):
                sid = c[layer + 3]
                used.add(sid)               # 255 too: the void shape
                cells += [sid, c[layer + 2] & 3, c[layer + 1]]
            # collide_query's flag 2: byte +4 of a layer with 0x40 is a wall to
            # the creatures (tools/ai.py fenced); bit 0 layer 0, bit 1 layer 5
            fence.append((1 if c[4] & 0x40 else 0) | (2 if c[9] & 0x40 else 0))

    # The shapes a lift door stamps when it opens are nowhere in the grid until
    # it does (tools/doors.py): 0xb2 and 0xdf.
    import objload
    import doors
    ld = objload.Load(lv)
    for r in ld.recs.values():
        if r["op"] in doors.LIFT_OPS:
            for _cx, _cz, q in doors.lift_stamps(ld, r)[0] + doors.lift_stamps(ld, r)[1]:
                used.update(b for b in (q[0], q[1], q[4], q[5]) if b != 0xFC)
    shapes = {}
    tail, offs = tiles.table(lv)
    for sid in sorted(used):
        hdr, ins = tiles.shape(tail, offs[sid])
        if hdr is None:
            continue
        shapes[str(sid)] = {
            "scale": hdr[2],
            "ins": [[op, [coll.s16(a) for a in args]] for op, args in ins],
        }

    doc = {
        "level": lv, "w": W, "cell": 0x800, "unit": 1000,
        "radius": PLAYER_RADIUS, "body": PLAYER_BODY,
        "cells": cells, "shapes": shapes, "fence": fence, "upper": upper,
        "light": light,
        # tile_look as light_table_reset and light_table_step leave it
        # (tools/lighting.py, 6912 of 6912 bytes on every snapshot)
        "look": list(lighting.table()),
        # The game's own square root table. It is here because the walking step
        # is speed^2 / isqrt(speed^2) and this root is a unit short on a perfect
        # square, so a port using an exact one walks at the wrong speed.
        "isqrt": list(movement._isqrt_table()),
        "isqrt_below": list(movement._isqrt_below()),
        # And its trigonometry: one quarter wave, reflected four ways. The step
        # is a product shifted right by 12, so a rounding difference between
        # this and a float sine lands in the position as a whole unit.
        "sin": list(movement._table()),
        # And the objects that stop you (movement.solids): slot, 0 for a circle
        # or 1 for a rectangle, its two sizes, its byte +3, x, y, z, its top,
        # its angle and the radius the push-out goes round. With them the
        # occupancy count of every cell, byte +2 >> 2 -- collide_query looks at
        # objects only where it is not zero -- and ratan2's table.
        "objects": [[o["slot"], 0 if o["kind"] == "circle" else 1, o["a"], o["b"],
                     o["flags"], *o["pos"], o["top"], o["ang"], o["push"]]
                    for o in movement.solids(lvl)],
        "occ": [lvl.cell(cx, cz)[2] >> 2 for cz in range(W) for cx in range(W)],
        "ratan": list(movement.ratan_table()),
    }
    os.makedirs(out, exist_ok=True)
    path = f"{out}/coll{lv:02d}.json"
    with open(path, "w") as f:
        json.dump(doc, f, separators=(",", ":"))
    print(f"collision data: {len(used)} shapes, {W * W} cells, "
          f"{os.path.getsize(path) // 1024} KB -> {path}")
    movecheck(lv, lvl, out)
    return path


# Where the player actually stands on level 0, out of a RAM snapshot. Anything
# invented would only prove the two transcriptions agree about empty rock.
START = {0: (95937, -14307, 55151)}


def movecheck(lv, lvl, out="out/godot"):
    """Frames of `tools/movement.py`, for `selftest.gd` to reproduce.

    The Godot copy of the movement is a transcription of a transcription, and
    the only way to know the second one did not drift is to make both run the
    same frames and compare the numbers. Each scenario fixes the horizontal
    step and lets `player_vertical` own the height, which is the half that has
    been wrong twice now.
    """
    start = START.get(lv)
    if start is None:
        return None
    runs = []
    for name, dx, dz, drop, n in (("drop", 0, 0, 0x1800, 90),
                                  ("east", 78, 0, 0, 150),
                                  ("west", -78, 0, 0, 150),
                                  ("north", 0, -78, 0, 150),
                                  ("south", 0, 78, 0, 150)):
        p0 = (start[0], start[1] - drop, start[2])
        p, state, vel = p0, 0, 0
        cam = {"crouch": 0, "dip": 0}
        frames = []
        for _ in range(n):
            p, state, vel = movement.walk_step(lvl, p, dx, dz, state, vel,
                                               cam=cam)
            frames.append([p[0], p[1], p[2], state, vel, cam["crouch"],
                           cam["dip"]])
        runs.append({"name": name, "start": list(p0), "d": [dx, dz],
                     "frames": frames})
    crs, crsteps = creaturecheck(lv, lvl)
    doc = {"level": lv, "runs": runs, "steps": stepcheck(lvl),
           "creatures": crs, "creature_steps": crsteps,
           "fences": fencecheck(lv, lvl)}
    path = f"{out}/movecheck{lv:02d}.json"
    with open(path, "w") as f:
        json.dump(doc, f, separators=(",", ":"))
    print(f"movement reference: {len(runs)} runs, "
          f"{sum(len(r['frames']) for r in runs)} frames -> {path}")
    anglecheck(out)
    dircheck(out)
    return path


def fencecheck(lv, lvl, n=600):
    """Points on and around the fenced cells, with tools/ai.py's answer and
    the creature query's mask, for selftest.gd: every fenced cell's centre at
    both layers' heights, and a spread either side of its edges."""
    import ai
    kind = {"radius": 1000, "height": 1625}
    out = []
    for cz in range(W):
        for cx in range(W):
            c = lvl.cell(cx, cz)
            if not (c[4] | c[9]) & 0x40:
                continue
            for h in (c[1], c[6]):
                for dx, dz in ((0x400, 0x400), (-40, 0x400), (0x840, 0x400),
                               (0x400, -40)):
                    x, z = (cx << 11) + dx, (cz << 11) + dz
                    y = -128 * h
                    a = dict(kind, x=x, y=y, z=z)
                    mask, cur = ai.creature_query(lvl, a, x, y, z)
                    out.append([x, y, z, int(ai.fenced(lvl, x, y, z, 1625)),
                                mask, cur])
                    if len(out) >= n:
                        return out
    return out


def creaturecheck(lv, lvl, ring=150):
    """Steps into the level's creatures, for selftest.gd, as if all were awake.

    No recording has logged where the creatures stood until now, so these are
    made rather than recorded: from eight points just outside each creature's
    reach -- its radius, the player's 0x320 and `ring` more -- a full walking
    step (201) straight at it, through `movement.horizontal` with every
    creature of the level in the way. The GDScript copy must land on the same
    spot. Returns (the creatures as [x, y, z, radius, height, flags], the
    cases).
    """
    try:
        import actors
        rows = [r for r in actors.table(lv) if r]
    except Exception:
        return [], []
    them = [{"slot": r["slot"], "pos": (r["x"], r["y"], r["z"]),
             "radius": r["radius"], "height": r["height"], "flags": r["eflags"]}
            for r in rows]
    cases = []
    for a in them:
        if a["flags"] & movement.PLAYER_ACTOR_MASK or not a["radius"]:
            continue
        x0, y0, z0 = a["pos"]
        for k in range(8):
            ang = k << 9
            d = a["radius"] + movement.R + ring
            p = (x0 + ((movement.game_cos(ang) * d) >> 12), y0,
                 z0 + ((movement.game_sin(ang) * d) >> 12))
            to = (ang + 0x800) & 0xFFF
            q, _ok = movement.horizontal(lvl, p, to, 201, actors=them)
            cases.append([p[0], p[1], p[2], to, 201, q[0], q[2]])
    crs = [[a["pos"][0], a["pos"][1], a["pos"][2], a["radius"], a["height"],
            a["flags"]] for a in them]
    return crs, cases


def stepcheck(lvl, n=400):
    """Steps of `movement.horizontal` out of a recording, for selftest.gd.

    Every frame of the logged walking (`out/lua_bp16.log`) where the step the
    Python model takes is not the plain one -- refused, shortened, slid -- up to
    `n`, then up to `n / 2` that run into an object and `n / 4` that a steep
    ramp pushes, then a few plain ones. The GDScript copy must land on the same
    spot.
    """
    try:
        import replay
    except Exception:
        return []
    rows, _binds = replay.load()
    odd, plain, objected, pushed = [], [], [], []
    for r, nxt in zip(rows, rows[1:]):
        if r["lv"] != lvl.lv or nxt["f"] != r["f"] + 1:
            continue
        fd, sd = movement.step_distances(nxt["stf"], nxt["fwd"])
        for ang, dist in (((nxt["ang"] + 0x400) & 0xFFF, fd), (nxt["ang"] & 0xFFF, sd)):
            p = r["p"]
            q, _ok = movement.horizontal(lvl, p, ang, dist)
            straight = (p[0] + ((movement.game_cos(ang) * dist) >> 12),
                        p[2] + ((movement.game_sin(ang) * dist) >> 12))
            case = [p[0], p[1], p[2], ang, dist, q[0], q[2]]
            ex = {}
            if movement.query_all(lvl, straight[0], p[1], straight[1], extra=ex)[2]:
                objected.append(case)
            elif ex[0x801E6498] >= movement.STEEP_PUSH:
                pushed.append(case)
            else:
                (plain if (q[0], q[2]) == straight else odd).append(case)
        if len(odd) >= n and len(objected) >= n // 2 and len(pushed) >= n // 4:
            break
    return odd[:n] + objected[:n // 2] + pushed[:n // 4] + plain[:n // 8]


def dircheck(out="out/godot", n=400):
    """Angle pairs for `selftest.gd` to put through `direction_from_angles`.

    Like `anglecheck`, this holds two copies of one reading together and
    claims nothing more. What makes it worth having is the 16-bit truncation
    between the two rotation stages: it is easy to port a rotation and get
    that wrong, and the answer then differs by one unit in a place nothing
    else would notice.
    """
    import random
    rnd = random.Random(23)
    rows = []
    for _ in range(n):
        p = rnd.randint(-0x1000, 0x1000)
        y = rnd.randint(-0x1000, 0x1000)
        rows.append([p, y, list(movement.direction_from_angles(p, y))])
    path = f"{out}/dircheck.json"
    with open(path, "w") as f:
        json.dump(rows, f, separators=(",", ":"))
    return path


def anglecheck(out="out/godot", n=400):
    """Directions for `selftest.gd` to put through the game's arctangent.

    `vec_angle` is a transcription of a transcription like the movement is,
    and it has no recording behind it -- nothing in this repository has ever
    logged a call to it. What can still be checked is that the two copies agree
    exactly, which is what this is for; that they are both *right* rests on the
    CORDIC table matching atan(2**-i) and on the answers tracking atan2 to
    within the table's own rounding.
    """
    import random
    rnd = random.Random(11)
    rows = []
    for _ in range(n):
        u = rnd.randint(-100000, 100000)
        v = rnd.randint(-100000, 100000)
        rows.append([u, v, movement.vec_angle(u, v)])
    path = f"{out}/anglecheck.json"
    with open(path, "w") as f:
        json.dump(rows, f, separators=(",", ":"))
    return path
