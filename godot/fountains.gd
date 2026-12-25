class_name KFFountains
# The fountains: USE on an object of class 0x12 (type 251, levels 1, 6 and 9)
# or 0x16 (type 254, levels 2, 3, 4, 5, 7, 10 and 11), object_interact's .L40
# and .L41 -- ten in the game. Offered by find_object, faced within 0x258 (the
# same bearing find_object has already held to 0x200, so never refused here)
# and facing the player within 0x400 -- its yaw plus 0x400 against the facing
# plus 0x800:
#
#   sub_8005d948(0x200, 0, 0, 0, colour)   the light up, frames of its own
#   HP to its most; for 0x12 MP to its most and sub_8002aa54(7), the cures
#   sub_8005d948(0x200, colour, 0, 0, 0)   the light back down
#   clear_movement_state, and on with the slot after
#
# the colour (0x80, 0xc8, 0xff) for 0x12, (0x80, 0x80, 0xc8) for 0x16. A ramp
# is eight frames from t 0 by 0x200 -- the colour fixed_madd(c0, c1, t), added
# at half into render_frame's adding record, then status_tick, render_frame --
# and a ninth at c1 (flash_frames): a wash of blue light, the healing between.
#
# Written as it is there, over the game's own addresses: `m` is KFLevelIn's
# {"mem", "calls"}, which godot/loot.gd fills from the port's fields and puts
# back; it runs the ramps' frames itself, through player.gd flash_frame.
# tools/fountains.py is the same in Python, held to GAME.EXE's own
# object_interact; the self-test holds this to it.
#
# @exe game

const ALL := 0x12                  # HP and MP, and the cures
const HP_ONLY := 0x16
const COLOURS := {ALL: [0x80, 0xC8, 0xFF], HP_ONLY: [0x80, 0x80, 0xC8]}
const STEP := 0x200
const FACE_TOL := 0x258
const TURN_TOL := 0x400
const CURES := 7
const HALF := 0x800                # the share sub_8005d948 adds its colour at
const HP_MAX := 0x801B24FA
const HP := 0x801B24FC
const MP_MAX := 0x801B24FE
const MP := 0x801B2500


# sub_8005d948's frames: from t 0 by `step` while under 0x1000 the colour
# fixed_madd(c0, c1, t) a channel, and one frame more at c1.
# @orig game:0x8005d948 sub_8005d948  status:verified -- the colour of each frame and their count: tools/routines.py flash_cases, 300 of 300 calls of the game's own with each frame's work stood in for and sub_8003d8ec caught, over strewn steps and colours, the share and the mode player.gd flash_frame adds at among them; the self-test (and tools/fountains.py's, which it holds this to as well); drawn by player.gd flash_frame, which keeps light_table_reset, render_flags_reset and light_table_step, render_frame being the port's own
static func flash_frames(step: int, c0: Array, c1: Array) -> Array:
	var out := []
	var t := 0
	while true:
		var f := []
		for i in 3:
			f.append(int(c0[i]) + (((int(c1[i]) - int(c0[i])) * t) >> 12))
		out.append(f)
		t += step
		if t >= 0x1000:
			break
	out.append((c1 as Array).duplicate())
	return out


# .L40 and .L41 for object `k` that find_object offered: true when it ran --
# ["flash", step, r0, g0, b0, r1, g1, b1] up, HP (and for 0x12 MP) written
# and ["cure", 7], the flash down and ["clear"] logged.
# @orig game:0x8005e820 object_interact+0x550  status:verified -- .L40 and .L41, class 0x12 and 0x16: tools/fountains.py, held to GAME.EXE's own object_interact at all ten fountains (400 of 400 runs, the calls in order and all of RAM but the stack), the self-test this to it
static func arm(m: Dictionary, k: int, pt: Array, facing: int, c: KFCollision) -> bool:
	var r := KFLevelIn.O(k)
	var cls := KFLevelIn.rd(m, KFBarrels.TYPES + 24 * KFLevelIn.rd(m, r + 6, 2))
	var ox := KFBarrels._s32(KFLevelIn.rd(m, r + 0x14, 4))
	var oz := KFBarrels._s32(KFLevelIn.rd(m, r + 0x1C, 4))
	var a := KFWeapon.s16(c.vec_angle(KFBarrels._s32(ox - int(pt[0])), KFBarrels._s32(oz - int(pt[2]))))
	if not KFCreatureAI.facing_test(KFWeapon.s16(facing), a, FACE_TOL):
		return false
	if not KFCreatureAI.facing_test(KFWeapon.s16(facing + 0x800),
			KFWeapon.s16(KFLevelIn.rd(m, r + 0x26, 2) + 0x400), TURN_TOL):
		return false
	var col: Array = COLOURS[cls]
	var calls: Array = m["calls"]
	calls.append(["flash", STEP, 0, 0, 0, col[0], col[1], col[2]])
	KFLevelIn.wr(m, HP, KFLevelIn.rd(m, HP_MAX, 2), 2)
	if cls == ALL:
		KFLevelIn.wr(m, MP, KFLevelIn.rd(m, MP_MAX, 2), 2)
		calls.append(["cure", CURES])
	calls.append(["flash", STEP, col[0], col[1], col[2], 0, 0, 0])
	calls.append(["clear"])
	return true


# object_interact as the self-test's cases reach it: no one to talk to and
# nothing in reach but fountains -- use_answer 0, the walk with each offered
# one's use_answer 1 and its arm, the level's entry 0 last.
# @port check -- the walk the cases run, for the self-test
static func interact(m: Dictionary, pt: Array, facing: int, c: KFCollision) -> void:
	KFLevelIn.wr(m, KFBarrels.USE_ANSWER, 0, 4)
	var k := 0
	while true:
		k = KFBarrels.find_object(m, k, pt, facing, c)
		if k < 0:
			break
		KFLevelIn.wr(m, KFBarrels.USE_ANSWER, 1, 4)
		if COLOURS.has(KFLevelIn.rd(m, KFBarrels.TYPES + 24 * KFLevelIn.rd(m, KFLevelIn.O(k, 6), 2))):
			arm(m, k, pt, facing, c)
		k += 1
	(m["calls"] as Array).append(["entry0"])
