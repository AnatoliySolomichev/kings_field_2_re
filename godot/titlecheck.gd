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


# @port check -- a card of the check's own, the shell, its screen, and the title's screen under it
func _initialize() -> void:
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
	want = [0x1F000, -0x3C00, 0x4000]
	f["x"] = KFCard.le(want[0], 4)
	f["y"] = KFCard.le(want[1], 4)
	f["z"] = KFCard.le(want[2], 4)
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


# @port check -- the world come up, and what stands in it
func _process(_dt: float) -> bool:
	frames += 1
	if frames == 2:
		_drive()
		return false
	if frames < 5 or (root.get_node_or_null("World") == null and frames < 300):
		return false
	var w := root.get_node_or_null("World")
	var pl = w.get_node_or_null("Player") if w else null
	DirAccess.remove_absolute(ProjectSettings.globalize_path(KFCard.port_card))
	var at := [int(pl.gx), int(pl.gy), int(pl.gz)] if pl else []
	var scene := w.find_children("Cutscene", "", false, false) if w else []
	var ok := steps == ["load 1", "load_prompt", "loading", "answered true"] \
		and pl != null and at == want and scene.is_empty() and not preload("res://loadscreen.gd").opening_due
	print("the title's screen, run: CONTINUE on a card of its own -- %s; slot %d's world up %s, the player at %s for the save's %s, the opening scene %s" % [
		" -> ".join(steps), slot, str(w != null), str(at), str(want), "not played" if scene.is_empty() else "up"])
	quit(0 if ok else 1)
	return true
