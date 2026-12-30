class_name KFModels
extends RefCounted
# Which models are in the console's memory: the creatures' (MO.T, model_table
# 0x80 + n), the objects' (MO.T from entry 0x80, 0x100 + the type) and the
# level's own (MOF.T, 0x22c + 32 level + n), read off the disc as render_walk
# first sees what they are of, into one heap of 0x4d800 bytes at 0x800c8954
# (heap.gd). One not in yet, or for which there is no room, is not drawn; one
# no longer seen stays until its room is wanted. The resident bank, the
# weapon's, the sky's and the arrow's (below 0x68) are always there.
#
# The port's own models are Godot's and all at hand: what is kept here is only
# whether the game would have each. Off -- a scene run by itself, and the
# checks, whose game side has every model given to it -- all are.
#
# @exe game

const TABLE := 0x801A92B0            # model_table: a word a model, its block's bytes
const LEVEL := 0x22C                 # the level's own 32, for its block's number times 32
const FILM := 0x629                  # str_play's three buffers, 0x801aab54 and after
const COUNT := 0x62C
const HEAP := 0x800C8954
const SIZE := 0x4D800
const RESIDENT := 0x68               # model_ptr asks nothing of a model below it
const LET_GO := 1                    # the blocks' states, as the heap has them
const HERE := 2
const COMING := 3
const FILMS := [0x10000, 0x10000, 0x3C00]    # and their sizes

static var on := false
static var given := false            # the checks': every model is given, as to the game's side of them
static var told = null               # recordcheck.gd's: those the game had, by their numbers, or null
static var told_from := {}           # and of one that came in while the objects were being drawn, the first slot it was there for
static var m := PackedByteArray()    # the heap's headers in their places; what the blocks hold is not kept
static var table := PackedByteArray()        # model_table
static var sizes := []               # models.json: MO.T's entries' bytes, and MOF.T's
static var calls = null              # the self-test's: what is asked of the disc


# The heap made, as game_main makes it, and nothing in it.
# @orig game:0x80014e44 game_main+0x270  status:transcribed -- sub_8001937c(0x800c8954, 0x4d800); model_table as the block_zero before it leaves it
static func start() -> void:
	if given:
		return
	if sizes.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://models.json")) \
			if FileAccess.file_exists("res://models.json") else null
		if typeof(d) != TYPE_DICTIONARY:
			return
		sizes = [d["objects"], d["level"]]
	m = PackedByteArray()
	m.resize(SIZE)
	table = PackedByteArray()
	table.resize(4 * COUNT)
	KFHeap.init(m, HEAP, HEAP, SIZE)
	on = true


# @port helper -- a word of model_table, the address its model is at or 0
static func at(model: int) -> int:
	return table.decode_u32(4 * model)


# @port helper -- the state of the block a model is in (sub_8001947c)
static func state(p: int) -> int:
	return m[p - KFHeap.HEADER - HEAP]


# @port helper -- and the state written (sub_80019474)
static func mark(p: int, v: int) -> void:
	m[p - KFHeap.HEADER - HEAP] = v


# Whether a model can be drawn: in memory, seen last frame or not.
# @orig game:0x800405e8 model_ptr  status:verified -- tools/models.py, after every frame of 200 runs of the game's own over strewn marks and reads; with F4 on every model is at hand (IMPROVEMENTS.md 6)
static func here(model: int) -> bool:
	if told != null and model >= RESIDENT:
		return told.has(model)
	if not on or model < RESIDENT or KFGame.enhanced:
		return true
	var p := at(model)
	return p != 0 and state(p) in [LET_GO, HERE]


# The number of the level in hand, the first byte of its block, by which its
# own models stand in model_table; or of the one on its way, once it stands.
# @port helper -- current_level_block, or pending_level where model_of_type (0x80040580) and render_walk (0x8004156c) take that
static func level_block() -> int:
	if KFGame.level_standing >= 0:
		return KFGame.level_standing
	return int(KFGame.block[0]) if not KFGame.block.is_empty() else maxi(KFGame.level, 0)


# A type's model: below 300 its own, above the level's.
# @port helper -- model_of_type (0x80040568), whose copy tools/tmd.py model_of is
static func of_type(type: int) -> int:
	return type + 0x100 if type < 300 else type + 0x20 * level_block() + 0x100


# render_walk's marks against what is in memory: a marked model with no block
# asked for, a marked one let go wanted again, one not marked let go unless it
# is still on its way.
# @orig game:0x800409c8 models_keep  status:verified -- tools/models.py: model_table and every block's header after every one of 200 runs' frames of the game's own, its heap, its queue and its reads' ends its own; the self-test this to it
static func keep(archive: int, entry: int, model: int, marks: PackedByteArray, count: int) -> void:
	for i in count:
		var p := at(model + i)
		if i < marks.size() and marks[i] != 0:
			if p == 0:
				_ask(archive, entry + i, model + i)
			elif state(p) == LET_GO:
				mark(p, HERE)
		elif p != 0 and state(p) != COMING:
			mark(p, LET_GO)


# A model's read: a block of its entry's size, if there is room, on its way
# until the read is in -- when it is made ready and can be drawn.
# @orig game:0x80040830 sub_80040830  status:verified -- through models_keep's check, the callback at 0x80040658 with it: the state alone, sub_8003591c's work on the model being the tools'
static func _ask(archive: int, entry: int, model: int) -> void:
	var of: Array = sizes[archive]
	var size := int(of[entry]) if entry < of.size() else 0
	var p := _take(size, TABLE + 4 * model)
	if p == 0:
		return
	mark(p, COMING)
	if calls != null:
		calls.append([archive, entry, p])
	KFAudio.get_audio().disc.ask(KFDisc.place(archive, entry), (size + KFDisc.SECTOR - 1) / KFDisc.SECTOR, func(_r): mark(p, HERE))


# A block of the heap with its owner in model_table, whatever is on its way
# read in first if the heap has to be compacted. A heap with not a byte to
# spare, every block in use, has none to give: the game, asked for one then,
# writes over the heap's end and never comes back (tools/models.py).
# @port helper -- heap.gd take, its owners' window model_table
static func _take(size: int, owner: int) -> int:
	if _full():
		return 0
	KFHeap.side = table
	KFHeap.side_at = TABLE
	KFHeap.bare = true
	KFHeap.waiter = func(): KFAudio.get_audio().disc.wait()
	var p := KFHeap.take(m, HEAP, HEAP, size, owner)
	table = KFHeap.side
	KFHeap.side = PackedByteArray()
	KFHeap.side_at = 0
	KFHeap.bare = false
	KFHeap.waiter = Callable()
	return p


# @port helper -- no block of the heap free or let go
static func _full() -> bool:
	var b := HEAP
	for _i in COUNT:
		var st := int(m[b - HEAP])
		if st == KFHeap.END:
			return true
		if st in [KFHeap.FREE, LET_GO]:
			return false
		b = KFHeap.after(m, HEAP, b)
	return true


# The heap's blocks: [the address of the bytes, the state, the size, the owner].
# @port check -- the heap as tools/models.py blocks reads the game's
static func blocks() -> Array:
	var out := []
	var b := HEAP
	for _i in COUNT:
		var st := int(m[b - HEAP])
		if st == KFHeap.END:
			break
		out.append([b + KFHeap.HEADER, st, m.decode_u32(b - HEAP + 4),
			m.decode_u32(b - HEAP + 8) if st != KFHeap.FREE else 0])
		b = KFHeap.after(m, HEAP, b)
	return out


# The 32 models of a level left, let go: their room is there to be taken.
# @orig game:0x800290d8 sub_800290d8  status:verified -- tools/models.py, between the frames of the same runs
static func leave(block: int) -> void:
	if on and block < 0x20:
		_let_go(LEVEL + 0x20 * block, 0x20)


# @port helper -- a row of models let go but for those on their way
static func _let_go(model: int, count: int) -> void:
	for i in count:
		var p := at(model + i)
		if p != 0 and state(p) != COMING:
			mark(p, LET_GO)


# A film's three buffers, taken before it plays out of the same heap, every
# model let go, and given back after.
# @orig game:0x80060d50 str_play+0x30  status:transcribed -- the creatures', the objects' and the level's models let go, the buffers taken in their order; what is on its way waited for
static func film(block: int, begins: bool) -> void:
	if not on:
		return
	if not begins:
		for i in FILMS.size():
			var q := at(FILM + i)
			if q != 0:
				mark(q, LET_GO)
		return
	KFAudio.get_audio().disc.wait()
	_let_go(0x80, 0x80)
	_let_go(0x100, 0x12C)
	_let_go(LEVEL + 0x20 * block, 0x20)
	for i in FILMS.size():
		var p := at(FILM + i)
		if p == 0:
			_take(FILMS[i], TABLE + 4 * (FILM + i))
		else:
			mark(p, HERE)
