class_name KFCreatureAI
extends RefCounted
# What an awake creature does each frame: tools/ai.py, line for line, which is
# actor_tick (0x800500a8) and its helpers read off GAME.EXE. FORMATS.md,
# "What an awake creature does", has the long form.
#
# A creature is actors.gd's dictionary with these added:
#
#   vx vz vy vst  the velocity +0x50/+0x54/+0x52 and the vertical state +0xd
#   turn          the turn rate +0x58          ry is the yaw +0x42
#   rec op phase  the running behaviour +0x60 (a record's bytes), its opcode
#                 +0xe and phase +0xf: 0 new, 0xf0 running, 0xff done
#   prev          the opcode before, +0x10     anim clock step  +0xc +0x18 +0x66
#   aim sub n72   +0x64, a behaviour's own state +0x70, +0x72
#   flee cut      opcode 5's +0x70 and +0x71
#
# and a kind is {accel, turn_accel, fall, radius, height, behaviours}.
#
# @exe game

const HOLD := 0x800                # +0x28: bortecth's hold, set by actor_attack_player's code bit 0x10000

var coll: KFCollision
var rand: Callable                 # the BIOS rand, 0..0x7fff
var hear: Callable                 # actors.gd's, called with the creature as it asks for a sound; none, and "heard" and "cued" wait on it


# @port helper -- a halfword, sign-extended
static func s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v >= 0x8000 else v


# @port helper -- a word, sign-extended: the CPU's 32-bit wrap
static func s32(v: int) -> int:
	v &= 0xFFFFFFFF
	return v - 0x100000000 if v >= 0x80000000 else v


# @port helper -- a little-endian halfword out of a record's bytes
static func u16f(raw: Array, off: int) -> int:
	if off + 1 >= raw.size():
		return 0
	return int(raw[off]) | (int(raw[off + 1]) << 8)


# sub_80016d0c(a, below, b, above): whether b lies within `below` under a or
# `above` over it -- under a, not more than `below` under; else not more
# than `above` over. actor_behaviour asks it of the player's feet + 0xc8
# against a creature's (+0x30), its height (+0x1e) under and 0x834 over.
# @orig game:0x80016d0c sub_80016d0c  status:verified -- 300 of 300 calls of the game's own, the bounds a unit either side among them (tools/routines.py); the self-test this to it
static func within(a: int, below: int, b: int, above: int) -> bool:
	if b < a:
		return not (b < s32(a - below))
	return not (a < s32(b - above))


# angle_diff (0x80016a98): the signed turn from a to b -- (b - a) & 0xfff,
# less 0x1000 above 0x800. actor_turn asks it whether the creature faces its
# target already; render_frame's compass spring how far to swing.
# @orig game:0x80016a98 angle_diff  status:verified -- 300 of 300 calls of the game's own, the half turn either side among them (tools/routines.py); the self-test this to it
static func angle_diff(a: int, b: int) -> int:
	var d := (b - a) & 0xFFF
	return d if d < 0x801 else d - 0x1000


# angle_past (0x80016a68): whether a is at or ahead of b within half a turn,
# ((a - b) & 0xfff) < 0x801 -- spring_to's way to the target, a creature's
# turn and its side step.
# @orig game:0x80016a68 angle_past  status:verified -- 300 of 300 calls of the game's own (tools/routines.py); the self-test this to it
static func angle_past(a: int, b: int) -> bool:
	return ((a - b) & 0xFFF) < 0x801


# random_spread (0x80017108): ((rand() + rand() - 0x8000) * n) >> 15 -- at
# most n either way, two rolls whatever n is, the product's low word as the
# game's mult keeps it. A dying creature's gold, a splash's wobble.
# @orig game:0x80017108 random_spread  status:verified -- 300 of 300 calls of the game's own, rand stood in and its two draws fed (tools/routines.py); the self-test this to it
static func random_spread(n: int, roll: Callable) -> int:
	var r := int(roll.call()) + int(roll.call()) - 0x8000
	return s32(r * n) >> 15


# vec_madd_s16 (0x800175a8): a[i] + v[i] * k for three words a and three
# halfwords v, each product's low word, nothing shifted -- a target led by
# the player's last step (0x801b2600) times the frames a shot takes.
# @orig game:0x800175a8 vec_madd_s16  status:verified -- 300 of 300 calls of the game's own (tools/routines.py); the self-test this to it
static func vec_madd_s16(a: Vector3i, v: Vector3i, k: int) -> Vector3i:
	return Vector3i(s32(a.x + s16(v.x) * k), s32(a.y + s16(v.y) * k), s32(a.z + s16(v.z) * k))


# @port helper -- the same, sign-extended
static func s16f(raw: Array, off: int) -> int:
	return s16(u16f(raw, off))


# @orig game:0x800170c0 rand_score  status:verified -- tools/routines.py rand_score_cases, 300 of 300 calls of the game's own with rand stood in for, x a byte and past a halfword now and then: the product's low word, signed (mflo), shifted; the self-test
func rand_score(x: int) -> int:
	# 0x800170c0: ((rand() + rand()) * x) >> 15, 0 to 2x
	var r1: int = rand.call()
	var r2: int = rand.call()
	return lo32((r1 + r2) * x) >> 15


# @orig game:0x80016a2c facing_test  status:verified -- 300 of 300 calls of the game's own (tools/routines.py)
static func facing_test(a: int, b: int, tol: int) -> bool:
	var d := (a - b) & 0xFFF
	return d <= tol or d >= 0x1000 - tol


# @orig game:0x80017158 fixed_madd  status:verified -- 300 of 300 calls of the game's own (tools/routines.py), and with products past a word through scene_walk_cases
static func lerp_fixed(a: int, b: int, t: int) -> int:
	# fixed_madd (0x80017158): a + ((b - a) * t >> 12), the product's low
	# word signed (mflo, sra)
	return a + (s32((b - a) * t) >> 12)


# angle_lerp (0x80017170): from a towards b the short way round, by t / 0x1000.
# @orig game:0x80017170 angle_lerp  status:verified -- 300 of 300 calls of the game's own (tools/routines.py); through effect_aim, tools/effects.py aim
static func angle_lerp(a: int, b: int, t: int) -> int:
	var d := (s16(b) - s16(a)) & 0xFFF
	if d > 0x800:
		d -= 0x1000
	return (a + ((d * t) >> 12)) & 0xFFF


# spring_to (0x80016168): within accel / 2 of the target and no faster than
# accel, the velocity that lands on it; else accel towards it (angle_past),
# and the friction off. A chest's lid swings on it, and the view's tilt.
# @orig game:0x80016168 spring_to  status:verified -- 300 of 300 calls of the game's own, the landings among them (tools/routines.py)
static func spring_to(target: int, cur: int, vel: int, accel: int, friction: int) -> int:
	var d := (target - cur) & 0xFFF
	var tol := accel >> 1
	if (d <= tol or d >= 0x1000 - tol) and vel >= -accel and vel <= accel:
		return target - cur
	if cur != target:
		vel += -accel if angle_past(cur, target) else accel
	if vel > 0:
		return vel - friction
	if vel < 0:
		return vel + friction
	return vel


# -- the clock ------------------------------------------------------------------

# @orig game:0x8004db3c actor_clock  status:verified -- tools/routines.py clock_cases, 300 of 300 calls of the game's own over strewn clocks and rates, the clock and the step after; the self-test
static func clock(a: Dictionary, rate: int) -> void:
	# actor_clock (0x8004db3c)
	rate = s16(rate)
	a["step"] = absi(rate)
	var t := s16(int(a["clock"]) + rate)
	a["clock"] = 0xFFF if t >= 0x1000 else (0 if t < 0 else t)


# @orig game:0x8004db08 sub_8004db08  status:verified -- actor_clock that wraps instead of stopping; the same check, 300 of 300
static func clock_loop(a: Dictionary, rate: int) -> void:
	# 0x8004db08
	rate = s16(rate)
	a["step"] = absi(rate)
	a["clock"] = (int(a["clock"]) + rate) & 0xFFF


# @orig game:0x8004db98 actor_clock_passed  status:verified -- the same check, 300 of 300 over clocks, steps (0x8000 and past among them) and times about their edges; the step is read as the signed halfword the game's lh gives, so after a rate of -0x8000 nothing passes
static func clock_passed(a: Dictionary, t: int) -> bool:
	# actor_clock_passed (0x8004db98)
	return t < int(a["clock"]) and not t < int(a["clock"]) - s16(int(a["step"]))


# @orig game:0x8004c130 actor_start_anim  status:verified -- inside actor_tick's arm_check, the animation (+0xc) and its clock (+0x18) every frame, 52 861 of 52 861; its +2 while the byte 0x80199150 is set for the actor the word 0x80199148 names is left out: nothing writes either (tools/ai.py anim_flag_check: their 4 reads, in this routine and sub_8004c184, and no store, address made or word pointing there in the 4 executables and 28 overlays; 0 in 22 of 22 snapshots)
static func start_anim(a: Dictionary, anim: int) -> void:
	if anim != 0xFF:
		a["anim"] = anim
		a["clock"] = 0


# actor_set_animation (0x8005c0d4): with a step (its low halfword not 0),
# the animation and the clock written (+0xc, +0x18 as a halfword), then the
# clock on by the step, even, a frame drawn each time, until it is within
# half a step of the target (facing_test on the halfwords as signed), and
# last the target less half a step, a frame drawn. The clocks drawn at come
# back; the game draws each frame (render_frame) inside the call.
# @orig game:0x8005c0d4 actor_set_animation  status:verified -- tools/routines.py, 300 of 300 calls of the game's own with render_frame stood in: +0xc, +0x18 and every frame's clock; the self-test this to it
static func set_animation(a: Dictionary, anim: int, clock: int, target: int, step: int) -> Array:
	var out := []
	if step & 0xFFFF == 0:
		return out
	var s1 := step & 0xFFFE
	var last := target - (s1 >> 1)
	var at := _s16(last)
	var half := _s16(s1 >> 1)
	a["anim"] = anim & 0xFF
	a["clock"] = clock & 0xFFFF
	var guard := 0
	while not facing_test(_s16(int(a["clock"])), at, half) and guard < 0x10000:
		a["clock"] = (s1 + int(a["clock"])) & 0xFFF
		out.append(int(a["clock"]))
		guard += 1
	a["clock"] = last & 0xFFF
	out.append(int(a["clock"]))
	return out


# @port helper -- a halfword as signed
static func _s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v & 0x8000 else v


# @orig game:0x8004b94c actor_switch  status:verified -- tools/routines.py switch_cases, 300 of 300 calls of the game's own over a creature's strewn opcode, phase and opcode before, with a record of a strewn opcode or none; the self-test
static func switch_to(a: Dictionary, rec) -> void:
	# actor_switch (0x8004b94c)
	a["prev"] = a["op"]
	if rec == null:
		a["rec"] = null
		a["op"] = 0xFF
		a["phase"] = 0xFF
	else:
		a["rec"] = rec
		a["op"] = int(rec[0])
		a["phase"] = 0


# @orig game:0x8004c3bc actor_activate+0x1cc  status:verified -- asks kind_behaviour_with_op (with_op) for 0x15, then 6, then 0x1a: tools/routines.py entrance_cases, 300 of 300 runs of the game's own stretch to actor_switch or actor_pick over sixteen slots of strewn opcodes, the list cut short now and then; the self-test
static func entrance(kind: Dictionary):
	for op in [0x15, 6, 0x1A]:
		var rec: Variant = with_op(kind, op)
		if rec != null:
			return rec
	return null


# -- choosing -------------------------------------------------------------------

# What actor_behaviour returns where it hands back actor_pick's own $s0, the
# record's address -- a word 0x8018.... that as a signed one is so far under
# -2 that it never wins: opcode 9's two ways out, and the level's entry 16
# answering 0. The port keeps no addresses; any word that low does the same.
const NEVER := -0x7FE00000


# The level's entry 16 (level_hooks + 0x40), which actor_behaviour asks for an
# opcode of 0x80 and up: on 26 levels jr $ra, which leaves $v0 the entry's
# own address, not 0, so the record scores as any other; on levels 25 and 27
# the same 17 instructions (0x801e875c, 0x801e86ac): 1 for an opcode not
# 0x85, and for 0x85 1 only while the player is beyond +0x12 and within +0x10.
# @port helper -- the overlays' entry 16 as actor_behaviour reads its answer; tools/ai.py entry16, held to the overlays' own by score_check
static func entry16(lv: int, rec: Array, dist: int) -> bool:
	if not (lv == 25 or lv == 27) or int(rec[0]) != 0x85:
		return true
	return dist < u16f(rec, 0x10) and u16f(rec, 0x12) < dist


# What actor_behaviour reads past the creature: the player's swing
# (swing_clock, 0x801b25a4, -1 for none), the paralysis (0x801b2568) and the
# level, for its entry 16. actors.gd sets them each pass.
var swing := -1
var paralysis := 0
var level := 0


# The opcodes under 0x85 the switch sends to 0x8004be94 with those past it:
# under 0x80 the plain score, 0x80..0x83 the level's entry 16.
const SCORED_OWN := [0, 1, 2, 3, 4, 5, 9, 0xB, 0xD, 0x12, 0x13, 0x14, 0x16, 0x17, 0x18,
	0x19, 0x1B, 0x1F, 0x70, 0x84]


# @port helper -- the bearing from the creature to the player, as actor_behaviour's arms take it
func _toward(a: Dictionary, player: Vector3i) -> int:
	var b := s16(coll.vec_angle(player.x - int(a["px"]), player.z - int(a["pz"])))
	coll.arctan_leaves(deep + 0x20)     # on the stack: past the words under actor_tick, over them under a level's own routine
	return b


# Every arm of the 133-arm switch: what a behaviour scores, rand_score of the
# record's +2 (+3 when it is the running one) where a test lets it through.
# tools/ai.py score, held to the game's own (score_check): 10934 of 10934
# scores over every level's kinds, every arm, the rolls and the flags.
# @orig game:0x8004b984 actor_behaviour  status:verified 10934/10934 -- every arm, tools/ai.py score_check against the game's own over every level's kinds; the self-test this to it
func score(a: Dictionary, rec: Array, dist: int, player: Vector3i) -> int:
	var op := int(rec[0])
	if op == 0xFF:
		return 0
	var cur: bool = is_same(rec, a["rec"])
	var base := int(rec[3]) if cur else int(rec[2])
	if op >= 0x85 or not SCORED_OWN.has(op):            # 0x8004be94
		if op < 0x80 or entry16(level, rec, dist):
			return rand_score(base)
		return NEVER
	match op:
		9:                              # 0x8004bb44: within +0xc, faced
			if u16f(rec, 0xC) < dist:
				return 0
			if ((player.y - int(a["py"]) + 0x3FF) & 0xFFFFFFFF) < 0x7FF \
					and not int(rand.call()) < 0x1000:
				return NEVER
			if facing_test(s16(a["ry"]), _toward(a, player), 0x140):
				return rand_score(base)
			return NEVER
		0x1F:                           # 0x8004bd94: nearer than +0xc
			return rand_score(base) if dist < u16f(rec, 0xC) else 0
		0xB:                            # 0x8004bda0: within +0x1a, faced
			if u16f(rec, 0x1A) < dist:
				return 0
			return rand_score(base) if facing_test(s16(a["ry"]), _toward(a, player), 0x140) else 0
		0x13, 0x14:                     # 0x8004bdfc: the player swinging, faced
			if u16f(rec, 0xE) < dist or s16(swing) == -1:
				return 0
			if facing_test(s16(a["ry"]), _toward(a, player), int(rec[0xC]) << 5):
				return rand_score(base)
			return 0
		0x1B:                           # 0x8004be78: at +0xc or beyond
			return 0 if dist < u16f(rec, 0xC) else rand_score(base)
		0x16:                           # 0x8004be8c, with 2 and 3
			return 0
	match op:
		0:
			return rand_score(base) if u16f(rec, 0xC) < dist else 0
		1:
			if not u16f(rec, 0x10) < dist or u16f(rec, 0x12) < dist:
				return 0
			return rand_score(base)
		5, 0xD:
			if cur:
				return 0 if u16f(rec, 0x12) < dist else rand_score(int(rec[3]))
			var sc := 0 if u16f(rec, 0x10) < dist else rand_score(int(rec[2]))
			if int(a["op"]) in [4, 0x12, 0x17, 0x18, 0x84]:
				sc <<= 1
			return sc
		4, 0x12, 0x17, 0x18, 0x84:
			if int(a["eflags"]) & 0x100 or u16f(rec, 0x1A) < dist:
				return 0
			if not within(int(a["py"]), int(a["height"]), player.y + 0xC8, 0x834):   # 0x8004bc10
				return 0
			if not facing_test(s16(a["ry"]), _toward(a, player), int(rec[0x10]) << 4):
				return 0
			if cur:
				return rand_score(int(rec[3]))
			var sc4 := int(rec[2])
			var near := int(rec[0xE]) << 6
			if not dist < (near + u16f(rec, 0x1A)) >> 1:
				sc4 -= sc4 / 3
			elif not dist < near:
				sc4 -= sc4 / 6
			return rand_score(sc4)
		0x19:
			# 0x8004bcdc: at range and facing; flag 0x100 holds it back, and a
			# record whose +0xc is 0x27 lifts that
			if int(a["eflags"]) & 0x100:
				if int(rec[0xC]) == 0x27 and s16(paralysis) == 0:
					a["eflags"] = int(a["eflags"]) & ~0x100
				return 0
			if u16f(rec, 0x16) < dist or dist < u16f(rec, 0x14):
				return 0
			if not facing_test(s16(a["ry"]), _toward(a, player), int(rec[0xD]) << 4):
				return 0
			return rand_score(base)
		2, 3:
			return 0
		0x70:                           # 0x8004be70
			return -1
	return 0


# @orig game:0x8004bf1c actor_pick  status:verified 1680/1680 -- tools/ai.py score_check, the rolls and all of RAM but the stack; the list ends at its first empty slot
func pick(a: Dictionary, kind: Dictionary, player: Vector3i, dist := -1) -> void:
	# actor_pick (0x8004bf1c); the distance actor_choose measures, unless given
	if int(a["phase"]) == 0xF0 or int(a["phase"]) == 0:
		return
	if dist < 0:
		dist = choose_dist(a, player)
	var best := -2
	var best_rec = null
	for rec in kind["behaviours"]:
		var sc := score(a, rec, dist, player)
		if best < sc:
			best = sc
			best_rec = rec
	if best_rec != null and (not is_same(best_rec, a["rec"]) or int(a["phase"]) == 0xFF):
		switch_to(a, best_rec)


# @orig game:0x8004c104 actor_finish  status:verified 1280/1280 -- tools/actorframe.py, the game's own actor_tick_driver whole (the self-test's the creatures' frames:), at every behaviour's end
func finish(a: Dictionary, kind: Dictionary, player: Vector3i) -> void:
	# actor_finish (0x8004c104)
	a["phase"] = 0xFF
	pick(a, kind, player)


# @port helper -- vec_length_2d (KFCollision's) of the player less the actor, as the arms take it
func dist_to(a: Dictionary, player: Vector3i) -> int:
	return coll.vec_length_2d(player.x - int(a["px"]), player.z - int(a["pz"]))


# What actor_choose hands actor_pick: vec_length_2d of the actor less the
# player -- the other way round from the arms, and not the same number, since
# each axis is shifted down by 3 first and a negative one floors; the two
# differ by up to 8 near a threshold. tools/ai.py choose_dist.
# @orig game:0x8004c01c actor_choose  status:verified -- the distance, actor less player; tools/ai.py's, held to the game's own by arm_check, every choice a behaviour's end makes
func choose_dist(a: Dictionary, player: Vector3i) -> int:
	var dx: int = (int(a["px"]) - player.x) >> 3
	var dz: int = (int(a["pz"]) - player.z) >> 3
	return coll.isqrt(dx * dx + dz * dz) << 3


# -- moving ---------------------------------------------------------------------

# @orig game:0x80015fdc approach  status:verified -- 300 of 300 calls of the game's own (tools/routines.py)
static func approach(cur: int, target: int, step: int) -> int:
	# 0x80015fdc
	if step > 0:
		if cur < target:
			return mini(cur + step, target)
		if target < cur:
			return maxi(cur - step, target)
		return cur
	if target < cur:
		return maxi(cur + step, target)
	if cur < target:
		return mini(cur - step, target)
	return cur


# @orig game:0x8004e928 actor_turn  status:verified -- tools/routines.py turn_cases, 600 of 600 calls of the game's own over a creature's strewn yaw and rate and the aim, the most and the step handed it; the self-test
func turn(a: Dictionary, target: int, most: int, accel: int) -> void:
	# 0x8004e928
	target = s16(target)
	var yaw := s16(a["ry"])
	if angle_diff(target, yaw) == 0:
		a["turn"] = 0
		return
	# `most` as the caller loaded it, an unsigned halfword (lhu) that
	# actor_walk_to hands on untouched: past 0x7fff no rate reaches it
	if angle_past(target, yaw):
		var r := s16(int(a["turn"]) + accel)
		a["turn"] = s16(most) if most < r else r
	else:
		var r := s16(int(a["turn"]) - accel)
		a["turn"] = s16(-most) if r < -most else r
	var old := yaw
	a["ry"] = s16(old + int(a["turn"]))
	if int(a["turn"]) > 0:
		if _gt(target, old) and not _gt(target, int(a["ry"])):
			a["ry"] = target
	else:
		if _gt(old, target) and not _gt(int(a["ry"]), target):
			a["ry"] = target


# @orig game:0x80016a78 sub_80016a78  status:verified -- 300 of 300 calls of the game's own (tools/routines.py); the 0 or 1 it answers -- the angle difference's halfword above 0 -- is the bool here
static func _gt(p: int, q: int) -> bool:
	# 0x80016a78
	return s16(((p + 0x800) & 0xFFF) - ((q + 0x800) & 0xFFF)) > 0


# @orig game:0x8004e824 actor_drive  status:verified -- its own code, actor_move_horizontal stood in for (whose marker is its own): tools/routines.py moves_cases, 300 of 300 calls of the game's own over a creature's strewn velocity and the yaw, speed, step and flags handed it -- the velocity, the flags passed on, the answer; the self-test
func drive(a: Dictionary, yaw: int, speed: int, accel: int, flags: int,
		others: Array, player: Vector3i) -> int:
	# 0x8004e824
	var dx := -coll.game_sin(s16(yaw))
	var dz := coll.game_cos(s16(yaw))
	var tx := (s16(speed) * dx) >> 11
	var tz := (s16(speed) * dz) >> 11
	var ax := (s16(accel) * dx) >> 11
	var az := (s16(accel) * dz) >> 11
	a["vx"] = s16(approach(int(a["vx"]), tx, ax))
	a["vz"] = s16(approach(int(a["vz"]), tz, az))
	return _deeper(0x38, move_horizontal.bind(a, flags, others, player))


# @orig game:0x8004ea7c actor_walk_to  status:verified -- actor_turn and actor_drive in turn, actor_move_horizontal stood in for: tools/routines.py moves_cases, 300 of 300 calls of the game's own -- the yaw, the rate, the velocity, the flags passed on, the answer; the self-test
func walk_to(a: Dictionary, angle: int, speed: int, most: int, accel: int,
		turn_accel: int, flags: int, others: Array, player: Vector3i) -> int:
	# 0x8004ea7c
	turn(a, angle, most, turn_accel)
	return _deeper(0x28, drive.bind(a, int(a["ry"]), speed, accel, flags, others, player))


# @orig game:0x8004e6f8 actor_brake  status:verified -- its own code, actor_move_horizontal stood in for: tools/routines.py moves_cases, 300 of 300 calls of the game's own over a creature's strewn state and velocity and the braking and flags handed it, past a halfword now and then -- the velocity, the move asked or not, the answer; the self-test
func brake(a: Dictionary, decel: int, flags: int, others: Array, player: Vector3i) -> int:
	# 0x8004e6f8
	if int(a["vst"]) != 0:
		return _deeper(0x28, move_horizontal.bind(a, flags, others, player))
	var vx: int = a["vx"]
	var vz: int = a["vz"]
	var n := coll.isqrt(vx * vx + vz * vz)
	if n == 0:
		return 0
	# the product's low word, doubled within it (mult, mflo, sll), then divided
	a["vx"] = s16(approach(vx, 0, coll._idiv(lo32((vx * decel) << 1), n)))
	a["vz"] = s16(approach(vz, 0, coll._idiv(lo32((vz * decel) << 1), n)))
	return _deeper(0x28, move_horizontal.bind(a, flags, others, player))


# The stack the creature's move runs on: `deep` is where tile_collision's
# frame begins, off effect_tick's, when actor_move_horizontal's collide_query
# asks it, 0x58 with nothing between it and actor_tick; what each of the
# others between takes is its frame's size.
# @port helper -- a call made from a routine whose frame is `size` bytes
func _deeper(size: int, what: Callable) -> int:
	deep -= size
	var got = what.call()
	deep += size
	return got


# What a query of the tiles leaves at those words, `at` its frame: the place
# as handed it, the lock 0x18 sets, the sums of the place inside the cell when
# the shape has any instruction, the count of them run down to -1, and the
# registers it saves -- its caller's: the height with the flags, x, y, z, the
# radius. The words are KFCollision.low.
# @port helper -- tile_collision's frame (0x8003260c) and collide_wrapper_actor's over it, seen from effect_tick's
func _leaves(at: int, a: Dictionary) -> void:
	for k in 3:
		var w := _tile_word(KFCollision.WORDS[k] - at, a)
		if w != KFCollision.KEEP:
			KFCollision.low[k] = w


# @port helper -- the word `off` into tile_collision's frame
func _tile_word(off: int, a: Dictionary) -> int:
	var x := int(coll.asked[0])
	var z := int(coll.asked[2])
	if off >= 0x28 and off <= 0x50 and off & 7 == 0:
		if not coll.asked[3]:
			return KFCollision.KEEP
		x &= 0x7FF
		z &= 0x7FF
		return [x - z, -x - z, z - x, x + z, z + 0x800, x + 0x800][(off - 0x28) >> 3]
	match off:
		0, 0x64:
			return x
		8, 0x6C:
			return z
		0x10:
			return 1 if coll.asked[4] else 0
		0x18:
			return 0
		0x58:
			return -1
		0x60, 0x98:
			return int(a["height"]) | creature_flags(a)
		0x68:
			return int(coll.asked[1])
		0x70:
			return int(a["radius"])
		0x84:
			return 0x80033D60             # collide_wrapper_actor's return
	return KFCollision.UNSAID if off > 0x70 and off < 0xB8 else KFCollision.KEEP


# And what actor_spot_taken's walk over the creatures leaves after it, when the
# cell was marked: in_range's return and the creature it asked last, a walk's;
# of the frames the others have, nothing worked out. With a creature asked at a
# vertex of its model the turn of that vertex is there: its matrix's last
# element, 0 for one square to the grid, at the first word under actor_drive
# and actor_brake.
# @port helper -- actor_spot_taken's frame (0x8004d644) and in_range's, seen from effect_tick's
func _spot_leaves(at: int) -> void:
	if KFCollision.limbed:
		KFCollision.low = [KFCollision.limb_turn if at >= 0x20 else KFCollision.low[0], KFCollision.UNSAID, KFCollision.UNSAID]
	elif KFCollision.tested != -1 and at == -8:
		KFCollision.low[1] = 0x80185DC6 + 0x88 * KFCollision.tested
		KFCollision.low[2] = 0x8004D7E4
	elif KFCollision.tested != -1 and at < -0x10:
		KFCollision.low = [KFCollision.UNSAID, KFCollision.UNSAID, KFCollision.UNSAID]


# What a creature's queries ask of the others: spot_at(x, y, z, radius,
# height) actor_spot_taken's creature or null, marked_at(cx, cz) whether one
# of them has the cell marked -- actors.gd's. Unset, the list handed over is
# walked with the same tests.
var spot_at: Callable
var marked_at: Callable


# collide_query for a creature: its own radius and height on the tiles, then
# -- only where the cell's count (byte +2 past its low two bits) is not 0:
# an object's marks, another creature's or the player's -- the other
# creatures (0x10) and the player (0x80), each asked whatever the one before
# found, so both bits can be set; "thing" is what collide_target answers for
# them, the player before a creature. actor_spot_taken's creature is up, not
# dying and no part of the asker, a part asked at its lift. A creature of
# flag 4 -- the models 66, 67, 89, 110 and 116 -- asks neither
# (collision_layers 3, which actor_tick's head leaves). Until 2026-12-25
# the port asked wherever, so a creature of a radius past 0x800 (levels 5,
# 11 and 17 have one each) was kept further off than the game keeps it, and
# it asked the dying and its own parts too.
# @orig game:0x80033f38 collide_query  status:verified -- a creature's 0x93: the tiles and the fence (2), with its flags' two bits (tools/routines.py creature_query_cases, 600 of 600 over level 0 with nothing marked), and the creatures and the player by the marks (creature_others_cases, 600 of 600 with grid_mark the game's own, the slots, the parts and the dying strewn); the self-test this to both
func _query(a: Dictionary, x: int, z: int, others: Array, player: Vector3i,
		with_player := true) -> Dictionary:
	var keep_r := coll.radius
	var keep_b := coll.body
	var keep_f := coll.flags
	coll.radius = int(a["radius"])
	coll.body = int(a["height"])
	coll.flags = creature_flags(a)
	var q := coll.query(x, int(a["py"]), z)
	coll.radius = keep_r
	coll.body = keep_b
	coll.flags = keep_f
	if coll.fenced(q):                  # 0x80033f94: flag 2 of the creatures' 0x93
		q["mask"] = int(q["mask"]) | 1
		q["floor"] = KFCollision.FENCED_SURFACE
	q["thing"] = null
	if not with_player or int(a.get("eflags", 0)) & 4 \
			or not _marked(a, x >> 11, z >> 11, others, player):
		return q                        # collision_layers 3 (0x800500fc), or 0x80033fd4: the count 0
	var o = _spot(a, x, z, others)
	if o != null:
		q["mask"] = int(q["mask"]) | 0x10
		q["thing"] = Vector2i(o["px"], o["pz"])
	# the player asked whatever the creatures found (0x800340fc), and taken
	# first by collide_target
	if coll.in_range(player.x, player.y, player.z, x, int(a["py"]), z,
			0x320 + int(a["radius"]), 0x6A4, a["height"]) != -1:
		q["mask"] = int(q["mask"]) | 0x80
		q["thing"] = Vector2i(player.x, player.z)
	return q


# @port helper -- the count of a cell as collide_query tests it, off occ and the things that stand
func _marked(a: Dictionary, cx: int, cz: int, others: Array, player: Vector3i) -> bool:
	if cx < 0 or cx >= KFCollision.W or cz < 0 or cz >= KFCollision.W:
		return false
	var n := 1 if KFCollision.marks(player.x, player.z, 0x320, cx, cz) else 0
	if coll.drift.is_empty() and (n != 0 or not coll.occ.is_empty() and coll.occ[cz * KFCollision.W + cx] != 0):
		return true
	if marked_at.is_valid():
		n += int(marked_at.call(cx, cz))
	else:
		for o in others:
			if o != a and KFCollision.marks(int(o["px"]), int(o["pz"]), int(o["radius"]), cx, cz):
				n += 1
	return coll.count(cx, cz, n) != 0


# @port helper -- actor_spot_taken for the creature acting: actors.gd's, or over the list handed over
func _spot(a: Dictionary, x: int, z: int, others: Array):
	if spot_at.is_valid():
		return spot_at.call(x, int(a["py"]), z, int(a["radius"]), int(a["height"]))
	for o in others:
		if o == a or int(o.get("op", 0)) == 3:
			continue
		if coll.in_range(o["px"], o["py"], o["pz"], x, int(a["py"]), z,
				int(o["radius"]) + int(a["radius"]), o["height"], a["height"]) != -1:
			return o
	return null


# collide_wrapper_actor as actor_move_horizontal's two probes ask it, and
# collision_surface read after: the floor at the creature's size, with its
# flags' two bits.
# @orig game:0x80033d08 collide_wrapper_actor  status:verified -- the surface it leaves, at a creature's radius and height and flags: tools/routines.py probe_floor_cases, 600 of 600 calls of the game's own over level 0's collision, half at its water's cells; the self-test
func _floor_at(a: Dictionary, x: int, z: int) -> int:
	var keep_r := coll.radius
	var keep_b := coll.body
	var keep_f := coll.flags
	coll.radius = int(a["radius"])
	coll.body = int(a["height"])
	coll.flags = creature_flags(a)
	var f := int(coll.query(x, int(a["py"]), z)["floor"])
	_leaves(deep + 0x40, a)
	coll.radius = keep_r
	coll.body = keep_b
	coll.flags = keep_f
	return f


# What a creature's queries hand the tiles above its height: its flags
# 0xc000 in the fifth argument's top bits (actor_move_horizontal,
# actor_move_vertical, actor_move_3d: andi 0xc000, sll 16) -- 0x80000000
# makes the water's plane (0x18) a floor, 0x40000000 a ceiling. The kinds of
# models 66 and 67 have 0x8000.
# @port helper -- the top bits of a creature's queries' fifth argument
static func creature_flags(a: Dictionary) -> int:
	return (int(a.get("eflags", 0)) & 0xC000) << 16


# A step laid along a fenced cell's diagonal, half its length: which way by
# the turn of the layer the query stopped on (collision_cell_layer's +2).
# @port helper -- 0x8004dff4's arm of actor_move_horizontal
func _along(q: Dictionary, vx: int, vz: int) -> Vector2i:
	var rot := coll.cells[int(q["at"]) + 1] & 3 if int(q["at"]) >= 0 else 0
	if rot == 0 or rot == 2:
		return Vector2i((vx + vz) >> 1, (vx + vz) >> 1)
	return Vector2i((vx - vz) >> 1, -((vx - vz) >> 1))


# actor_move_horizontal (0x8004dbc8): tools/ai.py move_horizontal. Until
# 2026-12-25 the turn a fence's step slides by was the lower layer's
# wherever the creature stood.
# @orig game:0x8004dbc8 actor_move_horizontal  status:verified -- tools/routines.py creature_step_cases, 900 of 900 steps of the game's own over level 0's collision with its own queries, every bit of the call's flags, walls, fences, ledges, the player and another creature in the way; the self-test
func move_horizontal(a: Dictionary, flags: int, others: Array, player: Vector3i) -> int:
	var sx := s16(a["vx"])
	var sz := s16(a["vz"])
	if sx == 0 and sz == 0:
		return 0
	var s7 := sx
	var s6 := sz
	var seen := 0
	var things := 0
	var diag := false
	var second := false
	for _i in 16:
		var tx: int = int(a["px"]) + sx
		var tz: int = int(a["pz"]) + sz
		KFCollision.limbed = false
		KFCollision.tested = -1
		var q := _query(a, tx, tz, others, player)
		_leaves(deep, a)
		_spot_leaves(deep)
		var mask: int = q["mask"]
		var cur: int = q["floor"]
		var take := mask == 0
		var slide := false
		if not take:
			seen |= mask
			if flags & 3 == 0:
				break
			if mask & 0xB0:
				things += 1
				if things == 2:
					break
				var th: Vector2i = q["thing"]
				var b := coll.vec_angle(th.x - int(a["px"]), th.y - int(a["pz"]))
				coll.arctan_leaves(deep + 0x38)
				var step_dir := s16(coll.vec_angle(sx, sz))
				coll.arctan_leaves(deep + 0x38)
				var side := (b + 0x400) if angle_past(step_dir, s16(b)) else (b - 0x400)
				side &= 0xFFF
				var n := coll.isqrt(sx * sx + sz * sz)
				sx = (-coll.game_sin(side) * n) >> 13
				sz = (coll.game_cos(side) * n) >> 13
				continue
			if not (flags & 0x10):
				if int(a["eflags"]) & 0x4000:
					slide = true
				elif mask & ~0x205 == 0:
					if cur + 0x320 < int(a["py"]):
						slide = true
					else:
						take = true
			if not take and not slide:
				if mask & 1:
					slide = true
				elif mask & 2:
					if diag:
						slide = true
					else:
						var along := _along(q, s7, s6)
						sx = along.x
						sz = along.y
						diag = true
						continue
				else:
					break
		if take:
			if int(a["vst"]) == 0 and flags & 0x24:
				var lowest := cur
				var ax := 0
				var az := 0
				if sx != 0:
					ax = (int(a["radius"]) << 1) * (1 if sx > 0 else -1)
				if sz != 0:
					az = (int(a["radius"]) << 1) * (1 if sz > 0 else -1)
				lowest = maxi(lowest, _floor_at(a, int(a["px"]), int(a["pz"]) + az))
				lowest = maxi(lowest, _floor_at(a, int(a["px"]) + ax, int(a["pz"])))
				if int(a["py"]) < lowest - 0x44C:
					seen |= 0x100
					if flags & 4:
						slide = true
						take = false
			if take:
				a["px"] = tx
				a["pz"] = tz
				break
		if slide:
			if second:
				sx = 0
				sz = 0
				break
			if sx != 0:
				sx = 0
				if flags & 1:
					var n1 := coll.isqrt(s7 * s7 + s6 * s6)
					sz = n1 if s6 > 0 else -n1
				else:
					sz = s6
				continue
			if sz != 0:
				sz = 0
				if flags & 1:
					var n2 := coll.isqrt(s7 * s7 + s6 * s6)
					sx = n2 if s7 > 0 else -n2
				else:
					sz = s6
				second = true
				continue
			if mask & 2 and not diag:         # .L21, at a standstill in a fence
				var along := _along(q, s7, s6)
				sx = along.x
				sz = along.y
				diag = true
				continue
			break       # with the mask's 2 the game goes round here for ever
	if flags & 8:
		a["vx"] = s16(sx)
		a["vz"] = s16(sz)
	return seen


# collide_surface (0x80033b10) at the creature, its radius and height:
# [the surface, the layer's base (collision_scratch), the layer's offset 0
# or 5 (collision_layer_offset)].
# @orig game:0x80033b10 collide_surface  status:verified -- at a creature's size and with its flags' two bits in the height's top, with the base and the layer select_cell_layer leaves: tools/routines.py creature_surface_cases, 600 of 600 calls of the game's own over level 0's collision at its water's cells, the four settings of the bits; the self-test
func v_surface(a: Dictionary) -> Array:
	var keep_r := coll.radius
	var keep_b := coll.body
	var keep_f := coll.flags
	coll.radius = int(a["radius"])
	coll.body = int(a["height"])
	coll.flags = creature_flags(a)
	var q := coll.query(int(a["px"]), int(a["py"]), int(a["pz"]), int(a["py"]) - 0x500)
	coll.radius = keep_r
	coll.body = keep_b
	coll.flags = keep_f
	return [int(q["floor"]), int(q["base"]), 5 if int(q["at"]) >= 0 and int(q["at"]) % 6 == 3 else 0]


# collide_query (0x80033f38) at height y, at collision_layers -- the tiles
# and the fence, and unless the creature's flag 4 says 3 the other creatures
# (0x10) and the player (0x80): [the mask, the surface it leaves, the base,
# the layer's offset].
# @orig game:0x80033f38 collide_query  status:verified -- a creature's 0x93 or 3 at a height of its own, through _query (its checks)
func v_query(a: Dictionary, x: int, y: int, z: int, others: Array, player) -> Array:
	var keep := int(a["py"])
	a["py"] = y
	var all := not (int(a.get("eflags", 0)) & 4) and player != null
	KFCollision.limbed = false
	var q := _query(a, x, z, others if all else [], player if all else Vector3i.ZERO, all)
	if KFCollision.limbed:
		KFCollision.low = [0x8001673C, KFCollision.UNSAID, KFCollision.UNSAID]      # the return address its last turn saves
	a["py"] = keep
	return [int(q["mask"]), int(q["floor"]), int(q["base"]),
		5 if int(q["at"]) >= 0 and int(q["at"]) % 6 == 3 else 0]


# actor_move_vertical (0x8004e330), a state machine on +0xd. First the
# floor: collide_surface at the creature, its layer to +3 (2 the upper,
# else 1), and with entity flag 0x400 the layer's base taken for the
# surface -- a creature that stands on its cell's ground whatever is drawn
# over it.
#   0     a surface above the feet starts a rise at -0x64 (0x20), one below
#         a fall from rest (0x10)
#   0x20  up by the velocity, which gains 5 a frame, until on the surface
#   0x10  collide_query at the next height: clear, on down, the velocity
#         gaining the kind's +5; on the player alone (0x80) at 0x29 or
#         faster, a blow of the kind's +6 on the player; a floor (4) stands
#         it on the query's surface -- with 0x400 on the base, unless the
#         feet are still above it, when it falls on -- else it is grounded,
#         or with 0x400 falls on
#   0x30  a ballistic arc, its clock t in +0x52: +0x3c - t * +0x6a +
#         (t * t * +0x6c) / 2; clear, it goes there, t one more and the
#         query's layer to +3 (0x8004e680); struck -- on the player the same
#         blow -- it falls from rest (0x10)
# Returns that blow's player_take_hit arguments, [0, +6, 0, 0, 0, 0, 0, 0,
# 0, 0x1000, 0xa], or []. Only sub_8004e27c, arm 9's, starts an arc, and no
# record on the disc runs arm 9.
# Its query saves two of actor_tick's registers where effect_tick's frame has
# sp+0x170 and +0x174 afterwards, and nothing writes there before the effects
# run -- `left`, which the frame's first fire wall strikes about (effects.gd
# stack_left): collide_surface the kind's record and the creature's, and a
# fall's collide_query the kind's and $s7, which opcode 0x84 alone sets, to
# player_pos.
# @orig game:0x8004e330 actor_move_vertical  status:verified -- tools/ai.py --vertical, 1680 of 1680 runs of the game's own over every level's kinds, the two queries answered from a script; the self-test this to the game's own answers, 224 of 224 (creature falls); the 0x400 base left out fails 29
func move_vertical(a: Dictionary, kind: Dictionary, others := [], player = null) -> Array:
	var blow := []
	left = [0x8018C7E8 + 120 * int(a.get("kind", 0)), 0x80185DA8 + 0x88 * int(a.get("slot", 0))]
	var sv := v_surface(a)
	var surf := int(sv[0])
	a["floor"] = 2 if int(sv[2]) != 0 else 1                     # 0x8004e3b4
	var f := int(a.get("eflags", 0))
	if f & 0x400:
		surf = int(sv[1])
	var crush := [0, int(kind.get("crush", 0)), 0, 0, 0, 0, 0, 0, 0, 0x1000, 0xA]
	match int(a["vst"]):
		0:
			var d := s32(surf - int(a["py"]))
			if d < 0:
				a["vst"] = 0x20
				a["vy"] = -0x64
			elif d > 0:
				a["vst"] = 0x10
				a["vy"] = 0
		0x20:
			a["py"] = s32(int(a["py"]) + int(a["vy"]))
			a["vy"] = s16(int(a["vy"]) + 5)
			if not (surf < int(a["py"]) and int(a["vy"]) < 0):
				a["py"] = surf
				a["vst"] = 0
		0x10:
			var ny := s32(int(a["py"]) + int(a["vy"]))
			left[1] = 0x801B25F0 if int(a.get("op", 0)) == 0x84 else 0
			var q := v_query(a, int(a["px"]), ny, int(a["pz"]), others, player)
			var mask := int(q[0])
			var on := mask == 0                                      # .L7: falls on
			if mask != 0:
				if mask == 0x80 and int(a["vy"]) >= FALL_HURTS:
					blow = crush
				if mask & 4:
					if f & 0x400:
						if int(a["py"]) < int(q[2]):
							on = true
						else:
							a["py"] = int(q[2])
							a["vy"] = 0
							a["vst"] = 0
					else:
						a["py"] = int(q[1])
						a["vy"] = 0
						a["vst"] = 0
				elif f & 0x400:
					on = true
				else:
					a["vst"] = 0
			if on:
				a["py"] = ny
				a["vy"] = s16(int(a["vy"]) + int(kind["fall"]))
		0x30:
			var t := int(a["vy"])
			var lo := s32(s32(int(a.get("arc_g", 0)) * t) * t)
			var ny := s32(s32(int(a.get("arc_y", 0)) - s32(int(a.get("arc_v", 0)) * t)) + (lo >> 1))
			var q := v_query(a, int(a["px"]), ny, int(a["pz"]), others, player)
			if int(q[0]) == 0:
				a["py"] = ny
				a["vy"] = s16(t + 1)
				a["floor"] = 2 if int(q[3]) != 0 else 1             # 0x8004e680
			else:
				if int(q[0]) == 0x80:
					blow = crush
				a["vst"] = 0x10
				a["vy"] = 0
	return blow


var deep := 0x58                   # tile_collision's frame under a creature's step, off effect_tick's (_deeper)
var left := []                     # what the last creature moved leaves on the stack (move_vertical)
const FALL_HURTS := 0x29           # a fall onto the player hurts from this velocity on


# What a creature with no behaviour reads for its record, +0x60 being 0: the
# bytes at the bottom of memory, which are 0 in every snapshot. It ticks all
# the same -- a flash goes on, it falls -- though only one a volley has just
# made (actors.gd _make) comes to its tick so.
static var NOTHING := range(0x80).map(func(_i): return 0)


# -- one frame --------------------------------------------------------------------

# One frame of actor_tick: the head (_head), the arm of the running opcode --
# all thirty-two of the switch's, and the level's entry 17 for the rest --
# the tail (_tail). Returns the blows the frame dealt -- each actor_blow's
# eight arguments as the arm hands them (blow_args) -- or []; what else the frame did it leaves on the
# creature for actors.gd: "heard" (the record's sound and its note), "fired"
# (a volley's entries), "drop", "retire" (a death: entry 19, then by its
# category) and "vanish" (0x1f's: by its category alone). A flinch (op 2)
# held (+0x28 bit 0x800) past its first half runs no clock, so waits; a
# death (op 3) held with its clock at 0x400 or past does nothing but the tail.
# tools/ai.py tick, held to the game's own (arm_check): every field, the
# steps, blows, the arms' own player_take_hit, sounds, the vertices asked and
# rolls, a frame at a time.
# @orig game:0x800500a8 actor_tick  status:verified -- every arm of the switch, the fourteen no record reaches among them; tools/ai.py tick, which the game's own holds a frame at a time on every level (arm_check, 52 861 of 52 861 frames over 2240 runs, a record changed to each opcode in turn); the self-test this to it. 0xe reads the leader's turn through leader_of, where the game reads actor_leader as the last part's actor_select left it; 0x84's list read on past the bytes a record keeps is 0 here, the next records' in the game
func tick(a: Dictionary, kind: Dictionary, player: Vector3i, others: Array) -> Array:
	var blow := []
	var raw: Array = a["rec"] if a["rec"] != null else NOTHING
	_head(a, kind, raw)
	var dist := dist_to(a, player)
	match int(a["op"]):
		0x18:                           # 0x800516d4, the charge
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				start_anim(a, int(raw[1]))
			clock(a, s16f(raw, 8))
			# three stretches of the clock: run at +0x1c with +0xd's grip, then
			# with +0x24's, then stand (speed 0) with +0x26's
			var speed := 0
			var grip := s16f(raw, 0x26)
			if int(a["clock"]) < u16f(raw, 0x22):
				speed = u16f(raw, 0x1C)
				grip = int(raw[0xD]) if int(a["clock"]) < u16f(raw, 0x20) else s16f(raw, 0x24)
			var brg := coll.vec_angle(player.x - int(a["px"]), player.z - int(a["pz"]))
			a["aim"] = s16(brg)
			walk_to(a, s16(brg), speed, u16f(raw, 0x1E), grip, int(kind["turn_accel"]), 4,
				others, player)
			if clock_passed(a, u16f(raw, 0x18)):
				_deal(blow, a, blow_args(raw))
			_done(a, kind, player)
		0x13:                           # 0x80051d1c, a guard
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				a["sub"] = 0
				set_anim(a, int(raw[1]))
			var s13 := s16(int(a["sub"]))
			if s13 == 0:                # up to +0x10 of the clock
				clock(a, s16f(raw, 8))
				if not int(a["clock"]) < u16f(raw, 0x10):
					a["sub"] = 0x10
			elif s13 == 0x10:           # held while the player swings
				if s16(swing) == -1:
					a["sub"] = 0x20
			elif s13 == 0x20:           # the rest of it
				clock(a, s16f(raw, 8))
				_done(a, kind, player)
			brake(a, int(kind["accel"]), 0xA, others, player)
		0x15:                           # 0x80051ea8, out of the ground
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				a["sub"] = 0
				start_anim(a, int(raw[1]))
				a["radius"] = u16f(raw, 0x14)
				a["height"] = u16f(raw, 0x16)
			var s15 := s16(int(a["sub"]))
			if s15 == 0:                # waits for the player
				if dist < u16f(raw, 0xC):
					a["sub"] = 2
			elif s15 == 2:              # grows to the kind's size
				clock(a, s16f(raw, 8))
				a["radius"] = lerp_fixed(u16f(raw, 0x14), int(kind["radius"]), int(a["clock"])) & 0xFFFF
				a["height"] = lerp_fixed(u16f(raw, 0x16), int(kind["height"]), int(a["clock"])) & 0xFFFF
				if not int(a["clock"]) < 0xFFF:
					a["radius"] = kind["radius"]
					a["height"] = kind["height"]
					a["sub"] = 3
					a["n72"] = u16f(raw, 0x10)
					start_anim(a, int(raw[0x18]))
				if not int(a["clock"]) < u16f(raw, 0x12):   # 0x80052240
					walk_to(a, s16(int(a["aim"])), u16f(raw, 0xE), 0, 0xFF, 0, 5, others, player)
			elif s15 == 3:              # and walks out, +0x10 frames
				walk_to(a, s16(int(a["aim"])), u16f(raw, 0xE), 0, 0xFF, 0, 5, others, player)
				a["n72"] = s16(int(a["n72"]) - 1)
				if int(a["n72"]) == -1:
					finish(a, kind, player)
				clock_loop(a, int(raw[0x19]))   # 0x80052700
		0x1A:                           # 0x800522f8, out of a chest
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				a["sub"] = 0
				start_anim(a, int(raw[1]))
				a["scale3"] = [0, 0, 0]
			var s1a := s16(int(a["sub"]))
			if s1a == 0:
				# the object its placement's +0x20 names (a chest, opcode 6) open:
				# its state +8 past 1, its lid +0x24 1..0xbff
				var o: Dictionary = object_at.call(int(a.get("yaw", 0))) if object_at.is_valid() else {}
				var lid := s16(int(o.get("lift", 0)))
				if (int(o.get("state", 0)) & 0xFFFF) >= 2 and lid != 0 and lid < 0xC00:
					a["sub"] = 2
					a["n72"] = 8
					a["radius"] = kind["radius"]
					a["height"] = kind["height"]
					a["py"] = int(a["py"]) + 0x800
					var sc := int(kind.get("scale", 0x1000))
					a["scale3"] = [sc, sc, sc]
					a["ry"] = s16(int(o.get("yaw", 0)))
					s1a = 2
			if s1a == 2:                # 0x800523e0: up 0x100 a frame
				a["vst"] = 0
				a["py"] = int(a["py"]) - 0x100
				a["n72"] = s16(int(a["n72"]) - 1)
				if int(a["n72"]) == 0:
					finish(a, kind, player)
		0x1F:                           # 0x80052aac, fading away
			var n1f := s16(int(a.get("c80", 0)))
			if n1f == 0 and u16f(raw, 0xE) != 0:
				# first, turned from the view and into its volley (0x19)
				a["c80"] = 1
				a["ry"] = s16(view_yaw + 0x800)
				switch_to(a, with_op(kind, 0x19))
			else:
				a["eflags"] = int(a.get("eflags", 0)) & ~0x1000000
				a["c80"] = (int(a.get("c80", 0)) + 1) & 0xFFFF
				if n1f > 0 and n1f < 0x26:
					_fade_out(a, n1f == 1)
				elif n1f >= 0x26:       # 0x80052b7c: gone by its category, entry 19 not asked
					_gone(a, "vanish")
			brake(a, int(kind["accel"]) << 1, 0xA, others, player)
		0xC, 0x10:                      # 0x80050978, a flier about its home
			_hover(a, kind, raw, player, others)
		0xD, 0x11:                      # 0x80050cf4, a flier at the player
			_swoop(a, kind, raw, player, others)
		0xF0:                           # 0x80052be8
			fly_state(a)
		0xE:                            # 0x80051b78, a part's wing by its leader's turn
			if int(a["phase"]) == 0:
				a["phase"] = 0xF1
				a["sub"] = 0
			var lead = leader_of.call(a) if leader_of.is_valid() else null
			var lt := s16(int(lead.get("turn", 0))) if lead != null else 0   # actor_leader's +0x58
			var se := s16(int(a["sub"]))
			if se == 0:                 # turning right, +0xd's animation; left, +0xc's
				if lt > 0:
					start_anim(a, int(raw[0xD]))
					a["sub"] = 1
				elif lt < 0:
					start_anim(a, int(raw[0xC]))
					a["sub"] = 2
			elif se == 1 or se == 2:    # the clock by hand, 0x80 a frame to the half,
				if int(a["clock"]) < 0x800:   # held while the turn lasts
					a["clock"] = (int(a["clock"]) + 0x80) & 0xFFFF
				elif not ((lt > 0) if se == 1 else (lt < 0)):
					a["sub"] = 3
			elif se == 3:               # and back down to 0
				a["clock"] = (int(a["clock"]) - 0x80) & 0xFFFF
				if int(a["clock"]) == 0:
					a["sub"] = 0
		0xF:                            # 0x80051ca8, on at its aim
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				set_anim(a, int(raw[1]))
			walk_to(a, s16(int(a["aim"])), u16f(raw, 0xC), u16f(raw, 0xE), int(kind["accel"]),
				int(kind["turn_accel"]), 5, others, player)
			clock(a, s16f(raw, 8))
			_done(a, kind, player)
		0x12:                           # 0x80051a74, a flier's dive at the player
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				set_anim(a, int(raw[1]))
			var ddx := lo32(player.x - int(a["px"]))
			var ddy := lo32(player.y - int(a["py"]) - 0x640)
			var ddz := lo32(player.z - int(a["pz"]))
			coll.vec_length_3d(ddx, ddy, ddz)  # asked, its answer unused
			var ang := coll.vec_to_angles(ddx, ddy, ddz)
			a["n72"] = s16(int(ang[0]))
			a["c74"] = s16(int(ang[1]))
			a["c76"] = s16(int(ang[2]))
			fly_to(a, [int(a["n72"]), int(a["c74"])], u16f(raw, 0x1C), u16f(raw, 0x1E),
				int(raw[0xD]), int(kind["turn_accel"]), 6, others, player)
			clock(a, s16f(raw, 8))
			if clock_passed(a, u16f(raw, 0x18)):
				_deal(blow, a, blow_args(raw))
			_done(a, kind, player)
		0x14:                           # 0x80051dd8, backing away, +0x12 loops
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				a["sub"] = s16(u16f(raw, 0x12))
				set_anim(a, int(raw[1]))
			if drive(a, s16(int(a["ry"]) + 0x800), u16f(raw, 0x10), 0x3E8, 5, others, player) != 0:
				a["sub"] = 1            # met something: this loop the last
			clock_loop(a, s16f(raw, 8))
			if not int(a["clock"]) < 0xFFF - u16f(raw, 8):   # a loop's end
				a["sub"] = s16(int(a["sub"]) - 1)
				if int(a["sub"]) == 0:
					a["clock"] = 0xFFF
					finish(a, kind, player)
		0x16:                           # 0x80051e80, standing: 0's arm, the finish before the brake
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				start_anim(a, int(raw[1]))
			clock(a, s16f(raw, 8))
			_done(a, kind, player)
			brake(a, int(kind["accel"]), 0xA, others, player)
		0x17:                           # 0x80051598, two blows
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				a["sub"] = s16(u16f(raw, 0x18))   # the first one's time
				start_anim(a, int(raw[1]))
			clock(a, s16f(raw, 8))
			if clock_passed(a, int(a["sub"]) & 0xFFFF):   # +0x28 apart, back to 0 past +0x26
				a["sub"] = s16(int(a["sub"]) + u16f(raw, 0x28))
				if u16f(raw, 0x26) < int(a["sub"]):
					a["sub"] = 0
				_deal(blow, a, blow_args(raw, 0xE, 0x80))
			var t2 := u16f(raw, 0x2A)   # the other at +0x2a, its own from +0x1c
			if t2 != 0 and clock_passed(a, t2):
				_deal(blow, a, blow_args(raw, 0x1C))
			_done(a, kind, player)
			brake(a, int(raw[0xD]), 0xA, others, player)
		0xB:                            # 0x800517f8, a flier's lunge at the player
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				a["sub"] = 0
				set_anim(a, int(raw[1]))
				fly_state(a)
			var sb := s16(int(a["sub"]))
			if sb == 0:                 # the clock, then the way to the player's feet at +0x72..+0x76
				clock(a, s16f(raw, 8))
				if int(a["clock"]) >= 0xFFF:
					var angb := coll.vec_to_angles(lo32(player.x - int(a["px"])),
						lo32(player.y - int(a["py"])), lo32(player.z - int(a["pz"])))
					var db := coll.direction_from_angles(int(angb[0]), int(angb[1]))
					a["n72"] = s16(db[0])
					a["c74"] = s16(db[1])
					a["c76"] = s16(db[2])
					a["sub"] = 1
				move_3d(a, others, player)
			elif sb == 1:               # flown along it, the velocity towards +0x14 by +0x18, until it strikes something
				var dvb := [s16(int(a["n72"])), s16(int(a.get("c74", 0))), s16(int(a.get("c76", 0)))]
				var tb := vec_scale(s16f(raw, 0x14), dvb)
				var stb := vec_scale(s16f(raw, 0x18), dvb)
				a["vx"] = s16(approach(s16(int(a["vx"])), tb[0], stb[0]))
				a["vy"] = s16(approach(s16(int(a["vy"])), tb[1], stb[1]))
				a["vz"] = s16(approach(s16(int(a["vz"])), tb[2], stb[2]))
				var rb := move_3d(a, others, player)
				if rb != 0:
					if rb & 0x80:       # the player
						_struck(a, [u16f(raw, 0xE), u16f(raw, 0x10), u16f(raw, 0x12), int(raw[0xD]),
							0, 0, 0, 0, 0, 0x1000, 0xA, int(a["px"]), int(a["py"]), int(a["pz"])])
					a["sub"] = 2
				a["pitch"] = (int(a.get("pitch", 0)) + 0x100) & 0xFFF   # tumbling
			elif sb == 2:               # tumbling round to level
				a["pitch"] = (int(a.get("pitch", 0)) + 0x100) & 0xFFF
				if int(a["pitch"]) < 0x100:
					a["pitch"] = 0
					a["sub"] = 3
				move_3d(a, others, player)
			elif sb == 3:               # the clock run back to 0
				clock(a, s16(-u16f(raw, 8)))
				if int(a["clock"]) == 0:
					finish(a, kind, player)
				move_3d(a, others, player)
			turn(a, coll.vec_angle(s16(int(a["vx"])), s16(int(a["vz"]))), u16f(raw, 0x16),
				int(kind["turn_accel"]))
		0x84:                           # 0x80051274, a sweep: a vertex a frame off the list at +0x1c
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				a["n72"] = 0
				a["c74"] = 0
				a["sub"] = s16(u16f(raw, 0x18))
				start_anim(a, int(raw[1]))
			clock(a, s16f(raw, 8))
			# the list's 0x8000..0x8003 are compared with the entry read signed
			# (lh) against 0x8000.. as ori loads them: never equal, so every
			# entry is a vertex, one a frame, the index on past the list's end
			var v84 := s16f(raw, 0x1C + 2 * s16(int(a["n72"])))
			a["n72"] = s16(int(a["n72"]) + 1)
			var p84: Array = vertex_point.call(a, v84) if vertex_point.is_valid() else [0, 0, 0]
			if coll.in_range(lo32(int(p84[0]) + int(a["px"])), lo32(int(p84[1]) + int(a["py"])),
					lo32(int(p84[2]) + int(a["pz"])), player.x, player.y, player.z, int(raw[0xE]),
					int(raw[0xF]), 0x6A4) != -1:
				var keep := int(a["clock"])   # the vertex 4 steps back
				var c84 := (keep - 4 * int(a["step"])) & 0xFFFF
				a["clock"] = 0 if c84 & 0x8000 else c84
				p84 = vertex_point.call(a, v84) if vertex_point.is_valid() else [0, 0, 0]
				_struck(a, [u16f(raw, 0x12), u16f(raw, 0x14), u16f(raw, 0x16), int(raw[0x11]),
					0, 0, 0, 0, 0, 0x1000, 0xA, lo32(int(p84[0]) + int(a["px"])),
					lo32((int(raw[0xF]) << 4) + int(a["py"]) + int(p84[1])),
					lo32(int(p84[2]) + int(a["pz"]))])
				a["clock"] = keep
			_done(a, kind, player)
			brake(a, int(raw[0xD]), 0xA, others, player)
		0x1B:                           # 0x80052620, home and down: back to its placement, turned as placed, shrunk to the record's size, into its 0x15
			if int(a["phase"]) == 0:
				a["phase"] = 0xF1
				a["sub"] = 0
				a["n72"] = -1
				start_anim(a, int(raw[0x16]))
			var s1b := s16(int(a["sub"]))
			if s1b == 0:
				if u16f(raw, 0xE) == 0:
					a["sub"] = 1
				else:
					var hx := (int(a.get("cx", 0)) << 11) + s16(int(a.get("fx", 0)))
					var hz := (int(a.get("cz", 0)) << 11) + s16(int(a.get("fz", 0)))
					a["n72"] = s16(walk_home(a, hx, hz, u16f(raw, 0xE), u16f(raw, 0x10),
						s16(int(a["n72"])), int(kind["accel"]), int(kind["turn_accel"]), 5, others,
						player))
					if int(a["n72"]) == -1:
						a["sub"] = 1
				clock_loop(a, int(raw[0x17]))
			elif s1b == 1:              # turned to +0x20
				var home := int(a.get("yaw", 0)) & 0xFFFF
				turn(a, home, u16f(raw, 0x10), int(kind["turn_accel"]))
				if s16(int(a["ry"])) == home:
					start_anim(a, int(raw[1]))
					a["sub"] = 2
			elif s1b == 2:              # from the kind's size to the record's +0x12, +0x14
				clock(a, s16f(raw, 8))
				a["radius"] = lerp_fixed(int(kind["radius"]), u16f(raw, 0x12), int(a["clock"])) & 0xFFFF
				a["height"] = lerp_fixed(int(kind["height"]), u16f(raw, 0x14), int(a["clock"])) & 0xFFFF
				if int(a["clock"]) >= 0xFFF:
					a["radius"] = u16f(raw, 0x12)
					a["height"] = u16f(raw, 0x14)
					var r15: Variant = with_op(kind, 0x15)
					if r15 != null:
						switch_to(a, r15)
					else:
						finish(a, kind, player)
		9:                              # 0x80050e70, a leap at the player
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				a["sub"] = 0
				start_anim(a, int(raw[0x14]))
			var s9 := s16(int(a["sub"]))
			if s9 == 0:                 # backing off the way it faces until it meets
				if drive(a, s16(int(a["ry"]) + 0x800), u16f(raw, 0x12), int(kind["accel"]), 5,
						others, player) != 0:   # something or the player is +0xe away
					a["sub"] = 1
					start_anim(a, int(raw[1]))
				else:
					clock_loop(a, s16f(raw, 8))
					if not dist_to(a, player) < u16f(raw, 0xE):
						a["sub"] = 1
						start_anim(a, int(raw[1]))
			elif s9 == 1:               # crouched, then thrown at the player's chest
				clock(a, int(raw[0x16]))
				var leapt := true
				if int(a["clock"]) >= 0xFFF:
					var t9 := lob_to(a, 1, player.x, lo32(player.y - 0x1F4), player.z,
						int(raw[0x17]), u16f(raw, 0x10))
					if t9 <= 0:         # no throw: landed at once, no brake
						a["sub"] = 3
						start_anim(a, int(raw[0x15]))
						leapt = false
					else:
						a["sub"] = 2
				if leapt:
					brake(a, int(kind["accel"]) << 1, 0xA, others, player)
			elif s9 == 2:               # in the air, on at the throw's own speed
				if int(a["vst"]) == 0:
					a["sub"] = 3
					start_anim(a, int(raw[0x15]))
				else:
					var h9 := s16(int(a.get("arc_h", 0)))
					walk_to(a, s16(int(a["ry"])), h9, 0, h9, int(kind["turn_accel"]), 0xA,
						others, player)
			elif s9 == 3:               # landed
				clock(a, int(raw[0x16]))
				_done(a, kind, player)
				brake(a, s16(int(a.get("arc_h", 0))) >> 4, 0xA, others, player)
		0xA:                            # 0x80051054, a flier buzzing about at random
			if int(a["phase"]) == 0:
				a["phase"] = 0xF1
				set_anim(a, int(raw[1]))
				fly_state(a)
			var top := u16f(raw, 0xC)
			var stp := u16f(raw, 0x10)
			for key in ["vx", "vz", "vy"]:  # each a roll: one in 16 faster by +0x10,
				var r := int(rand.call())    # one slower, within +0xc
				if r < 0x800:
					a[key] = s16(int(a[key]) + stp)
					if top < int(a[key]):
						a[key] = s16(top)
				elif r < 0x1000:
					a[key] = s16(int(a[key]) - stp)
					if int(a[key]) < -top:
						a[key] = s16(-top)
			move_3d(a, others, player)
			clock_loop(a, s16f(raw, 8))
			turn(a, coll.vec_angle(s16(int(a["vx"])), s16(int(a["vz"]))), u16f(raw, 0xE),
				int(kind["turn_accel"]))
		0x1C:                           # 0x80052840, thrown: tumbling on its velocity until it strikes something
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				start_anim(a, int(raw[1]))
				fly_state(a)
				if not a.has("cued"):
					a["cued"] = []
				a["cued"].append([0x32, 0, [int(a["px"]), int(a["py"]), int(a["pz"])]])   # sound_cue_at(0x32, its place, 0x78, 0)
				if hear.is_valid():
					hear.call(a)
			a["pitch"] = s16(int(a.get("pitch", 0)) + 0x80)
			a["ry"] = s16(int(a["ry"]) + 0x40)
			var r1c := move_3d(a, others, player)
			if r1c != 0:
				if r1c & 0x80:          # the player: struck
					_struck(a, hit_args(a, raw))
				switch_op(a, kind, 3)   # and down, dying
				a["vx"] = 0
				a["vy"] = 0
				a["vz"] = 0
				a["vst"] = 0x10
		0x1E:                           # 0x80052934, a bolt: through the player, stopped by the rest
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				start_anim(a, int(raw[1]))
				fly_state(a)
			var nx := lo32(s16(int(a["vx"])) + int(a["px"]))
			var ny := lo32(s16(int(a["vy"])) + int(a["py"]))
			var nz := lo32(s16(int(a["vz"])) + int(a["pz"]))
			var r1e := fly_query(a, nx, ny, nz, others, player)
			if r1e == 0 or (r1e & 0x80) != 0:
				if r1e & 0x80:
					_struck(a, hit_args(a, raw))
				a["px"] = nx
				a["py"] = ny
				a["pz"] = nz
			else:
				a["vx"] = 0
				a["vy"] = 0
				a["vz"] = 0
			clock(a, s16f(raw, 8))
			if int(a["clock"]) >= 0xFFF:
				switch_op(a, kind, 3)
				a["vst"] = 0x10
		0x1D:                           # 0x800527d0, up and away, turning: 0x10 frames
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				start_anim(a, int(raw[1]))
				fly_state(a)
				a["n72"] = 0x10
			a["pitch"] = s16(int(a.get("pitch", 0)) + 0x80)
			a["ry"] = s16(int(a["ry"]) + 0x40)
			a["py"] = lo32(int(a["py"]) - 0x100)
			a["n72"] = s16(int(a["n72"]) - 1)
			if int(a["n72"]) == 0:
				finish(a, kind, player)
		0:
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				start_anim(a, int(raw[1]))
			clock(a, s16f(raw, 8))
			brake(a, int(kind["accel"]), 0xA, others, player)
			_done(a, kind, player)
		1:
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				start_anim(a, int(raw[1]))
				a["aim"] = int(rand.call()) >> 3
			else:
				var hit := walk_to(a, s16(a["aim"]), u16f(raw, 0xC), u16f(raw, 0xE),
					int(kind["accel"]), int(kind["turn_accel"]), 5, others, player)
				if hit != 0 or (int(rand.call()) >> 5) < int(raw[0x14]):
					a["aim"] = int(rand.call()) >> 3
			clock(a, s16f(raw, 8))
			_done(a, kind, player)
		5:
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				start_anim(a, int(raw[1]))
				a["flee"] = 1 if int(a["prev"]) in [4, 0x12, 0x17, 0x18] else 0
				a["cut"] = 0
			if int(rand.call()) < 0x1770:
				if not dist < u16f(raw, 0x16):
					a["flee"] = 0
				elif not u16f(raw, 0x14) < dist:
					a["flee"] = 1
			var brg := s16(coll.vec_angle(player.x - int(a["px"]), player.z - int(a["pz"])))
			a["aim"] = brg
			var fl := 0x21 if int(a["cut"]) else 5
			var got := 0
			if int(a["flee"]) == 0:
				got = walk_to(a, brg, u16f(raw, 0xC), u16f(raw, 0xE), int(kind["accel"]),
					int(kind["turn_accel"]), fl, others, player)
			else:
				got = drive(a, s16(brg + 0x800), u16f(raw, 0xC), int(kind["accel"]), fl,
					others, player)
			var toggle := false
			if got & 0x100:
				if int(a["cut"]) == 0:
					if int(rand.call()) < u16f(raw, 0x18):
						a["cut"] = 1
					else:
						toggle = true
			else:
				a["cut"] = 0
				toggle = got != 0
			if toggle:
				a["flee"] = 0 if int(a["flee"]) else 1
			a["sub"] = int(a["flee"]) | (int(a["cut"]) << 8)   # the two bytes of +0x70
			clock(a, s16f(raw, 8))
			_done(a, kind, player)
		4:
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				start_anim(a, int(raw[1]))
			clock(a, s16f(raw, 8))
			if clock_passed(a, u16f(raw, 0x18)):
				_deal(blow, a, blow_args(raw))
			if int(a["clock"]) >= 0xFFF:
				finish(a, kind, player)
			brake(a, int(raw[0xD]), 0xA, others, player)
		6:
			_burrowed(a, kind, raw, player, others, dist)
		0x19:                           # 0x800523f0, a volley
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				start_anim(a, int(raw[1]))
				a["sub"] = u16f(raw, 0xE)
				a["n72"] = 0
				a["c74"] = 0
				if int(raw[7]) == 1:
					a["vst"] = 0x10
			clock(a, s16f(raw, 8))
			if clock_passed(a, int(a["sub"])):
				a["sub"] = (int(a["sub"]) + u16f(raw, 0x12)) & 0xFFFF
				if u16f(raw, 0x10) < s16(int(a["sub"])):
					a["sub"] = 0
				if launch.is_valid():           # actors.gd _launch, from where the creature is now
					launch.call(a, kind, volley(raw, a))
				else:
					a["fired"] = volley(raw, a)
				a["c74"] = (int(a.get("c74", 0)) + 1) & 0xFFFF   # 0x800525e0: the volleys fired
			if int(a["clock"]) >= 0xFFF:
				finish(a, kind, player)
			brake(a, int(kind["accel"]), 0xA, others, player)
		2:                              # 0x80050400, a flinch
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				a["sub"] = 0
				start_anim(a, int(raw[1]))
			var s2 := s16(int(a["sub"]))
			if s2 < 2 or (int(a.get("eflags", 0)) & HOLD) == 0:   # 0x80050424: held,
				clock(a, s16f(raw, 8))                            # the second half waits
			if s2 == 0:                 # the tint: the record's +0xe, faded in and out
				a["b14"] = 0x3B
				a["fade"] = 0
				a["b13"] = (int(a.get("b13", 0)) & 0xF8) | int(raw[0xE])
				a["sub"] = 1
			elif s2 == 1:
				if s16(int(a.get("fade", 0))) < 0x1000:
					a["fade"] = (int(a.get("fade", 0)) + 0x200) & 0xFFFF
				if int(a["clock"]) >= 0x7FF:
					a["sub"] = 2
			elif s2 == 2:
				if s16(int(a.get("fade", 0))) > 0:
					a["fade"] = (int(a.get("fade", 0)) - 0x200) & 0xFFFF
				if int(a["clock"]) >= 0xFFF:
					a["sub"] = 3
			elif s2 == 3:
				_untint(a, kind)
				finish(a, kind, player)
			brake(a, int(kind["accel"]) << 1, 0xA, others, player)   # 0x80052bd0
		3:                              # 0x800505a4, dying
			if int(a["phase"]) == 0:
				a["phase"] = 0xF0
				a["sub"] = 0
				start_anim(a, int(raw[1]))
				a["eflags"] = int(a.get("eflags", 0)) & ~0x10000
				var r2: Variant = with_op(kind, 2)   # the hit's tint, if it has one
				if r2 != null:
					a["b14"] = 0x3B
					a["fade"] = 0
					a["b13"] = (int(a.get("b13", 0)) & 0xF8) | int(r2[0xE])
			var s3 := s16(int(a["sub"]))
			if s3 == 0 and int(a["clock"]) >= 0x400 and (int(a.get("eflags", 0)) & HOLD) != 0:
				_tail(a, kind, player, others)      # 0x8005063c: held, nothing but the tail (0x80052c14)
				return blow
			if s3 == 0:
				clock(a, s16f(raw, 8))
				if with_op(kind, 2) != null:    # in under 0x800, out after
					var f3 := s16(int(a.get("fade", 0)))
					if int(a["clock"]) < 0x800:
						if f3 < 0x1000:
							a["fade"] = (f3 + 0x200) & 0xFFFF
					elif f3 > 0:
						a["fade"] = (f3 - 0x200) & 0xFFFF
				if clock_passed(a, 0x800):  # 0x800506c0: what it leaves
					a["drop"] = drops(a, kind, raw)
				if int(a["clock"]) >= 0xFFF or s16f(raw, 8) == 0:
					a["sub"] = 0xF
					if with_op(kind, 2) != null:
						_untint(a, kind)
			elif s3 == 0x63:            # a part whose leader died (the tail sets it)
				_tail(a, kind, player, others)
				return blow
			else:
				a["sub"] = (s3 + 1) & 0xFFFF
				if s3 >= 0x26:          # 0x80050868: gone -- the level's entry 19 (deaths.gd), then by its category -- and on through the brake
					_gone(a, "retire")
				elif s3 >= 0x14:        # from 0x14, fading
					_fade_out(a, s3 == 0x14)
			brake(a, int(kind["accel"]) << 1, 0xA, others, player)
		_:
			if not ARMS.has(int(a["op"])):  # 0x80052bf8: the level's entry 17
				entry17(a, kind, player, others)
	_tail(a, kind, player, others)
	return blow


# the opcodes actor_tick's switch has an arm for, besides the one 209 share
const ARMS := [0, 1, 2, 3, 4, 5, 6, 9, 0xA, 0xB, 0xC, 0xD, 0xE, 0xF, 0x10, 0x11, 0x12, 0x13,
	0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F, 0x84, 0xF0]

# What actor_tick reads past the creature, besides swing and level above:
# the view's yaw (0x801b260a, 0x1f turns from it), actor_tick_driver's frame
# count (0x8018facc) and the slot (0x8018fac0) for a record's sound in mode
# 0x4000, and the object a creature of 0x1a waits on -- object_at(slot) gives
# {state, lift, yaw}, its +8, +0x24 and +0x26 (loot.gd's chests).
var view_yaw := 0
var count := 0
var index := 0
var object_at: Callable


# @orig game:0x8004c184 sub_8004c184  status:verified -- actor_start_anim unless the animation is the one playing; inside actor_tick's arm_check, the animation and its clock every frame, 52 861 of 52 861; the +2 left out as start_anim's is (tools/ai.py anim_flag_check)
static func set_anim(a: Dictionary, anim: int) -> void:
	if anim != 0xFF and int(a["anim"]) != anim:
		a["anim"] = anim
		a["clock"] = 0


# actor_blow's eight arguments as an arm hands them out of its record: near
# 0, then the reach, the lift and the arc at `at`, the three attacks at at +
# 4, + 6 and + 8, and the effect at at + 3 with `flag` or'd in -- opcodes 4,
# 0x12, 0x18 and 0x17's first blow at +0xe (0x17's with 0x80); 0x17's
# second at +0x1c. actors.gd's _blow makes the call.
# @port helper -- the arguments the arms load for actor_blow (0x8004d254), kept as the game passes them
static func blow_args(raw: Array, at := 0xE, flag := 0) -> Array:
	var b := func(o: int) -> int: return int(raw[o]) if o < raw.size() else 0
	return [0, b.call(at), b.call(at + 1), b.call(at + 2), u16f(raw, at + 4), u16f(raw, at + 6),
		u16f(raw, at + 8), b.call(at + 3) | flag]


# The current actor's vertical state (+0xd) 0x60, a flier's, which
# actor_move_vertical leaves alone: opcodes 0xf0, 0xa, 0xb, 0x1c, 0x1d and
# 0x1e.
# @orig game:0x8004e31c sub_8004e31c  status:verified -- through the world's frames, 2520 of 2520 with the creatures of 14 levels awake (tools/worldframe.py --only creature), and caught there when taken out: level 3's 0xf0
static func fly_state(a: Dictionary) -> void:
	a["vst"] = 0x60


# @port helper -- actor_blow there and then, or into the tick's answer
func _deal(blow: Array, a: Dictionary, args: Array) -> void:
	if deal_blow.is_valid():
		deal_blow.call(a, args)
	else:
		blow.append(args)


# player_take_hit as an arm calls it itself (0xb, 0x1c, 0x1e, 0x84): its
# eleven arguments and the place it strikes from, left on the creature as
# "hits" for actors.gd to hand the player.
# @port helper -- the arguments the arms load for player_take_hit (0x8002ab18), kept as the game passes them
static func _struck(a: Dictionary, h: Array) -> void:
	if not a.has("hits"):
		a["hits"] = []
	a["hits"].append(h)


# player_take_hit's eleven as 0x1c and 0x1e load them out of their record:
# slash, blow and stab at +0xe, +0x10 and +0x12, the effect at +0xc, the
# five magic attacks at +0x14..+0x1c, the scales 0x1000 and 10; then the
# creature's place, where they strike from.
# @port helper -- the arguments 0x1c's and 0x1e's arms load for player_take_hit (0x8002ab18)
static func hit_args(a: Dictionary, raw: Array) -> Array:
	var h := []
	for o in [0xE, 0x10, 0x12, 0xC, 0x14, 0x16, 0x18, 0x1A, 0x1C]:
		h.append(u16f(raw, o))
	return h + [0x1000, 0xA, int(a["px"]), int(a["py"]), int(a["pz"])]


# The creature thrown from its place onto (x, y, z) at speed v under a fall
# of g a frame: lob_solve over vec_length_2d of the way and its height less
# y; its speed along the ground v cos of the pitch at +0x68 (arc_h) and up v
# -sin at +0x6a (arc_v); the arc (+0xd 0x30) from its height (+0x3c, arc_y),
# its clock (+0x52) 1 and g at +0x6c (arc_g), which actor_move_vertical
# flies. The frames lob_solve found, or -1 and nothing written when there is
# no throw. tools/ai.py lob_to, which the game's own holds (lob_check).
# @orig game:0x8004e27c sub_8004e27c  status:verified -- tools/ai.py lob_to, 600 of 600 throws asked of the game's own (lob_check); the self-test this to it through opcode 9
# @orig game:0x8001749c sub_8001749c  status:verified -- the same: the length, the throw and its two speeds and time
func lob_to(a: Dictionary, flag: int, tx: int, ty: int, tz: int, g: int, v: int) -> int:
	var dx := lo32(tx - int(a["px"]))
	var dz := lo32(tz - int(a["pz"]))
	var d := coll.isqrt(lo32((dx >> 3) * (dx >> 3) + (dz >> 3) * (dz >> 3))) << 3
	var l: Array = coll.lob_solve(flag, d, lo32(int(a["py"]) - ty), g, v)
	if int(l[0]) != 0:
		return -1
	a["arc_h"] = s16((v * coll.game_cos(int(l[2]))) >> 12)
	a["arc_v"] = s16((v * -coll.game_sin(int(l[2]))) >> 12)
	a["vst"] = 0x30
	a["vy"] = 1
	a["arc_g"] = s16(g)
	a["arc_y"] = int(a["py"])
	return s16(int(l[1]))


# Home: the bearing to (x, z); within 0x259 of it (|dx| + |dz|) and off
# `last` by more than 0x320 either way -- `last` not -1 -- it stops there and
# answers -1; else walk_to that bearing and answer it, 0..0xfff.
# @orig game:0x8004eaf0 sub_8004eaf0  status:verified -- its own code, actor_move_horizontal stood in for: tools/routines.py flier_cases, 200 of 200 calls of the game's own over a creature's strewn place, velocity, yaw and rate and the home, near and far, and arguments handed it; the self-test (and tools/ai.py walk_home, which the game's own actor_tick holds, arm_check, 0x1b)
func walk_home(a: Dictionary, x: int, z: int, speed: int, most: int, last: int, accel: int,
		turn_accel: int, flags: int, others: Array, player: Vector3i) -> int:
	var dx := lo32(x - int(a["px"]))
	var dz := lo32(z - int(a["pz"]))
	var h := coll.vec_angle(dx, dz)
	if s16(last) != -1 and absi(dx) + absi(dz) < 0x259 \
			and not facing_test(s16(h), s16(last), 0x320):
		return -1
	_deeper(0x40, walk_to.bind(a, s16(h), speed, most, accel, turn_accel, flags, others, player))
	return h & 0xFFF


# The place moved by all three velocities (+0x50..+0x54) at once if
# collide_query lets it (the flier's query, fly_query); else each axis asked
# alone, x, then y, then z, and the first refused turned back. The first
# query's answer.
# @orig game:0x8004e094 actor_move_3d  status:verified -- its own code, collide_query stood in for answering four strewn words in turn: tools/routines.py move3d_cases, 400 of 400 calls of the game's own over a creature's strewn place and velocities -- the place, the velocities, each asking's place, the answer; the self-test (and tools/ai.py move_3d, which the game's own actor_tick holds, arm_check, 0xa and 0x1c)
func move_3d(a: Dictionary, others: Array, player: Vector3i) -> int:
	var nx := lo32(s16(int(a["vx"])) + int(a["px"]))
	var ny := lo32(s16(int(a["vy"])) + int(a["py"]))
	var nz := lo32(s16(int(a["vz"])) + int(a["pz"]))
	var r := fly_query(a, nx, ny, nz, others, player)
	if r == 0:
		a["px"] = nx
		a["py"] = ny
		a["pz"] = nz
		return 0
	if fly_query(a, nx, int(a["py"]), int(a["pz"]), others, player) != 0:
		a["vx"] = s16(-int(a["vx"]))
	elif fly_query(a, int(a["px"]), ny, int(a["pz"]), others, player) != 0:
		a["vy"] = s16(-int(a["vy"]))
	elif fly_query(a, int(a["px"]), int(a["py"]), nz, others, player) != 0:
		a["vz"] = s16(-int(a["vz"]))
	return r


# @orig game:0x8004c068 kind_behaviour_with_op  status:verified -- 300 of 300 calls of the game's own (tools/routines.py), sixteen slots at random with an empty one among them or none, the opcode asked past a byte now and then: its low byte is what is sought (andi)
static func with_op(kind: Dictionary, op: int) -> Variant:
	op &= 0xFF
	for rec in kind["behaviours"]:
		if int(rec[0]) == op:
			return rec
	return null


# @port helper -- a word's low 32 bits, signed: what mflo and addu leave
static func lo32(v: int) -> int:
	v &= 0xFFFFFFFF
	return v - 0x100000000 if v & 0x80000000 else v


# The level's entry 17 (level_hooks + 0x44), which actor_tick hands every
# opcode it has no arm for: jr $ra on 26 levels. On levels 25 and 27 it runs
# opcode 0x85 -- the same code but for the fade's step, 0x400 on 25 and 0x40
# on 27: from +0x16 -0x2ee0 and the blend 0x32 it fades in while the clock
# runs, walking at the player at +0xc or, after a knock, driving straight
# away, turning about at the next; past 0x5000 (the squares against
# 0x19000000) or at the clock's end it comes on, +0xc a frame straight at
# the player besides and the fade flickering, until within +0x14; then it
# fades out and, faded under 0x401 at the clock's end, finishes with the
# blend 0x37. Braking by the kind's +3 after each. tools/ai.py entry17.
# @orig game:0x80052bf8 actor_tick+0x2b50  status:verified -- the escape into the level's entry 17 (level_hooks + 0x44); levels 25's and 27's own (0x801e87a0, 0x801e86f0) written out here, as tools/ai.py entry17, which the game's actor_tick and the overlays hold (arm_check, levels 25 and 27: 6223 of 6223 frames of 0x85); jr $ra on the rest
func entry17(a: Dictionary, kind: Dictionary, player: Vector3i, others: Array) -> void:
	if not (level == 25 or level == 27) or int(a["op"]) != 0x85:
		return
	var raw: Array = a["rec"]
	var step := 0x400 if level == 25 else 0x40
	if int(a["phase"]) == 0:
		a["phase"] = 0xF0
		a["fade"] = (-0x2EE0) & 0xFFFF
		a["b14"] = 0x32
		a["sub"] = 0
		a["c74"] = 0
		a["clock"] = 0
		a["b13"] = 7
		start_anim(a, int(raw[1]))
	var dx := lo32(player.x - int(a["px"]))
	var dz := lo32(player.z - int(a["pz"]))
	var ang := s16(coll.ratan2(dz, dx))
	var speed := u16f(raw, 0xC)
	var fx := lo32(speed * coll.game_cos(ang)) >> 12
	var fz := lo32(speed * coll.game_sin(ang)) >> 12
	var brg := coll.vec_angle(dx, dz)
	a["aim"] = s16(brg)
	var got := 0
	deep -= 0x48                        # the level's routine's own frame
	if s16(int(a.get("c74", 0))) == 0:
		got = walk_to(a, s16(brg), speed, u16f(raw, 0xE), int(kind["accel"]),
			int(kind["turn_accel"]), 5, others, player)
	else:
		got = drive(a, s16(brg) + 0x800, speed, int(kind["accel"]), 5, others, player)
	deep += 0x48
	if got != 0:
		a["c74"] = 1 if s16(int(a.get("c74", 0))) == 0 else 0
	var d2 := lo32(lo32(dx * dx) + lo32(dz * dz))
	var r2 := lo32(u16f(raw, 0x14) * u16f(raw, 0x14))
	var s := s16(int(a["sub"]))
	if s == 0:
		var f := s16(int(a["fade"]))
		a["fade"] = (f + step) & 0xFFFF if f < 0xFFF else 0xFFF
		clock(a, u16f(raw, 8))
		if 0x19000000 < d2 or int(a["clock"]) >= 0xFFF:
			a["sub"] = 1
			a["clock"] = 0
	elif s == 1:
		clock(a, u16f(raw, 8))
		a["px"] = lo32(int(a["px"]) + fx)
		a["pz"] = lo32(int(a["pz"]) + fz)
		a["fade"] = (int(a["fade"]) - 0x100 + (int(rand.call()) >> 6)) & 0xFFFF
		if d2 < r2 or int(a["clock"]) >= 0xFFF:
			a["sub"] = 2
			a["clock"] = 0
	elif s == 2:
		clock(a, u16f(raw, 8))
		a["fade"] = (int(a["fade"]) - step) & 0xFFFF
		if int(a["clock"]) >= 0xFFF and s16(int(a["fade"])) < 0x401:
			a["b14"] = 0x37
			a["b13"] = 0
			a["fade"] = 0x800
			deep -= 0x48
			finish(a, kind, player)
			deep += 0x48
	else:
		return
	_deeper(0x48, brake.bind(a, int(kind["accel"]), 0xA, others, player))


# actor_tick before its switch: the running record's sound -- at +0xa's time
# on the clock (mode 0), on the frames a count picks (0x4000: the slot, the
# frame), or a roll (0x8000) -- through actor_step_sound, whose note is a
# roll too, left on the creature as "heard" for actors.gd to play; a record
# of 0x15 only in its sub 2. Then the flash of flag 0x200000 while the kind
# has a hit (op 2): +0x84 steps it, +0x16 up by 0x200 to 0xfff and down,
# then the tint taken off and the flag cleared.
# @orig game:0x80050114 actor_tick+0x6c  status:verified -- the sound's three modes and the flash, as tools/ai.py _head, which the game's own holds (arm_check): the creature's fields, rand and every sound of every frame call for call against the game's own loop, 54 556 of 54 556 frames over 28 levels; framecheck.gd _heard (tools/worldframe.py); the note's roll is KFSound.step_note's
func _head(a: Dictionary, kind: Dictionary, raw: Array) -> void:
	if int(raw[4]) != 0xFF and not (int(raw[0]) == 0x15 and s16(int(a["sub"])) != 2):
		var t := u16f(raw, 0xA) & 0x3FFF
		var mode := u16f(raw, 0xA) & 0xC000
		var fire := false
		if mode == 0:
			fire = clock_passed(a, t)
		elif mode == 0x4000 and t != 0:
			fire = count % t == ((t * index) / 3) % t
		elif mode == 0x8000:
			fire = (int(rand.call()) >> 3) < t
		if fire:
			var sc: Array = a.get("scale3", [int(kind.get("scale", 0x1000))])
			var note := KFSound.step_note({"rand": rand, "calls": []},
				int(sc[1] if sc.size() > 1 else sc[0]))
			if not a.has("heard"):
				a["heard"] = []
			a["heard"].append([int(raw[4]), note, [int(a["px"]), int(a["py"]), int(a["pz"])]])      # where it stands, before its arm moves it
			if hear.is_valid():
				hear.call(a)
	if int(a.get("eflags", 0)) & 0x200000:
		var r2: Variant = with_op(kind, 2)
		if r2 != null:
			var st := int(a.get("b84", 0))
			if st == 0:
				a["b14"] = 0x3B
				a["fade"] = 0
				a["b84"] = 1
				a["b13"] = (int(a.get("b13", 0)) & 0xF8) | int(r2[0xE])
			elif st == 1:
				a["fade"] = (int(a.get("fade", 0)) + 0x200) & 0xFFFF
				if s16(int(a["fade"])) >= 0x1000:
					a["fade"] = 0xFFF
					a["b84"] = 2
			elif st == 2:
				a["fade"] = (int(a.get("fade", 0)) - 0x200) & 0xFFFF
				if s16(int(a["fade"])) < 0:
					a["fade"] = 0
					a["b84"] = 3
			elif st == 3:
				_untint(a, kind)
				a["eflags"] = int(a["eflags"]) & ~0x200000


# -- the fliers -------------------------------------------------------------------

# collide_at_cell as a flier asks it at its home: the nearest surface on the
# floor `layer` picks, from that floor's base. The selftest stands it in.
var cell_floor: Callable


# @port helper -- collide_at_cell through KFCollision.at_cell (held to the game's own there), at the radius and height the flier hands it; the self-test stands it in
func _cell_floor(layer: int, x: int, z: int, r: int, h: int) -> int:
	if cell_floor.is_valid():
		return int(cell_floor.call(layer, x, z, r, h))
	return coll.at_cell(layer, x, z, r, h)


# collide_query as sub_8004ec08 asks it of a flier's next height: the tiles at
# its radius and height, the fence, the creatures and the player; not 0 is no.
# @orig game:0x80033f38 collide_query  status:verified -- a creature's 0x93 at a height of its own, through _query (its checks)
func fly_query(a: Dictionary, x: int, y: int, z: int, others: Array, player: Vector3i) -> int:
	var keep := int(a["py"])
	a["py"] = y
	var q := _query(a, x, z, others, player)
	a["py"] = keep
	return int(q["mask"])


# @orig game:0x80016928 vec_scale  status:verified -- 300 of 300 calls of the game's own, the three halfwords it writes back in place (tools/routines.py)
static func vec_scale(k: int, v: Array) -> Array:
	return [s16((s16(int(v[0])) * s16(k)) >> 12), s16((s16(int(v[1])) * s16(k)) >> 12),
		s16((s16(int(v[2])) * s16(k)) >> 12)]


# @orig game:0x80015f18 angle_approach  status:verified -- 300 of 300 calls of the game's own, the steps 0x32 and 0xa0 the callers take among them (tools/routines.py); the copy tools/chests.py approach_angle is
static func angle_approach(a: int, b: int, step: int) -> int:
	a &= 0xFFF
	b &= 0xFFF
	if a == b:
		return b
	if a < b:
		if b - a < 0x801:
			var n := s16(a + step)
			return b if b < n else n
		var n2 := (a - step) & 0xFFF
		if n2 < 0x800:
			return n2
		return n2 if b < n2 else b
	if a - b < 0x801:
		var n3 := s16(a - step)
		return b if n3 < b else n3
	var n4 := (a + step) & 0xFFF
	if n4 >= 0x801:
		return n4
	return n4 if n4 < b else b


# The velocity, all three axes, towards `speed` along the direction of the
# pitch (+0x40) and yaw by `accel` along the same; actor_move_horizontal for
# the ground plane (1 if it answers other than 0), then the height by the
# vertical velocity unless collide_query says no there (2).
# @orig game:0x8004ec08 sub_8004ec08  status:verified -- its own code, actor_move_horizontal and collide_query stood in for, each answering a strewn word: tools/routines.py flier_cases, 200 of 200 calls of the game's own -- the three velocities, the height, the move's flags, the query's place, the answer; the self-test (and tools/ai.py fly_move, arm_check)
func fly_move(a: Dictionary, speed: int, accel: int, flags: int, others: Array,
		player: Vector3i) -> int:
	var d := coll.direction_from_angles(int(a.get("pitch", 0)), int(a["ry"]))
	var dv := [d[0], d[1], d[2]]
	var t := vec_scale(speed, dv)
	var st := vec_scale(accel, dv)
	a["vx"] = s16(approach(s16(int(a["vx"])), t[0], st[0]))
	a["vy"] = s16(approach(s16(int(a["vy"])), t[1], st[1]))
	a["vz"] = s16(approach(s16(int(a["vz"])), t[2], st[2]))
	var r := _deeper(0x40, move_horizontal.bind(a, flags, others, player))
	var got := 1 if lo32(r) != 0 else 0      # sltu: any answer but 0
	var ny := lo32(s16(int(a["vy"])) + int(a["py"]))
	if fly_query(a, int(a["px"]), ny, int(a["pz"]), others, player) == 0:
		a["py"] = ny
	else:
		got |= 2
	return got


# The yaw turned towards target's second angle, the pitch towards its first
# by 8, and fly_move.
# @orig game:0x8004ed50 sub_8004ed50  status:verified -- actor_turn, the pitch by 8 and sub_8004ec08, the move and the query stood in for: tools/routines.py flier_cases, 200 of 200 calls of the game's own; the self-test (and tools/ai.py fly_to, arm_check)
func fly_to(a: Dictionary, target: Array, speed: int, most: int, accel: int, turn_accel: int,
		flags: int, others: Array, player: Vector3i) -> int:
	turn(a, s16(int(target[1])), most, turn_accel)
	a["pitch"] = s16(angle_approach(s16(int(a.get("pitch", 0))), s16(int(target[0])), 8))
	return _deeper(0x28, fly_move.bind(a, speed, accel, flags, others, player))


# The animation by how the flier turns and climbs: left or right by the
# turn's sign, climbing or diving when the vertical velocity (past 10 either
# way) is more than the turn; the base one looping and switched at the loop's
# end, the others run to the half and then to their end before the next.
# @orig game:0x8004f008 sub_8004f008  status:verified -- tools/routines.py fly_anim_cases, 600 of 600 calls of the game's own over a creature's strewn turn, climb, animation, clock and step and the five animations and the rate handed it; the self-test (and tools/ai.py fly_anim, which the game's own actor_tick holds, arm_check)
static func fly_anim(a: Dictionary, base: int, left: int, right: int, climb: int, dive: int,
		rate: int) -> void:
	var want := base
	var t := 0
	var tr := s16(int(a["turn"]))
	if tr > 0:
		want = right
		t = tr
	elif tr < 0:
		want = left
		t = -tr
	var vy := s16(int(a["vy"]))
	if vy >= 0xB:
		if t < vy:
			want = climb
	elif vy < 0xA and t < -vy:
		want = dive
	rate = s16(rate)
	var an := int(a["anim"])
	if an == base:
		clock_loop(a, rate)
		if clock_passed(a, 0):
			set_anim(a, want & 0xFF)
	elif an == left or an == right or an == climb or an == dive:
		if int(a["clock"]) < 0x800:
			clock(a, rate)
		elif want != an:
			clock(a, rate)
			if not int(a["clock"]) < 0xFFF:
				start_anim(a, want & 0xFF)


# Opcodes 0xc and 0x10: a flier about its home. Coming in (phase 0xf1, which
# lets it be chosen out of): its cruising height +0x78 the placement's +0x26
# over collide_at_cell at home, the angles it steers by (+0x72 the pitch,
# +0x74 the yaw), +0x76 0, flying state 0x60. Then fly_to them at +0xc; a roll
# of +0x13 or a knock picks a new yaw, one or a climb refused a new pitch;
# kept within +0x10 of the cruising height by +0x12 on the vertical velocity.
# @orig game:0x80050978 actor_tick+0x8d0  status:verified -- opcodes 0xc and 0x10's arm: through the world's frames on the levels that have fliers, 9, 21, 22 and 23, 3700 of 3700 (tools/worldframe.py --only creature, fight and spell), a pitch off by 8 caught there; 0x10, which no level's creature has, by tools/ai.py's alone, which the game's own holds (arm_check)
func _hover(a: Dictionary, kind: Dictionary, raw: Array, player: Vector3i, others: Array) -> void:
	var got := 0
	if int(a["phase"]) == 0:
		a["phase"] = 0xF1
		a["c76"] = 0
		a["c74"] = 0
		a["n72"] = 0
		var x := (int(a.get("cx", 0)) << 11) + s16(int(a.get("fx", 0)))
		var z := (int(a.get("cz", 0)) << 11) + s16(int(a.get("fz", 0)))
		var f := _cell_floor(int(a.get("layer", 0)), x, z, int(a["radius"]), int(a["height"]))
		a["c78"] = (int(a.get("h", 0)) + f) & 0xFFFF
		set_anim(a, int(raw[1]))
		a["vst"] = 0x60
		got = 3
	else:
		got = fly_to(a, [int(a["n72"]), int(a.get("c74", 0))], u16f(raw, 0xC), u16f(raw, 0xE),
			int(kind["accel"]), int(kind["turn_accel"]), 0x11, others, player)
		if (int(rand.call()) >> 5) < int(raw[0x13]):
			got |= 1
		if (int(rand.call()) >> 5) < int(raw[0x13]):
			got |= 2
		var cruise := s16(int(a.get("c78", 0)))
		var band := u16f(raw, 0x10)
		if cruise + band < int(a["py"]):
			a["vy"] = s16(int(a["vy"]) - int(raw[0x12]))
		elif int(a["py"]) < cruise - band:
			a["vy"] = s16(int(raw[0x12]) + int(a["vy"]))
	if got & 1:
		a["c74"] = int(rand.call()) >> 3
	if got & 2:
		a["n72"] = s16((int(rand.call()) >> 5) - 0x200)
	if int(a["op"]) == 0x10:
		fly_anim(a, int(raw[1]), int(raw[0x14]), int(raw[0x15]), int(raw[0x16]), int(raw[0x17]),
			u16f(raw, 8))
	else:
		clock_loop(a, s16f(raw, 8))


# Opcodes 0xd and 0x11: a flier at the player. The angles to the player's eye
# (0x640 above the feet) at +0x72..+0x76, the pitch held to 0x200 below the
# level (0xe00 past 0xe00); farther than +0x16 it may be chosen out of (phase
# 0xf1) and closes in, nearer than +0x14 it turns away (+0x70 1, phase 0xf0):
# pitch -0x200, the yaw +0x800 off.
# @orig game:0x80050cf4 actor_tick+0xc4c  status:verified -- opcodes 0xd and 0x11's arm: through the world's frames on levels 9, 21, 22 and 23, 3700 of 3700 (tools/worldframe.py --only creature, fight and spell), a yaw off by 8 and a speed off by 1 caught there; 0x11, which no level's creature has, by tools/ai.py's alone, which the game's own holds (arm_check)
func _swoop(a: Dictionary, kind: Dictionary, raw: Array, player: Vector3i, others: Array) -> void:
	if int(a["phase"]) == 0:
		a["phase"] = 0xF0
		set_anim(a, int(raw[1]))
		a["sub"] = 0
	var dx := lo32(player.x - int(a["px"]))
	var dy := lo32(player.y - int(a["py"]) - 0x640)
	var dz := lo32(player.z - int(a["pz"]))
	var d := coll.vec_length_3d(dx, dy, dz)
	var ang := coll.vec_to_angles(dx, dy, dz)
	a["n72"] = s16(int(ang[0]))
	a["c74"] = s16(int(ang[1]))
	a["c76"] = s16(int(ang[2]))
	var p := s16(int(a["n72"]))
	if not p < 0xE01:
		a["n72"] = 0xE00
	elif not p < 0x201:
		a["n72"] = 0x200
	if not d < u16f(raw, 0x16):
		a["sub"] = 0
		a["phase"] = 0xF1
	elif not u16f(raw, 0x14) < d:
		a["sub"] = 1
		a["phase"] = 0xF0
	var target := [int(a["n72"]), int(a["c74"])]
	if s16(int(a["sub"])) != 0:
		target = [-0x200, (int(a["c74"]) + 0x800) & 0xFFFF]
	fly_to(a, target, u16f(raw, 0xC), u16f(raw, 0xE), int(kind["accel"]),
		int(kind["turn_accel"]), 0x11, others, player)
	if int(a["op"]) == 0x11:
		fly_anim(a, int(raw[1]), int(raw[0x18]), int(raw[0x19]), int(raw[0x1A]), int(raw[0x1B]),
			u16f(raw, 8))
	else:
		clock_loop(a, s16f(raw, 8))


# The tint taken off: the blend the creature wakes with -- 0x3e for a model
# under 0x32, else 0x37 -- its +0x13 by flag 0x80, +0x16 0x800.
# @orig game:0x80050534 actor_tick+0x48c  status:verified -- a flinch's end; the death's and the flash's are the same lines: tools/routines.py tint_cases, 200 of 200 runs of the game's own stretch to 0x80050588 over strewn model bytes (the kind's, as actor_copy_kind puts it in +1), flags and light bytes; the self-test
static func _untint(a: Dictionary, kind: Dictionary) -> void:
	a["b14"] = 0x3E if int(kind.get("model_byte", 0)) < 0x32 else 0x37
	if int(a.get("eflags", 0)) & 0x80:
		a["b13"] = int(a.get("b13", 0)) | 7
	else:
		a["b13"] = int(a.get("b13", 0)) & 0xFB
	a["fade"] = 0x800


# The fading a death and 0x1f share: the first frame the blend 0x32 and +0x16
# 0x400, then +0x16 up by 0xc0 a frame while under 0x1000, 0x1000 once there.
# @orig game:0x80052b24 actor_tick+0x2a7c  status:verified -- the fading, a label inside actor_tick, its first frame and the next (0x80052b50): tools/routines.py tint_cases, 400 of 400 runs of the game's own stretches to 0x80052bd0 over strewn light bytes, the fade about 0x1000; the self-test
static func _fade_out(a: Dictionary, first: bool) -> void:
	if first:
		a["b14"] = 0x32
		a["fade"] = 0x400
		a["b13"] = (int(a.get("b13", 0)) & 7) | 5
	else:
		var f := s16(int(a.get("fade", 0)))
		a["fade"] = (f + 0xC0) & 0xFFFF if f < 0x1000 else 0x1000


# The tail every arm comes to: a part that follows its leader (+0x28 & 0x10)
# goes where its leader puts it (follow); else the vertical move unless +0x28
# has 0x10000.
# @orig game:0x80052c14 actor_tick+0x2b6c  status:verified 1280/1280 -- tools/actorframe.py, the game's own actor_tick_driver whole (the self-test's the creatures' frames:): the follower's branch (follow) and the vertical move by the flags; not the grid_mark at the end, which actors.gd's solid() stands in for
func _tail(a: Dictionary, kind: Dictionary, player := Vector3i.ZERO, others := []) -> void:
	var f := int(a.get("eflags", 0))
	if f & 0x10:
		var lead = leader_of.call(a) if leader_of.is_valid() else null
		if lead != null:
			follow(a, lead, kind, player)
	elif not f & 0x10000:
		var crushed := move_vertical(a, kind, others, player)
		if not crushed.is_empty():
			a["crushed"] = crushed


# The leader of a part (the slot its +0x22 names, which actor_select puts in
# actor_leader), and the offset of a creature's vertex off its place
# (actor_vertex_point): actors.gd's.
var leader_of: Callable
var vertex_point: Callable
# What an arm does to the world where it does it, before the creature brakes
# and moves on: launch(a, kind, the volley's entries) actor_animation_effects,
# deal_blow(a, its arguments) actor_blow -- actors.gd's. Unset, the tick hands
# them back ("fired", its answer) for whoever asked.
# bury(a, whether the level's entry 19 is asked) the death branch, which puts
# a body home before the brake and the tail move it on.
var launch: Callable
var deal_blow: Callable
var bury: Callable


# A creature gone in its arm: the death branch where the game has it, before
# the brake -- actors.gd's `bury` -- or, unset, "retire" or "vanish" for
# whoever asked.
# @port helper -- calls bury where actor_tick's arms reach 0x80052b7c
func _gone(a: Dictionary, how: String) -> void:
	if bury.is_valid():
		bury.call(a, how == "retire")
	else:
		a[how] = true


# actor_tick's tail for a part (0x80052c28). Category 3: its floor 0, so it
# is never drawn; with its leader not awake it goes dormant itself, with its
# leader dying it dies too (op 3, phase 0xf0, +0x70 0x63); else placed. Any
# other: its leader's floor; with the leader awake placed, else let go --
# +0x28 loses 0x10 and gains 0x100, collide_query(its place, radius, height,
# 0x81): the player in the way moves it 0x320 + its radius along x, a tile
# gives +0x28 0x400 (a fall), +0x28 0x200 switches it to its op 3 -- and the
# leader's velocity. Placed: the leader's pitch and roll (+0x40, +0x44, not
# its yaw) and the place leader + actor_vertex_point(leader, +0x24) less the
# kind's SVECTOR at +0xc turned by the leader's three angles. On the disc
# the parts are level 3's kind 11, category 3, each at vertex 134 of a kind
# 10, its offset 0. The vertex's turn leaves its matrix's last entry on the
# stack where move_vertical's `left` is, and the part's record after it.
# @orig game:0x80052c28 actor_tick+0x2b80  status:verified -- tools/ai.py follow, which the game's own tail holds (tail_check, over every snapshot); the self-test this to it; the let-go branch's collide_query is _query's tiles and player
func follow(a: Dictionary, lead: Dictionary, kind: Dictionary, player: Vector3i) -> void:
	if int(a["cat"]) == 3:
		a["floor"] = 0
		if int(lead["st"]) != 1:
			a["dormant"] = true             # +9 0: actors.gd's _state
			return
		if int(lead.get("op", 0)) == 3:
			a["op"] = 3
			a["phase"] = 0xF0
			a["sub"] = 0x63
			return
	else:
		a["floor"] = int(lead.get("floor", 0))
		if int(lead["st"]) != 1:
			a["eflags"] = (int(a.get("eflags", 0)) & ~0x10) | 0x100
			var q := let_go_query(a, player)
			if q & 0x80:
				a["px"] = lo32(int(a["px"]) + 0x320 + int(a["radius"]))
			if q & 0xF:
				a["eflags"] = int(a["eflags"]) | 0x400
			if int(a["eflags"]) & 0x200:
				switch_op(a, kind, 3)
			a["vx"] = int(lead.get("vx", 0))
			a["vy"] = int(lead.get("vy", 0))
			a["vz"] = int(lead.get("vz", 0))
			return
	a["pitch"] = int(lead.get("pitch", 0))
	a["roll"] = int(lead.get("roll", 0))
	var o: Array = kind.get("offset", [0, 0, 0])
	var off := KFWeapon.vec_rotate(coll, int(a["pitch"]) & 0xFFFF, int(lead["ry"]) & 0xFFFF,
		int(a["roll"]) & 0xFFFF, [int(o[0]), int(o[1]), int(o[2])])
	var vp: Array = vertex_point.call(lead, s16(int(a.get("fx", 0)))) if vertex_point.is_valid() \
		else [0, 0, 0]
	left = [KFLight.matrix_from_angles(coll, int(lead.get("pitch", 0)), int(lead["ry"]) + 0x800,
		int(lead.get("roll", 0)))[8], 0x80185DA8 + 0x88 * int(a.get("slot", 0))]
	a["px"] = lo32(int(lead["px"]) + int(vp[0]) - int(off[0]))
	a["py"] = lo32(int(lead["py"]) + int(vp[1]) - int(off[1]))
	a["pz"] = lo32(int(lead["pz"]) + int(vp[2]) - int(off[2]))


# actor_switch_op: the kind's first behaviour with that opcode switched in.
# @orig game:0x8004c0b0 actor_switch_op  status:verified -- tools/routines.py switch_op_cases, 300 of 300 calls of the game's own over a kind's sixteen slots of strewn opcodes and the opcode asked, past a byte now and then; the self-test
func switch_op(a: Dictionary, kind: Dictionary, op: int) -> void:
	switch_to(a, with_op(kind, op))


# collide_query(x, y, z, radius, height, 0x81) as the let-go part asks it:
# the tiles (1) and the player (0x80).
# @orig game:0x80033f38 collide_query  status:verified -- mask 0x81, the tiles and the player, no fence (2) asked (tools/routines.py let_go_cases, 600 of 600 of the game's own over level 0's cells, the player about and a mark more now and then; the self-test)
func let_go_query(a: Dictionary, player: Vector3i) -> int:
	var keep_r := coll.radius
	var keep_b := coll.body
	coll.radius = int(a["radius"])
	coll.body = int(a["height"])
	var q := coll.query(int(a["px"]), int(a["py"]), int(a["pz"]))
	coll.radius = keep_r
	coll.body = keep_b
	var m := int(q["mask"]) & 0xF
	if _marked(a, int(a["px"]) >> 11, int(a["pz"]) >> 11, [], player) and coll.in_range(player.x, player.y, player.z, int(a["px"]), int(a["py"]), int(a["pz"]),
			0x320 + int(a["radius"]), 0x6A4, a["height"]) != -1:
		m |= 0x80
	return m


# What a dying creature leaves when its clock crosses 0x800: the gold -- its
# kind's +0x30 and the spread, two rolls made whatever the gold -- when it
# comes to more than 0, and a thing: for categories 0 and 4 the dying
# behaviour's +0xc if not 0xff and rand() >> 7 is under its +0xd, for
# category 1 the one it was placed with (+0xb). tools/ai.py drops.
# @orig game:0x800506c0 actor_tick+0x618  status:verified -- the gold (random_spread, spawn_gold) and the thing (spawn_thing), as drops for loot.gd to make: through the world's fights, 6616 of 6616 frames over 12 levels (tools/worldframe.py --only fight and spell), either left out caught there by the object table; the dying behaviour's own thing (+0xc) by tools/ai.py's replay, 336 of 336 dying frames with the rolls in
func drops(a: Dictionary, kind: Dictionary, raw: Array) -> Array:
	var out := []
	var g := int(kind.get("gold", 0))
	var amount := (g + random_spread(g, rand)) & 0xFFFF
	if amount != 0:
		var ang := (int(rand.call()) >> 3) & 0xFFFF
		out.append({"type": 0x95, "amount": amount, "ring": 0x15E,
			"pos": [int(a["px"]) + ((600 * coll.game_sin(ang)) >> 12),
				int(a["py"]) - (int(a["height"]) >> 1),
				int(a["pz"]) + ((600 * coll.game_cos(ang)) >> 12)],
			"yaw": (int(rand.call()) >> 3) & 0xFFFF})
	var cat := int(a.get("cat", 0))
	var thing := -1
	var ring := 0x172                 # what a category-1 creature carried: 370 up
	if cat == 0 or cat == 4:
		if int(raw[0xC]) != 0xFF and (int(rand.call()) >> 7) < int(raw[0xD]):
			thing = int(raw[0xC])
			ring = 0x168              # a dying behaviour's: 360 up
	elif cat == 1 and int(a.get("b6", 0xFF)) != 0xFF:
		thing = int(a["b6"])
	if thing >= 0:
		out.append({"type": thing, "amount": 0, "ring": ring,
			"pos": [int(a["px"]), int(a["py"]) - (int(a["height"]) >> 1), int(a["pz"])],
			"yaw": (int(rand.call()) >> 3) & 0xFFFF})
	return out


# @orig game:0x80051cf8 actor_tick+0x1c50  status:verified 1280/1280 -- tools/actorframe.py, the game's own actor_tick_driver whole (the self-test's the creatures' frames:): the tail the arms share: clock at 0xfff, actor_finish
func _done(a: Dictionary, kind: Dictionary, player: Vector3i) -> void:
	if int(a["clock"]) >= 0xFFF:
		finish(a, kind, player)


# @orig game:0x8005205c actor_tick+0x1fb4  status:verified 1280/1280 -- tools/actorframe.py, the game's own actor_tick_driver whole (the self-test's the creatures' frames:), 3578 frames of a creature on it: opcode 6's arm
func _burrowed(a: Dictionary, kind: Dictionary, raw: Array, player: Vector3i,
		others: Array, dist: int) -> void:
	if int(a["phase"]) == 0:
		a["phase"] = 0xF0
		a["sub"] = 0
		start_anim(a, int(raw[1]))
		a["radius"] = u16f(raw, 0x16)
		a["height"] = u16f(raw, 0x18)
		if u16f(raw, 0xE) != 0:
			a["aim"] = int(rand.call()) >> 3
	match int(a["sub"]):
		0:
			clock_loop(a, s16f(raw, 8))
			if dist < u16f(raw, 0xC) and not int(a["clock"]) < 0xFFF - u16f(raw, 8):
				a["sub"] = 2
				a["clock"] = 0
				start_anim(a, int(raw[0x1A]))
			var hit := walk_to(a, s16(a["aim"]), u16f(raw, 0xE), u16f(raw, 0x10),
				int(kind["accel"]), int(kind["turn_accel"]), 5, others, player)
			if hit != 0 or (int(rand.call()) >> 5) < int(raw[0x1C]):
				a["aim"] = int(rand.call()) >> 3
		2:
			clock(a, s16f(raw, 8))
			a["radius"] = lerp_fixed(u16f(raw, 0x16), int(kind["radius"]), int(a["clock"]))
			a["height"] = lerp_fixed(u16f(raw, 0x18), int(kind["height"]), int(a["clock"]))
			if not int(a["clock"]) < 0xFFF:
				a["radius"] = kind["radius"]
				a["height"] = kind["height"]
				a["sub"] = 3
				a["n72"] = u16f(raw, 0x12)
			elif not int(a["clock"]) < u16f(raw, 0x14):
				# 0x80052240: from +0x14 of the clock it walks out as it rises
				walk_to(a, s16(int(a["aim"])), u16f(raw, 0xE), 0, 0xFF, 0, 5, others, player)
		3:
			# 0x80052284: walk_to the aim, most 0 and turn accel 0 -- a rate it
			# has still turns it while the aim is behind
			walk_to(a, s16(int(a["aim"])), u16f(raw, 0xE), 0, 0xFF, 0, 5, others, player)
			a["n72"] = s16(int(a["n72"]) - 1)
			if int(a["n72"]) == -1:
				finish(a, kind, player)
			clock(a, int(raw[0x1B]))


# @port helper -- a halfword of a volley's list, 0 past the record's end
static func _word(raw: Array, k: int) -> int:
	return u16f(raw, 0x1A + 2 * k) if 0x1A + 2 * k + 1 < raw.size() else 0


# The list at a volley record's +0x1a from +0x72 (0x80052484): the entries to
# fire -- a vertex of the creature's model each, for level 0's records; 0x8000
# goes back to the start, 0x8001 n sets how many, 0x8003 n skips n, and the
# three-argument 0x8002 and 0x8004 are passed on as [code, a, b, c]. Each
# carries last the word further down the list that the arms 0x55 and 0x76
# read through the pointer actor_animation_effects is handed: a plain
# entry's at the entry + the entries left less one, two on; an 0x8002's two
# after its three (0x8004's is the stack's, 0 here). An 0x8002's three are
# signed, an 0x8004's not. +0x72 goes on by one an entry, two for 0x8001
# and four for 0x8002 and 0x8004, but by one alone for an 0x8003 and the
# words it skips: the next volley reads from there.
# @orig game:0x80052484 actor_tick+0x23dc  status:verified -- a label inside actor_tick: tools/routines.py volley_cases, 300 of 300 runs of the game's own stretch to 0x800525e0 with actor_animation_effects stood in for, over strewn lists of every entry; the self-test (and tools/effects.py volley)
static func volley(raw: Array, a: Dictionary) -> Array:
	var fired := []
	var left := 1
	var n := int(a.get("n72", 0)) & 0xFFFF   # +0x72 as each entry takes it (lhu) and puts it back
	var i := s16(n)                          # where the list is read, off +0x72 once (lh)
	var guard := 0
	while left > 0 and guard < 0x1000:
		guard += 1
		var e := u16f(raw, 0x1A + 2 * i)
		i += 1
		var n0 := n
		n = (n0 + 1) & 0xFFFF
		if e == 0x8000:
			i = 0
			n = 0
		elif e == 0x8001:
			left = u16f(raw, 0x1A + 2 * i)
			i += 1
			n = (n0 + 2) & 0xFFFF
		elif e == 0x8003:
			i += 1 + u16f(raw, 0x1A + 2 * i)   # read on past them; +0x72 counts the 0x8003 alone
		elif e == 0x8002:
			fired.append([e, s16f(raw, 0x1A + 2 * i), s16f(raw, 0x1C + 2 * i), s16f(raw, 0x1E + 2 * i),
				_word(raw, i + 5)])
			i += 3
			n = (n0 + 4) & 0xFFFF
			left -= 1
		elif e == 0x8004:
			# handed on as they are (lhu), where 0x8002's are sign-extended
			fired.append([e, u16f(raw, 0x1A + 2 * i), u16f(raw, 0x1C + 2 * i), u16f(raw, 0x1E + 2 * i), 0])
			i += 3
			n = (n0 + 4) & 0xFFFF
			left -= 1
		else:
			fired.append([e, _word(raw, i + left + 1)])
			left -= 1
	a["n72"] = n
	return fired


# What actor_wake leaves, with the entrance behaviour switched in: the
# animation, its clock, the vertical state, the opcode, the velocities and
# the turn 0, the phase 0xff and no record, and the light it is drawn with --
# the second class (+0x14) 0x3e for a model under 0x32, else 0x37, half of
# the way (+0x16 0x800), +0x13 0 or, for flag 0x80, with 7 (0x8004b6f0). The
# opcode before, the clock's step, the aim and the behaviour's own state
# (+0x70, +0x72) are left as they were -- 0 for a creature the port has not
# woken before.
# @orig game:0x8004b698 actor_wake  status:verified -- the fields cleared and the light's three bytes: tools/routines.py wake_cases, 300 of 300 calls of the game's own with rand and grid_mark stood in for, over a creature whose every field it might touch is strewn, and its kind's; the self-test. Its copy of the kind is actortable.gd copy_kind's, its random yaw actors.gd _spawn's rand, its +0x11 0 a byte the port does not keep; the cells it marks (grid_mark +1) are worked out where they are asked, actors.gd marks_cell over where each awake creature stands, since the port keeps no unmarking as a creature moves -- not written into KFGrid
# With `entry` actor_activate's entrance after it, which a part (category 3
# or 4) does not take; true when an entrance was switched in -- with none,
# actor_activate picks at once (actors.gd _woken).
# @orig game:0x8004c3f8 actor_activate+0x208  status:verified 1280/1280 -- tools/actorframe.py, the game's own actor_tick_driver whole (the self-test's the creatures' frames:): the entrance behaviour switched in
static func wake(a: Dictionary, kind: Dictionary, entry := true) -> bool:
	for k in ["vx", "vz", "vy", "vst", "turn", "op", "anim", "clock"]:
		a[k] = 0
	for k in ["prev", "step", "aim", "sub", "n72", "flee", "cut"]:
		if not a.has(k):
			a[k] = 0
	a["b14"] = 0x3E if int(kind.get("model_byte", 0)) < 0x32 else 0x37
	a["fade"] = 0x800
	a["b13"] = (int(a.get("b13", 0)) | 7) if int(a.get("eflags", 0)) & 0x80 else 0
	a["rec"] = null
	a["phase"] = 0xFF
	a["radius"] = kind["radius"]
	a["height"] = kind["height"]
	var rec = entrance(kind) if entry else null
	if rec != null:
		switch_to(a, rec)
	return rec != null
