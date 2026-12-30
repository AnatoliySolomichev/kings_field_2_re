# The tools

Everything here runs from the project root, as `python3 tools/<name>.py`. The
findings they produced are in [FORMATS.md](FORMATS.md); what is still open is in
[BACKLOG.md](BACKLOG.md); names for the addresses are in `data/symbols.json`;
how to work on this without repeating its mistakes is in [AGENT.md](AGENT.md).

Two things they need, neither of which is in the repository:

* **`extract/`** — the disc, unpacked. Everything that reads the game's data
  starts there.
* **`out/`** — where derived files go: RAM snapshots, decoded text, rendered
  maps, caches. All of it regenerates.

Anything marked **live** needs the emulator running; everything else works from
the disc alone.

---

## Start here

| Want to | Run |
| --- | --- |
| Rebuild everything derived, in order | `tools/build.py` |
| Check what a change can reach, before a commit | `tools/build.py --changed` (the whole: `--check`; AGENT.md, "Checking before a commit") |
| See what an address is | `tools/syms.py 0x8005d7bc` |
| Read what a sign in the world says | `tools/readables.py` |
| Read a level's entity scripts | `tools/escript.py 0` |
| See who wants which item | `tools/overlay.py` |
| Check an archive is intact | `tools/tsum.py extract/CD/COM/*.T` |
| See every thing to be had on a level, and the game on it | `./emu/side.sh`, or `tools/livemap.py` alone |
| Follow the boot chain from the entry point | `tools/rdis.py open --tree entry -d 3` |
| Read a routine, annotated | `tools/rdis.py game 0x8002ed60` |
| Find out what a number means | `tools/consts.py 0x800` |
| See what the opening plays | `tools/str.py list` |

---

## Rebuilding all of it

**`build.py`** — the whole pipeline, in the order it has to run.

```
python3 tools/build.py            everything
python3 tools/build.py --quick    everything but the level geometry
python3 tools/build.py --check    only the steps that report a number
```

Nothing in it is new work; the point is the *order*, which is not obvious and
which produces output that is quietly a version behind when it is got wrong.
`consts.py` reads the walk, `rdis.py`'s listings read the constants and the
port markers, and `PORT.md` reads the walk again — so a listing regenerated
before the symbol table was reloaded carries the old names and says nothing
about it.

It ends with the numbers that say whether anything is broken: every logged
`tile_collision` call reproduced, every level in the table matching the
snapshots, every frame of the movement recording reproduced, and every marker
in the port resolving. A step that cannot run — no disc, no Godot — says so and
does not stop the rest.

Those checks only read and report, so they run side by side on every core and
are said in their own order, each with the seconds it took; `tools/effects.py`
goes as its parts (`--parts` names them, `--part NAME` runs one: the spores,
`effect_aim`, the machine, the healing spells, the fire ball twice, and each
attacking spell sent at the creatures). The whole `--check` takes about five
minutes where one after another it took twenty-five, walwind's end to end the
longest. A failed step makes it exit 1.

## Naming things

**`syms.py`** — the address book. `data/symbols.json` holds a name, a kind and
*the evidence* for every address we have pinned down, and this reads it.

```
python3 tools/syms.py                  every name we have
python3 tools/syms.py 0x8005d7bc       one address, with why we believe it
python3 tools/syms.py open 0x80011e14  the same, in OPEN.EXE's own table
some_command | python3 tools/syms.py - annotate any output that contains addresses
```

There are four tables, because three of the executables load at `0x80011000`
and an address is meaningless without saying which one: `data/symbols.json` is
`GAME.EXE`'s and is what a bare address means, and `symbols_open.json`,
`symbols_boot.json` and `symbols_end.json` are the others.

It will say `use_item+0x8c8` for an address inside a routine whose size we
recorded, and plain hex otherwise — deliberately, because guessing "nearest
name above" once labelled two unrelated functions as offsets into their
neighbours, and that reads as a fact.

## The disc

**`psxiso.py`** — the ISO. Lists and extracts.

**`tarc.py`** — the `.T` archives: `python3 tools/tarc.py extract/CD/COM/*.T`
prints entry counts and checks each file's offset table adds up.

**`tsum.py`** — the checksum on every entry inside a `.T`. Matters because the
game refuses an entry whose checksum is wrong, which is what makes editing text
freeze it. `stamp()` recomputes the word after an edit.

```
python3 tools/tsum.py extract/CD/COM/*.T
```

**`tim.py`** — PlayStation TIM images, in and out.

## Text

**`strings.py`** — the strings that are *not* pictures.

```
python3 tools/strings.py            the three tables, decoded
python3 tools/strings.py --scan     look for more of them
python3 tools/strings.py --godot    write them out for the port
```

`0x8007f530` is **191 rows of 24 bytes** in the plainest encoding there is —
`a` is 0, `z` is 25, `0x7f` a space, `0xff` the end, with an apostrophe and a
hyphen the only punctuation — and the rows are three things one after another:
the memory card's ten messages, the **150 item names**, and the **31 spell
names**. All 191 decode without one unknown code.

The spell names land exactly where the spell subsystem needed them:
`spell_table` is 24-byte records whose `+0x16` is the MP cost, `skill_unlock`
sets a record's `+0` when a skill crosses a threshold, and there are 31 of them
— *fire ball, meteor, lightning bolt, missile shield, blessings*.

Everything else the player reads **is** a picture, and the rest of this section
is about those.

No string in this game is ASCII *except that table*; the rest is pre-rendered
images.

**`dump_text.py`**, **`ocr.py`** — the fixed-grid dialogue face. **`propfont.py`**
and **`propocr.py`** — the proportional face used on signs and item names.
**`glyphs.py`**, **`textgrid.py`**, **`align.py`**, **`cluster.py`**, **`round2.py`**
are the steps that built and grew the glyph templates.

The result lands in `out/text.pkl`, which most other tools read to put English
words beside what they find.

**`build_atlas.py`** — every decoded image on one browsable page.

## Levels

**`fdat.py`** — `FDAT.T` entry by entry and block by block.

```
python3 tools/fdat.py              every entry, with its blocks
python3 tools/fdat.py 97           one entry in full
python3 tools/fdat.py --shape      the entries grouped by what they look like
python3 tools/fdat.py --doc        regenerate FDAT.md
```

Every entry is a **chain of length-prefixed blocks** — a `u32` of length, that
many bytes, then the next. `placement.py` has read the level entries that way
since the object placement was found; pointing the same reader at all 132 is
what turned up the object type table, and `--shape` is why it is worth doing:
**all 28 of the `3n + 1` entries have exactly the same six blocks**, and a
format that holds 28 times is a format rather than a reading.

```
3n + 0   64000, then one block whose length differs by level
           the grid, then the tile shape programs
3n + 1   12992, 3200, 768, 8400, 2048, 640
           40 entity records of 120 and their scripts; the actor table,
           200 x 16; ?; the placement, 350 x 24; the tile shapes; ?
entry 97  the shared data: the object type table, the level table,
           the spell table, the lighting table's source, and five not yet named
```

[FDAT.md](FDAT.md) is the generated map. Naming one of the unknown blocks is a
matter of finding what reads it, and `out/rdis/game.json` answers that.

**`maps.py`** — the 80×80 grids out of `FDAT.T`, and a renderer for all 28.

**`level_map.py`** — one level in detail.

**`build_levelmap.py`** is gone (2026-11-09): it made a page of a level and its
objects out of two snapshots, with names guessed from `ITEM.T`, and no longer
ran. `livemap.py` ("The emulator", below) draws any level from the disc, with
the emulator or without it.

**`mapcheck.py`** — scores a guess about where the walls are against the game's
*own* map, `ITEM.T` 721, 160×160 for the 80×80 grid.

Use `agreement()`, not `score()`. The per-edge score counts a hit when ink falls
anywhere in the two-pixel band along an edge, which on this map is nearly always
— a wrong wall decode scored 90.6 % that way and overlapped the real ink by 12 %.
`agreement()` rasterises the prediction at the map's own scale and compares pixel
for pixel.

```
python3 tools/mapcheck.py
```

## Objects and entities

**`objects.py`** — the object table out of a RAM snapshot, with each object's
type, cell, class and gold.

```
python3 tools/objects.py b          # out/snap/b.ram
```

**`tiles.py`** — the tile shapes, the little programs that carry a level's
geometry. `tiles.py 0 37` disassembles one. The format is decoded; which
instruction draws a wall is not — the first answer agreed with the game's own
map on 12 % of its ink.

**`allmaps.py`** — every level drawn with its walls and every object on it, into
`out/maps/all/` with an index page.

**`placement.py`** — where every object on every level stands, from the disc.
No emulator: the placement is a block in `FDAT.T` entry `3n + 1`, 350 records of
24 bytes.

```
python3 tools/placement.py          # all 28 levels, counted
python3 tools/placement.py 0        # one level, every object
```

**`actors.py`** — every creature on every level, from the disc, and the game's
rule for when each one is drawn. The table is link 1 of the same `FDAT.T` entry,
200 records of 16 bytes; the rule is `0x8004c1f0` transcribed, with the death
rule beside it. `--check` holds the table against a RAM snapshot (58 of 58 on
level 0) and `--at` shows what arriving somewhere wakes. `godot/actors.gd` is
the same machine in the port.

```
python3 tools/actors.py 0              # one level's table
python3 tools/actors.py 0 --check      # against out/snap/b.ram
python3 tools/actors.py 0 --at 62 8    # arriving in cell (62,8)
python3 tools/actors.py --all          # every level, by category
```

**`objops.py`** — what an object *does*, opcode by opcode.

```
python3 tools/objops.py             every opcode, with what its arm touches
python3 tools/objops.py 0x1f        one opcode in full
python3 tools/objops.py --census    which opcodes the game uses, and on what
python3 tools/objops.py --types     the type row, the markers, and the modelless
python3 tools/objops.py --effects [k]   effect_tick's 130 arms, or kind k's
python3 tools/objops.py --spawn [k]     effect_spawn's: how kind k is made
python3 tools/objops.py --volley [k]    actor_animation_effects': what a volley
                                        record's +0xc throws
python3 tools/objops.py --doc       regenerate OBJECTS.md
```

`object_interpreter` (`0x80047010`) is the third call in every frame and the
largest routine in the game. It walks all 396 slots of `object_table` and
switches on **byte +4 of the record** — a copy of byte +0 of its type's row,
the same class `render_walk` draws on. So doors, chests, levers, signs and the
things that hurt you are **one machine with 236 opcodes**, 44 of which have
their own code.

The tool walks each arm's own blocks — everything reachable from it without
entering another arm, which is what keeps the shared tail from swallowing all
of them — and reports what that arm calls and touches. Nothing is interpreted;
the arms come from the `sltiu` that guards the index.

It reads as you would hope. `0x00`–`0x05` and `0x1b` write `player_pos` and
`player_speed`: doors that shove you. `0x06`–`0x08`, `0x17`, `0x57`, `0xe7` and
`0xe8` write the position *and* the facing and call `place_player_on_terrain`:
teleports. `0xeb` calls `level_load` and `actors_retire_marked`: the way
between levels. `0x51`, `0x52` and `0x55` call `object_set_present`: things
that come and go. `0x60`–`0x62` call `collide_surface`: things that follow the
floor.

`--types` reads the 24-byte type row and settles the queue's fourth item.
**49 of the 300 types have nothing after +3** — no size, no second size,
nothing to copy into the live record — and every one of them carries an opcode
from the trigger range. They are not things, they are **places**, and that is
why they have no model. Of the 707 placed objects in the game with no usable
model, 578 are those markers, 76 are the inscription volume, 42 carry a class
that means never drawn, and **ten are left**, all type 298.

[OBJECTS.md](OBJECTS.md) is the generated index.

**`readables.py`** — every object you can read, and what it says. This is the
one that turns the world into text: signs, graves, plaques, with their cells.

```
python3 tools/readables.py          # all 76 signs in the game, from the disc
python3 tools/readables.py b        # from a snapshot, showing what has changed
```

**`entities.py`** — the entities placed on a level and how many scripts each
owns.

```
python3 tools/entities.py           # every level, one line each
python3 tools/entities.py 0         # level 0 in full
```

**`escript.py`** — the entity script language, decoded, and run.

```
python3 tools/escript.py            # the opcode table, then a summary
python3 tools/escript.py 0          # level 0, every script
python3 tools/escript.py flags      # which flag is set where and tested where
```

The opcode table is read off the sixteen arms of `script_opcode_table`
(`0x80013160`) rather than off what the scripts seem to do, and three of them
were wrong before that: `0xf3`, `0xf4` and `0xf5` were all down as "skip one
byte", which is what they look like from outside. `0xf5` sets a **no-wait
count** — the interpreter stops after every line until the use button, and that
count is how a script says several lines in a row — `0xf3` spends one of it,
and **`0xf4` calls the level's own code**, which is how a conversation makes
something happen in the world. There are 62 of those in the game and
`tools/quest.py` prints what each one runs.

Two more were wrong until `emu/bp21.lua` put the interpreter under a
breakpoint while somebody talked to an NPC: **`f2` is a label**, not a
two-byte skip, and **`f9` jumps to a label**, which `0x8005c18c` resolves by
scanning for `f2 <id>`. And `f0` turned out to be the mechanic the language is
built on — a section break that repeats its last line until you go and talk to
somebody else — which `visits()` models.

`run()` steps a conversation the way the interpreter does, reproducing the
order of execution and not the waiting. There are **43 conversations in the
game**, one per entity that talks, holding 733 lines. `godot/escript.gd` is
the same machine and `selftest.gd` holds the two together — **43 of 43** —
and then holds both against the recording: **25 of 25** steps that
`emu/bp21.lua` watched the game run, over four of level 0's six talkers.

A third was wrong for a different reason: **`0xf4` is two bytes, not
three.** Its arm jumps to the shared tail rather than falling into `0xf5`'s,
and the two instructions that show that were outside every listing this
project had printed until `tools/rdis.py` learned to keep walking after an
indirect call inside a switch arm. Reading it as three shifted the decode
after each of the 62 sites: this file used to report 60 `f9` where there are
78, and no `f3` where there are 4.

**Withdrawn:** "1086 scripts in the game, 870 reach an `end`, 1086 of 1086
agree." Those were not scripts; each entity record has sixteen block pointers
starting at `+0x38`, the reader took the list from `+0x3c`, and blocks 1..15
are something the level's own overlay uses. `tools/entities.py` has it.

To dump the whole game at once:

```
python3 tools/story.py            # every conversation -> out/story.txt
python3 tools/escript.py check    # replay what the emulator recorded
```

**`items.py`** — where the game decides what an item does: the three inventory
routines, every call site, and the hardcoded use-item pairs.

**`overlay.py`** — the code each level ships with it, in `FDAT.T` entry
`3n + 2`. This is where the quest conditions live: what a level requires, takes
and gives.

```
python3 tools/overlay.py            every level, in one table
python3 tools/overlay.py 17         one level: entry points and calls
python3 tools/overlay.py 17 dis     disassembled
```

**`spells.py`** — the spells: what they cost and what unlocks them.

```
python3 tools/spells.py             all 31, with their names
python3 tools/spells.py --check     the disc against a RAM snapshot
```

`FDAT.T` entry 97 block 4, 96 records of 24 bytes, and **95 of the 96 are byte
for byte what a RAM snapshot holds** at `0x801b77ec`. The one that differs is
record 29 — `+0` is the unlocked flag and a fresh character has exactly one
spell, *light*. `+0x16` is the MP cost and `+5` groups the table in five runs.

**`itemtext.py`** — what each item id *is*: item `n` is `ITEM.T[390 + n]`, and
its **name is plain text in the executable**.

```
python3 tools/itemtext.py names      all 150 names, out of GAME.EXE
```

150 rows of 24 bytes at `0x8007f620`: `a` is 0, `z` is 25, `0x7f` a space,
`0xff` the end, with an apostrophe and a hyphen the only punctuation. **All 150
decode without one unknown code**, so the OCR this project has used for item
names since it started is not needed for them — it read item 0 as *"Excel
Iecor"* and the game calls it `excellector`. The descriptions are still
pictures.

```
python3 tools/itemtext.py            every item
python3 tools/itemtext.py 104        one
python3 tools/itemtext.py 104 png    write the image out to read by eye
```

**`levelup.py`** — experience, and what a level gives you.

```
python3 tools/levelup.py            the table, and the model checked
python3 tools/levelup.py 1 5000     what level 1 becomes after 5000 experience
python3 tools/levelup.py --table    all 99 levels
python3 tools/levelup.py --game     the model against the game's own award_exp
python3 tools/levelup.py --godot    write it out for the port
```

`award_exp` (`0x8002a310`) is short — add, cap at 999999, take a level while
the total reaches the threshold — and the interesting part is that what a level
*gives* is a table that **is not in `GAME.EXE`**. It sits at `0x8009f114`, past
the end of the image, and it comes off the disc: `FDAT.T` entry 97 at offset
12592. Found by searching every file for the first thirty-six bytes of the live
table.

Checked: **20 of 20** RAM snapshots hold what their level's record says, 21
of 21 the excellector's mark (`0x801b24ec`) excellector_grow leaves; `--game`
runs GAME.EXE's own award_exp over every level -- excellector_grow,
skill_unlock, give_item and take_item with the level's entries running as
the game's, rand answering a sequence -- **840 of 840** runs the model's
calls, rolls and all of RAM but the stack; and `godot/levelup.gd` reproduces
the model on **60 of 60** cases, the rolls given (`levelcheck.json`).

**`useitem.py`** — a thing used: `use_item` (`0x8005cbe0`) whole, every arm
of its 61 (FORMATS.md, "A thing used").

```
python3 tools/useitem.py --check     the model against the game's own use_item
python3 tools/useitem.py --statues   the needle on block 6: the statues' scene,
                                     its frames stood in, 120 of 120
python3 tools/useitem.py --own       the levels' own entry 2 where check()'s
                                     cases seldom go (levels 4's, 8's and
                                     17's), 120 of 120 each
python3 tools/useitem.py --export D  useitem.json, usecheck.json and the truth
                                     glass's pages (read/N.png) into D
```

`--check` runs GAME.EXE's own `use_item` with `tools/mipsrun.py` over every
level (`level_cpu`: the level's objects as its own loader leaves them), the
player put in front of the fountains, locks, pedestals, the class-0xe2
rectangles, slot 11 and the creatures, the thing, pack, skills, spells, floors
and counts at random -- levels 1, 2, 5, 7, 20, 23, 25 and 27 running their own
entry 2 out of their overlays (`level_use`), the player stood where those
ask, beside levels 1's and 2's creatures put up at random -- : **2800 of
2800** runs give the model's calls in order,
its answer, the pack, the figures, the spells, the flags, the 200 creatures'
categories and all 396 object
records byte for byte, and it prints how many went down each arm's ways. What
use_item calls beyond what it runs -- announce, load_entry, sound_key_fits,
player_recalc_stats, pedestal_put_key, script_interpreter, the level's
entries, the warp, clear_movement_state -- is stood in for and logged;
find_object, key_test, sub_8004d3c4, player_in_rect, take_item, give_item,
skill_unlock, find_free_slot, init_object_record, actor_spot_taken and
object_signal run as the game's. `godot/useitem.gd`
reproduces the model on **624 of 624** of its runs (`usecheck.json`).

`--check` also holds `object_signal` (`0x800463bc`, `signal_check`) to the
game's own over every level, a fifth of the records given an opcode that
listens and the fields it asks the id, its neighbour or anything: **280 of
280** runs, all 396 records.

`--check` also runs the warp, `warp_to` (`0x8005c864`), the game's own over
`a1`: every record from its own block and from others, its fields at random,
`level_load` ending a change at once and the triggers, fades and stats
logged -- **280 of 280** runs give the model's calls and 21 fields; the port's
`warp_plan` gives the model's plan on **55 of 55**.

**`hooks.py`** — what a conversation's `0xf4` runs: every level's entry 4,
45 arms on fifteen levels (FORMATS.md, "What a conversation makes happen").

```
python3 tools/hooks.py --check       the model against the overlays' own entry 4
python3 tools/hooks.py --export D    hookcheck.json into D, for the self-test
```

`--check` runs each level's entry 4 out of its overlay over the level as its
loader leaves it, every arm and one past, the flags, pack, categories,
skills, spells, clock, experience, weapon and the chooser's answer at
random, what it calls beyond what it runs logged: **2400 of 2400** runs give
the model's calls, fields and all 396 object records. `godot/talk.gd hook`
reproduces the model on **360 of 360** of its runs (`hookcheck.json`).

**`levelin.py`** — what a level does as it comes in: every level's entry 5
(FORMATS.md, "What a level does as it comes in").

```
python3 tools/levelin.py --check     the model against the overlays' own entry 5,
                                     and the categories against every snapshot;
                                     and --hits
python3 tools/levelin.py --hits      levels 0's, 12's and 26's own entry 18, the
                                     damage hook, 120 of 120 hits each
python3 tools/levelin.py --export D  levelincheck.json into D, for the self-test;
                                     looks.json and lookcheck.json beside it
```

The model is the overlays' stores at the game's own addresses (`Mem.rd`,
`Mem.wr`). `--check` runs each level's entry 5 out of its overlay over the
level as its loader leaves it, the flags, pack, figures, level, drop count
and the objects' bytes it asks at random: **1120 of 1120** runs leave the
model's calls and all of RAM but the stack; and the disc's actor table with
entry 5 run over each snapshot's own flags and pack gives its categories,
**21 of 21** snapshots. `godot/levelin.gd` reproduces the model on **168 of
168** runs (`levelincheck.json`: the bytes read, the calls, the bytes
written).

The export writes two more: `looks.json`, the lighting records levels 4, 6
and 26 hand their own look routine (the same 57 instructions in each
overlay), which `KFLightTable.look_call` reads; and `lookcheck.json`
(`look_cases`), level 4's own routine run over its records and strewn ones,
any source record and the fraction past the whole -- the self-test's
`looks`, 120 of 120.

**`triggers.py`** — the trigger rectangles: opcode `0xe1` and every level's
entry 3 (FORMATS.md, "The trigger rectangles").

```
python3 tools/triggers.py            every level's 0xe1 records
python3 tools/triggers.py --check    the model against the game's own arm and
                                     the overlays' own entry 3
python3 tools/triggers.py --export D triggercheck.json into D, for the self-test
```

`--check` runs GAME.EXE's own arm for each of the fifty records
(`mipsrun.object_arm`) over its level, the level's entry 3 out of its
overlay, the player in and about the rectangle and the flags, pack, warp
byte, worn things and state at random: **1500 of 1500** runs leave the
model's calls and all of RAM but the stack. `godot/triggers.gd` reproduces
the model on **200 of 200** runs (`triggercheck.json`).

**`ticks.py`** — what a level does every frame: every level's entry 1
(FORMATS.md, "What a level does every frame").

```
python3 tools/ticks.py               what each level's entry 1 does
python3 tools/ticks.py --check       the model against the overlays' own entry 1
python3 tools/ticks.py --export D    tickcheck.json into D, for the self-test
```

`--check` runs each level's entry 1 out of its overlay over the level as its
loader leaves it, the flags, the creatures, the player's place and view, the
lake's objects and the rest it reads at random, rand answering a sequence:
**1680 of 1680** runs draw the model's rolls and leave its RAM, all of it but
the stack. `godot/ticks.gd` reproduces the model on **120 of 120** runs
(`tickcheck.json`).

**`barrels.py`** — what a barrel, a crate, an urn, a body, a skeleton or a
grave gives or says: every level's entry 0, which `object_interact` calls
last on every USE (FORMATS.md, "What a barrel holds").

```
python3 tools/barrels.py             the twelve bodies and what each says
python3 tools/barrels.py --check     the model against every level's own entry 0
python3 tools/barrels.py --export D  barrelcheck.json into D, for the self-test
```

`--check` runs each level's entry 0 out of its overlay over the level as its
loader leaves it, `find_object` the game's own, the player stood about one
of the level's containers or level 2's switch: the container's type, `+0x3a`,
`+0x3c`, `+0x3f`, `+0x40` and what it holds, the switch's state and position,
level 9's flag, sword and level at random, and on every fourth run (every
other on the eleven levels whose code is their own) the next type of the
body's table squarely in front, so that every line of every table is said;
`object_give` and `announce` stood in for and logged, a give with the
thing's `+0` and `+0x38` as it finds them and taken or not by a sequence:
**2000 of 2000** runs make the model's calls in order and leave its RAM,
all of it but the stack, and all **198** lines of the twelve tables are
said. Seven mutations of the model, each one line, all caught.
`godot/barrels.gd` reproduces the model on **140 of 140** runs
(`barrelcheck.json`; the objects more than 0x2000 from the player taken off
the level first, so that a case reads hundreds of bytes, not thousands).

**`fountains.py`** — the ten fountains, `object_interact`'s `.L40` and
`.L41` (FORMATS.md, "The fountains").

```
python3 tools/fountains.py             the ten and their ramps
python3 tools/fountains.py --check     the model against the game's own object_interact
python3 tools/fountains.py --export D  fountaincheck.json into D, for the self-test
```

`--check` runs GAME.EXE's own object_interact at each fountain over its
level, all else within 0x3000 taken away, the player at a random distance,
height and facing, the fountain's yaw, the HP, the MP and their most at
random; `actor_spot_taken` answering no one, `sub_8005d948`, `sub_8002aa54`,
`clear_movement_state` and the level's entry 0 stood in for and logged:
**400 of 400** runs make the model's calls in order and leave its RAM, all of
it but the stack. Of six one-line mutations five are caught; the sixth, the
`0x258` of the player's facing, cannot be, since `find_object` has held the
same bearing to `0x200` already. `godot/fountains.gd` reproduces the model on
**60 of 60** runs and the ramps' frames on 4 of 4 (`fountaincheck.json`, the
level taken away but for the fountain).

**`lake.py`** — level 2's lake: opcode `0x5f`'s stamp switches and the
switch over them (opcode `0xa6`, the level's entry 9), FORMATS.md "Level 2's
lake".

```
python3 tools/lake.py                the seventeen stones and the six positions
python3 tools/lake.py --check        the model against the game's own arms
python3 tools/lake.py --export D     lakecheck.json and lake.json into D
```

`--check` runs GAME.EXE's own arm for each of the twenty opcode-`0x5f`
objects and the switch (object_interpreter's escape into level 2's entry 9
out of its overlay) from every state, the bytes they read at random: **672
of 672** runs leave the model's calls and all of RAM but the stack.
`godot/lake.gd` reproduces the model on **168 of 168** runs (`lakecheck.json`);
`lake.json` is the seventeen words the switch reads, for the port.

**`traps.py`** — the traps, opcodes `0x51`, `0x52` and `0x55`, level 18's gates,
`0x5a`, and `0x32`. FORMATS.md, "The traps", "What rolls and what shuts" and "A clock
of another's". Without arguments every one and how it starts. The check puts the models in
the machine's RAM, so `object_vertex_point` and `model_vertex` run as the game's.

```
python3 tools/traps.py             every trap, by level
python3 tools/traps.py --check     the models against the game's own arms
python3 tools/traps.py --export D  trapcheck.json for the self-test
```

**`warps.py`** — what carries the player: the pads, opcode `0xeb`, and the strips
of the plain with no end, `0xea`. FORMATS.md, "The pads that carry the player" and
"The plain with no end". Without arguments every pad and where it goes.

```
python3 tools/warps.py             every pad and where it goes
python3 tools/warps.py --check     the models against the game's own arms
python3 tools/warps.py --export D  warpcheck.json for the self-test
```

**`levers.py`** — the levers, opcode `0x53`, and two of the things they move:
level 5's trees, `0x56`, and level 13's slabs, `0x58`. FORMATS.md, "Levers".
Without arguments every lever and what its signal reaches.

```
python3 tools/levers.py            every lever and what it reaches
python3 tools/levers.py --check    the models against the game's own arms
python3 tools/levers.py --export D levercheck.json for the self-test
```

**`teleports.py`** — level 7's teleports: opcode `0xe8` and the pedestal
that wakes them (opcode `0xa7`, the level's entry 9), FORMATS.md "Level
7's teleports".

```
python3 tools/teleports.py            the twelve teleports and where each goes
python3 tools/teleports.py --check    the models against the game's own code
python3 tools/teleports.py --export D teleportcheck.json for the self-test
```

`--check` runs GAME.EXE's own arm for each of the twelve, the player in and
about its rectangle (`mipsrun.object_arm`): **480 of 480** runs leave the
model's calls and all of RAM but the stack; and the pedestal's frames, the
game's own arm, object_use_state and the overlay's entry 9 beside
`pedestal_step` (tools/seals.py's `use_state`): **1440 of 1440** frames,
the pedestal, the key and the twelve field by field. `godot/teleports.gd`
reproduces the arm on **72 of 72** runs (`teleportcheck.json`).

**`ending.py`** — the ending: END.EXE whole (BOOT.md, "END.EXE").

```
python3 tools/ending.py              the three movies, their counts and rectangles
python3 tools/ending.py --check      the model against END.EXE's own code
python3 tools/ending.py video        transcode M4, M5 and M6 into out/godot/opening/
```

`--check` runs END.EXE's own code with `tools/mipsrun.py` over a blank RAM
with the image laid in: `end_main` from the entry for every `overlay_arg`
(12 of 12), `end_movie_rect` (6 of 6) and `end_play_movie` (9 of 9, the
frame counter run up by 1, 2 or 3 a frame). `export` writes `ending.json`
for the port, whose self-test holds `godot/ending.gd` to the model (31 of 31). `sound_check`
runs `sub_80011c24` and lists what it writes to the chip -- the main volume's two
sides 0 and the control word 1 -- which `ending.gd sound_writes` gives alike.

**`title.py`** — the title's menu, OPEN.EXE's: `title_layer_c`, the entries'
pulse, `title_confirm_fade`, the fade a choice ends in (BOOT.md, "The
entries' pulse"), and the menu's sounds (BOOT.md, "The menu").

```
python3 tools/title.py --check      the model against OPEN.EXE's own code
python3 tools/title.py --export DIR title.json, OPEN.EXE's own runs
```

`--check` runs OPEN.EXE's own code (`gp` `0x800403f4`) over a blank RAM with
the image laid in: `title_layer_c` 200 of 200 runs of twelve calls each from a
strewn pulse, direction and fade, the primitives caught at AddPrim
(`sub_8001a2d0`, the one it is handed: `sub_8001333c` moves gp+0xa8 on by 0x28
after each) with their colours, the answer and the state left; and
`title_confirm_fade` for four choices, 4 of 4, the layers, the volumes and the
pause logged. Put back, the pulse turning at 0x38 rather than 0x39 fails 49.
The menu's sounds too: `title_menu` 400 of 400 calls from strewn pad words,
words kept (gp+0x1c), choices and save counts, PadRead and `play_sound`
stood in for; `play_sound` 300 of 300 with `SsUtKeyOn` and the tick stood in
for; and the bank as `init_sound` and `sub_800126ac` open it over the disc's
OP.D, the BIOS, the critical sections, VSync, DrawSync, the TIMs' upload and
the body's DMA stood in for (vab 0, the header at `+0x1f240`, laid out from
SPU `0x1010`). Put back, the buttons tested as one mask fails `title_menu`,
and so does the choice flipped with no save. And the movies' picture
(`movie_rect_check`): OPEN.EXE's own `sub_80013b6c` for the five indices and
two past them, 7 of 7 -- movie 0 letterboxed, 176 lines from y 32, the rest
whole; every movie given the whole screen fails 1. All 0x30
bytes the routine writes are held, over a record strewn before (8 of 8). `export` writes `title.json`
from the game's own runs, which the self-test holds `godot/opening.gd`'s
`layer_c`, `confirm_plan`, `title_menu`, `play_sound` and the bank's header
to ("the title's menu").

`main_runs` runs `open_main` **whole**, from its entry to its return: the pad a
word for each wait, the card answering anew each time it is asked, the movies
two to nine frames long, and what is the disc's, the card's and the chip's
stood in for. A step is what the program does between two waits: the blanks it
waits, the primitives of the frame it puts up, the CD's volume, the calls. One
run in eight presses START on the first logo and then leaves the title alone.
The self-test runs `opening.gd`'s `open_main` beside it ("open_main whole": 40
of 40 runs, 28 269 waits).
`card_runs` has `card_probe` and `card_list_saves` count the saves of 60 cards
of every kind, for `godot/card.gd` ("the title's cards").

`ticks.py --check` also runs **level_overlay_tick whole**, GAME.EXE's own,
over every level with the flag `0x65` branch both ways (`whole_check`):
**1120 of 1120** runs; the self-test holds `ticks.gd overlay_tick` to it,
**48 of 48** (`tickcheck.json`'s `whole`). `opening.py` transcodes the
scenes it plays, `cutscene07.ogv` and `cutscene08.ogv`, with S03.

**`scenes.py`** — the scenes: cutscene_step, opcode 0xe4 and every level's
entries 10 and 7 (FORMATS.md, "The scenes").

```
python3 tools/scenes.py              the records, their movies and marks
python3 tools/scenes.py --check      the four against the game's own code
python3 tools/scenes.py --export D   scenes.json and scenecheck.json for the port
```

`--check`: cutscene_step **960 of 960** runs of GAME.EXE's own, opcode
0xe4's arm **540 of 540** (`mipsrun.object_arm`), entry 10 **1680 of 1680**
and entry 7 **1680 of 1680** out of the overlays (GAME.EXE's skill_unlock
run under entry 7) -- the calls in order and all of RAM but the stack.
`godot/scenes.gd` reproduces them on **448 of 448** runs (`scenecheck.json`);
`scenes.json` is the sixteen records for the port's walk.

**`deaths.py`** — what a level does when one of its creatures dies: every
level's entry 19 (FORMATS.md, "What a level does when a creature dies").

```
python3 tools/deaths.py              what each level's entry 19 does
python3 tools/deaths.py --check      the model against the overlays' own code
python3 tools/deaths.py --export D   deathcheck.json for the self-test
```

`--check` runs each level's own entry 19 out of its overlay with
`tools/mipsrun.py` over the level as its loader leaves it, a slot and the
bytes it reads at random, GAME.EXE's own has_item, take_item, give_item and
object_signal run and the lighting, status, sound, frames, fade and
equip_weapon logged: **1680 of 1680** runs make the model's calls in order
and leave its RAM, all of it but the stack. `godot/deaths.gd` reproduces the
model on **208 of 208** runs (`deathcheck.json`).

**`givetake.py`** — a thing into the pack and out of it: give_item and
take_item whole, with every level's entries 6 and 11 (FORMATS.md, "A thing
into the pack").

```
python3 tools/givetake.py            what each level's entry 6 does, and where
python3 tools/givetake.py --check    the model against the game's own give_item
                                     and take_item and the overlays' entries
python3 tools/givetake.py --export D givetakecheck.json into D, for the self-test
```

`--check` runs GAME.EXE's own give_item and take_item over every level with
its overlay in, the thing, both arrays' counts and the three flags entry 6
sets at random: **1680 of 1680** runs give the model's answer, calls and all
of RAM but the stack. `godot/items.gd` (`KFItems`, through
`KFLevelIn.entry6`) reproduces the model on **224 of 224** runs
(`givetakecheck.json`).

**`seals.py`** — what Orladin's key opens: the seals (opcode `0x17`), the
thing they hand opcode `0x10`, and Orladin's pedestals (`0x1a`), FORMATS.md
"What Orladin's key opens".

```
python3 tools/seals.py               every seal and pedestal, run by run
python3 tools/seals.py --check       the counts alone
```

It runs GAME.EXE's own arms with `tools/mipsrun.py` over levels 14, 16 and
17 as their own loader leaves them (`level_cpu`), each arm in slot order, the
seal opened in play and before, the pedestal's key made in the gold ring as
use_item makes it: **7600 of 7600** frames of the seals and **3240 of
3240** of the pedestals, every field of every record in play and the sounds.
`export()` writes `sealcheck.json`, which `godot/selftest.gd` holds
`loot.gd seal_step`, `bob_step` and `orladin_step` to (**975 of 975**).

**`fade.py`** — the screen's fade: `screen_fade`, the quad
`screen_fade_draw` files for it, and `fade_frames` (FORMATS.md, "The
screen's fade").

```
python3 tools/fade.py                the model against the game's own
python3 tools/fade.py --check        the same
```

It runs GAME.EXE's own `screen_fade` and `screen_fade_draw` after the menus'
`frame_begin` over every snapshot (`mipsrun.frame`) and reads the quad back
out of the ordering table (`tools/gpuframe.py`): **840 of 840**; the game's
own `fade_frames`, its callees logged with the screen bytes, **40 of 40**
runs; and the quad's texture in every snapshot's VRAM, 19 of 19. The
planes' tints the same way (`plane_check`): the game's own
`overlay_plane_18`, `_19` and `_17` over every snapshot, the three depths
strewn about each bound, **420 of 420** -- every quad of CLUT 0x7a8d, its
corners, UVs, page, colour, code, depth and the order the GPU draws them;
their four texel blocks in every VRAM, 19 of 19 (`plane_texture_check`).
Put back, the three added quads in filing order fail 313, a depth off by
one 160. `export()` writes `fadecheck.json` for the self-test (`game.gd`
fade_frames, fade_quad and plane_quads, 177 of 177; the tints' order put
back fails 41).

**`savemap.py`** — what the game persists, field by field: 57 globals and the
offset each occupies in a save, taken from the serialiser and its inverse and
kept only where the two agree.

```
python3 tools/savemap.py             the layout
python3 tools/savemap.py save1       read those fields out of a snapshot
```

**`memcard.py`** — the saves on the emulator's memory cards (`emu/memcard1.mcd`
and `2`), read the way the game reads them: the card's directory and block
chains, the file `BASLUS-00255` plus the slot's digit, 0x6000 bytes, the sum
at `+0x200`, and `save_restore`'s whole table -- 57 fields and ten blocks,
which `savemap.py`'s agreement had only half of.

```
python3 tools/memcard.py             every save: slot, title, level, place, HP
python3 tools/memcard.py 3           slot 3's fields: inventory, spells, flags
python3 tools/memcard.py --check     the table against the game's own code
```

`--check` runs `save_restore` and `save_serialise` themselves through
`tools/mipsrun.py`: the first handed the card's saves and twenty random
buffers writes **534 566 of 534 566** bytes where the table says, the second
over 21 snapshots builds **494 592 of 494 592** bytes as the table does.

**`levelstate.py`** — what a level remembers between visits, the byte stream
`level_state_write` builds and `apply_level_state` reads (FORMATS.md §11 and
§14): `encode` from RAM, `decode`, and `apply` into RAM.

```
python3 tools/levelstate.py          the recorded streams, decoded
python3 tools/levelstate.py --check  against them, and against the game's own two
```

`--check` runs both of the game's routines through `tools/mipsrun.py`: the
writer over every snapshot and 63 scrambled copies, **84 of 84 streams**
byte for byte; the reader over a fresh load of each stream's level, **90 of
90** leaving RAM as `apply` does.

**`damage.py`** — what a hit takes off, and the log that settles it.

```
python3 tools/damage.py              the model, against out/lua_bp20.log
python3 tools/damage.py 0 40 30      one attack, by type
python3 tools/damage.py --sites      who calls it
```

Eight attack values -- slash, blow, stab and five magic -- each against the
matching defence (`a3` is an effect, not a ninth attack):
`A = attack * 16`, `D = ((stat * 0x1000) >> 8) + defence * 16`, and the answer
is `(max(0, A - D) + A*A/(2*D)) / 5`. **A hit gets through two ways at once** —
the part that beats the defence, and a quadratic term that never quite
vanishes — so an attack always does something. The eight are summed, halved
sixteen times over and handed to `apply_damage`.

**6 of 6** hits in the recorded session reproduced exactly; the seventh, the
one that killed the player, needed magic the log did not carry.

**`status.py`** — what a hit leaves behind besides the damage, and what keeps
running after it.

```
python3 tools/status.py --check      both, against the game's own routines
```

`take_hit` is the rest of `player_take_hit`: the two ways nothing gets through,
the five durations as what is worn cuts them, the attacks the armour and the
rings turn away (`rand` drawn just where the game draws it) and the seven
effects. `tick` is `sub_80030e14`, a frame: the darkness, the light, the
hit's flash and the curse through their ramp, the two rectangles drawn over
the screen and the 48 lighting records blended. Both are held to the game's
own code run by `mipsrun.py` over every snapshot with random cases laid in --
**840 of 840 hits** (state, damage, every draw) and **84 of 84 runs, 13 057
of 13 057 frames** (fields, screen records, lighting records) -- and
`export`/`export_tick` write `takehit.json` and `statuscheck.json` for the
self-test. FORMATS.md, "What a hit leaves behind".

**`mipsfast.py`** — what makes `mipsrun.py` quick, five to twenty times.

```
python3 tools/mipsfast.py           3000 random stretches run both ways
```

`CPU.exec` takes an instruction apart every time it is met; this takes a
stretch of code apart once, writes the Python that does the same, compiles it
and calls it from then on -- in memory, as the check runs, and kept nowhere.
`CPU.call` and `CPU.until(ends, limit, say)` go through it, `CPU.step` is the
one instruction it always was: a check of the game's own code that walks to an
address should call `until` and not step in a loop. A hook or a watch is met
where it stands, a stretch's bytes are compared with RAM's at each entry, and a
machine with a `rd`, `wr`, `step` or `exec` of its own (a trace, a chip's
registers) runs by `step` alone. `KF_SLOW_CPU=1` turns it off: the seven
exports made both ways are the same bytes. `mipsrun.differ(a, b, lo, hi)`
compares two RAMs a page at a time, for the checks that hold all of it.

**`magic.py`** — casting.

```
python3 tools/magic.py --check      against the game's own code
python3 tools/magic.py --whole      player_action and player_turn whole, against the game's own
```

`cast_spell`, `skill_practice`, `player_action`'s healing and protecting
arms, `player_turn`'s pending action and its USE stretch, and the timers at
`player_controller`'s end, each held to the game's own code run by
`mipsrun.py` over every snapshot with the deciding fields at random -- the
two stretches by running from their first address to their last (`_stretch`),
the routines they call hooked and recorded. 1260 of 1260 of each; `export`
writes `magiccheck.json` for the self-test. `attack_check` holds the
attacking arms -- `sub_8002c164`'s aim, `sub_8004d3c4`'s creature in sight,
every arm's spawns -- to the game's own `player_action` over the snapshots'
creatures, the routines it calls stood in for: 840 of 840; `export_attacks`
writes `attackcheck.json`. `--whole` (`whole_check`) runs the game's own
`player_action` for every action, 0..0x4c and four past it, over every
snapshot -- the attacking arms, the healing ones and the 35 that do nothing
(all of RAM as it was but the stack): 3402 of 3402; and `turn_check` the
game's own `player_turn` whole, the pieces above put together in order
(`turn`): 1260 of 1260 frames. FORMATS.md, "Casting".

**`hit.py`** — a creature takes a hit.

```
python3 tools/hit.py --check     against the game's own actor_take_hit
```

`actor_take_hit` whole on the actor's own bytes -- every flag path: the
player's blow and spell, a creature's, the immune, the behaviour 0x16, the
flinch, the death, the push -- and `actor_attack_player`, which an effect's
hit goes to. Held to the game's own over every snapshot's creatures, **1260
of 1260**; `export` writes `hitcheck.json` in actors.gd's form.
`tools/effects.py spell_hit_check` runs the fire ball, stone, wind cutter,
haze, shudom, walwind, earth wave, bortecth, meteor, orladin, tornado,
fire wall, fire storm, flame, flash, lightning (and the creatures' two
lightnings, 0x7d and 0x81), freeze and thedek through both, and every weapon's
spell -- ryu-ga's, capricorn's, anorium sword's, vaculacia sword's, Seath's
sword's, morguline axe's, both of the excellector's, triple fang's, the two
moonlight swords', dark slayer's (sent at the creatures, from a creature
back at the player, and anywhere into the walls) and `0x3c` -- 126 of 126
runs each, against the game's own end
to end
-- shudom's rings, walwind's waves and orladin's bursts through `strike_creatures`
(`0x8004ceac`, the strike on the creatures in an area) and
`effect_hurt_player`'s other modes; `export_strikes` writes
`strikecheck.json`, 400 of `strike_creatures`' cases in actors.gd's form.

**`godot/worldcheck.gd`** — the running world, which the self-test never
reaches: `level3d.py` ends by putting level 0's scene up headless, ending the
scene it opens with, playing 240 frames and holding the port's parts to one
another -- the object table (`godot/objtable.gd`, the game's layout, which
`objtableNN.bin` starts and the modules keep their records in) as `views()` has every
object, `walk.gd`'s choice of what is drawn as the table says, the first
frame's rule and the table's alike, and a chest's thing left out while hidden
and drawn once it is out; and the levels' code over the table (`loot.gd
_bytes` and `_bytes_back`): a record read off the table, a field the modules
keep nothing of written and kept there, the lock written and come back
round through `loot.gd`. And the save point (`_save_point`): the player put
before level 0's slot 23 and facing it, USE, the save screen (`menu.gd
open_save`) through its box, its list -- on a blank card the "new" row alone
-- "yes" and the write, onto a card file of the check's own that it removes
after; the card's slot 1 believed, the place in it the player's, and the walk
gone on from slot 24. Put back, the `views()` that kept a thing's first
`+0` fails it, and so does a `_bytes()` that copies the objects into its own
memory again. Since 2026-12-24 it also holds the objects' live light to the
bake (`_object_light`), a node made as the game runs through walk.gd
(`_made_node`), a thing given through object_give to its end (`_given`),
the objects' walk (`_walk_order`: the slots `interpret.gd` met in five
frames and their opcodes, against `KFObjects.walk_plan`, which the self-test
holds to the game's own walk),
a teleport's kept frame (`_capture`: KFCapture's two calls over a picture
of the check's own, its 66 frames stepped -- a hold never let go, or a
0x0000 texel drawn, fails it), and an object drawn semi-transparent by its
`+2` (`_semi_object`: `+2` 5 on the added twins, its own materials back),
and the weapon in hand lit by the player's cell (`_held_light`: the player
in a swing on a cell of each of level 0's classes and on eight cells whose
layers' classes differ, each layer; `held.gd`'s materials the world
shader's and each mesh's light the class's record, 20 of 20; layer 5 for
both fails 8).

**`godot/usecheck.gd`, `tools/usecheck.py`** — the paths no check walks:
each level built, its world headless, the player put before 25 of its
objects in turn and USE pressed every 10 frames for 180, at 60 frames a
second; the script errors each level raises, counted by where. `python3
tools/usecheck.py` for every level, `python3 tools/usecheck.py 0 17` for
some; `--fight` puts the player 0x400 before each creature instead, every
spell learned (F11's) and the MP kept full, the attack and the magic buttons
pressed by turns; `--talk` before each creature that has a conversation,
USE and the menus' cancel by turns, 600 frames each -- the lines, the
talker's animation, the shops, the inns and the sage opened and left. A
minute and more a level, so not a step of `build.py`. Run it after a
change to how the port's parts hand rows to one another, and after a
handover: four places that took a KFObjRec row for a Dictionary passed every
check for a month, and its first run over level 0 found two of them (the old
`loot.gd _heard` raises 409 errors). A death enters the level anew and the
run goes on; a scene's movie holds the world to its end. A level built before
`gridNN.bin` existed runs without its grid (it says so): build it again.

`-j N` runs N levels side by side, each its own headless Godot of about 650
MB; `--out DIR` runs over a copy of `out/godot` (in the home directory --
the snap's Godot has a /tmp of its own and finds nothing in ours), so that
`build.py` may rebuild level 0 meanwhile:

```
cp -a out/godot out/godot_uc
python3 tools/usecheck.py --out out/godot_uc -j 6            # and --fight, --talk
```

All three over the 28 levels, every one built afresh, took 422, 454 and
123 seconds that way on 2026-12-24, and found no script error.

`--play SEED` is the game played by nobody (`godot/playcheck.gd`): the scene as
a player has it, a pad's word drawn at random and held a while, now and then
the player set down by an object or a creature and the pack filled, the menus
left before long, the levels and the deaths as they come, 36 000 frames at 60 a
second. Nothing is compared; a script's error counts, and so do a world that
stands still for a minute and a player out of the level. Two seeds over all 28
levels on 2026-12-26, two million frames, found none; some twenty minutes with
`-j 7`.

Beside the table, `level3d.py` writes what the port's own loader
(`godot/objplace.gd`) reads: `gridNN.bin`, the grid as `level_load` copies it
off the disc (`objload.grid_of`), `placeNN.bin`, the level's 350 records
(`objload.records_of`), and `stamps.bin`, GAME.EXE's stamp tables
(`objload.stamps_of`) -- all three off the user's own disc into `out/`, as
the rest of the project. As a level comes in the port makes its table from
them itself; the self-test's `_coming_in` holds level 0's so made -- the
loader, then the first pass in slot order -- to `objtable00.bin` byte for
byte, and the grid the loader stamped to `coll00.json`'s collision fields.
Put back, a `cleared` that leaves the 46 last slots' type 0 fails 46 bytes.
`levelmap.export` writes `maprects.bin` beside it, every level's 640 bytes
of rectangles with the empty slots in place (a rectangle's seen bit is its
slot), and the world check's `the map:` line runs one frame of the player
and leaves the level: the cell walked, the rectangle holding it seen, the
walked cells zeroed.

**`playframe.py`** — the player's whole frame, dozens in a row, the game's own
`player_controller` against player.gd's `_tick`.

```
python3 tools/playframe.py                 the sequences, and what they went through
python3 tools/playframe.py --export DIR    playframes.json, for godot/selftest.gd
```

Four sequences of 40 frames on each of eight levels as the game's own loader
leaves them, no creature awake: the player strewn -- the place, the height, the
weapon, the armour, the skills, two spells, the timers a hit leaves, a
knock-back or a spin under way, the weapon now and then a bow with a few arrows
or none -- and a scripted pad that walks, turns, strafes,
looks, strikes, casts and runs. `rand` goes by the port's rule from a seed; the
sounds are logged; `effect_spawn`, `object_interact` and the menu are stood in
for. The self-test's `the player's frames:` line gives a player.gd the same
block and the same pad and holds every field of `MEM` and of its own
`FRAME_FIELDS` to the game's after every frame; a sequence stops counting at
its first difference, since what comes after is that one's. `KF_EACH=1` prints
every sequence that differs. What it is for is what the other checks cannot
see: the order the arms run in and what one frame leaves the next.

**`actorframe.py`** — the same for the creatures: the game's own
`actor_tick_driver` against actors.gd's `_pass`.

```
python3 tools/actorframe.py                 the sequences, and what they went through
python3 tools/actorframe.py --export DIR    actorframes.json, for godot/selftest.gd
```

Four sequences of 40 frames on each of eight levels, the table
`actor_table_build` makes of the level, a player walked about a creature or
where it will: the waking, the choosing, the arms, the moves with the game's own
queries and marks, one creature in another's way. The self-test's `the creatures'
frames:` line holds every field of every creature awake, the category and the
state of all 200 slots, each `player_take_hit` with its arguments, the volleys
and the word `rand` stands at -- a draw too many anywhere shows at once.
`player_take_hit`, the volley and `actor_vertex_point` are stood in for.

**`objectframe.py`** — the same for the objects: the game's own
`object_interpreter` against the level's scene, run by `godot/objectcheck.gd`.

```
python3 tools/objectframe.py                          level 0's sequences, and what they went through
python3 tools/objectframe.py --export DIR [LEVEL ...] objectframes.json, for godot/objectcheck.gd
                             [--seed N] [--sequences N]
godot-4 --headless --path DIR --script res://objectcheck.gd [-- LEVEL ...]
```

Eight sequences of 240 frames on level 0, after the level's own entry 5 and one
frame far from everything: every 60 frames the player is set down where USE
reaches a thing that answers it, and USE pressed, or by, on or in the rectangle
of any object with an arm. After every frame all 396 records of 68 bytes, the
place `rand` stands at and the player's place are held to the game's; what is
not held, and why, is `objectcheck.gd _spared`. `effect_spawn`,
`player_take_hit` and what USE calls outside the table are stood in for, and a
USE that would hold the world -- a thing taken, a sign read -- is not pressed.
Each sequence ends with the level left and come back to: a few things taken and
a few made, a third of the locks and of the bytes after them strewn, keys put on
the pedestals, `level_state_write`, the loader, `apply_level_state`, entry 5 and
the first pass, the creatures and the conversations, the stream and the table
held again.
The build has level 0's scene alone; for the others build theirs into DIR
(`tools/level3d.py N --level-only`) and name the levels to both.

**`worldframe.py`** — all of it at once: what `game_main`'s loop calls, in its
order, the game's own, against the port's scene run by `player.gd _tick`
(`godot/framecheck.gd`).

```
python3 tools/worldframe.py                          level 0's sequences, and what they went through
python3 tools/worldframe.py --export DIR [LEVEL ...] worldframes.json, for godot/framecheck.gd
                            [--seed N] [--sequences N] [--frames N]
                            [--only fight|caster|maker|blade|signal|spell|talk|scene|use|item|creature|object|menu|pace|cross|bow|spin|through|away|load|save|start]
godot-4 --headless --path DIR --script res://framecheck.gd [-- LEVEL ...]
```

Sixty frames a sequence: the player by a creature, before an object USE has an
arm for, by an object with an arm or anywhere, a weapon in the hand -- the bows
and their arrows among them -- and spells on the buttons, a scripted pad. Four
in ten are fights: the player set down before a creature turns to the nearest one
that is up, walks at it, strikes and casts, half of them a kill away from a level,
some a blow away from death. After every frame the player's fields, the object table, the 200 creatures, the
effects' 128 slots byte for byte, the light table (`tile_look`, 6912 bytes) and where `rand` stands. Only `rand`, the
sound chip, `PadRead` and `model_ptr` (which gives the disc's models) are stood in
for, so what one part hands another -- a volley's vertex and pitch, a blow's
push, a drop out of the dead -- is under check here as nowhere else. A thing
taken, a page, a fountain and a conversation hold the world and run whole inside
their frame, a page on pad words of its own -- `load_entry` whole -- and the port's
on the same, which page it is, the frames it drew and the words it read compared;
a menu -- the save, a shop, the sage, the inn, the smith -- is cancelled as it
comes up, the port's by its own cancel, and no second sequence may be open after
it. The nodes run in the scene's order while something holds. The story flags and the pack are
compared too, and the level grid: its 64 000 bytes against the port's grid and
the collision's copies of it, and each cell's count against the marks of the
objects, the creatures and the player. A sequence ends where another level is asked for;
`level_load` answers that a change of the same level is in. `--only fight|spell|talk|scene|use|item|creature|object|menu|pace|cross|bow|spin|through|away|load|save|start` makes every
sequence begin that way; `scene` is on one of the nine rectangles a scene begins
on, on a pad of its own level, or before a talker whose inn's night is taken, `str_play` and the fades stood
in for -- 130 frames see one to its end; `spell` is a fight with ACTION alone, `item` the pause menu every
thirteenth frame handing back a thing of the pack (`item_consume` first, as
`menu_use_item` has it) or a spell, a thing on the button, the PAUSE screen now and
then, before an object the thing is for or a free pedestal with its key in the pack;
`bow` is a fight with a bow in the hand, `spin` begins in a creature that spins who
stands in it (+0x28 & 8, levels 3, 12, 14 and 15);
`cross` begins with what a fight on another level left flying, shifted as a crossing shifts it;
`through` begins at a crossing and walks into it: the game's own `level_load` begins the change in the
trigger's frame, the old world goes on for the seven the read of the grid took in the recordings, and then
the routine is run to the end of its machine, the reads in at once, and the frames go on on the level it leads to
(a sequence's `then`), the port having made its own crossing (`framecheck.gd _walked_in`) and nothing
being put into it -- both levels have to be in DIR; `away` leaves inside a frame:
at a pad to another level, with one of the things that take the player to a place, or
dying, with the crystal or without (`leaving` is the word of the frame that ends on the other level). `load` and `save` run
the card's menus whole, `menu_load` out of the pause menu and `menu_save` at a save point, over a card
made for the sequence -- saves other sequences of the game's own left (`_elsewhere`), some short or with a
sum that does not hold, other games' files, up to all fifteen blocks, or not formatted (`_card`) -- the
BIOS's file calls as `memcard.py Bios` has them, up to four of a save's writes refused or spoilt (`lost`); the port gets the same card and the same words, and the
card is compared byte for byte after. A save put back goes on on its level like a death. `start` leaves
the game some frames in, puts `GAME.EXE`'s own bytes back and runs `game_main` from its entry to its
loop, `read_overlay_arg2` whole among it over a card and a pad as `load`'s (`menuframe.py title`); the port's
title screen gets the same card and words (`framecheck.gd _title_as`) and goes on by `loadscreen.gd _enter`. And as a level comes in, by any of these five, what `save_serialise` would write of the game then is held to
`KFCard.serialise` of the port: every level's stream, the map's seen bits, the options, the flags. The words a frame's first
effect finds on the stack, which a fire wall strikes about (FORMATS.md, "Fire
wall"), are compared while a creature is awake. The talkers' lines heard
(`seq_state`) are compared as well.
More words of the stack are held: `sp+0x28` under `effect_tick`, the life of a
flash's second one, and `sp+0x50` and `0x54`, a tornado's offset, which `worldframe.py` marks before the player's pass and
reads before the effects' (index 19 of a frame), and the source of the light
table (`light_table_source`) as each sequence begins (`source`).

**And the picture.** After each frame the game's own `camera_pose`
and `render_frame` run too, `model_ptr`, `draw_tile` and
the three draw routines stood in for, and what each draw was handed goes with
the frame (`_drawing`): whose it is, the model, the floor, place, turn, scale,
which matrix, the animation and its clock, the second class and how far, the
flags, the bias -- and how far that model, so posed, goes along seven ways of
its own axes and how many triangles it is (`_extent`). `framecheck.gd _picture`
puts the port's nodes as a rendered frame does and `_pictured` holds them to
it: nothing missing, nothing more; the mesh's vertices taken back through the
game's words fill the same reach with as many triangles, going round the same
way and drawn from one side (`_stands`, `_one_sided`); the
light's parameters (`_lit`); the object shown and the blend (`_object_and_rate`).
So is the terrain: which cells `draw_terrain` hands `draw_tile`, and with what
tile, height, turn and class (`_terrain`), and a tile by itself against the
level's mesh (`_tiles_alike`). And what `render_frame` draws flat: the hand, the
panel, the banner, the compass's faces, the tints and the fade, each packet's
place, size, corner of the page, CLUT, rate and colour, in the GPU's order
(`_flat`), the port's side made of what its nodes have. With it the view's angles, `sky_on`, `zone_view_byte`, `view_table` and the marks
for the sound banks.

**And what it sounds.** `sound_play_3d` runs whole and `sound_play` is stood in
for, and every call of either in a frame, the drawing's among them, goes with it
in order: the sound, the place, how far it carries, the note, and the two ears'
loudness it came to. `sound.gd` keeps the port's the same way (`asked`), and
`framecheck.gd _heard` holds the one list to the other, and the listener's words
after the frame. `vblank_count` goes on by four a frame on both sides, so the
clocks of the zones (`+0x40`) are compared with the rest of the table. A frame a
menu came up in is left out: its noises are `menuframe.py`'s.

`maker` gives such a creature's volleys arm 0x76, which no record on the disc has,
on both sides, so that it makes creatures instead;
`caster` puts a player who stands it (HP 999) before a creature that throws
volleys (opcode `0x19`), a kind as likely as another, and keeps in its reach:
the bosses' own among them. `blade` puts a weapon with a spell of its own, or
the flame rod, in the hand, flags 39 and 45 up and both meters full, and casts
by it: ACTION once the swing's clock is in the record's window, or the three
buttons. One sequence of each a level goes with the default run. Which of the
game's instructions whole frames run at all was measured for it (each stretch
`mipsfast.py` makes, over all the kinds): every arm of `object_interpreter`
and `actor_tick` they had not reached belongs to an opcode no level holds, and
what was left besides was these two. 2026-12-26: `caster` 9982 of 9982 frames,
`blade` 14 940 of 14 940. `signal` pulls a lever somewhere: one of the numbers
`object_signal` knows -- a door's lock, a gate, a trap, a tree, a slab, a kind
as likely as another -- is told on both sides before the first frame, and the
player stands by what it works; 20 810 of 20 810 over all 28 levels, and an arm
of `object_signal` broken in the port is caught. One a level goes with the
default run too.

A mistake put into the port on purpose -- a light's share,
a yaw, a flame's clock, a walker -- fails it.

`menu`, and four sequences a level when nothing is asked for, stands no menu in:
`pause_menu` and every screen under it, the shops, the inns, the sage and the
smith run as the game's own code on words drawn at random, sixty and then the
cancel until the menu is gone (`tools/menuframe.py`) -- with `--only pace` over
buttons held some blanks and let go, `pad_wait_release`, `pad_drain_press` and
`pad_read_latch` let run too, every look they take at the pad kept with its
blank and the row's pulse, and `framecheck.gd _menu_paced` gives the port's own
process a blank a call -- and the port's menu is
handed the same words. Compared as each goes: the words it read, its sounds
in order, the pages it had read off the disc, the options, the bindings, the
lists' cursors, shop 0's stock -- and the world after it as ever. And the
picture before each word: the game's own drawing runs, and what its frame
leaves in the ordering table, sprites and quads in the GPU's order, goes as a
sum (`shown`; the lines themselves with `WF_SHOWN=1` over the export, and
`KF_MENU=1` over the check prints both sides of one that differs);
`framecheck.gd _menu_shown` builds the port's screen and sums the same. The
two pulses go on from where the game's stood as the menu came up (`pulse`).
Of a screen that reads the pad before its first frame, the one before it is
looked for, up to eight frames on, and a list left by a word that moved it
too draws once more, moved. With the picture goes the thing the lists turn,
its read, check and turning the game's own: whose model, where, its angles;
its packets are `menumodel.py`'s. Left out: the blanks between the words, and LOAD and
the save's menu, cancelled as they come up. QUIT GAME runs to the end of its
"please wait" (one sequence in five goes there first), and the world goes on. 2026-12-26: 2895 menus alike, 70 737 words, in 65 169 of 65 169 frames.
And with the pictures, 2026-12-26: 18 208 of 18 208 frames over all 28 levels, 5741
pictures in the last 5996 of them; `load` 12 887 of 12 887, `save` 13 380 of 13 380.
What a slot holds off the game's stack is `framecheck.gd _left_over` and
`_unset`. The build runs level 0's eight; a wide run is a seed of its own over
levels built into DIR, `KF_EACH=1` for every sequence's first difference:
(`--frames 300` finds what sixty do not: 2026-12-26, two writers of the stack,
73 629 of 73 629 frames of eleven kinds after them; `--frames 200` a scene's end and a flash
after a light) 2026-12-25, 13 090 of 13 090 frames over 27 levels, and with USE and the bows
6473 of 6473 over all 28; conversations, 13 060 of 13 060, 1297 pages; spells, 6407 of 6407;
menus, 4432 of 4432 (33 saves) and 5850 of 5850 (27 services);
things used, 31 534 of 31 534; with some of the story's flags up as the level
comes in (two sequences in five begin with none), 11 715 of 11 715; scenes,
20 160 of 20 160; warps on the level in hand, 12 421 of 12 421.

**`against.py`** — the port against the game's own code, routine by routine,
with nothing of this project's in between: the game is the model.

```
python3 tools/against.py                  every routine it knows, the game's own over its
                                          cases: what each reads and leaves
python3 tools/against.py hp_add           one, and every address it touches
python3 tools/against.py --export DIR     against.json, for godot/selftest.gd
```

`Tracer` runs a routine by `tools/mipsrun.py` and keeps what it read before
writing (its inputs; a byte still the executable's own is told apart), what it
wrote and left (its outputs), the stretch around it a `Spec` names (the player
block), and every call to what is stood in for (`rand`, the sounds). The
self-test's `_against` gives a fresh copy of the port's script that memory
through the script's own `MEM` -- its fields at the game's addresses, and
`mem_set` for what it works out, such as the view's yaw -- calls the port's
function, and holds every output byte, every field the game left alone, the
sounds in order and the draws to the game's. **A routine costs a `Spec` here
and its call in `_against_call`**, a dozen lines between them; no Python model,
no case format, no comparison of its own (AGENT.md, "Porting a routine").
Standing: `apply_damage`, `hp_add`, `player_throw`, `player_knock`,
`player_knock_hard`, `sub_80030c4c` (weapon 0x1f's heal: the roll, 0 and
a step past either end; put back, no throw at 0 fails 22),
`player_vertical_pre` (the velocity and the depth a
unit either side of each bound, and no surface; put back, the depth's bound
taken at `>=` fails 31), `plane_depth_check` (the planes and the eye strewn
about each bound; put back, the water's bound taken at `<=` fails 21, the
crouch left out of the eye 217) and `player_restore` with `sub_80028e9c`
(every field they clear strewn; the facing under 0x800, since the port's
view yaw is the same angle in -0x800..0x7ff; put back, the MP not restored
fails 416, damage_scale left 275), `equip_armour` and `equip_weapon` with
`player_recalc_stats` inside them (stat 36, the skills, the curse, the
bonus timers, the weapon and the worn things, story flags 39, 45 and `0x61`
and the level block's byte 0 strewn, `held_item_record` as its one writer
leaves it; the weapon's model read and install are the engine's, stood in
for and unheard -- a stand-in named None; put back, the story byte at 0
fails 123 and 107), `new_character` (the player block, the equipment and
the spells' learnt bytes strewn; put back, the spells cleared before
equip_weapon instead of after fails 320), **420 of 420** cases each over every snapshot
-- `object_lerp` (420 of 420 over level 0, the place's arithmetic wrapped to
32 bits; put back unwrapped, 17 fail) -- and `reset_story_flags`, a static one, once a snapshot (21 of 21: each
writes 21 100 bytes), the port's level_state, flags and a fresh pack read
back at the game's addresses and the statics put back after
-- MEM's element may now be a dictionary's key (`caps`, `character`), and
MEM_WORKED's fields come out of the stretch around as well as out of the
inputs (the skills, the worn records, the spells' learnt bytes, the story
flags and the level block, which the port keeps in KFTalk and KFGame:
every case starts them blank, and the self-test puts them back after); the falls'
arms of `object_interpreter` (0x60, 0x61, 0x62), **200 of 200** each over
level 0's things, and the lid's (0x06) **300 of 300** with the chest's trap
and sound -- every byte of the records through the port's object table; an
arm is a `Spec` with `arm=True`, run as the loop runs it, its record the
case's context. A routine that keeps no state (`script` "static") is held by
what it writes through its pointers and its answer: `sub_80046dcc`, the aim,
**300 of 300**. And the loader, `load_object_placement` (`script` "objplace",
godot/objplace.gd): **56 of 56** -- each of the 28 levels as on the disc
(`mipsrun.level_setup`, the RAM just before the call), and once more with its
records strewn: every class the level's rows have on one record at least, the
layer, yaw, fine offsets and the eight kept bytes at random, bit 0x80 here
and there in the grid, the frame count, `objects_forced_present` and the
player (in one of the level's zones, mostly). The whole table is the case's
context; the grid's bytes the game read go in, and every byte of it the port
changes must be one the game wrote. Put back, a mark off by one fails 51 of
56, the zone's two bytes left out 47, the bob's height at +0x40 14, the
sliding wall's ends unswapped 6, a gate's flag 3. The light table's three
(`light_matrix_turn`, `light_table_reset`, `light_table_step`, static, over
godot/lighttable.gd) are held by what they write **seen rather than said**:
the self-test's `_written` runs the port's function twice over the case's
bytes, those it did not read filled 0x00 and then 0xff, and a byte that
comes out the same both times is one it wrote -- so a write the port makes
and the game does not shows, which a runner listing the bytes it expects
would hide (a step that ignores its word passed that way, and fails 8 of 30
now). Put back, a turn that reads its row before writing fails 88 of 300, a
reset a halfword short 126 of 126. `map_mark_seen` the same way (godot/map.gd,
200 of 200 over every level's own rectangles, walked cells strewn or walked
as a path, seen bits at random); put back, either table's bits counted from
the bottom fail 173, the rectangles' widths not halved 135.
`build_seq_index` and `seq_lookup` the same way (godot/seq.gd, 420 of 420 and
840 of 840 over the disc's index and table and strewn ones, seq_state strewn
first); put back, a run without its one more byte fails 373 of 420, 0x25 not
folded onto 7 36 of 840, the lines before one cleared one short 199. The
allocator (godot/heap.gd: `sub_8001939c` 420 of 420, `sub_80019454` 210 of
210, strewn heaps at ARGS) and `level_state_write` (godot/levelstate.gd store
over the port's encode, 252 of 252, the stack under the stream zeroed so the
word copied past its end is the port's zeros) the same way; put back, the
split at 0x800 fails 38 of 420 (only once cases sized a free block about the
split: before, none did), a run given back not made one 20, compaction not
telling the owner 138 and 6, a block given back with its owner kept 87, 104
and 25, the owners not moved back 252 of 252.
A static routine whose work is what it calls is held by the calls:
`sub_800305d8`, USE and the menu's button (godot/player.gd `use_and_menu`,
`pause_calls`, `menu_answered`), **420 of 420** over every snapshot -- the
player's state, the two words with the USE and menu slots of a scheme now
set and now not, the swing's clock, the block and `game_exit` strewn, its
eleven callees stood in for (`USE_STANDS`), `level_load` ending the load
after one to three rounds and `pause_menu` answering a thing, -1, -2, -3 or
another word (the case's `extra`); the self-test (`_against_use_menu`)
holds the port's calls to the game's in order, the rounds of the wait as
one, and `game_exit`'s word. Put back, the swing's clock untested and
`level_enter_anew`'s two last bytes swapped fail 90 of 420, the swap alone
14.
The creatures' table the same way: `actor_table_build` (godot/actortable.gd
build, with `actor_copy_kind` and `actor_stand_at_home`), **84 of 84** --
each of the 28 levels as `level_load` hands it over (`actor_rams`: the
loader's RAM with link 0 copied into `entity_table`) and twice strewn: the
records' category (3 and 4, the followers', among it), kind, flags, home
cell, floor, yaw, fine offsets and height, `-1` now and then, and of the
forty kinds the bytes the builder copies, flags 0x10 and 0x400 turned. The
floors are the game's own `collide_at_cell` over the level's grid and its
tile shapes, and in the port `KFCollision.at_cell` over the level's
`collNN.json` at the slot's radius and height; what the collision leaves of
its working (`COLLISION_WORK`) the Spec allows -- `_against_static` asks an
allowed byte of the port only when it wrote it. The strewn records keep off
the cells the object loader stamps (`_stamped_cells`), since the port's
collision is the grid after the loader and the builder runs before it
(BACKLOG.md §12). Put back, the yaw not negated fails 79 of 84, the
collision at the player's radius 22. `actor_table_clear` 42 of 42 over the
snapshots' tables. `entity_table_init` (godot/actortable.gd entity_init, **84 of 84**) over
the same levels' kinds as `level_load` copies them, and twice with the
sixteen words at `+0x38` strewn and now and then a kind's `+0` 0xff; the
self-test hands the port the forty records the case carries under what the
game read, so that a word past the kind ending the walk is one the port must
leave alone rather than a fill `_written` cannot see written. Put back, a
`-1` left as it is fails 81, the walk not stopped at 0xff all 84 (and none
before the records were handed over).
`actors_retire_marked` (godot/actors.gd retire_marked,
**210 of 210**) over the snapshots' creatures, a dozen slots a case strewn --
category, state, opcode and phase (3 and 0xf0, dying, mostly), `+0x70`, the
clock and the place -- the level's entry 19 (the word at level_hooks + 0x4c)
stood in by the case itself and logged with its slot; the self-test makes
actors.gd's rows of the case's table, each one's home through
`KFActorTable.stand_at_home` and the case's level's collision, stands in
`death_hook` and writes back what the rows are left with. Put back, the
clock's bound at 0x800 fails 14, the `+0x70` test dropped 110. **`mipsrun.level_setup` puts the level's tile shapes
now** (`tile_shapes`, entry 3n's second link): it left the snapshot's --
level 0's -- under every level's grid, which only these cases met; the
checks of the creatures stand collision in.
`save_serialise` the same way (godot/card.gd serialise, 84 of 84 over every
snapshot's RAM, its fields and blocks strewn now and then); put back, the
blocks never written fail 84 of 84, a field's last byte never written 84.
Beside it the self-test's `saves:` reads each save on the cards into the port
and writes it again (5 of 5 byte for byte, and 40 of 40 copies with half their
fields strewn). Put back, these fail all five saves:
* the pitch dropped;
* the practice;
* what is worn reversed;
* the minutes;
* the music for the brightness;
* the control scheme swapped;
* the kept fields not kept;
* seq_state or the lists' cursors not taken.

These fail only the strewn copies, since the cards' saves hold zeroes there:
* the light timers swapped;
* the roll dropped;
* the poison dropped.

The level states not flushed fail none: nothing is played between the read and
the write.

The same line holds the file and the card, 15 of 15:
* the five files, header and all, but for the writer's stack;
* the emulator's full card rebuilt from its files on a blank card;
* `blank` against the emulator's empty card;
* two new saves and one written over on a blank card, each card sealed and
  every save on it valid;
* the full card: a new save refused, and slot 3 written over.

Put back, each of these fails some:
* the experience's or the level's digits a character left;
* the next slot's icon;
* the slot's digit not put;
* the sum not in the header;
* no `MC` in the last frame;
* the last frame `0x52`;
* the name's digit lost;
* a frame not sealed;
* the free frames taken from the last;
* never full;
* the free numbers from 2. Put back,
the port's old flash before the knocks' test fails 119 of 2100 cases, the
silent throw 694, the throw zeroing the yaw's tilt 694, an `hp_add` that
never throws 133.

**`knock.py`** — what a blow does to the player after the HP, and the recording.

```
python3 tools/knock.py              the check, with the frames that differ
python3 tools/knock.py --game       apply_damage and the three it calls, against
                                    the game's own over every snapshot
python3 tools/knock.py 14 50        the push, shake and length of 14 on 50 HP
```

`apply_damage`'s push and shake, `player_move` (the mover while thrown), the
tilt spring that decides how long the player stays in state 0x10, and fall
damage (`t^3 / 118000`). Against `emu/bp16.lua`: **2 of 2** knock-backs last
the 28 frames a shake of 0x2a gives, **2 of 2** landings, **83 of 83** frames
land where the game put the player, the push predicted from the creature.
`aftermath` is `apply_damage` with `player_knock`, `player_knock_hard` and
`player_throw` as the fields they leave, and `--game` holds it to the game's
own: **1260 of 1260** runs, all of RAM but the stack; `export` writes 400 of
its hits into `knockcheck.json` for the self-test.

**`anim.py`** — a creature's animation: the vertex poses its clock picks.

```
python3 tools/anim.py 50            model 50's animations, segment by segment
python3 tools/anim.py --check       against every snapshot's actor caches
```

**11 of 11** awake creatures' caches hold the segment and start vertices it
builds; 3 snapshots' last drawn creature is its blend exactly. And
`vertex_check` runs GAME.EXE's own `model_vertex` over every snapshot's
loaded models -- the creatures' slots and the resident ones below `0x68`,
the objects past the first strewn -- against `model_vertex` here: 1260 of
1260 vertices, 1196 of them an object's own (`0x80 + k`). The export carries
each model's objects past the first, and a test model (`OBJECT_TEST_KEY`,
the resident `0x28` strewn) for the self-test.

**`effects.py`** — the effects a creature's volley throws, and the machine
that runs them: `effect_spawn`, `effect_driver` and the arms of `effect_tick`
for the spores (0x26), the bolts (0x1f, 0x22, 0x23, 0x24) and the puff a bolt
leaves (0x6f), over the 128 slots as the game lays them out; and `effect_aim`.

```
python3 tools/effects.py            against emu/bp26.lua, with what differs,
                                    and against the game's own code
python3 tools/effects.py --check    the counts alone
```

Against bp26: **118 of 118** spore frames, **118 of 118** strikes, 31 of 32
poison frames (the other resisted). Against the game's own `effect_spawn` and
`effect_driver`, run by `tools/mipsrun.py` over every snapshot: **189 of 189**
runs, **5144 of 5144** frames with all 128 slots byte for byte, **4284 of
4284** strikes handed the same; `effect_aim` **600 of 600**. `export` writes
`fxrecords.json` (`spell_table` off the disc) and `fxcheck.json`, the runs
with the world's answers in order, which `godot/selftest.gd` replays.

It has the healing and protecting spells' kinds too (0x17, 0x19, 0x1a, 0x1b,
0x1c, 0x1e: the marks, the heals, the cure, the sparkles, the lighting
pulse), which reach the player's fields, `rand` and the lighting records;
`magic_check` holds them to the game's own code with all three compared every
frame, **126 of 126** runs and **2698 of 2698** frames, and `fxcheck.json`
carries 24 such runs with the fields, the draws and the lighting calls.
And the fire ball (kind 0): `fire_check` stands `collide_query`, the sound and
`actor_attack_player` in on both sides (`StandIn`) and compares what each is
handed -- **168 of 168** runs, **914 of 914** frames, water laid under some
paths for the splash (kind 0x70); 24 runs in `fxcheck.json`. It takes a
kind, speed and arguments as `SPELLS_SENT` has them: Seath's sword's spell,
which splashes on water in flight, runs here too (**168 of 168**; with no
splash 137, a depth of 0x1f0 167).
`fire_world_check` lets the game's own `collide_query` answer, against
`RamWorld`'s, which now has the creatures (`spot_taken`, actor_spot_taken)
and leaves the planes in RAM: **210 of 210** runs, 2512 frames, 34 hits on
a creature.

`volley_check` runs `actor_animation_effects` itself over every snapshot's
creatures -- every arm from an `0x8002` entry at the player -- against
`volley_point` and `volley_fire`: 3687 of 3687 volleys alike (three a snapshot, and
915 more from an `0x8004` entry along a limb, `limb_point`, drawn from a stream of
their own so the rest are as they were), every slot and
creature, and it names the arms and kinds the machine has not. For the lob
(0x50, 0x53) it draws the player's last step at `0x801b2600` at random from
a stream of its own, so the lead is tried and the other arms draw as they
did; the export does the same and hands the step over as `pvx`..`pvz`. The
charge (0x55) goes from a plain entry instead -- a vertex, and the pointer
`actor_tick` would hand, at `SCRATCH_LIST` with the list's word at its +4
(`charge_setup`) -- and its `foe-` part (tag `charge`) puts the creature in
its volley and moves its clock 0xb4 a frame on both sides (`charge_tick`),
so the ball is held, grows and is thrown. Its world answers one more
question, `charger` (the creature's state, vertex, clock and angles),
recorded for the self-test like the rest. The `foe-`
parts of `spell_hit_check` send the kinds only creatures throw, each from a
creature near the player through the game's own `actor_animation_effects`
and the machine's `volley_fire`, and fly them end to end.

An arm of `effect_tick` hands its calls their arguments on its own frame, and
one of `effect_spawn`'s arms -- flash's second burst -- reads five more than
it is handed; so the machine lays the words each call `effect_tick` makes
itself into its frame (`out_words`, `spawn(..., direct=True)`), and the check
compares what the arm takes. `emu/bp28.lua` records the weapons' spells and
flash in play -- every live slot a frame, the creatures, `effect_spawn` with
its eight stack words and `effect_tick`'s outgoing ones -- for the check
against what was played that nothing has run yet (PLAYTEST.md).

**`weapon.py`** — the player's weapon: the swing, what it reaches, what a hit
does to a creature.

```
python3 tools/weapon.py             every weapon's swing, and the check
python3 tools/weapon.py 0 0         weapon 0 against level 0's kind 0
python3 tools/weapon.py --log       the bp25 recording, frame by frame
```

`held_item_tick`'s clock and meter, the probe `vec_rotate` walks, the damage
`actor_take_hit` makes (`((sum * strength / 5000) + 0x80) >> 4`), the flinch,
the death and the push, and the USE button's drain. Checked: **69 of 69**
awake creatures carry their kind's HP; against `emu/bp25.lua` **817 of 817**
weapon frames and **11 of 11** blows (`--log` for the detail). The weapons'
own spells (`magic_check`, in the check) run the game's own code over `a1`:
`swing_start` of both phases, `weapon_may_cast`, `spell_begin` and
`held_item_tick`'s charged-swing window, **200 of 200** each, on random
meters, weapons, unlocked bytes, stats, skills, MP, clocks, shots and buttons;
a window one frame off gives 194 of 200. And `player_turn` whole, a frame at a
time, for the combination (**400 of 400**: the time, the pointer, which swing
begins, magic A), and `held_item_tick` for the second swing, Seath's guard and
the flame rod (**400 of 400**: the clock, the times, the pause, the meter, the
guard, the spell begun, the fire ball and the blow's strength); a time of 19
instead of 20, a guard that keeps the clock, a blow time that does not move
on, a commit on `>` and a fire ball at any meter give 351, 385, 379, 377 and
383. And the bows (`bow_runs`): the bow's own model put into the hand as
`equip_weapon` puts it -- FDAT.T 0x62 + the bow written into `0x801b2598`
and the game's own `model_install(0x20)` run on it -- then `held_item_tick`
a frame at a time through a draw of 1 to 39 frames and its loosing, against
`bow()` over the effects machine (**1688 of 1688** frames: the swing,
`0x801b25a0`, the HP, the arrows, the throw and all 128 slots); an arrow
taken from the next vertex, and a loosing one step off in yaw, fail every
draw they touch. `bow_cases` hands 60 draws to the self-test in
`weapon.json`. And the refill between swings (`refill_check`):
`held_item_tick`'s idle frame over every snapshot, a weapon that is not a bow
with the clock -1, and the attack button, the pause, the stat, the meter and
what is on the arms (`0x801b25d7`: rai-jin, groundal arms, ichrius' gloves,
another or nothing) at random -- **420 of 420 runs**, the meter, the pause and
all of RAM but the stack; without the arms, 363. The swings in `weapon.json`
refill under each of the four arms in turn.

**`player.py`** — the player's stat block, from a snapshot or from the emulator.

```
python3 tools/player.py             # live
python3 tools/player.py chest1      # from out/snap/chest1.ram
```

## The world in three dimensions

**`collision.py`** — a software copy of `tile_collision`, and the harness that
proved it. Run it and it re-checks itself against the game's own answers in
`out/lua_bp13.log`; every logged call carrying the fifth argument is reproduced
exactly.

```
python3 tools/collision.py            check it against the game
python3 tools/collision.py walls 0    every wall plane on level 0
```

**`movement.py`** — the player's own movement. `bp15` is the one that matters:
it replays `out/lua_bp15.log`, the write watchpoint on the player's coordinates,
and reports how many of the game's own height stores the model reaches for. 48
of 48, and 15 of 15 falling frames exact.

```
python3 tools/movement.py bp15        check it against the game
python3 tools/movement.py             the same for player_move, from bp14
python3 tools/movement.py model       the constants, with their sources
python3 tools/movement.py fall 0      a drop, frame by frame
```

It also carries the game's own maths, because the movement needs it and
nothing else had a home for it: `game_sin` and `game_cos` off the quarter-wave
table, `isqrt` (which is one short on a perfect square, and that unit matters),
and now **`vec_angle`** — `0x80016ab8` with the CORDIC `arctan_unit` under it,
which nineteen routines use to turn towards something. It tracks a real `atan2`
to within 4.37 of 4096 units, which is the game's own table rounding rather
than slack in the copy, and `godot/collision.gd` reproduces it on 400 of 400
directions.

Two routines, and telling them apart cost two sessions. **`player_vertical`
(`0x8002ed60`)** is walking: a rate limiter towards the surface, not a physics
model. **`player_move` (`0x8002f320`)** runs only when you are thrown. And
`actor_move_horizontal` is neither — it moves the monsters, from the actor table
at `0x80185da8`, and their vertical is `actor_move_vertical` (`0x8004e330`).

**`tmd.py`** — the PlayStation model format. `RTMD.T[level]` is 240 tile models
and `cell[+5]` picks one per cell; `ITEM.T`, `MO.T` and `MOF.T` hold models too.
The summary reports vertex references that fall outside their object, which is
the check that matters — the references are byte offsets, not indices, and
reading them wrongly is silent otherwise.

```
python3 tools/tmd.py RTMD 0           what level 0's tiles contain
python3 tools/tmd.py RTMD 0 174 obj   one tile, written out as .obj
python3 tools/tmd.py MO 286 png       a model as a picture, to look at
python3 tools/tmd.py MO 305 png 1     just its second object
```

`png` is the cheap answer to "which model is this": orthographic, flat shaded,
textures ignored. It is what showed that `MO.T[286]` and `MO.T[287]` are one
treasure chest closed and open, that `MO.T[234]` is a padlock and not the
keyhole plate the notes called it, and that `MO.T[128]` — the thing hanging in
the air where the game hands you a sword — is a sword.

**`rtim.py`** — a level's textures. Not TIM files: blocks to be pushed into
video memory, each headed by its rect written twice. `FDAT.T` entry 96 is the
same kind of stream, sent once at game start, and it holds the objects' pages;
`level_vram` lays the level's blocks over it, the order the game uses.

```
python3 tools/rtim.py 0               the blocks
python3 tools/rtim.py 0 vram          rebuild VRAM (looks like noise, correctly)
python3 tools/rtim.py 0 page 7 0x7a00 one page through a CLUT -- brick and clay
python3 tools/rtim.py --check         the rebuilt VRAM against every snapshot,
                                      and what the title left on level 0's
```

**`level3d.py`** — the whole level as glTF, textures and a Godot project.
Level 0 comes out as 4637 cells, 42 788 triangles and 13 textures.

Textures go to `out/godot/tex/lv<NN>/`, one folder a level, because a page and
CLUT are different pixels on every level. They used to share one folder, written
only when missing, and after levels 1 to 14 had been built level 0's trees wore
another level's wall of statues. Everything -- geometry, objects, creatures,
gallery -- is cut from the one VRAM the disc's two streams build, so there is
one file per page and CLUT. The flat `tex/tex_*.png` files an older build left
behind are named only by the other levels' old glTFs, until those levels are
built again.

```
python3 tools/level3d.py 0
python3 tools/level3d.py 0 --cells 24    a corner of it, quickly
python3 tools/level3d.py 0 --obj         plain OBJ instead, for other viewers
```

The lighting is the game's own, computed the way the GTE does and baked into
vertex colours, so the scene carries **no lights at all** — adding one would
shade a level that is already shaded. Two things worth knowing, both learned the
hard way:

* **Axes.** The PlayStation has Y down and +Z away; both are negated, which is a
  half turn and not a mirror. Negating Y alone reflects the whole world left to
  right, and **no map or top-down check can see it** — they are symmetric under
  exactly that flip. It took someone who remembers the game to catch it.
* **`map_d` in an MTL is a transparency map.** Pointing it at the colour texture
  made every dark surface fade out, which read as missing floors.

It also writes **two** meshes. `level00.gltf` is the level, its node named
`-col` so Godot builds a collision body from it. `collision00.gltf` is the
game's *own* collision — the 1304 wall planes out of `collision.py`, drawn as
translucent quads and hidden until you press G. Where the two disagree is worth
looking at: a wall you can see through, or a room the geometry reaches and the
collision seals off.

In the project the game's buttons are on **the emulator's own keys** -- the
arrows, **X** CROSS, **Z** SQUARE, **D** CIRCLE, **S** TRIANGLE, **Q/R** L1/R1,
**A/F** L2/R2, Enter START, Backspace SELECT, as `emu/pcsx.json` has them -- with
the slots filled by scheme A and action scheme 3, the ones the player's save
uses, so X uses, Z attacks and D opens the menu in both windows. The port's own
keys keep off those: **F1** walks or flies, **F2** turns the distance
darkening off and on, **F3** is a test switch -- a hit does nothing to the
player but a flash (no HP, no status, no MP, no push or stun; what hits had
left taken off as it is turned on) and every blow or spell of the player's that reaches a creature takes all of
its HP, so it dies the game's way, its drops and experience with it
(`KFGame.test`) -- **G** shows the collision, **PgUp/PgDn**
rise and sink while flying, **Shift** hurries, **Escape** frees the mouse,
**F9** resyncs the compare, **F10** kills the nearest creature, **F11** learns
every spell the game can give -- the 25 in `skill_unlock`'s lists -- and
raises the MP to 999 (to try late spells on level 0). Flying passes through
everything on purpose — this level has rooms the game never lets you into. The
readout names the cell you are in, in the game's own numbering, so anything
found there can be pointed at in the data.

**`lighting.py`** — the 64 lighting records at `tile_look`, built the way
`light_table_reset` and `light_table_step` build them: each source's light
matrix, three quarter-turned copies of it, and its colour matrix.
`level3d.py` bakes vertex colours from it; it used to read a snapshot,
`out/tile_look.bin`, which it matches byte for byte. `model_light` is the
light `draw_model_plain` draws a model with -- its cell's class, a second
class some of the way, its own turn -- and `--light` holds it to the game's
own over every snapshot, register for register: 840 of 840; `export` writes
`lightcheck.json` for the self-test (`the light:`), and `tools/gdcoll.py`
puts the table and each cell's two classes in `collNN.json` for
`godot/light.gd`. `object_light` is what render_walk's object loop hands
it for an object -- the floor, the second class, how far, the angles with
0x800 on the yaw, none for a tree, and draw_model_lit's class 0 for a type
with `+3 & 8` -- and `--objects` holds it to the game's own loop over every
level: 1757 of 1757 draws; `level3d.py object_shade` bakes every object by
it.

And `--light` runs `held_light_check` beside it: `draw_held_item` over
every snapshot to its last light register, the player's place and layer at
random (half on a cell whose layers' classes differ), against the class of
the player's cell at its layer and `model_light` with no second class and
no turn -- 840 of 840 runs; layer 5 for both fails 134.

```
python3 tools/lighting.py --check   against out/tile_look.bin and every snapshot
python3 tools/lighting.py --light   model_light against the game's own draw_model_plain
                                    and draw_held_item
python3 tools/lighting.py --objects object_light against the game's own render_walk
                                    object loop, draw_model_plain and draw_model_lit
python3 tools/lighting.py --faces   the colour of every corner of a model's faces against
                                    the game's own draw_model_plain and model_prims
python3 tools/lighting.py --tiles   the colour of every corner of a tile, the fog
                                    in it, against the game's own draw_tile
python3 tools/lighting.py --sky     the sky's colours against the game's own
                                    draw_model_at_eye
```

`--faces` draws every third creature, object and prop of the disc with the
game's own routine, turned at random, and holds each packet it files to the
triangles `level3d.py emit_object` makes of the model, corner by corner:
30 560 of 30 560 over 195 models, 13 784 of them of more than one colour.
Models past 8000 units are left out: they reach into the fog, which has a
check of its own. Every other pose it draws again by the near walker (flag
0x40), whose pieces have to hold every corner the plain one files on the
screen, its place, texel and colour: 43 096 of 43 096. `--sky` does the
domes of the twelve levels that have one, by the class each has and by classes
at random, since the disc's own lights a dome evenly: 11 584 of 11 584.
`--tiles` does eight tiles of every level by either walker, under the classes
the levels' cells name: 1 705 of 1 705 faces of
`tile_prims`, 1 288 of them in the fog, and 5 488 of 5 488 pieces of
`draw_tmd_object`'s.

**Doors in the port.** The nine swinging doors of level 0 open with USE --
CROSS in the scheme the port starts with, **X** on the keyboard as in the
emulator -- swing, stand open,
and close again once nobody is in the doorway (`godot/doors.gd`). Each is its
own node in `objectsNN.gltf`, `dNNN` by slot, and `doorsNN.json` carries what
the swing needs. `emu/bp24.lua` records a door frame by frame for checking it.

The five lift doors of level 0 (opcodes 3 to 5, FORMATS.md "A door that
lifts") open with USE too: the wall drawn by the grid gives way to the door's
model, which rises by its animation, the doorway's collision opens at counter
0xc18, and after eighteen frames standing it drops once the doorway is clear.
The cells each door's tile table rewrites are drawn off the grid
(`godot/terrain.gd`); the model is `lNNN` in `objectsNN.gltf` and
sits in `doorsNN.json` with the cells and bytes of the two stamp tables.

Level 4's gates (opcode 2, FORMATS.md "A gate") are built the same way --
`lNNN`, rising by its animation -- and stamp their doorway from the level's
templates: open at counter 0xc18, shut again once it is clear. Gate 96 in cell
(38,23) opens to USE; the others wait for their pedestal's key. bp27 logs them
too (G, GQ and P lines: the gates, their doorway test, the pedestals), and
`doors.py` replays the G lines through `gate_step` and the loader's
`stamp_rect`; bp16 sends their state to the comparison.

```
python3 tools/doors.py              all three kinds against the recordings, with what differs
python3 tools/doors.py --check      the counts alone, and the double doors (below)
./emu/run.sh debug bp27.lua         a lift door or a gate frame by frame, into out/lua_bp27.log
```

**`gpuframe.py`** -- a frame's GPU primitives read back out of a RAM
snapshot: the ordering table `frame_begin` cleared and every packet linked
into it, decoded -- sprites, textured and flat quads and triangles, the
texture page set before each. A snapshot holds one buffer being filled and the
other as it was sent, so whatever a screen shows can be had as the game drew
it: `inv1` and `inv2` are the "use item" menu, 84 sprites and 32 quads.

```
python3 tools/gpuframe.py inv1           both buffers, by kind
python3 tools/gpuframe.py inv1 sprites   every sprite in drawing order
```

**`mapview.py`** -- the fairy's map view (thing 96), as the game's own
`sub_8001babc` draws it: each case puts a level, its rectangles, the seen
bits and walked cells at random, the player's place, the view's yaw, the
pulse and the boxes' byte into menu1's RAM, runs the routine with the disc,
its wait, the picture's upload and the pad stood in for, and keeps its first
frame's primitives and the seen bits it leaves. `--export` writes
`mapview.json` and `map/<level>.png` (`ITEM.T` 0x2d1 + level as it lies in
VRAM from (960, 256)); the self-test's `the map view:` holds `menu.gd
map_view` to them, 40 of 40 -- no model of this project's in between. Put
back, the arrow's place without its rounding towards 0 fails 12, the box
always blended 23, the eighth that does not wrap 4, the rectangles in the
other order 37. And the papers' view (`sub_8001b5c4`, things 95, 97..100)
the same way, 40 more frames over random brightness, `item/<entry>.png` the
three pages; put back, the page's brightness halved rather than quartered
fails 13, Lyn's letter at Leon's size 8, the arrow's division floored 1.
And Ichrius' key's choice (`sub_8001c030`): 20 first frames, and
`key_runs`, the routine run whole with `pad_read_latch` handing it scripted
words -- what it answers, how many words it took and the sounds -- 200 of
200 against `menu.gd key_press`; put back, a mark whose blue is its red
fails 20 frames, UP that reaches level 8's place 34 runs, LEFT from 9 to 8
27. And `view_runs`: the map's and the papers' views run whole on scripted
words against `view_model` -- the page read, the words taken (two frames,
then one a frame until one is not 0), the model's state word left 0, no
sound -- 200 of 200, 60 of them exported for `menu.gd view_press`.

**`cardq.py`** -- the card's question, `card_format_question`
(`0x80020560`), as the game's own draws and answers it over menu1, the pad
stood in for: 40 frames, each the first after a few words that turn
between "yes" and "no", with the pulses it was drawn with and the boxes'
byte at random; and 100 runs on scripted words, the answer, the words it
took and the sounds. `--export` writes `cardq.json`; the self-test's `the
card's question:` holds `menu.gd format_page` and `format_press` to them,
40 of 40 and 100 of 100. Put back, the confirm button one to the right
fails every frame, DOWN with no sound 34 runs. And the title's screen,
`read_overlay_arg2` run whole with the card, the listing, the list and the
pad stood in for: 120 runs, the boxes it hands `sub_8001eb3c` with their
lines, the waits, the sound, the list and the answer; the self-test's `the
title's screen:` holds `menu.gd title_way` and `title_box_args` to them,
120 of 120 (put back, CONTINUE taken for any choice but NEW fails 12, the
required box two narrower 21). `godot/titlecheck.gd`, after `worldcheck.gd`
in `level3d.py`, runs the screen end to end into the world. And 300 runs of
the question on a pad that changes a blank at a time, `pad_drain_press` and
`pad_read_latch` the game's own (`held_run`: PadRead answers the blank's
word, VSync and `frame_end` move to the next blank, `pad_wait_release`
waits blanks until nothing is held): every look at the pad and every read
at its blank, the sounds at theirs, the answer -- 1015 of the reads take a
word held through the drain's eight blanks. The self-test holds `menu.gd
pad_blank` to them, 300 of 300; put back, a drain of seven blanks passes 17.

**`sage.py`** -- the sage's choice, `sage_choose` (`0x80021aac`), as the
game's own draws and answers it over menu1, the turning model and the pad
stood in for: 40 frames over packs and guide's tables at random, each the
first after a few words that move the bar (an empty list going at the
first button, such a case is made again), and 80 runs on scripted words --
the answer, the words it took, the sounds and the guide's table it leaves.
`pages()` reads the switch's nineteen pages off GAME.EXE (for `ui.json`'s
`sage_pages`); `--export` writes `sage.json` and the pages it shows into
`read/`. The self-test's `the sage:` holds `menu.gd sage_list`, `panel`
mode 0xc and `sage_press` to them, 40 of 40 and 80 of 80; put back, a list
of the figures 4 and 5 fails 27 frames and 36 runs, the figure 3 for 4 53
runs.

**`records.py`** -- status/records' CONVERSATION, `text_pager`
(`0x8001d944`), as the game's own draws and runs it over menu1: tables and
seq_state strewn as `seq_lookup` leaves them, the disc's reads stood in for
(`read_entry_a` keeps the entries asked); 40 frames, each the last drawn
after a few words that move, and 100 runs on scripted words to the cancel
-- the words taken, the sounds, the `STALK.T` entries read. `--export`
writes `records.json`, `stalk/<entry>.png` (the lines, as `text_draw_page`
lays one at (960, 256)) and `stalk/face<id>.png` (the portraits, 8-bit, at
v 0xd0 of a 64 by 256 picture). The self-test's `the records:` holds
`menu.gd records_open`, `records_press` and `records_frame` to them, 40 of
40 and 100 of 100; put back, the shadow a pixel off and DOWN past the last
line fail 24 frames and 10 runs.

**`smith.py`** -- level 3's smith's choice, `smith_choose` (`0x80021d94`),
as the game's own draws and answers it over menu1, the pad and the turning
model stood in for: 40 frames over packs and storages at random, the first
after a few words that move the bar, and 100 runs on scripted words, the
prompt ("makeit", "cancel") among them -- the answer, the words it took,
the sounds and thing 124's counts after. `--export` writes `smith.json`;
the self-test's `the smith:` holds `menu.gd smith_list`, `panel` mode 0xc,
`smith_press` and `smith_take` to them, 40 of 40 and 100 of 100 (put back,
the counts without the storage and thing 124 taken from the storage first
fail 34 frames and 26 runs), and level 3's talker 8 held at the choice to
one that had it at once, 3 of 3.

**`pausescreen.py`** -- the PAUSE screen, `sub_8001a634` (START held in the
world), as the game's own draws and ends it over menu1, the pad and the
music stood in for: 40 frames, the boxes' byte at random, after a few words
that do not end it, and 100 runs on scripted words -- the pause's slot now
the scheme's START, now another bit -- with the music's three bytes
(`0x801b25dc`, `0x801b0a04`, `0x801b0a08`) strewn: the words it took, the
sounds, and its `cue_sound` and `0x80067acc` with their argument.
`--export` writes `pausescreen.json`; the self-test's `the PAUSE screen:`
holds `menu.gd pause_frame`, `pause_press` and `pause_music` to them, 40 of
40 and 100 of 100 (put back, the word drawn without its shadow fails 40 of
40 frames, the music cued for any word but 0 in `0x801b0a04` 30 of 100 runs).
It also draws `pause_menu`'s hidden cell readout, `sub_8001a9dc`, after
`frame_begin` over 40 levels and places strewn, into the same file
(`readout`); `menu.gd cell_readout` 40 of 40 (put back, the figures
without their leading zeroes fail 13).

**`ui.py`** -- the menus' drawing in Python, routine for routine: labels and
numbers in the 7-wide font, the plates and the frames out of the pieces at
`0x8007e588`, `ui_panel`'s lists, the button legend. It draws the "use item"
screen's 116 2D primitives exactly as the game filed them in `inv1` and `inv2`
(positions, UVs, CLUTs, pages, colours, depths and order), which is what the
port's menu is held to. `panel_check` lays the equipment screen's MAGIC and
BUTTON lists (`magic_list`, `button_list`) into menu1's RAM and runs the
game's own `ui_panel` over them in modes 4 and `0x10`, with and without the
prompt's `0x8000`: 80 of 80 frames alike; and the USE MAGIC screen's
(`use_magic_list`) in mode 2, 40 of 40, after running the game's own
`menu_use_magic` up to `list_place` to build the list itself
(`game_use_magic_list`, which stops it with a hook on its next call): 40 of
40 lists alike; and the storage's in mode 7, with the quantity, 40 of 40.
`panel_modes_check` runs it in every mode from 0 to `0x12` over lists
`any_panel_list` makes -- the MAGIC list's glyphs, the rest at random, mode
3's second column laid at `+0x28` -- with the quantity and the gold laid
in: 380 of 380; the export hands the port 38 of them.
**The menus' sounds**: `mipsrun.menu_cpu` stands in for `ui_sound` and
logs its every call in `mipsrun.HEARD` (and `game_sound` OPTION 1's
`sound_play` and the music's volume), the models say theirs in `ui.HEARD`,
and the screens' checks below compare the two lists with everything else --
so every run of them holds the sounds too.
`storage_check` runs the storage's two screens, `menu_store` and
`menu_take_out`, whole over menu1 -- `pad_read_latch` hooked to hand them a
scripted pad word at a time, the drawing, the models and the guide stood in
for -- against `storage_run` on random inventories, worn things and runs of
words: how each ends, the words read, both inventories, the quantity and
the cursor, 200 of 200, and the lists as they build them, 200 of 200.
`equip_screens_check` holds the equipment the same way: `menu_equipment`,
`ui_equip_page`, MAGIC's `sub_8001d0c4` and BUTTON's `sub_8001d3a0` run
whole against `equipment_page_run` and `equip_screen_run`, `ui_guide` and
the five routines that equip hooked to log their arguments among the
sounds, 2500 of 2500 runs; `use_magic_check` `menu_use_magic` against
`use_magic_run`, what it returns and the cursor among the rest, 2000 of 2000;
`pages_check` the five pages of lines (`pause_menu`, `menu_records`,
`item_menu`, `menu_system`, `menu_shop`) with their screens stood in for,
against `page_run`, 3000 of 3000;
`guide_runs_check` the guide run whole against `guide_run`, 150 of 150;
`prompt_check` `ui_prompt`'s frame for every kind 0..0xc against
`prompt_frame`, stopped at its first `frame_end`, 104 of 104.
`options_check` holds BUTTON CONFIG the same way: `options_page` against
the game's own `options_screen` for every scheme and row, 112 of 112
frames, and `menu_button_config` run whole on scripted words against
`button_config_press`, 120 of 120 runs. `export_cases` also runs the
game's own `apply_control_scheme` for all 28 pairs of schemes, which the
self-test holds `godot/pad.gd apply` to. `display_check` holds OPTION 2:
`display_page` against the game's own `sub_800252f4` and
`ui_display_values` for every value of the five, half with the panel solid,
72 of 72 frames (the second pulse, `gp+0x50`, laid in beside the first);
`menu_display` run whole on scripted words against `display_press`, 120 of
120 runs; and `panel_colours` against `panel_look`, 20 of 20. `sound_check`
does the same for OPTION 1: its page and sliders 48 of 48 frames, and
`menu_sound` run whole, 160 of 160 runs; `quit_check` QUIT GAME's frame, 8
of 8, and the question run whole, 100 of 100; `box_check` the message box,
4 of 4, run on a machine of its own because it draws its own two frames;
`load_check` LOAD's `save_title_numbers` on the card's saves and made-up
titles, 33 of 33 with the BIOS's file calls stood in for in Python, and
`ui_panel` mode 8, 40 of 40. `shop_check` holds the shops: their lists in
modes `0xd`, `0xa` and `0xb` against the game's own `ui_panel`, 45 of 45
frames, and `shop_buy` and `shop_sell` run whole for all five shops, 200 of
200 runs plus 5 of 5 aimed at shop 0's stock. `inn_check` holds the inn:
its page 4 of 4, the inn run whole 100 of 100, and both levels' night
hooks run out of their overlays, 24 of 24. `guide_check` holds the guide:
the `ITEM.T` page `sub_80024f88` asks for and its frame, 12 of 12;
`export_guide` writes the 331 pages into `out/godot/guide/`. `opening.py` now also transcodes
the eighteen dreams, `\DRM\D00..D17.S`, into `out/godot/opening/`.

```
python3 tools/ui.py            the use-item screen against both snapshots, both buffers
```

Its `export` writes `ui.json` and `ui/` for `godot/menu.gd`: the descriptors,
the label table, the item names, and every page the menus draw from under each
CLUT, split into the texels drawn solid and the STP ones a semi-transparent
primitive blends; and the primitive lists of a few screens, which the
self-test holds the port to.

**The info window.** The port's own text -- the cell and the player's
state, the buttons, the comparison with the emulator, and a log of what
happens (creatures waking and struck, doors, chests, things taken, gold,
lines said, banners) -- goes to a window of its own beside the game's
(`godot/info.gd`, F12 to show and hide it), so the game's screen holds only
what the game draws. With no display there is no window and the text goes
back onto the screen. The window manager gives it the focus when it opens,
and a key pressed there is handed on to the game's window: the pad reads
`Input`, which every window feeds, but the port's own keys (F1, F2, F9..F12,
G, Escape, Tab) come through the game window's `_unhandled_input`, and until
the hand-on they went nowhere while the game played on.

**Chests in the port.** `chests.py` is the small chest's lid (opcode 6), the
big chest (opcode 7), `object_give`'s frames and the falls of what a dying
creature leaves (opcodes 0x60 to 0x62) in Python; `godot/loot.gd` the
same in the port, with object_interact's arms for them, and
`godot/messages.gd` the banners (FORMATS.md, "Chests, and picking things
up" and "The banners"). The chests and the things to take are nodes of their
own, `kNNN` in `objectsNN.gltf`, with `lootNN.json` beside; `hud.py` writes
the banners' page (`msgpage.png`) and records (`messages.json`).

```
python3 tools/chests.py             the lid's path against every opened lid in the snapshots,
                                    the drops lying in them against the falls, Silviera's
                                    key on a pedestal (silv1 -> silv2, bp27's P lines)
python3 tools/chests.py --check     the counts alone
```

The pedestals of level 4 are here too (`put_key`, `pedestal_step`,
`use_state`): Silviera's key put down, its twenty frames onto the pedestal and
the gate's lock taking the mask; `godot/loot.gd` the same, with `find_object`
over every object `lootNN.json`'s `find` rows place.

`readables.py` also composes the page `load_entry` shows for a sign
(`read/N.png`, ITEM.T 0x96 + N), and runs the game's own `load_entry` whole over
pad words (`game`, `readcheck.json`) for `godot/document.gd`, which `loot.gd`'s
walk opens on USE.

**`talk.py`** -- a conversation as the player meets it: one call of
`script_interpreter` a USE, with the pc, the retry flag and the speaker kept
between calls; `godot/talk.gd` is the port, and `talk/N.png` its TALK.T
pages.

```
python3 tools/talk.py              level 0's talkers: what each USE shows
python3 tools/talk.py --check      bp21's recorded conversations, by successive calls
```

`tools/doors.py lift_step` is the arm, and `godot/selftest.gd` holds the
port to it (273 of 273 frames). Against the bp27 recording: 867 of 867
steps, and 35 frames held by a creature the log did not carry.

**The sky in the port.** `level3d.py` writes the level's class-0xf0 object --
the dome, model 44 of the resident bank -- as `skyNN.gltf`, and its class-0xe3
zones as `skyNN.json`; `godot/sky.gd` keeps the dome on the camera, behind
everything, and shows it while the zone the player stands in says so
(FORMATS.md, "The sky"). `shots.py inv1` is the check: the red clouds over
level 0's horizon, where they are in the game's screenshot.

**`hud.py`** — the panel in the top-left corner: GAME.EXE's sprite table at
`0x800819b4`, `render_frame`'s arithmetic for the digits and the meters, and
the page's pictures for the port (`hud.json`, `hud/`). The check reads the
table back out of each snapshot's RAM, where the game rewrites it every frame.

```
python3 tools/hud.py              the sprites, then the check
python3 tools/hud.py --check      520 of 520 fields over 13 snapshots
```

**`ai.py`** — what a creature does: the kinds' behaviour lists as
`entity_table_init` relocates them, the behaviour records, and (as it grows)
the machine that picks and runs them.

```
python3 tools/ai.py 0             a level's kinds and their behaviours' opcodes
python3 tools/ai.py --check       168 896 of 168 896 bytes, 69 of 69 actors,
                                  103 of 103 behaviour runs against bp16
python3 tools/ai.py --locked      every creature frame stepped from bp16's
                                  log: 8539 of 8933 land exactly
python3 tools/ai.py --arms        actor_tick's arms against the game's own, a
                                  frame at a time on every level: 52861 of
                                  52861 frames over 2240 runs, records changed
                                  to the opcodes no level holds among them;
                                  lob_to against sub_8004e27c and walk_home
                                  against sub_8004eaf0: 600 of 600 each
python3 tools/ai.py --tail        actor_tick's tail for a part and its leader,
                                  against the game's own: 840 of 840
python3 tools/ai.py --vertical    actor_move_vertical against the game's own:
                                  1680 of 1680 over every level's kinds, its
                                  two queries answered from a script
python3 tools/ai.py --anim-flag   why start_anim leaves the game's +2 out: the
                                  4 loads of 0x80199148 and 0x80199150, no
                                  store in any executable or overlay, 0 in 22
                                  of 22 snapshots
```

`--vertical` (2026-12-11) is the first check `actor_move_vertical` has had:
`arm_check` stands it in. Each case puts a creature of the level's kinds
anywhere, in a state of the four or another, with flags 4, 0x400 and the
two top bits the query carries either way and an arc's three halves, and
answers `collide_surface` and `collide_query` from a script -- the surface,
the layer's base and offset left where the game's own leave them -- while
`player_take_hit` is logged; the model's `v_surface` and `v_query` answer
the same. Put back, the flag 0x400 left out fails 168, the arc's layer
not written 36. `vertical_export` writes eight a level into
`aicheck.json` with the game's own answers, which the self-test holds
`godot/ai.gd move_vertical` to ("creature falls").

`--arms`' cases (`arm_cases`) put a creature of every level into a record
of its kind or one changed to another opcode -- with `force`, the opcodes in
turn, which `arm_export` uses every other case so that `aicheck.json` has
each, `arm_check` too -- give opcode 9's records a sane leap and 0x84's a
reach (`_strew_record`, within the record's own bytes) seven times in ten,
and start 9, 0xb, 0xe and 0x1b in one of their stages; `_patched` builds
the kind's records from one copy of the area with every change in, as RAM
has them. `_arm_game` stands in for the steps, the vertical move, the
blow, the sounds, `player_take_hit` (its eleven and the place),
`actor_vertex_point` (a script, `_vertex_script`) and `collide_query`,
logging each; a division by 0 the game traps (`break`) passes when the
model divides by 0 too. `lob_check` asks `sub_8004e27c` itself over 600
throws and keeps 200 of them for the self-test (`creature throws:`);
`home_check` asks `sub_8004eaf0` over 600.

`ai.py` also carries the machine itself -- `pick`, `tick`, the moves -- and
`export` writes `aiNN.json` for `godot/ai.gd`, with a run of one creature
(`run`) that the self-test repeats frame for frame. `hold_check` (in
`--check`) holds the flinch and the death, held by bortecth's bit 0x800 and
not, to the game's own `actor_tick` run by `tools/mipsrun.py` on every
snapshot's awake creatures: **1680 of 1680**; `aiNN.json` for level 0
carries 1500 such cases (`holds`) for the self-test. `tail_check` (`--tail`,
in `--check` too) runs `actor_tick` from its tail (`0x80052c14`) with a part
in `$s3` and its leader in `actor_leader`, `actor_vertex_point`,
`collide_query` and `actor_switch_op` stood in for, and holds `follow` to
it; `aicheck.json` carries 160 of `follow`'s cases (`tails`) for the
self-test (`creature parts:`).

**`compass.py`** — the ball in the top-right corner: its records, the model
(`modelbank.load(0)`, entry 97 block 9), the library's `RotMatrix` with its own
table, the spring that swings it, and `compass.json` with the page for the
port.

```
python3 tools/compass.py --check  the switches, pitches and twin yaws: 105 of 105
python3 tools/compass.py --quads  the quads NCLIP lets through, at every pitch
                                  and yaw: their shapes, and what Godot's
                                  triangulation made of them as one polygon
```

**`menumodel.py`** — the thing the menus' lists turn (FORMATS.md, "The thing
the lists turn"): `ITEM.T`'s models, `sub_8004290c`'s vertex pass by the GTE's
own arithmetic (RTPS with its divide, NCLIP, NCDS and NCDT) and
`model_prims(0, 0x64)`, held to the five snapshots with a model up, both
buffers of each -- the console's own packets; `--godot` writes
`menumodel.json`, the item pages into `ui/` and `menumodel_cases.json`, which
the self-test holds `godot/menumodel.gd draw` to (`menus: the turning model`).

```
python3 tools/menumodel.py          10 of 10 buffers packet for packet, 1759 packets
python3 tools/menumodel.py --godot DIR
```

**`picture.py`** — a frame the game's own code draws, faces and all, beside the
port's window of the same frame, on any level, with no snapshot and no emulator.

```
python3 tools/picture.py 4 17 --count 2           two frames each of levels 4 and 17
python3 tools/picture.py 4 --only spell --seed 5  worldframe.py's kinds and seeds
python3 tools/picture.py 4 --project out/x -j 6   another build, six windows side by side
python3 tools/picture.py --game 4                 the game's alone
python3 tools/picture.py --ready                  the disc's models as 0x8003591c leaves them, a step of --check
python3 tools/picture.py 0 --count 6 --seed 61 --hold 40    fails past 40 cells of 1200 apart; build.py runs it after the Godot step
```

A sequence of `worldframe.py`'s puts both sides in the same state; the game's
`render_frame` then runs whole and `paint` is the GPU. It needs `kwin_wayland`, whose
screen nobody sees, about a second a frame, and writes `out/pictures/KIND_SEED_LEVEL_N.png`:
the game, the port, and how far each cell of 8 by 8 dots is from the other's. A line
a frame, the furthest first; past 24 of 255 a cell looks otherwise. What
is left there now is mostly faces close to the eye, which the console drops.

**`shots.py`** — the port rendered from where each snapshot's screenshot was
taken, beside the screenshot.

```
python3 tools/shots.py            every snapshot on the level out/godot holds
python3 tools/shots.py b chest1   just those, into out/shots/b.png and chest1.png
KF_LEVEL=4 python3 tools/shots.py --out out/x     another level than the project was last set to
python3 tools/shots.py --virtual  the same with no window (kwin_wayland's own
                                  screen in memory); --out DIR another build
```

Each snapshot's RAM holds the camera -- `player_pos`, the facing, the pitch -- so
this puts the port's camera there and renders a frame: the game's 320x240
doubled on the left, the port on the right. It opens a window for a second or
two, since Godot renders nothing headless, and it writes inside the project
first because a snap-installed Godot may write nowhere else. It found a door
inside its wall, a potion in front of a chest the game keeps closed, and water
drawn solid; it is the check to run after anything that changes how the level
looks, before asking a person to.

**`objload.py`** — `load_object_placement`, transcribed: the object table and
the grid as the game leaves them after loading a level.

```
python3 tools/objload.py 0          every record: class, opcode, angles, scale, drawn
python3 tools/objload.py --check    field by field against every snapshot with a level
python3 tools/objload.py --table    every byte of the table, against the game's own loader
```

`Load.table()` is the whole object table, 396 slots of 0x44 bytes, and
`--table` holds it to the game's own `load_object_placement` on every level:
**753 984 of 753 984 bytes** (the frame count the loader reads, `vblank`, the
snapshot's).

`level3d.py`, `collision.py` and `gallery.py` take the grid, the angles, the
scale and whether an object is drawn from it, for every level, where they used
to borrow a level-0 snapshot for three of those and have no doors in the grid
of any other level. The check reports angles, scale, position and opcode exact
wherever play has not moved the object, and the grid exact outside the
occupancy count on every snapshot taken before a door was opened.

**`gltf.py`** — the glTF writer behind it. OBJ was abandoned because it cannot
carry vertex colours in a form Godot reads, and the baked lighting is the whole
point.

**`replay.py`** — plays a recorded session back through the model and says where
the two part company, with a number.

```
./emu/run.sh debug bp16.lua      record: play normally for a minute
python3 tools/replay.py          then replay it
```

`emu/bp16.lua` writes one line a frame — the buttons and the whole player state,
and since 2026-09-25 `vb=`, the game's own count of vertical blanks, from which
the replay reports how many blanks each frame took: four is the game's pace, 15
a second (`frame_limit`), and more is a frame that overran. With the same count
in `live.txt`, the port's compare readout shows the game's frame rate live.
Since 2026-09-26 it also writes `act=`, every awake creature within 0x3000 of
the player as `slot:x:y:z:radius:height:flags:b0e:lift`, and the replay puts
them in the player's way (`movement.actor_spot_taken`).
The replay runs three **rungs**, each releasing one layer of the model, and each
in two modes. **Locked** resets to the game's own state every frame, so each
disagreement is its own bug and carries the cell to go and look at. **Free**
carries its own position and reports the first drift and the worst — the honest
end-to-end test, and a useless diagnostic on its own, because after the first
mistake every later frame is wrong for a reason that has nothing to do with it.

The rungs: **height only** gives the game's ground move and asks about Y alone;
**ground and height** gives the facing and speed and computes the step;
**from the buttons** derives the speed too. The facing is the game's in all
three — the turn rate is in `0x8002fe1c` and is not transcribed, and putting an
unread layer under a checked one would spoil the point of the ladder.

It also replays the run -- `player_controller`'s caps and `player_turn`'s
flag, USE held two frames (FORMATS "The run: USE held") -- over every logged
cap, 150 129 of 150 129, and `export_caps` writes those frames to
`runcheck.json` for the self-test.

`player_horizontal` is in whole -- the objects, a steep ramp's push, the
ceiling -- and rung 2 stands at 124 891 of 125 116. A run in player state 0x10
is a knock-back and goes through `tools/knock.py`'s frame, the push predicted
from the creature that struck. The output counts what is left in three heaps
rather than one total: a **swinging door** near the player (its shove and its
restamped grid are not in a recording of the player alone), a step the model
**turned away at a wall** where the game did not, and a **clear step** the
model took whole and the game did not -- creatures in the sessions from before
bp16 logged where they stood.

### More than one level

`python3 tools/level3d.py N` adds level N's world to `out/godot` -- its
`worldNN.tscn` and data beside the others' -- and makes it the one the project
starts in. Build the others first and level 0 last:

```
python3 tools/level3d.py 4
python3 tools/level3d.py 0
```

and the port walks from level 0 into level 4 and back (`godot/crossing.gd`).

Most of a build is not the level. Six exports run the game's own code over
their cases through `mipsrun.py` and write the same files whatever the level:
`against`, `mapview`, `smith`, `records`, `sage` and `cardq` (`CASE_EXPORTS`).
One after another they were 300 of a build's 340 seconds, and the 27 levels
built in a row on 2026-12-24 took 2.6 hours to make the same six files 27
times. Now each runs in a process of its own, forked before the meshes, so
a build takes about as long as the slowest of them (`against`; level 0 in
103 seconds). The six still go through `case_export`, which names each
`module.export`, so `build.py --changed` still takes an edit to one of them to
the self-test. `--level-only` leaves them out: the level alone, in about a
minute (69 seconds for level 1), and the files of the last whole build stand.
To build every level, give the others `--level-only` and build level 0 last
without it:

```
for lv in $(seq 1 27); do python3 tools/level3d.py $lv --level-only --no-check; done
python3 tools/level3d.py 0
```

A level whose faces sample VRAM its own `RTIM.T` leaves alone -- 4, 9, 11, 12
and 26, over the texels `sampled` reads off its glTFs -- also gets
`retexNN.json` and `tex/lvNN/setK/` (`retextures`): those textures as they
come out over each other level that writes any of them and, on 12, each set its
crossings load alone (slots 143 and 144, `RTIM.T` 40 and 41), for
crossing.gd and scroll.gd to swap (FORMATS.md, "What the level block's five
bytes load"). Some ten seconds for each of these.
`python3 tools/crossing.py` lists every level's crossings; `--check` holds the
reading to the crossings bp16 recorded, and reads off the walk what a change
of level writes into the player's block (`player_check`: the place and
`spawn_anywhere`, nothing else, over the 114 routines it reaches).

### Running the game's own code

`tools/mipsrun.py` runs GAME.EXE's routines over a RAM snapshot -- an R3000's
integer instructions, delay slots, RAM and scratchpad, with ClearOTagR, the
sound and the pad stood in for. `frame(ram, [(routine, args...), ...])` runs
`frame_begin` and the routines and returns the frame they built, as
`tools/gpuframe.py` reads it; `cpu.watch[addr] = fn` traces a call without
taking it over. `--check` draws `menu1`'s main page again from the snapshot
and holds it to the frame the snapshot carries. The menus' self-test cases
for screens nobody has a snapshot of come from it (`tools/ui.py export`).

It has as much of the GTE as the object code asks for -- the registers, the
moves and MVMVA, which `ApplyMatrixLV` and so `vec_rotate` are -- and
`object_arm(cpu, slot)` runs one object's arm of `object_interpreter`, the
registers its loop sets up, to the loop's continue; `cpu.hooks[addr] = fn`
answers for a routine (`collide_query`, say) from a script. That is how the
gates and the pedestals are held to the game without a recording:
`tools/doors.py gate_game_check` and `tools/chests.py pedestal_game_check`
run their arms over `silv1` a frame at a time beside the models, and the
hidden wall over `a1`. `level_cpu(lv)` loads any level into a snapshot's RAM
by the game's own `load_object_placement` -- its grid, type rows, overlay
and entry `3n + 1` put where `level_load` puts them -- which is how
`tools/objload.py --check` holds the loader model to the game on all 28
levels.

```
python3 tools/mipsrun.py --check
```

**`routines.py`** asks the small routines themselves -- the sine and cosine,
`vec_angle`, `ratan2`, `arctan_unit`, the square root, `in_range`,
`in_range_3d`, `in_oriented_rect`, `facing_test`, `approach`, `fixed_madd`,
`angle_approach`, `spring_to`, `angle_lerp`, `vec_length_2d`,
`vec_length_3d`, `vec_to_angles` (the three halfwords it writes),
`has_item` (`KFLevelIn`'s over the bytes and `KFItems`' both),
`kind_behaviour_with_op` (sixteen slots of records, an empty one among them
now and then with records after it), the creatures' angle test
(`sub_80016a78`), `vec_scale` (in place), `meter_gain`,
`creature_type_damage`, `player_in_rect`, `game_sqrt12` and
the creatures' lob, `lob_solve` (its
answer and the two words it writes, primed so that a call with no throw
shows it wrote nothing) -- 20 163 calls over `a1`, corners and all, and writes
the game's answers to `routinecheck.json`; `godot/selftest.gd` puts each to
the port's copy (`routines:`). It found the port's height test ignoring the
`0xffff` that tells `in_range` to skip it; `in_range_3d` went in after orladin
found it answering less than 0 within the target's own radius, where the game
answers 0. The twelve after `fixed_madd` came in on 2026-12-23 -- six when the
port's two and three copies of each were folded into one (BACKLOG.md, "One
routine, one copy") -- on a generator of their own so that the older cases
stayed as they were. `has_item` found `KFLevelIn`'s answering the sum of the
two counts, where the game answers 0 or 1. Three more since 2026-12-24, which
the port had written inline where it used them: `sub_80016d0c` (b within
`below` under a or `above` over it -- actor_behaviour's height test; the
bounds a unit either side), `random_spread` (rand stood in, its two draws
fed; an n past what a word's product holds) and `vec_madd_s16` (three
words plus three halfwords, as the game holds them, times k) -- 300 of 300
each, `KFCreatureAI.within`, `random_spread` and `vec_madd_s16` now at every
place the port did them. Put back, the bound taken at `<=` fails 21, the
product's low word not kept 34, the halfwords unsigned 230. And
`collide_target` (`target_cases`): the game's own over every solid object of
the 28 levels, each loaded by the game's own load_object_placement
(`mipsrun.level_cpu`), each row the record and its type row with what the
routine left -- 2115 of 2115 against `player.gd collide_target`; put back,
the height scaled as the record's `+0xc` is fails 790. And `sub_8005bbf4`
(`effect_free_cases`), game_main's freeing of the 128 effect slots, over
them strewn at random: 3 of 3 tables byte for byte against `effects.gd
free_all`; put back, a byte more cleared fails all three. And `angle_diff`
and `angle_past`, two angles of any size with the half turn between them a
unit either side, 300 of 300 each against `KFCreatureAI`'s; the bound
taken at 0x800 fails the creatures' runs before the routines are reached.
And `sub_80015354` (`sound_end_cases`), the sound's end at game_main's
exits, over the music's two words and the 0xb3 slots' bank ids strewn, the
library stood in for and logged: 40 of 40 against `KFAudio.sound_end` on a
spy library -- the music's three calls, the banks it closes, the slots it
leaves at -1 and SsEnd; the music left open fails 15. And
`actor_spot_taken` and `actor_in_range` (`spot_cases`): the two hundred
slots put down but one to eight strewn about a point -- up or not, dying,
model 0x6e, the flags at random with 0x10 (the leader's index, the lift)
and 0x400000 (the kind's +0 0x6a or not) -- the mask, the creature acting
and the index strewn, `actor_vertex_point` stood in by an offset each
keeps: 600 of 600 against `actors.gd first_at`, the slot answered and the
vertices asked, in order, for both; put back, vertex 0 for every kind
fails 138. And `player_step_distances` (`step_cases`), `player_walk`'s
tail run on a frame laid as `player_walk`'s, the speeds strewn to the
limits of a halfword and the facing, `player_horizontal` stood in: 600 of
600 against `player.gd step_distances`, the two calls' angles and
distances and the magnitude; the root left a word fails 55. And
`object_collide` (`object_cases`) over every level's table as its loader
leaves it, a few records hidden, emptied, rescaled or moved, a point near
a shaped object or anywhere, the asker's size and `current_object`
strewn; the 28 tables and type rows go into `routinecheck.json` once
(`object_levels`): 1400 of 1400 against `collision.gd object_collide`; the
rectangle turned by `+0x24` fails 19. And `object_in_view`
(`in_view_cases`), a place, two extents and the eye's cell strewn, the
bounds and a cell either side among them: 600 of 600 against `view.gd
object_in_view`; a strict bound fails 142. And two the port had inside
others: `effect_half_back` (`half_back_cases`), the fire ball's step back by
half its velocity, over strewn places and velocities, 300 of 300 against
`effects.gd _half_back` (rounded down rather than toward zero, the
effects' runs fail 62 first); and `sprite_digit` for every byte, 256 of
256 against `messages.gd sprite_digit` (not kept to a byte fails 224).
And `rot_matrix_z`, matrix_from_angles' third, over strewn angles: 600 of
600 against `collision.gd rot_matrix_z` (the sine's sign flipped, the
self-test's light fails on its object cases first).
And object_interpreter's switch and walk (`dispatch_cases`, `walk_trace`):
the game's table entry for every opcode, 236 of 236 against `objects.gd
arm_of`; and the game's own walk for one frame over every level's table
as its loader leaves it, the arms running as they do (sound_play stood
in), the first arm each live slot reaches -- 28 of 28 levels slot for slot
against `objects.gd walk_plan`. Put back, opcode 9 sent to the level's
entry fails 1 and 23. And actor_tick_driver's phantoms
(`phantom_cases`): its stretch from `0x80052fd8` over a creature, the model,
the worn slots and the MP strewn: 300 of 300 against `actors.gd
_phantoms`; the MP not asked fails 42. And the effects' four matrices
(`draw_matrix_cases`): `render_walk`'s loop over slot 0, after
`view_pose_set` has laid a strewn view, run until `draw_model_plain` has
loaded the GTE (`0x8003ee00`), each of the four `+8 & 0xc` with strewn
places, turns and scales: 400 of 400 against `effects.gd draw_transform`
through the camera `player.gd eye_basis` makes, back in the eye's space
(the rotation within 20 of 4096, the translation within three thousandths of
the distance); hand_matrix's pitch left out fails 73, the view's 0x800
left out 100, the eye's space drawn as the screen's 100. The same runs hold
the light, `fog_range_set` stood in for: the floor, the second class, how
far and `player_layer` strewn, half the places (for 0xc the eyes) in
level 0's 166 cells whose two floors' classes differ, the light and colour
matrices, the background and the near and far exactly against `effects.gd
light_of` -- 400 of 400; 0xc lit by the place fails 23, the floor not
asked 34. And which object of its model an effect is drawn as
(`effect_object_cases`): the loop run on into `draw_model_plain` until it
has chosen, the object header at `0x1f800024` or `model_animate`'s answer,
every model of the bank and any `+4` it has an object or an animation for:
300 of 300 against `effects.gd object_of`. And the creatures' matrices
(`creature_draw_cases`): the creature loop over a1's first awake creature
(a1 afresh: the cases before it leave the creatures' table as they need
it), run until `draw_model_plain` has its matrix in the GTE, the flag 0x20
set or not and the angles, the scale, the place and the view strewn: 300 of
300 against `actors.gd draw_transform_of`; the flag drawn unturned in the
world fails 157. The same runs hold the creatures' light: the floor, the
second class and how far strewn, half the places in the cells whose floors'
classes differ, the light and colour matrices, the background and the near
and far exactly against `actors.gd light_of` -- 300 of 300; the floor not
asked fails 41. And the compass ball's spring (`compass_cases`):
render_frame's stretch from `0x80042438`, the style, the velocity, the
ball's yaw and the view's strewn: 300 of 300 against `compass.gd spring`;
the eighth without its rounding fails 117. And the hand's matrix
(`held_cases`): `draw_held_item` run until its matrix is in the GTE, the
record's angles and place strewn: 300 of 300 against `held.gd
hand_transform`; the yaw the other way fails 204. And `message_tick`
(`message_cases`): its state, the ring, the take, the hold, the brightness,
the amounts and the sprites strewn, 600 of 600 against `messages.gd tick`.
And `player_look` (`look_cases`): the held buttons (a1's own binds), the
turn's cap and rate, the facing, the pitch and its rate strewn, 600 of 600
against `player.gd turn_step` and `look_step`. And `vec_rotate`
(`vec_rotate_cases`): the angles and a vector of halfwords strewn -- what
the symbols call ApplyMatrixLV takes three halfwords -- 600 of 600 against
`weapon.gd vec_rotate`, exactly. And the damage a creature takes
(`creature_damage_cases`): `actor_take_hit` run until its damage is made,
over a1 afresh, the stat, the attacks, the kind's defences and the
strength strewn: 400 of 400 against `weapon.gd creature_damage`; the
product taken whole, past a word, fails 25. And the push it gives
(`knock_cases`): the stretch from `0x8004ccfc` over a creature laid at
scratch, the damage, the weight, the point, the place and the height
strewn: 400 of 400 against `weapon.gd knock`. And the fall's damage
(`fall_cases`): `player_vertical`'s stretch from `0x8002ef80` over every
landing velocity from 0x1e0 to 0x3ff and a sweep to 0x7fff, `apply_damage`
stood in for: 1084 of 1084 against `player.gd fall_damage`. And
`camera_pose` (`pose_cases`): the place, the bob, the crouch and the angles
strewn, 300 of 300 against `game.gd camera_pose`. And the creatures'
clocks (`clock_cases`): `actor_clock`, its wrapping twin and
`actor_clock_passed` over strewn clocks, rates, steps and times, 900 of 900
against `ai.gd clock`, `clock_loop` and `clock_passed`. And the blow's
probe step (`probe_cases`): `held_item_tick`'s stretch from `0x8002dbd8`
over strewn pitches, facings and reaches, 400 of 400 against `weapon.gd
probe`. And `object_give_point` (`give_point_cases`): the offset, the
pitch, the facing, dy, dz and the place strewn, 400 of 400 against `loot.gd
eye_point`. And `key_test` (`key_test_cases`): an object's opcode, state
and lock and the key strewn, 600 of 600 against `loot.gd key_test`. And
the map's mark of the cell walked (`map_walk_cases`): `player_controller`'s
stretch from `0x80031010`, `level_change_busy`, its phase and the place
strewn, 600 of 600 against `map.gd walk`. And a flier's animation
(`fly_anim_cases`): `sub_8004f008` over a creature's turn, climb,
animation, clock and step and the five animations and the rate it is
handed, 600 of 600 against `ai.gd fly_anim`. And a movie's name (`movie_name_cases`):
`str_play`'s stretch from `0x80060fd4`, every first byte of a record and
`rand` anywhere, 356 of 356 against `crossing.gd movie_path`. And the way
out (`exit_cases`): `game_main`'s test of the word at `$gp+0x1e4` and its
three arms, the shell's two bytes after, 40 of 40 against `game.gd
exit_to`. And a cell drawn (`draw_tile_cases`): `draw_tile` over a cell
strewn, under a view strewn, its two ways to the primitives caught -- the
object, the matrix, the light, 300 of 300 against `terrain.gd place` and
`light_of`. It found `actor_clock_passed`
reading the step as a signed halfword: after a rate of -0x8000 nothing
passes. `clock_cases` now strews steps of 0x8000 and past, where the old
unsigned reading fails 16 of 300. And `actor_switch` (`switch_cases`): a
creature's opcode, phase and opcode before strewn, a record or none, 300
of 300 against `ai.gd switch_to`; the behaviour a woken creature enters by
(`entrance_cases`): `actor_activate`'s stretch from `0x8004c3bc` over
sixteen slots of strewn opcodes, 300 of 300 against `ai.gd entrance`; and
`item_list` (`item_list_cases`): strewn packs and ranges, 300 of 300
against `menu.gd item_list`'s answer, ids and counts. And a fountain's
flash (`flash_cases`): `sub_8005d948` with each frame's work stood in for
and `sub_8003d8ec` caught, the step and the two colours strewn, 300 of 300
against `fountains.gd flash_frames` -- each frame's colour, the count, and
the share and mode `player.gd flash_frame` adds at. And a crossing's
shift (`shift_cases`): `level_load`'s stretch from `0x800184ec` through
`world_shift`, on a machine of its own, `crossing_shift`'s three bytes and
the player's place strewn, 300 of 300 against `crossing.gd shifted`. And
`list_place` (`list_place_cases`): a list's count, rows and what it held
before and the index strewn, 300 of 300 against `menu.gd place`. And
`equip_names` (`equip_names_cases`): the weapon, the three in hand and the
seven worn strewn, 300 of 300 against `menu.gd equip_names`, name for name.
And `actor_turn` (`turn_cases`): a creature's yaw and turn rate and the
aim, the most and the step strewn, 600 of 600 against `ai.gd turn`. And
`rand_score` (`rand_score_cases`): `rand` stood in for by two strewn
numbers and x strewn, 300 of 300 against `ai.gd rand_score`. And
`actor_switch_op` (`switch_op_cases`): on a machine of its own, a kind's
sixteen slots and the opcode asked strewn, 300 of 300 against `ai.gd
switch_op`; `kind_behaviour_with_op`'s cases ask past a byte now and then,
where only the low byte is sought. And `select_cell_layer`
(`cell_layer_cases`): a place in the grid, a height and the cell's two
layers' heights strewn, 600 of 600 against `collision.gd _layer` and the
base height `query` takes from it. And `actor_brake`, `actor_drive` and
`actor_walk_to` (`moves_cases`): `actor_move_horizontal` stood in for, a
creature's state, velocity, yaw and rate and the arguments strewn, 900 of
900 against `ai.gd brake`, `drive` and `walk_to`, with the self-test's
`StubAI` standing in for the move. And the walk home, a flier's move and
its flight (`flier_cases`): `sub_8004eaf0`, `sub_8004ec08` and
`sub_8004ed50` with `actor_move_horizontal` and `collide_query` stood in
for, each answering a strewn word, 600 of 600 against `ai.gd walk_home`,
`fly_move` and `fly_to`. And `actor_move_3d` (`move3d_cases`):
`collide_query` stood in for, answering four strewn words in turn, a
creature's place and velocities strewn, 400 of 400 against `ai.gd move_3d`.
And `find_free_slot` (`free_slot_cases`): on a machine of its own, the
start, the count, the counter (-1 among them) and each slot's type and age
strewn, 400 of 400 against `levelin.gd free_slot` and `useitem.gd
free_slot` both, and the 223 of ten slots against `loot.gd free_slot`. And
`sub_8004485c` (`objects_clear_cases`): the object
table laid with three patterns and the drop counters not 0, every byte it
changes and the counters, 3 of 3 against `objtable.gd objects_clear` and
`loot.gd clear_drop_counts`. And `announce` (`announce_cases`): the
message ring, its put index and the amounts and the code and value
strewn, 400 of 400 against `messages.gd announce`. And `actor_wake`
(`wake_cases`): on a machine of its own, `rand` and `grid_mark` stood in
for, a creature's every field it might touch and its kind's strewn, 300 of
300 against `ai.gd wake` -- what it clears, what it leaves, the light. And
two stretches of `actor_tick` (`tint_cases`): the tint taken off and the
fading, first frame and later, over a creature's model byte, flags and
light bytes, 600 of 600 against `ai.gd _untint` and `_fade_out`. And the
volley (`volley_cases`): `actor_tick`'s stretch from `0x80052484` with
`actor_animation_effects` stood in for, each call caught, over strewn lists
of every entry, 300 of 300 against `ai.gd volley`. And `collide_surface`
(`surface_cases`): the game's own over level 0's collision as the snapshot
holds it, places, heights, radii and heights strewn, 600 of 600 against
`collision.gd surface_of` over the port's level 0 -- the surface and the
layer (always the second on level 0, whose cells keep their height there
alone). And the same for a creature (`creature_surface_cases`): at level
0's water, its height with its flags' two bits in the top, 600 of 600
against `ai.gd v_surface`; and `collide_wrapper_actor` as a creature's
probes ask it (`probe_floor_cases`), half at the water, 600 of 600 against
`ai.gd _floor_at`; and `collide_query` as a creature asks it
(`creature_query_cases`), no creature in the table and the player far off,
600 of 600 against `ai.gd _query`'s tiles and fence; and with others about,
their marks laid by the game's own `grid_mark` (`creature_others_cases`),
600 of 600 against the whole of it. And whole moves, each with its own
queries: a creature's step (`creature_step_cases`, `actor_move_horizontal`,
900 of 900 against `ai.gd move_horizontal`), and the player's step and
height on eight levels as the game's loader leaves them
(`player_move_cases`, `player_horizontal` and `player_vertical`, 480 of 480
each against `player.gd _horizontal`, `_move` and `_bob`, and a throw's
move and the place a level is entered at, `player_move` 480 of 480 against
`_push` and `place_player_on_terrain` 240 of 240; the points of a
creature's body (`creature_point_cases`, `actor_vertex_point` and
`sub_8004eee0`, 400 of 400) and its blow (`actor_blow_cases`, 400 of 400
with `player_take_hit`'s twelve arguments); the levels' grids,
shapes and object tables go with the cases). And two of the
scenes' small routines (`scene_state_cases`): `cutscene_reset` and
`player_in_scene` over strewn bytes, 400 of 400 against `scenes.gd reset`
and `player_state`'s state 8. And the map's tables where the game
zeroes them (`map_tables_cases`): as a level is left, as a game starts and
as a level comes in, the game's own stretches over strewn tables, 24 of 24
against `map.gd leave`, `clear` and `level_in`, every byte. And a change of
level whole (`level_change_cases`): `object_trigger` over strewn blocks in
hand, asked and pending, at rest and at every phase, 420 of 420, and
`level_load` a call at a time from the change begun to its end, with reads
in and still on their way, 140 of 140, against `levelload.gd trigger` and
`step` -- every call in order with its arguments, the level block and the
music's words; and the two ways in (`enter_current_level`,
`level_enter_anew`), 120 of 120 against its `enter` and `anew`. And
`game_main` either side of a new game's scene
(`opening_music_cases`): the music paused and played on, 100 of 100 against
`menu.gd pause_music`, which `cutscene.gd` acts there. The chip's main
volume (`main_volume_cases`: SsSetMVol to the two registers, 300 of 300
against `libsnd.gd main_volume`), and the music started and stopped
(`music_start_cases`: `sub_80015240` and `sub_800152f8`, 400 of 400 against
`audio.gd music_plan`). What a game's start puts
back (`game_start_cases`: `sub_80035394`'s message ring, and
`init_level_state`'s light table and type rows off the disc), 21 of 21
against `messages.gd reset`, `lighttable.gd fresh` and the object table. The
creatures' turns in a frame (`driver_cases`: `actor_tick_driver`), 400 of 400 against `actors.gd
_pass`. The arms of the player's states (`state_arm_cases`), 300 of 300 frames each of the seven
against `player.gd _frame`. A strong blow counted
(`strong_blow_cases`), 300 of 300 against `player.gd strong_blow`. When a
creature appears (`activate_cases`: `actor_activate`, 1500 of 1500 against `actors.gd
_activate`; `actor_spawn_cases`, 300 of 300 against `_spawn`). What a creature
drops (`drop_cases`: `spawn_gold` and
`spawn_thing` over a strewn record, every byte), 600 of 600 against `loot.gd
drop_record`. `player_controller`'s states 7 and 9, a scene's walk
there and back (`scene_walk_cases`): 800 of 800 frames against `player.gd
scene_walk`.

`tile_answer_cases` asks `tile_collision` alone and for everything it leaves:
any of a level's 256 shapes, turned any way, in one cell, the mask, the
surface, the ceiling, the push and its angle and the layer after it -- 2000 of
2000, seven in ten of them slopes. `tools/gdcoll.py` exports all 256 shapes for
it, and for what an opened wall stamps into a cell.

```
python3 tools/routines.py           each routine: how many calls, and a few
```

**`noclip.py`** asks `player_horizontal` whether an outside cheat code is for
our disc: it walks 32 headings over `a1` until a wall stops the player, then
five steps more with the code as it is and with `8002E4CE 1400` -- the walk
through walls, read off a list for the Japanese release -- written over the
refusal at `0x8002e4cc`. 4 of 4 headings that meet a wall stay put as the code
is and walk on through with the patch (EXTERNAL.md; PLAYTEST.md, B7).

```
python3 tools/noclip.py             each heading that meets a wall, both ways
```

**`worn.py`** is what a thing does by being held or worn, every frame:
`player_controller`'s last stretch (`0x80032158..0x800324d0`) as a model, and
`--check` runs the game's own stretch from a snapshot's RAM with a case laid
in -- the weapon, the seven worn bytes, the clock, HP and MP, `sky_on`, the
timers, the LCG's seed, the pointers made by the game's own `equip_armour` --
`rand`, `sub_8003456c` and `player_throw` stood in for: 4200 of 4200 runs over
the 21 snapshots, fields, calls, draws and all of RAM but the stack; and the
snapshots' own record pointers against `equip_weapon`'s and `equip_armour`'s
rule, 167 of 167. A seed that makes the first `rand` small (`seed_for`, the
LCG run back a step) is laid in three times in ten, so the evil ring's one
frame in 256 comes up. `export` writes `worncheck.json` for the self-test
(`what is worn:`).

```
python3 tools/worn.py               the records with a period
python3 tools/worn.py --check       the model against the game's own stretch
```

**`props.py`** is the flames every level places itself: block 4 of `FDAT.T`
entry `3n + 1` as `level_props_init` unpacks it, and `render_walk`'s last loop
as `walk()`. `--check` holds the unpack to `out/ram.bin` (54 of 54 fields of
level 0's 9) and runs the game's own loop (`walk_check`, `0x800418e4..
0x80041aa0`, `$s5` the scratchpad) over every snapshot with a level's table
laid in and the two draws and `view_bits_at` stood in for: 210 of 210 runs,
the calls and their stack words, the frames, the clock and all of RAM but the
stack. `export` writes `props.json`, `export_check` `propscheck.json` --
level 0's heights as `a1` holds them and 40 runs of the loop -- for the
self-test (`props:`), and `tools/level3d.py` bakes `propsNN.gltf`, a node a
frame (FORMATS.md, "The flames").

```
python3 tools/props.py              every level's count
python3 tools/props.py 0            level 0's, one line each
python3 tools/props.py --check      the unpack and the loop against the game
```

### A frame of the world drawn again (`tools/worlddraw.py`)

A snapshot of the world holds the packets of the frame the console last sent
and the state it was drawn from. `mipsrun.world` runs the game's own drawing
over that state -- `frame_begin_3d`, the compass, the panel, the banner,
`draw_terrain`, `render_walk`, the tints and the fade, with the GTE's commands
in Python and its constants as the game sets them (`mipsrun.geom`) -- and
every packet must be one the console sent, place, picture, colour, page and
CLUT: the terrain, the panel and the compass on the twelve snapshots of the
world (9200 of 9200), and the whole frame but the sky on the three where
nothing walks (2269, and it sent 2269). On the others the creatures and the
flames are a frame on, and `render_walk` puts `sky_on` out once it has drawn
the sky. So a routine that draws can be asked what it draws.

```
python3 tools/worlddraw.py --check   every snapshot of the world
python3 tools/worlddraw.py silv1     one, and what is left over by kind
```

### Which cells are seen (`tools/view.py`)

`view_table_build` and its two shades, `view_bits_at` and `view_bits_around`
in Python. `--check` runs the game's own `view_table_build` by
`tools/mipsrun.py` over every level put into `a1` (`mipsrun.level_cpu`), the
pitch, the yaw, the eye's cell, `zone_view_byte` and `player_state` at random,
and holds the model to it: view_table, the four words of the corner and all of
RAM but the stack, 1120 of 1120. `--export` writes `viewcheck.json` (level 0's
grid as the port reads it, by the flat cell index and 0 outside) for the
self-test (`the view:`), which holds `godot/view.gd` to it. The grid's byte
`+5` reaches the port as `coll00.json`'s `upper` (`tools/gdcoll.py`).
`--walk` holds what `render_walk` asks of the table -- `creature_seen` and
`effect_seen` -- to the game's own creature loop and effects loop, run over
the table the game's own `view_table_build` leaves with the creature and
effect slots strewn about the eye: the creatures asked for, the marks they
leave for the banks and the effects drawn, 280 of 280 -- and to its object
loop (`object_check`), half the level's objects strewn about the eye: the
objects drawn, the marks for the models and the banks, the zones' sounds and
all of RAM but the stack, 224 of 224; `viewcheck.json` carries sixteen such
tests a table, an object's among them, for the self-test. And class 0xf2's
own path (`backdrop_check`): the object loop over level 4 with
`object_in_view` the game's own, `draw_model_lit` stood in: all thirteen
records drawn at `tools/level3d.py backdrop_place`'s point and angles, 12
of 12 runs (z left unhalved fails all 12).

```
python3 tools/view.py --check [-v]  the model against the game's own, every level
python3 tools/view.py --walk        render_walk's tests, against its own loops
python3 tools/view.py --export [D]  viewcheck.json for the self-test
```

### The twelve poses (`tools/posecache.py`)

The slots `model_animate` keeps posed vertices in (FORMATS.md, "The cache is
twelve slots"). `--check` runs the game's own four routines over snapshots,
frame after frame, up to 20 owners that come and go; `--export` (and
`tools/level3d.py`) writes the runs for the self-test (`poses kept:`), which
holds `godot/posecache.gd` to every answer and every slot.

### The models in memory (`tools/models.py`)

`models_keep` and what it asks of the heap and the disc (FORMATS.md, "Which
models are in memory"). `--check` runs the game's own over strewn marks,
frame after frame, the drive alone stood in for, and sees every run whole;
`--export` (and `tools/level3d.py`) writes the entries' sizes the port asks by
(`models.json`) and 200 runs for the self-test (`models kept:`), which holds
`godot/models.gd` to them block by block.

```
python3 tools/models.py              each level's own models and their bytes
python3 tools/models.py --check      the game's own runs, whole
python3 tools/models.py --export D   models.json and modelcheck.json
```

### The creatures' sound banks (`tools/banks.py`)

`sound_banks_keep`, `sound_pool_take` and `vab_load`'s arm for the slots
from 0x33 in Python. `--check` runs the game's own `sound_banks_keep` by
`tools/mipsrun.py` over every snapshot, the 0x60 marks and the slots' and
chunks' states at random, `request_wait` and the archive read stood in for,
and holds the model to it: the closes and reads asked, in order, and all of
RAM but the stack, 1260 of 1260. `--export` writes `bankcheck.json` for the
self-test (`sound banks:`), which holds `godot/audio.gd keep_banks` to it.
`load_runs` runs a load whole -- the game's own `vab_load`, its ring of
requests, `vab_load_step` and `res_upload_spu`, a bank off the disc into any
kind of slot -- and keeps the state after every read and every frame; the
self-test holds `vab_load`, `_vab_step` and `vab_upload` to the 160 of them.

```
python3 tools/banks.py --check      the model against the game's own, every snapshot
python3 tools/banks.py --export [D] bankcheck.json for the self-test
```

### The sounds of a place (`tools/ambient.py`)

The class-`0x1f` zones `render_walk` sounds (FORMATS.md, "The sounds of a
place"): `zone` in Python. `--check` runs the game's own stretch
(`0x800410a8`) by `tools/mipsrun.py` over every level's 61 zones as
`load_object_placement` leaves them, the player and the clock at random,
and holds the model to it: 1464 of 1464. `--export` (and `tools/level3d.py`)
writes `ambientcheck.json` for the self-test (`the zones' sounds:`); the
zones themselves the port reads off its object table.

```
python3 tools/ambient.py              each level's zones
python3 tools/ambient.py --check      the model against the game's own, every level
python3 tools/ambient.py --export D   ambientcheck.json
```

### Watching the two side by side

**`./emu/side.sh`** is the whole of it: the emulator under `bp29.lua`, so the
session is recorded, and the port beside it started with `--follow`, which stands
where the game stands and shows the game's creatures, doors, objects and live
effects from `live.txt`, with none of its own machines running. So what differs
on the screen is how the two draw, and a note from the recorder (TOOLS.md, "A
playthrough") says by slot what was there. An object takes all three of the
game's angles, so a thing taken spins as it does there; a slot the port has no
row for -- a creature's drop, a key a level's code makes -- gets one off its
type's template, at the game's scale; and what a barrel holds is a node of its
own, shown when the game shows it. The banner along the bottom -- "Empty",
"Locked", the gold's "12 Gold" -- is the game's too since 2026-11-08: `m=` in
`live.txt` carries `message_draw`'s brightness and its six sprites' `+0`, u
and v, and `godot/messages.gd` draws those in place of its own ring, which
nothing feeds while the port's objects stand still. Before that the port
showed no banner beside the emulator at all.

**And the level map** (`tools/livemap.py`, below) opens in the browser beside
the two: every thing to be had on the level the game is on, where the player
stands and what has been taken. `bp29.lua` feeds it `out/livemap/ram.bin`
every fourth frame. A map page left open from the last time follows the new
map, and no second one is opened -- and reloads itself when the server has a
newer page than the one it runs; the map stays up when the port is closed
(`python3 tools/livemap.py stop`).

**A menu** stops the game's frames, so `live.txt` stands still while one is up.
Its frames go to `menu.txt` instead (`kfrec.lua menu_arm`): every drawing
routine of the menus the port has a copy of is caught as the game calls it,
with its arguments and the records it reads through them, and the port runs
the same calls through `godot/menu.gd`'s copies (`follow`) over the game's held
world. What the port has no copy of -- the thing's model turning, the guide,
the maps, the record of conversations -- is not drawn there. A conversation
itself is game frames (script_interpreter calls render_frame), so the world
follows in it, and its lines are pages, below.

**A page** -- a sign's words, a conversation's line, an item's picture or an
area's name -- stops the game's frames as well: `load_entry` shows it in
`load_wait_screen`'s frames of its own (FORMATS.md, "How it is shown"). Since
2026-11-08 those go to `page.txt` (`kfrec.lua page_arm`): the archive and the
entry `load_entry` was handed (6 ITEM.T, 7 TALK.T) and the s2 of each frame,
caught at the head of `load_wait_screen`'s loop before its step is added.
While `load_entry` waits for the pad between the fades it draws nothing, and
the line is written again there once a second, so the port does not take a
page read slowly for a session that has stopped. `godot/document.gd`
(`follow`) draws the port's own page for that entry -- `read/N.png` for ITEM.T
0x96 + N, `talk/N.png` for TALK.T N -- at that s2 over the game's held world,
which it darkens as the game darkens its kept screen, the panel, the banner
and the compass with it; a page the port has none of darkens the screen and
says so in the log. A menu and a page each take the other's file away as
they are written, since the game never shows both. Before this a sign read
beside the emulator showed nothing in the port, neither the words nor the
darkening (a player's report, the Statue of the Hero on level 0).

**`tools/beside.py`** is the other way about: the port plays, on the pad of a
recorded session, and the emulator plays the same session in a window beside it.

```
python3 tools/beside.py                          the sessions and their keyframes
python3 tools/beside.py SESSION[:KEY] [--frames N]     both windows, N frames from the keyframe (900)
python3 tools/beside.py SESSION[:KEY] --on       to the session's end, from one keyframe into the next
python3 tools/beside.py SESSION[:KEY] --alone    no window and no emulator: how far the port gets
```

The port is put where the keyframe stands and is given the words of the pad and
nothing more (`godot/beside.gd`, over `livecheck.gd`); it waits for the emulator
at every frame, and is not put right when it differs: the panel says the first
frame that did and in what, and how far the two are apart. Home puts it where the
emulator is, and after ten seconds of its own way it goes there by itself. `--quiet`
leaves the emulator's sound out (the port's is off here). With `--on` the game's
side of a keyframe's five minutes is made while the one before it plays, unless
`out/recorded` has it, and the emulator is begun anew at every keyframe, its window
gone for a few seconds, while the port goes on without a stop: over a longer way
it may leave the recording, or end in an exception with the window still up. One that
stands far longer than the player did is ended, and the next keyframe is its
next; after its last the port plays the rest by itself, sixty blanks a second. A port
alike to where a keyframe begins is put there: the game's side before it was run on by
`recorded.py` from the last one, and may have come to the emulator's saved state a byte
off (an empty slot's leftover yaw, `20261111-190512` at frame 63000). The two together
take a core and a half and a gigabyte. Ctrl-C ends both, the port by a word in
`live.txt`, for a Godot out of a snap takes no signal.

What follows is the older way, by hand, with `bp16.lua`, which compares the
movement frame by frame.

`emu/bp16.lua` also overwrites `out/godot/live.txt` once per game frame, and the
Godot build reads it. Start the emulator with it, run the port, press **C**, and
the game's own player stands in the port's world as a marker while the model
runs over the same input.

```
./emu/run.sh debug bp16.lua
godot-4 --path out/godot
```

**A plain `./emu/run.sh` feeds nothing**, and `live.txt` is not deleted when a
session ends, so the last frame of the previous one stays in it. The port used
to take that for the game: C jumped to where a player had stood weeks earlier
and stayed there. It now goes by the file's age — more than 3 seconds without a
new line and C and B say the feed has stopped, how long ago, and the two
commands that restart it, and they move nothing. The line also stops while the
game is not running the player's movement, on the title screen for one. And
since a script is chosen only at launch, `./emu/run.sh debug bp16.lua` against
an emulator already running without it now says so and stops, instead of
answering "already running".

**C** compares, **B** takes the buttons from the emulator, **L** switches
locked against free running, **F9** resyncs, and **1/2/3** pick the rung.

**While C is on, the rest of the game's frame is laid over the port too.**
Past its seventeen numbers the line carries three tokens: `w=` the swing
(its clock `0x801b25a4`, phase `0x801b25ae` and the weapon), `d=` every door
of `object_table` (a swinging door's state, counter `+0x40` and yaw, a lift's
state, counter `+0xa` and scale) and `a=` every actor slot in use (`+9`, the
place, the yaw, the animation and its clock, the HP). The port's own
creature machine, door arms and swing stand still meanwhile (`KFGame.follow`),
and the doors lay their collision stamps as the game's arm would have by
that counter -- so a blow, a door opened in the emulator and the creatures
walking about show in the port as they happen there. Before, C moved only the
player: the port's creatures went their own way, and with B off nothing
pressed in the emulator reached the port. The port's own machines are what
the self-test and the recordings hold to the game; this is for looking.

**B is the one to reach for first.** The line `bp16.lua` writes carries the
game's own decoded button word — `0x801b265c`, the same word
`player_controller` reads — so with B on the port stops reading its keyboard
and takes that instead. One pair of hands playing in the emulator window then
drives the game and the port at once, and the readout shows, every frame, which
buttons are down, where the game's player is, where the port's is, and the
difference between them.

It works in that direction only: the port takes the emulator's buttons and never
gives it any. (This said for a long time that nothing could press a button in
the emulator. Nothing here did; the emulator could all along. See "A playthrough".)

B and C answer different questions and are worth using apart. **C on, locked**
resets the port to the game's whole state every frame, so each line of the
readout is one frame's disagreement and nothing carries over. **C off, B on**
lets the port walk on its own over the game's input, which is the end-to-end
question: it will drift, and where it starts drifting is the answer.

Locked is the default and it is the instrument: it resets to the game's whole state — position, vertical state *and* velocity —
every frame, so each disagreement is its own and the cell it happened in gets a
red patch on the floor you can walk over and look at.

**`gallery.py`** — every model in `MO.T` on a grid with its number on it, and a
label over every placed object in the world with its slot and its type.

```
python3 tools/gallery.py         # level3d.py runs it too
```

In the Godot build: **K** goes to the gallery and back, **N** shows the object
labels in the world. It exists for one question that reading has not answered —
*which model does an object of type N actually use?* The port assumes
`MO.T[type]`, which has never been checked against the game, and a player looking
at the two side by side reports armour standing where doors should be. The
placement is not the reason: the disc records and the live table agree on the
type id for 347 of 347 slots.

So the correspondence is made visible instead. Stand somewhere in the game, read
the type off the world label, then find the shape you can actually see in the
gallery and read its number. Each pair is one fact, and a handful of them will
name the rule.

**`walk.py`** — records where the player goes, for checking any of this against
the running game.

## The boot chain

The disc holds four executables and three of them load at the same address, so
none of these tools work on an address alone: every one takes the executable
with it, by nickname — `boot` for `SLUS_002.55`, then `open`, `game` and `end`.
What they found is in [BOOT.md](BOOT.md).

**`mips.py`** — the four executables and enough MIPS to walk them. A library,
not a command: `mips.load("open")` gives an `Exe` with its base, its entry
point and its text, and `mips.resolve` pairs every `lui` with its `%lo` to say
which absolute address each instruction forms.

**`calltree.py`** — function discovery and the call graph.

```
python3 tools/calltree.py open                what is in it
python3 tools/calltree.py open entry -d 3     the tree from the entry point
python3 tools/calltree.py open 0x80011e14 -f  one routine's skeleton
python3 tools/calltree.py open 0x800136d8 -u  who calls it
python3 tools/calltree.py open 0x80012494 -s  its strings and constants
python3 tools/calltree.py open --tables       pointer tables in the image
```

`-f` is the one to reach for. `open_main` is 366 instructions of which about
sixty say what the opening does, and `-f` prints those sixty: every call with
the constants going into it, every branch, and every absolute address touched.
An argument it cannot trace to a constant prints `?` rather than a guess — an
earlier version carried a stale `a0=3` down four calls that never set it, which
reads as a finding and is not one.

**`psyq.py`** — names the Sony library from the library's own words.

```
python3 tools/psyq.py open              what it can name
python3 tools/psyq.py open --write      put those names in the symbol table
```

The PSY-Q libraries are linked in with their debug messages intact, and each
message is built inside the routine it describes, so whatever forms the address
of `"PutDrawEnv(%08x)..."` **is** `PutDrawEnv`. That names 31 routines in
`OPEN.EXE`, 32 in `GAME.EXE` and 30 in `END.EXE`, and what is left standing is
the game. It refuses to name a routine two messages print from, because that
means the boundary swallowed a neighbour rather than that the routine has two
names.

**`str.py`** — the movies: 28 Sony STR streams under `/OP`, `/STR` and `/DRM`.

```
python3 tools/str.py list                  every movie on the disc
python3 tools/str.py info /OP/L0.S         one, frame by frame
python3 tools/str.py check /OP/L0.S 40     decode 40, and report the count
python3 tools/str.py png /OP/M3.S 200 out/ one frame, as a PNG
```

The MDEC decoder is checked by decoding: every block has to be a valid Huffman
code and the bitstream has to run out within a word of the frame's end. Twenty
frames each of `L0.S`, `M0.S` and `M3.S` pass with at most 42 bits of padding
left. Version 2 and version 3 differ in how the DC coefficient is stored and
the difference is not optional — see BOOT.md section 4.

**`opening.py`** — the opening's assets, into the port.

```
python3 tools/opening.py           into out/godot/opening/: the TIMs, the stills,
                                   and the movies if ffmpeg is about
python3 tools/opening.py video     just the transcodes, ~37 MB of Ogg Theora
python3 tools/opening.py title     compose the title screen at the game's own coordinates
```

The movies play in the port because ffmpeg has a `psxstr` demuxer and an `mdec`
decoder and will hand back Ogg Theora with the XA audio attached. That is not a
substitute for `str.py`: reading the format ourselves is what established it,
and it is what says the version 2 and version 3 frames differ. It is how the
pixels get on screen without a decoder faster than Python.

`title` is the check on the layout: the rectangles came off the primitives the
three layer routines fill in, and if any were misread the picture says so.

## Disassembly

**`rdis.py`** — the whole executable, walked from its entry point. This is the
one to reach for: it finds the routines, decides where each one ends, resolves
the switch tables, and writes an annotated listing of any of them.

```
python3 tools/rdis.py game                what is in it
python3 tools/rdis.py game --build        out/rdis/game.json, the database
python3 tools/rdis.py game 0x8002ed60     one routine, annotated
python3 tools/rdis.py game --listing      every routine, into out/asm/game/
python3 tools/rdis.py game --tree entry -d 4    the call tree
python3 tools/rdis.py game --unnamed      the biggest routines with no name
python3 tools/rdis.py game --describe    what each routine touches
python3 tools/rdis.py game --graph       the call graph, as .dot and as a tree
```

`--describe` is the one for the 675 routines in GAME.EXE that have no name and
mostly never will have one worth trusting. Each gets a *profile* instead — the
named globals it touches, the named routines it calls, whether it uses the GTE,
and which piece of hardware it writes to — all of it read off the code. It is
what turns a list of `sub_8004a824` into something searchable: `sub_800227ec`
reads `player_exp`, `player_level`, `player_hp` and `player_hp_max`, which says
what it is without anyone having to name it.

It differs from `calltree.py` in where it starts. That one scans the whole
image for `jal` targets and ends each routine where the next begins, which is
the right first instrument and has two failures that matter: a word inside a
texture that reads as `jal` invents a routine, and a listing runs off the end
of a real one straight into data. Against capstone over GAME.EXE, **3161
instructions inside what that method calls functions are opcodes the R3000A
does not have**, every one of them past `0x80080000`.

`rdis.py` follows control flow instead and decodes only what it reaches: 92175
of 142848 words in GAME.EXE, in 816 routines, and **every instruction belongs to
exactly one of them**. What it would otherwise lose — a routine reached only
through a pointer — is put back by scanning the image for words pointing at a
routine already walked, and for GAME.EXE by seeding it with every address the
twenty-eight level overlays `jal`, since nothing inside the executable calls
those.

**What that still misses: a routine whose address is only ever built in
registers.** A callback handed to the library in `$a0` is neither called nor
stored as a word, so neither the walk nor the scan finds it. Eight in
GAME.EXE, found by hand on 2026-11-04 and 2026-11-08, and the first seven not
in `out/rdis/game.json`:
`0x80027ea8`, the event handler `sub_80027bb4` builds at `0x80027c1c` for
`sub_80079580` (OpenEvent: `0xf0000003`, `0x40`, `0x1000`); `0x80071ff0`,
libsnd's tick, given to `VSyncCallback`; `0x80061550`, `str_play`'s MDEC
callback, which does `LoadImage` alone; and `0x800644e4`, `0x800652d4`,
`0x80065fc0`, `0x800785fc` (`SetVideoMode`, which nothing calls); and an
eighth, found 2026-11-08: `vab_load_step` (`0x80015908`), the callback
`vab_load` hands the archive reader in `$a3`. That one the walk reaches now,
because a routine with a name in `data/symbols.json` is walked from too --
which put its 80 instructions into the game's own code, and the port's share
of it down a tenth of a point. A search
for what a routine reaches -- "does anything under `str_play` read a
button?" -- has to add these by hand.

**And one wrong annotation**: at `0x80068e5c` (`sub_80068dd8`, libsnd's
`SsSetTickMode`) the indexed read of the jump table at `0x80013c10` is
annotated `[0x80013d00]` -- the table plus `0x3c << 2`, the `$v0` of the
delay slot before, which `sll $v0, $v1, 2` had replaced -- so the six-arm
switch there is not found, and `pseudo.py` prints `goto *[0x80013d00]`.

Three things it resolves that a linear disassembler cannot:

* **`lui`/`%lo` pairs across basic blocks**, by constant propagation over the
  control flow graph. `mips.resolve` pairs them only inside a straight line.
* **Switch tables** — 40 in GAME.EXE, 2156 arms, every bound read off the
  `sltiu` that guards the index. Tying the guard to the register it tests is
  what settled it: taking the *nearest* `sltiu` read a 236-entry table out of
  an unrelated comparison, and the arms swallowed four routines into one.
* **What a call is given**, where the argument is a constant. Where it is not,
  nothing is printed.

It also found that **24 names in `data/symbols.json` are labels inside routines
rather than routines**: `tile_op_20_wall` and `tile_op_30_ramp` are arms of
`tile_collision`'s 49-way switch, and `player_bob` is inside `player_vertical`.
The listing shows them that way.

**`pseudo.py`** — the same routine as statements instead of as instructions.

```
python3 tools/pseudo.py game 0x8002ed60      one routine
python3 tools/pseudo.py game --all           every routine, into out/pseudo/
python3 tools/pseudo.py game 0x8002ed60 -r   keep every register assignment
python3 tools/pseudo.py --check              every block of the four executables,
                                             its statements against its instructions
```

Reading MIPS is reading three instructions to learn that a byte was compared
with `0x20`. This folds them: registers carry expressions rather than values,
an absolute address prints as its name, a call prints with its arguments, a
branch prints as the condition it tests, and the shift-and-add chains the
compiler built print as the multiply they are — `collide_at_cell`'s first line
comes out as `(800 * (a2 >> 11)) + ((10 * (a1 >> 11)) + &level_grid)`.

What it does **not** do is invent structure. Every branch is a `goto`, every
block keeps its label, and the order is the routine's own. Recovering `if` and
`while` from a control flow graph is a separate job with its own failure mode,
and a wrongly recovered loop reads exactly like a correct one — which is the
worst shape a mistake can take here. `goto` is ugly and it cannot be wrong.

What it is careful about, each because the obvious version is wrong:

* **The delay slot runs first**, so it is printed above the branch — unless it
  writes something the branch reads, in which case the branch saw the old
  value, and the two are printed in their real order with a note. This held
  for every branch but `jalr`, which printed above its slot; 102 of the 163
  in OPEN, GAME and END have something in it.
* **Nothing folded is ever lost.** A liveness pass says which registers the
  next block reads, and those are written out at the block's end rather than
  evaporating with the fold. *Withdrawn as it stood:* lo and hi were not in
  it, so a `mult` in a delay slot, read by `mflo` in the next block,
  vanished — `angle_lerp` lost its multiply that way. They are now, and the
  high half prints as `hi($a1 * $a2)` (`hiu` for `multu`) rather than as
  `<high half>`, which could not be written out. *Withdrawn again
  (2026-11-29):* the pass took each instruction's own reads, and a `jr $ra`
  reads only `$ra`, a `jal` nothing -- so neither a return's `$v0` nor a
  call's arguments were in it. An answer set in the block before the
  return -- `j .L6` with `move $v0, $zero` in its slot, a `move $v0, $v1`
  past a loop -- was folded and lost, and `return $v0;` read as whatever
  `$v0` was last written out: `save_load_slot` seemed to answer
  `save_restore`'s value where it answers 0, 1 or 2, `card_state` a BIOS
  call's where it answers the card's state, and `kind_behaviour_with_op`
  lost its 0. An argument set in a branch's delay slot printed as `?` with
  nothing anywhere saying what it was. `--check` compares the live
  registers, so it shared the blind spot. Now a return reads `$v0` and
  `$v1` and a call `$a0..$a3`, after its delay slot, as `_reads` already
  said; and a block ending in a call no longer writes out what the call
  clobbers. 482 of GAME.EXE's 859 routines print otherwise, 270 of them
  with an answer they did not show; `--check` still holds 129 762 of
  129 762, and with `$v0` kept from being written out it fails 2050 of
  30 618 of GAME.EXE's runs, where before nothing looked.
* **A folded value is only printed while it is still true.** `$a0` inside a
  folded text means the `$a0` last written out, and a load inside one means
  memory as it was. So a folded value that is still to be read is written out
  first when a store could change what it read, when a statement is about to
  give a register it names a new value, before a call, and before a GTE move
  names its register; a swap keeps the old value as `prev_a1`. Without it,
  `model_prims` read its primitive pointer and printed the read after the
  pointer moved on, four bytes late — which is how the fourth corner of a
  quad seemed to come from the third's slot — and `sub_800711a0` printed a
  store's address from a register the line above had overwritten. Run
  through `--check` with these safeguards taken out, the printed rule gets
  874 blocks of the four executables wrong.
* **A callee-saved register is never folded**, because it survives calls and
  blocks, which is exactly where a reader loses track of where a value came
  from.
* **Found 2026-11-04, fixed 2026-11-29: a block printed empty.** In
  `player_turn` the block at `0x80030208` is a lone `sll $a1, $a1, 1` -- the
  magic meter's rate doubled with armour `0x30` on -- and it printed as
  nothing, and the `meter_gain()` after it with no arguments; `--check`
  passed it. It was the liveness above: `$a1` is `meter_gain`'s argument,
  and a call's arguments were not in it. It prints `$a1 = $a1 << 1;` now;
  the call still shows `?` for what its own block did not set.
* **Only the prologue's own saves are hidden.** Hiding every store of a saved
  register into the frame also hid `sw $s3, 0x10($sp)` — the fifth argument
  going into `collide_surface`, and the one thing that call needed saying
  about.
* **An argument this block did not set is `?`**, the first ones too. Leaving
  the first out moved the rest one place left: `f($a1, $a2, $a3)` read as
  a0, a1 and a2.
* **`lwc2` and `swc2` print as their GTE register** — `VXY0 = ...`,
  `... = MAC0` — where the 242 in GAME.EXE printed nothing and the 180 named
  the general register with the same number (`MAC0` as `$t8`). An unaligned
  word, `lwl` and `lwr` (or `swl` and `swr`) three bytes apart, prints as the
  one access it is; it printed as two overlapping words, one of them three
  bytes off.

`--check` holds all of it to the instructions. Every block is printed in an
exact notation — no names, the frame's bookkeeping kept, `>>>` for `srl`,
`<u` for `sltu`, `/u` for `divu` — and its statements are evaluated over
random registers, memory and GTE registers, while a small R3000 runs the
block's own instructions over the same: the stores, the calls and their four
argument registers, the GTE moves, the branches taken and the registers the
next blocks read have to come out alike. Three ways of folding are run,
because the folding is what goes wrong: everything written out at once (which
checks the check), the printed rule, and as far as anything lets it. The only
blocks it leaves are the three with `mfc0`, one in each of OPEN, GAME and END.

**`mipsdis.py`** — the decoder underneath it, and a library rather than a
command. Written here rather than bound from the emulator's capstone for two
reasons: capstone does not decode the GTE at all, and it hands back a string,
which is the one thing an annotating pass cannot work with. It agrees with
capstone on every R3000A instruction in GAME.EXE.

**`subsys.py`** — which part of the game each routine belongs to.

```
python3 tools/subsys.py            the map, counted
python3 tools/subsys.py player     one subsystem, routine by routine
python3 tools/subsys.py 0x8002ed60 what one routine belongs to, and why
python3 tools/subsys.py --doc      regenerate MAP.md
```

816 routines is too many to name one at a time and most will never earn a
name. What every one of them can have is a **place**. `game_main`'s sixteen
calls and `render_frame`'s twenty-two are the roots, and each routine goes to
the root it is fewest calls from — ties to whichever runs first, which is the
frame's own order.

**Reachability alone says nothing here**, and the first version of this proved
it: every root reaches nearly everything through a handful of shared helpers,
and 630 of the 816 came out in one bucket called "shared". Nearest root is the
question worth asking. The Sony library is taken out first — a walk stops *at*
a library routine rather than charging everything below it to whoever called
it.

[MAP.md](MAP.md) is the generated map, and it places all 816.

**`consts.py`** — every number in the code, where it appears, and what it is
doing there.

```
python3 tools/consts.py --build      walk all four, write the cross reference
python3 tools/consts.py 0x800        every site of 2048, with its role
python3 tools/consts.py --top        the commonest numbers with no name yet
python3 tools/consts.py --switches   every switch, with the count its guard states
python3 tools/consts.py --fields 0x44   what is read at +0x44 of something
python3 tools/consts.py --doc        regenerate CONSTANTS.md
```

The names live in `data/constants.json` with the evidence for each and which
kind of claim it is — **read**, **derived** or **guessed**. A number may have
several meanings and they are all kept: `0x320` is the player's collision
radius *and* the byte stride of a row of the terrain grid, and a file with one
name per number would have to be wrong about one of them.

The part that is not obvious: **the compiler takes numbers apart.**
`collide_at_cell` indexes the grid at `cz * 800 + cx * 10` and neither 800 nor
10 appears in its code — both are built out of shifts and adds. So the chains
are read back and the multiplier is reported where it is *used*, not where it
is built. That distinction is the whole thing: the routine finishes building
`10 * cx` and then adds the grid's address with the same `addu` it has been
using all along, and reading that as one more step turns 10 into 11 and loses
the only place the number appears.

[CONSTANTS.md](CONSTANTS.md) is the generated index of all of it.

**`portmap.py`** — what in the port corresponds to what in the game, function
by function, and the check that it is written down for every one.

```
python3 tools/portmap.py                    the coverage, in one screen, and the check
python3 tools/portmap.py --check            every rule below; exit 1 if not
python3 tools/portmap.py godot/ai.gd:turn   the port's side: what in the game it is
python3 tools/portmap.py godot/ai.gd:213    the same, by line
python3 tools/portmap.py game:0x8004e928    the game's side: what in the port copies
                                            it, and every line of the port citing it
python3 tools/portmap.py --next             what to port next, and why that
python3 tools/portmap.py --doc              regenerate PORT.md, record the progress
python3 tools/portmap.py --progress         how much of the game the port has, by
                                            executable, and what moved since the record
python3 tools/portmap.py --rises REF [TO]   every marker whose status rose since REF
                                            (to TO, or the tree), and whether its
                                            function's code changed
```

`--rises` is for reading someone else's run, or one's own, before believing
the figure it moved: a status that rose with its function's code unchanged is
a claim made on a reading or on a check the marker names, and each wants
reading against the listing (AGENT.md, "Traps already paid for"). `--rises
d224758 1d73fa8`, the run of 2026-12-22, lists 65 rises, 26 of them with the
code as it was.

Every form that reports (the summary, `--check`, `--doc`, `--progress`) ends
with the `progress:` line, of each executable's own code -- everything below
`library_start`, the lowest routine `tools/psyq.py` names by the Sony
library's own messages -- in two parts: **the game's logic**, the share in
routines whose start a marker claims, verified and transcribed whole and
partial at half; and **the engine**, the routines `data/engine.json` lists as a
mechanism of the console's the port has Godot for (the picture, the disc, the
sound chip's uploads, the card, the movie decoder, the heap, the BIOS), each
by what does its job in the port, done whole and partial at half (AGENT.md,
"How much of the game the port has"). The last figure is the whole own code by
the markers alone, as first counted. `--check` holds `data/engine.json` to the
symbol tables and fails on a routine both a marker and the file claim.
`data/progress.json` keeps the figures and a line of history whenever one
moves; a figure that differs from it is printed as `progress changed since the
record of DATE: was -> now` until `--doc` records it. PORT.md, "How much of the
game the port has" and "The engine, routine by routine", are the tables.

The two sides drifted apart in the obvious way: `godot/player.gd` opened with
forty lines of prose saying it came from `player_vertical` at `0x8002ed60`,
which was exactly right and which no tool could read. So the correspondence is
written where both sides can carry it, and **for every function, with no
default**: in the comment block directly above it, either what it reproduces

```gdscript
# @orig game:0x8002ed60 player_vertical  status:verified -- 48 of 48 of the game's own height stores, bp15
func _move(dx: int, dz: int) -> void:
```

-- one line per routine, or per stretch inside one, that it folds in -- or that
the game has no counterpart, and which kind of the port's own code it is:

```gdscript
# @port engine -- runs _pass at the game's 15 frames a second
func _process(dt: float) -> void:
```

(`engine`, `data`, `check`, `helper`; a file that is all the port's own says
`# @port-file check` once). The marker names the executable as well as the
address, because three of the four load at `0x80011000`, and the name is
checked against the symbol table -- the routine's, or `routine+0xoff` for a
stretch inside it -- so renaming a symbol shows every marker left behind. A
plain address in a comment takes the executable its file declares with
`# @exe game`; one from another executable is written `open:0x80013a20`. Those
are read too, as citations, and come back in the listings.

**A marker is a claim that the port reproduces that code, not that it does so
correctly.** `status` says how far it went: **verified** (checked against a
recording, with a count), **transcribed** (read off the MIPS), **partial** (the
note says what is missing), or **guessed**.

A marker pointing *inside* a routine claims that stretch, not the routine:
counting `player_bob` as `player_vertical` would claim all 368 of its
instructions for twelve lines.

`tools/rdis.py` and `tools/pseudo.py` print the pairing from the game's side:
a `; port:` line for the routine, a line for each stretch the port pins, and in
`rdis.py` the port's citations against the instructions they name.

[PORT.md](PORT.md) is the generated table of every function, and its last table
is the queue: every routine with no marker, ordered by how many routines call
it. AGENT.md, "The port and the game, one to one", has the rule.

**`disasm.py`** — MIPS disassembly of `GAME.EXE`, binding the capstone that
ships inside the emulator's AppImage. With no arguments it cross-references the
player position and the inventory; give it addresses to cross-reference those
instead, and the output comes back with names attached.

```
python3 tools/disasm.py 0x801ba988
```

**`fdis.py`** — disassembles a stretch of code **including the GTE**, which
capstone does not decode at all. Name an executable first to read one of the
others: `python3 tools/fdis.py open 0x80011e14 40`. A single `ctc2` ended every attempt to read the
renderer until this existed, and the register names are the point: `ctc2 $t5,
L11L12` says "light matrix" where `ctc2 $t5, $8` says nothing.

```
python3 tools/fdis.py 0x8003bb04 60
```

## The emulator

**`emu/run.sh`** — starts PCSX-Redux with the HTTP API on :8080.

```
./emu/run.sh                    normal
./emu/run.sh debug              plus emu/bp.lua and its breakpoints
./emu/run.sh debug bp7.lua      plus a different script
./emu/run.sh stop
```

**Never `return false` from a breakpoint callback.** PCSX-Redux reads it as
"remove this breakpoint", so the point fires once and is gone — which cost this
project two wrong conclusions drawn from silence. Return nothing. And arm a
control on something known to happen constantly, in the same run, before
believing that anything did *not* happen.

Breakpoints only fire under `debug`: they need the interpreter, and they need
the Lua file to turn the debug switch on at runtime because setting it in
`pcsx.json` does not take. Each `emu/bp*.lua` writes its own log under `out/`.

The three worth knowing: **`bp13.lua`** takes `tile_collision`'s arguments at
entry and its mask at exit, which is what `tools/collision.py` is checked
against; **`bp14.lua`** does the same for `player_move`; and **`bp15.lua`** is a
*write watchpoint on the player's own coordinates*, which is the one that found
the movement after two readings had picked the wrong routine. Prefer that shape
of question: a breakpoint on a routine you chose can only confirm the choice,
while a watchpoint on the value makes whatever writes it name itself. All three
need somebody walking about — that is the whole point of them.

**`bp21.lua`** is the one for a conversation, and it is the next session to
ask for. It logs **every opcode `script_interpreter` is about to run**, at
`0x8005c3f8` — the top of its dispatch — with the program counter out of the
state block and the operands decoded, so a flag write prints as
`flags[3] = 1` and the `0xf4` hook prints as what it asks the level for. Plus
the `TALK.T` entry each line loads, and the two other readings that have never
been checked: `cast_spell` with the MP either side, and `skill_unlock`.

```
./emu/run.sh debug bp21.lua
```

**That session has been run, and it broke the reading it was meant to check.**
The player talked to the man outside the house on level 0 and the interpreter
fetched `04 05 06 07 08 09 f0 01` where `tools/escript.py` had `02 00 ff`.
Both copies were decoding bytes that are not scripts. The recording is now
kept in `tools/escript.py` as `RECORDED` and replayed by
`python3 tools/escript.py check` and by the Godot self-test, and everything
this project says about conversations is built back up from it.

Worth running again for: an NPC with a `f1` guard or an `f9`, so a branch is
seen taken; and a conversation whose header `+0x12` is not `0xff`, to watch
the shop or the inn open.

### `tools/ovdis.py` — the same walk, over a level's own code

```
python3 tools/ovdis.py --all        every level, one line each
python3 tools/ovdis.py 0            level 0: routines, switches, calls
python3 tools/ovdis.py 0 --listing  annotated listings into out/asm/ov00/
```

`tools/overlay.py` reads an overlay linearly and `tools/decomp.py` turns what
it recognises into statements; neither follows control flow, so neither
resolves a jump table, and the overlays are full of them. This wraps an
overlay in the interface `mips.Exe` presents — it is an archive entry that
loads at a fixed address and is never relocated, so nothing has to be
relocated here either — and hands it to `tools/rdis.py` unchanged, seeded with
the 32 pointers at entry+4 and borrowing GAME.EXE's address book for the calls
that leave it.

**422 routines, 11 309 words and 6 jump tables across the 28 overlays.**

Writing it is also what found the delay-slot bug: an overlay puts almost every
argument in a delay slot, so `has_item()` then `has_item(2)` then
`has_item(0x82)` ran down a chain that actually asks 2, 0x82, 0x83. Every
listing in the project had every such argument one call late.

### `tools/quest.py` — what a conversation can make happen

```
python3 tools/quest.py              every level, every arm, and who calls it
python3 tools/quest.py 0            one level in full
python3 tools/quest.py --check      the arm table against tools/ovdis.py
```

The `0xf4` opcode calls **entry 4 of the level's own overlay**, and entry 4 is
a switch on the argument the opcode carries. This prints each arm as
pseudocode with the conversation that asks for it beside it. Fifteen levels
use it; the hooks come in two shapes, a jump table whose arms sit at
overlay+136 and a chain of comparisons on `$a1`, and both are read rather than
assumed. **23 of 23** arms agree with what `tools/ovdis.py` resolves
independently; the other eleven levels are comparison chains, which have no
table for a walker to resolve.

### `tools/menutext.py` — the menu's own words

```
python3 tools/menutext.py           every label, by page and line
python3 tools/menutext.py --godot   write them out for the port
```

`ui_menu_label` (`0x80027688`, fifteen callers) copies sixteen bytes from
`ui_label_table + 252*page + 28*line + 4`. The table is 28-byte records nine
to a page: a `u16` x, a `u16` y, then a `0xff`-terminated label in the game's
own glyph alphabet — `0x00..0x19` is `a..z`, `0x20` up are the digits, `0x35`
is a slash and `0x7f` a space. The alphabet fell out of the words: `14 12 04`
is `use`, and `0e 0f 13 08 0e 0d 7f 21` is `option 1`.

**43 labels over ten pages**, and line 8 of each page is its title rather
than a ninth item — it sits at the exact x and y `ui_menu_label` writes.

Two pages answer questions asked elsewhere here. Page 7 is `stay` / `do not
stay`, the inn that `script_interpreter` opens for a header `+0x12` in the
0x30 range; page 8 is `intellectual` / `blacksmith`, the choice the level 3
blacksmith offers, which `tools/quest.py` found as a conversation opening a
menu and reading the answer back into two story flags.

### `tools/questgraph.py` — which NPC opens which, and what to carry there

```
python3 tools/questgraph.py         every edge, NPC to NPC
python3 tools/questgraph.py --json  the same, into out/questgraph.json
```

The **reading** end is complete: a conversation reads a story flag only in its
`f1` guards and its `f9`, both fully decoded — 43 flags, 96 branches.

The **writing** end is not, and the tool marks the difference rather than
hiding it. `tools/ovdis.py` follows control flow into switch arms and finds
**93 flags** written somewhere in a level's own code, but gives only the site;
`tools/decomp.py` works the condition out by dominance and reaches **60**. An
edge is `solid` when both agree, `partial` when only the walker saw it — the
level is known, the condition is not — `native` when `GAME.EXE` writes it
rather than any level, and `missing` when nothing writes it anywhere here.
Of the 43: **32 solid, 0 partial, 11 native, 0 missing** (the run of
2026-12-25).

**Withdrawn: "the nine are a settled negative -- no routine forms the
array's base and then indexes it by a register".** `skill_unlock`
(`0x80029f1c`) forms `story_flags + 0x7b` and adds the skill's number to it
before the store; the scan looked for the base itself. So 123, 124 and 126
are written -- each the mark of a skill's first spell, and of the shrines'
scenes (FORMATS.md, "The scenes") -- and the conversations of levels 2, 9 and
13 that read them can be reached. The six left, **135, 137, 140, 143, 144
and 147**, had no writer until 2026-12-25: `object_trigger` forms
`story_flags + 0x86` and adds the level block it is asked for, so flag
0x86 + n is "been on level n" (FORMATS.md, "What the level block's five
bytes load").

**Withdrawn:** "doors, chests and levers write the flag, and its number comes
from the object's placement record". There is no such write anywhere.

Flag 121 left that list on the same pass: `actor_take_hit` sets it when a
creature dies whose `actor[+1]` is below `0x2b`, and increments 122 as a
count. The blacksmith's `flags[121] == 1` guard means he greets you
differently once you have killed something.

### `tools/equip.py` — what a weapon and a piece of armour are worth

```
python3 tools/equip.py              both tables, with the item names
python3 tools/equip.py --check      against a RAM snapshot, or against the
                                    case recorded in the file
python3 tools/equip.py --regen      the periods things gain or lose a point by
```

`--regen` reads the weapon records' `+0x16`/`+0x18` and the armour records'
`+0x14..+0x1a`, which `player_controller`'s last stretch takes against
`player_clock` (FORMATS.md, "What is worn, every frame"): seven of the 114
records carry one, and `--godot` writes the armour's four as `periods` for
`godot/equip.gd` (`tools/worn.py` has the stretch). The names came back with
it: `item_names()` still read
`strings.table()` as the list it once was, threw, and returned nothing, so
this listing and `tools/weapon.py`'s printed no names for a while.

`player_recalc_stats` never stores the ratings, it recomputes them, and
`tools/equip.py` is that computation plus the two tables it reads —
FDAT entry 97 blocks 1 and 2. **3264 of 3264** weapon bytes and **2112 of
2112** armour bytes are what a running game held, and **16 of 16** ratings
come out of the two records.

**`bp23.lua`** is the one to run, and it supersedes `bp22.lua`: every
breakpoint that script had is here, plus the one this session's reading most
needs. Unlike the others it has a checklist, because every reading it carries
is one nothing has checked.

```
./emu/run.sh debug bp23.lua
```

Then, in the game, in this order — each line is a different breakpoint:

0. **Walk into things.** A tree, a barrel, a gravestone, a chest, a signpost,
   a wall torch — and into a few things that turn out *not* to stop you,
   because those are the interesting ones. Each `OBJ` line is one touch, with
   the object's type, the radius its type row gives, the scale byte, the
   rectangle's half-extents and both positions. That is the whole of "what
   makes an object solid", read this session and checked by nothing.
1. **Pick something up, open a chest, kill something** — then **walk through a
   door to another level and come back**. That is what makes
   `level_state_write` run, and the `STATE` lines are the byte stream this
   project has read off the encoder and checked against nothing (§11). The
   `APPLY` line on the way back is the other half of the round trip.
2. **Open the menu and equip and unequip a few things** — a helm, a shield,
   a ring. Each `EQUIP` line is a second and third case for
   `tools/equip.py`, which so far has exactly one. Anything with a flat
   bonus on it would settle the four bonuses that are read and unchecked.
3. **Stay at the inn, and buy and sell something.** `SHOP` and `SERVICE`
   are the arm of `script_interpreter` that runs when a talker's header
   `+0x12` is not `0xff`, and neither has been seen.
4. **Talk to an NPC whose dialogue depends on the story** — one who says
   something different after you have done something. `GUARD` and `IF` are
   the two branches in the conversation language, 78 of them in the game
   and none yet seen taken.
5. **Talk to the people who give you something or open something** — level
   0's shopkeeper and the man by the graves. `HOOK` is the `0xf4` opcode
   calling the level's own quest code, sixty of them in the game and none
   ever seen run.

Nothing needs doing quickly and nothing needs doing twice. The log is
`out/lua_bp23.log`.

**`bp20.lua`** is the one for everything a player *does*, and it exists because
five subsystems are read and none of them is checked: the object interpreter,
the damage roll, the items, the script interpreter and the level load. It arms
the **43 arms of the object interpreter that are not the shared tail** — the
list is checked against `tools/objops.py` rather than copied — plus
`0x8002ab18` on the way in and out with the player's HP either side,
`use_item`, `has_item`, `take_item`, `give_item`, `script_interpreter` and
`level_load`.

```
./emu/run.sh debug bp20.lua
```

Then play normally for a minute or two: open a door, take something out of a
chest, talk to somebody, use an item, get hit. Each of those goes through one
of those routines. An arm is logged the first eight times and counted after
that, or a door you are standing next to fills the file on its own, and there
is a heartbeat every 600 frames so an empty log can be told from breakpoints
that never armed.

**`bp19.lua`** is the one for the monsters. It puts an execution breakpoint on
each of the 39 instructions in the actor cluster that store the state byte at
`actor+9`, and logs every change as a transition — old value, new value, the
routine that made it, which actor, where it stood, where the player was. It
also logs the die `0x8004c1f0` rolls (`ROLL`), a heartbeat every 600 frames
with the counts of everything that fired, and writes `live.txt` so the port
can compare. Kill something, walk away, come back, and the log is the respawn
rule.

It watches **instructions, not memory**, on purpose. A write watchpoint's
callback runs before the store lands, so reading memory there gives the value
the byte *had*; the first version of this script did that and reported two
`sb $zero` instructions as setting 1 and 2.
`POST /api/v1/lua` returns 404, so a script cannot be injected into a running
emulator: it has to be loaded from the emulator's own Lua console, or at startup.
A script can press buttons, though ("A playthrough", below); it was written here
for a long time that nothing could, and nobody had looked.

**`psxlive.py`** — reads RAM and VRAM over that API without disturbing the game.

**`psxdbg.py`** — the GDB stub on :3333, which is what can *write* memory, and
what resumes the emulator if it ends up paused.

**`snap.py`** — takes a snapshot: RAM, VRAM and a screenshot together, into
`out/snap/`. Everything above that reads a snapshot reads what this writes.

**`diff.py`** — compares two snapshots. Most of what we know about live memory
came from taking one either side of a deliberate action and looking at what
moved.

**`livemap.py`** — the level's map in a browser: every thing to be had on it,
and the game on it.

```
./emu/side.sh                       starts it with the emulator and the port, and opens it
python3 tools/livemap.py            the map alone, on http://localhost:8777
python3 tools/livemap.py --open     the same, and a browser on it (none if a page follows one already)
python3 tools/livemap.py 0          level 0's things as text: where each is and how it is had
python3 tools/livemap.py --check    its slots against every snapshot, its arrow against every session
python3 tools/livemap.py stop
```

It marks what lies about; what is in a chest, a big chest or under one of
Orladin's seals, with the key it wants and its trap; what is in a barrel, a
crate, an urn, a body, a grave or a hidden stash; what each creature leaves
when it is killed, always or by a chance; what a person gives in a
conversation, sells (the shop's stock and prices) or offers (the inn, the
sage); gold only when it is 100 or more; the places to save, each with
the circle USE finds it from; the fountains, the ways off the
level and the areas by the truth glass's names, over the game's own map
(`ITEM.T` 721 + level, its lines without the stairs' sign) on one floor and
the rock, no heights or steps. A mark chosen shows the
thing's name, the guide's page for it and its model -- `ITEM.T[id]`, the
one the lists turn -- in a WebGL view that turns and can be dragged; a
creature or a person shows the truth glass's page for its model. Filters
by kind, a search by a thing's name, a list nearest first.

Live, it follows the level the game is on, the player with the facing, the
figures and the pack; it greys what has been taken or killed since the level
came in and says which chests stand open with their thing still inside; what
dying creatures have left (slots 350..379) shows where it lies. It reads that out of `out/livemap/ram.bin`, which
`emu/bp29.lua` writes every fourth frame under `KF_LIVE` (`./emu/side.sh`
sets it), or over the emulator's HTTP API when the dump is not fresh -- on
a machine where another program holds :8080, the dump is the only way. A
replay feeds it too: `KF_MAPRAM=$PWD/out/livemap/ram.bin python3
tools/playlog.py replay` (the path whole: the emulator runs in the session's
sandbox). Everything it makes goes to `out/livemap/`; FORMATS.md, "Live map",
has what is checked: **930 of 930** marks' slots and **372 of 372** holders
against the 21 snapshots, the arrow against the recorded sessions, and the
ground against the cells it is drawn from (96.2% of floor and rock as their
cell, the edges moved to the map's lines).

**`bpwatch.py`**, **`bptest.py`** — breakpoint experiments driven from Python.

### `tools/vab.py` — the sound banks and sequences

```
python3 tools/vab.py                every bank pair and sequence, one line each
python3 tools/vab.py --check        the banks, tones, samples and sequences
                                    against the disc, and the level blocks
python3 tools/vab.py --wav [DIR]    every sample as a WAV, into out/sound/
```

`VAB.T`'s 111 banks (a `pBAV` header at `2k`, its samples at `2k + 1`) and
23 SEQs (546..568), as libsnd keeps them. `--check`: **111 of 111** banks
whose size is their header and samples, and whose programs in use and tones
are the head's counts -- the programs in use are by number and need not be
the first, which `tones()` once missed and eleven level banks show; **445 of
445** tones on their own program and a sample the bank has; **433 of 433**
samples whole, every block's filter and shift in range, every one ending;
**23 of 23** sequences walked to the end of track; the checksum on 134 of 134
headers and sequences and on none of the sample entries; and the level
blocks' 15 sound and 19 music bytes all naming a pair or a sequence. `--wav`
decodes with the SPU's five filters at 44100 a second (a tone's own pitch is
its centre note and fine tune, not applied): 0.001% of the 8.17 million
samples touch the rails, 68.7% with the second coefficient's sign turned. The
WAVs are the game's sounds and stay in `out/`.

### `tools/sound.py` — what the game asks the sound chip for

```
python3 tools/sound.py              the record table, and the model against
                                    the game's own, run by run
python3 tools/sound.py --check      the counts alone
python3 tools/sound.py records      the 528 records, the ones in use
```

`sound_play` (`0x80015790`) and every caller of it that is a few
instructions over it -- `sound_play_2d`, `sound_play_3d`, `sound_cue_at`,
`sound_cue_far`, `object_sound`, `landing_sound`, `sound_key_fits`,
`ui_sound`, `actor_step_sound` and `actor_step_note` -- in Python, and the
record table off FDAT entry 97's eighth block. `--check`: the table against
every snapshot's `0x801b0fec` (21 of 21), and **1260 of 1260 runs** of
GAME.EXE's own routines (`tools/mipsrun.py`, every snapshot, the effects'
volume, the listener, the banks' vab ids and the voices' status at random)
making the model's calls to `SpuGetAllKeysStatus`, `SsUtKeyOn`, `VSync` and
`rand`, in order, with the model's arguments. `export()` writes `sound.json`
and `soundcheck.json` for `godot/sound.gd` and the self-test. FORMATS.md,
"The sounds played".

### `tools/libsnd.py` — libsnd's voices

```
python3 tools/libsnd.py             the model against the library's own code
python3 tools/libsnd.py --check     the counts alone
```

`SsUtKeyOn` (`0x8006dce8`) with its voice manager, note-to-pitch and
volumes, the voices' tick (`0x8006c720`, the first thing `snd_tick` does
every vertical blank) and `open_head` (`sub_80068fdc`, what
`vab_open_head` leaves of a bank), all on the bytes the library keeps (a
`Mem` over a snapshot). `--check`: the library's own `SsUtKeyOn` over every
snapshot, 1260 of 1260 runs byte for byte; its tick with the envelopes
served at random, 1260 of 1260 with every write to the SPU; 102 of 102 open
banks; `SsSeqOpen` (`seq_open`, with `_SsInitSoundSeq` and
`_SsReadDeltaValue`) over every snapshot with one of the 23 sequences, the
header bent now and then, the open mask and the tick rate at random, 840 of
840 with both records byte for byte; the sequences played (`play_check`:
`SsSeqPlay`, `_SsSndPlay`, `_SsGetSeqData`, its arms and the voice manager
they call) -- the 23 and two of its own with tempo events and with loops 2
and a pause, each past its end and round, with the music's bank of a
snapshot -- 25 of 25 against the library's own, the record, the voices, the
registers, the masks and the call's record after every tick, every write
to the chip; a sequence's key-ons and
key-offs (`vm_check`: `_SsVmKeyOn`, `_SsVmKeyOff`), 1260 of 1260 byte for
byte, layered notes and no voice free among them; and a channel's volume and
pan, a sequence's voices off and its volume (`vm2_check`: `0x8006d770`,
`0x8006d554`, `0x8006d2bc`), 1260 of 1260; and libsnd's whole tick as the
music plays (`tick_seq_check`: the voices' tick and the sequence's, a
pause and a replay, SsSeqSetVol, SsSeqStop and SsSeqClose), 23 of 23 every
tick byte for byte. `export()` writes
`libsndcheck.json` for `godot/libsnd.gd` and the self-test (`libsnd:`,
`seqopen:` and `seqplay:`).
FORMATS.md, "The library's voices" and "The sounds".

### `tools/spu.py` — the chip's envelope, the reference

```
python3 tools/spu.py                  a few envelopes, blank by blank
python3 tools/spu.py --reverb         the reverb's registers, as each
                                      executable's own library writes them
python3 tools/spu.py --check          every ADSR pair on the disc, keyed off
python3 tools/spu.py --emu LOG        a log of emu/bp30.lua against it
```

The SPU's ADSR envelope a sample at a time, **from the chip's documentation,
not the game** (psx-spx). `export()` writes `spucheck.json`: 160 envelopes
off the banks' own words and random ones, which `godot/spu.gd` must give
blank for blank. `--emu`: `emu/bp30.lua` logs, every vertical blank from
inside libsnd's tick, each voice's ENVX, the voices keyed and their
registers; run it over a recorded session with `python3 tools/playlog.py
replay S --key K --until F --script bp30.lua` (`KF_BP30` the log's path).
PCSX-Redux's envelopes are not this model's (FORMATS.md, "The chip, as the
port plays it").

`tools/vab.py --godot [DIR]` writes, into `DIR/sound/`, each pair's header,
its samples decoded as a voice plays them (to the first end; the loop from
the last loop-start block) and `pairs.json`, for `godot/audio.gd`; and the
music, each of the 23 sequences as the disc has it (`seqNN.seq`, level
block byte 4 = NN) with `seqs.json`, what `sequence()` walks of each, which
the self-test holds `godot/music.gd`'s reader to (`music:`, 23 of 23).

---

## A playthrough, recorded and played back

**The emulator runs with no window, and a script can work its pad.** Both were
written off here for months without being tried. `emu/squashfs-root/AppRun -no-ui
-interpreter -lua_stdout -dofile X.lua` runs the game headless at about one and a
half times its speed, so anything scripted can be run from a terminal, with
nobody at the machine; `PCSX.SIO0.slots[1].pads[1].setOverride(button)` and
`clearOverride`, the buttons in `PCSX.CONSTS.PAD.BUTTON`, press a button on the
emulated pad, and the word comes back out of PadRead as if a hand had. A
breakpoint at PadRead's return can write `$v0` as well, which is what the replay
does: it lands on the game's own call and not on the emulator's clock.

**So one session is enough.** `emu/bp29.lua` is a flight recorder for whole
playthroughs, and `tools/playlog.py` plays them back.

```
./emu/run.sh debug bp29.lua                  play; it records from the first frame of GAME.EXE
python3 tools/playlog.py                     the sessions in out/run/
python3 tools/playlog.py replay              the emulator, no window, the same buttons
python3 tools/playlog.py replay --key 3      from keyframe 3
python3 tools/playlog.py replay --script bp30.lua   with a recorder over it (emu/bp30.lua)
python3 tools/playlog.py mark "text"         a note at the frame the recorder is on
python3 tools/playlog.py notes               the notes
python3 tools/playlog.py note 1              note 1: the place, the objects and the creatures
                                             about it, by slot, and the picture as a PNG
python3 tools/playlog.py dump A B            frames A..B's tables whole, into a .zst
```

**The game repeats.** That is what the rest stands on, and it was measured
rather than assumed. From one snapshot, scripted words at PadRead, two runs in
one process: 3000 of 3000 frames with rand's state, the vertical blanks, the
player's place, the calls of PadRead, the creatures, the effects, the player, the
grid and the state block alike, and the objects in 2999 (one frame's difference
that does not last). Two sessions recorded in two processes, the same presses through the emulated
pad, 5159 frames that walk from level 0 into level 4, back and in again: every
field alike but the blanks on one frame and the object table's hash on another,
which the next frame has back. A replay of one by a third process, 5158 of 5159
frames; from its second keyframe, 659 of 659; of a session recorded in the
emulator's window, sound off, replayed with none, 528 of 528. That one frame of
the objects is not explained: the other session and its replay agree with each
other there, and the blanks are the game's clock for some timers (`vblank_count`),
so a timer set a blank apart is the likely reading, not a settled one. All of RAM
does differ, by a few bytes to a hundred and fifty, all but a stray stack word
in the sound library's voice tables about 0x8009e800, which follow the emulator's
SPU thread. Nothing has been seen to come back from there into the game, and a
replay that wandered would say so, frame and table, because it holds itself to
the session. Not yet tried: a session played by hand with the sound on.

A blank can land either side of `frame_limit`'s first instruction, so `vblank` is
off by one on the odd frame and the next frame's wait takes it up. It is counted
and not held against the frame.

**What a session is.** `pad.bin` every word PadRead gave, `frames.bin` sixty bytes
a frame, the place, rand's state and a hash of each table (`emu/kfrec.lua`), and
`key-NNNN` the emulator's whole state with both memory cards every five minutes of
game: 4 MB an hour and 1.8 MB a keyframe. The tables whole, 149 KB a frame, which
zstd took to 1.5 KB on eleven frames, are not kept while playing: `dump` gets them
from a replay, and it can get anything else in RAM the same way. Rand's state is at `0x85ec`, OpenBIOS's own place for
it and not Sony's, so a session belongs to the BIOS it was played on.

A note is a moment to come back to. The recorder's small window has a text field,
a Note button and Pause; `playlog.py mark` does the same from a terminal, for
when that window is not to hand. Either way the frame, all of RAM and the picture
are kept, so `note` can say what was in front of the player by slot.

A note in Russian is kept whole, as UTF-8, but the field shows it as question
marks: this PCSX-Redux (ImGui 1.91.5) builds its font atlas with Latin only,
unless its language is Ukrainska, the one locale of its table that asks for the
Cyrillic range. So the window draws the note again under the field, and the last
note under the buttons, with NanoVG from the emulator's own Noto Sans, which has
the letters (tried in a window: the line in Cyrillic, at ImGui's size). The
three notes typed blind on 2026-11-02 were whole in `notes.txt` all along.

**`recorded.py`** — the port beside a session. The sessions are somebody's play:
hours of it, with the pack, the flags and the half-dead creatures of a game under
way, which none of the checks that make their own moment has
(`worldframe.py`).

```
python3 tools/recorded.py                            the sessions, and how much of each level they are
python3 tools/recorded.py --game SESSION KEY [N]     the game's own code from a keyframe on, held to the recording
python3 tools/recorded.py --port [SESSION[:KEY] ...] the port beside it, `--frames N` from every keyframe (300)
                          [--skip N] [--sample N] [--project DIR] [-j N] [--each]
python3 tools/recorded.py --live [the same]          the port playing it by itself
```

The emulator is not in it. A keyframe's state is the emulator's own, a protobuf
message: RAM, the scratchpad, the registers and the GTE's; `tools/mipsrun.py` goes
on from there with the program itself, `game_main`'s loop with its drawing, its
menus and its reads off the disc's image, 25 to 90 ms a frame, and gives every
call of `PadRead` the word the recording has for it. What has to be made up is
time: a vertical blank every 282 199 instructions (the emulator's 263 lines of 2146
cycles, two an instruction), the drive (FORMATS.md, "The drive's time") and the memory
card ("The card's time"; `tools/memcard.py Bios`). With those the frames after a keyframe are the recording's own to the last bit of
its record: the calls of the pad, `rand`, the place, the HP and the hashes of the
objects, the creatures, the effects, the player, the state block and the grid --
through a change of level too, and most of the five minutes to the next keyframe.
`--game` counts them. Where it leaves the recording it is still the game's own
code playing, and what the port is held to is it.

`--port` writes those frames down as `worldframe.py` writes its own, with what a
moment in the middle of a level needs besides: every table as it stands, the save
the game would write just then (its own `save_serialise` over a copy), the banner,
the compass, the scene under way. `godot/recordcheck.gd` has the level come in out
of that save, puts the tables over it, gives the port's frame the same words, and
holds it to the game's as `framecheck.gd` does: the fields, the tables, the sounds
and the picture. A menu inside a frame is gone through on the words its latch gave
there, its picture held at each, and what it sounded, the options, the bindings,
the shop's stock and the card after; the model that turns beside a list comes in
after the drive's own time, so its yaw is taken over as it does. A movie is over at
once, but for what `str_play` does to the models: it lets go of them all and takes its three
buffers out of their heap, and a creature whose model went so throws its fire from its
middle, not from its hand, until it is next in view. Left out are the frames of a change of level from its shift on, and those a save is
read in. After a pass that differs it puts the port where the game stands
and goes on, so each counts for itself. `--sample 5` takes every fifth keyframe.
The game's side is kept in `out/recorded/`, under a digest of the code that made
it: it is the same every time until that changes. `tools/build.py` runs a sample before a
commit and all of it in the whole check; the levels the sessions are on have to
be built (`python3 tools/level3d.py 1` and so on), and one that is not is left
out and said.

`--live` takes the hand away. `--port` tells the port much of what a pass went by:
the models in memory, the blank a frame was drawn at, the words of a page and a
menu one by one. Here (`godot/livecheck.gd`) it has the scene as a player has it, every node
at its own `_process` sixty times a second (`--fixed-fps 60`, so as fast as the
machine runs it), its own heap of models, its own disc, and of the recording only what
the hands did: each word of the pad at the vertical blank the game had it, and a pass
begun when the game's was, for how long a frame takes to draw is the console's, a frame
inside a hold too -- and so is when in the pass its loop came to the drive, which is given with it, to a hundredth
of a blank: what it asked for, its look at what was in, the drawing of the objects.
After each pass it is held to the game's tables as before, and through a change of
level too, with `level_load`'s own words. What the game's side has no passes of -- a
save read, a death -- the port goes through by itself on the same words, and is held
to where the game comes out: the level, the place, the facing, the HP. Not counted against it, and said apart, is a
pass in which nothing but the bit of an object drawn (+3's 0x80) differs: two things of
one model, whose read ended between the game's looks for the one and the other. This is the check that sees what is
between the frames: the frame after a hold a blank short, and the drive's time,
were found by it.

Two things to know. A game frame is a pass of game_main's loop, and **a menu has
none**: the frames stop while it is open and PadRead goes on being called,
thousands of times, so a scripted run that wanders into the menu sits there
for good, which looks like a hang. And the process is called `AppRun`, not
`pcsx-redux`, which is the name to look for.

## How a finding usually goes

Worth writing down, because nearly everything in FORMATS.md arrived this way.

1. **Snapshot either side of an action.** `snap.py` before, do the thing,
   `snap.py` after, `diff.py` between. That gives an address.
2. **Ask the code about it.** `disasm.py <address>` gives every instruction that
   forms it. What the code does with a value is worth more than what the value
   looks like.
3. **Check it against data.** A reading that holds on one level and fails on the
   other twenty-seven is not a reading. Several claims in FORMATS.md were
   withdrawn exactly here.
4. **Write down the evidence, not just the conclusion** — in `symbols.json` for
   an address, in FORMATS.md for a format. Two findings this session were wrong
   in ways only visible because the earlier note said *how* it had been
   established.
