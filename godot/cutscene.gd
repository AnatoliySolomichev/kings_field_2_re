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
var card_frames := 0
var reads := false                 # the level is being read under the card

# Where the reads have no time of their own -- with F4 on, in the checks -- the
# card would flash by. Ninety frames is this port's; in the game, and in the port
# since 2026-12-30, it stands for as long as the CD takes, six seconds for the
# first level behind the six before the title's screen (loadscreen.gd).
const CARD_FRAMES := 90


# @orig game:0x80014ddc game_main+0x208  status:verified -- a new game's music paused before its scene (cue_sound), as the PAUSE screen's: tools/routines.py opening_music_cases, 100 of 100 runs of the game's own stretch over the music byte, the word and the branch strewn; the self-test
# @orig game:0x80014e4c game_main+0x278  status:verified -- the guard bne $s1, 1, so on a new game only: cutscene_number 3, cutscene_record, then 0x80061bc4 -> str_play: which movie by the record it leaves, or none, in the game's own run whole, tools/worldframe.py --only start, 84 of 84 games begun (50 new, 34 off a card)
# @orig game:0x80061bc4 sub_80061bc4  status:verified -- a bare call of str_play, the same check
# @orig game:0x8003c9dc load_data_screen  status:transcribed -- LOAD.MSG read and drawn as its two quads (loadscreen.gd draw_card, verified); the read itself is Godot's, and the card stands as long as the drive takes (loadscreen.gd, crossing.gd _enters)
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
	reads = KFDisc.timed and not KFGame.enhanced
	if not reads:
		_music(false)
		KFModels.film(0, true)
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
	hint.name = "Hint"
	hint.visible = false                # with the movie, not over the card
	add_child(hint)
	if has_card:
		card = Control.new()
		card.anchor_right = 1.0
		card.anchor_bottom = 1.0
		card.draw.connect(_draw_card)
		add_child(card)
		card_frames = 1 if reads else CARD_FRAMES
		video.visible = false
	else:
		video.play()
		hint.visible = true
		started = true
	# The world runs on behind the movie in the game too, but the player should
	# not be walking about during it.
	var p := get_node_or_null("/root/World/Player")
	if p:
		p.set_process(false)


# @port engine -- the card while the level is read, or its 90 frames, then the movie to its end. GAME.EXE's
# str_play reads no button -- of the 124 routines it reaches only
# clear_movement_state touches `buttons`, to mask it, and none calls PadRead --
# so the game's movies play out; with F4 on (KFGame.enhanced, IMPROVEMENTS.md
# 2) START, a face button or Escape skips it, OPEN.EXE's play_movie rule
func _process(_dt: float) -> void:
	KFPad.poll()
	if reads:
		var cr := get_node_or_null("../Crossing")
		if cr != null and not cr.rounds.is_empty():
			return                      # enter_current_level, the card up yet
		reads = false
		_music(false)
		KFModels.film(0, true)
	if card_frames > 0:
		# load_data_screen goes up first; the movie only follows it.
		card_frames -= 1
		if card_frames == 0:
			if card:
				card.queue_free()
				card = null
			if video.stream:
				video.visible = true
				get_node("Hint").visible = true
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


# @port engine -- the card load_data_screen puts up, over the whole window (loadscreen.gd draw_card)
func _draw_card() -> void:
	LOADSCREEN.draw_card(card, card.size)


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
	KFModels.film(0, false)
	queue_free()
