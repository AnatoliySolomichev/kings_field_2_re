class_name KFLevelLoad
extends RefCounted
# A change of level: object_trigger (0x80017c78), which asks for one, and
# level_load (0x80018358), which carries it out a step a frame of the game's.
#
# A level is five bytes, the level block at 0x8018fad8: which level's grid,
# objects and code (FDAT.T), which tiles' models (RTMD.T), which textures
# (RTIM.T), which sound bank and which music. object_trigger names another
# five, 0xff for a byte to leave as it is, and unless they come to the block
# in hand it writes them as the pending block (0x8018fae4) and sets
# level_change_busy. level_load then goes by the phase at 0x8018fad6:
#
#   0  the grid's entry asked for (FDAT.T 3n), the objects' slots freed
#   1  the grid and the shapes copied in, the overlay's entry asked for
#      (3n + 2), the world shifted by the crossing's three
#   2  the placement's entry asked for (3n + 1)
#   3  the tiles' models asked for (RTMD.T), and the level stood up: its
#      kinds, its creatures, its objects, its props, its map, what its
#      stream has kept, and its own entry 5
#   4  the textures (RTIM.T)
#   5  the music faded out, the bank read, the sequence asked for
#   6  the music started
#
# with 0xf0 while a read is on its way: the callback each read is given puts
# the phase it leads to. A pending byte of 0xff skips what it names, so a
# block of (0xff, 0xff, n, 0xff, 0xff) goes 0, 3, 4 at once and changes the
# textures alone. Last the pending bytes that are not 0xff become the block
# in hand and level_change_busy is cleared.
#
# This keeps the level block's fields and logs what the machine calls, in
# order, for whoever acts it: audio.gd change_step runs it a step a frame, its
# reads asked of the disc, the sound's calls its own and the level's
# crossing.gd's; in the checks that count frames (disc.gd timed) crossing.gd
# runs it at once as far as the bank. What a call brings in is the module's it
# names.
#
# @exe game

const KEEP := 0xFF                 # a byte of a block asked for: leave it
const NOTHING := 0x63              # current_level_block before the first level is in
const MUSIC_ONLY := 0xC8           # object_trigger's fifth: the music started again, no change
const NO_SHIFT := 0x7F
const READING := 0xF0              # the phase while a read is on its way
const BANK := 5                    # the phase the music and the bank are changed from
const SEQUENCES := 0x222           # VAB.T's first sequence, for n % 100
const TEXTURES := 3                # vram_stream's archive, RTIM.T
const FDAT := 4
const TILES := 5                   # RTMD.T
const SOUNDS := 2                  # VAB.T

var busy := 0                      # 0x8018fad4 level_change_busy
var phase := 0                     # 0x8018fad6
var hand := [0, 0, 0, 0, 0]        # 0x8018fad8..dc: the block in hand
var loaded := 0                    # 0x8018fadd level_loaded
var pending := [0, 0, 0, 0, 0]     # 0x8018fae4..e8
var shifted := 0                   # 0x8018fae9: the change shifts the world
var tiles_due := 0                 # 0x8018faea: the tiles' models still to come in
var standing := 0                  # 0x8018faeb: the new level stood up, the old block still in hand
var shift := [0, 0, 0]             # 0x8018faed..ef: cells across, cells along, 128s of height
var fade := 0                      # 0x8018faf0: the music's volume as it is faded
var playing := 0                   # 0x801b0a04: the music plays
var music_in := 0                  # 0x801b0a0c: a sequence is in the music's buffer
var volume := 0                    # 0x801b25dc: OPTION 1's music volume
var highest := 0                   # story_flags[0], the highest level block entered
var due := -1                      # the phase the read under way leads to, -1 for none
var calls := []


# @port helper -- lb of a byte
static func s8(v: int) -> int:
	v &= 0xFF
	return v - 0x100 if v & 0x80 else v


# @port helper -- a level block, 0xff for each byte not given
static func block_of(b: Array) -> Array:
	var out := []
	for i in 5:
		out.append(int(b[i]) & 0xFF if i < b.size() else KEEP)
	return out


# A read that was on its way in: the callback read_archive_entry was given,
# which writes the phase it leads to (0x800182e0, 0x800182f8, 0x80018310,
# 0x80018328, 0x80018340).
# @port helper -- the read's end, which the CD's interrupt brings in the game
func arrive() -> void:
	if due >= 0:
		phase = due
		due = -1


# @port helper -- read_archive_entry, and the phase its callback leads to
func _read(archive: int, entry: int, to: int) -> void:
	calls.append(["read", archive, entry])
	due = to


# object_trigger: a change to the block `b` asked for, the world to be moved
# by the three bytes of `by` (0x7f first: not at all). The fifth byte 0xc8 is
# no change: the music started if it is not playing. A block that comes to
# the one in hand is nothing; so is the one already pending. While another
# change is under way, one that puts back a byte that change leaves alone is
# nothing either; else that change is waited for -- to its end when it moves
# a byte this one leaves alone, or only until the read under way is in --
# and, if it had shifted the world and this one names another level with no
# shift of its own, this one shifts it back. Then the level in hand is left
# (its seen map marked, its state written), the highest level and the ones
# visited noted in the story flags, and the change begins at phase 0.
# @orig game:0x80017c78 object_trigger  status:verified -- tools/routines.py level_change_cases, 420 of 420 calls of the game's own over strewn blocks in hand and asked, at rest and at every phase of a change under way: the level block, the music's words, the calls in order and the flags; the self-test this to it. What the calls do is their own routines': map.gd leave, KFLevelState, ExitCriticalSection none here
func trigger(b: Array, by: Array) -> void:
	if int(b[4]) & 0xFF == MUSIC_ONLY:
		if playing == 0:
			calls.append(["music_start"])
		return
	var a := asks(b)
	while waits_on(a):
		calls.append(["res_upload_wait"])
		arrive()
		if a["whole"]:
			step()
	if not a.is_empty():
		begins(a, by)


# What a change to the block `b` comes to beside the one in hand and the one
# under way: {} for nothing, else the five asked, what they would leave in hand,
# and whether one under way is waited for to its end.
# @port helper -- object_trigger's tests, up to its waits
func asks(b: Array) -> Dictionary:
	var want := block_of(b)
	# what the change would leave in hand, and what would stand pending. Of a
	# block that names its first byte the rest are not looked at: the four
	# in hand stand for them, and in the pending the four asked
	var comes := []
	var stands := []
	for i in 5:
		var kept: bool = want[i] == KEEP if want[0] == KEEP else i != 0
		comes.append(hand[i] if kept else want[i])
		stands.append(pending[i] if want[0] == KEEP and want[i] == KEEP else want[i])
	var whole := false
	if busy == 0:
		if comes == hand:
			return {}
	else:
		if (busy != 1 or pending[0] == stands[0]) and pending.slice(1) == stands.slice(1):
			return {}
		for i in 5:
			if pending[i] == KEEP and hand[i] == (comes[0] if i == 0 else want[i]):
				return {}
			whole = whole or (pending[i] != KEEP and want[i] == KEEP)
	return {"want": want, "comes": comes, "whole": whole, "over": busy != 0}


# Whether the loop such a change waits in goes round again: res_upload_wait
# till the read under way is in, or with level_load too till that change is over.
# @port helper -- the tests of object_trigger's two loops (0x800181c8 and the phase's)
func waits_on(a: Dictionary) -> bool:
	return not a.is_empty() and a["over"] and (busy != 0 if a["whole"] else phase == READING)


# The change `a` (asks) begun, nothing left to wait for.
# @port helper -- object_trigger's end: the shift back, the level in hand left, the flags, the machine at its start
func begins(a: Dictionary, by: Array) -> void:
	var want: Array = a["want"]
	var comes: Array = a["comes"]
	var by3 := [int(by[0]) & 0xFF, int(by[1]) & 0xFF, int(by[2]) & 0xFF]
	if a["over"] and shifted != 0 and want[0] != KEEP and by3[0] == NO_SHIFT and pending[0] != want[0]:
		by3 = shift.map(func(v): return -int(v) & 0xFF)
	if hand[0] != NOTHING and hand[0] != comes[0]:
		calls.append(["map_mark_seen"])
		calls.append(["walked_zero"])
		calls.append(["level_state_write", hand[0]])
	if highest < comes[0]:
		highest = comes[0]
	calls.append(["visited", comes[0]])
	busy = 1
	phase = 0
	pending = want
	shift = by3
	shifted = 0
	tiles_due = 0 if want[1] == KEEP else 1


# level_load: the step of a change its phase asks for; nothing with no
# change under way or a read on its way.
# @orig game:0x80018358 level_load  status:verified -- tools/routines.py level_change_cases, 140 of 140 whole changes of the game's own, a call at a time over strewn pending blocks, reads in and not yet: every call in order with its arguments, the level block and the music's words after each; the self-test this to it. What it moves itself is the port's elsewhere: the blocks copied out of the read (the grid, the kinds, the type rows, the map's rectangles) are the new world's files, the models and heap blocks let go are Godot's, and the creatures' marks in the grid are worked out where they are asked
func step() -> void:
	if busy != 1:
		return
	match phase:
		0:
			if pending[0] == KEEP:
				_stand_up()
				return
			phase = READING
			_read(FDAT, 3 * pending[0], 1)
		1:
			phase = READING
			_read(FDAT, 3 * pending[0] + 2, 2)
			calls.append(["grid"])
			calls.append(["shapes"])
			calls.append(["walked_zero"])
			if shift[0] != NO_SHIFT:
				shifted = 1
				calls.append(["world_shift", s8(shift[0]) << 11, -(s8(shift[2]) << 7), s8(shift[1]) << 11])
			loaded = pending[0]
		2:
			phase = READING
			_read(FDAT, 3 * pending[0] + 1, 3)
		3:
			_stand_up()
		4:
			_textures()
		5:
			_music_out()
		6:
			if pending[4] < 100:
				music_in = 1
				calls.append(["music_start"])
			_end()


# Phase 3: the tiles' models asked for, the new level stood up over the old
# one's tables, and with no tiles to wait for straight on to the textures.
# `standing` tells model_of_type that types 300 and up are the pending
# level's already.
# @orig game:0x800185b8 level_load+0x260  status:verified -- phase 3, through level_load's check; the level left's models let go between level_state's read and cutscene_reset are Godot's
func _stand_up() -> void:
	if pending[1] != KEEP:
		phase = READING
		_read(TILES, pending[1], 4)
	if pending[0] != KEEP:
		calls.append(["kinds"])
		calls.append(["entity_table_init"])
		calls.append(["actor_table_build"])
		calls.append(["type_rows"])
		calls.append(["load_object_placement"])
		calls.append(["level_props_init"])
		calls.append(["map_rects"])
		calls.append(["apply_level_state", pending[0]])
		calls.append(["walked_zero"])
		calls.append(["cutscene_reset"])
		calls.append(["entry5"])
		standing = 1
	if pending[1] == KEEP:
		_textures()


# Phase 4: the textures; then the end, or the music's phase when the bank or
# the music changes.
# @orig game:0x8001892c level_load+0x5d4  status:verified -- phase 4 and the turn into 5, through level_load's check
func _textures() -> void:
	if pending[2] != KEEP:
		calls.append(["vram_stream", TEXTURES, pending[2]])
	tiles_due = 0
	if pending[3] == KEEP and pending[4] == KEEP:
		_end()
		return
	phase = BANK
	music_in = 0
	fade = volume & 0xFF
	_music_out()


# Phase 5: the music that plays 2 quieter a frame, from OPTION 1's volume
# down to 0, stopped and closed there; then the bank, byte 3 + 1 of VAB.T
# into the level's slot, and the sequence asked for, byte 4 % 100 -- from 100
# up it is read and not started.
# @orig game:0x80018a98 level_load+0x740  status:verified -- phase 5, through level_load's check; the word at 0x801b0a34 it zeroes while the level's bank is open, no routine of the port reads
func _music_out() -> void:
	if playing != 0:
		fade = (fade - 2) & 0xFFFF
		if fade == 0 or fade & 0x8000:
			fade = 0
		calls.append(["seq_vol", fade, fade])
		if fade != 0:
			return
		calls.append(["seq_stop"])
		calls.append(["seq_close"])
		playing = 0
	if pending[3] != KEEP:
		calls.append(["vab_load", SOUNDS, pending[3] + 1, 1])
	if pending[4] == KEEP:
		_end()
		return
	_read(SOUNDS, SEQUENCES + pending[4] % 100, 6)
	phase = READING


# The end: what was pending in hand, the bytes left alone as they were.
# @orig game:0x80018988 level_load+0x630  status:verified -- through level_load's check
func _end() -> void:
	standing = 0
	for i in 5:
		if pending[i] != KEEP:
			hand[i] = pending[i]
	busy = 0


# res_upload_wait and level_load over and over, until no change is under way.
# @port helper -- the loop three routines have a copy of
func _wait_out() -> void:
	while true:
		calls.append(["res_upload_wait"])
		arrive()
		step()
		if busy == 0:
			return


# The level in hand loaded whole as a game begins, after read_overlay_arg2's
# answer: the block in hand made the pending one and the one in hand 0x63
# throughout, no shift, and the change waited out; then the tiles' models'
# table named for the drawing (sub_80035c84), the scenes' machine at rest and
# the level's entry 5 -- which level_load has run once already. No flag is
# touched: a level a game begins on is not noted as visited.
# @orig game:0x8001796c enter_current_level  status:verified -- tools/routines.py level_change_cases, 60 of 60 runs of the game's own with level_load its own, over strewn blocks: the level block, the music's words, every call in order; the self-test this to it
func enter() -> void:
	entering()
	_wait_out()
	calls.append(["tile_table"])
	calls.append(["cutscene_reset"])
	calls.append(["entry5"])


# @port helper -- enter_current_level up to its wait: the block in hand to be read whole
func entering() -> void:
	busy = 1
	phase = 0
	pending = hand.duplicate()
	hand = [NOTHING, NOTHING, NOTHING, NOTHING, NOTHING]
	shift = [NO_SHIFT, NO_SHIFT, NO_SHIFT]


# A level entered anew -- a save loaded from the pause menu, a death: the
# change under way waited out, the models of the level in hand let go, the
# block in hand made 0x63 so that all of the level's three are loaded
# whatever was there; `extra` unless 0xff textures of its own over them; the
# player on the ground, a frame's light, the status's frame, a frame black
# and the fade back over 33; and only then the bank and the music, asked for
# and left to level_load's frames.
# @orig game:0x80029188 level_enter_anew  status:verified -- the same check, 60 of 60 runs of the game's own with object_trigger and level_load its own, `extra` 0xff and not; the self-test this to it
func anew(b: Array, extra: int) -> void:
	var want := block_of(b)
	var still := [NO_SHIFT, NO_SHIFT, NO_SHIFT]
	calls.append(["res_wait"])
	_wait_out()
	calls.append(["models_free", hand[0]])
	hand = [NOTHING, NOTHING, NOTHING, NOTHING, NOTHING]
	trigger([want[0], want[1], want[2], KEEP, KEEP], still)
	_wait_out()
	calls.append(["res_wait"])
	calls.append(["vsync", 2])
	if extra & 0xFF != KEEP:
		trigger([KEEP, KEEP, extra, KEEP, KEEP], still)
		_wait_out()
		calls.append(["res_wait"])
		calls.append(["vsync", 2])
	for c in ["place_player", "light_table_reset", "render_flags_reset", "light_table_step", "status"]:
		calls.append([c])
	calls.append(["fade_frames", 0x82, 0x1000, 0x1000, 0])
	calls.append(["res_wait"])
	calls.append(["fade_frames", 0x82, 0x1000, 0, -0x80])
	trigger([KEEP, KEEP, KEEP, want[3], want[4]], still)


# A change's levels and textures carried out at once, each read in as it is
# asked for; its bank and its music are left to audio.gd, which takes them a
# frame at a time from phase 4 (`sound_change`), and stand in hand already.
# @port helper -- level_load's frames run together, the port's reads being at once
func run() -> void:
	var sound := pending.slice(3)
	pending[3] = KEEP
	pending[4] = KEEP
	while busy != 0:
		arrive()
		step()
	for i in 2:
		if sound[i] != KEEP:
			hand[3 + i] = sound[i]


# The rest of a change `run` leaves: its bank and its music, with nothing of
# the level's or the textures' to do.
# @port helper -- a change of bytes 3 and 4 alone
static func sound_change(b3: int, b4: int) -> KFLevelLoad:
	var c := KFLevelLoad.new()
	c.pending = [KEEP, KEEP, KEEP, b3 & 0xFF, b4 & 0xFF]
	c.shift = [NO_SHIFT, NO_SHIFT, NO_SHIFT]
	c.busy = 1
	return c


# the machine's words in one row, as tools/routines.py level_change_cases has them
const FIELDS := ["busy", "phase", "loaded", "shifted", "tiles_due", "standing", "fade", "playing",
	"music_in", "volume", "highest", "due"]


# @port check -- FIELDS, then the three rows
func row() -> Array:
	return FIELDS.map(func(f): return int(get(f))) + hand + pending + shift


# @port check -- a row back into the fields
func set_row(r: Array) -> void:
	for i in FIELDS.size():
		set(FIELDS[i], int(r[i]))
	var n := FIELDS.size()
	hand = r.slice(n, n + 5)
	pending = r.slice(n + 5, n + 10)
	shift = r.slice(n + 10, n + 13)
