class_name KFMenuModel
extends RefCounted
# The thing the menus' lists turn: the model of the row chosen, ITEM.T[id],
# turning by itself behind the list while OPTION 2's third switch
# (0x801b25df, KFGame.display[2]) is on.
#
# Its state is a handful of words beside gp, and the port keeps them where the
# game does, in a window of its memory from gp+0x1c (`m`, AT):
#
#   gp+0x1c  the read: 0 none, 1 under way, 2 done, 3 failed -- the CD's
#            callback (0x80027ea8) moves 1 to 2 as the last sector comes in,
#            to 3 on an error; the paper, map and key views and ui_guide read
#            their pages through the same word
#   gp+0x24  1 once the model read is posed for drawing (sub_80035c44, slot 3)
#   gp+0x28  the thing picked and not yet read, -1 for none; 0xff is none too
#   gp+0x2c  the read's sectors, which file_checksum is handed once it is in,
#            and 0 after: whether a read is still to be checked
#   gp+0x30  the thing being read, -1 once its read checked good
#   gp+0x180, 182, 184   where it stands: 0, 0, 0x3e8 ahead of the eye
#   gp+0x188, 18a, 18c   its three angles; 0x18a, the yaw, turns by
#   gp+0x190             a word, 4 a frame as it is read
#
# (gp+0x20, gp+0x168 and gp+0x16c are the read's sectors and buffer, which
# Godot's resources stand for; gp+0x34 is pad_read_latch's latch.)
#
# A list picks the thing of the row it moves to (menu_model_pick: the
# quantity, gp+0x48, back to 1 whatever the switch says), and every frame
# sub_80025be8 reads it, checks it, poses it and draws it turning; holding
# SELECT the shoulders and the square and triangle turn it by hand, holding
# START they move it (ui_menu_chrome, chrome_turn below).
#
# @exe game

const GP := 0x8009C214
const AT := GP + 0x1C                # the window's first byte
const SIZE := 0x178                  # to gp+0x194
const LOADED := 0x00                 # gp+0x1c
const POSED := 0x08                  # gp+0x24
const PENDING := 0x0C                # gp+0x28
const SUM := 0x10                    # gp+0x2c
const LOADING := 0x14                # gp+0x30
const PLACE := 0x164                 # gp+0x180: x, y, z halfwords
const ANGLES := 0x16C                # gp+0x188: x, yaw, z halfwords
const SPIN := 0x174                  # gp+0x190, a word
const AHEAD := 0x3E8                 # menu_model_load's z
const TURN := 4                      # menu_model_load's spin
const NOTHING := 0xFF
const SELECT := 0x100
const START := 0x800
const R1 := 0x8
const R2 := 0x2
const L1 := 0x4
const L2 := 0x1
const TRIANGLE := 0x10
const SQUARE := 0x80
const NEAREST := 0x280               # the nearest START and SQUARE bring it: z stays above

# The window as GAME.EXE starts: gp+0x28 -1, the rest 0.
static var m := fresh()
# The thing whose model the last read was of -- which of Godot's models
# draw() takes; the game's buffer is the model itself
static var shown := -1
static var left := 0                 # the vertical blanks its read still takes (disc.gd takes)


# @port data -- the window as GAME.EXE's own data holds it at the start: gp+0x28 -1, every other word 0
static func fresh() -> PackedByteArray:
	var w := PackedByteArray()
	w.resize(SIZE)
	w.encode_s32(PENDING, -1)
	return w


# menu_model_pick (0x80027a9c): the row's thing, kept to be read while the
# switch is on. It also puts the list's quantity back to 1, switch or no
# switch, which is what this answers: the caller's s["qty"] is gp+0x48.
# @orig game:0x80027a9c menu_model_pick  status:verified -- tools/against.py, the game's own over every snapshot (the self-test's against the game:)
static func pick(w: PackedByteArray, id: int, on: bool) -> int:
	if on:
		w.encode_s32(PENDING, id & 0xFF)
	return 1


# sub_80027b5c: what was read let go -- the posed model if it was posed,
# else the buffer of a read begun -- and both words back to 0.
# @orig game:0x80027b5c sub_80027b5c  status:verified -- inside menu_model_load, through sub_80025be8's cases (tools/against.py); free_resource is Godot's
static func release(w: PackedByteArray) -> void:
	w.encode_s32(LOADED, 0)
	w.encode_s32(POSED, 0)


# menu_model_load (0x80027ac0): the picked thing's read begun -- ITEM.T at
# its id, archive 6 -- with the old one let go; the thing moves from gp+0x28
# to gp+0x30, and it stands 0x3e8 ahead, square to the eye, turning by 4.
# read_entry_c answers the entry's sectors; the port's read is at once and
# whole, and keeps 1 there: all the logic asks of it is whether it is 0.
# @orig game:0x80027ac0 menu_model_load  status:verified -- through sub_80025be8's cases (tools/against.py), read_entry_c's sectors stood in by 1; the read itself, read_entry_a/_c and the buffer, Godot's (KFMenuModel.read_done)
static func start_read(w: PackedByteArray) -> void:
	release(w)
	w.encode_s32(SUM, 1)
	w.encode_s32(LOADED, 1)
	var id := w.decode_s32(PENDING)
	shown = id & 0xFF
	left = KFDisc.takes(6, shown)
	w.encode_s32(PENDING, -1)
	w.encode_s16(PLACE + 4, AHEAD)
	w.encode_s16(PLACE, 0)
	w.encode_s16(PLACE + 2, 0)
	for i in 3:
		w.encode_s16(ANGLES + 2 * i, 0)
	w.encode_s32(SPIN, TURN)
	w.encode_s32(LOADING, id)


# The CD's callback (0x80027ea8), which the game installs for the lists
# (sub_80027bb4): a read under way is done once its last sector is in. Godot's
# resources are at hand, so it is the drive's time alone that is waited for,
# `left`, which menu.gd counts down a vertical blank at a time.
# @port engine -- the read under way taken as done once its time is out
static func read_done(w: PackedByteArray) -> void:
	if w.decode_s32(LOADED) == 1 and left <= 0:
		w.encode_s32(LOADED, 2)


# sub_80025be8, once a frame on every list that shows a thing: with the
# switch on and something to show -- `arg` is the chosen row's thing, & 0xff
# in every caller's delay slot, 0xff for none (a spell's row) -- and no read
# under way: a thing picked is read (menu_model_load) and that frame drawn
# no more; else a read in is checked (file_checksum: `good`, whether its
# sum held; the CD stopped first, sub_80061e00(9)), and once checked good
# it is posed (sub_80035c44 into slot 3, once) and turned: the x and z
# angles kept to 0xfff, the yaw on by the spin. Whether it is drawn -- by
# the angles and the place, under the menu's light (pose): sub_8004290c.
# @orig game:0x80025be8 sub_80025be8  status:verified -- tools/against.py over every snapshot, the read, the check and the draw stood in (the self-test's against the game:); the light and the matrices it hands the GTE are pose's
static func turn(w: PackedByteArray, arg: int, on: bool, good: bool) -> bool:
	if not on or arg & 0xFF == NOTHING:
		return false
	if w.decode_s32(LOADED) == 1:
		return false
	var p := w.decode_s32(PENDING)
	if p != -1 and p != NOTHING:
		start_read(w)
		return false
	if w.decode_s32(SUM) != 0:
		if good:
			w.encode_s32(LOADING, -1)
		w.encode_s32(SUM, 0)
	if w.decode_s32(LOADING) != -1:
		return false
	if w.decode_s32(POSED) == 0:
		w.encode_s32(POSED, 1)
	w.encode_u16(ANGLES, w.decode_u16(ANGLES) & 0xFFF)
	w.encode_u16(ANGLES + 2, (w.decode_u16(ANGLES + 2) + (w.decode_s32(SPIN) & 0xFFFF)) & 0xFFF)
	w.encode_u16(ANGLES + 4, w.decode_u16(ANGLES + 4) & 0xFFF)
	return true


# sub_80027c8c as a list goes: the read under way waited for (menu_read_wait),
# the model let go and nothing picked; the CD's callbacks put back.
# @orig game:0x80027c94 sub_80027c8c+0x8  status:verified -- the model let go (sub_80027b5c) and gp+0x28 -1, which thing turns and its angles before every word of the game's own menus: tools/worldframe.py --only menu, 6502 of 6502 frames over all 28 levels; the wait for the read and the callbacks are Godot's (the read is at once)
static func close(w: PackedByteArray) -> void:
	release(w)
	w.encode_s32(PENDING, -1)


# ui_menu_chrome's last stretch, after the list's own arm, on the word it
# read: holding SELECT, R1 and R2 turn the x angle by 0x20 either way, L1
# and L2 the z angle, TRIANGLE and SQUARE quicken and slow the spin by 1;
# holding START, R1 and R2 move it along x, L1 and L2 along y, TRIANGLE
# takes it 0x20 further and SQUARE 0x20 nearer while it is past 0x280. With
# either held the latch is let go and the frame waits two blanks -- the
# answer, true; the held word goes on being read every frame.
# @orig game:0x80022624 ui_menu_chrome+0x328  status:verified -- with the rest of ui_menu_chrome through chrome_pad (tools/against.py, the game's own over every snapshot)
static func chrome_turn(w: PackedByteArray, word: int) -> bool:
	if word & SELECT:
		if word & R1:
			_add16(w, ANGLES, 0x20)
		if word & R2:
			_add16(w, ANGLES, -0x20)
		if word & L1:
			_add16(w, ANGLES + 4, 0x20)
		if word & L2:
			_add16(w, ANGLES + 4, -0x20)
		if word & TRIANGLE:
			w.encode_s32(SPIN, w.decode_s32(SPIN) + 1)
		if word & SQUARE:
			w.encode_s32(SPIN, w.decode_s32(SPIN) - 1)
	if word & START:
		if word & R1:
			_add16(w, PLACE, 0x20)
		if word & R2:
			_add16(w, PLACE, -0x20)
		if word & L1:
			_add16(w, PLACE + 2, 0x20)
		if word & L2:
			_add16(w, PLACE + 2, -0x20)
		if word & TRIANGLE:
			_add16(w, PLACE + 4, 0x20)
		if word & SQUARE and w.decode_s16(PLACE + 4) > NEAREST:
			_add16(w, PLACE + 4, -0x20)
	return word & (SELECT | START) != 0


# @port helper -- a halfword of the window plus d, kept to 16 bits as lhu/addiu/sh keep it
static func _add16(w: PackedByteArray, at: int, d: int) -> void:
	w.encode_u16(at, (w.decode_u16(at) + d) & 0xFFFF)


# -- the drawing: sub_8004290c and model_prims -----------------------------------

const LIGHT := [[0x800, 0x800, -0x800], [0, 0, -0x800], [0x1000, 0, -0x800]]   # sub_80025be8's, sp+0x70
const COLOUR := 0xC00                # its colour matrix, all nine
const BACK := 0x3C0                  # sub_8004290c's RBK, GBK, BBK
const H := 200                       # sub_8004290c's SetGeomScreen
const OFX := 160 << 16               # sub_80035394's, once
const OFY := 120 << 16
const NEAR := 0x4E20                 # sub_8004290c's fog_range_set
const FAR := 0x5DC0
const BIAS := 0x64                   # model_prims' second argument: the depth it adds
const RGBC := 0x808080               # gp+0xcc, the colour every face is lit from
const FT3 := 0x24
const FT4 := 0x2C
const GT3 := 0x34
const GT4 := 0x3C

# menumodel.json: ITEM.T 0..149's object 0 -- vertices, normals and the
# primitives model_prims draws -- and RotMatrix's own sine table
static var doc := {}
static var unr := _unr_table()


# @port data -- reads menumodel.json, ITEM.T's models and RotMatrix's table as tools/menumodel.py takes them
static func load_models(path := "res://menumodel.json") -> bool:
	if not doc.is_empty():
		return true
	if not FileAccess.file_exists(path):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		return false
	doc = d
	return true


# @port helper -- a halfword's sign
static func s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v >= 0x8000 else v


# The sine and cosine RotMatrix looks up for one angle, off its own table.
# @orig game:0x80076168 RotMatrix  status:verified -- through the snapshots' packets (draw), the yaw at four angles; compass.gd's _sc is the same
static func _sc(a: int) -> Vector2i:
	var t: Array = doc["trig"]
	a = s16(a)
	if a < 0:
		var i := (-a) & 0xFFF
		return Vector2i(-int(t[2 * i]), int(t[2 * i + 1]))
	var j := a & 0xFFF
	return Vector2i(int(t[2 * j]), int(t[2 * j + 1]))


# RotMatrix: Rx(ax) Ry(ay) Rz(az), carrying -sin y as the routine does.
# @orig game:0x80076168 RotMatrix  status:verified -- through the snapshots' packets (draw); compass.gd's _rot is the same
static func rot(ax: int, ay: int, az: int) -> Array:
	var x := _sc(ax)
	var y := _sc(ay)
	var z := _sc(az)
	var sx := x.x; var cx := x.y
	var sy := y.x; var cy := y.y
	var sz := z.x; var cz := z.y
	var ny := -sy
	return [[(cz * cy) >> 12, (-(sz * cy)) >> 12, sy],
		[((sz * cx) >> 12) - ((((cz * ny) >> 12) * sx) >> 12),
			((cz * cx) >> 12) + ((((sz * ny) >> 12) * sx) >> 12),
			(-(cy * sx)) >> 12],
		[((sz * sx) >> 12) + ((((cz * ny) >> 12) * cx) >> 12),
			((cz * sx) >> 12) - ((((sz * ny) >> 12) * cx) >> 12),
			(cy * cx) >> 12]]


# MulMatrix0: a b by MVMVA, each sum >> 12 kept to 16 bits.
# @orig game:0x80077c9c sub_80077c9c  status:verified -- the library's MulMatrix0, through the snapshots' packets (draw): the light matrix L R
static func mul(a: Array, b: Array) -> Array:
	var out := []
	for i in 3:
		var row := []
		for j in 3:
			row.append(clampi((int(a[i][0]) * int(b[0][j]) + int(a[i][1]) * int(b[1][j])
				+ int(a[i][2]) * int(b[2][j])) >> 12, -0x8000, 0x7FFF))
		out.append(row)
	return out


# @port helper -- the GTE's reciprocal table, 257 entries, as the chip builds it
static func _unr_table() -> PackedInt32Array:
	var t := PackedInt32Array()
	for i in 0x101:
		t.append(maxi(0, (0x40000 / (i + 0x100) + 1) / 2 - 0x101))
	return t


# H / SZ3 as the GTE divides: its table and a Newton step, to 17 bits.
# @port engine -- the GTE's divide, which RTPS asks of the chip
static func divide(h: int, sz: int) -> int:
	if h >= sz * 2:
		return 0x1FFFF
	var z := 0
	while z < 16 and not ((sz << z) & 0x8000):
		z += 1
	var n := h << z
	var d := sz << z
	var u := int(unr[(d - 0x7FC0) >> 7]) + 0x101
	d = (0x2000080 - d * u) >> 8
	d = (0x80 + d * u) >> 8
	return mini(0x1FFFF, (n * d + 0x8000) >> 16)


# RTPS with sf 1: the screen x, y and z of one vertex by the rotation and
# translation, H 200 and the offset (160, 120).
# @port engine -- the GTE's RTPS, which sub_8004290c asks of the chip a vertex at a time
static func rtps(r: Array, t: Array, v: Array) -> Vector3i:
	var mac := []
	for i in 3:
		mac.append(((int(t[i]) << 12) + int(r[i][0]) * int(v[0]) + int(r[i][1]) * int(v[1])
			+ int(r[i][2]) * int(v[2])) >> 12)
	var ir1 := clampi(int(mac[0]), -0x8000, 0x7FFF)
	var ir2 := clampi(int(mac[1]), -0x8000, 0x7FFF)
	var sz := clampi(int(mac[2]), 0, 0xFFFF)
	var q := divide(H, sz)
	return Vector3i(clampi((q * ir1 + OFX) >> 16, -0x400, 0x3FF),
		clampi((q * ir2 + OFY) >> 16, -0x400, 0x3FF), sz)


# NCDS for one normal: the light matrix, the colour matrix all 0xc00 over
# the background 0x3c0, the colour, cued by IR0 towards a far colour of 0.
# The packed 0xBBGGRR.
# @port engine -- the GTE's NCDS (and each of NCDT's three), which model_prims asks of the chip
static func ncds(llm: Array, n: Array, rgbc: int, ir0: int) -> int:
	var lit := 0
	for i in 3:
		lit += clampi((int(llm[i][0]) * int(n[0]) + int(llm[i][1]) * int(n[1])
			+ int(llm[i][2]) * int(n[2])) >> 12, 0, 0x7FFF)
	var ir := clampi(((BACK << 12) + COLOUR * lit) >> 12, 0, 0x7FFF)
	var out := 0
	for i in 3:
		var mac := (((rgbc >> (8 * i)) & 0xFF) * ir) << 4
		var t := clampi((0 - mac) >> 12, -0x8000, 0x7FFF)
		mac = (t * ir0 + mac) >> 12
		out |= clampi(mac >> 4, 0, 0xFF) << (8 * i)
	return out


# sub_8004290c, once sub_80025be8 has posed the thing: every vertex of
# object 0 by RTPS into the screen table -- x, y, SZ >> 2, and a depth cue
# that only a thing pushed past z 0x4e20 has -- then model_prims(0, 0x64):
# each textured face it knows (FT3, FT4, GT3, GT4) dropped unless NCLIP of
# its first three corners is positive, lit by NCDS of its normal or NCDT
# of its three on the colour gp+0xcc, and filed into `o` (a menu screen,
# depth -> primitives, menu.gd's) at the mean of its corners' SZ >> 2 plus
# 0x64 -- not at all at a mean not over 0 or a depth past the table.
# Nothing for a thing with no model, or no models at hand. The vertex pass
# is sub_8004290c's (0x8004290c), the engine's (data/engine.json): the
# GTE's work, which Godot has no part of here.
# @orig game:0x80035ca4 model_prims  status:verified -- as sub_8004290c calls it, (0, 0x64): tools/menumodel.py's cases, the five snapshots with a model up, both buffers each, 10 of 10 packet for packet (corners, colours, UVs, CLUT and page, command and depth, in order) -- the self-test this to them
static func draw(o: Dictionary, w: PackedByteArray, id: int, rgbc := RGBC) -> void:
	if not load_models() or id < 0 or id >= (doc["items"] as Array).size():
		return
	var mdl: Dictionary = doc["items"][id]
	var r := rot(w.decode_u16(ANGLES), w.decode_u16(ANGLES + 2), w.decode_u16(ANGLES + 4))
	var t := [w.decode_s16(PLACE), w.decode_s16(PLACE + 2), w.decode_s16(PLACE + 4)]
	var llm := mul(LIGHT, r)
	var table := []                  # [x, y, z, cue] a vertex
	for v in mdl["verts"]:
		var s := rtps(r, t, v)
		var z := s16(s.z >> 2)
		var cue := 0
		if NEAR != FAR:
			var q := (z - (NEAR >> 2)) << 14
			cue = s16(int(q / (FAR - NEAR)))     # div: toward zero
		if cue >= 0x1F10:
			cue = 0x1F0F
			z = 0x1F0F
		if cue < 0:
			cue = 0
		table.append([s.x, s.y, z, cue])
	var normals: Array = mdl["normals"]
	for p in mdl["prims"]:
		var mode := int(p["mode"])
		var kind := mode & 0xFD
		var vs: Array = p["v"]
		var a: Array = table[int(vs[0])]
		var b: Array = table[int(vs[1])]
		var c: Array = table[int(vs[2])]
		if a[0] * b[1] + b[0] * c[1] + c[0] * a[1] - a[0] * c[1] - b[0] * a[1] - c[0] * b[1] <= 0:
			continue
		var corners := []
		for k in vs:
			corners.append(table[int(k)])
		var ns: Array = p["n"]
		var cols := []
		if kind == FT3 or kind == FT4:
			var cue := 0
			for x in corners:
				cue += int(x[3])
			cue = int(cue / 3) if kind == FT3 else cue >> 2
			var one := ncds(llm, normals[int(ns[0])], rgbc, cue)
			for x in corners:
				cols.append(one)
		else:
			var cue := int(corners[0][3])
			for i in vs.size():
				cols.append(ncds(llm, normals[int(ns[i])], rgbc, cue))
		var zs := 0
		for x in corners:
			zs += int(x[2])
		var mean := int(zs / 3) if vs.size() == 3 else zs >> 2
		if mean <= 0 or mean + BIAS >= 0x2000:
			continue
		var pts := []
		for x in corners:
			pts.append([int(x[0]), int(x[1])])
		KFMenu.add(o, mean + BIAS, {"kind": "poly", "cmd": mode, "pts": pts, "cols": cols,
			"uvs": p["uv"], "clut": int(p["clut"]), "tpage": int(p["tpage"]),
			"semi": bool(mode & 2), "rgb": 0x808080})
