class_name KFAmbient
extends Node
# The sounds of a place: render_walk's path for an object of class 0x1f
# (0x800410a8). Such an object is no model but a rectangle of cells -- its
# cell and +0x38 by +0x39 -- and while the player is in it, it marks the bank
# of its sound (record 0x1f0 + +0x3a, whose slot is from 0x93) for
# sound_banks_keep(2, 0xf1, 0x93, 0x20), which render_walk asks after its
# object loop; and on its clock (+0x40 against vblank_count, then 6 * +0x3e
# blanks on) it plays the sound, the louder the further in -- +0x3b, scaled
# down within +0x3c cells of the nearest side, less the player's height off
# its own for +0x3d bit 0 -- from 0x14 up. Outside, the clock is put 6 * +0x3e
# blanks on, so the sound comes the moment it is entered. tools/ambient.py,
# held to the game's own; FORMATS.md, "The sounds of a place".
#
# Sixteen levels have them, 0 to 17 but 12 and 15: sounds 0x1f0..0x1f5, the
# banks of slots 0x93, 0x94 and 0x96..0x98. walk.gd runs them every game
# frame with the objects' loop and keeps the banks the drawn objects mark
# with theirs.
#
# @exe game

const FIRST_SOUND := 0x1F0
const FIRST_SLOT := 0x93
const SLOTS := 0x20

const ZONE := 0x1F
# a zone's fields in its record of the table: [the key, offset, bytes, signed]
const FIELDS := [["x", 0x14, 4, true], ["y", 0x18, 4, true], ["z", 0x1C, 4, true], ["w", 0x38, 1, false],
	["h", 0x39, 1, false], ["sound", 0x3A, 1, false], ["loud", 0x3B, 1, false], ["edge", 0x3C, 1, false],
	["flags", 0x3D, 1, false], ["period", 0x3E, 2, false], ["clock", 0x40, 4, false]]

var player: Node3D


# @port engine -- the player's node
func _ready() -> void:
	player = get_node_or_null("../Player")


# @port data -- slot k's record of object_table as zone reads it
static func fields(k: int) -> Dictionary:
	var z := {}
	for f in FIELDS:
		match int(f[2]):
			1:
				z[f[0]] = KFObjTable.u8(k, f[1])
			2:
				z[f[0]] = KFObjTable.u16(k, f[1])
			_:
				z[f[0]] = KFObjTable.s32(k, f[1]) if f[3] else KFObjTable.s32(k, f[1]) & 0xFFFFFFFF
	return z


# @port helper -- a word's low 32 bits, signed
static func s32(v: int) -> int:
	v &= 0xFFFFFFFF
	return v - 0x100000000 if v & 0x80000000 else v


# @port helper -- the MIPS div, toward zero
static func tdiv(a: int, b: int) -> int:
	var q := absi(a) / absi(b)
	return -q if (a < 0) != (b < 0) else q


# One zone, one frame: the clock in place; [the bank's mark or -1, the
# sound and its loudness or []]. `slot` is the sound record's bank slot.
# @orig game:0x800410a8 render_walk+0x5c4  status:verified -- tools/ambient.py zone, which the game's own stretch holds over every level's zones; the self-test this to it
static func zone(z: Dictionary, p: Vector3i, vblank: int, slot: int) -> Array:
	if not KFObjects.player_in_rect(p.x, p.z, int(z["x"]) >> 11, int(z["z"]) >> 11,
			int(z["w"]), int(z["h"])):
		z["clock"] = (vblank + 6 * int(z["period"])) & 0xFFFFFFFF
		return [-1, []]
	var k := (slot - FIRST_SLOT) & 0xFFFFFFFF
	var mark := k if k < SLOTS else -1
	if s32(int(z["clock"]) - vblank) >= 0:
		return [mark, []]
	z["clock"] = (vblank + 6 * int(z["period"])) & 0xFFFFFFFF
	var hx := int(z["w"]) << 10
	var dx := hx - absi(s32(p.x - s32(int(z["x"]) + hx)))
	var hz := int(z["h"]) << 10
	var dz := hz - absi(s32(p.z - s32(int(z["z"]) + hz)))
	var d := dz if dz < dx else dx
	var edge := int(z["edge"]) << 11
	var loud := int(z["loud"])
	if d < edge:
		if edge == 0:
			return [mark, []]           # 0x800411dc: no edge to scale by
		loud = tdiv(s32(int(z["loud"]) * d), edge)
	if int(z["flags"]) & 1:
		loud -= s32(int(z["loud"]) * absi(s32(p.y - int(z["y"])))) >> 13
	if loud < 0x14:
		return [mark, []]
	return [mark, [FIRST_SOUND + int(z["sound"]), loud]]


# render_walk's object loop, its zones: every zone in slot order, the sounds
# played as they come and the banks marked into `marks`, which walk.gd hands
# sound_banks_keep with the drawn objects' after the loop.
# @orig game:0x800410a8 render_walk+0x5c4  status:verified -- through zone, every zone in slot order; the marks into walk.gd's
func step(marks: PackedByteArray) -> void:
	if player == null:
		return
	var au := KFAudio.get_audio()
	var rec := KFSound.records()
	var p := Vector3i(int(player.get("gx")), int(player.get("gy")), int(player.get("gz")))
	for k in KFObjTable.COUNT:
		if KFObjTable.u8(k, 4) != ZONE or KFObjTable.u16(k, 6) == 0xFF:
			continue
		var z := fields(k)
		var s := FIRST_SOUND + int(z["sound"])
		var slot := int(rec[s][0]) & 0xFFFF if s < rec.size() else 0xFFFF
		var clock := int(z["clock"])
		var got := zone(z, p, au.blanks, slot)
		if int(z["clock"]) != clock:
			KFObjTable.put(k, 0x40, 4, int(z["clock"]))
		if int(got[0]) >= 0 and int(got[0]) < marks.size():
			marks[int(got[0])] = 1
		if not (got[1] as Array).is_empty():
			au.play_2d(int(got[1][0]), int(got[1][1]))
