extends Node2D
# GAME.EXE's first screen: game_main's block of initialisation, then
# read_overlay_arg2 (0x8001fa60), which it calls once, straight after it, to
# learn what OPEN.EXE's title menu chose -- and then game_main's branch on the
# answer.
#
# read_overlay_arg2 is a screen of the menus' over what is on the display (the
# "Data Loading" card, which load_data_screen put up in the block): "checking
# memory card", the card's state, then on CONTINUE (overlay_arg2 1) the list
# of saves -- menu_load's list under page 3's line 6, its boxes with no title.
# menu.gd draws and runs it as it draws LOAD (KFMenu.open_title); this node
# puts the menu up with no world under it and takes the answer: a slot, or
# -1 for a new game. NEW answers -1 after the card's checks; so does backing
# out of the list -- a new game after all, with its scene. A slot the card
# would not give answers the slot all the same, and the game goes on as
# though it had come in.
#
# @exe game

const LOOT := preload("res://loot.gd")
const EFFECTS := preload("res://effects.gd")
const ACTORS := preload("res://actors.gd")
const PROPS := preload("res://props.gd")
const COMPASS := preload("res://compass.gd")
const SCROLL := preload("res://scroll.gd")
const SKY := preload("res://sky.gd")

# The new game's scene still to play: game_main's branch sets it when
# read_overlay_arg2 answers -1 ($s1 1, which story flag 9 waits on too), and
# the first world's cutscene.gd takes it. True as the port starts, for a
# world opened on its own.
static var opening_due := true
const CARD := "res://opening/loading.png"       # LOAD.MSG under its first CLUT
const STRIP := "res://opening/loading_c1.png"   # and under its second, the words'
# load_data_screen's two quads on its 320 x 240: [x0, y0, x1, y1, u, v, w, h,
# the CLUT, the colour], as it hands them to sub_8003c868
const CARD_QUADS := [[0x64, 0x1E, 0xDC, 0x96, 0, 0, 0x78, 0x78, 0x723C, 0x58],
	[0x60, 0xA0, 0xE0, 0xB8, 0, 0x78, 0x80, 0x18, 0x727C, 0x58]]
static var card_pages := {}        # the two pictures, once read

var shell: Node
var menu: KFMenu
var stands := 0.0                  # the blanks the card stands for the game's reads yet
var card_in := 0.0                 # and of those the ones it is up for: LOAD.MSG is read before them


# @port engine -- game_main's order: its block, then the title's screen put up, the menu's node over the "Data Loading" card, read_overlay_arg2's screen in it
func _ready() -> void:
	_init_game()                      # the block comes first: the title's own list goes by a new game's options
	if shell == null:
		_enter(-1, {})
		return
	menu = KFMenu.new()
	menu.anchor_right = 1.0
	menu.anchor_bottom = 1.0
	menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# beside the screen, not in it: the menu scales itself to the window --
	# deferred, the screen's parent being busy while this comes up
	shell.screen.get_parent().add_child.call_deferred(menu)
	if KFDisc.timed and not KFGame.enhanced:
		card_in = float(KFDisc.begins(false)) / KFDisc.A_BLANK
		stands = card_in + float(KFDisc.begins(true)) / KFDisc.A_BLANK
		KFCrossing._ahead(KFGame.scene_of(KFGame.current_level()))      # a new game's world, read under it
	else:
		_open.call_deferred()
	queue_redraw()


# @port engine -- the menu's node up: read_overlay_arg2's screen opened in it
func _open() -> void:
	if KFMenu.data.is_empty():
		KFInfo.note("loadscreen: no ui.json, a new game")
		_enter(-1, {})
		return
	menu.open_title(int(shell.overlay_arg2), _enter)


# init_level_state's reads take six seconds, the card standing, before
# read_overlay_arg2 is asked (KFDisc.begins); with F4 on nothing is waited for
# (IMPROVEMENTS.md 6). Until 2026-12-30 its box came at once.
# @port engine -- the pad read once a rendered frame, for the menu's latch, and the time of the reads before it
func _process(dt: float) -> void:
	KFPad.poll()
	if stands <= 0.0:
		return
	var up := stands <= card_in
	stands = 0.0 if KFGame.enhanced else stands - 60.0 * dt
	if up != (stands <= card_in):
		queue_redraw()
	if stands <= 0.0:
		_open()


# game_main's block of initialisation, of what the port keeps: the level
# block zeroed and init_level_state's level 0; the flags, the levels'
# records, the walked and seen cells and the minutes zeroed (block_zero);
# the sound brought up again (sub_8001509c) and pair 0 into slot 0
# (init_level_state); the conversations' state reset (reset_story_flags) and
# build_seq_index; sub_8002b64c's new character and options; and what
# GAME.EXE brings off the disc again with every start -- the lists' cursors,
# shop 0's stock and the guide's table, which only a save changes.
# @orig game:0x80014bd4 game_main  status:verified -- the game's own run whole from its entry to its loop over a game left, a new one, a save and a slot that does not read: tools/worldframe.py --only start, 16 523 of 16 523 frames after it (framecheck.gd; of 24 mutants of the way in 14 are caught, the other ten change what the game left had not moved: the minutes, the lists' cursors, shop 0, the light table); its stretches each under a marker of their own: this block (+0x50), the branch and the way in (+0x1e0, _enter), the music either side of the new game's scene and the scene (+0x208, +0x278, cutscene.gd), the loop (+0x350, player.gd _tick's order), its end and the arms (+0x3dc, +0x420, game.gd leave; +0x460, menu.gd _quit); the CD, the pad, the card's events and the buffers freed are the engine's
# @orig game:0x80017664 init_level_state  status:verified -- as game_main, the bank's load stood in; the level block, the two pairs of calls (pair 0's bank, the options) and its tables off FDAT.T's entry 97: the light table and the object type rows, which the port keeps in the game's layout, byte for byte as the game's own run leaves them (tools/routines.py game_start_cases, the self-test); the weapons', the armour's, the levels', the spells', the conversations' and the sounds' as the build writes them to files, each with its own check; the archives, the resident textures (entry 96) and the resident models are Godot's
# @orig game:0x80014c24 game_main+0x50  status:verified -- as game_main; whole: the block_zeros, init_level_state's level and pair 0, sub_8001509c's sound, reset_story_flags and build_seq_index, sub_8004485c's object clear, sub_8002b64c's options and new character, as the port keeps them; the rest of the block (the timers, the CD, the actors' and effects' tables, the archives) is the engine's or set up by the world's nodes
func _init_game() -> void:
	# block_zero(0x8018fad4, 0x1a) and init_level_state's level 0 -- in the
	# port -1 and no block, as it starts: the project's own level, which is
	# 0 for the game as built (KFGame.current_level)
	KFGame.level = -1
	KFGame.block = []
	var au := KFAudio.get_audio()
	au.fade_vol = 0                       # 0x8018faf0, in the level block too
	KFModels.start()                      # the models' heap, sub_8001937c (0x80014e44)
	au.sound_init()                       # block_zero(0x801b09fc, 0x6ba) and sub_8001509c (0x80014d20)
	au.blanks = 0                         # and timers_init's three counters (0x8001a438), which the zones' clocks and the minutes go by
	KFGame.frame_vblanks = 0
	KFGame.blank_counter = 0
	au.load_pair(0, 0)                    # init_level_state's pair 0 into slot 0 (0x800177a4)
	KFLevelState.clear()                  # block_zero(0x801ba984, 0x1451): the flags and the records
	KFTalk.flags = []
	KFTalk.states = {}
	KFMap.clear()                         # block_zero of the walked and seen cells
	KFSeq.reset()                         # build_seq_index (0x80014d70)
	KFGame.minutes = 0                    # the player block's block_zero (0x80014c4c)
	KFGame.cursors = PackedByteArray([0, 0, 0, 0])   # gp+0x18..0x1b as GAME.EXE comes off the disc
	KFGame.sell_cursor = 0                           # and gp+0x89
	KFGame.music_kept = 0                 # gp+0x170 likewise
	LOOT.key_end[1] = -0x500              # gp+0x10e, where a key rests on its pedestal
	KFGame.shop0 = PackedByteArray()      # the disc's, when the menu next wants it
	KFGame.guide_require = PackedByteArray()
	KFObjTable.bytes.fill(0)              # among block_zero(0x8018fb3c, 0, 0x221a)
	KFObjTable.objects_clear()            # sub_8004485c: object_table's 396 slots and the drop counters
	LOOT.clear_drop_counts()
	EFFECTS.crossed = {}                  # sub_8005bbf4: every effect's slot free
	KFActorTable.bytes = PackedByteArray()   # actor_table_clear, with the next level's coming in
	ACTORS.frame = 0                      # and what sub_80035394 and the executable begin at 0:
	PROPS.clock = 0                       # the creatures' frames, the props' clock, the compass's ball
	COMPASS.yaw = 0
	COMPASS.vel = 0
	SKY.on = true                         # sub_80035394's two bytes (0x80035604)
	SKY.view_byte = 13
	SKY.kept = -1
	KFTicks.flicker = 1                   # 0x8009c21c, level 0's flicker, as GAME.EXE comes off the disc
	SCROLL.frames = 0                     # texture_scroll_add's record, game_main's (0x80014e30)
	KFGame.new_options()                  # sub_8002b64c, init_level_state's last call
	KFLightTable.fresh()                  # init_level_state's copy of light_table_source (0x80017864)
	KFMessages.reset()                    # sub_80035394's message ring
	# OPEN.EXE's pictures went over the last game's in VRAM: what a level
	# draws from it that its own RTIM.T leaves alone is no level's
	KFCrossing.came_through = []
	KFCrossing.vram_level = -1
	KFCrossing.vram_set = ""
	KFCard.kept = {}
	KFCard.loaded = null
	au.main_volume(0x7F)                  # SsSetMVol, the block's last call (0x80014da4)


# game_main after read_overlay_arg2: a slot means save_loaded_fixup -- over
# what save_load_slot put back, or over the state as the block left it when
# it put back nothing -- and either way enter_current_level loads the level
# in hand; -1 a new game: the same level, then story flag 9 and the opening
# scene (cutscene.gd, which takes `opening_due`).
# @orig game:0x80014db4 game_main+0x1e0  status:verified -- as game_main; whole: the branch on read_overlay_arg2's answer, enter_current_level, place_player_on_terrain and the fade back (KFCrossing's place_back and fades_back, held while the scene plays); the opening cutscene a new game plays is cutscene.gd's; the music's cue is audio.level_bank at the new world's ready; save_loaded_fixup over a state nothing was put back into is not run (the new character it would act on holds nothing it changes but the stats, which player.gd makes as a new game's)
func _enter(slot: int, f: Dictionary) -> void:
	set_process(false)
	opening_due = slot == -1
	# then place_player_on_terrain (0x80014e1c), the new game's scene, and
	# the fade back (0x80014ef4, 0x80014f10): the world as it comes in
	KFCrossing.place_back = true
	KFCrossing.begun = true
	KFCrossing.fades_back = KFCrossing.FADE_IN.duplicate(true)
	KFCrossing.clear_back = false
	if menu != null:
		menu.queue_free()
		menu = null
	if slot >= 0 and f.is_empty():
		KFInfo.note("save: slot %d gave nothing; the game goes on as loaded, the state as it came up" % slot)
		KFTalk.load_level(0)
		get_tree().change_scene_to_file(KFGame.scene_of(KFGame.current_level()))
		return
	if slot >= 0:
		KFCard.put(f)
		KFInfo.note("save: slot %d read off the card, level %d" % [slot, KFGame.level])
		var scene := "res://world%02d.tscn" % KFGame.level
		if not ResourceLoader.exists(scene):
			KFInfo.note("level %d is not built (python3 tools/level3d.py %d)" % [KFGame.level, KFGame.level])
			KFCard.loaded = null
			scene = KFGame.scene_of(KFGame.current_level())
		get_tree().change_scene_to_file(scene)
		return
	KFTalk.load_level(0)                  # a new game: story_flags + 9 set (0x80014ea4)
	KFTalk.flags[9] = 1
	get_tree().change_scene_to_packed(KFCrossing.brought(KFGame.scene_of(KFGame.current_level())))


# @port engine -- what read_overlay_arg2's screen stands over: the "Data Loading" card load_data_screen put up, or black
func _draw() -> void:
	draw_rect(Rect2(0, 0, 640, 240), Color.BLACK)
	if stands <= card_in:
		draw_card(self, Vector2(640, 240))


# load_data_screen's two quads (0x8003cacc, 0x8003cb18), each sub_8003c868's
# POLY_FT4 off LOAD.MSG at VRAM (960, 256), opaque, coloured 0x58: the
# picture under the first CLUT, the words' strip under the second. The rows
# below the strip are never drawn. Until 2026-12-26 the title's list stood over
# the whole TIM stretched to the window.
# @orig game:0x8003cacc load_data_screen+0xf0  status:verified -- the two quads' corners, UVs, CLUTs and colour as the game's own hands them to sub_8003c868 (tools/cardq.py data_card, the self-test), whose drawing is the engine's (data/engine.json)
static func draw_card(on: CanvasItem, size: Vector2) -> void:
	var k := size / Vector2(320, 240)
	for q in CARD_QUADS:
		var path := STRIP if int(q[8]) == 0x727C and ResourceLoader.exists(STRIP) else CARD
		if not card_pages.has(path):       # kept: a canvas does not hold what it draws
			card_pages[path] = load(path) if ResourceLoader.exists(path) else null
		if card_pages[path] == null:
			continue
		var f := float(int(q[9])) / 0x80
		on.draw_texture_rect_region(card_pages[path], Rect2(Vector2(q[0], q[1]) * k, Vector2(q[2] - q[0], q[3] - q[1]) * k),
			Rect2(q[4], q[5], q[6], q[7]), Color(f, f, f))
