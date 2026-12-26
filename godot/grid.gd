class_name KFGrid
extends RefCounted
# The level grid as the game keeps it: 80 x 80 cells of 10 bytes at
# level_grid (0x801d4464), byte for byte at the game's offsets -- the step
# from the port's own collision fields to the game's layout, as objtable.gd is
# for the objects (AGENT.md, "Porting a routine"; BACKLOG.md §12).
#
# A cell is two five-byte layers: +0..+4 the lower, +5..+9 the upper. Of each
# layer: +0 the tile drawn (0xf0 and above not drawn), +1 the height in 128ths,
# +2 the rotation in its low two bits and the occupancy count above them
# (grid_mark), +3 the collision shape, +4 the lighting class in its low six
# bits and 0x40 a fence to the creatures (FORMATS.md, "The level grid").
#
# It starts as level_load copies it off the disc (entry 3n, gridNN.bin from
# tools/level3d.py) and the port's own load_object_placement (objplace.gd)
# stamps the doors and rooms into it. The collision still reads collNN.json,
# made from the same grid as tools/objload.py leaves it; the self-test holds
# the two to each other cell by cell.
#
# @exe game

const BASE := 0x801D4464              # level_grid
const W := 80
const CELL := 10
const SIZE := W * W * CELL            # 64000

static var bytes := PackedByteArray()
static var level := -1
# The bytes the view's shades take for the +5 of a cell outside the grid,
# ABOVE before its first and the rest after its last (tools/view.py edges).
const ABOVE := 1200
static var edges := PackedByteArray()


# @port data -- gridNN.bin, the grid as level_load copies it off the disc (entry 3n), as tools/level3d.py writes it
static func load_raw(lv: int) -> bool:
	level = lv
	load_edges(lv)
	var path := "res://grid%02d.bin" % lv
	if not FileAccess.file_exists(path):
		bytes = PackedByteArray()
		bytes.resize(SIZE)
		return false
	bytes = FileAccess.get_file_as_bytes(path)
	if bytes.size() != SIZE:
		bytes.resize(SIZE)
		return false
	return true


# @port data -- edgesNN.bin, as tools/level3d.py writes it
static func load_edges(lv: int) -> void:
	var path := "res://edges%02d.bin" % lv
	var old := edges
	edges = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
	if old.size() == edges.size() and edges.size() > ABOVE + 4:      # an entry shorter than the last leaves that one's end
		for i in range(edges.decode_u16(edges.size() - 4), edges.decode_u16(edges.size() - 2)):
			edges[i] = old[i]


# @port helper -- the byte the game finds for +5 of the cell of flat index i outside the grid
static func edge(i: int) -> int:
	var at := ABOVE + (i if i < 0 else i - W * W)
	return int(edges[at]) if at >= 0 and at < edges.size() else 0


# @port helper -- the offset of cell (cx, cz) in the grid
static func at(cx: int, cz: int) -> int:
	return (cz * W + cx) * CELL


# The layer an object stands on, as the game picks it everywhere: the lower
# for a record whose +0 is 1, the upper otherwise.
# @port helper -- the offset of the layer of cell (cx, cz) a record's +0 picks
static func layer_at(cx: int, cz: int, b0: int) -> int:
	return at(cx, cz) + (0 if b0 == 1 else 5)


# @port helper -- whether a game address is inside the grid
static func has(a: int) -> bool:
	return a >= BASE and a < BASE + SIZE


# @port helper -- a byte of the grid at a game address
static func rd(a: int) -> int:
	return int(bytes[a - BASE])


# @port helper -- a byte into the grid at a game address
static func wr(a: int, v: int) -> void:
	bytes[a - BASE] = v & 0xFF
