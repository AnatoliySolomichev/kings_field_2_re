extends "res://framecheck.gd"
# The picture itself: the port taken through a sequence of tools/picture.py's
# as framecheck.gd takes it, state for state with the game's, and then what its
# window shows of the last frame saved, for the tool to set beside the one the
# game's own code draws of it.
#
#   python3 tools/picture.py [LEVEL ...]
#
# It needs a screen, which the tool gives it; the sequences come one after
# another, a world each.
#
# @port-file check -- the window's picture of the frames held to the game's
# @exe game

const SETTLE := 3                    # the frames Godot is given to put what was set last on the screen
var shown := -1                      # those since the sequence ran, or -1
var taken := 0                       # the pictures saved


# @port check -- the sequences' file, one of its own for each run side by side
func _file() -> String:
	return "res://" + OS.get_environment("KF_PICTURES")


# @port check -- a sequence run, its picture up, saved, and the world put away
func _process(dt: float) -> bool:
	if world == null:
		return super._process(dt)
	if shown < 0:
		var alike := _run(queue.pop_front())
		world.get_node("Scroll")._process(0.0)
		var scene := world.get_node_or_null("Cutscene")      # a new game's, which level 0 begins with
		if scene != null:
			world.remove_child(scene)
			scene.free()
		print("picture %d %s" % [taken, "alike" if alike else "APART"])
		shown = 0
		return false
	shown += 1
	if shown < SETTLE:
		return false
	root.get_viewport().get_texture().get_image().save_png("res://%s_%d.png" % [OS.get_environment("KF_PICTURES").get_basename(), taken])
	taken += 1
	shown = -1
	root.remove_child(world)
	world.free()
	world = null
	return false
