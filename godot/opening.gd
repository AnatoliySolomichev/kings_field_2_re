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
# It is written here as it is there, one routine run down the page: `open_main`,
# `play_movie` and `title_confirm_fade` wait where the game waits -- a frame is
# two vertical blanks (frame_end's VSync(2)), so the title goes at 30 a second --
# and `_process` counts the blanks and reads the pad once for each. The
# self-test runs the whole of it, its movies stood in for, beside OPEN.EXE's
# own (tools/title.py main_runs).
#
# The movies really play. `tools/opening.py video` turns each of the five
# `play_movie` names, and the title screen's music stream, into Ogg Theora that
# a VideoStreamPlayer can take -- 15 frames a second and 37800 Hz stereo, both
# off the stream itself. If those files are missing the sequence still runs and
# shows one decoded frame instead, which is what it did before.
#
# @exe open -- the shell's bytes say boot:

var shell: Node

enum {MOVIE, FADEIN, TITLE, CHOSEN, LOADING}

const TIMEOUT := 376              # 0x178, what open_main counts the title to
const STILL_FRAMES := 105         # only used when a movie could not be
                                  # transcoded and a still stands in for it
const CARD_STANDS := 86           # the Program Loading card's blanks while the shell reads GAME.EXE off the disc

var state := MOVIE                # what the readout says; nothing is decided by it
var due := 0                      # the blanks the program still waits
signal blank                      # they are over
var movie := 3                    # play_movie's argument
var movie_at := 0                 # the frames of it the program has gone round
var seen := 0                     # open_main's $s4: which attract movie is next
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
var frozen: Texture2D = null       # the movie's picture as it was when it was cut short
# title_layer_c's pulse (gp+0x14) and its direction (gp+0x18), the fade every
# primitive is drawn less (gp+0xa4, title_confirm_fade's; frame_begin's 0).
var menu := {"pulse": 0, "falling": 0}
var fade := 0
var clock := 0                    # open_main's $s2: the title's frames, from its fade-in
var menu_prev := 0                # gp+0x1c: the pad word title_menu saw last (nothing else writes it)
# OPEN.EXE's sound. It links libsnd as GAME.EXE does -- its SsUtKeyOn and
# snd_tick are GAME.EXE's instruction for instruction, its pitch table the
# same bytes -- so KFLibSnd is it, over a KFSpu of its own that goes with
# this scene, as GAME.EXE's SsInit stops the chip. init_sound brings it up
# with no tick on the vertical blank: play_sound ticks it itself.
var snd_lib: KFLibSnd = null
var snd_spu: KFSpu = null
var snd_vab := -1                 # gp+0x94: the menu's bank, as SsVabOpenHead gave it
const SPU_FIRST := 0x1010         # SpuMalloc's first block, where SsVabOpenHead(-1) lays the bank (tools/title.py bank_check)
const BANK_HEAD := 0x1F240        # the VAB's place in OP.D (sub_800126ac's gp+0x98)
var lit: Node2D                   # the entries, added to the screen
const DIM := 0x38
const TOP := 0x80
const LOADING_COLOUR := 0x60      # sub_800132f4's colour for the loading card's two quads
# title_layer_a's level and hold (gp+4, gp+8) and title_layer_b's (gp+0xc,
# gp+0x10); the primitives AddPrim has been given since frame_begin, and the
# ones on the screen: [colour, x0, y0, x3, y3, u0, v0, u3, v3, clut, semi]
var layer_a_st := {"level": 0, "hold": 0}
var layer_b_st := {"level": 0, "hold": 0}
var drawn := []
var on_screen := []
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
# title_layer_c's NEW and CONTINUE, off the same page
const C_PRIMS := [[0, 0x110, 0xBE, 0x170, 0xC6, 0, 0x10, 0x60, 0x18, 0x7D00, 1],
	[0, 0x110, 0xCA, 0x170, 0xD2, 0x60, 0x10, 0xC0, 0x18, 0x7D00, 1]]
# the Program Loading card's two, on a screen 320 wide: the card's top left
# and its strip, each under a CLUT of its own
const CARD_PRIMS := [[LOADING_COLOUR, 0x64, 0x1E, 0xDC, 0x96, 0, 0, 0x78, 0x78, 0x323C, 0],
	[LOADING_COLOUR, 0x50, 0xA0, 0xF0, 0xB8, 0, 0x78, 0xA0, 0x90, 0x327C, 0]]


# @port engine -- the pictures and the nodes, then open_main, which init_sound opens
func _ready() -> void:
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
	lit.draw.connect(_draw_added)
	add_child(lit)
	hud = Label.new()
	hud.position = Vector2(6, 222)
	hud.scale = Vector2(1, 0.5)                 # the screen is squashed; undo it
	hud.add_theme_font_size_override("font_size", 12)
	add_child(hud)
	_init_sound()                     # open_main: init_sound, before init_graphics
	set_process(true)
	open_main()


# The byte at boot:0x800102f8. GAME.EXE leaves 1 in it when it hands the machine
# back, and open_main takes that as "you have seen the logos".
# @port engine -- the shell's byte, off the shell node
func _arg() -> int:
	return shell.overlay_arg if shell else 0


# @port data -- one of the pictures tools/opening.py cuts out of OP.D
func _tex(name: String) -> Texture2D:
	var p := "res://opening/%s.png" % name
	return load(p) if ResourceLoader.exists(p) else null


# @port engine -- a vertical blank at a time, 60 a second: the pad read, the program let on when what it waits is over, the chip's envelopes
func _process(dt: float) -> void:
	acc = minf(acc + dt, 0.25)
	while acc >= 1.0 / 60.0:
		acc -= 1.0 / 60.0
		KFPad.poll()
		tick_blank()
		# the chip runs on whatever the program does (libsnd's tick is
		# play_sound's alone)
		if snd_spu != null:
			snd_spu.vblank()
	queue_redraw()
	lit.queue_redraw()


var acc := 0.0

# @port engine -- one vertical blank for the program: it goes on when the last it waits for has come
func tick_blank() -> void:
	if due > 0:
		due -= 1
		if due == 0:
			blank.emit()


# @port engine -- VSync: the program stands still for n blanks
func _wait(n: int) -> void:
	due = n
	await blank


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


# The TIMs of OP.D put up, each its CLUT and its picture (LoadImage).
# @port engine -- 0x800135bc's uploads (data/engine.json): the pictures tools/opening.py cuts out of OP.D
func _tims() -> void:
	art = _tex("opd0")
	kings = _tex("opd1")
	field = _tex("opd2")
	text = _tex("opd3")
	loading = _tex("opd4")
	loading_strip = _tex("opd4_c1")


# sub_800126ac, once, after load_opening_data: the TIMs into video memory
# (0x800135bc), then OP.D's VAB at +0x1f240 opened, SsVabOpenHead(header, -1)
# -- the first id free and SpuMalloc's first block -- its body sent and
# waited for (SsVabTransBody, SsVabTransCompleted(1)); the id in gp+0x94, -1
# when the open fails, and then no body.
# @orig open:0x800126ac sub_800126ac  status:verified -- the pictures, the open, the body, in that order (tools/title.py bank_check, OPEN.EXE's own run; the self-test the header it leaves); once, where open_main calls it (main_runs, 40 of 40)
func _open_bank() -> void:
	_tims()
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


# The title loops (0x80011f60, 0x80012044): the layers, frame by frame.
# In a frame's own words: frame_begin clears what is drawn and the fade,
# frame_end puts it on the screen and waits the frame out.
# @port engine -- frame_begin (0x800133c8): the frame's primitives none and the fade 0; the ordering table and the two buffers are Godot's
func frame_begin() -> void:
	drawn = []
	fade = 0


# @port engine -- frame_end (0x80013418): the frame shown and two blanks waited, its VSync(2); DrawSync and the two environments are Godot's
func frame_end() -> void:
	on_screen = drawn
	await _wait(2)


# The three layers on their own state, their primitives added at their colours
# less the fade (sub_8001333c); each answers 1 when it has settled.
# @port helper -- layer_ab on title_layer_a's state
func _layer_a(arg: int) -> int:
	return _add(layer_ab(layer_a_st, A_PRIMS, A_PEAK, arg))


# @port helper -- layer_ab on title_layer_b's state
func _layer_b(arg: int) -> int:
	return _add(layer_ab(layer_b_st, B_PRIMS, B_PEAK, arg))


# @port helper -- layer_c on the title's own pulse, NEW and CONTINUE at its two colours
func _layer_c(arg: int) -> int:
	var r := layer_c(menu, arg)
	var out := []
	for i in (r[0] as Array).size():
		var q: Array = (C_PRIMS[i] as Array).duplicate()
		q[0] = int(r[0][i])
		out.append(q)
	return _add([out, r[1]])


# @port helper -- a layer's primitives less the fade, among the frame's; its answer
func _add(r: Array) -> int:
	for p in r[0]:
		p[0] = faded(int(p[0]), fade)
		drawn.append(p)
	return int(r[1])


# The whole of OPEN.EXE. Three things of it are easily missed: after the
# FromSoftware logo that a title left alone brings, an attract movie comes too
# unless START ended the logo; which of the two is next ($s4) goes round only
# when one is played, and START on the ASCII logo makes it M1.S; and the title's
# clock counts its fade-in.
# @orig open:0x80011e14 open_main  status:verified -- whole, from its entry to its return (tools/title.py main_runs): 40 of 40 runs, 28269 of 28269 waits, the movies stood in for (a few frames each), the disc, the card and the chip too; the self-test this to them
func open_main() -> void:
	_init_sound()                     # init_sound, before init_graphics
	var loaded := false               # $s5: OP.D and its bank, once
	if _arg() != 1:                   # 0x80011ee0: not just handed back the machine by GAME.EXE
		if await play_movie(3) == 1:  # L0.S, the ASCII logo
			seen = 1
		else:
			await _attract()
	while true:                       # 0x80011f2c
		if not loaded:
			loaded = true
			_open_bank()
		choice = 0
		_main_volume(0x7F)
		play_title_music()
		state = FADEIN
		var phase := 0                # $s1: layer a alone, then b and the entries with it
		while true:                   # 0x80011f60: the fade-in, any button at all ending it
			frame_begin()
			clock += 1
			if phase == 0:
				phase = _layer_a(0)
			else:
				_layer_a(1)
			if phase == 1:
				var rb := _layer_b(0)
				var rc := _layer_c(2)     # both entries pulsing
				if rb == 1 and rc == 1:
					break
			if KFPad.now != 0:
				break
			await frame_end()
		saves = _saves()              # card_probe, then card_list_saves
		if saves != 0:                # the cursor on CONTINUE
			choice = 1
		while KFPad.now != 0:         # 0x80012034: the pad let go, the screen as it was
			await _wait(1)
		state = TITLE
		var chosen := false
		while true:                   # 0x80012044: the title's menu
			frame_begin()
			clock += 1
			_layer_a(1)
			_layer_b(1)
			var st := {"choice": choice, "prev": menu_prev}
			var r := title_menu(st, KFPad.now, saves)
			choice = int(st["choice"])
			menu_prev = int(st["prev"])
			for s in r[1]:
				_sound(s)
			if int(r[0]) == 1:
				chosen = true
				break
			if clock >= TIMEOUT:
				break
			_layer_c(choice)
			await frame_end()
		if chosen:
			break
		await title_confirm_fade(choice)
		clock = 0
		_layer_a(2)                   # 0x80012084: all three as they were at the start
		_layer_b(2)
		_layer_c(3)
		if await play_movie(4) != 1:  # L1.S, the FromSoftware logo
			await _attract()
	if shell:
		shell.overlay_arg2 = choice
	state = CHOSEN
	await title_confirm_fade(choice)
	if choice == 0:                   # 0x800120e0: half a second, then M3.S, the opening story
		for i in 30:
			await _wait(1)
		await play_movie(2)
	if shell:
		shell.next_exe = shell.GAME
		shell.overlay_arg = 0
	state = LOADING
	for i in 2:                       # 0x800121f8: the Program Loading card into both buffers
		frame_begin()
		for p in CARD_PRIMS:
			drawn.append(p)
		await frame_end()
	_main_volume(0)                   # 0x8001237c
	await _returned()


# The attract's two movies, one a round (0x80011f08).
# @orig open:0x80011f08 open_main+0xf4  status:verified -- M0.S and M1.S by turns, through open_main whole (tools/title.py main_runs)
func _attract() -> void:
	if seen == 0:
		await play_movie(0)           # M0.S
		seen = 1
	else:
		await play_movie(1)           # M1.S
		seen = 0


# open_main's return: the shell reads GAME.EXE off the disc with the loading
# card on the screen, and starts it.
# @port engine -- the disc's own time over the card, then the shell
func _returned() -> void:
	await _wait(CARD_STANDS)
	if shell:
		shell.overlay_returned()


# play_movie (0x800136d8): the CD's volume brought up over 16 blanks, the movie
# frame by frame with the pad looked at after each -- START answers 1 and ends
# the whole chain, a face button 2 and this movie only; the buttons held, not
# new presses -- and when it was cut short, or is M0.S, the volume brought down
# over 63 blanks, the picture standing; else 0 at once. The stream stopped, the
# pad let go, and three blanks for the two screens put back, blank.
# @orig open:0x800136d8 play_movie  status:verified -- the volumes, the frames, the pad and the answer, through open_main whole (tools/title.py main_runs, 125 movies of two to nine frames); a movie's frames are Godot's VideoStreamPlayer, whose end is the movie's, where the game counts the stream's own and its rounds against a table (0x80011014)
func play_movie(idx: int) -> int:
	_movie_named(idx)
	_main_volume(0x7F)                # 0x80013814
	on_screen = []
	for v in 0x7F:                    # 0x80013820
		_cd_volume(v)
		if v & 7 == 0:
			await _wait(1)
	_movie_starts(idx)
	var answer := 0
	var ended := false
	while true:                       # 0x800138f0
		movie_at += 1
		ended = _movie_ended()
		await _wait(2)
		if KFPad.now & KFPad.START:
			answer = 1
			break
		if KFPad.now & (KFPad.TRIANGLE | KFPad.SQUARE | KFPad.CIRCLE | KFPad.CROSS):
			answer = 2
			break
		if ended:
			break
	if not ended or idx == 0:         # 0x800139f0
		_movie_stands()
		for v in range(0x7F, 0, -1):
			_cd_volume(v)
			if v & 1 == 0:
				await _wait(1)
	else:
		_cd_volume(0)
	_cd_pause()
	while KFPad.now != 0:             # 0x80013a4c
		await _wait(1)
	for i in 3:
		await _wait(1)
	_movie_gone()
	return answer


# @port helper -- what the readout and the drawing know of a movie before it is on
func _movie_named(idx: int) -> void:
	movie = idx
	movie_at = 0
	state = MOVIE


# @port engine -- the movie's stream begun, its picture in movie_rect's place
func _movie_starts(idx: int) -> void:
	var r := movie_rect(idx)          # 0x80013854: sub_80013b6c(idx)
	video.position = Vector2(0, int(r[0]))
	video.size = Vector2(640, int(r[1]))
	var p := "res://opening/movie%d.ogv" % idx
	playing = ResourceLoader.exists(p)
	if playing:
		video.stream = load(p)
		video.visible = true
		video.play()


# @port engine -- whether the frame just gone round was the movie's last
func _movie_ended() -> bool:
	if playing:
		return movie_at > 4 and not video.is_playing()
	return movie_at >= STILL_FRAMES


# @port engine -- the picture kept as it stands, the sound going on under it
func _movie_stands() -> void:
	var t := video.get_video_texture() if playing else null
	var img := t.get_image() if t else null
	if img != null and not img.is_empty():
		frozen = ImageTexture.create_from_image(img)
	video.visible = false


# @port engine -- the movie off the screen
func _movie_gone() -> void:
	video.visible = false
	playing = false
	movie_at = 0
	frozen = null


# sub_80013b6c(idx), which play_movie calls before the stream: what the
# decoder works by, 0x30 bytes at 0x800a40a0 -- the two run-length buffers
# and which is next, the pixel buffer; the picture's rectangle on each of the
# two 240-line screens and which is next; the slice of 16 columns, and the
# flag a whole picture sets. Movie 0 (M0.S, 320 by 176) is letterboxed, 176
# lines from y 32 (the second's from 272), any other the whole 240.
# @orig open:0x80013b6c sub_80013b6c  status:verified -- every byte it writes and none besides, OPEN.EXE's own over every index and past them (tools/title.py movie_rect_check; the self-test this to it); of it the port's player asks the first rectangle (movie_rect)
static func movie_env(i: int, was: PackedByteArray) -> PackedByteArray:
	var m := was.duplicate()
	for w in [[0x00, 0x800404A0], [0x04, 0x800684A0], [0x08, 0], [0x0C, 0x800904A0], [0x20, 0], [0x2C, 0]]:
		m.encode_u32(int(w[0]), int(w[1]))
	var y := 0 if i != 0 else 0x20
	var h := 0xF0 if i != 0 else 0xB0
	var at := 0x10
	for v in [0, y, 0x140, h, 0, 0xF0 + y, 0x140, h]:      # x, y, w, h of the first screen's, and of the second's
		m.encode_u16(at, v)
		at += 2
	at = 0x24
	for v in [0, y, 0x10, h]:           # the slice
		m.encode_u16(at, v)
		at += 2
	return m


# @port helper -- the first screen's picture out of movie_env: [y, height]
static func movie_rect(i: int) -> Array:
	var blank := PackedByteArray()
	blank.resize(0x30)
	var m := movie_env(i, blank)
	return [m.decode_u16(0x12), m.decode_u16(0x16)]


# SsSetSerialVol (0x8002607c): the CD's volume, the movie's sound or the
# title's music, whichever is on the disc's one head.
# @port engine -- the two players' volumes, v of 0x7f
func _cd_volume(v: int) -> void:
	var db := linear_to_db(maxf(float(v) / 0x7F, 0.0001))
	video.volume_db = db
	music.volume_db = db


# @port engine -- CdControl(9), the disc's pause: both players stopped
func _cd_pause() -> void:
	video.stop()
	music.stop()


# @orig open:0x8001273c play_title_music  status:transcribed -- the CD's volume 0x7f, and the stream begun
func play_title_music() -> void:
	# 0x8001273c: CdSearchFile on \OP\M2.S;1 and a seek to it. The file's
	# video track is 16x16 filler; the music is its XA audio.
	_cd_volume(0x7F)
	if music.stream:
		music.play()


# @port helper -- the saves on the card (card_probe, card_list_saves; KFCard)
func _saves() -> int:
	return KFCard.saves().size()


# @port helper -- a sound of title_menu's, [program, tone, note, left, right], off the menu's bank
func _sound(s: Array) -> void:
	play_sound(snd_lib, snd_spu, snd_vab, int(s[0]), int(s[1]), int(s[2]), int(s[3]), int(s[4]))


# title_confirm_fade (0x800123cc) on the screen: confirm_plan's 48 frames, the
# CD's volume after each, then 0 and the disc's pause.
# @orig open:0x800123cc title_confirm_fade  status:verified -- its frames as they are drawn, the volumes and the pause, through open_main whole (tools/title.py main_runs)
func title_confirm_fade(pick: int) -> void:
	for row in confirm_plan(pick):
		frame_begin()
		fade = int(row[0])
		_layer_a(1)
		_layer_b(1)
		_layer_c(int(row[1]))
		await frame_end()
		if int(row[2]) >= 0:
			_cd_volume(int(row[2]))
	_cd_volume(0)
	_cd_pause()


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
# @orig open:0x8001333c sub_8001333c  status:verified -- the colour less the fade, every primitive of 200 runs of title_layer_c, 200 of the other two and of open_main whole (tools/title.py); the AddPrim is Godot's drawing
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


# @port engine -- the movie's own picture, or the primitives of the last frame: the opaque ones here, the added ones on `lit`
func _draw() -> void:
	draw_rect(Rect2(0, 0, 640, 240), Color.BLACK)
	if state == MOVIE:
		_draw_movie()
	for p in on_screen:
		if int(p[10]) == 0:
			_prim(self, p)
	hud.text = _caption()


# @port engine -- the picture a movie was cut short on, or one decoded frame in place of a movie that has not been converted
func _draw_movie() -> void:
	var r := movie_rect(movie)
	if frozen != null:
		draw_texture_rect(frozen, Rect2(0, int(r[0]), 640, int(r[1])), false)
	elif not playing and movie_at > 0:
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


# A primitive's picture by its CLUT: each of OP.D's TIMs has its own.
# @port helper -- the texture a CLUT stands for
func _picture(clut: int) -> Texture2D:
	match clut:
		0x7800: return art
		0x7840: return kings
		0x7880: return field
		0x323C: return loading
		0x327C: return loading_strip if loading_strip else loading
	return text


# A primitive on the screen: its corner's UVs are the picture's own, but KING'S
# and FIELD II are a picture each here, and the loading card's screen is 320
# wide where this one is 640. The colour is the texture's at 0x80.
# @port engine -- one POLY_FT4 as a rectangle of Godot's
func _prim(on: CanvasItem, p: Array) -> void:
	var clut := int(p[9])
	var t := _picture(clut)
	if t == null:
		return
	var wide := 2 if clut in [0x323C, 0x327C] else 1
	var to := Rect2(int(p[1]) * wide, int(p[2]), (int(p[3]) - int(p[1])) * wide, int(p[4]) - int(p[2]))
	var k := float(int(p[0])) / TOP
	if clut in [0x7800, 0x7840, 0x7880]:
		on.draw_texture_rect(t, to, false, Color(k, k, k))
	else:
		on.draw_texture_rect_region(t, to, Rect2(int(p[5]), int(p[6]),
			int(p[7]) - int(p[5]), int(p[8]) - int(p[6])), Color(k, k, k))


# @port engine -- the added primitives (GetTPage's abr 1), on the node `lit`
func _draw_added() -> void:
	for p in on_screen:
		if int(p[10]) == 1:
			_prim(lit, p)


# @port check -- the readout line
func _caption() -> String:
	match state:
		MOVIE:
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
				% [TIMEOUT - clock, TIMEOUT]
		CHOSEN:
			return "chosen: %s" % ("NEW" if choice == 0 else "CONTINUE")
		LOADING:
			return "next_exe = 1: the shell loads GAME.EXE"
	return ""
