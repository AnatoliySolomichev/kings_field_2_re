class_name KFView
extends RefCounted
# Which cells the game sees: view_table_build (0x80034bf4) and its two shades,
# view_bits_at and view_bits_around -- tools/view.py, line for line, which
# the game's own view_table_build holds (1120 of 1120 runs over every level,
# the table, the corner and all of RAM but the stack). FORMATS.md, "Which
# cells go this way".
#
# The table is 25 by 25 bytes about the eye's cell: 0x1e near and in the view
# cone, 0x1a in the cone within zone_view_byte, 8 within 16 cells, 0 else,
# and the runs beyond the cells with no upper tile (+5 0xfd..0xff) cleared.
# What reads it ANDs a record's +0 (2 for a placed thing) or a creature's +3:
# creature_seen and effect_seen below are render_walk's tests, which
# actors.gd, effects.gd and props.gd ask of the frame's table (player.gd's
# _see builds it once a frame).
#
# Near the edges the game's shades read past the grid: the neighbouring row
# through a column out of range, as the port does, and before its first row
# and after its last what else lies there -- the weapons' table, the end of
# the level's entry, its tile shapes -- which are the same whenever a level is
# played (KFGrid.edges). Until 2026-12-26 the port took those as 0.
#
# @exe game

const W := 25
const CELLS := 625
const COPIED := 624              # block_copy's 0x9c words: the last cell never written

var coll: KFCollision
var table := PackedByteArray()   # view_table, 0x801aec84
var ox := 0                      # the window's corner in cells, 0x801aec74
var oz := 0                      # and 0x801aec78
var words := [0, 0, 0, 0]        # 0x801aec6c..0x801aec78
var eye_cx := 0                  # the eye's cell, view_pose_set's 0x801aec64
var eye_cz := 0                  # and 0x801aec68


# @port helper -- a halfword, sign-extended
static func s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v >= 0x8000 else v


# @port helper -- a word's low 32 bits, signed
static func s32(v: int) -> int:
	v &= 0xFFFFFFFF
	return v - 0x100000000 if v & 0x80000000 else v


# @port helper -- an edge's step, ((sn << 4) + k + 0xc7ff) << 4 >> 16 in 32 bits
static func _edge(sn: int, k: int) -> int:
	return s32(s32((sn << 4) + k + 0xC7FF) << 4) >> 16


# @port helper -- the grid's byte +5 at (col, row) by the flat index, and what lies round the grid
func _upper(col: int, row: int) -> int:
	var i := row * 80 + col
	if coll == null:
		return 0
	if i < 0 or i >= coll.upper.size():
		return KFGrid.edge(i)
	return coll.upper[i]


# The pitch folded into 0..0x400 gives the half-angle, 0x1b8 + 584 p >> 10,
# about the yaw + 0x400; the cone's two edges are lines through the window,
# and each of the 625 cells is 0x1e, 0x1a, 8 or 0 by its square distance to
# the eye's cell and the cone; two crosses of five laid over.
# @orig game:0x80034bf4 view_table_build  status:verified 1120/1120 -- tools/view.py, against the game's own over every level; the self-test this to it; what lies round the grid 21 of 21 snapshots' (edges_check)
func build(pitch: int, yaw: int, ex: int, ez: int, zone: int, player_state: int) -> void:
	eye_cx = ex
	eye_cz = ez
	var p := pitch & 0xFFF
	var y := s16(yaw) + 0x400
	if not p < 0x801:
		p = 0x1000 - p
	if not p < 0x401:
		p = 0x800 - p
	var v := ((((p << 3) + p) << 3) + p) << 3
	if v < 0:
		v += 0x3FF
	var half := (v >> 10) + 0x1B8
	var c := coll.game_cos(y)
	var sn := coll.game_sin(y)
	var c1 := coll.game_cos(y - half)
	var sn1 := coll.game_sin(y - half)
	var c2 := coll.game_cos(y + half)
	var sn2 := coll.game_sin(y + half)
	var kc := c - 12 * c
	var ks := sn - 12 * sn
	var t2 := (kc + 0xC7FF) >> 12
	var t1 := (ks + 0xC7FF) >> 12
	var t0 := s16(t1)
	var a3 := s16(t2)
	var st6 := _edge(sn1, ks) - t0
	var st1 := _edge(c1, kc) - a3
	var st0 := _edge(sn2, ks) - t0
	var st2 := _edge(c2, kc) - a3
	var fp := s32(-st6 * a3) + s32(st1 * t0)
	var s3 := s32(-st0 * a3) + s32(st2 * t0)
	var col := ((0xC7FF - (c << 3)) & 0xFFFFFFFF) >> 12
	var row := ((0xC7FF - (sn << 3)) & 0xFFFFFFFF) >> 12
	var far := zone * zone
	if not half < 0x258:
		far = s32(zone * zone * coll.game_cos(half >> 1)) >> 12
	var t7 := s16(col)
	var t6 := s16(row)
	var out := PackedByteArray()
	out.resize(CELLS)
	var a2 := 0
	var acc_a := 0
	var acc_t0 := 0
	var acc_t1 := 0
	var acc_t2 := 0
	var t4 := 0
	for i in CELLS:
		if not a2 < 0x19:
			acc_t0 = 0
			acc_a = 0
			a2 = 0
			acc_t2 += st2
			acc_t1 += st1
			t4 += 1
		var dx := a2 - t7
		var dz := t4 - t6
		var d2 := (s32(dx * dx) + s32(dz * dz)) & 0xFFFFFFFF
		var e1 := s32(acc_a - acc_t1 + fp)
		var e2 := s32(acc_t0 - acc_t2 + s3)
		var inside := not e1 > 0 and not e2 < 0
		if d2 < 5:
			out[i] = 0x1E if inside else 0
		elif d2 < (far & 0xFFFFFFFF):
			out[i] = 0x1A if inside else 0
		elif d2 < 0x100:
			out[i] = 8
		else:
			out[i] = 0
		a2 += 1
		acc_t0 += st0
		acc_a += st6
	var ec := s16(col)
	var er := s16(row)
	for d in [[0, -1], [-1, 0], [0, 0], [1, 0], [0, 1]]:
		out[(er + d[1]) * W + ec + d[0]] = 0x1E
	if player_state != 0x11:
		var oc := s16(t2)
		var orow := s16(t1)
		for d in [[0, -1], [-1, 0], [0, 0], [1, 0], [0, 1]]:
			out[(orow + d[1]) * W + oc + d[0]] = 0
	ox = -(ec - ex)
	oz = -(er - ez)
	words = [s32(ec - ex), s32(er - ez), s32(ox), s32(oz)]
	_shade(out, ex, ez, (y & 0xFFF) < 0x800)
	if table.size() != CELLS:
		table.resize(CELLS)
	for i in COPIED:
		table[i] = out[i]


# The runs, by vec_angle of the cell less the eye: the angle's start, the step
# through the window, and 1 for a run left along the row, 2 right.
const RUNS := [[0x100, 0x18, 0], [0x300, -1, 1], [0x500, -0x1A, 0], [0x700, -0x19, 0],
	[0x900, -0x18, 0], [0xB00, 1, 2], [0xD00, 0x1A, 0]]


# Every seen cell with no upper tile (+5 0xfd, 0xfe or 0xff) clears the run
# beyond it, away from the eye: forward from the window's first cell, or back
# from its last, by the yaw's half -- 24 rows of 24, a row out of the grid
# stepping 26 cells where one in it steps 25, as the game's own do.
# @orig game:0x800345f4 view_shade_forward  status:verified -- through tools/view.py shade, which view_table_build's 1120 of 1120 runs hold
# @orig game:0x800348f4 view_shade_back  status:verified -- the same walk backwards
func _shade(out: PackedByteArray, ex: int, ez: int, forward: bool) -> void:
	var p := 0 if forward else CELLS - 1
	var step := 1 if forward else -1
	var row := oz if forward else oz + 0x18
	for _r in 0x18:
		var row_ok := row < 0x50 if forward else row > 0
		if not row_ok:
			p += step * 0x1A
			row += step
			continue
		var col := ox if forward else ox + 0x18
		for k in range(0x18, 0, -1):
			var col_ok := col < 0x50 if forward else col > 0
			if col_ok and p >= 0 and p < CELLS and out[p] != 0:
				var b := _upper(col, row)
				if ((b + 2) & 0xFF) < 2 or b == 0xFD:
					var ang := coll.vec_angle(col - ex, row - ez) & 0xFFFFFFFF
					_run(out, p, ang, k, forward)
			col += step
			p += step
		p += step
		row += step


# One run cleared from p, the cell itself first.
# @orig game:0x80034704 view_shade_forward+0x110  status:verified -- the eight runs, a label inside each shade
static func _run(out: PackedByteArray, p: int, ang: int, k: int, forward: bool) -> void:
	var d := 0x19
	var n := -1
	if ((ang - 0x100) & 0xFFFFFFFF) < 0xE00:
		var found := false
		for r in RUNS:
			if ((ang - int(r[0])) & 0xFFFFFFFF) < 0x200:
				d = int(r[1])
				if int(r[2]) == 1:
					n = (0x19 - k) if forward else k
				elif int(r[2]) == 2:
					n = k if forward else (0x19 - k)
				found = true
				break
		if not found:
			return
	while true:
		out[p] = 0
		p += d
		if p < 0 or CELLS - 1 < p:
			return
		if n >= 0:
			n -= 1
			if n == 0:
				return


# The byte of the cell (x, z) is in, 0 outside the window.
# @orig game:0x80040694 view_bits_at  status:verified -- through tools/view.py bits_at, which the game's own render_walk loops hold (walk_check); the self-test this to it
func bits_at(x: int, z: int) -> int:
	var c := (x >> 11) - ox
	var r := (z >> 11) - oz
	if c >= 0 and c < W and r >= 0 and r < W and table.size() == CELLS:
		return table[r * W + c]
	return 0


# The OR of the (2n + 1)^2 cells about the one (x, z) is in.
# @orig game:0x80040708 view_bits_around  status:verified -- through tools/view.py bits_around, the same
func bits_around(x: int, z: int, n: int) -> int:
	if table.size() != CELLS:
		return 0
	var c0 := (x >> 11) - ox - n
	var r0 := (z >> 11) - oz - n
	var v := 0
	for r in range(r0, r0 + 2 * n + 1):
		if r < 0 or r >= W:
			continue
		for c in range(c0, c0 + 2 * n + 1):
			if c >= 0 and c < W:
				v |= table[r * W + c]
	return v & 0xFF


# What render_walk asks of the table before it draws (tools/view.py
# creature_seen and effect_seen, which the game's own creature and effects
# loops hold). The frame's table is player.gd's, built once a frame from the
# view's pose; null where there is none (no collision), and then everything
# is drawn, as before.
static var frame: KFView = null

const SEEN_AROUND := 0x80000     # a creature's +0x28: the 7 by 7 cells about it
const SEEN_ANY := 0x2000         # and 0x10 with its +3: any cell in the cone


# A creature whose +9 is 1 is drawn while the view's byte at its place has a
# bit of its +3 -- the floor it stands on, 2 or 1: the table's 0x1e and 0x1a
# have the first and none has the second -- or of 0x10 too while its +0x28
# has 0x2000; with 0x80000 the OR of the 7 by 7 cells about it, against +3
# alone (the game reads it again there, without the 0x10).
# @orig game:0x80040bac render_walk+0xc8  status:verified 280/280 -- tools/view.py walk_check, the game's own creature loop over every level; the self-test this to it
# @orig game:0x80040d80 render_walk+0x29c  status:verified -- the 0x80000 branch, view_bits_around(3) against +3
func creature_seen(x: int, z: int, floor_bits: int, flags: int) -> bool:
	if flags & SEEN_AROUND:
		return (bits_around(x, z, 3) & floor_bits) != 0
	var want := floor_bits | (0x10 if flags & SEEN_ANY else 0)
	return (bits_at(x, z) & want) != 0


# An effect slot: +8 & 3 of 0 is not drawn, 2 drawn wherever it is, 1 or 3
# while the view's byte at its +0x18 has a bit of its +0xa.
# @orig game:0x8004167c render_walk+0xb98  status:verified 280/280 -- tools/view.py walk_check, the game's own effects loop over every level; the self-test this to it
func effect_seen(x: int, z: int, mode: int, mask: int) -> bool:
	match mode & 3:
		0:
			return false
		2:
			return true
	return (bits_at(x, z) & mask) != 0


# object_in_view (0x800407cc), class 0xf2's own test in render_walk: the
# eye's cell (view_pose_set's 0x801aec64, 0x801aec68) no more than +0x38
# cells across and +0x39 along from the record's place (+0x14, +0x1c) --
# each bound inclusive. Level 4's thirteen carry 80 and 80, so they are
# always drawn on its map.
# @orig game:0x800407cc object_in_view  status:verified 600/600 -- tools/routines.py in_view_cases, the game's own over strewn places, extents and eye cells; the self-test this to it
static func object_in_view(x: int, z: int, w: int, h: int, eye_x: int, eye_z: int) -> bool:
	var cz := z >> 11
	if eye_z < cz - h or cz + h < eye_z:
		return false
	var cx := x >> 11
	return not (eye_x < cx - w or cx + w < eye_x)


# An object of no class of its own is drawn while the view's byte at its
# place (+0x14) -- or, for +3 & 0xa of 2, the OR of the (2n + 1)^2 cells
# about it, n its type's +0xc -- has a bit of its +0 (2 placed, 0 hidden);
# +3 bit 8 is drawn regardless.
# @orig game:0x800412ac render_walk+0x7c8  status:verified -- tools/view.py object_check, the game's own object loop over every level; the self-test this to it
func object_seen(x: int, z: int, b0: int, flags3: int, n: int) -> bool:
	if flags3 & 8:
		return true
	var bits := bits_around(x, z, n) if flags3 & 0xA == 2 else bits_at(x, z)
	return (bits & b0) != 0

