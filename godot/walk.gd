class_name KFWalk
extends Node
# render_walk's object loop (0x80040e24): which of the level's objects are
# drawn, as the frame's view_table sees them (view.gd object_seen), and the
# level models' banks the drawn ones and the zones mark.
#
# Every object render_walk would draw by the view -- not of class 0xe9 or
# 0xe5, nor a zone (0x1f, ambient.gd) or the sky (0xf0, sky.gd); level 4's
# backdrop (0xf2) by its own test, object_in_view -- is a node of its own
# under Objects (tools/level3d.py):
# sNNN standing, dNNN a door, bNNN a tree, fNNN one the level's code frees,
# kNNN a chest or a thing to take or read, lNNN a lift door, a gate or a
# lever -- and a node loot.gd makes for a slot as the game runs, a copy of a
# template named for the slot (a drop, a pedestal's key, a thing a level's
# code makes), taken in as it enters the tree (_added): render_walk draws
# every record of the table by the same loop. Each rendered frame each is
# left out of the picture -- its meshes'
# render layers 0, so what shows or hides it besides (doors.gd, loot.gd,
# props.gd) goes on as before -- while the view does not reach it: its +0
# against the byte of its cell, or of the cells about it for +3 & 0xa of 2
# (its type's +0xc), +3 bit 8 drawn regardless.
#
# **Its record as it stands**, out of the port's object table (objtable.gd,
# the game's own layout, which loot.gd brings up to date once a frame of the
# game): a thing a chest gives, hidden by its +0 until it comes out, is left
# out of the view while it is hidden and drawn only where the view reaches
# once it is out -- where this read the first frame's +0 and +3 off
# walkNN.json, so that a record hidden at first was never asked of the view
# at all, and drawn wherever it stood.
#
# A drawn object marks its type's +2 (7..9 on 113 types; 0xff none), and a
# zone the player is in its sound's; sound_banks_keep(2, 0xf1, 0x93, 0x20)
# takes both after the loop (audio.gd keep_banks) -- at the game's 15 frames.
#
# @exe game

const NAMES := ["s", "d", "b", "f", "k", "l"]
const FIRST_PAIR := 0xF1
const FIRST_SLOT := 0x93
const SLOTS := 0x20

const EFFECTS := preload("res://effects.gd")   # object_of
var split := {}                 # walkNN.json's: slot -> how many surfaces each object of its model has
var types := []                 # type -> [its +0xc, its +2], the level's 332 rows
var meshes := {}                # slot -> its node's meshes
var shown := {}                 # slot -> whether it was drawn this frame
var wanted := {}                # slot -> whether the view has it, its model in memory or not
var ambient: KFAmbient
var coll: KFCollision           # the player's: the grid's classes and tile_look
var lit := {}                   # slot -> what its meshes were last lit by
var objs: Node                  # ../Objects, under which every object node stands
var made := {}                  # slot -> true for a node made as the game runs
var rates := {}                 # slot -> the GPU's rate its meshes are drawn at, -1 opaque
var bases := {}                 # slot -> [[mesh, surface, its own material]], kept once it goes semi

var parts := {}                 # slot -> a mesh for each object of its model, when it has several
var part := {}                  # slot -> which of them its node has

const SKIPPED := [0xE9, 0xE5, 0x1F, 0xF0]   # not drawn here: never, a zone (ambient.gd), the sky (sky.gd)
const MO_COUNT := 428                 # MO.T's entries, after which anim.py numbers MOF.T's
const SKY := 0xF0                    # the sky's class
const SKY_NODE := preload("res://sky.gd")
const BACKDROP := 0xF2               # drawn by its own test (object_in_view) and draw_model_lit


# @port data -- walkNN.json's type rows (tools/level3d.py), the object table, and each object's node under Objects
func _ready() -> void:
	var player := get_node_or_null("../Player")
	var lv: int = int(player.call("_level")) if player and player.has_method("_level") else 0
	ambient = get_node_or_null("../Ambient") as KFAmbient
	if player != null and player.get("coll") is KFCollision:
		coll = player.get("coll")
	KFObjTable.ensure(lv)
	var path := "res://walk%02d.json" % lv
	if FileAccess.file_exists(path):
		var d = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(d) == TYPE_DICTIONARY:
			for t in d.get("types", []):
				types.append([int(t[0]), int(t[1])])
			split = d.get("parts", {})
	objs = get_node_or_null("../Objects")
	if objs != null:
		_find(objs)
		for k in split:
			_part(int(k), split[k])
	get_tree().node_added.connect(_added)


# Every node named for its slot -- a letter of NAMES and three digits -- and
# the meshes under it.
# @port engine -- the objects' nodes, by their names
func _find(n: Node) -> void:
	for c in n.get_children():
		var nm := str(c.name)
		if nm.length() == 4 and nm[0] in NAMES and nm.substr(1).is_valid_int():
			var k := nm.substr(1).to_int()
			var found: Array = meshes.get(k, [])
			if c is MeshInstance3D:
				found.append(c)
			found.append_array(c.find_children("*", "MeshInstance3D", true, false))
			meshes[k] = found
		else:
			_find(c)


# A node's surfaces parted into a mesh for each object of its model, by how
# many surfaces each has (tools/level3d.py parts_of), each surface with the
# material it has by now (scroll.gd's).
# @port engine -- a model of several objects, one mesh each
func _part(k: int, counts: Array) -> void:
	if not meshes.has(k) or (meshes[k] as Array).size() != 1:
		return
	var mi := meshes[k][0] as MeshInstance3D
	var out := []
	var at := 0
	for n in counts:
		var own := ArrayMesh.new()
		for i in range(at, mini(at + int(n), mi.mesh.get_surface_count())):
			own.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mi.mesh.surface_get_arrays(i), [], {}, KFAnim.custom_of(mi.mesh, i))
			own.surface_set_material(own.get_surface_count() - 1, mi.get_active_material(i))
		at += int(n)
		out.append(own)
	parts[k] = out
	part[k] = -1


# The object of its model each record is drawn as: draw_model_plain and
# draw_model_lit take its +1 from 0x80 up for the object's number (a door shut
# 0x80, on the move 0x81, open 0x82; a gate of level 7's asleep and awake).
# Until 2026-12-26 the port drew every object of such a model at once.
# @orig game:0x8003ee30 draw_model_plain+0xae4  status:verified -- an object's own from its +1: tools/worldframe.py, every model the game's own render_walk draws against the triangles and the reach of the node's mesh, 60 830 of 60 830 frames over 28 levels; framecheck.gd
func _parted() -> void:
	for k in parts:
		var now: int = EFFECTS.object_of(KFObjTable.u8(int(k), 1), (parts[k] as Array).size())
		if int(part[k]) == now or not meshes.has(k):
			continue
		part[k] = now
		var mi := meshes[k][0] as MeshInstance3D
		for i in mi.get_surface_override_material_count():
			mi.set_surface_override_material(i, null)
		mi.mesh = parts[k][now]
		bases.erase(k)                     # its surfaces are others: semi-transparent again if it was
		rates.erase(k)


# A node made for a slot after the level came up -- loot.gd duplicates a
# template and names the copy for its slot -- in place of whatever of that
# slot's has gone or is going (_prune), and drawn and lit afresh.
# @port engine -- the objects' nodes made at run time, by their names
func _added(n: Node) -> void:
	if objs == null or not objs.is_ancestor_of(n):
		return
	var nm := str(n.name)
	if nm.length() != 4 or not (nm[0] in NAMES) or not nm.substr(1).is_valid_int():
		return
	var k := nm.substr(1).to_int()
	var found: Array = []
	for m in meshes.get(k, []):
		if _alive(m):
			found.append(m)
	if n is MeshInstance3D:
		found.append(n)
	found.append_array(n.find_children("*", "MeshInstance3D", true, false))
	meshes[k] = found
	made[k] = true
	shown.erase(k)
	lit.erase(k)


# Whether a mesh is still there and not on its way out: freed, or under a
# node queue_free has marked (loot.gd frees a slot's node when it makes its
# next).
# @port helper -- a node's life, by Godot's
func _alive(m) -> bool:
	if not is_instance_valid(m):
		return false
	var p: Node = m
	while p != null:
		if p.is_queued_for_deletion():
			return false
		p = p.get_parent()
	return true


# The meshes of the nodes gone, out of the lists; a slot with none left goes.
# @port engine -- the objects' nodes freed as the game runs
func _prune() -> void:
	var gone := []
	for k in meshes:
		var keep: Array = (meshes[k] as Array).filter(func(m): return _alive(m))
		if keep.size() != (meshes[k] as Array).size():
			if keep.is_empty():
				gone.append(k)
			else:
				meshes[k] = keep
				bases.erase(k)                 # made again from the ones left, if it goes semi
				rates.erase(k)
	for k in gone:
		meshes.erase(k)
		wanted.erase(k)
		shown.erase(k)
		lit.erase(k)
		made.erase(k)
		rates.erase(k)
		bases.erase(k)


# Whether render_walk would draw record k by the view, as the table holds it:
# a record of class 0xf2 by object_in_view over its place and its +0x38,
# +0x39 (0x80040e9c), any other by the view's byte (object_seen).
# @port helper -- object_seen over the record's +0, +3, place and its type's +0xc, or object_in_view for class 0xf2
func seen(k: int, v) -> bool:
	var typ := KFObjTable.u16(k, 6)
	var op := KFObjTable.u8(k, 4)
	if typ == 0xFF or typ >= types.size() or op in SKIPPED:
		return false
	if v == null:
		return true
	if op == BACKDROP:
		return KFView.object_in_view(KFObjTable.s32(k, 0x14), KFObjTable.s32(k, 0x1C),
			KFObjTable.u8(k, 0x38), KFObjTable.u8(k, 0x39), v.eye_cx, v.eye_cz)
	return v.object_seen(KFObjTable.s32(k, 0x14), KFObjTable.s32(k, 0x1C), KFObjTable.u8(k, 0),
		KFObjTable.u8(k, 3), int(types[typ][0]))


# The objects drawn, in their order, each asking for a pose as draw_model_plain
# and draw_model_lit have it ask: its +1 under 0x80 is an animation.
# @orig game:0x8003ee44 draw_model_plain+0xaf8  status:transcribed -- model_animate asked for a record's word +0x20; which are drawn cull's, the slots posecache.gd's
func ask_poses() -> void:
	for k in KFObjTable.COUNT:
		if not shown.get(k, false) or KFObjTable.u8(k, 1) >= 0x80:
			continue
		var typ := KFObjTable.u16(k, 6)
		KFPoseCache.ask(KFPoseCache.OBJECT + k, typ + 0x100,
			KFAnim.moves(typ + 0x80 if typ < 300 else MO_COUNT + 0x20 * KFModels.level_block() + typ - 300))


# Whether the model of record k's type is in memory: model_ptr(model_of_type).
# @port helper -- models.gd here, by the type
func model_here(k: int) -> bool:
	if not KFModels.on and KFModels.told == null:
		return true
	var model := KFModels.of_type(KFObjTable.u16(k, 6))
	return KFModels.here(model) and k >= int(KFModels.told_from.get(model, 0))


# The test of each object against the frame's view, and its meshes in or out.
# @orig game:0x800412ac render_walk+0x7c8  status:verified -- the loop's test for every object of no class of its own (view.gd object_seen), over the record as the port's table holds it, and nothing else drawn: tools/worldframe.py, the picture after every frame against the game's own render_walk, 60 830 of 60 830 frames over 28 levels; framecheck.gd
func cull() -> void:
	var v := KFView.frame
	for k in meshes:
		var on := seen(int(k), v)
		wanted[k] = on
		on = on and model_here(int(k))
		if shown.get(k, null) == on:
			continue
		shown[k] = on
		for m in meshes[k]:
			(m as VisualInstance3D).layers = 1 if on else 0


# The mark render_walk leaves on what it drew: every record with a type has
# its +3 bit 0x80 taken off as the loop comes to it, and put on again once its
# model has been handed to a draw -- what a door's arm looks at the frame
# after (doors.gd swing_step and double_step: the depth, +0xe, by the side the
# player is on). A free slot, its type 0xff, keeps the bit it had; so does not
# one whose model is not in memory (models.gd), which is not drawn.
# @orig game:0x80040e3c render_walk+0x358  status:verified -- the bit off and on: tools/worldframe.py, the object table after every frame of the game's own loop and its render_walk, 60 830 of 60 830 frames over 28 levels; framecheck.gd
# @orig game:0x8004104c render_walk+0x568  status:verified -- the sky's record kept as the loop comes by it, and let go of (0x80040e08) by one that begins with the sky off: the same check's --only through, 28 frames of a change under way that draw it and 132 that do not
func _drawn() -> void:
	var v := KFView.frame
	var sky := get_node_or_null("../Sky")
	if not SKY_NODE.on:
		SKY_NODE.kept = -1
	for k in KFObjTable.COUNT:
		if KFObjTable.u16(k, 6) == 0xFF:
			continue
		var b := KFObjTable.u8(k, 3)
		var on := false
		if KFObjTable.u8(k, 4) == SKY:
			on = sky != null and bool(sky.get("on")) and (v == null or KFView.object_in_view(KFObjTable.s32(k, 0x14),
				KFObjTable.s32(k, 0x1C), KFObjTable.u8(k, 0x38), KFObjTable.u8(k, 0x39), v.eye_cx, v.eye_cz))
			if sky != null:
				sky.set("seen", on)
			if on:
				SKY_NODE.kept = KFObjTable.level
		else:
			on = seen(k, v) and model_here(k)
		var now := b & 0x7F | (0x80 if on else 0)
		if now != b:
			KFObjTable.put(k, 3, 1, now)


# render_walk's object loop's light, worked out at the draw as the game works
# it (KFLight.object_light past the cell's class): each object node's from
# its record as the table holds it -- its floor (+0), +3, second class (+5),
# how far (+0x10) and angles -- into its meshes (KFLight.apply), whenever any
# of those, its cell's class or the light table changes: a door's turn, a
# fade, a second class. tools/level3d.py gives the nodes the models' raw
# normals; what it bakes into the vertices is left for no light table.
# @port engine -- the objects' nodes lit as render_walk lights them, a frame of the game at a time
func light() -> void:
	if coll == null or coll.look.is_empty():
		return
	for k in meshes:
		if KFObjTable.u16(int(k), 6) == 0xFF:
			continue
		var cls := KFLight.cell_class(coll, KFObjTable.s32(int(k), 0x14), KFObjTable.s32(int(k), 0x1C),
			KFObjTable.u8(int(k), 0))
		var key := [KFLightTable.gen, cls, KFObjTable.u8(int(k), 3), KFObjTable.u8(int(k), 5),
			KFObjTable.s16(int(k), 0x10), KFObjTable.u16(int(k), 0x24), KFObjTable.u16(int(k), 0x26),
			KFObjTable.u16(int(k), 0x28)]
		if lit.get(k) == key:
			continue
		lit[k] = key
		# class 0xf2 goes to draw_model_lit whatever its +3 (0x80041440): the
		# first class record 0's, turned by its angles
		var f3 := int(key[2])
		if KFObjTable.u8(int(k), 4) == BACKDROP:
			f3 = (f3 & ~0x40) | 8
		var l: Array = KFLight.object_light(coll.look, coll, cls, f3, int(key[3]),
			int(key[4]), [key[5], key[6], key[7]])
		KFLight.apply(meshes[k], l[1] if l[0] == "plain" else KFLight.unfogged(l[1]))


# The objects drawn semi-transparent while their +2 asks for it: render_walk
# hands +2 to draw_model_lit and draw_model_plain as the draw flags, whose
# walker they pick by it (light.gd semi_rate: bit 4 every primitive at the
# GPU's rate +2 & 3 -- a fade's 5 adds -- bit 0x40 the near one, else the
# plain one); the meshes' materials their twins at that rate (scroll.gd
# semi_of), or their own again. What a scene, a seal or a pedestal fades
# out goes so (+2 5 with +5 0x32 and +0x10 climbing).
# @orig game:0x800414a4 render_walk+0x9c0  status:verified -- an object's +2 as draw_model_lit's and draw_model_plain's draw flags, its walker by light.gd semi_rate, and its place, turn, scale and light: tools/worldframe.py, the picture after every frame against the game's own render_walk, 60 830 of 60 830 frames over 28 levels; framecheck.gd
func semi() -> void:
	var scroll := get_node_or_null("../Scroll")
	if scroll == null or not scroll.has_method("semi_of"):
		return
	for k in meshes:
		if KFObjTable.u16(int(k), 6) == 0xFF:
			continue
		var rate := KFLight.semi_rate(KFObjTable.u8(int(k), 2))
		if int(rates.get(k, -1)) == rate:
			continue
		rates[k] = rate
		if not bases.has(k):
			var b := []
			for m in meshes[k]:
				var mi := m as MeshInstance3D
				if mi == null or mi.mesh == null:
					continue
				for i in mi.mesh.get_surface_count():
					b.append([mi, i, mi.get_active_material(i)])
			bases[k] = b
		for b in bases[k]:
			var bm = b[2]
			if bm is ShaderMaterial and rate >= 0:
				bm = scroll.call("semi_of", bm, rate)
			(b[0] as MeshInstance3D).set_surface_override_material(int(b[1]), bm)


var marked := PackedByteArray()  # the marks of the last frame drawn


# The marks after the loop: the drawn objects' banks and the zones', then
# sound_banks_keep over the level models' pool.
# @orig game:0x800415b8 render_walk+0xad4  status:verified -- the marks, frame for frame: tools/worldframe.py, the picture after every frame against the game's own render_walk, 60 830 of 60 830 frames over 28 levels; framecheck.gd; sound_banks_keep(2, 0xf1, 0x93, 0x20) over the drawn objects' type +2 and the zones' marks (render_walk+0x84c, 0x80041330)
func step() -> void:
	var marks := PackedByteArray()
	marks.resize(SLOTS)
	for k in meshes:
		if not wanted.get(k, false):
			continue
		var typ := KFObjTable.u16(int(k), 6)
		if typ < types.size() and int(types[typ][1]) < SLOTS:
			marks[int(types[typ][1])] = 1
	if ambient != null:
		ambient.step(marks)
	marked = marks
	keep_models()
	KFAudio.get_audio().keep_banks(marks, FIRST_PAIR, FIRST_SLOT, SLOTS)


# The models of what the view has: the objects' by their type, and the
# level's own 32 (models.gd keep).
# @orig game:0x80041544 render_walk+0xa60  status:verified -- models_keep's two calls after the object loop with the marks render_walk makes (0x80041320), a type from 300 up the level's own: the marks those of the banks, frame for frame (render_walk+0xad4), the routine tools/models.py's
func keep_models() -> void:
	if not KFModels.on:
		return
	var flat := PackedByteArray()
	flat.resize(0x118)
	var own := PackedByteArray()
	own.resize(0x20)
	for k in meshes:
		if not wanted.get(k, false):
			continue
		var typ := KFObjTable.u16(int(k), 6)
		if typ < flat.size():
			flat[typ] = 1
		elif typ >= 300 and typ < 300 + own.size():
			own[typ - 300] = 1
	KFModels.keep(0, 0x80, 0x100, flat, flat.size())
	var block := KFModels.level_block()
	KFModels.keep(1, 0x20 * block, KFModels.LEVEL + 0x20 * block, own, own.size())


# @port engine -- the view every rendered frame; the light, the walkers and the marks are render_step's
func _process(_dt: float) -> void:
	_prune()
	if KFGame.modal:
		return
	cull()


# render_walk's object loop a game frame, as player.gd's render_frame calls
# it -- in the frames a routine holds too, which draw through render_frame_bare
# (a scene's fade shows in the light): each object's light and walker, then
# the marks for the banks.
# @port engine -- render_walk's objects' state a game frame (cull, _drawn, _parted, light, semi, step)
func render_step() -> void:
	cull()
	_drawn()
	_parted()
	light()
	semi()
	step()
