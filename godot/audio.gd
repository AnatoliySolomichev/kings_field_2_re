class_name KFAudio
extends Node
# The game's sound, put together: which bank is in which slot, the game's
# own calls (KFSound, sound_play and its callers), libsnd's voices
# (KFLibSnd) and the chip (KFSpu), run every vertical blank as libsnd's tick
# is on the console.
#
# One of these lives at the scene tree's root for the whole run, as the
# console's sound does across GAME.EXE's levels: KFAudio.get() makes it.
#
#   slot 0      pair 0, at boot (init_level_state, 0x800177a4), SPU 0x1000
#   slot 1      the level's: its block's byte 3 + 1 (level_load, 0x80018b78),
#               SPU 0x19800
#   slot 2      the weapon's: sound_records[0x60 + its byte at 0x80011760]'s
#               slot + 0x2f (equip_weapon, 0x8002bf44), SPU 0x41800
#   slot 3..    a spell's: sound_records[0x90 + spell_table +2]'s slot, pair
#               slot + 0x5e (set_spell_a, set_spell_b), into region A
#               (SPU 0x44800) or B (0x47800) by which; the slot the region
#               held before closed
#   0x33..0x92  a creature kind's: pair 0x91 + i for slot 0x33 + i, as
#               render_walk marks the kinds it draws (keep_banks), in one of
#               four chunks from SPU 0x52000 by 0x9c00 (pool_take)
#   0x93..0xb2  a level model's: pair 0xf1 + i, two chunks from 0x4a800 by
#               0x3c00 -- the pool is here, nothing marks them yet
#
# -- vab_load (0x80015ce0) queues the pair's header on the disc (KFDisc);
# vab_load_step (0x80015908), when it is in, closes what the slot held and
# opens the new bank at the slot's address under the first free vab id, which
# the slot keeps (sound_banks, 0x801b0a2c + 8 slot, +4), and asks the samples
# in pieces of 0x14 sectors; res_upload_spu (0x80015a48) sends the piece that
# is in, once a frame, and after the last the bank can sound. So a creature is
# silent for the first frames it is seen, a weapon for those after it is taken.
#
# @exe game

const BASE := {0: 0x1000, 1: 0x19800, 2: 0x41800}
# vab_load's two pools (sound_pool_take's arguments, and the chip's address
# and step of a chunk): the first slot, the slots, the first chunk, the
# chunks -- of the table at 0x801b248c, whose 0 and 1 are the spells' regions
# and 8, 9, 10 slots 2, 1, 0
const CREATURE_POOL := [0x33, 0x60, 2, 4, 0x52000, 0x9C00]
const MODEL_POOL := [0x93, 0x20, 6, 2, 0x4A800, 0x3C00]
const CHUNKS := 11

static var _one: KFAudio = null

var lib := KFLibSnd.new()
var spu: KFSpu = null
var reverb: Array = []               # what SsUtSetReverbType(4), On and Depth(0x28, 0x28) write into the chip (sound.json)
var coll := KFCollision.new()         # the game's sine, root and angle, for sound_play_3d
var slots := {}                       # slot -> vab id (sound_banks +4)
var spell_region := 0                 # 0x801b09fc: which of the two regions a spell's bank goes to
var disc := KFDisc.new()              # what is asked of the disc and not in yet
var weapon_sound := PackedByteArray() # 0x80011760
var spell_sound := PackedByteArray()  # spell_table +2
var type_tone := {}                   # level -> its 332 type rows' +0xf
var loaded := {}                      # slot -> the pair in it
var pairs := {}                       # pairs.json: pair -> its samples
var listener := [0, 0, 0]             # audio_listener_set's 0x801b0a10..18 (x, y, z)
var listener_extra := 0               # 0x801b0a1c, camera_pose's unwritten fourth word
var listener_layer := 0               # 0x801b0a20, select_cell_layer's offset (0 or 5)
var listener_angles := [0, 0, 0, 0]   # 0x801b0a22..29: pitch, yaw, roll, and the byte pair after
var music_playing := 0                # 0x801b0a04: sub_80015240 makes it 1, the stops 0
var music_seq := -1                   # 0x801b0a08: the number SsSeqOpen gave the music
var music_loaded := false             # 0x801b0a0c: a sequence read into the music's buffer
var fade_vol := 0                     # 0x8018faf0: the music's volume as level_load fades it
var changing: KFLevelLoad = null      # level_load's machine, a change under way: a level's, or of the bank and the music alone
var acts := Callable()                # crossing.gd's: what of its calls is the world's
var looked := 0                       # the vertical blanks since what the disc brings in was last looked at
var yaw := 0                          # 0x801b0a24, the yaw sound_play_3d reads
var chunk_of := {}                    # slot -> the chunk its bank is in (sound_banks +0)
var chunk_status := []                # the chunks' +4: 0 free, 1 wanted, 2 let go, 3 on its way
var calls := []                       # the reads and closes the pools asked, while dry
var dry := false                      # the self-test's: no pair read
var hearing := false                  # the self-test's: what is asked of it, kept in heard
var heard := []                       # ["sound_play_2d", sound, v], while hearing
var blanks := 0                       # vblank_count (0x801c12e8): the vertical blanks so far
var _later: Array = []                # calls held for the vertical blanks a VSync waits
var ticking := true                   # libsnd's tick on the vertical blank: SsStart puts it on, SsEnd takes it off
var _clock := 0.0


# @port engine -- the one sound for the run, at the tree's root
static func get_audio() -> KFAudio:
	if _one != null and is_instance_valid(_one):
		return _one
	var tree := Engine.get_main_loop() as SceneTree
	_one = KFAudio.new()
	_one.name = "KFAudio"
	if tree != null:
		tree.root.call_deferred("add_child", _one)
	return _one


# The one sound let go, when a script that never ran the tree is done with it.
# @port engine -- the sound freed if it never reached the tree (the self-test)
static func release() -> void:
	if _one != null and is_instance_valid(_one) and not _one.is_inside_tree():
		_one.free()
	_one = null


# @port data -- pairs.json and the pitch table, which tools/vab.py and tools/libsnd.py write; the chip; pair 0 into slot 0 -- before the tree has it, so the sound can be asked for at once
func _init() -> void:
	process_priority = -1                 # a blank is counted, and what it brings in is in, before the frame it begins
	chunk_status.resize(CHUNKS)
	chunk_status.fill(0)
	disc.upload = vab_upload
	spu = KFSpu.new()
	spu.name = "KFSpu"
	add_child(spu)
	if FileAccess.file_exists("res://sound/pairs.json"):
		pairs = JSON.parse_string(FileAccess.get_file_as_string("res://sound/pairs.json"))
	if FileAccess.file_exists("res://sound.json"):
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://sound.json"))
		if typeof(d) == TYPE_DICTIONARY and d.has("pitch"):
			lib.pitch_table = PackedInt32Array(d["pitch"])
		if typeof(d) == TYPE_DICTIONARY:
			weapon_sound = PackedByteArray(d.get("weapon_sound", []))
			spell_sound = PackedByteArray(d.get("spell_sound", []))
			type_tone = d.get("type_tone", {})
			reverb = d.get("reverb", {}).get("game", [])
	for lv in 28:
		if FileAccess.file_exists("res://coll%02d.json" % lv):
			coll.load_from("res://coll%02d.json" % lv)
			break
	load_pair(0, 0)


# The sound as a game starts, in game_main's set-up: block_zero of the
# sound's state (0x801b09fc, 0x6ba words -- the spells' region byte, the
# music's words, the listener, the banks' slots, the records, the pools'
# chunks), then sub_8001509c. That brings libsnd up again -- SsInit, the
# main volume 0 (SsSetMVol), two sequences of one track (SsSetTableSize),
# the tick at 60 (SsSetTickMode(1)), SsStart, the reverb's type 4, on, at
# depth 0x28 each side (0x80067b60, 0x80067b20, 0x80067c10: KFReverb's
# registers), the CD's mixing on (SsSetSerialAttr(0, 0, 1)): here a KFLibSnd anew and the chip
# reset, its voices silent -- and sets the
# game's own: the music's buffer at 0x801b268c, not playing, nothing in it;
# every one of the 0xb3 slots' bank none (sound_banks +0 0, +4 -1); ten
# halfwords at 0x801b0fc4, 4 apart, -1 (nothing reads them by their
# address); the pools' chunks free, each at its buffer -- the spells' two
# from 0x8014a958, the creatures' four from 0x8017d964, the models' two from
# 0x8017b964, 0x1000 apart, and slots 2, 1 and 0's at 0x80183568, 0x8014c958
# and 0x80181964. The port, whose sound lives the whole run, had carried a
# game's banks, music and pools into the next. init_level_state then puts
# pair 0 into slot 0 (load_pair, as _init_game asks).
# @orig game:0x8001509c sub_8001509c  status:transcribed -- what the port keeps of the game's fields, as the block_zero and it leave them, the library and the chip as they come up (a KFLibSnd anew, KFSpu.reset), the main volume 0 and the reverb, the 38 writes the game's own three calls make (tools/spu.py reverb_writes, through sound.json); the CD's mixing and the buffers' addresses are Godot's, the ten halfwords at 0x801b0fc4 nothing reads
func sound_init() -> void:
	var pitch := lib.pitch_table
	lib = KFLibSnd.new()
	lib.pitch_table = pitch
	spu.reset()
	main_volume(0)                    # SsSetMVol(0, 0) (0x800150b0)
	for x in reverb:                  # 0x800150dc to 0x800150f0
		spu.write(int(x[0]), int(x[1]))
	slots = {}
	chunk_of = {}
	loaded = {}
	spell_region = 0
	disc.ring.clear()
	chunk_status.fill(0)
	music_playing = 0
	music_seq = 0                     # 0x801b0a08, zeroed with the block
	music_loaded = false
	changing = null                   # and level_load's words, which init_level_state zeroes (0x800176b0)
	KFGame.level_change_busy = 0
	KFGame.level_change_phase = 0
	KFGame.level_standing = -1
	listener = [0, 0, 0]
	listener_extra = 0
	listener_layer = 0
	listener_angles = [0, 0, 0, 0]
	yaw = 0
	_later = []
	ticking = true                    # SsStart (0x80068db8)


# The sound as a game ends: every exit of game_main goes through
# sub_80015064, whose first call is sub_80015354 -- the main volume 0
# (SsSetMVol); the music, when it plays (0x801b0a04 1), turned to 0,
# stopped and closed (SsSeqSetVol, SsSeqStop, SsSeqClose, on 0x801b0a08);
# every one of the 0xb3 slots whose bank is not -1 closed (SsVabClose -- the
# library refuses what is no bank, 0xfe a bank on its way among them) and
# put at -1; then libsnd's tick taken off the vertical blank (SsEnd). The
# word that says the music plays is left: the next game's block_zero clears
# it. The voices still sounding go on: the next executable's SsInit is what
# stops them (chip_reset).
# @orig game:0x80015354 sub_80015354  status:verified -- tools/routines.py sound_end_cases, 40 of 40 runs of the game's own over the music's words and the 0xb3 slots strewn, the library logged: the music's calls, the banks closed, the slots left and SsEnd; the self-test this to it, the main volume's call aside
func sound_end() -> void:
	main_volume(0)                    # 0x8001536c
	if music_playing == 1:
		lib.seq_set_vol(music_seq, 0, 0)
		lib.seq_stop(music_seq)
		lib.seq_close(music_seq)
	for s in slots.keys():
		var id := int(slots[s])
		if id == -1:
			continue
		lib.close_bank(id)
		slots[s] = -1
	ticking = false                   # SsEnd (0x80072a94)


# SsInit run by OPEN.EXE or END.EXE (their init_sound, sub_80011c24), whose
# SpuInit silences the console's one chip -- the port has one for each
# executable, and GAME.EXE's, which outlives the game's scenes, is silenced
# with it.
# @port engine -- the chip GAME.EXE left sounding, reset by the next executable's SsInit
static func chip_reset() -> void:
	if _one != null and is_instance_valid(_one) and _one.spu != null:
		_one.spu.reset()


# @port engine -- the next executable's writes to the one chip after that, the control's bits set over what it has
static func chip_write(rows: Array) -> void:
	if _one != null and is_instance_valid(_one) and _one.spu != null:
		for x in rows:
			_one.spu.write(int(x[0]), int(x[1]))


# The bank and the music alone, asked for where a level has come in at once --
# a game begun, a warp, a level entered anew: `asked`, the block as it was
# asked with its 0xff, or the block's own. Both 0xff, nothing; else a change of
# those two bytes (KFLevelLoad.sound_change), a step a frame of the game's: the
# music playing faded out, and only then the bank, byte 3 + 1 into slot 1, and
# the music, byte 4. So a new bank with byte 4 0xff leaves the music stopped,
# as in the game.
# @port engine -- object_trigger's change of the bank and the music, begun over the port's sound
func level_bank(block: Array, asked := []) -> void:
	var b: Array = asked if asked.size() >= 5 else block
	if b.size() < 5:
		return
	if int(b[3]) & 0xFF == KFLevelLoad.KEEP and int(b[4]) & 0xFF == KFLevelLoad.KEEP:
		return
	# one under way that moves a byte this one leaves alone is run to its end
	# first, as object_trigger waits for it
	while changing != null and ((int(b[3]) & 0xFF == KFLevelLoad.KEEP and int(changing.pending[3]) != KFLevelLoad.KEEP)
			or (int(b[4]) & 0xFF == KFLevelLoad.KEEP and int(changing.pending[4]) != KFLevelLoad.KEEP)):
		disc.wait()
		change_step()
	changing = KFLevelLoad.sound_change(int(b[3]), int(b[4]))
	changing.hand = KFLevelLoad.block_of(block)
	music_loaded = false                       # 0x80018a8c, as the phase turns 5
	change_words()
	if music_playing == 0:
		change_step()


# The change run to its end, its reads waited for.
# @port helper -- the loop of res_upload_wait and level_load that enter_current_level, warp_to and level_enter_anew each have
func level_wait() -> void:
	for _i in 0x200:
		if changing == null:
			return
		disc.wait()
		change_step()


# A step of the change under way, a frame of the game's; one that waits for a
# read does nothing (its phase is READING) until the disc has it in.
# @port engine -- KFLevelLoad.step, its calls acted, its words the game's and the block in hand its own once it is over
func change_step() -> void:
	if changing == null:
		return
	var c := changing
	c.volume = int(KFGame.sound[1])
	c.playing = music_playing
	c.music_in = 1 if music_loaded else 0
	c.calls = []
	c.step()
	fade_vol = c.fade
	for call in c.calls:
		change_call(c, call)
	music_loaded = c.music_in != 0 and (c.phase != 6 or not lib.seq_data.is_empty())
	change_words()


# @port engine -- level_load's words where the port reads them, and a change that is over let go, what it brought in hand
func change_words() -> void:
	var c := changing
	if KFDisc.timed:                       # the checks that count frames have it done at once
		KFGame.level_change_busy = c.busy
		KFGame.level_change_phase = c.phase
		KFGame.level_standing = int(c.pending[0]) if c.busy != 0 and c.standing != 0 and int(c.pending[0]) != KFLevelLoad.KEEP else -1
	if c.busy == 0:
		for i in KFGame.block.size():
			if int(c.pending[i]) != KFLevelLoad.KEEP:
				KFGame.block[i] = int(c.pending[i])
		changing = null


# One call of level_load's (KFLevelLoad). A read is the disc's, whatever it
# brings, and its end the machine's; the sound's: the sequence's volume, its
# stop and close, the bank asked for into the level's slot, and VAB.T's
# sequence (sound/seqNN.seq) into the music's buffer; the rest the world's
# (`acts`).
# @port engine -- the calls level_load makes, acted
func change_call(c: KFLevelLoad, call: Array) -> void:
	match str(call[0]):
		"seq_vol":
			lib.seq_set_vol(music_seq, int(call[1]), int(call[2]))
		"seq_stop":
			lib.seq_stop(music_seq)
		"seq_close":
			lib.seq_close(music_seq)
			music_playing = 0
		"vab_load":
			vab_load(int(call[2]), int(call[3]))
		"read":
			var music := int(call[1]) == KFLevelLoad.SOUNDS
			var path := "res://sound/seq%02d.seq" % (int(call[2]) - KFLevelLoad.SEQUENCES) if music else ""
			var bytes := FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) \
				else PackedByteArray()
			disc.ask(KFDisc.place(int(call[1]), int(call[2])), KFDisc.length(int(call[1]), int(call[2])), func(_r):
				if music:
					lib.seq_data = bytes
				c.arrive())
		"vram_stream":
			disc.stream(int(call[1]), int(call[2]))
		"music_start":
			music_loaded = not lib.seq_data.is_empty()
			music_start()
	if acts.is_valid():
		acts.call(c, call)


# sub_80015240: with the music on (OPTION's music byte, 0x801b25dc --
# KFGame.sound[1]), a sequence read (0x801b0a0c) and the level's bank open
# (slot 1's vab id, 0x801b0a38): SsSeqOpen of the music's buffer with that
# bank, SsSeqSetVol at the music byte both sides, SsSeqPlay for ever (loops
# 0), 0x801b0a04 1, and SsSetMVol(0x7f, 0x7f), the chip's main volume whole.
# @orig game:0x80015240 sub_80015240  status:verified -- tools/routines.py music_start_cases, 200 of 200 runs of the game's own over the music byte, the word that a sequence is read, the level's bank and the number SsSeqOpen answers: the calls in order, the two words after; the self-test this to it through music_plan
func music_start() -> void:
	for c in music_plan(true, int(KFGame.sound[1]) & 0xFF, music_loaded, int(slots.get(1, -1)), music_playing, music_seq):
		_music_call(c)


# What music_start and music_stop call, in order, by the state they find.
# SsSeqOpen's answer goes into 0x801b0a08 whatever it is and the calls after
# it take it from there (null here), -1 too.
# @port helper -- the two routines' calls as data
static func music_plan(start: bool, on: int, read: bool, vab: int, playing: int, seq: int) -> Array:
	if start:
		if on == 0 or not read or vab == -1:
			return []
		return [["open", vab], ["set_vol", null, on, on], ["play", null, 1, 0], ["playing", 1], ["volume", 0x7F, 0x7F]]
	if playing != 1:
		return []
	return [["stop", seq], ["close", seq], ["playing", 0]]


# @port engine -- one of music_plan's calls, over the port's library
func _music_call(c: Array) -> void:
	match str(c[0]):
		"open":
			music_seq = lib.seq_open(KFLibSnd.SEQ_AT, int(c[1]))
		"set_vol" when music_seq >= 0:
			lib.seq_set_vol(music_seq, int(c[2]), int(c[3]))
		"play" when music_seq >= 0:
			lib.seq_play(music_seq, int(c[2]), int(c[3]))
		"stop":
			lib.seq_stop(int(c[1]))
		"close":
			lib.seq_close(int(c[1]))
		"playing":
			music_playing = int(c[1])
		"volume":
			main_volume(int(c[1]))


# SsSetMVol(v, v), as every caller of the game's asks it.
# @port engine -- KFLibSnd.main_volume's two registers written into the chip
func main_volume(v: int) -> void:
	for x in KFLibSnd.main_volume(v, v):
		spu.write(int(x[0]), int(x[1]))


# sub_800152f8: the music playing stopped (SsSeqStop) and closed
# (SsSeqClose), 0x801b0a04 0.
# @orig game:0x800152f8 sub_800152f8  status:verified -- the same check's other half, 200 of 200: the word and the number strewn; through music_plan
func music_stop() -> void:
	for c in music_plan(false, 0, false, -1, music_playing, music_seq):
		_music_call(c)


# VAB.T's pair `pair` asked for into `slot`: the slot's chunk and its address
# in the chip -- slots 2, 1 and 0 their own; a spell's (3 to 0x32) the region
# spell_region names, the slot that held it closed; the creatures' and the
# level models' a chunk of their pool, or none and nothing asked -- the slot
# on its way (0xfe; not slots 0 to 2, whose old bank sounds until the new
# header is in), the chunk too (3), and the header queued.
# @orig game:0x80015ce0 vab_load  status:verified -- tools/banks.py load_runs, 160 of 160 loads of the game's own over strewn slots, chunks and library ids, every slot's kind: the slots, the chunks and the ids after the asking and after every read and every frame's upload, and the reads' sectors; the self-test this to it; and through keep_banks
func vab_load(pair: int, slot: int) -> void:
	var c := -1
	var chip := 0
	if slot < 3:
		c = 10 - slot
		chip = BASE[slot]
	elif slot < 0x33:
		c = 0 if spell_region == 0 else 1
		chip = 0x44800 if c == 0 else 0x47800
		if int(chunk_status[c]) != 0:
			_chunk_empty(3, 0x30, c)
			chunk_status[c] = 0
	elif slot < 0xB3:
		var pool: Array = CREATURE_POOL if slot < 0x93 else MODEL_POOL
		var got := pool_take(int(pool[0]), int(pool[1]), int(pool[2]), int(pool[3]))
		c = int(got[0])
		chip = int(pool[4]) + int(pool[5]) * int(got[1])
	if c < 0:
		return
	if slot >= 3:
		slots[slot] = KFSound.LOADING
	chunk_of[slot] = c
	chunk_status[c] = 3
	loaded[slot] = pair
	if dry:
		calls.append(["read", pair, slot, chip, c])
		return
	var info: Dictionary = pairs.get(str(pair), {})
	var r := disc.ask(KFDisc.place(KFLevelLoad.SOUNDS, 2 * pair), int(info.get("head", 2)), _vab_step, true)
	r["phase"] = 0
	r["pair"] = pair
	r["slot"] = slot
	r["chip"] = chip
	r["chunk"] = c


# The slot among the `n` from `first` that has chunk `c` and is not empty:
# its bank closed, the slot emptied.
# @port helper -- the loop vab_load's arm for the spells and sound_pool_take have a copy of each
func _chunk_empty(first: int, n: int, c: int) -> void:
	for s in range(first, first + n):
		if int(slots.get(s, -1)) != -1 and int(chunk_of.get(s, -1)) == c:
			var id := int(slots[s])
			lib.close_bank(id)
			if dry:
				calls.append(["close", id & 0xFFFF])
			slots[s] = -1
			chunk_of.erase(s)
			loaded.erase(s)
			return


# A bank's read come in. The header (phase 0): what the slot held closed --
# not -1, nor 0xfe on its way -- the new one opened at the slot's address, its
# id the slot's, and the samples' first 0x14 sectors asked; with no id free
# the load is over, its chunk on its way for good. A piece (1): it waits for
# the frame's vab_upload (2).
# @orig game:0x80015908 vab_load_step  status:verified -- through vab_load's check, 160 of 160; not the checksum of the header, whose failure reads it again
func _vab_step(r: Dictionary) -> void:
	match int(r["phase"]):
		0:
			var slot := int(r["slot"])
			var old := int(slots.get(slot, -1))
			if old != -1 and old != KFSound.LOADING:
				lib.close_bank(old)
				slots[slot] = -1
			var path := "res://sound/pair%03d.vh" % int(r["pair"])
			var vh := FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
			var id := lib.open_bank(vh, int(r["chip"]))
			slots[slot] = id
			if id == -1:
				disc.over(r)
				return
			r["phase"] = 1
			r["pcm"] = FileAccess.get_file_as_bytes("res://sound/pair%03d.pcm" % int(r["pair"]))
			r["sample"] = 0
			r["at"] = 0
			r["sent"] = 0
			disc.again(r, 0x14)
		1:
			r["phase"] = 2


# The loop's look at what the disc has brought (player.gd _tick), after which
# the blanks are counted anew; `at`, how far into the frame it comes (KFDisc.looked).
# @port helper -- res_upload_vram's and res_upload_spu's place in a frame
func frame_look(at := 0) -> void:
	looked = 0
	disc.on_to(at)
	disc.look()
	vab_upload()


# The frame's piece of a bank's samples: the one that is in sent to the chip,
# 0xa000 bytes of it at most, and the next asked for, or after the last the
# request over and the chunk wanted (1).
# @orig game:0x80015a48 res_upload_spu  status:verified -- through vab_load's check: what each frame sends and leaves
func vab_upload() -> void:
	if disc.ring.is_empty():
		return
	var r: Dictionary = disc.ring[0]
	if int(r.get("phase", -1)) != 2:
		return
	var slot := int(r["slot"])
	var got := lib.send_part(0xA000, int(slots.get(slot, -1)))
	if got == -1:
		lib.close_bank(int(slots.get(slot, -1)))
		slots[slot] = -1
		disc.over(r)
		return
	r["sent"] = int(r["sent"]) + lib.sent
	_place(r)
	if got == -2:
		r["phase"] = 1
		disc.again(r, 0x14)
		return
	disc.over(r)
	chunk_status[int(r["chunk"])] = 1


# The samples whose last byte the pieces sent so far have brought, at their
# addresses.
# @port engine -- the chip's memory written; a sample is whole here or not there
func _place(r: Dictionary) -> void:
	var rows: Array = pairs[str(r["pair"])]["samples"]
	while int(r["sample"]) < rows.size():
		var row: Array = rows[int(r["sample"])]
		if int(r["at"]) + int(row[3]) > int(r["sent"]):
			return
		var off := int(row[0]) * 2
		spu.place((int(r["chip"]) + int(r["at"])) >> 3, r["pcm"].slice(off, off + int(row[1]) * 2), int(row[2]))
		r["at"] = int(r["at"]) + int(row[3])
		r["sample"] = int(r["sample"]) + 1


# A pair into its slot and waited for.
# @port helper -- vab_load and res_wait, as a game's start has them (init_level_state's pair 0)
func load_pair(slot: int, pair: int) -> void:
	vab_load(pair, slot)
	disc.wait()


# The weapon's bank, as equip_weapon loads it: its sound byte b (0xff none),
# pair sound_records[0x60 + b].slot + 0x2f into slot 2, every equip, the same
# weapon's too.
# @orig game:0x8002bf00 equip_weapon+0x140  status:verified -- 420 of 420 with equip_weapon (tools/against.py): the byte, the record and vab_load(2, t + 0x2f, 2)
func weapon_bank(weapon: int) -> void:
	if weapon < 0 or weapon >= weapon_sound.size():
		return
	var b := int(weapon_sound[weapon])
	if b == 0xFF:
		return
	var rec := KFSound.records()
	if 0x60 + b >= rec.size():
		return
	var pair := int(rec[0x60 + b][0]) + 0x2F
	if hearing:
		heard.append(["vab_load", 2, pair, 2])
	vab_load(pair, 2)


# A spell's bank, as set_spell_a (which 0) and set_spell_b (1) load it: the
# spell's sound byte b (spell_table +2, 0xff none), the slot of record 0x90 +
# b, and unless that slot holds a bank already -- in either region -- pair
# slot + 0x5e into it at the region's address, the slot the region held
# before closed (vab_load's arm for slots 3..0x32, 0x80015d40).
# @port helper -- the bank load of player.gd set_spell_a and set_spell_b, which hold the slot and the hand
func spell_bank(which: int, spell: int) -> void:
	spell_region = which
	if spell < 0 or spell >= spell_sound.size():
		return
	var b := int(spell_sound[spell])
	if b == 0xFF:
		return
	var rec := KFSound.records()
	var slot := int(rec[0x90 + b][0])
	if slot == -1 or chunk_of.has(slot):
		return
	if hearing:
		heard.append(["vab_load", 2, slot + 0x5E, slot])
	vab_load(slot + 0x5E, slot)


# The creatures' banks, as render_walk asks for them every frame after its
# creature loop: sound_banks_keep(2, 0x91, 0x33, 0x60) over the 0x60 marks
# (a drawn creature's kind's +7 and +8, actors.gd) -- a marked slot with no
# chunk loaded (pair 0x91 + i into slot 0x33 + i), a marked one whose chunk
# was let go wanted again (2 -> 1), an unmarked one's let go (1 -> 2).
# @orig game:0x800408d0 sound_banks_keep  status:verified 1260/1260 -- tools/banks.py keep, which the game's own holds over every snapshot; the self-test this to it
func keep_banks(marks: PackedByteArray, first_pair := 0x91, first := 0x33, count := 0x60) -> void:
	for i in count:
		var slot := first + i
		var c := int(chunk_of.get(slot, -1))
		if i < marks.size() and marks[i] != 0:
			if c < 0:
				vab_load(first_pair + i, slot)
			elif int(chunk_status[c]) == 2:
				chunk_status[c] = 1
		elif c >= 0 and int(chunk_status[c]) == 1:
			chunk_status[c] = 2


# sound_pool_take: the pool's first free chunk, else its first one let go --
# the slot among the pool's that holds it closed and emptied, unless its vab
# id is -1 -- and its index in the pool; [-1, 0] when every chunk is wanted
# or on its way.
# @orig game:0x80015b9c sound_pool_take  status:verified 1260/1260 -- tools/banks.py pool_take, through keep
func pool_take(first: int, n: int, c0: int, nc: int) -> Array:
	for i in nc:
		if int(chunk_status[c0 + i]) == 0:
			return [c0 + i, i]
	for i in nc:
		var c := c0 + i
		if int(chunk_status[c]) != 2:
			continue
		_chunk_empty(first, n, c)
		chunk_status[c] = 0
		return [c, i]
	return [-1, 0]


# The sound a door's arm hands object_sound: its type row's +0xf, on the
# level in hand (from type 300 the level's own rows).
# @port data -- type_tone, the rows' +0xf tools/sound.py exports
func tone_of(type: int) -> int:
	var t: Array = type_tone.get(str(KFGame.level if KFGame.level >= 0 else 0), [])
	return int(t[type]) if type >= 0 and type < t.size() else 0xFF


# A door's sound where it stands: object_sound(r, its row's +0xf).
# @port engine -- the doors' object_sound acted out
func door(d) -> void:
	object([int(d["x"]), int(d["y"]), int(d["z"])], tone_of(int(d["type"])))


# What KFSound's routines read: the world as sound_play sees it.
# @port engine -- the game's bytes sound_play and sound_play_3d read, off the port
func world() -> Dictionary:
	var status := []
	for e in spu.envx():
		status.append(0 if int(e) == 0 else 2)
	return {"volume": int(KFGame.sound[0]), "banks": slots, "status": status,
		"listener": listener, "yaw": yaw, "coll": coll, "calls": [],
		"rand": Callable(self, "_rand")}


# @port helper -- KFRand.rand, the game's one sequence, for the sounds' world
func _rand() -> int:
	return KFRand.rand()


# The calls KFSound's routines and the levels' code made, carried out: a
# key-on to libsnd, the music's -- ["music", SsSeqSetVol's, SsSeqStop's or
# SsSeqClose's address, the handle, ...] (KFTicks.MUSIC_STOP) -- to its
# sequence, a VSync a vertical blank's wait for what follows it, and the main
# volume's ("volume", SsSetMVol).
# @port engine -- the library's calls of a KFSound routine or a level's code acted out, a VSync as a blank's wait
func run(w: Dictionary) -> void:
	var calls: Array = w["calls"]
	var wait := 0
	for c in calls:
		match String(c[0]):
			"vsync":
				wait += 1
			"key_on", "music", "volume":
				if wait == 0:
					_call(c)
				else:
					_later.append([wait, c])


# @port helper -- one of run's calls, now
func _call(c: Array) -> void:
	if String(c[0]) == "key_on":
		lib.key_on(int(c[1]), int(c[2]), int(c[3]), int(c[4]), int(c[5]), int(c[6]), int(c[7]))
		return
	if String(c[0]) == "volume":
		main_volume(int(c[1]))
		return
	var h := KFLibSnd.s16(int(c[2]))
	match int(c[1]):
		0x800677E8:
			lib.seq_set_vol(h, int(c[3]), int(c[4]))
		0x80071F9C:
			lib.seq_stop(h)
		0x80072CE8:
			lib.seq_close(h)
			if h == music_seq:
				music_playing = 0                 # 0x801b0a04, as the finale writes it


# The listener, as audio_listener_set copies it from camera_pose every frame:
# the eye's four words, the cell layer select_cell_layer finds (0 or 5), and
# the pose's four halfwords (pitch, yaw, roll and the pair after). Only the
# eye and the yaw are read by sound_play_3d; the rest is kept as the game
# keeps it. player.gd computes the layer through KFCollision._layer.
# @orig game:0x800156bc audio_listener_set  status:verified -- the eye, the cell layer and the angles, unmasked, after every frame: tools/worldframe.py, 54 556 of 54 556 frames of the game's own loop over 28 levels (framecheck.gd _heard); sound_play_3d reads the eye and yaw, the rest as the game keeps it
func listen(eye: Array, angles: Array, layer: int) -> void:
	listener = [int(eye[0]), int(eye[1]), int(eye[2])]
	listener_extra = int(eye[3]) if eye.size() > 3 else 0
	listener_layer = layer & 0xFFFF
	listener_angles = [int(angles[0]) & 0xFFFF, int(angles[1]) & 0xFFFF,
		int(angles[2]) & 0xFFFF, int(angles[3]) & 0xFFFF if angles.size() > 3 else 0]
	yaw = KFSound.s16(int(angles[1]))


# The menus' noises (ui_sound), as the game's 73 calls make them.
# @port engine -- KFSound.ui_sound's calls acted out
func ui(mode: int) -> void:
	if hearing:
		heard.append(["ui_sound", mode])
	var w := world()
	KFSound.ui_sound(w, mode)
	run(w)


# sound_play itself with the effects' volume at `vol` (OPTION 1's sliders,
# which set it as they move).
# @port engine -- KFSound.sound_play's calls acted out, at a volume of the caller's
func play_at(sound: int, left: int, right: int, note: int, vol: int) -> void:
	var w := world()
	w["volume"] = vol
	KFSound.sound_play(w, sound, left, right, note)
	run(w)


# A sound with no place (sound_play_2d).
# @port engine -- KFSound.sound_play_2d's calls acted out
func play_2d(sound: int, v: int) -> void:
	if hearing:
		heard.append(["sound_play_2d", sound, v])
	var w := world()
	KFSound.sound_play_2d(w, sound, v)
	run(w)


# A sound where an object stands (object_sound): `pos` its +0x14..+0x1c.
# @port engine -- KFSound.object_sound's calls acted out
func object(pos: Array, sound: int) -> void:
	var w := world()
	KFSound.object_sound(w, pos, sound)
	run(w)


# A sound at a place, sound_cue_at's or sound_cue_far's way.
# @port engine -- KFSound.sound_cue_at and cue_far's calls acted out
func cue(sound: int, pos: Array, note := 0, far := 0x5000, fade := 0x4800) -> void:
	var w := world()
	KFSound.cue_far(w, sound, pos, far, fade, note)
	run(w)


# The player's landing (landing_sound).
# @port engine -- KFSound.landing_sound's calls acted out
func landing(v: int) -> void:
	var w := world()
	KFSound.landing_sound(w, v)
	run(w)


# Every vertical blank, 60 a second whatever the game's frame: the chip on by
# a blank, then libsnd's tick reading its envelopes and writing it, and what a
# VSync held back let go.
# @port engine -- the console's vertical blank, on which snd_tick runs (VSyncCallback)
func _process(dt: float) -> void:
	_clock += dt
	var n := 0
	while _clock >= 1.0 / 60.0 and n < 8:
		_clock -= 1.0 / 60.0
		n += 1
		_blank()


# @port engine -- one vertical blank: vblank_count (0x8001a438's), the chip, libsnd's tick, the waits; and what the disc brings in looked at every fourth while a hold's frames do it and none of the loop (fade_frames, object_give, use_item)
func _blank() -> void:
	blanks = (blanks + 1) & 0xFFFFFFFF
	disc.blank()
	looked += 1
	if looked > 4 and KFGame.modal:
		frame_look()
		looked = 1
	KFGame.vblank_tick(blanks)
	spu.vblank()
	lib.spu.clear()
	if ticking:
		lib.tick(spu.envx())
	for x in lib.spu:
		spu.write(int(x[0]), int(x[1]))
	lib.spu.clear()
	var keep := []
	for h in _later:
		h[0] = int(h[0]) - 1
		if int(h[0]) <= 0:
			_call(h[1])
		else:
			keep.append(h)
	_later = keep
