class_name KFHeap
extends RefCounted
# The game's block allocator, over a heap in RAM -- level_state's 0x5000
# bytes among them, which a save carries whole, so the port keeps it as the
# game does, byte for byte.
#
# A heap is blocks one after another, each a 0xc-byte header and its bytes:
#
#   +0  the state: 0 free, 1 to be given back (its owner told), 2 in use,
#       3 being loaded into (compaction waits for it); 0xff the end
#   +4  the bytes after the header, a word
#   +8  the owner: where the block's address is kept, which the allocator
#       zeroes when it takes the block back and rewrites when it moves it
#
# These run over a window of RAM -- `m`, its first byte at address `at` --
# and take and give addresses as the game's own do; a byte outside the
# window reads 0 and a write there is lost -- but for a second, small window
# (`side`, from `side_at`), where a caller keeps the owners when they are not
# beside the heap: level_state_write's 32 pointers are on the game's stack.
#
# @exe game

const HEADER := 0xC
const END := 0xFF
const FREE := 0
const GIVE_BACK := 1
const USED := 2
const LOADING := 3
const SPLIT := 0x80C          # the least that is left a block of its own
const WALK := 0x10000         # the most blocks a walk goes through: a torn heap would not end

static var side := PackedByteArray()
static var side_at := 0
static var bare := false              # the blocks' headers alone are kept (models.gd): a block moved is its header
static var waiter := Callable()       # what waits for the disc when a block is on its way (res_wait)


# @port helper -- a byte of the window or the side one, 0 outside both
static func r8(m: PackedByteArray, at: int, a: int) -> int:
	var o := (a & 0xFFFFFFFF) - at
	if o >= 0 and o < m.size():
		return int(m[o])
	o = (a & 0xFFFFFFFF) - side_at
	return int(side[o]) if o >= 0 and o < side.size() else 0


# @port helper -- a word of the window, little-endian, 0 outside it
static func r32(m: PackedByteArray, at: int, a: int) -> int:
	return r8(m, at, a) | (r8(m, at, a + 1) << 8) | (r8(m, at, a + 2) << 16) | (r8(m, at, a + 3) << 24)


# @port helper -- a byte into the window or the side one, lost outside both
static func w8(m: PackedByteArray, at: int, a: int, v: int) -> void:
	var o := (a & 0xFFFFFFFF) - at
	if o >= 0 and o < m.size():
		m[o] = v & 0xFF
		return
	o = (a & 0xFFFFFFFF) - side_at
	if o >= 0 and o < side.size():
		side[o] = v & 0xFF


# @port helper -- a word into the window, little-endian
static func w32(m: PackedByteArray, at: int, a: int, v: int) -> void:
	for i in 4:
		w8(m, at, a + i, v >> (8 * i))


# @port helper -- the block after a block: its header, its bytes, the next header
static func after(m: PackedByteArray, at: int, b: int) -> int:
	return (b + r32(m, at, b + 4) + HEADER) & 0xFFFFFFFF


# The heap made: one free block of all but its header and the end's word,
# and the end (0xff) in the last word.
# @orig game:0x8001937c sub_8001937c  status:verified -- the game's own through reset_story_flags, which every case of level_state_write's starts from now and then (tools/against.py)
static func init(m: PackedByteArray, at: int, heap: int, size: int) -> void:
	w8(m, at, heap, FREE)
	w32(m, at, heap + 4, size - 0x10)
	w8(m, at, heap + size - 4, END)


# A block taken back: free, and its owner, if it has one, zeroed and
# forgotten.
# @orig game:0x80019088 sub_80019088  status:verified -- through sub_80019454, sub_800190a8 and sub_80019294 (tools/against.py)
static func release(m: PackedByteArray, at: int, b: int) -> void:
	var owner := r32(m, at, b + 8)
	w8(m, at, b, FREE)
	if owner != 0:
		w32(m, at, owner, 0)
		w32(m, at, b + 8, 0)


# What the owner holds back: the block whose bytes begin at `p`.
# @orig game:0x80019454 sub_80019454  status:verified -- the game's own over strewn heaps and owners (tools/against.py)
static func give_back(m: PackedByteArray, at: int, p: int) -> void:
	release(m, at, p - HEADER)


# From `start`, a free block, the free ones after it taken into it, up to
# the first that is not free. A start that is not free walks on to the
# first that is, and what follows that is taken into the start all the
# same -- the game's own, which its callers never ask for.
# @orig game:0x80019004 sub_80019004  status:verified -- through sub_800190a8 (tools/against.py)
static func merge(m: PackedByteArray, at: int, start: int) -> void:
	var a := start
	if r8(m, at, a) == END:
		return
	for _i in WALK:
		if r8(m, at, a) != FREE:
			a = after(m, at, a)
		else:
			a = after(m, at, a)
			if r8(m, at, a) != FREE:
				return
			w32(m, at, start + 4, r32(m, at, start + 4) + HEADER + r32(m, at, a + 4))
		if r8(m, at, a) == END:
			return


# A block of at least `want` bytes, or 0: the first free one big enough;
# else the first run of blocks to be given back whose span, less a header,
# is big enough -- each given back, and the run made one free block.
# @orig game:0x800190a8 sub_800190a8  status:verified -- the game's own over strewn heaps, free, in use and to be given back, through sub_8001939c (tools/against.py)
static func find(m: PackedByteArray, at: int, heap: int, want: int) -> int:
	var b := heap
	for _i in WALK:
		if r8(m, at, b) == END:
			break
		if r8(m, at, b) == FREE and r32(m, at, b + 4) >= want:
			return b
		b = after(m, at, b)
	b = heap
	for _i in WALK:
		if r8(m, at, b) == END:
			return 0
		if r8(m, at, b) != GIVE_BACK:
			b = after(m, at, b)
			continue
		var first := b
		for _j in WALK:
			b = after(m, at, b)
			if r8(m, at, b) != GIVE_BACK:
				break
		if ((b - first - HEADER) & 0xFFFFFFFF) < want:
			continue
		b = first
		for _j in WALK:
			release(m, at, b)
			b = after(m, at, b)
			if r8(m, at, b) != GIVE_BACK:
				break
		merge(m, at, first)
		return first
	return 0


# The blocks on their way waited for: while one of the heap's is, res_wait.
# @orig game:0x800191f8 sub_800191f8  status:verified -- tools/models.py: the heap compacted with reads under way among the 200 runs of the game's own
static func _settle(m: PackedByteArray, at: int, heap: int) -> void:
	var b := heap
	for _i in WALK:
		if r8(m, at, b) == END:
			return
		if r8(m, at, b) == LOADING:
			waiter.call()
		b = after(m, at, b)


# Compaction: the blocks to be given back given back, every block in use
# moved down over the free ones in order -- its owner told where it went --
# and all that is left one free block at the end.
# @orig game:0x80019294 sub_80019294  status:verified -- the game's own over strewn heaps, through sub_8001939c (tools/against.py)
static func compact(m: PackedByteArray, at: int, heap: int) -> void:
	if waiter.is_valid():
		_settle(m, at, heap)
	var dst := heap
	var cur := heap
	if r8(m, at, heap) != END:
		for _i in WALK:
			var nxt := after(m, at, cur)
			var st := r8(m, at, cur)
			if st == GIVE_BACK:
				release(m, at, cur)
				st = r8(m, at, cur)
			if st == USED:
				if cur == dst:
					dst = nxt
				else:
					var n := ((r32(m, at, cur + 4) + HEADER) & 0xFFFFFFFF) >> 2
					var whole := 4 * n
					if bare:
						n = HEADER / 4
					var s := cur
					var d := dst
					for _w in n:
						w32(m, at, d, r32(m, at, s))
						s += 4
						d += 4
					w32(m, at, r32(m, at, dst + 8), dst + HEADER)
					dst = (dst + whole) & 0xFFFFFFFF
			cur = nxt
			if r8(m, at, cur) == END:
				break
	w8(m, at, dst, FREE)
	w32(m, at, dst + 4, cur - dst - HEADER)


# A block of `size` bytes for `owner` (a word that is to hold its address,
# or 0): found, or found after compaction, or 0. What is left of a block
# found is a free block of its own if it is 0x80c or more, else the block
# takes it all. The block in use, its owner given its address.
# @orig game:0x8001939c sub_8001939c  status:verified -- the game's own over strewn heaps -- free, in use, to be given back, too full -- and sizes, every byte of the heap and the owners (tools/against.py)
static func take(m: PackedByteArray, at: int, heap: int, size: int, owner: int) -> int:
	var b := find(m, at, heap, size)
	if b == 0:
		compact(m, at, heap)
		b = find(m, at, heap, size)
		if b == 0:
			return 0
	var whole := r32(m, at, b + 4)
	var rest := (whole - HEADER - size) & 0xFFFFFFFF
	if rest >= 0x80000000:
		rest -= 0x100000000
	var used := size
	if rest >= SPLIT:
		w8(m, at, b + size + HEADER, FREE)
		w32(m, at, b + size + 0x10, rest)
		w32(m, at, b + size + 0x14, 0)
	else:
		used = whole
	w8(m, at, b, USED)
	w32(m, at, b + 4, used)
	w32(m, at, b + 8, owner)
	if owner != 0:
		w32(m, at, owner, b + HEADER)
	return b + HEADER
