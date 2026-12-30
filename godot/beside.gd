extends "res://livecheck.gd"
# The port in a window beside the emulator, both on one recorded playthrough:
# the port is put where a keyframe stands, and after that it is given what the
# hands did and nothing else -- livecheck.gd's game, but one that differs is not put
# back: it goes on with its own creatures, doors and chances, so that what
# comes apart is seen to. A pass is begun when the emulator is through with
# the one before; inside one the blanks go by the clock. The panel says which
# frame first differed and in what, and how far the two are from each other now;
# Home puts the port where the emulator is, and it is put there by itself once it
# has gone its own way for ten seconds.
#
#   python3 tools/beside.py SESSION:KEY
#   KF_LIVE=LIVE.TXT godot-4 --fixed-fps 60 --disable-vsync --path PROJECT --script res://beside.gd -- FILE...
#
# The files are one keyframe's after another's, gone through without a stop. Without
# KF_LIVE it waits for nobody: how far the port gets on the pad alone.
#
# @port-file check -- the running game on a recording's pad, in a window beside the emulator
# @exe game

const PATIENCE := 60                # the frames past a pass's own length (_long_there) before it is taken that the port is in something the game is not
const NEAR := 0x100                 # a creature so far from the game's own is out of its place
const OWN_WAY := 150                # the passes apart after which it is put back, ten seconds
const END := -2                     # told to go: the tool is stopped, and a Godot out of a snap takes no signal
const GONE := 1 << 30               # no emulator, or none any more: the port goes on by itself

var told_by := ""                   # the emulator's line of every frame (emu/kfrec.lua live)
var at_frame := -1                  # the recording's frames gone by here
var last := 0                       # when the frame before was run, in microseconds
var astray := false                 # in a menu or a page of its own, the game's passes going by
var home := false                   # to be put where the emulator is
var held_home := false
var first_why := ""                 # the first difference since the port was put anywhere
var alike := 0                      # the passes alike before it
var apart := 0                      # and those that differed since
var seen := 0                       # the emulator's frame, last looked at
var said := false
var panel: Label
var files: Array = []               # the keyframes to come, their files
var ahead := {}                     # the first of them as it is read: {"task", "d"}
var put_back := 0                   # how many times the port has been put where the emulator is


# @port check -- the file, the emulator's line and the panel
func _initialize() -> void:
	super._initialize()
	files = Array(OS.get_cmdline_user_args().slice(1))
	told_by = OS.get_environment("KF_LIVE")
	var over_all := CanvasLayer.new()
	over_all.layer = 120
	root.add_child(over_all)
	panel = Label.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 8)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.add_theme_font_size_override("font_size", 15)
	panel.add_theme_color_override("font_outline_color", Color.BLACK)
	panel.add_theme_constant_override("outline_size", 6)
	over_all.add_child(panel)
	_panel()


# @port check -- the next keyframe's file begun to be read on a thread, once this one's is nearly through
func _read_ahead_of_it() -> void:
	if queue.size() > 1 or not ahead.is_empty() or files.is_empty() or not FileAccess.file_exists(files[0]):
		return
	var from: String = files.pop_front()
	var to := {}
	to["task"] = WorkerThreadPool.add_task(func(): to["d"] = document(from))
	ahead = to


# @port check -- and its sequences taken, when this one's are all gone by
func _take_ahead() -> void:
	if not queue.is_empty() or ahead.is_empty():
		return
	WorkerThreadPool.wait_for_task_completion(int(ahead["task"]))
	queue = ahead["d"]["sequences"]
	seqs += queue.size()
	doc_grids = ahead["d"].get("grids", {})
	grids.clear()
	ahead = {}


# @port check -- the emulator's frame, -1 before its first, GONE when there is none, END when it is all over
func _emulators() -> int:
	if told_by == "":
		return GONE
	var f := FileAccess.open(told_by, FileAccess.READ)
	if f != null:
		var head := f.get_buffer(12).get_string_from_ascii().get_slice(" ", 0)
		if head == "end":
			return END
		if head == "gone":
			return GONE
		if head.is_valid_int():
			seen = int(head)
			return seen
	return seen if seen > 0 else -1


# @port check -- a frame of the port's when it is due: a pass once the emulator is through with the last, its blanks by the clock
func _process(dt: float) -> bool:
	var theirs := _emulators()
	if theirs == END:
		return true
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:      # every world that comes in takes it, and a mouse moved over the window turned the head
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_read_ahead_of_it()
	if live.is_empty() and world == null:
		_take_ahead()
		while queue.size() > 1 and int(queue[1]["at"]) <= seen:      # where the emulator is by now
			queue.pop_front()
	if live.is_empty() or over:
		return super._process(dt)
	var down := Input.is_physical_key_pressed(KEY_HOME)
	if down and not held_home:
		home = true
	held_home = down
	if not under and theirs < at_frame:
		paused = true
		if not said:
			said = true
			print("READY")
		OS.delay_msec(2)
		return false
	paused = false
	if told_by != "" and (theirs <= at_frame or theirs == GONE):      # level with it, or alone in its window: no quicker than the console
		while Time.get_ticks_usec() - last < 16600:
			OS.delay_usec(500)
	last = Time.get_ticks_usec()
	if under and alone.is_empty():
		var its := int(live["frames"][pass_at][22][3])
		var end := _long_there()
		if theirs > at_frame + its and since > end + (0 if astray else PATIENCE):
			if home:                       # out of it, and in again where the next sequence begins
				over = true
				home = false
				return false
			astray = true
			_goes_by()
	return super._process(dt)


# How long the game was in the pass, to the drawing of its last frame: a window behind
# the emulator may have a thing's flight back to its place or a save to see through
# yet, long after the last stroke of the hands.
# @port check -- the blanks from the pass's beginning to its last frame's or its last stroke
func _long_there() -> int:
	var at: Array = live["frames"][pass_at][22]
	return maxi(int(at[1][-1]) - int(at[0]), int(_strokes()[-1][0]) if not _strokes().is_empty() else 0)


# @port check -- never given up: the recording goes on without it (_goes_by)
func _long() -> int:
	return 1 << 30


# @port check -- where a sequence begins, and a clean sheet
func _begins(s: Dictionary) -> void:
	super._begins(s)
	at_frame = int(s["at"])
	first_why = ""
	alike = 0
	apart = 0
	astray = false
	_panel()


# @port check -- a pass of the game's the port is not through its own for
func _goes_by() -> void:
	var fr: Array = live["frames"][pass_at]
	ran = int(fr[22][3])
	at_frame += ran
	since = 0
	_on(fr)
	_differs_now("порт в своём меню или странице, а игра идёт дальше")
	_on_to_next()


# @port check -- the port's pass through: beside the game's, and nothing put right
func _passed() -> void:
	under = false
	astray = false
	_looked()
	if not alone.is_empty():
		var a: Array = alone[0]
		at_frame += int(a[1])
		if a.size() > 4 and a[4] is Array:      # of a change of level
			_beside(a[4])
		_on_to_next()
		return
	var fr: Array = live["frames"][pass_at]
	at_frame += int(fr[22][3])
	_beside(fr)
	if home:
		home = false
		_home(int(fr[1]))
	_on_to_next()


# @port check -- what a pass left, against the game's, counted and shown
func _beside(fr: Array) -> void:
	ran = int(fr[22][3])
	asked += ran
	n += 1
	_on(fr)
	var why := _unlike(fr)
	if why == "" or _drawn_only(fr):
		ok += 1
		alike += 1 if first_why == "" else 0
	else:
		lost += ran
		_differs_now(why)
	_panel()


# @port check -- a pass that is not the game's, the first of them kept
func _differs_now(why: String) -> void:
	apart += 1
	home = home or told_by != "" and apart >= OWN_WAY
	if first_why == "":
		first_why = "кадр %d: %s" % [at_frame, why]
		print("DIFF " + _where(live, pass_at) + ": " + first_why)
	_panel()


# @port check -- the port put where the emulator stands: on another level, where the next sequence begins
func _home(rand: int) -> void:
	put_back += 1
	if int(world.get_node("Player")._level()) != int(live["level"]):
		over = true
		return
	_there(rand, pass_at + 1)
	first_why = ""
	alike = 0
	apart = 0


# @port check -- the game's side put into the port, so many passes into the sequence
func _there(rand: int, gone: int) -> void:
	_put_as(world.get_node("Player"), world.get_node("Actors"), side)
	world.get_node("Actors").frame = int(live["midway"]["ticks"]) + gone      # by which each creature's turn to be looked at comes
	KFRand.next = rand


# The sequence after this one gone on with, nothing put into the port. But a keyframe's
# first is the emulator's own, from its saved state, and the game's side up to it may
# have come a byte off that by itself: a port that was alike to there is put where the
# keyframe stands, and not told that it differs.
# @port check -- the next sequence with the port as it stands, or the end
func _next() -> void:
	var seam := queue.is_empty()
	_take_ahead()
	if queue.is_empty():
		over = true
		return
	_goes_into(queue.pop_front())
	at_frame = int(live["at"])
	if seam and first_why == "" and int(world.get_node("Player")._level()) == int(live["level"]):
		_there(int(live["seed"]), 0)


# @port check -- the same past a change of level or a save read, wherever the port came out
func _came_out() -> void:
	_next()


# @port check -- what the panel says: the frames, the first difference and how far apart the two are
func _panel() -> void:
	if at_frame < 0:
		panel.text = "загружаю уровень..."
		return
	var t := "кадр записи %d%s%s\n" % [at_frame, "" if told_by == "" else ", эмулятор %d" % seen,
		"" if put_back == 0 else ", порт возвращён к эмулятору: %d" % put_back]
	if first_why == "":
		t += "расхождений нет, кадров подряд: %d" % alike
	else:
		t += "совпадало подряд: %d, с расхождением: %d\nпервое: %s\n" % [alike, apart, first_why.left(150)]
		t += _apart() + "\nHome -- поставить порт туда, где эмулятор"
	panel.text = t


# @port check -- the player and the creatures of the two, now
func _apart() -> String:
	if world == null or side.is_empty():
		return ""
	var pl = world.get_node("Player")
	if int(pl._level()) != int(live["level"]):
		return "порт на уровне %d, эмулятор на %d" % [int(pl._level()), int(live["level"])]
	var b: PackedByteArray = side["block"]
	var x := b.decode_s32(0x801B25F0 - KFPlayerBlock)
	var z := b.decode_s32(0x801B25F8 - KFPlayerBlock)
	var out := 0
	var hurt := 0
	var a: PackedByteArray = side["actors"]
	for k in KFActorTable.COUNT:
		var o := 0x88 * k
		var mine = world.get_node("Actors").actors[k]
		var there := a[o] != KFActorTable.FREE
		var here: bool = mine != null and int(mine["cat"]) != KFActorTable.FREE
		if there != here:
			out += 1
		elif there and (absi(a.decode_s32(o + 0x2C) - int(mine["px"])) > NEAR or absi(a.decode_s32(o + 0x34) - int(mine["pz"])) > NEAR):
			out += 1
		if there and here and a.decode_u16(o + 0x1A) != int(mine["hp"]):
			hurt += 1
	return "игрок: %.2f клетки друг от друга, HP в порте %d, в эмуляторе %d\nсуществ не на своём месте: %d, с другим здоровьем: %d" % [
		Vector2(x - pl.gx, z - pl.gz).length() / 2048.0, int(pl.hp), b.decode_u16(0x801B24FC - KFPlayerBlock), out, hurt]


# @port check -- what the whole of it came to
func _counted() -> String:
	return "BESIDE %d of %d passes alike" % [ok, n]
