class_name KFCrossing
extends Node
# Walking from one level into the next: object_interpreter's arm for opcode
# 0xe0 (0x8004a7f8), object_trigger (0x80017c78) and the shift level_load
# makes (world_shift, 0x80017aa4). tools/crossing.py is the same reading in
# Python, held to the two crossings bp16 recorded.
#
# A crossing object names a rectangle of cells; while the player's cell is in
# it -- and their height within the object's -- the arm asks object_trigger
# for the object's level block. Nothing starts while a change is under way,
# nor when the block is the one in hand (0xff bytes in it meaning "as it is").
# Otherwise the change starts, and once level_load has the new grid the world
# shifts by the object's cells -- target minus own, which
# load_object_placement read off the placement record (+0x40..+0x42)
# -- so the player walks on where the new level puts the same ground.
#
# The game reads the disc for eight frames between the trigger and the shift;
# for six to nine more the old level's creatures go on, moved with the player,
# over the new one's ground, whose tiles are still drawn by the old one's models;
# then the new level stands up; and twelve frames after, or a hundred when the
# music is another, it is the one in hand. The port's old world goes on through all of
# that as the game's does (level_load, _acted), while the other level's is
# loaded on another thread; as it stands up that takes its place, the player
# put down where they are with what they had (player.gd, arrive), and ends the
# frame.
#
# @exe game

const NO_LEVEL := 0xFF
const TICK_HZ := 15.0
const HOLD := preload("res://hold.gd")

const STANDS := 3                    # level_load's phase that stands the new level up

var player: Node
var trig: Array = []
var asked := {}                     # the change object_trigger began this frame, {trigger, change}
var refused := {}                   # level -> true: not built, said once
# warp_to's fades while they run (fade_frames): the screen's bytes still to
# show, one a frame at 15 a second with the world held, then what follows --
# "jump" (the plan carried out), "clear" (screen_fade(0xff)), "leave" (the
# shell) or "none"; "" while nothing runs
var fades: Array = []
var fade_then := ""
var fade_plan := {}
var pace := HOLD.new()               # the fades' time
var fade_black := false              # the last frame of a fade was black through
# what a warp to another level leaves for the next scene's crossing to run:
# the fades back and whether the screen is cleared after them
static var fades_back: Array = []
static var clear_back := false
# and the scene it plays first, -1 for none: level_overlay_tick's scene 7
# after its warp on to level 24 (KFTicks.finale), then fade_frames(1, 0, 0, 0)
static var scene_back := -1
# The fade back a level comes in with when nothing walked into it --
# game_main's after enter_current_level, level_enter_anew's after its load:
# one frame black, then 33 back to clear
const FADE_IN := [[0x82, 0x1000, 0x1000, 0], [0x82, 0x1000, 0, -0x80]]
# and what comes first: the player put on the ground (place_player_on_terrain,
# both of them) and sub_80030e14's frame (level_enter_anew's)
static var place_back := false
static var begun := false             # the game has just been begun on the title: enter_current_level runs entry 5 again (loot.gd _come_in)
static var status_back := false
# What VRAM holds under a level's own RTIM.T where it loads nothing: the
# levels the player came through, the last first (none, and the title's
# pictures show), and the texture set a
# crossing of the level's own loaded alone since ('' for none) -- level 12's
# 40 and 41. Levels 4, 9, 11, 12 and 26 draw from it (retexNN.json,
# tools/level3d.py retextures); `vram_level` the level these are of,
# `retex` the level's document, {} for the rest.
static var came_through := []
# The level block as the crossing that brought the level asked it, its 0xff
# kept -- byte 3 or 4 0xff leaves the bank or the music -- for _ready to hand
# KFAudio; [] none (a level entered anew, a warp: the block's own).
static var block_asked := []
# The same asked for only once the fades back are over -- level_enter_anew's
# and warp_to's last call -- and, in the world it is for, what waits for them.
static var bank_late := false
var bank_due := []
static var vram_level := -1
static var vram_set := ""
static var retex := {}
# a scene's movie while it plays (str_play), the world held, and what follows
var movie: VideoStreamPlayer
var movie_layer: CanvasLayer
var movie_then := ""


# @port data -- crossNN.json: this level's crossing objects, for its own block (tools/crossing.py export)
func _ready() -> void:
	player = get_node_or_null("../Player")
	if player == null:
		return
	var lv: int = player._level()
	var path := "res://cross%02d.json" % lv
	if FileAccess.file_exists(path):
		var d = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(d) == TYPE_ARRAY:
			trig = d
	KFAudio.get_audio().acts = _acted
	var enters: KFLevelLoad = null
	KFDisc.stands = 0                          # what the player coming in took up was waited for before its level (player.gd _dying, menu.gd _answer)
	var goes := on_its_way()                   # the change that brought it goes on, the block in hand the last level's till its end
	if goes == null and (KFGame.block.is_empty() or int(KFGame.block[1]) != lv):
		KFGame.block = own_block(lv, trig)
	code = OWN
	if goes != null:
		pass
	elif bank_late:
		bank_due = block_asked
	elif not block_asked.is_empty():
		KFAudio.get_audio().level_bank(KFGame.block, block_asked)
	else:                                      # as a game begins: all five loaded
		enters = KFLevelLoad.new()
		enters.hand = KFLevelLoad.block_of(KFGame.block)
		if not place_back or not KFDisc.timed or KFGame.enhanced:
			enters.enter()
			KFAudio.get_audio().level_bank(enters.hand)
			KFAudio.get_audio().level_wait()   # enter_current_level waits the whole change out
			enters = null
	bank_late = false
	block_asked = []
	_vram_in(lv)
	if goes == null:
		KFGame.level_change_busy = 0           # one under way as the last world went is over
	# the loaded grid has no marks: place_player_on_terrain lays the player's, and level_load where the
	# world was shifted, and player_controller takes one off as it begins and lays one as it ends
	if leaving:
		var n := (1 if place_back or goes != null and goes.shifted != 0 else 0) - (0 if player.held_at in [0, 3, 4, 5] else 1)
		if n != 0:
			player.coll.lay(player.gx, player.gz, KFCollision.PLAYER_MARK + 0x800, n)
	if place_back:
		place_back = false
		player.place_on_terrain()               # 0x800292e4, game_main's 0x80014e1c
	if status_back:
		status_back = false
		KFGame.render_flags_reset()             # 0x800292f4
		player._status()                        # sub_80030e14, 0x80029304
	if scene_back >= 0:
		var n := scene_back
		scene_back = -1
		fades_back = [[1, 0, 0, 0]]
		clear_back = false
		_movie(n, "back")
		scene_held = true
		leaving = false
		return
	if not fades_back.is_empty() or clear_back:
		_fade(fades_back, "clear" if clear_back else "")
		fades_back = []
		clear_back = false
		scene_held = true
	elif leaving:
		KFGame.modal = false
	leaving = false
	if enters != null:
		_enters(enters)


# enter_current_level's wait, as a game begins on the title: the level is up here,
# and what the game draws of it waits for its reads, "Data Loading" or the box of the
# save's own standing meanwhile; then the new game's scene and the fade back.
# @port engine -- the level's whole change read with the picture standing
func _enters(c: KFLevelLoad) -> void:
	c.entering()
	_waits_for(c, 0, -1, func():
		KFGame.modal = true
		pace.rest())


# A level coming in: its retexNN.json, and what VRAM holds under its own
# RTIM.T -- kept when it is the level in hand again (a death, a load from
# the pause menu: RTIM.T[lv] again, which touches none of it), else what the
# level the player came from left, no set loaded over it. scroll.gd, whose
# node comes after this one, draws each material with what this says.
# @port engine -- the VRAM a level's RTIM.T is laid over, as the set of textures it makes
func _vram_in(lv: int) -> void:
	retex = {}
	var path := "res://retex%02d.json" % lv
	if FileAccess.file_exists(path):
		var d = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(d) == TYPE_DICTIONARY:
			retex = d
	if vram_level != lv:
		vram_level = lv
		vram_set = ""


# The picture a texture of the level's own (`name`, its file) is for what VRAM
# holds, "" for its own.
# A level that wrote nothing there has none, and the one before it shows.
# @port helper -- retexNN.json's set for (came_through, vram_set)
static func texture_set(name: String) -> String:
	if retex.is_empty() or not (retex["textures"] as Dictionary).has(name):
		return ""
	var sets: Dictionary = retex["textures"][name]
	for lv in came_through:
		var k := "%d,%s" % [lv, vram_set]
		if sets.has(k):
			return str(sets[k])
	return str(sets.get("-1,%s" % vram_set, ""))


# `lv` left: what its RTIM.T put in VRAM is the newest there.
# @port helper -- came_through, `lv` first
static func gone_through(lv: int) -> void:
	came_through.erase(lv)
	came_through.push_front(lv)


# The block a level is in hand as: what its own crossings that keep it ask
# for -- level 0's [0, 0, 0, 0, 0], level 4's [4, 4, 4, 13, 15], as the
# snapshots hold them at 0x8018fad8 -- or the level in all five.
# @port helper -- a level's own block, off its crossings
static func own_block(lv: int, ts: Array) -> Array:
	for t in ts:
		var b: Array = (t["block"] as Array).map(func(v): return int(v))      # the file's numbers are floats, which 0xff is not `in`
		if b[1] == lv and not (NO_LEVEL in b):
			return b
	return [lv, lv, lv, lv, lv]


var stood_up := ""                     # the scene of a level that has just been stood up, once the frame is held


# The movies and the fades played; and the change object_trigger was asked for
# made at once, where level_load leaves it here (_begun).
# @port engine -- what holds the world, and a crossing with no disc to wait for
func _process(dt: float) -> void:
	if not rounds.is_empty():
		_round()
	if stood_up != "":
		if bared:
			_keep_picture()
		_go(stood_up)
		stood_up = ""
		return
	if not rounds.is_empty():
		return
	if not anew_due.is_empty():
		var b := anew_due
		anew_due = []
		_anew(b)
		return
	if movie != null:
		_movie_tick()
		return
	if not fades.is_empty() or fade_then != "":
		# game_main's fade back follows the new game's scene: held while it plays
		if get_node_or_null("../Cutscene") == null:
			_fading(dt)
		return
	_sound_due()
	if player == null or asked.is_empty() or KFGame.modal or KFGame.follow:
		return
	var c: KFLevelLoad = asked["change"]
	if KFDisc.timed and (int(c.pending[0]) == KFLevelLoad.KEEP or ResourceLoader.exists(_scene_of(c))):
		return                                 # level_load's, as the frame comes by it
	var hit := asked
	asked = {}
	_cross(hit)


# Opcode 0xe0's arm for the crossing in slot k (interpret.gd calls it as the
# walk comes to it): the player in its cells and within its height,
# object_trigger (KFLevelLoad.trigger) with the record's block and shift; a
# change it begins is kept for _process.
# @orig game:0x8004a7f8 object_interpreter+0x37e8  status:verified -- opcode 0xe0's arm, through object_trigger_args; tools/crossing.py fires on the two frames bp16 crossed on and nowhere else; the block's test is KFLevelLoad.trigger's, held to the game's own; and walked through, the level after with it: tools/worldframe.py --only through (framecheck.gd)
func arm(k: int) -> void:
	if not asked.is_empty() or player == null:
		return
	if not KFObjects.player_in_rect(player.gx, player.gz, KFObjTable.s32(k, 0x14) >> 11, KFObjTable.s32(k, 0x1C) >> 11,
			KFObjTable.u8(k, 0x38), KFObjTable.u8(k, 0x39), player.gy, KFObjTable.s32(k, 0x18)):
		return
	var block := range(5).map(func(i): return KFObjTable.u8(k, 0x3A + i))
	var by := range(3).map(func(i): return KFObjTable.u8(k, 0x40 + i))
	var under: KFLevelLoad = KFAudio.get_audio().changing if KFDisc.timed else null
	if under != null and int(block[4]) != KFLevelLoad.MUSIC_ONLY:
		_over(under, k, block, by)
		return
	var c := change(block, by)
	if c.busy != 0:
		_begins(c, k, block, by)
	elif not c.calls.is_empty():               # its byte 4 0xc8: the music again, no change
		KFAudio.get_audio().music_start()


# @port helper -- what of object_trigger is the world's, for the change `c` the crossing in slot k has begun; the rest of the change is level_load's
func _begins(c: KFLevelLoad, k: int, block: Array, by: Array) -> void:
	_visited(c)
	KFGame.level_change_busy = 1               # and what the rest of the frame asks: no cell walked, no sound of some objects'
	KFGame.level_change_phase = 0
	var lt := get_node_or_null("../Loot")
	if lt != null and ["map_mark_seen"] in c.calls:
		lt.level_left()
	elif lt != null and int(c.pending[0]) != KFLevelLoad.KEEP:
		lt.level_kept()
	var shift = null if by[0] == KFLevelLoad.NO_SHIFT else by.map(func(v): return v - 0x100 if v & 0x80 else v)
	asked = {"trigger": {"slot": k, "block": block, "shift": shift}, "change": c}


# object_trigger with a change already under way: nothing asked, or that one
# waited for (_rounds) -- its read, or all the rest of it -- and dropped where
# it stands for this one. The block in hand is then the level's before still, so
# a level left again while its music is on its way is not written: whatever was
# done on it in those seconds is not done.
# @port engine -- KFLevelLoad's asks, waits and begins over the machine under way, the frame held in the crossing's arm meanwhile
func _over(c: KFLevelLoad, k: int, block: Array, by: Array) -> void:
	var a := c.asks(block)
	if a.is_empty():
		return
	var goes := func():
		c.calls = []
		c.highest = int(KFTalk.flags[0]) if not KFTalk.flags.is_empty() else 0
		c.begins(a, by)
		_begins(c, k, block, by)
	if c.waits_on(a):
		_round_and_round(0, bool(a["whole"]), func(): return not c.waits_on(a), goes)
	else:
		goes.call()


# level_load's place in game_main's loop, after the level's code and before the
# scene's step (player.gd _tick): a step of the change under way
# (audio.gd change_step, KFLevelLoad.step), what it does of the world's _acted's.
# A change the walk has asked for this frame takes its first here. The next
# world's scene is read on another thread meanwhile, and phase 3 waits for it
# where the machine is slower than the drive.
#
# The checks that count frames (disc.gd timed) have no disc: a change begins
# here, its objects without their class, and _process carries out the rest of
# it at once, as it does of one that is to a level not built.
# @orig game:0x800183dc level_load+0x84  status:verified -- phase 0: tools/worldframe.py --only through, 5473 of 5473 frames of the game's own over the levels with a way out, twenty crossings among them with the seven frames after each; and tools/recorded.py --port over the crossings recorded. The read's time is disc.gd's
func level_load() -> void:
	var au := KFAudio.get_audio()
	au.disc.on_to(KFDisc.into)
	if not KFGame.follow and not asked.is_empty() and not asked.has("in"):
		_begun()
	var c := on_its_way()
	if c == null or c.phase != STANDS or _read_ahead(_scene_of(c)):
		au.change_step()


# @port engine -- the change asked for handed to level_load's machine, or, with no disc, begun and left to _process
func _begun() -> void:
	var c: KFLevelLoad = asked["change"]
	var names := int(c.pending[0]) != KFLevelLoad.KEEP
	if names and not ResourceLoader.exists(_scene_of(c)):
		return
	if KFDisc.timed:
		KFAudio.get_audio().changing = c
		asked = {}
	elif names:
		KFGame.level_change_phase = KFLevelLoad.READING
		KFObjTable.frozen()
		asked["in"] = true


# The change under way that leads to another level, from its trigger to its end.
# @port helper -- level_load's machine while its pending block names a level, or null
static func on_its_way() -> KFLevelLoad:
	var c: KFLevelLoad = KFAudio.get_audio().changing
	return c if c != null and int(c.pending[0]) != KFLevelLoad.KEEP else null


# What a change of level does to the world, call by call:
#
#   the grid asked for     no object has a class any more, and none acts
#   the grid in            the new level's ground under the old one's things,
#                          nobody marked on it, and no level's code run (its
#                          hooks the seventeen that return); the world shifted
#   the code in            the new level's code run over what stands still
#   the placement in       the new level stood up: its world takes this one's
#                          place, and ends the frame
#   the textures           those of a change of them alone, VRAM's being the
#                          drive's time (disc.gd stream)
#
# @orig game:0x80018468 level_load+0x110  status:verified -- phases 1 to 4 as the world has them, the machine, its reads and its order KFLevelLoad's: every pass of the recordings' 25 changes of level from the shift to where the next one stands, 2304 of 2304, the tables, the grid and level_load's words the game's (tools/recorded.py --live --frames 100000)
func _acted(c: KFLevelLoad, call: Array) -> void:
	var n := int(c.pending[0])
	match str(call[0]):
		"read":
			if int(call[1]) == KFLevelLoad.FDAT and int(call[2]) == 3 * n:
				KFObjTable.frozen()
				_ahead(_scene_of(c))
				_ground_ahead(n)
				var sc := get_node_or_null("../Scroll")
				if sc != null and sc.terrain != null:
					sc.terrain.ahead()
			elif int(call[1]) == KFLevelLoad.FDAT and int(call[2]) == 3 * n + 1:
				code = n
		"grid":
			code = NONE
			_grounded(n)
		"walked_zero":
			KFMap.walked.fill(0)
		"world_shift":
			_shifted(Vector3i(int(call[1]), int(call[2]), int(call[3])))
		"kinds":
			_stood(c)
		"vram_stream":
			if n == KFLevelLoad.KEEP:
				_retextured(int(call[2]))


# Whose code level_hooks points at while a change of level is under way: the
# level's in hand, nobody's from the shift on, and from the next read the new
# level's, over the old one's tables until it stands.
const OWN := -1
const NONE := -2
static var code := OWN


# @port helper -- the level whose entries the hooks are, `lv` the world's own; -1 for none
static func code_of(lv: int) -> int:
	return lv if code == OWN else maxi(code, -1)


# The grid the next level stands on, read and its fields worked out on another
# thread: {bytes, of, shapes}.
static var ground := {}
static var ground_task := -1


# @port engine -- gridNN.bin and the tiles' shapes of the level a change leads to, begun on a thread
static func _ground_ahead(lv: int) -> void:
	_ground_in()
	ground = {}
	var to := ground
	ground_task = WorkerThreadPool.add_task(func():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://coll%02d.json" % lv))
		to["shapes"] = d["shapes"] if typeof(d) == TYPE_DICTIONARY else {}
		to["of"] = KFCollision.fields_of(FileAccess.get_file_as_bytes("res://grid%02d.bin" % lv)))


# @port helper -- that thread through
static func _ground_in() -> void:
	if ground_task >= 0:
		WorkerThreadPool.wait_for_task_completion(ground_task)
	ground_task = -1


# level_load's phase 1: the grid copied in, and the shapes. No cell of it is
# marked, whoever stands there; what takes its mark off one afterwards leaves it
# a count short, until the level stands and they are all wiped (0x80018704).
# @port engine -- the new level's grid under the old one's things
func _grounded(lv: int) -> void:
	_ground_in()
	KFGrid.load_raw(lv)
	player.coll.take(ground["of"], ground["shapes"])
	_uncounted()


# @port helper -- every cell's count 0, by where the player and the creatures stand now
func _uncounted() -> void:
	var stand := [[player.gx, player.gz, KFCollision.PLAYER_MARK]]
	var an := get_node_or_null("../Actors")
	for a in an.actors if an != null else []:
		if a != null and int(a["cat"]) != KFActorTable.FREE and int(a["st"]) == an.ACTIVE:
			stand.append([a["px"], a["pz"], a["radius"]])
	player.coll.counted(PackedByteArray(), stand)


# world_shift over the world as it stands: the player, the effects, the
# objects, the creatures and the props, and the nodes of those that do not go
# by their record each frame.
# @orig game:0x80017aa4 world_shift  status:verified -- whole, over the port's fields: the same 2304 passes, each change's first the shift's own; and the player's part, the effects' and the objects' each held to the game's own (shifted, effects.gd shift_slots, objtable.gd shifted)
func _shifted(by: Vector3i) -> void:
	player.gx += by.x
	player.gy += by.y
	player.gz += by.z
	var fx := get_node_or_null("../Effects")
	if fx != null:
		fx.m = fx.shift_slots(fx.m, by)
	KFObjTable.shifted(by)
	var at := Vector3(by.x, -by.y, -by.z) / 1000.0
	var objs := get_node_or_null("../Objects")
	for nd in objs.get_children() if objs != null else []:
		if nd is Node3D:
			nd.position += at
	var an := get_node_or_null("../Actors")
	for a in an.actors if an != null else []:
		if a != null and int(a["cat"]) != KFActorTable.FREE:
			a["px"] = int(a["px"]) + by.x
			a["py"] = int(a["py"]) + by.y
			a["pz"] = int(a["pz"]) + by.z
	if an != null:
		an.changes += 1
	var pr := get_node_or_null("../Props")
	if pr != null:
		pr.shifted(by)
	_uncounted()


# level_load's phase 3: the new level stood up. The frame is held where it is
# (player.gd _held) and the new level's world takes this one's place (_process),
# with what the player has, and goes on with the frame and with the change: the
# block in hand is the last level's until the end of that.
# @port engine -- the world to be changed for the next level's, as a warp and a death change it
func _stood(c: KFLevelLoad) -> void:
	KFInfo.note("crossing: level %d into level %d, block %s" % [player._level(), int(c.pending[1]), str(c.pending)])
	player.carry_over(Vector3i(player.gx, player.gy, player.gz))
	player.arrive["look"] = player.coll.look
	_effects_over(get_node_or_null("../Effects"), Vector3i.ZERO)
	KFModels.leave(int(KFGame.block[0]))
	gone_through(player._level())
	KFGame.level = int(c.pending[0])
	leaving = true
	KFGame.modal = true
	stood_up = _scene_of(c)


# sub_800305d8 opens the menu on a level that stands (0x8003069c): once
# render_frame_bare's frame has stood its four blanks, res_upload_wait and
# level_load, two blanks a turn, once at the least and round and round while a
# change is under way and no level of its is up; so one of the music alone is
# waited for to its end. That frame stands meanwhile, and under the menu too,
# which may be the next world's by then: that goes on with the frame from here.
# With F4 on nothing of it is waited for.
# @port engine -- whether the frame is held for that loop, which _process runs
func stand_first() -> bool:
	if bared:                              # it has been
		return false
	if KFDisc.timed and not asked.is_empty():
		_begun()
	var au := KFAudio.get_audio()
	if (au.changing == null or au.changing.standing != 0) and (KFGame.enhanced or not KFDisc.timed):
		return false
	bared = true
	_round_and_round(4, true, func(): return au.changing == null or au.changing.standing != 0)
	return true


static var bared := false              # the menu's frame without the panel has been drawn, and that loop run
static var picture: CanvasLayer = null # that frame, once the world it was of is gone


# `whole`, over the panel too: nothing is opened on it, as the menu is on the other.
# @port engine -- the screen as it stands over the next world, till that draws a frame of its own (player.gd _render_frame)
func _keep_picture(whole := false) -> void:
	let_go()
	var img: Image = null if DisplayServer.get_name() == "headless" else get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		return
	var on := TextureRect.new()
	on.texture = ImageTexture.create_from_image(img)
	on.set_anchors_preset(Control.PRESET_FULL_RECT)
	on.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture = CanvasLayer.new()
	picture.layer = 9 if whole else 0
	picture.add_child(on)
	get_tree().root.add_child(picture)


# @port engine -- the picture kept gone
static func let_go() -> void:
	if picture != null and is_instance_valid(picture):
		picture.queue_free()
	picture = null


# The loops the game waits for its disc in: res_upload_wait (0x80019538) -- what
# is in sent, and two VSync(0) -- and in most of them level_load, round and round.
# {"blank": how many have gone by, less those before the loop, "steps": with
# level_load, "over": whether it is, "then": what follows, in the frame yet}
var rounds := {}


# @port engine -- such a loop begun, the frame held where it stands (player.gd _held) and _process to run it
func _round_and_round(after: int, steps: bool, is_over: Callable, then := Callable()) -> void:
	rounds = {"blank": -after, "steps": steps, "over": is_over, "then": then}
	KFGame.modal = true


# @port engine -- a blank of it, or with F4 on, or no disc, all of it at once
func _round() -> void:
	var au := KFAudio.get_audio()
	var at_all := KFGame.enhanced or not KFDisc.timed
	var at := int(rounds["blank"])
	rounds["blank"] = at + 1
	if not at_all and (at < 0 or at % 2 != 0):
		return
	for i in KFDisc.WAIT if at_all else 1:
		if at_all:
			au.disc.wait()
		if at_all or at > 0:
			if rounds["steps"]:
				level_load()
			if stood_up != "" or (rounds["over"] as Callable).call():
				var then: Callable = rounds["then"]
				rounds = {}
				if stood_up == "":
					KFGame.modal = false       # the frame goes on
				if then.is_valid():
					then.call()
				return
		au.frame_look()


# @port helper -- the scene of the level a change leads to
static func _scene_of(c: KFLevelLoad) -> String:
	return "res://world%02d.tscn" % int(c.pending[1] if int(c.pending[1]) != KFLevelLoad.KEEP else c.hand[1])


# @port engine -- whether a scene asked for ahead is in; with nobody to wait for, it is waited for
static func _read_ahead(scene: String) -> bool:
	return at_once or ResourceLoader.load_threaded_get_status(scene) != ResourceLoader.THREAD_LOAD_IN_PROGRESS


static var at_once := false            # the checks': a world not in yet stands the picture still, for the frames are quicker than the thread


# @port engine -- a world's scene and its creatures' models read on other threads, for _go to find
static func _ahead(scene: String) -> void:
	if ResourceLoader.exists(scene):
		ResourceLoader.load_threaded_request(scene)
		KFAnim.load_ahead(scene.replace("world", "anim").replace(".tscn", ".json"))


# @port engine -- the scene changed, for the one read ahead if it was
func _go(scene: String) -> void:
	get_tree().change_scene_to_packed(brought(scene))


# @port helper -- a scene off the disc, the one asked for ahead if it was
static func brought(path: String) -> PackedScene:
	if ResourceLoader.load_threaded_get_status(path) in [ResourceLoader.THREAD_LOAD_IN_PROGRESS, ResourceLoader.THREAD_LOAD_LOADED]:
		return ResourceLoader.load_threaded_get(path)
	return load(path)


# object_trigger over the port's block in hand: the change it begins, busy 1,
# or one that is none, busy 0.
# @port helper -- KFLevelLoad.trigger with the port's fields
static func change(block: Array, by: Array) -> KFLevelLoad:
	var c := KFLevelLoad.new()
	c.hand = KFLevelLoad.block_of(KFGame.block)
	c.playing = KFAudio.get_audio().music_playing
	c.highest = int(KFTalk.flags[0]) if not KFTalk.flags.is_empty() else 0
	c.trigger(block, by)
	return c


# @port helper -- a crossing's shift as the record's three bytes, 0x7f for none
static func shift_bytes(shift) -> Array:
	if shift == null:
		return [KFLevelLoad.NO_SHIFT, KFLevelLoad.NO_SHIFT, KFLevelLoad.NO_SHIFT]
	return [int(shift[0]) & 0xFF, int(shift[1]) & 0xFF, int(shift[2]) & 0xFF]


# The last two bytes of a warp's block, asked for by an object_trigger of
# their own (0xff, 0xff, 0xff, b3, b4) once the level is in: the block
# level_bank is to be handed, its bytes 0xff when that comes to what is in
# hand and so changes nothing -- the music plays on.
# @port helper -- KFLevelLoad.trigger's answer for the bank and the music alone
static func sound_asked(sound: Array) -> Array:
	var c := change([KFLevelLoad.KEEP, KFLevelLoad.KEEP, KFLevelLoad.KEEP, int(sound[0]), int(sound[1])],
		shift_bytes(null))
	return c.pending if c.busy != 0 else KFLevelLoad.block_of([])


# world_shift's three, whole cells across and along and 128s of height the
# other way, when the crossing has them.
# @orig game:0x80017aa4 world_shift  status:verified -- the player's part, with level_load's arguments from crossing_shift (0x80018508..): tools/routines.py shift_cases, 300 of 300 runs of the game's own stretch from 0x800184ec over strewn places and shifts of either sign, 0x7f for none; the self-test. The effects are effects.gd shift_slots'; the new level brings its own objects and creatures, and the byte 0x8018fae9 level_load sets on a shift is not kept
static func shifted(p: Vector3i, shift) -> Vector3i:
	if shift == null:
		return p
	return Vector3i(p.x + (int(shift[0]) << 11), p.y - (int(shift[2]) << 7),
		p.z + (int(shift[1]) << 11))


# The change carried out (KFLevelLoad.run), and what level_load's calls
# bring in acted. A block that names no level -- level 12's slots 143 and
# 144, (ff, ff, 40, ff, ff) and (ff, ff, 41, ff, ff), levels 13's and 17's of
# the music alone -- reads no grid: the world stays, a texture entry
# goes into VRAM over what is there (vram_set, scroll.gd retexture), and the
# bank and the music go to audio.gd. A block whose first byte is the one in
# hand never gets here: object_trigger asks nothing of its other four, so
# level 12's slots 0 and 3 (12, 12, 12, 4, 6) leave a set 143 or 144 laid,
# and level 13's edges the music slot 103 chose. Until 2026-12-25 the port
# compared all five and put both back.
# @port engine -- a change with no disc to wait for, all of it: the other level's world loaded, the player carried over and shifted; the world kept for a block that names no level, its texture set loaded
func _cross(hit: Dictionary) -> void:
	var t: Dictionary = hit["trigger"]
	var c: KFLevelLoad = hit["change"]
	var block: Array = t["block"]
	var names := int(c.pending[0]) != KFLevelLoad.KEEP
	c.run()
	KFGame.level_change_busy = 0
	if not names:
		KFInfo.note("crossing: level %d's slot %d, block %s: the same level, kept" % [
			player._level(), int(t["slot"]), str(c.hand)])
		_visited(c)
		KFGame.block = c.hand
		_same_level(c, block)
		return
	var lv := int(c.hand[1])
	var scene := "res://world%02d.tscn" % lv
	if not ResourceLoader.exists(scene):
		if not refused.has(lv):
			refused[lv] = true
			KFInfo.note("crossing: level %d is not built (python3 tools/level3d.py %d)" % [lv, lv])
		for n in ["../Loot", "../Actors"]:      # the level goes on being played
			if get_node_or_null(n) != null:
				get_node(n).written = false
		return
	var p := shifted(Vector3i(player.gx, player.gy, player.gz), t["shift"])
	KFInfo.note("crossing: level %d's slot %d into level %d, block %s, shift %s" % [
		player._level(), int(t["slot"]), lv, str(c.hand), str(t["shift"])])
	player.carry_over(p)
	var by := p - Vector3i(player.gx, player.gy, player.gz)
	_effects_over(get_node_or_null("../Effects"), by)
	KFObjTable.shift_by = by
	_visited(c)
	if int(KFGame.block[0]) != int(c.hand[0]):
		KFModels.leave(int(KFGame.block[0]))    # level_load, as the new level stands up
	KFGame.block = c.hand
	gone_through(player._level())
	block_asked = block.duplicate()
	KFGame.level = lv
	_go(scene)


# What a change that names no level brings in: RTIM.T's entry into VRAM, one
# of the level's sets, or its own again; and the bank and the music.
# @port engine -- vram_stream's and phase 5's calls acted on the world as it stands
func _same_level(c: KFLevelLoad, block: Array) -> void:
	for call in c.calls:
		if str(call[0]) == "vram_stream":
			_retextured(int(call[2]))
	KFAudio.get_audio().level_bank(c.hand, block)


# @port engine -- RTIM.T's entry over what VRAM holds: one of the level's sets, or its own again
func _retextured(e: int) -> void:
	if retex.is_empty():
		return
	vram_set = str(e) if float(e) in retex["entries"] else ""
	KFInfo.note("crossing: RTIM.T %d into VRAM" % e)
	var sc := get_node_or_null("../Scroll")
	if sc != null and sc.has_method("retexture"):
		sc.retexture()


# level_enter_anew (0x80029188) (b0, b1, b2, b3, b4, extra): a level
# entered afresh -- after a load from the pause menu (sub_800305d8: the
# save's block, its first byte thrice) and a death (player_controller: all
# 0). The change under way waited out; the level in hand's models let go
# (sub_800290d8 -- Godot's, with the scene); the block made 0x63 throughout
# so that object_trigger(b0, b1, b2) loads its level whatever was in hand;
# its loading waited out; then place_player_on_terrain, the light's frame
# (light_table_reset, render_flags_reset, light_table_step), sub_80030e14,
# one frame black (fade_frames(0x82, 0x1000, 0x1000, 0)) and the fade back
# over 33 (fade_frames(0x82, 0x1000, 0, -0x80)), the world held; and only
# then object_trigger(0xff, 0xff, 0xff, b3, b4) for the block's last two
# bytes, so the music that played goes on through the fades. `extra`, a
# second trigger's textures, is 0xff from both callers. The routine is
# KFLevelLoad.anew; here the next world comes in with what it asks for
# (place_back, status_back, fades_back, bank_late), over the VRAM the level
# in hand leaves (gone_through).
# Both its callers are inside player_controller, whose frame goes on on the
# level it brings: it is held where it stands (player.gd _held), and _process
# makes the change. The picture stands through the reads, five seconds of a death
# or a save loaded with the fades among them (_read_through); until 2026-12-30 the
# port had the level at once.
# @port engine -- a level to be entered anew, once the frame that asks is held
static func enter_anew(b: Array) -> void:
	anew_due = b
	leaving = true
	KFGame.modal = true


# @port engine -- KFLevelLoad.anew's calls acted: the flags it notes, the world changed
func _anew(b: Array) -> void:
	var stood := _waited_out()
	var c := KFLevelLoad.new()
	c.hand = KFLevelLoad.block_of(KFGame.block)
	c.playing = KFAudio.get_audio().music_playing
	c.highest = int(KFTalk.flags[0]) if not KFTalk.flags.is_empty() else 0
	c.anew(b, KFLevelLoad.KEEP)
	_visited(c)
	block_asked = c.pending
	bank_late = true
	KFModels.leave(int(c.hand[0]) if c.hand[0] != KFLevelLoad.NOTHING else int(KFGame.block[0]))    # sub_800290d8
	var nothing := range(5).map(func(_i): return KFLevelLoad.NOTHING)
	_read_through(2, nothing, [int(b[0]), int(b[1]), int(b[2])], 2, _anew_in.bind(b, stood))


# @port engine -- and the reads over, the world changed
func _anew_in(b: Array, stood: bool) -> void:
	KFGame.block = _but_sound(b, block_asked, range(5).map(func(_i): return KFLevelLoad.NOTHING))
	if stood and int(b[0]) != KFGame.level:
		gone_through(KFGame.level)
	KFGame.level = int(b[0])
	place_back = true
	status_back = true
	fades_back = FADE_IN.duplicate(true)
	clear_back = false
	_effects_over(get_node_or_null("../Effects"), Vector3i.ZERO)
	leaving = true
	KFGame.modal = true
	KFInfo.note("the level entered anew: block %s" % str(KFGame.block))
	_go(KFGame.scene_of(int(b[0])))


# A level's own three read with the picture standing, as level_enter_anew, warp_to
# and the pads have it: res_upload_wait and level_load round and round, a first
# time for a change under way, then res_wait for what is still on its way, the
# textures, and `after` it so many blanks (a VSync(2)); -1, no res_wait there: the
# first frame of the fades back is drawn first, and that waits (_settled). No world
# is stood up by it: `then` brings it. What the picture stood for before that, a
# weapon's model read into the hand, is waited out with it.
# @port engine -- object_trigger's change of the first three bytes and its reads, with no world's part in it
func _read_through(first: int, hand: Array, three: Array, after: int, then: Callable) -> void:
	var c := KFLevelLoad.new()
	c.hand = hand
	c.trigger(three + [KFLevelLoad.KEEP, KFLevelLoad.KEEP], shift_bytes(null))
	var own := int(three[0]) == KFLevelLoad.KEEP     # the level in hand's textures alone
	var goes := func():
		if own:
			_retextured(int(three[2]))
		then.call()
	if c.busy == 0 or not KFDisc.timed or KFGame.enhanced:
		goes.call()
		return
	if not own:
		_ahead(_scene_of(c))
	_waits_for(c, first, after, goes)


# @port engine -- the reads of a change waited out with the picture standing, level_load's machine at them and nothing of the world acted
func _waits_for(c: KFLevelLoad, first: int, after: int, then: Callable) -> void:
	var au := KFAudio.get_audio()
	var goes := func():
		au.acts = _acted
		then.call()
	if picture == null:
		_keep_picture(true)            # a death's black, a warp's white: the next world draws the frame after it
	au.acts = Callable()
	au.changing = c
	first += KFDisc.stands
	KFDisc.stands = 0
	_round_and_round(first, true, func(): return au.changing == null and (after < 0 or au.disc.ring.is_empty()), func():
		if after > 0:
			_round_and_round(after, false, func(): return true, goes)
		else:
			goes.call())


# warp_to and level_enter_anew wait out a change under way before they load a
# level themselves (0x8005c960, 0x800291c8): its bank and its music are in, and
# its textures in VRAM; but no frame is on a level that was not up yet, and the
# port has no world for that one.
# @port helper -- a change asked for or under way run to its end; whether the level in hand is the one that stands
func _waited_out() -> bool:
	var au := KFAudio.get_audio()
	var up := true
	if not asked.is_empty() and not asked.has("in"):
		_begun()
	if asked.has("in"):
		up = false
		gone_through(KFGame.level)
		gone_through(int((asked["change"] as KFLevelLoad).pending[1]))
	asked = {}
	var c := on_its_way()
	if c != null and KFGame.level != int(c.pending[0]):
		up = false
		gone_through(KFGame.level)
		gone_through(int(c.pending[1]))
	if KFDisc.timed:
		au.acts = Callable()
		au.level_wait()
		au.acts = _acted
	return up


# @port helper -- effects.gd's table on to the next world, shifted with the player
static func _effects_over(fx: Node, by: Vector3i) -> void:
	if fx != null and fx.has_method("cross"):
		fx.cross(by)


# The bank and the music warp_to and level_enter_anew ask for last, their fades over
# and the frame they were called in not yet: a change of its own for level_load's
# frames to come.
# @port engine -- object_trigger (0xff, 0xff, 0xff, b3, b4), begun where a level came in without
func _sound_due() -> void:
	if not bank_due.is_empty():
		KFAudio.get_audio().level_bank(KFGame.block, bank_due)
		bank_due = []


# @port helper -- a block as it is in hand till its sound, `asked_for`, is in: those bytes out of `was`; the checks that count frames have it in at once
static func _but_sound(block: Array, asked_for: Array, was: Array) -> Array:
	var b := KFLevelLoad.block_of(block)
	for i in [3, 4] if KFDisc.timed else []:
		if i < asked_for.size() and int(asked_for[i]) != KFLevelLoad.KEEP and i < was.size():
			b[i] = int(was[i])
	return b


# What a change of level notes in the story flags: 0 the highest level block
# entered, 0x86 + block the level visited.
# @port helper -- object_trigger's two writes, off KFLevelLoad
static func _visited(c: KFLevelLoad) -> void:
	if KFTalk.flags.size() < 0x100:
		KFTalk.flags.resize(0x100)
	KFTalk.flags[0] = c.highest
	for x in c.calls:
		if str(x[0]) == "visited":
			KFTalk.flags[0x86 + (int(x[1]) & 0x7F)] = 1


# warp_to's level change, the plan KFUseItem.warp_plan made of it: first its
# fade out (fade_frames(1, 0, 0x1000, 0x100): seventeen frames adding white
# until the screen is white), the world held; then on the level in hand the
# player is put down where the record says and the creatures may wake
# anywhere (spawn_anywhere); from another, that level's world loaded and the
# player carried over to the place, as a crossing carries them. Either way
# the facing and the pitch are the record's, the player's state 0, the view's
# tilt (0x801b2618) gone and the view's additions (0x801b2620) zeroed; and
# then the fades back -- one frame white on the new place, seventeen back to
# clear -- and screen_fade(0xff).
# @port engine -- warp_to's fades, then its change of place or level, as _cross makes one
func warp(plan: Dictionary) -> void:
	if plan.is_empty() or player == null:
		return
	var lv := int(plan["level"])
	if not bool(plan["same"]):
		var scene := "res://world%02d.tscn" % lv
		if not ResourceLoader.exists(scene):
			KFInfo.note("warp: level %d is not built (python3 tools/level3d.py %d)" % [lv, lv])
			return
	var out: Array = plan.get("out", [])
	scene_held = true                      # warp_to returns into the frame it was called from
	if out.is_empty() and bool(plan["same"]):
		_jump(plan)
		scene_held = fade_then != "" or not rounds.is_empty()
		return
	fade_plan = plan
	if not bool(plan["same"]) and KFDisc.timed:
		_ahead("res://world%02d.tscn" % lv)      # while the picture fades
	_fade([] if out.is_empty() else [out], "jump")


# Whether a warp under way leads off this level: what follows its call in the
# frame is run over the next one's.
# @port helper -- warp's plan while its fade out runs
func going() -> bool:
	return fade_then == "jump" and not bool(fade_plan.get("same", true))


# The game ended by a level's own code (KFDeaths, level 25's entry 19): the
# frames it runs of its own -- the master volume down a VSync at a time, the
# screen as render_flags_reset left it, four VSyncs to a frame of the game's
# -- and its fade_frames, the world held; then game_main's test of the word
# (KFGame.leave). The sound is not here.
# level_overlay_tick's short ending plays scene 8 between its fade and the
# shell (`scene`).
# @port engine -- a level's last frames, then the shell
func leave(word: int, vsyncs: int, runs: Array, scene := -1) -> void:
	_fade(runs, "leave")
	var hold := []
	for i in vsyncs / 4:
		hold.append([0xFF, 0, 0, 0])
	fades = hold + fades
	fade_plan = {"word": word, "scene": scene}


# A scene's movie or its fades are up: frames inside the player's state 7 or 8
# or cutscene_step, which the frame under way waits for (player.gd _holds); and so
# are a warp's.
var scene_held := false
# A world is on its way out: the frame under way waits, and the next world's
# player goes on with it (player.gd resume).
static var leaving := false
# Where the player stood as a warp's level was loaded, which is where the last
# one left them: warp_to puts them down after, and the loader has set the
# view and the sky by the zone round the old place. null for the other ways.
static var load_from = null
static var anew_due := []              # the block enter_anew was asked for


# A scene's walk ending in a fade (player.gd, state 7's +0xa): its frames,
# the world held.
# @port engine -- a scene's fade, then nothing
func scene_fade(runs: Array) -> void:
	scene_held = true
	_fade(runs, "none")


# The player's state 8: the movie cutscene_step played (`n`, -1 for none),
# then the fade back (`runs`) and, for 0x82, screen_fade(0xff).
# @port engine -- the scene's movie, then its fade back
func scene_movie(n: int, runs: Array, clear: bool) -> void:
	scene_held = true
	fade_plan = {"runs": runs, "clear": clear}
	if n < 0:
		_fade(runs, "clear" if clear else "none")
		return
	_movie(n, "fadeback")


# The movie str_play names for a record's first byte `n`: under 0x10
# \STR\Snn.S, else -- the inns' records, 0xff -- \DRM\Dnn.S with
# rand() * 18 >> 15, held to 17: one of the eighteen dreams at random.
# @orig game:0x80060fd4 str_play+0x2b4  status:verified -- the movie's name from the record's byte and rand, the game's own stretch run: tools/routines.py movie_name_cases, 356 of 356
static func movie_path(n: int) -> String:
	if n < 0x10:
		return "res://opening/cutscene%02d.ogv" % n
	var k := mini(17, (18 * KFRand.rand()) >> 15)
	return "res://opening/dream%02d.ogv" % k


# A scene's movie, as str_play (0x80060d20) plays it out of the file
# movie_path names -- the record's first byte, the scene's own number for
# 3..15 and a dream for the inns' -- over the world, which stands; then
# `then`: "exit" game_main's test of the word (KFGame.leave), "back" the
# fades back the warp left, "fadeback" the player's state 8's. It plays to
# its end, as str_play's own loop reads no button; with F4 on, START or a
# face button ends it, as the opening's does (IMPROVEMENTS.md 2).
# @port engine -- the scene's movie over the held world, then what follows
func _movie(n: int, then: String) -> void:
	var path := movie_path(n)
	movie_then = then
	KFGame.modal = true
	if player != null:
		player.clear_movement()             # str_play's second call (0x80060d40)
	KFModels.film(int(KFGame.block[0]) if not KFGame.block.is_empty() else 0, true)
	KFInfo.note("scene %d: %s" % [n, path.get_file()])
	if not ResourceLoader.exists(path):
		KFInfo.note("%s is not transcoded (python3 tools/opening.py video)" % path.get_file())
		_movie_done()
		return
	movie_layer = CanvasLayer.new()
	movie_layer.layer = 10
	var back := ColorRect.new()
	back.color = Color.BLACK
	back.anchor_right = 1.0
	back.anchor_bottom = 1.0
	movie_layer.add_child(back)
	movie = VideoStreamPlayer.new()
	movie.stream = load(path)
	movie.expand = true
	movie.anchor_right = 1.0
	movie.anchor_bottom = 1.0
	movie_layer.add_child(movie)
	add_child(movie_layer)
	movie.play()


# str_play turns the main volume to 0 before the movie (0x80061114), up by 8
# with each of its frames to 0x7f (0x80061218) -- from whatever $s4 held as
# it was called, which it never sets; from 0 here -- and to 0 after it
# (0x80061258), where its callers take it up again.
# @port engine -- the main volume as a movie leaves it on its frame `k`, -1 as it ends
static func movie_volume(k: int) -> void:
	KFAudio.get_audio().main_volume(0 if k < 0 else mini(8 * k, 0x7F))


# @port engine -- the movie to its end, as GAME.EXE's str_play plays it, reading no button (BACKLOG.md §12); skipped only with F4 on (KFGame.enhanced, IMPROVEMENTS.md 2)
func _movie_tick() -> void:
	KFPad.poll()
	var skip := KFGame.enhanced and (KFPad.hit_mask(KFPad.START | KFPad.TRIANGLE
		| KFPad.SQUARE | KFPad.CIRCLE | KFPad.CROSS) or Input.is_key_pressed(KEY_ESCAPE))
	movie_volume(int(movie.stream_position * TICK_HZ))
	if skip or not movie.is_playing():
		_movie_done()


# @port engine -- the movie gone, and what was to follow it
func _movie_done() -> void:
	if movie_layer != null:
		movie_layer.queue_free()
	movie = null
	movie_layer = null
	KFGame.modal = false
	movie_volume(-1)
	KFModels.film(0, false)
	var then := movie_then
	movie_then = ""
	match then:
		"exit":
			KFGame.leave(get_tree(), int(fade_plan.get("word", 0)))
		"back":
			KFAudio.get_audio().main_volume(0x7F)       # level_overlay_tick's, after its scene (0x8005ec5c)
			_fade(fades_back, "")
			fades_back = []
		"fadeback":
			_fade(fade_plan.get("runs", []), "clear" if bool(fade_plan.get("clear", false)) else "none")


# The fades' runs, fade_frames' bytes a frame each, the world held, and then
# `then`.
# @port engine -- warp_to's fades started: the frames to show and what follows
func _fade(runs: Array, then: String) -> void:
	fades = []
	for r in runs:
		fades += KFGame.fade_frames(int(r[0]), int(r[1]), int(r[2]), int(r[3]))
	fade_then = then if then != "" else "none"   # so _process runs it to the end and lets go
	pace.rest()
	KFGame.modal = true


# @port engine -- a fade's frames at 15 a second, and what follows them
func _fading(dt: float) -> void:
	for _i in pace.due(dt):
		if not fades.is_empty():
			if fade_black and int(fades[0][1]) < 0xFF:
				fade_black = false
				if not _settled():
					return
			var f: Array = fades.pop_front()
			fade_black = int(f[1]) == 0xFF
			KFGame.screen_fade(int(f[0]), int(f[1]), int(f[2]), int(f[3]))
			if player != null:
				player.hold_frame(player.POSED)
			continue
		var then := fade_then
		fade_then = ""
		KFGame.modal = false
		match then:
			"jump":
				# actors_retire_marked, as warp_to and the pads' warp call it
				# once their fade out is done (0x8005c958, 0x8004a384)
				var an := get_node_or_null("../Actors")
				if an and an.has_method("retire_marked") and not (fade_plan.get("out", []) as Array).is_empty():
					an.retire_marked()
				_jump(fade_plan)
			"leave":
				if int(fade_plan.get("scene", -1)) >= 0:
					_movie(int(fade_plan["scene"]), "exit")
				else:
					KFGame.leave(get_tree(), int(fade_plan.get("word", 0)))
			"clear":
				KFGame.screen_fade(0xFF, 0, 0, 0)
		if movie == null and fade_then == "" and rounds.is_empty():
			if KFDisc.timed:                   # inside the frame that called it; the checks that count frames have it in at once
				_sound_due()
			scene_held = false
		return


# What the black frame's own render_frame asked of the disc, waited for before
# the world is faded back: game_main's start, level_enter_anew and warp_to
# each call res_wait there, so the models in view are in and drawn. The black, or a
# warp's white, stands meanwhile, and the next frame is drawn as it ends.
# @port engine -- render_walk's marks for the view stood in, then res_wait; whether the fade goes on at once
func _settled() -> bool:
	var an := get_node_or_null("../Actors")
	if an != null:
		an.render_step()
	var wk := get_node_or_null("../Walk")
	if wk != null:
		wk.cull()
		wk.keep_models()
	var disc = KFAudio.get_audio().disc
	if not KFDisc.timed or KFGame.enhanced or disc.ring.is_empty():
		disc.wait()
		return true
	_round_and_round(0, false, func(): return disc.ring.is_empty(), func():
		KFGame.modal = true
		pace.rest())
	return false


# @port engine -- warp_to's change of level, or its own level's textures again, read with the picture standing, and then the rest of it
func _jump(plan: Dictionary) -> void:
	var lv := int(plan["level"])
	var stood := true
	var same := bool(plan["same"])
	if on_its_way() != null or not asked.is_empty():      # the level in hand another than as the warp was asked for
		stood = _waited_out()
		same = stood and int(KFGame.block[0]) == lv
	if not same:
		KFModels.leave(int(KFGame.block[0]))
	# its first object_trigger, which notes the level as visited: the
	# level's three, or on its own level the textures again
	_visited(change([KFLevelLoad.KEEP, KFLevelLoad.KEEP, lv, KFLevelLoad.KEEP, KFLevelLoad.KEEP] if same
		else [lv, lv, lv, KFLevelLoad.KEEP, KFLevelLoad.KEEP], shift_bytes(null)))
	_read_through(2, KFLevelLoad.block_of(KFGame.block), [KFLevelLoad.KEEP, KFLevelLoad.KEEP, lv] if same else [lv, lv, lv],
			0 if plan.get("pad", false) else -1, _jump_in.bind(plan, same, stood))


# @port engine -- the player put down where warp_to's plan says, and its fades back
func _jump_in(plan: Dictionary, same: bool, stood: bool) -> void:
	var lv := int(plan["level"])
	KFGame.modal = false
	var p: Array = plan["pos"]
	var at := Vector3i(int(p[0]), int(p[1]), int(p[2]))
	var back: Array = plan.get("back", [])
	var clear := bool(plan.get("clear", false))
	player.facing = int(plan["facing"])
	player.pitch = int(plan["pitch"])
	player.seen = [KFWeapon.s16(player.pitch), KFWeapon.s16(player.facing), KFWeapon.s16(player.roll)]
	player.pstate = 0
	if int(plan.get("answer", 0)):
		player.warped = 1                # 0x801b25ee, below record 0xc
	if bool(plan.get("tilt", true)):     # a pad leaves it (warps.gd)
		player.tilt = [0, 0, 0]          # the angles alone (0x8005cbb4): what they turn by stays
	player.scene_tilt = [0, 0, 0]         # 0x801b2620..24, warp_to's and the pads' alike
	var sound: Array = plan.get("sound", [0xFF, 0xFF])
	if same:               # its second, for the bank and the music, notes it too (0x8005cb80)
		_visited(change([KFLevelLoad.KEEP, KFLevelLoad.KEEP, KFLevelLoad.KEEP, int(sound[0]), int(sound[1])],
			shift_bytes(null)))
	block_asked = sound_asked(sound)
	KFGame.block = _but_sound(plan["block"], block_asked, KFGame.block)
	if int(plan.get("answer", 0)):
		player.recalc_stats()            # 0x8005cba8, by the level come to
	KFInfo.note("warp: level %d, cell (%d, %d), facing 0x%x, block %s" % [lv, at.x >> 11,
		at.z >> 11, int(plan["facing"]), str(KFGame.block)])
	if same:
		if player.held_at < 2:            # out of player_controller, whose own marks go with the player
			player.coll.moved(player.gx, player.gz, at.x, at.z)
		player.gx = at.x
		player.gy = at.y
		player.gz = at.z
		player.rotation.y = float(player.facing) * TAU / 4096.0
		player._to_godot()
		bank_due = block_asked       # once the fades back are over, as warp_to
		block_asked = []
		var an := get_node_or_null("../Actors")
		if an:
			an.spawn_anywhere = true
		if scene_back >= 0:              # level_overlay_tick's scene, on the level in hand
			var n := scene_back
			scene_back = -1
			fades_back = back + [[1, 0, 0, 0]]
			_movie(n, "back")
			return
		if not back.is_empty() or clear:
			_fade(back, "clear" if clear else "")
		scene_held = fade_then != ""
		return
	load_from = Vector3i(player.gx, player.gy, player.gz)
	player.carry_over(at)
	_effects_over(get_node_or_null("../Effects"), Vector3i.ZERO)       # its triggers have no shift (0x7f)
	bank_late = true
	if stood:
		gone_through(player._level())
	KFGame.level = lv
	if not back.is_empty() or clear:
		fades_back = back
		clear_back = clear
	leaving = true                        # the frame that called goes on there
	KFGame.modal = true
	_go("res://world%02d.tscn" % lv)
