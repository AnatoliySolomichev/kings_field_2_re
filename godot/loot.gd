extends Node
# Chests, and what the player takes out of them and off the floor.
#
# A small chest is three objects in one cell: the body (type 155), a lid of
# class 6 0x280 above it, and a class-0x40 thing inside that the lid hides on
# its first frame (object_mode 0); a big chest is one object of class 7. The
# arms that move them -- object_interpreter's for opcodes 6 (0x80048790) and 7
# (0x80048960) -- and object_give (0x8005db30), which hands a thing over, are
# tools/chests.py in Python, and FORMATS.md "Chests, and picking things up"
# has the reading. In short:
#
#   lid        USE -- object_interact, the lid within 0x155 of facing the
#              player and its lock 0xff -- writes 0xfe into the lock; the arm
#              then kicks its X angle by -0x10 and springs it to 0xa00
#              (spring_to, 8 and 4), showing what is inside, which can be
#              taken once the angle is under 0xc00: 82 frames from USE to
#              rest, and seven lids in the snapshots, one still moving, lie
#              on that path
#   big chest  the same lock; then a counter up by 0x80 a frame is its
#              model's animation clock, and at 0xfff what is inside is free
#   a thing    object_give, for a class-0x40 object whose +0x38 is 0xff.
#              Gold is counted at once, with a banner; anything else flies to
#              the eye while the view levels, spins until a button goes down,
#              and is taken on USE -- if give_item has room -- or put back
#
# Locks other than 0xff say why not (KFMessages): 0xf1 "Sealed", 0xf0 "Spell
# is Cast", an opened chest with nothing in it "Empty", and the rest --
# keys, in the main -- "Locked". The keys themselves are use_item's
# (godot/useitem.gd), which use_item here hands the world to.
#
# USE walks every object in front in slot order, as the game's one walk
# does (_interact, over KFInteract.next_arm): a door, a lift, a lid's lock, a
# trap at rest springing (classes 0x51 and 0x52), a lever turning (0x53), the
# broken shovel and the broken sword lying about saying so (types 0xf8 and
# 0xf9), Orladin's seal answering by its lock as a big chest does --
# "Locked" (+0x38 0x88) until the key opens it (0xfe), then "Empty" once its
# thing is taken.
#
# A pedestal (opcode 0x18, level 4's type 0x101) holds a gate's bits: the key
# put on it is an object of its own in the ring of slots 380..395, which
# object_use_state moves down onto it over twenty frames; then the pedestal ORs
# its mask into its gate's lock (doors.gd), and USE opens the gate. Taken back
# -- object_give, while the gate is at rest -- the key leaves, and the mask
# with it.
#
# Orladin's key opens two things of its own on levels 14, 16 and 17
# (tools/seals.py). A seal (opcode 0x17) holds a thing hidden and the key's
# model far below the floor: opened, the key rises into it turning, the two
# fade, and the thing lifts and bobs (opcode 0x10) until it is taken. Orladin's
# pedestal (opcode 0x1a) takes the key -- its own object, made in the gold
# ring -- down onto it, ORs its bits into its gate's lock, and the two fade
# and are gone.
#
# @exe game

const TICK_HZ := 15.0
const LID_OPEN := 0xA00
const LID_KICK := -0x10
const LID_ACCEL := 8
const LID_FRICTION := 4
const LID_FREE := 0xC00
const BIG_RATE := 0x80
const OPENED := 0xFE
const FREE := 0xFF
const GONE := 0xFF                 # the type of a thing taken
const NOTHING := 0xFFFF            # +0x3a when a chest holds nothing
const GOLD_KIND := 0x20            # the type row's +1 for gold
const NO_FACING := 0x95            # the one type find_object asks no facing of
const USE_UP := 0x1F4
const USE_REACH := 0x320
const USE_OWN := 0x9C4
const USE_FACING := 0x200
const LID_FACING := 0x155
const TALK_FACING := 0x12C         # object_interact's facing test for a talker
const EYE := 0x640
const FLIGHT := 0x200
const SPIN := 0x40
const TURN_BACK := 0x100
const TURN_TOL := 0x80
const ARROWS := 0x93
const LIGHT_ARROWS := 0x94

const KEY_RING := 380              # pedestal_put_key's find_free_slot(0x17c, 0x10, -1)
const KEY_RING_SIZE := 16
const KEY_START := [0, -0x600, 0x190]   # 0x8009c318: where the key is set down, turned by the pedestal
# 0x8009c320, where it comes to rest: GAME.EXE's data, which the arm writes --
# a key of the corridor (0x86) on a pedestal of level 23 makes the height
# CORRIDOR_REST, and it stays so for every pedestal after, on any level, until
# GAME.EXE comes off the disc again (loadscreen.gd _init_game)
static var key_end := [0, -0x500, 0]
const CORRIDOR_KEY := 0x86
const CORRIDOR_LEVEL := 23
const CORRIDOR_REST := -0x480           # gp+0x10e, 0x8004af24
const KEY_FRAMES := 20             # the arm's last argument to object_use_state
const KEY_OP := 0x70               # the key on a pedestal: level_hooks+0x24, which on level 4 does nothing
const AT_REST := 0x63
const PEDESTAL := 0x101            # the pedestals Silviera's key is for
const SEAL_OP := 0x17              # Orladin's seal (0x8004847c)
const BOB_OP := 0x10               # what a seal lifts, turning and bobbing (0x8004b1d4)
const ORLADIN_OP := 0x1A           # Orladin's pedestal (0x8004b000)
const ORLADIN_KEY := 0x88
const SEAL_FROM := [0, -0x200, 0]  # 0x8009c2f4: where the key rises from, turned by the seal
const SEAL_TO := [0, 0, 0]         # 0x8009c2fc
const SEAL_FRAMES := 0x28
const SEAL_SPIN := 0x100           # the key's yaw a frame as it rises
const SEAL_WAIT := 0x15
const SEAL_RAISE := 0x7530         # the key brought up from below the floor
const SEAL_KEY_BIAS := -0xB4       # and its +0xe, so that it is drawn over the seal
const FADE_BITS := 5               # +2's low bits: semi-transparent, at rate 1
const FADE_LIGHT := 0x32           # +5: the lighting class the model blends towards by +0x10
const SEAL_FADE_FROM := 0x400
const SEAL_FADE_STEP := 0xC0
const RISE := 0x30                 # what the thing lifts a frame, for 0x1f frames
const RISE_FRAMES := 0x20
const BOB_TURN := 0x80
const ORLADIN_START := [0, -100, 300]   # 0x8009c328: where the key is set down
const ORLADIN_END := [0, 0, 64]         # 0x8009c330
const ORLADIN_FADE := 0x100
const ORLADIN_FADED := 0xFFF
const GOLD_RING := 0x15E           # the key's own object: slot 350 + the pedestal's +0x39
const GOLD_TYPE := 0x95            # object_mode 0 leaves gold's angles alone
const PEDESTAL_KEYS := [0x86, 0x8D, 0x88]   # object_give's types that stand on a pedestal
const WRONG_KEY := 7

const SEALED := 5                  # the banners object_interact raises
const LOCKED := 6
const SPELL := 0x17
const EMPTY := 0x1A
const GOLD := 0x19

var after_service := false         # a service a conversation ended in is up
var talker = null                   # the creature a conversation's call is with
var talk_header := {}               # its conversation's header, for the call's end
var talk_saved := -1                # the talker's +0xc kept at the call's first line; -1 none started
var talk_held := -1                 # the line held back while the talker's animation plays
var talk_ending := false            # the end animation playing; the call ends after it
var choosing := []                  # [level, arm] whose hook waits on smith_choose
var after_save := -1               # the save screen is up: the slot the walk goes on from
var player: Node3D
var rows := {}                     # slot -> row, lootNN.json and the state
# the seals' and the pedestals' object_sound, as their arms name it: [slot,
# sound] -- -1 for the seal's own type row's +0xf -- played after the frame
static var heard: Array = []
var loaded := false                # lootNN.json read: the level's frame runs, chests or none
var slots := []                    # in slot order, as object_interact asks
var acc := 0.0
var give := {}                     # object_give while it runs
var fountains := []                # the slots of classes 0x12 and 0x16 (godot/fountains.gd)
var fountain := {}                 # a fountain's light ramps while they run
var light := []                    # the levels' code's light ramps still to play, a frame each (_light)
var light_holds := false           # whether the ramps hold the world (KFGame.modal) themselves
var obj_frames := []                # the levels' code's inline frames still to play: {slot: its record}
var obj_final := {}                 # slot -> its record as the code left it, put back after them
var frames_hold := false            # whether those frames hold the world themselves
var press := 0                     # a press latched for its next frame
var reading = null                 # the document up, load_entry's frames
var resume := 0                    # where object_interact goes on after it
var talking := {}                  # script_interpreter's call while it runs (KFTalk)
var talk_walks := true             # object_interact's call goes on to the objects; use_item's does not
var gifts := []                    # the things a level's entry 4 gave, for object_give
const NO_LINE := -9                # KFTalk.advance's answer that waits behind a thing given (_talk_next), or none
var talk_line := NO_LINE
var triggers := []                 # the slots of opcode 0xe1, the rectangles that run the level's entry 3
var lake := []                     # the slots of opcodes 0x5f and 0xa6: level 2's lake (godot/lake.gd)
var teleports := []                # the slots of opcode 0xe8: level 7's teleports (godot/teleports.gd)
var marks := []                    # the slots of opcodes 0xe6, 0x12 and 0x16: the depth bias and the clocks (godot/objects.gd)
var scene_records := []            # scenes.json: seq_data's sixteen records of 52 bytes
var lake_words := []               # the seventeen words level 2's switch reads (lake.json)
var fired := {}                    # slot -> a trigger's +0x40: fired, until the player steps out
# What was opened, taken, dropped and set down goes where the game keeps it,
# the level's stream (KFLevelState): out of it when the level loads, into the
# level's table when it is left. The epoch this scene was made in, so that one
# made before a save was put back writes nothing; and the level's type rows'
# classes (lootNN.json's), which a thing made again is looked up in.
var made_epoch := -1
var classes: Array = []
# The level this scene is of. A crossing names the next one in KFGame before
# the scene goes, so leaving asks this, not KFGame.
var level := -1
# What a creature can leave when it dies (lootNN.json's "spawn"): type ->
# {the type row's fields, the hidden tNNN node a drop is copied from}.
var templates := {}
# The three rings of ten slots drops go to, and the count each keeps:
# 0x8019839a for the gold (350..359), 0x8019839c for a dying behaviour's thing
# (360..369), 0x8019839e for what a category-1 creature carried (370..379).
# They are the game's global counters, so they go on across a crossing;
# sub_8004485c clears them at game_main's start (clear_drop_counts).
static var counters := {0x15E: 0, 0x168: 0, 0x172: 0}


# @port helper -- sub_8004485c's three drop counters back to 0 at game start
static func clear_drop_counts() -> void:
	counters = {0x15E: 0, 0x168: 0, 0x172: 0}


# The pedestals (lootNN.json's "pedestals"), each with its state, lock, ring
# place (+0x39) and count (+0x40); the keys one can hold (type -> {the type
# row's fields, the hidden qNNN node}); and find_object's view of every
# object the level places ("find").
var pedestals: Array = []
var key_templates := {}
var finds := {}
var held_locks := {}               # slot -> {op, state, lock}: an object a pedestal or a key asks of
var levers := []                   # the slots of opcodes 0x53, 0x56 and 0x58 (levers.gd)
var lever_rows := {}               # slot -> lootNN.json's row, with its node and skin
var traps := []                    # the slots of the traps (traps.gd) and the pads (warps.gd)
var trap_rows := {}                # slot -> what the arms read of its type, its nodes and skin
var door_slots := {}               # doors.gd's and the other leaves', whose records are the table's own
var trap_world := {}               # what the arms ask of the world
var interp: KFInterpret = null     # object_interpreter's walk over them all (interpret.gd)


# @port data -- reads lootNN.json, tools/level3d.py build_loot's rows, and finds their nodes
func _ready() -> void:
	player = get_node_or_null("../Player")
	if player == null:
		return
	# the table as level_load makes it -- cleared, the game's loader over the
	# level's records -- or, without them in the project, objload's after
	# the first frame; a death reloads level 0 too
	KFMap.level_in(player._level())     # level_map_rects in, the walked cells zeroed
	var au := KFAudio.get_audio()
	var came := KFObjPlace.level_in(player.coll, player._level(), au.blanks if au else 0,
		Vector3i(int(player.gx), int(player.gy), int(player.gz)))
	if came.is_empty():
		KFObjTable.load_level(player._level())
	else:
		var sky := get_node_or_null("../Sky")
		if sky and came.has(KFObjPlace.SKY_ON):
			sky.set("on", int(came[KFObjPlace.SKY_ON]) != 0)
			sky.set("view_byte", int(came[KFObjPlace.ZONE_VIEW_BYTE]))
	var path := "res://loot%02d.json" % player._level()
	if not FileAccess.file_exists(path):
		return
	var doc = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(doc) != TYPE_DICTIONARY:
		return
	var objs := get_node_or_null("../Objects")
	for key in doc.get("spawn", {}):
		var t: Dictionary = doc["spawn"][key]
		var tn: Node3D = objs.find_child("t%03d" % int(key), true, false) if objs else null
		if tn:
			tn.visible = false
		templates[int(key)] = {"row": t, "node": tn}
	for key in doc.get("keys", {}):
		var tn: Node3D = objs.find_child("q%03d" % int(key), true, false) if objs else null
		if tn:
			tn.visible = false
		key_templates[int(key)] = {"row": doc["keys"][key], "node": tn}
	for row in doc.get("pedestals", []):
		var pd := {}
		for key in row:
			var v = row[key]
			pd[key] = int(v) if typeof(v) == TYPE_FLOAT else v
		pd["angles"] = (pd["angles"] as Array).map(func(v): return int(v))
		pd["tail"] = (pd["tail"] as Array).map(func(v): return int(v))
		# its place, angles, +0, opcode, state, lock, ring and count are the table's
		var own := {}
		for key in ["slot", "tail", "reach", "top"]:
			if pd.has(key):
				own[key] = pd[key]
		pedestals.append(KFObjRec.wrap(int(pd["slot"]), own))
	for f in doc.get("find", []):
		finds[int(f[0])] = (f as Array).map(func(v): return int(v))
		if not came.is_empty() and f.size() > 10 and KFObjTable.u8(int(f[0]), 4) == 9:
			finds[int(f[0])][10] = 9           # until the first frame, whose hiding it is
		if f.size() > 10 and int(f[10]) == KFTriggers.OP:
			triggers.append(int(f[0]))
		if f.size() > 10 and int(f[10]) in [KFLake.OP_STAMP, KFLake.OP_SWITCH]:
			lake.append(int(f[0]))
		if f.size() > 10 and int(f[10]) in [KFTeleports.OP, KFTeleports.FADE_OP]:
			teleports.append(int(f[0]))
		if f.size() > 10 and int(f[10]) in KFObjects.MARK_OPS:
			marks.append(int(f[0]))
		if KFFountains.COLOURS.has(int(f[1])):
			fountains.append(int(f[0]))
	for row in doc.get("levers", []):
		_lever_row(row, objs)
	for row in doc.get("traps", []):
		_trap_row(row, objs)
	if not traps.is_empty():
		_trap_world()
	scene_records = _scene_records()
	if not lake.is_empty():
		lake_words = _lake_words()
	var level_mesh := get_node_or_null("../Level")
	for row in doc["rows"]:
		var r := {}
		for key in row:
			var v = row[key]
			r[key] = int(v) if typeof(v) == TYPE_FLOAT else v
		var ang := []
		for v in r["angles"]:
			ang.append(int(v))
		r["angles"] = ang
		r["node"] = objs.find_child("k%03d" % int(r["slot"]), true, false) if objs else null
		if int(r["op"]) == 7 and level_mesh:
			var cell: Node3D = level_mesh.find_child("t%03d" % int(r["slot"]), true, false)
			if cell:
				r["tiles"] = cell
		r["state"] = 0
		r["counter"] = 0
		r["skin"] = {}
		r["pos"] = Vector3i(int(r["x"]), int(r["y"]), int(r["z"]))
		if r.has("tail"):
			r["tail"] = (r["tail"] as Array).map(func(v): return int(v))
			r["ring"] = int(r["tail"][1])
		# as the loader leaves every record: +0x40's word 0xffffffff (the
		# count its low byte), +2 0, +5 0xff, +0x10 0
		if not came.is_empty():
			# +0 and +0x38 as the loader has just left them: lootNN.json's are a
			# fresh first frame's, 0 for what a chest holds, and an opened chest
			# hides nothing
			r["b0"] = KFObjTable.u8(int(r["slot"]), 0)
			if r.has("lock"):
				r["lock"] = KFObjTable.u8(int(r["slot"]), 0x38)
		r["n"] = 0xFF
		r["b5"] = 0xFF
		r["fade"] = 0
		# a view of its record in the object table: what it writes of the
		# record is the table's (objrec.gd) -- +0x40 a word of 0xff as the
		# loader leaves it, which this had as 0xffffffff (`base`), and +2 and
		# +0x3e as it leaves them, which this zeroed (a flag-0x20 type's +2
		# is 0x80; +0x3e is the placement's, a fall's speed only once it falls)
		rows[int(r["slot"])] = KFObjRec.wrap(int(r["slot"]), r)
	slots = rows.keys()
	slots.sort()
	classes = (doc.get("classes", []) as Array).map(func(v): return int(v))
	# the level's stream -- a table left last time written into it first --
	# over a fresh table of the placement, kept as the level in hand's
	made_epoch = KFLevelState.epoch
	var lv: int = player._level()
	level = lv
	KFItems.level = lv                     # give_item's entry 6 is this level's
	var d := KFLevelState.decoded(lv)
	var table := KFLevelState.fresh_table(finds)
	KFLevelState.apply_table(table, d, classes, _rand_fn())
	KFLevelState.tables[lv] = table
	take_stream(d)
	var dn := get_node_or_null("../Doors")
	if dn:
		dn.take_stream(d)
		for o in dn.doors + dn.lifts + dn.gates + dn.walls:
			door_slots[int(o["slot"])] = true
			if o.has("px"):
				door_slots[int(o["partner"])] = true
	KFScenes.reset()                       # level_load's, before the level's own hooks
	loaded = true
	call_deferred("_come_in")


# The level in, as level_load ends it: the level's own entry 5 once every
# node has its record (the creatures, the doors), then object_interpreter's
# first pass.
# @port engine -- entry 5, then the first frame, once the scene's nodes are ready
func _come_in() -> void:
	_level_in()
	_first_frame()
	table_sync()


# The port's objects into its object table (objtable.gd) as the game would
# hold them: every one views() has, a trigger's +0x40 as it stands. Once a
# frame of the game, which is as often as the game's own table changes.
# @port engine -- views() into KFObjTable, until each module keeps its objects there
func table_sync(objs := []) -> void:
	if objs.is_empty():
		objs = views()
	for k in objs.size():
		var o = objs[k]
		if o != null and fired.has(k) and not rows.has(k) and not door_slots.has(k):
			o["b40"] = int(fired[k])
		KFObjTable.put_view(k, o)


# The level's own entry 5 (KFLevelIn.entry5) as it comes in, over the
# bytes _bytes takes out of the port, and what it wrote put back (_bytes_back)
# and its stamp_rect acted out. Not acted: the levels' routines that change
# their look (4, 6 and 26), the bytes the port does not keep (+2, +5,
# +0x10, the scale, +0x3c..+0x3e of the markers), and an object switched by
# +0 among the static ones (the level's one mesh) -- but for those with a node
# of their own. A thing it makes in the ring (level 17's at the portrait) is
# made a row of the port's from its key template.
# @port engine -- the bytes handed to KFLevelIn.entry5 and its writes put back
func _level_in() -> void:
	var lv: int = player._level()
	KFTalk.load_level(lv)
	var w := _bytes()
	KFLevelIn.entry5(lv, w["m"])
	var n := _bytes_back(w)
	_act(w["m"]["calls"])
	KFInfo.note("level in: entry 5 of level %d, %d bytes written, %s" % [lv, n,
		str(w["m"]["calls"])])


# What the levels' own code reads, out of the port, at the game's addresses
# (KFLevelIn's {"mem", "calls"}): the story flags, the pack, the figures,
# the HP and MP and their most, drop_count_gold, the warp's byte
# (0x801b25ee), the player's place, view and state, what is worn, the
# creatures' +0, +3, +9 and place -- and every object's whole record, which
# is the port's object table itself ("objtable": KFLevelIn reads and writes
# it there), brought up to date from views() first; only the type rows
# find_object reads are copied in.
# @port engine -- the port's fields as the game's bytes, the object table as it is
func _bytes() -> Dictionary:
	# the flags, the pack, the figures, the HP and MP, drop_count_gold, the
	# warp's byte, the player's place, view and state, what is worn and the
	# music are read and written where the port keeps them (live_rd, live_wr)
	var m := {"mem": {}, "calls": [], "frames": []}
	var an := get_node_or_null("../Actors")
	var list: Array = an.get("actors") if an != null and an.get("actors") != null else []
	for k in 200:
		var c = list[k] if k < list.size() else null
		KFLevelIn.wr(m, KFLevelIn.A(k), 0xFF if c == null else int(c["cat"]))
		KFLevelIn.wr(m, KFLevelIn.A(k, 3), 0 if c == null else int(c.get("floor", 0)))
		KFLevelIn.wr(m, KFLevelIn.A(k, 9), 0 if c == null else int(c["st"]))
		if c != null:
			KFLevelIn.wr(m, KFLevelIn.A(k, 0x2C), int(c["px"]), 4)
			KFLevelIn.wr(m, KFLevelIn.A(k, 0x30), int(c["py"]), 4)
			KFLevelIn.wr(m, KFLevelIn.A(k, 0x34), int(c["pz"]), 4)
	# the objects are the port's object table itself, brought up to date:
	# the levels' code reads and writes every byte of a record there
	var objs := views()
	table_sync(objs)
	m["objtable"] = true
	for k in objs.size():
		var o = objs[k]
		# what find_object reads of the type's row
		if o != null and int(o["type"]) != GONE:
			var row: int = KFBarrels.TYPES + 24 * int(o["type"])
			KFLevelIn.wr(m, row, int(o["cls"]))
			KFLevelIn.wr(m, row + 6, int(o["reach"]), 2)
			KFLevelIn.wr(m, row + 8, int(o["top"]), 2)
	m["live"] = self                      # the copies made, the rest is read where it is
	return {"m": m, "before": (m["mem"] as Dictionary).duplicate(), "mark": KFObjTable.writes,
		"bytes_mark": KFObjTable.bytes_written, "objs": objs, "list": list}


# A byte of the game's memory the levels' own code reads, out of the field
# the port keeps it in, as _bytes used to copy them all in first: the story
# flags, the pack's two arrays, stat 36 and the five skills, the level, the
# HP, MP and their most, drop_count_gold, the warp's byte (0x801b25ee), the
# player's place, state and view's yaw, what is worn and in hand, and the
# music's volume, playing word and sequence. -1 for any other.
# @port engine -- the game's addresses read out of the port's fields
func live_rd(a: int) -> int:
	if a >= KFLevelIn.FLAGS and a < KFLevelIn.FLAGS + KFTalk.FLAG_COUNT:
		var k := a - KFLevelIn.FLAGS
		return int(KFTalk.flags[k]) & 0xFF if k < KFTalk.flags.size() else 0
	var inv: KFItems = player.inventory
	if a >= KFLevelIn.INV_A and a < KFLevelIn.INV_A + 0x96:
		return int(inv.a[a - KFLevelIn.INV_A]) & 0xFF
	if a >= KFLevelIn.INV_B and a < KFLevelIn.INV_B + 0x96:
		return int(inv.b[a - KFLevelIn.INV_B]) & 0xFF
	var ch: Dictionary = player.character
	if a >= KFLevelIn.SKILLS and a < KFLevelIn.SKILLS + 10:
		var grow: Array = ch.get("grow", [0, 0, 0, 0, 0])
		return _byte_of(int(grow[(a - KFLevelIn.SKILLS) / 2]), (a - KFLevelIn.SKILLS) & 1)
	for f in [[KFLevelIn.STAT36, 2], [KFScenes.HP, 2], [KFScenes.HP_MAX, 2], [KFScenes.MP, 2],
			[KFScenes.MP_MAX, 2], [KFLevelIn.DROP_COUNT, 2], [KFTicks.VIEW_YAW, 2],
			[KFTicks.MUSIC_ON, 4], [KFTicks.MUSIC, 2], [KFTicks.FLICKER, 4], [KFTriggers.PLAYER_POS, 4],
			[KFTriggers.PLAYER_POS + 4, 4], [KFTriggers.PLAYER_POS + 8, 4]]:
		if a >= int(f[0]) and a < int(f[0]) + int(f[1]):
			return _byte_of(_live_field(int(f[0])), a - int(f[0]))
	if a >= 0x801B25D4 and a < 0x801B25DB:
		return int(player.worn[a - 0x801B25D4]) & 0xFF
	match a:
		KFLevelIn.PLAYER_LEVEL:
			return int(ch.get("level", 1)) & 0xFF
		KFTriggers.WARPED:
			return int(player.warped) & 0xFF
		KFTriggers.PLAYER_STATE:
			return int(player.pstate) & 0xFF
		KFDeaths.IN_HAND:
			return int(player.weapon_id) & 0xFF
		KFTicks.MUSIC_VOLUME:
			return int(KFGame.sound[1]) & 0xFF
	return -1


# @port helper -- the field live_rd reads a word or a halfword at `at` of
func _live_field(at: int) -> int:
	var ch: Dictionary = player.character
	var au := KFAudio.get_audio()
	match at:
		KFLevelIn.STAT36:
			return int(ch.get("stat36", 20))
		KFScenes.HP:
			return int(player.hp)
		KFScenes.HP_MAX:
			return int(player.hp_max)
		KFScenes.MP:
			return int(player.mp)
		KFScenes.MP_MAX:
			return int(ch.get("mp_max", player.mp))
		KFLevelIn.DROP_COUNT:
			return int(counters[0x15E])
		KFTicks.VIEW_YAW:
			return int(player.seen[1])
		KFTicks.MUSIC_ON:
			return int(au.music_playing)
		KFTicks.MUSIC:
			return int(au.music_seq)
		KFTicks.FLICKER:
			return KFTicks.flicker
		KFTriggers.PLAYER_POS:
			return int(player.gx)
		KFTriggers.PLAYER_POS + 4:
			return int(player.gy)
		KFTriggers.PLAYER_POS + 8:
			return int(player.gz)
	return 0


# @port helper -- byte i of v, little-endian
static func _byte_of(v: int, i: int) -> int:
	return (v >> (8 * i)) & 0xFF


# A byte the levels' own code writes, into the field the port keeps it in,
# as _bytes_back used to put them all back after: the story flags, the
# pack, the warp's byte, the five skills, drop_count_gold, the HP and the MP
# (an inn's night). False for any other: the run keeps it.
# @port engine -- the game's addresses written into the port's fields
func live_wr(a: int, b: int) -> bool:
	if a >= KFLevelIn.FLAGS and a < KFLevelIn.FLAGS + KFTalk.FLAG_COUNT:
		var k := a - KFLevelIn.FLAGS
		if k < KFTalk.flags.size():
			KFTalk.flags[k] = b
		return true
	var inv: KFItems = player.inventory
	if a >= KFLevelIn.INV_A and a < KFLevelIn.INV_A + 0x96:
		inv.a[a - KFLevelIn.INV_A] = b
		return true
	if a >= KFLevelIn.INV_B and a < KFLevelIn.INV_B + 0x96:
		inv.b[a - KFLevelIn.INV_B] = b
		return true
	if a == KFTriggers.WARPED:
		player.warped = b
		return true
	if a >= KFLevelIn.SKILLS and a < KFLevelIn.SKILLS + 10:
		var grow: Array = player.character.get("grow", [0, 0, 0, 0, 0])
		var k := (a - KFLevelIn.SKILLS) / 2
		grow[k] = _with_byte(int(grow[k]), (a - KFLevelIn.SKILLS) & 1, b)
		player.character["grow"] = grow
		return true
	if a >= KFLevelIn.DROP_COUNT and a < KFLevelIn.DROP_COUNT + 2:
		counters[0x15E] = _with_byte(int(counters[0x15E]), a - KFLevelIn.DROP_COUNT, b)
		return true
	if a >= KFTicks.FLICKER and a < KFTicks.FLICKER + 4:
		var i := 8 * (a - KFTicks.FLICKER)
		KFTicks.flicker = KFTicks.s32((KFTicks.flicker & ~(0xFF << i) | b << i) & 0xFFFFFFFF)
		return true
	if a >= KFScenes.HP and a < KFScenes.HP + 2:
		player.hp = _with_byte(int(player.hp), a - KFScenes.HP, b)
		return true
	if a >= KFScenes.MP and a < KFScenes.MP + 2:
		player.mp = _with_byte(int(player.mp), a - KFScenes.MP, b)
		return true
	return false


# @port helper -- v, a halfword, with its byte i set to b
static func _with_byte(v: int, i: int, b: int) -> int:
	return (v & ~(0xFF << (8 * i)) & 0xFFFF) | ((b & 0xFF) << (8 * i))


# What the levels' own code wrote, back where the port keeps it: the flags,
# the pack, the warp's byte, the creatures' categories, floors and states
# (actors.gd), and of every record that changed in the object table -- which
# keeps all of it -- what the modules keep of their own: an object's lock,
# state and +0x39 (_write_view), its type --
# 0xff gone -- into the find rows and the things', its view byte into the
# things', a trigger's +0x40, an object's +0x3f, an object's place (a gate
# moved), drop_count_gold, the five skills (a shrine's), the HP and the MP
# (an inn's night). The number of bytes it changed of the port's memory and wrote into the table.
# @port engine -- the game's bytes back into the port's fields
func _bytes_back(w: Dictionary) -> int:
	var m: Dictionary = w["m"]
	var mem: Dictionary = m["mem"]
	var before: Dictionary = w["before"]
	var objs: Array = w["objs"]
	var list: Array = w["list"]
	var inv: KFItems = player.inventory
	var changed := []
	for a in mem:
		if not before.has(a) or int(before[a]) != int(mem[a]):
			changed.append(int(a))
	# the records written since the run began, not a copy of the table to
	# set beside it: a record written its own bytes again is read back as it
	# stands, which changes nothing
	var touched := KFObjTable.touched_since(int(w.get("mark", KFObjTable.writes)))
	for a: int in changed:
		if a >= KFLevelIn.FLAGS and a < KFLevelIn.FLAGS + KFTalk.FLAG_COUNT:
			KFTalk.flags[a - KFLevelIn.FLAGS] = int(mem[a])
		elif a >= KFLevelIn.INV_A and a < KFLevelIn.INV_A + 0x96:
			inv.a[a - KFLevelIn.INV_A] = int(mem[a])
		elif a >= KFLevelIn.INV_B and a < KFLevelIn.INV_B + 0x96:
			inv.b[a - KFLevelIn.INV_B] = int(mem[a])
		elif a == KFTriggers.WARPED:
			player.warped = int(mem[a])
		elif a >= KFLevelIn.ACTORS and a < KFLevelIn.A(200):
			var k: int = (a - KFLevelIn.ACTORS) / KFLevelIn.ASTRIDE
			var off: int = (a - KFLevelIn.ACTORS) % KFLevelIn.ASTRIDE
			if k < list.size() and list[k] != null:
				match off:
					0:
						list[k]["cat"] = int(mem[a])
					3:
						list[k]["floor"] = int(mem[a])
					9:
						list[k]["st"] = int(mem[a])
		elif a >= KFLevelIn.OBJECTS and a < KFLevelIn.O(KFLevelIn.COUNT):
			touched[(a - KFLevelIn.OBJECTS) / KFLevelIn.OSTRIDE] = true
		elif a >= KFLevelIn.DROP_COUNT and a < KFLevelIn.DROP_COUNT + 2:
			counters[0x15E] = KFLevelIn.rd(m, KFLevelIn.DROP_COUNT, 2)
		elif a >= KFLevelIn.SKILLS and a < KFLevelIn.SKILLS + 10:
			var grow: Array = player.character.get("grow", [0, 0, 0, 0, 0])
			grow[(a - KFLevelIn.SKILLS) / 2] = KFLevelIn.rd(m, a & ~1, 2)
			player.character["grow"] = grow
		elif a == KFScenes.HP or a == KFScenes.HP + 1:
			player.hp = KFLevelIn.rd(m, KFScenes.HP, 2)
		elif a >= KFLevelIn.PROPS and a < KFLevelIn.PROPS + 128 * 0x18 \
				and (a - KFLevelIn.PROPS) % 0x18 == 2:
			# a prop's view mask, as level 26's entries 5 and 18 light its flames
			var pn := get_node_or_null("../Props")
			if pn != null and pn.has_method("set_mask"):
				pn.set_mask((a - KFLevelIn.PROPS) / 0x18, int(mem[a]))
		elif a == KFScenes.MP or a == KFScenes.MP + 1:
			player.mp = KFLevelIn.rd(m, KFScenes.MP, 2)
	for k in touched:
		var o = objs[k]
		if o == null:
			var made := KFLevelIn.rd(m, KFLevelIn.O(k, 6), 2)
			if key_templates.has(made):     # level 17's thing, as its entry 5 makes it
				_new_key(k, made)               # its bytes are in the table
				KFInfo.note("bytes: slot %d made, a thing of type 0x%x" % [k, made])
			else:
				KFInfo.note("bytes: slot %d made, not in the port" % k)
			continue
		var typ: int = KFLevelIn.rd(m, KFLevelIn.O(k, 6), 2)
		var b0: int = KFLevelIn.rd(m, KFLevelIn.O(k))
		o["op"] = KFLevelIn.rd(m, KFLevelIn.O(k, 4))
		o["state"] = KFLevelIn.rd(m, KFLevelIn.O(k, 8), 2)
		o["b0"] = b0
		if o.has("scale"):
			o["scale"] = KFLevelIn.rd(m, KFLevelIn.O(k, KFLevers.SCALE), 2)
		o["lock"] = KFLevelIn.rd(m, KFLevelIn.O(k, 0x38))
		o["b39"] = KFLevelIn.rd(m, KFLevelIn.O(k, 0x39))
		o["b3f"] = KFLevelIn.rd(m, KFLevelIn.O(k, 0x3F))
		if o.has("b1"):
			o["b1"] = KFLevelIn.rd(m, KFLevelIn.O(k, 1))
			o["ha"] = KFLevelIn.rd(m, KFLevelIn.O(k, 0xA), 2)
		_write_view(k, o)
		if not rows.has(k):                 # a row's is its arm's own: a spring, a count, a height
			fired[k] = KFLevelIn.rd(m, KFLevelIn.O(k, 0x40))
		var x: int = KFTriggers.s32(KFLevelIn.rd(m, KFLevelIn.O(k, 0x14), 4))
		if x != int(o["x"]):
			_move_x(k, x)
		if finds.has(k):
			finds[k][2] = typ
			if (finds[k] as Array).size() > 13:
				finds[k][13] = KFLevelIn.rd(m, KFLevelIn.O(k, 0x3A), 2)
			if (finds[k] as Array).size() > 14:
				finds[k][14] = b0           # kept, or views() hands the first frame's back
			if (finds[k] as Array).size() > 20:
				# what object_interact and the levels' entry 0 ask of a page,
				# a lever or a barrel not yet brought (+0x3e and +0x3c 0)
				finds[k][16] = KFLevelIn.rd(m, KFLevelIn.O(k, 0x3D))
				finds[k][19] = KFLevelIn.rd(m, KFLevelIn.O(k, 0x3C))
				finds[k][20] = KFLevelIn.rd(m, KFLevelIn.O(k, 0x3E))
			if typ == 0xFF or (b0 == 0 and _find_node(k) != null):
				_free_find(k)
			elif _find_node(k) != null:
				_show_find(k)
		if rows.has(k):
			if typ == 0xFF:
				rows[k]["type"] = GONE
			rows[k]["b0"] = b0
	var an := get_node_or_null("../Actors")
	if an != null and an.has_method("refresh"):
		an.refresh()
	# the bytes it changed of the port's memory, and those it wrote into the
	# table (a write of a byte's own value counted too)
	return changed.size() + KFObjTable.bytes_written - int(w.get("bytes_mark", KFObjTable.bytes_written))


# An object the levels' own code freed (+6 0xff) out of sight: its node,
# fNNN, which tools/level3d.py gives the ones it frees (FREED) instead of
# putting them in the level's one mesh -- and one of those switched off by
# its +0 (level 6's statues, once their scene has run): object_collide
# passes both by, so its circle goes too.
# @port engine -- a freed object's model hidden, and its circle
func _free_find(k: int) -> void:
	var nd := _find_node(k)
	if nd:
		nd.visible = false
	for o in player.coll.objects:
		if int(o[0]) == k:
			player.coll.object_moved(k, false, int(o[2]))
			break


# An object with a node of its own the levels' code switched back on (+0 not
# 0, its type not 0xff): seen again, and its circle back in object_collide.
# @port engine -- a freed object's model shown again, and its circle
func _show_find(k: int) -> void:
	var nd := _find_node(k)
	if nd == null or nd.visible:
		return
	nd.visible = true
	for o in player.coll.objects:
		if int(o[0]) == k:
			player.coll.object_moved(k, true, int(o[2]))
			break


# @port helper -- an object's node of its own, fNNN, or null
func _find_node(k: int) -> Node3D:
	var objs := get_node_or_null("../Objects")
	return objs.find_child("f%03d" % k, true, false) if objs else null


# An object a scene of the game's frees at its end -- a statue on block 6
# (actors.gd statue_frame), level 4's charm's two (["gone"]): its type 0xff
# -- find_object passes it by, nothing draws it, object_collide skips it. The
# charm's own is switched off too (`off`: its +0 0); the other has no find row.
# @port engine -- an object's +6 0xff where the port keeps it: its find row or the table, its node, its circle
func object_gone(k: int, off := false) -> void:
	if finds.has(k):
		finds[k][2] = 0xFF
		if off and finds[k].size() > 14:
			finds[k][14] = 0
	KFObjTable.put(k, 6, 2, 0xFF)
	_free_find(k)
	KFInfo.note("object %d gone" % k)


# An object's x moved by the levels' own code (level 4's gate 115, which its
# entry 3 puts on the side the player crossed from): the find row, a door's
# or a gate's place (doors.gd) and the thing's.
# @port helper -- an object's +0x14 where the port keeps it
func _move_x(k: int, x: int) -> void:
	if finds.has(k):
		finds[k][3] = x
	if rows.has(k):
		var p: Vector3i = rows[k]["pos"]
		rows[k]["pos"] = Vector3i(x, p.y, p.z)
	var dn := get_node_or_null("../Doors")
	if dn:
		for d in dn.doors + dn.lifts + dn.gates + dn.walls:
			if int(d["slot"]) == k:
				d["x"] = x


# The calls the levels' own code makes that the port acts out: stamp_rect
# into the cells (doors.gd), player_take_hit and effect_hurt_player on the
# player, the armour put on, the stats, a banner, the light's frames
# (0x8005d948, _light). Not acted: the scenes' frames (render_frame), the
# sounds, the looks' routines, and give_item's and take_item's level hooks,
# logged ["hook", ..]
# where the bytes were changed -- level 17's entry 3 alone gives and takes
# that way, and its entries 6 and 11 are empty (tools/givetake.py); a thing
# given through KFItems runs its level's entry 6 there.
# @port engine -- the levels' calls acted out
func _act(calls: Array) -> void:
	var recalc := false
	for call in calls:
		match str(call[0]):
			"stamp":
				var dn := get_node_or_null("../Doors")
				if dn:
					dn.stamp_rect(int(call[1]), int(call[2]), int(call[3]), int(call[4]),
						int(call[5]), int(call[6]), int(call[7]), int(call[8]), int(call[9]))
			"hit":
				var at := Vector3i(player.gx, player.gy, player.gz)
				player._hit([int(call[1]), int(call[2]), int(call[3]), int(call[5]), int(call[6]),
					int(call[7]), int(call[8]), int(call[9])], int(call[4]), int(call[10]),
					int(call[11]), at, int(call[12]) != 0)
			"hurt":
				var fx := get_node_or_null("../Effects")
				var k: int = (int(call[1]) - KFLevelIn.OBJECTS) / KFLevelIn.OSTRIDE
				var o = views()[k] if k >= 0 and k < 396 else null
				if fx and o != null and fx.has_method("hurt_player"):
					fx.hurt_player(Vector3i(int(o["x"]), int(o["y"]), int(o["z"])), int(call[2]),
						int(call[3]), int(call[4]), int(call[5]),
						[int(call[6]), int(call[7]), int(call[8])], int(call[9]),
						[int(call[10]), int(call[11]), int(call[12]), int(call[13]), int(call[14])],
						int(call[15]), int(call[16]))
			"equip_weapon":
				player.equip_weapon(int(call[1]))
			"equip_armour":
				player.equip_armour(int(call[1]), int(call[2]))
			"recalc":
				recalc = true
			"unlock":
				for b in KFLevels.skill_unlock(player.character, int(call[1]), KFTalk.flags):
					KFMessages.announce(int(b))
			"seq":                      # seq_lookup: a talker's line heard (KFSeq)
				KFSeq.heard(int(call[1]), int(call[2]))
			"announce":
				KFMessages.announce(int(call[1]))
			"look":                     # a level's look routine at its fraction (4, 6, 26)
				if KFLightTable.look_call(player._level(), call):
					KFInfo.note("look: %s" % str(call.slice(2)))
			"light_reset":              # level 26's hook: the table at once, as the game's
				if not KFLightTable.source.is_empty():
					player.coll.look = KFLightTable.reset(player.coll.look)
			"light_step":
				if not KFLightTable.source.is_empty():
					player.coll.look = KFLightTable.step(player.coll.look)
			"frame_e14":
				pass                    # sub_80030e14's own work is player.gd's every frame
			"sound_key_fits":
				KFAudio.get_audio().play_2d(0x10, 0x64)
			"light":
				_light(call)
			"sound":                    # object_sound(record, tone): levers, the lake
				var p := _obj_place(int(call[1]))
				if not p.is_empty():
					KFAudio.get_audio().object(p, int(call[2]))
			"sound_at":                 # sound_cue_at(kind, place, -, note): the triggers
				var q := _obj_place(int(call[2]))
				if not q.is_empty():
					KFAudio.get_audio().cue(int(call[1]), q, int(call[4]))
	if recalc:
		player.recalc_stats()


# The place of the object whose record holds `addr` (KFLevelIn's bytes:
# a record's own address or its +0x14), as the port keeps it, or [].
# @port helper -- an address in the objects' bytes back to the object's place
func _obj_place(addr: int) -> Array:
	var k: int = (addr - KFLevelIn.OBJECTS) / KFLevelIn.OSTRIDE
	if addr < KFLevelIn.OBJECTS or k >= 396:
		return []
	var o = views()[k]
	return [] if o == null else [int(o["x"]), int(o["y"]), int(o["z"])]


# Opcode 0xe1 for the trigger rectangle in slot k (KFTriggers.arm): the
# player out of its rectangle clears its +0x40 at once; in it and not yet
# fired, the arm runs over the port's bytes and what it wrote goes back.
# @port engine -- a trigger's arm over the port's bytes
func trigger_arm(k: int) -> void:
	var f: Array = finds[k]
	var inside := KFObjects.player_in_rect(player.gx, player.gz, int(f[3]) >> 11,
		int(f[5]) >> 11, int(f[11]), int(f[12]), player.gy, int(f[4]))
	if not inside:
		fired[k] = 0
		return
	if int(fired.get(k, 0)):
		return
	var lv: int = player._level()
	KFTalk.load_level(lv)
	var w := _bytes()
	KFTriggers.arm(lv, w["m"], k)
	_bytes_back(w)
	_play_frames(w["m"])
	_act(w["m"]["calls"])
	if not (w["m"]["calls"] as Array).is_empty():
		KFInfo.note("trigger: slot %d, %s" % [k, str(w["m"]["calls"])])


# Opcode 0xe6's depth bias or a clock of 0x12 and 0x16 (objects.gd) over
# slot k of the table; +0x40, which views() would put back as the loader
# left it, kept in `fired` as the triggers' is.
# @port engine -- a mark's arm over the port's table
func mark_arm(k: int) -> void:
	if KFObjTable.u8(k, 4) == 0xE6:
		KFObjects.depth_bias(k, player.gx, player.gy, player.gz)
	else:
		var au := KFAudio.get_audio()
		KFObjects.clock(k, au.blanks if au else 0)
	fired[k] = KFObjTable.u8(k, 0x40)


# @port data -- scenes.json: seq_data's sixteen records, which tools/scenes.py reads off FDAT entry 97
func _scene_records() -> Array:
	if not FileAccess.file_exists("res://scenes.json"):
		return []
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://scenes.json"))
	if typeof(d) != TYPE_DICTIONARY:
		return []
	return (d.get("records", []) as Array).map(
		func(r): return PackedByteArray((r as Array).map(func(v): return int(v))))


# @port data -- scene n's record (seq_data + 52 * n), empty past the sixteen
func scene_record(n: int) -> PackedByteArray:
	return scene_records[n] if n >= 0 and n < scene_records.size() else PackedByteArray()


# The machine's bytes and what it reads of the player's, at the game's
# addresses, into `m`: the four of the machine, the sixteen records, the
# player's state, its scene, the walk's count, the view's eight bytes and
# the eight kept as a walk began.
# @port engine -- the scene machine's and the player's fields as the game's bytes
func _scene_in(m: Dictionary) -> void:
	KFLevelIn.wr(m, KFScenes.CUT_NUMBER, KFScenes.number)
	KFLevelIn.wr(m, KFScenes.CUT_PHASE, KFScenes.phase, 2)
	KFLevelIn.wr(m, KFScenes.CUT_PENDING, KFScenes.pending, 2)
	KFLevelIn.wr(m, KFScenes.CUT_RECORD, KFScenes.record, 4)
	for i in scene_records.size():
		var r: PackedByteArray = scene_records[i]
		for j in r.size():
			KFLevelIn.wr(m, KFScenes.SEQ_DATA + KFScenes.STRIDE * i + j, r[j])
	KFLevelIn.wr(m, KFScenes.PLAYER_STATE, int(player.pstate))
	KFLevelIn.wr(m, KFScenes.SCENE_ARG, int(player.scene_arg))
	KFLevelIn.wr(m, KFScenes.WALK, int(player.walk))
	var view := [int(player.pitch), int(player.facing), int(player.roll), 0]
	for i in 4:
		KFLevelIn.wr(m, KFScenes.VIEW + 2 * i, view[i], 2)
		KFLevelIn.wr(m, KFScenes.SAVED + 2 * i, int(player.saved_view[i]), 2)
	for i in 3:
		KFLevelIn.wr(m, 0x801B2618 + 2 * i, int(player.tilt[i]), 2)
		KFLevelIn.wr(m, 0x801B2620 + 2 * i, int(player.scene_tilt[i]), 2)


# @port engine -- what the machine wrote of its own and the player's, back
func _scene_out(m: Dictionary) -> void:
	KFScenes.number = KFLevelIn.rd(m, KFScenes.CUT_NUMBER)
	KFScenes.phase = KFLevelIn.rd(m, KFScenes.CUT_PHASE, 2)
	KFScenes.pending = KFLevelIn.rd(m, KFScenes.CUT_PENDING, 2)
	KFScenes.record = KFLevelIn.rd(m, KFScenes.CUT_RECORD, 4)
	var st := KFLevelIn.rd(m, KFScenes.PLAYER_STATE)
	if st != int(player.pstate):
		if st == 0:
			player._knock_end()
		player.pstate = st
	player.scene_arg = KFLevelIn.rd(m, KFScenes.SCENE_ARG)
	player.walk = KFLevelIn.rd(m, KFScenes.WALK)
	for i in 4:
		player.saved_view[i] = KFLevelIn.rd(m, KFScenes.SAVED + 2 * i, 2)
	for i in 3:
		player.tilt[i] = player.coll._s16(KFLevelIn.rd(m, 0x801B2618 + 2 * i, 2))
		player.scene_tilt[i] = player.coll._s16(KFLevelIn.rd(m, 0x801B2620 + 2 * i, 2))


# Whether opcode 0xe4's arm has anything to do for slot k (KFScenes.arm):
# no scene under way and the player in its rectangle, or its own scene under
# way and the player out of it.
# @port helper -- the arm's two tests, asked before the port's bytes are taken out
func scene_asks(k: int) -> bool:
	if KFScenes.number != 0xFF and KFScenes.number != KFObjTable.u8(k, 0x3A):
		return false
	var inside := KFObjects.player_in_rect(player.gx, player.gz, KFObjTable.s32(k, 0x14) >> 11,
		KFObjTable.s32(k, 0x1C) >> 11, KFObjTable.u8(k, 0x38), KFObjTable.u8(k, 0x39))
	return inside == (KFScenes.number == 0xFF)


# @port engine -- opcode 0xe4's arm for slot k over the port's bytes
func scene_arm(k: int) -> void:
	if scene_asks(k):
		_scene_run(func(m: Dictionary) -> void: KFScenes.arm(m, k), false, [], false)


# game_main's cutscene_step, tenth in its frame (player.gd calls it after its
# controller).
# @port engine -- cutscene_step a frame at a time over the port's bytes
func scene_main() -> void:
	if KFScenes.number == 0xFF or not loaded:
		return
	_scene_run(func(_m: Dictionary) -> void: pass, true, [], false)


# The machine over the port's bytes: `pre` (the rectangles, or nothing),
# cutscene_step with the level's entry 10 (KFScenes.entry10) and entry 7
# (KFScenes.entry7), and what follows put back and acted: the stamps, a
# banner, a shrine's skill and the spells it unlocks, the stats, the warp
# after scene 6 (record 0xc), and the movie str_play plays -- the record's
# +0, \STR\Snn.S -- then `runs`, the fade back the player's state 8 does
# after it, and seq_lookup's lines heard (KFSeq); the frames of an object
# taken away played over (_play_frames).
# @port engine -- cutscene_step over the port's bytes, then its calls acted
func _scene_run(pre: Callable, run_step: bool, runs: Array, clear: bool) -> void:
	var lv: int = player._level()
	KFTalk.load_level(lv)
	var w := _bytes()
	var m: Dictionary = w["m"]
	_scene_in(m)
	w["before"] = (m["mem"] as Dictionary).duplicate()
	w["mark"] = KFObjTable.writes
	w["bytes_mark"] = KFObjTable.bytes_written
	pre.call(m)
	if run_step:
		KFScenes.step(m, func(n: int, k: int) -> void:
			if n == KFScenes.ENTRY_SCENE:
				KFScenes.entry10(lv, m, k)
			else:
				KFScenes.entry7(lv, m, k)
				m["calls"].append(["entry", n, k]))
	_scene_out(m)
	_bytes_back(w)
	_play_frames(m)
	var calls: Array = m["calls"]
	_act(calls)
	var cr := get_node_or_null("../Crossing")
	var movie := -1
	for c in calls:
		match str(c[0]):
			"str_play":
				var n := int(KFScenes.record - KFScenes.SEQ_DATA) / KFScenes.STRIDE
				var rec := scene_record(n)
				movie = int(rec[0]) if rec.size() > 0 else n
				KFInfo.note("scene %d: the level's entry 10, the movie %d" % [n, movie])
			"entry":
				KFInfo.note("scene %d over: the level's entry %d" % [int(c[2]), int(c[1])])
			"warp_to":
				if KFUseItem.warps.is_empty():
					KFUseItem.load_from()
				var plan := KFUseItem.warp_plan(int(c[1]), KFGame.block if not KFGame.block.is_empty()
					else [lv, lv, lv, lv, lv], int(player.pitch))
				if cr and not plan.is_empty():
					cr.warp(plan)
	if cr and (movie >= 0 or not runs.is_empty()):
		cr.scene_movie(movie, runs, clear)


# player_controller's state 8 calls cutscene_step itself, and then fades back
# by the record's +0x22 (`runs`, `clear`: screen_fade(0xff) after).
# @port engine -- the player's state 8: the machine, then the fade back
func scene_step(runs: Array, clear: bool) -> void:
	_scene_run(func(_m: Dictionary) -> void: pass, true, runs, clear)


# @port engine -- a walk over: cutscene_pending 1
func scene_pending() -> void:
	KFScenes.pending = 1


# @port data -- lake.json's seventeen words, which tools/lake.py reads off level 2's overlay
func _lake_words() -> Array:
	if not FileAccess.file_exists("res://lake.json"):
		return []
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://lake.json"))
	if typeof(d) != TYPE_DICTIONARY:
		return []
	return (d.get("patterns", []) as Array).map(func(v): return int(v))


# level_overlay_tick (KFTicks.overlay_tick), a frame of the game at a time:
# the level's own entry 1 and, with story flag 0x65 at 1, the finale, over
# the bytes _bytes takes out of the port, and what it wrote put back: the
# creatures' categories, states and floors, the flags, level 2's lake (the
# switch's state and +0x40, the seventeen's state and +0x3f, which _lake then
# lays), level 0's flicker (object 158's +0x10 and the word at 0x8009c21c, kept
# from frame to frame since 2026-12-25). The finale's warp on is crossing.gd's warp
# with warp_to's plan for record 0xd and scene 7 for the next scene to play
# first; its short ending is _ended. The music's calls -- turned down a
# vertical blank at a time, stopped and closed -- go to KFAudio.run, each on
# its blank. Not acted: the level's load (the port's warp loads it),
# player_state_reset (the warp's own), MoveImage.
# @port engine -- level_overlay_tick a frame at a time over the port's bytes
func _tick() -> void:
	var lv: int = player._level()
	var done := KFTalk.flags.size() > KFTicks.FLAG_DONE and int(KFTalk.flags[KFTicks.FLAG_DONE]) == 1
	if not lv in KFTicks.LEVELS and not done:
		return
	KFTalk.load_level(lv)
	var w := _bytes()
	KFTicks.overlay_tick(lv, w["m"], _rand_fn(), Callable(player.coll, "vec_angle"),
		func(_m: Dictionary) -> void: pass)
	var mem: Dictionary = w["m"]["mem"]
	var before: Dictionary = w["before"]
	var kept := 0                         # what changed of the bytes the port keeps
	for a in mem:
		if before.has(a) and int(before[a]) != int(mem[a]):
			kept += 1
	var records := KFObjTable.touched_since(int(w["mark"])).size()
	_bytes_back(w)
	if kept or records:
		KFInfo.note("tick: level %d's entry 1, %d bytes and %d records" % [lv, kept, records])
	var calls: Array = w["m"]["calls"]
	if calls.is_empty():
		return
	KFInfo.note("tick: level_overlay_tick's finale, %d calls" % calls.size())
	KFAudio.get_audio().run({"calls": calls})
	if str(calls[0][0]) == "warp_to":
		if KFUseItem.warps.is_empty():
			KFUseItem.load_from()
		var plan := KFUseItem.warp_plan(int(calls[0][1]), KFGame.block if not KFGame.block.is_empty()
			else [lv, lv, lv, lv, lv], int(player.pitch))
		var cr := get_node_or_null("../Crossing")
		if cr and not plan.is_empty():
			KFCrossing.scene_back = KFTicks.scene_of(KFLevelIn.rd(w["m"], KFTicks.CUT_RECORD, 4))
			for c in calls:              # after the scene, its bank and its music: 9 and 0xb
				if str(c[0]) == "object_trigger":
					plan["sound"] = [int(c[4]), int(c[5])]
					plan["block"][3] = int(c[4])
					plan["block"][4] = int(c[5])
			cr.warp(plan)
		return
	_ended(w["m"])


# actor_tick's call of the level's own entry 19 (KFDeaths.entry19) for a
# creature whose body is gone, before actors.gd _kill sends it by its
# category -- which the level may have changed -- over the bytes _bytes takes
# out of the port, and what it wrote put back: the flags, the pack, the
# creatures' categories and floors, the objects' locks, states, +0x3f, +0
# and type (level 15's two freed), equip_weapon acted. The word at
# $gp+0x1e4 -- level 25's 3 -- ends the game: crossing.gd runs its frames and
# its fade, and the shell END.EXE; level 15's sixteen frames of the
# dissolve played over (_play_frames). Not acted: the lighting and the
# status calls, the sound, the swing clock, and the bytes the port does not
# keep (+2, +5 and +0x10 of an object but over the dissolve's frames, +0x3c
# and +0x3e).
# @port engine -- the level's entry 19 over the port's bytes, before actors.gd _kill
func death(k: int) -> void:
	var lv: int = player._level()
	if not lv in KFDeaths.LEVELS:
		return
	KFTalk.load_level(lv)
	var w := _bytes()
	KFDeaths.entry19(lv, w["m"], k)
	var n := _bytes_back(w)
	_play_frames(w["m"])
	var calls: Array = w["m"]["calls"]
	_act(calls)
	if n or not calls.is_empty():
		KFInfo.note("death: level %d's entry 19, slot %d, %d bytes, %d calls" % [lv, k, n,
			calls.size()])
	_ended(w["m"])


# The frames the levels' code ran inline, kept by KFLevelIn.frame, queued
# for _process to play over: each a frame of the game's, the world held, the
# records as the code left them put back after the last.
# @port engine -- render_frame's frames inside the levels' own loops, played at the game's rate
func _play_frames(m: Dictionary) -> void:
	var frames: Array = m.get("frames", [])
	if frames.is_empty():
		return
	for k in frames[0]:
		var b := PackedByteArray()
		b.resize(KFLevelIn.OSTRIDE)
		for i in KFLevelIn.OSTRIDE:
			b[i] = KFObjTable.rd(KFLevelIn.O(int(k), i), 1)
		obj_final[int(k)] = b
	obj_frames.append_array(frames)
	if not KFGame.modal:
		KFGame.modal = true
		frames_hold = true


# @port helper -- an object's 0x44 bytes into the table at once
func _put_record(k: int, b: PackedByteArray) -> void:
	for i in b.size():
		KFObjTable.wr(KFLevelIn.O(k, i), 1, b[i])


# The levels' code that ends the game -- level 25's entry 19, the short
# ending in level_overlay_tick -- leaves game_exit 3 or 4 and the frames it
# ran of its own: crossing.gd plays them (the VSyncs, the fades, the scene
# str_play played, by cutscene_record) and the shell gets END.EXE.
# @port engine -- game_exit set: crossing.gd's last frames, then the shell
func _ended(m: Dictionary) -> void:
	var word := KFLevelIn.rd(m, KFDeaths.EXIT, 4)
	if word == 0:
		return
	var runs := []
	var vsyncs := 0
	var scene := -1
	for c in m["calls"]:
		if str(c[0]) == "fade_frames":
			runs.append([int(c[1]), int(c[2]), int(c[3]), int(c[4])])
		elif str(c[0]) == "vsync":
			vsyncs += 1
		elif str(c[0]) == "str_play":
			scene = KFTicks.scene_of(KFLevelIn.rd(m, KFTicks.CUT_RECORD, 4))
	var cr := get_node_or_null("../Crossing")
	if cr:
		cr.leave(word, vsyncs, runs, scene)
	else:
		KFGame.leave(get_tree(), word)


# What object_interpreter's first pass does before anything is drawn, after
# the level's record is applied, slot by slot as its loop goes: opcode 9
# hides what it names and turns itself off; a chest's lid and a big chest
# hide what they hold unless the record says they were opened, and a seal
# hides what it holds or, opened, turns itself off -- each arm's state 0.
# The rest wait for the frames _process runs.
# @port engine -- the arms' state 0 before the first frame is drawn, in slot order
func _first_frame() -> void:
	var dn := get_node_or_null("../Doors")
	if dn:
		dn.first_pass()
	for k in KFObjTable.COUNT:
		if KFObjTable.u8(k, 4) == 9:
			KFObjects.hide_named(k)
			if finds.has(k):
				finds[k][10] = 0xFF
			if held_locks.has(k):
				held_locks[k]["op"] = 0xFF
			continue
		if not rows.has(k):
			continue
		var r = rows[k]
		match int(r["op"]):
			6:
				lid_step(r, func(m: int, v: int) -> void: _mode(r, m, v))
			7:
				big_step(r, func(m: int, v: int) -> void: _mode(r, m, v),
					func() -> void: _chest_present(k))
			SEAL_OP:
				var t: Array = r["tail"]
				seal_step(r, _rec(int(t[2]) | int(t[3]) << 8), _rec(int(t[4]) | int(t[5]) << 8),
					player.coll)


# The game's rand, for the reader's 0xf2: actors.gd's, which is the game's
# generator, when there is one.
# @port helper -- a Callable for rand()
func _rand_fn() -> Callable:
	var act := get_node_or_null("../Actors")
	if act and act.has_method("_rand"):
		return Callable(act, "_rand")
	return func() -> int: return 0


# The object section of a level's stream (KFLevelState.decode), over what this
# file keeps: an emptied slot's thing gone (its type 0xff), a lock put back
# (0xfd) -- a lid opened is 0xfe -- a pedestal's lock and its key's place in
# the ring (0xf4), and a thing made since the level was built made again
# (0xf0..0xf3), as apply_table made it. A slot of a class this file does not
# keep is doors.gd's, or only the table's.
# @orig game:0x8005f520 apply_level_state+0xdc  status:transcribed -- whole: the object section over the chests, the things, the pedestals, the keys and 0xf5's +0x39 (the levers' rows); a class the port does not run lives in KFLevelState's table, as apply_table puts it, 46 of 46 streams in tools/levelstate.py
func take_stream(d: Dictionary) -> void:
	if d.is_empty():
		return
	var made: Dictionary = d.get("made", {})
	var ops: Array = d["slots"]
	for s in ops.size():
		var row: Array = ops[s]
		var op := int(row[0])
		if op == 0xFF:
			if rows.has(s):
				rows[s]["type"] = GONE
			elif finds.has(s):
				finds[s][2] = 0xFF
				_free_find(s)
		elif op == 0xFD:
			if rows.has(s):
				rows[s]["lock"] = int(row[1])
			elif lever_rows.has(s) or trap_rows.has(s):
				held_locks[s]["lock"] = int(row[1])
		elif op == 0xF5:
			if lever_rows.has(s):
				held_locks[s]["b39"] = int(row[1])
		elif op == 0xF4:
			for pd in pedestals:
				if int(pd["slot"]) == s:
					pd["lock"] = int(row[1])
					pd["ring"] = int(row[2])
		elif KFLevelState.KINDS.has(op):
			_made(s, made[s] if made.has(s) else KFLevelState.made(row, _rand_fn()))


# A thing the stream makes, in slot `s` (KFLevelState.made): its model off the
# template a drop or a key is copied from; at rest (+8 0x63) and free to take
# (+0x38 0xff), but for a key, whose +0x38 is the stream's and whose place
# object_use_state gives it. +0 is the layer select_cell_layer finds -- 2 the
# upper, 1 the lower -- and a key's 0, init_object_record's. +0x3a is the
# stream's own for opcode 0xf2 (t["rest"], the count or gold amount the reader
# makes), and 0 for the others, as init_object_record leaves it.
# @orig game:0x8005f5fc apply_level_state+0x1b8  status:transcribed -- the made thing's place, +8, the layer, +0x38 and +0x3a from the stream's t["rest"], as the reader writes them; tools/levelstate.py apply_table holds the table fields to the game's own (46 of 46 streams)
func _made(s: int, t: Dictionary) -> void:
	if rows.has(s):
		var old = rows[s].get("node")
		if old:
			(old as Node).queue_free()
		slots.erase(s)
	var typ := int(t["type"])
	var tp: Dictionary = templates.get(typ, key_templates.get(typ, {}))
	var tr: Dictionary = tp.get("row", {})
	var pos: Vector3i = t.get("pos", Vector3i.ZERO)
	var b0 := 0
	if t.has("pos"):
		b0 = 1
		var cx := pos.x >> 11
		var cz := pos.z >> 11
		var c: KFCollision = player.coll
		if cx >= 0 and cx < KFCollision.W and cz >= 0 and cz < KFCollision.W \
				and c._layer((cz * KFCollision.W + cx) * 6, pos.y) != 0:
			b0 = 2
	var r := {"slot": s, "cls": 0x40, "type": typ, "kind": int(tr.get("kind", 0)),
		"count": 0, "reach": int(tr.get("reach", 0)), "top": int(tr.get("top", 0)),
		"c": int(tr.get("c", 0)), "e": int(tr.get("e", 0)), "lock": int(t["lock"]),
		"b0": b0, "b1": 0x80, "inside": int(t["rest"]), "op": int(t["kind"]), "state": int(t["state"]),
		"vel": 0, "rest": 0, "angles": t["angles"], "skin": {}, "model": 0,
		"link": 0, "pos": pos, "node": null,
		# spawn_thing doubles a thing whose row has 0x10 at +3, and the
		# template's node has that in it; the reader's scale is init_object_record's
		"size": 0.5 if int(tr.get("flags", 0)) & 0x10 else 1.0}
	var tn = tp.get("node")
	if tn:
		var nd := (tn as Node3D).duplicate() as Node3D
		nd.name = "k%03d" % s
		(tn as Node3D).get_parent().add_child(nd)
		r["node"] = nd
	KFLevelIn.init_record({"mem": {}, "objtable": true}, s)
	rows[s] = KFObjRec.wrap(s, r)
	slots.append(s)
	slots.sort()
	KFInfo.note("save: type %d made again in slot %d" % [typ, s])


# What the chests, the things and the pedestals are as the level is left, into
# its table: a thing taken is an empty slot, and so is an object the level's
# code freed (a shrine's); the rest their type, kind, place, yaw and lock --
# and +0x3a for kind 0x62, the stream's own count (inside) -- and
# a pedestal its lock and its key's place; then the table is final, and
# KFLevelState writes it into the level's stream when the level is next asked
# for (level_state_write, which object_trigger and player_controller call as
# the level is left).
# @port engine -- the level left: the map's bits, and the port's objects into the writer's table
func _exit_tree() -> void:
	if player == null or made_epoch != KFLevelState.epoch:
		return
	KFMap.leave()                          # map_mark_seen and the walked cells zeroed, before the level's table
	_into_table()


# The level as it stands into its table, for KFLevelState to write into its
# stream when it is next asked for -- as the level is left, and at the save
# point, where level_state_write is called for the level the player stays on.
# @port engine -- the port's objects into the writer's table
func _into_table() -> void:
	var lv := level
	var table: Array = KFLevelState.tables.get(lv, [])
	if table.is_empty():
		return
	for k in finds:
		if int(finds[k][2]) == 0xFF and not rows.has(k) and k < table.size():
			table[k] = null                # freed by the level's code: a shrine's
	for k in rows:
		var r = rows[k]
		var typ := int(r["type"])
		if typ == GONE:
			table[k] = null
			continue
		var e = table[k]
		var old: Array = e if e != null else [GONE, 0x40, 0, 0, 0, 0, 0, FREE, 0, 0]
		var op := int(KFObjRec.val(r, "op", old[2]))
		var p: Vector3i = r["pos"]
		table[k] = [typ, int(classes[typ]) if typ < classes.size() else int(old[1]), op,
			p.x, p.y, p.z, int(r["angles"][1]) & 0xFFFF, int(r["lock"]), int(KFObjRec.val(r, "ring", old[8])),
			int(r["inside"]) if op == 0x62 else int(old[9])]
	for pd in pedestals:
		var e = table[int(pd["slot"])]
		if e != null:
			e[7] = int(pd["lock"])
			e[8] = int(pd["ring"])
	for k in levers + traps:
		var e = table[k]
		if e != null:
			e[7] = int(held_locks[k]["lock"])
			e[8] = int(held_locks[k]["b39"])
	KFLevelState.left[lv] = true


# USE, as player.gd's sub_800305d8 (use_and_menu) hands it on: object_interact
# from the first slot -- unless one of the port's frames of a call the game
# makes whole is still running (a light the levels' code asked for, the save
# screen, a choice, a service, a conversation, a page, a fountain, a gift),
# inside which the game reads no USE of its own; nor while the port follows
# the emulator or the world is held.
# @port engine -- object_interact's call, to _interact
func use() -> void:
	if KFGame.follow or KFGame.modal or not light.is_empty():
		return
	if (not loaded and reading == null) or after_save >= 0 or not choosing.is_empty() \
			or after_service or not talking.is_empty() or reading != null \
			or not fountain.is_empty() or not give.is_empty() or not gifts.is_empty() \
			or talk_held >= 0 or talk_ending:
		return
	_interact(0)


# @port engine -- the arms at 15 a second, and object_give's own frames while it runs
func _process(dt: float) -> void:
	if KFGame.follow:                  # the game's own objects: nothing runs here
		for k in traps:
			_draw_trap(k, held_locks[k])
		for k in levers:
			_draw_lever(k)
		_draw()
		return
	# an object the levels' code takes away over frames of its own (a
	# scene's, level 9's bridge, level 15's dissolve): each frame's record as
	# it stood, at the game's 15 a second with the world held, then the record
	# as the code left it
	if not obj_frames.is_empty():
		acc = minf(acc + dt, 0.25)
		while acc >= 1.0 / TICK_HZ and not obj_frames.is_empty():
			acc -= 1.0 / TICK_HZ
			var fr: Dictionary = obj_frames.pop_front()
			for k in fr:
				_put_record(int(k), fr[k])
		if obj_frames.is_empty():
			for k in obj_final:
				_put_record(int(k), obj_final[k])
			obj_final = {}
			if frames_hold:
				frames_hold = false
				KFGame.modal = false
		return
	# a light the levels' code asked for plays before anything goes on, as
	# sub_8005d948's frames do inside the call that asks for it
	if not light.is_empty():
		acc = minf(acc + dt, 0.25)
		while acc >= 1.0 / TICK_HZ and not light.is_empty():
			acc -= 1.0 / TICK_HZ
			player.flash_frame(light.pop_front())
		if light.is_empty() and light_holds:
			light_holds = false
			KFGame.modal = false
		return
	# the talker's animation (actors.gd play_talk), then the line it held
	# back, or the call's end
	if talk_held >= 0 or talk_ending:
		var an = get_node_or_null("../Actors")
		if an != null and an.has_method("talk_playing") and an.talk_playing():
			return
		if talk_held >= 0:
			var e := talk_held
			talk_held = -1
			_talk_line(e)
		else:
			talk_ending = false
			_talk_release()
		return
	# a level with nothing to open -- 25 and 27 -- still has its frame: the
	# triggers, the level's code (_tick), USE on a creature
	if not loaded and reading == null:
		return
	if after_save >= 0:
		# the save screen the save point opened, until it closes; then the walk
		# goes on from the next slot (0x8005ea0c), the speeds as they were
		var sm = get_node_or_null("../UI/Menu")
		if sm != null and str(sm.state) != "":
			return
		var from := after_save
		after_save = -1
		KFGame.modal = false
		_interact(from, true)
		return
	if not choosing.is_empty():
		# smith_choose, which a hook asked for mid-call, until it answers
		var sm = get_node_or_null("../UI/Menu")
		if sm != null and str(sm.state) != "":
			return
		_choose_back(int(sm.smith_answer) if sm != null else -1)
		_talk_next()
		return
	if after_service:
		# the shop, the inn or the sage the conversation's end opened, until
		# it closes -- and the sage's page, until that closes
		var menu = get_node_or_null("../UI/Menu")
		if menu != null and str(menu.state) != "":
			return
		var doc = get_node_or_null("../UI/Document")
		if menu != null and int(menu.sage_answer) >= 0 and doc != null:
			_sage_page(doc, int(menu.sage_answer))
			menu.sage_answer = -1
			return
		if doc != null and doc.is_open():
			return
		after_service = false
		if _talk_end_anim():               # the service first, then the end animation
			talk_ending = true
			return
		_talk_release()
		return
	if not talking.is_empty() and give.is_empty():
		var doc = get_node_or_null("../UI/Document")
		if doc == null or not doc.is_open():
			if doc != null:
				_page_shut(doc)
			KFTalk.closed(talking, not KFPad.binding.is_empty()
				and int(player.buttons_now) & int(KFPad.binding[KFPad.USE]) != 0)     # 0x8005c608
			_talk_next()
		return
	if reading != null:
		if not reading.is_open():
			_page_shut(reading)
			reading = null
			KFGame.modal = false
			if resume >= 0:                # object_interact's (0x8005e818): the walk on, the speeds as they were
				_interact(resume, true)
			else:                          # use_item's, which resumes nothing
				player.clear_movement()
		return
	if not fountain.is_empty():
		acc = minf(acc + dt, 0.25)
		while acc >= 1.0 / TICK_HZ and not fountain.is_empty():
			acc -= 1.0 / TICK_HZ
			_fountain_tick()
			table_sync()
		_draw()
		return
	if not give.is_empty():
		# object_give reads the pad itself: a press is a word that is not 0
		# after one that was
		if KFPad.prev == 0 and KFPad.now != 0 and press == 0:
			press = KFPad.now
		acc = minf(acc + dt, 0.25)
		while acc >= 1.0 / TICK_HZ and not give.is_empty():
			acc -= 1.0 / TICK_HZ
			var p := press
			press = 0
			if not give_step(give, p & KFPad.binding[KFPad.USE] if not KFPad.binding.is_empty() else 0, p != 0):
				_give_done()
			table_sync()
		_draw()
		return
	if not gifts.is_empty() and not KFGame.modal:
		_gift(int(gifts.pop_front()))
		return
	# the arms and the level's code run in the frame (objects_frame and
	# level_frame, which player.gd's tick calls in game_main's order)
	_draw()


# load_entry's word on what shut the page (0x80044300): USE put into the
# player's buttons, or taken out of them, by the press the wait between the
# fades met. A press that cuts a fade short leaves them as they were -- with
# USE in them, that opened the page -- so a line hurried through like that is
# one answered with USE. Until 2026-12-25 the port took any press, one in the
# fade out among them, and told nobody but the conversation.
# @orig game:0x80044300 load_entry+0x12c  status:verified -- through the whole loop's frames with pages and talks in them, tools/worldframe.py; framecheck.gd
func _page_shut(doc) -> void:
	if int(doc.closed_by) == 0 or KFPad.binding.is_empty():
		return
	var use := int(KFPad.binding[KFPad.USE])
	if int(doc.closed_by) & use:
		player.buttons_now = int(player.buttons_now) | use
	else:
		player.buttons_now = int(player.buttons_now) & ~use


# Whether loot.gd holds the world -- an object's own frames, a light, the
# talker's animation, a talk, a page, the save screen, a service, a
# fountain, a gift: frames the game runs inside one call, where game_main's
# loop does not turn, so neither the arms nor the level's code run.
# @port engine -- the states _process acts out frame by frame
func _holding() -> bool:
	return (not loaded and reading == null) or _inside()


# @port engine -- _holding's states themselves, a level with nothing to open aside
func _inside() -> bool:
	return not obj_frames.is_empty() or not light.is_empty() or talk_held >= 0 or talk_ending \
		or after_save >= 0 or not choosing.is_empty() \
		or after_service or not talking.is_empty() or reading != null or not fountain.is_empty() \
		or not give.is_empty() or not gifts.is_empty()


# object_interpreter's place in game_main's frame (player.gd _tick calls it,
# before player_controller): every object's arm in slot order
# (KFInterpret.walk), and the levers and the traps drawn as it left them.
# @port engine -- the objects' frame, as player.gd's frame asks
func objects_frame() -> void:
	if KFGame.follow or KFGame.modal or _holding():
		return
	if interp == null:
		interp = KFInterpret.new(self)
	interp.walk()
	for k in levers:
		_draw_lever(k)
	for k in traps:
		_draw_trap(k, held_locks[k])


# The arm of an object kept as a row -- a view of its record -- by its
# opcode: the chests, the things that fall, the seals, what they lift and
# Orladin's pedestals. The rest of the rows have none.
# @port engine -- the arms of loot.gd's rows, each with what it asks of the world
func row_arm(k: int) -> void:
	var r = rows[k]
	var op := int(r["op"])
	if op == 6:
		lid_step(r, func(m: int, v: int) -> void: _mode(r, m, v),
			func(chest) -> void: _chest_shot(chest))
	elif op == 7:
		big_step(r, func(m: int, v: int) -> void: _mode(r, m, v),
			func() -> void: _chest_present(k))
	elif op >= 0x60 and op <= 0x62 and int(r["state"]) != 0x63:
		var p: Vector3i = r["pos"]
		var t := int(r["type"])
		var f: Array = player.coll.surface_of(p.x, p.y, p.z, KFObjTable.type_u16(t, 4),
			KFObjTable.type_u16(t, 8))
		fall_step(r, int(f[0]), int(f[1]), func(pt: Vector3i) -> void:
			var fx := get_node_or_null("../Effects")
			if fx != null and fx.has_method("fall_splash"):
				fx.fall_splash([pt.x, pt.y, pt.z]))
	elif op == SEAL_OP:
		var t: Array = r["tail"]
		seal_step(r, _rec(int(t[2]) | int(t[3]) << 8), _rec(int(t[4]) | int(t[5]) << 8),
			player.coll)
	elif op == BOB_OP:
		bob_step(r, player.coll)
	elif op == ORLADIN_OP:
		var ring := int(r["ring"])
		var key = rows.get(GOLD_RING + ring) if ring < 10 else null
		# the gate is asked of only once a key is there
		var gate = _gate_of(int(r["tail"][3])) if key != null else {"lock": 0}
		if orladin_step(r, key, gate, player.coll):
			KFInfo.note("pedestal: Orladin's key on slot %d, and the lock of slot %d is %d" % [
				k, int(r["tail"][3]), int(gate["lock"])])


# level_overlay_tick's place in game_main's frame, after effect_driver
# (player.gd _tick calls it): the level's own code (_tick), what the objects
# asked to hear, and the table brought up to date from the rows kept apart.
# A warp a trap began this frame (KFGame.modal set mid-frame) lets it run as
# it did when it closed loot.gd's own frame.
# @port engine -- level_overlay_tick and the frame's end loot.gd keeps, as player.gd's frame asks
func level_frame() -> void:
	if KFGame.follow or _holding():
		return
	_tick()
	_heard()
	table_sync()


# The seals' and the pedestals' sounds this frame, where each stands.
# @port engine -- heard handed to KFAudio
func _heard() -> void:
	for h in heard:
		var r = rows.get(int(h[0]))           # a KFObjRec, which has no is_empty
		if r == null:
			continue
		var p: Vector3i = r["pos"] if r.has("pos") else Vector3i(int(KFObjRec.val(r, "x", 0)), int(KFObjRec.val(r, "y", 0)), int(KFObjRec.val(r, "z", 0)))
		var au := KFAudio.get_audio()
		au.object([p.x, p.y, p.z], au.tone_of(int(KFObjRec.val(r, "type", -1))) if int(h[1]) < 0 else int(h[1]))
	heard.clear()


# spawn_gold (0x80046294) and spawn_thing (0x800460bc), for a drop tools/ai.py's way --
# ai.gd's drops: an object in the next slot from 350, the type's model copied
# from its template, +0x38 0xff so it can be taken as it falls, and the fall
# its type row's +1 picks; the gold falls by 0x62 from a velocity of -0x78.
# @port engine -- the slot, the record (drop_record) and the node of a thing dropped
func spawn(d: Dictionary) -> void:
	var typ := int(d["type"])
	if not templates.has(typ):
		return
	var t: Dictionary = templates[typ]["row"]
	var ring := int(d.get("ring", 0x15E))
	var made := free_slot(ring, int(counters[ring]))
	if made < 0:
		return
	var count := int(counters[ring])    # the thing's is the count before it goes up
	counters[ring] = (count + 1) & 0xFFFF
	if rows.has(made):                  # a thing taken, or the oldest: gone now
		var old = rows[made].get("node")
		if old:
			(old as Node).queue_free()
		slots.erase(made)
	var r := {"slot": made, "cls": 0x40, "type": typ, "kind": int(t["kind"]),
		"count": count,
		"reach": int(t["reach"]), "top": int(t["top"]), "c": int(t["c"]),
		"e": int(t["e"]), "lock": FREE, "b0": 2, "b1": 0x80,
		"inside": int(d["amount"]), "op": int(t["op"]), "state": 0,
		"vel": -0x78 if typ == 0x95 else 0, "rest": int(t["rest"]) if int(t["op"]) == 0x62 else 0,
		"angles": [0, int(d["yaw"]), 0], "skin": {}, "model": 0,
		"pos": Vector3i(int(d["pos"][0]), int(d["pos"][1]), int(d["pos"][2]))}
	var tn: Node3D = templates[typ]["node"]
	if tn:
		var nd := tn.duplicate() as Node3D
		nd.name = "k%03d" % made
		tn.get_parent().add_child(nd)
		r["node"] = nd
	else:
		r["node"] = null
	rows[made] = KFObjRec.wrap(made, r)
	# and the record as the game writes it, whatever the row put there
	drop_record(made, typ, int(d["amount"]), r["pos"], int(d["yaw"]), count)
	slots.append(made)
	slots.sort()
	KFInfo.note("drop: type %d%s in slot %d" % [typ,
		(" (%d gold)" % int(d["amount"])) if typ == 0x95 else "", made])


# What spawn_gold (type 0x95) and spawn_thing write into the record of slot
# k: init_object_record's, the count its ring stood at in +0x3c -- a
# halfword -- the type, the place and the yaw, +0x38 0xff, the gold's amount
# in +0x3a; twice the scale for a type whose row has 0x10 at +3; and the fall,
# object_start_op's opcode and state 0: gold 0x62 from a velocity of -0x78,
# a thing's by its row's +1 -- 0x10, 0x13 and 0x16 0x60, 0x17 0x61, 0x11,
# 0x12, 0x14, 0x15, 0x18, 0x19 and 0x20 0x62, which comes to rest at 0x400
# or, for five types, 0 -- with none for the rest. Its +0 is 0 until the
# fall's arm lays the floor it is over there. Until 2026-12-25 the port had
# 2 there, left the scale to the model and the count one too high.
# @orig game:0x80046294 spawn_gold  status:verified -- tools/routines.py drop_cases, 300 of 300 runs of the game's own over a strewn record, amount, place, height, count and rolls: all 0x44 bytes of the record, find_free_slot stood in for; the self-test this to it, the place worked out as ai.gd drops does
# @orig game:0x800460bc spawn_thing  status:verified -- the same check's other 300 of 300, both rings and every kind of type row
# @orig game:0x80046014 object_start_op  status:verified -- through the two: the opcode and the state 0, asked only of a record whose +4 is 0xff, as init_object_record leaves it
static func drop_record(k: int, typ: int, amount: int, pos: Vector3i, yaw: int, count: int) -> void:
	var gold := typ == GOLD_TYPE
	KFObjTable.put(k, 0x3C, 2, count)
	KFObjTable.put(k, 6, 2, typ if gold else typ & 0xFF)
	for w in [[0, 1, 0], [1, 1, 0x80], [2, 1, 0], [4, 1, 0xFF], [5, 1, 0xFF], [0xA, 2, 0], [0xE, 2, 0],
			[0x10, 2, 0], [0x24, 2, 0], [0x28, 2, 0]]:
		KFObjTable.put(k, int(w[0]), int(w[1]), int(w[2]))
	var row := 24 * typ
	var twice: bool = not gold and int(KFObjTable.types[row + 3]) & 0x10 != 0
	for o in [0x2C, 0x2E, 0x30]:
		KFObjTable.put(k, int(o), 2, 0x2000 if twice else 0x1000)
	KFObjTable.put(k, 0x14, 4, pos.x)
	KFObjTable.put(k, 0x18, 4, pos.y)
	KFObjTable.put(k, 0x1C, 4, pos.z)
	KFObjTable.put(k, 0x26, 2, yaw)
	KFObjTable.put(k, 0x38, 1, 0xFF)
	var op := 0x62
	if gold:
		KFObjTable.put(k, 0x3A, 2, amount)
	else:
		op = int(FALLS.get(int(KFObjTable.types[row + 1]), 0xFF))
		if op == 0x62:
			KFObjTable.put(k, 0x2A, 2, 0 if typ in LIE_FLAT else 0x400)
	if op != 0xFF:
		KFObjTable.put(k, 4, 1, op)
		KFObjTable.put(k, 8, 2, 0)
	KFObjTable.put(k, 0x3E, 2, -0x78 if gold else 0)


# spawn_thing's switch on the type row's +1 (0x80012054), and the types 0x62
# lays flat
const FALLS := {0x10: 0x60, 0x13: 0x60, 0x16: 0x60, 0x17: 0x61, 0x11: 0x62, 0x12: 0x62, 0x14: 0x62,
	0x15: 0x62, 0x18: 0x62, 0x19: 0x62, 0x20: 0x62}
const LIE_FLAT := [0x5C, 0x86, 0x88, 0x8D, 0x8F]


# find_free_slot (0x80046034): of the ten slots from `start`, the first whose
# type is 0xff -- never used, or taken -- else the oldest by the count at its
# +0x3c, a halfword as spawn writes it, `count` minus it, mod 0x10000; a
# count of -1 never takes the oldest. -1 when every one is as new as now.
# @orig game:0x80046034 find_free_slot  status:verified -- the ten slots its callers ask: tools/routines.py free_slot_cases, every one of ten slots of the 400 calls of the game's own (the counter -1 among them, the counts past a byte); the self-test. Its +0x3c was the row's one byte before 2026-12-25, which after 256 drops in a ring could take a newer slot for the oldest
func free_slot(start: int, count: int) -> int:
	var oldest := -1
	var age := 0
	for i in 10:
		var k := start + i
		if not rows.has(k) or int(rows[k]["type"]) == GONE:
			return k
		if count == -1:
			continue
		var dv := count - KFObjTable.u16(k, 0x3C)
		if dv < 0:
			dv += 0x10000
		if age < dv:
			age = dv
			oldest = k
	return oldest


# Opcodes 0x60, 0x61 and 0x62 (0x8004b228, 0x8004b300, 0x8004b388): a thing
# made where a creature died, falling to `floor` -- collide_surface under it.
#   0x60  y += velocity, velocity += 0x14; at the floor a velocity of 0x10 for
#         the X angle, += 0x10 a frame, to 0x400: lying flat
#   0x61  y += 0x14 and the yaw += 0x100 a frame, to the floor
#   0x62  y += velocity, the X angle 0xa0 one way or the other, velocity +=
#         0x1e; at the floor under 0x50 it lies, else it bounces with half the
#         velocity and the turn reversed; lying, its X angle goes to the rest
#         by 0xa0 a frame (0x80015f18)
# State 0x63 is at rest. Where an arm asks for the floor -- with the type's
# radius and height, collide_surface -- it puts the layer it is on into +0
# (`layer`, 2 the upper, 1 the lower; -1 leaves it, as tools/chests.py's
# cases do). Three things lying in the snapshots rest with the velocity
# tools/chests.py gives, and the game's own arms hold this, byte for byte.
# @orig game:0x8004b228 object_interpreter+0x4218  status:verified -- opcode 0x60; the game's own arm over level 0's things, every byte of the record through the object table (tools/against.py, 200 of 200)
# @orig game:0x8004b300 object_interpreter+0x42f0  status:verified -- opcode 0x61; the same, 200 of 200
# @orig game:0x8004b388 object_interpreter+0x4378  status:verified -- opcode 0x62; the game's own arm over level 0's things, every byte of the record through the object table, and its call of sub_80056268 every falling frame (tools/against.py, 200 of 200); the water check and the splash itself are effects.gd _splash_one_at, held through stone and wind cutter
static func fall_step(o, floor_y: int, layer := -1, splash: Callable = Callable()) -> void:
	var op := int(o["op"])
	var st := int(o["state"])
	var p: Vector3i = o["pos"]
	var ang: Array = o["angles"]
	# where the arm asks for the floor (opcodes 0x60's and 0x61's state 0,
	# 0x62's under 2) it puts the layer it stands on into +0
	if layer >= 0 and ((op == 0x60 and st == 0) or (op == 0x61 and st == 0) or (op == 0x62 and st < 2)):
		o["b0"] = layer
	if op == 0x60:
		if st == 0:
			p.y += int(o["vel"])
			o["vel"] = KFWeapon.s16(int(o["vel"]) + 0x14)
			if p.y >= floor_y:
				p.y = floor_y
				o["vel"] = 0x10
				o["state"] = 1
		elif st == 1:
			ang[0] = (int(ang[0]) + int(o["vel"])) & 0xFFFF
			o["vel"] = KFWeapon.s16(int(o["vel"]) + 0x10)
			if KFWeapon.s16(int(ang[0])) >= 0x400:
				ang[0] = 0x400
				o["state"] = 0x63
	elif op == 0x61:
		if st == 0:
			p.y += 0x14
			ang[1] = (int(ang[1]) + 0x100) & 0xFFF
			if p.y >= floor_y:
				p.y = floor_y
				o["state"] = 0x63
	elif op == 0x62:
		if st < 2:
			p.y += int(o["vel"])
			if splash.is_valid():
				splash.call(Vector3i(p.x, p.y, p.z))
			ang[0] = (int(ang[0]) + (0xA0 if st == 0 else -0xA0)) & 0xFFF
			var v := KFWeapon.s16(int(o["vel"]) + 0x1E)
			o["vel"] = v
			if v >= 0 and p.y >= floor_y:
				if v < 0x50:
					p.y = floor_y
					o["state"] = 2
				else:
					o["vel"] = -(v >> 1)
					o["state"] = 1 if st == 0 else 0
		elif st == 2:
			ang[0] = KFCreatureAI.angle_approach(int(ang[0]), int(o["rest"]), 0xA0) & 0xFFFF
			if KFWeapon.s16(int(ang[0])) == KFWeapon.s16(int(o["rest"])):
				o["state"] = 0x63
	o["angles"] = ang
	o["pos"] = p


# sub_80046dcc: a shot from `from` at the player -- `target` where they
# stand, aimed at 0x640 above it -- held to the way the object faces
# (`o_angles`, its +0x24 and +0x26): the yaw drawn back toward the object's by
# how far it would turn, over `limit` (angle_lerp by the turn << 12 / limit,
# at most all the way); the pitch drawn toward the object's X angle by the
# turn itself, unless `pitch` is given (not -1); the direction times `speed`
# (vec_scale). With `n` over 1 it aims n - 1 times more, at where the player
# will be when the shot gets there: their place plus `step` (0x801b2600)
# times the frames it takes, the distance over the speed. [the velocity's
# three halfwords, the yaw it returns].
# @orig game:0x80046dcc sub_80046dcc  status:verified -- 300 of 300: the game's own, its velocity and its answer, over random aims, speeds, limits, pitches and counts (tools/against.py); the self-test
static func object_aim(c: KFCollision, o_angles: Array, target: Vector3i, step: Vector3i,
		speed: int, from: Vector3i, pitch: int, limit: int, n: int) -> Array:
	var t := target
	var vel := [0, 0, 0]
	var yaw := 0
	while true:
		var dx := t.x - from.x
		var dy := t.y - (from.y + 0x640)
		var dz := t.z - from.z
		var aim_yaw := c.vec_angle(dx, dz)
		var flat := c.isqrt(((dx >> 3) * (dx >> 3) + (dz >> 3) * (dz >> 3)) & 0xFFFFFFFF) << 3
		var aim_pitch := (-c.vec_angle(dy, flat)) & 0xFFF
		var oy := KFWeapon.s16(int(o_angles[1]))
		var turn := (aim_yaw - oy) & 0xFFF
		if turn >= 0x800:
			turn = 0x1000 - turn
		var k := mini(KFWeapon._trunc(turn << 12, KFWeapon.s16(limit)), 0x1000)
		yaw = KFWeapon.s16(KFCreatureAI.angle_lerp(aim_yaw, oy, k))
		var pt := KFWeapon.s16(pitch)
		if pt == -1:
			var ox := KFWeapon.s16(int(o_angles[0]))
			var tp := (aim_pitch - ox) & 0xFFF
			if tp >= 0x800:
				tp = 0x1000 - tp
			pt = KFWeapon.s16(KFCreatureAI.angle_lerp(aim_pitch, ox, tp))
		var d := c.direction_from_angles(pt, yaw)
		for i in 3:
			vel[i] = KFWeapon.s16((int(d[i]) * KFWeapon.s16(speed)) >> 12)
		n -= 1
		if n == 0:
			break
		var ex := from.x - t.x
		var ey := from.y - t.y
		var ez := from.z - t.z
		var far := c.isqrt(((ex >> 3) * (ex >> 3) + (ey >> 3) * (ey >> 3) + (ez >> 3) * (ez >> 3))
			& 0xFFFFFFFF) << 3
		var f := KFWeapon._trunc(far, speed)
		t = KFCreatureAI.vec_madd_s16(target, step, f)
	return [vel, yaw]


# A trapped chest's shot, opcode 6's arm at 0x80048820: from 0xa0 in front of
# the chest -- along its yaw less a quarter turn -- and 0x140 up, aimed at the
# player once (object_aim: the speed 0x190, the chest's angles, the yaw within
# 0x400 of the chest's), for effect_spawn(0xa, 0x83, 0x23, the point, the
# velocity, the chest's +0x24). [the point, the velocity, the chest's angles].
# @orig game:0x80048820 object_interpreter+0x1810  status:verified -- 300 of 300 through the lid's arm, the game's own (tools/against.py); the point's fourth word and the velocity's fourth halfword are the stack's in the game, 0 here
static func chest_shot(c: KFCollision, d, player: Vector3i, step: Vector3i) -> Array:
	var p: Vector3i = d["pos"]
	var a: Array = d["angles"]
	var yaw := KFWeapon.s16(int(a[1])) - 0x400
	var pt := Vector3i(p.x + ((-(c.game_cos(yaw) * 160)) >> 12), p.y + 0x140,
		p.z - ((-(c.game_sin(yaw) * 160)) >> 12))
	var aim: Array = object_aim(c, a, player, step, 0x190, pt, -1, 0x400, 1)
	return [pt, aim[0], a]


# The shot effect_spawn makes: the point, the velocity and the angles as the
# bytes its pointers name.
# @port engine -- chest_shot into the effects
func _chest_shot(d) -> void:
	var fx := get_node_or_null("../Effects")
	if fx == null:
		return
	var s: Array = chest_shot(player.coll, d, Vector3i(player.gx, player.gy, player.gz), player.step)
	var pt := PackedByteArray()
	pt.resize(16)
	pt.encode_s32(0, (s[0] as Vector3i).x)
	pt.encode_s32(4, (s[0] as Vector3i).y)
	pt.encode_s32(8, (s[0] as Vector3i).z)
	var vel := PackedByteArray()
	vel.resize(8)
	var ang := PackedByteArray()
	ang.resize(8)
	for i in 3:
		vel.encode_s16(2 * i, int(s[1][i]))
		ang.encode_u16(2 * i, int(s[2][i]) & 0xFFFF)
	ang.encode_u16(6, int(d["rest"]) & 0xFFFF if (d is KFObjRec) else 0)
	fx.call("spawn", 0xA, 0x83, 0x23, pt, [vel, ang])


# @port helper -- object_mode on the thing a chest's +0x3a names
func _mode(chest, mode: int, value: int) -> void:
	var r = rows.get(int(chest["inside"]))
	if r != null:
		thing_mode(r, mode, value)


# object_mode (0x80044900) on a row: a view of KFObjTable's record goes
# straight through the verified objects.gd mode, which holds all four modes
# for every class over the record's bytes (+0x3c for 0x09 and 0x15, +0x3e
# for 0x0d, 0x14 and 0x53, +0x3a..+0x3c angles and +0x40 height for 0x40).
# Mode 4 is the big chest's own touch: +0xe += value (it feeds that to
# draw_model_plain's light). A scratch row the port has no record for keeps
# the same modes on its own fields; it has no tail, so its angles stay.
# @port helper -- object_mode over a loot row, through objects.gd mode
static func thing_mode(r, mode: int, value: int) -> void:
	if mode == 4:
		r["bias"] = (int(KFObjRec.val(r, "bias", 0)) + value) & 0xFFFF
		return
	if r is KFObjRec:
		KFObjects.mode({"mem": {}, "calls": [], "objtable": true}, r.k, mode, value)
		return
	match mode:
		0:
			r["b0"] = 0
			r["lock"] = 0
			if int(r["type"]) == GOLD_TYPE or not r.has("tail"):
				return
			var t: Array = r["tail"]
			for i in 3:
				if int(t[2 + i]) != 0xFF:
					KFObjRec.set_angle(r, i, (int(t[2 + i]) << 6) & 0xFFFF)
			if int(t[1]) == 0:
				r["op"] = BOB_OP
				r["base"] = (r["pos"] as Vector3i).y
		1:
			r["b0"] = value
		2:
			r["lock"] = FREE
		3:
			r["bias"] = value                 # +0xe, the draw's depth bias (.L22)


# A record a seal names, or one to write into when it names nothing the port
# keeps (a thing with no model).
# @port helper -- the row in `slot`, or a scratch one
func _rec(slot: int):
	if rows.has(slot):
		return rows[slot]
	return {"slot": slot, "type": GONE, "b0": 0, "lock": 0, "op": 0xFF, "pos": Vector3i.ZERO,
		"angles": [0, 0, 0], "base": -1, "b2": 0, "b5": 0xFF, "fade": 0}


# +2's low three bits 5 -- semi-transparent, rate 1 -- and +5 0x32, the
# lighting class render_walk blends the model's towards by +0x10.
# @port helper -- the fade's two bytes, as the seal and the pedestal set them
static func _fade(r) -> void:
	r["b2"] = (int(r["b2"]) & 0xF8) | FADE_BITS
	r["b5"] = FADE_LIGHT


# One frame of opcode 0x17's arm on a seal `s` (its +8 state, +0x38 lock,
# +0x40 count), the thing `a` its +0x3a names and the key `b` its +0x3c
# names. State 0: opened on an earlier visit (0xfe), the seal is off and
# drawn no more; else the thing taken away (object_mode 0) and state 1, which
# waits for use_item's 0xfe; then the thing put back, the key 0x7530 higher,
# never to be taken (+0x38 0), and for 0x28 frames brought from 0x200 above
# the seal down into it, turning 0x100 a frame (a sound at the end); 0x15
# frames; both fade (+2, +5, the seal's +0x10 from 0x400 by 0xc0 to 0x1000)
# and the key goes, the seal unseen; the thing lifts 0x30 a frame for 0x1f
# frames, takes opcode 0x10 with its height at +0x40, and is free to take.
# tools/seals.py seal_step.
# @orig game:0x8004847c object_interpreter+0x146c  status:verified -- 7600 of 7600 frames of the game's own arm over levels 14, 16 and 17, every seal opened in play and before, every field of the seal, the thing and the key (tools/seals.py); its object_sound at the key's arrival (heard); not the fade drawn (+2, +5, +0x10); the thing's +0xe through the objects' frames (tools/objectframe.py), the key's through worldframe.py --only item
static func seal_step(s, a, b, c: KFCollision) -> void:
	var st := int(s["state"])
	if st == 0:
		if int(s["lock"]) == OPENED:
			s["op"] = 0xFF
			s["b0"] = 0
			s["state"] = 8
		else:
			thing_mode(a, 0, 0)
			thing_mode(a, 3, 0)            # .L104, the chests' own
			s["state"] = 1
	elif st == 1:
		if int(s["lock"]) == OPENED:
			thing_mode(a, 1, int(s["b0"]))
			s["n"] = 0
			b["lock"] = 0
			var q: Vector3i = b["pos"]
			b["pos"] = Vector3i(q.x, q.y - SEAL_RAISE, q.z)
			b["bias"] = SEAL_KEY_BIAS & 0xFFFF     # 0x8004853c
			s["state"] = 2
	elif st == 2:
		var ang: Array = s["angles"]
		var v: Array = KFWeapon.vec_rotate(c, int(ang[0]), int(ang[1]), int(ang[2]), SEAL_FROM)
		var w: Array = KFWeapon.vec_rotate(c, int(ang[0]), int(ang[1]), int(ang[2]), SEAL_TO)
		s["n"] = (int(s["n"]) + 1) & 0xFF
		var t: int = (int(s["n"]) << 12) / SEAL_FRAMES
		var p: Vector3i = s["pos"]
		b["pos"] = Vector3i(KFCreatureAI.lerp_fixed(int(v[0]), int(w[0]), t) + p.x,
			KFCreatureAI.lerp_fixed(int(v[1]), int(w[1]), t) + p.y, KFCreatureAI.lerp_fixed(int(v[2]), int(w[2]), t) + p.z)
		KFObjRec.set_angle(b, 1, (int(b["angles"][1]) + SEAL_SPIN) & 0xFFFF)
		if int(s["n"]) >= SEAL_FRAMES:
			heard.append([int(KFObjRec.val(s, "slot", -1)), -1])  # object_sound(the seal, row +0xf)
			s["n"] = 0
			s["state"] = 3
	elif st == 3:
		s["n"] = (int(s["n"]) + 1) & 0xFF
		if int(s["n"]) >= SEAL_WAIT:
			s["state"] = 4
	elif st == 4:
		s["fade"] = SEAL_FADE_FROM
		_fade(s)
		_fade(b)
		s["state"] = 5
	elif st == 5:
		if int(s["fade"]) < 0x1000:
			s["fade"] = (int(s["fade"]) + SEAL_FADE_STEP) & 0xFFFF
		else:
			b["op"] = 0xFF
			b["b0"] = 0
			b["type"] = GONE
			s["fade"] = 0x1000
			s["b0"] = 0
			s["n"] = 0
			s["state"] = 6
	elif st == 6:
		s["n"] = (int(s["n"]) + 1) & 0xFF
		if int(s["n"]) < RISE_FRAMES:
			var q: Vector3i = a["pos"]
			a["pos"] = Vector3i(q.x, q.y - RISE, q.z)
		else:
			a["op"] = BOB_OP
			a["base"] = (a["pos"] as Vector3i).y
			s["state"] = 7
	elif st == 7:
		thing_mode(a, 2, 0)
		thing_mode(a, 3, 0)                # 0x80048774
		s["op"] = 0xFF
		s["state"] = 8


# Opcode 0x10's arm, which nothing places and a seal hands what it held: the
# yaw + 0x80 a frame and the height +0x40 plus game_sin(yaw) >> 6 -- it turns,
# and bobs 64 up and down every 32 frames. tools/seals.py bob_step.
# @orig game:0x8004b1d4 object_interpreter+0x41c4  status:verified -- in the seals' 7600 frames of the game's own, 84 or more a run (tools/seals.py)
static func bob_step(r, c: KFCollision) -> void:
	KFObjRec.set_angle(r, 1, (int(r["angles"][1]) + BOB_TURN) & 0xFFFF)
	var q: Vector3i = r["pos"]
	r["pos"] = Vector3i(q.x, int(r["base"]) + (c.game_sin(KFWeapon.s16(int(r["angles"][1]))) >> 6), q.z)


# One frame of opcode 0x1a's arm on Orladin's pedestal `p` (+8, +0x38, its
# count, +0x39 the key's place in the gold ring), the key there (null while
# +0x39 names none) and `target`, the object its +0x3b names: object_use_state
# brings the key down from ORLADIN_START to ORLADIN_END in twenty frames, and
# on its answer the key's +0x38 is 0 -- it stays -- the target's lock takes
# +0x3a, and state 3: both fade (+2, +5), +0x10 by 0x100 to 0xfff, and both
# go (their types 0xff, state 0x63). True on the frame the lock is set.
# tools/seals.py pedestal_step.
# @orig game:0x8004b000 object_interpreter+0x3ff0  status:verified -- 3240 of 3240 frames of the game's own arm and object_use_state over levels 14, 16 and 17, every pedestal three times, the key in the ring at random, every field of the pedestal and the key and the gate's lock (tools/seals.py); not the fade drawn (+2, +5, +0x10)
static func orladin_step(p, key, target, c: KFCollision) -> bool:
	var hit := false
	if key != null and use_state(p, key, c, ORLADIN_START, ORLADIN_END):
		key["lock"] = 0
		target["lock"] = int(target["lock"]) | int(p["tail"][2])
		p["state"] = 3
		hit = true
	var st := int(p["state"])
	if st == 3:
		_fade(p)
		if key != null:
			_fade(key)
		p["state"] = 4
	elif st == 4:
		p["fade"] = (int(p["fade"]) + ORLADIN_FADE) & 0xFFFF
		if key != null:
			key["fade"] = (int(key["fade"]) + ORLADIN_FADE) & 0xFFFF
		if int(p["fade"]) >= ORLADIN_FADED:
			p["fade"] = ORLADIN_FADED
			if key != null:
				key["fade"] = ORLADIN_FADED
			p["state"] = 5
	elif st == 5:
		p["type"] = GONE
		if key != null:
			key["type"] = GONE
		p["state"] = AT_REST
	return hit


# One frame of opcode 6's arm on d (state, angles, the angular speed `spring`
# at +0x40, lock); `mode` is object_mode on what is inside. tools/chests.py
# lid_step.
# @orig game:0x80048790 object_interpreter+0x1780  status:verified -- 300 of 300: opcode 6's arm, the game's own over level 0's chests, both records byte for byte, the trap's shot and the sound (tools/against.py); 8 of 8 opened lids in the snapshots on its path (tools/chests.py)
static func lid_step(d, mode: Callable, fire := Callable()) -> void:
	var st := int(d["state"])
	var ang: Array = d["angles"]
	if st == 0:
		if int(d["lock"]) == OPENED:
			ang[0] = LID_OPEN
			d["state"] = 3
		else:
			mode.call(0, 0)
			mode.call(3, 0)
			d["state"] = 1
	elif st == 1:
		if int(d["lock"]) == OPENED:
			d["spring"] = LID_KICK
			d["state"] = 2
			mode.call(1, int(KFObjRec.val(d, "b0", 2)))
			heard.append([int(KFObjRec.val(d, "slot", -1)), -1])  # object_sound(the chest, row +0xf): .L189
	elif st == 2:
		# a trap byte other than 0xff shoots at the player every frame the lid
		# springs (0x80048820): chest_shot
		if int(KFObjRec.val(d, "trap", 0xFF)) != 0xFF and fire.is_valid():
			fire.call(d)
		var v := KFCreatureAI.spring_to(LID_OPEN, int(ang[0]), int(d["spring"]), LID_ACCEL, LID_FRICTION)
		d["spring"] = v
		ang[0] = (int(ang[0]) + v) & 0xFFF
		if int(ang[0]) < LID_FREE:
			mode.call(2, 0)
		if v == 0 and int(ang[0]) == LID_OPEN:
			d["state"] = 3
	d["angles"] = ang


# One frame of opcode 7's arm on d (state, counter, lock). tools/chests.py big_step.
# `present` is object_set_present(it, 1, the row's +0xc), which asks itself
# whether that is 0xff.
# @orig game:0x80048960 object_interpreter+0x1950  status:verified -- 500 of 500: opcode 7's arm, the game's own over the big chests of levels 0, 1, 12, 14 and 15, both records and the grid byte for byte, the sound (tools/against.py)
static func big_step(d, mode: Callable, present := Callable()) -> void:
	var st := int(d["state"])
	if st == 0:
		mode.call(4, 0xC8)
		if int(d["lock"]) == OPENED:
			if present.is_valid():
				present.call()                 # 0x800489ec
			d["counter"] = 0xFFF
			d["state"] = 3
		else:
			mode.call(0, 0)
			mode.call(3, 0)
			d["state"] = 1
	elif st == 1:
		if int(d["lock"]) == OPENED:
			d["state"] = 2
			mode.call(1, int(KFObjRec.val(d, "b0", 2)))
			heard.append([int(KFObjRec.val(d, "slot", -1)), -1])  # 0x80048a28: object_sound(the chest, row +0xf)
			if present.is_valid():
				present.call()                 # 0x80048a40
	elif st == 2:
		d["counter"] = (int(d["counter"]) + BIG_RATE) & 0xFFFF
		if int(d["counter"]) >= 0xFFF:
			mode.call(2, 0)
			d["counter"] = 0xFFF
			d["state"] = 3


# object_interact (0x8005e2d0): the creature in front first, within 0x12c of
# the facing (_talk); then the walk over the objects in slot order --
# KFInteract.next_arm over the port's bytes (_bytes), what it wrote put back
# (_bytes_back) and said acted out: a door's, a lift's, a trap's or a lever's
# state, a lock, the banners. An arm with frames of its own is acted out
# here, the walk going on after it from the slot after: a thing given
# (_give; a thing taken -- gold at once -- ends the walk, .L13), a page read
# (_read), the save screen (_save_point), a fountain's light (_fountain).
# The level's own entry 0 comes last (_entry0): the barrels and the like.
# @orig game:0x8005e2d0 object_interact  status:verified -- the talker (script_interpreter), then KFInteract.next_arm's walk, held whole to the game's own (tools/against.py object_interact), over _bytes, its arms with frames acted out between its calls -- the frames inside the game's one call are the port's own suspensions; what they leave is the game's: tools/worldframe.py --only use, talk and item, 39 248 of 39 248 frames of the whole loop, the talks, the pages, the fountains, the saves and the things taken in theirs (framecheck.gd)
func _interact(from: int, talked := false) -> void:
	var c: KFCollision = player.coll
	var px: int = player.gx
	var py: int = player.gy + USE_UP
	var pz: int = player.gz
	if from == 0 and not talked:
		# the creature in front, within 0x12c of the facing: script_interpreter
		var an := get_node_or_null("../Actors")
		if an and an.has_method("talker"):
			var a: Dictionary = an.talker(px, py, pz)
			if not a.is_empty() and KFCreatureAI.facing_test(player.facing,
					c.vec_angle(int(a["px"]) - px, int(a["pz"]) - pz), TALK_FACING):
				if _talk(a):
					return
	var pt := [px, py, pz]
	var k := from
	while true:
		var w := _bytes()
		var m: Dictionary = w["m"]
		var r: Array = KFInteract.next_arm(m, k, pt, int(player.facing), c)
		_bytes_back(w)
		_act(m["calls"])
		k = int(r[0])
		match str(r[1]):
			"end":
				break
			"give":
				var row = rows.get(k)
				if row != null:
					if _give(row, k):
						return
					if int(row["type"]) == GONE:     # gold, counted at once: the walk is over
						break
			"read":
				var row = rows.get(k)
				if row != null and _read(row, k):
					return
			"save":
				if _save_point(k):
					return
			"fountain":
				if _fountain(k):
					return
		k += 1
	_entry0(0)


# object_interact's .L44, the save point (class 0x0e, type 227): unless a
# level change is going on -- the port's never is while USE can be pressed --
# res_wait, map_mark_seen and the walked cells zeroed (KFMap.leave), the
# level as it stands written into its record (level_state_write of
# current_level_block: _into_table, which KFLevelState writes when the save
# gathers it), render_frame_bare and menu_save; after it the walk goes on from
# the next slot (.L45).
# @orig game:0x8005e9b4 object_interact+0x6e4  status:verified -- the arm, menu_save cancelled, and the frame after it: tools/worldframe.py --only use, 4432 of 4432 frames of the game's own loop over all 28 levels, 33 saves among them (framecheck.gd); res_wait and render_frame_bare are the engine's (nothing loading; the menu's KFGame.bare)
func _save_point(k: int) -> bool:
	var menu = get_node_or_null("../UI/Menu")
	if menu == null or not menu.has_method("open_save"):
		return false
	KFMap.leave()
	_into_table()
	menu.open_save()
	after_save = k + 1
	return true


# object_interact's .L40 and .L41 for fountain `k`, if find_object offers it
# (KFBarrels.find_object from its slot): KFFountains.arm over the port's
# bytes, and if it runs its ramps' frames (_fountain_tick), the HP and MP it
# wrote put back between them; the walk goes on after, from the slot after.
# @port engine -- a fountain's arm over the port's bytes, its frames run here
func _fountain(k: int) -> bool:
	var w := _bytes()
	var m: Dictionary = w["m"]
	var pt := [player.gx, player.gy + USE_UP, player.gz]
	if KFBarrels.find_object(m, k, pt, int(player.facing), player.coll) != k:
		return false
	KFLevelIn.wr(m, KFBarrels.USE_ANSWER, 1, 4)
	if not KFFountains.arm(m, k, pt, int(player.facing), player.coll):
		return false
	fountain = {"w": w, "queue": (m["calls"] as Array).duplicate(), "frames": [],
		"flashes": 0, "healed": false, "resume": k + 1}
	KFGame.modal = true
	KFInfo.note("fountain: slot %d, %s" % [k, str(m["calls"])])
	return true


# A frame of the fountain's: the next of a ramp's frames (player.gd
# flash_frame), or the calls between -- the HP and MP written once the light
# is up, sub_8002aa54's cures, clear_movement_state -- and at the end the walk
# on from the slot after. A level's own entry 2 that flashes (level 8's,
# from use_item) runs the same way, with no walk after.
# @port engine -- the fountain's calls in order, a ramp's frame a game frame
func _fountain_tick() -> void:
	while true:
		var frames: Array = fountain["frames"]
		if not frames.is_empty():
			var f = frames.pop_front()
			if f is Dictionary and f.has("h10"):   # a scene's frame: the object's light byte
				KFObjTable.put(int(f["slot"]), 0x10, 2, int(f["h10"]))
			elif f is Dictionary:               # a flight's frame: the thing where it is
				if rows.has(int(f["slot"])):
					rows[int(f["slot"])]["pos"] = f["pos"]
			else:
				player.flash_frame(f)
			return
		var queue: Array = fountain["queue"]
		if int(fountain["flashes"]) >= 1 and not bool(fountain["healed"]):
			_bytes_back(fountain["w"])          # HP to its most, and MP for 0x12
			fountain["healed"] = true
		if queue.is_empty():
			var resume := int(fountain["resume"])
			fountain = {}
			KFGame.modal = false
			if resume >= 0:                 # a fountain's: the walk goes on; use_item's not
				_interact(resume, true)
			return
		var call: Array = queue.pop_front()
		match str(call[0]):
			"flash":
				fountain["flashes"] = int(fountain["flashes"]) + 1
				fountain["frames"] = KFFountains.flash_frames(int(call[1]), call.slice(2, 5),
					call.slice(5, 8))
			"cure":
				var fx := get_node_or_null("../Effects")
				if fx != null and fx.has_method("cure"):
					fx.cure(fx, int(call[1]))
			"scene":
				# level 4's: object 141's light (+0x10) from 0xfff down 0x100
				# a frame, never under 0, for sixteen frames, its +2 5 -- the
				# bytes kept in the table, walk.gd lights it by them
				var k := int(call[1])
				fountain["obj"] = k
				KFObjTable.put(k, 2, 1, 5)
				var fade := 0xFFF
				for i in KFUseItem.LEVEL4_FRAMES:
					fade = (fade + 0xFF00) & 0xFFFF
					if fade & 0x8000:
						fade = 0
					fountain["frames"].append({"slot": k, "h10": fade})
			"look":
				# level 4's look routine at n / 16 into the source (KFLightTable)
				var rec: Array = KFUseItem.LEVEL4_LOOK
				KFLightTable.look_call(4, ["look", 0, rec[0], rec[1], rec[2], int(call[1]) << 8])
				var k := int(fountain.get("obj", -1))
				if k >= 0:
					KFObjTable.put(k, 5, 1, 0x32)
			"light_reset":                  # the world held, player.gd's frame does not
				if not KFLightTable.source.is_empty():
					player.coll.look = KFLightTable.reset(player.coll.look)
			"light_step":
				if not KFLightTable.source.is_empty():
					player.coll.look = KFLightTable.step(player.coll.look)
			"frame_e14":
				# the frame: sub_80030e14, and the object's light up 0x100 to 0xfff
				player._status()
				var k := int(fountain.get("obj", -1))
				if k >= 0:
					fountain["frames"].append({"slot": k, "h10": mini(KFObjTable.u16(k, 0x10) + 0x100, 0xFFF)})
			"gone":
				object_gone(int(call[1]), int(call[1]) == KFUseItem.LEVEL4_SLOT)
			"announce":
				KFMessages.announce(int(call[1]))
			"fly":
				# level 17's: object_lerp from the feet to the portrait at t
				# 0, 0x40 .. 0xfc0, a frame drawn after each
				var a: Array = call[2]
				var b: Array = call[3]
				var t := 0
				while t < 0x1000:
					fountain["frames"].append({"slot": int(call[1]), "pos": Vector3i(
						madd32(int(a[0]), int(b[0]), t), madd32(int(a[1]), int(b[1]), t),
						madd32(int(a[2]), int(b[2]), t))})
					t += KFUseItem.LEVEL17_STEP
			"tint":
				# sub_8003da10 (r, g, b, k, mode): render_frame's record of the
				# mode set to the colour times k >> 12 for the frame -- level
				# 8's (0, 0, 0, 0, 1) draws nothing
				KFInfo.note("tint: %s" % str(call.slice(1)))
			"clear":
				player.clear_movement()


# object_interact's last call (.L46, the jalr at 0x8005ea2c): the level's own
# entry 0 (KFBarrels), from slot `from` -- every object find_object offers in
# front answered: a barrel, a crate, an urn, a body or a grave with its
# banner, or what it holds handed over by object_give, whose frames run
# before the walk goes on (_give_done); level 2's switch turned; level 9's
# seals first. Its writes go back where the port keeps them.
# @port engine -- the level's entry 0 over the port's bytes, object_give's frames between its steps
func _entry0(from: int) -> void:
	var lv: int = player._level()
	KFTalk.load_level(lv)
	var w := _bytes()
	var m: Dictionary = w["m"]
	if from == 0:
		KFBarrels.head(lv, m)
	var pt := [player.gx, player.gy + USE_UP, player.gz]
	var k := KFBarrels.walk(lv, m, from, pt, int(player.facing), player.coll)
	var calls: Array = m["calls"]
	_bytes_back(w)
	_act(calls.filter(func(c): return str(c[0]) != "give"))
	for c in calls:
		if str(c[0]) == "announce":
			KFInfo.note("entry 0: banner 0x%x" % int(c[1]))
	if k < 0:
		return
	var inner := KFLevelIn.rd(m, KFLevelIn.O(k, 0x3A), 2)
	var r = rows.get(inner)
	KFInfo.note("entry 0: slot %d holds slot %d" % [k, inner])
	if r != null and _give(r, -2):
		give["resume"] = -1
		give["entry0"] = k
		return
	# gold, counted at once -- or a thing the port has no row for
	_given(k)
	_entry0(k + 1)


# A light ramp the levels' own code asks for (["light", step, r0, g0, b0,
# r1, g1, b1], sub_8005d948): its frames queued, played a game frame each
# before anything else goes on (_process), the world held meanwhile unless
# something holds it already -- Varde's lessons on levels 6 and 8 (green),
# a skill raised in a conversation (white), level 17's guard changed (grey).
# @port engine -- sub_8005d948's frames, as KFFountains.flash_frames has them, through player.gd flash_frame
func _light(call: Array) -> void:
	light.append_array(KFFountains.flash_frames(int(call[1]), call.slice(2, 5), call.slice(5, 8)))
	if not KFGame.modal:
		KFGame.modal = true
		light_holds = true
	KFInfo.note("light: %s, %d frames to play" % [str(call.slice(1)), light.size()])


# Entry 0's end of a give: what container `k` held hidden again, and the
# container empty if it was taken.
# @port engine -- KFBarrels.given over the port's bytes
func _given(k: int) -> void:
	var w := _bytes()
	KFBarrels.given(w["m"], k)
	_bytes_back(w)


# A lever's, a tree's or a slab's row: what the record starts with kept in
# held_locks, which views() lays over the find rows, and its node.
# @port data -- lootNN.json's lever row
func _lever_row(row: Dictionary, objs: Node) -> void:
	var k := int(row["slot"])
	var f: Array = finds[k]
	held_locks[k] = {"op": int(f[10]), "state": int(f[18]), "lock": int(f[11]), "b3f": int(f[17]),
		"b1": int(row["anim"]), "ha": 0, "b0": int(f[14]), "b39": int(f[12]),
		"scale": int(row["scale"])}
	levers.append(k)
	lever_rows[k] = {"node": objs.find_child("l%03d" % k, true, false) if objs else null,
		"model": int(row["model"]), "anim": int(row["anim"]), "radius": int(row["radius"]),
		"skin": {}, "drawn": []}


# A lever or a slab at its clock (the animation +1 names, as a lift door's); a
# tree at its scale, and object_collide's circle with it: the row's +4 by
# +0x38 / 128. Nothing drawn while +0 is 0.
# @orig game:0x8003e34c draw_model_plain  status:partial -- the model at its clock or its scale
func _draw_lever(k: int) -> void:
	var r: Dictionary = lever_rows[k]
	var h: Dictionary = held_locks[k]
	var now := [int(h["op"]), int(h["b0"]), int(h["scale"]), int(h["ha"]), int(h["lock"])]
	if now == r["drawn"]:
		return
	r["drawn"] = now
	var nd: Node3D = r["node"]
	var on := int(h["op"]) != 0xFF and int(h["b0"]) != 0
	if int(finds[k][10]) == KFLevers.TREE_OP:
		var s := int(h["scale"])
		var circle := (int(r["radius"]) * int(h["lock"])) / 128
		player.coll.object_moved(k, on and circle != 0, circle)
		if nd:
			nd.visible = on and s != 0
			nd.scale = Vector3.ONE * (float(s) / 4096.0)
		return
	if nd == null:
		return
	nd.visible = on
	if (r["skin"] as Dictionary).is_empty():
		if not KFAnim.models.has(int(r["model"])):
			KFAnim.load_from("res://anim%02d.json" % player._level())
		r["skin"] = KFAnim.skin(nd, int(r["model"]))
	if not (r["skin"] as Dictionary).is_empty():
		KFAnim.animate(r["skin"], int(r["anim"]), int(h["ha"]))


# A trap's row: the record kept in held_locks, which views() lays over the find
# rows and the arms run on, and its nodes -- the model, and the cell's own tile
# if it is one that comes and goes (tNNN in the level's mesh).
# @port data -- lootNN.json's trap row
func _trap_row(row: Dictionary, objs: Node) -> void:
	var k := int(row["slot"])
	var f: Array = finds[k]
	var a: Array = row["angles"]
	var h3a := int(f[13])
	held_locks[k] = {"slot": k, "op": int(f[10]), "type": int(f[2]), "state": int(f[18]), "ha": 0,
		"b0": int(f[14]), "b1": int(row["anim"]), "lock": int(f[11]), "b39": int(f[12]),
		"b3a": h3a & 0xFF, "b3b": h3a >> 8, "b3c": int(f[19]), "b3d": int(f[16]),
		"b3e": int(f[20]), "b3f": int(f[17]), "b40": int(f[15]), "b42": int(row["b42"]),
		"b43": int(row["b43"]), "x": int(f[3]), "y": int(f[4]), "z": int(f[5]),
		"ax": int(a[0]), "yaw": int(a[1]), "az": int(a[2]), "scale": int(row["scale"])}
	traps.append(k)
	var r := {"v0": int(row["v0"]), "v1": int(row["v1"]), "v16": int(row["v16"]),
		"radius": int(row["radius"]), "height": int(row["height"]), "att": row["att"],
		"sound": int(row["sound"]), "tile": int(row["tile"]), "tone": int(row["tone"]),
		"model": int(row["model"]),
		"node": objs.find_child("l%03d" % k, true, false) if objs else null, "skin": {}}
	var level_mesh := get_node_or_null("../Level")
	r["tiles"] = level_mesh.find_child("t%03d" % k, true, false) if level_mesh else null
	trap_rows[k] = r
	if int(f[10]) in KFTraps.OPS and not KFAnim.models.has(int(r["model"])):
		KFAnim.load_from("res://anim%02d.json" % player._level())


# What the arms ask: player_in_rect, the vertex's point, collide_query and
# actor_attack_player (effects.gd), object_set_present, stamp_rect (doors.gd),
# and for a pad the warp and the block in hand.
# @port engine -- the world handed to KFTraps
func _trap_world() -> void:
	var fx := get_node_or_null("../Effects")
	trap_world = {
		"rect": func(cx: int, cz: int, w: int, h: int, y: int) -> bool:
			return KFObjects.player_in_rect(player.gx, player.gz, cx, cz, w, h, player.gy, y),
		"vertex": func(d: Dictionary, v: int) -> Array:
			return KFTraps.point(player.coll, d, int(trap_rows[int(d["slot"])]["model"]), v),
		"query": func(p: Array, r: int, h: int, flags: int) -> int:
			return int(fx.collide_query(int(p[0]), int(p[1]), int(p[2]), r, h, flags)) if fx else 0,
		"attack": func(mask: int, pct: int, att: Array, p: Array) -> void:
			if fx:
				fx.trap_hit(mask, att, pct, p),
		"sound": func(tone: int) -> void:     # object_sound at the trap being run
			var d: Dictionary = trap_world.get("at", {})
			if not d.is_empty():
				KFAudio.get_audio().object([int(d["x"]), int(d["y"]), int(d["z"])], tone),
		"stamp": func(b0: int, sx: int, sz: int, dx: int, dz: int, w: int, h: int, ang: int,
				mask: int) -> void:
			var dn := get_node_or_null("../Doors")
			if dn:
				dn.stamp_rect(b0, sx, sz, dx, dz, w, h, ang, mask),
		"present": _trap_present,
		"carry": _carry,
		"slide": _slide,
		"actor_clock": func(k: int) -> int:
			var an := get_node_or_null("../Actors")
			var a = an.actors[k] if an and k < an.actors.size() else null
			return 0 if a == null else int(a.get("clock", 0)),
		"level": func() -> int:
			return int(KFGame.block[0]) if not KFGame.block.is_empty() else player._level()}


# object_set_present for a trap: objplace.gd's, held to the game's own by
# the loader's cases, over the trap's record in the object table -- the
# cell's tile into KFGrid at the layer the record's +0 picks, 0xfc (not
# drawn) while the trap is here, the row's +0x17 while it is away, and the
# scale 0x1000 or 0 -- then what the port keeps of it brought into step: the
# trap's held scale, a row's sx, sy and sz, and the collision's upper copy of
# the tile. objects_forced_present is only ever cleared: 0.
# @port engine -- KFObjPlace.object_set_present on the trap's record, its held scale and the collision's copy kept with it
func _trap_present(d: Dictionary, on: int, tile: int) -> void:
	var k := int(d["slot"])
	KFObjTable.put(k, 0x14, 4, int(d["x"]))     # the record as the trap stands now
	KFObjTable.put(k, 0x1C, 4, int(d["z"]))
	KFObjTable.put(k, 0, 1, int(d["b0"]))
	KFObjPlace.object_set_present(k, on, tile, 0)
	var v := KFObjTable.u16(k, 0x2C)
	d["scale"] = v
	if rows.has(k):
		var r = rows[k]
		r["sx"] = v
		r["sy"] = v
		r["sz"] = v
	_cell_tile(int(d["x"]) >> 11, int(d["z"]) >> 11, int(d["b0"]))


# @port engine -- the collision's upper copy of the cell's tile brought into step with KFGrid
func _cell_tile(cx: int, cz: int, b0: int) -> void:
	var goff := KFGrid.layer_at(cx, cz, b0)
	if goff >= 0 and goff < KFGrid.SIZE and b0 != 1 and not player.coll.upper.is_empty():
		player.coll.upper[cz * KFGrid.W + cx] = KFGrid.bytes[goff]


# A big chest coming as it opens: a chest whose type row has a +0xc other
# than 0xff is a tile of its cell while it is shut, its record's scale 0;
# opened, the tile is 0xfc and the model drawn. Types 172 and 173, 18 chests.
# @port engine -- KFObjPlace.object_set_present(it, 1, row +0xc), the collision's copy kept with it
func _chest_present(k: int) -> void:
	var tile := KFObjTable.type_u8(KFObjTable.u16(k, 6), 0xC)
	if tile == 0xFF:
		return
	KFObjPlace.object_set_present(k, 1, tile, 0)
	_cell_tile(KFObjTable.s32(k, 0x14) >> 11, KFObjTable.s32(k, 0x1C) >> 11, KFObjTable.u8(k, 0))


# The game's objects while the port follows the emulator (ghost.gd), as
# kfrec.lua sends them: slot, opcode, state, clock, +0, +1, type, scale, x, y, z,
# yaw, and the X and Z angles -- a thing taken flies to the eye and spins by
# them. A slot not sent is free in the game: gone. A slot the port has no row
# for -- a creature's drop, what a barrel gave -- gets one off its type's
# template when the level has one, as a thing the level's record makes does
# (_made), sized by the game's scale; made again if its type then changes.
# @port check -- the game's objects laid over the port's, for the comparison
func follow(list: Array) -> void:
	var seen := {}
	for e in list:
		var k := int(e[0])
		var typ := int(e[6])
		seen[k] = true
		if rows.has(k) and rows[k].has("baked") and int(rows[k]["type"]) != typ:
			_unfollow(k)
		if not rows.has(k) and not lever_rows.has(k) and not trap_rows.has(k):
			_follow_row(k, typ)
		if rows.has(k):
			var r = rows[k]
			r["op"] = int(e[1])
			r["state"] = int(e[2])
			r["counter"] = int(e[3])
			r["b0"] = int(e[4])
			r["b1"] = int(e[5])
			r["type"] = typ
			r["pos"] = Vector3i(int(e[8]), int(e[9]), int(e[10]))
			if e.size() >= 14:
				r["angles"] = [int(e[12]), int(e[11]), int(e[13])]
			if r.has("baked"):
				r["size"] = float(int(e[7])) / 4096.0 / float(r["baked"])
		if held_locks.has(k) and (lever_rows.has(k) or trap_rows.has(k)):
			var h: Dictionary = held_locks[k]
			h["op"] = int(e[1])
			h["state"] = int(e[2])
			h["ha"] = int(e[3])
			h["b0"] = int(e[4])
			h["b1"] = int(e[5])
			h["scale"] = int(e[7])
			h["x"] = int(e[8])
			h["y"] = int(e[9])
			h["z"] = int(e[10])
			h["yaw"] = int(e[11])
	for k in rows:
		if not seen.has(k):
			rows[k]["type"] = GONE


# A row for slot k, which the game has filled with a thing of type typ, off the
# template of the type (a drop's, or a key's): the node a copy of the
# template's, whose vertices spawn_thing's doubling may have scaled (+3's 0x10),
# which "baked" keeps for follow's size. Nothing when the level has none.
# @port check -- the game's new objects given nodes, for the comparison
func _follow_row(k: int, typ: int) -> void:
	var tp: Dictionary = templates.get(typ, key_templates.get(typ, {}))
	var tn = tp.get("node")
	if tn == null:
		return
	var nd := (tn as Node3D).duplicate() as Node3D
	nd.name = "k%03d" % k
	(tn as Node3D).get_parent().add_child(nd)
	rows[k] = KFObjRec.wrap(k, {"slot": k, "cls": 0x40, "type": typ, "kind": 0, "count": 0, "reach": 0,
		"top": 0, "c": 0, "e": 0, "lock": FREE, "b0": 0, "b1": 0x80, "inside": 0, "op": 0xFF,
		"state": 0, "counter": 0, "vel": 0, "rest": 0, "angles": [0, 0, 0], "skin": {},
		"model": 0, "link": 0, "pos": Vector3i.ZERO, "node": nd, "size": 1.0,
		"baked": 2.0 if int(tp["row"].get("flags", 0)) & 0x10 else 1.0})
	slots.append(k)
	slots.sort()


# @port check -- a row _follow_row made, and its node, gone
func _unfollow(k: int) -> void:
	var nd = rows[k].get("node")
	if nd:
		(nd as Node).queue_free()
	rows.erase(k)
	slots.erase(k)


# The rest of a pad's arm: every pad's +0x40 1, and the warp (crossing.gd).
# @port engine -- opcode 0xeb's warp handed to the crossing, as warp_to's is
func _carry(d: Dictionary) -> void:
	for k in traps:
		if int(held_locks[k]["op"]) == KFWarps.OP:
			held_locks[k]["b40"] = 1
	KFInfo.note("pad: slot %d into level %d" % [int(d["slot"]), int(d["lock"])])
	var cr := get_node_or_null("../Crossing")
	if cr:
		cr.warp(KFWarps.plan(d, KFGame.block, player.pitch))


# world_slide: the player, and by as much every live effect and creature, so
# that nothing is seen to jump. Its y is 0 from the one arm that calls it.
# @orig game:0x80046cb0 world_slide  status:verified -- tools/warps.py wrap_check, the game's own over the 8 strips of levels 25 and 27 with effects and creatures at random, all of RAM but the stack; the self-test holds the arm's call to it, and this walked headless
func _slide(dx: int, dz: int) -> void:
	player.gx += dx
	player.gz += dz
	player._to_godot()
	var fx := get_node_or_null("../Effects")
	if fx:
		fx.slide(dx, dz)
	var an := get_node_or_null("../Actors")
	if an:
		an.slide(dx, dz)


# A trap's or a pad's arm, over what held_locks keeps of it. A pad's warp
# runs to its end inside the arm in the game, and the arms after it meet the
# player where they came down; here it is frames of fading, so they wait
# (false): a pad further on would see the player gone and clear its own +0x40.
# @port engine -- a trap's arm over the port's fields; false once a warp holds the world
func trap_arm(k: int) -> bool:
	var d: Dictionary = held_locks[k]
	var op := int(d["op"])
	trap_world["at"] = d
	if op in KFTraps.OPS:
		KFTraps.step(d, trap_rows[k], trap_world)
	elif op == KFWarps.OP:
		KFWarps.step(d, trap_world)
		return not KFGame.modal
	elif op == KFWarps.WRAP_OP:
		KFWarps.wrap(d, trap_world)
	return true


# A trap at its clock, the animation +1 names, while it has a scale; posed only
# within NEAR of the player. The cell's own tile stands in while it is away.
# @orig game:0x8003e34c draw_model_plain  status:partial -- the model at its clock
func _draw_trap(k: int, d: Dictionary) -> void:
	var r: Dictionary = trap_rows[k]
	var on := int(d["op"]) != 0xFF and int(d["scale"]) != 0
	if r["tiles"]:
		(r["tiles"] as Node3D).visible = not on
	var nd: Node3D = r["node"]
	if nd == null:
		return
	if int(d["op"]) == KFWarps.OP:
		nd.visible = on and int(d["b0"]) != 0
		nd.quaternion = Quaternion(Vector3.UP, float(int(d["yaw"]) + 0x800) * TAU / 4096.0)
		return
	nd.visible = on
	if int(d["op"]) == KFTraps.ROLL_OP:
		nd.position = Vector3(float(d["x"]), -float(d["y"]), -float(d["z"])) / player.UNIT
	if not on or absi(player.gx - int(d["x"])) > KFTraps.NEAR \
			or absi(player.gz - int(d["z"])) > KFTraps.NEAR:
		return
	if (r["skin"] as Dictionary).is_empty():
		r["skin"] = KFAnim.skin(nd, int(r["model"]))
	if not (r["skin"] as Dictionary).is_empty():
		KFAnim.animate(r["skin"], int(d["b1"]), int(d["ha"]))


# load_entry for the page KFInteract.next_arm stopped at (object_interact's
# .L39): ITEM.T entry 0x96 + its u16 at +0x38, through godot/document.gd.
# True when the walk is to wait for it.
# @port engine -- load_entry's page put up by document.gd, the walk to go on after it
func _read(r, at: int) -> bool:
	var d = get_node_or_null("../UI/Document")
	if d == null or not d.open(int(r["text"])):
		return false
	reading = d
	resume = at + 1
	KFGame.modal = true
	KFInfo.note("read: slot %d, ITEM.T %d" % [int(r["slot"]), 0x96 + int(r["text"])])
	return true


# script_interpreter for the talker: its conversation (escript.json, by the
# actor's kind, the entity), one call (KFTalk). False when it has none, and
# object_interact goes straight on to the objects. `walks` false for a call
# use_item's level entry makes, after which nothing walks the objects.
# @orig game:0x8005e3a4 object_interact+0xd4  status:verified -- the call of script_interpreter, after the talker test: tools/worldframe.py --only talk, 5850 of 5850 frames of the game's own loop, the talks whole in theirs, 729 pages and 27 services (framecheck.gd)
func _talk(a: Dictionary, walks := true) -> bool:
	var lv: int = player._level()
	var sc := KFTalk.script_for(lv, int(a["kind"]))
	if sc.is_empty():
		return false
	talking = KFTalk.begin(lv, int(a["kind"]), sc, int(a["model"]))
	talker = a
	talk_header = sc["header"]
	talk_saved = -1
	talk_walks = walks
	KFGame.modal = true
	_talk_next()
	return true


# The call's next line through load_entry (TALK.T, talk/N.png), or its end:
# then the object walk from the first object, as object_interact goes on
# (not after use_item's call, which goes back to use_item).
# @port engine -- the lines of a call shown one after another through document.gd
func _talk_next() -> void:
	var lv: int = player._level()
	var doc = get_node_or_null("../UI/Document")
	while true:
		var entry := talk_line
		talk_line = NO_LINE
		if entry == NO_LINE:
			entry = KFTalk.advance(talking, func(x: int) -> void: _hook(lv, x))
		if not gifts.is_empty():             # object_give inside the hook: the thing first, the line after
			talk_line = entry
			_gift(int(gifts.pop_front()))
			if not give.is_empty():
				return
			continue
		if entry == -2:
			var menu = get_node_or_null("../UI/Menu")
			if menu != null:
				menu.open_smith(player.inventory.a, player.inventory.b)
				return
			_choose_back(-1)                 # no menu: nothing chosen
			continue
		if entry < 0:
			break
		if _talk_begin_anim(entry):
			return
		if doc != null and doc.open_path("res://talk/%d.png" % entry):
			KFInfo.note("talk: TALK.T %d, pc %d" % [entry, int(talking["pc"])])
			return
		KFTalk.closed(talking, false)       # no page: as if closed without USE
	# .L19, the end of the call: the service of the header's +0x12
	var svc := int(talking["sc"]["header"]["service"])
	talking = {}
	var opens := KFTalk.service(svc, int(player.character.get("wis", 0)))
	if not opens.is_empty():
		var menu = get_node_or_null("../UI/Menu")
		if menu != null:
			match str(opens[0]):
				"shop":
					menu.open_shop(int(opens[1]))
				"sage":
					menu.open_sage(player.inventory.a)
				"inn":
					menu.open_inn(int(opens[1]))
			after_service = true
			return
	if _talk_end_anim():
		talk_ending = true
		return
	_talk_release()


# The call's first line: the talker's animation, when the header names one
# (+1 not 0xff) -- its +0xc kept; the animation it is in played to clock 0
# by its own step (+0x66) when its clock is not 0, then the header's from 0
# to 0xfff by +8 -- the line held back until they are drawn. True when it
# holds the line.
# @orig game:0x8005c568 script_interpreter+0x260  status:verified -- the two actor_set_animation calls before the first line (ai.gd set_animation, verified), their frames drawn by actors.gd play_talk with the world held; what they leave: tools/worldframe.py --only talk, 5850 of 5850
func _talk_begin_anim(entry: int) -> bool:
	if talk_saved >= 0 or talker == null or int(talk_header.get("anim", 0xFF)) == 0xFF:
		return false
	var a: Dictionary = talker
	talk_saved = int(a.get("anim", 0x80)) & 0xFF
	var frames := []
	for f in KFTalk.first_anims(talk_header, a):
		frames += _anim_frames(a, int(f[0]), int(f[1]), int(f[2]), int(f[3]))
	if frames.is_empty():
		return false
	var an = get_node_or_null("../Actors")
	if an == null or not an.has_method("play_talk"):
		return false
	an.play_talk(a, frames)
	talk_held = entry
	return true


# The call's end, once a first line started an animation: the header's end
# animation (+0x11, unless 0xff) from 0 to 0xfff by +0xe, and then the
# talker's +0xc put back as it was. True while its frames are to be drawn.
# @orig game:0x8005c778 script_interpreter+0x470  status:verified -- the end's actor_set_animation and the +0xc put back (ai.gd set_animation, verified), the frames drawn by actors.gd play_talk; what they leave: tools/worldframe.py --only talk, 5850 of 5850
func _talk_end_anim() -> bool:
	var started := talk_saved >= 0
	var saved := talk_saved
	talk_saved = -1
	var last := KFTalk.last_anim(talk_header)
	if not started or talker == null or last.is_empty():
		return false
	var a: Dictionary = talker
	var frames := _anim_frames(a, int(last[0][0]), int(last[0][1]), int(last[0][2]), int(last[0][3]))
	var an = get_node_or_null("../Actors")
	if frames.is_empty() or an == null or not an.has_method("play_talk"):
		a["anim"] = saved
		return false
	an.play_talk(a, frames, saved)
	return true


# actor_set_animation over a creature, as the frames it draws: [anim, clock]
# each, the creature left as the routine leaves it.
# @port helper -- KFCreatureAI.set_animation's clocks as frames to play
static func _anim_frames(a: Dictionary, anim: int, clock: int, target: int, step: int) -> Array:
	var out := []
	for c in KFCreatureAI.set_animation(a, anim, clock, target, step):
		out.append([anim & 0xFF, int(c)])
	return out


# A line held back for the talker's animation, shown now; with no page, as
# if closed without USE.
# @port engine -- a held line through document.gd
func _talk_line(entry: int) -> void:
	var doc = get_node_or_null("../UI/Document")
	if doc != null and doc.open_path("res://talk/%d.png" % entry):
		KFInfo.note("talk: TALK.T %d, pc %d" % [entry, int(talking["pc"])])
		return
	KFTalk.closed(talking, false)
	_talk_next()


# The call over: the world let go and the object walk from the first
# object, unless use_item made the call.
# @port engine -- object_interact going on after the call
func _talk_release() -> void:
	KFGame.modal = false
	player.clear_movement()
	if talk_walks:
		_interact(0, true)


# smith_choose's answer back into the arm that asked for it: the arm run
# again with it -- nothing before the call in it changes anything, and what
# it set for no answer the answer's run sets over.
# @port engine -- the hook's arm finished with the answer the port's menu gave
func _choose_back(answer: int) -> void:
	var c: Array = choosing
	choosing = []
	if c.is_empty():
		return
	_hook(int(c[0]), int(c[1]), answer, true)


# script_interpreter's .L23 after sage_choose: render_frame, then
# load_entry(6, 0x1e8 + the page) -- ITEM.T, the thing's full description.
# @orig game:0x8005c6f8 script_interpreter+0x3f0  status:transcribed -- the answer's -1 test and load_entry(6, 0x1e8 + it); render_frame is the world's own next frame
func _sage_page(doc: Node, page: int) -> void:
	var path: String = doc.page_path(6, 0x1E8 + page)
	KFInfo.note("talk: the sage's page, ITEM.T %d" % (0x1E8 + page))
	if not doc.open_path(path):
		KFInfo.note("no page %s (python3 tools/sage.py --export)" % path)


# What 0xf4 calls, the level's own entry 4 (KFTalk.hook), for the call in
# hand: the world as the arm reads it, out of the port, and what it did,
# back -- the flags and the pack in place, the creatures' categories and
# floors into actors.gd, the locks and states into what keeps them, the
# skills and the spells into the character -- and its calls acted out:
# stamp_rect into the cells (doors.gd), the equipment, the stats, a banner,
# and a thing given (object_give), whose flight runs before the line that
# follows (_talk_next); the light's frames (0x8005d948) played before
# anything goes on (_light); smith_choose, which level 3's arm 1 asks for,
# holds the call until it answers (talking's "wait", _choose_back). An
# object's +0, +0x3f and scale go back with its lock and state (_write_view):
# level 17's arm 0 puts the pad, object 63, on its floor (+0 2) as it sets
# story flag 0x52, where only coming into the level again showed it. The pad word an arm
# stores (level 3's arm 1, after smith_choose) is player.gd's buttons_now. The play clock is the
# port's KFGame.minutes (play_minutes), which level 0's arms 2 and 4 read --
# it went in as 0 until 2026-12-24, and arm 4 never saw ten minutes pass.
# @port engine -- the world handed to KFTalk.hook and its calls acted out
func _hook(lv: int, a: int, chosen := -1, again := false) -> void:
	KFTalk.load_level(lv)                  # the story flags, sized
	var ch: Dictionary = player.character
	var objs := views()
	var before := []
	for o in objs:
		before.append(null if o == null else (o as Dictionary).duplicate())
	var an := get_node_or_null("../Actors")
	var list: Array = an.get("actors") if an != null and an.get("actors") != null else []
	var cats := []
	var floors := []
	for k in 200:
		var c = list[k] if k < list.size() else null
		cats.append(0xFF if c == null else int(c["cat"]))
		floors.append(0 if c == null else int(c.get("floor", 0)))
	var w := {"flags": KFTalk.flags, "inv": player.inventory, "cats": cats.duplicate(),
		"floors": floors.duplicate(), "objects": objs, "skills": ch.get("grow", [0, 0, 0, 0, 0]),
		"spells": ch.get("spells", []), "answer": 0, "weapon": int(player.weapon_id),
		"minutes": KFGame.minutes, "exp": int(ch.get("exp", 0)), "chosen": chosen, "buttons": 0,
		"bind_use": KFPad.binding[KFPad.USE] if not KFPad.binding.is_empty() else 0}
	var calls := KFTalk.hook(lv, a, w)
	# level 3's arm 1 stores every button but USE's into buttons (0x801b265c)
	# once smith_choose has answered, so that nothing but USE comes in as a
	# press the next frame
	if int(w["buttons"]) != 0 and not (not again and calls.has(["choose"]) and not talking.is_empty()):
		player.buttons_now = int(w["buttons"])
	if not again and calls.has(["choose"]) and not talking.is_empty():
		# smith_choose, asked in the middle of the arm: the call held (-2)
		# until it answers, then the arm again with the answer (_choose_back)
		talking["wait"] = true
		choosing = [lv, a]
	for k in list.size():
		if list[k] == null:
			continue
		if int(w["cats"][k]) != int(cats[k]):
			list[k]["cat"] = int(w["cats"][k])
		if int(w["floors"][k]) != int(floors[k]):
			list[k]["floor"] = int(w["floors"][k])
	for k in objs.size():
		var o = objs[k]
		if o == null or before[k] == null:
			continue
		for f in ["lock", "state", "b39", "op", "b0", "b3f", "scale"]:
			if int(o.get(f, -1)) != int(before[k].get(f, -1)):
				_write_view(k, o)
				break
	var recalc := false
	for call in calls:
		match str(call[0]):
			"sound_key_fits":
				KFAudio.get_audio().play_2d(0x10, 0x64)
			"give":
				gifts.append(int(call[1]))
			"stamp":
				var dn := get_node_or_null("../Doors")
				if dn:
					dn.stamp_rect(int(call[1]), int(call[2]), int(call[3]), int(call[4]),
						int(call[5]), int(call[6]), int(call[7]), int(call[8]), int(call[9]))
			"equip_weapon":
				player.equip_weapon(int(call[1]))
			"equip_armour":
				player.equip_armour(int(call[1]), int(call[2]))
			"recalc":
				recalc = true
			"announce":
				KFMessages.announce(int(call[1]))
			"light":
				_light(call)
	if recalc:
		player.recalc_stats()
	KFInfo.note("talk: level %d's entry 4, arm %d: %s" % [lv, a, str(calls)])


# object_give(0, t) (0x8005db30) for a level's gift: a new object of type t
# in the gold ring -- find_free_slot(0x15e, 10, drop_count_gold), which
# object_give does not count up, nor does it write the record's +0x3c --  +0 2,
# opcode 0xff, +0x38 0xff, its angles 0, at the player's place 0x400 up and
# 0x400 out along the view's yaw (0x801aec5e) less 0xc00; then the flight to
# the eye as any thing's (_give), and the thing left lying where it was made
# if it is put back. The model is the type's drop template when the level has
# one (as a drop's); the new record's +0xe starts 0.
# @orig game:0x8005db30 object_give  status:verified -- the new object's set-up (a0 0; gift_place, gift_record): tools/against.py, 600 of 600 whole runs of the game's own over levels 0, 1, 7 and 14, things and gifts, each frame's record and pitch, the pack, the gold and the banners; the slot is free_slot's, the model the drop's template
func _gift(t: int) -> void:
	var made := free_slot(0x15E, int(counters[0x15E]))
	if made < 0:
		return
	if rows.has(made):
		var old = rows[made].get("node")
		if old:
			(old as Node).queue_free()
		slots.erase(made)
	var c: KFCollision = player.coll
	var tr: Dictionary = templates[t]["row"] if templates.has(t) else {}
	var r := {"slot": made, "cls": 0x40, "type": t, "kind": int(tr.get("kind", 0)),
		"reach": int(tr.get("reach", 0)), "top": int(tr.get("top", 0)),
		"c": int(tr.get("c", 0)), "e": int(tr.get("e", 0)), "lock": FREE, "b0": 2, "b1": 0x80,
		"bias": 0, "inside": 0, "op": 0xFF, "state": 0, "vel": 0, "rest": 0, "angles": [0, 0, 0],
		"skin": {}, "model": 0,
		"pos": gift_place(c, Vector3i(player.gx, player.gy, player.gz), int(player.seen[1]))}
	r["node"] = null
	if templates.has(t) and templates[t]["node"]:
		var tn: Node3D = templates[t]["node"]
		var nd := tn.duplicate() as Node3D
		nd.name = "k%03d" % made
		tn.get_parent().add_child(nd)
		r["node"] = nd
	rows[made] = KFObjRec.wrap(made, r)
	gift_record(made, t, r["pos"])
	slots.append(made)
	slots.sort()
	KFInfo.note("gift: type %d made in slot %d" % [t, made])
	if not _give(rows[made], -2, true):
		KFInfo.note("gift: type %d not given" % t)


# Where object_give puts a thing it makes: 0x400 up from the player and 0x400
# out along the facing (0x801aec5e) less 0xc00.
# @orig game:0x8005dbe4 object_give+0xb4  status:verified -- through tools/against.py's object_give, 600 of 600 whole runs of the game's own
static func gift_place(c: KFCollision, player: Vector3i, facing: int) -> Vector3i:
	var yaw := KFWeapon.s16(facing) - 0xC00
	return Vector3i(player.x + ((c.game_cos(yaw) << 10) >> 12), player.y - 0x400,
		player.z + ((c.game_sin(yaw) << 10) >> 12))


# The record of a thing object_give makes: init_object_record's, the type,
# +0 2, opcode 0xff, +0x38 0xff, the angles 0 and the place.
# @orig game:0x800448b8 init_object_record  status:verified -- through the same runs, every byte of the record
static func gift_record(k: int, typ: int, pos: Vector3i) -> void:
	for w in [[0, 1, 2], [1, 1, 0x80], [2, 1, 0], [4, 1, 0xFF], [5, 1, 0xFF], [6, 2, typ], [0xA, 2, 0],
			[0xE, 2, 0], [0x10, 2, 0], [0x24, 2, 0], [0x26, 2, 0], [0x28, 2, 0], [0x2C, 2, 0x1000],
			[0x2E, 2, 0x1000], [0x30, 2, 0x1000], [0x38, 1, 0xFF], [0x14, 4, pos.x], [0x18, 4, pos.y],
			[0x1C, 4, pos.z], [0x20, 4, 0]]:        # +0x20 player_pos' fourth word, which nothing sets
		KFObjTable.put(k, int(w[0]), int(w[1]), int(w[2]))


# use_item (0x8005cbe0) for the thing `id` (godot/useitem.gd): the world
# as the routine reads it, out of the port -- the player, the block, the
# pack and the figures, every object as it is now (views) and the awake
# creatures and their categories -- the routine over it, and what it did,
# back: the locks, states and places it wrote into whatever keeps them, the
# categories into actors.gd, then its calls acted out: a creature handed a
# thing talks (script_interpreter, one call). actor_skip_mask is 4 there
# (player_controller's, 0x80031004) and current_actor_index 200, as
# actor_tick_driver's pass leaves it (0x80053040), current_actor none
# (actor_select(0)). The warp goes to crossing.gd.
# @port engine -- the world handed to KFUseItem.run and its calls acted out
func use_item(id: int) -> void:
	var c: KFCollision = player.coll
	if KFUseItem.warps.is_empty():
		KFUseItem.load_from()
	var ch: Dictionary = player.character
	var objs := views()
	var before := []
	for o in objs:
		before.append(null if o == null else (o as Dictionary).duplicate())
	var block: Array = KFGame.block
	var w := {"pos": [player.gx, player.gy, player.gz], "pitch": int(player.pitch),
		"facing": KFWeapon.s16(int(player.facing)), "layer": int(player.layer),
		"block": int(block[0]) if not block.is_empty() else player._level(),
		"busy": 0, "pending": 0xFF, "inv": player.inventory,
		"skills": ch.get("grow", [0, 0, 0, 0, 0]), "stat36": int(ch.get("stat36", 20)),
		"wis": int(ch.get("wis", 0)), "b578": int(player.bonus[2]),
		"drops": int(counters[0x15E]), "spells": ch.get("spells", []),
		"flags": KFTalk.flags, "objects": objs, "creatures": _awake(),
		"overlay": player._level(), "skip_mask": 4, "cur_index": 200}
	var an := get_node_or_null("../Actors")
	var list: Array = an.get("actors") if an != null and an.get("actors") != null else []
	var cats := []
	for k in 200:
		cats.append(0xFF if k >= list.size() or list[k] == null else int(list[k]["cat"]))
	w["cats"] = cats.duplicate()
	var calls := KFUseItem.run(w, id, c)
	for k in list.size():
		if list[k] != null and int(w["cats"][k]) != int(cats[k]):
			list[k]["cat"] = int(w["cats"][k])
			KFInfo.note("use: creature %d now of category %d" % [k, int(w["cats"][k])])
	ch["stat36"] = int(w["stat36"])
	ch["wis"] = int(w["wis"])
	player.bonus[2] = int(w["b578"])
	counters[0x15E] = int(w["drops"])
	for k in objs.size():
		var o = objs[k]
		if o == null:
			continue
		if o.get("made", false):
			KFLevelIn.init_record({"mem": {}, "objtable": true}, k)
			KFObjTable.put(k, 0x38, 1, int(o["lock"]))
			KFObjTable.put(k, 0x3C, 2, int(o["h3c"]))       # find_free_slot's
			_new_key(k, int(o["type"]))
			if int(o["b0"]) != 0:                # level 17's thing: up, at its place
				rows[k]["b0"] = int(o["b0"])
				rows[k]["pos"] = Vector3i(int(o["x"]), int(o["y"]), int(o["z"]))
				rows[k]["angles"] = [0, int(o["yaw"]) & 0xFFFF, 0]
				rows[k]["bias"] = -0x64 & 0xFFFF
			KFInfo.note("use: an object made in slot %d, type 0x%x" % [k, int(o["type"])])
			continue
		if before[k] == null:
			continue
		for f in ["lock", "state", "b39"]:
			if int(o[f]) != int(before[k][f]):
				_write_view(k, o)
				break
	var recalc := false
	var warp := {}
	var frames := []
	for call in calls:
		# a level's own entry 2 that draws frames (levels 4, 8 and 17): its
		# calls from the first such on -- the banner and clear_movement_state
		# after them among them -- wait for those frames, as in the game
		if str(call[0]) in ["flash", "tint", "fly", "scene", "look", "light_reset",
				"light_step", "frame_e14", "gone"] or not frames.is_empty():
			frames.append(call)
			continue
		match str(call[0]):
			"sound_key_fits":
				KFAudio.get_audio().play_2d(0x10, 0x64)
			"announce":
				KFMessages.announce(int(call[1]))
			"light":
				_light(call)
			"load_entry":
				var d = get_node_or_null("../UI/Document")
				if d != null and d.open(int(call[2]) - 0x96):
					reading = d
					resume = -1
					KFGame.modal = true
				KFInfo.note("use: item %d shows ITEM.T %d" % [id, int(call[2])])
			"put_key":
				for pd in pedestals:
					if int(pd["slot"]) == int(call[1]):
						_put_key(pd, int(call[2]))
				KFInfo.note("key: item %d put on the pedestal in slot %d" % [int(call[2]), int(call[1])])
			"recalc":
				recalc = true
			"warp":
				warp = KFUseItem.warp_plan(int(call[1]), KFGame.block if not KFGame.block.is_empty()
					else [player._level(), player._level(), player._level(), player._level(),
						player._level()], int(player.pitch))
				KFInfo.note("use: item %d, warp record %d: %s" % [id, int(call[1]), str(warp)])
			"talk":
				var k := int(call[1])
				if k < list.size() and list[k] != null:
					_talk(list[k], false)
				KFInfo.note("use: item %d handed to creature %d" % [id, k])
			"statue":
				if an != null and an.has_method("statue_scene"):
					an.statue_scene(int(call[1]))
				KFInfo.note("use: item %d wakes the statue in slot %d" % [id, int(call[1])])
			"clear":
				player.clear_movement()
	if recalc:
		player.recalc_stats()
	if not frames.is_empty():           # a level's own entry 2's frames (4's, 8's, 17's)
		fountain = {"w": {}, "queue": frames, "frames": [], "flashes": 0, "healed": true,
			"resume": -1}
		KFGame.modal = true
	KFInfo.note("use: item %d, %s" % [id, "answered" if int(w["answer"]) else "nothing happens"])
	if not warp.is_empty():
		var cr := get_node_or_null("../Crossing")
		if cr:
			cr.warp(warp)


# Every object as use_item's find_object and its arms see it, slot by slot:
# lootNN.json's find rows, over them what this file, doors.gd and the
# pedestals keep now -- a thing made or taken, a lock turned, a door's yaw,
# a thing's +0 (which this left at the first frame's until the object table
# came to be kept from it: a thing out of its chest stayed hidden there).
# @port helper -- the port's objects as KFUseItem's world rows
func views() -> Array:
	var out := []
	out.resize(396)
	for k in finds:
		var f: Array = finds[k]
		out[k] = {"slot": k, "cls": int(f[1]), "type": int(f[2]), "x": int(f[3]),
			"y": int(f[4]), "z": int(f[5]), "yaw": KFWeapon.s16(int(f[6])), "height": int(f[7]),
			"reach": int(f[8]), "top": int(f[9]), "op": int(f[10]) if f.size() > 10 else 0xFF,
			"state": 0, "lock": int(f[11]) if f.size() > 11 else 0xFF,
			"b39": int(f[12]) if f.size() > 12 else 0xFF, "h3a": int(f[13]) if f.size() > 13 else 0xFFFF,
			"h3c": 0, "b0": int(f[14]) if f.size() > 14 else 0,
			"b40": int(f[15]) if f.size() > 15 else 0xFF,
			"b3d": int(f[16]) if f.size() > 16 else 0xFF,
			"b3f": int(f[17]) if f.size() > 17 else 0xFF, "clk": 0,
			"b1": KFObjTable.u8(k, 1), "ha": KFObjTable.u16(k, 0xA),
			"b3e": int(f[20]) if f.size() > 20 else 0xFF}
		if f.size() > 19:
			out[k]["state"] = int(f[18])
			out[k]["h3c"] = int(f[19]) & 0xFF | int(out[k]["b3d"]) << 8
	for k in rows:
		var r = rows[k]
		var p: Vector3i = r["pos"]
		if out[k] == null:
			out[k] = {"slot": k, "cls": int(r["cls"]), "reach": int(r["reach"]),
				"top": int(r["top"]), "yaw": 0, "height": 0, "op": int(KFObjRec.val(r, "op", 0xFF)),
				"b39": 0xFF, "h3a": 0xFFFF, "b0": 0, "b40": 0xFF, "b3d": 0xFF, "b3f": 0xFF,
				"clk": 0}
		out[k]["type"] = int(r["type"])
		out[k]["b0"] = int(r["b0"])          # a thing's +0 moves (object_mode); the find row's is the first frame's
		out[k]["x"] = p.x
		out[k]["y"] = p.y
		out[k]["z"] = p.z
		out[k]["lock"] = int(KFObjRec.val(r, "lock", 0xFF))
		out[k]["state"] = int(KFObjRec.val(r, "state", 0))
		# a thing's count, the halfword spawn wrote: read whole, or this view,
		# laid back over the table every frame, takes its top byte off
		out[k]["h3c"] = KFObjTable.u16(k, 0x3C)
		out[k]["b3d"] = KFObjTable.u8(k, 0x3D)
		if r.has("ring"):
			out[k]["b39"] = int(r["ring"])
		if r is KFObjRec:
			# the record is the table's own: what its arm keeps there -- the
			# lid's spring, the seal's count, a bobbing thing's height, the
			# clock -- handed back as it stands, not as the placement had it
			_as_table(out[k], k)
	for pd in pedestals:
		var k := int(pd["slot"])
		if out[k] == null:
			continue
		_as_table(out[k], k)
		out[k]["lock"] = int(pd["lock"])
		out[k]["state"] = int(pd["state"])
	for k in door_slots:
		if out[k] != null:
			_as_table(out[k], k)
			out[k]["state"] = KFObjTable.u16(k, 8)
			out[k]["lock"] = KFObjTable.u8(k, 0x38)
	for k in held_locks:
		if out[k] == null or door_slots.has(k):
			continue
		out[k]["op"] = int(held_locks[k]["op"])
		out[k]["state"] = int(held_locks[k]["state"])
		out[k]["lock"] = int(held_locks[k]["lock"])
		for key in ["b3f", "b1", "ha", "b0", "b39", "scale"]:
			if held_locks[k].has(key):
				out[k][key] = int(held_locks[k][key])
	return out


# Slot k's row of views() as its record stands, for one the table itself keeps.
# @port helper -- a world row's bytes out of the table
static func _as_table(o: Dictionary, k: int) -> void:
	o["yaw"] = KFObjTable.s16(k, 0x26)          # a thing made here has no find row to say it
	o["height"] = KFObjTable.u16(k, 0xC)
	for q in [["b1", 1, 1], ["ha", 0xA, 2], ["b39", 0x39, 1], ["h3a", 0x3A, 2],
			["b3e", 0x3E, 1], ["b3f", 0x3F, 1], ["b40", 0x40, 1]]:
		o[q[0]] = KFObjTable.u8(k, q[1]) if q[2] == 1 else KFObjTable.u16(k, q[1])


# What use_item wrote of an object, into what keeps it: a pedestal's lock,
# state and place in the ring, a chest's or a thing's lock and state, a
# door's, a lift's, a gate's or a wall's lock and state (doors.gd), and for
# an object the port does not move, its held lock.
# @port helper -- a world row's lock, state and +0x39 back where the port keeps them
func _write_view(k: int, o: Dictionary) -> void:
	for pd in pedestals:
		if int(pd["slot"]) == k:
			pd["lock"] = int(o["lock"])
			pd["state"] = int(o["state"])
			pd["ring"] = int(o["b39"])
			return
	if rows.has(k):
		rows[k]["lock"] = int(o["lock"])
		rows[k]["state"] = int(o["state"])
		if rows[k].has("ring"):
			rows[k]["ring"] = int(o["b39"])
		return
	if door_slots.has(k):
		KFObjTable.put(k, 0x38, 1, int(o["lock"]))
		KFObjTable.put(k, 8, 2, int(o["state"]))
		return
	var g = _gate_of(k)
	g["lock"] = int(o["lock"])
	g["state"] = int(o["state"])
	g["b3f"] = int(o.get("b3f", 0xFF))
	if o.has("b1"):
		g["b1"] = int(o["b1"])
		g["ha"] = int(o["ha"])
	if lever_rows.has(k) or trap_rows.has(k):
		g["op"] = int(o["op"])
		g["b0"] = int(o["b0"])
		g["b39"] = int(o["b39"])
		g["scale"] = int(o["scale"])


# The awake creatures as use_item's truth glass and the levels' entry 2 look
# at them: [slot, +0xe, +0x28, x, y, z, its model (+1), the floor it stands
# on (+3), radius (+0x1c), height (+0x1e), a follower's leader (+0x22), the
# height a follower stands above it (+0x26), and the point actor_spot_taken
# asks it at (actors.gd asked_at: a vertex's place for flag 0x400000)].
# @port helper -- actors.gd's awake creatures, as sub_8004d3c4's and actor_spot_taken's list
func _awake() -> Array:
	var out := []
	var an := get_node_or_null("../Actors")
	if an == null or an.get("actors") == null:
		return out
	var list: Array = an.get("actors")
	for k in list.size():
		var a = list[k]
		if a == null or int(a.get("st", 0)) != 1:
			continue
		var at: Vector3i = an.asked_at(a) if an.has_method("asked_at") else Vector3i(int(a["px"]), int(a["py"]), int(a["pz"]))
		out.append([k, int(a.get("op", 0)), int(a.get("eflags", 0)), int(a["px"]), int(a["py"]),
			int(a["pz"]), int(a.get("model", 0)), int(a.get("floor", 0)), int(a.get("radius", 0)),
			int(a.get("height", 0)), int(a.get("leader", -1)), int(a.get("h", 0)), at.x, at.y, at.z])
	return out


# 0x80046608: a key tried on an object, by its opcode -- the doors 0..5 and
# 0x1b while they stand still, the chests 6..8 and 0x17, 0x18, 0x1a ask their
# lock: 0xfe or 0xff already open (2), the key's own number opens it (1, the
# lock 0xff), anything else wrong (3); 0xf, 0x11 and 0xa7 are wrong whatever
# the key (4); the rest are not for keys (0).
# @orig game:0x80046608 key_test  status:verified -- tools/routines.py key_test_cases, 600 of 600 calls of the game's own over strewn opcodes, states, locks and keys, the answer and the lock after; the self-test
static func key_test(r, kind: String, key: int) -> int:
	var op := int(r["op"])
	if op == 0x11 or op == 0xF or op == 0xA7:
		return 4
	var asks := op in [6, 7, 8, 0x17, 0x18, 0x1A]
	if op <= 5 or op == 0x1B:
		if int(KFObjRec.val(r, "state", 0)) != 0:
			return 0
		asks = true
	if not asks:
		return 0
	var lock := int(r["tail"][0]) if kind != "lock" else int(r["lock"])
	if lock >= 0xFE:
		return 2
	if lock != key:
		return 3
	if kind != "lock":
		r["tail"][0] = 0xFF
	else:
		r["lock"] = 0xFF
	return 1


# pedestal_put_key (0x8005c7e8): the first free slot of the ring 380..395 --
# find_free_slot with no count, so never the oldest -- gets the key's type
# and +0x38 0, and the pedestal's +0x39 its place in the ring. The object is
# a copy of the key's hidden qNNN node; object_use_state places it.
# @orig game:0x8005c7e8 pedestal_put_key  status:verified -- silv1 to silv2 (tools/chests.py): the ring's first slot, free before, holds the key's type after, and the pedestal's +0x39 names it
func _put_key(pd, item: int) -> void:
	var made := -1
	for i in KEY_RING_SIZE:
		if not rows.has(KEY_RING + i) or int(rows[KEY_RING + i]["type"]) == GONE:
			made = KEY_RING + i
			break
	if made < 0:
		return
	pd["ring"] = made - KEY_RING
	KFObjTable.put(made, 0x38, 1, 0)
	_new_key(made, item)


# A key's own object in `slot`: its type the key's, and what the game does not
# keep in a record -- a copy of the key's hidden qNNN node; what was in the
# slot before goes. The record's other bytes are the caller's, or stay as the
# slot's last thing left them: init_object_record itself passes over +8,
# +0x14..+0x20, +0x2a, +0x39..+0x3b and +0x3e on, and pedestal_put_key does
# not call it. object_use_state places the key.
# @port helper -- the row and the node of a key put on a pedestal
func _new_key(slot: int, item: int) -> void:
	if rows.has(slot):
		var old = rows[slot].get("node")
		if old:
			(old as Node).queue_free()
		slots.erase(slot)
	var tp: Dictionary = key_templates.get(item, {})
	var t: Dictionary = tp.get("row", {})
	var r := {"slot": slot, "cls": 0x40, "type": item, "kind": int(t.get("kind", 0)),
		"reach": int(t.get("reach", 0)), "top": int(t.get("top", 0)),
		"c": int(t.get("c", 0)), "e": int(t.get("e", 0)), "skin": {}, "model": 0,
		"link": 0, "node": null}
	var tn = tp.get("node")
	if tn:
		var nd := (tn as Node3D).duplicate() as Node3D
		nd.name = "k%03d" % slot
		(tn as Node3D).get_parent().add_child(nd)
		r["node"] = nd
	rows[slot] = KFObjRec.wrap(slot, r)
	slots.append(slot)
	slots.sort()


# One frame of opcode 0x18's arm (0x8004aeb8) on a pedestal `p` with its key
# (the object in slot 380 + its +0x39, or null) and the object its tail[3]
# names, `gate`. A pedestal not at state 0 whose key is gone -- taken, its
# type 0xff -- goes back to state 0 with the lock 0xff, and the gate loses
# its mask (tail[5], or tail[2] when that is 0xff); then object_use_state,
# and on the frame the key comes to rest the gate's lock takes tail[2]. True
# on that frame. tools/chests.py pedestal_step.
# @orig game:0x8004aeb8 object_interpreter+0x3ea8  status:verified -- 72 of 72 frames of the game's own arm, run over silv1 by tools/mipsrun.py (three pedestals, to rest and the key taken), as tools/chests.py pedestal_step, whose end silv2 holds; 72 of 72 over level 23 with the corridor's key, whose height it writes (gp+0x10e), and Silviera's after it; `pending_level` 23 during a change is not asked, the port's levels changing at once; the self-test this to it
static func pedestal_step(p, key, gate, c: KFCollision, lv := -1) -> bool:
	var t: Array = p["tail"]
	if key != null and int(key["type"]) == CORRIDOR_KEY and lv == CORRIDOR_LEVEL:
		key_end[1] = CORRIDOR_REST
	if int(p["state"]) != 0 and key != null and int(key["type"]) == GONE:
		p["lock"] = FREE
		p["state"] = 0
		var mask := int(t[5]) if int(t[5]) != 0xFF else int(t[2])
		gate["lock"] = int(gate["lock"]) & ~mask & 0xFF
	if key == null or not use_state(p, key, c):
		return false
	gate["lock"] = int(gate["lock"]) | int(t[2])
	return true


# object_use_state (0x80046914) as the pedestals' arms call it, with their
# two vectors -- Silviera's (0x8009c318, 0x8009c320), Orladin's (0x8009c328,
# 0x8009c330) -- and 0 and 20. At state 0 with a lock other than 0xff the
# key is set up -- init_object_record, opcode 0x70, the pedestal's +0, +1
# 0x80, the pedestal's slot at its +0x40 and its yaw, Orladin's key (0x88)
# lying on its side (+0x24 0x400) -- the count 19 if the key's +0x38 is not
# 0, else 0, and state 1; and in the same call, as at state 1, the count goes
# up and the key stands at the pedestal plus fixed_madd from `from` to `to`,
# both turned by the pedestal's angles, count / 20 of the way. At 20 the
# key's +0x38 is 0xff, free to take, the state 0x63, and the answer true.
# @orig game:0x80046914 object_use_state  status:verified -- tools/worldframe.py --only item, before free pedestals of the four kinds with their keys in the pack, seed 0x51: 6849 of 6849 frames over levels 4, 7, 12, 14, 15, 16, 17 and 23, every byte of the pedestal's record and the key's; and as tools/chests.py and tools/seals.py have it, 144 and 3240 frames of the game's own arms; its fifth argument, which every caller gives 0, is not taken, and the sound's test is of KFGame.level_change_busy, 0 in the port
static func use_state(p, key, c: KFCollision,
		from: Array = KEY_START, to: Array = key_end) -> bool:
	if int(p["state"]) == 0:
		if int(p["lock"]) == FREE:
			return false
		p["n"] = KEY_FRAMES - 1 if int(key["lock"]) != 0 else 0
		p["state"] = 1
		var kt := int(key["type"])
		key["op"] = KEY_OP
		key["b0"] = int(p["b0"])
		key["b1"] = 0x80
		key["sx"] = 0x1000
		key["sy"] = 0x1000
		key["sz"] = 0x1000
		key["counter"] = 0
		key["spring"] = int(p["slot"])
		key["link"] = int(p["slot"])
		key["bias"] = 0
		if kt == 0x85:
			key["bias"] = -0xDC & 0xFFFF
		elif kt == ORLADIN_KEY:
			key["bias"] = 0x64
		key["angles"] = [0x400 if kt == ORLADIN_KEY else 0, int(p["angles"][1]), 0]
		key["b2"] = 0
		key["b5"] = 0xFF
		key["fade"] = 0
	if int(p["state"]) != 1:
		return false
	p["n"] = (int(p["n"]) + 1) & 0xFF
	var t: int = (int(p["n"]) << 12) / KEY_FRAMES
	var ang: Array = p["angles"]
	var a: Array = KFWeapon.vec_rotate(c, int(ang[0]), int(ang[1]), int(ang[2]), from)
	var b: Array = KFWeapon.vec_rotate(c, int(ang[0]), int(ang[1]), int(ang[2]), to)
	var at: Vector3i = p["pos"] if p.has("pos") else Vector3i(int(p["x"]), int(p["y"]), int(p["z"]))
	key["pos"] = Vector3i(KFCreatureAI.lerp_fixed(int(a[0]), int(b[0]), t) + at.x,
		KFCreatureAI.lerp_fixed(int(a[1]), int(b[1]), t) + at.y,
		KFCreatureAI.lerp_fixed(int(a[2]), int(b[2]), t) + at.z)
	if int(p["n"]) < KEY_FRAMES:
		return false
	if int(KFGame.level_change_busy) == 0:
		heard.append([int(KFObjRec.val(key, "slot", -1)), 0x12])
	key["lock"] = FREE
	p["state"] = AT_REST
	return true


# @port helper -- a pedestal's frame: its key out of the rows, its gate out of doors.gd
func _pedestal(p) -> void:
	var ring := int(p["ring"])
	var key = rows.get(KEY_RING + ring) if ring < KEY_RING_SIZE else null
	if int(p["op"]) == KFTeleports.PEDESTAL_OP:
		if ichrius_step(p, key, player.coll):
			for k in teleports:
				_gate_of(k)["b1"] = 0x81
				fired[k] = 0
			KFInfo.note("pedestal: Ichrius' key rests on slot %d, and the %d teleports wake" % [
				int(p["slot"]), teleports.size()])
		return
	var gate = _gate_of(int(p["tail"][3]))
	var was := int(p["state"])
	if pedestal_step(p, key, gate, player.coll, int(KFGame.level)):
		KFInfo.note("pedestal: the key stands on slot %d, and the lock of slot %d is %d" % [
			int(p["slot"]), int(p["tail"][3]), int(gate["lock"])])
	elif was != 0 and int(p["state"]) == 0:
		KFInfo.note("pedestal: the key is gone from slot %d, and the lock of slot %d is %d" % [
			int(p["slot"]), int(p["tail"][3]), int(gate["lock"])])


# Level 7's entry 9 on its pedestal (opcode 0xa7, which object_interpreter
# hands to the level): object_use_state with the overlay's two vectors, 0
# and twenty frames. True on the frame the key comes to rest, when the
# caller wakes every teleport (+1 0x81, +0x40 0); use_answer 1 is not kept.
# @port helper -- level 7's entry 9 (overlay 0x801e87d0, reached through object_interpreter+0x44a4, whose marker lake.gd carries) on loot.gd's rows: tools/teleports.py pedestal_step, which 1440 of 1440 frames of the game's own arm, object_use_state and the overlay hold
static func ichrius_step(p, key, c: KFCollision) -> bool:
	if key == null:
		return false
	return use_state(p, key, c, KFTeleports.KEY_START, KFTeleports.KEY_END)


# Opcode 0xe8 for the teleport in slot k, one of level 7's (KFTeleports.arm),
# over the port's bytes on a frame the player stands in it or it has fired
# (+0x40 1, back to 0 as the player steps out), and what it did acted: the two screen_captures on either side (KFCapture,
# which keeps the frame drawn before the player moves and holds the world
# through its frames), the player at the place, on its layer and facing its
# way, put on the terrain (place_on_terrain). Not acted: grid_mark; +0xa,
# the clock, and +1 are not drawn. An 0xe7, which no level places, runs
# KFTeleports.fade_arm instead, and its fades are not acted.
# @port engine -- a teleport's arm over the port's bytes
func teleport_arm(k: int) -> void:
	if int(fired.get(k, KFObjTable.u8(k, 0x40))) != 1 and not KFObjects.player_in_rect(
			player.gx, player.gz, KFObjTable.u8(k, 0x38), KFObjTable.u8(k, 0x39),
			KFObjTable.u8(k, 0x3A), KFObjTable.u8(k, 0x3B)):
		return
	var lv: int = player._level()
	KFTalk.load_level(lv)
	var w := _bytes()
	var m: Dictionary = w["m"]
	KFLevelIn.wr(m, KFTeleports.LAYER, int(player.layer), 2)
	KFLevelIn.wr(m, KFTeleports.FACING, int(player.facing), 2)
	var offs := [int(player.tilt[1]), int(player.scene_tilt[1]), 0]
	for i in 3:
		KFLevelIn.wr(m, int(KFTeleports.YAW_OFFSETS[i]), offs[i], 2)
	if KFObjTable.u8(k, 4) == KFTeleports.FADE_OP:
		KFTeleports.fade_arm(m, k)
	else:
		KFTeleports.arm(m, k)
	_bytes_back(w)
	var dirs := []
	for c in m["calls"]:
		if str(c[0]) == "capture":
			dirs.append(KFTicks.s32(int(c[1])))
	if not dirs.is_empty():             # the frame kept before the player moves
		var cap := get_node_or_null("../Capture") as KFCapture
		if cap == null:
			cap = KFCapture.new()
			cap.name = "Capture"
			get_parent().add_child(cap)
		cap.play(dirs)
	for c in m["calls"]:
		if str(c[0]) == "place":        # the arm takes the player's mark off and place_player_on_terrain lays it again
			player.gx = KFTicks.s32(KFLevelIn.rd(m, KFTriggers.PLAYER_POS, 4))
			player.gz = KFTicks.s32(KFLevelIn.rd(m, KFTriggers.PLAYER_POS + 8, 4))
			player.layer = KFLevelIn.rd(m, KFTeleports.LAYER, 2)
			player.facing = KFLevelIn.rd(m, KFTeleports.FACING, 2) & 0xFFF
			player.seen[1] = KFWeapon.s16(KFLevelIn.rd(m, KFTeleports.VIEW_YAW, 2))      # what is cast in this very frame looks by it
			player.rotation.y = float(player.facing) * TAU / 4096.0
			player.place_on_terrain()
			KFInfo.note("teleport: to cell (%d, %d), facing 0x%x" % [player.gx >> 11,
				player.gz >> 11, int(player.facing)])


# @port helper -- the slot a pedestal's tail[3] names, from the pedestal's slot (a key's +0x40)
func _pedestal_target(slot: int) -> int:
	for pd in pedestals:
		if int(pd["slot"]) == slot:
			return int(pd["tail"][3])
	return -1


# The object in `slot` as the dictionary that holds its lock: a gate of
# doors.gd's, or one kept here for anything else a pedestal names.
# @port helper -- the object a pedestal serves, by slot
func _gate_of(slot: int):
	var dn := get_node_or_null("../Doors")
	if dn:
		for d in dn.doors + dn.lifts + dn.gates + dn.walls:
			if int(d["slot"]) == slot:
				return d
	if not held_locks.has(slot):
		var f: Array = finds.get(slot, [])
		held_locks[slot] = {"op": int(f[10]) if f.size() > 11 else 0xFF,
			"state": int(f[18]) if f.size() > 18 else 0,
			"lock": int(f[11]) if f.size() > 11 else 0xFF}
	return held_locks[slot]


# object_give (0x8005db30) up to its own frames: not a thing whose +0x38 is
# not 0xff; gold counted at once; anything else starts the flight. True when
# the walk is to wait for it.
# @orig game:0x8005db30 object_give  status:verified -- whole, through give_test, give_start, give_step and _decide: tools/against.py, 600 of 600 whole runs of the game's own over levels 0, 1, 7 and 14, things and gifts, each frame's record and pitch, the pack, the gold and the banners
func _give(r, at: int, gift := false) -> bool:
	var g = {}
	if int(r["op"]) == KEY_OP and int(r["type"]) in PEDESTAL_KEYS:
		g = _gate_of(_pedestal_target(int(KFObjRec.val(r, "link", 0))))
	var how := give_test(r, int(player.facing), int(KFGame.level), g)
	if how == 0:
		return false
	if how == 1:
		KFMessages.announce(GOLD, int(r["inside"]))
		r["type"] = GONE
		player.gold += int(r["inside"])
		KFInfo.note("gold: %d from slot %d, %d in all" % [int(r["inside"]), int(r["slot"]), player.gold])
		return false
	# 0x801b2608 and 0x801b260a as the frame before left them: this frame's look is in
	# the pitch and the facing already, and not in the view yet
	give = give_start(r, Vector3i(player.gx, player.gy, player.gz), int(player.seen[0]),
		int(player.seen[1]) & 0xFFFF, player.coll)
	give["gift"] = gift
	give["resume"] = at + 1
	give["items"] = player.inventory
	KFInfo.note("take: item %d from slot %d flies to the eye -- USE takes it" % [
		int(r["type"]), int(r["slot"])])
	press = 0
	KFGame.modal = true
	return true


# What object_give does of the thing `r`: 0 nothing, 1 the gold counted, 2
# the flight. Not a thing whose +0x38 is not 0xff; a key standing on a
# pedestal (opcode 0x70) stays while `gate`, the object the pedestal serves,
# is a gate on the move (.L3); on level 7 a type 0x85 is taken only when the
# player faces it within 0x100 of the angle opposite its own (.L4).
# @orig game:0x8005dc5c object_give+0x12c  status:verified -- through tools/against.py's object_give, 600 of 600 whole runs of the game's own
static func give_test(r, facing: int, lv: int, gate) -> int:
	if int(r["lock"]) != FREE:
		return 0
	if int(r["kind"]) == GOLD_KIND:
		return 1
	if int(r["op"]) == KEY_OP and int(r["type"]) in PEDESTAL_KEYS:
		if int(KFObjRec.val(gate, "op", 0)) == 2 and int(KFObjRec.val(gate, "state", 0)) != 0:
			return 0
	elif int(r["type"]) == 0x85 and lv == 7:
		if not KFCreatureAI.facing_test(KFWeapon.s16(facing + 0x800), KFWeapon.s16(int(r["angles"][1])), 0x100):
			return 0
	return 2


# object_give's frames, a step at a time: give_start sets them up, and every
# call of give_step draws one -- the flight in (t = 0, 0x200 .. 0x1000), the
# spin, and on a press the turn back and the flight back, or on USE the flight
# away to the side. tools/chests.py give_frames is the same.
# @orig game:0x8005be28 object_give_point  status:verified -- the point ahead of the eye, and the one to the side: tools/routines.py give_point_cases, 400 of 400 calls of the game's own over strewn offsets, pitches, facings, dy, dz and places -- dy in the offset before the turn and again after it; the self-test
static func eye_point(c: KFCollision, player: Vector3i, pitch: int, facing: int,
		v: Array, dy: int) -> Vector3i:
	var r := KFWeapon.vec_rotate(c, KFWeapon.s16(-pitch), facing, 0, v)
	return Vector3i(int(r[0]) + player.x, int(r[1]) - EYE + dy + player.y,
		int(r[2]) + player.z)


# @port helper -- object_give's set-up: where it flies from and to, and the view's pitch
static func give_start(r, player: Vector3i, view_pitch: int, facing: int,
		c: KFCollision) -> Dictionary:
	var s7 := view_pitch & 0xFFF
	var s3 := 0
	if s7 >= 0x800:
		s3 = 0xFFF
	var a0: Array = (r["angles"] as Array).duplicate()
	return {"row": r, "c": c, "player": player, "facing": facing, "s7": s7, "s3": s3,
		"level": s3,
		"start": r["pos"], "a0": a0,
		"front": eye_point(c, player, s3, facing, [0, 0x1F4 + int(r["c"]),
			0x5DC + int(r["e"])], int(r["c"])),
		"a1": [0, (facing + 0x800) & 0xFFF, 0],
		"phase": 0, "t": 0, "pitch": s7, "taken": false,
		"e0": int(KFObjRec.val(r, "bias", 0)), "e1": KFObjTable.type_u16(int(r["type"]), 0x10)}


# object_lerp (0x8005bee0), object_give's flight: the place t / 0x1000 of
# the way from `from` to `to` (fixed_madd each axis, in the CPU's 32 bits)
# and the three angles the short way round (angle_lerp), each part only when
# its `from` is given -- the record's +0x14..+0x1c and +0x24, +0x26, +0x28.
# `r` a row or a KFObjRec: a thing object_give makes is the table's.
# @orig game:0x8005bee0 object_lerp  status:verified -- tools/against.py, 420 of 420 runs of the game's own over level 0: the place and the angles, either left out; the product not wrapped to 32 bits fails 17
static func object_lerp(r, from, to, a_from, a_to, t: int) -> void:
	if from != null:
		r["pos"] = Vector3i(madd32(from.x, to.x, t), madd32(from.y, to.y, t),
			madd32(from.z, to.z, t))
	if a_from != null:
		r["angles"] = [KFCreatureAI.angle_lerp(int(a_from[0]), int(a_to[0]), t),
			KFCreatureAI.angle_lerp(int(a_from[1]), int(a_to[1]), t), KFCreatureAI.angle_lerp(int(a_from[2]), int(a_to[2]), t)]


# fixed_madd (0x80017158) as the CPU does it: the difference, the product and
# the sum each wrapped to 32 bits, the shift arithmetic.
# @port helper -- fixed_madd in 32 bits, for object_lerp
static func madd32(a: int, b: int, t: int) -> int:
	return _w32((_w32(_w32(b - a) * t) >> 12) + a)


# @port helper -- a word sign-extended
static func _w32(v: int) -> int:
	v &= 0xFFFFFFFF
	return v - 0x100000000 if v >= 0x80000000 else v


# One frame of object_give. `pressed` says a button went down since the last
# frame, `use` that USE did. False when it has drawn its last frame.
# @orig game:0x8005dda4 object_give+0x274  status:verified -- the frames: the flight, the spin, the turn back and the flight out, 600 of 600 whole runs (tools/against.py)
static func give_step(g: Dictionary, use: int, pressed: bool) -> bool:
	var r = g["row"]
	while true:
		match int(g["phase"]):
			0, 1:                       # the flight in, then the spin
				if int(g["phase"]) == 1:
					r["bias"] = int(g["e1"]) & 0xFFFF      # 0x8005df98, before the pad is read
				if pressed:
					pressed = false
					_decide(g, use != 0)
					continue
				if int(g["phase"]) == 0:
					var t := int(g["t"])
					object_lerp(r, g["start"], g["front"], g["a0"], g["a1"], t)   # 0x8005df28
					r["bias"] = KFCreatureAI.approach(KFWeapon.s16(int(g["e0"])),
						KFWeapon.s16(int(g["e1"])), t >> 4) & 0xFFFF   # 0x8005df40, into +0xe
					g["pitch"] = KFCreatureAI.angle_lerp(int(g["s7"]), int(g["s3"]), t)
					g["t"] = t + FLIGHT
					if t + FLIGHT > 0x1000:
						g["phase"] = 1
				else:
					var ang: Array = r["angles"]
					ang[1] = (int(ang[1]) + SPIN) & 0xFFFF
					r["angles"] = ang
				return true
			2:                          # turning back to face the player
				var ang: Array = r["angles"]
				var want := (int(g["facing"]) + 0x800) & 0xFFF
				if KFCreatureAI.facing_test(int(ang[1]), want, TURN_TOL):
					ang[1] = want
					r["angles"] = ang
					_out(g, g["start"], g["a0"])
					continue
				ang[1] = (int(ang[1]) + TURN_BACK) & 0xFFF
				r["angles"] = ang
				return true
			3:                          # the flight out
				var t := int(g["t"])
				if t < 0:
					return false
				object_lerp(r, g["from"], g["to"], g["a_from"], g["a_to"], t)   # 0x8005e228
				r["bias"] = KFCreatureAI.approach(0 if bool(g["taken"]) else KFWeapon.s16(int(g["e0"])),
					KFWeapon.s16(int(g["e1"])), t >> 4) & 0xFFFF   # 0x8005e274
				g["pitch"] = KFCreatureAI.angle_lerp(int(g["s7"]), int(g["s3"]), t)
				g["t"] = t - FLIGHT
				return true
			_:                          # a gift with no room for it: gone, no frame more
				return false
	return false


# object_give's .L14: USE takes it if give_item has room -- arrows bring
# 4 to 9 more, light arrows 4 -- else, or for any other button, it goes back.
# A gift -- a thing object_give made itself -- any button takes, and with no
# room for it it is gone (.L23 to .L29), with no flight. Until 2026-12-25 it
# lay down before the player both ways.
# @orig game:0x8005dff0 object_give+0x4c0  status:verified -- the decision and give_item, the arrows' extra by the game's rand (KFRand): the same 600 runs, the level's entry 6 stood in for (items.gd's own check holds it)
static func _decide(g: Dictionary, use: bool) -> void:
	var r = g["row"]
	var take := false
	var gift := bool(g.get("gift", false))
	use = use or gift
	if use and g.has("items"):
		var items: KFItems = g["items"]
		take = items.give_item(int(r["type"]))
		if not take:
			KFMessages.announce(KFItems.FULL_MESSAGE)
		elif int(r["type"]) == ARROWS:
			var more := ((6 * KFRand.rand()) >> 15) + 4
			var n := int(items.a[ARROWS])
			items.a[ARROWS] = n + more if n < KFItems.CAP - more else KFItems.CAP
		elif int(r["type"]) == LIGHT_ARROWS:
			var n := int(items.a[LIGHT_ARROWS])
			items.a[LIGHT_ARROWS] = n + 4 if n < 0x5F else KFItems.CAP
	elif use and g.has("take"):
		take = bool(g["take"])             # the self-test says what give_item says
	if take:
		g["taken"] = true
		var pocket := eye_point(g["c"], g["player"], int(g["level"]), int(g["facing"]),
			[-0x1F4, 0x1F4, 0], 0)
		g["s3"] = int(g["pitch"])          # .L27 reads the view's pitch again
		_out(g, pocket, (r["angles"] as Array).duplicate())
	elif gift:
		g["taken"] = true
		g["phase"] = 4
	else:
		g["s3"] = int(g["pitch"])
		g["phase"] = 2


# @port helper -- the flight out, from `frm` (t = 0) to where it is (t = 0x1000)
static func _out(g: Dictionary, frm: Vector3i, a_from: Array) -> void:
	var r = g["row"]
	g["from"] = frm
	g["to"] = r["pos"]
	g["a_from"] = a_from.duplicate()
	g["a_to"] = (r["angles"] as Array).duplicate()
	g["t"] = 0x1000
	g["phase"] = 3


# object_give's end: a thing taken is gone (type 0xff); then
# clear_movement_state, and object_interact goes on with the next object
# unless a thing was taken -- then its walk is over and the level's entry 0
# runs (.L13 to .L46). A give the level's entry 0 made goes back to it, for
# the container's end and the slots after.
# @orig game:0x8005e284 object_give+0x754  status:verified -- tools/worldframe.py --only use and --only talk, 60 things taken or put back in 10 282 of 10 282 frames of the game's own loop over all 28 levels (framecheck.gd)
func _give_done() -> void:
	var r = give["row"]                  # a row, or a KFObjRec over the table
	var taken := bool(give["taken"])
	var resume := int(give["resume"])
	var entry0 := int(give.get("entry0", -1))
	KFInfo.note("take: slot %d %s" % [int(r["slot"]), "taken" if taken else "put back"])
	if taken:
		r["type"] = GONE
	give = {}
	KFGame.modal = false
	player.view_pitch = -1
	player._view()
	player.clear_movement()
	if entry0 >= 0:                       # the level's entry 0 goes on after the container
		_given(entry0)
		_entry0(entry0 + 1)
	elif resume < 0:                      # a level's gift resumes nothing but the talk it came in
		if talk_line != NO_LINE:
			KFGame.modal = true
			_talk_next()
	elif taken:                           # the walk ends at a thing taken: entry 0 (.L13)
		_entry0(0)
	else:
		_interact(resume, true)


# @port engine -- the nodes: a lid turned by its angles, a big chest posed by its counter, a thing shown while it is there
func _draw() -> void:
	for k in slots:
		var r = rows[k]
		var nd: Node3D = r["node"]
		if nd == null:
			continue
		nd.visible = int(r["b0"]) != 0 and int(r["type"]) != GONE
		if int(r["op"]) == 7:             # a tile of the grid's until it opens, its scale 0
			nd.visible = nd.visible and int(KFObjRec.val(r, "sx", 0x1000)) != 0
			if r.has("tiles"):
				(r["tiles"] as Node3D).visible = not nd.visible
		if not nd.visible:
			continue
		var p: Vector3i = r["pos"]
		var a: Array = r["angles"]
		var s := float(KFObjRec.val(r, "size", 1.0))
		nd.transform = Transform3D(game_basis(int(a[0]), (int(a[1]) + 0x800) & 0xFFF, int(a[2])).scaled(
			Vector3(s, s, s)), Vector3(p.x, -p.y, -p.z) / 1000.0)
		if int(r["op"]) == 7:
			if (r["skin"] as Dictionary).is_empty():
				if not KFAnim.models.has(int(r["model"])):
					KFAnim.load_from("res://anim%02d.json" % player._level())
				r["skin"] = KFAnim.skin(nd, int(r["model"]))
			if not (r["skin"] as Dictionary).is_empty():
				KFAnim.animate(r["skin"], int(r["b1"]), int(r["counter"]))
	if not give.is_empty():
		player.view_pitch = int(give["pitch"])
		player._view()


# The game's turn (0x800166f4: Ry . Rx . Rz) in Godot's axes, x kept and y
# and z flipped: F M F with F = diag(1, -1, -1) -- what tools/level3d.py's
# _rot3 and quaternion make, at run time; the objects, the effects and the
# creatures are drawn by it.
# @orig game:0x800166f4 matrix_from_angles  status:verified 300/300 -- tools/routines.py, the game's own over random angles and the quarter turns, within 0.002 of its fixed point (this is float); the self-test
static func game_basis(rx: int, ry: int, rz: int) -> Basis:
	var k := TAU / 4096.0
	var cx := cos(rx * k)
	var sx := sin(rx * k)
	var cy := cos(ry * k)
	var sy := sin(ry * k)
	var cz := cos(rz * k)
	var sz := sin(rz * k)
	# Rx . Rz, then Ry on the left
	var m := [
		[cz, -sz, 0.0],
		[cx * sz, cx * cz, -sx],
		[sx * sz, sx * cz, cx]]
	var g := [
		[cy * m[0][0] - sy * m[2][0], cy * m[0][1] - sy * m[2][1], cy * m[0][2] - sy * m[2][2]],
		m[1],
		[sy * m[0][0] + cy * m[2][0], sy * m[0][1] + cy * m[2][1], sy * m[0][2] + cy * m[2][2]]]
	var f := [1.0, -1.0, -1.0]
	var col := func(j: int) -> Vector3:
		return Vector3(f[0] * f[j] * g[0][j], f[1] * f[j] * g[1][j], f[2] * f[j] * g[2][j])
	return Basis(col.call(0), col.call(1), col.call(2))
