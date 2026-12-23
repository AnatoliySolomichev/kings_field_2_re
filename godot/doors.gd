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
# other lock byte is a key or a message, and nothing here opens those.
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
		var d: Dictionary = row
		if int(d["op"]) in GATE_OPS:
			d["node"] = objs.find_child("l%03d" % int(d["slot"]), true, false) if objs else null
			d["yaw0"] = int(d["yaw"])
			d["state"] = 0
			d["counter"] = 0
			d["lock"] = int(d["tail"][0])
			d["laid"] = GATE_SHUT       # load_object_placement's stamp
			d["skin"] = {}
			gates.append(d)
			continue
		if int(d["op"]) in LIFT_OPS or int(d["op"]) in WALL_OPS:
			d["node"] = objs.find_child("l%03d" % int(d["slot"]), true, false) if objs else null
			d["tiles"] = geometry.find_child("t%03d" % int(d["slot"]), true, false) if geometry else null
			d["state"] = 0
			d["counter"] = 0
			d["scale"] = 0
			d["skin"] = {}
			# the drawn tile of each cell of the tile table, as the loader left it
			var hi := int(d["hi"])
			var drawn := []
			for e in d["stamps"][1]:
				drawn.append(int(e[2][2 if hi == 3 else 3]))
			d["drawn"] = drawn
			if d["node"]:
				d["node"].visible = false
			if int(d["op"]) in WALL_OPS:
				d["lock"] = int(d["tail"][0])
				d["b1"] = 0
				walls.append(d)
			else:
				lifts.append(d)
			continue
		d["node"] = objs.find_child("d%03d" % int(d["slot"]), true, false) if objs else null
		d["yaw0"] = int(d["yaw"])
		d["state"] = 0
		d["counter"] = 0x3e7
		d["push"] = 0
		if d.has("px"):                # a leaf of its own node, the row's partner
			d["pnode"] = objs.find_child("d%03d" % int(d["partner"]), true, false) if objs else null
			d["pyaw0"] = int(d["pyaw"])
		doors.append(d)
	made_epoch = KFLevelState.epoch
	level = player._level()
	take_stream(KFLevelState.decoded(level))


# The object section of a level's stream (KFLevelState.decode), over the
# doors: 0xfd puts a door's, a lift's, a gate's or a wall's lock
# (+0x38) back -- the state (+8) is the fresh load's, and the arms take it from
# there: a gate whose lock opens itself rises, a wall whose lock is 0xff opens.
# @orig game:0x8005f770 apply_level_state+0x32c  status:transcribed -- whole: 0xfd's arm over the doors, the lifts, the gates and the hidden walls, the lock put back; the rest of the table is KFLevelState's (46 of 46 streams, tools/levelstate.py)
func take_stream(d: Dictionary) -> void:
	if d.is_empty():
		return
	var ops: Array = d["slots"]
	for o in doors + lifts + gates + walls:
		var row: Array = ops[int(o["slot"])]
		if int(row[0]) == 0xFD:
			_set_lock(o, int(row[1]))


# A swinging door and a lift keep their lock as the placement's tail[0], which
# key_test turns; a gate and a wall have one of their own.
# @port helper -- the lock, wherever this kind keeps it
func _set_lock(d: Dictionary, v: int) -> void:
	if d.has("lock"):
		d["lock"] = v
	else:
		d["tail"][0] = v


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
			e[7] = int(d["lock"]) if d.has("lock") else int(d["tail"][0])


# USE, as player.gd's sub_800305d8 (use_and_menu) hands it on: object_interact
# for the doors -- not while the port follows the emulator, whose doors are
# the game's, nor while the world is held; nor where loot.gd walks the level's
# objects, which asks use_slot of each door in its slot order, as the game's
# one walk does.
# @port engine -- object_interact's call, to _interact where loot.gd does not walk
func use() -> void:
	if KFGame.follow or KFGame.modal:
		return
	if doors.is_empty() and lifts.is_empty() and gates.is_empty() and walls.is_empty():
		return
	var lo := get_node_or_null("../Loot")
	if lo != null and bool(lo.get("loaded")):
		return
	_interact()


# @port engine -- the arms at 15 a second, the nodes turned to the yaw
func _process(dt: float) -> void:
	if doors.is_empty() and lifts.is_empty() and gates.is_empty() and walls.is_empty():
		return
	if KFGame.modal:                  # object_give's frames: they stand still
		return
	# following the emulator, the doors are the game's (follow), drawn here
	if not KFGame.follow:
		acc = minf(acc + dt, 0.25)
		while acc >= 1.0 / TICK_HZ:
			acc -= 1.0 / TICK_HZ
			for d in doors:
				if int(d["state"]) != 0:
					_double(d) if int(d["op"]) in DOUBLE_OPS else _step(d)
			for d in lifts:
				if int(d["state"]) != 0:
					_lift(d)
			for d in gates:
				_gate(d)
			for d in walls:
				_wall(d)
	for d in doors:
		if d["node"]:
			# rot_matrix_y is cos, -sin / sin, cos, so with y and z flipped the
			# game's Ry(t) is a turn of +t about Godot's up axis.
			d["node"].rotation.y = float(int(d["yaw"]) - int(d["yaw0"])) * TAU / 4096.0
		if d.get("pnode"):
			d["pnode"].rotation.y = float(int(d["pyaw"]) - int(d["pyaw0"])) * TAU / 4096.0
	for d in lifts:
		_draw_lift(d)
	for d in gates:
		_draw_gate(d)
	for d in walls:
		_draw_lift(d)


# object_interact's .L18: what USE on a door or a gate (classes 0..2, 0x1b)
# standing still does by its lock -- 0 it opens, else the announce's code:
# 0xff opens, 0xfd and 0xfe too but for type 0xae, 0xf1 and 0x98 "Sealed",
# 0x96 and 0xf0 "Spell is Cast", 0x9a and 0xf2 "Doesn't Open", the rest "Locked".
# @orig game:0x8005e600 object_interact+0x330  status:transcribed
static func use_answer(lock: int, type: int) -> int:
	match lock:
		0xFF:
			return 0
		0xFD, 0xFE:
			return LOCKED if type == 0xAE else 0
		0xF1, 0x98:
			return SEALED
		0x96, 0xF0:
			return SPELL_CAST
		0x9A, 0xF2:
			return DOESNT_OPEN
	return LOCKED


# USE on a door or a gate standing still, by use_answer.
# @port helper -- the answer acted out
func _use(d: Dictionary, lock: int, what: String) -> void:
	var said := use_answer(lock, int(d["type"]))
	if said != 0:
		KFMessages.announce(said)
		return
	d["state"] = 1
	KFInfo.note("door: the %s in slot %d opens" % [what, int(d["slot"])])


# object_interact for the doors alone, where loot.gd does not walk the level's
# objects: every door, lift and gate in slot order (use_slot).
# @orig game:0x8005e2d0 object_interact  status:partial -- the doors' walk alone, classes 0 to 5 and 0x1b (use_slot), for a scene loot.gd does not walk; loot.gd _interact is the whole walk
func _interact() -> void:
	var ks := []
	for d in doors + lifts + gates:
		ks.append(int(d["slot"]))
	ks.sort()
	for k in ks:
		use_slot(k)


# object_interact for slot `k` if it is a door, a lift or a gate: true if it
# is, answered or not. find_object's test first -- for a swinging or a double
# door (classes 1, 0 and 0x1b) the player's point 0x1f4 up moved along the
# door's own yaw, 0x700 ahead for 0x1b, 0x700 back for 0 and 0x400 back for 1,
# within the type's reach plus 0x320 of the door, the record's +0xc as its
# top, and the door within 0x200 of the facing from that point; for a gate
# and a lift (2 to 5) the plain test, the type's +8 as its top. Then a lift
# (3 to 5, .L17) at state 0 opens on a lock of 0xff and says "Locked" to any
# other; a door or a gate (0 to 2, .L18) at state 0 answers by use_answer.
# @orig game:0x8005e5d8 object_interact+0x308  status:transcribed -- .L17, classes 3 to 5; .L18 is use_answer's
# @orig game:0x80045c7c find_object  status:partial -- its points and tests for classes 0, 1 and 0x1b and the plain test for 2 to 5; barrels.gd find_object is the whole
func use_slot(k: int) -> bool:
	var c: KFCollision = player.coll
	for d in lifts:
		if int(d["slot"]) != k:
			continue
		if int(d["state"]) != 0:
			return true
		var py: int = player.gy + USE_UP
		if _in_range(int(d["x"]), int(d["y"]), int(d["z"]), player.gx, py, player.gz,
				int(d["reach"]) + USE_REACH, int(d["top"]), USE_OWN) < 0:
			return true
		if not _facing(player.facing,
				c.vec_angle(int(d["x"]) - player.gx, int(d["z"]) - player.gz), USE_FACING):
			return true
		if int(d["tail"][0]) != 0xFF:
			KFMessages.announce(LOCKED)
			return true
		d["state"] = 1
		KFInfo.note("door: the lift door in slot %d opens" % k)
		return true
	for d in gates:
		if int(d["slot"]) != k:
			continue
		if int(d["state"]) != 0:
			return true
		if _in_range(int(d["x"]), int(d["y"]), int(d["z"]), player.gx, player.gy + USE_UP, player.gz,
				int(d["reach"]) + USE_REACH, int(d["top"]), USE_OWN) < 0:
			return true
		if not _facing(player.facing,
				c.vec_angle(int(d["x"]) - player.gx, int(d["z"]) - player.gz), USE_FACING):
			return true
		_use(d, int(d["lock"]), "gate")
		return true
	for d in doors:
		if int(d["slot"]) != k:
			continue
		if int(d["state"]) != 0:
			return true
		var yaw := int(d["yaw"])
		var along: int = USE_POINT[int(d["op"])]
		# Ry(yaw) . (along, 0, 0) = (cos * along, 0, sin * along)
		var px: int = player.gx + ((c.game_cos(yaw) * along) >> 12)
		var pz: int = player.gz + ((c.game_sin(yaw) * along) >> 12)
		if _in_range(int(d["x"]), int(d["y"]), int(d["z"]), px, player.gy + USE_UP, pz,
				int(d["reach"]) + USE_REACH, int(d["height"]), USE_OWN) < 0:
			return true
		var ang := c.vec_angle(int(d["x"]) - px, int(d["z"]) - pz)
		if not _facing(player.facing, ang, USE_FACING):
			return true
		_use(d, int(d["tail"][0]), "door")
		return true
	return false


# @orig game:0x8004814c object_interpreter+0x113c  status:verified -- opcode 1's arm: the swing, the shove, the stamps and the wait; 226 of 226 recorded steps (emu/bp24.lua, tools/doors.py); its sounds as it starts (0x800481e4) and as it shuts (0x80048448) transcribed
func _step(d: Dictionary) -> void:
	var c: KFCollision = player.coll
	if int(d["state"]) == 1:
		d["state"] = 2
		d["counter"] = 0
		d["push"] = player.facing
		KFAudio.get_audio().door(d)     # 0x800481e4, object_sound(it, row +0xf)
	var n := int(d["counter"])
	d["counter"] = n + 1
	if n < OPENING:
		if n < SHOVE_UNTIL and _facing((int(d["push"]) + 0x800) & 0xFFF, int(d["yaw0"]), 0x384) \
				and _facing(int(d["push"]),
					c.vec_angle(int(d["x"]) - player.gx, int(d["z"]) - player.gz), 0x400):
			# Ry(a) . (0, 0, -0x4c) = (-sin * -0x4c, 0, cos * -0x4c)
			var a := (int(d["yaw0"]) + 0x800) & 0xFFF
			player.gx += (-c.game_sin(a) * SHOVE) >> 12
			player.gz += (c.game_cos(a) * SHOVE) >> 12
			player.stf_speed = 0
			player.fwd_speed = SHOVE
		d["yaw"] = int(d["yaw"]) + SWING
		if n == STAMP_OPEN:
			_stamp(d, 0)
		elif n == LAST_SWING:
			d["counter"] = WAIT_FROM
		return
	if n < CLOSE_AT:
		return
	if n < DONE_AT:
		if n == CLOSE_AT:
			var a := int(d["yaw0"])
			var qx: int = int(d["x"]) + ((c.game_cos(a) * 0x400) >> 12)
			var qz: int = int(d["z"]) + ((c.game_sin(a) * 0x400) >> 12)
			# @orig game:0x80028e48 player_in_range  status:transcribed
			if _in_range(player.gx, player.gy, player.gz, qx, int(d["y"]), qz,
					CLEAR + PLAYER_R, PLAYER_BODY, int(d["height"])) >= 0:
				d["counter"] = CLOSE_AT
				return
			_stamp(d, 2)
			KFAudio.get_audio().door(d)     # 0x80048448, as it shuts
		d["yaw"] = int(d["yaw"]) - SWING
		return
	d["state"] = 0


# @port helper -- hands double_step the player, the doorway test and the stamps
func _double(d: Dictionary) -> void:
	var w := {"x": player.gx, "z": player.gz, "facing": player.facing,
		"view": int(player.view_angles()[1]), "saved": int(saved[int(d["op"])]),
		"stf": player.stf_speed, "fwd": player.fwd_speed}
	double_step(d, w, player.coll, func() -> bool: return _double_clear(d),
		func(k: int) -> void: _stamp(d, k), func() -> void: KFAudio.get_audio().door(d))
	player.gx = int(w["x"])
	player.gz = int(w["z"])
	player.stf_speed = int(w["stf"])
	player.fwd_speed = int(w["fwd"])
	saved[int(d["op"])] = int(w["saved"])


# The point the doorway is asked about, 0x700 along the door's yaw: behind a
# class-0x1b door, ahead of a class-0 one.
# @port helper -- Ry(yaw0) . (off, 0, 0), as the arm's rot_matrix_y and ApplyMatrixLV give it
static func double_query(d: Dictionary, c: KFCollision) -> Vector2i:
	var off: int = DOUBLE_POINT[int(d["op"])]
	var a := KFWeapon.s16(int(d["yaw0"]))
	return Vector2i(int(d["x"]) + ((c.game_cos(a) * off) >> 12),
		int(d["z"]) + ((c.game_sin(a) * off) >> 12))


# One frame of opcodes 0x1b's and 0's arm on d's state, counter and two yaws;
# `w` the player as the arm sees them (x, z, facing, view, this opcode's saved
# word, stf, fwd), `clear` collide_query about the doorway and `stamp(k)` the
# template k along. tools/doors.py double_step; +1 and +0xe of the leaves, and
# the partner's class, are not kept: nothing the port draws reads them.
# @orig game:0x80047858 object_interpreter+0x848  status:verified -- opcode 0x1b's arm; 18200 of 18200 frames of the game's own arms (tools/doors.py double_game_runs, both opcodes), the calls in order and all of RAM but the stack, the object_sounds among them (tools/doors.py logs them); played where the door stands
# @orig game:0x80047cbc object_interpreter+0xcac  status:verified -- opcode 0's, the same arm with the leaf the other way round and the doorway's point ahead
static func double_step(d: Dictionary, w: Dictionary, c: KFCollision, clear: Callable,
		stamp: Callable, sound := Callable()) -> void:
	if int(d["state"]) == 0:
		return
	var has := d.has("px")
	var yaw0 := KFWeapon.s16(int(d["yaw0"]))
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
		if n < SHOVE_UNTIL and _facing(KFWeapon.s16(int(w["saved"]) + 0x800), yaw0, 0x384):
			var push := false
			if has:
				push = _facing(KFWeapon.s16(int(w["saved"])), KFWeapon.s16(c.vec_angle(
					int(d["px"]) - int(w["x"]),
					int(d["pz"]) - int(w["z"]))), 0x400)
			if not push:
				push = _facing(KFWeapon.s16(int(w["view"])), KFWeapon.s16(c.vec_angle(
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
			stamp.call(DOUBLE_SHUT)
			if sound.is_valid():
				sound.call()            # 0x80047c64 (0x1b), 0x800480e8 (0)
		d["yaw"] = (int(d["yaw"]) - turn) & 0xFFFF
		if has:
			d["pyaw"] = (int(d["pyaw"]) + turn) & 0xFFFF
		return
	d["state"] = 0


# collide_query(the doorway's point, the door's y, 0xbb8, its height, 0xc0): the
# creatures awake, then the player; the door's own mark, radius 0xbb8, covers
# the point, so the cell's count is never what answers.
# @port helper -- as _gate_clear
func _double_clear(d: Dictionary) -> bool:
	var q := double_query(d, player.coll)
	var y := int(d["y"])
	var h := int(d["height"])
	var an := get_node_or_null("../Actors")
	if an and an.has_method("in_range_of") and an.in_range_of(q.x, y, q.y, DOUBLE_CLEAR, h) != -1:
		return false
	return _in_range(player.gx, player.gy, player.gz, q.x, y, q.y, DOUBLE_CLEAR + PLAYER_R,
		PLAYER_BODY, h) < 0


# @port helper -- hands lift_step the doorway test and the stamps
func _lift(d: Dictionary) -> void:
	lift_step(d, func() -> bool: return _lift_clear(d),
		func(t: int, sel: int) -> void: _stamp_table(d, t, sel),
		func() -> void: KFAudio.get_audio().door(d))


# One frame of the lift arm (0x800470c4) on d's state, counter and scale;
# `clear` answers collide_query about the doorway and `stamp(t, sel)` lays
# table t down. tools/doors.py lift_step, which selftest.gd holds this to.
# @orig game:0x800470c4 object_interpreter+0xb4  status:verified -- opcode 3's arm: the lift, the stamps and the wait; 3528 of 3528 recorded steps of doors 51 and 123 over 15 lifts (emu/bp27.lua, tools/doors.py); its sound as it starts moving, object_sound(it, row +0xf), transcribed
# @orig game:0x80047290 object_interpreter+0x280  status:transcribed -- opcode 4's, the same arm with its own tables
# @orig game:0x80047444 object_interpreter+0x434  status:transcribed -- opcode 5's
static func lift_step(d: Dictionary, clear: Callable, stamp: Callable,
		sound := Callable()) -> void:
	var st := int(d["state"])
	if st == 0:
		return
	if st == 1:
		if int(d["counter"]) == 0:
			if sound.is_valid():
				sound.call()            # 0x80047118 (3), 0x800472d4 (4), 0x80047488 (5)
			stamp.call(1, 1)
			d["scale"] = 0x1000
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
	elif st == 0x15:
		d["counter"] = (int(d["counter"]) - LIFT_RATE) & 0xFFFF
		if int(d["counter"]) != 0 and int(d["counter"]) < 0x8000:
			return
		stamp.call(1, 0)
		d["counter"] = 0
		d["state"] = 0
		d["scale"] = 0
	else:
		d["state"] = (st + 1) & 0xFFFF


# collide_query(x, y, z, 0x700, 0xc80, 0xc0) is 0: no awake creature within
# its radius + 0x700 of the door (actor_in_range) and the player not within
# 0x700 + 0x320 (player_in_range). The cell's occupancy count, asked first,
# follows from either: each marks every cell within its radius + 0x800.
# @orig game:0x80033f38 collide_query  status:verified -- the doorway test the lift arm asks, against bp27's answers: the player (0x80) 1078 of 1078, the creatures (0x40) 457 of 457 with the ones near listed
func _lift_clear(d: Dictionary) -> bool:
	var x := int(d["x"])
	var y := int(d["y"])
	var z := int(d["z"])
	var an := get_node_or_null("../Actors")
	if an and an.has_method("in_range_of") and an.in_range_of(x, y, z, LIFT_CLEAR, LIFT_OWN) != -1:
		return false
	# @orig game:0x80028e48 player_in_range  status:transcribed
	return _in_range(player.gx, player.gy, player.gz, x, y, z, LIFT_CLEAR + PLAYER_R,
		PLAYER_BODY, LIFT_OWN) < 0


# @port helper -- hands gate_step the gateway test and stamp_rect, keeping the template laid
func _gate(d: Dictionary) -> void:
	gate_step(d, func() -> bool: return _gate_clear(d),
		func(k: int) -> void:
			_stamp(d, k * int(d["w"]))
			d["laid"] = k,
		func() -> void: KFAudio.get_audio().door(d))


# One frame of the gate's arm (0x800475f8) on d's state, counter and lock;
# `clear` answers collide_query about the gateway, `stamp(k)` lays the
# template k gate-widths along down. tools/doors.py gate_step.
# @orig game:0x800475f8 object_interpreter+0x5e8  status:verified -- 520 of 520 frames of the game's own arm, run over silv1 by tools/mipsrun.py (four gates: three turns and a lock that opens itself; the doorway test scripted), as tools/doors.py gate_step; no recording of a gate yet; its sound as it starts moving, object_sound(it, row +0xf), transcribed
static func gate_step(d: Dictionary, clear: Callable, stamp: Callable,
		sound := Callable()) -> void:
	var st := int(d["state"])
	var auto := (((int(d["lock"]) + 0x6A) & 0xFF) < 0x31) and (int(d["lock"]) & 1) != 0
	if st == 0:
		if auto:
			d["state"] = 1
		return
	if st == 1:
		if int(d["counter"]) == 0:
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
func _wall(d: Dictionary) -> void:
	var r: Array = d["rect"]
	wall_step(d, func() -> bool: return KFObjects.player_in_rect(player.gx, player.gz,
			int(r[0]), int(r[1]), int(r[2]), int(r[3]), player.gy, int(r[4])),
		func(sel: int) -> void: _stamp_table(d, 1, sel))


# One frame of the hidden wall's arm (0x80048ecc) on d's state, counter,
# scale, lock and +1; `inside` is player_in_rect over its rectangle,
# `stamp(sel)` lays its table down. tools/doors.py wall_step.
# @orig game:0x80048ecc object_interpreter+0x1ebc  status:verified -- opcode 0x54's arm: 140 of 140 frames of the game's own, run over a1 by tools/mipsrun.py with the player put in its rectangle (one that stays open, one that shuts), as tools/doors.py wall_step
static func wall_step(d: Dictionary, inside: Callable, stamp: Callable) -> void:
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
		d["scale"] = 0x1000
		return
	if st == 0x20:
		d["counter"] = (int(d["counter"]) + 0x80) & 0xFFFF
		if int(d["counter"]) < 0xFFF:
			return
		d["b1"] = 0
		d["counter"] = 0
		d["state"] = 0
		stamp.call(0)
		d["scale"] = 0
		return
	if st == 0x63:
		return
	d["state"] = (st + 1) & 0xFFFF


# collide_query(the gate, 0x1130, 0xc80, 0xc0) is 0: no awake creature within
# its radius + 0x1130 and the player not within 0x1130 + 0x320.
# @orig game:0x80033f38 collide_query  status:transcribed -- the gateway's test, as the lift's with 0x1130
func _gate_clear(d: Dictionary) -> bool:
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
func _draw_gate(d: Dictionary) -> void:
	var nd: Node3D = d["node"]
	if nd == null:
		return
	if (d["skin"] as Dictionary).is_empty():
		if not KFAnim.models.has(int(d["model"])):
			KFAnim.load_from("res://anim%02d.json" % player._level())
		d["skin"] = KFAnim.skin(nd, int(d["model"]))
	if not (d["skin"] as Dictionary).is_empty():
		KFAnim.animate(d["skin"], int(d["anim"]), int(d["counter"]))


# stamp_table (0x800443c8) with the cells worked out at export: table 0 is the
# shape, 1 the tile; `sel` picks an entry's first four bytes or its last. 0xfc
# leaves a shape and 0xff a tile as it is. The grid bytes (KFGrid, the game's
# level_grid) take both layers' shapes (+3) and tiles (+0) -- the upper layer
# is `hi`, byte +5 unless b0 is 1 -- and the port's collision cells and
# collision.upper copy are brought into step with them. The tiles of the
# drawn layer are kept in `drawn` to show or hide the door's tNNN cells.
# @orig game:0x800443c8 stamp_table  status:transcribed -- the whole table (shapes 0xfc, tiles 0xff) over the cells tools/level3d.py worked out at export, into KFGrid's bytes and the collision copies: objplace.gd stamp_table's arithmetic (verified through the loader's cases) in a copy no check runs itself (BACKLOG.md §12); the flag byte (0xff here) not carried
func _stamp_table(d: Dictionary, t: int, sel: int) -> void:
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
	var g := KFGrid.bytes
	var has_grid := g.size() == KFGrid.SIZE
	var entries: Array = d["stamps"][t]
	for i in entries.size():
		var e: Array = entries[i]
		var cx := int(e[0])
		var cz := int(e[1])
		if cx < 0 or cx >= 80 or cz < 0 or cz >= 80:
			continue
		var q: Array = e[2]
		var b := sel * 4
		var cell := cz * 80 + cx
		var o := cell * 6
		var base := cell * KFGrid.CELL
		if has_grid:
			if int(q[b]) != 0xFC:
				g[base + ghi + 3] = int(q[b])
			if int(q[b + 1]) != 0xFC:
				g[base + glo + 3] = int(q[b + 1])
			if int(q[b + 2]) != 0xFF:
				g[base + ghi] = int(q[b + 2])
			if int(q[b + 3]) != 0xFF:
				g[base + glo] = int(q[b + 3])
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
	KFGrid.bytes = g
	player.coll.cells = cells
	player.coll.upper = upper


# What render_walk and draw_terrain make of it: the model while the scale is not
# 0, at the counter's frame of its animation, and the door's cells while their
# tile is one draw_terrain draws.
# @orig game:0x8003e34c draw_model_plain  status:partial -- the model while the scale is not 0, at the counter's frame
# @orig game:0x8003c1b8 draw_terrain+0x1e8  status:transcribed -- a cell is drawn while its tile is under 0xf0: draw_terrain's test, not draw_tile's
func _draw_lift(d: Dictionary) -> void:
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
				if want != int(d.get("laid", GATE_SHUT)):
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
			if open != bool(d.get("open", false)):
				_stamp(d, 0 if open else 2)
		else:
			d["scale"] = third
			var tile := state != 0
			var shape := (state == 1 and counter >= LIFT_PASSABLE) \
				or (state >= 2 and state <= LIFT_WAIT)
			if tile != bool(d.get("tile_open", false)):
				_stamp_table(d, 1, 1 if tile else 0)
			if shape != bool(d.get("shape_open", false)):
				_stamp_table(d, 0, 1 if shape else 0)
		return


# stamp_rect (0x800445b8) over the port's collision cells, with the mask the
# doors and gates use (0x2d): layer 1's rotation (added to by the turn), its
# shape, and bit 0x40 of its +9 -- the fence, a wall to the creatures alone,
# which an open gate's template has and a shut one's has not. The tile (mask 1)
# is the same in the templates the port's levels use. `shift` is where the
# template sits relative to p[+0x13]: 0 open, 1 closed, 2 closed again.
# @orig game:0x800445b8 stamp_rect  status:transcribed
func _stamp(d: Dictionary, shift: int) -> void:
	d["open"] = shift == 0
	var t: Array = d["tail"]
	var b0 := int(d["b0"])
	if not (b0 & 2):
		return
	var sx := int(t[3]) + shift
	var sz := int(t[4])
	var dx := int(t[1])
	var dz := int(t[2])
	var w := int(d["w"])
	var h := int(d["h"])
	if sx == 0xFF or dx == 0xFF or w == 0xFF:
		return
	var rot := (-(int(d["yaw0"]) >> 10)) & 3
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
			if MASK & 4:
				cells[o * 6 + 4] = (cells[s * 6 + 4] + rot) & 3
			if MASK & 8:
				cells[o * 6 + 3] = cells[s * 6 + 3]
			if MASK & 0x20 and not fence.is_empty():
				fence[o] = (fence[o] & 1) | (fence[s] & 2)
			s += 1
			o += step
		src += 80
		dst += row
	player.coll.cells = cells
	player.coll.fence = fence


# stamp_rect (0x800445b8) as a level's own code asks it, any mask: a w x h
# block of layer-1 cells from (sx, sz) to (dx, dz), turned by (-(angle >> 10))
# & 3 quarter turns, the fields the mask picks of those the port's cells keep
# -- 2 the height, 4 the rotation (added to by the turn), 8 the shape, 0x10
# +0x9's lighting class (low six bits), 0x20 its fence, 0x40 its top bit;
# nothing unless b0 & 2, or when sx, dx or w is 0xff. The level grid
# (KFGrid, the game's level_grid) takes every field; the collision cells and
# its upper tile, lighting and fence copies are brought into step with it.
# @orig game:0x800445b8 stamp_rect  status:transcribed -- the whole mask over KFGrid's bytes, the collision copies kept in step: a copy of objplace.gd stamp_rect (verified through the loader's cases) that no check runs itself (BACKLOG.md §12); tools/doors.py's runtime stamps are mask 0x2d
func stamp_rect(b0: int, sx: int, sz: int, dx: int, dz: int, w: int, h: int, ang: int,
		mask: int) -> void:
	if sx == 0xFF or dx == 0xFF or w == 0xFF or not (b0 & 2):
		return
	var rot := (-(KFWeapon.s16(ang) >> 10)) & 3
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
	var upper: PackedByteArray = player.coll.upper
	var light: PackedByteArray = player.coll.light
	var grid := KFGrid.bytes
	var has_grid := grid.size() == KFGrid.SIZE
	var src := sz * 80 + sx
	var dst := dz * 80 + dx
	for _r in h:
		var s := src
		var o := dst
		for _c in w:
			var si := s * KFGrid.CELL + 5
			var di := o * KFGrid.CELL + 5
			if has_grid:
				if mask & 1:
					grid[di] = grid[si]
				if mask & 2:
					grid[di + 1] = grid[si + 1]
				if mask & 4:
					grid[di + 2] = (int(grid[di + 2]) & 0xFC) | (((int(grid[si + 2]) & 3) + rot) & 3)
				if mask & 8:
					grid[di + 3] = grid[si + 3]
				if mask & 0x10:
					grid[di + 4] = (int(grid[di + 4]) & 0xC0) | (int(grid[si + 4]) & 0x3F)
				if mask & 0x20:
					grid[di + 4] = (int(grid[di + 4]) & 0xBF) | (int(grid[si + 4]) & 0x40)
				if mask & 0x40:
					grid[di + 4] = (int(grid[di + 4]) & 0x7F) | (int(grid[si + 4]) & 0x80)
			if mask & 2:
				cells[o * 6 + 5] = (int(grid[di + 1]) if has_grid else cells[s * 6 + 5])
			if mask & 4:
				cells[o * 6 + 4] = (((int(grid[di + 2]) & 3) if has_grid else (cells[s * 6 + 4] + rot) & 3))
			if mask & 8:
				cells[o * 6 + 3] = (int(grid[di + 3]) if has_grid else cells[s * 6 + 3])
			if mask & 1 and not upper.is_empty() and has_grid:
				upper[o] = grid[di]
			if (mask & 0x10) and has_grid and light.size() >= 2 * 80 * 80:
				light[o * 2 + 1] = int(grid[di + 4]) & 0x3F
			if mask & 0x20 and not fence.is_empty():
				if has_grid:
					fence[o] = (int(fence[o]) & 1) | (2 if grid[di + 4] & 0x40 else 0)
				else:
					fence[o] = (int(fence[o]) & 1) | (int(fence[s]) & 2)
			s += 1
			o += step
		src += 80
		dst += row
	player.coll.cells = cells
	player.coll.fence = fence
	player.coll.upper = upper
	player.coll.light = light
	KFGrid.bytes = grid


# facing_test (0x80016a2c): is `b` within `tol` of `a`, either way round.
# @orig game:0x80016a2c facing_test  status:transcribed
static func _facing(a: int, b: int, tol: int) -> bool:
	var d := (a - b) & 0xFFF
	return d <= tol or d >= 0x1000 - tol


# in_range (0x80016ec8): KFCollision's, which tools/routines.py holds to the
# game's own answers -- this copy once lacked the skip for y 0xffff.
# @port helper -- in_range through KFCollision
func _in_range(ax: int, ay: int, az: int, x: int, y: int, z: int, r: int,
		top := 0, own := 0) -> int:
	return player.coll.in_range(ax, ay, az, x, y, z, r, top, own)
