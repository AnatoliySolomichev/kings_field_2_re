# Backlog

Open threads, roughly in the order they unblock other work. Everything here is
described in more detail in [FORMATS.md](FORMATS.md) and, for the boot chain,
[BOOT.md](BOOT.md); external material we have not verified ourselves is kept
separately in [EXTERNAL.md](EXTERNAL.md).

## 0. What the boot chain left open

The chain from the entry point to the first frame with a controller in it is
read and written up in [BOOT.md](BOOT.md): the shell and its three shared
bytes, `OPEN.EXE`'s logos, attract movies and title menu, the STR decoder, and
the whole input path down to the seven control schemes. Four things it did not
finish, none of them blocking:

* **`END.EXE` is read** (BOOT.md section 5a, `tools/ending.py`) and in the
  port (`godot/ending.gd`): three movies, then a stop that never returns.
  Left: the decoding's callbacks (Godot's). Both ways GAME.EXE reaches it
  are in the port with game_main's arms -- level 25's creature-death hook
  (3, all three movies) and level_overlay_tick's after level 27's (4, M6
  alone, after `\STR\S08.S`; or with thing `0x10` had the warp to level 24
  and `\STR\S07.S`) -- checked against the game's own (FORMATS.md, "What a
  level does when a creature dies", "What a level does every frame") and run
  headless on levels 25 and 27, which build now. What waits is a person:
  PLAYTEST.md A25, A26.
* **The save path -- read, and the card with it.** `OPEN.EXE` counts the
  saves on the card and passes the menu's answer in `overlay_arg2`;
  `read_overlay_arg2` (`0x8001fa60`) runs the list and `save_load_slot`
  (`0x8002860c`) reads the file, BOOT.md section 8. The file is three card
  blocks with the save buffer in them verbatim (FORMATS.md §15, "On the
  card"), and `tools/memcard.py` reads the emulator's cards, checked against
  the game's own `save_restore` and `save_serialise`. **The port loads them
  now**: CONTINUE lists the emulator's saves and puts one back (BOOT.md
  section 7). And a level the port leaves is remembered in the game's own
  stream: `godot/levelstate.gd` keeps a table of what `level_state_write`
  reads of each of the 396 slots -- the placement, the stream applied over
  it, the port's objects written in as the level is left -- and writes it as
  the game does (the self-test: 42 of 42 states written as
  `tools/levelstate.py` writes them, 46 of 46 tables read and written again),
  so the things a creature dropped, a key on a pedestal, a gate's lock and a
  door a key opened now last between visits, as in the game. Its list is
  drawn as the game draws it: `ui_panel` mode 8 (`load_check`) and
  `ui_prompt` kind 6 (`prompt_check`). The port builds the save's file and writes it to its own card
  now. `godot/card.gd` `serialise` is `save_serialise`, 84 of 84 against the
  game's own. `gathered` reads the port's state into its fields, and each save
  on the cards comes out of the port byte for byte (FORMATS.md §15, "The port
  writes it the same way"). `file`, `write_card` and `write_slot` are
  `save_write_slot`: the header with its title and the slot's icon, the slot
  chosen, the card full, and the write read back. They write the port's own
  card, `user://card1.mcd`, laid out as the BIOS lays a file (FORMATS.md
  "Writing the file"). `level_state` and its index are in the game's own heap
  (`godot/heap.gd`, FORMATS.md "Where the streams live"). Where the game's stack
  holds level_state_write's pointers when its three callers call it is not read;
  the port's are where they are in the check's run. The save point opens the
  save screen now (object_interact's class `0x0e`, `menu.gd` `open_save`,
  `save_to_slot`): its box, the list with "new", "yes", the write and its two
  answers' boxes, and the music's pause around it (`_set_music_pause`). The
  card's ten boxes are each builder's own lines (`menu.gd card_box`, held
  byte for byte to the game's own); the card's state that chooses among
  them (`card_state`, `KFCard.check`) and the format (`card_format_question`,
  `card_format`) are in, held to the game's own; a full card is asked no
  question, as a recorded save has it (FORMATS.md, "The card's time"). The
  title's screen is in as the game draws and runs it
  (`menu.gd open_title`, FORMATS.md "The title's screen"), a load that fails
  there going on as the game's does; `save_loaded_fixup` over the state the
  block left is not run there (the new character it would act on). The
  music's pause around LOAD and SAVE is in (`cue_sound`, `sub_80067acc`
  through `menu.gd pause_music`, said rather than heard: the port plays no
  music yet), menu_save asking the music byte itself and menu_load
  `gp+0x170`, the copy `sub_80027198` took as the pause menu came up
  (`KFGame.music_kept`, 2026-12-23), which OPTION 1's music slider asks
  too; the title's (`sub_80027310(0)` at `read_overlay_arg2`'s end) is not.
  What the port keeps of a save without reading it
  (`KFCard.kept`, six fields) goes back out as it came. `save_loaded_fixup`
  is whole now (`player.gd save_loaded_fixup`, 420 of 420 against the game's
  own): the three bonus timers' effects respawned at the player's place, the
  scheme applied, the armour and weapon equipped, the two spell banks set and
  the button's thing cleared. `seq_state` is
  kept in the game's layout now (`godot/seq.gd`: `build_seq_index`,
  `seq_lookup`, the save's block put back), and so are `map_seen_bits`
  (`godot/map.gd`) and the two 150-byte tables (`KFGame.shop0`,
  `guide_require`); what reads `seq_state` for status/records'
  CONVERSATION is in, the walkers (`seq.gd`) and the screen (`menu.gd`
  `records_open`, `records_press`, `records_frame`), held to the game's
  own.
* **Sound.** `OP.D`'s trailing VAB is the title menu's bank, opened as
  `sub_800126ac` opens it and played as `title_menu` and `play_sound` play
  it since 2026-12-24 (BOOT.md, "The menu"; `tools/title.py`, held to
  OPEN.EXE's own); the title music is a streamed XA track inside
  `\OP\M2.S`, which the port plays transcoded. In GAME.EXE the
  game's own part is read and in the port: `sound_play` and its callers, the
  record table and the banks' slots (FORMATS.md, "The sounds played";
  `tools/sound.py`, 1260 of 1260 runs of the game's own; `godot/sound.gd`),
  and libsnd's part as far as the SPU's registers: `SsUtKeyOn`'s voice,
  pitch, volumes, envelope words and sample, the tick that hands them over
  every vertical blank and lets a voice go after fifteen silent ones, and
  what a bank is once open (FORMATS.md, "The library's voices";
  `tools/libsnd.py`, the library's own byte for byte; `godot/libsnd.gd`).
  Not the noise voice (`sub_8006a910`; no bank has one), a sequence's
  vibrato and portamento, nor the sequences. **The chip is in the port**
  (`godot/spu.gd`, `godot/audio.gd`: the documented ADSR, the samples as a
  voice plays them, run every vertical blank with libsnd's tick; FORMATS.md,
  "The chip, as the port plays it"), the system bank in slot 0, the
  level's in slot 1, the weapon's in slot 2 and the spells' in their two
  regions as `equip_weapon`, `set_spell_a` and `set_spell_b` load them --
  not the creatures' or the level models', which `render_walk` asks for as
  they come into view (`sub_800408d0`, slots from 0x33, four and two
  regions) --
  and of the callers the landing (`landing_sound`), every effect's
  (`effect_sound` and its kin in `effect_spawn` and `effect_tick`), the
  doors', the levers', the traps', the lake's, the triggers' and a key's
  that fits, and the menus' noises
  on the screens whose pad the checks hold -- the lists' chrome and the
  prompt, the storage, the shops, the inn, BUTTON CONFIG, OPTIONs 1 and 2,
  QUIT GAME, and the main page as it opens (FORMATS.md, "The sounds
  played") -- are wired; not yet the status pages or LOAD and SAVE (use item,
  use magic, the equipment's page and lists, the guide, the pages of lines
  -- main, records, storage, system, shop -- and `item_consume`'s 9 are,
  2026-12-18 and 2026-12-22); what
  PCSX-Redux's SPU does differs from the model (a decay at sustain level 15,
  the linear release's speed), and which is the console's is open. Missing
  from the chip: the noise and the Gaussian interpolation (the main volume
  and the reverb are in since 2026-12-25). The port's other callers of `sound_play` are not wired
  either: the menus' `ui_sound`, the objects' `object_sound`, the effects'
  and the player's `sound_play_2d`, the creatures' steps. Each level's sound bank and music are its block's bytes 3 and 4,
  `VAB.T`'s pair n + 1 (entries 2n + 2 and 2n + 3) and entry `0x222` + n %
  100 (FORMATS.md, "What the level block's five bytes load"); and libsnd's
  tick (`0x80071ff0`) runs off
  `VSyncCallback` on our disc -- the video mode word `0x8009af94` is 0 and
  never written, so `SsSetTickMode`'s arm for mode 1 (`0x80068e94`) takes the
  vertical blank. **`VAB.T` is decoded** (`tools/vab.py`, FORMATS.md, "The
  sounds"): 111 banks, their 445 tones and 433 samples, and 23 sequences,
  checked against the disc whole, and which code loads which bank into which
  slot. What the port needs next: the samples into Godot (`tools/vab.py
  --wav` makes them, into `out/`), a voice a tone keys on at its centre note
  and fine tune (`sound_play`'s key-on, `0x8006dce8`, read for its arguments),
  the ADSR words, and a sequencer for the 23 SEQs -- libsnd's own, which is
  in GAME.EXE and has not been read.

Also worth doing and cheap: the port shows a still where the game plays a
movie. `tools/str.py` decodes any frame correctly but is pure Python, so
playing one back wants either a faster decoder or a pre-rendered sequence.

## 1. Cross-level teleport -- found, and in the port

The levels are pieces of one world and nothing marks a seam: an object of
opcode 0xe0 names a rectangle of cells, `object_trigger` starts the change to
its level block, and `level_load` shifts the world by the cells the placement
record names (FORMATS.md, "Walking from one level into the next";
`tools/crossing.py`, 2 of 2 crossings bp16 recorded). The port loads the other
level's world (`worldNN.tscn`, for each level `tools/level3d.py` has built) and
carries the player over (`godot/crossing.gd`); the comparison follows the game
into it. What each byte of the block loads is read (FORMATS.md, "What the
level block's five bytes load"): 0 the `FDAT.T` triple, 1 the `RTMD.T` entry,
2 `RTIM.T`, 3 the sound bank, 4 the music. The port takes byte 1 for the
level, and since 2026-12-24 byte 2's textures over what the level the player
came from left in VRAM (of the game's 33 blocks only level 12's slots 143 and
144 tell bytes 1 and 2 apart: they change the textures alone, to `RTIM.T` 40
and 41; the port keeps level 12 as it stands there, as the game does), and
bytes 3 and 4, the bank and the music, faded in as `level_load` does
(`audio.gd level_bank`). The level left is written into the game's own
stream (section 0). The pads,
opcode 0xeb, which call `level_load` themselves, are in (FORMATS.md, "The
pads that carry the player").

**Withdrawn**: "the per-level `FDAT.T` triples at `3n` are read by something
we have not found, and a level change touches no archive at all". `level_load`
reads all three of a level's entries, `0x80018448`, `0x80018598` and
`0x8001849c`, by the block's byte 0 (FORMATS.md, "Crossing between levels").

## 2. The rest of the 24-byte placement record — now the blocker for objects

Five of its twenty-four bytes are decoded (FORMATS.md section 16): flags, cell X
and Z, the type id and the sign text index. The other nineteen carry the height,
the rotation and whatever else an object needs, and correlating them against a
RAM snapshot is straightforward now that the block is located.

**Done, and the backlog was out of date rather than the work undone**: the
record's own reader already had cell, fine offset within the cell, rotation and
type id. `tools/level3d.py` now places 294 of level 0's 347 objects.

**Held to the game's own loader on all 28 levels** (FORMATS.md, the end of
"The first frame does more"): `tools/mipsrun.py` loads each level into a
snapshot by `load_object_placement` itself, and `tools/objload.py` is 4838 of
4838 records and every grid byte of it -- the level hooks (`level_hooks +
0x20`, entry 8) included now: levels 2's and 7's own (classes 0xa6, 0xa7),
the rest `jr $ra`.

**Withdrawn: "height is not in the record at all."** It is, at offset 12, a
signed 16-bit measured from the terrain, and `y = -128 * cell[+6] + h`
reproduces the live table for 345 of level 0's 347 objects. The claim survived
because every object it was checked against happened to have `h = 0`. What it
cost was visible in the port: a chest is three objects in one cell — body, lid
and contents at three different heights — and putting all three on the floor
drew the lid inside the body. FORMATS.md section 16 has it. (The contents were
called a lock plate here; that is withdrawn -- type 106 is the herbal liquid.)

**The 53 without a model are found.** An `MO.T` entry is not a bare TMD: word 0
is the total size, word 1 a count of one to three, and **word 2 is the offset of
the TMD**, with a table of further offsets from `0x14`. `find_tmd` was scanning
the first 256 bytes for the id, which works only for the models that keep it near
the front; the statue keeps its at 3448 and the chest at 13964. Reading the offset
properly gives **347 of 347 objects on level 0 a model**, up from 294, and the
port went from 37 542 triangles of objects to 65 942.

**The scale is per object and it is in the live record**, at `+0x2c` of
`object_table` with `0x1000` for 1.0 — not the constant the queue assumed.
Across level 0 it reads x1.00 on 271 objects, **x0.00 on 59**, x1.99 on 34 and a
scatter between on the graves, so some of what the port drew at the wrong size
was drawn at the wrong size and some of what it drew is not drawn by the game at
all. `tools/level3d.py` takes it from a snapshot for now and skips the zeroes,
the same borrowed-not-understood arrangement as the object textures.

**What fills it is found, and it is not a size.** `object_set_present`
(`0x80044b40`) writes `0x1000` into all three when an object is present and `0`
when it is not, so the triple is a visible/not-visible switch and the 59
objects at `x0.00` are switched off rather than tiny.

**Superseded: it is a size too, and nothing is borrowed for it any more.**
`load_object_placement` is read whole (`tools/objload.py`; FORMATS.md section
16, "read whole"): on flag `0x10` the scale is `p[+0x10] << 5` -- the trees,
which this note called graves -- and it is zero for the door classes, which the
grid draws instead. Of the 59 zeroes, 49 are empty slots. The same reading gives
the three angles and the game's rule for what is drawn, so `tools/level3d.py`
no longer takes the scale, the angles or the render class from a snapshot, and
every level has them. Only the object textures are still borrowed.

The same routine also writes a byte into the terrain cell the object stands in,
and **the first reading of that was wrong and is withdrawn**: it is the layer's
`+0`, the tile index the *drawing* uses, not the shape at `+3` the collision
reads, and the byte it restores comes from the type row rather than from the
placement record. So an object's collision is still not found. FORMATS.md, "The
scale triple is a switch", has it in full.
The old note, which the reading replaces: the disc record's `+8` and `+10` look like the object's own
radius and height instead — `0x320` and `0x6a4` shapes, which is what the
object-collision gap needs.

**And from type 300 up the level is part of it too.** `model_of_type`
(`0x80040568`) adds `32 * current_level_block` for any type at or above 300, so
`MOF.T` is banked 32 models to a level and level *n* uses bank *n + 4*. Over
all 1424 such objects in the game the bank is `level + 4` every time. The old
rule ignored the level, which is right on level 0 and wrong by 32 banks on
level 1 — and level 0 is the only one the port has built.

**Objects drawn as the wrong things — solved, and the answer was 128.** An
object of type N uses `MO.T[N + 128]`, measured off four pairs a player named
from the model gallery, with the sizes agreeing independently. `MO.T[type]` was
an assumption nobody had ever checked. Past `MO.T`'s 428 entries the numbering
continues into `MOF.T`; that part is inferred from the shapes and wants
confirming — type 301 is the *Broken Cart* and lands on `MOF.T[1]`, which is
cart-shaped.

What is left of it: **48 of level 0's objects now have no readable model**, up
from none, because the correct mapping reaches entries the old one never did.
Whether that is the wrapper again, a third archive, or the MOF continuation being
wrong is open.

**The old note, kept because the reasoning still holds:** The placement is not the
reason: the 24-byte disc records and the live table agree on the type id for
**347 of 347** slots. The live record carries no pointer to a model either. The
renderer's object walk is `0x80040ae4` — it steps `object_table` by 0x44, skips
type `0xff` and dispatches on the byte at `+4` — but where it picks the model is
not read, and that is the next thing to find. Reading `MO.T[type]` is an
assumption that has never been checked against the game.

**The chest is only its lock.** Type 106 reaches `MO.T[234]`, and that entry is
140 primitives measuring 110 x 300 x 96 — a keyhole plate and nothing else,
with no second TMD inside the wrapper. A player reported exactly that: a small
keyhole, correctly drawn, hanging where a chest should be. So the body comes
from somewhere else — the class byte `0x16`, which no other object nearby
carries, is the obvious place to look.

**Two primitive-layout bugs, found by looking at the port beside the game.**
A lit gouraud primitive interleaves its references — `n0 v0 n1 v1 n2 v2` — and a
textured primitive carries colour words only when it is unlit. Reading them the
other way scrambled mode `0x34`, which is 58 000 of the object primitives, into
tangles that parsed and placed without complaint. Level 0's objects went from 44
of 82 types above 95 % usable primitives to **81 of 82**. Only type 309 is left,
704 primitives of untextured gouraud with the wrong `ilen`, and nothing draws it
anyway.

**Found: `FDAT.T` entry 96.** The object textures are a `LoadImage` stream in
`RTIM.T`'s format that `init_level_state` sends into VRAM at game start, and
`tools/level3d.py` now builds every level's VRAM from it and the level's own
`RTIM.T` -- no snapshot. FORMATS.md, "Where the object textures are". The water
on page `0x0f` is animated by `texture_scroll_step`, a row a frame, and the port
does the same (`godot/scroll.gd`). The note below is kept for how it was looked
for.

**The object textures are not in `RTIM.T`.** The placed objects want texture
pages `0x0b` to `0x0f` — VRAM from x=704 across — for **57 119 of their
primitives**, and `RTIM.T[0]` leaves that whole region empty, so every one of
them drew white. In the running game those pages are full, so something loads
them and we have not found what: the bytes are not a verbatim run in any of the
nine archives, which rules out a plain copy and points at a packed or
rearranged load. Until it is found, `tools/level3d.py` takes those pages from
`out/snap/b.vram` — the game's own VRAM, obtained by looking rather than by
understanding, and labelled as such in `object_vram`. Building without a
snapshot still draws white, which is the honest failure rather than a silent
one.

**Answered, and it is the sea.** The four materials below sample entry 96's
CLUTs; the flat sheet is level 0's water, drawn with a frame of the animated
water texture at (1016, 96), and the port draws it now. Kept for the record:

**The level's own geometry reaches into those pages too, and draws nothing
there.** Level 0's geometry names four page-and-CLUT pairs whose CLUTs `RTIM.T[0]`
leaves empty — pages `0x0b`, `0x0d` and `0x0f` twice — so in the port they are
transparent throughout and **404 of its triangles are invisible**: 6, 54, 48,
and 296 that make one flat sheet at Y = -12160 spanning cells x 0 to 67 and z 11
to 29. The geometry is still drawn from `RTIM.T` alone, deliberately. With the
snapshot's pages three of the four come out mostly opaque, and turning them on
changes how the level looks, which wants somebody who knows the game to look at
those cells first rather than a reading of what the sheet ought to be.
`page_texture` keeps the two readings in separate files (`tex_` and `obj_`)
for exactly this reason: they disagree on those pages, and while one file
served both, whichever was written first won.

**Not every placed object is drawn.** Type 299 is the readable marker — a coarse
box two cells across, 76 instances across the game and every one of them
carrying a text index, which is exactly the number of readable things in it. It
stands on the same cell as the object actually there and the port was drawing it
on top, which turned a bull's head, the *Broken Cart* and a monument into stone
pillars. It is in `NOT_DRAWN` now. Whether other types belong there is open, and
the way to settle it is the same as everything else here: find what the renderer
walks and what it skips, rather than excluding models that look wrong.

## 3. Finish the proportional font

The item mapping is settled — item `n` is `ITEM.T[390 + n]`, proven at both ends
(FORMATS.md section 13) — and `tools/itemtext.py` reads it. Nine human-read images seeded 78 glyphs,
206 shapes to 284, and the corpus reached 91 % dictionary words; `out/items.txt`
holds all 131 descriptions. What is left is cosmetic: `R` in *Recovery*, an `S`
in a kerned *Sword*, the `t` in *Effect*, and the pair in *Key*. Low priority —
the text is readable as it stands.

## 4. NPC conversations — done, and the corpus was wrong twice

Settled. An entity's **block 0** is its conversation when it begins `0x70`,
and 43 entities in the game have one, saying 594 lines. `tools/escript.py`
decodes them, `tools/story.py` prints them in the order the game tells them,
and `python3 tools/escript.py check` replays what `emu/bp21.lua` recorded in
play — **44 of 44** steps and lines over four conversations.

Both earlier readings were wrong and both are withdrawn in FORMATS.md §9:
"entity scripts are animation sequencers" (they are dialogue; the `0x2b` test
gates a different call) and "1086 scripts" (those were blocks 1..15 of each
record, which are not scripts — the pointer list starts at `+0x38`, not
`+0x3c`).

**What is left here** is the other fifteen blocks. Nothing in `GAME.EXE`
reads them; they are relocated for the level's own overlay and their kind
bytes repeat across entities — every entity on level 0 has a `0x00`, and all
but one end with a `0x02` then a `0x03`. `tools/ovdis.py` now walks the
overlays properly, so whichever routine indexes `record+0x38+4n` is findable.

## 4. The walls — done, bar the tail of the opcode table

`0x20`, `0x21`, `0x22`, `0x23`, `0x24` are walls, `0x10`, `0x30`, `0x32`,
`0x33`, `0x34` are floors and `0x11` is a ceiling — transcribed from the
handlers and reproduced against the game's own answers on **every one of the
4264 logged calls that carries the fifth argument** (FORMATS.md section 4,
`tools/collision.py`). A wall is a plane *inside* the cell with a height band,
which is why every attempt to predict walls as cell edges failed.

Every opcode that has appeared in a log is transcribed and exact. `0x25`,
`0x31`, `0x35`, `0x17`, `0x18`, `0x19` and `0x40` have not appeared yet; each is
one handler at its address in the table at `0x80011b0c`, scored the same way.
Level 0 uses `0x25` in 41 cells and `0x31` in 4, so those two are reachable.

## 4a. The sky, now that distance darkening is in

**Found and drawn.** It is a model: `render_walk` draws an object of class
`0xf0` -- type 265, model 44 of the resident bank, a dome -- on the eye and at
the back of the ordering table, while zones of class `0xe3` leave `sky_on` set
(FORMATS.md, "The sky"). `godot/sky.gd` draws it and follows the zones. Still
open: class `0xf2`, and what `0x801aeae9`, the zones' other byte (13, 12 or
9), does in `view_matrix_build`. **Class `0xf2`, read (2026-12-24), in the
port the same day** (FORMATS.md, "The backdrop, class 0xf2"; a look:
PLAYTEST.md 126): level 4 alone places it, thirteen records (slots 8 to 14 and 17 to
22, types 267 to 279) at cells (30..32, 77..79), each `+0x38` and `+0x39` 80
-- so `object_in_view`, the camera's cell within that many cells of the
record's (`0x800407cc`), always answers yes, as it does for every level's
sky (40 by 40 from the middle). `render_walk` (`0x80040e9c` on) draws each
with `draw_model_lit`, lit, not at the eye: the model of its type at x
`((+0x3a << 11) + x) / 2`, z `((+0x3c << 11) + z) / 2`, y `(y - (+0x3e << 11))
/ 2`, turned by `+0x24`, `+0x26` + 0x800 and `+0x28`. Level 4's have `+0x3c`
200 and `+0x3e` 25 or 49: the pieces stand about cells (15, 138) -- some
sixty cells past the map's edge -- in two rows 16 and 28 cells up. The port
builds them there (`tools/level3d.py backdrop_place`, held to the game's own
draw by `tools/view.py backdrop_check`). The note below was the plan for
the cue, kept for how it went:

What the port needed:
each vertex to carry its cell's lighting-class near and far (TEXCOORD_1 from
`tools/level3d.py`: the tiles' own cell, an object's or a creature's cell), and
every world material replaced at run time by one shader -- `godot/scroll.gd`
already swaps page 0x0f's and would become the general one -- that computes
`t = clamp((z - near) / (far - near), 0, 0x1f0f / 4096)` from the view depth in
game units, per face as the game does (a `flat` varying is the nearest Godot
has), and draws `texel * max(colour + t * (5/128 - colour), 0)`. It keeps the
scroll and the blend modes that file already sets. `tools/shots.py b` is the
check: the game's screenshot is black beyond the far wall.
`draw_model_lit` blends two records' near and far with `fixed_madd`; read that
before the objects get it.

## 4d. The light above 0x1000 -- in, 2026-12-25

The GTE's lit colour is the colour code (0x80, the brightness) times the
light over 0x1000, saturated at 0xff: a face whose light passes 0x1000 is
drawn brighter than its texture, to twice at most. Over the 64 lighting
classes, with normals all round the sphere, 46 pass 0x1000 -- class 59 to
14671 (3.6 times), classes 11 to 18 to 10760 -- and in the packets the
snapshots hold 5355 of 67751 corners are past 0x80, up to 0xef
(tools/gpuframe.py), the creatures' most of all. The port cut the light at 1
in the build and in the shader, so every face turned to a strong light was
up to half as bright. Now `tools/level3d.py shade` keeps it, folded into the
glTF's bytes as `sqrt(light / 4)` under a material whose name has `_lit4`,
`scroll.gd` and `sky.gd` square it back, the light worked out at the draw is
not cut either, and the product is held at 255 / 128 once, at the end, as the
GTE does. A level built before that is drawn as it was, by its materials'
names, but for what is lit at the draw. Still cut: the effects' own materials
(`shade_opaque`), whose class is not theirs anyway once `light.gd` lights
them; the flames' class 54 stays under 0.7.

## 4c. The models are culled — in, 2026-12-26

Every walker, the tiles' (`draw_tmd_object`) and the models' (`model_prims`,
`model_prims_flag40`, `model_prims_semi`, `model_prims_lit`, `sub_80039428`),
drops a face whose NCLIP over its first three points is not positive, and so
does the port now: `tools/level3d.py emit_object` winds each triangle 0 2 1 and
1 2 3 and its material has one side. What had been tried before was the disc's
own order, which is the back to glTF, and the faces' normals, which lie on 1563
of MO.T's 119 742. Left: the game asks a quad's first half and draws or drops
it whole, the port asks each half, which differs where a quad is bent and seen
edge on.

## 4b. What the level looks like — read

**Found.** `RTMD.T[level]` is a TMD of 240 objects and `cell[+5]` picks one per
cell; `cell[+7]` turns it and `cell[+9] & 0x3f` lights it (FORMATS.md section 4).
The renderer is `draw_cell_walk` into `draw_tile`, readable now that
`tools/fdis.py` decodes the GTE that stopped capstone.

Both readers are written and check out:

* **`tools/tmd.py`** reads the models. 240 objects, 3485 primitives, zero vertex
  references outside their own object — which is the test that caught the
  references being byte offsets rather than indices.
* **`tools/rtim.py`** reads the textures. 98 blocks, 231 424 of level 0's
  233 472 bytes, and page 7 under CLUT `0x7a00` comes out as the brick, cobble
  and clay the level is built from.

And it is assembled: `tools/level3d.py` writes level 0 as glTF — 4637 cells,
42 788 triangles, 13 textures — with the game's own lighting baked into vertex
colours and unlit materials, so the picture depends on no light anyone placed.
It opens in Godot and can be walked and flown through.

**The movement policy is read and confirmed.** Two readings failed first, and
both were caught by a recording rather than by more reading:

* that `actor_move_horizontal` is the player's — it is the monsters', and the
  player is not in the actor table at `0x80185da8` at all;
* that `player_move` (`0x8002f320`) is walking — it ran 69 times in a session,
  all in the knockback after dying. That transcription is right about the
  routine and `tools/movement.py` reproduces all 69 frames exactly.

Walking is **`player_vertical` (`0x8002ed60`)** for the height, `0x8002e3f8`
through `0x8002f9bc` for the ground plane. The height is a rate limiter — 0x80,
0x100 or 0x200 a frame towards the surface, placed exactly when inside 0x80 —
with four fall states, two of which are falls with different accelerations
(`0x50` for the short one, `0x28` for the long). No gravity and no jump while
grounded. FORMATS.md section 4 has it in full.

`emu/bp15.lua` settled it, and the reason it could is worth keeping: it is a
**write watchpoint on the player's own coordinates**, not a breakpoint on a
routine somebody chose, so it cannot be wrong about where to look.
`python3 tools/movement.py bp15`:

```
48 of 48 of the game's own height stores chosen exactly (100 %)
15 of 15 consecutive falling frames advance by exactly the velocity
```

`godot/player.gd` carries the model and `godot/selftest.gd` holds the GDScript
copy to the Python one, 690 frames.

Both loose ends are now closed, by a recorder that logs a line a frame
(`emu/bp16.lua`) and a replay that runs the model over the same input
(`tools/replay.py`). Over about thirteen minutes of ordinary play:

```
speed ramp                      20902 of 20902 frames reproduced
rung 1 height only      locked  20902 of 20902 exact
rung 2 ground+height    locked  19889 of 20902 exact
rung 3 from the buttons locked  19889 of 20902 exact
   of the 1013 that differ, 788 are the wall slide and 212 are within reach
   of a placed object -- neither modelled -- leaving 13 unexplained
```

Rung 3 scoring exactly what rung 2 does means the chain from buttons to speed is
exact; every remaining disagreement is the **wall slide**, which is the one piece
still missing (see below). Two things the replay found that reading had not:

* **The step is not the speed.** `0x8002fc94` forms it as
  `speed^2 / isqrt(strafe^2 + forward^2)`, and the game's own square root
  (`0x80074508`, the library's SquareRoot0) comes back a unit short on a perfect
  square — `isqrt(40000) = 199`. So a speed of 200 steps 201. Using an exact
  root disagreed with the game on 1394 frames of 3632.
* **Acceleration and decay are different rates**, and the two ramps decay
  differently from each other: `max/4` while a button is held either way, then
  `max/8` for the forward speed (`sra 3` at `0x8002fad4`) and `max/4` for the
  strafe (`sra 2` at `0x8002fc38`). The replay caught each of them — the first on
  85 frames, the second on four — before either was read.
* **The head bob is a rectified sine** over a phase that accumulates the step's
  magnitude whether or not the step landed, which is why walking into a wall
  still bobs the camera. Reported from play first, then found at `0x8002f298`.

**The frame rate is still not settled, and an earlier note here claiming it was
is withdrawn.** The recorder carries a wall clock and measured 26 frames a second
in one session and 34 in the next — the emulator runs uncapped under the
interpreter, so wall time says nothing about the console in either direction. The
port runs at 30, which is the PlayStation's usual half-VSync and sits between the
two, and that is a guess. Counting game frames between VSync interrupts would
settle it in one recording.

What is left of movement:

1. **The wall slide — found, and it was a ramp's push.** `0x801e6498` and
   `0x801e649c` are written by the ramps (`0x30`, `0x35`) whose run is under
   `0x40`, and `player_horizontal` adds that push to any step it takes; the
   ceiling (`0x801e6478`) gates the step up. Both are in `tools/collision.py`,
   `tools/movement.py` and the port (FORMATS.md, "The ceiling, the push"), and
   rung 2 stands at 124 891 of 125 116 (the log has grown); 12 frames are
   still turned away at a wall where the game went on, and 20 of the newest
   session, at cell (10,26), the model walks into something solid it does not
   see -- the game stays at its height and is pushed back.
2. **The turn rate**, `0x8002fe1c`. The per-frame increment lives at
   `0x801b264c` and was seen ramping 0, 8, 16, 24, 32; the routine is unread, so
   the replay takes the facing from the game rather than deriving it.
3. **Objects and creatures are solid — done.** `collide_query`'s bit `0x20`
   is `object_collide`, bit `0x10` is `actor_spot_taken`, and
   `player_horizontal` slides along a rectangle or pushes out round anything
   else, the creature first (FORMATS.md, "Objects in the way"). 447 of the 455
   recorded frames that touch an object come out exact. The creatures have
   a recording behind them too: the first `bp16` session with `act=` ran into a
   logged creature on 76 frames, 76 of them exact. Not modelled: `+0xe == 3`
   (the port has no such state) and the follower's `+0x22` test. What moves
   the creatures -- the emulator's walk away and stand elsewhere, the port's
   stay home -- is the AI, now in the port (godot/ai.gd). A blow's knock-back
   is done too: tools/knock.py, 83 of 83 recorded frames, and player.gd's
   state 0x10 and 0x12. Left: the seven effects of a hit's +0x11 (poison and
   its kin), the armour and rings that cut an attack, and a death.
   **The creatures keep to their ground and face forward** now: the fence
   bit (a layer's byte +4 & 0x40) is a wall to their 0x93 and not to the
   player's 0x31, and they are drawn at yaw + 0x800. **They move their
   bodies** too: the vertex poses of tools/anim.py, 11 of 11 creature caches
   in the snapshots; godot/anim.gd. Left: the hit tint (+0x13, +0x14, +0x16)
   and the fade of the dying.
   **The player dies** as the game has it (state 0x11, the fade, a new
   character at the start); the crystal's revival waits on an inventory.
   **The machine against the recording**: `tools/ai.py --locked`, 8539 of
   8933 creature frames; the volley (0x19) scored and ticked. Left: the
   effects a volley launches -- the effect system, `effect_tick` -- and a
   bp16 session with the hidden fields to lock every frame. `emu/bp26.lua`
   records the effects: every live slot a frame, every `effect_spawn`, every
   hit on the player with its caller. Level 0's kind-3 creatures (model 57,
   cells (40,29), (26,27), (27,25), (15,20)...) cast effect 0x81/0x26 at the
   player through `actor_animation_effects` arm 0x26: spores that poison
   (FORMATS.md, "The spores") -- checked against bp26 and in the port. **The
   effect machine is in, byte for byte** (FORMATS.md, "The effect machine"):
   `tools/effects.py` holds 189 of 189 runs of the game's own `effect_spawn`
   and `effect_driver` slot for slot, and `godot/effects.gd` is the same
   machine; with it level 4's model-53 creatures throw their bolts (0x23,
   0x24), its model-67 ones and level 12's their darts and bobbing bolts
   (0x22, 0x1f), with the puffs they leave (0x6f), aimed by `effect_aim` (600
   of 600). Left: the other arms -- 0x20, 0x21 and 0x25 of the same volley
   arm on later levels, then the player's own magic (the `0x8004` list
   entry is in since 2026-12-14, FORMATS.md "What a creature's volley
   throws", though no record holds one);
   `player_take_hit`'s effect arms 1 and 2 (the darts' and the bobbing bolts'),
   which the port does not run; the creatures' half of
   `effect_strike` (`0x8004ceac`) (the drawing is in: its matrices, view
   test, light, rate, object, pose and palette row, FORMATS.md "The four
   matrices"); and a recording -- bp26 on level 4 by a model-53 creature
   -- to hold the bolts' strikes and the damage to what the game did.
   **The player hits back too** (tools/weapon.py, godot/weapon.gd): the swing,
   the probe, the damage, the flinch, the dying and the push -- checked against
   `emu/bp25.lua`'s recording (817 of 817 frames). The weapon in the hand is
   drawn too (`godot/held.gd`, FDAT entry 0x62 + the weapon, animated by the
   swing), and a death leaves its gold and its thing, which fall and can be
   taken (FORMATS.md, "What a dying creature leaves"). The bows (0x1b, 0x1c)
   are in (FORMATS.md, "The bows"). Left: the spells a swing can carry (+3,
   +4), phase 1, the lighting class
   the hand is drawn with, and the dying creature's fade (+0x16, which the
   dying arm moves by 0x200 a frame either side of the clock's 0x800).
4. **The door shoves the player — found.** The X writes `emu/bp15.lua` caught
   at `0x800482e4` are the swinging door (opcode 1, `0x8004814c`): while it
   opens and the player is in its sweep it adds (0, 0, -0x4c) turned by its
   yaw + 0x800 to the position, sets `player_speed` (`0x801b2648`) to -0x4c
   and the strafe speed to 0. `godot/doors.gd` does all three; the replay
   counts the frames near a door apart (140 on rung 2).

The Godot build no longer collides against the drawn geometry: `godot/collision.gd`
is `tools/collision.py` transcribed, and the player runs it per frame. Both of a
cell's layers are exported now, six fields rather than three, so a bridge stops
handing the player the floor of the room beneath it. The overlay (press G) draws
where the game's collision and the drawn geometry disagree, and that is still
worth looking at: it is where the unreachable rooms are.

The old plan of finding the renderer through a breakpoint on the geometry cache
is no longer needed and is withdrawn.

**The tile shapes are collision only** — three references to the working copy in
the whole executable, all accounted for. Appearance is an entirely separate
description of the same cell, and that is why no texture was ever going to turn
up in the shape records.

Worth keeping in mind for whatever is next: the winning move was not a better
metric against the map but **making the game state the answer**. The struct at
`0x801e6470` looks like it holds that answer and does not — ten call sites share
it — so the breakpoint takes the mask at the exit instead, before it is
returned.

## 5. Enemies — placed, and the model mapping found

58 creatures are live on level 0 in 14 kinds, and `tools/level3d.py` now draws
them. Two things fell out:

* the actor table at `0x80185da8` is 0x88 a slot — `+0` is 0xff when free, `+2`
  the kind, `+0x1c` and `+0x1e` the radius and body height, `+0x22` the fine
  offset in the cell, `+0x2c` the position;
* **`entity_table`'s first halfword is `0x400` plus the model number**. Kind 0
  reads `0x432` — model 50 — and a player looking at the catalogue named 50 as
  the flower enemy "of which there are many on this level". Kind 0 is eleven of
  the fifty-eight.

**Found since: the disc places them.** The 16-byte stride noticed in `FDAT`
entry `3n+1` near offset 13403 was it: link 1 of the same chain the objects come
from, starting at 13000 on level 0, is the actor table, read by
`actor_table_build` (`0x800530f8`). `tools/actors.py` rebuilds a level 0
snapshot's 58 slots from it, positions and heights to the unit, so the port no
longer borrows the snapshot. The rule for when each one is drawn is read and
ported too (`godot/actors.gd`), in FORMATS.md section 17. Still open:

* **who makes the two men by the house category 8.** The disc says 1, a
  snapshot says 8, and no store in GAME.EXE writes a literal 8 into an actor.
  `emu/bp19.lua` now watches both bytes;
* **the AI**, what an awake creature does (`actor_tick`, `0x800500a8`), so the
  port's creatures stand where they woke;
* followers (categories 3 and 4, entity flag `0x10`) and actors riding an
  object (entity flag `0x10000`) are built but not placed right. Level 0 has
  none; level 3 has three. *Built right since 2026-12-10*: the port's table
  is the game's own `actor_table_build`'s on every level (§12), and
  `tools/actors.py` had stood a follower at home after its fill, 135 units
  along x from the game's;
* `0x801b25e5`, set by `player_turn`, makes the activator look at every slot on
  every frame while it is 1. What it means is not read;
* model 110 (kind 15, ten of them on level 0) has its `+3` cleared on every
  frame unless `0x801b25d9` or `0x801b25da` holds `0x5c` and the halfword at
  `0x801b2500` is non-zero. What `+3` does to the drawing is not read.

Movement is a separate matter and half done already: `actor_move_horizontal`
(`0x8004dbc8`) and `actor_move_vertical` (`0x8004e330`) are both transcribed in
FORMATS.md section 4, with gravity per monster kind out of the entity record;
`actor_move_vertical` whole, against the game's own (2026-12-11, `tools/ai.py
--vertical`). What is missing is the AI that decides where they go.

## 5b. Movement the player can change

Two things reported from play, both unverified and both worth a look when the
movement model is being finished:

* **Walking speed may rise as the character levels.** The port currently uses a
  fixed 2344 units a second, the median of a recorded walk, so if speed is a
  stat it is baked in at one value. The player stat block is at `0x801b24e0`
  and `tools/savemap.py` knows 57 persisted fields; a speed among them would
  show up as a field that moves when the character advances. Narrower now: the
  velocity `player_move` consumes is three s16 at `0x801b266c`, written by the
  helpers at `0x800307f4`–`0x80030908`, so whatever fills *those* is the speed,
  and `emu/bp14.lua` logs the number every frame.
* **Boots may change how steep a slope can be climbed, or how fast.** If so it
  is a modifier on the collision query rather than on the geometry — the radius
  and body height passed in are the only inputs the query has, and the fifth
  argument already varies from call to call. Against that: the player's radius
  `0x320` and body height `0x6a4` are *literals* in `player_move`, and so is the
  `0x100` step limit, so a boot would have to change something else — the
  velocity, or the state byte at `0x801b25e5`.

Neither has been looked for. Recorded so the observation is not lost.

*Since:* the speed cap is not a stat. `player_controller` writes 200 into it
every frame (`0x80031180`) and then changes it four ways only: **the run** --
USE held two frames, up to 336 (FORMATS "The run: USE held"; 150 129 of
150 129 logged frames, in the port as `frame_caps`) -- the slowing
(`turn_slow_timer`), the paralysis (`0x801b2568`) and a halving while
`0x801b25b4` is set -- Seath's sword's guard, set by `held_item_tick`
(FORMATS.md "The weapons' spells"), in the port now too. A faster walk
"as the character levels" would be the run, then.

## 5a'. The menu -- begun

`pause_menu` and its "use item" screen are read and in the port
(FORMATS.md, "The menus, as they are drawn"): `tools/ui.py` reproduces the
game's frames of the screen primitive for primitive (`inv1`, `inv2`, read by
`tools/gpuframe.py`), and `godot/menu.gd` draws what `tools/ui.py` draws.
Eating heals. Left, roughly in order:

* `ui_status_page` (`0x800227ec`) is in and holds: `menu1`'s frame is the
  model's, 428 of 428 primitives;
* `use_item` (`0x8005cbe0`) is whole in `tools/useitem.py`, held to the
  game's own over every level (2800 of 2800 runs), and in the port
  (`godot/useitem.gd`, the self-test 336 of 336): the truth glass, the flask,
  the figures, the keys, Silviera's key, Orladin's key, `0x80`'s 900 frames
  (FORMATS.md, "A thing used"), and the warp Ichrius' eye, wings and crown
  ask for (`warp_to`, FORMATS.md "The warp", 280 of 280 runs of the game's
  own; its fades in the port too, the flash to white and back -- FORMATS.md
  "The screen's fade", the game's own quad 840 of 840 and fade_frames 40 of
  40 -- but not for `cutscene_step`'s record `0xc` or `level_overlay_tick`'s
  `0xd`; `0x801b25ee`, which it sets, is the levels' entry 3's -- in the
  port now, FORMATS.md "The trigger rectangles"). Block 6's two statues
  are in since 2026-12-23 (FORMATS.md, "Block 6's statues": the needle's
  scene, its frames stood in against the game's own, 120 of 120; actors.gd
  runs it, the world held). Level 8's own entry 2 is in too (FORMATS.md,
  "The levels' own use of a thing": the dragon fountain's thing at object
  0x34, its flashes, the flag that puts creature 1 up; 120 of 120 against
  the overlay's own), and level 17's (the thing 0x8f flown to Orladin's
  portrait, an object made in the gold ring; 120 of 120, and as its entry
  5 makes it again the port makes it a row too), and level 4's (the
  charm's scene: object 141's light out, the level's look blended, objects
  141 and 159 gone, door 74 opened with banner 0x18; 120 of 120 with its 64
  calls of frames in order) -- every level's own entry 2 is read now. The
  port shows the scene's end and the level's light changing (the look
  routine runs since the next commit); the object's own light fading does
  not show, the objects' light being baked (below)
  -- 1, 2, 5, 7, 20, 23, 25 and 27's are in (FORMATS.md, "The levels' own
  use of a thing", 2800 of 2800; levels 1 and 2 hand a thing to a creature,
  which then talks, and level 2's opens its gate through `object_signal`),
  and what opcodes `0x53` and `0xa7` then do with level 5's levers and level
  7's pedestal is in too (FORMATS.md, "Levers", "Level 7's teleports"). give_item's and take_item's entries 6 and 11 are in
  (FORMATS.md, "A thing into the pack", 1680 of 1680 runs of the game's
  own); who reads level 2's flag `0x11`, which its entry 6 sets for the
  aquarian boots, is not found. Every level's entry 1, the frame's tick, is
  in (FORMATS.md, "What a level does every frame", 1680 of 1680 runs) but
  for level 0's flicker (object 158's `+0x10`, not kept). Level 2's lake --
  opcode `0x5f`'s arm and the switch, its entry 9 -- is in (FORMATS.md,
  "Level 2's lake", 672 of 672 runs) but for the switch's sound. What turns
  the switch, the caretaker's death -- every level's entry 19, the
  creature-death hook thirteen levels have (`0x80050868`) -- is in
  (FORMATS.md, "What a level does when a creature dies", 1680 of 1680 runs)
  but for level 15's sixteen frames of the dissolve (its two objects go at
  once), the lighting, status and sound calls, the swing clock and an
  object's `+2`, `+5`, `+0x10`, `+0x3c`, `+0x3e`, which the port does not
  keep. Level 7's entry 9 (the pedestal for Ichrius' key, opcode `0xa7`)
  and opcode `0xe8`'s arm (`0x8004a66c`), its twelve teleports, are in
  (FORMATS.md, "Level 7's teleports", 480 of 480 runs and 1440 of 1440
  frames of the game's own) but for grid_mark, the teleports' `+0xa` and
  `+1` (nothing drawn of them) and use_answer. The two screen_captures
  (`0x8003daec`) are capture.gd's since 2026-12-24: every frame's two
  packets held to the game's own (40 of 40), drawn into two buffers in turn,
  since 2026-12-26 of the window's size;
  short of the console, a black texel with the STP bit (0x8000) goes
  see-through in the port, which takes every texel that comes to 0 in 15
  bits as the console's 0x0000, and nobody has seen it on a screen
  (PLAYTEST 108);
  `place_player_on_terrain` and `collide_at_cell` are transcribed, not
  held to the game's own.
  The scenes are in (FORMATS.md, "The scenes"): cutscene_step whole, opcode
  `0xe4`'s arm and every level's entry 10, each against the game's own, and
  the player's states 7, 8 and 9, the walk to a scene and back
  (transcribed, run headless on level 2), and every level's entry 7 after
  a scene (1680 of 1680 runs of the overlays' own): the inns' nights, the
  four shrines -- the skill 20 on and `skill_unlock`, which sets the marks
  123..126 of scenes 12..15 (withdrawn: "nothing writes them, so the four
  replay") -- and the other scenes' marks; the sixteen frames a shrine's
  objects take to go are played over since 2026-12-24 (`loot.gd`
  `_play_frames`). Left: the volume and the music. `seq_lookup`'s two lines are marked
  in `seq_state` (`godot/seq.gd`), which status/records' CONVERSATION -- not
  in the port -- reads. The
  inn's night goes through the machine as the game's does (2026-10-29):
  the walk to the bed and back, the fades, the dream str_play names for a
  record of 0x10 and over (the port's own rand), then entry 7.
  Every level's conversation hook (entry 4, 45 arms) is in (FORMATS.md,
  "What a conversation makes happen", 2400 of 2400 runs of the overlays'
  own), but for what the port does not act out: the light's frames
  (`0x8005d948`) of levels 6, 8 and 17 are played since 2026-11-08
  (`loot.gd` `_light`), after the arm's other work rather than around it,
  and not `0x8003da10`'s one frame after level 6's (level 3's chooser,
  `smith_choose`, is in since 2026-11-29: FORMATS.md "The smith"),
  level 0's play clock (not kept by the port), objects switched by `+0` or
  their scale (level 17's 63, drawn in the
  level's one mesh), and object_give's frames inside the conversation's call
  (the port flies the thing after it). (`stamp_rect`'s tile and +9 bits are
  in since 2026-12-22: `doors.gd stamp_rect` copies every mask over
  `KFGrid.bytes` and keeps the collision copies in step.) The
  levels' entry 5, which `level_load` runs as each level comes in, is in
  (FORMATS.md, "What a level does as it comes in", 1120 of 1120 runs and 21
  of 21 snapshots' categories), but for the looks' routines of levels 4, 6
  and 26 (`0x801e83a4`, `0x801e83a8`, `0x801e8390`, tables of `0x8008xxxx`:
  not read), the bytes the port does not keep, the static objects' view byte
  and level 17's thing of type `0x8f` in the ring.
  What Orladin's key opens is in (FORMATS.md, "What Orladin's key opens"):
  the seals (opcode `0x17`) and what they lift (`0x10`), the pedestals
  (`0x1a`) and the key's own object in the gold ring, held to the game's own
  arms (`tools/seals.py`, 7600 of 7600 and 3240 of 3240 frames) -- but for
  their fade, which the port does not draw: `+2`'s semi-transparency and the
  lighting class `0x32` the model is blended towards by `+0x10`
  (`draw_model_plain`); no recording has a seal in it (PLAYTEST.md). No recording has a
  thing used yet: `emu/bp20.lua` logs the thing, the place, the floor, the
  page and the answer now (PLAYTEST.md);
* the chosen thing's model turning in the lists (`0x80025be8`): its state
  is in and held to the game's own -- the pick, the read, the check, the
  turn, SELECT and START turning and moving it -- and so is its drawing,
  packet for packet against the snapshots (FORMATS.md, "The thing the lists
  turn"; `godot/menumodel.gd`); every list that shows a thing runs it --
  USE ITEM, the equipment's list and BUTTON list, STORE and TAKE OUT, the
  shops, the sage -- with their prompts and guides, held to the game's own
  piece by piece but no screen run whole against it with the model in. The
  semi-transparent faces blend half and half, whatever their page's rate;
  the guide is in (FORMATS.md, "The guide");
* "equipment" is in (FORMATS.md, "The equipment screen"), its page and
  three lists run whole against the game's own (`equip_screens_check`); a bow in hand (weapons `0x1b`, `0x1c`) draws and looses
  its arrows (FORMATS.md, "The bows"). The screens hold against `equip1`..`equip4`, 8 of 8 frames;
* "status/records" is in, its CONVERSATION line among it (`text_pager`,
  FORMATS.md "CONVERSATION"); "use magic" is in, run whole against the game's own (FORMATS.md, "USE
  MAGIC"), and "storage", its guide and turning model among it
  (FORMATS.md, "STORAGE"); of "system" (`menu_system`) the page and BUTTON
  CONFIG are in (FORMATS.md, "SYSTEM"), and LOAD with its boxes
  ("checking", "loading", the failure's, `sub_80020e6c` by save_load_slot's
  answer) and the music's pause, but for the directory's order (FORMATS.md,
  "LOAD"); QUIT GAME is in (FORMATS.md, "QUIT GAME"), its "please wait"
  fading the music since 2026-12-24. OPTION 2 is in
  (FORMATS.md, "OPTION 2"), and OPTION 1 with the sample it plays and,
  since 2026-12-24, the music's volume set as the slider moves (the brightness reaches the menus' text, and since
  2026-12-24 all that is drawn -- the world, the sky, the panel, the compass,
  the held weapon -- as the colour code render_frame makes of it, FORMATS.md
  "What the brightness brightens"; the shaders are not compiled by the
  headless checks, so a look is wanted: PLAYTEST A.116); OPTION 2's third switch, the lists' turning model, is
  kept and does nothing until the model is ported. The save's control scheme
  (`0x801b25e2`, `e3`) is put into `KFPad` by `KFCard.put` and applied by
  `save_loaded_fixup`'s `apply_control_scheme`; the five display bytes are
  carried by `KFCard.put` as well;
* the shops and the inn are in (FORMATS.md, "The shops", "The inn"), but
  for the inn's night the moves of player states 7 and 9 into and out of the
  scene's place, and the rest of `cutscene_step`'s machine (the scenes with
  movies of their own, `\STR\S04..S15`, and the gates on story flags);
  service `0x30`, the sage (`sage_choose`, FORMATS.md "The sage"), is in
  but for the chosen thing's turning model;
* `pad_read_latch`'s repeat while a direction is held -- in, 2026-12-24
  (FORMATS.md, "How a menu reads the pad"): `menu.gd pad_blank` reads the
  word whole and runs `pad_drain_press` before it, held to the game's own
  blank for blank (`tools/cardq.py held_run`, 300 of 300). The game's 36
  `pad_wait_release`s are one rule in the port, a screen come up waits for
  every button to be let go (`menu.gd _process`); a screen whose call the
  game makes without one would differ, and none has been found;
* the way in and out, `sub_800305d8`, is in since 2026-11-30 (FORMATS.md,
  "USE and the menu's button": 420 of 420 against the game's own, the
  calls in order) -- USE and the menu read in the player's frame for the
  states whose arm calls it, `map_mark_seen` before the menu, and
  `pause_menu`'s answer taken as one; left of it: the order of the frame
  around the menu -- the game runs the rest of
  `player_controller`'s frame (the view, `held_item_tick`, the poison, the
  timers, what is worn) after the menu closes, the port on the frame it
  opens -- and so for the PAUSE screen (`sub_8001a634`, START held), in
  since 2026-11-30 (FORMATS.md, "The PAUSE screen": 40 of 40 frames, 100 of
  100 runs), whose frame goes on after it; its music's two cues are said,
  the port playing no music; and the main page's hidden cell readout
  (`sub_8001a9dc`, R1 and L1 held: FORMATS.md, "The menu's hidden
  readout", 40 of 40 frames);

## 5b'. Chests, and what is in them -- in the port

The lids (opcode 6), the big chests (opcode 7) and `object_give` are read and
in the port (FORMATS.md, "Chests, and picking things up"): USE opens a chest,
its lid springs open, and what is inside or on the floor flies to the eye and
is taken or put back; gold is counted. Seven opened lids in the snapshots lie
on the lid's path. Left:

* **the trap**: a lid whose `+0x3c` is not 0xff (level 0's slot 168) spawns
  effect `0x83`/`0x23` at the player every frame it opens, aimed by
  `0x80046dcc` -- neither is read;
* **`+0xe`** -- in, 2026-12-22: the flight's approach to the type row's
  `+0x10` (`loot.gd give_start`/`give_step` through `KFCreatureAI.approach`,
  left at the type row's value when the spin starts) and the big chest's
  `+0xc8` (`loot.gd thing_mode` mode 4, into `KFObjRec`'s `bias` at `+0xe`),
  what `draw_model_plain` takes as its argument `0x30`;
* **`object_give`'s special cases** -- in, 2026-12-22: types `0x86`, `0x88`
  and `0x8d` with opcode `0x70` wait on their pedestal gate (its opcode 2
  and state, `_gate_of(_pedestal_target(link))`), type `0x85` on level 7 on
  the facing, and a call with no object spawns one in front of the player
  along the view's yaw (`loot.gd _gift`, through `view_angles`), the
  overlays' way of giving things; the remaining `order` detail is the
  overlays' calls;
* **the barrels, crates and urns** (classes 9 and `0x15`, 610 in the game,
  117 holding a thing) -- *done 2026-11-08*: what they hold and what they say
  is the level's own entry 0, which `object_interact` calls last (FORMATS.md,
  "What a barrel holds"); every level's, twelve bodies, is `tools/barrels.py`,
  held to the overlays' own (2000 of 2000 runs, every line of the twelve
  tables said), and `godot/barrels.gd`, which `loot.gd`'s USE runs last
  (`_entry0`): the banners, the thing handed over through `give`'s flight and
  the walk on after it, level 2's switch turned, level 9's seals lifted. A
  player missed the barrels' "Empty" in the port on 2026-11-08. *This read
  "nothing in GAME.EXE calls object_mode to bring them back -- the level's own
  code, or a creature's death, presumably"; the first half was right, and it
  is not object_mode.* Left: **a session in the game** -- the walk is held to
  the overlays' code, not to a recording (PLAYTEST.md, item 43);
* **a recording**: nothing here has been checked frame by frame against the
  game; a bp script on the lid's arm and on `object_give`'s loop would. The
  drops (FORMATS.md, "What a dying creature leaves") lie in three snapshots as
  the model leaves them, which is consistent but not a frame-by-frame check;
  the splash a falling thing makes where it crosses the water
  (`sub_80056268`) and the layer it writes to its `+0` are not in the port.

The signs (classes `0x0d` and `0x14`) are read with USE too: `load_entry`
shows the ITEM.T page as the game does (`godot/document.gd`), and so are the
conversations -- one call of `script_interpreter` a USE (`godot/talk.gd`,
FORMATS.md "A conversation, one USE at a time"). Left in them:

* **the services** at the end of a call, by `+0x12`'s high nibble:
  `sub_80021114` (entity 6 on level 0 has 1), the sage (`0x30`,
  `sage_choose` -- *withdrawn as written:* this said "the shop"; the shop
  is `0x00`, and `0x30` is level 1's entity 15, FORMATS.md "The sage"), a
  scene (`0x40`, `sub_8002200c`, entity 7);
* **the animation**: the first line starts the talker's (`+1`, `+8`), the end
  its end one (`+0x11`, `+0xe`), and `seq_lookup` the voice. The routine
  that plays them, `actor_set_animation` (`0x8005c0d4`), is in and held:
  `ai.gd set_animation`, 300 of 300 calls of the game's own with
  `render_frame` stood in -- the animation, the clock after and every
  frame's clock (`tools/routines.py`). Script_interpreter's calls of it are
  in, 2026-12-24 (`loot.gd _talk_begin_anim`, `_talk_end_anim`, the frames
  drawn by `actors.gd play_talk` with the world held, the line held back
  until they are): 42 of the 43 conversations name an animation, level 0's
  1 by 160 before the first line and 2 by 160 at the end -- about 26 frames
  each, near two seconds, which the port never played. Checked headless on
  level 0's entity 8: 1 from 160 to 4000 and 4015 with the line held, the
  line, 2 the same, then +0xc back to 128 and the world let go;
* **level 0's entry 4 arms 2 and 4 -- in, 2026-12-24.** They read the play
  clock (`play_minutes`, `0x801b2588`, over 60) and the experience
  (`0x801b24e4`); `loot.gd _hook` handed the clock in as 0, so arm 4 never
  saw ten minutes pass and the three men came to the house only after a
  thousand experience. It hands `KFGame.minutes` now (checked headless on
  level 0's world: at 125 minutes arm 2 keeps 5 in flag 4, eleven minutes
  on arm 4 sets flag 6; 0 and 0 before). Arm 1's unequipping of the sword
  is in (`equip_weapon`, 0xff). And level 3's arm 1, once smith_choose has
  answered, stores every button but USE's into `buttons` (`0x801b265c`) so
  that nothing but USE comes in as a press the next frame: `_hook` handed
  the USE binding in as 0 and dropped the store; it hands it and writes
  `KFPad.now` now (headless on level 3's world: 0xffbf after the answer,
  0 before);
* **the speaker test**: an actor's `+1` is its model, so two talkers sharing
  a model would count as one; level 0 has none.

### The level map (`tools/livemap.py`) -- what it does not say yet

The map marks every thing on the disc as the models read it and greys what
the game's RAM says is gone (FORMATS.md, "Live map"). Not read for it:

* **what opens a lock no key is**: level 0's chests 33 and 116 read 200,
  which no key matches, and 344 reads 0xf1, "Sealed", which level 0's
  entry 19 lifts when creature 32 dies (`tools/deaths.py`); the map says
  "opened by an event" without which. Running entry 19, entry 3, entry 4
  and `object_signal` over every level for the lock writes would name them;
* **when a person gives**: the gift is the arm of entry 4 that a
  conversation asks for, and the conversation reaches the `0xf4` only past
  its `f1` guards and `f9` jumps on story flags (`tools/questgraph.py` has
  them); the map says "when the story gets there";
* **the categories as a level comes in**: entry 5 turns some (level 0's
  two men by the house 1 to 8, `tools/levelin.py`); the reading is the
  disc's, the live map RAM's own;
* **shop 0's stock**, which what is sold to any shop adds to (FORMATS.md,
  "The shops"): the map gives the disc's;
* **the menu's light on the model**: `sub_80025be8` sets a light matrix and
  colours (`0x80074a94` with 0xc00s, `0x80074a64`) before it draws, which
  the map's viewer does not copy -- it lights the model its own way.

## 5c. Doors that open, and the ones that are hidden

**The swinging doors are read and in the port** (FORMATS.md, "A door that
swings"): class 0x01, 42 in the game, nine on level 0 -- `godot/doors.gd` opens
them with USE, swings them, stamps the doorway's collision open and closed and
waits while the player stands in it. What is left, in order of how many doors
it would open:

* **class 0x02, 128 objects -- read and in the port** (FORMATS.md, "A gate"):
  level 4's walls among them. The lift's rise, with `stamp_rect` laying the
  doorway down from three templates (open, moving, shut) and the fence bit
  with them; USE opens a lock of 0xff (0xfd, 0xfe but for type 0xae), a lock
  odd and in 0x96..0xc6 opens of itself for good. `godot/doors.gd` holds to
  `tools/doors.py gate_step`, 360 of 360 frames, and gate_step to the game's
  own arm run over silv1 by `tools/mipsrun.py`, 520 of 520 -- no recording has
  a gate in it yet: a bp27 session on level 4 opening gate 96 (cell (38,23))
  would show who holds a doorway in play. The pedestals that set the other
  gates' locks (opcode 0x18) are in too (5a', the keys).
* **the lift doors, classes 0x03 to 0x05 -- read and in the port** (FORMATS.md,
  "A door that lifts"): five on level 0 and one on level 8, all six in the game
  as `tools/objload.py` reads the twelve levels. Shut, each is a stretch of
  wall the grid draws; its arm swaps the wall tile for its animated model,
  lifts it 57 frames, stamps the doorway passable at 0xc18, stands eighteen
  frames, waits for the doorway to clear and drops. `godot/doors.gd` does all
  of it, with the door's cells as a node of their own. Against `emu/bp27.lua`:
  3528 of 3528 steps, and the doorway test against the game's own answers --
  the player 1078 of 1078, the creatures 457 of 457. Who holds a door shut
  out of the player's reach is settled: the two creatures of kind 4 that live
  behind doors 51 and 123 (slots 15 and 7).
* **class 0x54, the hidden wall -- read and in the port** (FORMATS.md, "A
  hidden wall"): level 0's opens when the player steps onto the strip two
  cells west of it; held to the game's own arm over a1 (`tools/mipsrun.py`),
  140 of 140 frames. What else levels 0 and 4 place is read too (FORMATS.md,
  "What else levels 0 and 4 place"): level 0's traps never run, 0xe6 is a
  depth bias and 0x1f an ambient sound -- nothing for the port -- and the
  0xe1 triggers call the levels' own entry 3, which is in the port too
  (`godot/triggers.gd`, FORMATS.md "The trigger rectangles").
* **the levers, opcode 0x53, and two of the things they move, 0x56 and 0x58 --
  read and in the port** (FORMATS.md, "Levers"): 7200 of 7200 frames of the
  game's own arms, all of RAM but the stack. The traps, 0x51 and 0x52, are in
  (FORMATS.md, "The traps", 3600 of 3600 frames of the game's own), their
  sounds played where each stands, and with them level 18's two 0x55s, which its levers 13 and 62
  take out of the world and bring back, and its two gates, 0x5a (FORMATS.md,
  "What rolls and what shuts").
* **class 0xea and 0x32 -- read and in the port** (FORMATS.md, "The plain with no
  end", "A clock of another's"): `tools/warps.py wrap_check`, 320 of 320 runs of
  the game's own arm and world_slide. Of `object_interpreter`'s arms, against
  every object every level places, what the port has no copy of: none
  since 2026-12-14. 0x08 (FORMATS.md, "Opcodes no level places"), the last,
  is `godot/objects.gd slide`, with `object_mode` whole over the bytes
  (`mode`), held to the game's own; `loot.gd thing_mode`, which the chests
  and the seals run, delegates to `KFObjects.mode` on the rows' table since
  2026-12-22, as `use_state` below wants to. 0x57 is in
  since 2026-12-14 as `godot/objects.gd flash`, held to the game's own; the
  port does not run it, nor 0x08, as it does not 0x31 and 0x59. 0x11, Silviera's pedestal with Orladin's
  vectors (FORMATS.md, "Chests, and picking things up"), is in since 2026-12-14 as
  `godot/pedestals.gd`, with `object_use_state` over the table, held to the
  game's own; `loot.gd use_state`, which the three placed pedestals run, is
  still the first copy -- it keeps the key's slot beside the record, not at
  its `+0x40`, and leaves `init_object_record`'s scale and `+0xe` alone --
  and wants to become `KFPedestals.use_state` on the rows' table. 0xe7 (FORMATS.md, "Level 7's teleports") is
  in since 2026-12-13, its fades not acted. 0x31 (a turn of +0x28) and 0x59 (a
  block that fades out and back, the shape of its cell 0x74 and then 0x75)
  are in since 2026-12-13, held to the game's own on records changed to them;
  the port's collision reads collNN.json, not `KFGrid`, so a cell 0x59
  changes would not be felt -- no level places one. 0x12 and 0x16 (the
  fountains' clock at `+0x40`, whose reader is not found) and 0xe6 (the depth
  bias) are in since 2026-12-13 (`godot/objects.gd`, `loot.gd _marks`, held to
  the game's own by `tools/against.py`); 9 is in (`hide_named`), 0xe5 and 0xe9
  have no arm, and 0x1f is the ambient sound (`ambient.gd`), with 0x0f handed
  to an entry 9 that is `jr $ra` on all but levels 2 and 7.
* **class 0xeb, the pads -- read and in the port** (FORMATS.md, "The pads
  that carry the player"): 16 objects on seven levels, level 24's the way onto
  level 25, which nothing in the port reached before; `tools/warps.py`, 960 of
  960 runs of the game's own arm, all of RAM but the stack.
* **classes 0x00 (12) and 0x1b (23) -- read and in the port** (FORMATS.md, "A
  double door"): opcode 1's arm across a doorway three cells wide, 0x1b's
  with a partner leaf swung the other way; `tools/doors.py double_step`,
  18200 of 18200 frames of the game's own arms over all 35 doors, all of RAM
  but the stack. USE's answers by the lock are in with them: "Sealed", "Spell
  is Cast", "Doesn't Open" and "Locked" for every door, gate and lift, which
  the port did not say. No recording has one yet (PLAYTEST.md).
* **keys -- in**: a lock byte other than 0xff, 0xfd or 0xfe is either the
  number of the key that opens it or a code no key is. A locked chest says
  "Locked", and the right key from the menu sets its lock to 0xff
  (FORMATS.md, "Keys"; `python3 tools/chests.py --keys`).
* **a frame-by-frame check -- done**: `emu/bp24.lua` recorded two cycles of the
  door at (41,10) and `tools/doors.py` reproduces 226 of 226 steps. What it
  cannot see is the shove, which moves the player in the same frame the player
  moves itself; a `bp16` session opening a door would hold that.

Reported from play: some walls hide lift-up doors that open when pressed. Doors
in general are objects (see item 2), and the object record carries an
interaction state at `+0x08` that the use handler tests and sets (FORMATS.md
section 5), so a door that opens is that path. Whether the hidden ones are the
same mechanism or something in the level's own code is not known.

Worth checking against the collision opcodes that have never appeared in a log —
`0x25` (41 cells on level 0), `0x18` and `0x31`. A door that is solid until
pressed has to be solid *somehow*, and none of those three is transcribed.

## 6. Who branches on the story flags — done

`python3 tools/story.py quests` prints both ends. **43 flags are read by a
conversation** — through its `f1` guards or its `f9` — **26 are written by a
conversation hook**, and **15 are both**; those fifteen are the quest steps.
The writing end is entry 4 of a level's overlay, which the `0xf4` opcode
calls and which `tools/quest.py` reads arm by arm.

"no entity script tests or sets a flag" was the wrong corpus. A conversation
never writes a flag directly — `f7` does not occur anywhere in the 43 — but
78 `f9` and 18 guards read them, and `f4` is how a conversation asks the
level's own code to write one.

**What is left**: `story_flags` 93, 101 and 102 are not story at all —
`cutscene_step` and `level_overlay_tick` use them as phase state within a
single fade. Where the story part of the array ends is not settled.

## 7. Leftovers in the entity format

The container is read and the count corrected: **265 entities, 1617 blocks**,
sixteen pointers a record starting at `+0x38`, all dumped by
`tools/entities.py`. "3 to 8 scripts" counted from the wrong offset and
"the script bytes are transformed on load" was the same mistake seen from RAM
— block 0 is on the disc verbatim, and `entity_table_init` only turns the
offsets into pointers.

What is still open is the *first* byte of each block. Kind `0x70` is a
conversation; `0x00`, `0x02`, `0x03`, `0x06`, `0x13`, `0x18`, `0x19` and
`0x1a` are not, and nothing in `GAME.EXE` reads them.

KingsFieldRE documents a 124-byte entity structure for the first US game with
HP at `+0x1a`, dropped item at `+0x0b` and state at `+0x0e`. Our records are
definitions rather than live state, so it is a hint about the live copy at
`entity_table`, not about the disc format — see EXTERNAL.md.

## 8. The rest of the trigger graph

`tools/items.py` reads out everything the code decides directly: the three
inventory routines, the pickup rule that an object's type id is the item it
yields, and the six hardcoded use-item pairs in `0x8005cbe0` (see FORMATS.md
section 8). What is left is the data-driven majority — nine of thirteen
`take_item` calls take their id from a register, so the id is in the level's
records. Decoding those records turns the remaining conditions into a table.

## 9. Where the conditional logic actually lives

Two candidates have now been eliminated. The object parameter block does not
index the per-level table — withdrawn once the records were realigned — and
that table is not scripts at all but tile geometry, indexed by cell byte +8 and
read as fixed-point halfwords (FORMATS.md section 4).

What is left to look at: the 120-byte entity records in `FDAT.T` entry `3n + 1`,
and the object record fields, which already drive level transitions through
`+0x32..+0x3a`. Nine of the thirteen `take_item` calls take their id from a
register, so the ids are in one of those two.

## 10. The rest of the object parameter union

`+0x38..+0x3f` is settled for class `0x20` (gold) and partly for doors and
chests. The remaining classes, and the meaning of the object indices at `+0x3b`
and `+0x40`, are open.

---

## 11. What only a controller can settle

`emu/bp22.lua` arms nine breakpoints and every one is a reading nothing has
checked. TOOLS.md has the five numbered things to do in the game; in short:

* **the saved level record.** Both sides of it were read off the code and
  agree with each other, which after §4 is a weakness rather than a number.
  Pick something up and change level, and the `STATE` and `APPLY` lines are
  the stream itself.
* **the flat equipment bonuses.** `tools/equip.py` reproduces 16 of 16
  ratings from one snapshot. A second set with something else worn would
  settle the four bonuses that are read and unchecked.
* **the `0xf4` hook.** Sixty-two of them in the game and none has been seen
  run, though `tools/quest.py` now says exactly what each one does.
* **a guard or an `f9` taken.** Ninety-six branches in the conversation
  language, none yet seen taken in play.
* **the shop and the inn.** The arm of `script_interpreter` that runs when a
  talker's header `+0x12` is not `0xff`.

## 11a. A playthrough as the test

Every check so far holds one piece of the port to the game's code for that piece.
What none can see is the pieces together: the pad that carried the player
straight back (a warp the game runs inside one arm, the port over seventeen frames
of fade) came out in a headless run, not a check. A recorded playthrough
(TOOLS.md, "A playthrough") is the instrument for that, and it needs a person
once. In order:

1. **A ten-minute session** (PLAYTEST.md, B13) through the window, replayed with
   none. Scripted sessions repeat; one played by hand with the sound on has not
   been tried. Until that is done nobody should play twenty hours into it.
2. **The tables against the Python models -- passed over, 2026-12-27.** What it
   was to give, real frames of the game's own bytes, the port itself is held to
   now (5).
3. **One frame in the port -- begun, 2026-12-24.** (Why the objects' arms do
   not yet run slot by slot from `objects.gd walk_plan`, which is the game's
   walk held to its own: the arms that run the levels' code -- the lake,
   the levers, the triggers, the teleports, the scenes' rectangles -- do so
   over a copy of the port's state, `loot.gd _bytes()`, written back by
   `_bytes_back`, and one copy and its write-back cost 7.4 ms (level 0,
   headless). The groups take one each a frame at most; slot by slot, a
   copy would have to be written back before every arm that keeps its own
   rows -- a door, a chest, a trap -- or `_bytes_back` would put the copy's
   stale state of a touched door over the step its arm took meanwhile.
   What unblocks it is the levels' code reading the port's state where it
   is asked (a lazy memory behind `KFLevelIn.rd`) instead of a copy. The
   object table already is that (`m["objtable"]`: the levels' code reads and
   writes `KFObjTable` itself), and since 2026-12-25 the records it touched
   are counted as they are written (`KFObjTable.writes`, `touched_since`)
   where a copy of the 26928 bytes was set beside the table, and `put_view`
   (`put_changed` now) writes a record in one pass: 4.5 ms a pair. And the flags, the pack, the
   figures, the HP and MP, the player's place and what is worn the levels'
   code reads and writes where the port keeps them (`loot.gd live_rd`,
   `live_wr`), no longer copied in and set beside what came back. What was
   left of it, `table_sync`, 2.7 ms, went on 2026-12-26: the modules keep
   their records in the table.)
   The order itself: Player, Actors, Effects,
   Doors and Loot each ran on a clock of their own, in the scene's order (the
   player first, the objects after), where the game's is objects, player,
   creatures, effects, the level. player.gd's `_tick` runs them now in
   game_main's order (game.gd's map): the objects' arms (loot.gd
   `objects_frame`), the controller, `actors.gd game_frame`, `effects.gd game_frame`, the level's
   code (loot.gd `level_frame`), cutscene_step, light_table_step, and since
   2026-12-25 render_frame's steps that move state after it (player.gd
   `_render_frame`: the water's scroll, message_tick, the compass's spring,
   render_walk's objects and props), on their own while a routine holds the
   loop, as render_frame_bare draws those frames. And the arms across
   their modules run in slot order since the same day, object_interpreter's
   own walk (`godot/interpret.gd`; `worldcheck.gd _walk_order`, 385 of 385
   slots over five frames of level 0 in the order the game's own walk has):
   before, each module's group ran in turn, the doors first, so a lock a
   lever or a pedestal turned was met by its gate a frame late wherever the
   gate's slot comes after. And since 2026-12-27 level_load's place in the loop
   (`crossing.gd level_load`): a change is begun there, in the trigger's own
   frame; carried out it is by the node, once its read is in.
4. **One generator -- in, 2026-12-24.** actors.gd and audio.gd had their own,
   effects.gd, player.gd, levelup.gd, crossing.gd, loot.gd and props.gd asked
   Godot's; every one asks `KFRand.rand` now (`godot/rand.gd`, the BIOS's
   rule, one `next`). Left: its seed copied each frame from `0x85ec` when the
   port runs locked to a session.
5. **Locked, then free -- in, 2026-12-27** (`tools/recorded.py --port`, TOOLS.md, "A
   playthrough"). The emulator turned out not to be needed for it: its saved
   state is RAM and the registers, and `tools/mipsrun.py` runs the game on from
   there, frame for frame the recording's. The port is put at a keyframe's
   moment and goes on free, held after every frame to the game's tables, sounds and
   picture. From each of the 129 keyframes on to the next or the session's end, since
   2026-12-30: 522 226 of 522 226 frames the port does over, all of the 525 241 but the
   3015 in which a level changes, a save is read or a death ends (`--frames 100000`;
   the whole `--check` takes 300 from each).
   What the first runs found: a hold's frames drawn by a clock of their own
   (FORMATS.md, "The frames drawn inside a frame"), one too many of them for
   every page and thing taken; and a press met twice (`loot.gd pad_was`): with the
   button that took a thing first seen in the very rendered frame the game's frame fell in,
   one time in four at 60 a second, the flight was over as it began. Since, the menus
   are in it too, word for word with the picture at each, the saves with the
   keyframe's own card, and the movies; with them came the compass's ball, which
   swung once in `render_frame_bare`'s frame, and a page's frames, a vertical blank
   each in the recordings (a sign read: 43 blanks, seventeen frames, the read and the
   wait among them) and four in the port. And the change of level: the port made it on
   the trigger's frame and stood still for a second while it loaded, where the
   game's world goes on for eight frames more and has no seam (FORMATS.md, "Walking from one
   level into the next"). Left out of `--port` are the passes from the shift to where the level is
   current, twenty-odd frames each or a hundred, and those a save is read or a death ends in.
   And since 2026-12-28 the port plays them **by itself** (`--live`,
   `godot/livecheck.gd`): real nodes at sixty frames a second, its own models and disc, and
   of the recording the hands alone. Since 2026-12-30 it is held through a change of level
   too, every pass of it (below); a save read and a death it goes through on the same
   words and is held to where the game comes out of them. Over the whole of the
   recordings: 524 644 of 524 644 frames, and out of 43 of 43 changes of
   level, deaths, loads and warps where the game is; in 28 of its 512 380 passes a thing
   was drawn a frame sooner or later than there, its model just in.
   What the whole runs found that 300 frames from each keyframe had not: a warp's bank and
   music, asked for a frame of the game's late (`crossing.gd _sound_due`); the second of
   two things handed over in one call, which set out a frame after the first had gone
   (`loot.gd _goes_on`) -- one pass in all of the sessions'; and, by reading what else
   goes on after a hold, a light in a conversation, the lessons of levels 6 and 8 and
   level 17's guard, which played under the line that comes after it, and at the call's
   end with the world let go (`_hook`, `_hooked`); a scene's fade to black, which looked
   where the walk to the scene ends and not where the frame before did (`player.gd
   _pose`). By the holds' own time, a thing used from the menu, two to five blanks short
   (`hold.gd ends`, `menu.gd _eaten`). The other differences were the check's own: the
   port was not told that a change of the music was under way as a sequence begins, nor
   which of level 26's flames the hits had lit, nor that a model had come in between two
   of the objects drawn, and at a flight after a page took the button that shut the page
   for a press; one flight the console drew at five blanks a frame, where the press that
   hurries it met another of its frames (`livecheck.gd _each`: how long a frame inside a
   hold stands is the console's, as how long a pass takes is); the game's side left out
   what a movie does to the models' heap, and wrote a save over the menus' heap, after
   which the program never came out of a list with a big thing in it. And watched blank by
   blank, by thumbnails of every frame the port drew over a dozen of their stretches,
   single blanks of a picture the game never shows: a world with neither the panel nor the
   compass as a menu goes (`player.gd _overlaid`), and after a shop, whose keeper's
   parting animation began a blank after it had gone (`loot.gd _goes_on`); a black sky as
   a level comes in.
6. **The walkthrough.** The port goes from one level into the next as the game
   does, so nothing puts it back in step any more. The events of a session (`playlog.py
   events`) are the script: walk the route, finish a creature the session killed
   with the test key (by its slot, so never an NPC), take what was taken, and set
   the flags, the pack and the levels side by side.


**A replay that dies at the inn** (found 2026-11-09). Every `./emu/side.sh`
session is recorded (14 by then, 3.4 hours of game), and they replay frame
for frame -- `20261108-203500`, a 46-minute session played by hand with the
sound on: 2400 of 2400 frames from its first keyframe, 900 of 900 from its
second, 1099 of 1099 from its last to the end. But replayed from its first
keyframe the emulator dies between frames 2400 and 2700, three times out of
three: "Lua Breakpoint invoker threw an exception, deleting breakpoint ...
terminate called without an active exception". That is in the 386 314
PadRead calls the recording has after frame 2525, the player at level 0's
innkeeper, cell (28, 60) -- a conversation and the inn's menu, no game frames.
Not the map's change to `replay.lua` (the old one dies the same), not the Lua
of the callbacks (a `pcall` round each catches nothing), and not the dream's
movie (a breakpoint on `str_play` never fires first). The eleven stretches
before it of more than 20 000 calls, up to 420 972 -- longer than this one --
replay without trouble. So what is lost is the five minutes up to the next
keyframe; what
throws, and whether a session recorded with a window replays through it, is
open. To see it: `python3 -c "import sys; sys.path.insert(0, 'tools');
import playlog; print(playlog.replay('20261108-203500', key=0, until=3000))"`
and `out/run/20261108-203500/replay/emulator.log`.

**The second half of a change of level -- in, 2026-12-30.** Found the day before by
`tools/beside.py --alone`: gone on with through a crossing on the pad alone, the
port came out where the game does, but in two of four with other creatures and
`rand` elsewhere. It stood the new level up at the shift; the game does so six to
nine frames later, and the old level's creatures think on over the new ground until
then (FORMATS.md, "The two worlds in between"). Now the port does as much, and
`--live` holds every pass of a change to the game's, `level_load`'s own words with
the tables, and goes on into the next sequence with nothing put into the port.
Found on the way, by crossings the sessions have none of -- the game's own code
taken on from a session's crossing with other hands -- and in with it:

* the menu asked for inside a change waits for the level to stand, and for the
  whole of a change of the music alone (`crossing.gd stand_first`); it opened at once;
* a crossing walked back over while its music is still on its way waits for the
  drive, up to three seconds (`_over`); it did not;
* the PAUSE screen and every menu go when the button is let go, not when it is
  pressed (`0x8001a718`, `0x8001a820`, `ui_prompt`'s `0x80024e44`), and one that
  had a list with a model in it eight blanks later still, `sub_80027c8c`'s two
  `VSync(4)` (`menu.gd _ends`);
* after a menu or a page the frame under way ends in the same blank and the next
  comes two later, as `frame_limit` finds its four gone by; it came five later.

**The time a hold takes, 2026-12-30**, by `--live`'s count of blanks from the pass that
held to the next, over all the recordings', 834 with the movies left out: 599 of them the
game's to the blank, 756 within one, 794 within two. A thing taken, a light and a
conversation are exact in 322 of 331, a shop and the inn in 18 of 18, a menu within two in
372 of 375; the farthest are the saves, ten blanks short of the game's some 1400 more often
than not and 24 once. A page had taken two blanks more to go, and what
came after it in the same frame three: its look at the pad is a blank after each frame, the
next is drawn in that same one (`document.gd`), a hold's first frame after it stands as long
as its drawing takes, `frame_limit`'s four gone by -- one to three blanks at sixty-odd places
of the sessions, by what is in view, two in the port (`hold.gd`) -- and a conversation goes on
in the blank its page or its menu goes (`loot.gd _goes_on`). And since the same day the reads and the card
the game waits for with the picture standing, by the drive's own time and by the card's
(FORMATS.md, "The two worlds in between", "The card's time"; `crossing.gd _read_through`,
`_enters`, `disc.gd stands`, `begins`, `card.gd takes`), which the port had at once:

| | the game, blanks | the port |
|---|---|---|
| a death, two of the sessions' | 450, 459 | 452, 460 |
| a save read off the card and its level | 2764 | 2756 |
| a save written | 1292 | 1282 |
| `warp_to`, three of the sessions', with the menu each was asked in | 908, 823, 1442 | 906, 822, 1441 |
| and on its own level (the game's own code called from a session's moment) | 171 | 169 |
| "Data Loading", before the title's screen and after a new game's answer till its scene (the game's own code from its first instruction) | 373; 394 | 375; 395 |

**Left**:

* a movie, which the check has over at once and a player does not;
* a change of level still under way as a death, a load or a warp begins, which they wait out
  first (`crossing.gd _waited_out`);
* the console's own work: its logic and its drawing come to the drive one to two and a half
  blanks into a frame, the port at its beginning, so a thing taken may wait for its model a
  frame less. The check is told (`KFDisc.into`), a player is not.

**A slip of the game's the port does not make** (read in the code, met by no session): a
crossing on into a third level while the second's music is still on its way. The block in
hand is the first level's until a change is over, and `object_trigger` puts the tables
away under that number (`0x80017ef0`): the second level's state is written down as the
first's, and the second's is lost. The port keeps each level's as its own.

## 12. The port against the game

Every function in `godot/` now says what it is in the game (AGENT.md, "The port
and the game, one to one"; PORT.md the table). The pass that put the markers on
read each function against the code it names, and this is what it left open --
each one is also in its function's marker, as `partial` and what differs:

* **Copies of verified routines folded, and the markers of 2026-12-22 set
  back (2026-12-23).** `doors.gd stamp_rect` and `_stamp_table` and `loot.gd
  _trap_present` were copies of `objplace.gd`'s `stamp_rect`, `stamp_table`
  and `object_set_present` -- which the loader's cases hold to the game's own
  -- marked verified "through the shared routine" on 2026-12-22 with no
  check running them. They call `KFObjPlace`'s now and keep only what is the
  port's: the collision's copies of the grid synced after (cells, the upper
  tile, the lighting, the fence), a lift's drawn tiles, a trap's held scale;
  `_stamp_table` is handed each door's table addresses and stamping `+0`
  (`tools/level3d.py`, `tools/doors.py lift_tables`). Against the copies they
  replaced, on level 0: 400 of 400 random `stamp_rect`s and 24 of 24 tables
  alike, every field; and `worldcheck.gd _stamps_in_step` keeps the copies
  in step with the grid after them, 19 200 of 19 200 (a sync dropped: 19 192).
  `actor_wake`'s `grid_mark(+1)` (also 2026-12-22) is out again: the port
  works the creatures' marks out where they are asked (`actors.gd
  marks_cell`) and keeps no unmarking as a creature moves, so a mark
  written at the wake only piled up in `KFGrid`. `damage.gd hit` and
  `level_load+0x7e0` are partial again, as their notes say; `tools/portmap.py
  --rises d224758 1d73fa8` lists every rise of that day and whether its code
  moved.
* **USE's walk is the game's one walk -- in, 2026-12-23** (FORMATS.md, "What
  USE answers"). The port walked twice, `doors.gd`'s then `loot.gd`'s, and
  `loot.gd`'s reached only its rows and the fountains: the traps' arm
  (classes `0x51`, `0x52`), class `0x57`'s and the banners' (the broken
  shovel and sword, class `0xff`) were written in on 2026-12-22 under
  `match` cases no row has, and never ran; Orladin's seals (class `0x17`)
  had no arm; the levers were asked before the walk, and not at all when it
  went on after a page or a gift. Now `loot.gd _interact` asks
  `doors.gd use_slot` and `_held_use` in slot order. Level 0's four traps
  that start no other way spring to USE (`worldcheck.gd _trap_use`, 4 of 4,
  a reading's check). Held to the game's own since (the same day):
  `godot/interact.gd` is the walk over the bytes, `tools/against.py
  object_interact` 840 of 840 over all 28 levels, the arms with frames
  stood in for; gold taken ends the walk now, as in the game. What is left
  is the port's: the frames of a gift, a page, the save screen or a
  fountain, which the game runs inside its one call, are suspensions of the
  walk here. PLAYTEST.md A92 still asks for a look.
* **`player_recalc_stats` reads everything it reads now** -- the story byte
  `0x801ba9e9` is story flag `0x61`, held against the level block's byte 0;
  `player.gd` passed 0 and byte 1 until 2026-12-11 (FORMATS.md, "equip_weapon").
  The routine is held whole inside `equip_armour` and `equip_weapon`
  (`tools/against.py`, 420 of 420 each). The curse's level is kept (a hit's
  effect 1, `status_tick`), and the three bonus timers come off a save,
  though nothing in the port starts or counts them down yet -- the spells
  that do are not read.
* **What a hit leaves is whole; one of its inputs is not.** `0x801b25b4`,
  which lets no hit through and halves both of the walk's caps, is Seath's
  sword's guard: `held_item_tick` sets it when the combination's swing meets
  its blow with the action button held, clears it on every blow, and
  `equip_weapon` clears it (in the port, `guard`). `0x801b256c`, the other way out, is the
  refusal spell's timer. The lighting's background colour moves now (the
  vertex colour's alpha carries the class's; FORMATS, "What a hit leaves
  behind") -- untested by eye: the port's shaders compile only in a window.
* **`give_item` and `take_item` call the level's own hook -- in.** After the
  count changes the game calls `level_hooks+0x18` (entry 6) and `+0x2c`
  (entry 11); `items.gd give_item` runs the level's entry 6 over the pack as
  the game's bytes (`_entry6`, `KFLevelIn.entry6`), and entry 11 is `jr $ra`
  on all 28 levels, so `take_item` calls nothing (FORMATS.md, "A thing into
  the pack"; `tools/givetake.py`, 1680 of 1680).
* **The timers across a crossing -- fixed.** `player.gd carry_over` took the
  pack, the figures, HP and MP, the meters, the poison and the floor, and
  left the bonus timers, the curse, the dark and the light behind. The walk
  says the change of level writes nothing of the player's block but the
  place and `spawn_anywhere` (FORMATS.md, "What a change of level keeps"),
  and the port carries every field it keeps now. What the game does that
  the port cannot is the hundred-odd frames the load takes, through which
  the player and the timers run on; the port's load is at once.
* **`new_character` is whole** (`player.gd new_character`, 420 of 420
  against the game's own, 2026-12-11): the gold, the slots, the place, the
  spells and the rest. Where it runs differs: the game runs it in
  `sub_8002b64c` before any level and at a death without the crystal; the
  port in the new world's `_ready` (a new game, or that death's reload).
  Until 2026-12-26 it then put a new game where the world's node stands
  rather than at (`0x1f000`, `-0x3c00`, `0x4000`); only a world opened by
  itself, with no title before it, still does. `sub_8002b64c` itself is
  still `KFGame.new_options` plus this.
* **The title's layers a and b -- in, 2026-12-14** (BOOT.md, "The layers a
  and b"): their level and hold, the art at `0x40` opaque, the logos and
  the three copyright strips added, the fade-in as `open_main` runs it;
  held to `OPEN.EXE`'s own (`tools/title.py ab_check`). Godot clamps a
  colour above `0x80` (the logos' peak at `0x90`), where the GPU would
  brighten past the picture; the port's 2D has no HDR.
* **The movie's skip is behind F4 -- 2026-12-23.** GAME.EXE's `str_play`
  has no pad test: of the 124 routines it reaches only `clear_movement_state`
  touches `buttons`, to mask it, none calls `PadRead`, and the MDEC callback
  it hands on (`0x80061550`, which the walk misses: TOOLS.md, "Disassembly")
  does `LoadImage` alone -- so a movie in the game plays to its end, and so
  it does in the port now. `godot/cutscene.gd` and `crossing.gd` let
  `OPEN.EXE`'s rule skip one -- START or a face button, and Escape -- only
  with F4 on (IMPROVEMENTS.md 2). `play_movie` (`open:0x80013960`) tests
  START and the face buttons *held*, which `opening.gd` does through
  `KFPad.now`. A look in the emulator settles it (PLAYTEST.md B15).
* **The three planes, the falls and their tints are in.**
  `plane_depth_check` runs where the game runs it (`player.gd _plane_depth`,
  420 of 420 against the game's own) on the planes the port's last query
  left -- which are the game's only while the port asks the collision the
  game's sequence of questions: `_move` asks `collide_surface` again for the
  grounded tail (`0x8002f120` reads the one from the start), so on a cell
  whose layer the height picks the planes could differ. `player_move`'s
  fall to death (`0x8002f3a4`, the push falling at `0x12c` onto a floor
  `0x5000` below) is transcribed, no recording falls; `player_vertical`'s,
  first in each moving state (`player_vertical_pre`, at `0x190`), is in
  since 2026-12-24, 420 of 420 against the game's own, no recording falls
  either. The tints are in
  since (`KFGame.plane_quads`, `player.gd _plane_tints`, the game's own
  holding the model 420 of 420): the added quads as layers under the panel,
  the water's opaque back quad as the world environment's background --
  which the sky dome, drawn over it as the game's at `0x1ffe` is, hides
  wherever a level has one. Untried by eye: the port's shaders compile only
  in a window.
* **`player_controller`'s end runs in the game's order -- fixed
  2026-12-14.** `player.gd _tick` ran the view and `held_item_tick`
  (`_weapon`) inside `_frame`, before the poison and the timers, and only
  in some states; the caps and the paralysis only when walking; and
  `sub_80030e14` after the pause test. Now: the cell, `_status`, the pause,
  `_caps`, the state's arm, then for every state the poison, the timers,
  the view and the spot test (`_end_view`), `held_item_tick`, what is
  worn. The switch has every arm: 3 (thrown, `player_move` until it stops)
  and 5 (the spin a creature with `+0x28` bit 8 starts, `sub_80030af8`)
  were missing, and states with no arm walked where the game does
  nothing. Not run against the game whole: each piece is held on its own
  (PLAYTEST.md A83 for the spin). The player's two `grid_mark`s are not
  called, the port's marks being worked out from where things stand.
* **The objects ask the view by their record as it stands.** `godot/walk.gd` reads the port's object table (`objtable.gd`,
  the game's layout), which starts as the first frame leaves it
  (`objload --table`, the loader byte for byte) and which since
  2026-12-26 is where every module keeps its objects' records: a thing a chest gives is left out while it is hidden and drawn
  where the view reaches once it is out (`worldcheck.gd`), where the first
  frame's `+0` and `+3` used to decide it -- and 29 objects of level 0 with
  nodes, the chests' things and the lifts among them, were never asked of
  the view at all. **The levels' code reads and writes the table itself**
  (`KFLevelIn.rd`/`wr` route its addresses there when the memory says
  `objtable`): `_bytes()` copies no object any more, and a record's every
  byte is the levels' code's to read -- `+2`, `+5`, `+0x10`, the angles,
  which it used to read as 0 -- and what it writes of one the modules keep
  nothing of stays in the table (`worldcheck.gd`). **The chests, the
  things, the seals and Orladin's pedestals keep their records in it**:
  `loot.gd`'s rows are views of them (`godot/objrec.gd`, each field at the
  offset its arm uses -- a fall's speed at `+0x3e`, its angle of rest at
  `+0x2a`, the bob's height at `+0x40`), and since 2026-12-26 so are the
  pedestals' and `doors.gd`'s doors, lifts, gates and hidden walls,
  the levers, the traps, the pads and the triggers. What is left: the drops and the things the level's code makes
  have no node `walk.gd` finds; and the port's view is built every rendered
  frame, the game's every one of its 15. The `+0` the levels' code writes
  of an object with no row of its own is kept since 2026-12-23: before, `table_sync` put the first frame's
  back on the next frame -- level 0's entry 5 hides objects 214, 111, 62,
  195 and 172 at a new game (`+0` 0), and the table showed them 2 again --
  and an object with a node of its own (FREED) is seen again when the code
  puts its `+0` back. Seen headless with the view built: beside objects 214
  and 111 `walk.gd` leaves them undrawn now, where it drew them before.
* **The port makes its table as the game does -- the grid not yet.** As a
  level comes in, `loot.gd` has `godot/objplace.gd level_in` clear the table
  as `level_load` does (`KFObjTable.cleared`) and run the game's loader over
  the level's records (held to the game's own on every level and strewn,
  `tools/against.py`, 56 of 56), then the first pass in slot order, opcode 9
  among it (`objects.gd hide_named`, 200 of 200); level 0's table so made is
  objload's after its first frame byte for byte (`selftest.gd _coming_in`,
  26 928 of 26 928). `objtableNN.bin` is only what it falls back on. Open:
  - **what makes the 46 last slots' type 0xff -- found, in, 2026-12-22.**
    `game_main`'s `sub_8004485c` (`0x8004485c`), called once off the disc
    before the first level, marks all 396 slots free: `+4` 0xff, the type
    halfword `+6` 0x00ff, and `+0x34..+0x3c` zeroed, and it zeroes the three
    drop counters. `KFObjTable.objects_clear` is it and `loadscreen._init_game`
    calls it; `level_load`'s `+4` loop leaves the last 46 alone as the game
    does. The drop counters are `loot.gd counters` (static now, so they go on
    across a crossing as the game's globals do).
  - **the grid it stamps is not the one the port walks on.** `KFGrid` comes
    out of the loader the grid `collNN.json` was made from (`_coming_in`:
    19 200 of 19 200 collision fields), but the collision still reads the
    json; its `cells`, `upper`, `light`, `fence` and `occ` are all bytes of
    `KFGrid`, and `doors.gd`'s stamps (`_stamp`, `_stamp_table`,
    `stamp_rect`, which keep only what the port's cells keep) belong on it
    through objplace.gd's. The objects' collision reads the table since
    2026-12-24 (`collision.gd object_collide`, 1400 of 1400 against the
    game's own); `collide_target`'s object case did already.
  - **a door's state in the table is doors.gd's**, 0, where the loader
    leaves 2 with 999 at `+0x40`: `views()` writes it over once a frame
    until doors.gd keeps its doors in the table.
* **The creatures' table is made as the game makes it -- and kept as rows.**
  As a level comes in `godot/actortable.gd level_in` clears a table in the
  game's layout (`actor_table_clear`) and runs the game's `actor_table_build`
  over the level's records (`actorrecsNN.bin`) and kinds (`entitiesNN.bin`),
  with `actor_copy_kind` and `actor_stand_at_home` -- held to the game's own
  on all 28 levels and strewn, every byte of the 200 slots (`tools/against.py`,
  84 of 84; the clear 42 of 42). `actors.gd` takes its rows off that table
  (`KFActorTable.row`; level 0's 58 are `actors00.json`'s field for field)
  and from then keeps them as Dictionaries, as before. Open:
  - **the rows are not views of the table.** `actors.gd` and `ai.gd` keep
    each creature in a Dictionary of the port's names; what the levels' code
    reads and writes of an actor goes through `loot.gd`'s bridge. Making the
    rows views of `KFActorTable` (as `objrec.gd` is of the objects) is the
    step that lets `actor_select`, `collide_target` and the levels' code
    read the creatures where the game does.
  - **the floors come from the grid after the loader.** `actor_table_build`
    runs before `load_object_placement`, so its `collide_at_cell` sees the
    disc's grid; the port's collision is `collNN.json`, the grid the loader
    leaves. On the 21 cells (or their neighbours) where a level places a
    creature and the loader stamps, the answers agree as the disc has the
    kinds (each level's first case) -- six of those creatures stand on the
    floor's base -- and the strewn cases keep off them. The collision read
    off `KFGrid`, above, settles it.
  - **the game builds over the last level's table**; the port's starts
    cleared with each level's scene. Nothing reads a slot whose `+0` is
    0xff, so nothing should differ.
  - **the frame `actor_table_clear` zeroes (`0x8018facc`) and
    `actor_skip_mask`** come back from `KFActorTable.clear` for whoever keeps
    them; `actors.gd frame` starts at 0 with each scene, where the game's
    count runs on from `game_main`.
  - **`actor_retire` sends a creature to the home the table was built
    with** (`actors.gd _home`); the game's `actor_stand_at_home` works it
    out again over the grid as it stands, which differs only where a door
    or a gate has changed the home cell's collision since. Its caller,
    `actors_retire_marked`, is in (`actors.gd retire_marked`, after the
    warps' fade out and at the crystal's revive), 210 of 210 against the
    game's own.
* **The things with views are in.** The
  fairy's map (96), the papers (95, 99, 100) and Ichrius' key's choice of
  where to go (133, whose place is used as thing 0x96 + its number, the
  warp useitem.gd has) draw and answer as the game's own do
  (`tools/mapview.py`: 100 of 100 frames, 200 of 200 runs of the key's
  choice, 200 of 200 of the map's and papers' views run whole), the model
  let go before (`0x80027b5c`) and picked again after (`0x80027a9c`).
  `pad_drain_press` before each of the key's words is in since
  2026-12-24 (`menu.gd pad_blank`, the key's screen draining). The walked
  cell keeps the game's gate now (`map.gd walk`: `KFGame.level_change_busy`
  and `level_change_phase`, both 0 at rest, the port's change of level being
  at once). The map's picture is
  `map/<level>.png`, laid out as the game lays it in VRAM, not read off the
  disc as the view opens.
* **The levels' look routines run -- 2026-12-23.** Levels 4, 6 and 26 call
  the same routine of their own (level 4's `0x801e83a4`, 6's `0x801e83a8`,
  26's `0x801e8390`) to blend two lighting records of their overlay into a
  record of `light_table_source`; `KFLightTable.look` is it, on the records
  `tools/levelin.py` writes to `looks.json`, held to level 4's own by the
  self-test (`looks`, 120 of 120: the record's 48 bytes, the fraction past
  the whole and strewn records among them). `levelin.gd`'s calls run it as
  the level comes in, and the charm's scene sixteen times (FORMATS.md,
  "Withdrawn: the 108-byte records are the lighting table, not keyframes").
* **A crossing that changes only the textures keeps the world, and swaps
  them -- 2026-12-24.** Level 12's slots 143 and 144 (§1): `crossing.gd
  _cross` records the block and keeps the world when its first two bytes
  are the ones in hand, and RTIM.T 40 or 41 goes into VRAM over what the
  level the player came from left (`retextures`, FORMATS.md). Checked
  headless: from 4 the bricks, slot 144 the moss, 143 the bricks again,
  slot 0 nothing; from 5 the other way. (Slot 0 asks for nothing there at
  all: the next item.)
* **A change of level is the game's machine -- 2026-12-25.** `object_trigger`
  and `level_load` whole (`godot/levelload.gd`; `level_change_cases`, 420 of
  420 and 140 of 140), `crossing.gd` acting its levels and textures and
  `audio.gd` its bank and music. It found that a block naming its first byte
  is compared by that byte alone, so level 12's slots 0 and 3 and level 13's
  slot 0 do nothing where the port brought the level's own textures and
  music back (`tools/crossing.py target` had it so too); that a warp asks
  for its bank and music apart, and nothing when they are in hand, where the
  port began the music again; and that a warp inside a level can change
  both, where the port changed neither. Checked headless on levels 13 and 12.
* **A game starts with nothing of the last one's -- 2026-12-25.** The port
  lives through a game quit to the title, and three things came through into
  the next: `light_table_source`, which levels 4, 6 and 26 write into and
  `init_level_state` reads off the disc again (`lighttable.gd fresh`); the
  message ring, which `sub_80035394` empties (`messages.gd reset`), so a
  banner still queued came up in the new game; and what the last level left
  in VRAM, which OPEN.EXE's pictures go over (`crossing.gd came_through`,
  `vram_level`, `vram_set`). `loadscreen.gd _init_game` does all three; the
  first two held to the game's own (`game_start_cases`, 21 of 21).
* **The creatures' turns, a frame of `actor_tick_driver` -- 2026-12-25.**
  Held to the game's own (`driver_cases`, 400 of 400 frames over sixteen slots,
  the deaths through `actor_tick`'s own branch). The driver counts the
  creatures as they tick and has one in four of them choose; the port left a
  creature that died that frame out of the count, so every one after it
  chose on another's frame (350 of the 400 cases with it as it was).
* **The player's states, an arm at a time -- 2026-12-25.** The arms of
  `player_controller`'s switch for 0, 3, 4, 5, 0x10, 0x11 (to its 0x40th
  frame) and 0x12 (`state_arm_cases`, 2100 of 2100 frames), with
  `scene_walk_cases` for 7 and 9. One difference: a dying player's eye, down
  0x1f4 a frame, is held at 0x5dc, where the port left it wherever the last
  step came to, up to 0x1f3 lower.
* **Four of the player's small routines, held to the game's own --
  2026-12-25.** `strong_blow` (`strong_blow_cases`, 300 of 300) announces
  "Strength Up" (banner 1) as the hundredth strong blow raises stat 36, which the port had
  left out; `player_state_reset`, `player_tilt_spring` and the spin's start
  (`sub_80030af8`) through `tools/against.py`, 420 of 420 each, as they were.
* **When a creature appears, held to the game's own -- 2026-12-25.**
  `actor_activate` (`activate_cases`, 1500 of 1500 calls) and `actor_spawn`
  (`actor_spawn_cases`, 300 of 300). The rule was right; the spawn left out
  the pitch and the roll, which the game puts at 0: a flier that fell
  tumbling, or came down pitched, woke again the way it fell.
* **Flags 0x86 + n are "been on level n" -- 2026-12-25.** The six flags the
  conversations read and no writer was known for are `object_trigger`'s
  (`tools/questgraph.py`: 43 of 43 have a writer now). The port has set them
  at a crossing since the crossings went in, and since the item below at a
  warp, a load and a death too.
* **The ways into a level are the game's -- 2026-12-25.**
  `enter_current_level` and `level_enter_anew` whole over the same machine
  (`levelload.gd enter`, `anew`; the third of `level_change_cases`, 120 of
  120). What the port had otherwise: after a load from the pause menu, a
  death or a warp the bank and the music are asked for last, when the fades
  back are over, so the music that played goes on through them (it was cut
  as the new level came up); a level reached by a warp, or entered anew, is
  noted as visited (`story_flags` 0x86 + block, and flag 0 the highest), which
  only a crossing did; and the finale that goes on asks for bank 9 and music
  0xb on level 24 after its scene.
* **A scene's walk takes the sound with it -- 2026-12-25.** States 7 and 9 of
  `player_controller` are whole (`player.gd scene_walk`; `scene_walk_cases`,
  800 of 800 frames): the main volume down as the player is walked to the
  scene's place, the music paused, and both back on the way out, where the
  music had played on under every scene of a level. `fixed_madd` takes the
  product's low word (`ai.gd lerp_fixed`), which only a walk past its 33
  frames could show.
* **The music stands still under a new game's scene -- 2026-12-25.**
  `game_main` pauses what plays (`cue_sound`) before `str_play` and plays it
  on after (`0x80014ddc`, `0x80014eb0`), each as the PAUSE screen does; the
  port let it play under the movie (`cutscene.gd _music`;
  `opening_music_cases`, 100 of 100).
* **The music -- begun, 2026-12-24.** The 23 sequences (`VAB.T` 546..568,
  level block byte 4) are in the project and read (`godot/music.gd`, 23 of
  23 alike with `tools/vab.py`), and the voices they would key are in
  (`libsnd.gd` SsUtKeyOn, 1260 of 1260), a sequence opens as the library
  opens it (SsSeqOpen, `_SsInitSoundSeq`, `_SsReadDeltaValue`: 840 of 840)
  and plays as it plays (`SsSeqPlay`, `_SsSndPlay`, `_SsGetSeqData` and the
  arms the disc's sequences reach: 25 of 25 runs, 38 984 calls to the voice
  manager in order), and its notes key on and off as it keys them
  (`_SsVmKeyOn`, `_SsVmKeyOff`: 1260 of 1260), and the rest of the voice
  manager the arms call is in (`0x8006d770`, `0x8006d554`, `0x8006d2bc`:
  1260 of 1260); the arms call it, the whole held to the library's own as
  the 25 play (play_check: every tick the voices, registers and masks byte
  for byte, 25 of 25), and `snd_tick` runs the sequences playing and
  stopped, SsSeqStop, SsSeqClose and SsSeqSetVol with it (23 of 23 under the
  library's whole tick); and the port plays it -- `audio.gd level_music`,
  `music_start` (`sub_80015240`), `music_stop` (`sub_800152f8`), byte 4 as
  the crossing asked it, faded out first as `level_load` does (2026-12-24).
  The PAUSE screen's pause and replay are in (`cue_sound`, `sub_80067acc`
  and `snd_tick`'s arms 2 and 8, 23 of 23), and the menus' stop and start
  as they go (`sub_80027310`), and the finale's turning down and stop
  (`KFAudio.run`, on their blanks). A game's start brings the sound up as
  game_main does (`sub_8001509c`, `KFAudio.sound_init`, 2026-12-24): the
  port's sound lives the whole run, and a game quit to the title had carried
  its banks, music and pools into the next. And its exits end it
  (`sub_80015354`, `KFAudio.sound_end`), QUIT GAME's wait fading the music
  out first, and OPEN.EXE's and END.EXE's SsInit silence what still sounds
  (`KFAudio.chip_reset`): the level's music had played on under the
  title's. SsSetMVol, the chip's main volume, is in since 2026-12-25
  (`libsnd.gd main_volume`, 300 of 300; `spu.gd` holds its two registers):
  0 as a game's sound comes up, whole as the game begins and with every
  music started, down with level 25's ending, 0 at the exits. The
  reverb `sub_8001509c` sets (type 4, depth 0x28) and `init_sound`'s of
  OPEN.EXE (type 5, 0x30) are in since 2026-12-25 (`godot/reverb.gd`,
  FORMATS.md "The reverb"): 426 of the disc's 445 tones are heard through
  it, and the port had played them all dry. Left: a player's ear (PLAYTEST
  A.110, A.152). Pitch bend and controllers 6, 11, 64, 65, 91, 98 to 101 and 121
  no sequence on the disc reaches; they are left out (`control_arm`'s and
  `get_seq_data`'s markers).
* **What the level before leaves in VRAM -- settled, 2026-12-24.** A
  level's `RTIM.T` does not fill VRAM. Over the texels each level's faces
  sample (`level3d.py sampled`, the triangles' UV boxes), levels 4, 11, 12
  and 26 draw from what their neighbours leave, and `retextures` gives each
  its sets by the level the player came from (FORMATS.md, "What the level
  block's five bytes load"). Since 2026-12-26 by any level, and over what
  the title left for a save loaded from it (`rtim.py booted`). By that
  reading a save made on 12 and loaded from the title draws its stone walls
  empty until x = 47 or 53, on the console too: PLAYTEST B.14 asks for a look.
* **`actor_start_anim`'s +2 -- settled, 2026-12-23: nothing turns it on.**
  It adds 2 to the animation while `0x80199150` is set for the actor at
  `0x80199148`, and so does `set_anim` (`0x8004c184`). No instruction of the
  four executables or the 28 overlays writes either word or makes its
  address; the two routines' four loads are all that reach them, and every
  snapshot holds 0 (`tools/ai.py --anim-flag`, FORMATS.md). The port leaves
  it out, and both routines are held inside `actor_tick`'s `arm_check`.
* **A creature's waking -- two differences fixed, 2026-12-24, by reading.**
  `actor_activate` hands a creature it wakes with no entrance behaviour
  straight to `actor_pick` with the distance its waking measured
  (`0x8004c408`), so it chooses in the frame it wakes; and a part
  (category 3 or 4) takes no entrance at all, `actor_spawn` then
  `actor_pick` (`0x8004c2d0`). The port left a woken creature idle until
  its slot's choosing frame, up to three frames on, and gave parts the
  entrance (`actors.gd _woken`, `ai.gd wake`'s `entry`). Not yet held to
  the game's own: an against.py Spec of `actor_activate` wants the kinds
  with their behaviours built from a case's bytes, which the port takes
  from aiNN.json.
* **Twelve posed models a frame**, since 2026-12-27 (`posecache.gd`;
  FORMATS.md, "The cache is twelve slots"): past twelve animated models in a
  frame -- or new ones while the last frame's hold theirs -- the rest are
  drawn unposed and the weapon in hand not at all. The slots are held to the
  game's own (120 of 120 runs); a crowd is still to be looked at beside the
  emulator (PLAYTEST.md B.20). Not kept: the 77 KB the vertices share, which
  could free all twelve at once.
* **The creature machine: what is left of `actor_tick`.** Every arm a record
  on the disc reaches is in and held to the game's own (`tools/ai.py
  --arms`, FORMATS.md "The rest of the arms"), the fliers' among them, and
  the tail's part for a follower (`--tail`, "A part and its leader"). A
  part's hit passed to its leader (`actors.gd hit_slot`) and a follower's
  push handed to its leader are held to the game's own since 2026-12-25, a
  snapshot's creature made another's (tools/hit.py `_tie`; level 3's slots
  4, 46 and 50 are parts). Opcode 0x85, levels 25's and 27's entry 17, is in. Of the arms
  no record holds -- all fourteen -- are in and held to the game's own the
  same way, a record changed to their opcode (FORMATS.md, "The arms no
  record reaches"), and `actor_tick` is whole. 0x84 reads its list on past
  the record, where the port's copy of the record's bytes ends (0 there,
  the next records' in the game); its control words are dead in the game
  itself (FORMATS.md).
  Opcode 0xe reads the turn of the creature in `actor_leader`, which the
  game leaves as the last part's `actor_select` set it; the port asks
  `leader_of`, the slot the creature's own +0x22 names -- the same for a
  part, not for anything else.
* **`collide_at_cell` at a flier's home -- in.** `ai.gd _cell_floor` hands
  `KFCollision.at_cell` the radius and the height the flier gives, and
  `at_cell` is held to the game's own through `actor_table_build`'s cases on
  every level (`tools/against.py`). (Its pitch is drawn too: `_draw_basis`
  by +0x40, +0x42 + 0x800 and +0x44, FORMATS.md "The turn it is drawn
  with".)
* **The objects' light is worked out at the draw -- in, 2026-12-23; the
  props' is still baked.** A
  creature's is drawn as the game draws it -- its cell's class, the second
  class, the semi-transparency (`light.gd`, FORMATS.md "The light it is
  drawn with"). So now is every object node the build makes -- the ones that
  stand, the doors, the trees, the levers, the things lying about, the
  freed: `walk.gd light` runs `KFLight.object_light` over its record as the
  table holds it (its cell's class, `+3`, the second class `+5`, how far
  `+0x10`, its angles) whenever one of them or the light table changes, and
  the shader sums the light over the raw normal (FORMATS.md "An object's
  light"). `worldcheck.gd` holds it to the build's bake for every record that
  has taken no second class: 87807 of 87807 vertices on level 0. The things
  made at run time (loot.gd's copies of `tNNN` and `qNNN`: the drops, the
  pedestals' keys) walk.gd takes in as their nodes enter the tree, asks of
  the view and lights as it does the rest (`worldcheck.gd _made_node`).
  The traps are `lNNN` nodes and lit with the levers. Still baked: the
  props (class 54). The draw flags (`+2`) do not reach an object's drawing. The
  near walker (`+0x13` 0x40) is drawn as the plain one.
* **A thing falling into the water makes its splash, in, 2026-12-22.**
  Opcode 0x62's arm calls `sub_80056268` every frame it falls; `loot.gd
  fall_step` now takes the arm's splash callback (from `loot.gd _tick` into
  `effects.gd fall_splash`, which is `_splash_one_at` at 0x1000, 0x1770,
  0x12c), and `tools/against.py`'s 200 cases hold the call to the game's own.
* **The view's yaw is worked out, not kept.** The game sums it once a frame
  at player_controller's end (`0x80032028`: the facing, the tilt's yaw, the
  scene's `0x801b2622` and the nod's `0x801b262a`) into `0x801b260a`, and what
  reads it after takes that frame's; `player.gd view_angles` sums it again
  wherever it is asked, and has no field for the nod's yaw. `apply_damage`'s
  shake left the scene's yaw out until `tools/against.py` came to map it
  (`player.gd MEM_WORKED`). A field where the game keeps it is the cure, and
  the step after the two-figure progress (the port's state in the game's
  layout) is where it belongs.
* **The models come in as they are seen**, since 2026-12-27 (`models.gd`;
  FORMATS.md, "Which models are in memory"): 200 of 200 runs of the game's own
  `models_keep`, block by block. A scene run by itself, not from the title,
  has every model at hand, and so have the checks, whose game side is given
  them; with F4 on nothing waits (IMPROVEMENTS.md 6).
* **What the two figures at 100 % still leave out**, 2026-12-27, all of it
  small: the 77 KB the poses' vertices share
  (`posecache.gd`); a gouraud face drawn by `model_prims_flag40`, whose cue goes
  corner by corner where the port has the first corner's (what is drawn with
  +2's 0x40); and `draw_tile` turning to the far walker for a near tile when the
  frame's packets run short (`0x8003bd64`), which a window has no end of. And a
  figure says there is a copy, not that every screen has been looked at beside
  the console: PLAYTEST.md is for that.
* **The sound banks come in off the disc in pieces**, since 2026-12-27:
  `audio.gd vab_load`, `_vab_step` and `vab_upload` over `disc.gd`'s ring of
  requests (FORMATS.md, "A bank on its way"), 160 of 160 loads as the game's
  own to the last piece. The drive's time, which the game's code says nothing of,
  is that of the emulator the sessions were recorded in (`disc.gd`, since
  2026-12-28; FORMATS.md, "The drive's time"). A console's own drive is slower on
  a long way.
* **The "Program Loading" card -- read off the listing, 2026-12-23.**
  `opening.gd` draws the two POLY_FT4s `open_main+0x3e4` files: the card's
  top-left 120 x 120 at (100, 30) under its first CLUT and the words' strip,
  160 x 24 from v 120, at (80, 160) under its second, both at colour 0x60, on
  the 320 x 240 display (BOOT.md). Transcribed: no snapshot has the card,
  which stands only while OPEN.EXE loads GAME.EXE.
* **The levels' damage hook (entry 18) -- in, 2026-12-23.** `actor_take_hit`
  hands the level's own code the creature, the damage and the hit's eight
  attacks; level 0's spares creature 0x20 a blow that would not kill it
  (the port had that one as `KFWeapon.guard`), level 12's kills creatures
  0x32..0x34 outright with a hit that has none of the attacks 4..7 and
  spares them any other, level 26's marks its twelve creatures 0x28..0x33,
  lights their flames with attack 4 and opens what key 0xf1 opens once all
  twelve are marked (FORMATS.md, "The levels' damage hook: entry 18"; 120
  of 120 hits each against the overlays' own). The flames are level 26's
  props: their view mask, which its entry 5 writes too, reaches `props.gd`
  now -- before, every flame showed whatever the flags said.
* **A hit with no point on a kind with behaviour 0x16 -- as the game, 2026-12-23.**
  Bortecth hands `actor_attack_player` no point (a scale with bit 0x8000),
  which skips the back arc's test itself (`if point == 0`), and
  `actor_take_hit`'s spell path then reads the point from address 0 and 8
  for a kind that has a behaviour 0x16 -- words every snapshot holds 0, so
  the bearing is from the world's origin. `actors.gd take_hit_flags`
  skipped the test with no point; it bears from the origin now, and
  `tools/hit.py export` no longer leaves such spells out of the self-test's
  cases: 43 of its 400 are spells with no point, 16 of them on a kind with
  0x16, 8 of those turned to it and taking nothing. No kind on any of the
  28 levels lists a behaviour 0x16 (`tools/ai.py`'s kinds, to the first empty
  slot as the game walks them), so in the game the branch never runs; the
  cases lay one in.
* **One routine, one copy -- the game's arithmetic folded, 2026-12-23.**
  `facing_test` was written three times (`ai.gd`, `doors.gd`, `loot.gd`),
  `kind_behaviour_with_op` three (`actors.gd`, `ai.gd` twice), and so were
  the angles and lengths: `angle_approach` (`ai.gd`, `loot.gd`), `spring_to`
  (`loot.gd`, `player.gd`), `fixed_madd` (`ai.gd`, `loot.gd`), `angle_lerp`
  (`effects.gd`, `loot.gd`), `vec_length_2d` (`effects.gd`, `ai.gd`,
  `player.gd`), `vec_length_3d` and `vec_to_angles` (`effects.gd`, `ai.gd`).
  Every pair agreed -- two copies of `vec_length_2d` left out the word's
  mask, which `isqrt` applies itself -- and each is one function now: the
  table-free ones in `ai.gd` beside `facing_test` and `lerp_fixed`, the three
  on the root and the arctangent in `collision.gd` beside `isqrt` and
  `vec_angle`. And each is held to the game's own whole (`tools/routines.py`:
  `angle_approach`, `spring_to` and `angle_lerp` 300 of 300, the two lengths
  and `vec_to_angles` 600 of 600), where only `facing_test` and `fixed_madd`
  were; `spring_to` and `angle_approach` had been transcribed. Then
  `kind_behaviour_with_op` too, 300 of 300 over sixteen slots with an empty
  one among them, and `actor_step_note`'s arithmetic, which `ai.gd _head`
  drew itself, is `sound.gd step_note`'s, held to the game's own. `in_range`'s
  copies had gone to `KFCollision`'s before. `tools/portmap.py` still finds
  routines claimed by more than one function: mostly the pieces of one
  routine split by its callers (`collide_query`'s modes, `draw_model_plain`'s
  draws, `actor_spot_taken`'s questions); copies over another layout -- the
  rows and the bytes: `object_use_state` (`loot.gd`, `pedestals.gd`),
  `find_free_slot` (`loot.gd`; `levelin.gd`, `useitem.gd`), `has_item`
  (`items.gd`, `levelin.gd`, both held to the game's own since, 300 of 300;
  `levelin.gd`'s answered the sum of the two counts where the game answers
  0 or 1, which every caller only tested above 0) -- which go when the rows
  become views of the table. `rand` is one since 2026-12-24 (`KFRand`): every
  module had kept its own generator, where the game has one sequence.

* **What creatures throw: in** (the last arm, 0x76, a creature made, since 2026-12-27:
  FORMATS.md, "The arm that makes a creature"). `actor_animation_effects`'
  arms and the kinds only creatures throw are read and in the port
  (`effects.gd volley_fire`, FORMATS.md "What a creature's volley
  throws"), against the game's own, the lob and its arrows (0x50..0x53)
  and the charge (0x55, levels 17 and 26) among them. And the 0x8004 entry, a point along a limb pulled towards the
  player. The charge's loose ends: the branch for a creature that left its
  volley while it held one (gone) is read, never run; an 0x8002 entry's
  vertex is -1, which `model_vertex` reads before the table (no list does
  it; the port puts it at the place); `sub_800562f0`'s other modes (the
  head's vertex, a random spread, a still puff) are not in; and the port
  turns a creature's vertex by its yaw alone and one scale.
* **object_give held the world from 2026-11-23 -- fixed, 2026-12-24.** Since
  a773c15 every row of a chest's or a thing's is a KFObjRec over the object
  table, an Object; `loot.gd object_lerp` and `_give_done` still took it as
  a `Dictionary`, so the flight's first step raised a script error, the end
  another, and `KFGame.modal` stayed set: every thing taken through
  object_give -- off the floor, out of a chest, a conversation's gift --
  froze the world after its flight began. Neither check ran a give through.
  `worldcheck.gd _given` does now: a gift flown, taken with USE, in the pack,
  its row gone, the world let go (600 script errors and not over with the
  old code). And level 17's conversation arm 0 now shows the pad, object 63,
  as it sets story flag 0x52: `_hook` sent an object's lock, state, `+0x39`
  and opcode back and dropped its `+0`, `+0x3f` and scale, so the pad showed
  only once the level was entered again (`+0` 2 and `+0x3f` 0xff in the
  table after the call, checked headless on level 17's world).
* **Two more readers of a row as a Dictionary -- fixed, 2026-12-24.** A
  headless run of level 0 with USE pressed before 43 of its objects in turn
  found them: `loot.gd _heard` asked a KFObjRec `is_empty()` -- 157 script
  errors, and no seal's or pedestal's sound was ever played -- and
  `actors.gd _object_at` typed one a Dictionary, so a creature of opcode
  0x1a, which waits on a chest's state and its lid, never got the chest.
  Both untyped now; the same run gives no script error. All 28 levels' worlds
  run 300 frames headless without one, and with USE before 25 of each
  level's objects (`tools/usecheck.py`, kept since) none but levels 15 and
  18, old builds without `gridNN.bin`, whose empty grid `object_set_present`
  wrote past -- its guard asks the grid's size now. Build them again.
  `--fight` (the player before every creature, attack and magic by turns,
  every spell learned): no script error on any of the 28 levels. Of the
  levels in out/godot only 0, 4, 6 and 17 are built with their grid; the
  rest ran on older builds. `--talk` (every creature with a conversation,
  USE and the menus' cancel by turns, the talker's animation, the shops,
  inns and sage opened and left): none either; a world still held at a
  target's end says by what (a call, the talker's animation, a menu).
* **The player's step the lob leads by** (`player.gd step`, 0x801b2600):
  read off `player_horizontal` and `player_vertical`, written where they
  write it, but no recording has the word -- the lob's checks draw it at
  random. A bp log of `0x801b2600..0x801b2605` beside the position would
  hold it.
* **Casting is in, and what it casts.** `player.gd` has the
  buttons, `cast_spell`, the pending action, `skill_practice`, the USE
  stretch, the timers and the attacking arms (the aim, the creature in
  sight, the spawns), all held to the game's own code, and the effects of
  the fire ball, stone, wind cutter, haze, shudom (and its rings, 0x5e) and
  walwind (and its waves, 0x59), earth wave and bortecth (and its hold,
  0x65, with `actor_tick`'s held flinch and death), meteor (and its blast,
  0x5a, and its lead's tile test), orladin (its bursts, 0x58, and rays,
  0x5b), tornado, fire wall, fire storm (homing: `effect_home`,
  `effect_steer`) and flame (its head's vertex, its fire balls, its two
  bursts), flash (homing: `effect_seek`), lightning (its bolts and their
  spheres, and the earth wave it leaves), freeze and thedek (their trails,
  the hold, thedek's blades) -- every attacking spell -- with `effect_strike`'s creature
  half (`0x8004ceac`); and the weapons' charged swing -- the window, the
  shots, `weapon_may_cast` and
  `spell_begin` -- the combination and the second swing it starts, with
  Seath's sword's guard and the flame rod's fire ball, all held to the
  game's own (`tools/weapon.py`, `magic_check`), and the story flags 39 and
  45 unlocking their spells in `equip_weapon`. The bows (weapons `0x1b`,
  `0x1c`) draw and loose their arrows, held to the game's own the same way
  (`bow_runs`, 1688 of 1688 frames); since 2026-12-14 the port plays the
  draw's sound 0x60 and the swing's own (the record's `+0`, at 0x50), which
  it played neither of, and reads the view's angles where the game does --
  `player_controller`'s end sums them just before `held_item_tick`; no
  recording has held a bow yet (PLAYTEST.md).
  Not yet:
  `sub_8004eee0`'s arms for a creature whose `+0x28 & 3` is not 0 (freeze
  and thedek take hold by it; none in the snapshots, so the port turns
  kind 2's mark by the yaw alone); tornado's strike point, a stack
  leftover the first of a frame takes from the rest of the game's
  frame (FORMATS.md, "Tornado"; fire wall's is in), and flash's second burst,
  whose life is one (FORMATS.md, "The weapons' spells") -- the port keeps
  the words the effects leave, not what the rest of the game's frame writes
  there; `effect_seek`'s other half -- in, 2026-12-23: `sub_8002b80c`
  (`effects.gd player_near`, 420 of 420 against the game's own) asks
  in_range with the height 0xffff, not asked, and effect_seek hands it the
  cone 0x1000, any bearing; a creature's flash (volley arms 0x12 and 0x14,
  `+0` 0x83) homes on the player within 0x5dc0. The port of 2026-12-22 asked
  the height -1 and the effect's own cone, and found the player never. A
  creature's flash is held end to end now (tools/effects.py `foe-0x12` and
  `foe-0x14`: 63 of 63 runs each, the player found 1314 and 1191 times
  along them), the self-test holding the port to 24 runs of each; in the port's
  `actor_take_hit`, a part passing its hit to its actor and a follower's
  push handed to its leader (the healing and protecting six are in, and
  since 2026-12-25 drawn by each of the four matrices `+8 & 0xc` chooses --
  the protecting marks and the sparkles in front of the eye: FORMATS.md
  "The four matrices", PLAYTEST.md); the weapons' magic in play (every spell's
  effects are in now, the excellector's, triple fang's, dark slayer's, the
  moonlight swords' and `0x3c` the last, and the effects' sounds with them;
  nothing has checked them in play: `emu/bp28.lua`, PLAYTEST.md -- and
  until 2026-12-25 the port baked only the 24 models the spells up to flame
  name, so freeze's, thedek's, the weapons' and the marks' were never
  drawn; the whole resident bank now, `level3d.py EFFECT_MODELS`). The button's thing is in
  (`0x8002ff28`, 1260 of 1260 runs of the game's own stretch). The equipment screen's MAGIC and BUTTON lines are in
  (light goes on the button: magic A lists the attacking spells alone), with
  their guide, their sounds and the spells' banks.

**Found later: the whole loop beside the game's own (2026-12-25).**
tools/worldframe.py runs what `game_main`'s loop calls -- the level's objects,
the player, the creatures, the effects, the overlay's tick and the light table
-- in its order, sixty frames at a time over a scripted pad, and
godot/framecheck.gd holds the port's `_tick` to every byte that matters after
each: level 0's 480 of 480 in the build, 13 090 of 13 090 over 27 levels in a
wide run. Everything the two entries below fix came out of it. What it does not
reach: USE (tools/objectframe.py has it), scenes, warps and pages, and the
sequences of levels 25 and 27 the harness has no room for the models of.

A freeze of the game's own came out of it too: `player_horizontal` never
returns when the player is inside a diagonal wall and has no step left to try
(0x8002ebc4..0x8002ebf8, a handful of some 400 sequences, a player put down
anywhere). The port stays where it is.

**Checked: the walls with a notch and with an opening (2026-12-26).**
Opcodes 0x25 and 0x31 of a cell's shape (`collision.gd _notch`, `_opening`) were
read off the listing and never met in a check: three shapes of the levels tried
have an opening. `tools/routines.py tile_answer_cases` now draws the opcode
first and puts half its coordinates at an edge the shape names, a unit either
side of it or of the radius off it: 6000 of 6000 answers of the game's own
`tile_collision` alike, 678 cells with a notch and 243 with an opening among
them, and every edge of both moved by one unit fails.

**Checked: where USE ITEM keeps a thing (2026-12-26).**
`menu_use_item`'s end on two levels goes by where the player stands: about the
lake of level 2 the four things its overlay asks for are not eaten
(`0x8001adc0`), and by the pedestal of level 7, or on 25 and 27, Ichrius' key is
used and not asked where to (`0x8001acb4`); elsewhere its choice comes up
(`sub_8001c030`). `tools/worldframe.py --only menu` now stands the player about
those cells with the things in the pack and the cursor on one: 1635 of 1635
frames on the two levels and 6339 of 6339 over all 28; six of nine ways to
break the three routines fail there.
The models it lends the game's code go round in the memory they have, so levels
25 and 27 no longer end a sequence for want of room.

**Checked: the saves the title counts (2026-12-26).**
`OPEN.EXE`'s own `card_probe` and `card_list_saves` over 60 cards -- this game's
saves, other games' files, a neighbour's name one figure off, full, not
formatted (`tools/title.py card_runs`): the port counts as many on all of them.

**Found later, and checked: the thing the menus turn (2026-12-26).**
The turning model's state was held to the game's a call at a time, and its
packets over five snapshots; the menus run whole left it out. Now
`tools/menuframe.py` lets the game's own code read it, check it, turn it and let
it go, a read being in by the next frame, and which thing turns, where it stands
and its three angles go with the picture before each word: 6502 of 6502 frames
over all 28 levels, 320 menus, 8109 pictures, now and then with SELECT or START
held and a shoulder, which turn and move it. Nothing of the port's was wrong; a
spin of 5, a thing not picked again after a paper, or one left picked fails it.

**Found later, and checked: the main page's hidden figures (2026-12-26).**
With L1 and R1 held `pause_menu` draws the level and the cell the player stands
in; the figures were held to the game's own, when they are up was not.
`tools/menuframe.py` hands the page's own `PadRead` the word just read, and the
pictures before each word are alike with them and without: 9322 of 9322 frames
over all 28 levels, 469 menus, 11 250 pictures.

**Found later, and checked: the game played by nobody (2026-12-26).**
The frame checks call the parts; the port's own `_process`, its clocks and the
passage from one to another ran only under a person's hands or USE pressed
before a thing. `tools/usecheck.py --play SEED` plays the scene at random --
the walk, the blows, the menus, the pads and deaths, level into level -- and
counts script errors, worlds that stand and players out of the level: none in
two seeds of ten minutes on each of the 28 levels. And the world's frames go on
past a death on the level the crystal brings back to (`worldframe.py`, the
weapon read again and the blanks waited for), alike: 73 796 of 73 796
frames, 300 a sequence, of the kinds that change level and of all together.

**Found later, and checked: which page comes up (2026-12-26).**
A page read off the disc -- a sign, a book, a talker's line, what the sage says --
was held to the game's by its words and its fades alone. Now by its archive and
entry too: 2496 pages in 65 390 of 65 390 frames of the talks, the things used, the
menus and the objects over all 28 levels, and the sage's answers on level 1, the
guide's table after each menu with them. Nothing of the port's was wrong.

**Found later, and fixed: the picture itself, set beside the game's (2026-12-27).**
Every check so far stops where the console's own drawing begins. `tools/picture.py`
goes on: a sequence of `worldframe.py`'s is run, its last frame drawn whole by the
game's own `render_frame`, faces and all, the packets painted by a GPU of its
own over the level's video memory, and the port's window of the same frame put
beside it, on any of the 28 levels. The walls, the floors, the creatures, the panel
came out alike to a few of 255. What did not, and is now:
* **nothing that blends was seen against the sky.** The dome writes no depth, so
  Godot draws it among what blends, by its distance, and it stands about the eye: last.
  Spells were cut off at the horizon, and so were wings;
* **a model's blending faces all go half and half**, where the port added those the
  disc says to add (FORMATS.md, "Semi-transparency, texel by texel"): 3721 faces,
  level 17's crystals and the last boss's wings and sword solid white among them;
* **the sparkles and the protecting marks lie on the screen**, not in the space
  before the eye (FORMATS.md, "The four matrices"): the first stood in a heap low on
  the right, the second were a band under the eye and are one across the middle;
* **level 25 has no sky** (FORMATS.md, "The sky"): the earth is F4's now;
* **a spell that bursts about the eye does not fill the screen**: the GPU draws no face
  wider than 1023 dots or taller than 511, and a face whose depth and its bias fall out
  of the ordering table is not filed, so of a fire ball's spheres of sixty-four
  faces three or five are left (`effects.gd faced`, `scroll.gd`'s shader), where the port
  drew them all, one added to another, and all was yellow. The shader puts a face as
  the console does where a corner of it is behind the eye or within H / 2 of it, and
  as deep as the table has it, the mean of its corners less 240 units, or 720
  more for an effect level with the eye or above it: a ring's foot shows through the floor it stands in;
* **smoke and fire went one over the other in Godot's order**, by the middles of the
  models, where the console has each face's own depth: closer now (`effects.gd _nearer`),
  229 cells apart to 91 in the thickest of them. What is left is one model's faces
  going between another's;
* **a wall lit past white fogs from white** (`tile_prims`: NCCS, whose colour is held to
  a byte, then DPCS), where the port fogged the light as it stood and then held it:
  with the brightness turned up the walls stayed too light into the distance.
* **a tree goes as the eye comes to it**, for the same limit (`props.gd _near_trees`);
* **level 4's castle was not to be seen**: the port darkened it with distance like
  everything else, and it stands 180 m off; `draw_model_lit` never does
  (FORMATS.md, "The backdrop, class 0xf2"; `light.gd unfogged`);
* **everything dark was darker than it should be.** Godot's Compatibility renderer
  takes a spatial shader's colour through a curve and back that are not each other's
  inverse: 8 of 255 came out 1, 16 as 12, 24 as 21, and nothing over 48 changed.
  The far ends of every corridor, the shadows, and a spell's faint faces, twenty
  of them added one over another, each lost that much. `screen.gd` hands
  Godot the colour that comes out right; 28 levels' pictures now come within 1.4
  of 255 of the game's light, each channel, where some were 7 out;
* **a faint fade was no fade**: the port cut a tint of the whole screen to five bits
  before it was dithered, so 4 of 128 was nothing, and a colour that comes over the
  screen by degrees came in steps and late (FORMATS.md, `screen_fade_draw`);
* **nothing of the world is simplified with distance any more**: Godot's importer
  makes coarser copies of every mesh and draws those from afar, and some joined
  corners of two cells, which the shader draws or leaves out a cell at a time
  (`tools/level3d.py`, `threshold_pixels`).
The check of a commit takes six such pictures of level 0 since the same day
(`tools/picture.py --hold`, `tools/build.py PICTURES`), cell by cell and in the light as a
whole: the shader's rule for trees had
drawn every wall that goes behind the eye toward the middle of the map, for two
commits, and nothing that holds the state alone could see it.
Left as it is: a large face of a wall or a creature that the console drops
for the same reason, or for a corner behind the eye, is drawn here, clipped
(sat at a table, the console shows no table). And a tint of the whole screen, filed at depth
0x30, leaves alone what is filed nearer: an arrow on the string, some 350 units
from the eye, keeps its own colours while all else goes orange; here it is tinted.

**Found later, and checked: which movie plays, and where the game goes when it is left (2026-12-26).**
The name `str_play` makes of a record's byte, and of `rand` where the byte asks
for a dream, is the game's own over every byte: 356 of 356. So is what
`game_main` writes of the shell's two bytes for each word at `$gp+0x1e4` -- the
title for QUIT GAME, END.EXE with all its movies or with the last alone: 40 of
40. The three arms were written in two places of the port; now they are one
function (`game.gd exit_to`), and the QUIT GAME of the menu goes out by it.

**Found later, and checked: the scene a new game begins with (2026-12-26).**
`game_main` plays `\STR\S03.S` after a new game's first level is in, and nothing
after a save's. The game's own run whole now says which movie `str_play` was asked
for, by the record it is handed, and the port's is held to it: 84 of 84 games begun
over all 28 levels, 50 new and 34 off a card, 5038 of 5038 frames after them.

**Found later, and checked: the frame behind a menu, a save's four tries, a fountain's light (2026-12-26).**
Three stretches nothing held, each now against the game's own run whole and none of
them the port's fault: the styles `render_frame` finds in the frame a menu stands
over -- no panel, no compass, 470 of 470 menus; `save_write_slot` over a card whose
writes are refused or spoilt up to four times, 177 of 177 save menus, the boxes and
the card after byte for byte; and what every frame of a fountain's light is drawn
under, the look and the screen's fade, 216 of 216. The card's comparison had taken
bytes of a save for the level stream of another game's smaller file lying before it.

**Found later, and checked: how a tile is drawn, and the last small routines of the logic (2026-12-26).**
`draw_tile`, the largest routine still half done, is held to the game's own under any
view: the object, its turn and place, the light, colours, background and fog of its
class, 300 of 300; near and far are the renderer's two ways. With it `view_pose_set`
is whole. Of the thirty small routines no marker named, the ones that decide
something have theirs now -- `actor_select`, `model_of_type`, a pose's word for one vertex, the wait
for any button, `str_play`'s bare caller -- and nineteen are the console's
(`data/engine.json`): empty ones, the BIOS's calls, a heap block's state byte.
Left of the logic: a creature a volley makes (arm 0x76, which none on the disc
fires) and the parts that wait for the disc.

**Found later, and checked: the sky's colours and the near walker (2026-12-26).**
The dome's corners are lit as the game lights them, on all twelve levels that
have a sky (`tools/lighting.py --sky`, 11 584 of 11 584 triangles). And what
`model_prims_flag40` holds two of everything for is settled: it hands each face
to the library to be cut in four, so that the texture swims less near the eye;
the pieces are the plain walker's faces, corner for corner (43 096 of 43 096),
and a perspective-true renderer has nothing to copy.

**Found later, and checked: the colours of the walls and the floors (2026-12-26).**
The tiles of all 28 levels, drawn by the game's own `draw_tile` at random places,
turns and classes of light, come out in the colours the port gives them, corner
for corner and through the fog (`tools/lighting.py --tiles`: 1 705 of 1 705
faces far off, 5 488 of 5 488 pieces by the walker for the tiles beside the
eye). That one takes one fog a face, the mean of its corners; the port keeps a
corner's own, which at that distance is all but the same. One oddity of the game's
no level shows: past eight times the fog's depth the cue runs over its halfword
and a face comes back lit (class 63 alone could, and no cell has it).

**Found later, and checked: what a lever sets going, wherever it stands (2026-12-26).**
A lever, a key or a pad tells `object_signal` a number, and doors, gates,
traps, trees and slabs answer. The whole frames seldom had one pulled, so
`tools/worldframe.py --only signal` tells one to both sides before the first frame
and stands the player by what it works: 20 810 of 20 810 frames over all 28 levels
as the game's own. The leaves' partner that opcode 0's arm looks after stands
nowhere on the disc: every gate of levels 12 and 22 has `0xffff` there.

**Found later, and checked: what a part let go runs into (2026-12-26).**
A part whose leader is gone asks `collide_query` with `0x81`, the tiles and the
player, and nothing about a fence: `ai.gd let_go_query` answers as the game's own,
600 of 600 (`tools/routines.py let_go_cases`), and was partial by its marker alone.

**Found later, and checked: a minute and a half of the game at a time (2026-12-26).**
`tools/worldframe.py --frames 1200`, the default run's kinds over all 28 levels: 178 872 of
178 872 frames as the game's own, eighty seconds a sequence where the usual run
has four. The one difference was the check's: the last fade's colour, left by the
sequence before, under a fade that is off.

**Found later, and fixed: a teleport's half second was drawn at 320 by 240 (2026-12-26).**
`screen_capture`'s swelling and shrinking picture was the one thing the port drew
at the console's resolution, on the processor, 6 ms and more a frame. The same
quads go into two buffers the size of the window on the GPU now
(`capture.gd _open`, `_draw_due`); headless, `worldcheck.gd` reads the old ones.

**Found later, and fixed: one who drowns right after a scene is thrown by what the scene left (2026-12-26).**
A scene keeps its number, its count and the view it began with in the three
halfwords of `player_velocity`, and `player_throw(0)` -- drowned, or past the floor
of the world -- names no push of its own: the body goes by whatever is there, 8463
to the side at a time after level 2's scene, into the wall and no further. The port
kept the scene's words apart, and the dead sank straight on. They are one now
(`player.gd scene_arg`, `walk`), and `framecheck.gd` no longer has to look away from
that word after a scene. Found by `tools/worldframe.py --only scene`, 350 frames a
sequence.

**Found later, and fixed: what lies in video memory under a level can be older than the last level (2026-12-26).**
Of the levels gone through, one that writes nothing of a texture another level
draws from leaves there what the one before it did. The port asked the last level
alone and took the title's then; it goes back through them now, texture by
texture (`crossing.gd came_through`; the self-test, 72 of 72 ways through three
levels, the order turned round caught).

**Found later, and fixed: levels come into past their crossings drew some walls and floors empty (2026-12-26).**
Five levels draw partly from video memory their own textures leave alone. The port
knew what lies there only for the levels a crossing leads from; come into by
Ichrius' key or by a save loaded on another level, it took the place for empty,
and so level 12's stone walls and doors (8600 square metres of them), level 4's
floors and level 11's were see-through. Every level has its set now, and under them all lies
what the title screen left: its five pictures and their palettes off the disc,
684 256 of 685 728 halfwords as level 0's snapshots hold them (`tools/rtim.py
--check`). Level 4's palette 0x7800, which no level loads, is the title's.

**Found later, and fixed: what the console leaves solid of a creature drawn see-through (2026-12-26).**
The GPU blends a semi-transparent primitive's texel only where its colour has STP;
the rest is drawn solid. The port blended all of them when a whole model is
drawn so (a death's fading, `+0x13` 5) and in every added or taken material. Most
palettes have STP throughout, but the face and the hands of level 4's model 21 have
none, a fifth of what is drawn of it, and models 42 and 72 a fiftieth. The pages carry it now, in
the alpha (252), and `scroll.gd _solids` draws those texels solid in a pass of
their own.

**Found later, and fixed: two of the weapons' spells were silent, and the charged ones came after the swing's sound (2026-12-26).**
`spell_begin` sounds `0x63` as the excellector's charged spell is paid and `0x61`
at every blow of triple fang's combination; the port played neither. And the
charged swing's spell comes before the swing's own sound in the frame, the port
had it after. Found by counting which of the game's instructions whole frames
run at all: beside opcodes no level holds, what they had never reached was the
weapons' own spells and the rarer volleys. Both have a kind of sequence of their own now
(`tools/worldframe.py --only blade`, 14 940 of 14 940 frames, and `--only caster`,
9982 of 9982, the bosses of levels 19 to 27 among them).

**Found later, and fixed: a cell walked off the grid (2026-12-26).** The game marks
the cell the player stands in without asking whether it is on the level's grid.
Thrown past the west edge the mark lands before the table of walked cells, in the
seen bits of maps no level has (30 and 31), and a save carries them; the port left
such a mark out. Found by the frames after a crossing, 300 long (seed 393: what a
save would be, three bytes); `map_walk_cases` strews places eight cells past the
grid now, 600 of 600. Nothing on the screen changes by it.

**Found later, and fixed: the creatures and the objects were drawn in facets (2026-12-26).**
More than half of their faces are gouraud: a normal at every corner, and the
game lights each corner by its own (`model_prims`, NCDT). `level3d.py
emit_object` gave all of a face's corners its first normal, so whatever the
game shows round stood in flat facets in the port. Each corner has its own now;
the shader already lit vertex by vertex. A new check draws 195 models of the
disc with the game's own routine and compares every corner's colour: 30 560 of
30 560 triangles (`tools/lighting.py --faces`). The tiles are flat in the game too.

**Found later, and fixed: the menus stand still where the game's do (2026-12-26).**
The pad's three routines -- `pad_wait_release`, `pad_drain_press`,
`pad_read_latch` -- were stood in for when the menus were run whole, so when a
menu reads the pad was held to nothing but the listing. Now they run
(`tools/worldframe.py --only pace`): buttons held some blanks and let go, every look at
the pad at its blank and the chosen row's pulse there, 59 507 looks in 8076 of 8076
frames over all 28 levels, and 4723 of 4723 with another seed. The port read a few
blanks early, and pulsed while the game stood still:
- a list that turns a thing takes eight blanks to come up and eight to go (two
  `VSync(4)` each, `sub_80027bb4` and `sub_80027c8c`), and the port took none;
- while a screen waits for the buttons to be let go it draws nothing, and the pulse
  stands; the port's went on;
- the smith's list repeats every four blanks with SELECT or START held, as the
  others do, and OPTION 1 every three; a question over the storage or the shop does not;
- STORE's, TAKE OUT's and the shop's question waits for the buttons too: the state is
  the list's own, so the port did not ask;
- the map, a paper and the key draw two frames before they read, and two coming back.
The disc's own time is still not there: a page is in at once.

**Found later, and fixed: a creature shot down in flight lies a step off its home (2026-12-26).**
A dead creature's body gone, `actor_tick` puts it home inside its arm -- and goes
on: the brake and the vertical move take it one more step, from its home, with the
velocity it died with. The port put it home at the end of the tick. Only a flier
still moving shows it: a fire storm after it, still in the air, turned for a point
52 units off. Found by a sequence of 300 frames (level 6, seed 391, spells), 77 of
272 frames before and 272 of 272 now. The arms call the death where the game has
it (`ai.gd _gone`, `actors.gd _bury`), as they do a volley and a blow.

**Found later, and fixed: QUIT GAME, run whole (2026-12-26).**
The menus run whole answered QUIT GAME as if cancelled before it came up. Now
its question, the "please wait", ninety times round, and the music's fade under
it are the game's own, and the world goes on after as if nothing were chosen:
40 games quit in 12 593 of 12 593 frames over all 28 levels. The port's question left
the lit row's pulse alone at its confirm and its cancel; the game puts it back
at both (`0x8001f9ac`, `0x8001f9e4`), as no other question does.

**Found later, and fixed: two more writers of the stack a tornado and a second flash read (2026-12-26).**
Sequences of 300 frames, one of each kind on every level, where sixty had been
the rule: 73 629 of 73 629 frames of eleven kinds alike, and what differed before
that were two words of the stack ("What the walking leaves at `sp+0x28`",
FORMATS.md). A volley off a vertex whose arm does not aim leaves
`rot_matrix_y`'s return at `sp+0x28`, so a flash's second one lives long and
bursts; and a behaviour chosen under level 25's or 27's own code leaves the
twelve turns of its bearing at `sp+0x50` and `0x54`, where actor_tick's own
choice lies past them. A third was the check's: level 27's last model is 296 960
bytes, longer than the room it had, and the menus' draw buffers lay over its end.

**Found later, and fixed: the menus' pictures, held to the game's (2026-12-26).**
`tools/menuframe.py` ran the menus' code with the drawing stood in for, and each
page's picture was checked apart, over a state put together for it. Now the
drawing runs too, and before every word read the port's screen is held to the
game's own, sprite for sprite (18 208 frames of 18 208 over all 28 levels,
5741 pictures in the last six thousand of them, and 12 887 of 12 887 with LOAD
and 13 380 of 13 380 with a save point). What came of it:
the look OPTION 2 and the brightness give was set only as those pages were left,
where the game sets it as any screen comes up (`sub_80027198` calls
`panel_colours`), so after a save was read or a level changed the boxes went
back to plain, and a menu's first frames had the scheme before's confirm and
cancel; the status page's line showed the poison alone, of the paralysis, the
curse, the slowing, the poison and the dark; the lit row's pulse began again as
a question came up a second time, which it does only when the choice in it moves
-- and in the smith's question it did not when it moved; the letters of the
solid look past a brightness of 0xe0, whose grey is below 0 and is cut to a
byte, were not grey; the arrow on the maps turned by this frame's yaw, where
the game reads the last view's.
With it a word of the stack on level 2, whose entry 0 keeps 8 bytes more than
the others' (`barrels.gd find_object`): a tornado of the frame a thing is used.

**Found later, and fixed: a frame's first tornado strikes where the stack says (2026-12-26).**
A tornado moves its strike by three halfwords of the stack, which the tornado
before it in the same frame leaves; the first of a frame finds the walking's.
The port kept the last tornado's, so it always struck about itself. Now the
words are worked out like the second flash's life (`collision.gd low`; FORMATS.md,
"What the walking leaves at `sp+0x28`"): with a creature walking where another
stands the strike lands 10268 back along z and meets nobody, and only the second
tornado of the two hurts. What a tornado itself meets it strikes as before.
Compared with the game's own frame by frame in `tools/worldframe.py`, whose
sequences with a tornado up used to be let go at the first difference; let go
now only where the words come of a volley's aim, a menu, or a thing used
(`KFCollision.UNSAID`).
1440 of 1440 frames of six levels with nothing but tornados cast, 691 of them with
one up; with the last tornado's word instead, five of the six part ways, by the
creatures' HP and the player's experience.

**Found later, and fixed: a flash's second one bursts, and a lobbed arrow out of reach leads the player (2026-12-26).**
A flash that meets something makes a second one of its kind and hands it the
stack's words for its life. The port knew only what the effects themselves leave
there -- 1, from the last puff -- so the second one never burst. In the game the
first of a frame's effects finds what the walking left: the last cell a creature
asked the floor of, the last rectangle the player's step was asked against, and
so on, nearly always a large number, and the second one bursts beside the first
and strikes too -- 3 of 17 in 2640 frames of creatures' flashes, a puff coming
first for the rest. The word is worked out now (`collision.gd low`, `ai.gd
_leaves`; FORMATS.md, "What the walking leaves at `sp+0x28`") and compared with
the game's own in every frame of `tools/worldframe.py`, and the frames after such
a burst, which the check used to leave out, are held like the rest: seed 312, 28
levels, 6523 frames of creatures, 6551 of spells, 6720 of fights, 5854 and 6575
more, all alike.

In the same way the arrow level 16's creatures lob (`0x53`), when the player is
out of its reach, leads the player by the frames the stack has: -1, or 26 when a
push is throwing the player about (`KFCollision.lob`; it was 0).

**Found later, and fixed: the levels' code puts out the picture's tint, and a statue's guard leaves its mark (2026-12-26).**
* `sub_8003da10` with `(0, 0, 0, 0, 1)`, which level 6's lesson (`0x801e8a1c`)
  and level 8's fountain call after their light, sets the record a blow's red
  and the ramps add to: nothing of them is left on the pictures that follow.
  The port noted the call and drew on. It is done now, after the last of the
  ramp's frames (`player.gd tint_set`).
* The statue in slot `0x5b` on level 6 puts its creature's state to 0
  (`0x8005cefc`) whether it is up or not, and `actor_wake` marks its cells a
  second time; nothing takes the first mark off again. The port lays it too
  (`actors.gd statue_scene`), so the cell is asked after things as the game asks.
Both out of `tools/worldframe.py --only item`: 7148 of 7148 frames over the 28
levels.

**Found later, and fixed: a light kept from a picture drawn half way through a frame (2026-12-26).**
A creature's, a thing's or a spell's light is worked out of `tile_look` once and
kept until the table changes, and the port told a change by the frame's blends
against the frame's before. But a menu, a page, a scene or a talk draws its
pictures inside a frame, when only some of the blends are in; what was lit then
was kept for the whole table. After a spell cast from the menu in the dark a
creature stayed lit as without it (level 10, a frame of `tools/worldframe.py
--only menu`). The key is what the table is made of as it stands now: the source,
its turns, and each blend so far. Introduced the same day with the blends in the
table; 6339 of 6339 menu frames alike.

**Found later, and fixed: the title's list of saves goes by a new game's options (2026-12-26).**
`game_main` runs its block of initialisation, a new game's options among it,
and only then `read_overlay_arg2`. The port ran the block after the answer, so
after QUIT GAME the list on the title still went by the last game's buttons,
brightness, boxes and volumes, and the sounds' bank was whatever that game had
left. `loadscreen.gd` runs the block as it comes up. Behind the list it drew the
whole `LOAD.MSG` stretched over the window; it draws the two quads of
`load_data_screen` now, as the first scene does since 2026-12-23, both off one
table the self-test holds to the game's own.
Held whole: `tools/worldframe.py --only start` lets `read_overlay_arg2` run
inside `game_main`, over cards with saves of the game's own, spoilt ones, other
games' files, none or no format, the pad's words at random, and the port's
screen gets the same card and words: over the 28 levels 84 screens and the 5040
frames of the games they begin alike, the boxes, the sounds, the slot, the card
after. With the block back where it was, 401 of 1754 fail. One frame in ten the
player now wears the groundal shield, whose light no run had to show.

**Found later, and fixed: the title runs at 30 frames a second, and its sequence is the game's (2026-12-26).**
`frame_end` closes a frame with `VSync(2)` (`open:0x80013428`); the port ran
the title at 60, so the entries pulsed twice too fast, a choice faded in 0.8
of a second for 1.6 and the title gave up after 6 seconds for 12.5.
`godot/opening.gd` is written again as `OPEN.EXE` has it, one routine down the
page that waits where the game waits, and with that came:
* after a title left alone and the FromSoftware logo an attract movie comes
  before the title again, unless START ended the logo (`0x800120a4`); which of
  the two is next turns with each one played, and START on the ASCII logo makes
  it `M1.S` (`0x80011f00`);
* a movie cut short, and `M0.S` at its end, keeps its last picture while the
  sound goes down over 63 blanks (`0x800139f0`); then the pad is waited for
  (`0x80013a4c`), so a START held does not cut the title's fade-in too;
* the fade-in over, the screen stands until the pad is let go (`0x80012034`);
* the card is asked for its saves each time the title is up (`0x80011fdc`), not
  once at the start;
* `NEW` waits 30 blanks before the story (`0x800120e0`), BOOT.md said 29.
Held whole: `tools/title.py main_runs` runs `OPEN.EXE`'s own `open_main` from
its entry to its return over 40 scripted pads and cards, the movies a few
frames long, and the self-test the port beside it: 40 of 40 runs, 28 269 of
28 269 waits. Of 22 ways to break the port all 22 are caught, two of them only
since the scripts leave the title alone after a START and change the card.

**Found later, and fixed: the darkness and the light go into the light table, not over the picture (2026-12-26).**
The curse of darkness, the light, the groundal shield and the healing spells
blend the first 48 of `tile_look`'s 64 records (`light_records_blend`,
`0x800344dc`) and the frame is drawn with what comes of it. The port left the
table alone and had the world's shader move every vertex's fog and background
alike. So the flames of the level (class 54) and whatever a creature, a thing
or a spell takes of a second class past 47 -- half of most creatures' light, 0x37
and 0x3e -- darkened too, a class with a colour of its own was moved from
another's, and of two spells healing at once the last alone was seen. The port
blends the table (`KFLightTable.blend`), the shader's own blends are gone, and
the table's 6912 bytes are compared after every frame of
`tools/worldframe.py`: 19 162 of 19 162 frames alike, over the 28 levels.

**Found later, and fixed: a game begins where the game begins it, on foot (2026-12-26).**
`tools/worldframe.py --only start` leaves a game somewhere, loads the
executable's data anew over it and runs `game_main` (`0x80014bd4`) whole to its
loop, the title answered with a new game, with a save or with a slot that does
not read; the port goes through `loadscreen.gd _enter`, and what a save would
be, the object table and the frames after are compared: 16 523 of 16 523 frames alike.
Found by it:
* a new game stood where the level's node stands in the project, four and a half
  cells from `new_character`'s place (`0x1f000`, `0x4000`), and in the port's own
  flight (F1) until it was turned off;
* its level was -1 to `scroll.gd`, so the terrain was drawn whole, not by the
  cells the view takes, until the first crossing;
* a save made before any shop or the sage had been asked held zeroes for shop
  0's stock and the guide's table: loaded, the shop had nothing to sell. Such a
  save of the port's is told by the guide's table all zeroes, which no game
  has, and gets the disc's;
* the object table was not cleared between two games, and the swing's two times
  (`0x801b25a6`, `0x801b25a8`) began at 5000, not 0;
* `enter_current_level` (`0x8001796c`) runs the level's entry 5 again after the
  `level_load` that has run it, the scenes cleared between. The port ran it
  once; level 17's makes a thing at the portrait each time, so a game loaded
  there has two in the ring.

The harness had two faults of its own, found by a new seed: `starts` answered
every read with entry 97, so the new character's sword overwrote the resident
models, and the menus' stand-in for `sub_80027198` did not keep the music's
volume, by which OPTION 1's slider sounds.

**Found later, and fixed: a save holds the level it is made on, and the second one of a visit too (2026-12-26).**
The card's menus run whole in the world's frame -- `menu_save` at a save point,
`menu_load` out of the pause menu, the game's own code over a card of any
contents (`tools/worldframe.py --only save` and `--only load`) -- and the card
the port leaves is the game's byte for byte: 16 440 frames of the one and
15 785 of the other, the frames after a save put back among them, all alike.
What a save would hold is compared at every change of level besides. Found by
it:
* a save did not hold which of the level's creatures were dead: the port wrote
  that part of the level's stream only as the level was left, so a creature that
  never comes back, killed before a save on the same level, was alive in it;
* after one save on a level nothing newer of it was written, neither at the next
  save of the same visit nor as the level was left: the port's table of it went
  with the first. Doors opened, things taken and creatures killed after a save
  were forgotten;
* a crossing writes the level it leaves as it begins (`object_trigger`), before
  the player's and the creatures' part of that frame; the port wrote it once the
  frame was over;
* `script_speaker` lies among the story flags and is saved and cleared with them;
  the port kept its own through a load;
* a creature or an effect that stands still kept its light when the level's was
  changed under it (levels 4, 6 and 26);
* a level begun by itself, with no game before it, had 0xff for its bank and its
  music in the block in hand where its own crossings name them;
* a hidden wall sets bit 0x80 of its cells' `+4` as it opens and clears it as it
  shuts (`0x80048f80`, `0x80049060`); the port left it.

**Found later, and fixed: the frame a warp cuts ends on the level it leads to (2026-12-26).**
A pad, a thing that takes the player to a place, a death and a save loaded
change the level inside a frame, and the game's routines return into that frame
on the new level (FORMATS.md, "A level changed inside a frame"). The port ended
it on the old one and began the new world with a frame of its own.
`tools/worldframe.py --only away` runs such frames with the game's own
`level_load` nested in them, and the port hands the frame over (`player.gd
resume`): 414 sequences over 28 levels, 383 of them leaving theirs, 40 015
frames all alike. Found by it besides:
* a death frees every effect's slot (`0x80031d3c`); the port took what was
  flying along to level 0;
* the player's marks on the grid after a pad (none) and after a death (two);
* the stats a new character begins with are worked out by the level died on and
  the flags before they are cleared, and a warp's by the level come to;
* `sky_on` and `zone_view_byte` are one each, whatever the level, and the
  loader of a warp's level reads the zones where the player stood before it;
* the creatures' frame counter stood still on a level with none (21);
* a level whose code changes its light (4, 6 and 26) kept the first lights of
  its objects when come to by a warp;
* a level 24 pad turned once more as it carried the player off;
* a thing or a key made in a slot whose last node was on its way out got
  another name from Godot, and `walk.gd` then neither lit it nor left it out
  of the picture.

**Found later, and fixed: a crossing is held to the game's own load, frame after frame (2026-12-26).**
Every check of whole frames stopped where the player walked into the next
level. `tools/worldframe.py --only through` goes on: `level_load`'s own code to
the end of its machine, the disc's reads in at once, then the loop on the level
it leads to; the port makes its own crossing, and nothing of the game's is put
into it. Two seeds, 21 levels, 376 sequences, 36 626 frames: all alike now. What it
found:
* **the height.** `tools/crossing.py` took a crossing's fine height off twice.
  Six of the sixteen crossings that change the height set the player down 128
  too low or high (6 to 10, 8 to 23, 11 to 10, 18 to 10, 23 to 24 and back),
  and the height at which any of the crossings answers was up to 255 off. The
  arm reads the object's record now, as the game's does;
* **what the player keeps.** The clock at `0x801b2580`, which the poison, the
  MP and the skills go by, began again on every level, and so did the view's
  last angles and the speeds' caps;
* **what the creatures keep.** The game builds a level's creatures over the
  last one's; the port cleared the table, so that a creature's step or aim
  that no arm had set yet was 0 (`KFActorTable.leave`, `kept`);
* **the first frame.** The port ran the objects' state 0 as the level came in
  and once more in its first frame, a frame ahead of the game's;
* **round the grid.** The view's shades read past the grid's first and last
  rows, where the port had 0: what lies there is the weapons' table, the
  level's own entry and its tile shapes, the same whenever a level is played
  (`tools/view.py edges`, 21 of 21 snapshots). A few cells by the level's edge
  that the game hides were drawn.
Nothing of an object's record is left out of these frames any more; level 7's
teleports' clock (`+0xa`) runs.

**Found later, and fixed: a level come back to is every record's (2026-12-26).**
The port's objects wrote into the level's stream only what they kept a row of,
each module its own, and took back the same way. The check that a level is left
and come back to (`tools/objectframe.py`) now strews the locks (`+0x38`) and
the bytes after them (`+0x39`) of a third of the records and puts keys on the
pedestals, and holds the stream, all 396 records and the 200 creatures after
the first pass: 215 of 215 returns over the 28 levels, and every way of breaking
it that was tried is caught by one of the two seeds. What it found: a key the stream makes (`0xf3`) had its `+8` put to
0x63 where the game's reader leaves it alone, and the things it makes had
`+0x3a`, `+0x3c` and `+0x3e` zeroed where the game leaves them. Neither shows.
The writer now reads the object table itself, as the game's does, so that no
class can be forgotten; `doors.gd`'s two stretches of it are gone.

**Found later, and fixed: two flashes in a frame, and the second thing a scene takes (2026-12-26).**
Sequences of two hundred frames (`tools/worldframe.py --frames 200`), where they
had been of sixty:

* **A flash after a light was twice as strong.** The two records of the screen's
  rectangles stand from `render_flags_reset` to the next, and a rectangle's
  colour is its record's over the count: the last of a light's frames leaves a
  count of one and black, so the paralysis's orange after it in the same frame
  is halved. The port made the records anew at every `status_tick`; they are
  `KFGame.tints` now, and only the reset empties them.
* **Of two things a scene takes away the second stayed.** On levels 4, 13 and 26
  a scene's end fades two objects out, one after the other, over frames of its
  own. `loot.gd _play_frames` kept the records as the code left them for what
  its first frame showed, and put only those back at the end: the second was
  left faded out and still there, its type never 0xff.

And what a creature's earth wave takes from the stack is left out of the check
as the spells' is: its volley hands it the velocity of whatever aimed before.

**Found later, and fixed: the sounds were brighter than the chip's (2026-12-26).**
The SPU plays a sample back through a Gaussian over four of its points,
whatever the pitch, and Godot along the straight line between two: the port's
sounds had up to 6 dB more at the top. The difference between the two, worked
out of the chip's table (psx-spx) over the sample's band, is five weights, and
`tools/vab.py` puts them on the samples as it writes them for the port
(`as_played`). Against the chip's own formula over 25 of the disc's samples
at five pitches the error falls by 6 to 8 dB (FORMATS.md, "The interpolation").
The sounds, unlike the frames, have nothing of the console's to be held to:
the emulator's SPU is another's reading of the same chip.

**Found later, and fixed: every sound lost its first sixtieth of a second (2026-12-26).**
`spu.gd` gave Godot's players the level each voice's envelope had come to at
the last vertical blank, and a voice just keyed on has come to 0: it began to
play at once and at -80 dB, and was let up at the next blank. The chip's attack
is over in a few samples for nearly every tone there is -- of the disc's 445,
half are at 0.98 of their loudness over the whole of that first blank -- so what
was lost was the blow itself: the front of a step, a hit, a door, and of every
note of the music. A voice is given now the mean of what its envelope does until
the next blank (`_coming`), from the key-on and the key-off as they come, and a
volume the moment libsnd writes it; the self-test holds it to the
sample-by-sample reference, 160 of 160 envelopes.

**Found later, and fixed: a page hurried through, and with what (2026-12-26).**
`load_entry` marks in the player's buttons whether the page was shut by USE --
what `script_interpreter` asks before the next line -- in three places, and the
port had one: the press the wait between the fades meets. The press that cuts
a fade short counts as well (`0x800440cc`), and a button still down as a fade
comes to its end (`0x80044134`); the last of them stands. So a talk hurried
with another button while the line was still fading in went on in the port and
ends in the game, and one shut with another button but with USE pressed in the
fade out goes on in the game. The whole-frame check had the opposite written
into its own stand-in, and passed; `load_entry` runs whole there now, on pad
words of its own: 31 427 of 31 427 frames, 778 pages in them. And
`tools/readables.py` holds the port's page to the game's quads: 60 of 60 pages.
The page takes 255 texels across 256 pixels, so its right half stands a pixel
further right than the port had it.
And the last frame of the fade out was never on the screen: the port shut the
page as it drew it.

**Found later, and fixed: every sound of a frame, call for call (2026-12-26).**
The whole-frame check (`tools/worldframe.py`, `framecheck.gd _heard`) stood the
sounds in for nothing until now. It runs the game's own `sound_play_3d` and
keeps every call of it and of `sound_play` -- the sound, the place, the reach,
the note, the loudness of each ear -- in order, the drawing's zones among them,
and the listener after the frame; `vblank_count` goes on in both. 54 556
of 54 556 frames over 28 levels, ten ways to begin.
What it found:

* **A creature's fire ball left without a sound.** `actor_animation_effects`'
  arm for 0x00, 0x56 and 0x66 calls `sound_cue_at(0x31, the point)` itself
  (`0x8004f5cc`); FORMATS.md had it, the port did not, and `volley_check` stood
  that call in for nothing and said nothing. It logs it now, 3687 of 3687.
* **Level 13's levers beeped.** There a lever sounds its type's `+0xf` plus
  0x1f0 (`0x80048c7c`), by the level block in hand, which `loot.gd live_rd` did
  not answer for: the port played sound 9, a menu's. `tools/levers.py` hands the
  arm that byte itself, so it never showed.
* **The zones kept clocks of their own.** `ambient.gd` had the zones out of a
  file, their clocks 0, so a zone the player came into a level in sounded at
  once; the game's records come in with `vblank + 6 * +0x3e`. It reads them off
  the object table now, and puts the clock back there.
* **The ear went ahead of the frame.** The port moved the listener with the
  camera, before the creatures and the effects; the game after the whole
  frame's logic, so a frame is heard from where the last one left the eye.
* **A creature's sound was where it had moved to**, not where it stood as its
  frame began; and the effects' sounds came a rendered frame after they were
  asked for.
* **The sky** goes out once its record is forty cells off, which is past the
  edge of the map: only the mark in the table knew (`walk.gd _drawn`).
* **The three counters of the vertical blank** begin at 0 with a game
  (`timers_init`); the port's ran on from the last.

And the background behind everything is black, as `frame_begin_3d` clears it
(it was a very dark blue).

**Found later, and fixed: what the frame draws flat, packet for packet (2026-12-26).**
`tools/mipsrun.py` has the GTE's drawing commands now -- RTPS and RTPT, NCLIP,
AVSZ, NCS, NCCS and NCDS with their threes, DPCS -- and with them the game's
own `render_frame` runs whole. The machine is held to the console:
`tools/worlddraw.py` draws the snapshots' frames of the world again, and every
packet is one the console sent -- 9200 of 9200 of the terrain, the panel and
the compass over twelve snapshots, and 2269 of 2269 of the whole of three
frames nothing walks in, but the sky. So the whole-frame check takes what
`render_frame` files flat -- the hand, the panel's sprites, the banner, the
compass's faces, the tints and the fade, in the GPU's order -- and holds the
port's nodes to it, 32384 of 32384 frames over 28 levels, eight ways to begin,
at every style of the panel and the compass and five brightnesses. What it
found:

* **Every flash was half as strong.** The two rectangles over the screen
  (`0x8003d64c`, `0x8003d79c`) are a white texel under a colour, where 0x80 is
  the whole of white; the port took 0xff for it. The red of a hit, the poison,
  the paralysis's orange, the curse, the fountains' light and the spells'.
* **Which goes over which.** Of the two the subtracting is drawn first; the
  planes' tints go over a fade at their depth; and the fade of the dying takes
  the panel and the compass with it but not the banner. In the port the
  order was the one the layers happened to be made in.
* **Level 10's letters have a shadow.** `hud_sprite` puts a subtracting sprite a
  pixel right and down on that level alone (`0x80041b80`).
* **The compass is a shade darker.** `draw_model_cell_lit` leaves the vertex's
  z where the other drawers leave the fog's share, so the ball goes a hundredth
  part to black, every corner of a face by the first one's; and the pitch goes
  into RotMatrix as its halfword stands, 0xffd and not -3, which the table
  answers a unit apart.
* **The water's row** is one for the whole run, as the compass's yaw is; the
  port began it anew with each level.

**Found later, and fixed: a creature a warp finishes off leaves its mark (2026-12-26).**
`actors_retire_marked` (`0x8004b794`) puts away for good each creature of
category 1 caught dying as the player warps or is revived: `+9` 3 and home.
It does not call `grid_mark`, so the count the creature had added to the cells
about it (`+2 >> 2`) stays until the level is loaded again, and
`collide_query` goes on asking there after things that are not. The port works
the creatures' marks out from where they stand and lost it with the
creature; it goes into `coll.drift` now, with what the warps leave. Found by
the whole-frame check with things used: a creature dying on levels 4 and 10 as a
gate's stone took the player away.

**Found later, and fixed: the ground the game changes as it goes (2026-12-26).**
The port drew a level's tiles as one mesh, built off the grid the loader
leaves and lit by the first frame's `tile_look`, all of it always. The
picture's check, handed the calls `draw_terrain` makes to `draw_tile`, showed
four things it left out, and all four are one: the game draws the terrain
from `level_grid`, `view_table` and `tile_look` as they stand that frame.

* **What `stamp_rect` lays down.** The levels' own code copies a block of the
  grid over another -- tile, height, turn, shape -- and the port took over the
  shape and drew the old ground. Level 1's bridge at (27, 17), seven cells, until
  flag `0xd` a gap and after `0xc` one again; level 6's twelve cells at (58, 53)
  by the aquarian boots; level 10's (65, 49); level 14's two doorways, (33, 2)
  and (12, 72), walled up until flag `0x14` is 2; level 16's (12, 1) by flag
  `0x52`; level 17's three steps at (72, 48) by `0x53`; level 20's six cells at
  (38, 13) by `0x56`; the lake's seventeen stones of level 2 and their like on
  17 (opcode `0x5f`).
* **The pendulums that come out of a wall.** Twenty-nine traps of class `0x51`
  whose `+0x3b` is not `0xff` (levels 0 and 18) take the wall's tile out of their
  cell while they are there, as those of class `0x52` do; for these alone the
  builder had no tile apart, and the wall stood in the trap.
* **The levels' looks.** Levels 4, 6 and 26 blend two light records into
  `light_table_source` as flags go up; the models were lit anew, the walls
  and floors not.
* **What the view does not name.** A cell whose `view_table` byte has no bit 2
  is not drawn. The port drew it, black past the fog's far -- over the sky on
  the open levels.

`godot/terrain.gd` does as the game does: the mesh's own tile where a cell's
four bytes are the loader's, a node of its own out of tilesNN.gltf where they
are not, nothing where the view has nothing, the shader reading `tile_look`
by each tile's class and turn. The nodes the lift doors, the traps and the big
chests had for their cells (`tNNN`) are gone with it: the grid says it all.

**Found later, and fixed: a face has one side (2026-12-26).**
Every model of the port was drawn from both sides; the game drops a face turned
away, by the order of its points on the screen (4c above, FORMATS.md, "The
models are culled, by the order of their points"). The triangles are wound
glTF's way now and the materials have one side, the sky's shader too. Leaves of
two sheets no longer fight each other, and a semi-transparent model is blended
once and not twice.

**Found later, and fixed: the pages of eight bits a texel (2026-12-26).**
`tools/level3d.py page_texture` wrote the texture pages of four bits a texel
and gave everything drawn from any other one plain colour, (0.8, 0.75, 0.7),
with a note on the console. Bits 7-8 of the TPAGE say 1 -- eight bits, 256
colours along the CLUT's line -- on all of level 27's tiles, 12 800 triangles;
on level 25's tiles and its sky, which is the Earth above the Moon's craters;
on the two creatures that stand there, models 100 and 101; on a sheet of level
22 at cell (66, 41), a face in the wall at rate 1; and on the bank's model 43,
the sky of level 25 again. `tools/rtim.py page` reads both depths, and nothing
on the disc's 28 levels is left with the plain colour. Found by the picture's
check (framecheck.gd `_one_sided`), which met a material of two sides. No
snapshot stands on those levels: a look in the emulator is PLAYTEST.md's.

**Found later, and fixed: the picture beside the game's own, and what it showed (2026-12-26).**
Up to here the whole-frame check held the *state* after every frame; what the
nodes made of it nobody compared. Now the game's own `camera_pose`,
`view_pose_set`, `view_table_build` and `render_walk` run after every frame of
its loop with only the three draw routines stood in for, and
godot/framecheck.gd holds the port's picture to each call they get: which
creature, object, effect, flame and sky is drawn and which is not, and of each
the place, turn, scale, pose and model (the reach of the node's vertices along
seven axes of the model and the triangles there are), the light and colour
matrices, the background and the fog, the blend, the object of the model; and
the view's angles, `view_table` and the marks for the sound banks. 60 830 of 60 830
frames over 28 levels, eleven ways to begin.
What it found:

* **The bodies in the coffins.** Seventeen objects of class 0xd ("Skeleton",
  "Dead Body") lie in the coffins and chests of levels 4, 15, 18 and 23, their
  `+0` taken off by the lid's arm until it opens. tools/level3d.py gave no node
  to a record hidden on the first pass, so the lid opened on nothing.
* **29 flames in the wrong place.** `level_props_init` asks `collide_at_cell`
  with a radius and a height of 0; the port asked with the player's, and a
  flame by a wall took the wall's top for its floor: 9 to 11 metres too high on
  levels 8 (2), 19 (all but the first), 20 (3) and 24 (4), a quarter of a metre on
  level 9 (4).
* **Every object of a model at once.** 112 records are of a model of two or
  three objects, of which `+1` from 0x80 up names the one to draw: a door shut,
  on the move and open, level 7's gates asleep and awake. The builder ran them
  all into one mesh. walk.gd parts them (`_part`, `_parted`).
* **The drawn mark**, `+3` bit 0x80, which the doors' arms look at, was never set
  (walk.gd `_drawn`); so a door's `+0xe` never moved.
* **A frame late**: what the level's code did to a lever, a slab or a pad showed
  a frame after; the marks for the creatures' banks were made by the view of the
  frame before, and a level with no creatures let none of the last one's go.
* **Level 26's hook** runs `sub_80030e14` once more in a hit that lights its
  flames; the port left it out, and a darkness was a frame behind.

Not compared: what `draw_model_at_eye` is handed for the sky beyond that it is
drawn, a prop's light (baked, always class 54), and the cells of `view_table`
off the grid, where the game's shades read whatever lies about it.

**Found later, and fixed: the compass keeps its ball through a change of level (2026-12-26).**
The ball's yaw (its record's `+0x1a`) and its speed (`gp+0xd8`) are one pair in
the game's memory, as are `actor_tick_driver`'s frames (`0x8018fac8`) and the
props' clock (`0x80182964`), which only the start of a game puts to 0. In the
port they were each level's nodes' own: after every crossing, warp and death
the ball began at north and swung round to the view, and the creatures' turns
among the frames and the flames' began again. Static now, `loadscreen.gd
_init_game` puts them to 0.

**Found later, and fixed: the magic meter as a game begins and after a death (2026-12-26).**
`new_character` writes nothing of `0x801b2506`: `game_main`'s `block_zero` (0x67
words from `0x801b24e4`) leaves it 0, and a new game's gauge fills from
nothing; after a death without the crystal it is what it was, as are the push,
the tilt's speed and the byte a warp sets (`0x801b25ee`). The port began each
new world's player with a full gauge and the rest at 0. `new_character` runs
over the one who died now (`player.gd _ready`, `arrive["anew"]`);
`titlecheck.gd` goes through CONTINUE, LOAD and a death.

**Found later, and fixed: what a LOAD from the pause menu leaves of the player (2026-12-26).**
`save_restore` and `save_loaded_fixup` write over the player who stands there,
and `game_main`'s `block_zero` is not run: the magic meter, the flash and the
push stay as they were. The port took the save up over a new player, its magic
meter 0 as after the title, and the gauge filled again from nothing. The menu
hands the player over as a crossing does now, and `take_save` goes over that.
200 of 200 runs of the three routines (`tools/routines.py load_cases`), and
`titlecheck.gd`: 0 after CONTINUE, as it stood after LOAD.

**Found later, and fixed: what flies crosses into the next level (2026-12-26).**
No routine a change of level runs frees an effect's slot -- `sub_8005bbf4` is
`game_main`'s, once a game -- and `world_shift` moves the 128 with the player,
but for those that stand by something else (`+8` with both bits 0xc). So a
bolt, a flame or a puff goes on where it was over the new level, after a warp
and a death at the same numbers, unshifted. The port's effects ended with the
world they were in. `effects.gd cross` hands the table on now, and takes it
over before any node's `_ready`: the player's comes first and puts a loaded
save's protecting marks into it (`0x1a`, `0x1b`, `0x1c`), which the effects'
own `_ready` then wiped -- after CONTINUE and after LOAD the marks were gone
until the timers ended. `world_shift` over the slots, 300 of 300 runs of the
game's own (`tools/routines.py shift_cases`); a fight's effects brought from
another level, 10 898 of 10 898 frames over all 28 levels
(`tools/worldframe.py --only cross`); the marks after CONTINUE and LOAD
(`titlecheck.gd`). The game itself stops (`break`, `0x8005a8f4`, `0x8005afbc`)
where freeze's or thedek's ring is about a slot that has no creature on the
new level and never had one: a division by its radius, 0; the port goes on.

**Found later, and fixed: five things the menus did otherwise, run whole (2026-12-26).**
Every loop of the menus had been held to the game's by itself, with the screens
around it stood in for. `tools/worldframe.py --only menu` runs them one inside
another in the world's frame, both sides on the same words. What that found:
the pause menu opens on its first line each time (`0x8001a77c`; the port came
back to the line it was left at); OFFENSE/DEFENSE goes with `ui_sound(0xe)`;
TRIANGLE is looked at on the list's next turn, so the word moves the list first
and the description is of the row it came to, and a word that held it as well
as the confirm brings the description after a refusal, or after the map or a
paper is shut; the sage's page, shut by a button other than USE, takes USE out
of the player's buttons, as any page does; and the shops' selling list opens
where it was left even on another level (`gp+0x89`, now `KFGame.sell_cursor`).

**Found later, and fixed: the mark of a creature the level's code puts away (2026-12-26).**
A level's own code writes a creature's `+9` and no `grid_mark` goes with it: put
away awake, it leaves its cells marked until the level is read again, and woken
so it has no mark. The port worked its marks out from who is awake; what the
code leaves goes into the collision's `drift` now (`loot.gd _bytes_back`).
Level 13's creature 30, as object 20 goes: 22 945 of 22 945 frames.

**Said wrong, and taken back: what was dropped does not lie on the next level (2026-12-26).**
For one commit (`149ea78`) the port kept a thing dropped in slots 350..395 on
the way into a level not visited before, on the strength of `level_load`'s
first pass over the table, which takes the opcodes off and leaves the types.
Its stand-up pass (`0x80018664..0x800186d0`) marks all 396 types 0xff; the
check that agreed had laid the things down after the point where the game
clears them. `KFObjTable.cleared` writes both passes now.

**Found later, and fixed: the object table is the one place an object's record is kept (2026-12-26).**
The levers, the slabs, the trees, the traps, the pads and the triggers were
the last to keep copies of their own (`held_locks`, `fired`, the find rows),
laid over the table once a frame by `table_sync`; they are views of the
table's records now, `table_sync` and its bridge are gone, and `views()` reads
the table. With it a fault of drawing went: a thing without a node ended
`_draw` for the frame, and what came after it in slot order was not drawn.
Over all 28 levels, four seeds of `tools/worldframe.py` (0x92 as it comes,
0x93 `use`, 0x94 `item`, 0x95 `object`): 28 684 of 28 684 frames.

**Found later, and fixed: the frame a teleport happens in (2026-12-26).** Level 7's
teleports, woken, are in the sequences now (`tools/worldframe.py --only
object`). The game draws `screen_capture`'s 64 frames inside the teleport's
arm and then runs the rest of the frame -- the other objects, the player, the
creatures, the effects. The port played them and lost that rest; it goes on
where it stopped now, as after a scene's fades. And what is cast in that very frame looks by
the view's yaw as the arm wrote it (`0x801b260a`, the whole halfword), which
the port worked out again from the facing: the effects and the levels' own
code read the player's `seen` now. 25 teleports, 4153 of 4153 frames.

**Found later, and fixed: the doors' records, and what a shove leaves in the grid (2026-12-26).**
The doors, the lifts, the gates and the hidden walls keep their records in the
object table now (`doors.gd _of`): the counts, `+1`, `+0xe`, the scales and
the other leaf's yaw were the port's own and left out of the comparison, and
nothing of a door is left out any more. `tools/worldframe.py` compares the
**level grid** too, all 64 000 bytes, with the collision's copies of it and
each cell's count against the marks the port works out. That found one thing: a door
that shoves the player writes the place and no mark, and the player's tick
takes its mark off where it stands by then -- so a shove across the edge of a
cell leaves one mark too many behind and one too few ahead, until the level is
read again, as a warp on the level in hand does. The same goes for the
creatures `world_slide` moves (levels 25 and 27).
A door's stamp goes into the port's grid as well as into the collision's cells.
14 625 of 14 625 frames of USE over all levels, seed 0x82.

**Found later, and fixed: a key on its pedestal, byte for byte (2026-12-25).**
`tools/worldframe.py --only item` now stands before free pedestals with their
key in the pack (`PEDESTALS`), and found four things. The arm of opcode 0x18
**writes the height a key rests at**: a key of the corridor (`0x86`) on level
23 makes `0x8009c322` -0x480 in place of the -0x500 GAME.EXE's data has
(`0x8004af24`), and nothing puts it back, so every pedestal after it, on any
level, has its key 0x80 lower until GAME.EXE is loaded again; the port's key
stood 0x80 too high (`loot.gd key_end`). `pedestal_put_key` writes the type
and `+0x38` and no more, and `init_object_record` leaves `+8`, the place,
`+0x2a` and `+0x39` on alone, where the port gave a made key a whole new
record. The pedestals' rows are the object table's own records now, with
their count at `+0x40` among them. And the harness pressed USE on a thing in
flight one frame late: the flight reads the pad once before its first frame.
The yaw of a taken thing was left out of the comparison and hid it; it is
compared now. 6849 of 6849 frames over the eight levels with pedestals or
seals, seed 0x51, all four kinds of key put down, and 10 167 of 10 167 over all
levels, seed 0x61.

**Found later, and fixed: a hit's mark on a creature that sleeps (2026-12-25).**
A creature woken takes its kind's flags over again (`actor_copy_kind`, `+0x28`
from the kind's `+0x34`), as it takes its health and its bytes. The port
gave it the health and the bytes and left the flags, so the mark a hit leaves
for the flash (`0x200000`), on a creature that went to sleep before the flash
ran out, was still there when it woke, and it flashed again. Level 20's scenes
from seed 0x42 showed it: 1814 frames of 1858 before, 1858 after.

**Found later, and fixed: a warp on the level in hand (2026-12-25).** Ichrius'
key, eye, wings and crown to a place of the level one is on, and level 20's two
pads: the game does it all inside the call, fades and all, and goes on with the
frame -- the objects after the pad in the walk, the player's controller from the
new place, the creatures. The port let the frame run first and put the player
down after it. The walk stops at a pad now and goes on from the next slot
(`interpret.gd at`), and the frame waits (`crossing.gd scene_held`). With it:
the facing is the record's halfword whole (0xf800, not 0x800), the view's
turning speeds stay and its angles alone go to 0, the figures are worked out
again, and the second `object_trigger` notes the level as the first does. And
the marks: a pad's warp leaves the player's own mark in the grid behind and
`player_controller` takes one off where the player lands, so by level 20's pads
a creature can be walked through, and something unmarked is asked after
(`collision.gd drift`, FORMATS.md). 12 421 of 12 421 frames.

**Found later, and fixed: the frame a scene's movie and fades stand in (2026-12-25).**
The scenes run whole in the frames' check now (`tools/worldframe.py --only
scene`): the player set down where one of the nine begins, or an inn's night
taken, the walk there, the movie stood in for, the fades, the walk back and what
the level's entry 7 does after. Two things came of it. The movie and the fades
are frames inside the player's state 7 or 8, and the rest of the frame -- the
timers, the creatures, the effects, the level's code -- comes after them; the
port ran the player's part under the movie and left the others out of that frame
(`crossing.gd scene_held`, `player.gd _holds`). And `str_play` clears the
movement as it begins (`0x80060d40`): a walk held into a scene does not go on
out of it. A crossing notes the level it goes to in the frame that asks for it,
too (`object_trigger`), and not in the next. 20 160 of 20 160 frames, 31 movies,
three nights.

**Found later, and fixed: a thing used, inside its frame (2026-12-25).** The
pause menu and the button's thing run in the whole loop's frames now
(`tools/worldframe.py --only item`: the menu hands back a thing of the pack or a
spell, before what each level's own code wants it for), and they showed eight
things. (1) `player_turn` uses the button's thing first, so a page the truth
glass opens comes before the run, the turn and the walk of that frame, and the
button that shuts it says whether USE is held for them; the port ran them before
the page. (2) USE and the menu's button on one frame: after a sign's page the
menu comes up as well; the port forgot it. (3) The PAUSE screen comes before the
frame's own work and not after it. The frame has five places to stop at now
(`player.gd held_at`). (4) `object_give` starts from the view's pitch as the
frame before left it (`0x801b2608`), not from this frame's look: a unit off now
and then. (5) A seal's key rises with a depth bias of -0xb4 (`0x8004853c`), so
that it is drawn over the seal. (6) Level 17's thing by the portrait has one of
-0x64, and +0x40 0, both as it is used and as the level comes in with it there. (7) Level 4's charm: the darkness and the flash go on through its
sixteen frames of light (`sub_80030e14`), and (8) object 159 is gone at the end
and the charm's own +0 0 -- the port left the first standing in the table.
31 534 of 31 534 frames over all 28 levels, some 2300 menus. The six spells cast
on oneself have a velocity off the stack that nothing reads. The levels come in
with a story so far as well now -- none, a tenth, two fifths or four fifths of
the flags up -- 11 715 of 11 715 frames.

**Found later, and fixed: after a save, a shop and the rest (2026-12-25).** Three
things the menus asked for from the world left behind them. (1) A second copy of
the level's music: each of the eight screens keeps the music byte as it comes up
(`sub_80027198`, gp+0x170) and holds the byte against it as it goes
(`sub_80027310`), starting the music where it was off before; the port kept it
only for the pause menu and the title's, so a save point or a shop opened before
the pause menu had ever been -- 0 there -- started the music again over itself,
and the first copy was never closed. (2) The speeds zeroed: `clear_movement_state` is the
pause menu's answer's and a conversation's end's, not a menu's, and after the
save nothing calls it, so the walk goes on. (3) The frame's rest too early: a
menu let the world go before `loot.gd` had gone on with the walk or the talk, and
the player's node, first in the scene, ended the frame there -- the shopkeeper's
turn before the talk's last animation and not after it. Found by
`tools/worldframe.py` cancelling the menus in place of not pressing USE, and by
a check that never came back: a sequence with no data spins `snd_play` for ever,
in the game's own as here. 4432 of 4432 frames with 33 saves and 5850 of 5850
with 27 services over all 28 levels.

**Found later, and fixed: what the frame's first fire wall strikes about (2026-12-25).**
A fire wall's strike is offset by three halfwords nobody set, at
`effect_tick`'s `sp+0x170` (FORMATS.md, "Fire wall"), and the port kept the
last wall's own puff there from one frame to the next. In the game the
creatures' turn comes between: `actor_move_vertical`'s query saves two of
`actor_tick`'s registers in those very words, and they are pointers -- the low
half of the kind's record, 0x8018, the low half of the creature's -- so the
point is 32744 up and cells away, and the first segment of every frame strikes
at nobody while a creature is awake. It hurts by what it meets alone; the
segments after it in the slots strike about themselves, off by the puff
before. The port keeps the words as the last creature leaves them now
(`ai.gd left`, `effects.gd stack_left`): on the ground, falling, and a part on
its leader, whose words are its leader's matrix and its own record. Found by a
practice point the port gave and the game did not, one frame of 10 057; held
by the words themselves, 6407 of 6407 frames of casting over all 28 levels,
3462 with a creature's words read back off the game's stack
(tools/worldframe.py `--only spell`). Tornado's words, at `sp+0x50`, are
written by more than the last creature -- the tiles' locals, the arctangent's
steps, a return address -- and stay the last tornado's.

**Found later, and fixed: a thing given in a conversation, and what shut a page (2026-12-25).**
Two things the talks showed once the whole loop's frames held them. A level's
hook that gives a thing (`object_give` out of its entry 4) runs the thing's
flight inside itself, so the thing is shown and pocketed *before* the line that
follows; the port kept it for the end of the conversation (`loot.gd
_talk_next`, `talk_line`). And `load_entry` tells its caller what shut the page
in one place only, the wait between the fades (0x80044300): USE goes into the
player's buttons, or comes out of them. A press that cuts a fade short marks
nothing, and the USE that opened the page is still there -- so a line hurried
through is a line answered with USE, whichever button did it. The port took any
press, one in the fade out among them, for the answer (`document.gd`,
`loot.gd _page_shut`). The conversations run whole in the whole loop's frames now, their
hooks, pages, gifts and story flags, and the flags and the pack are compared
with everything else (tools/worldframe.py `--only talk`): 13 060 of 13 060 over
all 28 levels, 1297 pages, 53 things given or taken, 26 moves of a flag.

**Found later, and fixed: the frame a hold cuts short (2026-12-25).** A thing
taken, a page, a fountain and the menu hold the world inside the call that asks
for them, and when they are done the frame that was under way goes on: the end
of `player_controller`, the creatures, the effects, the level's code. The port
ran all that at once, before the thing was taken, and the level's code not at
all that frame. The frame now stops where it stands and ends when nothing holds
(`player.gd held_at`), and none of the next begins under a hold even when the
clock owes two. After a sign's page the walk goes on and the speeds are as they
were -- `clear_movement_state` is `use_item`'s and the conversations', not that
arm's; the port cleared them. The whole loop's frames take things, read pages
and drink now (tools/worldframe.py `--only use`): 5600 of 5600 over all 28
levels, 41 things, 3 pages, 4 lights.

**Found later, and fixed: an arrow's strong blow, and what a kill works out
(2026-12-25).** The whole loop's frames with a player that fights
(tools/worldframe.py: turned to the nearest creature that is up, walked at it,
ATTACK and ACTION tapped, spells and MP for them, a level a kill away).
`strong_blow` -- a hundred blows of strength 2500 make one more of stat 36 --
counts an arrow's hit as a weapon's: it is actor_take_hit that calls it, for any hit with a blow's flags; the port counted
only what the weapon in the hand struck, so the bows never trained it. And the
port worked the stats out anew at every kill, where `award_exp` does so only for
a level gained: a spell that halves the strength until the next working out bit
at once.

**Found later, and fixed: what stands off the map's edge, and level 21
(2026-12-25).** With USE and the bows let into the whole loop's frames
(tools/worldframe.py) a player falling past the map's edge died in the port and
not in the game: for a place off the grid `select_cell_layer` hands
`tile_collision` one cell kept in GAME.EXE (0x8008190c), shape 0x3f at height 0,
where the port answered that there was nothing. The shape is the level's own of
that number; ten levels have none, its offset 0, and there the game reads the
table of offsets itself as the shape, which tools/tiles.py does too: 2000 of
2000 cases of `tile_answer_cases`, one in ten off the map, and 3200 of 3200 on
eight of the levels without it. And level 21, which has no creature, named a
file of creatures that is not there, so its scene came up with an error, and
actors.gd stopped before it read the animations: a bow's arrow stood some
1300 units off the bow, unturned. And a thing dropped that falls by opcode
0x60 or 0x61 no longer carries the angle one of 0x62 comes to rest at (+0x2a).

**Found later, and fixed: where a creature's throw leaves from and goes, where
it wakes, and level 0's flicker (2026-12-25).** The whole loop's frames
(tools/worldframe.py) again. A volley was aimed as if the creature's pitch were
0: every flier's throw -- effect_aim turns the aim down by how far the
creature's own pitch is off it, and the port handed it `[0, yaw, 0]`. The
volley and the blow were dealt after the tick, once the creature had braked and
moved on, where the game deals them inside it. A creature whose model has no
animation (level 16's cannons, model 107, and others on 14 levels) was not
exported to the project's animations, so its volley left from its feet and not
from the vertex of its muzzle. And `actor_stand_at_home` takes the floor as it
is each time a creature wakes; the port put it back at the height the level came
in with, 2560 units too high where level 6's own code stamps a lower floor
every frame (cell 62, 54). Opcode 0x1f's turn from the
view keeps the halfword past a whole turn. Level 0's flicker (object 158) runs:
its word at 0x8009c21c is kept between frames.

**Found later, and fixed: the steep slopes across a corner, a hidden wall's
floor and what a trap's blow carries (2026-12-25).** Three things the whole
loop's frames (tools/worldframe.py) stopped at. Shape opcodes 0x32, 0x33 and
0x34 -- a slope that runs across the cell -- leave `tile_push` and its angle
like 0x30 and 0x35 when their run is under 0x40; the port's left none, so the
player stood on slopes the game slides them off. tools/gdcoll.py exported only
the shapes a level's grid uses and the lift doors' own; a hidden wall (opcode
0x54, levels 0, 12 and 15) stamps shapes of its own as it opens -- 0x4e on level
0 -- and the port had no floor there. All 256 go out now. And a trap's row
`+0x12..+0x15` is three attacks and the effect, not four attacks: the port did
too much damage, pushed weakly and never poisoned (level 18's two of 0x43).
`collision_layer_offset` is one word in the port as in the game now, whoever
asked last. tools/routines.py `tile_answer_cases` holds the whole answer of
`tile_collision`, 2000 of 2000.

**Found later, and fixed: what a level was like when it was come back to
(2026-12-25).** `tools/objectframe.py` ends each sequence by leaving the level
now: a few things taken, a few made as a creature's drop is, the game's own
`level_state_write`, the level off the disc again, `load_object_placement`,
`apply_level_state`, entry 5 and the first pass; `godot/objectcheck.gd` leaves
the port's scene and puts it up again, and holds the stream's object section
and then the whole table. The streams were the game's all along but for one
byte. What was not:

* what lies in a chest opened before came back hidden, a page of level 4's
  among them: its row had `+0` and `+0x38` as they stand after a fresh first
  frame, which hides what a closed chest holds, and an opened one gives
  nothing back. The rows take the two as the loader has just left them;
* a thing dropped and left lying came back with no scale and no lighting
  class (`init_object_record`'s `+0x2c..+0x31` and `+5` never written), and
  type `0x8d` twice its size: the doubling is `spawn_thing`'s and the reader
  does not do it;
* the yaw of a thing with no record on the disc -- gold, a drop -- was
  written over with 0 once a frame, so it lay straight and the stream kept
  0 for its angle.

The player's frames take the two bows in now (`tools/playframe.py`), the
arrow's slot and the arrows left among what is compared: nothing differed, nor
over all 48 weapons on 28 levels, 8400 of 8400 frames twice.

**Found later, and fixed: five places where the objects' frame was not the
game's (2026-12-25).** The game's own `object_interpreter` run beside the
port's level scene (`tools/objectframe.py`, `godot/objectcheck.gd`): the
player set down by things, on them and in their rectangles, USE pressed, and
after every frame the whole table of 396 records, `rand` and the player's
place compared. It runs on level 0 in the build, 1920 of 1920 frames, and ran
whole over all 28 levels as it was made, 38520 of 38520. What it found:

* what the level's entry 5 hides answered USE all the same: an inscription
  (`+0x3e` 0), a barrel or a lever (`+0x3c` 0) not yet brought. Level 0's
  slots 111, 177, 182 and 214, levels 6, 9 (249, 262), 10 (the lever 90) and
  22 (28, 95): the port kept those bytes as the disc has them;
* a chest's lid, a bobbing thing and a seal keep their own state at `+0x40`,
  and once a frame the port's last copy of the byte went over it: the lid's
  speed, the height a thing bobs about, and the frames since the key set off
  for its seal -- which so never counted to the end: the key hung at the seal;
* the seal's thing gets its depth bias back to 0 as the seal takes it and as
  it lets it go (`object_mode` 3, `0x80048774`);
* a door asks which way the player looks (`0x801aec5e`, `0x801b260a`), the
  view with the tilt a knock-back gives it; the port asked the body's facing,
  so a door opened while the player was reeling pushed them or not by the
  wrong angle. A thing handed over is laid out along the same yaw
  (`spawn_object`).

And one thing that is the game's: clearing the table between levels
(`sub_8004485c`) marks the slots free and leaves the rest of the bytes, so a
free record holds what the level before had there. The port does the same.

**Found later, and fixed: a page in a chest could not be read once the chest
was open (2026-12-25).** `object_mode` (`0x80044900`) takes a chest's thing
away and gives it back by the class of its type row: a page's (class `0x0d`)
number is its `+0x3e`, not the `+0x38` a sword has. The port's reads the row
through `KFLevelIn.rd`, and since the records went straight to the object
table (a4f2e94) that memory had the records and no rows: every class came out
0, `+0x38` was written, and the page's `+0x3e` stayed as the chest's first
frame left it. The four pages the disc puts in chests -- levels 4 (slot 191 in
chest 60), 15, 18 and 23 -- lay in the open chest and answered no USE. The
self-test's `the object table:` line runs `object_mode` 0 over all 332 types
now, each by the class of its row; the wrong arm was right for the 300 whose
byte is `+0x38`, and the check that had held every class
(`tools/against.py`) hands the rows in itself. The objects' whole frame beside
the game's own found it.

**Found later, and fixed: five kinds of creature shoved aside where the game
lets them through (2026-12-25).** The creatures' whole frame beside the game's
own `actor_tick_driver` (`tools/actorframe.py`: 1280 of 1280 frames, 32
sequences on eight levels, every field of every creature awake, the blows, the
volleys and where `rand` stands; 9720 of 9720 over all 28 levels when it was
made). One thing differed. A creature whose flags (`+0x28`) hold 4 -- the
models 66, 67, 89, 110 and 116 -- moves with `collision_layers` 3 (`actor_tick`,
`0x800500fc`): the tiles and the fence, neither the creatures nor the player.
The port asked so for its height and not for its steps, so such a creature
stopped or sidestepped at the player and at others where the game walks it
through. Put back, the check fails three sequences of the 32.

**Found later, and fixed: a spell flew where the player faced, not where the
view looked; and a cell with no floor held the player up (2026-12-25).** The
player's whole frame, dozens in a row, beside the game's own
`player_controller` (`tools/playframe.py`, 1280 of 1280 frames over eight
levels, every field after each and every effect asked for). Three things the
routine-by-routine checks could not see. A cast aims along `view_angles`
(`0x801b2608`) as the last frame's end left it -- the facing with the
knock-back's tilt, the pitch with the landing's nod, the roll -- and its effect
is handed those three halves; the port took the bare facing and a roll of 0, so
a spell cast while thrown back went straight (`seen` in player.gd now). The
shots of a volley are numbered before the shot is counted off (`player_action`
runs first, `0x8002ff88`); the port counted first, so fire storm's fires and the
flame's grew by one number too few. And over a cell with no floor the surface is
100000, a fall like any (`0x8002f1b8`); the port returned early and the player
stood on air.

**Found later, and fixed: magic and the square button missed three presses
in four (2026-12-25).** The pad is read once a rendered frame in the port, and
`player_turn`'s edges are tested once a game frame, fifteen a second. ATTACK,
the combination and USE had a kept press each; ACTION (magic A) and SQUARE
(the button's spell or thing) were tested against the *rendered* frame's last
word, so at 60 frames a second only a press that fell on the frame a tick
runs was heard. The controller has its two words now as the game has them,
`buttons` (`0x801b265c`) and `buttons_prev` (`0x801b265e`), read once a game
frame (player.gd `_pad_frame`), and everything inside the frame asks those.
Three things came right with it: what `clear_movement_state` masks and what
level 3's smith stores is the next frame's *last* word, as in the game; a
press during a scene or while dying is used up by its own frame rather than
kept for the first frame after; and `player_look`'s pitch runs inside the
arms that call it, after the turn and before the walk -- it ran on a clock of
its own, in the scenes and through death too.

**Found later, and fixed: a gift handed over was laid on the floor
(2026-12-25).** `object_give` run whole beside the port's (`tools/against.py`,
600 of 600 runs over four levels, frame by frame). A thing it makes itself --
what a talker or a level's own code gives, by its type alone -- is taken by
**any** button, not USE alone (`0x8005dff0`: the saved type is not -1), and
with both counts at 99 it is **gone** after the banner (`.L23` to `.L29`); the
port sent it back to lie before the player both ways. Besides, the record's
`+0xe` goes back with the flight out as it came, where the port left it at
the type row's `+0x10`, and the pitch and the yaw it flies by are the view's.

**Found later, and fixed: collide_query's 0x40 does not keep whom it met
(2026-12-25).** Run whole as the effects, the traps and the doors ask it --
nine flag words over eight levels, their objects, strewn creatures and the
player (`world_query_cases`, 1200 of 1200) -- the port's answered every mask
alike, and one thing besides differed: with the flag `0x40`, `actor_in_range`,
the game writes `collide_actor` over with -1 whoever it found (`0x800340b0`),
where the port kept the slot for what reads it next.

**Found later, and fixed: a door swung shut through a creature
(2026-12-25).** Opcode 1's arm, the door of one leaf, asks `collide_query`
about its doorway before it shuts (`0x800483e8`: the point `0x400` along its
yaw, the radius `0x5dc`, the creatures and the player), as every other door
does; the port asked for the player alone. Held whole to the game's own over
the doors of levels 0, 1, 4, 5 and 6 (`doors.gd swing_step`,
`tools/against.py`, 1000 of 1000), the shove, the saved facing -- one word for
all the doors of the opcode, where the port kept one each -- and the depth
bias by the player's side among them.

**Found later, and fixed: a blow flashed the player in states 7, 8 and 9,
and a throw stilled the yaw.** `player_knock` and `player_knock_hard` set
the flash themselves and do nothing at all in those states (the scene's
walk and its kin); `player.gd _apply_damage` set it before their test.
`player_throw` zeroes only the pitch's tilt velocity (a halfword at
`0x801b2674`) and plays sound 6; `_throw` zeroed the yaw's too and was
silent. Found by `tools/knock.py --game`, `apply_damage` and the three it
calls against the game's own (FORMATS.md, "A blow knocks the player back").

**Found later, and fixed: a creature could choose a behaviour the game
never reaches.** `actor_pick` and `kind_behaviour_with_op` walk a kind's
sixteen slots to the first empty one; `tools/ai.py kinds` (and so
`aiNN.json`) took every slot that held a record. Level 22's kind 4 and
level 24's kind 2 (model 95) hold a second idle (opcode 0) in the sixteenth
slot after ten empty ones, which the port could choose and the game never
does. Found by `tools/ai.py --score`, `actor_behaviour` whole against the
game's own; the port's `score` had only the arms level 0 uses, and scored
everything else -- 0x13's swing test, 0x1f's range, 0x85's entry 16 among
them -- as a plain roll.

**Found later, and fixed: a creature chose at the wrong distance.**
`actor_choose` measures `vec_length_2d` of the creature less the player,
the arms the player less the creature; each axis shifted down by 3 first,
a negative one floors, and the two differ by up to 8. `tools/ai.py` and
`ai.gd` measured the arms' way for both, so near a threshold -- opcode 5's
15000, opcode 0's 10240 -- the port could choose otherwise than the game.
Found by `tools/ai.py --arms` (FORMATS.md, "The rest of the arms").

**Found later, and fixed: shape 255 is the void, not nothing.** Every
empty cell carries it, and the tools and the port answered nothing there;
`tile_collision` reads the level's last shape for it, a floor 32000 above the
cell -- everything in an empty cell is under the floor. A bolt flying into
one showed it (FORMATS.md, "Shape 255 is the void"); nothing the player does
reaches one, so no number changed.

**Found later, and fixed: a chest opened and left full hid its thing on
the next visit.** The rows `tools/level3d.py` wrote for what a chest holds
were the first frame's -- hidden -- and the port ran that frame again; a
chest the level's record says was opened hides nothing in the game, so its
thing lay there to take, and the port kept it hidden. The rows carry the
loader's `+0` and `+0x38` now, and `loot.gd` runs the first frame after the
record (FORMATS.md, "What Orladin's key opens"). Orladin's seals take the
same path.

**Found later, and fixed: a death reloaded the level in hand.** The game
loads level 0 after a death either way -- `level_enter_anew(0, ...)` at
`0x80031e70`, after the crystal's `level_state_write` for the level left or a
new character's `reset_story_flags` -- and the port reloaded whatever level
the player died on, so a revive on level 4 stood the player at level 0's
crystal spot in level 4. It loads level 0 now, and the new character's path
clears the levels' records and the flags, and sets flag 9, as the game does.

**Found later, and fixed: every level but 0 ran level 0's creatures.**
`actors.gd` reads `actorsNN.json` and `aiNN.json` by its own `level`, which
nothing ever set -- the scene does not -- so on level 4 the port took level
0's 58 creatures, kinds and homes, and laid them over level 4's 41 nodes by
slot. It reads the level in hand off `KFGame` now: a headless run of
`world04.tscn` has 41 actors, every one with its node (before: 58, level 0's).
Nothing compared the port's level-4 creatures with anything, which is how it
lasted; `tools/ai.py`'s level-4 numbers are the Python model's.

**Found later, and fixed: a creature's collide_query asks the others only in
a marked cell (2026-12-25).** `collide_query` (`0x80034018`) asks the
creatures (0x10), the objects (0x20) and the player (0x80) only when the byte
+2 of the cell it is asked in has a mark (`& 0xfc`), which `grid_mark` lays
within a thing's radius + 0x800. `ai.gd _query` asked them wherever, asked
the dying too and the asker's own parts, and left out a part's lift. It asks
the marks and `actor_spot_taken` now (`creature_others_cases`, 600 of 600
over up to six creatures and the player strewn; the old way fails 88 of
them, 4 by the marks alone and 81 by the dying, the parts and the lift
alone): a creature of a radius past 0x800 -- the kinds of levels 5 and 11 of
2400 and level 17's of 4096 -- is let nearer than it was. And the player's
own marks, which `effects.gd collide_query` took without the 0x800, so that
an effect a step from the player across a cell's edge passed them by.

**Found later, and fixed: the niches in the walls opened with nothing to see,
and a door shut in silence (2026-12-25).** The arms of `object_interpreter`
that had only been read -- opcodes 2 to 5 and 7 -- run beside the port's
(`tools/against.py`, 2300 of 2300). Eighteen of the 37 big chests, types 172
and 173, are niches behind a panel of a wall: their type row's `+0xc` is the
wall's tile, which the grid draws while the niche is shut with the record's
scale 0, and opening one calls `object_set_present` (`0x80048a40`), the tile
to `0xfc` and the model drawn. The port made neither call -- and its export
baked the model at that scale of 0, a point -- so the wall stayed whole over
what USE handed out. And `object_sound` was missing where a big chest opens
(`0x80048a28`) and where a lift door and a gate start to shut (`0x80047234`,
`0x800473e8`, `0x8004759c`, `0x800477f8`). A gate at rest now has bit 2 of
its `+3` as the game's, off while it moves.

**Found later, and fixed: a volley left a tilted creature from its level
place (2026-12-25).** A volley's 0x8002 entry, an offset of its own -- most
kinds that throw have one -- is turned by all three of the creature's angles
(`vec_rotate` over +0x40, `0x8004f48c`); the port turned it by the yaw
alone, so a flier diving or tumbling threw from where it would have held
level. Held with it (`creature_point_cases`, 400 of 400): `actor_vertex_point`
and `sub_8004eee0`, the point spells take hold of a creature by, with its
kind's mark turned; `actor_blow` whole with what it hands `player_take_hit`
(`actor_blow_cases`, 400 of 400); and the player's own `player_move` and
`place_player_on_terrain` (`player_move_cases`, 480 of 480 and 240 of 240),
which agreed.

**Found later, and fixed: a landing's crouch outlived the ground
(2026-12-25).** `player_vertical` and `player_horizontal` whole, with their
own queries, on eight levels (`player_move_cases`, 480 of 480 each): the
steps agreed from the first; of the heights 91 of 960 did not. A rise or a
fall begun while the last landing still bends the knees clears the crouch
and the nod (`0x8002f264`); the port kept both, so off a ledge just after a
landing the eye hung low until the next one. And the landing's own frame
eases towards the floor the fall's query found (`collision_surface` as it
stands), where the port asked for the one under the player's new height: 30
of the 960, the player's height up to 0x200 off for that frame.

**Found later, and fixed: a creature slid along the lower layer's fence
(2026-12-25).** `actor_move_horizontal`, held to the game's own whole with
its own queries (`creature_step_cases`, 900 of 900), turns a step stopped by
a fence along the cell's diagonal by the turn of the layer the query stopped
on (`collision_cell_layer`'s +2, `0x8004dff4`); the port and `tools/ai.py`
read the lower layer's wherever the creature stood, so on an upper floor it
could slide across the fence's way (12 of 7806 strewn steps). And a hang of
the game's own: a creature that stands inside a fence with a speed along x
alone goes round in the routine for ever -- both slides used, nothing left
to drop (`.L21` to `.L15` and back); the port stops there.

**Found later, and fixed: a drop ring's count is a halfword
(2026-12-25).** spawn_thing and spawn_gold write the ring's count at
+0x3c with `sh`, and find_free_slot reads it with `lhu`; the port's row
field `count` (`objrec.gd`) is one byte, so past 256 drops in a ring the
oldest slot could be taken for a newer one. `loot.gd` writes and reads the
halfword in the table (its free_slot held to the game's own, 223 of
223 ten-slot calls in `free_slot_cases`; the one-byte reading fails 79) --
and the first fix of it did not last a frame: `table_sync` lays every view
back over the table, and a dropped thing's view had 0xff for +0x3d, the
count's top. A view reads and holds the halfword now (`objtable.gd
VIEW_FIELDS`), `useitem.gd`'s things made with it, and `worldcheck.gd`
drops one at a count of 0x1234 and finds it there after two syncs. That
check found the count itself one too high -- the game writes the one before
it goes up -- and beside it a thing a conversation gives counted in the gold
ring, which object_give does not do. Then the whole record a drop leaves is
held to the game's own (`loot.gd drop_record`, `drop_cases`, 600 of 600 over
all 0x44 bytes): its +0 is 0, and nothing is drawn, until the fall's arm lays
the floor it is over there on the next frame, where the port had 2, the upper
floor, from the first; and the doubled scale of a type with 0x10 at +3 is in
the record, not the model alone.

Settled in the same pass rather than listed: a copy of `in_oriented_rect` in
`objcoll.gd` that nothing called, with arithmetic that was not the game's
(removed -- `collision.gd` has the faithful one); `_tick` and `_spring` in
`player.gd` carrying the markers of routines they only call; the names
`ai_driver` and `flag_gate` in `game.gd` and FORMATS.md, both withdrawn from
the symbol table long ago; a pointer misread as `0x801f825c` in
`cutscene.gd` (it is `0x801e825c`); and two steps of `game.gd`'s frame map
marked as not ported that are.

## Last: putting a translation back on the disc

**Lowest priority.** Nothing else depends on it, and reading the game is worth
more right now than rewriting it. Recorded here so the groundwork is not lost.

What it takes, and what we already have:

**The text is images, not strings.** Dialogue lives in `TALK.T` and `STALK.T`
as pre-rendered 4bpp TIMs, item and sign text in `ITEM.T`. Inserting a
translation means rendering new TIMs, not patching bytes. We can already read
all of it (`tools/ocr.py`, `tools/propocr.py`) and we have the three fonts
recovered as glyph templates, so the reverse direction is a matter of drawing
with them rather than of discovering anything.

**Every entry is checksummed, and a wrong checksum freezes the game.** This is
the trap that stopped earlier attempts at the King's Field games generally. The
algorithm, verified against our own disc by `tools/tsum.py`:

```
sum = 0x12345678
for each little-endian u32 of the entry, excluding the trailing checksum word:
    sum += word            (mod 2**32)
store sum in the last 4 bytes of the entry
```

The game's own copy of this routine is `0x80019b1c`, caught running over a
level as it loaded. `tools/tsum.py` verifies an entry and `stamp()` rewrites
the word after an edit. It matches every entry of `FDAT`, `ITEM`, `MO`, `MOF`, `RTMD`, `STALK`
and `TALK` — which is all the archives a translation touches. `RTIM` and `VAB`
are not checksummed.

**Entries are sector-aligned, so size is constrained.** An entry occupies whole
2048-byte sectors and the header is a table of sector offsets. A replacement
that fits in the same number of sectors can be dropped in place; a larger one
needs the offset table rebuilt and everything after it moved, which also means
rebuilding the ISO. `tools/tarc.py` reads the container; there is no writer yet.

**Prior art worth reading first:** the King's Field Texture Tool on
romhacking.net (utility 1063) does exactly this job for the other games in the
series, source included. See EXTERNAL.md.

## Where `object_type_table` is built — found

`FDAT.T` entry 97 at offset 4, behind a length word of 7200 = 300 × 24. All 300
rows match a level-0 snapshot byte for byte, and the table is the same on every
level. `tools/objops.py type_rows()` reads it and the port takes its class
bytes from there instead of from a snapshot.

The earlier note here said it was built at load time out of at least two
sources. That was wrong, and the way it was wrong is worth keeping: a 48-byte
search for one row hit a coincidental match in `FDAT.T` entry 1 first, and a
base derived from that one hit then agreed with 32 rows out of 819 — which
looked like partial evidence for a partial copy and was noise. The 819 was
wrong as well: the table is 300 rows, and the other 519 were whatever follows
it in RAM, read as type rows because the reader took `range(0x400)` on trust.
