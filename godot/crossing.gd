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
# load_object_placement read off the placement record (crossNN.json has them)
# -- so the player walks on where the new level puts the same ground.
#
# The game reads the disc for nine frames between the trigger and the shift,
# and another hundred before the level is current; the port loads the other
# level's world at once, on the trigger's frame, and puts the player down
# shifted, carrying what they had (player.gd, arrive).
#
# @exe game

const NO_LEVEL := 0xFF
const TICK_HZ := 15.0

var player: Node
var trig: Array = []
var asked := {}                     # the change object_trigger was asked for this frame, {trigger, block}
var acc := 0.0
var refused := {}                   # level -> true: not built, said once
# warp_to's fades while they run (fade_frames): the screen's bytes still to
# show, one a frame at 15 a second with the world held, then what follows --
# "jump" (the plan carried out), "clear" (screen_fade(0xff)), "leave" (the
# shell) or "none"; "" while nothing runs
var fades: Array = []
var fade_then := ""
var fade_plan := {}
var fade_acc := 0.0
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
static var status_back := false
# What VRAM holds under a level's own RTIM.T where it loads nothing: the
# level the player came from (-1 for none known), and the texture set a
# crossing of the level's own loaded alone since ('' for none) -- level 12's
# 40 and 41. Levels 4, 11, 12 and 26 draw from it (retexNN.json,
# tools/level3d.py retextures); `vram_level` the level these are of,
# `retex` the level's document, {} for the rest.
static var came_from := -1
# The level block as the crossing that brought the level asked it, its 0xff
# kept -- byte 3 or 4 0xff leaves the bank or the music -- for _ready to hand
# KFAudio; [] none (a level entered anew, a warp: the block's own).
static var block_asked := []
static var vram_level := -1
static var vram_set := ""
static var retex := {}
# a scene's movie while it plays (str_play), the world held, and what follows
var movie: VideoStreamPlayer
var movie_layer: CanvasLayer
var movie_then := ""


# @port data -- crossNN.json: this level's crossing objects, tools/crossing.py export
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
	KFAudio.get_audio().level_bank(KFGame.block, block_asked)
	block_asked = []
	_vram_in(lv)
	if place_back:
		place_back = false
		player.place_on_terrain()               # 0x800292e4, game_main's 0x80014e1c
	if status_back:
		status_back = false
		player._status()                        # sub_80030e14, 0x80029304
	if scene_back >= 0:
		var n := scene_back
		scene_back = -1
		fades_back = [[1, 0, 0, 0]]
		clear_back = false
		_movie(n, "back")
		return
	if not fades_back.is_empty() or clear_back:
		_fade(fades_back, "clear" if clear_back else "")
		fades_back = []
		clear_back = false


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


# The folder of the textures the level's materials draw with for what VRAM
# holds -- "" for the level's own -- and whether `path`, a texture of the
# level's own, is one of those it has otherwise.
# @port helper -- retexNN.json's set for (came_from, vram_set)
static func texture_set() -> String:
	if retex.is_empty():
		return ""
	var sets: Dictionary = retex["sets"]
	var k := "%d,%s" % [came_from, vram_set]
	if not sets.has(k):
		k = "-1,%s" % vram_set                # a way in no crossing makes: none known
	return str(sets.get(k, ""))


# The block a level is in hand as: what its own crossings that keep it ask
# for -- level 0's [0, 0, 0, 0, 0], level 4's [4, 4, 4, 13, 15], as the
# snapshots hold them at 0x8018fad8 -- or the level in all five.
# @port helper -- a level's own block, off its crossings
static func own_block(lv: int, ts: Array) -> Array:
	for t in ts:
		var b: Array = t["block"]
		if int(b[1]) == lv and not (NO_LEVEL in b):
			return b.map(func(v): return int(v))
	return [lv, lv, lv, lv, lv]


# The change object_trigger was asked for made -- level_load's place, which
# finds it pending -- and the movies and the fades played.
# @port engine -- the crossing the objects' frame asked for, once nothing else holds the world
func _process(dt: float) -> void:
	if movie != null:
		_movie_tick()
		return
	if not fades.is_empty() or fade_then != "":
		# game_main's fade back follows the new game's scene: held while it plays
		if get_node_or_null("../Cutscene") == null:
			_fading(dt)
		return
	if player == null or asked.is_empty() or KFGame.modal or KFGame.follow:
		return
	var hit := asked
	asked = {}
	_cross(hit)


# Opcode 0xe0's arm for the crossing in slot k (interpret.gd calls it as the
# walk comes to it): object_trigger, which does nothing while a change is
# under way.
# @port engine -- one slot of fire, the change it asks for kept for _process
func arm(k: int) -> void:
	if not asked.is_empty() or player == null:
		return
	for t in trig:
		if int(t["slot"]) == k:
			asked = fire([t], Vector3i(player.gx, player.gy, player.gz), KFGame.block)
			return


# The arm over the level's crossings, in slot order: the first the player
# stands in whose block is not the one in hand -- {trigger, block} -- or {}.
# @orig game:0x8004a7f8 object_interpreter+0x37e8  status:verified -- opcode 0xe0's arm, through object_trigger_args; tools/crossing.py fires on the two frames bp16 crossed on and nowhere else
# @orig game:0x80017c78 object_trigger  status:transcribed -- a change starts when nothing is under way and the block is not the one in hand; the map's marks and the level_state of the level left are loot.gd _exit_tree's and KFLevelState's, the story flags 0 (highest level block) and 0x86 + block are written in _cross, bytes 3 and 4 (the sound bank and the music) go to audio.level_bank in _ready, or at once when the level stays, and byte 2 (RTIM.T) comes with the other level's world, or alone into VRAM when the level stays (level 12's slots 143 and 144: _cross, vram_set, scroll.gd retexture, over what the level the player came from left -- since 2026-12-24)
static func fire(ts: Array, p: Vector3i, current: Array) -> Dictionary:
	for t in ts:
		if not KFObjects.player_in_rect(p.x, p.z, int(t["cx"]), int(t["cz"]),
				int(t["w"]), int(t["h"]), p.y, int(t["y"])):
			continue
		var want := []
		for i in 5:
			var b := int(t["block"][i])
			want.append(int(current[i]) if b == NO_LEVEL else b)
		if want != current:
			return {"trigger": t, "block": want}
	return {}


# world_shift's three, whole cells across and along and 128s of height the
# other way, when the crossing has them.
# @orig game:0x80017aa4 world_shift  status:verified -- the player's part, with level_load's arguments from crossing_shift (0x80018508..): tools/routines.py shift_cases, 300 of 300 runs of the game's own stretch from 0x800184ec over strewn places and shifts of either sign, 0x7f for none; the self-test. The new level brings its own objects and creatures, and the byte 0x8018fae9 level_load sets on a shift is not kept
static func shifted(p: Vector3i, shift) -> Vector3i:
	if shift == null:
		return p
	return Vector3i(p.x + (int(shift[0]) << 11), p.y - (int(shift[2]) << 7),
		p.z + (int(shift[1]) << 11))


# A block whose first two bytes are the ones in hand -- level 12's slots 143
# and 144, (ff, ff, 40, ff, ff) and (ff, ff, 41, ff, ff) -- changes no level:
# object_trigger keeps current_level_block and current_level for their 0xff
# and level_load loads only what the other bytes name, the textures here, the
# level, its objects and its creatures left as they stand. So the world stays,
# the block is recorded, and an RTIM.T entry other than the one in hand goes
# into VRAM: one of the level's sets (vram_set, scroll.gd retexture), or the
# level's own again -- slots 0 and 3, (12, 12, 12, 4, 6) -- which touches
# none of what a set does.
# @port engine -- the other level's world loaded, the player carried over and shifted; the world kept for a block of the same level, its texture set loaded
func _cross(hit: Dictionary) -> void:
	var want: Array = hit["block"]
	if int(want[0]) == int(KFGame.block[0]) and int(want[1]) == int(KFGame.block[1]):
		var e := int(want[2])
		var loads := e != int(KFGame.block[2]) and not retex.is_empty() \
			and (retex["sets"] as Dictionary).has("-1,%d" % e)
		KFInfo.note("crossing: level %d's slot %d, block %s: the same level, kept%s" % [
			player._level(), int(hit["trigger"]["slot"]), str(want),
			", RTIM.T %d into VRAM" % e if loads else ""])
		KFGame.block = want
		KFAudio.get_audio().level_bank(want, hit["trigger"]["block"])
		if loads:
			vram_set = str(e)
			var sc := get_node_or_null("../Scroll")
			if sc != null and sc.has_method("retexture"):
				sc.retexture()
		return
	var lv := int(want[1])
	var scene := "res://world%02d.tscn" % lv
	if not ResourceLoader.exists(scene):
		if not refused.has(lv):
			refused[lv] = true
			KFInfo.note("crossing: level %d is not built (python3 tools/level3d.py %d)" % [lv, lv])
		return
	var t: Dictionary = hit["trigger"]
	var p := shifted(Vector3i(player.gx, player.gy, player.gz), t["shift"])
	KFInfo.note("crossing: level %d's slot %d into level %d, block %s, shift %s" % [
		player._level(), int(t["slot"]), lv, str(want), str(t["shift"])])
	player.carry_over(p)
	# story_flags[0] the highest level block and 0x86 + block the level visited
	var blk := int(want[0]) & 0xFF
	if KFTalk.flags.size() < 0x100:
		KFTalk.flags.resize(0x100)
	if int(KFTalk.flags[0]) < blk:
		KFTalk.flags[0] = blk
	KFTalk.flags[0x86 + (blk & 0x7F)] = 1
	KFGame.block = want
	came_from = player._level()
	block_asked = (t["block"] as Array).duplicate()
	KFGame.level = lv
	get_tree().change_scene_to_file(scene)


# level_enter_anew (0x80029188) (b0, b1, b2, b3, b4, extra): a level
# entered afresh -- after a load from the pause menu (sub_800305d8: the
# save's block, its first byte thrice) and a death (player_controller: all
# 0). The change under way waited out; the level in hand's models let go
# (sub_800290d8 -- Godot's, with the scene); the block made 0x63 throughout
# so that object_trigger(b0, b1, b2) loads its level whatever was in hand;
# its loading waited out; then place_player_on_terrain, the light's frame
# (light_table_reset, render_flags_reset, light_table_step), sub_80030e14,
# one frame black (fade_frames(0x82, 0x1000, 0x1000, 0)) and the fade back
# over 33 (fade_frames(0x82, 0x1000, 0, -0x80)), the world held; and
# object_trigger(0xff, 0xff, 0xff, b3, b4) for the block's last two bytes.
# `extra`, a second trigger's level, is 0xff from both callers. In the port
# the next world comes in with it (place_back, status_back, fades_back).
# @orig game:0x80029188 level_enter_anew  status:partial -- the block and its level loaded, the player on the ground, sub_80030e14's frame, the fades with the world held, and bytes 2..4 as the new world comes in (the textures by _vram_in, the bank and the music by level_bank); not the block made 0x63 first, so the VRAM the textures go over is the crossing's came_from's, nor `extra`'s trigger, which no caller asks; the light's frame is the new world's first
static func enter_anew(tree: SceneTree, b: Array) -> void:
	KFGame.block = [int(b[0]), int(b[1]), int(b[2]), int(b[3]), int(b[4])]
	if int(b[0]) != KFGame.level:
		came_from = KFGame.level
	KFGame.level = int(b[0])
	place_back = true
	status_back = true
	fades_back = FADE_IN.duplicate(true)
	clear_back = false
	KFInfo.note("the level entered anew: block %s" % str(KFGame.block))
	tree.change_scene_to_file(KFGame.scene_of(int(b[0])))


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
	if out.is_empty():
		_jump(plan)
		return
	fade_plan = plan
	_fade([out], "jump")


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


# A scene's walk ending in a fade (player.gd, state 7's +0xa): its frames,
# the world held.
# @port engine -- a scene's fade, then nothing
func scene_fade(runs: Array) -> void:
	_fade(runs, "none")


# The player's state 8: the movie cutscene_step played (`n`, -1 for none),
# then the fade back (`runs`) and, for 0x82, screen_fade(0xff).
# @port engine -- the scene's movie, then its fade back
func scene_movie(n: int, runs: Array, clear: bool) -> void:
	fade_plan = {"runs": runs, "clear": clear}
	if n < 0:
		_fade(runs, "clear" if clear else "none")
		return
	_movie(n, "fadeback")


# The movie str_play names for a record's first byte `n`: under 0x10
# \STR\Snn.S, else -- the inns' records, 0xff -- \DRM\Dnn.S with
# rand() * 18 >> 15, held to 17: one of the eighteen dreams at random.
# @orig game:0x80060fd4 str_play+0x2b4  status:transcribed -- the two names (build_str_name, build_drm_name); rand the game's one sequence (KFRand)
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


# @port engine -- the movie to its end, as GAME.EXE's str_play plays it, reading no button (BACKLOG.md §12); skipped only with F4 on (KFGame.enhanced, IMPROVEMENTS.md 2)
func _movie_tick() -> void:
	KFPad.poll()
	var skip := KFGame.enhanced and (KFPad.hit_mask(KFPad.START | KFPad.TRIANGLE
		| KFPad.SQUARE | KFPad.CIRCLE | KFPad.CROSS) or Input.is_key_pressed(KEY_ESCAPE))
	if skip or not movie.is_playing():
		_movie_done()


# @port engine -- the movie gone, and what was to follow it
func _movie_done() -> void:
	if movie_layer != null:
		movie_layer.queue_free()
	movie = null
	movie_layer = null
	KFGame.modal = false
	var then := movie_then
	movie_then = ""
	match then:
		"exit":
			KFGame.leave(get_tree(), int(fade_plan.get("word", 0)))
		"back":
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
	fade_acc = 0.0
	KFGame.modal = true


# @port engine -- a fade's frames at 15 a second, and what follows them
func _fading(dt: float) -> void:
	fade_acc = minf(fade_acc + dt, 0.25)
	while fade_acc >= 1.0 / TICK_HZ:
		fade_acc -= 1.0 / TICK_HZ
		if not fades.is_empty():
			var f: Array = fades.pop_front()
			KFGame.screen_fade(int(f[0]), int(f[1]), int(f[2]), int(f[3]))
			continue
		var then := fade_then
		fade_then = ""
		KFGame.modal = false
		match then:
			"jump":
				# actors_retire_marked, as warp_to and the pads' warp call it
				# once their fade out is done (0x8005c958, 0x8004a384)
				var an := get_node_or_null("../Actors")
				if an and an.has_method("retire_marked"):
					an.retire_marked()
				_jump(fade_plan)
			"leave":
				if int(fade_plan.get("scene", -1)) >= 0:
					_movie(int(fade_plan["scene"]), "exit")
				else:
					KFGame.leave(get_tree(), int(fade_plan.get("word", 0)))
			"clear":
				KFGame.screen_fade(0xFF, 0, 0, 0)
		return


# @port engine -- the player put down where warp_to's plan says, and its fades back
func _jump(plan: Dictionary) -> void:
	var lv := int(plan["level"])
	var p: Array = plan["pos"]
	var at := Vector3i(int(p[0]), int(p[1]), int(p[2]))
	var back: Array = plan.get("back", [])
	var clear := bool(plan.get("clear", false))
	player.facing = int(plan["facing"])
	player.pitch = int(plan["pitch"])
	player.pstate = 0
	if int(plan.get("answer", 0)):
		player.warped = 1                # 0x801b25ee, below record 0xc
	if bool(plan.get("tilt", true)):     # a pad leaves it (warps.gd)
		player.tilt = [0, 0, 0]
		player.tilt_vel = [0, 0, 0]
	player.scene_tilt = [0, 0, 0]         # 0x801b2620..24, warp_to's and the pads' alike
	KFGame.block = (plan["block"] as Array).map(func(v): return int(v))
	KFInfo.note("warp: level %d, cell (%d, %d), facing 0x%x, block %s" % [lv, at.x >> 11,
		at.z >> 11, int(plan["facing"]), str(KFGame.block)])
	if bool(plan["same"]):
		player.gx = at.x
		player.gy = at.y
		player.gz = at.z
		player.rotation.y = float(player.facing) * TAU / 4096.0
		player._to_godot()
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
	player.carry_over(at)
	came_from = player._level()
	KFGame.level = lv
	if not back.is_empty() or clear:
		fades_back = back
		clear_back = clear
		KFGame.modal = true
	get_tree().change_scene_to_file("res://world%02d.tscn" % lv)
