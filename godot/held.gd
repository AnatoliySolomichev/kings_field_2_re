extends Node3D
# The hand and weapon, while the player swings: draw_held_item (0x8003df50).
#
# It returns at once while the swing clock (0x801b25a4) is -1, so the weapon
# is seen only in a swing. Otherwise it draws model_table[0x20] -- FDAT.T
# entry 0x62 + the weapon, which sub_8002bdc0 installs when it is equipped --
# straight into the camera's space: no view matrix, the weapon record's +0x3c
# as RotMatrix's angles and its +0x34..+0x38 as the translation. The model is
# animated like a creature's (model_animate, anim.gd) by the swing's phase
# (0x801b25ae) and clock.
#
# RotMatrix is Rx Ry Rz with the textbook matrices; with Y and Z flipped into
# Godot's axes that is Rx(a) Ry(-b) Rz(-c), and the translation (x, -y, -z).
#
# @exe game

const WEAPON_KEY := 0x10000      # tools/anim.py files a weapon's model here

var player: Node
var skins := {}                  # weapon -> KFAnim skin
var nodes := {}                  # weapon -> its node, out of heldNN.gltf
var bright := 1.0                # the colour code draw_held_item hands the GTE, over 0x80 (KFGame.bright)
var lit := {}                    # weapon -> [its meshes, the key it was last lit with]


# @port engine -- takes each weapon's node out of heldNN.gltf and hides it
func _ready() -> void:
	player = get_node_or_null("../..")      # Held -> Camera -> Player
	var models := get_node_or_null("HeldModels")
	if models == null:
		return
	for n in models.get_children():
		if n is Node3D and str(n.name).begins_with("w"):
			var w := int(str(n.name).substr(1))
			var nd := n as Node3D
			models.remove_child(nd)
			add_child(nd)
			nd.visible = false
			KFProps.blend_modes(nd)        # the rates, as the GPU blends them
			nodes[w] = nd


# @orig game:0x8003df50 draw_held_item  status:verified -- up while the swing's clock is not -1, which weapon, phase and clock after every frame (tools/worldframe.py, framecheck.gd _flat: 32384 of 32384 frames over 28 levels), the place and the turn hand_transform's, the light _light's
func _process(_dt: float) -> void:
	if player == null or KFWeapon.records.is_empty():
		return
	var w := int(player.get("weapon_id"))
	var ws: Dictionary = player.get("wstate")
	for k in nodes:
		(nodes[k] as Node3D).visible = false
	if not nodes.has(w) or ws == null or int(ws["clock"]) == -1:
		return
	var nd: Node3D = nodes[w]
	if not skins.has(w):
		var sk := KFAnim.skin(nd, WEAPON_KEY + w, KFPoseCache.HELD)
		if sk.is_empty():
			return
		skins[w] = sk
	var rec: PackedByteArray = KFWeapon.records[w]
	nd.transform = hand_transform(Vector3i(KFWeapon.u16(rec, 0x3C), KFWeapon.u16(rec, 0x3E),
		KFWeapon.u16(rec, 0x40)), Vector3i(KFWeapon.s16(KFWeapon.u16(rec, 0x34)),
		KFWeapon.s16(KFWeapon.u16(rec, 0x36)), KFWeapon.s16(KFWeapon.u16(rec, 0x38))))
	KFAnim.animate(skins[w], int(ws.get("phase", 0)), int(ws["clock"]))
	_light(w)
	if KFGame.bright() != bright or not nd.has_meta("bright"):
		bright = KFGame.bright()
		for n in nodes.values():
			_brighten(n as Node3D)
	nd.visible = not KFPoseCache.unposed(KFPoseCache.HELD)


# The hand in the camera's space as draw_held_item puts it (0x8003e0a8):
# RotMatrix of the weapon record's +0x3c, +0x3e, +0x40 -- Rx Ry Rz with the
# textbook matrices, which with Y and Z flipped into Godot's axes is Rx(a)
# Ry(-b) Rz(-c) -- and its +0x34..+0x38 as the translation, the view's
# matrix nowhere.
# @orig game:0x8003e0a8 draw_held_item+0x158  status:verified -- the rotation and the translation the GTE is given: tools/routines.py held_cases, 300 of 300 runs of the game's own over strewn angles and places; the self-test
static func hand_transform(ang: Vector3i, t: Vector3i) -> Transform3D:
	var k := TAU / 4096.0
	return Transform3D(Basis(Vector3.RIGHT, float(ang.x & 0xFFF) * k) * Basis(Vector3.UP, -float(ang.y & 0xFFF) * k)
		* Basis(Vector3.BACK, -float(ang.z & 0xFFF) * k), Vector3(t.x, -t.y, -t.z) / 1000.0)


# draw_held_item's light: the class of the player's cell at its layer -- the
# grid's byte +4 for player_layer 0, +9 for 5 (KFLight.cell_class's floor 1
# and 2) -- and that record's light matrix as it stands, the weapon being
# drawn in the eye's space, its colour matrix, background and fog's near and
# far into the GTE; model_prims lights each face by its normal. The world
# shader's live branch does it here, the weapon's materials put over to it
# once its skin is made, as a creature's are (actors.gd _light); again
# whenever the class or the light table changes. Before 2026-12-24 the
# weapon kept the level's class 0, baked (tools/level3d.py build_held_gltf).
# @orig game:0x8003df84 draw_held_item+0x34  status:verified 840/840 -- the class and its record's light, as tools/lighting.py held_light_check holds them to the game's own over every snapshot (its model_light the one KFLight's is held to); the faces lit by the world shader
func _light(w: int) -> void:
	var c = player.get("coll")
	if c == null or (c as KFCollision).look.is_empty():
		return
	var have: Array = lit.get(w, [])
	if have.is_empty():
		var scroll := get_node_or_null("../../../Scroll")      # Held -> Camera -> Player -> World
		var sk: Dictionary = skins.get(w, {})
		var meshes := []
		var nd: Node3D = nodes[w]
		if nd is MeshInstance3D:
			meshes.append(nd)
		meshes.append_array(nd.find_children("*", "MeshInstance3D", true, false))
		for part in sk.get("parts", []):
			for si in (part["surfaces"] as Array).size():
				var sf: Dictionary = part["surfaces"][si]
				var cur = sf["material"]
				if cur is BaseMaterial3D and scroll != null and scroll.has_method("world_of") \
						and (cur as BaseMaterial3D).albedo_texture != null:
					cur = scroll.call("world_of", cur)
					sf["material"] = cur
					var own: ArrayMesh = part["mesh"]
					if si < own.get_surface_count():
						own.surface_set_material(si, cur)
		have = [meshes, null]
		lit[w] = have
	var floor_bits := 1 if int(player.get("layer")) == 0 else 2
	var cls := KFLight.cell_class(c, int(player.get("gx")), int(player.get("gz")), floor_bits)
	var key := [KFLightTable.gen, cls]
	if str(have[1]) == str(key):
		return
	have[1] = key
	KFLight.apply(have[0], KFLight.model_light((c as KFCollision).look, cls, KFLight.NONE, 0,
		[0x1000, 0, 0, 0, 0x1000, 0, 0, 0, 0x1000]))


# The brightness on a weapon's materials: draw_held_item's primitives take
# the colour word render_frame makes of it as their colour code, the lit
# colour times it over 0x80.
# @port engine -- the colour code as the materials' albedo colour
func _brighten(n: Node) -> void:
	n.set_meta("bright", bright)
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var mi := n as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var m = mi.get_active_material(i)
			if m is BaseMaterial3D:
				var bm := m as BaseMaterial3D
				if not bm.has_meta("albedo0"):
					bm.set_meta("albedo0", bm.albedo_color)
				var c0: Color = bm.get_meta("albedo0")
				bm.albedo_color = Color(c0.r * bright, c0.g * bright, c0.b * bright, c0.a)
	for c in n.get_children():
		_brighten(c)
