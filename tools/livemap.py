#!/usr/bin/env python3
"""The level's map in a browser: every thing to be had on it, and the game beside it.

    python3 tools/livemap.py              serve it on http://localhost:8777
    python3 tools/livemap.py --open       the same, and a browser on it -- none when a
                                          page was following the map it replaces
    python3 tools/livemap.py --port=N     on another port (stop --port=N as well)
    python3 tools/livemap.py stop         stop the one that is running
    python3 tools/livemap.py 0            level 0's things as text: where each is, how it is had
    python3 tools/livemap.py --check      the readings' slots against every RAM snapshot,
                                          the player's arrow against every recorded session,
                                          the ground against the cells it is drawn from

`./emu/side.sh` starts it beside the emulator and the port, and opens it. It
works without the emulator too, as a map of any level; with it, the map
follows the level the game is on and the player on it.

**What it marks, and where each fact comes from.** Everything is read off
the disc by models this project holds to the game; nothing is fitted:

* **Things lying about** -- `tools/objload.py`'s run of
  `load_object_placement` and its first frame: an object of class `0x40`
  (what `object_give` hands over; its type is the item) drawn when the level
  comes in. Every one of them carries `+0x38` 0xff, so every one can be taken.
* **In a chest** -- a lid (opcode 6), a big chest (7) or one of Orladin's
  seals (`0x17`) names what it holds by the slot in its u16 at `+0x3a`, and
  hides it on its first frame. The lock is `+0x38`: 0xff opens to USE; a
  key's own number wants that key used on it first (`key_test`, FORMATS.md
  "Keys"); 0xf1 "Sealed", 0xf0 "Spell is Cast"; any other number no key
  is, which the level's own code lifts. A lid's `+0x3c` other than 0xff is a
  trap (the arm's effect at the player while it opens). A seal's `+0x3c` is
  the model of Orladin's key sunk below the floor -- not a thing to take, and
  left off the map. Some chests hold no thing at all: on levels 4, 15, 18
  and 23 a class-`0x0d` "Skeleton" lies in them, and they are left off too.
* **In a barrel, a crate, an urn, a body or a grave** -- classes 9 and
  `0x15` name a slot at `+0x3a` as well, which opcode 9 hides on the first
  frame, and the level's entry 0 gives it on USE (`tools/barrels.py`); its
  banner says what it is. Class `0x15` (type 298) has no model: a place to
  search, not a thing to see.
* **On a creature** -- what a dying creature leaves (FORMATS.md, "What a
  dying creature leaves"; `tools/ai.py drops`): a category-1 creature the
  thing it was placed with (`+0xb`, the placement's byte 6), always;
  categories 0 and 4 the thing named at `+0xc` of the kind's first opcode-3
  behaviour (`actor_switch_op(actor, 3)`), when `rand() >> 7` comes under its
  `+0xd` -- a chance of `+0xd`/256; any other category nothing. And every one
  the kind's gold (`+0x30`) spread by `random_spread`: 0 to twice it less one.
* **From a person** -- a conversation's `0xf4` runs the level's entry 4: the
  arms that call `object_give` (`tools/hooks.py`'s model of each arm, run here
  over an empty world, and over one whose flags are all 0x5a to tell a thing
  the arm always names from one it reads -- level 3's, the thing chosen) and
  the conversations that ask for them (`tools/quest.py` callers) put the gift
  on the creature that talks. A conversation's service byte (`+0x12`,
  FORMATS.md "The shops") opens a shop -- its stock and prices are
  GAME.EXE's (`tools/ui.py`) -- or the inn.
* **Gold** only when there is more than 99 of it: a pile, or a kind whose
  gold is that much.
* **Where the game saves** -- class `0x0e`, type 227, 48 in the game:
  `object_interact`'s `.L44` opens `menu_save` (FORMATS.md, "Where the game
  saves"). USE finds one from within its reach, 1000, plus `0x320` of it,
  facing it within `0x200` (`find_object`), and the map draws that circle.
* The fountains (types 0xfb and 0xfe, FORMATS.md "The fountains": USE heals,
  and a crystal flask used at one becomes a gold or a blue potion), the ways
  off the level (crossings, opcode `0xe0`, `tools/crossing.py`; pads, `0xeb`,
  `tools/warps.py`) and the areas the truth glass names (class `0xe2`: cells
  `+0x14 >> 11`, `+0x1c >> 11`, `+0x38` by `+0x39`; `ITEM.T 0x32a + +0x3a`).

**What it shows of a thing**: its name (GAME.EXE's table, `tools/itemtext.py`),
the guide's page for it -- `ITEM.T 0x186 + id`, the top 0xfe x 0x50 of it, as
`ui_guide` draws it -- and its model: `ITEM.T[id]`, the one the lists turn
(`menu_model_pick` keeps the id, `menu_model_load` reads archive 6 at it, and
`sub_80025be8` turns it by 4 a call), drawn in the page by WebGL of its own with its
textures cut out of the VRAM `FDAT.T` entry 96 leaves (`tools/rtim.py`) and
lit by a light of the page's, not the game's. A creature or a person shows the
truth glass's page for its model (`ITEM.T 0x10e + model`, use_item's arm --
"Mantrap", "Michael Hansen"), an area its own (`0x32a + n`).

**Live**, twice a second, out of `out/livemap/ram.bin` -- five regions of
RAM that `emu/bp29.lua` writes every fourth frame under `KF_LIVE`, as
`./emu/side.sh` runs it (`kfrec.lua ramdump`; `emu/replay.lua` writes it
too, given `KF_MAPRAM`) -- or, when that is more than three seconds old,
over the emulator's HTTP API on :8080, taken for RAM only at RAM's size and
for the game only with `frame_limit`'s first word in place (another program
may hold the port). Read of it: the level (`0x8018fad9`, current_level_block
+ 1); the player (`player_pos`, and `player_facing`, forward being (-sin,
cos) of it -- `player_horizontal` is asked at facing + 0x400); the figures
and the pack; and what has happened since the level came in: a thing's slot
whose type is 0xff has been taken, a lock at 0xfe opened, a container whose
`+0x3a` is 0xffff emptied, a creature at state 3 gone for good; and what
dying creatures have left in `find_free_slot`'s rings, slots 350..379 (gold,
a dying behaviour's thing, a carried thing), lying while its type is not
0xff. While fewer than nine in ten of the reading's slots hold what it says
-- a level coming in -- the map says so and marks nothing.

**Checked** (`--check`): the object and actor slots are the placement's and
the actor table's own, and the holders name their things' slots -- **930 of
930** marks' slots hold the type read or none, **372 of 372** holders name
theirs, over the 21 snapshots; of the frames the 13 sessions finished by
2026-11-09 moved on, **52 552 of 81 315** moved along the arrow, 9 396
against it (walking back), 10 467 aside (strafing), 8 900 between -- a
session still being recorded is left out, and each new one adds; and the
ground, over the 28 levels, **96.2%** of the pixels of floor and rock drawn
as their cell is -- the edges the map's lines moved -- and 2190 pixels of
the stairs' hatching left out of 25 pictures.

Everything it makes goes to `out/livemap/`: the levels' readings, the ground
(`terrain`: the game's own map's lines over one floor and the rock), the
pages and the models. The page is
`tools/livemap.html`. Replaced on 2026-11-09: the first live map found the
object table and the level by heuristics, recorded the crossings by hand into
`data/transitions.json` and named levels by hand; every one of those is read
now.
"""
import http.server
import json
import os
import re
import socketserver
import struct
import sys
import threading
import time
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
ROOT = os.path.normpath(os.path.join(HERE, ".."))
OUT = os.path.join(ROOT, "out", "livemap")
PAGE_FILE = os.path.join(HERE, "livemap.html")
PIDFILE = os.path.join(ROOT, "out", "livemap.pid")
AREA_NAMES = os.path.join(ROOT, "data", "area_names.json")
VERSION = 2                     # of what out/livemap/levelNN.json holds
PORT = 8777
EMU = "http://127.0.0.1:8080/api/v1"
LEVELS = 28
SCALE = 12                      # pixels a cell on the terrain
CELL = 0x800
W = 80

# --- RAM ------------------------------------------------------------------------
MASK = 0x1FFFFF
LEVEL = 0x8018FAD9              # current_level_block + 1: the level the game reads
OBJECT_TABLE, OBJ_STRIDE, OBJ_SLOTS = 0x80191A5C, 0x44, 396
ACTOR_TABLE, ACTOR_STRIDE, ACTOR_SLOTS = 0x80185DA8, 0x88, 200
PLAYER_POS = 0x801B25F0         # player_pos, s32 x y z
PLAYER_FACING = 0x801B2612      # player_facing, s16, 0x1000 a turn
INVENTORY_A, INVENTORY_B = 0x800C85E8, 0x800C867E
RINGS = {350: "gold", 360: "dying", 370: "carried"}   # find_free_slot's, ten each

# --- what the objects are ---------------------------------------------------------
ITEM_CLASS = 0x40
GOLD_TYPE = 0x95
GOLD_MIN = 100                  # gold is marked only when more than 99
CHESTS = {6: "small", 7: "big", 0x17: "seal"}
CONTAINERS = (0x09, 0x15)
STASH_CLASS = 0x15              # type 298, no model: a place to search
AREA_CLASS = 0xE2
PAD_OP = 0xEB
SAVE_CLASS = 0x0E               # object_interact's .L44: menu_save
FIND_ADD, FIND_TOL = 0x320, 0x200   # object_interact's find_object: reach + 0x320, facing within 0x200
FOUNTAINS = {0xFB: {"heals": "hp_mp_cure", "flask": 0x78},   # class 0x12, the gold potion
             0xFE: {"heals": "hp", "flask": 0x77}}           # class 0x16, the blue potion
UNLOCKED, OPENED, SEALED, SPELL = 0xFF, 0xFE, 0xF1, 0xF0
NOTHING = 0xFFFF
GONE = 0xFF
# ITEM.T pages
GUIDE, GUIDE_SHORT = 0x186, 0x21C          # ui_guide: kind 0 and its short page
TRUTH_CREATURE, TRUTH_AREA = 0x10E, 0x32A  # use_item's truth glass
GUIDE_W, GUIDE_H = 0xFE, 0x50              # what the guide draws of its page

_lock = threading.RLock()
_cache = {}


def u16(b, i):
    return struct.unpack_from("<H", bytes(b), i)[0]


def item_names():
    if "names" not in _cache:
        import itemtext
        _cache["names"] = itemtext.names()
    return _cache["names"]


def area_names():
    if "areas" not in _cache:
        try:
            _cache["areas"] = json.load(open(AREA_NAMES))
        except (OSError, ValueError):
            _cache["areas"] = []
    return _cache["areas"]


# --- the level, off the disc -------------------------------------------------------

def npc_gives(lv):
    """{entity: [{"id": item} or {"chosen": True}]}: what each person hands over.

    tools/hooks.py's model of the level's entry 4 is run arm by arm over an
    empty world -- the story flags 0, nothing carried -- and again over one
    whose flags are all 0x5a. An arm that names its thing gives the same in
    both; level 3's gives the thing the flag at 0x72 names, which the
    conversation's chooser fills, so the two differ and it is marked as the
    thing chosen. An arm that gives only on a flag set gives in the second
    alone, and that is taken as it is."""
    import hooks
    import quest
    _hook, arms = quest.arms(lv)
    who = quest.callers([lv]).get(lv, {})
    out = {}
    for arm in sorted(arms):
        got = []
        for fill in (0, 0x5A):
            w = {"flags": [fill] * 256, "inv_a": [0] * 150, "inv_b": [0] * 150,
                 "weapon": 0xFF, "minutes": 0, "exp": 0, "cats": [0] * 200,
                 "floors": [0] * 200, "chosen": -1, "bind_use": 0, "buttons": 0,
                 "skills": [0] * 8, "spells": [0] * 128, "answer": 0,
                 "objects": [{"op": 0xFF, "scale": [0, 0, 0], "b38": 0, "b0": 0, "b3f": 0}
                             for _ in range(OBJ_SLOTS)]}
            try:
                calls = hooks.hook(w, lv, arm)
            except (KeyError, IndexError, TypeError):
                calls = []
            got.append([c[1] for c in calls if c[0] == "give"])
        a, b = got
        if a and b and a != b:
            things = [{"chosen": True, "arm": arm}]
        else:
            things = [{"id": t, "arm": arm} for t in (a or b)]
        for ent, _pc in who.get(arm, []):
            have = out.setdefault(ent, [])
            for t in things:
                if t not in have:
                    have.append(t)
    return out


def shop_of(n):
    """Shop n's stock and prices, as GAME.EXE holds them (tools/ui.py)."""
    import mips
    import ui
    e = mips.load("game")
    stock = e.bytes(ui.SHOP_STOCK + 150 * n, 150)
    buy, pays = ui.shop_prices(e, n)
    return {"n": n, "rows": [[i, stock[i], buy[i], pays[i]] for i in range(150) if stock[i]]}


def service_of(f):
    """A conversation's service byte (+0x12): what opens when it ends."""
    s = f["service"]
    if s >> 4 == 0 and (s & 0xF) < 5:
        return {"shop": shop_of(s & 0xF)}
    if s >> 4 == 4:
        # inn 0 charges 0x96 and inn 1 nothing (FORMATS.md, "The inn")
        return {"inn": {"n": s & 3, "price": 150 if s & 3 == 0 else 0}}
    if s >> 4 == 3:
        return {"sage": True}
    return {}


def has_page(entry):
    try:
        import readables
        arc = readables.archive(6)
        if entry + 1 >= len(arc.off):
            return False
        raw = arc.raw(entry)
        return bool(raw) and struct.unpack_from("<I", raw, 0)[0] == 0x10
    except Exception:
        return False


def level_data(lv):
    """Everything the map shows of level lv, read off the disc."""
    import actors
    import ai
    import barrels
    import crossing
    import escript
    import objload
    names = item_names()
    L = objload.Load(lv).first_frame()
    recs = L.recs
    says = barrels.says(lv)
    out = {"version": VERSION, "level": lv, "scale": SCALE, "cells": W,
           "markers": [], "areas": [], "exits": []}

    def place(r):
        return {"x": r["x"], "z": r["z"], "cell": [r["x"] >> 11, r["z"] >> 11]}

    def thing(s):
        """What the slot s holds, as the map lists it, or None."""
        o = recs.get(s)
        if o is None or o["cls"] != ITEM_CLASS:
            return None
        if o["type"] == GOLD_TYPE:
            amount = u16(o["tail"], 2)
            return {"id": GOLD_TYPE, "gold": amount} if amount >= GOLD_MIN else None
        return {"id": o["type"]}

    held, sunk = {}, set()
    for k, r in sorted(recs.items()):
        if r["op"] in CHESTS:
            held[u16(r["tail"], 2)] = k
            if r["op"] == 0x17:
                sunk.add(u16(r["tail"], 4))
        elif r["cls"] in CONTAINERS and u16(r["tail"], 2) != NOTHING:
            held[u16(r["tail"], 2)] = k

    for k, r in sorted(recs.items()):
        t = r["tail"]
        if r["op"] in CHESTS:
            got = thing(u16(t, 2))
            if not got:
                continue
            lock = t[0]
            m = {"id": f"o{k}", "kind": "chest", "what": CHESTS[r["op"]], "slot": k,
                 "inside": u16(t, 2), "items": [got], "type": r["type"],
                 "appears": not L.drawn(r)}
            if lock == SEALED:
                m["lock"] = "sealed"
            elif lock == SPELL:
                m["lock"] = "spell"
            elif lock not in (UNLOCKED, OPENED):
                m["lock"] = lock if lock < 150 else "event"
            if r["op"] == 6 and t[4] != 0xFF:
                m["trap"] = True
            m.update(place(r))
            out["markers"].append(m)
        elif r["cls"] in CONTAINERS and u16(t, 2) != NOTHING:
            got = thing(u16(t, 2))
            if not got:
                continue
            banner = says.get(r["type"])
            m = {"id": f"o{k}", "kind": "container", "slot": k, "inside": u16(t, 2),
                 "items": [got], "type": r["type"],
                 "says": barrels.NAMES.get(banner) if banner is not None else None,
                 "stash": r["cls"] == STASH_CLASS, "appears": False}
            m.update(place(r))
            out["markers"].append(m)
        elif r["cls"] == ITEM_CLASS and k not in held and k not in sunk:
            got = thing(k)
            if not got:
                continue
            m = {"id": f"o{k}", "kind": "floor", "slot": k, "items": [got],
                 "appears": not L.drawn(r)}
            m.update(place(r))
            out["markers"].append(m)
        elif r["cls"] == SAVE_CLASS:
            # USE finds it from within its type's reach + 0x320 of the player,
            # facing it within 0x200 (find_object, tools/barrels.py)
            m = {"id": f"o{k}", "kind": "save", "slot": k, "type": r["type"],
                 "items": [], "radius": u16(L.rows[r["type"]], 6) + FIND_ADD,
                 "facing": FIND_TOL}
            m.update(place(r))
            out["markers"].append(m)
        elif r["type"] in FOUNTAINS:
            m = {"id": f"o{k}", "kind": "fountain", "slot": k, "type": r["type"],
                 "items": [{"id": FOUNTAINS[r["type"]]["flask"], "flask": True}],
                 "heals": FOUNTAINS[r["type"]]["heals"]}
            m.update(place(r))
            out["markers"].append(m)
        elif r["op"] == PAD_OP:
            m = {"id": f"o{k}", "kind": "pad", "slot": k,
                 "to": t[0] if t[0] != 0xFF else None,
                 "at": [t[3], t[4]] if t[0] != 0xFF else None}
            m.update(place(r))
            out["markers"].append(m)
        elif r["cls"] == AREA_CLASS:
            n = u16(t, 2)
            a = {"slot": k, "cell": [r["x"] >> 11, r["z"] >> 11], "w": t[0], "h": t[1],
                 "n": None if n == NOTHING else n}
            if n != NOTHING:
                a["page"] = TRUTH_AREA + n
                if n < len(area_names()):
                    a["name"] = area_names()[n]
            out["areas"].append(a)
    whole = [a for a in out["areas"] if a["w"] * a["h"] >= 78 * 78 and a.get("n") is not None]
    if whole:
        out["name"] = whole[-1].get("name")
        out["area"] = whole[-1]["n"]

    # the ways off the level
    for c in crossing.triggers(lv):
        to = c["block"][1]
        if to in (lv, 0xFF):
            continue
        out["exits"].append({"slot": c["slot"], "cell": [c["cx"], c["cz"]], "w": c["w"],
                             "h": c["h"], "to": to})

    # the creatures and the people
    blob = ai.entity_blob(lv)
    talk = {k: f for _lv, k, _rec, f, _code in escript.conversations([lv])}
    gives = npc_gives(lv)
    kinds = {}
    for a in actors.table(lv):
        if not a:
            continue
        k = a["kind"]
        if k not in kinds:
            kd = ai.kind_of(lv, k, blob)
            dying = next((b["raw"] for b in kd["behaviours"] if b["op"] == 3), None)
            kinds[k] = (kd, dying)
        kd, dying = kinds[k]
        items = []
        if a["cat"] == 1 and a["b6"] != 0xFF:
            items.append({"id": a["b6"], "chance": 1.0, "how": "carried"})
        elif a["cat"] in (0, 4) and dying is not None and dying[0xC] != 0xFF and dying[0xD]:
            items.append({"id": dying[0xC], "chance": min(dying[0xD], 256) / 256.0,
                          "how": "dying"})
        gold = kd["gold"]
        person = k in talk
        if gold >= GOLD_MIN:
            items.append({"id": GOLD_TYPE, "gold": gold, "spread": [0, 2 * gold - 1]})
        m = {"id": f"a{a['slot']}", "kind": "npc" if person else "creature",
             "slot": a["slot"], "entity": k, "model": a["model"], "cat": a["cat"],
             "hp": kd["hp"], "exp": kd["exp"], "gold": gold, "items": items,
             "x": a["x"], "z": a["z"], "cell": [a["cx"], a["cz"]]}
        if has_page(TRUTH_CREATURE + a["model"]):
            m["page"] = TRUTH_CREATURE + a["model"]
        if person:
            m["gives"] = gives.get(k, [])
            m.update(service_of(talk[k]))
        elif not items:
            continue
        out["markers"].append(m)
    return out


def level_json(lv):
    """The reading, made once and kept in out/livemap/."""
    path = os.path.join(OUT, f"level{lv:02d}.json")
    with _lock:
        got = _cache.get(("level", lv))
        if got:
            return got
        try:
            got = json.load(open(path))
            if got.get("version") != VERSION:
                got = None
        except (OSError, ValueError):
            got = None
        if got is None:
            got = level_data(lv)
            os.makedirs(OUT, exist_ok=True)
            with open(path, "w") as fh:
                json.dump(got, fh, separators=(",", ":"))
        _cache[("level", lv)] = got
        return got


def levels():
    """Every level's name and how many of each kind of mark it has."""
    out = []
    for lv in range(LEVELS):
        d = level_json(lv)
        counts = {}
        for m in d["markers"]:
            counts[m["kind"]] = counts.get(m["kind"], 0) + 1
        out.append({"level": lv, "name": d.get("name"), "area": d.get("area"),
                    "counts": counts})
    return out


TERRAIN = 3                     # how the ground is drawn; a new one makes new files
ROCK, FLOOR, WALL = (26, 24, 32, 255), (156, 164, 142, 255), (70, 62, 52, 255)
MAP_PICTURE = 0x2D1             # ITEM.T 0x2d1 + level: the map view's picture (sub_8001babc)
WALL_WIDTH = 3                  # pixels of ours a line of the map's is drawn


def map_ink(lv):
    """The inked pixels of the level's map picture -- what the game's own map
    view shows: `sub_8001babc` reads `ITEM.T[level + 0x2d1]` (archive 6) into
    VRAM (960, 256), and `ui_draw_map` lays it out a seen rectangle at a time
    (`level_map_rects`, tools/levelmap.py). 160 by 160, two pixels a cell, north
    up as ours: a set of (x, y), and the picture's width; empty if it has none."""
    import readables
    import tim
    arc = readables.archive(6)
    try:
        w, h, px = tim.parse(arc.raw(MAP_PICTURE + lv))[:3]
    except Exception:                        # noqa: BLE001 -- no picture: no lines
        return set(), 2 * W
    return {(i, j) for j in range(h) for i in range(w) if px[j * w + i][3]}, w


def stair_hatching(ink):
    """The bars of the stairs' sign on the game's map: three or more one-pixel
    bars a pixel apart, down a row or across a column, between the corridor's
    two walls. The map leaves them out -- a player asked for no steps on it --
    and keeps the walls. Every one found on the 28 pictures is that sign."""
    out = set()
    for axis in (0, 1):
        def at(i, j):
            return ((i, j) if axis == 0 else (j, i)) in ink
        cand = set()
        for x, y in ink:
            i, j = (x, y) if axis == 0 else (y, x)
            if not at(i - 1, j) and not at(i + 1, j) and (at(i - 2, j) or at(i + 2, j)):
                cand.add((i, j))
        for i, j in cand:
            run, k = 1, i - 2
            while (k, j) in cand:
                run, k = run + 1, k - 2
            k = i + 2
            while (k, j) in cand:
                run, k = run + 1, k + 2
            if run >= 3:
                out.add((i, j) if axis == 0 else (j, i))
    return out


def wall_mask(ink, k):
    """The map's lines at our scale, `k` of our pixels to one of its: a stroke
    WALL_WIDTH wide through the middles of every two inked pixels that touch,
    the diagonal only where no straight pair joins them already, and a line two
    pixels thick on the map filled as one band rather than drawn as a ladder."""
    size = W * SCALE
    m = bytearray(size * size)
    r = WALL_WIDTH / 2.0

    def box(x0, y0, x1, y1):
        xa, xb = max(0, int(x0)), min(size, int(x1 + 0.999))
        for yy in range(max(0, int(y0)), min(size, int(y1 + 0.999))):
            if xb > xa:
                m[yy * size + xa:yy * size + xb] = b"\x01" * (xb - xa)

    def stamp(x, y):
        box(x - r + 0.5, y - r + 0.5, x + r - 0.5, y + r - 0.5)
    for i, j in ink:
        cx, cy = i * k + k / 2, j * k + k / 2
        stamp(cx, cy)
        for di, dj in ((1, 0), (0, 1), (1, 1), (-1, 1)):
            if (i + di, j + dj) not in ink:
                continue
            if di and dj and ((i + di, j) in ink or (i, j + dj) in ink):
                continue
            for t in range(1, k):
                stamp(cx + di * t, cy + dj * t)
        if (i + 1, j) in ink and (i, j + 1) in ink and (i + 1, j + 1) in ink:
            box(cx, cy, cx + k, cy + k)
    return m


def ground(lv):
    """(the wall mask, the class of every other pixel: 0 floor, 1 rock) at our
    scale. The walls are the game's map's lines (map_ink, without the stairs'
    hatching). The floor and the rock come from the cells (tools/level_map.py
    solid: shape 255) but are drawn up to the lines: each cell that is deep in
    its kind -- its eight neighbours the same -- seeds its pixels, and the two
    spread together through everything that is not a wall, so that where a
    line runs between floor and rock the edge is the line, and where none does
    it falls between the two. A pocket nothing reaches takes its cell's kind."""
    from collections import deque
    import level_map
    import objload
    grid = bytes(objload.grid_of(lv))
    size = W * SCALE

    def solid(cx, cz):
        return not (0 <= cx < W and 0 <= cz < W) or level_map.solid(grid, cx, cz)
    ink, iw = map_ink(lv)
    ink -= stair_hatching(ink)
    wall = wall_mask(ink, size // iw) if ink else bytearray(size * size)
    cls = bytearray(b"\xff" * (size * size))
    q = deque()
    for row in range(W):
        cz = W - 1 - row
        for cx in range(W):
            c = solid(cx, cz)
            if any(solid(cx + dx, cz + dz) != c for dx in (-1, 0, 1) for dz in (-1, 0, 1)):
                continue
            for dy in range(SCALE):
                a = (row * SCALE + dy) * size + cx * SCALE
                for p in range(a, a + SCALE):
                    if not wall[p]:
                        cls[p] = c
                        q.append(p)
    while q:
        p = q.popleft()
        y, x = divmod(p, size)
        for n in ((p - 1) if x else -1, (p + 1) if x + 1 < size else -1,
                  (p - size) if y else -1, (p + size) if y + 1 < size else -1):
            if n >= 0 and cls[n] == 0xFF and not wall[n]:
                cls[n] = cls[p]
                q.append(n)
    for p in range(size * size):
        if cls[p] == 0xFF and not wall[p]:
            y, x = divmod(p, size)
            cls[p] = solid(x // SCALE, W - 1 - y // SCALE)
    return wall, cls


def terrain(lv):
    """(w, h, RGBA rows) of the level's ground, north up, SCALE pixels a cell:
    the floor one colour, the rock dark, the walls the game's own map's lines
    (`ground`). Nothing of the heights and no steps: the first map shaded the
    floor by its height byte and drew a dark edge wherever it stepped, terraces
    and stairs came out as nests of lines, and its walls were the collision's
    planes cell by cell, which met ragged; a player asked for both gone
    (2026-11-09). The map view's own lines are what the game shows of the
    level, and they run whole."""
    wall, cls = ground(lv)
    size = W * SCALE
    return size, size, [WALL if wall[p] else (ROCK if cls[p] else FLOOR)
                        for p in range(size * size)]


def terrain_png(lv):
    path = os.path.join(OUT, f"terrain{TERRAIN}_{lv:02d}.png")
    with _lock:
        if not os.path.exists(path):
            import tim
            w, h, px = terrain(lv)
            os.makedirs(OUT, exist_ok=True)
            tim.write_png(path, w, h, px)
    return open(path, "rb").read()


def ground_check(out=sys.stdout, levels=range(LEVELS)):
    """The ground against the cells it comes from: of every open cell's pixels
    how many are drawn floor, of every solid cell's how many rock (walls apart)
    -- what the lines moved, which is the edges, and nothing more -- and how
    many bars of the stairs' sign were left out, over every level's picture."""
    import level_map
    import objload
    size = W * SCALE
    agree = total = hatch = pictures = 0
    for lv in levels:
        ink, _iw = map_ink(lv)
        if ink:
            pictures += 1
            hatch += len(stair_hatching(ink))
        wall, cls = ground(lv)
        grid = bytes(objload.grid_of(lv))
        for row in range(W):
            for cx in range(W):
                c = level_map.solid(grid, cx, W - 1 - row)
                for dy in range(SCALE):
                    a = (row * SCALE + dy) * size + cx * SCALE
                    for p in range(a, a + SCALE):
                        if not wall[p]:
                            total += 1
                            agree += cls[p] == c
    print(f"the map's ground over {len(levels)} levels, {pictures} of them with the game's "
          f"map picture: {agree} of {total} pixels drawn as their cell is "
          f"({100 * agree / max(total, 1):.1f}%), {hatch} pixels of stairs' hatching left out",
          file=out)
    return agree * 100 >= total * 95


# --- the things themselves: pages and models ------------------------------------------

def page_png(entry):
    """ITEM.T entry `entry` as load_entry lays it in VRAM (tools/readables.py),
    cut to what is drawn: the guide's top 0xfe x 0x50 for a thing's pages,
    the ink and a margin for the rest."""
    path = os.path.join(OUT, "page", f"{entry}.png")
    with _lock:
        if not os.path.exists(path):
            import readables
            import tim
            arc = readables.archive(6)
            if entry + 1 >= len(arc.off) or not has_page(entry):
                return None
            px = readables.page_entry(arc, entry)
            pw, ph = readables.PAGE_W, readables.PAGE_H
            if GUIDE <= entry < GUIDE_SHORT + 150:
                x0, y0, x1, y1 = 0, 0, GUIDE_W, GUIDE_H
            else:
                ink = [(i % pw, i // pw) for i, p in enumerate(px) if p[3]]
                if not ink:
                    return None
                x0 = max(0, min(x for x, _ in ink) - 2)
                y0 = max(0, min(y for _, y in ink) - 2)
                x1 = min(pw, max(x for x, _ in ink) + 3)
                y1 = min(ph, max(y for _, y in ink) + 3)
            cut = [px[y * pw + x] for y in range(y0, y1) for x in range(x0, x1)]
            os.makedirs(os.path.dirname(path), exist_ok=True)
            tim.write_png(path, x1 - x0, y1 - y0, cut)
    return open(path, "rb").read()


def vram():
    with _lock:
        if "vram" not in _cache:
            import rtim
            _cache["vram"] = bytes(rtim.level_vram(0))
        return _cache["vram"]


def tex_png(tpage, clut, semi):
    """One 4-bit page under one CLUT (tools/rtim.py page4). For a primitive
    that blends, the texels with STP set -- the only ones the PlayStation
    blends -- come out at alpha 128 whatever the page's rate (page4 at rate
    0), the rest solid, and the viewer blends the first at the group's rate."""
    path = os.path.join(OUT, "tex", f"{tpage:04x}_{clut:04x}{'_s' if semi else ''}.png")
    with _lock:
        if not os.path.exists(path):
            import rtim
            import tim
            if (tpage >> 7) & 3:
                return None                 # 8 and 16 bits a pixel: none of the things use them
            os.makedirs(os.path.dirname(path), exist_ok=True)
            tim.write_png(path, 256, 256,
                          rtim.page4(vram(), tpage & ~0x60 if semi else tpage, clut, semi))
    return open(path, "rb").read()


def item_mesh(n):
    """ITEM.T[n], the model the menus turn, as triangles for the page's viewer:
    a group per texture page, CLUT and blending, the PlayStation's Y and Z
    both turned over (a half turn, not a mirror). A primitive's colour is its
    word over 128 when textured (0x80 leaves the texel as it is) and over 255
    when not; lit primitives carry their normals and the page's light."""
    path = os.path.join(OUT, "item", f"{n}.json")
    with _lock:
        if os.path.exists(path):
            return open(path, "rb").read()
        import tmd
        _flags, objs = tmd.load("ITEM", n)
        groups = {}
        lo, hi = [1 << 30] * 3, [-(1 << 30)] * 3
        for o in objs:
            for p in o.prims:
                vs = p.verts
                if len(vs) < 3 or max(vs) >= o.nv or len(set(vs)) < 3:
                    continue
                key = (f"{p.tpage:04x}_{p.clut:04x}{'_s' if p.mode & 2 else ''}"
                       if p.tex else "")
                g = groups.setdefault(key, {"tex": key, "semi": bool(p.tex and p.mode & 2),
                                            "rate": (p.tpage >> 5) & 3 if p.tex else 0,
                                            "pos": [], "nrm": [], "uv": [], "col": []})
                rgb = p.rgb[0] if p.rgb else (128, 128, 128)
                div = 128.0 if p.tex else 255.0
                col = [round(c / div, 3) for c in rgb] + [1 if p.lit else 0]
                if p.lit and p.iip and len(p.norms) >= len(vs):
                    norms = [o.normals[i] if i < o.nn else (0, -4096, 0) for i in p.norms]
                elif p.lit and p.norms and p.norms[0] < o.nn:
                    norms = [o.normals[p.norms[0]]] * len(vs)
                else:
                    norms = [(0, -4096, 0)] * len(vs)
                for tri in ([(0, 1, 2), (1, 3, 2)] if p.quad else [(0, 1, 2)]):
                    for i in tri:
                        x, y, z = o.verts[vs[i]]
                        for a, v in enumerate((x, -y, -z)):
                            lo[a], hi[a] = min(lo[a], v), max(hi[a], v)
                        g["pos"] += [x, -y, -z]
                        nx, ny, nz = norms[i]
                        g["nrm"] += [round(nx / 4096, 3), round(-ny / 4096, 3),
                                     round(-nz / 4096, 3)]
                        u, v = p.uvs[i] if p.tex else (0, 0)
                        g["uv"] += [round(u / 256, 4), round(v / 256, 4)]
                        g["col"] += col
        body = json.dumps({"item": n, "lo": lo, "hi": hi,
                           "groups": sorted(groups.values(), key=lambda g: g["semi"])},
                          separators=(",", ":")).encode()
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as fh:
            fh.write(body)
        return body


# --- the game, live ------------------------------------------------------------------

RAM_SIZE = 0x200000
RAMDUMP = os.path.join(OUT, "ram.bin")      # emu/kfrec.lua ramdump, under ./emu/side.sh
FRESH = 3.0                                 # seconds: older, and the dump is not news
# frame_limit's first word: GAME.EXE in memory, not the shell or OPEN.EXE (kfrec.lua in_game)
IN_GAME = (0x80019614, 0x27BDFFE8)


def ram_from_dump(path=RAMDUMP):
    """RAM as far as emu/kfrec.lua's ramdump has it: its regions laid in at
    their addresses, the rest zero. bp29.lua writes it only in game frames."""
    raw = open(path, "rb").read()
    ram = bytearray(RAM_SIZE)
    off = 0
    while off + 8 <= len(raw):
        a, n = struct.unpack_from("<II", raw, off)
        off += 8
        ram[a & MASK:(a & MASK) + n] = raw[off:off + n]
        off += n
    return bytes(ram)


def emulator_ram():
    """(RAM, where from), at most once every 0.2 s: the dump bp29.lua writes
    under ./emu/side.sh while it is fresh, else the emulator's HTTP API --
    only the dump when it is there, so that whatever else answers on :8080
    is not asked twice a second. Raises with the reason when neither will do."""
    now = time.time()
    with _lock:
        got = _cache.get("ram")
        if got and now - got[0] < 0.2:
            return got[1], got[2]
    # what goes wrong is said to the page, which is the player's, in Russian
    why = []
    try:
        age = now - os.path.getmtime(RAMDUMP)
        if age < FRESH:
            ram, src = ram_from_dump(), "out/livemap/ram.bin"
        else:
            why.append(f"out/livemap/ram.bin не обновлялся {age:.0f} с "
                       "(игра в меню, на паузе или закрыта)")
            ram = None
    except OSError:
        why.append("нет out/livemap/ram.bin (его пишет bp29.lua под ./emu/side.sh)")
        ram = None
    if ram is None:
        # whatever answers on :8080 is asked once in five seconds, not twice a second
        failed = _cache.get("api_failed")
        if failed and now - failed[0] < 5:
            raise IOError("; ".join(why + [failed[1]]))
        try:
            with urllib.request.urlopen(EMU + "/cpu/ram/raw", timeout=1.5) as r:
                ram = r.read()
        except Exception as e:                 # noqa: BLE001 -- said to the page
            _cache["api_failed"] = (now, f"на {EMU} никто не отвечает ({e.__class__.__name__})")
            raise IOError("; ".join(why + [_cache["api_failed"][1]]))
        if len(ram) < RAM_SIZE:
            _cache["api_failed"] = (now, f"на :8080 отвечает не эмулятор ({len(ram)} байт "
                                         "вместо RAM) — порт занят другой программой")
            raise IOError("; ".join(why + [_cache["api_failed"][1]]))
        _cache.pop("api_failed", None)
        a, w = IN_GAME
        if struct.unpack_from("<I", ram, a & MASK)[0] != w:
            raise IOError("эмулятор отвечает, но GAME.EXE ещё не запущен")
        src = "HTTP API эмулятора"
    with _lock:
        _cache["ram"] = (now, ram, src)
    return ram, src


def objects_of(ram):
    out = []
    for k in range(OBJ_SLOTS):
        a = (OBJECT_TABLE & MASK) + OBJ_STRIDE * k
        out.append({"b0": ram[a], "op": ram[a + 4], "type": u16(ram, a + 6),
                    "state": u16(ram, a + 8),
                    "x": struct.unpack_from("<i", ram, a + 0x14)[0],
                    "y": struct.unpack_from("<i", ram, a + 0x18)[0],
                    "z": struct.unpack_from("<i", ram, a + 0x1C)[0],
                    "lock": ram[a + 0x38], "inside": u16(ram, a + 0x3A)})
    return out


def actors_of(ram):
    out = []
    for k in range(ACTOR_SLOTS):
        a = (ACTOR_TABLE & MASK) + ACTOR_STRIDE * k
        out.append({"cat": ram[a], "kind": ram[a + 2], "state": ram[a + 9],
                    "x": struct.unpack_from("<i", ram, a + 0x2C)[0],
                    "z": struct.unpack_from("<i", ram, a + 0x34)[0]})
    return out


def marker_state(m, objs, acts):
    """What has become of one marker since the level came in, or None."""
    kind = m["kind"]
    if kind == "floor":
        o = objs[m["slot"]]
        want = m["items"][0]["id"]
        return "here" if o["type"] == want else "taken" if o["type"] == GONE else "other"
    if kind == "chest":
        h, o = objs[m["slot"]], objs[m["inside"]]
        if o["type"] == GONE:
            return "taken"
        if o["type"] != m["items"][0]["id"]:
            return "other"
        return "open" if h["lock"] == OPENED else "closed"
    if kind == "container":
        h, o = objs[m["slot"]], objs[m["inside"]]
        if h["inside"] == NOTHING or o["type"] == GONE:
            return "taken"
        return "here" if o["type"] == m["items"][0]["id"] else "other"
    if kind == "save":
        return "here" if objs[m["slot"]]["type"] == m["type"] else "other"
    if kind in ("creature", "npc"):
        a = acts[m["slot"]]
        if a["cat"] == GONE:
            return "gone"
        if a["kind"] != m["entity"]:
            return "other"
        return {0: "home", 1: "up", 2: "held", 3: "dead"}.get(a["state"], "home")
    return None


def agreement(data, objs, acts):
    """How many of the reading's slots the table holds as the reading has
    them, or empty: (agree, asked). Low while a level is coming in."""
    agree = asked = 0
    for m in data["markers"]:
        st = marker_state(m, objs, acts)
        if st is None:
            continue
        asked += 1
        agree += st != "other"
    return agree, asked


def live(level_wanted=None):
    """The game as it stands: the level, the player, what has changed."""
    try:
        ram, src = emulator_ram()
    except Exception as e:                       # noqa: BLE001 -- said to the page
        return {"ok": False, "error": str(e)}
    import player
    lv = ram[LEVEL & MASK]
    px, py, pz = struct.unpack_from("<3i", ram, PLAYER_POS & MASK)
    facing = struct.unpack_from("<h", ram, PLAYER_FACING & MASK)[0] & 0xFFF
    st = player.read(ram)
    out = {"ok": True, "source": src, "level": lv if lv < LEVELS else None, "player": [px, py, pz],
           "facing": facing, "cell": [px >> 11, pz >> 11],
           "stats": {k: st[k] for k in ("level", "hp", "hp_max", "mp", "mp_max", "gold")},
           "bag": {i: ram[(INVENTORY_A & MASK) + i] + ram[(INVENTORY_B & MASK) + i]
                   for i in range(150)
                   if ram[(INVENTORY_A & MASK) + i] + ram[(INVENTORY_B & MASK) + i]},
           "states": {}, "drops": [], "actors": {}}
    if lv >= LEVELS:
        return out
    data = level_json(lv)
    objs, acts = objects_of(ram), actors_of(ram)
    agree, asked = agreement(data, objs, acts)
    out["agree"] = [agree, asked]
    if asked and agree < 0.9 * asked:
        out["settling"] = True                   # the table is not this level's yet
        return out
    for m in data["markers"]:
        s = marker_state(m, objs, acts)
        if s is not None:
            out["states"][m["id"]] = s
        if m["kind"] in ("creature", "npc"):
            a = acts[m["slot"]]
            if a["state"] == 1:
                out["actors"][m["id"]] = [a["x"], a["z"]]
    for first, why in RINGS.items():
        for k in range(first, first + 10):
            o = objs[k]
            if o["type"] == GONE:
                continue
            d = {"slot": k, "ring": why, "id": o["type"], "x": o["x"], "z": o["z"],
                 "cell": [o["x"] >> 11, o["z"] >> 11]}
            if o["type"] == GOLD_TYPE:
                d["gold"] = o["inside"]
                if d["gold"] < GOLD_MIN:
                    continue
            out["drops"].append(d)
    return out


# --- as text ---------------------------------------------------------------------

def describe(m, names):
    def it(t):
        if t.get("chosen"):
            return "the thing chosen in the conversation"
        s = names.get(t["id"], f"type {t['id']}")
        if "gold" in t:
            s = f"{t['gold']} gold" + (" (0..%d)" % t["spread"][1] if "spread" in t else "")
        if t.get("flask"):
            s = f"a crystal flask filled: {s}"
        if t.get("chance", 1.0) < 1.0:
            s += f" ({t['chance'] * 100:.1f}%)"
        return s
    things = ", ".join(it(t) for t in m.get("items", []))
    k = m["kind"]
    if k == "chest":
        lock = m.get("lock")
        how = {None: "", "sealed": ", Sealed", "spell": ", Spell is Cast",
               "event": ", locked by no key"}.get(lock, f", wants {names.get(lock, lock)}")
        return f"{m['what']} chest{how}{', trapped' if m.get('trap') else ''}: {things}"
    if k == "container":
        what = "a place to search" if m["stash"] else (m["says"] or "container")
        return f"{what}: {things}"
    if k in ("creature", "npc"):
        s = f"{'person' if k == 'npc' else 'creature'} kind {m['entity']} (category {m['cat']}, " \
            f"HP {m['hp']}, exp {m['exp']}, gold {m['gold']})"
        if things:
            s += f" leaves {things}"
        if m.get("gives"):
            s += "; gives " + ", ".join(it(t) for t in m["gives"])
        if m.get("shop"):
            s += f"; shop {m['shop']['n']}, {len(m['shop']['rows'])} things"
        if m.get("inn"):
            s += f"; the inn, {m['inn']['price']} gold"
        if m.get("sage"):
            s += "; the sage"
        return s
    if k == "save":
        return (f"save point: USE within {m['radius']} of it, facing it within "
                f"{m['facing']:#x}")
    if k == "pad":
        return f"pad to level {m['to']} cell {m['at']}" if m["to"] is not None else "pad to nowhere"
    if k == "fountain":
        return f"fountain ({m['heals']}); {things}"
    return f"{k}: {things}"


def show(lv):
    d = level_json(lv)
    names = item_names()
    print(f"level {lv}{', ' + d['name'] if d.get('name') else ''}")
    order = ("floor", "chest", "container", "creature", "npc", "save", "fountain", "pad")
    for k in order:
        ms = [m for m in d["markers"] if m["kind"] == k]
        for m in ms:
            print(f"  {k:9s} ({m['cell'][0]:2d},{m['cell'][1]:2d}) slot {m['slot']:3d}  "
                  f"{describe(m, names)}")
    for e in d["exits"]:
        print(f"  exit      ({e['cell'][0]:2d},{e['cell'][1]:2d}) {e['w']}x{e['h']} to level {e['to']}")
    for a in d["areas"]:
        if a["w"] and a["h"]:
            print(f"  area      ({a['cell'][0]:2d},{a['cell'][1]:2d}) {a['w']}x{a['h']} "
                  f"{a.get('name') or a.get('n')}")
    counts = {k: sum(1 for m in d["markers"] if m["kind"] == k) for k in order}
    print("  " + ", ".join(f"{n} {k}" for k, n in counts.items() if n))


def check(out=sys.stdout):
    """The reading of each level against every RAM snapshot that has one:
    each thing's slot holds the type the map says or none (taken), each
    chest and container still names that slot (or nothing, emptied), each
    creature's slot holds its kind or none."""
    import objload
    total = [0, 0]
    links = [0, 0]
    snaps = objload.snapshots()
    for path, lv in snaps:
        if lv >= LEVELS:
            continue
        ram = open(path, "rb").read()
        data = level_json(lv)
        objs, acts = objects_of(ram), actors_of(ram)
        agree, asked = agreement(data, objs, acts)
        total[0] += agree
        total[1] += asked
        held = 0
        heldn = 0
        for m in data["markers"]:
            if m["kind"] in ("chest", "container"):
                heldn += 1
                held += objs[m["slot"]]["inside"] in (m["inside"], NOTHING)
        links[0] += held
        links[1] += heldn
        states = {}
        for m in data["markers"]:
            s = marker_state(m, objs, acts)
            if s:
                states[s] = states.get(s, 0) + 1
        print(f"  {os.path.basename(path):12s} level {lv:2d}: {agree} of {asked} slots as read, "
              f"{held} of {heldn} chests and containers naming theirs; "
              + ", ".join(f"{v} {k}" for k, v in sorted(states.items())), file=out)
    ok = total[0] == total[1] and links[0] == links[1]
    print(f"the map's slots against {len(snaps)} snapshots: {total[0]} of {total[1]} as read, "
          f"{links[0]} of {links[1]} holders naming theirs", file=out)
    facing = facing_check(out)
    ground_ok = ground_check(out)
    return facing and ground_ok and ok


def facing_check(out=sys.stdout):
    """The way the page points the player, (-sin, cos) of player_facing,
    against every session bp29.lua recorded (out/run/): of the frames on which
    the player moved, how many moved that way, how many the opposite (walking
    back), how many a quarter turn either side (strafing) and how many none of
    those, within 7.5 degrees. The arrow is right when the first is most of
    them; turned a quarter or a half, another would be."""
    import math
    import playlog
    bins = {"forward": 0, "back": 0, "aside": 0, "other": 0}
    # a session still being recorded grows under the check: left out until it ends
    runs, busy = [], 0
    for s in playlog.sessions():
        if time.time() - os.path.getmtime(os.path.join(playlog.RUNS, s, "frames.bin")) < 60:
            busy += 1
        else:
            runs.append(s)
    for s in runs:
        fr = playlog.frames(s)
        for a, b in zip(fr, fr[1:]):
            dx, dz = b["x"] - a["x"], b["z"] - a["z"]
            if a["level"] != b["level"] or math.hypot(dx, dz) < 100:
                continue
            f = (a["facing"] & 0xFFF) * 2 * math.pi / 4096
            d = math.degrees(math.atan2(dz, dx) - math.atan2(math.cos(f), -math.sin(f)))
            d = (d + 540) % 360 - 180
            if abs(d) <= 7.5:
                bins["forward"] += 1
            elif abs(d) >= 172.5:
                bins["back"] += 1
            elif abs(abs(d) - 90) <= 7.5:
                bins["aside"] += 1
            else:
                bins["other"] += 1
    moved = sum(bins.values())
    print(f"the player's forward, (-sin, cos) of player_facing, against {len(runs)} recorded "
          f"sessions: {bins['forward']} of {moved} moving frames along it, {bins['back']} "
          f"back, {bins['aside']} aside, {bins['other']} between"
          + (f" ({busy} still being recorded, left out)" if busy else ""), file=out)
    return moved == 0 or bins["forward"] * 2 > moved


# --- the server ------------------------------------------------------------------

class Handler(http.server.BaseHTTPRequestHandler):
    def _send(self, body, ctype="application/json", code=200, cache=False):
        if body is None:
            body, ctype, code = b'{"ok":false,"error":"not found"}', "application/json", 404
        if isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "max-age=3600" if cache else "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split("?")[0]
        try:
            m = re.fullmatch(r"/level/(\d+)\.json", path)
            if path in ("/", "/index.html"):
                self._send(open(PAGE_FILE, "rb").read(), "text/html; charset=utf-8")
            elif path == "/live":
                _seen[0] = time.time()
                got = live()
                # the page this server would serve now: an open one older than
                # it reloads itself, so a map replaced under it never runs old code
                got["page"] = int(os.path.getmtime(PAGE_FILE))
                self._send(json.dumps(got))
            elif path == "/seen":
                self._send(json.dumps({"age": time.time() - _seen[0]}))
            elif path == "/names":
                self._send(json.dumps({"items": item_names(), "areas": area_names()}))
            elif path == "/levels":
                self._send(json.dumps(levels()))
            elif m and int(m.group(1)) < LEVELS:
                self._send(json.dumps(level_json(int(m.group(1)))))
            elif (m := re.fullmatch(r"/terrain/(\d+)\.png", path)) and int(m.group(1)) < LEVELS:
                self._send(terrain_png(int(m.group(1))), "image/png", cache=True)
            elif (m := re.fullmatch(r"/item/(\d+)\.json", path)) and int(m.group(1)) < 150:
                self._send(item_mesh(int(m.group(1))), cache=True)
            elif m := re.fullmatch(r"/tex/([0-9a-f]{4})_([0-9a-f]{4})(_s)?\.png", path):
                self._send(tex_png(int(m.group(1), 16), int(m.group(2), 16), bool(m.group(3))),
                           "image/png", cache=True)
            elif (m := re.fullmatch(r"/page/(\d+)\.png", path)) and 150 <= int(m.group(1)) < 970:
                self._send(page_png(int(m.group(1))), "image/png", cache=True)
            else:
                self._send(None)
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception as e:                   # noqa: BLE001 -- said to the page
            import traceback
            traceback.print_exc()
            self._send(json.dumps({"ok": False, "error": repr(e)}), code=500)

    def log_message(self, *a):
        pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


_seen = [0.0]                   # when a page last asked for /live


def pidfile(port=PORT):
    return PIDFILE if port == PORT else PIDFILE.replace(".pid", f"-{port}.pid")


def stop(port=PORT):
    """Stop the server on `port`. Its pid file holds the server's own pid,
    not the pid of whatever shell started it."""
    path = pidfile(port)
    try:
        pid = int(open(path).read().strip())
    except (OSError, ValueError):
        print("no pid file; nothing to stop")
        return
    try:
        os.kill(pid, 15)
        print(f"stopped {pid}")
    except ProcessLookupError:
        print(f"pid {pid} is not running")
    finally:
        try:
            os.remove(path)
        except OSError:
            pass


def page_seen(port):
    """Seconds since a page last asked the map on `port` for /live, or None
    when no map answers there."""
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{port}/seen", timeout=1) as r:
            return json.load(r).get("age")
    except Exception:                            # noqa: BLE001 -- none there, or not ours
        return None


def serve(port=PORT, browse=False):
    """Serve the map. One already on the port is stopped and replaced; a page
    that was following it follows this one (it asks /live twice a second and
    goes on asking), so a browser is opened only when none was."""
    os.makedirs(OUT, exist_ok=True)              # bp29.lua's ramdump writes into it
    age = page_seen(port)
    if age is not None:
        stop(port)
        if age < 5:
            browse = False
    for _ in range(50):
        try:
            srv = Server(("127.0.0.1", port), Handler)
            break
        except OSError:
            time.sleep(0.1)
    else:
        raise SystemExit(f"port {port} stays taken: python3 tools/livemap.py stop, or --port=N")
    with open(pidfile(port), "w") as fh:
        fh.write(str(os.getpid()))
    url = f"http://localhost:{port}"
    print(f"the level map on {url}   (the emulator: out/livemap/ram.bin, or {EMU})", flush=True)
    print("stop it with: python3 tools/livemap.py stop" +
          ("" if port == PORT else f" --port={port}"), flush=True)
    if browse:
        import webbrowser
        threading.Thread(target=webbrowser.open, args=(url,), daemon=True).start()
    try:
        srv.serve_forever()
    finally:
        try:
            if int(open(pidfile(port)).read().strip()) == os.getpid():
                os.remove(pidfile(port))
        except (OSError, ValueError):
            pass


def main(argv):
    port = PORT
    for a in argv:
        if a.startswith("--port="):
            port = int(a.split("=", 1)[1])
    if argv[:1] == ["stop"]:
        stop(port)
        return 0
    if argv[:1] == ["--check"]:
        return 0 if check() else 1
    if argv[:1] and argv[0].isdigit():
        show(int(argv[0]))
        return 0
    serve(port, browse="--open" in argv)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
