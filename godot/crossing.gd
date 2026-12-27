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
# The game reads the disc for nine frames between the trigger and the shift,
# and another hundred before the level is current. The port's old world goes on
# for those nine too, its objects standing as the game's do (level_load), while
# the other level's is loaded on another thread; then it takes its place, the
# player put down shifted with what they had (player.gd, arrive).
#
# @exe game

const NO_LEVEL := 0xFF
const TICK_HZ := 15.0
const HOLD := preload("res://hold.gd")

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
	if KFGame.block.is_empty() or int(KFGame.block[1]) != lv:
		KFGame.block = own_block(lv, trig)
	if bank_late:
		bank_due = block_asked
	elif not block_asked.is_empty():
		KFAudio.get_audio().level_bank(KFGame.block, block_asked)
	else:                                      # as a game begins: all five loaded
		var c := KFLevelLoad.new()
		c.hand = KFLevelLoad.block_of(KFGame.block)
		c.enter()
		KFAudio.get_audio().level_bank(c.hand)
		KFAudio.get_audio().level_wait()       # enter_current_level waits the whole change out
	bank_late = false
	block_asked = []
	_vram_in(lv)
	KFGame.level_change_busy = 0           # one under way as the last world went is over
	# the loaded grid has no marks: place_player_on_terrain lays the player's,
	# and player_controller takes one off as it begins and lays one as it ends
	if leaving:
		var n := (1 if place_back else 0) - (0 if player.held_at in [0, 3, 4, 5] else 1)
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


# The change object_trigger was asked for made -- level_load's place, which
# finds it pending -- and the movies and the fades played.
# @port engine -- the crossing the objects' frame asked for, once nothing else holds the world
func _process(dt: float) -> void:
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
	if not bank_due.is_empty():
		KFAudio.get_audio().level_bank(KFGame.block, bank_due)
		bank_due = []
	if player == null or asked.is_empty() or KFGame.modal or KFGame.follow or not _come():
		return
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
	var c := change(block, by)
	if c.busy != 0:
		_visited(c)                            # object_trigger's own, in the frame; the change is _process's
		KFGame.level_change_busy = 1           # and what the rest of it asks: no cell walked, no sound of some objects'
		KFGame.level_change_phase = 0
		var lt := get_node_or_null("../Loot")
		if lt != null and ["map_mark_seen"] in c.calls:
			lt.level_left()
		var shift = null if by[0] == KFLevelLoad.NO_SHIFT else by.map(func(v): return v - 0x100 if v & 0x80 else v)
		asked = {"trigger": {"slot": k, "block": block, "shift": shift}, "change": c}
	elif not c.calls.is_empty():               # its byte 4 0xc8: the music again, no change
		KFAudio.get_audio().music_start()


# level_load's place in game_main's loop, after the level's code and before the
# scene's step (player.gd _tick): a change the walk has just asked for is begun,
# phase 0, every object's +4 made 0xff in the trigger's own frame, so that none
# acts any more, and the grid's entry, FDAT.T 3n, asked of the disc. The world
# goes on as it was until that is in. A change that names no level, or one that
# is not built, waits for nothing. The other world's scene and its creatures'
# models are read meanwhile (_ahead); the checks (disc.gd timed) say themselves
# when the read is in.
# @orig game:0x800183dc level_load+0x84  status:verified -- phase 0: tools/worldframe.py --only through, 5473 of 5473 frames of the game's own over the levels with a way out, twenty crossings among them with the seven frames after each; and tools/recorded.py --port over the crossings recorded. The read's time is disc.gd's, the phases after it _cross's
func level_load() -> void:
	KFAudio.get_audio().change_step()      # the bank and the music of the last one, a frame at a time
	if asked.is_empty() or asked.has("in") or KFGame.follow:
		return
	var c: KFLevelLoad = asked["change"]
	if int(c.pending[0]) == KFLevelLoad.KEEP or not ResourceLoader.exists(_scene_of(c)):
		return
	KFGame.level_change_phase = KFLevelLoad.READING
	KFObjTable.frozen()
	asked["in"] = not KFDisc.timed
	if KFDisc.timed:
		var of := asked
		var entry := 3 * int(c.pending[0])
		KFAudio.get_audio().disc.ask(KFDisc.place(KFLevelLoad.FDAT, entry), KFDisc.length(KFLevelLoad.FDAT, entry), func(_r): of["in"] = true)
		_ahead(_scene_of(c))


# @port helper -- the scene of the level a change leads to
static func _scene_of(c: KFLevelLoad) -> String:
	return "res://world%02d.tscn" % int(c.pending[1] if int(c.pending[1]) != KFLevelLoad.KEEP else c.hand[1])


# @port engine -- whether the change asked for may be carried out: its read in, and the next world with it
func _come() -> bool:
	return not asked.has("in") or bool(asked["in"]) \
		and ResourceLoader.load_threaded_get_status(_scene_of(asked["change"])) != ResourceLoader.THREAD_LOAD_IN_PROGRESS


# @port engine -- a world's scene and its creatures' models read on other threads, for _go to find
static func _ahead(scene: String) -> void:
	if ResourceLoader.exists(scene):
		ResourceLoader.load_threaded_request(scene)
		KFAnim.load_ahead(scene.replace("world", "anim").replace(".tscn", ".json"))


# @port engine -- the scene changed, for the one read ahead if it was
func _go(scene: String) -> void:
	if ResourceLoader.load_threaded_get_status(scene) in [ResourceLoader.THREAD_LOAD_IN_PROGRESS, ResourceLoader.THREAD_LOAD_LOADED]:
		get_tree().change_scene_to_packed(ResourceLoader.load_threaded_get(scene))
	else:
		get_tree().change_scene_to_file(scene)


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
# @port engine -- the other level's world loaded, the player carried over and shifted; the world kept for a block that names no level, its texture set loaded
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
		if str(call[0]) == "vram_stream" and not retex.is_empty():
			var e := int(call[2])
			vram_set = str(e) if float(e) in retex["entries"] else ""
			KFInfo.note("crossing: RTIM.T %d into VRAM" % e)
			var sc := get_node_or_null("../Scroll")
			if sc != null and sc.has_method("retexture"):
				sc.retexture()
	KFAudio.get_audio().level_bank(c.hand, block)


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
# makes the change.
# @port engine -- a level to be entered anew, once the frame that asks is held
static func enter_anew(b: Array) -> void:
	anew_due = b
	leaving = true
	KFGame.modal = true


# @port engine -- KFLevelLoad.anew's calls acted: the flags it notes, the world changed
func _anew(b: Array) -> void:
	var c := KFLevelLoad.new()
	c.hand = KFLevelLoad.block_of(KFGame.block)
	c.playing = KFAudio.get_audio().music_playing
	c.highest = int(KFTalk.flags[0]) if not KFTalk.flags.is_empty() else 0
	c.anew(b, KFLevelLoad.KEEP)
	_visited(c)
	block_asked = c.pending
	bank_late = true
	KFModels.leave(int(c.hand[0]) if c.hand[0] != KFLevelLoad.NOTHING else int(KFGame.block[0]))    # sub_800290d8
	KFGame.block = KFLevelLoad.block_of(b)
	if int(b[0]) != KFGame.level or asked.has("in"):
		gone_through(KFGame.level)
	_waited_out()
	KFGame.level = int(b[0])
	place_back = true
	status_back = true
	fades_back = FADE_IN.duplicate(true)
	clear_back = false
	_effects_over(get_node_or_null("../Effects"), Vector3i.ZERO)
	leaving = true
	KFInfo.note("the level entered anew: block %s" % str(KFGame.block))
	get_tree().change_scene_to_file(KFGame.scene_of(int(b[0])))


# warp_to and level_enter_anew wait out a change under way before they load a
# level themselves (0x8005c960): its own stays in VRAM, and no frame is on it.
# @port helper -- a change asked for and not carried out, let go
func _waited_out() -> void:
	if asked.has("in"):
		gone_through(int((asked["change"] as KFLevelLoad).pending[1]))
	asked = {}


# @port helper -- effects.gd's table on to the next world, shifted with the player
static func _effects_over(fx: Node, by: Vector3i) -> void:
	if fx != null and fx.has_method("cross"):
		fx.cross(by)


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
		scene_held = fade_then != ""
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
			var f: Array = fades.pop_front()
			if fade_black and int(f[1]) < 0xFF:
				_settled()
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
		if movie == null and fade_then == "":
			scene_held = false
		return


# What the black frame's own render_frame asked of the disc, waited for before
# the world is faded back: game_main's start, level_enter_anew and warp_to
# each call res_wait there, so the models in view are in and drawn.
# @port engine -- render_walk's marks for the view stood in, then res_wait
func _settled() -> void:
	var an := get_node_or_null("../Actors")
	if an != null:
		an.render_step()
	var wk := get_node_or_null("../Walk")
	if wk != null:
		wk.cull()
		wk.keep_models()
	KFAudio.get_audio().disc.wait()


# @port engine -- the player put down where warp_to's plan says, and its fades back
func _jump(plan: Dictionary) -> void:
	var lv := int(plan["level"])
	var same := bool(plan["same"]) and not asked.has("in")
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
	# its first object_trigger, which notes the level as visited: the
	# level's three, or on its own level the textures again
	_visited(change([KFLevelLoad.KEEP, KFLevelLoad.KEEP, lv, KFLevelLoad.KEEP, KFLevelLoad.KEEP] if same
		else [lv, lv, lv, KFLevelLoad.KEEP, KFLevelLoad.KEEP], shift_bytes(null)))
	var sound: Array = plan.get("sound", [0xFF, 0xFF])
	if same:               # its second, for the bank and the music, notes it too (0x8005cb80)
		_visited(change([KFLevelLoad.KEEP, KFLevelLoad.KEEP, KFLevelLoad.KEEP, int(sound[0]), int(sound[1])],
			shift_bytes(null)))
	block_asked = sound_asked(sound)
	KFGame.block = (plan["block"] as Array).map(func(v): return int(v))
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
		return
	load_from = Vector3i(player.gx, player.gy, player.gz)
	player.carry_over(at)
	_effects_over(get_node_or_null("../Effects"), Vector3i.ZERO)       # its triggers have no shift (0x7f)
	bank_late = true
	gone_through(player._level())
	_waited_out()
	KFGame.level = lv
	if not back.is_empty() or clear:
		fades_back = back
		clear_back = clear
	leaving = true                        # the frame that called goes on there
	KFGame.modal = true
	_go("res://world%02d.tscn" % lv)
