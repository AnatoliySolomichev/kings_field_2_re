class_name KFBarrels
# What a barrel, a crate, an urn, a body, a skeleton or a grave gives: every
# level's entry 0 (level_hooks + 0), which object_interact calls last, every
# time USE is pressed, once its own walk of what find_object offers is over.
#
#   each object offered: use_answer 1; then by its type row's +0 --
#     9 or 0x15, its +0x3c not 0:
#       +0x3a names a slot whose type is not 0xff -- what it holds: that
#           object's +0x38 0xff and its +0 the container's +0x40 (2 on every
#           one), object_give -- the flight, the spin, USE to take -- and then
#           its +0 and +0x38 0 again; taken, the container's +0x3a 0xffff
#       else: its +0x3f 0 says nothing; under 0x23 it is announced; then
#           the banner of the container's type by the level's table
#     0xa6 on level 2 -- the lake's switch: at rest, the position one on,
#         round by six, and state 1 (godot/lake.gd runs it from there)
#   and on with the slot after, to the end.
#
# Level 9's first: with story flag 0x36 clear and the moonlight sword carried
# or the player's level 50 or more, the flag 1 and key_test_all(0xf1) -- every
# "Sealed" lifted.
#
# Twelve bodies of this over 28 levels, which differ in the banners: every one
# says "Empty" (0x1a) for 0xd4, 0xd5 and 0xf7, "Dead" (0x1e) for 0xb7,
# "Broken" (0xe) for 0xf5, "Skeleton" (0x22) for 0xba and "Tombstone" (8) for
# 0xbe..0xc5, and eleven levels' own say more for their own types (MORE).
#
# Written as it is there, over the game's own addresses: `m` is KFLevelIn's
# {"mem", "calls"}, which godot/loot.gd fills from the port's fields and puts
# back. object_give runs frames of its own, so the walk stops at a thing to
# give (walk) and goes on after it (given); entry0 runs the whole for the
# self-test. tools/barrels.py is the same in Python, held to every level's own
# entry 0 out of its overlay; the self-test holds this to it.
#
# @exe game

const TYPES := 0x8018FB3C          # object_type_table: 24 bytes a type, its class at +0
const USE_ANSWER := 0x801BA984
const USE_UP := 0x1F4              # object_interact's point: the player's, 0x1f4 down
const ADD := 0x320
const OWN := 0x9C4
const TOL := 0x200
const SWITCH_CLASS := 0xA6
const POSITIONS := 6
const SAYS_OWN := 0x23
const NOTHING := 0xFFFF
const GONE := 0xFF
const SEALS_FLAG := 0x36
const SWORD := 0x7D
const SEALS_LEVEL := 0x32
const SEALED := 0xF1

const TOMBSTONE := 0x08
const BROKEN := 0x0E
const EMPTY := 0x1A
const DEAD := 0x1E
const DEAD_BODY := 0x1F
const SOLDIER := 0x20
const SKELETON_B := 0x21
const SKELETON := 0x22

const COMMON := {0xD4: EMPTY, 0xD5: EMPTY, 0xF7: EMPTY, 0xB7: DEAD, 0xF5: BROKEN, 0xBA: SKELETON,
	0xBE: TOMBSTONE, 0xBF: TOMBSTONE, 0xC0: TOMBSTONE, 0xC1: TOMBSTONE, 0xC2: TOMBSTONE,
	0xC3: TOMBSTONE, 0xC4: TOMBSTONE, 0xC5: TOMBSTONE}
const MORE := {
	1: {0x134: EMPTY},
	4: {0x12D: DEAD_BODY, 0x12E: SOLDIER, 0x12F: SKELETON, 0x130: SKELETON, 0x131: SKELETON_B},
	6: {0x133: EMPTY},
	9: {0x138: SKELETON_B, 0x139: SKELETON_B, 0x13A: SKELETON_B},
	11: {0x12D: SKELETON, 0x12E: SKELETON, 0x12F: SKELETON_B},
	12: {0x132: DEAD_BODY, 0x133: SOLDIER},
	14: {0x12E: SKELETON_B, 0x12F: SKELETON_B, 0x130: SKELETON_B},
	22: {0x141: DEAD_BODY, 0x142: SOLDIER, 0x13C: SKELETON_B, 0x13D: SKELETON_B, 0x13E: SKELETON_B},
	23: {0x145: DEAD_BODY, 0x146: SOLDIER, 0x142: SKELETON, 0x143: SKELETON, 0x144: SKELETON},
	24: {0x13F: DEAD_BODY, 0x140: SOLDIER},
}


# The banner level `lv`'s table gives a container of type `t`, or -1.
# @port helper -- the body's chain of type tests as a table
static func says(lv: int, t: int) -> int:
	var more: Dictionary = MORE.get(lv, {})
	if more.has(t):
		return int(more[t])
	return int(COMMON.get(t, -1))


# find_object (0x80045c7c) over the bytes: from `start`, the first object
# whose type is not 0xff within ADD past its type's reach, OWN the point's
# height, and but for type 0x95 within TOL of `facing`; a door asked from
# before or behind it along its own yaw, its record's +0xc its top. KFUseItem's
# test, on the records rather than on the port's rows.
# @orig game:0x80045c7c find_object  status:verified -- tools/barrels.py's, held to the game's own through every level's entry 0 (2000 of 2000 runs) as tools/useitem.py's through use_item; the self-test this to it
static func find_object(m: Dictionary, start: int, pt: Array, facing: int, c: KFCollision, deep := 0x48) -> int:
	for k in range(maxi(start, 0), KFLevelIn.COUNT):
		var r := KFLevelIn.O(k)
		var t := KFLevelIn.rd(m, r + 6, 2)
		if t == GONE:
			continue
		var row := TYPES + 24 * t
		var cls := KFLevelIn.rd(m, row)
		var door := cls == 0x1B or cls == 0 or cls == 1
		var x := int(pt[0])
		var z := int(pt[2])
		var top := 0
		if door:
			var off := 0x700 if cls == 0x1B else (-0x700 if cls == 0 else -0x400)
			var yaw := KFWeapon.s16(KFLevelIn.rd(m, r + 0x26, 2))
			x += (c.game_cos(yaw) * off) >> 12
			z += (c.game_sin(yaw) * off) >> 12
			top = KFLevelIn.rd(m, r + 0xC, 2)
		else:
			top = KFLevelIn.rd(m, row + 8, 2)
		var ox := _s32(KFLevelIn.rd(m, r + 0x14, 4))
		var oy := _s32(KFLevelIn.rd(m, r + 0x18, 4))
		var oz := _s32(KFLevelIn.rd(m, r + 0x1C, 4))
		if c.in_range(ox, oy, oz, x, int(pt[1]), z, KFLevelIn.rd(m, row + 6, 2) + ADD, top, OWN) < 0:
			continue
		if not door and t == 0x95:
			return k
		var ang := KFWeapon.s16(c.vec_angle(_s32(ox - x), _s32(oz - z)))
		c.arctan_leaves(deep)            # on the stack, under a level's own entry 0
		var d := (facing - ang) & 0xFFF
		if d <= TOL or d >= 0x1000 - TOL:
			return k
	return -1


# Level 9's entry 0, before its walk: the seals, once.
# @orig game:0x8005ea18 object_interact+0x748  status:verified -- level 9's entry 0's head (0x801e847c): story flag 0x36, has_item(0x7d), the player's level and key_test_all(0xf1); tools/barrels.py, which the overlay's own holds (2000 of 2000 runs over every level, the seals lifted in 37), the self-test this to it
static func head(lv: int, m: Dictionary) -> void:
	if lv != 9 or KFLevelIn.f(m, SEALS_FLAG) != 0:
		return
	if KFLevelIn.has_item(m, SWORD) > 0 or KFLevelIn.rd(m, KFLevelIn.PLAYER_LEVEL) >= SEALS_LEVEL:
		KFLevelIn.wr(m, KFLevelIn.F(SEALS_FLAG), 1)
		KFLevelIn.key_test_all(m, SEALED)


# The walk from slot `start`: each object find_object offers answered, to the
# end (-1) or to the first container with a thing in it, whose slot comes
# back -- the thing's +0x38 0xff and +0 the container's +0x40, and ["give",
# its slot, its +0, its +0x38] logged -- for object_give to run and given to
# finish.
# @orig game:0x8005ea18 object_interact+0x748  status:verified -- the call of the level's entry 0 (level_hooks + 0) last thing in USE's handler; every level's own out of its overlay -- twelve bodies, level 0's (0x801e83b0) on seventeen -- written out here as tools/barrels.py, which the overlays' own code holds (2000 of 2000 runs, the calls in order and all of RAM but the stack, every line of the twelve tables said), the self-test this to it
static func walk(lv: int, m: Dictionary, start: int, pt: Array, facing: int, c: KFCollision) -> int:
	var k := start
	while true:
		k = find_object(m, k, pt, facing, c, 0x40 if lv == 2 else 0x48)      # level 2's keeps 8 bytes more
		if k < 0:
			return -1
		var r := KFLevelIn.O(k)
		KFLevelIn.wr(m, USE_ANSWER, 1, 4)
		var cls := KFLevelIn.rd(m, TYPES + 24 * KFLevelIn.rd(m, r + 6, 2))
		if cls == 9 or cls == 0x15:
			if KFLevelIn.rd(m, r + 0x3C) != 0:
				var inner := KFLevelIn.rd(m, r + 0x3A, 2)
				if inner != NOTHING and KFLevelIn.rd(m, KFLevelIn.O(inner, 6), 2) != GONE:
					KFLevelIn.wr(m, KFLevelIn.O(inner, 0x38), 0xFF)
					KFLevelIn.wr(m, KFLevelIn.O(inner), KFLevelIn.rd(m, r + 0x40))
					(m["calls"] as Array).append(["give", inner, KFLevelIn.rd(m, KFLevelIn.O(inner)),
						KFLevelIn.rd(m, KFLevelIn.O(inner, 0x38))])
					return k
				var a := KFLevelIn.rd(m, r + 0x3F)
				if a != 0:
					if a < SAYS_OWN:
						(m["calls"] as Array).append(["announce", a])
					var b := says(lv, KFLevelIn.rd(m, r + 6, 2))
					if b >= 0:
						(m["calls"] as Array).append(["announce", b])
		elif lv == 2 and cls == SWITCH_CLASS:
			if KFLevelIn.rd(m, r + 8, 2) == 0:
				KFLevelIn.wr(m, r + 8, 1, 2)
				KFLevelIn.wr(m, r + 0x38, (KFLevelIn.rd(m, r + 0x38) + 1) % POSITIONS)
		k += 1
	return -1


# After object_give: what container `k` held hidden again (+0 and +0x38 0),
# and the container empty (+0x3a 0xffff) if it was taken.
# @orig game:0x8005ea18 object_interact+0x748  status:verified -- entry 0's end of a give (0x801e856c on level 0's body); tools/barrels.py, the self-test this to it
static func given(m: Dictionary, k: int) -> void:
	var r := KFLevelIn.O(k)
	var inner := KFLevelIn.rd(m, r + 0x3A, 2)
	KFLevelIn.wr(m, KFLevelIn.O(inner), 0)
	KFLevelIn.wr(m, KFLevelIn.O(inner, 0x38), 0)
	if KFLevelIn.rd(m, KFLevelIn.O(inner, 6), 2) == GONE:
		KFLevelIn.wr(m, r + 0x3A, NOTHING, 2)


# Level `lv`'s entry 0 whole, a give taken when the next of `gives` is not 0
# (the thing's type 0xff), as the check stands object_give in.
# @port check -- the walk and the gives run through, for the self-test
static func entry0(lv: int, m: Dictionary, pt: Array, facing: int, c: KFCollision, gives: Array) -> void:
	head(lv, m)
	var k := 0
	var g := 0
	while true:
		k = walk(lv, m, k, pt, facing, c)
		if k < 0:
			return
		var inner := KFLevelIn.rd(m, KFLevelIn.O(k, 0x3A), 2)
		if g < gives.size() and int(gives[g]) != 0:
			KFLevelIn.wr(m, KFLevelIn.O(inner, 6), GONE, 2)
		g += 1
		given(m, k)
		k += 1


# @port helper -- a word as signed
static func _s32(v: int) -> int:
	v &= 0xFFFFFFFF
	return v - 0x100000000 if v & 0x80000000 else v
