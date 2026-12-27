extends "res://recordcheck.gd"
# A recorded playthrough played by the port itself: the level's scene as a
# player has it, every node at its own _process sixty times a second, with its
# own drive, its own menus, pages and flights; and of the recording what the
# hands did alone, each word of the pad at the vertical blank the game had it.
# As the port's logic is through with a pass of the loop it is held to the
# game's (framecheck.gd _left_as); after one that differs the port is put where
# the game stands and goes on. The models in memory, the blanks, and the words of a
# page, a menu and a flight one by one, which recordcheck.gd gives, nobody
# gives it here.
#
#   python3 tools/recorded.py --live SESSION:KEY
#   godot-4 --headless --fixed-fps 60 --path PROJECT --script res://livecheck.gd -- FILE
#
# @port-file check -- the running game on a recording's pad, against the game's own passes
# @exe game

const A_BLANK := 1.0 / 60.0
const ZONE := 0x11B                 # the type of a zone's object
const LONG := 1200                  # the frames a pass may last past the game's before it is given up

var live := {}                      # the sequence under way
var pass_at := 0                    # its pass to come, or under way
var under := false                  # the logic of one begun and not through
var since := 0                      # the frames since it began
var over := false                   # nothing more of this sequence
var next = null                     # the world a change leads to, kept for it
var stuck := 0                      # those given up
var alone := []                     # passes the game's side has no more of than what the hands did, gone through by the port: [the blanks, the frames, the strokes, what is in them]
var through := 0                    # and how many times it came out of them where the game does
var blind := 0
var early := 0                      # the passes in which nothing differed but a thing drawn or not: its model came a frame sooner or later


# @port check -- the models and the drive the port's own
func _initialize() -> void:
	super._initialize()
	KFModels.given = false
	KFDisc.timed = true


# @port check -- what the counts are of
func _counted() -> String:
	print("ALONE %d %d %d" % [through, blind, early])
	return "RECORDED %d %d %d %d %d %d" % [ok, n, stuck, seqs, asked - lost, total]


# @port check -- a hold's frame, drawn when the port draws it
func _hold_asked() -> bool:
	inner += 1
	return true


# @port check -- the world of a sequence, and then its frames as Godot runs them
func _process(dt: float) -> bool:
	if live.is_empty():
		if world == null:
			return super._process(dt)
		_begins(queue.pop_front())      # and its first frame is this one
	if over:
		_ends()
		return false
	if world != current_scene:              # the port has gone to another level, or entered this one anew
		if current_scene == null:
			return false
		world = current_scene
		world.get_node("Player").passed = _passed
	var pl = world.get_node("Player")
	since += 1
	if not under and not KFGame.modal and pl.acc + dt >= 1.0 / 15.0:
		under = true
		since = 0
		inner = 0
		for m in live["frames"][pass_at][10] if alone.is_empty() else []:
			if m is Dictionary and m.has("card"):
				_card_as(m)
	KFPad.live_word = _word()
	var cr = world.get_node("Crossing")
	if cr.movie != null:
		cr._movie_done()
	if cr.asked.get("in", false):           # the frames here are quicker than the thread the next world is read on
		next = ResourceLoader.load_threaded_get(cr._scene_of(cr.asked["change"]))
	if under and since > _long():
		stuck += 1
		print("DIFF %s: not through after %d frames: held at %d, modal %s, menu \"%s\"%s" % [_where(live, pass_at), since, pl.held_at, KFGame.modal,
			str(world.get_node("UI/Menu").state), "" if alone.is_empty() else ", in " + str(alone[0][3])])
		if alone.is_empty():
			n += 1
		over = true
	return false


# @port check -- the world let go of, with what else a sequence had
func _ends() -> void:
	KFAudio.get_audio().set_process(false)
	live = {}
	alone = []
	current_scene = null
	if is_instance_valid(world) and world.get_parent() == root:
		root.remove_child(world)
		world.free()
	world = null
	KFCrossing.leaving = false


# @port check -- the pass under way, or the last one gone by: what the pad gave in it
func _strokes() -> Array:
	if not alone.is_empty():
		return alone[0][2]
	return live["frames"][pass_at if under else maxi(pass_at - 1, 0)][22][5]


# @port check -- the frames after which it is given up: what the pad did last in it is long past
func _long() -> int:
	return LONG + int(_strokes()[-1][0]) if not _strokes().is_empty() else LONG


# @port check -- the word the hands had on the pad at this vertical blank of it
func _word() -> int:
	var strokes := _strokes()
	var word := int(strokes[0][1]) if not strokes.is_empty() else 0
	for e in strokes:
		if under and int(e[0]) > since:
			break
		word = int(e[1])
	return word


# The clocks of the zones, of the frozen ones of a level being left, and of the
# opcodes 0x12 and 0x16 go by the vertical blanks, which are the recording's.
# @port check -- whether byte i of a record of opcode op is left out
func _spared(op: int, typ: int, i: int) -> bool:
	return i >= 0x40 and i < 0x44 and (op in [0x12, 0x16, 0x1F] or op == 0xFF and typ == ZONE) or super._spared(op, typ, i)


# @port check -- the port put where a sequence begins, and let go
func _begins(s: Dictionary) -> void:
	live = s
	pass_at = 0
	under = false
	over = false
	since = 0
	var why := _set_out(s)
	if why != "":
		print("DIFF " + why)
	KFModels.told = null
	KFModels.start()
	_memory_as(s["midway"]["memory"])
	KFSound.asked = null
	var au := KFAudio.get_audio()
	au.blanks = int(s["frames"][0][22][0]) - 1
	au.set_process(true)
	var pl = world.get_node("Player")
	pl.passed = _passed
	pl.acc = 1.0 / 15.0 - A_BLANK / 2.0
	pl.flying = false
	pl.set_process(true)                   # the new game's scene, freed as the port was put here, had it stand
	current_scene = world                  # a change of level lets go of it
	world.process_mode = Node.PROCESS_MODE_INHERIT


# The heap's headers in their places with the words of model_table that own
# them, the reads on their way and the banks in their chunks. What the drive has
# to read of a bank or of a level's textures (types 0x30 and 0x40) brings
# nothing here and takes its time, a piece after each look (_looked).
# @port check -- models.gd, disc.gd and audio.gd as the game's memory had them
func _memory_as(w: Dictionary) -> void:
	var au := KFAudio.get_audio()
	var disc = au.disc
	disc.ring.clear()
	disc.head = int(w["head"])
	for e in w["banks"]:                   # really read, for the library to have them open
		var slot := int(e[0])
		if slot >= 3 and not au.chunk_of.has(slot):
			au.vab_load(slot + 0x5E, slot)      # every kind of slot's pairs lie so
			disc.wait()
	for e in w["banks"]:
		au.chunk_of[int(e[0])] = int(e[1])
	for i in (w["chunks"] as Array).size():
		au.chunk_status[i] = int(w["chunks"][i])
	au.spell_region = int(w["region"])
	KFModels.table.fill(0)
	KFModels.m.fill(0)
	var end := KFModels.HEAP
	for e in w["blocks"]:
		var p := int(e[0]) & 0xFFFFFFFF
		var o := p - KFHeap.HEADER - KFModels.HEAP
		KFModels.m[o] = int(e[1])
		KFModels.m.encode_u32(o + 4, int(e[2]))
		KFModels.m.encode_u32(o + 8, int(e[3]) & 0xFFFFFFFF)
		if int(e[1]) != KFHeap.FREE:
			KFModels.table.encode_u32((int(e[3]) & 0xFFFFFFFF) - KFModels.TABLE, p)
		end = p + int(e[2])
	KFModels.m[end - KFModels.HEAP] = KFHeap.END
	for i in (w["ring"] as Array).size():
		var r: Array = w["ring"][i]
		var p := int(r[1]) & 0xFFFFFFFF
		var by: int = {0x30: 0x14, 0x40: 0x10}.get(int(r[0]), 0)
		var is_model := by == 0 and p > KFModels.HEAP and p < KFModels.HEAP + KFModels.SIZE
		var q: Dictionary = disc.ask(int(r[3]), int(r[2]), (func(_r): KFModels.mark(p, KFModels.HERE)) if is_model else _piece, by != 0)
		q["by"] = by
		q["header"] = int(r[0]) == 0x30 and int(r[4]) == 0
		if i == 0 and w["left"] == null:
			q["in"] = true                 # it waits for the frame's look
		elif i == 0:
			q["left"] = int(w["left"])


# @port check -- vab_load_step for a bank's header _memory_as made: its samples, the entry after it, asked for at once
func _piece(r: Dictionary) -> void:
	if r.get("header", false):
		r["header"] = false
		KFAudio.get_audio().disc.again(r, 0x14)


# @port check -- res_upload_spu and res_upload_vram for the reads _memory_as made: the next piece asked for, or the read over
func _looked() -> void:
	var disc = KFAudio.get_audio().disc
	if disc.ring.is_empty() or int(disc.ring[0].get("by", 0)) == 0 or not disc.ring[0]["in"]:
		return
	var r: Dictionary = disc.ring[0]
	var left := KFDisc.ends(int(r["from"])) - int(r["from"]) - int(r["sectors"])
	if left <= 0:
		disc.over(r)
	else:
		disc.again(r, int(r["by"]) if int(r["by"]) == 0x14 else mini(int(r["by"]), left))


# @port check -- a pass's logic through: beside the game's, and on to the next
func _passed() -> void:
	under = false
	_looked()
	if not alone.is_empty():
		alone.pop_front()
		if alone.is_empty():
			_came_out()
		return
	var fr: Array = live["frames"][pass_at]
	ran = int(fr[22][3])
	asked += ran
	n += 1
	_on(fr)
	var why := _left_as(fr)
	if why == "" and KFRand.next != int(fr[1]):
		why = "rand: the game's stands at 0x%x, the port's at 0x%x" % [int(fr[1]), KFRand.next]
	if why == "" and inner != (fr[22][1] as Array).size() - 1:
		why = "the frames drawn inside it: the game %d, the port %d" % [(fr[22][1] as Array).size() - 1, inner]
	if why != "" and _drawn_only():
		early += 1
		ok += 1
		_table_as(side["table"])
	elif why == "":
		ok += 1
	else:
		print("DIFF %s: %s" % [_where(live, pass_at), why])
		lost += ran
		_put_as(world.get_node("Player"), world.get_node("Actors"), side)
		KFRand.next = int(fr[1])
	pass_at += 1
	if pass_at < (live["frames"] as Array).size():
		_blanks_at(int(live["frames"][pass_at][22][0]))
		return
	alone = (live.get("after", []) as Array).duplicate()
	if alone.is_empty():
		_next()
	else:
		_blanks_at(int(alone[0][0]))


# A model comes in between two frames, and which of them sees it first goes by
# parts of a vertical blank, which the port has not.
# @port check -- whether the pass is the game's but for the bit of an object's record that it was drawn (+3, 0x80)
func _drawn_only() -> bool:
	var want: PackedByteArray = side["table"]
	var keep := want.duplicate()
	var any := false
	for k in KFObjTable.COUNT:
		var o := STRIDE * k + 3
		if (want[o] ^ KFObjTable.bytes[o]) == 0x80:
			want[o] = KFObjTable.bytes[o]
			any = true
	side["table"] = want
	var alike := any and _left_as(live["frames"][pass_at]) == "" and KFRand.next == int(live["frames"][pass_at][1])
	side["table"] = keep
	return alike


# @port check -- vblank_count as the recording has it when the next pass begins, four frames on
func _blanks_at(v: int) -> void:
	KFAudio.get_audio().blanks = v - 4


# @port check -- the sequence that goes on from this one, with nothing put into the port, or none
func _next() -> void:
	var ended := int(live["at"])
	for fr in live["frames"]:
		ended += int(fr[22][3])
	if queue.is_empty() or int(queue[0]["at"]) != ended:
		over = true
		return
	live = queue.pop_front()
	_side_of(live)
	pass_at = 0
	_blanks_at(int(live["frames"][0][22][0]))


# @port check -- through what the port went through by itself: where the player is, beside the game's
func _came_out() -> void:
	over = true
	if queue.is_empty():
		return
	var ended := int(live["at"])
	for fr in live["frames"]:
		ended += int(fr[22][3])
	for a in live["after"]:
		ended += int(a[1])
	if int(queue[0]["at"]) != ended:
		return
	blind += 1
	var pl = world.get_node("Player")
	var block: PackedByteArray = str(queue[0]["block"]).hex_decode()
	var want := [int(queue[0]["level"])]
	var got := [int(pl._level())]
	for e in [[0x801B25F0, 4, true, "gx"], [0x801B25F4, 4, true, "gy"], [0x801B25F8, 4, true, "gz"], [0x801B2612, 2, false, "facing"], [0x801B24FC, 2, false, "hp"]]:
		want.append(ST._block_value(block, int(e[0]) - KFPlayerBlock, int(e[1]), bool(e[2])))
		got.append(int(pl.get(e[3])))
	if want == got:
		through += 1
	else:
		print("DIFF %s: out of %s at %s, the game at %s" % [_where(live, pass_at), str(live["after"][0][3]), str(got), str(want)])
