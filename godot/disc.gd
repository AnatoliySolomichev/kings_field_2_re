class_name KFDisc
extends RefCounted
# The disc read while the game goes on: the ring of requests at 0x801c1304
# (0x18 of 0x2c bytes; 0x801c1724 the next to fill, res_request, 0x801c1728,
# the one under way) and the drive's events that move it on.
#
# A request is the drive sent to its place and then its sectors read at the
# double speed (the 0x80 CdRead is given at 0x80019774), 150 a second, into
# memory in one go; when the last is in, its callback runs. A plain one
# (types 0x10, 0x20) is over with that; a bank's (0x30) stays the head of the
# ring until its samples are sent, a piece read and a piece sent in turn.
#
# How long the drive takes is the machine's and nothing the game's code says.
# These are the times of the one the sessions were recorded with, the emulator's
# (PCSX-Redux a415a98e): with them the game's own code, gone on with from the
# keyframes (tools/recorded.py), has every read of a change of level in at the
# very frame the recording has it. The head goes further than NEAR sectors in
# four seventy-fifths of a second and nearer at once; a read's first sector
# takes one of them, its second fifteen more, and each after it half of one;
# and the commands are answered in some fiftieth of a blank, by which a bank's
# piece of 20 sectors, a third of a second, just misses the fifth frame. So a
# model of one sector is there almost at once and one of two is not. Until
# 2026-12-28 every read was 16.5 blanks and its sectors.
#
# @exe game

# in tenths of a vertical blank, a seventy-fifth of a second being eight, the first with the commands' answers
const A_BLANK := 10
const NEAR := 16                     # sectors
const SEEK := 32
const FIRST := 9
const SECOND := 120
const A_SECTOR := 4
const SECTOR := 0x800
const RING := 0x18
const WAIT := 4096                   # a bound for wait's loops, which the game has not

static var timed := true             # whether a read waited for takes its time here: not in the checks that count frames
static var places := []              # models.json: the sector each entry of each archive begins at, from the first archive's own first, and the last one's end

var ring: Array = []
var head := 0                        # the sector the drive's head stands before
var upload := Callable()             # the frame's sending of what is in and waits (audio.gd vab_upload)


# The tenths of a blank from a read's beginning to the last of its sectors.
# @port engine -- the drive's own time, off the recordings
static func reads(n: int) -> int:
	return 0 if n < 1 else FIRST if n == 1 else FIRST + SECOND + (n - 2) * A_SECTOR


# A read asked for: `sectors` of it from the sector `at`, then `done` with the
# request. `kept`, it stays the head of the ring when they are in, until `over`.
# With the ring full the one under way is waited for first (request_wait,
# 0x80019b1c).
# @port engine -- res_queue (0x80019bbc): a request at the ring's end, begun when it is alone; the place on the disc tells how far the head goes, and the file the port reads is its caller's
func ask(at: int, sectors: int, done: Callable, kept := false) -> Dictionary:
	for _i in WAIT:
		if ring.size() < RING:
			break
		_turn()
	var r := {"from": at, "left": 0, "sectors": sectors, "in": false, "done": done, "kept": kept}
	ring.append(r)
	if ring.size() == 1:
		_sent(r)
	return r


# @port engine -- the drive sent to a request's place, and the read after it
func _sent(r: Dictionary) -> void:
	r["left"] = (SEEK if absi(int(r["from"]) - head) > NEAR else 0) + reads(int(r["sectors"]))
	head = int(r["from"])


# The head's next piece asked for, from where the last ended.
# @port helper -- vab_load_step's and res_upload_spu's sub_80019a74 and the seek after it
func again(r: Dictionary, sectors: int) -> void:
	r["from"] = int(r["from"]) + int(r["sectors"])
	r["sectors"] = sectors
	r["in"] = false
	_sent(r)


# A request over, and the next in the ring begun.
# @port engine -- 0x8001967c, the ring moved on
func over(r: Dictionary) -> void:
	if not ring.is_empty() and is_same(ring[0], r):
		ring.pop_front()
		if not ring.is_empty():
			_sent(ring[0])


# The head's sectors all in: its callback, and a plain one is over.
# @port engine -- the drive's event at 0x800196e8, a read's end: the callback the request names, then the ring moved on for a type 0x10; the checksum, whose failure reads the same again, is of a disc that can be misread
func _in(r: Dictionary) -> void:
	r["in"] = true
	head = int(r["from"]) + int(r["sectors"])
	(r["done"] as Callable).call(r)
	if not r["kept"]:
		over(r)


# The head's sectors in at once.
# @port check -- the read's end by itself, for the self-test
func wait_head() -> void:
	if not ring.is_empty() and not ring[0]["in"]:
		_in(ring[0])


# @port engine -- a vertical blank of the drive's reading, one read after another
func blank() -> void:
	var n := A_BLANK
	while not ring.is_empty() and not ring[0]["in"]:
		var r: Dictionary = ring[0]
		if int(r["left"]) > n:
			r["left"] -= n
			return
		n -= int(r["left"])
		_in(r)


# A turn of a wait: the head read in, what waits sent.
# @port engine -- res_upload_wait (0x80019538)
func _turn() -> void:
	if not ring[0]["in"]:
		_in(ring[0])
	if upload.is_valid():
		upload.call()


# Everything asked for read in.
# @port engine -- res_wait (0x80019ab4), until the ring is empty; the blanks it waits are the caller's
func wait() -> void:
	for _i in WAIT:
		if ring.is_empty():
			return
		_turn()


# How long the game stands while an entry it waits for is read: the vertical
# blanks from the call to its last sector, the drive told the place and sent
# nowhere first; 0 for one the disc has not, and with F4 on for every one
# (IMPROVEMENTS.md 6).
# @port engine -- read_entry_b (0x8001a154) and the menus' read_entry_c and menu_read_wait, by the drive's time
static func takes(archive: int, entry: int) -> int:
	if not timed or KFGame.enhanced:
		return 0
	return (reads(length(archive, entry)) + A_BLANK - 1) / A_BLANK


# @port data -- the sector an archive's entry begins at, off models.json (tools/models.py sizes); -1 for one it has not
static func place(archive: int, entry: int) -> int:
	if places.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://models.json")) \
			if FileAccess.file_exists("res://models.json") else null
		places = d.get("disc", [[]]) if typeof(d) == TYPE_DICTIONARY else [[]]
	var of: Array = places[archive] if archive < places.size() else []
	return int(of[entry]) if entry >= 0 and entry < of.size() else -1


# @port check -- the sector at which the entry that has the sector `at` ends
static func ends(at: int) -> int:
	place(0, 0)
	for of in places:
		var i: int = (of as Array).bsearch(at, false)
		if i > 0 and i < of.size():
			return int(of[i])
	return at


# @port helper -- an archive's entry's sectors, 0 for one it has not
static func length(archive: int, entry: int) -> int:
	return maxi(place(archive, entry + 1) - place(archive, entry), 0) if entry >= 0 else 0
