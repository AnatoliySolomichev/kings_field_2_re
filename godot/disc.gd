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
# What is not here is the drive's arm: the time a seek takes is the machine's
# and nothing the game's code says, so the port's drive is at the place at
# once, and a read lasts its sectors and no more.
#
# @exe game

# 150 sectors a second at 60 vertical blanks: 5 every 2, counted in halves
const A_SECTOR := 2
const A_BLANK := 5
const SECTOR := 0x800
const RING := 0x18
const WAIT := 4096                   # a bound for wait's loops, which the game has not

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
	var r := {"left": sectors * A_SECTOR, "sectors": sectors, "in": false, "done": done, "kept": kept}
	ring.append(r)
	return r


# The head's next piece asked for, from where the last ended.
# @port helper -- vab_load_step's and res_upload_spu's sub_80019a74 and the seek after it
func again(r: Dictionary, sectors: int) -> void:
	r["sectors"] = sectors
	r["left"] = sectors * A_SECTOR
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
