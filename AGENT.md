# Working on this project

You are continuing a reverse-engineering effort that turns King's Field II
(SLUS-00255) into something a modern engine can run. A lot is already decoded.
Your job is to keep going, mostly on your own, without breaking what works.

Read [FORMATS.md](FORMATS.md) for what is known, [BOOT.md](BOOT.md) for the
chain from the entry point through the logos, the title menu and the buttons,
[BACKLOG.md](BACKLOG.md) for what is not known, [TOOLS.md](TOOLS.md) for how to
run things, and `data/symbols.json` for every address that has a name and a
reason.

One thing to have in mind before reading any address: **the disc has four
executables and three of them load at `0x80011000`.** `data/symbols.json` is
`GAME.EXE`'s alone, and `OPEN.EXE`, `END.EXE` and the shell have their own
tables. Every tool takes the executable by nickname — `boot`, `open`, `game`,
`end`.

**Read those before touching anything.** Several hours were once lost to
re-deriving a fact that was already written down, and twice a tool's own
docstring turned out to be more current than the backlog entry describing it.

Four tools do most of the reading now, and reaching for them first saves the
afternoon: **`tools/rdis.py`** walks an executable from its entry point and
prints any routine annotated — names, resolved addresses, switch arms, what
each call is given, and where the port's copy lives; **`tools/consts.py`** says
what a number means and every other place it is used, including the ones the
compiler built out of shifts and adds; **`tools/portmap.py`** says which
function of the port is which code of the game, either way round, and what to
port next; and `out/rdis/game.json` is all of it as data, which
is how the last three findings here were made — by querying it rather than by
reading listings.

---

## What may be committed

**Everything committed here is published on GitHub**, history included. So
nothing that belongs to the game goes in, however it was obtained and however
far it has been transformed:

* the disc image, any of its four executables, or any file from `extract/`;
* anything decoded from them — images, models, sounds, movies, the game's
  text, level data, or any table of the game's bytes, the conversations'
  bytecode among them;
* long stretches of the game's code, whether as a listing, a hex dump or the C
  that `tools/pseudo.py` and `tools/decomp.py` make of it.

What goes in is this project's own work: the tools, the notes, the names and
the evidence for them, the port, and short quotations — a few instructions, a
few bytes, a line of text — where a finding cannot be followed without them.
Everything else the tools regenerate from the reader's own copy of the disc,
into `extract/` and `out/`, which `.gitignore` keeps out. **A tool that writes
anywhere else needs a `.gitignore` line before its output is committed.**
`godot/escript.json` and `godot/quest.json` — every conversation's bytecode and
every quest hook as C — went in unnoticed and had to be cut out of the whole
history before the first push.

Nor anything private: no keys, tokens or passwords, and nothing you would not
put on a public page under your own name.

If you are not sure something may be published, leave it out and ask.

---

## The method that got this far

This is the part worth copying. It is not a style preference; each rule is here
because breaking it produced a confident wrong answer.

**Make the game state the answer.** The wall decode was stuck for a long time
while it was scored against a hand-drawn map. It came apart in an afternoon once
`emu/bp13.lua` started logging the arguments going into `tile_collision` and the
mask coming out, because then a reimplementation either reproduced the game's
own answer or it did not. Prefer a breakpoint that captures *input and output*
over reading a value out of RAM: the struct at `0x801e6470` looks like it holds
the answer and does not, since ten call sites share it and every monster
overwrites it.

**Verify by reimplementation, not by inspection.** Write the model out in
Python, run it against the logged calls, and report the exact count. "Looks
right" is not a result; "4264 of 4264" is.

**A permissive metric will lie to you.** The withdrawn wall decode scored 90.6 %
on a per-edge test and overlapped the real geometry by 12 %. If a score is high
and the recall is poor, believe the recall.

**Write down the evidence, not the conclusion.** Every entry in
`data/symbols.json` carries *why*. Two findings were caught as wrong only
because the earlier note said how they had been established.

**Withdraw loudly.** When something turns out to be wrong, say so in the
document that carried it, and say what the mistake was. FORMATS.md has several
of these and they are the most useful paragraphs in it.

**Say which kind of thing each number is.** There are three, and they must never
be confused in prose or in code comments:

* *read off the code* — transcribed from the MIPS, e.g. the collision opcodes;
* *fitted* — chosen to match observation, e.g. `HOFF` was, until the real
  argument was captured;
* *guessed* — neither, e.g. the tick rate `godot/player.gd` runs the movement
  at, which no recording has settled.

A guess presented as a reading is the worst failure mode available here, and it
has happened.

---

## The port and the game, one to one

**Every function in `godot/` says what it is in the game, and the tools hold
it to that.** It is what lets a question about the port -- "why does the door
wait here?" -- go to the right instructions in one step, and a question about
the game -- "does the port do this?" -- be answered without reading the port.
It is a rule, not a convention: `tools/portmap.py --check` fails without it.

* **A function that reproduces code of the game** says so in the comment block
  directly above it, with no blank line between, one line for each piece of
  the game it reproduces:

  ```gdscript
  # @orig game:0x8004e928 actor_turn  status:transcribed
  # @orig game:0x8005205c actor_tick+0x1fb4  status:transcribed -- opcode 6's arm
  ```

  The executable (`boot`, `open`, `game`, `end`); the address -- a routine's
  first instruction, or where the stretch it reproduces starts inside one; the
  symbol table's name for that address, `routine+0xoff` inside a routine; and
  the status: `verified` with the count, `transcribed`, `partial` with what is
  missing, or `guessed`. A function that folds two routines into one carries
  two lines. Two functions that split one routine each point at their own
  stretch. Something the port does on its own inside such a function is said
  in the note.
* **A function with no counterpart in the game** says that, and which kind of
  the port's own code it is: `# @port engine -- why` (Godot's side: nodes,
  meshes, input, timing), `data` (reads what a tool wrote; the tool is where the
  game was read), `check` (self-test, comparison, debug views) or `helper`
  (arithmetic the CPU did unasked, small utilities). A file that is all of one
  kind -- the self-test, the side-by-side comparison, the viewer -- says it once
  in its header with `# @port-file check`.
* **Every address in a comment names its executable.** The file declares its
  own once in its header, `# @exe game`, and an address from another executable
  is written `open:0x80013a20`. Those plain addresses are citations, and the
  listings print them against the instruction.
* **The name in a marker is the symbol table's.** Rename a symbol and `--check`
  lists every marker still carrying the old name; fix them in the same commit.

To go between the two:

```
python3 tools/portmap.py godot/ai.gd:turn     the port's side: what in the game it is
python3 tools/portmap.py godot/ai.gd:213      the same, by line
python3 tools/portmap.py game:0x8004e928      the game's side: what copies it, and
                                              every line of the port that cites it
python3 tools/rdis.py game 0x8004e928         the listing: `; port:` for the routine,
                                              a line per stretch the port pins, and
                                              the port's citations at the instructions
```

and PORT.md is the whole table, regenerated by `tools/portmap.py --doc`.

**When a function changes, its marker changes with it.** An arm newly ported
is a new line, or a note that no longer says it is missing; a recording that
checks it moves `transcribed` to `verified` with the count. **When the game and
the port turn out to disagree, say so in the marker** -- `partial`, and what
differs -- and in BACKLOG.md, rather than leaving a `transcribed` that is no
longer true. The first full pass found a dozen such, from a dead copy of
`in_oriented_rect` with the wrong arithmetic to a `_tick` claiming a routine it
only called; BACKLOG.md, "The port against the game", has the ones still open.

A marker says the port reproduces that code. It does not say it reproduces it
correctly; that is what the recordings are for.

**How much of the game the port has is counted, every run, in two parts.**
`portmap.py` (the summary, `--check`, `--doc`, `--progress`) prints a
`progress:` line over each executable's own code -- below the first routine
the Sony library's own messages name (`tools/psyq.py`), the game's objects
being linked first:

* **the game's logic** -- what the game decides: the player, the creatures,
  the objects, the levels' code, the menus, which light and which sound --
  is the share in routines whose start a marker claims, verified and
  transcribed whole, **partial at half** (a convention: its note says what is
  missing, not how much). This is the figure that says how close the port
  is, and the one to move.
* **the engine** -- every routine whose whole job is a mechanism of the
  console's the port has Godot for: the picture (the GTE's transforms, the
  primitives, the ordering tables, VRAM), the disc and the resource queue,
  the sound chip's uploads, the memory card, the movie decoder, the heap, the
  BIOS -- is listed in `data/engine.json`, each with what in the port does its
  job, how fully (done, partial at half, none, or unreached when nothing in
  the game calls it) and what of it shows that the port lacks. Such a routine
  is not transcribed; a visible rule inside one -- a light, a face culled, the
  view's choice of cells -- is its `missing` until the port has it, and when
  the port has it the routine's entry says where.

A routine is the logic's or the engine's, never both: `--check` fails on an
entry a marker also claims at its start, as on a name not the symbol table's.
**When in doubt it is the logic's** -- anything that decides what the player
sees, hears or can do, or that gameplay reads back (`vblank_count`, the
level's busy flag), stays out of the engine, so the logic's figure can only
understate. The whole own code by the markers alone, as first counted, is
the line's last figure, kept for the history. The figures are in
`data/progress.json`, with a line of history each time one moves; while the
port is ahead of the record the same commands print `progress changed since
the record: ... -> ...`, and `--doc` (which `build.py` runs) records it.
**When a commit moves them, tell the user the line -- the logic and the
engine, was and now -- in the report** (in Russian), and commit
`data/progress.json` with the change.

---

## Porting a routine

Until 2026-11-23 each routine was written three times: a reading in Python
(`tools/*.py`) held to the game's own code, the GDScript port, and the
harness between them -- an export and a comparison of its own in the
self-test. **Now the game is the model** (`tools/against.py`), and a routine
goes like this:

1. **Read it until you can say what it does and why** -- `tools/pseudo.py`
   and `tools/rdis.py`, the callers, the fields it touches. The port is
   written from that understanding, in the port's own terms, with the
   marker above it; it is not a transliteration, and FORMATS.md gets the
   finding when there is one.
2. **Its fields in the script's `MEM`** -- where in the game's memory each
   field the routine reads or writes lives -- and, for one the port works out
   rather than keeps (the view's yaw), `mem_set`/`mem_get` with the
   working-out said beside it.
3. **A `Spec` in `tools/against.py`** -- how its cases strew the state over
   the snapshots, its arguments, what to stand in for (`rand`, the sounds),
   the memory around it a case carries, and which outputs the port need keep
   no field for and why -- **and its call in `godot/selftest.gd
   _against_call`**: the arguments out of the registers, what they point at
   out of the case. An arm of `object_interpreter` is a Spec with `arm=True`
   (its slot the argument, its record the context) and a call in
   `_against_arm`, which runs the port's arm on a view of the record
   (`godot/objrec.gd`) over the object table; the self-test holds every byte
   of the record.
4. `python3 tools/level3d.py 0`: the self-test's `against the game:` line
   holds the function byte for byte -- every output, every field left alone,
   the sounds in order, the draws. Put a bug back once to see it fail before
   believing it passes.

A Python reading is still worth writing when something else needs it -- a
replay, a level-wide check, a tool that builds the port's data -- but it is
no longer the way to the port. The checks written the old way stay; their
numbers are no worse for it.

---

## What counts as done

A change is finished when all of these hold:

1. The claim is verified against the game, with a number in the output.
2. The checks pass, as "Checking before a commit" below says: the ones the
   change reaches before every commit, all of them every third commit and
   before the work is handed over.
3. If it touches the Godot build, `python3 tools/level3d.py 0` ends with
   `godot loads the project cleanly` (`--changed` runs it when it is
   reached).
4. FORMATS.md, BOOT.md, BACKLOG.md, TOOLS.md and the symbol tables are updated
   to match, including anything now withdrawn.
5. `python3 tools/portmap.py --check` passes: every function in `godot/` is
   placed against the game, every marker names a real address by its real name
   and says how far it went, and every address in a comment has its executable
   ("The port and the game, one to one", above).

Do not report a step as complete without 1, 4 and 5.

### Checking before a commit

The whole of `python3 tools/build.py --check` is about 4.4 hours of work --
two thirds of it the 67 parts of `tools/effects.py` -- and takes some 21
minutes on 16 cores, never under 16; most commits reach a few of its 130
steps. So (agreed with the owner, 2026-11-16):

* **Before every commit: `python3 tools/build.py --changed`.** It runs the
  steps the uncommitted change can reach -- by name, through the imports,
  docstrings aside -- portmap's always, and `level3d.py 0` with the self-test
  when anything in `godot/` or a name of `tools/level3d.py` is reached, and
  after it the window's picture and a sample of the recorded sessions
  (`recorded.py --sample 5 --frames 100`, once with the port told what each
  pass went by and once playing by itself, `--live`; the whole `--check` goes on from
  every keyframe); 2 to 5 minutes as a rule. Its first line says what it
  reached and how many steps it took.
* **The whole `--check` every third commit, and always before stopping to
  hand the work over** -- the end of a run the owner asked for, a report, a
  pause. `--changed REF` checks everything since REF (`--changed HEAD~3`
  for the last three commits) when that is all that is wanted.
* **The whole `--check` at once** when the change renames or drops a name
  in `data/symbols.json` (`--changed` then reaches nearly every step through
  `mips.py` anyway), or touches the machinery everything stands on -- a
  check's output format, `tools/build.py`'s step list in a way that could
  drop a step, or something the selection cannot see (a file read by a
  path built at run time).
* **`python3 tools/usecheck.py` after a handover** and after a change to how
  the port's parts hand rows to one another: USE before every level's
  objects headless, the script errors counted (`--fight`: before every
  creature, attack and magic; `--talk`: every conversation, its lines and
  services). It is not a step of `--check` (a minute and
  more a level); exit 1 on any error. `-j 6 --out out/godot_uc`, over a
  copy, runs six levels at once beside the rest of the work (TOOLS.md).
* **A failure the whole run finds** that `--changed` let through is fixed in
  a commit of its own, and the report says which commit it was in and why
  the selection missed it -- then `tools/build.py`'s selection is taught
  what it missed.

### What is standing, as of the last run

```
the collision, against the game's own answers          8075 of 8078
the level table, against the snapshots                 20 of 20
award_exp and the excellector's growth, against the    840 of 840 runs, the calls,
game's own over every level (tools/levelup.py --game)  the rolls and all of RAM
                                                       but the stack
the movement, against the watchpoint                   48 of 48, 15 of 15
the conversations, against what was played             44 of 44
the equipment tables, against a RAM snapshot           3264/3264, 2112/2112, 16/16;
                                                       player_recalc_stats 483 of
                                                       483 values over 21 snapshots
the conversation hooks, two readings of one table      23 of 23
how much of the game the port has (portmap progress)   the logic 100.0% of 69 742
                                                       instructions; the engine
                                                       100.0% of 11 604; all as
                                                       first counted 85.7%
the port against the game, function by function        2336 of 2336 placed: 911
                                                       reproduce the game, 1425 the
                                                       port's own; 1020 markers and
                                                       2137 cited addresses, every
                                                       one resolving
actor_start_anim's +2, which nothing turns on          4 reads of 0x80199148 and
(tools/ai.py --anim-flag)                              0x80199150, no store or
                                                       address made in the four
                                                       executables and 28
                                                       overlays; 0 in 22 of 22
                                                       snapshots
the object loader, against 13 snapshots                angles 4344/4352, scale and
                                                       position 4352/4352, opcode
                                                       4226/4226, grid exact on 7
the whole object table, against the game's own        753 984 of 753 984 bytes,
load_object_placement (tools/objload.py --table)       every level, 396 slots
the running world: level 0's scene played headless     347 of 347 objects in the
(godot/worldcheck.gd, at the end of level3d.py 0)      port's table as loot.gd
                                                       has them, walk.gd's 284 as
                                                       the table says, a chest's
                                                       thing hidden, then drawn;
                                                       the levels' code reading
                                                       and writing the table;
                                                       USE on slot 23's save
                                                       point, its screen, "yes",
                                                       and the save on a blank
                                                       card, believed, the place
                                                       in it the player's; on a
                                                       card unformatted, the
                                                       question both ways; USE
                                                       before each of its four
                                                       traps at rest, 4 of 4
                                                       sprung and swinging;
                                                       every lift's and wall's
                                                       tables and 24 rects
                                                       stamped, the collision
                                                       19 200 of 19 200 in step
                                                       with the grid; the
                                                       objects' arms in the
                                                       game's slot order, 385 of
                                                       385 slots in five frames
somebody's play gone on with (tools/recorded.py        522 226 of 522 226 frames,
--port --frames 100000): from each of the 129          every table, rand, the
keyframes of the 18 recorded sessions to the next      sounds, the pages, the
the game's own code and the port side by side          lights and the picture
the same played by the port itself (--live): its       524 644 of 524 644 frames,
own time, disc, models and menus, and of the           and out of 43 of 43
recordings the hands alone                             changes of level, deaths,
                                                       loads and warps where the
                                                       game is
the lighting table, against every snapshot             89 856 of 89 856 bytes
the panel's sprite table, against every snapshot       520 of 520 fields
the compass's records, against every snapshot          105 of 105 fields
the menus' turning model, against the buffers the       10 of 10 buffers of five
console drew (tools/menumodel.py): sub_8004290c and    snapshots, 1759 packets:
model_prims by the GTE's own arithmetic                corners, colours, UVs,
                                                       page, command and depth
the swinging door, against the bp24 recording          226 of 226 steps
the double doors, against the game's own arms for      18200 of 18200 frames, 140
opcodes 0x1b and 0 (tools/doors.py double_game_check)  runs over all 35 doors, the
                                                       calls and all of RAM but
                                                       the stack
the lift doors, against the bp27 recording             3528 of 3528 steps; the doorway
                                                       answers, the player 1078 of
                                                       1078, the creatures 457 of 457
the chests' lids, against the snapshots                8 of 8 opened lids on the
                                                       lid's path, one moving
the conversations a USE at a time, bp21                4 of 4 recorded conversations;
                                                       21 of 21 calls op for op
the menus, against their snapshots' frames             16 of 16 frames primitive for
                                                       primitive: use item (scrolled
                                                       too), the main page with the
                                                       status page, the equipment
                                                       screen, its list and prompt
the MAGIC, BUTTON, USE MAGIC and storage lists,       160 of 160 frames; USE
against the game's own ui_panel (modes 4, 0x10, 2      MAGIC's list as the game's
and 7) over menu1; ui_panel in every mode              own menu_use_magic builds
0..0x12 (tools/ui.py panel_modes_check)                it, 40 of 40; every mode
                                                       380 of 380 frames
the storage, against the game's own menu_store and    200 of 200 runs of scripted
menu_take_out run whole over menu1                     pad words, every ui_sound in
                                                       order (the shops, BUTTON
                                                       CONFIG, OPTIONs 1 and 2, QUIT
                                                       and the inn alike); 200 of
                                                       200 lists
BUTTON CONFIG, against the game's own options_screen   112 of 112 frames; 120 of
and menu_button_config over menu1                      120 runs of scripted words
OPTION 2, against the game's own sub_800252f4,         72 of 72 frames; 120 of 120
ui_display_values, menu_display and panel_colours      runs; 20 of 20 colour sets
OPTION 1, against the game's own sub_80024a78 and     48 of 48 frames; 160 of 160
menu_sound over menu1                                  runs
QUIT GAME, against the game's own over menu1           8 of 8 frames; 100 of 100 runs
the message box, against the game's own sub_8001eb3c  4 of 4 boxes
LOAD, against the game's own save_title_numbers and   33 of 33 titles; 40 of 40
ui_panel mode 8                                        frames
the shops, against the game's own ui_panel,            45 of 45 frames; 200 of 200
shop_buy and shop_sell over menu1                      runs, 5 of 5 aimed
the inn, against the game's own and the levels' own   4 of 4 frames; 100 of 100
night hooks run from their overlays                    runs; 24 of 24 heals
the guide, against the game's own sub_80024f88        12 of 12 pages and frames
the menus beside the emulator: the game's own calls   66 of 66 menu frames of a
of its drawing routines, caught (kfrec.lua            session played by hand,
menu_arm) and run through menu.gd's copies, against   primitive for primitive: the
the frame the game drew                               main page and its status,
                                                      the equipment's ten lines,
                                                      the helm's list and prompt
the spells unlocked, against every snapshot            21 of 21
Silviera's key on a pedestal, silv1 and silv2          7 of 7
the drops, against the snapshots                       5 of 5 lying as the fall leaves
                                                       them (consistent, not a proof)
the creatures' behaviour tables, against snapshots     168 896 of 168 896 bytes,
                                                       69 of 69 awake actors
the creatures' machine, against the bp16 act= log      level 0: 316 of 316 runs,
                                                       15847 of 15851 frames with
                                                       every field logged; level
                                                       4: 221 of 221, 7200 of 7216
                                                       (before: 261 of 261 runs,
                                                       12095 of 12098 on level 0)
the spores, against the bp26 recording                 118 of 118 frames,
                                                       118 of 118 strikes
the effect machine, against the game's own             189 of 189 runs, 5144 of
effect_spawn and effect_driver over the snapshots      5144 frames all 128 slots,
                                                       4284 of 4284 strikes, every
                                                       sound in order at its place
                                                       (and so in every check of
                                                       the machine below);
                                                       effect_aim 600 of 600
the walking, against the recording (replay rung 2)     124 891 of 125 116 frames;
                                                       447 of the 455 that touch
                                                       an object, 76 of 76 a
                                                       creature
the run (USE held), against bp16's speed caps          150 129 of 150 129 frames,
                                                       92 of them above 200
what a hit leaves, against the game's own              player_take_hit 840 of 840
player_take_hit and sub_80030e14 over the snapshots    hits; sub_80030e14 84 of 84
                                                       runs, 13 057 of 13 057
                                                       frames
the healing spells' effects, against the game's own     126 of 126 runs, 2698 of
effect_spawn and effect_driver                         2698 frames, slots, fields
                                                       and lighting
a creature's hit, against the game's own              1260 of 1260 hits, every
actor_take_hit                                         flag path, 200 actors
the fire ball end to end, the game's own collide,      84 of 84 runs, 988
actor_attack_player and actor_take_hit                 frames, 15 struck, 11 dead;
                                                       stone 63 of 63, wind
                                                       cutter 63 of 63; haze,
                                                       shudom, walwind, earth
                                                       wave, bortecth, meteor,
                                                       orladin, tornado, fire
                                                       wall, fire storm, flame,
                                                       flash, lightning (the
                                                       creatures' two too),
                                                       freeze and thedek 126 of
                                                       126 each;
                                                       every weapon's spell, 126
                                                       of 126 each (dark slayer's
                                                       also back at the player
                                                       and into the walls)
what a creature's volley throws, against the game's   3687 of 3687 volleys, every
own actor_animation_effects, and the kinds only        slot and creature, 915
creatures throw, end to end                            along a limb; the
                                                       twenty-two creatures'
                                                       kinds, the lob, the
                                                       charge and the flash
                                                       (arms 0x12 and 0x14,
                                                       homing on the player)
                                                       among them, 63 of 63 each
the fire ball, against the game's own effect_spawn    168 of 168 runs, 914 of
and effect_driver (its world stood in for)             914 frames, queries, hits;
                                                       Seath's sword's 168 of 168
                                                       with its own collide_query
                                                       210 of 210, 2512 frames,
                                                       34 hits on a creature
the attacking arms, against the game's own             840 of 840 casts, every
player_action (aim, creature in sight, spawns)         spawn and argument
player_action whole, every action against the game's   1512 of 1512 attacking,
own (tools/magic.py --whole)                           252 of 252 healing, 1638
                                                       of 1638 doing nothing
the title's menu, against OPEN.EXE's own             200 of 200 runs of 12
title_layer_c and title_confirm_fade (tools/title.py)  calls; 4 of 4 choices,
and title_layer_a and _b (ab_check)                    frame for frame; the
                                                       layers a and b 200 of
                                                       200 runs, 12 000 calls,
                                                       every primitive
the ending, against END.EXE's own end_main,           12 of 12 overlay_args, 6
end_movie_rect and end_play_movie (tools/ending.py)    of 6 rectangles, 9 of 9
                                                       movies played
player_turn whole, against the game's own             1260 of 1260 frames, the
(tools/magic.py --whole, turn_check)                   calls in order and the
                                                       fields
a thing used, against the game's own use_item over     2800 of 2800 runs: calls,
every level (tools/useitem.py)                         answer, pack, figures,
                                                       categories and 396 object
                                                       records; the truth glass's
                                                       three pages, the flask,
                                                       every key; eight levels'
                                                       own entry 2 run, the
                                                       things handed to levels
                                                       1's and 2's creatures;
                                                       object_signal 280 of 280
the needle on block 6, the statues' scene, against    120 of 120 runs, its frames
the game's own use_item (tools/useitem.py --statues)   stood in: calls, answer,
                                                       story bytes, 396 objects,
                                                       the creature's bytes and
                                                       behaviour, the frames
                                                       ticked and drawn
the levels' own entry 2 where the runs above seldom   120 of 120 runs each of
go, out of their overlays (tools/useitem.py --own)     levels 4, 8 and 17: level
                                                       4's 64 calls of frames in
                                                       order, level 17's made
                                                       object byte for byte --
                                                       every level's entry 2 read
the levels' damage hook, entry 18, out of their       120 of 120 hits each of
overlays (tools/levelin.py --hits)                     levels 0, 12 and 26: the
                                                       damage, the calls and all
                                                       of RAM but the stack
what a conversation's 0xf4 runs, against every        2400 of 2400 runs: calls,
level's own entry 4 (tools/hooks.py)                   flags, pack, categories,
                                                       skills, spells and 396
                                                       object records; 45 arms
what a level does as it comes in, against every       1120 of 1120 runs, all of
level's own entry 5 (tools/levelin.py); the            RAM but the stack; 21 of
creatures' categories against the snapshots            21 snapshots, 1167 slots
the trigger rectangles, against the game's own        1500 of 1500 runs, all of
opcode 0xe1 and every level's entry 3                  RAM but the stack; fifty
(tools/triggers.py)                                    records on 14 levels
what a level does every frame, against every         1680 of 1680 runs, the
level's own entry 1 (tools/ticks.py)                   rolls and all of RAM but
                                                       the stack
the scenes, against the game's own cutscene_step,    960 of 960 runs; 540 of 540
opcode 0xe4's arm and every level's entries 10         of the arm; 1680 of 1680 of
and 7 (tools/scenes.py)                                entry 10 and of entry 7 --
                                                       calls and RAM
level_overlay_tick whole, against GAME.EXE's own     1120 of 1120 runs, the
(tools/ticks.py whole_check)                           rolls, the calls in order
                                                       and all of RAM but the stack
what a level does when a creature dies, against     1680 of 1680 runs, the
every level's own entry 19 (tools/deaths.py)           calls in order and all of
                                                       RAM but the stack
what a barrel, a body or a grave gives, against     2000 of 2000 runs, the
every level's own entry 0 (tools/barrels.py)           calls in order and all of
                                                       RAM but the stack; 198 of
                                                       198 lines of the twelve
                                                       tables said
the fountains, against the game's own              400 of 400 runs at the ten,
object_interact (tools/fountains.py)                   the calls in order and all
                                                       of RAM but the stack
level 2's lake, against the game's own opcode 0x5f    672 of 672 runs, the calls
and the level's entry 9 (tools/lake.py)                and all of RAM but the
                                                       stack
the traps, against the game's own opcodes 0x51, 0x52, 4500 of 4500 frames over 100
0x55, 0x5a and 0x32, object_vertex_point and           objects of five levels, the
model_vertex (tools/traps.py)                          calls and all of RAM but
                                                       the stack
the pads and the plain with no end, against the      960 of 960 runs over all 16
game's own opcodes 0xeb and 0xea and world_slide       pads, 320 of 320 over the 8
(tools/warps.py)                                       strips, the calls and all of
                                                       RAM but the stack
the levers, the trees and the slabs, against the      7200 of 7200 frames over 45
game's own opcodes 0x53, 0x56 and 0x58 and             objects of six levels, the
object_signal (tools/levers.py)                        calls and all of RAM but
                                                       the stack
level 7's teleports, against the game's own opcode    480 of 480 runs, the calls
0xe8, and its pedestal, the game's own arm,            and all of RAM but the
object_use_state and the overlay's entry 9             stack; 1440 of 1440
(tools/teleports.py)                                   frames, field by field
a thing into the pack and out, against the game's     1680 of 1680 runs, the
own give_item and take_item with every level's         answer, the calls and all
entries 6 and 11 (tools/givetake.py)                   of RAM but the stack
a session against its replay in another process,      5158 of 5159 frames across a
rand's state, the player and every table's hash        level change; 659 of 659 from
(tools/playlog.py)                                     a keyframe; 528 of 528 of a
                                                       session recorded in the window
the warp, against the game's own warp_to               280 of 280 runs, every
                                                       record, calls and fields
what a change of level writes of the player, off       4 stores in 114 routines:
the walk (tools/crossing.py player_check)              the place, spawn_anywhere
Orladin's seals and pedestals, against the game's      7600 of 7600 frames of the
own arms (tools/seals.py)                              seals, 3240 of 3240 of the
                                                       pedestals, every field
the level map's marks, against every snapshot, its    930 of 930 slots as read,
arrow against every finished session and its ground   372 of 372 holders naming
against the cells (tools/livemap.py --check)           theirs; 52 552 of 81 315
                                                       moving frames along the
                                                       arrow, 9 396 back (13
                                                       sessions); 96.2% of floor
                                                       and rock as their cells
the screen's fade, against the game's own              840 of 840 quads, 40 of 40
screen_fade, screen_fade_draw and fade_frames;         runs of fade_frames, the
the planes' tints, overlay_plane_18, _19 and _17       texture in 19 of 19 VRAMs;
(tools/fade.py)                                        the tints 420 of 420 runs,
                                                       their texels 19 of 19
casting, against the game's own cast_spell,            1260 of 1260 of each:
player_action, player_turn and the controller's end    casts, actions, pending,
                                                       timers, the USE stretch,
                                                       the square button's thing
what is held or worn, every frame, against the game's  4200 of 4200 runs over 21
own last stretch of player_controller (tools/worn.py)  snapshots, the fields, the
                                                       calls, the draws and all of
                                                       RAM but the stack; the
                                                       record pointers 167 of 167
the knock-back, against the bp16 recording             171 of 171 frames, 7 of 7
                                                       lengths, 6 of 6 landings
the port against the game's own code, byte for byte   21333 of 21333 cases:
(tools/against.py, the self-test's against the game:)  apply_damage, hp_add,
                                                       player_throw, player_knock,
                                                       player_knock_hard,
                                                       plane_depth_check,
                                                       player_restore,
                                                       clear_movement_state,
                                                       item_consume (its
                                                       cures and holds among
                                                       it), equip_armour,
                                                       equip_weapon (with
                                                       player_recalc_stats),
                                                       new_character and
                                                       save_loaded_fixup (with
                                                       set_spell_a and _b)
                                                       over every snapshot;
                                                       vblank_tick and
                                                       render_flags_reset;
                                                       sub_8002b80c, the
                                                       player a creature's
                                                       flash looks for;
                                                       object_interact's walk
                                                       and every class's arm
                                                       over all 28 levels'
                                                       tables (KFInteract);
                                                       reset_story_flags;
                                                       object_lerp; the aim
                                                       sub_80046dcc; the lid's and
                                                       the falls' arms through
                                                       the object table; the
                                                       loader over every level,
                                                       the table and the grid;
                                                       opcodes 9, 0xe6 and 0x12
                                                       (0x16), and 0x31 and 0x59
                                                       (the grid too), 0xe7,
                                                       0x57, 0x11 (with
                                                       object_use_state) and
                                                       0x08, and object_mode
                                                       whole, on
                                                       records changed to
                                                       them; the
                                                       light table;
                                                       map_mark_seen; the talkers'
                                                       lines (build_seq_index,
                                                       seq_lookup); the allocator,
                                                       level_state_write and
                                                       save_serialise; the card's
                                                       ten boxes and card_state;
                                                       the records' four walkers
                                                       and text_fetch_page's list;
                                                       USE and the menu's button
                                                       (sub_800305d8), its calls;
                                                       the creatures' table,
                                                       actor_table_build on all
                                                       28 levels and strewn, its
                                                       collide_at_cell the port's
                                                       collision, and
                                                       actor_table_clear;
                                                       actors_retire_marked;
                                                       entity_table_init; the
                                                       menus' turning model,
                                                       menu_model_pick and
                                                       sub_80025be8, and
                                                       ui_menu_chrome whole
the card's question, against the game's own           40 of 40 frames, 100 of
card_format_question over menu1 (tools/cardq.py)      100 runs; the title's
                                                       screen, read_overlay_arg2
                                                       whole, 120 of 120 runs
level 3's smith's choice, against the game's own      40 of 40 frames, 100 of
smith_choose over menu1 (tools/smith.py)              100 runs; the call held
                                                       at it, 3 of 3
the PAUSE screen, against the game's own              40 of 40 frames, 100 of
sub_8001a634 over menu1 (tools/pausescreen.py)        100 runs, the music's cues;
                                                       the menu's cell readout
                                                       (sub_8001a9dc) 40 of 40
status/records' CONVERSATION, against the game's own  40 of 40 frames, 100 of
text_pager over menu1 (tools/records.py)              100 runs, the entries read
the sage's choice, against the game's own             40 of 40 frames, 80 of 80
sage_choose over menu1 (tools/sage.py)                runs, the guide's table
the title's screen played headless (titlecheck.gd)    CONTINUE on a card into
                                                       the world: the list, "yes",
                                                       the player where the save
                                                       has them, on the ground, no
                                                       opening scene, the fade
                                                       back; then the pause menu's
                                                       LOAD of it through
                                                       level_enter_anew, the same
the fairy's map view, the papers' and Ichrius' key's   100 of 100 frames,
choice, against the game's own over menu1              primitive for primitive;
(tools/mapview.py)                                     the key's 200 of 200 runs;
                                                       the views' 200 of 200 runs
what a hit does to the player, against the game's     1260 of 1260 runs over
own apply_damage, player_knock, player_knock_hard      every snapshot, all of RAM
and player_throw (tools/knock.py --game)               but the stack, the sounds
the creatures' HP, against 13 snapshots                69 of 69
the player's weapon, against the bp25 recording        817 of 817 frames,
                                                       11 of 11 blows
the weapons' own spells, against the game's own        200 of 200 of each;
swing_start, weapon_may_cast, spell_begin and          400 of 400 frames of
held_item_tick's window; player_turn's combination     each; the bows'
and held_item_tick's second swing; the bows' draws     draws 1688 of 1688
                                                       frames, all 128 slots
the sound calls, against the game's own sound_play,   1260 of 1260 runs, every
sound_play_3d and the rest (tools/sound.py)            call to the library in order;
                                                       the records 21 of 21
libsnd's voices, against the library's own SsUtKeyOn  1260 of 1260 runs byte for
and its tick (tools/libsnd.py)                         byte, 1260 of 1260 ticks with
                                                       every write to the SPU; 102
                                                       of 102 open banks
the sound archive, against the disc (tools/vab.py)    111 of 111 banks, 445 of
                                                       445 tones, 433 of 433
                                                       samples, 23 of 23
                                                       sequences; 15 of 15 and
                                                       19 of 19 level bytes;
                                                       the samples by ear, clean
the flames, against the game's own render_walk loop    210 of 210 runs over 21
(tools/props.py walk_check); the unpack against RAM    snapshots, the calls and
                                                       all of RAM but the stack;
                                                       54 of 54 fields
the refill between swings, against the game's own     420 of 420 runs over 21
held_item_tick, what is on the arms among it           snapshots, all of RAM but
(tools/weapon.py refill_check)                         the stack
the creatures' choice, against the game's own          10934 of 10934 scores over
actor_behaviour and actor_pick (tools/ai.py --score)   every level's kinds, every
                                                       arm; actor_pick 1680 of
                                                       1680, all of RAM but the
                                                       stack
actor_move_vertical, against the game's own, its two  1680 of 1680 runs over
queries answered from a script (tools/ai.py            every level's kinds: the
--vertical)                                            height, the velocity, the
                                                       state, the floor's layer,
                                                       the queries, the blows
actor_tick whole, its head, every arm and its tail,    52861 of 52861 frames over
against the game's own (tools/ai.py --arms); levels    2240 runs, every level:
25's and 27's entry 17 (opcode 0x85); the fourteen     every field, the steps,
arms no record reaches by a record changed to them;    1050 sounds, 275 blows
the throw (sub_8004e27c, sub_8001749c) and the way     with actor_blow's eight
home (sub_8004eaf0) asked alone                        arguments, 466 of their
                                                       own player_take_hit,
                                                       the vertices, 121
                                                       volley entries, rolls;
                                                       the fliers 6029 of 6029
                                                       (0x12 among them); the
                                                       throw 600 of 600, 472
                                                       thrown; home 600 of 600;
                                                       0x85 on 25 and 27 6223 of
                                                       6223; the tail for a part
                                                       840 of 840 (--tail)
which cells are seen, against the game's own          1120 of 1120 runs over
view_table_build (tools/view.py --check)               every level, view_table
                                                       and all of RAM but the
                                                       stack
what render_walk asks of the view, against its own     280 of 280 runs, every
creature, effects and object loops (tools/view.py      level: the creatures
--walk)                                                drawn and their marks,
                                                       the effects drawn; the
                                                       objects 224 of 224
the light a model is drawn with, against the game's   840 of 840 runs over
own draw_model_plain (tools/lighting.py --light)       every snapshot: the GTE's
                                                       light and colour
                                                       matrices, background, fog
the light an object is drawn with, against the        1757 of 1757 draws over
game's own render_walk object loop, draw_model_plain   every level: the routine,
and draw_model_lit (tools/lighting.py --objects)       the light and colour
                                                       matrices, background, fog
the sounds of a place, against the game's own         1464 of 1464 runs over
stretch of render_walk (tools/ambient.py --check)      every level's 61 zones:
                                                       the mark, the sound,
                                                       the clock, all of RAM
the creatures' sound banks, against the game's own     1260 of 1260 runs over
sound_banks_keep (tools/banks.py --check)              every snapshot: the
                                                       closes and reads, all
                                                       of RAM but the stack
the creatures' fences, against the bp16 act= log       5006 of 5006 positions
the creatures' animation, against the actor caches     11 of 11; model_vertex, the
(tools/anim.py), and the game's own model_vertex       game's own, 1260 of 1260
over every snapshot's models (vertex_check)            vertices, 1196 an object's
                                                       own
the level's record, against the game's own writer     84 of 84 streams, 71 718
and reader (level_state_write, apply_level_state)      bytes; 90 of 90 applied
the saves on the memory card, against the game's own   save_restore 534 566 of
save_restore and save_serialise                        534 566 bytes, 3 saves and
                                                       20 random buffers;
                                                       save_serialise 494 592 of
                                                       494 592 over 21 snapshots
the video memory, against every snapshot               2 994 944 of 2 998 544;
                                                       object pages 779 760 of
                                                       782 320 (the rest: the
                                                       water's scroll offset)
the pseudocode, against the instructions it is read    129 762 of 129 762 block runs
from (tools/pseudo.py --check)                         over the four executables,
                                                       three ways of folding
```

and in the Godot self-test:

```
movement 690 of 690 · steps 750 of 750 · creature steps 384 of 384
creature runs 480 of 480 twice · creature scores 224 of 224 · creature arms 4281 of 4281 frames (180 runs, every opcode of actor_tick's switch, the vertices and the arms' own hits among them) · creature throws 199 of 199 of the game's own sub_8004e27c · creature parts 160 of 160 · creature falls 224 of 224 · the view 160 of 160 and 2560 of 2560 tests · sound banks 120 of 120 · the zones' sounds 300 of 300 · the light 200 of 200
levels 60 of 60 · angles 400 of 400
conversations 43 of 43, and 25 of 25 steps the emulator recorded
damage 6 of 6 · knock-back 10114 of 10114 · weapon 12020 of 12020
fences 600 of 600 · animation 599 of 599
equipment 80 of 80 · menus 139 of 139 (ui_panel in every mode and ui_prompt in every kind among them), the turning model 10 of 10 buffers, 361 of 361 storage, equipment, USE MAGIC, guide, shop, inn,
BUTTON CONFIG, OPTION and QUIT runs (their sounds among them), heals and panel colours, 28 of 28 control schemes as the game's
own apply_control_scheme
directions 400 of 400
routines 20163 of 20163
saves 107 of 107, the 5 on the cards read into the port and written again byte for byte, 40 of 40 strewn copies, and 15 of 15 files and card writes as save_write_slot writes them · level states 77 of 77 streams, 963 of 963 things made,
42 of 42 states written, 77 of 77 tables read and written again
effects 1542 of 1542 runs, 28442 of 28442 frames · aims 300 of 300 · volleys 352 of 352, 88 along a limb
the run 150129 of 150129 frames
player_take_hit 300 of 300 · the status 40 of 40 runs, 6312 of 6312 frames
casting 1200 of 1200 · what is worn 210 of 210 · props 9 of 9 heights, 40 of 40 runs · the attacking arms 240 of 240 · creature hits 400 of 400, 43 spells with no point among them
the object table 455 of 455 · use_item 828 of 828 (block 6's statues and levels 4's, 8's and 17's entry 2 among them) · statue scenes 40 of 40 · looks 120 of 120 (the levels' look routine against level 4's own) · entry 18 72 of 72 · conversation hooks 360 of 360 · entry 5 168 of 168 · triggers 200 of 200 · give and take 224 of 224 · entry 1 120 of 120 · level_overlay_tick 48 of 48 · entry 19 208 of 208 · the scenes 448 of 448 · levers 754 of 754 · traps 5700 of 5700 · warps 628 of 628 · teleports 72 of 72 · the lake 168 of 168 · barrels 140 of 140 · fountains 60 of 60, 4 of 4 ramps · the ending 31 of 31 · the title's menu 60 of 60, 4 of 4, its layers a and b 40 of 40 · warp_to 55 of 55 · seals 975 of 975 · fades 177 of 177, the planes' tints among them · sounds 400 of 400 · libsnd 252 of 252 · the chip 160 of 160 envelopes (against tools/spu.py's reference, not the game)
carry-over 62 of 62 fields and the place
```

**Tell the two kinds apart.** Against a recording or a RAM snapshot — the
conversations, the damage, the equipment, the collision, the movement — the
game is the answer. Between two of this project's own readings — the
directions, the levels, the angles, the 43-of-43 — the number says only that
two copies agree, and they have agreed about the wrong thing before: 1086 of
1086 entity scripts, for months, about bytes that were not scripts.

The exception worth keeping is the hooks: those two readings share nothing,
one scanning a routine's first instructions for a bound and a base and the
other running the whole overlay through the walker's switch resolver.

---

## Where a human is required

Stop and ask when you reach these. Do not simulate them.

**[PLAYTEST.md](PLAYTEST.md) is the list of what is waiting for a person** --
what to look at in the port and which emulator session to record, with the
cells and the buttons. Whenever a finding wants a recording or a look, add it
there (in Russian: it is written for the player-tester) as well as to BACKLOG.md,
and take it out once its number is in "What is standing".

**[IMPROVEMENTS.md](IMPROVEMENTS.md) is what the port may do better than the
game** (in Russian: the player-tester keeps it with you). The original comes
first: a difference from the game is a bug and goes the game's way. An
improvement is something the game does not do, and it only ever runs behind
the switch, **F4** (`KFGame.enhanced`, off by default): its code is the
port's own (`@port`, never `@orig`), names its number in that file, and
changes nothing while the switch is off. An idea goes into the file with what
the original does there, so the two are never confused.

* **Anything needing someone to play.** The emulator runs here with no window and
  a script can press its buttons (TOOLS.md, "A playthrough"), so what wants only
  a given button at a given moment can be run without anyone. Getting somewhere
  in the game still takes a person, and a session they recorded can be played
  back as often as wanted. Say exactly where to walk and what to do, in cell
  coordinates — the Godot build shows the cell under the player.
* **Anything needing eyes on the game.** The level was exported mirrored left to
  right for a whole round trip. No map, no top-down render and no automated
  check can see that error: they are all symmetric under exactly that flip. A
  person who remembers the game caught it in one sentence. When a change affects
  how the world looks or moves, ask for a look, and ask a *specific* question —
  "rotated, small, crooked, floating or sunk" beats "does it look right".

---

## The queue

In order. Each has an acceptance test; do not move on without it.

**1. The vertical half of movement — done.** Two premises failed first, both
caught by recordings rather than by reading: `actor_move_horizontal` moves the
*monsters*, and `player_move` (`0x8002f320`) moves the player only when thrown.
Walking is **`player_vertical` (`0x8002ed60`)** for the height and `0x8002e3f8`
for the ground plane, and the height is a rate limiter with four fall states
rather than a physics model — FORMATS.md section 4 has it in full.

Verified: `python3 tools/movement.py bp15` reports **48 of 48** of the game's own
height stores chosen exactly and **15 of 15** falling frames advancing by exactly
the velocity. `godot/player.gd` carries the model and `godot/selftest.gd` proves
the GDScript copy matches the Python one on 690 frames.

The turn is read now too: `player_look` (`0x8002f5c0`) ramps a rate to a cap by
a quarter of it a frame and adds it to the facing, and the cap is `0x20` while
forward or back is held and `0x28` when neither is — you turn faster standing
still. `godot/player.gd` carries it; FORMATS.md, "The turn".

What is left of it, and neither blocks anything: **`0x8002e3f8` is not
transcribed** (the horizontal step is 201 units a frame at speed and ramps up
from a standstill -- *update*: its refusal and slides are in, below). **The frame rate is read**: `frame_limit` (`0x80019614`)
ends every pass of the loop by waiting for the fourth vertical blank, so the
game runs at 15 frames a second, and `godot/player.gd` does now -- it ran at a
guessed 30, twice the game's speed. `emu/bp16.lua` logs `vblank_count` as `vb=`
from now on, and `tools/replay.py` says from it how often a frame overruns.

**2. The collision opcodes never seen in a log — read, and two of the six are
in.** The switch at `0x800327e8` indexes `tile_op_table` at `opcode - 0x10`, so
the whole dispatch is readable without a log: 18 handlers, 31 empty arms, and
**no shape in the game uses an opcode without a handler**.

`0x25` is transcribed and in both copies: an L-shaped wall footprint, 207 uses
on all 28 levels, and level 0 goes from 1304 wall planes to 1345 — the 41 the
old note counted. 622 of 775 probe points inside its 31 cells change their mask.
`0x17`, `0x18` and `0x19` are in too: they are not walls but **planes that
throw the player into state `0x11` when the eye goes under them**, which is why
no recording ever hit one.

`tools/collision.py` still reproduces 8075 of 8078 logged calls, unchanged.

*What is left:* `0x31` (11 uses) and `0x35` (4 uses) are located but not
transcribed, and none of the six has been seen in a log yet — **that still
wants a person walking over one of those cells with `emu/bp13.lua` armed.**
`python3 tools/collision.py walls 0` lists where they are.

**3. Object scale — answered, and then the whole loader.** The triple is also a
size, `p[+0x10] << 5` on flag `0x10`, and `load_object_placement` is transcribed
in `tools/objload.py`: the angles, the scale, the draw rule and the doors in the
grid come off the disc for every level, and the snapshot is no longer consulted
for any of them. What follows is the first answer, kept for how it was reached.

**The first answer, in the negative, which opened something better.**
The triple at `+0x2c` is not a size. `object_set_present` (`0x80044b40`) writes
`0x1000` into all three when an object is present and `0` when it is not, so it
is a **visible / not visible switch**, and it reaches the renderer through
`ScaleMatrix` (`0x80074910`), which by `0x1000` applies exactly nothing. The 59
objects on level 0 at `x0.00` are switched off, not tiny.

So the half-size objects are **not a factor the game applies at draw time**: the
position at `+0x14..+0x1c` goes in unhalved and nothing else scales. What is
left to check is the model's own units and the port's placement.

The same routine writes a byte into the terrain cell as well, and the first
reading of *that* was wrong: it is the layer's `+0`, the tile index the drawing
uses, not the shape at `+3` the collision reads, and the restore byte comes
from the type row rather than from the placement record. **So an object's
collision is still not found** — withdrawn in full in FORMATS.md, "The scale
triple is a switch".

**4. The objects with no model — answered, and mostly on purpose.** Across the
game 707 of 4838 placed objects have no usable model, and `python3
tools/objops.py --types` accounts for 696: **578 are markers** whose type row
is empty past +3 and whose opcode is in the trigger range, 76 are type 299 (the
inscription volume), 42 carry a class that means never drawn, and one is past
the end of the type table. **Ten are left, all type 298.** Type 287, the one
this item named, is a marker with 136 instances across 13 levels.

The model *rule* is read too: `model_of_type`
(`0x80040568`) says it in eleven instructions: below type 300 the model is
`type + 0x100`, and **from 300 up it is `type + 0x100 + 32 * level`**. So
`MOF.T` is banked 32 models to a level, level *n* using bank *n + 4*, which
holds for all 1424 placed objects of type 300 and above across 25 levels.
`tools/tmd.py` ignored the level — right on level 0, wrong by 32 banks on level
1, and level 0 is the only one the port has ever built.

*What is left:* 33 of those 1424 still land on an empty `MOF.T` entry, and the
`MO.T` wrapper problem below type 300 is separate and still open.

**5. Enemies.** The 265 entity records are definitions — stats and kind, no
position. Nothing places them yet. Find what does before drawing anything.

**6. The boot chain — done, and it opened three new ones.** The shell, the
opening, the title menu and the whole input path are read and in
[BOOT.md](BOOT.md), with the port following them in `godot/boot.gd`,
`godot/opening.gd` and `godot/pad.gd`. What it left open is `END.EXE`, the
save-loading path on the `GAME.EXE` side (`0x8001fa60`), and sound.

**7. What to port next, and how to find it.** `python3 tools/portmap.py --next`
ranks every routine with no marker in the port by how many routines call it,
leaving out the Sony library and anything that talks to hardware — Godot is
what those were for. Read the candidate with `python3 tools/pseudo.py game
<address>` before opening the listing; it is usually enough on its own.

The systems still entirely unported, largest first: the creature AI
(`sub_800568bc`, 4584 instructions), the object opcode interpreter
(`sub_80047010`, 3965, with its own 236-arm switch), combat and the damage roll
(`0x8002ab18` and `sub_80029500`), the inventory and the menus (the cluster
around `0x80025468`, which now reads as screens because `ui_prim_begin`,
`ui_prim_quad` and `ui_prim_add` are named), the entity script interpreter
(`0x8005c308`, whose language `tools/escript.py` already decodes), save and
load (`save_serialise`, `save_restore`), and sound.

**None of those has a recording behind it.** The method this project runs on
wants one — so for each, the first move is an `emu/bp*.lua` that logs the
routine's arguments and its answer, and a person at the emulator playing for a
minute. Reading alone gets a transcription; it does not get a number.

**`emu/bp20.lua` is that instrument for five of them at once**, and one
session has already been run through it. `out/lua_bp20.log` is in the
repository's `out/`, which regenerates — so if it is gone, ask for another: the
session is a minute of ordinary play, opening a door, taking things out of
chests, picking up herbs, and dying once.

What that one session settled: **the damage formula**, reproduced on 6 of 6
recorded hits (`tools/damage.py`); **13 of the 44 object arms**, each on
exactly the opcode the table says; the item ids, which name themselves against
`tools/itemtext.py`; **the death branch** and the crystal that stops it; and
two corrections to readings made without it.

**`emu/bp21.lua` has been run, and it earned its keep on the first
conversation.** It logs every opcode `script_interpreter` runs, and what it
logged did not match what this project had read: the game fetched
`04 05 06 07 08 09 f0 01` where `tools/escript.py` had `02 00 ff`. The whole
"1086 scripts" corpus was blocks 1..15 of each entity record, which are not
scripts. There are 43 conversations. The recording is now the anchor — 44 of
44 steps and lines in Python over four conversations, 25 of 25 in the port — and it is the pattern to
repeat: **a check between two of my own readings is worth almost nothing.**

Still unrun on that script: `cast_spell` and `skill_unlock`, a conversation
with an `f1` guard or an `f9` taken, and one whose header `+0x12` is not
`0xff` so the shop or the inn opens.

What would also help, and needs no new script: `bp20.lua` again with the five
damage types it does not print added to the `HURT in` line.

**8. Swinging doors -- in the port, and checked.** `godot/doors.gd` runs
opcode 1's arm (FORMATS.md, "A door that swings"), and `tools/doors.py`, the
same arm in Python, steps 226 of 226 frames of the `emu/bp24.lua` recording --
two cycles of the door at (41,10), one of them waiting on a player in the
doorway -- to the game's state, counter, yaw and doorway shapes. The other
door classes are BACKLOG.md item 5c.

**9. Everything else in BACKLOG.md**, which is ordered roughly by what it
unblocks.

---

## Traps already paid for

Do not rediscover these.

* **Flipping one axis is a mirror.** PlayStation Y points down and +Z away;
  negate **both** and it is a half turn. Negating Y alone reflects the world.
* **`map_d` in an MTL is a transparency map**, not a texture. Pointed at a
  colour image it makes dark surfaces vanish, which reads as missing floors.
* **Vertex references differ between archives.** `RTMD.T` stores byte offsets,
  eight to a vertex; `MO.T` stores plain indices. Counting out-of-range
  references cannot tell them apart, because small indices read as offsets
  divide to zero — in range, and drawing nothing. Score by *usable* faces.
* **A routine that plainly writes the value is not necessarily the one that
  does.** `player_move` writes the player's Y, reads exactly like movement, and
  runs only when you are thrown. Two sessions went into it. When the question is
  "what does X", a **write watchpoint on X** answers it without having to pick a
  routine first; a breakpoint on a routine you chose can only confirm the choice.
  Arm the watchpoint, then read the code it names.
* **Never `return false` from a PCSX-Redux breakpoint callback.** It deletes the
  breakpoint, so it fires once and the silence afterwards means nothing. Arm a
  control breakpoint on something known to happen constantly, in the same run,
  before believing that anything did *not* happen.
* **`out/godot/` is generated and is also a live Godot project.** The editor
  writes into it. Edit scripts in `godot/`, never there — a rebuild overwrites
  it, and a stray keystroke into its script editor once put eighteen Cyrillic
  characters into the middle of `collision.gd` and broke the whole project.
* **A stale Godot import shows the old mesh and says nothing.** Godot keeps
  converted geometry in `.godot/imported/` and only refreshes it when the
  *editor* runs — playing the project does not. So a rebuilt `.gltf` beside an
  old cache renders as it did before, silently. This cost a whole round trip:
  two real bugs were found and fixed, the files were rewritten, and the player
  looked at meshes three quarters of an hour older than the files and reported
  no change. Always run `--import` after writing geometry; `tools/level3d.py`
  and `tools/gallery.py` now do it themselves.
* **`--import` alone is not enough, and Godot's mesh compression changes
  normals.** Godot imports a scene again only when the `.gltf`'s md5
  changes, never the `.bin`'s beside it. So a rebuild that moved only vertex
  data (colours, normals) kept the old mesh: level 0's objects stayed as
  imported on 2026-11-16 for five weeks of relighting. `tools/gltf.py`
  writes the buffer's md5 into the `.gltf` now. Compressed (Godot's default
  since 4.2), some normals come back wrong, (-0.707, 0, 0.707) as
  (0, 0, -1). The project imports uncompressed (`level3d.py project`).
  A check that reads the mesh back (`worldcheck.gd _object_light`) catches
  both.
* **Godot needs `--import` before the first run** after the cache is cleared,
  or `class_name` is unregistered and every script fails to parse. Verify
  headless: `godot-4 --headless --path out/godot --import` then `--quit-after 60`.
  There is no display here; headless is the only way you can check your own work,
  and `tools/level3d.py` now runs it for you.
* **A row of the object table is an Object, not a Dictionary.** Since
  2026-11-23 loot.gd's rows are KFObjRec views over KFObjTable; `r["type"]`
  reads the same, but a parameter or a variable typed `: Dictionary` that
  is handed one raises a script error and leaves the function. Two such
  types in object_give's path froze the world on every take for a month,
  and no check took a thing through to the end; two more (an object's
  sounds, a creature waiting on a chest) were found only by pressing USE
  before every object of a level headless. Leave a row untyped, and have a
  check run the path end to end (`worldcheck.gd _given`).
* **`build.py --changed` follows `module.name`, not a path.** On 2026-12-24
  level3d.py's six slow case exports were first put side by side as
  `tools/<name>.py --export` subprocesses; from then on an edit to smith.py
  would no longer have brought in the self-test that reads smith.json, and
  nothing would have said so. They run in forked processes through
  `case_export`, which names each `module.export`. A tool run by its path,
  or a module looked up by a string, needs a name the selection can follow.
* **An address without an executable is not a fact.** Three of the four
  programs on the disc load at `0x80011000`, so `0x80013a20` names one routine
  in `OPEN.EXE` and a different one in `GAME.EXE`. Say which.
* **The button bits are the PSY-Q layout, not the hardware's.** `PadRead`
  returns the two halves of the hardware word swapped, so `0x1000` is UP and
  not TRIANGLE. An entry in `symbols.json` carried the raw reading for a while
  and named the wrong physical button for every action in the game; BOOT.md
  section 6 has the four independent places that settle it.
* **`tools/rdis.py` resolves `lui` pairs, not `$gp`.** A store like
  `sh $v1, 0x1b8($gp)` carries no address in the listing, so a search for
  `[0x8009c3cc]` finds no writer of a table `player_turn` writes every frame.
  GP is `0x8009c214` in GAME.EXE; search `0x...($gp)` as well before calling
  anything unwritten.
* **capstone does not decode the GTE**, which is most of the renderer. Use
  `tools/fdis.py`, which names the coprocessor registers — `ctc2 $t5, L11L12`
  says "light matrix" where the raw form says nothing.
* **A marker's status moves with its evidence, never ahead of it.** In one
  handover (2026-12-22, 46 commits by another agent) the logic's figure rose
  3.3 points, and 26 of the 65 statuses that rose did so with their
  function's code unchanged. Most of those followed this project's own
  precedent -- the disc's read, the decoder, the CD's wait are Godot's --
  but `verified` went onto copies of verified routines and onto readings no
  check ran, and code that did nothing or the wrong thing carried
  `transcribed` or `verified`: USE's arms for the traps and the banners
  under `match` cases no row ever has, a creature's flash asking the
  player's height as -1 where the game asks none, both loading cards drawn
  at the wrong size and in the wrong palette, the movies' skip the game
  does not have. Each was found by reading the listing against the port,
  not by a check. So: `verified` names the check that holds the function,
  with its count; a status rises only in the commit that adds the code or
  the check, and that commit says which; what a reading cannot settle stays
  `partial` and goes to PLAYTEST.md. `python3 tools/portmap.py --rises REF`
  lists every marker whose status rose since REF and whether its
  function's code changed with it -- read it before believing a handover's
  figure.
* **A state a check lays down by hand has to be one the game can come to.** Things
  put into slots 350..395 just before a level's first frame agreed with the port
  frame for frame -- and the game clears those slots a step earlier, in a pass
  the check never ran. Before a check stands in for a routine's result, run that
  routine whole once, from the state before it.
* **State that agrees says nothing of the picture.** For weeks every byte of the
  objects, the creatures and the effects agreed frame for frame while seventeen
  bodies had no node at all, 25 flames hung ten metres up and every door showed
  all its models at once. What the player sees is one step further: hold the
  nodes themselves to what the game hands its draw routines
  (`framecheck.gd _pictured`). And break the port on purpose before believing a
  check that passes at once: the first form of this one could not see a door
  drawn three times over, the outline being the same.
* **Godot's import drops an alpha that is nearly 255.** A picture whose every
  alpha is 253 or more comes in as RGB, and 254 reads back as 255; a mark in the
  alpha has to be 252 or less (`rtim.py SOLID`).

---

## How to leave the repo

Small, working commits. Tools take arguments and print what they found. Every
docstring says what the tool established and how, because that is the only place
a future reader will look. If you withdraw a claim, delete it from the document
that carried it and say why in its place.

The goal is not a finished game. It is that the next person — or the next
session — can tell exactly what is known, how it is known, and what to do next.
