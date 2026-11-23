extends SceneTree
# The world of a level run headless, as the self-test cannot: its scene
# (world00.tscn) put up, the scene it opens with ended, 240 frames played,
# and then what holds between the port's parts as they run --
#
#   the object table (objtable.gd) as loot.gd's views() has every object;
#   walk.gd's choice of what is drawn, slot for slot, as the table says;
#   the first frame's rule and the table's alike on every record it had;
#   a thing a chest hides left out, and drawn once it is out at the feet.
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
	var ok := _objects()
	if not ok:
		quit(1)
	return ok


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
