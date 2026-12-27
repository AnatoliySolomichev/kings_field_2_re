#!/usr/bin/env python3
"""Rebuild everything derived, in order, and say what came out.

    python3 tools/build.py            the whole pipeline
    python3 tools/build.py --quick    everything but the level geometry
    python3 tools/build.py --check    only the things that report a number
    python3 tools/build.py --changed [REF]
                                      only the checks a change since REF (HEAD:
                                      what is not committed yet) can reach, and
                                      the Godot self-test when it reaches that

`--changed` follows the names: a step runs when its script has a top-level
name the change reaches -- one that differs from REF (docstrings aside), or
reads one that does, through the tools modules it imports, at the top or
inside a function, to a fixed point; or whose text names a changed file
outside godot/ and the documents (a log, the tool that reads it). The
symbol table counts only when a name changed or went (then all of mips.py,
which nearly everything imports); portmap's step runs always; anything in
godot/, or a name of tools/level3d.py reached, brings in `level3d.py 0` and
its self-test. It is the check before a commit;
`--check`, the whole, is the check every third commit and before work is
handed over (AGENT.md, "Checking before a commit").

Nothing here is new work. It is the order the other tools have to run in, in
one place, because that order is not obvious and getting it wrong produces
output that is quietly a version behind: `tools/consts.py` reads the walk,
`tools/rdis.py`'s listings read the constants *and* the port markers, and
`PORT.md` reads the walk again. A listing regenerated before the symbol table
was reloaded carries the old names and says nothing about it.

The three numbers at the end are the ones that say whether anything is broken:

  * every logged call `tile_collision` made, reproduced;
  * every frame of the movement recording, reproduced by the GDScript copy;
  * every function in the port placed against the game -- an `@orig` that
    resolves under the symbol table's own name, or an `@port` -- and every
    address the port cites carrying its executable.

A step that cannot run -- no disc, no Godot -- says so and does not stop the
rest, because most of this works from the disc alone and some of it does not
need even that.
"""
import os
import subprocess
import sys
import time

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
EXES = ("boot", "open", "game", "end")


def _exec(args):
    """One step's process: (its return code or the error, its lines, seconds)."""
    t = time.time()
    try:
        r = subprocess.run([sys.executable] + args, cwd=ROOT,
                           capture_output=True, text=True, timeout=3600)
    except Exception as e:
        return e, [], time.time() - t
    return r.returncode, (r.stdout + r.stderr).splitlines(), time.time() - t


def _report(why, res, out=sys.stdout, keep=None, timed=False):
    """What a step said worth keeping; its lines."""
    rc, lines, dt = res
    took = f" [{dt:.0f}s]" if timed else ""
    if isinstance(rc, Exception):
        print(f"  {why}{took}: could not run -- {rc}", file=out)
        return []
    if rc != 0:
        print(f"  {why}{took}: failed", file=out)
        for line in lines[-4:]:
            print(f"      {line}", file=out)
        return lines
    shown = [x for x in lines if keep is None or any(k in x for k in keep)]
    head = f"  {why}{took}"
    if shown:
        print(f"{head}: {shown[0].strip()}", file=out)
        for line in shown[1:12]:
            print(f"      {line.strip()}", file=out)
    else:
        print(f"{head}: done in {dt:.1f}s", file=out)
    return lines


def run(args, why, out=sys.stdout, keep=None):
    """One step. Prints the lines worth keeping and returns them."""
    return _report(why, _exec(args), out, keep)


def run_all(steps, out=sys.stdout):
    """Steps that only read and report, side by side on every core; said in
    their own order, each with the seconds it took. Whether all went."""
    import concurrent.futures
    t = time.time()
    with concurrent.futures.ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        futs = [pool.submit(_exec, args) for args, _why, _keep in steps]
        res = [f.result() for f in futs]
    good = True
    for (args, why, keep), r in zip(steps, res):
        _report(why, r, out, keep, timed=True)
        good = good and r[0] == 0
    print(f"  -- {len(steps)} steps side by side in {time.time() - t:.0f}s", file=out)
    return good


# --- --changed: the steps a change can reach -------------------------------
#
# By name, not by module: tools/level3d.py is imported by 39 modules for a
# helper or two, and an edit to one of its exports reaches none of them. A
# module's top-level names -- each def, class and assignment, and its other
# statements as "<module>" -- are compared with what they were at the
# reference (ast, without docstrings, so a rewritten comment or docstring is
# no change); a name is reached when it changed, or reads a name reached --
# `mod.name` of a tools module it imports, a name `from mod import` gave
# it, or one of its own module's -- and a step runs when its script has a
# name reached.

ALWAYS = ("tools/portmap.py",)          # a few seconds, and every marker in it
SYMBOLS = "data/symbols.json"
MODULE = "<module>"
MAIN = "<main>"


def changed_files(since="HEAD"):
    """The files that differ from `since` -- HEAD by default: what is not
    committed yet -- and the untracked ones."""
    names = set()
    for args in (["git", "diff", "--name-only", since],
                 ["git", "ls-files", "--others", "--exclude-standard"]):
        r = subprocess.run(args, cwd=ROOT, capture_output=True, text=True)
        names.update(x for x in r.stdout.splitlines() if x.strip())
    return names


def _bare(node):
    """A node with the docstrings of it and of what it holds taken out."""
    import ast
    import copy
    node = copy.deepcopy(node)
    for n in ast.walk(node):
        body = getattr(n, "body", None)
        if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef, ast.Module)) \
                and body and isinstance(body[0], ast.Expr) \
                and isinstance(getattr(body[0], "value", None), ast.Constant) \
                and isinstance(body[0].value.value, str):
            n.body = body[1:] or [ast.Pass()]
    return ast.dump(node, include_attributes=False)


def _top(tree):
    """[(name, node)] for a module's top-level statements."""
    import ast
    out = []
    for i, node in enumerate(tree.body):
        if i == 0 and isinstance(node, ast.Expr) and isinstance(node.value, ast.Constant) \
                and isinstance(node.value.value, str):
            continue                    # the module's docstring
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            out.append((node.name, node))
            continue
        targets = []
        if isinstance(node, ast.Assign):
            for t in node.targets:
                targets += [e.id for e in ast.walk(t) if isinstance(e, ast.Name)]
        elif isinstance(node, (ast.AnnAssign, ast.AugAssign)) and isinstance(node.target, ast.Name):
            targets = [node.target.id]
        if targets:
            for t in targets:
                out.append((t, node))
        elif _is_main(node):
            out.append((MAIN, node))    # runs only as the script, not on import
        else:
            out.append((MODULE, node))
    return out


def _is_main(node):
    """`if __name__ == "__main__":`"""
    import ast
    return isinstance(node, ast.If) and isinstance(node.test, ast.Compare) \
        and isinstance(node.test.left, ast.Name) and node.test.left.id == "__name__"


def _parse(src):
    import ast
    try:
        return ast.parse(src)
    except SyntaxError:
        return None


def module_names(src):
    """name -> its bare text (several statements of one name joined)."""
    tree = _parse(src)
    if tree is None:
        return None
    out = {}
    for name, node in _top(tree):
        out[name] = out.get(name, "") + _bare(node)
    return out


def _tools():
    tools = os.path.join(ROOT, "tools")
    return {f[:-3] for f in os.listdir(tools) if f.endswith(".py")}


def _source(mod, since=None):
    if since is None:
        path = os.path.join(ROOT, "tools", mod + ".py")
        return open(path, encoding="utf-8", errors="replace").read() if os.path.exists(path) else None
    r = subprocess.run(["git", "show", f"{since}:tools/{mod}.py"], cwd=ROOT,
                       capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else None


def references(mod, src, mods):
    """name -> {(module, name)} it reads: `m.x` of a tools module m it
    imports (under any alias), a name `from m import` gave it, one of its
    own; None where the source does not parse."""
    import ast
    tree = _parse(src)
    if tree is None:
        return None
    alias, given = {}, {}
    for n in ast.walk(tree):
        if isinstance(n, ast.Import):
            for a in n.names:
                base = a.name.split(".")[0]
                if base in mods:
                    alias[a.asname or base] = base
        elif isinstance(n, ast.ImportFrom) and n.module and n.module.split(".")[0] in mods:
            for a in n.names:
                given[a.asname or a.name] = (n.module.split(".")[0], a.name)
    own = {name for name, _n in _top(tree)}
    out = {}
    for name, node in _top(tree):
        refs = out.setdefault(name, set())
        for n in ast.walk(node):
            if isinstance(n, ast.Attribute) and isinstance(n.value, ast.Name) \
                    and n.value.id in alias:
                refs.add((alias[n.value.id], n.attr))
            elif isinstance(n, ast.Name):
                if n.id in given:
                    refs.add(given[n.id])
                elif n.id in own and n.id != name:
                    refs.add((mod, n.id))
        if name != MAIN:
            refs.add((mod, MODULE))     # what the module does as it is imported
    return out


def renamed(since="HEAD"):
    """Whether the symbol table names an address otherwise than at `since`,
    or no longer names it: what a tool that finds a routine by its name
    would feel. Names added and evidence rewritten are not."""
    import json
    r = subprocess.run(["git", "show", f"{since}:{SYMBOLS}"], cwd=ROOT,
                       capture_output=True, text=True)
    if r.returncode != 0:
        return True
    old = json.loads(r.stdout)
    new = json.load(open(os.path.join(ROOT, SYMBOLS), encoding="utf-8"))
    for k, v in old.items():
        if isinstance(v, dict) and "name" in v:
            w = new.get(k)
            if not isinstance(w, dict) or w.get("name") != v["name"]:
                return True
    return False


def reached(files, since="HEAD"):
    """{(module, name)} the change reaches. A changed tools module's names
    that differ from `since` (all of them when either side does not parse);
    the symbol table only when a name changed or went, and then all of
    mips.py; any other file outside godot/ and the documents, the names whose
    text names it. Then through the references, to a fixed point."""
    mods = _tools()
    srcs = {m: _source(m) for m in mods}
    hit = set()
    others = []
    for f in files:
        if f.startswith("tools/") and f.endswith(".py"):
            m = os.path.basename(f)[:-3]
            new, old = srcs.get(m), _source(m, since)
            a = module_names(new) if new else None
            b = module_names(old) if old else None
            if a is None or b is None:
                hit.update((m, n) for n in (a or b or {MODULE: ""}))
                continue
            hit.update((m, n) for n in set(a) | set(b) if a.get(n) != b.get(n))
        elif f == SYMBOLS:
            if renamed(since):
                hit.update(("mips", n) for n in (module_names(srcs["mips"]) or {MODULE: ""}))
        elif f == "data/progress.json":
            continue                    # portmap's own record
        elif not f.startswith("godot/") and not f.endswith(".md"):
            others.append(os.path.basename(f))
    refs = {}
    for m in mods:
        r = references(m, srcs[m], mods) if srcs[m] else None
        refs[m] = r or {MODULE: {(m, MODULE)}}
        if others and srcs[m]:
            tree = _parse(srcs[m])
            if tree is not None:
                import ast
                for name, node in _top(tree):
                    text = ast.get_source_segment(srcs[m], node) or ""
                    if any(o in text for o in others):
                        hit.add((m, name))
    grew = True
    while grew:
        grew = False
        for m, names in refs.items():
            for name, rs in names.items():
                if (m, name) not in hit and rs & hit:
                    hit.add((m, name))
                    grew = True
    return hit


def select(steps, files, since="HEAD"):
    """The steps whose script has a name the change reaches, portmap's
    always; and whether the Godot self-test is reached -- godot/, or a name
    of tools/level3d.py, whose exports the self-test reads."""
    hit = reached(files, since)
    touched = {m for m, _n in hit}
    chosen = [s for s in steps if s[0][0] in ALWAYS
              or os.path.basename(s[0][0])[:-3] in touched]
    godot = any(f.startswith("godot/") for f in files) or "level3d" in touched
    return chosen, godot, touched


def effect_parts():
    """tools/effects.py's checks by name (--parts), or the whole as one."""
    rc, lines, _dt = _exec(["tools/effects.py", "--parts"])
    return lines[-1].split() if rc == 0 and lines else None


# The window itself, over the level the Godot step has just built.
PICTURES = (["tools/picture.py", "0", "--count", "6", "--seed", "61", "-j", "3", "--hold", "40"],
            "the port's window beside the frame the game's own code draws",
            ["the port's picture beside", "cells past 24", "no picture", "first difference"])


def recorded(*args):
    """The port gone on with from the keyframes of the recorded playthroughs."""
    return (["tools/recorded.py", "--port", *args], "the port beside the recorded playthroughs, gone on with by the game's own code",
            ["recorded:", "left out", " x ", "came to nothing"])


def lived(*args):
    """The port playing the same by itself, on the words of the pad alone."""
    return (["tools/recorded.py", "--live", *args], "the port playing the recorded playthroughs by itself",
            ["recorded:", "by itself:", "left out", " x ", "came to nothing"])


def main(quick=False, only_check=False, since=None):
    print("Walking the four executables")
    if not only_check:
        for e in EXES:
            run(["tools/rdis.py", e, "--build"], e, keep=["routines"])

        print("\nNumbers, and the documents that index them")
        run(["tools/consts.py", "--build"], "the cross reference",
            keep=["distinct"])
        run(["tools/consts.py", "--doc"], "CONSTANTS.md", keep=["wrote"])

        print("\nListings, profiles and the call graph")
        for e in EXES:
            run(["tools/rdis.py", e, "--listing"], f"{e} listings",
                keep=["wrote"])
            run(["tools/rdis.py", e, "--graph"], f"{e} call graph",
                keep=["wrote"])
            run(["tools/rdis.py", e, "--describe"], f"{e} profiles",
                keep=["wrote"])
            run(["tools/pseudo.py", e, "--all"], f"{e} pseudocode",
                keep=["wrote"])

        print("\nThe strings that are not pictures")
        run(["tools/strings.py"], "the three tables", keep=["=== "])

        print("\nWhere each routine belongs")
        run(["tools/subsys.py", "--doc"], "MAP.md", keep=["wrote"])

        print("\nThe disc's own layout")
        run(["tools/fdat.py", "--doc"], "FDAT.md", keep=["wrote"])

        print("\nWhat an object does")
        run(["tools/objops.py", "--doc"], "OBJECTS.md", keep=["wrote"])

        print("\nThe port, against the game")
        run(["tools/portmap.py", "--doc"], "PORT.md", keep=["wrote", "progress", "recorded"])

    print("\nWhat has to still be true")
    steps = []
    steps.append((["tools/collision.py"], "the collision, against the game's own answers",
        ["reproduced"]))
    steps.append((["tools/levelup.py"], "the level table, against the snapshots",
        ["snapshots match", "snapshots have unlocked", "excellector's word"]))
    steps.append((["tools/levelup.py", "--game"],
        "award_exp and the excellector's growth, against the game's own over every level",
        ["award_exp, against", "levels taken", "model "]))
    steps.append((["tools/movement.py", "bp15"], "the movement, against the watchpoint",
        ["of 48", "of 15"]))
    steps.append((["tools/escript.py", "check"], "the conversations, against what was played",
        ["reproduced"]))
    steps.append((["tools/equip.py", "--check", "out/ram.bin"],
        "the equipment tables, against a RAM snapshot",
        ["match RAM", "reproduced", "player_recalc_stats over"]))
    steps.append((["tools/actors.py", "0", "--check"],
        "the creatures of level 0, against a RAM snapshot",
        ["of 200", "match", "slots", "categories differ"]))
    steps.append((["tools/levelmap.py", "--check"],
        "the level maps, against the floor they should cover",
        ["open cells covered"]))
    steps.append((["tools/mapview.py"],
        "the fairy's map view, the papers' and Ichrius' key's, the game's own over menu1",
        ["first frames", "runs", "no menu1"]))
    steps.append((["tools/cardq.py"],
        "the card's question, the game's own card_format_question over menu1",
        ["frames caught", "no menu1"]))
    steps.append((["tools/sage.py"],
        "the sage's choice, the game's own sage_choose over menu1",
        ["frames caught", "no menu1"]))
    steps.append((["tools/records.py"],
        "status/records' CONVERSATION, the game's own text_pager over menu1",
        ["frames caught", "no menu1"]))
    steps.append((["tools/smith.py"],
        "level 3's smith's choice, the game's own smith_choose over menu1",
        ["frames caught", "no menu1"]))
    steps.append((["tools/pausescreen.py"],
        "the PAUSE screen, the game's own sub_8001a634 over menu1",
        ["frames caught", "no menu1"]))
    steps.append((["tools/modelbank.py", "--check"],
        "the resident model bank, against a RAM snapshot",
        ["model pointers"]))
    steps.append((["tools/vab.py", "--check"],
        "the sound banks and sequences, against the disc",
        ["the banks:", "the programs:", "the samples:", "the sequences:", "the checksum:",
         "the level blocks:"]))
    steps.append((["tools/lighting.py", "--light"],
        "the light a model is drawn with, against the game's own draw_model_plain",
        ["the light a model is drawn with, against", "first difference"]))
    steps.append((["tools/lighting.py", "--objects"],
        "the light an object is drawn with, against the game's own render_walk object loop",
        ["the light an object is drawn with, against", "first difference"]))
    steps.append((["tools/lighting.py", "--faces"],
        "the colour of every corner of a model's faces, against the game's own model_prims",
        ["the colour of every corner", "first difference"]))
    steps.append((["tools/picture.py", "--ready"],
        "the models as the game makes them ready, against its own model_install",
        ["the models as the game", "first difference"]))
    steps.append((["tools/lighting.py", "--tiles"],
        "the colour of every corner of a tile, the fog in it, against the game's own draw_tile",
        ["the tiles' corners", "first difference"]))
    steps.append((["tools/lighting.py", "--sky"],
        "the sky's colours, against the game's own draw_model_at_eye",
        ["the sky's corners", "first difference"]))
    steps.append((["tools/worlddraw.py", "--check"],
        "the game's own drawing of the world by tools/mipsrun.py, against the packets the console sent",
        ["the terrain, the panel and the compass", "the whole of a frame"]))
    steps.append((["tools/view.py", "--check"],
        "which cells are seen, against the game's own view_table_build",
        ["view_table_build, against"]))
    steps.append((["tools/view.py", "--walk"],
        "what render_walk asks of the view, against the game's own creature, effects and object loops",
        ["render_walk's creature and effects loops", "render_walk's object loop", "first difference"]))
    steps.append((["tools/ambient.py", "--check"],
        "the sounds of a place, against the game's own stretch of render_walk",
        ["the zones' sounds, against", "first difference"]))
    steps.append((["tools/posecache.py", "--check"],
        "which models are posed, the game's own twelve slots",
        ["the twelve poses", "first difference"]))
    steps.append((["tools/models.py", "--check"],
        "which models are in memory, the game's own models_keep over its own heap",
        ["models_keep over a heap", "first difference"]))
    steps.append((["tools/banks.py", "--check"],
        "the creatures' sound banks, against the game's own sound_banks_keep",
        ["sound_banks_keep, against", "first difference"]))
    steps.append((["tools/props.py", "--check"],
        "the level's own props, against a RAM snapshot and render_walk's own loop",
        ["fields of", "props loop", "first difference"]))
    steps.append((["tools/levelstate.py", "--check"],
        "the saved level record, against what was played and the game's own two routines",
        ["decode exactly", "level_state_write, the game's", "apply_level_state, the game's",
              "differ", "part at"]))
    steps.append((["tools/memcard.py", "--check"],
        "the saves on the memory card, against the game's own restore and serialise",
        ["saves on the cards", "bytes written where", "bytes as this table"]))
    steps.append((["tools/objcoll.py", "--check"],
        "the object collision, against what was played",
        ["recorded touches"]))
    steps.append((["tools/lighting.py", "--check"],
        "the lighting table, against every snapshot with a level",
        ["over every snapshot"]))
    steps.append((["tools/rtim.py", "--check"],
        "the video memory, against every snapshot with a level, and what the title left in it",
        ["over every snapshot", "only the title wrote"]))
    steps.append((["tools/hud.py", "--check"],
        "the panel's sprite table, against every snapshot's RAM",
        ["fields of the live sprite table"]))
    steps.append((["tools/ai.py", "--check"],
        "the creatures' behaviours, against every snapshot's RAM",
        ["bytes of the kinds", "runs of one behaviour", "creature frames exact",
              "the hold (+0x28 bit 0x800)", "actor_start_anim's +2", "actor_behaviour, against",
              "actor_pick, against", "actor_tick's arms, against", "actor_tick's tail",
              "actor_move_vertical, against"]))
    steps.append((["tools/doors.py", "--check"],
        "the doors, the gates and the hidden wall, against what was played and the game's code",
        ["steps of a moving door", "steps of a lift door", "more at 0x14",
              "doorway answers", "no out/lua_bp27", "steps of a gate", "no gate lines",
              "game's own gate arm", "game's own hidden-wall arm",
              "double-door arms"]))
    steps.append((["tools/crossing.py", "--check"],
        "the crossings between levels, against what was played",
        ["crossings the model makes", "routines object_trigger"]))
    steps.append((["tools/mipsfast.py"],
        "the machine's stretches, against its own step",
        ["random stretches", "differs"]))
    steps.append((["tools/mipsrun.py", "--check"],
        "the game's own code, run over a snapshot",
        ["exactly", "NOT"]))
    steps.append((["tools/ui.py", "--check"],
        "the menus' drawing, against the menu snapshots' frames",
        ["primitive for primitive", "press by press"]))
    steps.append((["tools/talk.py", "--check"],
        "the conversations a USE at a time, against what was played",
        ["recorded conversations", "calls bp21 caught"]))
    steps.append((["tools/chests.py", "--check"],
        "the chests' lids, the drops and the pedestals, against every snapshot",
        ["opened lids", "things lying", "Silviera's key", "pedestal lines",
              "game's own pedestal arm"]))
    steps.append((["tools/useitem.py", "--check"],
        "a thing used and the warp, against the game's own use_item and warp_to",
        ["use_item, against", "  level ", "the statues of block 6", "own entry 2, against",
         "object_signal, against",
         "the warp, against", "  record "]))
    steps.append((["tools/hooks.py", "--check"],
        "what a conversation's 0xf4 runs, against every level's own entry 4",
        ["entry 4, against", ": model "]))
    steps.append((["tools/levelin.py", "--check"],
        "what a level does as it comes in, against every level's own entry 5 and the snapshots",
        ["entry 5, against", ": model ", "] differ", "own entry 18"]))
    steps.append((["tools/triggers.py", "--check"],
        "the trigger rectangles, against the game's own opcode 0xe1 and every level's entry 3",
        ["opcode 0xe1 and entry 3, against", ": calls:", "(actor", "(object", "(flag"]))
    steps.append((["tools/ticks.py", "--check"],
        "what a level does every frame, against every level's own entry 1 and GAME.EXE's level_overlay_tick",
        ["entry 1, against", "level_overlay_tick whole", ": rolls", "(actor", "(object", "(flag"]))
    steps.append((["tools/barrels.py", "--check"],
        "what a barrel, a body or a grave gives, against every level's own entry 0",
        ["entry 0, against", "  level "]))
    steps.append((["tools/fountains.py", "--check"],
        "the fountains, against the game's own object_interact",
        ["the fountains, against", "  level "]))
    steps.append((["tools/deaths.py", "--check"],
        "what a level does when a creature dies, against every level's own entry 19",
        ["entry 19, against", "first difference"]))
    steps.append((["tools/scenes.py", "--check"],
        "the scenes, against the game's own cutscene_step, opcode 0xe4 and every level's entries 10 and 7",
        ["cutscene_step, the game's", "opcode 0xe4, the game's", "entry 10, against", "entry 7, against",
         "  "]))
    steps.append((["tools/traps.py", "--check"],
        "the traps, against the game's own opcodes 0x51, 0x52, 0x55, 0x5a and 0x32 and model_vertex",
        ["game's own arms", "first difference"]))
    steps.append((["tools/warps.py", "--check"],
        "the pads and the endless plain, against the game's own opcodes 0xeb and 0xea",
        ["game's own arm", "first difference"]))
    steps.append((["tools/levers.py", "--check"],
        "the levers, the trees and the slabs, against the game's own opcodes 0x53, 0x56 and 0x58",
        ["game's own arms", "first difference"]))
    steps.append((["tools/teleports.py", "--check"],
        "level 7's teleports, against the game's own opcode 0xe8, object_use_state and the overlay's entry 9",
        ["opcode 0xe8, the game's", "level 7's pedestal", "  "]))
    steps.append((["tools/title.py", "--check"],
        "the title's menu, against OPEN.EXE's own title_layer_c and title_confirm_fade, its menu, its sounds and open_main whole",
        ["open_main whole", "card_probe and card_list_saves", "title_layer_c, OPEN.EXE's own", "title_confirm_fade, OPEN.EXE's own",
         "title_layer_a and title_layer_b, OPEN.EXE's own", "title_menu, OPEN.EXE's own",
         "play_sound, OPEN.EXE's own", "the menu's bank", "the movies' picture",
         "first difference"]))
    steps.append((["tools/ending.py", "--check"],
        "the ending, against END.EXE's own end_main, end_movie_rect and end_play_movie",
        ["end_main, the game's", "end_movie_rect, the game's", "end_play_movie, the game's",
         "first difference", "END.EXE, against"]))
    steps.append((["tools/lake.py", "--check"],
        "level 2's lake, against the game's own opcode 0x5f and the level's entry 9",
        ["opcode 0x5f and level 2's entry 9, against", "stamps laid", "  level "]))
    steps.append((["tools/givetake.py", "--check"],
        "a thing into the pack and out, against the game's own give_item, take_item and every level's entries 6 and 11",
        ["give_item and take_item, against", ": model "]))
    steps.append((["tools/seals.py", "--check"],
        "what Orladin's key opens, against the game's own arms",
        ["the seals", "Orladin's pedestals"]))
    steps.append((["tools/livemap.py", "--check"],
        "the level map's slots against every snapshot, its arrow against every session, its ground against the cells",
        ["the map's slots", "the player's forward", "the map's ground"]))
    steps.append((["tools/fade.py", "--check"],
        "the screen's fade, against the game's own screen_fade, its quad and fade_frames",
        ["screen_fade_draw's quad", "fade_frames, the game's", "its texture", "the planes' tints",
         "the tints' texels", "first difference"]))
    steps.append((["tools/sound.py", "--check"],
        "the sound calls, against the game's own sound_play and its callers",
        ["the record table", "the sound calls, GAME.EXE's", "first difference"]))
    steps.append((["tools/libsnd.py", "--check"],
        "libsnd's voices, against the library's own SsUtKeyOn, its tick, the open banks and the sequences",
        ["SsUtKeyOn, the library's", "the voices' tick", "the banks open", "SsSeqOpen, the library's",
         "the sequences played", "_SsVmKeyOn and _SsVmKeyOff, the library's",
         "0x8006d770, 0x8006d554 and 0x8006d2bc", "snd_tick whole", "first difference"]))
    steps.append((["tools/weapon.py", "--check"],
        "the creatures' HP and the player's weapon, against snapshots and bp25",
        ["awake creatures", "frames of the weapon", "blows landed", "the weapons' magic",
         "idle frame"]))
    steps.append((["tools/anim.py", "--check"],
        "the creatures' animation, against every snapshot's actor caches, and model_vertex, the game's own",
        ["caches hold", "last drawn", "model_vertex, the game's own", "first difference"]))
    fx_keep = ["frames of a spore", "strikes a frame after", "effect_aim, the game's",
               "effect_spawn and effect_driver, the game's",
               "the healing and protecting spells' effects", "the fire ball",
               "end to end, the game's own collide_query",
               "the game's own effect_spawn and effect_driver over the",
               "actor_animation_effects, the game's own", "not in the machine"]
    names = effect_parts()
    if names:
        for name in names:
            steps.append((["tools/effects.py", "--part", name],
                          f"the effects ({name}), against what was played and the game's own code",
                          fx_keep))
    else:
        steps.append((["tools/effects.py", "--check"],
                      "the effects, against what was played and the game's own code", fx_keep))
    steps.append((["tools/status.py", "--check"],
        "what a hit leaves behind, against the game's own player_take_hit and sub_80030e14",
        ["player_take_hit:", "sub_80030e14:", "first difference"]))
    steps.append((["tools/magic.py", "--check"],
        "casting, against the game's own cast_spell, player_action, player_turn and the controller's end",
        ["casting, against", "attacking arms", "square button", "first difference"]))
    steps.append((["tools/magic.py", "--whole"],
        "player_action and player_turn whole, against the game's own",
        ["player_action's table", "player_action whole", "player_turn whole", "first difference"]))
    steps.append((["tools/worn.py", "--check"],
        "what is held or worn, against the game's own last stretch of player_controller",
        ["record pointers", "the stretch against", "of them:", "first difference"]))
    steps.append((["tools/hit.py", "--check"],
        "a creature's hit, against the game's own actor_take_hit",
        ["actor_take_hit, against", "first difference"]))
    steps.append((["tools/knock.py", "--check"],
        "the knock-back, against what was played",
        ["knock-backs", "landings", "frames of a knock-back",
              "player_velocity what", "pushes predicted"]))
    steps.append((["tools/against.py"],
        "the routines the port is held to byte for byte: the game's own over their cases",
        ["cases over the snapshots", "Traceback"]))
    steps.append((["tools/playframe.py"],
        "the player's whole frame, the game's own player_controller over a scripted pad",
        ["sequences of the game's own", "Traceback"]))
    steps.append((["tools/actorframe.py"],
        "the creatures' whole frame, the game's own actor_tick_driver about a walking player",
        ["sequences of the game's own", "Traceback"]))
    steps.append((["tools/objectframe.py"],
        "the objects' whole frame, the game's own object_interpreter over a level's table",
        ["sequences of the game's own", "Traceback"]))
    steps.append((["tools/worldframe.py"],
        "the world's whole frame, the game's own main loop over a scripted pad",
        ["sequences of the game's own", "Traceback"]))
    steps.append((["tools/knock.py", "--game"],
        "what a hit does to the player, against the game's own apply_damage and the three it calls",
        ["what a hit does to the player, against", "first difference"]))
    steps.append((["tools/menumodel.py"],
        "the menus' turning model, against the buffers the console drew",
        ["the turning model,", "first difference"]))
    steps.append((["tools/compass.py", "--check"],
        "the compass's records, against every snapshot's RAM",
        ["switches, pitches"]))
    steps.append((["tools/objload.py", "--table"],
        "the whole object table, against the game's own load_object_placement",
        ["the whole object table, against", "first difference"]))
    steps.append((["tools/objload.py", "--check"],
        "the object loader, against every snapshot with a level and the game's own",
        ["over every snapshot", "load_object_placement leaves them", "differs:"]))
    steps.append((["tools/objops.py", "--types"],
        "the object type table, against a RAM snapshot",
        ["of 7968", "rows"]))
    steps.append((["tools/quest.py", "--check"],
        "the conversation hooks, two readings of the same table",
        ["agree"]))
    steps.append((["tools/pseudo.py", "--check"],
        "the pseudocode, against the instructions it is read from",
        ["every block's statements", "differs"]))
    steps.append((["tools/portmap.py"], "the port, function by function, against the game",
        ["functions in", "markers,", "every function", "problems", "godot/", "progress"]))
    if since is not None:
        files = changed_files(since)
        every = len(steps)
        steps, godot, mods = select(steps, files, since)
        print(f"  -- changed since {since}: {len(files)} files, reaching "
              f"{', '.join(sorted(mods)) or 'no tool'}; {len(steps)} of {every} steps"
              f"{', and the Godot self-test' if godot else ''}")
        if godot:                       # side by side with the rest: it writes only out/godot
            steps.append((["tools/level3d.py", "0"], "the Godot project of level 0 and its self-test",
                          ["godot loads", "disagree", "problems", "FAIL", "first difference"]))
        good = run_all(steps)
        after = [PICTURES] * godot + [recorded("--sample", "5", "--frames", "100")] * (godot or "recorded" in mods)
        good = (not after or run_all(after)) and good            # over the project just built
        return (not after[1:] or run_all([lived("--sample", "5", "--frames", "100")])) and good      # over what that has just made
    good = run_all(steps)
    if not quick and not only_check:
        print("\nThe Godot build")
        run(["tools/level3d.py", "0"], "level 0",
            keep=["godot loads", "movement:", "levels:", "problems"])
        good = run_all([PICTURES]) and good
    if not quick:
        good = run_all([recorded()]) and good
        good = run_all([lived()]) and good
    return good


if __name__ == "__main__":
    a = sys.argv[1:]
    since = None
    if "--changed" in a:
        i = a.index("--changed")
        since = a[i + 1] if i + 1 < len(a) and not a[i + 1].startswith("--") else "HEAD"
    sys.exit(0 if main(quick="--quick" in a, only_check="--check" in a or since is not None,
                       since=since) else 1)
