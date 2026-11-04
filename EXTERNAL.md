# Outside sources

Findings taken from other people's work. Anything that has since been checked
against our own disc or RAM has moved into [FORMATS.md](FORMATS.md) with the
evidence attached. The 2026 section below keeps a verdict beside each claim —
held, wrong, or not on our disc to check; anything here without one is
**unverified for SLUS-00255** and should be treated as a hypothesis, not a fact.

A note on numbering, because it is the easiest way to read one of these sources
wrong. The series is numbered differently in Japan and the West:

| Japan | West | Disc | Ours? |
| --- | --- | --- | --- |
| King's Field | never released | SLPS-00017 | no |
| King's Field II | *King's Field* (US) | SLUS-00158 | no |
| King's Field III | ***King's Field II*** (US) | **SLUS-00255** | **yes** |
| King's Field III: Pilot Style | never released | SLPM-80029 | no |
| King's Field IV | King's Field: The Ancient City | SLUS-01324 | no |

Projects use the Japanese numbering. When KingsFieldRE says "KF2" it means the
first US game, not ours; ours is its `KF3U`. The two 2026 ports below do the
same — their "King's Field III" is our disc, and verdite3's sibling Verdite2 is
SLUS-00158 — while kf2-60fps goes by the box, so its "King's Field II" is ours
too. Not ours, whatever their names say: MoonlightRuin's Spanish "King's Field
2" patch (the game of SLUS-00158), alexbeavs' kings-field-recomp and Acranon's
kf1-enhanced (both SLPS-00017).

## Sources

| What | Where | Covers our disc? |
| --- | --- | --- |
| KingsFieldRE — tools, notes | [github.com/IvanDSM/KingsFieldRE](https://github.com/IvanDSM/KingsFieldRE) | partly, as `KF3U` |
| KingsFieldRE wiki — formats and structures | [the wiki](https://github.com/IvanDSM/KingsFieldRE/wiki) | no, SLUS-00158 |
| GameShark codes for SLUS-00255 | [gamehacking.org/game/89071](https://gamehacking.org/game/89071) | **yes** |
| King's Field Texture Tool | [romhacking.net utility 1063](https://www.romhacking.net/utilities/1063/) | series-wide |
| Ghidra PSX loader | [lab313ru/ghidra_psx_ldr](https://github.com/lab313ru/ghidra_psx_ldr) | generic PS1 |
| FromSoft Modding Committee | [Discord](https://discord.gg/XgDtp8A9) | where the KF3 knowledge is |
| kf3-enhanced — a PC port by static recompilation (MIPS to C#, on RecompOne), with research notes and function maps | [github.com/Acranon/kf3-enhanced](https://github.com/Acranon/kf3-enhanced): `docs/research/`, `config/funcmaps/` | **yes** |
| verdite3 — another RecompOne port | [github.com/Voicedrew11/verdite3](https://github.com/Voicedrew11/verdite3): `docs/GAME_INTERNALS.md` | **yes** |
| kf2-60fps — a 60 fps patch, and the research behind it | [github.com/JonathanDC64/kf2-60fps](https://github.com/JonathanDC64/kf2-60fps): `docs/RESEARCH.md` | **yes** |
| kings-field-2-decomp — a binary-matching decompilation, 564 of 564 functions | [github.com/Voicedrew11/kings-field-2-decomp](https://github.com/Voicedrew11/kings-field-2-decomp) | no, SLPS-00069, the game before ours |
| KINGSFIELDIII-KR — a Korean patch, v0.9-RC1 | [github.com/ps1-kor-patches/KINGSFIELDIII-KR](https://github.com/ps1-kor-patches/KINGSFIELDIII-KR) | no, SLPS-00377 v1.4; a README alone |
| Community maps, for names and places (kf3-enhanced's pointer; not read here) | [kingsfield.fandom.com](https://kingsfield.fandom.com), [kings-field.neocities.org](https://kings-field.neocities.org) | series-wide |
| CodeBreaker and Action Replay lists | [almarsguides.com, King's Field 3](https://almarsguides.com/retro/walkthroughs/PS1/Games/KingsField3/ActionReplay) | no, the Japanese release; not read, below |

KFModTool identifies SLUS-00255 explicitly and loads its maps and models, but
prints "support for the game you loaded is INCOMPLETE" for it: the name and id
databases in its `kf2/` directory are for SLUS-00158 only, and grepping the
source shows KF3 handling confined to the map and model viewers.

What its source says of our disc and its Japanese siblings
(`Tools/KFModTool/core/kfmtcore.cpp`, `kfmtcore.h`): the Japanese King's
Field III comes as v1.3 (SLPS-00377) and v1.4 (SLPS-03580, SLPS-91089), told
apart by the string in `COPY.TXT`; ours is known by `SLUS_002.55` alone; and
all three, with Pilot Style, go through one loader — the nine archives in
`CD/COM`, `OP/OP.D` as a "MIX", and `LOAD.MSG` — with the texture database in
`FDAT.T` entry 84 (81 for Pilot Style), which on our disc is entry 96: its
reader folds an empty entry into the next, and our 84..95 are empty (below).
Its sound-bank reader is commented out: a generic VAB header, nothing of the
game's own. The file list held on our disc, `OP/OP.D` five TIMs and a VAB.

## Already checked, and it held

Listed so nobody re-derives them; the detail is in FORMATS.md.

* the `.T` container layout — matched what we had worked out independently
* the entry checksum, `0x12345678` plus the u32s — verified on every entry of
  seven of our nine archives by `tools/tsum.py`
* the object structure offsets: `Visible` at `+0x00`, `ObjectID` at `+0x06`,
  position at `+0x14`, rotation at `+0x24`, scale at `+0x2c`, gold at `+0x3a`,
  and `0x44` bytes overall. Three of those matching at once is what exposed our
  four-byte record misalignment
* the inventory base `0x800c85e8` — the same address we had found by diffing
* `FDAT.T` as a (map, placement, code) triple per area followed by shared
  entries from 84 on, and every area module linked at `0x801e8308` — FDAT.md
  and `tools/overlay.py`; kf3-enhanced (`docs/research/boot-and-cd.md`,
  "FDAT.T") and KFModTool read the same
* the frame gate: `frame_limit` waits for the fourth vertical blank, 15 frames
  a second (FORMATS.md, "How long a frame lasts"); kf3-enhanced and kf2-60fps
  measured the same
* the gamehacking list's **eight** offensive and **nine** defensive figures,
  the ninth defence half (`0x801b255a`) the poison resistance — settled by the
  game's own ratings page (FORMATS.md, 5.1), and kf3-enhanced's table has the
  same eight. Moved here from below, where this file had read them wrongly
* what armour turns away and what it changes — the fire mail against fire
  always; the dragon head, the groundal mail and ichrius' armor against slash,
  blow and stab one time in four; the promeus five always; the two shields
  against magic one time in four and the ebony bracelet one in two; the
  groundal crown doubling a spell's cost and orladin's mail halving it, and
  weapon `0x1f` casting nothing; the bow `0x1c` costing 3..7 HP a draw; the
  magic gauge's rate a quarter less with helm `0x25` and twice with armour
  `0x30`: kf3-enhanced's "Hidden gear effects" (`game-systems.md`) gives what
  FORMATS.md read off `player_take_hit`, `cast_spell`, `held_item_tick` and
  the controller's USE stretch
* level 0's slots 70, 33 and 116, unlocked by story flag `0x16` (FORMATS.md,
  "What a level does as it comes in: entry 5") — kf3-enhanced's "Marilyn's
  quest and Quist's mystery door" names the same three, a door and two chests
* the save file: verdite3's `BASLUS-002551` is BOOT.md's `BASLUS-00255` and the
  slot's digit
* most of what the 2026 ports say of our disc — laid over it item by item on
  2026-11-04, below, with a verdict on each and our own evidence where it
  held

## Taken but not verified

**Entity structure**, from the KingsFieldRE wiki, for SLUS-00158. 124 bytes.
Offered as a starting hypothesis for the 120-byte records in `FDAT.T` entry
`3n + 1` and for the live monster records, both of which are undecoded here.
The object structure needed a four-byte shift between the two games, so expect
this one to need adjusting too.

| Offset | Field |
| --- | --- |
| +0x00 | disabled, false only when `0xff` |
| +0x01 | mesh id |
| +0x02 | entity class |
| +0x06 | layer |
| +0x07, +0x08 | tile position |
| +0x09 | alive |
| +0x0a | respawn chance |
| +0x0b | dropped item |
| +0x0c | current animation |
| +0x0e | current state |
| +0x10 | previous state |
| +0x1a | HP |
| +0x22 | parent index — the kraken's head points at its body |
| +0x2c | position |
| +0x40 | rotation, wraps at 4096 |
| +0x48 | scale |
| +0x60 | state pointer |

**Entity states**, from the same project's notes, observed in SLUS-00158:

| Value | State |
| --- | --- |
| `0x01` | wandering |
| `0x02` | taking damage |
| `0x03` | dying |
| `0x04` | melee attack |
| `0x05` | approaching the player |
| `0x0f` | dash |
| `0x17`, `0x18` | secondary attacks |
| `0x19` | casting — archers' arrows are a spell internally |

**Object fields whose names did not survive contact with our game.** The wiki
calls `+0x38` `KeyID` and `+0x3e` `MessageID`. On SLUS-00255 the code says
otherwise: `+0x38` is a gate the pickup handler tests against `0xff`, with
`0xf0`, `0xf1` and `0xfe` selecting different refusals, and `+0x3e` is a flag
whose only test is against zero. Both may still be key and message related, but
neither is a plain id here, so we do not carry the names over. The wiki's
pointer at `+0x40` is an object *index* in our build, not an address.

**Withdrawn: the offensive rating layout.** This file read the gamehacking
list's eight offensive and nine defensive figures as two 9-wide arrays, with a
dark entry on the offensive side as well, which put the list's offensive magic
labels one slot low. The game's own ratings page says otherwise: eight offence
halves — slash, blow, stab, holy, fire, earth, wind, water — and nine defence
halves, the ninth (`0x801b255a`) the poison resistance (FORMATS.md, 5.1). The
list's eight and nine were right and the 9-wide reading was wrong; it is under
"Already checked" now.

## Found in 2026, for our disc — checked against it on 2026-11-04

Read on 2026-11-04 from the three projects in the table that target
SLUS-00255 — kf3-enhanced at its commit of 2026-10-10 (0.1.0), verdite3 at
2026-10-18, kf2-60fps at 2026-06-17 (v1.6.0) — and from KFModTool's source,
whose last commit is 2022-09-28. kf3-enhanced says each fact in its notes "has
been shown by a watchpoint, a RAM diff, the disassembly or a test in the game";
verdite3 dates what it read and what it measured; kf2-60fps probed the game
live in PCSX-Redux and read Ghidra's and psxrecomp's output. Addresses are
GAME.EXE's, under `data/symbols.json`'s name where it has one; a `kf_*` or
`func_*` name is the outside project's.

**The same day every claim was laid over our own disc** — GAME.EXE through
`tools/rdis.py`, `tools/fdis.py` and `tools/mipsrun.py`, the archives through
the tools named — and each below carries its verdict: **held**, with where
our evidence now is; **wrong**, with what the disc has instead; or **not on
our disc** to check. Most of it held, often to the constant. Where it did
not, the mistake was as often ours as theirs: two of our names were wrong and
the outside ones right.

### Is ours a copy of the Japanese release? — not on our disc

Everything here is about the Japanese discs, and there is none in this
project: that KFModTool loads the Japanese v1.3 and v1.4 and ours by one path,
the same nine archives; that kf3-enhanced accepts our disc alone ("Other
regions are different programs and will not work", its README); that there
are two Japanese revisions told apart by `COPY.TXT`, the Korean patch's
"SLPS-00377, Version 1.4 / Rev 1", and PSX Data Center's reprints
[SLPS-91089](https://psxdatacenter.com/games/J/K/SLPS-91089.html) and
[SLPS-91426](https://psxdatacenter.com/games/J/K/SLPS-91426.html); and
KingsFieldRE's "add F44 to get US KF mem positions", which is for the game
before ours. Nothing the port does depends on any of it.

One thing in it is about ours. A post on the
[Agetec forum](https://www.tapatalk.com/groups/agetec/need-help-king-s-field-releases-t2684.html),
read only through a search engine's summary, says the US release has "the 2D
guy swinging the sword in the loading screens". **Not found on our disc**:
`LOAD.MSG` is one picture, 128×160 at four bits with three CLUTs — a panel
with a blade on it, "Data Loading" and a ramp of the palette — and `OP.D`'s
"Program Loading" card is a head. Whether the three CLUTs move the blade was
not looked at.

### Walking through walls — held

`0x8002e4cc` holds `0x16a00033`, `bne $s5, $zero` on `collide_query`'s mask —
the one branch in `player_horizontal` that keeps the player where they were —
and `8002E4CE 1400` makes it `bne $zero, $zero`, never taken.
`tools/noclip.py` runs the game's own `player_horizontal` over `a1`: of the
four headings that meet a wall, **4 of 4** stay put as the code is and go on
through with the patch, 605 to 1005 units in five steps. It is a cheat, not
something the game lets a player do. The Japanese half — the list's
`800297A6 1400`, `0x4d28` lower — is not on our disc to check. PLAYTEST.md B7
offers the code to the session that wants cells with collision opcodes `0x31`
and `0x35` (AGENT.md, the queue, item 2).

### Names, from kf3-enhanced's function map — 20 of 21 held

`config/funcmaps/game.json` lists 1203 routines of GAME.EXE and names 108 of
them `kf_*`; the rest carry PSY-Q's names or their address. 87 of the 108
sit at addresses `data/symbols.json` names, and nearly all mean the same
(`kf_FrameGate` is `frame_limit`, `kf_PlayerHurt` `player_take_hit`,
`kf_WarpTable` `warp_to`, `kf_UseItem` `use_item`): two readings agreeing,
not the game's answer, and not re-read here. The 21 it names and we did not,
each laid over the code at its address:

| Address | Theirs | Verdict |
| --- | --- | --- |
| `0x8001576c` | `kf_PlaySound2D` | held: `sound_play(sound, v, v, 0)`; ours is `sound_play_2d` now |
| `0x80019b68` | `kf_ArchiveChecksum` | held: the `.T` entry's checksum, seeded `0x12345678` |
| `0x8001a634` | `kf_Pause` | held: the pause screen, a loop of its own between `sub_80027198` and `sub_80027310`, called by `player_controller` |
| `0x800221e8` | `kf_MenuButtonInput` | held: the menu's input step, the port's `menu.gd _step` |
| `0x800252f4` | `kf_MenuButtons` | held: the menu's buttons, the port's `menu_page` |
| `0x80025be8` | `kf_ItemPreview` | held: the turning item, `RotMatrix` and the model draw `sub_8004290c` |
| `0x80027198` | `kf_MenuEnter` | held: `StoreImage` of the screen on the way in |
| `0x80027310` | `kf_MenuLeave` | held: the buffers and the music back on the way out |
| `0x80027a9c` | `kf_MenuShowItem` | held: asks for an item to be shown, the id into `gp+0x28` while `0x801b25df` is set |
| `0x80027ac0` | `kf_ItemModelLoad` | held: reads that item's entries of `ITEM.T` (archive 6) and sets the preview going |
| `0x80027ea8` | `kf_ItemSectorReady` | held: a routine, an event handler `sub_80027bb4` builds at `0x80027c1c` for `sub_80079580` (OpenEvent) — which our walk does not reach (TOOLS.md, "Disassembly") |
| `0x800305d8` | `kf_Interact` | held: the action `player_controller` hands on -- `object_interact`, `use_item`, `pause_menu` |
| `0x80030be0` | `kf_AddHp` | held: +HP held to the most, `player_throw(0)` at none; ours is `hp_add_capped`. The commit's "among FORMATS.md's HP writers" put `0x80030c6c` beside it: that one is the **MP**'s, `mp_add_capped` |
| `0x8003456c` | `kf_SetFog` | held: the lighting blend, `(r, g, b, near, far, k)`, the port's `scroll.gd set_lights` |
| `0x80035394` | `kf_LayoutPrimPools` | held: the graphics set-up, the projection `ctc2 H` 200 among it |
| `0x80039428` | `kf_DrawModelPolys2` | held: a TMD object's primitive walker |
| `0x8003d64c` | `kf_DrawScreenTint` | held: the full-screen tint, the port's `player.gd _tints` |
| `0x80041514` | `kf_StepModelAnims` | **wrong**: not a routine but a label inside `render_walk`, a `j .L39` target; the props' frames are stepped at `0x80041a04..0x80041a9c`, the same routine's last loop |
| `0x80043b38` | `kf_LoadTims` | held: `LoadImage` of a TIM list |
| `0x800616dc` | `kf_MovieFetchFrame` | held: writes `0x63` to `0x801e824e` past the stream's last frame |
| `0x80061878` | `kf_MovieFlip` | held: flips `draw_buffer_index`; `str_play` alone calls it, at the top of its loop |

### Where a reading differs from ours — two of ours were wrong

| Address | Ours, then | Theirs | Verdict |
| --- | --- | --- | --- |
| `0x80028d54` | `sync_player_pos` | `kf_DeathPlaneCheck` (kf3-enhanced) | **theirs**: it reads the eye and the three surface planes, writes the three depths and calls `player_throw` when the eye is under one, and moves nothing. Renamed `plane_depth_check` (FORMATS.md, "Three planes that are not walls at all") |
| `0x80034bf4` | `view_matrix_build`, the camera's rotation | `kf_BuildTileGrid` (kf3-enhanced); kf2-60fps's visible-cell builder | **theirs**: no GTE instruction among its 307; it fills `view_table` from the view cone. Renamed `view_table_build`. kf2-60fps's constants are where it says — `0x1b8` at `+0x8c`, 5 at `+0x2b0`, `0x100` at `+0x2f8` — but its "near band of five cells" is d² < 5, a radius of about 2.2 cells, and its "far ring of `0x100`" d² < 256, 16 cells. The commit's "both may hold" did not (FORMATS.md, "How far the game draws") |
| `0x8003ab04` | `draw_tmd_object` | `kf_DrawGroundNear` (kf3-enhanced) | **theirs is the more exact**: `draw_tile` takes it for a cell whose view byte has 4, which only the near cells have; `tile_prims` for the rest. The name kept, the evidence changed |
| `0x801e824e` | `cutscene_pending` | the STR player's status (kf3-enhanced) | **both**: one byte. `sub_800616dc` writes `0x63` there when the frame number passes the record's, and `str_play`'s loop ends on it |
| `0x801aeaea` | `sky_on`, from a zone's `+0x3b` | the byte a zone's `+0x33` sets and the earth shield reads (kf3-enhanced) | **both**: their `+0x33` is from a register holding the object + 8, our `+0x3b`; the one byte gates the sky and the earth shield's MP |
| `0x80053c84` | `effect_spawn` | "monster AI", in passing (kf3-enhanced, `audio.md`) | **ours** |

### The level block — bytes 3 and 4 held, 0..2 wrong on both sides

kf3-enhanced (`world.md`, "Changing area") reads the five block bytes as the
area's map, placement and code and two banks, and verdite3 says
`level_load+0x228` (`0x80018580`) reads entry `3n + 1` by the area byte at
`0x8018fae4`. This file gave ours as "byte 1 is the level, byte 0 the bank
`model_of_type` adds, and `level_load` reads entries `3n + 0` and `3n + 2`".
Laid over `level_load`:

* **held**: bytes 3 and 4 are the sound bank, `VAB.T` n + 1 (`0x80018b78`),
  and the music, `VAB.T` `0x222` + n % 100 (`0x80018be0`), started when n is
  under 100; `0xff` keeps either, `0x7f` in the shift keeps the place; and
  verdite3's `3n + 1` read.
* **wrong, ours**: `level_load` reads all three of `3n`, `3n + 1` and
  `3n + 2`, and all by byte 0. Byte 1 is `RTMD.T`, the cells' models — kept as
  `current_level`, which is why it read as "the level".
* **wrong, kf3-enhanced's**: bytes 1 and 2 are not placement and code: 1 is
  `RTMD.T` and 2 `RTIM.T`, the textures. The commit carried its reading
  faithfully.

On every crossing of the game but two the first three bytes agree; level
12's slots 143 and 144 change byte 2 alone, the textures, and the port
reloads the level there (FORMATS.md, "What the level block's five bytes
load"; BACKLOG.md §1).

### Sound — held, but for two details

kf3-enhanced, `docs/research/audio.md`:

* **held**: `sound_play_3d`'s law as it gives it — the listener at
  `0x801b0a10`/`14`/`18` and its yaw at `0x801b0a24`; the offsets `>> 3`,
  the square root, `<< 3`; nothing past the far distance; g = 128·(fade −
  d)/fade, at most 127; the base g + (127 − g)/4, or with `0x8000` g + 32 +
  (127 − g)/2; one ear lowered by base·sin·(127 − g)/128. **Wrong**: the third
  argument, "the volume", is never read; `sound_cue_at` passes the far
  distance `0x5000` and the fade `0x4800`. And **ours was wrong** beside it:
  `data/symbols.json` called the low twelve bits of the first argument "a
  bearing" — they are the sound — and `0x801b25db` "the equipment byte" — it
  is the sound effects' volume, the menu's slider.
* **held**: `0x8001576c` plays a sound with no place, and `sound_play` keys
  on through `0x8006dce8`, libsnd's voice allocation, whose callees write the
  key-on masks at `0x8009f0f0`/`f8`.
* **half**: of the two "ambient zones `render_walk` meets", `0x800410a8` is
  one — opcode `0x1f`'s, `player_in_rect` on the object's cell and its
  `+0x38` × `+0x39`, the offsets from the object + 3, played through
  `0x8001576c` — and `0x8004104c` is not: it copies a `0x44`-byte record to
  `0x8018faf8` after the sky is drawn.
* **held**: libsnd's 24 voices, records of `0x34` at `0x8009e9c4`, the
  envelope copied to `+0x1e`, freed after 15 ticks of reading 0; and the
  key-ons flushed from the vertical blank — the tick (`0x80071ff0`) is
  `VSyncCallback`'s on our disc, the video mode word `0x8009af94` being 0 and
  never written (BACKLOG.md §0).

### The picture — held, one guess of ours wrong

* the cone: above.
* fog: **held** — `fog_range_set` (`0x80035358`) calls `SetFogFar(near, 200)`
  (`0x80035380` is its delay slot), and the projection is 200. **Wrong, this
  file's guess**: 20000 and 24000 are not one level's pair; they are
  constants, passed by the graphics set-up (`sub_80035394`) and by the item
  preview's model draw (`sub_8004290c`).
* the groundal shield (`0x3a`): **held**, but the call has six arguments, not
  five — `sub_8003456c(10, 10, 10, 0xd05, 6000, 0x800)`, the last the
  strength, a half (FORMATS.md, "What is worn, every frame").
* the props: **held** — the clock at `0x80182964` (`props_clock`), +1 a frame,
  128 records of `0x18` from `0x80182968` (`level_props`), and the frame at
  `+5`, which `render_walk` steps and hands the draw as the TMD object to show.
  **Ours was wrong**: `tools/props.py` and `data/symbols.json` had `+5` as a
  brightness rolled once. Every one of the 389 props is a model of four TMD
  objects cycling three or four of them. Stepped, as said above, by
  `render_walk` itself, not by a routine at `0x80041514`.
* the water's colour scroll, 0..31 at `0x801aeb20`: **held**, the `+4` of
  `texture_scroll_step`'s first record at `0x801aeb1c`.

### Movies — held; and the game has no skip

`str_play`'s loop ends at the stream's last frame, when `0x801e824e` reads
`0x63`, and `0x80061878` is the flip at the top of the loop: **held**. Neither
project names a pad test of the game's own, and **there is none**: of the 124
routines `str_play` reaches only `clear_movement_state` touches `buttons`, to
mask it, none calls `PadRead`, and the MDEC callback it hands on
(`0x80061550`) does `LoadImage` alone. A movie in GAME.EXE plays to its end;
the port's skip is its own (BACKLOG.md §12; PLAYTEST.md B15).

### Gear effects — held, every one, to the constant

kf3-enhanced, `game-systems.md`, "Hidden gear effects" and "Regeneration". All
**held** (FORMATS.md, "What is worn, every frame"; `tools/equip.py --regen`):
the evil crescent's paralysis 200, one time in eight every 150 frames; the
evil ring's poison 900, one frame in 256; the blood star's 1..9 HP a hit and
the silence rod's whole HP of the ten creature models it lists; the weapon's
`+0x16`/`+0x18` and the armour's `+0x14..+0x1a` periods against
`0x801b2580` (`player_clock`), the ivory bracelet's HP every 90 frames and the
phantom crown's MP lost every 60 among the seven records that carry one; the
earth shield's MP every 900 frames while `0x801aeaea` is set — with a weapon
in hand, which they do not say; and no set bonus for the four pieces of the
King of the East.

**Wrong in the commit**: "a text search of FORMATS.md finds none of these".
The blood star and the silence rod were there, in "A creature takes a hit",
and in the port (`actors.gd take_hit_flags`). The rest were not, and are not
in the port yet (BACKLOG.md §12).

### The engine came from the game before — held where it is ours to check

verdite3 matches routines of ours to its sibling port's of SLUS-00158 by
their code (`match_code.py`). What is ours to check holds: `draw_terrain`
(`0x8003bfd0`) walks a 25×25 window, the size of `view_table`. The matches
themselves — `actor_choose` as Verdite2's think, `actor_turn` as its
`func_8003C8D8`, `render_walk` first of 1155 against its `func_800331B4` —
want the other game's disc, and are **not on ours**. If they hold,
kings-field-2-decomp, the matching decompilation of the Japanese King's Field
II, is C for much of our engine's ancestor: a source of names and structure,
never of addresses or numbers.

### The dump they expect — held

kf2-60fps checks for `King's Field II (USA).bin`, raw MODE2/2352, 571 766 496
bytes, CRC32 `F8A4C585` (its README): our image is exactly that, 243 098
sectors. kf3-enhanced and verdite3 look for `SLUS_002.55` and an `FDAT.T` at
least as long as their last area module.

### KFModTool's `FDAT.T` numbering — wrong for our disc from 84 on

Its "texture database in entry 84" is our entry 96: its reader folds an empty
entry into the next, and our 84..95 are empty (FORMATS.md, "Where the object
textures are"). Any `FDAT.T` number of its from 84 on is ours less twelve or
more.

### Not read yet

* [tcrf.net](https://tcrf.net), The Cutting Room Floor, for the series' unused
  content and the differences between releases — not reachable from the
  session that wrote this section.
* [gamehacking.org/game/89071](https://gamehacking.org/game/89071), the list
  FORMATS.md 5.1 began from — not re-read for codes added since, for the same
  reason.
* almarsguides.com's
  [Action Replay](https://almarsguides.com/retro/walkthroughs/PS1/Games/KingsField3/ActionReplay)
  and
  [CodeBreaker](https://almarsguides.com/retro/walkthroughs/PS1/Games/KingsField3/CodeBreaker)
  lists for the Japanese release, and its "King's Field 2" pages, region not
  checked — seen only through a search engine, as was the Agetec thread.
