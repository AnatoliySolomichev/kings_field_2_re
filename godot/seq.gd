class_name KFSeq
extends RefCounted
# Which of the talkers' lines have been heard: the table status/records'
# CONVERSATION pages through (the records' walkers below; text_pager's
# screen is not in the port yet), kept as the game keeps it, byte for byte, because the save carries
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
# @orig game:0x80014d70 game_main+0x19c  status:verified -- with game_main's start whole (loadscreen.gd _init_game); build_seq_index in game_main's chain of initialisation, after reset_story_flags; player_controller's at 0x80031e40 the same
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


# @port helper -- the port's run itself, made if it is not yet: what the records' walkers read
static func state_run() -> PackedByteArray:
	if mem.size() != SIZE:
		reset()
	return mem


# save_restore's block of seq_state (0x8005ffd0's copy into 0x80198588).
# @port helper -- the 0x3c0 bytes of a save put back into the run
static func put_state(b: PackedByteArray) -> void:
	if mem.size() != SIZE:
		reset()
	for i in mini(b.size(), STATE_SIZE):
		mem[STATE - INDEX + i] = b[i]


# --- the records: status/records' CONVERSATION over the table ---------------
#
# A record of the table is (the talker, -, the first STALK.T entry of its
# lines, where its lines begin in seq_state); its run of seq_state ends at
# an 0xff -- the first line not yet heard. A line is in the records when its
# byte has both bits 1 and 2 (3, heard).

# @port helper -- a halfword of the run, little-endian, 0 past its ends
static func _rd16(m: PackedByteArray, o: int) -> int:
	return _rd(m, o) | (_rd(m, o + 1) << 8)


# records_talkers: how many talkers the records have -- the records up to the
# id 0xff whose run begins in seq_state and whose first byte is not 0xff.
# It goes on to look, from the second byte (the `addiu` sits in a branch's
# slot), for one with bits 1 and 2 before the run's 0xff -- and always finds
# one, the 0xff having both.
# @orig game:0x80060b0c records_talkers  status:verified 420/420 -- the answer over the table and seq_state as the game's own reads them (tools/against.py; the self-test's against the game:)
static func talkers(m: PackedByteArray) -> int:
	var n := 0
	var r := TABLE - INDEX
	while _rd(m, r) != 0xFF:
		var off := _rd16(m, r + 4)
		if off != 0xFFFF and _rd(m, STATE - INDEX + off) != 0xFF:
			var a := STATE - INDEX + off + 1
			while a < m.size():              # the run's end, which a run always has
				var b := _rd(m, a)
				if b & 2 and b & 1:
					n += 1
					break
				a += 1
				if b == 0xFF:
					break
		r += 6
	return n & 0xFF


# records_talker (k): the talker of the k-th record whose run begins in
# seq_state and whose first byte is not 0xff, or 0xff.
# @orig game:0x80060c54 records_talker  status:verified 420/420 -- the answer, as the game's own
static func talker(m: PackedByteArray, k: int) -> int:
	var r := TABLE - INDEX
	k &= 0xFF
	while _rd(m, r) != 0xFF:
		var off := _rd16(m, r + 4)
		if off != 0xFFFF and _rd(m, STATE - INDEX + off) != 0xFF:
			if k == 0:
				return _rd(m, r)
			k = (k - 1) & 0xFF
		r += 6
	return 0xFF


# seq_record_of (id): the first record of the talker, or 0xff.
# @orig game:0x80060cd0 seq_record_of  status:verified 420/420 -- the answer, as the game's own
static func record_of(m: PackedByteArray, id: int) -> int:
	var r := TABLE - INDEX
	var k := 0
	while _rd(m, r) != 0xFF:
		if _rd(m, r) == id & 0xFF:
			return k & 0xFF
		r += 6
		k += 1
	return 0xFF


# records_line (k, j): the k-th talker's line j -- its STALK.T entry, the
# record's first plus the line's place in its run, when its byte has bits 1
# and 2; 0xfffd when it has not; 0xffff past the run's end or with no run;
# 0xfffe when the talker has no record.
# @orig game:0x80060a10 records_line  status:verified 840/840 -- the answer, as the game's own
static func line_entry(m: PackedByteArray, k: int, j: int) -> int:
	var rec := record_of(m, talker(m, k))
	var r := TABLE - INDEX + 6 * rec
	if _rd(m, r) == 0xFF:
		return 0xFFFE
	var off := _rd16(m, r + 4)
	if off == 0xFFFF:
		return 0xFFFF
	var a := STATE - INDEX + off
	if _rd(m, a) == 0xFF:
		return 0xFFFF
	j &= 0xFF
	while true:
		var b := _rd(m, a)
		if b & 2 and b & 1:
			if j == 0:
				return (_rd16(m, r + 2) + (a - (STATE - INDEX) - off)) & 0xFFFF
		elif j == 0:
			return 0xFFFD
		a += 1
		j = (j - 1) & 0xFF
		if _rd(m, a) == 0xFF or a >= m.size():   # past the run, or the port's run
			return 0xFFFF
	return 0xFFFF


# text_fetch_page's list: the k-th talker's lines in the records, j from 0
# while line_entry is not 0xffff, those that are neither 0xfffd nor 0xfffe.
# (Its STALK.T entry 0x348 + the talker, the talker's own page, is the
# screen's: menu.gd.)
# @orig game:0x8001dc38 text_fetch_page+0x74  status:verified 420/420 -- the list and its count, as the game's own writes them
static func heard_lines(m: PackedByteArray, k: int) -> Array:
	var out := []
	var j := 0
	while j < 0x100:
		var v := line_entry(m, k, j)
		if v != 0xFFFE and v != 0xFFFF and v != 0xFFFD:
			out.append(j)
		if v == 0xFFFF:
			break
		j += 1
	return out
