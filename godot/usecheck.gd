extends SceneTree
# A level's world run headless, the player put before its objects in turn and
# USE pressed, for the script errors no other check walks into. Since
# 2026-11-23 the rows of the object table are KFObjRec objects, and four
# places that still took one for a Dictionary raised a script error and left
# the function -- one of them froze the world on every take -- with every
# check passing; a run of this over level 0 found two of them.
#
#   godot-4 --headless --path out/godot --script res://usecheck.gd -- LEVEL [fight]
#   python3 tools/usecheck.py [--fight] [LEVEL ...]   every level built, the errors counted
#
# With `fight` the targets are the level's creatures instead, the player
# 0x400 short of each with every spell learned (F11's) and the MP kept full,
# the attack and the magic buttons pressed by turns. With `talk`, the
# creatures that have a conversation, the player 0x300 short of each, USE
# and the menus' cancel pressed by turns: the lines, the talker's animation,
# the shops, the inns and the sage opened and left.
#
# Up to 25 of the level's records, spread over the table -- not the save
# points, the crossings, the pads, the teleports, the zones or the sky -- the
# player 0x300 short of each and facing it, USE pressed every 10 frames for
# 180 at 60 frames a second, as the game's ticks go by the clock. The card is
# a file of its own, the HP kept full. A death enters the level anew and the
# run goes on in the next world; a scene's movie holds the world to its end,
# as the game's reads no button. What it prints: each target, and the ones
# the world was still held after.
#
# @port-file check -- the world's paths under USE, for script errors
# @exe game

const SKIP := [0x0E, 0xE0, 0xEB, 0xE8, 0x1F, 0xF0, 0xF2]
const MOST := 25
const SPAN := 180                       # frames for each target
const TALK_SPAN := 600                  # for a conversation: the talker's animations, the lines
const PRESS := 10                       # USE every this many frames

var world: Node
var level := 0                          # the level the run began on
var fight := false                      # the creatures and the attack, not the objects and USE
var talk := false                       # the creatures with a conversation, USE and cancel
var pl: Node
var frames := 0
var targets := []
var at := -1
var started := 0
var held := 0


# @port check -- the level's world put up, the card a file of the check's own
func _initialize() -> void:
	var lv := int(OS.get_cmdline_user_args()[0])
	level = lv
	var mode: String = OS.get_cmdline_user_args()[1] if OS.get_cmdline_user_args().size() > 1 else ""
	fight = mode == "fight"
	talk = mode == "talk"
	KFGame.level = lv
	KFGame.block = [lv, lv, lv, 0xFF, 0xFF]
	KFCard.port_card = "user://usecheck_card.mcd"
	Engine.max_fps = 60
	world = load("res://world%02d.tscn" % lv).instantiate()
	root.add_child(world)
	current_scene = world


# @port check -- the opening scene ended, the targets chosen, then each in turn
func _process(_dt: float) -> bool:
	frames += 1
	if frames == 5:
		for n in world.find_children("*", "", true, false):
			if n.has_method("_finish") and str(n.get_script().resource_path).ends_with("cutscene.gd"):
				n.call("_finish")
	if not is_instance_valid(world):
		if current_scene == null or not is_instance_valid(current_scene) \
				or current_scene.get_node_or_null("Player") == null:
			return false
		world = current_scene             # a death enters the level anew
		pl = world.get_node("Player")
		print("usecheck: the level entered anew at frame %d" % frames)
	if frames == 30:
		_choose()
	if pl != null:
		pl.hp = pl.hp_max
		if fight:
			pl.mp = int(pl.character.get("mp_max", pl.mp))
	if started == 0:
		return false
	var phase := (frames - started) % (TALK_SPAN if talk else SPAN)
	if phase == 0:
		if KFGame.modal and at >= 0:
			held += 1
			print("usecheck: still held after slot %d: %s" % [int(targets[at]), _holding()])
		at += 1
		if at >= targets.size():
			print("usecheck: level %d, %d targets, held after %d" % [level, targets.size(), held])
			quit(0)
			return true
		_before(int(targets[at]))
	var slot := KFPad.USE
	if fight:
		slot = KFPad.ATTACK if (phase / PRESS) % 2 == 0 else KFPad.ACTION
	var bit: int = KFPad.binding[slot] if not KFPad.binding.is_empty() else 0x20
	if talk and (phase / PRESS) % 3 == 2:
		bit = int(KFPad.menu_buttons[1])     # cancel: a line ends the call, a menu closes
	KFPad.live_word = bit if phase % PRESS == PRESS / 2 else 0
	return false


# Up to MOST records of the table, spread over it, of the opcodes USE may
# reach without leaving the level or the world.
# @port check -- the targets, and the pad taken from the check
func _choose() -> void:
	pl = world.get_node("Player")
	var all := []
	if fight or talk:
		if fight:
			pl._learn_all()
		var list: Array = world.get_node("Actors").get("actors")
		for k in list.size():
			if list[k] != null and (fight or not KFTalk.script_for(level, int(list[k]["kind"])).is_empty()):
				all.append(k)
	else:
		for k in KFObjTable.COUNT:
			if KFObjTable.u16(k, 6) != 0xFF and not (KFObjTable.u8(k, 4) in SKIP):
				all.append(k)
	var step := maxi(1, all.size() / MOST)
	for i in range(0, all.size(), step):
		targets.append(all[i])
	KFPad.from_emulator = true
	started = frames


# What holds the world, as loot.gd and the menus keep it.
# @port check -- the held world's reason, for the report
func _holding() -> String:
	var lo = world.get_node_or_null("Loot")
	var menu = world.get_node_or_null("UI/Menu")
	var doc = world.get_node_or_null("UI/Document")
	if lo == null:
		return "?"
	var out := []
	if not lo.give.is_empty(): out.append("a give")
	if not lo.talking.is_empty(): out.append("a call, pc %d" % int(lo.talking.get("pc", -1)))
	if lo.talk_held >= 0 or lo.talk_ending: out.append("the talker's animation")
	if lo.after_service: out.append("a service")
	if not lo.light.is_empty(): out.append("a light, %d frames" % lo.light.size())
	if not lo.choosing.is_empty(): out.append("a choice")
	if not lo.fountain.is_empty(): out.append("a fountain or scene")
	if lo.reading != null: out.append("a page")
	if menu != null and str(menu.state) != "": out.append("the menu %s" % str(menu.state))
	if doc != null and doc.is_open(): out.append("a line up")
	return ", ".join(out) if not out.is_empty() else "nothing of loot.gd's"


# The player 0x300 short of record k along z, facing it; with `fight`,
# 0x400 short of creature k where it stands now.
# @port check -- the player put before a target
func _before(k: int) -> void:
	var x := KFObjTable.s32(k, 0x14)
	var y := KFObjTable.s32(k, 0x18)
	var z := KFObjTable.s32(k, 0x1C)
	var back := 0x300
	if fight or talk:
		var a = (world.get_node("Actors").get("actors") as Array)[k]
		if a == null:
			print("usecheck: creature %d gone" % k)
			return
		x = int(a["x"])
		y = int(a["y"])
		z = int(a["z"])
		back = 0x400 if fight else 0x300
	pl.flying = false
	pl.gx = x
	pl.gy = y
	pl.gz = z - back
	pl.facing = pl.coll.vec_angle(x - pl.gx, z - pl.gz) & 0xFFF
	if fight or talk:
		print("usecheck: creature %d" % k)
	else:
		print("usecheck: slot %d, opcode 0x%x, type %d" % [k, KFObjTable.u8(k, 4), KFObjTable.u16(k, 6)])
