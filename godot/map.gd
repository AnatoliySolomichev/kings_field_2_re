class_name KFMap
extends RefCounted
# The map the fairy's map (thing 96) shows: which of a level's 160
# rectangles the player has seen, as the game keeps it, byte for byte.
#
#   level_map_rects (0x801ba6fc)  block 5 of the level's entry 3n + 1, copied
#                                 whole by level_load: 160 records of x, z,
#                                 width and height in half cells; one of all
#                                 zeroes is an empty slot
#   map_seen_bits (0x801b56cc)    20 bytes a level for 32 levels, a bit for
#                                 each rectangle, the first one the top bit;
#                                 game_main zeroes it, a save carries it
#                                 (+0x571e), a death without the crystal
#                                 leaves it
#   the walked cells (0x801b594c) 80 rows of 10 bytes, a row an x cell and a
#                                 bit a z cell, the first the top bit: the
#                                 cell the player stands in, every frame
#                                 (player_controller); level_load zeroes it
#
# map_mark_seen, when the world changes under the player -- the level left
# (object_trigger, object_interact, player_controller's revive) and the map
# opened -- marks each rectangle not yet seen that holds a walked cell, and
# the walked cells are zeroed after it.
#
# @exe game

const SEEN := 0x801B56CC
const WALKED := 0x801B594C
const RECTS := 0x801BA6FC
const LEVEL_LOADED := 0x8018FADD
const SLOTS := 160

static var seen := PackedByteArray()     # map_seen_bits, 32 x 20
static var walked := PackedByteArray()   # the walked cells, 80 x 10
static var rects := PackedByteArray()    # level_map_rects of the level in hand, 160 x 4
static var level := 0                    # level_loaded


# What game_main's block_zero leaves (0x80014d00): no rectangle of any
# level seen.
# @orig game:0x80014cf8 game_main+0x124  status:verified -- map_seen_bits zeroed with the rest of the tables at the start, and the walked cells before it: tools/routines.py map_tables_cases, 8 of 8 runs of the game's own stretch from 0x80014ce0 over strewn tables; the self-test
static func clear() -> void:
	seen = PackedByteArray()
	seen.resize(32 * 20)
	walked = PackedByteArray()
	walked.resize(80 * 10)


# The level's rectangles in, as level_load copies them, and the walked
# cells zeroed, as it zeroes them (0x800184e4).
# @orig game:0x800184e4 level_load+0x18c  status:verified -- the walked cells zeroed as a level comes in, the seen kept: tools/routines.py map_tables_cases, 8 of 8 runs of the game's own stretch from 0x800184d8 over strewn tables; the self-test. level_map_rects off maprects.bin, which is block 5 of the level's entry 3n + 1 as level_load copies it, not compared there
static func level_in(lv: int) -> void:
	if seen.size() != 32 * 20:
		clear()
	level = lv
	walked = PackedByteArray()
	walked.resize(80 * 10)
	rects = PackedByteArray()
	rects.resize(SLOTS * 4)
	if FileAccess.file_exists("res://maprects.bin"):
		var all := FileAccess.get_file_as_bytes("res://maprects.bin")
		if all.size() >= (lv + 1) * SLOTS * 4:
			rects = all.slice(lv * SLOTS * 4, (lv + 1) * SLOTS * 4)


# @port helper -- the bit of k in a run of bytes from o, the first the top bit
static func _bit(b: PackedByteArray, o: int, k: int) -> bool:
	return (int(b[o + (k >> 3)]) >> (7 - (k & 7))) & 1 == 1


# player_controller's first stretch: the cell the player stands in (its x
# cell a row, its z cell a bit) marked walked. The game marks it while no
# level change is going on, or one is (level_change_busy 1) and its phase
# (0x8018fad6) is past 0..3 and 0xf0; the port keeps both in KFGame
# (level_change_busy, level_change_phase; 0 at rest, so play marks every
# frame). It asks nothing of the place: a player thrown west or south of the
# grid marks before the table, and before the table are map_seen_bits.
# @orig game:0x800310b0 player_controller+0xe4  status:verified -- whole: the cell's bit behind the busy/phase gate (KFGame.level_change_busy and level_change_phase; 0 at rest, a change synchronous in the port); tools/routines.py map_walk_cases, 600 of 600 runs of the game's own stretch from 0x80031010 over strewn busy, phases and places, eight cells past the grid west and south among them; the self-test. Past the grid east it writes behind the table, where nothing reads
static func walk(px: int, pz: int) -> void:
	if KFGame.level_change_busy != 0:
		var busy := int(KFGame.level_change_busy)
		var ph := int(KFGame.level_change_phase)
		if busy != 1 or ph == 0 or ph == busy or ph == 2 or ph == 3 or ph == 0xF0:
			return
	if walked.size() != 80 * 10:
		walked.resize(80 * 10)
	var cz := pz >> 11
	var o := (px >> 11) * 10 + (pz >> 14)
	var mark := (1 << (7 - cz % 8)) & 0xFF      # a cell south of the grid is past the byte, but each eighth
	if o >= 0 and o < walked.size():
		walked[o] = int(walked[o]) | mark
	elif o < 0 and o >= -seen.size():
		seen[seen.size() + o] = int(seen[seen.size() + o]) | mark


# map_mark_seen: each rectangle of the level in hand, from the last slot to
# the first, not yet seen and holding a walked cell -- its cells, in whole
# ones, x (+0) / 2 for (+2) / 2 and z (+1) / 2 for (+3) / 2 -- marked seen.
# Over seen, walked and rects; `seen` comes back.
# @orig game:0x8001bea8 map_mark_seen  status:verified -- the game's own over random walked cells, seen bits and levels, every byte of map_seen_bits (tools/against.py)
static func mark_seen() -> PackedByteArray:
	var base := 20 * level
	for k in range(SLOTS - 1, -1, -1):
		if base + (k >> 3) >= seen.size() or _bit(seen, base, k):
			continue
		var r := 4 * k
		var x0 := int(rects[r]) >> 1
		var z0 := int(rects[r + 1]) >> 1
		var x1 := x0 + (int(rects[r + 2]) >> 1)
		var z1 := z0 + (int(rects[r + 3]) >> 1)
		var hit := false
		for cx in range(x0, x1):
			for cz in range(z0, z1):
				var o := cx * 10 + (cz >> 3)
				if o >= 0 and o < walked.size() and _bit(walked, cx * 10, cz):
					hit = true
					break
			if hit:
				break
		if hit:
			var o := base + (k >> 3)
			seen[o] = int(seen[o]) | (1 << (7 - (k & 7)))
	return seen


# What the three callers do as the level is left: map_mark_seen, then the
# walked cells zeroed (block_zero(0x801b594c, 0, 0xc8)), before
# level_state_write.
# @orig game:0x80017ed0 object_trigger+0x258  status:verified -- map_mark_seen and the walked cells zeroed before level_state_write, as the level is left: tools/routines.py map_tables_cases, 8 of 8 runs of the game's own stretch to 0x80017eec over strewn seen bits, walked cells, rectangles inside the grid and levels -- every byte of both tables; the self-test. object_interact's (0x8005e9d0) and player_controller's (0x80031dd0) the same
static func leave() -> void:
	if rects.size() != SLOTS * 4:
		return
	mark_seen()
	walked = PackedByteArray()
	walked.resize(80 * 10)
