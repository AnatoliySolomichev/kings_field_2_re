class_name KFGame
extends Node
# One frame of King's Field II, in the order the game runs it.
#
# `game_main` (0x80014bd4) zeroes twelve tables, loads a level, and then runs
# sixteen calls in a loop until the word at $gp+0x1e4 goes non-zero -- which is
# how the game ends: 2 hands the machine back to OPEN.EXE, 3 and 4 go to
# END.EXE with different arguments.
#
# The loop, read straight off it:
#
#    1  light_table_reset       0x800341e8   the 64 lighting entries, refilled
#    2  render_flags_reset      0x80034180   eleven render flags to defaults
#    3  0x80047010                           the object opcode interpreter
#    4  player_controller       0x80030fcc   pad, then turn, look, walk, height
#    5  actor_tick_driver       0x80052e5c   the 199 creature slots
#    6  effect_driver           0x8005bc50   128 effect slots -> effect_tick
#    7  spawn_anywhere = 0                   0x801b24f2, cleared every frame
#    8  level_overlay_tick      0x8005eb20   the level's own code, and fades
#    9  level_load              0x80018358   acts when a transition is pending
#   10  cutscene_step           0x80061940   the scene running, if one is
#   11  camera_pose             0x8002b330   the eye and the three view angles
#   12  audio_listener_set      0x800156bc   the same pose, for 3D sound
#   13  light_table_step        0x80034300   interpolate the lighting
#   14  res_upload_vram         0x80018cd0   a texture into VRAM, if one waits
#   15  res_upload_spu          0x80015a48   sound into the SPU, if one waits
#   16  render_frame            0x800422b8   everything drawn
#
# and render_frame is seventeen more:
#
#    view_pose_set, texture_scroll_step, message_tick, view_table_build,
#    frame_begin_3d, pose_cache_age, draw_held_item, 0x80016a98,
#    draw_model_cell_lit, 0x80041e68, 0x80041d9c, draw_terrain, render_walk,
#    overlay_plane_18, overlay_plane_19, overlay_plane_17, 0x8003d568,
#    0x8003d64c, 0x8003d79c, frame_end_3d, 0x80019614, resource_sweep
#
# **This file is the shape, not the whole.** Each step below either calls the
# port's copy or says which address it stands for and that nothing runs. That
# is on purpose: a frame with named holes is worth more than a frame that
# quietly does fifteen of sixteen things, because the holes are the work list
# and `tools/portmap.py --next` ranks them.
#
# The frame itself runs in player.gd's _tick, once a frame of the game's, in
# this order: light_table_reset and render_flags_reset; object_interpreter
# (loot.gd objects_frame: interpret.gd's walk, every slot in turn);
# player_controller; actor_tick_driver (actors.gd game_frame); effect_driver
# (effects.gd game_frame); level_overlay_tick (loot.gd level_frame);
# cutscene_step (loot.gd scene_main); light_table_step; then render_frame's
# steps that move state (player.gd _render_frame: texture_scroll_step,
# message_tick, the compass's spring, and render_walk's -- _render_walk --
# its objects' light, walkers and marks and its props' clock), whose drawing
# the nodes do each rendered frame. Until 2026-12-24 each
# ticked on a clock of its own in the scene tree's order -- the player
# before the objects, the creatures before the doors -- and render_frame's
# steps until 2026-12-25. The objects' arms run
# across their modules in slot order since the same day (interpret.gd). Not
# yet in it: level_load's pending change (crossing.gd's own). This node is the map.
#
# @exe game

# What the game does with $gp+0x1e4 when it wants to stop.
enum Exit { RUNNING = 0, TO_OPENING = 2, TO_ENDING_A = 3, TO_ENDING_B = 4 }

# Every step of the loop, in order: the address it stands for, a name, and
# whether the port has it. Read by the frame readout and by nothing else.
# @orig game:0x80014f24 game_main+0x350  status:partial -- the loop's sixteen steps in order, as data; nothing here runs them
# Set while a routine runs frames of its own -- object_give's flight and spin
# (godot/loot.gd) -- in which game_main's loop does not turn: the player, the
# creatures, the doors and the effects stand still, and only render_frame's
# part goes on (the banners, messages.gd).
static var modal := false
# OPTION 2's five bytes (0x801b25dd, de, df, e0, e4): the panel's style and
# the compass's (0..2, a bit each for the two sets of records render_frame
# switches on), the chosen thing's turning model in the menus' lists, the
# walking bob, and the menus' boxes clear (1) or solid (0); a new
# character's, sub_8002b64c
static var display := [2, 2, 1, 1, 1]
# OPTION 1's three bytes (0x801b25db, dc, e1): the sound effects' and the
# music's volumes and the brightness; a new character's, sub_8002b64c
static var sound := [0x80, 0x50, 0x80]
# gp+0x170 (0x8009c384): sub_80027198's copy of the music byte (0x801b25dc,
# sound[1]), taken as any of the eight screens that call it comes up
# (0x800272a0, menu.gd _set_aside); 0 as GAME.EXE comes off the disc.
# menu_load, menu_sound (OPTION 1) and sub_80027310, which ends each of the
# eight, ask it; menu_save and the PAUSE screen ask the byte.
static var music_kept := 0
# play_minutes (0x801b2588): a minute of play every 3600 vertical blanks
# (vblank_tick); game_main's block_zero and new_character zero it, a save
# carries it
static var minutes := 0
# 0x8018fad4 and 0x8018fad6: level_load's busy word and its phase, as its
# machine has them (audio.gd change_step); 0 at rest, and object_use_state's
# sound waits for that. And the level of a change under way that stands already
# (0x8018faeb and pending_level), the block in hand still the last one's; -1 for
# none
static var level_change_busy := 0
static var level_change_phase := 0
static var level_standing := -1
# 0x801c12ec, one up every vertical blank with vblank_count (vblank_tick),
# and 0x801c12f0, one up with them too; frame_limit reads the first, nothing
# the port has reads the second
static var frame_vblanks := 0
static var blank_counter := 0
# gp+0x18..0x1b (0x8009c22c): where the use-item, use-magic, store and
# take-out lists' cursors were left -- each list's menu hands its byte to
# list_place and writes the list's place back into it every frame after
# ui_menu_chrome (menu_use_item 0x8001aafc and 0x8001ac2c, menu_use_magic
# 0x8001c62c, menu_store 0x8001e084, menu_take_out 0x8001e354); 0 as
# GAME.EXE comes off the disc, and a save carries them
static var cursors := PackedByteArray([0, 0, 0, 0])
# gp+0x89 (0x8009c29d): where shop_sell's list was left, whichever the shop
# and the level; 0 as GAME.EXE comes off the disc, and no save carries it
static var sell_cursor := 0
# shop 0's stock (0x80080718, 150 bytes), which buying runs down and selling
# fills -- the save carries it; empty until the menu's data gives the disc's
static var shop0 := PackedByteArray()
# the guide's table (0x80081780, 150 bytes): the wise fruits' count each
# thing's full description wants -- level 1's sage sets a thing's to 4; the
# save carries it; empty until the menu's data gives the disc's
static var guide_require := PackedByteArray()
# While the port follows the emulator (ghost.gd, C, with bp16 writing
# live.txt): the creatures, the doors and the swing are the game's, laid over
# the port's every frame, and their own machines stand still.
static var follow := false
# The frame on the screen is one render_frame_bare drew (player.gd bare_frame),
# both styles zeroed: neither the panel nor the compass is in it, and hud.gd and
# compass.gd stand down until the next.
static var bare := false
# The level the world scene is of: set by whoever loads one (a crossing, the
# comparison following the game); -1 until then, and the level the project was
# built for stands in -- tools/level3d.py names it "King's Field II - level N".
static var level := -1
# The level block in hand, 0x8018fad8's five bytes: the level second. A
# crossing asks for another (crossing.gd).
static var block: Array = []
# screen_fade's four bytes (0x801aeafa..0x801aeafd): the mode -- 0xff none,
# the low two bits the blend, bit 0x80 over the panel -- and the colour.
# render_flags_reset puts the mode back to 0xff every frame of the game's, so
# whoever fades says so every frame (player.gd's tick, crossing.gd's fades).
static var screen := [0xFF, 0, 0, 0]
# render_flags_reset's flags at 0x801aeafa..0x801aeb0c, byte for byte: the
# fade's mode at 0 (kept in step with screen[0]), the fade's colour bytes 1..3
# (left alone by the reset), and the other ten flags from 4 to 19 --
# 0x801aeafe 0, 0x801aeaff 1, 0x801aeb00..05 0, 0x801aeb06 0,
# 0x801aeb07 1, 0x801aeb08..0d 0
static var render_flags := PackedByteArray([0xFF, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0])
# F3, the port's own test switch (player.gd), not the game's: a hit does
# nothing to the player but a flash -- no HP, no poison, paralysis, curse,
# darkness, slowing or MP taken, no push and no stun, and a fall the same;
# the poison, the second bow cost nothing; what hits had left is taken off
# as it is turned on -- and every blow or spell of the player's
# that reaches a creature takes all of its HP, so it dies the game's way:
# its dying behaviour, the gold and the thing actor_tick's drops leave, the
# experience, the level's entry 19. What the game makes nothing hurt (the
# models actors.gd's UNHIT names, a body already falling) stays unhurt.
static var test := false
# The port's improvements over the original (IMPROVEMENTS.md), F4, off by
# default. The original is the port's first rule: an improvement is the
# port's own, says so in its marker, changes only what IMPROVEMENTS.md says
# it changes, and only while this is on.
static var enhanced := false


# game_main's test of the word at $gp+0x1e4, after render_frame, the frame's
# last call: what it writes of the shell's two bytes, [next_exe, overlay_arg],
# -1 for one it leaves, or nothing where the loop goes round. 3 hands the
# machine to END.EXE with overlay_arg 2 (all three movies), 4 with 3 (M6
# alone); 2 to OPEN.EXE with the overlay_arg QUIT GAME put there itself.
# @orig game:0x80014fb0 game_main+0x3dc  status:verified -- the test of the word and its switch, the game's own stretch run: tools/routines.py exit_cases, 40 of 40 words
# @orig game:0x80014ff4 game_main+0x420  status:verified -- the arms of 3 and 4: next_exe 2, overlay_arg 2 or 3 (exit_cases)
# @orig game:0x80015034 game_main+0x460  status:verified -- the arm of 2: next_exe 0, overlay_arg as it stands (exit_cases)
static func exit_to(word: int) -> Array:
	match word:
		Exit.TO_ENDING_A:
			return [2, 2]
		Exit.TO_ENDING_B:
			return [2, 3]
		Exit.TO_OPENING:
			return [0, -1]
	return []


# The machine given away as that word has it: sub_80015064 first -- the
# sound, PadStop, ResetGraph(3) -- which is Godot's to do, then the shell,
# which runs the executable next_exe names.
# @port engine -- acts what exit_to says: Godot's change of scene for game_main's return to the shell
static func leave(tree: SceneTree, word: int) -> void:
	var to := exit_to(word)
	if to.is_empty():
		return
	shutdown()                        # 0x80014ff4, 0x80015014, 0x80015034
	var shell = load("res://boot.gd")
	shell.next_exe = int(to[0])
	if int(to[1]) >= 0:
		shell.overlay_arg = int(to[1])
	KFInfo.note("game: the word at $gp+0x1e4 is %d -- next_exe %d, overlay_arg %d" % [word,
		int(shell.next_exe), int(shell.overlay_arg)])
	modal = false
	tree.change_scene_to_file("res://boot.tscn")


# sub_80015064, at each of game_main's exits -- to OPEN.EXE (the word 2)
# and to END.EXE (3 and 4): the sound's end (sub_80015354), then the CD
# stopped (0x8001a5c0), PadStop and ResetGraph(3).
# @port engine -- sub_80015064, which data/engine.json counts the engine's: the sound's end (KFAudio.sound_end) is the game's part
static func shutdown() -> void:
	KFAudio.get_audio().sound_end()


# vblank_tick (0x80019570), on root counter 3's interrupt every vertical
# blank: frame_vblanks, vblank_count and 0x801c12f0 (blank_counter) one up,
# and a minute of play whenever vblank_count is a whole number of 3600.
# `count` is vblank_count after the blank: audio.gd's blanks, which _blank
# puts on before calling this. That one field is the port's audio.gd, not a
# field of this class.
# @orig game:0x80019570 vblank_tick  status:verified -- tools/against.py, 420 of 420 cases of the game's own: frame_vblanks, 0x801c12f0, the 3600-blank minute and wrapping
static func vblank_tick(count: int) -> void:
	frame_vblanks = (frame_vblanks + 1) & 0xFFFFFFFF
	blank_counter = (blank_counter + 1) & 0xFFFFFFFF
	if (count & 0xFFFFFFFF) % 3600 == 0:
		minutes = (minutes + 1) & 0xFFFFFFFF


# @orig game:0x8003d624 screen_fade  status:verified -- through screen_fade_draw, 840 of 840 quads of the game's own over every snapshot (tools/fade.py)
static func screen_fade(mode: int, r: int, g: int, b: int) -> void:
	screen = [mode & 0xFF, r & 0xFF, g & 0xFF, b & 0xFF]
	render_flags[0] = mode & 0xFF


# The two records of the rectangles over the screen, at 0x801aeafe and
# 0x801aeb06: what a frame's sub_8003d8ec and sub_8003da10 leave stands until
# the reset, and a rectangle's colour is its record's over the count.
static var tints := no_tints()


# @port helper -- the two records as render_flags_reset leaves them
static func no_tints() -> Array:
	return [[0, 1, 0, 0, 0], [0, 1, 0, 0, 0]]


# render_flags_reset (0x80034180): eleven flags at 0x801aeafa..0x801aeb0c back
# to their defaults, second in game_main's frame -- the fade's mode 0xff,
# 0x801aeafe 0, 0x801aeaff 1, 0x801aeb00..05 0, 0x801aeb06 0, 0x801aeb07 1,
# 0x801aeb08..0d 0.
# @orig game:0x80034180 render_flags_reset  status:verified -- tools/against.py, 21 of 21 cases of the game's own: the seventeen bytes it writes
static func render_flags_reset() -> void:
	tints = no_tints()
	screen[0] = 0xFF
	render_flags[0] = 0xFF
	render_flags[4] = 0
	render_flags[5] = 1
	for i in range(6, 13):
		render_flags[i] = 0
	render_flags[13] = 1
	for i in range(14, 20):
		render_flags[i] = 0


# fade_frames (0x80046c00), the screen's bytes of each of its frames: s from
# `from` by `step` to `to`, both ends in, and v = (s * s) >> 16 held to 0xff
# for all three colours. Its frames are the game's with nothing but the
# drawing going on -- the caller holds the world while they run (KFGame.modal).
# @orig game:0x80046c00 fade_frames  status:verified -- whole: the screen's bytes, 40 of 40 runs of the game's own (tools/fade.py), with the frames the caller's and the world held; what is asked of the disc goes on coming in through them (audio.gd _blank)
static func fade_frames(mode: int, from: int, to: int, step: int) -> Array:
	var out := []
	var s := from
	while true:
		var v := mini(0xFF, (s * s) >> 16)
		out.append([mode & 0xFF, v, v, v])
		if s == to or out.size() > 0x200:
			return out
		s += step
	return out


# screen_fade_draw (0x8003d568), render_frame's seventeenth call: nothing for
# a mode of 0xff; else a POLY_FT4 over the screen (prim_ft4_rect) of a white
# texel (CLUT 0x7a8d's first, with the STP bit) under the colour, so (31 * c)
# >> 4 of white's 248 held to 255 each channel, put on the screen by the mode's
# blend -- 0 half and half, 1 adding, 2 taking away, 3 adding a quarter --
# at depth 1 with bit 0x80, over the panel, else 0x40, under it.
# The GPU keeps five of those eight bits, but it dithers what it multiplies
# (both DRAWENVs' dtd 1), so a faint fade is there on a part of the dots.
# {blend, eight (the three colours, of 248), over} or {}.
# @orig game:0x8003d568 screen_fade_draw  status:verified -- 840 of 840 quads of the game's own over every snapshot, and its texture in 19 of 19 snapshots' VRAM (tools/fade.py)
static func fade_quad(scr: Array) -> Dictionary:
	var m := int(scr[0])
	if m == 0xFF:
		return {}
	return {"blend": m & 3, "eight": tint([31, 31, 31], scr.slice(1, 4)), "over": (m & 0x80) != 0}


# The planes' tints, render_frame's three calls after render_walk
# (overlay_plane_18, _19 and _17) off the depths plane_depth_check left
# (depth_under_plane_18, _19 and camera_height, player.gd's depth18,
# depth19 and eye_room). Each under 0xf0 -- the eye less than 240 above
# its plane, or under it -- is a quad from row depth + 0x78, held to 0, to
# the screen's foot, a texel of CLUT 0x7a8d under a colour, added: the
# water's blue 16 under (0x3c, 0x3c, 0x80), and before it an opaque quad
# over the whole screen at the back of the ordering table, white under the
# same colour; 0x19's red 16 under 0x3c, 0x17's green 16 under 0x3c. The
# three added ones are filed at one depth, so the last is drawn first.
# [{y0, blend (-1 opaque, 1 adding), eight (of 248 a channel), back}] in the
# order the GPU draws them.
# @orig game:0x8003d280 overlay_plane_18  status:verified -- the game's own over every snapshot, the depths strewn about each bound: 420 of 420 runs, every quad's corners, UVs, CLUT, page, colour, code, depth and order (tools/fade.py plane_check), the texels in 19 of 19 VRAMs; the self-test this to it
# @orig game:0x8003d38c overlay_plane_19  status:verified -- with overlay_plane_18's, 420 of 420 (tools/fade.py plane_check)
# @orig game:0x8003d41c overlay_plane_17  status:verified -- with overlay_plane_18's, 420 of 420 (tools/fade.py plane_check)
static func plane_quads(d18: int, d19: int, d17: int) -> Array:
	var back := []
	var front := []
	if d18 < 0xF0:
		back.append({"y0": 0, "blend": -1, "eight": tint([31, 31, 31], [0x3C, 0x3C, 0x80]), "back": true})
		front.append({"y0": maxi(d18 + 0x78, 0), "blend": 1,
			"eight": tint([0, 0, 16], [0x3C, 0x3C, 0x80]), "back": false})
	if d19 < 0xF0:
		front.append({"y0": maxi(d19 + 0x78, 0), "blend": 1,
			"eight": tint([16, 0, 0], [0x3C, 0x3C, 0x3C]), "back": false})
	if d17 < 0xF0:
		front.append({"y0": maxi(d17 + 0x78, 0), "blend": 1,
			"eight": tint([0, 16, 0], [0x3C, 0x3C, 0x3C]), "back": false})
	front.reverse()
	return back + front


# @port helper -- the GPU's texel under a colour, before it dithers it: (texel * c) >> 4, held to 255, each channel
static func tint(texel: Array, c: Array) -> Array:
	var out := []
	for i in 3:
		out.append(mini(255, (int(texel[i]) * int(c[i])) >> 4))
	return out


# @port helper -- tint's three as Godot has them, 248 the whole
static func tinted(eight: Array) -> Color:
	return Color(minf(1.0, int(eight[0]) / 248.0), minf(1.0, int(eight[1]) / 248.0), minf(1.0, int(eight[2]) / 248.0))


# The brightness byte (0x801b25e1, sound[2]) as render_frame puts it into
# the colour word at gp+0xcc, 0xcd and 0xce every frame (0x800422bc), which
# every drawing routine hands the GTE as its colour code (RGBC: model_prims
# and its kin, tile_prims, draw_tmd_object) and hud_draw the panel's
# sprites: the lit colour times it over 0x80 -- 0x80 the colour as it is.
# @port helper -- the brightness over 0x80, the factor the drawing takes
static func bright() -> float:
	return float(int(sound[2]) & 0xFF) / 128.0


# sub_8002b64c, init_level_state's last call, every time GAME.EXE starts: a
# new character (new_character -- player.gd's, when no save comes in) and its
# options: the sound effects 0x80, the music 0x50 and the brightness 0x80
# (0x801b25db, dc, e1), the panel's and the compass's styles 2, the bob and
# the turning model 1, the boxes clear (e4 1), the schemes 3 and 0 (e2, e3)
# into the pad by apply_control_scheme, and spawn_anywhere 0. A save, if one
# comes in, puts its own over them.
# @orig game:0x8002b64c sub_8002b64c  status:verified -- by game_main's start whole (loadscreen.gd _init_game), what a save would hold after it; the options and the schemes; new_character is player.gd's new game on _ready, spawn_anywhere actors.gd's (true as place_player_on_terrain leaves it), and 0x801b2598's 0x8009f5c4 is player.gd HELD_DEFAULT for a hand with no weapon
static func new_options() -> void:
	display = [2, 2, 1, 1, 1]
	sound = [0x80, 0x50, 0x80]
	KFPad.apply(0, 3)


# @port engine -- the level in hand: the one loaded, or the project's own
static func current_level() -> int:
	if level >= 0:
		return level
	var name := str(ProjectSettings.get_setting("application/config/name", ""))
	var i := name.rfind("level ")
	return int(name.substr(i + 6)) if i >= 0 else 0


# @port engine -- the scene of a level: worldNN.tscn, which tools/level3d.py writes for each level it builds
static func scene_of(lv: int) -> String:
	var path := "res://world%02d.tscn" % lv
	return path if ResourceLoader.exists(path) else "res://world.tscn"

const FRAME := [
	[0x800341e8, "light_table_reset", true],
	[0x80034180, "render_flags_reset", false],
	[0x80047010, "object_interpreter", true],    # doors.gd, objects.gd: part
	[0x80030fcc, "player_controller", true],
	[0x80052e5c, "actor_tick_driver", true],
	[0x8005bc50, "effect_driver", true],         # effects.gd: the spores
	[0x00000000, "spawn_anywhere = 0", true],
	[0x8005eb20, "level_overlay_tick", false],
	[0x80018358, "level_load", false],
	[0x80061940, "cutscene_step", false],
	[0x8002b330, "camera_pose", true],
	[0x800156bc, "audio_listener_set", false],
	[0x80034300, "light_table_step", true],
	[0x80018cd0, "res_upload_vram", false],
	[0x80015a48, "res_upload_spu", false],
	[0x800422b8, "render_frame", true],
]


# @port check -- counts the steps marked ported, for the frame readout
static func ported() -> int:
	var n := 0
	for step in FRAME:
		if step[2]:
			n += 1
	return n


# @port check -- the frame readout's line
static func summary() -> String:
	return "frame: %d of %d steps in the port" % [ported(), FRAME.size()]


# The eye, as camera_pose builds it (0x8002b330): the player's X and Z, and
# Y + bob + crouch - EYE_HEIGHT. Y points down, so minus is up.
const EYE_HEIGHT := 0x640            # 0x8002b370; 1600, and plane_depth_check adds it back


# @orig game:0x8002b330 camera_pose  status:verified -- whole: the eye's bob and crouch here, and the three view angles through player.gd view_angles and _view beside it, which the routine copies as they are; tools/routines.py pose_cases, 300 of 300 calls of the game's own over strewn places, bobs, crouches and angles; the self-test
static func camera_pose(px: int, py: int, pz: int, bob: int,
		crouch: int) -> Vector3i:
	return Vector3i(px, (py + bob + crouch) - EYE_HEIGHT, pz)


# The port started beside the emulator (emu/side.sh): the game's frames shown
# from the first, nothing of its own running.
# @port check -- the command line's --follow
static func side_by_side() -> bool:
	return "--follow" in OS.get_cmdline_user_args()
