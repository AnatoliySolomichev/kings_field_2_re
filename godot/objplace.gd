class_name KFObjPlace
extends RefCounted
# load_object_placement (0x80044d9c): what turns a level's 350 placement
# records into object_table, and stamps the doors and the rooms they stand for
# into level_grid -- over the port's own table (objtable.gd) and grid
# (grid.gd), in the game's layout, byte for byte.
#
# A placement record is 24 bytes: +0 the layer (2 the upper, 1 the lower), +1
# and +2 the cell's z and x, +4 the type (0xffff none), +6 the yaw, +8, +0xa
# and +0xc the fine offsets z, x and the height, +0x10..+0x17 what the record
# keeps at +0x38..+0x3f. Every record is given the same first part, then its
# type row's class (+0) picks one of 55 arms, the level's own entry 8 for the
# 200 classes with none (FORMATS.md, "The loader's table").
#
# What it reads besides: the type rows (KFObjTable.types), the grid's height
# under each record and the cells it copies, the frame count (vblank_count)
# for three classes' timers, objects_forced_present, the player's cell for the
# zones of class 0xe3, and GAME.EXE's own stamp tables (stamps, from
# stamps.bin). What it writes besides the table and the grid: zone_view_byte
# and sky_on, when a zone of class 0xe3 holds the player as it comes in.
#
# tools/against.py holds it to the game's own over every level's records, and
# over the same records strewn at random -- 'load_object_placement' in its
# table of routines.
#
# @exe game

const RECORD := 24                    # a placement record
const SLOTS := 350                    # the loader counts 0x15d down to -1
const STAMPS := 0x8008288C            # where stamps.bin starts in GAME.EXE
const LIFT_SHAPES := 0x800828DC       # lift_shape_table: classes 3 and 4
const LIFT_TILES_3 := 0x800828FC
const LIFT_TILES_4 := 0x8008291C
const LIFT_SHAPES_5 := 0x8008293C
const LIFT_TILES_5 := 0x8008295C
const GATE_TABLES := 0x8008288C       # class 0x54: + 40 * (2 * row[+0xe] + (+0x3e & 1))
const ZONE_VIEW_BYTE := 0x801AEAE9
const SKY_ON := 0x801AEAEA

static var stamps := PackedByteArray()  # GAME.EXE's bytes from STAMPS: the tables stamp_table walks
static var last_vblank := 0               # the frame count the last level_in handed the loader


# @port data -- stamps.bin: GAME.EXE's stamp tables from 0x8008288c, as tools/level3d.py copies them out of the executable
static func load_stamps() -> bool:
	if not stamps.is_empty():
		return true
	if not FileAccess.file_exists("res://stamps.bin"):
		return false
	stamps = FileAccess.get_file_as_bytes("res://stamps.bin")
	return true


# @port helper -- a byte of GAME.EXE's stamp tables at a game address (0xff past them: a table's end)
static func stamp_byte(a: int) -> int:
	var o := a - STAMPS
	if o < 0 or o >= stamps.size():
		return 0xFF
	return int(stamps[o])


# @port helper -- an unsigned halfword of a placement record
static func _u16(p: PackedByteArray, o: int) -> int:
	return int(p[o]) | (int(p[o + 1]) << 8)


# @port helper -- a signed halfword of a placement record
static func _s16(p: PackedByteArray, o: int) -> int:
	var v := _u16(p, o)
	return v - 0x10000 if v & 0x8000 else v


# @port helper -- a byte of type row t
static func _row(t: int, off: int) -> int:
	var o := 24 * t + off
	return int(KFObjTable.types[o]) if o < KFObjTable.types.size() else 0


# block_copy(dest, src, words) (game:0x80018f5c, the engine's -- the port's
# own arrays): word by word, here from a placement record into a record.
# @port helper -- the loader's block_copy, from a placement record into the table
static func block_copy(k: int, off: int, p: PackedByteArray, src: int, words: int) -> void:
	for i in 4 * words:
		KFObjTable.put(k, off + i, 1, int(p[src + i]))


# block_zero(dest, value, count) (game:0x80018fbc, the engine's): `count`
# words of `value`, here into a record -- the loader's one call writes the
# word 0xff at +0x40, so that byte is 0xff and the next three 0.
# @port helper -- the loader's block_zero, into the table
static func block_zero(k: int, off: int, value: int, words: int) -> void:
	for i in words:
		KFObjTable.put(k, off + 4 * i, 4, value)


# grid_mark(x, z, r, n): 4 * n onto byte +2 of every cell from (x - r -
# 0x800) >> 11 to (x + r + 0x800) >> 11 on both axes, those outside the 80 x
# 80 skipped -- the occupancy count above the lower layer's rotation.
# @orig game:0x80033c4c grid_mark  status:verified -- through load_object_placement's cases, every record's mark (tools/against.py)
static func grid_mark(x: int, z: int, r: int, n: int) -> void:
	r += 0x800
	var x0 := (x - r) >> 11
	var nx := ((x + r) >> 11) - x0
	var z0 := (z - r) >> 11
	var nz := ((z + r) >> 11) - z0
	for cz in range(z0, z0 + nz + 1):
		if cz < 0 or cz >= KFGrid.W:
			continue
		for cx in range(x0, x0 + nx + 1):
			if cx >= 0 and cx < KFGrid.W:
				var o := KFGrid.at(cx, cz) + 2
				KFGrid.bytes[o] = (int(KFGrid.bytes[o]) + 4 * n) & 0xFF


# stamp_rect(b0, sx, sz, dx, dz, w, h, angle, mask): a w x h block of the
# upper layer's cells (+5..+9) from (sx, sz) onto (dx, dz), turned by (-(angle
# >> 10)) & 3 quarter turns, the fields the mask picks: 1 the tile, 2 the
# height, 4 the rotation (the turn added), 8 the shape, 0x10 +9's lighting
# class, 0x20 its fence bit, 0x40 its top bit. Nothing when sx, dx or w is
# 0xff, nor unless b0 & 2 -- the game walks the cells and writes none.
# @orig game:0x800445b8 stamp_rect  status:verified -- through load_object_placement's cases, classes 0x00, 0x01, 0x02, 0x1b, 0x57 and 0x5a (tools/against.py); every field of the mask over the game's layout
static func stamp_rect(b0: int, sx: int, sz: int, dx: int, dz: int, w: int, h: int,
		angle: int, mask: int) -> void:
	if sx == 0xFF or dx == 0xFF or w == 0xFF:
		return
	var rot := (-(angle >> 10)) & 3
	var step := 1
	var row := KFGrid.W
	if rot == 1:
		step = -KFGrid.W
		row = 1
		dz += w - 1
	elif rot == 2:
		step = -1
		row = -KFGrid.W
		dx += w - 1
		dz += h - 1
	elif rot == 3:
		step = KFGrid.W
		row = -1
		dx += h - 1
	if not (b0 & 2):
		return
	var g := KFGrid.bytes
	var src := KFGrid.at(sx, sz)
	var dst := KFGrid.at(dx, dz)
	for _r in h:
		var s := src
		var d := dst
		for _c in w:
			if s >= 0 and s + KFGrid.CELL <= KFGrid.SIZE and d >= 0 and d + KFGrid.CELL <= KFGrid.SIZE:
				if mask & 1:
					g[d + 5] = g[s + 5]
				if mask & 2:
					g[d + 6] = g[s + 6]
				if mask & 4:
					g[d + 7] = (int(g[d + 7]) & 0xFC) | ((int(g[s + 7]) + rot) & 3)
				if mask & 8:
					g[d + 8] = g[s + 8]
				if mask & 0x10:
					g[d + 9] = (int(g[s + 9]) & 0x3F) | (int(g[d + 9]) & 0xC0)
				if mask & 0x20:
					g[d + 9] = (int(g[s + 9]) & 0x40) | (int(g[d + 9]) & 0xBF)
				if mask & 0x40:
					g[d + 9] = (int(g[s + 9]) & 0x80) | (int(g[d + 9]) & 0x7F)
			s += KFGrid.CELL
			d += step * KFGrid.CELL
		src += KFGrid.W * KFGrid.CELL
		dst += row * KFGrid.CELL
	KFGrid.bytes = g


# stamp_table(b0, x, z, angle, table, sel, flag): 10-byte entries in
# GAME.EXE until one opens with 0xff, each a cell offset (+8, +9, signed)
# turned by the angle through game_cos and game_sin about the object's cell,
# and two quartets of bytes, `sel` picking which: the upper layer's shape and
# the lower's (0xfc leaves one as it is), then their tiles (0xff leaves one).
# The upper is +0 when b0 is 1 and +5 otherwise, the lower the other. A flag
# other than 0xff goes into bit 0x80 of both layers' +4.
# @orig game:0x800443c8 stamp_table  status:verified -- through load_object_placement's cases, classes 3, 4, 5 and 0x54 (tools/against.py); the flag carried
static func stamp_table(c: KFCollision, b0: int, x: int, z: int, angle: int, table: int,
		sel: int, flag: int) -> void:
	var up := 0 if (b0 & 0xFF) == 1 else 5
	var low := 5 if up == 0 else 0
	var cs := c.game_cos(angle)
	var sn := c.game_sin(angle)
	var cx0 := x >> 11
	var cz0 := z >> 11
	var g := KFGrid.bytes
	var e := table
	while stamp_byte(e) != 0xFF:
		var ddx := stamp_byte(e + 8)
		var ddz := stamp_byte(e + 9)
		ddx = ddx - 0x100 if ddx > 0x7F else ddx
		ddz = ddz - 0x100 if ddz > 0x7F else ddz
		var cx := ((ddx * cs - ddz * sn) >> 12) + cx0
		var cz := ((ddz * cs + ddx * sn) >> 12) + cz0
		var base := KFGrid.at(cx, cz)
		if base >= 0 and base + KFGrid.CELL <= KFGrid.SIZE:
			var hi := base + up
			var lo := base + low
			var q := e + 4 * sel
			if stamp_byte(q) != 0xFC:
				g[hi + 3] = stamp_byte(q)
			if stamp_byte(q + 1) != 0xFC:
				g[lo + 3] = stamp_byte(q + 1)
			if stamp_byte(q + 2) != 0xFF:
				g[hi] = stamp_byte(q + 2)
			if stamp_byte(q + 3) != 0xFF:
				g[lo] = stamp_byte(q + 3)
			if flag != 0xFF:
				g[hi + 4] = (int(g[hi + 4]) & 0x7F) | (flag & 0xFF)
				g[lo + 4] = (int(g[lo + 4]) & 0x7F) | (flag & 0xFF)
		e += 10
	KFGrid.bytes = g


# object_set_present(record, present, restore): present -- or absent while
# objects_forced_present is set -- puts 0xfc into the tile of the cell the
# object stands in and 0x1000 into its scale; absent puts `restore` there and
# zeroes the scale, which is what makes the scale the switch render_walk
# reads. The cell's layer is the one the record's +0 picks.
# @orig game:0x80044b40 object_set_present  status:verified -- through load_object_placement's cases, classes 0x07, 0x51 and 0x52 (tools/against.py); both branches over the game's layout
static func object_set_present(k: int, present: int, restore: int, forced: int) -> void:
	var cx := KFObjTable.s32(k, 0x14) >> 11
	var cz := KFObjTable.s32(k, 0x1C) >> 11
	var o := KFGrid.layer_at(cx, cz, KFObjTable.u8(k, 0))
	var on := present != 0 or forced != 0
	if o >= 0 and o < KFGrid.bytes.size():   # empty for a level built before gridNN.bin
		KFGrid.bytes[o] = 0xFC if on else restore & 0xFF
	for off in [0x30, 0x2E, 0x2C]:
		KFObjTable.put(k, off, 2, 0x1000 if on else 0)


# The level's own entry 8 (level_hooks + 0x20), which the loader hands a
# record of a class it has no arm for, with its type row: `jr $ra` on 26 of
# the 28 levels. Level 2's makes a class-0xa6 record its lake's switch --
# opcode 0xa6, state 1, +0x40 0xff -- and level 7's a class-0xa7 record opcode
# 0xa7, the pedestal Ichrius' key goes on.
# @orig game:0x80045a5c load_object_placement+0xcc0  status:verified -- the call of the level's entry 8 for the 200 classes with no arm; levels 2's (0x801e89d0) and 7's (0x801e87b4) own out of their overlays, jr $ra on the rest, through the loader's cases on all 28 levels (tools/against.py)
static func entry8(lv: int, k: int, cls: int) -> void:
	if lv == 2 and cls == 0xA6:
		KFObjTable.put(k, 4, 1, 0xA6)
		KFObjTable.put(k, 8, 2, 1)
		KFObjTable.put(k, 0x40, 1, 0xFF)
	elif lv == 7 and cls == 0xA7:
		KFObjTable.put(k, 4, 1, 0xA7)


# The level's table and grid as level_load makes them: the table cleared
# (KFObjTable.cleared), the grid as it comes off the disc, the records
# through the loader -- out of the project's placeNN.bin, gridNN.bin and
# stamps.bin. What the loader wrote besides (a zone's two bytes) comes back,
# with "made"; nothing comes back when the project has not the files.
# @port engine -- level_load's part around the loader, its files out of the project
static func level_in(c: KFCollision, lv: int, vblank: int, player: Vector3i) -> Dictionary:
	var path := "res://place%02d.bin" % lv
	if c == null or c.sin_table.is_empty() or not FileAccess.file_exists(path) \
			or not FileAccess.file_exists("res://grid%02d.bin" % lv) or not load_stamps():
		return {}
	KFObjTable.cleared(lv)
	KFGrid.load_raw(lv)
	last_vblank = vblank
	var out := load_placement(c, FileAccess.get_file_as_bytes(path), lv, vblank, 0, player)
	out["made"] = true
	return out


# The loader over a level's records `p` (350 of 24 bytes), into the table
# and the grid as they stand -- the table blank as level_load leaves it, the
# grid off the disc. `vblank` is the frame count it reads, `forced`
# objects_forced_present, `player` the player's place for the zones. What it
# writes outside the table and the grid comes back: {address: byte}.
# @orig game:0x80044d9c load_object_placement  status:verified -- the game's own over all 28 levels' records and over them strewn at random, the whole table, every byte of the grid it writes and the zone's two bytes (tools/against.py); the arms of classes no level places (0x59, a class-0x40 record whose +0x39 is 0) only by the strewn cases
static func load_placement(c: KFCollision, p: PackedByteArray, lv: int, vblank: int,
		forced: int, player: Vector3i) -> Dictionary:
	var out := {}
	load_stamps()
	for k in SLOTS:
		var o := k * RECORD
		if o + RECORD > p.size():
			break
		_one(c, p.slice(o, o + RECORD), k, lv, vblank, forced, player, out)
	return out


# One record: the part every one is given, then its class's arm.
# @orig game:0x80044df0 load_object_placement+0x54  status:verified -- the common part and the switch on the type row's class, through the loader's cases (tools/against.py)
static func _one(c: KFCollision, p: PackedByteArray, k: int, lv: int, vblank: int,
		forced: int, player: Vector3i, out: Dictionary) -> void:
	var t := _u16(p, 4)
	KFObjTable.put(k, 6, 2, 0xFF if t == 0xFFFF else t)
	KFObjTable.put(k, 4, 1, 0xFF)
	t = KFObjTable.u16(k, 6)
	if t == 0xFF:
		return
	KFObjTable.put(k, 8, 2, 0)
	KFObjTable.put(k, 1, 1, 0x80)
	KFObjTable.put(k, 0xA, 2, 0)
	KFObjTable.put(k, 2, 1, 0)
	KFObjTable.put(k, 0x28, 2, 0)
	KFObjTable.put(k, 0x24, 2, 0)
	for off in [0x30, 0x2E, 0x2C]:
		KFObjTable.put(k, off, 2, 0x1000)
	KFObjTable.put(k, 0x26, 2, (-_u16(p, 6)) & 0xFFF)
	KFObjTable.put(k, 0, 1, int(p[0]))
	var flags := _row(t, 3)
	KFObjTable.put(k, 3, 1, flags)
	KFObjTable.put(k, 5, 1, 0xFF)
	KFObjTable.put(k, 0x10, 2, 0)
	KFObjTable.put(k, 0xE, 2, _row(t, 0xA) | (_row(t, 0xB) << 8))
	if flags & 0x20:
		KFObjTable.put(k, 2, 1, KFObjTable.u8(k, 2) | 0x80)
	var height := _row(t, 8) | (_row(t, 9) << 8)
	if flags & 0x10:
		KFObjTable.put(k, 0xC, 2, (height * int(p[0x10])) >> 7)
		for off in [0x30, 0x2E, 0x2C]:
			KFObjTable.put(k, off, 2, int(p[0x10]) << 5)
	else:
		KFObjTable.put(k, 0xC, 2, height)
	var x := (int(p[2]) << 11) + _s16(p, 0xA)
	var z := (int(p[1]) << 11) + _s16(p, 8)
	KFObjTable.put(k, 0x14, 4, x)
	KFObjTable.put(k, 0x1C, 4, z)
	var cell := KFGrid.layer_at(int(p[2]), int(p[1]), KFObjTable.u8(k, 0))
	KFObjTable.put(k, 0x18, 4, _s16(p, 0xC) - (int(KFGrid.bytes[cell + 1]) << 7))
	block_copy(k, 0x38, p, 0x10, 2)
	block_zero(k, 0x40, 0xFF, 1)
	var rad := _row(t, 4) | (_row(t, 5) << 8)
	if rad != 0:
		if flags & 0x10:
			rad = (rad * KFObjTable.u8(k, 0x38)) >> 7
		grid_mark(x, z, rad, 1)
	elif flags & 4:
		rad = _row(t, 0x10) | (_row(t, 0x11) << 8)
		var other := _row(t, 0xE) | (_row(t, 0xF) << 8)
		if rad < other:
			rad = other
		grid_mark(x, z, rad, 1)
	_arm(c, k, t, _row(t, 0), lv, vblank, forced, player, p, out)


# The switch at 0x80045064 on the type row's class, 256 arms from the table at
# 0x80011c54: what each class's record is given beyond the common part.
# @orig game:0x8004506c load_object_placement+0x2d0  status:verified -- the 55 arms, through the loader's cases on every level and strewn (tools/against.py)
static func _arm(c: KFCollision, k: int, t: int, cls: int, lv: int, vblank: int,
		forced: int, player: Vector3i, p: PackedByteArray, out: Dictionary) -> void:
	var b := func(off: int) -> int: return KFObjTable.u8(k, off)
	var put := func(off: int, n: int, v: int) -> void: KFObjTable.put(k, off, n, v)
	var ang := KFObjTable.s16(k, 0x26)
	var x := KFObjTable.s32(k, 0x14)
	var z := KFObjTable.s32(k, 0x1C)
	match cls:
		0x01, 0x1B, 0x00:
			# a swinging door or a pair's leaf: its doorway out of the grid,
			# state 2 with +0x40 999 and +0x42 its yaw (.L15)
			if cls == 0x01:
				stamp_rect(b.call(0), b.call(0x3B) + 1, b.call(0x3C), b.call(0x39), b.call(0x3A),
					_row(t, 0xD), _row(t, 0xE), ang, 0x2D)
			else:
				stamp_rect(b.call(0), b.call(0x3B) + 3, b.call(0x3C), b.call(0x39), b.call(0x3A),
					3, 2, ang, 0x2D)
			put.call(4, 1, cls)
			put.call(8, 2, 2)
			put.call(0x40, 2, 0x3E7)
			put.call(0x42, 2, KFObjTable.u16(k, 0x26))
			grid_mark(x, z, 0x5DC if cls == 0x01 else 0xBB8, 1)
		0x03, 0x04, 0x05:
			# a lift door: its shapes and tiles out of the executable's tables,
			# and no model -- the grid draws it
			put.call(4, 1, cls)
			put.call(1, 1, 0)
			var tabs := {0x03: [LIFT_SHAPES, LIFT_TILES_3], 0x04: [LIFT_SHAPES, LIFT_TILES_4],
				0x05: [LIFT_SHAPES_5, LIFT_TILES_5]}
			for tb in tabs[cls]:
				stamp_table(c, b.call(0), x, z, ang, int(tb), 0, 0xFF)
			_unscaled(k)
		0x02:
			put.call(4, 1, 2)
			put.call(1, 1, 0)
			stamp_rect(b.call(0), b.call(0x3B) + 2 * _row(t, 0xD), b.call(0x3C), b.call(0x39),
				b.call(0x3A), _row(t, 0xD), _row(t, 0xE), ang, 0x2D)
			grid_mark(x, z, 0x1130, 1)
		0x17, 0x06, 0x08, 0x0F, 0x11, 0x18, 0x1A, 0x19, 0x31, 0x13, 0xF0, 0xF2, 0xE9, 0xE5:
			put.call(4, 1, cls)
		0x07:
			# the big chest: absent unless its row's +0xc is 0xff -- that byte
			# put back into the cell, not +0x17 as for 0x51 and 0x52
			put.call(4, 1, 7)
			put.call(1, 1, 0)
			if _row(t, 0xC) != 0xFF:
				object_set_present(k, 0, _row(t, 0xC), forced)
		0x09:
			put.call(4, 1, 9)
			put.call(0x40, 1, b.call(0))
		0x15:
			put.call(4, 1, 9)
			put.call(0x40, 1, b.call(0))
			put.call(0, 1, 0)
		0x53:
			put.call(4, 1, 0x53)
			put.call(1, 1, 0)
			put.call(8, 2, 9)
		0x54:
			# a gate: its +0 kept at +0x40 and made 2, its template out of the
			# executable's by its row's +0xe and its +0x3e's low bit
			put.call(1, 1, 0)
			put.call(0x40, 1, b.call(0))
			put.call(0, 1, 2)
			put.call(4, 1, 0x54)
			var tb: int = GATE_TABLES + 40 * (2 * _row(t, 0xE) + (int(b.call(0x3E)) & 1))
			stamp_table(c, b.call(0x40), x, z, ang, tb, 0, 0)
			_unscaled(k)
		0x5F:
			put.call(0, 1, 0)
			put.call(4, 1, 0x5F)
			put.call(8, 2, 1)
		0x51, 0x52:
			put.call(1, 1, 0)
			put.call(4, 1, cls)
			put.call(0x40, 1, 0)
			if b.call(0x3B if cls == 0x51 else 0x3D) != 0xFF:
				object_set_present(k, 0, _row(t, 0x17), forced)
		0x57, 0x5A:
			put.call(1, 1, 0)
			put.call(0, 1, 2)
			put.call(4, 1, cls)
			stamp_rect(b.call(0), b.call(0x3B) + b.call(0x3D), b.call(0x3C), b.call(0x39),
				b.call(0x3A), b.call(0x3D), b.call(0x3E), ang, 0x2D)
			if cls == 0x57:
				_unscaled(k)
		0x55:
			# a sliding wall: its two ends put in order, and which way it runs
			# into +0x42 -- 0 or 1 along z, 2 or 3 along x
			put.call(1, 1, 0)
			put.call(4, 1, 0x55)
			put.call(0x40, 1, 0)
			if b.call(0x3B) == b.call(0x3D):
				if b.call(0x3C) < b.call(0x3E):
					put.call(0x42, 1, 0)
				else:
					var lo: int = b.call(0x3C)
					var hi: int = b.call(0x3E)
					put.call(0x42, 1, 1)
					put.call(0x3C, 1, hi)
					put.call(0x3E, 1, lo)
			elif b.call(0x3C) == b.call(0x3E):
				if b.call(0x3B) < b.call(0x3D):
					put.call(0x42, 1, 2)
				else:
					var lo: int = b.call(0x3B)
					var hi: int = b.call(0x3D)
					put.call(0x42, 1, 3)
					put.call(0x3B, 1, hi)
					put.call(0x3D, 1, lo)
			put.call(0x43, 1, 1)
		0x56:
			put.call(4, 1, 0x56)
			put.call(8, 2, 0)
		0xE7, 0xEA, 0xE1, 0xE6:
			put.call(0, 1, 0)
			put.call(4, 1, cls)
			put.call(0x40, 1, 0)
		0xEB:
			put.call(4, 1, 0xEB)
			put.call(0x40, 1, 1)
		0xE8:
			put.call(1, 1, 0x80)
			put.call(4, 1, 0xE8)
			put.call(0xA, 2, 0)
			put.call(0x40, 1, 0xFF)
		0xE0:
			# a trigger: it stands at its cell's corner, and the fine offsets
			# become the far corner of what it watches -- its size in cells and
			# in 128ths up from its floor into +0x40..+0x42, or 0x7f each
			put.call(0, 1, 0)
			put.call(4, 1, 0xE0)
			put.call(0x14, 4, x - _s16(p, 0xA))
			put.call(0x1C, 4, z - _s16(p, 8))
			var y := KFObjTable.s32(k, 0x18) - _s16(p, 0xC)
			put.call(0x18, 4, y)
			if _s16(p, 0xA) == 0xFF:
				put.call(0x42, 1, 0x7F)
				put.call(0x41, 1, 0x7F)
				put.call(0x40, 1, 0x7F)
			else:
				put.call(0x40, 1, int(p[0xA]) - int(p[2]))
				put.call(0x41, 1, int(p[8]) - int(p[1]))
				put.call(0x42, 1, int(p[0xC]) - ((-y) >> 7))
		0xE3:
			# a zone: the one that holds the player as the level comes in sets
			# zone_view_byte and sky_on from its +0x3a and +0x3b
			put.call(0, 1, 0)
			put.call(4, 1, 0xE3)
			if KFObjects.player_in_rect(player.x, player.z, x >> 11, z >> 11, b.call(0x38),
					b.call(0x39)):
				out[ZONE_VIEW_BYTE] = b.call(0x3A)
				out[SKY_ON] = b.call(0x3B)
		0xE4:
			put.call(0, 1, 0)
			put.call(4, 1, 0xE4)
		0x1F:
			put.call(0, 1, 0)
			put.call(4, 1, 0x1F)
			put.call(0x40, 4, vblank + 6 * KFObjTable.u16(k, 0x3E))
		0x0D:
			_angles(k)
		0xE2:
			put.call(0x40, 1, b.call(0))
			put.call(0, 1, 0)
		0x0B, 0x14:
			put.call(0, 1, 0)
		0x58:
			put.call(1, 1, 0)
			put.call(4, 1, 0x58)
			put.call(8, 2, 1)
		0x59:
			put.call(4, 1, 0x59)
			put.call(5, 1, 0x32)
			put.call(0x10, 2, 0x1000)
			put.call(2, 1, (b.call(2) & 0xF8) | 5)
			put.call(0x18, 4, KFObjTable.s32(k, 0x18) + 0x100)
			var o := KFGrid.layer_at(x >> 11, z >> 11, b.call(0))
			if o >= 0 and o + 3 < KFGrid.SIZE:
				KFGrid.bytes[o + 3] = 0x75
			put.call(0x42, 1, b.call(0))
			put.call(0, 1, 0)
		0x32:
			put.call(4, 1, 0x32)
			put.call(1, 1, 0)
			put.call(8, 2, 0)
		0x40:
			# a thing: its three angles from +0x3a..+0x3c unless its row's +1
			# is 0x20; one whose +0x39 is 0 bobs (opcode 0x10) about the
			# height it was put at, kept at +0x40
			if _row(t, 1) != 0x20:
				_angles(k)
				if b.call(0x39) == 0:
					put.call(4, 1, 0x10)
					put.call(0x40, 4, KFObjTable.s32(k, 0x18))
		0x30:
			put.call(4, 1, 0x30)
			put.call(2, 1, (b.call(2) & 0xF8) | 5)
			put.call(0x18, 4, KFObjTable.s32(k, 0x18) - (b.call(0x3C) << 8))
		0x16, 0x12:
			put.call(4, 1, cls)
			put.call(0x40, 4, vblank + 0x1E)
		0x21, 0xFF:
			pass
		_:
			entry8(lv, k, cls)


# @port helper -- the scale triple zeroed (.L31): a door the grid draws
static func _unscaled(k: int) -> void:
	for off in [0x30, 0x2E, 0x2C]:
		KFObjTable.put(k, off, 2, 0)


# @port helper -- the three angles from +0x3a..+0x3c, each but a byte of 0xff, times 64
static func _angles(k: int) -> void:
	for i in 3:
		var v := KFObjTable.u8(k, 0x3A + i)
		if v != 0xFF:
			KFObjTable.put(k, 0x24 + 2 * i, 2, v << 6)
