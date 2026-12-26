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
var loading_strip: Texture2D       # opd4 under its second CLUT, the strip's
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
var menu_prev := 0                # gp+0x1c: the pad word title_menu saw last (nothing else writes it)
# OPEN.EXE's sound. It links libsnd as GAME.EXE does -- its SsUtKeyOn and
# snd_tick are GAME.EXE's instruction for instruction, its pitch table the
# same bytes -- so KFLibSnd is it, over a KFSpu of its own that goes with
# this scene, as GAME.EXE's SsInit stops the chip. init_sound brings it up
# with no tick on the vertical blank: play_sound ticks it itself.
var snd_lib: KFLibSnd = null
var snd_spu: KFSpu = null
var snd_vab := -1                 # gp+0x94: the menu's bank, as SsVabOpenHead gave it
var opd_loaded := false           # open_main's $s5: OP.D read and its bank opened, once
var snd_acc := 0.0
const SPU_FIRST := 0x1010         # SpuMalloc's first block, where SsVabOpenHead(-1) lays the bank (tools/title.py bank_check)
const BANK_HEAD := 0x1F240        # the VAB's place in OP.D (sub_800126ac's gp+0x98)
var lit: Node2D                   # the entries, added to the screen
const DIM := 0x38
const TOP := 0x80
const LOADING_COLOUR := 0x60      # sub_800132f4's colour for the loading card's two quads
# title_layer_a's level and hold (gp+4, gp+8) and title_layer_b's (gp+0xc,
# gp+0x10); the fade-in's phase (open_main's $s1: 0 layer a alone, 1 b and c
# with it); the primitives each drew this frame, and whether c drew
var layer_a_st := {"level": 0, "hold": 0}
var layer_b_st := {"level": 0, "hold": 0}
var fade_phase := 0
var drawn_a := []
var drawn_b := []
var entries_drawn := false
const LAYER_REST := 0x60
const A_PEAK := 0x90
const B_PEAK := 0x80
const ART_COLOUR := 0x40
# [colour (-1 the art's 0x40, else the layer's level), x0, y0, x3, y3, u0,
# v0, u3, v3, clut, semi]: a's art, KING'S and FIELD II; b's three strips
const A_PRIMS := [[-1, 0, 0, 0x280, 0xF0, 0, 0, 0xFF, 0xF0, 0x7800, 0],
	[0, 0x40, 0x2C, 0x140, 0x85, 0, 0, 0xFF, 0x59, 0x7840, 1],
	[0, 0x140, 0x2C, 0x240, 0x85, 0, 0x80, 0xFF, 0xD9, 0x7880, 1]]
const B_PRIMS := [[0, 0x7C, 0x9A, 0x17B, 0xA6, 0, 0, 0xFF, 0x0C, 0x7D00, 1],
	[0, 0x7C, 0xA8, 0x17B, 0xB4, 0, 0x18, 0xFF, 0x24, 0x7D00, 1],
	[0, 0x17C, 0xA8, 0x20C, 0xB4, 0, 0x28, 0x90, 0x34, 0x7D00, 1]]


# @orig open:0x80011ee0 open_main+0xcc  status:transcribed -- overlay_arg 1 goes straight to the title, else play_movie(3); the saves counted (card_list_saves, KFCard); the nodes are the port's
func _ready() -> void:
	art = _tex("opd0")
	kings = _tex("opd1")
	field = _tex("opd2")
	text = _tex("opd3")
	loading = _tex("opd4")
	loading_strip = _tex("opd4_c1")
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
	_init_sound()                     # open_main: init_sound, before init_graphics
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

# @port engine -- runs _tick at the 60 frames a second open_main's loop runs at, and the chip's vertical blanks
func _process(dt: float) -> void:
	acc = minf(acc + dt, 0.25)
	while acc >= 1.0 / 60.0:
		acc -= 1.0 / 60.0
		KFPad.poll()
		_tick()
	# the chip runs on whatever the program does: its envelopes a vertical
	# blank at a time (libsnd's tick is play_sound's alone)
	snd_acc = minf(snd_acc + dt, 0.25)
	while snd_acc >= 1.0 / 60.0:
		snd_acc -= 1.0 / 60.0
		if snd_spu != null:
			snd_spu.vblank()
	queue_redraw()


# init_sound (0x80012644): SsInit -- the chip GAME.EXE may have left
# sounding silenced (KFAudio.chip_reset) --, no tick on the vertical blank
# (SsSetTickMode(0x1000)), the reverb's type 5 (SsUtSetReverbType), the
# chip's main volume 0, the reverb on and its depth 0x30 each side
# (SsUtReverbOn, SsUtSetReverbDepth), the CD's mixing on (SsSetSerialAttr)
# -- here the library as SsInit leaves it, a KFLibSnd with the pitch table
# (sound.json's, GAME.EXE's: OPEN.EXE has the same bytes at 0x8003faa8, and
# the menu's two notes read nothing round it), and the chip.
# @orig open:0x80012644 init_sound  status:transcribed -- the library and the chip made, the main volume 0 and the reverb, the 38 writes OPEN.EXE's own three calls make (tools/spu.py reverb_writes, through sound.json); the CD's mixing is the movie player's
func _init_sound() -> void:
	KFAudio.chip_reset()              # SsInit's SpuInit: the console has one chip
	snd_lib = KFLibSnd.new()
	var room := []                    # what SsUtSetReverbType(5), On and Depth(0x30, 0x30) write
	if FileAccess.file_exists("res://sound.json"):
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://sound.json"))
		if typeof(d) == TYPE_DICTIONARY and d.has("pitch"):
			snd_lib.pitch_table = PackedInt32Array(d["pitch"])
			room = d.get("reverb", {}).get("open", [])
	snd_spu = KFSpu.new()
	snd_spu.name = "KFSpu"
	add_child(snd_spu)
	_main_volume(0)
	for x in room:
		snd_spu.write(int(x[0]), int(x[1]))


# spu_master_volume(v, v): SsSetMVol, OPEN.EXE's own copy (0x80020edc) -- 0 as init_sound brings the sound up, 0x7f as a movie begins
# (play_movie, 0x80013814) and as the title comes in (0x80011f50), 0 as the
# choice is made and the program ends (0x8001237c).
# @port engine -- KFLibSnd.main_volume's two registers written into the opening's chip
func _main_volume(v: int) -> void:
	if snd_spu == null:
		return
	for x in KFLibSnd.main_volume(v, v):
		snd_spu.write(int(x[0]), int(x[1]))


# sub_800126ac, once, after load_opening_data: the TIMs into video memory
# (0x800135bc -- _ready's textures), then OP.D's VAB at +0x1f240 opened,
# SsVabOpenHead(header, -1) -- the first id free and SpuMalloc's first
# block -- its body sent and waited for (SsVabTransBody,
# SsVabTransCompleted(1)); the id in gp+0x94, -1 when the open fails.
# @orig open:0x800126ac sub_800126ac  status:partial -- the bank opened at SpuMalloc's first block and its samples in the chip at once, KFLibSnd.open_bank, held to OPEN.EXE's own (tools/title.py bank_check; the self-test the header it leaves); the TIMs are _ready's textures
func _open_bank() -> void:
	snd_vab = -1
	var vh := "res://opening/title_sound.vh"
	var rows_path := "res://opening/title_sound.json"
	if snd_lib == null or not FileAccess.file_exists(vh) or not FileAccess.file_exists(rows_path):
		return
	snd_vab = snd_lib.open_bank(FileAccess.get_file_as_bytes(vh), SPU_FIRST)
	if snd_vab < 0:
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(rows_path))
	var pcm := FileAccess.get_file_as_bytes("res://opening/title_sound.pcm")
	var at := SPU_FIRST
	for r in d["samples"]:
		var off := int(r[0]) * 2
		var n := int(r[1]) * 2
		snd_spu.place(at >> 3, pcm.slice(off, off + n), int(r[2]))
		at += int(r[3])


# play_sound (0x8001362c): SsUtKeyOn(vab, program, tone, note, 0, left,
# right), each a halfword's sign, and libsnd's tick at once -- OPEN.EXE has
# no other -- or nothing when the program, the tone and the note are all 0.
# The key-on's arguments, or []; with no library (the self-test's) only that.
# @orig open:0x8001362c play_sound  status:verified -- tools/title.py play_check, OPEN.EXE's own over 300 calls, SsUtKeyOn and snd_tick stood in for: their arguments and order, or neither; the self-test this to it
static func play_sound(lib: KFLibSnd, spu: KFSpu, vab: int, prog: int, tone: int, note: int,
		left: int, right: int) -> Array:
	if prog & 0xFFFF == 0 and tone & 0xFFFF == 0 and note & 0xFFFF == 0:
		return []
	var a := [KFLibSnd.s16(vab), KFLibSnd.s16(prog), KFLibSnd.s16(tone), KFLibSnd.s16(note), 0,
		KFLibSnd.s16(left), KFLibSnd.s16(right)]
	if lib == null:
		return a
	lib.spu.clear()
	lib.key_on(a[0], a[1], a[2], a[3], a[4], a[5], a[6])
	lib.tick(spu.envx())
	for x in lib.spu:
		spu.write(int(x[0]), int(x[1]))
	lib.spu.clear()
	return a


# @orig open:0x80011e14 open_main  status:partial -- the sequence it runs but for three things (BACKLOG.md, "the title runs twice too fast"): its frames are 30 a second (frame_end's VSync(2), 0x80013428), here 60; the 30 blanks before the story (0x800120e4); the pad waited for with the screen still (0x80012034), here the entries pulse on; else the title's layers frame by frame, the movies through VideoStreamPlayer (a decoded still when one is not transcoded), and the Program Loading card's two quads (transcribed)
func _tick() -> void:
	frames += 1
	match state:
		LOGO, ATTRACT, STORY:
			_movie_tick()
		FADEIN:
			# The first title loop (0x80011f60): layer_a(0) alone until it
			# answers 1, then layer_a(1), layer_b(0) and the entries both
			# pulsing (title_layer_c(2)) -- from that same frame; it ends when
			# b and c have answered 1 on one frame, or on any button at all
			# (PadRead then bnez).
			clock += 1
			var done := false
			if fade_phase == 0:
				var ra := layer_ab(layer_a_st, A_PRIMS, A_PEAK, 0)
				drawn_a = ra[0]
				if int(ra[1]) == 1:
					fade_phase = 1
			else:
				drawn_a = layer_ab(layer_a_st, A_PRIMS, A_PEAK, 1)[0]
			entries_drawn = false
			if fade_phase == 1:
				var rb := layer_ab(layer_b_st, B_PRIMS, B_PEAK, 0)
				drawn_b = rb[0]
				var rc := _entries(2)
				entries_drawn = true
				done = int(rb[1]) == 1 and rc
			if done or KFPad.now != 0:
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
					_main_volume(0)       # 0x8001237c
					shell.next_exe = shell.GAME
					shell.overlay_arg = 0
					shell.overlay_returned()


# play_movie (0x800136d8): open the file, stream it, and watch the pad.
# @orig open:0x800136d8 play_movie  status:transcribed -- whole: which file, its frames streamed by Godot's VideoStreamPlayer, the pad watched by _movie_tick (START 1, a face button 2)
func _start_movie(idx: int) -> void:
	movie = idx
	frames = 0
	playing = false
	_main_volume(0x7F)                # 0x80013814
	var r := movie_rect(idx)          # 0x80013854: sub_80013b6c(idx)
	video.position = Vector2(0, int(r[0]))
	video.size = Vector2(640, int(r[1]))
	var p := "res://opening/movie%d.ogv" % idx
	if ResourceLoader.exists(p):
		video.stream = load(p)
		video.visible = true
		video.play()
		playing = true
	else:
		video.visible = false


# sub_80013b6c(idx), which play_movie calls before the stream: the decoder's
# buffers and slices, and the picture's rectangle on the 240-line screen --
# movie 0 (M0.S, 320 by 176) letterboxed, 176 lines from y 32 (and the
# second buffer's from 272), any other the whole 240, as END.EXE's
# end_movie_rect does for its own movie 0. [y, height].
# @orig open:0x80013b6c sub_80013b6c  status:partial -- the picture's rectangle, held to OPEN.EXE's own (tools/title.py movie_rect_check, every index); the decoder's buffers, the second buffer's place and the slices are Godot's VideoStreamPlayer
static func movie_rect(i: int) -> Array:
	return [0, 0xF0] if i != 0 else [0x20, 0xB0]


# @orig open:0x8001273c play_title_music  status:transcribed
func _start_title_music() -> void:
	# 0x8001273c: CdSearchFile on \OP\M2.S;1 and a seek to it. The file's
	# video track is 16x16 filler; the music is its XA audio.
	if music.stream and not music.playing:
		music.play()


# START returns 1 and skips the whole chain; any of the four face buttons
# returns 2 and skips this movie only. play_movie reads PadRead(1) every frame
# and tests the bits held, not new presses.
# @orig open:0x80013960 play_movie+0x288  status:partial -- not the CD's volume brought down over 63 blanks when a movie is cut short (0x80013a10) nor the pad waited for after it (0x80013a4c); START ends the chain (1), a face button the movie (2), tested held through PadRead (KFPad.now) as the game does; the movie's frames are Godot's
# @orig open:0x80011ee0 open_main+0xcc  status:partial -- what open_main does with what play_movie returns, but an attract movie follows L1.S too unless START ended it (0x800120a4), here the title comes at once; and which of the two is next (its $s4) does not hang on START there
func _movie_tick() -> void:
	var skipped_all := (KFPad.now & KFPad.START) != 0
	var skipped_one := (KFPad.now & (KFPad.TRIANGLE | KFPad.SQUARE
		| KFPad.CIRCLE | KFPad.CROSS)) != 0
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
	if not opd_loaded:                # 0x80011f2c: load_opening_data and its bank, once
		opd_loaded = true
		_open_bank()
	state = FADEIN
	frames = 0
	clock = 0
	fade = 0
	fade_phase = 0
	drawn_a = []
	drawn_b = []
	entries_drawn = false
	_main_volume(0x7F)                # 0x80011f50
	music.volume_db = 0.0
	_start_title_music()


# title_layer_c's state for this frame, its two colours kept for the drawing;
# true when a whole pulse is done.
# @port helper -- layer_c on the title's own pulse, into `entries`
func _entries(arg: int) -> bool:
	entries_drawn = true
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
		drawn_a = layer_ab(layer_a_st, A_PRIMS, A_PEAK, 1)[0]
		drawn_b = layer_ab(layer_b_st, B_PRIMS, B_PEAK, 1)[0]
		_entries(int(row[1]))
		if int(row[2]) >= 0:
			music.volume_db = linear_to_db(float(int(row[2])) / 0x7F)
		return
	music.stop()
	music.volume_db = 0.0
	plan = []
	fade = 0
	if state == TIMED_OUT:
		drawn_a = layer_ab(layer_a_st, A_PRIMS, A_PEAK, 2)[0]     # 0x80012084: all three reset
		drawn_b = layer_ab(layer_b_st, B_PRIMS, B_PEAK, 2)[0]
		layer_c(menu, 3)
		state = LOGO
		_start_movie(4)                          # L1.S, the FromSoftware logo
	elif choice == 0:
		state = STORY
		_start_movie(2)                          # M3.S, the opening story
	else:
		state = LOADING
		frames = 0


# The title screen's own loop, a frame of it: the layers, title_menu, the
# clock's end, the entries.
# @orig open:0x80012044 open_main+0x230  status:transcribed -- the title's loop: layer_a(1), layer_b(1), title_menu's answer 1 the choice, 0x178 frames the timeout, else title_layer_c(choice)
func _title_tick() -> void:
	if not held_off:                  # 0x8001204c: layer_a(1), layer_b(1) each frame of the menu
		drawn_a = layer_ab(layer_a_st, A_PRIMS, A_PEAK, 1)[0]
		drawn_b = layer_ab(layer_b_st, B_PRIMS, B_PEAK, 1)[0]
	if held_off:                      # 0x80012058: the pad let go first
		if KFPad.now != 0:
			_entries(choice)
			return
		held_off = false
	var st := {"choice": choice, "prev": menu_prev}
	var r := title_menu(st, KFPad.now, saves)
	choice = int(st["choice"])
	menu_prev = int(st["prev"])
	for s in r[1]:
		play_sound(snd_lib, snd_spu, snd_vab, int(s[0]), int(s[1]), int(s[2]), int(s[3]), int(s[4]))
	if int(r[0]) == 1:                # 0x80012068: the choice made -- after a move on the same frame
		state = CHOSEN
		frames = 0
		plan = []
		if shell:
			shell.overlay_arg2 = choice
		return
	if clock >= TIMEOUT:
		# 0x178 frames of the title, its fade-in among them, without a
		# decision: the same fade (title_confirm_fade), then title_layer_c(3),
		# play_movie(4), the FromSoftware logo, and round the attract again.
		state = TIMED_OUT
		frames = 0
		plan = []
		return
	_entries(choice)                  # 0x800120d0: title_layer_c(choice)


# title_menu (0x800131ac), a frame of the menu: the pad (PadRead(1)) against
# the word it kept last time (gp+0x1c). A new press -- down now, not in the
# word kept, each button on its own -- of CIRCLE, CROSS or START plays note
# 0x3a at 0x70 and answers 1; of UP or DOWN plays 0x5a at 0x50 and flips the
# choice, but only with a save to move to (the sound either way); then the
# word kept. [the answer, play_sound's calls as [program, tone, note, left,
# right]] -- the bank, gp+0x94, the caller's -- and `st`, the choice and
# the word kept, as it leaves them.
# @orig open:0x800131ac title_menu  status:verified -- tools/title.py menu_check, OPEN.EXE's own over 400 calls from strewn pad words, words kept, choices and save counts, PadRead and play_sound stood in for: the answer, the choice, the word kept and play_sound's calls; the self-test this to them
static func title_menu(st: Dictionary, now: int, saves: int) -> Array:
	var prev := int(st["prev"])
	var ret := 0
	var sounds := []
	if _fresh(now, prev, KFPad.CIRCLE) or _fresh(now, prev, KFPad.CROSS) \
			or _fresh(now, prev, KFPad.START):
		sounds.append([0, 0, 0x3A, 0x70, 0x70])
		ret = 1
	if _fresh(now, prev, KFPad.UP) or _fresh(now, prev, KFPad.DOWN):
		sounds.append([0, 0, 0x5A, 0x50, 0x50])
		if saves != 0:
			st["choice"] = 1 if int(st["choice"]) == 0 else 0
	st["prev"] = now
	return [ret, sounds]


# @port helper -- a button down in `now` and not in `prev`
static func _fresh(now: int, prev: int, b: int) -> bool:
	return (now & b) != 0 and (prev & b) == 0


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


# title_layer_a (0x8001279c) and title_layer_b (0x80012b0c), one machine on
# a level and a hold: 2 zeroes both and draws nothing, the answer 0; 1 sets
# the hold and the level 0x60, then goes on as any other argument: not
# holding, the level 4 up and at the peak (a 0x90, b 0x80) the hold; holding,
# 4 down while above 0x60, else the answer 1. So the fade-in rises past 0x60
# to the peak and settles back. Then the primitives at the level after the
# step (A_PRIMS, B_PRIMS) -- a's art at 0x40, opaque; its KING'S and FIELD
# II and b's three strips at the level, added (GetTPage's abr 1,
# SetSemiTrans). [the primitives, each [colour, x0, y0, x3, y3, u0, v0, u3,
# v3, clut, semi], the answer].
# @orig open:0x8001279c title_layer_a  status:verified -- tools/title.py ab_check, OPEN.EXE's own over 100 runs of 60 calls from a strewn level, hold and fade: every primitive's colour, place, UVs, CLUT and semi-transparency, the answer and the state; the self-test this to them
# @orig open:0x80012b0c title_layer_b  status:verified -- the same, 100 runs of 60 calls
static func layer_ab(st: Dictionary, prims: Array, peak: int, arg: int) -> Array:
	if arg == 2:
		st["level"] = 0
		st["hold"] = 0
		return [[], 0]
	if arg == 1:
		st["hold"] = 1
		st["level"] = LAYER_REST
	var done := 0
	if int(st["hold"]) == 0:
		st["level"] = int(st["level"]) + 4
		if int(st["level"]) >= peak:
			st["hold"] = 1
	elif int(st["level"]) >= LAYER_REST + 1:
		st["level"] = int(st["level"]) - 4
	else:
		done = 1
	var out := []
	for p in prims:
		var q: Array = (p as Array).duplicate()
		q[0] = ART_COLOUR if int(p[0]) == -1 else int(st["level"]) & 0xFF
		out.append(q)
	return [out, done]


# The two layers as this frame left them: a's art (opaque) here, under
# everything; their added primitives are _draw_entries' on `lit`. Each colour
# less title_confirm_fade's fade, 0x80 the picture as it is.
# @port engine -- title_layer_a's art drawn, at its colour less the fade
func _draw_title() -> void:
	for p in drawn_a:
		if int(p[10]) == 0 and art:
			draw_texture_rect(art, _prim_rect(p), false, _tint(int(p[0])))
	lit.queue_redraw()


# @port helper -- a primitive's rectangle, x0, y0 to x3, y3
static func _prim_rect(p: Array) -> Rect2:
	return Rect2(int(p[1]), int(p[2]), int(p[3]) - int(p[1]), int(p[4]) - int(p[2]))


# @port helper -- a colour less the fade, as Godot's tint (0x80 is 1)
func _tint(c: int) -> Color:
	var k := float(faded(c, fade)) / TOP
	return Color(k, k, k)


# @port engine -- the layers' added primitives: KING'S and FIELD II out of their pictures, b's strips out of the text page
func _draw_added() -> void:
	for i in drawn_a.size():
		var p: Array = drawn_a[i]
		var t: Texture2D = kings if i == 1 else field
		if int(p[10]) == 1 and t:
			lit.draw_texture_rect(t, _prim_rect(p), false, _tint(int(p[0])))
	if text == null:
		return
	for p in drawn_b:
		lit.draw_texture_rect_region(text, _prim_rect(p), Rect2(int(p[5]), int(p[6]),
			int(p[7]) - int(p[5]), int(p[8]) - int(p[6])), _tint(int(p[0])))


# title_layer_c's two primitives: NEW is u 0..96 of the text page's row at v
# 16 and CONTINUE u 96..192 of it, each into 96x8 at x 0x110..0x170, y 0xbe
# and 0xca, at this frame's colours less the fade, added to the screen.
# With no saves the cursor stays on NEW and CONTINUE is the dim one.
# @port engine -- title_layer_c's quads, drawn added (GetTPage's abr 1) on the node `lit`
func _draw_entries() -> void:
	if not state in [FADEIN, TITLE, CHOSEN, TIMED_OUT]:
		return
	_draw_added()
	if text == null or not entries_drawn:
		return
	var c := []
	for v in entries:
		var f := float(faded(int(v), fade)) / TOP
		c.append(Color(f, f, f))
	lit.draw_texture_rect_region(text, Rect2(272, 190, 96, 8), Rect2(0, 16, 96, 8), c[0])
	lit.draw_texture_rect_region(text, Rect2(272, 202, 96, 8), Rect2(96, 16, 96, 8), c[1])


# open_main's last screen, once the display is 320 x 240 (SetDefDispEnv
# 0x140, 0xf0): two POLY_FT4s off the 4-bit page at (960, 0), both coloured
# 0x60 (sub_800132f4; sub_8001333c takes off a fade that frame_begin has
# cleared) -- the card's top-left 120 x 120 at (100, 30) under its first
# CLUT (0x323c), and its "Program Loading" strip, 160 x 24 from v 120, at
# (80, 160) under its second (0x327c), which tools/opening.py writes as
# opd4_c1. This canvas is 640 wide, so x is doubled.
# @orig open:0x800121f8 open_main+0x3e4  status:transcribed -- the two POLY_FT4s, their places, UVs, CLUTs and colour off the listing; drawn into both buffers there, every frame here
func _draw_loading() -> void:
	var f := float(LOADING_COLOUR) / TOP
	var dim := Color(f, f, f)
	if loading:
		draw_texture_rect_region(loading, Rect2(200, 30, 240, 120), Rect2(0, 0, 120, 120), dim)
	var strip := loading_strip if loading_strip else loading
	if strip:
		draw_texture_rect_region(strip, Rect2(160, 160, 320, 24), Rect2(0, 120, 160, 24), dim)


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
