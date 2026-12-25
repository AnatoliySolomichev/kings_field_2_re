extends Node
# The doors that swing: object_interpreter's arm for opcode 1 (0x8004814c).
#
# load_object_placement gives each such door (class 0x01) opcode 1 and stamps
# its closed state into the grid: stamp_rect copies a w x h block of cells from
# a template the level keeps out of sight -- source (p[+0x13] + 1, p[+0x14]),
# destination (p[+0x11], p[+0x12]) -- so the doorway's collision shape is a wall.
# It also stores its yaw twice, at +0x26 and +0x42, and leaves +8, the state, 0.
#
# Pressing USE -- X, in the scheme the port starts with -- runs object_interact
# (0x8005e2d0), which asks find_object for
# the object in front and, for a door whose state is 0 and whose lock byte (+0x38)
# is 0xff -- or 0xfd or 0xfe, unless the type is 0xae -- sets the state to 1. Any
# other lock byte is a key or a message, and nothing here opens those. That
# walk is godot/interact.gd's, over the object table, which loot.gd runs; the
# state it writes comes back here through loot.gd _bytes_back.
#
# Then, once a frame, the arm (listing at 0x8004814c):
#
#   state 1:         state 2, counter 0, remember which way the player faces
#   counter < 0x20:  yaw += 0x20 -- a quarter turn in 32 frames; while the
#                    counter is under 0x15 and the player is in the swing, shove
#                    them 0x4c along the door's facing and set their speeds
#     counter 0x18:  stamp the open state, from the template one cell to the
#                    left of the closed one
#     counter 0x1f:  jump the counter to 0x118 -- twenty frames of standing open
#   counter 0x12c:   if anything stands in the doorway, stay here; otherwise stamp
#                    the closed state again (template two cells to the right of
#                    the open one) and start back
#   counter < 0x14c: yaw -= 0x20
#   after:           state 0, done
#
# Two snapshots bear it out: door1 holds the door of slot 114 closed after a full
# cycle -- state 0, counter 0x14d, the doorway's shape 46 -- and door2 the same
# door open -- state 2, counter 0x121, yaw a quarter turn on, shape 64 in both
# cells of the doorway. And a recording follows it frame by frame: emu/bp24.lua
# caught two full cycles of that door, once waiting at 0x12c while the player
# stood in the doorway, and tools/doors.py -- the same arm in Python -- steps
# 226 of 226 of its frames to the game's state, counter, yaw and doorway.
#
# "Anything stands in the doorway" is collide_query(point, door y, 0x5dc, the
# door's height, 0xc0): the cell's occupancy count must be non-zero -- the door
# marked its own cells at load, so for a door it always is -- and then 0x40 asks
# every awake creature and 0x80 asks player_in_range (0x80028e48), which is
# in_range(player, point, 0x5dc + 0x320, 0x6a4, the door's height). Only the
# player is asked here: the port's creatures stand at home. And a stamp here
# changes the collision, not the drawn tile.
#
# @exe game

const TICK_HZ := 15.0              # frame_limit; see player.gd
const OPENING := 0x20
const SHOVE_UNTIL := 0x15
const STAMP_OPEN := 0x18
const LAST_SWING := 0x1f
const WAIT_FROM := 0x118
const CLOSE_AT := 0x12c
const DONE_AT := 0x14c
const SWING := 0x20                # yaw a frame
const SHOVE := -0x4c
const MASK := 0x2d                 # stamp_rect: tile, rotation, shape, a bit of +9
const CLEAR := 0x5dc               # the radius collide_query is asked about
const PLAYER_R := 0x320            # player_in_range adds it
const PLAYER_BODY := 0x6a4         # and passes it as the player's top

# The doors that lift: opcodes 3, 4 and 5, one arm written three times
# (0x800470c4, 0x80047290, 0x80047444) with its own pair of stamp_table tables.
# Shut, such a door is a piece of wall the grid draws: the loader stamped the
# wall tile into its two cells and a solid shape under them, and its model has
# a scale of 0. USE sets its state to 1 -- object_interact, through
# find_object's plain test for any class past 2: in_range of the player's point
# 0x1f4 up at the type's +6 plus 0x320, the type's +8 as the door's top and
# 0x9c4 as the point's, and the door within 0x200 of the facing; then state 0
# and a lock byte of 0xff. Then, a frame at a time (tools/doors.py):
#
#   state 1        at counter 0 the tile table open -- 0xfc, which draw_terrain
#                  does not draw -- and the scale 0x1000, so the model shows;
#                  counter += 0x48; at 0xc18 the shape table open; from
#                  0x1000 on, counter 0xfff and state 2
#   state 2..0x13  state += 1: eighteen frames standing open
#   state 0x14     wait until collide_query(the door, 0x700, 0xc80, 0xc0) is
#                  clear, then the shape table shut and state 0x15
#   state 0x15     counter -= 0x48; at 0 or under, the tile table shut, and
#                  counter, state and scale 0
#
# The model is drawn by draw_model_plain animated -- the animation the
# record's +1 names, 0, at the clock of the counter -- so it rises as the
# counter does: model 299's one animation lifts the slab 0xf80 over 0x1000.
const LIFT_OPS := [3, 4, 5]
const LIFT_RATE := 0x48
const LIFT_PASSABLE := 0xC18
const LIFT_OPEN := 0xFFF
const LIFT_WAIT := 0x14
const LIFT_CLEAR := 0x700          # collide_query's radius for the doorway
const LIFT_OWN := 0xC80            # and its height
const USE_UP := 0x1F4              # object_interact's point, above the feet
const USE_REACH := 0x320           # find_object's $a2, added to the type's +6
const USE_OWN := 0x9C4             # find_object's $a3, the point's height
const USE_FACING := 0x200
const DRAWN := 0xF0                # draw_terrain skips a tile at or above this (0x8003c1b8)

# The gates: opcode 2 (0x800475f8), level 4's walls -- the lift's rise, but
# stamp_rect lays the doorway down from three templates a gate's width
# apart (open, moving, shut), and the model stands while shut. A lock odd and
# between 0x96 and 0xc6 opens it of itself for good; the others open to USE
# once the pedestals have set the lock's bits (0xfd, 0xfe, 0xff).
# The hidden walls: opcode 0x54 (0x80048ecc), level 0's in cell (7,2) -- a
# piece of wall the grid draws until the player steps into a strip of cells
# nearby; then its table is laid down at sel 1 (the tiles 0xfc, not drawn;
# the shapes passable) and its model drawn, its counter the clock up to
# 0x400. One that is to stay (p[+0x16] & 2) does; another waits and shuts.
const WALL_OPS := [0x54]
const GATE_OPS := [2]
const GATE_CLEAR := 0x1130         # collide_query's radius for the gateway
const GATE_OPEN := 0               # the templates, in gate widths along
const GATE_MOVING := 1
const GATE_SHUT := 2
# The double doors: opcodes 0x1b (0x80047858) and 0 (0x80047cbc), one arm
# twice over -- opcode 1's across a doorway three cells wide, the stamps 3 by
# 2, a leaf that swings -0x20 a frame (0x1b) or +0x20 (0), and a partner, the
# object +0x3e names (0xffff none), swung the other way in step. All 23 of
# 0x1b's have one, none of 0's 12. tools/doors.py double_step.
const DOUBLE_OPS := [0, 0x1B]
const DOUBLE_SHUT := 3             # the shut template, along from the open one
const DOUBLE_CLEAR := 0xBB8        # collide_query's radius for the doorway
const DOUBLE_TURN := {0x1B: -0x20, 0: 0x20}
const DOUBLE_POINT := {0x1B: -0x700, 0: 0x700}
const USE_POINT := {0x1B: 0x700, 0: -0x700, 1: -0x400}   # find_object's, along the door's yaw
const SEALED := 5                  # announce's codes
const LOCKED := 6
const DOESNT_OPEN := 0xF
const SPELL_CAST := 0x17

var doors: Array = []
var lifts: Array = []
var gates: Array = []
var walls: Array = []
# Each door's, lift's, gate's and wall's lock (+0x38) goes into the level's
# table when the level is left -- level_state_write's 0xfd for classes 0..5 and
# 0x54 -- and comes back out of its stream: a key that opened one stays
# turned. The epoch this scene was made in, as actors.gd's.
var made_epoch := -1
var level := -1                    # this scene's level; KFGame's is the next one's as it goes
var player: Node3D
var acc := 0.0
var saved := {0x1B: 0, 0: 0}       # the facing USE found, one word an opcode ($gp+0x1c0, $gp+0x1c4)


# @port data -- reads doorsNN.json, the doors tools/level3d.py finds in the placement, and finds their nodes
func _ready() -> void:
	player = get_node_or_null("../Player")
	if player == null:
		return
	var path := "res://doors%02d.json" % player._level()
	if not FileAccess.file_exists(path):
		return
	var rows = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(rows) != TYPE_ARRAY:
		return
	var objs := get_node_or_null("../Objects")
	var geometry := get_node_or_null("../Level")
	for row in rows:
		var d = _of(row)
		if int(row["op"]) in GATE_OPS:
			d["node"] = objs.find_child("l%03d" % int(d["slot"]), true, false) if objs else null
			d["laid"] = GATE_SHUT       # load_object_placement's stamp
			d["skin"] = {}
			gates.append(d)
			continue
		if int(row["op"]) in LIFT_OPS or int(row["op"]) in WALL_OPS:
			d["node"] = objs.find_child("l%03d" % int(d["slot"]), true, false) if objs else null
			d["tiles"] = geometry.find_child("t%03d" % int(d["slot"]), true, false) if geometry else null
			d["skin"] = {}
			# the drawn tile of each cell of the tile table, as the loader left it
			var hi := int(d["hi"])
			var drawn := []
			for e in d["stamps"][1]:
				drawn.append(int(e[2][2 if hi == 3 else 3]))
			d["drawn"] = drawn
			if d["node"]:
				d["node"].visible = false
			if int(row["op"]) in WALL_OPS:
				walls.append(d)
			else:
				lifts.append(d)
			continue
		d["node"] = objs.find_child("d%03d" % int(d["slot"]), true, false) if objs else null
		d["at0"] = int(row["yaw"])     # the yaw its node was built at
		d["push"] = 0
		if d.has("px"):                # a leaf of its own node, the row's partner
			d["pnode"] = objs.find_child("d%03d" % int(d["partner"]), true, false) if objs else null
			d["pyaw0"] = int(row["pyaw"])
		doors.append(d)
	made_epoch = KFLevelState.epoch
	level = player._level()


# A row of doorsNN.json over the door's record: its state, lock, yaw, place,
# +1, +3, +0xe and scale the object table's, as the loader and the arm leave
# them, and beside it what the build says of it -- the stamps, the size, the
# model. A swinging door counts at +0x40 and has the yaw it was placed at in
# +0x42; the rest count at +0xa and keep +0x26. A pair's leaf has the other
# one's yaw, place, +1, +3 and +0xe too.
# @port data -- a door's row as a view of its record
static func _of(row: Dictionary) -> KFObjRec:
	var k := int(row["slot"])
	var swings: bool = int(row["op"]) in [0, 1, 0x1B]
	var names := {"x": [k, 0x14, 4, true], "y": [k, 0x18, 4, true], "z": [k, 0x1C, 4, true],
		"yaw": [k, 0x26, 2, false], "yaw0": [k, 0x42 if swings else 0x26, 2, false],
		"height": [k, 0xC, 2, false], "scale": [k, 0x2C, 2, false]}
	if swings:
		names["counter"] = [k, 0x40, 2, false]
	if row.has("px"):
		var o := int(row["partner"])
		names.merge({"px": [o, 0x14, 4, true], "pz": [o, 0x1C, 4, true], "pyaw": [o, 0x26, 2, false],
			"pb1": [o, 1, 1, false], "pb3": [o, 3, 1, false], "pbias": [o, 0xE, 2, false]})
	var own := {}
	for key in row:
		if not names.has(key) and not KFObjRec.FIELDS.has(key):
			own[key] = row[key]
	return KFObjRec.wrap(k, own, names)


# The object section of a level's stream (KFLevelState.decode), over the
# doors: 0xfd puts a door's, a lift's, a gate's or a wall's lock
# (+0x38) back -- the state (+8) is the fresh load's, and the arms take it from
# there: a gate whose lock opens itself rises, a wall whose lock is 0xff opens.
# loot.gd _ready calls it, the table being filled there, after this node is up.
# @orig game:0x8005f770 apply_level_state+0x32c  status:transcribed -- whole: 0xfd's arm over the doors, the lifts, the gates and the hidden walls, the lock put back; the rest of the table is KFLevelState's (46 of 46 streams, tools/levelstate.py)
func take_stream(d: Dictionary) -> void:
	if d.is_empty():
		return
	var ops: Array = d["slots"]
	for o in doors + lifts + gates + walls:
		var row: Array = ops[int(o["slot"])]
		if int(row[0]) == 0xFD:
			o["lock"] = int(row[1])


# @port engine -- every lock into the level's table (KFLevelState), for level_state_write
func _exit_tree() -> void:
	if player == null or made_epoch != KFLevelState.epoch:
		return
	var table: Array = KFLevelState.tables.get(level, [])
	if table.is_empty():
		return
	for d in doors + lifts + gates + walls:
		var e = table[int(d["slot"])]
		if e != null:
			e[7] = int(d["lock"])


# @port engine -- the arms at 15 a second, the nodes turned to the yaw
func _process(dt: float) -> void:
	if doors.is_empty() and lifts.is_empty() and gates.is_empty() and walls.is_empty():
		return
	if KFGame.modal:                  # object_give's frames: they stand still
		return
	# the arms run in the frame, each at its slot (interpret.gd); following
	# the emulator, the doors are the game's (follow), drawn here
	for d in doors:
		if d["node"]:
			# rot_matrix_y is cos, -sin / sin, cos, so with y and z flipped the
			# game's Ry(t) is a turn of +t about Godot's up axis.
			d["node"].rotation.y = float(int(d["yaw"]) - int(d["at0"])) * TAU / 4096.0
		if d.has("px") and d["pnode"]:
			d["pnode"].rotation.y = float(int(d["pyaw"]) - int(d["pyaw0"])) * TAU / 4096.0
	for d in lifts:
		_draw_lift(d)
	for d in gates:
		_draw_gate(d)
	for d in walls:
		_draw_lift(d)


# The doors' share of the pass object_interpreter makes as a level comes in:
# the loader leaves a swinging door at state 2 and count 999, which that pass
# brings to rest. What a gate's or a hidden wall's does waits for the frames.
# @port helper -- each swinging door's arm once, for loot.gd _first_frame
func first_pass() -> void:
	for d in doors:
		if int(d["state"]) != 0:
			if int(d["op"]) == 1:
				_step(d)
			else:
				_double(d)


# The yaw the arms keep and ask about is the view's (0x801aec5e, as the last
# picture was drawn, and 0x801b260a): the player's `seen`, tilts and all.
# @port helper -- hands swing_step the player, the doorway test and the stamps
func _step(d) -> void:
	var w := {"x": player.gx, "z": player.gz, "facing": int(player.seen[1]),
		"saved": int(d["push"]), "stf": player.stf_speed, "fwd": player.fwd_speed}
	swing_step(d, w, player.coll, func() -> bool: return _swing_clear(d),
		func(k: int) -> void: _stamp(d, k), func() -> void: KFAudio.get_audio().door(d))
	player.coll.moved(player.gx, player.gz, int(w["x"]), int(w["z"]))
	player.gx = int(w["x"])
	player.gz = int(w["z"])
	player.stf_speed = int(w["stf"])
	player.fwd_speed = int(w["fwd"])
	for o in doors:                # $gp+0x1c8, one word for every door of the opcode
		if int(o["op"]) == 1:
			o["push"] = int(w["saved"])


# The point the doorway is asked about, 0x400 along the door's yaw.
# @port helper -- Ry(yaw0) . (0x400, 0, 0), as double_query
static func swing_query(d, c: KFCollision) -> Vector2i:
	var a := KFWeapon.s16(int(d["yaw0"]))
	return Vector2i(int(d["x"]) + ((c.game_cos(a) * 0x400) >> 12),
		int(d["z"]) + ((c.game_sin(a) * 0x400) >> 12))


# One frame of opcode 1's arm, a door of one leaf, on d's state, counter and
# yaw (and +1 and +0xe, `b1` and `bias`, which nothing the port draws reads);
# `w` the player as the arm sees them (x, z, facing, the saved word, stf,
# fwd), `clear` collide_query about the doorway and `stamp(k)` the template k
# along.
# @orig game:0x8004814c object_interpreter+0x113c  status:verified -- opcode 1's arm: 1000 of 1000 frames of the game's own over the doors of levels 0, 1, 4, 5 and 6, the calls in order, the record and the player (tools/against.py); 226 of 226 recorded steps (emu/bp24.lua, tools/doors.py)
static func swing_step(d, w: Dictionary, c: KFCollision, clear: Callable,
		stamp: Callable, sound := Callable()) -> void:
	if int(d["state"]) == 0:
		return
	var yaw0 := KFWeapon.s16(int(d["yaw0"]))
	if int(KFObjRec.val(d, "b3", 0)) & 0x80:
		var t := c.vec_angle(int(w["x"]) - int(d["x"]), int(w["z"]) - int(d["z"]))
		d["bias"] = (-0x30 if ((t - yaw0) & 0xFFF) < 0x801 else 0xF0) & 0xFFFF
	if int(d["state"]) == 1:
		d["state"] = 2
		d["counter"] = 0
		w["saved"] = int(w["facing"])
		if sound.is_valid():
			sound.call()                # 0x800481e4, object_sound(it, row +0xf)
	var n := KFWeapon.s16(int(d["counter"]))
	d["counter"] = (int(d["counter"]) + 1) & 0xFFFF
	if n < OPENING:
		if n < SHOVE_UNTIL and KFCreatureAI.facing_test(KFWeapon.s16(int(w["saved"]) + 0x800), yaw0, 0x384) \
				and KFCreatureAI.facing_test(KFWeapon.s16(int(w["saved"])), KFWeapon.s16(
					c.vec_angle(int(d["x"]) - int(w["x"]), int(d["z"]) - int(w["z"]))), 0x400):
			# Ry(a) . (0, 0, -0x4c) = (-sin * -0x4c, 0, cos * -0x4c)
			var a := KFWeapon.s16(yaw0 + 0x800)
			w["x"] = int(w["x"]) + ((-c.game_sin(a) * SHOVE) >> 12)
			w["z"] = int(w["z"]) + ((c.game_cos(a) * SHOVE) >> 12)
			w["stf"] = 0
			w["fwd"] = SHOVE
		d["b1"] = 0x81
		d["yaw"] = (int(d["yaw"]) + SWING) & 0xFFFF
		if n == STAMP_OPEN:
			stamp.call(0)
		elif n == LAST_SWING:
			d["counter"] = WAIT_FROM
		return
	if n < CLOSE_AT:
		return
	if n < DONE_AT:
		if n == CLOSE_AT:
			if not clear.call():
				d["counter"] = CLOSE_AT
				return
			stamp.call(2)
			if sound.is_valid():
				sound.call()            # 0x80048448, as it shuts
		d["yaw"] = (int(d["yaw"]) - SWING) & 0xFFFF
		return
	d["state"] = 0
	d["b1"] = 0x80
	d["bias"] = -0x32 & 0xFFFF


# collide_query(the doorway's point, the door's y, 0x5dc, its height, 0xc0):
# the creatures awake, then the player.
# @port helper -- as _double_clear
func _swing_clear(d) -> bool:
	var q := swing_query(d, player.coll)
	var y := int(d["y"])
	var h := int(d["height"])
	var an := get_node_or_null("../Actors")
	if an and an.has_method("in_range_of") and an.in_range_of(q.x, y, q.y, CLEAR, h) != -1:
		return false
	return _in_range(player.gx, player.gy, player.gz, q.x, y, q.y, CLEAR + PLAYER_R,
		PLAYER_BODY, h) < 0


# @port helper -- hands double_step the player, the doorway test and the stamps
func _double(d) -> void:
	var w := {"x": player.gx, "z": player.gz, "facing": int(player.seen[1]),
		"view": int(player.seen[1]), "saved": int(saved[int(d["op"])]),
		"stf": player.stf_speed, "fwd": player.fwd_speed}
	var was := int(d["state"])
	double_step(d, w, player.coll, func() -> bool: return _double_clear(d),
		func(k: int) -> void: _stamp(d, k), func() -> void: KFAudio.get_audio().door(d))
	player.coll.moved(player.gx, player.gz, int(w["x"]), int(w["z"]))
	player.gx = int(w["x"])
	player.gz = int(w["z"])
	player.stf_speed = int(w["stf"])
	player.fwd_speed = int(w["fwd"])
	saved[int(d["op"])] = int(w["saved"])
	if was != 0 and int(d["state"]) == 0 and d.has("px"):     # .L62: a class no USE asks for
		KFObjTable.types[24 * KFObjTable.u16(int(d["partner"]), 6)] = 0x24


# The point the doorway is asked about, 0x700 along the door's yaw: behind a
# class-0x1b door, ahead of a class-0 one.
# @port helper -- Ry(yaw0) . (off, 0, 0), as the arm's rot_matrix_y and ApplyMatrixLV give it
static func double_query(d, c: KFCollision) -> Vector2i:
	var off: int = DOUBLE_POINT[int(d["op"])]
	var a := KFWeapon.s16(int(d["yaw0"]))
	return Vector2i(int(d["x"]) + ((c.game_cos(a) * off) >> 12),
		int(d["z"]) + ((c.game_sin(a) * off) >> 12))


# One frame of opcodes 0x1b's and 0's arm on d's state, counter and two yaws;
# `w` the player as the arm sees them (x, z, facing, view, this opcode's saved
# word, stf, fwd), `clear` collide_query about the doorway and `stamp(k)` the
# template k along. tools/doors.py double_step. The partner's
# type row, which the game makes class 0x24 as the pair comes to rest, is
# _double's to write.
# @orig game:0x80047858 object_interpreter+0x848  status:verified -- opcode 0x1b's arm; 18200 of 18200 frames of the game's own arms (tools/doors.py double_game_runs, both opcodes), the calls in order and all of RAM but the stack, the object_sounds among them (tools/doors.py logs them); played where the door stands
# @orig game:0x80047cbc object_interpreter+0xcac  status:verified -- opcode 0's, the same arm with the leaf the other way round and the doorway's point ahead
static func double_step(d, w: Dictionary, c: KFCollision, clear: Callable,
		stamp: Callable, sound := Callable()) -> void:
	if int(d["state"]) == 0:
		return
	var has: bool = d.has("px")
	var yaw0 := KFWeapon.s16(int(d["yaw0"]))
	# the draw's depth by the side the player is on, the other leaf's the other way
	if int(KFObjRec.val(d, "b3", 0)) & 0x80:
		d["bias"] = (-0x30 if _side(d["x"], d["z"], yaw0, w, c) else 0xF0) & 0xFFFF
	if has and int(KFObjRec.val(d, "pb3", 0)) & 0x80:
		d["pbias"] = (0xF0 if _side(d["px"], d["pz"], yaw0, w, c) else -0x30) & 0xFFFF
	if int(d["state"]) == 1:
		d["state"] = 2
		d["counter"] = 0
		w["saved"] = int(w["facing"])
		if sound.is_valid():
			sound.call()                # 0x800479c4 (0x1b), 0x80047e28 (0)
	var n := KFWeapon.s16(int(d["counter"]))
	d["counter"] = (int(d["counter"]) + 1) & 0xFFFF
	var turn: int = DOUBLE_TURN[int(d["op"])]
	if n < OPENING:
		if n < SHOVE_UNTIL and KFCreatureAI.facing_test(KFWeapon.s16(int(w["saved"]) + 0x800), yaw0, 0x384):
			var push := false
			if has:
				push = KFCreatureAI.facing_test(KFWeapon.s16(int(w["saved"])), KFWeapon.s16(c.vec_angle(
					int(d["px"]) - int(w["x"]),
					int(d["pz"]) - int(w["z"]))), 0x400)
			if not push:
				push = KFCreatureAI.facing_test(KFWeapon.s16(int(w["view"])), KFWeapon.s16(c.vec_angle(
					int(d["x"]) - int(w["x"]),
					int(d["z"]) - int(w["z"]))), 0x400)
			if push:
				# Ry(a) . (0, 0, -0x4c) = (-sin * -0x4c, 0, cos * -0x4c)
				var a := KFWeapon.s16(yaw0 + 0x800)
				w["x"] = int(w["x"]) + ((-c.game_sin(a) * SHOVE) >> 12)
				w["z"] = int(w["z"]) + ((c.game_cos(a) * SHOVE) >> 12)
				w["stf"] = 0
				w["fwd"] = SHOVE
		d["yaw"] = (int(d["yaw"]) + turn) & 0xFFFF
		if has:
			d["pyaw"] = (int(d["pyaw"]) - turn) & 0xFFFF
		_b1(d, has, 0x81)
		if n == STAMP_OPEN:
			stamp.call(0)
		elif n == LAST_SWING:
			d["counter"] = WAIT_FROM
			_b1(d, has, 0x82)
		return
	if n < CLOSE_AT:
		return
	if n < DONE_AT:
		if n == CLOSE_AT:
			if not clear.call():
				d["counter"] = CLOSE_AT
				return
			stamp.call(DOUBLE_SHUT)
			if sound.is_valid():
				sound.call()            # 0x80047c64 (0x1b), 0x800480e8 (0)
		d["yaw"] = (int(d["yaw"]) - turn) & 0xFFFF
		if has:
			d["pyaw"] = (int(d["pyaw"]) + turn) & 0xFFFF
		_b1(d, has, 0x81)
		return
	d["state"] = 0
	d["bias"] = -0x32 & 0xFFFF
	_b1(d, has, 0x80)
	if has:
		d["pbias"] = -0x32 & 0xFFFF


# Whether the player stands on the side of the leaf at (x, z) that yaw0 and
# the half turn on from it cover.
# @port helper -- ((vec_angle(player - leaf) - yaw0) & 0xfff) < 0x801
static func _side(x: int, z: int, yaw0: int, w: Dictionary, c: KFCollision) -> bool:
	return ((c.vec_angle(int(w["x"]) - x, int(w["z"]) - z) - yaw0) & 0xFFF) < 0x801


# @port helper -- +1 of a pair's leaves
static func _b1(d, has: bool, v: int) -> void:
	d["b1"] = v
	if has:
		d["pb1"] = v


# collide_query(the doorway's point, the door's y, 0xbb8, its height, 0xc0): the
# creatures awake, then the player; the door's own mark, radius 0xbb8, covers
# the point, so the cell's count is never what answers.
# @port helper -- as _gate_clear
func _double_clear(d) -> bool:
	var q := double_query(d, player.coll)
	var y := int(d["y"])
	var h := int(d["height"])
	var an := get_node_or_null("../Actors")
	if an and an.has_method("in_range_of") and an.in_range_of(q.x, y, q.y, DOUBLE_CLEAR, h) != -1:
		return false
	return _in_range(player.gx, player.gy, player.gz, q.x, y, q.y, DOUBLE_CLEAR + PLAYER_R,
		PLAYER_BODY, h) < 0


# @port helper -- hands lift_step the doorway test and the stamps
func _lift(d) -> void:
	lift_step(d, func() -> bool: return _lift_clear(d),
		func(t: int, sel: int) -> void: _stamp_table(d, t, sel),
		func() -> void: KFAudio.get_audio().door(d))


# One frame of the lift arm (0x800470c4) on d's state, counter and scale;
# `clear` answers collide_query about the doorway and `stamp(t, sel)` lays
# table t down. tools/doors.py lift_step, which selftest.gd holds this to.
# @orig game:0x800470c4 object_interpreter+0xb4  status:verified -- opcode 3's arm: the lift, the stamps and the wait; 3528 of 3528 recorded steps of doors 51 and 123 over 15 lifts (emu/bp27.lua, tools/doors.py); and 400 of 400 frames of the game's own arm, its sounds as it starts to rise and to shut among them (tools/against.py)
# @orig game:0x80047290 object_interpreter+0x280  status:verified -- 400 of 400: opcode 4's, the same arm with its own tables (tools/against.py)
# @orig game:0x80047444 object_interpreter+0x434  status:verified -- 400 of 400: opcode 5's (tools/against.py)
static func lift_step(d, clear: Callable, stamp: Callable,
		sound := Callable()) -> void:
	var st := int(d["state"])
	if st == 0:
		return
	if st == 1:
		if int(d["counter"]) == 0:
			if sound.is_valid():
				sound.call()            # 0x80047118 (3), 0x800472d4 (4), 0x80047488 (5)
			stamp.call(1, 1)
			_scale(d, 0x1000)
		d["counter"] = (int(d["counter"]) + LIFT_RATE) & 0xFFFF
		if int(d["counter"]) == LIFT_PASSABLE:
			stamp.call(0, 1)
		if int(d["counter"]) >= 0x1000:
			d["counter"] = LIFT_OPEN
			d["state"] = 2
	elif st == LIFT_WAIT:
		if clear.call():
			stamp.call(0, 0)
			d["state"] = 0x15
			if sound.is_valid():
				sound.call()            # 0x80047234 (3), 0x800473e8 (4), 0x8004759c (5): as it starts to shut
	elif st == 0x15:
		d["counter"] = (int(d["counter"]) - LIFT_RATE) & 0xFFFF
		if int(d["counter"]) != 0 and int(d["counter"]) < 0x8000:
			return
		stamp.call(1, 0)
		d["counter"] = 0
		d["state"] = 0
		_scale(d, 0)
	else:
		d["state"] = (st + 1) & 0xFFFF


# The record's three scales, all alike; `scale` is what the port draws by.
# @port helper -- +0x2c, +0x2e and +0x30 written together
static func _scale(d, v: int) -> void:
	for key in ["scale", "sx", "sy", "sz"]:
		d[key] = v


# collide_query(x, y, z, 0x700, 0xc80, 0xc0) is 0: no awake creature within
# its radius + 0x700 of the door (actor_in_range) and the player not within
# 0x700 + 0x320 (player_in_range). The cell's occupancy count, asked first,
# follows from either: each marks every cell within its radius + 0x800.
# @orig game:0x80033f38 collide_query  status:verified -- the doorway test the lift arm asks, against bp27's answers: the player (0x80) 1078 of 1078, the creatures (0x40) 457 of 457 with the ones near listed
func _lift_clear(d) -> bool:
	var x := int(d["x"])
	var y := int(d["y"])
	var z := int(d["z"])
	var an := get_node_or_null("../Actors")
	if an and an.has_method("in_range_of") and an.in_range_of(x, y, z, LIFT_CLEAR, LIFT_OWN) != -1:
		return false
	# @orig game:0x80028e48 player_in_range  status:verified -- through collide_query's 0x80 (tools/routines.py world_query_cases), the same call
	return _in_range(player.gx, player.gy, player.gz, x, y, z, LIFT_CLEAR + PLAYER_R,
		PLAYER_BODY, LIFT_OWN) < 0


# @port helper -- hands gate_step the gateway test and stamp_rect, keeping the template laid
func _gate(d) -> void:
	gate_step(d, func() -> bool: return _gate_clear(d),
		func(k: int) -> void:
			_stamp(d, k * int(d["w"]))
			d["laid"] = k,
		func() -> void: KFAudio.get_audio().door(d))


# One frame of the gate's arm (0x800475f8) on d's state, counter and lock;
# `clear` answers collide_query about the gateway, `stamp(k)` lays the
# template k gate-widths along down. tools/doors.py gate_step.
# @orig game:0x800475f8 object_interpreter+0x5e8  status:verified -- 520 of 520 frames of the game's own arm, run over silv1 by tools/mipsrun.py (four gates: three turns and a lock that opens itself; the doorway test scripted), as tools/doors.py gate_step; and 600 of 600 with its two sounds and +3's bit 2 (tools/against.py); no recording of a gate yet
static func gate_step(d, clear: Callable, stamp: Callable,
		sound := Callable()) -> void:
	var st := int(d["state"])
	var auto := (((int(d["lock"]) + 0x6A) & 0xFF) < 0x31) and (int(d["lock"]) & 1) != 0
	if st == 0:
		d["b3"] = int(KFObjRec.val(d, "b3", 0)) | 2      # drawn from the cells about it (view_bits_at)
		if auto:
			d["state"] = 1
		return
	if st == 1:
		if int(d["counter"]) == 0:
			d["b3"] = int(KFObjRec.val(d, "b3", 0)) & 0xFD
			stamp.call(GATE_MOVING)
			if sound.is_valid():
				sound.call()            # 0x800476d4, after the stamp
		d["counter"] = (int(d["counter"]) + LIFT_RATE) & 0xFFFF
		if int(d["counter"]) == LIFT_PASSABLE:
			stamp.call(GATE_OPEN)
		if int(d["counter"]) >= 0x1000:
			d["counter"] = LIFT_OPEN
			d["state"] = 2
		return
	if st == LIFT_WAIT:
		if auto:
			return                             # it opened itself; it stays so
		if clear.call():
			d["state"] = 0x15
			stamp.call(GATE_MOVING)
			if sound.is_valid():
				sound.call()            # 0x800477f8, as it starts to shut
		return
	if st == 0x15:
		d["counter"] = (int(d["counter"]) - LIFT_RATE) & 0xFFFF
		if int(d["counter"]) != 0 and int(d["counter"]) < 0x8000:
			return
		d["counter"] = 0
		d["state"] = 0
		stamp.call(GATE_SHUT)
		return
	d["state"] = (st + 1) & 0xFFFF


# @port helper -- hands wall_step player_in_rect over its rectangle and stamp_table
func _wall(d) -> void:
	var r: Array = d["rect"]
	wall_step(d, func() -> bool: return KFObjects.player_in_rect(player.gx, player.gz,
			int(r[0]), int(r[1]), int(r[2]), int(r[3]), player.gy, int(r[4])),
		func(sel: int) -> void: _stamp_table(d, 1, sel))


# One frame of the hidden wall's arm (0x80048ecc) on d's state, counter,
# scale, lock and +1; `inside` is player_in_rect over its rectangle,
# `stamp(sel)` lays its table down. tools/doors.py wall_step.
# @orig game:0x80048ecc object_interpreter+0x1ebc  status:verified -- opcode 0x54's arm: 140 of 140 frames of the game's own, run over a1 by tools/mipsrun.py with the player put in its rectangle (one that stays open, one that shuts), as tools/doors.py wall_step
static func wall_step(d, inside: Callable, stamp: Callable) -> void:
	var st := int(d["state"])
	if st == 1:
		d["counter"] = (int(d["counter"]) + 0x100) & 0xFFFF
		if int(d["counter"]) < 0x400:
			return
		if bool(d["stay"]):
			d["state"] = 0x63
			d["lock"] = 0xFF
		else:
			d["state"] = 2
		return
	if st == 0:
		if not (inside.call() or int(d["lock"]) == 0xFF):
			return
		stamp.call(1)
		d["state"] = 1
		_scale(d, 0x1000)
		return
	if st == 0x20:
		d["counter"] = (int(d["counter"]) + 0x80) & 0xFFFF
		if int(d["counter"]) < 0xFFF:
			return
		d["b1"] = 0
		d["counter"] = 0
		d["state"] = 0
		stamp.call(0)
		_scale(d, 0)
		return
	if st == 0x63:
		return
	d["state"] = (st + 1) & 0xFFFF


# collide_query(the gate, 0x1130, 0xc80, 0xc0) is 0: no awake creature within
# its radius + 0x1130 and the player not within 0x1130 + 0x320.
# @orig game:0x80033f38 collide_query  status:verified -- the gateway's test, the lift's with 0x1130; 0xc0 among effects.gd collide_query's cases, whose two asks these are
func _gate_clear(d) -> bool:
	var x := int(d["x"])
	var y := int(d["y"])
	var z := int(d["z"])
	var an := get_node_or_null("../Actors")
	if an and an.has_method("in_range_of") and an.in_range_of(x, y, z, GATE_CLEAR, LIFT_OWN) != -1:
		return false
	return _in_range(player.gx, player.gy, player.gz, x, y, z, GATE_CLEAR + PLAYER_R,
		PLAYER_BODY, LIFT_OWN) < 0


# The gate's model, standing while shut and lifted by its counter: the
# animation +1 names at the counter's clock, as a lift door's.
# @orig game:0x8003e34c draw_model_plain  status:partial -- the gate's model at the counter's frame
func _draw_gate(d) -> void:
	var nd: Node3D = d["node"]
	if nd == null:
		return
	if (d["skin"] as Dictionary).is_empty():
		if not KFAnim.models.has(int(d["model"])):
			KFAnim.load_from("res://anim%02d.json" % player._level())
		d["skin"] = KFAnim.skin(nd, int(d["model"]))
	if not (d["skin"] as Dictionary).is_empty():
		KFAnim.animate(d["skin"], int(d["anim"]), int(d["counter"]))


# stamp_table (0x800443c8) for a lift door or a hidden wall, its table `t`
# (0 the shapes, 1 the tiles) at `sel` (an entry's first four bytes or its
# last): the grid (KFGrid, the game's level_grid) through objplace.gd's
# stamp_table, held to the game's own by the loader's cases, over the table's
# address and the +0 tools/level3d.py exports for the door; then the port's
# collision cells and its upper copy brought into step over the cells the
# table names -- worked out at export as objplace.gd works them -- and the
# tiles of the drawn layer kept in `drawn` to show or hide the door's tNNN
# cells. Without a grid in hand the cells take the table's bytes as they are.
# @port engine -- KFObjPlace.stamp_table, then the collision's copies and the drawn tiles kept with the grid
func _stamp_table(d, t: int, sel: int) -> void:
	if t == 1:
		d["tile_open"] = sel == 1
	else:
		d["shape_open"] = sel == 1
	var hi := int(d["hi"])
	var lo := 3 - hi
	var ghi := 5 if hi == 3 else 0
	var glo := 0 if hi == 3 else 5
	var cells: PackedInt32Array = player.coll.cells
	var upper: PackedByteArray = player.coll.upper
	var has_grid: bool = KFGrid.bytes.size() == KFGrid.SIZE and d.has("tables") and KFObjPlace.load_stamps()
	if has_grid:
		KFObjPlace.stamp_table(player.coll, int(d["stamp_b0"]), int(d["x"]), int(d["z"]),
			int(d["yaw"]), int(d["tables"][t]), sel, 0xFF)
	var g := KFGrid.bytes
	var entries: Array = d["stamps"][t]
	for i in entries.size():
		var e: Array = entries[i]
		var q: Array = e[2]
		var b := sel * 4
		var base := KFGrid.at(int(e[0]), int(e[1]))
		if base < 0 or base + KFGrid.CELL > KFGrid.SIZE:
			continue
		var cell := base / KFGrid.CELL
		var o := cell * 6
		if has_grid:
			cells[o + hi] = int(g[base + ghi + 3])
			cells[o + lo] = int(g[base + glo + 3])
			if hi == 3 and not upper.is_empty():
				upper[cell] = g[base + ghi]
			if t == 1:
				d["drawn"][i] = int(g[base + (ghi if hi == 3 else glo)])
		else:
			if int(q[b]) != 0xFC:
				cells[o + hi] = int(q[b])
			if int(q[b + 1]) != 0xFC:
				cells[o + lo] = int(q[b + 1])
			if t == 1:
				var tile := int(q[b + (2 if hi == 3 else 3)])
				if tile != 0xFF:
					d["drawn"][i] = tile
	player.coll.cells = cells
	player.coll.upper = upper


# What render_walk and draw_terrain make of it: the model while the scale is not
# 0, at the counter's frame of its animation, and the door's cells while their
# tile is one draw_terrain draws.
# @orig game:0x8003e34c draw_model_plain  status:partial -- the model while the scale is not 0, at the counter's frame
# @orig game:0x8003c1b8 draw_terrain+0x1e8  status:transcribed -- a cell is drawn while its tile is under 0xf0: draw_terrain's test, not draw_tile's
func _draw_lift(d) -> void:
	var nd: Node3D = d["node"]
	if d["tiles"]:
		var shown := false
		for tile in d["drawn"]:
			shown = shown or int(tile) < DRAWN
		(d["tiles"] as Node3D).visible = shown
	if nd == null:
		return
	nd.visible = int(d["scale"]) != 0
	if not nd.visible:
		return
	if (d["skin"] as Dictionary).is_empty():
		if not KFAnim.models.has(int(d["model"])):
			KFAnim.load_from("res://anim%02d.json" % player._level())
		d["skin"] = KFAnim.skin(nd, int(d["model"]))
	if not (d["skin"] as Dictionary).is_empty():
		KFAnim.animate(d["skin"], int(d["anim"]), int(d["counter"]))


# The game's own door, while the port follows the emulator (ghost.gd, C): its
# state, counter and yaw or scale as bp16 sends them, and the stamps its arm
# would have laid down by then -- a swinging door's doorway open from counter
# 0x19 to 0x12c of state 2 (the arm stamps at 0x18 and at 0x12c), a lift's
# tiles while it is not at rest and its shapes from 0xc18 of state 1 to the
# end of the wait (0x14), a gate's templates (its lock comes as the third).
# @port check -- the game's door laid over the port's, for the comparison
func follow(slot: int, op: int, state: int, counter: int, third: int) -> void:
	if op in GATE_OPS:
		for d in gates:
			if int(d["slot"]) == slot:
				d["state"] = state
				d["counter"] = counter
				d["lock"] = third
				# the template the arm has laid by then: open from 0xc18 of the
				# rise to the end of the wait, shut at rest, moving otherwise
				var want := GATE_MOVING
				if (state == 1 and counter >= LIFT_PASSABLE) or (state >= 2 and state <= LIFT_WAIT):
					want = GATE_OPEN
				elif state == 0:
					want = GATE_SHUT
				if want != int(KFObjRec.val(d, "laid", GATE_SHUT)):
					_stamp(d, want * int(d["w"]))
					d["laid"] = want
		return
	for d in (doors if op == 1 else lifts):
		if int(d["slot"]) != slot:
			continue
		d["state"] = state
		d["counter"] = counter
		if op == 1:
			d["yaw"] = third
			var open := state == 2 and counter > STAMP_OPEN and counter <= CLOSE_AT
			if open != bool(KFObjRec.val(d, "open", false)):
				_stamp(d, 0 if open else 2)
		else:
			_scale(d, third)
			var tile := state != 0
			var shape := (state == 1 and counter >= LIFT_PASSABLE) \
				or (state >= 2 and state <= LIFT_WAIT)
			if tile != bool(KFObjRec.val(d, "tile_open", false)):
				_stamp_table(d, 1, 1 if tile else 0)
			if shape != bool(KFObjRec.val(d, "shape_open", false)):
				_stamp_table(d, 0, 1 if shape else 0)
		return


# The stamp a door's or a gate's arm asks for, with the mask they use (0x2d):
# the upper layer's tile, its rotation (the turn added), its shape, and bit
# 0x40 of its +9 -- the fence, a wall to the creatures alone, which an open
# gate's template has and a shut one's has not. `shift` is where the template
# sits relative to p[+0x13]: 0 open, 1 closed, 2 closed again.
# @port helper -- stamp_rect's arguments out of the door's record
func _stamp(d, shift: int) -> void:
	d["open"] = shift == 0
	var t: Array = d["tail"]
	stamp_rect(int(d["b0"]), int(t[3]) + shift, int(t[4]), int(t[1]), int(t[2]),
		int(d["w"]), int(d["h"]), int(d["yaw0"]), MASK)


# stamp_rect (0x800445b8) as a level's own code or an arm asks it, any mask:
# the grid (KFGrid, the game's level_grid) through objplace.gd's stamp_rect,
# held to the game's own by the loader's cases; then the port's collision
# cells and their upper tile, lighting and fence copies brought into step
# over the block it wrote -- w x h at (dx, dz), h x w when turned an odd
# quarter. Nothing unless b0 & 2, or when sx, dx or w is 0xff. Without a grid
# in hand the cells are copied among themselves (_stamp_cells).
# @port engine -- KFObjPlace.stamp_rect, then the collision's copies of the grid kept in step
func stamp_rect(b0: int, sx: int, sz: int, dx: int, dz: int, w: int, h: int, ang: int,
		mask: int) -> void:
	if sx == 0xFF or dx == 0xFF or w == 0xFF or not (b0 & 2):
		return
	var rot := (-(KFWeapon.s16(ang) >> 10)) & 3
	if KFGrid.bytes.size() != KFGrid.SIZE:
		_stamp_cells(sx, sz, dx, dz, w, h, rot, mask)
		return
	KFObjPlace.stamp_rect(b0, sx, sz, dx, dz, w, h, KFWeapon.s16(ang), mask)
	var cells: PackedInt32Array = player.coll.cells
	var fence: PackedByteArray = player.coll.fence
	var upper: PackedByteArray = player.coll.upper
	var light: PackedByteArray = player.coll.light
	var grid := KFGrid.bytes
	var across := w if rot % 2 == 0 else h
	var down := h if rot % 2 == 0 else w
	for cz in range(dz, dz + down):
		for cx in range(dx, dx + across):
			var base := KFGrid.at(cx, cz)
			if base < 0 or base + KFGrid.CELL > KFGrid.SIZE:
				continue
			var o := base / KFGrid.CELL
			var di := base + 5
			if mask & 2:
				cells[o * 6 + 5] = int(grid[di + 1])
			if mask & 4:
				cells[o * 6 + 4] = int(grid[di + 2]) & 3
			if mask & 8:
				cells[o * 6 + 3] = int(grid[di + 3])
			if mask & 1 and not upper.is_empty():
				upper[o] = grid[di]
			if (mask & 0x10) and light.size() >= 2 * 80 * 80:
				light[o * 2 + 1] = int(grid[di + 4]) & 0x3F
			if mask & 0x20 and not fence.is_empty():
				fence[o] = (int(fence[o]) & 1) | (2 if grid[di + 4] & 0x40 else 0)
	player.coll.cells = cells
	player.coll.fence = fence
	player.coll.upper = upper
	player.coll.light = light


# stamp_rect's walk over the port's collision cells alone, for a scene with no
# grid in hand: the height, the rotation (with the turn added), the shape and
# the fence bit copied from the source block's cells.
# @port engine -- the cells copied among themselves where KFGrid is not loaded
func _stamp_cells(sx: int, sz: int, dx: int, dz: int, w: int, h: int, rot: int, mask: int) -> void:
	var step := 1
	var row := 80
	if rot == 1:
		step = -80
		row = 1
		dz += w - 1
	elif rot == 2:
		step = -1
		row = -80
		dx += w - 1
		dz += h - 1
	elif rot == 3:
		step = 80
		row = -1
		dx += h - 1
	var cells: PackedInt32Array = player.coll.cells
	var fence: PackedByteArray = player.coll.fence
	var src := sz * 80 + sx
	var dst := dz * 80 + dx
	for _r in h:
		var s := src
		var o := dst
		for _c in w:
			if s >= 0 and s < 80 * 80 and o >= 0 and o < 80 * 80:
				if mask & 2:
					cells[o * 6 + 5] = cells[s * 6 + 5]
				if mask & 4:
					cells[o * 6 + 4] = (cells[s * 6 + 4] + rot) & 3
				if mask & 8:
					cells[o * 6 + 3] = cells[s * 6 + 3]
				if mask & 0x20 and not fence.is_empty():
					fence[o] = (int(fence[o]) & 1) | (int(fence[s]) & 2)
			s += 1
			o += step
		src += 80
		dst += row
	player.coll.cells = cells
	player.coll.fence = fence


# in_range (0x80016ec8): KFCollision's, which tools/routines.py holds to the
# game's own answers -- this copy once lacked the skip for y 0xffff.
# @port helper -- in_range through KFCollision
func _in_range(ax: int, ay: int, az: int, x: int, y: int, z: int, r: int,
		top := 0, own := 0) -> int:
	return player.coll.in_range(ax, ay, az, x, y, z, r, top, own)
