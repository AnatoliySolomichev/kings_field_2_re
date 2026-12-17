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
	w.encode_s32(PENDING, -1)
	w.encode_s16(PLACE + 4, AHEAD)
	w.encode_s16(PLACE, 0)
	w.encode_s16(PLACE + 2, 0)
	for i in 3:
		w.encode_s16(ANGLES + 2 * i, 0)
	w.encode_s32(SPIN, TURN)
	w.encode_s32(LOADING, id)


# The CD's callback (0x80027ea8), which the game installs for the lists
# (sub_80027bb4): a read under way is done once its last sector is in. The
# port's read is at once, so the next frame finds it in.
# @port engine -- the read under way taken as done: Godot's resources are at hand
static func read_done(w: PackedByteArray) -> void:
	if w.decode_s32(LOADED) == 1:
		w.encode_s32(LOADED, 2)


# sub_80025be8, once a frame on every list that shows a thing: with the
# switch on and something to show -- `arg`, whose low byte 0xff would mean
# nothing, is the list's record, a pointer, in every caller -- and no read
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


# sub_80027c8c as a list goes: the read under way waited for (sub_80027e60),
# the model let go and nothing picked; the CD's callbacks put back.
# @orig game:0x80027c94 sub_80027c8c+0x8  status:transcribed -- the model let go (sub_80027b5c) and gp+0x28 -1; the wait for the read and the callbacks are Godot's (the read is at once)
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
