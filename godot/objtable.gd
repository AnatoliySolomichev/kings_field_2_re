class_name KFObjTable
extends RefCounted
# The level's object table as the game keeps it: 396 records of 0x44 bytes at
# object_table (0x80191a5c), byte for byte at the game's offsets -- the step
# from the port's own fields to the game's layout (AGENT.md, "Porting a
# routine"; BACKLOG.md §12).
#
# It starts as tools/objload.py leaves it after the first frame
# (`Load(lv).first_frame().table()`, objtableNN.bin), whose loader part the
# game's own load_object_placement holds byte for byte on every level
# (objload --table: 753 984 of 753 984). It is
# the one place the port keeps an object's record: the rows of loot.gd and
# doors.gd, and the levers' and the traps' (held_locks), are views of it
# (objrec.gd); walk.gd, which render_walk's object loop is, reads it as it
# stands; the levels' own code, whose reads and writes of an object KFLevelIn
# routes here (loot.gd _bytes), has every byte of a record and what it writes
# of one stays.
#
# As a level comes in the port makes this table itself, as level_load does:
# cleared, then the game's loader over the level's records (objplace.gd
# level_in, held to the game's own on every level); the first pass over it
# is the first frame's. load_level -- the table
# objload leaves after the first frame, objtableNN.bin -- is what it falls
# back on when the project has not the records, and what the checks start
# from.
#
# @exe game

const BASE := 0x80191A5C              # object_table
const TYPES_BASE := 0x8018FB3C        # object_type_table: its 300 rows, then the level's 32 at 0x8019175c
const STRIDE := 0x44
const COUNT := 396
const SIZE := STRIDE * COUNT
# loot.gd views()' fields: the row's name, the record's offset and the bytes.
# +0x3c is a halfword for a thing dropped (its ring's count) and +0x3c and
# +0x3d a byte each for the rest, so a row has both, b3d the halfword's top
const VIEW_FIELDS := [["b0", 0, 1], ["b1", 1, 1], ["op", 4, 1], ["type", 6, 2], ["state", 8, 2],
	["ha", 0xA, 2], ["height", 0xC, 2], ["x", 0x14, 4], ["y", 0x18, 4], ["z", 0x1C, 4],
	["yaw", 0x26, 2], ["lock", 0x38, 1], ["b39", 0x39, 1], ["h3a", 0x3A, 2],
	["h3c", 0x3C, 2], ["b3d", 0x3D, 1], ["b3e", 0x3E, 1], ["b3f", 0x3F, 1],
	["b40", 0x40, 1]]

static var bytes := PackedByteArray()
# Every write into a record counted, and each record's count at its last:
# what the levels' own code touched in a run is the records written past
# the count its run began at (loot.gd _bytes, _bytes_back), with no copy of
# the table to set beside it.
static var writes := 0
static var written := PackedInt64Array()
static var bytes_written := 0          # and every byte, for the count a run wrote
static var types := PackedByteArray()  # the type rows, 24 bytes each: object_type_table's 300, the level's 32
static var level := -1


# @port data -- objtableNN.json's table, as tools/level3d.py writes it from tools/objload.py (whose loader the game's own holds byte for byte)
static func load_level(lv: int) -> bool:
	var path := "res://objtable%02d.bin" % lv
	level = lv
	var tp := "res://objtypes%02d.bin" % lv
	types = FileAccess.get_file_as_bytes(tp) if FileAccess.file_exists(tp) else PackedByteArray()
	if not FileAccess.file_exists(path):
		bytes = PackedByteArray()
		bytes.resize(SIZE)
		for k in COUNT:
			bytes[STRIDE * k + 4] = 0xFF
			bytes[STRIDE * k + 6] = 0xFF
		return false
	bytes = FileAccess.get_file_as_bytes(path)
	if bytes.size() != SIZE:
		bytes.resize(SIZE)
		return false
	return true


# sub_8004485c (0x8004485c), called by game_main once off the disc: all 396
# slots of object_table marked free -- +4 0xff, the type halfword +6 0x00ff
# (so the 46 past the loader's 350 are type 0xff), and +0x34..+0x3c zeroed
# (the three scale halves, +0x38..+0x3b and +0x3c..+0x3f) -- and the three
# drop counters (0x8019839a, 9c, 9e) zeroed.
# @orig game:0x8004485c sub_8004485c  status:verified -- the 396 slots' fields here, the drop counters loot.gd clear_drop_counts': tools/routines.py objects_clear_cases, the game's own over a table laid with three patterns, every byte it changes and the three counters, 3 of 3; the self-test. Every snapshot's table has its bytes (tools/objload.py --table, 753984 of 753984 bytes over 28 levels)
static func objects_clear() -> void:
	if bytes.size() != SIZE:
		bytes = PackedByteArray()
		bytes.resize(SIZE)
	for k in COUNT:
		var o := STRIDE * k
		bytes[o + 4] = 0xFF
		bytes[o + 6] = 0xFF
		bytes[o + 7] = 0
		for j in 4:
			bytes[o + 0x34 + j] = 0
			bytes[o + 0x38 + j] = 0
			bytes[o + 0x3C + j] = 0


# Where a crossing puts the last level's records: every one with a type moves
# with the player, and a slot the new level leaves empty keeps the place.
static var shift_by := Vector3i.ZERO   # what crossing.gd leaves for the next level's cleared


# @orig game:0x80017b70 world_shift+0xcc  status:verified -- the 396 records' part: tools/worldframe.py --only through, the game's own level_load whole between two levels, every byte of the table as the next begins (framecheck.gd)
static func shifted(by: Vector3i) -> void:
	for k in COUNT:
		if u16(k, 6) != 0xFF:
			for i in 3:
				put(k, 0x14 + 4 * i, 4, s32(k, 0x14 + 4 * i) + by[i])


# level_load's phase 0 over the table: none of the objects acts from there on.
# @orig game:0x80018400 level_load+0xa8  status:verified -- every slot's +4 0xff: tools/worldframe.py --only through, 5473 of 5473 frames of the game's own over the levels with a way out, the table after each
static func frozen() -> void:
	for k in COUNT:
		put(k, 4, 1, 0xFF)


# What level_load leaves in the table before the loader (0x80018400): every
# slot's opcode 0xff over what was there -- the last level's records, or the
# cleared table the first time -- and, as the new level is stood up
# (0x80018664..0x800186d0), every slot's type 0xff, the 46 past the
# placement's with it: nothing dropped lies on the next level. The level's type rows with it.
# @orig game:0x80018400 level_load+0xa8  status:verified -- every slot's +4 0xff over the table as it stands, and +0x33c's +6; tools/objload.py --table, 753984 of 753984 bytes over 28 levels
static func cleared(lv: int) -> void:
	if bytes.size() != SIZE:
		objects_clear()
	if shift_by != Vector3i.ZERO:
		shifted(shift_by)
		shift_by = Vector3i.ZERO
	for k in COUNT:
		bytes[STRIDE * k + 4] = 0xFF
		bytes[STRIDE * k + 6] = 0xFF
		bytes[STRIDE * k + 7] = 0
	level = lv
	var tp := "res://objtypes%02d.bin" % lv
	types = FileAccess.get_file_as_bytes(tp) if FileAccess.file_exists(tp) else PackedByteArray()


# @port helper -- the table loaded for the level in hand, once
static func ensure(lv: int) -> void:
	if level != lv or bytes.size() != SIZE:
		load_level(lv)


# @port helper -- an unsigned halfword of type t's row at off (0 past the rows the level has)
static func type_u16(t: int, off: int) -> int:
	var o := 24 * t + off
	if t < 0 or o + 1 >= types.size():
		return 0
	return int(types[o]) | (int(types[o + 1]) << 8)


# @port helper -- a byte of type t's row at off (0 past the rows the level has)
static func type_u8(t: int, off: int) -> int:
	var o := 24 * t + off
	if t < 0 or o >= types.size():
		return 0
	return int(types[o])


# @port helper -- whether a game address is inside the table
static func has(a: int) -> bool:
	return a >= BASE and a < BASE + SIZE


# @port helper -- n little-endian bytes at a game address in the table, unsigned
static func rd(a: int, n: int) -> int:
	var o := a - BASE
	var v := 0
	for i in n:
		v |= int(bytes[o + i]) << (8 * i)
	return v


# @port helper -- n little-endian bytes of v at a game address in the table
static func wr(a: int, n: int, v: int) -> void:
	var o := a - BASE
	for i in n:
		bytes[o + i] = (v >> (8 * i)) & 0xFF
	bytes_written += n
	_touch(o / STRIDE)


# @port helper -- record k counted as written
static func _touch(k: int) -> void:
	if written.size() != COUNT:
		written.resize(COUNT)
	writes += 1
	if k >= 0 and k < COUNT:
		written[k] = writes


# @port helper -- the records written past the count `mark`, as slot -> true
static func touched_since(mark: int) -> Dictionary:
	var t := {}
	for k in mini(written.size(), COUNT):
		if written[k] > mark:
			t[k] = true
	return t


# @port helper -- a byte of record k at off
static func u8(k: int, off: int) -> int:
	return int(bytes[STRIDE * k + off])


# @port helper -- an unsigned halfword of record k at off
static func u16(k: int, off: int) -> int:
	var o := STRIDE * k + off
	return int(bytes[o]) | (int(bytes[o + 1]) << 8)


# @port helper -- a signed halfword of record k at off
static func s16(k: int, off: int) -> int:
	var v := u16(k, off)
	return v - 0x10000 if v & 0x8000 else v


# @port helper -- a signed word of record k at off
static func s32(k: int, off: int) -> int:
	var o := STRIDE * k + off
	var v := int(bytes[o]) | (int(bytes[o + 1]) << 8) | (int(bytes[o + 2]) << 16) \
		| (int(bytes[o + 3]) << 24)
	return v - 0x100000000 if v & 0x80000000 else v


# @port helper -- n bytes of v into record k at off
static func put(k: int, off: int, n: int, v: int) -> void:
	var o := STRIDE * k + off
	for i in n:
		bytes[o + i] = (v >> (8 * i)) & 0xFF
	bytes_written += n
	_touch(k)


# What the port's copies of the game's routines wrote of object k, handed to
# them as a row of loot.gd's views(): the fields that differ from the row as
# it went in (`was`), into the record; the scale into all three.
# @port helper -- a row's changed fields back into its record
static func put_changed(k: int, o: Dictionary, was: Dictionary) -> void:
	for f in VIEW_FIELDS:
		if int(o[f[0]]) != int(was[f[0]]):
			put(k, int(f[1]), int(f[2]), int(o[f[0]]))
	if int(o["scale"]) != int(was["scale"]):
		for i in 3:
			put(k, 0x2C + 2 * i, 2, int(o["scale"]))
