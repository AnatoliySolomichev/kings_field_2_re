extends "res://framecheck.gd"
# A recorded playthrough gone on with by the port, beside the game: from a
# moment of somebody's play tools/recorded.py runs the game's own code on, a
# pass of its loop at a time, and writes what the moment held and what every
# pass left. Here the level comes in out of the save the game would have
# written then, every table is put as it was, and the same words are given to
# the port's own frame; each pass is held to the game's as framecheck.gd holds
# one. After a pass that differs the port is put where the game stands and
# goes on, so that a pass counts for itself.
#
#   python3 tools/recorded.py --port SESSION:KEY
#   godot-4 --headless --path PROJECT --script res://recordcheck.gd -- FILE [WHICH]
#
# @port-file check -- the port gone on with from a recorded moment, against the game's own passes
# @exe game

const DT := 1.0 / 15.0
const RINGS := 0x15E                # the first of the slots things are made in
const KEYS := 0x17C                 # and past the last of spawn_thing's, a pedestal's key's
const ARROW := 0x801B25A0
const EFFECTS := 0x801B80EC
const SPARE := 6                    # passes running that may differ before the rest of a sequence is given up
const COMPASS := preload("res://compass.gd")
const SCROLL := preload("res://scroll.gd")

var path := ""
var row := 0                        # passes that differ, running
var bad_at := -9                    # the last of them
var flames := []                    # the frame after the last sequence's, and its props' masks
var flights := []                   # its things' flights: the frames each waits for its model, then the words read
var walks := []                     # the blanks as each of its frames came to render_walk
var inner := 0                      # those drawn inside a hold so far
var late := []                      # the zones each put forward, and how many blanks later
var present := []                   # the models in memory: by the logic's end, after the drawing, and as each hold's frame began, null for those of the one before
var ran := 0                        # the frames of the recording it is
var total := 0                      # those of every pass
var asked := 0                      # of the passes come to
var lost := 0                       # of those that differed


# @port check -- the sequences' file
func _file() -> String:
	return path


# @port check -- what the counts are of
func _counted() -> String:
	return "RECORDED %d %d %d %d %d %d" % [ok, n, whole, seqs, asked - lost, total]


# @port check -- the sequences of the file named, one of them if a number follows
func _initialize() -> void:
	KFModels.given = true
	KFDisc.timed = false
	lows_held = false                       # sound_play runs whole there, and leaves its own on the stack
	var args := OS.get_cmdline_user_args()
	path = args[0]
	var d := document(path)
	doc_grids = d.get("grids", {})
	queue = d["sequences"]
	if args.size() > 1 and args[1].is_valid_int():
		queue = [queue[int(args[1])]]
	seqs = queue.size()
	for s in queue:
		for fr in s["frames"]:
			total += int(fr[22][3])


# @port check -- a file tools/recorded.py wrote, read
static func document(of: String) -> Dictionary:
	var raw := FileAccess.get_file_as_bytes(of)
	if of.ends_with(".gz"):
		raw = raw.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
	return JSON.parse_string(raw.get_string_from_utf8())


# The level comes in as a save of that moment brings it: what was taken is
# gone, what was dropped lies there, and who was spoken to has said it.
# @port check -- the save the game would write of the moment read as loadscreen.gd's _enter reads one
func _told(s: Dictionary) -> void:
	KFCard.put(KFCard.restore(str(s["base"]).hex_decode()))
	super._told(s)


# What lies in the rings of things made that the save does not make again -- one
# still falling, a key on its way to its pedestal -- is given its row and node.
# @port check -- the object table as the game has it, in the place of a first pass
func _first_pass(s: Dictionary) -> void:
	var b: PackedByteArray = str(s["table"]).hex_decode()
	var loot = world.get_node("Loot")
	for k in range(RINGS, KFObjTable.COUNT):
		var o := STRIDE * k
		var typ := b.decode_u16(o + 6)
		if (typ != LOOT.GONE or b[o + 4] != 0xFF) and (not loot.rows.has(k) or KFObjTable.u16(k, 6) != typ):      # one taken as it fell goes on falling
			loot._made(k, {"type": typ, "kind": int(b[o + 4]), "lock": int(b[o + 0x38]), "state": b.decode_u16(o + 8), "rest": b.decode_u16(o + 0x3A),
				"angles": [b.decode_u16(o + 0x24), b.decode_u16(o + 0x26), b.decode_u16(o + 0x28)],
				"pos": Vector3i(b.decode_s32(o + 0x14), b.decode_s32(o + 0x18), b.decode_s32(o + 0x1C))})
		if loot.rows.has(k) and k < KEYS:   # spawn_thing doubles some, a save read does not
			loot.rows[k]["size"] = b.decode_u16(o + 0x2C) / 4096.0 / (2.0 if int(KFObjTable.types[24 * typ + 3]) & 0x10 != 0 else 1.0)
	_table_as(b)


# A level lights its props by the story's flags as it is come into, and the game's may
# stand otherwise by then: one of level 26's marked by a hit that lit none (levelin.gd
# entry18). What the sequence before left them at, the picture of every pass held to
# the game's, is what this one begins with.
# @port check -- framecheck.gd's, the props' masks kept from a sequence for the one that goes on from it
func _run(s: Dictionary) -> bool:
	var well := super._run(s)
	var pr = world.get_node_or_null("Props") if is_instance_valid(world) else null
	flames = []
	if pr != null and (s.get("after", []) as Array).is_empty():
		var at := int(s["at"])
		for fr in s["frames"]:
			at += int(fr[22][3])
		flames = [at] + (pr.table as Array).map(func(t): return int(t["mask"]))
	return well


# @port check -- framecheck.gd's, and level_load's own words
func _side_of(s: Dictionary) -> void:
	super._side_of(s)
	side["change"] = str(s["midway"]["change"])


# @port check -- framecheck.gd's, and those words when they are others, with what they were before
func _on(fr: Array) -> void:
	super._on(fr)
	side["under"] = side["change"]
	if fr[24] is String:
		side["change"] = fr[24]


# @port check -- the bytes that differ put into the port's object table
func _table_as(b: PackedByteArray) -> void:
	for i in b.size():
		if KFObjTable.bytes[i] != b[i]:
			KFObjTable.put(i / STRIDE, i % STRIDE, 1, b[i])


# @port check -- framecheck.gd's, and what a level under way has besides
func _given(s: Dictionary, pl, an, fields: Array, block: PackedByteArray, pack: PackedByteArray) -> void:
	super._given(s, pl, an, fields, block, pack)
	var film = world.get_node_or_null("Cutscene")
	if film != null:                        # a new game's, which a fade would wait for
		film.free()
	KFPad.from_emulator = true
	KFPad.live_word = 0
	var w: Dictionary = s["midway"]
	var whole_ := func(a: Array) -> Array: return a.map(func(v): return int(v))
	for lv in KFLevelState.LEVELS:          # where every conversation stands, out of the save _given has read
		for t in KFLevelState.decoded(lv).get("talks", []):
			KFTalk.states["%d/%d" % [lv, int(t[0])]] = {"pc": int(t[1]), "retry": int(t[2])}
	KFLevelState.mem = _unpacked(str(w["streams"]))
	if not flames.is_empty() and flames[0] == int(s["at"]):
		for i in flames.size() - 1:
			world.get_node("Props").set_mask(i, flames[i + 1])
	_creatures_as(str(s["actors"]).hex_decode(), an)
	_grid_as(_grid_of(s), pl, an)
	an.frame = int(w["ticks"])
	var m: PackedByteArray = str(w["messages"]).hex_decode()
	for i in KFMessages.RING:
		KFMessages.amounts[i] = m.decode_u16(2 * i)
		KFMessages.ring[i] = m[0x15 + i]
	KFMessages.take = m[0x1D]
	KFMessages.put = m[0x1E]
	KFMessages.state = m[0x1F]
	KFMessages.hold = m[0x20]
	KFMessages.bright = m[0x21]
	var spr: PackedByteArray = str(w["sprites"]).hex_decode()
	for i in 6:
		KFMessages.on[i] = spr[20 * i]
		KFMessages.uv[i] = Vector2i(spr[20 * i + 2], spr[20 * i + 3])
	COMPASS.yaw = int(w["compass"][1])
	COMPASS.vel = int(w["compass"][2])
	SCROLL.frames = int(w["scrolled"])
	SKY.on = int(w["sky"][0]) != 0
	SKY.view_byte = int(w["sky"][1])
	SKY.kept = -1 if int(w["sky"][2]) == 0 else level if world.get_node("Sky").dome != null else 0
	var sc: Array = whole_.call(w["scene"])
	KFScenes.number = sc[0]
	KFScenes.phase = sc[1] & 0xFFFF
	KFScenes.pending = sc[2] & 0xFFFF
	KFScenes.record = sc[3]
	KFGame.screen = whole_.call(w["screen"])
	KFGame.block = whole_.call(w["hand"])
	KFGame.minutes = int(w["minutes"])
	KFMap.walked = str(w["walked"]).hex_decode()
	var arrow := (block.decode_u32(ARROW - KFPlayerBlock) - EFFECTS) & 0xFFFFFFFF      # the one on the string
	pl.wstate["arrow"] = arrow if arrow < (s["effects"] as String).length() / 2 else -1
	KFTicks.flicker = int(w["flicker"])
	var fx = world.get_node("Effects")
	fx.trails = str(w["trails"]).hex_decode()
	fx.trail_next = int(w["trail"])
	var drs = world.get_node("Doors")       # the way each kind of door is taken through
	drs.saved = {0x1B: int(w["faced"][0]), 0: int(w["faced"][1])}
	for d in drs.doors:
		if int(d["op"]) == 1:
			d["push"] = int(w["faced"][2])
	var found: Array = whole_.call(w["found"])      # what the last question of the floor left
	pl.coll.scratch = found[0]
	fx.collision_surface = found[1]
	fx.surface18 = found[2]
	pl.planes = [found[4], found[2], found[3]]
	fx.collide_mask = found[5]
	fx.collide_actor = found[6]
	pl.coll.layer_offset = found[7]
	pl._aim()
	pl._to_godot()
	pl._see()


# @port check -- every creature's fields as the game's table has them, whose behaviour by the kind's sixteen words
func _creatures_as(b: PackedByteArray, an) -> void:
	KFActorTable.bytes = b.duplicate()
	for k in KFActorTable.COUNT:
		var a = an.actors[k]
		if a == null:
			if KFActorTable.u8(k, 0) == KFActorTable.FREE:
				continue
			an.take_rows([KFActorTable.row(k)])      # one a volley made
			a = an.actors[k]
			an._body(k)
		for f in KFActorTable.FIELDS:
			a[f[0]] = KFActorTable.u8(k, int(f[1])) if int(f[2]) == 1 else (
				KFActorTable.s16(k, int(f[1])) if int(f[2]) == 2 else KFActorTable.s32(k, int(f[1])))
		a["b15"] = KFActorTable.u8(k, 0x15)
		a["scale3"] = [KFActorTable.s16(k, 0x48), KFActorTable.s16(k, 0x4A), KFActorTable.s16(k, 0x4C)]
		a["flee"] = int(a["sub"]) & 0xFF
		a["cut"] = (int(a["sub"]) >> 8) & 0xFF
		a["rec"] = null
		var kind := KFActorTable.u8(k, 2)
		var at := KFActorTable.s32(k, 0x60) & 0xFFFFFFFF
		var list: Array = an.kinds[kind]["behaviours"] if an.kinds.has(kind) else []
		for i in list.size() if at != 0 else 0:
			if KFActorTable.entities.decode_u32(KFActorTable.ENTITY * kind + 0x38 + 4 * i) == at:
				a["rec"] = list[i]
		an._animate(k)
	an.changes += 1


# @port check -- the grid's bytes into the port's own and its copies, the count of a cell less who stands there now
func _grid_as(g: PackedByteArray, pl, an) -> void:
	KFGrid.bytes = g.duplicate()
	var stand := [[pl.gx, pl.gz, KFCollision.PLAYER_MARK]]
	for a in an.actors:
		if a != null and int(a["cat"]) != KFActorTable.FREE and int(a["st"]) == an.ACTIVE:
			stand.append([a["px"], a["pz"], a["radius"]])
	pl.coll.take(KFCollision.fields_of(g))
	pl.coll.counted(g, stand)


# A change of level may be under way in it, or one of the music alone, which the port
# is not at here: what the pass asks of it is what the one before left in the game.
# @port check -- the vertical blanks so far as the pass began, and what else the pass goes by
func _blanks(_s: Dictionary, fr: Array, _f: int) -> int:
	var w := str(side["under"]).hex_decode()
	KFGame.level_change_busy = w.decode_u16(0)
	KFGame.level_change_phase = w.decode_u16(2)
	KFGame.block = Array(w.slice(4, 9))
	flights = fr[21].duplicate()
	ran = int(fr[22][3])
	walks = fr[22][1]
	inner = 0
	late = fr[22][4]
	asked += ran
	present = fr[23]
	_models_told(present[0])
	return int(fr[22][0])


# @port check -- the models KFModels answers for
func _models_told(here: Array) -> void:
	KFModels.told = {}
	KFModels.told_from = {}
	for m in here:
		KFModels.told[int(m)] = true


# @port check -- a frame inside a hold, at the blank the game drew it
func _hold_asked() -> bool:
	_put_late(inner - 1)
	KFAudio.get_audio().blanks = int(walks[mini(inner, walks.size() - 1)]) + _least(inner)
	if inner < present[2].size() and present[2][inner] != null:
		_models_told(present[2][inner])
	inner += 1
	return true


# The count render_walk had, by which the zones' clocks are put; and the
# models as it met them: in memory by the logic's end, or come in before the
# game drew one of them -- between two of its objects, maybe, the first already
# gone by.
# @port check -- the drawing's blank and its models
func _draws_as(fr: Array) -> void:
	KFAudio.get_audio().blanks = int(walks[-1]) + _least(walks.size() - 1)
	var after := {}
	for m in fr[23][1]:
		after[int(m)] = true
	var shown := {}
	for d in fr[13]:
		if d[2] != null:
			var m := int(d[2][1])
			shown[m] = true
			if str(d[0]) == "object" and after.has(m) and not KFModels.told.has(m):
				KFModels.told_from[m] = mini(int(d[1]), int(KFModels.told_from.get(m, KFObjTable.COUNT)))
	for m in after:
		if shown.has(m):
			KFModels.told[m] = true
	for m in KFModels.told.keys():
		if not after.has(m) and not shown.has(m):
			KFModels.told.erase(m)


# @port check -- the blanks from render_walk's beginning to the first zone the pass's frame `f` puts forward
func _least(f: int) -> int:
	var by: Array = late[f].filter(func(z): return z.size() == 2).map(func(z): return int(z[1])) if f < late.size() else []
	return 0 if by.is_empty() else int(by.min())


# A blank may fall while render_walk goes over the objects: the zones after it
# have the next count. And one may fall in the recording before the
# interpreter's clock of the opcodes 0x12 and 0x16, where the game's own code,
# gone on with, has it after.
# @port check -- the clocks of such zones, once the pass's frame `f` is drawn
func _put_late(f: int) -> void:
	for z in late[f] if f >= 0 and f < late.size() else []:
		var k := int(z[0])
		if z.size() > 2:
			KFObjTable.put(k, 0x40, 4, KFObjTable.s32(k, 0x40) + int(z[1]))
		elif KFObjTable.s32(k, 0x40) == KFAudio.get_audio().blanks + 6 * KFObjTable.u16(k, 0x3E):
			KFObjTable.put(k, 0x40, 4, KFObjTable.s32(k, 0x40) + int(z[1]) - _least(f))


# @port check -- the picture, and the zones a blank fell among
func _picture(pl) -> void:
	super._picture(pl)
	_put_late(walks.size() - 1)


# A hold's own frames as the scene runs them: the player's process, then the
# others' in the tree's order, the pad's words the recording's -- a flight's, a
# page's -- and the thing whose model the game waited for not in memory for as
# many frames.
# @port check -- the nodes' own frames until nothing holds, then the frame's end
func _pump(pl, loot, an, pages: Array, menus: Array, word: int) -> void:
	var give := {}
	var words := []
	var step := 0
	var waits := 0
	var began := true                       # the frame's logic has just been run, its own rendered frame going on
	pages_at = 0
	reading = false
	for i in 3000:
		if KFCrossing.leaving:
			return
		if not KFGame.modal and not pl._holds():
			_put_late(inner - 1)
			_models_told(present[0])
		if pl.held_at == 0 and not (KFGame.modal and pl._holds()):
			if menu_why == "" and inner != walks.size() - 1:
				menu_why = "the frames drawn inside it: the game %d, the port %d" % [walks.size() - 1, inner]
			if menu_why == "" and not menus.is_empty():
				menu_why = "a menu the port has not: \"%s\"" % str(menus[0]["menu"])
			return
		if not KFGame.modal and not pl._holds():
			if pl.held_at < 2:
				KFPad.now = word
			pl._tick(Vector3.ZERO)
			began = true
			continue
		KFPad.now = 0
		KFPad.live_word = 0
		var menu = world.get_node("UI/Menu")
		if str(menu.state) != "":
			if menus.is_empty():
				menu_why = "a menu the game has not: \"%s\"" % str(menu.state)
				return
			if not KFSound.asked.is_empty() and KFSound.asked[-1] == ["ui", 0xC]:      # its opening's, which is among the menu's there
				KFSound.asked.pop_back()
			_menu_whole(menu, menus.pop_front())
			continue
		if world.get_node("Crossing").movie != null:      # to its end at once
			world.get_node("Crossing")._movie_done()
		if not loot.give.is_empty():
			if not is_same(loot.give, give):
				give = loot.give
				words = flights.pop_front() if not flights.is_empty() else [0, 0]
				if not loot.talking.is_empty() or pages_at > 0:      # what the pad held as a page was shut, whose words have no blank here
					loot.pad_was = int(words[1])
				waits = int(words[0])
				step = 0
			var model := KFModels.of_type(int(give["row"]["type"]))
			KFModels.told.erase(model)
			KFPad.now = int(words[1 + step]) if 1 + step < words.size() else 0
			KFPad.live_word = KFPad.now
			if waits > 0:
				waits -= 1
			else:
				KFModels.told[model] = true
				step += 1
				KFPad.live_word = int(words[1 + step]) if 1 + step < words.size() else 0
		if began:
			KFPad.poll()
		else:
			pl.acc = -DT
			pl._process(DT)
		began = false
		var lights := int(pl.light_frames)
		for nm in ["Actors", "Effects", "Props", "Doors", "Loot", "Crossing", "Scroll", "Sky", "Walk",
				"UI/Panel", "UI/Compass", "UI/Messages", "UI/Document", "UI/Menu"]:
			var nd = world.get_node_or_null(nm)
			if nm == "UI/Document" and nd.is_open():
				_page_frame(nd, pages)
			elif nd != null:
				nd._process(DT)
			if int(pl.light_frames) != lights:
				lights = int(pl.light_frames)
				_flash_as(pl)


# @port check -- a menu word for word, the minutes played as they were when it wrote a save
func _menu_whole(menu, m: Dictionary) -> void:
	KFGame.minutes = int(m.get("minutes", KFGame.minutes))
	super._menu_whole(menu, m)


var turning := false                # the menus' model has been seen in since its thing was chosen


# The sprites and the quads; and the model that turns beside a list apart from
# them, for its read takes the drive's own time there. A button held on until
# pad_drain_press gives up has the pulse put back before its word is read.
# @port check -- a menu's picture at one word read
func _menu_shown(menu, up: String, k: int, want, anew: bool) -> String:
	var why := super._menu_shown(menu, up, k, want[0], anew)
	if why == "":
		why = _turned_as(menu, str(want[1]))
	if bool(want[2]):
		menu.look["pulse"] = 0
		menu_stood = _menu_after(menu)
	return why


# @port check -- the menu's sprites and quads, the model's line aside
func _menu_lines(menu) -> PackedStringArray:
	var lines := super._menu_lines(menu)
	return lines.slice(0, -1) if menu.model_drawn else lines


# @port check -- the turning model against the game's line of it: none while it is read there, its yaw taken over as it comes in and held from then on
func _turned_as(menu, want: String) -> String:
	if not menu.model_drawn:
		turning = false
		return "" if want == "" else "the menu's model: the game %s, the port none" % want
	if want == "":
		turning = false
		return ""
	if not turning:
		KFMenuModel.m.encode_s16(KFMenuModel.ANGLES + 2, int(want.split(" ")[6]))
		menu_stood = _menu_after(menu)      # and how it stands some frames on, by which a screen this very word brings is known
	turning = true
	var own := super._menu_lines(menu)[-1]
	return "" if own == want else "the menu's model: the game %s, the port %s" % [want, own]


var pages_at := 0                   # the pass's pages gone by
var reading := false                # one is up
var page_words := 0                 # the words it has read
var page_drew := []                 # and the frames it drew, by their brightness


# @port check -- a rendered frame of a page, over the next of the words the game's read
func _page_frame(doc, pages: Array) -> void:
	var of: Array = pages[pages_at] if pages_at < pages.size() else [[], [], [-1, -1]]
	if not reading:
		reading = true
		page_words = 0
		page_drew = []
		pages_run += 1
		var path: String = doc.page_path(int(of[2][0]), int(of[2][1]))
		if menu_why == "" and (doc.page == null or doc.page.resource_path != path):
			menu_why = "a page: the game's %s, the port's %s" % [path, "none" if doc.page == null else doc.page.resource_path]
	var m: Array = of[0]
	KFPad.now = int(m[page_words]) if page_words < m.size() else 0x8000 * (page_words % 2)
	if doc.phase == 2 or doc.put_up and (doc.phase == 1 or doc.s2 - doc.FADE > 0):      # a look is to come, a fade in's last frame's the wait's own
		page_words += 1
	doc._process(1.0 / doc.FRAME_HZ)
	if doc.put_up:
		page_drew.append(doc.shown)
	if doc.is_open():
		return
	reading = false
	pages_at += 1
	var want: Array = (of[1] as Array).map(func(v): return int(v))
	if menu_why == "" and (page_words != m.size() or page_drew != want):
		menu_why = "a page: the game read %d words and drew %s, the port %d and %s" % [m.size(), str(want), page_words, str(page_drew)]


# The word of the pose draw_model_plain asked for besides: an address of the console's.
# @port check -- whether byte i of a record of opcode op is left out
func _spared(op: int, typ: int, i: int) -> bool:
	return i >= 0x34 and i < 0x38 or super._spared(op, typ, i)


# @port check -- the session, the keyframe and the frame of the recording
func _where(s: Dictionary, f: int) -> String:
	return "%s:%d level %d, sequence %d pass %d" % [str(s["session"]), int(s["at"]), level, seqs - queue.size(), f]


# @port check -- a difference counted, the port put where the game stands, and on, unless it will not be put
func _goes_on(why: String, fr: Array, drew: bool, now: Dictionary) -> bool:
	print("DIFF " + why)
	lost += ran
	row = row + 1 if n == bad_at + 1 else 1
	bad_at = n
	var pl = world.get_node("Player")
	var an = world.get_node("Actors")
	if row > SPARE or pl.held_at != 0 or KFGame.modal or KFCrossing.leaving:
		return false
	menu_why = ""
	if not drew:
		_put_as(pl, an, now)
		KFRand.next = int(fr[1])
		_draws_as(fr)
		_picture(pl)
	return true


# @port check -- the port's state made the game's
func _put_as(pl, an, now: Dictionary) -> void:
	var block: PackedByteArray = now["block"]
	for e in pl.MEM_WORKED:
		if int(e[0]) >= KFPlayerBlock and int(e[0]) + int(e[1]) <= KFPlayerBlock + block.size():
			pl.mem_set(int(e[0]), ST._block_value(block, int(e[0]) - KFPlayerBlock, int(e[1]), bool(e[2])))
	for e in now["fields"]:
		ST._set_field(pl, e, ST._block_value(block, int(e[0]) - KFPlayerBlock, int(e[1]), bool(e[2])))
	_creatures_as(now["actors"], an)
	_grid_as(now["grid"], pl, an)
	_table_as(now["table"])
	world.get_node("Effects").m = (now["effects"] as PackedByteArray).duplicate()
	for i in now["flags"].size():
		KFTalk.flags[i] = now["flags"][i]
	KFTalk.speaker = now["flags"][KFTalk.SPEAKER_AT]
	KFSeq.mem = now["said"].duplicate()
	pl.inventory.a = now["pack"].slice(0, 150)
	pl.inventory.b = now["pack"].slice(150, 300)
