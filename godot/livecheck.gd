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
const HOLD := preload("res://hold.gd")
const LONG := 1200                  # the frames a pass may last past the game's before it is given up

var live := {}                      # the sequence under way
var pass_at := 0                    # its pass to come, or under way
var under := false                  # the logic of one begun and not through
var since := 0                      # the frames since it began
var due := 0                        # the blank it began at in the game, or will
var over := false                   # nothing more of this sequence
var stuck := 0                      # those given up
var alone := []                     # the passes of a change of level, or those the game's side has no more of than what the hands did, gone through by the port: [the blanks, the frames, the strokes, what is in them, the pass or the card a save was read off]
var through := 0                    # and how many times it came out of them where the game does
var strays := false                 # one of them differed, or there was nothing to hold it to
var blind := 0
var early := 0                      # the passes in which nothing differed but a thing drawn or not: its model came a frame sooner or later


# @port check -- the models and the drive the port's own
func _initialize() -> void:
	super._initialize()
	KFModels.given = false
	KFDisc.timed = true
	KFCrossing.at_once = true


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
		world.get_node("Player").hold_asked = _hold_asked
	var pl = world.get_node("Player")
	since += 1
	var comes := false
	if not under and not KFGame.modal and pl.held_at == 0:      # one begins as the game's did: how long its drawing took is the machine's
		comes = KFAudio.get_audio().blanks + 1 >= due
		pl.acc = 1.0 / 15.0 - A_BLANK * (0.5 if comes else 1.5)
	if comes:
		under = true
		since = 0
		inner = 0
		for m in live["frames"][pass_at][10] if alone.is_empty() else alone[0].slice(4):
			if m is Dictionary and m.has("card"):
				_card_as(m)
	KFPad.live_word = _word()
	HOLD.drawn = _drawn()
	HOLD.each = _each()
	KFDisc.asked = _into(2)
	KFDisc.drawn = _into(3)
	KFDisc.into = (_into(0) + [0])[0]
	KFDisc.looked = (_into(1) + [0])[0]
	var cr = world.get_node("Crossing")
	if cr.movie != null:
		cr._movie_done()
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


# Where in its frame the game comes to level_load with a change of level under
# way (0), looks at what is in (1), asks for something off the disc (2) and draws the
# objects (3): it goes by how many creatures are awake, a tenth of a blank or as much
# as two and a half -- or twenty, where the heap has to be put in order and what is on
# its way waited for. A read just in is seen a pass sooner or later by it, and a thing
# taken turns one step more or less while its model comes.
# @port check -- the thousandths of a blank still to go to each of them this pass has: with frames drawn inside it, those before the next
func _into(k: int) -> Array:
	var fr = live["frames"][mini(pass_at, live["frames"].size() - 1)] if alone.is_empty() else alone[0][4] if alone[0].size() > 4 else null
	if not under or not fr is Array:
		return []
	var v = fr[22][6][k]
	var most := 4 * KFDisc.A_BLANK if int(fr[22][2]) > 0 or not (fr[10] as Array).is_empty() else 1 << 30
	return (v if v is Array else [] if v == null else [v]).map(func(n): return 10 * int(n) - KFDisc.A_BLANK * since) \
			.filter(func(n): return n >= 0 and n < most)


# How long the next frame after a page or a menu stands, which frame_limit does not
# hold: from where the port has it, as the menu goes, to where the console was done
# drawing it. That is told by the pass's end, the frames after it counted off, or with
# another page before that by the next frame's objects, drawn a blank and some after.
# @port check -- the blanks from such a frame of the pass to its next, HOLD's own where the pass has none to come
func _drawn() -> int:
	var fr = live["frames"][mini(pass_at, live["frames"].size() - 1)] if alone.is_empty() else null
	if not fr is Array:
		return HOLD.DRAWN
	var w: Array = fr[22][1]
	var things: Array = fr[22][6][3]
	for i in mini(w.size(), things.size()) - 1:
		if int(w[i]) - int(fr[22][0]) < since - 1 or int(w[i]) - int(w[i - 1] if i > 0 else fr[22][0]) <= HOLD.GONE_BY:
			continue
		var done := int(things[i + 1]) / 100 - 1
		if pass_at + 1 < live["frames"].size() and range(i + 2, w.size()).all(func(k): return int(w[k]) - int(w[k - 1]) <= HOLD.GONE_BY):
			done = int(live["frames"][pass_at + 1][22][0]) - int(fr[22][0]) - 4 - roundi((int(things[w.size() - 1]) - int(things[i + 1])) / 100.0)
		return maxi(done - since, 1) if done - since <= 4 else HOLD.DRAWN
	return HOLD.DRAWN


# How long the frame a hold has on the screen stands: frame_limit's four blanks, but
# where the console was longer about it. One thing's flight of the sessions' went by
# at five a frame, and a press of the hands met another of its frames for it. The
# objects of a frame may be come to late while a model of theirs is read: only what
# the frames after are late by as well is a frame's own time.
# @port check -- from that frame's objects to the next ones' in the recording, in seconds
func _each() -> float:
	var fr = live["frames"][mini(pass_at, live["frames"].size() - 1)] if under and alone.is_empty() else null
	if inner == 0 or not fr is Array:
		return HOLD.FRAME
	var things: Array = fr[22][6][3]
	var took := 1 << 30
	for k in range(inner, mini(inner + 3, things.size())):
		took = mini(took, roundi((int(things[k]) - int(things[inner - 1])) / 100.0) - 4 * (k - inner))
	return (took if took > 4 and took <= HOLD.GONE_BY else 4) * A_BLANK


# @port check -- the word the hands had on the pad at this vertical blank of it, one let go in the blank it came in for a blank of its own
func _word() -> int:
	var strokes := _strokes()
	var word := int(strokes[0][1]) if not strokes.is_empty() else 0
	var from := -1
	for e in strokes:
		from = maxi(int(e[0]), from + 1)
		if under and from > since:
			break
		word = int(e[1])
	return word


# The clocks of the zones and of the opcodes 0x12 and 0x16 go by the vertical
# blanks, which are the recording's; and so does what is left of one in a slot
# frozen as the level is left, or that the next has nothing in.
# @port check -- whether byte i of a record of opcode op is left out
func _spared(op: int, typ: int, i: int) -> bool:
	return i >= 0x40 and i < 0x44 and op in [0x12, 0x16, 0x1F, 0xFF] or super._spared(op, typ, i)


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
	KFModels.told_from = {}
	KFModels.start()
	var change := str(s["midway"]["change"]).hex_decode()
	_music_on(change)
	_change_under(change)
	_memory_as(s["midway"]["memory"])
	KFSound.asked = null
	var au := KFAudio.get_audio()
	due = int(s["frames"][0][22][0])
	au.blanks = due - 1
	au.set_process(true)
	var pl = world.get_node("Player")
	pl.passed = _passed
	pl.acc = 1.0 / 15.0 - A_BLANK / 2.0
	pl.flying = false
	pl.set_process(true)                   # the new game's scene, freed as the port was put here, had it stand
	current_scene = world                  # a change of level lets go of it
	world.process_mode = Node.PROCESS_MODE_INHERIT


# The level comes in without its music here; in the game that has played since the
# change that brought the level was over, and the next one's waits for its fade. A
# level entered anew has none in hand, and the last life's plays on till that fade:
# the one to come stands for it, as in most deaths it is the same.
# @port check -- the bank and the sequence of the block in hand in, and played
func _music_on(w: PackedByteArray) -> void:
	var au := KFAudio.get_audio()
	au.changing = null
	var b := KFGame.block.duplicate()
	for i in [3, 4]:
		if int(b[i]) == KFLevelLoad.NOTHING:
			b[i] = w[0x10 + i]
	au.level_bank(b)
	au.level_wait()


# A sequence may begin with a change of level under way: from its trigger to its
# shift, or one of the music alone, whose read comes after the fade.
# @port check -- level_load's machine by its words, waiting for the read it has asked for
func _change_under(w: PackedByteArray) -> void:
	var au := KFAudio.get_audio()
	au.changing = null
	KFGame.level_standing = -1
	if w.decode_u16(0) != 1:
		return
	var c := KFLevelLoad.new()
	c.busy = 1
	c.phase = w.decode_u16(2)
	c.hand = Array(w.slice(4, 9))
	c.pending = Array(w.slice(0x10, 0x15))
	c.shift = Array(w.slice(0x19, 0x1C))
	c.fade = w.decode_u16(0x1C)
	var names := int(c.pending[0]) != KFLevelLoad.KEEP
	c.due = (1 if names else 6) if c.phase == KFLevelLoad.READING else -1
	if c.due == 6:
		au.music_stop()
	au.changing = c
	if names:
		var cr = world.get_node("Crossing")
		cr._ahead(cr._scene_of(c))
		cr._ground_ahead(int(c.pending[0]))
	au.change_words()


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
		var under_way = au.changing
		var in_ := (func(_r): KFModels.mark(p, KFModels.HERE)) if is_model else _piece if by != 0 or under_way == null else (func(_r): under_way.arrive())
		var q: Dictionary = disc.ask(int(r[3]), int(r[2]), in_, by != 0)
		q["by" if by == KFDisc.PIECE else "bank"] = by
		q["header"] = int(r[0]) == 0x30 and int(r[4]) == 0
		if i == 0 and w["left"] == null:
			q["in"] = true                 # it waits for the frame's look
		elif i == 0:
			q["left"] = 10 * int(w["left"]) + KFDisc.summed(q) + KFDisc.A_BLANK      # from the pass's first blank on, which the drive has here before the pass


# @port check -- vab_load_step for a bank's header _memory_as made: its samples, the entry after it, asked for at once
func _piece(r: Dictionary) -> void:
	if r.get("header", false):
		r["header"] = false
		KFAudio.get_audio().disc.again(r, 0x14)


# @port check -- res_upload_spu for the banks' reads _memory_as made: the next piece asked for, or the read over
func _looked() -> void:
	var disc = KFAudio.get_audio().disc
	if disc.ring.is_empty() or int(disc.ring[0].get("bank", 0)) == 0 or not disc.ring[0]["in"]:
		return
	var r: Dictionary = disc.ring[0]
	if KFDisc.ends(int(r["from"])) - int(r["from"]) - int(r["sectors"]) <= 0:
		disc.over(r)
	else:
		disc.again(r, 0x14)


# @port check -- a pass's logic through: beside the game's, and on to the next
func _passed() -> void:
	under = false
	_looked()
	if not alone.is_empty():
		var a: Array = alone[0]
		if a.size() > 4 and a[4] is Array:
			_on_its_way(a[4], (live["after"] as Array).size() - alone.size())
		else:
			strays = true
		_on_to_next()
		return
	var fr: Array = live["frames"][pass_at]
	ran = int(fr[22][3])
	asked += ran
	n += 1
	_on(fr)
	var why := _unlike(fr)
	if why == "" and inner != (fr[22][1] as Array).size() - 1:
		why = "the frames drawn inside it: the game %d, the port %d" % [(fr[22][1] as Array).size() - 1, inner]
	if why != "" and _drawn_only(fr):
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
	_on_to_next()


# @port check -- the pass to come: one of this sequence's, one of those after it, or the next sequence's first
func _on_to_next() -> void:
	if alone.is_empty():
		pass_at += 1
		if pass_at < (live["frames"] as Array).size():
			_blanks_at(int(live["frames"][pass_at][22][0]))
			return
		alone = (live.get("after", []) as Array).duplicate()
		strays = false
		if alone.is_empty():
			_next()
			return
	else:
		alone.pop_front()
		if alone.is_empty():
			_came_out()
			return
	_blanks_at(int(alone[0][0]))


# @port check -- what a pass left that is not the game's, rand's state after the rest; "" for nothing
func _unlike(fr: Array) -> String:
	var why := _left_as(fr)
	if why == "" and KFRand.next != int(fr[1]):
		why = "rand: the game's stands at 0x%x, the port's at 0x%x" % [int(fr[1]), KFRand.next]
	return why


# A change of level from its shift to its end is held to the game's pass by
# pass, but a difference in it is not put right: the first is said, and the
# port is put anew where the next sequence begins.
# @port check -- pass `k` of a change of level through: beside the game's
func _on_its_way(fr: Array, k: int) -> void:
	ran = int(fr[22][3])
	total += ran
	asked += ran
	n += 1
	_on(fr)
	var why := _unlike(fr)
	if why != "" and _drawn_only(fr):
		early += 1
		why = ""
		_table_as(side["table"])
	if why == "":
		why = _change_as(str(side["change"]).hex_decode())
	if why == "":
		ok += 1
		return
	lost += ran
	if not strays:
		print("DIFF %s, pass %d of the change of level: %s" % [_where(live, pass_at), k, why])
	strays = true


# @port check -- level_load's own words, as recorded.py CHANGE has them, against the port's
func _change_as(w: PackedByteArray) -> String:
	var want := [w.decode_u16(0), w.decode_u16(2) if w.decode_u16(0) != 0 else 0, Array(w.slice(4, 9)), int(w[0x10]) if w[0] != 0 and w[0x17] != 0 else -1]
	var got := [KFGame.level_change_busy, KFGame.level_change_phase if KFGame.level_change_busy != 0 else 0, KFGame.block, KFGame.level_standing]
	return "" if want == got else "level_load: the game %s, the port %s" % [str(want), str(got)]


# A model comes in between two frames, and which of them sees it first goes by
# parts of a vertical blank, which the port has not.
# @port check -- whether the pass is the game's but for the bit of an object's record that it was drawn (+3, 0x80)
func _drawn_only(fr: Array) -> bool:
	var want: PackedByteArray = side["table"]
	var keep := want.duplicate()
	var any := false
	for k in KFObjTable.COUNT:
		var o := STRIDE * k + 3
		if (want[o] ^ KFObjTable.bytes[o]) == 0x80:
			want[o] = KFObjTable.bytes[o]
			any = true
	side["table"] = want
	var alike := any and _unlike(fr) == ""
	side["table"] = keep
	return alike


# @port check -- vblank_count as the recording has it when the next pass begins, as many frames on as the game took, or the next where the port is late
func _blanks_at(v: int) -> void:
	KFAudio.get_audio().blanks = v - maxi(v - due - since, 1)
	due = v


# @port check -- the sequence that goes on from this one, with nothing put into the port, or none
func _next() -> void:
	if queue.is_empty() or int(queue[0]["at"]) != _ended():
		over = true
	else:
		_goes_into(queue.pop_front())


# @port check -- a sequence begun with the port as it stands
func _goes_into(s: Dictionary) -> void:
	live = s
	level = int(live["level"])
	_side_of(live)
	pass_at = 0
	_blanks_at(int(live["frames"][0][22][0]))


# @port check -- the recording's frame the sequence under way ends at, what lies after its passes with it
func _ended() -> int:
	var at := int(live["at"])
	for fr in live["frames"]:
		at += int(fr[22][3])
	for a in live.get("after", []):
		at += int(a[1])
	return at


# @port check -- through what lies between two sequences: where the player is, beside the game's; and with nothing astray the next gone on with
func _came_out() -> void:
	if queue.is_empty() or int(queue[0]["at"]) != _ended():
		over = true
		return
	blind += 1
	var pl = world.get_node("Player")
	var block: PackedByteArray = str(queue[0]["block"]).hex_decode()
	var want := [int(queue[0]["level"])]
	var got := [int(pl._level())]
	for e in [[0x801B25F0, 4, true, "gx"], [0x801B25F4, 4, true, "gy"], [0x801B25F8, 4, true, "gz"], [0x801B2612, 2, false, "facing"], [0x801B24FC, 2, false, "hp"]]:
		want.append(ST._block_value(block, int(e[0]) - KFPlayerBlock, int(e[1]), bool(e[2])))
		got.append(int(pl.get(e[3])))
	over = strays or want != got
	if want == got:
		through += 1
		if not strays:
			_next()
	else:
		print("DIFF %s: out of %s at %s, the game at %s" % [_where(live, pass_at), str(live["after"][0][3]), str(got), str(want)])
