class_name KFInteract
# object_interact's walk (0x8005e2d0) over the game's bytes -- the object
# table and the type rows as loot.gd _bytes hands them over, or as a case of
# tools/against.py has them: every object find_object offers from a slot on,
# in slot order, answered by its type's class (FORMATS.md, "What USE
# answers").
#
#   0, 1, 2, 0x1b   a door or a gate at state 0, by its lock (.L18, use_answer)
#   3, 4, 5         a lift at state 0: lock 0xff state 1, else "Locked" (.L17)
#   6, 8            a lid facing the player within 0x155, then the lock (.L26, .L27)
#   7, 0x17         the lock (.L28): 0xff to 0xfe, an opened one's "Empty", the banners
#   0x0d, 0x14      a page, while +0x3e is not 0 and faced unless +0x3d says not (.L38)
#   0x0e            the save point, no level change going on (.L44)
#   0x12, 0x16      a fountain (.L40, .L41: KFFountains.arm)
#   0x40            a thing given (.L13, object_give)
#   0x51, 0x52      a trap at state 0 with lock 0xff: state 1 (.L24)
#   0x53            a lever at state 0, +0x3e not 0, +0x3d 0xff: state 1 (.L14)
#   0x57            at state 0: state 1 (.L15)
#   0xa5, 0xff      "Broken Shovel" for type 0xf8, "Broken Sword" for 0xf9 (.L11)
#
# What only writes a byte or raises a banner is done here; what has frames of
# its own in the port -- a thing given, a page read, the save screen, a
# fountain's light -- is handed back for the caller to act out, the walk going
# on after it from the slot after (loot.gd _interact; check_walk for a case).
#
# @exe game

const DOORS := [0, 1, 2, 0x1B]
const LIFTS := [3, 4, 5]
const LEVEL_CHANGE_BUSY := 0x8018FAD4
const CURRENT_LEVEL_BLOCK := 0x8018FAD8
const WALKED := 0x801B594C          # what block_zero clears before the save: the walked cells
const WALKED_SIZE := 0xC8
const GONE := 0xFF
const FREE := 0xFF
const OPENED := 0xFE
const NOTHING := 0xFFFF
const SEALED := 5                   # announce's codes
const LOCKED := 6
const DOESNT_OPEN := 0xF
const SPELL_CAST := 0x17
const EMPTY := 0x1A
const SAYS_SWORD := 0x1C            # "Broken Sword"
const SAYS_SHOVEL := 0x1D           # "Broken Shovel"
const BROKEN_SHOVEL := 0xF8         # class 0xff: levels 3 and 5
const BROKEN_SWORD := 0xF9          # class 0xff: levels 1, 4, 6, 12, 19, 22 and 23
const FACED := 0x155                # a lid's and a page's facing test
const PAGES := 0x96                 # ITEM.T: a page's entry, 0x96 + its +0x38


# The walk from slot `from`, every arm on the way that writes bytes or says
# a banner done over `m`: [slot, "give"], [slot, "read", the ITEM.T entry],
# [slot, "save"] or [slot, "fountain"] at the first that has frames of its
# own in the port, or [-1, "end"] when find_object offers no more -- then the
# level's own entry 0 runs (.L46). use_answer is 1 for every object offered.
# @orig game:0x8005e3c8 object_interact+0xf8  status:verified -- the walk from .L3 and every class's arm, the calls made and the bytes written, against the game's own over every level's table (tools/against.py object_interact, 840 of 840 over all 28 levels), the arms with frames stood in for
static func next_arm(m: Dictionary, from: int, pt: Array, facing: int, c: KFCollision) -> Array:
	var k := from
	while true:
		k = KFBarrels.find_object(m, k, pt, facing, c)
		if k < 0:
			return [-1, "end"]
		KFLevelIn.wr(m, KFBarrels.USE_ANSWER, 1, 4)
		var r := KFLevelIn.O(k)
		var t := KFLevelIn.rd(m, r + 6, 2)
		var cls := KFLevelIn.rd(m, KFBarrels.TYPES + 24 * t)
		if cls in DOORS:
			if KFLevelIn.rd(m, r + 8, 2) == 0:
				var said := use_answer(KFLevelIn.rd(m, r + 0x38), t)
				if said == 0:
					KFLevelIn.wr(m, r + 8, 1, 2)
				else:
					_say(m, said)
		elif cls in LIFTS:
			if KFLevelIn.rd(m, r + 8, 2) == 0:
				if KFLevelIn.rd(m, r + 0x38) == FREE:
					KFLevelIn.wr(m, r + 8, 1, 2)
				else:
					_say(m, LOCKED)
		elif cls == 6 or cls == 8:
			if _faced(m, r, facing):
				lock(m, r)
		elif cls == 7 or cls == 0x17:
			lock(m, r)
		elif cls == 0x0D or cls == 0x14:
			if KFLevelIn.rd(m, r + 0x3E) != 0 and (KFLevelIn.rd(m, r + 0x3D) != 0 or _faced(m, r, facing)):
				return [k, "read", (KFLevelIn.rd(m, r + 0x38, 2) + PAGES) & 0xFFFF]
		elif cls == 0x0E:
			if KFWeapon.s16(KFLevelIn.rd(m, LEVEL_CHANGE_BUSY, 2)) != 1:
				return [k, "save"]
		elif cls == 0x12 or cls == 0x16:
			return [k, "fountain"]
		elif cls == 0x40:
			return [k, "give"]
		elif cls == 0x51 or cls == 0x52:
			if KFLevelIn.rd(m, r + 8, 2) == 0 and KFLevelIn.rd(m, r + 0x38) == FREE:
				KFLevelIn.wr(m, r + 8, 1, 2)
		elif cls == 0x53:
			if KFLevelIn.rd(m, r + 0x3E) != 0 and KFLevelIn.rd(m, r + 8, 2) == 0 \
					and KFLevelIn.rd(m, r + 0x3D) == FREE:
				KFLevelIn.wr(m, r + 8, 1, 2)
		elif cls == 0x57:
			if KFLevelIn.rd(m, r + 8, 2) == 0:
				KFLevelIn.wr(m, r + 8, 1, 2)
		elif cls == 0xA5 or cls == 0xFF:
			if t == BROKEN_SHOVEL:
				_say(m, SAYS_SHOVEL)
			elif t == BROKEN_SWORD:
				_say(m, SAYS_SWORD)
		k += 1
	return [-1, "end"]


# What USE on a door or a gate (classes 0..2, 0x1b) standing still does by
# its lock: 0 it opens, else the announce's code -- 0xff opens, 0xfd and 0xfe
# too but for type 0xae, 0xf1 and 0x98 "Sealed", 0x96 and 0xf0 "Spell is
# Cast", 0x9a and 0xf2 "Doesn't Open", the rest "Locked".
# @orig game:0x8005e600 object_interact+0x330  status:verified -- .L18 to .L23, through next_arm's cases (tools/against.py object_interact)
static func use_answer(lk: int, type: int) -> int:
	match lk:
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


# The lock (+0x38) of a chest, a lid or a seal, to USE: 0xf1 "Sealed", 0xf0
# "Spell is Cast", 0xfe -- opened -- "Empty" when it holds nothing (+0x3a
# 0xffff) or what it holds is gone, 0xff becomes 0xfe (the arm's signal to
# open), anything else "Locked".
# @orig game:0x8005e704 object_interact+0x434  status:verified -- .L28 to .L36, through next_arm's cases (tools/against.py object_interact)
static func lock(m: Dictionary, r: int) -> void:
	var lk := KFLevelIn.rd(m, r + 0x38)
	if lk == 0xF1:
		_say(m, SEALED)
	elif lk == 0xF0:
		_say(m, SPELL_CAST)
	elif lk == OPENED:
		var inside := KFLevelIn.rd(m, r + 0x3A, 2)
		if inside == NOTHING or KFLevelIn.rd(m, KFLevelIn.O(inside, 6), 2) == GONE:
			_say(m, EMPTY)
	elif lk == FREE:
		KFLevelIn.wr(m, r + 0x38, OPENED)
	else:
		_say(m, LOCKED)


# facing_test(facing, the record's yaw + 0x800, 0x155): it faces the player.
# @orig game:0x8005e6e4 object_interact+0x414  status:verified -- .L27's test, and .L38's, through next_arm's cases (tools/against.py object_interact)
static func _faced(m: Dictionary, r: int, facing: int) -> bool:
	return KFCreatureAI.facing_test(KFWeapon.s16(facing),
		KFWeapon.s16(KFLevelIn.rd(m, r + 0x26, 2) + 0x800), FACED)


# @port helper -- announce(code) among the walk's calls, for the caller to act out
static func _say(m: Dictionary, code: int) -> void:
	(m["calls"] as Array).append(["announce", code])


# object_interact as a case of tools/against.py has it: use_answer 0, the
# walk, and every arm with frames as the case stands it in -- object_give of
# the record (the walk over if that left the thing gone), load_entry(6, the
# entry), the save point's res_wait, map_mark_seen, block_zero of the walked
# cells, level_state_write of the level in hand, render_frame_bare and
# menu_save, a fountain's arm over the same bytes (KFFountains.arm) -- then
# the level's entry 0.
# @port check -- the walk a case runs, its calls in the game's order
static func check_walk(m: Dictionary, pt: Array, facing: int, c: KFCollision) -> void:
	KFLevelIn.wr(m, KFBarrels.USE_ANSWER, 0, 4)
	var calls: Array = m["calls"]
	var k := 0
	while true:
		var r := next_arm(m, k, pt, facing, c)
		k = int(r[0])
		match str(r[1]):
			"end":
				calls.append(["entry0"])
				return
			"give":
				calls.append(["object_give", KFLevelIn.O(k)])
				if KFLevelIn.rd(m, KFLevelIn.O(k, 6), 2) == GONE:
					calls.append(["entry0"])
					return
			"read":
				calls.append(["load_entry", 6, int(r[2])])
			"save":
				calls.append_array([["res_wait"], ["map_mark_seen"], ["block_zero", WALKED, 0, WALKED_SIZE],
					["level_state_write", KFLevelIn.rd(m, CURRENT_LEVEL_BLOCK)], ["render_frame_bare"],
					["menu_save"]])
			"fountain":
				KFFountains.arm(m, k, pt, facing, c)
		k += 1
