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
# banks of slots 0x93, 0x94 and 0x96..0x98. The objects that mark the same
# banks by their type's +2 as render_walk draws them do not here: the port's
# objects do not ask the view yet.
#
# @exe game

const FIRST_SOUND := 0x1F0
const FIRST_SLOT := 0x93
const SLOTS := 0x20
const FIRST_PAIR := 0xF1
const TICK_HZ := 15.0

var zones := []                 # ambientNN.json: each zone's fields, in slot order
var player: Node3D
var acc := 0.0


# @port data -- ambientNN.json, which tools/ambient.py writes off the level's own records
func _ready() -> void:
	player = get_node_or_null("../Player")
	var lv: int = int(player.call("_level")) if player and player.has_method("_level") else 0
	var path := "res://ambient%02d.json" % lv
	if not FileAccess.file_exists(path):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		return
	for z in d.get("zones", []):
		var o := {}
		for key in z:
			o[key] = int(z[key])
		zones.append(o)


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
# played as they come, then sound_banks_keep over the marks.
# @orig game:0x800415b8 render_walk+0xad4  status:partial -- sound_banks_keep(2, 0xf1, 0x93, 0x20) over the zones' marks; not the marks of the objects drawn (their type's +2), which ask the view
func step() -> void:
	if player == null:
		return
	var au := KFAudio.get_audio()
	var rec := KFSound.records()
	var p := Vector3i(int(player.get("gx")), int(player.get("gy")), int(player.get("gz")))
	var marks := PackedByteArray()
	marks.resize(SLOTS)
	for z in zones:
		var s := FIRST_SOUND + int(z["sound"])
		var slot := int(rec[s][0]) & 0xFFFF if s < rec.size() else 0xFFFF
		var got := zone(z, p, au.blanks, slot)
		if int(got[0]) >= 0:
			marks[int(got[0])] = 1
		if not (got[1] as Array).is_empty():
			au.play_2d(int(got[1][0]), int(got[1][1]))
	au.keep_banks(marks, FIRST_PAIR, FIRST_SLOT, SLOTS)


# @port engine -- runs the zones at the game's 15 frames a second
func _process(dt: float) -> void:
	if zones.is_empty() or KFGame.modal:
		return
	acc = minf(acc + dt, 0.25)
	while acc >= 1.0 / TICK_HZ:
		acc -= 1.0 / TICK_HZ
		step()
