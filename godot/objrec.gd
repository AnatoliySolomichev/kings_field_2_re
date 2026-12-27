class_name KFObjRec
extends RefCounted
# One object's record as a row the port's code reads like the dictionaries it
# used: r["state"], r["pos"], r["angles"] -- but the record's own fields are
# the object table's bytes (objtable.gd), at the game's offsets, so that what
# an arm writes is in the table the levels' code and walk.gd read, and what
# the levels' code writes is what the arm reads next. Everything else a row
# carries -- its node, its skin, what its type says, the placement's tail as
# loaded -- is kept beside it as before.
#
# The fields and where the game keeps them, read off the arms that use them:
#
#   b0 +0   b1 +1   b2 +2   op +4   b5 +5   type +6 (u16)   state +8 (u16)
#   counter +0xa (u16, the big chest's clock: render_walk hands +1 and +0xa
#   to the draw)   fade +0x10 (u16)   pos +0x14 +0x18 +0x1c (s32)
#   angles +0x24 +0x26 +0x28 (u16)   rest +0x2a (the angle a thing falling
#   comes to rest at, opcode 0x62's state 2)   lock +0x38   ring +0x39
#   vel +0x3e (s16, a fall's speed, opcodes 0x60 and 0x62)   n +0x40 (a seal's
#   count, its low byte)   base +0x40 (s32, the height a thing bobs about,
#   opcode 0x10)   spring +0x40 (s16, a lid's angular speed, opcode 6)   link
#   +0x40 (u16, the pedestal a key stands on, opcode 0x70) -- one place, four
#   arms: a record has one opcode at a time   trap +0x3c (a
#   chest's: not 0xff, it shoots)   count +0x3c (a thing's, the ring's count
#   find_free_slot writes)   inside +0x3a (u16, the slot a chest holds)
#   bias +0xe (u16, what draw_model_plain adds to the faces' depth)
#
# `angles` is handed out as a new array: change one and put it back
# (r["angles"] = a), or use set_angle -- an element written into the array
# it handed out goes nowhere.
#
# @exe game

var k := -1                            # the slot
var extra := {}                        # what the row carries that is not the record
var present := {}                      # the record's fields the row was given or has set
# names of this row's own: name -> [slot, offset, bytes, signed], asked before
# FIELDS -- a door's counter is at +0x40 where a lift's is at +0xa, and a
# pair's leaf turns the other one's record too
var alias := {}

# [offset, bytes, signed] of each field kept in the table
const FIELDS := {
	"b0": [0x0, 1, false], "b1": [0x1, 1, false], "b2": [0x2, 1, false],
	"op": [0x4, 1, false], "b5": [0x5, 1, false], "type": [0x6, 2, false],
	"state": [0x8, 2, false], "counter": [0xA, 2, false], "fade": [0x10, 2, false],
	"rest": [0x2A, 2, true], "lock": [0x38, 1, false], "ring": [0x39, 1, false],
	"vel": [0x3E, 2, true], "n": [0x40, 1, false], "base": [0x40, 4, true],
	"spring": [0x40, 2, true], "link": [0x40, 2, false], "trap": [0x3C, 1, false], "count": [0x3C, 1, false],
	"inside": [0x3A, 2, false], "bias": [0xE, 2, false],
	"b3": [0x3, 1, false], "sx": [0x2C, 2, false], "sy": [0x2E, 2, false], "sz": [0x30, 2, false],
}


# A row for slot k: the record's fields `d` has written into the table, the
# rest kept beside it.
# @port engine -- a row's dictionary into a view of its record
static func wrap(slot: int, d: Dictionary, names := {}) -> KFObjRec:
	var r := KFObjRec.new()
	r.k = slot
	r.alias = names
	for key in d:
		r._set(StringName(key), d[key])
	return r


# @port helper -- a field of the record, or what the row keeps beside it
func _get(p: StringName):
	var key := str(p)
	if alias.has(key):
		var f: Array = alias[key]
		var v := KFObjTable.u8(f[0], f[1]) if int(f[2]) == 1 else (
			KFObjTable.u16(f[0], f[1]) if int(f[2]) == 2 else KFObjTable.s32(f[0], f[1]))
		return v - 0x10000 if bool(f[3]) and int(f[2]) == 2 and v & 0x8000 else v
	if FIELDS.has(key):
		var f: Array = FIELDS[key]
		var v := KFObjTable.u8(k, int(f[0])) if int(f[1]) == 1 else (
			KFObjTable.u16(k, int(f[0])) if int(f[1]) == 2 else KFObjTable.s32(k, int(f[0])))
		if bool(f[2]) and int(f[1]) == 2 and v & 0x8000:
			v -= 0x10000
		return v
	if key == "pos":
		return Vector3i(KFObjTable.s32(k, 0x14), KFObjTable.s32(k, 0x18), KFObjTable.s32(k, 0x1C))
	if key == "angles":
		return [KFObjTable.u16(k, 0x24), KFObjTable.u16(k, 0x26), KFObjTable.u16(k, 0x28)]
	if extra.has(key):
		return extra[key]
	return null


# @port helper -- a field of the record into the table, or beside it
func _set(p: StringName, v) -> bool:
	var key := str(p)
	if key == "k" or key == "extra" or key == "present" or key == "alias":
		return false
	if alias.has(key):
		var f: Array = alias[key]
		KFObjTable.put(f[0], f[1], f[2], int(v))
		return true
	if FIELDS.has(key):
		var f: Array = FIELDS[key]
		KFObjTable.put(k, int(f[0]), int(f[1]), int(v))
		present[key] = true
		return true
	if key == "pos":
		var q: Vector3i = v
		KFObjTable.put(k, 0x14, 4, q.x)
		KFObjTable.put(k, 0x18, 4, q.y)
		KFObjTable.put(k, 0x1C, 4, q.z)
		present[key] = true
		return true
	if key == "angles":
		for i in 3:
			KFObjTable.put(k, 0x24 + 2 * i, 2, int(v[i]))
		present[key] = true
		return true
	extra[key] = v
	return true


# Whether the row has `key`: every field of the record it has, as the
# record has them -- the game reads a record's +0x39 or +0x3c whatever made
# it -- and of the rest, what it was given.
# @port helper -- whether the row has `key`, as a dictionary would say
func has(key) -> bool:
	var s := str(key)
	return FIELDS.has(s) or alias.has(s) or s == "pos" or s == "angles" or extra.has(s)


# @port helper -- `key`, or `default` when the row has none
func value(key, default = null):
	return get(StringName(str(key))) if has(key) else default


# One of the three angles of a row -- a dictionary's or a record's -- set.
# @port helper -- an element of r["angles"], written back whole
static func set_angle(r, i: int, v: int) -> void:
	var a: Array = r["angles"]
	a[i] = v
	r["angles"] = a


# The record's three scales, all alike, and `scale`, what the port draws by.
# @port helper -- +0x2c, +0x2e and +0x30 written together
static func set_scale(d, v: int) -> void:
	for key in ["scale", "sx", "sy", "sz"]:
		d[key] = v


# `key` of a row -- a dictionary's or a record's -- or `default`.
# @port helper -- Dictionary.get(key, default) for either kind of row
static func val(d, key, default = null):
	if d is Dictionary:
		return d.get(key, default)
	return d.value(key, default)

