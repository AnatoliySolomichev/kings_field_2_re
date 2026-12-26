extends SceneTree
# The game played by nobody: a level's scene as a player has it, every node at
# its own _process, a pad's word drawn at random and held a while -- the walk,
# the blows, USE, spells, the menus and what they lead to, level after level --
# until so many frames have gone. Nothing is compared: a script's error is
# Godot's to print, and what is watched is that the world goes on (`_stuck`).
#
#   godot-4 --headless --fixed-fps 60 --path DIR --script res://playcheck.gd -- LEVEL SEED FRAMES
#
# @port-file check -- the running game, played at random
# @exe game

var level := 0
var most := 36000
var frames := 0
var rg := RandomNumberGenerator.new()
var word := 0
var left := 0
var stood := ""
var since := 0
var seen := {}
var held_up := 0
var nodes := 0
var out := false


# @port check -- the level's scene, put up as the title leaves it
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	level = int(a[0]) if a.size() > 0 else 0
	rg.seed = 100 * (int(a[1]) if a.size() > 1 else 1) + level
	most = int(a[2]) if a.size() > 2 else most
	seed(rg.seed)
	KFCard.port_card = "user://playcheck%d.mcd" % OS.get_process_id()
	var card := FileAccess.open(KFCard.port_card, FileAccess.WRITE)
	card.store_buffer(KFCard.blank())
	card.close()
	KFPad.from_emulator = true
	change_scene_to_file("res://world%02d.tscn" % level)


# @port check -- a word a frame, and the end
func _process(_dt: float) -> bool:
	frames += 1
	if left <= 0:
		_draw_word()
		var up = current_scene.get_node_or_null("UI/Menu") if current_scene != null else null
		if up != null and str(up.state) != "":      # out of the menus again before long
			held_up += 1
			if held_up > 25:
				word = 0 if held_up % 2 == 0 else int(KFPad.binding[KFPad.PAUSE]) if str(up.state) == "pause" else int(KFPad.menu_buttons[1])
				left = 3
		else:
			held_up = 0
	left -= 1
	KFPad.from_emulator = true              # ghost.gd puts it off
	KFPad.live_word = word
	if current_scene != null and frames % 60 == 30:      # a movie has nobody to watch it
		for n in current_scene.find_children("*", "", true, false):
			if n.has_method("_finish") and n.get_script() != null and str(n.get_script().resource_path).ends_with("cutscene.gd"):
				n.call("_finish")
	var pl = current_scene.get_node_or_null("Player") if current_scene != null else null
	var menu = current_scene.get_node_or_null("UI/Menu") if current_scene != null else null
	var sc := "none" if current_scene == null else current_scene.scene_file_path.get_file()
	if pl != null and pl.flying:
		pl.flying = false
	if pl != null and int(pl.get("hp")) < 200 and rg.randf() < 0.002:      # seldom let die
		pl.set("hp", 200)
	if pl != null and frames % 900 == 450 and not KFGame.modal and int(pl.pstate) == 0:
		_go_somewhere(pl)
	if pl != null and frames % 1800 == 900:      # and a pack to try, the pads' MP
		for i in 150:
			if rg.randf() < 0.4:
				pl.inventory.a[i] = [1, 1, 2, 9][rg.randi() % 4]
		pl.set("mp", 900)
	var now := "%s %s %s" % [sc, "-" if pl == null else "%d,%d,%d,%d state %d" % [pl.gx, pl.gy, pl.gz, pl.facing, pl.pstate], "-" if menu == null else str(menu.state)]
	var kind := "%s %s %s %s" % [sc, "-" if pl == null else str(pl.pstate), "-" if menu == null else str(menu.state), KFGame.modal]
	seen[kind] = int(seen.get(kind, 0)) + 1
	if now != stood:
		stood = now
		since = frames
	elif frames - since == 3600:
		print("playcheck STUCK for a minute at frame %d: %s modal %s busy %s word 0x%x" % [frames, now, KFGame.modal, KFGame.level_change_busy, word])
	if frames == 3600:
		nodes = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	if pl != null and (absi(pl.gx) > 0x40000 or absi(pl.gz) > 0x40000 or absi(pl.gy) > 0x40000) and not out:
		out = true
		print("playcheck OUT of the level at frame %d: %s" % [frames, now])
	if frames >= most:
		var scenes := {}
		for k in seen:
			var s0 := str(k).split(" ")[0]
			scenes[s0] = int(scenes.get(s0, 0)) + int(seen[k])
		print("playcheck: level %d: %d frames, %d kinds of moment, the scenes %s, nodes %d at a minute and %d now, %d orphans" % [level, frames, seen.size(), str(scenes),
			nodes, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))])
		DirAccess.remove_absolute(ProjectSettings.globalize_path(KFCard.port_card))
		return true
	return false


# @port check -- the next word and how long it is held
func _draw_word() -> void:
	left = [2, 4, 8, 20, 60][rg.randi() % 5]
	var pick := rg.randf()
	if pick < 0.15:
		word = 0
	elif pick < 0.55:
		word = [KFPad.UP, KFPad.UP, KFPad.UP | KFPad.LEFT, KFPad.UP | KFPad.RIGHT, KFPad.LEFT, KFPad.RIGHT, KFPad.DOWN][rg.randi() % 7]
	elif pick < 0.9:
		word = [KFPad.CROSS, KFPad.CROSS, KFPad.SQUARE, KFPad.TRIANGLE, KFPad.CIRCLE, KFPad.UP | KFPad.SQUARE, KFPad.UP | KFPad.TRIANGLE][rg.randi() % 7]
		left = mini(left, 8)
	elif pick < 0.98:
		word = [KFPad.L1, KFPad.R1, KFPad.L2, KFPad.R2, KFPad.SELECT, KFPad.START][rg.randi() % 6]
	else:
		word = rg.randi() & 0xFFFF


# @port check -- the player set down by an object or a creature drawn at random, faced
func _go_somewhere(pl) -> void:
	var at := []
	var loot = current_scene.get_node_or_null("Loot")
	var an = current_scene.get_node_or_null("Actors")
	if loot != null and rg.randf() < 0.7:
		for s in loot.rows:
			at.append(loot.rows[s]["pos"])
	elif an != null:
		for a in an.actors:
			if a != null and int(a["st"]) != an.GONE:
				at.append(Vector3i(int(a["px"]), int(a["py"]), int(a["pz"])))
	if at.is_empty():
		return
	var p: Vector3i = at[rg.randi() % at.size()]
	var away: Vector2i = [Vector2i(0, -0x400), Vector2i(0, 0x400), Vector2i(-0x400, 0), Vector2i(0x400, 0)][rg.randi() % 4]
	pl.gx = p.x + away.x
	pl.gy = p.y
	pl.gz = p.z + away.y
	pl.facing = pl.coll.vec_angle(p.x - pl.gx, p.z - pl.gz) & 0xFFF
