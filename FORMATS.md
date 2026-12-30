# King's Field II (SLUS-00255) — recovered formats

Everything here was derived from the disc and from live RAM, or taken from
elsewhere and then checked against them. Each claim notes how it was
established, so anything marked *unverified* is a working guess.

Units: `u8/u16/u32` little-endian, `s32` signed. Addresses are PlayStation
KUSEG (`0x80000000`+). Offsets into RAM snapshots are `addr & 0x1FFFFF`.

Companion files: [TOOLS.md](TOOLS.md) is how to run any of this,
[BOOT.md](BOOT.md) follows the call tree from the entry point through the
logos, the title menu and the buttons, [EXTERNAL.md](EXTERNAL.md) holds what
other projects published and how much of it we have been able to confirm here,
[BACKLOG.md](BACKLOG.md) the open threads, and `data/symbols.json` a name and
the evidence for every address below.

**Addresses in this file are `GAME.EXE`'s.** `OPEN.EXE` and `END.EXE` load at
the same `0x80011000` and their names live in `data/symbols_open.json` and
`data/symbols_end.json`; see BOOT.md section 1.

---

## 1. The disc

| Property | Value |
| --- | --- |
| Image | CloneCD `.ccd` + `.img` + `.sub`, one MODE2/2352 track |
| Sectors | 243 098 × 2352 bytes |
| User data | 2048 bytes at offset 24 of each sector (Mode 2 Form 1) |
| Filesystem | plain ISO9660, PVD at sector 16 |

`emu/kf2.cue` describes the image as `MODE2/2352`; PCSX-Redux would not boot
from the `.ccd` directly but reads the `.cue` fine.

Reader: `tools/psxiso.py`.

### Files that matter

| Path | Size | Contents |
| --- | --- | --- |
| `SLUS_002.55` | 4 KB | boot loader; holds the strings `cdrom:OPEN.EXE;1`, `cdrom:GAME.EXE;1`, `cdrom:END.EXE;1` |
| `OPEN.EXE` | 192 KB | opening sequence, loads at `0x80011000` |
| `GAME.EXE` | 560 KB | the game, loads at `0x80011000`, entry `0x800144f8`, text `0x8b800` |
| `CD/COM/*.T` | 9 archives | see below |
| `END.EXE` | 156 KB | the ending, loads at `0x80011000` |
| `CD/COM/*.T` | 9 archives | see below |
| `OP/OP.D` | 168 KB | the title screen: five TIMs and a VAB — BOOT.md section 3 |
| `OP/L0.S`, `L1.S` | 2.9 MB | the ASCII and FromSoftware logos, as MDEC video |
| `OP/M0..M3.S` | 118 MB | the attract movies, the opening story, and the title music |
| `OP/M4..M6.S` | 91 MB | `END.EXE`'s three |
| `STR/S03..S15.S` | 190 MB | thirteen in-game cutscenes |
| `DRM/D00..D17.S` | 18 × 1.5 MB | eighteen more MDEC streams, 320×240, nine sectors a frame |

`extract/` holds only `/CD` and `/DRM`; `/OP` and `/STR` were never unpacked,
so anything that reads them goes to the disc image through `tools/psxiso.py`.
All 28 `.S` files are Sony STR — `tools/str.py` lists and decodes them, and
BOOT.md section 4 has the two version differences that matter.

---

## 2. `.T` archive container

```
u16          entry count N
u16[N+1]     start offset of each entry, in 2048-byte sectors
             (entry i spans sectors off[i] .. off[i+1]; equal values = empty slot)
```

Verified: for all nine archives `off[N] * 2048` equals the file size exactly.

| Archive | Entries | Holds |
| --- | --- | --- |
| `ITEM.T` | 970 | 613 TIMs + 150 TMD models: icons, descriptions, biographies, signs |
| `TALK.T` | 848 | dialogue, as pre-rendered TIM images |
| `STALK.T` | 883 | the same script in a smaller face |
| `MO.T` | 428 | object models — **indexed by object type id** |
| `MOF.T` | 992 | second model set |
| `FDAT.T` | 132 | level data, three entries per level |
| `RTIM.T` | 43 | **a level's textures**, 28 entries of VRAM upload blocks — `tools/rtim.py` |
| `RTMD.T` | 32 | **the tile models, one TMD of 240 objects per level** — `cell[+5]` picks the object |
| `VAB.T` | 594 | `pBAV` sound banks (111), `pQES` sequences (23) |

Reader: `tools/tarc.py`.

### `ITEM.T` index map

Ranges found by decoding the text. The index doubles as the global object-type
id (see §5).

| Range | Contents |
| --- | --- |
| 0–169 | mostly small data, few images |
| 150–196 | shop boards, inn signs, NPC nameplates, road signs (proportional font) |
| 230–269 | "examine" labels for world objects (tombs, statues, bodies) |
| 270–313 | character biographies |
| 320–386 | bestiary entries |
| 390–755 | item icons, item stat lines, item art |
| 788–806 | item lore text |
| 810–851 | 42 area names (`Quist` … `Seath's Space`) |

---

## 3. Text is stored as pictures — except the item names

Every string the player reads is a rendered image and this document is mostly
about decoding them. **The item names are not.** They are 150 rows of 24 bytes
at `0x8007f620` in `GAME.EXE`, in the plainest encoding there is:

```
0x00..0x19   a to z
0x7f         a space
0x32         an apostrophe      "seath's sword", "ichrius' key"
0x33         a hyphen           "ryu-ga"
0xff         the end
```

All 150 decode without one unknown code. `tools/itemtext.py names` prints
them, and nineteen are a single `a` — unused ids.

This was found from `0x8001af88`, the routine that builds the inventory page:
it walks the item array and indexes this table by the id. The OCR that has been
reading item names off pictures since this project started gave item 0 as
*"Excel Iecor"*. It is **`excellector`**. Item 104, the herb a player picked up
in the recorded session, is **`earth herb`**; 107, the one that stops a death,
is **`dragon crystal`**; 109 is **`moon stone`** and 141 is
**`silviera's key`** — which is what the player said they had picked up.

The *descriptions* are still pictures, in `ITEM.T[390 + n]`, and everything
below still applies to them.

## 3.1 The picture faces



No game string is ASCII. Dialogue, item text and signs are all pre-rendered
TIM images, which is why `strings` over the disc finds nothing but the Sony
library. Three typefaces are in use.

### Dialogue face — fixed grid (`tools/ocr.py`)

* character advance exactly **7 px**; the first column of each cell is the gap
* line pitch **16 px** in `TALK.T`, **14 px** in `STALK.T`
* the vertical origin varies per image, so cells are anchored on the **cap
  line** — the row, modulo the pitch, carrying the most ink
* images are dithered 4bpp, so no two instances of a letter share a bitmap:
  cells are classified against labelled templates by **Jaccard distance**,
  not hashed
* `I` and `l` are pixel-identical; they are separated afterwards against
  `/usr/share/dict/american-english`

81 glyph templates, seeded from one screen read by eye and grown from whatever
the current font could not explain. Result: 419 of 16 180 words fall outside
the dictionary, and all of them are proper nouns.

### Display face — proportional (`tools/propfont.py`, `tools/propocr.py`)

Used for item names, signposts, shop boards and gravestones, in a 9 px cut and
a 13–15 px cut. Glyphs are cut apart at blank columns; kerned pairs such as
`of` share one box, so seeding aligns a known string across the boxes with a
DP that lets one box swallow up to three characters.

---

## 4. `FDAT.T` — level data

Three consecutive entries per level, levels 0–27 at entries 0–83. Entries
84–95 are four empty triples; 96–131 hold something else.

### Entry `3n + 0` — the grid

```
u32          0x0000FA00  (= 64000, the size of the grid block)
u8[64000]    80 × 80 cells of 10 bytes, row-major: index = (z * 80 + x) * 10
u32          total size of the tile-shape block
u16[254]     offset of each tile shape, from the start of this table
...          the shapes themselves, variable length, 14 to 44 bytes
```

**These are tile shapes, not event scripts.** They had been recorded as scripts
with undecoded opcodes; they are neither. Cell byte +8 is the index into the
offset table: across all 28 levels every distinct value of that byte falls
inside the set of populated entries, 188 of them on level 0 alone, with not one
miss. Cell byte +5 misses heavily against the same set, so that one really is a
texture id and +8 is not.

The reader settles what the shapes are. At `0x800326d8` the game takes the
index byte, doubles it, reads the offset, adds it to the table base and then
walks the record two bytes at a time, feeding each halfword straight into
fixed-point arithmetic (`mult` then `sra` by 12, so 0x1000 is 1.0). Geometry,
consumed by a routine at `0x8003260c` full of the same fixed-point work.

Cell layout:

| Offset | Meaning | How established |
| --- | --- | --- |
| +0..+4 | a second layer with the same five fields, `ff 00 00 ff 00` on **every** cell of **every** level — its own shape id at +3 is always `255`, so the layer is simply absent | checked across all 28 levels |
| +5 | wall/surface texture id, `255` in solid rock | correlates with +8 |
| +6 | **floor height** | see the height relation below |
| +7 | orientation of the step face, 0–3 | `level_load` masks every cell's +7 and +2 to two bits (§16) |
| +8 | **tile shape id**, indexes the 254-entry table; `255` means no tile | matches the populated entries on all 28 levels with zero misses |
| +9 | flags; bit 6 (`0x40`) marks a cell carrying a vertical face | appears exactly along height changes |

**World Y = −128 × height byte.** Verified against live objects: height 100 →
`-12800`, 90 → `-11520`, 117 → `-14976`, exact on 83 % of objects.

**World X/Z = 2048 × cell.** The grid is indexed `[z][x]`; orientation was
confirmed by scoring every level and every flip against the height relation —
level 0 in plain `(x, z)` scored 82.9 %, every alternative ≤ 38.6 %.

Community maps are drawn **north up**, which is this grid with Z flipped; the
renderers do that flip for display only.

### The shapes are programs, and they carry the walls

A shape is not geometry but a **third bytecode**. `tile_shape_reader` fetches a
halfword, subtracts `0x10`, bounds it at `0x31` and dispatches through a
49-entry table at `0x80011b0c` — the same design as the entity scripts and the
level-state stream.

```
header   u16 u16   two values
         u16       0x1000, the fixed-point 1.0 this game uses throughout
         u16       how many instructions follow
```

Shapes **overlap**: one often runs past where the next begins, so the count is
what ends it and reading them by the gap between offsets fails on all 2351.

Every drawing instruction carries a **face direction** — the handler adds one of
its operands to the cell's own orientation byte and masks to two bits. For
`0x20` that is `(operand[3] + cell[+7]) & 3`; the others do the same at their
own offsets. Direction maps to a neighbour as `(1, 0, 2, 3)` against `+x, +z,
-x, -z`.

### The routine is collision, and the map is hand-drawn

Two things came out of chasing the discrepancy, and both matter more than the
answer that was wrong.

**`0x8003260c` does not draw anything.** Its face handlers compare each operand
against the player's position masked to `0x7ff` — the fraction of a cell — and
on a hit they write a struct at `0x801e6470` and set a bit in a running mask.
That is **collision**: what the player may walk through. Renamed
`tile_collision`. So the faces it reads are collision surfaces, which overlap
what a map draws without being the same thing.

**`ITEM.T` 721 is an image an artist drew.** It is a TIM in an archive, not
something generated from the level. It was good enough to settle orientation —
the Z-flip scores 72 % against 23 % for every alternative, and no stylisation
would produce that — but it cannot be ground truth for individual edges, and
comparing a mechanical extraction to it pixel for pixel was the wrong test.

The 12 % agreement therefore does not show the decode is wrong. It shows the
oracle was.

### Which instructions are walls, settled

**Settled, and reproduced exactly.** `0x20`, `0x21`, `0x22`, `0x24` and `0x23`
are walls; `0x10`, `0x30`, `0x32`, `0x33`, `0x34` are floors; `0x11` is a
ceiling. Not inferred from how the maps look — transcribed from the handlers and
then checked against the game's own answers: of the 4264 logged calls carrying
the fifth argument, `tools/collision.py` reproduces the mask on **all of them**.

**The whole table, read off the switch rather than off what the logs happened
to contain.** `tile_collision` dispatches at `0x800327e8` through
`tile_op_table` at `0x80011b0c`, indexed at **`opcode - 0x10`** and guarded by
`sltiu $v0, $v1, 0x31` — so the table covers opcodes `0x10` to `0x40`, and
anything outside that range falls straight through. Of the 49 arms, 31 point at
the shared do-nothing tail; the other 18 are:

| op | arm | what it is |
| --- | --- | --- |
| `0x10` | `0x800327f0` | floor |
| `0x11` | `0x80032840` | ceiling |
| `0x17` | `0x80033aa8` | publishes a surface into `0x801e6484` |
| `0x18` | `0x80033a10` | publishes a surface into `0x801e647c`, and takes part in the mask |
| `0x19` | `0x80033a80` | publishes a surface into `0x801e6480` |
| `0x20` `0x21` `0x22` | `0x800328c0` `0x800329b8` `0x80032a90` | walls: one plane, either, both |
| `0x23` | `0x80032b90` | diagonal wall |
| `0x24` | `0x80032c3c` | slab |
| `0x25` | `0x80032d3c` | **a wall with an L-shaped footprint** |
| `0x30` | `0x80032f78` | ramp, and a push when it is steep |
| `0x31` | `0x800338c4` | **a gap in a wall**: runs only when the mask already has bit 0 |
| `0x32` | `0x80033460` | diagonal ramp |
| `0x33` `0x34` | `0x800331b0` `0x80033308` | corners, inner and outer |
| `0x35` | `0x80033604` | a ramp with a top: overhead, it is the ceiling |
| `0x40` | `0x800339a8` | switches to the cell's other layer and **restarts the shape** |

Counted across every shape program in the game, the opcodes in use are exactly
these eighteen minus `0x40`: `0x10` 1866, `0x11` 1325, `0x17` 13, `0x18` 42,
`0x19` 143, `0x20` 2127, `0x21` 89, `0x22` 419, `0x23` 83, `0x24` 88,
**`0x25` 207 on all 28 levels**, `0x30` 616, `0x31` 11, `0x32` 34, `0x33` 39,
`0x34` 26, `0x35` 4. So **no shape in the game uses an opcode with no handler** —
the 31 empty arms are unused values, not a gap.

### The ceiling, the push, and the two ramps' other handlers

`tile_collision` leaves three more answers besides the mask and the nearest
surface, and `player_horizontal` reads all three:

```
collision_ceiling  0x801e6478   the base - 40000 on entry (0xffff63c0 at
                                0x80032628); overwritten, not kept lowest, by
                                  0x11      its top when the head is below it,
                                            or -100000 when you stand on it
                                  0x20-0x25 a wall whose bottom is not below
                                            the head: that bottom, a beam
                                            overhead (0x80032954, 0x80032e3c)
                                  0x31      its own, op3
                                  0x35      its top, when the head is below it
                                  0x18      itself, under arg5's bit 30
tile_push          0x801e6498   zeroed on entry; a ramp -- 0x30 or 0x35 --
tile_push_angle    0x801e649c   whose run op5 is under 0x40 writes
                                (op4 << 7) / op5 and face << 10 (0x80033710),
                                once the point is within its span; the slopes
                                across a corner do the same with their pitch
                                and run: 0x32 face * 0x400 - 0x200, off its
                                two flats only (0x80033564), 0x33 and 0x34
                                face * 0x400 + 0x200 (0x8003329c, 0x800333f4)
```

**`0x35`** (4 uses, none on level 0) is `0x30` with a top: the same span and
height, but when the head is not above `op0 + base` it only sets the ceiling
there. **`0x31`** (11 uses, always a shape's last opcode) is a doorway cut
through a wall: armed only if a wall before it has set bit 0, and within
`op0 + r <= u <= op1 - r` across its face it *sets* the surface to `op2` and
the ceiling to `op3`, adds bit 3 if the head is above that ceiling, and clears
bits 0, 2 and 9 if the floor is not above the feet -- the wall's refusal
withdrawn. When bit 0 is clear it returns without stepping over its five
operands, so the loop reads them as opcodes; being last, nothing follows.

`player_horizontal` climbs a step only if the ceiling is more than a body
(`0x6a4`) above the new surface, and every step it takes -- clear, or a step
up -- first adds a push of `0x40` or more along `-angle - 0x400`, once, and
asks again. Both of `player_step_distances`' calls to it are unconditional
(`0x8002fda0`, `0x8002fdb4`; `player_walk` falls through into it), so a step
of nothing still takes the push: **standing on a steep stair slides you down
it, two pushes a frame**. The steps themselves (`0x8002fc94`, `player_walk`'s
tail, which has no frame of its own) are each speed squared over the root of
the two squares' sum, the root taken as a halfword, the speed's sign kept,
each step a halfword; `player_speed_mag` (`0x801b264a`), the root of the two
steps' squares, is written before either call. `tools/routines.py
step_cases` runs it on a frame laid as `player_walk`'s: 600 of 600 against
`player.gd step_distances`, the two calls and the magnitude; the root left a
word fails 55. And the diagonal slide's rotation is byte +2 of
whatever cell and layer `0x801e6468` holds -- the *last* `tile_collision`
call's, which after the shorter tries is the last of those, not the target.

Checked against the recorded walking: at cells (31,18) and (32,18) of level 0
the game stepped 21 where the model stepped 141, with a ramp of run 16 and rise
15 at the target -- a push of 120. With the push, the ceiling, the two calls
and the last cell, rung 2 goes from 118 207 to **118 288 of 118 500**, and the
frames refused by a wall from 101 to 12.

### The L-shaped wall, which was the hole

`0x25` is the one that mattered. 207 uses across every level and
`tools/collision.py` ignored it entirely, which is a good candidate for "some
low walls can be walked through". In the face's own frame — `u` along it, `v`
across, the same rotation the other lateral handlers use — the region is

```
u >= op0 - a3   and   v <= op3 + a3   and   not (u > op1 + a3 and v < op2 - a3)
```

a quadrant with a bite out of its far corner, and the code says it in exactly
that shape: a pair of tests that reject only together (`0x80032da0`,
`0x80032db8`) and then two that reject on their own. The height span is `op4`
and `op5` and it joins the same shared tail every other wall uses, the one
`tile_block` labels at `0x80032e14`.

Transcribed into `tools/collision.py` and `godot/collision.gd`: level 0 goes
from **1304 wall planes to 1345** — the 41 the queue had counted — and of 775
probe points inside the 31 cells whose shapes use it, **622 change their mask**.
`tools/collision.py` still reproduces 8075 of 8078 logged calls, unchanged,
because no logged call ever stood in one of those cells.

### Three planes that are not walls at all

`0x17`, `0x18` and `0x19` each write one height into its own slot —
`0x801e6484`, `0x801e647c`, `0x801e6480` — and nothing else in `GAME.EXE`
writes those. The only reader is **`plane_depth_check` (`0x80028d54`)**, which
every frame takes `surface + 0x640` less the player's eye (Y plus the bob at
`0x801b2650` plus the landing crouch at `0x801b2654`) into `0x801b2638`,
`0x801b263c` and `0x801b2640`, and when the eye has gone past one it calls
`0x80030a6c` — which sets `player_state` to `0x11` and plays sound `0x6e`.
It reads those six words, writes those three and calls nothing else. **Renamed**:
this was `sync_player_pos`, "the three copies of the position move in step",
which it does not do; kf3-enhanced's `kf_DeathPlaneCheck` sent us back to the
code (EXTERNAL.md).

So these are planes that do something to you when you are under them, and that
is why no recording in this repository has ever hit one: nobody drowned while a
breakpoint was armed.

The bounds, read off the code: the water's depth (`0x18`) below `-0x3e8` --
the eye more than 1000 under it -- and either other depth at or below 0 throw
the player; each is formed and stored before its test, the water's first,
then `0x19`'s, then `0x17`'s. The planes are the *last* `tile_collision`'s:
it seeds all three to 100000 at its entry, so a cell with none of them clears
them. `player_vertical` calls the check at its very end, after the bob, on
every path; `player_move` only where the player moved (`0x8002f59c`); and
`place_player_on_terrain` right after it puts the height (`0x8002b7ac`),
before it puts the state back to 0 -- so a throw there does not stick.
`player_move` has a fall of its own as well (`0x8002f3a4`): the push taken
whole while it falls at `0x12c` or more onto a floor more than `0x5000`
below calls `player_throw` and sets `0x801b25ed` to 1, which
`player_restore` clears. And `player_vertical` asks the same first in each
of its moving states, 0x10, 0x20 and 0x40 (`player_vertical_pre`,
`0x8002ecbc`): falling at `0x190` or more with the surface `collide_surface`
found where the player stands, at its start (`0x8002ed98`), more than
`0x5000` below -- 100000, no surface at all, among it -- is the same throw
and the same byte: a fall too deep to live, whatever the HP. The port has
that since 2026-12-24 (`player.gd _vertical_pre`, held to the game's own,
`tools/against.py`, 420 of 420), and the rest since 2026-12-10
(`godot/player.gd _plane_depth`, `_planes_now`, `_push`; the collision's
planes cleared at the query's entry where they were cleared only past a cell
it could read): `plane_depth_check` is held to the game's own over every
snapshot (`tools/against.py`, 420 of 420), the fall only transcribed. On
level 0, 156 cells carry the water (the sea from (0, 11)); level 1, 212 the
`0x19`; level 2, 1743 the water.

**Where those two flag bits come from.** `actor_move_vertical` builds its
fifth argument as

```
arg5 = actor[+0x1e] | ((actor[+0x28] & 0xc000) << 16)
```

-- the body height in the low bits and the creature's own two bits in the top,
landing exactly on `0x80000000` and `0x40000000`, which is what `0x18` tests.
`player_vertical` passes a plain `0x6a4` with nothing on top. So the planes act
on the *player* only through `plane_depth_check` and the eye height, and on a
*creature* through the mask, according to two bits in its record -- which is
how one thing can walk on a surface another drowns in.

`0x18` also takes part in the mask, and it is the only handler in the routine
that reads the **top nibble of the fifth argument**. `0x800326b0` splits `arg5`
into `arg5 & 0xf0000000` (kept in `$fp`) and `arg5 & 0x0fffffff` (the body
height everything else uses). With bit 31 set, `0x18` *sets* the nearest
surface rather than reducing it, and locks `0x10` out for the rest of the shape
(`[sp+0x10]`, which `0x10` tests at `0x800327f4`). With bit 30 set it can raise
the ceiling bit instead. Nothing else in the routine looks at those bits.

### `0x40` restarts the shape on the other layer

`0x800339a8` toggles `0x801e646e` between 0 and 5, re-reads the cell at the new
offset, sets the base from that layer's `+1`, and jumps back to the top of the
instruction loop — once only, guarded by `[sp+0x18]`. It is how a shape could
say "and now the other layer too". **No shape in the game uses it.**

### Off the map there is one cell

`select_cell_layer` (`0x800324f0`) answers a place whose x or z is outside
`0..0x27fff` with a cell of GAME.EXE's own at `0x8008190c`: its lower layer,
shape `0x3f`, unturned, the base 0 (`0x800325dc`). So past the edge stands the
level's own shape of that number, a floor or a slope on most. Levels 11, 15,
18 to 22 and 24 to 27 have none; the table's offset is 0 there, and the game
reads the table of offsets itself as the shape -- its scale 512 and its count
the second and third halfwords -- passing over every word that is no opcode.
`tools/tiles.py shape(.., sid=0x3f)`; 2000 of 2000 and 3200 of 3200 cases.

**But this is collision, not rendering, and the distinction is total.** The
working copy of the shapes at `0x801e4464` has exactly three references in
`GAME.EXE` — the routine that copies it in, and the two inside
`tile_shape_reader`. **Nothing draws from these records.** They are what the
player bumps into; what the player sees is built somewhere else. A second
dispatch table sits immediately after the collision one, at `0x80011be0`,
pointing into a separate handler cluster at `0x80035954`, and that is the
obvious place to look next. Until it is read, a port built on this decode can
be walked through but not drawn: no surface here carries a texture, and the
`cell[+5]` texture id is one byte for the whole cell.

**The mask names the kind of surface**, because each handler ors in its own
bits: `1|4` a wall, `4` a floor, `2|4` a diagonal wall, `8` a ceiling. So the
return value is not "you are stuck" but "you are against this sort of thing",
which is what a port needs in order to slide, step or duck.

The fifth argument matters and cannot be faked: `s3 = y - (arg5 & 0x0fffffff)`
is the head where `y` is the feet, and `arg5` ranges 0..1997 across callers —
it is the body height being asked about. `emu/bp13.lua` logs it.

**A wall is a plane inside the cell, not an edge of it.** That is why every
attempt to predict walls as cell boundaries failed, and why the last one only
looked close.

```
face = (op[3] + cell[+7]) & 3        a3 = (radius * hw0) >> 12,  t6 = 0x800 - a3
lateral, per face:  0: tx <= op0 + a3        2: tx >= t6 - op0
                    1: tz >= t6 - op0        3: tz <= op0 + a3
lo = op1 + base, hi = op2 + base
block when  lateral  and  y - 128 < lo  and  y > hi        mask |= 5
```

`0x21` takes that condition **or** the next face's and `0x22` takes **and**, so
one is an L of two walls and the other a cut corner. `op[0]` offsets the plane
into the cell — often `1024`, dead centre — and `op[1]`, `op[2]` are a height
band, which is how the game lets you walk under an arch.

`0x30` is a **sloping floor**, its four faces meeting at `0x80033030`:

```
h = op0 + base - ((q / op5) + 1) * op4     q = tz, tx, 0x800-tz, 0x800-tx
                                             for faces 0..3
the lateral extent is tested on the other axis
if h < nearest:  nearest = h;  if h < y:  mask |= 4
```

`op[0]` is `128 * op[4]` in every instance seen, so a ramp descends by whole
height units across its cell — the same unit as `cell[+6]`. `0x10` is the flat
case of the same thing.

`0x24` is a wall of **limited length**: from its own face it occupies `op0..op1`
rather than the whole cell width, which is what a pillar or a free-standing
segment needs, and it shares `0x20`'s height test and tail.

`0x33` is a **diagonal**, its height driven by the nearer of the two axes —
`q = min(tx, tz)` and its three rotations. The diagonal is in *plan*: the lines
of equal height run cornerwise. The steepness is separate, and is usually tiny.
Level 0 cell (46,22) is `0x33 [128, 0, 1, 16]`, which falls **one height unit
across the whole 2048-wide cell** — about three degrees. These are step-smoothing
tiles, there to take the lip off a one-unit change, and they are meant to be
imperceptible: played over, that cell reads as flat ground, which is what
confirmed the reading rather than contradicting it.

**Two readings confirmed from play rather than from code.** The height band on a
wall is what makes a low wall climbable: blocking needs `y > hi`, so rising above
its top releases it, and a `0x24` wall on level 0 behaves exactly that way in
the game — steppable once the player rises. Its uneven top is neighbouring cells
carrying their own `hi`. Both were read out of the MIPS first and only then seen.

### What the caller does with the answer

**Withdrawn: `actor_move_horizontal` is not the player's movement.** It was
described here as "the movement", and it is not — it is the *monsters'*. It
works on `current_actor`, the pointer at `0x8018fab4` that `actor_select`
(`0x8004da2c`) fills from the 0x88-byte table at `0x80185da8`, and the player is
not in that table: no entry of it carries the player's position in any snapshot
we have. Its entry point is `0x8004dbc8`; `0x8004dca0` is an inner label, which
is why nothing in the executable ever calls it. The mistake cost a session
looking for "who writes `+0x30`" in the wrong module, and the answer to that
question is below.

What it does do is worth keeping, because the monsters use it:

```
s4 = max(s4, struct[+4])      over several probes -- the LOWEST surface
...
if actor_y < s4 - 0x44c:  the step is refused
else:                     commit X to +0x2c and Z to +0x34
```

Inside one cell `cur` keeps the **minimum**, the highest surface; across the
probes the caller keeps the **maximum**, the lowest. And it is not used as
"where to stand" at all — it is a **drop limit**: a step is refused when it
would leave the feet more than `0x44c` (1100) above the ground beneath them.
That is what stops a monster walking off a ledge.

The fifth argument is formed here too: `body height | (actor[+0x28] & 0xc000) << 16`,
which is why `tile_collision` masks it with `0x0fffffff` and pulls the top
nibble out separately.

An actor's vertical is `actor_move_vertical` (`0x8004e330`), a state machine on
`actor[+0xd]`, and it is where every write to an actor's `+0x30` in ordinary
motion happens:

| state | what it is | what it does |
| --- | --- | --- |
| `0` | grounded | compares the surface with the feet: sunk → `0x20`, in the air → `0x10`, level → nothing |
| `0x10` | falling | `y += v`, `v += def[+5]`; on a floor, snap to the surface and go to `0` |
| `0x20` | stepping up | `v = -0x64` on entry, `y += v`, `v += 5`; snap to the surface on reaching it |
| `0x30` | thrown | `y = actor[+0x3c] - t*(+0x6a) + t²*(+0x6c)/2`, a ballistic arc with `t` in `+0x52` |

**The rest of it, read whole on 2026-12-11 and held to the game's own**
(`tools/ai.py --vertical`, 1680 of 1680 runs over every level's kinds, the
two queries answered from a script):

* every frame first `collide_surface` at the creature, and the layer it
  picked into `+3` (2 the upper, else 1); with entity flag **`0x400`** --
  48 of the 265 kinds on the disc -- the surface is then the layer's
  **base**, `collision_scratch` as `select_cell_layer` leaves it (`-(the
  layer's height byte) << 7`), so such a creature stands on its cell's
  ground whatever shape is over it;
* `0x10` asks `collide_query` at the next height with `collision_layers`
  (`0x93`, or 3 for a kind with flag 4): clear, it falls on; **on the player
  alone (`0x80`) at a velocity of `0x29` or more the player takes a blow** --
  `player_take_hit(0, def[+6], 0, 0, 0, 0, 0, 0, 0, 0x1000, 0xa, the
  creature's place)`; a floor (4) stands it on the query's surface and
  grounds it -- with `0x400` on the base, unless its feet are still above the
  base, when it falls on; anything else grounds it, or with `0x400` lets it
  fall on;
* `0x30` takes the arc's height, and clear goes there with `t + 1` and the
  query's layer into `+3` (`0x8004e680` -- the only `+3` besides the head's,
  which the port and `tools/ai.py` had put on the plain fall instead); struck
  -- on the player the same blow -- it falls (`0x10`) from rest. Only
  `sub_8004e27c`, called from arm 9 of `actor_tick`, starts an arc, and no
  record on the disc runs arm 9, so this one is never seen.

Until this the port's fall asked the tiles alone: a creature fell through
the player and the other creatures, and the `0x400` kinds stood on the
nearest surface rather than their cell's ground.

`def` is the actor's entity definition, `entity_table + 120 * actor[+2]`, so
**fall acceleration is per monster kind** where the player's is a constant.

### The player's own movement

**Withdrawn, by the recording that was meant to confirm it.** What follows below
about `player_move` was described here as the player's movement. `emu/bp14.lua`
logged the routine for a whole session: **69 calls, every one of them in player
state 0x10 or 0x11**, which is the knockback after dying, while the control
point watched the position change through eight hundred frames without it. The
transcription is right about the routine and wrong about its job. It was reached
by asking which routine writes `0x801b25f4`, finding one that plainly does, and
never asking the game whether it was the one that mattered.

Walking is two other routines, both called from the controller (`0x80030fcc`)
on its ordinary path: `0x8002e3f8` through `0x8002f9bc` for the ground plane,
and **`player_vertical` (`0x8002ed60`)** for the height.

`player_vertical` is a state machine on the byte at `0x801b25e8` with a velocity
at `0x801b2656`, and its grounded state is **not a physics model at all**. It is
a rate limiter towards the surface, which `collide_surface` (`0x80033b10`) has
just left in `0x801e6474`:

```
d = surface - y                    Y is down, so d < 0 means the ground is higher

rising      d < -0x400   state 0x20, velocity -0x96 or -0x12c
            d < -0x200   y -= 0x200
            d < -0x100   y -= 0x100
            d < -0x80    y -= 0x80
            otherwise    y = surface            placed, not eased

falling     probe collide(x, y+1, z) first; if blocked, stay
            d < 0x81     y = surface            placed, not eased
            d < 0x101    y += 0x80
            d < 0x201    y += 0x100
            d < 0x401    state 0x10, velocity 0x28
            otherwise    state 0x40, velocity 0x28
```

The four other states, each with its own acceleration:

| state | height | velocity | ends |
| --- | --- | --- | --- |
| `0x10` | `y += v` | `+0x50` | when `surface + 0x64 < y`, placed on the surface, state 0 |
| `0x20` | `y += v` | `+0x0a` from `-0x96` | on meeting the surface, state 0 |
| `0x40` | `y += v` while the **collision mask** is clear | `+0x28` from `0x28` | on a blocked probe: placed on the surface, or `surface - v/2` past `0x200`, state `0x50` |
| `0x50` | none | `-0x12c` | when the crouch at `0x801b2654` and the bob at `0x801b2628` are both spent |

Two of those are worth stating plainly. **`0x10` and `0x40` are both falls and
the shorter one accelerates twice as fast** — `0x50` against `0x28` — which no
amount of reading would have made believable on its own. And **`0x50` owns no
height**: after its bookkeeping at `0x8002f068` it falls straight through into
state 0's code, so the ground is followed normally while the camera recovers.

So while walking there is **no gravity and no jump**: you are carried up and
down at a fixed rate, and only a gap wider than `0x400` becomes a fall. Within
`0x80` the height is *set* to the surface, which is why the game reads as
standing exactly on the ground. The `y+1` probe before descending is what keeps
you on a bridge instead of dropping to the room below.

**Both of those probes are the player's whole `0x31`** -- the tiles, the
creatures (`0x10`) and the objects (`0x20`), not the tiles alone. So a fall
(`0x40`) stops on a creature or an object as on the floor, and the landing
tests the mask (`0x8002efc8`): with the floor's bit 4 it lands on the
surface as above; without it the fall met a creature or an object, and
`collide_target` (`0x80033d84`) gives its top -- the player goes to one above
it (`0x8002f034`, the target's y less its height less 1) if the player fits
there, else stays where the fall stopped; crouch 1, state `0x50` either way.
And the grounded `y+1` probe, finding the creature or object under the feet,
keeps the player standing on it though the surface is far below. The launch
up a step of more than `0x400` is `-0x96` from a step under `0xc9`
(`player_speed_mag`, `0x8002f1a4`), else `-0x12c`. In the port since
2026-12-24 (`player.gd _move`, `_query31`, `collide_target`), transcribed:
no recording lands on a creature or an object, and `tools/movement.py`
models the tiles alone.

**An object's two heights.** `collide_target` takes the object's height off
its type row (`+8`), unscaled, where `object_collide` tests the record's own
`+0xc` (`0x80045bb4`), which the loader scaled by `+0x38`: on 790 of the
2115 solid objects of the 28 levels -- every one on levels 0 to 11 with a
scale -- the two differ. So a fall onto a scaled object stops at its scaled
top, the player does not fit at the row's top one above, and stays where
the fall stopped; the grounded probe one below finds nothing there, and the
fall starts again: every frame, silent (the landing's sound wants a
velocity of `0x140`, the fall restarts at `0x28`), the player hovering a
step above the object. `tools/routines.py target_cases` runs the game's own
`collide_target` on every one of the 2115, the self-test holds the port's
to it (2115 of 2115), and the place and the radius it gives are the
export's (`movement.solids`) on every one -- the radius rule by byte `+3`
held by the game's own.

**Checked against the game.** `emu/bp15.lua` is a write watchpoint on the
player's own coordinates rather than a breakpoint on a routine, so it cannot be
wrong about where to look: whatever moves the player names itself. Every
instruction it caught storing the height is in `player_vertical`, and
`python3 tools/movement.py bp15` reports

```
48 of 48 of the game's own height stores chosen exactly (100 %)
15 of 15 consecutive falling frames advance by exactly the velocity,
   and the velocity by its state's own constant
```

— that is, given the position, state and velocity the game had, the model
reaches the same store instruction, and the arithmetic between frames is exact.
The same watchpoint confirmed `0x8002e3f8` as the horizontal: 26 of the 41
writes to the player's X came from `0x8002e580` inside it. Six more came from
`0x800482e4`, in the actor cluster, nudging X by about 37 a frame — something
pushes the player, and that is not read yet.

What the recording cannot give is a **frame rate**: it carries no clock. It does
give the horizontal step, 201 units a frame at speed, ramping up from a
standstill through 15, 25, 35, 45, 54 — so `0x8002e3f8` accelerates, and that
ramp is not transcribed either.

### An object of type N uses model N + 128

Not `MO.T[type]`, which is what this project assumed for months and what nothing
had ever checked. The offset was **measured**: a player stood in the game beside
the port, read the type off a label over each object and the number off the model
gallery, and named four pairs.

| what | type | model | difference |
| --- | --- | --- | --- |
| helmet | 34 | 162 | 128 |
| healing grass | 104 | 232 | 128 |
| save point | 227 | 355 | 128 |
| bull's head | 253 | 381 | 128 |

The sizes agree independently. Under the rule the healing grass is
384 x 211 x 416 — a tuft; under the old assumption it was 4176 x 4096 x 3808,
two cells in every direction, which is exactly what the player had been
reporting as "a big white thing where the grass should be". The bull's head
comes out 1552 x 594 x 2003: wide, flat, lying down.

Past `MO.T`'s 428 entries the numbering **continues into `MOF.T`**. That part is
read from the shapes and not confirmed: type 301 is the *Broken Cart* and lands
on `MOF.T[1]`, which is 1711 x 1092 x 2886 — long, low, about a cell wide. It
wants one look before it is believed. 89 of level 0's 347 objects are past the
end, and the graves at types 324 to 326 are most of them.

`tools/gallery.py` is what made this findable: every model on a grid with its
number, every placed object in the world with its slot and its type, and a
player to say which is which. No static check could have done it — the wrong
model parsed, placed, scaled and lit exactly as cleanly as the right one.

### From type 300 up, the level is part of the model number

`model_of_type` (`0x80040568`) is eleven lines and it says the whole rule:

```
type <  300    model = type + 0x100
type >= 300    model = type + 0x100 + 32 * level
```

where the level is the byte at `current_level_block` (`0x8018fad8`), or
`pending_level` during the handover when `0x8018fad4` and `0x8018faeb` are both
1. The `+0x100` is the 128 a player measured off the model gallery, seen from
the other side of the resource table's own offset.

So past `MO.T`'s 428 entries, **`MOF.T` is banked, 32 models to a level**, and
the arithmetic puts level *n* in bank *n + 4*. Checked against the placement
records: over **all 1424 placed objects of type 300 and above, across 25
levels, the bank comes out as `level + 4` every time**. `MOF.T` has 992
entries, which is 31 banks; the first four belong to no level.

`tools/tmd.py` ignored the level, which is right on level 0 and picks a model
32 banks wrong on level 1 — and level 0 is the only one the port has ever
built, which is why it survived. With the level in, 1423 of the 1424 land on an
entry that holds a model, against 1410 before.

### An MO.T entry is not a bare TMD

```
+0   total size
+4   a count, 1 to 3
+8   the offset of the TMD          <- this one
+0xc ?
+0x10  0x14, the first of a table of offsets
```

Looking for the TMD id in the first 256 bytes instead finds it only for the
models that keep it near the front. The statue (`MO.T` 287) keeps its at 3448
and the chest (106) at 13964, so 53 of level 0's 347 objects were reported as
having no model at all and simply did not appear. Reading word 2 gives **347 of
347**.

Caught the same way as everything else here that no check would have found: a
player looked at the port beside the emulator and said a statue was missing and
a chest was distorted. The distortion was the wrapper being read as geometry.

### The models are culled, by the order of their points

The PlayStation has no backface culling in hardware; the game does it with the
GTE. Each of its walkers puts the first three points of a face through NCLIP,
once they are on the screen, and drops the face when the answer is not positive
(`blez`: `model_prims` 0x80035e2c, `model_prims_semi` 0x80037d9c,
`model_prims_lit` 0x800389dc, `sub_80039428` 0x800395ac, the tiles'
`draw_tmd_object` 0x8003ae0c; the two near walkers ask again of the pieces they
cut). Positive is clockwise as the screen shows it, its y pointing down. So a
face has one side, and the order of its points says which: written into glTF,
whose front goes round the other way, 0 1 2 becomes 0 2 1 and a quad's other
half 1 2 3.

**Withdrawn: "object models are not culled, because the console does not
cull".** It came from two tries that failed: the disc's order as it is, which
shows every model's inside, and the order turned to agree with the face's
normal -- the normal points to the other side on 1563 of MO.T's 119 742 lit
faces, and on two of the 66 186 tiles' (level 17). Checked through the picture
(tools/worldframe.py `_extent`): the sum of the faces' cross products and the
volume they close, of every model drawn, posed as it is, 22 775 of 22 775 frames
over 28 levels; and beside the snapshots' own screenshots (tools/shots.py) not a
hole anywhere. What it changes in the picture is where both sides used to be
drawn: leaves and cloth of two sheets back to back, and what is
semi-transparent, blended twice.

Worth keeping separately: the catalogue had its own copy of this loop and the
copies drifted, which is how the difference between the two windows appeared in
the first place. They call one `level3d.emit_object` now. Two copies of a rule
are two rules.

### The primitive layouts, read off the renderer's own handlers

`tmd_prim_walk` (`0x80035954`) dispatches on the mode byte through the table at
`0x80011be0`, index `mode - 0x20`, and each handler **multiplies the packet's
reference halfwords by eight** — turning the disc's plain indices into the byte
offsets the drawing code wants. Which halfwords it touches is therefore an exact
statement of the layout, with no guessing:

| mode | words | colour / uv | references |
| --- | --- | --- | --- |
| `0x20` tri flat | 3 | hw 0-1 colour | 2,3,4,5 = n0 v0 v1 v2 |
| `0x24` tri flat textured | 5 | hw 0-5 uv | 6,7,8,9 = n0 v0 v1 v2 |
| `0x28` quad flat | 4 | hw 0-1 colour | 2..6 = n0 v0 v1 v2 v3 |
| `0x2c` quad flat textured | 7 | hw 0-7 uv | 8..12 = n0 v0 v1 v2 v3 |
| `0x30` tri gouraud | 4 | hw 0-1 colour | 2..7 = n0 v0 n1 v1 n2 v2 |
| `0x34` tri gouraud textured | 6 | hw 0-5 uv | 6..11 = n0 v0 n1 v1 n2 v2 |
| `0x38` quad gouraud | 6 | hw 0-1 colour | 2..9 = n v, four times |
| `0x3c` quad gouraud textured | 8 | hw 0-7 uv | 8..15 = n v, four times |

Three rules fall straight out, and two of them had been wrong here:

* a **textured** primitive carries no colour word at all when it is lit;
* an **untextured** one carries exactly **one**, gouraud or not — not one per
  vertex, which is what this assumed and what left type 309's 704 primitives
  with nothing usable;
* **gouraud interleaves** the normal with its own vertex, flat does not.

Bit 1 of the mode is ignored: the walk masks with `0xfd`, so `0x26` is `0x24`.

The same walk is also where **the references become offsets**. On the disc they
are plain indices; the game multiplies by eight at load. Reading them back out
of RAM would find offsets, which is worth knowing before anyone compares the two.

### Gouraud primitives interleave their references

A TMD primitive that is **lit and gouraud** stores one normal beside its own
vertex — `n0 v0 n1 v1 n2 v2` — not all the normals and then all the vertices.
Reading them in blocks takes `n0, v0, n1` as the normals and `v1, n2, v2` as the
vertices, which is geometry from three different corners of the model. And a
**textured** primitive carries colour words only when it is *unlit*; reading one
for every gouraud primitive shifts every reference after it by a word.

**The walkers light each corner by its own normal.** `model_prims`
(`0x80035ca4`) gives a gouraud triangle NCDT over its three normals, and a
quad's fourth corner an NCDS after; a flat face has one NCDS. More than half of
the faces of the creatures, objects and props are gouraud (modes `0x34` and
`0x3c`); the tiles are all flat. `tools/lighting.py --faces` holds
`level3d.py emit_object` to it. The near walker (`model_prims_flag40`) lights
the same and hands each face to a recursive cutter of the library's, one for
each kind of face (`0x80074d88`, `0x80075188`, `0x800756a8`, `0x80075b48`): in
four, and deeper, `((0x400 - z) >> 9) + 1` levels, when the mean SZ >> 2 is under
`0x400`. That is the console's cure for a texture that is not true to the
perspective, and nothing for the port to copy.

Both together hit mode `0x34`, which is 58 000 of the game's object primitives.
The result was models that parsed, placed and lit without complaint and came out
as tangles. Fixing the two took level 0's objects from **44 of 82 types above
95 % usable primitives to 81 of 82**, and the port from 65 942 object triangles
to 82 502.

The level tiles were never affected: `RTMD.T` uses `0x2c`, `0x24`, `0x26` and
`0x2e`, all flat, and still reports zero references out of range.

The one type still at nothing is 309, which is 704 primitives of mode `0x30` —
untextured gouraud, and with `ilen` 4 where the format wants 6. It draws nothing
either way, since untextured primitives are skipped.

### Where the object textures are: `FDAT.T` entry 96

**Bits 7-8 of the TPAGE are the depth**: 0, four bits a texel, a page 64
halfwords wide under 16 colours; 1, eight, 128 wide under the 256 along the
CLUT's line. Eight are level 25's and 27's tiles, sky and creatures and level
22's face in the wall; nothing the levels draw is of fifteen (`tools/rtim.py
page`).

The placed objects name texture pages `0x0b` to `0x0f` — VRAM from x=704 across
— on 57 119 of their primitives, and `RTIM.T[lv]` leaves that region entirely
empty. Every one of those primitives therefore drew white, which is what a
player saw as "big white things where the grass should be".

**Withdrawn: "it is not a verbatim copy of any of the nine archives, so the
load packs or rearranges."** It is verbatim, in `FDAT.T` entry 96, and the
search missed it because it looked for whole rows of a page while the entry
stores a page as 64x64-pixel squares. Short samples found it: 39 of 159
sixteen-byte pieces of those pages turned up in the one entry.

**KFModTool calls it entry 84.** Its archive reader (`tfile.cpp`) folds an
entry whose offset equals the next one's into that next one, and on our disc
entries 84 to 95 are empty -- twelve equal offsets -- so its 84 is these
356 352 bytes, and every number it gives `FDAT.T` from 84 on is ours less
twelve or more (116, 117, 123 and 124 are empty too). The game asks for 96
(`vram_stream(4, 96)`, below).

Entry 96 is not a chain of blocks like its neighbours. It is **a `LoadImage`
stream in exactly `RTIM.T`'s format** — a rect written twice, then its
halfwords — 556 blocks: CLUTs of 16x1 and 64x64-pixel pieces of the object
pages. The code that sends it:

```
init_level_state   vram_stream(4, 96)                0x80017794
vram_stream        queue_vram_stream(archive, entry, fdat_load_buffer,
                                     vram_stream_ready)   0x80018c60
queue_vram_stream  res_queue(0x40, ...)              0x80019e48
res_upload_vram    for a request of type 0x40 whose +0x10 the callback has
                   set: compare the two rects, LoadImage, at most 0x8000
                   bytes a frame, until a zero size or x = 0xffff
```

**And the 0x8000 is a chunk, not a throttle.** The request reads the entry
sixteen sectors at a time into one buffer (`sub_80018c94` asks for 0x10 while
more remain), and each frame `res_upload_vram` walks that buffer from its
start: a header costs 0x10 and needs 0x10 left, a block that fits goes whole,
and a block that does not goes as many **whole rows** as the budget holds
(`0x80018d84`: budget / w, halved) -- the bytes left over are never sent. The
next frame's buffer is the next sixteen sectors, and the block's remaining rows
are read from its start, so they come from the chunk boundary rather than from
where the last row ended. Wherever a block's rows do not end on the boundary,
the rest of that block lands shifted by the bytes skipped. The game's own
interface shows it plainest: the block for (896, 256) straddles offset
0x50000 of entry 96 with 45 rows and 112 bytes before it, and from row 45 on
every snapshot holds that page 56 halfwords along from the disc. Walked this
way (`rtim.uploads`), entry 96 and `RTIM.T` 0 and 4 never meet a header that is
not doubled and each ends on its 0xffff; entry 96 cuts nine blocks and level
0's `RTIM.T` seven, and every one of those had been laid down unshifted.

and `level_load` calls `vram_stream(3, level)` — archive 3 is `RTIM.T` — so a
level's VRAM is entry 96 from game start with the level's own blocks on top.
`tools/rtim.py`'s `level_vram` builds exactly that, and against the 12
snapshots with a level loaded it matches **2 994 944 of 2 998 544** halfwords
the two streams write -- 2 865 923 before the chunking was read, and on
level 0 every halfword but the 256 of the scrolling water -- and **779 760 of
782 320** on the object pages. What is left is animation: entry 96 writes seven frames of a water
texture into the same 8x32 rect at (1016, 96), and a snapshot holds whichever
frame was showing -- which is not a frame at all: see below.

So nothing on the object pages is borrowed from a snapshot any more, and every
level has its objects' textures. It also settles something that looked like a
separate problem: level 0's geometry draws **its water** from page `0x0f` — a
flat sheet of 296 triangles at Y = -12160 — with a CLUT that only entry 96
writes, so while the geometry was drawn from `RTIM.T` alone the sea was
transparent. And twelve textures on page `0x0b` that the snapshot fill had got
wrong -- it copied a page only when `RTIM.T` left it entirely empty, and the
CLUT page was not -- went from 56 000 to 65 000 pixels off the game to 3 022.

**The water scrolls; it does not cycle frames.** `game_main` calls
`texture_scroll_add` (`0x800350fc`) once, with the rect at `0x8009c214` --
(1016, 96), 32 by 32 pixels -- a delay of 0 and a step of 1. That copies the
square to a stash 32 halfwords to its left, and `texture_scroll_step`
(`0x800351fc`), in every frame's `render_frame`, adds one to an offset, wraps it
at 32, and rebuilds the square from the stash with two `MoveImage`s so that row
`r` is stash row `(r - offset) mod 32`. Each of the eleven snapshots' VRAM is
the stash turned by the offset its own RAM holds, or by the next one (the VRAM
was fetched a frame after the RAM), and every stash equals what entry 96 leaves
in the square. With that copy applied, the object pages match on 779 760 of
782 320 halfwords, and all 2 560 left are the square at its snapshot's offset.

`godot/scroll.gd` does the same in a shader on every material of page `0x0f`:
inside the square, `v` moves by the game's frame count at 15 a second; outside
it nothing changes. The seven blocks entry 96 writes to the square are still
unexplained -- only the last survives, and it is the one the scroll moves.

### The opening scene is a movie, and this is what starts it

**Withdrawn, and it was mine.** I said the scene was played by the engine
because the sword, the painting and the three men are ordinary level 0 objects
and actors. They are — and the scene is still a movie. `/STR/S03.S`, frame 60,
decoded with `tools/str.py`, shows that room and carries the subtitle a player
quoted from it. The same words are `TALK` entry 676 because the three men
repeat them when you walk up and talk to them afterwards.

That one fact explains every empty log at once: during a movie nothing
interactive runs, so `give_item`, `object_interact` and `script_interpreter`
were never going to fire, and the sword was already in the inventory from
`reset_story_flags`.

The player is **`0x80060d20`**. `build_str_name` (`0x80060fec`) is not a
routine of its own but a label *inside* it, which is why nothing appeared to
call it. It reads the scene number through the pointer at `0x801f825c` and
splits it into two decimal digits with the usual multiply-by-`0xcccccccd`,
filling in the `SXX` of the `\STR\SXX.S;1` template at `0x80013680`.

It has exactly two callers:

| caller | when |
| --- | --- |
| `cutscene_step` (`0x80061a90`) | the story flags decide — which is how the rest of the game's thirteen cutscenes are reached |
| `0x80061bc4`, a bare wrapper, from `game_main` at `0x80014e74` | guarded by `bne $s1, 1` — and `$s1` is the new-game flag, set when `read_overlay_arg2` returns −1 |

So the opening plays on a new game and not on a loaded save, from `game_main`'s
own init block, a few instructions after `place_player_on_terrain`.

### The cutscene list is pairs of scene and gate flag

`0x801e825c` holds a **cursor**, and `build_str_name` takes the scene number
from the byte it points at. In a level 0 snapshot the cursor is `0x801e7f78`
and the bytes there are `3, 9, 31, 3, 0xff`. `cutscene_step` reads the *second*
byte of each entry, so the list is **pairs**, terminated by `0xff`:

```
b = cursor[1];
if (b == 0xff)          no gate
else if (b & 0x80)      skip the scene when story_flags[b & 0x7f] is set
else                    the same test the other way round
```

which reads the snapshot's list as **scene 3 gated by flag 9**, then scene 31
gated by flag 3. And that closes a loop: `emu/bp18.lua` caught `game_main`
writing **`story_flags[9]`** at `0x80014ea4`, thirty instructions after the
call that starts the opening. So

> **`story_flags[9]` means "the opening cutscene has been shown".**

### Where that list lives: FDAT entry 97

It is not per level and not assembled at run time. `init_level_state` reads
**`FDAT.T` entry 97** through `read_entry_b(4, 0x61)` and unpacks it as a chain
of length-prefixed blocks into fixed addresses; the **seventh block, 832
bytes**, goes to `0x801e7edc`. Its first sixteen bytes are identical to that
address in a RAM snapshot, which is what identifies it.

832 bytes is **16 records of 52**, and the record number *is* the scene number
for 3 to 15 — exactly the thirteen files under `/STR`. Records 0 to 2 do not
name themselves and there is no `S00`–`S02` on the disc.

| record | gate |
| --- | --- |
| `S03` | `story_flags[9]` — the opening, started by `game_main` on a new game |
| `S04` | `story_flags[67]` |
| `S05` | `story_flags[87]` |
| `S06` | `story_flags[93]` |
| `S07`, `S08`, `S11` | none: they play whenever reached |
| `S09` | `story_flags[84]` |
| `S10` | `story_flags[88]` |
| `S12` | `story_flags[123]` |
| `S13` | `story_flags[124]` |
| `S14` | `story_flags[126]` |
| `S15` | `story_flags[125]` |

**`cutscene_step` is the whole cutscene machine, and the gate is one phase of
it.** It was called `flag_gate` here for that one branch, because 53 of its
161 instructions -- everything past its indirect call -- were outside the walk
until `tools/rdis.py` learned to keep going after one. What it does, once a
frame from `game_main` and `player_controller`: take the scene number at
`cutscene_number` (`0x801e8260`, `0xff` for none), multiply it by 52 into
`seq_data`, leave the record pointer at `cutscene_record` (`0x801e825c`), and
dispatch `cutscene_phase` (`0x801e824c`) through a **17-arm table at
`0x800136a0`**. Phases that were invisible until now include the one that
copies the screen with `MoveImage` between `draw_env` and `disp_env`, and the
one that calls the level's own **entry 7** when `cutscene_pending`
(`0x801e824e`) is 1.

A conversation can start a scene: `script_interpreter`'s service arm for a
header `+0x12` in the `0x40` range writes `1` to `cutscene_phase` and `n & 3`
to `cutscene_number`.

And `story_flags` **93 is not story**: `cutscene_step` moves it from 1 to 2
and back as phase state within a single fade. The array is at least `0x100`
bytes and only its lower part is what the conversations test.

**Withdrawn: 101 and 102 are story after all.** This said the same of them,
from `level_overlay_tick` reading them; what was not read then is who writes
them. Level 27's creature-death hook does (entry 19, "What a level does when
a creature dies"): 101 (`0x65`) is its creature 0 dead, 102 (`0x66`) thing
`0x10` in the pack at that moment. `level_overlay_tick` moves 101 from 1 to
2 once and never back, and by 102 plays `S07` and goes on or plays `S08` and
ends the game -- the two scenes in the table above with no mark.

**Withdrawn: the flag is not a key, it is an "already shown" mark.** This
document said bit `0x80` meant "skipped once that is set", and I told a player
that level 13's overlay *unlocks* `S04`. Both are backwards, and the answer is
in the delay slots. At `cutscene_step+0xc4` the branch taken when the flag is set
carries `v0 = 2` in its slot while the fall-through carries `v0 = 0x10`, and
the routine stores whichever it ends with into the state word at `0x801e824c`:
**2 goes on to the scene, `0x10` does not.** So

| gate byte | the scene plays |
| --- | --- |
| `0xff` | always |
| bit `0x80` clear — every gate in this table | **while the flag is clear**, and stops once it is set |
| bit `0x80` set | only once the flag is set |

The one case with independent evidence settles it: `game_main` sets flag 9
*immediately after* starting the opening, which reads as "do not play it again"
and cannot read as "now it may play".

So the table is a list of scenes and the marks that retire them:

| cutscene | mark | set by |
| --- | --- | --- |
| `S03` | 9 | `game_main` and `player_controller` |
| `S04` | 67 | level 13's entry 7, after the scene |
| `S05` | 87 | level 20's entry 7 |
| `S06` | 93 | level 24's entry 10, before the movie |
| `S09` | 84 | level 17's entry 7 |
| `S10` | 88 | level 20's entry 7 |
| `S12`–`S15` | 123–126 | `skill_unlock`, as the shrine's entry 7 gives the skill 20 |

`S07`, `S08` and `S11` carry no mark at all; every other scene is retired
by what follows it, so none plays twice.

**Withdrawn: "nothing found sets 123 to 126, so those scenes repeat".** This
said so here and in "The scenes" below, and PLAYTEST A27 asked a player to
watch them replay. They are `skill_unlock`'s (`0x80029f1c`) story flag
`0x7b + k`, which it sets with the first spell of skill k it unlocks -- a
store through `story_flags + 0x7b + k` with k in a register, which is why no
scan for a constant address found it. Scenes 12 to 15 are the four shrines
of skills 0, 1, 3 and 2: entry 10 sets 109 to 112 (`0x6d + k`, the skill's
gate) as the movie starts, and entry 7, after the walk back, adds 20 to the
skill and calls `skill_unlock(k)`; the skill's first threshold is 20, so the
first spell is unlocked and the mark set, every time (the section after
next, "The scenes").

**Withdrawn: "the other fifty bytes are not read".** They are the walk to
the scene and back, which player_controller's states 7 and 9 make of them
(the section after next); what was wrong was reading them as further
scene-and-flag pairs, which gave scene numbers like 158 and 252.

**A correction that follows from it:** these indices reach 126, and `cutscene_step`
masks the byte with `0x7f`. So `story_flags` runs past 64 — and it runs past
128 as well. **The array is 256 bytes.** `reset_story_flags` clears it with
`block_zero(story_flags, 0, 0x40)`, and `block_zero` stores **words**: its
other call clears `0x1400` for the `0x5000` bytes of `level_state`, so `0x40`
words is 256 bytes. `save_serialise` and `save_restore` copy exactly that
span, `0x801ba988` to `0x801baa88`, which is where `level_state` begins.

That was not a cosmetic limit. With it raised, the level overlays turn out to
write **60** flags rather than 36: twenty-four writes were being discarded for
falling outside a boundary that was never established. Flags 67, 84, 87, 88 and
93 — five of the cutscene gates — are among them.

### The room itself, found by its painting

A player who had seen the game said the room where the sword is handed over has
a painting of two knights on the wall, and that it looked like model **428** in
the port's gallery. That is enough to locate the whole scene from the disc,
with no emulator:

* 428 in the gallery's continuous numbering is `MOF.T[0]`, which
  `model_of_type` reaches from **object type 300**. Level 0 places exactly one
  of those, slot 191, at **cell (62,3)**, at `h = -2000` — two metres up a
  wall, which is where a painting hangs. The model is a framed flat panel; the
  two knights are in its texture.
* Beside it at cell (62,3) stands type 299, the readable marker, so the
  painting is something the game lets you read.
* One cell away, at **(62,4)**, is object slot 62, **type 0**, model
  `MO.T[128]` — a sword, hanging at `h = -924`. That is the sword the port
  draws floating in mid-air, and it is a real placed object, not an effect.
* Three actors stand in the same corner: meshes **32, 33 and 34**, kinds 9, 10
  and 11 — one man in three poses. Two of them share cell (62,4), which is why
  the port draws him twice, once at the table and once with the watering can.
  All three have `+9 = 0` in the snapshot, so the game was drawing none of them
  at that moment.

**The scene uses none of the game's ordinary machinery.** `emu/bp17.lua` sat on
`give_item`, `take_item`, `object_interact` and `script_interpreter` while a
player started a new game and played the handover through. **Not one of the
four fired.** So the sword does not change hands the way every other item in
the game does, and the conversation is not the entity-script interpreter
either. That is a real result and it rules out four routines at once; what does
do it is still unknown.

`text_pager` shows three hits in the same log and they should not be believed:
`$ra` points four bytes inside `text_pager` itself and `$a1` is a scratchpad
address, so the routine was reached without a call and the registers are
somebody else's. Nothing about them says a page of dialogue was drawn.

**Withdrawn: "the three men are turned on by two different routines."** The
alive byte at `+9` of each actor was watched across the same session, and this
table was read as two routines switching them on:

| actor | mesh | written from |
| --- | --- | --- |
| 0 | 32 — the one at the table | a call at `0x8004b698+0x14` |
| 1 | 33 | a call at `0x8004c1f0+0xa4` |
| 2 | 34 — the one with the watering can | the same `0x8004c1f0+0xa4` |

Both entries are return addresses left over from the last call made, not the
routine that stored, and the watchpoint reported the value from before the
store. Read properly (section 17), all three went through one routine,
`actor_activate` at `0x8004c1f0`. The man at the table was **woken**:
`actor_spawn` calls `actor_wake` at `0x8004b698`, whose first call returns to
`+0x14`. The other two were **held**, in state 2, because in that session their
category was 8, and distance never wakes category 8.

**The sword never changes hands. You already have it.** `emu/bp18.lua` put a
write watchpoint on the whole inventory and a player played the scene through
again. Nothing wrote the inventory during it. What the watchpoint did catch is
`reset_story_flags` (`0x8005ea64`), which clears 75 words over both inventory
arrays and then writes four bytes into `inventory_a`:

| item | count | what it is |
| --- | --- | --- |
| 0 | 1 | the sword — *the greatest achievement of Leon Shore, the first stage* |
| 42 | 1 | body armour, standard issue for the soldiers of the Verdite army |
| 104 | 2 | the healing herb |
| 105 | 1 | the antidote herb |

Read off the code at `reset_story_flags+0x88` to `+0xa0`, and caught by the
watchpoint in the same order. The whole routine writes exactly 21 100 bytes
and reads none: the 256 of `story_flags`, `level_state`'s 0x5000 with the
heap's one free block (`sub_8001937c`) and the 32 offsets `0xffff` after it,
and the pack's 300 -- `KFLevelState.reset_story_flags` the same, held to the
game's own over every snapshot on 2026-12-11 (`tools/against.py`). `reset_story_flags` runs from `game_main` at the
start of a **new game**, so all four are in the inventory before the first
frame is drawn. The scene in the house is staging: the man appears to hand over
a sword the game gave you at the title screen. That is why bp17 found no
`give_item` and bp18 found no write — there is nothing to catch.

It also settles an old note: FORMATS said "id 104 went 2 → 3 on pickup", and 2
is where a new game starts it.

**The subtitles are `TALK.T`, and one routine reads that archive.** A player
quoted the line about the seal Alexander gave his life for; it is `TALK` entry
**676**, matched exactly in the decoded text. Searching all three decoded
archives, `STALK` holds none of that scene's text and `TALK` holds it — which
is why `text_pager` (`0x8001d944`), a walker of *STALK* indices, never fired
either. Of the six archive-entry readers, exactly **one call site anywhere in
`GAME.EXE` passes archive 7, `TALK.T`: `0x8005c5fc`, inside
`script_interpreter`** — and `script_interpreter` did not run during the scene.
So the opening's text reaches the screen by a path that is not the one every
other conversation uses, and that is the next thing to find.

**The overlay write was not the scene.** `0x801e9084`, the address the log
named, is `story_flags[3] = 0`, the else-branch of

```
if (has_item(2) && has_item(130) && has_item(131) && has_item(132))
     story_flags[3] = 1; else story_flags[3] = 0;
```

Item 2 is the sword's final stage, so flag 3 is an endgame condition the
overlay re-evaluates every time it runs. It says nothing about the opening.

### Withdrawn: the 108-byte records are the lighting table, not keyframes

This section said creatures are animated by blending two 108-byte keyframes out
of a table at `0x801aeefc`, 64 of them, each 54 signed halfwords read as
eighteen joints of three angles, filled from `FDAT` entry 97 block 5. Every
measurement in it was right and the reading on top of them was wrong.

**`0x801aeefc` is the lighting table**, and `draw_tile` settles it in six
instructions. It forms `tile_look + 108 * (cell[+9] & 0x3f) + 20 * rot` and
then does this:

```
lw   $t5, 0x0($t4)      ctc2 $t5, L11L12
lw   $t6, 0x4($t4)      ctc2 $t6, L13L21
lw   $t5, 0x8($t4)      ctc2 $t5, L22L23
lw   $t6, 0xc($t4)      ctc2 $t6, L31L32
lw   $t7, 0x10($t4)     ctc2 $t7, L33
```

— the record goes straight into **the GTE's light direction matrix**, and its
`+0x50` into the light colour matrix, and its `+0x64` into RBK, GBK and BBK.
`draw_held_item` does the same with the cell the player is standing in, at
the layer the player stands on (`player_layer`: `+4` for 0, `+9` for 5).
`data/symbols.json` has said so under the name `tile_look` the whole time: four
20-byte light matrices chosen by orientation, a colour matrix at `+0x50`,
the background colour at `+0x64`. That is 108 bytes and it accounts for all of
them.

Why the animation reading looked good is worth keeping. A light matrix is nine
signed halfwords of fixed point, so **±4096 is exactly what it looks like**,
and four of them plus a colour matrix is 54 halfwords — the same count an
eighteen-joint skeleton would give. Two entries being identical and a third
differing is what a lighting table does too: most cells are lit the same way.
Nothing in the shape of the data could have told the two apart. Only what the
code *does* with it could, and that was one instruction away.

The filler is `light_table_reset` (`0x800341e8`), which `game_main` calls **at
the top of every frame**, not once. It copies 64 entries, 48 bytes at the
source and 108 at the destination; block 5 of `FDAT[97]` is 2304 bytes, which
is the first 48 of those entries, and the last 16 come from `GAME.EXE`'s own
data past the block.

**Withdrawn: "a lighting table that `light_table_step` interpolates".** The
step interpolates nothing. The reset copies a source's first 20 bytes -- the
light direction matrix -- to the record's `+0x00` and its other 28 to `+0x50`,
and `light_table_step` fills the 60 bytes between with that matrix turned by
one, two and three quarter turns about Y (`light_matrix_turn`, `0x80016290`):
the four orientations `draw_tile` picks by `cell[+7] & 3`. `tools/lighting.py`
builds the whole table that way, and it is **6912 of 6912 bytes** of what
every snapshot holds, on level 0 and level 4 alike -- so the port no longer
reads it out of `out/tile_look.bin`.

**And the port makes it every frame, as the game does** (`godot/lighttable.gd`):
the reset first thing in `player.gd _tick`, the step after the scene's step,
over `coll.look` in the game's layout, out of `light_table_source`
(`lightsrc.bin`, `lighting.source`). The three routines are held to the
game's own (`tools/against.py`): `light_matrix_turn` 300 of 300 over random
matrices, every count, a few it has no arm for (it writes nothing for them)
and a `dst` laid over its `src` -- it reads and writes halfword by halfword,
so a turn over itself is the game's only if the port's goes in the same
order; `light_table_reset` 126 of 126 over the snapshots' sources strewn;
`light_table_step` 30 of 30, its word set, set to anything, or clear. Made
so, the table is `coll00.json`'s byte for byte, and a second frame leaves it
as it was. What changes it is the levels' own look routines (levels 4, 6 and
26 blend two records into a source: level 4's into entry 47,
`0x8008255c`). The three are the same 57 instructions at their own
addresses (`0x801e83a4`, `0x801e83a8`, `0x801e8390`): record `a` towards
record `b` by t / 0x1000 into the source record -- the colour matrix
(`+0x14`) and the light matrix (`+0`) by `sub_800171b0`, the colour's three
bytes (`+0x28`) and the two distances (`+0x2c`, `+0x2e`) by `fixed_madd` --
which light_table_reset then takes into `tile_look`. Level 4's entry 5 calls
it at the whole or at 0 by flag `0x19`, its entry 2 sixteen times through
the charm's scene; level 6's three times at `0x100` by a count of its flags;
level 26's at `0x140` times one. **In the port** `KFLightTable.look` runs
them (`levelin.gd`'s calls through `loot.gd _act`, the charm's scene through
its frames, light_table_reset and _step with them while the world is held),
on the records `tools/levelin.py` writes to `looks.json`; the self-test holds
it to level 4's own routine run by `tools/mipsrun.py` over its records and
strewn ones, any source record, the fraction past the whole too
(`lookcheck.json`, 120 of 120 of the record's 48 bytes).

**So where the creature animation lives is open again.** `0x8003e34c` really
does interpolate two records by a fraction — that part of the old reading is
unaffected — but what it interpolates is lighting, and creatures moving their
limbs has to be somewhere else.

### A creature carries one angle, and only one of a set is drawn

The actor branch of `render_walk` copies three halfwords into the scratchpad at
`0x1f800114`, `0x116` and `0x118` — the same slots the object branch fills, so
the same matrix builder turns both:

```
lhu $v0, 0x3d($s0)   ->  sh $v0, 0x114($s5)      $s0 = actor + 3
lhu $v0, 0x3f($s0)   ->  sh $v0, 0x116($s5)      so the fields are
lhu $v0, 0x41($s0)   ->  sh $v0, 0x118($s5)      +0x40, +0x42, +0x44
```

and the spawner at `0x8004b868` fills them:

```
v1 = actor[+0x20]
actor[+0x44] = 0        Z
actor[+0x40] = 0        X
actor[+0x42] = v1       Y
```

So a creature has a **yaw and nothing else**, and it comes from `+0x20`. In a
level 0 snapshot 29 of the 58 actors carry one. The three men by the house
carry zero, because none of them was spawned in that session.

**`+9` is a small state machine, not a flag.** A player killed monsters and
waited for them to come back with `emu/bp19.lua` armed, and the watchpoint saw
the byte holding **0, 1 and 2** at different moments, while `0x8004b770` writes
**3** into it — `ori $v0, 3` with the store in the delay slot of its call — and
is reached from both `actor_tick` and `0x8004c1f0`. Four sites clear it to
zero: `0x8004b6b4`, `0x8004c42c`, `0x8004c488` and `0x8004c4f4`, the last three
all inside `0x8004c1f0`.

> **How to read that log.** Its `alive->N` is the value the byte held *before*
> the write, not after: a write watchpoint's callback runs before the store
> lands. The first reading of it here said those sites set 1 and 2, and they do
> not — all four write zero. The three values are real, but they are what was
> there, not what was put there.

**And the renderer draws one of a set, not all of them.** The first thing the
actor loop does with a record is

```
lbu $v0, 9($s0)          ; $s0 = actor + 3
bne $v0, $s4, <loop tail>  ; $s4 = 1
```

so an actor is drawn only while its byte `+9` is 1 — **4 of the 58** in that
snapshot. `tools/level3d.py` used to ignore it and draw all 58, which is why a
player saw the same man twice in the house, one crafting and one waiting, and a
third outside; the port now runs the rule (section 17). What sets `+9` is the
chain `actor_tick_driver` → `0x8004c1f0` → `0x8004b868`, and section 17 reads
`0x8004c1f0` whole. Two things the first pass here got wrong: `0x801b24f2` is
not "something about the player" out of its stat block but a one-pass flag that
a level load sets, and the die is not a respawn rule of its own. It is the
chance byte the disc gives each actor, rolled every time the actor could
appear, first visit included.

### The three men are entities 9, 10 and 11

The number 676 is **nowhere in `GAME.EXE`'s code** — nothing loads it as a
constant. It is in the data: three halfwords in level 0's entity block, at
script-block offsets 1226, 1314 and 1440, which fall in the scripts of
**entities 8, 9 and 10**. Each sits in an identical 24-byte context followed by
bytes in the `0xf0`–`0xff` range interleaved with small ascending numbers —
the shape of a script, with what look like page numbers relative to a base.

The entities themselves tie the scene together. Byte 0 of an entity record is
the **mesh id**, not a kind:

| entity | byte 0 | the actor by the house |
| --- | --- | --- |
| 9 | `0x20` = 32 | slot 0, mesh 32 — the man at the table |
| 10 | `0x21` = 33 | slot 1, mesh 33 |
| 11 | `0x22` = 34 | slot 2, mesh 34 — the man with the watering can |

and the live actor's kind at `+2` is 9, 10 and 11 — the entity index itself.
Three for three, from two directions: the record's byte 0 equals the actor's
`+1`, and the actor's `+2` equals the record's position.

The scene's dialogue is `TALK` 676 to 691 and beyond, a contiguous run; entry
679 is the line where the sword is handed over.

### How a script reaches its dialogue, read off the interpreter

`script_interpreter` (`0x8005c308`) opens by turning an actor into a script:

```
kind   = actor[+2]                      /* the entity index */
record = entity_table + 120 * kind      /* 0x8018c7e8 */
script = *(void **)(record + 0x38)      /* and it must begin with 0x70 */
base   = *(u16 *)(script + 0x0c)
...for every opcode below 0xf0:  load_entry(7, base + opcode)
```

Checked in a RAM snapshot, following the game's own pointers: entities **9, 10
and 11** — the three men by the house, meshes 32, 33 and 34 — each hold a
script block beginning `0x70` whose `+0x0c` is **676**. Entity 8's is 292. So
the opening conversation is `TALK.T[676 + opcode]`, said by the script bytes
themselves.

**Two corrections to `tools/escript.py`, which documents this mechanism.**

*The base is read from the wrong structure.* The tool takes it from offset
`0x0c` of the **entity record**, where every entity on level 0 reads 0. The
interpreter takes it from offset `0x0c` of the **script block** the record's
`+0x38` points at. That is why the tool reports base 0 everywhere and renders
dialogue as animation frames.

*The `0x2b` test does not gate the dialogue.* The tool's note says `TALK.T` is
loaded "only when the entity's kind byte is `0x2b`". Reading the branch at
`script_interpreter+0x2c4`: it compares byte 0 of the entity record against
`0x2b` and, when they match, **skips the call to `0x800608ec`** — and the
`load_entry(7, base + opcode)` at `+0x2f4` sits past the branch target, so it
runs either way.

**Withdrawn twice over.** From the corrected base I said "the 12 179
instructions the tool counts as `say` are dialogue", then withdrew that to
"only 42 of 265 entities carry a base, and those 42 hold 267 of the 12 179
opcodes". **There are no 12 179 opcodes.** Both numbers came from decoding the
wrong bytes: each entity record holds *sixteen* block pointers starting at
`+0x38`, the reader took the list from `+0x3c`, and blocks 1..15 — which are
not scripts — were being disassembled while block 0, the only conversation,
was skipped as "a header". See §9 and `tools/entities.py`.

What is actually there: **43 entities in the game talk**, between them saying
**733 lines**, and `emu/bp21.lua` recorded two of those conversations in play
to settle it.

`tools/story.py` is the result: the game's talkers and their lines, level by
level, into `out/story.txt`.

### A conversation, one USE at a time

USE on a creature in front is the first thing `object_interact` asks:
`actor_spot_taken` at the player's point `0x1f4` up, the creature's radius +
`0x578`, `0xc80` as the point's height -- inside `player_controller`, where
`actor_skip_mask` is 4, so a creature whose flags carry 4 is not found -- and
the creature within `0x12c` of the facing. Then one call of
`script_interpreter`, and the walk over the objects after it.

A call keeps its place in the conversation's block -- the pc at `+0x10`, the
retry flag at `+0x13` -- and in `script_speaker` (`0x801baa2e`):

```
a zero pc       the speaker is this actor
script_prescan  the pc a guard picks, or past the 0xfe
speaker not this actor, retry set: on to past the next 0xf0 and its operand
op by op:
  a line        TALK.T[+0xc + op] through load_entry; one more step if the
                press that closed it had USE in it and +0x12 is 0xff
  0xf0 n        retry set, pc -= n          0xf8 n   pc -= n
  0xf9 i v t    story_flags[i] == v: label t
  0xf2 x        past it                     0xf6     speaker this actor, retry clear
  0xf4 a        the level's entry 4 (a)     0xf5 n   n steps
  0xf7 i v      story_flags[i] = v          -- these three then the step test
  0xf3          a step spent, or the end    0xff     the end
the step test   pc + 1; a step left: spend it and go on, else the end
the end         +0x12's service by its high nibble (0 the shop, menu_shop;
                0x30 the sage, sage_choose, with four wise fruits; 0x40 the
                inn, menu_inn, and its night's scene; 0x10 and 0x20 a bare
                frame) -- read as "0 sub_80021114, 0x30 the shop, 0x40 a
                scene" until 2026-11-29 (.L21..L24, 0x8005c6a8..0x8005c764);
                the speaker this actor; the end animation
```

So where `+0x12` is `0xff` -- level 0's men by the house, and entity 8 --
every USE that closes a line brings the next, and the last line before an
`0xf0` comes back for as long as USE closes it; any other button ends the
call, and the next USE on the talker starts there again. Talking to somebody
else first moves it past the `0xf0`. Successive calls show bp21's four
recorded conversations line for line (`tools/talk.py`, 4 of 4), and a second
bp21 session -- entity 8 a line a call, then three in one, entity 6 and 7's
single lines, entity 8 again from past its `0xf0` after the others -- is held
op for op: **21 of 21 calls** fetch the game's pcs and opcodes and show its
lines from the state the calls before them left. Which button closed a line
bp21 does not log, so that is read off the call (one that went on after a line
was closed with USE). The port (`godot/talk.gd`, through `godot/document.gd`)
is held to the model, 96 of 96 calls. Level 0's entry 4 arms 0, 1 and 5 are in it: whether the player holds
Ichrius' eye, wings and crown (130, 131, 132) and the sword (2), and the
trade; arms 2 and 4 read the play clock and are not.

### The story flags are allocated per level

`tools/story.py flags` puts the two sources together — the 36 flags a level
overlay writes and the 2 an entity script tests — and the condition comes out
of **dominance** rather than of folding the code: this is straight-line MIPS
with forward branches, so a store is reached only if every branch jumping over
it fell through, and a store branches jump *to* is reached when they were
taken. That answers 20 of the 47 writes with a real condition and says
"nothing jumps over it" for the unconditional rest, instead of borrowing a
guard from whatever test happened to be nearby.

The numbers group by level, which is the flags' coarse meaning:

| flags | written by the overlay of level |
| --- | --- |
| 1–7 | 0 |
| 11 | 1 |
| 16–21 | 2 |
| 22–26 | 4 |
| 30–32 | 5 |
| 33–39 | 6 |
| 42 | 7 |
| 45–49 | 8 |
| 50–54 | 9 |
| 60 | 11 |

and the conditions name the quest each one stands for — `story_flags[7]` on
level 0 wants items 0, 100 and 133 together, `story_flags[3]` wants the sword's
final stage and the three seals, `story_flags[48]` on level 8 wants item 16.

### Objects the game places and does not draw

**Type 299 is a readable marker, not a model.** `MO.T[299]` is a box 2088 by
4096 by 4116 — two cells across and two tall — carrying fourteen primitives,
which is a hundred times coarser than the next coarsest model in the game, and
**all 76 of its instances across the 28 levels carry a text index**. Seventy-six
is also exactly how many readable things `tools/readables.py` finds. It is the
volume that says an inscription can be read here, and it stands on the same cell
as the thing actually there: at level 0 (47,12) that is type 253, at (49,19)
type 301, the *Broken Cart*.

Drawing it put a stone column over both. That is how it was caught: a player
looked at the port beside the emulator and said the bull's head and the cart had
turned into pillars, and a monument elsewhere with them. No automated check was
going to notice — the column is geometry from the game's own archive, correctly
parsed, correctly placed and correctly lit.

The reason is read now: type 299 is class `0x14`, and `load_object_placement`'s
arm for it zeroes the record's `+0`, which `render_walk` ANDs with the view
byte. So the port no longer keeps a list -- `tools/objload.py` says which
records are drawn, by the game's own rule, for every level.

### The turn, which was the last guess in the port's movement

`godot/player.gd` carried `TURN_RATE = 24` with "A GUESS" written beside it.
The real thing is in **`player_look` (`0x8002f5c0`)** and it is the same shape
as the walk:

```
cap  = player_turn_max            0x801b2668, a word
rate = player_turn_rate           0x801b264c, s16

held left      rate += cap >> 2, clamped to  +cap     0x8002f5e0
held right     rate -= cap >> 2, clamped to  -cap     0x8002f648
neither        rate moves cap >> 2 towards zero       0x8002f6b4, 0x8002f6ec

facing = (facing + rate) & 0xfff                      0x8002f738
```

So a turn keeps going for a few frames after the button is let go, exactly as
the ground speed does — and `player_walk` uses the same quarter of the cap, which
is now three places that rule turns up.

**The cap is not constant, and a player can feel it.** `player_controller`
writes `0x20` into it every frame (`0x8003118c`) and then **`0x28` instead when
neither `bind_forward` nor `bind_back` is held** (`0x800311a4` branches past the
write when either is down). Out of `0x1000` to the circle that is 2.81 degrees a
frame walking and 3.52 standing still: **you turn about a fifth faster when you
stop**.

There is a third case: while `turn_slow_timer` (`0x801b2566`) is running,
`0x80031254` halves the cap every frame and `0x8003125c` counts it down. It is
`player_take_hit`'s effect 5 that starts it -- see "The run" below.

The order the four run in is off `player_controller`'s own call list —
`player_turn` (the button edges), `player_look` (the turn and the pitch),
`player_walk` (the speeds), then `player_vertical` or `player_move`. So the
facing a step uses is *this* frame's turn, which is what the port now does.

### The run: USE held

Both caps -- the speed's `0x801b2664` and the turn's `0x801b2668` -- are only
where `player_controller` starts each frame (`0x80031180`, 200 and the turn
above). Before `player_turn` runs it grows both by a signed half,
**`0x801b24f6`**, which it ramps by one of three rules (`0x800311b4`):

```
turn_slow_timer (0x801b2566) running:
    under 0x40 left   mod += 0x64, to at most 0
    else              mod -= 0x64, to at least -0xce4
    turn cap >>= 1, the timer -= 1
0x801b24f5 == 0       mod += 0x320, to at most 0xaf0
else                  mod -= 0x320, to at least 0
speed cap += mod * speed cap >> 12                     0x80031318
turn cap  += mod * turn cap >> 13                      0x80031330
0x801b2568 running    both caps 0, the timer -= 1, the forward and strafe
                      speeds halved                    0x80031344
```

and `player_turn`, later the same frame, sets the flag: **USE held this frame
and the last** (`0x801b265c`, `0x801b265e`, `bind_use`) counts `0x801b24f5`
down to 0 (`0x8003005c`), anything else puts it back to 1 (`0x800302a8`). So
holding USE for two frames runs: from the third, the cap climbs 39 a frame to
**336** (`200 + 0xaf0 * 200 >> 12`) and the turn to `0x20 + 0x15`; let go and
it falls back as fast. With the groundal boots (`0x4c`) on the feet
(`0x801b25d8`) the held branch is skipped altogether, so they cannot run. The
same branch is
what drains both meters by 500 a frame and lowers `damage_scale` -- the
running costs stamina and defence (see "The player's blow").

`turn_slow_timer` is `player_take_hit`'s effect 5 and `0x801b2568` its effect
4 ("What a hit takes off"): the one slows the player to `200 - 0xce4 *
200 >> 12` = 39 and halves the turn, the other stops both. A new character
and a loaded save start the flag and the ramp at 0.

`tools/replay.py` replays the rule over bp16's logged caps, **150 129 of
150 129 frames**, 92 of them above 200; `godot/player.gd` copies it as
`frame_caps` and `run_flag`, and `godot/selftest.gd` runs those over the same
frames (`runcheck.json`), 150 129 of 150 129.

### The head bob

The tail of `player_vertical`, at `0x8002f298`, and worth writing down because it
was **reported from play before it was found in the code**: walking into a wall
still bobs the camera.

```
phase = (phase + magnitude of the step) & 0xfff        0x801b2652
v     = sin(phase) >> 5
bob   = |v| - (|v| >> 2)                               0x801b2650, peaks at 96
camera height = (player Y + 0x640) - bob - crouch      0x801b2640, at 0x80028e24
```

A *rectified* sine, so two lifts a stride — one a footfall. The phase accumulates
the magnitude of the step the routine asked for, not the distance actually
covered, so being pressed against a wall keeps the gait running while the
position does not move. `godot/player.gd` reproduces it, including that.

### player_move, which does run — when you are thrown

`player_move` (`0x8002f320`) is the mover for the knockback and death states. The
position is three s32 at `0x801b25f0` and the velocity three s16 at
`0x801b266c`; radius `0x320`, body height `0x6a4` and collision flags `0x31` are
literals in the routine. One frame:

```
n = p + v
if collide(n) is clear:                       commit
n.y = p.y                                     try again at the current height
if that is clear:  v.y = 1;                   slide by 0x20, then commit
if mask & ~0x205:                             refuse -- nothing moves
if surface + 0x100 < p.y:                     refuse -- the step is too high
n.y = surface                                 step up onto it
                                              slide by 0x38, then commit

commit:  p = n;  v.y += 0x20
```

Three readings, each of which the Godot build had wrong:

* **Gravity is `+0x20` a frame and is never cleared.** There is no grounded
  state and nothing zeroes the velocity on landing. Standing still, `v.y` cycles
  1, 0x21, 1, 0x21: the full step is refused by the floor, the horizontal-only
  step is clear, so `v.y` is reset to 1 and the position commits unchanged. The
  player therefore rests in a band a few tens of units above the surface rather
  than on it, and **nothing ever snaps the player onto a floor** — where a fall
  stops depends on the last step taken.
* **A step up is at most `0x100`**, two height units of 128, measured against
  the nearest surface the blocked query returned, and it is taken with no
  further check. That is the stair rule.
* **A wall is steppable.** `mask & ~0x205` is the hard block and `5` is exactly
  what a wall handler contributes, so a wall low enough passes the `0x100` test
  and is climbed. This is the same reading as "a low wall is climbable" above,
  now with the number that decides it.

`slide` shortens the horizontal velocity by a fixed amount rather than
projecting it along the wall, and stops the player outright when what is left is
shorter than that amount. It is the velocity that is shortened, so the effect
lands on the following frame.

The one thing not read off the code is the **tick rate**: the routine runs once
a frame and gravity is per frame, so the arc of a fall depends on how many
frames there are in a second. `tools/movement.py` assumes 30.

Against the 69 frames `emu/bp14.lua` recorded, `tools/movement.py` reproduces
**69 of 69 exactly**, position, velocity and return code — so the transcription
of *this* routine is checked, for the state it actually runs in. What the same
recording showed is that the state it runs in is not walking.

Two other routines write the player's Y and neither is movement:
`place_player_on_terrain` (`0x8002b760`) drops the player onto the terrain when
a level is entered, and `0x80031d9c` in the controller teleports on item 107.

`select_cell_layer` (`0x800324f0`) belongs here too, because the collision
wrapper calls it first: a cell is **two** five-byte layers, and which one a
query lands in is decided by the height of the *middle* of the body,
`y - (height >> 1)`, against the two layers' own heights. A bridge over a room
needs both. `tools/collision.py` ignored this and was right to — it is handed a
cell and a base by the log — but anything simulating a position has to do it.

**The mask is what the routine returns**, in `$v0` from `$t4`, and each handler
contributes its own kind: 5 for a wall, 4 for a floor. Reading it out of the
struct at `0x801e6470` instead does not work — ten call sites reach the wrapper,
`object_motion` among them, so every monster overwrites it. That is what
`emu/bp13.lua` exists to avoid: it takes the arguments at entry and the mask at
exit, before it is returned.

**Two constants confirmed from the code, having first been guessed:** the grid
is at `0x801d4464` and a cell at `+ cz*800 + cx*10` (`0x80033b8c`), and
`base = -128 * cell[+6]`, formed as a `negu` and a shift by 7 (`0x80033bec`).

The earlier answer, for the record, read `0x20`–`0x25`, `0x31`, `0x32` as walls
and scored 90.6 % precision against the game's own map. That number was wrong,
and the way it was wrong is worth more than the attempt.

`mapcheck.score` counts an edge as predicted correctly when ink appears anywhere
in the two-pixel band along it. On a map drawn as densely as this one, that is
nearly always true, so a predicate can be badly wrong and still score above
90 %. Recall of 25 % was the real signal and it was explained away as an artefact
of the oracle rather than treated as the warning it was.

Rasterising the prediction at the map's own scale gives **2631 pixels ours
alone, 2638 theirs alone, 361 agreeing** — twelve per cent, and laid over each
other the two are visibly different geometry. That is what a hand-drawn map
against a collision model looks like, so it settles nothing either way, and the
maps stop drawing walls until there is a test that can.

Along the way the face table itself turned out to be **mirrored in X**: faces 0
and 2 were the wrong way round, which alone cost the decode two thirds of its
agreement with the map, 17 % against 45 %. That was read out of handler `0x20`
before any of the live work, and is the reason the rest of it was worth doing.

**The game's own map is a weak oracle, and was never the right one.** `ITEM.T`
721 is the level 0 map the player carries, 160×160 for the 80×80 grid. It
settles orientation outright — the Z-flip matches 72 % of the drawn walls where
every alternative manages about 23 % — but it is a drawing, at two pixels a
cell, and walls sit *inside* cells at offsets it cannot represent. It cannot
adjudicate an individual edge. The game's own collision answers can, and do.

`mapcheck.agreement()` remains useful as a sanity check and `tools/mapcheck.py`
still scores cell fields: **no cell field predicts the walls** — the void
boundary catches 9 % of drawn edges, height changes 18 %, the `+9` bit 26 %, and
a change of tile shape id 63 % at 40 % precision. Walls are part of the **tile
shape**, not of the cell.

### How a cell is drawn — a separate path from how it blocks

The renderer walks cells at `0x8003be50`, and it is recognisable at sight: it
forms the cell's world position as `cx << 11` and `cz << 11`, subtracts the
camera, adds `0x400` to reach the cell centre, takes the floor height as
`-(cell[+6]) << 7` — the same `128` unit as everywhere else — and drops the
three into the scratchpad at `0x1f800100`. Cells with `cell[+5] >= 0xf0` are
skipped, which is the solid-rock test.

It then calls **`0x8003bb04`, the tile drawing routine, with the same layer
pointer collision uses**, `&cell[+5]`. What it does with it is the discovery:

```
lbu $s1, 2($s3)        cell[+7] & 3      the orientation
lbu $v0, 4($s3)        cell[+9] & 0x3f   a six-bit index, not flags
record = 0x801aeefc + index * 108
entry  = record + orientation * 20
lw $t5, (entry) ; lw $t6, 4(entry) ; ctc2 ...
```

**`cell[+9]` is not merely flags.** Its low six bits select one of 64 records of
108 bytes at `tile_look`, and reading what the record is *for* needed
`tools/fdis.py`, since capstone stops dead at coprocessor 2 and this routine is
mostly coprocessor 2. It is **lighting**, not geometry:

| Offset | Size | Goes to |
| --- | --- | --- |
| `+0x00`..`+0x4f` | 4 × 20 | `L11L12`..`L33`, the light *direction* matrix, one per orientation |
| `+0x50` | 20 | `LR1LR2`..`LB3`, the light *colour* matrix |
| `+0x64`..`+0x66` | 3 | `RBK`/`GBK`/`BBK`, the background colour, shifted left by 4 |
| `+0x68`, `+0x6a` | 2 × 2 | arguments to `0x80035358` |

So `cell[+9]` is the cell's **lighting class** and the orientation swings the
light directions round with it. Computed out over level 0 the way the GTE does
— `IR = clamp(LLM . normal)`, then `colour = (BK * 4096 + LCM . IR) >> 12` — the
result runs 0.47 to 1.34 with a median of 0.89 and **never reaches black**,
because the background term is added after the light. Anything black in a port
of this level is the port's own doing. The table is zero inside `GAME.EXE` and filled
at runtime, and `tools/lighting.py` builds it off the disc exactly. Level 0 uses four
of the 64: index 0 on 4755 cells, 4 on 97, 3 on 45, 2 on 24.

**`cell[+5]` is a TMD object index — the cell's own little model.** This is
where the visible form lives, and the old note calling it a texture id
understated it:

```
lbu   $a0, ($s3)              cell[+5]
v0 = a0 * 28                  objects are 28 bytes
v1 = [0x1f800010]             the model file's base
v0 = v1 + 12 + a0 * 28        past the 12-byte TMD header
lw    $v0, ($v0)              the object's first word is vert_top
v0 = v1 + 12 + vert_top       TMD offsets run from the end of the header
jal   0x8003ab04              draw it
```

Twelve-byte header, twenty-eight-byte objects, offsets from the end of the
header: that is the TMD layout exactly. Every cell of the world is a small TMD
object, picked by `cell[+5]`, turned by `cell[+7]`, lit by the class in
`cell[+9]`. Brick against rough clay is therefore a different *model*, not a
different texture id, and the textures ride along inside its primitives, which
carry their own page, CLUT and UVs the way TMD always does.

**And the file is `RTMD.T[level]`.** The base the renderer reads from
`0x1f800010` was `0x8014f164` in a running game, and the 182 272 bytes there are
**byte for byte identical** to `RTMD.T` entry 0. Every one of the archive's 28
entries is a TMD of exactly 240 objects — one set of tile models per level.

That makes the world's appearance static: no emulator is needed to extract it,
only a TMD reader, which is a published format.

**The TMD reader works** (`tools/tmd.py`). `RTMD.T[0]` holds 240 objects, 5100
vertices and 3485 primitives, and **not one vertex reference lands outside its
own object** — which is the check that caught the one thing the published format
does not prepare you for here: the references are **byte offsets, not indices**.
The first quad of object 174 reads 8, 0, 16, 24, and at eight bytes a vertex
that is 1, 0, 2, 3. Read as indices, ten thousand of them run off the end.

Every primitive is textured — 2055 quads and 1414 triangles of modes `0x24` and
`0x2c`, plus a handful of semi-transparent `0x26`/`0x2e` — and all of tile 174's
name the same page and CLUT, so a tile model carries one texture.

### `RTIM.T` — the textures those primitives sample

Not TIM files despite the name. 28 entries again, one per level, each a run of
VRAM upload blocks:

```
s16 x, y, w, h        where in the 1024x512 framebuffer it goes
s16 x, y, w, h        the same rect a second time -- a 16-byte header
u16[w * h]            the halfwords
```

The doubled rect is what makes a block findable, and blocks are padded to an
alignment worth no effort to pin down: scanning for the next doubled rect
recovers **98 blocks and 231 424 of level 0's 233 472 bytes**. `tools/rtim.py`
lays them into a framebuffer, and `page` expands one through its CLUT.

Level 0's page 7 under CLUT `0x7a00`, which is what every primitive of tile
model 174 asks for, is brickwork, cobble and rough clay — the surfaces the level
is actually built from.

**None of this reads the tile shapes.** Collision and appearance are two
independent descriptions of the same cell: `cell[+8]` indexes the one,
`cell[+5]` and `cell[+9]` the other.

### Entry `3n + 1` — the entities on the level, and their scripts

```
u32            size of everything below, slots and scripts together
<record>[40]   120 bytes each, a fixed array; unused slots are all 0xff
...            the script block, starting at 4 + 40*120 = 4804
```

**The `u32` is a size, not an offset.** Reading it as the script base put the
decode 8192 bytes past the scripts, and everything §9 first said about them was
wrong as a result. The real base is fixed: the entity array is 40 slots whether
the level fills them or not, and the scripts follow. At that base the disc
matches RAM **byte for byte over 3000 bytes**; at the old one, 7 %.

**There are far fewer entities than the notes used to claim.** "~121 populated"
came from dividing the whole 28 672-byte entry by the record size, which counts
the block area as records. Reading it properly gives 16 entities on level 0,
12 on level 4, 10 on level 7 — **265 entities and 1617 blocks in the game**.
Reader: `tools/entities.py`.

A record ends with **sixteen** `u32` offsets into the block area, at `+0x38`
through `+0x74`, and `entity_table_init` (`0x80053084`) is what settles the
count: it walks 40 records and, for each, 16 words from `+0x38`, turning
`0xffffffff` into a null pointer and everything else into `offset +
entity_scripts`. Unused slots are `0xffffffff` and sit at the tail. The
offsets are monotonic across the whole level, so the area is one sequential
stream that the records carve up.

**The list starts at `+0x38`, not `+0x3c`.** Reading it one slot late dropped
every entity's block 0 and renumbered the rest, and that is the single mistake
behind every wrong claim this document made about entity scripts.

Each block begins with a **kind byte** and carries `0xff` at `+4`. **Only kind
`0x70` is a conversation** — `script_interpreter` tests for exactly that — and
it is always block 0. Forty-three entities in the game have one. Nothing in
`GAME.EXE` reads blocks 1..15; they are relocated for the level's own overlay
and what they mean is not settled.

A conversation block is a 20-byte header and then code: the TALK.T base at
`+0x0c`, the program counter at `+0x10`, what happens when the talking stops at
`+0x12`, the retry flag at `+0x13`, and `pc` counting from `+0x14`.

Fields, from columns that vary sensibly across the 265 records
(*names unverified*, they are read off the shape of the values):

| Offset | Looks like |
| --- | --- |
| +0x00 | a kind byte; +0x01 is `0x04` on every record, which is what identifies a record |
| +0x12 | HP — 1000, 1400, 800 on the first level-0 entities |
| +0x18 | scale, `0x1000` = 1.0, as everywhere else in this game |
| +0x1e..+0x36 | a run of `u16` stats, in the same shape as the player's ratings |
| +0x3c.. | the script offsets |

The records are loaded to `entity_table`, `0x8018c7e8`, keeping the 120-byte
stride, and thirteen pieces of code reach them — including the same walk inside
`object_motion` that steps the object table. Past roughly byte 40 the live copy
has already diverged from the disc, which is what a record being mutated as the
entity acts looks like.

On load the offsets are **relocated into absolute pointers** in place, and the
list starts at **+0x38**, not +0x3c — reading it from +0x3c loses the first
script of every entity. The pointers gave the block's address for free: entity
0 of level 0 has offset 0 pointing at `0x8018daa8`, so the script block sits
`0x12c0` past `entity_table`, which is 40 record slots — the array is a fixed
40 entities and the scripts follow it.

The opcodes are decoded; see §9.

### Entry `3n + 2` — the level's own code

4096 bytes: a `u32`, then 32 pointers into `0x801e8xxx`, then **MIPS machine
code**. Every level ships its own routines. See §12 — this is the piece that
explains why so much was missing everywhere else.

Renderers: `tools/maps.py` (all levels), `tools/level_map.py` (one level in
detail).

---

### What a frame is

`game_main` (`0x80014bd4`) zeroes twelve tables, loads a level, and then runs
**sixteen calls in a loop** until the word at `$gp+0x1e4` goes non-zero. That
word is how the game ends: 2 writes `0` into the shell's `next_exe` and goes
back to `OPEN.EXE`, 3 and 4 both go to `END.EXE` with `overlay_arg` 2 and 3.

| | | |
| --- | --- | --- |
| 1 | `light_table_reset` | `0x800341e8` — the 64 lighting entries refilled from `0x80081c8c` |
| 2 | `render_flags_reset` | `0x80034180` — eleven flags at `0x801aeafa` to their defaults |
| 3 | the object interpreter | `0x80047010`, with its own 236-arm switch |
| 4 | `player_controller` | `0x80030fcc` — pad, then turn, look, walk, height |
| 5 | `actor_tick_driver` | `0x80052e5c` — the 199 creature slots |
| 6 | `effect_driver` | `0x8005bc50` — 128 effect slots, each into `effect_tick` (it was called `ai_driver` here; see `data/symbols.json` for why it is not) |
| 7 | `spawn_anywhere = 0` | `0x801b24f2`, cleared every frame |
| 8 | `level_overlay_tick` | `0x8005eb20` — the level's own code, through `[0x8018fae0]+4` |
| 9 | `level_load` | `0x80018358` — acts only when a transition is pending |
| 10 | `cutscene_step` | `0x80061940` |
| 11 | `camera_pose` | `0x8002b330` — the eye and the three view angles |
| 12 | `audio_listener_set` | `0x800156bc` — the same pose, for 3D sound |
| 13 | `light_table_step` | `0x80034300` — the three turned copies of each light matrix |
| 14, 15 | the **resource queue** | `res_upload_vram` pushes a texture into VRAM when the request at `0x801c1728` is type `0x40`; `res_upload_spu` hands sound to the SPU at `0xa000` when it is `0x30`. One queue, two kinds of payload |
| 16 | `render_frame` | `0x800422b8` |

**The eye is `player_y + bob + crouch - 0x640`.** `camera_pose` forms it that
way and `plane_depth_check` adds the same `0x640` back when it compares the eye
with the three surface planes, so 1600 units is the eye above the feet — beside
a body height of `0x6a4` = 1700.

### And what render_frame is

Twenty-two more calls, and the shape is a PlayStation renderer exactly:

```
view_pose_set          0x800357e8   the pose into player_pos_view, and its cell
texture_scroll_step    0x800351fc   two VRAM rects moved: the water and the lava
message_tick           0x80041f9c   the on-screen banner queue
view_table_build       0x80034bf4   which cells are seen, off the view cone
frame_begin_3d         0x80035630   flip the buffer, ClearOTagR on 0x2000 entries
pose_cache_age         0x80043858   the twelve pose slots aged (once read as timers)
draw_held_item         0x8003df50   the thing in the player's hands
draw_model_cell_lit    0x8003c35c
draw_terrain           0x8003bfd0   the cell walk, into draw_tile
render_walk            0x80040ae4   the creatures, then the objects
overlay_plane_18       0x8003d280   the screen tint for being under that plane
overlay_plane_19       0x8003d38c
overlay_plane_17       0x8003d41c
frame_end_3d           0x80035700   DrawSync, PutDispEnv, PutDrawEnv, DrawOTag
resource_sweep         0x80043940
```

The three overlays are what closes the loop on the surface planes: collision
opcodes `0x17`, `0x18` and `0x19` place them, `plane_depth_check` measures how
far the eye is under each, `player_throw` fires when it goes under, and **each
depth has its own full-screen tint**. `0x801b2640` was named `camera_height`
from where it is formed; it is the third of those depths.

**The tints, read and held to the game** (`tools/fade.py plane_check`, 420 of
420 over every snapshot, the depths strewn about each bound). render_frame
calls the three overlays after `render_walk`, every frame. Each depth under
`0xf0` -- the eye less than 240 above its plane, or anywhere under it --
files a `prim_ft4_rect` quad from row `depth + 0x78` (held to 0; an eye at
the plane puts the line across the middle of the screen, row 120) to the
foot of the screen, at depth `0x40`, semi-transparent and added (page
`0x2c`): a 16 by 16 block of the page at x 768 under a colour, through CLUT
`0x7a8d`, whose first four entries are white (`0xffff`), red 16 (`0x8010`),
blue 16 (`0xc000`) and green 16 (`0x8200`), each block one index all through
(19 of 19 VRAMs). The water (`0x18`): blue under `(0x3c, 0x3c, 0x80)`, so
`(0, 0, 16)` added; and before it a second quad, opaque, over the whole
screen at `0x1fff`, the back of the ordering table -- white under the same
colour, `(14, 14, 31)` -- which the sky at `0x1ffe` covers, so it shows only
where nothing was drawn. `0x19`: red under `0x3c`, `(7, 0, 0)` added.
`0x17`: green under `0x3c`, `(0, 7, 0)` added. The three added quads are
filed one after another at one depth, so the GPU draws them `0x17`'s first.
In the port: `KFGame.plane_quads` and `player.gd _plane_tints`.

**`tile_look`'s stride is 108 bytes**, read off `draw_held_item` forming
`tile_look + 108 * (cell[+9] & 0x3f)` — 64 entries, refilled every frame.

`godot/game.gd` carries this order with each step either wired to the port's
copy or naming the address it stands for and saying nothing runs. Six of the
sixteen exist.

### The frames drawn inside a frame

A routine that holds the world -- a thing taken, a conversation, a menu, a fade --
runs inside one of `game_main`'s calls and draws what frames it needs itself.
`render_frame` has twenty callers, and what each hands it for the place and the
angles says what its frames look like (0 for either, and `view_pose_set` keeps the
last it was given):

| who | frames | the place, the angles |
| --- | --- | --- |
| `object_give` (`0x8005dec4`, `df7c`, `dfe0`, `e18c`, `e270`) | one for every frame the thing's model is waited for, one for every step of the flight in, the spin, the turn back and the flight out | 0, `view_angles` |
| `sub_8005d948`, a light (`0x8005da08`, `da58`) | one a step of the ramp | 0, 0 |
| `actor_set_animation` (`0x8005c148`, `c160`) | one a step of the talker's clock | 0, 0 |
| `script_interpreter` (`0x8005c5e4`, `c70c`) | one before each line's page, one before the sage's | 0, 0 |
| `use_item`, a statue's scene (`0x8005cf20` and three more) | one a step | 0, 0 |
| `render_frame_bare` (`0x800305a0`) | one, before a menu: `sub_800305d8`, a save point, a conversation's service -- also `0x1n` and `0x2n`, which have that frame and nothing else | 0, 0 |
| `sub_800305d8` (`0x800306f4`) | one, when the menu hands a thing back to use | 0, 0 |
| `fade_frames` (`0x80046c7c`) | one a step of the fade | `camera_pose`'s, asked anew: the place now, `view_angles` as they stand |

`render_frame_bare`'s has neither the panel nor the compass, whose styles it puts
to 0 for that frame, and the compass's ball, which `render_frame` swings by the
style (`0x80042448`), waits with them.

So the step of the frame under way is not in any of them but a
fade's: they are drawn from the eye of the frame before, and that frame's own
drawing is the first with the new one. `view_angles` holds what the frame before
left until `player_controller`'s end (`0x80032028`), so a flight's frames differ in the
pitch alone, which the flight moves, and a scene's fade to black, which the last frame
of the walk to it runs before that end (`0x80031444`), looks where the frame before did,
from the place the walk has come to. Who puts the player down writes them too: `warp_to`,
the teleports, `sub_80028e9c` at a death and a save read.

**A menu's frames and a page's are not among them.** `ui_menu_chrome`'s loop and
`load_wait_screen` lay theirs over the picture that stands, so under them the
water, the flames, the banner's clock and the compass's ball do not move, and
`frame_limit`, which only `render_frame` calls, does not run.

The port had `render_frame`'s steps on a clock of their own that went on through
every hold: once more than the game for a thing taken or a page, and for as long as
a menu was up. Since 2026-12-27 they are called where the game calls them
(`player.gd hold_frame`, and `_drawn` after a frame's logic), and a hold's first frame is
drawn in the frame that began it, as the game's (`hold.gd`), where it came a
fifteenth of a second late. Found by the recordings (`tools/recorded.py`): the
ball's yaw and speed and the water's row after a page, and the zones' clocks.
And the frame that is finished after a hold stands its four blanks like any
other: the port, whose clock ran on meanwhile, gave it three until 2026-12-28.
After a page or a menu, whose own frames do not reset `frame_limit`'s count, the
four are long gone by, and the next frame stands only for its drawing: two or
three blanks in the recordings, one to five by what is in view. So a thing used
from the menu costs a frame of its own: `sub_800305d8` draws one before `use_item`
(`0x800306f4`), and the frame under way ends four blanks after that one. A thing
that `item_consume` eats costs two more before it, `ui_sound(9)`'s two `VSync(0)`
between one ear and the other.

### Looking up and down: the other half of `player_look`

`player_look` (`0x8002f5c0`) turns the facing and then tilts the view. The
pitch, `0x801b2610`, is driven by a rate at `0x801b264e`:

```
look_b held (R2 in scheme A)   rate += 3, at most  0x20     looking down
look_a held (L2)               rate -= 3, at least -0x20    looking up
both                           back to level: the rate steps by 8 toward the
                               pitch that is left, no more than a quarter of it
neither                        the rate decays by 3 to 0
then                           pitch += rate, stopped at 0x2bc either way
                               (sub_80016a78 compares angles centred on 0)
```

The rate is the eighth halfword of the block `emu/bp16.lua` logs, and the rule
predicts it on **118 501 of 118 502** recorded frames, 1086 of them with a look
button held or the rate moving; the one it misses is a frame where CIRCLE opened
the menu. `godot/player.gd` runs it at 15 frames a second, so A and F -- L2 and
R2 on the emulator's keys -- tilt the port's view as they do the game's, and the
mouse moves the same pitch within the same limits. Both halves are held to the
game's own routine too (`tools/routines.py look_cases`: which of left, right,
look_a and look_b are held, the turn's cap and rate, the facing, the pitch
and its rate strewn): **600 of 600** calls, the four after it, against
`player.gd turn_step` and `look_step`; the pitch's rate stepped by 2 fails
103.

### A step the game refuses: `player_horizontal`

`player_horizontal` (`0x8002e3f8`) asks `collide_query` about the destination at
the player's height with flags `0x31`, and when the answer is not clear:

* **a step up** is still taken if the mask has nothing outside `0x207`, the
  surface found is no more than `0x500` above the feet, the player state
  (`0x801b25e5`) is 0 and the ceiling leaves room for the body (`0xf95c`,
  -0x6a4). A wall's top is its surface, so a wall more than `0x500` high is
  never climbed;
* otherwise the same step is **tried shorter**, `0x16` at a time, once, and
  the first clear one taken -- a second `collide_query` in its own loop;
* then it **slides**: the X part dropped, then only the X part; against a
  diagonal wall (mask bit 2) along the diagonal the cell's rotation picks --
  `(dx + dz) / 2` both ways for rotations 0 and 2, `(dx - dz) / 2` and its
  negative for 1 and 3;
* and if none of that is clear, the player stays.

The port had none of it: `_move` took every step and `player_vertical` then
lifted the player onto whatever was in the way, so any wall could be climbed,
which a player reported. `tools/movement.py` and `godot/player.gd` carry it
now. Against the recorded walking, `tools/replay.py`'s rung 2 goes from 113 747
to 117 686 of 118 500 frames exact, and the frames it put down to the wall
slide from 4170 to 271.

### Objects in the way: the rest of `player_horizontal`

The `0x31` the player asks with has bit `0x20`, the objects. `collide_query`
(`0x80033f38`) goes on past the tiles only where the cell under the query has an
occupancy count -- byte +2 of its first layer, `& 0xfc` -- which `grid_mark`
(`0x80033c4c`) raises by 4 for every cell within an object's radius + `0x800`
at load. The player marks itself too, but `player_controller` takes its mark
off (`grid_mark(.., -1)` at `0x80031008`) before it moves and puts it back
(`0x800320d8`) after, so the player never runs into itself. A warp on the level
in hand that is not `player_controller`'s own -- a pad's arm, the level's code --
moves the player between the two: the mark it had stays where it was, and one is
taken off where it is put down, until the level is read again. There a cell a
creature alone marks counts 0, and it is walked through; one nothing marks counts
0x3f, and is asked after for nothing (`collision.gd drift`). A door's shove
(`0x800482e4`, `0x80047b10`, `0x80047f74`) moves the player the same way, inside
the objects' pass, so a shove over the edge of a cell leaves the cells about the
door wrong too; and `world_slide` moves every creature without its mark, though
the arm that calls it takes the player's off and lays it again. A teleport of
level 7's leaves nothing wrong: its arm takes the mark off and
`place_player_on_terrain` lays it again. Then
`object_collide` (`0x80045ac8`) answers with the first slot hit, the mask gains
`0x20`, and `current_object`, which it skips, is 0 by then -- the interpreter
clears it (`0x8004b4ec`) when its pass ends.

The two tests take the player's radius `0x320` and height `0x6a4`:

```
in_range          0x80016ec8   |dx|, |dz| <= r first, then the heights overlap,
  (pos, x, y, z,               then isqrt((dx>>3)^2 + (dz>>3)^2) << 3 <= r;
   r, top, own)                heights: at pos.y < y fail if pos.y < y - own,
                               else fail if y < pos.y - top (Y grows down)
in_oriented_rect  0x80016d3c   the offset to polar -- length by the root,
  (ang, pos, x, y,             bearing by vec_angle(x - pos.x, z - pos.z) --
   z, a, b, top, own)          and back out along the object's axes:
                               cos/sin(bearing - ang + 0x400) * length >> 12,
                               each within its half-extent; heights as above
```

What `player_horizontal` does with the answer, in the listing's order, after
the step up and before the wall's shorter tries:

* **an object whose byte +3 has bit 4** -- a rectangle -- is slid along. On the
  first try the step's bearing, `ratan2(dz, dx)` (`0x80074380`, the library's,
  over 1025 entries at `0x8009594c`), less `0x400` less the object's angle at
  +0x26 is kept at `sp+0x68`; each try turns the full step length into that
  frame and keeps one part -- the second on tries 1, 3 and 5 unless it is zero,
  the first on 2, 4 and 6 likewise -- and turns it back by the object's angle
  plus `0x400`, `0x3e8` or `0x418`. So a slide that fails is tried again
  24/4096 of a turn either side of square. The seventh try falls through;
* **anything else in the way** is gone round. `collide_target` (`0x80033d84`)
  puts the thing's position at `0x801e64a0` and its radius at `0x801e64b0` --
  a creature's +0x1c when `collide_query` found one, else the object's: the
  row's +4 scaled by +0x38 over 128 on byte +3 bit `0x10`, the row's +0x10 on
  bit 4, the row's +4 otherwise -- and the step becomes the point at radius +
  `0x370` from the centre along the bearing from the centre to where the step
  was going, each part rounded towards zero. If that point hits a thing too,
  the player stays where it is (`local_58` reaching 2).

**Checked**: 455 frames of the recorded walking touch an object -- 302 round
ones and 145 rectangles -- and 447 come out exact, which took rung 2 to
118 207 of 118 500; the ramp's push and the ceiling ("The ceiling, the push")
took it to **118 288**. Of the 212 left, 140 are within reach of a swinging
door, whose shove and restamped grid a recording of the player alone cannot
replay; 12 the model turned away at a wall; 60 the model took whole and the
game did not, which is creatures -- they collide with the player through bit
`0x10` and knock it back, and the log does not hold where they were. The
self-test holds `godot/player.gd` to the Python on 750 steps, 200 of them into
an object and 100 pushed by a ramp.

**And the creatures.** Bit `0x10` of the player's query is `actor_spot_taken`
(`0x8004d644`): the first of the 200 actor slots whose `+9` is 1 -- awake, and
drawn -- whose `+0xe` is not 3, that is not `current_actor`, and whose flags
word at `+0x28` has no bit in common with the byte at `0x8018faa8`, within
`in_range` of the point: its `+0x2c` position, its radius `+0x1c` plus the
asker's, its height `+0x1e` against the asker's. The flags are the entity's
`+0x34`, copied by `actor_copy_kind` (`0x8004b67c`); the byte is 4 while
`player_controller` moves the player (`0x80031004`, cleared at `0x80032104`)
and 0 otherwise, so **a creature whose flags carry 4 lets the player through**
-- on level 0 the ten of kind 15, flags `0x404`, radius 0 -- and none of the
others does. A follower (flag `0x10`) is tested `+0x26` higher and skipped when
its `+0x22` equals `0x8018fac0`. The answer lands at `0x801e648c`, and
`collide_target` prefers it to the object: the push-out goes round the
creature's centre at its radius + `0x370`.

**The phantoms, and the crown that shows them.** At the end of each slot's
turn `actor_tick_driver` (`0x80052fd8`) puts a creature of model `0x6e` on
no floor (`+3` 0) -- so `creature_seen`, testing the view's byte against
`+3`, never draws it -- unless the player wears the phantom crown (thing
`0x5c`, worn slot 5 or 6: `0x801b25d9`, `0x801b25da`) and has MP. Its next
vertical move puts the floor back and the driver takes it again. Ten levels
place them: level 0's ten of kind 15, 12's 14, 14's and 15's 16, 18's 88,
23's 10, and two or four on 8, 13, 19 and 22. `tools/routines.py
phantom_cases` runs the stretch over a creature with the model, the worn
slots and the MP strewn: `actors.gd _phantoms` 300 of 300; the MP not
asked fails 42. Two branches of the same loop no state reaches: every slot
activated while `player_state` is 1 (nothing writes 1 there) and a kind's
flag `0x10000`, which sets the creature on an object (`+0x22` its slot, 0x1f4
under it, turned to the player) -- no kind on the disc has it. The port
drew every phantom it woke until 2026-12-24.

**A creature whose vertex stands for it.** Flag `0x400000` -- the kind 6 of
model `0x6a` levels 14 and 16 place, six each, flags `0x400400` -- has
`actor_spot_taken` ask the creature not at its place but at a vertex of its
animated model off it (`actor_vertex_point`, `0x8004ede0`): vertex `0x46`
when its kind's `+0` is `0x6a`, vertex 0 for any other (`0x8004d73c`:
`(kind[+0] ^ 0x6a) < 1`, negated, `& 0x46`). The mask is a byte (`lbu` at
`0x8004d6bc`), so only the flags' low eight bits can be masked.
`actor_in_range` (`0x8004d838`), collide_query's flag `0x40` -- the doors,
the lifts, the gates and the effects ask it -- is the same walk with model
`0x6e` skipped where `actor_spot_taken` skips the dying (`+0xe` 3).
Outside `actor_tick_driver` the creature acting is none (`actor_select(0)`
at `0x8005305c`) and `current_actor_index` 200, where the loop leaves it.
`godot/actors.gd first_at` is the walk for both, `asked_at` the point, held
to the game's own over strewn slots (`tools/routines.py spot_cases`, 600 of
600 each, `actor_vertex_point` stood in); before 2026-12-24 the port had six
partial copies, none with the vertex, the effects' reading a part's lift off
a field no creature has (so 0), and actor_activate's letting a dying
creature keep a spawn back.

`game_main` runs `object_interpreter`, then `player_controller`, then
`actor_tick_driver`, so the player collides with the creatures where the last
frame left them -- which is where `emu/bp16.lua` now logs them (`act=`), at the
start of the controller. **Checked on a recording**: the first session with
`act=` -- 1 293 frames of level 0 among its creatures -- ran into a logged
creature on 76 frames, and all 76 come out exact, going round it with the
creature's radius. `godot/player.gd` asks `actors.gd`'s awake ones, and the
self-test holds it to the Python on 384 steps made into level 0's creatures
from eight sides each. The same session's six frames that differ were one
knock-back, a push of 224, 193, 162, 131, 100 and 66 in one direction -- a
blow, and all of it is reproduced now ("A blow knocks the player back").

### A frame of `player_controller`, and the spin

`player_controller` (`0x80030fcc`) is, whatever the player's state: the
mark off the grid (`grid_mark(.., -1)`), the cell walked (the map),
`sub_80030e14` (the status), the pad and the pause, the caps -- halved with
both speeds by the paralysis, which flashes orange every fourth frame, and
halved again by Seath's sword's guard -- then **the switch on
`player_state`** (`0x8003141c`, 19 arms): 0 and 4 walk, 3 is thrown
(`player_move` until it answers 1, then `player_state_reset`), 5 spins, 7, 8
and 9 are a scene's, `0x10` knocked back, `0x11` dying, `0x12` stunned; 1, 2,
6, `0xa..0xf` and anything from `0x13` go straight to the end. Only 0,
`0x10`, `0x11`, `0x12` and 7..9 are set by code the walk reaches: the
routines that set 3 (`0x800308b8`) and 4 (`0x800308f4`) nothing calls.
**The end** (`0x80031e78`), for every state: the poison, the timers, the
view's three angles summed into `view_angles`, the mark back
(`grid_mark(.., 1)`), then `actor_spot_taken` at the player's place --
radius 1, height `0x6a4`, `actor_skip_mask` 0 now, so a creature the player
walks through (flag 4) counts too -- and when the creature's `+0x28` has 8,
**`sub_80030af8`**: from state 0, state 5 and `player_velocity` 0. Then
`held_item_tick` and what is worn.

**State 5, the spin** (`0x80031afc`): the player turns, looks and walks as
in state 0, the bob is 0 before `player_vertical`, and after it the bob is
less `0x100` plus `cos(v) >> 4` and the roll at `0x801b2624` `sin(v) >> 6`,
where `v`, `player_velocity`'s first halfword, goes on `0x80` a frame; once
round -- 32 frames -- the roll is 0 and the state reset. The creatures with
flags `0xc` are kind 12 on level 3 (26 of them), 10 on 12, 7 on 14 and 9 on
15. In the port since 2026-12-14 (`player.gd _tick`, `_caps`, `_frame`,
`_spin`, `_end_view`), transcribed; no recording has the spin yet
(PLAYTEST.md A83).

### How long a frame lasts: four vertical blanks

The port ran its movement at 30 frames a second on the strength of two
wall-clock measurements -- 26 and 34 -- taken from an emulator that runs
uncapped under the interpreter, which cannot measure the console at all. The
code settles it without a recording:

```
timers_init    0x8001a438   OpenEvent(RCntCNT3, ..., vblank_tick) and start it:
                            root counter 3 is the vertical blank
vblank_tick    0x80019570   each blank: frame_vblanks += 1, vblank_count += 1,
                            0x801c12f0 += 1, and play_minutes += 1 every 3600
                            of them
render_frame   0x800422b8   ... frame_end_3d (DrawSync, VSync(0), the flip),
                            then frame_limit, then resource_sweep
frame_limit    0x80019614   while frame_vblanks < 4: VSync(0)
                            frame_vblanks = 0
```

**A frame lasts at least four blanks, so the game runs at 15 frames a second**
at NTSC's 60 -- the 3600 blanks to a minute of play time is the game saying
60 itself -- and slower only when a frame's own work takes longer than four.
Nothing scales movement by elapsed time: every speed, turn rate and fall in
section 4 is per frame, so the port at 30 walked, turned and fell twice as
fast as the game. `godot/player.gd` and `godot/actors.gd` tick at 15 now.
`vblank_tick` is whole (`game.gd vblank_tick`, 420 of 420 cases of the game's
own over the snapshots, `tools/against.py`): `frame_vblanks` (0x801c12ec),
`blank_counter` (0x801c12f0) and the 3600-blank minute, wrapping included;
`vblank_count` is `audio.gd`'s `blanks`, put on before the call.

### Semi-transparency, texel by texel

A TMD primitive whose mode has **bit 1 (ABE)** set is semi-transparent, and the
PlayStation applies that per texel: a CLUT colour with **bit 15 (STP)** set is
blended with what is behind it at the texture page's rate -- tpage bits 5 and 6:
0 half and half, 1 adds, 2 subtracts, 3 adds a quarter -- any other colour is
drawn solid, and colour 0 is not drawn at all. Across the game 11 318 textured
primitives carry ABE: 7916 at rate 0, 3045 at rate 1, 356 at rate 3 and one at
rate 2 -- on the disc. **A model loses its rate as the game makes it ready**:
`model_install` and the bank's `0x80042ba8` call `0x8003591c`, whose arms (a
jump table at `0x80011be0`, one for each lit kind of face) take every reference
times eight and put `& 0xff9f` on the page of a textured face. So a model's
blending faces go half and half, whatever the disc says, but where it is drawn
semi-transparent whole and `model_prims_semi` puts the flags' rate in. The
339 models in the snapshots' memory are as that leaves them, and
`tools/tmd.py prepared` is it: 1428 of 1428 models, 3721 of their faces losing a
rate (`tools/picture.py --ready`). The level's tiles are not made ready and keep
theirs (levels 1, 2, 6, 17, 20 and 22 have 196 that add). Until 2026-12-27 the port
added where the disc says so: level 17's crystals and the last boss's wings
and sword stood solid white. On level 0 the tiles have sixteen, and all sixteen are the water, whose
CLUT has STP on every colour but 0.

The port drew them all solid, so its water was a bright blue sheet where the
game's is dark and shows the channel's bed through it. `tools/level3d.py` now
keeps semi-transparent primitives in materials of their own, blended, with the
texture's alpha carrying the rate for STP texels; rates 1 to 3 are named `_add`
or `_sub` for `godot/scroll.gd` to set the blend the glTF cannot. A texel
without STP carries alpha 252 (`rtim.py SOLID`), in the opaque pages too, and
`scroll.gd _solids` draws those solid in a pass of their own after any
semi-transparent one. `tools/shots.py b` shows the water beside the
game's own screenshot.

### How far the game draws, and how it darkens

Every drawing routine -- `draw_tile`, `draw_model_lit`, `draw_model_plain`,
`draw_model_cell_lit`, `draw_held_item` -- calls `fog_range_set` (`0x80035358`)
with the `+0x68` and `+0x6a` of the lighting record of the cell it draws, a
**near** and a **far** in view-space Z. It keeps both at `0x801aec7c` and
`0x801aec80` and hands only the near to `SetFogFar(near, 200)` (`0x80077ad8`:
DQA = -320 * near / 200, DQB = 0x1400000); the tiles do not use that automatic
cue. `draw_tmd_object` (`0x8003ab04`) instead works out, for every vertex,

```
t = (SZ - near) * 4096 / (far - near)      0 below near, capped at 0x1f0f
```

-- 0 when near is 32000 or more -- and before each face's `NCDS` sets `IR0`
to the mean of its three vertices' `t` (the multiply by 0x55555556 is the
divide by three). NCDS then gives `colour + IR0 * (FC - colour)`, clamped at 0,
with the far colour FC set once to `5 << 4` (`0x8003551c`). So a face fades
from its lit colour at `near` to all but black at `far` and to black past it.
Level 0's class 0, on 6234 of its cells, is near 18000 and far 22000 -- 8.8 to
10.7 cells -- which is the black the game's screenshots show beyond about ten
cells. The tiles' vertices and their cell offsets are in world units -- the
view matrix is unscaled, rows of 4096, in every snapshot -- so SZ is the
distance along the view and the ranges are world units.

**Which cells go this way: `view_table_build` (`0x80034bf4`).** `draw_terrain`
hands `draw_tile` each cell's `view_table` byte, and `draw_tile` takes
`draw_tmd_object` for a byte with 4 and `tile_prims` for the rest
(`0x8003bd78`; the 4 is cleared when `current_draw_slot`'s `+8`, the
primitive buffer, has come within `0x2800` of its `+4`, `0x8003bd64`).
`view_table_build` fills the table every frame, 25x25 bytes about the eye,
from the view cone, and has no GTE instruction among its 307: the cone's
half-angle is `0x1b8` (38.7 degrees) widened with the pitch, about the yaw; a
cell at d² < 5 in the cone is `0x1e`, at d² under `zone_view_byte`² in the
cone `0x1a`, any other at d² < `0x100` 8, the rest 0 -- the four values every
snapshot's table holds -- and a cross of five cells near the window's centre
is `0x1e` whatever the cone. So `draw_tmd_object` draws only the cells within
about two of the eye. **Renamed**: this was `view_matrix_build`, "three
game_cos/game_sin pairs into the GTE", the camera's rotation for the frame; it
builds no matrix. kf3-enhanced (`kf_BuildTileGrid`) and kf2-60fps (its
visible-cell builder: the half-angle at `+0x8c`, its "near band of five cells"
the d² < 5 at `+0x2b0`, its "far ring" the 256 at `+0x2f8`) had it
(EXTERNAL.md).

**Read whole, and the shade after the cone** (`tools/view.py`). The cone's
edges are lines through the window stepped in eighths of a cell
(`((sin << 4) - 11 sin + 0xc7ff) << 4 >> 16` and the like), and the eye is not
the window's centre: its column is `(0xc7ff - 8 cos) >>> 12` and its row the
same of the sine, 4 to 20, so the window leans forward along the view. The
second cross of five, cleared unless `player_state` is 0x11, is about the
cell `((0xc7ff - 11 sin) >> 12, (0xc7ff - 11 cos) >> 12)` names. The corner
goes to `0x801aec74`/`78` (`0x801aec6c`/`70` its negation), which
`view_bits_at` and `view_bits_around` add. Then, by the yaw's half,
**`view_shade_forward`** (`0x800345f4`) or **`view_shade_back`**
(`0x800348f4`) walks the window and every seen cell whose grid byte `+5` --
the upper layer's drawn tile -- is 0xfd, 0xfe or 0xff clears the run beyond
it, itself first, away from the eye: by `vec_angle` of the cell less the
eye's, down the column (+25), a diagonal (+24, -26, -24, +26), back up the
column (-25) or along the row to its end. The game's own slips, kept: each
walks 24 rows of 24 cells, not 25; the forward one steps a row outside the
grid by 26 cells where one inside steps 25; and both read the grid outside
its 80 by 80 near the edges -- a column out of range is the neighbouring
row's, a row out of range is RAM before or after the grid (the port reads 0
there). `block_copy` takes 0x9c words, 624 of the 625 bytes: the window's
last cell is never written.

**The terrain, in the port** (`godot/terrain.gd`, since 2026-12-26).
`draw_terrain` walks the 25 by 25 bytes from the window's corner, passes over a
cell off the 80 by 80 and one whose byte has no bit 2, and hands `draw_tile` the
lower layer and then the upper, each while its tile is under `0xf0`. `draw_tile`
puts the object the tile names at the cell's middle, its height `-128` a step,
turned by `+2 & 3` (`tile_rotations`), and lights it by record `+4 & 0x3f` of
`tile_look`: the light matrix is the one of that turn, so it is asked with the
object's own normals. Nothing of this is kept from one frame to the next, so
whatever `stamp_rect`, `stamp_table`, `object_set_present` or a level's look
changes is on the screen in the frame it is done. No level's grid has a tile
in the lower layer. The port has the loader's grid as one mesh
(`tools/level3d.py build_gltf`; `drawnNN.bin` the four bytes of each cell that
went in), each vertex with its cell, class and turn: a cell is drawn off it
while its bytes are still those, as a node out of `tilesNN.gltf` -- the
level's objects each by itself, `rNNN` -- when they are not, and not at all
where the view has nothing; the shader reads `tile_look` out of a texture of 64
rows. `tools/worldframe.py` hands `framecheck.gd _terrain` the calls the game's
own `draw_terrain` made, and `_tiles_alike` holds a tile by itself to the same
tile in the mesh, place, picture and light, for every tile, class and turn a
level has.

**Checked against the game's own** (`tools/view.py --check`): view_table_build
run whole by `tools/mipsrun.py` over every level put into a snapshot, the
pitch, the yaw, the eye's cell, `zone_view_byte` and `player_state` at
random: **1120 of 1120** runs, view_table, the four words and all of RAM but
the stack -- 463 825 cells 0, 112 444 of 8, 114 431 of 0x1a, 8 180 of 0x1e,
157 291 cleared by the shade; a model with one run left out fails 77 of 140.
`godot/view.gd` (`KFView`) is the same, 160 of 160 tables in the self-test
on level 0's grid.

**What render_walk asks of it.** Before it draws, `render_walk` ANDs the
byte of the thing's cell with a byte of the thing's own:

```
a creature (+9 is 1)    view_bits_at(+0x2c) & (+3 | 0x10 if +0x28 has 0x2000)
                        (0x80040bac); for +0x28 0x80000 view_bits_around(+0x2c,
                        3) & +3 -- read again, without the 0x10 (0x80040d80)
an object               view_bits_at(+0x14) & +0, or view_bits_around(+0x14,
                        its type's +0xc) when +3 & 0xa is 2; +3 bit 8 drawn
                        regardless (0x800412ac)
an effect               +8 & 3: 0 not drawn, 2 drawn anywhere, 1 or 3
                        view_bits_at(+0x18) & +0xa (0x8004167c)
a prop not lit          view_bits_at & +2 (0x80041988)
```

A creature's `+3` is the floor it stands on, 2 or 1: the table's 0x1e and
0x1a carry 2, and no value it holds carries 1, so a creature on the floor 1
names (collision layer 0) is drawn only for `+0x28` 0x2000 -- none of the
disc's kinds has it, nor 0x80000, and every snapshot's awake creatures stand
on 2 or 0 (category 3, and level 17's slot 56, whose `+3` its code zeroes).
What 8 alone marks -- the cells within 16 out of the cone -- draws nothing
of these. **Checked** (`tools/view.py --walk`): the game's own creature loop
and effects loop of render_walk run by `tools/mipsrun.py` over the table its
own view_table_build leaves, the 200 creature slots and the 128 effect slots
strewn about the eye -- awake or not, the floor, the two flags -- every level:
280 of 280 runs, the creatures asked for (`model_ptr`), the marks they leave
for the banks (below) and the effects drawn. A model that drops the 0x2000
fails 12 of 28, one that adds the 0x10 to the 0x80000 branch 21 of 28. The
last cell, which block_copy never writes, is RAM's -- 0 in every snapshot,
and in the port.

**In the port**: `player.gd` builds the frame's table (`_see`, `KFView.frame`)
from `view_angles` -- the pitch the view is drawn at and the yaw with the
knock-back's tilt -- the eye's cell, `zone_view_byte` (`sky.gd`, from the
class-`0xe3` zones' `+0x3a`: 13, 12, 11 or 9) and the player's state;
`actors.gd`, `effects.gd` and `props.gd` ask it, so a creature, an effect or
a flame past the view's reach or behind a wall the shade clears is not drawn.

**The objects.** `render_walk`'s object loop (`0x80040e24`) clears every
slot's `+3` bit 0x80, passes over classes 0xe9 and 0xe5, has its own paths
for the zones (0x1f, "The sounds of a place"), the sky (0xf0) and the
backdrop (0xf2, below), and draws the rest by the test above:
the byte at `+0x14`, or the OR of the `(2n + 1)²` cells about it for `+3 &
0xa` of 2 (n the type's `+0xc`), against `+0`, `+3` bit 8 regardless. A
drawn one marks its type (`0x1f800124 + type`, for `models_keep`) and its
type's `+2` (the level models' banks), and gains `+3` 0x80 once its model is
resident and drawn -- which nothing reads but the three arms of the doors, for
the depth at `+0xe`. A free slot (type 0xff) is passed over before the bit is
taken off, and keeps it. In the port, `walk.gd _drawn`.

**Which object of its model.** `+1` from 0x80 up is the number of the object of
the TMD to draw (`+1 & 0x7f`, `draw_model_plain` 0x8003ee30), one of them and
never the rest. Most models have one; 112 placed records are of a model of two or
three: the single doors `0xb1` and `0xb2` (shut, and on the move with the edges
the frame hides), the double doors `0xa4`..`0xa7`, `0x12d`, `0x12f`, `0x130` and
`0x134`..`0x137` (shut, on the move, open), and level 7's gates `0x13f` (asleep,
and awake with 160 triangles more). The builder keeps each object's surfaces
apart and `walk.gd` gives the node the one (`_part`, `_parted`); until 2026-12-26
all of them were drawn at once.

**The backdrop, class 0xf2** (`0x80040e9c`..`0x80041448`). Level 4 alone
places it: thirteen records, slots 8 to 14 and 17 to 22, types 267 to 279,
at cells (30..32, 77..79). `object_in_view` (`0x800407cc`) asks whether the
eye's cell (`0x801aec64`, `0x801aec68`, view_pose_set's) is within `+0x38`
cells across and `+0x39` along of the record's, each bound inclusive; all
thirteen carry 80 and 80, so on its map always. Then the model of its type
(`model_of_type`, `model_ptr`) goes to `draw_model_lit` -- the first class
record 0's, whatever the record's `+3` -- turned by `+0x24`, `+0x26` +
0x800 and `+0x28`, scaled by `+0x2c`, at x `((+0x3a << 11) + x) >> 1`, z
`((+0x3c << 11) + z) >> 1` (`+0x3a`, `+0x3c` signed halfwords) and y
`(y - (+0x3e << 11)) >> 1` (`+0x3e` a byte): level 4's have `+0x3c` 200 and
`+0x3e` 25 or 49, so the pieces stand about cells (15, 138) -- some sixty
past the map's edge -- in two rows 16 and 28 cells up. `tools/view.py
backdrop_check` runs the game's own object loop over level 4, the eye
strewn: all thirteen drawn at `tools/level3d.py backdrop_place`'s point and
angles, 12 of 12 runs; `tools/routines.py in_view_cases` holds
`view.gd object_in_view` to the game's own, 600 of 600. The port builds
them as nodes (`sNNN`) at that point since 2026-12-24, `walk.gd` asks
`object_in_view` of them and lights them as `draw_model_lit` does.

**Nothing `draw_model_lit` draws fades with distance.** It blends a near and
a far and hands them to `fog_range_set`, and then its loop over the vertices
writes 0 for every corner's cue (`0x8003ffa0`), where `draw_model_plain`'s
works it out of the depth (`0x8003efd4`); its walker takes the mean of three
zeros. So level 4's castle, some 180 000 units off, stands in full light
under the sky. A place the GTE cannot hold is halved, and the matrix with it,
until every coordinate is under `0x8000` (`0x8003f59c`), which leaves the
picture as it was; the faces of a model so halved are filed in a table of
eight depths behind the frame's own (`0x80038b18`, off `0x1f80000c`).

Every first frame of the disc's objects has `+0` 2 or 0
and no bit 8, and 260 of them the cells about. **Checked** (`tools/view.py
--walk`): the game's own loop over every level's objects as
`load_object_placement` leaves them, half of them strewn about the eye with
`+0` and `+3` at random, the table the game's own `view_table_build` leaves,
`object_in_view` answering 0: **224 of 224** runs, the objects drawn, both
marks, the zones' sounds and all of RAM but the stack; a model without the
cells about fails 18 of 28, one without bit 8 26 of 28. **In the port**
every such object is a node of its own (`sNNN` for one that only stands --
they were one mesh), and `godot/walk.gd` takes each one's meshes out of the
picture by their render layers while the view does not reach it, against
the first frame's `+0` and `+3` (`walkNN.json`): what else shows or hides
it goes on as before; a drawn one marks its bank, and `walk.gd` keeps them
with the zones'.

**In the port:** `tools/level3d.py` gives every vertex its cell's lighting-class
near and far as TEXCOORD_1 (tiles by their own cell, objects and creatures by
the cell they stand in), and `godot/scroll.gd` replaces every material of the
world with one shader that works out `t` from the view depth and draws
`texel * max(colour + t * (5/128 - colour), 0)`. It blends `t` per vertex, as
`tile_prims` does (NCCS for the face, then DPCS with each corner's own `t`:
`tools/lighting.py --tiles` holds the formula to it, face for face; a
gouraud primitive). A flat face of the tiles `draw_tmd_object` draws, within
two cells of the eye, and of the models takes one `t`, the mean of its three or
four corners' (`0x8003af7c`, `0x80035f34`, `0x80036144`); a gouraud face of
a model -- 0x34 and 0x3c, more than half of them -- its first corner's, for all
three or four (`0x800362fc`, `0x80036548`); one of those tiles would go corner by corner, and
none is gouraud. Since 2026-12-27 the port does the same: `tools/level3d.py
mates_of` puts the other corners of its face beside every corner (CUSTOM0 to
2, moved with an animated model's own by `anim.gd _mates`), the shader works out
the `t` of each, and `terrain.gd` says which tiles are `draw_tmd_object`'s (the
view's 4). `tools/shots.py b` shows
the far wall's surroundings going to black, as the game's screenshot does.

The sky is not the cue's business; it is the next section.

### The sky: a dome on the eye, at the back of the ordering table

Looking north-east from level 0 the game draws a dark red, clouded sky over the
black horizon (`out/snap/inv1.png`). It is an **object**. `render_walk` gives
class `0xf0` a path of its own (`0x80040fac`): while `sky_on` (`0x801aeaea`) is
set and `object_in_view` passes -- with +0x38 and +0x39 both 0x28, forty cells,
it always does on the map -- it draws `model_table[type - 0xdd]` through `draw_model_at_eye`
(`0x800400ac`):

```
matrix       the record's angles at +0x24 (sub_800166f4) turned by the view
             matrix -- and no + 0x800, which the ordinary path adds
translation  (0, 0x64, 0), set before the angles and never replaced: the
             model sits on the eye, 100 below it in view space, wherever
             the player stands
light        tile_look[+0x3b & 0x7f]: L at +0, colour at +0x50, BK at +0x64
depth        0x1fff - +0x3a, and sub_80039428 (0x80039ca8) files every face
             in the 8-entry side table render_walk hands it (0x801a9178,
             cleared by frame_begin_3d) at that & 7; frame_end_3d links the
             side table into the main one at 0x1ffe, so the dome is drawn
             before anything the world puts in front of it
```

Levels 0 to 7 and 9 to 11 place one, always type 265 with +0x38..+0x3b =
`28 28 00 3d`, and 25 places type 264. Type 265 is model 44 of the resident
bank (`FDAT.T` entry 97 block 10, `tools/modelbank.py`): a textured, lit dome
1000 across and 1250 high, 97 vertices and 96 faces, lit by class `0x3d`.

**Zones switch it.** Class `0xe3` objects are rectangles of cells: each frame
the interpreter's arm (`0x8004a954`) asks `player_in_rect` of the record's
cell and +0x38 by +0x39 cells, and one that holds the player writes its +0x3a
to `0x801aeae9` and its +0x3b to `sky_on` -- so the last in slot order wins,
and the value stays when none does; `load_object_placement` does the same once
at load (`0x8004576c`) and `game_main` starts `sky_on` at 1 (`0x80035610`).
Level 0's three zones all say 1; level 3's whole-map zone says 0 and five
smaller ones 1, level 7 turns it off in two small areas, and 8, 12 to 24 and
26 have no dome at all.

The port draws it (`godot/sky.gd`, `skyNN.gltf` and `skyNN.json` from
`tools/level3d.py`): the dome follows the camera, and its shader pushes each
vertex out along its own direction to just inside the far plane and writes no
depth, so it shows only where nothing nearer was drawn -- the back of the
ordering table by other means. `tools/shots.py inv1` puts the port's clouds
where the game's are.

**Level 25's is never seen.** Its dome is model 43, an earth among stars, of
sixty-four faces that carry no light (0x25, 0x2d), and the walker
`draw_model_at_eye` hands its model to, `0x80039428`, has arms for 0x30, 0x34,
0x38 and 0x3c alone: every face is passed over, and the last level's sky is the
black behind it. (`MO.T` 392 is the same model again, and no other on the disc has
an unlit textured face.) The port draws it with F4 only (IMPROVEMENTS.md 4).

**The sky a crossing keeps.** Each time `render_walk` passes the sky's
record while `sky_on` is set and the record in view, its model in memory or not
(`0x8004104c`), it copies its 0x44 bytes to `0x8018faf8` and sets `0x8018faf4` to
point there; an object loop that begins with `sky_on` 0 clears the pointer
(`0x80040e20`). And while `level_change_busy` is 1 with the phase at `0x8018fad6`
past 0, after the objects and before the effects (`0x800415cc`), it draws that
copy at the eye the way the object loop does: a change leaves no object its
class, the sky's no more than another's, so without it the sky would go out in
the trigger's own frame. The port has the same (`sky.gd kept`): the level left is
seen under it until the next one stands, and a level with no sky of its own under
the last one's, if nothing has switched it off since.

The same records at `0x80081c20` that looked like a sky candidate are not: they
are `draw_model_cell_lit`'s, two 0x24-byte entries switched by the bits of
`0x801b25de`, their +0x18 the pitch and +0x1a the facing, and their
translation (290, 32, 50) -- the top-right corner of a 320x240 screen, where
the "N" of the compass stands in every screenshot.

### The panel: HP, MP and the two meters

The box in the top-left corner is thirty sprites in a table of GAME.EXE,
`hud_sprites` at `0x800819b4`, 0x14 bytes each and ended by 0xff:

```
+0    on       rewritten by render_frame every frame
+1    abr      SetDrawTPage(tpage | (abr & 3) << 5) unless 0xff: 3 adds a
               quarter, 0 and 4 mix half and half
+2,3  u, v     +4,5 w, h      +6,8 x, y on the 320x240 screen (s16)
+0xe  clut     +0x10 tpage (0x1e, the 4-bit page at 896, 256)
+0x12 depth    the ordering-table index, 24 to 40 -- in front of the world
```

`hud_draw` (`0x80041e68`), which `render_frame` calls between the compass and
the terrain, hands every record whose +0 is set to `hud_sprite` (`0x80041ad4`):
a SPRT, semi-transparent, coloured by the brightness byte `0x801b25e1` three
times, with a DR_TPAGE for the rate, both put at the head of the record's
ordering-table entry -- so the larger depth draws first and, within one, the
later record. `render_frame` switches the table by `hud_style` (`0x801b25dd`)
-- records 0 to 12 on its bit 0, 15 to 29 on its bit 1, 13 and 14 never -- and
writes the numbers in:

```
style 2   the default: new_character's options (0x8002b64c) set it and the
          compass's, 0x801b25de, to 2
  17-19   u = 12 * digit + 128 of HP % 1000 (0x801b24fc): hundreds, tens, ones
  22-24   the same of MP (0x801b2500)
  25, 26  w = weapon_meter * 64 / 5000, magic_meter * 64 / 5000
          (0x801b2502, 0x801b2506: the red and blue lines, full at 5000)
style 1
  4, 6    w = 48 * HP / HP max, 48 * MP / MP max (0x801b24fa, 0x801b24fe)
  5, 7    w = meter * 48 / 5000
```

The division by 5000 is a multiply-high by `0x68db8bad` and a shift of 11.
`render_frame_bare` (`0x80030568`), which the menus, the conversations and
`object_interact` call, zeroes both styles, draws a frame and puts them back:
that is why the item menu's screenshot has no panel.

Because the game rewrites the live table every frame, a snapshot's RAM holds
its own answer: `tools/hud.py --check` reproduces **520 of 520** fields over the
13 snapshots, two of them drawn bare. The page itself comes from entry 96 --
cut at a chunk boundary, which is how it was found that the stream loses a cut
block's tail ("The 0x8000 is a chunk"). `godot/hud.gd` draws the panel from
`hud.json`: each sprite as its solid texels and, over them, its STP texels
under the rate's blend, scaled with the window's height; HP, MP and the meters
are the player's, which follow the game's while comparing (`live.txt` fields
14 to 17).

### The flames: what a level places itself, turned to the eye

Every level's `FDAT.T` entry `3n + 1` has, as its block 4, 128 records of 16
bytes that `level_load` hands `level_props_init` (`0x80043a08`): it unpacks
them into 128 of 24 at `level_props` (`0x80182968`) -- the cell and offset
made a world position, the height `collide_at_cell` finds there on the layer
`+2` names (1 the lower, 2 the upper) with the record's `+14` added, and a
random first frame, `rand() * +3 >> 15` (`tools/props.py` has the layout).
A slot whose id is `0xffff` is skipped and the walk goes on; on the disc every
level's empty slots are at the end, none in between. There are 389 across the
game, all models 40, 41 or 42 of the resident bank, all drawn the plain way.

`render_walk`'s last loop (`0x800418e4..0x80041aa0`) draws them every frame.
A prop whose id has `0x8000` goes to `draw_model_lit` against a static
identity matrix (`0x8007e4c4`), class `0x3c`, flags 7; any other asks
`view_bits_at` and, when the view byte has a bit of its `+2`, goes to
`draw_model_plain` against **`hand_matrix`** (`0x801aec0c`) -- which
`view_pose_set` makes `rot_matrix_x` of the view's pitch alone -- with the
angles zero, the frame + 0x80 as the TMD object to draw, class `0x36` by
`0x1000` and flags 5. Drawn against the pitch without the yaw, the model
**stands upright and faces the eye's yaw** wherever the eye is -- and
leans with the view's roll, which the view's matrix has and hand_matrix
has not: in the world the model is turned by the view's turn with the pitch
taken back out (`effects.gd hand_basis`, held to the game's own through the
effects' matrix 8; the port turned the props and the trees by the yaw alone
until 2026-12-25, the same but for a roll). Each of the
three models is four objects, a frame each: two quads in one plane 16 units
apart, facing -z, 512 by 640, 768 by 960 and 1024 by 1280 units, the four
64-pixel frames of one strip on page `0x19`. Then, drawn or not, when `+4` is
not 0 and `props_clock` (`0x80182964`) is a multiple of it -- `div`, so the
clock is signed -- the frame steps, back to 0 at `+3`; after the loop the
clock goes on by one. `sub_80035394` zeroes the clock as the game starts
(`0x800355f0`), not at each level.

Class `0x36` by `0x1000` is wholly class 54: a light along the view axis, a
colour (800, 600, 500) and the warm background (30, 25, 20), and a near and
far of 64268 -- past 32000, where `draw_tmd_object` takes no depth cue at all.
It is past the 48 records the darkness and the light blend (`sub_80034394`),
so a flame shows at full strength at any distance and in any darkness. Flags
5 send every primitive to `model_prims_semi` at rate 1, the texel added to
what is behind it, and the fifteen colours of each of the four CLUTs (`0x7f13`
to `0x7fd3`) carry the STP bit in every level's VRAM, 112 of 112, colour 0
clear: a flame is pure added light.

**Against the game's own loop** (`tools/props.py walk_check`): over every
snapshot, ten cases each -- a level's own table laid in at random frames, now
and then a frame past its count, a lit id, a period of 0 or 3, and a clock at
0, 1, 2, 3, at random, at `0x7fffffff` and past it -- the stretch run with
`draw_model_lit`, `draw_model_plain` and `view_bits_at` stood in for: **210
of 210 runs**, the calls with their nine stack words, the frames, the clock
and all of RAM but the stack. The clock taken unsigned fails 7 of them, a
frame that steps only when drawn 169, a draw of the frame already stepped 165.
In the port since 2026-11-08: `godot/props.gd` lays the table out as
`level_props_init` does -- the heights by the port's own `collide_at_cell`,
**9 of 9** of level 0's as the game's own left them in `a1`'s table -- runs
the loop at 15 a second (the self-test: 40 of 40 runs, 960 frames, against the
model) and shows each prop's frame turned to the camera's yaw, from
`propsNN.gltf`, which `tools/level3d.py` bakes by class 54 with every primitive
added. What it leaves out: the view test, since the port has no `view_table`
-- a flame the game would leave out of its view window is drawn, and the walls
hide only what depth hides -- and the lit path's matrix, class and rate, which
no prop on the disc takes.

**How bright: the GTE's answer, and a bug of the port's that hid it.** The
flame's quads are lit (TMD flag 0: the light is worked out), flat, textured,
semi. `model_prims_semi` lights each with `NCDS` (`0x80038194`), the colour
register loaded from `0x1f800064`, which `draw_model_plain` fills from `$gp +
0xcc` (`0x8009c2e0`): `0x808080` in GAME.EXE and in every snapshot, so the
texel is multiplied by the light over 4096. Class 54's light along the view
axis and its colours give (2764, 2113, 1747) of 4096: the texel times 0.67,
0.52, 0.43, added -- the yellow texel `0x83fe` on a wall of (7, 7, 5) in five
bits comes to (216, 184, 40), the yellow-orange of the emulator's flames. The
port's first build drew them at an eighth of that, near invisible: the bake
puts the class's background byte in the vertex colour's alpha for the world's
shader, which no other material reads -- but Godot's own materials, which the
props, the effects and the thing in hand are drawn with, take it as opacity,
30/255 for class 54 (0.5 for class 0, the effects' and the hand's). Those three
are baked with an alpha of 1 now (`level3d.shade_opaque`), their "_add" and
"_sub" materials set to add and subtract (`KFProps.blend_modes`), and a yellow
texel on the same wall comes out (215, 191, 37) through Godot's linear blend.
A player who compared the two side by side on 2026-11-08 saw the port's
flames faint and see-through and the emulator's bright -- and liked the
see-through ones, which the port keeps as an improvement behind F4, added at
0.4 of their strength (IMPROVEMENTS.md, 1).

**The trees turn to the eye the same way.** In `render_walk`'s object loop
an object whose type's `+3` has `0x40` gets its three angles written as zero
and `hand_matrix` as its matrix (`0x800413c4..0x800413dc`), its position
untouched: types 324..330, the trees, 858 objects on levels 0..11 (73 on
level 0), stand upright and face the eye's yaw wherever the player stands.
**Withdrawn:** `data/symbols.json` had it the other way round, "drawn against
the matrix at `0x801aec0c` with its position zeroed, the held-item path";
the stores at `0x800413c4..cc` are `0x114..0x118` off the scratchpad, the
angles, as for the props. A player saw it before the code was read again:
in the game the trees turn after the hero, and in the port, which placed
them by their own yaw, they went flat when walked round. `tools/level3d.py`
builds each as a node of its own (`bNNN`), its vertices scaled about its
place and not turned, and `godot/props.gd` turns it to the camera's yaw. Its
light is the class's own matrix, not turned (`matrix_from_angles(0, 0, 0)`,
"An object's light"), on the model's raw normal, so the colour does not
change as it turns to the eye; `walk.gd` works it out at the draw.

### The compass: a model drawn flat

The ball with the N in the top-right corner is `model_table[0]` -- `FDAT.T`
entry 97 block 9, which is block 10's shape with one model in it: 26 vertices
and 32 faces, 2048 across, the letters W S N E round its equator on page 0x19
-- drawn by `draw_model_cell_lit` (`0x8003c35c`) from `compass_models`
(`0x80081c20`), two 0x24-byte records whose +0 `render_frame` sets from the
bits of `compass_style` (`0x801b25de`, 2 for a new character):

```
+2    class   0x30            +4 model   0
+8    scale   0x40 or 0x55 over 4096, all three axes
+0x10 place   (290, 32, 50)
+0x18 angles  the view pitch, the ball's own yaw, 0
```

The matrix is the library's `RotMatrix` (`0x80076168`), Rx(pitch) Ry(yaw)
Rz(0) with the textbook Ry -- not `rot_matrix_y`'s -- off its own table at
`0x800962e0`, a (sin, cos) pair a word, which differs from the quarter wave
`game_sin` reads on 3 888 of 4 096 angles by a unit or two (it repeats 0 at
2047 and 2048). The class's light direction matrix is turned by it, L R, so the
light stays put on the screen while the ball turns; then the matrix is scaled
and the model goes through **MVMVA alone**: x and y of R v + place are the
screen position, z >> 2 the depth -- no perspective. The z itself goes where
the other drawers leave a vertex's fog (`+6`), and `model_prims` takes the first
corner's for the whole of a shaded face (`0x800362f0`): the ball is some 50 /
4096 of the way to black. The pitch goes in as the sum
stands (`0x801b2608`): 0xffd, the pitch's own twelve bits, or 0xffba once a nod
or a tilt is on it, and the table answers the two halves of a turn a unit
apart. `model_prims` drops a
face whose NCLIP over its first three points is not positive, and every face
is semi-transparent (modes 0x36 and 0x3e): the texels with STP mix half and
half with the wall behind and the letter's do not, which is why the N reads.

A quad reaches the GPU as the record's four corners in order -- the arm for
mode 0x3c (`0x80036384`) reads the vertex indices at +0x16, +0x1a, +0x1e and
+0x22 of the primitive, its header word included, and stores the points as
XY0 to XY3 (`0x8003645c` to `0x80036480`) -- and the GPU draws a quad as two
triangles, corners 0 1 2 and 1 2 3, whichever way each turns (psx-spx, "GPU
Render Polygon Commands"). NCLIP has looked at 0 1 2 alone, so at the ball's
rim a quad seen edge on is drawn even when the whole-pixel arithmetic has bent
or crossed it. Over every pitch the port allows and every yaw as RotMatrix
reads one, 1401 by 8192 pairs, 91 510 560 quads pass NCLIP and 452 840 of them
have their corners crossed, in 3.84 % of the pairs (`python3 tools/compass.py
--quads`). The port drew a quad as the polygon 0 1 3 2 for Godot to
triangulate, which refused a crossed one ("Invalid polygon data,
triangulation failed", and the face missing) and split 874 938 others -- none
convex: 403 860 concave, 471 078 with three corners in a line -- along 0-3
where the GPU splits along 1-2. `godot/compass.gd` hands over the GPU's two
triangles now: headless Godot 4.7.2 over 4495 of the pairs refused 2368 quads
before, as many as `--quads`'s transcription of its ear clipping predicts,
and none after.

The yaw lags. `render_frame` (`0x80042448`) runs a spring each frame, its
velocity the word at $gp+0xd8: the signed difference to the view yaw
(`0x80016a98`) is added to the velocity, the velocity loses an eighth --
`(v + 7) >> 3` or `(v - 7) >> 3` by its sign -- and the yaw moves by
`v >> 6`, into both records with the view pitch. So the N swings round after a
turn, overshoots and settles. `tools/compass.py --check` holds the switches,
the pitch and the twin yaws on 105 of 105 fields over 21 snapshots; a render
from `a1`'s state with the snapshot's own yaw lays the N where the game's
screenshot has it. `godot/compass.gd` draws it that way, spring and all. The spring behind
the view (`0x80042448`) is held to the game's own stretch too
(`tools/routines.py compass_cases`): the style, the velocity at `$gp+0xd8`,
the ball's yaw and the view's strewn, **300 of 300** (`compass.gd
spring`); the eighth taken off without its rounding fails 117. The view it
follows is the view's own yaw and pitch (`0x801aec5e`, `0x801aec5c`): the
facing and the pitch with the knock-back's and a scene's tilts and the nod,
which the port's compass took the bare facing and pitch for until
2026-12-25.

### What the camera sees

`0x80035394`, the graphics set-up `game_main` runs once, calls
`SetGeomOffset(160, 120)` and `SetGeomScreen(200)` -- `ctc2 $t4, H` with 0xc8 at
`0x800353f8`, again at `0x800354d4`, and `sub_8004290c` asks for 200 too -- on a
320x240 screen. So the vertical field of view is `2 * atan(120 / 200)`, **61.93
degrees**, and the horizontal 77.3 at 4:3. The port's camera had Godot's default
of 75 vertical and showed more above and below than the game; it has 61.93 now,
and a render from the `b` snapshot's pose lays the water, the wall and the herb
on the same rows as the game's own screenshot. The eye is `player Y + EYE_HEIGHT`,
0x640 above the feet, formed in `plane_depth_check` -- the port's 1.6 was already
that.

How often a frame overruns is a question for a recording, and a cheap one:
`emu/bp16.lua` logs `vblank_count` beside each frame as `vb=`, and
`tools/replay.py` counts the blanks between consecutive frames.

## 5. Live RAM

Found by diffing snapshots taken around a pickup, then pinned down against
`GAME.EXE`. The object and type tables are at fixed addresses — the same in
every snapshot we hold, and formed from constants in the code rather than
allocated — so nothing here depends on the session.

| Address | Contents |
| --- | --- |
| `0x80011000` | whichever of `OPEN.EXE` / `GAME.EXE` / `END.EXE` is resident |
| `0x8009c800` | end of `GAME.EXE` text; anything below is code |
| `0x800c85e8` | **inventory**, one byte per item id (id 104 went 2 → 3 on pickup) |
| `0x80116e14`–`0x8011ffff` | geometry cache, rewritten when the camera moves |
| `0x80120000`–`0x8014ffff` | GPU packet buffers, rewritten every frame |
| `0x801d11ac` | the level's tile-shape block as it came off the disc — staging, nothing points at it |
| `0x801e4464` | the **working copy** of that block, which is what `0x8003260c` reads |
| `0x8018fb3c` | **object type table**, 332 entries of 24 bytes (see below) |
| `0x80191a5c` | **object table**, `0x44` per record — a fixed address, not per-session |
| `0x801aec4c` | **player position** `s32 X, Y, Z`, mirrored at `0x801b0a10` |
| `0x801b24e0` | **player stat block** — see §5.1 |
| `0x8018fad9` | **current level index** — see below |

### Object table

A fixed array of **396 records** of 68 bytes (`0x44`), `0x80191a5c` to
`0x8019838c`.

**Free slots sit among the live ones, not after them.** Reading the table by
walking until the records stop parsing was wrong, and wrong in a way that hid
itself: level 0 happens to fill its first 158 slots contiguously, so the walk
looked right there, while level 4 frees its third slot and the walk stopped
dead at two records out of 209. Everything the notes below once said about
level 4 rested on those two. A removed object keeps its slot and gets id `0xff`
— literally what the pickup handler writes — so the array has to be read by
index and filtered, which `objects.slots()` now does.

| Level | Live records | Seen before the fix |
| --- | --- | --- |
| 0 | 346 | 158 |
| 4 | 209 | 2 |

**The record boundary was four bytes out for a while.** The table was first
found by diffing snapshots, which fixes the stride but not the phase, and the
phase was guessed wrong. The game's own code settles it: the routine at
`0x8005db40` allocates a record and initialises it field by field, and the
routine at `0x8005dd10` forms the array address as `0x8018fb3c + 0x1f20`, which
is `0x80191a5c` — exactly four bytes below where the diff put the first record.
Every offset below is now one the game itself uses.

| Offset | Type | Meaning | How established |
| --- | --- | --- | --- |
| +0x00 | u8 | visible / flags | spawner writes `2` |
| +0x04 | u8 | `0xff` on a fresh record | spawner |
| +0x06 | u16 | **object type id**; `0xffff` when the slot is free | read and written all over |
| +0x08 | u16 | interaction state | the use handler tests and sets it |
| +0x14,+0x18,+0x1c | s32 | world X, Y, Z | spawner copies the player position from `0x801b25f0` into +0x14..+0x20 |
| +0x24,+0x26,+0x28 | s16 | rotation | spawner zeroes all three |
| +0x2c,+0x2e,+0x30 | s16 | **scale**, `0x1000` = 1.0 | the equal triple we saw; `0x1fe0` on monsters is ×1.98 |
| +0x36 | s16 | velocity, for whatever moves | `0x8004b288` adds it to X and accelerates it by 20 |
| +0x38 | u8 | `0xff` on spawn; the use handler acts only on `0xff` | `0x8005dc70`, `0x8005e704` |
| +0x3a | u16 | **gold**, class `0x20` only | `0x8005dcc0`: `gold += this` |
| +0x3b | u8 | index of another object | `0x8005dd24`, scaled by `0x44` |
| +0x3e | u8 | `0` makes the handler skip the object | `0x8005e594`; level data leaves `0xff` |
| +0x3c | u16 | allocation sequence number | `find_free_slot` evicts the lowest when nothing is free |
| +0x40 | u16 | index of another object | `0x8005dd0c`, scaled by `0x44` |

**A slot is free when the `u16` at `+0x06` is `0x00ff`.** `find_free_slot`
(`0x80046034`) scans for that, and failing it evicts whichever record carries
the smallest `+0x3c`. Five routines allocate through it, among them
`spawn_object` and `spawn_gold`.

Nothing lies there from one level to the next. `level_load` writes `+0x04`
`0xff` over the 396 slots as it begins (`0x80018400`) and, as it stands the
new level up, `+0x06` `0xff` over all 396 as well (`0x80018694`) -- its own
run whole, from one level into another with things in slots 350, 353 and 390,
leaves the three free (2026-12-26).

Everything from +0x38 up is a **union the class byte selects between**, so no
single name fits a field across all types. Trees keep round numbers 120–230 in
+0x38 where a chest keeps `0xff`; doors keep their own cell in +0x39/+0x3a
where a coin pile keeps its value.

### Three machines of the same shape, and what they add up to

The game dispatches on a byte three times, and all three are built the same
way — a routine that switches on one byte through a big table, most of whose
arms are the same target:

| | switches on | arms | shared | what the shared one is |
| --- | --- | --- | --- | --- |
| `object_interpreter` | `record[+4]` of 396 objects | 236 | 191 | **a call through `level_hooks`** |
| `actor_tick` | `actor[+0xe]` of 199 creatures | 241 | 209 | **a call through `level_hooks`** |
| `player_action` | its own argument | 77 | 35 | the routine's own epilogue |

Two of the three **hand an opcode they do not know to the level's own code**:
`object_interpreter` through `level_hooks + 0x24` (entry 9), `actor_tick`
through `level_hooks + 0x44` (entry 17), and `actor_behaviour` asks entry 16
(`+0x40`) what such a creature's record scores. That is the game's extension
point: a level can give a creature or an object behaviour the executable has
never heard of. *Withdrawn:* this paragraph had both machines going through
`+0x24`, "the same entry of the same structure"; `actor_tick`'s is
`lw $v0, 0x44($v0)` at `0x80052c04`. Entries 16 and 17 are `jr $ra` on every
level but 25 and 27, which give opcode 0x85 its own code -- the only
creatures that use it (3 records, on levels 24, 25 and 27). The player's machine has no such escape — the
opcodes it does not know do nothing.

And the three join up. `player_turn` reads the button edges and calls
`player_action`; its arms call **`effect_spawn`**, which takes a slot from the
128 at `effect_slots` and writes the kind byte; `effect_driver` ticks that slot
once a frame through **`effect_tick`**, whose own 130-arm switch is on the same
kind byte; and `render_walk`'s third loop draws it. So

```
a button  ->  player_action (77)  ->  effect_spawn  ->  a slot
          ->  effect_tick (130)   ->  render_walk    ->  the screen
```

is the whole of attacking and casting, and `cast_spell` and `spell_begin` are
the two halves of paying for the second — one checks `spell_table[n] + 0x16`
and the other subtracts it.

### The type row, and the 49 types that are places rather than things

Each of the 300 rows is 24 bytes and this much of it is read:

| | |
| --- | --- |
| +0 | the behaviour opcode, and the render class — **the same byte** |
| +1, +2 | `0x00` and `0xff` on all 300 |
| +3 | copied into the live record's `+3` by `load_object_placement` |
| +6 | `u16`, a size: 800, 900, 1000, 1200, 1350, 1400, 1500, 2000 — the shapes the player's own radius (800) and body height (1700) come in |
| +8 | `u16`, a second size |
| +0xa | copied into the live record's `+0x6a` |
| +0x17 | the byte `object_set_present` puts back into the cell when the object goes |

**49 of the 300 types have nothing at all after +3**, and every one of them
carries an opcode from the trigger range — `0x1f`, `0x5f`, `0xe0`–`0xea`,
`0xf0`, `0xf2`, or `0xff` which is "skip". Types **264 to 297 are almost all of
them**, in runs: 264–266 on `0xf0`, 267–279 on `0xf2`, then one type per opcode
from `0xe0` up. A type with no size, no second size and nothing to copy is not
a thing. **It is a place** — a volume that does something when the player walks
into it.

### Why 707 objects have no model, and it is mostly on purpose

The queue's fourth item was "the 53 objects with no model, `MO.T` type 287
among them". Across the whole game it is 707 of 4838 placed objects, and
`python3 tools/objops.py --types` accounts for 696 of them:

| | |
| --- | --- |
| 578 | a **marker** — the type row is empty past +3 |
| 76 | type 299, the volume that says an inscription can be read here |
| 42 | a class that means **never drawn**, `0xe5` or `0xe9` |
| 1 | past the end of the type table, type 300 or above |
| **10** | **still unexplained** — all of them type 298, opcode `0x15` |

Type 287, the one the queue named, is a marker: 136 placed across 13 levels,
`0xe6`, and an empty row. It has no model because it is not meant to have one.

### What the opcodes are, from a session that ran them

`emu/bp20.lua` recorded a player opening a door, taking things out of chests,
picking up herbs and getting killed. **13 of the 44 targets ran**, and every
one of them ran on exactly the opcode the table says, which is the instrument
checking out. What they ran on:

| opcode | types it ran on | what those are |
| --- | --- | --- |
| `0x01` | 177, 178 | the **doors** — section 5 had 175–178 as doors from the parameter block |
| `0x03` | 171 | |
| `0x06` | 152, 154 | |
| `0x07` | 159 | the **open chest**; `0xe5` is 158, the closed one, and it does nothing |
| `0x09` | 183, 186, 190, 192, 196, 212 | |
| `0x51` | 219 | |
| `0x54` | 224 | |
| `0x62` | 149 | a **spawned pickup**, in slot 350 — past the 350 placement records — following the floor; taking it was followed by `give_item` |
| `0xe0` `0xe1` `0xe3` `0xe6` | 280, 284, 282, 287 | markers, all four |

The items the session produced name themselves against `tools/itemtext.py`:
`give_item(104)` twice is *"this herb will heal the wounded body"*,
`give_item(109)` is *"the stone which contains the moon's magical power"*,
`give_item(141)` is *"the key for the pedestals built upon the defence walls"*
and `give_item(34)` is a helmet — which is what the player said they picked up,
in that order. **After every `give_item` the game asks `has_item(0)` and
`has_item(133)`**, the first sword and the key of Ichrius.

Two corrections the same log forced: `use_item`'s `a0` is a **pointer** —
`2149262832`, which is `0x801b25f0`, `player_pos` (both callers pass it; it
was once misconverted to `0x80195ff0`, inside `object_table`) — and not an
item id, and
`script_interpreter` is given an **actor** record, `0x80185da8` and
`0x80186d10` being slots 0 and 58 of `actor_table`.

### The object interpreter, and where its table does not come from

`object_interpreter` (`0x80047010`) is the third call in every frame. It walks
all 396 slots of `object_table`, publishes the record at `0x80198394` and its
type's 24-byte row at `0x80198390` so the handlers need no arguments, skips a
record whose `+4` is `0xff`, and switches on that byte through the 236-arm
table at `0x8001209c`. **Byte `+4` is the behaviour opcode**, and it is the
same class byte `render_walk` draws on — the two dispatches that looked like
separate ideas are one number.

236 opcodes, 44 arms, 191 opcodes sharing the tail. [OBJECTS.md](OBJECTS.md)
has every arm with what it calls and touches, generated by
`tools/objops.py`; the groups read as doors that shove the player, teleports,
the stairs between levels, things that come and go, and things that follow the
floor.

**`object_type_table` is `FDAT.T` entry 97 at offset 4.** The entry opens with
a length word of **7200 = 300 × 24** and the table follows it, and all **300 of
300 rows are byte for byte what a level-0 snapshot holds** — so it is loaded
whole, and it is the same on every level. Nothing about it is per-level, which
is what an earlier paragraph here assumed and why the port was borrowing the
class bytes from a snapshot. It no longer is.

**300 is where `model_of_type` changes its mind too.** Below that type the
model is `type + 0x100`; from 300 up the level is added — and from 300 up there
is no row in this table either. The two are the same boundary seen from either
side, and either on its own reads like a coincidence. **1424 of the game's
4838 placed objects are past it** and therefore have no class byte and no
behaviour opcode at all.

The census over every level, from the disc, is in [OBJECTS.md](OBJECTS.md). It
confirms the chest reading from the other direction: opcode `0xe5` is type 158
and `0x07` is types 159, 172 and 173, and `0x07`'s arm is one of the three that
calls `object_set_present` — which is what opening a chest *is*, since that
routine is the visible/not-visible switch.

### Object type table, `0x8018fb3c`

24 bytes per type, ending exactly where the object array begins, so it holds
`0x1f20 / 24` = **332 types** — one more than the highest id ever seen (326).
Byte +1 is the **class**, which is what the use handler dispatches on:

| Class | Count | What |
| --- | --- | --- |
| `0x00` | 189 | scenery, no pickup handler |
| `0x10`–`0x19` | 142 | interactables; `0x16` (28) covers chests, `0x17` (4) is consumables — ids 104, 105, 107, 127 |
| `0x20` | 1 | gold, and the only type in it is **149** |

This retires the old guess that the `u16` in the parameter block was a script
index. There is exactly one gold type, its record on level 0 carries `100` in
+0x3a, and the 100 gold coins that came out of it in play is that number. The
tombstone with `89` beside it was a coincidence: it is a different object, of a
class the pickup path never reaches.

**The type id indexes `MO.T`**: all 48 distinct ids in the sample have a model
there, while `ITEM.T` is missing 11 of them and `MOF.T` 4. `ITEM.T[id]`, when
present, is that type's description — which is why unique landmarks resolve
correctly and appear exactly once each (one *Statue of the Hero*, one *Royal
Emblem*, one *Rest in Peace*). Ids in the biography range resolve to names that
repeat implausibly often, so the two archives share numbering only in part.

### Byte +0 is the render class, and two values mean "never drawn"

Separate from the use class above. `render_walk` (`0x80040ae4`) dispatches on
the class byte the live record carries at `+0x04`, which is a copy of byte `+0`
of the type's record here — checked against fifteen types, all fifteen
matching. Two values jump straight to the loop tail:

| Class | Types on level 0 | What |
| --- | --- | --- |
| `0xe5` | 158 | a treasure chest **closed** |
| `0xe9` | 318 | — |

Type 158 and type 159 are the same chest closed and open. **19 cells across
the 28 levels hold both of them and not one cell holds either alone**, so they
are two states of one object and this byte is how the game shows one of them.
Drawing both, which `tools/level3d.py` did, is a chest open and closed at the
same time — reported by a player looking at the port.

What sets a live record's class is read now: `load_object_placement`'s
256-arm switch on the type's byte `+0`, which for most classes stores the
class itself as the opcode (below, "read whole"). The type table is off the
disc -- `FDAT.T` entry 97 and each level's own 32 rows -- so nothing here is
borrowed from a snapshot any more. What flips a chest from one state to the
other at run time is still the object interpreter's business.

### Type ids confirmed by experiment

Each was established by snapshotting either side of a deliberate action and
keeping the record nearest the player that changed.

| id | What it is | Evidence |
| --- | --- | --- |
| 104 | **Earth Herb** | inventory screen showed `EARTH HERB ×2`; slot 104 held 2 |
| 105 | **Antidote** | same screen showed `ANTIDOTE ×1`; slot 105 held 1 |
| 106 | **Chest** | opening it set `+0x38` from 0 to 255, 866 units from the player |
| 154 | revealed when the chest opens | changed alongside 106; the open chest shows an item inside |
| 175 | **Locked door with a keyhole** | reported from play; it is the object nearest the player at 3847 units on level 4, 8 instances |
| 177 | **Door** | opening it changed `+0x08`, `+0x0e`, `+0x0f`, `+0x27`, `+0x40`, 1354 units away |
| 257 | the keyhole that door 175 needs a green key for | reported from play; 7 instances against 8 doors, each sitting beside one — so the lock, not the key (*the key item itself is still unidentified*) |
| 192 | **Tombstone** | reported from play; may hold an item |
| 196 | **Chipped tombstone** | reported from play |
| 227 | **Save point** | reported from play |
| 283 | something animated | `+0x40`/`+0x41` tick on every instance in every pair of snapshots, so the *Varde* text at that index is a false match |
| 324 | **Tree** | reported from play; the *Two Headed Grave Pot* text at that index is another false match. No instance is class `0x20`, so a tree holds no gold. Its `+0x38` takes round values 120–230 in steps of 10, plausibly a height (*unverified*) |

Names confirmed this way are written with a trailing `!` in the tools; a name
merely taken from `ITEM.T` at the same index gets a `?`, because that archive
shares numbering with the object types only in part.

### `FDAT.T` entry `3n + 1` is a chain of six blocks

`level_load` walks it the way it walks entry 97: read a `u32` length, use the
bytes after it, step over both, read the next. Six blocks, at the same offsets
on every level:

| # | at | bytes | where it goes |
| --- | --- | --- | --- |
| 0 | 4 | 12992 | `entity_table`, 0xcb0 words — the 40 records and the blocks they point at |
| 1 | 13000 | 3200 | `actor_table_build` |
| 2 | 16204 | 768 | `0x8019175c` — **32 more rows of `object_type_table`** |
| 3 | 16976 | 8400 | `load_object_placement` |
| 4 | 25380 | 2048 | not read yet |
| 5 | 27432 | 640 | `0x801ba6fc` |

`0x8019175c` is `object_type_table + 7200`, which is 300 rows of 24 — so
block 2 is **types 300 to 331, and they belong to the level**.

**Withdrawn: "1424 placed objects have a type of 300 or above, which is where
the table stops, so they have no row and no opcode."** The table is 332 rows
in two pieces, and with the level's own 32 in place **every one of the 4838
placed objects in the game has a row**. Against a level-0 RAM snapshot the
whole table is **7968 of 7968 bytes**.

It also dissolves a coincidence this document recorded. `model_of_type` takes
an object's model as `type + 0x100` below 300 and adds the level from 300 up;
that was filed as "the same boundary seen from either side". It is one fact:
from 300 up the *row* is the level's own too, so the model has to be.

What found it was `emu/bp23.lua` logging the game colliding with types 301,
308, 314, 324, 325 and 326 — types that, by the old reading, did not exist.

### A door that swings: opcode 1

Class `0x01` -- 42 objects in the game, nine on level 0, types 177 and 178 there
-- is a door on a hinge. `load_object_placement` gives it opcode 1, keeps its yaw
twice (`+0x26`, and `+0x42` to come back to), sets `+0x40` to 999, and stamps its
closed state into the grid: `stamp_rect` copies `tr[+0xd]` x `tr[+0xe]` cells of
layer 1 from `(p[+0x13] + 1, p[+0x14])` to `(p[+0x11], p[+0x12])` -- the doorway's
collision shape becomes a wall. The door itself stops nothing as an object:
its type row has radius 0 and no rectangle bit.

**Opening.** USE runs `object_interact` (`0x8005e2d0`), which takes every
object `find_object` offers in front of the player -- for class 1 the player's
point moved `0x400` back along the door's own yaw, within the type's `+6` plus
`0x320` of the door, and the door within `0x200` of the facing. For a door whose
state `+8` is 0 it looks at the lock byte `+0x38`: `0xff` opens it (state 1), so
do `0xfd` and `0xfe` unless the type is `0xae`; `0xf0`, `0xf1`, `0xf2`, `0x96`,
`0x98` and `0x9a` are messages, and anything else is "locked". The loop does
not stop at the first door, which is how both leaves of a double door open.

**The swing** is `object_interpreter`'s arm for opcode 1 (`0x8004814c`), once a
frame:

```
state 1           state 2, counter 0, keep the facing
counter < 0x20    yaw += 0x20: a quarter turn in 32 frames. Under 0x15, if the
                  player stands in the swing, shove them 0x4c along it
  counter 0x18    stamp the open state -- the template at p[+0x13] + 0
  counter 0x1f    counter = 0x118: twenty frames of standing open
counter 0x12c     collide_query(the point 0x400 along the door, 0x5dc, 0xc0):
                  if player_in_range (0x80028e48) or a creature says the
                  doorway is taken, wait here; else stamp the template at
                  p[+0x13] + 2 and start back
counter < 0x14c   yaw -= 0x20
after             state 0, +1 = 0x80, +0xe = -0x32
```

**Checked against two snapshots, as end states.** `door1` and `door2` hold the
same door, slot 114 at (41,10), before and after the player pressed USE, from
the same spot. door1: state 0, counter `0x14d`, yaw 0, `+1` `0x80`, `+0xe` -50,
and shape 46 in both doorway cells -- one full cycle done. door2: state 2,
counter `0x121`, yaw `0x400`, `+1` `0x81`, `+0xe` 240, shape 64 in both -- open
and nine frames into the wait. The port, started from door1's player position
and facing, opens exactly that door, reaches shape 64 at counter `0x18` and
yaw `0x400` at `0x1f`, and -- once the player walks clear -- comes back to
state 0, counter `0x14d` and shape 46. Every field it keeps agrees with both
snapshots. **And a recording**: `emu/bp24.lua` stops at the arm's head each
frame, and caught two full cycles of that door -- the first waiting at `0x12c`
for 41 frames while the player stood in the doorway, the second walking clear.
`tools/doors.py`, the arm in Python, replays it locked: from each logged door
and the player position the arm saw (`object_interpreter` runs before
`player_controller`), one step, against the next line -- **226 of 226** steps
give the game's state, counter, yaw and the two doorway shapes, the wait
included. The two openings are `object_interact` on USE, not the arm. The
record's `+0xe` the log carries is the arm's other write: while the door is
drawn (+3 bit 0x80) it holds -0x30 or 0xf0 by which side of the door the player
is on, and `render_walk` hands it to `draw_model_plain`.

### A double door: opcodes 0x1b and 0

Opcodes `0x1b` (`0x80047858`) and `0` (`0x80047cbc`) are one arm written out
twice, and the arm is opcode 1's across a doorway three cells wide: 35 doors
on levels 8, 12, 19, 22, 23, 24 and 26. The loader stamps the shut template
3 by 2 (`stamp_rect`, `+0x3b` + 3, `+0x3c`, mask 0x2d) and marks the grid at
0xbb8. All 23 of `0x1b`'s have a **partner**, the object whose slot is the
u16 at `+0x3e`: opcode 0xff, of a type whose row has class 0xff, it does
nothing of itself and the door's arm swings it. None of 0's twelve has one.
Each is one leaf turned the other way round from the other:

```
                  own leaf   partner   the doorway's point   USE's point
opcode 0x1b       -0x20      +0x20     -0x700 along yaw0     +0x700 along the yaw
opcode 0          +0x20      -0x20     +0x700                -0x700
```

Frame by frame, on the state `+8` and the counter `+0x40`, as opcode 1's:

```
state 1            state 2, counter 0, the facing (0x801aec5e) into $gp+0x1c0
                   (0x1b) or $gp+0x1c4 (0), object_sound(row +0xf)
counter < 0x20     the leaves turn; +1 0x81. Under 0x15, and the kept facing
                   turned round within 0x384 of yaw0: the player shoved 0x4c
                   along yaw0 + 0x800 (speed -0x4c, strafe 0), if the partner
                   is within 0x400 of the kept facing or the door within 0x400
                   of the view (0x801b260a).
counter 0x18       stamp_rect the open template (+0x3b), 3 by 2, mask 0x2d
counter 0x1f       counter 0x118, +1 0x82 -- twenty frames of standing open
counter 0x12c      collide_query(the doorway's point, y, 0xbb8, +0xc, 0xc0):
                   anything there, stay; else the shut template and the sound
counter < 0x14c    the leaves turn back; +1 0x81
then               state 0, +1 0x80, +0xe -0x32
```

The loader leaves state 2 and counter 0x3e7, so the first frame goes straight
to the last line, and with a partner writes **class 0x24 into the partner's
type row** and its `+1` and `+0xe`. `+0xe` is the depth bias again: an object
with `+3` bit 7 has its bias follow the player, -0x30 or 0xf0 by which side
they stand, the partner the opposite way.

What USE does (`object_interact`, `.L18`, classes 0..2 and 0x1b): nothing but
at state 0; lock 0xff opens, 0xfd and 0xfe too but for type 0xae; 0xf1 and
0x98 "Sealed" (5), 0x96 and 0xf0 "Spell is Cast" (0x17), 0x9a and 0xf2 "Doesn't
Open" (0xf), anything else "Locked" (6). Eleven of opcode 0's twelve carry
lock 0x8c, the key to the castle prison (levels 12 and 22), and level 26's
slot 98 lock 0xf2, which the level's own `object_signal(0xf2)` turns.
Classes 3..5 are `.L17`: 0xff opens, anything else "Locked". **The port said
none of these** until now: a door that did not open was silent.

**Checked against the game's own** (`tools/doors.py double_game_check`):
every one of the 35 doors, four runs each, 130 frames, the game's own arms
over its level (`mipsrun.level_cpu`, `object_arm`) beside `double_step` from
the fresh load's first frame, USE at a random frame, the player in and about
the swing, turning at random, `+3`'s bit 7 at random and `collide_query`
scripted to hold the doorway: **18200 of 18200 frames**, the calls in order
(object_sound, collide_query with its arguments) and all of RAM but the
stack, the grid's stamps through the loader's `stamp_rect` among it. 1608
frames of those shove the player. A leaf, a point or a template broken on
purpose is caught.

**In the port**: `godot/doors.gd double_step` (the self-test 3960 of 3960
frames of `double_cycles`), each leaf a node of its own (`level3d.py`,
`dNNN`, the partner's row in its door's). The stamps change the shapes and
the fence only, and that is all the two templates differ in: their tiles are
the same. The door's row is a view of its record, `+1`, `+0xe` and the
partner's bytes among them (the port draws with a depth buffer, and reads
neither). Run headless on level 12: door 12 opens from
USE, both leaves a quarter turn apart and back, the doorway's shapes 59, 25,
19, 24, 58, 23 giving way to 2, 22, 1, 1, 0, 21 and back, holding while the
player stands in it; key door 115 says "Locked", and after key 0x8c opens.

### A door that lifts: opcodes 3, 4 and 5

Reported from play as walls that open when pressed, and that is what they are.
Classes `0x03`, `0x04` and `0x05` -- five on level 0, type `0xab` in slots 20,
51, 74, 86 and 123, one of `0x133` on level 8 -- get their class as the opcode,
`+1` = 0 and a scale of 0, and `load_object_placement` stamps two tables into
the grid with `stamp_table` at `sel` 0. Each names two cells, the door's own
and the one behind it (`(0, 0)` and `(0, -1)` turned by the yaw), and writes
layer 1 (the upper layer, since `b0` is 2):

| op | shape table | shut | open | tile table | shut | open |
|----|-------------|------|------|------------|------|------|
| 3  | `0x800828dc` | `0x81` | `0xb2` | `0x800828fc` | `0x7d` | `0xfc` |
| 4  | `0x800828dc` | `0x81` | `0xb2` | `0x8008291c` | `0x7f` | `0xfc` |
| 5  | `0x8008293c` | `0xc1` | `0xdf` | `0x8008295c` | `0x1a` | `0xfc` |

Tile `0x7d` is half a cell of wall, `0x40a` thick and two cells high, and the
cells either side of a level-0 door carry the same tile and shape: shut, the
door is a stretch of the wall, drawn by the grid, and its model is not drawn
at all. Tile `0xfc` is one `draw_terrain` skips: it calls `draw_tile` only
for a tile under `0xf0` (`0x8003c1b8`).

**Opening.** `object_interact` takes it through `find_object`'s plain test for
any class past 2 (`0x80045f30`): `in_range(the door, the player 0x1f4 up, the
type's +6 plus 0x320, the type's +8 as the door's top, 0x9c4 as the point's)`,
then the door within `0x200` of the facing -- type `0xab` has `+6` = `0x5dc`
and `+8` = `0xe00`. Its arm for classes 3 to 5 opens a door whose state is 0
and whose lock byte `+0x38` is `0xff` (state 1); any other lock is "locked".

**The lift** is one arm written out three times (`0x800470c4`, `0x80047290`,
`0x80047444`), each with its pair of tables:

```
state 1         counter 0: sound, the tile table at sel 1 -- the wall tile
                goes -- and the scale 0x1000, so the model is drawn instead;
                counter += 0x48; at 0xc18 the shape table at sel 1 (passable);
                from 0x1000 on, counter 0xfff and state 2
state 2..0x13   state += 1: eighteen frames standing open
state 0x14      collide_query(x, y, z, 0x700, 0xc80, 0xc0) clear: the shape
                table at sel 0 (solid), state 0x15, sound; else wait
state 0x15      counter -= 0x48; at 0 or under: the tile table at sel 0, the
                counter, the state and the scale 0
```

57 frames up, the doorway passable from the 43rd; eighteen standing; 57 down,
solid from the first. `collide_query` with 0xc0 asks `actor_in_range`
(`0x8004d838`: the first awake creature, but for model `0x6e`, in range at its
radius + `0x700`) and `player_in_range` (`0x700 + 0x320`, the body `0x6a4` as
its top), and only where the door's cell has an occupancy count -- which it
has whenever either answer could be yes, since the player marks every cell
within `0x320 + 0x800` of itself and a creature within its radius + `0x800`.

**The model moves by animation.** `render_walk` draws the record through
`draw_model_plain` (its `+3` is 3: neither `0x40` nor `8`) and hands it the
record's `+1` as the animation and the counter `+0xa` as the clock -- the
stack arguments `0x1c` and `0x20` of the call at `0x800414a4`, which the
routine passes on to `0x800431e8` exactly as it does a creature's. Model 299
(MO.T, type `0xab + 0x80`) has one animation, a single segment of `0x1000`
blending towards pose 0, which names vertices 0 to 11 -- the slab -- `0xf80`
higher and skips the frame. So the counter is how far up the slab is.

**In the port** (`godot/doors.gd`): the cells each door's tile table rewrites
are drawn off the grid like every cell (`godot/terrain.gd`, "The terrain, in the
port"); the model is `lNNN` in the objects, with the vertices unturned so
`godot/anim.gd` can pose them, shown while the scale is not 0; and the shapes
go into the collision cells. `tools/doors.py lift_step` is the arm in Python;
`godot/selftest.gd` holds the port to it (273 of 273 frames, a door let drop
at once and one held open).

**Checked against a recording.** `emu/bp27.lua` stops at the head of the arm
for every lift door not at rest and logs its state, counter and scale, the
player, and the tile and shape of its two cells; `tools/doors.py` replays it
locked, one step from each line against the next. Fifteen lifts over three
recordings, of doors 51 and 123: **3528 of 3528** steps -- the 57 frames up
with both stamps, the eighteen standing, the waits and the drops; one more
step shut the door and USE opened it again in the same frame. The later
recordings also stopped after each arm's `collide_query` and logged the mask
it returned: in **1078 of 1078** of those answers bit `0x80` is set exactly
when `player_in_range` -- the player within `0x700 + 0x320` of the door, the
body `0x6a4` as its top -- puts the player in reach. (A log holds several
sessions, each counting vertical blanks from its own start: its lines are
matched within their session.)

The other bit is the creatures': **544 frames** the game held the doorway on
bit `0x10`, alone or with the player's. `collide_query` writes
`actor_in_range`'s answer to `0x801e648c` and then, on its way to the
objects, **writes -1 over it** (`0x800340a8`), so whoever asks after it never
learns who -- so bp27 lists the awake creatures within `0x2000` of the door
with each answer, and `tools/doors.py` asks `actor_in_range`'s question of
them: in **457 of 457** answers that list them it finds one exactly when the
game's bit is set. Who: **two creatures of kind 4 (model 60)**, the one of
slot 15 that lives a few cells behind door 51 (404 frames between them; 174
of them it) and the one of slot 7 behind door 123 (230). They hold the door
open while they stand in its doorway's reach -- `0x700` past their radius of
300, their 1812 of height against the door's `0xc80` -- the player anywhere.
The 35 frames of the first recording, which logged no answers, are counted
apart.

### A gate: opcode 2

Class `0x02` -- 128 objects in the game, ten of them level 4's walls of
types `0xaf` (model 303) and `0xb0` (304) -- gets opcode 2 and `+1` = 0;
`load_object_placement` stamps its doorway **shut** with `stamp_rect` from the
record's templates and marks the cells within `0x1130` as occupied. The
templates are three blocks of layer-1 cells side by side, `type[+0xd]` wide
and `type[+0xe]` deep, from `(p[+0x13], p[+0x14])` -- the tail's `+3` and
`+4`: the first **open**, the next **moving**, the third **shut**. The
doorway is `(p[+0x11], p[+0x12])`, turned by the yaw as a swinging door's.
Level 4's are 3 by 2 at x 0..8 and 9..17 of z 78..79. With the mask `0x2d`
the tile, the rotation, the shape and bit `0x40` of `+9` are copied; the
tiles are the same in all three, the shapes are not (26..28 open, 98..100
moving and shut) -- and bit `0x40`, **the fence**, is in the open template
alone: an open gate is a wall to the creatures (`collide_query`'s flag 2 in
their `0x93`), not to the player.

**The arm** (`0x800475f8`) is the lift's rise with `stamp_rect` for the
tables:

```
state 0         +3 |= 2; a lock (+0x38) that is odd and in 0x96..0xc6
                ((lock + 0x6a) & 0xff < 0x31) starts it: state 1
state 1         counter 0: +3 &= ~2, the "moving" template, sound;
                counter += 0x48; at 0xc18 the "open" template;
                from 0x1000 on, counter 0xfff and state 2
state 2..0x13   state += 1: eighteen frames standing open
state 0x14      the lock as in state 0: open for good. Else
                collide_query(x, y, z, 0x1130, 0xc80, 0xc0) clear: state
                0x15, the "moving" template, sound
state 0x15      counter -= 0x48; at 0 or under: counter and state 0, the
                "shut" template
```

`+3`'s bit 2, while it rests, makes `render_walk` ask `view_bits_around`
the cell (the type's `+0xc`) rather than `view_bits_at` it -- the shut gate is
drawn when the cells beside it are seen. The model moves as a lift door's:
`draw_model_plain` with `+1` (0) as the animation and the counter as its
clock -- model 303 lifts by `0xa00` from 0 to `0xfff`.

**Opening.** `find_object` takes class 2 through its plain test
(`0x80045f30`, as the lifts), and `object_interact`'s arm for classes 0 to 2
opens a gate whose state is 0 and whose lock is `0xff` -- or `0xfd` or `0xfe`,
unless the type is `0xae`. Level 4's locks: `0xff` on gates 96, 113 and 117,
which USE opens; `0xfc` on 51, 75, 91, 92, 115 and 120, which the pedestals
open (opcode `0x18`: each ORs its mask into its gate's lock once the key
stands on it, and one bit is enough for types `0xaf` and `0xb0`); `0xf0` on
74.

**In the port** (`godot/doors.gd` `gate_step`, `_gate_clear`, `_draw_gate`):
the model is `lNNN` in the objects, built by `tools/level3d.py build_lifts`
with the lifts, and the stamps go into the collision cells and the fence
(`_stamp`, the swinging doors' too). `tools/doors.py gate_step` is the arm in
Python, and `godot/selftest.gd` holds the port to it over three runs -- a gate
let drop at once, one held nine frames (lock `0xfe`), one that opened itself
(`0x97`) and stays: 360 of 360 frames.

**Checked against the game's own code.** `tools/mipsrun.py` runs the arm
itself over `silv1`'s RAM, a frame at a time, with `collide_query` answering
from a script (its arguments kept): gates 96, 113 (a quarter turn, type
`0xb0`) and 91 (a half) opened by USE and held 0, 6 and 3 frames, and gate 51
with its lock set to `0x97` -- **520 of 520** frames are `gate_step`'s, state,
counter and the doorway's shapes and fence as the game's `stamp_rect` left
them in its grid, and **12 of 12** doorway tests ask
`collide_query(the gate, 0x1130, 0xc80, 0xc0)` (`tools/doors.py
gate_game_check`). Left for a recording: who holds a doorway in play -- in
`silv1` a creature of model 53 within its radius plus `0x1130` of gate 96
would -- and the sound; a bp27 session on level 4 opening gate 96 (cell
(38,23)) would show both.

### A hidden wall: opcode 0x54

Class `0x54` -- seven in the game, one on level 0, slot 323 in cell (7,2) --
is a piece of wall that goes when the player comes near it from one side.
`load_object_placement` keeps the record's `+0` at `+0x40`, sets `+0` to 2,
zeroes the scale and lays its table down at `sel` 0 with `stamp_table`: the
table at `0x8008288c + 40 * (2 * type[+0xe] + (p[+0x16] & 1))`, three cells
(its own and one either side along the yaw), each entry's first half a wall
tile and a solid shape, its second the tile `0xfc` and a passable one. The
arm (`0x80048ecc`):

```
state 0       the player in player_in_rect(p[+0x11] - (p[+0x13] - 1) / 2,
              p[+0x12] - (p[+0x14] - 1) / 2, p[+0x13], p[+0x14],
              -(p[+0x15] << 7)) -- or the lock (+0x38) 0xff: the table at
              sel 1 with the flag 0x80, state 1, the scale 0x1000
state 1       the counter += 0x100; at 0x400: with p[+0x16] & 2 state 0x63
              and the lock 0xff, else state 2
2..0x1f       state += 1
state 0x20    the counter += 0x80; at 0xfff the counter, +1 and the state
              0, the table at sel 0 with the flag 0, the scale 0
state 0x63    nothing
```

The model is drawn while the scale is not 0, the counter its clock, as a lift
door's. Level 0's: the strip of cells x 5, z 0..2 at the height -8832, two
cells west of the wall; tiles 35 and 125 give way to `0xfc`, shapes 76 and 77
to 78 and 79, and with `p[+0x16]` `0xff` it stays open. The flag is the cell
byte's bit 7 (`+4`, `+9`), which the drawing reads, not the collision.

**Checked against the game's own code**: `tools/mipsrun.py` runs the arm over
`a1`'s RAM with the player put into the strip on the third frame -- and again
with `p[+0x16]`'s bit 2 cleared and the player gone on the fifth -- beside
`tools/doors.py wall_step` and the loader's `stamp_table`: **140 of 140**
frames, the state, counter, scale, `+1` and the three cells' tile, shape and
`+9`. **In the port** it is a lift door with one table (`godot/doors.gd`
`wall_step`): its cells are a node of their own, `t323`, its model `l323`.

### Levers: opcode 0x53, and what they move

Twenty-four objects of opcode `0x53` (`0x80048c7c`) on levels 5, 10, 12, 13, 15
and 18, each a clock `+0xa` and an id it hands `object_signal`. The loader
leaves **state 9**, not 0 (`tools/objload.py` had it as 0): its one frame stands
a lever of `+0x38` 3 at the clock's end, which is also how one pulled on an
earlier visit comes back pulled, since level_state_write keeps a `+0x38` of 2
or more and nothing else of it. `+0x38` 2 and 3 are the two ways it stands,
turned over at each use; 0 and 1 go once and end in 0x63. `+0x39` is the id,
the u16 at `+0x3a` the clock's step (0xffff: 0x100), `+0x3c` 1 signals as it
starts and anything else as it ends.

```
state 1   the sound (unless the type's +0xf is 0xf); +0x3c 1: object_signal.
          +0x38 2: 3, state 2.  3: 2, state 3.  0, 1: state 2
state 2   the clock up by the step; a +0xf of 0xf sounds as it passes 0x400;
          from 0x1000, 0xfff and the end
state 3   the clock down; a +0xf of 0xf sounds as it passes 0xc00; at 0 or
          under, 0 and the end
the end   +0x3c not 1: object_signal.  +0x38 1: the sound, state 4.  0: state
          0x63.  2, 3: state 0
state 4   the clock down; at 0 or under, state 0x63
state 9   +0x38 3: the clock 0xfff.  State 0
```

USE (`object_interact`, `.L14`) sets state 1 at state 0 with `+0x3e` not 0 and
`+0x3d` 0xff. A `+0x3d` of anything else asks that thing: level 5's seven name
Varde's key, 0x66, and its entry 2 works them. On level 13 the sound is the
type's `+0xf` plus 0x1f0. What each signal reaches (`python3 tools/levers.py`):

```
level  5   seven levers (Varde's key), two trees each, but for slot 7's one
level 10   two levers, both 0x98: gate 85's lock turned over (odd opens)
level 13   three levers: four slabs
levels 12, 15, 18   the traps of opcode 0x51; 18's two 0x55s
```

**Opcode `0x56`**, level 5's seventeen, are great trunks with their roots
spread, 0xaab high (by the model: nobody has looked yet). Each carries a scale
(`+0x2c`, `+0x2e`, `+0x30`), and its type's row has `+3` bit 0x10 and radius
0x700, so object_collide stops the player at 0x700 by `+0x38` / 128. Thirteen
have an id, six pairs and one alone: object_signal of the `+0x3a` turns `+0x39`
between 0 and 0xff, one of a pair stands and the other does not, and a lever
swaps them -- the way through the wood moves. Four have no id and just stand.

```
state 0   +0x39 0: state 2, the scale 0, +0x38 0, +0 0 -- gone at once
          else: the scale 0x1000, +0x38 0x80, +0 2, state 1
state 1   +0x39 0: state 2
state 2   the scale down 0x80; at 0 or under, 0, +0x38 0, +0 0, and with
          +0x39 0xff state 3. Otherwise it stays here for good
state 3   +0 2, the scale up 0x100; from 0x1000, 0x1000, +0x38 0x80, state 0
```

So one going takes 32 frames and keeps its circle to the end, and one coming
takes 16 and has none until it is whole. **The placement's scale does not
stand**: those four are placed at 0x1fe0, and the first frame's arm makes them
0x1000; the port drew them double until now. Level 5's conversation and its
entry 5 (flag 0x1e) put an end to all seventeen, opcode 0xff.

**Opcode `0x58`** (`0x8004ab40`), level 13's four slabs, four cells long.
object_signal of `+0x39` gives state 1 and turns `+0x38` between 0 and 1. The
loader leaves state 1 and `+0x38` 1, so they come up as the level comes in.

```
state 1   +0x38 0: state 2, 1: state 3, either with sound 0x14; and
          stamp_rect(the template at +0x3c + +0x3e, +0x3d, to +0x3a, +0x3b,
          +0x3e by +0x3f, the yaw, 0x2d), whichever it is
state 2   the clock down 0x40; at 0 or under, 0, state 0x63 and the template
          at +0x3c laid
state 3   the clock up 0x40; from 0x1000, 0xfff and state 0x63
```

**Checked against the game's own** (`tools/levers.py --check`): every lever,
tree and slab of the six levels, 45 in all, each arm a frame in slot order over
`mipsrun.level_cpu` from the loader's states, the levers worked at random and
their `+0x38`, `+0x3c` and step at random, object_sound and stamp_rect logged,
`object_signal` the game's own: **7200 of 7200 frames**, the calls in order and
all of RAM but the stack. Models broken on purpose are caught, the sound on
level 13 among them, which a machine still saying level 0 did not ask until
`current_level` was put in it.

**In the port**: `godot/levers.gd`, the three arms over the same addresses
(the self-test, `levers`), `loot.gd _levers` running them while any has work to
do -- `busy`, which the check holds to: a frame it calls idle changes nothing --
and `_lever_use` for USE. Each is a node of its own, `lNNN`, a lever and a slab
at their clock (the animation `+1` names, as a lift door's), a tree at its
scale with `collision.gd object_moved` keeping object_collide's circle with it.
`object_signal` reaches what the port keeps; 0x55, 0x59 and 0x5a are not in the
port, so levers 13 and 62 of level 18 move and do nothing yet. Run
headless: level 5, Varde's key at lever 3 -- tree 11 goes and tree 14 comes,
its circle off and on, and both as they were on coming back; level 10, lever
82 -- the lock 0x98 to 0x99 and gate 85 rises; level 13, lever 25 -- slab 19 down
and the cells at (13, 46) from 1, 11, 11, 26 to 0, 10, 10, 25; level 5's arm 0
and its entry 5 -- all seventeen gone, drawn and solid.

### The traps: opcodes 0x51 and 0x52

Ninety-four objects with one idea: a model that moves by its clock `+0xa`, and
vertices of it that strike what stands at them. `tools/traps.py` lists them.

**Opcode `0x51`** (`0x80049188`), 73 objects: 6 on level 12, 7 on 15, 31 on 18
that run from the moment the level comes in (`+0x3b` 0xff), and 29 of type 219
on levels 0 and 18 that never do (`+0x3b` 0xfe, taken away by the loader).
`+0x3a` is the clock's step in fours, `+0x39` the percentage handed to the hit,
and `+0x38` 0xff its going: object_signal of `+0x3d` turns that between 0 and
0xff, which is what the levers of levels 12, 15 and 18 do. Any other `+0x3b`
would be a rectangle from its own cell, `+0x3b` by `+0x3c`; none is placed.

```
state 0   +0x38 0: state 2, +1 1, the clock 0.  +0x3b 0xfe: nothing.  The
          rectangle answering, or 0xff: state 1, +1 0, the clock and +0x40 0,
          the sound (+0x16 of the row plus 0x1f0; 0xff: 0x1e)
state 1   a rectangle's at clock 0: object_set_present(1, row +0x17), sound
          0x1e. +0x38 0 with less than a step left: state 2, +1 1, the clock
          0. The clock on by the step; from 0xfff a rectangle's ends -- clock
          and state 0, object_set_present(0) -- and a free one goes round with
          the sound, & 0xfff. A free one sounds again as it passes 0x800.
          Then the strike
state 2   +1 1: the clock on 0x40; from 0xfff, 0xfff, and with +0x38 0xff
          state 3. The strike
state 3   the clock back 0x40; under 0, 0 and state 0. The strike
```

So a lever stops a trap at the end of its swing, and animation 1 carries it
to rest, still striking; pulled again it runs animation 1 back and swings on.

**Opcode `0x52`** (`0x80049888`), 21 objects on levels 15 and 18, comes out of
the floor. `+0x3b`, `+0x3c`, `+0x3d` by `+0x3e` is a rectangle given outright;
the player in it starts state 1. A `+0x3d` not 0xff means it comes and goes:
object_set_present(1) at clock 0, and at the clock's end (0) back to state 0.
Its sound is the row's own, 0x1e sounds as the clock passes 0x5dc, it strikes
with one vertex, the row's u16 at `+0xc`, and states 2 and 3 strike nothing.
Its object_signal id is `+0x3f`, and none is placed with one.

**The strike.** The point is `object_vertex_point` (`0x80046760`):
`model_vertex` of the model at `+1` and the clock, each axis by the scale,
turned by the angles with the yaw a half turn on, from its place.
`collide_query(point, row +0xe, row +0x10, 0x90)` asks the creatures and the
player; 0x51 asks of the row's two bytes at `+0xc` and `+0xd`, in turn, and
stops at the first met. Anything there and `+0x40` clear: `+0x40` 1 and
`actor_attack_player(mask, 0x80, 0, 0x1388, 5, +0x39, row +0x12..+0x15, 0, 0,
0, 0, 0, the point)` -- three attacks, `+0x15` the effect (0x40, the hard push, on
every trap, and 0x43, with poison, on two of level 18's), and five attacks of 0.
Nothing there: `+0x40` 0. So it strikes once a meeting,
and the mask goes whole: a creature and the player at once, 0x90, strike
neither. The flags 0x80 give the player no experience of what a trap kills.

`object_set_present` (`0x80044b40`) writes 0xfc into the object's own cell's tile
and scale 0x1000, or the row's `+0x17` and scale 0: a trap that comes and goes
is the floor's tile until it comes. Its remove path asks
`objects_forced_present` (`0x801b2574`), and that is only ever cleared
(`player_restore`) or read back from a save, so it is always 0.

An animation past the model's: a turned lock means `+1` 1, and types 219 and 221
have one animation. None of theirs has an id, so it cannot happen.

**Checked against the game's own** (`tools/traps.py --check`): every trap of the
four levels, its own arm a frame in slot order over `mipsrun.level_cpu`, the
models off the disc put in the machine's RAM so that the game's own
`object_vertex_point` and `model_vertex` run; locks turned as object_signal
turns them, the player moved in and out of the rectangles, `collide_query`
answered at random: **3600 of 3600 frames**, the calls in order -- so the
points, in collide_query's arguments and actor_attack_player's -- and all of
RAM but the stack. Seven models broken on purpose are caught. Three runs of the
kind, counted: 22 696 queries, 3385 strikes, 42 comings and goings.

**In the port**: `godot/traps.gd` (the self-test, `traps`), on dictionaries and
not the game's bytes, because 44 of these run every frame and the bytes are a
whole level's; `loot.gd _traps`, 2 to 3.5 ms a frame on level 18. Each trap is a
node, `lNNN`, posed at its clock within twenty cells of the player; the cell of
one that comes and goes is the terrain's (`godot/terrain.gd`). `effects.gd
trap_hit` is `actor_attack_player`'s two halves without a spell record. Run
headless: level 18, the player under trap 51 -- a pendulum, its vertices at y
-10700 to -9138 over a floor at -8704 -- 50 HP gone at a stroke; into trap 29's
rectangle -- it comes, its cell's tile goes; level 12, lever 126 -- 148, 165 and
231 come to rest in state 2, and pulled again go through state 3 and swing on; a
creature struck 300 to 87 and the player given nothing. Not in the port: the
sounds, and `objects_forced_present`.

### What rolls and what shuts: opcodes 0x55 and 0x5a

Both on level 18, two of each, and both in `tools/traps.py`.

**Opcode `0x55`** (`0x80049b40`, slots 43 and 125, type 222): something that
rolls up and down between two cells, (41, 42) to (51, 42) and (63, 30) to
(63, 38). The loader puts the lower cell first in `+0x3b`, `+0x3c` and leaves
`+0x42` -- bit 1 the axis, bit 0 which way -- and `+0x43` 1. `+0x3a` in eights
is the clock's step, the row's `+0x17` in sixteens its speed, 0x140 a frame.

```
state 0   +0x38 0: gone. Else state 1, the clock and +0x40 0, the scale 0x1000,
          the type's sound (+0x16, plus 0x1f0)
state 1   +0x38 0 with a step of the turn left: gone. The clock on by the step;
          past its end the sound, & 0xfff. The strike, and the move
gone      state 2, the scale 0, the clock 0
state 2   the clock on 0x40; at 0xfff or more, 0xfff, and with +0x38 0xff state 3
state 3   the clock back 0x40; under 0, 0 and state 0
```

So what levers 13 and 62 do (`+0x3f`, 0xca and 0xc8; FORMATS' note that they
"do nothing yet" was the port's, not the game's) is take it **out of the
world** at the end of a turn of its clock, wherever it is on its run, and bring
it back there two passes of a 0x40 clock later. It is not stopped at an end.

The strike asks vertex `row +0xc` of `collide_query`, **0x800 lower in the
question only**: the point handed to actor_attack_player is the vertex. The
model's origin is 0x1000 above the floor, its vertex 1 at 0x780 under that, so
the question is a little over the floor (-8832 over -8704). And **`+0x40` is
cleared here and never set**: unlike 0x51's and 0x52's strike there is no
`sb` in this copy of the call, so it strikes every frame it touches.

The move is `row +0x17 << 4` a frame, along z or (bit 1) across on x, negative
with bit 0. In the cell it left, `+0x43` still 1, `(speed * how far past that
cell's centre) >> 10`, plus 8; out of the cell `+0x43` goes to 0. In the cell
it is making for, `(speed * how far short of the centre) >> 10` plus 4, and at
the centre bit 0 turns over and `+0x43` is 1. It slows into an end and gathers
speed out of it.

**Opcode `0x5a`** (`0x800496b8`, slots 127 and 140, type 225): a gate. Open at
the start -- the loader stamps the template at `+0x3b + +0x3d`, `+0x3c` over the
rectangle `+0x39`, `+0x3a`, `+0x3d` by `+0x3e` -- and its model at clock 0.

```
state 0   +0x38 0: state 1, the clock 0.  The player in the rectangle (its two
          sizes the other way round at a yaw of 0x400 or 0xc00): +0x38 0, state
          1, the clock 0, the sound (row +0xf)
state 1   collide_query(its place, 0x1130, 0xc80, 0xc0) answering: nothing. Else
          state 2, stamp_rect of the template at +0x3b, +0x3c over the
          rectangle, mask 0x2d, and the sound again
state 2   the clock on 0x100 under 0x800, on 0x40 under 0xfff; then 0xfff, state 9
```

A rectangle at the two gates' yaw of 0xc00 is one cell by three, the gate's own
in the middle. The two templates are level 18's cells (0..2, 0x4d) and (3..5,
0x4d), whose tile is 0xfc -- nothing is drawn; it is the shapes that change (129,
1, 129 to 21, 22, 21) and the model that comes down. Bit 0x40 of `collide_query`
is `actor_in_range`, a creature dying or not. **But the question is asked only
in a cell someone has marked**, and the player marks cells by 0x320 of where
they stand: the gate shuts once the player is off its own cell, however near. A
level come back to has `+0x38` 0, so state 0 goes straight to state 1 and the arm
stamps it again -- that is how it stays shut, level_state_write keeping only
the byte. A yaw that is not a quarter turn would read the two sizes off the
stack (they are the arm's locals, left from another object); neither gate has one.

**Checked against the game's own** with the rest (`tools/traps.py --check`, 3600
of 3600 frames over the 98 objects of four levels). Seventeen models broken on
purpose are caught, among them both of the speed's small constants, the turn's
test, a latch set on the strike, a gate's sizes left unswapped and its `+0x38`
left set. The first form of the check missed those last two: the lock turned at
random shut a gate before the player was walked into it, so the check now
walks into a gate's cells and those a wrong size would give. In the port:
`KFTraps.roll` and `gate` (self-test, `traps`, 4200 of 4200), the node moved by
`_draw_trap`; `collide_query`'s bit 0x40 in `effects.gd`. Run headless on level
18: the player on 125's run took the strike with the thing 0x800 away; lever 13
took it away at z 71296 and brought it back there; the gate shut when the player
left its cell, its cells answering wall.

### The pads that carry the player: opcode 0xeb

`0x8004a2e0`, 16 objects, each a flat square 2816 across, its y 0, lying on the
floor of one cell: what they look like is the model's texture, which nobody has
looked at. (Earlier notes here called them stairs, for their calling `level_load`;
nothing in the arm climbs.)
`python3 tools/warps.py` lists them, and they are a network:

```
level  7 (17, 44)   <-> level 16 (2, 2)
level 16 (71, 54)   <-> level 17 (38, 35)
level 16 (15, 2)    <-> level 17 (68, 72)
level  8 (6, 16)    <-> level 19 (15, 1)
level 19 (36, 75)   <-> level 20 (15, 57)
level 20 (2, 44)    <-> level 20 (39, 59)
level 24 (7, 73)     -> level 25 (40, 35), the only way onto the last level
```

and three that go nowhere, `+0x38` 0xff: level 20's slots 2 and 4 and level 24's
46, which turns over 45 at the same cell. **The record is one of warp_to's own
(0x800130f0), a byte for a byte**: `+0x38` the level, `+0x39` and `+0x3a` the
block's last two bytes, `+0x3b` and `+0x3c` the cell, `+0x3d` the height in 128s;
only the facing is smaller, `+0x3e` negated, in 16ths.

```
+0x3f 0                 nothing at all, this frame
+0x38 not 0xff          the player not in the object's own cell at its height
                        (player_in_rect): +0x40 0.  In it, +0x40 0: every
                        0xeb's +0x40 1, and the warp
level 24                type 0x144 turns 0x80 a frame, 0x145 0x100
```

`+0x3f` is the switch the levels' own code holds: level 17's slot 63 by flag 0x52
in its entry 5, level 19's 85 by flag 0x55 there and in entry 19, when the creature
in slot 0x14 dies. Each writes `+0` with it, 0 or 2, so the pad is not drawn
till it works. The loader leaves `+0x40` 1, so a player put down on one is not
carried again till they have stepped off it.

The warp is warp_to's, written out again, without its answer, its
`screen_fade(0xff)` and its clearing of the tilt at 0x801b2618:
`fade_frames(1, 0, 0x1000, 0x100)`, `actors_retire_marked`, `level_load` till
nothing is under way, `object_trigger(L, L, L, -, -)` -- or `(-, -, L, -, -)` and
spawn_anywhere 1 on the block in hand -- `level_load` again, `res_wait`, the
player's state, 0x801b2620..0x801b2625 and the 8 bytes of view_angles from
player_pitch; the cell's middle, the height, the facing and the view's yaw;
`fade_frames(1, 0x1000, 0x1000, 0)`, `res_wait`, `fade_frames(1, 0x1000, 0,
-0x100)`, and `object_trigger(-, -, -, +0x39, +0x3a)`.

**Checked against the game's own** (`tools/warps.py --check`): every record of the
seven levels, GAME.EXE's own arm, the player in and about the cell at heights
about it, `+0x3f`, `+0x38`, every pad's `+0x40`, the view and the block in hand at
random, `level_load` ending a change at once: **960 of 960 runs**, the calls in
order and all of RAM but the stack; 120 of them carried the player, 45 on the
block in hand. Fourteen models broken on purpose are caught.

**In the port**: `godot/warps.gd` (the self-test, `warps`) on `godot/traps.gd`'s
dictionaries, in `loot.gd _traps`; the warp is `crossing.gd warp`, which took
warp_to's plan and takes this one with `clear` false and `tilt` false. Each pad
is a node, `lNNN`, turned by its yaw and drawn while `+0` is not 0, but level 20's
slot 2, which entry 7 frees and which stays `f002`. In the game the warp runs
to its end inside the arm, so the arms after it meet the player where they came
down; here it is frames of fading, so `_traps` stops there, or a pad further on
would see the player gone and clear the `+0x40` that keeps it from carrying them
straight back. Run headless: level 7's pad into level 16 and back again, not
while the player stood on it and at once when they stepped off and on; level 20's
pad 1 to pad 5, held there; level 19's pad 85 unseen and dead till the death of
slot 0x14 through entry 19; level 24's two turning, and 45 onto level 25.
`actors_retire_marked` after the fade out is `crossing.gd`'s, for the pads'
warp and warp_to's alike (below, "A creature caught dying as the player
goes").

### The plain with no end: opcode 0xea

`0x8004a5b8`, four objects each on levels 25 and 27, type 289, drawn as nothing:
strips of cells `+0x38`, `+0x39`, `+0x3a` by `+0x3b`, one cell deep and 0x50 long,
at x 0x34 and 0x1b and at z 0x34 and 0x1b. The levels are one plain of 6400 cells
alike. The player in a strip with its `+0x40` 0:

```
every 0xe7's +0x40 1
grid_mark(the player, 0x320, -1)
world_slide(s8 +0x3c << 11, 0, s8 +0x3d << 11)     24 cells back, -0x18 or +0x18
grid_mark(the player, 0x320, 1)
```

and out of it, `+0x40` 0. So nobody leaves x and z of 0x1c..0x33, and the plain has
no end. **`world_slide`** (`0x80046cb0`, named here; called from nowhere else)
adds the three to the player, to every live effect (+0) but one drawn with
`+8 & 0xc` 0xc, at `+0x18`, and to every creature in the table, at `+0x2c`: so
what is near the player keeps its place by them, and nothing is seen to jump.
The loop sets the `+0x40` of every **0xe7**, not of 0xea: the arm is a copy of
0xe7's (`0x8004a120`, a rectangle that puts the player down elsewhere, as
0xe8's does), which no level places.

**Checked against the game's own** (`tools/warps.py --check`, `wrap_check`): the
eight strips, GAME.EXE's own arm and `world_slide`, the player in and about each,
128 effect slots and 200 creatures at random: **320 of 320 runs**, the calls in
order and all of RAM but the stack, 48 of them sliding the world; twelve models
broken on purpose are caught, among them a table a slot short. In the port:
`KFWarps.wrap`, `loot.gd _slide`, `effects.gd slide` and `actors.gd slide`.
`grid_mark` is not called: the port works its marks out from where things stand.
Run headless on level 25: into x 0x34 and on at 0x1c, the low bits kept, its one
creature 24 cells back with the player; at z 0x1b on at 0x33.

### A clock of another's: opcode 0x32

`0x8004b168`, level 4's slot 150 (type 306, at (29, 50), the cell creature 8 sleeps
in) and level 18's 38 (type 241, at (16, 32)). It strikes nothing and stops
nothing; it is a model with a clock, in state 0 only. With the u16 at `+0x3a` a
creature's slot, the clock is that creature's `+0x18` -- its animation's -- plus
the u16 at `+0x3c`, & 0xfff; with 0xffff, its own plus the u16 at `+0x38`. Both
carry 0xffff there, so level 4's runs a tick behind its creature and level 18's
back a tick a frame. In the port `KFTraps.follow`, a node `lNNN` like a trap's
(self-test, `traps`; `tools/traps.py` counts them among its 4500 of 4500 frames over
100 objects of five levels); what the two models are nobody has looked.

### What else levels 0 and 4 place

* **Opcode `0x51`, level 0's four of type 219** (slots 209 to 212): a trap
  ("The traps", above). Level 0's never run:
  their `+0x3b` is `0xfe`, which state 0 takes for "nothing", and the loader
  has already taken them away (`object_set_present` 0, the scale 0) because
  it is not `0xff`; `sub_800463bc`, which toggles a trap's `+0x38` by the
  group at its `+0x3d`, finds none (`0xff`). They are drawn nowhere.
* **Opcode `0xe6`** (28 on level 0, 4 on level 4): while the player is in its
  rectangle, `+0x3d` is added to the `+0xe` of `+0x3c` objects from the slot at
  `+0x3a`, and taken off again when they leave. `+0xe` is what
  `draw_model_plain` adds to each triangle's mean depth before it files it in
  the ordering table (`model_prims_semi`, `0x80037f54`) -- a **depth bias**,
  127 for all of level 0's: the PS1's painter's order put right from where the
  player stands. A port that draws with a depth buffer has no use for the
  bias, but the table keeps it as the game does: `godot/objects.gd
  depth_bias`, run by `loot.gd _marks` once a frame, held to the game's own
  arm over the records of levels 0, 1 and 6 (`tools/against.py`, 300 of 300;
  2026-12-13). Two things the arm does that no record asks: `+0x40` other
  than 0 and 1 is cleared out of the rectangle and adds nothing, and a count
  of 0 would run the loop 2^32 times. One record does write past the table:
  **level 0's slot 84 names slot `0xf01`** (two of them), so with the player
  in cells (63..65, 3..7) the game adds 127 to the halfwords at
  `0x801d16ae` and `0x801d16f2`, inside `tile_shapes_staging`, which nothing
  reads once the level is in; the port writes nothing past its table.
* **Opcode `0x1f`** (5 on level 0): handed to `level_hooks + 0x24`, which on
  levels 0 and 4 is `jr $ra`; what reads them is `render_walk`, which plays a
  sound for the rectangle the player is in, louder further in -- an
  **ambient sound**. The port has no sound.
* **Opcode `0xe1`** (3 on each): when the player steps into its rectangle,
  once (or every frame with `+0x3a`'s bit 7), by `+0x3a & 0xf`: the level's
  entry 3 with the record, `sub_800463bc(+0x3b)`, or a byte at
  `0x801baa2f + +0x3b` set to `+0x3c`. All six here call the entry. Level 4's
  moves gate 115's x to the trigger's less `0x400` or plus `0x3ff`, by which of
  the two the player crossed (`+0x3b` 0 and 1), and with `+0x3b` 10 swaps a
  strip of three cells at (55,12) between two templates by whether the player
  stands there having arrived by a warp (`0x801b25ee`, which the warp routine
  `0x8005c864` sets); level 0's does the same strip at (9,55), and its case 0
  also wakes three creatures and changes four objects once two story bytes
  (`0x801ba98e`, `0x801ba98f`) say so. In the port now: "The trigger
  rectangles: opcode 0xe1 and entry 3", below.

### Chests, and picking things up

A **small chest** is three objects in one cell: the body (type 155, class
`0xff`, a solid rectangle), a lid of class 6 (opcode 6, types 152, 154, 156)
`0x280` above it, and what is in it, a class-`0x40` object whose slot is the
lid's u16 at `+0x3a`. A **big chest** is one object of class 7 (type 159,
model 287) with a class-`0xe5` record for its body. Level 0 has eleven lids
and two big chests; its other class-`0x40` objects lie about in the open.

**Opening.** `object_interact` (`0x8005e2d0`) reaches a chest through
`find_object`'s plain test -- in range of the player's point `0x1f4` up at
the type's `+6` plus `0x320`, the type's `+8` as its top and `0x9c4` as the
point's, and within `0x200` of the facing -- and a lid only while it faces
the player within `0x155` (`facing_test(facing, yaw + 0x800, 0x155)`). Then
the lock byte `+0x38` (`.L28`): `0xff` becomes `0xfe`, the arm's signal; an
opened chest (`0xfe`) whose contents are gone says "Empty" (`announce(0x1a)`);
`0xf1` "Sealed" (5), `0xf0` "Spell is Cast" (`0x17`), and anything else
"Locked" (6) -- level 0's locks of 135, 137 and 138 are the royal, copper and
silver keys, which `use_item` tries on them (below).

**The lid** is `object_interpreter`'s arm for opcode 6 (`0x80048790`), on the
state `+8`, the lid's X angle `+0x24` and an angular velocity `+0x40`:

```
state 0   lock 0xfe already: angle 0xa00, state 3. Else what is inside is
          hidden -- object_mode(slot, 0) zeroes its +0 and +0x38, mode 3
          its +0xe -- and state 1. (load_object_placement's first frame.)
state 1   lock 0xfe: velocity -0x10, state 2, object_mode(slot, 1, the lid's
          +0) puts the contents back, a sound
state 2   velocity = spring_to(0xa00, angle, velocity, 8, 4); angle += it,
          & 0xfff; under 0xc00 object_mode(slot, 2) sets the contents' +0x38
          to 0xff -- now they can be taken; at rest on 0xa00, state 3.
          A trap byte +0x3c other than 0xff spawns effect 0x83/0x23 at the
          player every frame of it (0x80046dcc aims it)
```

**The trap's shot** (`0x80048820`): from `0xa0` in front of the chest --
along its yaw less a quarter turn, `-(cos * 160) >> 12` and `-(sin * 160) >>
12` -- and `0x140` up, `sub_80046dcc` aims at the player and
`effect_spawn(0xa, 0x83, 0x23, the point, the velocity, the chest's +0x24)`
throws it. **`sub_80046dcc`** (`0x80046dcc`, 145 instructions) is an aim
held to the way an object faces: the direction to the target's eye (its
place, `0x640` up) as `vec_to_angles` gives it; the yaw drawn back toward the
object's `+0x26` by `angle_lerp` by the turn `<< 12` over the limit, at most
all the way; the pitch drawn toward its `+0x24` by the turn itself -- not
over the limit, the one asymmetry -- unless a pitch is given; the direction
times the speed; and with a count over 1 it aims again at where the target
will be when the shot arrives, its step (`0x801b2600`) times the distance
over the speed. The chest's is the speed `0x190`, the limit `0x400`, once.
Seven chests are trapped: level 0's slot 168 at (16, 14), four on 14, two on
15. The lid's opening plays the type's sound (`object_sound(the chest, row
+0xf)`, `.L189`), and its first frame's `object_mode(slot, 3, 0)` writes the
contents' `+0xe`, the depth bias the draw adds. **Checked against the game's
own** (`tools/against.py`): `sub_80046dcc` over random aims, speeds, limits,
pitches and counts, **300 of 300** -- the velocity and the yaw it answers;
the lid's whole arm over level 0's chests, every state, lock, angle, spring
and trap at random, **300 of 300** -- both records byte for byte, the shot
and the sound in order. The port had neither the shot nor the sound, and
kept the spring at `+0x3e`; leave either out and 252 and 278 of 300 agree.

The kick sends the angle the long way round, down through `0xfec`, and the
spring carries it on to `0xa00` -- `0x600` short of a turn -- in 82 frames,
the contents free from the 19th. **Checked against the snapshots:** seven
opened lids on level 0 lie on that path -- six at rest on `0xa00` with no
velocity, and one, slot 130 in `chest2`, caught moving at angle `0x9d4` with
velocity 4, which is frame 69 of it, its contents present and free as the
path says by then (`tools/chests.py`, 7 of 7).

**The big chest** -- opcode 7 (`0x80048960`): state 0 adds `0xc8` to its
contents' `+0xe` and hides them as the lid does; state 1 waits for the lock
to read `0xfe`, then puts them back; state 2 counts `+0xa` up by `0x80` a
frame and at `0xfff` frees them, state 3. `+1` is 0, so `render_walk` draws
its model animated, the counter the clock: model 287's one animation, six
segments run backwards, opens the lid. No snapshot holds one opened. As it
opens it is heard, `object_sound(it, the row's +0xf)`, and, unless the type
row's `+0xc` is `0xff`, `object_set_present(it, 1, +0xc)`: types 172 and 173,
18 of the 37, are **niches in a wall** -- the loader leaves the wall's tile,
`0x7d`, in the cell and the scale 0, and the opening takes the tile away and
draws the model, the same wall with a panel that swings. In the port the
cell is drawn off the grid, as every one is (`godot/terrain.gd`; the arm is held
to the game's own, `tools/against.py`).

**Taking a thing** -- `object_interact`'s `.L13` calls `object_give`
(`0x8005db30`) for a class-`0x40` object, and stops the walk once one has been
taken (its type `0xff`). `object_give` does nothing unless `+0x38` is `0xff`;
gold -- the type row's `+1` is `0x20` -- is counted on the spot: the amount
`+0x3a` into `player_gold`, `announce(0x19, amount)`, the type `0xff`.
Anything else runs frames of its own (`render_frame` and `PadRead` in a loop:
the creatures, the doors and the player stand still):

```
the view's pitch s7 levels to s3 -- 0 below 0x800, 0xfff above -- while the
thing flies in nine frames, t = 0, 0x200 .. 0x1000 (object_lerp: fixed_madd
on the place, angle_lerp on the angles), from where it lies to
object_give_point: (0, 0x1f4 + row[+0xc], 0x5dc + row[+0xe]) turned by
(-s3, facing, 0) about the eye, and row[+0xc] lower again; turning to
(0, facing + 0x800, 0)
then +0x26 += 0x40 a frame until a button goes down -- the pad all up first,
then any; one during the flight cuts it short
USE: give_item. Arrows (0x93) gain 4 + (6 * rand() >> 15) more and light
arrows (0x94) 4, to 99; it flies in nine frames to (-0x1f4, 0x1f4, 0) about
the eye, the pitch going back to s7, and its type is 0xff
anything else, or give_item full ("Can't Carry Any More"): it turns 0x100 a
frame until it faces the player within 0x80, and flies back in nine frames
to where it lay and how it was turned
then clear_movement_state, and object_interact goes on with the next object
```

`object_lerp` (`0x8005bee0`), both flights' step, is held whole to the game's
own (`tools/against.py`, 420 of 420 over level 0's table, 2026-12-11): the
record's `+0x14..+0x1c` by `fixed_madd` from `from` to `to` and `+0x24`,
`+0x26`, `+0x28` by `angle_lerp` from the first triple's `+0`, `+2`, `+4`,
each part skipped when its `from` is 0 -- and `fixed_madd` in the CPU's 32
bits, the difference, the product and the sum each wrapping (17 of the 420
fail without), which a thing's flight from inside the grid never reaches.

The row's `+0xe` -- the record's `+0xe` approaches `row[+0x10]` during the
flight (by `approach` with the frame's `t >> 4`, and left at `row[+0x10]`
when the spin starts), and the big chest adds `0xc8` to it -- reaches
`draw_model_plain` as its argument `0x30`; in the port `loot.gd give_start`
and `give_step` keep the approach (through `KFCreatureAI.approach`, in
`KFObjRec`'s `bias` at `+0xe`) and `thing_mode` mode 4 adds the big chest's
`0xc8`.

**Keys.** A lock is a number, and the key that opens it is the item of that
number. Seven keys share one arm of `use_item` (`0x8005d188`): royal (135),
copper (137), silver (138), magician's (139), jail (140), dwarves' (142) and
Lyn's (144). It asks `find_object` for each object in front of `player_pos`
itself -- not the point `0x1f4` up that USE asks from: `0x320` past the type's
reach, `0x6a4` as the point's height, within `0x200` of the facing, the
doors' points moved as for USE -- and tries the key on it (`key_test`,
`0x80046608`), by the object's opcode:

```
0x0f, 0x11, 0xa7                  4, whatever the key
0..5 and 0x1b, while +8 is not 0  0 -- a door on the move is not asked
0..5, 0x1b; 6, 7, 8, 0x17, 0x18, 0x1a: the lock +0x38 --
    0xfe or 0xff                  2, open already
    the key's own number          1, and the lock 0xff
    anything else                 3
anything else                     0
```

1 is a sound (`0x8005bd34`: `0x8001576c(0x10, 0x64)`) and the end; 3 or 4
"Wrong key!" (`announce(7)`) and the end; 0 or 2 the next object; none left,
"Nothing Happens". The key is kept, and nothing opens: the lock is `0xff`, so
the next USE opens it as it would any other. Two keys have arms of their own.
Orladin's key (136, `0x8005d300`) goes through every object in front: a
type-`0xa2` lock (opcode `0x17`) reading 136 becomes `0xfe` at once -- opened
-- and a key is spent on each; a type-`0x102` pedestal (opcode `0x1a`) whose
lock is `0xff` takes the key -- its lock 136, its state 0 -- and a new object
of type 136 in the gold ring (`find_free_slot(350, 10)`) shows it lying
there, the pedestal's `+0x39` its place in the ring; anything else gets the
test above, and "Wrong key!" on a 3 without ending the walk. Silviera's key
(141, `0x8005d244`) asks for the first object only: a type-`0x101` pedestal
with its lock `0xff` takes it -- the lock the key's number, the state 0, the
key out of the pack -- and **`pedestal_put_key`** (`0x8005c7e8`) stands it
there: `find_free_slot(380, 16)` gives a slot of the ring 380..395, whose
type becomes the key's, and the pedestal's `+0x39` its place in the ring;
anything else, the test. **Checked**: the snapshots `silv1` and `silv2`, either
side of the key used at level 4's pedestal in cell (33,23) (slot 108), hold
7 of 7 of it -- the lock `0xff` to 141, the key gone from the pack, slot 380
free and then of type 141 at the pedestal's x and z, standing on it, its
`+0x40` the pedestal's slot and the pedestal's `+0x39` 0 (`tools/chests.py`).
By then the pedestal's own opcode (`0x18`) has its state at 99 and the key's
(`0x70`) its lock at `0xff`.

**The pedestal's arm** (`0x8004aeb8`) does the rest, once a frame. A pedestal
not at state 0 whose key -- the object in slot 380 + its `+0x39` -- has the
type `0xff`, taken, goes back to state 0 with its lock `0xff`, and the object
its `+0x3b` names loses the pedestal's mask (`+0x3d`, or `+0x3a` when that is
`0xff`). Then **`object_use_state`** (`0x80046914`), with the two vectors at
`0x8009c318` and `0x8009c320`, 0 and 20:

```
state 0, lock not 0xff   init_object_record on the key, then its opcode 0x70,
                         its +0 the pedestal's, +1 0x80, +0x40 the pedestal's
                         slot, its yaw the pedestal's; the count (+0x40) 19 if
                         the key's +0x38 is not 0, else 0; state 1 -- and on
state 1                  the count + 1; the key at the pedestal plus
                         fixed_madd((0, -0x600, 0x190), (0, -0x500, 0),
                         count * 0x1000 / 20), both turned by the pedestal's
                         angles; at 20 a sound (0x12), the key's +0x38 0xff,
                         state 0x63, and 1
```

-- and on that 1 the arm ORs the pedestal's mask (`+0x3a`) into the lock of
the object `+0x3b` names: a gate (opcode 2, "A gate"), which USE then opens.
So the key comes down from 0x600 above and 0x190 in front of the pedestal to
0x500 above it in twenty frames, and the gate is open to USE from the last.
**The height is written over.** Before all of it the arm asks for a key of
the corridor (`0x86`) in the slot on level 23 (`current_level_block`, or
`pending_level` while a change is on) and stores -0x480 at `0x8009c322`
(gp+0x10e, `0x8004af24`), the Y of the second vector, where GAME.EXE's data has
-0x500. Nothing else writes it: from then on every pedestal's key comes to rest
at 0x480, Silviera's on level 4 too, until GAME.EXE comes off the disc again.
**Checked**: replayed from `silv1`'s pedestal and gate, the model ends where
`silv2` has them -- the pedestal at 0x63 with its count at 20, the key at the
pedestal's x and z and 0x500 above, its angles the pedestal's and its scale
0x1000, its `+0`, `+1` and opcode, its `+0x38` 0xff, and gate 91's lock from
`0xfc` to `0xfe` -- **13 of 13** of the claims together
(`tools/chests.py check_pedestal`). And the frames between: `tools/mipsrun.py`
runs the game's own `pedestal_put_key` and then the arm, with
`object_use_state`, `vec_rotate` and its GTE matrix, over `silv1` for
pedestals 108, 192 and 110 (a half, no and a quarter turn), each to rest and
then with the key taken -- **72 of 72** frames are `pedestal_step`'s: the
pedestal's state, lock and count, the key's place, opcode, `+0x38`, `+0x40`
and angles, and the gate's lock (`tools/chests.py pedestal_game_check`) -- and
**72 of 72** over level 23, two pedestals with the corridor's key and
Silviera's on a third after them. The key's own opcode, `0x70`, is one the
executable hands to `level_hooks + 0x24` -- level 4's is `jr $ra`, so the key
just stands there.

**Opcode `0x11`, a pedestal of the same kind** (`0x8004ae34`), which no level
places, is this arm with Orladin's vectors -- `(0, -100, 300)` to `(0, 0,
64)`, at `0x8009c308` and `0x8009c310`, the same values as `0x8009c328`
and `0x8009c330` -- and one mask: a key taken takes `+0x3a` off the gate,
never `+0x3d`. What `object_use_state` does besides the table above, which
the port's first copy (`loot.gd use_state`) leaves out: `init_object_record`
whole on the key (its scale 0x1000, `+2`, `+5`, `+0xa`, `+0x10` and its
angles cleared), a key of type `0x85` its `+0xe` (the faces' depth bias)
`-0xdc`, one of `0x88` `0x64`, the pedestal's slot written as a halfword at
the key's `+0x40`, and no sound while a level is changing. A fifth argument
not 0 -- the key's `+1` 0 and its `+0xa` up by `0xcc` a frame to `0xfff` --
none of the three callers gives. In the port as `godot/pedestals.gd`
(`use_state` and `arm`, over the game's bytes), held to the game's own on
records of level 4 changed to it: 400 of 400, every state and both key
types, the calls and every byte written (`tools/against.py`, 2026-12-14).

Being of class `0x40`, the key can be **taken back**: `object_give`'s `.L3`
sees a key of type `0x86`, `0x8d` or `0x88` with opcode `0x70`, finds its
pedestal at its `+0x40` and the object the pedestal serves, and refuses while
that is a gate (opcode 2) not at state 0; otherwise it flies to the eye as
anything else, and the pedestal's arm, finding the type `0xff`, takes the
mask out of the gate's lock again. Level 4 has seven pedestals: 63 → gate 51
(mask 3), 86 → 75 (2), 108 → 91 (2), 192 → 91 (1), 110 → 92 (3), 116 → 115
(3), 119 → 120 (3); gate 91 has two, and either opens it. Level 23's two
pairs serve gates of type `0xae`, which want both.

Silviera's key asks `find_object` for **the first object** in front, whatever
it is -- a gate within reach and lower in the table than the pedestal gets
"Wrong key!" -- so the port exports every object's place, class, reach
and top (`lootNN.json`'s `find`) and asks the same question of them
(`godot/useitem.gd find_object`, over `godot/loot.gd views`). A plain fit on anything but a pedestal is no
answer here: the shared arm's sound and flag are not in this one, and the menu
says "Nothing Happens".

`python3 tools/chests.py --keys` lists every lock on the disc a key is asked
about: 169 of them on 23 levels. Level 0 has seven -- slot 9 the copper key,
202 the silver, 204 (the big chest) the royal; 33, 116 and the door 70 read
200 and 344 reads 241, which no key is, so every key there is "Wrong key!".
Eleven of level 12's and 22's twelve class-0 doors take the jail key, level
3's three opcode-2 doors the dwarves', and level 14's, 16's and 17's
type-`0xa2` locks Orladin's.

### What USE answers: `object_interact`'s walk, class by class

USE (`use_and_menu`, `0x800305d8`) runs `object_interact` (`0x8005e2d0`):
the creature in front first (`actor_spot_taken`, then `facing_test` within
`0x12c`), whose conversation runs inside the call; then **one walk over
every object `find_object` offers, in slot order** -- type `0xff` never,
the plain test for any class but a door's -- each answered by its type's
class, the type row's `+0`:

| class | arm | what USE does |
|---|---|---|
| 0, 1, 2, `0x1b` | `.L18` | a door or a gate at state 0, by its lock (`use_answer`) |
| 3, 4, 5 | `.L17` | a lift at state 0: lock `0xff` state 1, else "Locked" |
| 6, 8 | `.L26`, `.L27` | a lid facing the player within `0x155`, then `.L28` |
| 7, `0x17` | `.L28` | the lock: a big chest; Orladin's seal |
| `0x0d`, `0x14` | `.L38` | something to read, `load_entry(6, 0x96 + its +0x38)` |
| `0x0e` | `.L44` | the save point, unless a level change is going on |
| `0x12`, `0x16` | `.L40`, `.L41` | a fountain |
| `0x40` | `.L13` | `object_give`; a thing taken ends the walk |
| `0x51`, `0x52` | `.L24` | a trap at state 0 whose lock is `0xff`: state 1 |
| `0x53` | `.L14` | a lever at state 0, `+0x3e` not 0, `+0x3d` `0xff`: state 1 |
| `0x57` | `.L15` | at state 0: state 1 |
| `0xa5`, `0xff` | `.L11` | type `0xf8` "Broken Shovel" (`0x1d`), `0xf9` "Broken Sword" (`0x1c`) |

Any other class is passed over, and none of the arms but `object_give`'s
ends the walk; the level's own entry 0 comes last either way (`.L46`). What
follows from the placements: **all 94 traps lie with lock `0xff` at state
0, so USE before one sets it off**, and level 0's four and 25 of level 18's
(class `0x51`, `+0x3b` `0xfe`) start no other way -- such a one swings
once and comes back to rest (`traps.gd swing`). Orladin's nineteen seals
(class `0x17`, lock `0x88`) say "Locked" until the key opens them (`0xfe`),
then "Empty" once their thing is taken. The broken shovel lies on levels 3
and 5 and the broken sword on 1, 4, 6, 12, 19, 22 and 23, fourteen in all.
No type has class `0xa5` or `0x57`, and no class-8 object is placed.

The port had this as two walks -- `doors.gd`'s, then `loot.gd`'s -- and
`loot.gd`'s reached only its rows and the fountains, so until 2026-12-23
the traps', the banners' and the seals' arms never ran (the first two
written in on 2026-12-22 under `match` cases its rows never have), and the
levers were asked before the walk and not at all when it went on after a
page or a gift. The walk is `godot/interact.gd` (`KFInteract.next_arm`) now,
over the object table's bytes, every class's arm in it, and `loot.gd
_interact` acts out what has frames of its own between its calls -- the
doors' walk in `doors.gd` is gone. `tools/against.py object_interact` holds
it to the game's own over all 28 levels' tables as the loader leaves them,
the player put before an object of every class it answers, state, lock,
`+0x3d` and `+0x3e` strewn, the arms with frames stood in for: 840 of 840,
every call in order and every byte written (a bug put back once: 792 of
840). One thing it showed besides: gold taken ends the walk as any thing
taken does (its type `0xff`, `.L13`), where `loot.gd` went on to the next
object. `godot/worldcheck.gd _trap_use` has level 0's four traps spring to
USE in the running world, 4 of 4.

### What a dying creature leaves

A creature dying is its kind's opcode-3 behaviour; in its first part, the
frame its animation clock crosses `0x800` (`actor_clock_passed`, `0x800506c0`):

```
gold    the kind's +0x30 + random_spread(it) -- ((rand() + rand() - 0x8000) * n)
        >> 15, two rolls whatever the gold -- and, if that is not 0, spawn_gold:
        a coin, type 0x95, 600 from the creature along rand() >> 3, half its
        height up, turned by rand() >> 3, the amount at +0x3a
a thing categories 0 and 4: the dying behaviour's +0xc, when not 0xff and
        rand() >> 7 is under its +0xd; category 1: what the creature was placed
        with, its +0xb (the placement's byte 6). spawn_thing (0x800460bc): at the
        creature's place, half its height up, turned by rand() >> 3
```

Each goes to a ring of ten object slots -- the gold to 350, a dying
behaviour's thing to 360, a carried thing to 370 -- through `find_free_slot`
(`0x80046034`): the first slot whose type is `0xff`, else the oldest by a count
the ring keeps (`0x8019839a`, `c`, `e`) and writes to `+0x3c`. Its `+0x38` is
`0xff` at once, so it can be taken while it falls, and it falls by an opcode:

```
0x60  (things whose row +1 is 0x10, 0x13, 0x16) y += v, v += 0x14; on the
      floor v = 0x10 turns the X angle, += 0x10 a frame, to 0x400: it tips over
0x61  (0x17) y += 0x14 and the yaw += 0x100 a frame, to the floor
0x62  (the gold; 0x11 0x12 0x14 0x15 0x18 0x19 0x20) y += v, the X angle
      +-0xa0, v += 0x1e; on the floor under 0x50 it lies, else it bounces with
      -(v >> 1) and turns the other way; lying, the X angle goes to its +0x2a --
      0 for types 0x5c, 0x86, 0x88, 0x8d, 0x8f and the gold, else 0x400 -- by
      0xa0 a frame (angle_approach), then state 0x63
```

the gold starting at `v = -0x78`, a thing at 0, and the floor `collide_surface`
under it -- **with the type's own radius and height** (`+4`, `+8` of its row),
and where an arm asks for the floor (0x60's and 0x61's state 0, 0x62's under
2) it puts the layer the floor is on into `+0`: 2 for the upper, 1 for the
lower (`collision_layer_offset`). The speed is the halfword at `+0x3e`. The
port asked for the floor with the player's radius and wrote no layer, so a
thing near an edge landed otherwise and drew by the wrong layer. **Checked
against the game's own** (`tools/against.py`, the three arms run by
`tools/mipsrun.py` over level 0's things put to them, the state, the place,
the speed, the angles, the angle of rest and `+0` at random): **200 of 200**
each, every byte of the record through the port's object table; 0x62 calls
`sub_80056268` for a splash where it crosses the water (83 of the 200), and
the port makes that call too: `loot.gd fall_step` takes the splash callback
and its runtime path hands the point to `effects.gd fall_splash`, which is
`_splash_one_at(p, 0x1000, 0x1770, 0x12c)`. On level 0 no dying behaviour names a thing; seven category-1
creatures carry one: earth herbs, leather gloves, a blood stone, the dragon
crystal and creature 27's Silviera's key (141, `0x8d`).

**Against the snapshots.** Three things lie at rest in the rings of level 0's
snapshots: gold of 8 in slot 350 (`chest1`, `chest2`), gold of 14 in slot 350
(`door1`, `door2`) and the key `0x8d` in slot 370 -- the ring a carried thing
goes to, and creature 27's. Their resting velocities, 75, 75 and 68, are the
last of the fall the model gives from half a creature's height -- 1625, kinds 0
and 1, whose gold is 15 -- the gold from `-0x78` and the key from 0, both with
an X angle of 0 (`tools/chests.py`, 3 of 3). It is a consistency, not a proof:
several heights end the same way, and the snapshot does not say which creature
it was. In the port, killing creature 27 leaves 18 gold in slot 350 and the key
in 370, at rest with 75 and 68 on its floor.

*Corrected 2026-11-09:* the two golds do not lie there. Their type reads
`0xff` in all four snapshots -- picked up already, which is what `object_give`
leaves of gold (the amount counted, "the type 0xff") -- and only their records
stay as the fall left them; `render_walk` skips them. So the snapshots hold
one thing lying in a ring, the key, and the velocities above are what the
records kept. Found by the level map, which reads a ring slot as lying only
while its type is not `0xff` (`tools/livemap.py`).

### What a barrel holds: each level's entry 0

Barrels, crates and urns are objects of class 9 (600 in the game) and class
`0x15` (10, type 298), on 23 levels. On the first frame opcode 9 (above, "The
first frame does more") takes away the slot their `+0x3a` names -- `+0` and
`+0x38` zeroed, so it is neither drawn nor to be taken. 117 of the 610 name a
thing -- earth herbs (26), blood stones (18), moon stones (14), antidotes
(11), gold coins (6), Silviera's key (5) and the rest -- and 493 nothing
(`0xffff`).

**What brings it back is the level's own code.** `object_interact`
(`0x8005e2d0`), once `find_object` has nothing more to offer (`.L46`), ends by
calling **the level's own entry 0** (`level_hooks + 0`, the `jalr` at
`0x8005ea2c`) with the player's point (`0x1f4` up) and angles, and all 28
levels have one, 129 to 160 instructions, walking `find_object` again with the
same reach (`0x320`, `0x9c4`, within `0x200` of the facing). Level 0's
(`0x801e83b0`):

```
each object offered: use_answer = 1; of class 9 or 0x15 with its +0x3c not 0 --
  +0x3a names a slot whose type is not 0xff: that object's +0x38 = 0xff and
      its +0 = the container's +0x40 (2 on every one), object_give(it) -- the
      flight, the spin, USE to take -- then its +0 and +0x38 = 0 again, and
      taken (its type 0xff), the container's +0x3a = 0xffff
  else -- nothing in it, or taken: +0x3f 0 says nothing at all; under 0x23
      it announces +0x3f; then, either way, by type 0xd4, 0xd5 (the barrels)
      and 0xf7 "Empty" (0x1a), 0xb7 0x1e, 0xf5 0xe, 0xba 0x22, 0xbe..0xc5 8
```

**Twelve bodies over 28 levels** (counted 2026-11-08 off `tools/ovdis.py`'s
listings): seventeen levels -- 0, 3, 5, 7, 8, 10, 13, 15..21, 25..27 -- run
level 0's 130 instructions; 1, 2, 4, 6, 9, 11, 12, 14, 22, 23 and 24 each
their own. All twelve walk and give alike and test the class alike; what
differs is the chain of type tests that picks the banner, and two arms more.
Every body says

| type | banner |
| --- | --- |
| `0xd4`, `0xd5`, `0xf7` | `0x1a` "Empty" -- the barrels, crates and urns |
| `0xb7` | `0x1e` "Dead" |
| `0xf5` | `0x0e` "Broken" |
| `0xba` | `0x22` "Skeleton" |
| `0xbe`..`0xc5` | `0x08` "Tombstone" |

and eleven say more, for their own types (300 and up):

| level | more |
| --- | --- |
| 1 | `0x134` "Empty" |
| 4 | `0x12d` "Dead Body" (`0x1f`), `0x12e` "Soldier's Body" (`0x20`), `0x12f`, `0x130` "Skeleton" (`0x22`), `0x131` "Skeleton" (`0x21`) |
| 6 | `0x133` "Empty" |
| 9 | `0x138`..`0x13a` "Skeleton" (`0x21`) |
| 11 | `0x12d`, `0x12e` "Skeleton" (`0x22`), `0x12f` "Skeleton" (`0x21`) |
| 12 | `0x132` "Dead Body", `0x133` "Soldier's Body" |
| 14 | `0x12e`..`0x130` "Skeleton" (`0x21`) |
| 22 | `0x141` "Dead Body", `0x142` "Soldier's Body", `0x13c`..`0x13e` "Skeleton" (`0x21`) |
| 23 | `0x145` "Dead Body", `0x146` "Soldier's Body", `0x142`..`0x144` "Skeleton" (`0x22`) |
| 24 | `0x13f` "Dead Body", `0x140` "Soldier's Body" |

The banners' words are read off the banner page (`msgpage.png`, `0x1a`
the eighth of the second column); `0x21` and `0x22` are two pictures of the
same word. A type in no table says nothing even when the container is
empty, and so does a container whose `+0x3f` is 0 -- 25 of the 610; the
other 585 carry `0xff` there, which is not under `0x23`, so only the type's
banner. All 610 have `+0x3c` `0xff` and `+0x40` 2 as placed.

**Level 2's** answers USE on class `0xa6` too -- while the object's `+8` is
0, its `+0x38` steps round by six (`(+0x38 + 1) mod 6`, the multiply by
`0x2aaaaaab` at `0x801e85e8`) and its `+8` becomes 1: the switch at the lake
(below, "Level 2's lake"), which its entry 9 then runs. **Level 9's** begins
with one thing more: once (story flag `0x36`), with the moonlight sword
(`0x7d`) carried or the player's level 50 or more, `key_test_all(0xf1)` lifts
every "Sealed", as its entry 5 does when the level comes in.

**Checked against the game's own.** `tools/barrels.py --check` runs each
level's entry 0 out of its overlay over the level as its loader leaves it,
`find_object` the game's own, the player stood about the level's containers
and switch with their fields at random and every type of each table put in
turn before the player; `object_give` and `announce` stood in for and logged:
**2000 of 2000** runs make the model's calls in order -- a give with the
thing's `+0` and `+0x38` as object_give finds them -- and leave its RAM, all
of it but the stack, and all 198 lines of the twelve tables are said.

**Seen in the game**: a session played by hand (`out/run/20261102-123604`),
replayed with write watchpoints on object 224, the earth herb in barrel 223
on level 0. The loader's opcode 9 zeroed its `+0` and `+0x38` (`0x80048c68`,
`0x80048c6c`). At frame 1817 the overlay writes `+0x38` at `0x801e8560` and
`+0` = 2 at `0x801e8568`, `object_give`'s delay slot; the herb flies to the eye
for 8 frames (its yaw up 189 a frame), spins (`0x40` a frame) until USE at
frame 1836 (pack 104, 2 to 3), flies away, and at 1845 the overlay zeroes `+0`
and `+0x38` (`0x801e8570`, `0x801e8578`) and writes `0xffff` at the barrel's
`+0x3a` (`0x801e8580`). The note left there: "there should be an earth herb
in this barrel" -- in the port beside it there was none.

**In the port** (since 2026-11-08): `godot/loot.gd`'s USE ends in
`_entry0`, which runs `godot/barrels.gd` over the port's bytes (`_bytes`,
which now carries the type rows' class, reach and top and a door's `+0xc`,
what `find_object` reads): a banner goes to the banner ring, a give to the
port's own `object_give` and its frames -- the thing flies to the eye out of
the container, USE takes it -- and after them the container's end and the
walk from the slot after. A thing taken in `object_interact`'s own walk ends
it in entry 0, as `.L13` does. Level 2's switch turned so runs on in
`godot/lake.gd`; level 9's seals lift. A thing taken leaves an empty slot in
the level's state, so the container is empty when the level comes in again.
Beside the emulator none of this runs: what a container holds is a node of
its own, hidden (`tools/level3d.py loot_slots`), shown when the game shows
it.

### Opcodes no level places: 0x31, 0x59, 0x57 and 0x08

Read off `object_interpreter`'s arms and held to them on records changed to
each (`tools/against.py`, 2026-12-13), though no level places either.
**`0x31`** (`0x8004b154`) turns a thing: `+0x28`, its third angle, `0x20`
back every frame. **`0x59`** (`0x8004ac90`) is a block that goes and comes
back, by its state at `+8`: 1 takes `+0` from `+0x42` and the wait `+0x3a`
into `+0x40`; 2 counts `+0x40` down and at its end sets the collision shape
(`+3`) of its cell's layer -- the lower for `+0` of 1, else the upper -- to
`0x74`; 3 takes `+0x10` down by `0x100` a frame to 0, then waits `+0x3c`
(state 4); 5 brings `+0x10` back up to `0x1000`, sets the shape to `0x75`
and `+0` to 0, and the state to 0. What shapes `0x74` and `0x75` are to
the collision -- the lists of operations the shape byte names -- is not
read yet.

**`0x57`** (`0x80049574`) is a thing that shows for a moment and blocks the
way while it does -- some level's type rows have the class, no placement
uses it. By its state at `+8`: 1 lays the cells of the template at `+0x3b`
(`+0x3c` down) over the place `+0x39`, `+0x3a`, `+0x3d` by `+0x3e` cells,
turned by the yaw `+0x26`, on the layer `+0` (`stamp_rect`, mask `0x2d`),
shows the thing (the scale triple `+0x2c..+0x30` `0x1000`, "The scale
triple is a switch"), plays its type row's sound (`+0xf`) and goes to 2;
2 takes `+0xa` up by `0x100` a frame and at `0x800` goes to 3 -- eight
frames; 3 takes it on by `0x40`, and at `0xfff` -- 32 frames more -- clears
it and the state, lays the template beside the first (`+0x3b + +0x3d`) and
hides the thing (the scale 0). `+0xa` is what `render_walk` hands the draw
with `+1`. In the port as `godot/objects.gd flash`, held to the game's own
on records of level 0 changed to it (`tools/against.py`, 400 of 400, 72
showing and 53 hiding; 2026-12-14).

**`0x08`** (`0x80048a8c`) is a slab over a thing, which slides off it and
tips once something sets its `+0x38` to `0xfe`, by its state at `+8`: 0,
opened before (`+0x38` `0xfe`), puts it where it ends at once -- the tilt
`+0x24` `0xd44`, moved `0xa0 / 2048` of `facing_vector(+0x26 + 0x800)`,
the whole slide -- and goes to 3; else takes the thing under it (the slot
at `+0x3a`, a halfword) away (`object_mode` 0) with its depth bias 0 (mode
3), state 1. 1 waits for `0xfe`, then the count `+0x40` 16, state 2, the
thing back with the slab's `+0` (mode 1) and the type row's sound
(`+0xf`). 2 slides `0xa / 2048` of the vector a frame -- sixteen frames,
the same `0xa0` -- and at the count's end makes the thing free to take
(mode 2), state 3. 3 tips `+0x24` to `0xd44` by `0x32` a frame
(`angle_approach`), then 4, which does nothing. In the port as
`godot/objects.gd slide`, with `facing_vector` and `vec2_scale11`, held to
the game's own on records of level 0 changed to it (`tools/against.py`, 600
of 600, 46 sliding off). With it every arm of `object_interpreter` has a
copy in the port.

**`object_mode`** (`0x80044900`) tells the classes apart by the type row's
`+0`, as its symbol's note says, and two things more than that note: mode 0
on class `0x14` zeroes only `+0x3e`, leaving `+0`, and mode 1 skips
`0x14` and `0x15`, which it cannot put back. A slot of `0xffff` does
nothing. Whole over the bytes as `godot/objects.gd mode`, held to the
game's own over every mode and class (600 of 600); `loot.gd thing_mode`,
which the chests and the seals run, now delegates a `KFObjRec` row straight
to `KFObjects.mode` on its slot, so every class's state bytes and the
record's `+0x3a..+0x3c` angles are the game's own; only a scratch row the
port has no record for keeps its own fields.

### The fountains: classes 0x12 and 0x16

Ten fountains in the game: type 251 (`0xfb`, class `0x12`) on levels 1, 6
and 9, type 254 (`0xfe`, class `0x16`) on levels 2, 3, 4, 5, 7, 10 and 11 --
the ones a crystal flask is filled at (below, "A thing used"). USE at one
is `object_interact`'s `.L40` (`0x12`) or `.L41` (`0x16`), once `find_object`
offers it and two tests more hold: the player faces it within `0x258`
(`facing_test` against `vec_angle` from the point -- the bearing
`find_object` has already held to `0x200`, so this test never refuses) and it
faces the player within `0x400` (`facing_test` of the facing plus `0x800`
against its yaw plus `0x400`). Then:

```
sub_8005d948(0x200, 0, 0, 0, colour)   the light up, frames of its own
HP to its most                          0x801b24fc from 0x801b24fa
  0x12 alone: MP to its most            0x801b2500 from 0x801b24fe
  0x12 alone: sub_8002aa54(7)           the curse, the darkness, the poison,
                                        the slowing and the paralysis cured
sub_8005d948(0x200, colour, 0, 0, 0)   the light back down
clear_movement_state                    and the walk on, from the slot after
```

the colour `(0x80, 0xc8, 0xff)` for `0x12` and `(0x80, 0x80, 0xc8)` for
`0x16`. **`sub_8005d948`** (step, `r0 g0 b0`, `r1 g1 b1`) is a light ramp in
frames of its own: for t from 0 by the step while under `0x1000` --
`light_table_reset`, `render_flags_reset`, `light_table_step`, the colour
`fixed_madd(c0, c1, t)` a channel added at half into render_frame's adding
record (`sub_8003d8ec(r, g, b, 0x800, 1)`), `status_tick` (`0x80030e14`),
`render_frame` -- and one frame more at `c1`: nine frames up, the healing,
nine down, a wash of blue over the screen at most `(0x40, 0x64, 0x7f)` added.

**Checked against the game's own.** `tools/fountains.py --check` runs
GAME.EXE's own object_interact at every fountain over its level, everything
else about it taken away, the player stood about it at random, its yaw, the
HP, the MP and their most at random, `actor_spot_taken` answering no one and
the ramps, the cures, `clear_movement_state` and the level's entry 0 stood in
for and logged: **400 of 400** runs make the model's calls in order and leave
its RAM, all of it but the stack.

**Their arm in `object_interpreter`** (`0x8004b204`, both classes) is a
clock and nothing else: once `vblank_count` has passed `+0x40` (the signed
difference below 0), `+0x40` is set 30 blanks on. Nothing in GAME.EXE reads
it -- render_walk's clock at `+0x40` is the sound zones' (class `0x1f`) --
so its reader, if any, is a level's overlay. In the port as
`godot/objects.gd clock` (`loot.gd _marks`), held to the game's own over
levels 1's, 2's and 9's records, 180 of 180 (`tools/against.py`).

**In the port** (since 2026-11-08): `godot/loot.gd`'s walk takes the
fountains in slot order among its rows (`_fountain`), runs
`godot/fountains.gd` over the port's bytes and its ramps a game frame at a
time (`_fountain_tick`, through `player.gd` `flash_frame`, which adds the
colour to status_tick's records), the HP and MP put back between them.

**The same ramp is the light the levels' own code asks for**, each time as
a pair, up and back: green `(0x80, 0xc8, 0x80)` in the lessons of levels 6
and 8 (their conversation hook, which unlocks the spells), white `(0xc8,
0xc8, 0xc8)` when level 17's raises skill 4, grey `(0x64, 0x64, 0x64)` when
level 17's entry 3 changes Orladin's guard. The models log them as
`["light", ...]` (tools/hooks.py, tools/triggers.py, held to the overlays'
own); the port plays them since 2026-11-08 (`loot.gd` `_light`), a game
frame each before anything else goes on, the world held meanwhile -- after
the rest of the arm's work, where the game runs it around it.

### Where the game saves: class 0x0e

The pause menu has no SAVE -- its "system" page is LOAD, the two OPTIONs,
BUTTON CONFIG and QUIT GAME -- and the writer, `save_write_slot`, has one
caller, `sub_800203c8`, whose one caller is **`menu_save`** (`0x8002008c`),
whose one caller is `object_interact`: its arm for **class `0x0e`** (`.L44`,
`0x8005e9b4`). There, unless a level change is under way
(`level_change_busy` 1): `res_wait`, `map_mark_seen`, `block_zero(0x801b594c,
0, 0xc8)`, `level_state_write(current_level_block)` -- the level as it
stands into its record, so that the save carries it -- `render_frame_bare`,
and `menu_save`: the card probed as `menu_load` probes it, its saves listed
by `load_rows`, and `sub_800203c8` for the slot chosen.

One type has class `0x0e`, **227**, the "save point" a player named early on
("Type ids confirmed by experiment", above), and it is placed **48 times**,
one to four a level, on every level but 20, 21, 25 and 27. `find_object`
offers it to USE as it offers anything (`tools/barrels.py`): the player's
point within the type's reach, 1000, plus `0x320` -- **1800**, under nine
tenths of a cell -- and the player facing it within `0x200`. The snapshots
`save0` and `save1`, by their names taken at a save, have the player 1058
and 1079 from level 0's slot 23, facing it within `0x103` and `0xc9`. The
level map draws each with that circle (`tools/livemap.py`).

**`menu_save`** puts up a box while it looks at the card (`sub_8002090c`'s
line). It then lists the saves as `menu_load` does (`load_rows`, under the
system page's line 5), and adds a last row, "new", for slot `0xff`. The row is
left out only when `sub_800281c4` finds the card full and there are saves on
it. A row chosen sounds `ui_sound(0xc)` and asks `ui_prompt(s, 7, 9)`, which
offers "yes" and "no" as kind 6 does, over panel mode 9. "Yes" runs
`save_to_slot(slot)` (`0x800203c8`):
1. The card is checked (`card_state`, below): 1, no card, puts up a box; 2,
   a card that takes no file, is offered the format, and refused puts up a
   box too; 3, an error, puts up the "failed" box.
2. The "saving" box goes up (`sub_80020d6c`'s line) and `save_write_slot`
   runs.
3. Its 0 ends it with no more boxes. Its 1 puts up the "failed" box (the same
   as the broken card's), and its 2 the "full" one, wider. Each stays until a
   button.

The boxes are `sub_80020fe8`: `sub_8001eb3c`'s box, but always with the system
page's line 5 for its title. Each line is 0x18 glyphs at x `0x4c`, copied by
its builder from GAME.EXE's data.

**The card's state** is `card_state` (`0x800280d4`), which `save_to_slot`,
`menu_save` (up to ten times while it answers otherwise than 0) and the
title's `read_overlay_arg2` ask. `card_events_open` (`0x80027f2c`, once
from `game_main`) opens four events of the card's, `SwCARD` `0xf4000001`
with `EvMdNOINTR`, their handles at `gp + 0x194` to `+ 0x1a0`; by their
specs, read off the calls, the end of the I/O (4), the time out (`0x100`),
a new device (`0x2000`) and an error (`0x8000`). `card_state` clears them
(`card_events_clear`, a `TestEvent` on each), asks `_card_info(0)` (A0
`0xab`), and `card_event_wait` answers 0, 1, 2 or 3 for the first to come in
that order. On 0 or 2 it makes a file and takes it away again --
`FileOpen("bu00:BASLUS-00255TEMP", 0x200)`, FCREAT, then `FileClose` and
`erase` -- and answers 2 when the open gave -1, else 0; 1 and 3 it answers
as they came. So **0** is a card that takes a file, **1** no card, **2** a
new card that takes none -- unformatted -- and **3** an error; the boxes its
callers put up for each say the same ("memory card is not inserted into
the slot" for 1, the format for 2, "check memory card" for 3).
(`tools/pseudo.py` showed it answering a BIOS call's value until
2026-11-29: TOOLS.md, "Disassembly".) **Against the game's own**
(`tools/against.py card_state`, the BIOS stood in for): 210 of 210 over
every event and descriptor, `godot/card.gd answer`.

**The format** is `card_format_question` (`0x80020560`), then `card_format`
(`0x800285dc`, B0 `0x41` on `bu00:`, 0 when done). The question: "memory
card is not / formatted yet. do you / want to format it?" -- the texts at
`0x8007f590`, `f500` and `f518`, x `0x4c`, y `0x7a`, `0x89`, `0x98` -- under
the system page's line 5 on its plate, over "yes" and "no" as `ui_prompt`'s
kind 6 has them (`sub_80025b24`), in the frame `(0x32, 0x68, 0xdc, 0x51)`,
with the confirm button and "select" at `0x5f` and the cancel and "return"
at `0xa0`, all at y `0xd6`. It opens on "no", and `sub_800221e8($s1, 1)`
reads a pad word a time: UP and DOWN go round the two with `ui_sound(0xc)`
(and the pulse put back, `gp + 0x54`), the confirm chooses with `0xd`, the
cancel cancels with `0xe` -- the first of the four the word has. "Yes"
answers 0, "no" and the cancel -1. `save_to_slot` formats on 0 without
looking at `card_format`'s answer and goes on to the save; on -1 it puts
up "cannot save if memory card is not formatted". **Against the game's
own** (`tools/cardq.py`, over menu1, the pad stood in for): 40 of 40 frames
primitive for primitive after words that turn between the answers, and 100
of 100 runs on scripted words -- the answer, the words it took and the
sounds -- `godot/menu.gd format_page` and `format_press`.

On a formatted card with **no block free** the file is made all the same, for
`FileOpen` asks for no block of it: the emulator's card 1 is such a card -- five
saves, fifteen blocks -- and a recorded session has a save written over a slot of
it (`20261111-190512`, frame 40947), "saving" after "yes" and no question. That is
the emulator's own BIOS; the console's is not tried.

**The card's time.** The BIOS reads and writes a card a frame of it, 128 bytes, in
two vertical blanks, and the box stands meanwhile with everything under it. Clocked
in the emulator over two of the recorded saves and a load, each call at its blank
(2026-12-30):

| | blanks |
|---|---|
| the card started, `sub_80028034` | 147 |
| `card_state`: the wait for the event, its file made and taken away | 1, 8 and 8; with no block free 2 and 2 |
| the directory, `firstfile` | 2 |
| and of each of the game's saves in it, opened and its first `0x280` bytes read | 2 and 10 |
| a save written, `0x6000` bytes | 390 |
| read back, or loaded | 384 |

So "checking memory card" stands three seconds and a half, "saving" thirteen, "loading"
six and a half. The port has the same (`card.gd takes`), but with F4 on.

**The card's boxes.** Ten builders, each a routine of its own, write their
lines into the buffer their caller hands them: 0x1c bytes a line -- x
`0x4c`, y, and the 24 glyphs copied a word at a time from one address. A box
under way has one line at y `0x70`, an answer two, at `0x69` and `0x78`:

```
sub_8002090c  0x70 f470 "checking memory card"     menu_load, menu_save, the title
sub_80020d6c  0x70 f320 "saving"                   sub_800203c8
sub_80020dec  0x70 f5a8 "loading"                  menu_load
sub_8002098c  f590 f5c0 "memory card is not / inserted into the slot"
sub_80020a84  f548 f4b8 "cannot save / check memory card"
sub_80020b7c  f530 f5d8 "cannot save if memory / card is not formatted"
sub_80020c74  f5f0 f608 "memory card is full / insert a different card"
sub_80020e6c  f560 f4b8 "cannot load / check memory card"   (its answer 1)
              f578 f4b8 "data error / check memory card"    (anything else)
sub_8001fe9c  f488 f4a0 "memory card is required / for playing this game"
sub_8001ff94  f4d0 f4e8 "vacant block is less / then required"
```

(addresses `0x8007f...`). The last two are the title's (`read_overlay_arg2`):
a card that will not answer, and one with no saves and too few blocks left.
`sub_80020560`'s question takes `f590`, `f500` and `f518`: "memory card is
not formatted yet. do you want to format it?". **Against the game's own**
(`tools/against.py`): every byte each writes, over every snapshot -- 21 of
21 each, and `sub_80020e6c` 84 of 84 over save_load_slot's two answers and
others; `godot/menu.gd card_box` is all ten.

**In the port** (since 2026-11-26):
* `loot.gd` `_save_point` is the arm. It writes the level into its table as
  leaving it does (`_into_table`), opens the screen, and goes on with the walk
  from the next slot once the screen is down.
* `tools/level3d.py` gives the save points rows, as it gives the readables.
* `menu.gd` `open_save`, `save_list`, `_save` and `save_message` are the
  screen, and `card_box` the builders. Their words come from `ui.json`,
  which `tools/ui.py` reads off the user's GAME.EXE at build time
  (`CARD_TEXTS`).
* `KFCard.check` is `card_state` over the port's card (`card_image`: its own
  card file, else the emulator's first, else a new one, formatted): the
  event is always the end of the I/O -- the card never leaves the slot --
  and the file is made when the card is formatted ("MC" and its size), the
  full card included. A card file that is not a card is the
  unformatted card: the save asks, "yes" writes a new card over it
  (`KFCard.format`) and saves, "no" puts up the box. `write_slot` writes on
  no unformatted card, where it used to make it blank and say nothing.
* `worldcheck.gd` runs the question both ways on a card file of zeroes.
* `worldcheck.gd` runs it end to end on level 0.

### The menus, as they are drawn

Every menu screen is built out of a few routines that file sprites and
POLY_FT4s into the ordering table, against static descriptors at `0x8007e564`
onwards -- 12 bytes each: texture page, CLUT, u, v, width, height. GAME.EXE's
`$gp`, which its header leaves 0, is **`0x8009c214`**: the menu snapshots hold
the colours their frames carry at gp + 0x58 (0x78, the boxes), + 0x5c..0x64
(0x80, the text) and + 0x68 (0x30, the shadow).

```
ui_draw_label    a DR_TPAGE at depth 4; each glyph g twice, at (x - 1, y - 1)
                 in the text colour at depth 2 and at (x, y) in the shadow's
                 at depth 3; 7 apart, 7 x 15 cells of page 29, u = (g & 15) * 8,
                 v = (g >> 4) * 15. The glyphs are the game's alphabet, a..z 0..25
ui_draw_number   the same from a column at u 238: codes under 11 at v = 15 * c,
                 the rest at u 245 (0x13 is the 'x' of "x 2")
ui_label_plate   a quad of the record's size at (x - 6, y - 6), depth 50
ui_frame         pieces 9..17 of 0x8007e588: 33-square corners, edges in 28s
                 and what is left; top row, bottom row, middle rows 28 high --
                 a frame lower than 66 draws one middle row at a negative
                 height, flipped, over the top row's foot. Depth 50
ui_panel         a list: the title and its plate, the rows from (x + 13,
                 y + 8 + 16 * row), the mode's columns (1: "x N" at x + 0xe9),
                 the frame of 0x10a by rows * 16 + 12, the selected row's bar
                 (piece 8, depth 49) pulsing with gp + 0x4c, and the legend --
                 ui_button (16-square, page 28) and ui_small_text (8 x 8 ASCII)
```

Order is the ordering table's: the deeper drawn first, and within a depth the
one filed last first. **`tools/ui.py` draws the "use item" screen this way and
reproduces its 116 2D primitives in both buffers of `inv1` and `inv2` exactly**
-- read back by `tools/gpuframe.py`.

**Using a thing.** The menu (`pause_menu`, on the menu button while no swing
is under way) offers use item, use magic, equipment, status/records, storage
and system. "Use item" (`0x8001aa84`) lists the things 95..149 in inventory_a
(`item_list`); choosing one of 104..120 eats it (`item_consume`, `0x8001b254`):

| thing | |
|---|---|
| earth herb | HP + 50 |
| antidote | the poison gone, HP + 15 |
| herbal liquid | HP to the full |
| dragon crystal | HP and MP to the full; `sub_8001b4f8`: the poison, the paralysis and the slowing gone, the slowing held to 0x40, the curse and darkness timers held to 0x40 with their levels 0 |
| blood stone | clears 0x801b2568, holds turn_slow_timer to 0x40, and `sub_8001b594`/`sub_8001b564` hold the curse and darkness timers to 0x40 with their levels 0 |
| moon stone | MP + 40 |
| blue potion | HP + 100, a crystal flask back |
| gold potion | HP + 200, MP + 100, a crystal flask back, and the same cures as the dragon crystal (`sub_8001b4f8`) |

Its own arm is held whole to the game's own (`tools/against.py
item_consume`, 420 of 420 cases over the snapshots, 2026-12-22): the counts
wrapped to 16 bits and held to HP and MP at their most, the three timer
clamps signed as the game reads them, each thing one fewer, the flask back
from either potion, and `ui_sound(9)` at the end; the port's
`player.gd item_consume` and its three helpers `_cure_conditions`,
`_curse_hold` and `_dark_hold`.

and then `use_item` runs for it, whose last step is the level's own entry 2
and, when nothing has answered, "Nothing Happens" (below, "A thing used").

The choice itself goes through `ui_prompt` (`0x80024c70`) of kind 0: two
answers, "use" at (45, 58) and "cancel" at (45, 84), each on a 54-wide plate
(piece 1), the chosen one lit with the pulse and the other dimmed
(`sub_80026158`: the text colour 0x57) -- over the list, drawn again with the
two-button legend (mode 1 | 0x8000). The pulse is `frame_begin`'s: gp + 0x4c
goes round 0..0x5f one a frame, and back to 0x30 when the choice moves. The
main page is `sub_800252f4`: the six lines of page 0 on 118-wide plates, the
chosen one lit, the two-button legend.

Behind it, every frame, **`ui_status_page`** (`0x800227ec`): two records on
the stack, a label's (x, y, glyphs) and a number's, moved down and written
over in place as it goes. At x `0xa3` from y `0x24`, 17 lines apart:
"EXPERIENCE" and `player_exp` in seven digits at `+0x4d`; "LEVEL" and the
level; "HP" (glyphs 7, 15 written over the record) and HP, a stroke (number
code `0x14`) and the maximum at `+0x3f`, `+0x5b`, `+0x62`; "MP" the same;
"PWR·WIS" (the immediates `0f 16 11 3b 16 08 12`), the effective stat in five
digits at `+0x46` and `0x801b2530 + 1` -- which only the wise fruit raises,
to 4 -- in four at `+0x62`, with a dot (`0x3b`) at `+0x69`; "MAG", and from x
`0xc6` the five working skills in six digits, 15 lines apart in pairs `0x31`
across, each over a 14-square icon of page `0x1d` at v `0xc0` (`ui_prim_*`,
depth `0x1e`): u 0, `0x10`, `0x20`, `0x30`, `0x40` under the CLUTs `0x7d04`
to `0x7e04`, for skills 4, 0, 1, 3, 2. Drawn, the icons are a sun, a flame, a
rock, a whirlwind and a drop -- so skill 4, the one a new character has, is
light, and 0 fire, 1 earth, 2 water, 3 wind. Then "CONDITION" and, at
`+0x38`, the first of paralyse (`0x801b2568`), curse (`0x801b255e`), slow
(`turn_slow_timer`), poison (`poison_frames`), dark (`0x801b2562`) that is
set, or "NORMAL"; "GOLD" and the gold; and `ui_frame(0x9b, 0x1a, 0x8d, 0xb4)`
round it all. `tools/ui.py status_page` draws it, and the snapshot `menu1`
holds it to the game: both buffers, **428 of 428 primitives** each, are the
main page the model draws out of the snapshot's own figures, line 0 lit.

**In the port** (`godot/menu.gd`) the menu button opens the main page, the
status page behind it; "use item", its list, the prompt and eating are there,
drawn by a transcription of the same routines -- 17 of 17 screens give
`tools/ui.py`'s primitive lists, and the use-item ones give the game's own
frames. "Equipment" is there too (below); "use magic", "status/records",
"storage" and "system", the chosen thing's model turning in "use item"
(`0x80025be8`) are not yet. What a thing does once chosen is `use_item`,
whole (`godot/useitem.gd`, the next section).

**USE and the menu's button: `sub_800305d8`.** Both are one routine, which
`player_controller` calls at `0x80031c04` -- the end of the arms for the
states 0 and 4 (after `player_vertical`), 3 (after `player_move`), 5, 0x10
and 0x12 (the stun's, once the tilt spring has run), and never for 7, 8, 9
(a scene) or 0x11 (dying), whose test at its head is never true from there.
USE newly down -- `buttons & bind_use` and not `buttons_prev & bind_use`,
the slot at `0x80081876` -- runs `object_interact(&player_pos,
&player_pitch)`; then, on the same frame, the menu's slot (`0x80081872`)
newly down with no swing under way (`swing_clock` -1) brings the menu up:
`render_frame_bare`, then `res_upload_wait` and `level_load` round and round
while `level_change_busy` is 1 and `0x8018faeb` is 0 (a crossing's load
still streaming), `map_mark_seen`, `sub_800290d8(current_level_block)`, and
`pause_menu`. Its answer: a thing (0 up) is `render_frame(0, 0)` and
`use_item(&player_pos, &player_pitch, thing)`; -2 is `game_exit` 2 (QUIT
GAME); -3 is `save_loaded_fixup` and `level_enter_anew(b0, b0, b0,
0x8018fadb, 0x8018fadc, 0xff)` over the block the load put back; anything
else -- -1, and a spell, which `pause_menu` casts itself and turns into -1 --
nothing; and `clear_movement_state` after every one. **In the port**
(`godot/player.gd`): `use_and_menu`, `pause_calls` and `menu_answered` say
the calls, and `_use_and_menu` makes them on the port's nodes from the
player's frame, where the game makes them -- USE had been read by `loot.gd`
and `doors.gd` on every rendered frame, in any state, the dying and a
scene's walk among them, and the menu by `menu.gd` without `map_mark_seen`.
Against the game's own run over every snapshot with its callees stood in
for (`tools/against.py sub_800305d8`), 420 of 420 cases, the calls in
order and `game_exit`; the wait for the load, which the port's whole level
never has, is one call there. `clear_movement_state` is whole too
(`player.gd clear_movement`, 420 of 420 against the game's own,
`tools/against.py`): the speed magnitude `0x801b264a` zeroed beside the four
rates, and `buttons_now` masked down to the attack, action, use and map slots
(`0x80081870`, `74`, `76`, `80`).

**The PAUSE screen: `sub_8001a634`.** Earlier in the same frame, whatever
the state, `player_controller` reads the pad (`0x80031120`) and tests two
slots *held*, not newly down: the map's calls `sub_80019f58(3)`, which
returns at once, and the pause's (`bind_pause`, `0x80081882`, START, which
the options screen never writes) calls `sub_8001a634`. That one stands over
the frame on the screen (`sub_80027198`); with the music on (`0x801b25dc`)
and playing (`0x801b0a04` 1) it cues the music off, `cue_sound` of what
plays (`0x801b0a08`); `ui_sound(0xc)`; waits for every button to be let go
(`pad_wait_release`); then draws two frames at a time -- the plate of
`0x8007e5a0` at (0x6a, 0x71), and "pause" (gp + 0x6c, `0x8009c280`) in the
small letters, shadowed, at (0x8c, 0x74) -- and reads a word
(`pad_read_latch`) after each two, until one holds the pause's slot; then
`ui_sound(0xc)`, every button let go again -- so the START that ended it is
not read as a new pause -- the music cued back on the same test
(`0x80067acc`), and `sub_80027310(0)`. Nothing clears the movement: the
speeds go on as they were. `tools/pausescreen.py` runs it over menu1: 40 of
40 frames and 100 of 100 runs (the words, the sounds, the music's two cues)
against `godot/menu.gd` (`pause_screen`, `pause_frame`, `pause_press`,
`pause_music`; the port plays no music, so nothing there is cued), and
`godot/pad.gd wait_release` reads nothing until every button is up.

**The menu's hidden readout: `sub_8001a9dc`.** `pause_menu`'s main page,
after each word `sub_800221e8` takes, reads the pad again (`PadRead(1)`,
`0x8001a8e8`) and keeps R1 (8) and L1 (4); while both were held, each of
the two frames that follow draws, before the status page, one number in
the menus' figures at (0xf7, 0xd2): the level loaded (`0x8018fadd`) times
10000, plus the player's cell across (`player_pos >> 11`) times 100, plus
the cell along -- six figures with leading zeroes, `number_digits(v, 6, 1,
0)`, so a level past 99 loses its first figure. It is nowhere in the
manual: a place readout left in. Against the game's own over menu1, 40 of
40 frames over levels and places strewn (`tools/pausescreen.py`,
`godot/menu.gd cell_readout` and `readout_test`).

### A thing used: use_item whole

**`use_item(pos, angles, item)`** (`0x8005cbe0`) is what a thing does once the
menu has closed on it (`player_turn`, `0x80030708`, hands it `player_pos` and
`player_pitch`, so `angles[1]` is the facing). It clears its answer,
**`use_answer`** (`0x801ba984`), switches on `item - 0x65` (61 arms from
`0x800131a0`) and ends, whatever the arm, by calling the level's own entry 2
(`level_hooks + 8`, with the angles and the thing), announcing `0xa` --
"Nothing happens" -- unless the answer was set, and `clear_movement_state`.
find_object is always asked from the feet, `0x320` past the type's reach,
`0x6a4` as the point's height, within `0x200` of the facing.

| thing | the arm |
|---|---|
| truth glass (`0x65`) | the creature in sight (`sub_8004d3c4` from the feet along the angles, reach `0x1f40`, cones `0x1f4`, no noise) **on the player's floor** shows `ITEM.T 0x10e + its model` (`+1`) -- "Mantrap: a gigantic, carnivorous plant ..."; else find_object's first object, when it is slot 11 of block `0x11` (its `+0` not 0), `ITEM.T 0x131` -- Orladin, the master Archmage, the portrait on level 17; else the first object of a class-`0xe2` type (type 297, five or so a level) whose `+0x40` is that floor and whose rectangle -- cells `+0x14 >> 11`, `+0x1c >> 11`, `+0x38` by `+0x39` -- holds the player's cell: `ITEM.T 0x32a + its +0x3a`, the area's name and story ("Lake Noel ...") |
| the eaten things (`0x68..0x6d`, `0x77`, `0x78`) | answered: `item_consume` has eaten them |
| verdite (`0x6e`) | taken; every skill + 1 from 4 down |
| the crystals (`0x71..0x75`) | taken; their skill + 1, three times |
| the power fruit (`0x6f`) | stat 36 + 1, three times -- **not taken here** (item_consume has) |
| the wise fruit (`0x70`) | `0x801b2530` + 1 up to 4 -- not taken here either; at 4 "Nothing happens" |
| crystal flask (`0x76`) | find_object's first object: a fountain of **type `0xfe` fills it with a blue potion** (`0x77`), one of **type `0xfb` with a gold one** (`0x78`); given, announce `0xc` and the flask taken; the pack full, give_item's own "can't carry" (`0xb`) and the flask kept. Fountains: `0xfe` on levels 2, 3, 4, 5, 7, 10, 11, `0xfb` on 1, 6, 9 |
| `0x80` | on block 6 find_object's walk on to one of the two statues (slots `0x5b` and `0x53`): the needle taken and the statue's scene run -- the creature it stands for woken, the statue gone, story byte `0x801ba9ab` or `0x801ba9b0` (below, "Block 6's statues"); else taken, and **`bonus_skills_timer` (`0x801b2578`) 900 frames** -- five on every working skill, which player_recalc_stats reads |
| Ichrius' eye, wings, crown (`0x82..0x84`) | **`warp_to`** (`0x8005c864`) with record 1, 6, 9 -- a warp to a fixed place of a level (below, "The warp") -- not on blocks `0x19` and `0x1b`, nor while a change to one is under way; ids `0x96..0xa1`, which nothing holds, the same with `item - 0x96` |
| the seven keys | each object find_object finds in turn has the key tried on it (`key_test`): 1 the sound (`sound_key_fits`), 3 or 4 "Wrong key!" (7), else the next |
| Orladin's key (`0x88`) | every object found: a type-`0xa2` lock that asks for it (`+0x38` `0x88`) becomes `0xfe` and the key is taken; a free type-`0x102` pedestal (`+0x38` `0xff`) holds the key's number, state 0, the key taken and **the key's own object made in the gold ring** (find_free_slot(`0x15e`, 10, drop_count_gold), init_object_record, its type `0x88`, `+0x3c` the count), the pedestal's `+0x39` its place; anything else a 3 from key_test "Wrong key!". Seals on levels 14, 16, 17 (opcode `0x17`), pedestals there too (opcode `0x1a`): below, "What Orladin's key opens" |
| Silviera's key (`0x8d`) | "Keys" above: the first object only |
| the rest | nothing of its own |

Each step that raises a figure under 1000 calls `skill_unlock`, the stats and,
the first time, a banner (`0xd`, `0x12 + k`, 1, 2); **skill_unlock answers
too** when it unlocks a spell (`0x80029fb0`, with its own banner 3), so a
crystal that brings a spell says only "new spell". At 1000 the figure is 999
and the step says nothing.

**The floor** is the same two ways everywhere it is asked: **`player_layer`**
(`0x801b2644`) is collision_layer_offset, 0 or 5, as `player_horizontal` takes
a step (`0x8002e590`) -- 5 from new_character and the crystal's revive, 5 or 0
from the teleports by their record's `+0x36` -- and use_item reads it as floor
2 (not 0) or 1; a creature's **`+3`** is the same 2 or 1, from its home's `+6`
when it wakes (`actor_spawn`, none for category 3) and then every frame
`actor_move_vertical`'s collide_surface layer (`0x8004e3b4`, and the free
fall's step at `0x8004e680`); a class-`0xe2` rectangle's `+0x40` is its
placement's `+0`, which the loader moves there (`+0` then 0).

`give_item` returns 0 when it gave and 1 when the pack was full -- the
pseudocode reads it as the level hook's answer, which it is not: `move $v0,
$zero` follows the hook's call.

**Checked against the game's own.** `tools/useitem.py --check` runs GAME.EXE's
`use_item` with `tools/mipsrun.py` over every level -- its objects as its own
load_object_placement leaves them, the snapshot's creatures -- the player put
in front of fountains, locks, pedestals, the rectangles, slot 11 and the
creatures, the thing, the pack, the skills, the spells, the floors and the
counts at random: **2800 of 2800 runs** give the model's calls in order
(announce, load_entry, sound_key_fits, player_recalc_stats, pedestal_put_key,
the level's entries 2, 6 and 11, the warp, clear_movement_state), its answer,
pack, skills, stat 36, `0x801b2530`, the timer, the spells, the story flags and
all 396 object records byte for byte -- the game's find_object, key_test,
sub_8004d3c4, player_in_rect, take_item, give_item, skill_unlock,
find_free_slot and init_object_record running. Every arm's ways are among
them: 151 creatures', 76 slot 11's and 553 areas' pages, 77 flasks filled and
8 refused, 47 keys that fit and 27 that did not, Orladin's on its locks and
pedestals, 26 figures that brought a spell. `0x80` on block 6 is run apart
(below, "Block 6's statues").

**In the port**: `godot/useitem.gd` is the routine over a world loot.gd hands
it (`use_item`, `views`): the self-test holds it to 336 of the model's runs
(calls, answer, pack, figures, objects). The pages are `read/N.png` (N the
entry less `0x96`, as a sign's), which `tools/useitem.py` writes for the
level's creatures, rectangles and slot 11. `player.gd` keeps the floor
(`layer`), `actors.gd` and `ai.gd` a creature's (`floor`). Not in the port:
entry 2 of levels 4, 8 and 17; the levels' entries 6 and 11, which
give_item and take_item call, are in KFItems (below, "A thing into the
pack"). What Orladin's key
leaves -- the seals, the pedestals and the key's own object -- is the next
section but one.

### Block 6's statues

The needle (`0x80`) used on block 6 sends find_object on, object by object
(the next from the slot after each it finds), until it finds slot `0x5b` or
`0x53` -- two statues of types `0x12c` and `0x12d`, each standing exactly
where a creature of the level's has its home: slot 3 (kind 10, model 27,
its radius and height the type's 100 and 1800) and slot 58 (kind 12,
model 52, 1000 and 2125). The answer is 1 and the needle taken, and
`use_item` runs the statue's scene itself, inside the call
(`use_item+0x2f0` for `0x5b`, `+0x42c` for `0x53`):

1. The creature's category (+0) 2 and state (+9) 0 -- category 2 wakes on
   its chance alone, with no "too near" -- and `0x53`'s switched to its
   kind's entrance (`actor_switch_op` 0x15, the kind's first behaviour).
2. Frames of the game: `actor_tick_driver`, the uploads and `render_frame`,
   until +9 is not 0 -- `0x5b`'s asking after the first, `0x53`'s before it
   and zeroing the creature's clock (+0x18) after every pass.
3. `res_wait`; the creature's +0x15 -1, +0x16 0x1000 (its light) and +0x13
   5 (its semi-transparency); the statue's +0x10 0x400 and +2 5.
4. Sixteen frames drawn (no `actor_tick_driver`), each meant to step
   +0x15 down by 8 and the statue's +0x10 up by 0x100 and its scale
   (+0x2c, +0x30) by 8, the creature's +0x16 down by 0x100, while +0x15 is
   above 100 (`0x5b`) or 0 (`0x53`) -- and else to put it there. +0x15 is
   read signed and starts at -1, so every frame puts it there and nothing
   steps: the statue stands at 0x400 and the creature at 0x1000 throughout.
5. The creature's +0x16 0x800, +0x13 0, category 1 -- the one
   level_state_write keeps -- the statue's type `0xff`, and story byte
   `0x801ba9ab` (flag `0x23`) or `0x801ba9b0` (flag `0x28`) 1.

The level's entry 5 reads the two flags as the level comes in
(`levelin.gd`): unset, the creature's category 8 (`0x5b`'s slot 3 with
categories 1 and 8 for slots 0 and 1, `0x53`'s slot 58), which nothing
wakes; set, the statue's +0 0 (object 91 or 83), which neither the view nor
object_collide takes.

**Checked against the game's own.** `tools/useitem.py --statues` runs
GAME.EXE's `use_item` on level 6's objects with the scene's frames stood in
-- `actor_tick_driver` waking the creature on a frame the case picks,
`render_frame`, the uploads and `res_wait` counted -- the player round a
statue or anywhere, facing it or not, on block 6 or another, holding the
needle or not: **120 of 120 runs** give the model's calls, answer, pack,
story bytes, all 396 object records, the creature's state, +0x13, +0x15,
+0x16, clock and behaviour (+0xe, +0xf, +0x10, +0x60) and the frames
ticked and drawn. Planted: sixteen frames made fifteen, `0x53`'s clock left
alone, or the wrong story byte each fail.

**In the port**: `useitem.gd _statues` is the walk and hands
`["statue", slot]` on; `loot.gd` passes it to `actors.gd statue_scene`,
which holds the world (`KFGame.modal`) while `_process` runs the scene's
frames (`statue_begin`, `statue_frame`: `_pass` for `actor_tick_driver`),
and at the end `loot.gd object_gone` writes the type where the port keeps
it -- the find row, the statue's node of its own (`fNNN`: level 6 is in
`tools/level3d.py`'s FREED) hidden, its circle out of `object_collide`. A
statue's +0 put to 0 as the level comes in hides it the same way. The
self-test holds `statue_begin` and `statue_frame` to the model's scene
(`statue scenes`) and `_statues` to its walk. The game runs the tail
(the level's entry 2, `clear_movement_state`) after the scene; the port
before its frames. The statue's fade does not show: the objects' light is
baked (BACKLOG.md).

### The warp: warp_to

**`warp_to(i)`** (`0x8005c864`) puts the player at one of fourteen fixed
places, **`warp_records`** (`0x800130f0`, eight bytes each, copied to its stack):

```
+0  the level -- 0xff none        +3, +4  the cell x and z
+1, +2  the block's bytes 3, 4    +5      the height, in 128s
+6  u16 the facing, negated
```

Records 0..11 are one place on each of levels 0..11 but 8 (level `0xff`),
12 is level 27's and 13 level 24's. For a record below `0xc`, or `0xd`, a
level of `0xff` returns at once; else **fade_frames** (`0x80046c00`: frames of
the game with screen_fade at `(s * s) >> 16`, `s` from 0 to `0x1000` by
`0x100`) to white -- mode 1 adds, below "The screen's fade" -- and
`actors_retire_marked`. (This said "to black" until the quad was read: the
death's fade takes away, the warp's adds.) Then the level is loaded
(`res_upload_wait`, `level_load`, until `level_change_busy` is 0),
**object_trigger** asked for the record's level -- `(L, L, L, ff, ff)` from
another block, and on the one in hand only `(ff, ff, L, ff, ff)` and
`spawn_anywhere` 1 -- and loaded again. The player: `player_state` 0, the
view's additions (`0x801b2620..24`) 0, `view_angles` the eight bytes from
`player_pitch`, the place the cell + `0x400` across and along, the height
`-(+5 << 7)`, the facing `-(+6)` into `player_facing` and the view's yaw.
Record `0xd` sets the pitch to 0 and stands `0x7d0` along instead of `0x400`,
and nothing more; the others fade back (`fade_frames(1, 0x1000, 0x1000, 0)`,
`res_wait`, `fade_frames(1, 0x1000, 0, -0x100)`, `screen_fade(0xff, 0, 0,
0)`) and ask object_trigger for `(ff, ff, ff, +1, +2)` -- the place's sound
banks, as the block's bytes 3 and 4 are for a crossing (level 4's `13, 15`).
Below `0xc`: `0x801b25ee` 1 (which the walk found no reader of: the levels'
own entry 3 read it -- "The trigger rectangles", below),
`use_answer` 1 and the stats. Last `view_tilt` 0.

`use_item` asks it for Ichrius' eye, wings and crown: **record 1, level 1's
cell (32, 14); 6, level 6's (34, 67) facing `0x800`; 9, level 9's (39, 56)
facing `0x800`** -- the things stay in the pack. `cutscene_step` asks for
`0xc` (level 27) and `level_overlay_tick` for `0xd` (level 24, while
`0x801ba9ee` is set).

**Checked against the game's own.** `tools/useitem.py warp_check` runs
GAME.EXE's `warp_to` over `a1`, every record from its own block and from
others, the fields it writes drawn at random, `level_load` standing in to end
a change at once and object_trigger, the fades, `actors_retire_marked`,
`res_wait`, `screen_fade` and the stats logged: **280 of 280** runs give the
model's calls, arguments and all, and its 21 fields. In the port
`crossing.gd _jump` clears both `player.tilt` (0x801b2618) and `player.scene_tilt`
(0x801b2620..24), as warp_to does, with the view's angles following the
record's pitch, facing and roll; the pads' warp keeps its tilt (`tilt` false)
and clears its additions.

### A creature caught dying as the player goes: `actors_retire_marked`

`warp_to` (`0x8005c958`) and the pads' warp (`0x8004a384`) call it once their
fade out is done, and `player_controller` (`0x80031d70`) as the crystal
revives. It walks the 200 slots and takes every one whose category (`+0`) is
1 and which is up (`+9` 1), whose word at `+0xc` has `0xf003` in its top
half -- the running opcode (`+0xe`) 3, the death, in its phase `0xf0`,
running -- and whose `+0x70` is not 0 (0x63, a part whose leader died, among
others) or whose clock (`+0x18`) is past `0x800`: for each, the level's own
entry 19 (`level_hooks + 0x4c`, "What a level does when a creature dies"),
then `actor_retire` (`0x8004b770`): `+9` 3, gone for good, and
`actor_stand_at_home`. So a category-1 creature the player left dying is
dead on the next visit and in the save, its death's drop and flags done,
where without it the leaving would have written it as up and it would come
back. The port's (`actors.gd retire_marked`, `crossing.gd _fading`,
`player.gd _dying`) is held to the game's own over every snapshot's
creatures strewn, the hook stood in (`tools/against.py`, 210 of 210, every
byte of the table and the calls in order); put back, the clock's bound at
`0x800` fails 14, the `+0x70` test dropped 110.

**In the port**: `godot/useitem.gd warp_plan` is what it leaves in the port's
terms -- the block after the two triggers (a `ff` keeps the byte in hand, as
the crossings' do), the level, the place, the facing, the pitch, the answer --
55 of 55 plans as the model's in the self-test, the fades' arguments among
them; `godot/crossing.gd warp` runs the fade out, the world held, puts the
player down there, on the level in hand with `spawn_anywhere`, or loads the
other level's world and carries the player over as a crossing does, and runs
the fades back there. Not the two other callers' scenes.

### The screen's fade

**`screen_fade(mode, r, g, b)`** (`0x8003d624`) only keeps its four bytes
(`0x801aeafa..0x801aeafd`), and `render_flags_reset` (`0x80034180`, second in
game_main's frame) puts the mode back to `0xff` every frame: whoever fades
says so every frame. **`screen_fade_draw`** (`0x8003d568`, render_frame's
seventeenth call) draws nothing for `0xff`, and otherwise one POLY_FT4 over
the screen through **`prim_ft4_rect`** (`0x8003ccfc`):

```
corners   (0, 0) (0x140, 0) (0, 0xf0) (0x140, 0xf0)
texture   u 0..0xf, v 0xa0..0xaf of the 4-bit page at x 768, CLUT 0x7a8d
          (208, 490) -- every texel index 0, CLUT[0] 0xffff: white, STP set
tpage     0x0c | (mode & 3) << 5: the blend -- 0 half and half, 1 adding,
          2 taking away, 3 adding a quarter
colour    (r, g, b), code 0x2e (semi-transparent)
depth     1 with the mode's bit 0x80 -- over the panel -- else 0x40, under it
```

so the GPU puts `(31 * c) >> 4` of white's 248, held to 255 each channel, onto
the screen by the mode's blend. It keeps five of those bits and dithers what
it drops, for both DRAWENVs have `dtd` 1 (`0x801a91d2`, `0x801a922e`, set by
`sub_80035394`): a fade of 4 of 128, 7 of 248, is under one step of the five
bits and yet there, on some of the dots. The port, which has eight bits and no
dots, takes the 7 as it is (until 2026-12-27 it cut it to 0). The death's fade (`0x82`, 0 to `0xff` over
frames `0x20..0x40` of state `0x11`) takes the screen down to black over
everything; **warp_to's (`1`) adds white under the panel** until the screen is
white -- `fade_frames(1, 0, 0x1000, 0x100)`: v 0, 1, 4, 9 .. 225, `0xff`,
white from the twelfth frame -- and after the move one frame at `0x1000` and
seventeen back (`fade_frames(1, 0x1000, 0, -0x100)`), then `screen_fade(0xff,
0, 0, 0)`. **`fade_frames(mode, from, to, step)`** runs those frames as frames
of the game with nothing else in them -- screen_fade, `res_upload_spu`,
`res_upload_vram`, `camera_pose`, `render_frame` -- s from `from` by `step`
to `to`, both in: the world stands while the screen changes.

**Checked against the game's own.** `tools/fade.py` runs GAME.EXE's
`screen_fade` and `screen_fade_draw` after the menus' `frame_begin` over every
snapshot, every blend with and without bit `0x80`, `0xff`, the colour at
random, and reads the ordering table back: **840 of 840** quads are the
model's -- corners, UVs, CLUT, page, colour, code and depth; the texture is
index 0 and CLUT[0] `0xffff` in 19 of 19 snapshots' VRAM; and the game's
`fade_frames` over `a1`, the four routines it calls logged with the bytes
they find, **40 of 40** runs (433 frames), warp_to's three among them.

**In the port**: `godot/game.gd` keeps the bytes (`KFGame.screen`,
`screen_fade`), `fade_frames`' bytes and `fade_quad` -- the self-test holds
them to `tools/fade.py`, 117 of 117 -- and `player.gd _screen` draws the quad
every rendered frame as a rectangle with Godot's blend for the mode (mix at a
half, add, subtract, add a quarter), on a layer under the panel or, for bit
`0x80`, over it; `_render_flags` puts the mode back each tick. The dying
fades with it now, by subtraction -- it laid a black rectangle at a rising
alpha, a mix the game does not make.

### What Orladin's key opens: the seals and the pedestals

Levels 14, 16 and 17 have nineteen **seals** (type `0xa2`, opcode `0x17`)
and eighteen **pedestals of Orladin's** (type `0x102`, opcode `0x1a`), and
use_item's arm for the key leaves each to its own arm of
`object_interpreter`.

**A seal** (`0x8004847c`) holds two objects: its `+0x3a` names a thing
(class `0x40`: a crystal, verdite, a fruit, another Orladin's key ...) and its
`+0x3c` a model of Orladin's key placed `0x7530` below the floor. It switches
on `+8` through eight arms (`0x8001244c`), its count the byte at `+0x40`:

```
state 0   +0x38 0xfe (an earlier visit's): opcode 0xff, +0 0, state 8 -- off.
          Else the thing hidden (object_mode 0, then 3 with 0, the chests'
          path at 0x80048b38), state 1
state 1   +0x38 0xfe (use_item): the thing back (object_mode 1, the seal's
          +0), the count 0, the key's +0x38 0, its height - 0x7530, its +0xe
          -0xb4, state 2
state 2   the count + 1: the key at the seal + fixed_madd((0, -0x200, 0),
          (0, 0, 0), count * 0x1000 / 0x28), both turned by the seal's
          angles (0x8009c2f4, 0x8009c2fc), its yaw + 0x100; at 0x28
          object_sound(seal, row +0xf), the count 0, state 3
state 3   the count + 1; at 0x15 state 4
state 4   +0x10 0x400, +5 0x32 and +2's low bits 5 -- the seal's and the
          key's -- state 5
state 5   +0x10 + 0xc0 under 0x1000; then the key's opcode and type 0xff and
          its +0 0, +0x10 0x1000, the seal's +0 0, the count 0, state 6
state 6   the count + 1: under 0x20 the thing 0x30 higher; at 0x20 its
          opcode 0x10, its +0x40 its height, state 7
state 7   object_mode 2 (the thing free to take) and 3 with 0; the seal's
          opcode 0xff, state 8
```

`+2`, `+5` and `+0x10` are how `render_walk` draws a record
(`draw_model_plain`'s stack arguments `0x2c`, `0x24` and `0x28`): `+5` other
than `0xff` names a second lighting class -- `tile_look`, 0x74 bytes each --
which the model's own is blended towards by `+0x10` over `0x1000` (the light
matrix, `0x800171b0`; the fog range and the background colour by
`fixed_madd`), and `+2`'s bit 2 sends the model to `model_prims_semi`, the
semi-transparent walker, with `+2 & 3` as the rate -- 1, adding. So the key
rises into the seal turning for 0x28 frames, waits 0x15, the two fade
towards class `0x32` for sixteen and are gone, and the thing lifts `0x5d0`
in 31 frames. Both of `render_walk`'s object draws, `draw_model_lit` and
`draw_model_plain`, take `+2` as their draw flags (`0x800414a4`); the port
lit the fade's class all along (`walk.gd light`) and since 2026-12-24
draws such an object on its materials' added twins too (`walk.gd semi`,
`worldcheck.gd _semi_object`). The levels' code takes some away in loops of
its own, sixteen render_frames inline -- a scene's objects
(`KFScenes.fade_out`), level 9's bridge, level 15's dissolve -- and the
port ran them at once; each frame's records are kept now
(`KFLevelIn.frame`, the calls left as they are) and `loot.gd` plays them
over at the game's 15 a second with the world held, the records as the
code left them put back after the last.

**Opcode `0x10`** (`0x8004b1d4`), which nothing places, is what the seal
hands it: `+0x26` + `0x80` a frame and the height `+0x40` plus
`game_sin(+0x26) >> 6` -- it turns, and bobs 64 up and down every 32
frames, until it is taken. `object_mode` 0 hands a thing the same opcode when
its `+0x39` is 0 -- no chest's contents in the game have one.

**Orladin's pedestal** (`0x8004b000`) asks `object_use_state` with the key
(slot 350 + its `+0x39`), `(0, -100, 300)`, `(0, 0, 64)` (`0x8009c328`,
`0x8009c330`), 0 and 20 -- as Silviera's pedestal asks with its own two;
`object_use_state` lays a key of type `0x88` on its side (`+0x24` `0x400`,
`+0xe` `0x64`) and gives `0x85` a `+0xe` of `-0xdc` -- and on its answer
the key's `+0x38` is 0 (it is never taken back), the object `+0x3b` names
ORs `+0x3a` into its lock, and state 3; then state 3 sets the fade's bytes on
both, state 4 adds `0x100` to both `+0x10` until `0xfff`, and state 5 makes
both types `0xff`, state `0x63`. The pedestals' `+0x3a` is 3 and `+0x3b` a
gate (type `0xb3`, opcode 2) whose lock is `0xfc`: with the bits it is
`0xff`, which USE opens ("A gate"): one key, one gate. Level 14 has nine
of them, 16 three and 17 six -- its 47, 51, 68, 86, 87 and 88 serve gates 10,
8, 12, 15, 14 and 13.

**Checked against the game's own.** `tools/seals.py` runs GAME.EXE's arms
with `tools/mipsrun.py` over each level as its own `load_object_placement`
leaves it: every seal from its first frame, opened a few frames on, and once
opened from the start (an earlier visit) -- **7600 of 7600 frames**, 38 runs,
every field of the seal, the thing and the key, and the sounds, the bob 84
frames of each; every pedestal three times, the key made in the gold ring as
use_item makes it (the game's `init_object_record`, the ring's place at
random) -- **3240 of 3240 frames**, 54 runs, every field of the pedestal and
the key, the gate's lock, the sounds. `object_mode`, `vec_rotate`,
`fixed_madd`, `game_sin`, `object_use_state` and the levels' own entry 9
(`jr $ra` on all three, for the key's opcode `0x70`) run as the game's.

**In the port** (`godot/loot.gd`): the seals, what they hold and the keys
below them, and Orladin's pedestals are rows of their own (`kNNN` nodes,
`tools/level3d.py loot_slots`), stepped by `seal_step`, `bob_step` and
`orladin_step` -- the self-test holds them to `tools/seals.py`, 975 of 975
frames -- and use_item's key object is made in the gold ring from the `q136`
node. **Not drawn: the fade** -- the port shows the seal and the key whole
until they go, rather than semi-transparent and lit towards class `0x32`;
nor the sound, nor `+0xe`.

**Found with it, and fixed: a chest opened and left full hid its thing for
good.** `tools/level3d.py` wrote what a chest holds as the first frame leaves
it -- hidden -- and the port ran the first frame again; after a visit that
opened the chest the record says `0xfe`, the lid's state 0 does not hide,
and in the game the thing lies there to take, where the port kept it hidden.
The rows carry the loader's `+0` and `+0x38` now (`objload.Load.loaded`),
and `loot.gd` runs the first frame itself after the level's record.

### The levels' own use of a thing: entry 2

Whatever its arm did, use_item ends by handing the level's own code -- entry
2, `level_hooks + 8` -- `player_pos`, `player_pitch` and the thing
(`0x8005d75c`). Levels 1, 2, 4, 5, 7, 8, 17, 20, 23, 25 and 27 have one, and
all eleven are read:

| level | the thing | what its entry 2 does |
|---|---|---|
| 5 | varde's key (`0x66`) | on find_object's first object, if its opcode is `0x53` and the thing its `+0x3d` names (under `0x97`) is held -- the key itself, on all seven of the level's type-`0x12c` objects -- while its clock `+0xa` is 0 or at `0xfff`: its `+8` 1, answered |
| 7 | ichrius' key (`0x85`) | on the first object: none -- answered, banner `0x23`; the type-`0x140` pedestal (slot 12, opcode `0xa7`, cell (66, 9)) with the player facing it (facing + `0x800` within `0x100` of its yaw) and its `+0x38` `0xff` -- the key's number, `+8` 0, answered, the key taken and `pedestal_put_key`; anything else key_test, 3 "Wrong key!" |
| 20 | fairy fossil (`0x7e`) | in cells `0x26..0x28` by `0x10..0x11`: with the moonlight sword (`0x7d`) held and story flag `0x56` 0 -- the flag 1, `0x57` 0, the fossil taken, answered; without the sword and the flag 0 -- banner `0x10`, answered |
| 23 | key of the corridor (`0x86`) | as level 7's, on a type-`0x13f` pedestal (slots 88, 89, 92, 93, opcode `0x18`, Silviera's kind -- two pairs, gates of type `0xae` that want both), no facing asked, and nothing said when nothing is found |
| 25, 27 | ichrius' key (`0x85`) | answered, banner `0x23` |
| 4 | the charm (`0x7b`) | while story flag `0x19` (`0x801ba9a1`) is not 1, find_object's walk on to object 141 (type `0x12c`, opcode 9, cell (15, 9)): taken first; creature 7's category 8 and 26's 1 (both model 22); the object's `+2` 5 and its light `+0x10` from `0xfff` down `0x100` a frame, never under 0, for sixteen frames; then its `+5` `0x32` and sixteen frames of the level's own look routine (`0x801e8488`, at 1 to 16 sixteenths) with `light_table_reset`, `light_table_step` and `sub_80030e14`, the light up `0x100` a frame to `0xfff`; then objects 141 and 159 gone (`+6` `0xff`; 141's `+4` `0xff` and `+0` 0), door 74 (type `0xaf`, the same cell) its lock `0xff` and banner `0x18` when the lock was under `0xfd`, the flag 1, answered -- and the walk on past it. Its entry 5 leaves the same on every later visit, the look at its whole |
| 17 | `0x8f` | while story flag `0x53` (`0x801ba9db`) is 0, find_object's walk on to slot 11, Orladin's portrait: find_free_slot in the gold ring by drop_count_gold, init_object_record, the count one up; the new object's type `0x8f`, `+0` 2, `+0x38` 0, `+0x3c` the count, `+0xe` -100, the portrait's `+0x26`, and the player's place -- then `object_lerp` from the player's place to the portrait's, `0x32` higher, at t 0, `0x40` .. `0xfc0`, a frame drawn after each: 64 frames, and it stops 63/64 of the way (on cell (69, 44) 20 units short). Flags `0x53` 1 and `0x54` 0, the thing taken, answered -- and the walk on past it. The level's entry 5 makes the same object at the portrait's place exactly, `0x32` higher, on every later visit, and with the flag switches objects 50..61, a stamp and creature 56 |
| 8 | the thing out of the dragon fountain (`0x81`) | while story flag `0x2c` (`0x801ba9b4`) is 0, find_object's walk on to object `0x34` (type `0x136`, cell (44, 27)) -- `sub_8005d948`'s flash up to (`0x80`, `0x80`, `0xc8`) at `0x200` and down again, `sub_8003da10(0, 0, 0, 0, 1)` (render_frame's additive record set to nothing), the flag 1, taken, answered -- and on past it. The level's entry 1 then, every frame flags `0x2c` and `0x2e` read 1 and 0 and creature 1 (model 42, home (46, 26)) is not up, puts it to category 2 and state 0 the moment the player looks away from its place (`facing_test` 0x258): it appears behind them. Its entry 5 keeps it up (category 1) on later visits, and its entry 19 turns the flag to 2 when it dies |
| 1 | blood herb (`0x7f`) | to the creature `actor_spot_taken` finds from the feet -- `0x578` past its radius, `0x6a4` as the point's height -- when it is slot 20 and story flag `0xa` (`0x801ba992`) is 0: taken, the flag 1, `script_interpreter` for the creature (one call of its conversation, which now starts at its label 0, "With this medicine, my son will certainly recover!"), door 71's lock (cell (35,43)) `0xc8` to `0xff`, slot 22's category (`+0`) 8 and slot 39's 1, answered |
| 2 | earth herb (`0x68`), blood stone (`0x6c`), moon stone (`0x6d`), dragon crystal (`0x6b`) | each while story byte `0x10` (`0x801ba998`) names it, to slot 4 the same way: the byte 1, 2, 3 or 4, the thing taken, `script_interpreter`, **`object_signal(0x9a)`**, answered |

Slot 22 and slot 39 of level 1 are both model 6, at home in (66,52) and in
(34,43) beside door 71: **category 8 is held** -- it never wakes ("The state
machine on +9") -- so with the herb given the one stops appearing and the
other appears. The lasting form is the level's entry 5 (below, "What a
level does as it comes in"): level 1's sets eight slots' categories and door
71's lock by flag `0xa` every time the level loads.

Level 2's slot 4 is the caretaker of the lake (kind 7): its conversation
asks for each thing in turn through the level's entry 4 (`f4 0..3` set the
byte to `0x68`, `0x6c`, `0x6d`, `0x6b`), and `menu_use_item` keeps the four
uneaten in cells 10..13 by 38..42 ("Casting", above) so that they reach
entry 2. **`object_signal(id)`** (`0x800463bc`) hands an id to all 396
objects, each by its opcode:

```
0..5, 0x1b     a door's lock +0x38: an id in 0x96..0xc6 turns over the lock
               that is it with bit 0 off (odd opens, even shuts -- "A gate");
               else the lock that is it: 0xc8 and up becomes 0xff, below
               that the door's +8 goes from 0 to 1, and from 0x64 the lock
               0xff too
0x51           its +0x3d is it: +0x38 between 0 and 0xff (the traps above)
0x52 0x55 0x5a its +0x3f is it: the same
0x54 0xa2 0xa3 its +0x38 is it: 0xff
0x56           its +0x3a is it: +0x39 between 0 and 0xff
0x58           its +0x39 is it: +8 1, +0x38 between 0 and 1
0x59           its +0x38 is it: +8 1
0x5f           its +0x38 is it: +8 1, +0x3f between 0 and 1
```

Level 2's `0x9a` finds gate 44 (cell (9,40), type `0xaa`) alone: its lock
`0x9a` turns to `0x9b`, odd, and the gate opens for good -- and the next
thing given turns it back to `0x9a`, which shuts it, the third opens it
again: one give in two leaves the gate open, as the caretaker's lines say
("I will open the gate if ...").

**Checked against the game's own.** `tools/useitem.py`'s 2800 runs of
GAME.EXE's own `use_item` run those levels' own entry 2 out of their
overlays instead of logging it, the player stood before the pedestals, the
opcode-`0x53` objects, in level 20's rectangle and beside levels 1's and 2's
creatures (put up at random -- state, `+0xe`, flags, radius, height, a
follower's leader and lift -- with now and then another slot on the same
spot), the flags, the byte, the clocks, the locks, `actor_skip_mask`,
`current_actor_index` and the sword at random: **2800 of 2800** still give the
model's calls (`script_interpreter` stood in and logged with its creature),
answer, pack, flags, all 200 creatures' categories and all 396 object
records -- the key put on both levels' pedestals, the fossil taken, both
banners, the herb given 23 times and level 2's four things 24 times; and
`signal_check` runs the game's `object_signal` over every level, a fifth of
the records given a listening opcode and fields of the id, its neighbour or
anything: **280 of 280** runs, all 396 records (4094 of them changed).
Levels 4's, 8's and 17's, which those cases seldom reach, are asked apart
(`tools/useitem.py --own`): the player round object 141, `0x34` or slot 11
or anywhere, the thing or another, the flags 0, 1 or 2, door 74's lock
under `0xfd` or not, the flashes, the tint and level 4's look and light
calls stood in and logged, the frames' drawing stood in -- **120 of 120**
each: level 4's 64 calls of its frames in order and its objects' every byte,
level 17's made object byte for byte, its place after the 64 frames among
them (fifteen frames, a creature's category, a colour or a flag wrong, the
flight run all the way, or no answer, planted, fail). The
port's `useitem.gd level_use` holds to the model in the self-test. What follows the record's change is not all in the port: level 5's
objects are opcode `0x53`, which it now runs too ("Levers"); level 7's pedestal,
opcode `0xa7`, it does ("Level 7's teleports"). Level 2's own entry 4, which names the next thing, is
in the port's conversations now (below, "What a conversation makes happen").

**In the port**: `useitem.gd level_use` hands the herb and the four things
over -- `spot_taken` over the awake creatures `loot.gd _awake` lists (with
their radius, height, leader and lift), `object_signal` over every object's
view (`+0x3f` now among them, `tools/level3d.py find_rows`) -- and `loot.gd
use_item` writes the categories back into `actors.gd` and starts the
creature's conversation (`_talk`, one call, which does not go on to walk the
objects as object_interact's does).

### What a conversation makes happen: entry 4, run

`0xf4 a` calls the level's own **entry 4** (`level_hooks + 0x10`) with the
creature and `a` (`script_interpreter+0x1b8`; section 9, "A quest, end to
end", and `tools/quest.py` say which conversation asks which arm). Fifteen
levels have one, 45 arms between them, read off the overlays whole
(`tools/hooks.py` has the table):

* **story flags** -- most arms set one, some only once (`if flags[k] == 0`),
  and some ask the pack first: level 0's arm 0 is `flags[3]` = the three
  pieces of Ichrius and the sword held, arm 1 trades them (the four taken,
  `use_answer`, and `equip_weapon(0xff)` if the sword is in hand), arm 5 the
  pieces alone; level 3's `0x7c`, level 4's `0x84`.
* **`object_give(0, t)`** -- a thing handed over, made in the gold ring in
  front of the player and flown to the eye as a chest's: levels 1 (`0x74`,
  `0x72`), 2 (`0x56`, `0x52`), 3 (the thing `flags[0x72]` names), 4 (`0x7b`,
  `0x5f`), 5 (Ichrius' eye `0x82` for varde's key, `0x60`, `0x66`), 6
  (`0x80`, `0x83`, `0xa`), 10 (`0x90`) and 17 -- Orladin's five pieces of
  armour (`0x29`, `0x31`, `0x46`, `0x4f`, `0x3c`), each put on as it is given
  (`equip_armour` in slots 0..4).
* **the creatures' categories** -- level 0's arm 2 (slot 1 held, slot 2 up),
  4's slot 8, 8's slot 1, 17's slot 56 (and its `+3` 0).
* **the world** -- level 1's arm 0 `stamp_rect(2, 0x4e, 0, 0x1b, 0x11, 1, 7,
  0, 0x2f)`, a strip of seven cells at (27, 17) from the block at (78, 0);
  level 5's arm 0 switches off every object of opcode `0x56` (type 301,
  seventeen of them: scale 0, `+0x38` 0, `+0` 0, opcode `0xff`); level 17's
  arm 0 sets object 63's `+0` to 2 and `+0x3f` to `0xff`; level 26's
  `object_signal(0xf2)` and the key's sound.
* **the spells** -- level 6's arm 4 (the lesson in Varde's wood) unlocks
  `0x38`, `0x3a`, `0x3c`, `0x3e`, `0x40` and `0x4c` and sets flag 39, level
  8's arm 0 `0x36`, `0x37` and `0x42..0x4b` and flag 45 -- which
  `equip_weapon` unlocks again from the flags; both run the light's frames
  first (`0x8005d948(0x200, ...)`, a colour moved over frames of the game,
  and back -- "The fountains" has the ramp; the port plays it, `loot.gd`
  `_light`). Level 17's arm 1 adds `0x1e` to skill 4, with no bound, and
  `skill_unlock(4)`, after a grey light. The ramps are drawn inside the arm, so all
  it does after them -- the spells, the skill's banner, slot 56 gone -- and the
  line that follows it come with the first frame after the light's last (`_hooked`).
* **level 0's clock** -- arm 2 keeps the play clock's minute
  (`play_minutes % 60`) in `flags[4]` and `(player_exp % 10000) / 100` in
  `flags[5]`; arm 4 sets `flags[6]` once either has moved out of the ten
  above it.
* **level 3's chooser** -- arm 1 is a frame without the panel and the
  smith's chooser (`smith_choose`, `0x80021d94`, below): nothing chosen,
  `flags[0x72]` `0x68`; else the thing chosen, which arm 2 then gives.

  **The smith.** `smith_choose` lists, with the turning model off while it
  runs (`0x801b25df` 0, put back), `item_list` over the smith's table at
  `0x80080a06` -- on the disc five things, 40, 47, 59, 69 and 78, one each
  -- the first five rows' counts made what is carried and stored of each
  (`inventory_a` + `inventory_b`, a byte), under page 8's line 1 as
  `ui_menu_label` places a list, in `ui_panel` mode `0xc`; then
  `ui_sound(0xc)` and `ui_menu_chrome` (kind 0) a word at a time. A row
  chosen sounds `ui_sound(0xd)` and asks `ui_prompt(s, 9, 0xc)` -- "makeit"
  and "cancel", kind 9's words -- whose first answer answers the row's
  thing; anything else is the list again, and the list's cancel answers -1.
  For a thing, one of thing 124 goes: out of the pack, else out of the
  storage, if either has one. **Against the game's own** (`tools/smith.py`,
  over menu1, the pad and the turning model stood in for): 40 of 40 frames
  primitive for primitive, 100 of 100 runs on scripted words -- the answer,
  the words taken, the sounds, thing 124's two counts after. **In the port**
  (`menu.gd smith_list`, `smith_press`, `smith_take`, `open_smith`) the
  call is held at the hook until it answers -- `KFTalk.advance` answers -2
  and keeps the step test for after -- and the arm is run again with the
  answer (`loot.gd _choose_back`): nothing in it before the choice changes
  anything, and what it set for no answer the answer's run sets over. The
  self-test holds that to a call that had the answer at once: level 3's
  talker 8, the choice reached, 3 of 3 alike in lines and flags.

**Checked against the game's own.** `tools/hooks.py --check` runs every
level's entry 4 out of its overlay with `tools/mipsrun.py` over the level as
its own loader leaves it, every arm and one past, the flags, the pack, the
categories, the skills, the spells, the clock, the experience, the weapon
and the chooser's answer at random, and `object_give`, `stamp_rect`, the
equipment, the light, `0x8003da10`, `render_frame_bare`, the chooser,
`sound_key_fits`, the stats, `announce` and take_item's entry 11 logged:
**2400 of 2400** runs give the model's calls in order, its flags, pack,
categories, the creatures' `+3`, skills, spells, answer and buttons, and all
396 object records byte for byte (`has_item`, `take_item`, `skill_unlock`
and `object_signal` run as the game's).

**In the port**: `talk.gd hook` is every arm, over a world `loot.gd _hook`
hands it -- the self-test holds it to the model, 360 of 360 -- and `_hook`
acts its calls out: `stamp_rect` into the collision cells (`doors.gd
stamp_rect`, which keeps the height, the rotation, the shape and the fence,
not the tile), the equipment, the stats, the banners, the categories, and
each thing given made in the gold ring (`_gift`) and flown to the eye once
the conversation's call is over -- the game runs object_give's frames inside
the call, between its lines; and the smith's chooser, the call held until it
answers. Not in the port: the light's frames, level 0's clock (the port keeps
none: 0), and an object switched off or on by its `+0` or scale (level 5's
seventeen and level 17's 63 are in the level's one mesh).

### What a level does as it comes in: entry 5

`level_load` (`0x800188f0`) and `enter_current_level` (`0x80017a88`) call
the level's own **entry 5** (`level_hooks + 0x14`) once the level and its
record are in, after `0x80061918`. It is the story put back into the world,
as stores at fixed addresses under conditions on the story flags, the pack
and a few of the objects' own bytes:

* **who is there** -- an actor's category (`+0`): 8 is held, never woken,
  1 up. Level 0's three men (slots 0, 1, 2) stand one at a time by flags
  `0x1e`, `0x2`, `0x6` and `0x7`; level 1's eight by `0xa` (the blood herb)
  and `0x20`; level 6's 71 slots from 4 on by `0x23` and `0x32`; level 10's
  29 by `0x39`, `0x3a` and the level last come into; levels 2, 4, 8, 9, 13,
  14, 15, 17, 19 and 22 one to five each. Level 13's slot 30 is also gone
  (`+9` 3).
* **what is unlocked** -- a lock (`+0x38`) that is `0xc8` lifted to `0xff`
  (level 0's 70, 33, 116 by flag `0x16`; level 1's door 71 by `0xa`), level
  12's three by the values `0x64..0x66`, level 4's 74 under `0xfd`; level 2's
  gate 44 open for good by flag `0x12` or back to `0x9a`.
* **what is there at all** -- a type (`+6`) of `0xff`, gone: levels 2, 4, 9,
  13, 14, 15 and 26, a few objects at a time; and a view byte (`+0`, 0 not
  drawn, 2 drawn), often with the bytes `+0x3c`/`+0x3e` of a pair beside it
  (level 0's 214/177, 111/182, 62, 195 and 172; levels 6, 9, 10, 11, 17, 19
  and 22). Level 5's flag `0x1e` switches its
  seventeen opcode-`0x56` objects off as its entry 4 does.
* **the cells** -- `stamp_rect` on levels 1 (the strip at (27, 17), open by
  flag `0xd`), 10, 14, 16, 17 and 20.
* **the rest** -- story flags set from others (level 5's `0x20` from `0xa`,
  level 8's `0x2f..0x31` from the pack, level 6's `0x26` when stat 36 and
  all five skills are at `0x32`), `key_test_all` (`0x800466e8`: key_test
  with one key on all 396 objects; levels 9 and 26, key `0xf1`),
  `object_signal(0xf2)` (26), level 17's thing of type `0x8f` made in the
  gold ring at Orladin's portrait (slot 11) by flag `0x53`, and levels 4's,
  6's and 26's own routines that change the look (`0x801e83a4`,
  `0x801e83a8`, `0x801e8390`, with tables of the overlay and `0x8008xxxx`).

And every level writes its own number into **story flag `0x85`**
(`0x801baa0d`) last: the level last come into, which level 10's reads to
tell a return from itself.

**This is where a category 8 comes from**, which section 17 could not find
in GAME.EXE: level 0's entry 5 writes 1 into slot 0 and 8 into slots 1 and 2
while flag `0x1e` is 0, and level 4's 8 into slot 26 while flag `0x19` is.

**Checked against the game's own, and against the snapshots.**
`tools/levelin.py --check` runs every level's entry 5 out of its overlay
with `tools/mipsrun.py`, over the level as its own loader leaves it, the
flags, the pack, the figures, the player's level, `drop_count_gold` and the
objects' bytes it asks at random, `stamp_rect` and the look's routines
logged: **1120 of 1120** runs leave the model's calls and all of RAM but the
stack (25, 22, 27, 40 different outcomes on levels 0, 1, 5, 26). And over
the snapshots: the disc's actor table with the level's entry 5 run over the
snapshot's own flags and pack gives every snapshot's categories, **21 of 21**
snapshots, 1167 slots -- the two of level 0 and the one of level 4 the disc
alone gets wrong among them.

**In the port**: `godot/levelin.gd` is the same code over the same addresses
(`KFLevelIn.entry5`, the self-test 168 of 168 against the model), and
`loot.gd _level_in` runs it as the scene comes in, after the record, before
the first frame: the bytes from the port's fields, and back the flags, the
pack, the categories, floors and states into `actors.gd`, an object's lock,
state and `+0x39` into what keeps it, a type of `0xff` into the find rows and
the things', a view byte into the things', and `stamp_rect` into the cells.
Not in the port: the look's routines, the bytes it does not keep (`+2`,
`+5`, `+0x10`, the scale, the markers' `+0x3c..+0x3e`), the static objects'
view byte (the level's one mesh) and level 17's thing in the ring.

### The trigger rectangles: opcode 0xe1 and entry 3

**Opcode `0xe1`** (`0x8004a868`) is a rectangle of cells -- the record's
`+0x14 >> 11`, `+0x1c >> 11`, `+0x38` by `+0x39`, and `+0x18` the height
`player_in_rect` asks the player's to be near (not under `+0x18 - 0xc80`, not
over `+0x18 + 0x800`). While the player stands in it, unless `+0x40` says it
has fired, by `+0x3a & 0xf`: 0 the level's own **entry 3** (`level_hooks +
0xc`) with the record, 1 `object_signal(+0x3b)`, 2 story flag `0xa7 + +0x3b`
set to `+0x3c`; with `+0x3a`'s bit 7 clear it sets `+0x40` first and fires
once, and stepping out clears it. The game has fifty, on fourteen levels,
every one of mode 0 and 34 of them every frame: what they do is the levels'
own code, switched on the record's `+0x3b`:

* **`10`, the warp's arrival** (levels 0..7 and 9..11): a rectangle of the
  level's own around the cell `warp_to` puts the player in, and **the byte
  `0x801b25ee`**, which `warp_to` sets: in that rectangle having warped,
  three cells laid from one template; in the record's but out of that one,
  from the other, and the byte cleared. Which of the two templates is the
  open way and which the shut one is not read yet (a look in the game would
  say: PLAYTEST.md).
* **gates**: level 2's 44 -- back to `0x9a` (0, unless flag `0x12`) or open
  (1); level 4's 115 moved to the trigger's x less `0x400` (0, unless flag
  `0x19`) or plus `0x3ff` (1), by which side it was crossed from.
* **level 0's clock**: once flag 6 is 1 and flag 7 is 0 (entry 4's arms 2
  and 4), the three men held and the objects that stand for them shown or
  hidden -- as entry 5 does for the same flags -- then the arrival.
* **level 6**: six by two cells at (58, 53) from one template or the other by
  whether the feet wear `0x4b` (`0x801b25d8`, equip_armour's slot 3).
* **level 9's bridge**: object 58 drawn and a hit from it
  (`effect_hurt_player`, the sound when the player is thrown) until flags
  `0x7b..0x7e` set flag `0x35`; then lifted over sixteen frames of the game
  (`+0x10` up to `0xfff`, `+5` `0x32`, `+2` 5 -- the fade, "What Orladin's
  key opens") and gone. With flag `0x34`, slot 2 held and object 249 shown
  once the player is out of the rectangle at (54, 15).
* **level 14's burning floor** (`0x62` at the record's height + `0xc80`,
  `0x63` anywhere in it): `player_take_hit` with effect 3 and nothing else.
* **level 17**: flag `0x51` (0); with item `0x38` held, armour `0x39` for it
  in the light (put on in slot 4 if `0x38` was) (1); the seals' burns, a hit
  of effect `0x40` for each of flags `0x4e..0x50` clear (`0x61`), and one of
  effect `0x43` at the player (`0x63`).
* **level 26**: flag `0x5e` (0); flag `0x61` set (1) or cleared (2), and the
  stats again.

**Checked against the game's own.** `tools/triggers.py --check` runs
GAME.EXE's own arm for every one of the fifty with `tools/mipsrun.py`
(`object_arm`) over its level as the loader leaves it, the level's entry 3
out of its overlay, the player in and about the rectangle at random heights,
`+0x40`, the flags, the pack, the warp's byte, what is worn and the player's
state at random, `stamp_rect`, `player_take_hit`, `effect_hurt_player`,
`sound_cue_at`, the light, `equip_armour`, the frames and the levels' item
hooks logged: **1500 of 1500** runs leave the model's calls and all of RAM but
the stack.

**In the port**: `godot/triggers.gd` is the same over the same addresses
(the self-test 200 of 200 against the model), and `loot.gd _triggers` runs
it every frame of the game for the level's `0xe1` records over the port's
bytes (`_bytes`, `_bytes_back`, as entry 5 does), acting out the stamps,
the hits (`player._hit`, from no point when the game gives none) and the
hurt (`effects.gd hurt_player`), the armour and the stats; `player.warped`
is `0x801b25ee`, set by `crossing.gd`'s warp below record `0xc` and carried
across a crossing. Not in the port: the light's and level 9's frames, the
sound, and objects shown or hidden among the static ones.

### What a level does every frame: entry 1

`level_overlay_tick` (`0x8005eb20`), seventh in game_main's frame, calls the
level's own **entry 1** (`level_hooks + 4`) first thing. Twenty-two levels'
is `jr $ra`; six do something (`tools/ticks.py` has them in full):

* **level 0** -- a flicker: on `rand() < 0x2000` object 158's `+0x10` moves
  by 16 times the word at `0x8009c21c`, which turns over past `0x800`, the
  halfword back to 0 at `0x1000`. And the three men by the house: with story
  flags 1 and 2 set and 7 clear, once the player is "far" from man 1, men 0
  and 1 held (category 8) and man 2 up. "Far" is the source's `dx ^ 2 + dz
  ^ 2 >= 401` (dx, dz the cells from the player, divided toward 0) -- which
  C reads as `dx ^ (dz + 2) ^ 2`, an exclusive or, and the compiler kept the
  slip (`0x801e86c0`: `addiu 2`, `xor`, `xori 2`). With dx below 0 it never
  holds; level 1's same test squares properly.
* **level 1** -- flag `0xa` (the blood herb given, entry 2) and not `0xb`,
  the player 20 cells or more from creature 20 (`dx*dx + dz*dz >= 401`):
  flag `0xb`, creatures 20, 25 and 40 held, 10, 23 and 24 up -- the son gone
  home once out of sight, as entry 5 lays it for a later visit.
* **level 2** -- the lake and the aquarian boots (`0x4b`, the feet,
  `0x801b25d8`). Without them, once (object 82's `+0x40` to 1), every one of
  objects 100..116 -- opcode `0x5f`, locks `0xc8..0xd8`, the arm that lays a
  stamp_rect by `+0x3f` -- whose `+0x3f` is not 1 gets `+0x3f` 1 and state
  1. In them, object 82 (opcode `0xa6`, the lake's switch, whose arm is the
  level's entry 9) at rest with `+0x40` set gets state 4, its pattern laid
  again, and `+0x40` 0.
* **levels 8 and 17** -- a creature that appears when the player looks away:
  level 8's creature 1 by flags `0x2c` 1 and `0x2e` 0 (the word at `0x2c`
  masked `0xff00ff`: `0x2d` is not asked), level 17's creature 15 by flag
  `0x51`; not in state 1, and the view's yaw (`0x801b260a`) not within
  `0x258` of the way to it (`facing_test`, `vec_angle`): state 0, category
  2. Level 17 also zeroes creature 56's `+3` (its floor) every frame.
* **level 26** -- skill 3 not 0 and flag `0x5f` clear: flag `0x5f` 1.

**Checked against the game's own.** `tools/ticks.py --check` runs every
level's entry 1 out of its overlay with `tools/mipsrun.py` over the level as
its loader leaves it, the flags, the creatures' categories, states, floors
and places about the player, the player's place and view, the feet, the
lake's switch and its seventeen, object 158's `+0x10`, the word at
`0x8009c21c` and skill 3 at random, `rand` answering a sequence and
vec_angle and facing_test running as the game's: **1680 of 1680** runs draw
the model's rolls and leave its RAM, all of it but the stack.

**In the port**: `godot/ticks.gd` is the same over the same addresses (the
self-test against the model, `entry 1`), and `loot.gd _tick` runs it every
frame of the game after the triggers, over the port's bytes (`_bytes` now
carries the creatures' places and the view's yaw, `_bytes_back` an object's
`+0x3f`), level 0's flicker among them: the word is 1 in GAME.EXE's own data
and nothing puts it back. What level 2's seventeen do with their state
is the next section.

**The rest of level_overlay_tick** is one branch, on any level: story flag
`0x65` at 1 (level 27's creature-death hook) becomes 2, and by flag `0x66`
either `warp_to(0xd)` -- level 24 -- the music down by 2 a VSync from OPTION
1's volume (`0x801b25dc`), the level loaded (res_wait, then res_upload_wait
and level_load while `level_change_busy` is 1), scene 7 (`cutscene_number`
7, its record at `seq_data + 52 * 7`, str_play: `\STR\S07.S`),
player_state_reset, the master volume `0x7f`, `object_trigger(0xff, 0xff,
0xff, 9, 0xb, 0x7f, 0x7f, 0x7f)`, the displayed buffer moved onto the drawn
one, `fade_frames(1, 0, 0, 0)`; or the music down and stopped,
`fade_frames(1, 0, 0x1000, 0x100)`, scene 8 (`\STR\S08.S`) and game_exit 4.
`tools/ticks.py --check` runs GAME.EXE's own level_overlay_tick over every
level, the level's entry 1 reached through its `jalr`, the two flags, the
volume, the music's word and handle, level_change_busy and the draw buffer
at random and the calls past the level's code logged, level_load clearing
level_change_busy after one to three calls: **1120 of 1120** runs -- 297
short endings, 272 warps on -- make the model's calls in order, draw its
rolls and leave its RAM, all of it but the stack. `ticks.gd overlay_tick`
is it in the port (the self-test, `level_overlay_tick`), and `loot.gd
_tick` runs it every frame on a level with an entry 1 or with the flag at
1: the warp on is crossing.gd's warp with warp_to's plan for record `0xd`
and the scene for the next scene to play first (`KFCrossing.scene_back`),
then `fade_frames(1, 0, 0, 0)`; the short ending `crossing.gd leave` with
the scene between the fade and the shell. `opening.py` transcodes S07 and
S08 now. Not acted: the sound, the level's load and player_state_reset
(the warp's own), MoveImage. (The main volume and object_trigger's bank 9
and music 0xb after the scene: since 2026-12-25.)

**`loot.gd`'s frame did not run on a level with nothing to open.** Its
`_process` returned at once while no chest or thing was in `rows`, which
left a level with none -- 25 and 27 -- without its triggers, its
level_overlay_tick and USE; it waits now only for the level's table to be
read (`loaded`).

### Level 2's lake: opcode 0x5f and the switch (entry 9)

**Opcode `0x5f`** (`object_interpreter+0x20a8`, `0x800490b8`) is a pair of
templates and a place. Put in state 1 -- by `object_signal` with its lock
(which turns its `+0x3f` over), or by the level's own code -- it lays a
stamp_rect of `+0x3d` by `+0x3e` cells from the template at (`+0x3b +
+0x3d`, `+0x3c`) to (`+0x39`, `+0x3a`), turned by its yaw, mask `0x2d` (the
tile, the rotation, the shape, the fence), and goes to state 2 if `+0x3f` is
0, 3 if it is 1, or stays; state 2 lays the template at `+0x3b` itself and
ends (`0x63`), state 3 ends. So `+0x3f` 0 leaves the first template laid and 1
the second. Twenty in the game: level 2's objects 100..116 (type `0x122`,
locks `0xc8..0xd8`, two cells deep, from the templates in rows 76 and 78)
and level 17's 5, 80 and 81.

**Level 2's switch** is object 82 (type `0x12e`, cell (5, 40)): the loader
gives it no arm, and the level's own loader hook (entry 8, `level_hooks +
0x20`) makes it opcode `0xa6`, state 1 and `+0x40` `0xff` -- and opcode
`0xa6` is one of the 191 object_interpreter sends to the level's **entry 9**
(`level_hooks + 0x24`). Level 2's entry 9, for opcode `0xa6` alone: state 1
-- object_sound with its type row's `+0xf`, `+1` the lock less 1 (5 for lock
0), `+0xa` 0, state 2; state 2 -- `+0xa` up by `0x80` a frame, at `0x1000`
`0xfff` and state 3; state 3 -- the position `(+1 + 1) mod 6`, and for each
of the seventeen a word of the overlay's (`0x801e8f80`, a bit a position):
set, a stone whose lock is still its own (`0xc8 + i`) and `+0x3f` not 0 gets
`+0x3f` 0 and state 1; clear, a stone whose `+0x3f` is not 1 gets 1 and state
1; then `+0x40` `0xff`, state 0; state 4 -- `+1` and state 3 at once.

The switch's lock is 0 as placed, position 0 (only stone 100 on its first
template), and 3 once the caretaker of the lake (slot 4) is dead -- the
level's creature-death hook (entry 19) sets flag `0x15`, the lock 3 and state
1, and entry 5 does the same by the flag on every later visit: position 3,
stones 100, 101, 102, 104, 105 and 106 on their first templates. The level's
entry 1 (above) lays every stone's second template while the aquarian boots
are off and sets the switch going again (state 4) when they go on.
`tools/lake.py` prints the seventeen, where they lay, from where, and their
template in each position.

**Checked against the game's own.** `tools/lake.py --check` runs GAME.EXE's
own arm (`mipsrun.object_arm`) for every one of the twenty from every state,
their `+0x3f`, templates and yaw at random, and for the switch --
object_interpreter's escape into level 2's entry 9 out of its overlay --
from every state with its lock, `+1`, `+0xa`, `+0x40` and the seventeen's
locks, `+0x3f` and states at random, stamp_rect and object_sound logged:
**672 of 672** runs leave the model's calls and all of RAM but the stack.
And the loader: with levels 2's and 7's entry 8 read (`objload.level_hook`),
`tools/objload.py` has **4838 of 4838** records as the game's own
load_object_placement leaves them.

**In the port**: `godot/lake.gd` is the same over the same addresses (the
self-test against the model, `the lake`); `loot.gd _lake` runs every lake
slot in slot order on a frame any of them is moving, over the port's bytes
-- the switch's `+1` and `+0xa`, the stones' `+0x3c`, `+0x3e` and `+0x3f`
kept with the held objects now, the loader's state in the find rows -- and
lays the stamps (`doors.gd stamp_rect`). Not in the port: the switch's
sound. Level 7's entry 9 (the pedestal, opcode `0xa7`, with
object_use_state) and its opcode `0xe8` are the section after next, "Level
7's teleports", and in the port. The
creature-death hook that turns the switch (entry 19) is "What a level does
when a creature dies", and in the port.

### A thing into the pack: give_item, take_item, entries 6 and 11

**`give_item(id)`** (`0x8005d898`) puts one more into the first of the two
arrays under 99 and then calls the level's own **entry 6** (`level_hooks +
0x18`), answering 0; with both at 99 it raises banner `0xb`, answers 1 and
calls nothing. **`take_item(id)`** (`0x8005d7f8`) takes one from the first
that has one and calls **entry 11** (`level_hooks + 0x2c`), answering 0; with
none, 1. So whatever puts a thing in the pack -- a chest's lid
(object_give), a thing a conversation hands over, the flask filled, the
excellector grown (`excellector_grow`) -- runs the level's entry 6 after.

Entry 11 is `jr $ra` on all 28 levels, and entry 6 on all but three. Those
ask the pack, not the thing given:

| level | held | story flag |
|---|---|---|
| 0 | the excellector as found (0), Ichrius' key (`0x85`), Leon's note (`0x64`) | 7 = 1 |
| 2 | the aquarian boots (`0x4b`) | `0x11` = 1 |
| 6 | Ichrius' wings (`0x83`) | `0x24` = 1 |

Level 0's flag 7 is the last link of the chain entry 5 reads for the three
men by the house (`0x1e`, 2, 6, 7: with it all three held and the objects
that stand for them gone) and the one entry 3's clock waits on being 0; it
is set by whichever of the three arrives last, or by anything given after,
and never once the excellector has grown past its first form. Level 6's
`0x24` is set by the conversation's arm 3 too as it hands the wings over,
and level 9's entry 5 reads it (with `0x27`, flag `0x32`). Who reads level
2's `0x11` is not found yet: no conversation's guard and no level's code
the tools have walked.

**Checked against the game's own.** `tools/givetake.py --check` runs
GAME.EXE's own give_item and take_item with `tools/mipsrun.py` over every
level as its loader leaves it, the overlay in so that the `jalr` reaches the
level's own entries 6 and 11 (and those the game's has_item), the thing,
both arrays' counts of it and of the five things asked (0, 98, 99 and any),
and the three flags at random, `announce` logged: **1680 of 1680** runs
give the model's answer, calls and all of RAM but the stack -- 754 given,
79 refused, 791 taken, 56 with none to take.

**In the port**: `KFItems.give_item` runs the level's entry 6
(`KFLevelIn.entry6`) over the pack as the game's bytes, the flag back into
`KFTalk.flags`, for the level `KFItems.level` names -- loot.gd sets it as
the scene comes in, as level_load points `level_hooks` at the overlay; the
self-test holds it to the model (`give and take`). `triggers.gd`'s give and
take over the bytes (level 17's entry 3, whose entries 6 and 11 are empty)
still only log the hooks.

### Level 7's teleports: opcode 0xe8, and the pedestal that wakes them

Level 7 has twelve objects of opcode `0xe8` -- six pairs -- and its arm
(`object_interpreter+0x365c`, `0x8004a66c`) is a rectangle of cells given
outright, the record's `+0x38`, `+0x39`, `+0x3a` by `+0x3b` (all 1 by 1
here), at the height `+0x18` (player_in_rect's), and a place: the cell
`+0x3c`, `+0x3d`, the layer `+0x3e` (1 the lower, else the upper; all
twelve say 2) and the facing `-(+0x3f << 4)`:

```
slot   8  (28, 29) -> (23, 29) facing 0x400    slot  85  (24, 29) -> (29, 29) 0xc00
slot  43  (16, 38) -> (16, 33) 0x800           slot 123  (16, 34) -> (16, 39) 0x000
slot  44  (47,  9) -> (47, 12) 0x000           slot  48  (47, 11) -> (47,  8) 0x800
slot  50  (58, 18) -> (53, 18) 0x400           slot  53  (54, 18) -> (59, 18) 0xc00
slot  67  (43, 31) -> (43, 35) 0x000           slot  88  (43, 34) -> (43, 30) 0x800
slot  90  (62,  8) -> (57,  8) 0x400           slot  93  (58,  8) -> (63,  8) 0xc00
```

Each lands one cell past its partner's rectangle. With the player in the
rectangle and its `+0x40` 0: `screen_capture` (`0x8003daec`, the frame kept,
320 by 240), every 0xe8 record's `+0x40` 1, `grid_mark` of the player's
cells cleared (-1), the player at the cell's middle (`<< 11` and 0x400),
the layer (`0x801b2644`) 0 or 5, the facing, **place_player_on_terrain**
(`0x8002b760`: the height `collide_at_cell` finds on that layer, the vertical
state and the player's state 0, clear_movement_state, spawn_anywhere,
grid_mark back), the view's yaw (`0x801b260a`) the facing with the tilt's,
the scene's and the nod's on, and screen_capture again. Out of the
rectangle, a `+0x40` other than 0xff goes back to 0 -- so the player, set
down outside every rectangle, can use one again once out. And either way
`+0xa` goes 0x40 on, held to 0xfff.

**None works at first**: the loader leaves `+0x40` 0xff (its word
0xffffffff). What clears it is the pedestal in slot 12 (type 0x140, opcode
`0xa7`, cell (66, 9)). Ichrius' key (thing 0x85) used on it -- level 7's
entry 2, "Things the level takes" -- gives it the lock 0x85 and state 0 and
puts the key in the ring (`pedestal_put_key`, 380 + `+0x39`). Opcode 0xa7
is one of the 191 object_interpreter hands to the level's **entry 9**
(`level_hooks + 0x24`), and level 7's (`0x801e87d0`) runs
`object_use_state` over the pedestal and the key with the overlay's own two
vectors, (0, -1600, 1024) to (0, -1600, 256) turned by the pedestal's
angles, 0 and twenty frames; on the frame the key comes to rest every 0xe8
record's `+1` is 0x81 and its `+0x40` 0, and use_answer 1.

**Checked against the game's own** (`tools/teleports.py --check`): the
arm, **480 of 480** runs over the twelve (`mipsrun.object_arm`), the player
in and about each rectangle at heights about it, the `+0x40`s, `+0xa`, the
facing, the layer and the yaw offsets at random, screen_capture, grid_mark
and place_player_on_terrain logged -- the calls in order and all of RAM but
the stack; the pedestal, **1440 of 1440** frames of the game's own arm,
object_use_state and the overlay's entry 9, the key put in a ring slot at
random, the pedestal, the key and the twelve compared field by field each
frame, object_sound and use_answer.

**In the port**: `godot/teleports.gd` is the arm over the same addresses
(the self-test, `teleports`); `loot.gd _teleports` runs it on a frame the
player stands in one or one has fired and acts the move --
`player.gd place_on_terrain` and `collision.gd at_cell`, transcribed --
and level 7's pedestal is one of loot.gd's pedestals (`ichrius_step`, the
port's verified `use_state` with the overlay's vectors), its key model
`q133`. Not in the port: grid_mark (the port keeps no player in the grid),
`+0xa` and `+1` (nothing of theirs is drawn), and use_answer.

**The two screen_captures** (`0x8003daec`; colour, 320, 240 and dir 1
before the move, -1 after). DrawSync; StoreImage puts aside what VRAM
holds at (320, 0, 320 by 240 -- the RECT at `0x8009c2d0`) into the
resource buffers' far end, whose pointers (`0x8019915c`, `0x80199164`,
`0x80199168`) are moved down for it; MoveImage copies the buffer drawn
last (`draw_env[draw_buffer_index].clip` -- object_interpreter runs before
render_frame, so the newest frame, not yet shown) there; both draw areas'
`isbg` 0. Then 32 frames, each frame_begin_3d, two POLY_FT4s (code 0x2c,
opaque, the texel under the colour) and frame_end_3d -- whose VSync(0) is
the frame's whole wait, with no frame_limit, so a vertical blank a frame.
The colour, a copy of the grey at `0x8009c304` (0x80 each), steps by 3
(dir 0 or more) or -4 before each frame; the left quad takes the kept
frame's columns 0 to 191 (page 0x105, VRAM 320) to screen x `0x140 - w` ..
192, the right one columns 192 to 319 (page 0x108, VRAM 512) to 192 .. `w`,
both from y `0xf0 - h` to `h`, and after each frame `w` grows by 4 times
dir and `h` by 3 times dir. So with 1 the frame swells (to x -124 .. 444,
y -93 .. 333) and whitens to 224, with -1 it shrinks to x 124 .. 196, y 93
.. 147 and goes to black -- the seam at 192 stays. Nothing is cleared,
`disp_env[i]` shows the buffer `draw_env[i]` does not draw, and a texel of
0x0000 -- the cleared background, 0 to 12% of the screen in the 20
snapshots' frame buffers -- is not drawn, so the buffers' older frames show
through and around. LoadImage puts VRAM back, the pointers go to their
place and `isbg` back to 1. Between the two calls nothing is drawn: the
second keeps the first's last frame. The packets of every frame are held
to the game's own (`tools/routines.py capture_cases`, 40 of 40, every
field); `godot/capture.gd` draws them on the GPU into two buffers of the
window's size in turn, never cleared (headless, into two Images of 320 by 240;
PLAYTEST 108). Since 2026-12-27 the two begin as the console's do: the one
drawn last with the kept frame, the other with the frame before it, which the
port draws again with the eye where it was then; and beside every pixel goes
its bit 15 (the texel's STP bit, which the GPU writes with the colour and a
textured face copies on), by which a black pixel of the kept frame is solid
or not drawn: 17 thousand of 77 at the teleport of cell (28, 29), a thousand
of them solid. Beside the same quads worked out pixel by pixel on those four
pictures, 64 frames of a window of 320 by 240 are within 2% of the pixels on
the whole, the rest texels rounded the other way.

**Opcode `0xe7`, the same teleport behind a fade** (`0x8004a120`), which no
level places: the rectangle and the place are read as `0xe8` reads them, and
in it with `+0x40` 0 the arm sets every `0xe7` record's `+0x40` to 1, clears
the player's cells, puts them at the place on the layer and facing it, and
asks `place_player_on_terrain` -- all between `fade_frames(0x82, 0, 0, 0)`
and `(0x82, 0, 0x1000, 0x80)` before and `fade_frames(0x82, 0x1000,
0x1000, 0)`, `res_wait`, `fade_frames(0x82, 0x1000, 0, -0x80)` and
`screen_fade(0xff, 0, 0, 0)` after, where `0xe8` has its two
`screen_capture`s. Out of it `+0x40` is cleared whatever it was, where
`0xe8` keeps an `0xff`. In the port as `godot/teleports.gd fade_arm`, held to
the game's own over level 7's teleports changed to it (`tools/against.py`,
300 of 300, 87 of them moving the player; 2026-12-13).

### What a level does when a creature dies: entry 19

When a dying creature's count (`+0x70`) runs past `0x26` -- the body gone --
`actor_tick` calls the level's own **entry 19** (`level_hooks + 0x4c`,
`0x80050868`) with its record, and only then sends it by its category
(`+0`): 1 `actor_retire` (state 3, never back), 2 state 0 and home, 5 the
slot freed (`+0` `0xff`), anything else state 2 and home. So a level that
writes the dying creature's own `+0` changes how it goes. Every level's
works the slot out as `(a0 - actor_table) / 0x88` (a multiply by
`0xf0f0f0f1` and a shift: the inverse of 17, the stride being 8 times 17).
Fifteen levels' is `jr $ra`; thirteen do something (`tools/deaths.py` has
them in full; the cells are the creature's home, x and z):

| level | slot (cell) | what |
|---|---|---|
| 0 | `0x20` (63, 55) | flag 8 clear: flag 8, and object 344's lock `0xf1` lifted -- the chest (opcode 6) at (60, 53) |
| 1 | `0x18` (61, 46), `0x28` (60, 44) | flag `0xc` clear: flag `0xc` |
| 2 | 4 (12, 41) | the lake's caretaker: flag `0x15`, the switch (object 82) state 1 and lock 3 -- the lake's third pattern |
| 6 | 3 (8, 73) | its own category 1: retired for good |
| 8 | 1 (46, 26) | flag `0x2c` 1: flag `0x2c` 2, its own category 8 -- state 2, home, the one entry 1 makes appear when the player looks away |
| 11 | 3 (34, 16) | flag `0x3c`; object 20's `+0` and `+0x3c` 0, and the object its `+0x3a` names -- unless `0xffff` or a free slot -- `+0` 2 and lock `0xff`; object 33's `+0x3e` 0 |
| 12 | `0x32`, `0x33`, `0x34` (21, 15 and 9, 41) | flags `0x3e`, `0x3f`, `0x40`, each once, and `object_signal(0x64, 0x65, 0x66)` |
| 13 | 0..12 | a bit each in the halfword at flag `0x44` (`0x44` and `0x45`); on every death, the halfword `0x1fff` -- all thirteen dead -- sets flag `0x46` |
| 15 | 3 (39, 2), `0x28` (36, 33) | flag `0x49` (`0x4a`) clear: the flag, creatures 4 and 5 (10 and 11) held, objects `0x73` and `0x74` (`0x75`, `0x76`) dissolved |
| 17 | `0xb`, `0xc`, `0xd` | flags `0x4e`, `0x4f`, `0x50` once: creature `0x10`, `0x37` or `0x2e` held and object `0x50`, `0x51` or 5 state 1 with `+0x3f` 1 |
| 17 | `0xf` (3, 62) | flag `0x51` 1: flag 2 and its own category 8 |
| 17 | `0x38` (69, 44) | its own category 1 and floor (`+3`) 0 |
| 19 | `0x14` (36, 73) | flag `0x55`, object 85's `+0x3f` `0xff` and `+0` 2 |
| 25 | 0 (40, 40) | flag `0x67` clear: **the ending** -- below |
| 27 | 0 (40, 40) | the player not in state `0x11`: flag `0x65`, and with thing `0x10` in the pack flag `0x66`, `0x10` taken, `0x11` given, and in hand `0x10` becomes `0x11` (equip_weapon) |

Level 15's dissolve (`0x801e85b8`) is a routine of the overlay's own that
runs sixteen frames of the game itself -- res_wait, res_upload_spu,
res_upload_vram, camera_pose, render_frame -- the world standing: both
objects `+5` `0x32` and `+2` 5, their `+0x10` up by `0x100` a frame (a
halfword, so it turns over) and held at `0xfff`, and then both freed (`+6`
`0xff`).

**The two that end the game.** Level 25's: flag `0x67`, swing_clock -1,
light_table_reset, render_flags_reset, light_table_step, `sub_80030e14`
(the status), then sixty-four VSyncs of the master volume going down
(`sub_800699d8(v, v)`, the Sony library's, by 129: `0x7d` by 2 to 0),
DrawSync and VSync each; the volume 0; the music stopped if the word at
`0x801b0a04` is 1 (three calls on the handle at `0x801b0a08`, and the word
0); the word at `$gp+0x1e4` 3; and `fade_frames(0x82, 0, 0x1000, 0x40)` --
65 frames of the screen taken away, over the panel. game_main tests the
word after render_frame (`0x80014fb0`): 3 is END.EXE with `overlay_arg` 2
(all three movies, BOOT.md section 5a), 4 the same with 3 (M6 alone), 2
OPEN.EXE. Level 27's sets only flags; level_overlay_tick reads them the
next frame (`0x801ba9ed` is flag `0x65`): 1 becomes 2, and with `0x66` clear
the screen fades, scene 8 plays and the word is 4 -- the short ending; with
`0x66` set -- thing `0x10` was in the pack -- it warps to record `0xd`
(level 24), scene 7, and the game goes on. That part of level_overlay_tick is
in the port too (the next paragraphs, and "What a level does every frame").

**Checked against the game's own.** `tools/deaths.py --check` runs every
level's entry 19 out of its overlay with `tools/mipsrun.py` over the level
as its loader leaves it, a slot at random (four in five of them one the
level asks about), the flags, the creatures' categories and floors, the
objects' bytes it reads and writes (344's lock, the switch, object 20's
link and the object it names, the four that dissolve, 5, `0x50`, `0x51`,
85), the pack's `0x10` and `0x11`, the weapon in hand, the player's state
and the music's word and handle at random; GAME.EXE's own has_item,
take_item, give_item (with the level's entries 6 and 11) and object_signal
run, and the lighting, the status, the sound, the frames, the fade and
equip_weapon are stood in for and logged: **1680 of 1680** runs make the
model's calls in order -- 201 of them for the ending, 80 for a dissolve --
and leave its RAM, all of it but the stack.

**In the port**: `godot/deaths.gd` is the same over the same addresses (the
self-test against the model, `entry 19`); `actors.gd` hands a creature whose
body is gone to `loot.gd death` before `_kill` sends it by its category, and
that runs it over the port's bytes (`_bytes` carries the weapon in hand now)
and puts back what it wrote -- the flags, the pack, the categories and
floors, the objects' locks, states, `+0x3f`, `+0` and type -- with
equip_weapon acted. The word 3 or 4 has `crossing.gd leave` run the frames:
sixteen of the game's for the sixty-four VSyncs, the screen as
render_flags_reset leaves it, and the fade, the world held; then
`KFGame.leave` hands the shell END.EXE (game_main's arms). Not in the port:
level 15's sixteen frames (the two objects go at once), the lighting and
status calls, the sound, the swing clock, and an object's `+2`, `+5`,
`+0x10`, `+0x3c` and `+0x3e`. Levels 25 and 27 build since: they are open
ground, all 6400 cells alike, no wall and no object, and `level3d.py` writes
their empty collision and object overlays as scenes of one empty node
(`gltf.py _dump`). Run headless on them: level 25's creature 0 dead, 81
frames and the shell into END.EXE, M4 playing; level 27's with thing `0x10`
had, `0x11` in the pack and in hand, the warp into level 24's scene at
(7, 70) and `S07`; without, `S08` and END.EXE with `overlay_arg` 3, M6.

### The scenes: cutscene_step, opcode 0xe4, entries 10 and 7, and the walk

A scene is a record of 52 bytes at `seq_data + 52 * n` (`0x801e7edc`, off
FDAT entry 97's seventh block; `tools/scenes.py` reads it and it matches
the snapshot byte for byte):

| offset | what |
|---|---|
| +0 | the movie: under 0x10 `\STR\Snn.S`, else a dream (`\DRM\Dnn.S`, at random) |
| +1 | the mark (the section above) |
| +4, +6, +8 | the view's pitch, facing and roll at the scene's place; -1 leaves it |
| +0xa | not 0: a fade as the walk ends, `fade_frames(+0x22, 0, 0x1000, 0x100)` |
| +0xc, +0x10, +0x14 | the place, x y z; -1 leaves it (x for z too) |
| +0x1c, +0x1e, +0x20 | the view on the way back |
| +0x22 | the fade's mode: 0x82 from black, 1 from white, else one plain frame |
| +0x24, +0x28, +0x2c | the place back |

**What starts one**: opcode `0xe4`'s arm (`object_interpreter+0x3998`), a
rectangle of cells -- `+0x14 >> 11`, `+0x1c >> 11`, `+0x38` by `+0x39`, the
height not asked -- naming scene `+0x3a`. With none under way and the player
in it, phase 1 and the number; with its own, the player out and the phase 0
or `0x10`, none. Nine such: level 2's object 97 (scene 15), 4's 93 (12),
13's 58 (13) and 85 (4), 17's 84 (9), 20's 6 (5) and 7 (10), 24's 138 (6),
26's 172 (14) -- exactly the seven levels with an entry 10. (And the inns'
conversations, and level_overlay_tick's two, "What a level does every
frame".)

**cutscene_step** (`0x80061940`), from game_main every frame and from
player_controller's state 8: phase 1 the mark -- passed, phase 2 and the
player's state 7 (`sub_80030810`), refused `0x10`; phase 2 waits on
`cutscene_pending`, then 4; phase 4 the level's **entry 10** with the scene,
`str_play`, and -- with story flag `0x5d` at 1, which level 24's entry 10
sets -- the flag 2, pending 1, the phase 0 and no scene, player_state_reset,
the screen moved and `warp_to(0xc)`; then phase 8 and the state 9
(`sub_80030864`) either way; phase 8 waits on pending, then 0 and the
level's **entry 7**; phase `0x10` back to 1. **`cutscene_reset`**
(`0x80061918`) -- the number 0xff, the phase 0, pending -1 -- is game_main's,
level_load's (before the level's own hooks), enter_current_level's and a new
character's after a death: an inn's scene, which no rectangle takes back,
stays the machine's number at phase 0 until the next level, and no
rectangle can start one meanwhile.

**The player's states** (player_controller's switch at `0x8003141c`): **7**
(`0x800315f4`) 33 frames from the view as it was kept (`0x801b266e`) to the
record's place, `fixed_madd` at t = count * 128 + 1 -- the view's own pitch
and roll eased to 0 while the third set of offsets (`0x801b2620`, which
player_controller adds into view_angles with the tilt `0x801b2618` and the
nod `0x801b2628`) takes +4 and +8, the facing eased to +6 -- the master
volume down by 4 a frame; then state 8, the angles set outright, pending 1,
and the fade by +0xa. **8** (`0x80031444`) calls cutscene_step -- the movie,
the machine putting state 9 -- and fades back by +0x22. **9**
(`0x80031874`) the same 33 frames back at t = count * 128, the volume up,
then player_state_reset, the angles and pending 1. Within a frame the order
is the game's: the objects (the rectangles), player_controller, then
game_main's cutscene_step -- so a walk's end, its fade and phase 4 fall in
one frame, and the movie in the next.

**Entry 10**: level 2's scene 15 flag `0x6f`; 4's 12 `0x6d`; 13's 4 --
with flag `0x42` -- object 20 freed and creature 30 held and gone, its 13
`0x6e`; 17's 9 object 50's `+0` 0, objects 52..61's 2, a stamp_rect and
creature 56 up; 20's 5 a stamp_rect, its 10 thing `0x7d` exchanged for
`0x10` -- the sword level 27's ending asks after -- and flag `0x59`; 24's,
any scene, flag `0x5d`; 26's 14 `0x70`.

**Entry 7** (`level_hooks + 0x1c`), once the walk back is over: level 0's
scene 0 and level 1's any -- the inns' nights, the HP to its most (level 0
the MP 30 on, held); 2's, 4's and 26's any scene and 13's scene 13 -- the
**shrines** of skills 2, 0, 3 and 1: the skill 20 on, unbounded,
`skill_unlock(k)`, `player_recalc_stats`, the shrine's two objects (70 and
91, 55 and 148, 6 and 87, 15 and 86) taken away one after the other --
`+5` 0x32, `+2` 5, sixteen frames of the game's own (res_wait, the two
uploads, camera_pose, render_frame) with `+0x10` up by 0x100 to 0xfff, then
`+6` 0xff -- and `seq_lookup` (`0x800608ec`) for two lines of a talker (0xc's
0x10 and 0x11 on level 2; 0xa's, 0xb's, 9's 0 and 1), which marks the line
3 in `seq_state` -- the table status/records' CONVERSATION (`text_pager`,
not read yet) pages through -- and any unset (0xff) line before it 0; level 2 then, with flag `0x12` clear, the flag, creature 4 --
the lake's caretaker -- held (8) and object 44's `+0x38` `0xff`. 13's scene 4
flag `0x43`, 17's 9 `0x54`, 20's 5 `0x57` and 10 `0x58` with object 2 taken
away the same way; 27's, any scene, `0x65` (level_overlay_tick's short
ending). Those are the scenes' marks (the table above): every scene is
retired by its entry 7 but 6, by its entry 10, and the shrines', by
`skill_unlock`.

**Checked against the game's own** (`tools/scenes.py --check`):
cutscene_step **960 of 960** runs over six levels, its own sub_80030810,
sub_80030864 and player_state_reset run and the entries, str_play,
MoveImage, DrawSync and warp_to logged; opcode `0xe4`'s arm **540 of 540**
over its nine rectangles, the player in and about them; entry 10 **1680 of
1680** over every level, has_item, take_item and give_item run; entry 7
**1680 of 1680** over every level, GAME.EXE's skill_unlock run, the stats,
seq_lookup and the frames logged -- the calls in order and all of RAM but
the stack, each.

**In the port**: `godot/scenes.gd` is the four over the same addresses (the
self-test, `the scenes`, 448 of 448); `player.gd _tick` runs the rectangles
before its controller and game_main's cutscene_step after
(`loot.gd scene_arm`, `scene_main`, over the port's bytes with the
machine's four kept in `KFScenes`), and its states 7, 8 and 9 walk the
record (`_scene_frame`, transcribed; `scene_tilt`, `roll` and the kept view
are new fields, added into the view); `crossing.gd` plays the movie and the
fades. `opening.py` transcodes all thirteen `/STR` movies. Run headless on
level 2: into object 97's cell, the walk to (13.5, 9.5), the white fade,
flag `0x6f`, S15, the fade back, the walk, the phase 0, and out of the
rectangle no scene. With entry 7, the same run ends with skill 2 at 20,
spell 25 and flag `0x7d` -- in again, phase `0x10`, refused -- the caretaker
held and objects 70 and 91 gone, and gone still when the level is entered
again (`tools/level3d.py` gives the objects the levels' code frees nodes of
their own, `fNNN`, and `loot.gd` keeps them freed in the level's table). The
walk takes the sound with it (2026-12-25): the chip's main volume 0x7f less
4 a frame on the way there, 0 from the 32nd, the music paused on the last
frame; on the way back the music played on at the first and the volume 4 a
frame up to 0x7f (`player.gd scene_walk`, both states 800 of 800 frames of
the game's own). `str_play` itself puts it at 0 before the movie, up by 8 a
frame of it -- from its caller's `$s4`, which it never sets -- and at 0
after. Not in the port: the sixteen frames an
object takes to go (it goes at once) and `seq_lookup` (no CONVERSATION
records). The inns' nights go through the machine too ("The inn, and a
night's dream"), and a record of 0x10 and over plays a dream.

### Status/records, and running the game's own code

The main page's fourth line, **status/records** (`menu_records`,
`0x8001d784`), is page 1 of the label table -- OFFENSE/DEFENSE and
CONVERSATION under the title STATUS/RECORDS, chosen as the main page is
(`sub_800221e8`). The first is **`ui_ratings_page`** (`0x80023300`), held up
by `menu_ratings` (`0x8001d8a4`) until any button: OFFENSE at (30, 34) and
its eight halves 16 apart from y 50, DEFENSE at (164, 34) and its nine 17
apart from y 51, each label two spaces in and its number in six digits `0x4d`
to the right; `ui_frame(20, 26, 276, 180)` and "return" under it. The
second, CONVERSATION, is `text_pager` (`0x8001d944`), not read yet.

No snapshot shows that page, and none had to. **`tools/mipsrun.py`** is enough
of an R3000 to run GAME.EXE's own code over a snapshot's RAM -- the integer
instructions, the delay slots, the RAM and the scratchpad, the hardware
registers read as 0, ClearOTagR (the console's DMA) and the sound stood in
for. A menu's frame is plain code, so `frame_begin` and a screen's routine
run that way leave in the RAM the packets the game would have sent, and
`tools/gpuframe.py` reads them back. It is checked the way everything here
is: `ui_status_page` and the main page, run over `menu1`'s RAM, draw both of
its buffers' 428 primitives exactly, each at its own pulse. The port's
ratings page and status/records' page are held to what the routine itself
draws (4 sets of ratings, both lines chosen), not to a transcription of it.

### The equipment screen

The main page's third line is **`menu_equipment`** (`0x8001c7a8`). It
builds a list with `ui_menu_label` and then takes its title away (`+0` = 0)
and makes it ten rows from x `0x1b`, y `0x23`, drawn by `ui_panel` in **mode
3**: each row's heading -- ten 24-byte glyph rows at `0x8007f230`, WEAPON,
MAGIC, SHIELD, HEAD, BODY, ARMS, FEET, ITEM 1, ITEM 2 and "[square] BUTTON"
-- and `0x54` to the right of it the name **`equip_names`** (`0x8001c9c0`)
gives: the weapon (`0x801b25af`), magic A (`0x801b25ab`), then
`0x801b25d6`, `d4`, `d5`, `d7`, `d8`, `d9`, `da`, and the button's spell
(`0x801b25ac`) or, with none, its thing (`0x801b25ad`). A spell's name comes
from `0x80080430` (31 rows of 24), a thing's from `0x8007f620`, `0xff` is
nothing. The two-button legend; `ui_menu_chrome` moves the choice.

A line chosen opens **`ui_equip_page`** (`0x8001cbb8`) -- or, for MAGIC and
BUTTON, `0x8001d0c4` and `0x8001d3a0` (below). It lists, with
`item_list`, what `inventory_a` holds of the line's range:

| line | range | then |
| --- | --- | --- |
| weapon | 0..`0x21` | `equip_weapon(id)` |
| shield | `0x33`..`0x3e` | `equip_armour(id, 4)` -- `0x801b25d6` |
| head | `0x22`..`0x29` | slot 0, `0x801b25d4` |
| body | `0x2a`..`0x32` | slot 1, `0x801b25d5` |
| arms | `0x3f`..`0x47` | slot 2, `0x801b25d7` |
| feet | `0x48`..`0x50` | slot 3, `0x801b25d8` |
| items 1, 2 | `0x51`..`0x5e` | slots 5, 6, `0x801b25d9`, `da` |

and a last row "TAKE OFF" (`0x8007f338`) whose id is `0xff`. For an item line
the other item line's thing is counted one less while the list is up, so a
single ring cannot be worn twice: **what is worn is still counted in
`inventory_a`** -- a new character's excellector and leather plate are there, put
in by `reset_story_flags` (`0x8005eacc`: both arrays cleared, then the
excellector (weapon 0), the plate, two earth herbs and an antidote, which every snapshot of
a new character holds). The list is `ui_menu_label`'s -- title EQUIPMENT,
three rows from y `0x93` -- in mode 5, counts "x N" and three buttons, its
selection put on what is worn now (`list_place`). The choice goes through
`ui_prompt(s, 5, 5, id)`: kind 5's words are kind 0's, USE and CANCEL; USE
hands the id to the line's routine and goes back to the ten lines, anything
else back to the list. The thing chosen turns as a model beside the list
(`0x80025be8`), and triangle shows its page (`0x80024f88`).

**`equip_weapon`** (`0x8002bdc0`) puts the id in `0x801b25af`, empties the
weapon meter and the swing strength, sets the swing's pause to `0xa` and its
clock to -1, and, unless the id is `0xff`, points `held_item_record` at the
weapon's record and installs FDAT.T entry `0x62 + id` as `model_table[0x20]`
-- the hand and weapon `draw_held_item` draws (four entries, 18, 19, 25 and
26, hold no model). With no weapon `sub_8002c040` starts no swing and
`held_item_tick` does nothing. **`equip_armour`** (`0x8002bb84`) writes its
slot -- 0..6 are `0x801b25d4`, `d5`, `d7`, `d8`, `d6`, `d9`, `da`, any other
slot none -- and both end in `player_recalc_stats`.

The rest of the two, read whole on 2026-12-11 and held to the game's own
(`tools/against.py`, 420 of 420 runs each over every snapshot): both store
the id's **byte**; `equip_armour` then remakes all seven record pointers at
`0x801b25b8 + 4k`, one for the worn byte `0x801b25d4 + k` --
`0x801e6078 + 32 * id`, which is `armour_table` less 34 records, or 0 for
`0xff`; `equip_weapon` also zeroes the combination's time (`combo_time`),
Seath's sword's guard (`0x801b25b4`) and `0x801b259c`, which nothing in the
four executables reads, sets the swords' spells' learnt bytes from story
flags 39 and 45, and calls `vab_load(2, sound_records[0x60 + b] + 0x2f, 2)`
for the weapon's sound byte `b` on every equip, the same bank or not.
`held_item_record` has no other writer, so it is the record of the weapon in
hand whenever there is one. `draw_held_item` puts the hand in the camera's
space with no view matrix: `RotMatrix` of the record's `+0x3c`, `+0x3e`,
`+0x40` and its `+0x34..+0x38` as the translation (`0x8003e0a8`) -- held
to the game's own (`tools/routines.py held_cases`, the angles and the place
strewn, run until the matrix is in the GTE): **300 of 300** against
`held.gd hand_transform`, the rotation within 20 of 4096 (`RotMatrix`'s own
sine table, 4.5 at the median); the yaw taken the other way fails 204.

**The story byte `player_recalc_stats` reads is story flag `0x61`**
(`0x801ba9e9` = `story_flags + 0x61`), and the level it is held against is
**`current_level_block`** (`0x8018fad8`, the block's byte 0, the level whose
code runs), not `current_level` (byte 1): with the flag 1 on block `0x1a`,
working skill 3 gains `0x32`. Level 26's trigger sets and clears that flag
("The trigger rectangles: opcode 0xe1 and entry 3", above) and calls the
stats again. The port fed the routine a story byte of 0 and the level of
byte 1 until this was read, so on level 26 it lost the `0x32`; put back,
that fails 123 of `equip_armour`'s 420 cases and 107 of `equip_weapon`'s.

**MAGIC** (`0x8001d0c4`) lists, with `sub_8001c6c0`, the spells **0 to
`0x16`** whose record's `+0` is 1 -- the attacking ones only -- each name off
`spell_names` and its MP (`+0x16`) beside it, then "TAKE OFF"; the list four
rows from y `0x83` (`ui_menu_label`'s kind 2 with `+0x1d` 0x83, `+0x1f` 4),
drawn by `ui_panel` mode 4, the selection on magic A, `ui_prompt(s, 5, 4)`,
and `set_spell_a` with the choice. **BUTTON** (`0x8001d3a0`) lists the
things `0x65..0x92` carried (`0x85` left out by zeroing its count while the
list is made) with their counts, then **every** spell unlocked (`0..0x1e`)
with its MP, then "TAKE OFF", in mode `0x10`; the choice goes to
`set_spell_b` and `set_button_item`, each of which clears the other. So the
healing and protecting spells, light among them, are cast from the button
(`bind_map`) and never from magic A.

**The four loops, run whole** (2026-12-18). `menu_equipment`,
`ui_equip_page`, MAGIC's and BUTTON's lists are one loop each: while the
confirm (`+0x3f0`-like word) or the cancel is set, `pad_wait_release`; then,
with the confirm 1, the prompt (not for the ten lines) -- `ui_prompt(s, 5,
5, thing)`, `(s, 5, 4, 0xff)` or `(s, 5, 0x10, thing)` -- whose -1 puts the
cancel back to -0x63 and the list up again; any other answer ends the
screen. With the list up, **the guide is asked at the top of the loop, off
the word the previous `ui_menu_chrome` returned**: TRIANGLE (0x10) without
SELECT (0x100) or START (0x800), and the chosen row naming something --
`ui_guide(s, 0, thing)` for a thing's row, `(s, 1, spell)` for MAGIC's rows
and BUTTON's spell rows, nothing for "TAKE OFF". Then `ui_menu_chrome(s,
things, &confirm, &cancel, kind 0)` -- the rows' things handed in by the
equipment's list and BUTTON's (a1), **none by MAGIC's** (a1 0: a move picks
no model there) -- and on its confirm `ui_sound(0xd)`, two frames of
`ui_panel`. On the way out `sub_80027c8c` and the line's routine. So a word
of UP and TRIANGLE together moves first and opens the guide on the new row;
the confirm and the cancel, 0x20 and 0x40 under every control type, never
meet TRIANGLE. The ten lines' loop (`menu_equipment`) is the same chrome
with no things and no guide, its confirm heard 0xd and the line's screen
run before the next word. **`ui_equip_page` takes the other item slot's
thing out of `inventory_a` itself** while it is up (`0x8001cd10`) and puts
it back as it goes (`0x8001d07c`), after `equip_armour` -- which reads no
inventory. All four run whole by `tools/mipsrun.py` over menu1 against
`tools/ui.py equip_screen_press` and `equipment_page_run`, on random
inventories, spell tables, worn bytes and words, both control types' masks:
**2500 of 2500 runs alike**, the sounds, the guide's calls and the routines
that equip in order (`equip_screens_check`).

`ui_panel`'s columns for the two modes: mode 4 a three-digit number from the
`u32` array at `+0x30` behind the MP sign (`number_digits` mode 3) at x +
0xdb, unless it is -1; mode `0x10` the count (`+0x2c`, "x N", two digits) at
x + 0xe9 unless 0xff, then the cost 0xce further on unless -1 -- the place
carried from one to the next. **Against the game's own `ui_panel`**, run by
`tools/mipsrun.py` over menu1's RAM with random lists laid in: **80 of 80
frames** primitive for primitive (`tools/ui.py panel_check`).

**`ui_panel` in every mode** (2026-12-14). The count "x N" at x + `0xe9`
is drawn in every mode but 2, 3, 4, 8, 9 and `0x10` -- so in 0, 1, 5, 6, 7,
the shops' and `0x11` on; the shops' price (six digits, the G) in `0xa`,
`0xb`, `0xd`, `0xe` and `0xf`, not `0xc`; the quantity in 7 and (with the
gold) `0xa`, `0xb`, `0xe`, the gold alone in `0xd`; the legend's two
buttons in 3, 8, 9 and `0xc`. Two things besides: **the names step by the
label's length** (`+0x23`), not by 24 -- every list the game makes has it at
`0x18`, so they agree; and **`number_digits` divides towards 0 and stores
the remainder as a byte**, so a value of -1 leaves one `0xff`, which ends
the string: a price of -1 draws as nothing, where the first models drew
nines. Held to the game's own over menu1 in every mode from 0 to `0x12`,
with and without `0x8000`, on random lists with the quantity and the gold
laid in: **380 of 380 frames** (`tools/ui.py panel_modes_check`).

**USE MAGIC** (`menu_use_magic`, `0x8001c48c`), the main page's second line,
lists with `sub_8001c6c0` the spells **`0x17` to `0x1e`** whose record's
`+0` is 1 -- the healing and protecting ones, which magic A never takes --
with their MP, under `ui_menu_label(.., 0, 1)`, whose title is the main
page's own label "USE MAGIC"; four rows from y `0x83`, and no "TAKE OFF".
Its cursor is the byte at `gp+0x19` (`0x8009c22d`), put back by
`list_place` on entry and written after every `ui_menu_chrome`, so the
screen opens where it was left; `gp+0x18` is "use item"'s and `gp+0x1a` the
list of `sub_8001dee4`'s, and nothing else writes the three. `ui_panel`
mode 2 draws it: the cost behind the MP sign by the same arm (`.L8`) as
mode 4, and no count. The confirm asks `ui_prompt(s, 0, 2, 0xff)` -- "USE"
and "CANCEL", as "use item" does -- TRIANGLE with neither SELECT nor START
opens the guide (`0x80024f88`), and the cancel, or any button on an empty
list, goes back to the main page. "USE" hands the spell back with `0x1000`
set; `pause_menu` puts the screen behind it back (`sub_80027310`) and calls
`cast_spell` with it (`0x8001a9a0`), so the spell waits as the pending
action, as a button's cast does, and the menu is gone. **Against the game's
own code**, over menu1: the list as `menu_use_magic` builds it, run to its
call after `list_place`, **40 of 40** with none, some or all of the eight
unlocked and the cursor anywhere the byte reaches; drawn by `ui_panel` mode
2, **40 of 40 frames** (`tools/ui.py panel_check`). Its loop is MAGIC's
(above) to the word -- the guide asked at the top off the last chrome's
word, the chrome with no things, `ui_sound(0xd)` on its confirm -- but
for the prompt's kind and the cursor, and the guide's row needs no test for
"TAKE OFF", which it has none of; run whole against `use_magic_run` over
random spell tables (now and then none of the eight), cursors and words:
**2000 of 2000 runs alike**, what it returns, the cursor, the sounds and
the guide's calls (`tools/ui.py use_magic_check`, 2026-12-18).

**STORAGE** (`item_menu`, `0x8001dd94`), the main page's fifth line, is a
page of two lines (page 2 of the label table, "STORE" and "TAKE OUT")
chosen with `sub_800221e8` as "status/records" is, each a list three rows
from y `0x93`: **`menu_store`** (`0x8001dee4`) lists `inventory_a` 0..0x95
with `item_list_unheld` (`0x8001af88`), which counts a thing that is the
weapon (`0x801b25af`), one of the seven worn bytes `0x801b25d4..da` or the
button's thing (`0x801b25ad`) one less -- two less when both item slots
`d9` and `da` hold it -- and leaves it out at 0; **`menu_take_out`**
(`0x8001e1b4`) lists `inventory_b` with `item_list`. Their cursors are
`gp+0x1a` and `gp+0x1b`, written after every `ui_menu_chrome` -- an empty
list's too, as 0. Both pass `ui_menu_chrome` kind 2: **RIGHT raises the
quantity** (`gp+0x48`, which `ui_menu_label` sets to 1) while the chosen
row's count holds one more, **LEFT lowers it** to no less than 1, and **a
move of the selection puts it back to 1** -- `ui_menu_chrome` picks the
new row's thing for the turning model (`menu_model_pick`, "The thing the
lists turn", below), which sets `gp+0x48` to 1 whatever else it does.
*Withdrawn 2026-12-17:* "it stays as the selection moves", which this
paragraph said and the port did, because every check ran the screens with
`menu_model_pick` stood in for as part of the model. The confirm is refused (sound `0xe`, back to
the list) when the chosen row's count is under the quantity or the other
side would reach 100; else `ui_prompt(s, 1, 7, id)` asks "STORE"/"CANCEL"
(`ui_prompt(s, 0xa, 7, id)`, "MOVE"/"CANCEL", for TAKE OUT), "CANCEL"
going back to the list, and the answer moves the quantity across and
returns to the page. `ui_panel` mode 7 draws them: the count at x + 0xe9,
and after the bar `ui_quantity(0)` (`0x80025db8`), a plate at (0xb7, 0x2e)
with "QTY" and the quantity in two digits 0x54 on. **Against the game's
own code** over menu1 (`tools/ui.py storage_check`): both screens run
whole with the pad scripted a word at a time -- the drawing, the models
and the guide stood in for -- **200 of 200 runs** end, read as many words
and leave both inventories, the quantity and the cursor as
`storage_run` does, among them 19 confirms refused for the count and 13
for the other side, 44 prompts cancelled and 21 moves of more than one;
their lists as the screens build them, 200 of 200; mode 7 drawn by
`ui_panel`, 40 of 40 frames.

**SYSTEM** (`menu_system`, `0x8001e484`), the sixth line, is page 3's five
lines: LOAD (`sub_8001e710`; its 0 ends the menu with -3, and
`sub_800305d8` then runs `save_loaded_fixup` and the level's state), two
OPTION screens (`sub_8001ec84`, `sub_8001f004`), BUTTON CONFIG and QUIT
GAME (`sub_8001f8b4`; its 0 ends the menu with -2, `0x8009c3f8` = 2, after
a fade). **BUTTON CONFIG** (`menu_button_config`, `0x8001f31c`) holds the
action scheme (`0x801b25e2`, 0..3) and the movement scheme (`0x801b25e3`,
0..6) in registers while it is up: UP and DOWN turn between the two rows,
LEFT and RIGHT step the row's scheme, held at its ends, the confirm does
nothing, and only the cancel leaves -- storing the two and running
`apply_control_scheme`, which fills the slots (BOOT.md section 6).
`options_screen` (`0x80023fd4`) draws it: the four action buttons at x
0x89 from y 0x31 with the word each scheme gives them ("attack", "event",
"magic", "status", in the orders 0123, 2103, 0321, 2301), the six movement
buttons from y 0x6f with theirs (nine words, "move left" .. "turn right"),
the two schemes' names ("type a" .. "type g") under "action" and "move",
the pulsing bar on the chosen row, the frame, and a legend of its own.
**Against the game's own code** over menu1 (`tools/ui.py options_check`):
the page **112 of 112 frames** -- every scheme, both rows, two pulses --
the screen run whole with the pad scripted, **120 of 120 runs**; and
`apply_control_scheme` for all **28 of 28** pairs of schemes fills the
twelve slots the game writes as `godot/pad.gd apply` does -- the map and
pause slots `0x80081880`, `0x80081882` are never written by it (SELECT and
START, set on the first apply) (the self-test). It also sets
**the menus' confirm and cancel** (`0x8001f858`): action schemes 0 and 1
confirm with CIRCLE and cancel with CROSS -- the masks at `gp+0x38` and
`gp+0x3c` 0x20 and 0x40, the icons at `+0x40` and `+0x44` 1 and 3 -- and
schemes 2 and 3 the other way round; the port's menus had CROSS confirm
whatever the scheme, and take it from the scheme now (28 of 28 against the
game's own).

**OPTION 2** (`menu_display`, `0x8001f004`; page 5) sets five bytes, in its
rows' order: `hud_style` (`0x801b25dd`) and `compass_style` (`0x801b25de`),
0..2, and three switches, 0 or 1 -- `0x801b25df`, which the lists' turning
model of the chosen thing reads (`sub_80025be8` and its loader), `0x801b25e0`,
the walking bob, and `0x801b25e4`, the menus' boxes clear or solid. A new
character has 2, 2, 1, 1, 1 (`sub_8002b64c`). UP and DOWN go round the rows;
the confirm, RIGHT or LEFT change the row's value -- the styles stepping 2, 1,
0, 2 on the confirm and RIGHT and back on LEFT, the switches turned over --
and only the cancel leaves, storing the five and calling `panel_colours`
(`0x8001f274`), which sets the menus' colours: clear, boxes `0x78`, shadow
`0x30`, text `0x80` plus half of what the brightness is over `0x80`; solid,
boxes `0x57`, shadow `0x80`, text `0x30` less that half. The page is
`sub_800252f4(5, 5, row, 1)` and `ui_display_values` (`0x800246bc`): the
styles as three plates lettered A, B, C -- A lit for 2, B for 1, C for 0 --
the switches as "on"/"off" ("clear"/"solid" on the last), the first lit for
1. Two things in it were new to the model: **the values' lit plates pulse
with `gp+0x50`**, a second counter `frame_begin` steps beside the
selection's `gp+0x4c` and never puts back; and **`sub_800252f4`'s fourth
argument is the legend** -- 0 the confirm button at `0x5f`, 1 button 9 at
`0x5b` (the two OPTION pages), anything else no button (no caller). What the
switches do: `render_frame` turns the panel's records 0..12 on with the
style's bit 0 (style 1: HP and MP as bars, `48 * HP / HP max`, and the two
meters over 48) and 15..29 with bit 1 (style 2, the digits), and compass
record 0 with `compass_style`'s bit 0 and record 1 with its bit 1;
`player_vertical` skips the bob when `0x801b25e0` is 0 (`.L31`, the bob 0).
**Against the game's own code** over menu1 (`tools/ui.py display_check`):
the page 72 of 72 frames, every value of the five, half of them with the
panel solid in the colours `panel_colours` gives; the screen run whole on
scripted words 120 of 120 runs; `panel_colours` 20 of 20 at both panels and
ten brightnesses.

**OPTION 1** (`menu_sound`, `0x8001ec84`; page 4) is three sliders, 0..0x80:
the sound effects' volume (`0x801b25db`), the music's (`0x801b25dc`, shown
one more unless 0) and the brightness (`0x801b25e1`, shown as it is plus
0xc0, so 0x40..0xc0 reads 0..0x80). UP and DOWN go round them, RIGHT moves
one 3 on (to 0x80 at most) and LEFT 3 back (to 0); a sample is played as the
first moves and the music's volume set (`sub_800677e8`) as the second does;
only the cancel leaves, storing the three and, with the panel clear, setting
the text colours from the brightness as `panel_colours` would (solid, it
sets nothing). `sub_80024a78` draws the sliders: a track (record 7) at
(0xa5, 0x34) and a knob (record 6, its u 16 further with the panel clear) at
x 0xac + 96 v / 128, y 0x3c, 26 apart. **Against the game's own code** over
menu1 (`tools/ui.py sound_check`): 48 of 48 frames, half with the panel
solid, and the screen run whole on scripted words, 160 of 160 runs -- the
bytes stored and the text colours alike. In the port the brightness reaches
the menus' text (and all that is drawn, below); the sample plays, and since
2026-12-24 the music's volume is set as the slider moves.

**What the brightness brightens: all that is drawn.** `render_frame`'s first
act (`0x800422bc`) puts the brightness byte into the colour word at
gp+0xcc, 0xcd and 0xce, and every drawing routine reads it -- `draw_terrain`,
`draw_model_cell_lit` (the compass), `draw_held_item`, `draw_model_plain`,
`draw_model_lit`, `draw_model_at_eye` (the sky) and the menus' model
(`sub_8004290c`) -- into the scratchpad, from which every primitive builder
(`model_prims` and its three kin, `tile_prims`, `draw_tmd_object`) loads it as
the GTE's colour code (`lwc2` into RGBC): the lit colour is the code times the
light over 0x1000, so 0x80 leaves it as it is, 0xc0 makes it half again and
0x40 halves it, at most 0xff; the depth cue goes from that toward the far
colour, which it does not touch. `hud_draw` hands the panel's sprites the
same byte as their colour. In the port since 2026-12-24: the world's shader
(`scroll.gd`, `bright`, the lit colour times it before the cue, the whole at
most 255 / 128), the sky's (`sky.gd`), the panel's sprites (`hud.gd`,
modulated), the compass's lit colour (`compass.gd`) and the held weapon's
materials (`held.gd`), all from `KFGame.bright`; the menus' model is not in
the port.

**QUIT GAME** (`sub_8001f8b4`) asks "yes" or "no" -- at (0xab, 0xa2) and
(0xe5, 0xa2), immediates in its code, drawn by `sub_80025b24` under the
system page with its last line lit -- starting on "no". Any of the four
directions turns between them; the confirm on "yes" sets `0x800102f8`,
`overlay_arg`, to 1 and answers 0, on "no" -1; the cancel -1. `menu_system`
turns the 0 into -2 after a "please wait" while the music fades
(`0x8001e620`, `sub_8001eb3c`); `pause_menu` hands it on, `sub_800305d8`
sets the game state (`0x8009c3f8`) to 2, and `game_main`'s arm for 2 sets
`next_exe` to 0 and returns to the shell: OPEN.EXE again, whose `open_main`
goes straight to the title on `overlay_arg` 1 (states 3 and 4 are END.EXE,
with `overlay_arg` 2 and 3). **Against the game's own code** over menu1
(`tools/ui.py quit_check`): the frame 8 of 8, and the question run whole on
scripted words, 100 of 100 runs -- the answer, the words read and
`overlay_arg`. In the port "yes" goes back to the shell (`boot.tscn`) the
same way, after the "please wait".

**The message box** (`sub_8001eb3c`: title, lines, n, x, y, w, h, legend)
is how the system's screens talk: two frames of the system page's line
`title` (under 8) on its plate, the n lines (28-byte labels), `ui_frame`,
and with legend 1 the cancel button at (0x80, 0xd6) and "return". QUIT
GAME's "please wait" is one: title 7 ("quit"), the line at (0x78, 0x70), the
frame (0x46, 0x57, 0xb2, 0x42), shown 0x5a times while the music's volume
steps down; LOAD's "checking the memory card" and the rest are others.
**Against the game's own code** over menu1 (`tools/ui.py box_check`): 4 of 4
boxes, with and without the legend and the title.

**The pages of lines, run whole** (2026-12-18). `pause_menu`,
`menu_records`, `item_menu`, `menu_system` and `menu_shop(n)` are one loop
each over `sub_800221e8` (UP and DOWN round the lines, each `ui_sound(0xc)`
and `gp+0x54` cleared; the confirm `0xd` and the line chosen; the cancel
`0xe`), two frames of the page after each word, and the line chosen opens
its screen before the next word. `pause_menu` and `menu_shop` sound `0xc`
once as they come up, after their first two frames. What the screens answer
is read by two of them only: `pause_menu` takes USE ITEM's, USE MAGIC's and
SYSTEM's -- -1 is nothing, anything else ends the page: `sub_80027310(1)`
after -2 and -3, `(0)` otherwise, and a value with `0x1000` (not -1, -2 or
-3) is a spell, `cast_spell(v & 0xfff)`, -1 returned -- and `menu_system`
takes LOAD's and QUIT GAME's: 0 becomes -3 and -2, -1 is nothing, anything
else ends the page with it. After -2 the music fades: `0x5a` times the
"please wait" box (`sub_8001eb3c`, its own two frames) and
`sub_800677e8(seq, v, v)` with OPTION 1's music byte (`0x801b25dc`) one less
each time while above 0 -- so it reaches 0 only from `0x5a` or less; from
0x7f it stops at 0x25 as the game leaves. Run whole by `tools/mipsrun.py` against `ui.py
page_run`, the screens stood in for with random answers (-1, 0, -2, -3, a
spell, anything), both control types' masks, the music's byte anything:
**3000 of 3000 runs alike** -- what each returns, the words read, the
sounds, the screens opened, the restores, the casts and every step of the
fade (`pages_check`). The port's five pages had no sounds of their own, and
the shop's page none as it came up; the fade it now steps too, though it
plays no music to fade.

**The title's screen** is `read_overlay_arg2` (`0x8001fa60`), which
`game_main` runs once, straight after its block of initialisation. That block
has by then zeroed the level block, the flags and the levels' records, the
walked and seen cells and the player block; `init_level_state` has set the
level in hand to 0 and run `sub_8002b64c` -- `new_character` and a new
game's options: `0x801b25db` 0x80, `dc` 0x50, the panel's and the compass's
styles 2, `df` and `e0` 1, the brightness `e1` 0x80, the schemes `e2` 3 and
`e3` 0 into the pad (`apply_control_scheme`), `e4` 1, `spawn_anywhere` 0;
and `load_data_screen` has put up the "Data Loading" card, which the screen
stands over (`sub_80027198`). The card is `LOAD.MSG`, read off the disc into
VRAM (960, 256) and drawn as two quads of `sub_8003c868` (a `POLY_FT4` from
its corners, UVs, page, CLUT and colour, opaque unless asked), both
coloured 0x58: the picture's 120 x 120 at (100, 30) under the TIM's first
CLUT (0x723c, VRAM row 456), and the words' strip, 128 x 24 from v 120, at
(96, 160) under its second (0x727c), gold; the TIM's last 16 rows are never
drawn. The port showed the whole TIM, under the first CLUT, stretched to the
window, until 2026-12-23, behind the title's list until 2026-12-26
(`loadscreen.gd draw_card` now, held to what `load_data_screen` hands over:
`tools/cardq.py data_card`). It stands for all that block reads, 373 blanks by the
recordings' drive -- the archives' directories, the tables of FDAT.T's entry 97, the
resident textures and bank, the model of the weapon in hand -- and then under
`enter_current_level`, another 394 on level 0 until a new game's scene (the game's own
code run from its first instruction, 2026-12-30; the port alike, where it had stood a
second and a half: `disc.gd begins`, `crossing.gd _enters`). Then:

1. "checking memory card" with no title (`sub_8002090c`, `sub_8001eb3c(9,
   ...)`), the card started, `card_state` up to ten times while it answers
   otherwise than 0.
2. Anything but 0 and 2: "memory card is required / for playing this game"
   (`sub_8001fe9c`, from x `0x3c`, `0xc6` wide) until a button, and -1 --
   on NEW as on CONTINUE.
3. Else `sub_800281c4` lists the card (twice when it says full and lists
   nothing). Saves on it: CONTINUE (`overlay_arg2` 1) sounds `ui_sound(0xc)`
   and runs the list; anything else answers -1. None: a full card puts up
   "vacant block is less / then required" (`sub_8001ff94`) until a button;
   -1 either way.

The list is **`sub_8001fc5c`**: `load_rows` under page 3's line 6, five
rows from y `0x73`, `ui_panel` mode 8, and the very loop of `menu_load` --
the chrome, `ui_sound(0xc)` on a row, `ui_prompt(s, 6, 8)`, the cancel
answering -1 -- then "loading" with no title and `save_load_slot`. **Its
failure is not -1**: on 1 or 2 it puts up `sub_80020e6c`'s box until a
button and answers the slot all the same (`0x8001fe70` reads it back;
nothing put -1 there). `game_main` then takes the slot for a save that came
in: `save_loaded_fixup` over the state the block left, `enter_current_level`
-- level 0, the new character -- and neither story flag 9 nor the opening
scene, which wait on -1 (`$s1`). So a save that will not read at the title
starts a game that is neither new nor loaded. **Against the game's own**
(`tools/cardq.py`, `read_overlay_arg2` run whole over menu1 with the card,
the listing, the list and the pad stood in for): 120 of 120 runs, every box
it hands `sub_8001eb3c` with its lines, the waits, the sound, whether the
list ran and the answer -- `menu.gd title_way` and `title_box_args`. And whole
inside `game_main`, the list, the words and the card among it
(`tools/worldframe.py --only start`): 84 of 84 screens.

**In the port** (2026-11-29): `loadscreen.gd` is `game_main`'s block as the
port keeps it (`_init_game`, `KFGame.new_options` for `sub_8002b64c`) and
its branch (`_enter`); it puts the menu's node up over the card and
`menu.gd open_title` runs the screen with no world under it; `titlecheck.gd`
runs CONTINUE end to end on a card of its own into the world, the player
where the save has them. Until then the port drew its own list of titles,
carried the last game's level, records, shop and options into a NEW after
QUIT GAME, and played the opening scene in every world that came up:
`cutscene.gd` asked `/root/Shell`, which is gone once the world's scene
comes in (it takes its answer from `loadscreen.gd`'s `opening_due` now).

**LOAD** (`menu_load`, `0x8001e710`) pauses the music, says "checking" in a
box, probes the card, and lists the saves `load_rows` (`0x8001ea34`) finds
down the card's directory: "data" and the slot's digit, then the save's EXP
and LV -- not read from the save itself but **from its title**:
`save_title_numbers` (`0x80028398`) refuses a file whose name does not start
`BASLUS-00255`, reads its first 0x280 bytes and adds up the six full-width
digits at `+0x2c` and the two at `+0x3e` (a full-width space adds nothing),
the slot coming from the name's 13th character. `ui_panel` mode 8 draws the
list -- ui_menu_label(3, 0), five rows from y 0x73 -- with the u32 column in
seven digits behind its prefix at x + 0x73 and the u8 one in three at 0x5b
further. The confirm asks `ui_prompt(s, 6, 8)`, "yes"/"no"; "yes" shows
"loading", reads the slot (`save_load_slot`) and answers 0, which
`menu_system` makes -3 -- `sub_800305d8` then runs `save_loaded_fixup` and
the level's state. A row chosen sounds `ui_sound(0xc)` first (`0x8001e8e8`),
as menu_save's does. `save_load_slot` answers **0** when the file was read
and its sum holds (after `save_restore`), **1** when the file would not open
or gave fewer than 0x6000 bytes, **2** when the sum is wrong -- three tries,
the last answer kept. Anything but 0 puts up `sub_80020e6c`'s box for it
until a button, and `menu_load`'s -1 has `menu_system` back on its page,
not in the list. (`tools/pseudo.py` showed this routine answering
`save_restore`'s value: it dropped the `move $v0, $zero` in a `j`'s delay
slot and the `move $v0, $v1` past the loop -- TOOLS.md, "Disassembly".) **Against the game's own code** over menu1 (`tools/ui.py
load_check`): `save_title_numbers` on the emulator's card's three saves and
30 titles made up, 33 of 33, the BIOS's calls stood in for (and another
game's file refused); mode 8, 40 of 40 frames. In the port LOAD lists the
card the port reads (by slot -- the directory's order is the BIOS's) and
loads as the title's CONTINUE does, with its boxes (`menu.gd _load`,
`KFCard.load_slot`); the music's pause is not there.

### The shops

A conversation's header byte `+0x12` (the service, `tools/escript.py`) is
looked at at **every** end of a call (`.L19`, where opcode `0xff` jumps and
where `.L18` goes when no step is left): its high nibble 0 opens a shop,
`menu_shop(n)` (`0x80021114`) after `render_frame_bare`; `0x40` the inn;
`0x30`, when the wise fruit's count (`0x801b2530`) is 4, `0x80021aac`.
Five shops are opened: level 0 entity 6 is shop 1, level 1 entity 7 shop
2, level 2 entity 6 shop 4, level 3 entity 7 shop 3, level 4 entity 10 shop
0. `menu_shop` is page 6, "buy" and "sell", chosen as the storage's are,
the cancel ending it and the conversation with it.

**Buying** (`shop_buy`, `0x80021298`): `item_list` over the shop's stock
(`shop_stock`, `0x80080718`, 150 bytes a shop), each row beside it what the
player carries and the price (`shop_rows`, off `shop_prices`, `0x80080a9c`,
u16, 300 bytes a shop), under "BUY"; the list opens at a row of the shop's
own (`shop_start_rows`, `0x8009c298`: 0, 11, 7, 2, 0 -- constants, never
written). Shop 0 is drawn in `ui_panel` mode `0xd` -- the price in six
digits and G at x + 0xa1, the count "x N", and the gold (`ui_gold`,
`0x80025e80`: a GOLD plate at (0xb7, 0x2e), seven digits) -- and sells one
at a time; the others are mode `0xa`, the same with `ui_quantity(1)`, whose
QTY sits under the gold at y 0x4a, and `ui_menu_chrome`'s kind 1: RIGHT adds
one while the gold pays for one more at the row's price and what is carried
stays under 100. The confirm is refused when the gold is short of price
times quantity or what is carried would reach 100; `ui_prompt(s, 3)` asks
yes/no; yes takes the gold, adds the quantity and, at shop 0, takes one off
its stock -- not for item `0x6b`, which it holds 99 of and never runs out
of. **Selling** (`shop_sell`, `0x80021724`): `item_list_unheld` over what is
carried, at the shop's paying price (`shop_pays_rows`, off `shop_pays`,
`0x800811a4`), mode `0xb`, kind 2, the cursor in `gp+0x89`; refused when the
count is under the quantity; yes adds the gold, takes the things, and puts
them **into shop 0's stock** whichever shop bought them, held to 99. Only
shop 0's stock changes, and the save carries its 150 bytes (`card.gd`'s
`items_80080718`). **Against the game's own code** over menu1 (`tools/ui.py
shop_check`): the lists in modes `0xd`, `0xa` and `0xb` with the gold and
the quantity, 45 of 45 frames; `shop_buy` and `shop_sell` run whole for the
five shops on random inventories, gold and words, 200 of 200 runs alike in
gold, inventory, stock and sell cursor, and five runs aimed at shop 0's
stock -- buying `0x6b`, selling into 97..99 -- 5 of 5; dropping the `0x6b`
exception fails one of those, dropping the cap three.

### The inn, and a night's dream

Service `0x4n` puts up **the inn** (`0x8002200c`): page 7, "stay" and "do
not stay", chosen with `sub_800221e8`. Inn 0 -- level 0's innkeeper, entity
7 -- shows the gold and charges **150** (`0x96`): with less, "stay" is
refused with a sound and the choosing goes on; inn 1 -- level 1's, entity 18
-- is free. "Stay" answers 0, and the interpreter's arm starts the scene `n
& 3`: `cutscene_phase` 1, `cutscene_number` n & 3. What follows is
`cutscene_step`'s machine (17 phases, `0x800136a0`): phase 1 tests the
scene record's gate and sets player state 7, which moves the player to the
scene's place; phase 4 calls the level's entry 10 (`level_hooks + 0x28`)
and `str_play`; state 9 moves the player back; phase 8 calls the level's
entry 7 (`level_hooks + 0x1c`, at `0x80061b8c`) with the scene. **The inn's
scenes have no movie of their own**: their record's first byte is `0xff`,
and `str_play` builds the name, for a first byte of 0x10 or more, from its
second template, `\DRM\DXX.S`, with `rand() * 18 >> 15` -- one of the
disc's eighteen **dreams**, at random. **The healing is the level's own
code**, entry 7 of its overlay: level 0's (`0x801e89d8`), for scene 0 alone,
puts the HP at its most and the MP 30 on, held to its most; level 1's
(`0x801e88cc`) puts the HP at its most, for any scene. Nothing in GAME.EXE
heals there -- the HP writers are the eaten things, the spells, the hits,
the revive and the regeneration (`hp_add_capped`, `0x80030be0`, a point at
a time; "What is worn, every frame"). **Against the game's own code** over menu1 (`tools/ui.py
inn_check`): the page 4 of 4 frames, the inn run whole on scripted words
100 of 100 runs (the answer, the words read and the gold), and the two
levels' entry 7 run out of their overlays, laid in from the disc, 24 of 24.
In the port the night goes through the scene machine as the game's does
(2026-10-29; "The scenes"): "stay" leaves `cutscene_phase` 1 and
`cutscene_number` n & 3, and `cutscene_step` takes it from there -- record
0 walks the player to (27.5, 55.5) on level 0, record 1 to (33.5, 38.5) on
level 1, both with the fade to black (`+0xa` 0x82); the dream
(`crossing.gd movie_path`, `tools/opening.py` transcodes the eighteen); the
fade back and the walk back, to (28.5, 56.5) and (34.5, 39.5); and only
then entry 7, the healing. **Withdrawn** from the port: its own night
(`loot.gd _sleep`, `_wake`), which played the dream at once and healed
after it, with no walk.

### The question, `ui_prompt`

**`ui_prompt`** (`0x80024c70`, `(list, kind, mode, thing)`) is every
list's question: its own loop of `pad_read_latch` -- UP or DOWN turns
between the two answers (`ui_sound(0xc)`, `gp+0x54` cleared so the pulse
starts again from 0x30), the confirm answers 0 for the first and -1 for the
second (`0xd`), the cancel -1 (`0xe`) -- and after each word two frames of
`frame_begin`, the thing's model (`sub_80025be8(thing)`), `ui_panel(list,
mode | 0x8000)` and `sub_80025b24` with the two answers at `0x8007e778`
and `0x8007e794`; `pad_wait_release` once answered. Its words go by the
kind:

| kind | first | second | asked by |
| --- | --- | --- | --- |
| 0, 5 | USE | CANCEL | use item, use magic (0); the equipment's three lists (5) |
| 1 | STORE | CANCEL | `menu_store` |
| 2, 3, 4, 6, 7, 8 | YES | NO | buy (3), sell (4), load (6), save (7); nobody 2 or 8 |
| 9 | MAKE IT | CANCEL | the smith |
| any other | MOVE | CANCEL | `menu_take_out` (`0xa`) |

Its frame for every kind 0..0xc, on random lists in the callers' modes, the
first word nothing or UP, against the game's own over menu1: **104 of 104
frames** primitive for primitive (`tools/ui.py prompt_check`, 2026-12-18);
the answers through every screen run whole with it.

### The guide

TRIANGLE on a list, with neither SELECT nor START held, calls
`sub_80024f88` (list, kind, id), and **the description is a picture**: an
`ITEM.T` entry, read off the CD and loaded where the readable pages go (VRAM
960, 256). Kind 0 -- the things in every list -- loads `0x186 + id`, but
`0x21c + id`, a shorter one, while the wise fruits' count (`0x801b2530`) is
under the thing's figure in the 150-byte table at `0x80081780` (which the
save carries, and which level 1's sage, service `0x30`, sets to 4 for a
thing he is asked about); kind 1 -- the spell lists, and the BUTTON list's
spell rows -- `0x2b2 + id`; kind 2 -- buying -- `0x186 + id` whatever the
count. Its frame is the list's title, `ui_frame(0x1b, 0x70, 0x10a, 0x5f)`,
the top 0xfe x 0x50 of the page drawn twice from tpage 0x1f, CLUT 0x7806 --
in the text colour at (0x20, 0x76), depth 0x1d, and in the shadow's a pixel
down and right -- the thing's turning model for the kinds but 1, and the
cancel button with "return"; it stays until the cancel. **Against the
game's own code** over menu1 (`tools/ui.py guide_check`, the CD's read and
the upload stood in for): the page asked for and the frame, 12 of 12, the
count under, at and over the figure; always taking the long page fails
two. `ui.py export_guide` writes the 331 pages the guide can load into
`out/godot/guide/`.

**Run whole** (2026-12-18). It opens with `ui_sound(0xd)` and, for the
kinds but 1, waits out the model's read (`menu_read_wait`); **any kind past 2
loads `0x186 + id` and sets the thing's byte in the table to 4** -- the
sage's write, though no caller passes such a kind. For its own read it
borrows the model's state word (`gp+0x1c`: 1 while reading, the CD's
callback 2) and its sectors and buffer (`gp+0x20`, `gp+0x16c`), and puts
the state word back as it found it. Its loop reads a word, two frames after
each, and **only the cancel ends it, heard `0xe`**, then
`pad_wait_release`. The port opened and left it silently until this was
run; run whole by `tools/mipsrun.py` against `ui.py guide_run`, every kind
0..4, the count about the figure, the state word anything: **150 of 150
runs alike** -- the words read, the entry, the model's thing, the table and
`gp+0x1c` after, the sounds (`guide_runs_check`).

### The thing the lists turn

The lists that show things -- USE ITEM, the equipment's lists and its
BUTTON list, STORE and TAKE OUT, the shops, the sage's -- show the chosen
row's thing as a model, `ITEM.T[id]`, turning by itself behind the list,
while OPTION 2's third switch (`0x801b25df`) is on. Its state is eight
words beside `gp` (`godot/menumodel.gd` keeps them where the game does):

* `gp+0x28`, the thing picked and not yet read (-1, or 0xff, for none):
  **`menu_model_pick`** (`0x80027a9c`) puts the row's id there while the
  switch is on, and sets the list's quantity `gp+0x48` to 1 either way.
  Each list calls it as it opens -- USE ITEM, STORE, TAKE OUT and selling
  with a row to show (`0x8001ab3c`, `0x8001df90`, `0x8001e260`,
  `0x800217f4`), buying whatever its count (`0x800213cc`: an empty
  list's row is whatever its frame held, and the port picks none), the
  equipment's list and BUTTON list only past their last row, "take off"
  or nothing (`0x8001ce54`, `0x8001d5a8`: a count of 2 and over), the sage
  before its first frames (`0x80021b48`) -- and `ui_menu_chrome` after
  every UP or DOWN when its caller hands it the rows' things (a1 not 0:
  those seven, and never the smith's, the spells' or the saves'). A list
  goes through `sub_80027c8c` -- its way out, or USE taken -- and the
  storage's and the shops' pages around their lists (`item_menu`,
  `menu_shop`), which put the CD's callback in first (`sub_80027bb4`).
* `gp+0x1c`, the read: 0 none, 1 under way, 2 done, 3 failed. The CD's
  callback the lists put in (`sub_80027bb4` installs `0x80027ea8`) counts
  the sectors down and sets 2 after the last, 3 on an error. The paper,
  map and key views and `ui_guide` read their pictures through the same
  word, and wait for it.
* `gp+0x2c`, the read's sectors (`read_entry_c`'s answer), handed to
  `file_checksum` once it is in and 0 after; `gp+0x30`, the thing being
  read, -1 once its sum held; `gp+0x24`, 1 once posed into model slot 3
  (`sub_80035c44`, `0x801a92a8`).
* `gp+0x180..0x184`, where it stands, and `gp+0x188..0x18c`, its angles
  (x, the yaw, z); `gp+0x190`, a word added to the yaw each frame.

**`sub_80025be8`** (thing) runs once a frame on those lists, handed the
chosen row's thing -- every caller sets `$a0` to it, `& 0xff`, in the
call's delay slot, the instruction before having set it to the list's
record (*withdrawn*: as first written this paragraph said "a pointer,
never 0xff", read off the instruction before the slot). With the
switch off, or the thing 0xff -- a BUTTON list's spell row, a list's
empty row -- or a read under way, nothing. A thing picked is read: **`menu_model_load`**
(`0x80027ac0`) lets the old one go (`sub_80027b5c`: the posed model or
the buffer freed, `gp+0x1c` and `gp+0x24` 0), starts `ITEM.T[id]` into a
buffer of its own, moves the id from `gp+0x28` to `gp+0x30`, and sets the
place (0, 0, `0x3e8`), the angles 0 and the turn 4 -- and that frame draws
nothing. Otherwise a read in is checked (the CD paused, `file_checksum`;
good, `gp+0x30` -1) and, once checked good, posed once and turned: x and
z kept to 12 bits, the yaw on by `gp+0x190`; `RotMatrix` of the angles
with the place as its translation, a light matrix `[[0x800, 0x800,
-0x800], [0, 0, -0x800], [0x1000, 0, -0x800]]` times it, a colour matrix
all `0xc00`, and `sub_8004290c` draws it. A list going (`sub_80027c8c`)
waits for a read, lets the model go and sets `gp+0x28` -1.

**By hand.** `ui_menu_chrome` ends, after whatever its word did, with
SELECT held: R1 and R2 turn the x angle by `0x20` either way, L1 and L2
the z angle, TRIANGLE and SQUARE quicken and slow the turn by 1; with
START held: R1 and R2 move it along x by `0x20`, L1 and L2 along y,
TRIANGLE `0x20` further, SQUARE `0x20` nearer while it is past `0x280`.
With either held it lets `pad_read_latch`'s latch go (`gp+0x34`) and waits
for the blank after next (`VSync(2)`), so no drain holds the next read and
the model turns every four blanks while the buttons are held ("How a menu
reads the pad"). (The guide's TRIANGLE is the callers' test of
the same word, with neither held.)

**How it is drawn.** `sub_8004290c` puts object 0 of the posed model
through the GTE -- H 200, the offset (160, 120) that `sub_80035394` set at
the start, the background `0x3c0` each, the fog's range `0x4e20..0x5dc0` --
a vertex at a time by RTPS into a table of eight bytes a vertex at
`0x801aac54`: SXY, SZ >> 2, and a depth cue `((SZ >> 2) - (near >> 2)) <<
14 / (far - near)`, 0 below 0 and at 0x1f10 and over both halfwords 0x1f0f
-- so 0 for a thing at z 0x3e8: the fog never touches it. Then
`model_prims(0, 0x64)`: of the textured primitives only FT3, FT4, GT3 and
GT4 (the semi bit apart; `ITEM.T`'s 2108 untextured F3, F4 and G3 are not
drawn at all), each dropped unless NCLIP over its first three corners is
positive, lit on the word at `gp+0xcc` (0x808080) -- NCDS of its first
normal for a flat face, IR0 the corners' mean cue; NCDT of its three for a
gouraud one, and NCDS of a quad's fourth, IR0 the first corner's cue --
and filed at the mean of the corners' SZ >> 2 (a third by the multiply by
0x55555556, a quarter by a shift) plus 0x64, unless that mean is not above
0 or reaches 0x2000. The light matrix being L R, the light stays where the
screen has it as the thing turns. **Against the console:** five snapshots
catch a list with the model up (inv1..3, equip2 and equip3) and each holds
both buffers the GPU was handed, the model's packets among the menu's; the
buffer `draw_buffer_index` (`0x801aeae8`) names was drawn at the angles in
RAM, the other a frame before, the yaw less the turn -- in all five, both
ways round among them. `tools/menumodel.py` reads it so, 10 of 10 buffers
packet for packet, 1759 packets -- corners, colours, UVs, CLUT and page,
command and depth, in order -- and `godot/menumodel.gd draw` holds to the
same 10 (the self-test's `menus: the turning model`). A background of
`0x3b0` fails all ten, a bias of `0x65` all ten.

**Against the game's own code** (`tools/against.py`, the self-test's
`against the game:`): `menu_model_pick` 210 of 210 cases, `sub_80025be8`
-- with `menu_model_load` and `sub_80027b5c` inside it, the read, the
buffer, the CD and the GTE stood in -- 840 of 840, whether it draws among
them, and `ui_menu_chrome` whole through `menu.gd chrome_pad` 1260 of
1260: the list's bytes, the quantity, both answers, the model's words and
the sounds in order.

### The sage

A conversation's end with the service `0x30` -- one talker in the game,
level 1's entity 15 -- runs `sage_choose` (`0x80021aac`, `script_interpreter`'s
`.L23`) when, and only when, the wise fruits' count (`0x801b2530`) is
**4**; else nothing. Over what is on the screen it lists, through
`sage_rows` (`0x8001b150`), the things carried whose figure in the guide's
table is **5** -- on the disc nineteen things have 5 -- under page 8's line
0, as `ui_menu_label` places a list (x `0x1b`, y `0x93`, three rows, the
quantity 1), in `ui_panel` mode `0xc` -- the counts beside the names, no
price, two buttons -- with the chosen thing's turning model; then
`ui_sound(0xc)`, and `ui_menu_chrome` a word at a time -- its second
argument the list's numbers, neither kind that moves a quantity --
`ui_sound(0xd)` on a row. The cancel, or any button on an empty list,
answers -1. Chosen, the thing's figure becomes **4** -- with four fruits
eaten its guide shows the full description from then on -- and the answer
is its page: a switch over the things 2..`0x8f` (`0x800114e8`, the page in
each arm's delay slot) gives the nineteen 300..318, and the thing's own
number to any other, which the disc's table never offers. `script_interpreter`
draws a frame and shows `ITEM.T` `0x1e8` + the answer (`load_entry(6, ...)`),
788..806. **Against the game's own** (`tools/sage.py`, over menu1, the
turning model and the pad stood in for): 40 of 40 frames primitive for
primitive, 80 of 80 runs on scripted words -- the answer, the words taken,
the sounds and the guide's table it leaves; `menu.gd sage_list`,
`sage_press`, `sage_page`, and `loot.gd _sage_page` for the page
(`tools/sage.py --export` writes `read/638..656.png`).

*Corrected in the port:* `_bob` set the bob to 0 whenever the player was
off the ground. In `player_vertical` every path reaches `.L29`, which goes
past the bob when `player_vstate` is not 0 and leaves it as it was; the
zero was read without that branch, and it wiped what `_dying` adds to the
bob while the player is thrown.

`ui_menu_chrome`'s up and down (`0x800223a4`), which every list uses: the
selection moves one and the bar with it, the rows shown moving only when the
bar is at their edge; past either end it goes round, to the last (the rows
showing the end) or to the first. An empty list closes at any button. The
port's "use item" list had placed the selection afresh on each move, which
scrolls differently; it moves as the game does now.

**Against the game**: the snapshots `equip1` and `equip4` (the ten lines,
the weapon and the plate on and then both taken off), `equip2` (the WEAPON
list) and `equip3` (its prompt) are, buffer for buffer, frames the model
draws out of their own state -- the slots, the inventory and the list
records `ui_menu_label` left on the stack (`0x801ffc48` for the ten lines,
`0x801ff7a0` for the list): 8 of 8, and `inv3`, a "use item" list scrolled
to its end, 2 of 2 (`tools/ui.py check_menus`). The turning model is filed
deeper than any 2D part (from depth 0x100 on), so it is left out.

**In the port** (`godot/menu.gd`): the ten lines, the lists, the prompt and
the equipping, as `tools/ui.py` draws them (8 of the 25 screens the
self-test holds); `godot/player.gd equip_weapon`, `equip_armour`, and every
weapon's model in hand (`tools/level3d.py build_held_gltf`), the MAGIC and
BUTTON lines, the USE MAGIC screen and the storage, and the bows (below,
"The bows"). Not there: the turning model and the guide.

### The banners

`announce` (`0x80041eec`) queues a code under `0xf0` in a ring of eight
(`0x801aeaed`, written at `0x801aeaf6`; a full place drops the code), with the
amount beside it for `0x19`. `message_tick` (`0x80041f9c`), which
`render_frame` calls every frame, object_give's included, shows one at a
time: state 1 brightens `0x801aeaf9` by `0x14` to `0x64` (five frames), state
2 holds fifteen, state 3 fades in five, then clears the code -- and the next
ones while they are the same, except the gold -- and starts again. Held to
the game's own (`tools/routines.py message_cases`): the state, the ring, the
take, the hold, the brightness, the amounts and the six sprites strewn,
**600 of 600** calls -- the state, the ring and every sprite's `+0`, u and v
after it -- against `messages.gd tick`; the gold's run cleared as any other
fails 5.

The words are pictures: a 4-bit page at VRAM (640, 256) under the CLUT at
(64, 480), 127 x 14 each, eighteen to a column, so code `c` is at
`u = 128 * (c / 18)`, `v = 14 * (c % 18)`. Read off the page:

| code | | code | |
|---|---|---|---|
| 0 | Level Up | 18 | Fire Magic Up |
| 1 | Strength Up | 19 | Earth Magic Up |
| 2 | Intelligence Up | 20 | Water Magic Up |
| 3 | Magic Learned | 21 | Wind Magic Up |
| 4 | Excellector Up | 22 | Light Magic Up |
| 5 | Sealed | 23 | Spell is Cast |
| 6 | Locked | 24 | Spell is Broken |
| 7 | Wrong key! | 25 | Gold |
| 8 | Tombstone | 26 | Empty |
| 9 | Need More MP | 27 | Worn Off |
| 10 | Nothing Happens | 28 | Broken Sword |
| 11 | Can't Carry Any More | 29 | Broken Shovel |
| 12 | Drew Some Water | 30 | Dead |
| 13 | Magic Power Up | 31 | Dead Body |
| 14 | Broken | 32 | Soldier's Body |
| 15 | Doesn't Open | 33 | Skeleton |
| 16 | No Qualifications | 34 | Skeleton |
| 17 | the digits 0-9, 8 wide at v 238 | 35 | Can't Used Here |

Each matches its caller: `give_item` full announces 11, a chest's lock 5, 6
and `0x17`, an empty chest 26, the broken shovel and sword (types `0xf8`,
`0xf9`) 29 and 28. The gold puts "Gold" in sprite 1 at (160, 203) and the
amount -- `number_digits(amount, 4, 0, 0)`, right-aligned, blanks 10 -- in
sprites 2 to 5. `message_draw` (`0x80041d9c`) draws the six records at
`0x80081928` that are on: bit 1 additive and bit 2 subtractive, coloured by
the brightness, bit 4 subtractive at a quarter of it (its colour bytes
`bright >> 2`); every texel of the page has STP set, so both blend, and
what is left is the brighter of the scene and the word. In the port
`messages.gd` uses the verified `menu.gd number_digits` for the gold and
draws all three bits, and its marker is transcribed rather than partial.

In the port: `godot/loot.gd` (the arms, the locks, object_give's frames and
`KFGame.modal` to stop the world while they run) and `godot/messages.gd`; the
chests and the things are nodes of their own, `kNNN` in the objects
(`tools/level3d.py build_loot`). `godot/selftest.gd` holds both to
`tools/chests.py`, 188 of 188 frames.

### What makes an object solid — found

`collide_query` takes a mask, and bit `0x20` of it means "test the objects".
That branch calls **`object_collide` (`0x80045ac8`)** and leaves its answer —
a slot index, or `-1` — in **`collide_object` (`0x801e6490`)**, beside the
actor answer at `0x801e648c`.

`object_collide` walks all 396 slots and skips three kinds: a type id of
`0xff`, a byte `+0` of zero, and whichever slot is `current_object`. What is
left it tests **two ways**:

| | |
| --- | --- |
| a **circle** | radius = the `u16` at `object_type_table[type] + 4`, through `in_range`. When the row's byte `+3` has bit `0x10` the radius is scaled by the object's own byte `+0x38` over 128 — the same byte `level_state_write` saves |
| an **oriented rectangle** | only when that radius is zero *and* the object's own byte `+3` has bit `4`: half-extents from the row's `+0xe` and `+0x10`, through `in_oriented_rect` (`0x80016d3c`), which is handed the angles at `object+0x24` and turns the offset into the object's frame with `game_cos` and `game_sin` off the halfword after, the yaw at `+0x26` (`lh $a0, 0x2($s2)`) |

So an object's collision is **in its type's row, not in its placement
record** — which is why looking for it in the record found nothing. The
record carries the scale byte that stretches it and the angle that turns it,
and nothing else about it.

On level 0, of the objects live in a RAM snapshot, **24 have a non-zero
radius**, and the values are 128, 150, 200, 400, 450, 500, 600, 750 and
1792 — the same units as the player's own 800.

`player_horizontal` is the other half: it reads `collide_object`, checks the
object's byte `+3` for bit `4` again, and slides the player around it using
the angle at `object+0x26`.

**Held to the game's own since 2026-12-24.** `tools/routines.py
object_cases` runs `object_collide` over every level's table as its own
loader leaves it, a few records hidden (`+0` 0), emptied (the type 0xff),
rescaled (`+0x38`) or moved first, a point near one of the shaped objects
or anywhere, the asker's radius and height and `current_object` strewn:
`collision.gd object_collide` answers the same slot in 1400 of 1400; the
rectangle turned by `+0x24` fails 19 (and 8 of the self-test's 750
recorded steps). `current_object` is set only for a live slot and put back
to 0 as `object_interpreter` ends (`0x8004b4ec`), so the player's and the
effects' queries skip nothing. Before, the port tested the list the build
took off the first frame's table (`collNN.json`'s `objects`), with patches
for what level 5's trees and level 6's statues change; an object the
levels' code hid, showed or moved since collided where the first frame had
it. `emu/bp23.lua` logs every call with the shape and the numbers it was
given.

### The scale triple is a switch, and an object stamps itself into the terrain

`+0x2c`, `+0x2e` and `+0x30` were read as the object's size, `0x1000` being
1.0, and across level 0 they came out `x1.00` on 271 objects, **`x0.00` on 59**
and a scatter between. The zeroes were the clue and they are not a size at all.

One routine writes all three, `0x80044b40`, and it does exactly two things:

```
object_set_present(record, present, restore):
    cell = level_grid + (record.z >> 11) * 800 + (record.x >> 11) * 10
    if record[+0] != 1:  cell += 5           the upper of the cell's two layers
    if present:
        *cell = 0xfc                         the object's own tile id
        record[+0x2c] = record[+0x2e] = record[+0x30] = 0x1000
    else:
        *cell = restore                      the byte the caller hands it
        record[+0x2c] = record[+0x2e] = record[+0x30] = 0
```

So the triple is a **visible / not visible switch** that reaches the renderer
through `ScaleMatrix` (`0x80074910`, PSY-Q's, which multiplies each matrix cell
by the scale and shifts right 12): `0x1000` draws the model at 1:1 and `0`
collapses it to nothing. The 59 objects at `x0.00` are not tiny. They are
switched off, which is what the backlog suspected when it said "some of what
the port drew is not drawn by the game at all".

**Withdrawn: this is not the object collision.** The first reading of it here
said the cell byte was the tile *shape* and therefore that a door "is a terrain
cell while it is shut". Both halves were wrong and the way they were wrong is
worth keeping.

The byte it writes is the layer's **+0** — `cell + 0` when the live record's
`+0` is 1 and `cell + 5` otherwise — and in a cell's five-byte layer that is
the **tile index the drawing uses**, the one `draw_tile` takes the TMD object
from and `draw_cell_walk` skips on when it is `0xf0` or above. The *shape* the
collision reads is `+3` of the layer, `cell[+8]`, and nothing here touches it.
So being present sets the cell's drawn tile to `0xfc`, which is above `0xf0`
and therefore not drawn at all, and going away writes back the caller's byte.

And that byte does not come from the placement record. At
`load_object_placement`'s call site it is `type_row[+0x17]` — **byte 23 of the
object's 24-byte row in the type table**, which is `0` for 296 of the 300
types, `125` for three and `20` for one. The earlier note said "byte +23 of the
disc placement record", which is a different 24-byte record entirely, and the
resemblance is why it went unchecked: 321 placed objects have a non-`0xff`
byte there, and only 22 of them match their cell's own `+5`.

**What is left standing**, because it was established separately: the scale
reaches the renderer through `ScaleMatrix`, which by `0x1000` applies nothing,
and `object_set_present` switches it between `0x1000` and `0`.

**Withdrawn: "the triple is only a switch, and the 59 objects at `x0.00` are
switched off."** `load_object_placement` makes it a size on types with flag
`0x10` -- `p[+0x10] << 5`, so `0x80` is 1.0 -- and those are the trees, types
324 to 326, which is the "scatter" once put down to the graves. And of the 59
zeroes on level 0, **49 are empty slots**; the ten objects are five doors of
class `0x03`, one of `0x54`, and four of `0x51` that the loader takes away. The
doors are zero because a door is drawn by the grid, not as a model.

What the cell byte is *for* is now open again. It is a drawing change, not a
collision one, and the thing to find out is which objects call it with
`present = 1` -- `emu/bp20.lua` logs exactly that.

Read off `0x80044b40` in full, with the two call sites that pass `present = 1`
(`0x800489ec`, `0x8004995c`, in the object interpreter) and the one that passes
`0` (`0x80045570`, in `load_object_placement`, with `restore` from the disc
record). One wrinkle kept because it is in the code: on the "remove" path a
non-zero half at `0x801b2574` takes the *present* branch instead.

**What this does not answer** is the port's half-size objects. The draw path
applies the scale triple and nothing else — `ScaleMatrix` by `0x1000` is
exactly 1.0, the position at `+0x14..+0x1c` goes in unhalved, and the only
halving anywhere near it is in the class `0xf2` path, which draws at the
midpoint of the record's world position and a cell-anchored one. So the factor
is not applied at draw time by the game, and the remaining candidates are the
model's own units and the port's placement.

One thing the same reading does settle: **the Y angle is drawn with `0x800`
added** — half a turn, since `0x1000` is the full circle — at `0x80041374` on
the ordinary path and `0x80040f04` on the class `0xf2` one.

**And the Y matrix itself was the wrong way round in the port.** `rot_matrix_y`
(`0x8001660c`) stores cos at [0][0], `-sin` at [0][2] and `sin` at [2][0] --
`negu $v1, $s0; sh $v1, 4($s1)` and `sh $s0, 0xc($s1)` -- and `tools/level3d.py`
had those two signs swapped, so every object and creature turned by -yaw
instead of yaw: invisible at 0 and half a turn, half a turn wrong at the
quarters. A player caught it as a door swinging the wrong way, with the shove
it gives going the other way from the swing -- `godot/doors.gd` had taken its
offsets from the same wrong matrix. The X and Z builders (`0x80016598`,
`0x80016680`) were right.

**And the port left it out**, for as long as it placed objects: every object
stood half a turn round from the game. Trees, grass and pillars hid it; a
swinging door did not -- at rest its leaf lay inside the wall beside the
doorway, which read as an open doorway, where the game's own screenshot of the
same spot (`out/snap/door1.png`) is the door filling the view. `tools/level3d.py`
adds the half turn now.

### The parameter block, `+0x38..+0x3f`

Offsets here are four higher than they were written before the realignment
above; the block is the same bytes, `0xff` meaning unset, used by 64 of the 88
types seen. It is not a container inventory and it is not a script index — it
is a union, and the class byte in the type table says which reading applies:

| Type | Class | Pattern | Reading |
| --- | --- | --- | --- |
| coin pile 149 | `0x20` | `u16` at `+0x3a` | **gold**, spent by `0x8005dcc0` |
| doors 175–178 | `0x00` | `ff <x> <z> <n> 4e` | `<x>,<z>` is the door's own cell |
| keyhole 257 | `0x00` | `ff ff <k> <n>` | `<k>` is 1–3, presumably which key fits |
| chest 106 | `0x16` | `+0x38` = `00`, becomes `ff` when opened | the "still full" flag |
| tree 324 | `0x00` | `+0x38` = 120–230 in steps of 10 | **its size**, `<< 5` into the scale on flag `0x10`; read off `load_object_placement` |

The pickup path is worth reading in full, because it is the one place where a
field in this block is unambiguous:

```
lhu   $a2, 6($a1)         ; object type id
lbu   $v1, 0x38($a1)
bne   $v1, 0xff, end      ; only ever acts on 0xff
                          ; $s1 = 0x8018fb3c + id*24, the type table
lbu   $v1, 1($s1)
bne   $v1, 0x20, other    ; class 0x20 is gold, and only type 149 is in it
lhu   $a1, 0x3a($a1)
jal   0x80041eec          ; announce it, with 0x19 as the kind
sh    $v0, 6($v1)         ; retire the object: id := 0xff
lhu   $v0, 0x3a($v1)
lw    $v1, (0x801b2534)
addu  $v0, $v0, $v1       ; gold += the field
sw    $v0, (0x801b2534)
```

The type-149 record on level 0 holds `100` there, and 100 gold coins is what
came out of it in play, so this one is settled from both ends. Nothing else on
the level is class `0x20`.

For anything that moves, the neighbouring `+0x36` is motion state, not part of
this block: at `0x8004b288`, inside the object-table walk (`$s2` advances by
`0x44`), it is read, added to world X, then increased by 20 — a velocity under
constant acceleration, clamped at `0x400`.

The star marker on the maps now means "this is gold, and this much", which is
the only reading the code supports. The earlier tombstone table is withdrawn:
those values were the same bytes read at the wrong alignment, under a class
that never reaches the pickup path.

Counts on level 0, over all 346 records: 5 chests, 13 consumables (8 Earth
Herbs, 4 Antidotes, one of type 107) and **three** coin piles, holding 100, 500
and 1000. Three round values in the one field, on the one class, is the
strongest evidence yet that the reading is right. The earlier counts on this
line came from the truncated walk and were roughly half of the truth.

### The game's arctangent, and the UI's four calls

`vec_angle` (`0x80016ab8`) is what nineteen routines use to turn towards
something. It puts the larger of the two components underneath, so the ratio
never leaves [-1, 1], and folds the quadrant back with `0x400`, `0x800` and
`0xc00`:

```
|v| >= |u| and v > 0   ->  (-arctan((u << 12) / v)) & 0xfff
|v| >= |u| and v < 0   ->  0x800 - arctan((u << 12) / v)
|v| >= |u| and v == 0  ->  0
|u| >  |v| and u < 0   ->  arctan((v << 12) / u) + 0x400
|u| >  |v| and u >= 0  ->  arctan((v << 12) / u) + 0xc00
```

Underneath it, `arctan_unit` (`0x800742ac`) is **CORDIC**: twelve iterations
rotating `(0x1000, ratio)` towards the axis and accumulating what each rotation
was worth, out of the table at `0x8009591c` — `511, 302, 159, 81, 41, 20, 10,
5, 3, 1, 0, 0` against `atan(2**-i)` computed as `512.00, 302.25, 159.70,
81.07, 40.69, 20.37, 10.19, 5.09, 2.55, 1.27, 0.64, 0.32`. The last two entries
are zero, so the answer settles before the loop runs out.

Over 20000 random directions the transcription tracks a real `atan2` to within
**4.37 of 4096 units**, and that is not slack in the copy: the table's own
rounding errors sum to 4.66, so the game is that much off from the true angle
and the copy is on it. `tools/movement.py` carries it and
`godot/collision.gd` reproduces it on **400 of 400** directions.

Four routines around `0x80027000` are the whole of how a menu draws, and they
are worth naming because everything above them reads as nonsense otherwise:
`ui_prim_begin` (`0x80027414`) takes the primitive buffer out of
`current_draw_slot + 8`, calls `SetPolyFT4` on it and stamps the current
colour; `ui_prim_quad` (`0x80027494`) fills its four corners and four UV pairs
— the `POLY_FT4` layout exactly; `ui_prim_add` (`0x80027530`) files it into the
ordering table at a depth the caller picks; and `pad_read_latch`
(`0x800279a4`) reads the pad and sets a flag if anything at all is down.

**How a menu reads the pad, and why a held button repeats.** A screen's
loop reads one word (`pad_read_latch`: PadRead whole -- every button held,
not the ones newly down -- and the latch `gp+0x34` set when it holds
anything) and draws two frames, `frame_end` waiting a blank after each.
Eleven of the readers -- `sub_800221e8`, `ui_menu_chrome`, `ui_prompt`,
`ui_guide`, the OPTION screens, BUTTON CONFIG, QUIT GAME, the ratings, the
pager and Ichrius' key -- call `pad_drain_press` (`0x800279d8`) first: with
the latch set it lets it go and looks at the pad again, a VSync between,
while anything is held -- at most eight blanks; on the ninth look, still
held, it gives up and puts the selection's pulse back (`gp+0x4c` 0), and
the read takes the word still held. So a press moves a list once, and a
button held on moves it again every ten blanks, six times a second: the
lists scroll and OPTION 1's sliders climb while a direction is held. (The
symbol's old note had the pulse put back at every release; it is only at
the give-up.) The PAUSE screen and the two views (`sub_8001babc`,
`sub_8001b5c4`) read with no drain, the views after every frame;
`pad_wait_release` (`0x80027a40`), which every choice that opens or leaves
a screen calls (36 callers), lets the latch go and waits for every button
to be let go -- once the two frames of the word that chose are out; it draws
nothing, and the loop after it reads on the very blank they are let go. The
lists that turn a thing stand still a little longer: `sub_80027bb4` takes the
CD's callbacks as one comes up and `sub_80027c8c` puts them back as it goes,
each ending in two `VSync(4)`, the first counted from the last frame's. The
guide's page, the map, a paper and the key wait a `VSync(2)` at the least for
the disc; the last three then draw two frames before they read, and two more
on the way back. `ui_menu_chrome` with SELECT or START held lets the latch go
and waits for the blank after next (`VSync(2)`: the library waits until
the vblank count passes the last VSync's by one, then for the next), so
the model turns every four blanks. `tools/cardq.py held_run` runs
`card_format_question` whole on a pad that changes a blank at a time, the
two routines its own: `menu.gd pad_blank` takes every look and every read
at the same blank, 300 of 300 runs. The port's menus read the word whole
since (2026-12-24); before, they read only the buttons newly down, and a
held direction never repeated.

### What a creature is worth

`actor_take_hit` (`0x8004c668`) is what hurts a creature, and when one dies it
calls **`award_exp(entity[+0x1e])`** — so `+0x1e` of the 120-byte entity
definition is the experience it is worth. Level 0 reads:

| entity | 0 | 1 | 2 | 3 | 4 | 5 | 6..11 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| HP (`+0x12`) | 1000 | 1000 | 1400 | 800 | 300 | 800 | 100..350 |
| experience (`+0x1e`) | 9 | 11 | 28 | 15 | 36 | 18 | **0** |

The six that are worth nothing are the townspeople — entities 9, 10 and 11 are
the three men by the house — so killing a villager gives you nothing, which the
data says outright. And the first threshold is 50, so level 2 is five or six
monsters away.

`actor_attack_player` (`0x800533e8`) is the other direction: it hands three of
its own arguments to `player_take_hit` as damage values.

### Dying, and the crystal that stops it

The recorded session includes a death, and `player_controller` says what
happens. First **all 128 `ai_slots` are cleared to `0xff`** — every creature
behaviour stops. Then:

```
if has_item(107):                     the total-recovery crystal
    actors_retire_marked()
    take_item(107)                    it is consumed
    player_facing = 0x2d5
    player_pos    = 0x1c800           cell 57 exactly, no fine offset
    player_z      = 0xc000            cell 24
    player_y      = -0x3a80
    player_pitch  = 0
    layer         = 5
    level_state_write(current_level_block)
    player_restore()                  0x8002b3a8, then player_recalc_stats
else:
    new_character()                   level 1, and the block seeded afresh
    reset_story_flags()
```

**`-0x3a80` is `-128 × 117`, and 117 is the height byte of cell (57, 24) on
level 0** — so the revival spot is a real place with the floor under it, and
the branch is level 0's. Item 107 is *"this crystal gives total recovery to the
injured body and mind"*, which is exactly what it does: one death, consumed.

**What the revival keeps and what it clears** (`player_restore`, held to the
game's own: `tools/against.py`, 420 of 420). It clears every timer and
effect at `0x801b255c..0x801b2578` -- the poison, the curse's and the
dark's levels and timers, the slow and the paralysis, the three bonuses,
the shield, the light, `objects_forced_present`, the MP's hold -- and
`0x801b25ed`, the fall to death; puts the HP and the MP to their most; and
ends in `sub_80028e9c` (`0x80028e9c`): the bob and its phase, the crouch,
the vertical state and speed, the player's state, the nod (`0x801b2628`,
`0x801b262a`, `0x801b262c`), the tilt and a scene's offsets 0;
`view_angles` the pitch, facing and roll as they stand; `damage_scale`
`0x1000`; no action pending (`0x801b25e9` `0xff`); the run's `0x801b24f5`
and `0x801b24f6` 0; the three planes' depths `0x2710`. Everything else of
the player's block -- the strong blows, the practice, the meters, the
pack, the gold -- is kept. The port reloaded the world with only the pack,
the gold, the character and what is held, and the HP at a fresh node's 50,
until 2026-12-10; it carries the whole block now as a crossing does
(`player.gd carry_over`, `_arrive`) and runs `_restore` and the stats.

Without it the game makes a new character and clears the story flags, and the
log shows the seven-state level load running straight afterwards. `has_item(0x6b)`
is the last thing in the log before that load.

### The spell table, and every spell in the game

`FDAT.T` entry 97 block 4 is **96 records of 24 bytes**, and 95 of them are
byte for byte what a RAM snapshot holds at `0x801b77ec`. The one that differs
is record 29, whose `+0` is 1 in RAM and 0 on the disc — because `+0` is the
**unlocked** flag and a fresh character has exactly one spell, *light*.

| | |
| --- | --- |
| +0 | unlocked. `skill_unlock` sets it when a skill crosses a threshold |
| +0x05 | a one-bit group: 1, 2, 4, 8, `0x10`, in runs down the table |
| +0x16 | the **MP cost**, which `cast_spell` reads |

The names are the last 31 rows of the string table at `0x8007f530` and they
line up one for one:

| | | | |
| --- | --- | --- | --- |
| fire ball 3 | fire wall 10 | fire storm 15 | flame 28, thedek 36 |
| stone 10 | earth wave 17 | meteor 26 | shudom 32 |
| haze 19 | bortecth 27 | | |
| wind cutter 3 | tornado 20 | freeze 26 | walwind 34 |
| lightning bolt 18 | flash 24 | orladin 38 | |
| earth heal 8 | antidote 6 | fire resist 8 | refusal 100 |
| missile shield 8 | light 5 | blessings 18 | |

**Which element each group bit is, is not settled.** 1 is fire and 2 is earth
from the names, and the other three do not line up with a guess: bit 4 holds
*haze* and *bortecth* while bit 8 holds *wind cutter*, *tornado* and *walwind*,
so calling 4 "wind" would be wrong in the obvious direction. The status page's
icons (below, "The menus, as they are drawn") name the five skills -- 0 fire,
1 earth, 2 water, 3 wind, 4 light -- and that order would make bit 4 water
(*haze*) and 8 wind; how a skill's thresholds reach a group is
`skill_unlock_list`'s, not yet read against the bits.

Six of the 31 have no name, at 3, 10, 14, 18, 22 and 24 — the end of each group.
Four of them are shaped like spells and two are not: 3 is in the fire group with
160 of fire for 21 MP (between *fire storm* and *flame*), 10 in *haze*'s group
with 15 of water for 12, 14 in the wind group with 50 slash and 25 wind for 14,
and 24 in the earth group with no attack at all for 11, shaped like the healing
spells it sits among. Neither 18 nor 22 has a cost: 22 is in the `0x10` group
with 80 blow and 80 earth, and 18 has no group and holds the numbers `0x4c`,
`0x4f`, `0x4d`, `0x4e` -- records of the weapons' part, below -- where the others
hold their attacks. **None of the six has any code.** Both switches on the
spell's number send all six to the arms every spell without one shares:
`player_action`'s `0x8002ce84` (35 numbers; a bare return, nothing spawned) and
`cast_spell`'s `0x8002e3d4` (42; it only records `casting_spell`), and 24, which
falls in `cast_spell`'s eight-arm condition switch, lands on `.L13`, the switch's
own default. So one cast would take its MP and do nothing -- data for spells
whose code is not in the game. None of the six is in `skill_unlock`'s five
lists, and nothing else sets their unlocked byte, so the game never lists them.

**The unlocked byte has other writers, for the weapons' spells.**
`new_character` zeroes it on all 96 records and sets it on 29, *light* --
**after** its `equip_weapon(0)`, which sets the swords' spells when story
flags 39 and 45 are up, so a new character never keeps them (held to the
game's own on 2026-12-11; the port had the order the other way);
`skill_unlock` sets it on the 25 its lists hold; and the weapons' spells, records
`0x36..0x4c`, are set by the level's own code: **level 6** (the Forest of Varde),
conversation entity 10 at pc 35 ("How about a lesson before you go?"), calls the
hook arm `ov06:0x801e89b8`, which sets story flag 39 and records `0x38`, `0x3a`,
`0x3c`, `0x3e`, `0x40` and `0x4c`; **level 8** (the Palace of the Wind), entity 0
at pc 13, after "the techniques of swordsmanship…", calls `ov08:0x801e8838`, which
sets flag 45 and `0x36`, `0x37` and `0x42..0x4b`. `equip_weapon` sets the same
two groups again on every weapon put in hand while the flag is set
(`0x801ba9af` is flag 39, `0x801ba9b5` flag 45). A weapon's record (68 bytes at
`weapon_table`) names its two spells at `+3` and `+4`: with flag 39, *ryu-ga*
`0x38`, *capricorn* `0x3a`, *anorium sword* `0x3e`, *vaculacia sword* `0x40` and
*morguline axe* `0x4c`, one each; with flag 45, *excellector* `0x36`/`0x37`,
*Seath's sword* `0x42`/`0x43`, *dark slayer* `0x45`/`0x44`, *triple fang*
`0x46`/`0x47` and the two *moonlight swords* `0x48`/`0x49` and `0x4a`/`0x4b`.
`0x3c` is unlocked with the first group and no weapon names it (weapon 10, the
*groundal blade*, names none). `weapon_may_cast` asks of the weapon in hand whether
its spell's byte is set. None of these records is in the menus' lists, which
stop at `0x1e`, and none has a name. How a weapon casts them is below.

*Corrected:* this paragraph said "nothing else in play sets a spell's unlocked
byte", from a look at four of the sixteen routines that touch the table; it
holds for the 31 the menus list, and not for the weapons' records.

### The weapons' spells: the charged swing, and the combination

(`tools/weapon.py`, `magic_check`.) A weapon casts its spells two ways, both
with no MENU and no magic button: a **charged swing** casts the record's `+3`,
and a **combination** of three buttons starts the second kind of swing
(phase 1), whose spell is `+4`.

**The charged swing.** `swing_start` (`0x8002c040`) with phase 0 sets
`0x801b25b3` when the weapon's meter and the magic meter are both full (5000),
and then `0x801b25b2` to the record's `+5`, the shots. Every frame of the
swing, after the clock moves (`held_item_tick`, `0x8002d81c`): in phase 0,
with a spell at `+3`, `0x801b25b3` set, `weapon_may_cast(0)` allowing it and the
action button **held** (this frame's word, not its edge), a clock inside the
record's window `+0x20..+0x22` (both ends in) spends a shot --
`spell_begin(+3, shots == +5, shots)`, then a shot less -- and a clock
**outside** it sets the shots to 0. So the button held before the window
opens loses them all: the spell comes out only if the action button is pressed
once the window is open, and then every frame it stays held casts one more,
until the shots or the window run out. The swing's end (`.L41`) zeroes the
shots as well. Of the eleven weapons with a spell, the window and shots are:

```
weapon                spell  shots  rate  window
 2 excellector         0x36   1     380   3300..3900
 8 ryu-ga              0x38   5     300   2000..4000
 9 capricorn           0x3a   3     300   2000..3800
11 anorium sword       0x3e   3     350   1290..3100
12 vaculacia sword     0x40   3     250   3300..3900
13 Seath's sword       0x42   8     350   1150..3950
14 dark slayer         0x45   1     350   3100..3800
15 triple fang         0x46   1     350   1660..4010
16 moonlight sword     0x48   1     600   3200..3800
17 moonlight sword     0x4a   1     450   3000..3500
23 morguline axe       0x4c   3     150   1000..3000
```

(items 0, 1 and 2 are all named *excellector*; the third is the one with
spells. The clock moves by the rate each frame from 0.)

**`weapon_may_cast(which)`** (`0x8002cfe0`): may the weapon in hand cast -- `+3`
for which 0, `+4` for which 1. If the record names a spell there, its unlocked
byte (spell_table `+0`) must be set; then the excellector (2) and weapons
`0xd..0x11` may, and every other only with the effective stat (`0x801b2524`)
and the least of the five working skills (`0x801b2526`) both 50 or more.

**`spell_begin(spell, commit, n)`** (`0x8002d130`): short of the spell's MP
(`+0x16`) nothing at all. Otherwise `casting_spell` is the spell's record; on
the commit -- the swing's first shot -- the magic meter and its pause go to 0
and the MP pays, once for all the shots, and `0x36` sounds `0x63` (at 0x6e);
`0x47` sounds `0x61` at every blow; the eye's offset for the spell:
`0x42`'s turned by `n << 9` (`cos >> 3`, `sin >> 3`, `0x258` out), `0x47`'s
`300 n - 300` across and `0x190` out, every other `(200, 200, 400)`; and then
`player_action(spell)` at once, not through the pending action.

**The combination.** `player_turn` (`0x8002fe1c`) writes, first thing every
frame, the table at `gp+0x1b8` (`0x8009c3cc`): `bind_use`, `bind_attack`,
`bind_action`, `0xffff` -- the action scheme's own three buttons, in that
order. `0x801b258c` points into it and `0x801b25aa` is the time left for the
next press: while it is not 0 it counts down a frame, and at 0 the pointer goes
back to the table's start (`0x800302c4`). On a new press of any of the three
(`0x800302d4`), with the record's `+0x24` not 0, `weapon_may_cast(1)` allowing
it and a spell at `+4`: if the press holds the pointed button -- at the
table's start only with both meters full -- the pointer moves on, and either
the next is `0xffff` and the swing begins with phase 1 (`swing_start(1)`,
whose times are `+0x26` and `+0x2e` where phase 0's are `+0x1e` and `+0x2c`),
or `0x801b25aa` is 20, twenty frames for the next press. Any other press, or
the weapon not allowed, sets it to 0. While it runs, the attack button starts
no ordinary swing (`0x80030414`) and the action button casts no magic A. With
the starting scheme that is CROSS, SQUARE, TRIANGLE. Once the pointer stands on
the `0xffff`, any of the three moves it past the table, onto a half that reads 0
(nothing writes `gp+0x1c0`), and the next press sets the time to 0. The
combination's swing starts with no regard to the pause after a blow; only
`swing_start`'s own tests stop it -- a swing running, no weapon, or the
paralysis (`0x801b2568`).

**The second swing.** A frame of a swing reads its times by the phase
(`held_item_tick` `0x8002d7e4`, `.L21`):

```
                     phase 0   phase 1
the clock's rate     +0x1c     +0x24
the first blow       +0x1e     +0x26    (swing_start)
the last blow        +0x1e     +0x28
between blows        --        +0x2a
the first sound      +0x2c     +0x2e    (swing_start)
the last sound       +0x2c     +0x30
between sounds       --        +0x32
```

On a blow's frame (the clock from the blow's time to one rate past it),
`0x801b25b4` is cleared, and in phase 1: **Seath's sword** (13) with the
action button held sets it again and puts the clock back by the rate, so the
blow waits, the guard up -- `player_take_hit` lets nothing through while it is
set and `player_controller` halves both caps of the walk (`0x800313b4`);
every other blow casts `+4`, `spell_begin(+4, clock >= the last blow,
(clock - +0x26) / +0x2a)`, paid on the last only, not gated by
`weapon_may_cast` (the combination was). Then the blow: the last at the full
strength, a push, the pause 10 and the meter 0; one before it at a quarter, the
next blow's time on by `+0x2a`. The six weapons with a second spell:

```
weapon               spell  rate  blows                       sounds
 2 excellector        0x37   200   1200, last 3800, every 2600  1000
13 Seath's sword      0x43   200   1850 only                    0
14 dark slayer        0x44   200   3900 only                    3400
15 triple fang        0x47   200   2000, last 3000, every 500   3100
16 moonlight sword    0x49   300   3800 only                    3100
17 moonlight sword    0x4b   250   3500 only                    3100
```

Weapons 7..12 have the phase-1 times and no second spell, so the combination
never starts them. **The flame rod** (`0x21`): on any of its blows with the
magic meter full, a fire ball -- the cast offset `(-200, 200, 400)`, aimed
as spell 0 is (`sub_8002c164`, speed `0x384`) and spawned as its kind 0 --
with no MP and no meter spent.

**What the spells are, in the effects** (`effect_spawn`, `effect_tick`;
`tools/effects.py`, against the game's own end to end). Ryu-ga's `0x38` takes
wind cutter's two arms, the very addresses (`0x800544b8`, `0x800574b4`):
a wind cutter. Anorium sword's `0x3e` is the fire ball, its spawn arm
(`0x80053e8c`) the fire ball's but for the particle, `0x3b` for 9, and its
tick the fire ball's (`0x80056910`). Capricorn's `0x3a` (`0x800543b4`,
`0x80057f78`): particle `0xa` at `0xc00`, flying flat (effect_move with no
height) turning `0x258` a frame, `+0xe` flipping `0x40` each frame, gone on
what it meets. Seath's sword's `0x42` (`0x80054940`, `0x80058a00`): model
`0x2d` aimed along its velocity as the creatures' bolts are, radius `0x64`
and height `0xc8`, splashing on water just under it in flight. Morguline
axe's `0x4c` (`0x8005422c`, `0x8005758c`): model `0xf`, turning `0xc8` a
frame on two axes and falling 5 a frame faster each frame, a still puff at
its point every frame -- it comes down short, and none of the runs reached
a creature. Vaculacia sword's `0x40` (`0x8005474c`, `0x8005763c`):
particle `0x43` at `0x1400`, turning `0x1f4` a frame, and on what it meets
sixteen puffs flung from the point, each axis `rand() * 500 >> 15` less
`0xfa`.

The rest, read and held to the game's own the same way (`spell_hit_check`,
126 of 126 runs each; the arms are in `godot/effects.gd`):

* **The excellector's two**, `0x36` and `0x37`, share one tick
  (`0x80057aa8`, with `0x31`). The charged swing's are four at once,
  `player_action` handing each its place in the cast (3 down to 0) and 800
  more of the cast offset's depth: model `0x3d`, `0x1800` across and `0xc00`
  high, `0x400` more for each place (`0x80054538`). The second swing's is
  model `0x39` at `0x1b58`, aimed along its velocity (`0x800545c4`). Both fly
  through what they meet -- only the tiles end them -- striking each thing
  once (`+0x44` the latch, cleared on a clear frame) in seven puffs, each
  axis `rand() * 240 >> 15` less `0x78`.
* **`0x3c`** (no weapon names it, the first group unlocks it): model `0x1e`,
  `0x64` across and `0x800` high, starting `0xc8` above the point at `0x1e`
  a frame upwards and falling 5 a frame faster (`0x80057ba8`); where it lands
  it spreads `0x100` a frame and is gone past `0x1000`. **It strikes
  nothing.**
* **Triple fang's first**, `0x46` (`0x8005773c`): model `0x3f`, rolling
  `0x190` a frame. At a life of `0x2d`, fifteen frames out, the cast's one
  splits: two more where it is, the velocity turned an eighth either way --
  `((2vx - vz) >> 1, vy, (vx + 2vz) >> 1)` and `((2vx + vz) >> 1, vy, (2vz -
  vx) >> 1)` -- that split no further (`+0x46` 1). What one meets it strikes
  and **becomes** orladin's burst (`+1` 0x58, `0x28` frames from nothing),
  with a second burst beside it whose `+0` is 3: that one strikes the player
  too.
* **Flash** (`0x14`) is **triple fang's second** (`0x47`), the same two arms
  (`0x80055424`, `0x80059ba8`; `0x12` shares them, with three frames' grace,
  `+0xe` `0x140` and a plain burst). `player_action` hands it the view, the
  cast offset turned by `0x64` a cast, and five numbers: `0x258`, `0x3c`,
  `0x80`, `0x8c`, `0xa0`. A phase in `+7` counts the frames: under `0x64` it
  homes -- **`effect_seek`** (`0x80055db0`): `sub_8004d3c4` along its own
  angles (`0x5dc0`, cones `0x800`) finds a creature, the angles turn towards
  its middle by `+0x48` each -- or, for an effect whose `+0 & 0x40` is clear,
  a creature's flash (volley arms `0x12` and `0x14`, `+0` `0x83`),
  `sub_8002b80c` finds the player: within `0x5dc0` along the ground (in_range
  from the player with the height `0xffff`, which it does not ask, the
  player's `0x6a4` and mode 0, through `sub_8002b8d8`) and within a cone of
  the effect's yaw that effect_seek hands as `0x1000`, so at any bearing; the
  angles turn towards the player's eye, `0x640` up (held end to end,
  `tools/effects.py` `foe-0x12` and `foe-0x14`, 63 of 63 runs each) --
  and `effect_steer` pulls it along them by
  `+0x46` (`+0x4a` within `0x1770`), at most `+0x44` a frame, radius `0xa0`
  -- with a splash on water under it and a still puff behind. Meeting
  something, or at `0x64`, it bursts: model `0x15`, `+7` `0x6e`, `+0 | 3` --
  **the player struck too** -- growing `0x46` a frame from nothing to
  `0x31f`, striking a shell twice its size (`effect_grow` `0x2000`, `0xc00`,
  `0x8000`). It also spawns **a second one of its kind** where it is, `+0 |
  3`, `+7` `0x65` so that it bursts two frames on, handed its angles and only
  two words: the arm reads the other five -- `+0x44..+0x4a` and **the life**
  -- from `effect_tick`'s stack, whatever the last call to hand that many
  left there. The word the life comes from is `sp+0x28`. An effect's puff
  before it in the same pass leaves 1 there, so the second one lives one frame
  and is freed before it bursts. But the first of a frame's effects finds what
  the walking left, and then **the second one does burst**: see "What the
  walking leaves at `sp+0x28`", below.

  **What the walking leaves at `sp+0x28`** (0x801fbd48 with the loop's stack at
  0x801fc000) and at `sp+0x50` and `0x54`, where the first tornado of a frame
  reads its strike's offset: the last writer of the frame, held to the game's
  own frame by frame (`tools/worldframe.py`; `collision.gd low`):

  ```
  a creature's step, actor_move_horizontal's collide_query: tile_collision's
  frame begins 0x58 past effect_tick's less the frames between it and
  actor_tick -- actor_walk_to 0x28, actor_drive 0x38, actor_brake 0x28, the
  fliers' 0x28 and 0x40, going home 0x40, levels 25's and 27's own code 0x48;
  the two probes for a ledge ask 0x40 later. With x, y, z the place asked, tx,
  tz its place in the cell, the word is that frame's
      +0x00 x      +0x08 z      +0x10 the lock instruction 0x18 sets
      +0x18 0
      +0x28 tx - tz   +0x30 -tx - tz   +0x38 tz - tx   +0x40 tx + tz
      +0x48 tz + 0x800                 +0x50 tx + 0x800
      (the sums only for a shape with an instruction in it)
      +0x58 -1, the instructions counted down
      +0x60 the height, the flags in its top bits    +0x64 x   +0x68 y
      +0x6c z      +0x70 the radius    +0x84 a return address
      so at the first word -tx - tz for a walk, z for a drive, tz - tx for
      a flier, and at the second 0 once a walk has asked for a ledge
  a walk that asked the creatures (a marked cell)
                          at +0x50 the last one's record + 0x1e, at +0x54 a
                          return address: 0xd7e4, 10268 back along z
  a push off a creature   0 where one of flag 0x400000 was asked after
  the player's step, a creature's blow, a weapon's hit, a spell's start
                          arctan_unit's frame, its x, y and angle of the
                          twelve turns from +0x00, +0x38 and +0x70 on: it
                          begins at -0x10, -0x40, -0x48 and 0. The step's is
                          the last rectangle object_collide asked; over the
                          hit's lie the push's cosine and minus its sine
  a volley                0x80016854, a return address, and at +0x54
                          arctan_unit's of the aim, from -0x38; arms 0x12 and
                          0x14 theirs from 0x20; where the throw sounds, the
                          sound's bearing's from -0x68
  a volley off a vertex whose arm does not aim
                          0x80016630, game_sin's return in rot_matrix_y
  a behaviour chosen under levels 25's and 27's own code
                          arctan_unit's of the bearing to the player, from 0x30
                          (under actor_tick itself, 0x78: past these words)
  none of these           what the last pass of the effects left
  ```
* **The second moonlight sword's second**, `0x4b` (`0x80056c7c`): model
  `0x44` at `0x1400`, aimed along its velocity, rolling `0xc8` a frame, a
  spark (kind 3: particle `0x45`, `0x4b0` taller a frame, flickering) on
  every third frame of its life. What it meets -- a creature or an object
  struck, the tiles not -- it ends in three bursts of `0x58` (`+0 3`, 0,
  `0x40` and `0x80` across).
* **The moonlight swords' marks**: `0x48` sends `0x78` and `0x49`/`0x4a` send
  `0x7a` (model `0x3a`, `0x1800` by `0xa00` by `0xc00`), each with four
  pillars (`0x5c`, `0x5d`) from the offsets at `0x800818e4`, handed the
  mark's slot. The first flies straight (`0x8005857c`, `effect_move` `0xb4`,
  `0x168` high); the second homes (`0x800584a4`, `effect_seek` at most
  `0x258`, pulled `0x28` -- `0x104` within `0x1000` -- turning `0x24`) and
  takes its last step back. Either, meeting something or with a frame left,
  ends in three bursts (`0x48`: model `0x15`, waiting 0, 1 and 2 frames, then
  growing `0x46` a frame to `0x1f8`, a shell 3.5 times its size), `+0 | 3`.
  A **pillar** (`0x80058624`) slides across the ground under its mark by its
  own velocity, stands on the floor below the mark's height
  (`collide_surface`) as tall as half the room there (`surface - ceiling`,
  `0x4000` at most), and strikes what stands in it (`collide_query` `0x30`,
  radius `0xa`, its height); once the mark's slot is free it shrinks to
  nothing in eight frames (`fixed_madd`, `0x200` a frame) and goes.
* **Dark slayer's two** are `0x7b` (sent by its spell `0x45`) and `0x7c` (by
  `0x44`). `0x7b` (`0x80058790`) is not drawn and lives `0x14` frames: on by
  its velocity, the tiles asked half a step back and where it is
  (`collide_wrapper_actor`, 5 by `0xa`) -- either met frees it -- and every
  frame regardless a sphere `0x45` where it is (model `0x15`, growing `0x46`
  a frame to `0x1a4`, a shell four times it), handed its own `+0`: once it is
  freed that is `0xff`, and the sphere's slot is born free. `0x7c`
  (`0x80058898`): model `0x20`, `0x15e` by `0x2000` by `0x15e`, `0x960` under
  the point, turning `0x190` a frame, on through anything for `0x32` frames.
  Every frame it looks down a column `0x2710` high, centred on its point: the
  first creature standing in it (`actor_spot_taken`, `0x64`) gets a sphere
  `0x44` where it stands, growing to `0x4ec`; with none, **the player** alone
  in it (`collide_query` `0xb0` answering exactly `0x80`) gets one at the
  feet, with the effect's own `+0` -- `0x42`, which strikes creatures, not
  the player.

What is left of the weapons' spells is the sounds, which no arm here plays.

### Casting: the buttons, cast_spell, and what keeps running

(`tools/magic.py`.) **The buttons** are `player_turn`'s (`0x8002fe1c`): the
action button's edge casts magic A (`0x801b25ab`) unless the weapon's own
magic is firing (`0x801b25b2`) or a combination is under way (`0x801b25aa`,
above); `bind_map`'s edge
casts the button's spell (`0x801b25ac`), or uses its thing (`0x801b25ad`), or
announces `0xa` when there is none left.

**The button's thing** (`0x8002ff28`): with one or more of it in
`inventory_a`, `item_eaten_first` (`0x8002fddc`, seventeen arms from
`0x80011a78`) says whether `item_consume` takes it first -- the herbs and
stones `0x68..0x6d`, the two fruits `0x6f` and `0x70`, the potions `0x77` and
`0x78`, but not verdite or the crystals -- and then `use_item(player_pos,
player_pitch, thing)` has it, as when the menu closes on it. So a herb on the
button is eaten on the spot, a key is tried on what is in front, the truth
glass reads what it reads. **Checked against the game's own**: that stretch
(`0x8002febc..0x8002ff88`) run over every snapshot with the edge, the spell,
the thing and its count at random, `cast_spell`, `item_consume`, `use_item`
and `announce` logged -- **1260 of 1260** runs give `tools/magic.py`'s calls
in order. The menu's own way to `item_consume` (`menu_use_item`,
`0x8001adc0`) asks it of every thing from `0x68` to `0x78` but on level 2
(`level_loaded`, `0x8018fadd`) in the cells 10..13 across and 38..42 along,
where the earth herb, the dragon crystal, the blood stone and the moon stone
are kept for the level's own entry 2.

**`cast_spell`** (`0x8002deec`) does nothing while an action is pending
(`0x801b25e9` not `0xff`). The cost is `+0x16`, doubled by the groundal crown
(head `0x26`), halved by orladin's mail (body `0x2e`); short of it, announce
9. Weapon `0x1f` in hand casts nothing. Then the healing and protecting
spells' conditions (`0x80011920`, spell - `0x17`):

```
0x17 earth heal       HP below its most
0x19 antidote         poisoned
0x1a fire resist      0x801b256a not running
0x1b refusal          0x801b256c not running
0x1c missile shield   0x801b256e not running
0x1d light            0x801b2572 not running -- set to 0x384, the MP spent,
                      skill_practice, done: light needs no full meter
0x1e blessings        HP below its most, or cursed, dark, slowed, paralysed
```

Every other spell needs the **magic meter full** (5000). The healing five
practise here; the attacking ones when they strike (`actor_take_hit` calls
`skill_practice` too). Then the meter and the swing's pause go to 0, MP down
by the cost, the spell pending a frame on (`0x801b25ec` = 1), `casting_spell`
(`0x801b2590`) its record, and the cast's offset from the eye (`0x801b2630`,
`2632`, `2634`) -200, 200, 400, which the spell's own arm of `0x80011940`
changes along with **how many shots** (`0x801b25ea`) and **how many frames
apart** (`0x801b25eb`): fire wall 5 three apart from (-2000, 1600, 1000),
fire storm and tornado 3, haze 12, earth wave 2, meteor 4 two apart, flash 5
two apart, flame from (0, -512, 2000), shudom and walwind their own offsets,
the rest one.

**The pending action** (`0x8002ff88`): the delay counts down and at 0
`player_action(spell)` fires -- a 77-arm switch (`0x800117e8`) whose arms 0
to `0x1e` are the 31 spells in table order and `0x36` to `0x4c` the weapons'
magic. While shots remain the delay starts again at the interval.

**`player_turn` whole** (`0x8002fe1c`), the controller's first call each
frame, in order: the combination's table at `gp+0x1b8` (`0x8009c3cc`) --
bind_use, bind_attack, bind_action, `0xffff`, written every frame; the action
button's edge casts magic A (`0x801b25ab`) while the weapon's shots
(`0x801b25b2`) and the combination's time (`0x801b25aa`) are 0; the square
button (above); the pending action; the USE stretch (below), after which,
with USE held, it returns. Then the combination (`0x800302d4`): a fresh press
of one of the three, the weapon record's `+0x24` not 0, `weapon_may_cast(1)`,
its `+4` not `0xff` and the press the table's next (the first only with both
meters at 5000) -- the place moves on, its end (`0xffff`) a swing at once,
else `0x14` frames to the next; anything else ends it (time 0). Last, a swing
(`swing_start`) on the attack button's edge with no pause and no
combination under way. `tools/magic.py turn_check` runs the game's own
whole over every snapshot -- cast_spell, item_consume, use_item,
player_action, weapon_may_cast (its answer drawn) and swing_start logged,
item_eaten_first and meter_gain run as the game's: **1260 of 1260** frames
make the model's calls in order and leave its fields, the combination's
place and table. In the port `player.gd _player_turn` is the routine:
`_cast_buttons`, `_use` and the combination (`KFWeapon.combo`).

**`skill_practice`** (`0x8002a10c`): for each skill k whose bit the record's
group has, `+3` is added to the count at `0x801b250a + 2k`; at 400 the count
is 0 again and the skill one higher -- 999 at most, announce `0x12 + k` below
it -- then `skill_unlock(k)` and the stats.

**The healing and protecting arms** of `player_action`: fire resist and
missile shield spawn two effects of their own kind at the player and set
`0x801b256a` (fire defence +50) / `0x801b256e` (slash, blow and stab +30) to
`0x708` frames, two minutes; refusal spawns one and sets `0x801b256c` to
`0xc8`, the timer that lets no hit through at all; each then the stats. Earth
heal, antidote and blessings only spawn their effect: the healing is the
effect's own (below).

**What those effects do** (`effect_spawn` and `effect_tick`'s arms of their
kinds, `tools/effects.py`):

```
0x17 earth heal    life 8; 4 frames before its end HP + 0x50, to the most
0x19 antidote      life 0x10; 12 before its end the poison gone
0x1e blessings     life 0x10; 12 before its end HP + 0xc8 and sub_8002aa54(7)
0x1a fire resist   two marks (model 0x18) turning +0x40 a frame, gone with
                   0x801b256a
0x1b refusal       one mark (model 0x2f), -0x100 a frame, gone with 256c
0x1c missile shield  two marks (0x18), -0x40 a frame, gone with 256e
```

The three healing ones pulse the lighting every frame of their life through
`sub_8003456c` -- earth heal toward (0xe6, 0xc8, 0xa0), near 0, far 0x59d8 by
`sin(life << 8)`; antidote toward (0xa0, 0xb4, 0xdc) and blessings toward
(0xf0, 0xf0, 0xa0), far 0x4650, by `sin(life << 7)` -- and antidote and
blessings throw sparkles, one and three a frame: puffs (`0x6f`) at
(`rand >> 5` - 0x200, `rand >> 8` + 0xc8, 0x400). The marks and the sparkles
have draw mode `0xe`, whose `+8 & 0xc` picks another matrix than the view's in
`render_walk` (`0x800416d8`) -- they are drawn in front of the eye; the marks
sit at (0xa0, 0x78 +- 7), two half a turn apart (`sub_80053c20`).

**The four matrices.** `+8 & 0xc` chooses what `draw_model_plain` turns an
effect's own turn (`+0x28`, by `matrix_from_angles`) and scale (`+0x30`) by:
**0** `view_matrix`, with 0x800 put on the yaw first (`render_walk` writes the
angles to the scratchpad at `0x1f800114`) -- the effect turned in the world;
**4** `identity_matrix` (`0x8007e4c4`) -- the turn taken against the screen,
whatever the eye's: the particles (`+8` 5) face the eye; **8** `hand_matrix`
-- the view's pitch alone, so upright and turned to the eye's yaw, as the
props are (no effect on the disc takes it); **0xc** none, and with none
`draw_model_plain` takes the place `+0x18` as it stands for the translation
(`0x8003e600`) where the others have the view's turn of its offset from the
eye (`0x8003e558`), its light from the player's own cell -- **and what comes out
of the matrix for the screen**: each corner goes through MVMVA alone, MAC1 and
MAC2 are its x and y in dots, and every face is filed at the depth the caller
names, 0x14 for an effect (`0x8003f0a0`, `0x8003f240`), before all of the world.
So (0xa0, 0x78), where the marks and the sparkles stand, is the middle of the
screen; a sparkle's dots lie over the whole of it, and a mark, model `0x40`, an
eight-sided band 4096 across and 1024 high at a sixteenth, is 256 dots across
its middle and 64 high, turning about its upright by 0x40, -0x100 or -0x40 a
frame (`0x8005b5e4`). *Withdrawn 2026-12-27:* this said a place in the eye's own
space, 160 to its right and 120 below. The matrix in the GTE was held to the
game's, 400 of 400, and what is done with it was not read; a whole frame drawn
by the game's own code showed it (`tools/picture.py`; `effects.gd on_pane`).
**Against the game's own** (`tools/routines.py draw_matrix_cases`): the loop
over one slot, run until `draw_model_plain` has its matrix in the GTE
(`0x8003ee00`), over random views (`view_pose_set` lays the view matrix),
places, turns and scales, in each of the four: **400 of 400 rows**, taken
back into the eye's space through the port's camera (`player.gd
eye_basis`), the rotation within 20 of 4096 a unit of scale and the
translation within three thousandths of the distance -- the game's own
`RotMatrix` is good to about a five-hundredth. A pitch left out of 8 fails
73 of them, the 0x800 left out of 0 all 100 of its, 0xc drawn as 4 all 100,
the camera's pitch the other way 227. The port draws all four since
2026-12-25 (`effects.gd draw_transform`); before, 4 went as the world's and
0xc not at all, so no mark or sparkle was ever seen -- nor could they be:
the port baked 24 models of the resident bank for the effects, the ones the
spells up to flame name, and the marks' 0x40 and 0x57 were not among them,
nor freeze's, thedek's or the weapons' magic's. It bakes all 58 that hold
a TMD now (`tools/level3d.py EFFECT_MODELS`).

**Which of its faces are drawn, and how deep.** `model_prims_semi` takes a face NCLIP
finds positive -- by corners the GTE holds within 1024 dots, and divides by no less
than H / 2 = 100 -- and files it whole at (sz1 + sz2 + sz3) / 12 plus the caller's
bias: -0x3c for an effect, 0xf0 more for a place level with the eye or above it
(`0x8003e6b8`; not with the flags' 0x80), 0x14 for `+8` 0xc. No depth, or a sum outside 0..0x1fff,
and it is not filed (`0x80037f50`). And the GPU leaves out a triangle with two corners
more than 1023 dots apart across or 511 down. So a spell that bursts about the eye
loses nearly all its faces, and one that stands in the floor shows over it. A quad
is tried whole, by its first three corners (`0x80037ff8`), and filed at the mean of all four
(`0x800387a4`). The port
does all of it in `scroll.gd`'s shader, for the bank's models that are not
posed (`effects.gd faced`; a quad's fourth corner comes with the mesh, `tools/level3d.py
build_effects_gltf`). Which of two effects goes over the other -- smoke, which takes away, and
fire, which adds, do not come out alike both ways -- is the filed depth's too, face
by face; Godot orders whole models by their middles, so each is put nearer by what the
faces turned to the eye are nearer than that, and by the bias (`effects.gd _nearer`).

**The light and the rate.** Each of the four arms hands `draw_model_plain`
the same five more (`0x80041744` the first): the floor `+0xa` as `a0`, the
second class `+0xc`, how far `+0x12`, the draw flags `+9` and `+4`. So an
effect is lit as a creature is ("The light it is drawn with", below) -- its
cell's class at the floor `+0xa` names, or for no matrix the player's cell
at `player_layer` -- blended toward the second class, which is 0x34 for
nearly every effect (`effect_setup`) and 0x33 for the particles, by
0x1000: wholly the second's, wherever its fields are set. And the flags
are 5 for nearly every effect -- bit 4, `model_prims_semi`, at rate 1:
every primitive added to what is behind it, the texel times the light, as
the flames are; a few have 4 (half and half) or 0. The port lit the effects
by the level's class 0, baked, and drew opaque whatever primitive the TMD
did not mark semi itself; since 2026-12-25 `effects.gd _light` lights them
at the draw as the creatures are lit (the world's shader,
`KFLight.model_light`) and draws all of each at its flags' rate
(`KFLight.semi_rate`). And `+0xe`, which `render_walk` puts at
`0x1f800084` (`0x800416cc`) and every primitive walker adds to the
primitive's CLUT word (`model_prims_semi` at `0x80037ddc`, the others the
same): a palette further down VRAM, 0x40 a row -- the spore's 0x40, fire
resist's mark 0xc0 and refusal's and missile shield's 0x80, a burst's
`args << 6`, and a spark's flipping between 0 and 0x40 every frame. The port
drew every effect through its model's own CLUT; since 2026-12-25
`tools/level3d.py` writes, beside each level's effects, the four-bit pages
their materials sample and the eight rows of palette from each of their
CLUTs down (`fxpagesNN.json`, `write_effect_pages`), and `effects.gd
page_image` makes a page through the moved palette as `rtim.page4` bakes
one -- colour 0 clear, STP on a semi primitive at the page rate's share --
for the material of each surface (`_row_material`). Held to the bake: level
0's 54 pages through their own CLUTs come out as the PNGs it wrote, texel
for texel (the self-test's `effect pages`). **Against the game's own**: the
same 400 runs as the matrices, the floor, the second class, how far and
`player_layer` strewn and half the places (for 0xc the eyes) in the 166
cells of level 0 whose floors' classes differ -- its lower floor is class
0 everywhere -- the light matrix, the colour matrix and the background in
the GTE and the near and far `fog_range_set` is handed: **400 of 400,
exactly** (`effects.gd light_of` over the port's grid and table, which are
`a1`'s byte for byte). 0xc lit by the place's cell fails 23, the light's
turn without the 0x800 89, the floor not asked 34.

**Which object.** The arms hand `draw_model_plain` `+4` as the animation
and `+0x14` as its clock, and it chooses (`0x8003ee30`): from 0x80 the
model's TMD object `+4 & 0x7f`, whole, its own primitives and vertices; under
0x80 the first object, its vertices `model_animate`'s -- posed by `+4` at
`+0x14` on a model with animations, which of the bank's are three: flame's
head (0x51), walwind (0x5a) and shudom (0x5b), whose arms turn `+0x14` 0x80
a frame -- and its own on any other. So the fire ball (0x31) is three frames
`+4` 0x80 + its phase steps through, a burst's and a spark's two, the props
four. Against the game's own (`tools/routines.py effect_object_cases`): the
loop over one slot run on until the choice (`0x8003eec4`), the object
header it keeps at `0x1f800024` or `model_animate`'s answer, over every model
of the bank and any `+4` it has an object or an animation for: **300 of
300** (`effects.gd object_of`). The port had baked each model's objects into
one node and drew all of a fire ball's frames at once; it bakes a node per
object now (`mNNN_K`) and shows the one chosen, and the first of the three
animated ones posed by `+4` at `+0x14` (`effects.gd _pose`, through
`KFAnim`, whose export carries walwind's and shudom's animations beside
flame's head's since 2026-12-25; the self-test's 613 animation frames hold
their vertices to `tools/anim.py`'s). So `draw_model_plain` is whole in the
port for an effect (`effects.gd _draw_plain`, in its order: the object and
the pose, the matrices, the light, the walker and the palette row) but for
what it does with the ordering table -- each face's depth, its caller's
bias and 0xf0 more for a place level with the eye or above it
(`0x8003e6b8`) -- and the primitive buffer's budget (`0x8003e440`), which
Godot's depth buffer and its own buffers stand for. A slot the view leaves
out is not drawn at all, as `render_walk` does not call it.

**`sub_8002aa54`** is the cure: bit 1 the curse and 2 the darkness (the level
cut to 0x40, the timer 0, so it ramps out), either of them the poison, 1 or 4
the slowing cut to 0x40, 4 the paralysis. Blessings cure all seven.

**Against the game's own `effect_spawn` and `effect_driver`**, the six kinds
spawned as `player_action` spawns them over every snapshot, the player hurt,
poisoned, cursed or not: **126 of 126 runs, 2698 of 2698 frames**, all 128
slots, the player's fields and the 48 lighting records alike.

**The attacking arms** -- spells 0 to `0x16` and the weapons' `0x36` to
`0x4c` -- each aim through **`sub_8002c164`** and spawn effects. The aim: the
start is the cast offset (`0x801b2630`) turned by the view's angles, the
pitch negated, from the eye (0x640 above the feet); the velocity the view's
direction (`direction_from_angles`) times the arm's speed (`vec_scale`); and
between them **`sub_8004d3c4`** picks the creature in sight -- awake (`+9`
1), not `+0xe` 3, within 0x55f0 (twice that with flag `0x20000`), its
bearing and pitch from the player within 0x200 of the view's (flag `0x20000`
instead: a quarter of the distance and 0x200 off each), the least of the two
differences and the distance over 128 -- leaves it at `0x8018fad0` and wakes
it with its behaviour `0x82` (`kind_behaviour_with_op`, `actor_switch`)
unless its `+0x28` has `0x100`. The arms (speed; what they spawn besides the
velocity):

```
fire ball 0 0x384; stone 6, 0x37, 0x46 (and 0), 0x36 (four, the offset's z
800 * 3..0) 0x1f4; 0x3e 0x2ee; 0x40 0x1b8; 0x4c 0x1c2; 0x3c 0x140; 0x3a 0x226;
0x4b 0x2d0; orladin 0x15 0x104                                  -- the velocity
wind cutter 0xd, 0x38, 0x39 0x2bc; flame 4, thedek 5, shudom 9, freeze 0x10,
walwind 0x11 0xfa; 0x42 0x384                         -- and view_angles
0x44 kind 0x7c, 0x45 kind 0x7b (and view_angles), 0x3e8
fire wall 1     0x23a, and view_angles; the offset's x 1000 on each shot
fire storm 2    0x1f4, the creature's slot (0xff none) and the shots left
earth wave 7    kind 7 at the player's feet, 0x43: 0, 0x1000, 0x100, 0x1000, 1
meteor 8        kind 0x5f (0x43), 0x1b58 ahead -- on the creature, led by its
                velocity (+0x50.. << 14 over 650) unless that collides
bortecth 0xc    kind 0xc on the creature, or 0x1b58 ahead at the feet
haze 0xb        0x104, the velocity jittered by rand, 0xe - the shots left
tornado 0xf     two, 0x540 lower, flat, and view_angles, 0 and 1
lightning 0x13  kind 0x71, flat, the creature's distance / 600 - 8 (2 at
                least; 10 with none)
flash 0x14, 0x47  0xaa from the yaw less twice the offset's x (then x + 100),
                and view_angles, 0x258, 0x3c, 0x80, 0x8c, 0xa0
0x48, 0x49/0x4a a weapon's: kind 0x78 / 0x7a from (0, 0, 100) and four more,
                0x5c / 0x5d, from (+-1500, 0, 0) and (+-3000, 0, -2000),
                handed the first's slot
```

**Against the game's own `player_action`**, its effect_spawn,
`kind_behaviour_with_op`, `actor_switch` and `collide_wrapper_actor` stood
in for and what they are handed compared, over every snapshot and its
creatures: **840 of 840 casts** -- every spawn's point, velocity and
argument, the creature woken, and the state left (`tools/magic.py
attack_check`). The effects these spawn are not in the port yet.

**And whole.** The switch's 77 arms off its table: 36 attacking, 6 healing
and protecting, and 35 (`3`, `0xa`, `0xe`, `0x12`, `0x16`, `0x18`, `0x1d`,
`0x1f..0x35`) sharing the routine's end, `0x8002ce84`, as does anything past
`0x4c`. `tools/magic.py whole_check` runs the game's own `player_action` for
every action `0..0x4c` and four past the bound over every snapshot: **1512
of 1512** attacking casts as `attack_check` holds them, **252 of 252**
healing and protecting as `check` does, and **1638 of 1638** of the rest
making no call and leaving all of RAM as it was but the stack. In the port
`player.gd _action` is the switch, into `player_action` (the healing arms)
and `_attack`.

**The fire ball** (kind 0), the first of these effects in the machine.
Spawned as a particle (`sub_80053be4`: model 9 -- `model_table[0x31]` -- mode
5, scale 0x1000), `+0xe` 0x40, its sound (`sub_800532d4`), a life of 0x32,
`+0xd` 1. In flight (`+7` 0) `effect_move` at radius 0xb4 with the height's
top bit set and nothing below it (`effect_collide` takes the low twelve
bits for the half-height, `tile_collision` the low 28), turning 0x12c a
frame. A hit: `sub_80056580` splashes on the water (kind 0x70) when the
point is within 0x1f4 under `surface_plane_18`; then the ball steps back --
**half** its velocity when `game_isqrt((x - the player's x) ^ 2)` is under
0x400, the whole of it otherwise (`0x80056968`: the compiler's `xori`, a
square the source must have meant) -- and `sub_800536f8` hands what it hit
to `actor_attack_player` with its record's attacks, 0x1388 and the caster's
strength (`sub_80053624`: the mean of the working skills whose bit the
spell's group has; 5 for a creature's effect), from eight velocities back.
Then two frames of growth -- `+4` 0x80 + the phase, the scale 0x800 more each
-- and at phase 3 it is gone. `actor_attack_player` is a creature's
`actor_take_hit` for code 0x10 (the creature `collide_query` met, at
`0x801e648c`), `player_take_hit` for 0x80.

**`game_isqrt` and a negative word.** The GTE's `LZCR` counts the leading
*ones* of a negative input and the shift keeps it negative, so the root
reads the 192 halfwords 640 bytes before its table (another table, 446 to
512); `0xfffffff0` gives 0, `0x80000010` 0xdf0. `tools/movement.py` and the
port's `isqrt` read them now: 5010 of 5010 inputs as the game's own.

**Against the game's own `effect_spawn` and `effect_driver`**, `collide_query`,
the sound and `actor_attack_player` stood in for on both sides and what they
are handed compared: **168 of 168 runs, 914 of 914 frames**, all 128 slots,
every query, every hit with its strength and point (`tools/effects.py
fire_check`, water laid under a third of the paths so the splash is in).

**And in the game's own world.** What the ball meets is `collide_query`'s,
flags `0x31`: the tiles; where the cell is marked, the creatures --
`actor_spot_taken`: the first awake one, not dying, not masked by
`actor_skip_mask` (0 while effects run: the controller clears it at
`0x80032104`), not the one acting, its place `+0x26` higher for a follower,
within the asker's radius and its own `+0x1c`, heights its own `+0x1e` and
the asker's -- left at `0x801e648c` for `actor_attack_player`; then the
objects. **The height's top bits are flags**, and only shape opcode `0x18`,
the water's plane, reads them (`0x80033a30`): with `0x80000000` the surface
is the floor -- set, not lowered, and opcode `0x10` no longer heard -- so a
fire ball bursts on water; with `0x40000000` it is the ceiling. Every query
also leaves the three planes (`0x801e647c` the water) in RAM, seeded 100000,
which is where the splash looks. The **splash**, kind `0x70`, three of them on
the surface within 0x190 of the point (rand), each sized by
`random_spread(0x400)` + 0x1000 -- 0x2000 across, 0x2000 its rise -- and
bobbing its height scale by `sin(phase << 8)` for eight frames; their
velocity is the stack's leftover. **Against the game's own code with its own
`collide_query`**, the balls sent at the snapshots' creatures or anywhere:
**210 of 210 runs, 2512 of 2512 frames**, 34 hits on a creature, the splash
among them (`fire_world_check`). The port's `collide_query` asks the
creatures now (`actors.gd spot_taken`, a cell counting as marked within a
creature's radius + 0x800) and its tile query reads the flags, so a fire
ball meets a creature, bursts on water and splashes; what the hit then does
to the creature is the next piece.

**At `player_controller`'s end** (`0x80031f0c`), after the poison:
`0x801b256a`, `256c` and `256e` count down and recalculate the stats at 0;
`0x801b2576` counts down **holding MP at its most** every frame, announce
`0x1b` at its end; `0x801b2578` (`use_item`'s, five on every skill) counts
down, and at 0 the stats and announce `0x1b`.

**And the USE stretch** (`0x80030010`) is whole now: held this frame and the
last, with the feet not the groundal boots, the run's flag counts down, 500
goes from each meter -- an empty one pauses 60 frames, 1 (the weapon's) and 0
(the magic's) with the fu-jin or ichrius' boots (`0x4d`, `0x4f`) -- and
`damage_scale` falls by `0x80` to `0x400`, **and `player_turn` returns
there**: while USE is held no swing starts. Otherwise the magic meter refills
by `meter_gain(the five working skills' mean, rate)` where the rate is the
last cast record's `+1` (a quarter less with helm `0x25`, twice with armour
`0x30`; 0 before any cast), to 5000.

**Against the game's own code**, run over every snapshot with the deciding
fields at random: **1260 of 1260 casts, 1260 of 1260 healing and protecting
actions, 1260 of 1260 frames** each of the pending action, the timers and the
USE stretch -- every field, and every call out (`announce`, `skill_unlock`,
`player_recalc_stats`, `effect_spawn`, `player_action`). `godot/player.gd`
(`cast_spell`, `skill_practice`, `player_action`, `pending_tick`,
`timers_tick`, `use_tick`): 1000 of 1000 as the model.

### The five "rolled stats" are skills, and they unlock spells

`award_exp` rolls for five halfwords at `0x801b2518`..`0x801b2520` on every
level, and then calls **`skill_unlock` (`0x80029f1c`)** for each of them. That
routine compares the skill with five thresholds at `skill_thresholds`
(`0x80081884`, twelve bytes per skill):

```
skills 0-3   20, 35, 50, 65, 80
skill  4     10, 35, 50, 85, 115
```

and for each threshold crossed it walks a seven-byte list at
`skill_unlock_list + 7*k`, finds the first record in **`spell_table`**
(`0x801b77ec`, 24 bytes each) whose `+0` is zero, sets it to 1 and calls
`announce(3)`. So a skill reaching a number **makes a spell available**.

`cast_spell` (`0x8002deec`) settles what that table is: it takes
`spell_table + 24 * spell`, reads the **MP cost at `+0x16`**, doubles it when
the equipment byte at `0x801b25d4` holds `0x26` and halves it when
`0x801b25d5` holds `0x2e`, and announces 9 when `player_mp` is short.

And casting puts an instance in **`effect_slots`** (`0x801b80ec`): 128 slots of
`0x4c` bytes, `0xff` at `+0` when free, a kind at `+1`, a countdown at `+0x10`
that `effect_driver` spends, and a position at `+0x18`. `effect_driver`
(`0x8005bc50`) ticks them once a frame through **`effect_tick`**
(`0x800568bc`), whose first instruction is a **130-arm switch** on that kind
byte, and **`render_walk` has a third loop that draws them** — which is what
says they are things in the world rather than bookkeeping. `player_controller`
clears all 128 on death.

**This subsystem was called "AI" in this repository until now**, on the
strength of `effect_tick` reading the player's position and writing the
player's HP. It does both because a fireball in flight does both. The
creatures are somewhere else entirely: the `0x88` table at `actor_table`, ticked
by `actor_tick`.

### Four of the five skills never grow

`new_character` seeds the five skills from `level_table + 6`, which is
**zero** — the first row is `50, 30, 20, 0, 50` and
that fourth field is what all five are set to. And `award_exp` **tests a stat
before it rolls for it**: a stat at zero is skipped.

A level-1 snapshot has `[0, 0, 0, 0, 10]`, so one of the five is non-zero and
the other four are not. `new_character` sets that one itself: `+10` on skill
4 after the table's zero (`0x8002b56c`). So levelling only ever grows one of
them -- and the others grow two other ways, both read now:

* **Casting.** `skill_practice` (`sub_8002a10c`, given the spell's record)
  goes through the five from 4 down with a bit from `0x10` down: where the
  spell's group (`+5`) has bit `1 << k`, its `+3` is added to a practice
  count at `0x801b250a + 2k`, and at 400 the count goes back to 0 and skill k
  rises by one -- a banner (`0x12 + k`), `skill_unlock`, the stats again. So
  **group bit `1 << k` is skill k**, and with the status page's icons: 1 fire,
  2 earth, 4 water, 8 wind, `0x10` light. The unlock lists agree: skill 0's
  is fire ball, fire wall, fire storm, flame, thedek; skill 2's has haze and
  bortecth; skill 3's wind cutter, tornado, walwind; skill 4's light first.
* **Things.** `use_item`: **verdite** (110) raises every skill by one, the
  five **crystals** (113..117: fire, earth, water, wind, light) their own by
  three, each step with `skill_unlock` and the stats again; the **power fruit**
  (111) raises stat 36 by three, the **wise fruit** (112) `0x801b2530` -- the
  status page's second figure on the "PWR·WIS" line, shown plus one -- by one,
  to 4. A banner the first time each answers: `0xd`, `1`, `2`, `0x12 + k`.

And `skill_unlock` (`0x80029f1c`) does nothing for skills 0..3 until story
flag `0x6d + k` (`0x801ba9f5`) is set; it sets `0x7b + k` when one of k's
spells unlocks. For each threshold reached it unlocks the first spell not yet
unlocked among the first (index + 1) of the skill's list, `announce(3)` each.
21 of 21 snapshots hold exactly the spells it leaves a new character with
their skills (`tools/levelup.py`); the port has all of it (`godot/levelup.gd`
`skill_unlock`, `use_arm`; `award` calls it after each level, as
`award_exp` does at `0x8002a574`).

### Experience, and the table that is not in the executable

`award_exp` (`0x8002a310`) is all of levelling and it is short: add the
experience, cap it at **999999** (`0xf423f`), and while the total reaches
`player_exp_next` and the level byte is below `0xff`, take a level. What a
level *gives* is not computed — it is read out of a table of **99 records of
twelve bytes**:

```
+0  u16   HP maximum at this level          50 at level 1, 999 by level 97
+2  u16   MP maximum                        30 ... 999
+4  u16   added to the stat at +0x36        20 once, then 0, 1 or 2
+8  u32   experience for the next level     50, 110, 187, ... 999999
```

**The table is not in `GAME.EXE`.** It is at `0x8009f114`, which is `0x2914`
past the end of the image, so it comes off the disc — and it is `FDAT.T` entry
**97 at offset 12592**, the same shared blob that carries the cutscene list, the object
type table and the spell table. Found by taking the first thirty-six bytes of
the live table out of a RAM snapshot and searching every file on the disc for
them; one hit.

Checked against every snapshot in `out/snap`: **20 of 20** hold the HP maximum,
the MP maximum and the next threshold their level's record says, and `+0x36`
holds the running sum of the third column — 20 at level 1, 21 at level 2.

Five more figures grow by a coin toss rather than by the table: the halfwords
at `0x801b2518` to `0x801b2520`. **From the fifth down**, for each one **that
is not already zero**, `rand() < 0x6665` adds one — about four times in five.
That is the only place levelling uses `rand`, and it is why two characters at
the same level are not the same character. Everything is then clamped to 999,
and `skill_unlock` runs for each skill from the fifth down. (The model rolled
from the first up until the game's own was run with a sequence of answers:
the order decides which skill a roll goes to.)

Above level 99 the table runs out and the routine goes on by the difference
between record 98 and **record 99** (`0x8002a45c`; `0x8009f5b8` is the table
plus 99 records) — the twelve bytes after the table, zero on the disc and in
every snapshot. So each level past 99 takes 999 off both maxima (wrapping as
the halfwords they are), adds nothing to `+0x36` and a million less to the
threshold. *Withdrawn:* this said the step was the difference between the
last two records, "repeating the last step, for ever" — the table was read one
record short, and the game's own award_exp, run past the table (77 runs), says
otherwise. In an ordinary game none of it runs, because record 98 asks for
1000000 experience and the total is capped at 999999.

**The excellector grows here.** `excellector_grow` (`0x8002a210`) is called
with the experience added and not yet capped. While the pack holds the
excellector in its first or second form (items 0 and 1), **`excellector_mark`**
(`0x801b24ec`, -1 from new_character, in the save) is the experience it counts
from: the first award takes the experience then, and once the experience is
more than **13000** (`0x32c8`) past it, the one in hand (equipped weapon 0 or
1) is exchanged for the next form (`equip_weapon(w + 1)`), the second form in
the pack for the third and the first for the second (take_item, give_item --
the level's entries 11 and 6 with them, "A thing into the pack"), banner 4,
and the mark -1 again, so the next 13000 count from the next award. Holding
neither, the mark is -1. Both forms held grow both at once; with the third
form's arrays full, give_item's banner `0xb` and the second form is gone. The
snapshots: the 13 before any award hold -1, the 8 after the first kill 11 --
its experience (`tools/levelup.py`'s `check_excellector`, consistent, not a
proof). award_exp is called by `actor_take_hit` (`0x8004cb9c`) as a creature
dies of the player's blow or spell, with the kind's `+0x1e` as an s16 --
whatever it is, 0 too.

**Checked against the game's own.** `tools/levelup.py --game` runs GAME.EXE's
own award_exp with `tools/mipsrun.py` over every level as its loader leaves
it -- excellector_grow, skill_unlock, has_item, take_item, give_item and the
level's entries 6 and 11 running as the game's -- with the figures, the level
(to `0xff`, past the table), the skills, the spells, the story flags, the
pack, the weapon in hand, the mark and the award at random, `rand` answering
a sequence and announce, equip_weapon and player_recalc_stats logged: **840
of 840** runs make the model's calls, draw as many rolls and leave the same
RAM, all of it but the stack -- 11 357 levels, 77 runs past the table, 1491
spells unlocked, the excellector grown 376 times (130 in hand, 27 with no room).

`tools/levelup.py` reads the table off the disc and carries the model
(award_exp at the game's addresses, and `award` over a dict of the figures);
`godot/levelup.gd` is the same machine in the port, checked against it on 60
of 60 cases with the rolls given -- the game's `rand` is not reproduced there,
so the port's own levelling draws Godot's -- and `player.gd _award` acts its
equip_weapon, banners and stats as the creature dies.

### What a hit takes off

`player_take_hit` (`0x8002ab18`) was read months after everything around it and
never checked, because nothing in this repository had ever recorded a creature
hitting the player. A session with `emu/bp20.lua` armed did, and the formula
comes out exactly.

It is given **eight attack values and an effect**: slash, blow and stab in
`a0`..`a2`, five magic types in `arg4`..`arg8`, and in `a3` not an attack at
all. Each of the eight goes through `damage_of_type` (`0x8002a5f8`) against the
matching one of the eight defence halves at `0x801b254a`..`0x801b2558` — eight
calls, not nine. `a3`'s low nibble picks one of seven effects off a table at
`0x800117a8` (`0x801b2560` with a stat recalculation, `0x801b2564`, a
percentage roll against `0x801b255a` — the ninth defence half is that
resistance, not a damage type — for `0x801b255c`, `0x801b2568`,
`turn_slow_timer`, a cure, an MP drain), and the whole of it goes on to
`apply_damage`, whose bits 0x40 and 0x80 change the push (below, "A blow knocks
the player back"). An earlier reading counted `a3` as a ninth, "dark" attack;
every hit that settles the formula carries 0 there, so nothing below changed.
Each attack goes through:

```
A = attack * 16
D = ((stat_2524 * 0x801b24f8) >> 8) + defence * 16      0x801b24f8 is 0x1000
if A == 0:  0                                           a type not in the attack
if D == 0:  D = 0x10
d = ( max(0, A - D) + (A * A) / (2 * D) ) / 5
```

**A hit gets through two ways at once**: the part that beats the defence
outright, and a quadratic term that never quite vanishes. So an attack always
does something, and a strong enough one grows faster than a defence can hold
it — which is why armour in this game feels like it slows the bleeding rather
than stopping it.

The eight are summed and scaled twice, and both scales are read off the call
site at `0x8004d358` rather than guessed — `0x1000` into `sp+0x24`, `0xa` into
`sp+0x28`, and `sp+0x10` through `sp+0x20`, the five magic types, all zero,
with `rec+0x11` in `a3`:

```
base = sum of the eight
s1   = (0x1000 * base + 0x8000) >> 16      = base / 16, rounded
dmg  = (0xa * s1) / 10                     = s1
player_hp -= dmg                            apply_damage, 0x8002a6f4
```

**Checked against the game.** In the recorded session a creature hit a fresh
character with `(slash 0, blow 40, stab 30)` three separate times and the log
shows 50 → 36 → 22 → 8, fourteen each time. Against that character's own
defence — slash 13, blow 6, stab 4, out of `out/snap/b.ram` — the model gives
143 for the blow, 79 for the stab, 222 for the sum and **14** for the damage.
`tools/damage.py` reproduces **6 of 6** recorded hits exactly. The seventh, the
one that killed the player, logged `(10, 10, 70)` with effect `0x40`: 30 from
those three against 33 HP, so the five magic attacks that session's bp20 did
not log were not all zero — it logs them now (`m=`), with the call site (`ra=`).
`godot/damage.gd` is the same formula and `selftest.gd` holds the two together
on the same six.

### What a hit leaves behind: the seven effects, and what is worn against them

The rest of `player_take_hit` (`tools/status.py`). Before anything, two things
let a hit through not at all: **`0x801b25b4` set** and **`0x801b256c`
running** (`0x8002ab9c`, `0x8002abb0`). Then five durations, which what is worn
cuts -- the worn bytes are `0x801b25d4` head, `d5` body, `d6` shield, `d7`
arms, `d8` feet, `d9` and `da` the two items:

```
                      paralysis  poison  darkness  curse   slowing
start                 0xc8       0x384   0xa8c     0x546   0x1c2
silver arms 0x41      0x96
silver boots 0x4a                0x2a3
groundal boots 0x4c   >> 1               0x546     0x2a3   0xe1
silver ring 0x53                 >> 2                              either item
gold ring 0x56        >> 2                                         either item
globe amulet 0x58                        >> 1      >> 1    >> 1    either item
luster wing 0x5b                         >> 2      >> 2    >> 2    either item
ichrius' helm 0x29                       >> 2      >> 2    >> 2
ichrius' boots 0x4f   >> 2       >> 2
```

in that order, and then what turns attacks away, `rand` drawn only for a
piece that is worn: the **fire mail** (`0x2d`) the fire attack always; the
**dragon head** (`0x27`), **groundal mail** (`0x30`) and **ichrius' armor**
(`0x31`) slash, blow and stab one time in four (`rand() < 0x2000`); the
**promeus five** -- helm `0x28`, armor `0x2f`, shield `0x3b`, hands `0x45`
(the word at `0x801b25d4` is `0x453b2f28`) and boots `0x4e` -- the three
always; the **groundal** and **ichrius' shields** (`0x3a`, `0x3c`) the five
magic attacks one in four, the **ebony bracelet** (`0x55`) one in two.

The effect's low nibble picks the arm (the table at `0x800117a8`):

```
1  the curse      0x801b255e = 1, 0x801b2560 = curse, player_recalc_stats --
                  before the damage, so the cursing hit meets the halved
                  defence already
2  darkness       0x801b2564 = darkness; 0x801b2572 = 0 puts out the light
3  poison         0x801b255c = poison when (100 * rand()) >> 15 is above the
                  resistance 0x801b255a
4  paralysis      0x801b2568
5  slowing        turn_slow_timer, 0x801b2566
6  MP             less a sixteenth of its most, to 0
7  the poison cured
```

and the damage of the eight goes to `apply_damage` with the whole effect.
**Against the game's own routine**, run by `tools/mipsrun.py` over every
snapshot with each case laid in -- what is worn, the timers, the two ways out,
the attacks, the LCG's seed: **840 of 840 hits**, the fields, the damage and
the `rand` values drawn alike, 743 of them reaching `apply_damage`.

**What keeps running: `sub_80030e14`**, which `player_controller` calls every
frame before it reads the pad (`0x80031118`). Four things go through one ramp,
`sub_80030b24(&level, &timer, most, scale)`: while the level is under the
timer it climbs one a frame; there the timer is zeroed and the level falls
back one a frame -- so an effect of timer T lasts about 2T frames, and the
answer is `level * scale / most`, `scale` itself from `most` up, -1 (and
nothing written) once both are 0.

```
darkness  0x801b2562/64   0x40, 0xc00   the 48 lighting records' background
                                        toward (10,10,10), near toward 0x1388,
                                        far toward 0x1770; a grey 0x80 taken
                                        off the screen by a quarter of it
light     0x801b2570/72   0x40, 0xe10   the background toward (0xdc,0xdc,0xa0),
                                        the far toward 0x4650
flash     0x801b2658 -= 0x801b265a, to 0; red 0x3c added by it (0x1000 most)
curse     0x801b255e/60   0x40, 0xc00   (0x1e,0x1e,0xa) added; its level back
                                        at 0 runs player_recalc_stats
```

The blending is `sub_8003456c` -> `light_records_blend` -> `sub_80034394`: every one
of the first 48 records' `+0x64` colour, `+0x68` near and `+0x6a` far moved
by `fixed_madd` toward its target by the intensity / 0x1000 (a 0xff colour or
a 0xffff distance left alone) and the two distances kept 0x1000 apart.
`light_table_reset` refills the records at the top of every frame, so the
blend is from the level's own each time, not cumulative. The screen's colours
are two records at `0x801aeafe` -- a count, a mode, three s16 -- which
`sub_8003d8ec` adds to and `sub_8003da10` sets, and `render_frame` draws each
asked-for one as a rectangle over the whole screen (`sub_8003d64c`,
`sub_8003d79c`), the sum over the count a byte a channel, at the rate its
mode gives: 1 adds, 2 subtracts -- a quad of the white texel
`screen_fade_draw` uses, so a channel is `(31 * c) >> 4` of 248 and 0x80 the
whole of white; filed at depth `0x30` both, the subtracting one drawn first,
over the planes' tints and an ordinary fade (`0x40`) and under the panel
(`0x28` to `0x18`), the compass (its z / 4, about 11) and the banner and the
dying's fade (1, the banner over it). The paralysis adds its own orange (0x3c,
0x1e, 0) every fourth frame (`0x800313ac`). The hit's flash is set by
`apply_damage` and the two knocks (0xdac, and the step it worked out) and by
the poison (0x960, 0x3c).

**Against the game's own `sub_80030e14`**, over every snapshot with each case
laid in and the records reset each frame as the game resets them: **84 of 84
runs, 13 057 of 13 057 frames**, every field, both screen records and all 48
lighting records byte for byte. In the port (`player.gd` `take_hit`,
`status_tick`): 300 of 300 hits and 40 of 40 runs (6312 frames) as the model
has them. The port blends the table itself (`KFLightTable.blend`, over the
frame's `tile_look`), and everything drawn takes its near, far and background
from there. `tools/level3d.py` bakes the light with the class's background in
it and puts the background's byte in the vertex colour's alpha, which nothing
else reads. Every class a level's cells use (0, 2, 3, 4, 47) is among the 48
the game blends; the one tinted background, class 54's (30, 25, 20), is past
them: the flames, and the second class many creatures take part of their
light of, stay as they are in the dark. What the bake cannot keep is a colour
already clamped at full light, which the darkness then dims from 1 rather
than from above it.

### What is worn, every frame: the periods, two curses and two shields

`player_controller`'s last stretch (`0x80032158..0x800324cc`), after
`held_item_tick`, is what a thing does by being held or worn. It runs whatever
the player's state -- nothing earlier in the routine branches past it, and
its one `jr $ra` comes after -- so a dying player's regeneration still runs
(the dying arm holds the HP at 0 the next frame). Read off the code on
2026-11-04, kf3-enhanced's "Hidden gear effects" and "Regeneration"
(`game-systems.md`) laid over it; in the port since 2026-11-08
(`player.gd worn_tick`, below). In order:

* **The weapon's two periods.** With a weapon in hand, `held_item_record`'s
  u16 `+0x16` and `+0x18`: one HP (`hp_add_capped`, `0x80030be0`) when
  `player_clock` (`0x801b2580`) is a multiple of the first, one MP
  (`mp_add_capped`, `0x80030c6c`) when it is of the second; 0 is never.
* **The earth shield** (`0x35` in `0x801b25d6`): one MP when the clock is a
  multiple of 900 and `sky_on` is set -- and only with a weapon in hand, since
  the branch that skips the weapon's periods (`0x80032164`) skips this too.
* **The seven worn pieces' four periods.** For each of `0x801b25d4..da` that
  is worn, `regen_hp` and `regen_mp` (`0x80030cbc`, `0x80030d68`) on its
  record, through the pointers at `0x801b25b8..0x801b25d0`: `+0x14` one HP
  gained, `+0x16` one lost, `+0x18` one MP gained, `+0x1a` one lost.
* **The evil crescent** (weapon `0x16`): when the clock is a multiple of 150
  and `rand() >> 12` is 0 -- one time in eight -- `paralysis_time` 200.
* **The groundal shield** (`0x3a` in `0x801b25d6`): `sub_8003456c(10, 10, 10,
  0xd05, 6000, 0x800)` every frame -- the background, the near and the far
  each moved half way (`0x800` of `0x1000`) to (10, 10, 10), `0xd05` and
  6000: a dimmer view, the darkness's colour and far ("What keeps running")
  at half strength, with a nearer near.
* **The evil ring** (`0x52` in either of `0x801b25d9`, `da`): when `rand() >>
  7` is 0 -- one frame in 256 -- `poison_frames` 900.
* then `player_clock` + 1 (`0x800324cc`).

**The clock is the frames since the level was entered.**
`place_player_on_terrain` zeroes it (`0x8002b774`) and nothing else writes it.
In the snapshots it runs from 372 to 16 903, and the five taken on menu
screens of one session (`equip1..4`, `menu1`) all hold 551: it stands while a
menu is up, as `player_controller` does. `hp_add_capped` (`0x80030be0`) is the
HP, a u16, plus the delta: at 0 or under, 0 and `player_throw(0)`; over
`player_hp_max`, the most. `mp_add_capped` (`0x80030c6c`) is the same without
the throw, so orladin's guard can kill a player at 1 HP and the phantom crown
only empties the MP. The pointers it reads are `equip_weapon`'s
(`held_item_record = weapon_table + 68 * id`, `0x8002bee4`) and
`equip_armour`'s (`0x801b25b8 + 4k` for the worn byte `0x801b25d4 + k`:
`0x801e6078 + 32 * id`, 0 for nothing): 167 of 167 in the snapshots. `rand`
is drawn only where a curse is: the crescent's once on every 150th frame, the
ring's every frame.

**Against the game's own code** (`tools/worn.py --check`): over every
snapshot, 200 cases each -- the weapon, every slot (the specials among them,
or any armour id), the clock on and off the periods and at the top of a u32,
HP and MP at 0, 1, their most and over it, `sky_on`, the two timers and the
LCG's seed, the pointers made by the game's own `equip_armour` -- the stretch
run from `0x80032158` to `0x800324d0`: **4200 of 4200 runs**, the fields, the
calls (`player_throw`, `sub_8003456c` and their arguments) in order, the draws
and all of RAM but the stack. Among them 370 HP gained, 131 lost, 28 throws,
523 blends, 36 paralyses, 242 poisonings, 44 of the earth shield's MP. Five
wrong models it was tried with -- the earth shield without a weapon, the
ring's poison missing, the slots taken backwards, the clock read after its
+1, no throw at 0 -- fail on 9 to 1256 of the 4200. In the port,
`player.gd worn_tick` copies it, `_worn` runs it at the end of `_tick` and
blends the groundal shield's lighting into the frame's table
(`KFLightTable.blend`), between the light's and an effect's, in the game's
order; the
self-test holds the copy to the model on 210 of 210 frames.

What the records on the disc carry (`tools/equip.py --regen`; FDAT 97 blocks
1 and 2), at 15 frames a second -- 90 frames is six seconds:

| Item | Kind | HP | MP |
| --- | --- | --- | --- |
| `0x0f` triple fang | weapon | +1 every 90 | +1 every 90 |
| `0x10` moonlight sword | weapon | | +1 every 60 |
| `0x11` moonlight sword | weapon | +1 every 60 | +1 every 60 |
| `0x39` orladin's guard | shield | -1 every 240 | |
| `0x54` ivory bracelet | ring | +1 every 90 | |
| `0x58` globe amulet | ring | +1 every 240 | |
| `0x5c` phantom crown | ring | | -1 every 60 |

The two weapons whose gift is in the hit, the blood star (`0x1f`) and the
silence rod (`0x20`), are `actor_take_hit`'s ("A creature takes a hit").

**No set.** The four pieces kf3-enhanced calls the King of the East's --
ryu-ga `0x08`, ryu-jin `0x37`, rai-jin `0x42`, fu-jin `0x4d` -- are never
tested together. Of the 103 reads of the eight slots straight from their
addresses, none compares one with `0x08` or `0x37`; rai-jin is tested alone,
on the arms, and fu-jin alone, on the feet. Rai-jin is one of three arms
pieces in `held_item_tick`'s refill (`0x8002de1c`): the weapon record's `+1`,
the rate `meter_gain` divides by, three quarters with rai-jin, one and a half
with groundal arms (`0x44`), a half with ichrius' gloves (`0x46`) -- the
greater the rate the slower the meter fills, so rai-jin and the gloves fill
it faster and groundal arms slower. **Against the game's own**
`held_item_tick` (`tools/weapon.py refill_check`): its idle frame over every
snapshot with a weapon that is not a bow, the clock -1 and the attack button,
the pause, the stat, the meter and the arms at random, **420 of 420 runs**,
the meter, the pause and all of RAM but the stack; a model without the arms
fails 57 of them. In the port since 2026-11-08 (`weapon.gd refill`). Fu-jin,
like ichrius' boots (`0x4f`), makes the meters' pause 1 frame instead of 60
(`player_turn`, `0x800300b4`; "Casting", above).

### The 191 opcodes that share a target are not doing nothing

`object_interpreter`'s table has 44 distinct targets and **two of them are not
handlers**:

* `0x8004b4b4`, which 191 opcodes reach, loads `level_hooks` (`0x8018fae0`),
  takes its `+0x24` and calls it. An object whose class has no handler of its
  own is **handed to the level's own code**, which is the opposite of the
  "shared do-nothing tail" this document called it at first.
* `0x8004b4d0` is the loop's `continue`, `$s2 += 0x44`. The two opcodes that
  point there, `0xe5` and `0xe9`, do nothing — which is what section 5 already
  said from the drawing side.

A breakpoint on `0x8004b4d0` therefore fires for every object that finishes,
not for those two opcodes, and that is what the recorded session showed.

### 5.1 The player stat block, `0x801b24e0`

The starting addresses are the GameShark code list for SLUS-00255 on
gamehacking.org — the one published source aimed at this exact disc. Each was
then checked here: all are referenced by `GAME.EXE`, and the values track the
HUD across `out/snap`. Reader: `tools/player.py`, and the live map shows the
line at the top of the sidebar.

| Address | Type | Contents | Check |
| --- | --- | --- | --- |
| `0x801b24e4` | u32 | experience | 0 → 48 → 59 as the character advances |
| `0x801b24e8` | u32 | experience for the next level | 50 at level 1, 110 at level 2 |
| `0x801b24f0` | u32 | level | 1 / 2 across the snapshots; `0x8002b4bc` writes it |
| `0x801b24fa` | u16 | **maximum** HP | 50 at level 1, 57 at level 2 |
| `0x801b24fc` | u16 | **current** HP | 22 while the HUD read `HP 022` |
| `0x801b24fe` | u16 | **maximum** MP | 30 at level 1, 34 at level 2 |
| `0x801b2500` | u16 | **current** MP | 30 while the HUD read `MP 030` |
| `0x801b2502` | u16 | weapon recharge, 5000 when full | matches the "Rapid Weapon" code |
| `0x801b2506` | u16 | magic recharge, 5000 when full | matches the "Rapid Magic" code |
| `0x801b2534` | u32 | gold | 0 → 37 → 51; `0x8005dcc0` adds pickups to it |
| `0x801b2538` | u16×8 | offensive rating | slash 39, blow 32, stab 9 at the start |
| `0x801b254a` | u16×9 | defensive rating, the ninth the poison resistance | slash 13, blow 6, stab 4 at the start |

One correction to the published list, which it had no way to notice, and one
this document made of it and took back:

* **HP and MP are stored maximum first, current second.** The "Infinite HP"
  code writes both members, so it never had to tell them apart. `chest1.png`
  shows `HP 022` against 50 and 22 in RAM; `door1.png` shows `HP 050 MP 030`
  against maxima of 57 and 34.
* **eight offense halves and nine defense halves** -- `0x801b2538..0x801b2547`
  and `0x801b254a..0x801b255b` -- which is what the list has. **Withdrawn**:
  this line called both **9-wide arrays**, slash, blow, stab, then dark, holy,
  fire, earth, wind, water, and blamed the list for naming a "dark" entry on
  the defensive side alone, which would have put every magic label it gives
  for offence one slot low. The list was right. **Settled by the game's own page**:
  `ui_ratings_page` (`0x80023300`), run over a snapshot's RAM with each half
  set apart (`tools/mipsrun.py`), labels the offense halves slash, blow, stab,
  holy, fire, earth, wind, water magic and the defense ones slash, blow, stab,
  dark, fire, earth, wind, water magic -- and draws the ninth defense half
  (`0x801b255a`) fourth, as **POISON**. What the code says besides:
  `player_recalc_stats` (`0x80029500`) writes **eight** offense halves and
  **nine** defense halves, and the ninth defense half (`0x801b255a`) is filled
  from the armour record's `+8` -- the hole in the eight `+2..+0x12` it adds
  one per rating -- and is the **poison resistance** `player_take_hit` rolls
  against. Five pieces carry one (ids 74, 76, 79, 83, 86: 25, 50, 75, 75, 5).
  The routine whole -- the curse halving, the three bonus timers, thirteen
  things worn by id, the clamps -- is `tools/equip.py recalc()`, 483 of 483
  values over 21 snapshots (one, `equip4`, with nothing worn or wielded),
  and `godot/equip.gd recalc()`, which the
  player now calls where the game does: on a level, a strong blow, an item.

### The level index

`0x8018fad9` holds the level number directly, which retires the terrain
heuristic. It was found without breakpoints, by intersecting two sources:
snapshots gave 32 727 bytes that read 0 across every level-0 dump and 4 on the
level-4 dump, and the disassembly showed that only **28** of those are
addressed by any instruction at all. The survivors cluster in a small state
block, `0x8018fad8..0x8018fae9`, written by the level-setup code around
`0x800179xx`; live it reads `04 04 04 0d 0f`, with a second copy at
`0x8018fae4`. Confirmed against two levels so far, so the trailing `0d 0f`
fields are still unread.

The live map takes the level from this byte alone (since 2026-11-09; it
used to report the terrain match beside it). A later crossing re-confirmed
it: the byte went 0 to 4 exactly when the player walked from level 0 to
level 4.

### Current level versus pending level

Tracing the writes to that block gives the transition mechanism:

| Address | Role |
| --- | --- |
| `0x8018fad8`..`0x8018fadc` | **current** level state, 5 bytes |
| `0x8018fae4`..`0x8018fae8` | **pending** level state, same shape |
| `0x80018358` | commits pending into current, byte by byte, skipping any byte left at `0xff` |
| `0x80029188` | `level_enter_anew`: fills the block with `0x63` and has `object_trigger` load the block it is handed, whatever was in hand -- after a load from the pause menu and after a death ("A level entered anew") |
| `0x8005ffd0` | restores the block, and the position blocks at `0x801b25f0` / `0x801b2610`, from a saved structure — the save-load path |

So the game asks for a level by writing the pending block and letting
`0x80018358` pick it up. Writing the pending block alone does nothing — tested,
the game never picks it up, because `0x80018358` only runs inside a transition
rather than every frame.

### Crossing between levels

Three crossings under live breakpoints, and the earlier reading of this was
wrong in an instructive way.

**`0x80017c78` is not the level setter.** It had been identified as such by
inference — a boot-time hit inside it, no direct capture. Watched across a real
0 → 4 crossing it fired exactly once with *every argument zero*, and across the
4 → 0 crossing back it did not fire at all, while the level changed both times.
What it does do is take its eight arguments straight out of an object record:
the caller at `0x8004a824` sits in a loop stepping `$s2` by `0x44` and reads
`+0x32`, `+0x33`, `+0x34`, `+0x35` into `a0`–`a3` and `+0x36`, `+0x38`, `+0x39`,
`+0x3a` onto the stack. So it is driven by placed trigger objects, and `0xff` in
`a0` means "keep the current level" while `0xc8` in the fifth argument makes it
return immediately.

**What actually loads a level**, caught with a write watchpoint on the level
block rather than by guessing at routines:

```
0x8018fae4                     the pending level -- a byte
0x800187f0  lbu  $a0, (0x8018fae4)
0x800187f4  jal  0x8005f444     the loader; a0 = level, seen carrying 4
    0x8005f46c  jal 0x8005ee58  fills a pointer table on the stack
    0x8005f474  sll $s0, $s0, 2
    0x8005f47c  lw  $s0, 0x10($v0)   table[level] -> the level's descriptor
0x800189bc  sb   ...            stores the current level into 0x8018fad8
```

`0x8018fae4` was already visible as "a second copy" of the state block; it is
the *pending* half of the pair, and `0x800187f0` reading it is what settles
that. The store at `0x800189bc` is the instruction the watchpoint caught, so
the current-level block is written from there.

**A level change reads FDAT after all.** This document said for a long time
that "a level change reads no archives at all", on the strength of five
breakpoints that caught nothing. The breakpoints were on the wrong readers:
`level_load` uses `read_archive_entry` at `0x80019d48`, which was never among
them. It reads entries `3n + 0`, `3n + 1` and `3n + 2` with the archive index
4 (`0x80018448`, `0x80018598`, `0x8001849c`), all three by the block's first
byte -- the `3n + 1` read was missed here until verdite3 named it -- and the
claim is withdrawn.

Cross-level travel therefore looks like: set `0x8018fae4`, then get the loader
invoked. *Not yet attempted* — writing the pending byte alone should do nothing
until something drives the load.

Other callers of `0x80017c78`, for whenever the trigger objects are decoded:
`0x80029244`, `0x800292a8`, `0x80029360`, `0x8004a3f4`, `0x8004a424`,
`0x8004a54c`, `0x8004a858`, `0x8005c9b8`, `0x8005c9e8`, `0x8005cb80`.

### Walking from one level into the next

**The levels are pieces of one world, and the player walks from one into the
next.** No teleport: an object of opcode **0xe0** (type 280, drawn as nothing)
names a rectangle of cells -- its own cell, `+0x38` wide, `+0x39` deep -- and
its arm in `object_interpreter` (`0x8004a7f8`) asks `player_in_rect` whether
the player's cell is in it, and their y within the object's (above
y - 0xc80, not below y + 0x800). If so, `object_trigger_args` calls
`object_trigger(+0x3a..+0x3e, +0x40, +0x41, +0x42)`: a **level block** of five
bytes -- the five at `0x8018fad8`, 0xff "as it is", each a thing to load
("What the level block's five bytes load", below) -- and a
**shift in cells**. `object_trigger` starts a change only when none is under
way (`0x8018fad4`) -- or once the one under way is out of its road -- and the
block is not the one in hand: the pending block at `0x8018fae4`, the shift at `0x8018faed`, `level_load`'s state machine at 0.
When `level_load` has the new grid it calls `world_shift(+0x40 * 2048,
-(+0x42 * 128), +0x41 * 2048)` -- unless the first is 0x7f -- over the player,
the effects (`+0x18` of each slot in use whose `+8` has not both bits 0xc),
the objects, the creatures and the props, so the player walks on where the
new level has the same ground; the objects, creatures and props are the old
level's, gone two steps later, and the effects stay; the level is current some
twenty frames after the shift, or a hundred and more when its music is another.

**"Not the one in hand" is the first byte alone, when the block names it.**
`object_trigger` lays the five asked over the five in hand only for a block
whose first byte is 0xff; for one that names it, it compares that byte and
takes the other four for the ones in hand (`tools/routines.py
level_change_cases`, 420 of 420 runs of the game's own). So a crossing that
"keeps the level" with all five bytes does nothing at all on its level,
whatever its bank, music and textures say. Two more rules of the same
routine: a fifth byte of 0xc8 is no change, the music started if it is not
playing; and a change asked for while another is under way waits for it --
to its end when that one moves a byte this one leaves alone, else until the
read on its way is in -- unless it would put back a byte that one leaves.

**The shift is in the placement record.** `load_object_placement`'s arm for
class 0xe0 (`0x80045668`) reads p[+0xa], p[+8] and p[+0xc] -- which put any
other object somewhere inside its cell -- as the cell the player is to stand
in on the other side: it takes them back off the position and keeps target
minus own cell, or 0x7f when p[+0xa] is 0xff. Level 0's way into level 4 is
its slot 173, cell 46 of its southern edge (z 70 to 79), block
`[4, 4, 4, 13, 15]` and z -70: level 4's z 0..9 is level 0's 70..79. Level 4's
way back is its slot 1 at cell 52, +70; its slot 5 leads to level 12, shifted
(-36, +15). The crossings that would keep the level -- level 0's slot 120,
level 4's slots 4 and 16 -- have no shift, and are what tells the port each
level's own block.

**Checked against bp16**, which walked from level 0 into level 4 and back:
`tools/crossing.py` fires on frames 8105 and 13058, where the player steps
into the rectangles, and the log's player jumps by -70 and +70 cells nine
frames later each time -- the frames `level_load` spends on the disc -- and
the model fires nowhere else; the one other jump in the log is a new
character's start.

**The two worlds in between.** `level_load` takes a step a frame and stands
aside while a read is on its way, and `game_main`'s loop goes on round it, so for
a second or more the world is of both levels at once (a session's crossing,
`20261108-203500`, level 0 to 4, pass by pass by the game's own code gone on with
from the keyframe):

| frame | | what is there |
|---|---|---|
| 4716 | the trigger, phase 0 | every object's `+4` made `0xff`, so none acts and none is walked into; the creatures and the effects go on; the grid asked for, thirty-odd sectors |
| 4724 | phase 1, the shift | the new grid and shapes in, every cell's count of who stands there 0; the player, the effects, the objects, the creatures and the props moved; `level_hooks` the table at `0x8007e4e4`, whose seventeen entries return at once. The old level's creatures think on over the new ground, and draw `rand`; the ground is drawn by the old level's tile models, for the new one's are not in |
| 4728 | phase 2 | the new level's code in, its hooks run over the old one's tables |
| 4733 | phase 3 | the new level stands: its creatures, objects, props, its state kept, entry 5; `0x8018faeb` 1. Its tile models are asked for |
| 4745 | phases 4 and 5 | the tile models in, the textures asked for, sixteen sectors at a time; and the music turned down by 2 a frame, forty frames from 80 |
| 4784 | | the music stopped, the bank and the sequence asked for, behind everything the drawing has asked for since |
| 4835 | phase 6 | the music started, and the level in hand at last |

With the music kept the change ends at phase 4, some eighteen frames after the shift.
Until the end the block in hand is the old level's: a level walked out of again
before its music is in has `object_trigger` compare its first byte with that one's,
and what was done on it in those seconds is written nowhere.

What waits for a change is a loop of `res_upload_wait` -- the pieces that are in
sent, then two `VSync(0)` -- and `level_load`, the picture standing: the menu's
button, till a level stands (`0x8003069c`; one turn of it at the least, and the
whole of a change of the music alone); a crossing met while another is under way,
till the read on its way is in, or till that change is over when it moves a byte
the new one leaves (`object_trigger`; 44 and 179 blanks in two crossings walked
back over at once); a warp, a death and a save loaded, to its end.

Those three then read the level they bring in the same loop, whatever level it is:
`level_enter_anew` and `warp_to` ask for its first three bytes anew, the picture as
the frame before left it. A death in the sessions, 450 blanks from its last frame to the
first of the new life, seven seconds and a half:

| | blanks |
|---|---|
| the weapon's model, `new_character`'s `equip_weapon(0)` waiting for it (`read_entry_b(4, 0x62)`, 24 sectors); a save loaded has as much for its own (`save_loaded_fixup`) | 22 |
| the level's own reads, 139 sectors, `res_upload_wait` and `level_load` in turn | 118 |
| its textures, sixteen sectors every ten turns of `res_wait` | 160 |
| the black frame, and `res_wait` for what it asked for | 18 |
| `fade_frames`' thirty-three, of four blanks each | 132 |

`warp_to` has no `res_wait` before its white frame, so the textures are still coming as
that is drawn, and waits after it; the pads (opcode `0xeb`) wait before theirs too.

**In the port**: `tools/level3d.py N` writes `worldNN.tscn` for each level it
builds, beside the per-level data it always wrote; `godot/crossing.gd` runs the
arm over the object's own record, and the change goes as the game's does, a step a
frame of the same machine (`levelload.gd`), its reads the drive's time
(`disc.gd`). The old world goes on until phase 3, with the new level's grid under
it (`terrain.gd` draws those cells out of the old level's own tiles, as the game
does); there the frame is held, the new level's scene, read on other threads
meanwhile, takes the world's place, and the player carried over ends the frame in
it. Until 2026-12-30 it did so at the shift, and what the old creatures do till
then, `rand` with it, was lost. Held to the game's own pass by pass, level_load's words among
the rest: `tools/recorded.py --live` over every change of level in the sessions,
and `tools/worldframe.py --only through` on every level with a way out, there with
no disc and the change made at once. The comparison (C) follows the game into the
other level's world when it is built.

**What a change of level keeps of the player: everything but the place.** Of
the 114 routines `object_trigger` and `level_load` reach, the only stores
into the player's block (`0x801b24e0..0x801b2680`) the walk resolves are
`world_shift`'s three to `player_pos` and `level_load`'s to `spawn_anywhere`;
the one other address built into the block, `0x801b25dc` (sub_80015240's,
the sound's volume), is only read (`tools/crossing.py player_check`). The
timers -- the bonuses at `0x801b256a`, `256e` and `bonus_skills_timer`, the
refusal's `256c`, `2576` -- the curse, the dark and the light, the poison,
the cast pending, the swing, the combination, the meters and the walk all go
on as they were. The port carried only the pack, the figures, HP and MP, the
meters, the poison and the floor until this was read; `player.gd`'s
`carry_over` takes every one of the block's fields it keeps now (`CARRIED`;
the self-test, each of them and the place) -- until 2026-12-26 not the clock
(`0x801b2580`) the poison and the MP go by, nor the view's angles as last
drawn and the surfaces last stood on.

**And of the rest.** The creatures' table is built over what the last level
left: `actor_table_build` writes a slot's record, its kind and its home, and
its step (`+0x66`), its aim (`+0x64`), its clock and the rest of what its arms
go by stay the last level's creature's of that slot until an arm sets them --
level 12's creature 0 begins opcode 0x15 with the step level 5's had. The
objects' records are shifted with the player before the loader, so an empty
slot keeps the place of what lay there. The loader leaves every arm's state 0
to the first frame. All of it is held to the game's own `level_load`, run whole
between two levels: `tools/worldframe.py --only through`.

**A level changed inside a frame.** A crossing only asks; `warp_to`, a pad's arm
and `level_enter_anew` load the level there and then and return into the
routine that called them, so the frame they were called in ends on the level
they led to: a pad's walk goes on from its next slot over the new level's
records, a thing's use and a death through the rest of `player_controller`,
and after it the new creatures (`spawn_anywhere` 1, every one looked at), the
effects, the level's own code. The load leaves every cell's count 0, and what
is laid on it after is the routines' own: `place_player_on_terrain` lays the
player's mark, `player_controller` takes one off as it begins and lays one as
it ends. So after a pad the player has no mark where they landed, and after a
death or a save loaded two, for as long as the level is in hand. The port ends
the frame there too (`player.gd resume`), and has the same marks:
`tools/worldframe.py --only away`.

### What the level block's five bytes load

`object_trigger` writes the five into the pending block (`0x8018fae4..e8`) as
they come, `0xff` and all, and `level_load` (`0x80018358`) loads one thing for
each that is not `0xff` and then commits each into the current block
(`0x8018fad8..dc`) the same way (`0x800189ac` on). Read off the code on
2026-11-04, when the two 2026 ports' readings were laid over it:

| Byte | Pending | What it loads | Where |
| --- | --- | --- | --- |
| 0 | `pending_level` | `FDAT.T` entries 3n, 3n + 1 and 3n + 2 -- the grid, the entities and placement, the level's code -- then `apply_level_state(n)`; kept as `current_level_block` | `0x80018448`, `0x80018598`, `0x8001849c`, `0x800187f4` |
| 1 | `0x8018fae5` | `RTMD.T` entry n, the cells' models, into `tile_models` (`read_archive_entry(5, n, ..)`); kept as `current_level`, which is why this byte read as "the level" | `0x800185f4` |
| 2 | `0x8018fae6` | `RTIM.T` entry n, the level's textures (`vram_stream(3, n)`) | `0x8001894c` |
| 3 | `0x8018fae7` | the sound bank, `VAB.T` pair n + 1 -- entries 2n + 2 and 2n + 3, the header and its samples -- into slot 1 (`vab_load(2, n + 1, 1)`) | `0x80018b78` |
| 4 | `0x8018fae8` | the music, `VAB.T` entry `0x222` + n % 100 (`read_archive_entry(2, ..)`), started (`sub_80015240`) when n is under 100 | `0x80018be0`, `0x80018c20` |

The game's crossings carry 33 distinct blocks (`tools/crossing.py`), and those
that name a level give the first three bytes one n -- level 4's `[4, 4, 4,
13, 15]`. Two change the textures alone: level 12's slots 143 and 144, at cells (47, 30..32) and (53,
30..32): `(ff, ff, 40, ff, ff)` and `(ff, ff, 41, ff, ff)`, the textures
alone changed, to `RTIM.T` 40 or 41, and the level, its objects and its
creatures left as they are. (Level 13's slots 103 and 104 and level 17's 6 and 7
name the bank and the music alone.) Each of the two loads one CLUT (row 486, 0x7980)
and one 128 by 128 block of page 6 (VRAM (384, 128)) -- 40 a wall of stone
blocks, 41 a mossy rock -- and `RTIM.T` 12 loads neither, though level 12's
terrain draws much of itself from them (two materials, 63 000 vertices, and
a dozen doors). So until the player steps on one of the two columns the
level shows what the level before left there, and that is by design: level
4's VRAM holds exactly `RTIM.T` 40's pixels at both places and level 5's
41's, the two levels that cross into 12. What VRAM holds is the pair (the
level the player came from, the set loaded since): `RTIM.T`[e] over `RTIM.T`
12 over that level's VRAM (`tools/level3d.py retextures`, `retex12.json`).

Level 12 is not alone. Over the texels each level's faces sample (their
UVs, `level3d.py sampled`), four levels draw from VRAM their own `RTIM.T`
leaves alone, and each takes what its neighbour left: level 4 (from 0 and
from 12, whose VRAM holds different colours under CLUT 0x7840; CLUT 0x7880
the same from both), 11 (CLUT 0x7800, from 10), 12, and 26 (CLUT 0x7900,
page 6, from 5); CLUT 0x794d on page 0x0f, which level 26 alone writes over,
shows on 4, 9, 11 and 12 after it. Level 4's CLUT 0x7800 is what no level
loads: the title does. OPEN.EXE sends OP.D's five TIMs -- pictures at
(640, 0), (640, 256), (640, 384), (896, 0) and (960, 0), CLUTs at rows 480,
481, 482, 500 and, at x 960, 200 -- and its last fade leaves x 320 to 639 of
the 640 by 480 it draws in black with STP, `0x8000`; GAME.EXE clears nothing.
So a level loaded from the title stands over that (`tools/rtim.py booted`),
and over 0 where nothing ever wrote: on level 0's snapshots 684 256 of 685 728
halfwords only the title wrote are as it left them, the rest 92 texels of its
picture a snapshot. An object's page of level 9 (CLUT 0x7d06) is one of
the places nothing loads, and is drawn empty. The way from any other level
has its own set too: Ichrius' key goes to levels 4, 9 and 11 from
everywhere, and a save made on 12 can be loaded from any. A level that writes
nothing of a texture leaves what the one before it did -- 13, 19, 20, 25 and 27
nothing of 12's stone -- so the set is asked, texture by texture, of the
levels gone through, the last first, and of the title at the end (`crossing.gd
came_through`, `texture_set`). kf3-enhanced reads bytes 3 and 4 the same
(`world.md`); its "map, placement and code" for bytes 0..2 holds for byte 0
alone.

**Withdrawn, 2026-11-08:** byte 3 was "`VAB.T` entry n + 1". `vab_load`
reads the entry `k << 1` for its `k` (`0x80015ee8`), so n + 1 is a pair of
entries, 2n + 2 and 2n + 3 ("The sounds", below); read as an entry, n + 1
would name a bank's samples for every even n.

**In the port** (`godot/crossing.gd`) byte 1 is the level and a change of
byte 0 or 1 loads that level's world; on levels 4, 11, 12 and 26 the
materials draw with the set the levels gone through name (`crossing.gd came_through`,
`vram_set`, `scroll.gd retexture`), held headless entering each from each
neighbour and from the title, and on 12 over slots 144, 143 and 0 in turn. The other 31 blocks come out the
same (`object_trigger` never asks for slot 0's block on level 12: withdrawn
below). Level 12's two keep the world as it stands, as the game does, and
record the block; the textures are swapped (`scroll.gd retexture`), and
bytes 3 and 4 are `audio.gd level_bank`'s. Until 2026-12-24 they loaded
level 12 again. Since 2026-12-25 the two routines are the port's whole
(`godot/levelload.gd`, `object_trigger` 420 of 420 calls, `level_load` 140
of 140 whole changes): the machine says what to load, in order, and
`crossing.gd` and `audio.gd` do it.

**Been on a level, 2026-12-25.** Every change `object_trigger` begins sets
story flag `0x86 + n` for its level block's first byte (`0x80017f20`), and
raises flag 0 to it. That is the writer of the six flags the conversations
read and nothing was known to write (135, 137, 140, 143, 144, 147: levels 1,
3, 6, 9, 10 and 13), so what those people say changes once the player has
been there -- and level 0 counts only from the first way back to it, since a
new game goes in by `enter_current_level`, which sets none. The snapshots
hold it: none of the 19 on level 0 before a crossing has one, the 3 on level
4 have flag 0x8a and flag 0 at 4.

**Withdrawn, 2026-12-25:** that level 12's slots 0 and 3, `(12, 12, 12, 4,
6)`, bring its own textures back after 143 or 144, and level 13's slot 0,
`(13, 13, 13, 1, 1)`, its music after slot 103's `(ff, ff, ff, 1, 20)`. Their
first byte is the level in hand, so `object_trigger` returns: the textures
stay until the other column is crossed or the level is left, and the music
20 until slot 104 asks for 1. The port and `tools/crossing.py target` had
compared all five.

### The sounds: `VAB.T`'s banks and sequences

`VAB.T` is 594 entries, 349 of them empty: **111 sound banks, each a pair** --
libsnd's header, `pBAV`, at the even entry `2k` and its samples at `2k + 1` --
and **23 sequences**, `pQES`, at 546..568. The pairing is the code's.
`vab_load(archive, k, slot)` (`0x80015ce0`) hands the archive reader the entry
`k << 1` (`0x80015ee8`); its callback (`vab_load_step`, `0x80015908`, which
nothing calls or stores as a word: found by hand, and walked since it was
named) opens what arrives as a header at the slot's SPU address
(`vab_open_head`, `0x80068f7c`, libsnd's SsVabOpenHeadSticky) and sends the
samples after it 0xa000 bytes at a time (`vab_send_part`, `0x80067500`,
SsVabTransBodyPartly). And the disc agrees: every header's size field is its own
length plus exactly the next entry's samples, **111 of 111** (`tools/vab.py
--check`).

A bank is libsnd's VAB: a 32-byte head (version 6 in 72 banks, 7 in 39), 128
programs of 16 bytes by number, 16 tones of 32 bytes for each program in use
-- in order, and the ones in use need not be the first: eleven of the level
banks skip some -- and 256 halfwords, each sample's size over 8, the first 0;
each entry padded to 2048 bytes. **111 of 111** banks count their programs in
use and their tones as their heads say, and **445 of 445** tones name their
own program, a sample the bank has and a note range low to high.

The 433 samples are the SPU's ADPCM, 16-byte blocks from a silent first, a
shift and a filter (0..4) and a flag byte -- 1 the end, 2 repeat, 4 the loop's
start -- and 28 four-bit samples: **433 of 433** whole, no block
with a filter past 4 or a shift past 12, every one with an end (five with one
before their last two blocks, the voice stopping there). 381 loop. Decoded by
the SPU's five filters, 0.001% of the 8.17 million samples touch the rails;
with the second coefficient's sign turned, 68.7%; and **by ear**, on
2026-11-08, a player who knows the game heard them clean and as its own. A
sequence is libsnd's SEQ:
version 1, 480 ticks a quarter in all 23, tempos from 50 to 146 a minute, MIDI
events with running status to `ff 2f 00`, **23 of 23** walked to it. The
archive's checksum (`tools/tsum.py`) is on every header and every sequence,
134 of 134, and on none of the 111 sample entries, which go to the SPU in
pieces and are never summed.

What loads which, off the code:

| Who | What | Slot, SPU address |
| --- | --- | --- |
| `init_level_state`, at boot (`0x800177a4`) | pair 0: one program, 16 tones | 0, `0x1000` |
| `level_load`, the level block's byte 3 = n (`0x80018b78`) | pair n + 1 | 1, `0x19800` |
| `equip_weapon` (`0x8002bf44`) | pair t + `0x2f`, t the `+0` of row b + `0x60` of `0x801b0fec` (10 bytes a row), b the weapon's sound byte from the table at `0x80011760` | 2, `0x41800` |
| `set_spell_a`, `set_spell_b` (`0x8002ba20`, `0x8002bb38`) | pair t + `0x5e`, t the `+0` of row spell + `0x90` | t: from 3 to `0x32` at `0x44800` or `0x47800`, by `0x801b09fc` |
| `render_walk`, the creatures it draws (`sound_banks_keep`, `0x800408d0`) | pair `0x91` + i for each kind's `+7` and `+8` = i | `0x33` + i, in one of four chunks from `0x52000` by `0x9c00` |
| `render_walk`, the level models it draws (the same, `(2, 0xf1, 0x93, 0x20)`) | pair `0xf1` + i | `0x93` + i, in one of two chunks from `0x4a800` by `0x3c00` |
| `level_load`, the block's byte 4 = n (`0x80018be0`) | entry `0x222` + n % 100, a sequence, read whole and started while n is under 100 | -- |

The 33 level blocks the crossings carry (`tools/crossing.py`) ask for 15
banks, pairs 1 to 18 -- the 18 big banks at entries 2..37 -- and 19
sequences, and every one is on the disc. The weapons' sound bytes
(`0x80011760`, one a weapon) are 0..7 or `0xff`: ten weapons have one, the two
bows sharing 0 and the two moonlight swords 6. In `a1` the rows `0x60..0x67`
at `0x801b0fec` give them t = 2..9 -- pairs 49..56, entries 98..113, one
sample each -- and the rows of spells 0..10 t = 3..13, pairs 97..107, entries
194..215. The port loads the banks as the game does (`godot/audio.gd`). The
sequences it has as the disc does (`tools/vab.py --godot`, `sound/seqNN.seq`
for byte 4 = NN) and reads (`godot/music.gd`, 23 of 23 walked as
`tools/vab.py` walks them -- 660 notes in sequence 0, every note ended by a
note-on of velocity 0); it does not play them yet: that is libsnd's
sequence arms, `snd_tick`'s from `0x80072b44`.

**Opening one.** `sub_80015240` opens the music with `SsSeqOpen`
(`0x8006f488`) -- the lowest number clear in the open mask at `0x801b5694`,
set, -1 and "Can't Open Sequence data any more" when it is full -- and
`_SsInitSoundSeq` (`0x8006f14c`) sets its record, 0xac bytes at the word
`0x801e6cf8` + 4 * the number (two numbers, `0x800c8768` and `0x800c8814`,
the game's `SsSetTableSize`): the vab id (+0x4c), each channel c's program
c (+0x2c + c), pan 0x40 (+0x17 + c) and volume 0x7f (the half at +0x4e +
2c); "pQES" and version 1 or -1; the ticks a quarter (+0x4a), the tempo as
beats a minute rounded (+0x84, +0x8c), the first delta time
(`_SsReadDeltaValue`, `0x800711a0`: ten times the variable-length number,
added to +0x80 too; +0x7c, +0x88), the track's start (+8, +0xc), and at
the tick rate T (`0x801c12cc`, 60) for R ticks a quarter at B a minute:
calls a tick T * 600 / (R * B) in +0x6e and +0x70 when R * B * 10 is under
T * 60, else +0x6e -1 and ticks a call (R * B * 10) / (T * 60), rounded, in
+0x70. `tools/libsnd.py seq_open` holds the library's own to it, 840 of 840
runs over every snapshot, both records byte for byte; `godot/libsnd.gd
seq_open` is the same (the self-test, `seqopen:`).

**Playing one.** `SsSeqPlay` (`0x80071a7c` -> `SsSepPlay`, `0x8007197c`)
clears +0x90's 0x200 and 4, sets the loops (+0x46, 0 for ever: the game's)
and for mode 1 the playing bit 1, +0x48 0, +0x2b 1 and the sequence's
volume to the voice manager (`0x8006d2bc`); mode 0 sets bit 2. Every
vertical blank `snd_tick` calls, for each sub-sequence playing,
`_SsSndPlay` (`0x8006f54c`): while what is left of the delta (+0x88) is more
than the ticks a call (+0x70) it takes them off (+0x6e -1, the game's at 60
a second) or counts calls; else it reads events (`_SsGetSeqData`,
`0x8006f65c`) until a call's worth is spent. A status byte sets the channel
(+0x12) and the kind (+0x11); a data byte goes on in the kind before. A note
(`0x8006f8f4`) reads the next delta first, then -- the channel not muted
(+0xaa), the left volume (+0x74) not 0 -- keys on through the voice manager
(`0x8006cad4`: vab id, the channel's program, note, velocity, the channel's
pan) and keeps the velocity (+0xa8), or for a velocity of 0 keys off
(`0x8006d034`). A program (`0x8006f9d8`) sets the channel's. A controller
(`0x8006fa50`, through a table at `0x80013cc8`): 0 the vab id, 7 the
channel's volume, 10 its pan, each through the voice manager first
(`0x8006d770`); the disc's sequences use 7 and 10 alone, and no pitch bend.
`ff 2f` (`0x80070e38`): once more round (+0x48), and with loops 0 back to
the track's start at once, the sums 0; loops done, the sequence stopped
(+0x90 4 and 0x200), its voices off (`0x8006d554`). `ff 51`, which no
sequence on the disc has: the tempo, not rounded. `tools/libsnd.py
play_check` plays the 23, and two of its own with tempo events and with
loops 2 and a pause, each past its end and round again: 25 of 25 against
the library's own, 105 031 ticks, the record byte for byte after every tick
and 38 984 calls to the voice manager in order. `godot/libsnd.gd snd_play`
and its arms are the same (the self-test, `seqplay:`).

**A sequence's notes on the voices.** `_SsVmKeyOn` (`0x8006cad4`) is
SsUtKeyOn's sibling: the bank and program (`vab_select`), the call's record
-- the mark (the number, the sub-sequence << 8, where SsUtKeyOn puts 0x21),
the note, the volume (velocity times the channel's volume, +0x4e of the
sequence's record, over 127), the pan, the program's volume, pan and tones;
-1 for a program index past the header's count (+0x12) -- and then every
tone of the program whose note range (+6 to +7) holds the note
(`0x8006a628`: several make a layered note) gets a voice from the same
voice manager: its entry, the velocity at +8 (any mark but 0x21) and the
pan at +0xa, its set-up, the pitch (`0x8006afec`: the note + 0x3c - the
tone's centre, the shift / 8 the column of the same table, no fine tune)
and the volumes -- `0x8006a060`, which for a mark other than 0x21 takes the
sequence's two volumes (+0x74, +0x76) as well. A velocity of 0, and
`_SsVmKeyOff` (`0x8006d034`), let go every voice whose note, program, mark
and vab are these (`0x8006a54c`: the voice off, into the key-off masks and
out of the key-on ones). `tools/libsnd.py vm_check`: 1260 of 1260 runs of
the library's own over every snapshot, the voices at random, byte for byte
-- 91 layered notes and 129 with no voice free among them; no bank on the
disc has a noise sample. `godot/libsnd.gd vm_key_on`, `vm_key_off` are the
same (the self-test, `libsnd:`).

The rest of the voice manager the arms call: a sequence's voices off
(`0x8006d554`: every voice of its mark let go), its volume (`0x8006d2bc`:
+0x74 and +0x76 held to 0x7f, and with mode 1 129 times the volumes as
given into its voices' registers -- SsSepPlay asks mode 0), and a channel's
volume or pan, controllers 7 and 10 (`0x8006d770`): over every voice of the
mark, program and vab, the velocity times the new volume over 127 through
the bank's, the program's and the tone's volumes and the sequence's two,
then the tone's pan, the program's and the channel's. It has three quirks,
kept: a channel's volume of 0 that is not the new one becomes 1; the
program's volume and the tone's row are read by the program's number,
where the program's pan is read by the voice's program index (+0x10); and
the tone's pan by the voice's tone index (+0x14) alone -- the row of
program 0. `tools/libsnd.py vm2_check`: 1260 of 1260 runs of the library's
own over every snapshot, both records byte for byte (433 changes reaching
voices, 94 of the first quirk); `godot/libsnd.gd` the same (`libsnd:`).

All of it together: `play_check` plays the 25 with the voice manager its
own, each with the music's bank (the vab id at `0x801b0a38`) of a snapshot
-- level 4's for sequence 15, its music, level 0's for the rest -- and after
every tick the record, the voices, the registers, the masks and the call's
record are the library's own byte for byte, every write to the chip in
order: 25 of 25, 105 031 ticks, voices keyed on 17 125 of them in all 25.
`godot/libsnd.gd`'s `tick` runs every sequence playing (+0x90 bit 1) after
the voices, and SsSepStop and the flags 0 for one stopped (bit 4), as
`snd_tick` does; its pause and fade arms (2, 8, 0x10 to 0x80) the game's
music does not ask, and are not in. SsSeqStop (`0x80071f9c` -> SsSepStop,
`0x80071e2c`: the flags, the voices off, the record back at its start),
SsSeqClose (`0x80072ce8` -> `0x80072b70`: the voices at volume 0 and off,
the open bit out, the record cleared) and SsSeqSetVol (`0x800677e8` ->
`0x800677a4`) with them: `tools/libsnd.py tick_seq_check` runs the
library's whole tick every tick against the model as the 23 play, with a
volume, a stop and a close among the ticks -- 23 of 23, 18 676 ticks, the
library's state, both records and the open mask byte for byte, every write
to the chip -- and the self-test holds `libsnd.gd` to it (`seqtick:`).

**In the port, the music plays.** `level_load`, after the textures, takes
bytes 3 and 4 together: both 0xff, nothing; else its state 5 -- the
music's buffer no longer good (`0x801b0a0c` 0), the music playing faded out
2 a frame of the game's from the music byte (`0x8018faf0`, SsSeqSetVol at
it; from the default 0x50, 40 frames, some 2.7 seconds), stopped and closed
at 0, then the bank (byte 3 + 1 into slot 1) and the music (byte 4: entry
0x222 + n % 100 read, and under 100 started by `sub_80015240`). So a new
bank with byte 4 0xff leaves the music stopped. `godot/audio.gd
level_bank`, `_fade_step`, `_after_fade`, `_music_read`, `music_start`
(`sub_80015240`: the music byte `KFGame.sound[1]`, slot 1's bank,
SsSeqOpen, SsSeqSetVol, SsSeqPlay for ever) and `music_stop`
(`sub_800152f8`) are these; `crossing.gd` hands the block as the crossing
asked it, its 0xff kept. The game's world is the old level's while it
fades and reads; the port's is the new one's already. The PAUSE screen and
the menus that call `pause_music` pause the sequence as they come up and
play it on as they go: `cue_sound` (`0x8007311c`, SsSeqPause -> SsSepPause,
`0x8007304c`: the two volumes kept at +0x78/+0x7a through `0x8006d43c`,
+0x90's 1 and 8 off and 2 on, and on the next tick `0x80072228` lets the
voices go) and `sub_80067acc` (SsSeqReplay -> SsSepReplay, `0x80067a28`:
unless +0x90 has 0x204 or 0x100, 2 off and 8 and 1 on -- the sequence goes
on from where it stood, `0x800727a0` setting +0x2b on the next tick);
`tick_seq_check` runs a pause and a replay in each of the 23 (23 of 23),
and `menu.gd` carries them out. And as a menu goes, `sub_80027310` --
which every menu ends with, the pause menu with 1 for its answers -3 and
-2 -- stops the music for 1 (`sub_800152f8`), and else holds the music byte
against the one kept as the menu came up (gp+0x170): turned on in the
menu, it starts (`sub_80015240`); turned off, it stops (`menu.gd
_music_back`). All eight that call it called `sub_80027198` as they came up --
the save's, the shops', the sage's, the inn's and the smith's as the pause
menu's -- so none of them starts what is playing. The levels' code turns it down too -- the finale's
(`level_overlay_tick`), 2 a vertical blank from the music byte, then on the
short ending stopped and closed -- and `KFAudio.run` carries those calls
out, each on its blank. QUIT GAME's wait turns it down a step each time
round (`0x8001e68c`, SsSeqSetVol on 0x801b0a08, from the music byte to 0),
and every way out of game_main ends the sound (`sub_80015064` ->
`sub_80015354`): the music, if it plays, to 0, stopped and closed; every
slot's bank closed and put at -1; libsnd's tick off (SsEnd, `0x80072a94`).
The voices still sounding go on until the next executable's SsInit --
OPEN.EXE's `init_sound`, END.EXE's `sub_80011c24` (whose body is
GAME.EXE's `0x80067894`) -- silences the chip; and a game's start brings it
all up again (`sub_8001509c`). In the port since 2026-12-24: `menu.gd`
`_heard` acts the wait's steps, `KFGame.shutdown` and `KFAudio.sound_end`
the exits, `KFAudio.chip_reset` the next executable's SsInit, and
`KFAudio.sound_init` the start. The chip's main volume (SsSetMVol) since 2026-12-25.

**The creatures' banks come and go with the view.** `render_walk` marks,
for every creature it draws ("What render_walk asks of it", above), its
kind's two sound bytes `+7` and `+8` (`0xff` none: every kind on the disc has
one bank or none, and one, level 25's kind 0, two -- 51 and 52) in 0x60 bytes of the
scratchpad at `0x1f800270`, and after the creature loop hands them to
**`sound_banks_keep`** (`0x800408d0`), which for each slot `0x33 + i` reads
`sound_banks[slot]` (`0x801b0a2c` + 8 slot: +0 the chunk the bank is in, +4
its vab id) and the chunk's +4:

```
marked, no chunk              vab_load(2, 0x91 + i, slot)
marked, the chunk's +4 2      1: wanted again
not marked, +4 1              2: let go -- the chunk may be taken
```

The chunks are the table at **`0x801b248c`**, 8 bytes each (+0 the buffer
the bank is read into, +4 0 free, 1 wanted, 2 let go, 3 on its way): 0 and 1
the spells' regions, 2 to 5 the creatures', 6 and 7 the level models', 8, 9
and 10 slots 2, 1 and 0. `vab_load`'s arm for a slot from `0x33`
(`0x80015e18`) asks **`sound_pool_take`** (`0x80015b9c`, `(0x33, 0x60, 2,
4)` or `(0x93, 0x20, 6, 2)`) for a chunk: the pool's first free one, else its
first let go -- the slot of the pool's that holds it closed (`0x80072808`)
and emptied, +4 -1 and +0 0, unless its vab id is -1 already -- else none,
and nothing is read: four creature banks in view at once are all there can
be. A chunk taken is the chip from `0x52000 + 0x9c00 k` (`0x4a800 + 0x3c00
k`), k its place in the pool; the slot's vab id 0xfe and +0 the chunk, the
chunk's +4 3; the one request (`[0x801c1724]`) waited for -- **`request_wait`**
(`0x80019b1c`, which loops on `res_upload_wait` while the request's +0 is
set; it was named `file_checksum`, whose sum is the routine after it,
`0x80019b68`) -- and filled, and the archive read queued (`0x80019df0`, entry
`pair << 1` into the chunk's buffer, `vab_load_step` to follow).
`res_upload_spu` makes the chunk's +4 1 as it sends the last piece.

**Checked** (`tools/banks.py --check`): the game's own `sound_banks_keep`
run by `tools/mipsrun.py` over every snapshot, the marks and the slots' and
chunks' states at random -- a slot pointing at another pool's chunk among
them -- the wait and the read stood in for: 1260 of 1260 runs, the closes and reads asked
in order and all of RAM but the stack.

**A bank on its way.** The requests are a ring of 0x18 records of 0x2c
bytes at `0x801c1304` -- `0x801c1724` the next to fill, `res_request`
(`0x801c1728`) the one under way: +0 the type, +1 0 while the drive seeks and
1 while it reads, +0x14 the place, +0x1c the buffer, +0x20 the sectors, +0x24
the callback. Two events of the drive's (`timers_init`) move it: "complete"
(`0x800196e8`), which after a seek starts the read, at the double speed --
150 sectors a second -- and after the read calls the callback, and for a plain
request (type 0x10) puts the ring on (`0x8001967c`); and "data ready"
(`0x80019848`) for type 0x20, a sector at a time. A bank's request, type 0x30,
goes through three states of its +0x10:

```
0  the header is in: the slot's old bank closed (unless its id is -1 or
   0xfe), the new one opened at the slot's address under libsnd's first free
   id -- none: the request over, the chunk 3 for good -- and the samples'
   first 0x14 sectors asked, into fdat_load_buffer; 1
1  a piece is in: 2
2  the frame's res_upload_spu sends 0xa000 bytes of it, or what is left:
   more to come, the next 0x14 sectors asked, 1; the last, the request over
   and the chunk's +4 1
```

libsnd's own byte for each id (`0x801b56bc`) is 2 from the header to the last
piece, and SsUtKeyOn plays no bank but one at 1: a creature first seen is
silent for as long as its bank is on its way -- 2 sectors of header and 5 to
20 of samples, a tenth of a second and more with the seeks -- and slot 1's or
2's old bank sounds until the new header is in, so a weapon just taken in hand
is silent for a moment.

**In the port**: `audio.gd keep_banks`, `pool_take`, `vab_load`, `_vab_step`
and `vab_upload` over `disc.gd` (`KFDisc`), the ring read in the drive's own
time, below; `actors.gd` hands the marks of the creatures it shows every frame, and
`walk.gd` the level models'. Held to the game's own (`tools/banks.py
load_runs`, 160 of 160 loads into every kind of slot, its queue its own and
the drive, the chip and the freeing stood in for): the slots, the chunks and
the sixteen ids after the asking, every read and every frame, with what each
reads and sends. The sequence a level's music is comes through the same ring.

**The drive's time.** No code of the game's says how long a read takes; it goes
on without it. What the recorded sessions have is the drive of the emulator they
were made in, and its rule (PCSX-Redux a415a98e, `src/core/cdrom.cc`; a lead, held
to the recordings below) is not the 16.5 blanks a request that this file and the
port had until 2026-12-28:

```
a command                               answered after 0x800 cycles
SeekL, further than 16 sectors          4/75 s, 3.2 vertical blanks
SeekL, nearer                           at once
the first sector after CdRead           1/75 s, 0.8
the second                              15/75 s after it, 12
each after that                         1/150 s, 0.4
```

So a read of one sector is over in a blank and one of two takes thirteen: level
4's thirteen models of a sector each, one after another on the disc, are all in
after four frames. A plain read (type `0x10`) has its checksum taken as its last
sector is in, before its callback and the next request (`file_checksum`,
`0x80019b68`, five instructions a word): nine thousandths of a blank a sector, a
tenth of one for those thirteen; the pieces of a bank and of a level's textures
have none. And a bank's piece of 0x14 sectors takes 20 blanks and a
fiftieth, by which it misses the fifth frame's `res_upload_spu`: six frames a piece, or
five where that fiftieth of a blank went the other way. The figure of 16.5 had
been fitted to the frames a thing taken waits for its model, a far read of a
handful of sectors, and is right for those.

Held to the recordings (`tools/recorded.py --game`), over seventeen changes of
level in them: the game's own code, gone on with from the keyframe before, shifts
the player in the very frame the recording does in all but the one it had left the
recording before, and has the new level current within a frame of it in fourteen,
out of 17 to 136; and eight times 97 to 101 of the 101 frames after are the
recording's to the last bit. With the old figure the same changes ended up to
seventy frames late.

**In the port**: `disc.gd`, where each request has its place on the disc
(`tools/models.py sizes`: every archive's entries, the nine lying one after
another), and the frame's look at what has come in is where `game_main` has it, after
`light_table_step` (`player.gd _tick`).

### The sounds of a place: the class-`0x1f` zones

An object of class `0x1f` is no model: `render_walk`'s object loop
(`0x800410a8`) asks `player_in_rect` of its cell and `+0x38` by `+0x39`
cells, and while the player is in it

```
the bank        the slot of sound record 0x1f0 + +0x3a, if 0x93..0xb2,
                marked for sound_banks_keep(2, 0xf1, 0x93, 0x20) after the
                object loop -- the level models' pool, chunks 6 and 7
the clock       +0x40 against vblank_count as render_walk read it: not yet
                come, nothing more; come, +0x40 = vblank + 6 * +0x3e, and
the loudness    d, the lesser of the player's distances in from the
                rectangle's sides along x and along z (its centre the corner
                plus +0x38 << 10, +0x39 << 10); within +0x3c << 11 of a
                side +0x3b * d / (+0x3c << 11) -- nothing for a +0x3c of 0 --
                else +0x3b; less +0x3b * |the player's y - +0x18| >> 13 for
                +0x3d bit 0; sound_play_2d(0x1f0 + +0x3a, it) from 0x14 up
```

and while the player is outside, `+0x40 = vblank + 6 * +0x3e`: a zone sounds
the moment it is entered and then every `+0x3e` tenths of a second, the
louder the further in. Sixteen levels have them -- 0 to 17 but 12 and 15,
one to thirteen each -- with sounds 0x1f0 to 0x1f5, whose banks are in
slots 0x93, 0x94, 0x96, 0x97 and 0x98 (pairs 241, 242, 244, 245, 246): the
water and the wind of a place. The marks for the same pool come from the
objects drawn too, by their type's `+2` (7, 8 or 9 on 113 types; `0xff` the
rest).

**Checked** (`tools/ambient.py --check`): the game's own stretch run by
`tools/mipsrun.py` over every level's own zones as `load_object_placement`
leaves them -- 61 -- the player in and about each, the clock at random:
**1464 of 1464** runs, the mark, the sound asked with its loudness, the clock and all
of RAM but the stack; a model that keeps the clock while outside fails 60 of
122, one that plays at full loudness 16 of 122. **In the port**
(`godot/ambient.gd`, the scene's `Ambient`): every zone in slot order, read
off the object table and its clock put back there, at
the game's 15 frames, the sound through `sound_play_2d`, then
`keep_banks(marks, 0xf1, 0x93, 0x20)`; `audio.gd` counts the blanks. The
self-test holds `zone` to the model, 300 of 300. `walk.gd` runs the zones
with the objects' loop and keeps the banks both mark.

### The sounds played: `sound_play` and its callers

Every sound the game makes goes through **`sound_play(sound, left, right,
note)`** (`0x80015790`), and every one of its callers is a few instructions
over it; what it hands libsnd's `SsUtKeyOn` (`0x8006dce8`) is the whole of the
game's part.

**The records.** `init_level_state` copies FDAT entry 97's eighth
length-prefixed block -- after the scenes' table, before `seq_index` -- to
`sound_records` (`0x801b0fec`): **528 records of five halfwords**, the bank's
slot (-1: no sound), the program, the tone, the note and 0. 21 of 21
snapshots hold the disc's 5280 bytes. A sound is its index: 0..0x5f and the
rest of the low ones are slot 0's (the system bank, pair 0; program 0, tone
by sound), 0x60..0x67 the weapons' (+0 is the pair `equip_weapon` loads, less
0x2f), 0x90..0x9a the spells', and 0xf0 up the creatures' and the level
models', four or five tones to a slot.

**The banks** (`sound_banks`, `0x801b0a2c`): eight bytes a slot, `+0` the SPU
region's record and `+4` the vab id libsnd gave the bank, -1 for none and
0xfe while it loads. Slot 0 is pair 0, 1 the level's (its block's byte 3 +
1), 2 the weapon's, and from 3 up **pair = slot + 0x5e**: the spells'
(`set_spell_a`, `set_spell_b`), the creatures' at 0x33..0x92 and the level
models' at 0x93..0xb2, which `render_walk` asks for through `sub_800408d0` as
they come into view.

`equip_weapon` loads slot 2 at every equip (`0x8002bf00`): the weapon's
byte off the table at `0x80011760` (32 of them, ten not 0xff), pair
`sound_records[0x60 + byte].slot + 0x2f`. `set_spell_a` and `set_spell_b`
(`0x8002b928`, `0x8002ba38`) set `0x801b09fc` to 0 or 1, take the spell's
byte (`spell_table +2`, ten spells have one), the slot of record `0x90 +
byte`, and unless that slot holds a bank already -- in either region -- load
pair slot + 0x5e into it at SPU `0x44800` (A) or `0x47800` (B), `vab_load`
first closing the slot the region held (`0x80015d40`). So a spell set in B
whose bank A already holds plays from A, until A's next spell takes the
region. `save_loaded_fixup` calls all three after a load.

**`save_loaded_fixup` (`0x80028f90`) whole** (`tools/against.py`, 420 of 420
runs over every snapshot): `equip_armour(0xff, 0xff)`, `equip_weapon` on the
weapon in hand, `set_spell_a` and `set_spell_b` on the two in hand (the
button's thing `0x801b25ad` cleared when B has a spell), `sub_80028e9c`'s
clearing, the three bonus timers' effects spawned at the player's place --
`effect_spawn(0xa, 0x40, 0x1a, ...)` twice for `0x801b256a` with the second
stack word 0 and 1, `0x1b` once for `0x801b256c`, `0x1c` twice for
`0x801b256e` the same way -- `player_recalc_stats` and
`apply_control_scheme` from the two scheme bytes. In the port
`player.gd save_loaded_fixup` does the same; `take_save` fills the restored
fields (the weapon into `weapon_id`, the panel's scheme into `KFPad`) and
calls it. Its spawns are `godot/effects.gd`'s, and the control scheme is
held to the game's own twelve binding slots and the menus' four words.

```
sound_play(sound, left, right, note):
  nothing for 0xff, nor while the effects' volume (0x801b25db) is 0
  r = sound_records[sound & 0x3ff];      nothing for slot -1
  bank = sound_banks[slot], but 0x60..0x8f take slot 2's, the weapon's
  nothing while its vab id is -1 or 0xfe
  left, right = left * volume >> 7, right * volume >> 7
  note = note + r.note, held to 0..0x7f
  SpuGetAllKeysStatus (0x800661b4); from voice 22 down to 0 the first whose
  status is 0 -- keyed off and silent -- and then, once:
  SsUtKeyOn(vab, r.program, r.tone, note, 0, left, right)
```

So a sound is dropped when voices 0 to 22 are all keyed or sounding; voice
23 is never looked at, and which voice the library then takes is its own
choice. A sound past 527 would read the bank regions that follow the table;
nothing hands one.

**`sound_play_3d(sound, position, -, far, fade, note)`** (`0x80015410`),
against the listener `audio_listener_set` copies from `camera_pose` every
frame (`0x801b0a10` the eye, the view's yaw at `0x801b0a24`). In the port
`audio.gd listen` keeps the eye's three words, `select_cell_layer`'s layer
(0 or 5, through `KFCollision._layer`) and the four pose halfwords; only the
eye and yaw are read by `sound_play_3d`:

```
d = isqrt(dx^2 + dy^2 + dz^2) << 3, each of dx dy dz (position - eye) >> 3
nothing unless d < far;  g = ((fade - d) << 7) / fade, nothing unless above 0,
                         held to 0x7f
both = g + (0x7f - g) / 4;  with 0x8000 in the sound, g + 0x20 + (0x7f - g) / 2
                            held to 0x7f
a = vec_angle(dx, dz) - yaw, in 0..0xfff
s = ((both * sin a) >> 12) * (0x7f - g) / 128,  toward 0
a below 0x800: the right ear both - s; else the left both + s
sound_play(sound & 0xfff, left, right, note), and 1
```

-- so the nearer, the louder and the more both ears alike; the third
argument is never read, and the sound's top bits but 0x8000 are dropped.
`game_main` sets the listener once a frame, after the whole of its logic and
before the drawing (`0x80014f84`), so what a frame sounds is heard from where
the frame before left the eye; and a creature's own sound is at the place it
stood before its arm moved it, `actor_step_sound` being the head's of
`actor_tick`. The callers:

```
sound_play_2d(s, v)        0x8001576c  sound_play(s, v, v, 0)
sound_cue_at(s, p, -, n)   0x80015654  sound_play_3d far 0x5000, fade 0x4800
sound_cue_far(s, p, -, far, fade, n)   0x80015688, the caller's own
object_sound(r, s)         0x8004482c  sound_cue_at at the object, r + 0x14, note 0
landing_sound(v)           0x8002ed1c  v >= 0x140: sound 7 at (min(v - 0x140,
                                       0x380) >> 3) + 0x20
sound_key_fits()           0x8005bd34  sound 0x10 at 0x64
ui_sound(m)                0x8002792c  m 0xc, 0xd, 0xe: sound m at 0x38 both ears;
                                       9: sound 9 at the right ear 0x48, two
                                       VSyncs, then at the left; else nothing
actor_step_sound(a)        0x80050010  sound kind[+4] + 0xf0 at a + 0x2c, the note
                                       actor_step_note's; sound_cue_far 0x6000,
                                       0x7800 with 0x800000 in a[+0x28], else
                                       sound_cue_at
actor_step_note(a)         0x8004ffa0  clamp(0x10 - (s16 a[+0x4a] >> 8), -12, 12)
                                       - 2 + (rand() * 5 >> 15): higher the
                                       smaller the creature is drawn
```

**The menus' noises.** Seventy-three calls of `ui_sound` in 32 routines,
four modes: **0xc** a move -- the cursor, a quantity changed, a slider, a
page as it opens (`pause_menu` at `0x8001a7ec`, `menu_inn` at
`0x8002209c`); **0xd** a choice -- a line chosen, a confirm let through to
its prompt, a prompt's answer; **0xe** a refusal or the way out -- a
quantity or a confirm refused, the cancel, any button on an empty list; and
**9** a thing used up (`item_consume`). In `ui_menu_chrome` the confirm makes
no sound of its own: the screen behind it says 0xd or 0xe as it lets the
choice through or not (`menu_store`, `menu_take_out`, `shop_buy`,
`shop_sell`). OPTION 1 (`menu_sound`) is the one screen that plays
`sound_play` itself: after RIGHT or LEFT, by the row the cursor is on
(`0x8001ee30`), the effects' slider plays sound 0xc at 0x80 both ears at its
new volume, which it leaves in `0x801b25db` -- the effects' volume changes
as the slider moves -- the music's plays it at the music's volume while no
music plays (`gp + 0x170` 0) and otherwise sets the music's volume
(`0x800677e8`, the value less one, held to 0x7f), and the brightness makes
the menu's 0xc. **Held to the game**: the menus' checks in `tools/ui.py` log
every `ui_sound` the game's own screens make (`mipsrun.menu_cpu`), and
OPTION 1's `sound_play` and music volume, against the models' -- the
storage 200 of 200 runs, the shops 200, BUTTON CONFIG 120, OPTION 2 120,
OPTION 1 160, QUIT GAME 100, the inn 100, with every sound in order.

**The objects' sounds.** `object_interpreter`'s arms call `object_sound` 28
times, nearly all with the type row's `+0xf` (each level's own rows from type
300): a lift (opcodes 3, 4, 5) and the gate (2) as they start to move, at
counter 0, the gate after its first stamp; the swinging door (1) as it
starts and as it shuts; the double doors (0x1b, 0) as they start and as they shut; the
levers, the slabs, the trees, the traps and level 2's lake in their own
arms ("The levers", "The traps", "Level 2's lake" above), and the seals
and the pedestals -- the seal's own `+0xf` as the key arrives, 0x12 as a
key comes to rest (`object_use_state`) -- whose models in
`tools/levers.py`, `traps.py`, `lake.py`, `seals.py` and `doors.py` log
them against the game's own; the trigger rectangles' `sound_cue_at(0x28)`
(level 4's), and `sound_key_fits` when a key fits. In the port each arm's
copy names them and `godot/loot.gd` and `godot/doors.gd` play them where
the object stands. Not yet: a chest's lid (opcode 6, `0x80048638`) and
opcode 8's, which no object uses.

**The effects' sounds.** Every one goes through **`effect_sound`**
(`sub_800532d4`): `sound_cue_far(sound, slot + 0x18, -, 0x6d60, 0x7148, 0)`
-- where the effect is, far 0x6d60, the fade 0x7148 -- and effect_tick's own
three calls of `sound_cue_far` hand the same. `effect_spawn` makes a kind's
sound as its arm's last call but one (no arm writes the place after it):

```
0x31  fire ball (0), fire wall (1), anorium (0x3e), 0x66      0x32  stone (6), 0x33
0x23  earth wave (7, 0x16), meteor's blast (0x5a)             0x2b  wind cutter, ryu-ga
0x26  the bolt's spheres (0x13, 0x29, 0x2d), shudom's ring    0x2d  triple fang (0x46),
0x2e  lightning (0x71, 0x7d, 0x81)                                  meteor (0x5f)
0x90 flame  0x91 thedek  0x92 shudom  0x95 bortecth  0x97 freeze  0x98 walwind
0x9a orladin  4 (0x2c)  0x63 the excellector's second  0x64 capricorn  0x67 vaculacia
0x36 morguline  0x66 the moonlight swords' marks (0x4b, 0x78, 0x7a)  0x65 dark slayer's
fire storm   0x2d, only the third of a cast's (args[2] 2)
haze         0x94, only the player's (+0 & 0x40) and with args[1] 3
tornado      0x96, only the first (args[2] 0)
Seath's      0x62 the player's (+0 & 0x40), else 0x2c
the healing three (0x17, 0x19, 0x1e)   sound_play_2d(9, 0x78), no place
```

and effect_tick's arms where they happen: 0x27 for the moon's bursts, the
marks' ends after their bursts, dark slayer's second as it finds a creature
or the player, walwind's wave as it lands, lightning's bolts after their two
spawns, flame's head with its child, freeze every eighth of its twenty-four
puffs; 0x28 triple fang's and flash's bursts; 0x25 orladin's two; 0x33 the
charged fire ball as it is thrown; 4 an arrow's first frame in flight; 0x2c
flash's first. **A splash makes none**: its arm keeps the sound's timer
(`gp + 0x1dc`, 30 blanks) and computes a volume, but the call itself is not
in the code -- compiled out. Kind 8's tick arm (sound 0x23 and a growing
sphere) no slot reaches: its spawning arm is the empty one. **Held to the
game**: `tools/effects.py`'s game runs log every `sound_cue_far` and
`sound_play_2d` the effects' own code makes (not the player's hit or a
creature's, which the model stands in for) and every check of the machine
compares them with the model's, in order, with the place.

**Held to the game** (`tools/sound.py --check`): GAME.EXE's own routines,
run by `tools/mipsrun.py` over every snapshot with the effects' volume, the
listener and its yaw, the banks' vab ids and the voices' status at random --
the two library calls stood in for and their arguments logged -- **1260 of
1260 runs** make the model's calls in order: which bank, program, tone, note
and both levels, or nothing, and VSync and rand between. The bearings
exactly ahead, beside and behind are among them. In the port
`godot/sound.gd`, the self-test holding it to the model (400 of 400 runs).
What is not in the port yet is what `SsUtKeyOn` does with those arguments
-- the voice, its pitch, volume and envelope -- and the playing of it.

### The library's voices: `SsUtKeyOn` and the tick

`sound_play` ends in libsnd's `SsUtKeyOn` (`0x8006dce8`), and what that does
is the Sony library's -- outside the port's count, but its numbers are the
sound: which voice, its pitch, both volumes, its envelope and its sample.
`tools/libsnd.py` reads it off the library's code in GAME.EXE and runs on the
same bytes the library keeps:

```
0x8009e9dc + 52 v  the voice table (0x801b2684 voices in use, 24): +0 the
                   sample, +2 its age, +4 the pitch, +6 the envelope as last
                   read (0x7fff at a key-on), +0xc the note, +0xe 0x21 for
                   SsUtKeyOn (a sequence's channel otherwise), +0x10 the
                   program's index, +0x12 the program, +0x14 the tone, +0x16
                   the vab, +0x18 the priority, +0x1b 0 off, 1 on, 2 noise
0x8009e844 + 16 v  the voice's registers as they will go to the SPU: +0 +2
                   the volumes, +4 the pitch, +6 the sample's address / 8,
                   +8 +0xa the ADSR; 0x8009e9c4 + v which changed
0x8009eec4         sixteen words: the voices silent at each of the last
                   sixteen ticks, 0x8009eebc this tick's
0x8009f0f0/f8      the voices to key on, 0x801e82f8/8300 off, 0x8009f100/108
                   the reverb's; 0x801b569c the call's own 32 bytes
```

**`SsUtKeyOn(vab, program, tone, note, fine, left, right)`**: nothing (-1)
while another call is inside (`0x80185d68`), for a vab id past 15 or not
open, a program at or past the bank's limit (0x80), or a tone with no
sample. The pan and level from the two volumes -- alike: pan 0x40, level
`left`; the right quieter: pan `(right << 6) / left`, level `left`; else pan
`0x7f - (left << 6) / right`, level `right`. **The voice** (`sub_80069dbc`):
the first whose state is off and whose last envelope is 0; else the lowest
priority below the tone's -- among equals the smallest envelope, then the
oldest -- and none when no voice's priority is at or below the tone's; every
voice ages a step, the chosen to 0, its priority the tone's, and a noise
voice taken over turns the noise off everywhere. **The registers**: the
sample's address from the program rows (`sub_8006a6d8`; below), the ADSR
words off the tone (+0x10, +0x12), and

```
pitch  sub_8006b0a8: f = fine + the tone's shift; o = f >> 3, past 15 o - 16
       and a carry; n = note + 0x3c - the tone's centre + carry;
       table[n % 12][o] (0x8008363c, 16 halfwords a semitone) << (n / 12 - 5),
       or >> below 0 -- C's division, so a note far below the centre reads
       before the table
level  sub_8006a060: v = level * 16383 * the bank's volume / 0x3f01, then
       v * the program's volume * the tone's / 0x3f01, both ears v; three
       pans, the tone's, the program's and the call's -- below 0x40 the right
       times pan / 0x3f, else the left times (0x7f - pan) / 0x3f -- mono both
       the louder; then left = l * l / 0x3fff, right = r * r / 0x3fff
```

The voice into the key-on mask and out of the key-off one, and into the
reverb's or out by the tone's mode & 4. A sample of 0xff would be the noise
(`sub_8006a910`), not read: no bank on the disc has one.

**The tick.** libsnd's tick (`snd_tick`, `0x80071ff0`, named: the word at
`0x80083628`, handed to `VSyncCallback`; nothing calls it, so the walk
missed it) runs every vertical blank but while a key-on is inside, and first
of all `sub_8006c720`: each voice's envelope as the SPU has it (ENVX) into
its +6, the silent ones into this tick's mask; **a voice silent in all of
masks 0..14 is let go** (state 0) -- so about fifteen blanks after it went
quiet, and only then is it the first choice of the next key-on; the key-on
mask less the key-off; every changed register to the SPU, then the key-off,
key-on and reverb masks, which are cleared. Then the sequences. A voice's
vibrato and portamento (+0x1c, +0x28, `0x8006b5b0`, `0x8006bb54`) only a
sequence sets; no snapshot has one.

**A bank** is what `vab_open_head` (`SsVabOpenHeadSticky`, through
`sub_80068fdc`) leaves in place: the header, 128 program rows -- each one's
word at +8 the number of programs with tones before it, the index of its
sixteen tone rows -- and the tone rows; and sample k's SPU address / 8 at row
(k - 1) / 2's +0xc (k odd) or +0xe (k even): the address the caller gives
plus the sizes before it, each the header's halfword << 3. The address is
the slot's, `vab_load`'s (FORMATS.md, "The sounds played").

**Held to the library** (`tools/libsnd.py --check`): its own `SsUtKeyOn`
over every snapshot -- the banks each has open, the voices at random, all
busy and their ties among them -- **1260 of 1260 runs** leave the voice
table, the registers, the masks and the call's record byte for byte the
model's, with the SPU's noise register written alike; its own tick, the
envelopes served at random, **1260 of 1260**, every write to the SPU in
order; **102 of 102** banks open in the snapshots are `open_head` of the
disc's pair. In the port `godot/libsnd.gd`, held to the model by the
self-test (252 of 252 key-ons and ticks). Reading before the pitch table or
past the tone rows is reading the library's other variables: the port keeps
the 192 halfwords before the table and the 64 after as every snapshot holds
them -- nine bytes of them written by libsnd's start-up, so **borrowed** --
and the sample sizes after the tone rows, and reads 0 past those.

### The chip, as the port plays it

What the SPU does with its registers is the hardware's, so nothing in the
game says it; `godot/spu.gd` and `tools/spu.py` take it from the chip's
documentation (psx-spx, "SPU ADSR Envelope") and **say so**: a key-on starts
the envelope from 0 in its attack, every `1 << max(0, shift - 11)` samples
the level moves by `step << max(0, 11 - shift)` -- an exponential rise
waiting four times as long past 0x6000, an exponential fall stepping by its
step times the level / 0x8000 -- the attack to 0x7fff, the decay
(exponential, step -8) to `((ADSR1 & 0xf) + 1) * 0x800`, the sustain as
ADSR2 says until a key-off, the release to 0. ENVX is the level, and it is
what libsnd's tick reads back and lets a voice go by. A sample plays from its
address at `pitch / 0x1000` of 44100 a second and at the block flagged as its
end loops back if the end repeats, else the voice is silent at once.

`tools/spu.py` runs the envelope a sample at a time; `godot/spu.gd` takes
steps that come out alike together and the self-test holds it to the
reference, **160 of 160 envelopes, 11 460 blanks** -- two of this project's
readings, not the chip. A voice is given, at each blank, the mean of the levels
its samples have until the next (`spu.gd _coming`, held to the reference with
the envelopes): 443 of the 445 tones are past half their loudness within the
first, half of them at 0.98 of it over the whole of it. The samples are the disc's (`tools/vab.py --godot`
decodes each as a voice plays it, to its first end; 92 of the 433 loop as a
voice plays them, none of pair 0's, the system bank's).

**Against PCSX-Redux's own SPU** (`emu/bp30.lua`, ENVX out of libsnd's voice
table every blank, over 900 frames of a session played by hand):
the emulator's envelopes are not this model's. A decay whose sustain level
is 15 takes no step there (ENVX stays 0x7fff; the model's first step makes it
0x7ff7, as DuckStation's does), and a linear release of shift 12 (`ADSR2`
0x5fcc, the level music's) ends in 8 blanks there and 11 here -- the model's
-8 every two samples. PCSX-Redux's SPU is the P.E.Op.S. one, with its own
rate tables; which matches the console no recording here can say. The
samples behind most of the logged voices are not settled by their address
alone (the bank in each slot is not logged yet), so the sample ends are not
compared.

**The interpolation.** The chip weighs four of the sample's points by a table of
512 (psx-spx, "4-Point Gaussian Interpolation"), at every pitch, which takes
the top off a sample: 1.1 dB at a fifth of its rate, 3.9 at two fifths, 6 at
the half, over what Godot's straight line between two does. The samples the
port is given have that difference in them (`tools/vab.py as_played`, five
weights): against the chip's formula worked out on 25 of the disc's samples,
what is left over goes from 20 to 29 dB under the sound to 28 to 35 dB, at a
quarter of the pitch to one and a half.

What the port does not do that the chip does: the same above the sample's own
rate, where a low pitch leaves a little more of its images, the noise, pitch modulation, a loop's filter state on its second pass (the
sample is decoded once), and the envelope between blanks (Godot's players
take a volume at each). The main volume is in since 2026-12-25 (SsSetMVol,
`0x800699d8`: each side by 129, 15 bits, `0x7f` the whole, into `0x1f801d80`
and `0x1f801d82` at once, not on the tick): 0 in `sub_8001509c`, `0x7f` at
game_main's `0x80014da4` and in `sub_80015240`, 0 in `sub_80015354`, and by
steps in the scenes' walks (`player_controller`'s states 7 and 9), in
`str_play` and in level 25's ending.

**The reverb.** `sub_8001509c` sets its type 4 (`0x80067b60`,
SsUtSetReverbType), on (`0x80067b20`, SsUtReverbOn) and its depth `0x28`
each side (`0x80067c10`, SsUtSetReverbDepth: 32767 * 0x28 / 0x7f, into
libspu's reverb attributes with mask 6 through `0x80067d4c`), and nothing
changes it after; OPEN.EXE's `init_sound` sets type 5 at `0x30`. Run, each
makes 38 writes to the chip (`tools/spu.py --reverb`): the depth 0, the 32
registers of the type's table in the executable (`0x80083334`, 68 bytes a
type), the work area's start (`0xf204` in eights of bytes, 28 640 bytes; the
title's `0xea44`), the chip's reverb bit, and the depth, `0x2850` (the
title's `0x3060`). libsnd puts a voice into it by its tone's mode & 4
(`0x8009f100`): 426 of the 445 tones on the disc, so nearly everything is
heard in the room. The echoes come back 43 ms after the sound at the
soonest and are gone in a second. Until 2026-12-24 this said the `0x28` was
the main volume; until 2026-12-25 the port had no reverb. It is
`godot/reverb.gd` now, psx-spx's formula on a thread of its own over two
buses the voices are put on by the chip's EON bits, held to
`tools/spu.py`'s (8 of 8 runs, 48 000 samples); what it leaves out -- the
filters down to 22 050 a second and back -- is said there.

### Identifying the loaded level (fallback)

Walkability alone is useless — the levels whose grids carry no solid cells
match anything at 100 %. Scoring each object's world Y against the terrain
height byte beneath it is decisive:

| Snapshot | Best | Runner-up |
| --- | --- | --- |
| starting area | level 0 at 82.3 % | level 5 at 32.9 % |
| chest, door | level 0 at 81.6 % | level 5 at 32.9 % |
| second area | level 4 at 77.4 % | level 0 at 29.5 % |

`tools/objects.py: which_level()`. The table's address moves between sessions,
so `find_table()` locates it by scanning for the longest run of valid records.
*Superseded* for anything live: the level is the byte at `0x8018fad9` (above)
and the table is `object_table` (`0x80191a5c`), which no session has moved --
`tools/livemap.py --check` finds every mark's slot there in all 21 snapshots.

Readers: `tools/objects.py`, `tools/psxlive.py`, `tools/snap.py`, `tools/diff.py`.

---

## 6. Running it

PCSX-Redux boots the disc on the bundled OpenBIOS, so no console BIOS image is
needed.

```
emu/run.sh            # start; HTTP API on :8080
emu/run.sh stop
```

The HTTP API is read-only but does not disturb the game, so it carries all the
polling:

```
GET /api/v1/execution-flow    {"running": true, ...}
GET /api/v1/cpu/ram/raw       2 MB
GET /api/v1/gpu/vram/raw      1 MB, 1024×512 16bpp
```

The GDB stub on port 3333 handles **writes**. An earlier note here claimed it
could not resume after halting; that was wrong — the CPU-usage check behind it
was reading the wrong pid. `/api/v1/execution-flow` is the reliable signal, and
against it the sequence halt → `M` → `c` resumes cleanly every time.

```
0x03            interrupt        -> running: false
M<addr>,<len>:<hex>              -> OK
Z0,<addr>,4     breakpoint       -> OK   (Z1 hardware also accepted)
z0,<addr>,4     clear it         -> OK
c               continue         -> running: true
```

**The GDB stub's breakpoints are a no-op**: `Z0` and `Z1` both answer `OK` and
neither is ever honoured, even against an address caught executing 14 times out
of 14. Its memory reads and writes do work.

**Breakpoints do work through Lua**, and getting there took three wrong turns
worth recording:

1. they need the interpreter — the binary itself warns that the debugger and
   the dynarec conflict;
2. they need `Debug` on, and **setting it in `pcsx.json` does not take** — it
   still reads `false` at startup. It has to be set at runtime;
3. the setting lives at `PCSX.settings.emulator.Debug.Debug` — lower-case
   `emulator`, and `emulator.Debug` is a nested group, so assigning to *it*
   succeeds while changing nothing.

With the flag set from Lua the API flips to `"debugger": true` and breakpoints
fire immediately. Launch with:

```
pcsx-redux -interpreter -lua_stdout -dofile emu/bp.lua -iso emu/kf2.cue -run
```

`emu/bp.lua` sets the switch, arms the archive readers and logs archive, entry
and return address for every hit to `out/lua_bp.log`.

(This said that nothing could press a button. Withdrawn: TOOLS.md, "A playthrough".)

### Never `return false` from a breakpoint callback

For most of this project every armed breakpoint fired exactly once and went
quiet, and that was written down as "breakpoints here are one-shot". It was
nothing of the kind. Every callback ended with `return false`, meant as "do not
halt the emulator" — and PCSX-Redux reads that as **do not keep this
breakpoint**. Returning nothing instead, a write watchpoint on the player
position fires on every frame, as it should.

The cost of the mistake was two conclusions drawn from silence, both withdrawn:
that `0x80017c78` is not the level setter because it did not fire on a return
trip, and that a level change reads no archives because five readers caught
nothing. The second was later disproved from the code, which is what exposed
the pattern.

**Silence from an instrument is only evidence once the instrument has been shown
to speak.** Arm a control on something known to happen constantly, in the same
run, and check it before believing a negative.

One thing the corrected control showed immediately: `level_load` is called
**every frame** from the main loop at `0x80014f6c`, not once per level change.
It decides for itself whether there is anything to do.

### Teleporting

The player position sits in **four copies** that the game keeps in step:

```
0x801B0A10   0x801B25F0   0x801AEC4C   0x801FFF98
```

Writing one alone is overwritten within a frame and the player snaps back;
writing all four together holds. Y is taken from the terrain (`-128 × height
byte`) so the landing is on the ground, and a target whose cell is solid rock
is refused.

This moves the player **inside the loaded level only**. Reaching another level
would mean driving the game's own level loader, which is not decoded yet, so
cross-level travel is not available.

### Live map

```
./emu/side.sh                     the emulator, the port and the map, which opens itself
python3 tools/livemap.py          the map alone, on http://localhost:8777
python3 tools/livemap.py 0        level 0's things as text
python3 tools/livemap.py --check  its slots against the snapshots, its arrow against the sessions
python3 tools/livemap.py stop
```

**Rewritten on 2026-11-09**, and nothing in it is a heuristic any more. What
every level holds comes off the disc through the models that are held to
the game (`tools/livemap.py`'s docstring says which, mark by mark): the
things lying about, in a chest, in a barrel, a body or a grave, under one of
Orladin's seals; what each creature leaves when it dies, with the chance;
what a person hands over in a conversation, a shop's stock and prices; gold
of a hundred or more; the places to save ("Where the game saves", above);
the fountains, the crossings and pads off the level
and the areas the truth glass names. Live, it reads the level byte
(`0x8018fad9`), the player, the object and actor tables, the figures and the
pack -- out of `out/livemap/ram.bin`, which `emu/bp29.lua` writes every
fourth frame under `KF_LIVE` (`kfrec.lua ramdump`: five regions of RAM,
54 860 bytes, straight from the emulator's memory), or, when the dump is
not fresh, over the emulator's HTTP API. The dump is there because the API
cannot always be had: on the machine this was written on, another program
held :8080 and answered every request with a page of its own. The map
takes an answer for RAM only at its size, and for GAME.EXE's only when
`frame_limit`'s first word is there; what the emulator's own server does
when its port is taken was not looked at.

Two things it shows are checked rather than taken. **The slots**: an object
on the disc's placement is the same slot of `object_table` and a creature
of the actor table, and every chest and container names its thing's slot
at `+0x3a` -- against all 21 snapshots, **930 of 930** marks' slots hold
the type the reading says or none (taken), and **372 of 372** holders
still name theirs (or nothing, emptied); the states fall out as the
snapshots were taken -- `chest1` to `chest2` lid 130 opened, `a1` to
`chest1` creature 27 dead and its key in slot 370, `b` to `c` the herb in
slot 57 taken. A replay of session `20261102-123604` to frame 1900 with
`KF_MAPRAM` (`emu/replay.lua`) wrote the dump through the emulator itself,
1900 of 1900 frames as recorded, and the map read barrel 223 emptied and
three earth herbs in the pack: the herb taken at frame 1836.
**The player's arrow**: forward is (-sin, cos) of `player_facing`
(`player_horizontal` is asked at facing + 0x400); of the frames on which the
player moved in the 13 sessions finished in `out/run/` by 2026-11-09,
**52 552 of 81 315** moved that way within 7.5 degrees, 9 396 the opposite
way (walking back), 10 467 a quarter turn aside (strafing) and 8 900
between. A session still being recorded is left out; each new one adds.

The map is drawn north up -- the grid with Z flipped, x to the right --
which is how the game's own map (`ITEM.T` 721) lies over the level, and a
cell is `SCALE` (12) pixels.

**The walls are the game's own map.** The map view (`sub_8001babc`, one of
the use-item screen's views of a map) reads `ITEM.T[level + 0x2d1]` --
**721 + level** -- into VRAM (960, 256), and `ui_draw_map` (`0x8001bd48`)
lays it out a seen rectangle at a time: for each of `level_map_rects` whose
bit in `map_seen_bits` is set, a quad of that picture, UV (x, 0xa0 - z - h)
in half cells (`tools/levelmap.py`). So the picture is the map, and the
rectangles only uncover it; 25 levels have one (21, 25 and 27 an empty
page), 160 by 160, two pixels a cell, north up as ours. The level map draws
its lines as strokes three pixels wide through the middles of inked pixels
that touch -- a two-pixel line as one band -- and **leaves out the stairs'
sign**: three or more one-pixel bars a pixel apart between a corridor's two
walls, 2190 pixels on 22 levels, every one of them that sign. The floor and
the rock come from the cells (shape 255 is rock) but run up to the lines:
the cells deep in their kind seed their pixels and the two spread together
through everything that is not a line, so that a line between floor and
rock is the edge and, where there is none, the edge falls between -- over
the 28 levels **96.2%** of the pixels of floor and rock are as their cell
is, the rest the edges moved (`--check`).

**What uncovers a rectangle** is the player walking in it, counted when the
world changes. `player_controller` sets, every frame, the bit of the cell
the player stands in in an 80 by 80 table at `0x801b594c` -- a row of 10
bytes for each x cell, a bit for each z cell, the first the top bit
(`0x800310b0`) -- while `level_change_busy` is 0, or is 1 and `0x8018fad6`
is none of 0, 1, 2, 3 and `0xf0`. It does not ask whether the place is on the
grid: a player thrown past its west or south edge marks bytes before the
table, which are the seen bits' own, of maps 28 to 31 that no level has, and a
save carries them. `map_mark_seen` (`0x8001bea8`) walks the
level's 160 rectangles from the last, and marks one not yet seen whose
cells -- `+0 / 2` to `(+0 + +2) / 2` across, `+1 / 2` to `(+1 + +3) / 2`
along -- hold a walked one, its bit at `map_seen_bits + 20 * level_loaded +
k / 8`, the first the top bit. Its callers are the level left
(`object_trigger`, `object_interact`, and `player_controller` as the
crystal revives the player; a death without it is not one) and the map
view itself, before it draws; the three that leave zero the walked cells
after it, and `level_load` zeroes them as a level comes in. `game_main`
zeroes the seen bits, a save carries them (`+0x571e`), and
`reset_story_flags` does not touch them: a new character after a death
keeps the map. In the port: `godot/map.gd` (KFMap), the walked cell in
`player.gd _tick`, the leaving in `loot.gd _exit_tree`, the bits off a save
in `card.gd put`; `map_mark_seen` 200 of 200 against the game's own
(`tools/against.py`).

**The view's frame** (`sub_8001babc`'s loop, after its `map_mark_seen`,
which leaves the walked cells as they are): `ui_draw_map`'s quads at depth
0x1e; the player's arrow at 0x1d -- page 0x1e, CLUT 0x7e45, 15 by 15 from
(0x80 + 16 e, 0x90), `e` the view's yaw's eighth (`((yaw & 0xfff) + 0x100)
>> 9`, 8 back to 0), at `((x >> 10) + 0x48, 0xbc - (z >> 10))` rounded
towards 0, a fixed (0x98, 0x70) on levels 25 and 27, its grey the pulse's
triangle less 0x80; `sub_80026e4c (0x32, 0x1a, 0xdc, 0xb4)`, the box: page
0x1c's (0, 0x30) to (0x80, 0xf8) under CLUT 0x7b05 stretched over it, grey
0x40, at 0x32, semi-transparent as OPTION 2's last byte (`0x801b25e4`) sets
the menus' boxes, and the same on page 0x3c, always blended, at 0x31; the
cancel button at (0x80, 0xd6) and "return" at (0x8a, 0xd6). It runs until a
button after two frames at least; `menu_use_item` plays `ui_sound(0xd)` on
the confirm and `0xe` as it goes back to the list. In the port: `menu.gd
map_view`, 40 of 40 frames as the game's own draws them over menu1
(`tools/mapview.py`). Run whole (2026-12-18), it and the papers' view
borrow the model's read words for their own (`gp+0x1c`, `gp+0x168`,
`gp+0x16c`) and leave the state word 0 -- nothing read -- so `menu_use_item`
picks the thing again after (`0x80027a9c`); the words they take: none for
two frames, then one a frame, the first not 0 ending them, with no sound of
their own: 200 of 200 runs alike (`mapview.py view_runs`).

**The papers' view** (`sub_8001b5c4 (thing)`, things 95 and 97..100) is the
same frame without the box or the seen rectangles: the page -- `ITEM.T`
0x2f1 for 95, the kingdom's map, 0x2f2 for 99, Lyn's letter, 0x2f3 for the
rest, Leon's -- laid in VRAM at (960, 256) and drawn by `sub_8001b88c`
twice over one place, page 0x1f at 0x1e (semi-transparent as the menus'
boxes are) and page 0x3f at 0x1d (always), grey 0x40 plus a quarter of what
OPTION 1's brightness (`0x801b25e1`) is over 0x80: 0xea by 0xb2 at (0x2b,
0x17) for the kingdom's map, 0xa0 by 0xb4 at (0x50, 0x16) for Lyn's, 0xb4
by 0xb4 at (0x46, 0x16) else. On the kingdom's map, on the first twelve
levels, the player's arrow, the fairy map's, at `(x / 2560 + 0x28 + 56 *
(level & 3), 0xbc - z / 2560 - 56 * (level >> 2))`, each divided towards 0
(`mult` by `0x66666667`, `>> 10`), depth 0x1c: the twelve are a four by
three grid of 56-pixel squares on it. The button reads the brightness
byte too. `menu.gd paper_view`, 40 of 40 as the game's own draws them.

**Ichrius' key's choice** (`sub_8001c030`, thing 0x85 whole) is the
kingdom's map again with a mark on one of its twelve places -- page 0x1e,
CLUT 0x7d85, 16 by 16 from (0xa0, 0x80), at the place's x and z off two
tables of twelve words in GAME.EXE (`0x800110b0`, `0x800110e0`) times 4 / 5
towards 0, put in its square of the four by three grid; red and green the
pulse's triangle less 0x60, blue half of it less 0x60 -- and "select" with
the confirm button beside "return". It opens on the level in hand if that
is one of the twelve and not 8, else on 0, and takes a word every two
frames: UP four places on, DOWN four back, RIGHT and LEFT one along the row,
round at the ends, and level 8's place never reached (from 4 UP goes to 0,
from 11 RIGHT to 9, from 9 LEFT to 11); each `ui_sound(0xc)`. The confirm
answers the place (`ui_sound(0xd)`), the cancel -1 (`0xe`).
`menu_use_item` uses the place as thing `0x96 +` it -- `use_item`'s warp
with that record -- and opens the choice unless the level is 25 or 27, or 7
with the player in its cells 0x3e..0x46 across and short of 0xc along, by
the pedestal, where the key is used as any thing is. `menu.gd key_view` and
`key_press`: 20 of 20 frames and 200 of 200 runs on scripted pads as the
game's own.

**What it replaced**, both on 2026-11-09 at a player's word: the floor
shaded by its height byte with a dark edge wherever it stepped --
terraces and stairs as nests of lines -- and then walls drawn from the
collision's planes cell by cell (`tools/level_map.py wall_segments`),
ragged where the cells met. Those planes are not wrong: put at the game
map's scale on level 0, 2437 of their 2544 pixels lie on or beside its ink
and 2668 of its 2999 inked pixels have one of them beside. They are only
not drawn to be read.

**What a thing looks like** is `ITEM.T[id]`: the lists' turning model is
read by `menu_model_load` (`0x80027ac0`) out of archive 6 at the id that
`menu_model_pick` (`0x80027a9c`) kept, while OPTION 2's switch `0x801b25df`
is on, and `sub_80025be8` turns it by 4 a call; ITEM.T 0..149 are 150 TMDs,
one a thing. The page draws it with WebGL, textured out of the VRAM
`FDAT.T` entry 96 leaves (its pages 0x0b..0x0f), the STP texels of a
blending primitive blended at its rate, and lit by a light of its own --
not the menu's, whose GTE setup in `sub_80025be8` is not read.

**Withdrawn with the old map:** finding the object table by the longest run
of records that parse (`objects.find_table`), the level by the terrain
under the objects (`which_level`, above), a hand-kept list of level names
(`data/level_names.json`, empty), of ids and objects to hide
(`data/ignored_ids.json`, `data/hidden_objects.json`), and the crossings
recorded by hand as the player walked through them
(`data/transitions.json`): the table and the level are at fixed addresses,
the names are the areas' own (class `0xe2`, the truth glass's), and the
crossings are read off the disc (`tools/crossing.py`, `tools/warps.py`).
Gone too, its teleport through the GDB stub: a recorded session does not
replay what was written into its RAM from outside.

---

## 7. Disassembly

`tools/disasm.py` binds `libcapstone.so.4` out of the PCSX-Redux AppImage
through ctypes and decodes 129 286 instructions, about 90 % of the text
section. Three traps cost real time and are worth remembering:

* `cs_arch` has MIPS at **2**; 3 is x86, and asking for 3 returns confident
  x86 output instead of failing;
* capstone 4's `cs_insn.bytes` is **16** wide — v5 widened it to 24, and a
  wrong width silently shifts `mnemonic` and `op_str` into garbage;
* the code buffer must go over as `c_void_p`, never `c_char_p`, which stops at
  the first NUL — and MIPS is full of them, every `nop` being four zero bytes.

The text section opens with the archive filename strings, so disassembly starts
at the entry point rather than the section base.

### What it has turned up

| Address | What |
| --- | --- |
| `0x8001a34c` | opens an archive: `$a0` = archive index, `$a1` = filename |
| `0x801c172c` | archive descriptor table, 12 bytes per archive |
| `0x8004b288` | object-table walk applying motion, `$s2 += 0x44` per record |
| `0x800441d4` | `(archive, entry)` -> loads into the buffer at `*0x80199154`; five callers, all pulling text and art from `ITEM.T` and `TALK.T` |
| `0x8005d5f8` | loads `ITEM.T[810 + n]`, the **area name**, with `n` from field `+0x3a` |
| `0x80061088` | builds `\DRM\Dnn.S;1`, index clamped to 0..17 — the streaming path, alongside `\STR\Snn.S;1` at `0x80060fec` |
| `0x80035808` | forms the player position address |
| `0x80019f14` | entry extent: reads `off[n]` and `off[n+1]` from an archive |
| `0x80019cc4`, `0x8001a154`, `0x80027d88` | read an entry; `$a0` archive, `$a1` entry, `$a2` destination |
| `0x80044204` | reads with **both** archive and entry in registers — the generic path, and the likeliest level loader |
| `0x80018f5c` | block copier `(dest, src, words)` used to scatter a loaded entry |
| `0x8002bee8` | reads FDAT entry `id + 98` against a 68-byte-per-id table at `0x801d37a4` |

At boot the game reads FDAT entries **96 and 97** — the irregular tail of the
archive, not level data — and scatters blocks from them to `0x8018fb3c`,
`0x801d37a4` and `0x801e64b8`. The per-level triples at `3n` are loaded
elsewhere; finding that call is the open question.

Archive indices, from the registration block at `0x80017678`:

| 0 | 1 | 2 | 3 | **4** | 5 | 6 | 7 | 8 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| MO | MOF | VAB | RTIM | **FDAT** | RTMD | ITEM | TALK | STALK |

Six pieces of code form the player position and 32 the inventory base, so both
anchors are solid starting points for the next pass.

---

## 8. Items, and what they unlock

The question this answers is "which thing in the world wants which item", and
it is reachable without playing: any such condition has to touch the inventory,
and the inventory is at a known address. Extractor: `tools/items.py`.

### The inventory is two arrays, and item ids stop at 149

Three leaf routines carry every change:

| Address | What it does |
| --- | --- |
| `0x8005d7bc` | `has_item(id)` — true if `A[id]` or `B[id]` is non-zero |
| `0x8005d7f8` | `take_item(id)` — decrements `A[id]`, falling back to `B` |
| `0x8005d898` | `give_item(id)` — increments `A[id]` while under 99, else `B` |

`A` is `0x800c85e8` and `B` is `0x800c867e`, exactly 150 apart, and both are
indexed by the same id — so the ids these routines handle run **0 to 149**. All
four consumable types we have identified (104, 105, 107, 127) fall inside that.
What `B` is for is unread; it is not a second stack, since `give_item` only
reaches it once `A` is full at 99.

### An object's type id is the item it yields

Picking something up needs no table at all. At `0x8005e01c` the use handler
does `give_item(object->ObjectID)` — it hands over the object's own type id.
That is why inventory slot 104 tracked the Earth Herb on the ground, and it
means every pickup in the game is already readable from the object table with
no further decoding.

### Using an item on something is hardcoded, in one function

`0x8005cbe0`, 759 instructions. The selected item arrives in `$s5`; the
function branches on the type id of whatever the player is facing, and each
branch consumes, grants and announces. The complete set of pairs it holds:

| Facing type | Condition | Effect |
| --- | --- | --- |
| 91 | — | consumes item 128 |
| 257 (keyhole) | its `+0x38` must be 255 | consumes the selected item |
| 162 | its `+0x38` must be 136 | consumes the selected item |
| 162 | its `+0x38` must be 255 | consumes the selected item |
| 254 | — | **grants item 119**, consumes the selected item |
| 1 | — | **grants item 120**, consumes the selected item |

Only three literal item ids appear anywhere else: 1 and 2 around `0x8002a230`,
and 107 at `0x80031d60`. Everything else is taken from data, which is the
useful part — the conditions live in the level's own records, not in the code,
so they can be tabulated per level once those records are decoded.

### What this does *not* show

`+0x38` is read as a per-instance condition here, which is tempting to read as
the `KeyID` name the KingsFieldRE wiki gives it. The data says no: all seven
keyhole instances on level 4 carry `+0x38` = 255, the same value the branch
above requires, so it is a gate rather than an identity. Whatever selects
*which* key opens *which* lock is somewhere else.

---

## 9. The entity script language

Interpreter: `0x8005c308`. It fetches a byte and, for anything from `0xf0` up,
dispatches through a **16-entry jump table at `0x80013160`**; anything below
falls to a common handler. Reader and decoder: `tools/escript.py`.

| Opcode | Bytes | Meaning |
| --- | --- | --- |
| `< 0xf0`, `0xf1`, `0xfa`–`0xfe` | 1 | drives an animation, and *when the entity's kind byte is `0x2b`* also loads `TALK.T[base + opcode]` — so a talker says a line and everything else plays a frame. `base` is the `u16` at record +0x0c |
| `0xf0 n` | 2 | jump back `n`, setting the header's retry flag |
| `0xf2` | 2 | skip |
| `0xf3`, `0xf4`, `0xf5` | 1 | skip |
| `0xf6` | 1 | copy the actor's byte +1 into `0x801baa2e` |
| `0xf7 i v` | 3 | `flags[i] = v` |
| `0xf8 n` | 2 | jump back `n` |
| `0xf9 i v t` | 4 | if `flags[i] == v` jump to label `t`, else fall through |
| `0xff` | 1 | end |

`flags` is a byte array at **`0x801ba988`** — the game's own state. Nine pieces
of code reach it, among them the serialiser pair, `object_trigger` and the
object interaction handler.

### The nine users of `story_flags`

Every piece of code that reaches `0x801ba988`, and what it does there:

| Where | What |
| --- | --- |
| `script_interpreter+0x150` | opcode `0xf9`, the conditional |
| `script_interpreter+0x240` | opcode `0xf7`, the assignment |
| `script_prescan+0xa0` | the same conditional again, read ahead of the interpreter |
| `object_trigger+0x284` | **`flags[0] = max(flags[0], destination level)`** |
| `object_trigger+0x2a8` | **`flags[0x86 + destination level] = 1`**: been there |
| `reset_story_flags` | zeroes `0x40` bytes at the base and more at `+0x100`; called at new game |
| `save_serialise+0x4d8` | copies the array **out** to the save buffer |
| `save_restore+0x4e4` | copies it back **in** |
| `cutscene_step+0xb4`, `cutscene_step+0xd8` | tests `flags[b & 0x7f]`, bit `0x80` picking which of two checks, returning 2 or 0x10 |

Three things follow. The array is **saved and restored** — the serialiser pair
moves it to and from the save buffer — so it is persistent game state, not per-level
scratch. It is **exactly `0x100` bytes**: the reset clears `0x40` *words* of
it, the serialiser copies `0x100` bytes of it, and `level_state` begins at the
byte after.
And **`flags[0]` is a progress counter**: `object_trigger` raises it to the
destination level number whenever that is higher than what it holds, and never
lowers it, so it records the furthest level the player has reached.

### A conversation gives you one section per visit

The 43 conversation blocks hold **733 lines**, 105 `f8`, 79 `f2`, 60 `f9`, 60
`f4`, 57 `f0`, 55 `f5` and 43 `ff` — and **no `f7`, `f3` or `f6` anywhere**. A
script *tests* story flags and never sets one; something else writes them.

Two opcodes had been read wrong. **`f2` is a label**, not a two-byte skip, and
**`f9` jumps to a label rather than to an offset**: `0x8005c18c` scans the code
from pc 0 for an `f2` byte, compares what follows against the operand and lands
just past it. The scan is over bytes rather than instructions and gives up at
the first `0xff`, so a label past the first stop cannot be reached.

**`f0` is the mechanic the whole language is built on.** It jumps back onto the
line before it *and sets the retry flag*, so pressing the button again repeats
that last line for ever. What moves a conversation on is talking to somebody
**else**: `script_interpreter` compares the global `script_speaker`
(`0x801baa2e`, the previous talker's `actor[+1]`) against this actor's, and
when they differ and the retry flag is set it scans forward from the stored pc
to the next `f0` and resumes just past it. `f8` jumps back *without* setting
the flag — that is where an entity runs out of things to say.

So the shopkeeper on level 0 hands out six sections over six visits and the
innkeeper twelve.

**The save file confirms all of this from the other side.**
`level_state_write` (`0x8005efd4`) walks the 40 entity records and, for each
one whose `+0x38` is not null **and whose first byte is `0x70`**, writes three
bytes: the entity index, the byte at `+0x10` and the byte at `+0x13`.
`apply_level_state` (`0x8005f444`) reads the same triples back, terminated by
`0xff`, and stores them into `+0x10` and `+0x13` of the block. Two fields out
of twenty, from the block reached through `+0x38`, gated on `0x70` — which is
the whole reading of the header arrived at independently, written by code that
has nothing to do with the interpreter. An entity remembering how much of its
conversation it has given you is a saved game's business, so it is saved.

Starting is its own small machine. `script_prescan` (`0x8005c1e8`) reads the
code from pc 0, where a chain of four-byte guards sits — `f1 flag value label`
— and the **first** one that holds wins, provided its label is further on than
the pc already stored. The chain ends with a lone `0xfe`, and a fresh
conversation starts just past it, which is why the recorded trace begins at
pc 1. Eighteen guards exist in the game, on ten conversations.

**Withdrawn:** "1086 scripts decode to 12 179 plain instructions, 876 ends and
four `0xf9` conditionals", "six `f4` calls in the whole game", and "it reaches
`TALK.T` only when the entity's kind byte is `0x2b`, and exactly one entity of
265 is that kind, so every other script is a list of animation frames". The
first two counted blocks 1..15 as scripts. The third misread the branch: the
`0x2b` comparison skips a call to `0x800608ec` and the `load_entry(7, base +
opcode)` sits past its target, so the text is fetched either way — which is
why `out/story.txt` is now full of English.

`FDAT.T` entry `3n + 1` is where the conversations are after all.

### A quest, end to end

Both ends of a quest are now legible and `python3 tools/story.py quests`
prints them together. **43 story flags are read by a conversation, 26 are
written by a conversation hook, and 15 are both** — those fifteen are the
quest steps.

Level 0's is the plainest. Entity 10 calls `f4 0`, which asks whether the
player holds items 2, 130, 131 and 132 and writes the answer into
`story_flags[3]`; the same entity's guard at pc 31 reads `story_flags[3] == 1`
and starts the conversation somewhere else when it does. Then `f4 1`, which
asks the same four questions, sets `story_flags[1]`, takes all four items and
unequips the sword if it was one of them.

Level 2's entity 7 is the elaborate one: **eight guards on `story_flags[16]`**,
against 1, 2, 3, 4, 104, 107, 108 and 109, and the level's hook writes 104,
107, 108 and 109 from four of its arms. One NPC with eight things to say
depending on how far along you are.

A flag a hook writes and no conversation reads is not a quest step — it is
read by native code, or by nothing.

### The `0x8001dxxx` cluster is the pause menu, not the conversations

The two routines that load `STALK.T` with a literal archive index turned out to
be a **text page viewer**: `0x8001d944` walks a list of entry indices held on
its own stack, calling `0x8001dbc4` to fetch a page and `0x8001dcd0` to draw
it. Above it, `0x8001d784` and `0x8001a774` are menu screens, and `0x8001a774`
has exactly one caller. Its siblings `0x8001dee4` and `0x8001e1b4`, the two
that read the inventory, are the item screen. So the whole cluster is UI, and
the choice of what to show is made before any of it runs.

Which pointed at the objects, and there the answer was — though not by the
route first proposed. The idea that "object types carry people's names, so NPCs
are objects" was worthless: those names come from `ITEM.T[type id]`, and this
document already records that the biography range resolves falsely, which is
why *Jamie Porter* shows up 28 times. Withdrawn.

The real path is in **`0x8005e2d0`**, the object interaction handler, and it is
short. See §10.

Every conversation in the game, in the order the game tells it, is written to
`out/story.txt` by `python3 tools/story.py`; `python3 tools/escript.py <level>`
disassembles them. Both are regenerated from the disc, so neither is
committed.

---

## 10. Object to text

Reading a sign, a grave or a plaque is four instructions of decision inside
`0x8005e2d0`, and it needs no table lookup at all:

```
lhu   $a1, 0x26($s0)     the object's own facing
addiu $a1, $a1, 0x800    turned around
jal   0x80016a2c         is the player looking at it, within 0x155?
beqz  $v0, skip
lhu   $a1, 0x38($s0)     the object's +0x38, read as a halfword
ori   $a0, $zero, 6      archive 6 is ITEM.T
addiu $a1, $a1, 0x96
jal   load_entry         show ITEM.T[150 + it]
```

So **the text an object shows is `ITEM.T[150 + u16 at +0x38]`**. 150 is
exactly where the signs and nameplates begin in our index of `ITEM.T`, which is
the corroboration — the offset was not chosen to fit, it fell out of the code.

**The whole branch** (`.L38`, `0x8005e7c4`) asks two bytes first, which the
excerpt above leaves out: the object's `+0x3e` must not be 0 (`object_mode` 0
zeroes it, which is how a sign is taken away), and the facing test is made
only while `+0x3d` is 0 -- level 0's signs carry 0 or 0xff there, so some are
read from any side. Classes `0x0d` and `0x14` both come here.

**How it is shown.** `load_entry` (`0x800441d4`) reads the entry, clears VRAM
(960, 256, 64, 240) to 0 and loads each of the entry's TIMs where it says --
the words sit at their place on a 4-bit page, under the CLUT the TIM brings to
(96, 480), the banners' palette -- keeps the screen, and runs
`load_wait_screen` (`0x80043bb8`), frames of its own, each of one vertical blank
(`frame_end_3d`'s `VSync(0)`; `frame_limit` is not called). The recordings have it
so: a frame of the game's with a sign's page in it is 43 blanks long, its read, its
seventeen frames and the wait for a button together (`tools/recorded.py`):

```
each frame   the kept screen at 0x80 - s2 / 2; the page's (0,0)-(255,208) at
             (32, 32) twice, subtracted one texel down and right, then added,
             both at s2: the words and a shadow. 256 pixels of 255 texels
fade in      s2 = 0, 0xc .. 0x6c: ten frames; the pad read after each -- up
             first, then a press ends it, and the fade out starts from there
wait         (load_entry, 0x800442c8) nothing drawn: the pad up, then any
fade out     from 0x50 by 0xc: seven frames, a press ending it early too
USE          0x801b265c: a word with USE in it puts USE there, another takes
             it out -- the press that cut a fade short (0x800440cc), the one
             the wait met (0x80044300), and a button still down as a fade
             comes to its end (0x80044134); the last of them stands
```

So a line hurried through with another button ends the talk
(`script_interpreter` asks USE after it), whenever that button was pressed.

The same call shows a conversation's lines (`script_interpreter`, archive 7,
TALK.T) and `use_item`'s pictures. The port: `godot/document.gd`, started by
`godot/loot.gd`'s walk; `tools/readables.py` composes the pages and runs the
game's own `load_entry` whole over pad words drawn at random, and the self-test
holds the port to it: 60 of 60 pages, the words read, every frame's quads, the
buttons left.

`+0x38` belongs to the union each class reads its own way, so the index means
something only for the classes that read. **Type 299 is the readable one**: 13
on level 0, 4 on level 4, and their indices land in the sign and label ranges.
Every other type puts values there that run off the end of the archive, which
is how they can be told apart. Reader: `tools/readables.py`.

Level 0, from a snapshot, with our own OCR of `ITEM.T` supplying the words:

| Cell | Says |
| --- | --- |
| 29,60 | *Inn One Night 150G* |
| 46,62 | *Jack Leininger* |
| 45,51 | *Cristy Clemes* |
| 2,62 | *The Queen of Verdite* |
| 3,62 | *The Dead Body of Leon* |
| 2,61 | *The Tomb of Leon* |
| 63,55 | *The Statue of the Hero* |
| 0,63 | *The Royal Emblem* |
| 62,3 | *Picture of a Warrior* |
| 49,19 | *Broken Cart* |

This also retires an old coincidence. §5 once explained unique landmarks by
`ITEM.T[type id]` resolving correctly; it does not. They resolve because the
*instance* carries the index in `+0x38`, which is why two Statues of the Hero
sit in the same cell and read the same.

**It only works where we have a RAM snapshot.** Object placement has not been
decoded off the disc, so levels 0 and 4 are the whole of it for now — and that
is the one thing standing between this and a complete list for the game.

---

## 11. The save block

`0x8005ee58` is not one routine but four in a row, and together they describe
how the game keeps what you have done:

| Routine | What |
| --- | --- |
| `level_state_unpack` | reads 32 `u16` offsets and turns each into `level_state + offset`, or null for `0xffff` |
| `level_state_pack` | the inverse, for saving |
| `level_state_rebase_up` / `_down` | walk a chain of records, adding or subtracting a base from the pointer at `+8` of every record whose kind byte is 1..3; each step advances by the size at `+4` plus 12 |

Which lays out one contiguous save block:

| Address | Contents |
| --- | --- |
| `story_flags` `0x801ba988` | the flag array; `flags[0]` is the progress counter |
| `level_state` `0x801baa88` | `0x5000` bytes of chained variable-size records |
| `level_state_index` `0x801bfa88` | 32 `u16`, one per level, `0xffff` until that level has state |

`reset_story_flags` clearing `0x40` **words** at the base — 256 bytes, the
whole flag array — and `0x1400` more at `+0x100` is this block, and the
serialiser pair copying the array in and out is this block being saved and
restored.

**This was read as 64 bytes for a long time, and that was a `block_zero`
whose count is in words being read as if it were in bytes.** It cost
something real: `tools/escript.py` and `godot/escript.gd` both sized the
array 128, so the six flags a conversation reads past that — 135, 137, 140,
143, 144 and 147 — failed a bounds check inside the model and could never
hold. Nothing showed it, because every recorded conversation leaves them
zero and a guard on a zero flag does not hold either way.

**It is state, not placement.** On a fresh level 0 the index has *no* slots
used; after progressing, one. So these records are what the player has changed
— what has been picked up, what has been opened — and object placement is still
somewhere else. Which also settles why a level change reads no archive: the
game is applying saved state to a level whose contents arrive by another route
entirely.

### Proved against the memory card

Calling this the save block was an inference from three behaviours until a
controlled experiment settled it. Save the game; pick up one Earth Herb; save
again to a second slot. In RAM the inventory slot goes 2 → 3, so the action is
isolated.

| | Result |
| --- | --- |
| `level_state` changed between the two moments | **144 bytes** |
| the saved copy changed | **the same 144 bytes, same offsets, same values** |
| `level_state` against the save it produced | **6904 of 6904 bytes equal** |

`0x801baa88` is save data, and picking something up is recorded there.

### What a level's record actually says

The 144 bytes are not a diff. `level_state_write` (`0x8005efd4`) builds the
whole record from scratch every time something changes, on its own stack, and
`apply_level_state` (`0x8005f444`) reads it back at level load. Between them
they say what the format is, and it has **three sections**.

**One: the actors that are gone.** Walk all 200 slots of `actor_table`,
0x88 a slot. For each slot whose byte 0 is **1** — category 1, and no other
category — write the slot index and then `3` if the actor's `+9` is `3`,
otherwise `0`. Terminate with `0xff`. So a category-1 death is kept and
nothing else's is. (This said the walk stopped at the first byte 0 of `0xff`.
It does not: such a slot is skipped like any other category, and the game's
own routine, run below, settles it.)

**Two: how far each conversation has got.** Walk the 40 entity records; for
each whose `+0x38` is not null and whose block begins `0x70`, write the entity
index, the program counter at `+0x10` and the retry flag at `+0x13`.
Terminate with `0xff`. §9 has what those two bytes mean.

**Three: one opcode per object slot**, 396 of them, in lockstep — the decoder
advances its own pointer by `0x44` once per record and stops at 396, so there
is no terminator and no slot is skipped. The opcode is chosen by the object's
*class*, `object_type_table[type].byte0`, through a **233-arm table at
`0x80013298`**, and the arms land in six places:

| Arms | What is written |
| --- | --- |
| 200 | `0xfe` — nothing about this slot is worth keeping |
| 25 | `0xfd` and the object's state byte at `+0x38` |
| 5 | `0xf4`, the state at `+0x38`, and the byte at `+0x39` |
| 1 | `0xf5` and the byte at `+0x39` |
| 1 | the opcode the object's **kind** byte at `+0x04` chooses: `0x60`→`0xf0`, `0x61`→`0xf1`, `0x62`→`0xf2`, `0x70`→`0xf3`, anything else `0xfd` |
| 1 | `0xfd` and the state — **unless the state is below 2, in which case nothing at all is written** |

`0xf0`, `0xf1` and `0xf2` are **an object that was not there when the level
was built**: the decoder calls `init_object_record`, stamps the kind byte
`0x60`, `0x61` or `0x62`, and then reads the type id and a position — `x` and
`z` as two bytes each, which it shifts back up by 2 (the encoder wrote
`x >> 2` and `x >> 10`), `y` as two bytes it sign-extends — and puts `0x63` at
`+8`, `0xff` at `+0x38` and at `+0` the layer `select_cell_layer` finds there
(2 the upper, 1 the lower). `0xf0` adds an angle it shifts up by 4 and `0x400`
at `+0x28`; **`0xf2` adds one more byte**, `+0x3a >> 2`, which comes back as
`(byte << 2) + (rand() >> 13)`, and `0x400` at `+0x24` for type `0x79`. So
**what you drop is saved as a spawn instruction**, and the three kinds are
three flavours of it. `0xf3` is the fourth, and short: the kind `0x70` --
a key on a pedestal -- with only its type and its state.

So the lengths are `0xf0` 9, `0xf1` 8, `0xf2` 9, `0xf3` 3, `0xf4` 3, `0xf5` and
`0xfd` 2, and every other byte one. **`tools/levelstate.py` had `0xf2` and
`0xf3` at 8 and 8**, and held 3 of 3 with them only because neither is in
either recorded stream.

**Checked.** `emu/bp23.lua` logged both ends while the game was played. The
543-byte stream written on level 0 is **byte for byte** the one
`apply_level_state` was handed when the player came back, and it decodes to
34 actors with three gone, six conversations — entity 9 stopped at pc 7 with
the retry flag set, which is exactly where the first conversation recording
left it — and **396 object records ending on the last byte of the stream**.
A second, from level 4, decodes the same way and exercises the three-byte
`0xf4` form seven times. `tools/levelstate.py` holds all three and reports
3 of 3.

That last number is the one that mattered. A lockstep reading out by one
record ends early or runs off the end, and the arm that writes nothing when
the state is below 2 was the part to distrust for exactly that reason — it
never fired in either stream.

**Now both routines are held to the game's own code**, run by
`tools/mipsrun.py`. `level_state_write` over the 21 snapshots of `GAME.EXE`,
and over 63 copies of them whose actors, conversations, object states, kinds,
types, places and the level's own 32 type rows' classes were scrambled from a
fixed seed, builds **84 of 84 streams, 71 718 of 71 718 bytes,** as the model
does -- every arm taken, the class-0x53 one that writes nothing 322 times
among them. And `apply_level_state`, handed those streams, the ones the
memory card's saves keep and the recorded one, over a fresh load of their
level (`mipsrun.level_cpu`), leaves RAM as the model's reader does in **90 of
90**, 51 812 bytes changed and every one the same. A stream a slot short is
the game's: its reader reads on into whatever follows, and so does the model.
`tools/levelstate.py --check`.

The same experiment left two things open, and both are settled now (§15, "On
the card"). It said **`inventory_a` did not appear in the save verbatim, so
the carried items had to be written in some other form. That was wrong**: both
inventory arrays are in the buffer byte for byte at `+0x5508`, which
`save_restore` copies straight back -- 534 566 of 534 566 bytes, run over the
game's own code. And `story_flags` could not be judged from this save, one
non-zero byte in sixty-four making a "match" a match of zeros; the same
check's twenty random buffers judge it, at `+0x8`. The save assembles in a
buffer at `0x801eb9c4` and opens with `SC`, the standard PlayStation save
header.

---

## 12. Every level carries its own code

`FDAT.T` entry `3n + 2` had been filed as "a small pointer block relocated to
`0x801e8xxx`". It is a **code overlay**: past the 32-pointer table the bytes
disassemble cleanly — `03e00008`, `27bdffc8`, prologues, the lot — and the
pointers land exactly on them. The base is `0x801e8308`: bytes at entry offset
132 turn up in a RAM snapshot at `0x801e838c`, and the first pointer
`0x801e83b0` then falls on the prologue at entry offset 168.

Each level has **16 entry points and about 1000 instructions**, and they call
straight into the game's own routines. Across all 28 levels:

| Called | Times |
| --- | --- |
| `announce` | 190 |
| `has_item` | 34 |
| `take_item` | 16 |
| `give_item` | 3 |
| `object_table` referenced | 36 |

**So "which NPC wants which item" was never in a table.** It is per-level native
code, which is why it turned up in neither the entity scripts, nor the menu, nor
the object fields. Reader: `tools/overlay.py`.

What the game asks of the player, read straight off the disc:

| Level | Wants | Takes | Gives |
| --- | --- | --- | --- |
| 0 | 100, 130, 131, 132, 133, 2 | 130, 131, 132, 2 | |
| 1 | | 127 | |
| 2 | 75 | | |
| 3 | 124 | | |
| 4 | 132 | 123 | |
| 5 | 102 | 102 | |
| 6 | 131 | | |
| 7 | | 133 | |
| 8 | 125, 133, 16 | | |
| 9 | 125 | | |
| 17 | 56 | 56 | **57** |
| 20 | 125 | 125, 126 | **16** |
| 23 | | 134 | |
| 27 | 16 | 16 | **17** |

Three of those are trades — level 17 takes item 56 and hands back 57, level 27
takes 16 and hands back 17 — and level 20 both grants 16 and consumes 125 and
126. That is a quest chain, legible without playing a minute of the game.

The item ids are the inventory's own, 0..149; **which item each number is has
not been established**, and pairing them with names is the obvious next job.

### The overlays query objects, they do not place them

The 36 references to `object_table` looked at first like a level placing its own
objects. Counted properly — with stack saves excluded, which is what made the
first count misleading — they are overwhelmingly **reads**: `+0x02` 28 times,
`+0x06` (the type id) 30, `+0x3c` 27, against a handful of writes scattered over
nine fields. And 27 of those accesses sit around one call.

That call is `find_object` at `0x80045c7c`. It takes a starting index in `$a0`,
**bounds it at `0x18c` = 396**, forms `object_table + a0 * 0x44` and scans from
there within limits passed in the other arguments. Its other callers are the
`use_item` branches that ask what the player is facing. So it is a spatial
lookup, and the overlays use it to *find* objects and react to them.

The overlays do also *create* objects, through the stub at `0x8005db30` that
saves its arguments and falls into `spawn_object` — but only **44 times across
the whole game**, and 28 of those are one identical call per level at the head
of its code. That leaves about sixteen level-specific spawns, which is nowhere
near the 346 objects level 0 carries. They are special cases, not the furniture.

Two things follow. The 396-record array size is confirmed from a second,
independent place — the game's own bound check — and the record layout from a
third: `0x800448b8` initialises a record by writing `0x1000` to `+0x2c`, `+0x2e`
and `+0x30`, zeroing `+0x24`, `+0x26`, `+0x28`, and setting `+4` and `+5` to
`0xff`, exactly the scale, rotation and marker fields §5 describes.

And **object placement is still not found**: every hypothesis is eliminated,
the overlays included.

### What a level looks like is not fixed

Reported from play, and it constrains any answer: an NPC can stand in one place
on one visit and elsewhere, or nowhere, on the next. A button can be plugged in
the wall, and after doing something else and re-entering, the plug is out and
lying on the floor beside it.

So the object set is not a static list that gets loaded — it is derived, from
whatever the player has done. That is consistent with everything found so far:
`level_state` is proven save data recording exactly this kind of change (§11),
`apply_level_state` applies it, and the overlays query the result. Whatever
builds the base set has to be looked for as a *function of state*, not as a
table sitting on the disc, which is probably why looking for a table has failed
five times.

---

## 13. Item ids resolve to text

**Item `n`'s description is `ITEM.T[390 + n]`**, its icon `ITEM.T[540 + n]`.

The formula is at `0x80025044`, which adds `0x186`, `0x21c` or `0x2b2` to an
index and loads archive 6. What makes it a fact rather than a guess is that both
ends were already known: item 104 is the Earth Herb, established by watching the
inventory slot change on a pickup, and `ITEM.T[494]` reads *"Recovery Item. This
herb will heal the wounded body."* Item 105 is the Antidote, and `ITEM.T[495]`
is the medicinal herb that removes poison. Three parallel tables of 150 line up
exactly with the inventory's own 0..149.

Reader: `tools/itemtext.py`, and `itemtext.py <n> png` writes the image out to
be read by eye.

This puts words on the quest chain in §12. Every item the level code names,
decoded (a few glyphs still missing, marked `?`):

| Item | What it is |
| --- | --- |
| 16 | *Vallad made this sword with the light magic. The famous holy sword…* |
| 17 | *Vallad made this sword. The spirit of King Alfred added more light…* |
| 56, 57 | *Orlandin made this guard for himself* — the shield, twice over |
| 100 | *the message written by Leon when he realised it would cost him his life* |
| 102 | *the key to the switches found in the maze forest of Varde* |
| 125 | *The holy sword of your father, it was broken years ago* |
| 126 | *Orlandin trapped the fairies sent by the gods to spy on him* |
| **130, 131, 132** | *one of the three seals of Ichrius* — one line each |
| 133 | *This key has three essential parts: the Eye, Wing and Crown of Ichrius* |
| 134 | *The Key for the Door… will unlock the doors which lead to Verdite* |

Which makes the whole spine legible without playing. Level 0 asks for **130,
131 and 132 — the three seals — four times each, and takes all three**: that is
the gate the game is built around. Level 20 takes the broken sword 125 and the
trapped fairies 126 and hands back 16; level 27 takes 16 and hands back 17. A
reforging, twice.

**The font was the unfinished part, and it is now largely done.** These 131
images were never in the corpus the proportional font was grown on. Nine images
read by a human seeded **78 glyphs** — 206 shapes to 284 — and the corpus went
from unreadable to **91 % dictionary words**. `out/propfont_items.pkl` holds the
font; `out/items.txt` holds all 131 descriptions.

The `I`/`l` ambiguity §3 describes is handled the same way here, by dictionary
rather than by font: `itemtext.fix_il` turns *ltem* into *Item* and *lchrius*
into *Ichrius*.

What still falls out is thin: `R` in *Recovery*, an `S` in a kerned *Sword*, a
`t` in *Effect*, and the pair in *Key*. Automatic growing adds nothing —
`propocr.learn` returns zero new glyphs against this corpus — so those want the
same treatment if anyone wants them: one more line read by eye.

---

## 14. How a level changes between visits

Reported from play: an NPC stands somewhere on one visit and elsewhere, or
nowhere, on the next; a plug sits in a wall, and after doing something else and
coming back, the plug is out and lying on the floor beside the opened button.
Here is the machinery.

`apply_level_state` opens by fetching `level_state` for the level being loaded
and, if there is any, **interpreting it as a byte stream**. It is a second
bytecode, built exactly like the entity one: fetch a byte, and anything from
`0xf0` up dispatches through a 16-entry jump table — this one at `0x80013640`.

The stream has three sections, each ending in `0xff`:

| Section | Shape | What it sets |
| --- | --- | --- |
| 1 | `(index, value)` pairs | byte `+9` of a 0x88-stride table at `0x80185da8` |
| 2 | `(index, pc, flag)` triples | an entity's script program counter at `+0x10` and flag at `+0x13` — so entities resume mid-script |
| 3 | one opcode per object slot, 396 of them | the objects |

The third section is the interesting one. It walks the object array slot by
slot — `$s1 += 0x44`, `$s6 += 1`, `while $s6 < 0x18c` — and each opcode says
what becomes of that slot:

| Opcode | Effect |
| --- | --- |
| `0xf0`–`0xf3` | **create an object**: allocate the record through `0x800448b8`, write `0x60`/`0x61`/`0x62`/`0x70` to `+0x04`, then take the type id and the rest from the stream -- a position and an angle, a position, a position and a byte, or only the state (§11) |
| `0xf4` | two bytes into `+0x38`, `+0x39` |
| `0xf5`, `0xfd` | one byte into `+0x39` / `+0x38` |
| `0xff` | **empty the slot** — type id becomes `0xffff` |
| anything else | leave the slot alone |

### Verified against a picked-up herb

The controlled experiment from §11 answers this too. Save, pick up one Earth
Herb, save again:

| | before | after |
| --- | --- | --- |
| `0xff` (empty-slot) opcodes in the stream | 49 | **50** |
| live objects in the table | 346 | **345** |

Exactly one slot emptied, exactly one object gone. Picking something up appends
its slot to this stream, and that is what gets saved.

**So the stream is an override, not the placement.** Level 4 in one snapshot has
200 objects and no `level_state` entry at all, and level 0's stream creates
nothing — it only empties. The base set still comes from somewhere unfound. But
the *changes* the player sees between visits are all here: `0xff` removes what
was taken, `0xf0`–`0xf3` put things where they were not before, and section 2
restarts an entity's script wherever it left off — which is an NPC standing
somewhere else.

### Which models are in memory

`model_table` (`0x801a92b0`, a word a model) names three kinds that are not
always there: a creature's (`0x80 + n`, `MO.T` entry n), an object's (`0x100 +
type` below 300, `MO.T` entry `0x80 + type`) and the level's own (`0x22c + 32
block + n`, `MOF.T` entry `32 block + n`). `render_walk` marks the model of
everything the view has -- before it asks for the model, so what cannot be
drawn yet is marked too -- and after its creatures and after its objects
gives the marks to **`models_keep`** (`0x800409c8`: `(0, 0, 0x80, 0x80)`, `(0,
0x80, 0x100, 0x118)`, `(1, 32 block, 32 block + 0x22c, 0x20)`; types 280 to
299 are asked by no call, and the one of them with a model, 281, is placed
nowhere):

```
marked, no block        0x80040830: a block of the entry's size (the
                        allocator below, over 0x4d800 bytes at 0x800c8954),
                        its state 3, the read queued; no room, nothing
marked, state 1         2: wanted again
not marked, not 3       1: let go -- the block may be taken by another
```

The read's callback (`0x80040658`) makes the model ready and its block 2.
**`model_ptr`** (`0x800405e8`) answers a model from `0x68` up only while its
block is 1 or 2, and what has no answer is not drawn: a thing first seen is
missing until its model has come, a creature with none has no vertex to fire
from (`actor_vertex_point`'s own arm), and an object not drawn has its +3 bit
`0x80` off. A level left lets its 32 go (`0x800290d8`, `level_load`), and a
film lets everything go and takes 0x10000, 0x10000 and 0x3c00 bytes of the
same heap for itself (`str_play`; `model_table[0x629..0x62b]`). Where the
screen is black -- a game begun, a level entered anew, a warp -- `res_wait`
stands between the first frame and the fade back, so all in view is there;
walking from level to level it is not waited for.

**In the port** `godot/models.gd` keeps the heap and the table by `heap.gd`
and says which models the game would have (`here`); the pictures are Godot's
own. `tools/models.py` runs the game's `models_keep` as render_walk calls it,
its heap, compaction and queue its own, over marks that come and go: 200 of
200 runs, every block's place, state, size and owner after every frame.

### Where the streams live: the game's own allocator

`level_state` is not a packed run of streams but a **heap**, the same block
allocator the game uses elsewhere (`str_play`, `0x80040830`). A block is a
0xc-byte header -- `+0` the state (0 free, 1 to be given back, 2 in use, 3
being loaded into; 0xff the end), `+4` the bytes after the header, `+8` its
**owner**, the word that holds the block's address -- and its bytes:

* `sub_8001937c(heap, size)` makes one free block of `size - 0x10` and puts
  0xff in the last word; `reset_story_flags` does it to `level_state`
  (0x5000), zeroed first, and fills the index with 0xffff.
* `sub_8001939c(heap, size, owner)` takes a block: the **first free block big
  enough** (`sub_800190a8`'s first walk); else the first run of blocks to be
  given back whose span less a header is big enough, each given back
  (`sub_80019088`: free, the owner's word and the owner zeroed) and the run
  made one (`sub_80019004`); else after **compaction** (`sub_80019294`:
  waits for any block being loaded into, gives back those to be given back,
  moves every block in use down over the free ones in order -- telling its
  owner where -- and leaves one free block at the end), the same search
  again. What is left of a block is a free block of its own only when it is
  **0x80c or more**, else the block takes it all. The block's state 2, its
  owner, and the owner given `block + 0xc`.
* `sub_80019454(p)` gives the block at `p - 0xc` back.

`level_state_write`, once the stream is built on its stack: the 32 offsets
unpacked into pointers on its stack (`level_state_unpack`, 0xffff null), each
owner in use moved onto them (`level_state_rebase_up`, states 1..3: owner +=
the pointers' address), the level's old block given back, a block of the
stream's length rounded up to a word taken with the level's pointer as its
owner, the stream copied in **a word at a time** -- the last word's spare
bytes are whatever the stack held past the stream -- and only if a block was
found the pointers packed back (`level_state_pack`) and the owners moved off
them (`level_state_rebase_down`). **So a block's owner in a save is 4 × its
level**, and the index the offset of its bytes. Two leftovers of the
machinery are kept in a save as they fall: where compaction moved a block
away, its old header's owner still holds the stack address it had while
rebased; and a heap with no room at all, compacted, loses its end (the free
block written over the 0xff), after which the game walks on for ever.

**In the port** `godot/heap.gd` is the allocator over a window of RAM and
`godot/levelstate.gd` keeps `level_state` and its index in this layout (`mem`),
written with `store` as each level is left -- in the game's order, as the next
level asks for its own stream -- so the save's area and index are the game's.
**Checked against the game's own** (`tools/against.py`): `sub_8001939c` 420 of
420 over strewn heaps (free, in use, to be given back, a first block sized
about the split, too full), `sub_80019454` 210 of 210, `level_state_write` 252
of 252 over every snapshot's actors, conversations and objects into its
`level_state` as it is, as reset, strewn with streams, and so full that only
compaction makes room -- every byte of `level_state` and its index, the stream
too (the port's `encode` over the same RAM).

---

## 15. The save format, field by field

Two routines face each other and check each other: `save_serialise`
(`0x8005f7bc`, 98 writes into a buffer and no reads) and `save_restore`
(`0x8005ffd0`, which reads the same offsets back into the same globals).
Extracting both and keeping only what they agree on yields **57 fields** — the
agreement is the verification, since an error either way would not line up.

`data/savemap.json` holds them; `tools/savemap.py` prints the layout or reads
the fields out of a snapshot. The first few:

| Save offset | Global |
| --- | --- |
| `+0x56b0` | `player_exp` |
| `+0x56b4` | `player_exp_next` |
| `+0x56b8` | `player_gold` |
| `+0x56c2` | `player_hp_max` |
| `+0x56c4` | `player_hp` |
| `+0x56c6` | `player_mp_max` |
| `+0x56c8` | `player_mp` |
| `+0x5706` | `player_level` |

This settles a loose end from §11, where the player's stats could not be found
in the save as a verbatim copy of the RAM block: they are written **field by
field** at fixed offsets, not copied, which is why searching for the block found
nothing.

It is also worth more than a list of offsets. It answers *which* of the many
unnamed words around the player block are real state — roughly forty of them,
at `0x801b2508`–`0x801b2530`, `0x801b255c`–`0x801b2578` and
`0x801b25ab`–`0x801b25e4`. Anything the game bothers to persist is state;
anything it does not is scratch, and need not be chased.

### On the card: three blocks, and the buffer verbatim

The card layout was "a separate question" here, on the reasoning that a card
block is 8192 bytes and this buffer far larger, so the card must hold a
subset or a packing of it. **It holds neither: a save is three blocks, and the
buffer is in them byte for byte.** `0x8002860c`, which the load screen calls
with the slot picked, opens `bu00:BASLUS-00255` plus the slot's digit
(`0x80011758`, `0x80081818`, `slot + 0x30`), reads **0x6000 bytes**, and
believes them only if `0x80028c74` -- the sum of the 0x5c00 bytes from
`+0x400` -- equals the word at `+0x200`; then `save_restore` is handed
`+0x400`. The writer, `0x80028750`, zeroes the 0x6000 bytes, serialises into
`+0x400`, sums, and lays a 0x280-byte header over the front:

| File offset | What |
| --- | --- |
| `+0x000` | `SC`, `0x13` (an icon of three frames), 3 (blocks), the title in Shift-JIS -- `KING'S FIELD 2-3 EXP 11 LV 1`, the slot, experience and level put in by `0x80028b70` -- then the icon's palette and frames, stored out of VRAM |
| `+0x200` | the sum |
| `+0x204` | the rest of the writer's stack, up to `+0x280`: whatever was there, which nothing reads back (below, "Writing the file") |
| `+0x400` | the buffer `save_serialise` fills, 0x5ace bytes of it used |

and `save_restore` is 57 fields one at a time and ten blocks copied whole:

| Buffer offset | Bytes | Into |
| --- | --- | --- |
| `+0x0` | 5 | `current_level_block`; its **first** byte is then copied to `current_level` and `0x8018fada`, and is the level loaded |
| `+0x8` | 0x100 | `story_flags` |
| `+0x108` | 0x5000 | `level_state` |
| `+0x5108` | 0x40 | `level_state_index` |
| `+0x5148` | 0x3c0 | `seq_state` (`0x80198588`), the talkers' lines heard, which `build_seq_index` fills at boot (below) |
| `+0x5508` | 0x12c | `inventory_a` and `inventory_b`, 150 counts each |
| `+0x5634` | 0x60 | **byte 0 of each of `spell_table`'s 96 records**, 24 bytes apart |
| `+0x5694` | 0x89 | the player: position, pitch and facing, minutes, experience, gold, HP, MP, the stat and the skills, the timers, the level, what is worn and wielded, the spells in hand, the panel's styles -- the fields above |
| `+0x571e` | 0x280 | `0x801b56cc`, **`map_mark_seen`'s bits**: 20 bytes for each of 32 maps, one bit for each of the 160 rectangles of `level_map_rects` |
| `+0x599e` | 0x96 | `0x80081780`, 150 bytes, one an item id, initialised in `GAME.EXE` |
| `+0x5a34` | 0x96 | `0x80080718`, 150 more, the same |
| `+0x5aca` | 4 | `0x8009c22c`, `$gp + 0x18`: **where the four lists' cursors were left** -- use item, use magic, store, take out, a byte each. Each of those menus hands its byte to `list_place` and writes the list's place back into it every frame after `ui_menu_chrome` (`menu_use_item` `0x8001aafc`/`0x8001ac2c`, `menu_use_magic` `0x8001c62c`, `menu_store` `0x8001e084`, `menu_take_out` `0x8001e354`); 0 in `GAME.EXE`. The walk misses them: only `$gp` reaches them |

**Checked** both ways round by running the game's own code over a
snapshot's RAM (`tools/mipsrun.py`). `save_restore` handed the three saves on
the emulator's card and twenty buffers of random bytes -- in which a field put
at the wrong offset cannot hide behind a zero -- writes **534 566 of 534 566**
bytes exactly where and as the table says, and nothing else; `save_serialise`
over the 21 snapshots of `GAME.EXE` builds **494 592 of 494 592** bytes as the
table builds them from the same RAM. And all three saves on the card carry the
game's checksum. `tools/memcard.py` holds the table, reads the card and runs
both checks.

**The port writes it the same way.** `godot/card.gd` `serialise` is
`save_serialise` field by field. It is checked against the game's own over every
snapshot's RAM, with its fields strewn now and then, every byte of the 0x5c00
(`tools/against.py`). `gathered` reads the port's state into those fields:
* the level block, the flags and the level states, flushed into the game's own
  heap;
* `seq_state`, the map's bits and the two tables;
* the minutes (`vblank_tick`'s, a minute every 3600 vertical blanks);
* the panel's styles and volumes, the control scheme, the lists' cursors;
* the player's own fields (`player.gd` `save_fields`, `take_save` the other way
  round).

What the port does not read -- `0x801b25fc`, `0x801b2616`, `0x801b2522`,
`0x801b2514`, `0x801b24f1`, `objects_forced_present` -- it keeps as the last save
read had them.

The self-test reads each save on the emulator's card into the port and writes it
again; the buffer comes out byte for byte the game's. So do eight copies of each
with half their fields strewn, since the cards' saves hold zeroes where a field
dropped or swapped would hide (the light timers, the poison, the view's roll).
Those copies are what showed the view's own roll, `0x801b2614`, going unread:
`sub_80028e9c` copies it into `view_angles` and leaves it as it came.

### Writing the file: `save_write_slot`

`save_write_slot(slot)` (`0x80028750`) chooses the file, builds it, and
writes it:

1. **The slot.** `sub_800281c4` lists the card: it sums the sizes of all its
   files and files the `BASLUS-00255` ones by their digit (`atoi` of the one
   character). If the slot's own file is there, it is written over. If not, and
   the files take more than `0x18000` bytes -- three blocks not left -- the
   answer is **2, the card full**. Otherwise the slot becomes **the first number
   from 1 that no file has**: `menu_save`'s "new" row passes `0xff`, and this is
   where a new save gets its number.
2. **The header**, on the writer's stack, 0x280 bytes:
   * `SC`, `0x13`, 3;
   * the title copied from `0x80081828` into `+4`, 62 bytes and its NUL;
   * `sub_80028b70`'s numbers in the title, each a full-width digit `0x82,
     0x4f + d`: the slot at character 15; the experience, a signed word, right
     to left from character 25, as many digits as it has and six at most; the
     level the same from character 30, two at most;
   * the slot's icon, read by `StoreImage` out of VRAM: the palette row at
     `(0x50, 0x1ec + slot)`, and three 16x16 frames at x `0x324`, `0x328` and
     `0x32c`, y `0x120 + 16 * slot`.

   **The icons are FDAT.T entry 96's**, the resident textures that game start
   sends into VRAM. Its block at `(0x300, 0x100)`, 56 halfwords wide and 211
   rows, holds a different icon for each of the slots 0..5, and the palettes
   go with them. All five saves on the emulator's card carry exactly those, and
   19 of the 20 snapshots hold them.

   The rest of the header the routine never writes, so it is the stack's: the
   title's last byte, the 28 after it (`+0x43..+0x5f`, different in every
   save) and everything after the sum (`+0x204..+0x27f`). Nothing reads them
   back.
3. **The file.** The 0x6000-byte buffer is zeroed, `save_serialise` writes
   into `+0x400`, `save_checksum` of that goes into the header's `+0x200`, and
   the header is copied over the front.
4. **The write.** A new file is opened with `O_CREAT` and three blocks
   (`0x30200`) and closed. Then the file is opened to write its 0x6000 bytes,
   opened again to read them back, and their sum is held to the one written.
   Each failure tries again, three times more. The answer is 0, and the slot
   goes into `gp + 0xac`, which nothing in GAME.EXE reads; 1 if no try took.

On the card the BIOS lays a new file in the **first free directory frames in
order**: `0x51` with the size and the name, `0x52` down the middle, `0x53`
with no next block (`0xffff`), each frame's last byte the XOR of the others.
The emulator's card is five saves laid that way, one after another.

**In the port** (`godot/card.gd`):
* `header` and `file` build the file as above. The title and the icons come
  from the user's own disc, which `tools/memcard.py` `export_head` reads into
  `savehead.bin` at build time; the stack's bytes are zeroes.
* `write_card` chooses the slot as `save_write_slot` does, and `put_file` is
  the BIOS's layout.
* `write_slot` writes the port's **own card**, `user://card1.mcd`. The first
  time, it starts from a copy of the emulator's first card, or from a blank one
  (`blank`, as the BIOS formats one). The emulator's card is never written.
* `card_paths` is that card once it exists, the emulator's first until then:
  the one card the game sees as `bu00`.

Checked:
* each save on the emulator's cards, read into the port, comes out as the
  card's file, header and all, but for the stack's bytes;
* the emulator's full card, its files put on a blank card in order, comes out
  as the card, every byte;
* `blank` comes out as the emulator's empty card;
* new saves take slots 1 and 2 and the first free frames, and an existing slot
  is written over in its own frames;
* on the full card a new save is 2, and slot 3 is written over with the other
  files left as they were.

### The talkers' lines heard: `seq_state`

The save's `+0x5148` is a byte for each line of each talker, which status/records'
CONVERSATION pages through (`text_pager`, `text_fetch_page`). Three tables lie
one after another:

* **`seq_index`** (`0x801983a8`, 0xc0 bytes) is block 8 of FDAT entry 97 as the
  disc has it (21 of 21 snapshots): records of four bytes -- the talker, the
  count of its lines, a halfword -- an id of 0xff the end; 39 on the disc.
* **`build_seq_index`** (`0x80060800`), in game_main's chain after
  `reset_story_flags` and again in player_controller's new character, makes
  of it **the table** at `0x80198468`: up to 0x30 records of six bytes, the
  talker, -, the halfword, and where its lines begin in `seq_state`; each
  record's count of lines **and one more** set to 0xff, one run after
  another from `seq_state`'s first byte (871 of the 960 on the disc; what lies
  past them is left); 0xff after the last record; then
  `seq_lookup(0x20, 0..3)`.
* **`seq_lookup(id, line)`** (`0x800608ec`) folds a few talkers onto
  another's lines -- 1 and 2 are 1, 7 and 0x25 are 7, 0xf and 0x24 are 0xf,
  0x20, 0x21 and 0x22 are 0x20 -- and for the first record with that id sets
  the line to **3** and every line before it still 0xff to **0**.
  `script_interpreter` calls it at every line of a talker whose kind (the
  entity's `+0`) is not 0x2b, before `render_frame` and `load_entry`; the
  shrines' entry 7 for two lines of their talkers.

**In the port** `godot/seq.gd` keeps the three as one run in this layout,
built at a new game and at a new character, put back from a save, and marked
by the conversations (`talk.gd`) and the shrines (`loot.gd`). **Checked
against the game's own** (`tools/against.py`): `build_seq_index` 420 of 420
cases over the disc's index and strewn ones, `seq_lookup` 840 of 840 over the
disc's table and strewn ones, every byte of the table and `seq_state`.

**What CONVERSATION reads of them.** A talker's run ends at its first 0xff:
lines are heard in order, so the run is the lines heard so far. Four walkers
over the table:

* **`records_talkers`** (`0x80060b0c`), how many talkers the pages have: the
  records up to the id 0xff whose run begins in `seq_state` (`+4` not
  0xffff) and whose first byte is not 0xff. It then looks, from the second
  byte, for one with bits 1 and 2 -- and always finds one, since the run's
  0xff has both: a talker with a first line heard counts.
* **`records_talker(k)`** (`0x80060c54`), the k-th such talker's id, or
  0xff.
* **`seq_record_of(id)`** (`0x80060cd0`), the first record with that id.
* **`records_line(k, j)`** (`0x80060a10`): for the k-th talker's line j, its
  `STALK.T` entry -- the record's `+2` plus the line's place in the run --
  when the line's byte has bits 1 and 2; 0xfffd when it has not (passed
  over, 0); 0xffff past the run; 0xfffe with no record.

`text_fetch_page` (talker, k, list) reads `STALK.T` `0x348` + the talker --
the talker's own page -- into VRAM, then lists every j up to 0xff that
gives an entry, stopping at the first 0xffff, and answers how many.
**Checked against the game's own** (`tools/against.py`, over tables strewn
as `build_seq_index` lays them): 420 of 420 each, `records_line` 840 of
840, and the list `text_fetch_page` writes 420 of 420 -- `godot/seq.gd`
`talkers`, `talker`, `record_of`, `line_entry`, `heard_lines` (which, past
the game, stop at the end of the port's run rather than read on).

### CONVERSATION

`menu_records`' second line runs **`text_pager`** (`0x8001d944`). With no
talker in the records it draws `records_frame(-1)` -- the frame and the
legend alone -- three frames and waits for any button, `ui_sound(0xe)`.
Else it lists the talkers (`records_talker` over `records_talkers`),
fetches the first's page and draws its first line, then reads a pad word
at a time: the cancel ends it (`ui_sound(0xe)`); UP and DOWN go through the
talker's lines, LEFT and RIGHT through the talkers, each sounding
`ui_sound(0xc)` -- at the ends too, where nothing moves -- and a new talker
fetched afresh from its first line. **`text_fetch_page`** reads `STALK.T`
`0x348` + the talker, its **portrait** (an 8-bit picture 64 by 48 at VRAM
(960, 464), its 256 colours at (0, 510)), and lists the lines;
**`text_draw_page`** (k, the line) clears (960, 256) 0x40 words by 0xc8 and
loads `STALK.T` `records_line(k, line)` there -- **the line itself, a
small-face paragraph** -- unless that is over 0xf000. Two frames a word of
**`records_frame`** (`0x80023ce8`): `ui_frame(0x1f, 0x20, 0x102, 0xb0)`;
buttons 8 and 9 with "talk" (`0x8009c2a0`) and "character" (`0x80011350`),
shadowed, and the cancel with "return"; then, for a talker, the line's page
-- 0xf8 by 0xc8 at (0x2c, 0x24) from UV (0, 0), page 0x1f, CLUT 0x7806, in
the text's colour (`ui_prim_begin`'s), depth 0x1e -- its shadow a pixel down
and right in grey 0x10 at 0x1f when the boxes are clear (`0x801b25e4` 1),
the portrait 0x40 by 0x2f at (0x28, 0x98) from UV (0, 0xd0) of page 0xbf
(`GetTPage(1, 1, 0x3c0, 0x100)`), CLUT 0x7f80, grey 0x60, and the talker's
name (twelve bytes a talker from `0x80011110`: "christy", "lyn", ...) at
(0x6b, 0x9a). **Against the game's own** (`tools/records.py`, over menu1,
tables strewn as `seq_lookup` leaves them, the disc's reads stood in for):
40 of 40 frames primitive for primitive with the `STALK.T` entries read on
the way, 100 of 100 runs on scripted words -- the words taken, the sounds,
the entries read in order. **In the port** `menu.gd records_open`,
`records_press`, `records_frame`; the pages are `stalk/<entry>.png` and the
portraits `stalk/face<id>.png` (`records.py --export`, off the reader's
disc). `text_fetch_page` and `text_draw_page` were in `data/engine.json` as
the disc's and the picture's; what they choose -- the list, the entry -- is
the logic's, and they are out of it.

### A correction to the function boundaries

`load_level_payload` was the name given to a function that turns out to end at
`0x8005f7b8`, 220 instructions in — everything past that is the serialiser and
its inverse, which had been swept into the same "1263 instructions". What the
routine actually does is apply the `level_state` stream, so it is now
`apply_level_state`.

---

## 16. What loading a level actually does

`level_load` at `0x80018358`, 578 instructions, in order:

1. **Tear down.** One pass over the 199 entries of the `0x88` table at
   `0x80185da8` and one over all 396 object records, freeing the pointers at
   `+0x34` and `+0x40` through `0x80043894` and stamping each record dead.
2. **Clear the object array.** 396 records, `0xff` into `+0x04` of each.
3. **Read the level off the disc.** `read_archive_entry(4, level*3, …)` and
   `read_archive_entry(4, level*3 + 2, …)` into `fdat_load_buffer`
   (`0x801c17a4`) — archive 4 is FDAT. This is the reader the old "reads no
   archives" claim missed.
4. **Scatter it.** `block_copy` moves 16000 bytes of grid to `0x801d4464` and
   2048 bytes of tile shapes to `0x801e4464`, and the entity records to
   `entity_table`.
5. **Normalise the grid.** A pass over all 6400 cells, ten bytes apart, masking
   bytes `+2` and `+7` to their low two bits.
6. **Apply the saved state**, through `apply_level_state` (§14).

Step 5 settles something §4 had marked unverified: cell byte `+7` is an
orientation in 0..3, because the loader itself masks it to two bits. Byte `+2`
is the same field in the unused second layer.

**And the base object set is still not built by any of this.** Steps 1 and 2
empty the array; step 6 only overrides slots.

The four routines `level_load` calls without naming have since been read, and
none of them is the answer either — but all four are worth having:

| Routine | What it is |
| --- | --- |
| `grid_mark` `0x80033c4c` | world x,z and a radius into a range of cells, indexing the grid as `z*800 + x*10` with 80×80 bounds, adding 4n to each cell's +2 -- the occupancy count. 15 callers. It was named `grid_query_area` and read as "the terrain and collision lookup"; it looks nothing up (section 16, "read whole") |
| `free_object_resource` `0x80043894` | hands a record's `+0x10` to `heap_free` |
| `free_resource` `0x80019518` | the same for other pointers, 10 callers |
| `entity_table_init` `0x80053084` | 29 instructions over `entity_table`, called once |

### The object placement, found at last

Measured properly — with a control in the same run proving the breakpoints were
alive — a level crossing produced exactly three writers of an object's type id:

| `pc` | called from | What |
| --- | --- | --- |
| `0x80018698` | `level_load+0x2a4` | the teardown pass, stamping every slot dead |
| **`0x80044e10`** | **`level_load+0x458`** | **the fill** |
| `0x8005f560` | `apply_level_state+0x11c` | the saved-state override |

The middle one is `load_object_placement` at **`0x80044d9c`**. It walks the
object array and a source array together — `$s0 += 0x44` for the records,
`$s3 += 0x18` for the source — for `0x15d` slots, and for each one:

```
lhu $v1, -8($s3)          a u16 from the source
if it is 0xffff:  sh 0xff, +0x06     the slot stays empty
else:             sh $v1, +0x06      that is the object's type
                  sb 0xff, +0x04
```

So **the placement is an array of 24-byte records, one per slot, up to 350**,
and the type id is a `u16` inside each.

### The level payload is a chain of length-prefixed blocks

Which also explains why the placement was never found by searching. `level_load`
walks its buffer with `lw $v0, ($s2); $s2 += $v0 + 4` — every block is a `u32`
length followed by that many bytes — and hands them out in order: the grid, the
tile shapes, a 200-byte block, the entity records, one to `0x800530f8`, one to
`0x8019175c`, and then the seventh to `load_object_placement`.

Entry `3n + 0` is the first two links of that chain, which is why its header
reads as "`u32` 0x0000FA00, the size of the grid block" — that is the length
prefix, not a constant. Following the chain into entry `3n + 1` finds the rest:

```
3n+1  @0     len 12992   entities and their scripts
      @12996 len  3200
      @16200 len   768   -> 0x8019175c
      @16972 len  8400   <- 350 records of 24: THE PLACEMENT
      @25376 len  2048
      @27428 len   640
```

**8400 is 350 × 24** — the slot count and record size the code had already
given. Identical block sizes on every level.

### The placement record

| Offset | Meaning |
| --- | --- |
| +0 | flags; `0x02` on a placed object |
| +1 | cell Z |
| +2 | cell X |
| +4 | `u16` type id, `0xffff` for an empty slot |
| +6 | `u16` rotation, negated by the loader before it reaches the live record |
| +8 | `u16` fine **Z** inside the cell |
| +10 | `u16` fine **X** |
| +12 | **`s16` height above the terrain** |
| +16 | `u16` that becomes the object's `+0x38` — the sign text index |

**The two fine offsets are the other way round** from how this document and
`tools/placement.py` had them: +8 is the offset along Z and +10 along X.
Reading them the old way put 112 of level 0's 347 objects where the game has
them; swapping puts **345 of 347** there. A player found it by looking — a
healing herb sitting a little to one side — and every object whose offset is
not the middle of its cell was displaced the same way.

**Objects turn about three axes, not one.** The live record carries three
halfwords at `+0x24`, `+0x26` and `+0x28`, and nine of level 0's objects are
tilted about X and three about Z. The negated `u16` at +6 of the disc record
reproduces the live Y for 336 of 347, so the yaw is read. Bytes 18 to 20 of
the record scale by 64 into exactly the right angles for all nine tilted
objects **and into nonsense for the rest**, so that field is conditional -- and
the condition is now read: it is the class, `0x0d` or `0x40`
(`load_object_placement`, read whole, below). With it, all three angles come
off the disc for 347 of 347 objects on level 0 and 200 of 200 on level 4, and
`tools/level3d.py` no longer borrows them. A player found this one: a helmet
standing on end in the port and lying on its side in the game.

**And the three are composed `M = Ry . Rx . Rz`** — a vertex is turned about Z
first, then X, then Y. Read off `0x800166f4`:

```
temp = Rz(angle[+4])       0x80016680 fills the Z matrix
dest = Rx(angle[+0])       0x80016598 fills the X matrix
0x80074628(dest, temp)     stores through $a0:  dest = dest . temp
temp = Ry(angle[+2])       0x8001660c fills the Y matrix
0x80074734(temp, dest)     stores through $a1:  dest = temp . dest
```

Each helper is named by the cells it fills — the X one puts `0x1000` in
`[0][0]` and `cos, -sin, sin, cos` in the lower right — and the two multiplies
are told apart by which argument they store through, which is the only
difference between them. The angle triple is read at +0, +2 and +4 as X, Y and
Z, which is what the live record's `+0x24`, `+0x26` and `+0x28` hold.

The first version of this composed them in the opposite order and said in its
own comment that the order was a choice rather than a reading. It was wrong,
and a player comparing a helmet in the two windows could see it.

**The height is in the record after all.** This document and `BACKLOG.md` both
said it was not, and that an object simply stands on the terrain at
`-128 * cell[+6]`. It does not: the terrain is only where an object with
`h = 0` stands, and the live Y is

```
y = -128 * cell[+6] + s16(record[12])
```

which reproduces the live object table for **345 of level 0's 347 placed
objects**. The two it misses are both type 280, whose records are mostly `0xff`
filler and whose live Y is a round `-12800` -- class `0xe0`, a trigger, whose
arm subtracts the fine offsets back out. With that, 347 of 347.

That single field is what a chest is made of. A chest is not one object but
three placed in the same cell: the body (type 155, 640 tall) at `h = 0`, the
lid (type 154, 320 tall) at `h = -640` — one body-height up, Y pointing down —
and what is in it at `h = -256`. With every object put on the floor, which is
what `tools/level3d.py` did while this was thought not to exist, the lid is
drawn *inside* the body. A player looking at the port reported exactly that:
chests drawn open and closed at the same time.

**Withdrawn: "the lock plate (type 106)".** Type 106 is the herbal liquid, an
item, and it is the chest's contents: the lid (opcode 6) names its slot at
+0x3a and hides it on the first frame (`load_object_placement`, read whole,
below). The "lock plates lying in mid-air with no chest under them" a player
reported were chest contents the port drew and the game keeps hidden.

Checked against a RAM snapshot slot by slot: **350 of 350 type ids match**, and
the block places 347 objects where the snapshot holds 346 — the difference being
the herb the player had picked up. The four readable signs it gives for level 4
are the same four cells the live table gave.

Reader: `tools/placement.py`. **6942 objects across the 28 levels**, and
`tools/readables.py` with no arguments now reads what all **76** signs in the
game say, from the disc, with no emulator involved.

*(Six attempts failed to find this because all six searched for a table. It was
never findable that way: the placement has no signature, no fixed offset from
anything, and sits behind two length prefixes. What found it was asking the
running game who wrote a byte.)*

### `load_object_placement`, read whole

`load_object_placement` (`0x80044d9c`, 843 instructions) was named for two of
its stores and read for none of the rest, so the port borrowed four things from
a level-0 RAM snapshot: the angles, the scale, whether an object is drawn, and
-- through the grid -- the walls of every door. It is transcribed now, in
`tools/objload.py`, and none of the four is borrowed.

It walks the 350 placement records beside 350 `object_table` slots, skips a
type of `0xffff` (or `0x00ff`), and fills every record the same way first:

| Live | From |
| --- | --- |
| `+0x00` | the placement's byte 0 -- 2 on every one of the game's 4838 |
| `+0x03` | `type_row[+3]`, the flags |
| `+0x04` | `0xff`, until the class arm sets an opcode |
| `+0x0c` | `type_row[+8]`, or `type_row[+8] * p[+0x10] >> 7` on flag `0x10` |
| `+0x14`, `+0x1c` | `p[+2] << 11 + s16 p[+0xa]`, `p[+1] << 11 + s16 p[+8]` |
| `+0x18` | `s16 p[+0xc] - (layer height << 7)`, the upper layer unless `+0` is 1 |
| `+0x24..+0x28` | `0`, `-p[+6] & 0xfff`, `0` |
| `+0x2c..+0x30` | `0x1000` each, or **`p[+0x10] << 5` on flag `0x10`** |
| `+0x38..+0x3f` | `p[+0x10..+0x17]`, the parameter block, verbatim |
| `+0x40..+0x43` | **one word of `0xff`** -- `block_zero(r + 0x40, 0xff, 1)`, so `ff 00 00 00` |

*Withdrawn:* this table and `tools/objload.py` had `0xff` in all four bytes at
`+0x40`, and its records lacked what four arms put there: the doors that shove
(classes 1, 0x1b and 0) state 2, the halfword 999 at `+0x40` and their yaw at
`+0x42` (`.L15`, `0x800451a8`); the lake's stamps (0x5f) state 1 (`.L64`);
the triggers (0xe0) their size at `+0x40..+0x42` -- cells across and along
from the near corner and 128ths up from the floor, or `0x7f` each for a fine
x of `0xff` (`0x800456b0`); and the fountains (0x16, 0x12) and the zones (0x1f)
the frame count the loader read (`vblank_count`, in `$fp`), plus 30 and plus
six times `+0x3e`. Nothing the port reads took the wrong value: the traps'
`+0x42` and `+0x43` are set by their own arm, and the doors, the lake and the
zones are run from their own rows. **Checked** (`tools/objload.py --table`):
`Load.table`, every byte of every level's 396 slots, against the game's own
`load_object_placement` run by `tools/mipsrun.py` with the snapshot's frame
count -- **753 984 of 753 984**.

and then switches on `type_row[+0]` through 256 arms at `0x80011c54`. Most
arms only store an opcode, and for most classes the opcode *is* the class. What
the others do is the part the port needed:

* **The angles.** Classes `0x0d`, and `0x40` unless `type_row[+1]` is `0x20`,
  set each of the three angles from `p[+0x12..+0x14] << 6`, leaving any byte of
  `0xff` alone. That is the condition the placement record section above was
  missing.
* **The doors are drawn by the grid.** Classes `0x03`, `0x04`, `0x05`, `0x54`
  and `0x57` zero the scale -- the model is never drawn -- and write the door
  into `level_grid` instead: `stamp_table` (`0x800443c8`) walks 10-byte entries
  in GAME.EXE at `0x8008288c..0x8008297c`, turning each cell offset by the
  object's angle through `game_cos` and `game_sin`, and writes shapes and tiles;
  `stamp_rect` (`0x800445b8`) copies a rectangle of layer-1 cells from
  elsewhere on the grid, turned by a quarter of the angle. The rooms of a level
  that the game never lets you into are the rectangles it copies from.
* **Some arms hide the object** by zeroing its `+0`, which `render_walk` ANDs
  with the cell's view byte: classes `0x0b`, `0x14`, `0x15`, `0x1f`, `0x59`,
  `0x5f`, `0xe0` to `0xe4`, `0xe6`, `0xe7` and `0xea`. Type 299, the readable
  marker, is class `0x14` -- which is why the game never drew it, and why
  `NOT_DRAWN` was right without anyone knowing the reason.
* **Some take themselves away**: `object_set_present(r, 0, type_row[+0x17])`
  in class `0x07` when `type_row[+0xc]` is set and in `0x51`/`0x52` when their
  byte in the block is.
* **Class `0xe0` is a trigger**, and stands at its cell's corner: the fine
  offsets are subtracted back out. That is the two type-280 objects this
  document said "something else positions".
* **200 classes go to the level's own code**, `level_hooks + 0x20`. On level 0
  that is two objects and on level 4 three.

Two more routines in the same neighbourhood were misnamed and are renamed:
`grid_query_area` (`0x80033c4c`) queries nothing -- it is **`grid_mark`**, which
adds 4 to byte `+2` of every cell within `r + 0x800` of a point. Byte `+2` is
the lower layer's rotation in its two low bits and this count above them. Every
object with a `type_row[+4]` marks its cells at load, the player marks its own
with `r = 800`, and creatures mark and unmark as they move. And
`object_flags_for_draw` is **`view_bits_at`**: it reads a 25x25 table of cells
round the camera (`view_table`, `0x801aec84`), whose bytes in every snapshot
are 0, 8, 26 or 30 -- bit 2 is what a placed record's `+0` selects.

**The first frame does more.** Opcode 9 (`0x80048c34`, 18 instructions)
runs once: it takes a slot number from the `u16` at `+0x3a`, zeroes that
object's `+0` and `+0x38`, and sets its own opcode to `0xff`. Every class-9
record in every snapshot is `0xff`, and the objects they name are items, which
from the first frame on are not drawn.

**And a chest hides what is in it.** Opcodes 6 (a lid, 178 in the game) and 7
(the big chest, 37) share a path at `0x80048b38` for a chest whose state is 0
and whose lock byte is not `0xfe` -- one not yet opened: `object_mode`
(`0x80044900`) in mode 0 takes away the slot `+0x3a` names -- `+0` and the
class's state byte zeroed -- mode 3 zeroes its `+0xe`, and the chest's own
state becomes 1. On level 0 that is eleven lids and two big chests, and what
they hide is herbal liquid, a shield, boots, a sword, a key, a gold coin, a
moon stone, a truth glass, a crystal flask and a triple fang.

**Checked** against all 13 snapshots with a level in them, twelve of level 0
and one of level 4:

    angles    4344 of 4352   the 8 are a door and chest lids, opened in play
    scale     4352 of 4352
    position  4352 of 4352
    opcode    4226 of 4226   the hook's objects and the runtime arms left out
    byte +0   4165 of 4226   the 61 are five objects on level 0, the same
                              in every snapshot: three items two cells from
                              where a new game starts, which the player took,
                              by all appearances, and two class-9 objects.
                              This read "18 on level 0 and 1 on level 4, taken
                              in play" until the chests' first frame was read:
                              thirteen of those and the one on level 4 were
                              chest contents
    the grid  exact on 7 of 13, outside the occupancy count; the other six
              are the ones where a door or chest had been opened

And the grid is the part that changes the port most: **every level but 0 was
built with no doors in it**, because the only grid with the stamps was a dump
of level 0. From the disc it differs from the live grid by 32 to 72 bytes;
from the loader, by none.

**And against the game's own loader, on every level.** `tools/mipsrun.py
level_cpu` puts a level into a snapshot's RAM as `level_load` would -- its
grid at `0x801d4464`, its 32 type rows at `0x8019175c`, its overlay at
`0x801e8308`, entry `3n + 1` where `level_load` reads it (`0x801c17a4`) --
and runs `load_object_placement` itself over the placement block. Over all
28 levels: **4838 of 4838** records are the model's, type, opcode, `+0`,
`+1`, `+3`, place, angles, scale, `+0xc` and `+0x38..+0x3f` -- two of them
through the level's own hook (entry 8, `level_hooks + 0x20`), which is `jr
$ra` on 26 levels and gives a class-`0xa6` record on level 2 (its lake's
switch) the opcode `0xa6`, state 1 and `+0x40` `0xff`, and a class-`0xa7`
one on level 7 the opcode `0xa7` (until `objload.level_hook` read them, the
two that differed); and
**0 of 1 792 000** grid bytes differ (`python3 tools/objload.py --check`).
It found one thing wrong: a big chest (class 7) that the loader takes away
puts back the cell's tile from its type row's **`+0xc`** -- the byte it
tests for `0xff` -- not `+0x17`, as the classes `0x51` and `0x52` do. Level
12's slot 273 is one: tile 125, where the model had 0.

**The port's own loader** is `godot/objplace.gd`: the loader and what it
calls -- `grid_mark`, `stamp_rect` with every bit of its mask, `stamp_table`
with its flag, `object_set_present` with both of its branches, the levels'
entry 8 -- over the port's table (`godot/objtable.gd`) and a grid in the
game's layout (`godot/grid.gd`, `level_grid`'s 64 000 bytes as level_load
copies them off the disc), with GAME.EXE's stamp tables out of
`stamps.bin` (`0x8008288c..0x80082971`: class 0x54's two, the lifts' five).
Read off the listing, four things the Python model never needed, because
nothing on the disc reaches them or because they are not in the table:

* **A zone that holds the player as the level comes in** (class `0xe3`,
  `0x80045718`) writes its `+0x3a` to `zone_view_byte` (`0x801aeae9`) and
  its `+0x3b` to `sky_on` (`0x801aeaea`), by `player_in_rect` over its cell
  and `+0x38` by `+0x39` cells, the height not asked (`0x8000`) -- what its
  arm in `object_interpreter` does every frame, done once before the first.
* **A thing whose `+0x39` is 0 bobs** (class `0x40`, `0x800459e4`): opcode
  0x10, and the height it was put at into `+0x40`, the word the bob's arm
  swings it about. No record on the disc has it; a thing made later can.
* **Class `0x59`** (`0x80045880`) gives `+0x10` `0x1000` besides what
  `objload` had; no type row of any level has the class.
* **A gate's `stamp_table` clears bit `0x80`** of both layers' `+4` in the
  cells it stamps (the flag argument 0; the lifts pass `0xff`, which leaves
  them).

Of the 56 arms, eight belong to classes no type row has on any level --
`0x08`, `0x0b`, `0x11`, `0x13`, `0x21`, `0x30`, `0x31`, `0x59` -- so the game
never runs them; the port has them as the listing reads. **Checked**
(`tools/against.py`, `load_object_placement`): every level as on the disc,
and every level once more with its records strewn -- each class its rows
have on one record at least, `0x57` and `0xe7` among them, which no level
places -- the whole table, every byte of the grid, the zone's two bytes:
**56 of 56**, the case the game's own loader run over the RAM `level_load`
hands it (`mipsrun.level_setup`).

**What `level_load` leaves for it** (`0x80018400`) is only every slot's `+4`
made `0xff`: the rest of the table is what the last level left, or
`game_main`'s `block_zero` the first time (all zeroes: its block from
`0x8018fb3c`, `0x221a` words, covers the type rows and the table). The
loader writes over most of each record it places and leaves `+0x12`,
`+0x20..+0x23` and `+0x32..+0x37` as they were; the 46 slots past its 350 it
does not touch, and every snapshot has their type `0xff` -- something after
the loader writes it, not read yet. The port's table is made this way as a
level comes in (`godot/objtable.gd cleared`, `godot/objplace.gd level_in`),
then the first pass: on level 0 it is objload's loader and first frame byte
for byte (`godot/selftest.gd _coming_in`). That put one thing right in
objload's first frame: a chest's state 0 calls `object_mode(slot, 3, 0)`
after taking what it holds away, which zeroes that thing's `+0xe`; objload
had left it the type row's `+0xa`.

### What a watchpoint caught instead: the world shifts

A write watchpoint on the X coordinate of object slot 0, live across a level
change, fired at `0x80017b88`, inside **`world_shift`** (`0x80017aa4`), called
from `level_load+0x1ec`. It adds one vector `(a0, a1, a2)` to everything at
once:

| What it moves | How |
| --- | --- |
| the player | `0x801b25f0`, `+0x25f4`, `+0x25f8` |
| a 127-entry table of `0x4c` | `0x801c80ec` |
| **every object** | 395 records, `+0x14`, `+0x18`, `+0x1c` — skipping any whose type id is `0xff` |
| the `0x88` table | `0x80185da8` |

So crossing between levels does not move the player into a new coordinate
system; it **moves the world under the player**. That is worth having on its
own, and it explains why the four position copies have to be kept in step.

It looked at first as though this narrowed the remaining question sharply — the
loop skips slots whose type id is `0xff`, so the objects would have to be there
by `level_load+0x1ec`, while the array is cleared at `+0xbc`. **That inference
does not hold.** The clear loop writes `0xff` into `+0x04`; `world_shift` tests
`+0x06`. Different fields, so a slot can pass the shift's test on a stale id
left over from the previous level, and nothing about when the fill happens
follows. Withdrawn.

What the window between those points does contain is the shift's own set-up,
and that is worth having: three signed bytes at `0x8018faed`, `0x8018faee` and
`0x8018faef` become the vector, scaled by **2048** for X and Z and **128** for
Y — the same cell size and height unit §4 derives from the grid, arrived at
independently.

*(The watchpoint's own lesson: `0x80017aa4` has no stack prologue, so a
backwards scan for one walks straight past it into the previous function. Two
findings this session were mis-attributed that way before being caught.)*

One more loose thread: `FDAT.T` entry `3n + 1` has a **second** script-like
block at offset 12996, 15676 bytes of it, in the same shape as the entity
scripts but referenced by no record pointer. That is the block an early pass
mistook for the scripts proper. *(Resolved in section 17: the word at 12996 is
the length of the chain's link 1, and what follows it is the actor table and
the links after it, not a script.)*

---

## 17. The creatures: where they stand and when they are drawn

A player killed monsters with `emu/bp19.lua` armed, walked away and came back:
one returned, another never did. This section is the machinery behind that,
read whole out of `GAME.EXE`. `tools/actors.py` is its Python transcription and
`godot/actors.gd` the port's.

### The table comes off the disc

`level_load` reads `FDAT.T` entry `3n + 1` and walks it as a chain of
length-prefixed links, the same chain `tools/placement.py` takes the objects
from:

| link | level 0 | goes to |
| --- | --- | --- |
| 0 | 12992 bytes | `block_copy` into `entity_table` (`0xcb0` words): 40 records of 120 bytes, then their scripts |
| 1 | 3200 bytes | **`actor_table_build`** (`0x800530f8`), 200 records of 16 bytes |
| 2 | 768 bytes | `block_copy` to `0x8019175c` |
| 3 | 8400 bytes | `load_object_placement`, 350 records of 24 bytes |
| 4 | 2048 bytes | `0x80043a08` |
| 5 | 640 bytes | `block_copy` |

and then `apply_level_state` (section 14). `actor_table_build` turns each record
into a 0x88-byte slot of the table at `0x80185da8`:

| disc | slot | what |
| --- | --- | --- |
| +0 | +0 | **category**, the rule below; `0xff` is an empty slot |
| +1 | +2 | kind: the entity record that says what it is |
| +2 | +5 | flags; bit 0 keeps the placed yaw |
| +3 | +7 | home cell z |
| +4 | +8 | home cell x |
| +5 | +0x0a | the **chance** of appearing |
| +6 | +0x0b | copied; nothing below reads it |
| +7 | +6 | which of the cell's two floors: 2 the upper (`cell[+6]`), else the lower (`cell[+1]`) |
| +8 | +0x20 | yaw, stored negated: `-disc & 0xfff` |
| +10 | +0x22 | fine z in the cell (a follower's leader slot instead) |
| +12 | +0x24 | fine x |
| +14 | +0x26 | height above the floor |

It then calls `actor_copy_kind` (`0x8004b624`: model, radius `entity+0x12`,
height `entity+0x14`, flags `entity+0x34`) and `actor_stand_at_home`
(`0x8004b560`): x and z from the home cell and the fine offsets, y from
`collide_at_cell` on the chosen floor, kept only if negative, plus the height —
except that entity flag `0x400` stands it at the floor's base height instead and
flag `0x10` (a follower) adds no height. A follower that is not category 3
becomes category 4. The height is not the table's for good:
`actor_stand_at_home` runs again each time a creature wakes, is left behind,
dies or is retired, so over a floor the level has moved since it was entered
it stands on the floor as it is now.

The whole of it, as the game's own holds the port's copy
(`godot/actortable.gd`; `tools/against.py`, every byte of the 200 slots on
all 28 levels and strewn): a slot whose record is `0xff` gets `+0` and its
state `+9` = 0 and nothing else; any other gets `+4` = 0, `+9` = 0, `+0x0e` =
0, `+0x0f` = `0xff` and the word at `+0x60` = 0 besides the fields above;
`actor_copy_kind` puts the model's byte -- the low byte of `entity+0`, so
level 3's invisible body, kind 11, whose `+0` is `0x40fe`, is model `0xfe`
in the slot -- at `+1`, `entity+0x1a` at `+0x1a`, and `entity+0x32` at
`+0x48`, `+0x4a` and `+0x4c` (the scale, three times); then `entity+9` goes
to `+0x15`. `collide_at_cell` is handed the slot's radius and height, and
they matter: with the player's instead, 22 of the 84 cases differ. **A
follower stands at home before it is filled**: its x is the cell's corner
plus the record's fine x, `-1` as it is, and only then does category 3 take
`entity+0x1a` (the vertex it hangs from, 134 for level 3's) and `+0x1c`
into a `-1` fine x and height. `tools/actors.py` filled first and put level
3's three followers 135 units along x from the game's (134, and the -1 the
game keeps) until the game's own was run on every level.

Between the copy of link 0 and the builder `level_load` runs
`entity_table_init` (`0x80053084`): for each of the forty kinds up to the
first whose `+0` is `0xff`, the sixteen words at `+0x38` -- offsets, on the
disc, into what follows the forty records -- are made addresses there
(`entity_scripts`, `0x8018daa8`, plus the offset), and a `-1`, none, is made
0. The port's (`godot/actortable.gd entity_init`, run by `level_in` before
the build) is held to the game's own over every level's kinds and strewn
(`tools/against.py`, 84 of 84, the forty records the case carries held too); put back, a `-1` left as it is fails 81, the walk not stopped at a kind whose `+0` is 0xff all 84.

`actor_table_clear` (`0x8004b8fc`), which `game_main` calls once, puts `0xff`
at every slot's `+0`, 0 at `+9` and in the word at `+0x5c`, and zeroes
`0x8018facc` (the frame `actor_tick_driver`'s choosing counts) and
`actor_skip_mask`. `level_load` does not clear the table: a level is built
over what the last one left, which nothing reads in an empty slot.

**Checked:** against the RAM snapshot of level 0, all 58 slots agree in every
field, and the 54 that were not awake stand exactly at the home this computes,
to the unit — heights on sloping cells included, through the ported floor query
in `tools/collision.py`. The one difference is the category of the two men by
the house: 1 on the disc, 8 in memory. No store in `GAME.EXE` writes a literal 8
into an actor, so something computes it; `emu/bp19.lua` now watches both bytes.
*Found since:* the level's own code writes it -- level 0's entry 5, as the
level loads, puts 8 into slots 1 and 2 while story flag `0x1e` is 0
("What a level does as it comes in: entry 5"); with it, every snapshot's
categories are the disc's, 21 of 21.

Across the 28 levels the disc uses categories 0 and 1 almost everywhere, 2 on
levels 15, 17, 25 and 27, and 3 on level 3. None carries 5 or 8.

### The state machine on `+9`

`actor_tick_driver` (`0x80052e5c`) runs **`actor_activate`** (`0x8004c1f0`) on
slot *k* in the frames where `frame & 3 == k & 3`, so each slot is looked at
once every four frames. It runs it on every slot on every frame while
**`spawn_anywhere`** (`0x801b24f2`) is set or `0x801b25e5` is 1. A level load or
a move sets `spawn_anywhere`, and `game_main` clears it at `0x80014f58`, right
after the actor pass, so it lasts exactly one pass.

Distances go through `in_range` (`0x80016ec8`): a box test, then the library's
inexact `SquareRoot0` of `(dx>>3)² + (dz>>3)²`, shifted back up by three.
Radii are in cells of 2048, from the entity record: **act** `entity+0x0a`,
**deact** `entity+0x0b`. Every kind on level 0 has 16 and 17.

| state | what it is | what moves it |
| --- | --- | --- |
| 0 | dormant | the player comes within `act + 1` cells: see below |
| 1 | **drawn** — `render_walk` draws only this | the player is beyond `deact` cells: back to 0, at home (`0x8004c488`) |
| 2 | held | the player is beyond `deact` cells: back to 0, at home (`0x8004c4f4`); a follower, when its leader is not up (`0x8004c4b8`) |
| 3 | gone | nothing |

A dormant actor inside `act + 1` cells, by category:

```
3, 4   the leader (actor_leader, 0x8018fabc) is up?   spawn
2      chance == 0xff, or rand()>>4 <= chance?        try to spawn
       else stay 0 and roll again next time
       -- the rest check a second, inner radius first --
       nearer than act cells, and not spawn_anywhere? held
1      try to spawn
0      chance == 0, or chance < rand()>>7?            held
       else try to spawn
5, 8, anything else                                  held
```

"Try to spawn" asks `actor_spot_taken` (`0x8004d644`) whether another actor that
is up overlaps the spot, radius on radius and height on height. If one does,
category 2 waits and the rest are held. So on level 0 a monster appears only
in the ring between 16 and 17 cells away, never in front of the player, and
only on the first pass after a load does the inner radius not count. That
explains the short sight range in the port before this: everything was drawn,
where the game draws what woke at the rim.

The **chance** is per actor, not per kind. For category 0 it is out of 256 and
rolled every time the actor could appear, first visit included: `0xff` always,
`0xc0` three times in four, `0x80` one in two. For category 2 it is a roll out
of 2048 on every look, so a category-2 actor appears after a random wait.

**Spawning** is `actor_spawn` (`0x8004b868`) and then `actor_wake`
(`0x8004b698`), which writes the 1 at `0x8004b6b4`. The earlier reading that "a
creature's yaw comes from `+0x20`" holds only when bit 0 of its flags is set:
otherwise `actor_wake` writes `rand() >> 3` over it, so most of level 0's
monsters face a new random direction every time they wake.

### What an awake creature does: its kind's behaviours

`FDAT.T` entry `3n + 1`'s link 0 is `block_copy`'d to `entity_table`: forty
120-byte records -- a creature's **kind** -- and after them, at
`entity_scripts` (`0x8018daa8`), the kinds' **behaviour records**. A kind lists
up to sixteen at +0x38, on the disc as offsets into that area with 0xffffffff
for none; `entity_table_init` (`0x80053084`) walks the kinds to the first whose
+0 is 0xff and makes each offset an address, each 0xffffffff a 0. Level 0 uses
16 kinds; its two monster kinds, models 50 and 51, list the same seven
behaviours, opcodes 6, 0, 5, 1, 4, 2, 3, and the townspeople 0x70, 0, 2, 3.

A behaviour record opens with its opcode -- which arm of `actor_tick` runs it
-- then the animation it starts (+1), a base score (+2), a sound (+4), the
rate of its animation clock (+8) and the opcode's own parameters. An awake
actor holds the running one at +0x60, its opcode at +0xe and a phase at +0xf:
0 just switched in, 0xf0 running, 0xff done. `actor_choose` (`0x8004c01c`),
run for each slot one frame in four by `actor_tick_driver` and again when a
behaviour ends (`actor_finish`, `0x8004c104`), measures the distance to the
player and hands it to `actor_pick` (`0x8004bf1c`), which -- unless the phase
is 0 or 0xf0 -- scores every behaviour of the kind through `actor_behaviour`
(`0x8004b984`, a 133-arm switch on the opcode), keeps the best above -2, and
switches to it through `actor_switch` (`0x8004b94c`) if it is another, or the
running one is done: +0x10 = the old opcode, +0x60 = the record, +0xe its
opcode, +0xf = 0. The animation clock is +0x18, 0 to 0xfff: `actor_clock`
(`0x8004db3c`) adds the rate and keeps its size at +0x66, `actor_clock_passed`
(`0x8004db98`) says whether a time was crossed this frame, and
`actor_start_anim` (`0x8004c130`) sets the animation at +0xc and the clock to 0.

Both it and `sub_8004c184` (the same, unless the animation is the one
playing) add 2 to the animation while the byte at `0x80199150` is set and
the word at `0x80199148` is the actor -- a switch nothing turns on. No
instruction of the four executables or the 28 overlays stores there or makes
either address, and no word of them points there: the only four that reach
them are the two routines' loads. Every snapshot holds 0 in both
(`tools/ai.py --anim-flag`, run by `--check`). It is a debugging leftover,
reachable only from a debugger, and the port leaves it out.

Moving is a velocity at +0x50 and +0x54 eased towards a target, a turn of the
yaw at +0x42, and `actor_move_horizontal`; opcode 5 walks towards the player or
away by a flag at +0x70, which it sets from the distance against the
record's +0x14 and +0x16 -- the monsters that back off in the emulator.

**Checked**: rebuilt from the disc, the kinds and their behaviour area match
**168 896 of 168 896** bytes over 13 snapshots, and **69 of 69** awake actors
run one of their kind's behaviours with its opcode at +0xe (`tools/ai.py`).
`emu/bp16.lua` now logs each awake creature's phase, clock, yaw, velocity,
behaviour and flags, for stepping one frame at a time against the game.

**Which one first.** `actor_wake` leaves +0xe 0, the phase 0xff and +0x60 0;
`actor_activate` then looks through the kind for opcode 0x15, 6 or 0x1a
(`0x8004c068`) and switches it straight in -- the entrance -- and only a kind
with none of them is scored. Level 0's monsters come in on **opcode 6**.

**The scores** (`actor_behaviour`, `R(x) = ((rand() + rand()) * x) >> 15`, 0 to
2x): opcode 0 R(+2) when the player is farther than +0xc (10240 on level 0);
1 between +0x10 and +0x12 (10240 to 30720); 5 nearer than +0x10 (15000) --
doubled straight after a strike -- and, while running, until +0x12 (20000);
4 within +0x1a (3300), the bodies sharing height and the player within
(+0x10) << 4 of the yaw, less a sixth or a third with distance; 2 and 3
nothing; 0x70 -1. The running behaviour scores on its +3. A behaviour runs to
the end of its animation clock -- phase 0xf0 is not interrupted -- and
`actor_finish` chooses again at once.

**The whole switch.** The 133 arms (`0x800124d0`, opcodes under 0x85; any
past them go where the default does) come to thirteen:

```
0                  R when farther than +0xc
1                  R between +0x10 and +0x12
5, 0xd             close in, as above
4, 0x12, 0x17,     strike, as above (0x18 the charge, 0x17 a two-blow strike)
0x18, 0x84
0x19               the volley: R between +0x14 and +0x16, faced within
                   +0xd << 4; held back while +0x28 has 0x100, which a record
                   whose +0xc is 0x27 lifts while paralysis_time is 0
0x1f               R nearer than +0xc
0xb                R within +0x1a, faced within 0x140
0x13, 0x14         R within +0xe while the player swings (swing_clock not
                   -1), faced within +0xc << 5
0x1b               R at +0xc or beyond
9                  0 beyond +0xc; with the player within 0x3ff up or down, a
                   roll under 0x1000 or never; faced within 0x140 R, else never
2, 3, 0x16         0
0x70               -1
the rest           under 0x80 R -- 6, 0xc, 0x15, 0x1a and 0xf0 among them;
                   0x80 and up ask the level's entry 16 (level_hooks + 0x40)
                   with the record and the distance: not 0, R; 0, never
```

"Never" is the arm handing back `$s0` -- which it never set, so actor_pick's,
the record's own address, 0x8018.... and so far below -2 as a signed word
that it never wins. Entry 16 is `jr $ra` on 26 levels, which leaves `$v0` the
entry's address -- not 0 -- so there 0xf0 scores as any record; levels 25
and 27 share 17 instructions (`0x801e875c`, `0x801e86ac`): an opcode not 0x85
answers 1, and 0x85 1 only while the player is beyond the record's +0x12
and within its +0x10. `actor_pick` walks the sixteen slots **to the first
empty one**, as `kind_behaviour_with_op` does: level 22's kind 4 and level
24's kind 2 hold a record in the sixteenth slot after ten empty ones, which
the game never reaches.

**Checked against the game's own** (`tools/ai.py --score`): creatures of
every level's kinds put about a player at random -- place, yaw, height,
flags, the running record, opcode and phase, the swing, the paralysis, a
distance at one of the kind's thresholds -- and four in ten with a record's
opcode changed to one no record on the disc holds, so every arm runs:
**10934 of 10934** scores, the rolls drawn and the flags after, and
`actor_pick` whole **1680 of 1680**, the rolls and all of RAM but the stack.

**What they do** (`actor_tick`'s arms, `tools/ai.py tick`):

```
0    idle     the velocity brakes by twice the kind's +3 along itself
1    wander   walk towards a random aim, a new one on a knock or a roll of +0x14
5    close in walk at the player -- or, flag +0x70, back straight away from it
              without turning: the ones that back off. The flag comes from
              the distance against +0x14 and +0x16 on a roll of 0x1770 in
              0x8000, after a strike, and flips when the step is blocked;
              at a ledge a roll of +0x18 lets it walk over
4    strike   brake; at clock +0x18 the blow (0x8004d254): the player within
              +0xe << 6 of the creature raised +0xf << 5, inside +0x10 << 4
              of its yaw, takes player_take_hit with the record's damage
6    burrow   radius and height from the record; crawl at +0xe on a looping
              clock until the player is within +0xc (16384) at the loop's end,
              then rise over a cycle -- radius and height from the record's
              to the kind's by fixed_madd, walking out at +0xe from +0x14 of
              the clock on -- and walk +0x12 frames more
```

**The rest of the arms, and what is around them.** Every arm a record on
the disc reaches is read now, the fliers' last (0xc, 0xd and their twins
0x10, 0x11: four records each, levels 9, 21, 22 and 23):

```
0x18  charge    the clock; below +0x20 run at the player at +0x1c with +0xd's
                grip, to +0x22 with +0x24's, then stand (speed 0) with
                +0x26's; most +0x1e, the kind's +4 to turn, flags 4; the aim
                +0x64 the bearing; at +0x18 the same blow as 4's; no brake
0x13  guard     the animation (0x8004c184: actor_start_anim unless already
                playing) and the clock to +0x10, then held while the player
                swings (swing_clock not -1), then the rest; braking by the
                kind's +3 throughout
0x15  rise      radius and height from +0x14 and +0x16; waits for the player
                nearer than +0xc; grows over a cycle to the kind's size,
                walking out at +0xe (no turn of its own) from +0x12 of the
                clock; then animation +0x18 and +0x10 frames more on a
                looping clock at +0x19; the record's sound only while growing
0x1a  out of a  scale 0 (unseen) until the object its placement's +0x20 names
      chest     -- a chest, object opcode 6 -- stands at state 2 or past with
                its lid (+0x24) at 1..0xbff: then the kind's size and scale,
                the chest's yaw, 0x800 down, and up by 0x100 a frame for 8.
                Levels 0 (objects 202 and 215), 12 and 15
0x1f  fade      +0x80 counts: at 0 with +0xe set, turned from the view (yaw
                0x801b260a + 0x800, the halfword as it is, past a whole turn
                or not) and switched into its volley (0x19); then
                flag 0x1000000 off, the blend 0x32 at 1 and +0x16 up by 0xc0
                a frame, and at 0x26 the death branch by its category --
                without the level's entry 19, which a death (3) asks first
0xc   hover     about its home: coming in (phase 0xf1, which lets it be
0x10            chosen out of) its cruising height +0x78 is the placement's
                +0x26 over collide_at_cell at the home cell, the angles it
                steers by (+0x72 pitch, +0x74 yaw) 0, flying state 0x60
                (actor_move_vertical does nothing in it); then sub_8004ed50
                at them -- actor_turn for the yaw, angle_approach by 8 for
                the pitch +0x40, and sub_8004ec08: the velocity on all three
                axes towards +0xc along direction_from_angles by the kind's
                +3, the ground plane through actor_move_horizontal, the
                height through collide_query; a roll of +0x13 or a knock a
                new yaw, a roll or a climb refused a new pitch -0x200..0x1ff;
                within +0x10 of the cruising height by +0x12 a frame
0xd   swoop     the angles to the player's eye (0x640 up), the pitch held
0x11            under 0x200 (0xe00 past 0xe00); beyond +0x16 free to be
                chosen out of and closing in, within +0x14 turned away
                (pitch -0x200, the yaw + 0x800) until beyond +0x16 again
                0x10 and 0x11 animate by sub_8004f008 -- left or right by
                the turn's sign, climb or dive by the vertical velocity past
                10 when it is more than the turn; the base animation loops
                and switches at its end, the others run to the half and on
                to their end -- with +0x14..+0x17 and +0x18..+0x1b; 0xc and
                0xd loop their clock
0xf0            +0xd 0x60 (sub_8004e31c; level 3's one record)
the rest        the level's entry 17, jr $ra but on 25 and 27 (0x85)
0x85  levels    entry 17 (0x801e87a0 on 25, 0x801e86f0 on 27: the same but
      25, 27    the fade's step, 0x400 and 0x40): from +0x16 -0x2ee0 and the
                blend 0x32 it fades in by the step to 0xfff while its clock
                runs, walking at the player at +0xc (most +0xe) -- or, after
                a knock (+0x74 toggled), driving straight away; past 0x5000
                of the player (squares against 0x19000000) or at the clock's
                end it comes on, +0xc a frame straight at the player besides
                (ratan2, game_cos and game_sin) and the fade flickering by
                rand() >> 6 less 0x100, until within +0x14; then it fades
                out by the step and, faded under 0x401 at the clock's end,
                finishes with the blend 0x37. Entry 16 scores it only
                between +0x12 and +0x10
```

**The arms no record reaches.** Fourteen arms of the switch have no record
on the disc to run them -- in no kind's sixteen slots on any level, reached or not -- and are read
all the same, since a record changed to their opcode runs them as any other
(`tools/ai.py --arms` does just that). All fourteen are read and in the
port, so `actor_tick` is whole:

```
0xe   wing      phase 0xf1 (free to be chosen out of), +0x70 0; then by the
                turn (+0x58) of the creature in actor_leader -- the leader a
                part's actor_select left there: turning right, animation
                +0xd and +0x70 1; left, +0xc and 2; then the clock by hand,
                0x80 a frame to 0x800, held there while the turn lasts, then
                (3) back down by 0x80 to 0 and +0x70 0. No brake
0xf   on        sub_8004c184's animation; walk_to the aim +0x64 as it
                stands -- set by nothing here -- at +0xc (most +0xe) with the
                kind's +3 and +4, flags 5; the clock; finished at 0xfff
0x12  dive      opcode 0xd's angles to the player's eye (0x640 up) at
                +0x72..+0x76, not held; sub_8004ed50 at them at +0x1c (most
                +0x1e), the grip the record's +0xd, the kind's +4, flags 6;
                the clock, and at +0x18 4's blow; finished at 0xfff
0x14  back off  +0x70 the record's +0x12, a count of loops; actor_drive the
                way it faces + 0x800 at +0x10 with the grip 0x3e8, flags 5,
                and anything met makes this loop the last (+0x70 1); a
                looping clock, and at a loop's end (0xfff less the rate) the
                count down, at 0 the clock 0xfff and finished
0x16  stand     opcode 0's arm with the finish before the brake
0x17  two blows the first at +0x18, then every +0x28 while under +0x26 (back
                to 0 past it): actor_blow from +0xe as 4's, its effect with
                0x80; the second, from +0x1c (reach, lift, arc, effect +0x1f,
                attacks +0x20, +0x22, +0x24), at +0x2a if not 0; finished at
                0xfff; braking by the record's +0xd
0x1d  away      sub_8004e31c (+0xd 0x60, flying) and +0x72 0x10; then 0x10
                frames of the pitch +0x80, the yaw +0x40 and the height
                0x100 up a frame, and finished
9     leap      animation +0x14; backing off (actor_drive the way it faces
                + 0x800 at +0x12, the kind's grip, flags 5) on a looping
                clock until it meets something or the player is +0xe away;
                then animation +1, crouched on a clock at +0x16 (a byte);
                at its end thrown (sub_8004e27c, below) at the player's
                chest, 0x1f4 above the feet, with a fall of +0x17 at speed
                +0x10 -- no throw lands it at once (animation +0x15, +0x70
                3); in the air walk_to its own yaw at the throw's speed
                +0x68 (most 0, grip the same, flags 0xa) until the arc puts
                it down (+0xd 0); landed, the clock at +0x16 to its end,
                braking by +0x68 >> 4. The crouch brakes by twice the kind's
                +3
0xa   buzz      phase 0xf1; flying (0x60); each frame three rolls, x, z, y:
                under 0x800 the velocity +0x10 faster up to +0xc, under
                0x1000 slower down to -+0xc; actor_move_3d; a looping clock;
                turned (actor_turn, most +0xe, the kind's +4) to the bearing
                of its velocity
0x1c  thrown    flying, and sound_cue_at(0x32, its place, 0x78, 0); then the
                pitch +0x80 and the yaw +0x40 a frame, actor_move_3d -- and
                whatever stops it, the player among it (0x80: player_take_hit
                with the record's slash +0xe, blow +0x10, stab +0x12, effect
                +0xc, magic +0x14..+0x1c, 0x1000, 10, from its place), it
                switches to its 3 (actor_switch_op), the velocity 0, falling
                (0x10)
0x1e  bolt      flying; its place plus the velocity asked of collide_query:
                clear, it moves; the player (0x80), 0x1c's blow and it moves
                on through; anything else, the velocity 0. At the clock's
                end its 3, falling
0xb   lunge     flying; the clock, and at its end the way to the player's
                feet -- vec_to_angles, direction_from_angles -- at +0x72..
                +0x76; then the velocity, all three, towards +0x14 along it
                by +0x18 (approach), actor_move_3d, the pitch 0x100 a frame
                round; struck anything, the player taking player_take_hit
                (+0xe, +0x10, +0x12, the effect +0xd, no magic), it tumbles
                on round to level (+0x70 3) and runs its clock back to 0,
                finished. Turned each frame to its velocity's bearing (most
                +0x16)
0x84  sweep     the clock, and each frame one vertex: the record's halfword
                at +0x1c + 2 * +0x72, +0x72 counting on -- past the record's
                end, into the next ones'; the vertex's point
                (actor_vertex_point) off its place within +0xe of the player
                and its top +0xf (in_range, the player's height 0x6a4), the
                point taken again four steps (+0x66) back on the clock, +0xf
                << 4 down, and player_take_hit from it (+0x12, +0x14, +0x16,
                the effect +0x11). Finished at 0xfff, braking by +0xd
0x1b  home      phase 0xf1, +0x72 -1, animation +0x16; sub_8004eaf0 towards
                its placement -- (+8 << 11) + +0x24, (+7 << 11) + +0x22 -- at
                +0xe (most +0x10), +0x72 the bearing it walked, on a looping
                clock at +0x17, until it stops short (-1) or +0xe is 0; then
                turned (most +0x10) to +0x20 and animation +1; then its
                radius and height from the kind's to the record's +0x12 and
                +0x14 over the clock (fixed_madd), and at its end its 0x15
                (rising) or finished
```

**0x84's list words are dead.** The arm reads each entry signed (`lh`)
and compares it with 0x8000, 0x8001, 0x8003 and 0x8002 as `ori` loads them
-- positive, so no halfword ever equals them (`0x34028000` at
`0x800512e4`, `0x86110000` at `0x800512d0`). What the arm was written to
do -- 0x8000 back to the list's start, 0x8001 a count of points a frame,
0x8002 a point of its own, 0x8003 a skip -- never happens: every entry is a
vertex, one a frame, and +0x72 runs on past the list. The port does what
the code does.

`sub_8004eaf0` (x, z, speed, most, last, accel, turn accel, flags) takes the
bearing to the point; within 0x259 of it (|dx| + |dz|) with `last` not -1
and the bearing more than 0x320 off `last` either way, it answers -1 and
does nothing -- arrived, or overshot; else `actor_walk_to` along it and the
bearing, 0..0xfff. **Checked** (`tools/ai.py home_check`): 600 of 600
against the game's own, the Manhattan way about the bound and within it,
`last` -1, the bearing, near it or anywhere -- the answer, the yaw, the
turn, the velocity and the step asked; 73 stopped short. Put back, the
bound 0x200 fails 34, `<=` 1, the tolerance 0x300 4.

`actor_move_3d` (`0x8004e094`) moves a creature by a velocity triple in
one go if `collide_query` (its radius, its height with the flags' two top
bits, `collision_layers`) lets it; refused, it asks each axis alone -- x,
then y, then z -- and turns back the first one refused; its answer is the
first query's. `sub_8004e27c` (flag, x, y, z, g, v) throws the creature
through `sub_8001749c`: `lob_solve` over `vec_length_2d` of the way and its
own height less the target's, then the speed along the ground `v cos` of
the pitch at +0x68 and up `v * -sin` at +0x6a -- the sign before the shift,
which rounds the other way from negating after (273 of 600 fail so) -- and
the arc `actor_move_vertical` flies, state 0x30 from +0x3c with the clock
+0x52 at 1 and the fall at +0x6c; the answer is the frames `lob_solve`
found, -1 for no throw. **Checked**: 600 of 600 throws asked of the game's
own `sub_8004e27c` from anywhere about a target, near and far, at a speed
of 0x40..0x1000 and a fall of 1..0x40, flag 0 and 1 -- the answer and every
byte of the creature; 472 thrown, and 2 where `lob_solve`'s root of a time
too long for 32 bits is 0 and the game divides by it (`break`), as the model
does. The model's own `lob_solve` already held (600 of 600,
`tools/routines.py`); the port's now lives in `collision.gd`, where the
creatures' throw and the volleys' lead both reach it.

Around the switch: **the head** plays the running record's sound
(`actor_step_sound`, the record's +4 plus 0xf0) -- at +0xa's time on the
clock, on the frames `0x8018facc mod t == (t * slot / 3) mod t` picks
(+0xa & 0xc000 = 0x4000: 197 records), or a roll (0x8000: none) -- whose note
(`actor_step_note`) is **a roll**: every creature's step draws `rand`, which
the port had not. Then **the flash** of flag 0x200000, for a kind with a hit
(op 2): +0x84 steps it, +0x16 up by 0x200 to 0xfff and back, the blend (+0x14)
0x3b and +0x13's low bits the hit's +0xe, then the blend the creature wakes
with. A flinch (2) and a death (3) carry the same tint, which the port had
left out; a death also clears flag 0x10000 and stops at +0x70 0x63 (what
**the tail** gives a part whose leader died). The tail: a part (+0x28 & 0x10)
is placed by its leader (below), else `actor_move_vertical` unless +0x28 has
0x10000; then `grid_mark` of an awake one's cells.

**A part and its leader** (`0x80052c28`). A kind whose `+0x34` has 0x10 is a
part: `actor_select` puts the creature its `+0x22` names (the disc's fine z,
a slot) in `actor_leader` (`0x8018fabc`), and the tail goes by its category:

```
category 3   +3 (its floor) 0, so render_walk never draws it; the leader
             not awake: +9 0, dormant; the leader dying (op 3): op 3, phase
             0xf0, +0x70 0x63, which the death's arm takes to the tail alone;
             else placed
any other    the leader's +3; the leader awake: placed; else let go -- +0x28
             less 0x10 and with 0x100, collide_query(its place, radius,
             height, 0x81): the player in the way (0x80) moves it 0x320 + its
             radius along x, a tile (0xf) gives +0x28 0x400, a fall; +0x28
             0x200 actor_switch_op(3); the leader's velocity
placed       the leader's +0x40 and +0x44 (not its yaw); its place the
             leader's + actor_vertex_point(leader, +0x24) less the kind's
             SVECTOR at +0xc turned by the leader's three angles (vec_rotate,
             whose ApplyMatrixLV loads VXY0 and VZ0: three halfwords)
```

`actor_vertex_point` (`0x8004ede0`) turns the vertex by all three angles of
the leader with the yaw + 0x800 and scales it by +0x48, +0x4a, +0x4c. On the
disc the parts are level 3's three of kind 11, category 3, at vertex 134 of
a kind 10 (slots 4, 46, 50 on 3, 2, 42), its offset 0 -- an invisible body
at the head of each. A hit on a part is its leader's (`actor_take_hit`
passes it on before the damage meets a kind), and a follower's push is
handed to its leader with op 2 unless that is dying.

**Checked** (`tools/ai.py --tail`): `actor_tick` run from its tail
(`0x80052c14`) to its end by `tools/mipsrun.py` over every snapshot, `$s3`
a part and `$s6` its kind, another slot in `actor_leader`, both at random --
the category, the states, the opcodes, the flags, the angles, the kind's
offset -- `actor_vertex_point`, `collide_query` and `actor_switch_op` stood
in for: **840 of 840** runs, the part's every byte, the leader's and the
calls in order; a model that turns the offset by the yaw + 0x800, or the
other way, fails 38 of 84. The port (`ai.gd follow`) is held to the model by
the self-test, 160 of 160; on level 3 the part keeps to its leader's vertex
134 as it walks.

`actor_turn`'s limit is the caller's halfword as loaded, unsigned: past
0x7fff no rate reaches it (the port had taken it signed; no record on the
disc has one that large).

**Checked against the game's own** (`tools/ai.py --arms`): creatures of
every level put into each of these arms -- their kind's records, or another
record's opcode changed to one, so every arm runs on every level -- at a
random phase, sub, clock, counter, tint and flags, the chest open or not, the
player swinging or not, `actor_tick` run a frame at a time by
`tools/mipsrun.py` with `actor_move_horizontal` answering a script and moving
nothing, and the vertical move, the blow, the sounds, the volley's effects
and the death's calls stood in for -- `walk_to`, `drive`, `brake`, the turn
and the choosing the game's own; `actor_leader` another slot, its turn
strewn; every other case a record changed to each opcode in turn; opcode
9's records given a sane distance, speed, rate and fall and 0x84's a reach
seven times in ten, within the record's own bytes; 9, 0xb, 0xe and 0x1b
often started in one of their stages -- 9 crouched at the end of the clock,
0xe on a clock step, 0x1b at home or with a 0x15 of its own to go into;
`actor_vertex_point` answering a script, half of it at the player's feet:
**52861 of 52861** frames over 2240 runs, every line of the arms but three
run, every field the arms touch, the steps asked with their flags and
velocity, 1050 sounds with their notes, 275 blows with all eight of
actor_blow's arguments, 466 of the arms' own player_take_hit with all
eleven and the place, the vertices asked with the clock, 121 volley
entries and the rolls, and 5 frames where a throw's fall of 0 makes the
game divide by 0 (`break`), as the model does --
the fliers' 6029 frames (0xc, 0xd, 0x10, 0x11, 0x12) with every collide_query and collide_at_cell they
ask, in order;
the levels' own entry 17 runs out of their overlays, levels 25 and 27 alone
**6223 of 6223** frames of 0x85. It found four things in what was already
ported: opcode 6 walks while it rises, the flinch's and the death's tint,
the turn's unsigned limit, and the distance a choice is made at --
`actor_choose` hands `actor_pick` `vec_length_2d` of the creature *less* the
player, the arms the player less the creature, and since each axis is
shifted down by 3 first and a negative one floors, the two differ by up to 8
(a creature at 15015 chose 1 where the port, at 15000 of opcode 5's 15000,
had closed in). And a volley counts its firings at +0x74, cleared as it
starts, which it hands its effects. The harness itself was wrong once, and
is no longer: a record changed in RAM (an opcode, a byte strewn) was seen
by the model only in that record, while the game, reading a record on past
its end, saw the change in its neighbour's -- the model now builds every
record of the kind from one copy of the area with all the changes in.

**How they move.** A velocity at +0x50/+0x54 eases towards the record's speed
along the yaw -- `(-sin, cos) * speed >> 11`, so twice the speed -- by the
kind's +3 along the same line (`0x80015fdc`, per axis); the yaw turns by a rate
+0x58 that gains the kind's +4 a frame up to the record's limit, and lands on
the aim if it passes it (`0x8004e928`). `actor_move_horizontal` then steps: a
ledge more than 0x44c down is refused, a step of at most 0x320 up is taken, a
creature or the player is gone round a quarter turn off at half the step, and
a wall is slid along. Which of the two: collide_query asks the creatures
(`0x10`), the objects and the player (`0x80`) each whatever the one before
found (`0x80034038`, `0x800340fc`), so a step can meet a creature and the
player at once, and collide_target answers the player first; `tools/ai.py`
and the port took the creature and asked no further until 2026-12-24 (no
case logged has the two at once). `actor_move_vertical` rises onto a floor at -0x64 gaining
5, and falls at the kind's +5.

**Checked against the recording**: every run of one behaviour fully seen in
the log lasts a whole number of its animation cycles -- **31 of 31**, 26 frames
for rate 0xa0, 32 for 0x80, 16 for the strike's 0x100 -- and the commonest
step of a creature closing in is **48** a frame, of one wandering **32**, for
record speeds of 24 and 16. `fixed_madd` (`0x80017158`) is a linear
interpolation, `a + ((b - a) * t >> 12)`, not the multiply-accumulate an
earlier note took it for.

**A blow knocks the player back** (`tools/knock.py`). `actor_blow` hands
`player_take_hit` the record's slash, blow and stab (+0x12, +0x14, +0x16), its
effect (+0x11) and its own point raised by `+0xf << 5`; after the HP,
`apply_damage` (`0x8002a6f4`):

```
share = min((dmg << 12) / hp_max, 0x3b6)          the hit as a part of the HP
push  = direction from the point, its Y + 0x352, to the player  (sub_80016c90:
        yaw vec_angle(dx, dz), pitch -vec_angle(dy, vec_length_2d) & 0xfff)
        * max(share >> 2, 0x50), at most 0x1c2 -- x5 up to 0x258 for effect 0x40
        -- its Y held to +-0xc8
flash = max((0x514 - share / 2) >> 2, 0x46) frames at 0x801b265a, 0xdac at 0x801b2658
HP 0: player_throw(push), then the flash. No attacker (a fall): the flash alone.
shake = isqrt(share << 2) held to 0x10..0x2a, doubled for 0x40
effect 0x80: (0, +-shake) by rand() < 0x4001 and player_knock_hard
        (0x800309c8) -- state 0x12, a stun
else one of eight by ((yaw - view yaw) + 0x100) >> 9 as (pitch, roll):
        (-s,0) (-s,s) (0,s) (s,s) (s,0) (s,-s) (0,-s) (-s,-s)
        and player_knock (0x80030908): state 0x10, the push into
        player_velocity, the shake into the tilt velocity 0x801b2674,
        vertical state 0x40 with the push's Y
both knocks: nothing at all in player states 7, 8 and 9 -- the flash is
        theirs to set, so a blow from a point leaves it alone there; the
        stun's rand is drawn before they look
player_throw (0x80030a6c): unless in 0x11 already, state 0x11, sound 6 at
        0x6e, the push into player_velocity, the pitch's tilt velocity
        (0x801b2674, a halfword) and death_frames 0
```

Each knock copies its two vectors a word at a time, so the halfword after
each -- `0x801b2672`, `0x801b267a` -- takes what the stack held in
`apply_damage`'s frame: no routine it calls writes there.

**Checked against the game's own** (`tools/knock.py --game`): `apply_damage`
run by `tools/mipsrun.py` over every snapshot with the three it calls as
GAME.EXE has them -- the player's state (7, 8, 9 and 0x11 among them), HP
and most, place and the view's yaw, the damage, the effect and the point or
none at random, every field the four write strewn first, `rand` answering a
sequence: **1260 of 1260** runs, all of RAM but the stack and the two pads,
the sounds and the draws -- 513 thrown, 154 knocked, 87 stunned, 108 left
alone in states 7 to 9. Leave out the states' test and 230 of 252 agree;
zero the yaw's tilt velocity on a throw too, 163 of 252. *Both were the
port's*: `player.gd` set the flash before the knocks looked at the state,
and `_throw` zeroed the yaw's tilt velocity and played no sound. It has
`_knock`, `_knock_hard` and `_throw` as the game has them now, held to the
model by the self-test (`knock-back:`, 400 hits).

In state 0x10 the controller (`0x80031b98`) still turns, looks and walks, then
sets the push's Y to 1 and runs `player_move` (`0x8002f320`): the push whole if
the way is clear; else at the same height, clear, and the push 0x20 shorter for
the next frame; else a step up of at most 0x100 if nothing but `0x205` is in
the way, 0x38 shorter; else nowhere, the push kept. `0x8003047c` drives each of
three tilts (`0x801b2618`, pitch yaw roll) back to 0 with the spring at
`0x80016168` -- within 4 and no faster than 8, snap; else 8 towards it and 4 of
friction -- and when all three are 0, `0x8003078c` ends it: state 0, both
walking speeds 0, the view offsets 0. **The shake decides how long a knock-back
lasts**: 0x10 settles in 4 frames, 0x20 in 16, 0x2a in 28. State 0x12 runs the
spring alone. The view adds the tilts (`0x80032028`): pitch `0x801b2608` =
`player_pitch + tilt.x + 0x801b2620 + 0x801b2628`, yaw + `tilt.y`, roll
`0x801b260c` = `0x801b2614 + tilt.z + ...`, which `camera_pose` hands to
`RotMatrix`.

**Checked against the recording**: every knock-back in `emu/bp16.lua`'s log
that is hit once lasts 28 frames in state 0x10 -- 7 of 7; one hit again before
it settles starts the push and the shake over (`player_knock` again), 2 of 9 -- -- a shake of 0x2a, which any hit of 12 or more on
50 HP reaches. The push is **predicted from the creature**: kind 0's strike
(lift 0x20) at its logged position gives (224, 22, -74), and 22 is the Y the
game put into `player_vvel`; carried through the walk, `player_move` and
`player_vertical`, **83 of 83** frames of the two land where the game put the
player -- one pinned against a wall for fourteen frames and then let go on the
same frame as in the game. The last frame of each needs the end's order: the
walk ran before `0x8003078c` zeroed the speeds. The third, from a session that logged `player_velocity` (`pv=`), climbs a
slope on the push -- the step up of `player_move`, the push 0x38 shorter -- and
then walks backwards on it: `player_horizontal` takes no step up outside player
state 0 (`0x8002e5cc`), so the walk there keeps its height and takes no ramp's
push. 27 of 27 of its frames leave `player_velocity` what the game logged.

**Landing, and falling hard.** A fall (state 0x40) that lands does not wait a
frame: `crouch` (`0x801b2654`) = 1, state 0x50, and on into 0x50's code at once
(`0x8002f068`) -- the crouch takes a quarter of the velocity while positive,
the velocity loses 0x12c, the nod at `0x801b2628` (half the velocity on each
falling frame, added to the view's pitch) gains 0xa or loses 0x1e, and both
spent ends it -- then into state 0's. The recording shows it: 15 -> -285 with a
crouch of 4, 22 -> -278 and 6, state 0 the frame after, 2 of 2. A landing at
0x1e0 or faster first costs `t^3 / 118000` HP, `t = v^2 >> 12` (the multiply by
`0x8e2e0727` at `0x8002ef9c` is that division): 1 at 0x1e0, 25 at 0x300, 142 at
0x400 -- `t^3` a word, so far past any landing (about `0x2000`) it carries
round: 6824 at `0x7ffe`, 1706 at `0x7fff`. Held to the game's own stretch
(`tools/routines.py fall_cases`): every velocity from 0x1e0 to 0x3ff and a
sweep to 0x7fff, **1084 of 1084** against `player.gd fall_damage`. The eye is `player_y + bob + crouch - 0x640` (`camera_pose`), so the bob
and the crouch both lower it -- the port had the bob raising it. Held to the
game's own (`tools/routines.py pose_cases`): the place, the bob, the crouch
and the angles strewn, **300 of 300** against `game.gd camera_pose`; the
bob raising it again fails 202.

### The creatures, frame by frame against the recording

`python3 tools/ai.py --locked` takes every creature bp16 logged with the full
`act=` (4932 frames of the newest session), steps it once from what the log
says it was -- position, yaw, velocity, phase, clock, the running record, +0x70
and +0x71 -- and compares the next frame's position, yaw, velocity and clock.
Only frames that keep their behaviour: a switch is a choice, and a choice is
`rand()`. A step that calls `rand()` is tried with every call at 0 and at
0x7fff, both sides of any one test. What the log did not hold is carried from
our own step of the frame before (the vertical state and speed, the aim, +0x72)
or, for the turn rate, taken from the yaw's last step that was not zero --
opcode 5 turns every other frame, as +0x70 toggles. **8539 of 8933** frames
land exactly: idle 3953 of 3967, strike 40 of 42, close-in 3995 of 4026,
burrow 258 of 298, the volley 42 of 42, wander 251 of 558 (its aim, +0x64,
was not logged). bp16 logs the rest from now on -- +0x58, +0x64, +0xd, +0x52,
+0x70, +0x72, +0x1a, +0xc -- and the check uses them when they are there.
**With every field logged, 3939 of 3942 frames are exact**, the flinch (225)
and the dying (336) included -- and, with a longer session on 2026-10-05,
**12 095 of 12 098** on level 0 and **7200 of 7272 on level 4**, whose
creatures the machine had never been held to: the log walks from one level to
the other, and its frames are now checked a level at a time, each with its
own creatures in the slots (261 and 221 behaviour runs, every one a whole
number of cycles). What the first session taught: opcode 6's last
sub-state is `walk_to` the aim with no turn of its own (most 0, turn accel 0,
`0x80052284`) -- a rate it already has still turns it -- not a drive; lower
slots have moved already when a higher one looks at them; and a player by a
swinging door is shoved (`object_interpreter`) after the creatures looked, so
those frames are set apart as the replay sets them.

**Level 4's 72 were one creature at the edge of the log.** bp16 logs the awake
creatures within `0x3000` of the player; all 72 are slot 17, a model-53
creature some 9700 to 10300 east of the player, walking a corridor (cells
(36..41, 25)) that slot 10, another of the kind, shares -- `silv2` has them
5500 apart there -- and slot 10 is beyond the edge and so in no log line. In
56 of them the game's step is what `actor_move_horizontal` does with a thing
in its way (`.L11`): the stride turned a quarter off the bearing to it at half
its length (the logged z steps by 15 where the velocity says 31), or, the way
round blocked as well, no move at all; the model, which does not know of slot
10, walks straight on. `tools/ai.py --locked` sets those apart -- a creature
within its radius, the largest logged and its stride of the edge, whose
move is that half stride or nothing -- and counts the other 16, all of the
same creature in the same stretch, as misses: what such a neighbour changes
besides is the turn and the aim. bp16 now logs `0x5000` round the player.

**The volley, opcode 0x19** (`0x800523f0`), which level 0's kinds 2 and 3 use
and most kinds on the next levels: the clock; fire times at +0x70 from the
record's +0xe, +0x12 apart and back to 0 past +0x10, each running the list at
+0x1a -- `0x8000` restart, `0x8001 n` repeat, `0x8002 n` skip, `0x8003`/`0x8004`
with arguments -- through `actor_animation_effects`; `actor_finish` at 0xfff;
`brake(kind +3, 0xa)`. It is scored (`0x8004bcdc`) when the player is between
+0x14 and +0x16 away and within `+0xd << 4` of its yaw, unless flag 0x100 holds
it back -- a record whose +0xc is 0x27 lifts that. The port had taken it for
the default arm and had no tick for it, so a creature that chose it stood
still for good; both are in now. The effects it launches are the effect
system's (`effect_tick`, 5326 instructions): the spores (0x26) and the bolts
(0x23, 0x24) are in -- "The effect machine, byte for byte", below -- and the
other kinds are not.

### The spores

What level 0's kind-3 creatures (model 57) throw -- `tools/effects.py`,
`godot/effects.gd` -- **checked against `emu/bp26.lua`'s recording**: 118 of 118
frames of the spores from the frame before (life, height, scale, growth, the
one freed on the floor), 118 of 118 strikes on the player hit or miss as the
model says with the scale it hands on, and on 31 of 32 frames that follow a
strike the player has lost 1 HP (the other: the roll resisted). Slot 40's
spore starts at the point bp26 logged, to the unit: its animated vertex 45
at clock 1080, turned by its yaw 0xc00 + 0x800. The collision asks at the
point's y **plus half the height** -- the point is the middle. The port draws
the spore with resident model 0x4c, lit by the level's class 0 (the class the
effect draw uses is not read yet). **This said model 0x40**, which is the
spore's +0xe: `render_walk` puts +0xe in the scratchpad (`0x1f800084`) and
hands `draw_model_plain` `model_table[+3 + 0x28]` (`0x80041794`), and the
spore's +3 is 0x24.

* **Launch.** The volley's list entry (0x2d) goes to `actor_animation_effects`
  as a vertex number: `0x8004ede0` takes that vertex of the creature's
  animated model (`0x8004352c`) turned by its angles, yaw + 0x800. Arm 0x26
  aims at the player's eye (`0x8004f1d0`, `vec_to_angles` to player + 0x640)
  and calls `effect_spawn(rec+0x18, 0x81, 0x26, point, angles)`, then sets
  the grace count +0xb to 0.
* **Setup** (`effect_spawn` arm 0x26, `0x80054338`): `0x80053ba8` -- +8 1,
  +4 0x80, +0xc 0x34, +2 and +3 0x24, +9 5, +0x12 0x1000, the scale 0x400 --
  then +0xe 0x40 (not the model, above), a life +0x10 of 0x32 frames, the
  half-step test +0xd 1, growth +0x44 0x14 frames, and 200 higher.
* **Each frame** (`effect_driver` counts +0x10 down and frees the slot at -1;
  `effect_tick` arm 0x26, `0x80056de8`): while +0x44 lasts, +0x30 and +0x34
  grow 0x96; +0x32 grows 0x96 to 0x1000; it rises 0x28 a frame until the
  life is down to 0x20, then sinks 0x55. As 0x81 it asks `0x80053850`:
  bit 1 of +0 is `sub_8002b114` -- the player within the radius +0x30
  (`0x80016fb4`, a box then a 3D length through the game's root, the
  player's 0x320 and 0x6a4), the damage scaled down to 0x400 at the edge --
  into `player_take_hit` with the record's attacks. Then as 0x84 it moves by
  its velocity through `sub_800566d4` -- tiles only (`sub_80053310`: +0 & 7
  picks 0xa1, 0x31, 0xb1 or 1) -- and is freed if it hits.
* **Poison.** `spell_table` record 0x26 carries no attack at all, only the
  effect 3: `player_take_hit`'s arm for it rolls `(100 * rand()) >> 15`
  against the resistance at `0x801b255a` and on a loss sets `0x801b255c` to
  0x384 (0x2a3 with ring 0x4a, a quarter with 0x53). The controller counts it
  down (`0x80031e78`): every 30th frame a flash (0x960, 60 frames) and
  `0x8002a6a0(-1)`, one HP -- thirty in all, and a throw if it is the last.
  0x384 is itself a multiple of 30, so a spore that strikes every frame,
  setting it back each time, **takes 1 HP every frame** -- which is what the
  recording shows: 50 down to 40 in ten frames.

### The effect machine, byte for byte

`tools/effects.py` now runs `effect_spawn`, `effect_driver` and the arms of
`effect_tick` it has over the 128 slots of 0x4c bytes **where the game keeps
them**, in RAM, so the game's own code can be put beside it a byte at a time:
`tools/mipsrun.py` runs the game's `effect_spawn` and `effect_driver` over
every snapshot of a level, the same scenarios -- bolts at the player from
round about, aimed as a volley aims them and not, spores beside them -- and
after every frame **all 128 slots** must be the machine's. **189 of 189 runs,
5144 of 5144 frames, 4284 of 4284 strikes on the player** handed the same
arguments; the runs met the tiles, the void, objects and the player.
`godot/effects.gd` is the same machine, and the self-test runs it on the same
runs with the world's answers replayed (54 of 54 runs, 1868 of 1868 frames).

**`effect_spawn`** (`0x80053c84`), before its kind's arm: `effect_alloc` the
first free slot from the top -- 0 when none is -- +0 and +1 the flags and the
kind; the 16 bytes at a3, the point, into +0x18; +0xa 3; the eight bytes the
fifth argument points at into +0x38 (velocity, and a fourth halfword), else
0; the three scales 0x1000; +7 0, +6 the first argument, the angles 0, +0x14
0, +5 0, +8 1; the grace count +0xb 8 when the flags have 0x40 and
`player_state` is 1, else 1; +0x12 0, +9 0, +0xc 0xff, the life -1; the
half-step test +0xd when the speed squared is past 0xc5c10; +0xe 0; a kind
past 0x81 frees it again. `effect_alloc` does not clear the slot, so what an
arm leaves unwritten is the slot's last tenant's.

**The walk** (`effect_driver`, `0x8005bc50`) runs slot 0 to 127; a slot made
during it lands in the first free one from the top, so one above the slot
that made it is run in the same frame and one below waits.

**`effect_collide`** (`0x80053310`) asks after the grace count -- each ask
spends one -- `collide_query` at the point's y plus half the height with the
flags +0 & 7 chooses: 1 0xa1 (the tiles, the objects, the player), 2 0x31,
3 0xb1, 4 1 (the tiles); **0 answers 1 and 5..7 answer 4 without asking**.
`effect_move` (`0x800566d4`) adds the velocity, collides, and with +0xd asks
again half a step back; +0xa is then 2 or 1 by the layer the tiles were asked
in, and +0x2c turns by its third argument. `effect_strike` (`0x80053850`):
bit 1 of +0 calls `effect_hurt_player` with the kind's `spell_table` record
-- +6, +8, +0xa, the effect byte +4, +0xc..+0x14 -- bit 2 the creatures
(`0x8004ceac`, not read).

### The bolts: kinds 0x1f, 0x22, 0x23 and 0x24

What level 4's model-53 creatures (kind 1, fourteen of them) throw is 0x23
and 0x24; its model-67 ones (kind 8) and level 12's models 66, 67 and 63
throw 0x22 and 0x1f. A volley record whose +0xc is in 0x1f..0x25 reaches
`actor_animation_effects`' arm for them (`0x8004fc18`), which aims with
`effect_aim` at a speed of 0x12c, the spread 0x400 and one pass, and calls
`effect_spawn(pct, 0x83, kind, point, velocity, the creature's angles)`. The
point is a vertex of the creature's animated model for a plain list entry;
**an `0x8002 x y z` entry** -- the model-66 and -67 creatures' -- is the
offset it carries turned by the creature's own angles (`vec_rotate`, no half
turn), and `0x8004` aims along two vertices ("What a creature's volley
throws", below).

* **Setup** (`0x80054be4`, `0x80054c2c`): +8 0 -- **not drawn** -- the life
  0x14 (0x23) or 0x3c (0x24), the angles the creature's, +0xe 0xc0; 0x23 also
  the half-step test.
* **Each frame** (`0x80058f3c`): as 0x81, `effect_strike` with the scale x
  >> 3 -- 0x200 -- edge 0x400; as 0x81 again, `effect_move(0x64, 0xc8)`:
  meeting the tiles, an object or the player, the move is taken back
  (`0x80056800`) and the slot freed; and either way **a puff**, kind 0x6f,
  is made at its point with two fifths of its velocity (`x * 2 / 5` through
  0x66666667) -- `effect_spawn(10, 0, 0x6f, point, v, 0xe10, -0x80, 5, 0x16,
  0, 1, 3)`. The velocity's fourth halfword is whatever the stack held.
* **The record** (`spell_table` 0x23): stab 50 and the fifth magic 40 (45
  for 0x24), and the effect 3 -- **poison**, as a spore's.
* **0x22, a dart** (`0x80054b5c`, tick `0x80058bb4`): drawn -- +8 1, the
  model 0x49 (+3 0x21), +9 5 -- a life of 0x46 and the scale 0x1800, its
  pitch `ratan2(vy, vec_length_2d(vx, vz))` and its yaw `ratan2(vz, vx)`
  less a quarter, all off the velocity. Each frame it strikes within the scale
  >> 4 (0x180) as 0x81, moves as 0x84 -- **the tiles alone** -- is taken back
  and freed when it meets them, and leaves a puff (+9 5, +0xe 0x100). The
  record: blow 50 and the fourth attack 40, the effect 1.
* **0x1f, a bolt that bobs** (`0x80054d50`, tick `0x80058a2c`): the same
  setting up with the model 0x4a (+3 0x22) and +9 0, but its vertical speed
  zeroed and +0x44 1. Each frame +0x46 runs by 10 up or down as +0x44 says,
  the height by +0x46, the direction turning at -0x45 and 0x46; the strike and
  the move as the dart's, but freed where it stands, and a puff (+9 6, +0xe
  0x140). The record: slash 50 and the fourth attack 40, the effect 2.

**A puff** (`0x80055738`, tick `0x8005b45c`): `0x80053be4` -- +8 5, +4 0x80,
+0xc 0x33, +2 and +3 0x16 (model 0x3e), +9 5, +0x12 0x1000 -- the scale 0xe10
shrinking 0x80 a frame (+0x44), a life of 5, +0x46 0, +0xe 0xc0; each frame
the vertical speed by +0x46, the place by the speed, the three scales by
+0x44. No strike, no collision.

**`effect_aim`** (`0x8004f1d0`): `vec_to_angles` from the point to the
target's eye (0x640 above its feet) -- the yaw `vec_angle(dx, dz)`, the pitch
`-vec_angle(dy, vec_length_2d(dx, dz))`; the yaw pulled towards the
creature's own (+0x42) by `angle_lerp` with t = the distance between them
over the spread, at most 0x1000; the pitch by its own distance from the
creature's (+0x40) as t; `direction_from_angles` and `vec_scale` by the
speed. With more than one pass it leads the target by its velocity
(`0x801b2600`). **600 of 600** random cases of the game's own as
`tools/effects.py aim`, once its `vec_length_2d` went through the game's own
root: `tools/movement.py vlen` takes `math.isqrt`, and the game's comes back
one short on a square.

### What a creature's volley throws

`actor_animation_effects` (`0x8004f414`) is called by a volley (opcode 0x19)
for each entry its list fires, with the record's `+0xc` as the arm and its
`+0x18` as the percentage. The point first: a plain entry is a vertex of the
creature's animated model, an `0x8002 x y z` entry that offset turned by the
creature's `+0x40` angles, an `0x8004 v1 v2 t` entry a point along a limb
(`0x8004f49c`, the routine's `a2` -2): it throws from vertex `v2`, and every
arm aims -- the routine's `$s3`, which is `player_pos` otherwise -- at
`fixed_madd(the player, the creature's place + ((v2 - v1) << 8), t)`, far
along the limb from `v1` to `v2` pulled towards the player by `t / 0x1000`.
No record on the disc holds an `0x8004` (1617 behaviours walked); held to
the game's own on entries made up for it (`volley_check`, 915 volleys,
2026-12-14), and in the port as `actors.gd limb_point`. Then
the arm, which is almost always the effect's own kind: it aims at the
player's eye with `effect_aim` -- one pass, the spread `0x400`, the pitch
pulled towards the creature's own -- and spawns with `a1` `0x83` (strikes the
player, collides with the tiles, the objects and the player) or `0x81`:

```
arm                    speed  a1    spawns                     after
0x00 0x56 0x66         0x1f4  0x83  its kind                   +0xb 3; sound 0x31
0x26 (spores), 0x27    0      0x81  its kind                   +0xb 0; 0x27 sets the
                                                               creature's 0x100 while the
                                                               player is paralysed
0x0f (tornado)         0x200  0x81  two, numbered, no view     the pitch 0
0x13 0x29/0x7d 0x2d/0x81 0x258 0x83 0x71, 0x7d, 0x81 with      level frames: the
                                    (distance - 2000) / 600    distance off the point
0x0d                   0x2a8  0x83  wind cutter
0x0b (haze)            0xc8   0x83  four, numbered 0..3
0x32                   0xc8   0x83  four
0x02 0x57              0x190  0x83  fire storm at the player   (0xfe, 2)
0x07                   --     0x83  earth wave (0x1000, 0x100, 0x1000, 1), its velocity
                                    the routine's frame's -- the last aim's
0x28                   --     0x83  along the creature's own angles at 0x226, +0xb 3
0x42                   --     0x83  Seath's bolt at 0x400 along the bearing to the eye,
                                    one step out
0x12 0x14              --     0x83  flash at the eye, 0xc8 (0x12) or 0x14 a frame, the
                                    creature's angles and the five numbers
0x2a, 0x1f..0x25       0x258, 0x12c 0x83 their kind, the creature's angles
0x2c 0x2f 0x30 0x31 0x35 0x06 0x33 0x34 0x64 (0x2e)   their kind, at 0x1a4, 0x1a4,
                                    0x1e0, 0x258, 0x12c (0x81), 0x12c x 3, 0x3c0
0x44 0x45              0x226, 0x2bc 0x83 dark slayer's 0x7c and 0x7b
0x50 0x53              0x320  0x83  an arrow lobbed where the player will be (below)
0x55                   --     0x83  a fire ball charged in the creature's hand (below)
0x76                   makes a creature of the kind the list's word names (below)
```

**The arm that makes a creature** (0x76, `0x8004fd24`; no record on the disc has
it). `sub_8004b524` looks for a slot with +0 `0xff` among the last ten, 190 to
199, where no level places anything; with none, nothing happens. The aim is the
bolts' (`effect_aim`, 0x190, one pass). The slot becomes category **5**, whose
death frees it (`0x80052b7c`); of the kind the list's word names; on the floor of
the one that threw, its flags +5 0, at the point and 0x1000 under it; awake
through `actor_wake`, whose turn off `rand` the thrower's three angles then go
over; its velocity the aim's; and its behaviour 0x1d switched in, or none
(+0xe `0xff`, +0x60 0) if its kind has none. Its home is whatever the slot held.
A creature with no record ticks all the same, off the zeroes at the bottom of
memory: it falls, a flash goes on. In the port: `actors.gd _make`,
`KFActorTable.spare` and `make`.

So a creature's fire ball, wind cutter, haze, lightning, flash, fire storm
or tornado is the player's own effect with the player as its target. The
census over all 28 levels: 37 arms in use, the bolts' 0x1f the commonest (28
kinds over 17 levels). Held to the game's own (`tools/effects.py
volley_check`, the effects' spawning arms the game's against the machine's,
every slot and creature): every volley alike.

The kinds only creatures throw, each against the game's own end to end as
the creature throws it (`foe-` parts of `spell_hit_check`):

```
0x20 0x25  a bolt drawn as model 0x2b with the creature's angles: a dart's
           flight (the player within the scale / 8, the tiles alone, a puff
           of two fifths of its speed), rolling 0x12c a frame
0x21       the same as model 0x2c aimed along its velocity, moving as 0x81
0x27       a spore drawn +0xe 0x80 (the spores' tick)
0x28 0x56  the fire ball's particle; 0x28 the fire ball's own tick, 0x56 one of
           its own with no height and the move always taken back
0x66 0x32  particle 0xa / 0x42 flying flat, turning 0x258 / 0x12c; 0x32
           scattered at birth (rand() * 20 >> 15 less 10 each axis) and
           growing 0x20 a frame; the tiles end them, anything else is struck
0x2a       Seath's bolt's model and size, through what it meets (struck once)
0x2c       model 0x3f rolling 0x190, a puff a frame
0x2f       model 0x40, the tiles ending it, anything else struck as it goes,
           its +0xe flickering 0..5
0x30 0x35  model 0x41 from 0x100 growing 0x20 a frame
0x31       the excellector's second's at 0x1770, its tick
0x33       stone with +0xe 0, its tick
0x34       model 0x3d, 0x1400 by 0xe10, turning 0x12c
0x2e       (arm 0x2e and 0x64) not drawn, 0xfa frames: on every odd count
           of seven a 0x2e thrown along its velocity, the x shifted by
           (rand >> 6) - 0x100; 0x2e is Seath's model at 0x2000 deep,
           becoming orladin's burst (0x58) where it hits
```

**The lob (arms 0x50 and 0x53, `0x8004fe48`).** Six passes over a target
that starts at the player: `lob_solve` (`0x80017210`, flag 0, a fall of 0xa
a frame, the speed 0x320) onto it from the point, `d` the level distance
(`vec_length_2d`) and `h` the point's height + 0x578 less the target's; then
the target is the player's place plus the player's last step at
`0x801b2600` times (the frames >> 6) (`0x800175a8`, a madd of halfwords, no
shift). A pass with no throw keeps the frames the last one found and
pitches 0x100. The frames begin as what the stack held at the routine's
`sp+0x98`, which tells where the player's step leaves it: -1, the count of
instructions `tile_collision` runs down to when the player's floor is asked
for, or 0x6a4, the player's height, when a push (`player_move`) had an
object's rectangle asked after it -- so out of reach of a pushed player the
arrow goes for where the push would have them 26 frames on
(`KFCollision.lob`). Then `effect_aim` at 0x320 with that pitch
and the spread 0xc00, and the kind spawned with the pitch and the yaw as
its angles, life 0x32, +7 0, +0x44 the point's height.

`lob_solve(flag, d, h, g, v, &t, &angle)` is the throw at speed v under a
fall of g onto a point d away and h above: `disc = (v v >> 6)^2 - (g g d >>
10)(d >> 2) - (g (v v >> 6) >> 3)(h >> 2)`; no throw (-1, nothing written)
when it is negative; the two times `((v v >> 2) - (h g >> 2) +- isqrt(disc
<< 4) << 2) << 1 / g g`, none when both are 0 or less; flag 0 takes the
smaller that is not past, 1 the larger; `t = isqrt(T << 14)`, the pitch
`vec_angle(((h + 2 g T) << 12) / (v >> 1) / (t >> 1), (d << 14) / v / t)`.
600 of 600 calls of the game's own (`tools/routines.py`), 456 of them a
throw.

**What the lob leads by is only the strafe.** `0x801b2600` and
`0x801b2604` are written by `player_horizontal` (`0x8002ec7c`) with the step
it ends on, whatever way it ends, and `player_walk` calls it twice a frame
-- the forward step along facing + 0x400 (`0x8002fda0`), then the strafe
along the facing (`0x8002fdb4`). So the lead is the strafe's step and the
height's (`0x801b2602`, `player_vertical`: 0, or the velocity in the rise,
the short drop and a clear frame of the fall); a player running straight at
or from the archer is not led at all.

The kinds (`effect_spawn` `0x80055a64`, 0x52 at `0x80055a5c`): model 5 (0x52
model 6), +8 1, +4 0x80, +0xc 0xff, the angles args[1] points at with no
roll, +0x46 the frames flown. 0x50, 0x51 and 0x53 fall (`0x80056ebc`): still
while +7 is set; the first frame the sound 4; the height off where it left
`+0x44 + vy t + (10 t t >> 1)`, t the frames flown; `effect_collide` at
radius and height 0x14 where it lands, then a half and a quarter step along
the level at the old height. 0x52 homes (`0x80057098`): while vx or vz is
above 0, `effect_seek` (0x12c at most, 0xa a frame, 0x30 within 0x2000,
turning 0x100, radius 0x14, 0x168 high, the cones 0x800); down `vy + 5 (t >>
1)`, asked where it lands and half way back. Both then (`0x8005701c`,
`0x800571e0`) move on, splash on water under it, and what they meet is
struck with 0x20000 on the code and they are gone; else +0xa the layer and
the angles along the velocity, the fall the change in height. 0x51 and 0x52
are the player's bows' (items 0x93 and 0x94 in `held_item_tick`); of the
creatures only level 16's kind 5 (model 104) throws one, 0x53, and none
0x50. Held to the game's own: `volley_check` with the step drawn at random
(a lead taken at `>> 7` instead fails 42 of 903), the `foe-0x50` and
`foe-0x53` parts 63 of 63 runs each.

**The list's words.** `actor_tick`'s fire (`0x80052484`) hands
`actor_animation_effects` more than the entry: for a plain entry (a vertex)
`a3` is a pointer into the list -- the entry plus the entries still to fire
this time, less one -- and for an `0x8002` its stack word `sp+0x18` points
just past the entry's three; the arms 0x55 and 0x76 read the halfword two on
from there. A `0x8003 n`, "skip n", is how a list keeps such words out of
the way: levels 17's and 26's casters (model 105) fire `0x8001 2, 0x9d,
0x112, 0x8003 1, 0xcf8`, two at once, both handed 0xcf8. The word at
`0x8018fac0` is `actor_tick_driver`'s loop index, the creature ticking.

**The charge (arm and kind 0x55).** The arm spawns (`0x8004fb38`) with no
velocity and three words: the creature's index, the vertex (a2) and the
list's word. The kind (`effect_spawn` `0x80055ac4`): particle 9 at 0x400,
+7 9 (held), +0x44 the creature, +0x46 the vertex, +0x48 the word, +0xe
0x40. Its tick (`0x800572d0`), held:

```
the creature (+0x44) not awake (+9 1) or not in its volley (op 0x19)   gone
else    on actor_vertex_point(vertex +0x46) off sub_8004eee0's point;
        +0x30 += 0x180 to 0x1800, all three scales; its velocity the step
        it took (low halves); effect_puff's puff back along it (-0x2bc,
        model 9, its size, rising 0x12c, life 3)
        the creature's clock (+0x18, unsigned) at +0x48 or past: thrown --
        sound 0x33 (0x800532d4), effect_aim at the player at 0x28a, the
        spread 0x400, **five passes**, +7 0, a life of 0x32
thrown  a puff (0x100, life 2), then the fire ball's own tick (0x80056910)
```

`effect_aim`'s last argument is how many passes: each but the last moves
the target to the player's place plus the player's last step (`0x801b2600`)
times the distance from the point over the speed (`vec_madd_s16`) and aims
again -- the volleys pass 1, the charge 5. `actor_vertex_point`
(`0x8004ede0`): `model_vertex` of `model_table[+1 + 0x80]` (MO.T's +1) at
the creature's animation and clock, each axis by +0x48..+0x4c, turned by
its angles with the yaw + 0x800; with no model `(0, -height/2, -radius)`
unscaled. Held to the game's own: `volley_check` (the arm from a plain
entry, its list word laid where the pointer reaches) and `foe-0x55`, the
creature put in its volley and its clock moving 0xb4 a frame -- **63 of 63**
runs, 1666 frames, 469 of them held and every one thrown; a throw one frame
late, one aiming pass and a growth of 0x100 fail 2, 62 and 63 runs. The
branch for a creature that has left its volley is read, not run. The port
has it (`effects.gd _tick_charge`, `_puffs`; `actors.gd vertex_offset`),
the self-test holding it to the Python (24 runs).

What is left is 0x76 (a creature made of the kind the list's word names);
in the port (`effects.gd volley_fire`, through `actors.gd`'s fire) it notes
itself and throws nothing.

### Shape 255 is the void

The grid's empty cells carry shape 255 in both layers, and every tool here,
and the port, read 255 as "no shape" and answered nothing. **`tile_collision`
reads it like any other**: the level's table of 256 offsets (the tools read
254) gives 255 the last eight bytes of the level's block -- a floor 32000
above the cell's base, so anything in an empty cell is under the floor: mask
4. Nothing walks into one, which is how 8075 of 8078 held; a bolt flies into
one and stops there, which is how the effect machine found it.
`tools/tiles.py` reads all 256 now, and `tools/collision.py`,
`tools/gdcoll.py` and `godot/collision.gd` keep the void shape; the numbers
above are unchanged.

**The creatures are drawn at their kind's scale.** `render_walk` hands
`draw_model_plain` the actor's +0x48, which `actor_copy_kind` fills from the
kind's +0x32: 0x1400 for level 0's kinds 0, 1 and 2, the commonest monsters, a
quarter larger than the port had them; 0x1800 and 0x1c00 for kinds 15 and 14.

### Where a creature may go, and which way it is drawn

**The fences.** `collide_query` (`0x80033f38`) has a flag the player never
passes: with bit 2 set, after the tile collision it looks at the layer
`tile_collision` read -- `collision_cell_layer`, `0x801e6468` -- and if that
layer's byte +4 has 0x40 it writes `0xfffe7960` over the surface and adds 1,
a wall, to the mask (`0x80033f94`). The player asks with 0x31; the creatures
with `collision_layers` (`0x8018faac`), which is 0x93 in eleven snapshots and
3 in two -- bit 2 either way -- from `actor_move_horizontal` and both of
`actor_move_vertical`'s queries. So those layers are walls to the creatures
alone: the invisible bounds that keep each in its own ground. Level 0 has the
bit on 977 of its 6400 cells, always on the second layer (byte 9); **5006 of
5006** distinct creature positions `emu/bp16.lua` logged stand in cells with
no fence at all. `tools/ai.py` (`fenced`, `creature_query`) and `godot/ai.gd`
have it; `coll00.json` carries a fence byte per cell, and the self-test holds
the port to the Python on 600 points around them. The surface query
(`collide_surface`) and the ledge test (`collide_wrapper_actor`) do not look.

**The turn it is drawn with.** `render_walk` (`0x80040c94`) hands
`draw_model_plain` the creature's +0x40, **+0x42 + 0x800** and +0x44, and
`draw_model_plain` builds `Ry Rx Rz` with the game's own `rot_matrix_y` (cos,
-sin / sin, cos) at `0x800166f4`. With that Y matrix a model's (0, 0, -1) goes
to (-sin yaw, cos yaw) under yaw + 0x800 -- the way `facing_vector` walks it --
so a model's front is its -z and the half turn is what faces it forward.
Flipping Y and Z into Godot's axes turns `Ry(a)` into a turn of `a` about up,
so the port draws a creature at yaw + 0x800; it had left the half turn out and
every creature walked and struck backwards. A kind with flag 0x20 (+0x28)
goes to `draw_model_plain` against **`identity_matrix`** with its angles
zeroed (`0x80040c34`) -- not unturned in the world, which this said and the
port did until 2026-12-25, but turned to the screen whatever the eye's turn,
as the particles are: models 66 and 67, on levels 4, 6, 9, 12, 14 and 15.
**Against the game's own** (`tools/routines.py creature_draw_cases`): the
creature loop over a1's first awake creature, run until `draw_model_plain`
has its matrix in the GTE, the flag set or not, the angles, the scale, the
place and the view strewn: **300 of 300** through `actors.gd
draw_transform_of` (which is `effects.gd draw_transform`'s matrices 0 and 4);
the flag drawn unturned in the world fails 157.

The other two angles: **+0x40 is the pitch** a flier tips by as it climbs
and dives (`sub_8004ed50`'s approach toward its target's, `godot/ai.gd`
"pitch"), and **+0x44** is `actor_spawn`'s 0 (`0x8004b880`) -- no store of
the creature code's writes it again. The port draws a creature by all three
now, through `loot.gd game_basis`, the same `matrix_from_angles` an object
is drawn by -- held to the game's own: **300 of 300** calls of
`0x800166f4` over random angles and the quarter turns, within 0.002 of its
fixed point (`tools/routines.py`, the self-test's `routines:`); the sine
table's own error is under 0.001, and a sign or an order wrong is out by a
whole one.

**The light it is drawn with.** `draw_model_plain` lights a model by the
lighting class of the cell it stands in -- byte `+4` of the cell on floor 1,
`+9` on any other (`0x8003e584`; for no matrix, the player's) -- and a
second class taken some of the way (`0x8003e690`): render_walk hands it a
creature's `+0x14` and `+0x16` (and an object's `+5` and `+0x10`). With a
second class (not 0xff) the colour matrix is blended toward the second's
(`sub_800171b0`: nine halfwords, `a + (b - a) * t >> 12`) unless the
second's `+0x50` is -1; the light matrix is the second's unless its `+0` is
-1; the fog's near and far are blended (`fixed_madd`) unless either of the
second's is 0xffff; the background (`+0x64..+0x66`, into RBK, GBK, BBK
shifted by 4) is blended unless the second's red is 0xff. The light matrix
is turned by the model's own (`matrix_from_angles`, the GTE's MVMVA of each
column), so the light stays where the world has it as the model turns. And
**every creature has a second class**: `actor_wake` (`0x8004b6f0`) gives it
`+0x14` 0x3e (a model under 0x32) or 0x37, `+0x16` 0x800 -- half the way --
and `+0x13` 0, or 7 for flag 0x80, which a flinch's or a death's end puts
back (`_untint`); the flash, a death and the fading move it toward 0x3b, 0x32
and the like. **Checked** (`tools/lighting.py --light`): the game's own
`draw_model_plain` run by `tools/mipsrun.py` over every snapshot from its
entry to the instruction after its last light register (`0x8003ec78`), the
floor, the place, the angles, the second class and how far at random: **840
of 840** runs, the light and colour matrices and the background in the GTE
and the near and far `fog_range_set` is handed; a model that leaves out the
second class fails 35 of 63, one that turns the light the other way 54 of
63. **In the port** a creature is no longer baked: `godot/light.gd`
(`KFLight`) is the same (the self-test 200 of 200, and its integer
`matrix_from_angles` 300 of 300 against the game's own), `actors.gd` hands
each shown creature's meshes the frame's light as instance parameters, and
`scroll.gd`'s shader lights each face by its normal as `tools/level3d.py
shade` does -- so a creature is lit by the cell it is in, flashes when it is
hit and fades when the game fades it. What render_walk's creature loop hands
the light -- the floor `+3`, the second class `+0x14`, how far `+0x16`, the
angles or for the flag 0x20 none -- is held to the game's own loop too
(`tools/routines.py creature_draw_cases`, the same 300 runs as the matrices,
half the places in level 0's cells whose floors' classes differ): the light
and colour matrices, the background and the fog's near and far, **300 of
300 exactly** (`actors.gd light_of`); the light turned without the 0x800
fails 124, the floor not asked 41, the flag's angles not zeroed 132. `coll00.json` carries `tile_look` and
each cell's two classes.

**An object's light.** render_walk's object loop (`$s0` is the record + 3)
hands the draw the record's `+0` as the floor, its place `+0x14`, the
angles `+0x24`, `+0x26` + 0x800 and `+0x28` (`0x80041360..0x80041384`), the
second class `+5`, how far `+0x10` (a signed halfword), and `+2` as the draw
flags, its 0x40 set or cleared by the view's bit 4 when `+3 & 1`. Then by
the type's `+3`: **0x40** -- the trees -- `draw_model_plain` against
`hand_matrix` with the three angles zeroed (`0x800413c4`), so the light is
the class's own matrix unturned, whichever way the tree faces the eye; **8**
`draw_model_lit` (`0x8003f304`), whose first class is always record 0 --
`tile_look` itself (`0x8003f458`, `0x8003f600`), never the cell's -- and
which returns before any light for a model whose bearing is behind the eye
(`ratan2` against the view's yaw); **else** `draw_model_plain`, by its
cell's class. No type in the table has `+3 & 8`, so every object the game
draws goes by `draw_model_plain`. And since the view table never carries
bit 0 (tools/view.py), a floor-1 object is never drawn by it: the `+4` arm
of the class is the creatures' alone, and `--light` is what holds it.
**Checked** (`tools/lighting.py --objects`): the game's own object loop run
over every level as its loader leaves it, the table its own
view_table_build leaves, a share of the records strewn about the eye with
their floor, `+2`, the tree and draw-regardless bits, the second class, how
far and the angles at random; each draw it calls run on to past its last
light register and the machine put back: **1757 of 1757** draws, the
routine, the light and colour matrices, the background and the fog's near
and far -- 1038 by `draw_model_plain` (430 trees), 719 by `draw_model_lit`,
1128 with a second class. Leave out the turn and 25 of 334 agree; leave out
the 0x800, 129 of 334.

*Withdrawn:* `tools/level3d.py` baked every object by the light matrix of
its cell's orientation (`+7 & 3`, which only `draw_tile` picks a matrix by)
on the model's raw normal, and never turned it -- the first 25-of-334 rule.
It bakes by `object_light` now (`object_shade`): 2589 of the 3626 objects
the game draws change colour, 144 285 of 345 546 faces by more than a tenth.
What is baked is the first frame's.

**In the port** the light is worked out at the draw, as the game works it:
`walk.gd light` takes every object node the build makes -- the ones that
stand (`sNNN`), the doors (`dNNN`), the trees (`bNNN`), the levers (`lNNN`),
the things lying about (`kNNN`), the ones freed (`fNNN`) -- and, a frame of
the game at a time, runs `KFLight.object_light` (held to `object_light_cls`,
200 cases in the self-test) over its record as the table holds it: the
cell's class by its floor, `+3`, `+5`, `+0x10` and the three angles. When
any of those or the light table changes (a look blended in, `lighttable.gd
gen`), the answer goes into the world shader's live parameters
(`KFLight.apply`, the same ones a creature's go into), and the shader sums
the GTE's light over the model's **raw** normal, which the build now leaves
unturned in the vertices. So a second class that moves (level 0's flicker on
object 158, level 4's charm fading object 141) and a door as it swings are
lit as the game lights them. The colour the build bakes stays in the
vertices, for no light table. `worldcheck.gd` holds the one to the other:
on level 0 every object node lit, and every vertex of the 283 records that
have taken no second class the baked colour, 87807 of 87807 (swap two
angles and 36234). The nodes loot.gd makes as the game runs -- a copy of a
hidden template named for its slot: a drop, a pedestal's key, a thing a
level's code makes -- walk.gd takes in as they enter the tree (`_added`) and
lets go with them (`_prune`), so they are asked of the view and lit where
they lie like every record, not by the class 0 at no place their template
is baked by (`worldcheck.gd _made_node`: a drop, taken in, drawn, lit, let
go). The lift doors, the gates, the levers and the traps are `lNNN` and lit
the same; the cells they draw over while away
are tiles. Still baked: the props (class 54).

Two things Godot does stood between the bake and the shader. It imports a
scene again only when the `.gltf`'s md5 changes, never the `.bin`'s beside
it. So a rebuild that moved only vertex data left the old mesh in
`.godot/imported/`, and the port showed it: level 0's objects were last
imported on 2026-11-16, through every relighting since. `tools/gltf.py` now
writes the buffer's md5 into the document. And compressed, its default
since 4.2, the importer packs a normal with its tangent and gives some back
wrong: (-0.707, 0, 0.707) came back (0, 0, -1), and 2076 of level 0's object
vertices were lit wrong by it. The project imports every scene uncompressed
(`level3d.py PROJECT`, `project()`).

**The draw flags** (`+0x13` of a creature, `+2` of an object, bit 0x80
masked off) choose `draw_model_plain`'s primitive walker at `0x8003eec4`:
bit 0x40 the near one (`model_prims_flag40`) -- cleared at `0x8003e440`
while the primitive buffer is within 0x7800 of its end -- else bit 4
`model_prims_semi`, which turns every primitive semi-transparent (codes 0x26
and 0x2e) and puts `flags & 3` in its page's rate (`tpage & 0xff9f | rate <<
5`): 0 half and half, 1 added, 2 taken away, 3 a quarter added; else
`model_prims`. Only a texel whose colour has STP blends -- and nearly every
colour of the creatures' palettes has it, 12355 of 12383 on level 0's
thirteen models, but not the face and the hands of level 4's model 21, a fifth
of it, nor a fiftieth of models 42 and 72 -- so a creature drawn so blends
nearly whole: a death's fading
(`+0x13` 5 and the class 0x32, added), 0x1f's melting, the 0x85 creature
coming in. Checked with the light (`--light`): the flags the game's own fork
reads in `$s6`, 475 of the 840 runs semi-transparent and 115 near. **In the
port** `light.gd semi_rate` is the fork (the self-test, all 256 flags) and
`actors.gd` puts each of a creature's materials' semi-transparent twins
(`scroll.gd semi_of`) in while it asks for one.

### A creature's animation

`tools/anim.py`, and `godot/anim.gd` for the port. The creatures have no
skeletons: `draw_model_plain` hands `0x800431e8` the model, the animation
byte +0xc (+0xd is the vertical state; 0x80 and up draws the model still), the
clock +0x18 and the vertex count of the model's first TMD object, and gets
that object's vertices for the frame.

An MO.T entry keeps, after the TMD's own offset at +8, the number of
animations at +4, a pose table at +0xc and an animation table at +0x10,
offsets from the entry's start. An animation is `u16 n, u16 0` and n offsets
to segments -- `u16 reverse, u16 length, u16 target pose, u16 count, count u16
start poses` -- and a pose is `s16 n` and n entries, an absolute `(x, y, z)`
for the next vertex or `0x8000, k` to leave the next k alone.

`0x80042cac` adds the segments' lengths until the clock falls inside one; the
factor is `((clock - start) << 12) / length`, `0x1000 -` it for a reversed
segment, 0x1000 past the end. The segment's start is the model's vertices with
its start poses written over them (`0x80042d70`, then `0x80042e34`) -- kept in
the actor's cache (the handle at +0x5c: +4 the animation, +6 the segment, +8
the target, +0xc the vertices) -- and `0x80042eb0` moves every vertex the
target pose names by `((target - v) * t) >> 12`, three at a time through
`ScaleMatrix`. Model 50's first animation is six segments of 0x2aa -- one turn
of the clock -- from its own vertices to pose 12, on to 13, back to 12 and
back again.

**Checked against the snapshots**: all 11 awake creatures with a cache hold
the segment and the start vertices this builds from their animation and
clock, and in 3 snapshots the scratch buffer at `0x801acb98` -- the last
creature drawn -- is the blend exactly, at the clock or one step before (the
snapshot fell between `actor_tick` and the draw). The port matches every
imported vertex back to its model vertex by position -- 70 167 of 70 167 on
level 0; the models put no two vertices in one place but for a pair in model
32 -- and moves them when the animation or the clock changes; the self-test
holds it to the Python on 288 frames. The normals stay: the game's poses move
only positions.

**The cache is twelve slots, and a frame can run out of them.** The handle
at +0x5c points into twelve slots of 0x14 at `0x801aab64` (+0 the age, +2
the model, +4 the segment, +0xc the buffer from the heap, +0x10 the owner's
handle). `render_frame` ages them before it draws anything
(`pose_cache_age`, `0x80043858`, once named `effect_timers_step`: every slot in use to 1), a
model drawn marks its owner's slot 2 (`0x800434f4`) or takes the first free
one (`pose_cache_take`: +0 0, marked 0xff at +4), a new model in a slot frees it
first, the heap full has `pose_cache_flush` free all twelve and ask again, and
`resource_sweep` -- `render_frame`'s last call -- frees what is still 1. So
a model drawn last frame keeps its slot through this one, and past twelve
the next asks in vain: `model_animate` answers 0, `draw_held_item` (which
asks first, before `render_walk`) draws no weapon, and `draw_model_plain`
and `draw_model_lit` (`0x8003ee60`, `0x8003fea0`) draw the creature or the
object unposed, off the model's own vertices. More than twelve animated
models in view, or a quick turn bringing new ones in while the last frame's
still hold theirs, leave some frozen in their rest pose for a frame or
more.

`godot/posecache.gd` keeps the twelve slots (`tools/posecache.py`: 120 of 120
runs of the game's own `model_animate`, `pose_cache_age` and `resource_sweep`,
13 796 models asked for, 1 791 in vain, slot by slot after every frame), and
the port's skins stand unposed where the game's would (`anim.gd animate`).
What it leaves out is the memory of the vertices: 77 KB of malloc's, which the
twelve largest animated models would overrun (94 KB) and which then has all
twelve slots freed at once (`pose_cache_flush`).

### The weapon in the hand

`draw_held_item` (`0x8003df50`) returns while the swing clock (`0x801b25a4`)
is -1, so the weapon is seen only in a swing. It draws `model_table[0x20]`,
which `sub_8002bdc0` fills when a weapon is equipped from **FDAT.T entry
0x62 + the weapon** (archive 4, `read_entry_b`) -- the MO.T wrapper again,
a hand and the weapon: weapon 0 is 441 vertices with one animation of eight
segments of 0x200, the whole clock. It is drawn straight into the camera's
space, with no view matrix: `RotMatrix` of the weapon record's +0x3c and its
+0x34..+0x38 as the translation -- (204, 130, 202) for the dagger, low and to
the right -- lit by the player's cell's class, and animated by
`model_animate` with the swing's phase (`0x801b25ae`) and clock. The port's
`godot/held.gd` does the same under the camera (`Rx(a) Ry(-b) Rz(-c)` once Y and
Z are flipped); the VRAM the port
builds holds the weapon's pages as the snapshot has them (0xd and 0xe exactly).

**Its light** (`0x8003df84`..`0x8003e0a4`): the class is the grid's byte at
`0x801d4468 + 800 * (z >> 11) + 10 * (x >> 11) + player_layer` -- the cell's
`+4` for layer 0, `+9` for layer 5, `& 0x3f` -- and that record of
`tile_look` goes into the GTE as it stands: the light matrix unturned (the
weapon is drawn in the eye's space, its `RotMatrix` only the rotation),
the colour matrix, the background `<< 4`, and `fog_range_set` its near and
far; no second class. `model_prims(0, 0x18)` then lights each face by its
normal. `tools/lighting.py held_light_check` holds that reading to the
game's own over every snapshot -- the player's place and layer at random,
half of them on a cell whose two layers' classes differ: 840 of 840 runs,
the GTE's registers and the fog's pair; put back, layer 5 for both fails
134. `held.gd _light` lights the weapon so, through the world shader's live
branch, its materials put over to it as a creature's are; until 2026-12-24
the port drew it with the level's class 0 baked in, whatever the room.

### The bows

Weapons `0x1b` and `0x1c` take their own path through `held_item_tick`
(`0x8002d304`..`0x8002d7b8`). `swing_start` begins a draw as it begins a
swing -- the clock 0, phase 0, the meter emptied -- but between draws the bow
path empties the meter and the pause (`.L19`) instead of refilling them, so
a bow never fills and its swing is never charged.

```
frame of the draw    what happens
first (clock 0)      an arrow out of inventory_a[0x93] (bow 0x1b) or [0x94]
                     (0x1c) -- the first array alone, no fallback to the
                     second -- spawned: effect_spawn(10, 0x42, 0x51 or 0x52,
                     player_pos, no velocity, the view's angles), its slot in
                     0x801b25a0 and +7 0x63 (on the string). Bow 0x1c costs
                     (5 rand >> 15) + 3 HP; the last of it is 0 and
                     player_throw(0). No arrow: 0x801b25a0 = 0 and the draw
                     goes on empty
every one            the clock += +0x1c (0x12c), to 0xfff; from +0x1e (0x800,
                     0xc00) the meter = (clock - +0x1e) * 5000 / (0xfff -
                     +0x1e), sound 0x60 the frame it leaves 0; else 0
                     the arrow on the hand's model: vertex +0x3a of
                     model_table[0x20] (model_vertex, the swing's phase and
                     clock) less +0x34 and +0x38 and plus +0x36, vec_rotate by
                     the view's angles less +0x3c and +0x3e and plus +0x40;
                     at the player's x and z plus that, its y plus the bob and
                     the crouch less 0x640; its angles vec_to_angles from
                     vertex +0x42, done the same, to it
attack let go        +7 0; the velocity direction_from_angles(its angles)
                     scaled (vec_scale) by 900 * meter / 5000; a life of 0x32,
                     +0x44 its height; phase 1, the clock 0
phase 1              the clock += 0x190; at 0xfff, -1 and the meter 0
```

The arrows' own flight is the creatures' lob's kinds' (FORMATS.md, "What a
creature's volley throws"): 0x51 falls, 0x52 homes on a creature in its
cone. The hand's models (FDAT.T 0x62 + 0x1b and 0x1c, 175 and 374 vertices)
have two animations each over the whole clock, the draw (segments of 682,
682, 682 and 2050) and the release (1365, 1365, 1366). Held to the game's own
(`tools/weapon.py bow_runs`, in `magic_check`): the bow's own model put into
the hand as `equip_weapon` puts it (FDAT.T into `0x801b2598`,
`model_install(0x20)`), random arrows, HP, view, bob and crouch, a draw of 1
to 39 frames and its loosing -- **1688 of 1688** frames with the swing,
`0x801b25a0`, the HP, the arrows, the throw and all 128 effect slots alike;
an arrow taken from the next vertex fails every draw that had one, a loosing
one step off in yaw every loosing. The port has it (`weapon.gd bow`,
`player.gd _bow`), and the self-test holds it to the Python on 60 draws.

### The player's blow

`tools/weapon.py`, and `godot/weapon.gd` for the port. `player_turn` starts a
swing on the attack button's edge once the pause after the last blow
(`0x801b24f3`) is over (`0x8002c040`, phase 0): the clock `0x801b25a4` at 0 --
it is -1 between swings -- the hit time `0x801b25a6` at the weapon record's
+0x1e, the sound time `0x801b25a8` at +0x2c, the meter kept in `0x801b2504` as
**the blow's strength** and emptied. `held_item_tick` (`0x8002d2a0`), last in
the controller, adds +0x1c to the clock a frame; the frame it crosses the hit
time the blow falls -- a pause of 10, the meter 0 -- and at 0x1000 the swing is
over. Between swings, with the button up, the meter refills after the pause at
`2 * min((stat << 6) / (+1 + 1) + 1, 5000)` a frame (`0x80029390`). The
dagger a new character holds (weapon 0): +0x1c 0x180, the blow on the 8th
frame of 11, refill 11 -- 214 a frame, 24 frames from empty.

The blow walks a quarter of `(0, 0, +0x1a)` turned by `vec_rotate`
(`Ry(facing) Rx(-pitch) Rz(0)`, each product through the GTE's `>> 12`; the Y
scaled by `(0xe10 - reach) / 1800`) four times from 0x320 above the feet, and
asks `actor_spot_taken` at radius 0x190 and height 0x258 with nothing let
through. The first creature is struck if the view's yaw is within its kind's
+0x16 of the bearing (250 for level 0's monsters, about 22 degrees) and its
own yaw within +0x18 of the bearing back (4096, always, on level 0).

`actor_take_hit` (`0x8004c668`) takes the eight offense ratings against the
kind's eight defences (+0x20..+0x2e) through `0x8004c5ec` --
`max(0, A - D) + A*A / (2D)` with `A = (attack + stat) * 16` for a non-zero
attack and `D = defence * 16` -- sums them to at most 0x68db7 and makes
`((sum * strength / 5000) + 0x80) >> 4` of it (the multiply by `0x68db8bad`
and the shift by 11 are the division by 5000) -- `sum * strength` a word,
the low half `mult` leaves (`0x8004c92c`), so past a strength of 5000 the
sum's cap no longer keeps it from carrying round to a negative; no caller
passes more than 5000. **Against the game's own** (`tools/routines.py
creature_damage_cases`): the routine run to the damage the level's hook is
handed, the stat, the attacks, the kind's defences and the strength
strewn, **400 of 400** against `weapon.gd creature_damage`, which took the
product whole until 2026-12-25 and missed 25 of them. The dagger at a full meter does
67 to a kind-0 creature's 200 HP; at half, 37. The level's hook at
`level_hooks+0x48` may change it -- level 0's zeroes the damage to actor slot
0x20 (kind 13) unless it kills. A blow of strength 2500 or more on a creature
with HP counts towards the stat, one in a hundred (`0x8002a074`). Then the HP
at +0x1a, which `actor_copy_kind` fills from the kind's +0x1a at waking (**69
of 69** awake creatures in 13 snapshots carry it):

* **at 0 or below**, `award_exp(kind+0x1e)` if it had any, and the kind's
  opcode-3 behaviour: dying (`0x800505a4`) runs its clock -- gold and an item
  drop at 0x800, not in the port -- then counts +0x70 from 0xf to 0x26 while it
  fades, and goes where its category sends it, as the death branch does;
* **else** the first of the kind's opcode-2 behaviours whose +0xc the damage
  reaches and whose chance +2 the roll `rand() >> 7` is under (0xff: always) --
  a **flinch** (`0x80050400`): the clock, and +0x70 from 0 through 3, tinted
  up to the clock's half and down to its end, then `actor_finish`.

Either way a kind lighter than 0xf0 (+2) is pushed away from the player's
point 0x3e8 above the feet: `isqrt(isqrt(dmg << 11)) << 10`, over the weight,
`<< 5`, over the weight again, at most 0x200, X and Z `>> 3`, Y `>> 6`, and
the creature goes into vertical state 0x10 -- a hop, which the shared tail's
`brake(accel << 1, 0xa)` carries while it is off the ground. The push
(`0x8004ccfc..0x8004ce70`) is held to the game's own stretch over strewn
damages, weights, points, places and heights (`tools/routines.py
knock_cases`): **400 of 400** against `weapon.gd knock`.

**Checked against the recording** `emu/bp25.lua` made -- swings at the air and
at creatures from the front and the side: **817 of 817** frames of the weapon
come out of the frame before (the clock, the meter, the pause, the hit and
sound times, the strength); **11 of 11** blows leave the HP, the flinch or not
(kind 1's opcode-2 record: 65 or more, always), the push and the vertical
state the model gives, at strengths from 214 to 5000 -- 10, 13, 28, 53 and 67
of damage; the probe from where the player stood reaches the creature on all
11; both kills give 11 experience. Two frames first came out wrong and named
the missing piece: **the USE button held** (`player_turn`, `0x80030010`) --
both meters 500 down a frame, their pauses 1 (60 when one empties), and
`damage_scale` (`0x801b24f8`, the K by which `damage_of_type` scales the
stat's share of the defence) 0x80 down to 0x400; let go, the magic meter
refills after its pause by `meter_gain(the five working skills' average, 0)`
and K climbs back to 0x1000. A new character's skills are [0, 0, 0, 0, 10]
(`new_character`: the table's +6, zero, and 10 more on the fifth), as every
snapshot has them. The self-test holds `weapon.gd` to the Python on 2336
cases.

### A creature takes a hit: actor_take_hit whole

`actor_take_hit` (`0x8004c668`) takes (slot, the striker's stat, eight
attacks, strength, flags, the striker's spell record, the point). The blow's
path (flags 0x50) is above; all of it (`tools/hit.py`):

```
nothing for models (+1) 0x6e, 1, 2, 0x1d, 0x16; a part (+0 3) passes the
  hit to the actor its +0x22 names
dying (op 3, +0x18 at 0x60c or past) or op 0x1a: nothing; op 0x15: +0x70
  to 2 if 0, nothing more; op 6: +0x70 to 2 if 0
flags & 0xc0 0x80 (a creature's) against +0x28 bit 0x100000: nothing
damage: creature_type_damage x 8 against the kind's +0x20.., summed to
  0x68db7 at most, * strength / 5000, + 0x80, >> 4; the level's hook
  (level_hooks + 0x48) may change it; 0 is nothing
HP left and flags 0x40 (the player's): 0x20 skill_practice(the record),
  0x10 at strength 2500 or more strong_blow
a blow (0x10) on op 0x13 with +0x70 0x10: no HP lost
a spell (0x20): +0x28 bit 0x40000 is immune; a kind with a behaviour 0x16
  whose yaw faces the point within 0x200 switches to it and loses no HP
the player's blow: weapon 0x1f rolls 0x80030c4c(rand * 9 >> 15 + 1) --
  hp_add_capped on the player: 1 to 9 HP back, to the most (in the port
  since 2026-12-24, player.gd drain_heal; the roll was made and dropped);
  weapon 0x20 takes all the HP of models 0x3b-0x3d, 0x3f, 0x42, 0x43,
  0x4f, 0x58, 0x59, 0x5b
HP left <= 0: award_exp(kind +0x1e) for the player's hit (flags & 0xc0
  exactly 0x40) on a creature that had HP; kill_flag and kill_count (story
  flags 0x79, 0x7a) for a model under 0x2b; opcode 3; HP 0
else: the first of its sixteen behaviours of op 2 whose +0xc the damage
  reaches and whose chance (+2: 0xff always, else rand >> 7 under it) comes
  up; one it does not reach sets +0x28 bit 0x200000 and +0x84 0
the push (tools/weapon.py knock) unless the kind's weight is 0xf0 or more
  -- a follower's handed to its leader, opcode 2 unless dying -- and +0xd
  0x10
```

**Against the game's own**, run over every snapshot's creatures with random
hits on every flag path (a behaviour 0x16 laid into some kinds, which no
snapshot's have), only the leaves stood in for: **1260 of 1260**, all 200
actors' bytes and every call out. The port's blow went without the kill
flags; `actors.gd take_hit_flags` is the whole routine now and the blow
goes through it: 400 of 400 in the self-test, the weapon's 2336 unchanged.

**`actor_attack_player`** (`0x800533e8`) is what an effect's hit is handed
to: code 0x80 the player (`player_take_hit`, the record's attacks and
effect, the strength as its scale); 0x10 the creature at `0x801e648c` --
nothing when the point is outside its back arc (`facing_test` against the
kind's `+0x18`), else the record's eight attacks at the caster's strength
(`sub_80053624`) into `actor_take_hit` with flags `+0 & 0xc0` and 0x20 (0x10
for code bit 0x20000), and code bit 0x10000 sets its `+0x28` bit 0x800. A
code with other bits -- a creature and a wall met at once -- does nothing.
**The fire ball end to end**, the game's own `collide_query`,
`actor_attack_player` and `actor_take_hit` over the snapshots, the balls sent
at their creatures: **84 of 84 runs, 988 of 988 frames**, all 128 slots and
all 200 creatures alike, 15 frames a creature struck, 11 killed
(`tools/effects.py fire_hit_check`). In the port a fire ball now hurts,
flinches and kills, practises the caster's fire and gives the experience.

### The levels' damage hook: entry 18

Once the damage is reckoned against the kind, `actor_take_hit` hands it to
the level's own code (`0x8004c990`: `level_hooks + 0x48`) with the creature,
the damage's word and the hit's eight attacks -- slash, blow and stab, then
the five magic types -- in `a2`, `a3` and six words on the stack. Three
levels have one:

| level | what it does |
|---|---|
| 0 | creature `0x20` takes no blow that would not kill it (the damage under its HP is 0) |
| 12 | creatures `0x32`, `0x33` and `0x34` take a hit with none of the attacks 4 to 7 as all their HP, any other as nothing |
| 26 | each of the twelve creatures `0x28`..`0x33` a hit marks -- story flags `0x62` and `0x63`, a bit each -- and takes nothing; a hit with attack 4 also lights the flames of the marked ones (`level_props`' `+2`, the view mask, 2; the unmarked 0) and the level's look at `0x140` for each lit (`0x801e86c4`, the look routine of "Withdrawn: the 108-byte records ..."), the light table reset and stepped and `sub_80030e14`. Then, and on a hit on any other creature, all twelve marked sets story flag `0x64` -- `sound_key_fits` the first time -- and runs `key_test_all(0xf1)`. Its entry 5 lights the same flames and look by the flags as the level comes in |

**Checked against the game's own.** `tools/levelin.py --hits` runs each
level's own entry 18 out of its overlay (`tools/mipsrun.py`, the look
routine, the light table, `sub_80030e14` and the sound stood in and logged)
over its creatures' slots and others, the HP, the damage under, at and over
it, the attacks with many 0, flags `0x60`..`0x64` with the twelve bits all
set now and then and the objects' locks strewn: **120 of 120** hits on each
level give the model's damage, calls and all of RAM but the stack (level
12's asking attacks 0 to 3, or level 26's attack 1, planted, fail). **In the
port** `KFLevelIn.entry18` is it, over `loot.gd`'s bytes with the creature's
HP put in (`actors.gd _level_hit`, from `take_hit_flags`, which the three
hits -- the blow, a spell, an area's strike -- hand their attacks now); the
flames' masks reach `props.gd` (`set_mask`), the locks `key_test_all` opens
the objects, the look the light table. The self-test holds it to the model's
hits (entry 18, 72 of 72). Level 0's was `KFWeapon.guard` before, which no
longer takes part.

### Stone and wind cutter

Two more of the attacking spells' effects, each held to the game's own code
end to end the way the fire ball is -- `collide_query`, `actor_attack_player`
and `actor_take_hit` the game's, the stones and cutters sent at the
snapshots' creatures at their arms' speeds (`tools/effects.py
spell_hit_check`):

```
stone (6)        model 0xf (model_table 0x37), +0xe 0x40, life 0x46, its
                 sound 0x32. Flying (+0x44 0) it spins its pitch 0xc8 a
                 frame, effect_move at 0x1f4 / 0x1f4 turning 0xfa; the first
                 hit strikes (sub_800537e8), steps it back and drops it from
                 vy -0x64, falling 0xd a frame (+0x44 1); the next hit
                 strikes again and it lies (+0x44 2): +9 5, +0xc 0x32, its
                 +0x12 from 0x400 up 0x100 a frame, gone at 0x1000. A splash
                 a frame in the water (sub_80056268: one kind 0x70 within
                 0x1f4 under the surface).                 63 of 63 runs
wind cutter (0xd) effect_setup(0xd, 0x1400, 5), its sound 0x2b, life 0x2d,
                 the view's yaw, scale 0x1800 / 0x1000 / 0x2000; flat
                 through effect_move at 0xb4 and the height's top bit, its
                 yaw turning 0x2bc a frame; each thing it passes it strikes
                 once -- +0x44 latches, a clear frame unlatches -- and the
                 tiles (any of the hit's low four bits) end it.  63 of 63
```

In the port both fly, hit and splash as the game's (`effects.gd`), 150 of
150 runs of the machine in the self-test.

### Haze, shudom, walwind, and the strike on the creatures

Three more, two of which leave children behind, and the children strike an
area rather than what they meet -- `effect_strike`'s creature half,
`0x8004ceac`, which no effect before had used:

```
haze (0xb)       particle(0x16, 0x1000, 5), +0xe 0xc0, life 0x46; its sound
                 0x94 only when its second argument is 3. effect_move at
                 0xb4 with no height and no turn; each thing it meets it
                 strikes once (sub_800537e8, +0x44 the latch a clear frame
                 lifts), and the tiles end it. No splash.
shudom (9)       model 0x33, +9 5, scale 0x4b0, the view's yaw (the eight
                 bytes args[1] points at, pitch and roll then zeroed),
                 level (+0x3a 0), life 0x96, its sound 0x92, +0x46 the
                 view's yaw again. effect_move at 0xfa and the height's top
                 bit; it strikes nothing itself, the tiles end it; when its
                 count (+0x44, 0 its first frame) is 12, 18, 24 ... -- the
                 game asks 11 or more and a multiple of 6 -- a ring (0x5e)
                 at its point with +0x46 as the ring's yaw.
  ring (0x5e)    model 0x1e, +9 0, life 0x1e, its sound 0x26, scale 0xa
                 growing 0xc0 a frame in x and z; from 0x300 it strikes the
                 creatures from its point 0x3e8 lower, between 15/16 and 9/8
                 of its scale, mode 0x8002; past 0xc80 gone -- 17 frames.
walwind (0x11)   shudom's but model 0x32, scale 0xbb8, sound 0x98; it
                 strikes what it meets every frame (no latch); at counts
                 20, 30, 40 ... (16 or more, a multiple of 10) a wave
                 (0x59) at its point, falling
                 at 0x54 a frame (the velocity's fourth halfword the
                 stack's).
  wave (0x59)    model 0x1f, +9 5, a grace of 5, life 0x50, scale 0x28 x
                 0x7d0 x 0x28, turning 0x140 a frame. Falling (+0x44 0)
                 through effect_move at 0xb4 until the tiles stop it (its
                 sound 0x27), up 0xa0 once (1), then growing 0x280 a frame
                 (2): from 0x300 it strikes the creatures between 29/32 and
                 35/32 of it, mode 0x800; past 0x36b0 gone.
```

**The wave's last strike is nobody's.** The arm frees the slot (`+0 0xff`)
*before* it strikes in that frame, and `effect_strike` reads its bits from
`+0`: bit 1 strikes **the player** (`effect_hurt_player` mode 0x800, the
player between 29/32 and 35/32 of 0x3728 -- 12796 to 15443 -- from the
wave's middle, heights overlapping), bit 2 the creatures with flags `0xff &
0xc0 | 0x20` = 0xe0, which practises the caster's skills but, not being
exactly 0x40, gives **no experience for a kill**.

**The strike on the creatures** (`0x8004ceac`, from `effect_strike` when `+0`
has bit 2): (point, near, radius, mode, edge, the caster's strength, the
record's eight attacks, scale, flags `+0 & 0xc0 | 0x20`, the record). Every
creature awake (`+9` 1) but the one acting, by its distance from the point:

```
0x8000   in_range_3d(point, radius, its place, its radius +0x1c, height +0x1e)
0x8001   the same, a point above its top (y less its height) missing
0x8002   the same, and missing when ratan2(dz, dx) lies within 0x40 of both
         the point's fourth word + 0x400 and - 0x400 -- 0x800 apart, so never
other    in_range(its place, the point, radius, its height, the mode as the
         asker's height): a flat ring with the heights overlapping
```

not nearer than `near` (FAR, -0x98967f, always is), then `actor_take_hit`
with the scale falling to `edge`/0x1000 at the rim exactly as
`effect_hurt_player`'s (`scale & 0x7fff`, the quotient's low half) and the
point -- none when the scale has bit 0x8000. `effect_hurt_player` takes the
same modes for the player: 0x8001 a point above the player's top (y less
0x6a4) missing, any other mode `sub_8002b8d8` -- `in_range` from the
player, height 0x6a4.

**Against the game's own**, sent at the snapshots' creatures at their arms'
speeds with the game's `collide_query`, `actor_attack_player`, `actor_take_hit`
and `effect_hurt_player`, all 128 slots and all 200 creatures every frame
(`tools/effects.py spell_hit_check`): haze **126 of 126** runs, 4098
frames, 8 with a creature struck; shudom **126 of 126**, 6582 frames, 111
struck, 39 killed; walwind **126 of 126**, 7939 frames, 425 struck, 76
killed and **the player struck 40 times** -- each a wave's last frame, the
only strike of these with bit 1 in `+0`. The port has all five
(`effects.gd`), and the strike as `actors.gd strike_area`: 400 of 400
cases of `strike_creatures` in the self-test, every mode, every creature
after; the machine's runs 222 of 222.

### Earth wave, bortecth, and a creature held

```
earth wave (7)   cast with +0 0x43 at the player's feet and (0, 0x1000,
  -- and 0x16,   0x100, 0x1000, 1): model 0xe, +0x44 how far (0x1000),
  the same arms) +0x46 how fast (0x100), +0x48 the strike's scale, +0xe the
                 last << 6; its sound 0x23. A ring growing +0x46 a frame;
                 from 0x300 it strikes between 4 * (size - 0x100) and
                 4 * size - 1 from its point 0x3e8 lower, mode 0x7d0 (a flat
                 ring, heights overlapping), edge 0x1000; gone past +0x44 --
                 17 frames. Bit 1 of 0x43 strikes the player too, who stands
                 at its middle, always nearer than it reaches.
bortecth (0xc)   put down at the creature in sight (its feet), else ahead;
                 effect_setup(0x1f, 0xaf0, 5), +0x32 0x1400, life 0x3c,
                 +0xe 0x80, its sound 0x95. Its first frame asks
                 collide_query(its point, 0x400, its scale 0xaf0, 0x30) --
                 the creatures and the objects; a creature alone (the mask
                 exactly 0x10) is handed actor_attack_player (sub_800536f8)
                 with code 0x10010, 0x1388 and no point: the hit, and +0x28
                 bit 0x800. Then its child, 0x65, with collide_actor. It
                 turns 0x1a4 a frame.
  hold (0x65)    effect_setup(0x20, 0x1b58, 5), +0x32 0, life 0x3c, +0xe
                 0x40, +0x46 the creature. Rising 0x1b8 a frame while its
                 count is under 12, a puff (0x6f) a frame from 12 to 47 --
                 its velocity ((rand << 9) / 0x7fff - 0x100, -(rand << 8) /
                 0x7fff, the first again) -- and from 48 sinking and
                 clearing the creature's bit 0x800. It turns -0x190 a frame.
```

**The hold** is `actor_tick`'s: a flinch (op 2) at its sub 2 or past with
`+0x28` bit 0x800 runs no `actor_clock` (`0x80050438`), so its second half
waits; a death (op 3) at sub 0 with its clock at 0x400 or past goes straight
to the tail the arms share (`0x8005063c` to `0x80052c14`) -- no clock, no
drop, no brake -- until it is let go. So bortecth's creature, if the hit
flinches it, stands frozen mid-flinch for 48 frames; if it kills it, its
death stops at the clock's 0x400 and the drop waits. Against **the game's
own `actor_tick`**, run by `tools/mipsrun.py` on every snapshot's awake
creatures put into a flinch or a death at three subs and clocks, held and
not (`tools/ai.py hold_check`): **1680 of 1680** frames, 560 of them held
-- the clock, sub, opcode, phase and step, and the held death's velocity and
place. The self-test holds `ai.gd` to it on level 0's, 1500 of 1500.

Both spells end to end the way the others are (`spell_hit_check`):
earth wave **126 of 126** runs, 2142 frames, 102 with a creature struck, 73
killed; bortecth **126 of 126**, 7686 frames, 208 with a creature changed
(the hit, the hold, the letting go), 98 killed. The port has the four kinds
(`effects.gd`, 270 of 270 machine runs in the self-test) and the hold
(`ai.gd`).

### Meteor

```
meteor (0x5f)    cast with +0 0x43 where the creature will be (or ahead),
                 and (0): model 0xf, life 0x2d, +0xe 0x80, scale 0x1000,
                 its sound 0x2d. Its spawn keeps that y at +0x48, moves the
                 point to x - 0x514 + (rand * 2600 >> 15), z the same --
                 back to the target if collide_wrapper_actor(that, 0xa,
                 0xa) finds tiles there -- then 0x9d8 back in x and z and
                 0x4000 up: falling (0x64, 0x28a, 0x64), 26 frames to the
                 ground.
                 Each frame it moves, turns 0x100, and asks collide_query
                 (0xa, 0xa, 0xb0: the creatures, objects and the player).
                 Meeting none, collide_surface(x, +0x48, z, 0, 0): above the
                 floor six puffs (0x6f) behind it, its velocity >> 3 times
                 6 down to 1 at scales 0xb86 down by 0x15e; at the floor or
                 past it, set on it. Then the impact: what it met handed to
                 actor_attack_player (sub_800537e8; the floor's 0 does
                 nothing), a blast (0x5a) with its own +0 and (0, -0x20, 0),
                 0x640, 0x64, 0x800, four puffs within 0x1f4, and gone.
  blast (0x5a)   model 0x1e, scale 0xa, +0x44 0x640, +0x46 0x64, +0x48
                 0x800, its sound 0x23: earth wave's ring, its two sizes
                 kept apart, turning 0x200 a frame -- from 0x300 a strike
                 between 4 * (size - 0x64) and 4 * size - 1, mode 0x7d0,
                 for nine frames. With +0 0x43 it strikes the player too:
                 a meteor that falls by the player hurts them.
```

Against the game's own end to end, sent at the snapshots' creatures
(`spell_hit_check`): **126 of 126** runs, 4924 frames, all 128 slots and all
200 creatures alike -- the landing point blocked 20 times, 63 meteors on the
floor, 57 on a creature, 6 on an object, 63 killed, the player struck once.
The blast's velocity's fourth halfword is the stack's (the arm writes
three), which the check takes from the game's as it does the puffs'. The
port has both (`effects.gd`, with
`collide_wrapper_actor` and `collide_surface` for the effects), and the
lead's tile test in `player.gd` now asks the tiles instead of answering no.
`tools/level3d.py` now exports the models all these effects draw
(`model_table[+3 + 0x28]`: 0x34..0x37, 0x3e, 0x44..0x48, 0x5a, 0x5b), so the
port shows them -- at their place, angles and scale, as `effects.gd`'s draw
does for every effect, without `+0xe` and the light.

### Orladin

```
orladin (0x15)   sent at 0x104 like the fire ball: particle(0x37, 0x1800,
                 5), life 0x78, +0xd 1, +0xe 0x40, its sound 0x9a. Each
                 frame a puff (0x6f) where it was -- its velocity three
                 rands, (rand << 5 >> 15) - 0x10, 0x1a90 shrinking 0x3e8, a
                 life of 4, model 0x25 -- then effect_move at 0xb4 with no
                 height and no turn. The tiles (the hit's low four bits) end
                 it; meeting a creature (0x10) -- and it goes on through, so
                 a creature it is still inside is met again the next frame
                 -- it leaves two bursts (0x58) where it is, with +0 0x43,
                 one sized 0 and one 0x80, its sound 0x25, and sixteen rays
                 (0x5b) 0x4b0 above it, a sixteenth of a turn apart, flying
                 out at 45 * sin >> 9 -- 360 a frame. It strikes nothing
                 itself.
  burst (0x58)   effect_setup(0x15, 0, 5), its size the argument, life
                 0x2d, +0xe 0x40. sub_80056134(0x4000, 0x600, 0x80, 0x400,
                 0x8000): all three scales 0x80 larger a frame, a strike
                 between 4 * (size - 0x80) and 4 * size - 1 from its point,
                 mode 0x8000, edge 0x400; gone at 0x600 -- the two shells
                 interleave, eleven and twelve frames. Then fire resist's
                 mark's tail: it turns 0x40 a frame. With +0 0x43 it strikes
                 the player too: orladin cast at a creature beside the
                 player hurts them.
  ray (0x5b)     model 0xb, +8 5, +9 5, scale (0x1000, 0xc00, 0x1000), life
                 0x14, +0xe 0x40. Out by its velocity while its life is 10 or
                 more, back by it and 0x200 taller after, +4 flickering 0x80
                 and 0x81 by the life's low bit; it strikes from a step ahead
                 within its scale, mode 0x8000 -- but its +0 is 0, so it
                 strikes nothing.
```

Against the game's own end to end, sent at the snapshots' creatures
(`spell_hit_check`): **126 of 126** runs, 5549 frames, all 128 slots and
all 200 creatures alike, 32 frames with a creature struck, 24 killed. The
rays' velocity's fourth halfword and their point's fourth word are the
stack's, which the check takes from the game's. The port has the three
kinds (`effects.gd`: 318 of 318 machine runs in the self-test) and draws
their models.

**`in_range_3d` answers 0 within the target's own radius.** The first run
of orladin's bursts disagreed with the game on 10 runs of 126: a burst
struck a creature the model passed over. `0x80016fb4` returns the length
less the target's own radius only when the length is past it
(`0x80017090`: `slt own, ln`, else `move $v0, $zero`), and 0 inside; the
model returned the difference, less than 0, which a strike with `near` 0
-- the burst's first shell -- reads as nearer than its inner edge. Every
strike before had `near` at FAR or met the creature from outside its own
radius, so nothing had shown it. Fixed in `tools/effects.py` and
`godot/collision.gd`, and the routine is now in `tools/routines.py`: **600 of
600** calls of the game's own, 158 of them inside; no number above moved.

### Tornado

```
tornado (0xf)    two a cast, at 0x12c, 0x540 lower than the cast point and
                 level (the arm zeroes the velocity's y); args[2] 0 and 1.
                 +2 +3 8, +9 5, life 0x32, scale (0xc80 + 2000 i, 0xc80,
                 0xc80 + 2000 i), the yaw i << 11 -- the second 2000 wider
                 and turned half -- +0xd 1, +0xe 0x40; the first its sound
                 0x96. The view's angles it is handed are not read.
                 Each frame effect_move at 0xb4, no height, no turn: the
                 tiles (the hit's low two bits) take the move back and free
                 it; what it meets it strikes once (sub_800537e8, +0x44 the
                 latch a clear frame lifts). Then effect_strike about its
                 point, radius scale x / 8 (400, 650), mode its height / 2 --
                 0x640, in_range's asker's height -- edge 0x400; a puff
                 (0x6f) a frame, its velocity three rands over 0x7fff; a
                 splash in the water (0x2000, 0x1f4); it turns 0x15e.
```

**Its strike point is a stack leftover.** The arm adds to its point the
three halfwords at `effect_tick`'s `sp+0x50` and only afterwards writes
them, with its puff's velocity. Nothing else in `effect_tick` writes there
and `effect_driver` calls nothing else, so within a frame the second
tornado's strike is offset by the first's puff velocity (up to 0x100 each
way); the first of a frame reads what the rest of the game's frame left on
the stack. `tools/effects.py` keeps the three halfwords in RAM where the
check's run of the game keeps them (`0x801fbc70`); the port works the first
of a frame out ("What the walking leaves at `sp+0x28`", under Flash). With
creatures about it may be far from the tornado: 10268 back along z once one
has walked where another stands.

**A tornado that meets a wall strikes the player.** Freed, its `+0` is
0xff, and the strike in the same frame reads bit 1 from it:
`effect_hurt_player`, the player within 400 or 650 in the plane, the
heights overlapping. The cast point is some 400 ahead, so a tornado cast
into a wall at close quarters hurts its caster.

Against the game's own end to end, both of a cast sent along the ground at
the snapshots' creatures (`spell_hit_check`): **126 of 126** runs, 4067
frames, all 128 slots and all 200 creatures alike, 7 frames a creature
struck, 6 killed, and **the player struck twice**, each by a tornado freed
on a wall (`0x8002b2fc`, in `effect_hurt_player`). The port has it
(`effects.gd`, 342 of 342 machine runs in the self-test) and draws its
model (0x30).

### Fire wall

```
fire wall (1)    five a cast, three frames apart, sent at 0x23a from
                 (-2000, 1600, 1000) turned by the view, 1000 further right
                 each shot. Model 0x28, +9 5, +4 0, scale (0x7d0, 0xa,
                 0x7d0), the view's yaw (args[1]; pitch and roll zeroed),
                 level, life 0x78, +0xd 1, its sound 0x31.
                 Each frame effect_move at 0xb4 and the height's top bit --
                 a wall does not stop it -- and a creature it meets struck
                 (sub_800537e8) every frame it is met. Then effect_strike
                 about its point, radius scale x / 4, mode its height (an
                 in_range asker as tall as it is), edge 0x400. Rising (+0x44
                 0) 0x1f4 a frame and 0x230 wider until 0x1069 tall,
                 standing three frames (1), sinking at the same rates (2),
                 gone under 0x64 -- 20 frames; turning 0x1f4 a frame
                 throughout. A puff (0x6f, model 0x1c) a frame, its
                 velocity (0, -0x64 - 100 rand >> 15, 0) and +0x46 2.
```

**The same stack leftover as tornado's**, at `effect_tick`'s `sp+0x170`:
flash's, fire storm's and fire wall's arms write their puffs' velocities
there, and fire wall reads it for its strike point before writing its own --
a segment's strike stands off by the last writer's puff, the segment before
it in the slots. The machine keeps the whole frame (`TICK_SP`, `0x801fbc20` in
the check's run) and the port its own copy (`tick_frame`).

**The frame's first segment reads what the creatures left.** `game_main` calls
`actor_tick_driver` and `effect_driver` one after the other at the same depth,
and `effect_tick`'s `sp+0x170` is 0x170 under both: where the query of
`actor_move_vertical`, the end of every creature's turn, saves `actor_tick`'s
registers. The last creature awake decides the words:

```
                      sp+0x170                   sp+0x174
on the ground         its kind's record          its own record       collide_surface's $s2, $s3
falling (+0xd 0x10)   its kind's record          $s7: 0, or          collide_query's $s6, $s7
                                                 player_pos (op 0x84)
a part on its leader  the leader's matrix, the   its own record       matrix_from_angles' last
                      last of its nine                                entry; model_animate's $s3
```

A record's address is 0x8018xxxx, so the strike's point is 0x8018 -- 32744 --
up, or for a part some 14 000 to 32 000 off along z: at nobody. With no
creature awake the words are the player's query's, and there is no creature to
strike. Read off the game's stack beside the port's in 3462 frames
(tools/worldframe.py).

Against the game's own end to end (`spell_hit_check`), one segment sent at
the snapshots' creatures: **126 of 126** runs, 3780 frames, all slots and
creatures alike, 7 frames a creature struck, 2 killed. The port has it
(`effects.gd`, 366 of 366 machine runs in the self-test) and draws its
model (0x50).

### Fire storm

```
fire storm (2)   three a cast, sent at 0x1f4, handed the creature in sight
                 (its slot; 0xff none) and the shots left. particle(9,
                 0x1b58, 5) -- the fire ball's model, larger -- its velocity
                 jittered (rand >> 8) - 0x40 each way, life 0x50, a grace of
                 3, +0xe 0x40, +0x44 the target; the last of the three its
                 sound 0x2d.
                 At a creature it homes on its middle (y less half its
                 +0x1e): effect_home at most 0x1c2 a frame, slowing within
                 0x64; at the player (0xfe -- a creature's: arms 2 and
                 0x57 of actor_animation_effects, 0x8004fa60, aim it with
                 effect_aim at 0x190 and spawn it with +0 0x83, so its
                 burst asks after the player too) on the eye, 0x1f4,
                 within 0xbb8; with none
                 (0xff) it falls, 0xa a frame faster, through effect_move.
                 Meeting anything (radius 0xa, the height's top bit):
                 collide_mask struck (sub_800537e8), six puffs (0x6f) about
                 it, five splashes in the water (sub_80056580), gone. Else
                 from its seventh frame a puff a frame behind it.
```

**`effect_home`** (`0x80055f74`): from the point to the target,
`vec_length_3d` (`0x80016c44`: each axis >> 3, squared, summed, the game's
root, << 3); -2 when that is not past its `reach` (0 here); within `near`
the velocity to three quarters (`fixed_madd(0, v, 0xc00)`); then
**`effect_steer`** (`0x80055bd8`) along the direction, each axis << 12 over
the length: the velocity plus `vec_scale(accel, dir)` (0x3c), cut to `most`
by `v * most / length` when longer, the point moved, and `effect_collide`
there -- -1 met, 0 not. Neither turns the velocity's half-step or the
layer as `effect_move` does.

**`collide_mask`** (`0x801e6488`) is `collide_query`'s answer, stored again
at its end on every call (`0x80034148`), and what fire storm's burst hands
on -- not the -1 its own move returned.

Against the game's own end to end (`spell_hit_check`), sent at the
snapshots' creatures, now and then at the player or at none: **126 of
126** runs, 4881 frames, all slots and creatures alike, 17 killed. The port
has it (`effects.gd`, 390 of 390 machine runs in the self-test, the three
targets among them).

### Flame

```
flame (4)        sent at 0xfa from (0, -512, 2000): model 0x29 -- a head,
                 its one animation run by +0x14 -- scale 0xbb8, the view's
                 angles, pitch and all; life 0x96, +0xe 0x80, its sound 0x90.
  +7 0, flying   effect_move at 0xfa and the height's top bit; the clock
                 +0x14 0x80 a frame. With a creature marked (+0x44 its slot,
                 +0x45 shots left of five) a fire ball (kind 0, +0 the
                 flame's) from the head's vertex 0 at the creature's middle,
                 0x320 a frame (sub_80016044). Else one frame in sixteen
                 (rand < 0x800) sub_8004d3c4 from its point along its angles,
                 within 0x61a8, cones 0x320 and noise 0x200 -- a rand for
                 each creature in the cones -- marks the one it finds, five
                 shots. Then one in thirty-two (rand < 0x400), within
                 0x7530: two breaths (sub_800561d8) from vertices 0x2f and
                 0x32 -- kind 0x6e, the empty arm: the slot set up, freed,
                 its +7 written 2, nothing more.
  the burst      meeting anything, or with its life under 2: splashes (8,
                 0x190, 0x8000), a second flame with +0 | 3 and +7 2, its
                 sound 0x27, and it bursts: +7 1, model 0x15, scale 0, a life
                 of -1, +0 | 3 -- effect_grow(0x4000, 0x800, 0x4b, 0x400,
                 0x8000) a frame and a turn of 0x40, 28 frames. The second
                 counts +7 2, 3, 4 and at 5 bursts the same: two shells, three
                 frames apart. +0 | 3 strikes the player too.
```

**The head's vertex** (`sub_80053af4` through `sub_80053a0c`):
`model_vertex` (`0x8004352c`) -- the creatures' `actor_vertex_point` routine -- on
`model_table[+3 + 0x28]` with the animation `+4` and the clock `+0x14`;
each axis times its scale (`+0x30..`), `vec_rotate` by the angles with the
yaw a half turn on, plus the point. The model is the resident bank's
(FDAT 97 block 10, `tools/modelbank.py`) in MO.T's wrapper:
`tools/anim.py load_bank`, exported for the port as key `0x20051`.

**`model_vertex`'s other way** (2026-12-14). For an animation of `0x80` and
up it does not pose the first object: it reads object `anim & 0x7f`'s own
vertex table out of the model's TMD -- the object list's 28-byte entries
from TMD `+0xc`, `+0` the table's place and `+4` its count, from the list's
start -- with no bound on the object or the vertex; a model with no
animations (`+4` 0) reads object 0's own the same way. Every creature model
in the snapshots has one object; the resident ones below `0x68` up to four
(`0x28`..`0x2a`, `0x31`, `0x33`, `0x63`), whose objects past the first carry
the first's vertices on the disc. Held to the game's own over every
snapshot's models, those objects' vertices strewn so the one chosen shows
(`tools/anim.py vertex_check`, 1260 of 1260, 1196 of them an object's own);
the port's `KFAnim.vertices` reads the exported objects (`objects` in
`animNN.json`), and the self-test holds it on model `0x28`'s four, strewn.

**The empty arm.** 35 kinds' arm of `effect_spawn` is `0x80055b18`, which
frees the slot it was handed after the common setting up -- so a spawn of
one takes and writes a slot and leaves nothing running. Flame's breaths are
the only such spawns the spells make; meteor's own kind, 8, is another of
them (player_action spawns 0x5f for it).

Against the game's own end to end (`spell_hit_check`), sent at the
snapshots' creatures: **126 of 126** runs, 9004 frames, all slots and
creatures alike, 145 frames a creature struck, 76 killed, **the player struck
148 times** -- the bursts of flames that met a wall near the cast. The port
has it (`effects.gd`; 558 of 558 machine runs in the self-test now, the export's
stand-in world letting flame fly long enough to look, shoot and breathe),
and `sight` (`player.gd`) takes the noise now.

### Lightning

`player_action`'s arm for lightning bolt (spell `0x13`) sends kind `0x71`
level -- the velocity's y zeroed -- at `0x258`, and hands it how many frames
to fly level: the creature in sight's distance over 600, less 8, at least 2,
or 10 with none. The creatures' `0x7d` and `0x81` take the same tick.

```
lightning (0x71)  particle 0xa, 0x800 across (0x7d, 0x81: 0x1000), +0xe 0x40
                  (0, 0xc0); life 0x64, +0x44 the level frames; sound 0x2e.
  +7 0, level     effect_move at 0x32, the height's top bit, turning 0x12c a
                  frame; +0x44 counted down, at 0 it falls (+7 1). The tiles
                  stop it: the move taken back, the level speed zeroed, +7 1.
  +7 1, falling   0x46 a frame faster, the level speed by 0xbb8/0x1000 a frame
                  (fixed_madd). The floor under it is the nearer (higher) of
                  collision_surface and surface_plane_18 as the last query
                  left them; with it 0x1b58 or more below -- over a drop -- it
                  strikes at once, and else when the tiles stop it (the move
                  taken back, collide_surface asked at 0x32).
  the strike      +7 2; at (x, the floor, z): a bolt (0x72; 0x7e, 0x80) with
                  +0 | 3, as high as it fell, and an earth wave (0x16, earth
                  wave's own arms) with its +0, half that far at a sixteenth
                  of it a frame, scale 0x800 -- both handed effect_tick's
                  sp+0x160 for a velocity, which the puffs below leave.
  +7 2            shrinking 0x80 a frame, gone at nothing.
  every frame     of 0 and 1, four puffs where it is, each axis (rand >> 7)
                  - 0x80 (0x800, -0x80, 5, 0xc, 0, 1, 1).
the bolt (0x72)   particle 0xb at 0x1000, its height +0x32, twelve frames.
                  Its first three (+7 0..2) a sphere (0x13; 0x29, 0x2d) with
                  +0 | 3, its limit a quarter of game_sqrt12(game_sqrt12(h *
                  (h * h >> 12))) >> 3 -- the height to the three quarters --
                  and a velocity from sp+0x168. Flickering (+4 0x80, 0x81) and,
                  while +7 is under 9, a flash of light: sub_8003456c((0xc8,
                  0xb4, 0xa0), 0, 0x7d00, k) when the player is nearer than
                  0x7d00, k = (sin(+7 << 8) / 2 + 0x400) * (0x7d00 - the
                  distance) / 0x7d00.
the sphere (0x13) model 0x15 from nothing growing 0x80 a frame, a shell 3.5
                  times it (effect_grow 0x3800, 0x400, 0x8000), a puff rising
                  from it each frame and a turn of 0x40.
```

`0x8007458c` is the library's **SquareRoot12** (`game_sqrt12`): the same
leading-zero count and table as `game_isqrt`, with the root left in 20.12.

Against the game's own end to end (`spell_hit_check`), at the creatures and
anywhere into the walls, and the creatures' two kinds the same way: 126 of
126 runs each. The water's side of the floor's choice was never met there:
no lightning in the snapshots' places fell over water. In the port
(`effects.gd`), the self-test holding it to the Python.

### Freeze and thedek

Two arms each (`0x80054f5c`/`0x8005a64c` freeze, kind `0x10`;
`0x8005506c`/`0x8005ab20` thedek, kind 5), one machine: `player_action` sends
either at `0xfa` with the view's angles, and the slot itself is not drawn --
**a trail** is. `effect_spawn` takes the next of four buffers of 24 entries
of 24 bytes at `0x801e7594` (`gp+0x124` counts them round), keeps its address
at `+0x44` and fills every entry with the point and the angles; `+0x48` is
the trail's head and `+0x49` a count. In `+7`:

```
0             eight segments (freeze's 0x74, thedek's 0x67: model 0x11, the
              first drawn as 0x10, the last as 0x12), each handed the slot's
              number (+0x44) and its place in the line (+0x45); then on.
1             homing -- effect_seek, 0xfa at most, pulled 0x19 a frame (0x64
              within 0x400), turning 0x20, radius 0xc8, cones 0x800 -- and a
              new head on the trail every frame: the point, its height by
              sin(+0x49 << 4) / 8, its pitch by cos / 16, +0x49 on by 8. With
              under three frames left, or meeting anything but a creature,
              it ends (+7 3, +0x49 24). Meeting a creature: actor_attack_player
              with 0x10010 -- the 0x10000 holds it -- and if the creature
              then flinches or dies (+0xe 2 or 3) it is taken (+7 2): model
              0x13, drawn; thedek also lays eight blades (0x6c) on it.
2             the creature held (+0x28 bit 0x800) every frame; the point its
              middle (sub_8004eee0, the kind's mark when +0x28 & 3 says so);
              for 16 frames growing to its radius across and its height;
              circling it -- 0x186a0 / the radius a frame, at 6400/4096 of the
              radius -- each frame's place the trail's new head, bobbing by
              sin(2a) / 16; thedek a puff off it each frame. At 0x3c frames +7 4.
3             the trail's head wound on, +0x49 down to 0; then gone, the
              creature let go.
4             freeze 24 puffs (a sound every eighth), thedek two; the creature
              let go; gone.
a segment     where the head was 3 x its place frames ago -- position and
              angles off the trail; thedek's (life 0xc8) a puff once its life
              is under 0xbc. Once the head ends (+7 3 or 4) it lives 3 x its
              place frames more; gone when the head reaches 4.
a blade (0x6c) model 0x38, still, its yaw 0x200 x its place, turning 0xc8 a
              frame: rising 0x100 a frame to 0x1068, standing 0x1e frames,
              sinking. Its +0 is 0, so its effect_move asks nothing and it
              strikes nothing.
```

`sub_8004eee0` (actor, out) is where an effect takes hold of a creature: by
`+0x28 & 3`, 0 its place (`+0x2c`, the 16 bytes); 1 its place plus the
kind's mark (entity `+0xc..+0x10`); 2 that mark turned by its angles
(`+0x40`, `vec_rotate`) plus its place; 3 the address 2, which nothing
should ask. The out buffer's fourth word is the caller's frame's.

Against the game's own end to end (`spell_hit_check`), sent at the
snapshots' creatures: 126 of 126 runs each, 12 of 42 a creature taken and
circled to the end. Every snapshot's creature has `+0x28 & 3` of 0, so
`sub_8004eee0`'s other arms have not been run; nor has the trails' round of
four (each run casts one). In the port (`effects.gd`), the self-test holding
it to the Python, and `actors.gd` taking the hold; mode 2 now turns the mark
by the creature's pitch, yaw and roll (`+0x40..+0x44`), and `charger` hands
kind 0x55 the creature's pitch too.

### The player's death

`apply_damage` that leaves no HP calls `player_throw` (`0x80030a6c`) with the
blow's push: player state 0x11, the push as the velocity, the view's pitch
tilt still, the count at `0x801b261e` from 0. The controller's arm for 0x11
(`0x80031c54`) runs no turn, walk or height: the HP held at 0, the pitch tilt
sprung to -0x400 by `spring_to` with 8 and 4 and moved by half again of its
velocity -- the player ends on their back, looking up -- the head bob
(`0x801b2650`) sinking the eye 0x1f4 a frame to 0x5dc, 100 above the feet,
and the throw through `player_move` with its own gravity. From frame 0x20
the screen fades over 0x20 frames (`screen_fade(0x82, ...)`, taking away --
"The screen's fade"); at 0x41 every effect slot
is cleared and `has_item(107)` decides: the crystal is taken and the player
put back on level 0 at (0x1c800, -0x3a80, 0xc000) facing 0x2d5 with the HP
and MP full (`0x8002b3a8`), or a new character is made (`new_character`) and
the story flags cleared; `level_enter_anew(0, 0, 0, 0, 0)` loads level 0 either
way. **bp20's recording shows the order**: the killing hit's `HURT out hp=0`,
then `has_item(107)`, then the level load's states. The port does all of it
(`godot/player.gd` `_dying`) but the crystal's branch, since it keeps no
inventory for the player yet.

**`new_character` (`0x8002b468`) whole**, as the game's own makes it
(`tools/against.py`, 420 of 420 runs over every snapshot, the player block
and the spells strewn): the character at level 1 off `level_table`'s first
row -- experience 0, `excellector_mark` -1, HP and MP most, stat 36, the
five skills from the row's `+6` (0) and 10 more on the fifth, the next
level's experience, `0x801b2530` 0; `0x801b2522`, the gold, the flash and
`play_minutes` 0; the seven worn bytes `0xff` and `equip_armour(0xff,
0xff)`; `casting_spell` 0; `set_spell_a(0xff)`, `equip_weapon(0)`,
`equip_armour(0x2a, 1)` (the leather plate), `set_spell_b(0xff)`,
`set_button_item(0xff)` -- with `0xff` none of the three loads a bank or
clears the other two's byte, though `set_spell_a/b` write the region byte
`0x801b09fc` the bank loader reads; the place (`0x1f000`, `-0x3c00`,
`0x4000`), pitch, facing and roll 0, the floor 5; the spells' learnt bytes
as above; `player_restore`.

### A level entered anew

`level_enter_anew` (`0x80029188`, once `level_state_writer`, named for the
`0x63`s it stores) is how the game enters a level when nothing walked into
it: after a load from the pause menu -- `sub_800305d8` on `pause_menu`'s -3
runs `save_loaded_fixup` and then this with the save's block, its first
byte as the first three, `0x8018fadb` and `0x8018fadc` -- and after a death,
with 0 throughout. It waits out a change under way; lets go of the models
of the level in hand (`sub_800290d8`: the 32 `model_table` slots from
`0x22c + 32 * level`, each block of the heap marked for giving back unless
it is already); makes the whole block `0x63`, so that
`object_trigger(b0, b1, b2, 0xff ...)` loads its level whatever was in
hand, and waits that out; then puts the player on the ground
(`place_player_on_terrain`), runs a frame of the light (`light_table_reset`,
`render_flags_reset`, `light_table_step`) and `sub_80030e14`, shows one
frame black (`fade_frames(0x82, 0x1000, 0x1000, 0)`: subtractive, full) and
fades back over 33 (`fade_frames(0x82, 0x1000, 0, -0x80)`), and last asks
`object_trigger(0xff, 0xff, 0xff, b3, b4)` for the block's last two bytes.
Its sixth argument, a second level's trigger before the player is placed,
is `0xff` from both callers. So after a load the player stands where the
ground is under the save's x and z, not at its y -- as at the title, where
`game_main` calls `place_player_on_terrain` after `enter_current_level` and,
after the new game's scene, fades back the same way (`0x80014ef4`,
`0x80014f10`).
**In the port** (2026-11-29): `KFCrossing.enter_anew`, which the menu's
LOAD and `player.gd _dying` go through: the block and the level, and the
next world comes in with `place_on_terrain`, one `_status`, and the fades
with the world held (`place_back`, `status_back`, `fades_back`); the title's
`loadscreen.gd` hands its world the same placing and fades, which wait for
the new game's scene. Since 2026-12-25 the routine is `levelload.gd anew`,
60 of 60 runs of the game's own, and `enter_current_level` its `enter`; and
the bank and the music are asked for when the fades are over. Before, a load put the player at the save's own height and
the world came in at once, and so did a death's level 0.
`titlecheck.gd` runs both: CONTINUE into the world, then the pause menu's
LOAD of the same save -- the player on the ground, the fade back running.

### What a death does, and what is remembered

The death branch of `actor_tick`, at `0x80052b7c`, also goes by category:

| category | state after death |
| --- | --- |
| 1 | 3, through `actor_retire` (`0x8004b770`) — gone |
| 2 | 0 (`0x80052ba8`) — may wake again at once |
| 5 | the slot is freed, `+0 = 0xff` (`0x80052bb8`) |
| anything else, 0 included | 2 (`0x80052bc4`) — held until the player leaves |

and all but category 5 are stood back at home. When a level is left,
`level_state_write` (`0x8005efd4`) writes, for **every category-1 actor and no
other**, its slot and 3 or 0 into `level_state`, and `apply_level_state` writes
them back into `+9` on the next load (section 14, the stream's first section).
So a category-1 monster that dies stays dead, across visits and in the save.
A category-0 monster is rebuilt from the disc on the next visit. Within one
visit it comes back once the player has been more than 17 cells away and
returns to the rim, if its chance allows.

### Checked against play

The second `bp19` run logged 79 transitions, every one at an address this
reading predicts:

| transition | times | where |
| --- | --- | --- |
| 0 → 1 | 36 | `actor_wake` |
| 1 → 0 | 30 | `actor_activate`, beyond `deact` |
| 0 → 2 | 6 | `actor_activate`, held |
| 2 → 0 | 5 | `actor_activate`, beyond `deact` |
| 1 → 2 | 1 | `actor_tick`, a death |
| 1 → 3 | 1 | `actor_retire`, a death |

* **The one that came back** is slot 3, model 51, category 0, chance `0xff`:
  killed at frame 730 (1 → 2), released at 980 when the player was 17 cells
  off (2 → 0, standing at home again), woken at 1264 when the player came back
  to the rim.
* **The one that never did** is slot 5, model 51, **category 1**: 1 → 3 at
  frame 928. Same model, different placement: whether a monster returns is a
  byte of its record, not a property of its kind.
* The two men by the house, category 8 in that session, went 0 → 2 and back
  as the player came and went, never 1, as category 8 must.
* The first pass after the load woke slots 0, 3 and 4. `tools/actors.py 0 --at
  62 8` agrees for 0 and 3, and slot 4 sits right on the 17-cell rim, reached
  from half of the player's cell.
* No `ROLL` line appeared, and that was the script's fault: it watched the
  category-2 roll at `0x8004c304`, and level 0 has no category 2. The
  category-0 roll is at `0x8004c370`, and `bp19` now watches that as well.

### In the port

`tools/level3d.py` writes the creatures as one glTF node per slot, `a<slot>`,
standing at home, with `actors<lv>.json` beside it. `godot/actors.gd` runs the
machine above on the same 30 Hz clock as `player.gd`, so what is drawn is what
the game would draw. V shows every actor instead. X kills the nearest awake
one under the death rule, so the rules can be tried without combat, and a
static keeps category-1 deaths when the world is loaded again.

**The AI is ported** for the opcodes level 0's monsters use -- 0, 1, 4, 5 and
6 (`godot/ai.gd`, run from `actors.gd`'s pass: activation, then choosing on
the awake count's frame, then the tick), so they rise out of the ground, close
in, strike, back off and wander as in the emulator; the self-test holds
`ai.gd` to `tools/ai.py` on 480 of 480 frames of one creature with the same
seed. A blow's reach and arc are tested; what it does to the player is the
next thing. Not ported: the hit and death arms (2, 3), the level's own
opcodes, followers and riders; the cell marks through `grid_mark`; where followers and object riders stand; the model
110 rule in `actor_tick_driver`; `0x801b25e5`; and the game's `rand` seed. The
port also uses the disc's category for the two men by the house, so it shows
the man at (57,3), whom that session held. The one at (62,4) is held by
`actor_spot_taken` in the port, because the man at the table stands on the
same spot.
