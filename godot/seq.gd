class_name KFSeq
extends RefCounted
# Which of the talkers' lines have been heard: the table status/records'
# CONVERSATION pages through (text_pager, text_fetch_page -- not in the
# port), kept as the game keeps it, byte for byte, because the save carries
# it whole (+0x5148).
#
#   seq_index (0x801983a8)   block 8 of FDAT entry 97, as the disc has it:
#                            records of four bytes -- the talker, the count
#                            of its lines, a halfword -- an id of 0xff the
#                            end; 0xc0 bytes, 39 records on the disc
#   the table (0x80198468)   what build_seq_index makes of it, 0x30 records
#                            of six bytes: the talker, -, the halfword, and
#                            where its lines begin in seq_state
#   seq_state (0x80198588)   0x3c0 bytes, a byte a line: 0xff not heard, 3
#                            heard, 0 passed over
#
# The three lie one after another, so `mem` holds them from 0x801983a8 as one
# run, as a write past one of them lands in the next.
#
# @exe game

const INDEX := 0x801983A8
const TABLE := 0x80198468
const STATE := 0x80198588
const STATE_SIZE := 0x3C0
const SIZE := STATE + STATE_SIZE - INDEX
const RECORDS := 0x30
const UNHEARD := 0xFF

static var mem := PackedByteArray()


# @port data -- seqindex.bin: block 8 of FDAT entry 97, which tools/level3d.py writes out
static func load_index() -> bool:
	if mem.size() != SIZE:
		mem = PackedByteArray()
		mem.resize(SIZE)
	if not FileAccess.file_exists("res://seqindex.bin"):
		return false
	var b := FileAccess.get_file_as_bytes("res://seqindex.bin")
	for i in mini(b.size(), TABLE - INDEX):
		mem[i] = b[i]
	return true


# @port helper -- a byte of the run, or 0 past its ends
static func _rd(m: PackedByteArray, o: int) -> int:
	return int(m[o]) if o >= 0 and o < m.size() else 0


# @port helper -- a byte of the run, written only inside it
static func _wr(m: PackedByteArray, o: int, v: int) -> void:
	if o >= 0 and o < m.size():
		m[o] = v & 0xFF


# build_seq_index: each record of seq_index, up to 0x30 or its id 0xff, a
# record of the table -- the id, the record's halfword, and where it begins
# in seq_state -- and its count of lines and one more set to 0xff, one run
# after another from seq_state's first byte; 0xff after the last record;
# then talker 0x20's lines 0 to 3 heard. What lies past the runs is left.
# Over `mem` (seq_index read, the table and seq_state written); it comes back.
# @orig game:0x80060800 build_seq_index  status:verified -- the game's own over the disc's index and strewn ones, every byte of the table and seq_state (tools/against.py)
static func build(m: PackedByteArray) -> PackedByteArray:
	var a := STATE - INDEX
	var k := 0
	while k < RECORDS:
		var r := 4 * k
		var t := TABLE - INDEX + 6 * k
		if _rd(m, r) == 0xFF:
			break
		_wr(m, t, _rd(m, r))
		var half := _rd(m, r + 2) | (_rd(m, r + 3) << 8)
		var off := a - (STATE - INDEX)
		_wr(m, t + 4, off)
		_wr(m, t + 5, off >> 8)
		_wr(m, t + 2, half)
		_wr(m, t + 3, half >> 8)
		for _i in _rd(m, r + 1) + 1:
			_wr(m, a, UNHEARD)
			a += 1
		k += 1
	_wr(m, TABLE - INDEX + 6 * k, 0xFF)
	for line in 4:
		lookup(m, 0x20, line)
	return m


# seq_lookup: a talker's line heard. A few talkers share another's lines --
# 1 and 2 are 1, 7 and 0x25 are 7, 0xf and 0x24 are 0xf, 0x20, 0x21 and 0x22
# are 0x20 -- and the first record of the table with that id has its line
# set to 3, and every line before it not heard (0xff) to 0. Nothing for an
# id the table does not have.
# @orig game:0x800608ec seq_lookup  status:verified -- the game's own over the disc's table and strewn ones, every id and line, every byte of seq_state (tools/against.py)
static func lookup(m: PackedByteArray, id: int, line: int) -> PackedByteArray:
	var key := id & 0xFF
	if ((key - 1) & 0xFF) < 2:
		key = 1
	if key == 7 or key == 0x25:
		key = 7
	if key == 0xF or key == 0x24:
		key = 0xF
	if ((key - 0x20) & 0xFF) < 2 or key == 0x22:
		key = 0x20
	var ln := line & 0xFF
	for k in RECORDS:
		var t := TABLE - INDEX + 6 * k
		var v := _rd(m, t)
		if v == 0xFF:
			return m
		if v != key:
			continue
		var p := STATE - INDEX + (_rd(m, t + 4) | (_rd(m, t + 5) << 8)) + ln
		_wr(m, p, 3)
		for j in range(1, ln + 1):
			if _rd(m, p - j) == 0xFF:
				_wr(m, p - j, 0)
		return m
	return m


# What game_main does at the start (0x80014d70), and player_controller's
# new character after a death without the crystal (0x80031e40): the index
# in, then build_seq_index over it.
# @orig game:0x80014d70 game_main+0x19c  status:transcribed -- build_seq_index in game_main's chain of initialisation, after reset_story_flags; player_controller's at 0x80031e40 the same
static func reset() -> void:
	load_index()
	build(mem)


# A line of a talker heard, over `mem`: script_interpreter's for a line, the
# shrines' entry 7 for two of their talkers.
# @port helper -- lookup over the port's own run
static func heard(id: int, line: int) -> void:
	if mem.size() != SIZE:
		reset()
	lookup(mem, id, line)


# seq_state as a save carries it, and back.
# @port helper -- the 0x3c0 bytes of seq_state out of the run
static func state() -> PackedByteArray:
	if mem.size() != SIZE:
		reset()
	return mem.slice(STATE - INDEX, SIZE)


# save_restore's block of seq_state (0x8005ffd0's copy into 0x80198588).
# @port helper -- the 0x3c0 bytes of a save put back into the run
static func put_state(b: PackedByteArray) -> void:
	if mem.size() != SIZE:
		reset()
	for i in mini(b.size(), STATE_SIZE):
		mem[STATE - INDEX + i] = b[i]
