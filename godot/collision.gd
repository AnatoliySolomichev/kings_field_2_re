class_name KFCollision
extends RefCounted
# The game's own collision, transcribed from `tools/collision.py`, which was
# transcribed from `tile_collision` at 0x8003260c and checked against the
# game's own answers on every logged call — 4264 of them, all exact.
#
# Handing a physics engine the drawn mesh instead gets four things wrong, and
# each is a property of this model rather than of the geometry:
#
#   * ramps and bridges     the floor opcodes return a height that varies
#                           across the cell, so you rise as you cross it
#   * stepping over a low wall
#                           the blocking branch writes the wall's top into the
#                           same "nearest surface" it uses for floors, so a wall
#                           you cannot pass through is a floor you can stand on
#   * stairs                the same mechanism, one step at a time
#   * falling into water     nothing is solid unless a shape says so
#
# Which is also why the original needs no jump: you never jump, you are lifted.
#
# All arithmetic here is the PlayStation's: integers, world units, Y increasing
# downward. The caller converts.
#
# @exe game

const W := 80
const CELL := 0x800
const OFF_MAP := 0x3F             # the shape of the cell at 0x8008190c, height 0: what stands off the map's edge
const NO_SURFACE := 100000

const WALL_BIT := 5
const FLOOR_BIT := 4
const CEIL_BIT := 8
const DIAG_BIT := 6
const BLOCKING := WALL_BIT | DIAG_BIT      # bits 0 and 1: something lateral

# collision_ceiling (0x801e6478) starts 40000 above the base, and the handlers
# overwrite it: 0x11, a wall whose bottom is not below the head (a beam), 0x31
# and 0x35. A ramp whose run op5 is under 0x40 leaves a push of (op4 << 7) /
# op5 along face << 10 (0x801e6498, 0x801e649c) -- tools/collision.py.
const CEIL_START := -40000
const NO_CEILING := -100000
const STEEP := 0x40

var cells := PackedInt32Array()
var upper := PackedByteArray()          # each cell's byte +5, the upper layer's tile (tools/gdcoll.py)
var light := PackedByteArray()          # each cell's lighting classes, bytes +4 and +9 & 0x3f (KFLight)
var look := PackedByteArray()           # tile_look, the 64 lighting records of 108 bytes (tools/lighting.py)
# Per cell, the layers whose byte +4 carries 0x40: bit 0 layer 0, bit 1 the
# other. collide_query's flag 2 (0x80033f94) makes them walls to the creatures,
# whose flags are 0x93, and not to the player's 0x31.
var fence := PackedByteArray()
var shapes := {}
var radius := 800
var body := 1700
var isqrt_table := PackedInt32Array()
var isqrt_below := PackedInt32Array()   # the 192 halfwords 640 bytes before it
var sin_table := PackedInt32Array()
var ratan_table := PackedInt32Array()
var occ := PackedInt32Array()        # each cell's occupancy count, byte +2 >> 2
# What of each cell's count is left wrong by whatever moves a thing without
# its mark -- a warp on the level in hand, a door's shove, world_slide's
# creatures: the mark stays where the thing was, and its tick takes one
# off where it is now (`moved`). Empty until something does; the level read
# again clears it.
var drift := PackedInt32Array()
const PLAYER_MARK := 0x320           # the radius the player's own mark is laid with
var others: Callable                 # others.call(cx, cz): the creatures' marks on a cell, asked for while there is drift
var objects_off := {}                # slots object_collide skips: +0 gone 0 since the export
var objects := []                    # [slot, 0 circle / 1 rect, a, b, byte +3,
                                     #  x, y, z, top, angle, push radius]


# @port data -- reads collNN.json: the grid's collision fields and the tile shapes, as tools/gdcoll.py writes them
func load_from(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("collision data not found: " + path)
		return false
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY:
		push_error("collision data is not JSON: " + path)
		return false
	cells = PackedInt32Array(d["cells"])
	upper = PackedByteArray(d.get("upper", []))
	light = PackedByteArray(d.get("light", []))
	look = PackedByteArray(d.get("look", []))
	if d.has("fence"):
		fence = PackedByteArray(d["fence"])
	shapes = d["shapes"]
	radius = int(d["radius"])
	body = int(d["body"])
	if d.has("isqrt"):
		isqrt_table = PackedInt32Array(d["isqrt"])
	if d.has("isqrt_below"):
		isqrt_below = PackedInt32Array(d["isqrt_below"])
	if d.has("sin"):
		sin_table = PackedInt32Array(d["sin"])
	if d.has("ratan"):
		ratan_table = PackedInt32Array(d["ratan"])
	if d.has("occ"):
		occ = PackedInt32Array(d["occ"])
	if d.has("objects"):
		objects = d["objects"]
	return true


# What the collision, the view and the light read of a grid, off its own bytes
# (grid.gd), as tools/gdcoll.py writes it into collNN.json.
# @port data -- a grid's 64 000 bytes as this file's fields
static func fields_of(g: PackedByteArray) -> Dictionary:
	var c := PackedInt32Array()
	var up := PackedByteArray()
	var lit := PackedByteArray()
	var fenced := PackedByteArray()
	c.resize(6 * W * W)
	up.resize(W * W)
	lit.resize(2 * W * W)
	fenced.resize(W * W)
	for i in W * W if g.size() == 10 * W * W else 0:
		var o := 10 * i
		var q := 6 * i
		c[q] = g[o + 3]
		c[q + 1] = g[o + 2] & 3
		c[q + 2] = g[o + 1]
		c[q + 3] = g[o + 8]
		c[q + 4] = g[o + 7] & 3
		c[q + 5] = g[o + 6]
		up[i] = g[o + 5]
		lit[2 * i] = g[o + 4] & 0x3F
		lit[2 * i + 1] = g[o + 9] & 0x3F
		fenced[i] = (g[o + 4] >> 6 & 1) | (g[o + 9] >> 5 & 2)
	return {"cells": c, "upper": up, "light": lit, "fence": fenced}


# @port engine -- another grid under everything that asks this one, and its tiles' shapes with it unless none are given
func take(of: Dictionary, its := {}) -> void:
	cells = of["cells"]
	upper = of["upper"]
	light = of["light"]
	fence = of["fence"]
	if not its.is_empty():
		shapes = its


# Every cell's count as the grid's bytes have it, whoever stands there now
# ([x, z, radius] each) counted in: `occ` is what is left without them.
# @port helper -- a grid's +2 >> 2 into this file's counts; every one 0 with no grid given
func counted(g: PackedByteArray, stand: Array) -> void:
	occ = PackedInt32Array()
	occ.resize(W * W)
	drift = PackedInt32Array()
	for m in stand:
		var r := int(m[2]) + 0x800
		for cz in range(maxi((int(m[1]) - r) >> 11, 0), mini((int(m[1]) + r) >> 11, W - 1) + 1):
			for cx in range(maxi((int(m[0]) - r) >> 11, 0), mini((int(m[0]) + r) >> 11, W - 1) + 1):
				occ[cz * W + cx] -= 1
	for i in W * W if g.size() == 10 * W * W else 0:
		occ[i] += g[10 * i + 2] >> 2


# 0x80076cc4 and 0x80076da0, over the game's own quarter wave: 0x1000 to the
# turn, 4096 to the unit. Not Godot's sin() -- these are the values the
# PlayStation actually multiplied by.
# @orig game:0x80076cc4 game_sin  status:verified -- 4396 of 4396 calls of the game's own, every angle and some past the circle (tools/routines.py)
func game_sin(a: int) -> int:
	if sin_table.is_empty():
		return 0
	if a < 0:
		return -game_sin(-a)
	a &= 0xFFF
	if a < 0x401:
		return sin_table[a]
	if a < 0x801:
		return sin_table[0x800 - a]
	if a < 0xC01:
		return -sin_table[a - 0x800]
	return -sin_table[0x1000 - a]


# @orig game:0x80076da0 game_cos  status:verified -- 4396 of 4396 calls of the game's own (tools/routines.py)
func game_cos(a: int) -> int:
	if sin_table.is_empty():
		return 0
	a = absi(a) & 0xFFF
	if a < 0x401:
		return sin_table[0x400 - a]
	if a < 0x801:
		return -sin_table[a - 0x400]
	if a < 0xC01:
		return -sin_table[0xC00 - a]
	return sin_table[a - 0xC00]


# A pair of angles to a unit direction, the way the GTE does it.
#
# `rot_matrix_x` (0x80016598) writes [0x1000,0,0; 0,cos,-sin; 0,sin,cos] and
# `rot_matrix_y` (0x8001660c) writes [cos,0,-sin; 0,0x1000,0; sin,0,cos].
# `ApplyMatrixLV` (0x80074840) loads a matrix into the GTE rotation registers
# and runs MVMVA with no translation, storing MAC1..3 -- the 32-bit results,
# not the saturated IR ones.
#
# `direction_from_angles` (0x800167cc) rotates (0, 0, 0x1000) by the
# **negated** first angle about the first axis and then by the second about
# the second. **Between the two stages the game copies the three 32-bit
# results into a 16-bit SVECTOR**, so that truncation is part of the answer.
# Eleven pieces of actor, object and effect code ask which way something
# points, and this is what they ask.
# @orig game:0x80016598 rot_matrix_x  status:verified
func rot_matrix_x(a: int) -> PackedInt32Array:
	var s := game_sin(a)
	var c := game_cos(a)
	return PackedInt32Array([0x1000, 0, 0, 0, c, -s, 0, s, c])


# @orig game:0x8001660c rot_matrix_y  status:verified
func rot_matrix_y(a: int) -> PackedInt32Array:
	var s := game_sin(a)
	var c := game_cos(a)
	return PackedInt32Array([c, 0, -s, 0, 0x1000, 0, s, 0, c])


# rot_matrix_z (0x80016680): about z by one angle -- [cos, -sin, 0; sin,
# cos, 0; 0, 0, 0x1000], the angle taken as a halfword and each entry
# stored as one. matrix_from_angles' third.
# @orig game:0x80016680 rot_matrix_z  status:verified 600/600 -- tools/routines.py, the game's own over strewn angles, the nine halfwords; the self-test this to it
func rot_matrix_z(a: int) -> PackedInt32Array:
	var s := game_sin(_s16(a))
	var c := game_cos(_s16(a))
	return PackedInt32Array([_s16(c), _s16(-s), 0, _s16(s), _s16(c), 0, 0, 0, 0x1000])


# @orig game:0x80074840 ApplyMatrixLV  status:verified
func apply_matrix(m: PackedInt32Array, v: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array([0, 0, 0])
	for r in range(3):
		var acc := m[3 * r] * v[0] + m[3 * r + 1] * v[1] + m[3 * r + 2] * v[2]
		out[r] = acc >> 12
	return out


# @port helper -- a halfword, sign-extended
func _s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v >= 0x8000 else v


# @orig game:0x800167cc direction_from_angles  status:verified
func direction_from_angles(pitch: int, yaw: int) -> PackedInt32Array:
	var v := apply_matrix(rot_matrix_x(-pitch), PackedInt32Array([0, 0, 0x1000]))
	for i in range(3):
		v[i] = _s16(v[i])
	var w := apply_matrix(rot_matrix_y(yaw), v)
	for i in range(3):
		w[i] = _s16(w[i])
	return w


# The game's own arctangent: vec_angle (0x80016ab8) with arctan_unit
# (0x800742ac) under it. Twelve CORDIC iterations over a table of atan(2**-i)
# in the game's 0x1000-to-the-turn units -- 511, 302, 159, 81, 41, 20, 10, 5,
# 3, 1, 0, 0, against 512.00, 302.25, 159.70, 81.07 ... computed. The table's
# own rounding is why this disagrees with a real atan2 by up to 4.37 units of
# 4096: that is the game's answer, not an error in the copy.
#
# Nineteen routines in GAME.EXE call it, all of them things that turn towards
# something.
const CORDIC := [511, 302, 159, 81, 41, 20, 10, 5, 3, 1, 0, 0]


# @orig game:0x800742ac arctan_unit  status:verified -- 557 of 557 calls of the game's own (tools/routines.py)
func arctan_unit(ratio: int) -> int:
	var x := 0x1000
	var y := ratio
	var z := 0
	for i in range(12):
		var nx: int
		var ny: int
		if y >= 0:
			nx = x + (y >> i)
			ny = y - (x >> i)
			z += CORDIC[i]
		else:
			nx = x - (y >> i)
			ny = y + (x >> i)
			z -= CORDIC[i]
		x = nx
		y = ny
	return z


# MIPS `div` truncates towards zero; GDScript's integer / does too, but the
# shift has to happen first and stay exact, so both are written out.
# @port helper -- the MIPS div, truncating towards zero
func _idiv(a: int, b: int) -> int:
	var q := absi(a) / absi(b)
	return -q if (a < 0) != (b < 0) else q


# What the frame's walking leaves at three words of effect_tick's frame before
# the effects run: sp+0x28, which the second flash takes for its life
# (effects.gd _tick_flash), and sp+0x50 and 0x54, whose first three halfwords
# move the first tornado's strike (_tick_tornado). KEEP where nothing wrote,
# UNSAID where something did that is not worked out here. `ratio` is what the
# last vec_angle handed arctan_unit, KEEP for a (0, 0); `asked` the last tile
# query's x, y, z, whether its shape has any instruction, and the lock 0x18
# sets.
const KEEP := 1 << 40
const UNSAID := 1 << 41
const WORDS := [0x28, 0x50, 0x54]
static var low := [KEEP, KEEP, KEEP]
# Likewise actor_animation_effects' sp+0x98, the frames a lobbed arrow leads
# the player by when the player is out of its reach (effects.gd volley_fire):
# the -1 tile_collision counts its instructions down to, asked for the
# player's floor each frame, or the player's height, 0x6a4, that a push of
# the player's (player_move) hands object_collide's rectangles after it.
static var lob := -1
var ratio := KEEP
var asked := [0, 0, 0, false, false]
var rect := KEEP                      # the same of object_collide's last rectangle
static var limb_turn := 0             # and the last element of that one's matrix, matrix_from_angles' (actor_vertex_point)
static var limbed := false            # a creature asked at a vertex of its model since this was cleared (actors.gd first_at)
static var tested := -1               # the last creature actor_spot_taken put to in_range since then, its slot


# What arctan_unit leaves of its own when its frame begins `at` past
# effect_tick's: x, y and the angle, each kept for its twelve turns, from
# sp+0, 0x38 and 0x70 on. The last ratio's; nothing for a (0, 0).
# @port helper -- arctan_unit's frame (0x800742ac) seen from effect_tick's
func arctan_leaves(at: int) -> void:
	if ratio == KEEP:
		return
	var x := 0x1000
	var y := ratio
	var z := 0
	for i in 13:
		for k in 3:
			match WORDS[k] - at - 4 * i:
				0:
					low[k] = x
				0x38:
					low[k] = y
				0x70:
					low[k] = z
		if i == 12:
			break
		var nx := x + (y >> i) if y >= 0 else x - (y >> i)
		z += CORDIC[i] if y >= 0 else -int(CORDIC[i])
		y = y - (x >> i) if y >= 0 else y + (x >> i)
		x = nx


# @orig game:0x80016ab8 vec_angle  status:verified -- 601 of 601 calls of the game's own, the axes and diagonals among them (tools/routines.py)
func vec_angle(u: int, v: int) -> int:
	ratio = KEEP
	if absi(v) >= absi(u):
		if v == 0:
			return 0
		ratio = _idiv(u << 12, v)
		return (-arctan_unit(ratio)) & 0xFFF if v > 0 else 0x800 - arctan_unit(ratio)
	ratio = _idiv(v << 12, u)
	if u < 0:
		return arctan_unit(ratio) + 0x400
	return arctan_unit(ratio) + 0xC00


# vec_length_2d (0x80016c08): each >> 3, the squares summed in a word, the
# game's root, << 3.
# @orig game:0x80016c08 vec_length_2d  status:verified -- 600 of 600 calls of the game's own, sums past a word among them (tools/routines.py); through the lob's six passes, tools/effects.py volley_check
func vec_length_2d(a: int, b: int) -> int:
	return isqrt(((a >> 3) * (a >> 3) + (b >> 3) * (b >> 3)) & 0xFFFFFFFF) << 3


# vec_length_3d (0x80016c44): the same in three.
# @orig game:0x80016c44 vec_length_3d  status:verified -- 600 of 600 calls of the game's own (tools/routines.py); through fire storm's homing, tools/effects.py spell_hit_check
func vec_length_3d(x: int, y: int, z: int) -> int:
	return isqrt(((x >> 3) * (x >> 3) + (y >> 3) * (y >> 3) + (z >> 3) * (z >> 3))
		& 0xFFFFFFFF) << 3


# vec_to_angles (0x80016c90): [pitch, yaw, 0] of a vector, as
# direction_from_angles takes them back -- the yaw its bearing on the ground,
# the pitch the bearing of dy over the ground's length.
# @orig game:0x80016c90 vec_to_angles  status:verified -- 600 of 600 calls of the game's own, the three halfwords it writes (tools/routines.py); through effect_aim, tools/effects.py aim
func vec_to_angles(dx: int, dy: int, dz: int) -> Array:
	var yaw := _s16(vec_angle(dx, dz))
	var pitch := (-vec_angle(dy, vec_length_2d(dx, dz))) & 0xFFF
	return [pitch, yaw, 0]


# sub_80017210 (flag, d, h, g, v, &t, &angle): how to throw at speed v under
# a fall of g a frame onto a point d away and h above. The two times the
# quadratic gives, (v v / 4 - h g / 4 +- the root) * 2 / g g, the nearer not
# yet past (flag 0) or the larger; t its root, the frames scaled, and the
# pitch vec_angle(((h + 2 g T) << 12) / (v / 2) / (t / 2), ((d << 14) / v) / t).
# [0, t, angle], or [-1] with nothing written: the root of a negative, or both
# times past. A creature's volley leads the player by it (effects.gd), and
# sub_8001749c throws a creature at a point (ai.gd lob_to).
# @orig game:0x80017210 lob_solve  status:verified -- 600 of 600 calls of the game's own (tools/routines.py), 456 of them a throw
func lob_solve(flag: int, d: int, h: int, g: int, v: int) -> Array:
	var s4 := _s32w(v * v)
	var s0 := _s32w(g * g)
	var a0 := s4 >> 6
	var disc := _s32w(_s32w(_s32w(a0 * a0) - _s32w(_s32w(_s32w(s0 * d) >> 10) * (d >> 2)))
		- _s32w(_s32w(_s32w(g * a0) >> 3) * (h >> 2)))
	if disc < 0:
		return [-1]
	var r := _s32w(isqrt(_s32w(disc << 4)) << 2)
	var v1 := _s32w((s4 >> 2) - (_s32w(h * g) >> 2))
	var t1 := _s32w(_s32w(v1 + r) << 1) / s0
	var t2 := _s32w(_s32w(v1 - r) << 1) / s0
	if t1 <= 0 and t2 <= 0:
		return [-1]
	var tt := t1
	if flag == 0:
		if t1 <= 0 or t2 < t1:
			tt = t2
	elif t1 < t2:
		tt = t2
	var q := isqrt(_s32w(tt << 14))
	var x := (_s32w(d << 14) / v) / q
	var y := (_s32w(_s32w(h + (_s32w(g * tt) << 1)) << 12) / (v >> 1)) / (q >> 1)
	return [0, q, vec_angle(y, x)]


# @port helper -- a word's low 32 bits, signed: the CPU's wrap
static func _s32w(v: int) -> int:
	v &= 0xFFFFFFFF
	return v - 0x100000000 if v & 0x80000000 else v


# 0x80074508: the game's integer square root, through the GTE leading-zero count
# and a 192-entry table. NOT floor(sqrt(x)) -- a perfect square comes back one
# short, isqrt(40000) = 199, and the walking step depends on that unit.
# The input is a 32-bit word: the GTE's LZCR counts the leading ones of a
# negative one, and the shift keeps it negative, so such an input reads the
# 192 halfwords 640 bytes before the table (isqrt_below) -- the fire ball's
# (dx ^ 2) hands it some.
# @orig game:0x80074508 game_isqrt  status:verified -- 607 of 607 calls of the game's own, through its GTE leading-zero count (tools/routines.py); and 5010 of 5010 32-bit inputs, the negative ones among them (tools/movement.py)
func isqrt(x: int) -> int:
	x &= 0xFFFFFFFF
	if isqrt_table.is_empty():
		return 0
	var sign := (x >> 31) & 1
	var lzc := 0
	var bit := 31
	while bit >= 0 and ((x >> bit) & 1) == sign:
		lzc += 1
		bit -= 1
	if lzc == 0x20:
		return 0
	var t2 := lzc & ~1
	var t1 := (0x1F - t2) >> 1
	var t3 := t2 - 0x18
	var t4: int
	if t3 >= 0:
		t4 = (x << t3) & 0xFFFFFFFF
		if t4 & 0x80000000:
			t4 -= 0x100000000
	else:
		t4 = (x - 0x100000000 if sign else x) >> (0x18 - t2)
	var idx := t4 - 0x40
	var v := 0
	if idx >= 0 and idx < isqrt_table.size():
		v = isqrt_table[idx]
	elif idx >= -320 and idx < -128 and isqrt_below.size() == 192:
		v = isqrt_below[idx + 320]
	else:
		return 0
	return ((v << t1) & 0xFFFFFFFF) >> 12


# 0x8007458c, the library's SquareRoot12: isqrt's leading-zero count and
# table with the root left in 20.12 -- a shift left by (0x13 - t2) >> 1, or
# right (srlv) by its negation, and no >> 12. A lightning's bolt sizes its
# sphere through it twice.
# @orig game:0x8007458c game_sqrt12  status:verified -- through the lightning's bolts, tools/effects.py spell_hit_check against the game's own
func sqrt12(x: int) -> int:
	x &= 0xFFFFFFFF
	if isqrt_table.is_empty():
		return 0
	var sign := (x >> 31) & 1
	var lzc := 0
	var bit := 31
	while bit >= 0 and ((x >> bit) & 1) == sign:
		lzc += 1
		bit -= 1
	if lzc == 0x20:
		return 0
	var t2 := lzc & ~1
	var t1 := (0x13 - t2) >> 1
	var t3 := t2 - 0x18
	var t4: int
	if t3 >= 0:
		t4 = (x << t3) & 0xFFFFFFFF
		if t4 & 0x80000000:
			t4 -= 0x100000000
	else:
		t4 = (x - 0x100000000 if sign else x) >> (0x18 - t2)
	var idx := t4 - 0x40
	var v := 0
	if idx >= 0 and idx < isqrt_table.size():
		v = isqrt_table[idx]
	elif idx >= -320 and idx < -128 and isqrt_below.size() == 192:
		v = isqrt_below[idx + 320]
	else:
		return 0
	if t1 >= 0:
		return (v << t1) & 0xFFFFFFFF
	return (v & 0xFFFFFFFF) >> -t1


# @orig game:0x800328c0 tile_op_20_wall  status:verified -- opcode 0x20's face test, which 0x21 and 0x22 make on two faces; 1427 of 1430, 83 of 83 and 143 of 143 logged calls on cells carrying them
func _plane(f: int, tx: int, tz: int, op0: int, a3: int, t6: int) -> bool:
	match f:
		0: return tx <= op0 + a3
		1: return tz >= t6 - op0
		2: return tx >= t6 - op0
		_: return tz <= op0 + a3


# Handler 0x24: a wall of limited length, op0..op1 from its own face.
# @orig game:0x80032c3c tile_collision+0x630  status:verified -- opcode 0x24; 4 of 4 logged calls on cells carrying it
func _slab(f: int, tx: int, tz: int, a3: int, a: Array) -> bool:
	var u := tx
	match f:
		1: u = CELL - tz
		2: u = CELL - tx
		3: u = tz
	return int(a[0]) - a3 <= u and u <= int(a[1]) + a3


# Handler 0x23: a wall at 45 degrees. This is what the tx +- tz values the
# routine precomputes in its prologue are for.
# @orig game:0x80032b90 tile_collision+0x584  status:verified -- opcode 0x23; 82 of 82 logged calls on cells carrying it
func _diag_wall(f: int, tx: int, tz: int, a3: int, a: Array) -> bool:
	var d := tx - tz
	var adj := -CELL
	match f:
		1:
			d = -tx - tz
			adj = -0x1000
		2:
			d = tz - tx
		3:
			d = tx + tz
			adj = 0
	return d <= int(a[0]) + a3 + adj


# Handler 0x30: a sloping floor. Returns NO_SURFACE when outside its extent.
# @orig game:0x80032f78 tile_op_30_ramp  status:verified -- opcode 0x30; 3558 of 3558 logged calls on cells carrying it
func _ramp(f: int, tx: int, tz: int, a3: int, t6: int, a: Array) -> int:
	var op1 := int(a[1])
	var op2 := int(a[2])
	var op5 := int(a[5])
	if op5 == 0:
		return NO_SURFACE
	var q := 0
	var inside := false
	match f:
		0:
			inside = op1 - a3 <= tx and tx <= op2 + a3
			q = tz
		1:
			inside = t6 - op2 <= tz and tz <= a3 + CELL - op1
			q = tx
		2:
			inside = t6 - op2 <= tx and tx <= a3 + CELL - op1
			q = CELL - tz
		_:
			inside = op1 - a3 <= tz and tz <= op2 + a3
			q = CELL - tx
	if not inside:
		return NO_SURFACE
	return int(a[0]) - (q / op5 + 1) * int(a[4])


# Handler 0x32: a floor sloping along a diagonal, clamped into op1..op2.
# @orig game:0x80033460 tile_collision+0xe54  status:verified -- opcode 0x32; 166 of 166 logged calls on cells carrying it
func _diag_ramp(f: int, tx: int, tz: int, a: Array) -> int:
	var a2 := _corner_way(f, tx, tz)
	var op1 := int(a[1])
	var op5 := int(a[5])
	if a2 < op1 or op5 == 0:
		return NO_SURFACE
	a2 = min(a2, int(a[2]))
	return int(a[0]) - ((a2 - op1) / op5) * int(a[4])


# @port helper -- how far across the cell from one corner to the other a point is, by the face
static func _corner_way(f: int, tx: int, tz: int) -> int:
	match f:
		1: return tx + tz
		2: return CELL + tx - tz
		3: return 0x1000 - tx - tz
	return CELL + tz - tx


# Whether 0x32's slope is under the point, not one of its two flats: past op1,
# or short of op2.
# @port helper -- the test 0x80033564 makes before it leaves the push
static func _diag_slopes(f: int, tx: int, tz: int, a: Array) -> bool:
	var a2 := mini(_corner_way(f, tx, tz), int(a[2]))
	return int(a[1]) < a2 or a2 < int(a[2])


# Handlers 0x33 and 0x34: a corner slope, following the nearer axis or the
# farther one. The diagonal is in plan; the pitch is usually very gentle.
# @orig game:0x800331b0 tile_collision+0xba4  status:verified -- opcode 0x33, the nearer axis; 193 of 193 logged calls on cells carrying it
# @orig game:0x80033308 tile_collision+0xcfc  status:verified -- opcode 0x34, the farther; 413 of 413
func _corner(f: int, tx: int, tz: int, a: Array, outer: bool) -> int:
	var p := tx
	var q := tz
	match f:
		1:
			p = tx
			q = CELL - tz
		2:
			p = CELL - tx
			q = CELL - tz
		3:
			p = CELL - tx
			q = tz
	var v: int = max(p, q) if outer else min(p, q)
	var div := int(a[3])
	if div == 0:
		return NO_SURFACE
	return int(a[0]) - (v / div + 1) * int(a[2])


# Which of a cell's two layers a query at `ymid` belongs to. This is
# `0x800324f0`, the routine the wrapper calls before the collision proper: the
# heights count upward in units of 128, so the query's own height is
# -(ymid >> 7), and the rule is "stand on the layer whose floor is not above
# you", falling back to the other when the nearer one is absent.
#
# Exporting only layer 5 and skipping this put the lower room's floor under a
# player standing on the bridge above it.
# @orig game:0x800324f0 select_cell_layer  status:verified -- inside the grid, the layer and the base height query takes from it: tools/routines.py cell_layer_cases, 600 of 600 calls of the game's own over strewn places, heights and the cell's two layers' heights; the self-test. Outside the grid query answers before it, as the game's 0x8008190c cell does
func _layer(i: int, ymid: int) -> int:
	var ha := cells[i + 2]          # layer 0's height
	var hb := cells[i + 5]          # layer 5's height
	var hu := (-(ymid >> 7)) & 0xFFFF
	if hb < ha:
		return 3 if (hu < ha and hb != 0) else 0
	return 0 if (hu < hb and ha != 0) else 3


# The answer: which kinds of surface this position is against, and the nearest
# one, which is what you stand on. `y` is the feet; the body height above them
# is what the wall test uses, and its middle is what picks the layer.
#
# `ymid` overrides that last part, because the game has two wrappers and they
# disagree: 0x80033d38 halves the body height, 0x80033b44 passes a flat y-0x500.
# `surface()` below is the second one, which is what the walking code asks.
#
# What opcodes 0x17, 0x18 and 0x19 left behind on the last query, by opcode.
# The game keeps them at 0x801e6484, 0x801e647c and 0x801e6480 and nothing but
# plane_depth_check reads them.
var surfaces := {}
var flags := 0                       # the fifth argument's top nibble, which only 0x18 reads
# collision_layer_offset (0x801e646e), 0 or 5: the layer the last tile_collision
# looked at, whoever asked it -- one word for the player, the creatures and the
# effects, which effect_move reads after an ask of no tiles too
var layer_offset := 0
var scratch := 0                     # collision_scratch (0x801e6470): the base collide_at_cell last read


# `lay`, 0 or 3, puts the layer outright, as collide_at_cell does.
# @orig game:0x8003260c tile_collision  status:verified -- 8075 of 8078 logged calls, through tools/collision.py; its whole answer -- the mask, the surface, the ceiling, the push and its angle, the layer -- tools/routines.py tile_answer_cases, 6000 of 6000 of the game's own over eight levels; the self-test
func query(x: int, y: int, z: int, ymid := 0x7FFFFFFF, lay := -1) -> Dictionary:
	if ymid == 0x7FFFFFFF:
		ymid = y - (body >> 1)
	var out := {"mask": 0, "floor": NO_SURFACE, "ceil": CEIL_START, "push": 0,
		"push_angle": 0, "at": -1, "base": 0}
	surfaces.clear()                 # the three planes seeded to 100000 at tile_collision's entry
	var cx := x >> 11
	var cz := z >> 11
	var i := -1                      # 0x800325dc: off the map, the one cell GAME.EXE keeps for it
	var sid := OFF_MAP
	var rot := 0
	var base := 0
	if cx >= 0 and cx < W and cz >= 0 and cz < W:
		i = (cz * W + cx) * 6 + (_layer((cz * W + cx) * 6, ymid) if lay < 0 else lay)
		sid = cells[i]
		rot = cells[i + 1]
		base = -128 * cells[i + 2]
	var key := str(sid)
	out["ceil"] = base + CEIL_START
	out["at"] = i                    # the cell and layer, what 0x801e6468 holds
	layer_offset = 5 if i >= 0 and i % 6 != 0 else 0
	out["base"] = base               # collision_scratch, as select_cell_layer leaves it
	asked = [x, y, z, shapes.has(key) and not shapes[key]["ins"].is_empty(), false]
	if not shapes.has(key):             # 255 is a shape too: the void (tools/collision.py Level.shape)
		return out
	var sh: Dictionary = shapes[key]
	var a3 := (radius * int(sh["scale"])) >> 12
	var t6 := CELL - a3
	var tx := x & 0x7FF
	var tz := z & 0x7FF
	var s3 := y - body
	var cur := NO_SURFACE
	var mask := 0
	var ceil := base + CEIL_START
	var push := 0
	var push_angle := 0
	var locked := false              # [sp+0x10]: 0x18 sets it, 0x10 obeys it

	for ins in sh["ins"]:
		var op := int(ins[0])
		var a: Array = ins[1]
		if op == 0x10 and a.size() >= 1 and not locked:
			var h := int(a[0]) + base
			cur = int(min(cur, h))
			if cur < y:
				mask |= FLOOR_BIT
		elif op == 0x11 and a.size() >= 2:
			# a ceiling: overhead when the head is inside it, a surface if not
			var top := int(a[0]) + base
			if s3 < top:
				var bot := int(a[1]) + base
				if bot < s3:
					mask |= CEIL_BIT
					ceil = top
				else:
					cur = int(min(cur, bot))
					ceil = NO_CEILING
			else:
				ceil = top
		elif (op == 0x30 or op == 0x35) and a.size() >= 6:
			# 0x35 is 0x30 with a top: a head below it makes it the ceiling
			# (0x80033604); either leaves its push when steep (0x80033710)
			var face := (int(a[3]) + rot) & 3
			var d := _ramp(face, tx, tz, a3, t6, a)
			if d != NO_SURFACE:
				var rtop := int(a[0]) + base
				if op == 0x35 and not (s3 < rtop):
					ceil = rtop
				else:
					if d + base < cur:
						cur = d + base
						if cur < y:
							mask |= FLOOR_BIT
					if int(a[5]) < STEEP:
						push = _idiv(int(a[4]) << 7, int(a[5]))
						push_angle = face << 10
		elif op == 0x31 and a.size() >= 5:
			# a gap in a wall, armed by a wall before it: tools/collision.py
			if (mask & 1) and _opening((int(a[4]) + rot) & 3, tx, tz, a3, a):
				cur = int(a[2]) + base
				ceil = int(a[3]) + base
				if s3 < ceil:
					mask |= CEIL_BIT
				if not (cur < y):
					mask &= ~0x205
		elif op == 0x32 and a.size() >= 6:
			var f2 := (int(a[3]) + rot) & 3
			var d2 := _diag_ramp(f2, tx, tz, a)
			if d2 != NO_SURFACE:
				if d2 + base < cur:
					cur = d2 + base
					if cur < y:
						mask |= FLOOR_BIT
				if int(a[5]) < STEEP and _diag_slopes(f2, tx, tz, a):     # 0x80033564
					push = _idiv(int(a[4]) << 7, int(a[5]))
					push_angle = (f2 << 10) - 0x200
		elif (op == 0x33 or op == 0x34) and a.size() >= 4:
			var f3 := (int(a[1]) + rot) & 3
			var d3 := _corner(f3, tx, tz, a, op == 0x34)
			if d3 != NO_SURFACE:
				if d3 + base < cur:
					cur = d3 + base
					if cur < y:
						mask |= FLOOR_BIT
				if int(a[3]) < STEEP:         # 0x8003329c, 0x800333f4
					push = _idiv(int(a[2]) << 7, int(a[3]))
					push_angle = (f3 << 10) + 0x200
		elif op == 0x23 and a.size() >= 4:
			if _diag_wall((int(a[3]) + rot) & 3, tx, tz, a3, a):
				var lo := int(a[1]) + base
				var hi := int(a[2]) + base
				if not (s3 < lo):
					ceil = lo
				elif hi < cur:
					cur = hi
					if y > hi:
						mask |= DIAG_BIT
		elif op == 0x24 and a.size() >= 5:
			if _slab((int(a[4]) + rot) & 3, tx, tz, a3, a):
				var lo2 := int(a[2]) + base
				var hi2 := int(a[3]) + base
				if not (s3 < lo2):
					ceil = lo2
				elif hi2 < cur:
					cur = hi2
					if y > hi2:
						mask |= WALL_BIT
		elif op == 0x25 and a.size() >= 7:
			# A wall whose footprint is an L, not a rectangle: 207 uses across
			# the 28 levels and nothing here handled it until the switch table
			# at 0x80011b0c was read. tools/collision.py has the derivation.
			if _notch((int(a[6]) + rot) & 3, tx, tz, a3, a):
				var lo4 := int(a[4]) + base
				var hi4 := int(a[5]) + base
				if not (s3 < lo4):
					ceil = lo4
				elif hi4 < cur:
					cur = hi4
					if y > hi4:
						mask |= WALL_BIT
		elif (op == 0x17 or op == 0x18 or op == 0x19) and a.size() >= 1:
			# The three planes that do something to you when you are under
			# them. The game publishes each into its own slot and compares it
			# with the eye in plane_depth_check (0x80028d54); 0x18, the water,
			# also takes part in the mask when the caller sets the top bits of
			# its fifth argument (`flags`): 0x80000000 makes it the floor --
			# set, not lowered, and 0x10 no longer heard -- 0x40000000 the
			# ceiling (0x80033a30). A fire ball bursts on water so.
			var h := int(a[0]) + base
			surfaces[op] = h
			if op == 0x18:
				if flags & 0x80000000:
					cur = h
					if h < y:
						mask |= FLOOR_BIT
						locked = true
						asked[4] = true
				if flags & 0x40000000:
					ceil = h
					if not (h < s3):
						mask |= CEIL_BIT
		elif (op == 0x20 or op == 0x21 or op == 0x22) and a.size() >= 4:
			var f := (int(a[3]) + rot) & 3
			var op0 := int(a[0])
			var hit := _plane(f, tx, tz, op0, a3, t6)
			if op != 0x20:
				var other := _plane((f + 1) & 3, tx, tz, op0, a3, t6)
				hit = (hit or other) if op == 0x21 else (hit and other)
			if hit:
				var lo3 := int(a[1]) + base
				var hi3 := int(a[2]) + base
				if not (s3 < lo3):
					ceil = lo3
				elif hi3 < cur:
					cur = hi3
					if y > hi3:
						mask |= WALL_BIT

	out["mask"] = mask
	out["floor"] = cur
	out["ceil"] = ceil
	out["push"] = push
	out["push_angle"] = push_angle
	return out


# Handler 0x31, from 0x800338c4: within op0 + r .. op1 - r across the face.
# @orig game:0x800338c4 tile_collision+0x12b8  status:verified -- a label inside tile_collision, opcode 0x31; through its whole answer, 243 cells with it among tools/routines.py tile_answer_cases' 6000 of 6000
func _opening(f: int, tx: int, tz: int, a3: int, a: Array) -> bool:
	var u := tz if f == 0 else (tx if f == 1 else (CELL - tz if f == 2 else CELL - tx))
	return int(a[0]) + a3 <= u and u <= int(a[1]) - a3


# Handler 0x25, transcribed from 0x80032d3c. In the face's own frame -- `u`
# along it and `v` across, the same rotation the other lateral handlers use --
# the region is a quadrant with a bite out of its far corner:
#
#     u >= op0 - a3  and  v <= op3 + a3  and  not (u > op1 + a3 and v < op2 - a3)
#
# The code says it in exactly that shape: a pair of tests that only reject
# together, then two that reject on their own.
# @orig game:0x80032d3c tile_collision+0x730  status:verified -- a label inside tile_collision, opcode 0x25; as opcode 0x31, 678 cells
func _notch(f: int, tx: int, tz: int, a3: int, a: Array) -> bool:
	var u := tx if f == 0 else (CELL - tz if f == 1 else
		(CELL - tx if f == 2 else tz))
	var v := tz if f == 0 else (tx if f == 1 else
		(CELL - tz if f == 2 else CELL - tx))
	if int(a[1]) + a3 < u and v < int(a[2]) - a3:
		return false
	return not (u < int(a[0]) - a3 or int(a[3]) + a3 < v)


# -- the objects: what the player's 0x31 asks after the tiles ----------------
#
# collide_query (0x80033f38) goes on to the things in the level only where the
# cell under the query has an occupancy count, which load_object_placement
# gives every cell within an object's radius + 0x800. Then object_collide
# (0x80045ac8) walks the slots in order and answers with the first one hit, and
# the mask gains bit 0x20. The list is movement.solids' -- present objects whose
# type row gives them a shape -- as tools/gdcoll.py writes it.
const OBJECT_BIT := 0x20


# 0x80074380, the library's ratan2 over its 1025-entry table.
# @orig game:0x80074380 ratan2  status:verified -- 601 of 601 calls of the game's own (tools/routines.py)
func ratan2(y: int, x: int) -> int:
	var negx := x < 0
	var negy := y < 0
	x = absi(x)
	y = absi(y)
	if x == 0 and y == 0:
		return 0
	var v := 0
	if y < x:
		var t := y / (x >> 10) if (y & 0x7FE00000) != 0 else (y << 10) / x
		v = ratan_table[t]
	else:
		var t := x / (y >> 10) if (x & 0x7FE00000) != 0 else (x << 10) / y
		v = 0x400 - ratan_table[t]
	if negx:
		v = 0x800 - v
	return -v if negy else v


# 0x80016ec8 and the height test it shares with in_oriented_rect: a thing at
# py whose top is `top` above its feet against one at y whose top is `own`
# above; Y grows downward.
# @orig game:0x80016f28 in_range+0x60  status:verified -- the height overlap, skipped for y 0xffff; through in_range and in_oriented_rect, the game's own answers (tools/routines.py)
func _heights(py: int, y: int, top: int, own: int) -> bool:
	if y == 0xFFFF:
		return true
	if py < y:
		return not (py < y - own)
	return not (y < py - top)


# @orig game:0x80016ec8 in_range  status:verified -- 600 of 600 calls of the game's own, the skipped height among them (tools/routines.py)
func in_range(px: int, py: int, pz: int, x: int, y: int, z: int, r: int,
		top: int, own: int) -> int:
	var dx := px - x
	if dx < -r or dx > r:
		return -1
	var dz := pz - z
	if dz < -r or dz > r:
		return -1
	if not _heights(py, y, top, own):
		return -1
	var d := isqrt((dx >> 3) * (dx >> 3) + (dz >> 3) * (dz >> 3)) << 3
	return -1 if d > r else d


# 0x80016fb4: a box of the radius + own about the point, then the length to
# the target's middle (height / 2 up from its feet) through the game's root,
# less own -- 0 within own (0x80017090), FAR (0xff676981) beyond.
const FAR := -0x98967F
# @orig game:0x80016fb4 in_range_3d  status:verified -- 600 of 600 calls of the game's own (tools/routines.py); through effect_hurt_player, 118 strikes of bp26; through 0x8004ceac, tools/effects.py spell_hit_check against the game's own
func in_range_3d(p: Vector3i, radius: int, t: Vector3i, own: int, height: int) -> int:
	var r := radius + own
	var dx := t.x - p.x
	if dx < -r or r < dx:
		return FAR
	var dz := t.z - p.z
	if dz < -r or r < dz:
		return FAR
	var dy := t.y - p.y - (height >> 1)
	if dy < -r or r < dy:
		return FAR
	var ln := isqrt((dx >> 3) * (dx >> 3) + (dz >> 3) * (dz >> 3) + (dy >> 3) * (dy >> 3)) << 3
	if r < ln:
		return FAR
	return ln - own if own < ln else 0


# 0x80016d3c: the offset to polar and back out along the rectangle's own axes.
# @orig game:0x80016d3c in_oriented_rect  status:verified -- 600 of 600 calls of the game's own (tools/routines.py)
func in_oriented_rect(ang: int, px: int, py: int, pz: int, x: int, y: int,
		z: int, a: int, b: int, top: int, own: int) -> int:
	var ddx := (px - x) >> 3
	var ddz := (pz - z) >> 3
	var d := isqrt(ddx * ddx + ddz * ddz) << 3
	var rel := (vec_angle(x - px, z - pz) & 0xFFFF) - _s16(ang) + 0x400
	var lx := (game_cos(rel) * d) >> 12
	var lz := (game_sin(rel) * d) >> 12
	if lx < -a or lx > a or lz < -b or lz > b:
		return -1
	return d if _heights(py, y, top, own) else -1


# object_collide (0x80045ac8): the slot of the first object (x, y, z) runs
# into, at the asker's radius (`radius`) and height (`body`), or -1. It walks
# the object table as it stands -- the port's KFObjTable, which the loader,
# the arms and the levels' code keep -- skipping a type of 0xff, a +0 of 0
# and the object running (current_object, `me`: none outside
# object_interpreter, which leaves it 0); a circle of the type row's +4,
# times +0x38 / 128 when the row's +3 has 0x10, round its place, the
# record's +0xc the top (in_range); or, where that radius is 0 and the
# record's own +3 has 4, a rectangle of the row's +0xe by +0x10 turned by
# its yaw, +0x26 (in_oriented_rect, handed +0x24, reads the halfword after).
# With no table loaded, the build's list
# (collNN.json's `objects`, the first frame's), as before 2026-12-24 --
# when an object the levels' code hid, showed or moved since collided where
# the first frame had it.
# @orig game:0x80045ac8 object_collide  status:verified 1400/1400 -- tools/routines.py object_cases: the game's own over every level's table as its loader leaves it, records hidden, emptied and moved at random, the asker's radius and height and current_object strewn; the self-test this to it
func object_collide(x: int, y: int, z: int, me := -1) -> int:
	if KFObjTable.bytes.size() != KFObjTable.SIZE:
		for o in objects:
			if not objects_off.is_empty() and objects_off.has(int(o[0])):
				continue
			var hit := -1
			if int(o[1]) == 0:
				hit = in_range(o[5], o[6], o[7], x, y, z, int(o[2]) + radius, o[8], body)
			else:
				hit = in_oriented_rect(o[9], o[5], o[6], o[7], x, y, z,
					int(o[2]) + radius, int(o[3]) + radius, o[8], body)
			if hit != -1:
				return int(o[0])
		return -1
	for k in KFObjTable.COUNT:
		var t := KFObjTable.u16(k, 6)
		if t == 0xFF or KFObjTable.u8(k, 0) == 0 or k == me:
			continue
		var r := KFObjTable.type_u16(t, 4)
		if KFObjTable.type_u8(t, 3) & 0x10:
			r = (r * KFObjTable.u8(k, 0x38)) >> 7
		var hit := -1
		if r != 0:
			hit = in_range(KFObjTable.s32(k, 0x14), KFObjTable.s32(k, 0x18), KFObjTable.s32(k, 0x1C),
				x, y, z, r + radius, KFObjTable.u16(k, 0xC), body)
		elif KFObjTable.u8(k, 3) & 4:
			# handed the angles at +0x24, in_oriented_rect reads the yaw, +0x26
			hit = in_oriented_rect(KFObjTable.u16(k, 0x26), KFObjTable.s32(k, 0x14),
				KFObjTable.s32(k, 0x18), KFObjTable.s32(k, 0x1C), x, y, z,
				KFObjTable.type_u16(t, 0xE) + radius, KFObjTable.type_u16(t, 0x10) + radius,
				KFObjTable.u16(k, 0xC), body)
			rect = ratio if ratio != KEEP else rect
		else:
			continue
		if hit != -1:
			return k
	return -1


# What player_horizontal's rectangle slide reads of the object it ran into
# (0x8002e7c4..): whether it is a rectangle -- its own +3 has 4 -- and its
# yaw, +0x26; off the table as it stands, or the build's list with none.
# [rect, the yaw].
# @port helper -- an object's +3 & 4 and +0x26, the table's or the export's
func object_rect(k: int) -> Array:
	if KFObjTable.bytes.size() == KFObjTable.SIZE and k >= 0 and k < KFObjTable.COUNT:
		return [KFObjTable.u8(k, 3) & 4 != 0, KFObjTable.u16(k, 0x26)]
	for o in objects:
		if int(o[0]) == k:
			return [int(o[4]) & 4 != 0, int(o[9])]
	return [false, 0]


# A circle whose object's +0 or +0x38 the game has changed since the export
# (level 5's trees): object_collide skips a +0 of 0, and takes the radius, and
# the push-out with it, as the row's +4 by +0x38 / 128.
# @port helper -- the export's list kept up with the record, as object_collide reads it each time
func object_moved(slot: int, on: bool, r: int) -> void:
	if on:
		objects_off.erase(slot)
	else:
		objects_off[slot] = true
	for o in objects:
		if int(o[0]) == slot:
			o[2] = r
			o[10] = r
			return


# Whether grid_mark(px, pz, r, 1) (0x80033c4c) raises the count of the cell
# (cx, cz): every cell from (p - r - 0x800) >> 11 to (p + r + 0x800) >> 11 on
# both axes. The port keeps the objects' marks alone (occ) and works the
# creatures' and the player's out from where they stand. collide_query asks
# after things only where a cell's count is not 0.
# @port helper -- grid_mark's cells for one thing (objplace.gd grid_mark lays them, held to the game's own)
static func marks(px: int, pz: int, r: int, cx: int, cz: int) -> bool:
	r += 0x800
	return cx >= (px - r) >> 11 and cx <= (px + r) >> 11 and cz >= (pz - r) >> 11 and cz <= (pz + r) >> 11


# A thing put from one place to another by something that leaves grid_mark
# alone: the mark of the first stays, and the thing's own tick takes one off
# about the second.
# @port helper -- the two marks into `drift`, when they are not the same cells
func moved(x: int, z: int, tx: int, tz: int, r := PLAYER_MARK) -> void:
	r += 0x800
	if (x - r) >> 11 != (tx - r) >> 11 or (x + r) >> 11 != (tx + r) >> 11 \
			or (z - r) >> 11 != (tz - r) >> 11 or (z + r) >> 11 != (tz + r) >> 11:
		lay(x, z, r, 1)
		lay(tx, tz, r, -1)


# @port helper -- n onto `drift` over the cells within r of (x, z)
func lay(x: int, z: int, r: int, n: int) -> void:
	if drift.is_empty():
		drift.resize(W * W)
	for cz in range(maxi((z - r) >> 11, 0), mini((z + r) >> 11, W - 1) + 1):
		for cx in range(maxi((x - r) >> 11, 0), mini((x + r) >> 11, W - 1) + 1):
			drift[cz * W + cx] += n


# A cell's count as collide_query tests it, six bits of the byte: the objects'
# marks, `standing` those of what stands about, and what the warps left.
# @port helper -- the level grid's +2 >> 2, summed
func count(cx: int, cz: int, standing: int) -> int:
	var n := standing + (0 if occ.is_empty() else occ[cz * W + cx])
	if not drift.is_empty():
		n += drift[cz * W + cx]
	return n & 0x3F


# collide_query with the player's 0x31, the objects included: the tile answer
# with "object" the slot hit or -1.
# @orig game:0x80033f38 collide_query  status:verified -- the tiles and the objects (0x21), in player_move_cases' steps and heights (tools/routines.py, 960 of 960); the creatures (0x10) are player.gd _query31's
func query_all(x: int, y: int, z: int) -> Dictionary:
	rect = KEEP
	var q := query(x, y, z)
	q["object"] = -1
	var cx := x >> 11
	var cz := z >> 11
	if cx < 0 or cx >= W or cz < 0 or cz >= W or occ.is_empty():
		return q
	if count(cx, cz, int(others.call(cx, cz)) if others.is_valid() else 0) == 0:
		return q
	var k := object_collide(x, y, z)
	if k != -1:
		q["mask"] = int(q["mask"]) | OBJECT_BIT
		q["object"] = k
	return q


# collide_query's flag 2 on the answer of query(): the layer it looked at
# ("at", what 0x801e6468 holds) is fenced -- a wall, with the surface written
# over as 0xfffe7960.
# @orig game:0x80033f94 collide_query+0x5c  status:verified -- a label inside collide_query; 5006 of 5006 logged creature positions stand clear of a fence, tools/ai.py
func fenced(q: Dictionary) -> bool:
	var at := int(q["at"])
	if at < 0 or fence.is_empty():
		return false
	return (fence[at / 6] & (1 if at % 6 == 0 else 2)) != 0


const FENCED_SURFACE := -100000


# @port helper -- the lateral bits of query()'s mask; nothing calls it now
func blocked(x: int, y: int, z: int) -> bool:
	return (query(x, y, z)["mask"] & BLOCKING) != 0


# collide_at_cell (0x80033b8c): the cell's upper layer for 2 (the offset 5,
# here 3), else its lower, the height -128 times that layer's byte -- which
# it leaves in collision_scratch, `scratch` here, for actor_stand_at_home to
# read back -- and tile_collision there at the radius `r` and the height `h`
# it is handed (the query's own, the player's, when not): the surface it
# leaves.
# @orig game:0x80033b8c collide_at_cell  status:verified -- through actor_table_build's cases on all 28 levels and strewn (tools/against.py), the radius and the height each creature's kind gives
func at_cell(sel: int, x: int, z: int, r := -1, h := -1) -> int:
	var cx := x >> 11
	var cz := z >> 11
	if cx < 0 or cx >= W or cz < 0 or cz >= W:
		return NO_SURFACE
	var lay := 3 if sel & 0xFF == 2 else 0
	var base := -128 * cells[(cz * W + cx) * 6 + lay + 2]
	scratch = base
	var was := [radius, body, flags]
	if r >= 0:
		radius = r
	if h >= 0:
		body = h
		flags = 0
	var got := int(query(x, base, z, 0x7FFFFFFF, lay)["floor"])
	radius = int(was[0])
	body = int(was[1])
	flags = int(was[2])
	return got


# 0x80033b10: the nearest surface alone, the way player_vertical asks for it.
# @orig game:0x80033b10 collide_surface  status:verified -- the same query as surface_of's at the player's radius and height, which its cases ask among others (tools/routines.py surface_cases); the self-test
func surface(x: int, y: int, z: int) -> int:
	return int(query(x, y, z, y - 0x500)["floor"])


# collide_surface (0x80033b10) as the falling things ask it: with the radius
# and the height they hand it -- their type's +4 and +8 -- where surface()
# takes the player's; and the layer it took, as the arms read it after
# (collision_layer_offset not 0: the upper, 2; else 1). [floor, layer].
# @orig game:0x80033b10 collide_surface  status:verified -- the radius and the height as given; the layer out of the cell it read: tools/routines.py surface_cases, 600 of 600 calls of the game's own over level 0's collision as the snapshot holds it -- places strewn over the grid, heights about either layer's floor, strewn radii and heights -- the surface and the layer (level 0's cells keep their height in the second layer alone, so the layer is 2 throughout; select_cell_layer's own cases strew both); the self-test over the port's level 0
func surface_of(x: int, y: int, z: int, r: int, h: int) -> Array:
	var was := [radius, body]
	radius = r
	body = h
	var q := query(x, y, z, y - 0x500)
	radius = int(was[0])
	body = int(was[1])
	return [int(q["floor"]), 2 if int(q["at"]) >= 0 and int(q["at"]) % 6 == 3 else 1]
