class_name KFObjects
extends Node
# What an object does, once a frame.
#
# `object_interpreter` (0x80047010) is the third call in every frame and the
# largest routine in the game. It walks all 396 slots of `object_table` and,
# for each one that is in use:
#
#     if record[+4] == 0xff:  skip
#     current_object      = record                    0x80198394
#     current_object_type = type_row(record[+6])      0x80198390
#     if record[+4] < 236:  switch on it              0x8001209c, 236 arms
#
# So **byte +4 is the object's behaviour opcode**, and it is a copy of byte +0
# of its type's row -- the same class `render_walk` draws on. Doors, chests,
# levers, signs and the things that hurt you are one machine.
#
# 236 opcodes through 44 arms, 191 of them sharing the tail. What each arm
# touches is in OBJECTS.md, read off the code by tools/objops.py, and the
# groups below are that reading:
#
#   0x00-0x05, 0x1b     write player_pos and player_speed -- doors that shove
#   0x06-0x08, 0x17,    write the position *and* the facing, and call
#   0xe7, 0xe8          place_player_on_terrain -- teleports (0x57 was read
#                       here too; its arm stamps cells and does neither)
#   0xeb                calls level_load -- the stairs between levels
#   0x51, 0x52, 0x55    call object_set_present -- things that come and go
#   0x60-0x62           call collide_surface -- things that follow the floor
#   0xe0                calls object_trigger
#
# Note on object_set_present, which three of those arms call: it writes the
# *drawn* tile index of the cell -- the layer's +0 -- and not the collision
# shape at +3. An earlier note in this repository said an object's collision is
# a terrain cell. It is not, and nothing here relies on it.
#   0x09, 0x12, 0x16,   a handful of instructions each
#   0x31, 0x56
#
# **The arms are each in their own module** -- the doors in doors.gd, the
# chests and things in loot.gd, the levers, traps, warps, teleports,
# triggers and scenes in theirs, each held to the game's own arm (PORT.md
# lists them under object_interpreter) -- and the small ones here: opcode 9,
# the depth bias of 0xe6 and the fountains' clock of 0x12 and 0x16, which
# loot.gd's frame runs, and 0x31, 0x59, 0x57 and 0x08, which no level places
# (0x11, a pedestal no level places, is pedestals.gd's). The switch is
# `arm_of` and the walk `walk_plan`, both held to the game's own (236 of 236
# opcodes, every level's first frame slot for slot); the arms themselves
# still run group by group in their modules from player.gd's frame (doors.gd
# game_frame, loot.gd objects_frame), not yet driven slot by slot from the
# plan. `tools/objops.py 0x1f` prints an arm.
#
# The class bytes come off the disc, for every level: object_type_table is
# FDAT.T entry 97 at offset 4, behind a length word of 7200 = 300 * 24, and all
# 300 rows match a RAM snapshot byte for byte. tools/objops.py writes them to
# objclass.json.
#
# **An object of type 300 or above has no row**, so no class and no opcode --
# 1424 of the game's 4838 placed objects. 300 is also where model_of_type
# starts adding the level to the model number, which is the same boundary seen
# from the other side.
#
# @exe game

const SLOTS := 396                   # OBJECT_COUNT, 0x18c
const OPCODES := 236                 # OBJECT_OPCODES, 0xec -- the sltiu bound
const SKIP := 0xFF                   # record[+4] == 0xff: the slot is not in use

# The groups OBJECTS.md names, by the opcodes that reach each arm.
const GROUPS := {
	"push_player": [0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x1b],
	"teleport": [0x06, 0x07, 0x08, 0x17, 0x57, 0xe7, 0xe8],
	"change_level": [0xeb],
	"appear": [0x51, 0x52, 0x55],
	"follow_floor": [0x60, 0x61, 0x62],
	"trigger": [0xe0],
}

const MARK_OPS := [0xE6, 0x12, 0x16]  # depth_bias and clock: what loot.gd _marks runs

var klass := {}                      # type id -> its class byte


# @port data -- reads objclass.json, object_type_table's class bytes as tools/objops.py takes them off FDAT entry 97
func load_classes(path := "res://objclass.json") -> bool:
	if not FileAccess.file_exists(path):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		return false
	klass.clear()
	for k in d.get("class", {}).keys():
		klass[int(k)] = int(d["class"][k])
	return not klass.is_empty()


# @port check -- the group OBJECTS.md gives an opcode's arm, for the readout
func group_of(op: int) -> String:
	for name in GROUPS:
		if op in GROUPS[name]:
			return name
	return "shared tail" if op < OPCODES else "out of range"


# The trigger test every door, teleport and switch uses: is the player's own
# cell inside this rectangle? Read off player_in_rect (0x80046884), which
# takes the cells as `player_pos >> 11` and `0x801b25f8 >> 11` -- so the
# rectangle is in cells, not in world units -- and then, unless the height it
# is given is 0x8000, the player's y above it - 0xc80 and not below it + 0x800.
# @orig game:0x80046884 player_in_rect  status:verified -- 600 of 600 calls of the game's own, the height and the 0x8000 that skips it (tools/routines.py)
static func player_in_rect(px: int, pz: int, cx: int, cz: int,
		w: int, h: int, py := 0, y := 0x8000) -> bool:
	var pcx := px >> 11
	var pcz := pz >> 11
	if not (pcx >= cx and pcx < cx + w and pcz >= cz and pcz < cz + h):
		return false
	if y == 0x8000:
		return true
	return not (y + 0x800 < py) and not (py < y - 0xC80)


# The arm object_interpreter's switch sends an opcode to, as its offset from
# the routine's start: the switch at 0x800470bc through the table at
# 0x8001209c, 236 entries to 44 arms. Every opcode with no arm of its own --
# 191 of them -- goes to the level's entry 9 (+0x44a4, the code at the
# end of its overlay: only levels 2's and 7's do anything there), and so
# does an opcode past the table (the sltiu's way, .L334 is that arm); 0xe5
# and 0xe9 straight on to the next slot (+0x44c0).
# @orig game:0x800470bc object_interpreter+0xac  status:verified 236/236 -- tools/routines.py object_dispatch, the game's own table entry for every opcode; the self-test this to it
static func arm_of(op: int) -> int:
	match op:
		0x00: return 0x0CAC        # the double door's leaf the other way (doors.gd double_step)
		0x01: return 0x113C        # the swinging door (doors.gd _step)
		0x02: return 0x05E8        # the gate (doors.gd gate_step)
		0x03: return 0x00B4        # the lift (doors.gd lift_step)
		0x04: return 0x0280
		0x05: return 0x0434
		0x06: return 0x1780        # the chest (loot.gd lid_step)
		0x07: return 0x1950        # the big chest (loot.gd big_step)
		0x08: return 0x1A7C        # the slide (slide)
		0x09: return 0x1C24        # a thing hidden till brought (hide_named)
		0x10: return 0x41C4        # the bob (loot.gd bob_step)
		0x11: return 0x3E24        # the pedestal no level places (pedestals.gd)
		0x12, 0x16: return 0x41F4  # the clock (clock)
		0x17: return 0x146C        # the seal (loot.gd seal_step)
		0x18: return 0x3EA8        # the key's pedestal (loot.gd pedestal_step)
		0x1A: return 0x3FF0        # Orladin's pedestal (loot.gd orladin_step)
		0x1B: return 0x0848        # the double door (doors.gd double_step)
		0x31: return 0x4144        # the spin (spin)
		0x32: return 0x4158        # traps.gd's
		0x51: return 0x2178        # the traps (traps.gd)
		0x52: return 0x2878
		0x53: return 0x1C6C        # the lever (levers.gd lever)
		0x54: return 0x1EBC        # the wall that opens (doors.gd wall_step)
		0x55: return 0x2B30
		0x56: return 0x2FBC        # the tree that falls (levers.gd tree)
		0x57: return 0x2564        # the flash (flash)
		0x58: return 0x3B30        # the slab (levers.gd slab)
		0x59: return 0x3C80        # the block that goes and comes (vanish)
		0x5A: return 0x26A8
		0x5F: return 0x20A8        # the lake (lake.gd arm5f)
		0x60: return 0x4218        # a thing falling (loot.gd fall_step)
		0x61: return 0x42F0
		0x62: return 0x4378
		0xE0: return 0x37E8        # a crossing (crossing.gd fire)
		0xE1: return 0x3858        # a trigger's rectangle (triggers.gd)
		0xE3: return 0x3944        # the zone's sky (sky.gd)
		0xE4: return 0x3998        # a scene's rectangle (scenes.gd)
		0xE5, 0xE9: return 0x44C0  # on to the next slot
		0xE6: return 0x3A50        # the depth bias (depth_bias)
		0xE7: return 0x3110        # the teleport's fade (teleports.gd fade_arm)
		0xE8: return 0x365C        # the teleport (teleports.gd arm)
		0xEA: return 0x35A8        # the warp (warps.gd)
		0xEB: return 0x32D0        # the warp's wrap (warps.gd)
	return 0x44A4                  # the level's entry 9 (lake.gd entry9, loot.gd ichrius_step), past the table too


# object_interpreter's walk over the table as it stands: every slot in turn
# whose +4 is not 0xff, and the arm its opcode goes to (arm_of) -- [slot,
# arm] pairs, the order the frame runs them in.
# @orig game:0x80047054 object_interpreter+0x44  status:verified 28/28 -- tools/routines.py object_walk, the game's own walk over every level's table as its loader leaves it, the first arm each slot reaches, slot for slot; the self-test this to it
static func walk_plan() -> Array:
	var out := []
	for k in KFObjTable.COUNT:
		var op := KFObjTable.u8(k, 4)
		if op == SKIP:
			continue
		out.append([k, arm_of(op)])
	return out


# One frame of the interpreter over whatever the port has placed. It finds each
# object's opcode and its group and returns the tally; it runs no handler,
# because no handler has been checked against the game.
# @orig game:0x80047010 object_interpreter  status:partial -- the walk and the dispatch only, as a tally; the arms are each in their module, not run in the game's slot order, every arm has a copy since 0x08, the last (2026-12-14)
func tick(objects: Array) -> Dictionary:
	var seen := {}
	var n := 0
	for o in objects:
		if n >= SLOTS:
			break
		n += 1
		var op: int = klass.get(int(o.get("type", -1)), SKIP)
		if op == SKIP or op >= OPCODES:
			continue
		var g := group_of(op)
		seen[g] = int(seen.get(g, 0)) + 1
	return seen


# Opcode 9, once: the slot its +0x3a names -- a thing the level puts out of
# sight till something brings it -- hidden (+0 and +0x38 zeroed, unless that
# slot holds nothing, its type 0xff; nothing for a slot of 0xffff), and its
# own opcode 0xff, so that it runs no more. Every class-9 and class-0x15
# record is 0xff by the time anything can look. Over the port's table; a
# slot past it, which no record names, is left (the game would write past
# its table).
# @orig game:0x80048c34 object_interpreter+0x1c24  status:verified -- opcode 9's arm, the game's own over level 0's records of class 9 and 0x15, both records byte for byte (tools/against.py)
static func hide_named(k: int) -> void:
	var t := KFObjTable.u16(k, 0x3A)
	if t != 0xFFFF and t < KFObjTable.COUNT and KFObjTable.u16(t, 6) != 0xFF:
		KFObjTable.put(t, 0, 1, 0)
		KFObjTable.put(t, 0x38, 1, 0)
	KFObjTable.put(k, 4, 1, 0xFF)


# Opcode 0xe6, the depth bias (FORMATS.md, "What else levels 0 and 4 place"):
# the player stepping into its rectangle (+0x14, +0x1c in cells, +0x38 by
# +0x39, +0x18 the height) with +0x40 clear sets it and adds +0x3d to the
# +0xe of +0x3c records from the slot +0x3a names -- the bias draw_model_plain
# adds to each triangle's depth; out of it, +0x40 at 1 takes the same off
# again, and +0x40 is cleared whatever it was. The count is a do-while: 0
# would run the loop 2^32 times through all of memory, and no record has 0;
# the port, like the game, starts at the slot and leaves a record past the
# table alone, which no record names.
# @orig game:0x8004aa60 object_interpreter+0x3a50  status:verified -- opcode 0xe6's arm, the game's own over the records of class 0xe6 every level places (tools/against.py)
static func depth_bias(k: int, px: int, py: int, pz: int) -> void:
	var inside := player_in_rect(px, pz, KFObjTable.s32(k, 0x14) >> 11, KFObjTable.s32(k, 0x1C) >> 11,
		KFObjTable.u8(k, 0x38), KFObjTable.u8(k, 0x39), py, KFObjTable.s32(k, 0x18))
	var on := KFObjTable.u8(k, 0x40)
	var sign := 0
	if inside:
		if on != 0:
			return
		KFObjTable.put(k, 0x40, 1, 1)
		sign = 1
	else:
		KFObjTable.put(k, 0x40, 1, 0)
		if on != 1:
			return
		sign = -1
	var t := KFObjTable.u16(k, 0x3A)
	var d := KFObjTable.u8(k, 0x3D)
	for i in KFObjTable.u8(k, 0x3C):
		if t + i < KFObjTable.COUNT:
			KFObjTable.put(t + i, 0xE, 2, (KFObjTable.u16(t + i, 0xE) + sign * d) & 0xFFFF)


# Opcodes 0x12 and 0x16, a clock: +0x40, once vblank_count has passed it,
# set 30 blanks on -- half a second, the clock running at 60. Ten records on levels 1 to 11; what reads the clock is not
# found -- not GAME.EXE's own code, so a level's overlay, if anything.
# @orig game:0x8004b204 object_interpreter+0x41f4  status:verified -- opcodes 0x12's and 0x16's arm, the game's own over the records of both classes (tools/against.py)
static func clock(k: int, vblank: int) -> void:
	if _s32(KFObjTable.s32(k, 0x40) - vblank) < 0:
		KFObjTable.put(k, 0x40, 4, (vblank + 0x1E) & 0xFFFFFFFF)


# Opcode 0x31: +0x28, the third angle, 0x20 back a frame -- a thing turning
# on its own. No level places one.
# @orig game:0x8004b154 object_interpreter+0x4144  status:verified -- opcode 0x31's arm, the game's own over records changed to it (tools/against.py)
static func spin(k: int) -> void:
	KFObjTable.put(k, 0x28, 2, (KFObjTable.u16(k, 0x28) - 0x20) & 0xFFFF)


# Opcode 0x59, a block that goes and comes back, by its state (+8): 1 takes
# +0 from +0x42 and the wait +0x3a into +0x40, state 2; 2 counts +0x40 down
# (stored as it goes, past 0 too) and at its end makes the shape of its
# cell's layer -- the lower for +0 of 1, else the upper -- 0x74, state 3; 3
# takes +0x10 down by 0x100 a frame till it is not above 0 (as a signed
# halfword), then +0x10 0, the wait +0x3c, state 4; 4 counts down as 2 does,
# state 5; 5 takes +0x10 up by 0x100 till it is 0x1000 or more, then 0x1000,
# the cell's shape 0x75 (the layer still by +0), state 0 and +0 0 -- the
# jump's delay slot, 0x8004ae30. Any other state, nothing. No level
# places one; the port's collision reads collNN.json, not KFGrid, so a cell
# it changes would not be felt (BACKLOG.md §12).
# @orig game:0x8004ac90 object_interpreter+0x3c80  status:verified -- opcode 0x59's arm, all five states, the game's own over records changed to it, the grid held too (tools/against.py)
static func vanish(k: int) -> void:
	match KFObjTable.u16(k, 8):
		1:
			KFObjTable.put(k, 8, 2, 2)
			KFObjTable.put(k, 0x40, 2, KFObjTable.u16(k, 0x3A))
			KFObjTable.put(k, 0, 1, KFObjTable.u8(k, 0x42))
		2:
			if _count_down(k):
				KFObjTable.put(k, 8, 2, 3)
				_shape(k, 0x74)
		3:
			var f := (KFObjTable.u16(k, 0x10) + 0xFF00) & 0xFFFF
			KFObjTable.put(k, 0x10, 2, f)
			if f == 0 or f & 0x8000:
				KFObjTable.put(k, 0x10, 2, 0)
				KFObjTable.put(k, 8, 2, 4)
				KFObjTable.put(k, 0x40, 2, KFObjTable.u16(k, 0x3C))
		4:
			if _count_down(k):
				KFObjTable.put(k, 8, 2, 5)
		5:
			var f := (KFObjTable.u16(k, 0x10) + 0x100) & 0xFFFF
			KFObjTable.put(k, 0x10, 2, f)
			if f >= 0x1000:
				KFObjTable.put(k, 0x10, 2, 0x1000)
				KFObjTable.put(k, 8, 2, 0)
				_shape(k, 0x75)
				KFObjTable.put(k, 0, 1, 0)


# Opcode 0x57, a thing that shows for a moment and blocks while it does, by
# its state (+8), over KFLevelIn's bytes `m`: 1 lays the cells of the
# template at +0x3b (stamp_rect, the call into m["calls"]), shows it (the
# scale +0x2c..+0x30 0x1000), plays its type row's sound (+0xf) and goes to
# 2; 2 takes +0xa up by 0x100 a frame and at 0x800 goes to 3; 3 takes it up
# by 0x40 and at 0xfff clears it and the state, lays the template beside the
# first (+0x3b + +0x3d) and hides it (the scale 0). The template is laid at
# +0x39, +0x3a, its size +0x3d by +0x3e, turned by the yaw +0x26, the cells'
# layer +0. Any other state, nothing. No level places one.
# @orig game:0x80049574 object_interpreter+0x2564  status:verified -- opcode 0x57's arm, its three states and those it has not, the game's own over records changed to it, the calls in order and every byte written (tools/against.py)
static func flash(m: Dictionary, k: int) -> void:
	var r := KFLevelIn.O(k)
	match KFLevelIn.rd(m, r + 8, 2):
		1:
			_stamp(m, r, KFLevelIn.rd(m, r + 0x3B))
			KFLevelIn.wr(m, r + 8, 2, 2)
			for off in [0x30, 0x2E, 0x2C]:
				KFLevelIn.wr(m, r + off, 0x1000, 2)
			var row := KFObjTable.TYPES_BASE + 24 * KFLevelIn.rd(m, r + 6, 2)
			m["calls"].append(["object_sound", r, KFLevelIn.rd(m, row + 0xF)])
		2:
			var t := (KFLevelIn.rd(m, r + 0xA, 2) + 0x100) & 0xFFFF
			KFLevelIn.wr(m, r + 0xA, t, 2)
			if t >= 0x800:
				KFLevelIn.wr(m, r + 8, 3, 2)
		3:
			var t := (KFLevelIn.rd(m, r + 0xA, 2) + 0x40) & 0xFFFF
			KFLevelIn.wr(m, r + 0xA, t, 2)
			if t >= 0xFFF:
				KFLevelIn.wr(m, r + 0xA, 0, 2)
				KFLevelIn.wr(m, r + 8, 0, 2)
				_stamp(m, r, KFLevelIn.rd(m, r + 0x3B) + KFLevelIn.rd(m, r + 0x3D))
				for off in [0x30, 0x2E, 0x2C]:
					KFLevelIn.wr(m, r + off, 0, 2)


# object_mode over KFLevelIn's bytes: object `slot` (0xffff, none) by its
# type row's class (+0 of the row): mode 0 takes it away -- class 0x14 only
# its +0x3e zeroed; 0x09 and 0x15 +0 and +0x3c; 0x0d and 0x53 +0 and +0x3e;
# 0x40 +0 and +0x38, and but for gold (type 0x95) its angles again from
# +0x3a..+0x3c (0xff leaves one alone, the rest << 6) and, when its +0x39 is
# 0, opcode 0x10 with its height at +0x40, so it bobs; any other +0 and
# +0x38. Mode 1 puts +0 = value back, but not for 0x14 and 0x15; mode 2 the
# same state byte 0xff (+0x3e for 0x14, 0x0d and 0x53, +0x3c for 0x09 and
# 0x15, else +0x38); mode 3 +0xe = value, the draw's depth bias.
# @orig game:0x80044900 object_mode  status:verified -- every mode on every class it tells apart and others, the game's own (tools/against.py), and under opcode 0x08's arm
static func mode(m: Dictionary, slot: int, md: int, value: int) -> void:
	if slot == 0xFFFF:
		return
	var r := KFLevelIn.O(slot)
	var cls := KFLevelIn.rd(m, KFObjTable.TYPES_BASE + 24 * KFLevelIn.rd(m, r + 6, 2))
	match md:
		0:
			match cls:
				0x14:
					KFLevelIn.wr(m, r + 0x3E, 0)
				0x09, 0x15:
					KFLevelIn.wr(m, r, 0)
					KFLevelIn.wr(m, r + 0x3C, 0)
				0x0D, 0x53:
					KFLevelIn.wr(m, r, 0)
					KFLevelIn.wr(m, r + 0x3E, 0)
				0x40:
					KFLevelIn.wr(m, r, 0)
					KFLevelIn.wr(m, r + 0x38, 0)
					if KFLevelIn.rd(m, r + 6, 2) == 0x95:
						return
					for i in 3:
						var b := KFLevelIn.rd(m, r + 0x3A + i)
						if b != 0xFF:
							KFLevelIn.wr(m, r + 0x24 + 2 * i, b << 6, 2)
					if KFLevelIn.rd(m, r + 0x39) == 0:
						KFLevelIn.wr(m, r + 4, 0x10)
						KFLevelIn.wr(m, r + 0x40, KFLevelIn.rd(m, r + 0x18, 4), 4)
				_:
					KFLevelIn.wr(m, r, 0)
					KFLevelIn.wr(m, r + 0x38, 0)
		1:
			if cls != 0x14 and cls != 0x15:
				KFLevelIn.wr(m, r, value & 0xFF)
		2:
			match cls:
				0x14, 0x0D, 0x53:
					KFLevelIn.wr(m, r + 0x3E, 0xFF)
				0x09, 0x15:
					KFLevelIn.wr(m, r + 0x3C, 0xFF)
				_:
					KFLevelIn.wr(m, r + 0x38, 0xFF)
		3:
			KFLevelIn.wr(m, r + 0xE, value & 0xFFFF, 2)


# facing_vector: (-sin yaw, cos yaw), 4096 to one, of the yaw as a halfword.
# @orig game:0x80016240 facing_vector  status:verified -- under opcode 0x08's arm, the game's own (tools/against.py)
static func facing(c: KFCollision, yaw: int) -> Array:
	var a := KFTicks.s16(yaw & 0xFFFF)
	return [-c.game_sin(a), c.game_cos(a)]


# vec2_scale11: each part times k (a halfword) >> 11, as the 32-bit multiply
# leaves it.
# @orig game:0x800168f0 vec2_scale11  status:verified -- under opcode 0x08's arm, the game's own (tools/against.py)
static func scale11(k: int, v: Array) -> Array:
	var s := KFTicks.s16(k & 0xFFFF)
	return [KFTicks.s32((s * int(v[0])) & 0xFFFFFFFF) >> 11, KFTicks.s32((s * int(v[1])) & 0xFFFFFFFF) >> 11]


# Opcode 0x08, a slab over a thing that slides off it and tips, by its state
# (+8), over KFLevelIn's bytes: 0 -- opened before (+0x38 0xfe) it is put
# where it ends at once (+0x24 0xd44, moved 0xa0 / 2048 of a step of 4096
# back along its yaw, +0x26 + 0x800), state 3; else the thing under it
# (+0x3a) is taken away (object_mode 0) and its depth bias 0 (mode 3),
# state 1. 1 waits for +0x38 0xfe, then +0x40 16, state 2, the thing put back
# with the slab's +0 (mode 1) and the type row's sound (+0xf). 2 slides it
# 0xa / 2048 of a step a frame, and when +0x40 has counted to 0 makes the
# thing free to take (mode 2), state 3. 3 tips +0x24 to 0xd44 by 0x32 a
# frame (angle_approach), then state 4, which does nothing. No level places
# one.
# @orig game:0x80048a8c object_interpreter+0x1a7c  status:verified -- opcode 0x08's arm, its four states and those it has not, the game's own over records changed to it, the calls in order and every byte written (tools/against.py)
static func slide(m: Dictionary, c: KFCollision, k: int) -> void:
	var r := KFLevelIn.O(k)
	var thing := KFLevelIn.rd(m, r + 0x3A, 2)
	match KFLevelIn.rd(m, r + 8, 2):
		0:
			if KFLevelIn.rd(m, r + 0x38) == 0xFE:
				KFLevelIn.wr(m, r + 0x24, 0xD44, 2)
				_move(m, c, r, 0xA0)
				KFLevelIn.wr(m, r + 8, 3, 2)
			else:
				mode(m, thing, 0, 0)
				mode(m, KFLevelIn.rd(m, r + 0x3A, 2), 3, 0)
				KFLevelIn.wr(m, r + 8, 1, 2)
		1:
			if KFLevelIn.rd(m, r + 0x38) == 0xFE:
				KFLevelIn.wr(m, r + 0x40, 0x10, 2)
				KFLevelIn.wr(m, r + 8, 2, 2)
				mode(m, thing, 1, KFLevelIn.rd(m, r))
				var row := KFObjTable.TYPES_BASE + 24 * KFLevelIn.rd(m, r + 6, 2)
				m["calls"].append(["object_sound", r, KFLevelIn.rd(m, row + 0xF)])
		2:
			_move(m, c, r, 0xA)
			var n := (KFLevelIn.rd(m, r + 0x40, 2) - 1) & 0xFFFF
			KFLevelIn.wr(m, r + 0x40, n, 2)
			if n == 0:
				mode(m, KFLevelIn.rd(m, r + 0x3A, 2), 2, 0)
				KFLevelIn.wr(m, r + 8, 3, 2)
		3:
			var a := KFCreatureAI.angle_approach(KFTicks.s16(KFLevelIn.rd(m, r + 0x24, 2)), 0xD44, 0x32)
			KFLevelIn.wr(m, r + 0x24, a & 0xFFFF, 2)
			if KFTicks.s16(a & 0xFFFF) == 0xD44:
				KFLevelIn.wr(m, r + 8, 4, 2)


# @port helper -- 0x08's step: x and z on by facing_vector(+0x26 + 0x800) scaled by `k`
static func _move(m: Dictionary, c: KFCollision, r: int, k: int) -> void:
	var v := scale11(k, facing(c, KFLevelIn.rd(m, r + 0x26, 2) + 0x800))
	KFLevelIn.wr(m, r + 0x14, (KFLevelIn.rd(m, r + 0x14, 4) + int(v[0])) & 0xFFFFFFFF, 4)
	KFLevelIn.wr(m, r + 0x1C, (KFLevelIn.rd(m, r + 0x1C, 4) + int(v[1])) & 0xFFFFFFFF, 4)


# @port helper -- 0x57's stamp_rect:the template at `sx` (+0x3c down), laid at +0x39, +0x3a, +0x3d by +0x3e, the yaw +0x26, the layer +0, mask 0x2d
static func _stamp(m: Dictionary, r: int, sx: int) -> void:
	m["calls"].append(["stamp", KFLevelIn.rd(m, r), sx & 0xFFFFFFFF, KFLevelIn.rd(m, r + 0x3C),
		KFLevelIn.rd(m, r + 0x39), KFLevelIn.rd(m, r + 0x3A), KFLevelIn.rd(m, r + 0x3D),
		KFLevelIn.rd(m, r + 0x3E), KFTicks.s16(KFLevelIn.rd(m, r + 0x26, 2)) & 0xFFFFFFFF, 0x2D])


# @port helper -- 0x59's wait: +0x40 one down, stored; true when it was 0
static func _count_down(k: int) -> bool:
	var w := KFObjTable.u16(k, 0x40)
	KFObjTable.put(k, 0x40, 2, (w - 1) & 0xFFFF)
	return w == 0


# @port helper -- 0x59's cell: the shape (+3) of the layer its +0 picks, at the cell its place is in
static func _shape(k: int, v: int) -> void:
	var cx := KFObjTable.s32(k, 0x14) >> 11
	var cz := KFObjTable.s32(k, 0x1C) >> 11
	if cx >= 0 and cx < KFGrid.W and cz >= 0 and cz < KFGrid.W and KFGrid.bytes.size() == KFGrid.SIZE:
		KFGrid.bytes[KFGrid.layer_at(cx, cz, KFObjTable.u8(k, 0)) + 3] = v


# @port helper -- a signed word: the subu's difference, as bgez reads it
static func _s32(v: int) -> int:
	v &= 0xFFFFFFFF
	return v - 0x100000000 if v >= 0x80000000 else v


# @port check -- the readout's line
func summary(objects: Array) -> String:
	if klass.is_empty() and not load_classes():
		return "objects: no class table (objclass.json is not there)"
	var t := tick(objects)
	var parts: Array[String] = []
	for k in t:
		parts.append("%s %d" % [k, t[k]])
	parts.sort()
	return "objects: " + (", ".join(parts) if parts else "none with an opcode")
