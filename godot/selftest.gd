extends SceneTree
# Headless check that the port answers inside Godot what it answers in Python.
#   godot-4 --headless --path out/godot --script res://selftest.gd
#
# Two transcriptions sit between the PlayStation and this project:
# `tile_collision` into `tools/collision.py` and `player_vertical` into
# `tools/movement.py`, then both of those into GDScript. The first pair is
# checked against the game's own logged answers. This checks the second:
# `tools/gdcoll.py` writes out the frames the Python model produces, and the
# GDScript copy has to reproduce them exactly. A drift of one unit in a divide
# would otherwise go unnoticed for weeks.
#
# Whether the model matches the *game* is a separate question, answered by
# `python3 tools/movement.py bp15`: 48 of 48 of the height stores the game made
# in a recorded walk are the ones this model reaches for.
#
# @port-file check -- the self-test; it runs the port's copies, it is not one
# @exe game

# the calls of a change of level, in tools/routines.py LEVEL_CALLS' order
const LEVEL_CALLS := ["music_start", "res_upload_wait", "map_mark_seen", "walked_zero", "level_state_write",
	"visited", "read", "grid", "shapes", "world_shift", "kinds", "entity_table_init",
	"actor_table_build", "type_rows", "load_object_placement", "level_props_init",
	"map_rects", "apply_level_state", "cutscene_reset", "entry5", "vram_stream", "seq_vol",
	"seq_stop", "seq_close", "vab_load", "tile_table", "res_wait", "vsync", "models_free",
	"place_player", "light_table_reset", "render_flags_reset", "light_table_step", "status",
	"fade_frames"]
# actors.gd with what actor_activate calls stood in for: each logged by its
# number, the distance actor_pick is handed after it
const ACTIVATE_STAND_IN := """extends "res://actors.gd"
var taken := false
var entry := false
var draw := 0
var rolled := 0
var log := []
func _rand() -> int:
	rolled += 1
	return draw
func _taken(_k: int) -> int:
	return 3 if taken else -1
func _spawn(k: int, entrance := true) -> bool:
	log.append_array([1, 0])
	actors[k]["st"] = 1
	if entrance and entry:
		log.append_array([4, 0])
		return true
	return false
func _woken(_k: int, d: int) -> void:
	log.append_array([2, d])
func _home(_a: Dictionary) -> void:
	log.append_array([3, 0])
func _state(k: int, st: int, _why: String) -> void:
	actors[k]["st"] = st
"""
# player.gd with the routines its states' arms call stood in for, logged by
# number
const STATE_ARM_STAND_IN := """extends "res://player.gd"
var moved := 0
var bob_left := 0
var log := []
func _player_turn(_on := false) -> bool:
	log.append(1)
	return true
func _turn() -> void:
	log.append(2)
func _walk() -> int:
	log.append(3)
	return 0
func _push() -> bool:
	log.append(4)
	return moved != 0
func _vertical(_mag: int) -> void:
	log.append(5)
	bob = bob_left
func _use_and_menu(_used := false) -> void:
	pass
"""
# actor_tick_driver's: actors.gd with the waking stood in for, the machine
# with the choosing and the tick, and as much of a player as the loop reads
const DRIVER_STAND_IN := """extends "res://actors.gd"
var log := []
func _activate(k: int, _px: int, _pz: int) -> void:
	log.append(1000 + k)
	if int(actors[k]["wakes"]):
		actors[k]["st"] = 1
func _state(k: int, st: int, _why: String) -> void:
	actors[k]["st"] = st
func refresh() -> void:
	pass
"""
const DRIVER_AI := """extends KFCreatureAI
var log := []
func pick(a: Dictionary, _kind: Dictionary, _player: Vector3i, _dist := -1) -> void:
	log.append(2000 + int(a["slot"]))
func tick(a: Dictionary, _kind: Dictionary, _player: Vector3i, _others: Array) -> Array:
	log.append(3000 + int(a["slot"]))
	if int(a["dies"]):
		a["retire"] = true
	return []
"""
const DRIVER_PLAYER := """extends Node3D
var gy := 0
var mp := 0
var worn := [255, 255, 255, 255, 255, 255, 255]
var wstate := {"clock": -1}
var caps := {"paralysis": 0}
"""
# player_vertical's: player.gd with the damage and the throw logged, and the
# landing's sound
const MOVE_STAND_IN := """extends "res://player.gd"
var log := []
var eyed := true
var struck := []
func _hit(a: Array, effect: int, scale: int, pct: int, at: Vector3i, _has_at := true) -> void:
	struck = [a[0], a[1], a[2], effect, a[3], a[4], a[5], a[6], a[7], scale, pct, at.x, at.y, at.z]
func _landed(v: int) -> void:
	log.append_array([1, v])
func _plane_depth() -> void:
	if eyed:
		super()
func _to_godot() -> void:
	pass
func _apply_damage(dmg: int, _by: bool, _from: Vector3i, _effect: int, _throwing := Callable()) -> void:
	log.append_array([2, dmg])
func _throw(_v) -> void:
	log.append_array([3, 0])
"""
const LOOT_GD := preload("res://loot.gd")   # game_basis, against the game's matrix_from_angles
const EFFECTS_GD := preload("res://effects.gd")   # player_near (sub_8002b80c), static

var coll: KFCollision


# player_vertical (0x8002ed60), run by player.gd's own _move over the frames
# tools/gdcoll.py made with tools/movement.py: the position, the state, the
# velocity, and the landing's crouch and nod, frame after frame.
func _vertical(doc: Dictionary) -> bool:
	var pl = load("res://player.gd").new()
	pl.coll = coll
	var total := 0
	var bad := 0
	var first := ""
	for run in doc["runs"]:
		pl.gx = int(run["start"][0])
		pl.gy = int(run["start"][1])
		pl.gz = int(run["start"][2])
		pl.vstate = 0
		pl.vvel = 0
		pl.crouch = 0
		pl.dip = 0
		var dx: int = int(run["d"][0])
		var dz: int = int(run["d"][1])
		for i in range(run["frames"].size()):
			pl._move(dx, dz)
			var got := [pl.gx, pl.gy, pl.gz, pl.vstate, pl.vvel, pl.crouch, pl.dip]
			var want: Array = run["frames"][i]
			total += 1
			var same := true
			for j in got.size():
				if j < want.size() and got[j] != int(want[j]):
					same = false
			if not same:
				bad += 1
				if first == "":
					first = "%s frame %d: godot %s, python %s" % [
						run["name"], i, str(got), str(want)]
	pl.free()
	print("movement: %d of %d frames match tools/movement.py exactly" % [
		total - bad, total])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# player_horizontal, run by player.gd itself over steps tools/gdcoll.py took out
# of the recorded walking -- the refused, shortened and slid ones first -- with
# tools/movement.py's answer beside each.
func _steps(doc: Dictionary) -> bool:
	var cases: Array = doc.get("steps", [])
	if cases.is_empty():
		print("steps: none in movecheck00.json (no recording to take them from)")
		return true
	var pl = load("res://player.gd").new()
	pl.coll = coll
	KFObjTable.ensure(0)                  # the level's table, as play has it, for collide_target
	var bad := 0
	var first := ""
	for c in cases:
		pl.gx = int(c[0])
		pl.gy = int(c[1])
		pl.gz = int(c[2])
		pl._horizontal(int(c[3]), int(c[4]))
		if pl.gx != int(c[5]) or pl.gz != int(c[6]):
			bad += 1
			if first == "":
				first = "%s: godot %d,%d python %d,%d" % [str(c), pl.gx, pl.gz,
					int(c[5]), int(c[6])]
	pl.free()
	print("steps: %d of %d recorded steps land where tools/movement.py puts them"
		% [cases.size() - bad, cases.size()])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# Steps into the creatures, made by tools/gdcoll.py (creaturecheck) with every
# creature of level 0 awake: player.gd's _horizontal against the Python.
func _creature_steps(doc: Dictionary) -> bool:
	var cases: Array = doc.get("creature_steps", [])
	if cases.is_empty():
		print("creature steps: none in movecheck00.json")
		return true
	var pl = load("res://player.gd").new()
	pl.coll = coll
	pl.creatures = doc.get("creatures", [])
	var bad := 0
	var first := ""
	for c in cases:
		pl.gx = int(c[0])
		pl.gy = int(c[1])
		pl.gz = int(c[2])
		pl._horizontal(int(c[3]), int(c[4]))
		if pl.gx != int(c[5]) or pl.gz != int(c[6]):
			bad += 1
			if first == "":
				first = "%s: godot %d,%d python %d,%d" % [str(c), pl.gx, pl.gz,
					int(c[5]), int(c[6])]
	pl.free()
	print("creature steps: %d of %d steps into a creature land where tools/movement.py puts them"
		% [cases.size() - bad, cases.size()])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# The creatures' fence (collide_query's flag 2) on points around every fenced
# cell of level 0: whether the layer is fenced, and the creature query's mask
# and surface, against tools/ai.py.
func _fences(doc: Dictionary) -> bool:
	var cases: Array = doc.get("fences", [])
	if cases.is_empty():
		print("fences: none in movecheck00.json")
		return true
	var keep_r := coll.radius
	var keep_b := coll.body
	coll.radius = 1000
	coll.body = 1625
	var bad := 0
	var first := ""
	for c in cases:
		var q := coll.query(int(c[0]), int(c[1]), int(c[2]))
		var f := coll.fenced(q)
		var mask := int(q["mask"])
		var cur := int(q["floor"])
		if f:
			mask |= 1
			cur = KFCollision.FENCED_SURFACE
		if int(f) != int(c[3]) or mask != int(c[4]) or cur != int(c[5]):
			bad += 1
			if first == "":
				first = "%s: godot %d %d %d" % [str(c), int(f), mask, cur]
	coll.radius = keep_r
	coll.body = keep_b
	print("fences: %d of %d points around the creatures' fences match tools/ai.py"
		% [cases.size() - bad, cases.size()])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# One creature stepped by ai.gd against tools/ai.py's run: the same start, the
# same player path, the same BIOS rand from the same seed -- every frame's
# position, yaw and opcode.
var _seed := 1


func _lcg() -> int:
	_seed = (_seed * 0x41C64E6D + 0x3039) & 0xFFFFFFFF
	return (_seed >> 16) & 0x7FFF


func _ai_run() -> bool:
	var f := FileAccess.open("res://ai00.json", FileAccess.READ)
	if f == null:
		print("creature run: no ai00.json")
		return true
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY or not d.has("run"):
		print("creature run: none in ai00.json")
		return true
	var ok := true
	for run in d.get("runs", [d["run"]]):
		ok = _one_run(d, run) and ok
	return ok


# Bortecth's hold in a flinch or a death: ai.gd's tick against tools/ai.py's
# (whose hold the game's own actor_tick holds, hold_check) on level 0's
# snapshots' creatures, held and not -- the clock, sub, opcode, phase and
# step, and held and dying past 0x400 the velocity and place.
# @port check -- KFCreatureAI.tick's hold against ai00.json's holds
func _ai_holds() -> bool:
	var f := FileAccess.open("res://ai00.json", FileAccess.READ)
	if f == null:
		return true
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY or not d.has("holds"):
		print("creature holds: none in ai00.json")
		return true
	var brain := KFCreatureAI.new()
	brain.coll = coll
	brain.rand = Callable(self, "_lcg")
	var ok := 0
	var n := 0
	var first := ""
	for c in d["holds"]:
		var kd: Dictionary = d["kinds"][str(int(c["kind"]))]
		var recs := []
		for r in kd["behaviours"]:
			recs.append((r as Array).map(func(x): return int(x)))
		var kind := {"accel": int(kd["accel"]), "turn_accel": int(kd["turn_accel"]),
			"fall": int(kd["fall"]), "radius": int(kd["radius"]),
			"height": int(kd["height"]), "behaviours": recs}
		var a: Dictionary = _ints(c["a"])
		a["rec"] = recs[int(a["rec"])]
		_seed = int(c["seed"])
		var p: Array = _ints(c["player"])
		brain.tick(a, kind, Vector3i(p[0], p[1], p[2]), [a])
		var want: Array = _ints(c["want"])
		var got := [int(a["clock"]), KFCreatureAI.s16(int(a["sub"])), int(a["op"]) & 0xFF,
			int(a["phase"]) & 0xFF, int(a["step"])]
		if want.size() > 5:
			got += [int(a["vx"]), int(a["vz"]), int(a["px"]), int(a["pz"])]
		n += 1
		if got == want:
			ok += 1
		elif first == "":
			first = "case %d: godot %s, python %s" % [n, str(got), str(want)]
	print("creature holds: %d of %d flinches and deaths, held and not, as tools/ai.py steps them (whose hold the game's own actor_tick holds)" % [ok, n])
	if first != "":
		print("  first difference: " + first)
	return ok == n


# Which cells are seen: view.gd's build against tools/view.py's (which the
# game's own view_table_build holds) on level 0's grid -- the table, the
# window's corner and the four words -- and render_walk's tests of a
# creature and an effect over each table.
# @port check -- KFView.build against viewcheck.json
func _view() -> bool:
	var f := FileAccess.open("res://viewcheck.json", FileAccess.READ)
	if f == null:
		print("the view: no viewcheck.json")
		return true
	var d = JSON.parse_string(f.get_as_text())
	if coll.upper.is_empty() or int(d["level"]) != 0:
		print("the view: coll00.json has no upper tiles, or the cases are not level 0's")
		return true
	KFGrid.load_edges(0)
	var v := KFView.new()
	v.coll = coll
	var ok := 0
	var n := 0
	var first := ""
	var tests := 0
	var passed := 0
	var missed := ""
	for r in d["runs"]:
		var a: Array = _ints(r["args"])
		v.build(a[0], a[1], a[2], a[3], a[4], a[5])
		for t in r.get("seen", []):
			var q: Array = [t[0]] + _ints(t.slice(1))
			var got_seen := false
			if q[0] == "c":
				got_seen = v.creature_seen(q[1], q[2], q[3], q[4])
			elif q[0] == "o":
				got_seen = v.object_seen(q[1], q[2], q[3], q[4], q[5])
			else:
				got_seen = v.effect_seen(q[1], q[2], q[3], q[4])
			tests += 1
			if int(got_seen) == int(q[q.size() - 1]):
				passed += 1
			elif missed == "":
				missed = "run %d %s: godot %s, python %d" % [n + 1, str(q), str(got_seen), q[q.size() - 1]]
		var got := [Array(v.table.slice(0, KFView.COPIED)), [v.ox, v.oz], v.words]
		var want := [_ints(r["table"]), _ints(r["corner"]), _ints(r["words"])]
		n += 1
		if str(got) == str(want):
			ok += 1
		elif first == "":
			for i in KFView.COPIED:
				if int(v.table[i]) != int(want[0][i]):
					first = "run %d cell %d: godot %d, python %d" % [n, i, v.table[i], want[0][i]]
					break
			if first == "":
				first = "run %d: godot %s %s, python %s %s" % [n, str(got[1]), str(got[2]), str(want[1]), str(want[2])]
	print("the view: %d of %d tables as tools/view.py builds them (whose build the game's own view_table_build holds)" % [ok, n])
	if first != "":
		print("  first difference: " + first)
	print("the view: %d of %d of render_walk's tests, a creature's, an object's or an effect's, as tools/view.py makes them (whose the game's own loops hold)" % [passed, tests])
	if missed != "":
		print("  first difference: " + missed)
	return ok == n and passed == tests


# The twelve poses: posecache.gd against the game's own model_animate and its
# slots (tools/posecache.py) -- every answer, and every slot after every frame.
# @port check -- KFPoseCache.begin, ask and sweep against posecheck.json
func _poses_kept() -> bool:
	var f := FileAccess.open("res://posecheck.json", FileAccess.READ)
	if f == null:
		print("poses kept: no posecheck.json")
		return true
	var ok := 0
	var asks := 0
	var first := ""
	var runs: Array = JSON.parse_string(f.get_as_text())["runs"]
	for r in runs:
		KFPoseCache.flush()
		var why := ""
		for i in (r as Array).size():
			KFPoseCache.begin()
			for a in r[i]["asks"]:
				asks += 1
				var got := KFPoseCache.ask(int(a[0]), int(a[1]), int(a[2]) != 0)
				if got != int(a[3]) and why == "":
					why = "frame %d, owner %d: %d, the game %d" % [i, int(a[0]), got, int(a[3])]
			KFPoseCache.sweep()
			var slots := []
			for s in KFPoseCache.SLOTS:
				slots.append([KFPoseCache.age[s], KFPoseCache.model[s], KFPoseCache.owner[s]]
					if KFPoseCache.age[s] != 0 else [0, 0, 0])
			var want := (r[i]["slots"] as Array).map(func(b): return _ints(b))
			if why == "" and str(slots) != str(want):
				why = "frame %d: the slots %s, the game's %s" % [i, str(slots), str(want)]
			if why != "":
				break
		if why == "":
			ok += 1
		elif first == "":
			first = why
	KFPoseCache.flush()
	print("poses kept: %d of %d runs of the game's own twelve slots, %d models asked for" % [ok, runs.size(), asks])
	if first != "":
		print("  first difference: " + first)
	return ok == runs.size()


# The models read into the heap as they are seen: models.gd's keep, its blocks
# and its reads against the game's own runs (tools/models.py) -- every block of
# the heap, its place, state, size and owner, after every frame.
# @port check -- KFModels.keep and leave against modelcheck.json
func _models_kept() -> bool:
	var f := FileAccess.open("res://modelcheck.json", FileAccess.READ)
	if f == null:
		print("models kept: no modelcheck.json")
		return true
	var ok := 0
	var frames := 0
	var first := ""
	var runs: Array = JSON.parse_string(f.get_as_text())["runs"]
	var disc := KFAudio.get_audio().disc
	for r in runs:
		disc.ring.clear()
		KFModels.start()
		var lv := int(r["level"])
		var why := ""
		for i in (r["steps"] as Array).size():
			var s: Dictionary = r["steps"][i]
			var marks := []
			for of in s["marks"]:
				var b := PackedByteArray()
				b.resize(0x118)
				for k in of:
					b[int(k)] = 1
				marks.append(b)
			KFModels.keep(0, 0, 0x80, marks[0], 0x80)
			KFModels.keep(0, 0x80, 0x100, marks[1], 0x118)
			KFModels.keep(1, 32 * lv, 32 * lv + KFModels.LEVEL, marks[2], 0x20)
			for _e in int(s["ends"]):
				disc.wait_head()
			if s["left"]:
				KFModels.leave(lv)
			frames += 1
			var want := str((s["blocks"] as Array).map(func(b): return _ints(b)))
			var got := str(KFModels.blocks())
			if got != want:
				why = "frame %d: godot %s, the game %s" % [i, got.left(400), want.left(400)]
				break
		if why == "":
			ok += 1
		elif first == "":
			first = "level %d, %s" % [lv, why]
	disc.ring.clear()
	KFModels.on = false
	KFModels.given = true
	print("models kept: %d of %d runs of the game's own models_keep, %d frames, every block of the heap" % [ok, runs.size(), frames])
	if first != "":
		print("  first difference: " + first)
	return ok == runs.size()


# A bank read off the disc in pieces and sent a piece a frame: audio.gd's
# vab_load, _vab_step and vab_upload against the game's own runs
# (tools/banks.py load_runs) -- the slots, the chunks and the library's ids
# after the asking, after every read and after every frame's upload, the
# sectors each read asks and the bytes each piece sends.
# @port check -- KFAudio.vab_load and what follows it against bankcheck.json's loads
func _bank_loads(runs: Array) -> bool:
	var ok := 0
	var steps := 0
	var first := ""
	for r in runs:
		var au := KFAudio.new()
		var b: Dictionary = r["before"]
		au.slots = {}
		au.chunk_of = {}
		au.loaded = {}
		au.spell_region = int(r["region"])
		au.disc.ring.clear()
		for k in b["vab"]:
			au.slots[int(k)] = int(b["vab"][k])
		for k in b["chunk_of"]:
			au.chunk_of[int(k)] = int(b["chunk_of"][k])
		au.chunk_status = _ints(b["status"])
		au.lib.open = PackedByteArray(_ints(r["lib"]))
		au.vab_load(int(r["pair"]), int(r["slot"]))
		var why := ""
		for x in r["log"]:
			var head: Dictionary = {} if au.disc.ring.is_empty() else au.disc.ring[0]
			var a: Dictionary = {}
			match str(x[0]):
				"read":
					if head.is_empty() or int(head["sectors"]) != int(x[2]):
						why = "a read of %d sectors, godot's %s" % [int(x[2]), str(head.get("sectors", "none"))]
				"in":
					if not head.is_empty():
						au.disc.wait_head()
					a = x[1]
				"send":
					au.vab_upload()
					if au.lib.sent != int(x[1]):
						why = "a piece of %d bytes, godot's %d" % [int(x[1]), au.lib.sent]
				_:
					a = x[1]
			if why == "" and not a.is_empty():
				steps += 1
				for slot in 0xB3:
					if int(au.slots.get(slot, -1)) != int(a["vab"].get(str(slot), -1)) \
							or int(au.chunk_of.get(slot, -1)) != int(a["chunk_of"].get(str(slot), -1)):
						why = "%s: slot 0x%x: godot %d in %d, the game %d in %d" % [str(x[0]), slot,
							int(au.slots.get(slot, -1)), int(au.chunk_of.get(slot, -1)),
							int(a["vab"].get(str(slot), -1)), int(a["chunk_of"].get(str(slot), -1))]
						break
				if why == "" and str(au.chunk_status) != str(_ints(a["status"])):
					why = "%s: chunks: godot %s, the game %s" % [str(x[0]), str(au.chunk_status), str(_ints(a["status"]))]
				if why == "" and str(Array(au.lib.open)) != str(_ints(x[2])):
					why = "%s: ids: godot %s, the game %s" % [str(x[0]), str(Array(au.lib.open)), str(_ints(x[2]))]
			if why != "":
				break
		if why == "" and not au.disc.ring.is_empty():
			why = "the load not over"
		if why == "":
			ok += 1
		elif first == "":
			first = "pair %d into slot 0x%x: %s" % [int(r["pair"]), int(r["slot"]), why]
		au.free()
	print("sound banks: %d of %d loads as the game's own vab_load has them to the last piece, %d states on the way" % [ok, runs.size(), steps])
	if first != "":
		print("  first difference: " + first)
	return ok == runs.size()


# The creatures' sound banks: audio.gd's keep_banks against tools/banks.py's
# keep (which the game's own sound_banks_keep holds) -- the slots' vab ids
# and chunks, the chunks' states, and the reads and closes asked, in order.
# @port check -- KFAudio.keep_banks against bankcheck.json
func _banks() -> bool:
	var f := FileAccess.open("res://bankcheck.json", FileAccess.READ)
	if f == null:
		print("sound banks: no bankcheck.json")
		return true
	var d = JSON.parse_string(f.get_as_text())
	var au := KFAudio.new()
	au.dry = true
	var ok := 0
	var n := 0
	var first := ""
	for r in d["runs"]:
		var b: Dictionary = r["before"]
		au.slots = {}
		au.chunk_of = {}
		au.loaded = {}
		au.calls = []
		for k in b["vab"]:
			au.slots[int(k)] = int(b["vab"][k])
		for k in b["chunk_of"]:
			au.chunk_of[int(k)] = int(b["chunk_of"][k])
		au.chunk_status = _ints(b["status"])
		au.keep_banks(PackedByteArray(_ints(r["marks"])))
		var a: Dictionary = r["after"]
		var why := ""
		for slot in range(0x33, 0xB3):
			var want_vab := int(a["vab"].get(str(slot), -1))
			var want_c := int(a["chunk_of"].get(str(slot), -1))
			if int(au.slots.get(slot, -1)) != want_vab or int(au.chunk_of.get(slot, -1)) != want_c:
				why = "slot 0x%x: godot %d in %d, python %d in %d" % [slot, int(au.slots.get(slot, -1)),
					int(au.chunk_of.get(slot, -1)), want_vab, want_c]
				break
		if why == "" and str(au.chunk_status) != str(_ints(a["status"])):
			why = "chunks: godot %s, python %s" % [str(au.chunk_status), str(_ints(a["status"]))]
		if why == "" and str(au.calls) != str(_ints(r["calls"])):
			why = "calls: godot %s, python %s" % [str(au.calls), str(_ints(r["calls"]))]
		n += 1
		if why == "":
			ok += 1
		elif first == "":
			first = "run %d %s" % [n, why]
	au.free()
	if not _bank_loads(d.get("loads", [])):
		first = "the loads" if first == "" else first
		n += 1
	print("sound banks: %d of %d runs of keep_banks as tools/banks.py keeps them (whose model the game's own sound_banks_keep holds)" % [ok, n])
	if first != "":
		print("  first difference: " + first)
	return ok == n

# The sounds of a place: ambient.gd's zone against tools/ambient.py's (which
# the game's own stretch of render_walk holds) -- the clock, the bank's mark
# and the sound with its loudness.
# @port check -- KFAmbient.zone against ambientcheck.json
func _ambient() -> bool:
	var f := FileAccess.open("res://ambientcheck.json", FileAccess.READ)
	if f == null:
		print("the zones' sounds: no ambientcheck.json")
		return true
	var d = JSON.parse_string(f.get_as_text())
	var ok := 0
	var first := ""
	for c in d["cases"]:
		var z := {}
		for key in c["zone"]:
			z[key] = int(c["zone"][key])
		var p: Array = _ints(c["player"])
		var got := KFAmbient.zone(z, Vector3i(p[0], p[1], p[2]), int(c["vblank"]), int(c["slot"]))
		var want := [int(c["mark"]), _ints(c["sound"])]
		if str(got) == str(want) and int(z["clock"]) == int(c["clock"]):
			ok += 1
		elif first == "":
			first = "case %d: godot %s clock %d, python %s clock %d" % [ok + 1, str(got),
				int(z["clock"]), str(want), int(c["clock"])]
	print("the zones' sounds: %d of %d as tools/ambient.py zone makes them (whose the game's own render_walk holds) -- the clock, the bank's mark, the sound and its loudness" % [ok, d["cases"].size()])
	if first != "":
		print("  first difference: " + first)
	return ok == d["cases"].size()


# The light a model is drawn with: light.gd's model_light against
# tools/lighting.py's (which the game's own draw_model_plain holds) -- the
# light and colour matrices, the background and the fog's near and far.
# @port check -- KFLight.model_light against lightcheck.json
func _light() -> bool:
	var f := FileAccess.open("res://lightcheck.json", FileAccess.READ)
	if f == null or coll.look.is_empty():
		print("the light: no lightcheck.json, or no tile_look in coll00.json")
		return true
	var d = JSON.parse_string(f.get_as_text())
	var ok := 0
	var first := ""
	for c in d["cases"]:
		var got: Array = KFLight.model_light(coll.look, int(c["cls"]), int(c["tint"]), int(c["fade"]),
			_ints(c["rot"]))
		var want := [_ints(c["light"]), _ints(c["colour"]), _ints(c["bk"]), _ints(c["fog"])]
		if str(got) == str(want):
			ok += 1
		elif first == "":
			first = "case %d: godot %s, python %s" % [ok + 1, str(got), str(want)]
	# an object's: object_light past its cell
	var ook := 0
	var objs: Array = d.get("objects", [])
	for c in objs:
		var got: Array = KFLight.object_light(coll.look, coll, int(c["cls"]), int(c["flags3"]),
			int(c["tint"]), int(c["fade"]), _ints(c["angles"]))
		var want := [str(c["how"]), [_ints(c["light"]), _ints(c["colour"]), _ints(c["bk"]), _ints(c["fog"])]]
		if str(got) == str(want):
			ook += 1
		elif first == "":
			first = "object case %d: godot %s, python %s" % [ook + 1, str(got), str(want)]
	var rates: Array = _ints(d.get("rates", []))
	var rok := 0
	for fl in rates.size():
		if KFLight.semi_rate(fl) == int(rates[fl]):
			rok += 1
		elif first == "":
			first = "flags 0x%x: godot rate %d, python %d" % [fl, KFLight.semi_rate(fl), int(rates[fl])]
	print("the light: %d of %d as tools/lighting.py model_light makes them (whose the game's own draw_model_plain holds) -- the light and colour matrices, the background, the fog; %d of %d objects as its object_light (whose the game's own object loop holds); %d of %d draw flags to the walker's rate" % [ok, d["cases"].size(), ook, objs.size(), rok, rates.size()])
	if first != "":
		print("  first difference: " + first)
	return ok == d["cases"].size() and ook == objs.size() and rok == rates.size()


# @port check -- a kind of aicheck.json as ai.gd takes one
func _ai_kind(kd: Dictionary) -> Dictionary:
	var recs := []
	for r in kd["behaviours"]:
		recs.append((r as Array).map(func(x): return int(x)))
	return {"accel": int(kd["accel"]), "turn_accel": int(kd["turn_accel"]),
		"fall": int(kd["fall"]), "radius": int(kd["radius"]),
		"height": int(kd["height"]), "behaviours": recs,
		"model_byte": int(kd.get("model_byte", 0)), "scale": int(kd.get("scale", 0x1000)),
		"gold": int(kd.get("gold", 0))}


# ai.gd with the world stood in for as tools/ai.py arm_check stands it in:
# a step answers the case's script and moves nothing, the vertical move does
# nothing, and both are counted.
# A library that logs the music's calls sound_end makes, for its case.
class SpyLib extends KFLibSnd:
	var spy_log := []
	func seq_set_vol(seq: int, left: int, right: int) -> void:
		spy_log.append([2, seq, left, right])
	func seq_stop(seq: int) -> void:
		spy_log.append([3, seq, 0, 0])
	func seq_close(seq: int) -> void:
		spy_log.append([4, seq, 0, 0])


class StubAI extends KFCreatureAI:
	var steps := []
	var mv := 0
	var answers := []
	var vertices := []
	var asked_v := []

	# actor_vertex_point as arm_check answers it: its script in turn
	func vtx(a: Dictionary, v: int) -> Array:
		asked_v.append([v, int(a["clock"]) & 0xFFFF])
		return vertices[(asked_v.size() - 1) % vertices.size()]

	# actor_move_horizontal as arm_check answers it
	func move_horizontal(a: Dictionary, flags: int, _others: Array, _player: Vector3i) -> int:
		steps.append([flags, s16(int(a["vx"])), s16(int(a["vz"]))])
		return int(answers[(steps.size() - 1) % answers.size()])

	# actor_move_vertical as arm_check stands it in
	func move_vertical(_a: Dictionary, _kind: Dictionary, _others := [], _player = null) -> Array:
		mv += 1
		return []

	var fly := []
	var floors := []
	var asked_q := []
	var asked_c := []
	var n_fly := 0
	var n_cell := 0

	# collide_query of a flier's next height, as arm_check answers it
	func fly_query(_a: Dictionary, x: int, y: int, z: int, _others: Array, _player: Vector3i) -> int:
		asked_q.append([x, y, z])
		n_fly += 1
		return int(fly[(n_fly - 1) % fly.size()])

	# collide_at_cell at a flier's home, as arm_check answers it
	func floor_at(layer: int, x: int, z: int, _r: int, _h: int) -> int:
		asked_c.append([layer, x, z])
		n_cell += 1
		return int(floors[(n_cell - 1) % floors.size()])

	var answer := 0
	var switched := []

	# collide_query as the let-go part asks it, the case's answer
	func let_go_query(_a: Dictionary, _player: Vector3i) -> int:
		return answer

	var stub_switch := false

	# actor_switch_op, logged where the tail's check stands it in; the arms'
	# own (0x1c, 0x1e) switch
	func switch_op(a: Dictionary, kind: Dictionary, op: int) -> void:
		if stub_switch:
			switched.append(["switch", op])
		else:
			super.switch_op(a, kind, op)


var _roll_list := []
var _rolled := 0


# A part placed by its leader: ai.gd follow against tools/ai.py's (which the
# game's own tail holds, tail_check) -- the part's fields and the calls.
# @port check -- KFCreatureAI.follow against aicheck.json's tails
func _ai_tails(cases: Array) -> bool:
	var ai := StubAI.new()
	ai.coll = coll
	ai.stub_switch = true
	var ok := 0
	var first := ""
	var to_gd := {"flags": "eflags", "x": "px", "y": "py", "z": "pz", "yaw": "ry", "vertex": "fx"}
	for c in cases:
		var pair := []
		for which in ["part", "leader"]:
			var d := {}
			for key in c[which]:
				d[to_gd.get(key, key)] = int(c[which][key])
			pair.append(d)
		var a: Dictionary = pair[0]
		var lead: Dictionary = pair[1]
		var pt: Array = _ints(c["point"])
		ai.vertex_point = func(_l, _v): return pt
		ai.answer = int(c["answer"])
		ai.switched = []
		ai.follow(a, lead, {"offset": _ints(c["offset"]), "behaviours": []}, Vector3i.ZERO)
		var why := ""
		for key in c["after"]:
			var gk: String = to_gd.get(key, key)
			var want := int(c["after"][key])
			var got := int(a.get(gk, 0))
			if key == "st" and a.get("dormant", false):
				got = 0
			if got != want:
				why = "%s: godot %d, python %d" % [key, got, want]
				break
		if why == "" and str(ai.switched) != str(_ints(c["calls"])):
			why = "calls: godot %s, python %s" % [str(ai.switched), str(c["calls"])]
		if why == "":
			ok += 1
		elif first == "":
			first = "case %d %s" % [ok + 1, why]
	print("creature parts: %d of %d placed, let go, put to sleep or killed by their leaders as tools/ai.py follow does (whose tail the game's own holds)" % [ok, cases.size()])
	if first != "":
		print("  first difference: " + first)
	return ok == cases.size()


# @port check -- rand answering a case's list in turn
func _roll() -> int:
	_rolled += 1
	return int(_roll_list[_rolled - 1]) if _rolled <= _roll_list.size() else 0


# actor_tick's arms: ai.gd's tick a frame at a time against tools/ai.py's
# (which the game's own holds, arm_check) on every level's creatures, the
# world stood in for alike: every field, the record, the steps asked, the
# vertical moves, the sounds and notes, the volley's entries, the blows with
# actor_blow's eight arguments, the going and the rolls drawn.
# @port check -- KFCreatureAI.tick against aicheck.json's arms
func _ai_arms() -> bool:
	var f := FileAccess.open("res://aicheck.json", FileAccess.READ)
	if f == null:
		print("creature arms: no aicheck.json")
		return true
	var d = JSON.parse_string(f.get_as_text())
	if not d.has("arms"):
		print("creature arms: none in aicheck.json")
		return true
	var names: Array = d["fields"]
	var sizes: Array = _ints(d["sizes"])
	var ok := 0
	var n := 0
	var runs := 0
	var good_runs := 0
	var first := ""
	for c in d["arms"]:
		var brain := StubAI.new()
		brain.coll = coll
		brain.rand = Callable(self, "_roll")
		brain.answers = _ints(c["answers"])
		brain.fly = _ints(c.get("fly", [0]))
		brain.floors = _ints(c.get("floors", [0]))
		brain.cell_floor = Callable(brain, "floor_at")
		brain.vertices = _ints(c.get("vertices", [[0, 0, 0]]))
		brain.vertex_point = Callable(brain, "vtx")
		brain.swing = int(c["swing"])
		brain.paralysis = int(c["paralysis"])
		brain.level = int(c["lv"])
		brain.view_yaw = int(c["view_yaw"])
		brain.index = int(c["index"])
		var ob: Array = _ints(c["object"])
		brain.object_at = func(_slot: int) -> Dictionary:
			return {"state": ob[0], "lift": ob[1], "yaw": ob[2]}
		var lt := int(c.get("leader_turn", 0))      # actor_leader's +0x58, for 0xe
		brain.leader_of = func(_a: Dictionary) -> Dictionary:
			return {"turn": lt}
		var kind := _ai_kind(c["kind"])
		var recs: Array = kind["behaviours"]
		var a: Dictionary = _ints(c["a"])
		a["rec"] = recs[int(a["rec"])]
		var p: Array = _ints(c["player"])
		var player := Vector3i(p[0], p[1], p[2])
		_roll_list = _ints(c["rolls"])
		_rolled = 0
		var count := int(c["count"])
		var good := true
		runs += 1
		for fr in c["frames"]:
			count = (count + 1) & 0xFFFFFFFF
			brain.count = count
			brain.steps = []
			brain.mv = 0
			brain.asked_q = []
			brain.asked_c = []
			var nv := brain.asked_v.size()
			for key in ["heard", "fired", "drop", "retire", "vanish", "cued", "hits"]:
				a.erase(key)
			var blow := brain.tick(a, kind, player, [a])
			var dead: bool = a.get("retire", false) or a.get("vanish", false)
			var got := []
			for i in names.size():
				got.append(int(a.get(names[i], 0)) & ((1 << (8 * int(sizes[i]))) - 1))
			got.append(recs.find(a["rec"]) if a["rec"] != null else -1)
			got.append(brain.steps)
			got.append(brain.mv)
			got.append((a.get("heard", []) as Array).map(func(h): return (h as Array).slice(0, 2)))
			got.append((a.get("fired", []) as Array).size() if a.has("fired") else 0)
			got.append(blow)
			got.append((a.get("cued", []) as Array).map(func(h): return (h as Array).slice(0, 2)))
			got.append((a.get("hits", []) as Array).map(func(h): return (h as Array).map(
				func(x): return int(x) & 0xFFFFFFFF)))
			got.append(dead)
			got.append(_rolled)
			got.append(brain.asked_q + brain.asked_c)
			got.append(brain.asked_v.slice(nv))
			var want: Array = _ints(fr["fields"]) + [int(fr["rec"]), _ints(fr["steps"]),
				int(fr["mv"]), _ints(fr["heard"]), int(fr["fired"]), _ints(fr["blow"]),
				_ints(fr.get("cued", [])), _ints(fr.get("hits", [])),
				bool(fr["dead"]), int(fr["rolls"]), _ints(fr.get("asked", [])),
				_ints(fr.get("vtx", []))]
			n += 1
			if str(got) == str(want):
				ok += 1
			else:
				good = false
				if first == "":
					first = "level %d slot %d op 0x%x: godot %s, python %s" % [int(c["lv"]),
						int(c["index"]), int(a["op"]), str(got), str(want)]
				break
			if dead:
				break
		if good:
			good_runs += 1
	print("creature arms: %d of %d runs, %d of %d frames of actor_tick as tools/ai.py steps them (whose arms the game's own hold, every level), every field, the steps, sounds and rolls" % [good_runs, runs, ok, n])
	if first != "":
		print("  first difference: " + first)
	var parts := _ai_tails(d.get("tails", []))
	var falls := _ai_falls(d.get("verticals", []))
	var lobs := _ai_lobs(d.get("lobs", []))
	return ok == n and good_runs == runs and parts and falls and lobs


# ai.gd lob_to against the game's own sub_8004e27c (tools/ai.py lob_check's
# throws): the answer, and +0xd, +0x52, +0x3c, +0x68, +0x6a and +0x6c after.
# @port check -- KFCreatureAI.lob_to against aicheck.json's lobs
func _ai_lobs(cases: Array) -> bool:
	var brain := KFCreatureAI.new()
	brain.coll = coll
	var ok := 0
	var thrown := 0
	var first := ""
	for c0 in cases:
		var c: Array = _ints(c0)
		var keys := ["vst", "vy", "arc_y", "arc_h", "arc_v", "arc_g"]
		var a := {"px": c[1], "py": c[2], "pz": c[3]}
		for i in 6:
			a[keys[i]] = c[16 + i]
		var r := brain.lob_to(a, c[0], c[4], c[5], c[6], c[7], c[8])
		var got := [r]
		for k in keys:
			got.append(int(a[k]))
		var want: Array = c.slice(9, 16)
		if got == want:
			ok += 1
		elif first == "":
			first = "case %s: godot %s, the game %s" % [str(c.slice(0, 9)), str(got), str(want)]
		if int(want[0]) > 0:
			thrown += 1
	print("creature throws: %d of %d of the game's own sub_8004e27c, %d thrown" % [ok, cases.size(), thrown])
	if first != "":
		print("  first difference: " + first)
	return ok == cases.size()


# ai.gd with collide_surface and collide_query answering a case's script,
# as tools/ai.py vertical_check stands them in, each call taken down with
# its arguments.
class FallAI extends KFCreatureAI:
	var scripted := {}
	var asked := []

	func v_surface(a: Dictionary) -> Array:
		asked.append(["surface", int(a["px"]), int(a["py"]), int(a["pz"]), int(a["radius"]) & 0xFFFF,
			(int(a["height"]) | ((int(a["eflags"]) & 0xC000) << 16)) & 0xFFFFFFFF])
		return (scripted["surface"] as Array).map(func(v): return int(v))

	func v_query(a: Dictionary, x: int, y: int, z: int, _others: Array, _player) -> Array:
		asked.append(["query", x, y, z, int(a["radius"]) & 0xFFFF,
			(int(a["height"]) | ((int(a["eflags"]) & 0xC000) << 16)) & 0xFFFFFFFF,
			3 if int(a["eflags"]) & 4 else 0x93])
		return (scripted["query"] as Array).map(func(v): return int(v))


# actor_move_vertical: ai.gd's against the game's own answers
# (aicheck.json's verticals, tools/ai.py vertical_check's cases on every
# level's kinds, the queries answered from a script): the height, the
# velocity, the state, the floor's layer, every query with its arguments
# and the blow on the player.
# @port check -- KFCreatureAI.move_vertical against the game's own, through aicheck.json
func _ai_falls(cases: Array) -> bool:
	var ok := 0
	var hits := 0
	var first := ""
	for c in cases:
		var ai := FallAI.new()
		ai.scripted = c["script"]
		var g: Dictionary = c["a"]
		var a := {"px": int(g["x"]), "py": int(g["y"]), "pz": int(g["z"]), "vy": int(g["vy"]),
			"vst": int(g["vst"]), "eflags": int(g["flags"]), "radius": int(g["radius"]),
			"height": int(g["height"]), "arc_y": int(g["arc_y"]), "arc_v": int(g["arc_v"]),
			"arc_g": int(g["arc_g"]), "floor": int(g["floor"])}
		var kind := {"fall": int(c["kind"]["fall"]), "crush": int(c["kind"]["crush"])}
		var blow: Array = ai.move_vertical(a, kind)
		var w: Dictionary = c["want"]
		var got := [s32(int(a["py"])), KFCreatureAI.s16(int(a["vy"])), int(a["vst"]) & 0xFF,
			int(a["floor"]) & 0xFF]
		var want := [int(w["y"]), int(w["vy"]), int(w["vst"]), int(w["floor"])]
		var calls = _ints_deep(c["calls"])
		var hit_want = _ints_deep(c["hits"])
		var hit_got := [] if blow.is_empty() else [blow]
		hits += (c["hits"] as Array).size()
		var why := ""
		if got != want:
			why = "the height, velocity, state and layer: godot %s, the game %s" % [str(got), str(want)]
		elif _ints_deep(ai.asked) != calls:
			why = "the queries: godot %s, the game %s" % [str(ai.asked), str(calls)]
		elif _ints_deep(hit_got) != hit_want:
			why = "the blow: godot %s, the game %s" % [str(hit_got), str(hit_want)]
		if why == "":
			ok += 1
		elif first == "":
			first = "%s: %s" % [str(g), why]
	print("creature falls: %d of %d runs of actor_move_vertical as the game's own over every level's kinds (tools/ai.py vertical_check), %d blows on the player" % [ok, cases.size(), hits])
	if first != "":
		print("  first difference: " + first)
	return ok == cases.size()


# @port check -- a word sign-extended, as the game's own were compared
static func s32(v: int) -> int:
	v &= 0xFFFFFFFF
	return v - 0x100000000 if v >= 0x80000000 else v


# Choosing: ai.gd's score over every record of the creature's kind and then
# its pick, against tools/ai.py's (which the game's own actor_behaviour and
# actor_pick hold, score_check) on every level's kinds, every arm of the
# switch among them: each score -- anything under -2 as never -- the flags
# after, and what pick leaves.
# @port check -- KFCreatureAI.score and pick against aicheck.json's scores
func _ai_scores() -> bool:
	var f := FileAccess.open("res://aicheck.json", FileAccess.READ)
	if f == null:
		print("creature scores: no aicheck.json")
		return true
	var d = JSON.parse_string(f.get_as_text())
	var brain := KFCreatureAI.new()
	brain.coll = coll
	brain.rand = Callable(self, "_lcg")
	var ok := 0
	var n := 0
	var first := ""
	for c in d["scores"]:
		var kind := _ai_kind(c["kind"])
		var recs: Array = kind["behaviours"]
		var p: Array = _ints(c["player"])
		var player := Vector3i(p[0], p[1], p[2])
		var dist := int(c["dist"])
		brain.swing = int(c["swing"])
		brain.paralysis = int(c["paralysis"])
		brain.level = int(c["lv"])
		var got := []
		for way in 2:
			var a: Dictionary = _ints(c["a"])
			a["rec"] = recs[int(a["rec"])] if int(a["rec"]) >= 0 else null
			_seed = int(c["seed"])
			if way == 0:
				for rec in recs:
					got.append(maxi(brain.score(a, rec, dist, player), -3))
				got.append(int(a["eflags"]))
			else:
				brain.pick(a, kind, player, dist)
				got += [recs.find(a["rec"]) if a["rec"] != null else -1, int(a["op"]),
					int(a["phase"]), int(a["prev"]), int(a["eflags"])]
		var want: Array = _ints(c["scores"]) + [int(c["flags"])] + _ints(c["pick"])
		n += 1
		if got == want:
			ok += 1
		elif first == "":
			first = "level %d case %d: godot %s, python %s" % [int(c["lv"]), n, str(got), str(want)]
	print("creature scores: %d of %d creatures, every record's score and the pick, as tools/ai.py chooses (whose actor_behaviour and actor_pick the game's own hold, every level's kinds)" % [ok, n])
	if first != "":
		print("  first difference: " + first)
	return ok == n


func _one_run(d: Dictionary, run: Dictionary) -> bool:
	var kd: Dictionary = d["kinds"][str(int(run["kind"]))]
	var recs := []
	for r in kd["behaviours"]:
		var raw := []
		for v in r:
			raw.append(int(v))
		recs.append(raw)
	var kind := {"accel": int(kd["accel"]), "turn_accel": int(kd["turn_accel"]),
		"fall": int(kd["fall"]), "radius": int(kd["radius"]),
		"height": int(kd["height"]), "behaviours": recs}
	var st: Array = run["start"]
	var a := {"px": int(st[0]), "py": int(st[1]), "pz": int(st[2]), "ry": int(st[3]),
		"eflags": int(st[4])}
	var brain := KFCreatureAI.new()
	brain.coll = coll
	_seed = int(run["seed"])
	brain.rand = Callable(self, "_lcg")
	KFCreatureAI.wake(a, kind)
	a["ry"] = int(st[3])
	var bad := 0
	var first := ""
	var frames: Array = run["frames"]
	for i in frames.size():
		var q: Array = run["path"][i]
		var p := Vector3i(int(q[0]), int(q[1]), int(q[2]))
		if (i & 3) == 0:
			brain.pick(a, kind, p)
		brain.tick(a, kind, p, [a])
		var want: Array = frames[i]
		var got := [int(a["px"]), int(a["py"]), int(a["pz"]), int(a["ry"]) & 0xFFFF, int(a["op"])]
		if got != [int(want[0]), int(want[1]), int(want[2]), int(want[3]), int(want[4])]:
			bad += 1
			if first == "":
				first = "frame %d: godot %s python %s" % [i, str(got), str(want)]
	print("creature run: %d of %d frames of level 0's slot %d (kind %d) where tools/ai.py puts it"
		% [frames.size() - bad, frames.size(), int(run["slot"]), int(run["kind"])])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


func _init() -> void:
	KFDisc.timed = false                   # its runs of the game's have every read in at once
	coll = KFCollision.new()
	if not coll.load_from("res://coll00.json"):
		print("FAIL: no collision data")
		quit(1)
		return
	print("loaded: %d cells, %d shapes, radius %d, body %d" % [
		coll.cells.size() / 6, coll.shapes.size(), coll.radius, coll.body])

	var f := FileAccess.open("res://movecheck00.json", FileAccess.READ)
	if f == null:
		print("FAIL: no movement reference (rerun tools/gdcoll.py)")
		quit(1)
		return
	var doc = JSON.parse_string(f.get_as_text())
	if not _vertical(doc):
		quit(1)
		return
	if not _steps(doc):
		quit(1)
		return
	if not _creature_steps(doc):
		quit(1)
		return
	if not _fences(doc):
		quit(1)
		return
	if not _ai_run():
		quit(1)
		return
	if not _ai_holds():
		quit(1)
		return
	if not _ai_scores():
		quit(1)
		return
	if not _ai_arms():
		quit(1)
		return
	if not _view():
		quit(1)
		return
	if not _poses_kept():
		quit(1)
		return
	if not _models_kept():
		quit(1)
	if not _banks():
		quit(1)
		return
	if not _ambient():
		quit(1)
		return
	if not _light():
		quit(1)
		return
	if not _levels():
		quit(1)
		return
	if not _angles():
		quit(1)
		return
	if not _scripts():
		quit(1)
		return
	if not _damage():
		quit(1)
		return
	if not _knock():
		quit(1)
		return
	if not _player_frames():
		quit(1)
		return
	if not _actor_frames():
		quit(1)
		return
	if not _against():
		quit(1)
		return
	if not _objtable():
		quit(1)
		return
	if not _coming_in():
		quit(1)
		return
	if not _light_table():
		quit(1)
		return
	if not _weapon():
		quit(1)
		return
	if not _anim():
		quit(1)
		return
	if not _effects():
		quit(1)
		return
	if not _vram_left():
		quit(1)
		return
	if not _fx_pages():
		quit(1)
		return
	if not _lifts():
		quit(1)
		return
	if not _chests():
		quit(1)
		return
	if not _seals():
		quit(1)
		return
	if not _fades():
		quit(1)
		return
	if not _sounds():
		quit(1)
		return
	if not _seqopen():
		quit(1)
		return
	if not _seqplay():
		quit(1)
		return
	if not _seqtick():
		quit(1)
		return
	if not _libsnd():
		quit(1)
		return
	if not _spu():
		quit(1)
		return
	if not _carry():
		quit(1)
		return
	if not _use_items():
		quit(1)
		return
	if not _hooks():
		quit(1)
		return
	if not _level_ins():
		quit(1)
		return
	if not _trigger_runs():
		quit(1)
		return
	if not _give_takes():
		quit(1)
		return
	if not _ticks():
		quit(1)
		return
	if not _ticks_whole():
		quit(1)
		return
	if not _deaths():
		quit(1)
		return
	if not _scenes():
		quit(1)
		return
	if not _levers():
		quit(1)
		return
	if not _traps():
		quit(1)
		return
	if not _warps():
		quit(1)
		return
	if not _teleports():
		quit(1)
		return
	if not _lake_runs():
		quit(1)
		return
	if not _barrels():
		quit(1)
		return
	if not _fountains():
		quit(1)
		return
	if not _ending():
		quit(1)
		return
	if not _title_menu():
		quit(1)
		return
	if not _inscriptions():
		quit(1)
		return
	if not _conversations():
		quit(1)
		return
	if not _menus():
		quit(1)
		return
	if not _map_view():
		quit(1)
		return
	if not _card_question():
		quit(1)
		return
	if not _sage():
		quit(1)
		return
	if not _records():
		quit(1)
		return
	if not _smith():
		quit(1)
		return
	if not _pause_screen():
		quit(1)
		return
	if not _equip():
		quit(1)
		return
	if not _directions():
		quit(1)
		return
	if not _objects():
		quit(1)
		return
	if not _routines():
		quit(1)
		return
	if not _music():
		quit(1)
		return
	if not _looks():
		quit(1)
		return
	if not _saves():
		quit(1)
		return
	if not _run():
		quit(1)
		return
	if not _take_hit():
		quit(1)
		return
	if not _status_tick():
		quit(1)
		return
	if not _casting():
		quit(1)
		return
	if not _worn():
		quit(1)
		return
	if not _props():
		quit(1)
		return
	if not _attacks():
		quit(1)
		return
	if not _creature_hits():
		quit(1)
		return
	if not _strike_areas():
		quit(1)
		return
	if not _level_states():
		quit(1)
		return
	KFAudio.release()
	quit(0)


# The port against the game's own code, with nothing between
# (tools/against.py): each case is what a routine of the game read before
# writing, what it left, the sounds it asked for and the rand it drew. A
# fresh copy of the port's script takes the inputs through its MEM (and
# mem_set for what it works out), its function is called as the case's
# arguments say, and then every output byte must come back through MEM, every
# field the game left alone must be as it was, the sounds the same in order
# and the draws as many. An output byte MEM has no field for is a difference
# unless the case says why the port need not keep it.
func _against() -> bool:
	var path := "res://against.json"
	if not FileAccess.file_exists(path):
		print("against the game: no cases (tools/against.py --export)")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	var n := 0
	var bad := 0
	var first := ""
	var per := []
	var unkept := {}
	var au := KFAudio.get_audio()
	# the story flags and the level block are the port's statics, which a
	# case's MEM_WORKED puts its own into: as they were, after
	var keep_flags: Array = KFTalk.flags.duplicate()
	var keep_block: Array = KFGame.block.duplicate()
	var keep_minutes := KFGame.minutes
	var keep_kept: Dictionary = KFCard.kept.duplicate()
	var keep_binding: PackedInt32Array = KFPad.binding.duplicate()
	var keep_move := KFPad.move_type
	var keep_action := KFPad.action_type
	var keep_menu: Array = KFPad.menu_buttons.duplicate()
	for r in d["routines"]:
		var name := str(r["routine"])
		var ok := 0
		var allow: Dictionary = r["allow"]
		if str(r["script"]) in ["objtable", "static", "objplace"]:
			var t := _against_table(r) if str(r["script"]) == "objtable" else (
				_against_static(r) if str(r["script"]) == "static" else _against_loader(r))
			n += int(t[1])
			bad += int(t[1]) - int(t[0])
			if first == "" and str(t[2]) != "":
				first = str(t[2])
			per.append("%s %d/%d" % [name, int(t[0]), int(t[1])] + str(t[3]))
			continue
		for c in r["cases"]:
			n += 1
			var pl = load("res://" + str(r["script"])).new()
			pl.coll = coll
			KFTalk.flags = []             # each case from blank statics, and its own put in
			KFGame.block = []
			KFGame.minutes = 0
			KFCard.kept = {}
			var mem: Array = pl.mem_fields() if pl.has_method("mem_fields") else pl.MEM
			var worked: Array = pl.MEM_WORKED
			var inp := _runs(c["in"])
			var rom := _runs(c["rom"])
			for k in rom:
				inp[k] = rom[k]
			# the memory around it first, every field of it, then what it read
			var around := _runs(c.get("around", []))
			# (what the port works out of the memory around first, so that the
			# fields it is worked out of are the case's own after it)
			for e in worked:
				if _touches(around, int(e[0]), int(e[1])):
					pl.mem_set(int(e[0]), _value(around, int(e[0]), int(e[1]), bool(e[2]), 0))
			for e in mem:
				if _touches(around, int(e[0]), int(e[1])):
					_set_field(pl, e, _value(around, int(e[0]), int(e[1]), bool(e[2]), _field(pl, e)))
			for e in mem:
				if _touches(inp, int(e[0]), int(e[1])):
					_set_field(pl, e, _value(inp, int(e[0]), int(e[1]), bool(e[2]), _field(pl, e)))
			for e in worked:
				if _touches(inp, int(e[0]), int(e[1])):
					pl.mem_set(int(e[0]), _value(inp, int(e[0]), int(e[1]), bool(e[2]), 0))
			for k in _runs(c["in"]):
				if int(k) < 0x801FF000 or int(k) >= 0x801FF100:
					if not _kept(mem + worked, int(k)):
						unkept["%s 0x%x" % [name, int(k)]] = true
			var ents: Array = mem + worked
			var before := []
			for e in ents:
				before.append(_field(pl, e) if e.size() > 3 else int(pl.mem_get(int(e[0]))))
			au.hearing = true
			au.heard = []
			var draws: Array = (c["draws"] as Array).duplicate()
			var rnd := func() -> int: return int(draws.pop_front())
			var why := ""
			if not _against_call(name, pl, c, inp, rnd):
				why = "the self-test has no call for it"
			au.hearing = false
			var out := _runs(c["out"])
			var seen := {}
			for j in ents.size():
				var e: Array = ents[j]
				var a := int(e[0])
				var size := int(e[1])
				var v := _field(pl, e) if e.size() > 3 else int(pl.mem_get(a))
				if _touches(out, a, size):
					for i in size:
						seen[a + i] = true
						if out.has(a + i) and int(out[a + i]) != ((v >> (8 * i)) & 0xFF) and why == "":
							why = "0x%x: the game left 0x%02x, the port 0x%02x" % [a + i, int(out[a + i]), (v >> (8 * i)) & 0xFF]
				# one worked out (view_yaw) goes with what it is worked out of: held
				# still only where the case has it
				elif v != int(before[j]) and why == "" and (e.size() > 3 or _touches(around, a, size)
						or _touches(inp, a, size)):
					why = "0x%x: the game left it alone, the port made it %d (was %d)" % [a, v, int(before[j])]
			for k in out:
				if not seen.has(k) and not allow.has(str(k)) and why == "":
					why = "0x%x: the game wrote it, and the port keeps no field for it" % int(k)
			var calls := []
			for x in c["calls"]:
				calls.append((x as Array).map(func(v): return v if v is String else int(v)))
			if why == "" and str(au.heard) != str(calls):
				why = "the sounds: the game %s, the port %s" % [str(calls), str(au.heard)]
			var drawn: int = (c["draws"] as Array).size() - draws.size()
			if why == "" and drawn != int(c["rand"]):
				why = "rand: the game drew %d, the port %d" % [int(c["rand"]), drawn]
			pl.free()
			if why == "":
				ok += 1
			else:
				bad += 1
				if first == "":
					first = "%s(%s): %s" % [name, str(c["args"]), why]
		per.append("%s %d/%d" % [name, ok, (r["cases"] as Array).size()])
	KFTalk.flags = keep_flags
	KFGame.block = keep_block
	KFGame.minutes = keep_minutes
	KFCard.kept = keep_kept
	KFPad.binding = keep_binding
	KFPad.move_type = keep_move
	KFPad.action_type = keep_action
	KFPad.menu_buttons = keep_menu
	print("against the game: %d of %d cases of the game's own code, byte for byte -- %s" % [
		n - bad, n, ", ".join(per)])
	if not unkept.is_empty():
		print("  state it reads that the port keeps no field for: " + ", ".join(unkept.keys().slice(0, 8)))
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# The player's fields the block of the game's holds that MEM has no line for:
# nothing before the whole frame's check had to be told of them. buttons_prev
# is not among them: the port writes it as the next frame reads the pad.
const FRAME_FIELDS := [
	[0x801B24F4, 1, false, "magic_pause", -1], [0x801B2506, 2, false, "magic_meter", -1],
	[0x801B2508, 2, false, "strong_hits", -1], [0x801B250A, 2, false, "practice", 0],
	[0x801B250C, 2, false, "practice", 1], [0x801B250E, 2, false, "practice", 2],
	[0x801B2510, 2, false, "practice", 3], [0x801B2512, 2, false, "practice", 4],
	[0x801B2580, 4, false, "clock", -1], [0x801B25A6, 2, true, "wstate", "hit"],
	[0x801B25A8, 2, true, "wstate", "sound"], [0x801B25AE, 1, false, "wstate", "phase"],
	[0x801B25B2, 1, false, "wstate", "shots"], [0x801B25B3, 1, false, "wstate", "charged"],
	[0x801B25EA, 1, false, "shots", -1], [0x801B25EB, 1, false, "shot_gap", -1],
	[0x801B25EC, 1, false, "shot_delay", -1], [0x801B2630, 2, true, "cast_off", 0],
	[0x801B2632, 2, true, "cast_off", 1], [0x801B2634, 2, true, "cast_off", 2],
	[0x801B2608, 2, true, "seen", 0], [0x801B260A, 2, true, "seen", 1],
	[0x801B260C, 2, true, "seen", 2], [0x801B2664, 2, true, "speed_cap", -1],
	[0x801B2668, 2, true, "turn_cap", -1], [0x801B25EE, 1, false, "warped", -1],
	[0x801B2600, 2, true, "step", 0], [0x801B2602, 2, true, "step", 1], [0x801B2604, 2, true, "step", 2]]


# the landing's sound is KFSound's (tools/sound.py); here, which one it asks for
const FRAME_STAND_IN := """extends "res://player.gd"
func _to_godot() -> void:
	pass
func _landed(v: int) -> void:
	if v >= 0x140:
		KFAudio.get_audio().heard.append(["sound_play_2d", 7, (mini(v - 0x140, 0x380) >> 3) + 0x20])
"""


# effects.gd as the casts see it: the kinds' records, and each spawn as the
# game's is logged -- no slot had, as the game's stand-in answers
const FRAME_EFFECTS := """extends Node
var records := {}
var log := []
func collide_wrapper(_x: int, _y: int, _z: int, _r: int, _h: int) -> int:
	return 0
func spawn(a0: int, a1: int, kind: int, pt: PackedByteArray, args: Array) -> int:
	var out := [a0, a1, kind, pt.decode_s32(0), pt.decode_s32(4), pt.decode_s32(8)]
	for a in args:
		out.append([a.decode_s16(0), a.decode_s16(2), a.decode_s16(4)] if a is PackedByteArray else a)
	log.append(out)
	return 0 if kind == 0x51 or kind == 0x52 else -1     # an arrow's: tools/playframe.py EFFECT_SLOT
# the one slot, as effects.gd's table is written
var slot := PackedByteArray()
var coll
func _init() -> void:
	slot.resize(0x4C)
func w8(at: int, v: int) -> void:
	slot.encode_u8(at, v & 0xFF)
func w16(at: int, v: int) -> void:
	slot.encode_u16(at, v & 0xFFFF)
func w32(at: int, v: int) -> void:
	slot.encode_u32(at, v & 0xFFFFFFFF)
func u16(at: int) -> int:
	return slot.decode_u16(at)
func s16(at: int) -> int:
	return slot.decode_s16(at)
"""


# The player's whole frame, sequence after sequence (tools/playframe.py): a
# player.gd given the block the game's own player_controller began with, the
# level it stood on, the same pad and the same rand, its _tick run frame by
# frame, and after each every field of MEM and FRAME_FIELDS inside the block
# held to the game's bytes, and the sounds without a place to its own. A
# sequence stops at its first difference: what comes after is that one's.
# @port check -- player.gd _tick against the game's own player_controller, frame after frame
func _player_frames() -> bool:
	if not FileAccess.file_exists("res://playframes.json"):
		print("the player's frames: no cases (tools/playframe.py --export)")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://playframes.json"))
	var base := int(d["base"])
	var keep := [KFObjTable.bytes, KFObjTable.types, KFObjTable.level, KFPad.binding, KFPad.now, KFRand.next,
		KFTalk.flags.duplicate(), KFGame.block.duplicate(), KFMap.walked.duplicate(), KFPad.move_type,
		KFPad.action_type, KFGame.minutes, KFCard.kept.duplicate()]
	var au := KFAudio.get_audio()
	KFWeapon.load_from()
	if not KFAnim.models.has(KFWeapon.MODEL_KEY + 0x1B):
		KFAnim.load_from("res://anim00.json")      # the bows' models, whose vertices the arrow lies on
	var gd := GDScript.new()
	gd.source_code = FRAME_STAND_IN
	gd.reload()
	var fx = load("res://effects.gd").new()
	fx.load_records()
	var records: Dictionary = fx.records
	fx.free()
	var fxd := GDScript.new()
	fxd.source_code = FRAME_EFFECTS
	fxd.reload()
	var spawns := 0
	var n := 0
	var ok := 0
	var whole := 0
	var first := ""
	var level := -1
	var cl: KFCollision
	for s in d["sequences"]:
		if int(s["level"]) != level:
			level = int(s["level"])
			cl = _move_coll(coll, d["levels"][level])
		KFObjTable.bytes = (cl.get_meta("table") as PackedByteArray).duplicate()
		KFObjTable.types = cl.get_meta("types")
		var b: PackedByteArray = str(s["block"]).hex_decode()
		var pl = gd.new()
		pl.coll = cl
		pl.have_coll = true
		var top := Node.new()
		var fxs = fxd.new()
		fxs.name = "Effects"
		fxs.records = records
		fxs.coll = cl
		top.add_child(pl)
		top.add_child(fxs)
		pl.equip.load_tables()
		var fields := []
		for e in pl.MEM + FRAME_FIELDS:
			if int(e[0]) >= base and int(e[0]) + int(e[1]) <= base + b.size():
				fields.append(e)
		for e in pl.MEM_WORKED:
			if int(e[0]) >= base and int(e[0]) + int(e[1]) <= base + b.size():
				pl.mem_set(int(e[0]), _block_value(b, int(e[0]) - base, int(e[1]), bool(e[2])))
		for e in fields:
			_set_field(pl, e, _block_value(b, int(e[0]) - base, int(e[1]), bool(e[2])))
		if s.has("arrows"):
			for i in 2:
				pl.inventory.a[0x93 + i] = int(s["arrows"][i])
		KFPad.binding = PackedInt32Array((s["bind"] as Array).map(func(v): return int(v)))
		KFRand.next = int(s["seed"])
		var why := ""
		var f := 0
		for fr in s["frames"]:
			n += 1
			if why != "":
				continue
			var ch: Array = fr[1]
			for i in range(0, ch.size(), 2):
				b[int(ch[i])] = int(ch[i + 1])
			KFPad.now = int(fr[0])
			fxs.log = []
			au.heard = []
			au.hearing = true
			pl._tick(Vector3.ZERO)
			au.hearing = false
			for e in fields:
				var want := _block_value(b, int(e[0]) - base, int(e[1]), bool(e[2]))
				var got := _field(pl, e)
				if got != want and why == "":
					why = "0x%x (%s %s): the game %d, the port %d" % [int(e[0]), str(e[3]), str(e[4]), want, got]
			var snd := []
			for h in au.heard:
				if str(h[0]) == "sound_play_2d":
					snd.append([int(h[1]), int(h[2])])
			var asked := (fr[2] as Array).map(func(v): return [int(v[0]), int(v[1])])
			if why == "" and str(snd) != str(asked):
				why = "the sounds: the game %s, the port %s" % [str(asked), str(snd)]
			spawns += (fr[3] as Array).size()
			if why == "" and (fr[3] as Array).size() != fxs.log.size():
				why = "the effects: the game %s, the port %s" % [str(fr[3]), str(fxs.log)]
			for i in (fxs.log.size() if why == "" else 0):
				var ge: Array = fr[3][i]
				var pe: Array = fxs.log[i]
				for j in pe.size():
					if pe[j] != null and why == "" and str(_whole(ge[j])) != str(pe[j]):
						why = "an effect: the game %s, the port %s" % [str(ge), str(pe)]
			if why == "" and fr.size() > 4:       # a bow's: the arrow on the string, and those left
				var left := [int(pl.inventory.a[0x93]), int(pl.inventory.a[0x94])]
				if fxs.slot.hex_encode() != str(fr[4][0]) or left != _whole(fr[4][1]):
					why = "the arrow: the game %s, the port %s" % [str(fr[4]), str([fxs.slot.hex_encode(), left])]
			if why == "":
				ok += 1
			elif first == "":
				first = "level %d, weapon %d, frame %d, pad 0x%x: %s" % [
					int(d["levels"][level]["level"]), int(s["weapon"]), f, int(fr[0]), why]
			f += 1
		whole += 1 if why == "" else 0
		if why != "" and OS.get_environment("KF_EACH") != "":
			print("    level %d weapon %d frame %d: %s" % [int(d["levels"][level]["level"]), int(s["weapon"]), f - 1, why])
		top.free()
	KFObjTable.bytes = keep[0]
	KFObjTable.types = keep[1]
	KFObjTable.level = keep[2]
	KFPad.binding = keep[3]
	KFPad.now = keep[4]
	KFRand.next = keep[5]
	KFTalk.flags = keep[6]
	KFGame.block = keep[7]
	KFMap.walked = keep[8]
	KFPad.move_type = keep[9]
	KFPad.action_type = keep[10]
	KFGame.minutes = keep[11]
	KFCard.kept = keep[12]
	print("the player's frames: %d of %d frames of the game's own player_controller, %d of %d sequences whole, %d effects asked for" % [
		ok, n, whole, (d["sequences"] as Array).size(), spawns])
	if first != "":
		print("  first difference: " + first)
	return ok == n


# actors.gd with a volley logged by its creature, a model's vertex answered
# as tools/actorframe.py vertex_of answers it, and the sounds counted
const ACTOR_FRAME := """extends "res://actors.gd"
var fired := []
func _launch(a: Dictionary, _kind: Dictionary, shots: Array) -> void:
	for i in shots.size():
		fired.append(int(a["slot"]))
func vertex_offset(_a: Dictionary, v: int) -> Array:
	return [((v * 37) & 0x3FF) - 0x200, -((v * 53) & 0x3FF), ((v * 71) & 0x3FF) - 0x200]
func _heard(a: Dictionary) -> void:
	a.erase("heard")
	a.erase("cued")
func _dying(_k: int) -> void:
	pass
"""
# player.gd with player_take_hit logged as the game's eleven arguments and the point
const ACTOR_FRAME_PLAYER := """extends "res://player.gd"
var hits := []
func _hit(a: Array, effect: int, scale: int, pct: int, at: Vector3i, _has_at := true) -> void:
	hits.append([a[0], a[1], a[2], effect, a[3], a[4], a[5], a[6], a[7], scale, pct, at.x, at.y, at.z])
"""
# A creature's fields by the game's offsets: [the key, offset, bytes]
const ACTOR_FIELDS := KFActorTable.FIELDS


# The creatures' whole frame, sequence after sequence (tools/actorframe.py):
# actors.gd given the table the game's own actor_table_build made of a level,
# the player moved along the same path, _pass run frame by frame, and after
# each every awake creature's fields, the category and the state of every
# slot, the blows at the player, the volleys and where rand stands held to
# the game's own actor_tick_driver. A sequence stops at its first difference.
# @port check -- actors.gd _pass against the game's own actor_tick_driver, frame after frame
func _actor_frames() -> bool:
	if not FileAccess.file_exists("res://actorframes.json"):
		print("the creatures' frames: no cases (tools/actorframe.py --export)")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://actorframes.json"))
	var keep := [KFObjTable.bytes, KFObjTable.types, KFObjTable.level, KFRand.next, KFActorTable.bytes,
		KFActorTable.entities, KFActorTable.level, KFGame.level]
	var ad := GDScript.new()
	ad.source_code = ACTOR_FRAME
	ad.reload()
	var pd := GDScript.new()
	pd.source_code = ACTOR_FRAME_PLAYER
	pd.reload()
	var stride := KFActorTable.STRIDE
	var n := 0
	var ok := 0
	var whole := 0
	var awake := 0
	var first := ""
	var level := -1
	var cl: KFCollision
	var kinds := {}
	var recs := {}
	for s in d["sequences"]:
		if int(s["level"]) != level:
			level = int(s["level"])
			var lv: Dictionary = d["levels"][level]
			cl = _move_coll(coll, lv)
			kinds = ad.kinds_of(lv["kinds"])
			recs = lv["recs"]
			KFActorTable.entities = str(lv["entities"]).hex_decode()
			KFGame.level = int(lv["level"])
		KFObjTable.bytes = (cl.get_meta("table") as PackedByteArray).duplicate()
		KFObjTable.types = cl.get_meta("types")
		var b: PackedByteArray = str(s["table"]).hex_decode()
		KFActorTable.bytes = b.duplicate()
		var top := Node.new()
		var pl = pd.new()
		pl.name = "Player"
		pl.coll = cl
		var an = ad.new()
		top.add_child(pl)
		top.add_child(an)
		an.player = pl
		an.coll = cl
		an.level = KFGame.level
		an.actors.resize(an.SLOTS)
		var rows := []
		for k in an.SLOTS:
			var r = KFActorTable.row(k)
			if r != null:
				rows.append(r)
		an.take_rows(rows)
		an.kinds = kinds
		an.ai = KFCreatureAI.new()
		an.ai.coll = cl
		an.ai.rand = Callable(an, "_rand")
		KFRand.next = int(s["seed"])
		an.frame = 0
		var why := ""
		var f := 0
		for fr in s["frames"]:
			n += 1
			if why != "":
				continue
			var ch: Array = fr[1]
			for i in range(0, ch.size(), 2):
				b[int(ch[i])] = int(ch[i + 1])
			var at: Array = _whole(fr[0])
			pl.gx = at[0]
			pl.gy = at[1]
			pl.gz = at[2]
			pl.facing = at[3]
			pl.wstate["clock"] = at[4]
			pl.hits = []
			an.fired = []
			an._pass(at[0], at[2])
			for k in an.SLOTS:
				var a = an.actors[k]
				if a == null or why != "":
					continue
				var o: int = stride * k
				var up: bool = int(b[o]) != 0xFF and int(b[o + 9]) == 1
				awake += 1 if up else 0
				for j in (ACTOR_FIELDS.size() if up else 2):
					var e: Array = ACTOR_FIELDS[j]
					var want := _block_value(b, o + int(e[1]), int(e[2]), false)
					var got := int(a.get(e[0], 0)) & ((1 << (8 * int(e[2]))) - 1)
					if got != want:
						why = "slot %d op 0x%x %s (+0x%x): the game %d, the port %d" % [
							k, int(b[o + 0xE]), str(e[0]), int(e[1]), want, got]
						break
				if up and why == "":
					var at60 := _block_value(b, o + 0x60, 4, false)
					var ri: int = (recs.get(str(int(b[o + 2])), []) as Array).map(
						func(v): return int(v)).find(at60)
					var mine := -1
					var list: Array = kinds[int(b[o + 2])]["behaviours"] if kinds.has(int(b[o + 2])) else []
					for i in list.size():
						if is_same(list[i], a.get("rec")):
							mine = i
					if ri != mine:
						why = "slot %d's behaviour: the game's record %d, the port's %d" % [k, ri, mine]
			if why == "" and str(_whole_all(fr[2])) != str(pl.hits):
				why = "the blows at the player: the game %s, the port %s" % [str(fr[2]), str(pl.hits)]
			if why == "" and str(_whole(fr[3])) != str(an.fired):
				why = "the volleys: the game %s, the port %s" % [str(fr[3]), str(an.fired)]
			if why == "" and KFRand.next != int(fr[5]):
				why = "rand: the game's stands at 0x%x, the port's at 0x%x" % [int(fr[5]), KFRand.next]
			if why == "":
				ok += 1
			elif first == "":
				first = "level %d frame %d: %s" % [KFGame.level, f, why]
			f += 1
		whole += 1 if why == "" else 0
		if why != "" and OS.get_environment("KF_EACH") != "":
			print("    level %d frame %d: %s" % [KFGame.level, f - 1, why])
		top.free()
	KFObjTable.bytes = keep[0]
	KFObjTable.types = keep[1]
	KFObjTable.level = keep[2]
	KFRand.next = keep[3]
	KFActorTable.bytes = keep[4]
	KFActorTable.entities = keep[5]
	KFActorTable.level = keep[6]
	KFGame.level = keep[7]
	print("the creatures' frames: %d of %d frames of the game's own actor_tick_driver, %d of %d sequences whole, %d of a creature awake" % [
		ok, n, whole, (d["sequences"] as Array).size(), awake])
	if first != "":
		print("  first difference: " + first)
	return ok == n


# @port check -- _whole over a list of lists
static func _whole_all(v: Array) -> Array:
	return v.map(func(x): return _whole(x))


# @port check -- a number out of JSON, or an array of them, as whole ones
static func _whole(v):
	return (v as Array).map(func(x): return int(x)) if v is Array else int(v)


# @port check -- n little-endian bytes at i of a block, signed or not
static func _block_value(b: PackedByteArray, i: int, n: int, signed: bool) -> int:
	var v := 0
	for j in n:
		v |= b[i + j] << (8 * j)
	if signed and v & (1 << (8 * n - 1)):
		v -= 1 << (8 * n)
	return v


# The port's object table (objtable.gd) as level 0's comes in: every record
# walk00.json has of the first frame -- its +0, +3, place, and its type's +0xc
# and +2 -- read out of the table as walk.gd now reads it; and a row of
# loot.gd views()' fields written and read back at the game's offsets.
func _objtable() -> bool:
	if not KFObjTable.load_level(0):
		print("the object table: no objtable00.bin")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://walk00.json"))
	var types: Array = d.get("types", [])
	var n := 0
	var bad := 0
	var first := ""
	for r in d["objects"]:
		n += 1
		var k := int(r[0])
		var typ := KFObjTable.u16(k, 6)
		var got := [k, KFObjTable.u8(k, 0), KFObjTable.u8(k, 3), KFObjTable.s32(k, 0x14),
			KFObjTable.s32(k, 0x1C), int(types[typ][0]) if typ < types.size() else -1,
			int(types[typ][1]) if typ < types.size() else -1]
		var want := (r as Array).map(func(v): return int(v))
		if got != want:
			bad += 1
			if first == "":
				first = "slot %d: the table %s, walk00.json %s" % [k, str(got), str(want)]
	var fields := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x7AB
	for i in 200:
		var k := rng.randi_range(0, KFObjTable.COUNT - 1)
		var o := {"b0": rng.randi_range(0, 255), "op": rng.randi_range(0, 255),
			"type": rng.randi_range(0, 0x14B), "state": rng.randi_range(0, 0xFFFF),
			"x": rng.randi_range(-0x80000, 0x80000), "z": rng.randi_range(-0x80000, 0x80000),
			"yaw": rng.randi_range(-0x8000, 0x7FFF), "lock": rng.randi_range(0, 255),
			"b40": rng.randi_range(0, 255), "scale": rng.randi_range(0, 0x2000),
			"h3c": rng.randi_range(0, 0xFFFF)}
		o["b3d"] = int(o["h3c"]) >> 8
		var was: Dictionary = LOOT_GD._view_of(k)
		o.merge(was)                       # the rest as it stands
		KFObjTable.put_changed(k, o, was)
		var back := [KFObjTable.u8(k, 0), KFObjTable.u8(k, 4), KFObjTable.u16(k, 6),
			KFObjTable.u16(k, 8), KFObjTable.s32(k, 0x14), KFObjTable.s32(k, 0x1C),
			KFObjTable.s16(k, 0x26), KFObjTable.u8(k, 0x38), KFObjTable.u8(k, 0x40),
			KFObjTable.u16(k, 0x2C), KFObjTable.u16(k, 0x30), KFObjTable.u16(k, 0x3C)]
		var want := [o["b0"], o["op"], o["type"], o["state"], o["x"], o["z"], o["yaw"],
			o["lock"], o["b40"], o["scale"], o["scale"], o["h3c"]]
		n += 1
		fields += want.size()
		if back != want:
			bad += 1
			if first == "":
				first = "put_changed of slot %d: %s back as %s" % [k, str(want), str(back)]
	# object_mode through a loot row, as the chests and the seals call it: which
	# byte it takes away is the type's class's, read off the level's type rows
	var classes := 0
	for typ in 0x14C:
		var cls := KFObjTable.type_u8(typ, 0)
		var at: int = {0x14: 0x3E, 0x0D: 0x3E, 0x53: 0x3E, 0x09: 0x3C, 0x15: 0x3C}.get(cls, 0x38)
		for i in KFObjTable.STRIDE:
			KFObjTable.put(7, i, 1, 0x77)
		KFObjTable.put(7, 6, 2, typ)
		var r := KFObjRec.new()
		r.k = 7
		LOOT_GD.thing_mode(r, 0, 0)
		var got := [KFObjTable.u8(7, 0x38), KFObjTable.u8(7, 0x3C), KFObjTable.u8(7, 0x3E)]
		var want := [0 if at == 0x38 else 0x77, 0 if at == 0x3C else 0x77, 0 if at == 0x3E else 0x77]
		n += 1
		classes += 1 if at != 0x38 else 0
		if got != want:
			bad += 1
			if first == "":
				first = "object_mode 0 on type 0x%x, class 0x%x: +0x38, +0x3c, +0x3e %s, wants %s" % [
					typ, cls, str(got), str(want)]
	KFObjTable.load_level(0)
	print("the object table: %d of %d -- every record of walk00.json's first frame as the table holds it, %d fields put and read back at the game's offsets, object_mode by each type's class, %d of them with a byte of their own" % [
		n - bad, n, fields, classes])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# Level 0's table made the port's own way as it comes in -- cleared over
# game_main's zeroes, the game's loader over its records (objplace.gd
# level_in, the frame count 0 and the player in no zone) -- and the first
# pass after it over the table alone, slot by slot: opcode 9 (objects.gd
# hide_named) and the lids', big chests' and seals' state 0 (loot.gd's arms
# on views of the records, what they hold through thing_mode). Against
# objtable00.bin, objload's loader and first frame: every byte of the 396
# slots, and every byte of the grid against the one collNN.json was made
# from (objload's, which grid00.bin stamped by the port's loader must be).
func _coming_in() -> bool:
	if not FileAccess.file_exists("res://place00.bin") or not FileAccess.file_exists("res://objtable00.bin"):
		print("the level coming in: no records in the project")
		return true
	var keep_t := KFObjTable.bytes
	var keep_types := KFObjTable.types
	var keep_level := KFObjTable.level
	var keep_g := KFGrid.bytes
	KFObjTable.bytes = PackedByteArray()
	var came := KFObjPlace.level_in(coll, 0, 0, Vector3i(-0x100000, 0, -0x100000))
	if came.is_empty():
		print("the level coming in: the port's loader could not run (no collision tables or stamps)")
		return false
	var passed := 0
	for k in KFObjTable.COUNT:
		var op := KFObjTable.u8(k, 4)
		if op == 9:
			KFObjects.hide_named(k)
			passed += 1
		elif op in [6, 7, 0x17]:
			var r = _view_of(k)
			var inside = _view_of(KFObjTable.u16(k, 0x3A))
			var mode := func(m: int, v: int) -> void:
				if inside != null:
					LOOT_GD.thing_mode(inside, m, v)
			match op:
				6:
					LOOT_GD.lid_step(r, mode)
				7:
					LOOT_GD.big_step(r, mode)
				0x17:
					var t: Array = r["tail"]
					LOOT_GD.seal_step(r, _view_of(int(t[2]) | int(t[3]) << 8),
						_view_of(int(t[4]) | int(t[5]) << 8), coll)
			passed += 1
	var want := FileAccess.get_file_as_bytes("res://objtable00.bin")
	var bad := 0
	var first := ""
	for i in KFObjTable.SIZE:
		if i < want.size() and KFObjTable.bytes[i] != want[i]:
			bad += 1
			if first == "":
				first = "slot %d +0x%x: the port 0x%02x, objload 0x%02x" % [i / KFObjTable.STRIDE,
					i % KFObjTable.STRIDE, KFObjTable.bytes[i], want[i]]
	# the grid: the collision's fields as collNN.json has them, off KFGrid
	var gbad := 0
	for c in KFGrid.W * KFGrid.W:
		var o := c * KFGrid.CELL
		for layer in 2:
			var l := o + 5 * layer
			var got := [int(KFGrid.bytes[l + 3]), int(KFGrid.bytes[l + 2]) & 3, int(KFGrid.bytes[l + 1])]
			var at := c * 6 + 3 * layer
			if got != [coll.cells[at], coll.cells[at + 1], coll.cells[at + 2]]:
				gbad += 1
		if int(KFGrid.bytes[o + 5]) != int(coll.upper[c]):
			gbad += 1
	print("the level coming in: %d of %d bytes of level 0's table as objload's loader and first frame leave them, the port's own loader and first pass (%d arms) having made it; the grid it stamped, %d of %d cells' collision fields as collNN.json's" % [
		KFObjTable.SIZE - bad, KFObjTable.SIZE, passed, KFGrid.W * KFGrid.W * 3 - gbad, KFGrid.W * KFGrid.W * 3])
	if bad or gbad:
		print("  first difference: " + (first if first != "" else "the grid"))
	KFObjTable.bytes = keep_t
	KFObjTable.types = keep_types
	KFObjTable.level = keep_level
	KFGrid.bytes = keep_g
	return bad == 0 and gbad == 0


# tile_look as the port makes it every frame -- light_table_reset and _step
# over lightsrc.bin (lighttable.gd) -- against the one collNN.json carries,
# tools/lighting.py's, which every snapshot holds byte for byte; and a
# second frame's reset and step leaving it as the first did.
func _light_table() -> bool:
	if not FileAccess.file_exists("res://lightsrc.bin"):
		print("the light table: no lightsrc.bin")
		return true
	var keep := KFLightTable.source
	KFLightTable.source = PackedByteArray()
	if not KFLightTable.load_source():
		print("the light table: lightsrc.bin is not 64 sources of 48 bytes")
		return false
	var look := KFLightTable.step(KFLightTable.reset(PackedByteArray()))
	var again := KFLightTable.step(KFLightTable.reset(look.duplicate()))
	var same := 0
	var first := ""
	for i in look.size():
		if i < coll.look.size() and look[i] == coll.look[i]:
			same += 1
		elif first == "":
			first = "record %d +0x%x: the port 0x%02x, coll00.json %s" % [i / KFLightTable.REC,
				i % KFLightTable.REC, look[i], "0x%02x" % coll.look[i] if i < coll.look.size() else "none"]
	var steady := again == look
	print("the light table: %d of %d bytes of tile_look as light_table_reset and light_table_step make it, against coll00.json's; a second frame %s" % [
		same, coll.look.size(), "the same" if steady else "different"])
	if first != "":
		print("  first difference: " + first)
	KFLightTable.source = keep
	return same == coll.look.size() and look.size() == coll.look.size() and steady


# @port check -- a view of slot k's record with its tail, or null past the table
static func _view_of(k: int):
	if k < 0 or k >= KFObjTable.COUNT:
		return null
	var r := KFObjRec.new()
	r.k = k
	r.extra["slot"] = k
	var tail := []
	for i in 8:
		tail.append(KFObjTable.u8(k, 0x38 + i))
	r.extra["tail"] = tail
	return r


# An arm of object_interpreter over the port's object table: the case's bytes
# of the table -- the slot's whole record and what else it read there --
# into KFObjTable, the port's arm run on a view of the record (objrec.gd),
# and every byte of the record held to the game's: what it left, and what it
# did not touch, as it was; and the grid's bytes the case has, in a blank
# KFGrid, held the same way -- what the arm wrote of it, and nothing else
# changed. What else the arm reads outside the table is the collision's,
# which the port keeps in its own fields and tools/collision.py holds to the
# game. [cases alike, cases, the first
# difference, a note of the calls the port does not make yet].
func _against_table(r: Dictionary) -> Array:
	var name := str(r["routine"])
	var unmade: Dictionary = r.get("unmade", {})
	var ok := 0
	var n := 0
	var first := ""
	var skipped := 0
	KFObjTable.load_level(0)               # the table and the type rows, level 0's, as the cases' RAM
	var keep_g := KFGrid.bytes
	for c in r["cases"]:
		n += 1
		var inp := _runs(c["in"])
		var rom := _runs(c["rom"])
		for a in rom:
			inp[a] = rom[a]
		var around := _runs(c.get("around", []))
		var g := PackedByteArray()          # the grid's bytes the case has, into a blank grid
		g.resize(KFGrid.SIZE)
		for a in around:
			if KFObjTable.has(int(a)):
				KFObjTable.wr(int(a), 1, int(around[a]))
			elif KFGrid.has(int(a)):
				g[int(a) - KFGrid.BASE] = int(around[a])
		for a in inp:
			var row := int(a) - KFObjTable.TYPES_BASE
			if KFObjTable.has(int(a)):
				KFObjTable.wr(int(a), 1, int(inp[a]))
			elif row >= 0 and row < KFObjTable.types.size():
				KFObjTable.types[row] = int(inp[a])      # another level's own type rows
			elif KFGrid.has(int(a)):
				g[int(a) - KFGrid.BASE] = int(inp[a])
		KFGrid.bytes = g
		var gbefore := g.duplicate()
		var why := ""
		var made := []
		if not _against_arm(name, c, inp, made):
			why = "the self-test has no call for it"
		var out := _runs(c["out"])
		for a in out:
			if KFObjTable.has(int(a)) and why == "" and KFObjTable.rd(int(a), 1) != int(out[a]):
				why = "game:0x%x (slot %d +0x%x): the game left 0x%02x, the port 0x%02x" % [
					int(a), (int(a) - KFObjTable.BASE) / KFObjTable.STRIDE,
					(int(a) - KFObjTable.BASE) % KFObjTable.STRIDE, int(out[a]), KFObjTable.rd(int(a), 1)]
		for a in around:
			if KFObjTable.has(int(a)) and not out.has(a) and why == "" and KFObjTable.rd(int(a), 1) != int(around[a]):
				why = "game:0x%x (+0x%x): the game left it alone, the port made it 0x%02x" % [
					int(a), (int(a) - KFObjTable.BASE) % KFObjTable.STRIDE, KFObjTable.rd(int(a), 1)]
		for a in out:
			if KFGrid.has(int(a)) and why == "" and KFGrid.rd(int(a)) != int(out[a]):
				why = "game:0x%x (the grid): the game left 0x%02x, the port 0x%02x" % [
					int(a), int(out[a]), KFGrid.rd(int(a))]
		var gnow := KFGrid.bytes.duplicate()
		for a in out:
			if KFGrid.has(int(a)):
				gnow[int(a) - KFGrid.BASE] = gbefore[int(a) - KFGrid.BASE]
		for i in (KFGrid.SIZE if why == "" and gnow != gbefore else 0):
			if why == "" and gnow[i] != gbefore[i]:
				why = "game:0x%x (the grid): the game left it alone, the port made it 0x%02x" % [
					KFGrid.BASE + i, KFGrid.bytes[i]]
		var calls := []
		for x in c["calls"]:
			if unmade.has(str(x[0])):
				skipped += 1
			else:
				calls.append((x as Array).map(func(v): return v if v is String else int(v)))
		if why == "" and str(calls) != str(made):
			why = "the calls: the game %s, the port %s" % [str(calls), str(made)]
			for i in mini(calls.size(), made.size()):    # where they part, when they are many
				if calls.size() > 3 and str(calls[i]) != str(made[i]):
					why = "call %d of %d, %d: the game %s, the port %s" % [i, calls.size(), made.size(), str(calls[i]), str(made[i])]
					break
		if why == "":
			ok += 1
		elif first == "":
			first = "%s(%s): %s" % [name, str(c["args"]), why]
	KFObjTable.load_level(0)
	KFGrid.bytes = keep_g
	return [ok, n, first, (" (%d calls it does not make yet: %s)" % [skipped, ", ".join(unmade.keys())]) if skipped else ""]


# The loader over a case of the game's own: the whole table as the case's
# RAM had it into KFObjTable, the type rows it read into KFObjTable.types,
# the grid's bytes it read into a blank KFGrid, the records out of the case;
# the port's load_placement run and held to the game's -- every byte of the
# table the game left, and every one it did not touch as it was; every byte
# of the grid it wrote, and none the port changed besides; zone_view_byte and
# sky_on. The port's copy of the executable's stamp tables (stamps.bin) is
# held to the bytes the game read of them. [cases alike, cases, the first
# difference, ""].
func _against_loader(r: Dictionary) -> Array:
	var name := str(r["routine"])
	var ok := 0
	var n := 0
	var first := ""
	var keep_t := KFObjTable.bytes
	var keep_types := KFObjTable.types
	var keep_level := KFObjTable.level
	var keep_g := KFGrid.bytes
	KFObjPlace.load_stamps()
	for c in r["cases"]:
		n += 1
		var inp := _runs(c["in"])
		var rom := _runs(c["rom"])
		var around := _runs(c.get("around", []))
		var lv := int(c["extra"]["level"])
		var why := ""
		for a in rom:
			var o := int(a) - KFObjPlace.STAMPS
			if o >= 0 and o < 0x200 and why == "" and (o >= KFObjPlace.stamps.size()
					or int(KFObjPlace.stamps[o]) != int(rom[a])):
				why = "stamps.bin at game:0x%x: the executable's 0x%02x, the port's copy %s" % [
					int(a), int(rom[a]), "short" if o >= KFObjPlace.stamps.size() else "0x%02x" % int(KFObjPlace.stamps[o])]
		var t := PackedByteArray()
		t.resize(KFObjTable.SIZE)
		KFObjTable.bytes = t
		for a in around:
			if KFObjTable.has(int(a)):
				KFObjTable.wr(int(a), 1, int(around[a]))
		var types := PackedByteArray()
		types.resize(332 * 24)
		var g := PackedByteArray()
		g.resize(KFGrid.SIZE)
		for a in inp:
			var ia := int(a)
			if KFObjTable.has(ia):
				KFObjTable.wr(ia, 1, int(inp[a]))
			elif ia >= KFObjTable.TYPES_BASE and ia < KFObjTable.TYPES_BASE + types.size():
				types[ia - KFObjTable.TYPES_BASE] = int(inp[a])
			elif KFGrid.has(ia):
				g[ia - KFGrid.BASE] = int(inp[a])
		var before := KFObjTable.bytes.duplicate()
		KFObjTable.types = types
		KFGrid.bytes = g
		var gbefore := g.duplicate()
		var base := int(c["args"][0])
		var p := PackedByteArray()
		p.resize(KFObjPlace.SLOTS * KFObjPlace.RECORD)
		for i in p.size():
			if inp.has(base + i):
				p[i] = int(inp[base + i])
		var player := Vector3i(_value(inp, 0x801B25F0, 4, true, 0), _value(inp, 0x801B25F4, 4, true, 0),
			_value(inp, 0x801B25F8, 4, true, 0))
		var wrote: Dictionary = KFObjPlace.load_placement(coll, p, lv, _value(inp, 0x801C12E8, 4, false, 0),
			_value(inp, 0x801B2574, 2, true, 0), player)
		var out := _runs(c["out"])
		for a in out:
			var ia := int(a)
			var got := -1
			if KFObjTable.has(ia):
				got = KFObjTable.rd(ia, 1)
			elif KFGrid.has(ia):
				got = KFGrid.rd(ia)
			elif wrote.has(ia):
				got = int(wrote[ia])
			if why == "" and got != int(out[a]):
				why = "game:0x%x%s: the game left 0x%02x, the port %s" % [ia, _loader_where(ia),
					int(out[a]), "nothing" if got < 0 else "0x%02x" % got]
		if why == "":
			for i in KFObjTable.SIZE:
				if KFObjTable.bytes[i] != before[i] and not out.has(KFObjTable.BASE + i):
					why = "game:0x%x%s: the game left it alone, the port made it 0x%02x" % [
						KFObjTable.BASE + i, _loader_where(KFObjTable.BASE + i), KFObjTable.bytes[i]]
					break
		if why == "":
			for i in KFGrid.SIZE:
				if KFGrid.bytes[i] != gbefore[i] and not out.has(KFGrid.BASE + i):
					why = "game:0x%x%s: the game left it alone, the port made it 0x%02x" % [
						KFGrid.BASE + i, _loader_where(KFGrid.BASE + i), KFGrid.bytes[i]]
					break
		for a in wrote:
			if why == "" and not out.has(int(a)):
				why = "game:0x%x: the port wrote it, the game did not" % int(a)
		if why == "":
			ok += 1
		elif first == "":
			first = "%s, level %d's %s: %s" % [name, lv, "records as on the disc" if n % 2 == 1 else "records strewn", why]
	KFObjTable.bytes = keep_t
	KFObjTable.types = keep_types
	KFObjTable.level = keep_level
	KFGrid.bytes = keep_g
	return [ok, n, first, ""]


# @port check -- where a byte of the loader's case is: a slot's field or a cell's layer
static func _loader_where(a: int) -> String:
	if KFObjTable.has(a):
		return " (slot %d +0x%x)" % [(a - KFObjTable.BASE) / KFObjTable.STRIDE, (a - KFObjTable.BASE) % KFObjTable.STRIDE]
	if KFGrid.has(a):
		var o := a - KFGrid.BASE
		return " (cell %d, %d +%d)" % [(o / KFGrid.CELL) % KFGrid.W, (o / KFGrid.CELL) / KFGrid.W, o % KFGrid.CELL]
	return ""


# A routine of the port's that keeps no state, held to the game's own: its
# arguments and what they point at out of the case, every byte the game
# wrote through them as the port's call writes it, and its answer. A byte
# the case allows (tools/against.py says why the port keeps no field for it)
# is not asked of the port unless it wrote it.
# [cases alike, cases, the first difference, ""].
func _against_static(r: Dictionary) -> Array:
	var name := str(r["routine"])
	var ok := 0
	var n := 0
	var first := ""
	for c in r["cases"]:
		n += 1
		var inp := _runs(c["in"])
		var rom := _runs(c["rom"])
		for a in rom:
			inp[a] = rom[a]
		var outmem := {}
		var why := ""
		static_why = ""
		var ret = _against_static_call(name, c, inp, outmem)
		if ret == null:
			why = "the self-test has no call for it"
		elif static_why != "":
			why = static_why
		var out := _runs(c["out"])
		var allowed: Dictionary = r.get("allow", {})
		for a in out:
			if allowed.has(str(a)) and not outmem.has(a):
				continue
			if why == "" and (not outmem.has(a) or int(outmem[a]) != int(out[a])):
				why = "game:0x%x: the game left 0x%02x, the port %s" % [int(a), int(out[a]), str(outmem.get(a))]
		for a in outmem:
			if why == "" and not out.has(a):
				why = "game:0x%x: the port wrote it, the game did not" % int(a)
		if why == "" and c.has("ret") and (int(ret) & 0xFFFFFFFF) != int(c["ret"]):
			why = "the answer: the game 0x%x, the port 0x%x" % [int(c["ret"]), int(ret) & 0xFFFFFFFF]
		if why == "":
			ok += 1
		elif first == "":
			first = "%s(%s): %s" % [name, str(c["args"]), why]
	return [ok, n, first, ""]


# Each level's collision, as the port loads it (collNN.json), for the cases
# of a level other than the self-test's own.
var _colls := {}


# @port check -- level lv's KFCollision, loaded once; null when the project has not its file
func _coll_of(lv: int) -> KFCollision:
	if not _colls.has(lv):
		var cl := KFCollision.new()
		_colls[lv] = cl if FileAccess.file_exists("res://coll%02d.json" % lv) \
			and cl.load_from("res://coll%02d.json" % lv) else null
	return _colls[lv]


# Where tools/against.py strews the allocator's heaps (ARGS): the owners' words, then the heap.
const HEAP_WINDOW := 0x801FF000
# What a static routine's call found wrong that is not a byte of memory --
# the calls it made, against the game's own -- or "".
var static_why := ""


# What level_state_write reads, out of a case's bytes, in the form
# KFLevelState.encode takes: [[slot, +9]] of the category-1 actors,
# [[entity, pc, retry]] of the conversations whose block begins 0x70 (to the
# first entity of kind 0xff, at most 40), and a row of ten for each of the
# 396 slots -- type, its class (object_type_table's byte 0), +4, place, +0x26,
# +0x38, +0x39, +0x3a -- or null for type 0xff; as tools/levelstate.py
# table_of, actors_of and talks_of read RAM.
# @port check -- the writer's state out of the bytes the game's own read
func _level_state_of(inp: Dictionary) -> Array:
	var pairs := []
	for k in 200:
		var at := 0x80185DA8 + 0x88 * k
		if _value(inp, at, 1, false, 0xFF) == 1:
			pairs.append([k, _value(inp, at + 9, 1, false, 0)])
	var talks := []
	for k in 40:
		var e := 0x8018C7E8 + 0x78 * k
		if _value(inp, e, 1, false, 0xFF) == 0xFF:
			break
		var p := _value(inp, e + 0x38, 4, false, 0)
		if p != 0 and _value(inp, p, 1, false, 0) == 0x70:
			talks.append([k, _value(inp, p + 0x10, 1, false, 0), _value(inp, p + 0x13, 1, false, 0)])
	var table := []
	for sl in KFLevelState.SLOTS:
		var r := 0x80191A5C + 0x44 * sl
		var typ := _value(inp, r + 6, 2, false, 0xFF)
		if typ == 0xFF:
			table.append(null)
			continue
		table.append([typ, _value(inp, 0x8018FB3C + 24 * typ, 1, false, 0), _value(inp, r + 4, 1, false, 0),
			_value(inp, r + 0x14, 4, true, 0), _value(inp, r + 0x18, 4, true, 0),
			_value(inp, r + 0x1C, 4, true, 0), _value(inp, r + 0x26, 2, false, 0),
			_value(inp, r + 0x38, 1, false, 0), _value(inp, r + 0x39, 1, false, 0),
			_value(inp, r + 0x3A, 2, false, 0)])
	return [pairs, talks, table]


# script_interpreter's case: KFTalk's begin, advance and closed over the
# case's block as loot.gd's _talk_next walks them, the animations and the
# service's screen by first_anims, last_anim and service; the calls held to
# the game's in order, the lines heard where the game asks seq_lookup.
# @port check -- a whole call of script_interpreter through talk.gd
func _against_script(c: Dictionary, _inp: Dictionary, outmem: Dictionary) -> int:
	var ex: Dictionary = c["extra"]
	var keep := [KFTalk.flags.duplicate(), KFTalk.speaker, KFTalk.states.duplicate(true)]
	var flags := []
	flags.resize(KFTalk.FLAG_COUNT)
	flags.fill(0)
	for i in 128:
		flags[i] = int(ex["flags"][i])
	KFTalk.flags = flags.duplicate()
	KFTalk.speaker = int(ex["speaker"])
	KFTalk.states = {"99/77": {"pc": int(ex["pc"]), "retry": int(ex["retry"])}}
	var act: Array = ex["actor"]
	var model := int(act[0])
	var a := {"anim": int(act[1]), "clock": int(act[2]), "step": int(act[3])}
	var h: Dictionary = ex["header"]
	var kind := int(ex["kind"])
	var made := []
	var t := KFTalk.begin(99, 77, {"code": ex["code"], "header": h, "kind": 0x2B}, model)
	var started := false
	var i := 0
	var hook := func(x: int) -> void: made.append(["hook", x])
	for _n in 2000:
		var entry := KFTalk.advance(t, hook)
		if entry < 0:
			break
		if not started and int(h["anim"]) != 0xFF:
			started = true
			for f in KFTalk.first_anims(h, a):
				made.append(["animate"] + (f as Array))
		if kind != 0x2B:
			made.append(["seq_lookup", kind, entry - int(h["talk"])])
		made.append(["load_entry", 7, entry & 0xFFFF])
		KFTalk.closed(t, int(ex["uses"][i]) == 1 if i < (ex["uses"] as Array).size() else false)
		i += 1
	var svc: Array = KFTalk.service(int(h["service"]), int(ex["wis"]))
	if not svc.is_empty():
		made.append(svc)
		if str(svc[0]) == "sage" and int(ex["answer"]) != -1:
			made.append(["load_entry", 6, 0x1E8 + int(ex["answer"])])
	if started:
		for f in KFTalk.last_anim(h):
			made.append(["animate"] + (f as Array))
	var want := []
	for e in c["calls"]:
		want.append((e as Array).map(func(v): return v if v is String else int(v)))
	made = made.map(func(e): return (e as Array).map(func(v): return v if v is String else int(v)))
	if str(made) != str(want):
		static_why = "the calls: the game %s, the port %s" % [str(want), str(made)]
	var out := _runs(c["out"])
	var st: Dictionary = KFTalk.states["99/77"]
	var after := [[0x801FF010, int(st["pc"]) & 0xFF, int(ex["pc"]) & 0xFF],
		[0x801FF013, int(st["retry"]), int(ex["retry"])],
		[0x801BAA2E, KFTalk.speaker & 0xFF, int(ex["speaker"])], [0x801BA984, 1, 1], [0x801BA985, 0, 0],
		[0x801BA986, 0, 0], [0x801BA987, 0, 0]]
	for k in 128:
		after.append([0x801BA988 + k, int(KFTalk.flags[k]), int(flags[k])])
	if started and int(h["end_anim"]) != 0xFF:
		after.append([0x80185DA8 + 0x88 * 5 + 0xC, int(act[1]), int(act[1])])
	if not svc.is_empty() and str(svc[0]) == "inn" and int(ex["answer"]) != -1:
		after.append([0x801E824C, 1, 1])
		after.append([0x801E824D, 0, 0])
		after.append([0x801E8260, int(svc[1]) & 3, -1])
	for w in after:
		if int(w[1]) != int(w[2]) or out.has(int(w[0])):
			outmem[int(w[0])] = int(w[1])
	KFTalk.flags = keep[0]
	KFTalk.speaker = keep[1]
	KFTalk.states = keep[2]
	return 0


# The card's boxes' builders, each the box of KFMenu.card_box it answers for.
const CARD_BUILDERS := {"sub_8001fe9c": "required", "sub_8001ff94": "vacant",
	"sub_8002090c": "probe", "sub_8002098c": "no_card", "sub_80020a84": "failed",
	"sub_80020b7c": "unformatted", "sub_80020c74": "full", "sub_80020d6c": "saving",
	"sub_80020dec": "loading", "sub_80020e6c": "load_failed"}


# An arm written over KFLevelIn's bytes, run by `arm(m)` on the case's
# records (`around`) and its inputs as they were: into `outmem` what it left
# that differs, or that the game wrote and it left the same; its calls held
# to the game's, in order, through static_why.
# @port check -- a bytes arm of object_interpreter against the game's own
func _against_bytes_arm(c: Dictionary, inp: Dictionary, outmem: Dictionary, arm: Callable) -> int:
	var m := {"mem": {}, "calls": []}
	var was := _runs(c.get("around", []))
	for x in inp:
		was[int(x)] = int(inp[x])
	m["mem"] = was.duplicate()
	arm.call(m)
	var out := _runs(c["out"])
	for x in m["mem"]:
		if not was.has(x) or int(m["mem"][x]) != int(was[x]) or (
				out.has(x) and int(out[x]) == int(m["mem"][x])):
			outmem[x] = int(m["mem"][x])
	var want := []
	for e in c["calls"]:
		want.append((e as Array).map(func(v): return v if v is String else int(v)))
	if str(m["calls"]) != str(want):
		static_why = "the calls: the game %s, the port %s" % [str(want), str(m["calls"])]
	return 0


# How the port's static routine is called for a case: the registers and the
# stack words, what they point at out of the case's bytes; what it writes
# through them into `outmem`, its answer returned.
# @port check -- the case's arguments into a routine of the port's that keeps no state
func _against_static_call(name: String, c: Dictionary, inp: Dictionary, outmem: Dictionary):
	var a: Array = c["args"]
	if name == "object_interpreter 0xe7":
		return _against_bytes_arm(c, inp, outmem, func(m: Dictionary) -> void:
			KFTeleports.fade_arm(m, int(a[0])))
	if name == "object_mode":
		return _against_bytes_arm(c, inp, outmem, func(m: Dictionary) -> void:
			KFObjects.mode(m, int(a[0]), int(a[1]), int(a[2])))
	if name == "object_interpreter 0x08":
		return _against_bytes_arm(c, inp, outmem, func(m: Dictionary) -> void:
			KFObjects.slide(m, coll, int(a[0])))
	if name == "object_interpreter 0x57":
		return _against_bytes_arm(c, inp, outmem, func(m: Dictionary) -> void:
			KFObjects.flash(m, int(a[0])))
	if name == "object_interpreter 0x11":
		return _against_bytes_arm(c, inp, outmem, func(m: Dictionary) -> void:
			KFPedestals.arm(m, coll, int(a[0])))
	if name == "object_interact":
		var pp := int(a[0])
		var pt := [_value(inp, pp, 4, true, 0), _value(inp, pp + 4, 4, true, 0) + KFBarrels.USE_UP,
			_value(inp, pp + 8, 4, true, 0)]
		var facing := _value(inp, int(a[1]) + 2, 2, true, 0)
		return _against_bytes_arm(c, inp, outmem, func(m: Dictionary) -> void:
			KFInteract.check_walk(m, pt, facing, coll))
	if CARD_BUILDERS.has(name):
		if KFMenu.data.is_empty() and not KFMenu.load_data():
			return null
		var lines: Array = KFMenu.card_box(str(CARD_BUILDERS[name]), int(a[1]) if a.size() > 1 else 0)
		outmem.merge(_written(int(a[0]), 0x54, inp, c, func(m: PackedByteArray) -> PackedByteArray:
			for k in lines.size():
				var l: Array = lines[k]
				m.encode_u16(0x1C * k, int(l[0]))
				m.encode_u16(0x1C * k + 2, int(l[1]))
				for i in 24:
					m[0x1C * k + 4 + i] = int(l[2][i])
			return m))
		return 0
	if name in ["records_talkers", "records_talker", "seq_record_of", "records_line", "text_fetch_page"]:
		# the records' walkers over the table and seq_state, as the case has them
		var got := [0, []]
		outmem.merge(_written(KFSeq.INDEX, KFSeq.SIZE, inp, c, func(m: PackedByteArray) -> PackedByteArray:
			match name:
				"records_talkers":
					got[0] = KFSeq.talkers(m)
				"records_talker":
					got[0] = KFSeq.talker(m, int(a[0]))
				"seq_record_of":
					got[0] = KFSeq.record_of(m, int(a[0]))
				"records_line":
					got[0] = KFSeq.line_entry(m, int(a[0]), int(a[1]))
				"text_fetch_page":
					got[1] = KFSeq.heard_lines(m, int(a[1]))
					got[0] = (got[1] as Array).size()
			return m))
		if name == "text_fetch_page":
			for i in (got[1] as Array).size():
				outmem[int(a[2]) + i] = int(got[1][i]) & 0xFF
		return got[0]
	match name:
		"script_interpreter":
			return _against_script(c, inp, outmem)
		"object_lerp":
			# the six arguments: the record, from, to, the angles from and to, t
			var vec := func(p: int):
				return null if p == 0 else Vector3i(_value(inp, p, 4, true, 0),
					_value(inp, p + 4, 4, true, 0), _value(inp, p + 8, 4, true, 0))
			var ang := func(p: int):
				return null if p == 0 else [_value(inp, p, 2, true, 0),
					_value(inp, p + 2, 2, true, 0), _value(inp, p + 4, 2, true, 0)]
			var r := {}
			LOOT_GD.object_lerp(r, vec.call(int(a[1])), vec.call(int(a[2])), ang.call(int(a[3])),
				ang.call(int(a[4])), int(a[5]))
			var rec := int(a[0])
			if r.has("pos"):
				var p: Vector3i = r["pos"]
				for i in 3:
					var v: int = int([p.x, p.y, p.z][i]) & 0xFFFFFFFF
					for b in 4:
						outmem[rec + 0x14 + 4 * i + b] = (v >> (8 * b)) & 0xFF
			if r.has("angles"):
				for i in 3:
					var v := int(r["angles"][i]) & 0xFFFF
					outmem[rec + 0x24 + 2 * i] = v & 0xFF
					outmem[rec + 0x24 + 2 * i + 1] = v >> 8
			return 0
		"reset_story_flags":
			# the port's level_state and flags are statics: as they were, after
			var keep := [KFLevelState.mem.duplicate(), KFLevelState.tables.duplicate(true),
				KFLevelState.left.duplicate(), KFLevelState.actor_parts.duplicate(true),
				KFLevelState.epoch, KFTalk.flags.duplicate()]
			var pack := KFItems.new()
			KFLevelState.reset_story_flags(pack)
			var mem := KFLevelState.mem.duplicate()
			var flags := PackedByteArray()
			for v in KFTalk.flags:
				flags.append(int(v) & 0xFF)
			var both := pack.a + pack.b
			outmem.merge(_written(KFLevelState.AREA, KFLevelState.SIZE, inp, c,
				func(_m: PackedByteArray) -> PackedByteArray: return mem))
			outmem.merge(_written(0x801BA988, flags.size(), inp, c,
				func(_m: PackedByteArray) -> PackedByteArray: return flags))
			outmem.merge(_written(0x800C85E8, both.size(), inp, c,
				func(_m: PackedByteArray) -> PackedByteArray: return both))
			KFLevelState.mem = keep[0]
			KFLevelState.tables = keep[1]
			KFLevelState.left = keep[2]
			KFLevelState.actor_parts = keep[3]
			KFLevelState.epoch = keep[4]
			KFTalk.flags = keep[5]
			return 0
		"actor_table_build":
			# the level's records and kinds out of the case, the floors from
			# the port's collision of the case's level
			var cl := _coll_of(int(c["extra"]["level"]))
			if cl == null:
				return null
			var recs := PackedByteArray()
			recs.resize(KFActorTable.COUNT * KFActorTable.RECORD)
			for i in recs.size():
				recs[i] = _value(inp, int(a[0]) + i, 1, false, 0)
			var ents := PackedByteArray()
			ents.resize(KFActorTable.ENTITY_BYTES)
			for i in ents.size():
				ents[i] = _value(inp, KFActorTable.ENTITIES + i, 1, false, 0)
			outmem.merge(_written(KFActorTable.BASE, KFActorTable.SIZE, inp, c, func(m: PackedByteArray) -> PackedByteArray:
				KFActorTable.build(m, recs, ents, func(sel: int, x: int, z: int, rr: int, h: int) -> Array:
					return [cl.at_cell(sel, x, z, rr, h), cl.scratch])
				return m))
			return 0
		"entity_table_init":
			# the forty records the case carries, under what the game read:
			# a word past the kind that ends the walk is then one the port
			# must leave as it was, not a fill
			var known := _runs(c.get("around", []))
			known.merge(inp, true)
			outmem.merge(_written(KFActorTable.ENTITIES, KFActorTable.KINDS * KFActorTable.ENTITY, known, c,
				func(m: PackedByteArray) -> PackedByteArray:
					KFActorTable.entity_init(m)
					return m))
			return 0
		"actors_retire_marked":
			# the case's table as actors.gd's rows -- each one's home where
			# actor_stand_at_home puts it, through the port's collision of the
			# case's level -- the level's entry 19 stood in; what the rows are
			# left with written back at the game's offsets
			var cl2 := _coll_of(int(c["extra"]["level"]))
			if cl2 == null:
				return null
			var heard_runs := []
			var floor_of := func(sel: int, x: int, z: int, rr: int, h: int) -> Array:
				return [cl2.at_cell(sel, x, z, rr, h), cl2.scratch]
			outmem.merge(_written(KFActorTable.BASE, KFActorTable.SIZE, inp, c, func(m: PackedByteArray) -> PackedByteArray:
				var an = load("res://actors.gd").new()
				an.coll = KFCollision.new()       # which keeps the mark each leaves
				an.actors.resize(KFActorTable.COUNT)
				for k in KFActorTable.COUNT:
					var o := KFActorTable.STRIDE * k
					if m[o] == KFActorTable.FREE:
						continue
					var home := m.slice(o, o + KFActorTable.STRIDE)
					KFActorTable.stand_at_home(home, 0, floor_of)
					an.actors[k] = {"slot": k, "cat": int(m[o]), "st": int(m[o + 9]), "model": int(m[o + 1]),
						"op": int(m[o + 0xE]), "phase": int(m[o + 0xF]),
						"sub": KFActorTable._u16(m, o + 0x70), "clock": KFActorTable._u16(m, o + 0x18),
						"radius": KFActorTable._u16(m, o + 0x1C),
						"px": KFActorTable._s32(m, o + 0x2C), "py": KFActorTable._s32(m, o + 0x30),
						"pz": KFActorTable._s32(m, o + 0x34), "x": KFActorTable._s32(home, 0x2C),
						"y": KFActorTable._s32(home, 0x30), "z": KFActorTable._s32(home, 0x34)}
				var heard := []
				an.death_hook = func(k: int) -> void:
					heard.append(["entry19", k])
				an.retire_marked()
				for k in KFActorTable.COUNT:
					var row = an.actors[k]
					if row == null:
						continue
					var o := KFActorTable.STRIDE * k
					m[o + 9] = int(row["st"])
					KFActorTable._put(m, o + 0x2C, 4, int(row["px"]))
					KFActorTable._put(m, o + 0x30, 4, int(row["py"]))
					KFActorTable._put(m, o + 0x34, 4, int(row["pz"]))
				heard_runs.append(heard)
				an.free()
				return m))
			var want := []
			for x in c["calls"]:
				want.append([str(x[0]), int(x[1])])
			if str(heard_runs[0]) != str(want):
				static_why = "the calls: the game %s, the port %s" % [str(want), str(heard_runs[0])]
			return 0
		"actor_table_clear":
			var rest := {}
			outmem.merge(_written(KFActorTable.BASE, KFActorTable.SIZE, inp, c, func(m: PackedByteArray) -> PackedByteArray:
				rest.merge(KFActorTable.clear(m), true)
				return m))
			for k in rest:
				outmem[k] = rest[k]
			return 0
		"sub_800305d8":
			return _against_use_menu(c, inp, outmem)
		"card_state":
			# the event and the descriptor the BIOS was stood in with
			return KFCard.answer(int(c["extra"]["event"]), int(c["extra"]["fd"]))
		"sub_8001939c":
			var got := [0]
			outmem.merge(_written(HEAP_WINDOW, 0x1000, inp, c, func(m: PackedByteArray) -> PackedByteArray:
				got[0] = KFHeap.take(m, HEAP_WINDOW, int(a[0]), int(a[1]), int(a[2]))
				return m))
			return got[0]
		"sub_80019454":
			outmem.merge(_written(HEAP_WINDOW, 0x1000, inp, c, func(m: PackedByteArray) -> PackedByteArray:
				KFHeap.give_back(m, HEAP_WINDOW, int(a[0]))
				return m))
			return 0
		"level_state_write":
			var lv := int(a[0])
			var st := _level_state_of(inp)
			var stream := KFLevelState.encode(st[0], st[1], st[2])
			# the pointers where the game's are in the run: $sp + 0x10, called
			# from mipsrun's top of the stack (0x801fc000) with a frame of 0xca8
			outmem.merge(_written(KFLevelState.AREA, KFLevelState.SIZE, inp, c,
				func(m: PackedByteArray) -> PackedByteArray:
					return KFLevelState.store(m, KFLevelState.AREA, 0x801FC000 - 0xCA8 + 0x10, lv, stream)))
			return 0
		"save_serialise":
			var f := {}
			for x in KFCard.FIELDS:
				var b := PackedByteArray()
				for i in int(x[1]):
					b.append(_value(inp, int(x[2]) + i, 1, false, 0))
				f[x[3]] = b
			for x in KFCard.BLOCKS:
				var b := PackedByteArray()
				for i in int(x[1]):
					b.append(_value(inp, int(x[2]) + i * int(x[3]), 1, false, 0))
				f[x[4]] = b
			outmem.merge(_written(int(a[0]), KFCard.SUMMED, inp, c,
				func(m: PackedByteArray) -> PackedByteArray: return KFCard.serialise(f, m)))
			return 0
		"build_seq_index":
			outmem.merge(_written(KFSeq.INDEX, KFSeq.SIZE, inp, c,
				func(m: PackedByteArray) -> PackedByteArray: return KFSeq.build(m)))
			return 0
		"menu_model_pick":
			var on := _value(inp, 0x801B25DF, 1, false, 0) != 0
			outmem.merge(_written(KFMenuModel.AT, KFMenuModel.SIZE, inp, c, func(w: PackedByteArray) -> PackedByteArray:
				w.encode_s32(0x2C, KFMenuModel.pick(w, int(a[0]), on))   # the caller's quantity, gp+0x48
				return w))
			return 0
		"sub_80025be8":
			var on := _value(inp, 0x801B25DF, 1, false, 0) != 0
			var drew := [false]
			outmem.merge(_written(KFMenuModel.AT, KFMenuModel.SIZE, inp, c, func(w: PackedByteArray) -> PackedByteArray:
				drew[0] = KFMenuModel.turn(w, int(a[0]), on, bool(c["extra"]["good"]))
				return w))
			for k in outmem.keys():             # the read's sectors and buffer: Godot's
				if int(k) in range(0x8009C234, 0x8009C238) or int(k) in range(0x8009C37C, 0x8009C384):
					outmem.erase(k)
			var game_drew := false
			for x in c["calls"]:
				if str(x[0]) == "draw":
					game_drew = true
			if bool(drew[0]) != game_drew:
				static_why = "the draw: the game %s, the port %s" % [game_drew, drew[0]]
			return 0
		"ui_menu_chrome":
			return _against_chrome(c, inp, outmem)
		"seq_lookup":
			outmem.merge(_written(KFSeq.INDEX, KFSeq.SIZE, inp, c,
				func(m: PackedByteArray) -> PackedByteArray:
					return KFSeq.lookup(m, int(a[0]), int(a[1]))))
			return 0
		"sub_80046dcc":
			var rec := int(a[0])
			var tp := int(a[1])
			var fp := int(a[3])
			var op := int(a[4])
			var angles := [_value(inp, rec + 0x24, 2, false, 0), _value(inp, rec + 0x26, 2, false, 0),
				_value(inp, rec + 0x28, 2, false, 0)]
			var target := Vector3i(_value(inp, tp, 4, true, 0), _value(inp, tp + 4, 4, true, 0),
				_value(inp, tp + 8, 4, true, 0))
			var step := Vector3i(_value(inp, 0x801B2600, 2, true, 0), _value(inp, 0x801B2602, 2, true, 0),
				_value(inp, 0x801B2604, 2, true, 0))
			var from := Vector3i(_value(inp, fp, 4, true, 0), _value(inp, fp + 4, 4, true, 0),
				_value(inp, fp + 8, 4, true, 0))
			var pitch := int(a[5])
			if pitch & 0x80000000:
				pitch -= 0x100000000
			var res: Array = LOOT_GD.object_aim(coll, angles, target, step, int(a[2]), from, pitch,
				int(a[6]), int(a[7]))
			for i in 3:
				var v := int(res[0][i]) & 0xFFFF
				outmem[op + 2 * i] = v & 0xFF
				outmem[op + 2 * i + 1] = (v >> 8) & 0xFF
			return int(res[1])
		"sub_8002b80c":
			var pp := int(a[0])
			var at := Vector3i(_value(inp, 0x801B25F0, 4, true, 0), _value(inp, 0x801B25F4, 4, true, 0),
				_value(inp, 0x801B25F8, 4, true, 0))
			var pt := [_value(inp, pp, 4, true, 0), _value(inp, pp + 4, 4, true, 0),
				_value(inp, pp + 8, 4, true, 0)]
			return EFFECTS_GD.player_near(coll, at, pt, int(a[1]), int(a[2]), int(a[3]))
		"render_flags_reset":
			KFGame.render_flags_reset()
			var rf_addrs := [0x801AEAFA, 0x801AEAFA + 4, 0x801AEAFA + 5]
			for k in range(0x801AEB00, 0x801AEB0E):
				rf_addrs.append(k)
			for addr in rf_addrs:
				outmem[int(addr)] = int(KFGame.render_flags[int(addr) - 0x801AEAFA])
			return 0
		"vblank_tick":
			var keep_vb := [KFGame.frame_vblanks, KFGame.blank_counter, KFGame.minutes]
			KFGame.frame_vblanks = _value(inp, 0x801C12EC, 4, false, 0)
			KFGame.blank_counter = _value(inp, 0x801C12F0, 4, false, 0)
			KFGame.minutes = _value(inp, 0x801B2588, 4, false, 0)
			var au := KFAudio.get_audio()
			var was_blank := au.blanks
			au.blanks = (_value(inp, 0x801C12E8, 4, false, 0) + 1) & 0xFFFFFFFF
			KFGame.vblank_tick(au.blanks)
			var written := [[0x801C12E8, au.blanks], [0x801C12EC, KFGame.frame_vblanks],
				[0x801C12F0, KFGame.blank_counter]]
			if au.blanks % 3600 == 0:       # the game writes the minute only then
				written.append([0x801B2588, KFGame.minutes])
			for pair in written:
				var v := int(pair[1]) & 0xFFFFFFFF
				for b in 4:
					outmem[int(pair[0]) + b] = (v >> (8 * b)) & 0xFF
			KFGame.frame_vblanks = keep_vb[0]
			KFGame.blank_counter = keep_vb[1]
			KFGame.minutes = keep_vb[2]
			au.blanks = was_blank
			return 0
		"map_mark_seen":
			var keep := [KFMap.seen, KFMap.walked, KFMap.rects, KFMap.level]
			KFMap.walked = PackedByteArray()
			KFMap.walked.resize(800)
			for i in 800:
				KFMap.walked[i] = int(inp.get(KFMap.WALKED + i, 0))
			KFMap.rects = PackedByteArray()
			KFMap.rects.resize(KFMap.SLOTS * 4)
			for i in KFMap.SLOTS * 4:
				KFMap.rects[i] = int(inp.get(KFMap.RECTS + i, 0))
			KFMap.level = int(inp.get(KFMap.LEVEL_LOADED, 0))
			outmem.merge(_written(KFMap.SEEN, 32 * 20, inp, c, func(m: PackedByteArray) -> PackedByteArray:
				KFMap.seen = m
				return KFMap.mark_seen()))
			KFMap.seen = keep[0]
			KFMap.walked = keep[1]
			KFMap.rects = keep[2]
			KFMap.level = keep[3]
			return 0
		"light_matrix_turn":
			var base := int(a[0])
			var q := int(a[2])
			if q & 0x80000000:
				q -= 0x100000000
			var dst := int(a[1]) - base
			outmem.merge(_written(base, 0x40, inp, c, func(m: PackedByteArray) -> PackedByteArray:
				return KFLightTable.matrix_turn(m, 0, dst, q)))
			return 0
		"light_table_reset":
			var keep := KFLightTable.source
			var src := PackedByteArray()
			src.resize(KFLightTable.RECORDS * KFLightTable.SRC)
			for i in src.size():
				src[i] = int(inp.get(KFLightTable.SOURCE + i, 0))
			KFLightTable.source = src
			outmem.merge(_written(KFLightTable.LOOK, KFLightTable.RECORDS * KFLightTable.REC, inp, c,
				func(m: PackedByteArray) -> PackedByteArray: return KFLightTable.reset(m)))
			outmem.merge(_written_pending(inp, c, func() -> void:
				KFLightTable.reset(PackedByteArray())))
			KFLightTable.source = keep
			return 0
		"light_table_step":
			var was := _value(inp, KFLightTable.PENDING, 4, false, 0)
			outmem.merge(_written(KFLightTable.LOOK, KFLightTable.RECORDS * KFLightTable.REC, inp, c,
				func(m: PackedByteArray) -> PackedByteArray:
					KFLightTable.pending = was
					return KFLightTable.step(m)))
			outmem.merge(_written_pending(inp, c, func() -> void:
				var m := PackedByteArray()
				m.resize(KFLightTable.RECORDS * KFLightTable.REC)
				KFLightTable.step(m)))
			return 0
	return null


# sub_800305d8 as player.gd says it: use_and_menu over the case's state,
# its "pause" as pause_calls and then menu_answered over what pause_menu was
# stood in to answer -- every call against the game's own, in order, with
# the rounds of res_upload_wait and level_load the load took folded into
# pause_calls' one "wait", and game_exit's word where menu_answered sets it.
# @port check -- player.gd's three over a case, the calls compared
func _against_use_menu(c: Dictionary, inp: Dictionary, outmem: Dictionary):
	var pl = load("res://player.gd")
	var port := []
	var want := []
	for x in c["calls"]:
		var e: Array = (x as Array).map(func(v): return v if v is String else int(v))
		if str(e[0]) in ["res_upload_wait", "level_load"]:
			if want.is_empty() or str(want[-1][0]) != "wait":
				want.append(["wait"])
			continue
		want.append(e)
	var block := _value(inp, 0x8018FAD8, 1, false, 0)
	for e in pl.use_and_menu(_value(inp, 0x801B25E5, 1, false, 0), _value(inp, 0x801B265C, 2, false, 0),
			_value(inp, 0x801B265E, 2, false, 0), _value(inp, 0x80081876, 2, false, 0),
			_value(inp, 0x80081872, 2, false, 0), _value(inp, 0x801B25A4, 2, true, 0)):
		if str(e[0]) != "pause":
			port.append(e)
			continue
		port.append_array(pl.pause_calls(block))
		for f in pl.menu_answered(int(c["extra"]["answer"]), block, _value(inp, 0x8018FADB, 1, false, 0),
				_value(inp, 0x8018FADC, 1, false, 0)):
			if str(f[0]) == "game_exit":
				for i in 4:
					outmem[0x8009C3F8 + i] = (int(f[1]) >> (8 * i)) & 0xFF
			else:
				port.append(f)
	if str(port) != str(want):
		static_why = "the calls: the game %s, the port %s" % [str(want), str(port)]
	return 0


# ui_menu_chrome's case through chrome_pad: the list's record and the two
# answers' words (ARGS) and the model's window, seen the way _written sees
# one stretch; the counts, prices and things it points at, the gold, the
# scheme's confirm and cancel and the switch out of the case; the sounds
# held to the game's ui_sound calls.
# @port check -- the case into chrome_pad, what it left out of it
func _against_chrome(c: Dictionary, inp: Dictionary, outmem: Dictionary):
	var a: Array = c["args"]
	var rec := int(a[0])
	var word := int(c["extra"]["word"])
	var kind := int(a[4])
	var ids := []
	var counts := []
	var costs := []
	var cp := _value(inp, rec + 0x2C, 4, false, 0)
	var pp := _value(inp, rec + 0x30, 4, false, 0)
	for i in 256:
		ids.append(_value(inp, int(a[1]) + i, 1, false, 0) if int(a[1]) != 0 else 0)
		counts.append(_value(inp, cp + i, 1, false, 0))
		costs.append(_value(inp, pp + 4 * i, 4, true, 0))
	var keep_m := KFMenuModel.m
	var keep_on: int = KFGame.display[2]
	KFGame.display[2] = _value(inp, 0x801B25DF, 1, false, 0)
	var heard := [[]]
	var got := _written_many([[rec, 0x88], [KFMenuModel.AT, KFMenuModel.SIZE]], inp, c,
		func(ms: Array) -> Array:
			var r: PackedByteArray = ms[0]
			var w: PackedByteArray = ms[1]
			var s := {"count": int(r[0x1E]), "rows": int(r[0x1F]), "first": int(r[0x20]),
				"sel": int(r[0x21]), "sel_row": int(r[0x22]), "qty": w.decode_s32(0x2C),
				"gold": _value(inp, 0x801B2534, 4, false, 0), "counts": counts, "costs": costs}
			KFMenuModel.m = w
			KFMenu.heard.clear()
			var res := KFMenu.chrome_pad(s, word, kind, w.decode_s32(0x1C), w.decode_s32(0x20),
				ids if int(a[1]) != 0 else [])
			heard[0] = KFMenu.heard.duplicate()
			r[0x20] = int(s["first"]) & 0xFF
			r[0x21] = int(s["sel"]) & 0xFF
			r[0x22] = int(s["sel_row"]) & 0xFF
			w.encode_s32(0x2C, int(s["qty"]))
			r.encode_s32(0x80, int(res[0]))
			if int(res[1]) == -1:
				r.encode_s32(0x84, -1)
			return [r, w])
	outmem.merge(got)
	KFMenuModel.m = keep_m
	KFGame.display[2] = keep_on
	KFMenu.heard.clear()
	var want := []
	for x in c["calls"]:
		if str(x[0]) == "ui_sound":
			want.append(int(x[1]))
	if str(heard[0]) != str(want):
		static_why = "the sounds: the game %s, the port %s" % [str(want), str(heard[0])]
	return 0


# _written over several stretches at once, for a function of the port that
# writes more than one: `run` takes and gives back one PackedByteArray for
# each [base, size] of `wins`.
# @port check -- the bytes a port's function wrote of several stretches, by two fillings
func _written_many(wins: Array, inp: Dictionary, c: Dictionary, run: Callable) -> Dictionary:
	var out := _runs(c["out"])
	var runs := []
	for fill in [0x00, 0xFF]:
		var ms := []
		for wd in wins:
			var m := PackedByteArray()
			m.resize(int(wd[1]))
			for i in int(wd[1]):
				m[i] = int(inp[int(wd[0]) + i]) if inp.has(int(wd[0]) + i) else fill
			ms.append(m)
		runs.append(run.call(ms))
	var got := {}
	for j in wins.size():
		var base := int(wins[j][0])
		for i in int(wins[j][1]):
			var a0 := int(runs[0][j][i])
			var a1 := int(runs[1][j][i])
			if inp.has(base + i):
				if a0 != int(inp[base + i]) or out.has(base + i):
					got[base + i] = a0
			elif a0 == a1:
				got[base + i] = a0
	return got


# What a function of the port's writes of [base, base + size), seen rather
# than said: run twice over the case's bytes, the ones it did not read
# filled with 0x00 the first time and 0xff the second. A byte it writes
# comes out the same both times; one it does not keeps its filling -- or,
# read, its value, which a write of the same value leaves too, so such a
# byte counts as written when the game's own wrote it. {address: byte}.
# @port check -- the bytes a port's function wrote of a stretch of the game's memory, by two fillings
func _written(base: int, size: int, inp: Dictionary, c: Dictionary, run: Callable) -> Dictionary:
	var out := _runs(c["out"])
	var runs := []
	for fill in [0x00, 0xFF]:
		var m := PackedByteArray()
		m.resize(size)
		for i in size:
			m[i] = int(inp[base + i]) if inp.has(base + i) else fill
		runs.append(run.call(m))
	var got := {}
	for i in size:
		var a0 := int(runs[0][i])
		var a1 := int(runs[1][i])
		if inp.has(base + i):
			if a0 != int(inp[base + i]) or out.has(base + i):
				got[base + i] = a0
		elif a0 == a1:
			got[base + i] = a0
	return got


# The reset's word (0x801aeef8) as light_table_reset or _step leaves it,
# seen the same way: the word set to the case's (or 0 and then ~0 when the
# case did not read it) before `run`, what it is after.
# @port check -- the word KFLightTable.pending is, as the run leaves it
func _written_pending(inp: Dictionary, c: Dictionary, run: Callable) -> Dictionary:
	var out := _runs(c["out"])
	var read := inp.has(KFLightTable.PENDING)
	var ends := []
	for fill in [0, 0xFFFFFFFF]:
		KFLightTable.pending = _value(inp, KFLightTable.PENDING, 4, false, 0) if read else fill
		run.call()
		ends.append(KFLightTable.pending)
	var got := {}
	var w := int(ends[0])
	var written := (int(ends[0]) == int(ends[1])) if not read else \
		(w != _value(inp, KFLightTable.PENDING, 4, false, 0) or out.has(KFLightTable.PENDING))
	if written:
		for i in 4:
			got[KFLightTable.PENDING + i] = (w >> (8 * i)) & 0xFF
	return got


# object_give's case: the thing the table's or made as _gift makes it,
# give_test, the gold or the frames through give_start and give_step with the
# pad's words as loot.gd's _process reads them, the pack and the gold by the
# bytes after.
# @port check -- a whole object_give through loot.gd's parts of it
func _against_give(c: Dictionary, inp: Dictionary, made: Array) -> void:
	var ex: Dictionary = c["extra"]
	var around := _runs(c["around"])
	var k := int(ex["slot"])
	var typ := int(ex["type"])
	var gift := int(ex["gift"]) == 1
	var at := Vector3i(_value(around, 0x801B25F0, 4, true, 0), _value(around, 0x801B25F4, 4, true, 0),
		_value(around, 0x801B25F8, 4, true, 0))
	for i in 24:
		KFObjTable.types[24 * typ + i] = int(around[KFObjTable.TYPES_BASE + 24 * typ + i])
	if gift:
		LOOT_GD.gift_record(k, typ, LOOT_GD.gift_place(coll, at, _value(around, 0x801AEC5E, 2, false, 0)))
	var r := KFObjRec.new()
	r.k = k
	r.extra = {"kind": KFObjTable.type_u8(typ, 1), "c": KFWeapon.s16(KFObjTable.type_u16(typ, 0xC)),
		"e": KFWeapon.s16(KFObjTable.type_u16(typ, 0xE))}
	var gate := {}
	var g := int(ex["gate"])
	if g >= 0:
		gate = {"op": KFObjTable.u8(g, 4), "state": KFObjTable.u16(g, 8)}
	var inv := KFItems.new()
	var keep_level: int = KFItems.level
	KFItems.level = -1
	var a := PackedInt32Array()
	for i in 300:
		a.append(int(around[0x800C85E8 + i]))
	for i in KFItems.COUNT:
		inv.a[i] = a[i]
		inv.b[i] = a[0x96 + i]
	var gold := _value(around, 0x801B2534, 4, false, 0)
	KFRand.next = int(ex["seed"])
	var how: int = LOOT_GD.give_test(r, _value(around, 0x801B2612, 2, false, 0),
		int(around[0x8018FAD8]), gate)
	if how == 1:
		made.append(["announce", 0x19, KFObjTable.u16(k, 0x3A)])
		gold = (gold + KFObjTable.u16(k, 0x3A)) & 0xFFFFFFFF
		r["type"] = 0xFF
	elif how == 2:
		var f: Dictionary = LOOT_GD.give_start(r, at, _value(around, 0x801B2608, 2, false, 0),
			_value(around, 0x801B260A, 2, false, 0), coll)
		f["gift"] = gift
		f["items"] = inv
		var pad: Array = ex["pad"]
		var i := 1
		while true:
			var was := int(pad[i - 1]) if i - 1 < pad.size() else 0
			var now := int(pad[i]) if i < pad.size() else 0
			var press := now if was == 0 else 0
			i += 1
			inv.last_message = -1
			var on: bool = LOOT_GD.give_step(f, press & int(ex["use"]), press != 0)
			if inv.last_message == KFItems.FULL_MESSAGE:
				made.append(["announce", KFItems.FULL_MESSAGE])
			if not on:
				break
			made.append(["frame", KFObjTable.s32(k, 0x14), KFObjTable.s32(k, 0x18), KFObjTable.s32(k, 0x1C),
				KFObjTable.u16(k, 0x24), KFObjTable.u16(k, 0x26), KFObjTable.u16(k, 0x28),
				KFObjTable.u16(k, 0xE), int(f["pitch"]) & 0xFFFF])
		if bool(f["taken"]):
			r["type"] = 0xFF
		made.append(["clear"])
	KFItems.level = keep_level
	var after := _runs(c["out"])
	for i in KFItems.COUNT:
		for w in [[0x800C85E8 + i, inv.a[i]], [0x800C85E8 + 0x96 + i, inv.b[i]]]:
			var want: int = int(after.get(w[0], around[w[0]]))
			if int(w[1]) != want:
				made.append(["the pack at 0x%x: %d, the game %d" % [w[0], w[1], want]])
	var want_gold: int = _value(after, 0x801B2534, 4, false, 0) if after.has(0x801B2534) else _value(around, 0x801B2534, 4, false, 0)
	if want_gold != gold:
		made.append(["the gold %d, the game %d" % [gold, want_gold]])


# How the port's arm is run for a case of the arm: a view of the slot's
# record, and what loot.gd hands it besides.
# @port check -- the case's slot into the port's arm
func _against_arm(name: String, c: Dictionary, inp: Dictionary, made: Array) -> bool:
	var k := int(c["args"][0])
	var r := KFObjRec.new()
	r.k = k
	match name:
		"object_interpreter 0x06":
			r.extra["slot"] = k
			var inside := KFObjRec.new()
			inside.k = int(r["inside"])
			if inside.k < KFObjTable.COUNT:
				inside.extra["slot"] = inside.k
				var tail := []
				for i in 8:
					tail.append(KFObjTable.u8(inside.k, 0x38 + i))
				inside.extra["tail"] = tail
			var player := Vector3i(_value(inp, 0x801B25F0, 4, true, 0), _value(inp, 0x801B25F4, 4, true, 0),
				_value(inp, 0x801B25F8, 4, true, 0))
			LOOT_GD.heard.clear()
			LOOT_GD.lid_step(r, func(m: int, v: int) -> void:
				if inside.k < KFObjTable.COUNT:
					LOOT_GD.thing_mode(inside, m, v),
				func(chest) -> void:
					var sh: Array = LOOT_GD.chest_shot(coll, chest, player, Vector3i.ZERO)
					var pt: Vector3i = sh[0]
					made.append(["effect_spawn", 0xA, 0x83, 0x23, pt.x, pt.y, pt.z, int(sh[1][0]),
						int(sh[1][1]), int(sh[1][2]), int(sh[2][0]) & 0xFFFF, int(sh[2][1]) & 0xFFFF,
						int(sh[2][2]) & 0xFFFF]))
			for h in LOOT_GD.heard:
				var t := KFObjTable.u16(int(h[0]), 6)
				made.append(["object_sound", KFObjTable.BASE + KFObjTable.STRIDE * int(h[0]),
					int(KFObjTable.types[24 * t + 0xF]) if 24 * t + 0xF < KFObjTable.types.size() else 0])
			LOOT_GD.heard.clear()
		"object_interpreter 0x02", "object_interpreter 0x03", "object_interpreter 0x04", \
		"object_interpreter 0x05":
			var at := KFObjTable.BASE + KFObjTable.STRIDE * k
			var t := KFObjTable.u16(k, 6)
			var d := {"state": KFObjTable.u16(k, 8), "counter": KFObjTable.u16(k, 0xA),
				"scale": KFObjTable.u16(k, 0x2C), "lock": KFObjTable.u8(k, 0x38), "b3": KFObjTable.u8(k, 3)}
			var gate := name.ends_with("2")
			var hex := func(v: int) -> int: return v & 0xFFFFFFFF
			var clear := func() -> bool:
				made.append(["collide_query", hex.call(KFObjTable.s32(k, 0x14)), hex.call(KFObjTable.s32(k, 0x18)),
					hex.call(KFObjTable.s32(k, 0x1C)), 0x1130 if gate else 0x700, 0xC80, 0xC0])
				return bool(c["extra"]["clear"])
			var sound := func() -> void:
				made.append(["object_sound", at, KFObjTable.type_u8(t, 0xF)])
			var doors_gd = load("res://doors.gd")
			if gate:
				doors_gd.gate_step(d, clear, func(n: int) -> void:
					made.append(["stamp_rect", KFObjTable.u8(k, 0),
						KFObjTable.u8(k, 0x3B) + n * KFObjTable.type_u8(t, 0xD), KFObjTable.u8(k, 0x3C),
						KFObjTable.u8(k, 0x39), KFObjTable.u8(k, 0x3A), KFObjTable.type_u8(t, 0xD),
						KFObjTable.type_u8(t, 0xE), KFTicks.s16(KFObjTable.u16(k, 0x26)), 0x2D]), sound)
				KFObjTable.put(k, 3, 1, int(d["b3"]))
			else:
				doors_gd.lift_step(d, clear, func(n: int, sel: int) -> void:
					made.append(["stamp_table", KFObjTable.u8(k, 0), hex.call(KFObjTable.s32(k, 0x14)),
						hex.call(KFObjTable.s32(k, 0x1C)), hex.call(KFTicks.s16(KFObjTable.u16(k, 0x26))),
						int(c["extra"]["tables"][n]), sel, 0xFF]), sound)
				if int(d["scale"]) != KFObjTable.u16(k, 0x2C):
					for i in 3:
						KFObjTable.put(k, 0x2C + 2 * i, 2, int(d["scale"]))
			KFObjTable.put(k, 8, 2, int(d["state"]))
			KFObjTable.put(k, 0xA, 2, int(d["counter"]))
		"object_give":
			_against_give(c, inp, made)
		"object_interpreter 0xe3":
			var here := _runs(c["around"])
			var two: Array = load("res://sky.gd").zone_arm(k, _value(here, 0x801B25F0, 4, true, 0),
				_value(here, 0x801B25F8, 4, true, 0))
			if two.is_empty():
				two = c["extra"]["was"]
			var left := _runs(c["out"])
			for i in 2:
				var want: int = int(left.get(0x801AEAE9 + i, c["extra"]["was"][i]))
				if int(two[i]) != want:
					made.append(["byte %d of the zone: %d, the game %d" % [i, int(two[i]), want]])
		"object_interpreter 0x01":
			var t := KFObjTable.u16(k, 6)
			var d := {"state": KFObjTable.u16(k, 8), "counter": KFObjTable.u16(k, 0x40),
				"yaw": KFObjTable.u16(k, 0x26), "yaw0": KFObjTable.u16(k, 0x42), "b1": KFObjTable.u8(k, 1),
				"b3": KFObjTable.u8(k, 3), "bias": KFObjTable.u16(k, 0xE), "x": KFObjTable.s32(k, 0x14),
				"y": KFObjTable.s32(k, 0x18), "z": KFObjTable.s32(k, 0x1C)}
			var was := {}
			for a in [[0x801B25F0, 4], [0x801B25F8, 4], [0x801AEC5E, 2], [0x8009C3DC, 2], [0x801B2646, 2],
					[0x801B2648, 2]]:
				was[a[0]] = _value(inp, a[0], a[1], a[1] == 4, 0)
			var around := _runs(c["around"])
			for a in was:
				if not inp.has(a):
					was[a] = _value(around, a, 4 if a in [0x801B25F0, 0x801B25F8] else 2, a in [0x801B25F0, 0x801B25F8], 0)
			var w := {"x": was[0x801B25F0], "z": was[0x801B25F8], "facing": was[0x801AEC5E],
				"saved": was[0x8009C3DC], "stf": was[0x801B2646], "fwd": was[0x801B2648]}
			var doors_gd = load("res://doors.gd")
			doors_gd.swing_step(d, w, coll, func() -> bool:
				var q: Vector2i = doors_gd.swing_query(d, coll)
				made.append(["collide_query", q.x & 0xFFFFFFFF, int(d["y"]) & 0xFFFFFFFF, q.y & 0xFFFFFFFF,
					0x5DC, KFObjTable.u16(k, 0xC), 0xC0])
				return bool(c["extra"]["clear"]),
				func(n: int) -> void:
					made.append(["stamp_rect", KFObjTable.u8(k, 0), KFObjTable.u8(k, 0x3B) + n,
						KFObjTable.u8(k, 0x3C), KFObjTable.u8(k, 0x39), KFObjTable.u8(k, 0x3A),
						KFObjTable.type_u8(t, 0xD), KFObjTable.type_u8(t, 0xE),
						KFTicks.s16(KFObjTable.u16(k, 0x42)) & 0xFFFFFFFF, 0x2D]),
				func() -> void:
					made.append(["object_sound", KFObjTable.BASE + KFObjTable.STRIDE * k, KFObjTable.type_u8(t, 0xF)]))
			KFObjTable.put(k, 8, 2, int(d["state"]))
			KFObjTable.put(k, 0x40, 2, int(d["counter"]))
			KFObjTable.put(k, 0x26, 2, int(d["yaw"]))
			KFObjTable.put(k, 1, 1, int(d["b1"]))
			KFObjTable.put(k, 0xE, 2, int(d["bias"]))
			var after := _runs(c["out"])            # the player's own words
			for a in [["x", 0x801B25F0, 4], ["z", 0x801B25F8, 4], ["saved", 0x8009C3DC, 2],
					["stf", 0x801B2646, 2], ["fwd", 0x801B2648, 2]]:
				var size: int = a[2]
				var want: int = _value(after, a[1], size, false, 0) if after.has(a[1]) else int(was[a[1]])
				var mask := 0xFFFFFFFF if size == 4 else 0xFFFF
				if (int(w[a[0]]) & mask) != (want & mask):
					made.append(["the player's %s 0x%x, the game 0x%x" % [a[0], int(w[a[0]]) & mask, want & mask]])
		"object_interpreter 0x07":
			r.extra["slot"] = k
			var held := KFObjRec.new()
			held.k = int(r["inside"])
			LOOT_GD.heard.clear()
			LOOT_GD.big_step(r, func(m: int, v: int) -> void:
				if held.k < KFObjTable.COUNT:
					LOOT_GD.thing_mode(held, m, v),
				func() -> void:
					var tile := KFObjTable.type_u8(KFObjTable.u16(k, 6), 0xC)
					if tile != 0xFF:
						KFObjPlace.object_set_present(k, 1, tile, 0))
			for h in LOOT_GD.heard:
				made.append(["object_sound", KFObjTable.BASE + KFObjTable.STRIDE * int(h[0]),
					KFObjTable.type_u8(KFObjTable.u16(int(h[0]), 6), 0xF)])
			LOOT_GD.heard.clear()
		"object_interpreter 0x60", "object_interpreter 0x61":
			var p: Vector3i = r["pos"]
			var t := int(r["type"])
			var f: Array = coll.surface_of(p.x, p.y, p.z, KFObjTable.type_u16(t, 4), KFObjTable.type_u16(t, 8))
			LOOT_GD.fall_step(r, int(f[0]), int(f[1]))
		"object_interpreter 0x62":
			var p: Vector3i = r["pos"]
			var t := int(r["type"])
			var f: Array = coll.surface_of(p.x, p.y, p.z, KFObjTable.type_u16(t, 4), KFObjTable.type_u16(t, 8))
			LOOT_GD.fall_step(r, int(f[0]), int(f[1]), func(_pt: Vector3i) -> void:
				made.append(["splash", KFObjTable.BASE + KFObjTable.STRIDE * k + 0x14,
					0x1000, 0x1770, 0x12C]))
		"object_interpreter 0x09":
			KFObjects.hide_named(k)
		"object_interpreter 0xe6":
			KFObjects.depth_bias(k, _value(inp, 0x801B25F0, 4, true, 0),
				_value(inp, 0x801B25F4, 4, true, 0), _value(inp, 0x801B25F8, 4, true, 0))
		"object_interpreter 0x12":
			KFObjects.clock(k, _value(inp, 0x801C12E8, 4, false, 0))
		"object_interpreter 0x31":
			KFObjects.spin(k)
		"object_interpreter 0x59":
			KFObjects.vanish(k)
		_:
			return false
	return true


# How the port's function is called for a case of the routine: its arguments
# out of the registers, and what they point at out of the case's inputs.
# @port check -- the case's arguments into the port's function
func _against_call(name: String, pl, c: Dictionary, inp: Dictionary, rnd: Callable) -> bool:
	var a: Array = c["args"]
	match name:
		"apply_damage":
			var p := int(a[0])
			var at := Vector3i.ZERO
			if p != 0:
				at = Vector3i(_value(inp, p, 4, true, 0), _value(inp, p + 4, 4, true, 0),
					_value(inp, p + 8, 4, true, 0))
			pl._apply_damage(_value({0: int(a[1]) & 0xFF, 1: (int(a[1]) >> 8) & 0xFF,
				2: (int(a[1]) >> 16) & 0xFF, 3: (int(a[1]) >> 24) & 0xFF}, 0, 4, true, 0),
				p != 0, at, int(a[2]), rnd)
		"hp_add":
			pl._hp_add(_value({0: int(a[0]) & 0xFF, 1: (int(a[0]) >> 8) & 0xFF,
				2: (int(a[0]) >> 16) & 0xFF, 3: (int(a[0]) >> 24) & 0xFF}, 0, 4, true, 0))
		"player_throw":
			var p := int(a[0])
			pl._throw(null if p == 0 else [_value(inp, p, 2, true, 0), _value(inp, p + 2, 2, true, 0),
				_value(inp, p + 4, 2, true, 0)])
		"plane_depth_check":
			pl._plane_depth()
		"player_vertical_pre":
			pl._vertical_pre(_value(inp, 0x801E6474, 4, true, 0))
		"sub_80030c4c":
			pl.drain_heal(KFCreatureAI.s32(int(a[0])))     # a word in a0, signed
		"player_restore":
			pl._restore()
		"clear_movement_state":
			pl.clear_movement()
		"player_state_reset":
			pl._knock_end()
		"player_tilt_spring":
			pl._tilt()
		"sub_80030af8":
			pl._spin_start()
		"item_consume":
			pl.item_consume(int(a[0]))
		"save_loaded_fixup":
			if not pl.equip.load_tables():
				return false
			var au := KFAudio.get_audio()
			au.slots = {}
			au.spell_region = 0
			au.disc.ring.clear()
			au.loaded = {}
			au.chunk_of = {}
			pl.save_loaded_fixup()
			for q in pl.save_spawns:
				au.heard.append(q)
		"equip_armour", "equip_weapon", "new_character":
			if not pl.equip.load_tables():
				return false
			if name == "equip_armour":
				pl.equip_armour(int(a[0]), int(a[1]))
			elif name == "equip_weapon":
				pl.equip_weapon(int(a[0]))
			else:
				pl.new_character()
		"player_knock", "player_knock_hard":
			var v := []
			for q in [int(a[0]), int(a[1])]:
				v.append([_value(inp, q, 2, true, 0), _value(inp, q + 2, 2, true, 0),
					_value(inp, q + 4, 2, true, 0)])
			var frames := _value({0: int(a[2]) & 0xFF, 1: (int(a[2]) >> 8) & 0xFF}, 0, 2, true, 0)
			if name == "player_knock":
				pl._knock(v[0], v[1], frames)
			else:
				pl._knock_hard(v[0], v[1], frames)
		_:
			return false
	return true


# @port check -- a tree of arrays and dictionaries with every number an int, keys sorted, to compare
static func _ints_deep(v):
	if v is Array:
		return (v as Array).map(func(x): return _ints_deep(x))
	if v is Dictionary:
		var keys: Array = (v as Dictionary).keys()
		keys.sort()
		var out := []
		for k in keys:
			out.append([str(k), _ints_deep(v[k])])
		return out
	if v is float:
		return int(v)
	return v


# @port check -- [[address, "hex"], ...] as {address: byte}
static func _runs(rs: Array) -> Dictionary:
	var out := {}
	for r in rs:
		var a := int(r[0])
		var h := str(r[1])
		for i in h.length() / 2:
			out[a + i] = h.substr(2 * i, 2).hex_to_int()
	return out


# @port check -- whether any of the bytes at a..a+n is in the case's bytes
static func _touches(bytes: Dictionary, a: int, n: int) -> bool:
	for i in n:
		if bytes.has(a + i):
			return true
	return false


# @port check -- whether a map's entry covers the byte at k
static func _kept(entries: Array, k: int) -> bool:
	for e in entries:
		if k >= int(e[0]) and k < int(e[0]) + int(e[1]):
			return true
	return false


# @port check -- n little-endian bytes at a, a byte the case lacks taken from `old`
static func _value(bytes: Dictionary, a: int, n: int, signed: bool, old: int) -> int:
	var v := 0
	for i in n:
		var b: int = int(bytes[a + i]) if bytes.has(a + i) else (old >> (8 * i)) & 0xFF
		v |= b << (8 * i)
	if signed and v & (1 << (8 * n - 1)):
		v -= 1 << (8 * n)
	return v


# @port check -- a MEM entry's field of the port's script
static func _field(obj, e: Array) -> int:
	if str(e[3]) == "inventory":
		return int((obj.inventory.a as PackedByteArray)[int(e[4])])
	var v = obj.get(str(e[3]))
	if e[4] is String:
		return int((v as Dictionary).get(str(e[4]), 0))
	return int(v[int(e[4])]) if int(e[4]) >= 0 else int(v)      # an array's, or a vector's


# @port check -- a MEM entry's field of the port's script, set
static func _set_field(obj, e: Array, v: int) -> void:
	if str(e[3]) == "inventory":
		var a: PackedByteArray = (obj.inventory.a as PackedByteArray).duplicate()
		a[int(e[4])] = v & 0xFF
		obj.inventory.a = a
	elif e[4] is String:
		var d: Dictionary = (obj.get(str(e[3])) as Dictionary).duplicate()
		d[str(e[4])] = v
		obj.set(str(e[3]), d)
	elif int(e[4]) >= 0:
		var arr = obj.get(str(e[3]))
		if arr is Array:
			arr = arr.duplicate()
		arr[int(e[4])] = v
		obj.set(str(e[3]), arr)
	else:
		obj.set(str(e[3]), v)


# A blow's aftermath, player.gd against tools/knock.py: apply_damage over a
# spread of hits, the tilt spring for every shake, fall damage, and
# player_move from every position of the recorded knock-backs.
func _knock() -> bool:
	if not FileAccess.file_exists("res://knockcheck.json"):
		print("knock-back: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://knockcheck.json"))
	var pl = load("res://player.gd").new()
	pl.coll = coll
	var bad := 0
	var first := ""
	var n := 0
	const FIELDS := ["pstate", "push", "tilt_vel", "flash", "flash_colour", "vstate", "vvel",
		"death_frames", "hp"]
	for h in d["hits"]:
		n += 1
		var b: Dictionary = h["before"]
		for f in FIELDS:
			var v = b[f]
			pl.set(f, (v as Array).map(func(x): return int(x)) if v is Array else int(v))
		pl.hp_max = int(h["hp_max"])
		pl.gx = int(h["pos"][0])
		pl.gy = int(h["pos"][1])
		pl.gz = int(h["pos"][2])
		pl.facing = int(h["yaw"])
		pl.tilt = [0, 0, 0]
		var draws: Array = (h["draws"] as Array).duplicate()
		var pt = h["point"]
		var at := Vector3i(int(pt[0]), int(pt[1]), int(pt[2])) if pt != null else Vector3i.ZERO
		pl._apply_damage(int(h["dmg"]), pt != null, at, int(h["effect"]),
			func() -> int: return int(draws.pop_front()))
		var got := []
		var want := []
		for f in FIELDS:
			var g = pl.get(f)
			got.append((g as Array).map(func(x): return int(x)) if g is Array else int(g))
			var w = h["after"][f]
			want.append((w as Array).map(func(x): return int(x)) if w is Array else int(w))
		if got != want:
			bad += 1
			if first == "":
				first = "hit state %d hp %d/%d dmg %d effect %d point %s: godot %s, python %s" % [
					int(h["state"]), int(h["hp"]), int(h["hp_max"]), int(h["dmg"]),
					int(h["effect"]), str(pt), str(got), str(want)]
	for sp in d["springs"]:
		n += 1
		pl.tilt = [0, 0, 0]
		pl.tilt_vel = [int(sp[0]), 0, 0]
		var frames := 0
		while true:
			frames += 1
			pl._tilt()
			if pl.tilt == [0, 0, 0] or frames > 200:
				break
		if frames != int(sp[1]):
			bad += 1
			if first == "":
				first = "shake %d: godot %d frames, python %d" % [int(sp[0]), frames, int(sp[1])]
	for fl in d["falls"]:
		n += 1
		if pl.fall_damage(int(fl[0])) != int(fl[1]):
			bad += 1
			if first == "":
				first = "fall %d: godot %d, python %d" % [int(fl[0]), pl.fall_damage(int(fl[0])), int(fl[1])]
	pl.creatures = []
	for m in d["moves"]:
		n += 1
		pl.gx = int(m[0])
		pl.gy = int(m[1])
		pl.gz = int(m[2])
		pl.push = [int(m[3]), 1, int(m[4])]
		pl._push()
		var got := [pl.gx, pl.gy, pl.gz, pl.push[0], pl.push[1], pl.push[2]]
		var want := []
		for i in range(5, 11):
			want.append(int(m[i]))
		if got != want:
			bad += 1
			if first == "":
				first = "move %s: godot %s" % [str(m), str(got)]
	pl.free()
	print("knock-back: %d of %d cases match tools/knock.py (%d hits, %d shakes, %d falls, %d pushes)" % [
		n - bad, n, d["hits"].size(), d["springs"].size(), d["falls"].size(), d["moves"].size()])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# The player's weapon, weapon.gd against tools/weapon.py: every weapon's swing
# and the refill after it frame by frame, the probe's step, the damage to a
# creature and the push it gets; the swords' spells, charged swings frame by
# frame under four ways of holding ACTION, and may_cast; the second swing and
# the flame rod frame by frame, and runs of the combination's presses.
func _weapon() -> bool:
	if not KFWeapon.load_from():
		print("weapon: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://weapon.json"))
	var bad := 0
	var n := 0
	var first := ""
	for sw in d["swings"]:
		var rec: PackedByteArray = KFWeapon.records[int(sw[0])]
		var arms: int = int(sw[2]) if sw.size() > 2 else 0xFF
		var w := {"clock": -1, "meter": 5000, "pause": 0}
		KFWeapon.start(w, rec)
		var swinging := true
		for fr in sw[1]:
			n += 1
			var snd := 0
			var hit := -1
			if swinging:
				var ev := KFWeapon.swing(w, rec)
				snd = 1 if ev["sound"] else 0
				hit = int(ev["hit"])
				if int(w["clock"]) == -1:
					swinging = false
			else:
				KFWeapon.refill(w, rec, 20, false, arms)
			var got := [int(w["clock"]), int(w["meter"]), int(w["pause"]), snd, hit]
			var want := []
			for v in fr:
				want.append(int(v))
			if got != want:
				bad += 1
				if first == "":
					first = "weapon %d: godot %s, python %s" % [int(sw[0]), str(got), str(want)]
				break
	for pr in d["probes"]:
		n += 1
		var got := KFWeapon.probe(coll, int(pr[0]), int(pr[1]), int(pr[2]))
		if got != [int(pr[3]), int(pr[4]), int(pr[5])]:
			bad += 1
			if first == "":
				first = "probe %s: godot %s" % [str(pr), str(got)]
	for dm in d["damages"]:
		n += 1
		var att := []
		var dfn := []
		for i in 8:
			att.append(int(dm[1 + i]))
			dfn.append(int(dm[9 + i]))
		var got := KFWeapon.creature_damage(int(dm[0]), att, dfn, int(dm[17]))
		if got != int(dm[18]):
			bad += 1
			if first == "":
				first = "damage %s: godot %d" % [str(dm), got]
	for kn in d["knocks"]:
		n += 1
		var got := KFWeapon.knock(coll, int(kn[0]), int(kn[1]),
			Vector3i(int(kn[2]), int(kn[3]), int(kn[4])), Vector3i(100700, -12800, 59300), 1625)
		var want := [int(kn[5]), int(kn[6]), int(kn[7])] if int(kn[8]) else []
		if got != want:
			bad += 1
			if first == "":
				first = "knock %s: godot %s" % [str(kn), str(got)]
	for mg in d.get("magic", []):
		var rec: PackedByteArray = KFWeapon.records[int(mg[0])]
		var w := {"clock": -1, "meter": 5000, "pause": 0}
		KFWeapon.start(w, rec, int(mg[2]))
		for fr in mg[3]:
			n += 1
			var ev := KFWeapon.swing(w, rec, int(fr[0]) != 0, int(mg[1]))
			var shot: Array = ev["shot"]
			var got := [int(fr[0]), int(w["clock"]), int(w.get("shots", 0))]
			got.append_array([int(shot[0]), 1 if shot[1] else 0, int(shot[2])] if not shot.is_empty() else [-1, 0, 0])
			var want := []
			for v in fr:
				want.append(int(v))
			if got != want:
				bad += 1
				if first == "":
					first = "weapon %d's magic: godot %s, python %s" % [int(mg[0]), str(got), str(want)]
				break
	for wn in d.get("windows", []):
		n += 1
		var rec: PackedByteArray = KFWeapon.records[int(wn[0])]
		var w := {"phase": int(wn[1]), "clock": int(wn[2]), "charged": int(wn[3]) != 0, "shots": int(wn[4])}
		var shot := KFWeapon.magic_window(w, rec, int(wn[5]) != 0, int(wn[6]))
		var got := [int(w["shots"])]
		got.append_array([int(shot[0]), 1 if shot[1] else 0, int(shot[2])] if not shot.is_empty() else [-1, 0, 0])
		if got != [int(wn[7]), int(wn[8]), int(wn[9]), int(wn[10])]:
			bad += 1
			if first == "":
				first = "magic_window %s: godot %s" % [str(wn.slice(0, 7)), str(got)]
	for sw2 in d.get("swings2", []):
		var rec: PackedByteArray = KFWeapon.records[int(sw2[0])]
		var w := {"clock": -1, "meter": 5000, "pause": 0}
		KFWeapon.start(w, rec, int(sw2[2]), int(sw2[1]))
		for fr in sw2[3]:
			n += 1
			var ev := KFWeapon.swing(w, rec, int(fr[0]) != 0, 0, int(sw2[0]), int(sw2[2]))
			var shot: Array = ev["shot"]
			var got := [int(fr[0]), int(w["clock"]), int(w["hit"]), int(w["sound"]), int(w["pause"]),
				int(w["meter"]), int(w.get("guard", 0))]
			got.append_array([int(shot[0]), 1 if shot[1] else 0, int(shot[2])] if not shot.is_empty() else [-1, 0, 0])
			got.append_array([int(ev["hit"]), 1 if ev["push"] else 0, 1 if ev["fire"] else 0, 1 if ev["sound"] else 0])
			var want := []
			for v in fr:
				want.append(int(v))
			if got != want:
				bad += 1
				if first == "":
					first = "weapon %d's phase %d swing: godot %s, python %s" % [int(sw2[0]), int(sw2[1]), str(got), str(want)]
				break
	for cb in d.get("combos", []):
		var rec: PackedByteArray = KFWeapon.records[int(cb[0])]
		var c := {"time": 0, "next": 0}
		for fr in cb[1]:
			n += 1
			var got := KFWeapon.combo(c, rec, int(fr[0]), int(fr[1]) != 0, [0x40, 0x80, 0x10], int(fr[2]),
				int(fr[3]) != 0, int(fr[4]))
			if [int(c["time"]), int(c["next"]), got] != [int(fr[5]), int(fr[6]), int(fr[7])]:
				bad += 1
				if first == "":
					first = "weapon %d's combination: godot %s, python %s" % [int(cb[0]),
						str([c["time"], c["next"], got]), str(fr.slice(5))]
				break
	for m in d.get("mays", []):
		n += 1
		var wi := int(m[0])
		var rec: PackedByteArray = KFWeapon.records[wi] if wi < KFWeapon.records.size() else PackedByteArray()
		var got := KFWeapon.may_cast(wi, rec, int(m[1]), Array(m[4]), int(m[2]), Array(m[3]))
		if got != int(m[5]):
			bad += 1
			if first == "":
				first = "may_cast %s: godot %d" % [str(m.slice(0, 4)), got]
	# the bows: a draw and its loosing, frame by frame -- the swing, the arrow's
	# slot, the HP, the arrows, the throw, the sound and the slots' md5
	var bows: Array = d.get("bows", [])
	if not bows.is_empty() and not KFAnim.models.has(KFWeapon.MODEL_KEY + 0x1B):
		KFAnim.load_from("res://anim00.json")
	for bw in bows:
		var wi := int(bw[0])
		var rec: PackedByteArray = KFWeapon.records[wi]
		var item: int = KFWeapon.BOWS[wi][1]
		var fx = load("res://effects.gd").new()
		fx.load_records()
		fx.coll = coll
		fx.clear()
		var rands: Array = (bw[7] as Array).duplicate()
		var p := {"pos": (bw[6] as Array).map(func(v): return int(v)),
			"view": (bw[3] as Array).map(func(v): return int(v)), "bob": int(bw[4]),
			"crouch": int(bw[5]), "hp": int(bw[2]), "arrows": {item: int(bw[1])},
			"rand": func() -> int: return int(rands.pop_front()) if not rands.is_empty() else 0}
		var w := {"clock": 0, "phase": 0, "meter": 0, "pause": int(bw[8][0][4]), "arrow": -1}
		var key := KFWeapon.MODEL_KEY + wi
		var verts := func(ph: int, c: int) -> Array:
			return KFAnim.vertices(key, ph, c) if KFAnim.models.has(key) else []
		var thrown := 0
		for fr in bw[8]:
			n += 1
			var ev := KFWeapon.bow(w, rec, wi, int(fr[0]) != 0, p, fx, verts)
			thrown += ev.count("thrown")
			var s: int = int(w["arrow"])
			var got := [int(fr[0]), int(w["clock"]), int(w["phase"]), int(w["meter"]), int(w["pause"]),
				s / 0x4C if s >= 0 else -1, int(p["hp"]), int(p["arrows"][item]), thrown,
				1 if ev.has("sound") else 0]
			var want := (fr as Array).slice(0, 10).map(func(v): return int(v))
			if got != want or fx.m.hex_encode().md5_text() != str(fr[10]):
				bad += 1
				if first == "":
					first = "bow %d: godot %s, python %s%s" % [wi, str(got), str(want),
						"" if got != want else " (the slots differ)"]
				break
		fx.free()
	print("weapon: %d of %d cases match tools/weapon.py (%d swings, %d probes, %d damages, %d pushes, %d charged swings, %d windows, %d may_casts, %d second swings, %d combinations, %d bows' draws)" % [
		n - bad, n, d["swings"].size(), d["probes"].size(), d["damages"].size(), d["knocks"].size(),
		d.get("magic", []).size(), d.get("windows", []).size(), d.get("mays", []).size(),
		d.get("swings2", []).size(), d.get("combos", []).size(), bows.size()])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# The creatures' animation, anim.gd against tools/anim.py: every animation of
# every animated model of level 0 at six clocks -- a weighted sum of all the
# vertices and the middle one.
func _anim() -> bool:
	if not KFAnim.load_from("res://anim00.json"):
		print("animation: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://anim00.json"))
	var bad := 0
	var first := ""
	for c in d["cases"]:
		var v := KFAnim.vertices(int(c[0]), int(c[1]), int(c[2]))
		var sum := 0
		for i in v.size():
			var p: Vector3i = v[i]
			sum += (p.x + p.y + p.z) * (i + 1)
		var mid: Vector3i = v[v.size() / 2]
		if sum != int(c[3]) or [mid.x, mid.y, mid.z] != [int(c[4][0]), int(c[4][1]), int(c[4][2])]:
			bad += 1
			if first == "":
				first = "model %d animation %d clock %d: godot %d %s" % [
					int(c[0]), int(c[1]), int(c[2]), sum, str(mid)]
	print("animation: %d of %d frames match tools/anim.py" % [
		d["cases"].size() - bad, d["cases"].size()])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# The effect machine, effects.gd against tools/effects.py, whose machine the
# game's own effect_spawn and effect_driver hold slot for slot: the same runs
# over snapshots -- bolts, spores and the puffs they leave -- with the world's
# answers replayed in the order the Python machine asked for them. Every
# frame: the same questions asked, the same strikes on the player, and the 128
# slots byte for byte (an md5 of their hex).
# @port check -- an effect run's sounds against the model's, where the case has them
func _fx_heard(fx, run: Dictionary) -> bool:
	if not run.has("heard"):
		return true
	return str(fx.heard) == str(_ints(run["heard"]))


# What the levels gone through leave in VRAM: a texture two of them write,
# one of them and a set of its own on top, in every order of three levels;
# the newest that wrote it shows, and the title's under them all.
# @port check -- crossing.gd texture_set and gone_through, over a document made up here
func _vram_left() -> bool:
	var was := [KFCrossing.retex, KFCrossing.came_through, KFCrossing.vram_set, KFGame.level]
	KFGame.level = 12
	KFCrossing.retex = {"entries": [40.0], "textures": {"t": {"-1,": "", "-1,40": "s", "4,": "a", "5,": "b", "5,40": "c"}}}
	var n := 0
	var good := 0
	for first in [4, 5, 13]:
		for then in [4, 5, 13]:
			for last in [4, 5, 12, 13]:
				KFCrossing.came_through = []
				for lv in [first, then, last]:
					KFCrossing.gone_through(lv)
				var want := ""
				var over := "s"
				for lv in [first, then, last]:
					want = {4: "a", 5: "b"}.get(lv, want)
					over = {5: "c"}.get(lv, over)
				for e in ["", "40"]:
					KFCrossing.vram_set = e
					n += 1
					if KFCrossing.texture_set("t") == (want if e == "" else over) and KFCrossing.texture_set("u") == "":
						good += 1
	KFCrossing.retex = was[0]
	KFCrossing.came_through = was[1]
	KFCrossing.vram_set = was[2]
	KFGame.level = was[3]
	print("VRAM under a level's own: %d of %d ways through three levels show the last that wrote it" % [good, n])
	return good == n


# effects.gd page_image against tools/level3d.py's bake: every page the
# effects' materials sample on level 0, through the material's own CLUT,
# as the PNG the bake wrote it (rtim.page) -- texel for texel, alpha and
# all -- from fxpages00.json's texels and CLUT rows; the palette row an
# effect's +0xe moves to is the same rows further down.
# @port check -- the effects' pages as page_image makes them, against the bake's
func _fx_pages() -> bool:
	var fxs = load("res://effects.gd")
	fxs.fx_level = -2
	fxs.load_pages(0, "res://fxpages00.json")
	if fxs.fx_pages.is_empty() or not ResourceLoader.exists("res://effects00.gltf"):
		print("effect pages: no fxpages00.json or effects00.gltf")
		return true
	var scene: Node = (load("res://effects00.gltf") as PackedScene).instantiate()
	var seen := {}
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		for i in (mesh.get_surface_count() if mesh else 0):
			var mat = mesh.surface_get_material(i)
			if mat != null:
				seen[mat.resource_name] = true
	scene.free()
	var n := 0
	var good := 0
	var first := ""
	for name in seen:
		var parts: PackedStringArray = str(name).split("_")
		if parts.size() < 3 or parts[0] != "tex" or str(name).ends_with("_flat"):
			continue
		var tpage := parts[1].hex_to_int()
		var clut := parts[2].hex_to_int()
		var semi := "_semi" in str(name)
		var file := "res://tex/lv00/tex_%04x_%04x%s.png" % [tpage, clut, "_semi" if semi else ""]
		if not FileAccess.file_exists(file):
			continue
		n += 1
		var ref := Image.load_from_file(ProjectSettings.globalize_path(file))
		ref.convert(Image.FORMAT_RGBA8)
		var img: Image = fxs.page_image(tpage, clut, semi)
		if img != null and img.get_data() == ref.get_data():
			good += 1
		elif first == "":
			first = "%s: %s" % [name, "no page or CLUT" if img == null else "texels differ"]
	print("effect pages: %d of %d of level 0's as the bake wrote them" % [good, n])
	if good != n:
		print("  first difference: " + first)
	return good == n


func _effects() -> bool:
	if not FileAccess.file_exists("res://fxcheck.json"):
		print("effects: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://fxcheck.json"))
	var fx = load("res://effects.gd").new()
	fx.load_records()
	fx.coll = coll                    # the game's arithmetic: roots, bearings
	var rp := FxReplay.new()
	fx.world = rp
	var runs := 0
	var good := 0
	var frames := 0
	var fgood := 0
	var first := ""
	for run in d["runs"]:
		runs += 1
		fx.clear()
		rp.layer_offset = int(run["layer0"])
		for sp in run["spawns"]:
			var args := []
			for v in sp[4]:
				if v == null:
					args.append(null)
				elif typeof(v) == TYPE_DICTIONARY:
					args.append((v["b"] as String).hex_decode())
				else:
					args.append(int(v))
			fx.spawn(int(sp[0]), int(sp[1]), int(sp[2]), (sp[3] as String).hex_decode(), args)
		var ok := true
		for f in run["frames"]:
			frames += 1
			rp.calls = f["q"]
			rp.i = 0
			rp.bad = ""
			rp.hurts = []
			fx.driver()
			var want_h := []
			for h in f["h"]:
				want_h.append(str(h).replace(".0", ""))
			var got_h := rp.hurts.map(func(h): return str(h))
			var same: bool = rp.bad == "" and rp.i == (f["q"] as Array).size() \
				and got_h == want_h and fx.m.hex_encode().md5_text() == str(f["md5"])
			if same:
				fgood += 1
			elif ok:
				ok = false
				if first == "":
					first = "%s, frame %d: %s" % [run["label"], frames,
						rp.bad if rp.bad != "" else ("strikes %s, python %s" % [str(got_h), str(want_h)]
							if got_h != want_h else "the slots differ")]
		if not _fx_heard(fx, run):
			if ok and first == "":
				first = "%s: sounds %s, python %s" % [run["label"], str(fx.heard), str(run.get("heard"))]
			ok = false
		if ok:
			good += 1
	# effect_aim: the velocity and the yaw
	var aims := 0
	var aok := 0
	for c in d.get("aims", []):
		var v: Array = (c as Array).map(func(x): return int(x))
		aims += 1
		var got: Array = fx.aim(v[0], v[1], Vector3i(v[2], v[3], v[4]), v[5],
			Vector3i(v[6], v[7], v[8]), v[9])
		if got == [v[10], v[11], v[12], v[13]]:
			aok += 1
		elif first == "":
			first = "aim %s: godot %s" % [str(v.slice(0, 10)), str(got)]
	# the healing and protecting spells' effects: the player's fields, the rand
	# values and the lighting through the replay
	var heals := 0
	var hgood := 0
	for run in d.get("heals", []):
		heals += 1
		fx.clear()
		rp.fields = {}
		for k in run["fields"]:
			rp.fields[k] = int(run["fields"][k])
		for sp in run["spawns"]:
			var args := []
			for v in sp[4]:
				args.append((v["b"] as String).hex_decode() if typeof(v) == TYPE_DICTIONARY else int(v))
			fx.spawn(int(sp[0]), int(sp[1]), int(sp[2]), (sp[3] as String).hex_decode(), args)
		var ok := true
		for f in run["frames"]:
			frames += 1
			rp.rands = (f["rand"] as Array).map(func(x): return int(x))
			rp.lit = []
			rp.calls = []
			rp.i = 0
			rp.bad = ""
			fx.driver()
			var same: bool = rp.bad == "" and rp.rands.is_empty() \
				and fx.m.hex_encode().md5_text() == str(f["md5"]) \
				and str(rp.lit) == str((f["lit"] as Array).map(func(x): return (x as Array).map(func(y): return int(y))))
			for k in f["fields"]:
				if int(rp.fields[k]) != int(f["fields"][k]):
					same = false
			if same:
				fgood += 1
			elif ok:
				ok = false
				if first == "":
					first = "%s, frame %d: %s" % [run["label"], frames, rp.bad if rp.bad != "" else "the slots, fields or lighting differ"]
		if not _fx_heard(fx, run):
			if ok and first == "":
				first = "%s: sounds %s, python %s" % [run["label"], str(fx.heard), str(run.get("heard"))]
			ok = false
		if ok:
			hgood += 1
	runs += heals
	good += hgood
	# the fire ball: collide_query answered as tools/effects.py's stand-in
	# answered, the hits handed to actor_attack_player compared
	for run in d.get("fires", []):
		runs += 1
		fx.clear()
		rp.layer_offset = int(run["layer0"])
		rp.fields = {}
		for k in run["fields"]:
			rp.fields[k] = int(run["fields"][k])
		rp.bad = ""
		rp.rands = (run.get("spawn_rand", []) as Array).map(func(x): return int(x))
		rp.cws = _ints(run.get("spawn_ask", {}).get("cw", []))
		rp.sfs = _ints(run.get("spawn_ask", {}).get("sf", []))
		fx.trail_next = int(run["fields"].get("tn", 0))
		if run.get("volley") != null:     # a creature's, as its volley throws it
			var vs: Array = run["volley"]
			var vp: Array = vs[2]
			fx.volley_fire(int(vs[0]), int(vs[1]), Vector3i(int(vp[0]), int(vp[1]), int(vp[2])),
				(vs[3] as Array).map(func(x): return int(x)), 0,
				int(vs[4]) if vs.size() > 4 else -1, int(vs[5]) if vs.size() > 5 else -1,
				int(vs[6]) if vs.size() > 6 else 0)
		for sp in run["spawns"]:
			var args := []
			for v in sp[4]:
				if v == null:
					args.append(null)
				elif typeof(v) == TYPE_DICTIONARY:
					args.append((v["b"] as String).hex_decode())
				else:
					args.append(int(v))
			fx.spawn(int(sp[0]), int(sp[1]), int(sp[2]), (sp[3] as String).hex_decode(), args)
		var ok := rp.bad == "" and rp.rands.is_empty() and rp.cws.is_empty() and rp.sfs.is_empty()
		if not ok and first == "":
			first = "%s, its spawn: %s" % [run["label"], rp.bad if rp.bad != "" else "draws or asks left"]
		for f in run["frames"]:
			frames += 1
			rp.calls = f["q"]
			rp.i = 0
			rp.bad = ""
			rp.hits = []
			rp.hurts = []
			rp.strikes = []
			rp.released = []
			rp.cws = _ints(f.get("cw", []))
			rp.sfs = _ints(f.get("sf", []))
			rp.sis = _ints(f.get("si", []))
			rp.ams = _ints(f.get("am", []))
			rp.scs = _ints(f.get("sc", []))
			rp.sts = _ints(f.get("st", []))
			rp.aps = _ints(f.get("ap", []))
			rp.aqs = f.get("aq", []).duplicate(true)
			rp.held = []
			rp.rands = (f.get("rand", []) as Array).map(func(x): return int(x))
			fx.driver()
			var same: bool = rp.bad == "" and rp.i == (f["q"] as Array).size() \
				and rp.cws.is_empty() and rp.sfs.is_empty() and rp.sis.is_empty() \
				and rp.ams.is_empty() and rp.scs.is_empty() and rp.sts.is_empty() \
				and rp.aps.is_empty() and rp.aqs.is_empty() \
				and str(rp.held) == str(_ints(f.get("held", []))) \
				and rp.rands.is_empty() and str(rp.hits) == str(_ints(f["hits"])) \
				and str(rp.hurts) == str(_ints(f.get("hurts", []))) \
				and str(rp.strikes) == str(_ints(f.get("strikes", []))) \
				and str(rp.released) == str(_ints(f.get("released", []))) \
				and fx.m.hex_encode().md5_text() == str(f["md5"])
			if same:
				fgood += 1
			elif ok:
				ok = false
				if first == "":
					var left := []
					for q in [["q", rp.i < (f["q"] as Array).size()], ["cw", not rp.cws.is_empty()],
							["sf", not rp.sfs.is_empty()], ["si", not rp.sis.is_empty()],
							["am", not rp.ams.is_empty()], ["sc", not rp.scs.is_empty()],
							["st", not rp.sts.is_empty()], ["ap", not rp.aps.is_empty()],
							["aq", not rp.aqs.is_empty()], ["held", str(rp.held) != str(_ints(f.get("held", [])))],
							["rand", not rp.rands.is_empty()],
							["slots", fx.m.hex_encode().md5_text() != str(f["md5"])]]:
						if q[1]:
							left.append(q[0])
					first = "%s, frame %d: %s" % [run["label"], frames, rp.bad if rp.bad != "" else
						"%s; hits %s, python %s; strikes %s, python %s; hurts %s, python %s" % [
							str(left), str(rp.hits), str(f["hits"]), str(rp.strikes),
							str(f.get("strikes")), str(rp.hurts), str(f.get("hurts"))]]
		if not _fx_heard(fx, run):
			if ok and first == "":
				first = "%s: sounds %s, python %s" % [run["label"], str(fx.heard), str(run.get("heard"))]
			ok = false
		if ok:
			good += 1
	# what a creature's volley throws: the slots after one arm
	var vols := 0
	var vok := 0
	for v in d.get("volleys", []):
		vols += 1
		fx.clear()
		rp.fields = {}
		for k in v["fields"]:
			rp.fields[k] = int(v["fields"][k])
		rp.bad = ""
		rp.rands = (v.get("rand", []) as Array).map(func(x): return int(x))
		var pt: Array = v["point"]
		var ang: Array = (v["angles"] as Array).map(func(x): return int(x))
		var tg = null                     # an 0x8004 entry's aim, off the limb
		if v.has("target"):
			var ta: Array = v["target"]
			tg = Vector3i(int(ta[0]), int(ta[1]), int(ta[2]))
		fx.volley_fire(int(v["arm"]), int(v["pct"]), Vector3i(int(pt[0]), int(pt[1]), int(pt[2])), ang,
			0, int(v.get("who", -1)), -2 if tg != null else -1, 0, tg)
		if rp.bad == "" and rp.rands.is_empty() and fx.m.hex_encode().md5_text() == str(v["md5"]) and str(fx.heard) == str(_ints(v["heard"])):
			vok += 1
		elif first == "":
			first = "%s: the slots differ %s, or its sounds: %s, python %s" % [v["label"], rp.bad, str(fx.heard), str(v["heard"])]
	fx.free()
	print("effects: %d of %d runs, %d of %d frames of the effect machine as tools/effects.py's (whose machine the game's own effect_spawn and effect_driver hold: 189 of 189 runs, the healing spells' 126 of 126, the fire ball's 168 of 168); %d of %d aims as its effect_aim (600 of 600 the game's); %d of %d volleys as its volley_fire, some along a limb (3687 of 3687 the game's)" % [
		good, runs, fgood, frames, aok, aims, vok, vols])
	if first != "":
		print("  first difference: " + first)
	return good == runs and aok == aims and vok == vols


# What the effects ask of the game, answered from a run tools/effects.py made:
# collide_query's answer and the layer it leaves, in order, and the strikes
# effect_hurt_player is handed, kept.
# opening.gd with what is the disc's, the card's and the chip's stood in for,
# as tools/title.py main_runs stands in for it: a movie so many frames long,
# the volumes and the calls written down.
class TitleRun extends "res://opening.gd":
	var back := 0
	var cards := []
	var asked := 0
	var lens := []
	var films := 0
	var cd := -1
	var did := []
	var over := false

	# the way open_main is entered
	func _arg() -> int:
		return back

	# the run's saves, a card for each time it is asked
	func _saves() -> int:
		asked += 1
		return int(cards[asked - 1])

	# no chip
	func _init_sound() -> void:
		pass

	# no bank
	func _open_bank() -> void:
		pass

	# the main volume written down
	func _main_volume(v: int) -> void:
		did.append(["main", v])

	# the CD's volume written down
	func _cd_volume(v: int) -> void:
		cd = v

	# the disc's pause written down
	func _cd_pause() -> void:
		did.append(["pause"])

	# the music written down, the volume it sets with it
	func play_title_music() -> void:
		cd = 0x7F
		did.append(["music"])

	# a menu's sound written down
	func _sound(s: Array) -> void:
		did.append(["sound"] + s)

	# a movie written down, its frames the run's
	func _movie_named(idx: int) -> void:
		super(idx)
		films += 1
		did.append(["movie", idx])

	# no stream
	func _movie_starts(_idx: int) -> void:
		pass

	# the movie as long as the run has it
	func _movie_ended() -> bool:
		return movie_at >= int(lens[films])

	# no picture
	func _movie_stands() -> void:
		pass

	# no picture
	func _movie_gone() -> void:
		movie_at = 0

	# the return
	func _returned() -> void:
		over = true


class FxReplay:
	var calls: Array = []
	var i := 0
	var layer_offset := 0
	var hurts: Array = []
	var bad := ""
	var fields := {}
	var rands: Array = []
	var lit: Array = []

	func field(name: String) -> int:
		return int(fields.get(name, 0))

	func set_field(name: String, v: int) -> void:
		fields[name] = v & 0xFFFF

	func rand() -> int:
		if rands.is_empty():
			if bad == "":
				bad = "an extra rand"
			return 0
		return int(rands.pop_front())

	func lighting(_rgb: Array, near: int, far: int, k: int) -> void:
		lit.append([near, far, k])

	var hits: Array = []

	func attack_hit(code: int, flags: int, _kind: int, strength: int, stat: int, pct: int,
			back) -> void:
		hits.append([code, flags, strength, stat, pct, back])

	var strikes: Array = []

	func strike_creatures(p: Array, near: int, radius: int, mode: int, edge: int, stat: int,
			_att: Array, scale: int, flags: int, _kind: int) -> void:
		strikes.append([int(p[0]), int(p[1]), int(p[2]), int(p[3]), near, radius, mode, edge,
			stat, scale, flags])

	func collide_query(x: int, y: int, z: int, r: int, h: int, flags: int) -> int:
		if i >= calls.size():
			if bad == "":
				bad = "an extra query (%d, %d, %d)" % [x, y, z]
			return 0
		var c: Array = calls[i]
		i += 1
		var asked := [x, y, z, r, h, flags]
		for k in 6:
			if int(c[k]) != int(asked[k]) and bad == "":
				bad = "query %s, python %s" % [str(asked), str(c.slice(0, 6))]
		layer_offset = int(c[7])
		collide_actor = int(c[8]) if c.size() > 8 else -1
		collide_mask = int(c[6])
		return int(c[6])

	var collide_actor := -1
	var collide_mask := 0

	var ams: Array = []

	func actor_mid(t: int) -> Array:
		if ams.is_empty():
			if bad == "":
				bad = "an extra actor_mid %d" % t
			return [0, 0, 0]
		var c: Array = ams.pop_front()
		if int(c[0]) != t and bad == "":
			bad = "actor_mid %d, python %d" % [t, int(c[0])]
		return [int(c[1]), int(c[2]), int(c[3])]

	var sis: Array = []

	func sight(point: Array, yaw: int, pitch: int, reach: int, ycone: int, pcone: int,
			noise: int) -> Array:
		if sis.is_empty():
			if bad == "":
				bad = "an extra sight %s" % str(point)
			return [-1, -1]
		var c: Array = sis.pop_front()
		var asked := [int(point[0]), int(point[1]), int(point[2]), yaw, pitch, reach, ycone,
			pcone, noise]
		for k in 9:
			if int(c[k]) != int(asked[k]) and bad == "":
				bad = "sight %s, python %s" % [str(asked), str(c.slice(0, 9))]
		for _k in int(c[11]):
			rand()
		return [int(c[9]), int(c[10])]
	var released: Array = []
	var cws: Array = []
	var sfs: Array = []

	func release(c: int) -> void:
		released.append(c)

	func _asked(list: Array, what: String, asked: Array) -> int:
		if list.is_empty():
			if bad == "":
				bad = "an extra %s %s" % [what, str(asked)]
			return 0
		var c: Array = list.pop_front()
		for k in 5:
			if int(c[k]) != int(asked[k]) and bad == "":
				bad = "%s %s, python %s" % [what, str(asked), str(c.slice(0, 5))]
		return int(c[5])

	func collide_wrapper(x: int, y: int, z: int, r: int, h: int) -> int:
		return _asked(cws, "collide_wrapper", [x, y, z, r, h])

	func surface(x: int, y: int, z: int, r: int, h: int) -> int:
		return _asked(sfs, "surface", [x, y, z, r, h])

	var scs: Array = []
	var sts: Array = []
	var aps: Array = []

	func surface_ceiling(x: int, y: int, z: int, r: int, h: int) -> Array:
		if scs.is_empty():
			if bad == "":
				bad = "an extra surface_ceiling %s" % str([x, y, z, r, h])
			return [0, 0]
		var c: Array = scs.pop_front()
		var asked := [x, y, z, r, h]
		for k in 5:
			if int(c[k]) != int(asked[k]) and bad == "":
				bad = "surface_ceiling %s, python %s" % [str(asked), str(c.slice(0, 5))]
		return [int(c[5]), int(c[6])]

	func spot_taken(x: int, y: int, z: int, r: int, own: int) -> int:
		return _asked(sts, "spot_taken", [x, y, z, r, own])

	func actor_point(t: int) -> PackedByteArray:
		var b := PackedByteArray()
		b.resize(16)
		if aps.is_empty():
			if bad == "":
				bad = "an extra actor_point %d" % t
			return b
		var c: Array = aps.pop_front()
		if int(c[0]) != t and bad == "":
			bad = "actor_point %d, python %d" % [t, int(c[0])]
		for i in 4:
			b.encode_s32(4 * i, int(c[1 + i]))
		return b

	var aqs: Array = []
	var held: Array = []

	func _aq(what: String, t: int) -> Array:
		if aqs.is_empty():
			if bad == "":
				bad = "an extra %s %d" % [what, t]
			return [0, 0, 0, 0]
		var c: Array = aqs.pop_front()
		if (str(c[0]) != what or int(c[1]) != t) and bad == "":
			bad = "%s %d, python %s %d" % [what, t, str(c[0]), int(c[1])]
		return c.slice(2)

	func actor_op(t: int) -> int:
		return int(_aq("actor_op", t)[0])

	func actor_xz(t: int) -> Array:
		var c := _aq("actor_xz", t)
		return [int(c[0]), int(c[1])]

	func actor_size(t: int) -> Array:
		var c := _aq("actor_size", t)
		return [int(c[0]), int(c[1])]

	func charger(t: int, _vertex: int) -> Array:
		return _aq("charger", t)

	func actor_target(t: int, _off: int) -> PackedByteArray:
		var c := _aq("actor_target", t)
		var b := PackedByteArray()
		b.resize(16)
		for i in 4:
			b.encode_s32(4 * i, int(c[i]))
		return b

	func hold(c: int) -> void:
		held.append(c)

	func player_point() -> PackedByteArray:
		var b := PackedByteArray()
		b.resize(16)
		for i in 4:
			b.encode_s32(4 * i, field(["px", "py", "pz", "pw"][i]))
		return b

	func hurt_player(p: Vector3i, a1: int, radius: int, mode: int, edge: int, attacks: Array,
			effect: int, more: Array, scale: int, pct: int) -> void:
		hurts.append([p.x, p.y, p.z, a1, radius, mode, edge, attacks, effect, more, scale, pct])


# The lift doors' arm, doors.gd's lift_step against tools/doors.py
# lift_cycle: state, counter, scale and which half of each table is down,
# frame by frame from USE, shut at once and kept open seven frames.
func _lifts() -> bool:
	if not FileAccess.file_exists("res://liftcheck.json"):
		print("lift doors: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://liftcheck.json"))
	var script = load("res://doors.gd")
	var n := 0
	var bad := 0
	var first := ""
	for run in doc["runs"]:
		var d := {"state": 1, "counter": 0, "scale": 0}
		var sel := [0, 0]
		var held := [int(run["wait"])]
		var clear := func() -> bool:
			if held[0] > 0:
				held[0] -= 1
				return false
			return true
		var stamp := func(t: int, v: int) -> void:
			sel[t] = v
		for want in run["frames"]:
			script.lift_step(d, clear, stamp)
			var got := [int(d["state"]), int(d["counter"]), int(d["scale"]), sel[0], sel[1]]
			var w := []
			for v in want:
				w.append(int(v))
			n += 1
			if got != w:
				bad += 1
				if first == "":
					first = "frame %d: godot %s python %s" % [n, str(got), str(w)]
	var gn := 0
	for run in doc.get("gates", []):
		var g := {"state": 1, "counter": 0, "lock": int(run["lock"])}
		var laid := [script.GATE_SHUT]
		var gheld := [int(run["wait"])]
		var gclear := func() -> bool:
			if gheld[0] > 0:
				gheld[0] -= 1
				return false
			return true
		var gstamp := func(k: int) -> void:
			laid[0] = k
		for want in run["frames"]:
			script.gate_step(g, gclear, gstamp)
			var got := [int(g["state"]), int(g["counter"]), laid[0]]
			var w := []
			for v in want:
				w.append(int(v))
			n += 1
			gn += 1
			if got != w:
				bad += 1
				if first == "":
					first = "gate frame %d: godot %s python %s" % [gn, str(got), str(w)]
	var wn := 0
	for run in doc.get("walls", []):
		var wd := {"state": 0, "counter": 0, "scale": 0, "lock": 60, "b1": 0,
			"stay": bool(run["stay"])}
		var wlaid := [0]
		var f := 0
		for want in run["frames"]:
			var inside: bool = f >= int(run["enter"]) and (run["leave"] == null or f < int(run["leave"]))
			script.wall_step(wd, func() -> bool: return inside,
				func(sel: int) -> void: wlaid[0] = sel)
			var got := [int(wd["state"]), int(wd["counter"]), int(wd["scale"]), int(wlaid[0])]
			var w := []
			for v in want:
				w.append(int(v))
			n += 1
			wn += 1
			if got != w:
				bad += 1
				if first == "":
					first = "wall frame %d: godot %s python %s" % [f, str(got), str(w)]
			f += 1
	var dn := 0
	for run in doc.get("doubles", []):
		var dd := {"state": 0, "counter": 0x3E8}
		for k in run["d"]:
			dd[k] = int(run["d"][k])
		var dw := {}
		for k in run["w"]:
			dw[k] = int(run["w"][k])
		var left := [int(run["held"])]
		var dlaid := [-1]
		var dclear := func() -> bool:
			if left[0] > 0:
				left[0] -= 1
				return false
			return true
		var dstamp := func(k: int) -> void:
			dlaid[0] = k
		for want in run["frames"]:
			if int(want[0]) != 0:
				dd["state"] = 1
			dw["facing"] = int(want[1])
			dw["view"] = int(want[2])
			script.double_step(dd, dw, coll, dclear, dstamp)
			var got := [int(want[0]), dw["facing"], dw["view"], int(dd["state"]), int(dd["counter"]),
				int(dd["yaw"]), int(dd.get("pyaw", 0)), int(dw["x"]), int(dw["z"]), int(dw["stf"]),
				int(dw["fwd"]), int(dw["saved"]), int(dlaid[0])]
			var w := []
			for v in want:
				w.append(int(v))
			n += 1
			dn += 1
			if got != w:
				bad += 1
				if first == "":
					first = "double door frame %d: godot %s python %s" % [dn, str(got), str(w)]
	print("lift doors: %d of %d frames match tools/doors.py (%d of them a gate's, %d a hidden wall's, %d a double door's)" % [n - bad, n, gn, wn, dn])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# The levels' look routine -- levels 4, 6 and 26 have the same code --
# KFLightTable.look against level 4's own, run by tools/mipsrun.py over its
# records and strewn ones, any source record, the fraction 0 to 0x1000 and
# past it (tools/levelin.py look_cases): the record's 48 bytes after.
# @port check -- KFLightTable.look against the overlay's own look routine
func _looks() -> bool:
	if not FileAccess.file_exists("res://lookcheck.json"):
		print("looks: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://lookcheck.json"))
	var keep := KFLightTable.source.duplicate()
	if KFLightTable.source.size() < KFLightTable.RECORDS * KFLightTable.SRC:
		KFLightTable.source.resize(KFLightTable.RECORDS * KFLightTable.SRC)
	var ok := 0
	var cases: Array = doc["cases"]
	for c in cases:
		var a := PackedByteArray((c[0] as Array).map(func(v): return int(v)))
		var b := PackedByteArray((c[1] as Array).map(func(v): return int(v)))
		var k := int(c[2])
		var at := k * KFLightTable.SRC
		for i in KFLightTable.SRC:
			KFLightTable.source[at + i] = int(c[3][i])
		KFLightTable.look(a, b, KFLightTable.SOURCE + at, int(c[4]))
		var got := Array(KFLightTable.source.slice(at, at + KFLightTable.SRC))
		var want := (c[5] as Array).map(func(v): return int(v))
		if str(got) == str(want):
			ok += 1
		elif ok == 0:
			print("  first difference: record %d at t 0x%x: godot %s, the game %s" % [k, int(c[4]),
				str(got), str(want)])
	KFLightTable.source = keep
	print("looks: %d of %d runs of level 4's own look routine (6's and 26's the same code) answered alike, the source record's 48 bytes" % [
		ok, cases.size()])
	return ok == cases.size()


# The music's 23 sequences (sound/seqNN.seq) through KFMusic.read, against
# what tools/vab.py walks of each (seqs.json): the ticks a quarter, the
# tempo, the rhythm, the notes, the channels, the ticks to the end and where
# the track ends.
func _music() -> bool:
	var path := "res://sound/seqs.json"
	if not FileAccess.file_exists(path):
		print("music: no sequences to check against")
		return true
	var walks: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var ok := 0
	var first := ""
	for k in walks:
		var w: Dictionary = walks[k]
		var r := KFMusic.read(FileAccess.get_file_as_bytes("res://sound/seq%02d.seq" % int(k)))
		var mine := [int(r["resolution"]), int(r["tempo"]), str(r["rhythm"]), int(r["notes"]),
			str(r["channels"]), int(r["ticks"]), int(r["end"])]
		var theirs := [int(w["resolution"]), int(w["tempo"]),
			str((w["rhythm"] as Array).map(func(v): return int(v))), int(w["notes"]),
			str((w["channels"] as Array).map(func(v): return int(v))), int(w["ticks"]),
			-1 if w["end"] == null else int(w["end"])]
		if str(mine) == str(theirs):
			ok += 1
		elif first == "":
			first = "sequence %s: godot %s, tools/vab.py %s" % [k, str(mine), str(theirs)]
	print("music: %d of %d sequences read alike (the header, the notes, the channels, the ticks, the end)%s" % [
		ok, walks.size(), "" if first == "" else "; first difference: " + first])
	return ok == walks.size()


# A stand-in for the player that _phantoms asks the worn slots and MP of.
class PhantomPlayer extends Node3D:
	var worn: Array
	var mp: int
	func _init(w: Array, m: int) -> void:
		worn = w
		mp = m


# a player.gd for collide_target's cases, made for them and freed after
var target_pl = null
# an actors.gd for actor_spot's cases, likewise
var spot_an = null
var act_an = null
var arm_pl = null
var drv_an = null
# an effects.gd for effect_half_back's cases
var half_fx = null
# player_move_cases' player, and the level it stands on
var move_pl = null
var move_level := -1


# world_query's effects.gd, with the player and the creatures beside it
var query_fx: Node = null


# @port check -- an effects.gd and an actors.gd side by side, no scene about them
static func _query_world() -> Node:
	var root := Node.new()
	var fx: Node = EFFECTS_GD.new()
	fx.name = "Effects"
	var an = load("res://actors.gd").new()
	an.name = "Actors"
	root.add_child(fx)
	root.add_child(an)
	for i in 200:
		an.actors.append(null)
	fx.player = _move_player()
	return root


# @port check -- a player.gd of MOVE_STAND_IN's
static func _move_player():
	var gd := GDScript.new()
	gd.source_code = MOVE_STAND_IN
	gd.reload()
	return gd.new()


# A level's collision as tools/routines.py move_level lays it out, with the
# tables every level has from `from`, and the level's objects beside it.
# @port check -- a KFCollision out of a case's level
static func _move_coll(from: KFCollision, d: Dictionary) -> KFCollision:
	var cl := KFCollision.new()
	for f in ["radius", "body", "isqrt_table", "isqrt_below", "sin_table", "ratan_table"]:
		cl.set(f, from.get(f))
	cl.cells = PackedInt32Array(d["cells"])
	cl.occ = PackedInt32Array(d["occ"])
	cl.fence = PackedByteArray(d["fence"])
	cl.shapes = d["shapes"]
	cl.set_meta("table", PackedByteArray(str(d["table"]).hex_decode()))
	cl.set_meta("types", PackedByteArray(str(d["types"]).hex_decode()))
	return cl
# the level object_collide's cases last read, its table and type rows
var obj_level := -1
var obj_table := PackedByteArray()
var obj_types := PackedByteArray()


# The game's own small routines, called by tools/mipsrun.py over a snapshot
# (tools/routines.py), against the port's copies one call at a time: the sine
# and cosine, the bearings, the square roots, the range tests, facing_test,
# approach, fixed_madd, angle_approach, spring_to, angle_lerp, the lengths
# and vec_to_angles, has_item (KFLevelIn's and KFItems'), the kinds'
# kind_behaviour_with_op, the creatures' angle test and vec_scale, the
# meters' refill, a blow's one type against a creature, player_in_rect and
# the creatures' lob, lob_solve --
# its answer, and the frames and the pitch it wrote when it threw -- and
# matrix_from_angles, the turn every model is drawn by, against loot.gd's
# game_basis within 0.002; actor_set_animation's frames; screen_capture's
# two packets of each of its 32 frames (KFCapture.frames); and
# collide_target's object case over every level's solid objects, each
# record and its type row put into the table (player.gd collide_target);
# actor_spot_taken and actor_in_range over strewn slots (actors.gd first_at);
# player_step_distances (player.gd step_distances); object_collide over
# every level's table, records changed (collision.gd object_collide).
func _routines() -> bool:
	if not FileAccess.file_exists("res://routinecheck.json"):
		print("routines: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://routinecheck.json"))
	var r: Dictionary = doc["routines"]
	# collide_target's cases write their records into the object table: as it was, after
	var keep_table := KFObjTable.bytes.duplicate()
	var keep_types := KFObjTable.types.duplicate()
	var keep_level := KFObjTable.level
	var n := 0
	var bad := 0
	var first := ""
	var per := {}
	for name in r:
		var ok := 0
		for row in r[name]:
			var c: Array = (row as Array).map(func(v): return int(v))
			var want: int = c[c.size() - 1]
			var got := 0
			match name:
				"game_sin":
					got = coll.game_sin(c[0])
				"game_cos":
					got = coll.game_cos(c[0])
				"arctan_unit":
					got = coll.arctan_unit(c[0])
				"vec_angle":
					got = coll.vec_angle(c[0], c[1])
				"ratan2":
					got = coll.ratan2(c[0], c[1])
				"game_isqrt":
					got = coll.isqrt(c[0])
				"game_sqrt12":
					got = coll.sqrt12(c[0])
				"lob_solve":
					var l: Array = coll.lob_solve(c[0], c[1], c[2], c[3], c[4])
					got = 1 if int(l[0]) == c[5] and (c[5] != 0 or (int(l[1]) == c[6]
						and int(l[2]) == c[7])) else 0
					want = 1
				"in_range":
					got = coll.in_range(c[0], c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8])
				"in_range_3d":
					got = coll.in_range_3d(Vector3i(c[0], c[1], c[2]), c[3],
						Vector3i(c[4], c[5], c[6]), c[7], c[8])
				"in_oriented_rect":
					got = coll.in_oriented_rect(c[0], c[1], c[2], c[3], c[4], c[5], c[6],
						c[7], c[8], c[9], c[10])
				"facing_test":
					got = 1 if KFCreatureAI.facing_test(c[0], c[1], c[2]) else 0
					want = 1 if want != 0 else 0
				"approach":
					got = KFCreatureAI.approach(c[0], c[1], c[2])
				"fixed_madd":
					got = KFCreatureAI.lerp_fixed(c[0], c[1], c[2])
				"angle_approach":
					got = KFCreatureAI.angle_approach(c[0], c[1], c[2])
				"spring_to":
					got = KFCreatureAI.spring_to(c[0], c[1], c[2], c[3], c[4])
				"angle_lerp":
					got = KFCreatureAI.angle_lerp(c[0], c[1], c[2])
				"vec_length_2d":
					got = coll.vec_length_2d(c[0], c[1])
				"vec_length_3d":
					got = coll.vec_length_3d(c[0], c[1], c[2])
				"has_item":
					var m := {"mem": {}, "calls": []}
					KFLevelIn.wr(m, KFLevelIn.INV_A + c[0], c[1])
					KFLevelIn.wr(m, KFLevelIn.INV_B + c[0], c[2])
					var inv := KFItems.new()
					inv.a[c[0]] = c[1]
					inv.b[c[0]] = c[2]
					got = KFLevelIn.has_item(m, c[0])
					if (1 if inv.has_item(c[0]) else 0) != got:
						got = -1
				"angle_greater":
					got = 1 if KFCreatureAI._gt(c[0], c[1]) else 0
				"vec_scale":
					var vs: Array = KFCreatureAI.vec_scale(c[0], [c[1], c[2], c[3]])
					got = 1 if (int(vs[0]) & 0xFFFF) == c[4] and (int(vs[1]) & 0xFFFF) == c[5] \
						and (int(vs[2]) & 0xFFFF) == c[6] else 0
				"collide_target":
					# the record and its type row into the table, then the object's case
					if KFObjTable.bytes.size() != KFObjTable.SIZE:
						KFObjTable.bytes.resize(KFObjTable.SIZE)
					var k: int = c[0]
					var tt: int = c[1]
					for i in 0x44:
						KFObjTable.bytes[KFObjTable.STRIDE * k + i] = c[2 + i]
					if KFObjTable.types.size() < 24 * (tt + 1):
						KFObjTable.types.resize(24 * (tt + 1))
					for i in 24:
						KFObjTable.types[24 * tt + i] = c[2 + 0x44 + i]
					if target_pl == null:
						target_pl = load("res://player.gd").new()
					var tgt: Array = target_pl.collide_target(-1, k)
					got = 1 if tgt == c.slice(2 + 0x44 + 24, 2 + 0x44 + 24 + 6) else 0
					if got == 0 and first == "":
						first = "collide_target slot %d: godot %s, the game %s" % [k, str(tgt), str(c.slice(2 + 0x44 + 24, 2 + 0x44 + 24 + 6))]
				"within":
					got = 1 if KFCreatureAI.within(c[0], c[1], c[2], c[3]) else 0
				"angle_diff":
					got = KFCreatureAI.angle_diff(c[0], c[1])
				"angle_past":
					got = 1 if KFCreatureAI.angle_past(c[0], c[1]) else 0
				"random_spread":
					var draws := [c[1], c[2]]
					got = KFCreatureAI.random_spread(c[0], func() -> int: return int(draws.pop_front()))
				"vec_madd_s16":
					var vm := KFCreatureAI.vec_madd_s16(Vector3i(c[0], c[1], c[2]), Vector3i(c[3], c[4], c[5]), c[6])
					got = 1 if vm == Vector3i(c[7], c[8], c[9]) else 0
				"sound_end":
					# the game's slots and music into a KFAudio of its own, a spy for
					# its library; the music's calls, the banks closed, the slots,
					# the tick taken off
					var au0 := KFAudio.new()
					var spy := SpyLib.new()
					spy.open.fill(1)
					au0.lib = spy
					au0.music_playing = c[0]
					au0.music_seq = KFLibSnd.s16(c[1])
					au0.slots = {}
					for s in 0xB3:
						if c[2 + s] != 0xFFFF:
							au0.slots[s] = KFLibSnd.s16(c[2 + s])
					au0.sound_end()
					var nc: int = c[2 + 2 * 0xB3]
					var calls: Array = []
					for i in nc:
						calls.append(c.slice(3 + 2 * 0xB3 + 4 * i, 3 + 2 * 0xB3 + 4 * i + 4))
					var music_said := calls.filter(func(x): return int(x[0]) in [2, 3, 4])
					var closed := {}
					for x in calls:
						if int(x[0]) == 5 and int(x[1]) >= 0 and int(x[1]) < 16:
							closed[int(x[1])] = true
					var ok_close := true
					for id in 16:
						if (spy.open[id] == 0) != closed.has(id):
							ok_close = false
					var ok_slots := true
					for s in 0xB3:
						var want_after: int = c[2 + 0xB3 + s]
						var mine_after := int(au0.slots.get(s, -1)) & 0xFFFF
						if mine_after != want_after:
							ok_slots = false
					var ended := calls.any(func(x): return int(x[0]) == 6)
					got = 1 if str(spy.spy_log) == str(music_said) and ok_close and ok_slots \
						and ended == (not au0.ticking) else 0
					if got == 0 and first == "":
						first = "sound_end playing %d seq %d: godot %s %s %s, the game %s" % [c[0], c[1], str(spy.spy_log), str(ok_close), str(ok_slots), str(music_said)]
					au0.free()
				"rot_matrix_z":
					got = 1 if str(Array(coll.rot_matrix_z(c[0]))) == str(c.slice(1, 10)) else 0
					if got == 0 and first == "":
						first = "rot_matrix_z(%d): godot %s, the game %s" % [c[0], str(Array(coll.rot_matrix_z(c[0]))), str(c.slice(1, 10))]
				"draw_tile":
					# terrain.gd: the tile a cell asks, its turn (place) and
					# its light (light_of); the turn and the place in the
					# camera player.gd eye_basis makes of the view's angles,
					# in the game's axes, as near as draw_matrix's
					var tt = load("res://terrain.gd")
					var eye_of: Basis = load("res://player.gd").eye_basis([c[8], c[9], c[10]])
					var axes := Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1))
					var seen_as: Basis = axes * (eye_of.inverse() * tt.place(0, 0, 0, int(c[2]) & 3).basis) * axes
					var stands: Vector3 = axes * (eye_of.inverse() * (axes * Vector3(c[5], c[6], c[7])))
					var dt_bad := [] if int(c[11]) == int(c[0]) else ["tile %d/%d" % [c[0], c[11]]]
					for i in 3:
						for j in 3:
							if absf(seen_as[j][i] * 4096.0 - float(c[12 + 3 * i + j])) > 20.0:
								dt_bad.append("R%d%d %.1f/%d" % [i + 1, j + 1, seen_as[j][i] * 4096.0, c[12 + 3 * i + j]])
						if absf(stands[i] - float(c[21 + i])) > 2.0 + stands.length() * 0.003:
							dt_bad.append("TR%d %.1f/%d" % [i, stands[i], c[21 + i]])
					var lit_got := []
					for part in tt.light_of(coll.look, int(c[2]) & 3, int(c[4]) & 0x3F):
						lit_got += Array(part)
					if str(lit_got) != str(c.slice(24, 47)):
						dt_bad.append("light %s/%s" % [str(lit_got), str(c.slice(24, 47))])
					got = 1 if dt_bad.is_empty() else 0
					if got == 0 and first == "":
						first = "draw_tile %s: godot/the game %s" % [str(c.slice(0, 11)), str(dt_bad)]
				"draw_matrix":
					# effects.gd draw_transform against the camera player.gd
					# eye_basis makes of the view's angles, taken back into the
					# eye's space and the game's axes: the GTE's rotation within
					# 20 of 4096 a unit of scale, its translation within 2 and
					# three thousandths of the distance -- the game's fixed point,
					# RotMatrix's view matrix good to about a five-hundredth over
					# 400 rows; a matrix taken wrong is off by thousands. And
					# effects.gd light_of over level 0's grid and light table
					# (a1's, byte for byte): the light matrix, the colour matrix,
					# the background and the fog's near and far, exactly
					var eye_t := Transform3D(load("res://player.gd").eye_basis([c[13], c[14], c[15]]),
						Vector3(c[10], -c[11], -c[12]) / 1000.0)
					var dt: Transform3D = load("res://effects.gd").draw_transform(c[0],
						Vector3i(c[1], c[2], c[3]), Vector3i(c[4], c[5], c[6]),
						Vector3i(c[7], c[8], c[9]), eye_t, c[13])
					var in_eye := eye_t.affine_inverse() * dt
					var fb := Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1))
					var rb := fb * in_eye.basis * fb
					var tv := fb * in_eye.origin * 1000.0
					var rtol := 20.0 * maxf(1.0, float(maxi(maxi(absi(c[4]), absi(c[5])), absi(c[6]))) / 4096.0)
					var ttol := 2.0 + tv.length() * 0.003
					var dm_bad := []
					for i in 3:
						for j in 3:
							if absf(rb[j][i] * 4096.0 - float(c[20 + 3 * i + j])) > rtol:
								dm_bad.append("R%d%d %.1f/%d" % [i + 1, j + 1, rb[j][i] * 4096.0, c[20 + 3 * i + j]])
						if absf(tv[i] - float(c[29 + i])) > ttol:
							dm_bad.append("TR%d %.1f/%d" % [i, tv[i], c[29 + i]])
					var dl: Array = load("res://effects.gd").light_of(coll, c[0], Vector3i(c[1], c[2], c[3]),
						c[16], c[17], c[18], c[7], c[9], [c[10], c[12], 1 if c[19] == 0 else 2])
					var dl_got: Array = Array(dl[0]) + Array(dl[1]) + Array(dl[2]) + Array(dl[3])
					if str(dl_got) != str(c.slice(32, 55)):
						dm_bad.append("light %s/%s" % [str(dl_got), str(c.slice(32, 55))])
					got = 1 if dm_bad.is_empty() else 0
					if got == 0 and first == "":
						first = "draw_matrix +8 0x%x turn %s scale %s place %s eye %s view %s floor %d second %d far %d layer %d: godot/the game %s" % [c[0],
							str(c.slice(1, 4)), str(c.slice(4, 7)), str(c.slice(7, 10)), str(c.slice(10, 13)),
							str(c.slice(13, 16)), c[16], c[17], c[18], c[19], str(dm_bad)]
				"creature_draw":
					# actors.gd draw_transform_of against the camera eye_basis makes,
					# back in the eye's space and the game's axes, as draw_matrix;
					# its light as the effects' is
					var ce := Transform3D(load("res://player.gd").eye_basis([c[13], c[14], c[15]]),
						Vector3(c[10], -c[11], -c[12]) / 1000.0)
					var ct: Transform3D = load("res://actors.gd").draw_transform_of(c[0] != 0,
						Vector3i(c[1], c[2], c[3]), Vector3i(c[4], c[5], c[6]), Vector3i(c[7], c[8], c[9]), ce, c[13])
					var c_in := ce.affine_inverse() * ct
					var cfb := Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1))
					var crb := cfb * c_in.basis * cfb
					var ctv := cfb * c_in.origin * 1000.0
					var crtol := 20.0 * maxf(1.0, float(maxi(maxi(absi(c[4]), absi(c[5])), absi(c[6]))) / 4096.0)
					var cttol := 2.0 + ctv.length() * 0.003
					var cd_bad := []
					for i in 3:
						for j in 3:
							if absf(crb[j][i] * 4096.0 - float(c[19 + 3 * i + j])) > crtol:
								cd_bad.append("R%d%d %.1f/%d" % [i + 1, j + 1, crb[j][i] * 4096.0, c[19 + 3 * i + j]])
						if absf(ctv[i] - float(c[28 + i])) > cttol:
							cd_bad.append("TR%d %.1f/%d" % [i, ctv[i], c[28 + i]])
					# and actors.gd light_of over level 0's grid and table, exactly
					var cl: Array = load("res://actors.gd").light_of(coll, c[0] != 0, Vector3i(c[1], c[2], c[3]),
						c[16], c[17], c[18], c[7], c[9])
					var cl_got: Array = Array(cl[0]) + Array(cl[1]) + Array(cl[2]) + Array(cl[3])
					if str(cl_got) != str(c.slice(31, 54)):
						cd_bad.append("light %s/%s" % [str(cl_got), str(c.slice(31, 54))])
					got = 1 if cd_bad.is_empty() else 0
					if got == 0 and first == "":
						first = "creature_draw flag %d turn %s scale %s place %s eye %s view %s: godot/the game %s" % [c[0],
							str(c.slice(1, 4)), str(c.slice(4, 7)), str(c.slice(7, 10)), str(c.slice(10, 13)),
							str(c.slice(13, 16)), str(cd_bad)]
				"compass_spring":
					# compass.gd spring: the velocity and the yaw after
					var sp: Array = load("res://compass.gd").spring(c[1], c[2], c[3])
					got = 1 if [int(sp[0]), int(sp[1])] == [c[4], c[5]] else 0
					if got == 0 and first == "":
						first = "compass_spring velocity %d yaw 0x%x view 0x%x: godot %s, the game [%d, %d]" % [c[1], c[2], c[3],
							str(sp), c[4], c[5]]
				"held_matrix":
					# held.gd hand_transform in the game's axes: the GTE's rotation
					# within 20 of 4096 (RotMatrix's own sine table and products,
					# 4.5 at the median over 300 rows), its translation
					var ht: Transform3D = load("res://held.gd").hand_transform(Vector3i(c[0], c[1], c[2]),
						Vector3i(c[3], c[4], c[5]))
					var hfb := Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1))
					var hrb := hfb * ht.basis * hfb
					var htv := hfb * ht.origin * 1000.0
					var h_bad := []
					for i in 3:
						for j in 3:
							if absf(hrb[j][i] * 4096.0 - float(c[6 + 3 * i + j])) > 20.0:
								h_bad.append("R%d%d %.1f/%d" % [i + 1, j + 1, hrb[j][i] * 4096.0, c[6 + 3 * i + j]])
						if absf(htv[i] - float(c[15 + i])) > 0.5:
							h_bad.append("TR%d %.1f/%d" % [i, htv[i], c[15 + i]])
					got = 1 if h_bad.is_empty() else 0
					if got == 0 and first == "":
						first = "held_matrix angles %s place %s: godot/the game %s" % [str(c.slice(0, 3)), str(c.slice(3, 6)),
							str(h_bad)]
				"message_tick":
					# messages.gd tick over the row's state, then its state, ring and
					# sprites against the game's after its own
					KFMessages.state = c[0]
					KFMessages.take = c[1]
					KFMessages.hold = c[2]
					KFMessages.bright = c[3]
					for k in 8:
						KFMessages.ring[k] = c[4 + k]
						KFMessages.amounts[k] = c[12 + k]
					for i in 6:
						KFMessages.on[i] = c[20 + 3 * i]
						KFMessages.uv[i] = Vector2i(c[21 + 3 * i], c[22 + 3 * i])
					KFMessages.tick()
					var mt := [KFMessages.state, KFMessages.take, KFMessages.hold, KFMessages.bright]
					for k in 8:
						mt.append(KFMessages.ring[k])
					for i in 6:
						mt.append_array([KFMessages.on[i] & 0xFF, (KFMessages.uv[i] as Vector2i).x & 0xFF,
							(KFMessages.uv[i] as Vector2i).y & 0xFF])
					got = 1 if str(mt) == str(c.slice(38, 68)) else 0
					if got == 0 and first == "":
						first = "message_tick state %d take %d hold %d bright %d ring %s: godot %s, the game %s" % [c[0], c[1], c[2],
							c[3], str(c.slice(4, 12)), str(mt), str(c.slice(38, 68))]
				"player_look":
					# player.gd turn_step and look_step, the game's after its own
					var pl_gd = load("res://player.gd")
					var tr: Array = pl_gd.turn_step(c[6], c[5], c[4], c[0] != 0, c[1] != 0)
					var lk: Array = pl_gd.look_step(c[7], c[8], c[2] != 0, c[3] != 0)
					var lk_got := [int(tr[0]), int(tr[1]), int(lk[0]), int(lk[1])]
					got = 1 if str(lk_got) == str(c.slice(9, 13)) else 0
					if got == 0 and first == "":
						first = "player_look held %s cap %d rate %d facing %d pitch %d rate %d: godot %s, the game %s" % [
							str(c.slice(0, 4)), c[4], c[5], c[6], c[7], c[8], str(lk_got), str(c.slice(9, 13))]
				"vec_rotate":
					var vr: Array = KFWeapon.vec_rotate(coll, c[0], c[1], c[2], [c[3], c[4], c[5]])
					var vr_got := [int(vr[0]), int(vr[1]), int(vr[2])]
					got = 1 if str(vr_got) == str(c.slice(6, 9)) else 0
					if got == 0 and first == "":
						first = "vec_rotate %s %s: godot %s, the game %s" % [str(c.slice(0, 3)), str(c.slice(3, 6)),
							str(vr_got), str(c.slice(6, 9))]
				"creature_damage":
					var cdm: int = KFWeapon.creature_damage(c[0], c.slice(1, 9), c.slice(9, 17), c[17])
					got = 1 if cdm == c[18] else 0
					if got == 0 and first == "":
						first = "creature_damage stat %d attacks %s defence %s strength %d: godot %d, the game %d" % [c[0],
							str(c.slice(1, 9)), str(c.slice(9, 17)), c[17], cdm, c[18]]
				"creature_knock":
					var kn: Array = KFWeapon.knock(coll, c[0], c[1], Vector3i(c[2], c[3], c[4]), Vector3i(c[5], c[6], c[7]), c[8])
					var kn_got := [0 if kn.is_empty() else 1] + ([0, 0, 0] if kn.is_empty() else [int(kn[0]), int(kn[1]), int(kn[2])])
					got = 1 if str(kn_got) == str(c.slice(9, 13)) else 0
					if got == 0 and first == "":
						first = "creature_knock damage %d weight %d point %s place %s height %d: godot %s, the game %s" % [c[0], c[1],
							str(c.slice(2, 5)), str(c.slice(5, 8)), c[8], str(kn_got), str(c.slice(9, 13))]
				"fall_damage":
					got = load("res://player.gd").fall_damage(c[0])
					want = c[1]
				"camera_pose":
					# KFGame.camera_pose's eye; the angles are view_angles', which the
					# routine copies as they are
					var cpe := KFGame.camera_pose(c[0], c[1], c[2], c[3], c[4])
					got = 1 if [cpe.x, cpe.y, cpe.z] == [c[8], c[9], c[10]] and c.slice(5, 8) == c.slice(11, 14) else 0
					if got == 0 and first == "":
						first = "camera_pose %s bob %d crouch %d: godot %s, the game %s" % [str(c.slice(0, 3)), c[3], c[4],
							str(cpe), str(c.slice(8, 11))]
				"actor_clocks":
					# ai.gd clock, clock_loop and clock_passed on a creature's two fields
					var ca := {"clock": c[1], "step": 0}
					var c_got := []
					match int(c[0]):
						0:
							KFCreatureAI.clock(ca, c[2])
							c_got = [int(ca["clock"]) & 0xFFFF, int(ca["step"]) & 0xFFFF]
						1:
							KFCreatureAI.clock_loop(ca, c[2])
							c_got = [int(ca["clock"]) & 0xFFFF, int(ca["step"]) & 0xFFFF]
						_:
							ca["step"] = c[2]
							c_got = [1 if KFCreatureAI.clock_passed(ca, c[3]) else 0, 0]
					got = 1 if c_got == c.slice(4, 6) else 0
					if got == 0 and first == "":
						first = "actor_clocks %s: godot %s, the game %s" % [str(c.slice(0, 4)), str(c_got), str(c.slice(4, 6))]
				"blow_probe":
					var bp: Array = KFWeapon.probe(coll, c[0], c[1], c[2])
					var bp_got := [int(bp[0]), int(bp[1]), int(bp[2])]
					got = 1 if bp_got == c.slice(3, 6) else 0
					if got == 0 and first == "":
						first = "blow_probe pitch %d facing %d reach %d: godot %s, the game %s" % [c[0], c[1], c[2],
							str(bp_got), str(c.slice(3, 6))]
				"give_point":
					var gp: Vector3i = load("res://loot.gd").eye_point(coll, Vector3i(c[7], c[8], c[9]), c[3], c[4],
						[c[0], c[1] + c[5], c[2] + c[6]], c[5])
					got = 1 if [gp.x, gp.y, gp.z] == c.slice(10, 13) else 0
					if got == 0 and first == "":
						first = "give_point %s pitch %d facing %d dy %d dz %d at %s: godot %s, the game %s" % [str(c.slice(0, 3)),
							c[3], c[4], c[5], c[6], str(c.slice(7, 10)), str(gp), str(c.slice(10, 13))]
				"key_test":
					# loot.gd key_test on a lock's record
					var kr := {"op": c[0], "state": c[1], "lock": c[2], "tail": [c[2]]}
					var ka: int = load("res://loot.gd").key_test(kr, "lock", c[3])
					got = 1 if [ka, int(kr["lock"])] == c.slice(4, 6) else 0
					if got == 0 and first == "":
						first = "key_test op 0x%x state %d lock %d key %d: godot %s, the game %s" % [c[0], c[1], c[2], c[3],
							str([ka, int(kr["lock"])]), str(c.slice(4, 6))]
				"map_tables":
					# map.gd leave, clear and level_in's zeroing over the case's
					# tables, the port's put back after
					var mt_keep := [KFMap.seen.duplicate(), KFMap.walked.duplicate(), KFMap.rects.duplicate(), KFMap.level]
					KFMap.seen = PackedByteArray(c.slice(2, 642))
					KFMap.walked = PackedByteArray(c.slice(642, 1442))
					KFMap.rects = PackedByteArray(c.slice(1442, 2082))
					KFMap.level = c[1]
					match int(c[0]):
						0:
							KFMap.leave()
						1:
							KFMap.clear()
						_:
							KFMap.level_in(c[1])       # its rectangles are the disc's, not compared
					var mt_got := Array(KFMap.seen) + Array(KFMap.walked)
					KFMap.seen = mt_keep[0]
					KFMap.walked = mt_keep[1]
					KFMap.rects = mt_keep[2]
					KFMap.level = mt_keep[3]
					var mt_want: Array = c.slice(2082, 2082 + 1440)
					got = 1 if mt_got == mt_want else 0
					if got == 0 and first == "":
						var mt_at := 0
						while mt_at < 1440 and int(mt_got[mt_at]) == int(mt_want[mt_at]):
							mt_at += 1
						first = "map_tables %d, level %d: first byte apart %d, godot %d, the game %d" % [c[0], c[1], mt_at,
							int(mt_got[mt_at]), int(mt_want[mt_at])]
				"object_trigger", "level_load", "way_in":
					# levelload.gd over the case's machine: the row after, and
					# every call in order by the name the case has it under
					var ll := KFLevelLoad.new()
					var ll_n: int = ll.row().size()
					var ll_at := ll_n
					var ll_ok := true
					if name == "object_trigger":
						ll.set_row(c.slice(8, 8 + ll_n))
						ll.trigger(c.slice(0, 5), c.slice(5, 8))
						ll_at = 8 + 2 * ll_n
						ll_ok = ll.row() == c.slice(8 + ll_n, ll_at)
					elif name == "way_in":
						ll.set_row(c.slice(7, 7 + ll_n))
						if int(c[0]) == 1:
							ll.anew(c.slice(1, 6), int(c[6]))
						else:
							ll.enter()
						ll_at = 7 + 2 * ll_n
						ll_ok = ll.row() == c.slice(7 + ll_n, ll_at)
					else:
						ll.set_row(c.slice(0, ll_n))
						ll_at += 1
						for i in int(c[ll_n]):
							if int(c[ll_at]):
								ll.arrive()
							ll.step()
							ll_ok = ll_ok and ll.row() == c.slice(ll_at + 1, ll_at + 1 + ll_n)
							ll_at += 1 + ll_n
					var ll_want := []
					var ll_p := ll_at + 1
					for i in int(c[ll_at]):
						ll_want.append([LEVEL_CALLS[int(c[ll_p])]] + c.slice(ll_p + 2, ll_p + 2 + int(c[ll_p + 1])))
						ll_p += 2 + int(c[ll_p + 1])
					# object_trigger's flag is noted last: the case's machine finds it after
					var ll_got: Array = ll.calls
					got = 1 if ll_ok and str(ll_got) == str(ll_want) else 0
					if got == 0 and first == "":
						first = "%s %s: godot %s %s, the game %s" % [name, str(c.slice(0, 8 + ll_n)), str(ll.row()), str(ll_got), str(c.slice(8 + ll_n)) if name == "object_trigger" else str(ll_want)]
				"main_volume":
					var mv := KFLibSnd.main_volume(int(c[0]), int(c[1]))
					got = 1 if str(mv) == str([[0x180, int(c[2])], [0x182, int(c[3])]]) else 0
				"music_start":
					# audio.gd music_plan, the number SsSeqOpen answers laid where
					# the calls after it take it
					var ms := KFAudio.music_plan(int(c[0]) == 1, int(c[1]), int(c[2]) != 0, KFLibSnd.s16(int(c[3])),
						int(c[4]), KFLibSnd.s16(int(c[5])))
					var ms_play := int(c[4])
					var ms_seq := KFLibSnd.s16(int(c[5]))
					var ms_got := []
					for x in ms:
						if str(x[0]) == "playing":
							ms_play = int(x[1])
							continue
						if str(x[0]) == "open":
							ms_seq = int(c[6])
						var ms_a: Array = [0, int(x[1])] if str(x[0]) == "open" \
							else x.slice(1).map(func(v): return ms_seq if v == null else int(v))
						ms_got += [["open", "set_vol", "play", "volume", "stop", "close"].find(str(x[0])) + 1] \
							+ ms_a + [0, 0, 0].slice(ms_a.size())
					got = 1 if ms_got == c.slice(10, 10 + 4 * int(c[9])) and ms_play == int(c[7]) \
						and ms_seq == KFLibSnd.s16(int(c[8])) else 0
				"scene_walk":
					# player.gd scene_walk over the case's record and state
					var sw_rec := PackedByteArray(c.slice(1, 53))
					var sw := {"walk": int(c[53]), "pos": c.slice(54, 57), "saved": c.slice(57, 60),
						"angles": c.slice(60, 63), "tilt": c.slice(63, 66), "on": int(c[66]), "playing": int(c[67]),
						"seq": KFLibSnd.s16(int(c[68]))}
					var sw_calls: Array = (load("res://player.gd") as GDScript).scene_walk(sw, sw_rec, int(c[0]) == 1)
					var sw_flat := []
					for x in sw_calls:
						sw_flat += [["volume", "cue_sound", "replay", "player_in_scene", "player_state_reset", "fade_frames"].find(str(x[0]))]
						# player_in_scene's argument is the scene, 5 in every case
						var sw_a: Array = [5] if str(x[0]) == "player_in_scene" else x.slice(1)
						sw_flat += sw_a + [0, 0, 0, 0].slice(sw_a.size())
					var sw_half := func(q: Array) -> Array: return q.map(func(v): return int(v) & 0xFFFF)
					var sw_got: Array = [sw["walk"]] + sw["pos"] + sw_half.call(sw["angles"]) + sw_half.call(sw["tilt"]) + [sw_calls.size()] + sw_flat
					got = 1 if str(sw_got) == str(c.slice(69, c.size() - 1)) else 0
					if got == 0 and first == "":
						first = "scene_walk %s: godot %s, the game %s" % [str(c.slice(0, 69)), str(sw_got), str(c.slice(69))]
				"creature_others":
					# ai.gd _query through an actors.gd of its own: the slots strewn,
					# the marks worked out where they are asked
					var co_an = load("res://actors.gd").new()
					co_an.coll = coll
					co_an.actors.resize(200)
					var co_me := {"st": 1, "px": c[0], "py": c[1], "pz": c[2], "radius": c[4], "height": c[5], "eflags": 0, "op": 0}
					co_an.actors[c[3]] = co_me
					var co_n: int = c[10]
					for i in co_n:
						var f: Array = c.slice(11 + 10 * i, 21 + 10 * i)
						co_an.actors[f[0]] = {"slot": f[0], "st": f[1], "op": f[2], "eflags": f[3], "leader": f[4], "h": f[5],
							"px": f[6], "py": f[7], "pz": f[8], "radius": f[9], "height": c[11 + 10 * co_n + i]}
					co_an.ai = KFCreatureAI.new()
					co_an.ai.coll = coll
					co_an.ai.index = c[3]
					co_an.ai.spot_at = Callable(co_an, "_spot_for_ai")
					co_an.ai.marked_at = Callable(co_an, "_marked_for_ai")
					var co_occ := coll.occ
					coll.occ = PackedInt32Array()
					if int(c[6]) == 1:
						coll.occ.resize(KFCollision.W * KFCollision.W)
						coll.occ[(int(c[2]) >> 11) * KFCollision.W + (int(c[0]) >> 11)] = 1
					var co_q: Dictionary = co_an.ai._query(co_me, c[0], c[2], [], Vector3i(c[7], c[8], c[9]))
					var co_o = co_an._spot_for_ai(c[0], c[1], c[2], c[4], c[5]) if int(co_q["mask"]) & 0x10 else null
					coll.occ = co_occ
					var co_at: int = 11 + 11 * co_n
					var co_got := [int(co_q["mask"]) & 0x90, int(co_o["slot"]) if co_o != null else -1]
					got = 1 if co_got == c.slice(co_at, co_at + 2) else 0
					if got == 0 and first == "":
						first = "creature_others %s: godot %s" % [str(c), str(co_got)]
					co_an.free()
				"let_go":
					# ai.gd let_go_query over level 0's collision, an object's mark
					# on the cell where the case has one
					var lg := KFCreatureAI.new()
					lg.coll = coll
					var lg_occ := coll.occ
					coll.occ = PackedInt32Array()
					if int(c[5]) == 1:
						coll.occ.resize(KFCollision.W * KFCollision.W)
						coll.occ[(int(c[2]) >> 11) * KFCollision.W + (int(c[0]) >> 11)] = 1
					var lg_q := lg.let_go_query({"px": c[0], "py": c[1], "pz": c[2], "radius": c[3], "height": c[4]},
						Vector3i(c[6], c[7], c[8]))
					coll.occ = lg_occ
					got = 1 if lg_q == int(c[9]) else 0
					if got == 0 and first == "":
						first = "let_go %s: godot %d" % [str(c), lg_q]
				"drop":
					# loot.gd drop_record over the case's record, the place and the
					# yaw off the draws as ai.gd drops takes them
					var dr_k: int = c[9]
					var dr_keep := KFObjTable.bytes
					if KFObjTable.types.is_empty():
						KFObjTable.load_level(0)
						dr_keep = KFObjTable.bytes
					KFObjTable.bytes = dr_keep.duplicate()
					for i in 0x44:
						KFObjTable.put(dr_k, i, 1, int(c[10 + i]))
					var dr_gold := int(c[0]) == 2
					var dr_at := Vector3i(c[2], int(c[3]) + int(c[5]), c[4])
					if dr_gold:
						var dr_a := (int(c[7]) >> 3) & 0xFFFF
						dr_at.x += (600 * coll.game_sin(dr_a)) >> 12
						dr_at.z += (600 * coll.game_cos(dr_a)) >> 12
					LOOT_GD.drop_record(dr_k, 0x95 if dr_gold else int(c[1]), int(c[1]) if dr_gold else 0, dr_at,
						int(c[8 if dr_gold else 7]) >> 3, int(c[6]))
					var dr_got := Array(KFObjTable.bytes.slice(KFObjTable.STRIDE * dr_k, KFObjTable.STRIDE * dr_k + 0x44))
					KFObjTable.bytes = dr_keep
					got = 1 if str(dr_got) == str(c.slice(0x4E, 0x92)) else 0
					if got == 0 and first == "":
						first = "drop %s: godot %s, the game %s" % [str(c.slice(0, 10)), str(dr_got), str(c.slice(0x4E, 0x92))]
				"actor_spawn":
					# actors.gd _spawn, with no kind to copy: the fields after
					var as_an = load("res://actors.gd").new()
					as_an.actors.resize(200)
					as_an.actors[7] = {"slot": 7, "st": 0, "cat": c[0], "layer": c[1], "yaw": c[2], "flags": c[3], "model": 0,
						"kind": 5, "x": 0, "y": 0, "z": 0, "floor": 0x77, "ry": 0x1234, "pitch": 0x321, "roll": 0x432}
					as_an.rolls = func() -> int: return c[4]
					as_an._spawn(7)
					var as_a: Dictionary = as_an.actors[7]
					got = 1 if [int(as_a["floor"]), int(as_a["st"]), int(as_a["pitch"]) & 0xFFFF, int(as_a["ry"]) & 0xFFFF,
						int(as_a["roll"]) & 0xFFFF] == c.slice(5, 10) else 0
					if got == 0 and first == "":
						first = "actor_spawn %s: godot %s" % [str(c), str(as_a)]
					as_an.free()
				"actor_activate":
					# actors.gd _activate with what it calls stood in for and logged,
					# as the game's was
					if act_an == null:
						var act_gd := GDScript.new()
						act_gd.source_code = ACTIVATE_STAND_IN
						act_gd.reload()
						act_an = act_gd.new()
						act_an.coll = coll
						act_an.actors.resize(200)
					act_an.actors[7] = {"slot": 7, "st": c[0], "cat": c[1], "chance": c[2], "act": c[3], "deact": c[4],
						"px": c[5], "py": c[6], "pz": c[7], "x": c[5], "y": c[6], "z": c[7], "leader": 8, "model": 0, "kind": 5}
					act_an.actors[8] = {"slot": 8, "st": c[11]}
					act_an.spawn_anywhere = int(c[10]) != 0
					act_an.taken = int(c[12]) != 0
					act_an.entry = int(c[13]) != 0
					act_an.draw = c[14]
					act_an.rolled = 0
					act_an.log = []
					act_an._activate(7, c[8], c[9])
					var act_got: Array = [int(act_an.actors[7]["st"]), act_an.rolled, act_an.log.size() / 2] + act_an.log
					got = 1 if str(act_got) == str(c.slice(15, c.size() - 1)) else 0
					if got == 0 and first == "":
						first = "actor_activate %s: godot %s, the game %s" % [str(c.slice(0, 15)), str(act_got), str(c.slice(15))]
				"strong_blow":
					var sb_st := {"count": c[0], "stat": c[1]}
					var sb_got := []
					for x in (load("res://player.gd") as GDScript).strong_blow(sb_st):
						sb_got.append(int(x[1]) if str(x[0]) == "announce" else 0x100)
					got = 1 if [int(sb_st["count"]), int(sb_st["stat"]), sb_got.size()] + sb_got == c.slice(2, c.size() - 1) else 0
					if got == 0 and first == "":
						first = "strong_blow %s: godot %s %s" % [str(c), str(sb_st), str(sb_got)]
				"state_arm":
					# player.gd _frame with what its arms call stood in for
					if arm_pl == null:
						var arm_gd := GDScript.new()
						arm_gd.source_code = STATE_ARM_STAND_IN
						arm_gd.reload()
						arm_pl = arm_gd.new()
						arm_pl.coll = coll
					arm_pl.pstate = c[0]
					var sa := func(i: int) -> int: return KFWeapon.s16(int(c[i]))
					arm_pl.tilt = [sa.call(1), sa.call(2), sa.call(3)]
					arm_pl.tilt_vel = [sa.call(4), sa.call(5), sa.call(6)]
					arm_pl.push = [sa.call(7), sa.call(8), 0]
					arm_pl.bob = sa.call(9)
					arm_pl.scene_tilt = [0, 0, sa.call(10)]
					arm_pl.fwd_speed = sa.call(11)
					arm_pl.stf_speed = sa.call(12)
					arm_pl.dip = sa.call(13)
					arm_pl.hp = c[14]
					arm_pl.death_frames = c[15]
					arm_pl.moved = c[16]
					arm_pl.bob_left = c[17]
					var sa_screen := KFGame.screen.duplicate()
					KFGame.screen = [0xFF, 0, 0, 0]
					arm_pl.log = []
					arm_pl._frame(Vector3.ZERO)
					var sa_got := [arm_pl.pstate, arm_pl.tilt[0], arm_pl.tilt[1], arm_pl.tilt[2], arm_pl.tilt_vel[0],
						arm_pl.tilt_vel[1], arm_pl.tilt_vel[2], arm_pl.push[0], arm_pl.push[1], arm_pl.bob,
						arm_pl.scene_tilt[2], arm_pl.fwd_speed, arm_pl.stf_speed, arm_pl.dip, arm_pl.hp, arm_pl.death_frames].map(
						func(v): return int(v) & 0xFFFF)
					if int(KFGame.screen[0]) == 0x82:
						arm_pl.log.append_array([6, int(KFGame.screen[1])])
					KFGame.screen = sa_screen
					sa_got += [arm_pl.log.size()] + arm_pl.log
					got = 1 if str(sa_got) == str(c.slice(18, c.size() - 1)) else 0
					if got == 0 and first == "":
						first = "state_arm %s: godot %s, the game %s" % [str(c.slice(0, 18)), str(sa_got), str(c.slice(18))]
				"tick_driver":
					# actors.gd _pass with the waking, the choosing and the tick
					# stood in for, a death through its own _kill
					if drv_an == null:
						var drv_ai := GDScript.new()
						drv_ai.source_code = DRIVER_AI
						drv_ai.reload()
						var drv_gd := GDScript.new()
						drv_gd.source_code = DRIVER_STAND_IN
						drv_gd.reload()
						var drv_pl := GDScript.new()
						drv_pl.source_code = DRIVER_PLAYER
						drv_pl.reload()
						drv_an = drv_gd.new()
						drv_an.coll = coll
						drv_an.ai = drv_ai.new()
						drv_an.ai.coll = coll
						drv_an.player = drv_pl.new()
						drv_an.kinds = {5: {}}
						drv_an.death_hook = func(_k: int) -> void: pass
						drv_an.actors.resize(200)
					drv_an.actors.fill(null)
					var dv_log := []
					drv_an.log = dv_log
					drv_an.ai.log = dv_log
					drv_an.frame = c[0]
					drv_an.spawn_anywhere = int(c[1]) != 0
					drv_an.player.worn[5] = c[2]
					drv_an.player.worn[6] = c[3]
					drv_an.player.mp = c[4]
					for i in 16:
						var f: Array = c.slice(5 + 7 * i, 12 + 7 * i)
						drv_an.actors[f[0]] = {"slot": f[0], "cat": f[1], "st": f[2], "floor": f[3], "model": f[4], "wakes": f[5],
							"dies": f[6], "kind": 5, "phase": 0, "eflags": 0, "x": 0, "y": 0, "z": 0, "px": 0, "py": 0, "pz": 0}
					drv_an._pass(0, 0)
					var dv_got: Array = [dv_log.size()] + dv_log
					for i in 16:
						var o: Dictionary = drv_an.actors[c[5 + 7 * i]]
						dv_got += [int(o["cat"]), int(o["st"]), int(o["floor"])]
					got = 1 if str(dv_got) == str(c.slice(117, c.size() - 1)) and drv_an.frame == int(c[0]) + 1 else 0
					if got == 0 and first == "":
						first = "tick_driver %s: godot %s, the game %s" % [str(c.slice(0, 117)), str(dv_got), str(c.slice(117))]
				"game_start":
					if int(c[0]) == 0:
						# messages.gd reset over the ring, its places and its state,
						# put back after
						var gs_keep := [KFMessages.ring.duplicate(), KFMessages.take, KFMessages.put, KFMessages.state,
							KFMessages.on.duplicate()]
						KFMessages.ring = PackedInt32Array(c.slice(1, 9))
						KFMessages.take = c[9]
						KFMessages.put = c[10]
						KFMessages.state = c[11]
						KFMessages.reset()
						got = 1 if Array(KFMessages.ring) + [KFMessages.take, KFMessages.put, KFMessages.state] == c.slice(12, 23) else 0
						KFMessages.ring = gs_keep[0]
						KFMessages.take = gs_keep[1]
						KFMessages.put = gs_keep[2]
						KFMessages.state = gs_keep[3]
						KFMessages.on = gs_keep[4]
					else:
						# the light table loaded anew over one a level changed, and
						# the disc's 300 type rows
						KFLightTable.load_source()
						KFLightTable.source[0x7B * 8] = (int(KFLightTable.source[0x7B * 8]) + 1) & 0xFF
						KFLightTable.fresh()
						KFObjTable.load_level(0)
						got = 1 if str(Array(KFLightTable.source.slice(0, 2304))) == str(c.slice(1, 2305)) \
							and str(Array(KFObjTable.types.slice(0, 7200))) == str(c.slice(2305, 9505)) else 0
					if got == 0 and first == "":
						first = "game_start %d: %s" % [int(c[0]), str(c.slice(0, 40))]
				"opening_music":
					# cutscene.gd _music's calls; $s1 is whether there is a scene at all
					var om: Array = KFMenu.pause_music(int(c[2]), int(c[3]), int(c[4]), int(c[0]) == 1) if int(c[1]) == 1 else []
					var om_w: int = 0 if om.is_empty() else (1 if str(om[0][0]) == "cue_sound" else 2)
					got = 1 if om_w == int(c[5]) and (om_w == 0 or KFLibSnd.s16(int(om[0][1])) == int(c[6])) else 0
				"scene_state":
					# scenes.gd reset over the three it sets, put back after; and
					# player_state's state 8 over the bytes it might touch
					if int(c[0]) == 0:
						var sc_keep := [KFScenes.number, KFScenes.phase, KFScenes.pending]
						KFScenes.number = c[2]
						KFScenes.phase = c[3]
						KFScenes.pending = c[4]
						KFScenes.reset()
						var sc_got := [KFScenes.number & 0xFF, KFScenes.phase & 0xFFFF, KFScenes.pending & 0xFFFF]
						KFScenes.number = sc_keep[0]
						KFScenes.phase = sc_keep[1]
						KFScenes.pending = sc_keep[2]
						got = 1 if sc_got == c.slice(5, 8) else 0
						if got == 0 and first == "":
							first = "cutscene_reset %s: godot %s, the game %s" % [str(c.slice(2, 5)), str(sc_got), str(c.slice(5, 8))]
					else:
						var sb_at := [KFScenes.PLAYER_STATE, KFScenes.SCENE_ARG, KFScenes.WALK]
						for i in 8:
							sb_at.append(KFScenes.SAVED + i)
						for i in 8:
							sb_at.append(KFScenes.VIEW + i)
						var sb_mem := {}
						for i in sb_at.size():
							sb_mem[sb_at[i]] = c[2 + i]
						var sb_m := {"mem": sb_mem}
						KFScenes.player_state(sb_m, 8, c[1])
						var sb_got := []
						for a in sb_at:
							sb_got.append(KFLevelIn.rd(sb_m, a))
						got = 1 if sb_got == c.slice(2 + sb_at.size(), 2 + 2 * sb_at.size()) else 0
						if got == 0 and first == "":
							first = "player_in_scene %d: godot %s, the game %s" % [c[1], str(sb_got),
								str(c.slice(2 + sb_at.size(), 2 + 2 * sb_at.size()))]
				"creature_query":
					# ai.gd _query over level 0's collision, no other creature and the
					# player far off
					var cq := KFCreatureAI.new()
					cq.coll = coll
					var cq_q: Dictionary = cq._query({"py": c[1], "radius": c[3], "height": c[4], "eflags": c[5]}, c[0], c[2],
						[], Vector3i(-0x100000, 0, -0x100000), true)
					var cq_got := [int(cq_q["mask"]), int(cq_q["floor"])]
					got = 1 if cq_got == c.slice(6, 8) else 0
					if got == 0 and first == "":
						first = "creature_query %s: godot %s, the game %s" % [str(c.slice(0, 6)), str(cq_got), str(c.slice(6, 8))]
				"creature_step":
					# ai.gd move_horizontal, its queries its own, with the player and
					# one other creature where the case has them
					var cs := KFCreatureAI.new()
					cs.coll = coll
					var cs_a := {"px": c[0], "py": c[1], "pz": c[2], "radius": c[3], "height": c[4], "eflags": c[5],
						"vst": c[6], "vx": c[8], "vz": c[9], "op": 0}
					var cs_o := [cs_a]
					if int(c[13]) == 1:
						cs_o.append({"px": c[14], "py": c[15], "pz": c[16], "radius": c[17], "height": c[18], "op": 0})
					var cs_occ := coll.occ
					coll.occ = PackedInt32Array()
					var cs_m := cs.move_horizontal(cs_a, c[7], cs_o, Vector3i(c[10], c[11], c[12]))
					coll.occ = cs_occ
					var cs_got := [cs_m, int(cs_a["px"]), int(cs_a["pz"]), int(cs_a["vx"]), int(cs_a["vz"])]
					got = 1 if cs_got == c.slice(19, 24) else 0
					if got == 0 and first == "":
						first = "creature_step %s: godot %s, the game %s" % [str(c.slice(0, 19)), str(cs_got), str(c.slice(19, 24))]
				"world_query":
					# effects.gd collide_query, the player and the creatures the row's
					if query_fx == null:
						query_fx = _query_world()
					if move_level != c[0] or move_pl == null:
						move_level = c[0]
						if move_pl == null:
							move_pl = _move_player()
						move_pl.coll = _move_coll(coll, doc["move_levels"][c[0]])
						obj_level = -1
					var wq = query_fx.get_node("Effects")
					wq.coll = move_pl.coll
					KFObjTable.bytes = move_pl.coll.get_meta("table")
					KFObjTable.types = move_pl.coll.get_meta("types")
					wq.player.gx = c[7]
					wq.player.gy = c[8]
					wq.player.gz = c[9]
					var wa = query_fx.get_node("Actors")
					wa.coll = move_pl.coll
					for i in 3:
						wa.actors[i] = null
						if i < int(c[10]):
							var f: Array = c.slice(11 + 7 * i, 18 + 7 * i)
							wa.actors[i] = {"st": 1, "px": f[0], "py": f[1], "pz": f[2], "radius": f[3],
								"height": f[4], "eflags": f[5], "op": f[6], "leader": 0xFFFF, "kind": 0, "model": 0}
					var wi: int = 11 + 7 * int(c[10])
					var wm: int = wq.collide_query(c[1], c[2], c[3], c[4], c[5], c[6])
					var wg := [wm, wq.collision_surface if c[6] & 1 else 0,
						(1 if wq.layer_offset != 0 else 0) if c[6] & 1 else 0, wq.collide_actor]
					got = 1 if wg == c.slice(wi, wi + 4) else 0
					if got == 0 and first == "":
						first = "world_query %s: godot %s, the game %s" % [str(c.slice(0, wi)), str(wg), str(c.slice(wi, wi + 4))]
				"tile_answer":
					# collision.gd query over one cell given the row's shape
					if move_pl == null:
						move_pl = _move_player()
					if move_level != c[0]:
						move_level = c[0]
						move_pl.coll = _move_coll(coll, doc["move_levels"][c[0]])
						obj_level = -1
					var tc: KFCollision = move_pl.coll
					var ti := (40 * KFCollision.W + 40) * 6
					var t_was := tc.cells.slice(ti, ti + 6)
					var t_put := [255, 0, 0, c[1], c[2], c[3]]
					for i in 6:
						tc.cells[ti + i] = t_put[i]
					var t_r := [tc.radius, tc.body]
					tc.radius = c[7]
					tc.body = c[8]
					var tq := tc.query(c[4], c[5], c[6])
					tc.radius = t_r[0]
					tc.body = t_r[1]
					for i in 6:
						tc.cells[ti + i] = t_was[i]
					var t_got := [tq["mask"], tq["floor"], tq["ceil"], tq["push"], tq["push_angle"], tc.layer_offset]
					got = 1 if t_got == c.slice(9, 15) else 0
					if got == 0 and first == "":
						first = "tile_answer %s: godot %s, the game %s" % [str(c.slice(0, 9)), str(t_got), str(c.slice(9, 15))]
				"player_step", "player_height", "player_push", "player_place":
					# player.gd _horizontal, or _move and _bob, on the level the row
					# names, its objects the table's
					if move_pl == null:
						move_pl = _move_player()
					if move_level != c[0]:
						move_level = c[0]
						move_pl.coll = _move_coll(coll, doc["move_levels"][c[0]])
						obj_level = -1
					KFObjTable.bytes = move_pl.coll.get_meta("table")
					KFObjTable.types = move_pl.coll.get_meta("types")
					move_pl.gx = c[1]
					move_pl.gy = c[2]
					move_pl.gz = c[3]
					move_pl.pstate = c[4]
					move_pl.layer = c[5]
					move_pl.creatures = []
					for i in int(c[6]):
						move_pl.creatures.append(c.slice(7 + 6 * i, 13 + 6 * i))
					var mv_i: int = 7 + 6 * int(c[6])
					var mv_got := []
					if name == "player_step":
						move_pl._horizontal(c[mv_i], c[mv_i + 1])
						mv_i += 2
						mv_got = [move_pl.gx, move_pl.gz, move_pl.layer, KFWeapon.s16(move_pl.step.x), KFWeapon.s16(move_pl.step.z)]
					elif name == "player_push":
						move_pl.push = c.slice(mv_i, mv_i + 3)
						move_pl.fell = 0
						move_pl.log = []
						move_pl.eyed = false
						var mv_a: bool = move_pl._push()
						mv_i += 3
						mv_got = [int(mv_a), move_pl.gx, move_pl.gy, move_pl.gz] + move_pl.push + [move_pl.fell, move_pl.log.size() / 2]
					elif name == "player_place":
						move_pl.vstate = c[mv_i]
						move_pl.vvel = c[mv_i + 1]
						move_pl.clock = c[mv_i + 2]
						move_pl.eyed = false
						move_pl.place_on_terrain()
						mv_i += 3
						mv_got = [move_pl.gx, move_pl.gy, move_pl.gz, move_pl.vstate, move_pl.vvel, move_pl.pstate, move_pl.clock]
					else:
						move_pl.vstate = c[mv_i]
						move_pl.vvel = c[mv_i + 1]
						move_pl.crouch = c[mv_i + 2]
						move_pl.dip = c[mv_i + 3]
						move_pl.bob = c[mv_i + 4]
						move_pl.bob_phase = c[mv_i + 5]
						move_pl.speed_mag = c[mv_i + 6]
						var mv_display := KFGame.display.duplicate()
						KFGame.display[3] = c[mv_i + 7]
						move_pl.log = []
						move_pl._move(0, 0)
						move_pl._bob(c[mv_i + 6])
						KFGame.display = mv_display
						mv_i += 8
						mv_got = [move_pl.gy, move_pl.step.y, move_pl.vstate, move_pl.vvel, move_pl.crouch, move_pl.dip,
							move_pl.bob, move_pl.bob_phase, move_pl.log.size() / 2] + move_pl.log
					got = 1 if str(mv_got) == str(c.slice(mv_i, c.size() - 1)) else 0
					if got == 0 and first == "":
						first = "%s %s: godot %s, the game %s" % [name, str(c.slice(0, mv_i)), str(mv_got), str(c.slice(mv_i))]
				"creature_point":
					# actors.gd vertex_offset over the level's models, or effects.gd's
					# mark of a creature
					if KFAnim.models.is_empty():
						KFAnim.load_from("res://anim00.json")
					if spot_an == null:
						spot_an = load("res://actors.gd").new()
						spot_an.coll = coll
					var cpt := {"model": c[1], "anim": c[2], "clock": c[3], "scale3": c.slice(5, 8), "pitch": c[8], "ry": c[9],
						"roll": c[10], "radius": c[11], "height": c[12], "kind": -1, "px": c[14], "py": c[15], "pz": c[16]}
					var cpt_got: Array = spot_an.vertex_offset(cpt, c[4])
					if int(c[0]) == 1:
						cpt_got = [c[14], c[15], c[16]] if int(c[13]) == 0 else EFFECTS_GD.mark_at(coll, c[13], cpt, c.slice(17, 20))
					got = 1 if str(cpt_got.map(func(v): return int(v))) == str(c.slice(20, 23)) else 0
					if got == 0 and first == "":
						first = "creature_point %s: godot %s, the game %s" % [str(c.slice(0, 20)), str(cpt_got), str(c.slice(20, 23))]
				"actor_blow":
					# actors.gd _blow onto a player.gd whose _hit is logged
					if spot_an == null:
						spot_an = load("res://actors.gd").new()
						spot_an.coll = coll
					if move_pl == null:
						move_pl = _move_player()
					move_pl.gx = c[4]
					move_pl.gy = c[5]
					move_pl.gz = c[6]
					move_pl.struck = []
					spot_an.player = move_pl
					spot_an._blow({"px": c[0], "py": c[1], "pz": c[2], "ry": c[3]}, c.slice(7, 15))
					spot_an.player = null
					var ab_got: Array = [1 if not move_pl.struck.is_empty() else 0] + move_pl.struck
					got = 1 if str(ab_got) == str(c.slice(15, c.size() - 1)) else 0
					if got == 0 and first == "":
						first = "actor_blow %s: godot %s, the game %s" % [str(c.slice(0, 15)), str(ab_got), str(c.slice(15))]
				"blow_struck":
					# actors.gd struck, the step KFWeapon.probe's
					var bs = load("res://actors.gd").new()
					bs.coll = coll
					for i in 200:
						bs.actors.append(null)
					for i in int(c[7]):
						var f: Array = c.slice(8 + 13 * i, 21 + 13 * i)
						bs.kinds[i] = {"arc_face": f[11], "arc_back": f[12]}
						bs.actors[f[0]] = {"st": f[1], "op": f[2], "eflags": f[3], "h": f[4], "px": f[5], "py": f[6],
							"pz": f[7], "radius": f[8], "height": f[9], "ry": f[10], "kind": i, "model": 0x30, "leader": 0xFFFF}
					var bs_k: int = bs.struck(Vector3i(c[0], c[1], c[2]), KFWeapon.probe(coll, c[3], c[4], c[6]), c[5])
					bs.free()
					var bs_at: int = 8 + 13 * int(c[7])
					got = 1 if bs_k == c[bs_at] else 0
					if got == 0 and first == "":
						first = "blow_struck %s: godot %d, the game %d" % [str(c.slice(0, bs_at)), bs_k, c[bs_at]]
				"creature_probe":
					# ai.gd _floor_at over level 0's collision for a creature of the
					# case's size and flags
					var cp := KFCreatureAI.new()
					cp.coll = coll
					got = cp._floor_at({"py": c[1], "radius": c[3], "height": c[4], "eflags": c[5]}, c[0], c[2])
					want = c[6]
					if got != want and first == "":
						first = "creature_probe %s: godot %d, the game %d" % [str(c.slice(0, 6)), got, want]
				"creature_surface":
					# ai.gd v_surface over level 0's collision for a creature whose
					# flags carry the two bits
					var cv := KFCreatureAI.new()
					cv.coll = coll
					var cv_got: Array = cv.v_surface({"px": c[0], "py": c[1], "pz": c[2], "radius": c[3], "height": c[4],
						"eflags": c[5]})
					got = 1 if [int(cv_got[0]), int(cv_got[1]), int(cv_got[2])] == c.slice(6, 9) else 0
					if got == 0 and first == "":
						first = "creature_surface %s: godot %s, the game %s" % [str(c.slice(0, 6)), str(cv_got), str(c.slice(6, 9))]
				"collide_surface":
					# collision.gd surface_of over level 0's collision, which the
					# snapshot's is
					var cs: Array = coll.surface_of(c[0], c[1], c[2], c[3], c[4])
					got = 1 if [int(cs[0]), int(cs[1])] == c.slice(5, 7) else 0
					if got == 0 and first == "":
						first = "collide_surface %s: godot %s, the game %s" % [str(c.slice(0, 5)), str(cs), str(c.slice(5, 7))]
				"volley":
					# ai.gd volley over a record of the case's list; its plain entries
					# [e, word], its 0x8002 and 0x8004 [e, a, b, c, word]
					var vl_n := int(c[1])
					var vl_raw := []
					vl_raw.resize(0x1A)
					vl_raw.fill(0)
					for i in vl_n:
						var vl_h := int(c[2 + i])
						vl_raw.append(vl_h & 0xFF)
						vl_raw.append(vl_h >> 8)
					var vl_a := {"n72": c[0]}
					var vl_fired: Array = KFCreatureAI.volley(vl_raw, vl_a)
					var vl_got := [vl_fired.size()]
					for f in vl_fired:
						if (f as Array).size() == 2:
							vl_got += [int(f[0]), 0, 0, 0, int(f[1])]
						else:
							vl_got += [-1 if int(f[0]) == 0x8002 else -2, int(f[1]), int(f[2]), int(f[3]), int(f[4])]
					vl_got.append(int(vl_a["n72"]) & 0xFFFF)
					var vl_want: Array = c.slice(2 + vl_n, c.size() - 1)
					got = 1 if vl_got == vl_want else 0
					if got == 0 and first == "":
						first = "volley from %d over %s: godot %s, the game %s" % [c[0], str(c.slice(2, 2 + vl_n)), str(vl_got), str(vl_want)]
				"actor_tint":
					# ai.gd _untint and _fade_out on a creature's light bytes
					var ti := {"b13": c[3], "b14": c[4], "fade": c[5], "eflags": c[2]}
					match int(c[0]):
						0:
							KFCreatureAI._untint(ti, {"model_byte": c[1]})
						1:
							KFCreatureAI._fade_out(ti, true)
						_:
							KFCreatureAI._fade_out(ti, false)
					var ti_got := [int(ti["b13"]) & 0xFF, int(ti["b14"]) & 0xFF, int(ti["fade"]) & 0xFFFF]
					got = 1 if ti_got == c.slice(6, 9) else 0
					if got == 0 and first == "":
						first = "actor_tint %s: godot %s, the game %s" % [str(c.slice(0, 6)), str(ti_got), str(c.slice(6, 9))]
				"actor_wake":
					# ai.gd wake, without the entrance, over a creature whose kind's
					# flags actor_copy_kind has put in +0x28 first, as the game's does
					var wk_names := ["anim", "clock", "vst", "op", "phase", "rec", "vx", "vy", "vz", "turn",
						"b14", "fade", "b13", "radius", "height", "prev", "step", "aim", "sub", "n72"]
					var wk := {"eflags": c[3]}
					for i in wk_names.size():
						wk[wk_names[i]] = c[4 + 2 * i]
					wk["rec"] = null if c[4 + 2 * 5] == 0 else [0x12]
					KFCreatureAI.wake(wk, {"model_byte": c[0], "radius": c[1], "height": c[2], "behaviours": []}, false)
					var wk_got := []
					var wk_want := []
					for i in wk_names.size():
						var wv = wk[wk_names[i]]
						if wk_names[i] == "rec":
							wv = 0 if wv == null else c[4 + 2 * 5]
						wk_got.append(int(wv) & (0xFF if i in [0, 2, 3, 4, 10, 12, 15] else (0xFFFFFFFF if i == 5 else 0xFFFF)))
						wk_want.append(c[5 + 2 * i])
					got = 1 if wk_got == wk_want else 0
					if got == 0 and first == "":
						var wk_diff := []
						for i in wk_names.size():
							if wk_got[i] != wk_want[i]:
								wk_diff.append("%s godot %d the game %d" % [wk_names[i], wk_got[i], wk_want[i]])
						first = "actor_wake %s: %s" % [str(c.slice(0, 4)), ", ".join(wk_diff)]
				"announce":
					# messages.gd announce over the ring, its put index and the
					# amounts, put back after
					var an_keep := [KFMessages.ring.duplicate(), KFMessages.amounts.duplicate(), KFMessages.put]
					KFMessages.ring = PackedInt32Array(c.slice(3, 11))
					KFMessages.amounts = PackedInt32Array(c.slice(11, 19))
					KFMessages.put = c[2]
					KFMessages.announce(c[0], c[1])
					var an_got := [KFMessages.put] + Array(KFMessages.ring) + Array(KFMessages.amounts)
					KFMessages.ring = an_keep[0]
					KFMessages.amounts = an_keep[1]
					KFMessages.put = an_keep[2]
					got = 1 if an_got == c.slice(19, 36) else 0
					if got == 0 and first == "":
						first = "announce %d (%d) at %d: godot %s, the game %s" % [c[0], c[1], c[2], str(an_got), str(c.slice(19, 36))]
				"objects_clear":
					# objtable.gd objects_clear over the same pattern, and loot.gd
					# clear_drop_counts over three counters not 0; both put back after
					var oc_keep: PackedByteArray = KFObjTable.bytes.duplicate()
					var oc_counters: Dictionary = (LOOT_GD.counters as Dictionary).duplicate()
					var oc := PackedByteArray()
					oc.resize(KFObjTable.SIZE)
					for i in KFObjTable.SIZE:
						oc[i] = (i * int(c[0]) + int(c[1])) & 0xFF
					KFObjTable.bytes = oc.duplicate()
					KFObjTable.objects_clear()
					var oc_diff := []
					for i in KFObjTable.SIZE:
						if KFObjTable.bytes[i] != oc[i]:
							oc_diff += [i, int(KFObjTable.bytes[i])]
					LOOT_GD.counters = {0x15E: 0x1234, 0x168: 0x5678, 0x172: 0x9ABC}
					LOOT_GD.clear_drop_counts()
					var oc_now: Dictionary = LOOT_GD.counters
					var oc_got := [oc_diff.size() / 2] + oc_diff + [int(oc_now[0x15E]), int(oc_now[0x168]), int(oc_now[0x172])]
					KFObjTable.bytes = oc_keep
					LOOT_GD.counters = oc_counters
					var oc_want: Array = c.slice(2, c.size() - 1)
					got = 1 if oc_got == oc_want else 0
					if got == 0 and first == "":
						first = "objects_clear pattern %d, %d: godot %d bytes changed, the game %d" % [c[0], c[1], oc_diff.size() / 2, c[2]]
				"free_slot":
					# levelin.gd's and useitem.gd's free_slot over the same slots, the
					# one as the records' bytes, the other as the world's objects
					var fs_n := int(c[1])
					var fs_mem := {}
					var fs_objs := []
					fs_objs.resize(396)
					for i in fs_n:
						var fs_k := int(c[0]) + i
						var fs_t := int(c[3 + i])
						var fs_h := int(c[3 + fs_n + i])
						fs_mem[KFLevelIn.O(fs_k, 6)] = fs_t & 0xFF
						fs_mem[KFLevelIn.O(fs_k, 7)] = fs_t >> 8
						fs_mem[KFLevelIn.O(fs_k, 0x3C)] = fs_h & 0xFF
						fs_mem[KFLevelIn.O(fs_k, 0x3D)] = fs_h >> 8
						fs_objs[fs_k] = {"type": fs_t, "h3c": fs_h}
					var fs_a := KFLevelIn.free_slot({"mem": fs_mem}, c[0], fs_n, c[2])
					var fs_b := KFUseItem.free_slot({"objects": fs_objs}, c[0], fs_n, c[2])
					var fs_want := int(c[3 + 2 * fs_n])
					var fs_c := fs_want
					if fs_n == 10:
						# loot.gd's, over its rows of the object table's slots, put back after
						var fs_keep: PackedByteArray = KFObjTable.bytes.duplicate()
						if KFObjTable.bytes.size() != KFObjTable.SIZE:
							KFObjTable.bytes.resize(KFObjTable.SIZE)
						var fs_lo = LOOT_GD.new()
						var fs_rows := {}
						for i in fs_n:
							var fs_k := int(c[0]) + i
							KFObjTable.put(fs_k, 6, 2, int(c[3 + i]))
							KFObjTable.put(fs_k, 0x3C, 2, int(c[3 + fs_n + i]))
							fs_rows[fs_k] = KFObjRec.wrap(fs_k, {})
						fs_lo.rows = fs_rows
						fs_c = fs_lo.free_slot(c[0], c[2])
						fs_lo.free()
						KFObjTable.bytes = fs_keep
					got = 1 if fs_a == fs_want and fs_b == fs_want and fs_c == fs_want else 0
					if got == 0 and first == "":
						first = "free_slot from %d, %d of them, counter %d: levelin.gd %d, useitem.gd %d, loot.gd %d, the game %d" % [
							c[0], fs_n, c[2], fs_a, fs_b, fs_c, fs_want]
				"actor_move_3d":
					# ai.gd move_3d, StubAI's fly_query answering the four in turn
					var m3 := StubAI.new()
					m3.coll = coll
					m3.fly = c.slice(6, 10)
					var m3a := {"px": c[0], "py": c[1], "pz": c[2], "vx": KFCreatureAI.s16(c[3]),
						"vy": KFCreatureAI.s16(c[4]), "vz": KFCreatureAI.s16(c[5])}
					var m3_ans := m3.move_3d(m3a, [], Vector3i.ZERO)
					var m3_where := []
					for q in m3.asked_q.slice(0, 4):
						m3_where += [int(q[0]), int(q[1]), int(q[2])]
					while m3_where.size() < 12:
						m3_where.append(0)
					var m3_got := [int(m3a["px"]), int(m3a["py"]), int(m3a["pz"]), int(m3a["vx"]) & 0xFFFF,
						int(m3a["vy"]) & 0xFFFF, int(m3a["vz"]) & 0xFFFF, m3.asked_q.size()] + m3_where + [m3_ans]
					got = 1 if m3_got == c.slice(10, 30) else 0
					if got == 0 and first == "":
						first = "actor_move_3d %s: godot %s, the game %s" % [str(c.slice(0, 10)), str(m3_got), str(c.slice(10, 30))]
				"flier_moves":
					# ai.gd walk_home, fly_move and fly_to, StubAI's move_horizontal and
					# fly_query answering as the game's two were made to
					var fm := StubAI.new()
					fm.coll = coll
					fm.answers = [c[11]]
					fm.fly = [c[12]]
					var fa := {"px": c[1], "py": c[2], "pz": c[3], "vst": c[4], "vx": KFCreatureAI.s16(c[5]),
						"vy": KFCreatureAI.s16(c[6]), "vz": KFCreatureAI.s16(c[7]), "pitch": KFCreatureAI.s16(c[8]),
						"ry": KFCreatureAI.s16(c[9]), "turn": KFCreatureAI.s16(c[10])}
					var fm_ans := 0
					match int(c[0]):
						0:
							fm_ans = fm.walk_home(fa, c[13], c[14], c[15], c[16], c[17], c[18], c[19], c[20], [], Vector3i.ZERO)
						1:
							fm_ans = fm.fly_move(fa, c[13], c[14], c[15], [], Vector3i.ZERO)
						_:
							fm_ans = fm.fly_to(fa, [c[13], c[14]], c[15], c[16], c[17], c[18], c[19], [], Vector3i.ZERO)
					var fq: Array = fm.asked_q[0] if fm.asked_q.size() > 0 else [0, 0, 0]
					var fm_got := [int(fa["px"]), int(fa["py"]), int(fa["pz"]), int(fa["vx"]) & 0xFFFF,
						int(fa["vy"]) & 0xFFFF, int(fa["vz"]) & 0xFFFF, int(fa["pitch"]) & 0xFFFF, int(fa["ry"]) & 0xFFFF,
						int(fa["turn"]) & 0xFFFF, fm.steps.size(), int(fm.steps[0][0]) if fm.steps.size() > 0 else -1,
						fm.asked_q.size(), int(fq[0]), int(fq[1]), int(fq[2]), fm_ans]
					got = 1 if fm_got == c.slice(21, 37) else 0
					if got == 0 and first == "":
						first = "flier_moves %s: godot %s, the game %s" % [str(c.slice(0, 21)), str(fm_got), str(c.slice(21, 37))]
				"actor_moves":
					# ai.gd brake, drive and walk_to, StubAI's move_horizontal standing
					# in for actor_move_horizontal as the game's was stood in for
					var mv := StubAI.new()
					mv.coll = coll
					mv.answers = [0x55]
					var ma := {"vst": c[1], "vx": KFCreatureAI.s16(c[2]), "vz": KFCreatureAI.s16(c[3]),
						"ry": KFCreatureAI.s16(c[4]), "turn": KFCreatureAI.s16(c[5])}
					var mv_ans := 0
					match int(c[0]):
						0:
							mv_ans = mv.brake(ma, c[6], c[7], [], Vector3i.ZERO)
						1:
							mv_ans = mv.drive(ma, c[6], c[7], c[8], c[9], [], Vector3i.ZERO)
						_:
							mv_ans = mv.walk_to(ma, c[6], c[7], c[8], c[9], c[10], c[11], [], Vector3i.ZERO)
					var mv_got := [int(ma["vx"]) & 0xFFFF, int(ma["vz"]) & 0xFFFF, int(ma["ry"]) & 0xFFFF,
						int(ma["turn"]) & 0xFFFF, mv.steps.size(), int(mv.steps[0][0]) if mv.steps.size() > 0 else -1, mv_ans]
					got = 1 if mv_got == c.slice(12, 19) else 0
					if got == 0 and first == "":
						first = "actor_moves %s: godot %s, the game %s" % [str(c.slice(0, 12)), str(mv_got), str(c.slice(12, 19))]
				"cell_layer":
					# collision.gd _layer over a cell of the port's own layout -- the
					# two layers' heights at +2 and +5 -- and the base query takes
					var cly := KFCollision.new()
					cly.cells = PackedInt32Array([0, 0, c[3], 0, 0, c[4]])
					var cl_lay := cly._layer(0, c[1])
					var cl_got := [5 if cl_lay == 3 else cl_lay, -128 * cly.cells[cl_lay + 2]]
					got = 1 if cl_got == c.slice(5, 7) else 0
					if got == 0 and first == "":
						first = "cell_layer %s: godot %s, the game %s" % [str(c.slice(0, 5)), str(cl_got), str(c.slice(5, 7))]
				"actor_switch_op":
					# ai.gd switch_op over the records before the first empty slot
					var so_beh := []
					for i in c[17]:
						so_beh.append([c[1 + i]])
					var so := {"op": c[19], "phase": c[20], "prev": c[21], "rec": [0x12]}
					KFCreatureAI.new().switch_op(so, {"behaviours": so_beh}, c[18])
					var so_slot := -1 if so["rec"] == null else so_beh.find(so["rec"])
					var so_got := [int(so["op"]), int(so["phase"]), int(so["prev"]), so_slot]
					got = 1 if so_got == c.slice(22, 26) else 0
					if got == 0 and first == "":
						first = "actor_switch_op %s: godot %s, the game %s" % [str(c.slice(0, 22)), str(so_got), str(c.slice(22, 26))]
				"rand_score":
					# ai.gd rand_score with its rand the two numbers the game's had
					var rs_vals := [c[0], c[1]]
					var rs := KFCreatureAI.new()
					rs.rand = func() -> int: return int(rs_vals.pop_front())
					got = rs.rand_score(c[2])
					want = c[3]
				"actor_turn":
					# ai.gd turn on a creature's yaw and rate
					var tn := {"ry": KFCreatureAI.s16(c[0]), "turn": KFCreatureAI.s16(c[1])}
					KFCreatureAI.new().turn(tn, c[2], c[3], c[4])
					var tn_got := [int(tn["ry"]) & 0xFFFF, int(tn["turn"]) & 0xFFFF]
					got = 1 if tn_got == c.slice(5, 7) else 0
					if got == 0 and first == "":
						first = "actor_turn %s: godot %s, the game %s" % [str(c.slice(0, 5)), str(tn_got), str(c.slice(5, 7))]
				"equip_names":
					# menu.gd equip_names over the eleven bytes; where the port has
					# 0xff alone the game writes the name's first byte only
					if KFMenu.data.is_empty():
						KFMenu.load_data()
					var eq_st := {"weapon": c[0], "spell_a": c[1], "spell_b": c[2], "item_b": c[3],
						"worn": c.slice(4, 11)}
					var eq_names: Array = KFMenu.equip_names(eq_st)
					got = 1
					for i in 10:
						var eq_mine := []
						for v in eq_names[i]:
							eq_mine.append(int(v))
						var eq_game: Array = c.slice(11 + 24 * i, 11 + 24 * i + (1 if eq_mine == [0xFF] else 24))
						if eq_mine != eq_game:
							got = 0
							if first == "":
								first = "equip_names %s, line %d: godot %s, the game %s" % [str(c.slice(0, 11)), i,
									str(eq_mine), str(eq_game)]
							break
				"list_place":
					# menu.gd place over a list's five fields
					var lp := {"count": c[0], "rows": c[1], "first": c[2], "sel": c[3], "sel_row": c[4]}
					KFMenu.place(lp, c[5])
					var lp_got := [int(lp["first"]) & 0xFF, int(lp["sel"]) & 0xFF, int(lp["sel_row"]) & 0xFF]
					got = 1 if lp_got == c.slice(6, 9) else 0
					if got == 0 and first == "":
						first = "list_place %s: godot %s, the game %s" % [str(c.slice(0, 6)), str(lp_got), str(c.slice(6, 9))]
				"world_shift":
					# crossing.gd shifted, the crossing's shift its three bytes as
					# signed, none for 0x7f in the first
					var ws_b := [(int(c[3]) ^ 0x80) - 0x80, (int(c[4]) ^ 0x80) - 0x80, (int(c[5]) ^ 0x80) - 0x80]
					var ws := KFCrossing.shifted(Vector3i(c[0], c[1], c[2]), null if c[3] == 0x7F else ws_b)
					got = 1 if [ws.x, ws.y, ws.z] == c.slice(6, 9) else 0
					# and effects.gd shift_slots over the slots, their bytes put where they lie
					var ws_m := PackedByteArray()
					ws_m.resize(0x4C * 128)
					var ws_at := [0, 8] + range(0x18, 0x24)
					for k in 128:
						ws_m[0x4C * k] = 0xFF
					for i in 24 * 14:                    # c[9..32] which slots, then 56 numbers before and 56 after
						ws_m[0x4C * c[9 + i / 14] + int(ws_at[i % 14])] = c[33 + i / 6] >> 8 * (i % 6) & 0xFF
					if c[3] != 0x7F:
						EFFECTS_GD.shift_slots(ws_m, KFCrossing.shifted(Vector3i.ZERO, ws_b))
					for i in 24 * 14:
						if ws_m[0x4C * c[9 + i / 14] + int(ws_at[i % 14])] != c[89 + i / 6] >> 8 * (i % 6) & 0xFF:
							got = 0
					if got == 0 and first == "":
						first = "world_shift %s: godot %s, the game %s" % [str(c.slice(0, 6)), str(ws), str(c.slice(6, 9))]
				"load":
					# a player who stands otherwise, and player.gd take_save over them
					# with what the save has, then clear_movement: every field of the
					# block MEM names, and the magic meter
					var lo_b := [PackedByteArray(), PackedByteArray(), PackedByteArray()]
					var lo_n := [0x1A0, 0x8A, 0x1A0]
					var lo_at := 0
					for part in 3:
						for i in int(lo_n[part]):
							lo_b[part].append(c[lo_at + i / 6] >> 8 * (i % 6) & 0xFF)
						lo_at += (int(lo_n[part]) + 5) / 6
					var lo_pl = load("res://player.gd").new()
					lo_pl.coll = coll
					lo_pl.equip.load_tables()
					lo_pl.character = KFLevels.fresh()
					var lo_f := []
					for e in lo_pl.MEM:
						if int(e[0]) >= 0x801B24E0 and int(e[0]) + int(e[1]) <= 0x801B2680:
							lo_f.append(e)
							_set_field(lo_pl, e, _block_value(lo_b[0], int(e[0]) - 0x801B24E0, int(e[1]), bool(e[2])))
					lo_pl.magic_meter = lo_b[0].decode_u16(0x26)
					var lo_flags: Array = KFTalk.flags.duplicate()
					if KFTalk.flags.size() < 0x100:
						KFTalk.flags.resize(0x100)
						KFTalk.flags.fill(0)
					KFTalk.flags[39] = c[lo_at]
					KFTalk.flags[45] = c[lo_at + 1]
					KFTalk.flags[0x61] = c[lo_at + 2]
					var lo_block: Array = KFGame.block
					KFGame.block = [c[lo_at + 3], c[lo_at + 3], c[lo_at + 3], 0xFF, 0xFF]
					var lo_s := PackedByteArray()
					lo_s.resize(KFCard.SUMMED)
					for i in 0x8A:
						lo_s[0x5694 + i] = lo_b[1][i]
					var lo_pad := [KFPad.move_type, KFPad.action_type, KFPad.binding.duplicate(), KFPad.menu_buttons.duplicate()]
					lo_pl.take_save(KFCard.restore(lo_s), true)
					lo_pl.clear_movement()
					KFPad.apply(lo_pad[0], lo_pad[1])
					KFPad.binding = lo_pad[2]
					KFPad.menu_buttons = lo_pad[3]
					KFTalk.flags = lo_flags
					KFGame.block = lo_block
					var lo_why := "" if lo_pl.magic_meter == lo_b[2].decode_u16(0x26) else "the magic meter %d, the game's %d" % [
						lo_pl.magic_meter, lo_b[2].decode_u16(0x26)]
					for e in lo_f:
						var lw := _block_value(lo_b[2], int(e[0]) - 0x801B24E0, int(e[1]), bool(e[2]))
						if _field(lo_pl, e) != lw and lo_why == "":
							lo_why = "0x%x (%s %s): godot %d, the game %d" % [int(e[0]), str(e[3]), str(e[4]), _field(lo_pl, e), lw]
					lo_pl.free()
					got = 1 if lo_why == "" else 0
					if got == 0 and first == "":
						first = "a LOAD: " + lo_why
				"flash_frames":
					# fountains.gd flash_frames' colours, at the share and the mode
					# player.gd flash_frame adds them at (KFFountains.HALF, 1)
					var ff: Array = KFFountains.flash_frames(c[0], c.slice(1, 4), c.slice(4, 7))
					var ff_got := [ff.size()]
					for f in ff:
						ff_got += [int(f[0]), int(f[1]), int(f[2]), KFFountains.HALF, 1]
					var ff_want: Array = c.slice(7, c.size() - 1)
					got = 1 if ff_got == ff_want else 0
					if got == 0 and first == "":
						first = "flash_frames %s: godot %s, the game %s" % [str(c.slice(0, 7)), str(ff_got.slice(0, 16)),
							str(ff_want.slice(0, 16))]
				"actor_switch":
					# ai.gd switch_to: the record a one-byte array of its opcode, or none
					var sw := {"op": c[0], "phase": c[1], "prev": c[2], "rec": [0x12]}
					KFCreatureAI.switch_to(sw, [c[4]] if c[3] == 1 else null)
					var sw_got := [int(sw["op"]), int(sw["phase"]), int(sw["prev"]), 0 if sw["rec"] == null else 1]
					got = 1 if sw_got == c.slice(5, 9) else 0
					if got == 0 and first == "":
						first = "actor_switch %s: godot %s, the game %s" % [str(c.slice(0, 5)), str(sw_got), str(c.slice(5, 9))]
				"entrance":
					# ai.gd entrance over the records before the first empty slot
					var en_beh := []
					for i in c[16]:
						en_beh.append([c[i]])
					var en_rec = KFCreatureAI.entrance({"behaviours": en_beh})
					got = -1 if en_rec == null else en_beh.find(en_rec)
					want = c[17]
				"item_list":
					# menu.gd item_list over a pack of 150 counts; the 0xff it puts
					# after the counts is the port's own
					if KFMenu.data.is_empty():
						KFMenu.load_data()
					var il: Dictionary = KFMenu.item_list(PackedByteArray(c.slice(2, 152)), c[0], c[1])
					var il_ids: Array = il["ids"]
					var il_got := [il_ids.size()] + il_ids + (il["counts"] as Array).slice(0, il_ids.size())
					var il_want: Array = c.slice(152, c.size() - 1)
					got = 1 if il_got == il_want else 0
					if got == 0 and first == "":
						first = "item_list %d..%d: godot %s, the game %s" % [c[0], c[1], str(il_got), str(il_want)]
				"fly_anim":
					# ai.gd fly_anim on a creature's five fields
					var fa := {"turn": c[6], "vy": c[7], "anim": c[8], "clock": c[9], "step": c[10]}
					KFCreatureAI.fly_anim(fa, c[0], c[1], c[2], c[3], c[4], c[5])
					var fa_got := [int(fa["anim"]) & 0xFF, int(fa["clock"]) & 0xFFFF, int(fa["step"]) & 0xFFFF]
					got = 1 if fa_got == c.slice(11, 14) else 0
					if got == 0 and first == "":
						first = "fly_anim %s: godot %s, the game %s" % [str(c.slice(0, 11)), str(fa_got), str(c.slice(11, 14))]
				"exit":
					# game.gd exit_to: what of the shell's two bytes the word writes
					var ex: Array = KFGame.exit_to(int(c[0]))
					var ex_want: Array = [int(c[1]), int(c[2])] if int(c[3]) == 1 else []
					got = 1 if ex == ex_want else 0
					if got == 0 and first == "":
						first = "exit %d: godot %s, the game %s" % [int(c[0]), ex, ex_want]
				"movie_name":
					# crossing.gd movie_path: \\STR\\Snn.S or a dream, \\DRM\\Dnn.S
					var keep_next := KFRand.next
					KFRand.next = int(c[1])
					var mv: String = load("res://crossing.gd").movie_path(int(c[0]))
					var mv_want := "res://opening/%s%02d.ogv" % ["dream" if int(c[2]) == 1 else "cutscene", int(c[3])]
					got = 1 if mv == mv_want and KFRand.next == int(c[4]) else 0
					KFRand.next = keep_next
					if got == 0 and first == "":
						first = "movie_name 0x%x: godot %s, the game %s" % [int(c[0]), mv, mv_want]
				"map_walk":
					# map.gd walk behind its gate, over walked bits cleared first
					var keep_busy := KFGame.level_change_busy
					var keep_phase := KFGame.level_change_phase
					var keep_walked: PackedByteArray = KFMap.walked.duplicate()
					KFGame.level_change_busy = KFCreatureAI.s16(c[0])
					KFGame.level_change_phase = KFCreatureAI.s16(c[1])
					KFMap.walked = PackedByteArray()
					KFMap.walked.resize(800)
					var keep_seen: PackedByteArray = KFMap.seen.duplicate()
					KFMap.seen = PackedByteArray()
					KFMap.seen.resize(640)
					KFMap.walk(c[2], c[3])
					var mw_at := 1000
					var mw_v := 0
					for k in range(-640, 800):
						var mw_b: int = KFMap.walked[k] if k >= 0 else KFMap.seen[640 + k]
						if mw_b != 0:
							mw_at = k
							mw_v = mw_b
							break
					KFMap.seen = keep_seen
					KFGame.level_change_busy = keep_busy
					KFGame.level_change_phase = keep_phase
					KFMap.walked = keep_walked
					got = 1 if [mw_at, mw_v] == c.slice(4, 6) else 0
					if got == 0 and first == "":
						first = "map_walk busy %d phase %d at (%d, %d): godot %s, the game %s" % [c[0], c[1], c[2], c[3],
							str([mw_at, mw_v]), str(c.slice(4, 6))]
				"effect_object":
					# effects.gd object_of: the object from 0x80, the first below
					# (the game's through model_animate)
					got = 1 if load("res://effects.gd").object_of(c[1], c[2]) == c[3] else 0
					if got == 0 and first == "":
						first = "effect_object model 0x%x +4 0x%x of %d objects: godot %d, the game %d" % [c[0], c[1], c[2],
							load("res://effects.gd").object_of(c[1], c[2]), c[3]]
				"sprite_digit":
					got = KFMessages.sprite_digit(c[0])
				"half_back":
					# the record into an effects.gd's slot 0, then _half_back over it
					if half_fx == null:
						half_fx = load("res://effects.gd").new()
						half_fx.m = PackedByteArray()
						half_fx.m.resize(0x4C * 128)
					for i in 3:
						half_fx.m.encode_s32(0x18 + 4 * i, c[i])
						half_fx.m.encode_u16(0x38 + 2 * i, c[3 + i])
					half_fx._half_back(0)
					got = 1 if [half_fx.m.decode_s32(0x18), half_fx.m.decode_s32(0x1C), half_fx.m.decode_s32(0x20)] == [c[6], c[7], c[8]] else 0
					if got == 0 and first == "":
						first = "effect_half_back place %s velocity %s: godot %s, the game %s" % [str(c.slice(0, 3)),
							str(c.slice(3, 6)), str([half_fx.m.decode_s32(0x18), half_fx.m.decode_s32(0x1C),
							half_fx.m.decode_s32(0x20)]), str(c.slice(6, 9))]
				"phantom_floor":
					# the creature into an actors.gd of its own, the player's worn
					# slots and MP on a stand-in, then _phantoms
					if spot_an == null:
						spot_an = load("res://actors.gd").new()
						spot_an.coll = coll
					spot_an.actors.resize(200)
					spot_an.actors.fill(null)
					spot_an.actors[0] = {"cat": 0, "model": c[0], "floor": 2}
					var keep_player = spot_an.player
					var worn_now := [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, c[1], c[2]]
					spot_an.player = PhantomPlayer.new(worn_now, c[3])
					spot_an._phantoms(range(200).filter(func(i): return spot_an.actors[i] != null and int(spot_an.actors[i]["cat"]) != 0xFF))
					got = int(spot_an.actors[0]["floor"])
					spot_an.player.free()
					spot_an.player = keep_player
					want = c[4]
				"object_dispatch":
					got = KFObjects.arm_of(c[0])
				"object_walk":
					# the level's table as its loader leaves it, and the walk the
					# game's own frame made over it, slot and arm
					var lw: Dictionary = doc.get("object_levels", [])[c[0]]
					KFObjTable.bytes = PackedByteArray(str(lw["table"]).hex_decode())
					var plan: Array = KFObjects.walk_plan()
					var game_walk: Array = (lw["walk"] as Array).map(func(p): return [int(p[0]), int(p[1])])
					got = 1 if str(plan) == str(game_walk) else 0
					if got == 0 and first == "":
						var at := 0
						while at < mini(plan.size(), game_walk.size()) and str(plan[at]) == str(game_walk[at]):
							at += 1
						first = "object_walk on level %d: from pair %d, godot %s, the game %s" % [int(lw["level"]), at,
							str(plan.slice(at, at + 4)), str(game_walk.slice(at, at + 4))]
				"object_in_view":
					got = 1 if KFView.object_in_view(c[0], c[1], c[2], c[3], c[4], c[5]) else 0
				"object_collide":
					# the level's table and rows into KFObjTable, the case's changes
					# over them, then collision.gd object_collide at the asker's size
					var lvs: Array = doc.get("object_levels", [])
					var li: int = c[0]
					if li != obj_level:
						obj_level = li
						obj_table = PackedByteArray(str(lvs[li]["table"]).hex_decode())
						obj_types = PackedByteArray(str(lvs[li]["types"]).hex_decode())
					KFObjTable.bytes = obj_table.duplicate()
					KFObjTable.types = obj_types
					var nch: int = c[7]
					for i in nch:
						var ch: Array = c.slice(8 + 4 * i, 12 + 4 * i)
						KFObjTable.put(ch[0], ch[1], ch[2], ch[3])
					var keep_r := coll.radius
					var keep_b := coll.body
					coll.radius = c[4]
					coll.body = c[5]
					var hit_slot: int = coll.object_collide(c[1], c[2], c[3], c[6])
					coll.radius = keep_r
					coll.body = keep_b
					var game_slot: int = c[c.size() - 2]
					got = 1 if hit_slot == game_slot else 0
					if got == 0 and first == "":
						first = "object_collide on level %d at %s r %d own %d skipping %d, changes %s: godot %d, the game %d" % [
							int(lvs[li]["level"]), str(c.slice(1, 4)), c[4], c[5], c[6],
							str(c.slice(8, 8 + 4 * nch)), hit_slot, game_slot]
				"step_distances":
					# player.gd step_distances over the two speeds, and the two calls'
					# angles off the facing as _walk takes them
					var st: Array = load("res://player.gd").step_distances(coll, c[1], c[0])
					var mine_st := [(c[2] + 0x400) & 0xFFF, int(st[0]), c[2] & 0xFFF, int(st[1]), int(st[2])]
					got = 1 if str(mine_st) == str(c.slice(3, 8)) else 0
					if got == 0 and first == "":
						first = "step_distances strafe %d forward %d facing %d: godot %s, the game %s" % [
							c[0], c[1], c[2], str(mine_st), str(c.slice(3, 8))]
				"actor_spot":
					# the strewn slots into an actors.gd of its own, the vertex the
					# game's stand-in answered for each; first_at as actor_spot_taken
					# and as actor_in_range, the slot each answers and the vertices
					# each asked for, in order
					if spot_an == null:
						spot_an = load("res://actors.gd").new()
						spot_an.coll = coll
					spot_an.actors.resize(200)
					spot_an.actors.fill(null)
					spot_an.kinds = {}
					var offs := {}
					var nn: int = c[8]
					for i in nn:
						var f: Array = c.slice(9 + 17 * i, 9 + 17 * i + 17)
						spot_an.actors[f[0]] = {"slot": f[0], "st": f[1], "op": f[2], "model": f[3], "kind": f[4],
							"eflags": f[6] & 0xFFFFFFFF, "leader": KFCreatureAI.s16(f[7]),
							"h": KFCreatureAI.s16(f[8]), "px": f[9], "py": f[10], "pz": f[11],
							"radius": f[12], "height": f[13], "ry": 0}
						spot_an.kinds[f[4]] = {"model_byte": f[5]}
						offs[f[0]] = [f[14], f[15], f[16]]
					var asked_v := []
					spot_an.vertex_hook = func(a: Dictionary, v: int) -> Array:
						var sl := int(a["slot"])
						asked_v.append_array([sl, v])
						return offs.get(sl, [0, 0, 0])
					var at := 9 + 17 * nn
					var ok_both := true
					var said := ""
					for way in [false, true]:
						asked_v.clear()
						var k: int = spot_an.first_at(c[0], c[1], c[2], c[3], c[4], way, c[5], c[6], c[7])
						var na: int = c[at + 1]
						if k != c[at] or str(asked_v) != str(c.slice(at + 2, at + 2 + 2 * na)):
							ok_both = false
							said += " %s: godot %d asking %s, the game %d asking %s;" % [
								"actor_in_range" if way else "actor_spot_taken", k, str(asked_v),
								c[at], str(c.slice(at + 2, at + 2 + 2 * na))]
						at += 2 + 2 * na
					got = 1 if ok_both else 0
					if got == 0 and first == "":
						first = "actor_spot at %s r %d own %d mask %d acting %d index %d over %s:%s" % [
							str(c.slice(0, 3)), c[3], c[4], c[5], c[6], c[7],
							str(c.slice(8, 9 + 17 * nn)), said]
				"effect_slots_free":
					# the slots strewn as the game's were, then effects.gd free_all over them
					var fx = load("res://effects.gd").new()
					var nb: int = (c.size() - 1) / 2
					fx.m = PackedByteArray(c.slice(0, nb))
					fx.free_all()
					got = 1 if fx.m == PackedByteArray(c.slice(nb, 2 * nb)) else 0
					fx.free()
				"meter_gain":
					got = KFWeapon.gain(c[0], c[1])
				"creature_type_damage":
					got = KFWeapon.type_damage(c[0], c[1], c[2])
				"actor_set_animation":
					var an := {"anim": 0x55, "clock": 0x1234}
					var fr: Array = KFCreatureAI.set_animation(an, c[0], c[1], c[2], c[3])
					var mine := [int(an["anim"]), int(an["clock"]), fr.size()] + fr
					got = 1 if str(mine) == str(c.slice(4, c.size() - 1)) else 0
					if got == 0 and first == "":
						first = "actor_set_animation%s: godot %s, the game %s" % [str(c.slice(0, 4)),
							str(mine.slice(0, 8)), str(c.slice(4, mini(12, c.size() - 1)))]
				"screen_capture":
					var mine := []
					var fr: Array = KFCapture.frames([c[0], c[1], c[2]], c[3], c[4], c[5])
					mine.append(fr.size())
					for f in fr:
						for q in f:
							mine.append_array(q)
					got = 1 if str(mine) == str(c.slice(6, c.size() - 1)) else 0
					if got == 0 and first == "":
						var at := 0
						while at < mini(mine.size(), c.size() - 7) and int(mine[at]) == c[6 + at]:
							at += 1
						first = "screen_capture%s: from value %d, godot %s, the game %s" % [
							str(c.slice(0, 6)), at, str(mine.slice(at, at + 8)),
							str(c.slice(6 + at, mini(14 + at, c.size() - 1)))]
				"kind_behaviour_with_op":
					var beh := []
					for i in c[16]:
						beh.append([c[i]])
					var rec = KFCreatureAI.with_op({"behaviours": beh}, c[17])
					got = -1 if rec == null else beh.find(rec)
				"vec_to_angles":
					var va: Array = coll.vec_to_angles(c[0], c[1], c[2])
					var mine := [int(va[0]) & 0xFFFF, int(va[1]) & 0xFFFF, int(va[2]) & 0xFFFF]
					got = 1 if str(mine) == str(c.slice(3, 6)) else 0
					if got == 0 and first == "":
						first = "vec_to_angles%s: godot %s, the game %s" % [str(c.slice(0, 3)),
							str(mine), str(c.slice(3, 6))]
				"player_in_rect":
					got = 1 if KFObjects.player_in_rect(c[0], c[2], c[3], c[4], c[5], c[6],
						c[1], c[7]) else 0
					want = 1 if want != 0 else 0
				"matrix_from_angles":
					if str(KFLight.matrix_from_angles(coll, c[0], c[1], c[2])) != str(c.slice(3, 12)):
						got = 0
						n += 1
						bad += 1
						if first == "":
							first = "KFLight.matrix_from_angles%s: godot %s, the game %s" % [str(c.slice(0, 3)),
								str(KFLight.matrix_from_angles(coll, c[0], c[1], c[2])), str(c.slice(3, 12))]
						continue
					var b: Basis = LOOT_GD.game_basis(c[0], c[1], c[2])
					var f := [1.0, -1.0, -1.0]
					var worst := 0.0
					for i in 3:
						for j in 3:
							worst = maxf(worst, absf(b[j][i] - f[i] * f[j] * float(c[3 + 3 * i + j]) / 4096.0))
					got = 1 if worst < 0.002 else 0
				_:
					continue
			n += 1
			if got == want:
				ok += 1
			else:
				bad += 1
				if first == "":
					first = "%s%s: godot %d, the game %d" % [name, str(c.slice(0, c.size() - 1)), got, want]
		per[name] = "%d/%d" % [ok, (r[name] as Array).size()]
	print("routines: %d of %d calls of the game's own routines answered alike (%s)" % [
		n - bad, n, ", ".join(per.keys().map(func(k): return "%s %s" % [k, per[k]]))])
	if bad > 0:
		print("  first difference: " + first)
	KFObjTable.bytes = keep_table
	KFObjTable.types = keep_types
	KFObjTable.level = keep_level
	if target_pl != null:
		target_pl.free()
		target_pl = null
	if spot_an != null:
		spot_an.free()
		spot_an = null
	if act_an != null:
		act_an.free()
		act_an = null
	if drv_an != null:
		drv_an.player.free()
		drv_an.free()
		drv_an = null
	if arm_pl != null:
		arm_pl.free()
		arm_pl = null
	if move_pl != null:
		move_pl.free()
		move_pl = null
	if half_fx != null:
		half_fx.free()
		half_fx = null
	return bad == 0


# The run, player.gd against bp16's own speed caps: frame_caps and run_flag
# over the frames round every run the log holds -- the state carried from frame
# to frame and taken off the log's cap again where the stretch is cut, both at
# 0 for a new character.
func _run() -> bool:
	if not FileAccess.file_exists("res://runcheck.json"):
		print("the run: no frames to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://runcheck.json"))
	var script = load("res://player.gd")
	var c := {"run": 1, "mod": 0, "slow": 0, "paralysis": 0}
	var n := 0
	var ok := 0
	var ran := 0
	var first := ""
	for row in d["frames"]:
		var v: Array = (row as Array).map(func(x): return int(x))
		if v[0] == 1:
			c = {"run": 1, "mod": ((v[4] - 200) * 4096 + 199) / 200 if v[4] > 200 else 0,
				"slow": 0, "paralysis": 0}
		else:
			if v[1] == 1:
				c["run"] = 0
				c["mod"] = 0
			var got: Array = script.frame_caps(c, v[3] == 1)
			n += 1
			if v[4] > 200:
				ran += 1
			if int(got[0]) == v[4]:
				ok += 1
			elif first == "":
				first = "frame %d: godot %d, the game %d" % [n, int(got[0]), v[4]]
		script.run_flag(c, v[2] == 1)
	print("the run: %d of %d frames' speed caps as bp16 logged them (%d above 200, USE held)" % [ok, n, ran])
	if first != "":
		print("  first difference: " + first)
	return ok == n


# player_take_hit, player.gd's take_hit against tools/status.py's (whose model
# the game's own holds, 840 of 840): a fresh character with each case's worn
# things, timers and attacks laid in, the rand values drawn in the order the
# model drew them -- the state left, the damage, and every draw taken.
func _take_hit() -> bool:
	if not FileAccess.file_exists("res://takehit.json"):
		print("player_take_hit: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://takehit.json"))
	var eq := KFEquip.new()
	if not eq.load_tables():
		print("player_take_hit: no equipment tables")
		return true
	var script = load("res://player.gd")
	var ok := 0
	var n := 0
	var first := ""
	for c in d["hits"]:
		var draws: Array = c["draws"]
		var at := [0]
		var rnd := func() -> int:
			at[0] += 1
			return int(draws[at[0] - 1]) if at[0] <= draws.size() else -1
		var rs: Dictionary = (d["recalc"] as Dictionary).duplicate(true)
		rs["worn"] = (c["worn"] as Array).map(func(x): return int(x))
		var st := {"worn": rs["worn"], "guard": int(c["guard"]),
			"shielded": int(c["shielded"]), "resist": int(c["resist"]),
			"mp_max": int(c["mp_max"]),
			"defence": (d["defence"] as Array).map(func(x): return int(x)),
			"stat": int(d["stat"]), "k": int(d["k"]), "recalc": rs}
		for k in c["before"]:
			st[k] = int(c["before"][k])
		var dmg: int = script.take_hit(st, c["attacks"], int(c["effect"]),
			int(c["scale"]), int(c["pct"]), rnd, eq)
		var same: bool = dmg == int(c["damage"]) and at[0] == draws.size()
		for k in c["after"]:
			if int(st[k]) != int(c["after"][k]):
				same = false
		n += 1
		if same:
			ok += 1
		elif first == "":
			first = "case %d, effect 0x%x, worn %s: godot %d, %d draws; python %d, %d" % [
				n, int(c["effect"]), str(rs["worn"]), dmg, at[0], int(c["damage"]), draws.size()]
	print("player_take_hit: %d of %d hits as tools/status.py takes them (whose model the game's own holds)" % [ok, n])
	if first != "":
		print("  first difference: " + first)
	return ok == n


# sub_80030e14, player.gd's status_tick against tools/status.py's tick (whose
# model the game's own holds frame for frame): every frame's fields, the two
# rectangles drawn, the recalculations, and the first lighting record after
# the darkness and the light.
func _status_tick() -> bool:
	if not FileAccess.file_exists("res://statuscheck.json"):
		print("the status: no frames to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://statuscheck.json"))
	var script = load("res://player.gd")
	var names := ["dark_lv", "dark_t", "light_lv", "light_t", "curse_lv", "curse_t",
		"flash", "flash_step"]
	var runs := 0
	var good := 0
	var n := 0
	var ok := 0
	var first := ""
	for run in d["runs"]:
		var st := {}
		for k in names:
			st[k] = int(run["start"][k])
		var all := true
		runs += 1
		for row in run["frames"]:
			var out: Dictionary = script.status_tick(st)
			var fields := []
			for k in names:
				fields.append(int(st[k]))
			var rects := []
			for rec in out["tints"]:
				var c := int(rec[0])
				if c > 0:
					rects.append([int(rec[1]) & 3, (int(rec[2]) / c) & 0xFF,
						(int(rec[3]) / c) & 0xFF, (int(rec[4]) / c) & 0xFF])
			var look: Array = (d["look0"] as Array).map(func(x): return int(x))
			if int(out["dark"]) != -1:
				KFLightTable.light_blend(look, [0xA, 0xA, 0xA], 0x1388, 0x1770, int(out["dark"]))
			if int(out["light"]) != -1:
				KFLightTable.light_blend(look, [0xDC, 0xDC, 0xA0], 0xFFFF, 0x4650, int(out["light"]))
			var want_rects: Array = (row[1] as Array).map(func(r): return (r as Array).map(func(x): return int(x)))
			var same: bool = fields == (row[0] as Array).map(func(x): return int(x)) \
				and rects == want_rects and int(out["recalc"]) == int(row[2]) \
				and look == (row[3] as Array).map(func(x): return int(x))
			n += 1
			if same:
				ok += 1
			elif all:
				all = false
				if first == "":
					first = "run %d frame %d: godot %s %s %s, python %s %s %s" % [runs,
						n, str(fields), str(rects), str(look), str(row[0]), str(row[1]), str(row[3])]
		if all:
			good += 1
	print("the status: %d of %d runs, %d of %d frames of sub_80030e14 as tools/status.py runs it (whose model the game's own holds)" % [good, runs, ok, n])
	if first != "":
		print("  first difference: " + first)
	return ok == n


# Casting, player.gd against tools/magic.py (whose model the game's own holds):
# cast_spell, player_action's healing and protecting arms, the pending action,
# the timers at the controller's end and the square button's thing -- the
# fields after and the calls.
func _casting() -> bool:
	if not FileAccess.file_exists("res://magiccheck.json"):
		print("casting: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://magiccheck.json"))
	var fx = load("res://effects.gd").new()
	fx.load_records()
	var recs: Dictionary = fx.records
	fx.free()
	var script = load("res://player.gd")
	var ok := 0
	var n := 0
	var first := ""
	for r in d["rows"]:
		var st: Dictionary = _ints(r["before"])
		var calls := []
		match str(r["what"]):
			"cast":
				script.cast_spell(st, int(r["spell"]), recs, calls)
			"action":
				script.player_action(st, int(r["spell"]), calls)
			"pending":
				script.pending_tick(st, calls)
			"use":
				calls.append(["rest", 1 if script.use_tick(st, recs) else 0])
			"button":
				var a: Array = _ints(r["args"])
				calls = script.button_calls(int(a[0]), int(a[1]), int(a[2]))
			_:
				script.timers_tick(st, calls)
		var want: Dictionary = _ints(r["after"])
		var same: bool = str(_ints(calls)) == str(_ints(r["calls"]))
		for k in want:
			if str(st[k]) != str(want[k]):
				same = false
		n += 1
		if same:
			ok += 1
		elif first == "":
			first = "%s 0x%x: godot %s %s, python %s %s" % [r["what"], int(r["spell"]) if r["spell"] != null else -1,
				str(st), str(calls), str(want), str(r["calls"])]
	print("casting: %d of %d casts, actions and frames as tools/magic.py has them (whose model the game's own holds)" % [ok, n])
	if first != "":
		print("  first difference: " + first)
	return ok == n


# What is held or worn, every frame: player.gd's worn_tick against
# tools/worn.py's (whose model the game's own holds, 4200 of 4200) over the
# snapshots -- the fields after, the calls and the draws, rand standing in as
# the values the model drew.
func _worn() -> bool:
	if not FileAccess.file_exists("res://worncheck.json"):
		print("what is worn: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://worncheck.json"))
	KFWeapon.load_from()
	var eq := KFEquip.new()
	eq.load_tables()
	var script = load("res://player.gd")
	var ok := 0
	var n := 0
	var first := ""
	for r in d["rows"]:
		var st: Dictionary = _ints(r["before"])
		var draws: Array = _ints(r["rands"])
		var drawn := [0]
		var rnd := func() -> int:
			var i: int = drawn[0]
			drawn[0] = i + 1
			return int(draws[i]) if i < draws.size() else 0
		var calls := []
		script.worn_tick(st, KFWeapon.records, eq.periods, rnd, calls)
		var want: Dictionary = _ints(r["after"])
		var same: bool = str(_ints(calls)) == str(_ints(r["calls"])) \
			and int(drawn[0]) == draws.size()
		for k in want:
			if str(st[k]) != str(want[k]):
				same = false
		n += 1
		if same:
			ok += 1
		elif first == "":
			first = "godot %s %s %d draws, python %s %s %d" % [str(st), str(calls),
				int(drawn[0]), str(want), str(r["calls"]), draws.size()]
	# and the wrapper on a player, once: a moonlight sword (0x11) in hand, the
	# ivory bracelet (0x54) and the evil ring (0x52) worn, on frame 5400 -- a
	# multiple of the sword's 60 and the bracelet's 90 -- two HP and an MP
	var pl = script.new()
	pl.equip.load_tables()
	pl.weapon_id = 0x11
	pl.worn = [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x54, 0x52]
	pl.hp = 10
	pl.hp_max = 50
	pl.mp = 5
	pl.character = {"mp_max": 30}
	pl.clock = 5400
	pl._worn()
	var wrapped: bool = pl.hp == 12 and pl.mp == 6 and pl.clock == 5401 \
		and (pl.poison == 0 or pl.poison == 0x384)
	pl.free()
	print("what is worn: %d of %d frames of player_controller's last stretch as tools/worn.py runs it (whose model the game's own holds); the player's wrapper %s" % [ok, n, "alike" if wrapped else "NOT alike"])
	if first != "":
		print("  first difference: " + first)
	return ok == n and wrapped


# The flames, props.gd against the game: level 0's heights against the table
# the game's own level_props_init left in a1 (collide_at_cell, here the port's
# own), and render_walk's props loop frame by frame against tools/props.py's
# walk (whose loop the game's own holds, 210 of 210).
func _props() -> bool:
	if not FileAccess.file_exists("res://propscheck.json"):
		print("props: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://propscheck.json"))
	var script = load("res://props.gd")
	var hn := 0
	var hok := 0
	var first := ""
	for h in d["heights"]:
		var r := {"id": 0, "mask": int(h[0]), "frames": 1, "period": 0, "x": int(h[1]),
			"z": int(h[2]), "dy": int(h[3])}
		var rec: Dictionary = script.init_record(r, coll, 0)
		hn += 1
		if int(rec["y"]) == int(h[4]):
			hok += 1
		elif first == "":
			first = "height at (%d, %d): godot %d, a1 %d" % [int(h[1]), int(h[2]), int(rec["y"]), int(h[4])]
	var n := 0
	var ok := 0
	var frames := 0
	for run in d["runs"]:
		var t := []
		for p in run["props"]:
			t.append({"id": int(p[1]), "frames": int(p[2]), "period": int(p[3]), "frame": int(p[4])})
		var c := int(run["clock"])
		var shown := []
		var same := true
		for want in run["after"]:
			c = script.tick(t, c, shown)
			frames += 1
			var got := []
			for r in t:
				got.append(int(r["frame"]))
			if got != (want as Array).map(func(x): return int(x)):
				same = false
				if first == "":
					first = "run %d: godot %s, python %s" % [n, str(got), str(want)]
				break
		n += 1
		if same:
			ok += 1
	print("props: %d of %d heights of level 0's as a1's own table holds them; %d of %d runs, %d frames of render_walk's props loop as tools/props.py walks it (whose loop the game's own holds)" % [hok, hn, ok, n, frames])
	if first != "":
		print("  first difference: " + first)
	return hok == hn and ok == n


# player_action's attacking arms, player.gd's attack_action against
# tools/magic.py's (whose model the game's own holds, 840 of 840): the
# creatures awake, the answers the stand-ins gave, and the spawns, the
# creature woken and the state left.
func _attacks() -> bool:
	if not FileAccess.file_exists("res://attackcheck.json"):
		print("the attacking arms: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://attackcheck.json"))
	var script = load("res://player.gd")
	var ok := 0
	var n := 0
	var first := ""
	for c in d["cases"]:
		var w := AttackReplay.new()
		w.actors = _ints(c["actors"])
		w.kinds = _ints(c["kinds"])
		w.collides = _ints(c["collides"])
		w.rands = _ints(c["rands"])
		w.spawned = int(c["spawned"])
		var off: Array = _ints(c["off"])
		var st := {"view": _ints(c["view"]), "pos": _ints(c["pos"]), "off_x": off[0],
			"off_y": off[1], "off_z": off[2], "off_w": off[3], "count": int(c["count"]),
			"offsets": _ints(c["offsets"]), "target": -1}
		var calls := []
		script.attack_action(st, int(c["action"]), w, coll, calls)
		var after: Dictionary = _ints(c["after"])
		var same: bool = str(_ints(calls)) == str(_ints(c["calls"])) \
			and [st["off_x"], st["off_y"], st["off_z"], st["off_w"]] == after["off"] \
			and str(_ints(st["view"])) == str(after["view"]) and int(st["target"]) == int(after["target"]) \
			and w.bad == ""
		n += 1
		if same:
			ok += 1
		elif first == "":
			first = "action 0x%x: godot %s target %d, python %s %s %s" % [int(c["action"]), str(calls),
				int(st["target"]), str(c["calls"]), str(after), w.bad]
	print("the attacking arms: %d of %d casts as tools/magic.py makes them (whose model the game's own holds, 840 of 840)" % [ok, n])
	if first != "":
		print("  first difference: " + first.substr(0, 1200))
	return ok == n


# actor_take_hit, actors.gd's take_hit_flags against tools/hit.py's (whose
# model the game's own holds, 1260 of 1260): the creature's fields after,
# what it gives the player, and the kill flags.
func _creature_hits() -> bool:
	if not FileAccess.file_exists("res://hitcheck.json"):
		print("creature hits: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://hitcheck.json"))
	var an = load("res://actors.gd").new()
	an.coll = coll
	an.level = -1
	var ok := 0
	var n := 0
	var tied := 0
	var first := ""
	var keep_flags: Array = KFTalk.flags.duplicate()
	KFTalk.flags.resize(KFTalk.FLAG_COUNT)
	for c in d["cases"]:
		var kd: Dictionary = _ints(c["kind"])
		var kind := {"defence": kd["defence"], "exp": kd["exp"], "weight": kd["weight"],
			"arc_back": kd["arc_back"], "behaviours": kd["behaviours"]}
		var a: Dictionary = _ints(c["actor"])
		a["kind"] = 0
		var ri := int(a["rec"])
		a["rec"] = kind["behaviours"][ri] if ri >= 0 else null
		an.kinds = {0: kind}
		an.actors = [a]
		var led := {}
		if c.has("tie"):              # another's part (1), its follower (2) or both
			var lk: Dictionary = _ints(c["leader_kind"])
			an.kinds[1] = lk
			led = _ints(c["leader"])
			led["kind"] = 1
			led["rec"] = lk["behaviours"][int(led["rec"])] if int(led["rec"]) >= 0 else null
			an.actors.append(led)
			a["cat"] = 3 if int(c["tie"]) & 1 else 1
			a["leader"] = 1
		KFRand.next = int(c["seed"])     # the game's one sequence, as the case's model starts it
		KFTalk.flags[0x79] = int(c["kills"][0])
		KFTalk.flags[0x7A] = int(c["kills"][1])
		var pt = null
		if c["point"] != null:
			pt = Vector3i(int(c["point"][0]), int(c["point"][1]), int(c["point"][2]))
		var dmg := KFWeapon.creature_damage(int(c["stat"]), _ints(c["att"]),
			an.kinds[int(an.actors[an.hit_slot(0)]["kind"])]["defence"], int(c["strength"]))
		var hurt: Dictionary = an.actors[an.hit_slot(0)]
		var had := int(hurt["hp"])
		var out: Dictionary = an.take_hit_flags(0, dmg, int(c["strength"]), int(c["flags"]), pt)
		var want: Dictionary = _ints(c["after"])
		var calls := []
		if int(out.get("exp", 0)) != 0 or (int(out.get("damage", 0)) > 0 and int(hurt["hp"]) == 0
				and had != 0 and (int(c["flags"]) & 0xC0) == 0x40):
			calls.append("exp")
		if bool(out.get("practice", false)):
			calls.append("practice")
		if bool(out.get("strong", false)):
			calls.append("strong")
		calls.sort()
		var got := {}
		for k in want:
			got[k] = a.get(k, 0)
		got["rec"] = (kind["behaviours"] as Array).find(a["rec"]) if a["rec"] != null else -1
		var same: bool = str(got) == str(want) and str(calls) == str(c["calls"]) \
			and [int(KFTalk.flags[0x79]), int(KFTalk.flags[0x7A])] == _ints(c["kills_after"])
		if c.has("tie"):
			var lw: Dictionary = _ints(c["leader_after"])
			var lg := {}
			for k in lw:
				lg[k] = led.get(k, 0)
			lg["rec"] = (an.kinds[1]["behaviours"] as Array).find(led["rec"]) if led["rec"] != null else -1
			if str(lg) != str(lw):
				same = false
				got["leader"] = lg
				want["leader"] = lw
			tied += 1
		n += 1
		if same:
			ok += 1
		elif first == "":
			first = "case %d flags 0x%x: godot %s %s, python %s %s" % [n, int(c["flags"]), str(got),
				str(calls), str(want), str(c["calls"])]
	KFTalk.flags = keep_flags
	an.free()
	print("creature hits: %d of %d as tools/hit.py takes them (whose model the game's own holds), %d of them on another's part or follower" % [
		ok, n, tied])
	if first != "":
		print("  first difference: " + first.substr(0, 1000))
	return ok == n


# The creatures' strike (0x8004ceac): actors.gd strike_area against
# tools/effects.py strike_creatures -- a snapshot's awake creatures about one
# of them, a strike of each mode there -- every creature, the practice and
# experience and the kill counts after.
# @port check -- strike_area against strikecheck.json
func _strike_areas() -> bool:
	if not FileAccess.file_exists("res://strikecheck.json"):
		print("creature strikes: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://strikecheck.json"))
	var an = load("res://actors.gd").new()
	an.coll = coll
	an.level = -1
	var ok := 0
	var n := 0
	var struck := 0
	var first := ""
	var keep_flags: Array = KFTalk.flags.duplicate()
	KFTalk.flags.resize(KFTalk.FLAG_COUNT)
	for c in d["cases"]:
		var kinds := {}
		for k in c["kinds"]:
			kinds[int(k)] = _ints(c["kinds"][k])
		var actors := []
		actors.resize(200)
		for k in c["actors"]:
			var a: Dictionary = _ints(c["actors"][k])
			var ri := int(a["rec"])
			a["rec"] = kinds[int(a["kind"])]["behaviours"][ri] if ri >= 0 else null
			a["st"] = 1
			actors[int(k)] = a
		an.kinds = kinds
		an.actors = actors
		KFRand.next = int(c["seed"])     # the game's one sequence, as the case's model starts it
		KFTalk.flags[0x79] = int(c["kills"][0])
		KFTalk.flags[0x7A] = int(c["kills"][1])
		var outs: Array = an.strike_area(_ints(c["p"]), int(c["near"]), int(c["radius"]),
			int(c["mode"]), int(c["edge"]), int(c["stat"]), _ints(c["att"]), int(c["scale"]),
			int(c["flags"]))
		var calls := []
		for out in outs:
			if bool(out.get("practice", false)):
				calls.append(["practice"])
			if bool(out.get("strong", false)):
				calls.append(["strong"])
			if int(out.get("exp", 0)) != 0:
				calls.append(["exp", int(out["exp"])])
		var same: bool = str(calls) == str(_ints(c["calls"])) \
			and [int(KFTalk.flags[0x79]), int(KFTalk.flags[0x7A])] == _ints(c["kills_after"])
		var bad := ""
		for k in c["actors"]:
			var want: Dictionary = _ints(c["after"].get(k, c["actors"][k]))
			var a: Dictionary = actors[int(k)]
			var got := {}
			for key in want:
				if key == "kind" or key == "radius":
					continue
				got[key] = a.get(key, 0)
			var kl: Array = kinds[int(a["kind"])]["behaviours"]
			got["rec"] = kl.find(a["rec"]) if a["rec"] != null else -1
			want.erase("kind")
			want.erase("radius")
			if str(got) != str(want) and bad == "":
				bad = "slot %s: godot %s, python %s" % [k, str(got), str(want)]
		n += 1
		struck += outs.size()
		if same and bad == "":
			ok += 1
		elif first == "":
			first = "case %d mode 0x%x: %s" % [n, int(c["mode"]), bad if bad != "" else
				"calls %s, python %s" % [str(calls), str(c["calls"])]]
	KFTalk.flags = keep_flags
	an.free()
	print("creature strikes: %d of %d as tools/effects.py strike_creatures has them (whose model the game's own holds), %d creatures struck" % [ok, n, struck])
	if first != "":
		print("  first difference: " + first.substr(0, 1000))
	return ok == n


# What the attacking arms ask of the world, answered as tools/magic.py's
# stand-ins answered: the creatures awake, then each answer in turn.
class AttackReplay:
	var actors: Array = []
	var kinds: Array = []
	var collides: Array = []
	var rands: Array = []
	var spawned := 0
	var bad := ""

	func sight_list() -> Array:
		return actors

	func kind_op(_slot: int, _op: int):
		if kinds.is_empty():
			bad = "an extra kind_behaviour_with_op"
			return null
		return 1 if int(kinds.pop_front()) else null

	func actor_switch(_slot: int, _rec) -> void:
		pass

	func collide(_x: int, _y: int, _z: int) -> bool:
		if collides.is_empty():
			bad = "an extra collide"
			return false
		return int(collides.pop_front()) != 0

	func spawn(_a1: int, _kind: int, _point: Array, _args: Array) -> int:
		return spawned + 1

	func rand() -> int:
		if rands.is_empty():
			bad = "an extra rand"
			return 0
		return int(rands.pop_front())


# @port check -- JSON's floats back to ints, all the way down
func _ints(v):
	if v is Dictionary:
		var o := {}
		for k in v:
			o[k] = _ints(v[k])
		return o
	if v is Array:
		return (v as Array).map(func(x): return _ints(x))
	if v is float:
		return int(v)
	return v


# The memory card, card.gd against tools/memcard.py: save_restore's table
# entry by entry -- the one the game's own save_restore writes byte for byte
# -- and every save on the emulator's cards read alike: its slot, title, sum,
# whether the game would believe it, its level and where the player stands.
func _saves() -> bool:
	if not FileAccess.file_exists("res://savecheck.json"):
		print("saves: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://savecheck.json"))
	var n := 0
	var bad := 0
	var first := ""
	var tables := [[doc["fields"], KFCard.FIELDS, 3], [doc["blocks"], KFCard.BLOCKS, 4]]
	for t in tables:
		var want: Array = t[0]
		var have: Array = t[1]
		for i in maxi(want.size(), have.size()):
			n += 1
			var w: Array = want[i] if i < want.size() else []
			var g: Array = (have[i] as Array).slice(0, int(t[2])) if i < have.size() else []
			if w.map(func(v): return int(v)) != g.map(func(v): return int(v)):
				bad += 1
				if first == "":
					first = "table entry %d: godot %s, tools/memcard.py %s" % [i, str(g), str(w)]
	var entries := n
	var got := {}
	for sv in KFCard.saves(KFCard.emulator_cards()):
		got["%s/%d" % [sv["path"], int(sv["slot"])]] = sv
	for w in doc["saves"]:
		n += 1
		var key := "%s/%d" % [w["path"], int(w["slot"])]
		var sv: Dictionary = got.get(key, {})
		var why := ""
		if sv.is_empty():
			why = "not found"
		else:
			var data: PackedByteArray = sv["data"]
			var f := KFCard.restore(data.slice(KFCard.DATA_AT))
			var pos := [KFCard.num(f, "x", true), KFCard.num(f, "y", true), KFCard.num(f, "z", true)]
			if str(sv["title"]) != str(w["title"]):
				why = "title %s, not %s" % [sv["title"], w["title"]]
			elif KFCard.checksum(data) != int(w["sum"]) or bool(sv["valid"]) != bool(w["valid"]):
				why = "the sum %d, not %d" % [KFCard.checksum(data), int(w["sum"])]
			elif int(data[KFCard.DATA_AT]) != int(w["level"]) \
					or pos != (w["pos"] as Array).map(func(v): return int(v)):
				why = "level %d at %s" % [int(data[KFCard.DATA_AT]), str(pos)]
		if why != "":
			bad += 1
			if first == "":
				first = "%s: %s" % [key, why]
	# and each written again: read into the port (put, take_save), its state
	# gathered and serialised, byte for byte the buffer the game wrote; and
	# strewn copies of each, since the cards' saves hold zeroes where a field
	# swapped with another or dropped would hide (their light timers, the
	# poison, the view's roll)
	var rn := 0
	var rok := 0
	var sn := 0
	var sok := 0
	var keep := _globals()
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5C00
	var fields := []
	for sv in KFCard.saves(KFCard.emulator_cards()):
		if not bool(sv["valid"]):
			continue
		var data: PackedByteArray = sv["data"]
		var save := data.slice(KFCard.DATA_AT, KFCard.DATA_AT + KFCard.SUMMED)
		for k in 1 + SAVES_STREWN:
			var want := save.duplicate()
			if k > 0:
				_strew_save(want, rng)
			var g := _read_in(want)
			var wrote := PackedByteArray()
			wrote.resize(KFCard.SUMMED)
			KFCard.serialise(g, wrote)
			if k == 0:
				fields.append({"path": sv["path"], "slot": int(sv["slot"]), "data": data, "f": g})
			var off := -1
			for i in KFCard.SUMMED:
				if wrote[i] != want[i]:
					off = i
					break
			rn += int(k == 0)
			sn += int(k > 0)
			if off < 0:
				rok += int(k == 0)
				sok += int(k > 0)
			elif first == "":
				first = "%s/%d%s written again: +0x%x (%s) is 0x%x, the game's 0x%x" % [sv["path"], int(sv["slot"]),
					" strewn" if k > 0 else "", off, _save_field_at(off), wrote[off], want[off]]
	_put_globals(keep)
	var cw := _card_writes(fields)
	if first == "":
		first = str(cw[2])
	bad += rn - rok + sn - sok + int(cw[0]) - int(cw[1])
	n += rn + sn + int(cw[0])
	print("saves: %d of %d -- save_restore's %d entries as tools/memcard.py has them (the game's own writes them byte for byte), %d saves on the cards read alike, and %d of %d read into the port and written again byte for byte, %d of %d strewn copies of them; %d of %d files and card writes as save_write_slot writes them" % [
		n - bad, n, entries, (doc["saves"] as Array).size(), rok, rn, sok, sn, int(cw[1]), int(cw[0])])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# A save buffer read into the port -- save_restore's fields put (KFCard.put)
# and taken up by a player (take_save) -- and the port's state gathered
# again, for serialise to write into a zeroed buffer as save_write_slot does.
# @port check -- the port's read of a save, and what it would write of it
func _read_in(want: PackedByteArray) -> Dictionary:
	var f := KFCard.restore(want)
	KFCard.put(f)
	var pl = load("res://player.gd").new()
	pl.take_save(f)
	var g := KFCard.gathered(pl)
	pl.free()
	return g


# The whole file, and the card. Each save on the emulator's cards read into
# the port and its file written again (KFCard.file) as the card has it,
# header and all, but for the writer's stack (STACK_LEFT). And save_write_slot
# over cards (write_card): a blank one as the BIOS formats it, against an
# empty card of the emulator's; two new saves on it, taking slots 1 and 2 and
# the first free blocks; slot 1 written again in its own blocks; the
# emulator's card that has files rebuilt from them, every byte as the BIOS
# wrote it; and that card, whose files leave no three blocks -- a new save the
# card full, 2, and slot 3 written over, the other files as they were. Every
# directory frame's XOR whole, and every file written read back valid.
# [cases, good, the first difference].
# @port check -- KFCard.file, blank, put_file and write_card against the emulator's cards
func _card_writes(fields: Array) -> Array:
	var n := 0
	var ok := 0
	var first := ""
	var cards := []
	for p in KFCard.emulator_cards():
		var c := FileAccess.get_file_as_bytes(str(p))
		if c.size() == KFCard.CARD_SIZE:
			cards.append([str(p), c])
	for sv in fields:
		n += 1
		var data: PackedByteArray = sv["data"]
		var got := KFCard.file(sv["f"], int(sv["slot"]))
		var off := _differs(got, data.slice(0, KFCard.FILE_SIZE), KFCard.STACK_LEFT)
		if off < 0:
			ok += 1
		elif first == "":
			first = "%s/%d's file written again: +0x%x is 0x%x, the card's 0x%x" % [sv["path"], int(sv["slot"]),
				off, got[off] if off < got.size() else -1, data[off]]
	var steps := []
	var none := PackedByteArray()
	for c in cards:
		if KFCard.files(c[1]).is_empty():
			steps.append(["blank, as " + str(c[0]) + " is formatted", _differs(KFCard.blank(), c[1], []) < 0])
			continue
		# the card the BIOS wrote, rebuilt: its files put on a blank card in
		# the order of their first frames come out as the card, every byte
		var order := []
		for i in range(1, 16):
			if (c[1] as PackedByteArray).decode_u32(i * KFCard.FRAME) == KFCard.FIRST:
				order.append((c[1] as PackedByteArray).slice(i * KFCard.FRAME + 0xA, i * KFCard.FRAME + 0x1F).get_string_from_ascii())
		var fs0 := KFCard.files(c[1])
		var re := KFCard.blank()
		for name in order:
			KFCard.put_file(re, str(name), fs0.get(name, none))
		steps.append(["the files of " + str(c[0]) + " put on a blank card come out as the card", _differs(re, c[1], []) < 0])
	if fields.size() >= 2:
		var f1: Dictionary = fields[0]["f"]
		var f2: Dictionary = fields[1]["f"]
		var r := KFCard.write_card(KFCard.blank(), 0xFF, f1)
		var c1: PackedByteArray = r[2]
		steps.append(["a new save on a blank card is slot 1, in frames 1..3",
			int(r[0]) == 0 and int(r[1]) == 1 and _chain(c1, 1) == [1, 2, 3]
			and _differs(KFCard.files(c1).get(KFCard.NAME + "1", none), KFCard.file(f1, 1), []) < 0])
		r = KFCard.write_card(c1.duplicate(), 0xFF, f2)
		var c2: PackedByteArray = r[2]
		steps.append(["the next is slot 2, in frames 4..6", int(r[0]) == 0 and int(r[1]) == 2 and _chain(c2, 4) == [4, 5, 6]])
		r = KFCard.write_card(c2.duplicate(), 1, f2)
		var c3: PackedByteArray = r[2]
		steps.append(["slot 1 written again in its own frames, slot 2 as it was",
			int(r[0]) == 0 and int(r[1]) == 1 and _chain(c3, 1) == [1, 2, 3]
			and _differs(KFCard.files(c3).get(KFCard.NAME + "1", none), KFCard.file(f2, 1), []) < 0
			and _differs(KFCard.files(c3).get(KFCard.NAME + "2", none), KFCard.files(c2).get(KFCard.NAME + "2", none), []) < 0])
		for c in [c1, c2, c3]:
			steps.append(["every frame sealed, every save valid", _sealed(c) and _all_valid(c)])
		for c in cards:
			var fs := KFCard.files(c[1])
			if fs.size() < 5:
				continue
			r = KFCard.write_card((c[1] as PackedByteArray).duplicate(), 0xFF, f1)
			steps.append(["a new save on " + str(c[0]) + ", full, is 2", int(r[0]) == 2])
			r = KFCard.write_card((c[1] as PackedByteArray).duplicate(), 3, f1)
			var fs2 := KFCard.files(r[2])
			var same := true
			for name in fs:
				if name != KFCard.NAME + "3":
					same = same and _differs(fs2.get(name, none), fs[name], []) < 0
			steps.append(["slot 3 on " + str(c[0]) + " written over, the others as they were",
				int(r[0]) == 0 and int(r[1]) == 3 and same and _sealed(r[2])
				and _differs(fs2.get(KFCard.NAME + "3", none), KFCard.file(f1, 3), []) < 0])
	for s in steps:
		n += 1
		if bool(s[1]):
			ok += 1
		elif first == "":
			first = "the card: " + str(s[0])
	return [n, ok, first]


# @port check -- the first offset where two byte runs differ, outside the ranges given; -1 for none
func _differs(a: PackedByteArray, b: PackedByteArray, skip: Array) -> int:
	if a.size() != b.size():
		return mini(a.size(), b.size())
	for i in a.size():
		if a[i] != b[i]:
			var skipped := false
			for r in skip:
				skipped = skipped or (i >= int(r[0]) and i < int(r[1]))
			if not skipped:
				return i
	return -1


# @port check -- the frames of the file whose first frame is `f`, down its chain
func _chain(c: PackedByteArray, f: int) -> Array:
	var out := []
	var b := f - 1
	while b >= 0 and b < 15 and not out.has(b + 1):
		out.append(b + 1)
		b = c.decode_u16((b + 1) * KFCard.FRAME + 8)
	return out


# @port check -- every frame of the card's directory whole: its last byte the XOR of the others
func _sealed(c: PackedByteArray) -> bool:
	for f in 64:
		var x := 0
		for i in KFCard.FRAME - 1:
			x ^= int(c[f * KFCard.FRAME + i])
		if x != int(c[f * KFCard.FRAME + KFCard.FRAME - 1]):
			return false
	return true


# @port check -- every BASLUS-00255 file on the card believed, as save_load_slot believes it
func _all_valid(c: PackedByteArray) -> bool:
	var fs := KFCard.files(c)
	for name in fs:
		if str(name).begins_with(KFCard.NAME) and not KFCard.valid(fs[name]):
			return false
	return not fs.is_empty()


const SAVES_STREWN := 8
# What a strewn copy keeps as the save had it: the level it is in and the
# level states with their index (the port is put in that level, and the
# states are a heap that would not walk), what is in hand and the weapon
# (sound banks chosen by their ids), the control scheme (panel +7, +8: a
# preset chosen by each) -- each a value the game only ever has from a table
# -- and the spells' flags equip_weapon raises at load when story flag 39 or
# 45 is up (0x8002be9c), with those two flags.
const STREWN_KEPT := ["block", "area", "index", "in_hand", "weapon"]
const STREWN_SPELLS_KEPT := [0x36, 0x37, 0x38, 0x3A, 0x3C, 0x3E, 0x40, 0x42, 0x43, 0x44, 0x45, 0x46,
	0x47, 0x48, 0x49, 0x4A, 0x4B, 0x4C]


# Half the fields and blocks of a save buffer, each, strewn with bytes --
# the facing (pitch_facing's high half) under 0x1000, as the game wraps it
# (0x8002f738).
# @port check -- a save buffer with its fields strewn, for _saves' written-again copies
func _strew_save(buf: PackedByteArray, rng: RandomNumberGenerator) -> void:
	for x in KFCard.FIELDS:
		if x[3] in STREWN_KEPT or rng.randf() < 0.5:
			continue
		for i in int(x[1]):
			if x[3] == "panel" and (i == 7 or i == 8):
				continue
			buf[int(x[0]) + i] = rng.randi() & 0xFF
		if x[3] == "pitch_facing":
			buf[int(x[0]) + 3] &= 0x0F
	for x in KFCard.BLOCKS:
		if x[4] in STREWN_KEPT or rng.randf() < 0.5:
			continue
		for i in int(x[1]):
			if (x[4] == "flags" and (i == 39 or i == 45)) or (x[4] == "spells" and i in STREWN_SPELLS_KEPT):
				continue
			buf[int(x[0]) + i] = rng.randi() & 0xFF


# @port check -- the name of the field or block a save buffer's offset is in
func _save_field_at(off: int) -> String:
	for x in KFCard.FIELDS:
		if off >= int(x[0]) and off < int(x[0]) + int(x[1]):
			return "%s +%d" % [x[3], off - int(x[0])]
	for x in KFCard.BLOCKS:
		if off >= int(x[0]) and off < int(x[0]) + int(x[1]):
			return "%s +0x%x" % [x[4], off - int(x[0])]
	return "between them"


# What reading a save into the port changes, kept to be put back: the
# self-test goes on over the state it had.
# @port check -- the globals KFCard.put and take_save write
func _globals() -> Array:
	return [KFGame.block.duplicate(), KFGame.level, KFGame.shop0.duplicate(), KFGame.guide_require.duplicate(),
		KFGame.minutes, KFGame.sound.duplicate(), KFGame.display.duplicate(), KFTalk.flags.duplicate(),
		KFTalk.states.duplicate(true), KFLevelState.mem.duplicate(), KFLevelState.tables.duplicate(true),
		KFLevelState.left.duplicate(), KFLevelState.actor_parts.duplicate(true), KFLevelState.epoch,
		KFMap.seen.duplicate(), KFSeq.mem.duplicate(), KFCard.kept.duplicate(true), KFCard.loaded,
		KFPad.move_type, KFPad.action_type, KFGame.cursors.duplicate()]


# @port check -- _globals' state put back
func _put_globals(g: Array) -> void:
	KFGame.block = g[0]
	KFGame.level = g[1]
	KFGame.shop0 = g[2]
	KFGame.guide_require = g[3]
	KFGame.minutes = g[4]
	KFGame.sound = g[5]
	KFGame.display = g[6]
	KFTalk.flags = g[7]
	KFTalk.states = g[8]
	KFLevelState.mem = g[9]
	KFLevelState.tables = g[10]
	KFLevelState.left = g[11]
	KFLevelState.actor_parts = g[12]
	KFLevelState.epoch = g[13]
	KFMap.seen = g[14]
	KFSeq.mem = g[15]
	KFCard.kept = g[16]
	KFCard.loaded = g[17]
	KFPad.apply(int(g[18]), int(g[19]))
	KFGame.cursors = g[20]


# What a level remembers, levelstate.gd against tools/levelstate.py: every
# stream the self-test is given -- the snapshots', scrambled ones, the saves'
# -- read into the same actors, conversations and 396 slot opcodes, and every
# thing a creating opcode makes, the game's rand an LCG from 1 on both sides.
func _level_states() -> bool:
	if not FileAccess.file_exists("res://levelstatecheck.json"):
		print("level states: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://levelstatecheck.json"))
	var n := 0
	var ok := 0
	var mn := 0
	var mok := 0
	var first := ""
	var ints := func(a): return (a as Array).map(func(r): return (r as Array).map(func(v): return int(v)))
	for st in doc["streams"]:
		n += 1
		var d := KFLevelState.decode((st["hex"] as String).hex_decode())
		var same: bool = ints.call(d["actors"]) == ints.call(st["actors"]) \
			and ints.call(d["talks"]) == ints.call(st["talks"]) \
			and ints.call(d["slots"]) == ints.call(st["slots"])
		if same:
			ok += 1
		elif first == "":
			first = "%s: the stream read otherwise" % st["label"]
		var lcg := [1]
		var rand := func() -> int:
			lcg[0] = (int(lcg[0]) * 0x41C64E6D + 0x3039) & 0xFFFFFFFF
			return (int(lcg[0]) >> 16) & 0x7FFF
		var slots: Array = d["slots"]
		for s in slots.size():
			var row: Array = slots[s]
			if not KFLevelState.KINDS.has(int(row[0])):
				continue
			mn += 1
			var m := KFLevelState.made(row, rand)
			var w: Dictionary = (st["made"] as Dictionary).get(str(s), {})
			var pos = [m["pos"].x, m["pos"].y, m["pos"].z] if m.has("pos") else null
			var wpos = (w["pos"] as Array).map(func(v): return int(v)) if w.has("pos") else null
			if int(m["kind"]) == int(w.get("kind", -1)) and int(m["type"]) == int(w.get("type", -1)) \
					and (m["angles"] as Array) == (w.get("angles", []) as Array).map(func(v): return int(v)) \
					and int(m["state"]) == int(w.get("state", -1)) and int(m["lock"]) == int(w.get("lock", -1)) \
					and int(m["rest"]) == int(w.get("rest", -1)) and pos == wpos:
				mok += 1
			elif first == "":
				first = "%s slot %d: made %s, tools/levelstate.py %s" % [st["label"], s, str(m), str(w)]
	# the writer, over each state a snapshot holds and scrambled copies
	var wn := 0
	var wok := 0
	for w in doc.get("writes", []):
		wn += 1
		var pairs := []
		for a in w["actors"]:
			if int(a[1]) == 1:
				pairs.append([int(a[0]), int(a[2])])
		var got := KFLevelState.encode(pairs, ints.call(w["talks"]), _table(w["table"]))
		if got.hex_encode() == str(w["want"]):
			wok += 1
		elif first == "":
			first = "%s: written otherwise" % w["label"]
	# the reader over the table of a fresh load, and the objects written again
	var by := {}
	for st in doc["streams"]:
		by[str(st["label"])] = st
	var rn := 0
	var rok := 0
	for r in doc.get("reads", []):
		rn += 1
		var table := _table(r["before"])
		var lcg := [1]
		var rand := func() -> int:
			lcg[0] = (int(lcg[0]) * 0x41C64E6D + 0x3039) & 0xFFFFFFFF
			return (int(lcg[0]) >> 16) & 0x7FFF
		var d := KFLevelState.decode((by[str(r["label"])]["hex"] as String).hex_decode())
		KFLevelState.apply_table(table, d, (r["classes"] as Array).map(func(v): return int(v)), rand)
		var again := KFLevelState.encode([], [], table).slice(2)
		if table == _table(r["after"]) and again.hex_encode() == str(r["again"]):
			rok += 1
		elif first == "":
			first = "%s: the table after, or the objects written again, otherwise" % r["label"]
	print("level states: %d of %d streams read as tools/levelstate.py reads them (whose reader 90 of 90 runs of the game's hold), %d of %d things made alike; %d of %d states written as its writer writes them (84 of 84 the game's own), %d of %d tables read and written again alike" % [
		ok, n, mok, mn, wok, wn, rok, rn])
	var good := ok == n and mok == mn and wok == wn and rok == rn
	if not good:
		print("  first difference: " + first)
	return good


# A table as levelstatecheck.json has it: a row of ten for each slot, or null.
func _table(rows: Array) -> Array:
	var t := []
	for r in rows:
		t.append(null if r == null else (r as Array).map(func(v): return int(v)))
	return t


# The chests and object_give, loot.gd against tools/chests.py: the lid's 82
# frames from USE to rest -- a path seven lids in the snapshots lie on -- the
# big chest's, three of object_give's sequences: taken after the spin, put
# back, and taken mid-flight -- and Silviera's key on three pedestals.
func _chests() -> bool:
	if not FileAccess.file_exists("res://chestcheck.json"):
		print("chests: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://chestcheck.json"))
	var script = load("res://loot.gd")
	var n := 0
	var bad := 0
	var first := ""
	for which in ["lid", "big"]:
		var d := {"state": 0, "angles": [0, 0, 0], "spring": 0, "counter": 0, "lock": 0xFF}
		var c := {"present": 0, "free": 0}
		var mode := func(m: int, v: int) -> void:
			if m == 0:
				c["present"] = 0
				c["free"] = 0
			elif m == 1:
				c["present"] = v
			elif m == 2:
				c["free"] = 1
		var step: Callable = script.lid_step if which == "lid" else script.big_step
		step.call(d, mode)
		d["lock"] = 0xFE
		for want in doc[which]:
			step.call(d, mode)
			var a: int = int(d["angles"][0]) if which == "lid" else int(d["counter"])
			var got := [int(d["state"]), a, int(d["spring"]) if which == "lid" else 0, int(c["present"]), int(c["free"])]
			var w := []
			for v in want:
				w.append(int(v))
			n += 1
			if got != w:
				bad += 1
				if first == "":
					first = "%s frame %d: godot %s python %s" % [which, n, str(got), str(w)]
	var flights := 0
	for f in doc["flights"]:
		var args: Dictionary = f["args"]
		var r := {"pos": Vector3i(int(args["pos"][0]), int(args["pos"][1]), int(args["pos"][2])),
			"angles": [int(args["angles"][0]), int(args["angles"][1]), int(args["angles"][2])],
			"c": int(args["c"]), "e": int(args["e"]), "type": 0x33}
		var p := Vector3i(int(args["player"][0]), int(args["player"][1]), int(args["player"][2]))
		var g: Dictionary = script.give_start(r, p, int(args["pitch"]), int(args["facing"]), coll)
		g["take"] = bool(args["take"])
		var i := 0
		for want in f["frames"]:
			var pressed: bool = i == int(args["press"])
			script.give_step(g, 1 if bool(args["take"]) else 0, pressed)
			var q: Vector3i = r["pos"]
			var got := [q.x, q.y, q.z, int(r["angles"][0]), int(r["angles"][1]),
				int(r["angles"][2]), int(g["pitch"])]
			var w := []
			for v in want:
				w.append(int(v))
			n += 1
			if got != w:
				bad += 1
				if first == "":
					first = "flight %d frame %d: godot %s python %s" % [flights, i, str(got), str(w)]
			i += 1
		flights += 1
	var falls := 0
	for f in doc.get("falls", []):
		var o := {"op": int(f["op"]), "state": 0, "pos": Vector3i(0, -int(f["drop"]), 0),
			"angles": [0, 0, 0], "vel": int(f["vel"]), "rest": int(f["rest"])}
		var i := 0
		for want in f["frames"]:
			script.fall_step(o, 0)
			var q: Vector3i = o["pos"]
			var got := [int(o["state"]), q.y, int(o["vel"]), int(o["angles"][0]), int(o["angles"][1])]
			var w := []
			for v in want:
				w.append(int(v))
			n += 1
			if got != w:
				bad += 1
				if first == "":
					first = "fall %d frame %d: godot %s python %s" % [falls, i, str(got), str(w)]
			i += 1
		falls += 1
	var keys := 0
	for k in doc.get("keys", []):
		# [op, state, lock, key, result, lock after], on a chest's lock and on
		# a door's tail alike
		var want := [int(k[4]), int(k[5])]
		var chest := {"op": int(k[0]), "state": int(k[1]), "lock": int(k[2])}
		var door := {"op": int(k[0]), "state": int(k[1]), "tail": [int(k[2])]}
		var got_c := [script.key_test(chest, "lock", int(k[3])), int(chest["lock"])]
		var got_d := [script.key_test(door, "door", int(k[3])), int(door["tail"][0])]
		n += 2
		keys += 1
		for got in [got_c, got_d]:
			if got != want:
				bad += 1
				if first == "":
					first = "key case %s: godot %s python %s" % [str(k), str(got), str(want)]
	var peds := 0
	script.key_end[1] = -0x500                 # as GAME.EXE comes off the disc
	for pc in doc.get("pedestals", []):
		# a key put on a pedestal, its frames to rest, and the key
		# taken back: [state, count, the key's x, y, z, its +0x38 (the
		# pedestal's lock on the last), the gate's lock]
		var pd := {"slot": 108, "state": 0, "lock": int(pc["key"]), "ring": 0, "n": 0xFF,
			"x": int(pc["pos"][0]), "y": int(pc["pos"][1]), "z": int(pc["pos"][2]),
			"angles": (pc["angles"] as Array).map(func(v): return int(v)), "b0": 2,
			"tail": (pc["tail"] as Array).map(func(v): return int(v))}
		var gate := {"lock": 0xFC}
		var key := {"type": int(pc["key"]), "op": 0xFF, "lock": 0, "pos": Vector3i.ZERO,
			"angles": [0, 0, 0], "b0": 0, "b1": 0x80, "link": 0}
		var frames: Array = pc["frames"]
		for i in frames.size():
			var last := i == frames.size() - 1
			if last:
				key["type"] = 0xFF
			script.pedestal_step(pd, key, gate, coll, int(pc["level"]))
			var q: Vector3i = key["pos"]
			var got := [int(pd["state"]), int(pd["n"]), q.x, q.y, q.z,
				int(pd["lock"]) if last else int(key["lock"]), int(gate["lock"])]
			var w := []
			for v in frames[i]:
				w.append(int(v))
			n += 1
			if got != w:
				bad += 1
				if first == "":
					first = "pedestal %d frame %d: godot %s python %s" % [peds, i, str(got), str(w)]
		peds += 1
	script.key_end[1] = -0x500
	print("chests: %d of %d frames match tools/chests.py (the lid, the big chest, %d flights of object_give, %d falls, %d keys tried on locks twice over, %d pedestals)" % [n - bad, n, flights, falls, keys, peds])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# Orladin's seals and pedestals, loot.gd against tools/seals.py, which the
# game's own arms hold: a seal turned three ways, opened in play and opened
# before, to the thing bobbing; a pedestal three ways, the key down, the fade
# and gone.
func _seals() -> bool:
	if not FileAccess.file_exists("res://sealcheck.json"):
		print("seals: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://sealcheck.json"))
	var script = load("res://loot.gd")
	var ints := func(a: Array) -> Array: return a.map(func(v): return int(v))
	var rec := func(d: Dictionary) -> Dictionary:
		var t: Array = ints.call(d["tail"])
		var w := int(d["w40"])
		return {"slot": int(d["slot"]), "state": int(d["state"]), "lock": int(t[0]),
			"n": w & 0xFF, "base": w - 0x100000000 if w >= 0x80000000 else w,
			"b0": int(d["b0"]), "b2": int(d["b2"]), "b5": int(d["b5"]), "op": int(d["op"]),
			"type": int(d["type"]), "fade": int(d["fade"]),
			"pos": Vector3i(int(d["pos"][0]), int(d["pos"][1]), int(d["pos"][2])),
			"angles": ints.call(d["angles"]), "tail": t, "ring": int(t[1]),
			"link": w & 0xFFFF, "b1": 0x80}
	var n := 0
	var bad := 0
	var first := ""
	var seals := 0
	for c in doc["seals"]:
		var sd: Dictionary = rec.call(c["seal"])
		var a: Dictionary = rec.call(c["thing"])
		var b: Dictionary = rec.call(c["key"])
		var frames: Array = c["frames"]
		for f in frames.size():
			if f == int(c["opened_at"]):
				sd["lock"] = 0xFE
			if int(sd["op"]) == 0x17:
				script.seal_step(sd, a, b, coll)
			if int(a["op"]) == 0x10:
				script.bob_step(a, coll)
			var ap: Vector3i = a["pos"]
			var bp: Vector3i = b["pos"]
			var got := [int(sd["state"]), int(sd["n"]), int(sd["fade"]), int(sd["b0"]),
				int(sd["b2"]), int(sd["b5"]), int(a["b0"]), int(a["lock"]), int(a["op"]), ap.y,
				int(a["angles"][1]), int(a["base"]), bp.x, bp.y, bp.z, int(b["angles"][1]),
				int(b["b0"]), int(b["b2"]), int(b["b5"]), int(b["type"]), int(b["lock"])]
			n += 1
			if got != ints.call(frames[f]):
				bad += 1
				if first == "":
					first = "seal %d frame %d: godot %s python %s" % [seals, f, str(got), str(frames[f])]
		seals += 1
	var peds := 0
	for c in doc["pedestals"]:
		var pd: Dictionary = rec.call(c["pedestal"])
		var key: Dictionary = rec.call(c["key"])
		var gate := {"lock": 0xFC}
		var frames: Array = c["frames"]
		for f in frames.size():
			script.orladin_step(pd, key, gate, coll)
			var kp: Vector3i = key["pos"]
			var got := [int(pd["state"]), int(pd["n"]), int(pd["fade"]), int(pd["b2"]),
				int(pd["b5"]), int(pd["type"]), kp.x, kp.y, kp.z, int(key["angles"][0]),
				int(key["angles"][1]), int(key["angles"][2]), int(key["op"]), int(key["b0"]),
				int(key["b2"]), int(key["b5"]), int(key["type"]), int(key["lock"]),
				int(key["fade"]), int(key["link"]), int(gate["lock"])]
			n += 1
			if got != ints.call(frames[f]):
				bad += 1
				if first == "":
					first = "pedestal %d frame %d: godot %s python %s" % [peds, f, str(got), str(frames[f])]
		peds += 1
	print("seals: %d of %d frames match tools/seals.py (%d seals, %d of Orladin's pedestals)" % [
		n - bad, n, seals, peds])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# The screen's fade, game.gd against tools/fade.py (whose model the game's own
# screen_fade, screen_fade_draw and fade_frames hold): warp_to's three runs of
# fade_frames and the death's, frame by frame, and the quad's blend, depth
# and colour for every mode.
func _fades() -> bool:
	if not FileAccess.file_exists("res://fadecheck.json"):
		print("fades: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://fadecheck.json"))
	var n := 0
	var bad := 0
	var first := ""
	for r in d["frames"]:
		var a: Array = _ints(r["args"])
		var got: Array = KFGame.fade_frames(int(a[0]), int(a[1]), int(a[2]), int(a[3]))
		var want: Array = _ints(r["frames"])
		n += want.size()
		for i in want.size():
			if i >= got.size() or str(got[i]) != str(want[i]):
				bad += 1
				if first == "":
					first = "fade_frames%s frame %d: godot %s python %s" % [str(a), i,
						str(got[i]) if i < got.size() else "none", str(want[i])]
		if got.size() > want.size():
			bad += got.size() - want.size()
	for q in d["quads"]:
		var c := int(q["c"])
		var got := KFGame.fade_quad([int(q["mode"]), c, c, c])
		var want := [int(q["blend"]), int(q["depth"]), int(q["eight"])]
		var have := [-1, -1, int(q["eight"])] if got.is_empty() else [int(got["blend"]),
			1 if bool(got["over"]) else 0x40, int(got["eight"][0])]
		n += 1
		if have != want:
			bad += 1
			if first == "":
				first = "quad mode 0x%x colour %d: godot %s python %s" % [int(q["mode"]), c,
					str(have), str(want)]
	for pq in d.get("planes", []):
		var dd: Array = _ints(pq["depths"])
		var got: Array = KFGame.plane_quads(int(dd[0]), int(dd[1]), int(dd[2]))
		n += 1
		if JSON.stringify(_ints_deep(got)) != JSON.stringify(_ints_deep(pq["quads"])):
			bad += 1
			if first == "":
				first = "the planes' tints at %s: godot %s python %s" % [str(dd), str(got), str(pq["quads"])]
	print("fades: %d of %d frames, quads and the planes' tints match tools/fade.py (whose model the game's own holds)" % [
		n - bad, n])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# The game's sound calls, sound.gd against tools/sound.py (whose model the
# game's own sound_play and its callers hold): every routine with the world at
# random, the calls each makes to the library, in order.
func _sounds() -> bool:
	if not FileAccess.file_exists("res://soundcheck.json") or KFSound.records().is_empty():
		print("sounds: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://soundcheck.json"))
	var n := 0
	var bad := 0
	var keyed := 0
	var first := ""
	for c in d["cases"]:
		var banks := {}
		var bl: Array = c["banks"]
		for k in bl.size():
			banks[k] = int(bl[k])
		var seq: Array = _ints(c["rand"])
		var at := [0]
		var w := {"volume": int(c["volume"]), "banks": banks, "status": _ints(c["status"]),
			"listener": _ints(c["listener"]), "yaw": int(c["yaw"]), "coll": coll,
			"calls": [], "rand": func() -> int:
				at[0] += 1
				return int(seq[at[0] - 1])}
		var a: Array = _ints(c["args"])
		match String(c["name"]):
			"sound_play": KFSound.sound_play(w, a[0], a[1], a[2], a[3])
			"sound_play_2d": KFSound.sound_play_2d(w, a[0], a[1])
			"sound_play_3d": KFSound.sound_play_3d(w, a[0], a[1], a[3], a[4], a[5])
			"sound_cue_far": KFSound.cue_far(w, a[0], a[1], a[3], a[4], a[5])
			"sound_cue_at": KFSound.sound_cue_at(w, a[0], a[1], a[3])
			"object_sound": KFSound.object_sound(w, a[1], a[0])
			"landing_sound": KFSound.landing_sound(w, a[0])
			"ui_sound": KFSound.ui_sound(w, a[0])
			"actor_step_sound": KFSound.actor_step_sound(w, a[0], a[1], a[2], a[3])
		var want: Array = _ints(c["calls"])
		n += 1
		for x in want:
			if String(x[0]) == "key_on":
				keyed += 1
		if str(w["calls"]) != str(want):
			bad += 1
			if first == "":
				first = "%s%s: godot %s python %s" % [c["name"], str(a), str(w["calls"]), str(want)]
	print("sounds: %d of %d runs make the calls tools/sound.py does (whose model the game's own holds), %d keyed on" % [
		n - bad, n, keyed])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# libsnd's voices, libsnd.gd against tools/libsnd.py (whose model the library's
# own SsUtKeyOn and voice tick hold byte for byte): key-ons and ticks over
# every snapshot's banks, the library's state after each and what went to the SPU.
func _libsnd() -> bool:
	if not FileAccess.file_exists("res://libsndcheck.json"):
		print("libsnd: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://libsndcheck.json"))
	var pitch := PackedInt32Array(_ints(d["pitch"]))
	var n := 0
	var bad := 0
	var keyed := 0
	var first := ""
	for c in d["cases"]:
		var l := KFLibSnd.new()
		l.pitch_table = pitch
		var bk: Dictionary = d["snaps"][c["snap"]]
		for k in bk:
			var b: Dictionary = bk[k]
			var hdr: PackedByteArray = String(b["hdr"]).hex_decode()
			l.banks[int(k)] = {"limit": 0x80, "hdr": hdr,
				"prog": String(b["prog"]).hex_decode(), "tone": String(b["tone"]).hex_decode()}
			l.open[int(k)] = 1
		_libsnd_load(l, c["before"])
		var a: Array = _ints(c["args"])
		var ret := 0
		if c.has("rec"):
			l.scores[int(c["seq"])] = String(c["rec"]).hex_decode()
		if String(c["call"]) == "key_on":
			ret = l.key_on(a[0], a[1], a[2], a[3], a[4], a[5], a[6])
		elif String(c["call"]) == "vm_key_on":
			ret = l.vm_key_on(a[0], a[1], a[2], a[3], a[4], a[5])
		elif String(c["call"]) == "vm_key_off":
			ret = l.vm_key_off(a[0], a[1], a[2], a[3])
		elif String(c["call"]) == "vm_set_vol":
			ret = l.vm_set_vol(a[0], a[1], a[2], a[3], a[4])
		elif String(c["call"]) == "vm_seq_off":
			l.vm_seq_off(a[0])
		elif String(c["call"]) == "vm_seq_vol":
			ret = l.vm_seq_vol(a[0], a[1], a[2], a[3])
		else:
			l.voice_tick(a)
		var got := _libsnd_state(l)
		var want := _libsnd_state_of(c["after"])
		if c.has("rec_after"):
			got["rec"] = (l.scores[int(c["seq"])] as PackedByteArray).hex_encode()
			want["rec"] = String(c["rec_after"])
		n += 1
		if ret >= 0 and String(c["call"]) == "key_on" or ret > 0 and String(c["call"]) == "vm_key_on":
			keyed += 1
		var spu_want: Array = _ints(c["spu"])
		if ret != int(c["ret"]) or str(got) != str(want) or str(l.spu) != str(spu_want):
			bad += 1
			if first == "":
				var which := ""
				for key in want:
					if str(got[key]) != str(want[key]):
						which += " " + key
				first = "%s%s in %s: godot %d python %d, differ:%s, spu %s / %s" % [c["call"],
					str(a.slice(0, 7)), c["snap"], ret, int(c["ret"]), which,
					str(l.spu.slice(0, 4)), str(spu_want.slice(0, 4))]
	print("libsnd: %d of %d key-ons -- SsUtKeyOn's and a sequence's -- key-offs and ticks leave the library's state as tools/libsnd.py does (whose model the library's own holds byte for byte), %d keyed on" % [
		n - bad, n, keyed])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# libsnd's sequences opened, libsnd.gd's seq_open against tools/libsnd.py's
# (whose model the library's own SsSeqOpen holds byte for byte): the number,
# the open mask, both records and the messages, over every snapshot's records.
func _seqopen() -> bool:
	if not FileAccess.file_exists("res://libsndcheck.json"):
		print("seqopen: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://libsndcheck.json"))
	if not d.has("seqs"):
		print("seqopen: no cases to check against")
		return true
	var n := 0
	var ok := 0
	var opened := 0
	var first := ""
	for c in d["seqs"]:
		var l := KFLibSnd.new()
		l.scores = [String(c["before"][0]).hex_decode(), String(c["before"][1]).hex_decode()]
		l.seq_mask = int(c["mask"])
		l.tick_rate = int(c["rate"])
		l.seq_data = String(c["data"]).hex_decode()
		var ret := l.seq_open(KFLibSnd.SEQ_AT, int(c["vab"]))
		var got := [ret, l.seq_mask, (l.scores[0] as PackedByteArray).hex_encode(),
			(l.scores[1] as PackedByteArray).hex_encode(), l.said.size()]
		var want := [int(c["ret"]), int(c["mask_after"]), String(c["after"][0]),
			String(c["after"][1]), int(c["said"])]
		n += 1
		if str(got) == str(want):
			ok += 1
			opened += 1 if ret >= 0 else 0
		elif first == "":
			var at := ""
			for k in 2:
				var a: String = got[2 + k]
				var b: String = want[2 + k]
				for i in range(0, mini(a.length(), b.length()), 2):
					if at == "" and a.substr(i, 2) != b.substr(i, 2):
						at = "record %d +0x%x: %s, python %s" % [k, i / 2, a.substr(i, 2), b.substr(i, 2)]
			first = "vab %d, mask %d, rate %d: godot %s, python %s%s" % [int(c["vab"]), int(c["mask"]),
				int(c["rate"]), str([got[0], got[1], got[4]]), str([want[0], want[1], want[4]]),
				"" if at == "" else "; " + at]
	print("seqopen: %d of %d sequences opened as tools/libsnd.py opens them (whose model the library's own SsSeqOpen holds byte for byte), %d opened%s" % [
		ok, n, opened, "" if first == "" else "; first difference: " + first])
	return ok == n


# libsnd's sequences played, libsnd.gd's snd_play and its arms against
# tools/libsnd.py's (whose model the library's own holds byte for byte): the
# disc's 23 and the check's two with tempo events and with loops 2 and a
# pause, each past its end and round -- the record after and every call to
# the voice manager in order.
func _seqplay() -> bool:
	if not FileAccess.file_exists("res://libsndcheck.json"):
		print("seqplay: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://libsndcheck.json"))
	if not d.has("plays"):
		print("seqplay: no cases to check against")
		return true
	var pitch := PackedInt32Array(_ints(d["pitch"]))
	var n := 0
	var ok := 0
	var ticks := 0
	var first := ""
	for c in d["plays"]:
		var l := KFLibSnd.new()
		l.pitch_table = pitch
		var bk: Dictionary = d["snaps"][c["snap"]]
		for k in bk:
			var b: Dictionary = bk[k]
			l.banks[int(k)] = {"limit": 0x80, "hdr": String(b["hdr"]).hex_decode(),
				"prog": String(b["prog"]).hex_decode(), "tone": String(b["tone"]).hex_decode()}
			l.open[int(k)] = 1
		_libsnd_load(l, c["state"])
		l.scores = [String(c["before"]).hex_decode(), PackedByteArray()]
		l.scores[1].resize(KFLibSnd.SEQ_REC)
		l.seq_data = String(c["data"]).hex_decode()
		var loops := int(c["loops"])
		var seq := l.seq_open(KFLibSnd.SEQ_AT, int(c["vab"]))
		l.seq_play(seq, 1, loops)
		var r: PackedByteArray = l.scores[seq]
		var writes := 0
		for t in int(c["ticks"]):
			if loops != 0 and t == 40:
				l.seq_play(seq, 0, loops)
			if r.decode_u32(0x90) & 1:
				l.snd_play(seq, 0)
			writes += l.spu.size()
			l.spu.clear()
		ticks += int(c["ticks"])
		var got := _libsnd_state(l)
		var want := _libsnd_state_of(c["state_after"])
		var same: bool = r.hex_encode() == String(c["after"]) and str(got) == str(want) \
			and writes == int(c["spu"]) and str(l.vm) == str(c["vm"])
		n += 1
		if same:
			ok += 1
		elif first == "":
			var which := ""
			for key in want:
				if str(got[key]) != str(want[key]):
					which += " " + key
			first = "run %d: record %s, differ:%s, chip writes %d / %d" % [n - 1,
				"alike" if r.hex_encode() == String(c["after"]) else "UNLIKE", which, writes,
				int(c["spu"])]
	print("seqplay: %d of %d sequences played as tools/libsnd.py plays them (whose model the library's own holds byte for byte), the voice manager its own: %d ticks, the record and the voices, registers, masks and call record after%s" % [
		ok, n, ticks, "" if first == "" else "; first difference: " + first])
	return ok == n


# libsnd's whole tick as the game plays its music, libsnd.gd's tick against
# tools/libsnd.py's snd_tick (whose model the library's own whole tick holds
# byte for byte): each of the 23 opened and played with its snapshot's
# banks and voices, the tick every tick, SsSeqSetVol once, SsSeqStop and
# SsSeqClose before the end -- the state, both records and the open mask
# after, and every write to the chip.
func _seqtick() -> bool:
	if not FileAccess.file_exists("res://libsndcheck.json"):
		print("seqtick: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://libsndcheck.json"))
	if not d.has("ticked"):
		print("seqtick: no cases to check against")
		return true
	var pitch := PackedInt32Array(_ints(d["pitch"]))
	var zeros := []
	zeros.resize(24)
	zeros.fill(0)
	var n := 0
	var ok := 0
	var ticks := 0
	var first := ""
	for c in d["ticked"]:
		var l := KFLibSnd.new()
		l.pitch_table = pitch
		var bk: Dictionary = d["snaps"][c["snap"]]
		for k in bk:
			var b: Dictionary = bk[k]
			l.banks[int(k)] = {"limit": 0x80, "hdr": String(b["hdr"]).hex_decode(),
				"prog": String(b["prog"]).hex_decode(), "tone": String(b["tone"]).hex_decode()}
			l.open[int(k)] = 1
		_libsnd_load(l, c["state"])
		l.scores = [String(c["recs"][0]).hex_decode(), String(c["recs"][1]).hex_decode()]
		l.seq_data = String(c["data"]).hex_decode()
		l.busy = 0
		var seq := l.seq_open(KFLibSnd.SEQ_AT, int(c["vab"]))
		l.seq_play(seq, 1, 0)
		var ev: Array = c["events"]
		var writes := []
		for t in int(c["ticks"]):
			for e in ev:
				if int(e[1]) != t:
					continue
				match String(e[0]):
					"pause":
						l.seq_pause(seq)
					"replay":
						l.seq_replay(seq)
					"vol":
						l.seq_set_vol(seq, int(e[2]), int(e[3]))
					"stop":
						l.seq_stop(seq)
					"close":
						l.seq_close(seq)
			l.tick(zeros)
			writes.append_array(l.spu)
			l.spu.clear()
		ticks += int(c["ticks"])
		var got := _libsnd_state(l)
		var want := _libsnd_state_of(c["state_after"])
		var recs := [(l.scores[0] as PackedByteArray).hex_encode(), (l.scores[1] as PackedByteArray).hex_encode()]
		var spu_want: Array = _ints(c["spu"])
		var same: bool = str(got) == str(want) and str(recs) == str(c["recs_after"]) \
			and l.seq_mask == int(c["mask_after"]) and str(writes) == str(spu_want)
		n += 1
		if same:
			ok += 1
		elif first == "":
			var which := ""
			for key in want:
				if str(got[key]) != str(want[key]):
					which += " " + key
			first = "sequence %d: differ:%s, records %s, mask %d / %d, chip writes %d / %d" % [n - 1, which,
				"alike" if str(recs) == str(c["recs_after"]) else "UNLIKE", l.seq_mask,
				int(c["mask_after"]), writes.size(), spu_want.size()]
	print("seqtick: %d of %d sequences ticked as tools/libsnd.py's snd_tick ticks them (whose model the library's own holds byte for byte): %d ticks, a pause and a replay, SsSeqSetVol, SsSeqStop and SsSeqClose among them, the state, records and mask after and every write to the chip%s" % [
		ok, n, ticks, "" if first == "" else "; first difference: " + first])
	return ok == n


# @port check -- a case's state into a KFLibSnd
func _libsnd_load(l: KFLibSnd, st: Dictionary) -> void:
	l.voice = String(st["voice"]).hex_decode()
	l.regs = String(st["regs"]).hex_decode()
	l.dirty = String(st["dirty"]).hex_decode()
	l.masks = PackedInt64Array(_ints(st["masks"]))
	l.mask_at = int(st["mask_at"])
	l.cur = String(st["cur"]).hex_decode()
	l.kon = _ints(st["kon"])
	l.koff = _ints(st["koff"])
	l.rev = _ints(st["rev"])
	l.busy = int(st["busy"])
	l.mono = int(st["mono"])
	l.adsr2_add = int(st["adsr2_add"])
	l.progs_max = int(st["progs_max"])
	l.in_use = int(st["in_use"])
	l.hold = int(st["hold"])
	if st.has("bank"):
		l.bank = int(st["bank"])


# @port check -- a KFLibSnd's state as the cases keep it
func _libsnd_state(l: KFLibSnd) -> Dictionary:
	return {"voice": l.voice.hex_encode(), "regs": l.regs.hex_encode(),
		"dirty": l.dirty.hex_encode(), "masks": Array(l.masks), "mask_at": l.mask_at,
		"cur": l.cur.hex_encode(), "kon": l.kon, "koff": l.koff, "rev": l.rev,
		"busy": l.busy}


# @port check -- a case's state as _libsnd_state gives it
func _libsnd_state_of(st: Dictionary) -> Dictionary:
	return {"voice": st["voice"], "regs": st["regs"], "dirty": st["dirty"],
		"masks": _ints(st["masks"]), "mask_at": int(st["mask_at"]), "cur": st["cur"],
		"kon": _ints(st["kon"]), "koff": _ints(st["koff"]), "rev": _ints(st["rev"]),
		"busy": int(st["busy"])}


# The chip's envelope, spu.gd against tools/spu.py's sample-by-sample
# reference (psx-spx's, not the game's: the chip has no code to read): the
# banks' own ADSR words and random ones, keyed off somewhere or never, ENVX
# after every vertical blank.
func _spu() -> bool:
	if not FileAccess.file_exists("res://spucheck.json"):
		print("the chip: no cases to check against")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://spucheck.json"))
	var s := KFSpu.new()
	var n := 0
	var bad := 0
	var blanks := 0
	var first := ""
	for c in d["cases"]:
		var a: Array = _ints(c["adsr"])
		var want: Array = _ints(c["envx"])
		var mean := []
		var got := s.envelope_run(a[0], a[1], want.size(), int(c["off"]), mean)
		n += 1
		blanks += want.size()
		if str(got) != str(want):
			bad += 1
			if first == "":
				var i := 0
				while i < want.size() and int(got[i]) == int(want[i]):
					i += 1
				first = "adsr %x %x off %d: blank %d godot %s python %s" % [a[0], a[1],
					int(c["off"]), i, str(got.slice(i, i + 4)), str(want.slice(i, i + 4))]
		elif str(mean) != str(_ints(c["under"])):
			bad += 1
			if first == "":
				first = "adsr %x %x off %d, the levels under each blank: godot %s python %s" % [a[0], a[1],
					int(c["off"]), str(mean.slice(0, 6)), str(_ints(c["under"]).slice(0, 6))]
	s.free()
	print("the chip: %d of %d envelopes, %d blanks, as tools/spu.py's sample by sample, and what its voices are given for each" % [
		n - bad, n, blanks])
	var sound = JSON.parse_string(FileAccess.get_file_as_string("res://sound.json"))
	var rooms := 0
	var heard := 0
	var took := 0
	for c in d.get("reverb", []):
		var r := KFReverb.new()
		for x in sound["reverb"][c["exe"]]:
			r.write(int(x[0]), int(x[1]))
		r.at = int(c["at"])
		r.lead = int(c["lead"])
		var src := PackedInt32Array(c["in"])
		var got := PackedInt32Array()
		var t0 := Time.get_ticks_usec()
		var i := 0
		while i < src.size():
			var most := mini(2 * (1 + (i * 7) % 700), src.size() - i)
			got.append_array(r.run(src.slice(i, i + most)))
			i += most
		took += Time.get_ticks_usec() - t0
		heard += src.size() / 2
		var sum := 0
		for j in r.area.size():
			sum += (j + 1) * r.area[j]
		if got == PackedInt32Array(c["out"]) and [r.at, sum & 0x7FFFFFFF] == _ints(c["end"]):
			rooms += 1
		else:
			bad += 1
			if first == "":
				var k := 0
				while k < got.size() and got[k] == int(c["out"][k]):
					k += 1
				first = "%s's room: at %d of %d godot %s python %s" % [c["exe"], k, got.size(),
					str(got.slice(k, k + 4)), str(c["out"].slice(k, k + 4))]
		r.free()
	print("the chip's reverb: %d of %d runs, %d samples, as tools/spu.py's; a second of it takes %d ms" % [
		rooms, d.get("reverb", []).size(), heard, took * 22.05 / maxi(heard, 1)])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# A crossing's carry_over and the next world's _arrive, player.gd against
# itself: every field of CARRIED set to a value of its own, carried over, and
# found again in a new player, untouched by what the old one does after.
func _carry() -> bool:
	var script = load("res://player.gd")
	var a = script.new()
	var b = script.new()
	var want := {}
	var k := 0
	for n in script.CARRIED:
		k += 1
		var v = a.get(n)
		if v is Array:
			v = (v as Array).map(func(x): return int(x) + k if (x is int) else x)
		elif v is Dictionary:
			var d: Dictionary = (v as Dictionary).duplicate(true)
			for key in d:
				if d[key] is int:
					d[key] = int(d[key]) + k
			v = d
		elif v is int:
			v = int(v) + 3 * k + 1
		elif v is Vector3i:
			v = Vector3i(k, -k, 2 * k)
		elif v is KFItems:
			v = KFItems.new()
			(v as KFItems).a[0x68] = k
		a.set(n, v)
		want[n] = v.duplicate(true) if v is Array or v is Dictionary else v
	a.carry_over(Vector3i(0x1F000, -0x3C00, 0x4000))
	(a.tilt as Array)[0] = 999                  # the old world going on
	(a.character as Dictionary)["exp"] = -1
	b._arrive(script.arrive)
	script.arrive = null
	var ok := 0
	var first := ""
	for n in script.CARRIED:
		var got = b.get(n)
		var same: bool = got == want[n] if got is KFItems else str(got) == str(want[n])
		if same:
			ok += 1
		elif first == "":
			first = "%s: %s, carried %s" % [n, str(got), str(want[n])]
	var placed: bool = b.gx == 0x1F000 and b.gy == -0x3C00 and b.gz == 0x4000
	a.free()
	b.free()
	var n_all: int = script.CARRIED.size()
	print("carry-over: %d of %d fields of the player's block carried across a crossing%s" % [
		ok, n_all, ", and the place" if placed else "; the place NOT"])
	if first != "":
		print("  first difference: " + first)
	return ok == n_all and placed


# script_interpreter's calls, talk.gd against tools/talk.py: for each of
# level 0's talkers, eight calls under two ways of closing the lines -- with
# USE but each sixth, and never -- the lines shown, the hooks called, the pc,
# the retry flag and why each call ended.
func _conversations() -> bool:
	if not FileAccess.file_exists("res://talkcheck.json"):
		print("conversations: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://talkcheck.json"))
	var lv := int(doc.get("level", 0))           # the level the cases were cut for
	var n := 0
	var bad := 0
	var first := ""
	for case in doc["cases"]:
		var ent := int(case["entity"])
		var sc := KFTalk.script_for(lv, ent)
		if sc.is_empty():
			continue
		KFTalk.states.erase("%d/%d" % [lv, ent])
		KFTalk.flags.fill(0)
		KFTalk.speaker = -1
		var pattern: Array = case["pattern"]
		var k := 0
		for want in case["calls"]:
			var c := KFTalk.begin(lv, ent, sc, int(sc["kind"]))
			var shown := []
			while true:
				var e := KFTalk.advance(c)
				if e < 0:
					break
				shown.append(e)
				KFTalk.closed(c, bool(pattern[k % pattern.size()]))
				k += 1
			var got := [shown, c["hooks"], int(c["st"]["pc"]), int(c["st"]["retry"]), c["why"]]
			var w := [[], [], int(want[2]), int(want[3]), str(want[4])]
			for v in want[0]:
				w[0].append(int(v))
			for v in want[1]:
				w[1].append(int(v))
			n += 1
			if str(got) != str(w):
				bad += 1
				if first == "":
					first = "entity %d: godot %s python %s" % [ent, str(got), str(w)]
	print("conversations: %d of %d calls match tools/talk.py" % [n - bad, n])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# The menus' drawing, menu.gd against tools/ui.py -- which reproduces the
# game's own frames of the "use item" screen: the screens' primitive lists,
# position, UV, CLUT, page, colour, depth and order, for a few states.
func _menus() -> bool:
	if not FileAccess.file_exists("res://ui.json"):
		print("menus: no cases to check against")
		return true
	if not KFMenu.load_data():
		print("menus: ui.json does not read")
		return false
	var n := 0
	var bad := 0
	var runs := 0
	var runs_bad := 0
	var schemes := 0
	var schemes_bad := 0
	var first := ""
	for case in KFMenu.data["cases"]:
		var lk := {"box": 0x78, "text": 0x80, "shadow": 0x30, "pulse": int(case["pulse"]),
			"confirm": 3, "cancel": 1, "semi": 1, "bright": 0x80,
			"pulse2": int(case.get("pulse2", 0))}
		var o := {}
		match str(case["screen"]):
			"use_item":
				var inv := PackedByteArray()
				inv.resize(150)
				for key in case["inventory"]:
					inv[int(key)] = int(case["inventory"][key])
				KFMenu.panel(o, lk, KFMenu.use_item_list(inv, int(case["sel"])), 1)
			"prompt":
				KFMenu.options(o, lk, int(case["sel"]))
			"menu":
				KFMenu.menu_page(o, lk, 0, 6, int(case["sel"]))
			"main":
				KFMenu.status_page(o, lk, case["status"])
				KFMenu.menu_page(o, lk, 0, 6, int(case["sel"]))
			"equip":
				KFMenu.panel(o, lk, KFMenu.equipment_list(case["equip"], int(case["sel"])), 3)
			"ratings":
				KFMenu.ratings_page(o, lk, case["offense"], case["defense"])
			"page":
				KFMenu.menu_page(o, lk, int(case["page"]), int(case["n"]), int(case["sel"]))
			"panel":
				# any list in any mode 0..0x12 (tools/ui.py any_panel_list)
				var pl: Dictionary = case["list"]
				var sl := {}
				for key in pl:
					var v = pl[key]
					if v is Array:
						sl[key] = (v as Array).map(func(x): return (x as Array).map(func(y): return int(y)) if x is Array else int(x))
					else:
						sl[key] = int(v)
				KFMenu.panel(o, lk, sl, int(case["mode"]))
			"prompt_frame":
				# ui_prompt's frame for every kind 0..0xc (tools/ui.py prompt_frame,
				# which the game's own holds, prompt_check)
				var pl: Dictionary = case["list"]
				var sl := {}
				for key in pl:
					var v = pl[key]
					if v is Array:
						sl[key] = (v as Array).map(func(x): return (x as Array).map(func(y): return int(y)) if x is Array else int(x))
					else:
						sl[key] = int(v)
				KFMenu.prompt_frame(o, lk, sl, int(case["kind"]), int(case["mode"]), int(case["sel"]))
			"magic_list", "button_list":
				var table := (case["table"] as String).hex_decode()
				var sl := {}
				var mode := 4
				if str(case["screen"]) == "magic_list":
					sl = KFMenu.magic_list(table, case["equip"])
				else:
					var inv := PackedByteArray()
					inv.resize(150)
					for key in case["inventory"]:
						inv[int(key)] = int(case["inventory"][key])
					sl = KFMenu.button_list(inv, table, case["equip"])
					mode = 0x10
				if int(sl["sel"]) != int(case["sel"]):
					print("  %s: the selection %d, python's %d" % [case["screen"], int(sl["sel"]), int(case["sel"])])
				if case["prompt"] == null:
					KFMenu.panel(o, lk, sl, mode)
				else:
					KFMenu.panel(o, lk, sl, mode | 0x8000)
					KFMenu.options(o, lk, int(case["prompt"]))
			"use_magic":
				var sl := KFMenu.use_magic_list((case["table"] as String).hex_decode(),
					int(case["cursor"]))
				if int(sl["sel"]) != int(case["sel"]):
					print("  use_magic: the selection %d, python's %d" % [int(sl["sel"]), int(case["sel"])])
				if case["prompt"] == null:
					KFMenu.panel(o, lk, sl, 2)
				else:
					KFMenu.panel(o, lk, sl, 2 | 0x8000)
					KFMenu.options(o, lk, int(case["prompt"]))
			"storage":
				var inv := PackedByteArray()
				inv.resize(150)
				for key in case["inventory"]:
					inv[int(key)] = int(case["inventory"][key])
				var sl := KFMenu.storage_list(int(case["which"]), inv, case["equip"], int(case["cursor"]))
				sl["qty"] = int(case["qty"])
				if int(sl["sel"]) != int(case["sel"]):
					print("  storage: the selection %d, python's %d" % [int(sl["sel"]), int(case["sel"])])
				if case["prompt"] == null:
					KFMenu.panel(o, lk, sl, 7)
				else:
					KFMenu.panel(o, lk, sl, 7 | 0x8000)
					KFMenu.options(o, lk, int(case["prompt"]),
						KFMenu.MOVE_WORD if int(case["which"]) == 1 else KFMenu.STORE_WORD)
			"options":
				KFMenu.options_page(o, lk, int(case["action"]), int(case["move"]), int(case["row"]))
			"display":
				if int(case["semi"]) == 0:
					lk.merge(KFMenu.panel_look(0, int(lk["bright"])), true)
					lk["semi"] = 0
				KFMenu.display_page(o, lk, case["values"], int(case["row"]))
			"sound":
				KFMenu.sound_page(o, lk, case["values"], int(case["row"]))
			"quit":
				KFMenu.quit_page(o, lk, int(case["sel"]))
			"load":
				var sv := []
				for pair in case["saves"]:
					sv.append({"slot": int(pair[0]), "data": (pair[1] as String).hex_decode()})
				var sl := KFMenu.load_list(sv)
				if case["prompt"] == null:
					KFMenu.panel(o, lk, sl, 8)
				else:
					KFMenu.panel(o, lk, sl, 8 | 0x8000)
					var one: Array = KFMenu.rec("0x8007e778")
					var two: Array = KFMenu.rec("0x8007e794")
					KFMenu.answers(o, lk, [int(one[0]), int(one[1]), KFMenu.YES_WORD],
						[int(two[0]), int(two[1]), KFMenu.NO_WORD], int(case["prompt"]))
			"shop":
				var inv := PackedByteArray(case["inventory"])
				var stocks := PackedByteArray(KFMenu.data["shops"]["stock"])
				var sh := int(case["shop"])
				var sl := KFMenu.shop_buy_list(sh, stocks.slice(150 * sh, 150 * sh + 150), inv,
					int(case["gold"])) if bool(case["buy"]) \
					else KFMenu.shop_sell_list(sh, inv, case["equip"], int(case["gold"]), 1)
				sl["qty"] = int(case["qty"])
				if int(sl["sel"]) != int(case["sel"]):
					print("  shop %d: the selection %d, python's %d" % [sh, int(sl["sel"]), int(case["sel"])])
				if case["prompt"] == null:
					KFMenu.panel(o, lk, sl, KFMenu.shop_mode(sl))
				else:
					KFMenu.panel(o, lk, sl, KFMenu.shop_mode(sl) | 0x8000)
					var one: Array = KFMenu.rec("0x8007e778")
					var two: Array = KFMenu.rec("0x8007e794")
					KFMenu.answers(o, lk, [int(one[0]), int(one[1]), KFMenu.YES_WORD],
						[int(two[0]), int(two[1]), KFMenu.NO_WORD], int(case["prompt"]))
			"shop_runs":
				# pad words through shop_press, against tools/ui.py's
				var stocks := PackedByteArray(KFMenu.data["shops"]["stock"])
				for r in case["runs"]:
					runs += 1
					var sh := int(r["shop"])
					var inv := PackedByteArray(r["start"]["inv"])
					var stock0 := PackedByteArray(r["start"]["stock0"])
					var gold := int(r["start"]["gold"])
					var sl := KFMenu.shop_buy_list(sh, stock0 if sh == 0 else stocks.slice(150 * sh, 150 * sh + 150),
						inv, gold) if bool(r["buy"]) \
						else KFMenu.shop_sell_list(sh, inv, case["equip"], gold, 2)
					var used := 0
					var end := -0x63
					KFMenu.heard.clear()
					for press in r["presses"]:
						used += 1
						end = KFMenu.shop_press(sl, int(press), inv, stock0, 0x40, 0x20)
						if end != -0x63:
							break
					if not (used == int(r["used"]) and end == int(r["end"]) and int(sl["gold"]) == int(r["gold"])
							and int(sl["sel"]) == int(r["sel"]) and inv == PackedByteArray(r["inv"])
							and stock0 == PackedByteArray(r["stock0"])
							and str(KFMenu.heard) == str(_ints(r["heard"]))):
						runs_bad += 1
						if first == "":
							first = "shop run %s: godot end %d used %d gold %d" % [str(r["presses"]), end, used, int(sl["gold"])]
			"inn":
				KFMenu.inn_page(o, lk, int(case["inn"]), int(case["sel"]), int(case["gold"]))
			"inn_runs":
				for r in case["runs"]:
					runs += 1
					var st := {"n": int(r["start"]["n"]), "sel": 0, "gold": int(r["start"]["gold"])}
					var used := 0
					var ans := -0x63
					KFMenu.heard.clear()
					for press in r["presses"]:
						used += 1
						ans = KFMenu.inn_press(st, int(press), 0x40, 0x20)
						if ans != -0x63:
							break
					if not (used == int(r["used"]) and ans == int(r["answer"]) and
							int(st["gold"]) == int(r["end"]["gold"]) and int(st["sel"]) == int(r["end"]["sel"])
							and str(KFMenu.heard) == str(_ints(r["heard"]))):
						runs_bad += 1
						if first == "":
							first = "inn run %s: godot %d %d" % [str(r["presses"]), used, ans]
				for h in case["heals"]:
					runs += 1
					var got := KFTalk.night(int(h[0]), int(h[1]), int(h[2]), int(h[3]), int(h[4]), int(h[5]))
					if int(got[0]) != int(h[6][0]) or int(got[1]) != int(h[6][1]):
						runs_bad += 1
						if first == "":
							first = "night %s: godot %s" % [str(h), str(got)]
			"guide":
				var inv := PackedByteArray(case["inventory"])
				var gl := KFMenu.use_item_list(inv, 0)
				var entry := KFMenu.guide_entry(int(case["kind"]), int(case["id"]), int(case["wis"]),
					PackedByteArray(KFMenu.data["guide_require"]))
				if entry != int(case["entry"]):
					print("  guide: page %d, python's %d" % [entry, int(case["entry"])])
					bad += 1
				KFMenu.guide_frame(o, lk, gl, entry)
				for depth in o:
					for q in o[depth]:
						(q as Dictionary).erase("image")
			"box":
				KFMenu.message_box(o, lk, int(case["title"]), case["lines"], 0x46, 0x57, 0xB2, 0x42,
					int(case["legend"]))
			"display_runs":
				# pad words through display_press, and the colours of panel_colours,
				# against tools/ui.py's
				for r in case["runs"]:
					runs += 1
					if str(r.get("kind", "")) == "quit":
						var sel := 1
						var used := 0
						var ans = null
						KFMenu.heard.clear()
						for press in r["presses"]:
							used += 1
							var q := KFMenu.quit_press(sel, int(press), 0x40, 0x20)
							sel = int(q[0])
							ans = q[1]
							if ans != null:
								break
						if not (used == int(r["used"]) and sel == int(r["sel"]) and int(ans) == int(r["answer"])
								and str(KFMenu.heard) == str(_ints(r["heard"]))):
							runs_bad += 1
							if first == "":
								first = "QUIT GAME run %s: godot %d %d %s" % [str(r["presses"]), used, sel, str(ans)]
						continue
					var st := {"values": (r["start"]["values"] as Array).map(func(v): return int(v)),
						"row": 0}
					var used := 0
					var left := false
					KFMenu.heard.clear()
					for press in r["presses"]:
						used += 1
						var gone: bool = KFMenu.sound_press(st, int(press), 0x20) \
							if str(r.get("kind", "")) == "sound" \
							else KFMenu.display_press(st, int(press), 0x40, 0x20)
						if gone:
							left = true
							break
					var want: Array = (r["end"]["values"] as Array).map(func(v): return int(v))
					if not (left == bool(r["left"]) and used == int(r["used"])
							and st["values"] == want and int(st["row"]) == int(r["end"]["row"])
							and str(KFMenu.heard) == str(_ints(r["heard"]))):
						runs_bad += 1
						if first == "":
							first = "OPTION 2 run %s: godot %s, python %s" % [str(r["presses"]),
								str(st), str(r["end"])]
				for l in case["looks"]:
					runs += 1
					var got := KFMenu.panel_look(int(l[0]), int(l[1]))
					if int(got["box"]) != int(l[2]["box"]) or int(got["text"]) != int(l[2]["text"]) \
							or int(got["shadow"]) != int(l[2]["shadow"]):
						runs_bad += 1
						if first == "":
							first = "panel_look %s: godot %s" % [str(l), str(got)]
			"options_runs":
				# pad words through button_config_press, against tools/ui.py's
				for r in case["runs"]:
					runs += 1
					var st := {"action": int(r["start"]["action"]), "move": int(r["start"]["move"]),
						"row": int(r["start"]["row"])}
					var used := 0
					var left := false
					KFMenu.heard.clear()
					for press in r["presses"]:
						used += 1
						if KFMenu.button_config_press(st, int(press), 0x20):
							left = true
							break
					if not (left == bool(r["left"]) and used == int(r["used"])
							and int(st["action"]) == int(r["end"]["action"])
							and int(st["move"]) == int(r["end"]["move"])
							and int(st["row"]) == int(r["end"]["row"])
							and str(KFMenu.heard) == str(_ints(r["heard"]))):
						runs_bad += 1
						if first == "":
							first = "button config run %s: godot %s, python %s" % [
								str(r["presses"]), str(st), str(r["end"])]
			"schemes":
				# KFPad.apply against the game's own apply_control_scheme
				for sc in case["schemes"]:
					schemes += 1
					KFPad.apply(int(sc["move"]), int(sc["action"]))
					if sc.has("menu") and Array(KFPad.menu_buttons) != sc["menu"].map(func(v): return int(v)):
						schemes_bad += 1
						if first == "":
							first = "control scheme %d's menu buttons: godot %s, the game %s" % [
								int(sc["action"]), str(KFPad.menu_buttons), str(sc["menu"])]
					if Array(KFPad.binding) != sc["slots"].map(func(v): return int(v)):
						schemes_bad += 1
						if first == "":
							first = "control scheme move %d action %d: godot %s, the game %s" % [
								int(sc["move"]), int(sc["action"]), str(KFPad.binding), str(sc["slots"])]
				KFPad.apply()
			"storage_runs":
				# pad words through storage_press, against tools/ui.py storage_run
				for r in case["runs"]:
					runs += 1
					var ia := PackedByteArray(case["inventory_a"])
					var ib := PackedByteArray(case["inventory_b"])
					var which := int(r["which"])
					var sl := KFMenu.storage_list(which, ib if which == 1 else ia, case["equip"],
						int(r["cursor"]))
					var end := -0x63
					var used := 0
					KFMenu.heard.clear()
					for press in r["presses"]:
						used += 1
						end = KFMenu.storage_press(sl, int(press), ia, ib, 0x40, 0x20)
						if end != -0x63:
							break
					var same: bool = end == int(r["end"]) and used == int(r["used"]) \
						and int(sl["qty"]) == int(r["qty"]) and int(sl["sel"]) == int(r["sel"]) \
						and ia == PackedByteArray(r["inventory_a"]) and ib == PackedByteArray(r["inventory_b"]) \
						and str(KFMenu.heard) == str(_ints(r["heard"]))
					if not same:
						runs_bad += 1
						if first == "":
							first = "storage run %s: godot end %d used %d qty %d sel %d, python %s" % [
								str(r["presses"]), end, used, int(sl["qty"]), int(sl["sel"]),
								str([r["end"], r["used"], r["qty"], r["sel"]])]
			"guide_runs":
				# the guide's guide_open and guide_press, against tools/ui.py guide_run
				for r in case["runs"]:
					runs += 1
					var req := PackedByteArray()
					req.resize(150)
					req[int(r["ident"])] = int(r["byte"])
					KFMenu.heard.clear()
					var entry := KFMenu.guide_open(int(r["kind"]), int(r["ident"]), int(r["wis"]), req)
					var used := 0
					var left := false
					for press in r["presses"]:
						used += 1
						if KFMenu.guide_press(int(press), 0x20):
							left = true
							break
					var same: bool = entry == int(r["entry"]) and used == int(r["used"]) \
						and left == bool(r["left"]) and int(req[int(r["ident"])]) == int(r["after"]) \
						and str(KFMenu.heard) == str(_ints(r["heard"]))
					if not same:
						runs_bad += 1
						if first == "":
							first = "guide run kind %d id %d: godot entry %d used %d heard %s, python %s" % [
								int(r["kind"]), int(r["ident"]), entry, used, str(KFMenu.heard),
								str([r["entry"], r["used"], r["heard"]])]
			"equip_runs":
				# pad words through the equipment's three lists' equip_screen_press,
				# against tools/ui.py equip_screen_run: the sounds, the guide's
				# calls and how each screen ends, in order
				var einv := PackedByteArray(case["inventory"])
				var etable: PackedByteArray = (case["table"] as String).hex_decode()
				for r in case["runs"]:
					runs += 1
					var scr := str(r["screen"])
					var sl: Dictionary
					if scr == "equip":
						sl = KFMenu.equip_list(einv, int(r["line"]), case["equip"])
					elif scr == "magic":
						sl = KFMenu.magic_list(etable, case["equip"])
					elif scr == "use_magic":
						sl = KFMenu.use_magic_list(etable, int(r["line"]))
					else:
						sl = KFMenu.button_list(einv, etable, case["equip"])
					var end := -0x63
					var used := 0
					KFMenu.heard.clear()
					for press in r["presses"]:
						used += 1
						end = KFMenu.equip_screen_press(sl, int(press), scr, 0x40, 0x20)
						if (sl["guide"] as Array).size() > 0:
							KFMenu.heard.append(["guide", int(sl["guide"][0]), int(sl["guide"][1])])
						if end != -0x63:
							break
					if end >= 0:
						if scr == "equip" and int(r["line"]) == 0:
							KFMenu.heard.append(["weapon", int(sl["ids"][end])])
						elif scr == "equip":
							KFMenu.heard.append(["armour", int(sl["ids"][end]),
								int(KFMenu.ARMOUR_SLOT[int(r["line"])])])
						elif scr == "magic":
							KFMenu.heard.append(["spell_a", int(sl["ids"][end])])
						elif scr == "use_magic":
							KFMenu.heard.append(["cast", int(sl["ids"][end]) | 0x1000])
						else:
							KFMenu.heard.append(["spell_b", int(sl["spells"][end])])
							KFMenu.heard.append(["button_item", int(sl["items"][end])])
					var same: bool = end == int(r["end"]) and used == int(r["used"]) \
						and int(sl["sel"]) == int(r["sel"]) and int(sl["mode"]) == int(r["mode"]) \
						and int(sl["prompt"]) == int(r["prompt"]) \
						and str(KFMenu.heard) == str(_ints(r["heard"]))
					if not same:
						runs_bad += 1
						if first == "":
							first = "equipment run %s %s: godot end %d used %d sel %d heard %s, python %s" % [
								scr, str(r["presses"]), end, used, int(sl["sel"]), str(KFMenu.heard),
								str([r["end"], r["used"], r["sel"], r["heard"]])]
			"equip_list":
				var inv := PackedByteArray()
				inv.resize(150)
				for key in case["inventory"]:
					inv[int(key)] = int(case["inventory"][key])
				var sl := KFMenu.equip_list(inv, int(case["line"]), case["equip"])
				if int(sl["sel"]) != int(case["sel"]):
					print("  equip_list line %d: the selection %d, python's %d" % [int(case["line"]),
						int(sl["sel"]), int(case["sel"])])
				if case["prompt"] == null:
					KFMenu.panel(o, lk, sl, 5)
				else:
					KFMenu.panel(o, lk, sl, 5 | 0x8000)
					KFMenu.options(o, lk, int(case["prompt"]))
		if str(case["screen"]) in ["storage_runs", "equip_runs", "guide_runs", "options_runs", "schemes", "display_runs", "shop_runs",
				"inn_runs"]:
			continue                                # runs, not a screen: counted above
		var got := JSON.stringify(_norm(KFMenu.order(o)))
		var want := JSON.stringify(_norm(case["prims"]))
		n += 1
		if got != want:
			bad += 1
			if first == "":
				first = "%s sel %d: godot %s ... python %s ..." % [case["screen"], int(case["sel"]),
					got.substr(0, 300), want.substr(0, 300)]
	print("menus: %d of %d screens drawn as tools/ui.py draws them" % [n - bad, n])
	print("menus: %d of %d runs of pad words through the storage, the equipment's three lists, USE MAGIC, the guide, the shops, the inn, BUTTON CONFIG, OPTIONs 1 and 2 and QUIT GAME, and panel colours, as tools/ui.py has them, the sounds among them" % [
		runs - runs_bad, runs])
	if schemes > 0:
		print("menus: %d of %d control schemes fill the slots as the game's own apply_control_scheme does" % [
			schemes - schemes_bad, schemes])
	if bad > 0 or runs_bad > 0 or schemes_bad > 0:
		print("  first difference: " + first)
	var model_ok := _menu_model()
	return bad == 0 and runs_bad == 0 and schemes_bad == 0 and model_ok


# The turning model drawn by KFMenuModel.draw against the buffers the
# console drew (tools/menumodel.py's cases): the five snapshots with a model
# up, both buffers, each packet's depth, command, corners, colours, UVs,
# CLUT and page, in drawing order.
# @port check -- KFMenuModel.draw against the snapshots' packets
func _menu_model() -> bool:
	var path := "res://menumodel_cases.json"
	if not FileAccess.file_exists(path) or not KFMenuModel.load_models():
		print("menus: the turning model -- no cases (tools/menumodel.py --godot)")
		return true
	var cases = JSON.parse_string(FileAccess.get_file_as_string(path))
	var n := 0
	var ok := 0
	var packets := 0
	var first := ""
	for c in cases:
		n += 1
		var w := KFMenuModel.fresh()
		for i in 3:
			w.encode_u16(KFMenuModel.ANGLES + 2 * i, int(c["angles"][i]) & 0xFFFF)
			w.encode_s16(KFMenuModel.PLACE + 2 * i, int(c["place"][i]))
		var o := {}
		KFMenuModel.draw(o, w, int(c["id"]), int(c["rgbc"]))
		var got := []
		for e in KFMenu.order(o):
			var q: Dictionary = e[1]
			got.append([int(e[0]), {"cmd": int(q["cmd"]), "pts": q["pts"], "rgb": q["cols"],
				"uv": q["uvs"], "clut": int(q["clut"]), "tpage": int(q["tpage"])}])
		var want: Array = c["packets"]
		packets += want.size()
		var a := JSON.stringify(_norm(got))
		var b := JSON.stringify(_norm(want))
		if a == b:
			ok += 1
		elif first == "":
			var k := 0
			while k < mini(got.size(), want.size()) and JSON.stringify(_norm([got[k]])) == JSON.stringify(_norm([want[k]])):
				k += 1
			first = "%s buffer %d (ITEM.T[%d]): %d packets against %d, apart at %d: %s / %s" % [
				str(c["snap"]), int(c["buf"]), int(c["id"]), got.size(), want.size(), k,
				JSON.stringify(_norm([got[k]])) if k < got.size() else "none",
				JSON.stringify(_norm([want[k]])) if k < want.size() else "none"]
	print("menus: the turning model %d of %d buffers of the snapshots packet for packet, %d packets (sub_8004290c and model_prims, KFMenuModel.draw)" % [ok, n, packets])
	if first != "":
		print("  first difference: " + first)
	return ok == n


# @port check -- a primitive list with every number an int and every pair an array, for comparing
# use_item (0x8005cbe0), godot/useitem.gd against the runs tools/useitem.py
# made of its model, which is held to the game's own use_item over every
# level: the calls in order, the answer, the pack, the figures, the spells and
# flags, and every object it was handed.
func _use_items() -> bool:
	if not FileAccess.file_exists("res://usecheck.json"):
		print("use_item: no cases to check against")
		return true
	if not KFUseItem.load_from():
		print("use_item: usecheck.json but no useitem.json")
		return false
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://usecheck.json"))
	var names: Array = doc["fields"]
	var ok := 0
	var told := false
	var cases: Array = doc["cases"]
	for c in cases:
		var cw: Dictionary = c["world"]
		var want: Dictionary = c["want"]
		var w := _use_world(cw, names)
		var calls := KFUseItem.run(w, int(c["item"]), coll)
		var why := ""
		if JSON.stringify(_norm(calls)) != JSON.stringify(_norm(want["calls"])):
			why = "calls %s, python %s" % [str(calls), str(want["calls"])]
		elif int(w["answer"]) != int(want["answer"]):
			why = "answer %d, python %d" % [int(w["answer"]), int(want["answer"])]
		else:
			var inv: KFItems = w["inv"]
			var got := {"inv_a": Array(inv.a).slice(0, 0x96), "inv_b": Array(inv.b).slice(0, 0x96),
				"skills": w["skills"], "stat36": w["stat36"], "wis": w["wis"], "b578": w["b578"],
				"drops": w["drops"], "spells": w["spells"], "flags": (w["flags"] as Array).slice(0, 0x100),
				"cats": w["cats"]}
			for f in got:
				var exp = want.get(f, cw[f])
				if JSON.stringify(_norm(got[f])) != JSON.stringify(_norm(exp)):
					why = "%s %s, python %s" % [f, str(got[f]), str(exp)]
					break
			if why == "":
				for row in want.get("objects", cw["objects"]):
					var o = w["objects"][int(row[0])]
					for i in names.size():
						var key: String = "lock" if str(names[i]) == "b38" else str(names[i])
						if o == null or int(o[key]) != int(row[i]):
							why = "object %d %s %s, python %d" % [int(row[0]), key,
								"missing" if o == null else str(o[key]), int(row[i])]
							break
					if why != "":
						break
		if why == "":
			ok += 1
		elif not told:
			told = true
			print("  first difference: level %d, item 0x%x: %s" % [int(c["level"]), int(c["item"]), why])
	print("use_item: %d of %d runs match tools/useitem.py -- calls, answer, pack, figures and objects" % [
		ok, cases.size()])
	# warp_to's plans: the block, the place, the facing, the pitch, the answer
	var wok := 0
	var ws: Array = doc.get("warps", [])
	for c in ws:
		var got := KFUseItem.warp_plan(int(c["record"]), (c["block"] as Array).map(
			func(v): return int(v)), int(c["pitch"]))
		if JSON.stringify(_norm(got)) == JSON.stringify(_norm(c["want"])):
			wok += 1
		elif wok == 0:
			print("  first difference: warp record %d from %s: %s, python %s" % [int(c["record"]),
				str(c["block"]), str(got), str(c["want"])])
	print("warp_to: %d of %d plans match tools/useitem.py" % [wok, ws.size()])
	# block 6's statue scene: actors.gd statue_begin and statue_frame against
	# tools/useitem.py statue_scene, which statue_check holds to the game's
	# own -- a stand-in tick waking the creature on the case's frame
	var sok := 0
	var ss: Array = doc.get("statues", [])
	var AN = load("res://actors.gd")
	var keys := ["cat", "st", "b13", "b15", "fade", "clock"]
	var offs := [[2, 1], [6, 2], [0x10, 2], [0x2C, 2], [0x30, 2]]
	var size_was := KFObjTable.bytes.size()
	if size_was < KFObjTable.STRIDE * KFObjTable.COUNT:
		KFObjTable.bytes.resize(KFObjTable.STRIDE * KFObjTable.COUNT)
	for c in ss:
		var obj := int(c["obj"])
		var at := obj * KFObjTable.STRIDE
		var keep := KFObjTable.bytes.slice(at, at + KFObjTable.STRIDE)
		var flag := int(KFUseItem.STATUES[obj][1])
		while KFTalk.flags.size() <= flag:
			KFTalk.flags.append(0)
		var keep_flag := int(KFTalk.flags[flag])
		KFTalk.flags[flag] = 0
		var a := {"op": 0, "phase": 0, "prev": 0, "rec": null}
		for i in keys.size():
			a[keys[i]] = int(c["a"][i])
		for i in offs.size():
			KFObjTable.put(obj, int(offs[i][0]), int(offs[i][1]), int(c["o"][i]))
		var sc: Dictionary = AN.statue_begin(obj, a, {"behaviours": []})
		var n := [0]
		var wake := int(c["wake"])
		var tick := func():
			n[0] += 1
			if n[0] >= wake:
				a["st"] = 1
		var guard := 0
		while not AN.statue_frame(sc, a, tick) and guard < 64:
			guard += 1
		var got_a := keys.map(func(kk): return int(a[kk]))
		var got_o := []
		for f in offs:
			got_o.append(KFObjTable.u8(obj, 2) if int(f[0]) == 2 else KFObjTable.u16(obj, int(f[0])))
		var why := ""
		if str(got_a) != str((c["want_a"] as Array).map(func(v): return int(v))):
			why = "the creature %s, python %s" % [str(got_a), str(c["want_a"])]
		elif str(got_o) != str((c["want_o"] as Array).map(func(v): return int(v))):
			why = "the statue %s, python %s" % [str(got_o), str(c["want_o"])]
		elif int(sc["ticks"]) != int(c["ticks"]) or int(sc["draws"]) != int(c["draws"]):
			why = "frames %d, %d, python %d, %d" % [int(sc["ticks"]), int(sc["draws"]),
				int(c["ticks"]), int(c["draws"])]
		elif int(KFTalk.flags[flag]) != 1:
			why = "story flag 0x%x not set" % flag
		for i in keep.size():
			KFObjTable.bytes[at + i] = keep[i]
		KFTalk.flags[flag] = keep_flag
		if why == "":
			sok += 1
		elif sok == 0:
			print("  first difference: statue 0x%x, waking on frame %d: %s" % [obj, wake, why])
	if size_was < KFObjTable.STRIDE * KFObjTable.COUNT:
		KFObjTable.bytes.resize(size_was)
	print("statue scenes: %d of %d runs match tools/useitem.py statue_scene -- the creature's bytes, the statue's record, the story flag, the frames ticked and drawn" % [
		sok, ss.size()])
	return ok == cases.size() and wok == ws.size() and sok == ss.size()


# The levels' own entry 4, godot/talk.gd's hook against the runs
# tools/hooks.py made of its model, which every level's overlay holds: the
# calls in order and every field the arm writes.
func _hooks() -> bool:
	if not FileAccess.file_exists("res://hookcheck.json"):
		print("conversation hooks: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://hookcheck.json"))
	var names: Array = doc["fields"]
	var ok := 0
	var told := false
	var cases: Array = doc["cases"]
	for c in cases:
		var cw: Dictionary = c["world"]
		var want: Dictionary = c["want"]
		var w := {}
		for k in ["flags", "cats", "floors", "skills", "spells"]:
			w[k] = (cw[k] as Array).map(func(v): return int(v))
		for k in ["answer", "weapon", "minutes", "exp", "chosen", "buttons", "bind_use"]:
			w[k] = int(cw[k])
		var inv := KFItems.new()
		for i in KFItems.COUNT:
			inv.a[i] = int(cw["inv_a"][i])
			inv.b[i] = int(cw["inv_b"][i])
		w["inv"] = inv
		var objs := []
		objs.resize(396)
		for row in cw["objects"]:
			var o := {}
			for i in names.size():
				o["lock" if str(names[i]) == "b38" else str(names[i])] = int(row[i])
			objs[int(row[0])] = o
		w["objects"] = objs
		var calls := KFTalk.hook(int(c["level"]), int(c["arm"]), w)
		var why := ""
		if JSON.stringify(_norm(calls)) != JSON.stringify(_norm(want["calls"])):
			why = "calls %s, python %s" % [str(calls), str(want["calls"])]
		else:
			var got := {"flags": w["flags"], "cats": w["cats"], "floors": w["floors"],
				"skills": w["skills"], "spells": w["spells"], "answer": w["answer"],
				"buttons": w["buttons"], "inv_a": Array(inv.a).slice(0, 0x96),
				"inv_b": Array(inv.b).slice(0, 0x96)}
			for f in got:
				var exp = want.get(f, cw[f])
				if JSON.stringify(_norm(got[f])) != JSON.stringify(_norm(exp)):
					why = "%s %s, python %s" % [f, str(got[f]), str(exp)]
					break
			if why == "":
				for row in want.get("objects", cw["objects"]):
					var o = w["objects"][int(row[0])]
					for i in names.size():
						var key: String = "lock" if str(names[i]) == "b38" else str(names[i])
						if o == null or int(o[key]) != int(row[i]):
							why = "object %d %s, python %d" % [int(row[0]), key, int(row[i])]
							break
					if why != "":
						break
		if why == "":
			ok += 1
		elif not told:
			told = true
			print("  first difference: level %d, arm %d: %s" % [int(c["level"]), int(c["arm"]), why])
	print("conversation hooks: %d of %d runs of the levels' entry 4 match tools/hooks.py -- calls, flags, pack, categories, skills, spells and objects" % [
		ok, cases.size()])
	return ok == cases.size()


# The levels' own entry 5, godot/levelin.gd against the runs tools/levelin.py
# made of its model, which every level's overlay holds: from the bytes the
# model read, the same calls and the same bytes written, and none besides.
func _level_ins() -> bool:
	if not FileAccess.file_exists("res://levelincheck.json"):
		print("entry 5: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://levelincheck.json"))
	var ok := 0
	var told := false
	var cases: Array = doc["cases"]
	for c in cases:
		var m := {"mem": {}, "calls": []}
		var known := {}
		for p in c["read"]:
			m["mem"][int(p[0])] = int(p[1])
			known[int(p[0])] = true
		var before: Dictionary = (m["mem"] as Dictionary).duplicate()
		KFLevelIn.entry5(int(c["level"]), m)
		var why := ""
		if JSON.stringify(_norm(m["calls"])) != JSON.stringify(_norm(c["calls"])):
			why = "calls %s, python %s" % [str(m["calls"]), str(c["calls"])]
		else:
			var want := {}
			for p in c["wrote"]:
				want[int(p[0])] = int(p[1])
			for a in want:
				if int(m["mem"].get(a, -1)) != int(want[a]):
					why = "0x%x: %d, python %d" % [a, int(m["mem"].get(a, -1)), int(want[a])]
					break
			if why == "":
				for a in m["mem"]:
					if not want.has(a) and int(m["mem"][a]) != int(before.get(a, -1)):
						why = "0x%x written, python did not" % int(a)
						break
		if why == "":
			ok += 1
		elif not told:
			told = true
			print("  first difference: level %d: %s" % [int(c["level"]), why])
	print("entry 5: %d of %d runs of the levels' own entry 5 match tools/levelin.py -- the calls and every byte written" % [
		ok, cases.size()])
	# the damage hook, entry 18 of levels 0, 12 and 26, the same way, and the
	# damage it leaves
	var hok := 0
	var hits: Array = doc.get("hits", [])
	for c in hits:
		var m := {"mem": {}, "calls": []}
		for p in c["read"]:
			m["mem"][int(p[0])] = int(p[1])
		var before: Dictionary = (m["mem"] as Dictionary).duplicate()
		var att := (c["att"] as Array).map(func(v): return int(v))
		var got := KFLevelIn.entry18(int(c["level"]), m, int(c["slot"]), int(c["dmg"]), att)
		var why := ""
		if got != int(c["after"]):
			why = "the damage %d, python %d" % [got, int(c["after"])]
		elif JSON.stringify(_norm(m["calls"])) != JSON.stringify(_norm(c["calls"])):
			why = "calls %s, python %s" % [str(m["calls"]), str(c["calls"])]
		else:
			var want := {}
			for p in c["wrote"]:
				want[int(p[0])] = int(p[1])
			for a in want:
				if int(m["mem"].get(a, -1)) != int(want[a]):
					why = "0x%x: %d, python %d" % [a, int(m["mem"].get(a, -1)), int(want[a])]
					break
			if why == "":
				for a in m["mem"]:
					if not want.has(a) and int(m["mem"][a]) != int(before.get(a, -1)):
						why = "0x%x written, python did not" % int(a)
						break
		if why == "":
			hok += 1
		elif hok == 0:
			print("  first difference: level %d, slot 0x%x: %s" % [int(c["level"]), int(c["slot"]), why])
	print("entry 18: %d of %d hits of the levels' own damage hook match tools/levelin.py -- the damage, the calls and every byte written" % [
		hok, hits.size()])
	return ok == cases.size() and hok == hits.size()


# The title's menu: godot/opening.gd's layer_c and confirm_plan against
# OPEN.EXE's own title_layer_c and title_confirm_fade (title.json,
# tools/title.py): every call's two colours less the fade, the answer, the
# pulse and its direction; the confirm's 48 frames for four choices.
# @port check -- opening.gd's title_layer_c and title_confirm_fade against OPEN.EXE's own
func _title_menu() -> bool:
	if not FileAccess.file_exists("res://title.json"):
		print("the title's menu: no title.json")
		return true
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://title.json"))
	var op = load("res://opening.gd")
	var ok := 0
	var n := 0
	var first := ""
	for r in d["layer_runs"]:
		n += 1
		var st := {"pulse": int(r["start"]["pulse"]), "falling": int(r["start"]["falling"])}
		var f := int(r["start"]["fade"])
		var good := true
		for i in (r["args"] as Array).size():
			var fr: Array = r["frames"][i]
			var got: Array = op.layer_c(st, int(r["args"][i]))
			var drawn := []
			for c in got[0]:
				var v: int = op.faded(int(c), f)
				drawn.append([v, v, v])
			var want := [_ints_deep(fr[0]), int(fr[1]), int(fr[2]), int(fr[3])]
			var mine := [drawn, int(got[1]), int(st["pulse"]) & 0xFFFFFFFF, int(st["falling"])]
			if str(mine) != str(want):
				good = false
				if first == "":
					first = "from %s, arg %d: godot %s, OPEN.EXE %s" % [str(r["start"]), int(r["args"][i]), str(mine), str(want)]
				break
		if good:
			ok += 1
	var cok := 0
	for c in d["confirm"]:
		var log := []
		for row in op.confirm_plan(int(c["choice"])):
			log += [["a", 1, int(row[0])], ["b", 1, int(row[0])], ["c", int(row[1]), int(row[0])]]
			if int(row[2]) >= 0:
				log.append(["volume", 0, int(row[2]), int(row[2])])
		log += [["volume", 0, 0, 0], ["cd", 9]]
		if str(_ints_deep(c["log"])) == str(log) and int(c["frames"]) == 48:
			cok += 1
		elif first == "":
			first = "confirm %d: godot %s" % [int(c["choice"]), str(log.slice(0, 6))]
	# title_layer_a and _b: every primitive (colour after the fade, place,
	# UVs, CLUT, semi), the answer, the level and the hold
	var abn := 0
	var abok := 0
	for r in d.get("ab_runs", []):
		abn += 1
		var st := {"level": int(r["start"]["level"]), "hold": int(r["start"]["hold"])}
		var f := int(r["start"]["fade"])
		var is_a := str(r["which"]) == "a"
		var good := true
		for i in (r["args"] as Array).size():
			var fr: Array = r["frames"][i]
			var got: Array = op.layer_ab(st, op.A_PRIMS if is_a else op.B_PRIMS,
				op.A_PEAK if is_a else op.B_PEAK, int(r["args"][i]))
			var drawn := []
			for p in got[0]:
				var v: int = op.faded(int(p[0]), f)
				drawn.append([v, v, v] + (p as Array).slice(1))
			var want_prims := []
			for p in fr[0]:
				want_prims.append(_ints_deep(p).slice(0, 13))
			var want := [want_prims, int(fr[1]), int(fr[2]), int(fr[3])]
			var mine := [drawn, int(got[1]), int(st["level"]) & 0xFFFFFFFF, int(st["hold"])]
			if str(mine) != str(want):
				good = false
				if first == "":
					first = "layer %s from %s, arg %d: godot %s, OPEN.EXE %s" % [str(r["which"]), str(r["start"]), int(r["args"][i]), str(mine), str(want)]
				break
		if good:
			abok += 1
	# title_menu: the answer, the choice, the word kept, play_sound's calls
	# (the bank's id gp+0x94's, a halfword's sign)
	var mn := 0
	var mok := 0
	for r in d.get("menu_runs", []):
		mn += 1
		var st := {"choice": int(r["choice"]), "prev": int(r["prev"])}
		var got: Array = op.title_menu(st, int(r["now"]), int(r["saves"]))
		var vab := KFLibSnd.s16(int(r["vab"]))
		var heard := []
		for s in got[1]:
			heard.append([vab] + s)
		var mine := [int(got[0]), int(st["choice"]), int(st["prev"]), heard]
		var want := [int(r["answer"]), int(r["choice_after"]), int(r["prev_after"]), _ints_deep(r["sounds"])]
		if str(mine) == str(want):
			mok += 1
		elif first == "":
			first = "title_menu now 0x%x prev 0x%x choice %d saves %d: godot %s, OPEN.EXE %s" % [
				int(r["now"]), int(r["prev"]), int(r["choice"]), int(r["saves"]), str(mine), str(want)]
	# play_sound: SsUtKeyOn's arguments and the tick after, or neither
	var pn := 0
	var pok := 0
	for r in d.get("play_runs", []):
		pn += 1
		var a: Array = _ints_deep(r["args"])
		var got: Array = op.play_sound(null, null, a[0], a[1], a[2], a[3], a[4], a[5])
		var mine := [] if got.is_empty() else [["key_on"] + got, ["tick"]]
		if str(mine) == str(_ints_deep(r["calls"])):
			pok += 1
		elif first == "":
			first = "play_sound %s: godot %s, OPEN.EXE %s" % [str(a), str(mine), str(_ints_deep(r["calls"]))]
	# the menu's bank: the id and the header as OPEN.EXE's own SsVabOpenHead
	# leaves them, against KFLibSnd.open_bank at SpuMalloc's first block
	var bank_ok := true
	var bank_said := "no bank (no disc)"
	if d.has("bank") and FileAccess.file_exists("res://opening/title_sound.vh"):
		var b: Dictionary = d["bank"]
		var lib := KFLibSnd.new()
		var vh := FileAccess.get_file_as_bytes("res://opening/title_sound.vh")
		var id := lib.open_bank(vh, op.SPU_FIRST)
		var head := PackedByteArray(_ints_deep(b["head"]))
		var left := PackedByteArray()
		if id >= 0:
			var bk: Dictionary = lib.banks[id]
			left = (bk["hdr"] as PackedByteArray) + (bk["prog"] as PackedByteArray) + (bk["tone"] as PackedByteArray)
			left += vh.slice(left.size(), head.size())
		bank_ok = id == int(b["id"]) and int(b["spu"]) == op.SPU_FIRST and left == head
		bank_said = "vab %d at SPU 0x%x, the header %s" % [id, op.SPU_FIRST,
			"as OPEN.EXE's own leaves it" if left == head else "NOT as OPEN.EXE's own leaves it"]
		if not bank_ok and first == "":
			first = "the menu's bank: " + bank_said
	# the movies' decoder set up: sub_80013b6c's every byte
	var rn := 0
	var rok := 0
	for r in d.get("movie_rects", []):
		rn += 1
		var left_: String = (op.movie_env(int(r[0]), str(r[1]).hex_decode()) as PackedByteArray).hex_encode()
		if left_ == str(r[2]):
			rok += 1
		elif first == "":
			first = "movie_env %d: godot %s, OPEN.EXE %s" % [int(r[0]), left_, str(r[2])]
	var whole := _title_whole(d.get("main", {})) and _title_cards(d.get("cards", []))
	print("the title's menu: %d of %d runs of OPEN.EXE's own title_layer_c, the colours less the fade, the answer and the pulse; %d of %d choices of its title_confirm_fade, frame for frame; %d of %d runs of its title_layer_a and _b, every primitive; %d of %d calls of its title_menu and %d of %d of its play_sound; the menu's bank %s; %d of %d of its movies' pictures" % [ok, n, cok, (d["confirm"] as Array).size(), abok, abn, mok, mn, pok, pn, bank_said, rok, rn])
	if first != "":
		print("  first difference: " + first)
	return ok == n and cok == (d["confirm"] as Array).size() and abok == abn and mok == mn \
		and pok == pn and bank_ok and rok == rn and whole


# The saves the title counts on a card, against OPEN.EXE's own card_probe and
# card_list_saves over the same card.
# @port check -- KFCard.saves' count against OPEN.EXE's own (tools/title.py card_runs)
func _title_cards(cards: Array) -> bool:
	var path := "user://titlecards%d.mcd" % OS.get_process_id()
	var ok := 0
	var first := ""
	for c in cards:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_buffer(Marshalls.base64_to_raw(str(c["card"])).decompress(KFCard.CARD_SIZE, FileAccess.COMPRESSION_DEFLATE))
		f.close()
		var got := KFCard.saves([path]).size()
		if got == int(c["saves"]):
			ok += 1
		elif first == "":
			first = "card %d: godot %d saves, OPEN.EXE %d" % [ok, got, int(c["saves"])]
	if not cards.is_empty():
		DirAccess.remove_absolute(path)
	print("the title's cards: %d of %d counted as OPEN.EXE's own card_probe and card_list_saves count them" % [ok, cards.size()])
	if first != "":
		print("  first difference: " + first)
	return ok == cards.size()


# open_main run beside OPEN.EXE's own, from its entry to its return, wait by
# wait: the blanks each takes, the frame put up in it, the CD's volume where
# it is set and the calls -- the pad's word for the next wait read after it.
# @port check -- opening.gd's open_main against OPEN.EXE's own (tools/title.py main_runs)
func _title_whole(m: Dictionary) -> bool:
	var shown := []
	for f in m.get("shown", []):
		shown.append(str(_ints_deep(f)))
	var pad_was := KFPad.now
	var runs := 0
	var good := 0
	var waits := 0
	var alike := 0
	var movies := 0
	var first := ""
	for r in m.get("runs", []):
		runs += 1
		var t := TitleRun.new()
		t.back = int(r["back"])
		t.cards = r["cards"]
		t.lens = r["lens"]
		var pads: Array = r["pads"]
		var steps: Array = r["steps"]
		waits += steps.size()
		KFPad.now = int(pads[0])
		t.open_main()
		var why := ""
		for i in steps.size():
			var w: Array = steps[i]
			var frame := str(t.on_screen) if t.due == 2 and t.movie_at == 0 else ""
			var want_frame: String = "" if int(w[1]) < 0 else shown[int(w[1])]
			var mine := [t.due, frame, t.cd, t.did]
			var want := [int(w[0]), want_frame, -1 if w[2] == null else int(w[2]), _ints_deep(w[3])]
			if str(mine) != str(want):
				why = "wait %d: godot %s, OPEN.EXE %s" % [i, str(mine).left(400), str(want).left(400)]
				break
			alike += 1
			t.cd = -1
			t.did = []
			if i + 1 < steps.size():
				KFPad.now = int(pads[i + 1])
			for b in t.due:
				t.tick_blank()
		if why == "" and (t.over != bool(r["ended"]) or (t.over and t.choice != int(r["choice"]))):
			why = "the end: godot %s with %d, OPEN.EXE %s with %d" % [t.over, t.choice, r["ended"], int(r["choice"])]
		if why == "":
			good += 1
		elif first == "":
			first = "run %d, %s" % [runs - 1, why]
		movies += t.films
		t.free()
	KFPad.now = pad_was
	print("open_main whole: %d of %d runs of OPEN.EXE's own, %d of %d waits -- the blanks, every frame's primitives, the CD's volume, the calls; %d movies" % [good, runs, alike, waits, movies])
	if first != "":
		print("  first difference: " + first)
	return good == runs


# The ending, godot/ending.gd against tools/ending.py's model, which END.EXE's
# own code holds: end_main's plan for each overlay_arg, the picture's
# rectangle, and the frames end_play_movie decodes.
func _ending() -> bool:
	if not FileAccess.file_exists("res://ending.json"):
		print("the ending: no cases to check against")
		return true
	var c = JSON.parse_string(FileAccess.get_file_as_string("res://ending.json"))["check"]
	var en = load("res://ending.gd")
	var ok := 0
	var n := 0
	var first := ""
	for p in c["plans"]:
		var want := []
		var held := 0
		for call in p[1]:
			if str(call[0]) == "vsync":
				held += 1
				continue
			if held:
				want.append(["hold", held])
				held = 0
			want.append(["movie", int(call[1])])
		var got: Array = en.plan(int(p[0]))
		n += 1
		if str(got) == str(want):
			ok += 1
		elif first == "":
			first = "plan %d: %s, python %s" % [int(p[0]), str(got), str(want)]
	for r in c["rects"]:
		n += 1
		if en.rect(int(r[0])) == [int(r[1]), int(r[2])]:
			ok += 1
		elif first == "":
			first = "rect %d: %s" % [int(r[0]), str(en.rect(int(r[0])))]
	if c.has("sound"):
		n += 1
		if str(en.sound_writes()) == str(_ints_deep(c["sound"])):
			ok += 1
		elif first == "":
			first = "the sound's start: %s, END.EXE %s" % [str(en.sound_writes()), str(c["sound"])]
	for f in c["frames"]:
		n += 1
		if en.frames_decoded(int(f[0]), int(f[1])) == int(f[2]):
			ok += 1
		elif first == "":
			first = "frames %d by %d" % [int(f[0]), int(f[1])]
	if first != "":
		print("  first difference: " + first)
	print("the ending: %d of %d -- end_main's plans, the pictures' rectangles and the frames decoded match tools/ending.py (whose model END.EXE's own code holds)" % [ok, n])
	return ok == n


# Level 2's lake, godot/lake.gd (opcode 0x5f's arm and the switch, level
# 2's entry 9) against the runs tools/lake.py made of its model, which the
# game's own arms and the overlay hold: from the bytes the model read, the
# same calls and the same bytes written, and none besides.
func _lake_runs() -> bool:
	if not FileAccess.file_exists("res://lakecheck.json"):
		print("the lake: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://lakecheck.json"))
	var ok := 0
	var told := false
	var cases: Array = doc["cases"]
	for c in cases:
		var m := {"mem": {}, "calls": []}
		for p in c["read"]:
			m["mem"][int(p[0])] = int(p[1])
		var before: Dictionary = (m["mem"] as Dictionary).duplicate()
		KFLake.arm(int(c["level"]), m, int(c["slot"]))
		var why := ""
		if JSON.stringify(_norm(m["calls"])) != JSON.stringify(_norm(c["calls"])):
			why = "calls %s, python %s" % [str(m["calls"]), str(c["calls"])]
		else:
			var want := {}
			for p in c["wrote"]:
				want[int(p[0])] = int(p[1])
			for a in want:
				if int(m["mem"].get(a, -1)) != int(want[a]):
					why = "0x%x: %d, python %d" % [a, int(m["mem"].get(a, -1)), int(want[a])]
					break
			if why == "":
				for a in m["mem"]:
					if not want.has(a) and int(m["mem"][a]) != int(before.get(a, -1)):
						why = "0x%x written, python did not" % int(a)
						break
		if why == "":
			ok += 1
		elif not told:
			told = true
			print("  first difference: level %d, slot %d: %s" % [int(c["level"]), int(c["slot"]), why])
	print("the lake: %d of %d runs of opcode 0x5f and level 2's entry 9 match tools/lake.py -- the calls and every byte written" % [
		ok, cases.size()])
	return ok == cases.size()


# The levels' own entry 0, godot/barrels.gd against the runs tools/barrels.py
# made of its model, which every level's overlay holds: from the bytes the
# model read, with the same gives taken, the same calls -- the gives with the
# thing's +0 and +0x38, the banners -- and the same bytes written, none besides.
func _barrels() -> bool:
	if not FileAccess.file_exists("res://barrelcheck.json"):
		print("barrels: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://barrelcheck.json"))
	var c := KFCollision.new()
	var ok := 0
	var told := false
	var cases: Array = doc["cases"]
	for cs in cases:
		var m := {"mem": {}, "calls": []}
		for p in cs["read"]:
			m["mem"][int(p[0])] = int(p[1])
		var before: Dictionary = (m["mem"] as Dictionary).duplicate()
		var pt: Array = (cs["point"] as Array).map(func(v): return int(v))
		KFBarrels.entry0(int(cs["level"]), m, pt, int(cs["facing"]), c, cs["gives"])
		var why := ""
		if JSON.stringify(_norm(m["calls"])) != JSON.stringify(_norm(cs["calls"])):
			why = "calls %s, python %s" % [str(m["calls"]), str(cs["calls"])]
		else:
			var want := {}
			for p in cs["wrote"]:
				want[int(p[0])] = int(p[1])
			for a in want:
				if int(m["mem"].get(a, -1)) != int(want[a]):
					why = "0x%x: %d, python %d" % [a, int(m["mem"].get(a, -1)), int(want[a])]
					break
			if why == "":
				for a in m["mem"]:
					if not want.has(a) and int(m["mem"][a]) != int(before.get(a, -1)):
						why = "0x%x written, python did not" % int(a)
						break
		if why == "":
			ok += 1
		elif not told:
			told = true
			print("  first difference: level %d: %s" % [int(cs["level"]), why])
	print("barrels: %d of %d runs of the levels' own entry 0 match tools/barrels.py -- the calls and every byte written" % [
		ok, cases.size()])
	return ok == cases.size()


# The fountains, godot/fountains.gd against the runs tools/fountains.py made
# of its model, which GAME.EXE's own object_interact holds: from the bytes the
# model read, the same calls and bytes written; and each ramp's frames.
func _fountains() -> bool:
	if not FileAccess.file_exists("res://fountaincheck.json"):
		print("fountains: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://fountaincheck.json"))
	var c := KFCollision.new()
	var ok := 0
	var told := false
	var cases: Array = doc["cases"]
	for cs in cases:
		var m := {"mem": {}, "calls": []}
		for p in cs["read"]:
			m["mem"][int(p[0])] = int(p[1])
		var before: Dictionary = (m["mem"] as Dictionary).duplicate()
		var pos: Array = (cs["pos"] as Array).map(func(v): return int(v))
		KFFountains.interact(m, [pos[0], pos[1] + KFBarrels.USE_UP, pos[2]], int(cs["facing"]), c)
		var why := ""
		if JSON.stringify(_norm(m["calls"])) != JSON.stringify(_norm(cs["calls"])):
			why = "calls %s, python %s" % [str(m["calls"]), str(cs["calls"])]
		else:
			var want := {}
			for p in cs["wrote"]:
				want[int(p[0])] = int(p[1])
			for a in want:
				if int(m["mem"].get(a, -1)) != int(want[a]):
					why = "0x%x: %d, python %d" % [a, int(m["mem"].get(a, -1)), int(want[a])]
					break
			if why == "":
				for a in m["mem"]:
					if not want.has(a) and int(m["mem"][a]) != int(before.get(a, -1)):
						why = "0x%x written, python did not" % int(a)
						break
		if why == "":
			ok += 1
		elif not told:
			told = true
			print("  first difference: level %d: %s" % [int(cs["level"]), why])
	var ramps := 0
	for rp in doc["ramps"]:
		var f := KFFountains.flash_frames(int(rp["step"]), rp["from"], rp["to"])
		if JSON.stringify(_norm(f)) == JSON.stringify(_norm(rp["frames"])):
			ramps += 1
		elif not told:
			told = true
			print("  first difference: a ramp: %s, python %s" % [str(f), str(rp["frames"])])
	print("fountains: %d of %d runs of object_interact's .L40 and .L41 match tools/fountains.py -- the calls and every byte written; %d of %d ramps' frames" % [
		ok, cases.size(), ramps, (doc["ramps"] as Array).size()])
	return ok == cases.size() and ramps == (doc["ramps"] as Array).size()


# The levels' own entry 1, godot/ticks.gd against the runs tools/ticks.py
# made of its model, which every level's overlay holds: from the bytes the
# model read and the rolls it drew, the same bytes written and none besides.
func _ticks() -> bool:
	if not FileAccess.file_exists("res://tickcheck.json"):
		print("entry 1: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://tickcheck.json"))
	var ok := 0
	var told := false
	var cases: Array = doc["cases"]
	for c in cases:
		var m := {"mem": {}, "calls": []}
		for p in c["read"]:
			m["mem"][int(p[0])] = int(p[1])
		var before: Dictionary = (m["mem"] as Dictionary).duplicate()
		var rolls: Array = _ints(c["rolls"])
		var drawn := [0]
		var rand := func() -> int:
			drawn[0] += 1
			return int(rolls[drawn[0] - 1]) if drawn[0] <= rolls.size() else 0
		KFTicks.entry1(int(c["level"]), m, rand, Callable(coll, "vec_angle"))
		var why := ""
		if int(drawn[0]) != rolls.size():
			why = "%d rolls, python %d" % [int(drawn[0]), rolls.size()]
		var want := {}
		for p in c["wrote"]:
			want[int(p[0])] = int(p[1])
		for a in want:
			if why == "" and int(m["mem"].get(a, -1)) != int(want[a]):
				why = "0x%x: %d, python %d" % [a, int(m["mem"].get(a, -1)), int(want[a])]
		if why == "":
			for a in m["mem"]:
				if not want.has(a) and int(m["mem"][a]) != int(before.get(a, -1)):
					why = "0x%x written, python did not" % int(a)
					break
		if why == "":
			ok += 1
		elif not told:
			told = true
			print("  first difference: level %d: %s" % [int(c["level"]), why])
	print("entry 1: %d of %d runs of the levels' own entry 1 match tools/ticks.py -- the rolls and every byte written" % [
		ok, cases.size()])
	return ok == cases.size()


# level_overlay_tick whole, godot/ticks.gd overlay_tick against the runs
# tools/ticks.py made of its model, which GAME.EXE's own holds: the level's
# entry 1 and the flag 0x65 branch both ways -- from the bytes the model
# read, the rolls it drew and its level_load clearing level_change_busy at
# the same call, the same calls in order and the same bytes written.
func _ticks_whole() -> bool:
	if not FileAccess.file_exists("res://tickcheck.json"):
		print("level_overlay_tick: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://tickcheck.json"))
	var ok := 0
	var told := false
	var cases: Array = doc.get("whole", [])
	for c in cases:
		var m := {"mem": {}, "calls": []}
		for p in c["read"]:
			m["mem"][int(p[0])] = int(p[1])
		var before: Dictionary = (m["mem"] as Dictionary).duplicate()
		var rolls: Array = _ints(c["rolls"])
		var drawn := [0]
		var rand := func() -> int:
			drawn[0] += 1
			return int(rolls[drawn[0] - 1]) if drawn[0] <= rolls.size() else 0
		var loads := [0]
		var want_loads := int(c["loads"])
		var load := func(mm: Dictionary) -> void:
			loads[0] += 1
			if loads[0] == want_loads:
				KFLevelIn.wr(mm, KFTicks.LEVEL_CHANGE_BUSY, 0, 2)
		KFTicks.overlay_tick(int(c["level"]), m, rand, Callable(coll, "vec_angle"), load)
		var why := ""
		if int(drawn[0]) != rolls.size():
			why = "%d rolls, python %d" % [int(drawn[0]), rolls.size()]
		elif str(m["calls"]) != str(_ints(c["calls"])):
			why = "calls %s, python %s" % [str(m["calls"]).left(120), str(_ints(c["calls"])).left(120)]
		var want := {}
		for p in c["wrote"]:
			want[int(p[0])] = int(p[1])
		for a in want:
			if why == "" and int(m["mem"].get(a, -1)) != int(want[a]):
				why = "0x%x: %d, python %d" % [a, int(m["mem"].get(a, -1)), int(want[a])]
		if why == "":
			for a in m["mem"]:
				if not want.has(a) and int(m["mem"][a]) != int(before.get(a, -1)):
					why = "0x%x written, python did not" % int(a)
					break
		if why == "":
			ok += 1
		elif not told:
			told = true
			print("  first difference: level %d: %s" % [int(c["level"]), why])
	print("level_overlay_tick: %d of %d runs of the whole routine match tools/ticks.py -- the rolls, the calls and every byte written" % [
		ok, cases.size()])
	return ok == cases.size()


# The scenes, godot/scenes.gd against the runs tools/scenes.py made of its
# models, which the game's own cutscene_step, opcode 0xe4's arm and every
# level's entries 10 and 7 hold: from the bytes the model read, the same calls in
# order and the same bytes written, none besides.
func _scenes() -> bool:
	if not FileAccess.file_exists("res://scenecheck.json"):
		print("the scenes: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://scenecheck.json"))
	var ok := 0
	var told := false
	var kinds := {}
	var cases: Array = doc["cases"]
	for c in cases:
		var m := {"mem": {}, "calls": []}
		for p in c["read"]:
			m["mem"][int(p[0])] = int(p[1])
		var before: Dictionary = (m["mem"] as Dictionary).duplicate()
		var kind := str(c["kind"])
		kinds[kind] = int(kinds.get(kind, 0)) + 1
		match kind:
			"step":
				KFScenes.step(m, func(n: int, k: int) -> void: m["calls"].append(["entry", n, k]))
			"arm":
				KFScenes.arm(m, int(c["slot"]))
			"entry10":
				KFScenes.entry10(int(c["level"]), m, int(c["scene"]))
			"entry7":
				KFScenes.entry7(int(c["level"]), m, int(c["scene"]))
		var why := ""
		if str(m["calls"]) != str(_ints(c["calls"])):
			why = "calls %s, python %s" % [str(m["calls"]).left(120), str(_ints(c["calls"])).left(120)]
		var want := {}
		for p in c["wrote"]:
			want[int(p[0])] = int(p[1])
		for a in want:
			if why == "" and int(m["mem"].get(a, -1)) != int(want[a]):
				why = "0x%x: %d, python %d" % [a, int(m["mem"].get(a, -1)), int(want[a])]
		if why == "":
			for a in m["mem"]:
				if not want.has(a) and int(m["mem"][a]) != int(before.get(a, -1)):
					why = "0x%x written, python did not" % int(a)
					break
		if why == "":
			ok += 1
		elif not told:
			told = true
			print("  first difference: %s: %s" % [kind, why])
	print("the scenes: %d of %d runs (%d of cutscene_step, %d of opcode 0xe4, %d of entry 10, %d of entry 7) match tools/scenes.py -- the calls and every byte written" % [
		ok, cases.size(), int(kinds.get("step", 0)), int(kinds.get("arm", 0)), int(kinds.get("entry10", 0)),
		int(kinds.get("entry7", 0))])
	return ok == cases.size()


# The traps, godot/traps.gd against the frames tools/traps.py ran of its
# models, which the game's own hold: from the same answers the same questions
# in the same order and the same fields after each frame; and the vertex's
# point, on the model level 0 has.
func _traps() -> bool:
	if not FileAccess.file_exists("res://trapcheck.json"):
		print("traps: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://trapcheck.json"))
	var n := 0
	var bad := 0
	var first := ""
	var said := [[]]                   # held in an array: a lambda keeps its locals as they were
	var pos := [0]
	var says := func(want: Array) -> Array:
		var at: int = pos[0]
		pos[0] = at + 1
		var calls: Array = said[0]
		var e: Array = calls[at] if at < calls.size() else []
		if e.size() < want.size() or str(e[0]) != str(want[0]):
			return []
		for i in range(1, want.size()):
			if int(e[i]) != int(want[i]):
				return []
		return e
	var odd := [false]
	var w := {
		"rect": func(cx: int, cz: int, wd: int, h: int, y: int) -> bool:
			var e: Array = says.call(["rect", cx, cz, wd, h, y])
			if e.is_empty():
				odd[0] = true
				return false
			return int(e[6]) != 0,
		"vertex": func(_d: Dictionary, v: int) -> Array:
			var e: Array = says.call(["vertex", v])
			if e.is_empty():
				odd[0] = true
				return [0, 0, 0]
			return [int(e[2]), int(e[3]), int(e[4])],
		"query": func(p: Array, r: int, h: int, flags: int) -> int:
			var e: Array = says.call(["query", p[0], p[1], p[2], r, h, flags])
			if e.is_empty():
				odd[0] = true
				return 0
			return int(e[7]),
		"attack": func(mask: int, pct: int, att: Array, p: Array) -> void:
			if says.call(["attack", mask, pct, att[0], att[1], att[2], att[3], p[0], p[1], p[2]]).is_empty():
				odd[0] = true,
		"sound": func(s: int) -> void:
			if says.call(["sound", s]).is_empty():
				odd[0] = true,
		"stamp": func(b0: int, sx: int, sz: int, dx: int, dz: int, wd: int, h: int, ang: int,
				mask: int) -> void:
			if says.call(["stamp", b0, sx, sz, dx, dz, wd, h, ang, mask]).is_empty():
				odd[0] = true,
		"actor_clock": func(k: int) -> int:
			var e: Array = says.call(["actor", k])
			if e.is_empty():
				odd[0] = true
				return 0
			return int(e[2]),
		"present": func(d: Dictionary, on: int, tile: int) -> void:
			if says.call(["present", on, tile]).is_empty():
				odd[0] = true
			d["scale"] = 0x1000 if on != 0 else 0}
	for run in doc["runs"]:
		var d := {}
		for k in run["d"]:
			d[k] = int(run["d"][k])
		var row: Dictionary = run["row"]
		for fr in run["frames"]:
			d["lock"] = int(fr["lock"])
			said[0] = fr["calls"]
			pos[0] = 0
			odd[0] = false
			KFTraps.step(d, row, w)
			var got := [int(d["state"]), int(d["ha"]), int(d["b1"]), int(d["b40"]), int(d["scale"]),
				int(d["lock"]), int(d["b42"]), int(d["b43"]), int(d["x"]), int(d["z"])]
			var want := []
			for v in fr["out"]:
				want.append(int(v))
			n += 1
			if got != want or odd[0] or pos[0] != (fr["calls"] as Array).size():
				bad += 1
				if first == "":
					first = "slot %d: %s, python %s, %d of %d calls%s" % [int(d["slot"]), str(got),
						str(want), int(pos[0]), (fr["calls"] as Array).size(),
						" out of order" if odd[0] else ""]
	var pn := 0
	var key := int(doc["model"])
	if KFAnim.models.has(key) or KFAnim.load_from("res://anim00.json"):
		for c in doc["points"]:
			var d := {}
			for k in c["d"]:
				d[k] = int(c["d"][k])
			var got := KFTraps.point(coll, d, key, int(c["vertex"]))
			var want := []
			for v in c["p"]:
				want.append(int(v))
			pn += 1
			if got != want:
				bad += 1
				if first == "":
					first = "point %d: %s, python %s" % [pn, str(got), str(want)]
	print("traps: %d of %d frames and points match tools/traps.py (%d points) -- the questions in order, the answers and every field" % [
		n + pn - bad, n + pn, pn])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# The pads, godot/warps.gd against the frames tools/warps.py ran of its
# model, which the game's own holds: the same questions, and the same fields
# after each frame; and the warp's plans.
func _warps() -> bool:
	if not FileAccess.file_exists("res://warpcheck.json"):
		print("warps: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://warpcheck.json"))
	var n := 0
	var bad := 0
	var first := ""
	var said := [[]]                   # held in an array: a lambda keeps its locals as they were
	var pos := [0]
	var odd := [false]
	var here := [0]
	var w := {
		"rect": func(cx: int, cz: int, wd: int, h: int, y: int) -> bool:
			var at: int = pos[0]
			pos[0] = at + 1
			var e: Array = (said[0] as Array)[at] if at < (said[0] as Array).size() else []
			if e.size() < 7 or str(e[0]) != "rect" or int(e[1]) != cx or int(e[2]) != cz \
					or int(e[3]) != wd or int(e[4]) != h or int(e[5]) != y:
				odd[0] = true
				return false
			return int(e[6]) != 0,
		"carry": func(d: Dictionary) -> void:
			var at: int = pos[0]
			pos[0] = at + 1
			var e: Array = (said[0] as Array)[at] if at < (said[0] as Array).size() else []
			if e.is_empty() or str(e[0]) != "carry":
				odd[0] = true
			d["b40"] = 1,
		"level": func() -> int:
			return here[0],
		"slide": func(dx: int, dz: int) -> void:
			var at: int = pos[0]
			pos[0] = at + 1
			var e: Array = (said[0] as Array)[at] if at < (said[0] as Array).size() else []
			if e.size() < 3 or str(e[0]) != "slide" or int(e[1]) != dx or int(e[2]) != dz:
				odd[0] = true}
	for run in doc["runs"]:
		var d := {}
		for k in run["d"]:
			d[k] = int(run["d"][k])
		here[0] = int(run["level"])
		for fr in run["frames"]:
			d["b3f"] = int(fr["b3f"])
			said[0] = fr["calls"]
			pos[0] = 0
			odd[0] = false
			KFWarps.step(d, w)
			var got := [int(d["b40"]), int(d["yaw"])]
			var want := [int(fr["out"][0]), int(fr["out"][1])]
			n += 1
			if got != want or odd[0] or pos[0] != (fr["calls"] as Array).size():
				bad += 1
				if first == "":
					first = "slot %d: %s, python %s, %d of %d calls" % [int(d["slot"]), str(got),
						str(want), int(pos[0]), (fr["calls"] as Array).size()]
	for run in doc["strips"]:
		var d := {}
		for k in run["d"]:
			d[k] = int(run["d"][k])
		for fr in run["frames"]:
			said[0] = fr["calls"]
			pos[0] = 0
			odd[0] = false
			KFWarps.wrap(d, w)
			n += 1
			if int(d["b40"]) != int(fr["out"]) or odd[0] or pos[0] != (fr["calls"] as Array).size():
				bad += 1
				if first == "":
					first = "strip %d: +0x40 %d, python %d, %d of %d calls" % [int(d["slot"]),
						int(d["b40"]), int(fr["out"]), int(pos[0]), (fr["calls"] as Array).size()]
	var pn := 0
	for c in doc["plans"]:
		var d := {}
		for k in c["d"]:
			d[k] = int(c["d"][k])
		var got := KFWarps.plan(d, (c["block"] as Array).map(func(v): return int(v)), int(c["pitch"]))
		pn += 1
		if JSON.stringify(_norm(got)) != JSON.stringify(_norm(c["plan"])):
			bad += 1
			if first == "":
				first = "plan of slot %d: %s, python %s" % [int(d["slot"]), str(got), str(c["plan"])]
	print("warps: %d of %d frames and plans match tools/warps.py (%d plans) -- the questions in order, the answers and every field" % [
		n + pn - bad, n + pn, pn])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# The levers, the trees and the slabs, godot/levers.gd against the arms
# tools/levers.py ran of its models, which the game's own hold: from the bytes
# the model read, the same calls and the same bytes written, none besides.
func _levers() -> bool:
	if not FileAccess.file_exists("res://levercheck.json"):
		print("levers: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://levercheck.json"))
	var ok := 0
	var told := false
	var cases: Array = doc["cases"]
	for c in cases:
		var m := {"mem": {}, "calls": []}
		for p in c["read"]:
			m["mem"][int(p[0])] = int(p[1])
		var before: Dictionary = (m["mem"] as Dictionary).duplicate()
		var r := KFLevelIn.O(int(c["slot"]))
		var idle := not KFLevers.busy(KFLevelIn.rd(m, r + 4), KFLevelIn.rd(m, r + 8, 2),
			KFLevelIn.rd(m, r + 0x39), KFLevelIn.rd(m, r + KFLevers.SCALE, 2))
		KFLevers.arm(m, int(c["slot"]))
		var why := ""
		if idle and bool(c["moved"]):
			why = "busy says idle of an arm that moved"
		if why == "" and str(m["calls"]) != str(_ints(c["calls"])):
			why = "calls %s, python %s" % [str(m["calls"]).left(120), str(_ints(c["calls"])).left(120)]
		var want := {}
		for p in c["wrote"]:
			want[int(p[0])] = int(p[1])
		for a in want:
			if why == "" and int(m["mem"].get(a, before.get(a, 0))) != int(want[a]):
				why = "0x%x: %d, python %d" % [a, int(m["mem"].get(a, -1)), int(want[a])]
		if why == "":
			for a in m["mem"]:
				if not want.has(a) and int(m["mem"][a]) != int(before.get(a, -1)):
					why = "0x%x written, python did not" % int(a)
					break
		if why == "":
			ok += 1
		elif not told:
			told = true
			print("  first difference: slot %d: %s" % [int(c["slot"]), why])
	print("levers: %d of %d arms of opcodes 0x53, 0x56 and 0x58 match tools/levers.py -- the calls and every byte written" % [
		ok, cases.size()])
	return ok == cases.size()


# Level 7's teleports, godot/teleports.gd against the runs tools/teleports.py
# made of its model of opcode 0xe8's arm, which the game's own holds: from
# the bytes the model read, the same calls in order and the same bytes
# written, none besides.
func _teleports() -> bool:
	if not FileAccess.file_exists("res://teleportcheck.json"):
		print("teleports: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://teleportcheck.json"))
	var ok := 0
	var moved := 0
	var told := false
	var cases: Array = doc["cases"]
	for c in cases:
		var m := {"mem": {}, "calls": []}
		for p in c["read"]:
			m["mem"][int(p[0])] = int(p[1])
		var before: Dictionary = (m["mem"] as Dictionary).duplicate()
		KFTeleports.arm(m, int(c["slot"]))
		var why := ""
		if str(m["calls"]) != str(_ints(c["calls"])):
			why = "calls %s, python %s" % [str(m["calls"]).left(120), str(_ints(c["calls"])).left(120)]
		var want := {}
		for p in c["wrote"]:
			want[int(p[0])] = int(p[1])
		for a in want:
			if why == "" and int(m["mem"].get(a, -1)) != int(want[a]):
				why = "0x%x: %d, python %d" % [a, int(m["mem"].get(a, -1)), int(want[a])]
		if why == "":
			for a in m["mem"]:
				if not want.has(a) and int(m["mem"][a]) != int(before.get(a, -1)):
					why = "0x%x written, python did not" % int(a)
					break
		if why == "":
			ok += 1
			if not (c["calls"] as Array).is_empty():
				moved += 1
		elif not told:
			told = true
			print("  first difference: slot %d: %s" % [int(c["slot"]), why])
	print("teleports: %d of %d runs of opcode 0xe8's arm (%d of them a move) match tools/teleports.py -- the calls and every byte written" % [
		ok, cases.size(), moved])
	return ok == cases.size()


# The levels' own entry 19, godot/deaths.gd against the runs tools/deaths.py
# made of its model, which every level's overlay holds: from the bytes the
# model read, the same calls in order and the same bytes written, none besides.
func _deaths() -> bool:
	if not FileAccess.file_exists("res://deathcheck.json"):
		print("entry 19: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://deathcheck.json"))
	var ok := 0
	var told := false
	var cases: Array = doc["cases"]
	for c in cases:
		var m := {"mem": {}, "calls": []}
		for p in c["read"]:
			m["mem"][int(p[0])] = int(p[1])
		var before: Dictionary = (m["mem"] as Dictionary).duplicate()
		KFDeaths.entry19(int(c["level"]), m, int(c["slot"]))
		var why := ""
		if str(m["calls"]) != str(_ints(c["calls"])):
			why = "calls %s, python %s" % [str(m["calls"]).left(120), str(_ints(c["calls"])).left(120)]
		var want := {}
		for p in c["wrote"]:
			want[int(p[0])] = int(p[1])
		for a in want:
			if why == "" and int(m["mem"].get(a, -1)) != int(want[a]):
				why = "0x%x: %d, python %d" % [a, int(m["mem"].get(a, -1)), int(want[a])]
		if why == "":
			for a in m["mem"]:
				if not want.has(a) and int(m["mem"][a]) != int(before.get(a, -1)):
					why = "0x%x written, python did not" % int(a)
					break
		if why == "":
			ok += 1
		elif not told:
			told = true
			print("  first difference: level %d, slot %d: %s" % [int(c["level"]), int(c["slot"]), why])
	print("entry 19: %d of %d runs of the levels' own entry 19 match tools/deaths.py -- the calls and every byte written" % [
		ok, cases.size()])
	return ok == cases.size()


# give_item and take_item with the level's own entry 6, godot/items.gd
# (KFItems, KFLevelIn.entry6 through KFItems.level) against the runs
# tools/givetake.py made of its model, which the game's own and every level's
# overlay hold: from the bytes the model read, the same answer, the same
# banner, and the pack and the story flags as the model left them.
func _give_takes() -> bool:
	if not FileAccess.file_exists("res://givetakecheck.json"):
		print("give and take: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://givetakecheck.json"))
	KFTalk.load_level(0)
	var keep: Array = KFTalk.flags.duplicate()
	var ok := 0
	var told := false
	var cases: Array = doc["cases"]
	for c in cases:
		var inv := KFItems.new()
		KFTalk.flags.fill(0)
		var want := {}
		for p in c["read"]:
			want[int(p[0])] = int(p[1])
		for i in KFItems.COUNT:
			inv.a[i] = int(want.get(KFLevelIn.INV_A + i, 0))
			inv.b[i] = int(want.get(KFLevelIn.INV_B + i, 0))
		for p in c["wrote"]:
			want[int(p[0])] = int(p[1])
		KFItems.level = int(c["level"])
		var item := int(c["item"])
		var got: bool = inv.give_item(item) if str(c["op"]) == "give" else inv.take_item(item)
		KFItems.level = -1
		var why := ""
		if got != (int(c["answer"]) == 0):
			why = "answered %s, python %d" % [str(got), int(c["answer"])]
		elif (inv.last_message == KFItems.FULL_MESSAGE) != ((c["calls"] as Array).size() > 0):
			why = "banner %d, python %s" % [inv.last_message, str(c["calls"])]
		else:
			for i in KFItems.COUNT:
				var wa := int(want.get(KFLevelIn.INV_A + i, 0))
				var wb := int(want.get(KFLevelIn.INV_B + i, 0))
				if int(inv.a[i]) != wa or int(inv.b[i]) != wb:
					why = "item %d: %d, %d, python %d, %d" % [i, inv.a[i], inv.b[i], wa, wb]
					break
			for k in KFTalk.FLAG_COUNT:
				if why == "" and int(KFTalk.flags[k]) != int(want.get(KFLevelIn.F(k), 0)):
					why = "flag 0x%x: %d, python %d" % [k, int(KFTalk.flags[k]),
						int(want.get(KFLevelIn.F(k), 0))]
		if why == "":
			ok += 1
		elif not told:
			told = true
			print("  first difference: level %d, %s 0x%x: %s" % [int(c["level"]), str(c["op"]), item, why])
	for k in KFTalk.FLAG_COUNT:
		KFTalk.flags[k] = keep[k]
	print("give and take: %d of %d runs of give_item and take_item with the levels' own entry 6 match tools/givetake.py -- the answer, the banner, the pack and the flags" % [
		ok, cases.size()])
	return ok == cases.size()


# Opcode 0xe1 and the levels' own entry 3, godot/triggers.gd against the
# runs tools/triggers.py made of its model, which the game's own arm and the
# overlays' own code hold: from the bytes the model read, the same calls and
# the same bytes written, and none besides.
func _trigger_runs() -> bool:
	if not FileAccess.file_exists("res://triggercheck.json"):
		print("triggers: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://triggercheck.json"))
	var ok := 0
	var told := false
	var cases: Array = doc["cases"]
	for c in cases:
		var m := {"mem": {}, "calls": []}
		for p in c["read"]:
			m["mem"][int(p[0])] = int(p[1])
		var before: Dictionary = (m["mem"] as Dictionary).duplicate()
		KFTriggers.arm(int(c["level"]), m, int(c["slot"]))
		var why := ""
		if JSON.stringify(_norm(m["calls"])) != JSON.stringify(_norm(c["calls"])):
			why = "calls %s, python %s" % [str(m["calls"]), str(c["calls"])]
		else:
			var want := {}
			for p in c["wrote"]:
				want[int(p[0])] = int(p[1])
			for a in want:
				if int(m["mem"].get(a, -1)) != int(want[a]):
					why = "0x%x: %d, python %d" % [a, int(m["mem"].get(a, -1)), int(want[a])]
					break
			if why == "":
				for a in m["mem"]:
					if not want.has(a) and int(m["mem"][a]) != int(before.get(a, -1)):
						why = "0x%x written, python did not" % int(a)
						break
		if why == "":
			ok += 1
		elif not told:
			told = true
			print("  first difference: level %d, slot %d: %s" % [int(c["level"]), int(c["slot"]), why])
	print("triggers: %d of %d runs of opcode 0xe1 and the levels' own entry 3 match tools/triggers.py -- the calls and every byte written" % [
		ok, cases.size()])
	return ok == cases.size()


# @port helper -- a case's world, as KFUseItem.run takes it
func _use_world(cw: Dictionary, names: Array) -> Dictionary:
	var w := {}
	for k in ["pitch", "facing", "layer", "block", "busy", "pending", "stat36", "wis", "b578", "drops",
			"skip_mask", "cur_index"]:
		w[k] = int(cw[k])
	w["overlay"] = int(cw.get("overlay", cw["block"]))
	w["pos"] = (cw["pos"] as Array).map(func(v): return int(v))
	for k in ["skills", "spells", "flags", "cats"]:
		w[k] = (cw[k] as Array).map(func(v): return int(v))
	var inv := KFItems.new()
	for i in KFItems.COUNT:
		inv.a[i] = int(cw["inv_a"][i])
		inv.b[i] = int(cw["inv_b"][i])
	w["inv"] = inv
	var objs := []
	objs.resize(396)
	for row in cw["objects"]:
		var o := {}
		for i in names.size():
			o["lock" if str(names[i]) == "b38" else str(names[i])] = int(row[i])
		objs[int(row[0])] = o
	w["objects"] = objs
	w["creatures"] = (cw["creatures"] as Array).map(func(r): return (r as Array).map(func(v): return int(v)))
	return w


# The fairy's map view against the game's own (mapview.json, tools/mapview.py):
# each case's level, rectangles, seen bits and walked cells into KFMap, the
# view's map_mark_seen run and its seen bits held to what the game's left,
# then menu.gd's map_view frame held to the game's first, primitive for
# primitive.
func _map_view() -> bool:
	if not FileAccess.file_exists("res://mapview.json"):
		print("the map view: no cases (tools/mapview.py --export)")
		return true
	if not KFMenu.load_data():
		print("the map view: ui.json does not read")
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://mapview.json"))
	var keep := [KFMap.seen, KFMap.walked, KFMap.rects, KFMap.level]
	var n := 0
	var bad := 0
	var marks := 0
	var papers := 0
	var keys := 0
	var first := ""
	for c in d["cases"]:
		n += 1
		KFMap.seen = (c["seen"] as String).hex_decode()
		KFMap.walked = (c["walked"] as String).hex_decode()
		KFMap.rects = (c["rects"] as String).hex_decode()
		KFMap.level = int(c["level"])
		if str(c["screen"]) == "map":
			KFMap.mark_seen()                  # the map's view runs it; a paper's and the key's do not
		var why := ""
		if KFMap.seen.hex_encode() != str(c["seen_after"]):
			why = "the seen bits the view leaves"
		marks += int(str(c["seen"]) != str(c["seen_after"]))
		var lk := {"box": 0x78, "text": 0x80, "shadow": 0x30, "pulse": int(c["pulse"]),
			"confirm": 3, "cancel": int(c["cancel"]), "semi": 1,
			"bright": int(c.get("bright", 0x80)), "pulse2": 0}
		var o := {}
		var st := {"level": int(c["level"]), "x": int(c["x"]), "z": int(c["z"]),
			"yaw": int(c["yaw"]), "semi": int(c["semi"]), "thing": int(c.get("thing", 0x60)),
			"bright": int(c.get("bright", 0x80))}
		if str(c["screen"]) == "paper":
			KFMenu.paper_view(o, lk, st)
			papers += 1
		elif str(c["screen"]) == "key":
			lk["confirm"] = int(c["confirm_glyph"])
			st["sel"] = KFMenu.key_first(int(c["level"]))
			KFMenu.key_view(o, lk, st)
			keys += 1
		else:
			KFMenu.map_view(o, lk, st)
		# the picture's name is the port's: the GPU has its page and CLUT
		var drawn := []
		for e in KFMenu.order(o):
			var q: Dictionary = (e[1] as Dictionary).duplicate()
			q.erase("image")
			drawn.append([e[0], q])
		var got := JSON.stringify(_norm(drawn))
		var want := JSON.stringify(_norm(c["prims"]))
		if why == "" and got != want:
			var i := 0
			while i < mini(got.length(), want.length()) and got[i] == want[i]:
				i += 1
			why = "the frame, from character %d: godot %s ... the game %s ..." % [i,
				got.substr(maxi(i - 80, 0), 200), want.substr(maxi(i - 80, 0), 200)]
		if why != "":
			bad += 1
			if first == "":
				first = "level %d at (%d, %d): %s" % [int(c["level"]), int(c["x"]), int(c["z"]), why]
	KFMap.seen = keep[0]
	KFMap.walked = keep[1]
	KFMap.rects = keep[2]
	KFMap.level = keep[3]
	print("the map view: %d of %d frames of the fairy's map (sub_8001babc), the papers (sub_8001b5c4, %d of them) and Ichrius' key's choice (sub_8001c030, %d) as the game's own draws them, primitive for primitive; %d opened on more rectangles seen" % [
		n - bad, n, papers, keys, marks])
	# the key's choice run whole on the words the game's own took
	var runs := 0
	var runs_bad := 0
	for r in d.get("runs", []):
		runs += 1
		var st := {"sel": KFMenu.key_first(int(r["level"]))}
		KFMenu.heard.clear()
		var a := -2
		var used := 0
		for w in r["words"]:
			used += 1
			a = KFMenu.key_press(st, int(w), int(r["confirm"]), int(r["cancel"]))
			if a != -2:
				break
		var heard := str(KFMenu.heard)
		KFMenu.heard.clear()
		if a != int(r["answer"]) or used != int(r["used"]) or heard != str(_ints(r["heard"])):
			runs_bad += 1
			if first == "":
				first = "the key's run on level %d, words %s: godot answered %d after %d, heard %s; the game %d after %d, %s" % [
					int(r["level"]), str(r["words"]), a, used, heard, int(r["answer"]), int(r["used"]),
					str(r["heard"])]
	print("the map view: %d of %d runs of Ichrius' key's choice on scripted pads as the game's own answers them, the sounds among them" % [
		runs - runs_bad, runs])
	# the map's and the papers' views run whole: the page read, and the
	# words taken -- one a frame from the third (KFMenu.view_press)
	var views := 0
	var views_bad := 0
	for v in d.get("views", []):
		views += 1
		var thing := int(v["thing"])
		var entry := (0x2D1 + int(v["level"])) if thing == KFMenu.MAP_THING else KFMenu.paper_entry(thing)
		var used := 0
		var ret := false
		for w in v["words"]:
			used += 1
			if KFMenu.view_press(2 + used - 1, int(w)):
				ret = true
				break
		if entry != int(v["entry"]) or used != int(v["used"]) or ret != bool(v["returned"]) \
				or not bool(v["alike"]):
			views_bad += 1
			if first == "":
				first = "the view of %d on level %d: godot page %d after %d words, python %d after %d" % [
					thing, int(v["level"]), entry, used, int(v["entry"]), int(v["used"])]
	print("the map view: %d of %d runs of the map's and the papers' views as the game's own runs them, the page read and the words taken" % [
		views - views_bad, views])
	if first != "":
		print("  first difference: " + first)
	return bad == 0 and runs_bad == 0 and views_bad == 0


# The card's question, menu.gd against the game's own card_format_question over menu1
# (tools/cardq.py): each frame after a few words that turn between the
# answers -- format_press over them, then format_page -- primitive for
# primitive, and each run on scripted words: the answer, how many words it
# took and the sounds; and each run on a pad that changes a blank at a time
# (pad_blank, the drain and the latch).
func _card_question() -> bool:
	if not FileAccess.file_exists("res://cardq.json"):
		print("the card's question: no cases (tools/cardq.py --export)")
		return true
	if not KFMenu.load_data():
		print("the card's question: ui.json does not read")
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://cardq.json"))
	var n := 0
	var bad := 0
	var first := ""
	for c in d["cases"]:
		n += 1
		var sel := 1
		for w in c["words"]:
			sel = int(KFMenu.format_press(sel, int(w), 0, 0)[0])
		KFMenu.heard.clear()
		var lk := {"box": 0x78, "text": 0x80, "shadow": 0x30, "pulse": int(c["pulse"]),
			"confirm": int(c["confirm"]), "cancel": int(c["cancel"]), "semi": int(c["semi"]),
			"bright": 0x80, "pulse2": int(c["pulse2"])}
		var o := {}
		KFMenu.format_page(o, lk, sel)
		var drawn := []
		for e in KFMenu.order(o):
			drawn.append([e[0], e[1]])
		var got := JSON.stringify(_norm(drawn))
		var want := JSON.stringify(_norm(c["prims"]))
		if got != want:
			bad += 1
			if first == "":
				var i := 0
				while i < mini(got.length(), want.length()) and got[i] == want[i]:
					i += 1
				first = "words %s: the frame, from character %d: godot %s ... the game %s ..." % [
					str(c["words"]), i, got.substr(maxi(i - 80, 0), 200), want.substr(maxi(i - 80, 0), 200)]
	var runs := 0
	var runs_bad := 0
	for r in d["runs"]:
		runs += 1
		KFMenu.heard.clear()
		var sel := 1
		var a = null
		var used := 0
		for w in r["words"]:
			used += 1
			var f := KFMenu.format_press(sel, int(w), int(r["confirm"]), int(r["cancel"]))
			sel = int(f[0])
			a = f[1]
			if a != null:
				break
		var heard := str(KFMenu.heard)
		KFMenu.heard.clear()
		if a == null or int(a) != int(r["answer"]) or used != int(r["used"]) or heard != str(_ints(r["heard"])):
			runs_bad += 1
			if first == "":
				first = "run on words %s: godot answered %s after %d, heard %s; the game %d after %d, %s" % [
					str(r["words"]), str(a), used, heard, int(r["answer"]), int(r["used"]), str(r["heard"])]
	print("the card's question: %d of %d frames of card_format_question as the game's own draws them, primitive for primitive; %d of %d runs on scripted pads as it answers them, the words it takes and the sounds" % [
		n - bad, n, runs - runs_bad, runs])
	# on a pad that changes a blank at a time, the drain and the latch the
	# game's own: pad_blank's every look and read at its blank, the sounds at
	# theirs, the answer
	var held := 0
	var held_bad := 0
	var latched_was := KFPad.latched
	for h in d.get("held", []):
		held += 1
		var script: Array = h["script"]
		KFPad.latched = int(h["latch"]) != 0
		var st := KFMenu.pad_state()
		var sel := 1
		var a = null
		var pads := []
		var sounds := []
		for b in script.size() + 41:
			var w := KFMenu.pad_blank(st, int(script[b]) if b < script.size() else 0, 1)
			if bool(st["polled"]):
				pads.append([b, "d"])
			if w < 0:
				continue
			pads.append([b, "r"])
			KFMenu.heard.clear()
			var f := KFMenu.format_press(sel, w, int(h["confirm"]), int(h["cancel"]))
			for x in KFMenu.heard:
				sounds.append([b, int(x)])
			sel = int(f[0])
			if f[1] != null:
				a = int(f[1])
				break
		KFMenu.heard.clear()
		var want_pads := []
		for p in h["pads"]:
			want_pads.append([int(p[0]), str(p[1])])
		var want_a = null if h["answer"] == null else int(h["answer"])
		if str(pads) != str(want_pads) or str(sounds) != str(_ints(h["sounds"])) or str(a) != str(want_a):
			held_bad += 1
			if first == "":
				first = "held run %s (latch %d): godot answered %s, looks %s, sounds %s; the game %s, %s, %s" % [
					str(script), int(h["latch"]), str(a), str(pads), str(sounds), str(want_a),
					str(want_pads), str(h["sounds"])]
	KFPad.latched = latched_was
	print("the card's question: %d of %d runs on a pad that changes a blank at a time as the game's own runs them, pad_drain_press and pad_read_latch its own: every look at the pad and every read at its blank, the sounds at theirs, the answer" % [
		held - held_bad, held])
	# read_overlay_arg2 run whole with the card stood in: the boxes it hands
	# sub_8001eb3c, the button waits, the sound, the list and the answer
	var titles := 0
	var titles_bad := 0
	for t in d.get("titles", []):
		titles += 1
		var way := KFMenu.title_way(int(t["card"]), int(t["count"]), int(t["listed"]) != 1, int(t["arg2"]))
		var want_boxes := [KFMenu.title_box_args("probe")]
		if way == "required" or way == "vacant":
			want_boxes.append(KFMenu.title_box_args(way))
		var boxes := []
		for b in want_boxes:
			var lines: Array = b[1]
			var raw := PackedByteArray()
			for l in lines:
				raw.append_array(PackedByteArray([int(l[0]) & 0xFF, int(l[0]) >> 8, int(l[1]) & 0xFF, int(l[1]) >> 8]))
				for i in 24:
					raw.append(int(l[2][i]))
			boxes.append([int(b[0]), lines.size(), int(b[2]), int(b[3]), int(b[4]), int(b[5]), int(b[6]), raw.hex_encode()])
		var got_boxes := []
		for b in t["boxes"]:
			got_boxes.append([int(b[0]), int(b[1]), int(b[2]), int(b[3]), int(b[4]), int(b[5]), int(b[6]), str(b[7])])
		var listed := 1 if way == "list" else 0
		var waits := 1 if way == "required" or way == "vacant" else 0
		var ans := int(t["slot"]) if way == "list" else -1
		var heard := [0xC] if way == "list" else []
		if str(boxes) != str(got_boxes) or listed != int(t["list"]) or waits != int(t["waits"]) \
				or ans != int(t["answer"]) or str(heard) != str(_ints(t["heard"])):
			titles_bad += 1
			if first == "":
				first = "the title with overlay_arg2 %d, card %d, listed %d of %d: godot %s %s, %d, the list %d, %d, %s; the game %s, %d, the list %d, %d, %s" % [
					int(t["arg2"]), int(t["card"]), int(t["listed"]), int(t["count"]), way, str(boxes),
					waits, listed, ans, str(heard), str(got_boxes), int(t["waits"]), int(t["list"]),
					int(t["answer"]), str(t["heard"])]
	print("the title's screen: %d of %d runs of read_overlay_arg2 as the game's own takes them, the card stood in -- every box and its lines, the waits, the sound, the list and the answer" % [
		titles - titles_bad, titles])
	var quads: Array = _ints_deep(d.get("data_card", []))
	var mine := []
	for q in load("res://loadscreen.gd").CARD_QUADS:
		mine.append((q as Array).slice(0, 8) + [0xFF, 0x1F, q[8], q[9], q[9], q[9]])
	var card_bad := 0 if str(mine) == str(quads) else 1
	print("the Data Loading card: its %d quads %s as load_data_screen hands them over" % [quads.size(), "are" if card_bad == 0 else "are NOT"])
	if card_bad != 0 and first == "":
		first = "the Data Loading card: godot %s, the game %s" % [str(mine), str(quads)]
	bad += titles_bad + held_bad + card_bad
	if first != "":
		print("  first difference: " + first)
	return bad == 0 and runs_bad == 0


# The sage's choice, menu.gd against the game's own sage_choose over menu1
# (tools/sage.py): each frame after a few words that move the bar --
# sage_list over the case's pack and guide's table, sage_press over the
# words, panel mode 0xc -- primitive for primitive; each run on scripted
# words: the answer, how many words it took, the sounds and the table left.
func _sage() -> bool:
	if not FileAccess.file_exists("res://sage.json"):
		print("the sage: no cases (tools/sage.py --export)")
		return true
	if not KFMenu.load_data():
		print("the sage: ui.json does not read")
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://sage.json"))
	var n := 0
	var bad := 0
	var first := ""
	for c in d["cases"]:
		n += 1
		var s := KFMenu.sage_list(PackedByteArray(_ints(c["inventory"])), PackedByteArray(_ints(c["require"])))
		for w in c["words"]:
			KFMenu.sage_press(s, int(w), 0, 0)
		KFMenu.heard.clear()
		var lk := {"box": 0x78, "text": 0x80, "shadow": 0x30, "pulse": int(c["pulse"]),
			"confirm": int(c["confirm"]), "cancel": int(c["cancel"]), "semi": int(c["semi"]),
			"bright": 0x80, "pulse2": int(c["pulse2"])}
		var o := {}
		KFMenu.panel(o, lk, s, 0xC)
		var drawn := []
		for e in KFMenu.order(o):
			drawn.append([e[0], e[1]])
		var got := JSON.stringify(_norm(drawn))
		var want := JSON.stringify(_norm(c["prims"]))
		if got != want:
			bad += 1
			if first == "":
				var i := 0
				while i < mini(got.length(), want.length()) and got[i] == want[i]:
					i += 1
				first = "words %s over %d things: the frame, from character %d: godot %s ... the game %s ..." % [
					str(c["words"]), int(s["count"]), i, got.substr(maxi(i - 80, 0), 200),
					want.substr(maxi(i - 80, 0), 200)]
	var runs := 0
	var runs_bad := 0
	for r in d["runs"]:
		runs += 1
		var req := PackedByteArray(_ints(r["require"]))
		var s := KFMenu.sage_list(PackedByteArray(_ints(r["inventory"])), req)
		KFMenu.heard.clear()
		KFMenu.hear(0xC)                    # sage_choose's own, before its loop
		var a = null
		var used := 0
		for w in r["words"]:
			used += 1
			a = KFMenu.sage_press(s, int(w), int(r["confirm"]), int(r["cancel"]))
			if a != null:
				break
		var answer := -2 if a == null else (KFMenu.sage_page(int(a), req) if int(a) >= 0 else -1)
		var heard := str(KFMenu.heard)
		KFMenu.heard.clear()
		if answer != int(r["answer"]) or used != int(r["used"]) or heard != str(_ints(r["heard"])) \
				or str(Array(req)) != str(_ints(r["require_after"])):
			runs_bad += 1
			if first == "":
				first = "run on words %s over %d things: godot answered %d after %d, heard %s; the game %d after %d, %s; the table alike %s" % [
					str(r["words"]), int(s["count"]), answer, used, heard, int(r["answer"]), int(r["used"]),
					str(r["heard"]), str(str(Array(req)) == str(_ints(r["require_after"])))]
	print("the sage: %d of %d frames of sage_choose as the game's own draws them, primitive for primitive; %d of %d runs on scripted pads as it answers them, the words it takes, the sounds and the guide's table it leaves" % [
		n - bad, n, runs - runs_bad, runs])
	if first != "":
		print("  first difference: " + first)
	return bad == 0 and runs_bad == 0


# The PAUSE screen, menu.gd against the game's own sub_8001a634 over menu1
# (tools/pausescreen.py): each frame, pause_frame's primitives against the
# frame the game drew; each run, the words pause_press takes before one ends
# it, the two sounds, and pause_music's calls as the screen comes up and goes
# over the three bytes the run strewed; and pause_menu's cell readout,
# cell_readout's primitives against sub_8001a9dc's over places strewn.
# @port check -- the PAUSE screen against the game's own
func _pause_screen() -> bool:
	if not FileAccess.file_exists("res://pausescreen.json"):
		print("the PAUSE screen: no cases (tools/pausescreen.py --export)")
		return true
	if not KFMenu.load_data():
		print("the PAUSE screen: ui.json does not read")
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://pausescreen.json"))
	var n := 0
	var bad := 0
	var first := ""
	for c in d["cases"]:
		n += 1
		var lk := {"box": 0x78, "text": 0x80, "shadow": 0x30, "semi": int(c["semi"]), "bright": 0x80}
		var o := {}
		KFMenu.pause_frame(o, lk)
		var drawn := []
		for e in KFMenu.order(o):
			drawn.append([e[0], e[1]])
		var got := JSON.stringify(_norm(drawn))
		var want := JSON.stringify(_norm(c["prims"]))
		if got != want:
			bad += 1
			if first == "":
				first = "the frame: godot %s ... the game %s ..." % [got.substr(0, 200), want.substr(0, 200)]
	var runs := 0
	var runs_bad := 0
	for r in d["runs"]:
		runs += 1
		var pause := int(r["pause"])
		var music := KFMenu.pause_music(int(r["on"]), int(r["playing"]), int(r["cue"]), false)
		var heard := [0xC]                  # as it comes up
		var used := 0
		for w in r["words"]:
			used += 1
			if KFMenu.pause_press(int(w), pause):
				heard.append(0xC)
				break
		music += KFMenu.pause_music(int(r["on"]), int(r["playing"]), int(r["cue"]), true)
		var want_music := []
		for x in r["music"]:
			want_music.append([str(x[0]), int(x[1])])
		if used != int(r["used"]) or str(heard) != str(_ints(r["heard"])) or str(music) != str(want_music):
			runs_bad += 1
			if first == "":
				first = "run on words %s: godot took %d, heard %s, the music %s; the game %d, %s, %s" % [
					str(r["words"]), used, str(heard), str(music), int(r["used"]), str(r["heard"]),
					str(r["music"])]
	var ro := 0
	var ro_bad := 0
	for c in d.get("readout", []):
		ro += 1
		var lk := {"box": 0x78, "text": 0x80, "shadow": 0x30, "semi": int(c["semi"]), "bright": 0x80}
		var o := {}
		KFMenu.cell_readout(o, lk, int(c["level"]), int(c["x"]), int(c["z"]))
		var drawn := []
		for e in KFMenu.order(o):
			drawn.append([e[0], e[1]])
		var got := JSON.stringify(_norm(drawn))
		var want := JSON.stringify(_norm(c["prims"]))
		if got != want:
			ro_bad += 1
			if first == "":
				first = "the readout of level %d at (%d, %d): godot %s ... the game %s ..." % [int(c["level"]),
					int(c["x"]), int(c["z"]), got.substr(0, 200), want.substr(0, 200)]
	print("the PAUSE screen: %d of %d frames of sub_8001a634 as the game's own draws them, primitive for primitive; %d of %d runs on scripted pads as it ends them, the words it takes, the sounds and the music's cues; the menu's cell readout (sub_8001a9dc) %d of %d" % [
		n - bad, n, runs - runs_bad, runs, ro - ro_bad, ro])
	if first != "":
		print("  first difference: " + first)
	return bad == 0 and runs_bad == 0 and ro_bad == 0


# Level 3's smith's choice, menu.gd against the game's own smith_choose over
# menu1 (tools/smith.py): each frame after a few words that move the bar --
# smith_list over the case's pack and storage, smith_press over the words,
# panel mode 0xc -- primitive for primitive; each run on scripted words, the
# prompt among them: the answer, the words it took, the sounds and thing
# 124's two counts after.
func _smith() -> bool:
	if not FileAccess.file_exists("res://smith.json"):
		print("the smith: no cases (tools/smith.py --export)")
		return true
	if not KFMenu.load_data():
		print("the smith: ui.json does not read")
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://smith.json"))
	var n := 0
	var bad := 0
	var first := ""
	for c in d["cases"]:
		n += 1
		var s := KFMenu.smith_list(PackedByteArray(_ints(c["inventory_a"])), PackedByteArray(_ints(c["inventory_b"])))
		for w in c["words"]:
			KFMenu.smith_press(s, int(w), 0, 0)
		KFMenu.heard.clear()
		var lk := {"box": 0x78, "text": 0x80, "shadow": 0x30, "pulse": int(c["pulse"]),
			"confirm": int(c["confirm"]), "cancel": int(c["cancel"]), "semi": int(c["semi"]),
			"bright": 0x80, "pulse2": int(c["pulse2"])}
		var o := {}
		KFMenu.panel(o, lk, s, 0xC)
		var drawn := []
		for e in KFMenu.order(o):
			drawn.append([e[0], e[1]])
		var got := JSON.stringify(_norm(drawn))
		var want := JSON.stringify(_norm(c["prims"]))
		if got != want:
			bad += 1
			if first == "":
				var i := 0
				while i < mini(got.length(), want.length()) and got[i] == want[i]:
					i += 1
				first = "words %s: the frame, from character %d: godot %s ... the game %s ..." % [
					str(c["words"]), i, got.substr(maxi(i - 80, 0), 200), want.substr(maxi(i - 80, 0), 200)]
	var runs := 0
	var runs_bad := 0
	for r in d["runs"]:
		runs += 1
		var inv_a := PackedByteArray(_ints(r["inventory_a"]))
		var inv_b := PackedByteArray(_ints(r["inventory_b"]))
		var s := KFMenu.smith_list(inv_a, inv_b)
		KFMenu.heard.clear()
		KFMenu.hear(0xC)                    # smith_choose's own, before its loop
		var a = null
		var used := 0
		for w in r["words"]:
			used += 1
			a = KFMenu.smith_press(s, int(w), int(r["confirm"]), int(r["cancel"]))
			if a != null:
				break
		var answer := -2 if a == null else int(a)
		if answer >= 0:
			KFMenu.smith_take(inv_a, inv_b)
		var heard := str(KFMenu.heard)
		KFMenu.heard.clear()
		var after := [int(inv_a[0x7C]), int(inv_b[0x7C])]
		if answer != int(r["answer"]) or used != int(r["used"]) or heard != str(_ints(r["heard"])) \
				or str(after) != str(_ints(r["after"])):
			runs_bad += 1
			if first == "":
				first = "run on words %s: godot answered %d after %d, heard %s, 124 %s; the game %d after %d, %s, %s" % [
					str(r["words"]), answer, used, heard, str(after), int(r["answer"]), int(r["used"]),
					str(r["heard"]), str(r["after"])]
	print("the smith: %d of %d frames of smith_choose as the game's own draws them, primitive for primitive; %d of %d runs on scripted pads as it answers them, the prompt among them, the words it takes, the sounds and thing 124 taken" % [
		n - bad, n, runs - runs_bad, runs])
	# level 3's talker 8, whose hook asks for the choice: the call held at the
	# hook (-2) and the arm run again with the answer must show the lines and
	# leave the flags a call that knew the answer at once does
	var held := 0
	var held_bad := 0
	var holds := 0
	var sc := KFTalk.script_for(3, 8)
	var smith_inv := KFItems.new()             # thing 124 carried: arm 0 sets flag 0x77, the way to the choice
	var pack: PackedByteArray = smith_inv.a
	pack[0x7C] = 1
	smith_inv.a = pack
	for answer in ([-1, 40, 78] if not sc.is_empty() else []):
		var runs2 := []
		for pause in [false, true]:
			KFTalk.states.erase("3/8")
			KFTalk.load_level(3)
			KFTalk.flags.fill(0)
			var shown := []
			var asked := [-1]
			for _call in 4:
				var c := KFTalk.begin(3, 8, sc, int(sc["kind"]))
				var hook := func(x: int) -> void:
					var w := {"flags": KFTalk.flags, "inv": smith_inv, "cats": [], "floors": [],
						"objects": [], "skills": [0, 0, 0, 0, 0], "spells": [], "answer": 0, "weapon": 0,
						"minutes": 0, "exp": 0, "chosen": answer if not pause else -1, "buttons": 0, "bind_use": 0}
					var calls := KFTalk.hook(3, x, w)
					if pause and calls.has(["choose"]):
						c["wait"] = true
						asked[0] = x
				var lines := 0
				while lines < 12:
					var e := KFTalk.advance(c, hook)
					if e == -2:
						var w2 := {"flags": KFTalk.flags, "inv": smith_inv, "cats": [], "floors": [],
							"objects": [], "skills": [0, 0, 0, 0, 0], "spells": [], "answer": 0, "weapon": 0,
							"minutes": 0, "exp": 0, "chosen": answer, "buttons": 0, "bind_use": 0}
						KFTalk.hook(3, int(asked[0]), w2)
						shown.append("chose")
						continue
					if e < 0:
						break
					shown.append(e)
					lines += 1
					KFTalk.closed(c, lines % 3 != 0)
			if pause and shown.has("chose"):
				holds += 1
			runs2.append([shown.filter(func(v): return str(v) != "chose"), KFTalk.flags.slice(0x70, 0x78)])
		held += 1
		if str(runs2[0]) != str(runs2[1]):
			held_bad += 1
			if first == "":
				first = "level 3's talker 8 with %d chosen: at once %s, held %s" % [answer, str(runs2[0]), str(runs2[1])]
	print("the smith: %d of %d calls of level 3's talker 8 held at the choice (%d held) and gone on with its answer show the lines and leave the flags a call that had it at once does" % [held - held_bad, held, holds])
	bad += held_bad
	if held > 0 and holds < held:
		bad += 1
		if first == "":
			first = "level 3's talker 8 never came to the choice in %d of %d" % [held - holds, held]
	if first != "":
		print("  first difference: " + first)
	return bad == 0 and runs_bad == 0


# The run the records' walkers read, out of a case's table and seq_state.
# @port check -- a case's table and seq_state laid out as KFSeq keeps them
func _records_run(c: Dictionary) -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(KFSeq.SIZE)
	var t := (c["table"] as String).hex_decode()
	var st := (c["state"] as String).hex_decode()
	for i in t.size():
		m[KFSeq.TABLE - KFSeq.INDEX + i] = t[i]
	for i in st.size():
		m[KFSeq.STATE - KFSeq.INDEX + i] = st[i]
	return m


# status/records' CONVERSATION, menu.gd against the game's own text_pager over
# menu1 (tools/records.py): each frame after a few words that move --
# records_open, records_press over the words, records_frame -- primitive for
# primitive, with the STALK.T entries read on the way; each run on scripted
# words to the cancel: the words it took, the sounds and the entries read.
func _records() -> bool:
	if not FileAccess.file_exists("res://records.json"):
		print("the records: no cases (tools/records.py --export)")
		return true
	if not KFMenu.load_data():
		print("the records: ui.json does not read")
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://records.json"))
	var n := 0
	var bad := 0
	var first := ""
	for c in d["cases"]:
		n += 1
		var m := _records_run(c)
		var st := KFMenu.records_open(m)
		for w in c["words"]:
			if KFMenu.records_press(st, m, int(w), 0):
				break
		KFMenu.heard.clear()
		var lk := {"box": 0x78, "text": 0x80, "shadow": 0x30, "pulse": int(c["pulse"]),
			"confirm": 3, "cancel": int(c["cancel"]), "semi": int(c["semi"]),
			"bright": 0x80, "pulse2": int(c["pulse2"])}
		var o := {}
		KFMenu.records_frame(o, lk, st)
		var drawn := []
		for e in KFMenu.order(o):
			var q: Dictionary = (e[1] as Dictionary).duplicate()
			q.erase("image")
			drawn.append([e[0], q])
		var got := JSON.stringify(_norm(drawn))
		var want := JSON.stringify(_norm(c["prims"]))
		var why := ""
		if str(st["reads"]) != str(_ints(c["reads"])):
			why = "the entries read: godot %s, the game %s" % [str(st["reads"]), str(c["reads"])]
		elif got != want:
			var i := 0
			while i < mini(got.length(), want.length()) and got[i] == want[i]:
				i += 1
			why = "the frame, from character %d: godot %s ... the game %s ..." % [i,
				got.substr(maxi(i - 80, 0), 200), want.substr(maxi(i - 80, 0), 200)]
		if why != "":
			bad += 1
			if first == "":
				first = "words %s over %d talkers: %s" % [str(c["words"]), (st["ids"] as Array).size(), why]
	var runs := 0
	var runs_bad := 0
	for r in d["runs"]:
		runs += 1
		var m := _records_run(r)
		KFMenu.heard.clear()
		var st := KFMenu.records_open(m)
		var used := 0
		for w in r["words"]:
			used += 1
			if KFMenu.records_press(st, m, int(w), int(r["cancel"])):
				break
		var heard := str(KFMenu.heard)
		KFMenu.heard.clear()
		if used != int(r["used"]) or heard != str(_ints(r["heard"])) or str(st["reads"]) != str(_ints(r["reads"])):
			runs_bad += 1
			if first == "":
				first = "run on words %s: godot took %d, heard %s, read %s; the game %d, %s, %s" % [
					str(r["words"]), used, heard, str(st["reads"]), int(r["used"]), str(r["heard"]),
					str(r["reads"])]
	print("the records: %d of %d frames of text_pager as the game's own draws them, primitive for primitive, the STALK.T entries read alike; %d of %d runs on scripted pads, the words it takes, the sounds and the entries read" % [
		n - bad, n, runs - runs_bad, runs])
	if first != "":
		print("  first difference: " + first)
	return bad == 0 and runs_bad == 0


func _norm(v):
	if v is Array:
		var out := []
		for x in v:
			out.append(_norm(x))
		return out
	if v is Dictionary:
		var out := {}
		var keys: Array = v.keys()
		keys.sort()
		for key in keys:
			out[str(key)] = _norm(v[key])
		return out
	if v is float:
		return int(v)
	return v


# load_entry, document.gd against the game's own run whole (tools/readables.py
# game): over the same pad words, the words it read, the brightness of every
# frame, the player's buttons after it, and each frame's four quads -- the
# kept screen's two as the darkening over all of it, the page's two by place,
# size, the texels they take, what they do and how bright.
# @port check -- document.gd against readcheck.json
func _inscriptions() -> bool:
	if not FileAccess.file_exists("res://readcheck.json"):
		print("inscriptions: no cases to check against")
		return true
	var doc = JSON.parse_string(FileAccess.get_file_as_string("res://readcheck.json"))
	var n := 0
	var bad := 0
	var first := ""
	var img := Image.create(256, 208, false, Image.FORMAT_RGBA8)
	for case in doc["cases"]:
		var d = load("res://document.gd").new()
		d._ready()                           # no tree to make its nodes in
		d.show_page(ImageTexture.create_from_image(img))
		var used := 0
		var drew := []
		var why := ""
		for i in 200:
			if d.phase == 0:
				break
			var drawing: bool = d.draws()
			if d.step(int(case["pad"][used]) if used < case["pad"].size() else 0):
				used += 1
			if drawing:
				drew.append(d.shown)
				if why == "" and drew.size() <= case["quads"].size():
					why = _page_quads(d, case["quads"][drew.size() - 1])
		var use := int(case["use"])
		var after := int(case["before"])
		if d.closed_by != 0:
			after = after | use if d.closed_by & use else after & ~use
		n += 1
		if used != case["pad"].size() or str(drew) != str(_ints(case["drew"])) or after != int(case["after"]):
			why = "read %d words, drew %s, buttons 0x%x; the game %d, %s, 0x%x" % [used, str(drew), after,
				case["pad"].size(), str(_ints(case["drew"])), int(case["after"])]
		if why != "":
			bad += 1
			if first == "":
				first = "case %d: %s" % [n, why]
		d.free()
	print("inscriptions: %d of %d pages of the game's own load_entry, word for word and quad for quad" % [n - bad, n])
	if bad > 0:
		print("  first difference: " + first)
	return bad == 0


# @port check -- a frame of the page's quads against the nodes'
func _page_quads(d, quads: Array) -> String:
	d._lay(Vector2(854, 480))
	var k := 2.0
	var left := (854.0 - 320.0 * k) * 0.5
	for q in quads:
		var p: Array = q[0]
		var uv: Array = q[1]
		var c := int(q[3]) & 0xFF
		if int(q[4]) == 0:               # the kept screen's
			if absf(1.0 - d.dim.color.a - c / 128.0) > 0.001 or not d.dim.visible:
				return "the screen at %f, the game %f" % [1.0 - d.dim.color.a, c / 128.0]
			continue
		var r: TextureRect = d.words[0 if (int(q[2]) >> 5) & 3 == 2 else 1]
		var want := Rect2(left + float(p[0][0]) * k, float(p[0][1]) * k, float(p[3][0] - p[0][0]) * k, float(p[3][1] - p[0][1]) * k)
		var cut: Rect2 = (r.texture as AtlasTexture).region
		if not r.visible or not Rect2(r.position, r.size).is_equal_approx(want) or absf(r.modulate.r - c / 128.0) > 0.001 \
				or cut != Rect2(float(uv[0][0]), float(uv[0][1]), float(uv[3][0] - uv[0][0]), float(uv[3][1] - uv[0][1])):
			return "a page at %s of %s, bright %f; the game %s" % [str(Rect2(r.position, r.size)), str(cut), r.modulate.r, str(q)]
	return ""


# The hits emu/bp20.lua recorded, through the port's copy of the formula. What
# is compared is the damage, against what the log's own HP either side says.
func _damage() -> bool:
	if not FileAccess.file_exists("res://damagecheck.json"):
		print("damage: no cases to check against")
		return true
	var d = JSON.parse_string(
		FileAccess.get_file_as_string("res://damagecheck.json"))
	if typeof(d) != TYPE_DICTIONARY:
		print("damage: damagecheck.json is not a dictionary")
		return false
	var defence: Array = d.get("defence", [])
	var stat: int = int(d.get("stat", 0))
	var k: int = int(d.get("k", KFDamage.K))
	var hits: Array = d.get("hits", [])
	var bad_d := 0
	var seen := 0
	for h in hits:
		var before := int(h["before"])
		var after := int(h["after"])
		if before == 0 or after == 0:
			continue                       # already dead, or the kill clamps
		seen += 1
		var got := KFDamage.hit(Array(h["attacks"]), defence, stat, k,
			int(h.get("scale", KFDamage.ARG9)), int(h.get("pct", KFDamage.ARG10)))
		if int(got["damage"]) != before - after:
			bad_d += 1
			if bad_d == 1:
				print("  hit %s: %d -> %d is %d, godot says %d" % [
					str(h["attacks"].slice(0, 4)), before, after,
					before - after, int(got["damage"])])
	print("damage: %d of %d recorded hits reproduced exactly" % [
		seen - bad_d, seen])
	return bad_d == 0


# Every conversation in the game, through both copies of the interpreter, and
# then the two the emulator recorded in play. What is compared is the order of
# execution -- where it stopped, why, how many steps, which TALK.T entries it
# asked for and what it hands out on each visit -- the part that does not
# depend on the text, the animation or anyone pressing a button.
#
# The recorded pair is the one that counts. Two copies of one reading agreeing
# with each other is what this check used to be, and it agreed 1086 times
# about bytes that were not scripts at all.
func _scripts() -> bool:
	if not FileAccess.file_exists("res://escript.json"):
		print("scripts: no cases to check against")
		return true
	var d = JSON.parse_string(
		FileAccess.get_file_as_string("res://escript.json"))
	if typeof(d) != TYPE_DICTIONARY:
		print("scripts: escript.json is not a dictionary")
		return false
	var rows: Array = d.get("scripts", [])
	var by_key := {}
	var bad_s := 0
	for r in rows:
		var code := PackedByteArray()
		for b in r["code"]:
			code.append(int(b))
		by_key[[int(r["level"]), int(r["entity"])]] = code
		var got := KFScript.run(code)
		var last: int = int(got["trace"][-1][0]) if got["trace"].size() else -1
		var talk: Array = []
		for op in got["said"]:
			talk.append(int(r["header"]["talk"]) + int(op))
		var vis: Array = []
		for v in KFScript.visits(code):
			var one: Array = []
			for op in v:
				one.append(int(r["header"]["talk"]) + int(op))
			vis.append(one)
		var want_talk: Array = []
		for v in r["talk"]:
			want_talk.append(int(v))
		var want_vis: Array = []
		for v in r["visits"]:
			var one: Array = []
			for op in v:
				one.append(int(op))
			want_vis.append(one)
		if got["why"] != r["why"] or got["trace"].size() != int(r["steps"]) \
				or last != int(r["last"]) or talk != want_talk \
				or vis != want_vis:
			bad_s += 1
			if bad_s == 1:
				print("  conversation level %d entity %d: godot %s/%d/%d, python %s/%d/%d" % [
					int(r["level"]), int(r["entity"]),
					got["why"], got["trace"].size(), last,
					r["why"], int(r["steps"]), int(r["last"])])
	print("conversations: %d of %d run the same as tools/escript.py" % [
		rows.size() - bad_s, rows.size()])

	# and against what the game itself did, which is the only claim that is
	# not this project agreeing with itself
	var rec: Array = d.get("recorded", [])
	var ok := 0
	var want := 0
	for r in rec:
		var code: PackedByteArray = by_key.get(
			[int(r["level"]), int(r["entity"])], PackedByteArray())
		var got := KFScript.run(code, [], int(r["trace"].size()), false)
		for n in range(r["trace"].size()):
			want += 1
			if n < got["trace"].size() \
					and int(got["trace"][n][0]) == int(r["trace"][n][0]) \
					and int(got["trace"][n][1]) == int(r["trace"][n][1]):
				ok += 1
	print("conversations: %d of %d steps emu/bp21.lua recorded in play" % [ok, want])
	return bad_s == 0 and ok == want


# What the player is carrying, against what the game had in memory.
func _equip() -> bool:
	var e := KFEquip.new()
	if not e.load_tables():
		print("equipment: no tables to check against")
		return true
	var d = JSON.parse_string(
		FileAccess.get_file_as_string("res://equip.json"))
	var rec: Array = d.get("recorded", [])
	var ok := 0
	var want := 0
	for r in rec:
		var got := e.ratings(int(r["weapon"]), Array(r["worn"]))
		for k in range(KFEquip.RATINGS):
			want += 2
			if int(got["offense"][k]) == int(r["offense"][k]):
				ok += 1
			if int(got["defense"][k]) == int(r["defense"][k]):
				ok += 1
	print("equipment: %d of %d ratings match what the game had in memory" % [ok, want])
	var cases: Array = d.get("recalc", [])
	var same := 0
	for c in cases:
		var got := e.recalc(c["state"])
		if JSON.stringify(_norm(got)) == JSON.stringify(_norm(c["want"])):
			same += 1
		elif same == 0:
			print("  first difference: %s: godot %s python %s" % [str(c["state"]),
				str(got), str(c["want"])])
	print("player_recalc_stats: %d of %d states as tools/equip.py answers them" % [same, cases.size()])
	return ok == want and same == cases.size()


# The collision shape every object type gives, against what the game did.
func _objects() -> bool:
	if not FileAccess.file_exists("res://objcoll.json"):
		print("objects: no shapes to check against")
		return true
	var d = JSON.parse_string(
		FileAccess.get_file_as_string("res://objcoll.json"))
	if typeof(d) != TYPE_DICTIONARY:
		print("objects: objcoll.json is not a dictionary")
		return false
	var rec: Array = d.get("recorded", [])
	var ok := 0
	var want := 0
	for r in rec:
		var n: int = int(r["times"])
		want += n
		var got := KFObjectCollision.shape_of(int(r["row3"]), int(r["radius"]),
			int(r["rect"][0]), int(r["rect"][1]), int(r["scale"]))
		var want_kind: String = "circle" if int(r["expect_radius"]) > 0 else (
			"rect" if (int(r["row3"]) & KFObjectCollision.RECT_BIT) else "none")
		var good: bool = str(got["kind"]) == want_kind
		if good and want_kind == "circle":
			good = int(got["a"]) == int(r["expect_radius"])
		if good and want_kind == "rect":
			good = int(got["a"]) == int(r["rect"][0]) \
				and int(got["b"]) == int(r["rect"][1])
		if good:
			ok += n
		elif ok + n == want:
			print("  type %d: godot %s %d,%d" % [
				int(r["type"]), got["kind"], int(got["a"]), int(got["b"])])
	print("objects: %d of %d touches emu/bp23.lua recorded in play" % [ok, want])
	return ok == want


# A pair of angles through direction_from_angles, against tools/movement.py.
func _directions() -> bool:
	if not FileAccess.file_exists("res://dircheck.json"):
		print("directions: no cases to check against")
		return true
	var rows = JSON.parse_string(
		FileAccess.get_file_as_string("res://dircheck.json"))
	if typeof(rows) != TYPE_ARRAY:
		print("directions: dircheck.json is not a list")
		return false
	var c := KFCollision.new()
	c.load_from("res://coll00.json")          # for the sine table, nothing else
	var bad := 0
	for r in rows:
		var got := c.direction_from_angles(int(r[0]), int(r[1]))
		for k in range(3):
			if int(got[k]) != int(r[2][k]):
				bad += 1
				if bad == 1:
					print("  pitch %d yaw %d: godot %s, python %s" % [
						int(r[0]), int(r[1]), str(got), str(r[2])])
				break
	print("directions: %d of %d angle pairs match tools/movement.py exactly" % [
		rows.size() - bad, rows.size()])
	return bad == 0


# The game's arctangent, against the same directions tools/movement.py put
# through its copy. Nothing has ever logged a call to vec_angle, so what this
# checks is that the two transcriptions agree exactly -- not that either is
# right. That rests on the CORDIC table being atan(2**-i) and on the answers
# tracking a real atan2 to within the table's own rounding, 4.37 of 4096.
func _angles() -> bool:
	if not FileAccess.file_exists("res://anglecheck.json"):
		print("angles: no cases to check against")
		return true
	var rows = JSON.parse_string(
		FileAccess.get_file_as_string("res://anglecheck.json"))
	if typeof(rows) != TYPE_ARRAY:
		print("angles: anglecheck.json is not a list")
		return false
	var c := KFCollision.new()
	var bad_a := 0
	for r in rows:
		var got := c.vec_angle(int(r[0]), int(r[1]))
		if got != int(r[2]):
			bad_a += 1
			if bad_a == 1:
				print("  angle (%d, %d): godot %d, python %d" % [
					int(r[0]), int(r[1]), got, int(r[2])])
	print("angles: %d of %d directions match tools/movement.py exactly" % [
		rows.size() - bad_a, rows.size()])
	return bad_a == 0


# The levelling, against the cases tools/levelup.py wrote beside the table,
# whose model the game's own award_exp holds: the rolls the game's rand would
# answer given in place of Godot's, the pack's excellector and the things the
# levels' entry 6 asks, the weapon in hand and the level -- the figures, the
# skills, the spells, the flags, the pack, the excellector's word, the
# banners in order, the weapon to equip and the rolls drawn.
func _levels() -> bool:
	if not FileAccess.file_exists("res://levelcheck.json"):
		print("levels: no cases to check against")
		return true
	var cases = JSON.parse_string(
		FileAccess.get_file_as_string("res://levelcheck.json"))
	if typeof(cases) != TYPE_ARRAY:
		print("levels: levelcheck.json is not a list")
		return false
	KFTalk.load_level(0)
	var keep: Array = KFTalk.flags.duplicate()
	var bad_l := 0
	var grown := 0
	for c in cases:
		var st: Dictionary = c["state"]
		var inv := KFItems.new()
		for k in st["pack"]:
			inv.a[int(k)] = int(st["pack"][k][0])
			inv.b[int(k)] = int(st["pack"][k][1])
		for k in KFTalk.FLAG_COUNT:
			KFTalk.flags[k] = int(c["flags"][k])
		KFItems.level = int(c["level"])
		var got := KFLevels.award({
			"exp": int(st["exp"]), "exp_next": int(st["exp_next"]),
			"level": int(st["level"]), "hp_max": int(st["hp_max"]),
			"mp_max": int(st["mp_max"]), "stat36": int(st["stat36"]),
			"grow": _ints(st["grow"]), "spells": _ints(st["spells"]),
			"excel": int(st["excel"])}, int(c["award"]), KFTalk.flags, inv,
			int(st["weapon"]), _ints(c["rolls"]))
		KFItems.level = -1
		var want: Dictionary = c["want"]
		var why := ""
		for k in ["level", "hp_max", "mp_max", "stat36", "exp", "exp_next", "excel", "equip",
				"rolls"]:
			if int(got[k]) != int(want[k]):
				why = "%s is %d, python says %d" % [k, int(got[k]), int(want[k])]
				break
		for k in ["grow", "spells", "banners"]:
			if why == "" and str(_ints(got[k])) != str(_ints(want[k])):
				why = "%s is %s, python says %s" % [k, str(got[k]), str(want[k])]
		if why == "" and str(_ints(KFTalk.flags)) != str(_ints(want["flags"])):
			why = "the story flags differ"
		for k in want["pack"]:
			if why == "" and [int(inv.a[int(k)]), int(inv.b[int(k)])] != _ints(want["pack"][k]):
				why = "item %s is %d, %d, python says %s" % [k, inv.a[int(k)], inv.b[int(k)],
					str(want["pack"][k])]
		if why != "":
			bad_l += 1
			if bad_l == 1:
				print("  level case %s: %s" % [str(c["award"]), why])
		elif (_ints(want["banners"]) as Array).has(KFLevels.GROWN):
			grown += 1
	for k in KFTalk.FLAG_COUNT:
		KFTalk.flags[k] = keep[k]
	print("levels: %d of %d cases match tools/levelup.py exactly (the excellector grown in %d), whose award_exp the game's own holds" % [
		cases.size() - bad_l, cases.size(), grown])
	return bad_l == 0
