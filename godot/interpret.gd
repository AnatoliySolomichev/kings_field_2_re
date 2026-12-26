class_name KFInterpret
extends RefCounted
# object_interpreter's walk over the running world: every slot of the object
# table in turn, and each one's arm by its opcode, as game_main's frame calls
# it third, before player_controller (player.gd _tick, through loot.gd
# objects_frame).
#
# The arms are each in their module, held to the game's own there; the switch
# is KFObjects.arm_of and the order KFObjects.walk_plan, which this follows.
# Until 2026-12-25 the modules' groups ran one after another -- the scenes'
# rectangles, the doors, then the chests and things, the pedestals, the lake,
# the levers, the traps, the triggers, the marks and the teleports, with the
# crossings and the sky's zones on clocks of their own. So an arm that writes
# another slot -- a lever's or a pedestal's lock on a gate, a trigger's
# object_signal -- was met a frame late whenever the module of the slot it
# wrote had run already; in the game that is so only of a slot before it.
#
# Every module's rows are views of the table's records (objrec.gd).
# The arms written over the game's bytes (the levers, the lake) share one set
# of them while they follow one another: taken out as the first with work to
# do is met, put back before an arm that runs on anything else.
#
# @exe game

const DOUBLE_OPS := [0x00, 0x1B]
const DOOR_OPS := [0x00, 0x01, 0x1B]
const LIFT_OPS := [0x03, 0x04, 0x05]
const GATE_OP := 0x02
const WALL_OP := 0x54
const ZONE_OP := 0xE3
const CROSS_OP := 0xE0

var lt: Node                       # loot.gd
var dr: Node                       # doors.gd
var cr: Node                       # crossing.gd
var sky: Node                      # sky.gd
var own := {}                      # slot -> what its module keeps of it: a door's, a pedestal's, a lever's, a trap's
var w = null                       # the game's bytes, open for the arms that share them
var log = null                     # worldcheck.gd's: every slot met, [slot, opcode], when it is an Array


# @port engine -- the modules the arms are in, and whose slot is whose
func _init(loot: Node) -> void:
	lt = loot
	dr = lt.get_node_or_null("../Doors")
	cr = lt.get_node_or_null("../Crossing")
	sky = lt.get_node_or_null("../Sky")
	if dr:
		for d in dr.doors + dr.lifts + dr.gates + dr.walls:
			own[int(d["slot"])] = d
	for pd in lt.pedestals:
		own[int(pd["slot"])] = pd
	for k in lt.levers + lt.traps:
		own[int(k)] = lt.held_locks[k]


# A slot's +4 as it stands: the record in the table, or what its module
# keeps of it until the frame's end brings the table up to date.
# @port helper -- lbu 4(record), wherever the port keeps it
func op_at(k: int) -> int:
	if own.has(k):
		return int(own[k]["op"])
	return KFObjTable.u8(k, 4)


var at := 0                          # the slot a walk an arm held goes on from
static var next_at := 0              # the same handed over by the world before (player.gd resume)


# The walk: every slot whose +4 is not 0xff as it is met, its arm run -- so
# what an arm writes of a later slot that one's arm sees in the same frame.
# It stops where the port has to let frames go by that the game runs inside
# the arm (a pad's warp on its own level, a light), and goes on from the next
# slot once they have (`at`, player.gd's frame); for good where the level goes.
# @orig game:0x80047010 object_interpreter  status:verified -- tools/objectframe.py: 1920 of 1920 frames of the game's own over level 0, the 396 records, rand and the player's place after each (38520 of 38520 over all 28 levels as it was made); each arm its module's, held to the game's own one by one (PORT.md lists them); worldcheck.gd holds the order to KFObjects.walk_plan; current_object and current_object_type (0x80198394, 0x80198390) are the arms' arguments here
func walk() -> void:
	var from := at
	at = 0
	for k in range(from, KFObjTable.COUNT):
		var op := op_at(k)
		if op == KFObjects.SKIP:
			continue
		if log != null:
			log.append([k, op])
		var on := arm(k, op)
		if KFGame.modal and lt.player != null and lt.player.has_method("_holds") and lt.player._holds():
			at = k + 1
			break
		if not on:
			break
	close()


# One slot's arm: the switch at 0x800470bc over the modules. False when the
# walk is to stop.
# @orig game:0x800470bc object_interpreter+0xac  status:verified -- the switch, arm for arm as KFObjects.arm_of (236 of 236 opcodes against the game's own table) names them, and through the objects' frames (tools/objectframe.py); 0x08, 0x11, 0x31, 0x57 and 0x59, which no level places, are not called from here
func arm(k: int, op: int) -> bool:
	if op in KFLevers.OPS:
		_lever(k, op)
		return true
	if lt.lake.has(k):                  # 0x5f, and level 2's entry 9 for the switch's 0xa6
		_lake(k)
		return true
	if op == KFScenes.SCENE_OP and w == null and not lt.scene_asks(k):
		return true
	close()
	if own.has(k):
		var d = own[k]                  # a pedestal's is its record
		if op in DOOR_OPS:
			if int(d["state"]) != 0:
				dr._double(d) if op in DOUBLE_OPS else dr._step(d)
		elif op in LIFT_OPS:
			if int(d["state"]) != 0:
				dr._lift(d)
		elif op == GATE_OP:
			dr._gate(d)
		elif op == WALL_OP:
			dr._wall(d)
		elif lt.trap_rows.has(k):
			return lt.trap_arm(k)
		else:
			lt._pedestal(d)             # 0x18, and level 7's entry 9 for its 0xa7
		return true
	if lt.rows.has(k):
		lt.row_arm(k)
		return true
	match op:
		0x09:
			KFObjects.hide_named(k)
		0xE6, 0x12, 0x16:
			lt.mark_arm(k)
		KFTriggers.OP:
			lt.trigger_arm(k)
		KFScenes.SCENE_OP:
			lt.scene_arm(k)
		KFTeleports.OP, KFTeleports.FADE_OP:
			lt.teleport_arm(k)
		ZONE_OP:
			if sky:
				sky.zone(k, lt.player.gx, lt.player.gz)
		CROSS_OP:
			if cr:
				cr.arm(k)
	return true


# A lever's, a tree's or a slab's arm (levers.gd), over the shared bytes:
# taken out for one with work to do, and once out run whatever its state,
# which the arm tests itself.
# @port engine -- opcodes 0x53, 0x56 and 0x58 over the game's bytes
func _lever(k: int, op: int) -> void:
	var h = lt.held_locks[k]
	if w == null and not KFLevers.busy(op, int(h["state"]), int(h["b39"]), int(h["scale"])):
		return
	KFLevers.arm(open()["m"], k)


# A lake slot's arm (lake.gd): the stones' 0x5f and the switch's entry 9,
# which do nothing but in states 1 to 4. The switch sets the stones off, and
# those after it lay their stamps in the same frame.
# @port engine -- level 2's lake over the game's bytes
func _lake(k: int) -> void:
	if w == null:
		var st := KFObjTable.u16(k, 8)
		if st < 1 or st > 4:
			return
	var m: Dictionary = open()["m"]
	if not m.has("lake"):
		m["lake"] = true
		for i in lt.lake_words.size():
			KFLevelIn.wr(m, KFLake.PATTERNS + 4 * i, int(lt.lake_words[i]), 4)
	KFLake.arm(lt.player._level(), m, k)


# @port engine -- the port's fields out as the game's bytes, once for the arms that follow one another
func open() -> Dictionary:
	if w == null:
		KFTalk.load_level(lt.player._level())
		w = lt._bytes()
	return w


# @port engine -- what those arms wrote back into the port's fields, and their calls acted
func close() -> void:
	if w == null:
		return
	var done: Dictionary = w
	w = null
	lt._bytes_back(done)
	lt._act(done["m"]["calls"])
