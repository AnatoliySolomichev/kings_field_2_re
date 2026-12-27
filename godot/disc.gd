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
# How long the drive's arm takes is the machine's and nothing the game's code
# says. SEEK is the recorded sessions': with 16.5 vertical blanks from a request to
# its first sector the game's own code, gone on with from their keyframes
# (tools/recorded.py), waits for the model of a thing taken as many frames as
# they have. Until 2026-12-27 the port's drive was at the place at once.
#
# @exe game

# 150 sectors a second at 60 vertical blanks: 5 every 2, counted in quarters
const A_SECTOR := 4
const A_BLANK := 10
const SEEK := 165
const STRAIGHT := 125                # and a read that is waited for with its place told and no seek sent first: a page's, a menu's; 43 blanks for a sign's whole frame there
const SECTOR := 0x800
const RING := 0x18
const WAIT := 4096                   # a bound for wait's loops, which the game has not

static var timed := true             # whether a read waited for takes its time here: not in the checks that count frames
static var sectors := {}             # models.json: the sectors of the entries of the archives such reads are of

var ring: Array = []
var upload := Callable()             # the frame's sending of what is in and waits (audio.gd vab_upload)


# A read asked for: `sectors` of it, then `done` with the request. `kept`, it
# stays the head when they are in, until `over`. With the ring full the one
# under way is waited for first (request_wait, 0x80019b1c).
# @port engine -- res_queue (0x80019bbc): a request at the ring's end, begun when it is alone; the place on the disc is the file the port reads
func ask(sectors: int, done: Callable, kept := false) -> Dictionary:
	for _i in WAIT:
		if ring.size() < RING:
			break
		_turn()
	var r := {"left": SEEK + sectors * A_SECTOR, "sectors": sectors, "in": false, "done": done, "kept": kept}
	ring.append(r)
	return r


# The head's next piece asked for, from where the last ended.
# @port helper -- vab_load_step's and res_upload_spu's sub_80019a74 and the seek after it
func again(r: Dictionary, sectors: int) -> void:
	r["sectors"] = sectors
	r["left"] = SEEK + sectors * A_SECTOR
	r["in"] = false


# A request over, and the next in the ring begun.
# @port engine -- 0x8001967c, the ring moved on
func over(r: Dictionary) -> void:
	if not ring.is_empty() and is_same(ring[0], r):
		ring.pop_front()


# The head's sectors all in: its callback, and a plain one is over.
# @port engine -- the drive's event at 0x800196e8, a read's end: the callback the request names, then the ring moved on for a type 0x10; the checksum, whose failure reads the same again, is of a disc that can be misread
func _in(r: Dictionary) -> void:
	r["in"] = true
	(r["done"] as Callable).call(r)
	if not r["kept"]:
		over(r)


# The head's sectors in at once.
# @port check -- the read's end by itself, for the self-test
func wait_head() -> void:
	if not ring.is_empty() and not ring[0]["in"]:
		_in(ring[0])


# @port engine -- a vertical blank of the drive's reading
func blank() -> void:
	if ring.is_empty() or ring[0]["in"]:
		return
	ring[0]["left"] -= A_BLANK
	if ring[0]["left"] <= 0:
		_in(ring[0])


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
# blanks from the call to its last sector, 0 for one the disc has not, and with
# F4 on for every one (IMPROVEMENTS.md 6).
# @port engine -- read_entry_b (0x8001a154) and the menus' read_entry_c and menu_read_wait, by the drive's time
static func takes(archive: int, entry: int) -> int:
	if not timed or KFGame.enhanced:
		return 0
	var n := length(archive, entry)
	return 0 if n == 0 else (STRAIGHT + n * A_SECTOR + A_BLANK - 1) / A_BLANK


# @port data -- an entry's sectors, off models.json (tools/models.py sizes); 0 for one it has not
static func length(archive: int, entry: int) -> int:
	if sectors.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://models.json")) \
			if FileAccess.file_exists("res://models.json") else null
		sectors = d.get("sectors", {"6": []}) if typeof(d) == TYPE_DICTIONARY else {"6": []}
	var of: Array = sectors.get(str(archive), [])
	return int(of[entry]) if entry >= 0 and entry < of.size() else 0
