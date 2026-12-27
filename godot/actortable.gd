class_name KFActorTable
extends RefCounted
# The creatures' table as the game keeps it: 200 slots of 0x88 bytes at
# actor_table (0x80185da8), byte for byte at the game's offsets -- the step
# from the port's own fields to the game's layout that objtable.gd is for the
# objects (AGENT.md, "Porting a routine"; BACKLOG.md §12).
#
# What a slot holds, as actor_table_build and its two helpers leave it:
#
#   +0     category -- which rule wakes it (actors.gd); 0xff an empty slot,
#          and 4 a follower whose record said anything but 3
#   +1     the model: the low byte of its kind's +0 (0x400 | model)
#   +2     the kind: which 120-byte record of entity_table it is
#   +5     flags; +6 the floor it stands on (2 the upper); +7, +8 its home
#          cell's z and x; +0x0a the chance of appearing; +0x0b
#   +9     the state, 0; +4 and +0x0e 0, +0x0f 0xff, +0x60 0
#   +0x15  its kind's +9
#   +0x1a  its kind's +0x1a; +0x1c the radius (kind +0x12); +0x1e the height
#          (kind +0x14); +0x28 the kind's flags (+0x34); +0x48, +0x4a, +0x4c
#          the scale (kind +0x32), three times
#   +0x20  the yaw, the record's negated; +0x22, +0x24 the fine z and x in
#          the cell (a follower's leader slot and the vertex it hangs from);
#          +0x26 the height above the floor
#   +0x2c, +0x30, +0x34  where it stands: x, y, z
#
# As a level comes in the port makes it as level_load does: the level's 200
# records of 16 bytes (link 1 of FDAT entry 3n+1, actorrecsNN.bin) and its
# kinds (link 0, block_copy'd into entity_table, entitiesNN.bin) through the
# game's actor_table_build, the floors from the port's collision. The game
# clears the table once, in game_main (actor_table_clear), and builds each
# level over what the last one left, and so does this: actors.gd puts its
# creatures' fields back as a level is left (leave), and a creature that has
# never been awake begins with what the last level's had in its slot -- a
# step, an aim, a clock its arms go on from. Until 2026-12-26 it was cleared
# with every level.
#
# tools/against.py holds the builder to the game's own over every level's
# records and over them strewn at random ('actor_table_build'), and the
# clear to the game's ('actor_table_clear').
#
# @exe game

const BASE := 0x80185DA8              # actor_table
const STRIDE := 0x88
const COUNT := 200
const SIZE := STRIDE * COUNT
const RECORD := 16                    # a record of link 1
const ENTITIES := 0x8018C7E8          # entity_table
const ENTITY := 120
const ENTITY_BYTES := 0x32C0          # level_load's block_copy: 0xcb0 words
const KINDS := 40                     # the entity records; entity_table_init walks 0x28
const SCRIPTS := 0x8018DAA8           # entity_scripts: what follows the forty records
const TICK_COUNT := 0x8018FACC        # the frame actor_tick_driver's choosing counts
const SKIP_MASK := 0x8018FAA8         # actor_skip_mask
const FREE := 0xFF
const FOLLOWER := 0x10                # kind +0x34: stands on another actor
const ON_BASE := 0x400                # kind +0x34: stands at the floor's base height

# What the creatures' code keeps of a slot under actors.gd's names: [the key, offset, bytes]
const FIELDS := [["cat", 0, 1], ["st", 9, 1], ["floor", 3, 1], ["px", 0x2C, 4], ["py", 0x30, 4],
	["pz", 0x34, 4], ["ry", 0x42, 2], ["pitch", 0x40, 2], ["roll", 0x44, 2], ["op", 0xE, 1],
	["phase", 0xF, 1], ["anim", 0xC, 1], ["clock", 0x18, 2], ["hp", 0x1A, 2], ["vst", 0xD, 1],
	["vx", 0x50, 2], ["vy", 0x52, 2], ["vz", 0x54, 2], ["turn", 0x58, 2], ["prev", 0x10, 1],
	["step", 0x66, 2], ["aim", 0x64, 2], ["sub", 0x70, 2], ["n72", 0x72, 2], ["radius", 0x1C, 2],
	["height", 0x1E, 2], ["eflags", 0x28, 4], ["b13", 0x13, 1], ["b14", 0x14, 1], ["fade", 0x16, 2],
	["c80", 0x80, 2], ["b84", 0x84, 1], ["c74", 0x74, 2], ["c76", 0x76, 2], ["c78", 0x78, 2],
	["arc_y", 0x3C, 4], ["arc_h", 0x68, 2], ["arc_v", 0x6A, 2], ["arc_g", 0x6C, 2]]
const BUILT := ["cat", "st", "floor", "px", "py", "pz", "ry", "radius", "height", "eflags"]   # those a level's coming in gives anew

static var bytes := PackedByteArray()
static var entities := PackedByteArray()   # entity_table as level_load copies it
static var level := -1


# @port helper -- an unsigned halfword at o
static func _u16(m: PackedByteArray, o: int) -> int:
	if o < 0 or o + 1 >= m.size():
		return 0
	return int(m[o]) | (int(m[o + 1]) << 8)


# @port helper -- a signed halfword at o
static func _s16(m: PackedByteArray, o: int) -> int:
	var v := _u16(m, o)
	return v - 0x10000 if v & 0x8000 else v


# @port helper -- a signed word at o
static func _s32(m: PackedByteArray, o: int) -> int:
	if o < 0 or o + 3 >= m.size():
		return 0
	var v := int(m[o]) | (int(m[o + 1]) << 8) | (int(m[o + 2]) << 16) | (int(m[o + 3]) << 24)
	return v - 0x100000000 if v & 0x80000000 else v


# @port helper -- a byte at o, 0 past the end (a kind past entity_table's 108)
static func _u8(m: PackedByteArray, o: int) -> int:
	return int(m[o]) if o >= 0 and o < m.size() else 0


# @port helper -- n little-endian bytes of v at o
static func _put(m: PackedByteArray, o: int, n: int, v: int) -> void:
	for i in n:
		m[o + i] = (v >> (8 * i)) & 0xFF


# Every slot free, its state and its +0x5c word 0; and the frame the
# creatures' choosing counts by and actor_skip_mask 0, which come back as
# {address: byte} for whoever keeps them.
# @orig game:0x8004b8fc actor_table_clear  status:verified -- against the game's own over the snapshots' tables, every byte (tools/against.py)
static func clear(m: PackedByteArray) -> Dictionary:
	for k in COUNT:
		var o := STRIDE * k
		m[o] = FREE
		m[o + 9] = 0
		_put(m, o + 0x5C, 4, 0)
	var out := {SKIP_MASK: 0}
	for i in 4:
		out[TICK_COUNT + i] = 0
	return out


# The kinds' sixteen words at +0x38 each, offsets into what follows the
# forty records as the disc has them, made addresses there -- -1, none,
# made 0 -- up to the first kind whose +0 is 0xff. `m` is entity_table from
# its start.
# @orig game:0x80053084 entity_table_init  status:verified -- the game's own over all 28 levels' kinds and over them strewn, every byte of the forty records (tools/against.py)
static func entity_init(m: PackedByteArray) -> void:
	for e in KINDS:
		var o := ENTITY * e
		if _u8(m, o) == FREE:
			return
		for i in 16:
			var w := _s32(m, o + 0x38 + 4 * i)
			_put(m, o + 0x38 + 4 * i, 4, 0 if w == -1 else (w + SCRIPTS) & 0xFFFFFFFF)


# The level's 200 records `recs` into the table `m`, the kinds out of `ents`
# (entity_table); `at_cell(floor, x, z, radius, height)` is collide_at_cell
# and answers [the surface, the base it left in collision_scratch]. A slot
# whose record is 0xff is given only that and its state 0; any other is
# given the record's fields, its kind's (actor_copy_kind), its home
# (actor_stand_at_home), its kind's +9; and a follower -- a kind whose flags
# carry 0x10 -- either keeps category 3, its fine x and height filled from
# its kind's +0x1a and +0x1c where the record has -1, or becomes 4 with no
# height. A follower stands at home with the record's fine x as it is, -1
# or not: the fill comes after.
# @orig game:0x800530f8 actor_table_build  status:verified -- the game's own over all 28 levels' records and over them strewn at random, every byte of the 200 slots (tools/against.py)
static func build(m: PackedByteArray, recs: PackedByteArray, ents: PackedByteArray,
		at_cell: Callable) -> void:
	for k in COUNT:
		var o := STRIDE * k
		var r := RECORD * k
		m[o] = _u8(recs, r)
		if m[o] == FREE:
			m[o + 9] = 0
			continue
		m[o + 4] = 0
		m[o + 2] = _u8(recs, r + 1)
		m[o + 5] = _u8(recs, r + 2)
		m[o + 6] = _u8(recs, r + 7)
		m[o + 7] = _u8(recs, r + 3)
		m[o + 8] = _u8(recs, r + 4)
		m[o + 0xA] = _u8(recs, r + 5)
		m[o + 0xB] = _u8(recs, r + 6)
		_put(m, o + 0x20, 2, (-_u16(recs, r + 8)) & 0xFFF)
		_put(m, o + 0x22, 2, _u16(recs, r + 10))
		_put(m, o + 0x24, 2, _u16(recs, r + 12))
		m[o + 9] = 0
		m[o + 0xE] = 0
		m[o + 0xF] = 0xFF
		_put(m, o + 0x60, 4, 0)
		_put(m, o + 0x26, 2, _u16(recs, r + 14))
		var e := ENTITY * int(m[o + 2])
		copy_kind(m, o, ents)
		stand_at_home(m, o, at_cell)
		m[o + 0x15] = _u8(ents, e + 9)
		if _s32(m, o + 0x28) & FOLLOWER:
			if m[o] == 3:
				if _s16(m, o + 0x24) == -1:
					_put(m, o + 0x24, 2, _u16(ents, e + 0x1A))
				if _s16(m, o + 0x26) == -1:
					_put(m, o + 0x26, 2, _u16(ents, e + 0x1C))
			else:
				m[o] = 4
				_put(m, o + 0x26, 2, 0)


# What the slot at `o` takes from the kind its +2 names: the model's byte,
# +0x1a, the radius, the height, the flags and the scale three times.
# @orig game:0x8004b624 actor_copy_kind  status:verified -- through actor_table_build's cases (tools/against.py)
static func copy_kind(m: PackedByteArray, o: int, ents: PackedByteArray) -> void:
	var e := ENTITY * int(m[o + 2])
	m[o + 1] = _u8(ents, e)
	_put(m, o + 0x1A, 2, _u16(ents, e + 0x1A))
	_put(m, o + 0x1C, 2, _u16(ents, e + 0x12))
	_put(m, o + 0x1E, 2, _u16(ents, e + 0x14))
	_put(m, o + 0x28, 4, _s32(ents, e + 0x34))
	var sc := _u16(ents, e + 0x32)
	_put(m, o + 0x4C, 2, sc)
	_put(m, o + 0x4A, 2, sc)
	_put(m, o + 0x48, 2, sc)


# The slot at `o` at its home: x and z its cell's corner and the fine
# offsets, y the surface collide_at_cell finds on its floor at its radius
# and height when that is above 0 (up is negative), else 0; the floor's
# base instead under 0x400; and the height above it added unless it is a
# follower.
# @orig game:0x8004b560 actor_stand_at_home  status:verified -- through actor_table_build's cases (tools/against.py), every creature of every level and strewn
static func stand_at_home(m: PackedByteArray, o: int, at_cell: Callable) -> void:
	var x := (int(m[o + 8]) << 11) + _s16(m, o + 0x24)
	_put(m, o + 0x2C, 4, x)
	var z := (int(m[o + 7]) << 11) + _s16(m, o + 0x22)
	_put(m, o + 0x34, 4, z)
	var got: Array = at_cell.call(int(m[o + 6]), x, z, _u16(m, o + 0x1C), _u16(m, o + 0x1E))
	var y := int(got[0])
	_put(m, o + 0x30, 4, y if y < 0 else 0)
	if _s32(m, o + 0x28) & ON_BASE:
		_put(m, o + 0x30, 4, int(got[1]))
	if not (_s32(m, o + 0x28) & FOLLOWER):
		_put(m, o + 0x30, 4, _s16(m, o + 0x26) + _s32(m, o + 0x30))


# The level's table as level_load makes it, out of the project's
# actorrecsNN.bin and entitiesNN.bin, the floors from `c`: cleared, the
# kinds' words relocated (entity_table_init), then built. False, and the
# table empty, when the project has not the files.
# @port engine -- level_load's part around the builder (0x80018744..0x80018774), its files out of the project
static func level_in(c: KFCollision, lv: int) -> bool:
	level = lv
	if bytes.size() != SIZE:               # the first since the game began (loadscreen.gd)
		bytes = PackedByteArray()
		bytes.resize(SIZE)
		clear(bytes)
	var rp := "res://actorrecs%02d.bin" % lv
	var ep := "res://entities%02d.bin" % lv
	if c == null or not FileAccess.file_exists(rp) or not FileAccess.file_exists(ep):
		entities = PackedByteArray()
		return false
	entities = FileAccess.get_file_as_bytes(ep)
	entity_init(entities)
	build(bytes, FileAccess.get_file_as_bytes(rp), entities,
		func(sel: int, x: int, z: int, r: int, h: int) -> Array:
			return [c.at_cell(sel, x, z, r, h), c.scratch])
	return true


# The creatures' fields into the table as the level is left.
# @port engine -- actors.gd's rows back into the game's layout, for the next level's builder to go over
static func leave(rows: Array) -> void:
	if bytes.size() != SIZE:
		return
	for k in mini(rows.size(), COUNT):
		if rows[k] != null:
			keep(k, rows[k])


# @port data -- one creature's fields back into its slot of the table
static func keep(k: int, a: Dictionary) -> void:
	for f in FIELDS:
		if a.has(f[0]):
			_put(bytes, STRIDE * k + int(f[1]), int(f[2]), int(a[f[0]]))


# The first of the last ten slots with no creature in it (+0 0xff), or -1:
# where a creature a volley makes goes (0x8018c298 is slot 190's place). No
# record of the disc's levels stands there.
# @orig game:0x8004b524 sub_8004b524  status:verified -- through arm 0x76 of actor_animation_effects: tools/worldframe.py --only maker, 2400 of 2400 frames over 9 levels, 28 creatures made and 3 asked with no slot free
static func spare(rows: Array) -> int:
	for k in range(COUNT - 10, COUNT):
		if (int(rows[k]["cat"]) if k < rows.size() and rows[k] != null else u8(k, 0)) == FREE:
			return k
	return -1


# The slot k as arm 0x76 leaves it before actor_wake: a creature of category 5,
# whose death frees the slot, of kind e, awake at `at` with no home of its
# own -- the home's fields are whatever stood there -- on the floor given, its
# flags 0, its kind's +0x34 and +9.
# @orig game:0x8004fd74 actor_animation_effects+0x960  status:verified -- the slot's bytes, and actor_wake's actor_copy_kind: tools/worldframe.py --only maker, 2400 of 2400 frames over 9 levels, 28 creatures made and 3 asked with no slot free
static func make(k: int, e: int, floor_: int, at: Vector3i) -> void:
	var o := STRIDE * k
	bytes[o] = 5
	bytes[o + 2] = e & 0xFF
	bytes[o + 3] = floor_ & 0xFF
	bytes[o + 4] = 0
	bytes[o + 5] = 0
	bytes[o + 9] = 1
	bytes[o + 0x15] = kind_u8(e, 9)
	_put(bytes, o + 0x2C, 4, at.x)
	_put(bytes, o + 0x30, 4, at.y)
	_put(bytes, o + 0x34, 4, at.z)
	copy_kind(bytes, o, entities)


# What of slot k's fields the builder leaves as it found them, into its row.
# @port data -- the last level's bytes under actors.gd's names, signed as its arms have them
static func kept(k: int, a: Dictionary) -> void:
	for f in FIELDS:
		if not f[0] in BUILT:
			a[f[0]] = u8(k, int(f[1])) if int(f[2]) == 1 else (
				s16(k, int(f[1])) if int(f[2]) == 2 else s32(k, int(f[1])))


# @port helper -- an unsigned halfword of slot k at off
static func u16(k: int, off: int) -> int:
	return _u16(bytes, STRIDE * k + off)


# @port helper -- a signed halfword of slot k at off
static func s16(k: int, off: int) -> int:
	return _s16(bytes, STRIDE * k + off)


# @port helper -- a signed word of slot k at off
static func s32(k: int, off: int) -> int:
	return _s32(bytes, STRIDE * k + off)


# @port helper -- a byte of slot k at off
static func u8(k: int, off: int) -> int:
	return int(bytes[STRIDE * k + off])


# @port helper -- a byte of kind e at off, 0 past entity_table
static func kind_u8(e: int, off: int) -> int:
	return _u8(entities, ENTITY * e + off)


# What actors.gd keeps of slot k, read off the table and its kind as the
# game reads them -- the fields tools/actors.py table() gives each slot, so
# that actors.gd takes either: null for an empty slot.
# @port data -- the table's fields under the names actors.gd's rows have
static func row(k: int):
	if u8(k, 0) == FREE:
		return null
	var e := u8(k, 2)
	var ef := s32(k, 0x28)
	return {"slot": k, "cat": u8(k, 0), "kind": e, "model": u8(k, 1), "flags": u8(k, 5),
		"layer": u8(k, 6), "cz": u8(k, 7), "cx": u8(k, 8), "chance": u8(k, 0xA),
		"b6": u8(k, 0xB), "yaw": u16(k, 0x20), "fz": s16(k, 0x22), "fx": s16(k, 0x24),
		"h": s16(k, 0x26), "x": s32(k, 0x2C), "y": s32(k, 0x30), "z": s32(k, 0x34),
		"act": kind_u8(e, 0xA), "deact": kind_u8(e, 0xB), "radius": u16(k, 0x1C),
		"height": u16(k, 0x1E), "eflags": ef & 0xFFFFFFFF,
		"leader": s16(k, 0x22) if ef & FOLLOWER else -1}
