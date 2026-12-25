extends CanvasLayer
# What GAME.EXE puts on screen before the level: the Data Loading card, and
# then, on a new game, the cutscene where the sword is handed over.
#
# The card is `LOAD.MSG`, one TIM at the root of the disc, and `game_main`
# reaches it through `load_data_screen` (0x8003c9dc) in its init block --
# *after* OPEN.EXE has drawn its own "Program Loading" and returned. A player
# comparing the two windows saw the first card in both and the second only in
# the emulator, which is what put this here.
#
# `game_main` plays it at 0x80014e74, in its own init block a few instructions
# after `place_player_on_terrain`, and the call is guarded by `bne $s1, 1` --
# `$s1` being the new-game flag, set when `read_overlay_arg2` answers -1. So it
# runs when a new game starts and not when a save is loaded, which is the
# condition reproduced below.
#
# What it plays is `\STR\S03.S`. That took a while to establish: the sword, the
# painting of the two knights and the three men in the room are all ordinary
# level 0 objects and actors, so the scene looked as though the engine drew it.
# It does not -- decoding frame 60 of S03.S shows that room and the subtitle a
# player quoted. The reason four separate breakpoints stayed silent through the
# whole scene is simply that nothing interactive runs during a movie, and the
# sword was already in the inventory: `reset_story_flags` puts item 0, item 42,
# two of item 104 and one of item 105 there before the first frame is drawn.
#
# The routine behind it is 0x80060d20; `build_str_name` is a label inside it,
# which is why nothing appeared to call it. It reads the scene number through
# the pointer at 0x801e825c (cutscene_record) and splits it into the two digits
# of `\STR\SXX.S;1`.
#
# @exe game

const SCENE := 3                  # \STR\S03.S
const LOADSCREEN := preload("res://loadscreen.gd")

var video: VideoStreamPlayer
var started := false
var card: Control
var card_top: Texture2D           # LOAD.MSG under its first CLUT
var card_strip: Texture2D         # and under its second, the words'
var card_frames := 0

# The port has nothing to load, so the card would flash by. Ninety frames is
# this port's, not the game's: there the card stays up for as long as the CD
# takes.
const CARD_FRAMES := 90
const CARD_COLOUR := 0x58          # the colour load_data_screen hands sub_8003c868


# @orig game:0x80014ddc game_main+0x208  status:verified -- a new game's music paused before its scene (cue_sound), as the PAUSE screen's: tools/routines.py opening_music_cases, 100 of 100 runs of the game's own stretch over the music byte, the word and the branch strewn; the self-test
# @orig game:0x80014e4c game_main+0x278  status:transcribed -- the guard bne $s1, 1, so on a new game only: cutscene_number 3, cutscene_record, then 0x80061bc4 -> str_play
# @orig game:0x8003c9dc load_data_screen  status:transcribed -- LOAD.MSG read and drawn as its two quads (_draw_card); the read itself is Godot's, and how long the card stands -- in the game as long as the CD takes -- the port's CARD_FRAMES
# @orig game:0x80060d20 str_play  status:transcribed -- which movie (build_str_name is a label inside it), streamed to its end by Godot's VideoStreamPlayer, no button read; the skip only with F4 (IMPROVEMENTS.md 2)
func _ready() -> void:
	# game_main's $s1: read_overlay_arg2 answered -1 -- NEW, or CONTINUE
	# backed out of -- so the scene plays once, in the first world after it
	# (loadscreen.gd's opening_due, which this takes), and in no world that
	# comes up later. Withdrawn (2026-11-29): this read /root/Shell's
	# overlay_arg2, and the shell's scene is gone by the time a world comes up
	# -- change_scene_to_file takes it out first -- so every world that came
	# up, a load's, a crossing's, a death's, put up the card and the scene;
	# and CONTINUE backed out of would have had none. A world opened on its
	# own, with no shell, is a new game's.
	var due: bool = LOADSCREEN.opening_due
	LOADSCREEN.opening_due = false
	var path := "res://opening/cutscene%02d.ogv" % SCENE
	var has_card := ResourceLoader.exists("res://opening/loading.png")
	if KFGame.side_by_side() or not due or (not ResourceLoader.exists(path) and not has_card):
		queue_free()
		return
	_music(false)
	layer = 10
	var back := ColorRect.new()
	back.color = Color.BLACK
	back.anchor_right = 1.0
	back.anchor_bottom = 1.0
	add_child(back)
	video = VideoStreamPlayer.new()
	video.stream = load(path)
	video.expand = true
	video.anchor_right = 1.0
	video.anchor_bottom = 1.0
	add_child(video)
	var hint := Label.new()
	hint.text = "  \\STR\\S03.S — it plays out, as the game's do; with F4 on, START or a face button skips it"
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.offset_top = -22
	add_child(hint)
	if has_card:
		card_top = load("res://opening/loading.png")
		var c1 := "res://opening/loading_c1.png"
		card_strip = load(c1) if ResourceLoader.exists(c1) else card_top
		card = Control.new()
		card.anchor_right = 1.0
		card.anchor_bottom = 1.0
		card.draw.connect(_draw_card)
		add_child(card)
		card_frames = CARD_FRAMES
		video.visible = false
	else:
		video.play()
		started = true
	# The world runs on behind the movie in the game too, but the player should
	# not be walking about during it.
	var p := get_node_or_null("/root/World/Player")
	if p:
		p.set_process(false)


# @port engine -- the card's 90 frames, then the movie to its end. GAME.EXE's
# str_play reads no button -- of the 124 routines it reaches only
# clear_movement_state touches `buttons`, to mask it, and none calls PadRead --
# so the game's movies play out; with F4 on (KFGame.enhanced, IMPROVEMENTS.md
# 2) START, a face button or Escape skips it, OPEN.EXE's play_movie rule
func _process(_dt: float) -> void:
	KFPad.poll()
	if card_frames > 0:
		# load_data_screen goes up first; the movie only follows it.
		card_frames -= 1
		if card_frames == 0:
			if card:
				card.queue_free()
				card = null
			if video.stream:
				video.visible = true
				video.play()
				started = true
			else:
				_finish()
		return
	if not started:
		return
	# the port's improvement 2, behind F4: OPEN.EXE's play_movie rule -- START
	# or any of the four face buttons -- and Escape for a keyboard with no pad
	var skip := KFGame.enhanced and (KFPad.hit_mask(KFPad.START | KFPad.TRIANGLE
		| KFPad.SQUARE | KFPad.CIRCLE | KFPad.CROSS) or Input.is_key_pressed(KEY_ESCAPE))
	KFCrossing.movie_volume(int(video.stream_position * 15.0))
	if skip or not video.is_playing():
		_finish()


# load_data_screen's two quads (0x8003cacc, 0x8003cb18), each sub_8003c868's
# POLY_FT4 off LOAD.MSG at VRAM (960, 256), opaque, coloured 0x58: the
# picture's 120 x 120 from (0, 0) at (100, 30) under the first CLUT
# (0x723c), and the words' strip, 128 x 24 from v 120, at (96, 160) under the
# second (0x727c) -- on the game's 320 x 240, stretched to the window as the
# movie after it is. The rows below the strip are never drawn.
# @orig game:0x8003cacc load_data_screen+0xf0  status:transcribed -- the two quads' corners, UVs, CLUTs and colour as load_data_screen hands them to sub_8003c868, whose drawing is the engine's (data/engine.json)
func _draw_card() -> void:
	var k := card.size / Vector2(320, 240)
	var f := float(CARD_COLOUR) / 0x80
	var dim := Color(f, f, f)
	if card_top:
		card.draw_texture_rect_region(card_top, Rect2(Vector2(100, 30) * k, Vector2(120, 120) * k),
			Rect2(0, 0, 120, 120), dim)
	if card_strip:
		card.draw_texture_rect_region(card_strip, Rect2(Vector2(96, 160) * k, Vector2(128, 24) * k),
			Rect2(0, 120, 128, 24), dim)


# The music the level's coming in started, paused under the scene and played
# on from where it stood after it: KFMenu.pause_music's rule, which game_main
# has a copy of either side of str_play. Until 2026-12-25 it played on under
# the movie's own sound.
# @port engine -- pause_music's calls over the port's sequence
func _music(back: bool) -> void:
	var au := KFAudio.get_audio()
	for c in KFMenu.pause_music(int(KFGame.sound[1]), au.music_playing, int(au.music_seq), back):
		if back:
			au.lib.seq_replay(int(c[1]))
		else:
			au.lib.seq_pause(int(c[1]))
		KFInfo.note("cutscene: the music: %s" % str(c))


# @port engine -- gives the player back its _process and goes
func _finish() -> void:
	KFAudio.get_audio().main_volume(0x7F)         # game_main's, after the scene (0x80014ea8)
	_music(true)
	var p := get_node_or_null("/root/World/Player")
	if p:
		p.set_process(true)
	queue_free()
