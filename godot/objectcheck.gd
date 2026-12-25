extends SceneTree
# A level's objects run frame by frame beside the game's own
# object_interpreter: the world's scene put up, the player set down where
# tools/objectframe.py set them, USE pressed where it pressed, and after every
# frame the whole object table -- 396 records of 68 bytes -- and where rand
# stands held to the game's.
#
#   python3 tools/objectframe.py --export out/godot [LEVEL ...]
#   godot-4 --headless --path out/godot --script res://objectcheck.gd [-- LEVEL ...]
#
# A sequence stops at its first difference. What the port keeps beside the
# table is read from where it keeps it (the traps' and the pads' fields,
# loot.gd held_locks); what is not compared, and why, is `_spared`.
#
# @port-file check -- the objects' frames against the game's own
# @exe game

const STRIDE := 0x44
# a door's, a lift's, a gate's or a hidden wall's own clock and speeds, which
# doors.gd keeps and holds to the game's arms one by one (tools/against.py)
const DOORS := [0, 1, 2, 3, 4, 5, 0x1B, 0x54]
const DOOR_BYTES := [1, 0xA, 0xB, 0xE, 0xF, 0x2C, 0x2D, 0x2E, 0x2F, 0x30, 0x31, 0x40, 0x41, 0x42, 0x43]
# held_locks' keys and where the game has them: [key, offset, bytes]
const HELD := [["b40", 0x40, 1], ["ha", 0xA, 2], ["x", 0x14, 4], ["z", 0x1C, 4], ["b0", 0, 1], ["b1", 1, 1],
	["b42", 0x42, 1], ["b43", 0x43, 1], ["state", 8, 2], ["lock", 0x38, 1], ["scale", 0x2C, 2], ["yaw", 0x26, 2]]

# a creature's fields as a level comes in, before anything wakes it: [the key, offset, bytes]
const CREATURE := [["cat", 0, 1], ["st", 9, 1], ["px", 0x2C, 4], ["py", 0x30, 4], ["pz", 0x34, 4],]

var world: Node
var level := 0
var queue := []
var seqs := 0
var n := 0
var ok := 0
var whole := 0
var came := 0
var returns := 0
var gone := {}                        # the sequence whose level has been left
var first := ""


# @port check -- the sequences' file
func _file() -> String:
	return "res://objectframes.json"


# @port check -- what the counts are of
func _counted() -> String:
	return "the objects' frames: %d of %d frames of the game's own object_interpreter over the whole table, %d of %d sequences whole; %d of %d levels left and come back to" % [
		ok, n, whole, seqs, came, returns]


# @port check -- the story so far, for a check whose sequences have one (framecheck.gd)
func _told(_s: Dictionary) -> void:
	pass


# @port check -- the level's sequences
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var d = JSON.parse_string(FileAccess.get_file_as_string(_file()))
	for s in d["sequences"]:
		if args.is_empty() or str(int(s["level"])) in args:
			queue.append(s)
			returns += 1 if s.has("back") else 0
	seqs = queue.size()


# @port check -- a scene made one frame, its sequence run the next, once its nodes have come in; then the level left and come back to
func _process(_dt: float) -> bool:
	if world == null:
		if queue.is_empty() and gone.is_empty():
			print(_counted())
			if first != "":
				print("  first difference: " + first)
			quit(0 if ok == n and n > 0 and came == returns else 1)
			return true
		if gone.is_empty():
			level = int(queue[0]["level"])
			KFLevelState.reset_story_flags(KFItems.new())     # a new game's
			_told(queue[0])
			KFGame.level = level
			KFGame.block = [level, level, level, 0xFF, 0xFF]
			KFCard.port_card = "user://objectcheck_card.mcd"
		else:
			KFRand.next = int(gone["back"][1])
		KFGame.modal = false
		KFObjTable.bytes.fill(0)             # a free slot keeps the level before's bytes, in the game as here
		world = load("res://world%02d.tscn" % level).instantiate()
		root.add_child(world)
		world.process_mode = Node.PROCESS_MODE_DISABLED
		var pl := world.get_node("Player")
		pl.gx = 0
		pl.gy = 0
		pl.gz = 0
		return false
	var why := ""
	if gone.is_empty():
		var s: Dictionary = queue.pop_front()
		if _run(s) and s.has("back"):
			gone = s
			var loot = world.get_node("Loot")
			for k in s["back"][3]:            # a few things taken, and a few made
				if loot.rows.has(int(k)):
					loot.rows[int(k)]["type"] = 0xFF
			for k in s["back"][5]:
				world.get_node("Actors").actors[int(k)]["st"] = 3
			for m in s["back"][4]:
				var row: Array = (m as Array).map(func(v): return int(v))
				loot._made(row[0], KFLevelState.made(row.slice(1), func() -> int: return 0))
	else:
		why = _back()
	root.remove_child(world)
	world.free()
	world = null
	if not gone.is_empty() and gone.has("frames"):
		why = _left()
		gone.erase("frames")
		if why != "":
			gone = {}
	if why != "" and (first == "" or OS.get_environment("KF_EACH") != ""):
		first += ("" if first == "" else "\n    ") + why
	return false


# The stream the level is written into as it is left (tools/objectframe.py
# _back), whole: the creatures, the conversations and the objects.
# @port check -- level_state_write's stream against the game's own
func _left() -> String:
	KFLevelState.flush()
	var want: PackedByteArray = str(gone["back"][0]).hex_decode()
	var got := KFLevelState.stream(level).slice(0, want.size())
	if got == want:
		return ""
	var gd := KFLevelState.decode(want)
	var pd := KFLevelState.decode(got)
	for part in ["actors", "talks"]:
		if str(gd[part]) != str(pd[part]):
			return "level %d, sequence %d, as it is left, %s: the game %s, the port %s" % [level, seqs - queue.size(),
				part, str(gd[part]).left(300), str(pd[part]).left(300)]
	var g: Array = gd["slots"]
	var p: Array = pd["slots"]
	var out := []
	for k in mini(g.size(), p.size()):
		if str(g[k]) != str(p[k]):
			out.append("slot %d type 0x%x: the game %s, the port %s" % [k, KFObjTable.u16(k, 6), str(g[k]), str(p[k])])
	return "level %d, sequence %d, as it is left: %d slots: %s" % [level, seqs - queue.size(), out.size(),
		"; ".join(out.slice(0, 4))]


# @port check -- the table the level comes back with against the game's own
func _back() -> String:
	var loot = world.get_node("Loot")
	loot.objects_frame()
	loot.table_sync()
	var why := _differs(str(gone["back"][2]).hex_decode(), loot)
	if why == "":
		why = _creatures(str(gone["back"][6]).hex_decode())
	gone = {}
	if why == "":
		came += 1
		return ""
	return "level %d, sequence %d, come back to: %s" % [level, seqs - queue.size(), why]


# @port check -- one sequence: the frames until the first that differs
func _run(s: Dictionary) -> bool:
	KFGame.modal = false
	var loot = world.get_node("Loot")
	var pl = world.get_node("Player")
	var an = world.get_node_or_null("Actors")
	if an != null:                          # no creature is awake in the game's runs
		for a in an.actors:
			if a != null:
				a["st"] = 0
	pl.inventory = KFItems.new()
	pl.shielded = 1                         # blows turned away: player_take_hit is stood in for in the game's runs
	loot.objects_frame()                    # the first pass whole: _first_frame runs only its state 0s
	var b: PackedByteArray = str(s["table"]).hex_decode()
	loot.table_sync()
	KFRand.next = int(s["seed"])
	var why := _differs(b, loot)
	if why != "":
		why = "as it comes in: " + why
	var f := 0
	for fr in s["frames"]:
		n += 1
		if why == "":
			var at = fr[0]
			if at != null:
				pl.gx = int(at[0])
				pl.gy = int(at[1])
				pl.gz = int(at[2])
				pl.facing = int(at[3])
				pl.pitch = 0
				pl.seen = [0, int(at[5]), 0]
			loot.objects_frame()
			if at != null and int(at[4]) != 0:
				loot._interact(0)
			loot.table_sync()
			var ch: Array = fr[1]
			for i in range(0, ch.size(), 2):
				b[int(ch[i])] = int(ch[i + 1])
			why = _differs(b, loot)
			if why == "" and KFRand.next != int(fr[2]):
				why = "rand: the game's stands at 0x%x, the port's at 0x%x" % [int(fr[2]), KFRand.next]
			var p: Array = fr[3]
			if why == "" and [pl.gx, pl.gy, pl.gz] != [int(p[0]), int(p[1]), int(p[2])]:
				why = "the player: the game %s, the port %s" % [str(p), str([pl.gx, pl.gy, pl.gz])]
			if why == "" and KFGame.modal:
				why = "the port holds the world, the game does not"
			if why == "":
				ok += 1
			else:
				why = "level %d, sequence %d frame %d: %s" % [level, seqs - queue.size(), f, why]
		f += 1
	if why == "":
		whole += 1
		return true
	if first == "" or OS.get_environment("KF_EACH") != "":
		first += ("" if first == "" else "\n    ") + why
	return false


# The creatures as the level came in, every slot's.
# @port check -- the fields of CREATURE of all 200 slots against the game's table
func _creatures(b: PackedByteArray) -> String:
	var an := world.get_node("Actors")
	for k in 200:
		var o := 0x88 * k
		var a = an.actors[k]
		if (b[o] == 0xFF) != (a == null):
			return "creature %d: the game's category 0x%x, the port has %s" % [k, b[o], "none" if a == null else "one"]
		if a == null:
			continue
		for e in CREATURE:
			var want := b[o + int(e[1])] if int(e[2]) == 1 else (
				b.decode_u16(o + int(e[1])) if int(e[2]) == 2 else b.decode_s32(o + int(e[1])))
			var got := int(a[e[0]]) & (0xFF if int(e[2]) == 1 else 0xFFFF) if int(e[2]) < 4 else int(a[e[0]])
			if got != want:
				return "creature %d's %s, +0x%x: the game 0x%x, the port 0x%x" % [k, e[0], e[1], want, got]
	return ""


# The table as the port has it now against the game's bytes.
# @port check -- every byte of the 396 records but the spared, or "" when alike
func _differs(b: PackedByteArray, loot) -> String:
	var t := KFObjTable.bytes.duplicate()
	for k in loot.held_locks:
		var d: Dictionary = loot.held_locks[k]
		for e in HELD:
			if d.has(e[0]) and loot.trap_rows.has(k):
				for i in int(e[2]):
					t[STRIDE * int(k) + int(e[1]) + i] = (int(d[e[0]]) >> (8 * i)) & 0xFF
	if t == b:
		return ""
	var out := []
	for k in KFObjTable.COUNT:
		var o := STRIDE * k
		if t.slice(o, o + STRIDE) == b.slice(o, o + STRIDE):
			continue
		for i in STRIDE:
			if t[o + i] != b[o + i] and not _spared(int(b[o + 4]), int(b[o + 6]) | int(b[o + 7]) << 8, i):
				out.append("slot %d type 0x%x opcode 0x%x state %d +0x%x: the game 0x%x, the port 0x%x" % [
					k, KFObjTable.u16(k, 6), b[o + 4], b[o + 8], i, b[o + i], t[o + i]])
	return "" if out.is_empty() else "%d bytes: %s" % [out.size(), "; ".join(out.slice(0, 4))]


# What is not held: the doors' own bytes; the other leaf of a double door,
# which doors.gd turns with the first (the leaf has no opcode of its own);
# the slot of the effect an effect's record or a fountain keeps at +0x40,
# effect_spawn being stood in for in the game's runs; and level 7's
# teleports' clock, +0xa, which nothing reads.
# @port check -- whether byte i of a record of opcode op is left out
func _spared(op: int, typ: int, i: int) -> bool:
	if op in DOORS:
		return i in DOOR_BYTES
	if op == 0x62 and (i == 0x3A or i == 0x3B):      # rand's, and the scene draws of its own before it
		return true
	if op == 0xFF and typ != 0xFF and KFObjTable.type_u8(typ, 0) in [0, 1, 0x1B, 0xFF]:
		return i in [1, 0xE, 0xF, 0x26, 0x27]
	if op == 0x1F or op == 0x16 or op == 0x12:
		return i == 0x40 or i == 0x41
	return op == 0xE8 and (i == 0xA or i == 0xB)
