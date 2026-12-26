class_name KFLightTable
extends RefCounted
# The 64 lighting records the cells and the models are lit by -- tile_look
# (0x801aeefc, 108 bytes each) -- made every frame as the game makes them,
# out of light_table_source (0x80081c8c, 48 bytes each), over the game's
# layout byte for byte:
#
#   light_table_reset, game_main's first call of a frame, copies each
#   source's light matrix (+0..+0x13) to +0 and its colour block -- the
#   colour matrix, the background colour, the fog's two words (+0x14..+0x2f)
#   -- to +0x50, and sets the word at 0x801aeef8;
#   light_table_step, the thirteenth, while that word is set writes the light
#   matrix turned by one, two and three quarter turns about Y into +0x14,
#   +0x28 and +0x3c -- the four orientations draw_tile picks by a cell's
#   +7 & 3 -- and clears it.
#
# The source is FDAT.T entry 97's block 5 for the first 48 and GAME.EXE's
# own data for the last 16 (lightsrc.bin, tools/lighting.py source). The
# levels' own routines that change a level's look (4, 6 and 26: levelin.gd's
# "look" calls) write into it (`look`), and it stays as they left it until a
# game starts (`fresh`).
#
# @exe game

const SOURCE := 0x80081C8C            # light_table_source
const LOOK := 0x801AEEFC              # tile_look
const PENDING := 0x801AEEF8           # the reset's word, which the step clears
const RECORDS := 64
const SRC := 48
const REC := 108
const BLENDED := 48                   # light_records_blend's bound: the last 16, the fades' and the flames' among them, are never blended
const NONE := 0xFFFF

static var source := PackedByteArray()  # light_table_source, 64 x 48
static var pending := 0                 # the word at 0x801aeef8
static var looks := {}                  # the levels' look records, {level: {address: bytes}}
static var moved := false              # the source has changed since tile_look was last made of it
static var mixes := []                  # what the frame has blended into the 48 so far
static var changes := 0                 # one up whenever tile_look is made of a source that has moved, and again as it is turned
static var unturned := false           # made of it, and not turned yet
static var gen := 0                     # what tile_look is made of as it stands, for whoever keeps a light worked out of it: a picture may be drawn half way through a frame


# @port data -- lightsrc.bin: light_table_source as game_main leaves it, as tools/level3d.py writes it (tools/lighting.py source)
static func load_source() -> bool:
	if source.size() == RECORDS * SRC:
		return true
	if not FileAccess.file_exists("res://lightsrc.bin"):
		return false
	source = FileAccess.get_file_as_bytes("res://lightsrc.bin")
	gen += 1
	return source.size() == RECORDS * SRC


# light_table_source as a game starts: read off the disc again, whatever the
# levels' own code made of it (look, below) in the game before.
# @port data -- the source forgotten and loaded anew, as init_level_state copies it (0x80017864)
static func fresh() -> void:
	source = PackedByteArray()
	load_source()


# @port helper -- an unsigned halfword of m at o
static func _u16(m: PackedByteArray, o: int) -> int:
	return int(m[o]) | (int(m[o + 1]) << 8)


# @port helper -- a halfword of v into m at o
static func _put16(m: PackedByteArray, o: int, v: int) -> void:
	m[o] = v & 0xFF
	m[o + 1] = (v >> 8) & 0xFF


# light_matrix_turn(src, dst, quarters): nine halfwords, three rows of (a,
# b, c), turned about Y -- 0 a copy, 1 each row (-c, b, a), 2 (-a, b, -c), 3
# (c, b, -a); any other count writes nothing. Each halfword is read and
# written in the game's order, so that a dst over its own src comes out as
# the game's does. Over m, src and dst offsets into it.
# @orig game:0x80016290 light_matrix_turn  status:verified -- the game's own over random matrices, every count and a dst laid over its src (tools/against.py)
static func matrix_turn(m: PackedByteArray, src: int, dst: int, q: int) -> PackedByteArray:
	# [the halfword of src a row's place takes, whether negated], in order
	var order: Array
	match q:
		0:
			order = [[0, false], [1, false], [2, false]]
		1:
			order = [[2, true], [1, false], [0, false]]
		2:
			order = [[0, true], [1, false], [2, true]]
		3:
			order = [[2, false], [1, false], [0, true]]
		_:
			return m
	for row in 3:
		for i in 3:
			var e: Array = order[i]
			var v := _u16(m, src + 6 * row + 2 * int(e[0]))
			_put16(m, dst + 6 * row + 2 * i, -v if bool(e[1]) else v)
	return m


# The levels' own look routine -- levels 4, 6 and 26 have it, the same code at
# their own addresses (4's 0x801e83a4): record `a` towards record `b` by
# t / 0x1000 into the source's record at `dest` -- the colour matrix (+0x14)
# and the light matrix (+0) by sub_800171b0 (KFLight.blend), the colour's
# three bytes (+0x28) and the two distances (+0x2c, +0x2e) by fixed_madd.
# light_table_reset takes it into tile_look.
# @port helper -- the overlays' look routine, held to level 4's own by the self-test (looks: tools/levelin.py look_cases)
static func look(a: PackedByteArray, b: PackedByteArray, dest: int, t: int) -> void:
	var d := dest - SOURCE
	if d < 0 or d + SRC > source.size() or a.size() < SRC or b.size() < SRC:
		return
	for off in [0x14, 0]:
		var ma := []
		var mb := []
		for i in 9:
			ma.append(_u16(a, off + 2 * i))
			mb.append(_u16(b, off + 2 * i))
		var m := KFLight.blend(ma, mb, KFWeapon.s16(t))
		for i in 9:
			_put16(source, d + off + 2 * i, int(m[i]))
	for i in 3:
		source[d + 0x28 + i] = KFLight.madd(int(a[0x28 + i]), int(b[0x28 + i]), t) & 0xFF
	for off in [0x2C, 0x2E]:
		_put16(source, d + off, KFLight.madd(_u16(a, off), _u16(b, off), t))


# A level's call of its look routine, ["look", routine, a, b, dest, t] as
# levelin.gd records it: the two records out of looks.json, by their
# addresses in the level's overlay.
# @port data -- looks.json, the levels' look records as tools/levelin.py writes them
static func look_call(lv: int, call: Array) -> bool:
	if looks.is_empty() and FileAccess.file_exists("res://looks.json"):
		looks = JSON.parse_string(FileAccess.get_file_as_string("res://looks.json"))
	var recs: Dictionary = looks.get(str(lv), {})
	var a = recs.get("%x" % int(call[2]))
	var b = recs.get("%x" % int(call[3]))
	if a == null or b == null or source.is_empty():
		return false
	look(PackedByteArray(a), PackedByteArray(b), int(call[4]), int(call[5]))
	moved = true
	return true


# light_table_reset: every source's light matrix and colour block into its
# record of tile_look, and the word that asks for the turns set.
# @orig game:0x800341e8 light_table_reset  status:verified -- the game's own over the snapshots' sources and strewn ones, all 6912 bytes it writes and its word (tools/against.py)
static func reset(look: PackedByteArray) -> PackedByteArray:
	if look.size() != RECORDS * REC:
		look.resize(RECORDS * REC)
	for i in RECORDS:
		var s := SRC * i
		var d := REC * i
		for j in 0x14:
			look[d + j] = source[s + j]
		for j in 0x1C:
			look[d + 0x50 + j] = source[s + 0x14 + j]
	pending = 1
	mixes = []
	if moved:
		moved = false
		unturned = true
		changes += 1
	gen = hash([changes, mixes])
	return look


# light_table_step: while the reset's word is set, each record's light
# matrix turned by one, two and three quarters beside it; the word cleared.
# @orig game:0x80034300 light_table_step  status:verified -- the game's own over strewn tables, with the word set and clear (tools/against.py)
static func step(look: PackedByteArray) -> PackedByteArray:
	if pending == 0:
		return look
	if unturned:
		unturned = false
		changes += 1
		gen = hash([changes, mixes])
	for i in RECORDS:
		var d := REC * i
		look = matrix_turn(look, d, d + 0x14, 1)
		look = matrix_turn(look, d, d + 0x28, 2)
		look = matrix_turn(look, d, d + 0x3C, 3)
	pending = 0
	return look


# sub_80034394 on one lighting record [r, g, b, near, far] (the bytes at
# +0x64 and the halves at +0x68, +0x6a): each moved by fixed_madd toward its
# target by k / 0x1000 -- 0xff in the colour or 0xffff for a distance leaves
# it -- and the two kept 0x1000 apart.
# @orig game:0x80034394 sub_80034394  status:verified -- through status_tick, the 48 records light_records_blend blends (tools/status.py; the self-test's the status:)
static func light_blend(rec: Array, rgb: Array, near: int, far: int, k: int) -> void:
	if int(rgb[0]) & 0xFF != 0xFF and int(rgb[1]) & 0xFF != 0xFF and int(rgb[2]) & 0xFF != 0xFF:
		for i in 3:
			rec[i] = KFLight.madd(int(rec[i]), int(rgb[i]), k) & 0xFF
	if near != NONE:
		rec[3] = KFLight.madd(int(rec[3]), near, k) & 0xFFFF
		if int(rec[4]) - 0x1000 < int(rec[3]):
			rec[4] = (int(rec[3]) + 0x1000) & 0xFFFF
	if far != NONE:
		rec[4] = KFLight.madd(int(rec[4]), far, k) & 0xFFFF
		if int(rec[4]) < int(rec[3]) + 0x1000:
			rec[3] = (int(rec[4]) - 0x1000) & 0xFFFF


# sub_8003456c (r, g, b, near, far, k) and light_records_blend: each of
# tile_look's first 48 records blended -- the darkness's, the light's, the
# groundal shield's and the spells', one over another as they come in the
# frame, over what light_table_reset has put there.
# @orig game:0x8003456c sub_8003456c  status:verified -- through whole frames, 19162 of 19162 of the game's own over the 28 levels, tile_look's 6912 bytes after each (tools/worldframe.py, godot/framecheck.gd)
# @orig game:0x800344dc light_records_blend  status:verified -- the same frames; bit 1 of its flags, the light matrix's, no caller sets, so that arm is not here
static func blend(look: PackedByteArray, rgb: Array, near: int, far: int, k: int) -> PackedByteArray:
	if look.size() != RECORDS * REC:
		return look
	mixes.append([rgb, near, far, k])
	gen = hash([changes, mixes])
	var made := {}                       # many classes share a background and a fog
	for i in BLENDED:
		var o := REC * i + 0x64
		var key := look.slice(o, o + 8)
		if not made.has(key):
			var rec := [look[o], look[o + 1], look[o + 2], _u16(look, o + 4), _u16(look, o + 6)]
			light_blend(rec, rgb, near, far, KFWeapon.s16(k))
			made[key] = PackedByteArray([rec[0], rec[1], rec[2], look[o + 3], int(rec[3]) & 0xFF, int(rec[3]) >> 8, int(rec[4]) & 0xFF, int(rec[4]) >> 8])
		var b: PackedByteArray = made[key]
		for j in 8:
			look[o + j] = b[j]
	return look
