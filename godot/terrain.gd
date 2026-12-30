extends RefCounted
# The terrain, drawn as draw_terrain (0x8003bfd0) and draw_tile (0x8003bb04)
# draw it: from level_grid as it stands this frame, by the frame's view_table,
# lit out of tile_look as that stands.
#
# The level's glTF has every tile of the grid the loader leaves, each vertex
# with its cell, its lighting class and its turn (tools/level3d.py build_gltf;
# drawnNN.bin is that grid's four bytes a cell). A cell the frame's view does
# not name is not drawn; one whose bytes are not the loader's any more --
# stamp_rect laid a template there, stamp_table opened a door, a trap or a
# chest came where its tile stood -- is not drawn off that mesh either but, if
# its tile is one that is drawn, as a node of its own out of tilesNN.gltf, the
# level's tiles each by itself (`rNNN`).
#
# Until 2026-12-26 the port drew the whole mesh always, a stamp changed the
# collision and not the ground, and the light was the one of the first frame.
#
# @exe game

const SIDE := 80
const NOT_DRAWN := 0xF0               # a tile at or above this (0x8003c1b8, 0x8003c21c)
const LOOK_W := 17                    # a class's texels: four light matrices, the colour's, the background, the fog
const REC := 108

var scroll: Node                      # godot/scroll.gd, whose shader draws it
var level := -1
var built := PackedByteArray()        # drawnNN.bin: the mesh's tile, height, turn and class, four bytes a cell
var mats: Array = []                  # the mesh's materials
var drawn := PackedByteArray()        # a byte a cell: the mesh's own tile drawn
var drawn_image: ImageTexture
var look := PackedByteArray()         # tile_look as last given
var look_image: ImageTexture
var tiles := {}                       # a tile -> its Mesh out of tilesNN.gltf
var own := {}                         # 2 * cell + layer -> [node, its bytes]
var nigh := false                     # the cell in hand is draw_tmd_object's: view_table's 4 (0x8003bd78)


# @port engine -- the terrain of a level: the scroll's node, the mesh's materials
func _init(sc: Node, materials: Array, lv: int) -> void:
	scroll = sc
	mats = materials
	level = lv
	var path := "res://drawn%02d.bin" % lv
	if FileAccess.file_exists(path):
		built = FileAccess.get_file_as_bytes(path)


# Which cells: view_table's 25 by 25 bytes from its corner, those off the
# grid's 80 by 80 passed over, a cell drawn while its byte has bit 2; in it the
# lower layer's tile (+0) and the upper's (+5), each unless it is 0xf0 or more.
# `v` null -- F1's flight, the port's own -- draws every cell.
# @orig game:0x8003bfd0 draw_terrain  status:verified -- the cells and the tiles in them against the calls the game's own makes, a sum a frame (tools/worldframe.py, framecheck.gd _terrain: 19 717 of 19 717 frames over 28 levels)
func draw(v: KFView, table: PackedByteArray) -> void:
	if built.size() != 4 * SIDE * SIDE or KFGrid.bytes.size() != KFGrid.SIZE:
		return
	if table != look:
		_look(table)
	var now := PackedByteArray()
	now.resize(SIDE * SIDE)
	var seen := {}
	nigh = false
	if v == null or v.table.size() != KFView.CELLS:
		for c in SIDE * SIDE:
			_cell(c, now, seen)
	else:
		for i in KFView.CELLS:
			if v.table[i] & 2 == 0:
				continue
			nigh = v.table[i] & 4 != 0
			var cx: int = v.ox + i % KFView.W
			var cz: int = v.oz + i / KFView.W
			if cx >= 0 and cx < SIDE and cz >= 0 and cz < SIDE:
				_cell(cz * SIDE + cx, now, seen)
	for k in own:
		(own[k][0] as Node3D).visible = seen.has(k)
	if now == drawn:
		return
	drawn = now
	var img := Image.create_from_data(SIDE, SIDE, false, Image.FORMAT_R8, now)
	if drawn_image == null:
		drawn_image = ImageTexture.create_from_image(img)
		for m in mats:
			m.set_shader_parameter("drawn", drawn_image)
			m.set_shader_parameter("viewed", true)
	else:
		drawn_image.update(img)


# @port engine -- a cell's two tiles: the mesh's own where its bytes are the loader's, a node where they are not
func _cell(c: int, now: PackedByteArray, seen: Dictionary) -> void:
	var g := KFGrid.bytes
	var o := KFGrid.CELL * c
	if g[o] < NOT_DRAWN and _own(2 * c, g[o], g[o + 1], g[o + 2] & 3, g[o + 4] & 0x3F):
		seen[2 * c] = true
	o += 5
	if g[o] >= NOT_DRAWN:
		return
	var q := 4 * c
	if g[o] == built[q] and g[o + 1] == built[q + 1] and g[o + 2] & 3 == built[q + 2] \
			and g[o + 4] & 0x3F == built[q + 3]:
		now[c] = 255 if nigh else 200      # a texel of one byte has it as 1
	elif _own(2 * c + 1, g[o], g[o + 1], g[o + 2] & 3, g[o + 4] & 0x3F):
		seen[2 * c + 1] = true


# draw_tile for a cell by itself: the tile's object at the middle of the cell,
# the height -128 a step, turned by tile_rotations' quarter, lit by its class's
# record of tile_look -- the light matrix the one of that turn, so it asks the
# object's own normals -- with that record's background and fog.
# @orig game:0x8003bb04 draw_tile  status:verified -- the object, its place and quarter turn under any view, the light, colour, background and fog of its class: tools/routines.py draw_tile_cases, 300 of 300 calls of the game's own with its two ways to the primitives caught, the self-test; which cells and tiles, tools/worldframe.py's frames (framecheck.gd _terrain); the two ways themselves, near and far, are the renderer's (data/engine.json, tile_prims and draw_tmd_object)
func _own(k: int, tile: int, height: int, turn: int, cls: int) -> bool:
	var is_now := [tile, height, turn, cls]
	var have = own.get(k)
	if have != null and have[1] == is_now:
		(have[0] as MeshInstance3D).set_instance_shader_parameter("nigh", nigh)
		return true
	if tiles.is_empty():
		_load_tiles()
	var mesh: Mesh = tiles.get(tile)
	if mesh == null:                      # an object with nothing in it, or none
		return false
	var nd: MeshInstance3D
	if have == null:
		nd = MeshInstance3D.new()
		scroll.add_child(nd)
		own[k] = [nd, is_now]
	else:
		nd = have[0]
		have[1] = is_now
	nd.mesh = mesh
	for i in mesh.get_surface_count():
		var m = mesh.surface_get_material(i)
		if m is BaseMaterial3D and m.albedo_texture:
			nd.set_surface_override_material(i, scroll.world_of(m))
	var c := k >> 1
	nd.transform = place(c % SIDE, c / SIDE, height, turn)
	_light(nd, turn, cls)
	nd.set_instance_shader_parameter("nigh", nigh)
	return true


# @port helper -- a tile's place in the port's axes: Y up, Z the other way
static func place(cx: int, cz: int, height: int, turn: int) -> Transform3D:
	var b: Basis = [Basis.IDENTITY, Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0)),
		Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1)),
		Basis(Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0))][turn]
	return Transform3D(b, Vector3(cx * 2048 + 1024, 128 * height, -(cz * 2048 + 1024)) / 1000.0)


# @port engine -- a cell's record of tile_look into its node, as a model's
func _light(nd: MeshInstance3D, turn: int, cls: int) -> void:
	if look.size() < REC * (cls + 1):
		return
	KFLight.apply([nd], light_of(look, turn, cls))


# What draw_tile hands the GTE of a cell's record: the light matrix of the
# turn, the colour matrix, the background, the fog's near and far.
# @port helper -- _light's words, which the check of draw_tile reads
static func light_of(table: PackedByteArray, turn: int, cls: int) -> Array:
	var bk := REC * cls + 0x64
	return [KFLight._hw(table, cls, 20 * turn, 9), KFLight._hw(table, cls, 0x50, 9),
		[table[bk] << 4, table[bk + 1] << 4, table[bk + 2] << 4],
		[KFLight._u16(table, cls, 0x68), KFLight._u16(table, cls, 0x6A)]]


# @port engine -- the level's tiles each by itself, read the first time a cell is not the loader's
func _load_tiles() -> void:
	tiles[-1] = null
	var path := "res://tiles%02d.gltf" % level
	if not ResourceLoader.exists(path):
		return
	var root: Node = KFCrossing.brought(path).instantiate()
	for nd in root.find_children("r*", "MeshInstance3D", true, false):
		tiles[int(str(nd.name).substr(1))] = (nd as MeshInstance3D).mesh
	root.free()


# @port engine -- the same begun on another thread, for the next level's grid is about to be laid under this one's tiles (crossing.gd)
func ahead() -> void:
	var path := "res://tiles%02d.gltf" % level
	if tiles.is_empty() and ResourceLoader.exists(path):
		ResourceLoader.load_threaded_request(path)


# tile_look as the shader reads it: a row a class, its four light matrices by
# rows, the colour matrix, the background and the fog's near and far. Given
# again whenever it changes: the levels' own looks (4, 6 and 26) go over the
# tiles as they go over the models.
# @port engine -- the 64 records into a texture for the mesh's materials
func _look(table: PackedByteArray) -> void:
	look = table.duplicate()
	if look.size() < 64 * REC:
		return
	var px := PackedFloat32Array()
	for cls in 64:
		for turn in 4:
			px.append_array(_rows(KFLight._hw(look, cls, 20 * turn, 9)))
		px.append_array(_rows(KFLight._hw(look, cls, 0x50, 9)))
		var bk := REC * cls + 0x64
		px.append_array([look[bk] << 4, look[bk + 1] << 4, look[bk + 2] << 4, 0.0])
		px.append_array([KFLight._u16(look, cls, 0x68), KFLight._u16(look, cls, 0x6A), 0.0, 0.0])
	var img := Image.create_from_data(LOOK_W, 64, false, Image.FORMAT_RGBAF, px.to_byte_array())
	if look_image == null:
		look_image = ImageTexture.create_from_image(img)
		for m in mats:
			m.set_shader_parameter("looks", look_image)
			m.set_shader_parameter("looked", true)
	else:
		look_image.update(img)
	for k in own:
		_light(own[k][0], own[k][1][2], own[k][1][3])


# @port helper -- nine halfwords as three texels
func _rows(m: Array) -> PackedFloat32Array:
	return PackedFloat32Array([m[0], m[1], m[2], 0.0, m[3], m[4], m[5], 0.0, m[6], m[7], m[8], 0.0])
