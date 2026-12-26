class_name KFSound
extends RefCounted
# What the game asks the sound chip for, and when.
#
# Every sound the game makes goes through sound_play (0x80015790), and every
# one of its callers is a few instructions over it; what it hands libsnd's
# SsUtKeyOn (0x8006dce8) is the whole of the game's part. tools/sound.py is
# the same in Python, held to GAME.EXE's own routines over every snapshot
# (1260 of 1260 runs, every call they make); the self-test holds this to it.
#
# The record table: 528 records of five halfwords (FDAT entry 97's eighth
# block, which init_level_state copies to 0x801b0fec) -- the bank's slot (-1
# none), the program, the tone, the note, 0. A sound number is its index.
#
# `w` is what the routines read and what they hand on, the same keys as
# tools/sound.py's World: `volume` (0x801b25db), `banks` (slot -> vab id, -1
# none, 0xfe still loading; 0x801b0a2c + 8 * slot, +4), `status` (the 24
# bytes SpuGetAllKeysStatus fills, 0 off and silent), `listener` ([x, y, z],
# 0x801b0a10) and `yaw` (0x801b0a24), `rand` (a Callable), `coll` (a
# KFCollision, for the game's sine, root and angle), and `calls`, which
# collects what reaches the library: ["status"], ["key_on", vab, program,
# tone, note, fine, left, right], ["vsync"], ["rand", r].
#
# @exe game

const NONE := -1
const LOADING := 0xFE

static var _records: Array = []
static var asked = null               # a check's: an Array that every call of sound_play_3d, sound_play and ui_sound goes into with what it was handed


# @port data -- sound.json's records, which tools/sound.py reads off FDAT entry 97's eighth block (21 of 21 snapshots' 0x801b0fec alike)
static func records() -> Array:
	if _records.is_empty() and FileAccess.file_exists("res://sound.json"):
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://sound.json"))
		if typeof(d) == TYPE_DICTIONARY:
			for r in d.get("records", []):
				_records.append([int(r[0]), int(r[1]), int(r[2]), int(r[3]), int(r[4])])
	return _records


# @port helper -- a halfword's sign
static func s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v & 0x8000 else v


# @port helper -- a word's sign
static func s32(v: int) -> int:
	v &= 0xFFFFFFFF
	return v - 0x100000000 if v & 0x80000000 else v


# @port helper -- the MIPS div, toward zero
static func tdiv(a: int, b: int) -> int:
	var q := absi(a) / absi(b)
	return -q if (a < 0) != (b < 0) else q


# @orig game:0x80015790 sound_play  status:verified -- tools/sound.py, which GAME.EXE's own holds over every snapshot (1260 of 1260 runs, through every caller below); the self-test this to it
static func sound_play(w: Dictionary, sound: int, left: int, right: int, note: int) -> void:
	if asked != null:
		asked.append(["play", sound, left, right, note])
	if sound == 0xFF or int(w["volume"]) == 0:
		return
	sound &= 0x3FF
	var rec := records()
	if sound >= rec.size():
		return                      # past the table: the bank regions, which no caller reaches
	var r: Array = rec[sound]
	if int(r[0]) == -1:
		return
	var slot := 2 if sound >= 0x60 and sound < 0x90 else int(r[0])
	var vab := int(w["banks"].get(slot, NONE))
	if vab == NONE or vab == LOADING:
		return
	var vol := int(w["volume"])
	left = s16((left * vol) >> 7)
	right = s16((right * vol) >> 7)
	note = clampi(note + int(r[3]), 0, 0x7F)
	w["calls"].append(["status"])
	var status: Array = w["status"]
	for v in range(22, -1, -1):
		if int(status[v]) == 0:
			w["calls"].append(["key_on", vab, int(r[1]), int(r[2]), note, 0, left, right])
			return


# @orig game:0x8001576c sound_play_2d  status:verified -- through tools/sound.py, 1260 of 1260 runs of the game's own
static func sound_play_2d(w: Dictionary, sound: int, v: int) -> void:
	sound_play(w, sound, v, v, 0)


static var bearing := KFCollision.KEEP      # what the last sound with a place had its bearing worked out of (collision.gd ratio)


# @orig game:0x80015410 sound_play_3d  status:verified -- through tools/sound.py, 1260 of 1260 runs of the game's own, the four bearings exactly among them
static func sound_play_3d(w: Dictionary, sound: int, pos: Array, far: int, fade: int,
		note: int) -> int:
	if asked != null:
		asked.append(["at", sound, int(pos[0]), int(pos[1]), int(pos[2]), far, fade, note])
	var c: KFCollision = w["coll"]
	var l: Array = w["listener"]
	var dx := int(pos[0]) - int(l[0])
	var dy := int(pos[1]) - int(l[1])
	var dz := int(pos[2]) - int(l[2])
	var sq := s32(s32((dx >> 3) * (dx >> 3)) + s32((dy >> 3) * (dy >> 3))
		+ s32((dz >> 3) * (dz >> 3)))
	var d := s32(c.isqrt(sq) << 3)
	if not d < far:
		return 0
	var g := tdiv(s32((fade - d) << 7), fade)
	if g <= 0:
		return 0
	g = mini(g, 0x7F)
	var both: int
	if sound & 0x8000:
		both = mini(g + 0x20 + tdiv(0x7F - g, 2), 0x7F)
	else:
		both = g + ((0x7F - g) >> 2)
	var a := c.vec_angle(dx, dz) - int(w["yaw"])
	bearing = c.ratio
	if a < 0:
		a += 0x1000
	var s := tdiv(((both * c.game_sin(a)) >> 12) * (0x7F - g), 128)
	var left := both
	var right := both
	if a < 0x800:
		right = both - s
	else:
		left = both + s
	sound_play(w, sound & 0xFFF, left, right, note)
	return 1


# @orig game:0x80015654 sound_cue_at  status:verified -- through tools/sound.py, 1260 of 1260 runs of the game's own
static func sound_cue_at(w: Dictionary, sound: int, pos: Array, note: int) -> int:
	return sound_play_3d(w, sound, pos, 0x5000, 0x4800, note)


# @orig game:0x80015688 sound_cue_far  status:verified -- through tools/sound.py, 1260 of 1260 runs of the game's own
static func cue_far(w: Dictionary, sound: int, pos: Array, far: int, fade: int, note: int) -> int:
	return sound_play_3d(w, sound, pos, far, fade, note)


# `pos` the object's +0x14..+0x1c.
# @orig game:0x8004482c object_sound  status:verified -- through tools/sound.py, 1260 of 1260 runs of the game's own
static func object_sound(w: Dictionary, pos: Array, sound: int) -> int:
	return sound_cue_at(w, sound, pos, 0)


# @orig game:0x8002ed1c landing_sound  status:verified -- through tools/sound.py, 1260 of 1260 runs of the game's own
static func landing_sound(w: Dictionary, v: int) -> void:
	if v < 0x140:
		return
	sound_play_2d(w, 7, (mini(v - 0x140, 0x380) >> 3) + 0x20)


# @orig game:0x8005bd34 sound_key_fits  status:verified -- through tools/sound.py, 1260 of 1260 runs of the game's own
static func sound_key_fits(w: Dictionary) -> void:
	sound_play_2d(w, 0x10, 0x64)


# The menus' noises: 0xc, 0xd and 0xe at 0x38 both ears; 9 at the right
# ear, two blanks, then the left. The two blanks are the caller's to wait.
# @orig game:0x8002792c ui_sound  status:verified -- through tools/sound.py, 1260 of 1260 runs of the game's own
static func ui_sound(w: Dictionary, mode: int) -> void:
	var keep = asked                  # its own sound_plays are its, not the frame's
	if asked != null:
		asked.append(["ui", mode])
		asked = null
	if mode == 0xC or mode == 0xD or mode == 0xE:
		sound_play(w, mode, 0x38, 0x38, 0)
	elif mode == 9:
		sound_play(w, 9, 0, 0x48, 0)
		w["calls"].append(["vsync"])
		w["calls"].append(["vsync"])
		sound_play(w, 9, 0x48, 0, 0)
	asked = keep


# `size` the creature's +0x4a: the smaller it is drawn, the higher.
# @orig game:0x8004ffa0 actor_step_note  status:verified -- through tools/sound.py, 1260 of 1260 runs of the game's own
static func step_note(w: Dictionary, size: int) -> int:
	var n := clampi(0x10 - (s16(size) >> 8), -12, 12)
	var r: int = w["rand"].call()
	w["calls"].append(["rand", r])
	return n - 2 + ((r * 5) >> 15)


# `kind_sound` the kind's +4, `flags` the creature's +0x28, `pos` its +0x2c.
# @orig game:0x80050010 actor_step_sound  status:verified -- through tools/sound.py, 1260 of 1260 runs of the game's own
static func actor_step_sound(w: Dictionary, kind_sound: int, pos: Array, flags: int,
		size: int) -> void:
	var note := step_note(w, size)
	if flags & 0x800000:
		cue_far(w, kind_sound + 0xF0, pos, 0x6000, 0x7800, note)
	else:
		sound_cue_at(w, kind_sound + 0xF0, pos, note)
