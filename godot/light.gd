class_name KFLight
extends RefCounted
# The light a model is drawn with: draw_model_plain's own (0x8003e584 ..
# 0x8003ec74), tools/lighting.py model_light line for line, which the game's
# own draw_model_plain holds register for register over every snapshot.
#
# The class is the cell's the model stands in -- its byte +4 on floor 1, +9
# else (coll.light) -- and a second class (a creature's +0x14, 0xff none)
# taken +0x16 / 4096 of the way: the colour matrix blended (sub_800171b0)
# unless the second's is -1, the second's light matrix unless its is -1,
# the fog's near and far and the background blended (fixed_madd) unless the
# second's are 0xffff and 0xff. The light matrix is turned by the model's
# own (matrix_from_angles) -- so the light stays where the world has it as
# the model turns -- and godot/scroll.gd's shader lights each face of it by
# its normal, as the GTE does (tools/level3d.py shade).
#
# @exe game

const REC := 108
const NONE := 0xFF


# @port helper -- a halfword's sign
static func s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v >= 0x8000 else v


# @port helper -- nine signed halfwords of a record
static func _hw(look: PackedByteArray, cls: int, off: int, n: int) -> Array:
	var out := []
	for i in n:
		var o := REC * cls + off + 2 * i
		out.append(s16(int(look[o]) | (int(look[o + 1]) << 8)))
	return out


# @port helper -- an unsigned halfword of a record
static func _u16(look: PackedByteArray, cls: int, off: int) -> int:
	var o := REC * cls + off
	return int(look[o]) | (int(look[o + 1]) << 8)


# The class a model at (x, z) is drawn with: its cell's byte +4 on floor 1,
# +9 on any other, & 0x3f; 0 off the grid.
# @orig game:0x8003e584 draw_model_plain+0x238  status:verified -- through tools/lighting.py cell_class, which the game's own holds (light_check)
static func cell_class(c: KFCollision, x: int, z: int, floor_bits: int) -> int:
	var cx := x >> 11
	var cz := z >> 11
	if cx < 0 or cz < 0 or cx >= 80 or cz >= 80 or c.light.is_empty():
		return 0
	return int(c.light[2 * (cz * 80 + cx) + (0 if floor_bits == 1 else 1)])


# fixed_madd (0x80017158): a + ((b - a) * t >> 12).
# @port helper -- KFCreatureAI.lerp_fixed's arithmetic, which tools/routines.py holds to the game's own
static func madd(a: int, b: int, t: int) -> int:
	return a + (((b - a) * t) >> 12)


# What render_walk's object loop (0x80041360..0x800414a4) draws an object
# with, past its cell's class `cls` (cell_class over its place and its +0):
# a type whose +3 has 0x40 -- a tree -- by draw_model_plain with no turn; one
# with 8 by draw_model_lit, whose first class is always record 0; any other
# by draw_model_plain, by its cell's class -- the light matrix turned by
# matrix_from_angles(+0x24, +0x26 + 0x800, +0x28), its second class +5 and
# how far +0x10 (signed). ["plain" or "lit", model_light's answer].
# @orig game:0x80041360 render_walk+0x87c  status:verified -- tools/lighting.py object_light, which the game's own object loop and the draw it calls hold (object_check, 1757 of 1757 draws); the self-test this to it past the cell
static func object_light(look: PackedByteArray, c: KFCollision, cls: int, flags3: int, tint: int,
		fade: int, angles: Array) -> Array:
	if flags3 & 0x40:
		return ["plain", model_light(look, cls, tint, fade, [0x1000, 0, 0, 0, 0x1000, 0, 0, 0, 0x1000])]
	var rot := matrix_from_angles(c, int(angles[0]) & 0xFFFF, (int(angles[1]) + 0x800) & 0xFFFF,
		int(angles[2]) & 0xFFFF)
	if flags3 & 8:
		return ["lit", model_light(look, 0, tint, fade, rot)]
	return ["plain", model_light(look, cls, tint, fade, rot)]


# The light draw_model_lit's faces are lit by: the near and far it hands
# fog_range_set go unused, for its vertex loop leaves every corner's cue 0
# (0x8003ffa0) where draw_model_plain's works it out of the depth and the two
# (0x8003efd4), and its walker blends by their mean. Level 4's castle, a hundred and eighty
# metres off, stands in full light. A near of 0x7d00 is no cue (scroll.gd).
# @orig game:0x8003ff6c draw_model_lit+0xc68  status:transcribed -- the corners' cue, zero whatever their depth
static func unfogged(l: Array) -> Array:
	return [l[0], l[1], l[2], [0x7D00, 0x7D00]]


# model_light's answer into meshes' instance parameters, which scroll.gd's
# shader lights each face by off the model's raw normal: a creature's
# (actors.gd) or an object's (walk.gd), worked out at the draw.
# @port engine -- a light into the world shader's instance parameters
static func apply(meshes: Array, l: Array) -> void:
	var lm: Array = l[0]
	var cm: Array = l[1]
	for m in meshes:
		var mi := m as GeometryInstance3D
		if mi == null:
			continue
		mi.set_instance_shader_parameter("live", true)
		mi.set_instance_shader_parameter("lm0", Vector3(lm[0], lm[1], lm[2]))
		mi.set_instance_shader_parameter("lm1", Vector3(lm[3], lm[4], lm[5]))
		mi.set_instance_shader_parameter("lm2", Vector3(lm[6], lm[7], lm[8]))
		mi.set_instance_shader_parameter("cm0", Vector3(cm[0], cm[1], cm[2]))
		mi.set_instance_shader_parameter("cm1", Vector3(cm[3], cm[4], cm[5]))
		mi.set_instance_shader_parameter("cm2", Vector3(cm[6], cm[7], cm[8]))
		mi.set_instance_shader_parameter("bkl", Vector3(l[2][0], l[2][1], l[2][2]))
		mi.set_instance_shader_parameter("fogl", Vector2(l[3][0], l[3][1]))


# Nine halfwords, each a + ((b - a) * t >> 12), as halfwords.
# @orig game:0x800171b0 sub_800171b0  status:verified -- through model_light, which the game's own draw_model_plain holds
static func blend(a: Array, b: Array, t: int) -> Array:
	var out := []
	for i in a.size():
		out.append(s16(int(a[i]) + (((s16(int(b[i])) - s16(int(a[i]))) * t) >> 12)))
	return out


# Ry(ay) . Rx(ax) . Rz(az), each product >> 12, as the game's integers.
# @orig game:0x800166f4 matrix_from_angles  status:verified -- tools/routines.py, the game's own over random angles and the quarter turns, exactly; the self-test this to it
static func matrix_from_angles(c: KFCollision, ax: int, ay: int, az: int) -> Array:
	var m := KFWeapon._mul(Array(c.rot_matrix_x(ax)), Array(c.rot_matrix_z(az)))
	return KFWeapon._mul(Array(c.rot_matrix_y(ay)), m)


# [the light matrix turned by `rot`, the colour matrix, the background *16,
# [near, far]] -- each matrix nine halfwords.
# @orig game:0x8003e690 draw_model_plain+0x344  status:verified -- tools/lighting.py model_light, which the game's own holds over every snapshot (light_check); the self-test this to it
static func model_light(look: PackedByteArray, cls: int, tint: int, fade: int, rot: Array) -> Array:
	var t := s16(fade)
	var lcm := _hw(look, cls, 0x50, 9)
	var llm := _hw(look, cls, 0, 9)
	var near := _u16(look, cls, 0x68)
	var far := _u16(look, cls, 0x6A)
	var bk := [int(look[REC * cls + 0x64]), int(look[REC * cls + 0x65]), int(look[REC * cls + 0x66])]
	if tint != NONE:
		if int(_hw(look, tint, 0x50, 1)[0]) != -1:
			lcm = blend(lcm, _hw(look, tint, 0x50, 9), t)
		if int(_hw(look, tint, 0, 1)[0]) != -1:
			llm = _hw(look, tint, 0, 9)
		var n2 := _u16(look, tint, 0x68)
		var f2 := _u16(look, tint, 0x6A)
		if n2 != 0xFFFF and f2 != 0xFFFF:
			near = madd(near, n2, t)
			far = madd(far, f2, t)
		if int(look[REC * tint + 0x64]) != 0xFF:
			for i in 3:
				bk[i] = madd(int(bk[i]), int(look[REC * tint + 0x64 + i]), t)
	var lm := []
	lm.resize(9)
	for col in 3:
		for r in 3:
			var v := (int(llm[3 * r]) * int(rot[col]) + int(llm[3 * r + 1]) * int(rot[3 + col])
				+ int(llm[3 * r + 2]) * int(rot[6 + col])) >> 12
			lm[3 * r + col] = clampi(v, -0x8000, 0x7FFF)
	var bk16 := [(int(bk[0]) << 4) & 0xFFFFFFFF, (int(bk[1]) << 4) & 0xFFFFFFFF,
		(int(bk[2]) << 4) & 0xFFFFFFFF]
	return [lm, lcm, bk16, [near & 0xFFFF, far & 0xFFFF]]


# Which walker draw_model_plain draws a model by, by its draw flags (a
# creature's +0x13): bit 0x40 the near one, else bit 4 every primitive
# semi-transparent at the GPU's rate flags & 3 -- 0 half and half, 1 added,
# 2 taken away, 3 a quarter added -- else the plain one. The rate, or -1
# for an opaque draw; the near walker's clearing by a full primitive buffer
# is the GPU's, which the port has not.
# @orig game:0x8003eec4 draw_model_plain+0xb78  status:verified -- tools/lighting.py walker, which the game's own fork holds (light_check, every snapshot)
static func semi_rate(flags: int) -> int:
	if flags & 0x40:
		return -1
	if flags & 4:
		return flags & 3
	return -1

