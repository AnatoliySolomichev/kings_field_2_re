extends Node
# The game's creature activation machine, run over the level's actors.
#
# Transcribed from GAME.EXE, not tuned: `0x8004c1f0` and the loop in
# `actor_tick_driver` (0x80052e5c) that calls it. tools/actors.py is the same
# machine in Python and FORMATS.md section 17 the long form; read one of them
# before changing a line here.
#
# Every actor has a state, the game's byte +9, and render_walk draws a creature
# only while it is 1. So what the player sees is not all 58 creatures of level 0
# but the few this machine has woken:
#
#   0 dormant  waits for the player to come within (act + 1) cells, and then by
#              category: 0 must also be beyond act cells -- it appears at the
#              rim of the ring, never in front of you -- and win rand()>>7
#              against its chance byte; 1 needs the ring only; 2 no ring, and
#              rolls rand()>>4 every time it is looked at
#   1 up       drawn; beyond deact cells it goes back to 0, at home
#   2 held     not drawn; walking out past deact cells is the only release
#   3 gone     never again, and kept across visits (0x8005efd4)
#
# Slot k is looked at in the frames where frame & 3 == k & 3, and every slot in
# the first pass after a level loads: the load sets 0x801b24f2 and game_main
# clears it after one pass.
#
# What an awake creature then does -- actor_tick's behaviours -- is ai.gd, run
# from _pass. F10 kills the nearest awake one, to try the rules on -- not X,
# which is the emulator's CROSS and the port's too.
#
# @exe game

const TICK_HZ := 15.0          # the game's frame, four blanks: see player.gd
const HOLD := preload("res://hold.gd")
const EFFECTS := preload("res://effects.gd")   # draw_transform, draw_model_plain's matrices
const STATUE_FRAMES := 16       # a statue's scene's frames once its creature is up
const SLOTS := 200
const DORMANT := 0
const ACTIVE := 1
const HELD := 2
const GONE := 3
const NO_Y := 0xFFFF
const FREE := 0xFF

# What 0x8005efd4 writes for a level when the player leaves it -- slot and 3-or-0
# for every category-1 actor -- and apply_level_state puts back on the next
# load: KFLevelState keeps it, in the level's stream. The epoch this scene was
# made in, so that one made before a save was put back writes nothing.
var made_epoch := -1

var level := 0
var actors := []               # a Dictionary per slot, null where empty
var talk_frames := []          # a talker's frames to draw, [anim, clock] (play_talk)
var talk_actor = null          # whose
var talk_restore := -1         # its +0xc after the last, or -1
var nodes := {}                # slot -> its node in the Creatures scene
static var frame := 0          # 0x8018facc, the passes actor_tick_driver has made: no change of level touches it
var spawn_anywhere := true     # 0x801b24f2
var show_all := false
var pace := HOLD.new()         # the time of a talker's frames and a statue's
var changes := 0
# use_item's scene for one of block 6's statues while it runs (statue_begin),
# else {}: the world held, this file's frames go on
var statue := {}
const MAKES := 0x76                  # the volley's arm that makes a creature
var awake_now := []                  # the creatures awake in the pass that runs, one just made among them
var shown := -1
var last := PackedStringArray()
var player: Node3D
var coll: KFCollision          # for the game's square root
var ai: KFCreatureAI           # what an awake creature does (ai.gd)
var kinds := {}                # kind -> its fields and behaviours, aiNN.json
const LOOT := preload("res://loot.gd")   # game_basis, the game's turn in Godot's axes
var skins := {}                # slot -> its animated mesh (KFAnim), see _skin


# The level's creatures come in as level_load makes them: the port's own
# actor_table_build over the level's records (actortable.gd level_in), each
# slot's row read off that table; actorsNN.json -- tools/actors.py's reading
# of the same records -- only when the project has not the records.
# @orig game:0x8005f444 apply_level_state  status:verified -- the first section, the category-1 states put back from the level's stream (KFLevelState): tools/objectframe.py, the level left and come back to over all 28 levels, a third of the locks and of the +0x39 strewn, keys on the pedestals, things taken and made, creatures killed: 215 of 215 returns, the 200 creatures' records after (godot/objectcheck.gd); the table is KFActorTable's, reading aiNN.json and animNN.json and finding the nodes is the port's
func _ready() -> void:
	player = get_node_or_null("../Player")
	# the level in hand: the scene sets nothing here, and a level other than 0
	# took level 0's creatures until this was read off KFGame
	level = KFGame.current_level()
	actors.resize(SLOTS)
	if player and player.get("coll") is KFCollision:
		coll = player.get("coll")
		coll.others = marks_cell
	else:
		coll = KFCollision.new()
		coll.load_from("res://coll%02d.json" % level)
	take_rows(table_rows(coll, level))     # none on level 21, whose bows still want the rest
	var root := get_node_or_null("../Creatures")
	if root:
		for k in SLOTS:
			if actors[k] != null:
				var n := root.find_child("a%03d" % k, true, false)
				if n is Node3D:
					nodes[k] = n
	ai = KFCreatureAI.new()
	ai.coll = coll
	ai.rand = Callable(self, "_rand")
	ai.hear = Callable(self, "_heard")
	var af := FileAccess.open("res://ai%02d.json" % level, FileAccess.READ)
	if af:
		var ad = JSON.parse_string(af.get_as_text())
		if typeof(ad) == TYPE_DICTIONARY:
			kinds = kinds_of(ad["kinds"])
	KFPoseCache.flush()                        # the slots of the level left (level_load, 0x800186b4)
	KFAnim.load_from("res://anim%02d.json" % level)      # each takes its skin as it is first posed
	made_epoch = KFLevelState.epoch
	var st := KFLevelState.decoded(level)     # the level's stream, if it was left or saved
	for pair in st.get("actors", []):
		if int(pair[0]) < SLOTS and actors[int(pair[0])] != null:
			actors[int(pair[0])]["st"] = int(pair[1])
	refresh()


# The rows as creatures, each asleep at home.
# @port data -- a creature's fields out of its row
func take_rows(rows: Array) -> void:
	for row in rows:
		var a := {}
		for key in row:
			var v = row[key]
			a[key] = int(v) if typeof(v) == TYPE_FLOAT else v
		a["st"] = DORMANT
		a["ry"] = a["yaw"]
		a["floor"] = int(a["layer"])     # +3, the floor it stands on: actor_spawn's, then actor_move_vertical's
		a["px"] = a["x"]                 # where actor_table_build stood it
		a["py"] = a["y"]
		a["pz"] = a["z"]
		if KFActorTable.level == level and KFActorTable.bytes.size() == KFActorTable.SIZE:
			KFActorTable.kept(int(a["slot"]), a)
		actors[a["slot"]] = a


# The kinds as aiNN.json has them, by number, every field a whole number.
# @port data -- aiNN.json's kinds (tools/ai.py kinds_doc) as the machine reads them
static func kinds_of(doc: Dictionary) -> Dictionary:
	var out := {}
	for key in doc:
		var kd: Dictionary = doc[key]
		var recs := []
		for r in kd["behaviours"]:
			var raw := []
			for v in r:
				raw.append(int(v))
			recs.append(raw)
		kd["behaviours"] = recs
		for field in ["accel", "turn_accel", "fall", "crush", "radius", "height",
				"weight", "arc_face", "arc_back", "hp", "exp", "gold", "scale", "model_byte"]:
			kd[field] = int(kd.get(field, 0x1000 if field == "scale" else 0))
		var dfn := []
		for v in kd.get("defence", []):
			dfn.append(int(v))
		kd["defence"] = dfn
		out[int(key)] = kd
	return out


# The level's rows, one per slot that is not empty: off the table the port's
# actor_table_build makes (KFActorTable.level_in), or, when the project has
# not the level's records, as actorsNN.json has them. [] when neither is.
# @port data -- the rows out of KFActorTable, else out of actorsNN.json (tools/actors.py)
static func table_rows(c: KFCollision, lv: int) -> Array:
	var out := []
	if KFActorTable.level_in(c, lv):
		for k in SLOTS:
			var r = KFActorTable.row(k)
			if r != null:
				out.append(r)
		return out
	var f := FileAccess.open("res://actors%02d.json" % lv, FileAccess.READ)
	if f == null:
		push_warning("actors: res://actors%02d.json is missing" % lv)
		return out
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_ARRAY:
		push_warning("actors: res://actors%02d.json is not a list" % lv)
		return out
	return d


# level_state_write's first section: the slot and +9 of each category-1
# actor, which KFLevelState.encode writes as 3 or 0.
# @orig game:0x8005f00c level_state_write+0x38  status:verified -- the walk over the 200 slots for category 1, the stream KFLevelState's: tools/objectframe.py, the level left and come back to over all 28 levels, a third of the locks and of the +0x39 strewn, keys on the pedestals, things taken and made, creatures killed: 215 of 215 returns, the stream byte for byte as the level is left (godot/objectcheck.gd)
func into_state() -> void:
	var keep := []
	for k in SLOTS:
		var a = actors[k]
		if a != null and int(a["cat"]) == 1:
			keep.append([k, int(a["st"])])
	KFLevelState.actor_parts[level] = keep


var written := false                 # a crossing begun: the stream is of that moment


# @port engine -- the level left: the table's bytes kept, and the creatures' part of its stream
func _exit_tree() -> void:
	KFActorTable.leave(actors)
	if made_epoch == KFLevelState.epoch and not written:
		into_state()


# @port engine -- runs _pass at the game's 15 frames a second
func _process(dt: float) -> void:
	if player == null or nodes.is_empty():
		return
	if pace.standing(dt) or KFGame.modal and statue.is_empty() and talk_frames.is_empty():   # object_give's frames: they stand still
		return
	if bool(statue.get("over", false)):
		_statue_over()
	# a talker's animation or a statue's scene: their frames, the world held
	# (the frame does not turn, so they keep a clock of their own)
	if not talk_frames.is_empty() or not statue.is_empty():
		for _i in pace.due(dt):
			if pace.stands:
				break
			if not talk_frames.is_empty():
				_talk_tick()
			elif not statue.is_empty():
				_statue_tick()
	else:
		pace.rest()
	if changes != shown:
		refresh()
	_cull()


# actor_tick_driver in its place in game_main's frame, after
# player_controller (player.gd _tick calls it); following the emulator the
# creatures are the game's.
# @port engine -- actor_tick_driver a frame of the game's, as player.gd's frame asks
func game_frame() -> void:
	if player == null:
		return
	if KFGame.modal or not talk_frames.is_empty() or not statue.is_empty():
		return
	if not KFGame.follow:
		_pass(int(player.get("gx")), int(player.get("gz")))


# render_walk's creature loop's marks, a frame of the game's, by the view of
# that frame (player.gd _render_walk calls it, in the frames a routine holds
# too). Until 2026-12-26 they were made right after the creatures' logic, by
# the view of the frame before.
# @port engine -- _banks where render_walk makes the marks
func render_step() -> void:
	if player != null:
		_banks()                   # none here lets go of the level before's


# script_interpreter's actor_set_animation calls for a talker, as frames to
# draw one a frame of the game while the world holds still -- [anim, clock]
# each -- and the +0xc to put back after the last (-1 none).
# @port engine -- frames the game draws inside script_interpreter, played here
func play_talk(a: Dictionary, frames: Array, restore := -1) -> void:
	talk_actor = a
	talk_frames = frames.duplicate()
	talk_restore = restore


# @port helper -- whether a talker's frames are still to be drawn
func talk_playing() -> bool:
	return pace.stands or not talk_frames.is_empty()


# One of them: the creature posed at it; after the last, its +0xc put back.
# @port engine -- a talker's frame at the game's 15 a second
func _talk_tick() -> void:
	var f: Array = talk_frames.pop_front()
	var a: Dictionary = talk_actor
	a["anim"] = int(f[0])
	a["clock"] = int(f[1])
	var k := actors.find(a)
	if k >= 0 and nodes.has(k):
		_animate(k)
	player.hold_frame()
	if talk_frames.is_empty():
		pace.last()
		if talk_restore >= 0:
			a["anim"] = talk_restore


# use_item's scene for the statue in slot `obj` (KFUseItem.STATUES), which
# the thing 0x80 starts on block 6: begun here, its frames run by _process
# while the world holds still (KFGame.modal), as the game runs them inside
# use_item.
# @port engine -- the scene begun and the world held while it runs
func statue_scene(obj: int) -> void:
	var rec: Array = KFUseItem.STATUES[obj]
	var k := int(rec[0])
	if k >= actors.size() or actors[k] == null:
		KFInfo.note("statue %d: no creature in slot %d" % [obj, k])
		return
	var a: Dictionary = actors[k]
	if int(a["st"]) == ACTIVE and coll != null:      # up already: put to 0 with its cells still marked, and they are again as it wakes
		coll.lay(int(a["px"]), int(a["pz"]), int(a["radius"]) + 0x800, 1)
	statue = statue_begin(obj, a, kinds.get(int(a["kind"]), {}))
	changes += 1
	KFGame.modal = true
	KFInfo.note("statue %d: its scene, creature %d to category 2" % [obj, k])


# A frame of the scene (statue_frame, actor_tick_driver's pass its tick) and
# at its end the statue gone where the port keeps it (loot.gd object_gone)
# and the world let go.
# @port engine -- the scene's frame at the game's 15 a second; its end acted out
func _statue_tick() -> void:
	var k := int(statue["k"])
	var a = actors[k] if k < actors.size() else null
	if a == null:
		statue = {}
		KFGame.modal = false
		return
	var px := int(player.get("gx"))
	var pz := int(player.get("gz"))
	var was := int(a["st"])
	var done := statue_frame(statue, a, func(): _pass(px, pz))
	player.hold_frame()
	if int(a["st"]) != was:
		changes += 1
	if done:
		statue["over"] = true
		pace.last()


# @port engine -- the scene over, its last frame's time out: the statue gone, and the world let go
func _statue_over() -> void:
	var lt := get_node_or_null("../Loot")
	if lt != null and lt.has_method("object_gone"):
		lt.object_gone(int(statue["obj"]))
	KFInfo.note("statue %d: the scene over in %d frames, creature %d up" % [
		int(statue["obj"]), int(statue["draws"]), int(statue["k"])])
	statue = {}
	changes += 1
	KFGame.modal = false


# The scene's start: the creature category 2 and state 0 -- the statue in
# slot 0x53's switched first to its kind's entrance (actor_switch_op 0x15) --
# and what statue_frame keeps of the scene.
# @orig game:0x8005ced0 use_item+0x2f0  status:verified -- slot 0x5b's scene, statue_begin and statue_frame: the self-test holds them to tools/useitem.py statue_scene, which statue_check holds to the game's own use_item with the frames stood in (120 of 120)
# @orig game:0x8005d00c use_item+0x42c  status:verified -- slot 0x53's, the same; actor_switch_op 0x15 through KFCreatureAI
static func statue_begin(obj: int, a: Dictionary, kind: Dictionary) -> Dictionary:
	var rec: Array = KFUseItem.STATUES[obj]
	a["st"] = DORMANT
	a["cat"] = 2
	if bool(rec[2]):
		if not a.has("op"):
			a["op"] = 0                # +0xe as actor_table_build leaves a slot never woken
		KFCreatureAI.switch_to(a, KFCreatureAI.with_op(kind, 0x15))
	return {"obj": obj, "k": int(rec[0]), "flag": int(rec[1]), "first": obj == 0x5B,
		"wait": true, "n": STATUE_FRAMES, "ticks": 0, "draws": 0}


# One frame of the scene; true on the last. First the frames until the
# creature wakes: actor_tick_driver (`tick`) -- 0x53's clock (+0x18) zeroed
# after it -- the frame drawn, and +9 asked after. Once it is awake: +0x15
# -1, the statue's +0x10 0x400 and +2 5 (its fade and draw flags, which the
# port's baked light does not show), the creature's +0x16 0x1000 and +0x13 5
# (its light and semi-transparency), and sixteen frames, each stepping +0x15
# down by 8, and the statue's fade and scale and the creature's +0x16 with
# it, while +0x15 is above 100 (0x5b) or 0 (0x53) -- and else putting it
# there, which from -1 it always does, so nothing steps. At the sixteenth:
# the creature's +0x16 0x800, +0x13 0, category 1; the statue's type 0xff;
# the story flag.
# @port engine -- use_item+0x2f0's and +0x42c's frames, one a call (statue_begin marks them)
static func statue_frame(s: Dictionary, a: Dictionary, tick: Callable) -> bool:
	var obj := int(s["obj"])
	var first := bool(s["first"])
	if bool(s["wait"]):
		tick.call()
		s["ticks"] = int(s["ticks"]) + 1
		if not first:
			a["clock"] = 0
		s["draws"] = int(s["draws"]) + 1
		if int(a["st"]) == DORMANT:
			return false
		s["wait"] = false
		a["b15"] = 0xFF
		KFObjTable.put(obj, 0x10, 2, 0x400)
		KFObjTable.put(obj, 2, 1, 5)
		a["fade"] = 0x1000
		a["b13"] = 5
		return false
	var v := int(a.get("b15", 0)) & 0xFF
	if v & 0x80:
		v -= 0x100
	if (v < 0x65) if first else (v <= 0):
		a["b15"] = 0x64 if first else 0
	else:
		a["b15"] = (v - 8) & 0xFF
		KFObjTable.put(obj, 0x2C, 2, (KFObjTable.u16(obj, 0x2C) + 8) & 0xFFFF)
		KFObjTable.put(obj, 0x30, 2, (KFObjTable.u16(obj, 0x30) + 8) & 0xFFFF)
		KFObjTable.put(obj, 0x10, 2, (KFObjTable.u16(obj, 0x10) + 0x100) & 0xFFFF)
		a["fade"] = (int(a["fade"]) - 0x100) & 0xFFFF
	s["draws"] = int(s["draws"]) + 1
	s["n"] = int(s["n"]) - 1
	if int(s["n"]) > 0:
		return false
	a["fade"] = 0x800
	a["b13"] = 0
	a["cat"] = 1
	KFObjTable.put(obj, 6, 2, 0xFF)
	if int(s["flag"]) < KFTalk.flags.size():
		KFTalk.flags[int(s["flag"])] = 1
	return true


# @port check -- F10 kills the nearest awake creature, the level's entry 19 first, as a death in play
func _unhandled_input(e: InputEvent) -> void:
	# X, because K is the pad's cross in pad.gd and N the labels
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_F10:
		if player == null:
			return
		var k := _nearest(int(player.get("gx")), int(player.get("gz")), 3 << 11)
		if k >= 0:
			_dying(k)
			_kill(k)
			refresh()


# actor_tick_driver: one game frame. Each slot is looked at for waking on its
# own frame in four; then an awake one chooses on the frames where the count of
# awake ones ticked so far this frame agrees with the frame in its low two bits
# (0x8018fac8 against 0x8018facc), and is ticked (ai.gd) -- the player has
# already moved, since game_main runs player_controller first.
# @orig game:0x80052e5c actor_tick_driver  status:verified -- the loop over the slots, activation, choosing and the tick, the phantoms' floor (_phantoms): tools/routines.py driver_cases, 400 of 400 frames of the game's own over sixteen slots strewn, actor_activate, actor_choose and actor_tick stood in for, the deaths its own: every call in order, every category, state and floor after; the self-test. Two branches no state of the game's reaches are not here: activation on every slot while player_state is 1 (nothing writes 1 there) and a kind's flag 0x10000 that sets the creature on an object (no kind on the disc has it)
func _pass(px: int, pz: int) -> void:
	var p := Vector3i(px, int(player.get("gy")), pz) if player else Vector3i(px, 0, pz)
	if player:                  # what actor_behaviour and actor_tick read past the creature
		ai.swing = int(player.get("wstate")["clock"])
		ai.paralysis = int(player.get("caps")["paralysis"])
		if player.get("seen") != null:
			ai.view_yaw = int(player.get("seen")[1])      # 0x801b260a, not wrapped to a turn
	ai.level = maxi(KFGame.level, 0)
	ai.count = frame
	if not ai.object_at.is_valid():
		ai.object_at = Callable(self, "_object_at")
	if not ai.leader_of.is_valid():
		ai.leader_of = Callable(self, "_leader")
		ai.vertex_point = Callable(self, "vertex_offset")
		ai.launch = Callable(self, "_launch")
		ai.deal_blow = Callable(self, "_blow")
		ai.bury = Callable(self, "_bury")
		ai.spot_at = Callable(self, "_spot_for_ai")
		ai.marked_at = Callable(self, "_marked_for_ai")
	var awake := []
	awake_now = awake
	for k in SLOTS:
		var a = actors[k]
		if a != null and a["st"] == ACTIVE:
			awake.append(a)
	var n := 0
	var turned := []                # the slots whose turn it was, one freed in it too
	for k in SLOTS:
		var a = actors[k]
		if a == null or a["cat"] == FREE:
			continue
		turned.append(k)
		if (frame & 3) == (k & 3) or spawn_anywhere:
			_activate(k, px, pz)
			if a["st"] == ACTIVE and not awake.has(a):
				awake.append(a)
		if a["st"] != ACTIVE or not kinds.has(int(a["kind"])) or not a.has("phase"):
			continue
		var kind: Dictionary = kinds[int(a["kind"])]
		ai.index = k
		if (frame & 3) == (n & 3):
			ai.pick(a, kind, p)
		# counted as it ticks, whatever becomes of it: until 2026-12-25 one
		# that died was left out, and every one after it chose a frame early
		n += 1
		ai.tick(a, kind, p, awake)      # its blows and volleys where its arm calls them (_blow, _launch)
		if a.has("drop"):
			var lt := get_node_or_null("../Loot")
			if lt:
				for d in a["drop"]:
					lt.spawn(d)
			a.erase("drop")
		if a.get("retire", false):      # the self-test's stand-in for the tick
			a.erase("retire")
			_bury(a, true)
		if a.get("dormant", false):  # a part whose leader is not awake (the tail's +9 0)
			a.erase("dormant")
			_state(k, DORMANT, "its leader is not awake")
		if a.has("hits"):               # player_take_hit of an arm's own (0x1c, 0x1e)
			if player != null and player.has_method("take_struck"):
				for h in a["hits"]:
					player.call("take_struck", h)
			a.erase("hits")
		if a.has("crushed"):            # actor_move_vertical's fall onto the player
			if player != null and player.has_method("take_crush"):
				player.call("take_crush", a, a["crushed"])
			a.erase("crushed")
		_place(k)
	_phantoms(turned)
	var fx := get_node_or_null("../Effects")
	if fx != null:
		fx.low = KFCollision.low.duplicate()
		for i in 3:
			if int(fx.low[i]) < KFCollision.KEEP:
				fx.tick_frame.encode_u32(KFCollision.WORDS[i], int(fx.low[i]) & 0xFFFFFFFF)
	KFCollision.low.fill(KFCollision.KEEP)
	if fx != null and not ai.left.is_empty():
		fx.stack_left(ai.left)
		ai.left = []
	frame += 1
	spawn_anywhere = false


# The end of each slot's turn in actor_tick_driver (0x80052fd8): a creature
# of model 0x6e -- the phantoms: level 0's ten of kind 15, level 18's
# eighty-eight among the ten levels that place them -- is put on no floor
# (+3 0), and so drawn by no view (creature_seen against +3), unless the
# player wears the phantom crown (thing 0x5c, in worn slot 5 or 6) and has
# MP. Its next vertical move puts the floor back (ai.gd), as the game's
# does, and the driver takes it again. The port drew every phantom it woke
# until 2026-12-24. Done after the loop: nothing reads a creature's floor
# between its turn and the draw but the view.
# @orig game:0x80052fd8 actor_tick_driver+0x17c  status:verified -- the phantoms' floor, through the driver's check; the slot's turn is _pass's
func _phantoms(turned: Array) -> void:
	var crown := false
	if player != null:
		var w = player.get("worn")
		crown = w != null and (int(w[5]) == PHANTOM_CROWN or int(w[6]) == PHANTOM_CROWN) \
			and int(player.get("mp")) != 0
	if crown:
		return
	for k in turned:
		var a = actors[k]
		if int(a["model"]) == PHANTOM:
			a["floor"] = 0


# The running record's sound the head of actor_tick asked for, through
# actor_step_sound: the record's +4 plus 0xf0 at the creature, far-carrying
# (0x6000 and 0x7800) for flag 0x800000; the note ai.gd drew.
# @orig game:0x80050010 actor_step_sound  status:verified -- the two calls, as KFSound.actor_step_sound makes them, in their place in the frame, the note rolled in ai.gd _head: tools/worldframe.py, every sound of every frame call for call against the game's own loop, 54 556 of 54 556 frames over 28 levels; framecheck.gd _heard
func _heard(a: Dictionary) -> void:
	var au := KFAudio.get_audio()
	for c in a.get("cued", []):         # sound_cue_at of an arm's own (0x1c)
		au.cue(int(c[0]), c[2], int(c[1]))
	a.erase("cued")
	for h in a.get("heard", []):
		var pos: Array = h[2]
		if int(a.get("eflags", 0)) & 0x800000:
			au.cue(int(h[0]) + 0xF0, pos, int(h[1]), 0x6000, 0x7800)
		else:
			au.cue(int(h[0]) + 0xF0, pos, int(h[1]))
	a.erase("heard")


# The object a creature of opcode 0x1a waits on, by its slot: a chest's
# state (+8) and its lid's two angles (+0x24, +0x26) as loot.gd keeps them.
# @port helper -- object_table[slot] +8, +0x24, +0x26 out of loot.gd's rows
func _object_at(slot: int) -> Dictionary:
	var lt := get_node_or_null("../Loot")
	if lt == null:
		return {}
	var rows: Dictionary = lt.get("rows")
	if not rows.has(slot):
		return {}
	var r = rows[slot]                    # a KFObjRec over the table, not a Dictionary
	var ang: Array = KFObjRec.val(r, "angles", [0, 0, 0])
	return {"state": int(KFObjRec.val(r, "state", 0)), "lift": int(ang[0]), "yaw": int(ang[1])}


# The game's creatures, while the port follows the emulator (ghost.gd, C):
# every slot in use with its +9, place, yaw, animation, clock and HP as bp16
# sends them. A slot it does not send is free in the game (+0 is 0xff): gone.
# @port check -- the game's actors laid over the port's, for the comparison
func follow(entries: Array) -> void:
	var seen := {}
	for e in entries:
		var k := int(e[0])
		if k < 0 or k >= SLOTS or actors[k] == null:
			continue
		seen[k] = true
		var a: Dictionary = actors[k]
		if int(a["st"]) != int(e[1]):
			a["st"] = int(e[1])
			changes += 1
		a["px"] = int(e[2])
		a["py"] = int(e[3])
		a["pz"] = int(e[4])
		a["ry"] = int(e[5]) & 0xFFF
		a["anim"] = int(e[6])
		a["clock"] = int(e[7])
		a["hp"] = int(e[8])
		_place(k)
	for k in SLOTS:
		var a = actors[k]
		if a != null and not seen.has(k) and int(a["st"]) != GONE:
			a["st"] = GONE
			changes += 1


# Where the creature's node stands and faces: its position and its yaw +0x42.
# @port engine -- the node where the actor stands; the turn is _draw_basis's
func _place(k: int) -> void:
	if not nodes.has(k):
		return
	var a: Dictionary = actors[k]
	var nd: Node3D = nodes[k]
	nd.position = Vector3(float(a["px"]) / 1000.0, float(-int(a["py"])) / 1000.0,
		float(-int(a["pz"])) / 1000.0)
	# a scale of 0 on an axis draws nothing; Godot wants an invertible basis
	var flat: bool = a.has("scale3") and (a["scale3"] as Array).has(0)
	if flat:
		nd.visible = false
		return
	nd.visible = _shown(a) and KFModels.here(0x80 + int(a["model"]))
	nd.basis = _draw_basis(a)
	_animate(k)


# An animated creature's mesh, made so its vertices can be moved (KFAnim.skin).
# @port engine -- an animated creature's mesh, made movable
func _skin(k: int) -> void:
	var sk := KFAnim.skin(nodes[k], int(actors[k]["model"]), k)
	if not sk.is_empty():
		skins[k] = sk


# The frame 0x800431e8 would draw: the animation +0xc and the clock +0x18.
# @port engine -- hands the skin +0xc and +0x18; the frame is anim.gd's model_animate
func _animate(k: int) -> void:
	if not skins.has(k):
		_skin(k)
		if not skins.has(k):
			return
	var a: Dictionary = actors[k]
	if player != null and player.get("gx") != null:       # no class a cell names fogs under 6000 units
		skins[k]["dim"] = maxi(absi(int(a["px"]) - int(player.gx)), absi(int(a["pz"]) - int(player.gz))) > 4000
	KFAnim.animate(skins[k], int(a.get("anim", 0x80)) & 0xFF, int(a.get("clock", 0)))


# A volley's fire (actor_animation_effects, 0x8004f414, keyed by the record's
# +0xc): a plain entry is a vertex of the creature's animated model -- scaled
# by +0x48 and turned by the yaw + 0x800 (actor_vertex_point, 0x8004ede0) --
# and an 0x8002 entry carries an offset of its own, turned by the creature's
# angles as they are (vec_rotate, 0x8004f48c); the arm throws from there
# (effects.gd volley_fire), and 0x27 marks the creature (+0x28 bit 0x100)
# while the player is paralysed. An 0x8004 entry, which no record on the
# disc holds, throws along a limb (limb_point).
# @orig game:0x8004f414 actor_animation_effects  status:verified -- the point -- off the creature's vertex, an 0x8002 entry's offset turned by its angles, or an 0x8004 entry's along a limb (limb_point) -- and the switch into effects.gd volley_fire; tools/effects.py volley_check, 3687 of 3687 volleys of the game's own, 915 from an 0x8004 entry, which no record on the disc holds
# @orig game:0x8004f6a0 actor_animation_effects+0x28c  status:verified -- arm 0x27's mark on the creature; tools/effects.py volley_check
func _launch(a: Dictionary, kind: Dictionary, fired: Array) -> void:
	var raw: Array = a["rec"]
	if raw == null:
		return
	var arm := int(raw[0xC])
	var fx := get_node_or_null("../Effects")
	if fx == null or not fx.has_method("volley_fire"):
		return
	var pct := KFCreatureAI.u16f(raw, 0x18) & 0xFF
	var who := actors.find(a)
	var angles := [int(a.get("pitch", 0)), int(a["ry"]), int(a.get("roll", 0))]      # +0x40: a flier aims down its own pitch
	fx.set("volleying", true)
	for f in fired:
		var w: Array
		var vertex := -1
		if f.size() == 5 and int(f[0]) == 0x8002:
			# a2 = -1: the offset the entry carries, turned by the creature's
			# own angles (+0x40, no half turn) through vec_rotate
			w = KFWeapon.vec_rotate(coll, int(angles[0]) & 0xFFFF, int(angles[1]) & 0xFFFF,
				int(angles[2]) & 0xFFFF, [int(f[1]), int(f[2]), int(f[3])])
			KFCollision.low[0] = KFCollision.UNSAID
		elif f.size() == 2:
			vertex = int(f[0])
			w = vertex_offset(a, vertex)
			KFCollision.low[0] = 0x80016630      # on the stack, game_sin's return in rot_matrix_y, for an arm that does not aim
		elif f.size() == 5 and int(f[0]) == 0x8004:
			var pt: Array = limb_point(a, int(f[1]), int(f[2]), int(f[3]),
				Vector3i(int(player.get("gx")), int(player.get("gy")), int(player.get("gz"))))
			if arm == MAKES:
				_make(a, int(f[4]), pt[0], fx, pt[1])
				continue
			if not bool(fx.call("volley_fire", arm, pct, pt[0], angles, 0, who, -2,
					int(f[4]), pt[1])):
				KFInfo.note("volley: arm 0x%x is not in the port" % arm)
			continue
		else:
			continue
		var point := Vector3i(int(a["px"]) + int(w[0]), int(a["py"]) + int(w[1]),
			int(a["pz"]) + int(w[2]))
		if arm == MAKES:
			_make(a, int(f[f.size() - 1]), point, fx)
			continue
		if arm == 0x27 and int(fx.call("field", "paralysis")) != 0:
			a["eflags"] = int(a.get("eflags", 0)) | 0x100     # 0x8004f6bc
		if not bool(fx.call("volley_fire", arm, pct, point, angles, 0, who, vertex,
				int(f[f.size() - 1]))):
			KFInfo.note("volley: arm 0x%x is not in the port" % arm)
	fx.set("volleying", false)


# The volley's arm that makes a creature: of the kind the list's word names,
# in a slot of the last ten, 0x1000 under the point, thrown at the player's
# eye at 0x190 and turned as the one that threw it, its behaviour 0x1d
# switched in if its kind has one. With no slot free, nothing. No record on
# the disc has the arm; its creature is of category 5, which only here is
# made, and whose death frees the slot (_kill).
# @orig game:0x8004fd24 actor_animation_effects+0x910  status:verified -- the creature, its throw and rand's turn: tools/worldframe.py --only maker, a kind's volley given the arm on both sides, 2400 of 2400 frames over 9 levels, 28 creatures made and 3 asked with no slot free
func _make(a: Dictionary, word: int, point: Vector3i, fx: Node, aim_at = null) -> void:
	var k := KFActorTable.spare(actors)
	if k < 0 or not kinds.has(word & 0xFF):
		return
	var at: Vector3i = aim_at if aim_at != null else Vector3i(int(player.get("gx")), int(player.get("gy")), int(player.get("gz")))
	var ang := [int(a.get("pitch", 0)), int(a["ry"]), int(a.get("roll", 0))]
	var v: Array = fx.call("aim", ang[0], ang[1], at, 0x190, point)
	var left: PackedByteArray = fx.get("volley_left")
	for i in 3:
		left.encode_s16(2 * i, int(v[i]))
	fx.set("volley_left", left)
	if actors[k] != null:
		KFActorTable.keep(k, actors[k])
	KFActorTable.make(k, word, int(a.get("floor", 0)), Vector3i(point.x, KFTicks.s32((point.y + 0x1000) & 0xFFFFFFFF), point.z))
	var had = actors[k]
	take_rows([KFActorTable.row(k)])
	var b: Dictionary = actors[k]
	b["st"] = ACTIVE
	b["floor"] = int(a.get("floor", 0))
	_rand()                              # actor_wake's turn, which the thrower's goes over
	var kind: Dictionary = kinds[word & 0xFF]
	KFCreatureAI.wake(b, kind, false)
	b["hp"] = int(kind["hp"])
	b["vx"] = int(v[0])
	b["vy"] = int(v[1])
	b["vz"] = int(v[2])
	b["pitch"] = ang[0]
	b["ry"] = ang[1]
	b["roll"] = ang[2]
	ai.switch_op(b, kind, 0x1D)
	awake_now.append(b)
	if had == null or int(had["model"]) != int(b["model"]) or not nodes.has(k):
		_body(k)
	_place(k)
	changes += 1


# A node for a made creature: another's of its model, off the level's glTF.
# @port engine -- the model a creature in a slot no record filled is drawn with
func _body(k: int) -> void:
	if nodes.has(k):
		(nodes[k] as Node).queue_free()
		nodes.erase(k)
		skins.erase(k)
		lit.erase(k)
	var root := get_node_or_null("../Creatures")
	var path := "res://actors%02d.gltf" % level
	if root == null or not ResourceLoader.exists(path):
		return
	var all: Node = (load(path) as PackedScene).instantiate()
	for j in SLOTS:
		if actors[j] == null or j == k or int(actors[j]["model"]) != int(actors[k]["model"]):
			continue
		var n := all.find_child("a%03d" % j, true, false) as Node3D
		if n != null:
			n.get_parent().remove_child(n)
			n.owner = null
			n.name = "a%03d" % k
			root.add_child(n)
			nodes[k] = n
			var scroll := get_node_or_null("../Scroll")
			if scroll != null and scroll.has_method("dress"):
				scroll.call("dress", n)
			_skin(k)
			break
	all.free()


# An 0x8004 entry's point and aim (0x8004f49c, a2 -2): vertices `va` and
# `vb` of the creature (actor_vertex_point) and `t`. It throws from vertex
# vb, and aims, in place of the player, at fixed_madd from the player to the
# creature's place plus (vb - va) << 8, by t: along the limb from va to vb,
# drawn towards the player by t / 0x1000. [point, target].
# @orig game:0x8004f49c actor_animation_effects+0x88  status:verified -- tools/effects.py limb_point, which volley_check holds to the game's own (915 of 915 volleys from an 0x8004 entry); the self-test this to it
func limb_point(a: Dictionary, va: int, vb: int, t: int, player_at: Vector3i) -> Array:
	var pa: Array = vertex_offset(a, va)
	var pb: Array = vertex_offset(a, vb)
	var at := [int(a["px"]), int(a["py"]), int(a["pz"])]
	var pl := [player_at.x, player_at.y, player_at.z]
	var target := []
	for i in 3:
		var far := KFTicks.s32((((int(pb[i]) - int(pa[i])) << 8) + int(at[i])) & 0xFFFFFFFF)
		var d := KFTicks.s32((KFTicks.s32((far - int(pl[i])) & 0xFFFFFFFF) * t) & 0xFFFFFFFF)
		target.append(KFTicks.s32((int(pl[i]) + (d >> 12)) & 0xFFFFFFFF))
	return [Vector3i(int(at[0]) + int(pb[0]), int(at[1]) + int(pb[1]), int(at[2]) + int(pb[2])),
		Vector3i(int(target[0]), int(target[1]), int(target[2]))]


# actor_vertex_point (0x8004ede0): vertex `vertex` of the creature's animated
# model, scaled on each axis by +0x48, +0x4a, +0x4c (its kind's +0x32, or
# opcode 0x1a's scale) and turned by its angles +0x40, +0x42 + 0x800, +0x44 --
# off its place; with no model (0, -height >> 1, -radius) unscaled. Where a
# volley's plain entry fires from, where kind 0x55 sits while it charges, and
# where a part stands on its leader (ai.gd follow).
# @orig game:0x8004ede0 actor_vertex_point  status:verified -- tools/routines.py creature_point_cases, 200 of 200 of the game's own over level 0's models posed and still, and none, the scales and the three angles strewn; the self-test; the vertex is KFAnim's
func vertex_offset(a: Dictionary, vertex: int) -> Array:
	var m := int(a["model"])
	var kind: Dictionary = kinds.get(int(a["kind"]), {})
	var ang := [int(a.get("pitch", 0)) & 0xFFFF, (int(a["ry"]) + 0x800) & 0xFFFF,
		int(a.get("roll", 0)) & 0xFFFF]
	if not KFAnim.models.has(m) or not KFModels.here(0x80 + m):
		return KFWeapon.vec_rotate(coll, ang[0], ang[1], ang[2],
			[0, KFCreatureAI.s16((-int(a["height"])) >> 1), KFCreatureAI.s16(-int(a["radius"]))])
	var v := Vector3i.ZERO
	var vs := KFAnim.vertices(m, int(a.get("anim", 0x80)) & 0xFF, int(a["clock"]))
	if vertex >= 0 and vertex < vs.size():
		v = vs[vertex]
	var sc := int(kind.get("scale", 0x1000))
	var s3 := [sc, sc, sc]
	if a.has("scale3"):
		s3 = a["scale3"]
	return KFWeapon.vec_rotate(coll, ang[0], ang[1], ang[2],
		[KFCreatureAI.s16((v.x * int(s3[0])) >> 12), KFCreatureAI.s16((v.y * int(s3[1])) >> 12),
		KFCreatureAI.s16((v.z * int(s3[2])) >> 12)])


# How render_walk turns a creature to draw it (0x80040c20): its angles
# +0x40, +0x42 + 0x800, +0x44 into draw_model_plain against the view's
# matrix, which builds the matrix with matrix_from_angles (0x800166f4, Ry Rx
# Rz, the game's own rot_matrix_y) as an object's -- so a model's front is its
# -z, the half turn faces it the way it walks, and +0x40 tips it up or down:
# a flier's pitch (ai.gd's "pitch"). +0x44 is actor_spawn's 0 (0x8004b880),
# which nothing in the creature code writes again. A kind with flag 0x20
# (+0x28) goes against identity_matrix with its angles zeroed (0x80040c34):
# turned to the screen whatever the eye's turn, as the particles are --
# models 66 and 67, on levels 4, 6, 9, 12, 14 and 15. The port drew those
# unturned in the world until 2026-12-25. `pitch` is the view's.
# @orig game:0x80040c20 render_walk+0x13c  status:verified -- the flag 0x20 and the two matrices, the angles and the scale into draw_model_plain: tools/routines.py creature_draw_cases, 300 of 300 runs of the game's own creature loop to the GTE's rotation and translation, through effects.gd draw_transform; the self-test
static func draw_transform_of(flag20: bool, ang: Vector3i, sc: Vector3i, place: Vector3i, eye: Transform3D,
		pitch: int) -> Transform3D:
	return EFFECTS.draw_transform(4 if flag20 else 0, Vector3i.ZERO if flag20 else ang, sc, place, eye, pitch)


# A creature's turn and scale as draw_transform_of has them: the kind's
# +0x32 at the actor's +0x48..+0x4c -- draw_model_plain's ScaleMatrix,
# 0x1400 for level 0's commonest monsters, a quarter larger; 0 while a
# creature of opcode 0x1a waits in its chest (ai.gd scale3) -- against the
# camera for the flag 0x20.
# @orig game:0x80040c94 render_walk+0x1b0  status:verified -- the three angles into draw_model_plain, through draw_transform_of, each creature's vertices where the game's words put them: tools/worldframe.py, the picture after every frame against the game's own render_walk, 60 830 of 60 830 frames over 28 levels; framecheck.gd
func _draw_basis(a: Dictionary) -> Basis:
	var s := int(kinds[int(a["kind"])].get("scale", 0x1000)) if kinds.has(int(a["kind"])) else 0x1000
	var sc := Vector3i(s, s, s)
	if a.has("scale3"):
		var t: Array = a["scale3"]
		sc = Vector3i(int(t[0]), int(t[1]), int(t[2]))
	var eye := Transform3D.IDENTITY
	var pitch := 0
	if player:
		var cam := player.get_node_or_null("Camera") as Node3D
		if cam and cam.is_inside_tree():
			eye = cam.global_transform.orthonormalized()
		if player.has_method("view_angles"):
			pitch = int(player.call("view_angles")[0])
	return draw_transform_of(int(a.get("eflags", 0)) & 0x20 != 0,
		Vector3i(int(a.get("pitch", 0)), int(a["ry"]), int(a.get("roll", 0))), sc, Vector3i.ZERO, eye, pitch).basis


# A blow an arm dealt, with actor_blow's eight arguments (ai.gd blow_args):
# the player within reach << 6 of the creature raised by lift << 5, not
# nearer than near << 6, and inside arc << 4 of its yaw (0x8004d254). What it
# does to the player is damage.gd's and player.gd's.
# @orig game:0x8004d254 actor_blow  status:verified -- the reach, the near and the arc, and what it hands player_take_hit: tools/routines.py actor_blow_cases, 400 of 400 blows of the game's own strewn about the bounds; the self-test
func _blow(a: Dictionary, args: Array) -> void:
	if player == null:
		return
	var gx: int = player.get("gx")
	var gy: int = player.get("gy")
	var gz: int = player.get("gz")
	var d := _in_range(int(a["px"]), int(a["py"]) - (int(args[2]) << 5), int(a["pz"]),
		gx, gy, gz, int(args[1]) << 6, 0, 0x6A4)
	if d == -1 or d < (int(args[0]) << 6):
		return
	var brg := coll.vec_angle(gx - int(a["px"]), gz - int(a["pz"]))
	if not KFCreatureAI.facing_test(KFCreatureAI.s16(a["ry"]), KFCreatureAI.s16(brg), int(args[3]) << 4):
		return
	if player.has_method("take_blow"):
		player.call("take_blow", a, args)


# The player's blow (held_item_tick, 0x8002dcd8): a quarter of the reach
# walked four times from the player's point 0x320 above the feet, each point
# asked of actor_spot_taken at radius 0x190 and height 0x258 with nothing let
# through; the first creature met is struck if the view's yaw is within its
# kind's +0x16 of the bearing to it and its own yaw within +0x18 of the bearing
# back. Returns {slot, damage, hp, exp, strong} or {}.
# @port helper -- struck, the damage and actor_take_hit for the player's blow
func strike(p: Vector3i, step: Array, view_yaw: int, stat: int,
		attacks: Array, strength: int, push: bool) -> Dictionary:
	var k := struck(p, step, view_yaw)
	if k == -1:
		return {}
	var dmg := KFWeapon.creature_damage(stat, attacks,
		kinds[int(actors[hit_slot(k)]["kind"])]["defence"], strength)
	var point := Vector3i(p.x, p.y - KFWeapon.EYE_DROP, p.z)
	var out := _take_hit(k, dmg, strength, point if push else null, attacks)
	out["slot"] = k
	return out


# Whom the blow meets: the first of the four points with a creature within
# both its arcs, its slot, or -1.
# @orig game:0x8002dcd8 held_item_tick+0xa38  status:verified -- a label inside held_item_tick; tools/routines.py strike_cases, 600 of 600 blows of the game's own stretch among strewn creatures, parts and the dying among them, by the slot actor_take_hit is handed; the self-test. Weapons 0x1f and 0x20's specials are take_hit_flags' (0x1f's drain heals the player there, player.gd drain_heal)
func struck(p: Vector3i, step: Array, view_yaw: int) -> int:
	var q := Vector3i(p.x, p.y - KFWeapon.PROBE_UP, p.z)
	for _i in 4:
		q += Vector3i(int(step[0]), int(step[1]), int(step[2]))
		var k := _spot(q)
		if k == -1:
			continue
		var a: Dictionary = actors[k]
		var kind: Dictionary = kinds[int(a["kind"])]
		var b := coll.vec_angle(int(a["px"]) - p.x, int(a["pz"]) - p.z)
		if not KFCreatureAI.facing_test(view_yaw, KFCreatureAI.s16(b), int(kind["arc_face"])):
			continue
		if not KFCreatureAI.facing_test(int(a["ry"]), KFCreatureAI.s16(b + 0x800), int(kind["arc_back"])):
			continue
		return k
	return -1


# actor_spot_taken (0x8004d644) as the blow asks it: mask 0, no creature
# acting. A creature whose kind the port has not read cannot be struck.
# @port helper -- first_at as the blow asks it
func _spot(q: Vector3i) -> int:
	var k := first_at(q.x, q.y, q.z, KFWeapon.PROBE_R, KFWeapon.PROBE_H)
	return k if k == -1 or kinds.has(int(actors[k]["kind"])) else -1


# A part (category 3) passes a hit to the creature its +0x22 names, before
# the damage is reckoned against a kind (actor_take_hit, 0x8004c728): the
# blow finds the part, its leader is struck.
# @orig game:0x8004c728 actor_take_hit+0xc0  status:verified -- tools/hit.py, 1260 of 1260 hits of the game's own, 323 on a creature made another's part, its follower or both; the self-test this to it, 104 of its 400
func hit_slot(k: int) -> int:
	var a = actors[k] if k >= 0 and k < actors.size() else null
	if a != null and int(a.get("cat", 0)) == 3 and int(a.get("leader", -1)) >= 0:
		return int(a["leader"])
	return k


# The level's own damage hook (KFLevelIn.entry18) over the port's bytes
# (loot.gd's, the creature's HP put in), the eight attacks of the hit: the
# damage it leaves, its writes back where the port keeps them -- level 26's
# flags and flames, the locks key_test_all opens -- and its calls acted
# out; with no loot.gd (the self-test's actors alone) the damage as it was.
# @port engine -- KFLevelIn.entry18 over loot.gd's bytes, its writes and calls acted out
func _level_hit(k: int, dmg: int, attacks: Array) -> int:
	var lt := get_node_or_null("../Loot")
	var lv := KFCrossing.code_of(level)
	if lt == null or not lt.has_method("_bytes") or not (lv in [0, 12, 26]):
		return dmg
	var w: Dictionary = lt._bytes()
	var m: Dictionary = w["m"]
	KFLevelIn.wr(m, KFLevelIn.A(k, 0x1A), int(actors[k].get("hp", 0)), 2)
	var got := KFLevelIn.entry18(lv, m, k, dmg, attacks)
	lt._bytes_back(w)
	lt._act(m["calls"])
	if got != dmg:
		KFInfo.note("hit: level %d's hook leaves creature %d %d of %d" % [lv, k, got, dmg])
	return got


# actor_take_hit (0x8004c668) after the damage, for the player's blow: flags
# 0x50 through take_hit_flags.
# @port helper -- the blow's actor_take_hit, flags 0x50
func _take_hit(k: int, dmg: int, strength: int, point, attacks := []) -> Dictionary:
	return take_hit_flags(k, dmg, strength, 0x50, point, attacks)


const UNHIT := [0x6E, 1, 2, 0x1D, 0x16]           # models nothing hurts
const PHANTOM := 0x6E                # the model the phantom crown shows (_phantoms)
const PHANTOM_CROWN := 0x5C          # the thing, worn in slot 5 or 6
const SLAIN_BY_0X20 := [0x3B, 0x3C, 0x3D, 0x3F, 0x42, 0x43, 0x4F, 0x58, 0x59, 0x5B]
const KILL_FLAG := 0x79                           # story flags 0x801baa01, 0x801baa02
const KILL_COUNT := 0x7A


# actor_take_hit whole after the damage, tools/hit.py's: models 0x6e, 1, 2,
# 0x1d and 0x16 take nothing; dying (op 3, clock 0x60c on) or op 0x1a nothing;
# op 0x15 +0x70 to 2 and nothing more, op 6 +0x70 to 2; a creature's hit
# (flags & 0xc0 0x80) on bit 0x100000 nothing; the level's hook (level 0's
# spares slot 0x20 a blow that would not kill it); with HP left the
# player's spell (0x20) practises and blow (0x10) at strength 2500 counts;
# a blow on op 0x13 with +0x70 0x10 and a spell on bit 0x40000 take no HP; a
# kind's behaviour 0x16 facing the point within 0x200 takes the spell; weapon
# 0x1f's roll, weapon 0x20's kill of ten models; at 0 HP the player's
# experience, kill_flag and kill_count for a model under 0x2b, opcode 3;
# else the first behaviour of op 2 the damage reaches and its chance allows,
# bit 0x200000 and +0x84 0 for one it does not reach; then the push and
# vertical state 0x10. {damage, exp, strong, practice, special, hp}.
# @orig game:0x8004c668 actor_take_hit  status:verified -- tools/hit.py, 1260 of 1260 hits of the game's own on the snapshots' creatures, every flag path, a spell with no point among them (its point read from address 0, 0 in every snapshot); the self-test this to it, a part passing it to its leader (hit_slot) and a follower's push handed to its leader among them; F3's test (KFGame.test, the port's) gives the player's hit all of the HP and no way round it
func take_hit_flags(k: int, dmg: int, strength: int, flags: int, point, attacks := []) -> Dictionary:
	var a: Dictionary = actors[k]
	if int(a.get("model", 0)) in UNHIT:
		return {"damage": 0, "exp": 0, "strong": false, "practice": false, "special": 0,
			"hp": int(a.get("hp", 0))}
	k = hit_slot(k)
	a = actors[k]
	var kind: Dictionary = kinds[int(a["kind"])]
	var out := {"damage": 0, "exp": 0, "strong": false, "practice": false, "special": 0,
		"hp": int(a.get("hp", 0))}
	var op := int(a.get("op", 0))
	if op == 0x1A or (op == 3 and int(a["clock"]) >= 0x60C):
		return out
	if op == 0x15:
		if int(a["sub"]) == 0:
			a["sub"] = 2
		return out
	if op == 6 and int(a["sub"]) == 0:
		a["sub"] = 2
	var s7 := flags & 0xC0
	var s1 := flags & 0x30
	var test := KFGame.test and s7 == 0x40   # F3's test, the port's: the player's hit kills
	if test:
		dmg = maxi(dmg, int(a["hp"]))
	if s7 == 0x80 and int(a.get("eflags", 0)) & 0x100000:
		return out
	dmg = _level_hit(k, dmg, attacks)
	if dmg == 0:
		return out
	out["damage"] = dmg
	var hp := int(a["hp"])
	if hp != 0 and s7 & 0x40:
		if s1 & 0x20:
			out["practice"] = true
		elif s1 & 0x10 and strength >= KFWeapon.STRONG:
			out["strong"] = true
	var skip := false
	if s1 & 0x10:
		skip = int(a.get("op", 0)) == 0x13 and int(a["sub"]) == 0x10
	elif s1 & 0x20:
		if int(a.get("eflags", 0)) & 0x40000:
			skip = true
		else:
			var rec = KFCreatureAI.with_op(kind, 0x16)
			if rec != null:
				# With no point (bortecth's: a scale with bit 0x8000) the game
				# reads it from address 0, whose words every snapshot holds 0 --
				# the bearing from the world's origin.
				var at: Vector3i = point if point != null else Vector3i.ZERO
				var b := coll.vec_angle(int(a["px"]) - at.x, int(a["pz"]) - at.z)
				if KFCreatureAI.facing_test(int(a["ry"]), KFCreatureAI.s16(b), 0x200):
					KFCreatureAI.switch_to(a, rec)
					skip = true
	if test:
		skip = false
	if not skip:
		if s7 & 0x40 and s1 & 0x10:
			var pl := get_node_or_null("../Player")
			var wpn := int(pl.get("weapon_id")) if pl and pl.get("weapon_id") != null else -1
			if wpn == 0x1F:
				out["special"] = ((_rand() * 9) >> 15) + 1
				if pl != null and pl.has_method("drain_heal"):
					pl.drain_heal(int(out["special"]))   # 0x8004caf4: sub_80030c4c
			elif wpn == 0x20 and int(a.get("model", 0)) in SLAIN_BY_0X20 and hp != 0:
				dmg = hp
		var left := hp - dmg
		if left <= 0:
			if hp != 0 and s7 == 0x40:
				out["exp"] = int(kind["exp"])
				out["award"] = true               # award_exp, 0 or not (0x8004cb9c)
			if int(a.get("model", 0)) < 0x2B:
				if KFTalk.flags.size() < KFTalk.FLAG_COUNT:
					KFTalk.flags.resize(KFTalk.FLAG_COUNT)
				if int(KFTalk.flags[KILL_FLAG]) == 0:
					KFTalk.flags[KILL_FLAG] = 1
				KFTalk.flags[KILL_COUNT] = (int(KFTalk.flags[KILL_COUNT]) + 1) & 0xFF
			KFCreatureAI.switch_to(a, KFCreatureAI.with_op(kind, 3))
			a["hp"] = 0
		else:
			for rec in kind["behaviours"]:
				if int(rec[0]) != 2:
					continue
				if dmg < KFCreatureAI.u16f(rec, 0xC):
					a["eflags"] = int(a.get("eflags", 0)) | 0x200000
					a["b84"] = 0
					continue
				if int(rec[2]) == 0xFF or (_rand() >> 7) < int(rec[2]):
					KFCreatureAI.switch_to(a, rec)
					break
			a["hp"] = left
	var lead = _leader(a) if int(a.get("eflags", 0)) & 0x10 else null
	var weight := int(kind["weight"])
	if lead != null and kinds.has(int(lead["kind"])):
		weight = int(kinds[int(lead["kind"])]["weight"])   # a follower's push is its leader's
	if point != null:
		var v := KFWeapon.knock(coll, dmg, weight, point,
			Vector3i(int(a["px"]), int(a["py"]), int(a["pz"])), int(a["height"]))
		if not v.is_empty():
			a["vx"] = v[0]
			a["vy"] = v[1]
			a["vz"] = v[2]
			if lead != null:
				lead["vx"] = v[0]
				lead["vy"] = v[1]
				lead["vz"] = v[2]
				if int(lead.get("op", 0)) != 3 and kinds.has(int(lead["kind"])):
					KFCreatureAI.switch_to(lead, KFCreatureAI.with_op(kinds[int(lead["kind"])], 2))
	a["vst"] = 0x10
	out["hp"] = int(a["hp"])
	KFInfo.note("actors: f%d  slot %d  model %d  struck for %d, %d HP left%s" % [
		frame, k, a["model"], dmg, int(a["hp"]), "  -- dying" if int(a["hp"]) == 0 else ""])
	return out


# actor_attack_player's creature half (0x800534cc), an effect's hit on the
# creature collide_query met: nothing when the point is outside its back arc
# (+0x18); else the damage of the record's eight attacks at the caster's
# stat and the strength, actor_take_hit with flags +0 & 0xc0 and 0x20 (0x10
# for code bit 0x20000), and code bit 0x10000 its +0x28 bit 0x800.
# @orig game:0x800534cc actor_attack_player+0xe4  status:verified -- tools/effects.py fire_hit_check, the fire ball end to end against the game's own, 84 of 84 runs, all 200 creatures; not the code with other bits, which does nothing
func take_spell(k: int, stat: int, attacks: Array, strength: int, flags: int, point, hi: int) -> Dictionary:
	var a = actors[k] if k >= 0 and k < actors.size() else null
	if a == null or not kinds.has(int(a["kind"])):
		return {}
	var kind: Dictionary = kinds[int(a["kind"])]
	if point != null:
		var b := coll.vec_angle(int(a["px"]) - point.x, int(a["pz"]) - point.z) + 0x800
		if not KFCreatureAI.facing_test(int(a["ry"]), KFCreatureAI.s16(b), int(kind["arc_back"])):
			return {}
	var f := (flags & 0xC0) | (0x10 if hi & 0x20000 else 0x20)
	var dmg := KFWeapon.creature_damage(stat, attacks,
		kinds[int(actors[hit_slot(k)]["kind"])]["defence"], strength)
	var out := take_hit_flags(k, dmg, strength, f, point, attacks)
	if hi & 0x10000:
		a["eflags"] = int(a.get("eflags", 0)) | 0x800
	return out


# 0x8004ceac, effect_strike's creature half: every awake creature, by its
# distance from the point -- mode 0x8000 in_range_3d with its radius and
# height; 0x8001 the same, a point above its top missing; 0x8002 the same,
# and missing when the bearing to it lies within 0x40 of both the point's
# fourth word turned a quarter each way, which never is; any other in_range
# with its height and the mode as the asker's -- not nearer than `near`; then
# actor_take_hit with the scale's falloff (KFDamage.falloff) and the point,
# none when the scale has bit 0x8000. The creature acting is skipped in the
# game; while the effects run none is. What each hit left, as take_hit_flags.
# @orig game:0x8004ceac sub_8004ceac  status:verified -- tools/effects.py spell_hit_check: shudom's rings (0x8002) and walwind's waves (0x800) against the game's own, every creature every frame; the self-test this to it
func strike_area(p: Array, near: int, radius: int, mode: int, edge: int, stat: int,
		attacks: Array, scale: int, flags: int) -> Array:
	var outs := []
	var at := Vector3i(int(p[0]), int(p[1]), int(p[2]))
	var pt = null if scale & 0x8000 else at
	for k in actors.size():
		var a = actors[k]
		if a == null or a["st"] != ACTIVE or not kinds.has(int(a["kind"])):
			continue
		var pos := Vector3i(int(a["px"]), int(a["py"]), int(a["pz"]))
		var own := int(a["radius"])
		var height := int(a["height"])
		var d: int
		if mode == 0x8001 and at.y < pos.y - height:
			d = KFCollision.FAR
		elif mode == 0x8000 or mode == 0x8001 or mode == 0x8002:
			d = coll.in_range_3d(at, radius, pos, own, height)
			if mode == 0x8002:
				var b := KFCreatureAI.s16(coll.ratan2(pos.z - at.z, pos.x - at.x))
				var w := int(p[3]) & 0xFFFF
				if KFCreatureAI.facing_test(b, KFCreatureAI.s16(w + 0x400), 0x40) \
						and KFCreatureAI.facing_test(b, KFCreatureAI.s16(w - 0x400), 0x40):
					d = KFCollision.FAR
		else:
			d = _in_range(pos.x, pos.y, pos.z, at.x, at.y, at.z, radius, height, mode)
			if d == -1:
				d = KFCollision.FAR
		var s := KFDamage.falloff(d, near, radius, edge, scale)
		if s < 0:
			continue
		var dmg := KFWeapon.creature_damage(stat, attacks,
			kinds[int(actors[hit_slot(k)]["kind"])]["defence"], s & 0xFFFF)
		outs.append(take_hit_flags(k, dmg, s & 0xFFFF, flags, pt, attacks))
	return outs


# A hold let go (bortecth's child, 0x80057dd0): the creature's +0x28 bit
# 0x800, which keeps a flinch's second half and a death past 0x400 still.
# @port helper -- the effect's write on a creature, by its slot
func release(k: int) -> void:
	var a = actors[k] if k >= 0 and k < actors.size() else null
	if a != null:
		a["eflags"] = int(a.get("eflags", 0)) & ~0x800


# A hold taken (freeze's and thedek's, 0x8005a810): the creature's +0x28 bit
# 0x800.
# @port helper -- the effect's write on a creature, by its slot
func hold(k: int) -> void:
	var a = actors[k] if k >= 0 and k < actors.size() else null
	if a != null:
		a["eflags"] = int(a.get("eflags", 0)) | 0x800


# kind_behaviour_with_op for the creature in a slot, as a spell's aim asks
# it (0x8002c274): its kind's first behaviour with the opcode, or null.
# @port helper -- _with_op by a creature's slot
func behaviour_of(slot: int, op: int):
	var a = actors[slot] if slot < actors.size() else null
	if a == null or not kinds.has(int(a["kind"])):
		return null
	return KFCreatureAI.with_op(kinds[int(a["kind"])], op)


# 0x8004c1f0
# @orig game:0x8004c1f0 actor_activate  status:verified -- the rule for when a creature appears: tools/routines.py activate_cases, 1500 of 1500 calls of the game's own over strewn states, categories, chances, rings, leaders and rolls, in_range its own and the routines it calls stood in for: the state, the rolls made, the calls in order; the self-test
func _activate(k: int, px: int, pz: int) -> void:
	var a: Dictionary = actors[k]
	var st: int = a["st"]
	var cat: int = a["cat"]
	if st == ACTIVE:
		if _dist(a, px, pz, a["deact"] << 11) == -1:
			_state(k, DORMANT, "left behind")
			_home(a)
		return
	if st == HELD:
		if cat == 3 or cat == 4:
			var lead = _leader(a)
			if lead != null and lead["st"] == ACTIVE:
				return
			_state(k, DORMANT, "its leader is gone")
			_home(a)
			return
		if _dist(a, px, pz, a["deact"] << 11) == -1:
			_state(k, DORMANT, "released")
			_home(a)
		return
	if st != DORMANT:
		return
	var d := _dist(a, px, pz, (a["act"] + 1) << 11)
	if d == -1:
		return
	if cat == 3 or cat == 4:
		var lead = _leader(a)
		if lead != null and lead["st"] == ACTIVE:
			_spawn(k, false)            # a part: no entrance (0x8004c2d0, then .L8), actor_pick at once
			_woken(k, d)
		return
	if cat == 2:
		if a["chance"] != FREE and a["chance"] < (_rand() >> 4):
			return
		_try(k, d)
		return
	if d < (a["act"] << 11) and not spawn_anywhere:
		_block(k, "too near")
		return
	if cat == 1:
		_try(k, d)
		return
	if cat != 0 or a["chance"] == 0 or a["chance"] < (_rand() >> 7):
		_block(k, "lost the roll" if cat == 0 else "not woken by distance")
		return
	_try(k, d)


# 0x8004c380: spawn, unless 0x8004d644 finds the spot taken; then the
# entrance (0x15, 6, 0x1a), or with none actor_pick at once
# @orig game:0x8004c380 actor_activate+0x190  status:verified -- through the same check
func _try(k: int, d: int) -> void:
	if _taken(k) != -1:
		_block(k, "spot taken")
		return
	if not _spawn(k):
		_woken(k, d)


# actor_activate's actor_pick(d) for a creature just woken with no entrance
# (0x8004c408) -- d the distance its waking measured (in_range, no height):
# it chooses its first behaviour in the frame it wakes, before
# actor_tick_driver's own choosing and its tick. Until 2026-12-24 the port
# left it idle until its slot's choosing frame, up to three frames on, and a
# part took the entrance a part does not take.
# @orig game:0x8004c408 actor_activate+0x218  status:verified -- actor_pick with the waking's distance, through the same check
func _woken(k: int, d: int) -> void:
	var a = actors[k]
	if a == null or not kinds.has(int(a["kind"])) or player == null:
		return
	ai.pick(a, kinds[int(a["kind"])], Vector3i(int(player.get("gx")), int(player.get("gy")),
		int(player.get("gz"))), d)


# 0x8004c418: category 2 just waits; any other is held
# @orig game:0x8004c418 actor_activate+0x228  status:verified -- through the same check
func _block(k: int, why: String) -> void:
	if actors[k]["cat"] != 2:
		_state(k, HELD, why)


# 0x8004b868 and 0x8004b698. The floor it stands on (+3) is its home's
# (+6), none for category 3; its pitch and roll (+0x40, +0x44) 0, its yaw the
# placement's, or a roll's -- until 2026-12-25 a creature that came down
# tilted woke again tilted. With `entry` the entrance actor_activate gives
# all but a part; true when one was switched in.
# @orig game:0x8004b8c4 actor_spawn_slot  status:transcribed -- the slot for its record, and this; nothing in the game calls it
# @orig game:0x8004b868 actor_spawn  status:verified -- tools/routines.py actor_spawn_cases, 300 of 300 calls of the game's own with actor_wake its own under it: the layer, the state, the three angles; the self-test
func _spawn(k: int, entry := true) -> bool:
	var a: Dictionary = actors[k]
	a["pitch"] = 0
	a["roll"] = 0
	a["ry"] = a["yaw"]
	a["floor"] = 0 if int(a["cat"]) == 3 else int(a["layer"])
	_home(a)
	_state(k, ACTIVE, "woken")
	if (a["flags"] & 1) == 0:
		a["ry"] = _rand() >> 3
	# actor_wake's AI bytes, and actor_activate's entrance (ai.gd)
	var entered := false
	if not KFActorTable.entities.is_empty():         # actor_copy_kind: the flags as the kind has them, a hit's 0x200000 and the rest gone
		a["eflags"] = KFActorTable._s32(KFActorTable.entities, KFActorTable.ENTITY * int(a["kind"]) + 0x34) & 0xFFFFFFFF
	if kinds.has(int(a["kind"])):
		entered = KFCreatureAI.wake(a, kinds[int(a["kind"])], entry)
		a["hp"] = int(kinds[int(a["kind"])]["hp"])   # actor_copy_kind, +0x1a
	_place(k)
	return entered


# actor_spot_taken as collide_query's bit 0x10 asks it for an effect:
# actor_skip_mask is 0 while the effects run (player_controller clears it at
# 0x80032104) and no creature is the one acting. The slot, or -1. (Before
# 2026-12-24 a part's lift was read off a field no creature has, and so 0.)
# @port helper -- first_at as collide_query asks it for the effects (tools/effects.py fire_world_check holds that path, 210 of 210)
func spot_taken(x: int, y: int, z: int, r: int, own: int) -> int:
	return first_at(x, y, z, r, own)


# Whether an awake creature has the cell marked: grid_mark (0x80033c4c) from
# actor_wake, actor_activate and actor_tick marks every cell within its
# radius + 0x800 of where it stands, which is what lets collide_query ask
# there after the creatures and the objects. How many do; `but` leaves one out.
# @port helper -- a creature's grid_mark marks, asked by a cell
func marks_cell(cx: int, cz: int, but := -1) -> int:
	var n := 0
	for k in actors.size():
		var o = actors[k]
		if o == null or o["st"] != ACTIVE or k == but:
			continue
		if KFCollision.marks(int(o["px"]), int(o["pz"]), int(o["radius"]), cx, cz):
			n += 1
	return n


# actor_spot_taken as a creature's collide_query asks it inside actor_tick:
# the creature acting and its index the asker's (ai.index), the mask 0 --
# the creature it answers, or null.
# @port helper -- first_at for ai.gd _query
func _spot_for_ai(x: int, y: int, z: int, r: int, own: int):
	var k := first_at(x, y, z, r, own, false, 0, ai.index, ai.index)
	return actors[k] if k != -1 else null


# The cell marked by a creature other than the one acting, whose own marks
# actor_tick takes off as it begins (0x8005010c) and lays again at its end.
# @port helper -- marks_cell for ai.gd _query
func _marked_for_ai(cx: int, cz: int) -> int:
	return marks_cell(cx, cz, ai.index)


# actor_spot_taken as actor_activate asks it before a creature comes up
# (0x8004c398): at its place, its kind's radius (+0x12) and height (+0x14),
# inside actor_tick_driver -- the creature acting and its index its own, the
# mask 0 -- so a dying creature (+0xe 3) does not keep it back, nor do its
# own parts.
# @port helper -- first_at as actor_activate asks it
func _taken(k: int) -> int:
	var me: Dictionary = actors[k]
	var kind: Dictionary = kinds.get(int(me["kind"]), {})
	return first_at(int(me["px"]), int(me["py"]), int(me["pz"]),
		int(kind.get("radius", me["radius"])), int(kind.get("height", me["height"])), false, 0, k, k)


# The level's own entry 19 for a creature whose body is gone, which
# actor_tick calls before the death branch: loot.gd's, over the port's bytes.
# The level's own hook for a creature's death -- entry 19, which loot.gd
# death runs (KFDeaths.entry19) -- or what the self-test stands in for it.
var death_hook: Callable


# @port engine -- hands the slot to loot.gd death (KFDeaths.entry19), or to the self-test's stand-in
func _dying(k: int) -> void:
	if death_hook.is_valid():
		death_hook.call(k)
		return
	var lt := get_node_or_null("../Loot")
	if lt and lt.has_method("death"):
		lt.death(k)


# Every creature of category 1 that is up and dying -- opcode 3 running, the
# word at +0xc's top half 0xf003 (+0xe the opcode, +0xf the phase) -- whose
# +0x70 is set or whose clock (+0x18) is past 0x800: the level's entry 19
# for it, then actor_retire, gone for good and at home. warp_to and the
# pads' warp do it once their fade out is done, and player_controller as
# the crystal revives (crossing.gd _fading, player.gd _dying): a creature
# caught dying as the player goes is dead for good, its death's flags and
# drops done, where it would have come back from a fall cut short. Its mark
# on the grid stays where it lay: nothing here calls grid_mark, which
# actor_tick would have (0x8005010c), so those cells count one thing too many
# until the level is loaded again.
# @orig game:0x8004b794 actors_retire_marked  status:verified -- the game's own over every snapshot's creatures strewn, the level's entry 19 stood in, every byte of the table and the calls in order (tools/against.py); the home as the table was built, which actor_stand_at_home works out again -- the same unless the cell's collision changed since
func retire_marked() -> void:
	for k in SLOTS:
		var a = actors[k] if k < actors.size() else null
		if a == null or int(a["cat"]) != 1 or int(a["st"]) != ACTIVE:
			continue
		if int(a.get("op", 0xFF)) != 3 or int(a.get("phase", 0xFF)) != 0xF0:
			continue
		if int(a.get("sub", 0)) & 0xFFFF == 0 and int(a.get("clock", 0)) & 0xFFFF < 0x801:
			continue
		_dying(k)
		coll.lay(int(a["px"]), int(a["pz"]), int(a["radius"]) + 0x800, 1)
		_retire(k)


# +9 3 and back home: a category-1 death, which nothing changes again.
# @orig game:0x8004b770 actor_retire  status:verified -- through actors_retire_marked's cases (tools/against.py); actor_stand_at_home's answer is the home the table was built with (_home)
func _retire(k: int) -> void:
	_state(k, GONE, "retired: dying as the player went")
	_home(actors[k])


# The end of a creature inside its own tick: the level's entry 19, unless its
# arm is 0x1f, and the death branch. The tick goes on after it -- the brake
# and the vertical move, from its home now, with the velocity it died with --
# so a flier shot down lies one step off its home, and a fire storm that was
# after it turns there. Until 2026-12-26 the port put it home at the tick's end.
# @port helper -- _dying and _kill in their order, as the arms of 3 and 0x1f call them
func _bury(_a: Dictionary, hook: bool) -> void:
	if hook:
		_dying(ai.index)
	_kill(ai.index)
	refresh()


# the death branch of actor_tick, 0x80052b7c
# @orig game:0x80052b7c actor_tick+0x2ad4  status:verified -- the death branch, run as the driver's check has a creature die (driver_cases)
func _kill(k: int) -> void:
	var a: Dictionary = actors[k]
	match int(a["cat"]):
		1:
			_state(k, GONE, "killed: category 1 never comes back")
			_home(a)
		2:
			_state(k, DORMANT, "killed: category 2 may return at once")
			_home(a)
		5:
			a["cat"] = FREE
			_state(k, DORMANT, "killed: slot freed")
		_:
			_state(k, HELD, "killed: back after you leave, if the roll allows")
			_home(a)


# 0x80016ec8: the distance from (x, z) to the actor, or -1 beyond r. With y
# other than 0xffff the bodies must also overlap in height. KFCollision's,
# which tools/routines.py holds to the game's own answers.
# @port helper -- in_range through KFCollision
func _in_range(ax: int, ay: int, az: int, x: int, y: int, z: int, r: int,
		top := 0, own := 0) -> int:
	return coll.in_range(ax, ay, az, x, y, z, r, top, own)


# world_slide's last loop: every creature in the table. One not yet woken has
# no place to move: _spawn gives it its home's.
# @port helper -- world_slide's part in the creatures, whose marker loot.gd _slide carries
func slide(dx: int, dz: int) -> void:
	for k in SLOTS:
		var a = actors[k]
		if a == null or not a.has("px"):
			continue
		if int(a["st"]) == ACTIVE:           # its mark stays, as the player's does
			coll.moved(int(a["px"]), int(a["pz"]), int(a["px"]) + dx, int(a["pz"]) + dz, int(a["radius"]))
		a["px"] = int(a["px"]) + dx
		a["pz"] = int(a["pz"]) + dz
		_place(k)


# actor_spot_taken (0x8004d644) and actor_in_range (0x8004d838), whole: the
# one walk both are. The first creature, in slot order, that is up (+9 1) --
# not dying (+0xe 3) for actor_spot_taken, not of model 0x6e for
# actor_in_range -- whose flags (+0x28) have nothing in common with
# actor_skip_mask (a byte: 4 while player_controller moves the player, else
# 0), that is not the creature acting (current_actor, `me`) and, for a part
# (flag 0x10), not one whose +0x22 is current_actor_index (`index`: 200
# outside actor_tick_driver, which leaves it there); asked where asked_at
# says, in_range of the point at its radius + r, its height the top and
# `own` the point's. The slot, or -1.
# @orig game:0x8004d644 actor_spot_taken  status:verified 600/600 -- tools/routines.py spot_cases: the game's own over two hundred slots strewn at random, the mask, the creature acting and its index, a part's lift and a vertex's place among them, actor_vertex_point stood in (held on its own, tools/effects.py actor_vertex); the self-test this to it
# @orig game:0x8004d838 actor_in_range  status:verified 600/600 -- the same cases, the game's own
func first_at(x: int, y: int, z: int, r: int, own: int, in_range_way := false, mask := 0,
		me := -1, index := 200) -> int:
	for k in SLOTS:
		var a = actors[k]
		if a == null or a["st"] != ACTIVE:
			continue
		if in_range_way:
			if int(a["model"]) == 0x6E:
				continue
		elif int(a.get("op", 0)) == 3:
			continue
		var f := int(a.get("eflags", 0))
		if f & mask & 0xFF or k == me:
			continue
		if f & 0x10 and int(a.get("leader", -1)) == index:
			continue
		var at := asked_at(a)
		KFCollision.tested = k
		if _in_range(at.x, at.y, at.z, x, y, z, int(a["radius"]) + r, a["height"], own) != -1:
			return k
	return -1


# Where actor_spot_taken and actor_in_range ask a creature to be: its place;
# a part (flag 0x10) +0x26 higher; and one with flag 0x400000 -- levels 14's
# and 16's creatures of model 0x6a -- at a vertex of its model off its place,
# vertex 0x46 for a kind whose +0 is 0x6a, vertex 0 for any other
# (actor_vertex_point).
# @orig game:0x8004d6e0 actor_spot_taken+0x9c  status:verified 600/600 -- with first_at, tools/routines.py spot_cases
func asked_at(a: Dictionary) -> Vector3i:
	var f := int(a.get("eflags", 0))
	var at := Vector3i(int(a["px"]), int(a["py"]), int(a["pz"]))
	if f & 0x10:
		at.y = KFTicks.s32((at.y + int(a.get("h", 0))) & 0xFFFFFFFF)
	elif f & 0x400000:
		KFCollision.limbed = true
		KFCollision.limb_turn = int(KFLight.matrix_from_angles(coll, int(a.get("pitch", 0)), int(a["ry"]) + 0x800, int(a.get("roll", 0)))[8]) & 0xFFFF
		var kind: Dictionary = kinds.get(int(a["kind"]), {})
		var vx := 0x46 if int(kind.get("model_byte", -1)) == 0x6A else 0
		var v: Array = vertex_hook.call(a, vx) if vertex_hook.is_valid() else vertex_offset(a, vx)
		at = Vector3i(KFTicks.s32((at.x + int(v[0])) & 0xFFFFFFFF),
			KFTicks.s32((at.y + int(v[1])) & 0xFFFFFFFF), KFTicks.s32((at.z + int(v[2])) & 0xFFFFFFFF))
	return at


# What the self-test stands in for actor_vertex_point with (asked_at), the
# creature and the vertex -> the offset; unset in play.
var vertex_hook: Callable


# actor_in_range as collide_query's flag 0x40 asks it for an object's arm
# (the doors, the lifts, the gates) or an effect: no mask, no creature acting.
# @port helper -- first_at as actor_in_range, outside player_controller and actor_tick_driver
func in_range_of(x: int, y: int, z: int, r: int, own: int) -> int:
	return first_at(x, y, z, r, own, true)


# actor_spot_taken (0x8004d644) as object_interact asks it before anything
# else: in range of the point -- the player's, 0x1f4 up -- at its radius +
# 0x578, 0xc80 the point's, the mask 4: object_interact runs inside
# player_controller, while actor_skip_mask is 4. The actor, or {}.
# @port helper -- first_at as object_interact asks it
func talker(x: int, y: int, z: int) -> Dictionary:
	var k := first_at(x, y, z, 0x578, 0xC80, false, 4)
	return actors[k] if k != -1 else {}


# The creatures the player can run into: every awake one (the game's +9 is 1)
# not dying, in slot order, as [x, y, z, radius, height, flags] -- the place
# where actor_spot_taken asks it (asked_at: a part's lift, a vertex's place),
# flags the entity's +0x34, which the actor carries at +0x28. player.gd asks
# them as actor_spot_taken does, with no creature acting.
# @port helper -- the awake creatures' shapes, which player.gd asks as actor_spot_taken does
func solid() -> Array:
	var out := []
	for k in SLOTS:
		var a = actors[k]
		if a != null and a["st"] == ACTIVE and int(a.get("op", 0)) != 3:
			var at := asked_at(a)
			out.append([at.x, at.y, at.z, a["radius"], a["height"], a["eflags"]])
	return out


# @port helper -- in_range with the height skipped (y 0xffff), the ring test actor_activate makes
func _dist(a: Dictionary, px: int, pz: int, r: int) -> int:
	return _in_range(a["px"], a["py"], a["pz"], px, NO_Y, pz, r)


# actor_select's part of a part: whom it follows. The rest of what it fills --
# the creature in hand, its kind and that kind's number -- is what _pass hands
# ai.gd with each slot (ai.index, kinds).
# @orig game:0x8004da2c actor_select  status:verified -- the slot +0x22 names, and with _pass the creature and its kind: tools/worldframe.py --only creature on level 3, whose parts follow, 480 of 480 frames; the slot beside, or the creature beside, fails it
func _leader(a: Dictionary):
	var j: int = a["leader"]
	if j < 0 or j >= SLOTS:
		return null
	return actors[j]


# A creature at its placement, its height off the floor as it is now -- as the
# level's table is made, and again each time it wakes, dies or is left behind:
# over ground the level has moved since (a lift, a floor let down) it stands on
# the ground, not where the level came in with it. Until 2026-12-25 the port
# kept the height of the level coming in.
# @orig game:0x8004b560 actor_stand_at_home  status:verified -- KFActorTable.stand_at_home's arithmetic (every creature of every level, tools/against.py) over the slot's own fields; tools/worldframe.py's frames hold it as creatures wake
func _home(a: Dictionary) -> void:
	if coll == null or not a.has("cx"):
		a["px"] = a["x"]
		a["py"] = a["y"]
		a["pz"] = a["z"]
		return
	a["px"] = (int(a["cx"]) << 11) + int(a["fx"])
	a["pz"] = (int(a["cz"]) << 11) + int(a["fz"])
	var y := coll.at_cell(int(a["layer"]), int(a["px"]), int(a["pz"]), int(a["radius"]), int(a["height"]))
	if y >= 0:
		y = 0
	if int(a["eflags"]) & KFActorTable.ON_BASE:
		y = coll.scratch
	if not int(a["eflags"]) & KFActorTable.FOLLOWER:
		y += int(a["h"])
	a["py"] = y


# The game's rand, the one sequence every caller moves along (KFRand).
# @port helper -- KFRand.rand, which ai.gd's seam is handed
func _rand() -> int:
	return int(rolls.call()) if rolls.is_valid() else KFRand.rand()


var rolls: Callable                # what the self-test feeds in place of rand; unset in play


# @port helper -- writes the state, the game's +9, and logs the change
func _state(k: int, st: int, why: String) -> void:
	var a: Dictionary = actors[k]
	if a["st"] == st:
		return
	var line := "f%d  slot %d  model %d  category %d  %d -> %d  %s" % [
		frame, k, a["model"], a["cat"], a["st"], st, why]
	a["st"] = st
	changes += 1
	last.append(line)
	if last.size() > 5:
		last.remove_at(0)
	KFInfo.note("actors: " + line)


# @port check -- the nearest awake creature, for F10
func _nearest(px: int, pz: int, r: int) -> int:
	var best := -1
	var bd := r + 1
	for k in SLOTS:
		var a = actors[k]
		if a == null or a["st"] != ACTIVE:
			continue
		var d := _in_range(a["px"], a["py"], a["pz"], px, NO_Y, pz, r)
		if d != -1 and d < bd:
			best = k
			bd = d
	return best


# render_walk's first loop: a creature is drawn while its +9 is 1 and the
# frame's view_table agrees -- the byte at its place against its floor (+3),
# view.gd's creature_seen -- so one beyond the view's reach, behind a wall
# the shade clears, or standing on a floor the table never names is not.
# show_all is the port's.
# @orig game:0x80040b9c render_walk+0xb8  status:verified -- +9 is 1, then the view's test (KFView.creature_seen), and no other creature drawn: tools/worldframe.py, the picture after every frame against the game's own render_walk, 60 830 of 60 830 frames over 28 levels; framecheck.gd; show_all is the port's
func _shown(a: Dictionary) -> bool:
	if show_all:
		return true
	if a["st"] != ACTIVE or a["cat"] == FREE:
		return false
	var v := KFView.frame
	return v == null or v.creature_seen(int(a["px"]), int(a["pz"]), int(a.get("floor", 2)),
		int(a.get("eflags", 0)))


# render_walk asks the view every frame the game draws; the port's eye turns
# every rendered frame, between the creatures' own.
# @port engine -- each creature's node shown or not by _shown, and lit, every rendered frame
func _cull() -> void:
	for k in nodes:
		var a = actors[k]
		if a == null or (a.has("scale3") and (a["scale3"] as Array).has(0)):
			continue
		var on := _shown(a) and KFModels.here(0x80 + int(a["model"]))
		(nodes[k] as Node3D).visible = on
		if on:
			if int(a.get("eflags", 0)) & 0x20:
				(nodes[k] as Node3D).basis = _draw_basis(a)   # turned to the screen, as the eye turns
			_light(k)


var lit := {}                   # slot -> its meshes, and the light they were last given


# The light a shown creature is drawn with: what render_walk hands
# draw_model_plain (0x80040c94) -- its floor (+3), place, the second class
# and how far (+0x14, +0x16) and its angles +0x40, +0x42 + 0x800, +0x44, or
# none for flag 0x20 -- through KFLight.model_light, into its meshes'
# instance parameters, which scroll.gd's shader lights each face by; and,
# while its +0x13 asks for it (light.gd semi_rate), its materials' semi-
# transparent twins at the GPU's rate. One that never woke through
# actor_wake has its light (0x3e or 0x37, 0x800).
# @port engine -- light_of's light into the creature's meshes, and its materials' semi-transparent twins at its rate
func _light(k: int) -> void:
	var a: Dictionary = actors[k]
	if coll == null or coll.look.is_empty():
		return
	var kind: Dictionary = kinds.get(int(a["kind"]), {})
	var tint := int(a.get("b14", 0x3E if int(kind.get("model_byte", 0)) < 0x32 else 0x37))
	var fade := int(a.get("fade", 0x800))
	var flag20 := int(a.get("eflags", 0)) & 0x20 != 0
	var ang := Vector3i(int(a.get("pitch", 0)), int(a["ry"]), int(a.get("roll", 0)))
	var key := [KFLightTable.gen, flag20, ang, int(a["px"]) >> 11, int(a["pz"]) >> 11, int(a.get("floor", 2)), tint & 0xFF,
		fade & 0xFFFF]
	var have: Array = lit.get(k, [])
	if have.is_empty():
		var meshes := []
		var nd: Node3D = nodes[k]
		if nd is MeshInstance3D:
			meshes.append(nd)
		meshes.append_array(nd.find_children("*", "MeshInstance3D", true, false))
		var base := []
		var scroll0 := get_node_or_null("../Scroll")
		var sk: Dictionary = skins.get(k, {})
		if not sk.is_empty():
			# a skin (anim.gd) makes its surfaces again each frame, which drops
			# a node's overrides; its own list of materials is what it puts back
			for part in sk["parts"]:
				for si in (part["surfaces"] as Array).size():
					var sf: Dictionary = part["surfaces"][si]
					var cur = sf["material"]
					if cur is BaseMaterial3D and scroll0 != null and scroll0.has_method("world_of") \
							and (cur as BaseMaterial3D).albedo_texture != null:
						cur = scroll0.call("world_of", cur)
						sf["material"] = cur
						var own: ArrayMesh = part["mesh"]
						if si < own.get_surface_count():
							own.surface_set_material(si, cur)
					base.append([part, si, cur])
		else:
			for m in meshes:
				var mi := m as MeshInstance3D
				for i in (mi.mesh.get_surface_count() if mi.mesh else 0):
					base.append([mi, i, mi.get_active_material(i)])
		if base.is_empty():
			return
		have = [meshes, null, base, -1]
		lit[k] = have
	var rate := KFLight.semi_rate(int(a.get("b13", 0)) & 0x7F)
	if rate != int(have[3]):
		have[3] = rate
		var scroll := get_node_or_null("../Scroll")
		for b in have[2]:
			var bm = b[2]
			if bm is ShaderMaterial and rate >= 0 and scroll != null and scroll.has_method("semi_of"):
				bm = scroll.call("semi_of", bm, rate)
			if b[0] is MeshInstance3D:
				(b[0] as MeshInstance3D).set_surface_override_material(int(b[1]), bm)
			else:
				var part: Dictionary = b[0]
				part["surfaces"][int(b[1])]["material"] = bm
				var own: ArrayMesh = part["mesh"]
				if int(b[1]) < own.get_surface_count():
					own.surface_set_material(int(b[1]), bm)
	if str(have[1]) == str(key):
		return
	have[1] = key
	KFLight.apply(have[0], light_of(coll, flag20, ang, int(a.get("floor", 2)), tint & 0xFF, fade & 0xFFFF,
		int(a["px"]), int(a["pz"])))


# What a creature is lit by (_light): KFLight.model_light of its cell's
# class at its floor +3, blended toward the second class +0x14 by +0x16, the
# light turned by its angles +0x40, +0x42 + 0x800, +0x44 -- or by none for
# the flag 0x20, whose angles render_walk zeroes (0x80040c34).
# @orig game:0x80040cbc render_walk+0x1d8  status:verified -- the floor, the second class, how far and the angles into draw_model_plain: tools/routines.py creature_draw_cases, 300 of 300 runs of the game's own creature loop, the light and colour matrices, the background and the fog's near and far exactly; the self-test
static func light_of(c: KFCollision, flag20: bool, ang: Vector3i, floor_bits: int, second: int, far: int,
		x: int, z: int) -> Array:
	var rot := [0x1000, 0, 0, 0, 0x1000, 0, 0, 0, 0x1000]
	if not flag20:
		rot = KFLight.matrix_from_angles(c, ang.x & 0xFFFF, (ang.y + 0x800) & 0xFFFF, ang.z & 0xFFFF)
	return KFLight.model_light(c.look, KFLight.cell_class(c, x, z, floor_bits), second, far, rot)


var marked := PackedByteArray()  # the marks of the last frame drawn


# The creatures drawn, in their order, each asking for a pose as
# draw_model_plain has it ask: under 0x80 +0xc is an animation, its model's
# or none.
# @orig game:0x8003ee44 draw_model_plain+0xaf8  status:transcribed -- model_animate asked for a creature's word +0x5c; which are drawn _shown's and models.gd's, the slots posecache.gd's
func ask_poses() -> void:
	for k in SLOTS:
		var a = actors[k]
		if a == null or int(a.get("anim", 0x80)) & 0xFF >= 0x80 or not _shown(a) \
				or not KFModels.here(0x80 + int(a["model"])):
			continue
		KFPoseCache.ask(k, 0x80 + int(a["model"]), KFAnim.moves(int(a["model"])))


# render_walk's marks for the banks (0x80040d2c): every creature it draws
# marks its kind's two sound bytes (+7 and +8, 0xff none) in 0x60 bytes,
# which sound_banks_keep reads after the loop (audio.gd keep_banks), and its
# model, for models_keep (models.gd): it is drawn once that is in.
# @orig game:0x80040d2c render_walk+0x248  status:verified -- the marks, through tools/view.py walk_check (the game's own creature loop: 280 of 280 runs, the scratchpad's marks among them); the models' marks (+1 at 0x1f800124) for models_keep by the same loop
func _banks() -> void:
	var marks := PackedByteArray()
	marks.resize(0x60)
	var seen := PackedByteArray()
	seen.resize(0x80)
	for k in SLOTS:
		var a = actors[k]
		if a == null or not _shown(a):
			continue
		seen[int(a["model"]) & 0x7F] = 1
		var kd: Dictionary = kinds.get(int(a["kind"]), {})
		for b in kd.get("banks", []):
			if int(b) < 0x60:
				marks[int(b)] = 1
	marked = marks
	if KFModels.on:
		KFModels.keep(0, 0, 0x80, seen, 0x80)
	KFAudio.get_audio().keep_banks(marks)


# @port engine -- each creature's node shown by _shown and turned by _draw_basis
func refresh() -> void:
	for k in nodes:
		var a: Dictionary = actors[k]
		var n: Node3D = nodes[k]
		n.visible = _shown(a) and KFModels.here(0x80 + int(a["model"]))
		if a.has("scale3") and (a["scale3"] as Array).has(0):
			n.visible = false       # a scale of 0 draws nothing (opcode 0x1a in its chest)
			continue
		n.basis = _draw_basis(a)
	shown = changes
	var g := get_node_or_null("../Ghost")
	if g and not g.get("compare"):
		g.call("_hud", "")


# @port check -- the readout's lines
func summary() -> String:
	var n := [0, 0, 0, 0]
	for a in actors:
		if a != null and a["cat"] != FREE and a["st"] >= 0 and a["st"] < 4:
			n[a["st"]] += 1
	var s := "%d drawn, %d dormant, %d held, %d gone   F10 kills the nearest" % [
		n[ACTIVE], n[DORMANT], n[HELD], n[GONE]]
	if not last.is_empty():
		s += "\n" + "\n".join(last)
	return s
