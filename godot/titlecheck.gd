extends SceneTree
# GAME.EXE's first screen run headless, end to end: a shell of the check's
# own with CONTINUE chosen (overlay_arg2 1), loadscreen.gd under it, and the
# check's own card in the slot, a save of the emulator's on it moved to level
# 0's start -- read_overlay_arg2's screen (KFMenu.open_title) checking the
# card and listing its save, the save chosen, "yes", the load -- and then the world that comes up: the
# player where the save has them, the opening scene not played.
#
#   godot-4 --headless --path out/godot --script res://titlecheck.gd
#
# @port-file check -- the title's screen and what it hands game_main, run
# @exe game

var shell: Node
var ls: Node2D
var frames := 0
var want := []
var steps := []
var slot := -1
var stage := 0
var ok := false
var first: Node


# @port check -- a card of the check's own, the shell, its screen, and the title's screen under it
func _initialize() -> void:
	KFModels.given = true
	KFDisc.timed = false
	# the emulator's first save that reads, moved to level 0's start --
	# where a new character stands -- onto a card of this check's own, slot 3
	KFCard.port_card = "user://titlecheck_none.mcd"
	var f := {}
	for s in KFCard.saves():
		var r := KFCard.load_slot(int(s["slot"]))
		if int(r[0]) == 0:
			f = r[1]
			break
	if f.is_empty():
		print("the title's screen, run: no save on the emulator's card to start from")
		quit(0)
		return
	f["block"] = PackedByteArray([0, 0, 0, 0, 0])
	want = [0x1F000, -0x3000, 0x4000]           # above the ground: the arrival puts them on it
	f["x"] = KFCard.le(want[0], 4)
	f["y"] = KFCard.le(want[1], 4)
	f["z"] = KFCard.le(want[2], 4)
	var timers: PackedByteArray = (f["timers"] as PackedByteArray).duplicate()
	timers.encode_u16(12, 900)                  # 0x801b256a: a protecting mark up, its 0x1a twice
	timers.encode_u16(14, 0)
	timers.encode_u16(16, 0)
	f["timers"] = timers
	var card := KFCard.blank()
	KFCard.put_file(card, KFCard.NAME + "3", KFCard.file(f, 3))
	KFCard.port_card = "user://titlecheck_card.mcd"
	var out := FileAccess.open(KFCard.port_card, FileAccess.WRITE)
	out.store_buffer(card)
	out.close()
	slot = 3
	var sc := GDScript.new()
	sc.source_code = "extends Node\nvar screen: Node2D\nvar overlay_arg2 := 1\n"
	sc.reload()
	shell = Node.new()
	shell.set_script(sc)
	shell.name = "Shell"
	root.add_child(shell)
	current_scene = shell
	var layer := CanvasLayer.new()
	shell.add_child(layer)
	var screen := Node2D.new()
	layer.add_child(screen)
	shell.set("screen", screen)
	ls = preload("res://loadscreen.gd").new()
	ls.shell = shell
	screen.add_child(ls)


# @port check -- the screen run a step at a time: the card, the list, the row, "yes", the load
func _drive() -> void:
	var menu: KFMenu = ls.menu
	menu.set_process(false)                         # the check steps it from here
	if menu.state == "title_probe":                 # unless its own first frame did
		menu._step(0)                               # card_state, the listing: the list
	steps.append("%s %d" % [str(menu.state), int(menu.saves.get("count", 0))])
	var confirm := int(KFPad.menu_buttons[0])
	menu._step(confirm)                             # the row chosen
	steps.append(str(menu.state))
	menu._step(confirm)                             # "yes"
	steps.append(str(menu.state))
	menu._step(0)                                   # save_load_slot, the answer, game_main's branch
	steps.append("answered %s" % str(menu.state == ""))


# @port check -- the world come up from the title, then from the pause menu's LOAD of the same save
func _process(_dt: float) -> bool:
	frames += 1
	if stage == 2:
		return _died()
	if frames == 2 and stage == 0:
		_drive()
		return false
	if stage == 0:
		if frames < 5 or (root.get_node_or_null("World") == null and frames < 300):
			return false
		var w := root.get_node_or_null("World")
		var pl = w.get_node_or_null("Player") if w else null
		var at := [int(pl.gx), int(pl.gy), int(pl.gz)] if pl else []
		var scene := w.find_children("Cutscene", "", false, false) if w else []
		var cr = w.get_node_or_null("Crossing") if w else null
		var on: int = pl.coll.at_cell(2 if int(pl.layer) != 0 else 1, int(pl.gx), int(pl.gz)) if pl else 0
		ok = steps == ["load 1", "load_prompt", "loading", "answered true"] \
			and pl != null and at == [want[0], on, want[2]] and on != want[1] and scene.is_empty() \
			and not preload("res://loadscreen.gd").opening_due and cr != null and (cr.fades as Array).size() > 0
		print("the title's screen, run: CONTINUE on a card of its own -- %s; slot %d's world up %s, the player at %s for the save's %s, on the ground at %d; the opening scene %s, the fade back running %s" % [
			" -> ".join(steps), slot, str(w != null), str(at), str(want), on,
			"not played" if scene.is_empty() else "up", str(cr != null and (cr.fades as Array).size() > 0)])
		# the save's mark on the player, as save_loaded_fixup spawns it
		var marks := _flying(w, 0x1A)
		ok = ok and marks == 2
		ok = ok and pl != null and int(pl.magic_meter) == 0    # block_zero's, which nothing restores
		if w != null:                             # and something in the air for what comes next
			pl.magic_meter = 1234
			w.get_node("Effects").spawn(0xA, 0x40, 0x1C, PackedByteArray(), [null, 0])
		# then the pause menu's LOAD of it: menu_load's list, "yes", the load
		var menu = w.get_node_or_null("UI/Menu") if w else null
		if menu == null:
			return _end(false)
		first = w
		KFGame.modal = true
		menu.visible = true
		menu.state = "load_probe"
		var confirm := int(KFPad.menu_buttons[0])
		menu.set_process(false)
		menu._step(0)
		menu._step(confirm)
		menu._step(confirm)
		menu._step(0)
		stage = 1
		frames = 0
		return false
	var w2 := root.get_node_or_null("World")
	if frames < 3 or ((w2 == null or w2 == first) and frames < 300):
		return false
	var pl2 = w2.get_node_or_null("Player") if w2 else null
	var cr = w2.get_node_or_null("Crossing") if w2 else null
	var ground: int = pl2.coll.at_cell(2 if int(pl2.layer) != 0 else 1, int(pl2.gx), int(pl2.gz)) if pl2 else 0
	var fading: int = (cr.fades as Array).size() if cr else -1
	var seen: Array = [int(pl2.gx), int(pl2.gy), int(pl2.gz)] if pl2 else []
	var ok2: bool = pl2 != null and int(pl2.gx) == int(want[0]) and int(pl2.gz) == int(want[2]) \
		and int(pl2.gy) == ground and fading > 0 and fading <= 34 and KFGame.modal \
		and not KFCrossing.place_back and not KFCrossing.status_back \
		and w2.find_children("Cutscene", "", false, false).is_empty()
	print("the title's screen, run: then the pause menu's LOAD of it, level_enter_anew -- the player at %s, on the ground at %d; %d of the 34 frames of the fade back still to run, the world held %s" % [
		str(seen), ground, fading, str(KFGame.modal)])
	# a change of level frees no effect: the one in the air, the two marks and two more
	var kept := [_flying(w2, 0x1A), _flying(w2, 0x1C)]
	print("the title's screen, run: the protecting mark's effects after CONTINUE and after LOAD with one more in the air: %s of [4, 1]; the magic meter 0 after CONTINUE, after LOAD %d as it stood at 1234" % [
		str(kept), int(pl2.magic_meter) if pl2 else -1])
	ok = ok and ok2 and kept == [4, 1] and int(pl2.magic_meter) == 1234
	if not ok:
		return _end(false)
	# and a death without the crystal on the frame it ends: new_character over them
	pl2.inventory.a[pl2.REVIVE_ITEM] = 0
	pl2.warped = 1
	pl2.gold = 555
	pl2.pstate = 0x11
	pl2.death_frames = 0x40
	first = w2
	pl2._dying()
	stage = 2
	frames = 0
	return false


# @port check -- the world after the death: a new character with what new_character writes nothing of
func _died() -> bool:
	var w := root.get_node_or_null("World")
	if frames < 3 or ((w == null or w == first) and frames < 300):
		return false
	var pl = w.get_node_or_null("Player") if w else null
	var got := [int(pl.magic_meter), int(pl.warped), int(pl.gold), int(pl.hp), int(pl.hp_max), int(pl.pstate)] if pl else []
	print("the title's screen, run: then a death without the crystal: the magic meter, the warp's byte, the gold, HP of its most and the state %s of [1234, 1, 0, 50, 50, 0]" % str(got))
	return _end(got == [1234, 1, 0, 50, 50, 0])


# @port check -- the slots in use of a kind in a world's effect_slots
func _flying(w: Node, kind: int) -> int:
	var fx = w.get_node_or_null("Effects") if w else null
	var n := 0
	for k in 128 if fx != null else 0:
		if fx.m[0x4C * k] != 0xFF and fx.m[0x4C * k + 1] == kind:
			n += 1
	return n


# @port check -- the check's card gone, and the answer
func _end(good: bool) -> bool:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(KFCard.port_card))
	quit(0 if good else 1)
	return true
