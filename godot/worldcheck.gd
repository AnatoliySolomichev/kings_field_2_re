extends SceneTree
# The world of a level run headless, as the self-test cannot: its scene
# (world00.tscn) put up, the scene it opens with ended, 240 frames played,
# and then what holds between the port's parts as they run --
#
#   the object table (objtable.gd) as loot.gd's views() has every object;
#   walk.gd's choice of what is drawn, slot for slot, as the table says;
#   the first frame's rule and the table's alike on every record it had;
#   a thing a chest hides left out, and drawn once it is out at the feet;
#   every object node lit at the draw (walk.gd light), and the colour the
#   world's shader works out from its normals the one tools/level3d.py
#   baked from the first frame's record, wherever the record has taken no
#   second class since;
#   a thing a creature drops, its node made as the game runs, taken in by
#   walk.gd, drawn by the view and lit at the draw, and let go with its node;
#   a thing given (object_give) flown to the eye, taken with USE, in the pack
#   and the world let go;
#   a teleport's kept frame (KFCapture) over a picture of the check's own:
#   the world held, the colour, the 0x0000 texel, the corners, the buffers
#   never cleared, and the world let go after 66 frames;
#   object_interpreter's walk over the running world (interpret.gd), slot for
#   slot in the order KFObjects.walk_plan has from the table;
#   an object whose +2 asks for it drawn semi-transparent at its rate, and
#   its own materials back once +2 does not;
#   the weapon in hand lit by the class of the player's cell at its layer.
#
#   godot-4 --headless --path out/godot --script res://worldcheck.gd
#
# @port-file check -- the running world, held to itself
# @exe game

var world: Node
var frames := 0


# @port check -- the level's scene, put up
func _initialize() -> void:
	world = load("res://world00.tscn").instantiate()
	root.add_child(world)


# @port check -- the frames, then the checks and the exit code
func _process(_dt: float) -> bool:
	frames += 1
	if frames == 5:
		for n in world.find_children("*", "", true, false):
			if n.has_method("_finish") and str(n.get_script().resource_path).ends_with("cutscene.gd"):
				n.call("_finish")
	if frames < 240:
		return false
	var ok := _object_light()
	ok = _held_light() and ok
	ok = _objects() and ok
	ok = _levels_code() and ok
	ok = _trapped_chest() and ok
	ok = _map() and ok
	ok = _save_point() and ok
	ok = _save_unformatted() and ok
	ok = _trap_use() and ok
	ok = _walk_order() and ok
	ok = _stamps_in_step() and ok
	ok = _given() and ok
	ok = _capture() and ok
	ok = _semi_object() and ok
	ok = _made_node() and ok            # last: it takes a slot of the ring
	if not ok:
		quit(1)
	return ok


# The save point as object_interact's .L44 and menu_save take it: the player
# put before level 0's (class 0x0e) and facing it, USE (loot.gd _interact),
# the save screen up; its list -- on a blank card the "new" row alone -- the
# row chosen, "yes", and the write; then the card holds slot 1, believed,
# the place in it where the player stands, and the walk has gone on. The card
# is a file of this check's own, gone after.
# @port check -- USE on the save point, its screen, and the save on a card
func _save_point() -> bool:
	var loot = world.get_node_or_null("Loot")
	var menu = world.get_node_or_null("UI/Menu")
	var pl = world.get_node_or_null("Player")
	if loot == null or menu == null or pl == null:
		print("the save point: no Loot, menu or player")
		return false
	var k := -1
	for s in loot.slots:
		if loot.rows.has(s) and int(loot.rows[s]["cls"]) == 0x0E:
			k = int(s)
			break
	if k < 0:
		print("the save point: none among level 0's rows")
		return false
	var keep: String = KFCard.port_card
	KFCard.port_card = "user://worldcheck_card.mcd"
	var out := FileAccess.open(KFCard.port_card, FileAccess.WRITE)
	out.store_buffer(KFCard.blank())
	out.close()
	var p: Vector3i = loot.rows[k]["pos"]
	pl.flying = false
	pl.gx = p.x
	pl.gy = p.y
	pl.gz = p.z - 0x300
	pl.facing = pl.coll.vec_angle(p.x - pl.gx, p.z - pl.gz) & 0xFFF
	loot._interact(0)
	var opened: String = str(menu.state)
	var walk_on := int(loot.after_save)
	var confirm := int(KFPad.menu_buttons[0])
	menu._step(0)                                # the box, then the list
	var rows := int(menu.saves.get("count", 0))
	var new_row := rows > 0 and int(menu.saves["ids"][rows - 1]) == 0xFF
	menu._step(confirm)                          # the row chosen
	menu._step(confirm)                          # "yes"
	var asked: String = str(menu.state)
	menu._step(0)                                # the write, under its box
	var closed: String = str(menu.state)
	var card := FileAccess.get_file_as_bytes(KFCard.port_card)
	var f: PackedByteArray = KFCard.files(card).get(KFCard.NAME + "1", PackedByteArray())
	var valid := KFCard.valid(f)
	var at := []
	if valid:
		var g := KFCard.restore(f.slice(KFCard.DATA_AT))
		at = [KFCard.num(g, "x", true), KFCard.num(g, "y", true), KFCard.num(g, "z", true)]
	loot._process(0.0)                           # the walk goes on, the screen down
	var went_on := int(loot.after_save) == -1
	DirAccess.remove_absolute(ProjectSettings.globalize_path(KFCard.port_card))
	KFCard.port_card = keep
	var here := [int(pl.gx), int(pl.gy), int(pl.gz)]
	print("the save point: slot %d's USE opened %s, the walk to go on from %d; %d rows, the last new %s; \"yes\" gave %s, then %s; the card's slot 1 %s, believed %s, the player at %s in it, %s here; the walk gone on %s" % [
		k, opened, walk_on, rows, new_row, asked, "closed" if closed == "" else closed,
		KFCard.wrote, valid, str(at), str(here), went_on])
	return opened == "save_probe" and walk_on == k + 1 and rows == 1 and new_row \
		and asked == "saving" and closed == "" and KFCard.wrote == 1 and valid and at == here and went_on


# The save point on a card that takes no file -- a card file that is not a
# card, which the BIOS takes for unformatted: "yes" on the save has
# card_state answer 2 and card_format_question ask; its "no" puts up
# sub_80020b7c's box, which a button takes down with the screen; then again,
# UP to "yes" and the confirm: the card formatted (card_format), the
# "saving" box, the write -- and the card a card, slot 1 on it, believed.
# @port check -- USE on the save point with the card unformatted, both answers to the question
func _save_unformatted() -> bool:
	var loot = world.get_node_or_null("Loot")
	var menu = world.get_node_or_null("UI/Menu")
	var pl = world.get_node_or_null("Player")
	if loot == null or menu == null or pl == null:
		print("the save point, unformatted: no Loot, menu or player")
		return false
	var k := -1
	for s in loot.slots:
		if loot.rows.has(s) and int(loot.rows[s]["cls"]) == 0x0E:
			k = int(s)
			break
	var keep: String = KFCard.port_card
	KFCard.port_card = "user://worldcheck_card2.mcd"
	var junk := PackedByteArray()
	junk.resize(KFCard.CARD_SIZE)
	var out := FileAccess.open(KFCard.port_card, FileAccess.WRITE)
	out.store_buffer(junk)
	out.close()
	var p: Vector3i = loot.rows[k]["pos"]
	var confirm := int(KFPad.menu_buttons[0])
	var seen := []
	for answer in ["no", "yes"]:
		pl.flying = false
		pl.gx = p.x
		pl.gy = p.y
		pl.gz = p.z - 0x300
		pl.facing = pl.coll.vec_angle(p.x - pl.gx, p.z - pl.gz) & 0xFFF
		loot._interact(0)
		menu._step(0)                            # the box, then the list
		menu._step(confirm)                      # the row chosen
		menu._step(confirm)                      # "yes"
		var asked: String = "%s %d" % [str(menu.state), int(menu.format_sel)]
		if answer == "yes":
			menu._step(KFPad.UP)                 # round to "yes"
		menu._step(confirm)
		var then: String = str(menu.state) + (" " + str(menu.save_box) if menu.state == "save_box" else "")
		menu._step(0x40 if answer == "no" else 0)   # a button takes the box down; the write
		seen.append([asked, then, "closed" if str(menu.state) == "" else str(menu.state)])
		loot._process(0.0)
	var card := FileAccess.get_file_as_bytes(KFCard.port_card)
	var f: PackedByteArray = KFCard.files(card).get(KFCard.NAME + "1", PackedByteArray())
	var valid := KFCard.valid(f)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(KFCard.port_card))
	KFCard.port_card = keep
	print("the save point, unformatted: \"no\" -- %s, then %s, %s; \"yes\" -- %s, then %s, %s; the card formatted %s, slot 1 believed %s" % [
		seen[0][0], seen[0][1], seen[0][2], seen[1][0], seen[1][1], seen[1][2],
		KFCard.formatted(card), valid])
	return seen[0] == ["format 1", "save_box unformatted", "closed"] \
		and seen[1] == ["format 1", "saving", "closed"] and KFCard.formatted(card) and valid


# The map: one frame of the player's (player.gd _tick -- the scene comes up
# with the port's free flight on, which runs none), the cell the player
# stands in walked by it, and the level left -- map.gd leave, as loot.gd's
# _exit_tree does it -- every rectangle that holds that cell seen, and the
# walked cells zeroed.
# @port check -- the walked cell and the rectangles seen as the level is left
func _map() -> bool:
	var pl = world.get_node_or_null("Player")
	if pl == null or KFMap.rects.size() != KFMap.SLOTS * 4:
		print("the map: no player or no rectangles")
		return false
	var before := KFMap.walked.count(0) == KFMap.walked.size()
	pl._tick(Vector3.ZERO)
	var cx := int(pl.gx) >> 11
	var cz := int(pl.gz) >> 11
	var walked := KFMap._bit(KFMap.walked, cx * 10, cz)
	var holding := []
	for k in KFMap.SLOTS:
		var r := 4 * k
		var x0 := int(KFMap.rects[r]) >> 1
		var z0 := int(KFMap.rects[r + 1]) >> 1
		if cx >= x0 and cx < x0 + (int(KFMap.rects[r + 2]) >> 1) and cz >= z0 \
				and cz < z0 + (int(KFMap.rects[r + 3]) >> 1):
			holding.append(k)
	KFMap.leave()
	var seen := 0
	for k in holding:
		seen += int(KFMap._bit(KFMap.seen, 20 * KFMap.level, k))
	var cleared := KFMap.walked.count(0) == KFMap.walked.size()
	print("the map: none walked before the player's frame %s; the player's cell (%d, %d) walked by it %s; %d rectangles hold it, %d of them seen as the level is left; the walked cells zeroed %s" % [
		"yes" if before else "no", cx, cz, "yes" if walked else "no", holding.size(), seen,
		"yes" if cleared else "no"])
	return before and walked and not holding.is_empty() and seen == holding.size() and cleared


# @port check -- the table against views(), walk.gd against the table, a thing brought out
func _objects() -> bool:
	var loot = world.get_node_or_null("Loot")
	var walk = world.get_node_or_null("Walk")
	if loot == null or walk == null:
		print("the world: no Loot or Walk node")
		return false
	var views: Array = loot.views()
	var n := 0
	var bad := 0
	var first := ""
	for k in views.size():
		var o = views[k]
		if o == null:
			continue
		n += 1
		var got := [KFObjTable.u8(k, 0), KFObjTable.u8(k, 4), KFObjTable.u16(k, 6),
			KFObjTable.u16(k, 8), KFObjTable.s32(k, 0x14), KFObjTable.s32(k, 0x18),
			KFObjTable.s32(k, 0x1C), KFObjTable.u8(k, 0x38)]
		var want := [int(o["b0"]), int(o["op"]), int(o["type"]), int(o["state"]) & 0xFFFF,
			int(o["x"]), int(o["y"]), int(o["z"]), int(o["lock"]) & 0xFF]
		if got != want:
			bad += 1
			if first == "":
				first = "slot %d: the table %s, views() %s" % [k, str(got), str(want)]
	var drawn := 0
	var otherwise := 0
	for k in walk.meshes:
		var on: bool = walk.seen(int(k), KFView.frame)
		otherwise += int(walk.shown.get(k, null) != on)
		drawn += int(on)
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://walk00.json"))
	var differ := 0
	for r in d["objects"]:
		var was: bool = KFView.frame.object_seen(int(r[3]), int(r[4]), int(r[1]), int(r[2]), int(r[5]))
		differ += int(was != walk.seen(int(r[0]), KFView.frame))
	var thing := -1
	for k in loot.rows:
		if int(loot.rows[k]["b0"]) == 0 and walk.meshes.has(k) and int(loot.rows[k]["type"]) != loot.GONE:
			thing = int(k)
			break
	var out_ok := true
	var hid := false
	if thing >= 0:
		hid = not walk.seen(thing, KFView.frame)
		var pl = world.get_node("Player")
		loot.rows[thing]["b0"] = 2
		loot.rows[thing]["pos"] = Vector3i(int(pl.gx), int(pl.gy), int(pl.gz))
		loot.table_sync()
		walk.cull()
		out_ok = hid and bool(walk.shown.get(thing, false))
	print("the world: %d of %d objects as views() has them in the table; walk.gd's %d drawn of %d, %d otherwise than the table says, %d of %d first-frame records otherwise than then; a chest's thing (slot %d) %s, then drawn out at the feet %s" % [
		n - bad, n, drawn, walk.meshes.size(), otherwise, differ, (d["objects"] as Array).size(),
		thing, "left out" if hid else "DRAWN while hidden", "yes" if out_ok else "NO"])
	if first != "":
		print("  first difference: " + first)
	return bad == 0 and otherwise == 0 and differ == 0 and out_ok


# walk.gd's light against the build's. Every object node of the level is
# lit at the draw from its record as the table holds it; the build baked into
# the same vertices the light of the loader's first frame, through
# tools/lighting.py object_light, which the game's own render_walk holds. So
# for a record that has taken no second class since (+5 0xff, +0x10 0 -- level
# 0's code gives object 158 one) the colour the shader works out from the
# normals has to be the baked one, every vertex: the normals as Godot gives
# them back (compressed, it gave (-0.707, 0, 0.707) back as (0, 0, -1)), the
# record's angles, the cell's class, the parameters, all at once.
# @port check -- the objects' live light, the shader's sum over the meshes' own normals, against the colour baked
func _object_light() -> bool:
	var walk = world.get_node_or_null("Walk")
	if walk == null:
		print("the objects' light: no Walk node")
		return false
	var nodes := 0
	var lit := 0
	var none := 0
	var moved := 0
	var verts := 0
	var same := 0
	var worst := 0.0
	var first := ""
	for k in walk.meshes:
		nodes += 1
		if KFObjTable.u16(int(k), 6) == 0xFF:
			none += 1                   # no type: render_walk draws nothing of it
			continue
		if not walk.lit.has(k):
			continue
		lit += 1
		var key: Array = walk.lit[k]
		if walk.made.has(k):
			moved += 1                  # baked by class 0 at no place
			continue
		if int(key[3]) != 0xFF or int(key[4]) != 0:
			moved += 1
			continue
		for m in walk.meshes[k]:
			var g := m as MeshInstance3D
			if g == null or g.mesh == null:
				continue
			for s in g.mesh.get_surface_count():
				var arr := g.mesh.surface_get_arrays(s)
				var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
				var cs: PackedColorArray = arr[Mesh.ARRAY_COLOR]
				for i in ns.size():
					# as tools/level3d.py shade folds it: sqrt(light / 4)
					var c := _shade(g, ns[i])
					c = Vector3(sqrt(minf(c.x, 4.0) / 4.0), sqrt(minf(c.y, 4.0) / 4.0), sqrt(minf(c.z, 4.0) / 4.0))
					var d := maxf(maxf(absf(c.x - cs[i].r), absf(c.y - cs[i].g)), absf(c.z - cs[i].b))
					verts += 1
					worst = maxf(worst, d)
					if d <= 1.5 / 255.0:
						same += 1
					elif first == "":
						first = "slot %d, vertex %d: normal %s, baked %s, lit %s" % [int(k), i, str(ns[i]), str(cs[i]), str(c)]
	print("the objects' light: %d of %d object nodes lit at the draw (%d of no type); %d of %d vertices of the %d with no second class since the colour baked from the first frame (worst %.4f)" % [
		lit, nodes - none, none, same, verts, lit - moved, worst])
	if first != "":
		print("  first difference: " + first)
	return lit + none == nodes and verts > 0 and same == verts


# The weapon in hand lit as draw_held_item lights it (held.gd _light): the
# player put in a swing on a cell of each class level 0's grid has under
# its layer, a frame of held.gd run; the weapon's materials the world
# shader's, and each mesh's light the class's record (KFLight.model_light,
# no second class, no turn) -- where it kept the level's class 0 baked.
# @port check -- held.gd's light on the player's cell, cell by cell
func _held_light() -> bool:
	var held = world.get_node_or_null("Player/Camera/Held")
	var pl = world.get_node_or_null("Player")
	if held == null or pl == null or held.nodes.is_empty():
		print("the held weapon's light: no Held node or no weapon models")
		return false
	var c: KFCollision = pl.coll
	var keep := [pl.weapon_id, (pl.wstate as Dictionary).duplicate(), pl.gx, pl.gz, pl.layer]
	var w: int = held.nodes.keys()[0]
	pl.weapon_id = w
	pl.wstate["clock"] = 0
	# a cell of each class, and the cells whose two layers' classes differ,
	# each layer, where the layer tells
	var places := []
	var classes := {}
	var apart := 0
	for cz in 80:
		for cx in 80:
			var x := (cx << 11) + 0x400
			var z := (cz << 11) + 0x400
			var c0 := KFLight.cell_class(c, x, z, 1)
			var c5 := KFLight.cell_class(c, x, z, 2)
			if c0 != c5 and apart < 8:
				apart += 1
				places.append([c0, [x, z, 0]])
				places.append([c5, [x, z, 5]])
			for pair in [[c0, 0], [c5, 5]]:
				if not classes.has(pair[0]):
					classes[pair[0]] = true
					places.append([pair[0], [x, z, pair[1]]])
	var tried := 0
	var good := 0
	var shaded := true
	var first := ""
	for place in places:
		var cls: int = place[0]
		var at: Array = place[1]
		pl.gx = int(at[0])
		pl.gz = int(at[1])
		pl.layer = int(at[2])
		held._process(0.0)
		tried += 1
		var want: Array = KFLight.model_light(c.look, cls, KFLight.NONE, 0,
			[0x1000, 0, 0, 0, 0x1000, 0, 0, 0, 0x1000])
		var lm: Array = want[0]
		var have: Array = held.lit.get(w, [])
		var ok := not have.is_empty() and str(have[1]) == str([KFLightTable.gen, cls])
		for m in (have[0] if not have.is_empty() else []):
			var g := m as GeometryInstance3D
			if g.get_instance_shader_parameter("lm0") != Vector3(lm[0], lm[1], lm[2]) \
					or g.get_instance_shader_parameter("fogl") != Vector2(want[3][0], want[3][1]) \
					or g.get_instance_shader_parameter("live") != true:
				ok = false
		for part in held.skins.get(w, {}).get("parts", []):
			for sf in part["surfaces"]:
				if not (sf["material"] is ShaderMaterial):
					shaded = false
		if ok:
			good += 1
		elif first == "":
			first = "class %d at %s: held %s" % [cls, str(at), str(have.slice(1) if not have.is_empty() else [])]
	pl.weapon_id = keep[0]
	pl.wstate = keep[1]
	pl.gx = keep[2]
	pl.gz = keep[3]
	pl.layer = keep[4]
	held._process(0.0)
	print("the held weapon's light: %d of %d places lit as draw_held_item lights the weapon (the player's cell at its layer, no turn) -- a cell of each of level 0's %d classes, and %d cells whose layers' classes differ, on each; its materials the world shader's: %s" % [
		good, tried, classes.size(), apart, "yes" if shaded else "no"])
	if first != "":
		print("  first difference: " + first)
	return good == tried and tried > 1 and shaded


# object_give end to end on a thing a level's entry 4 gives (loot.gd _gift:
# the row a KFObjRec over the table, as every thing's is): the flight to the
# eye, USE, the thing in the pack, its row gone and the world let go. A row
# over the table went into object_lerp and _give_done typed as a Dictionary
# from 2026-11-23, and the first step of the flight raised a script error:
# every thing taken through object_give held the world from then on.
# @port check -- object_give over a row of the table, through to its end
func _given() -> bool:
	var loot = world.get_node_or_null("Loot")
	var pl = world.get_node_or_null("Player")
	if loot == null or pl == null:
		print("a thing given: no Loot or Player")
		return false
	var typ := -1
	for t in loot.templates:
		if int(loot.templates[t]["row"].get("kind", 0)) != loot.GOLD_KIND and not pl.inventory.has_item(int(t)):
			typ = int(t)
			break
	if typ < 0:
		print("a thing given: no template to give")
		return false
	loot._gift(typ)
	var started: bool = not loot.give.is_empty()
	var r = loot.give.get("row")
	var use: int = KFPad.binding[KFPad.USE] if not KFPad.binding.is_empty() else 0x20
	var steps := 0
	while not loot.give.is_empty() and steps < 600:
		steps += 1
		if not loot.give_step(loot.give, use, true):
			loot._give_done()
	var done: bool = loot.give.is_empty() and not KFGame.modal
	var have: bool = pl.inventory.has_item(typ)
	var gone: bool = r != null and int(r["type"]) == loot.GONE
	print("a thing given: type %d, the flight started %s, over in %d frames %s, in the pack %s, its row gone %s" % [
		typ, "yes" if started else "NO", steps, "yes" if done else "NO", "yes" if have else "NO",
		"yes" if gone else "NO"])
	return started and done and have and gone


# A teleport's kept frame (KFCapture: screen_capture's two calls, dir 1 and
# -1, as opcode 0xe8 makes them) over a picture of the check's own, its
# frames stepped a vertical blank at a time: the world held from the call;
# frame 0 the picture under 131/128 over the other buffer, which shows where
# a texel is 0x0000; the last frame black inside (124, 93)-(196, 147) and
# the frames before it around, nothing having been cleared; the last frame
# on the screen a frame more, and the world let go after 66.
# @port check -- screen_capture's frames end to end: the hold, the buffers, the colour, the corners
func _capture() -> bool:
	var cap := KFCapture.new()
	world.add_child(cap)
	cap.play([1, -1])
	var held: bool = KFGame.modal and cap.visible
	var pic := Image.create(320, 240, false, Image.FORMAT_RGBA8)
	for y in 240:
		for x in 320:
			pic.set_pixel(x, y, Color8(64 + x % 128, 64 + y % 128, 100))
	pic.fill_rect(Rect2i(10, 10, 20, 20), Color8(0, 0, 0))
	var under := Image.create(320, 240, false, Image.FORMAT_RGBA8)
	under.fill(Color8(255, 255, 255))
	cap.bufs = [pic, under]
	cap.texs = [ImageTexture.create_from_image(pic), ImageTexture.create_from_image(under)]
	var step := 1.0 / 60.0 + 0.000001
	cap._process(step)
	var b: Image = cap.bufs[1]
	var want := int(round(minf(255.0, (64 + 100) * 131.0 / 128.0)))
	var got := b.get_pixel(100, 50).r8
	var alone := b.get_pixel(15, 15).r8 == 255
	var first := absi(got - want) <= 1 and alone
	var ticks := 1
	var last_black := false
	var around := false
	while cap.visible and ticks < 200:
		if ticks == 64:                  # the second call's last frame just drawn
			var d: Image = cap.bufs[cap.drawn]
			last_black = d.get_pixel(150, 120).r8 == 0 and d.get_pixel(190, 140).r8 == 0
			around = d.get_pixel(60, 60).r8 > 0 and d.get_pixel(250, 200).r8 > 0
		cap._process(step)
		ticks += 1
	var let_go: bool = not cap.visible and not KFGame.modal
	cap.queue_free()
	print("a teleport's kept frame: held %s, frame 0 %d of %d and the 0x0000 texel %s, the last black inside %s and the frames around %s, let go after %d frames %s" % [
		"yes" if held else "NO", got, want, "left alone" if alone else "DRAWN",
		"yes" if last_black else "NO", "yes" if around else "NO", ticks, "yes" if let_go else "NO"])
	return held and first and last_black and around and let_go and ticks == 66


# An object drawn as a fade draws it (walk.gd semi): +2 5 -- bit 4 and rate
# 1, added -- puts every surface of its meshes on its material's added twin
# (scroll.gd semi_of, blend_add); +2 back as it was, the very materials it
# had.
# @port check -- render_walk's +2 as the draw flags, through walk.gd's semi
func _semi_object() -> bool:
	var walk = world.get_node_or_null("Walk")
	var scroll = world.get_node_or_null("Scroll")
	if walk == null or scroll == null:
		print("an object's +2: no Walk or Scroll")
		return false
	var k := -1
	for s in walk.meshes:
		if KFObjTable.u16(int(s), 6) != 0xFF and KFLight.semi_rate(KFObjTable.u8(int(s), 2)) < 0 \
				and not (walk.meshes[s] as Array).is_empty():
			k = int(s)
			break
	if k < 0:
		print("an object's +2: no object to fade")
		return false
	var was := KFObjTable.u8(k, 2)
	var own := []
	var surfaces := 0
	for m in walk.meshes[k]:
		var mi := m as MeshInstance3D
		for i in (mi.mesh.get_surface_count() if mi != null and mi.mesh != null else 0):
			own.append(mi.get_active_material(i))
			surfaces += 1
	KFObjTable.put(k, 2, 1, 5)
	walk.semi()
	var added := 0
	var j := 0
	for m in walk.meshes[k]:
		var mi := m as MeshInstance3D
		for i in (mi.mesh.get_surface_count() if mi != null and mi.mesh != null else 0):
			var got = mi.get_active_material(i)
			if got is ShaderMaterial and scroll.semis.get([own[j], 1]) == got \
					and "blend_add" in (got as ShaderMaterial).shader.code:
				added += 1
			j += 1
	KFObjTable.put(k, 2, 1, was)
	walk.semi()
	var back := 0
	j = 0
	for m in walk.meshes[k]:
		var mi := m as MeshInstance3D
		for i in (mi.mesh.get_surface_count() if mi != null and mi.mesh != null else 0):
			back += 1 if mi.get_active_material(i) == own[j] else 0
			j += 1
	print("an object's +2: slot %d, %d surfaces -- +2 5: %d on their added twins; +2 back: %d on their own" % [
		k, surfaces, added, back])
	return surfaces > 0 and added == surfaces and back == surfaces


# A drop as ai.gd's creatures leave one (loot.gd spawn: a copy of its type's
# hidden tNNN template, named for its slot in the ring from 350) where an
# object on the floor the view reaches lies (the checks before move the
# player, and the frame's view stays where it was): walk.gd takes the node
# in as it enters the tree, asks the
# view of it as of every record, and lights it at the draw -- the light of
# its record where it lies, not the class 0 the template is baked by. Then
# the thing gone and its node with it, and the slot leaves walk.gd's lists.
# @port check -- a node made as the game runs, through walk.gd's view and light
func _made_node() -> bool:
	var loot = world.get_node_or_null("Loot")
	var walk = world.get_node_or_null("Walk")
	if loot == null or walk == null or loot.templates.is_empty():
		print("a node made as the game runs: no Loot, Walk or template")
		return false
	var typ := -1
	for t in loot.templates:
		if loot.templates[t]["node"] != null:
			typ = int(t)
			break
	var at := -1
	for k in walk.meshes:
		if KFObjTable.u8(int(k), 0) == 2 and walk.seen(int(k), KFView.frame):
			at = int(k)
			break
	if at < 0:
		print("a node made as the game runs: no object on floor 2 in the view")
		return false
	var before: Dictionary = loot.rows.duplicate()
	# the ring's count past a byte, and still the record's halfword once the
	# views have been laid over the table, as every frame lays them
	var kept_counts: Dictionary = loot.counters.duplicate()
	for c in loot.counters:
		loot.counters[c] = 0x1234
	loot.spawn({"type": typ, "amount": 0, "yaw": 0x400, "pos": [KFObjTable.s32(at, 0x14),
		KFObjTable.s32(at, 0x18), KFObjTable.s32(at, 0x1C)]})
	var made := -1
	for k in loot.rows:
		if not before.has(k) or loot.rows[k] != before[k]:
			made = int(k)
	if made < 0:
		print("a node made as the game runs: spawn made nothing")
		return false
	var taken: bool = walk.meshes.has(made) and walk.made.has(made) and (walk.meshes[made] as Array).size() > 0
	# its +0 0, and nothing drawn, until the fall's arm lays the layer there
	var hid: bool = KFObjTable.u8(made, 0) == 0
	loot.row_arm(made)
	loot.table_sync()
	loot.table_sync()
	var count_ok := KFObjTable.u16(made, 0x3C) == 0x1234
	loot.counters = kept_counts
	walk.cull()
	walk.light()
	var drawn := bool(walk.shown.get(made, false))
	var cls := KFLight.cell_class(walk.coll, KFObjTable.s32(made, 0x14), KFObjTable.s32(made, 0x1C), KFObjTable.u8(made, 0))
	var want: Array = KFLight.object_light(walk.coll.look, walk.coll, cls, KFObjTable.u8(made, 3),
		KFObjTable.u8(made, 5), KFObjTable.s16(made, 0x10),
		[KFObjTable.u16(made, 0x24), KFObjTable.u16(made, 0x26), KFObjTable.u16(made, 0x28)])[1]
	var lm: Array = want[0]
	var lit_ok := taken
	for m in walk.meshes.get(made, []):
		var g := m as GeometryInstance3D
		lit_ok = lit_ok and bool(g.get_instance_shader_parameter("live")) \
			and g.get_instance_shader_parameter("lm0") == Vector3(lm[0], lm[1], lm[2]) \
			and g.get_instance_shader_parameter("bkl") == Vector3(want[2][0], want[2][1], want[2][2])
	var nd: Node = loot.rows[made]["node"]
	loot.rows.erase(made)
	loot.slots.erase(made)
	nd.queue_free()
	walk._prune()
	var let_go: bool = not walk.meshes.has(made) and not walk.lit.has(made) and not walk.made.has(made)
	print("a node made as the game runs: type %d dropped in slot %d where object %d lies, taken in by walk.gd %s, drawn by the view %s, lit at the draw by its cell's class %d %s; its count 0x1234 kept %s; gone, let go %s" % [
		typ, made, at, "yes" if taken else "NO", "yes" if drawn else "NO", cls, "yes" if lit_ok else "NO",
		"yes" if count_ok else "NO (0x%x)" % KFObjTable.u16(made, 0x3C), "yes" if let_go else "NO"])
	return taken and hid and drawn and lit_ok and let_go and count_ok


# scroll.gd's live colour, the GTE's sum: the light matrix on the raw normal,
# clamped, the colour matrix on that, the background under it.
# @port check -- the world shader's live sum, on the CPU
func _shade(g: GeometryInstance3D, n: Vector3) -> Vector3:
	var nv := Vector3(n.x, -n.y, -n.z) * 4096.0
	var ir := Vector3(
		clampf(floorf((g.get_instance_shader_parameter("lm0") as Vector3).dot(nv) / 4096.0), 0.0, 32767.0),
		clampf(floorf((g.get_instance_shader_parameter("lm1") as Vector3).dot(nv) / 4096.0), 0.0, 32767.0),
		clampf(floorf((g.get_instance_shader_parameter("lm2") as Vector3).dot(nv) / 4096.0), 0.0, 32767.0))
	var bk: Vector3 = g.get_instance_shader_parameter("bkl")
	var out := Vector3()
	for r in 3:
		var cm: Vector3 = g.get_instance_shader_parameter("cm%d" % r)
		out[r] = clampf(floorf((bk[r] * 4096.0 + cm.dot(ir)) / 4096.0) / 4096.0, 0.0, 8.0)
	return out


# The levels' code over the table: what it writes of a record the modules
# keep nothing of (+0x10) stays in the table; what they keep (the lock,
# +0x38) goes back into theirs and comes round again; and a read is the
# table's byte.
# @port check -- loot.gd's _bytes and _bytes_back over the object table
func _levels_code() -> bool:
	var loot = world.get_node_or_null("Loot")
	var k := -1
	for slot in loot.finds:
		if loot.rows.has(slot) and int(loot.rows[slot]["type"]) != loot.GONE:
			k = int(slot)
			break
	if k < 0:
		print("the levels' code: no thing on level 0 to try it on")
		return false
	var w: Dictionary = loot._bytes()
	var m: Dictionary = w["m"]
	var at := KFLevelIn.O(k)
	var read_ok := KFLevelIn.rd(m, at + 0x14, 4) == (KFObjTable.s32(k, 0x14) & 0xFFFFFFFF)
	var lock := KFLevelIn.rd(m, at + 0x38)
	KFLevelIn.wr(m, at + 0x10, 0xABC, 2)
	KFLevelIn.wr(m, at + 0x38, (lock + 1) & 0xFF)
	var n: int = loot._bytes_back(w)
	loot.table_sync()
	var kept := KFObjTable.u16(k, 0x10) == 0xABC
	var back := int(loot.views()[k]["lock"]) == ((lock + 1) & 0xFF) and KFObjTable.u8(k, 0x38) == ((lock + 1) & 0xFF)
	print("the levels' code over the object table: slot %d read off the table %s; +0x10 written and kept %s; the lock written, back in loot.gd and round again %s; %d bytes changed" % [
		k, "yes" if read_ok else "NO", "yes" if kept else "NO", "yes" if back else "NO", n])
	return read_ok and kept and back and n >= 3


# Level 0's trapped chest (slot 168, its +0x3c 0) as its lid springs open:
# lid_step through loot.gd's own way of firing, and a shot of kind 0x23 more
# in the effects than before.
# @port check -- the chest's trap, opened, into the effects
func _trapped_chest() -> bool:
	var loot = world.get_node_or_null("Loot")
	var fx = world.get_node_or_null("Effects")
	var k := 168
	if loot == null or fx == null or not loot.rows.has(k):
		print("the trapped chest: no slot 168 among the rows")
		return false
	var r = loot.rows[k]
	if int(r["op"]) != 6 or int(r["trap"]) == 0xFF:
		print("the trapped chest: slot 168 is opcode 0x%x, trap 0x%x" % [int(r["op"]), int(r["trap"])])
		return false
	var before := _shots(fx)
	r["state"] = 2
	r["lock"] = 0xFE
	r["spring"] = -0x10
	var a: Array = r["angles"]
	a[0] = 0xFEC
	r["angles"] = a
	loot.lid_step(r, func(m: int, v: int) -> void: loot._mode(r, m, v),
		func(chest) -> void: loot._chest_shot(chest))
	var after := _shots(fx)
	print("the trapped chest: slot 168 springing open, %d shots of kind 0x23 in the effects, %d before" % [after, before])
	return after == before + 1


# @port check -- the effects' live slots of kind 0x23
func _shots(fx) -> int:
	var m: PackedByteArray = fx.m
	var n := 0
	for i in m.size() / 0x4C:
		if m[0x4C * i] != 0xFF and m[0x4C * i + 1] == 0x23:
			n += 1
	return n


# USE before each of level 0's four traps that never start of themselves
# (class 0x51, +0x3b 0xfe), each at rest -- state 0, +0x38 0xff -- with the
# player 0x300 before it and facing it: object_interact's .L24 sets its state
# to 1 (loot.gd _held_use), and its own arm swings it from there (traps.gd
# swing, the clock +0x0a). Each is put back at rest, its model away, after.
# The listing's reading, not a recording: it says the arm is reached, which
# loot.gd's walk did not do until 2026-12-23.
# @port check -- USE springs each of level 0's traps at rest
func _trap_use() -> bool:
	var loot = world.get_node_or_null("Loot")
	var pl = world.get_node_or_null("Player")
	if loot == null or pl == null:
		print("the traps to USE: no Loot or player")
		return false
	var keep := [int(pl.gx), int(pl.gy), int(pl.gz), int(pl.facing)]
	var ks := []
	for k in loot.traps:
		if int(loot.finds[k][1]) == 0x51 and int(loot.held_locks[k]["b3b"]) == KFTraps.NEVER:
			ks.append(k)
	var sprung := 0
	var swung := 0
	for k in ks:
		for j in ks:
			var e: Dictionary = loot.held_locks[j]
			e["state"] = 0
			e["ha"] = 0
		var d: Dictionary = loot.held_locks[k]
		pl.flying = false
		pl.gx = int(d["x"])
		pl.gy = int(d["y"])
		pl.gz = int(d["z"]) - 0x300
		pl.facing = pl.coll.vec_angle(int(d["x"]) - pl.gx, int(d["z"]) - pl.gz) & 0xFFF
		loot._interact(0)
		if int(d["state"]) == 1:
			sprung += 1
		loot.objects_frame()
		loot.objects_frame()
		if int(d["state"]) == 1 and int(d["ha"]) != 0:
			swung += 1
		d["state"] = 0
		d["ha"] = 0
		loot._trap_present(d, 0, int(loot.trap_rows[k]["tile"]))
	pl.gx = keep[0]
	pl.gy = keep[1]
	pl.gz = keep[2]
	pl.facing = keep[3]
	print("the traps to USE: %d of %d of level 0's traps at rest sprung by USE (slots %s), %d swinging two frames on" % [
		sprung, ks.size(), str(ks), swung])
	return ks.size() == 4 and sprung == ks.size() and swung == ks.size()


# The objects' frame (loot.gd objects_frame) over the running world, five
# times: the slots KFInterpret.walk met and their opcodes, against
# KFObjects.walk_plan over the table as it stood -- which the self-test holds
# to the game's own walk on every level. Between two frames the table is
# brought up to date, as level_frame does.
# @port check -- the order the arms run in
func _walk_order() -> bool:
	var loot = world.get_node_or_null("Loot")
	if loot == null:
		print("the objects' walk: no Loot")
		return false
	var met := 0
	var ok := 0
	var first := ""
	var turns := 0
	if loot.interp == null:
		loot.objects_frame()               # the walk made
	for i in 5:
		loot.table_sync()
		loot.interp.log = []
		var want: Array = KFObjects.walk_plan().map(func(q): return [int(q[0]), KFObjTable.u8(int(q[0]), 4)])
		loot.objects_frame()
		var got: Array = loot.interp.log
		loot.interp.log = null
		turns = 0
		for j in range(1, got.size()):
			if loot.interp.own.has(got[j][0]) != loot.interp.own.has(got[j - 1][0]):
				turns += 1
		met += want.size()
		for j in want.size():
			if j < got.size() and got[j] == want[j]:
				ok += 1
			elif first == "":
				first = "frame %d, the walk's %d: %s, the plan's %s" % [i, j,
					str(got[j]) if j < got.size() else "over", str(want[j])]
		if got.size() > want.size() and first == "":
			first = "frame %d: %d slots past the plan" % [i, got.size() - want.size()]
	print("the objects' walk: %d of %d slots in five frames in the game's order, each with its opcode; %d times a frame from what a module keeps apart to the table's and back%s" % [
		ok, met, turns, "" if first == "" else "; first: " + first])
	return first == "" and met > 0 and ok == met


# Every lift door's and hidden wall's two tables laid open and shut again
# (doors.gd _stamp_table) and a stamp_rect of each mask a level's code or an
# arm hands it -- the grid through objplace.gd's own stamp_table and
# stamp_rect, the collision's copies synced after -- then every cell's
# collision fields and upper tile as the grid holds them, which the
# self-test's _coming_in asks of the level as it comes in. Put back after.
# @port check -- the collision's copies in step with the grid after the doors' stamps
func _stamps_in_step() -> bool:
	var dn = world.get_node_or_null("Doors")
	var pl = world.get_node_or_null("Player")
	if dn == null or pl == null or KFGrid.bytes.size() != KFGrid.SIZE:
		print("the stamps in step: no doors, player or grid")
		return false
	var keep_g: PackedByteArray = KFGrid.bytes.duplicate()
	var keep_c: PackedInt32Array = pl.coll.cells.duplicate()
	var keep_u: PackedByteArray = pl.coll.upper.duplicate()
	var keep_f: PackedByteArray = pl.coll.fence.duplicate()
	var keep_l: PackedByteArray = pl.coll.light.duplicate()
	var keep_d := []
	var laid := 0
	for d in dn.lifts + dn.walls:
		keep_d.append([d, (d["drawn"] as Array).duplicate(), d.get("tile_open"), d.get("shape_open")])
		for sel in [1, 0]:
			for t in 2:
				dn._stamp_table(d, t, sel)
				laid += 1
	var rects := 0
	for mask in [0x2D, 0x2F, 0x7F, 0x01, 0x10, 0x20]:
		for ang in [0, 0x400, 0x800, 0xC00]:
			dn.stamp_rect(2, 12, 12, 40, 44, 3, 2, ang, mask)
			rects += 1
	var bad := 0
	for c in KFGrid.W * KFGrid.W:
		var o := c * KFGrid.CELL
		for layer in 2:
			var l := o + 5 * layer
			var at := c * 6 + 3 * layer
			if [int(KFGrid.bytes[l + 3]), int(KFGrid.bytes[l + 2]) & 3, int(KFGrid.bytes[l + 1])] \
					!= [pl.coll.cells[at], pl.coll.cells[at + 1], pl.coll.cells[at + 2]]:
				bad += 1
		if int(KFGrid.bytes[o + 5]) != int(pl.coll.upper[c]):
			bad += 1
	KFGrid.bytes = keep_g
	pl.coll.cells = keep_c
	pl.coll.upper = keep_u
	pl.coll.fence = keep_f
	pl.coll.light = keep_l
	for e in keep_d:
		e[0]["drawn"] = e[1]
		e[0]["tile_open"] = e[2]
		e[0]["shape_open"] = e[3]
	var n := KFGrid.W * KFGrid.W * 3
	print("the stamps in step: %d tables of level 0's %d lifts and walls and %d stamp_rects laid, %d of %d cells' collision fields and upper tiles as the grid holds them" % [
		laid, keep_d.size(), rects, n - bad, n])
	return laid > 0 and bad == 0
