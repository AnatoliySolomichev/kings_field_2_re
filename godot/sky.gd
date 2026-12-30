extends Node3D
# The sky: render_walk's own path for an object of class 0xf0 (0x80040fac).
#
# While sky_on (0x801aeaea) is set and object_in_view passes, render_walk hands
# model_table[type - 0xdd] to draw_model_at_eye (0x800400ac), which builds a
# matrix from the record's angles, turns it by the view, and sets the
# translation to (0, 0x64, 0) **in view space** -- so the model sits on the eye,
# 100 below it, wherever the player is -- then lights it with the class at
# +0x3b and files every face in the 8-entry side ordering table, which
# frame_end_3d links into the main one at 0x1ffe: behind everything the world
# draws. Levels 0-7 and 9-11 place one, type 265, model 44 of the resident
# bank: a textured dome 1000 across and 1250 high.
# tools/level3d.py writes it as skyNN.gltf with the class's lighting baked in.
#
# The port gets "under everything" the other way round: the dome follows the
# camera, and its shader pushes each vertex out along its own direction to just
# inside the camera's far plane and writes no depth, so it shows only where
# nothing nearer was drawn -- which is what the back of the ordering table
# means. What blends is drawn over it: its materials come first of those Godot
# sorts by distance, where until 2026-12-27 it came last, being about the eye,
# and cut a spell's rays and a creature's wings off at the horizon. The direction is all a projection keeps, so the dome looks the size
# it does in the game.
#
# Class 0xe3 objects switch it. Every frame the interpreter (0x8004a954) asks
# player_in_rect of each one's cell rectangle -- the record's cell, +0x38 by
# +0x39 cells -- and one that holds the player writes its +0x3b to sky_on, so
# the last in slot order wins and the value stays when none does. game_main
# starts it at 1 (0x80035610). On level 0 every zone says 1. The same zone
# writes its +0x3a to zone_view_byte (0x801aeae9, 13 from game_main), how far
# the view reaches in cells (view.gd), which this keeps for player.gd.
#
# @exe game

const LIFT := 0.1                  # 0x64 game units below the eye, in metres
const REACH := 390.0               # just inside the camera's far plane of 400

const SCREEN := preload("res://screen.gd")
const CODE := """
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never;
""" + SCREEN.SHADER + """
uniform sampler2D page : source_color, filter_nearest;
uniform float lift = 0.1;
uniform float reach = 390.0;
uniform float bright = 1.0;
uniform bool lit4 = false;           // scroll.gd LIT4: the light folded into a byte
void vertex() {
	vec3 v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v.y -= lift;
	POSITION = PROJECTION_MATRIX * vec4(normalize(v) * reach, 1.0);
}
void fragment() {
	vec4 c = texture(page, UV);
	if (c.a < 0.5) { discard; }
	ALBEDO = screen(c.rgb * min((lit4 ? COLOR.rgb * COLOR.rgb * 4.0 : COLOR.rgb) * bright, vec3(255.0 / 128.0)));
}
"""

# The two bytes are the game's own, one of each whatever level is in hand: a
# level come into keeps the last one's till a zone of its own is stood in.
static var on := true              # sky_on, 0x801aeaea
static var view_byte := 13         # zone_view_byte, 0x801aeae9: game_main's 13 (0x80035604)
# The sky a change of level is made under. The record render_walk's loop comes
# by, in view and the sky on, is copied to 0x8018faf8 and the word at 0x8018faf4
# points there (0x8004104c); a loop begun with the sky off clears the word
# (0x80040e20). level_load leaves no object its class, the sky's among them, and
# while its change is under way the copy is what is drawn.
static var kept := -1              # the level whose sky's that record is, -1 for none
var seen := true                   # its record's own test, object_in_view, as walk.gd _drawn found it this frame
var drawn := true                  # whether the game's walker has an arm for its faces: not level 25's, F4's alone (IMPROVEMENTS.md 4)
var player: Node3D
var dome: Node3D
var mats: Array[ShaderMaterial] = []   # the dome's, for the brightness
var bright := 1.0                      # draw_model_at_eye's colour code over 0x80 (KFGame.bright)


# @port data -- reads skyNN.json and skyNN.gltf, which tools/level3d.py writes
func _ready() -> void:
	player = get_node_or_null("../Player")
	var lv: int = player._level() if player else 0
	_made(lv)
	_process(0.0)                       # a world is drawn once as it comes in, before any node of it has had its turn: the sky was black for that blank


# @port engine -- level `lv`'s dome, on the shader in CODE
func _made(lv: int) -> void:
	var path := "res://sky%02d.json" % lv
	if not FileAccess.file_exists(path):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		return
	var scene_path := "res://sky%02d.gltf" % lv
	if not d.get("sky", false) or not ResourceLoader.exists(scene_path):
		return
	drawn = bool(d.get("drawn", true))
	dome = (load(scene_path) as PackedScene).instantiate()
	add_child(dome)
	var sh := Shader.new()
	sh.code = CODE
	_swap(dome, sh)


# @port engine -- puts the dome's textures on the shader in CODE
func _swap(n: Node, sh: Shader) -> void:
	if n is MeshInstance3D and n.mesh:
		n.extra_cull_margin = 16384.0
		for i in n.mesh.get_surface_count():
			var m = n.get_active_material(i)
			if not (m is BaseMaterial3D) or m.albedo_texture == null:
				continue
			var s := ShaderMaterial.new()
			s.shader = sh
			s.set_shader_parameter("page", m.albedo_texture)
			s.set_shader_parameter("lift", LIFT)
			s.set_shader_parameter("reach", REACH)
			s.set_shader_parameter("lit4", "_lit4" in m.resource_name)
			s.set_shader_parameter("bright", bright)
			s.render_priority = Material.RENDER_PRIORITY_MIN      # it writes no depth, so Godot draws it with what blends: before all of that
			n.set_surface_override_material(i, s)
			mats.append(s)
	for c in n.get_children():
		_swap(c, sh)


# Opcode 0xe3's arm for the zone in slot k of the table (interpret.gd calls
# it as the walk comes to it): the player in its cells, its height not asked,
# its +0x3a to zone_view_byte and its +0x3b to sky_on. [the two bytes], or []
# out of it.
# @orig game:0x8004a954 object_interpreter+0x3944  status:verified -- opcode 0xe3's arm, 450 of 450 cases of the game's own over the zones of levels 0, 3 and 7, their bytes strewn (tools/against.py)
static func zone_arm(k: int, px: int, pz: int) -> Array:
	if not KFObjects.player_in_rect(px, pz, KFObjTable.s32(k, 0x14) >> 11,
			KFObjTable.s32(k, 0x1C) >> 11, KFObjTable.u8(k, 0x38), KFObjTable.u8(k, 0x39)):
		return []
	return [KFObjTable.u8(k, 0x3A), KFObjTable.u8(k, 0x3B)]


# @port engine -- zone_arm's two bytes into this node's fields
func zone(k: int, px: int, pz: int) -> void:
	var got := zone_arm(k, px, pz)
	if not got.is_empty():
		view_byte = int(got[0])
		on = int(got[1]) != 0


# @orig game:0x80040fac render_walk+0x4c8  status:verified -- class 0xf0: drawn only while sky_on and its record's +0x38 by +0x39 cells are in view (walk.gd _drawn), which until 2026-12-26 only the table's mark knew: tools/worldframe.py, the picture after every frame against the game's own render_walk, 60 830 of 60 830 frames over 28 levels; framecheck.gd
# @orig game:0x800415cc render_walk+0xae8  status:verified -- the copy kept, drawn while level_change_busy is 1 and the phase past 0: tools/worldframe.py --only through, the picture of 160 frames of a change under way, 28 of them with it
# @orig game:0x800400ac draw_model_at_eye  status:transcribed -- the dome on the eye; the shader in CODE is its view-space (0, 0x64, 0) and the far ordering table
func _process(_dt: float) -> void:
	var over := KFGame.level_change_busy == 1 and KFGame.level_change_phase > 0
	if over and dome == null and kept >= 0:
		_made(kept)
	if dome == null:
		return
	if KFGame.bright() != bright:      # the colour word draw_model_at_eye hands the GTE
		bright = KFGame.bright()
		for s in mats:
			s.set_shader_parameter("bright", bright)
	dome.visible = (kept >= 0 if over else on and seen) and (drawn or KFGame.enhanced)
	var cam := get_viewport().get_camera_3d()
	if cam:
		global_transform = Transform3D(Basis(), cam.global_position)
