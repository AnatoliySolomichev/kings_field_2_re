extends Node2D
# OPEN.EXE: the logos, the attract movies, the title screen and its menu.
#
# `open_main` at 0x80011e14 is the whole overlay -- 1464 bytes of one function
# that the entry point jumps to after setting $gp. What it does, in its order:
#
#   heap_init(0x80100000, 0xf8000); CdInit(); PadInit(0); card_init()
#   init_sound(); init_graphics()                    two 640x240 draw buffers
#   if (*overlay_arg != 1) {                         not just back from a game
#       if (play_movie(3) != 1)                      L0.S, the ASCII logo
#           play_movie(seen ? 1 : 0)                 M0.S / M1.S, the attract
#   }
#   load_opening_data()                              OP.D, once
#   card_start(); spu_master_volume(0x7f, 0x7f); play_title_music()   M2.S
#   fade the title in, any button skipping it
#   for (;;) {                                       the title screen
#       layer_a(1); layer_b(1);
#       if (title_menu(&choice, saves) == 1) break;  a confirm button
#       if (++frames >= 0x178) { play_movie(4); go round the attract again; }
#       layer_c(choice);
#   }
#   *overlay_arg2 = choice
#   if (choice == 0) play_movie(2)                   M3.S, the opening story
#   *next_exe = 1                                    GAME.EXE next
#   draw "Program Loading", card_stop(), PadStop(), ResetGraph(1), return
#
# Every rectangle below is the one in OPEN.EXE, on its own 640x240 screen; the
# layout came out of the POLY_FT4s the three layer routines fill in.
#
# The movies really play. `tools/opening.py video` turns each of the five
# `play_movie` names, and the title screen's music stream, into Ogg Theora that
# a VideoStreamPlayer can take -- 15 frames a second and 37800 Hz stereo, both
# off the stream itself. If those files are missing the state machine still
# runs and shows one decoded frame instead, which is what it did before.
#
# @exe open -- the shell's bytes say boot:

var shell: Node

enum {LOGO, ATTRACT, FADEIN, TITLE, CHOSEN, STORY, LOADING, DONE, TIMED_OUT}

const TIMEOUT := 376              # 0x178, what open_main counts the title to
const FADE := 60                  # the port's; the game's fade is layer_a's own
const STILL_FRAMES := 210         # only used when a movie could not be
                                  # transcoded and a still stands in for it

var state := LOGO
var frames := 0
var movie := 3                    # play_movie(3): L0.S, the ASCII logo
var seen_attract := false         # open_main's $s4
var choice := 0                   # the byte that ends up in overlay_arg2
var saves := 0                    # card_list_saves' count, off the emulator's cards (KFCard)
var art: Texture2D
var kings: Texture2D
var field: Texture2D
var text: Texture2D
var loading: Texture2D
var stills := {}
var hud: Label
var video: VideoStreamPlayer
var music: AudioStreamPlayer
var playing := false
# title_layer_c's pulse (gp+0x14) and its direction (gp+0x18), the fade every
# primitive is drawn less (gp+0xa4, title_confirm_fade's), the two entries'
# colours this frame (0x80 the page as it is) and title_confirm_fade's frames.
var menu := {"pulse": 0, "falling": 0}
var fade := 0
var entries := [DIM, DIM]
var plan := []
var clock := 0                    # open_main's $s2: the title's frames, from its fade-in
var held_off := false             # open_main's wait for the pad to be let go
var lit: Node2D                   # the entries, added to the screen
const DIM := 0x38
const TOP := 0x80


# @orig open:0x80011ee0 open_main+0xcc  status:transcribed -- overlay_arg 1 goes straight to the title, else play_movie(3); the saves counted (card_list_saves, KFCard); the nodes are the port's
func _ready() -> void:
	art = _tex("opd0")
	kings = _tex("opd1")
	field = _tex("opd2")
	text = _tex("opd3")
	loading = _tex("opd4")
	for i in range(5):
		stills[i] = _tex("movie%d" % i)
	video = VideoStreamPlayer.new()
	video.position = Vector2(0, 0)
	video.size = Vector2(640, 240)
	video.expand = true
	video.visible = false
	add_child(video)
	music = AudioStreamPlayer.new()
	var m := "res://opening/title_music.ogg"
	if ResourceLoader.exists(m):
		music.stream = load(m)
		if music.stream is AudioStreamOggVorbis:
			music.stream.loop = true
	add_child(music)
	lit = Node2D.new()                # GetTPage(0, 1, ..): the entries added
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	lit.material = mat
	lit.draw.connect(_draw_entries)
	add_child(lit)
	hud = Label.new()
	hud.position = Vector2(6, 222)
	hud.scale = Vector2(1, 0.5)                 # the screen is squashed; undo it
	hud.add_theme_font_size_override("font_size", 12)
	add_child(hud)
	saves = KFCard.saves().size()     # open_main: card_probe, then card_list_saves
	# open_main only shows the logos when it was not just handed back the
	# machine by GAME.EXE.
	if _arg() == 1:
		_fade_in()
	else:
		_start_movie(3)               # play_movie(3): L0.S, the ASCII logo
	set_process(true)


# The byte at boot:0x800102f8. GAME.EXE leaves 1 in it when it hands the machine
# back, and open_main takes that as "you have seen the logos".
# @port engine -- the shell's byte, off the shell node
func _arg() -> int:
	return shell.overlay_arg if shell else 0


# @port data -- one of the pictures tools/opening.py cuts out of OP.D
func _tex(name: String) -> Texture2D:
	var p := "res://opening/%s.png" % name
	return load(p) if ResourceLoader.exists(p) else null


# One frame of open_main. The game's loop is a frame of its own, so this counts
# them at 60 a second rather than working in seconds.
var acc := 0.0

# @port engine -- runs _tick at the 60 frames a second open_main's loop runs at
func _process(dt: float) -> void:
	acc = minf(acc + dt, 0.25)
	while acc >= 1.0 / 60.0:
		acc -= 1.0 / 60.0
		KFPad.poll()
		_tick()
	queue_redraw()


# @orig open:0x80011e14 open_main  status:partial -- the sequence it runs, not the drawing
func _tick() -> void:
	frames += 1
	match state:
		LOGO, ATTRACT, STORY:
			_movie_tick()
		FADEIN:
			# The first title loop (0x80011f2c): the layers fade in, the
			# entries both pulse (title_layer_c(2)); it ends when the fade is
			# done and a pulse with it, or on any button at all (PadRead then
			# bnez). The fade's own length is the port's (FADE).
			clock += 1
			var done := _entries(2)
			if (frames >= FADE and done) or KFPad.now != 0:
				# 0x80012040: the cursor on CONTINUE when there are saves;
				# then the pad let go before the menu takes a press
				choice = 1 if saves > 0 else 0
				state = TITLE
				frames = 0
				held_off = true
		TITLE:
			clock += 1
			_title_tick()
		CHOSEN, TIMED_OUT:
			_confirm_tick()
		LOADING:
			# open_main sets *next_exe = 1 before drawing this, then returns.
			if frames >= 90:
				state = DONE
				if shell:
					shell.next_exe = shell.GAME
					shell.overlay_arg = 0
					shell.overlay_returned()


# play_movie (0x800136d8): open the file, stream it, and watch the pad.
# @orig open:0x800136d8 play_movie  status:partial -- which file; the streaming is Godot's VideoStreamPlayer
func _start_movie(idx: int) -> void:
	movie = idx
	frames = 0
	playing = false
	var p := "res://opening/movie%d.ogv" % idx
	if ResourceLoader.exists(p):
		video.stream = load(p)
		video.visible = true
		video.play()
		playing = true
	else:
		video.visible = false


# @orig open:0x8001273c play_title_music  status:transcribed
func _start_title_music() -> void:
	# 0x8001273c: CdSearchFile on \OP\M2.S;1 and a seek to it. The file's
	# video track is 16x16 filler; the music is its XA audio.
	if music.stream and not music.playing:
		music.play()


# START returns 1 and skips the whole chain; any of the four face buttons
# returns 2 and skips this movie only.
# @orig open:0x80013960 play_movie+0x288  status:partial -- START ends the chain (1), a face button the movie (2); the game tests them held, this a new press
# @orig open:0x80011ee0 open_main+0xcc  status:transcribed -- what open_main does with what play_movie returns
func _movie_tick() -> void:
	var skipped_all := KFPad.hit_mask(KFPad.START)
	var skipped_one := KFPad.hit_mask(KFPad.TRIANGLE | KFPad.SQUARE
		| KFPad.CIRCLE | KFPad.CROSS)
	var ended := (frames > 8 and playing and not video.is_playing()) \
		or (not playing and frames >= STILL_FRAMES)
	if not (skipped_all or skipped_one or ended):
		return
	video.stop()
	video.visible = false
	playing = false
	frames = 0
	if state == STORY:
		state = LOADING
		return
	if skipped_all:
		seen_attract = true
		_fade_in()
		return
	if state == LOGO and movie == 3:
		# open_main falls straight from the ASCII logo into an attract movie.
		state = ATTRACT
		_start_movie(1 if seen_attract else 0)
		seen_attract = not seen_attract
		return
	_fade_in()


# The title: fading in, from a start or a round of the logos; its clock and
# the fade from 0, the music at its full volume again.
# @port engine -- into the title's fade-in, its clock and the music
func _fade_in() -> void:
	state = FADEIN
	frames = 0
	clock = 0
	fade = 0
	music.volume_db = 0.0
	_start_title_music()


# title_layer_c's state for this frame, its two colours kept for the drawing;
# true when a whole pulse is done.
# @port helper -- layer_c on the title's own pulse, into `entries`
func _entries(arg: int) -> bool:
	var r := layer_c(menu, arg)
	if not (r[0] as Array).is_empty():
		entries = r[0]
	return int(r[1]) == 1


# title_layer_c (0x80012ea0): the two entries' colours (0x80 the page as it
# is) and its pulse. 3 sets the pulse and its direction to 0 and draws
# nothing; 4 puts the pulse at 0x38, both dim; anything else steps the pulse
# -- rising 4 a frame and turning at 0x80, falling 4 while it is 0x39 or
# more and turning at the bottom, which answers 1, a whole pulse done. NEW is
# 0x38 when the argument is 1, else the pulse; CONTINUE 0x38 when it is 0,
# else the pulse. [[NEW, CONTINUE] or [], the answer].
# @orig open:0x80012ea0 title_layer_c  status:verified -- tools/title.py, OPEN.EXE's own over 200 runs of 12 calls from a strewn pulse, direction and fade, 200 of 200; the self-test this to them
static func layer_c(st: Dictionary, arg: int) -> Array:
	if arg == 3:
		st["pulse"] = 0
		st["falling"] = 0
		return [[], 0]
	var done := 0
	if arg == 4:
		st["pulse"] = DIM
	elif int(st["falling"]) == 0:
		st["pulse"] = int(st["pulse"]) + 4
		if int(st["pulse"]) >= TOP:
			st["falling"] = 1
	elif int(st["pulse"]) >= DIM + 1:
		st["pulse"] = int(st["pulse"]) - 4
	else:
		st["falling"] = 0
		done = 1
	var p := int(st["pulse"]) & 0xFF
	return [[DIM if arg == 1 else p, DIM if arg == 0 else p], done]


# sub_8001333c's fade: every primitive's colour less title_confirm_fade's
# fade, held at 0 -- none at all while the fade is 0.
# @orig open:0x8001333c sub_8001333c  status:transcribed -- the colour less the fade; the AddPrim is Godot's drawing
static func faded(colour: int, by: int) -> int:
	return colour if by == 0 else maxi(colour - by, 0)


# title_confirm_fade (0x800123cc), on a choice or the title's timeout: 48
# frames with the fade 0, 2 .. 0x5e, the entries with the choice until the
# fade has been 0x20, then with 4; after each of the first 22 frames the CD's
# volume, 0x7f less six a frame; then 0 and CdControl's pause.
# [[the fade, the entries' argument, the volume after it or -1]].
# @orig open:0x800123cc title_confirm_fade  status:verified -- tools/title.py, OPEN.EXE's own for four choices, 4 of 4: the 48 frames, the layers' arguments and fades, the 22 volumes and the pause; the self-test this to them
static func confirm_plan(pick: int) -> Array:
	var out := []
	var at := pick
	var s1 := 0
	for i in 48:
		var f := 2 * i
		out.append([f, at, 0x7F - s1 if s1 < 0x7F else -1])
		if f == 0x20:
			at = 4
		s1 += 6
	return out


# A frame of title_confirm_fade: the fade, the entries, the music's volume
# after it; at its end the music paused (CdControl 9) and what open_main does
# next -- the story or GAME.EXE for a choice, title_layer_c(3) and the
# FromSoftware logo for a timeout.
# @port engine -- title_confirm_fade's frames, one a tick, the music's volume Godot's
func _confirm_tick() -> void:
	if plan.is_empty():
		plan = confirm_plan(choice)
	var i := frames - 1
	if i < plan.size():
		var row: Array = plan[i]
		fade = int(row[0])
		_entries(int(row[1]))
		if int(row[2]) >= 0:
			music.volume_db = linear_to_db(float(int(row[2])) / 0x7F)
		return
	music.stop()
	music.volume_db = 0.0
	plan = []
	fade = 0
	if state == TIMED_OUT:
		layer_c(menu, 3)
		state = LOGO
		_start_movie(4)                          # L1.S, the FromSoftware logo
	elif choice == 0:
		state = STORY
		_start_movie(2)                          # M3.S, the opening story
	else:
		state = LOADING
		frames = 0


# The title screen's own loop, and title_menu (0x800131ac) inside it.
# @orig open:0x800131ac title_menu  status:transcribed
func _title_tick() -> void:
	if held_off:                      # 0x80012058: the pad let go first
		if KFPad.now != 0:
			_entries(choice)
			return
		held_off = false
	# Confirm: CIRCLE, CROSS or START, each on the frame it goes down.
	if KFPad.hit_mask(KFPad.CIRCLE | KFPad.CROSS | KFPad.START):
		state = CHOSEN
		frames = 0
		plan = []
		if shell:
			shell.overlay_arg2 = choice
		return
	# Move: UP or DOWN, and only when there is a save to move to -- the game
	# passes the number of saves in as the second argument and does nothing
	# with the D-pad when it is zero.
	if saves > 0 and KFPad.hit_mask(KFPad.UP | KFPad.DOWN):
		choice = 0 if choice != 0 else 1
	if clock >= TIMEOUT:
		# 0x178 frames of the title, its fade-in among them, without a
		# decision: the same fade (title_confirm_fade), then title_layer_c(3),
		# play_movie(4), the FromSoftware logo, and round the attract again.
		state = TIMED_OUT
		frames = 0
		plan = []
		return
	_entries(choice)                  # 0x800120d0: title_layer_c(choice)


# @port engine -- draws what the state shows
func _draw() -> void:
	draw_rect(Rect2(0, 0, 640, 240), Color.BLACK)
	match state:
		LOGO, ATTRACT, STORY:
			_draw_still()
		FADEIN, TITLE, CHOSEN, TIMED_OUT:
			_draw_title()
		LOADING:
			_draw_loading()
	hud.text = _caption()


# @port engine -- one decoded frame, in place of a movie that has not been converted
func _draw_still() -> void:
	if playing:
		return                      # the VideoStreamPlayer is drawing it
	var t: Texture2D = stills.get(movie)
	if t:
		# The movies run on a 320-wide screen where the title runs on a
		# 640-wide one, so a movie pixel is two of these.
		draw_texture_rect(t, Rect2(0, (240 - t.get_height()) * 0.5,
			640, t.get_height()), false)


# layer_a (0x8001279c) and layer_b (0x80012b0c), with the rectangles they
# write into their primitives, each less title_confirm_fade's fade
# (sub_8001333c) from a colour of 0x80 -- which is the port's: the colours
# the two put (the artwork's 0x40 among them) and the fade in and out their
# argument runs (gp+4, gp+8) are not read.
# @orig open:0x8001279c title_layer_a  status:partial -- the rectangles; not its colours (the artwork at 0x40) or the fade its argument runs, drawn at 0x80 less title_confirm_fade's fade
# @orig open:0x80012b0c title_layer_b  status:partial -- the rectangles; not its colours or the fade its argument runs, drawn at 0x80 less title_confirm_fade's fade
func _draw_title() -> void:
	var k := float(faded(TOP, fade)) / TOP
	var tint := Color(k, k, k)
	if art:
		draw_texture_rect(art, Rect2(0, 0, 640, 240), false, tint)    # full screen
	if kings:
		draw_texture_rect(kings, Rect2(64, 44, 256, 89), false, tint)  # x 0x40..0x140
	if field:
		draw_texture_rect(field, Rect2(320, 128, 256, 89), false, tint)  # x ..0x240
	if text == null:
		return
	# The two copyright lines layer_b draws, from the same image.
	draw_texture_rect_region(text, Rect2(124, 154, 255, 12), Rect2(0, 0, 255, 12), tint)
	draw_texture_rect_region(text, Rect2(124, 172, 255, 12), Rect2(0, 24, 255, 12), tint)
	lit.queue_redraw()


# title_layer_c's two primitives: NEW is u 0..96 of the text page's row at v
# 16 and CONTINUE u 96..192 of it, each into 96x8 at x 0x110..0x170, y 0xbe
# and 0xca, at this frame's colours less the fade, added to the screen.
# With no saves the cursor stays on NEW and CONTINUE is the dim one.
# @port engine -- title_layer_c's quads, drawn added (GetTPage's abr 1) on the node `lit`
func _draw_entries() -> void:
	if text == null or not state in [FADEIN, TITLE, CHOSEN, TIMED_OUT]:
		return
	var c := []
	for v in entries:
		var f := float(faded(int(v), fade)) / TOP
		c.append(Color(f, f, f))
	lit.draw_texture_rect_region(text, Rect2(272, 190, 96, 8), Rect2(0, 16, 96, 8), c[0])
	lit.draw_texture_rect_region(text, Rect2(272, 202, 96, 8), Rect2(96, 16, 96, 8), c[1])


# @orig open:0x800121f8 open_main+0x3e4  status:partial -- the "Program Loading" card off the 4-bit page at (960, 0); the rectangle is not checked against the primitive
func _draw_loading() -> void:
	if loading:
		draw_texture_rect(loading, Rect2(240, 48, 160, 144), false)


# @port check -- the readout line
func _caption() -> String:
	match state:
		LOGO, ATTRACT, STORY:
			var what := {0: "M0.S, the attract movie", 1: "M1.S, the attract movie",
				2: "M3.S, the opening story", 3: "L0.S, the ASCII logo",
				4: "L1.S, the FromSoftware logo"}
			return ("play_movie(%d): %s   —   START skips everything, " +
				"a face button skips this one") % [movie, what.get(movie, "?")]
		FADEIN:
			return "the title fading in — any button cuts it short"
		TITLE:
			var how := ("UP/DOWN chooses, " if saves > 0
				else "no save on the card, so UP/DOWN does nothing — ")
			return (how + "CIRCLE, CROSS or START confirms — %d frames of " +
				"the %d left before the attract movies") \
				% [TIMEOUT - frames, TIMEOUT]
		CHOSEN:
			return "chosen: %s" % ("NEW" if choice == 0 else "CONTINUE")
		LOADING:
			return "next_exe = 1: the shell loads GAME.EXE"
	return ""
