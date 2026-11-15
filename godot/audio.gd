class_name KFAudio
extends Node
# The game's sound, put together: which bank is in which slot, the game's
# own calls (KFSound, sound_play and its callers), libsnd's voices
# (KFLibSnd) and the chip (KFSpu), run every vertical blank as libsnd's tick
# is on the console.
#
# One of these lives at the scene tree's root for the whole run, as the
# console's sound does across GAME.EXE's levels: KFAudio.get() makes it.
#
#   slot 0      pair 0, at boot (init_level_state, 0x800177a4), SPU 0x1000
#   slot 1      the level's: its block's byte 3 + 1 (level_load, 0x80018b78),
#               SPU 0x19800
#
# -- vab_load (0x80015ce0) and vab_load_step's header arm (0x80015908): what
# the slot held closed, the new bank opened at the slot's address under the
# first free vab id, which the slot keeps (sound_banks, 0x801b0a2c + 8 slot,
# +4). The weapon's slot 2, the spells' 3..0x32 and the creatures' and
# models' from 0x33, which render_walk asks for as they come into view, are
# not loaded yet; nor are the sequences, the music.
#
# @exe game

const BASE := {0: 0x1000, 1: 0x19800, 2: 0x41800}

static var _one: KFAudio = null

var lib := KFLibSnd.new()
var spu: KFSpu = null
var coll := KFCollision.new()         # the game's sine, root and angle, for sound_play_3d
var slots := {}                       # slot -> vab id (sound_banks +4)
var loaded := {}                      # slot -> the pair in it
var pairs := {}                       # pairs.json: pair -> its samples
var listener := [0, 0, 0]             # audio_listener_set's 0x801b0a10
var yaw := 0                          # and 0x801b0a24
var rand_next := 1
var _later: Array = []                # calls held for the vertical blanks a VSync waits
var _clock := 0.0


# @port engine -- the one sound for the run, at the tree's root
static func get_audio() -> KFAudio:
	if _one != null and is_instance_valid(_one):
		return _one
	var tree := Engine.get_main_loop() as SceneTree
	_one = KFAudio.new()
	_one.name = "KFAudio"
	if tree != null:
		tree.root.call_deferred("add_child", _one)
	return _one


# The one sound let go, when a script that never ran the tree is done with it.
# @port engine -- the sound freed if it never reached the tree (the self-test)
static func release() -> void:
	if _one != null and is_instance_valid(_one) and not _one.is_inside_tree():
		_one.free()
	_one = null


# @port data -- pairs.json and the pitch table, which tools/vab.py and tools/libsnd.py write; the chip; pair 0 into slot 0 -- before the tree has it, so the sound can be asked for at once
func _init() -> void:
	spu = KFSpu.new()
	spu.name = "KFSpu"
	add_child(spu)
	if FileAccess.file_exists("res://sound/pairs.json"):
		pairs = JSON.parse_string(FileAccess.get_file_as_string("res://sound/pairs.json"))
	if FileAccess.file_exists("res://sound.json"):
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://sound.json"))
		if typeof(d) == TYPE_DICTIONARY and d.has("pitch"):
			lib.pitch_table = PackedInt32Array(d["pitch"])
	for lv in 28:
		if FileAccess.file_exists("res://coll%02d.json" % lv):
			coll.load_from("res://coll%02d.json" % lv)
			break
	load_pair(0, 0)


# The level's bank into slot 1, as level_load asks for it with every level
# it loads (0x80018b38..0x80018b7c): unless the block's byte 3 is 0xff, which
# keeps the bank there, pair byte 3 + 1 -- the game reads it again even when
# it is the one already there, which comes to the same bank under the same
# vab id; the port keeps it.
# @orig game:0x80018b38 level_load+0x7e0  status:partial -- the level block's byte 3 into slot 1 (vab_load(2, n + 1, 1)); not the music's fade and the sequence before it, nor byte 4
func level_bank(block: Array) -> void:
	if block.size() < 5 or int(block[3]) == 0xFF:
		return
	var pair := int(block[3]) + 1
	if int(loaded.get(1, -1)) == pair:
		return
	load_pair(1, pair)


# Pair `pair` into `slot`: what the slot held closed, the header opened at
# the slot's address under the first free vab id, its samples into the chip.
# @orig game:0x80015908 vab_load_step  status:partial -- the header's arm: the slot's bank closed and the new one opened at its address, vab id -1; the port's load is at once, so not the samples sent in pieces or the 0xfe of a bank on its way
func load_pair(slot: int, pair: int) -> void:
	if not BASE.has(slot):
		return
	var old := int(slots.get(slot, -1))
	if old >= 0:
		lib.open[old] = 0
		slots[slot] = -1
	var path := "res://sound/pair%03d.vh" % pair
	if not FileAccess.file_exists(path) or not pairs.has(str(pair)):
		return
	var vh := FileAccess.get_file_as_bytes(path)
	var base: int = BASE[slot]
	var id := lib.open_bank(vh, base)
	if id < 0:
		return
	slots[slot] = id
	loaded[slot] = pair
	var pcm := FileAccess.get_file_as_bytes("res://sound/pair%03d.pcm" % pair)
	var rows: Array = pairs[str(pair)]["samples"]
	var at := base
	for r in rows:
		var off := int(r[0]) * 2
		var n := int(r[1]) * 2
		spu.place(at >> 3, pcm.slice(off, off + n), int(r[2]))
		at += int(r[3])


# What KFSound's routines read: the world as sound_play sees it.
# @port engine -- the game's bytes sound_play and sound_play_3d read, off the port
func world() -> Dictionary:
	var status := []
	for e in spu.envx():
		status.append(0 if int(e) == 0 else 2)
	return {"volume": int(KFGame.sound[0]), "banks": slots, "status": status,
		"listener": listener, "yaw": yaw, "coll": coll, "calls": [],
		"rand": Callable(self, "_rand")}


# @orig game:0x800796c0 rand  status:transcribed -- BIOS A0:2F behind it; the seed is not the game's, and the port's other callers of rand keep their own
func _rand() -> int:
	rand_next = (rand_next * 0x41C64E6D + 0x3039) & 0xFFFFFFFF
	return (rand_next >> 16) & 0x7FFF


# The calls KFSound's routines made, carried out: a key-on to libsnd, a VSync
# a vertical blank's wait for what follows it.
# @port engine -- the library's calls of a KFSound routine acted out, a VSync as a blank's wait
func run(w: Dictionary) -> void:
	var calls: Array = w["calls"]
	var wait := 0
	for c in calls:
		match String(c[0]):
			"vsync":
				wait += 1
			"key_on":
				if wait == 0:
					lib.key_on(int(c[1]), int(c[2]), int(c[3]), int(c[4]), int(c[5]),
						int(c[6]), int(c[7]))
				else:
					_later.append([wait, c])


# The listener, as audio_listener_set copies it from camera_pose every frame.
# @orig game:0x800156bc audio_listener_set  status:partial -- the eye and the yaw sound_play_3d reads; not its layer or the other angles
func listen(eye: Array, view_yaw: int) -> void:
	listener = eye.duplicate()
	yaw = view_yaw


# The menus' noises (ui_sound), as the game's 73 calls make them.
# @port engine -- KFSound.ui_sound's calls acted out
func ui(mode: int) -> void:
	var w := world()
	KFSound.ui_sound(w, mode)
	run(w)


# sound_play itself with the effects' volume at `vol` (OPTION 1's sliders,
# which set it as they move).
# @port engine -- KFSound.sound_play's calls acted out, at a volume of the caller's
func play_at(sound: int, left: int, right: int, note: int, vol: int) -> void:
	var w := world()
	w["volume"] = vol
	KFSound.sound_play(w, sound, left, right, note)
	run(w)


# A sound with no place (sound_play_2d).
# @port engine -- KFSound.sound_play_2d's calls acted out
func play_2d(sound: int, v: int) -> void:
	var w := world()
	KFSound.sound_play_2d(w, sound, v)
	run(w)


# A sound where an object stands (object_sound): `pos` its +0x14..+0x1c.
# @port engine -- KFSound.object_sound's calls acted out
func object(pos: Array, sound: int) -> void:
	var w := world()
	KFSound.object_sound(w, pos, sound)
	run(w)


# A sound at a place, sound_cue_at's or sound_cue_far's way.
# @port engine -- KFSound.sound_cue_at and cue_far's calls acted out
func cue(sound: int, pos: Array, note := 0, far := 0x5000, fade := 0x4800) -> void:
	var w := world()
	KFSound.cue_far(w, sound, pos, far, fade, note)
	run(w)


# The player's landing (landing_sound).
# @port engine -- KFSound.landing_sound's calls acted out
func landing(v: int) -> void:
	var w := world()
	KFSound.landing_sound(w, v)
	run(w)


# Every vertical blank, 60 a second whatever the game's frame: the chip on by
# a blank, then libsnd's tick reading its envelopes and writing it, and what a
# VSync held back let go.
# @port engine -- the console's vertical blank, on which snd_tick runs (VSyncCallback)
func _process(dt: float) -> void:
	_clock += dt
	var n := 0
	while _clock >= 1.0 / 60.0 and n < 8:
		_clock -= 1.0 / 60.0
		n += 1
		_blank()


# @port engine -- one vertical blank: the chip, libsnd's tick, the waits
func _blank() -> void:
	spu.vblank()
	lib.spu.clear()
	lib.tick(spu.envx())
	for x in lib.spu:
		spu.write(int(x[0]), int(x[1]))
	lib.spu.clear()
	var keep := []
	for h in _later:
		h[0] = int(h[0]) - 1
		if int(h[0]) <= 0:
			var c: Array = h[1]
			lib.key_on(int(c[1]), int(c[2]), int(c[3]), int(c[4]), int(c[5]), int(c[6]), int(c[7]))
		else:
			keep.append(h)
	_later = keep
