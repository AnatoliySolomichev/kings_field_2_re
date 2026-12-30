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
# and the commands are answered in some hundredth of a blank, by which a bank's
# piece of 20 sectors, a third of a second, just misses the fifth frame. So a
# model of one sector is there almost at once and one of two is not. A plain read
# has its checksum taken at its end (file_checksum, 0x80019b68), five instructions
# a word, before anything is told of it or the next is begun. Until 2026-12-28
# every read was 16.5 blanks and its sectors, and until 2026-12-30 the time went by
# tenths of a blank and left the checksum out.
#
# @exe game

# in thousandths of a vertical blank: a seventy-fifth of a second, of which there are 800, and the commands' answers
const A_BLANK := 1000
const NEAR := 16                     # sectors
const SEEK := 3208                   # further than that
const AT_HAND := 11                  # and nearer
const FIRST := 807
const SECOND := 12002
const A_SECTOR := 400
const SUM := 9                       # its checksum's part in a plain read's end
const SECTOR := 0x800
const PIECE := 0x10                  # the sectors a stream of textures is read by
const BANK := 0x14                   # and a bank
const CARD := 6                      # LOAD.MSG's
const RING := 0x18
const WAIT := 4096                   # a bound for wait's loops, which the game has not

static var timed := true             # whether a read waited for takes its time here: not in the checks that count frames
static var into := 0                 # how far into a frame level_load is come to, in thousandths of a blank: the console's, which only a check gives (livecheck.gd)
static var looked := 0               # and the loop's look at what is in
static var asked := []               # and what is asked for, one after another
static var drawn := []               # and the objects drawn, those with a model in
static var stands := 0               # the blanks a read waited for on the spot has the picture stand, for whoever draws next to let go by (player.gd equip_weapon)
static var places := []              # models.json: the sector each entry of each archive begins at, from the first archive's own first, and the last one's end

var ring: Array = []
var head := 0                        # the sector the drive's head stands before
var lead := 0                        # the thousandths it has gone before the blank it is asked in
var upload := Callable()             # the frame's sending of what is in and waits (audio.gd vab_upload)


# The thousandths of a blank from a read's beginning to the last of its sectors.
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
	next(asked)
	var r := {"from": at, "left": 0, "sectors": sectors, "in": false, "done": done, "kept": kept}
	ring.append(r)
	if ring.size() == 1:
		_sent(r)
	return r


# @port engine -- the drive sent to a request's place, the read after it and the checksum of a plain one
func _sent(r: Dictionary) -> void:
	r["left"] = (SEEK if absi(int(r["from"]) - head) > NEAR else AT_HAND) + reads(int(r["sectors"])) + summed(r)
	head = int(r["from"])


# @port helper -- file_checksum's part of a request's end: a bank's piece and a stream's have none
static func summed(r: Dictionary) -> int:
	return 0 if r["kept"] else SUM * int(r["sectors"])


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


# An entry of textures (type 0x40): sixteen sectors of it asked for at a time,
# the next once the frame has sent the last into VRAM (look). The port's
# materials have the pictures already: it is the drive's time, by which what is
# asked for after them waits.
# @port engine -- queue_vram_stream (0x80019e48)
func stream(archive: int, entry: int) -> void:
	var r := ask(place(archive, entry), mini(PIECE, length(archive, entry)), func(_r): pass, true)
	r["by"] = PIECE


# @port engine -- res_upload_vram (0x80018cd0), the loop's fourteenth: a stream's piece that is in sent, and the next asked for or the stream over
func look() -> void:
	if ring.is_empty() or int(ring[0].get("by", 0)) == 0 or not ring[0]["in"]:
		return
	var r: Dictionary = ring[0]
	var left := ends(int(r["from"])) - int(r["from"]) - int(r["sectors"])
	if left <= 0:
		over(r)
	else:
		again(r, mini(int(r["by"]), left))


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


# @port engine -- a vertical blank of the drive's reading
func blank() -> void:
	var n := maxi(A_BLANK - lead, 0)
	lead = maxi(lead - A_BLANK, 0)
	_runs(n)


# @port check -- the drive on to where in the frame it is asked, the blanks after it as many shorter
func on_to(n: int) -> void:
	if n > lead:
		_runs(n - lead)
		lead = n


# @port check -- the same, to the next of `asked` or `drawn`
func next(of: Array) -> void:
	if not of.is_empty():
		on_to(int(of.pop_front()))


# @port engine -- so many thousandths of a blank of it, one read after another
func _runs(n: int) -> void:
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
	look()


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


# What game_main has the drive read before the title's screen, each waited for:
# LOAD.MSG behind three sectors of directories, and with its picture up
# init_level_state's -- the archives' own directories, ten more; the tables of
# entry 97; the resident textures of entry 96, sixteen sectors at a time; the
# resident bank, its header and its pieces; the model of the weapon in hand. What
# comes by the piece is asked for on in res_upload_wait's turns of two blanks. In the
# game's own run of it, by the recordings' drive, 18 blanks and then 373.
# @port engine -- the thousandths of a blank of the first, or of the others
static func begins(card: bool) -> int:
	if card:
		return 3 * (AT_HAND + reads(1)) + AT_HAND + reads(CARD) + A_BLANK
	var t := 11 * (AT_HAND + reads(1)) + 2 * (SEEK + A_BLANK) + AT_HAND + reads(length(2, 0))
	for e in [0x61, 0x62]:
		t += AT_HAND + reads(length(4, e)) + SUM * length(4, e)
	for n in range(length(4, 0x60), 0, -PIECE):
		t += ceili((AT_HAND + reads(mini(n, PIECE))) / (2.0 * A_BLANK)) * 2 * A_BLANK
	for _n in range(length(2, 1), 0, -BANK):           # a bank's last piece is read whole
		t += ceili((AT_HAND + reads(BANK)) / (2.0 * A_BLANK)) * 2 * A_BLANK
	return t


# @port data -- the sector an archive's entry begins at, off models.json (tools/models.py sizes); -1 for one it has not
static func place(archive: int, entry: int) -> int:
	if places.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://models.json")) \
			if FileAccess.file_exists("res://models.json") else null
		places = d.get("disc", [[]]) if typeof(d) == TYPE_DICTIONARY else [[]]
	var of: Array = places[archive] if archive < places.size() else []
	return int(of[entry]) if entry >= 0 and entry < of.size() else -1


# @port helper -- the sector at which the entry that has the sector `at` ends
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
