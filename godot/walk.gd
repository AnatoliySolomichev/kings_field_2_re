class_name KFWalk
extends Node
# render_walk's object loop (0x80040e24): which of the level's objects are
# drawn, as the frame's view_table sees them (view.gd object_seen), and the
# level models' banks the drawn ones and the zones mark.
#
# Every object render_walk would draw by the view -- not of class 0xe9 or
# 0xe5, nor a zone (0x1f, ambient.gd), the sky (0xf0, sky.gd) or a model at
# the eye (0xf2) -- is a node of its own under Objects (tools/level3d.py):
# sNNN standing, dNNN a door, bNNN a tree, fNNN one the level's code frees,
# kNNN a chest or a thing to take or read, lNNN a lift door, a gate or a
# lever. Each rendered frame each is left out of the picture -- its meshes'
# render layers 0, so what shows or hides it besides (doors.gd, loot.gd,
# props.gd) goes on as before -- while the view does not reach it: its +0
# against the byte of its cell, or of the cells about it for +3 & 0xa of 2
# (its type's +0xc), +3 bit 8 drawn regardless. walkNN.json carries the
# first frame's +0 and +3 (tools/level3d.py): a record whose +0 its arm
# zeroes is hidden by its own script, and one that comes to be drawn later
# is drawn wherever it is.
#
# A drawn object marks its type's +2 (7..9 on 113 types; 0xff none), and a
# zone the player is in its sound's; sound_banks_keep(2, 0xf1, 0x93, 0x20)
# takes both after the loop (audio.gd keep_banks) -- at the game's 15 frames.
#
# @exe game

const TICK_HZ := 15.0
const NAMES := ["s", "d", "b", "f", "k", "l"]
const FIRST_PAIR := 0xF1
const FIRST_SLOT := 0x93
const SLOTS := 0x20

var rows := []                  # [slot, +0, +3, x, z, the type's +0xc, its +2]
var meshes := {}                # slot -> its node's meshes
var shown := {}                 # slot -> whether it was drawn this frame
var ambient: KFAmbient
var acc := 0.0


# @port data -- walkNN.json (tools/level3d.py) and each object's node under Objects
func _ready() -> void:
	var player := get_node_or_null("../Player")
	var lv: int = int(player.call("_level")) if player and player.has_method("_level") else 0
	ambient = get_node_or_null("../Ambient") as KFAmbient
	var path := "res://walk%02d.json" % lv
	if not FileAccess.file_exists(path):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		return
	var objs := get_node_or_null("../Objects")
	for r in d.get("objects", []):
		var row := []
		for v in r:
			row.append(int(v))
		rows.append(row)
		if objs == null:
			continue
		var found := []
		for prefix in NAMES:
			var nd := objs.find_child("%s%03d" % [prefix, int(row[0])], true, false)
			if nd != null:
				found.append_array([nd] if nd is MeshInstance3D else [])
				found.append_array(nd.find_children("*", "MeshInstance3D", true, false))
		meshes[int(row[0])] = found


# The test of each object against the frame's view, and its meshes in or out.
# @orig game:0x800412ac render_walk+0x7c8  status:transcribed -- the loop's test for every object of no class of its own (view.gd object_seen, verified); the first frame's +0 and +3; the draw is the node's own
func cull() -> void:
	var v := KFView.frame
	for r in rows:
		var k := int(r[0])
		var seen := v == null or v.object_seen(int(r[3]), int(r[4]), int(r[1]), int(r[2]), int(r[5]))
		if shown.get(k, null) == seen:
			continue
		shown[k] = seen
		for m in meshes.get(k, []):
			(m as VisualInstance3D).layers = 1 if seen else 0


# The marks after the loop: the drawn objects' banks and the zones', then
# sound_banks_keep over the level models' pool.
# @orig game:0x800415b8 render_walk+0xad4  status:transcribed -- sound_banks_keep(2, 0xf1, 0x93, 0x20) over the drawn objects' type +2 and the zones' marks (render_walk+0x84c, 0x80041330)
func step() -> void:
	var marks := PackedByteArray()
	marks.resize(SLOTS)
	for r in rows:
		if shown.get(int(r[0]), true) and int(r[6]) < SLOTS:
			marks[int(r[6])] = 1
	if ambient != null:
		ambient.step(marks)
	KFAudio.get_audio().keep_banks(marks, FIRST_PAIR, FIRST_SLOT, SLOTS)


# @port engine -- the view every rendered frame, the marks at the game's 15 a second
func _process(dt: float) -> void:
	if KFGame.modal:
		return
	cull()
	acc = minf(acc + dt, 0.25)
	while acc >= 1.0 / TICK_HZ:
		acc -= 1.0 / TICK_HZ
		step()
