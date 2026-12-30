class_name KFProps
extends Node3D
# What render_walk draws against hand_matrix -- the view's pitch alone, so
# upright and facing the eye's yaw: the flames, the extra models a level places
# itself (tools/props.py), and the objects whose type's +3 has 0x40, the trees
# (tools/level3d.py builds each as a node of its own, bNNN, under Objects).
#
# level_load hands level_props_init (0x80043a08) block 4 of FDAT entry 3n+1:
# 128 records unpacked into level_props (0x80182968), each a cell and an
# offset made a world position, the height collide_at_cell finds there on the
# layer +2 names with the record's +14 added, and a random first frame of its
# +3. render_walk walks them every frame (0x800418e4): a prop that is not lit
# is drawn by draw_model_plain while view_bits_at agrees with +2, the frame +
# 0x80 as the TMD object to draw -- model 40, 41 or 42, four objects each, a
# flame of three or four frames -- against hand_matrix, which view_pose_set
# makes the view's pitch alone, so the flame turns to the eye's yaw and stands
# upright; then the frame steps when props_clock is a multiple of +4, back to
# 0 at +3, and props_clock goes on by one. The draw blends the model's light
# wholly to class 54 and adds it to what is behind (flags 5); class 54 is past
# the 48 the darkness and the light blend and its near and far put it past
# the depth cue, so a flame shows at full strength however far and however
# dark. tools/level3d.py bakes the models so (props.gltf).
#
# The view test is the frame's view_table (view.gd, KFView.frame), so a flame
# behind a wall the shade clears, or past the view's reach, is not drawn.
# What is not here: the lit path (id bit 0x8000: an identity matrix, class
# 0x3c, rate 3) -- none on the disc is lit.
#
# @exe game

const LIT_BIT := 0x8000
const EFFECTS := preload("res://effects.gd")   # hand_basis, hand_matrix as the world sees it
const MODEL_BASE := 0x28
const SEE_THROUGH := 0.4   # IMPROVEMENTS.md 1: the share of a flame added with F4 on

var table := []        # the live records, as level_props_init leaves them
var holders := []      # one node a prop, its frames' nodes under it
var drawn := []        # the frame each prop was drawn at, the last frame
var bills := []        # the trees' nodes, bNNN
var flame_mats := []   # the flames' "_add" materials, which the switch dims
var see_through := false   # the switch as the materials have it
static var clock := 0  # props_clock (0x80182964), which a change of level leaves
var camera: Node3D


# @port data -- reads props.json and the PropModels templates, and lays the level's props out
func _ready() -> void:
	camera = get_node_or_null("../Player/Camera")
	var player := get_node_or_null("../Player")
	var lv: int = int(player.call("_level")) if player and player.has_method("_level") else 0
	var coll = player.get("coll") if player else null
	var objs := get_node_or_null("../Objects")
	if objs:
		for n in objs.find_children("b*", "Node3D", true, false):
			if str(n.name).length() == 4 and str(n.name).substr(1).is_valid_int():
				bills.append(n)
	_near_trees(KFGame.enhanced)
	if not FileAccess.file_exists("res://props.json"):
		_draw_all()
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://props.json"))
	if typeof(d) != TYPE_DICTIONARY:
		return
	var templates := {}
	var models := get_node_or_null("../PropModels")
	if models:
		for n in models.get_children():
			if n is Node3D and str(n.name).begins_with("p"):
				templates[str(n.name)] = n
				(n as Node3D).visible = false
				blend_modes(n)
				for mi in [n] + n.find_children("*", "MeshInstance3D", true, false):
					if mi is MeshInstance3D and (mi as MeshInstance3D).mesh:
						for s in (mi as MeshInstance3D).mesh.get_surface_count():
							var m = (mi as MeshInstance3D).mesh.surface_get_material(s)
							if m is BaseMaterial3D and not flame_mats.has(m):
								flame_mats.append(m)
	for r in d.get("levels", {}).get(str(lv), []):
		var rec := init_record(r, coll as KFCollision, KFRand.rand())
		var holder := Node3D.new()
		holder.position = Vector3(float(rec["x"]) / 1000.0, -float(rec["y"]) / 1000.0,
			-float(rec["z"]) / 1000.0)
		add_child(holder)
		var model := (int(rec["id"]) & 0x7FFF) + MODEL_BASE
		for k in 4:
			var tn: Node3D = templates.get("p%03d_%d" % [model, k])
			var made: Node3D = (tn.duplicate() as Node3D) if tn else Node3D.new()
			made.visible = false
			made.transform = Transform3D.IDENTITY
			holder.add_child(made)
		table.append(rec)
		holders.append(holder)
		drawn.append(int(rec["frame"]))
	_draw_all()


# A prop's view mask (+2) as a level's code writes it -- level 26's flames,
# lit by its entry 5 and its damage hook: drawn while the view's bits at its
# place meet it.
# @port engine -- the levels' code's +2 into the port's table of props
func set_mask(i: int, v: int) -> void:
	if i >= 0 and i < table.size():
		table[i]["mask"] = v & 0xFF


# @port engine -- world_shift's loop over the props, 0x80017c18: their records, and here their nodes
func shifted(by: Vector3i) -> void:
	for i in table.size():
		var r: Dictionary = table[i]
		r["x"] = int(r["x"]) + by.x
		r["y"] = int(r["y"]) + by.y
		r["z"] = int(r["z"]) + by.z
		(holders[i] as Node3D).position = Vector3(float(r["x"]), -float(r["y"]), -float(r["z"])) / 1000.0


# level_props_init's unpack of one record: the place, the height
# collide_at_cell finds on the layer +2 names and the record's +14, and the
# first frame, `rnd` * +3 >> 15 -- rand(), here Godot's.
# @orig game:0x80043a08 level_props_init  status:verified -- tools/props.py check, 54 of 54 fields against RAM; the heights 9 of 9 against a1's own table (the self-test); the first frame drawn from Godot's randi, not the BIOS's rand
static func init_record(r: Dictionary, coll: KFCollision, rnd: int) -> Dictionary:
	var mask := int(r["mask"])
	var x := int(r["x"])
	var z := int(r["z"])
	var y := int(r["dy"])
	if coll != null:
		y += coll.at_cell(mask, x, z, 0, 0)      # no width and no height, as level_props_init asks
	return {"id": int(r["id"]), "mask": mask, "frames": int(r["frames"]),
		"period": int(r["period"]), "frame": (rnd * int(r["frames"])) >> 15,
		"x": x, "y": y, "z": z}


# render_walk's last loop, a frame: each prop drawn at its frame -- into
# `shown` -- then stepped when the clock is a multiple of its +4 (div, so the
# clock signed), back to 0 at +3; the clock after.
# @orig game:0x800418e4 render_walk+0xe00  status:verified -- the frames and props_clock: tools/props.py walk_check, 210 of 210 runs of the game's own over 21 snapshots, the calls and all of RAM but the stack; the self-test this to it; the draw is _draw_all's
static func tick(t: Array, c: int, shown: Array) -> int:
	shown.clear()
	var signed := c - 0x100000000 if c & 0x80000000 else c
	for r in t:
		shown.append(int(r["frame"]))
		var p := int(r["period"])
		if p != 0 and signed % p == 0:
			r["frame"] = (int(r["frame"]) + 1) & 0xFF
			if int(r["frame"]) >= int(r["frames"]):
				r["frame"] = 0
	return (c + 1) & 0xFFFFFFFF


# @port engine -- the props drawn every rendered frame; their clock is render_step's
func _process(_dt: float) -> void:
	_draw_all()


# render_walk's last loop's clock, a game frame's, as player.gd's
# render_frame calls it.
# @port engine -- the props' loop a game frame
func render_step() -> void:
	if not table.is_empty():
		clock = tick(table, clock, drawn)


# Each prop as draw_model_plain puts it: the frame's TMD object, at its place,
# turned by hand_matrix -- rot_matrix_x of the view's pitch -- so in the world
# it stands upright and faces the eye's yaw, the view's roll kept (effects.gd
# hand_basis); and each tree the same way, its angles zeroed (render_walk,
# 0x800413c4).
# A prop that is not lit is drawn only while the frame's view_table byte at
# its place has a bit of its +2 (KFView.frame; everything without one).
# @orig game:0x8003e34c draw_model_plain  status:partial -- a prop's frame object and a tree at their places, turned by hand_matrix (effects.gd hand_basis, verified); a tree's light walk.gd works out at the draw, a prop's is baked (class 54)
# @orig game:0x800413c4 render_walk+0x8e0  status:verified -- a type with +3 bit 0x40: the angles zeroed and hand_matrix the matrix: tools/worldframe.py, the picture after every frame against the game's own render_walk, 60 830 of 60 830 frames over 28 levels; framecheck.gd
# @orig game:0x80041988 render_walk+0xea4  status:verified -- the view's test, view_bits_at & +2: tools/props.py walk_check, the game's own loop with the view's answer at random; the table is view.gd's
func _draw_all() -> void:
	if KFGame.enhanced != see_through:
		_see_through(KFGame.enhanced)
	var yaw := Basis.IDENTITY
	if camera and camera.is_inside_tree():
		var pl := camera.get_parent()
		var pitch := int(pl.call("view_angles")[0]) if pl and pl.has_method("view_angles") else 0
		yaw = EFFECTS.hand_basis(camera.global_basis.orthonormalized(), pitch)
	var v := KFView.frame
	for i in holders.size():
		var h: Node3D = holders[i]
		h.basis = yaw
		if i < table.size():
			var r: Dictionary = table[i]
			h.visible = v == null or (int(r["id"]) & LIT_BIT) != 0 \
				or (v.bits_at(int(r["x"]), int(r["z"])) & int(r["mask"])) != 0
		var f := int(drawn[i]) if i < drawn.size() else 0
		for k in h.get_child_count():
			(h.get_child(k) as Node3D).visible = k == f
	for b in bills:
		(b as Node3D).basis = yaw


# IMPROVEMENTS.md 1, the port's own: with the switch on (F4) a flame is added
# at SEE_THROUGH of its strength -- see-through, the way the port's first
# build showed it by mistake, which a player liked -- and at the game's full
# strength with it off.
# @port engine -- the improvements switch's see-through flames, not the game's
func _see_through(on: bool) -> void:
	see_through = on
	for m in flame_mats:
		(m as BaseMaterial3D).albedo_color = Color(1.0, 1.0, 1.0, SEE_THROUGH if on else 1.0)
	_near_trees(on)


# The console's GPU draws no face taller than 511 dots (effects.gd faced),
# and a tree stands flat before the eye, all its faces as near and as large:
# sixteen of 768 units a side, gone inside 300 units of the eye, or one of
# 3072 (types 328 to 330), gone inside 1200. scroll.gd's shader asks it of each
# with the side given here; none with the improvements on (IMPROVEMENTS.md 5).
# @port engine -- the GPU's largest face, for the trees
func _near_trees(stay: bool) -> void:
	for b in bills:
		for mi in [b] + (b as Node3D).find_children("*", "MeshInstance3D", true, false):
			if mi is MeshInstance3D and (mi as MeshInstance3D).mesh != null:
				var at := (mi as MeshInstance3D).mesh.get_faces()
				var side := (at[0] - at[1]).abs().max((at[1] - at[2]).abs()) * 1000.0 if at.size() > 2 else Vector3.ZERO
				(mi as MeshInstance3D).set_instance_shader_parameter("face", 0.0 if stay else side.y)


# The GPU's rates, for a model drawn by Godot's own materials rather than the
# world's shader (the props, the effects, the thing in hand): what
# tools/level3d.py names "_add" (rates 1 and 3) is added to what is behind,
# "_sub" (rate 2) taken from it, and neither writes depth -- the PlayStation
# has none, and a flame's two sheets, 16 units apart, both add where they
# overlap. A semi texel's share is the texture's alpha (rtim.page4).
# @port engine -- the semi-transparency rate as a Godot blend mode
static func blend_modes(n: Node) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var mi := n as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var m = mi.mesh.surface_get_material(i)
			if not (m is BaseMaterial3D):
				continue
			var bm := m as BaseMaterial3D
			if bm.resource_name.ends_with("_add"):
				bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
				bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			elif bm.resource_name.ends_with("_sub"):
				bm.blend_mode = BaseMaterial3D.BLEND_MODE_SUB
				bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for c in n.get_children():
		blend_modes(c)
