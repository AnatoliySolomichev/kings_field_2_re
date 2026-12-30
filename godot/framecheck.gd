extends "res://objectcheck.gd"
# The world run frame by frame beside the game's own loop: a level's scene put
# up, its player given the block, the pack and the pad tools/worldframe.py's
# had, player.gd's _tick -- game_main's order -- run once for each of its
# frames, and after each the player's fields, the object table, the creatures,
# the effects' 128 slots and where rand stands held to the game's -- and the
# picture: what the port's nodes show against what the game's own render_walk
# asks to be drawn (_pictured).
#
#   python3 tools/worldframe.py --export out/godot [LEVEL ...]
#   godot-4 --headless --path out/godot --script res://framecheck.gd [-- LEVEL ...]
#
# A sequence stops at its first difference; KF_EACH=1 prints each one's.
#
# @port-file check -- the world's frames against the game's own
# @exe game

const ST := preload("res://selftest.gd")
const TORNADO := 0x0F
const LOOT := preload("res://loot.gd")
const LOADSCREEN := preload("res://loadscreen.gd")
const MENU := preload("res://menu.gd")
const FX := preload("res://effects.gd")
const CROSSING := preload("res://crossing.gd")
var floor_moved := true            # a byte of the game's grid other than a count, this frame
var held := []                     # the port's copies of the grid as last looked at
var grids := {}                     # level -> the game's level_grid, as its first sequence has it
const TEXELS := {"0 160": [31, 31, 31], "16 160": [16, 0, 0], "0 176": [0, 0, 16], "16 176": [0, 16, 0]}   # the page of CLUT 0x7a8d (tools/fade.py)
var tiles_of := -1                  # the level whose tiles _tiles_alike has been over
var stood := {}                     # a drawn slot -> what _stands last found alike there
var menu_why := ""                  # what a menu run whole did otherwise than the game's
var saves_run := 0                  # saves held byte for byte
var cards_run := 0                  # menus with a card in the slot
var menu_stood := []                # the last of them, and as they are the frames after
var menu_gone := []                 # a screen left, as its last word had it
var menu_before := []               # the turning model before the last two frames: its words, whose it is, whether it was drawn
var menu_turned := []               # and as the screen that stands turns it, two frames after two
var menu_alt := []                  # the pictures after it, were its second pulse on the other way
var menu_lost := false              # a card's box stood since OPTION 2 was looked at
var menu_put := false               # whether the last word put the pulse back
var menu_still := false             # and nothing in it pulsed
var pages_run := 0                  # the pages opened
var quits := 0                      # the games quit in them
var menus_shown := 0                # and their pictures looked at
var menus_run := 0                  # how many were
var flashes := []                   # the frames of the lights of the frame under way, as the game's own had them
var flashes_run := 0                # and how many there were
var looks_run := 0                  # and, on a pad by the blank, their looks at it
var then := {}                      # the frames on the level the port is on its way into
var start := {}                    # the title's screen the next game begins on, as tools/menuframe.py title leaves it
var start_why := ""                # and what of it the port did otherwise
var cut := []                       # the frame that led to that level, its word, pages and menus, when it ends there
var walked := false                 # those of a level walked into
var loose := {}                     # the slots whose +0x48..+0x4b are a second flash's
var lows_held := true               # those words are held at all (recordcheck.gd: a sound's own frames write them there)
var lows := 0                       # and those where the frame's walking left the second flash's life
var lefts := 0                      # the frames whose first effect found a creature's words on the stack


# @port check -- the sequences' file
func _file() -> String:
	return "res://worldframes.json"


# @port check -- what the counts are of
func _counted() -> String:
	return "the world's frames: %d of %d frames of the game's own loop, %d of %d sequences whole, %d with the stack's words, %d with the flash's%s" % [ok, n, whole, seqs, lefts, lows,
		("" if pages_run == 0 else ", %d pages" % pages_run) + \
		("" if menus_run == 0 else ", %d menus word for word" % menus_run) + ("" if menus_shown == 0 else ", %d of their pictures" % menus_shown) + ("" if looks_run == 0 else ", %d looks at the pad at their blanks" % looks_run) + ("" if flashes_run == 0 else ", %d frames of a light" % flashes_run) + ("" if quits == 0 else ", %d of them QUIT GAME" % quits)
		+ ("" if cards_run == 0 else ", %d of them with a card" % cards_run)
		+ ("" if saves_run == 0 else ", %d saves byte for byte" % saves_run)]


# @port check -- the story's flags as the game's level came in with them
func _told(s: Dictionary) -> void:
	var told: PackedByteArray = str(s["told"]).hex_decode()
	for i in told.size():
		KFTalk.flags[i] = told[i]
	LOOT.clear_drop_counts()                   # the things made so far: none
	KFScenes.reset()
	LOOT.key_end[1] = -0x500
	KFAudio.get_audio().blanks = int(s["vblank"])      # the clock the loader reads


# @port check -- the options, the cursors and shop 0's stock as the game's run had them
func _menus_as(m: Dictionary) -> void:
	menu_why = ""
	var menu = world.get_node_or_null("UI/Menu")
	if m.is_empty() or menu == null:
		return
	var o: Array = (m["options"] as Array).map(func(v): return int(v))
	KFGame.sound = [o[0], o[1], o[6]]
	KFGame.display = [o[2], o[3], o[4], o[5], o[9]]
	var bound := KFPad.binding.duplicate()
	KFPad.apply(o[8], o[7])                     # and the confirm and the cancel of the scheme
	KFPad.binding = bound
	for i in 4:
		KFGame.cursors[i] = int(m["cursors"][i])
	KFGame.sell_cursor = int(m["cursors"][4])
	KFGame.shop0 = str(m["shop"]).hex_decode()


# A sequence that walks into another level goes on there (worldframe.py
# --only through): the port's own crossing carried out, its next world come
# in, and the frames after held as before.
# @port check -- objectcheck.gd's step, but for a world a crossing brings
func _process(dt: float) -> bool:
	if then.is_empty():
		return super._process(dt)
	if world == null and not start.is_empty():      # the last world gone, as the shell comes up between two games
		var ls := Node2D.new()
		root.add_child(ls)
		ls.set_script(LOADSCREEN)              # its _ready's title is not run, only what it answers
		_title_as(ls)
		ls.queue_free()
		start = {}
		return false
	if world == null:
		world = current_scene
		if world != null:
			world.process_mode = Node.PROCESS_MODE_DISABLED
			world.get_node("Player").hold_asked = _hold_asked
		return false
	var s := then
	then = {}
	level = int(s["level"])
	walked = true
	if s.has("begun"):                       # the new game's scene and the fades back, to their end
		var scene := world.get_node_or_null("Cutscene")
		var plays := scene != null and not scene.is_queued_for_deletion()
		var shows := str(scene.video.stream.resource_path) if plays and scene.video.stream != null else ""
		var asked: String = CROSSING.movie_path(int(s["begun"])) if int(s["begun"]) >= 0 else ""
		if start_why == "" and shows != asked:      # which scene game_main plays, or none
			start_why = "the scene before the first frame: the game \"%s\", the port \"%s\"" % [asked, shows]
		if plays:
			scene._finish()
		var cr = world.get_node("Crossing")
		while cr.scene_held or not (cr.fades as Array).is_empty() or cr.fade_then != "":
			cr._fading(1.0 / 15.0)
	if not cut.is_empty():                   # the frame that led here goes on
		_pump(world.get_node("Player"), world.get_node("Loot"), world.get_node("Actors"), cut[1], cut[2], int(cut[0]))
		_picture(world.get_node("Player"))   # its drawing, whose steps the frames after go on from
		cut = []
	_run(s)
	walked = false
	if world.get_parent() == root:           # one more crossing has it let go already
		root.remove_child(world)
		world.free()
	world = null
	return false


# The title's screen on the game's own words (read_overlay_arg2), over the same
# card, and the game its answer begins.
# @port check -- loadscreen.gd's block and menu, and what they answer
func _title_as(ls) -> void:
	ls._init_game()
	var menu := KFMenu.new()
	root.add_child(menu)
	KFMenu.load_data()
	var answer := []
	menu.open_title(int(start["choice"]), func(slot, f): answer.append_array([slot, f]))
	menu_why = ""
	_menu_whole(menu, start)
	start_why = menu_why
	if start_why == "" and (answer.is_empty() or int(answer[0]) != int(start["answer"])):
		start_why = "the title's answer: the game %d, the port %s" % [int(start["answer"]), str(answer.slice(0, 1))]
	menu.queue_free()
	ls._enter(int(start["answer"]), answer[1] if answer.size() > 1 else {})


# What a level walked into has to be as its frames begin, before anything of
# the game's is put into it.
# @port check -- what the frames after do not hold: rand, the things made, who is speaking, the flames, or "" when alike
func _walked_in(s: Dictionary, pl, an) -> String:
	if start_why != "":
		var why := start_why
		start_why = ""
		return why
	if KFGame.current_level() != level or int(pl._level()) != level:
		return "the level %d" % int(KFGame.level)
	if KFRand.next != int(s["seed"]):
		return "rand: the game's stands at 0x%x, the port's at 0x%x" % [int(s["seed"]), KFRand.next]
	var counts := [0x15E, 0x168, 0x172].map(func(k): return int(LOOT.counters[k]))
	if counts != (s["drops"] as Array).map(func(v): return int(v)):
		return "the things made so far: the game %s, the port %s" % [str(s["drops"]), str(counts)]
	if (KFTalk.speaker & 0xFF) != int(s["speaker"]):
		return "the speaker: the game %d, the port %d" % [int(s["speaker"]), KFTalk.speaker]
	if an.spawn_anywhere != (int(s["anywhere"]) != 0):
		return "spawn_anywhere: the game %d" % int(s["anywhere"])
	var pr = world.get_node_or_null("Props")
	var flames := [] if pr == null else [pr.clock] + (pr.table as Array).map(func(t): return int(t["frame"]))
	var want := (s["props"] as Array).map(func(v): return int(v))
	if pr != null and flames.slice(0, want.size()) != want.slice(0, flames.size()):
		return "the flames: the game %s, the port %s" % [str(want), str(flames)]
	if menu_why != "":                          # the load's own, of the frame that left
		return menu_why
	_save_as(pl, str(s["save"]).hex_decode())
	if menu_why != "":
		return "what a save would be: " + menu_why
	return ""


# The game's side of the sequence under way, a frame at a time: the player's
# block, the tables, the flags, the pack, the grid, the talkers' lines and the
# light table as its last frame left them, what it draws and what lies flat.
var side := {}


# @port check -- the world and the player put as a sequence of the game's begins, and what is otherwise already
func _set_out(s: Dictionary) -> String:
	KFGame.modal = false
	var pl = world.get_node("Player")
	var an = world.get_node("Actors")
	var fx = world.get_node("Effects")
	pl.hold_asked = _hold_asked
	var why := ""
	if walked:
		why = _walked_in(s, pl, an)
	else:
		_first_pass(s)
	for k in KFObjTable.COUNT if bool(s.get("woken", false)) else 0:
		if KFObjTable.u8(k, 4) == KFTeleports.OP:
			KFObjTable.put(k, 1, 1, 0x81)
			KFObjTable.put(k, 0x40, 1, 0)
	_side_of(s)
	if why == "":
		why = _differs(side["table"])
	if why != "":
		why = "level %d%s as it comes in: %s" % [level, " walked into," if walked else "", why]
	if not walked:
		_given(s, pl, an, side["fields"], side["block"], side["pack"])
		fx.m = (side["effects"] as PackedByteArray).duplicate()
		KFSeq.mem = (side["said"] as PackedByteArray).duplicate()
		if not KFLightTable.source.is_empty():      # the light every class is made from, which the sequence before may have moved
			KFLightTable.source = str(s["source"]).hex_decode()
		KFLightTable.moved = true
	floor_moved = true
	if why == "":
		why = _grid_differs(side["grid"], pl, an)
		if why != "":
			why = "level %d%s as it comes in: %s" % [level, " walked into," if walked else "", why]
	if s.has("tell"):                       # worldframe.py's `--only signal`
		_pulled(int(s["tell"]))
	stood = {}
	return why


# @port check -- the game's side as a sequence begins
func _side_of(s: Dictionary) -> void:
	side = {"wanted": {}, "lying": [], "grid": _grid_of(s)}      # what the game draws: [whose, slot] -> draw_model_plain's words
	for k in ["table", "pack", "block", "actors", "effects", "flags", "said", "look"]:
		side[k] = str(s[k]).hex_decode()
	side["fields"] = (world.get_node("Player").MEM + ST.FRAME_FIELDS).filter(func(e):
		return int(e[0]) >= KFPlayerBlock and int(e[0]) + int(e[1]) <= KFPlayerBlock + (side["block"] as PackedByteArray).size())


# @port check -- what a frame of the game's changed, onto its side as the last one left it
func _on(fr: Array) -> void:
	for e in [["block", 2], ["table", 3], ["actors", 4], ["effects", 5], ["flags", 6], ["pack", 7], ["grid", 11], ["said", 12], ["look", 18]]:
		_patch(side[e[0]], fr[e[1]])
	floor_moved = false
	for i in range(0, fr[11].size(), 2):
		floor_moved = floor_moved or int(fr[11][i]) % 10 != 2
	var wanted: Dictionary = side["wanted"]
	for d in fr[13]:
		if d[2] == null:
			wanted.erase("%s %d" % [str(d[0]), int(d[1])])
		else:
			wanted["%s %d" % [str(d[0]), int(d[1])]] = [str(d[0]), int(d[1]), (d[2] as Array).map(func(v): return int(v))]
	if fr[15] is Array:
		side["lying"] = fr[15]


# @port check -- what the port's frame has left against the game's: the player, the creatures, the flags, the pack, the objects, the floor and the effects
func _left_as(fr: Array) -> String:
	var pl = world.get_node("Player")
	var an = world.get_node("Actors")
	var fx = world.get_node("Effects")
	for e in side["fields"]:
		var want := ST._block_value(side["block"], int(e[0]) - KFPlayerBlock, int(e[1]), bool(e[2]))
		var got := ST._field(pl, e)
		if got != want:
			return "the player's 0x%x (%s %s): the game %d, the port %d" % [int(e[0]), str(e[3]), str(e[4]), want, got]
	var why := _creatures_awake(side["actors"], an)
	if why == "":
		var told := PackedByteArray(KFTalk.flags)
		told[KFTalk.SPEAKER_AT] = KFTalk.speaker & 0xFF      # script_speaker lies among them; the port keeps it apart
		why = _bytes_of("story flag", side["flags"], told)
	if why == "":
		why = _bytes_of("the talkers' lines", side["said"], KFSeq.mem)
	if why == "":
		why = _bytes_of("tile_look", side["look"], pl.coll.look)
	if why == "":
		why = _bytes_of("thing", side["pack"], PackedByteArray(pl.inventory.a + pl.inventory.b))
	if why == "":
		why = _differs(side["table"])
	if why == "":
		why = _grid_differs(side["grid"], pl, an)
	if why == "" and fx.m != side["effects"]:
		why = _effects(side["effects"], fx.m)
	if why == "" and not (fr[9] as Array).is_empty():
		lefts += 1
		why = _stack_words(fr[9], fx.left)
	return why


# @port check -- one sequence: the frames until the first that differs
func _run(s: Dictionary) -> bool:
	var why := _set_out(s)
	var pl = world.get_node("Player")
	var fx = world.get_node("Effects")
	var f := 0
	var unsure := false                     # a tornado has struck, or a flash's second one lives, by a word not worked out here (KFCollision.UNSAID)
	for fr in s["frames"]:
		n += 1
		if why == "":
			var stormy := _tornado(side["effects"])      # up as the frame began
			_on(fr)
			KFPad.now = int(fr[0])
			var au := KFAudio.get_audio()
			au.blanks = _blanks(s, fr, f)
			KFSound.asked = []
			pl._tick(Vector3.ZERO)
			flashes = fr[20] if fr.size() > 20 else []
			_pump(pl, world.get_node("Loot"), world.get_node("Actors"), fr[8], fr[10], int(fr[0]))
			if menu_why == "" and not flashes.is_empty():
				menu_why = "a light of %d frames more" % flashes.size()
			why = menu_why
			if why == "":
				why = _left_as(fr)
			for k in 3:
				var had := int(fx.low[k])
				var game = (fr[19] as Array)[k]
				if had == KFCollision.UNSAID:
					unsure = unsure or (stormy or _tornado(side["effects"]) if k > 0 else _second_flash(side["effects"]))
				elif why == "" and lows_held and (game != null or had != KFCollision.KEEP):
					lows += 1
					if game == null or had & 0xFFFFFFFF != int(game):
						why = "the stack at +0x%x: the game %s, the port %s" % [KFCollision.WORDS[k],
							"nothing" if game == null else "0x%x" % int(game), "nothing" if had == KFCollision.KEEP else "0x%x" % (had & 0xFFFFFFFF)]
			if why == "" and KFRand.next != int(fr[1]):
				why = "rand: the game's stands at 0x%x, the port's at 0x%x" % [int(fr[1]), KFRand.next]
			if why == "" and KFGame.modal:
				why = "the port holds the world, the game does not"
			if why == "" and KFAudio.get_audio().lib.seq_mask & ~1 != 0:   # the game opens the music alone
				why = "a second sequence open: the mask 0x%x" % KFAudio.get_audio().lib.seq_mask
			var drew := why == ""
			if drew:
				_draws_as(fr)
				_picture(pl)
				why = _pictured(side["wanted"], fr[14], pl, world.get_node("Actors"), fx)
			if why == "":
				why = _flat(side["lying"], pl)
			if why == "":
				why = _heard(fr[16], fr[17])
			KFSound.asked = null
			if why != "" and unsure:
				why = ""
				n -= 1
				s = {}                       # and what it leads to is not looked at
				break
			if why == "":
				ok += 1
			else:
				why = "%s: %s" % [_where(s, f), why]
				if _goes_on(why, fr, drew, side):
					why = ""
		f += 1
	var cr = world.get_node("Crossing")
	if s.is_empty():
		whole += 1
		return true
	if why == "" and s.has("start"):         # the game left there, and one begun on the title
		start = s["start"]
		then = s["then"]
		return true
	if why == "" and s.has("leaving"):       # a frame begun here and ended on the level it leads to
		KFPad.now = int(s["leaving"][0])
		KFAudio.get_audio().blanks = int(s["vblank"]) + 4 * (f + 1)
		pl._tick(Vector3.ZERO)
		_pump(pl, world.get_node("Loot"), world.get_node("Actors"), s["leaving"][1], s["leaving"][2], int(s["leaving"][0]))
		if KFCrossing.leaving:
			then = s["then"]
			cut = s["leaving"]
			return true
		why = "level %d, sequence %d frame %d: the game goes to level %d, the port stays" % [level, seqs - queue.size(), f, int(s["then"]["level"])]
	if why == "" and s.has("then"):          # the crossing's own place, once the frame is over
		if cr.asked.is_empty():
			why = "level %d, sequence %d: the game goes to level %d, the port stays" % [level, seqs - queue.size(), int(s["then"]["level"])]
		else:
			cr._process(0.0)
			then = s["then"]
			return true
	if why == "":
		whole += 1
		return true
	while s.has("then"):                     # and the frames it never came to
		s = s["then"]
		n += (s["frames"] as Array).size()
	if first == "" or OS.get_environment("KF_EACH") != "":
		first += ("" if first == "" else "\n    ") + why
	return false


# @port check -- the objects' first pass whole, as objectcheck.gd's: the table before it is the loader's
func _first_pass(_s: Dictionary) -> void:
	world.get_node("Loot").objects_frame()


# @port check -- whether a frame drawn inside a hold is the port's too: worldframe.py stands in for the game's render_frame there
func _hold_asked() -> bool:
	return false


# @port check -- the vertical blanks so far as frame f's logic has them
func _blanks(s: Dictionary, _fr: Array, f: int) -> int:
	return int(s["vblank"]) + 4 * (f + 1)


# @port check -- what the picture of a frame goes by besides, for a check whose drawing has a clock of its own (recordcheck.gd)
func _draws_as(_fr: Array) -> void:
	pass


# @port check -- a frame's name in what is printed
func _where(s: Dictionary, f: int) -> String:
	return "level %d, weapon %d, sequence %d frame %d" % [level, int(s["weapon"]), seqs - queue.size(), f]


# @port check -- whether a sequence goes on past a difference, the port put where the game stands (recordcheck.gd)
func _goes_on(_why: String, _fr: Array, _drew: bool, _now: Dictionary) -> bool:
	return false


# @port check -- the player, the pack, the talks and the picture's clocks as the game's run began with them
func _given(s: Dictionary, pl, an, fields: Array, block: PackedByteArray, pack: PackedByteArray) -> void:
	KFGame.screen = [0xFF, 0, 0, 0]          # the last fade's colour, which a sequence before may have left
	var base := KFPlayerBlock
	var loot = world.get_node("Loot")
	KFAudio.get_audio().set_process(false)  # its blanks are counted here
	pl.inventory = KFItems.new()
	pl.inventory.a = pack.slice(0, 150)
	pl.inventory.b = pack.slice(150, 300)
	for e in pl.MEM_WORKED:
		if int(e[0]) >= base and int(e[0]) + int(e[1]) <= base + block.size():
			pl.mem_set(int(e[0]), ST._block_value(block, int(e[0]) - base, int(e[1]), bool(e[2])))
	for e in fields:
		ST._set_field(pl, e, ST._block_value(block, int(e[0]) - base, int(e[1]), bool(e[2])))
	KFPad.binding = PackedInt32Array((s["bind"] as Array).map(func(v): return int(v)))
	pl.character["spells"] = (s["spells"] as Array).map(func(v): return int(v))
	if s.has("base"):                       # the level states, the map's seen bits and what else a save holds
		var of := [KFLevelState.tables, KFLevelState.left, KFLevelState.epoch, KFLevelState.actor_parts]      # the level's own table, made as it came in
		KFLevelState.tables = {}
		KFLevelState.left = {}
		KFLevelState.actor_parts = {}
		KFCard.put(KFCard.restore(str(s["base"]).hex_decode()))
		KFLevelState.tables = of[0]
		KFLevelState.left = of[1]
		KFLevelState.epoch = of[2]
		KFLevelState.actor_parts = of[3]
		KFCard.loaded = null
	KFGame.block = KFCrossing.own_block(level, world.get_node("Crossing").trig)      # a sequence before may have asked for other music
	KFGame.level_change_busy = 0
	world.get_node("Sky").kept = -1
	KFMap.walked.fill(0)                    # the world's own first frames walked some
	KFGame.guide_require = str(s["guide"]).hex_decode()
	KFMap.seen = str(s["seen"]).hex_decode()      # and a sequence before may have opened the map
	KFRand.next = int(s["seed"])
	_menus_as(s.get("kept", {}))
	an.frame = 0
	KFTicks.flicker = 1
	KFTalk.states = {}                      # every conversation at its first line, and nobody's yet
	KFTalk.speaker = int(s["speaker"])
	loot.counters = {0x15E: int(s["drops"][0]), 0x168: int(s["drops"][1]), 0x172: int(s["drops"][2])}
	an.spawn_anywhere = int(s["anywhere"]) != 0
	_props_as(s["props"])
	for h in s.get("arms", []):             # a kind's behaviours as the tool laid them (--only maker)
		an.kinds[int(h[0])]["behaviours"][int(h[1])] = (h[2] as Array).map(func(v): return int(v))
	KFMessages.reset()
	var ball = world.get_node("UI/Compass")
	ball.yaw = 0
	ball.vel = 0
	world.get_node("Scroll").frames = 0
	var ear: Array = (s["ear"] as Array).map(func(v): return int(v))
	KFAudio.get_audio().listen(ear.slice(0, 3), ear.slice(4), int(ear[3]))
	pl.flying = false                       # on foot: F1's flight draws the whole terrain


# One frame of a light (sub_8005d948): what it is drawn under -- the look and
# the screen's fade -- as the game's own had them.
# object_signal over the table as it stands, a lever pulled somewhere.
# @port check -- KFUseItem.object_signal on every slot, what it moved put back
func _pulled(sig: int) -> void:
	var at := {"op": 4, "lock": 0x38, "b39": 0x39, "h3a": 0x3A, "b3d": 0x3D, "b3f": 0x3F, "state": 8}
	var objs := []
	for k in KFObjTable.COUNT:
		var o := {}
		for i in at:
			o[i] = KFObjTable.u16(k, at[i]) if i in ["state", "h3a"] else KFObjTable.u8(k, at[i])
		objs.append(o)
	var was := objs.duplicate(true)
	KFUseItem.object_signal({"objects": objs}, sig)
	for k in KFObjTable.COUNT:
		for i in at:
			if int(objs[k][i]) != int(was[k][i]):
				KFObjTable.put(k, at[i], 2 if i == "state" else 1, int(objs[k][i]))


# @port check -- flash_frame, a frame of it
func _flash_as(pl) -> void:
	flashes_run += 1
	var want: Array = flashes.pop_front() if not flashes.is_empty() else []
	var sum := HashingContext.new()
	sum.start(HashingContext.HASH_MD5)
	sum.update(pl.coll.look)
	var got := [sum.finish().hex_encode()] + KFGame.screen
	if menu_why == "" and str(got) != str(want.map(func(v): return int(v) if v is float else v)):
		menu_why = "a light's frame: the game %s, the port %s" % [str(want), str(got)]


# A hold's own frames -- a thing's flight, a page, a fountain, a menu -- as the nodes
# run them, USE pressed now and then as the game's run had it, a page shut by
# what shut the game's (tools/worldframe.py page), and the rest of
# the frame it was inside.
# @port check -- loot.gd's and the page's frames until nothing holds, then the frame's end
func _pump(pl, loot, an, pages: Array, menus: Array, word: int) -> void:
	var doc = world.get_node_or_null("UI/Document")
	var menu = world.get_node_or_null("UI/Menu")
	var cr = world.get_node_or_null("Crossing")
	var at := 0
	var reads := 0                              # the pad's since a thing's flight began
	var flight := {}                            # the flight they are of: one may begin as another ends
	for i in 3000:
		if not KFCrossing.anew_due.is_empty():
			cr._process(0.0)
		if KFCrossing.leaving:                  # the next world's from here
			return
		if pl.held_at == 0 and not (KFGame.modal and pl._holds()):
			return
		if not KFGame.modal and not pl._holds():   # the scene's order: the player, the creatures, Loot, the crossing, the UI
			if pl.held_at < 2:
				KFPad.now = word                    # the controller reads the pad after the objects
			pl._tick(Vector3.ZERO)
			continue
		reads = 0 if loot.give.is_empty() else reads + 1 if is_same(loot.give, flight) else 1
		flight = loot.give
		KFPad.prev = KFPad.now
		KFPad.now = KFPad.binding[KFPad.USE] if reads % 60 == 58 else 0   # the flight reads it once before its first frame
		if doc != null and doc.is_open():       # shut as the game's run shut it: in the wait by that button, or its fade in
			KFPad.now = 0
			_page_whole(doc, pages[at] if at < pages.size() else [[], [], [-1, -1]])
			at += 1
		var end: Dictionary = menus[0] if not menus.is_empty() and menus[0] is Dictionary else {}
		if menu != null and str(menu.state).begins_with("save") and end.has("save"):   # what it would have written, and cancelled below
			_save_as(pl, str(end["save"]).hex_decode())
			menus.pop_front()
		if menu != null and str(menu.state) != "" and end.has("words") \
				and str(menu.state).begins_with("save") == (str(end["menu"]) == "save"):      # and not the pause menu's, opened behind the save's in one frame
			_menu_whole(menu, menus.pop_front())   # every screen of it on the game's own words
		elif menu != null and str(menu.state) == "main":   # the pause menu, answered as the game's was
			var thing := int(menus.pop_front()) if not menus.is_empty() else -1
			if thing & 0x1000 and thing > 0:
				pl.cast_from_menu(thing & 0xFFF)
				thing = -1
			if thing >= 0:
				menu._use(thing)
			else:
				menu._answer(-1)
		elif menu != null and str(menu.state) == "inn":
			menu._step(KFPad.menu_buttons[0 if int(menus.pop_front()) == 0 else 1])
		elif menu != null and str(menu.state) != "":   # a menu, cancelled as it comes up
			KFPad.now = 0 if i % 12 != 11 else KFPad.menu_buttons[1] if menu.state != "pause" else KFPad.binding[KFPad.PAUSE]
			KFPad.releasing = false
			menu._process(1.0 / 15.0)
		an._process(1.0 / 15.0)
		var lights := int(pl.light_frames)
		loot._process(1.0 / 15.0)
		if int(pl.light_frames) != lights:
			_flash_as(pl)
		var cap = world.get_node_or_null("Capture")
		if cap != null and cap.visible:         # a teleport's frames, at once
			cap._finish()
		if cr.scene_held:
			if cr.movie != null:                # to its end at once
				cr._movie_done()
			else:
				cr._fading(1.0 / 15.0)          # not _process: the new game's movie node is still there, never run


# A save point's menu up: what the save would be, byte for byte.
# @port check -- save_serialise's bytes against KFCard.serialise's over the port's state
func _save_as(pl, want: PackedByteArray) -> void:
	var got := PackedByteArray()
	got.resize(want.size())
	got = KFCard.serialise(KFCard.gathered(pl), got)
	saves_run += 1
	_rounded(want, got, AREA_AT)
	if want != got and OS.get_environment("KF_SAVE") != "":
		print("SAVE %d %s %s" % [level, want.hex_encode(), got.hex_encode()])
	if menu_why == "":
		menu_why = _bytes_of("save", want, got)


# A page that came up in the game's run: the port's given the words the game's
# read, one a look, until it is shut, and the frames each drew by their
# brightness.
# @port check -- one page, word for word
func _page_whole(doc, m: Array) -> void:
	var used := 0
	var drew := []
	var path: String = doc.page_path(int(m[2][0]), int(m[2][1]))
	if menu_why == "" and (doc.page == null or doc.page.resource_path != path):
		menu_why = "a page: the game's %s, the port's %s" % [path, "none" if doc.page == null else doc.page.resource_path]
	pages_run += 1
	for i in 200:
		if not doc.is_open():
			break
		var drawing: bool = doc.draws()
		if doc.step(int(m[0][used]) if used < m[0].size() else 0x8000 * (used % 2)):
			used += 1
		if drawing:
			drew.append(doc.shown)
	var want: Array = (m[1] as Array).map(func(v): return int(v))
	if menu_why == "" and (used != m[0].size() or drew != want):
		menu_why = "a page: the game read %d words and drew %s, the port %d and %s" % [m[0].size(), str(want), used, str(drew)]


# @port check -- what lies in the card's slot as a menu of the game's comes up, and what the BIOS says of it
func _card_as(m: Dictionary) -> void:
	KFCard.port_card = "user://framecheck%d.mcd" % OS.get_process_id()
	KFCard.event = int(m["event"])
	KFCard.lost = int(m.get("lost", 0))
	var out := FileAccess.open(KFCard.port_card, FileAccess.WRITE)
	out.store_buffer(_unpacked(str(m["card"])))
	out.close()


# A menu that came up in the game's run, tools/menuframe.py's: the port's
# menu that is up given the same words until it has gone, and what it
# sounded, the pages it opened and what it left held to the game's. LOAD and
# QUIT GAME are answered as if cancelled, as there; a word is two frames, a
# map's or a paper's one after its first.
# @port check -- one menu, word for word
func _menu_whole(menu, m: Dictionary) -> void:
	if m.has("styles") and menu_why == "":
		var ui = world.get_node("UI")
		for i in 2:
			var nd = ui.get_node(["Panel", "Compass"][i])
			nd._process(0.0)
			var was := 0 if not nd.visible else int(KFGame.display[i])
			if was != int(m["styles"][i]):
				menu_why = "the %s behind the menu \"%s\": the game's style %d, the port's %d" % [nd.name, menu.state, int(m["styles"][i]), was]
	if not (m.get("looks", []) as Array).is_empty():
		_menu_paced(menu, m)
		return
	var words: Array = m["words"]
	var heard := [] if str(m["menu"]) in ["save", "title"] else [0xC]      # the opening's own, played as it came up; the save's comes after its card
	var pages := []
	var used := 0
	var was := ""
	var was_mode := ""                          # and whether its question is up
	menu_stood = []
	menu_still = false
	menu_lost = false
	var lines := 0                              # of CONVERSATION's reads, those noted
	var boxes := []
	if m.has("card"):
		_card_as(m)
	if m.has("pulse"):                          # where the last menu's frames left them
		menu.look["pulse"] = int(m["pulse"][0])
		menu.look["pulse2"] = int(m["pulse"][1])
		menu.moved = int(m["pulse"][2]) == 0
	if m.has("model"):                          # the turning model's words as they stood
		KFMenuModel.shown = int(m["model"][0]) if m["model"][0] != null else -1
		KFMenuModel.m = str(m["model"][1]).hex_decode()
		if str(menu.state) == "sage" and int(menu.sage["count"]) > 0:      # picked as it opened
			MENU.model_pick(int(menu.sage["ids"][int(menu.sage["sel"])]))
	while str(menu.state) != "":
		var up := str(menu.state)
		if up != was and up in ["title_probe", "title_box", "load_probe", "loading", "load_box", "save_probe", "saving", "save_box"]:
			boxes.append("probe" if up.ends_with("probe") else str(menu.save_box) if up == "save_box" else str(menu.title_box) if up == "title_box"
				else "load_failed %d" % int(menu.load_answer) if up == "load_box" else up)
		if m.has("card") and up in ["title_probe", "load_probe", "loading", "save_probe", "saving"]:      # the card's own time, no word read
			was = up
			if m.has("shown"):
				menu_stood = _menu_after(menu)
				menu_lost = true
			menu._step(0)
			heard += menu.heard
			menu.heard.clear()
			continue
		if up == "please_wait":                     # QUIT GAME's, to its last time round; what goes then is the game
			for i in 2:
				menu.pulse_step()
			if menu_why == "" and m.has("quit") and not _same_lines(_menu_lines(menu), m["quit"]):
				menu_why = "a menu's picture, the last \"please wait\""
			if int(menu.wait_left) > 1:
				menu._step(0)
				heard += menu.heard
				menu.heard.clear()
				continue
			heard.append(["music", maxi(int(menu.wait_volume) - 1, 0), maxi(int(menu.wait_volume) - 1, 0)])
			menu._answer(-1)
			quits += 1
			break
		if up == "load_probe":
			heard.append("load")
			menu._set_music_pause(false)
			menu.state = "system"
			continue
		var frames := 2 if up != was or not up in MENU.EVERY_FRAME else 1
		var mode := up + str({"shop_list": menu.stall, "storage_list": menu.stash, "smith": menu.smith}.get(up, {}).get("asking" if up == "smith" else "mode", 0))
		var anew := mode != was_mode
		was_mode = mode
		if up != was:
			lines = 0
			match up:
				"guide":
					pages.append([6, int(menu.guide["entry"])])
				"map":
					pages.append([6, 0x2D1 + int(menu.map_st["level"])])
				"paper":
					pages.append([6, MENU.paper_entry(int(menu.paper_st["thing"]))])
				"key":
					pages.append([6, 0x2F1])
		was = up
		if up == "talk_records":
			for e in (menu.talk_st["reads"] as Array).slice(lines):
				pages.append([8, int(e)])
			lines = (menu.talk_st["reads"] as Array).size()
		if used >= words.size():
			break
		menu_before = [KFMenuModel.m.duplicate(), KFMenuModel.shown, menu.model_drawn]
		for i in frames:
			menu.pulse_step()
		if menu_why == "" and m.has("shown"):
			menu_why = _menu_shown(menu, up, used, m["shown"][used], anew)
		menu._step(int(words[used]))
		menu_put = menu.moved
		if up == "main" or str(menu.state) == "main":
			menu.readout_test(int(words[used]) if up == "main" else 0)      # let go as a screen under it goes
		used += 1
		menu_gone = []
		if str(menu.state) != up and str(menu.state) != "" and m.has("shown"):      # the screen gone, with what its last word did to it
			var next := str(menu.state)
			var at := int(menu.look["pulse"])
			menu.state = str(menu.guide["back"]) if next == "guide" else up      # a paper's button that is the guide's: its list between them
			if menu.moved:
				menu.look["pulse"] = 0x2F
			menu_gone = _menu_after(menu)
			menu.state = next
			menu.look["pulse"] = at
		if OS.get_environment("KF_MENU") != "":
			print("MT %s 0x%x -> %s %s, the pulse 0x%x%s" % [up, int(words[used - 1]), str(menu.state), str(menu.heard), int(menu.look["pulse"]), " put back" if menu.moved else ""])
		heard += menu.heard
		menu.heard.clear()
	var ints := func(a: Array) -> Array:        # JSON's numbers
		return a.map(func(v): return int(v) if v is float else (v as Array).map(func(w): return int(w) if w is float else w) if v is Array else v)
	var o: Array = [int(KFGame.sound[0]), int(KFGame.sound[1])] + KFGame.display.slice(0, 4) \
		+ [int(KFGame.sound[2]), KFPad.action_type, KFPad.move_type, int(KFGame.display[4])]
	var shut := str(menu.state) == ""
	var kept := 8 if str(m["menu"]) != "title" else 6 if int(m["answer"]) < 0 else 3      # a save read has gone over the rest by now: _walked_in has the whole of it
	for e in [["the words read", words.size(), used if shut else -1], ["the sounds", ints.call(m["heard"]), heard],
			["the pages read", ints.call(m["pages"]), pages], ["the options", ints.call(m["options"]), o.map(func(v): return int(v))],
			["the bindings", ints.call(m["bind"]), Array(KFPad.binding)],
			["the cursors", ints.call(m["cursors"]), Array(KFGame.cursors) + [int(KFGame.sell_cursor)]],
			["shop 0's stock", str(m["shop"]), KFGame.shop0.hex_encode()],
			["the guide's table", str(m["guide"]), KFGame.guide_require.hex_encode()]].slice(0, kept):
		if menu_why == "" and str(e[1]) != str(e[2]):
			menu_why = "a menu of %d words, %s: the game %s, the port %s" % [words.size(), str(e[0]), str(e[1]), str(e[2])]
	if m.has("card"):
		if menu_why == "" and m.get("boxes", boxes) != boxes:
			menu_why = "the card's boxes: the game %s, the port %s" % [str(m.get("boxes")), str(boxes)]
		var spoilt := int(m.get("lost", 0)) > 3 and boxes.has("failed")      # the game's has the file made and never written
		if menu_why == "" and not spoilt:
			menu_why = _cards_alike(_unpacked(str(m["after"])), FileAccess.get_file_as_bytes(KFCard.port_card))
		DirAccess.remove_absolute(KFCard.port_card)
		cards_run += 1
	if not shut:
		menu._close()
	menus_run += 1


# A menu over buttons held and let go, a blank at a time: every blank at which
# the port's looks at the pad, the drain's looks and the reads, against the
# game's own three routines', and the chosen row's pulse there (tools/menuframe.py _paced), the port's own
# process run a blank a call.
# @port check -- one menu's looks at the pad, blank for blank
func _menu_paced(menu, m: Dictionary) -> void:
	var pad: Array = m["pad"]
	var want := []
	for l in m["looks"]:
		if str(l[1]) in ["d", "r"]:
			want.append([int(l[0]), str(l[1]), int(l[3])])
	var got := []
	var b := int(pad[0])
	var end := int(m["looks"][-1][0])
	menu.look["pulse"] = int(m["pulse"][0])
	menu.pad_screen = ""
	menu.acc = 0.0
	KFPad.latched = false
	while str(menu.state) != "" and b <= end + 12:      # after its last look a list's two VSync(4) too (menu.gd _ends)
		var i := b - int(pad[0]) + 1
		KFPad.now = int(pad[i]) if i > 0 and i < pad.size() else 0
		if KFPad.releasing:
			KFPad.releasing = KFPad.now != 0
			KFPad.now = 0
		if str(menu.state) == "load_probe":     # answered as cancelled there
			menu._set_music_pause(false)
			menu.pad_screen = "load"
			menu.state = "system"
		if str(menu.state) == "please_wait":    # QUIT GAME's
			menu._answer(-1)
			quits += 1
			break
		var up := str(menu.state)
		menu.pad_st["polled"] = false
		menu.pad_st["read"] = false
		var pulse := int(menu.look["pulse"])
		menu._process(1.0 / MENU.FRAME_HZ)
		if bool(menu.pad_st["polled"]):
			got.append([b, "d", pulse])
		if bool(menu.pad_st["read"]):
			got.append([b, "r", 0 if bool(menu.pad_st["put_back"]) else pulse])
		var k := got.size() - 1
		if menu_why == "" and k >= 0 and (k >= want.size() or str(got.slice(maxi(k - 1, 0))) != str(want.slice(maxi(k - 1, 0), k + 1))):
			menu_why = "a menu's looks at the pad, the %s at blank %d: the game %s, the port %s" % [up, b, str(want.slice(maxi(k - 2, 0), k + 3)), str(got.slice(maxi(k - 2, 0)))]
			break
		b += 1
	looks_run += got.size()
	if menu_why == "" and (got.size() != want.size() or str(menu.state) != ""):
		menu_why = "a menu's looks at the pad: the game %d, the port %d, %s" % [want.size(), got.size(), "up still" if str(menu.state) != "" else "gone"]
	KFPad.releasing = false
	if str(menu.state) != "":
		menu._close()
	menus_run += 1


# The screen as it stands before the word `k`, its sprites and quads in the
# order the GPU draws them, against the game's own frame (tools/menuframe.py
# picture, the lines or their sum). A screen that has just come up may read
# the pad before its first frame: the one before it stands then, some frames on;
# how many a box with nothing that pulses does not tell (`menu_still`), and the
# picture after it may be as much further. A list that moves and opens its
# guide in one word draws itself once more, moved.
# @port check -- a menu's picture at one word read
func _menu_shown(menu, up: String, k: int, want, anew: bool) -> String:
	var lines := _menu_lines(menu)
	var loose := menu_still
	var turned := menu_turned
	menu_still = false
	menus_shown += 1
	var alt := menu_alt
	menu_alt = []
	if _same_lines(lines, want):
		menu_stood = _menu_after(menu)
		return ""
	if menu_lost and up == "display":           # how long the card's boxes stood shows in the second pulse here alone
		var was := int(menu.look["pulse2"])
		for i in 0x60:
			menu.look["pulse2"] = i
			if _same_lines(_menu_lines(menu), want):
				menu_lost = false
				menu.look["pulse2"] = 0x5F - i   # or as bright on its way down: the next picture tells
				menu_alt = _menu_after(menu)
				menu.look["pulse2"] = i
				menu_stood = _menu_after(menu)
				return ""
		menu.look["pulse2"] = was
	for i in [1, 0, 2, 3, 4] if not alt.is_empty() else []:
		if _same_lines(alt[i], want) and not _same_lines(menu_stood[i], want):
			menu.look["pulse2"] = (0x5F - int(menu.look["pulse2"]) + 2 * i + 0x62) % 0x60
			if anew:
				_model_back(menu, i, turned)
			else:
				menu_stood = _menu_after(menu)
			return ""
	var on := _menu_after(menu, -2) if loose else []
	for i in on.size():
		if _same_lines(on[i], want):
			_menu_on(menu, 2 * i - 2)
			return ""
	for gone in [true, false] if menu_put else [false, true]:      # the pulse put back by the word that left it is the later
		var was: Array = menu_gone if gone else menu_stood
		for i in [1, 0, 2, 3, 4] if anew and not was.is_empty() else []:
			if _same_lines(was[i], want):
				if not gone:
					menu_still = menu_stood[0] == menu_stood[4]
				_menu_on(menu, 2 * i - 2)
				if gone and menu_put and i == 0:     # 0x2f is as bright as 0x30, one frame on
					menu.look["pulse"] = 0x30
				_model_back(menu, i, turned)     # and the new one's own frames are still to come
				return ""
	if OS.get_environment("KF_MENU") != "":     # both whole, to look at
		print("MP the game's\n%s\nMP the port's\n%s\nMP end" % [str(want) if want is String else "\n".join(want), "\n".join(lines)])
	if want is String:
		return "a menu's picture, the %s's, word %d" % [up, k]
	for i in maxi(lines.size(), (want as Array).size()):
		var a := lines[i] if i < lines.size() else "nothing"
		var b := str(want[i]) if i < (want as Array).size() else "nothing"
		if a != b:
			return "a menu's picture, the %s's, word %d%s, primitive %d of %d: the game %s, the port %s" % [up, k,
				" (come up)" if anew else "", i, (want as Array).size(), b, a]
	return ""


# @port check -- the turning model as the screen before left it, 2i frames of its own on, unless the word itself touched it
func _model_back(menu, i: int, turned: Array) -> void:
	var to: Array = menu_before
	if not turned.is_empty() and turned[0][0] == menu_before[0]:
		to = turned[i]
	KFMenuModel.m = (to[0] as PackedByteArray).duplicate()
	KFMenuModel.shown = to[1]
	menu.model_drawn = to[2]
	menu_stood = _menu_after(menu)


# @port check -- the pulses `n` frames further
func _menu_on(menu, n: int) -> void:
	for k in ["pulse", "pulse2"]:
		menu.look[k] = (int(menu.look[k]) + n + 0x60) % 0x60
	if menu.model_drawn:
		KFMenuModel.m.encode_u16(KFMenuModel.ANGLES + 2, _model_yaw(n))
	menu_stood = _menu_after(menu)


# @port check -- the screen two, four, six and eight frames on, the turning model with it
func _menu_after(menu, from := 0) -> Array:
	var was: Array = [menu.look["pulse"], menu.look["pulse2"], KFMenuModel.m.duplicate(), KFMenuModel.shown, menu.model_drawn]
	var out := []
	menu_turned = []
	if from != 0 and menu.model_drawn:
		KFMenuModel.m.encode_u16(KFMenuModel.ANGLES + 2, _model_yaw(from))
	for i in 5:
		menu.look["pulse"] = (int(was[0]) + from + 2 * i + 0x60) % 0x60
		menu.look["pulse2"] = (int(was[1]) + from + 2 * i + 0x60) % 0x60
		if i > 0:
			menu._model_frame()
			menu._model_frame()
		menu_turned.append([KFMenuModel.m.duplicate(), KFMenuModel.shown, menu.model_drawn])
		out.append(_menu_lines(menu))
	menu.look["pulse"] = was[0]
	menu.look["pulse2"] = was[1]
	KFMenuModel.m = was[2]
	KFMenuModel.shown = was[3]
	menu.model_drawn = was[4]
	return out


# @port check -- lines against the game's, its lines or their sum
static func _same_lines(lines: PackedStringArray, want) -> bool:
	return "\n".join(lines).md5_text().substr(0, 12) == want if want is String else Array(lines) == want


# @port check -- the menu's sprites and quads as tools/menuframe.py picture writes them
func _menu_lines(menu) -> PackedStringArray:
	menu._build()
	var lines := PackedStringArray()
	for e in MENU.order(menu.ot):
		var p: Dictionary = e[1]
		var v := [int(e[0])]
		if p["kind"] == "sprite":
			for f in ["x", "y", "w", "h", "u", "v", "clut", "rgb"]:
				v.append(int(p[f]))
			v.append(int(p["tpage"]) if p["tpage"] != null else 0)
		elif p["kind"] == "quad":
			for c in p["pts"] + p["uvs"]:
				v += [int(c[0]), int(c[1])]
			v += [int(p["clut"]), int(p["tpage"]), int(p["rgb"]), int(bool(p["semi"]))]
		else:
			continue
		lines.append(" ".join(PackedStringArray(v.map(func(i): return str(i)))))
	if menu.model_drawn:                        # the turning model: whose, where, its angles
		var w := KFMenuModel.m
		lines.append("model %d %d %d %d %d %d %d" % [KFMenuModel.shown, w.decode_s16(KFMenuModel.PLACE), w.decode_s16(KFMenuModel.PLACE + 2),
			w.decode_s16(KFMenuModel.PLACE + 4), w.decode_s16(KFMenuModel.ANGLES), w.decode_u16(KFMenuModel.ANGLES + 2), w.decode_s16(KFMenuModel.ANGLES + 4)])
	return lines


# @port check -- the turning model's yaw `n` frames on
static func _model_yaw(n: int) -> int:
	return (KFMenuModel.m.decode_u16(KFMenuModel.ANGLES + 2) + n * KFMenuModel.m.decode_s32(KFMenuModel.SPIN)) & 0xFFF


const AREA_AT := 0x108             # level_state in what save_serialise writes


# level_state_write copies a level's stream out of its stack by whole words:
# what the last holds past the stream is the stack's, where the port has 0.
# @port check -- such bytes of the levels' streams from `at` taken as the game's; true when there were any
static func _rounded(want: PackedByteArray, got: PackedByteArray, at: int) -> bool:
	var any := false
	for i in range(at, mini(at + KFLevelState.AREA_SIZE, mini(want.size(), got.size()))):
		if want[i] != got[i] and (i - at) & 3 != 0 and got.slice(i, at + ((i - at + 4) & ~3)).count(0) == 4 - ((i - at) & 3):
			got[i] = want[i]
			any = true
	return any


# @port check -- a card's image as tools/menuframe.py packed it
static func _unpacked(s: String) -> PackedByteArray:
	return Marshalls.base64_to_raw(s).decompress(KFCard.CARD_SIZE, FileAccess.COMPRESSION_DEFLATE)


# @port check -- two cards byte for byte, but for what a save's header keeps of the game's stack
static func _cards_alike(want: PackedByteArray, got: PackedByteArray) -> String:
	if want == got:
		return ""
	for b in range(1, 16):
		if got.size() == want.size() and got.decode_u32(b * KFCard.FRAME) == KFCard.FIRST \
				and got.decode_u32(b * KFCard.FRAME + 4) == KFCard.FILE_SIZE:      # another game's file is smaller, and a save may lie past it
			for r in KFCard.STACK_LEFT:
				for i in range(int(r[0]), int(r[1])):
					got[b * KFCard.BLOCK + i] = want[b * KFCard.BLOCK + i]
			if _rounded(want, got, b * KFCard.BLOCK + KFCard.DATA_AT + AREA_AT):      # and the sum over them
				for i in range(KFCard.SUM_AT, KFCard.SUM_AT + 4):
					got[b * KFCard.BLOCK + i] = want[b * KFCard.BLOCK + i]
	if OS.get_environment("KF_SAVE") != "":
		for i in want.size():
			if want[i] != got[i]:
				print("CARD 0x%x (0x%x): %x %x" % [i, i % KFCard.BLOCK, want[i], got[i]])
	return _bytes_of("the card", want, got)


# @port check -- what the frame asked to hear, call for call, and the listener's words after it
func _heard(want, ear: Array) -> String:
	var au := KFAudio.get_audio()
	var stands: Array = au.listener + [au.listener_layer] + au.listener_angles.slice(0, 3)
	if str(ear.map(func(v): return int(v))) != str(stands):
		return "the listener: the game %s, the port %s" % [str(ear), str(stands)]
	if not want is Array:      # a menu came up
		return ""
	var w := (want as Array).map(func(e): return str((e as Array).map(func(v): return int(v) if v is float else v)))
	var g := (KFSound.asked as Array).map(func(e): return str(e))
	if w == g:
		return ""
	return "the sounds: the game %s, the port %s" % [str(w), str(g)]


# The clocks of the zones and of the opcodes 0x12 and 0x16 too: the count is the game's here.
# @port check -- whether byte i of a record of opcode op is left out
func _spared(op: int, _typ: int, i: int) -> bool:
	return op == 0x62 and (i == 0x3A or i == 0x3B) or op == 0xE8 and (i == 0xA or i == 0xB)


# @port check -- the props' frames and clock as the game's run had them
func _props_as(p: Array) -> void:
	var pr = world.get_node_or_null("Props")
	if pr == null:
		return
	pr.clock = int(p[0])
	for i in mini(pr.table.size(), p.size() - 1):
		pr.table[i]["frame"] = int(p[i + 1])


# @port check -- the frame's picture: render_frame's steps, then the nodes as a rendered frame puts them
func _picture(pl) -> void:
	pl._aim()
	pl._to_godot()
	pl._see()
	pl._render_frame()
	for w in ["Actors", "Effects", "Props", "Doors", "Loot", "Sky", "Walk"]:
		var nd = world.get_node_or_null(w)
		if nd != null:
			nd._process(0.0)


# What the port's nodes show against what the game's render_walk drew: every
# model it asked draw_model_plain, draw_model_lit or draw_model_at_eye for
# standing in the picture where the words it handed put it, turned and scaled
# by them, and lit as they say; and nothing else shown.
# @port check -- the picture against the game's draw calls, or "" when alike
func _pictured(wanted: Dictionary, looked, pl, an, fx) -> String:
	var wk = world.get_node("Walk")
	var pr = world.get_node_or_null("Props")
	if looked is Array:
		var va: Array = pl.view_angles().map(func(v): return int(v) & 0xFFF)
		var sky = world.get_node("Sky")
		var got: Array = va + [int(sky.on), int(sky.view_byte)]
		var want: Array = (looked as Array).slice(0, 5).map(func(v): return int(v))
		for i in 3:
			want[i] &= 0xFFF
		if got != want:
			return "the view: the game %s, the port %s" % [str(want), str(got)]
		if KFView.frame.table.slice(0, 624).hex_encode() != str(looked[5]):
			var gt := str(looked[5]).hex_decode()
			var df := []
			for i in 624:
				var cx: int = KFView.frame.ox + i % 25
				var cz: int = KFView.frame.oz + i / 25
				if gt[i] != KFView.frame.table[i] and cx >= 0 and cx < 80 and cz >= 0 and cz < 80:   # off the grid the game's shades read what lies about it
					df.append("%d,%d %x/%x" % [i % 25, i / 25, gt[i], KFView.frame.table[i]])
			if not df.is_empty():
				return "the view's table, %d bytes: %s; state %d" % [df.size(), " ".join(df.slice(0, 20)), int(pl.pstate)]
		for m in [["creatures'", 6, an.marked], ["objects'", 7, wk.marked]]:
			if (m[2] as PackedByteArray).hex_encode() != str(looked[int(m[1])]):
				return "the %s marks for the banks: the game %s, the port %s" % [m[0], str(looked[int(m[1])]), (m[2] as PackedByteArray).hex_encode()]
	var tiled := _terrain(looked[8] if looked is Array else null, pl)
	if tiled != "":
		return tiled
	var cam: Node3D = pl.get_node("Camera")
	var eye := cam.global_transform.orthonormalized()
	var there := {}
	for k in an.nodes:
		if (an.nodes[k] as Node3D).is_visible_in_tree():
			there["actor %d" % k] = [an.nodes[k]]
	for k in wk.meshes:
		var on := []
		for m in wk.meshes[k]:
			if is_instance_valid(m) and (m as VisualInstance3D).is_visible_in_tree() and (m as VisualInstance3D).layers != 0:
				on.append(m)
		if not on.is_empty():
			there["object %d" % int(k)] = on
	for k in fx.nodes:
		if fx.nodes[k][0] != null and (fx.nodes[k][0] as Node3D).is_visible_in_tree():
			there["effect %d" % int(k)] = [fx.nodes[k][0]]
	for i in (pr.holders.size() if pr != null else 0):
		if (pr.holders[i] as Node3D).visible:
			there["prop %d" % i] = [pr.holders[i]]
	for k in wanted:
		var w: Array = wanted[k]
		var h: Array = w[2]
		if w[0] == "sky":
			if world.get_node("Sky").dome == null or world.get_node("Sky").dome.visible != world.get_node("Sky").drawn:      # level 25's is asked for and has no face the game draws
				return "%s is not in the picture" % k
			continue
		if h.size() > 11 and (h.slice(9, 12) as Array).has(0) and not there.has(k):
			continue                                # no size on an axis: nothing to see
		if not there.has(k):
			return "%s, model %d, is not in the picture: %s" % [k, int(h[1]), str(h)]
		var b: Basis = LOOT.game_basis(int(h[6]) & 0xFFF, int(h[7]) & 0xFFF, int(h[8]) & 0xFFF).scaled_local(
			Vector3(h[9], h[10], h[11]) / 4096.0)
		var at := Vector3(h[3], -int(h[4]), -int(h[5])) / 1000.0
		var t := Transform3D(b, at)
		match int(h[12]):
			1:
				t.basis = eye.basis * b
			2:
				t.basis = FX.hand_basis(eye.basis, int(pl.view_angles()[0])) * b
			3:
				t = FX.on_pane(eye * t, eye)
		var lit := "" if w[0] == "prop" else _lit(there[k], h, pl)
		if lit == "":
			lit = _object_and_rate(there[k], h, w)
		if lit != "":
			return "%s, model %d, %s; its words %s" % [k, int(h[1]), lit, str(h.slice(0, 19))]
		if h.size() < 38 or is_zero_approx(t.basis.determinant()):
			continue
		var why := _stands(k, there[k], t, h.slice(19), int(h[12]) == 3)
		if why != "":
			return "%s, model %d, stands otherwise: %s; its words %s" % [k, int(h[1]), why, str(h.slice(0, 19))]
	var dome = world.get_node("Sky").dome
	if dome != null and dome.visible and not wanted.values().any(func(w): return w[0] == "sky"):
		return "the sky is in the picture, the game draws none"
	for k in there:
		if not wanted.has(k):
			return "%s is in the picture, the game draws none" % k
	return ""


# What the frame draws flat, packet for packet: the game's own of the hand,
# the panel, the banner, the compass and what goes over the screen, in the
# order its GPU draws them, against the port's nodes in the order Godot does --
# the canvas layers from the least, and in one the tree's order. Each is made
# of what its node has: the place and the size off the rectangle, the corner of
# the page off its region, the colour off its modulate, the rate off its blend.
# @port check -- the flat packets, or "" when alike
func _flat(want: Array, pl) -> String:
	var held = pl.get_node("Camera/Held")
	held._process(0.0)
	var up := []
	for w in held.nodes:
		if (held.nodes[w] as Node3D).visible:
			up = [int(w), int(pl.wstate["clock"]), int(pl.wstate.get("phase", 0))]
	if (want[0] as Array).map(func(v): return int(v)) != up:
		return "the hand: the game %s, the port %s" % [want[0], up]
	var ball = world.get_node("UI/Compass")
	if (want[1] as Array).map(func(v): return int(v)) != [ball.yaw, ball.vel, world.get_node("Scroll").frames]:
		return "the compass's yaw and speed, the water's row: the game %s, the port %s" % [want[1],
			[ball.yaw, ball.vel, world.get_node("Scroll").frames]]
	var theirs := []
	for p in want.slice(2):
		var q := []
		if p.size() == 7:                   # a face: a rectangle over the screen, or one of the ball's
			var at: Array = (p[1] as Array).map(func(v): return int(v))
			if int(p[3]) == 0x7A8D:
				if int(p[5]) == 0 or at[1] >= 240:   # the water's, at the very back: the world environment's colour; a plane under the screen's foot
					continue
				q = ["over", at[0], at[1], at[6] - at[0], at[7] - at[1], (int(p[4]) >> 5) & 3]
				for i in 3:                     # its texel -- white, red, blue or green -- under the colour
					var t: int = TEXELS["%d %d" % [int(p[2][0]), int(p[2][1])]][i]
					q.append(mini(248, (t * ((int(p[6][0]) >> (8 * i)) & 0xFF)) >> 4))
			else:
				q = ["ball", at, (p[2] as Array).map(func(v): return int(v)), int(p[3]), int(p[4]),
					(p[6] as Array).map(func(v): return int(v))]
		elif int(p[3]) == 0 or int(p[10]) == 0:   # a meter with nothing in it; a banner not yet lit, adding and taking nothing
			continue
		else:
			q = ["sprite"] + (p.slice(1, 8) as Array).map(func(v): return int(v)) + [int(p[9]), int(p[10])]
		theirs.append(q)
	var ours := _flat_nodes(pl)
	for i in maxi(theirs.size(), ours.size()):
		var a = theirs[i] if i < theirs.size() else null
		var b = ours[i] if i < ours.size() else null
		if str(a) != str(b):
			return "drawn flat, %d: the game %s, the port %s" % [i, str(a), str(b)]
	return ""


# @port check -- what _flat holds, out of the port's nodes
func _flat_nodes(pl) -> Array:
	var ui = world.get_node("UI")
	for nd in ["Panel", "Compass", "Messages"]:
		ui.get_node(nd)._process(0.0)
	pl._plane_tints()
	pl._screen()
	var layers := []                        # the canvas layers of the player's, as Godot stacks them, and the scene's own
	for c in pl.get_children() + [ui]:
		if c is CanvasLayer and c.visible:
			layers.append([c.layer, c.get_index(), c])
	layers.sort_custom(func(a, b): return a[0] < b[0] or a[0] == b[0] and a[1] < b[1])
	var out := []
	for l in layers:
		for nd in l[2].get_children():
			if nd is CanvasItem and not nd.visible:
				continue
			if nd is ColorRect and nd.anchor_top >= 1.0:
				continue
			if nd is ColorRect:
				var rate: int = {CanvasItemMaterial.BLEND_MODE_MIX: 0, CanvasItemMaterial.BLEND_MODE_ADD: 1,
					CanvasItemMaterial.BLEND_MODE_SUB: 2}[nd.material.blend_mode]
				if rate == 1 and nd.color.a < 0.5:
					rate = 3
				out.append(["over", 0, roundi(nd.anchor_top * 240.0), 320, roundi((nd.anchor_bottom - nd.anchor_top) * 240.0),
					rate, roundi(nd.color.r * 248.0), roundi(nd.color.g * 248.0), roundi(nd.color.b * 248.0)])
			elif nd.name == "Panel":
				var k: float = nd.get_viewport_rect().size.y / 240.0
				for r in nd.sprites:            # in the order _switch made the nodes
					var s: Dictionary = nd.sprites[r]
					var n: TextureRect = nd.rects[r][0]
					if n.visible:
						out.append(_sprite_of(n, 0.0, k, int(s["clut"]), [CanvasItemMaterial.BLEND_MODE_MIX,
							CanvasItemMaterial.BLEND_MODE_ADD].find(nd.rects[r][1].material.blend_mode) * 3))
			elif nd.name == "Messages":
				var size: Vector2 = nd.get_viewport_rect().size
				var k := size.y / 240.0
				for n in nd.get_children():
					if n.visible:
						out.append(_sprite_of(n, (size.x - 320.0 * k) * 0.5, k, 0x7804,
							2 if n.material.blend_mode == CanvasItemMaterial.BLEND_MODE_SUB else 1))
			elif nd.name == "Compass" and not nd.rec.is_empty():
				for f in nd.faces():
					var at := []
					var uv := []
					for i in f[1].size():
						at.append_array([f[1][i].x, f[1][i].y])
						uv.append_array([int(f[3]["uv"][i][0]), int(f[3]["uv"][i][1])])
					out.append(["ball", at, uv, int(f[3]["page"][1]), int(f[3]["page"][0]),
						f[2].map(func(c): return c[0] | c[1] << 8 | c[2] << 16)])
	return out


# @port check -- a rectangle of the port's as the sprite's packet it stands for
static func _sprite_of(n: TextureRect, left: float, k: float, clut: int, rate: int) -> Array:
	var at: Rect2 = (n.texture as AtlasTexture).region
	var c := roundi(n.modulate.r * 128.0)
	return ["sprite", roundi((n.position.x - left) / k), roundi(n.position.y / k), roundi(n.size.x / k), roundi(n.size.y / k),
		int(at.position.x), int(at.position.y), clut, rate, c * 0x10101]


# The terrain: the cells the game's draw_terrain hands draw_tile, `want` how
# many and a sum of which, against those of godot/terrain.gd -- off the
# level's mesh, whose four bytes a cell are then what the grid has there now,
# or a node of its own with them -- and nothing more than those.
# @port check -- the cells drawn and the tiles in them, or "" when alike
func _terrain(want, pl) -> String:
	var sc = world.get_node("Scroll")
	sc._process(0.0)
	var t = sc.terrain
	if tiles_of != level:
		tiles_of = level
		var alike := _tiles_alike(t)
		if alike != "":
			return alike
	var v = KFView.frame
	var g := KFGrid.bytes
	var n := 0
	var sum := 0
	var off := 0                            # tiles with nothing in them
	for i in 625:
		if v.table[i] & 2 == 0:
			continue
		var cx: int = v.ox + i % 25
		var cz: int = v.oz + i / 25
		if cx < 0 or cx >= 80 or cz < 0 or cz >= 80:
			continue
		var c := cz * 80 + cx
		for half in 2:
			var o := 10 * c + 5 * half
			if g[o] >= 0xF0:
				continue
			n += 1
			sum = (sum + (o + 1) * (o % 977 + 1)) & 0x7FFFFFFF
			var now := [int(g[o]), int(g[o + 1]), g[o + 2] & 3, g[o + 4] & 0x3F]
			var by := []
			var nd = t.own.get(2 * c + half)
			if nd != null and nd[0].visible:
				by = nd[1]
			if half == 1 and t.drawn[c]:
				if not by.is_empty():
					return "cell (%d, %d): drawn twice" % [cx, cz]
				by = Array(t.built.slice(4 * c, 4 * c + 4))
				if (int(t.drawn[c]) == 255) != (v.table[i] & 4 != 0):
					return "cell (%d, %d): the near walker's or the far one's, the other way" % [cx, cz]
			if by.is_empty() and t.tiles.has(-1) and not t.tiles.has(now[0]):
				off += 1
			elif by != now:
				return "cell (%d, %d): the game draws %s, the port %s" % [cx, cz, now, by]
	var shown: int = t.drawn.size() - t.drawn.count(0)
	for k in t.own:
		if t.own[k][0].visible:
			shown += 1
	if shown != n - off:
		return "the terrain: %d tiles to draw, the port draws %d" % [n - off, shown]
	if want != null and [n, sum] != [int(want[0]), int(want[1])]:
		return "the terrain: the game draws %d cells, the port %d, or others" % [int(want[0]), n]
	return ""


# A tile by itself against the same tile in the level's mesh: every tile,
# turn and class the grid has as the loader leaves it, put where its first
# cell is, has that cell's vertices there -- place, picture and the normal the
# light is asked with -- and its light, worked out as the shader does off the
# node's parameters, is the vertex colour the level was built with; and the
# mesh's vertices name the cell, the class and the turn the shader looks up.
# @port check -- godot/terrain.gd's nodes against its mesh, or "" when alike
func _tiles_alike(t) -> String:
	var by_cell := {}                       # [cell, page] -> its vertices: [place, picture, normal, colour, custom]
	for mi in world.get_node("Level").find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var a: Array = mi.mesh.surface_get_arrays(s)
			var page: String = mi.mesh.surface_get_material(s).resource_name
			var cu = a[Mesh.ARRAY_CUSTOM0]
			for i in a[Mesh.ARRAY_INDEX]:
				var k := [int(cu[4 * i]), page]
				if not by_cell.has(k):
					by_cell[k] = []
				by_cell[k].append([a[Mesh.ARRAY_VERTEX][i], a[Mesh.ARRAY_TEX_UV][i], a[Mesh.ARRAY_NORMAL][i],
					a[Mesh.ARRAY_COLOR][i], [int(cu[4 * i + 1]) >> 2, int(cu[4 * i + 1]) & 3]])
	var kinds := {}
	for c in 6400:
		var kind := [int(t.built[4 * c]), int(t.built[4 * c + 2]), int(t.built[4 * c + 3])]
		if kind[0] < 0xF0 and not kinds.has(kind):
			kinds[kind] = c
	var first: bool = KFLightTable.gen <= 1     # the level's looks still as it was built
	for kind in kinds:
		var c: int = kinds[kind]
		if not t._own(-1, kind[0], int(t.built[4 * c + 1]), kind[1], kind[2]):
			return "tile 0x%x is not among tiles%02d.gltf's" % [kind[0], level]
		var nd: MeshInstance3D = t.own[-1][0]
		var there: Transform3D = t.place(c % 80, c / 80, int(t.built[4 * c + 1]), kind[1])
		var pages := 0
		for k in by_cell:
			pages += 1 if k[0] == c else 0
		if pages != nd.mesh.get_surface_count():
			return "tile 0x%x: %d pages by itself, %d in the level" % [kind[0], nd.mesh.get_surface_count(), pages]
		for s in nd.mesh.get_surface_count():
			var a: Array = nd.mesh.surface_get_arrays(s)
			var w = by_cell.get([c, nd.mesh.surface_get_material(s).resource_name])
			if w == null or w.size() != a[Mesh.ARRAY_INDEX].size():
				return "tile 0x%x: not the level's triangles" % kind[0]
			for j in w.size():
				var i: int = a[Mesh.ARRAY_INDEX][j]
				if (there * a[Mesh.ARRAY_VERTEX][i] - w[j][0]).length() > 0.0005 \
						or (a[Mesh.ARRAY_TEX_UV][i] - w[j][1]).length() > 0.0005 \
						or (a[Mesh.ARRAY_NORMAL][i] - w[j][2]).length() > 0.001 or w[j][4] != [kind[2], kind[1]]:
					return "tile 0x%x, class %d, turn %d: vertex %d is not the level's" % [kind[0], kind[2], kind[1], j]
				if first:
					var lit := _lit_as_shader(nd, a[Mesh.ARRAY_NORMAL][i])
					var c4: Color = w[j][3]
					if absf(sqrt(minf(lit.x, 4.0) / 4.0) - c4.r) > 0.004 or absf(sqrt(minf(lit.y, 4.0) / 4.0) - c4.g) > 0.004 \
							or absf(sqrt(minf(lit.z, 4.0) / 4.0) - c4.b) > 0.004:
						return "tile 0x%x, class %d, turn %d: lit %s, built %s" % [kind[0], kind[2], kind[1], lit, c4]
	if t.own.has(-1):
		t.own[-1][0].free()
		t.own.erase(-1)
	tiles_seen += kinds.size()
	return ""


var tiles_seen := 0


# @port check -- a face's light as godot/scroll.gd's shader makes it of a node's parameters
static func _lit_as_shader(nd: MeshInstance3D, nrm: Vector3) -> Vector3:
	var n := Vector3(nrm.x, -nrm.y, -nrm.z) * 4096.0
	var ir := Vector3.ZERO
	var out := Vector3.ZERO
	for r in 3:
		ir[r] = clampf(floorf((nd.get_instance_shader_parameter("lm%d" % r) as Vector3).dot(n) / 4096.0), 0.0, 32767.0)
	for r in 3:
		out[r] = maxf(0.0, floorf(((nd.get_instance_shader_parameter("bkl") as Vector3)[r] * 4096.0
			+ (nd.get_instance_shader_parameter("cm%d" % r) as Vector3).dot(ir)) / 4096.0) / 4096.0)
	return out


# The light and the blend a drawn node has against what the game's words make
# of them: the cell's class at the floor handed on -- record 0's for
# draw_model_lit, the eye's cell's where no matrix is handed -- blended
# toward the second class, the light turned by the three angles as handed
# (KFLight.model_light, verified).
# @port check -- a drawn node's instance parameters, or "" when alike
func _lit(nodes: Array, h: Array, pl) -> String:
	var c: KFCollision = pl.coll
	var cls := 0
	if int(h[0]) == 0:
		cls = KFLight.cell_class(c, pl.gx, pl.gz, 1 if int(pl.layer) == 0 else 2) if int(h[12]) == 3 \
			else KFLight.cell_class(c, int(h[3]), int(h[5]), int(h[2]))
	var l := KFLight.model_light(c.look, cls, int(h[15]), int(h[16]), KFLight.matrix_from_angles(c, int(h[6]), int(h[7]), int(h[8])))
	if int(h[0]) == 1:
		l = KFLight.unfogged(l)
	var want := {"lm0": Vector3(l[0][0], l[0][1], l[0][2]), "lm1": Vector3(l[0][3], l[0][4], l[0][5]), "lm2": Vector3(l[0][6], l[0][7], l[0][8]),
		"cm0": Vector3(l[1][0], l[1][1], l[1][2]), "cm1": Vector3(l[1][3], l[1][4], l[1][5]), "cm2": Vector3(l[1][6], l[1][7], l[1][8]),
		"bkl": Vector3(l[2][0], l[2][1], l[2][2]), "fogl": Vector2(l[3][0], l[3][1])}
	for nd in nodes:
		for mi in [nd] + nd.find_children("*", "MeshInstance3D", true, false):
			if mi is MeshInstance3D and (mi as MeshInstance3D).is_visible_in_tree():
				for p in want:
					var got = (mi as MeshInstance3D).get_instance_shader_parameter(p)
					if got != want[p]:
						return "lit otherwise, %s: the game %s, the port %s" % [p, str(want[p]), str(got)]
	return ""


# @port check -- which of a model's objects the node shows, and the blend it is drawn at, or "" when alike
func _object_and_rate(nodes: Array, h: Array, w: Array) -> String:
	if str(w[0]) in ["prop", "effect"]:         # their objects are a node each: a flame's frames, a spark's two
		var n := (nodes[0] as Node).get_child_count()
		for i in n:
			if ((nodes[0] as Node).get_child(i) as Node3D).visible != (i == FX.object_of(int(h[13]), n)):
				return "another object shown: the game's 0x%x, the port's child %d otherwise" % [int(h[13]), i]
	var rate := KFLight.semi_rate(int(h[17]) & 0x7F)
	var own := rate                             # a prop's is baked
	match str(w[0]):
		"actor":
			own = int(world.get_node("Actors").lit[int(w[1])][3])
		"object":
			own = int(world.get_node("Walk").rates.get(int(w[1]), -1))
		"effect":
			own = int(world.get_node("Effects").lit[int(w[1])][3])
	return "" if own == rate else "blended otherwise: the game at %d, the port at %d" % [rate, own]


# How far the node's vertices go along seven ways of the model's own axes --
# taken back out of the world by the transform the game's words make -- held
# to the least and the most of the model's own there, posed as those words
# have it (tools/worldframe.py _extent): a node out of its place, turned or
# scaled otherwise, of another model or in another pose, does not fill them.
# @port check -- a drawn node's meshes against the model where the game draws it, or "" when alike
func _stands(k: String, nodes: Array, t: Transform3D, want: Array, flat := false) -> String:
	var key := [t, want]
	for nd in nodes:
		for mi in [nd] + nd.find_children("*", "MeshInstance3D", true, false):
			if mi is MeshInstance3D and (mi as MeshInstance3D).is_visible_in_tree():
				key.append_array([mi, (mi as MeshInstance3D).global_transform, (mi as MeshInstance3D).mesh,
					_pose_of(k)])
	if stood.get(k) == key:
		return ""
	var got := []
	var tris := 0
	var way := [0.0, 0.0, 0.0, 0.0]
	var inv := t.affine_inverse()
	for i in range(2, key.size(), 4):
		var to: Transform3D = Transform3D(Basis(Vector3(1000, 0, 0), Vector3(0, -1000, 0), Vector3(0, 0, -1000)), Vector3.ZERO) * inv * (key[i + 1] as Transform3D)
		var mesh: Mesh = key[i + 2]
		for s in (mesh.get_surface_count() if mesh != null else 0):
			var ar := mesh.surface_get_arrays(s)
			var ix = ar[Mesh.ARRAY_INDEX]
			tris += (ix.size() if ix != null and ix.size() > 0 else (ar[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
			if not _one_sided(key[i], s):
				return "both sides of its faces drawn"
			var at: PackedVector3Array = to * (ar[Mesh.ARRAY_VERTEX] as PackedVector3Array)
			var turn := PackedInt32Array(range(at.size())) if ix == null or ix.size() == 0 else ix as PackedInt32Array
			for j in range(0, turn.size() - 2, 3):      # which way round, as Godot's front goes: clockwise, the game's
				var a: Vector3 = at[turn[j]]
				var cr: Vector3 = (at[turn[j + 1]] - a).cross(at[turn[j + 2]] - a)
				way = [way[0] + cr.x, way[1] + cr.y, way[2] + cr.z, way[3] + a.dot(cr)]
			for v in at:
				var along := [v.x, v.y, v.z, v.x + v.y + v.z, v.x + v.y - v.z, v.x - v.y + v.z, -v.x + v.y + v.z]
				if got.is_empty():
					for a in along:
						got.append_array([a, a])
				for j in 7:
					got[2 * j] = minf(got[2 * j], along[j])
					got[2 * j + 1] = maxf(got[2 * j + 1], along[j])
	if got.is_empty():
		return "no vertices"
	for j in 4 if flat else 14:              # laid on the screen it has no depth
		if absf(got[j] - float(want[j])) > 6.0:
			return "along %d the game goes to %d, the port to %.1f" % [j, int(want[j]), got[j]]
	if tris != int(want[14]):
		return "the game draws %d triangles, the port %d" % [int(want[14]), tris]
	var most := maxf(absf(float(want[1]) - float(want[0])), maxf(float(want[3]) - float(want[2]), float(want[5]) - float(want[4]))) + 100.0
	for j in [2] if flat else range(4):
		if absf(way[j] - float(want[15 + j])) > most * (most if j == 3 else 1.0) * 4.0 * sqrt(float(tris)) + absf(float(want[15 + j])) * 0.02:
			return "its faces go round otherwise, %d: the game %d, the port %.0f" % [j, int(want[15 + j]), way[j]]
	stood[k] = key
	return ""


# @port check -- whether a surface is drawn from its front alone, as the game's NCLIP has it
func _one_sided(mi: MeshInstance3D, s: int) -> bool:
	var m = mi.get_active_material(s)
	if m is BaseMaterial3D:
		return (m as BaseMaterial3D).cull_mode == BaseMaterial3D.CULL_BACK
	return m is ShaderMaterial and "cull_back" in (m as ShaderMaterial).shader.code


# @port check -- what the port last posed a skin at, for _stands to know it moved
func _pose_of(k: String) -> String:
	var sk = null
	if k.begins_with("actor"):
		sk = world.get_node("Actors").skins.get(int(k.substr(6)))
	elif k.begins_with("effect"):
		var e = world.get_node("Effects").skins.get(int(k.substr(7)))
		sk = e[1] if e != null else null
	return "" if sk == null else "%d %d" % [int(sk["anim"]), int(sk["clock"])]


const KFPlayerBlock := 0x801B24E0


# @port check -- [index, byte, ...] into a block
static func _patch(b: PackedByteArray, ch: Array) -> void:
	for i in range(0, ch.size(), 2):
		b[int(ch[i])] = int(ch[i + 1])


# @port check -- the first byte that differs of two rows of them
static func _bytes_of(what: String, want: PackedByteArray, got: PackedByteArray) -> String:
	for i in mini(want.size(), got.size()):
		if want[i] != got[i]:
			return "%s 0x%x: the game 0x%x, the port 0x%x" % [what, i, want[i], got[i]]
	return "" if got.size() >= want.size() else "%s: %d of them, the port %d" % [what, want.size(), got.size()]


# @port check -- the category and the state of every slot, every field of one awake
func _creatures_awake(b: PackedByteArray, an) -> String:
	for k in 200:
		var a = an.actors[k]
		var o := 0x88 * k
		if a == null:
			if int(b[o]) == 5:              # made by a volley
				return "creature %d: the game has made one of kind %d, the port none" % [k, int(b[o + 2])]
			continue
		var up: bool = int(b[o]) != 0xFF and int(b[o + 9]) == 1
		if int(b[o]) != int(a["cat"]) & 0xFF:
			return "creature %d's category: the game %d, the port %d" % [k, int(b[o]), int(a["cat"])]
		for j in (ST.ACTOR_FIELDS.size() if up else 2):
			var e: Array = ST.ACTOR_FIELDS[j]
			var want := ST._block_value(b, o + int(e[1]), int(e[2]), false)
			var got := int(a.get(e[0], 0)) & ((1 << (8 * int(e[2]))) - 1)
			if got != want:
				return "creature %d op 0x%x %s (+0x%x): the game %d, the port %d" % [
					k, int(b[o + 0xE]), str(e[0]), int(e[1]), want, got]
	return ""


# What of a slot is whatever the game's stack held: +0x24..+0x27, the fourth
# word of a place, and +0x3e, the fourth half of a velocity -- effect_spawn
# copies all four, and what a creature's or a cast's code makes there has
# three -- and the whole velocity of a lightning's bolt, its glow and spheres
# (0x72, 0x7e, 0x80; 0x70; 0x16; 0x13, 0x29, 0x2d), which 0x8005932c on hands on
# unset, of a creature's earth wave (0x07), which its volley hands the velocity
# of whatever aimed before it (0x8004faf8), and of the six cast on oneself (0x17, 0x19 to 0x1c, 0x1e), player_action's
# sp+0x40 (0x8002cd2c on); and the fourth of the angles of a volley's 0x53
# (0x8004ff40). And flash's second one's speeds (+0x48, +0x4a: effect_tick's
# sp+0x20 and +0x24), which nothing reads once its +7 is 0x65.
# @port check -- whether byte i of a slot whose +1 is `kind` is left out
static func _left_over(kind: int, i: int) -> bool:
	return (i >= 0x24 and i <= 0x27) or i == 0x3E or i == 0x3F or (kind == 0x53 and i >= 0x2E and i <= 0x2F) \
		or ((i == 0xD or i >= 0x38 and i <= 0x3D) and kind in [0x07, 0x70, 0x72, 0x7E, 0x80, 0x16, 0x13, 0x29, 0x2D, 0x17, 0x19, 0x1A, 0x1B, 0x1C, 0x1E])


# The halfwords at effect_tick's sp+0x170 as the frame's first effect found
# them, a creature awake: a fire wall's offset.
# @port check -- effects.gd stack_left's words against the game's stack
static func _stack_words(want: Array, words: Array) -> String:
	var got := [0, 0, 0] if words.is_empty() else [int(words[0]) & 0xFFFF, (int(words[0]) >> 16) & 0xFFFF, int(words[1]) & 0xFFFF]
	for i in 3:
		if int(want[i]) & 0xFFFF != got[i]:
			return "the stack at +0x%x: the game 0x%x, the port 0x%x" % [0x170 + 2 * i, int(want[i]) & 0xFFFF, got[i]]
	return ""


# The first tornado of a frame strikes about a point moved by what the walking
# left on the stack (effects.gd _tick_tornado). Where that is not worked out
# here (KFCollision.UNSAID) whom it strikes is not the port's, and a sequence
# that differs from there on says nothing.
# @port check -- whether a tornado is up
static func _tornado(want: PackedByteArray) -> bool:
	for k in 128:
		var o := 0x4C * k
		if want[o] != 0xFF and want[o + 1] == TORNADO:
			return true
	return false


# @port check -- whether a flash's second one was made in this frame, its life the word at sp+0x28
static func _second_flash(want: PackedByteArray) -> bool:
	for k in 128:
		var o := 0x4C * k
		if want[o] != 0xFF and want[o + 1] in [0x47, 0x12, 0x14] and want[o + 7] in [0x65, 0x66]:
			return true
	return false


# @port check -- the first of the 128 slots that differs, and its bytes that do
func _effects(want: PackedByteArray, got: PackedByteArray) -> String:
	for k in 128:
		var o := 0x4C * k
		if want[o + 7] >= 0x65 and want[o + 1] in [0x47, 0x12, 0x14]:
			loose[k] = true                   # a second flash, freed in its own frame maybe: its +0x44 to +0x4b, the stack's, stay when the slot is another's
		elif want.slice(o + 0x44, o + 0x4C) == got.slice(o + 0x44, o + 0x4C):
			loose.erase(k)
		if want.slice(o, o + 0x4C) == got.slice(o, o + 0x4C):
			continue
		var out := []
		for i in 0x4C:
			if want[o + i] != got[o + i] and not _left_over(want[o + 1], i) \
					and not (i >= 0x44 and loose.has(k)):
				out.append("+0x%x %x/%x" % [i, want[o + i], got[o + i]])
		if not out.is_empty():
			return "effect %d, kind 0x%x (the game/the port): %s" % [k, want[o + 1], " ".join(out.slice(0, 12))]
	return ""


# @port check -- the game's level_grid as a sequence begins: the level's, and what differs of it
func _grid_of(s: Dictionary) -> PackedByteArray:
	var lv := str(int(s["level"]))
	if not grids.has(lv):
		grids[lv] = str(doc_grids[lv]).hex_decode()
	var g: PackedByteArray = grids[lv].duplicate()
	_patch(g, s["grid"])
	return g


# The game's grid against what the port walks by: the two layers' shape,
# rotation and height, the upper tile, the lighting classes and the fences,
# and the six bits of a cell's count -- the objects' marks, the awake
# creatures', the player's and what a warp left.
# @port check -- the port's cells and marks against the 64 000 bytes, or "" when alike
func _grid_differs(g: PackedByteArray, pl, an) -> String:
	var c = pl.coll
	var n: PackedInt32Array = PackedInt32Array()
	n.resize(6400)
	for i in mini(c.occ.size(), 6400):
		n[i] = int(c.occ[i]) + (0 if c.drift.is_empty() else int(c.drift[i]))
	var laid := [[pl.gx, pl.gz, KFCollision.PLAYER_MARK, 1]]
	for a in an.actors:
		if a != null and int(a["st"]) == an.ACTIVE:
			laid.append([a["px"], a["pz"], a["radius"], 1])
	for m in laid:
		var r := int(m[2]) + 0x800
		for cz in range(maxi((int(m[1]) - r) >> 11, 0), mini((int(m[1]) + r) >> 11, 79) + 1):
			for cx in range(maxi((int(m[0]) - r) >> 11, 0), mini((int(m[0]) + r) >> 11, 79) + 1):
				n[cz * 80 + cx] += int(m[3])
	for i in 6400:
		if n[i] & 0x3F != g[10 * i + 2] >> 2:
			return "cell (%d, %d)'s count: the game %d, the port %d" % [i % 80, i / 80, g[10 * i + 2] >> 2, n[i] & 0x3F]
	# the rest moves seldom: looked at when the game's or the port's has
	var own := KFGrid.bytes
	var now := [c.cells.duplicate(), c.upper.duplicate(), c.light.duplicate(), c.fence.duplicate(), own.duplicate()]
	if not floor_moved and now == held:
		return ""
	held = now
	for i in 6400:
		var o := 10 * i
		var q := 6 * i
		var why := ""
		if c.cells[q] != g[o + 3] or c.cells[q + 3] != g[o + 8]:
			why = "shapes: the game %d and %d, the port %d and %d" % [g[o + 3], g[o + 8], c.cells[q], c.cells[q + 3]]
		elif c.cells[q + 1] != g[o + 2] & 3 or c.cells[q + 4] != g[o + 7] & 3:
			why = "turns: the game %d and %d, the port %d and %d" % [g[o + 2] & 3, g[o + 7] & 3, c.cells[q + 1], c.cells[q + 4]]
		elif c.cells[q + 2] != g[o + 1] or c.cells[q + 5] != g[o + 6]:
			why = "heights: the game %d and %d, the port %d and %d" % [g[o + 1], g[o + 6], c.cells[q + 2], c.cells[q + 5]]
		elif not c.upper.is_empty() and c.upper[i] != g[o + 5]:
			why = "upper tile: the game %d, the port %d" % [g[o + 5], c.upper[i]]
		elif c.light.size() >= 12800 and (c.light[2 * i] != g[o + 4] & 0x3F or c.light[2 * i + 1] != g[o + 9] & 0x3F):
			why = "lights: the game %d and %d, the port %d and %d" % [g[o + 4] & 0x3F, g[o + 9] & 0x3F, c.light[2 * i], c.light[2 * i + 1]]
		elif not c.fence.is_empty() and c.fence[i] & 3 != (g[o + 4] >> 6 & 1) | (g[o + 9] >> 5 & 2):
			why = "fences: the game %d, the port %d" % [(g[o + 4] >> 6 & 1) | (g[o + 9] >> 5 & 2), c.fence[i]]
		elif own[o] != g[o] or own[o + 1] != g[o + 1] or (own[o + 2] ^ g[o + 2]) & 3 or own[o + 3] != g[o + 3] \
				or own[o + 4] != g[o + 4] or own[o + 5] != g[o + 5] or own[o + 6] != g[o + 6] \
				or own[o + 7] != g[o + 7] or own[o + 8] != g[o + 8] or own[o + 9] != g[o + 9]:
			why = "bytes: the game %s, the port %s" % [g.slice(o, o + 10).hex_encode(), own.slice(o, o + 10).hex_encode()]
		if why != "":
			return "cell (%d, %d)'s %s" % [i % 80, i / 80, why]
	return ""
