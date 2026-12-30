extends Node
# The effects: what a creature's volley throws, and what that leaves behind.
#
# An effect is one of 128 slots of 0x4c bytes at effect_slots (0x801b80ec),
# and this keeps them as the game does, a byte at a time, so that every arm
# below reads and writes the offsets the game's does. tools/effects.py is the
# same machine in Python, held to the game's own effect_spawn and
# effect_driver run over the snapshots -- every slot, every frame, byte for
# byte -- and the self-test holds this to it (fxcheck.json).
#
#   +0    bits: 1 strikes the player, 2 the creatures; & 7 effect_collide's
#         flags      +1  the kind: the arm, and its spell_table record
#   +2 +3 the model is model_table[+3 + 0x28]   +4  0x80   +6 the percentage
#   +8    how it is drawn: & 3 0 not at all, & 0xc the matrix
#   +0xa  the layer it last met     +0xb a grace count    +0xd the half-step
#   +0xe  render_walk hands it to the draw (0x1f800084)    +0x10 life
#   +0x18 x y z (s32)   +0x28 angles   +0x30 scale x y z   +0x38 velocity
#   +0x44, +0x46 the kind's own
#
# effect_driver (0x8005bc50) runs each live slot once a game frame, after the
# creatures: its life counts down, at -1 it is freed, else effect_tick runs
# its kind's arm. The arms here:
#
#   0x23, 0x24  a creature's bolt (level 4's model-53 creatures): strikes the
#               player within its scale / 8 each frame, flies until it meets
#               the tiles, an object or the player, and leaves a puff (0x6f)
#               where it is, with two fifths of its velocity. Not drawn.
#   0x1f        a bolt that bobs up and down as it flies (model 0x4a)
#   0x22        a dart (model 0x49; level 4's model-67 creatures, level 12's)
#               -- both strike within their scale / 16 and meet the tiles alone
#   0x26        a spore (level 0's and 4's model-57 creatures)
#   0x6f        a puff: drifts, rises by +0x46, its scale grows by +0x44
#
# A slot spawned during the walk lands in the first free one from the top, so
# one below the slot that made it waits for the next frame and one above runs
# in this one -- the machine keeps that order because it keeps the slots.
#
# @exe game

const TICK_HZ := 15.0
const COUNT := 128
const STRIDE := 0x4C
const FAST := 0xC5C10              # a speed squared past it gets the half-step test
const TRAIL := 0x6F
const FIRE_BALL := 0x00
const SPLASH := 0x70
const STONE := 0x06
const WIND_CUTTER := 0x0D
const HAZE := 0x0B
const SHUDOM := 0x09
const WALWIND := 0x11
const RING := 0x5E                 # shudom's
const WAVE := 0x59                 # walwind's
const EARTH_WAVE := 0x07           # and 0x16, the same arms
const BORTECTH := 0x0C
const HOLD := 0x65                 # bortecth's
const METEOR := 0x5F
const BLAST := 0x5A                # meteor's
const ORLADIN := 0x15
const BURST := 0x58                # orladin's
const RAY := 0x5B                  # orladin's
const TORNADO := 0x0F
const FIRE_WALL := 0x01
const FIRE_STORM := 0x02
const FLAME := 0x04
const BREATH := 0x6E               # flame's: the empty arm
# The weapons' spells whose arms are here: ryu-ga's is wind cutter's two arms,
# anorium sword's the fire ball's with its own particle
const RYU_GA := 0x38
const CAPRICORN := 0x3A
const ANORIUM := 0x3E
const VACULACIA := 0x40
const SEATHS := 0x42
const MORGULINE := 0x4C
# and the rest: the excellector's two (one tick), 0x3c (no weapon's), triple
# fang's two (the second flash's arms), 0x4b (the second moonlight sword's
# second), the moonlight swords' marks with their pillars and bursts, dark
# slayer's two with their spheres, and 0x4b's sparks
const EXCEL1 := 0x36
const EXCEL2 := 0x37
const FALLER := 0x3C
const FANG := 0x46
const FLASH := 0x47                # and 0x14, flash itself, and 0x12
const MOON := 0x4B
const MARK := 0x78
const MARK2 := 0x7A
const PILLAR := 0x5C
const PILLAR2 := 0x5D
const MOON_BURST := 0x48
const SLAYER2 := 0x7C
const SLAYER := 0x7B
const SPHERE2 := 0x44
const SPHERE := 0x45
const SPARK := 0x03
const LIGHTNING := 0x71            # the creatures' 0x7d and 0x81; bolts 0x72, 0x7e, 0x80; spheres 0x13, 0x29, 0x2d
const FREEZE := 0x10
const THEDEK := 0x05
const SEGMENT := 0x74              # freeze's trail
const SEGMENT2 := 0x67             # thedek's
const BLADE := 0x6C                # thedek's blades
const TRAILS := 0x801E7594         # four trails of 24 entries of 24 bytes
const BANK_KEY := 0x20000          # KFAnim's key for model_table[index] of the resident bank
const EMPTY := [0x08, 0x0A, 0x0E, 0x18, 0x1D, 0x2B, 0x39, 0x3B, 0x3D, 0x3F, 0x41, 0x43, 0x49,
	0x4A, 0x4D, 0x4E, 0x4F, 0x54, 0x57, 0x60, 0x61, 0x62, 0x63, 0x68, 0x69, 0x6A, 0x6B, 0x6D,
	0x6E, 0x73, 0x75, 0x76, 0x77, 0x79, 0x7F]   # effect_spawn's arm 0x80055b18: set up, freed
const TRAIL_ARGS := [0xE10, -0x80, 5, 0x16, 0, 1, 3]   # 0x80058f50's, after the velocity
const QUERY := {1: 0xA1, 2: 0x31, 3: 0xB1, 4: 0x01}    # effect_collide: +0 & 7 -> flags
const GROW := 0x96
const RISE := 0x28
const SINK := 0x55
const TURN := 0x21
const OWN := 0x320
const BODY := 0x6A4
const EYE_UP := 0x640               # the player's eye above their feet, what is aimed at
const SEEK_REACH := 0x5DC0          # effect_seek's reach, both halves
const SEEK_CONE := 0x1000           # the cone it hands sub_8002b80c: any bearing
const EDGE := 0x400
const MODEL_BASE := 0x28           # model_table[+3 + 0x28]: the resident bank
const LOOT := preload("res://loot.gd")   # game_basis, the game's turn in Godot's axes

var m := PackedByteArray()         # effect_slots, as the game keeps them
var current := -1                  # 0x801ba6f0: the slot being run, an offset into m
static var records := {}           # kind -> its spell_table record (24 bytes), read once
var layer_offset: int:             # collision_layer_offset after the last tile query, anyone's
	get:
		return coll.layer_offset if coll != null else 0
	set(v):
		if coll != null:
			coll.layer_offset = v
var world = null                   # what the effects ask of the game; this node, or a stand-in
var collide_actor := -1             # 0x801e648c: the creature the last query met
var collide_mask := 0               # 0x801e6488: what the last query answered
var volleying := false               # a creature throws (actors.gd), and no player
var low := [KFCollision.KEEP, KFCollision.KEEP, KFCollision.KEEP]          # what they left at its sp+0x28, or KEEP (collision.gd low)
var left := []                       # the words the frame's creatures left there (stack_left)
var tick_frame := PackedByteArray()  # effect_tick's stack frame (0x2b8): what one arm leaves the next
var surface18 := 100000             # 0x801e647c: the water the last query found
var collision_surface := 100000     # 0x801e6474: the nearest surface the last tile query found
var trails := PackedByteArray()     # 0x801e7594: freeze's and thedek's four trails
var trail_next := 0                 # gp+0x124: the next of them
var acc := 0.0
# What the effects asked to hear, in order, as tools/effects.py Machine.heard:
# ["far", sound, x, y, z] where an effect is (effect_sound), ["2d", sound, v]
# for one with no place; the node plays and empties it each frame (_heard)
var heard: Array = []
var player: Node3D
var camera: Camera3D              # the eye, which draw_transform turns three of the four by
var coll: KFCollision
var templates := {}                # model_table index -> a node holding its TMD objects' nodes, mNNN_K of effectsNN.gltf
var nodes := {}                    # slot -> the node drawing it, and its model


# What the game's one table holds as the level in hand is left, for the next
# world's node: no routine a change of level runs frees a slot (sub_8005bbf4,
# free_all, is game_main's alone), so what flies goes on flying there; and
# effect_tick's stack holds what the last creature awake left on it until one of
# the next level's does. {} the first time, and after a game begun anew.
static var crossed := {}


# Before any node's _ready: the player's, which comes first, may put a loaded
# save's marks into the table (player.gd _save_effects).
# @port engine -- the table as the last world's node left it, or every slot free
func _enter_tree() -> void:
	player = get_node_or_null("../Player")
	clear()
	if not crossed.is_empty():
		m = crossed["m"]
		trails = crossed["trails"]
		trail_next = int(crossed["next"])
		left = crossed["left"]
		tick_frame = crossed["frame"]
		crossed = {}


# @port engine -- the table kept for the next world's node, shifted as the crossing shifts the world
func cross(by: Vector3i) -> void:
	crossed = {"m": shift_slots(m.duplicate(), by), "trails": trails.duplicate(), "next": trail_next, "left": left, "frame": tick_frame.duplicate()}


# world_shift over effect_slots: the place at +0x18 of each slot in use --
# but of those whose +8 has both bits 0xc, which stand by something else.
# @orig game:0x80017afc world_shift+0x58  status:verified -- tools/routines.py shift_cases, 300 of 300 runs of the game's own stretch of level_load, its 128 slots strewn, every byte; the self-test
static func shift_slots(b: PackedByteArray, by: Vector3i) -> PackedByteArray:
	for k in COUNT:
		var o := STRIDE * k
		if b[o] == 0xFF or b[o + 8] & 0xC == 0xC:
			continue
		for i in 3:
			b.encode_s32(o + 0x18 + 4 * i, KFTriggers.s32(b.decode_s32(o + 0x18 + 4 * i) + by[i]))
	return b


# @port data -- the kinds' spell_table records (fxrecords.json, tools/effects.py), the player, its camera, its collision and the models in effectsNN.gltf
func _ready() -> void:
	world = self
	player = get_node_or_null("../Player")
	if player:
		camera = player.get_node_or_null("Camera") as Camera3D
	if player and player.get("coll") is KFCollision:
		coll = player.get("coll")
	load_records()
	load_pages(KFGame.current_level())
	var models := get_node_or_null("../EffectModels")
	if models:
		var objects := {}
		for n in models.get_children():
			var nm := str(n.name)
			if n is Node3D and nm.begins_with("m") and "_" in nm:
				var mk := nm.substr(1).get_slice("_", 0).to_int()
				if not objects.has(mk):
					objects[mk] = []
				objects[mk].append([nm.get_slice("_", 1).to_int(), n])
		for mk in objects:
			# the model's objects under one node, in their order, one shown at a time
			var holder := Node3D.new()
			holder.name = "m%03d" % mk
			holder.visible = false
			models.add_child(holder)
			var list: Array = objects[mk]
			list.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
			for e in list:
				var ob: Node3D = e[1]
				models.remove_child(ob)
				holder.add_child(ob)
			templates[mk] = holder


# sub_8005bbf4, game_main's once a game starts: every one of the 128 slots'
# +0 0xff -- free -- and nothing else of them touched.
# @orig game:0x8005bbf4 sub_8005bbf4  status:verified -- tools/routines.py, the game's own over a1's slots strewn at random, 3 of 3 tables byte for byte; the self-test this to it
func free_all() -> void:
	for k in COUNT:
		m[k * STRIDE] = 0xFF


# @port data -- fxrecords.json: spell_table's records, by kind
func load_records(path := "res://fxrecords.json") -> void:
	if not records.is_empty() or not FileAccess.file_exists(path):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		return
	for k in d.get("records", {}):
		records[int(k)] = PackedByteArray((d["records"][k] as Array).map(func(v): return int(v)))


# @port helper -- every slot free, as init leaves them: the slots zeroed (game_main's block_zero of 0x801b77ec, which holds them) and freed (free_all)
func clear() -> void:
	heard.clear()
	m.resize(COUNT * STRIDE)
	m.fill(0)
	free_all()
	tick_frame.resize(0x2B8)
	tick_frame.fill(0)
	trails.resize(4 * 576)
	trails.fill(0)
	trail_next = 0
	volley_left = PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0])


# @port engine -- runs effect_driver at the game's 15 frames a second
func _process(dt: float) -> void:
	if KFGame.modal:                  # object_give's frames: they stand still
		return
	if KFGame.follow:                 # the game's own, laid in by ghost.gd
		_draw_all()
		return
	_draw_all()


# effect_driver in its place in game_main's frame, after actor_tick_driver
# (player.gd _tick calls it); not while the world is held or the effects are
# the game's.
# @port engine -- effect_driver a frame of the game's, as player.gd's frame asks
func game_frame() -> void:
	if KFGame.modal or KFGame.follow:
		return
	driver()


# What an effect asked to hear, played as it asks: among the creatures' own
# and from where the frame before left the player. Until 2026-12-26 the
# rendered frame after played them, by a listener already moved.
# @port engine -- heard handed to KFAudio
func _heard() -> void:
	if heard.is_empty():
		return
	var a := KFAudio.get_audio()
	for c in heard:
		if String(c[0]) == "far":
			a.cue(int(c[1]), [int(c[2]), int(c[3]), int(c[4])], 0, 0x6D60, 0x7148)
		elif String(c[0]) == "cue":
			a.cue(int(c[1]), [int(c[2]), int(c[3]), int(c[4])])
		else:
			a.play_2d(int(c[1]), int(c[2]))
	heard.clear()


# --- bytes ----------------------------------------------------------------

# @port helper -- a byte of the slots
func u8(o: int) -> int:
	return m[o]


# @port helper -- an unsigned halfword of the slots
func u16(o: int) -> int:
	return m.decode_u16(o)


# @port helper -- a signed halfword of the slots
func s16(o: int) -> int:
	return m.decode_s16(o)


# @port helper -- an unsigned word of the slots
func u32(o: int) -> int:
	return m.decode_u32(o)


# @port helper -- a signed word of the slots
func s32(o: int) -> int:
	return m.decode_s32(o)


# @port helper -- stores, the way sb, sh and sw truncate
func w8(o: int, v: int) -> void:
	m[o] = v & 0xFF


# @port helper -- a halfword store
func w16(o: int, v: int) -> void:
	m.encode_u16(o, v & 0xFFFF)


# @port helper -- a word store
func w32(o: int, v: int) -> void:
	m.encode_u32(o, v & 0xFFFFFFFF)


# @port helper -- bytes copied in, as the lwl/lwr and swl/swr pairs copy them
func put(o: int, data: PackedByteArray) -> void:
	for i in data.size():
		m[o + i] = data[i]


# @port helper -- two's complement of a 32-bit sum
static func s32v(v: int) -> int:
	v &= 0xFFFFFFFF
	return v - 0x100000000 if v & 0x80000000 else v


# x / 5 as the compiler builds it: 0x66666667, a shift, the sign -- toward 0.
# @port helper -- the division by five 0x80058fa8 does with a multiply
static func div5(x: int) -> int:
	x = s32v(x)
	var q := (x * 0x66666667) >> 32
	return (q >> 1) + (1 if x < 0 else 0)


# --- making one -----------------------------------------------------------

# The stack arguments a call effect_tick makes leaves in its frame from
# sp+0x10: the next call that hands fewer and reads more takes them -- flash's
# second burst (0x80059c90) takes five. A pointer is laid as 0: no reader
# takes one. In the game the rest of its frame -- the code that runs between
# two passes of effect_driver -- can write there too; here only the effects do.
# @port helper -- the outgoing words of effect_tick's frame, kept in tick_frame
func out_words(words: Array) -> void:
	for i in words.size():
		tick_frame.encode_u32(0x10 + 4 * i, int(words[i]) & 0xFFFFFFFF)


# effect_alloc (0x80053b64): the first slot from the top whose +0 is 0xff.
# @orig game:0x80053b64 effect_alloc  status:verified -- through effect_spawn, 189 of 189 runs of the game's own (tools/effects.py)
func alloc() -> int:
	for k in COUNT:
		if m[k * STRIDE] == 0xFF:
			return k * STRIDE
	return -1


# effect_spawn(a0, a1, kind, point, ...): `point` the 16 bytes a3 points at
# (or empty), `args` the stack arguments from the fifth on -- a pointer as the
# bytes it points at. The slot's offset, or -1 when none is free.
# `direct`: called by effect_tick itself, which leaves the stack words in its
# frame (out_words).
# @orig game:0x80053c84 effect_spawn  status:verified 189/189 -- all 130 kinds: the common setting up, the 95 arms and the 35 empty ones that free the slot, and their sounds (_spawn_sound); tools/effects.py's, which the game's own holds -- machine_check 189 of 189 runs, magic_check, fire_check, fire_world_check, spell_hit_check's parts and volley_check, every slot, frame and sound -- and the self-test holds this to
func spawn(a0: int, a1: int, kind: int, point: PackedByteArray, args: Array,
		direct := false) -> int:
	if direct:
		var words := []
		for v in args:
			words.append(int(v) if typeof(v) == TYPE_INT else 0)
		out_words(words)
	var s := alloc()
	if s < 0:
		return -1
	w8(s, a1)
	w8(s + 1, kind)
	if point.size() >= 16:
		put(s + 0x18, point.slice(0, 16))
	w8(s + 0xA, 3)
	var vel = args[0] if not args.is_empty() else null
	if vel is PackedByteArray:
		put(s + 0x38, (vel as PackedByteArray).slice(0, 8))
	else:
		for o in [0x3C, 0x3A, 0x38]:
			w16(s + o, 0)
	for o in [0x34, 0x32, 0x30]:
		w16(s + o, 0x1000)
	var f0 := u8(s)
	w8(s + 7, 0)
	w8(s + 6, a0)
	for o in [0x2C, 0x2A, 0x28, 0x14]:
		w16(s + o, 0)
	w8(s + 5, 0)
	w8(s + 8, 1)
	var pstate := int(player.get("pstate")) if player and player.get("pstate") != null else 0
	w8(s + 0xB, 8 if (f0 & 0x40) != 0 and pstate == 1 else 1)
	var vx := s16(s + 0x38)
	var vy := s16(s + 0x3A)
	var vz := s16(s + 0x3C)
	w16(s + 0x12, 0)
	w8(s + 9, 0)
	w8(s + 0xC, 0xFF)
	w16(s + 0x10, -1)
	w8(s + 0xD, 1 if FAST < s32v(vx * vx + vy * vy + vz * vz) else 0)
	w16(s + 0xE, 0)
	if kind >= 0x82 or kind in EMPTY:
		w8(s, 0xFF)
		return s
	match kind:
		0x1F:                               # 0x80054d50, a bolt that bobs
			_aimed(s, 0x22)
			w8(s + 9, 0)
			w16(s + 0x3A, 0)
			w16(s + 0x44, 1)
			w16(s + 0x46, 0)
		0x22:                               # 0x80054b5c
			_aimed(s, 0x21)
			w8(s + 9, 5)
		0x23:                               # 0x80054be4
			w8(s + 8, 0)
			w16(s + 0x10, 0x14)
			put(s + 0x28, (args[1] as PackedByteArray).slice(0, 8))
			w16(s + 0xE, 0xC0)
			w8(s + 0xD, 1)
		0x24:                               # 0x80054c2c
			w8(s + 8, 0)
			w16(s + 0x10, 0x3C)
			put(s + 0x28, (args[1] as PackedByteArray).slice(0, 8))
			w16(s + 0xE, 0xC0)
		0x26:                               # 0x80054338
			setup(s, 0x24, 0x400, 5)
			w16(s + 0xE, 0x40)
			w16(s + 0x10, 0x32)
			w8(s + 0xD, 1)
			w16(s + 0x44, 0x14)
			w32(s + 0x1C, s32(s + 0x1C) - 0xC8)
		SPLASH:                             # 0x800557dc
			w8(s + 8, 1)
			w8(s + 4, 0x80)
			w8(s + 2, 0x2A)
			w8(s + 3, 0x2A)
			w16(s + 0x32, 0)
			w16(s + 0x34, int(args[1]))
			w16(s + 0x30, int(args[1]))
			w16(s + 0x44, int(args[2]))      # its sound's timer (gp+0x1dc) the game keeps, the call itself compiled out
		STONE, 0x33:                        # 0x800541f4; 0x33's 0x800541ec, +0xe 0
			w16(s + 0xE, 0x40 if kind == STONE else 0)
			w8(s + 8, 1)
			w8(s + 4, 0x80)
			w8(s + 2, 0xF)
			w8(s + 3, 0xF)
			w8(s + 0x44, 0)
			w16(s + 0x10, 0x46)             # and its sound (0x32): _spawn_sound
		WIND_CUTTER, RYU_GA:                # 0x800544b8
			setup(s, 0xD, 0x1400, 5)        # after its sound (0x2b)
			w16(s + 0x10, 0x2D)
			w8(s + 0x44, 0)
			w8(s + 0xD, 1)
			w16(s + 0x2A, int(world.field("vy")))   # the view's angles; pitch and roll 0
			w16(s + 0x2E, 0)
			w16(s + 0x30, 0x1800)
			w16(s + 0x32, 0x1000)
			w16(s + 0x28, 0)
			w16(s + 0x2C, 0)
			w16(s + 0x34, 0x2000)
		HAZE:                               # 0x80054b08
			particle(s, 0x16, 0x1000, 5)
			w16(s + 0x10, 0x46)
			w16(s + 0xE, 0xC0)              # its sound (0x94) with a cast's third: _spawn_sound
		SHUDOM:                             # 0x80054e54
			_flat(s, 0x33, 0x4B0)
			w16(s + 0xE, 0)
			w16(s + 0x46, int(world.field("vy")))   # and its sound (0x92): _spawn_sound
		WALWIND:                            # 0x80054804
			_flat(s, 0x32, 0xBB8)           # and its sound (0x98): _spawn_sound
		RING:                               # 0x80054b7c
			w8(s + 8, 1)
			w8(s + 4, 0x80)
			w8(s + 2, 0x1E)
			w8(s + 3, 0x1E)
			w16(s + 0x10, 0x1E)
			w16(s + 0x32, 0x1000)
			w8(s + 9, 0)
			w16(s + 0x30, 0xA)
			w16(s + 0x34, 0xA)
			w16(s + 0x28, 0x400)
			w16(s + 0x2C, 0)
			w16(s + 0xE, 0)
			w16(s + 0x2A, int(args[1]))     # and its sound (0x26): _spawn_sound
		WAVE:                               # 0x80054894
			w8(s + 8, 1)
			w8(s + 2, 0x1F)
			w8(s + 3, 0x1F)
			w8(s + 0xC, 0x34)
			w16(s + 0x12, 0x1000)
			w16(s + 0x32, 0x7D0)
			w8(s + 4, 0)
			w8(s + 9, 5)
			w16(s + 0x30, 0x28)
			w16(s + 0x34, 0x28)
			w16(s + 0x10, 0x50)
			w16(s + 0x44, 0)
			w8(s + 0xB, 5)
		EARTH_WAVE, 0x16:                   # 0x80054ef4
			w8(s + 8, 1)
			w8(s + 4, 0x80)
			w8(s + 2, 0xE)
			w8(s + 3, 0xE)
			w8(s + 0xC, 0x34)
			w16(s + 0x12, 0x1000)
			w16(s + 0x34, 0)
			w16(s + 0x30, 0)
			w16(s + 0x44, int(args[1]))     # how far it goes
			w16(s + 0x46, int(args[2]))     # how fast
			w16(s + 0x48, int(args[3]))     # the strike's scale
			w16(s + 0xE, (int(args[4]) & 0xFFFF) << 6)   # and its sound (0x23): _spawn_sound
		BORTECTH:                           # 0x80054a84
			setup(s, 0x1F, 0xAF0, 5)
			w16(s + 0x10, 0x3C)
			w16(s + 0x32, 0x1400)
			for o in [0x4A, 0x48, 0x46, 0x44]:
				w16(s + o, 0)
			w16(s + 0xE, 0x80)              # and its sound (0x95): _spawn_sound
		HOLD:                               # 0x80054ac8
			setup(s, 0x20, 0x1B58, 5)
			w16(s + 0x10, 0x3C)
			for o in [0x4A, 0x48, 0x44]:
				w16(s + o, 0)
			w16(s + 0x32, 0)
			w16(s + 0xE, 0x40)
			w16(s + 0x46, int(args[1]))     # the creature held, or -1
		METEOR:                             # 0x8005593c
			_spawn_meteor(s)
		FLAME:                              # 0x80054dd4
			w8(s + 8, 1)
			w8(s + 9, 5)
			w8(s + 2, 0x29)
			w8(s + 3, 0x29)
			w8(s + 0xC, 0x34)
			w16(s + 0x12, 0x1000)
			w8(s + 4, 0)
			for o in [0x34, 0x32, 0x30]:
				w16(s + o, 0xBB8)
			put(s + 0x28, (args[1] as PackedByteArray).slice(0, 8))   # the view's angles, pitch too
			w16(s + 0x10, 0x96)
			w8(s + 0x45, 0)
			w16(s + 0xE, 0x80)              # and its sound (0x90): _spawn_sound
		FIRE_STORM:                         # 0x800540b8
			particle(s, 9, 0x1B58, 5)
			for o in [0x38, 0x3A, 0x3C]:
				w16(s + o, u16(s + o) - 0x40 + (int(world.rand()) >> 8))
			w16(s + 0x10, 0x50)
			w8(s + 0xB, 3)
			w16(s + 0xE, 0x40)
			w8(s + 0x44, int(args[1]))      # its creature: the slot, 0xfe the player, 0xff none
			# and the last of a cast's three (args[2] 2), its sound (0x2d): _spawn_sound
		FIRE_WALL:                          # 0x80053fa8
			w8(s + 9, 5)
			w8(s + 2, 0x28)
			w8(s + 3, 0x28)
			w8(s + 0xC, 0x34)
			w16(s + 0x12, 0x1000)
			w8(s + 8, 1)
			w8(s + 4, 0)
			w16(s + 0x30, 0x7D0)
			w16(s + 0x32, 0xA)
			w16(s + 0x34, 0x7D0)
			put(s + 0x28, (args[1] as PackedByteArray).slice(0, 8))   # the view's angles
			w16(s + 0x28, 0)
			w16(s + 0x2C, 0)
			w16(s + 0x3A, 0)
			w16(s + 0x44, 0)
			w16(s + 0x10, 0x78)
			w16(s + 0xE, 0)
			w8(s + 0xD, 1)                  # and its sound (0x31): _spawn_sound
		TORNADO:                            # 0x80054294
			var i := int(args[2])           # the first of the two 0, the second 1
			w8(s + 4, 0x80)
			w8(s + 2, 8)
			w8(s + 3, 8)
			w8(s + 9, 5)
			w16(s + 0x10, 0x32)
			w16(s + 0x32, 0xC80)
			w8(s + 8, 1)
			w8(s + 0x44, 0)
			w8(s + 0xD, 1)
			w16(s + 0xE, 0x40)
			w16(s + 0x30, 2000 * i + 0xC80)
			w16(s + 0x34, 2000 * i + 0xC80)
			w16(s + 0x2A, i << 11)          # and the first, its sound (0x96): _spawn_sound
		ORLADIN:                            # 0x800543e8
			particle(s, 0x37, 0x1800, 5)
			w16(s + 0x10, 0x78)
			w8(s + 0xD, 1)
			w16(s + 0x44, 0)
			w16(s + 0xE, 0x40)              # and its sound (0x9a): _spawn_sound
		BURST:                              # 0x800548ec
			setup(s, 0x15, 0, 5)
			for o in [0x30, 0x32, 0x34]:
				w16(s + o, int(args[1]))
			w16(s + 0x10, 0x2D)
			for o in [0x28, 0x2A, 0x2C]:
				w16(s + o, 0)
			w16(s + 0xE, (int(args[2]) & 0xFFFF) << 6)
		RAY:                                # 0x80055788
			w8(s + 4, 0x80)
			w8(s + 2, 0xB)
			w8(s + 3, 0xB)
			w8(s + 8, 5)
			w8(s + 9, 5)
			w8(s + 0xC, 0x33)
			w16(s + 0x32, 0xC00)
			w16(s + 0x10, 0x14)
			w16(s + 0x12, 0x1000)
			w16(s + 0x30, 0x1000)
			w16(s + 0x34, 0x1000)
			w16(s + 0xE, 0x40)
		BLAST:                              # 0x800553a8
			w8(s + 8, 1)
			w8(s + 4, 0x80)
			w8(s + 2, 0x1E)
			w8(s + 3, 0x1E)
			w8(s + 0xC, 0x34)
			w16(s + 0x12, 0x1000)
			w16(s + 0x30, 0xA)
			w16(s + 0x34, 0xA)
			w16(s + 0x44, int(args[1]))     # how far it goes
			w16(s + 0x46, int(args[2]))     # how fast
			w16(s + 0xE, 0)
			w16(s + 0x48, int(args[3]))     # the strike's scale; and its sound (0x23): _spawn_sound
		FIRE_BALL, ANORIUM:                 # 0x80053e98, anorium's 0x80053e8c
			particle(s, 9 if kind == FIRE_BALL else 0x3B, 0x1000, 5)
			w16(s + 0xE, 0x40)
			w16(s + 0x10, 0x32)             # sub_800532d4's sound between: _spawn_sound
			w8(s + 0xD, 1)
		CAPRICORN:                          # 0x800543b4
			particle(s, 0xA, 0xC00, 5)
			w16(s + 0x10, 0x32)
			w8(s + 0xD, 1)
			w16(s + 0xE, 0x40)              # with its sound (0x64): _spawn_sound
		SEATHS:                             # 0x80054940
			_spawn_seaths(s)
		MORGULINE:                          # 0x8005422c
			w8(s + 8, 1)
			w8(s + 4, 0x80)
			w8(s + 2, 0xF)
			w8(s + 3, 0xF)
			w16(s + 0x10, 0x50)
			w16(s + 0xE, 0x80)              # with its sound (0x36): _spawn_sound
		VACULACIA:                          # 0x8005474c
			particle(s, 0x43, 0x1400, 5)
			w16(s + 0x10, 0x46)
			w8(s + 0x44, 0)
			w8(s + 0xD, 0)
			w16(s + 0xE, 0)                 # with its sound (0x67): _spawn_sound
		0x1A:                               # 0x8005585c, fire resist's mark
			var i := int(args[1]) if args.size() > 1 and args[1] != null else 0
			orbit(s, 0x18, i << 11, 14 * i - 7)
			w16(s + 0xE, 0xC0)
		0x1B:                               # 0x8005588c, refusal's
			orbit(s, 0x2F, 0, 0)
			w16(s + 0xE, 0x80)
		0x1C:                               # 0x800558a8, missile shield's
			var i := int(args[1]) if args.size() > 1 and args[1] != null else 0
			orbit(s, 0x18, i << 11, 14 * i - 7)
			w16(s + 0xE, 0x80)
		0x17:                               # 0x800558d4, earth heal
			w8(s + 8, 0)
			w16(s + 0x10, 8)
		0x19:                               # 0x800558f4, antidote
			w8(s + 8, 0)
			w16(s + 0x10, 0x10)
			w16(s + 0xE, 0x80)
		0x1E:                               # 0x80055918, blessings
			w8(s + 8, 0)
			w16(s + 0x10, 0x10)
			w16(s + 0xE, 0x40)
		EXCEL1:                             # 0x80054538, its size by its place in the cast
			setup(s, 0x3D, 0x1000, 5)
			var n := int(args[1])
			w16(s + 0x30, (n << 10) + 0x1800)
			w16(s + 0x34, (n << 10) + 0x1800)
			w16(s + 0x10, 0x28)
			w8(s + 0x44, 0)
			w8(s + 0xD, 0)
			w16(s + 0x32, (n << 10) + 0xC00)
			put(s + 0x28, _view())
			w16(s + 0xE, 0x40)
		EXCEL2:                             # 0x800545c4
			setup(s, 0x39, 0x1B58, 5)
			w16(s + 0x10, 0x30)
			w8(s + 0x44, 0)
			w8(s + 0xD, 0)
			w16(s + 0xE, 0x40)
			_face(s)
			w16(s + 0x2C, 0)                # with its sound (0x63): _spawn_sound
		FALLER:                             # 0x8005477c
			setup(s, 0x1E, 0x64, 0)
			w16(s + 0x32, 0x800)
			w16(s + 0x30, 0x64)
			w16(s + 0x34, 0x64)
			w16(s + 0x10, 0x2D)
			put(s + 0x28, _view())
			w16(s + 0x3A, -0x1E)
			w16(s + 0x28, 0)
			w16(s + 0x2C, 0)
			w8(s + 0xB, 5)
			w16(s + 0xE, 0)
			w16(s + 0x44, 0)
			w32(s + 0x1C, s32(s + 0x1C) - 0xC8)
		FANG:                               # 0x80054690
			setup(s, 0x3F, 0x800, 5)
			w16(s + 0x34, 0xC00)
			w16(s + 0x10, 0x3C)
			w8(s + 0xD, 1)
			w8(s + 0xB, 3)
			put(s + 0x28, _view())
			w16(s + 0x44, 0)
			w16(s + 0xE, 0x100)
			w16(s + 0x46, int(args[1]))     # with its sound (0x2d): _spawn_sound
		FLASH, 0x14, 0x12:                  # 0x80055424; 0x12 at 0x80055414
			_spawn_flash(s, kind, args)
		MOON:                               # 0x80054188
			setup(s, 0x44, 0x1400, 5)
			put(s + 0x28, _view())
			w8(s + 0xD, 1)
			w16(s + 0x10, 0x64)
			w8(s + 0xB, 5)
			w8(s + 0x44, 0)
			w16(s + 0xE, 0)                 # with its sound (0x66): _spawn_sound
		SPARK:                              # 0x8005415c
			particle(s, 0x45, 0x1000, 5)
			w16(s + 0x10, 0xC)
			w16(s + 0x32, 0)
			w16(s + 0xE, 0x40)
		MARK, MARK2:                        # 0x80055524
			w8(s + 8, 1)
			w8(s + 4, 0x80)
			w8(s + 9, 5)
			w8(s + 2, 0x3A)
			w8(s + 3, 0x3A)
			w8(s + 0xC, 0x34)
			w16(s + 0x12, 0x1000)
			w16(s + 0x10, 0x2D)
			put(s + 0x28, (args[1] as PackedByteArray).slice(0, 8))
			w16(s + 0x30, 0x1800)
			w16(s + 0x32, 0xA00)
			w16(s + 0x34, 0xC00)
			w16(s + 0xE, 0)                 # with its sound (0x66): _spawn_sound
		PILLAR, PILLAR2:                    # 0x800555b4, 0x800555e8
			particle(s, 0xB, 0x1800, 5)
			w16(s + 0x32, 0)
			w8(s + 0x44, 0)
			w16(s + 0x3A, 0)
			w16(s + 0xE, 0x40 if kind == PILLAR else 0)
			w8(s + 0x45, int(args[1]))      # the mark's slot
		MOON_BURST:                         # 0x800554d0
			_from_nothing(s, 0x40)
			w8(s + 0x44, int(args[1]))      # the frames it waits
		SPHERE2, SPHERE:                    # 0x80055618
			_from_nothing(s, 0xC0)
			w16(s + 0x44, int(args[1]))     # how large it grows
		SLAYER2:                            # 0x8005566c
			w8(s + 8, 1)
			w8(s + 4, 0x80)
			w8(s + 9, 5)
			w8(s + 2, 0x20)
			w8(s + 3, 0x20)
			w8(s + 0xC, 0x34)
			w16(s + 0x12, 0x1000)
			w16(s + 0x10, 0x32)
			put(s + 0x28, _view())
			w16(s + 0x32, 0x2000)
			w16(s + 0x30, 0x15E)
			w16(s + 0x34, 0x15E)
			w16(s + 0x28, 0)
			w16(s + 0x2C, 0)
			w16(s + 0x3A, 0)
			w16(s + 0xE, 0x40)
			w32(s + 0x1C, s32(s + 0x1C) + 0x960)   # with its sound (0x65): _spawn_sound
		SLAYER:                             # 0x80055718: not drawn
			w8(s + 8, 0)
			w16(s + 0x10, 0x14)             # with its sound (0x65): _spawn_sound
		FREEZE, THEDEK:                     # 0x80054f5c, 0x8005506c
			_spawn_freeze(s, kind, args)
		SEGMENT, SEGMENT2:                  # 0x8005516c, 0x800551e0
			_spawn_segment(s, kind, args)
		BLADE:                              # 0x80054044, a thedek blade
			w8(s + 8, 1)
			w8(s + 9, 5)
			w8(s + 2, 0x38)
			w8(s + 3, 0x38)
			w8(s + 0xC, 0x34)
			w16(s + 0x12, 0x1000)
			w8(s + 4, 0)
			w16(s + 0x30, 0xFA0)
			w16(s + 0x32, 0x100)
			w16(s + 0x34, 0xFA0)
			w16(s + 0x28, 0)
			w16(s + 0x2C, 0)
			w16(s + 0x44, 0)
			w16(s + 0x10, 0x32)
			w16(s + 0xE, 0)
			for o in [0x38, 0x3A, 0x3C]:
				w16(s + o, 0)
			w16(s + 0x2A, int(args[1]))     # its place round the creature
		0x20, 0x25:                         # 0x80054c68, a bolt drawn as model 0x2b
			w8(s + 8, 1)
			w8(s + 4, 0x80)
			w8(s + 2, 0x2B)
			w8(s + 3, 0x2B)
			w8(s + 9, 5)
			w16(s + 0x10, 0x46)
			for o in [0x34, 0x32, 0x30]:
				w16(s + o, 0x1000)
			put(s + 0x28, (args[1] as PackedByteArray).slice(0, 8))
			w16(s + 0xE, 0x140)
		0x21:                               # 0x80054cd8
			_aimed(s, 0x2C)
			w8(s + 9, 5)
		0x27:                               # 0x8005431c: a spore drawn +0xe 0x80
			setup(s, 0x24, 0x400, 5)
			w16(s + 0xE, 0x80)
			w16(s + 0x10, 0x32)
			w8(s + 0xD, 1)
			w16(s + 0x44, 0x14)
			w32(s + 0x1C, s32(s + 0x1C) - 0xC8)
		0x56, 0x28:                         # 0x80053e44, 0x80053e6c: the fire ball's particle
			particle(s, 9, 0x1000, 5)
			w16(s + 0xE, 0x80)
			if kind == 0x56:
				w8(s + 0xB, 3)
			w16(s + 0x10, 0x32)
			w8(s + 0xD, 1)
		0x66:                               # 0x8005437c
			particle(s, 0xA, 0xC00, 5)
			w16(s + 0x10, 0x32)
			w8(s + 0xD, 1)                  # and its sound (0x31): _spawn_sound
		0x32:                               # 0x80054420: the velocity scattered
			particle(s, 0x42, 0x800, 5)
			w16(s + 0x10, 0x46)
			w8(s + 0xB, 3)
			w16(s + 0xE, 0)
			for o in [0x38, 0x3A, 0x3C]:
				w16(s + o, u16(s + o) - 0xA + ((20 * int(world.rand())) >> 15))
		0x34:                               # 0x80054260
			setup(s, 0x3D, 0xE10, 5)
			w16(s + 0x30, 0x1400)
			w16(s + 0x34, 0x1400)
			w16(s + 0x10, 0x46)
			w16(s + 0xE, 0x100)
		0x2A:                               # 0x80054968: Seath's bolt's, no sound
			setup(s, 0x2D, 0x1000, 5)
			w16(s + 0x34, 0x1400)
			w16(s + 0x10, 0x32)
			w8(s + 0x44, 0)
			w8(s + 0xD, 1)
			_face(s)
			w16(s + 0x2C, 0)
			w16(s + 0xE, 0x40)
		0x2C:                               # 0x80054714
			setup(s, 0x3F, 0x800, 5)
			w16(s + 0x10, 0x37)
			w8(s + 0xD, 1)
			w16(s + 0x44, 0)
			w16(s + 0xE, 0x40)              # and its sound (4): _spawn_sound
		0x2F:                               # 0x80053ef0
			setup(s, 0x40, 0x1000, 5)
			w16(s + 0x10, 0x32)
			w16(s + 0xE, 0)
			w8(s + 0xD, 1)
			_face(s)
			w16(s + 0x2C, 0)
			w16(s + 0x44, 0)
		0x30, 0x35:                         # 0x80053f54, 0x80054a30
			setup(s, 0x41, 0x100, 5)
			w16(s + 0x10, 0x32)
			_face(s)
			w16(s + 0x2C, 0)
			w16(s + 0xE, 0x140 if kind == 0x30 else 0x40)
		0x31:                               # 0x8005462c: the excellector's second's, at 0x1770
			setup(s, 0x39, 0x1770, 5)
			w16(s + 0x10, 0x30)
			w8(s + 0x44, 0)
			w8(s + 0xD, 0)
			w16(s + 0xE, 0xC0)
			_face(s)
			w16(s + 0x2C, 0)
		0x64:                               # 0x80053ecc: not drawn
			w8(s + 9, 5)
			w8(s + 8, 0)
			w8(s + 4, 0)
			w16(s + 0x44, 0)
			w16(s + 0x46, 0)
			w16(s + 0x10, 0xFA)
		0x2E:                               # 0x800549d0
			setup(s, 0x2D, 0x1000, 5)
			w16(s + 0x34, 0x2000)
			w16(s + 0x10, 0x50)
			w8(s + 0x44, 0)
			_face(s)
			w16(s + 0x2C, 0)
			w16(s + 0xE, 0x80)
		0x55:                               # 0x80055ac4: a fire ball a creature charges
			particle(s, 9, 0x400, 5)
			for o in [0x3C, 0x3A, 0x38]:
				w16(s + o, 0)
			w8(s + 7, 9)                    # held
			w16(s + 0x44, int(args[1]))     # the creature, actor_tick_driver's index
			w16(s + 0x46, int(args[2]))     # its vertex
			w16(s + 0xE, 0x40)
			w16(s + 0x48, int(args[3]))     # the creature's clock it is thrown at
		0x50, 0x51, 0x52, 0x53:             # 0x80055a64, 0x80055a5c (0x52): an arrow
			w8(s + 2, 6 if kind == 0x52 else 5)
			w16(s + 0xE, 0)
			w8(s + 8, 1)
			w8(s + 4, 0x80)
			w8(s + 0xC, 0xFF)
			w8(s + 3, u8(s + 2))
			put(s + 0x28, (args[1] as PackedByteArray).slice(0, 8))
			w16(s + 0x2C, 0)
			w16(s + 0x46, 0)                # the frames it has flown
		LIGHTNING, 0x7D, 0x81:              # 0x80055290, 0x80055258, 0x80055274
			particle(s, 0xA, 0x800 if kind == LIGHTNING else 0x1000, 5)
			w16(s + 0xE, 0x40 if kind == LIGHTNING else (0 if kind == 0x7D else 0xC0))
			w16(s + 0x10, 0x64)
			w16(s + 0x44, int(args[1]))     # the frames it flies level; its sound (0x2e): _spawn_sound
		0x72, 0x7E, 0x80:                   # 0x800552d0, a bolt
			particle(s, 0xB, 0x1000, 5)
			w16(s + 0xE, 0x40)
			w16(s + 0x10, 0xC)
			w16(s + 0x32, int(args[1]))     # as high as the lightning fell
		0x13, 0x29, 0x2D:                   # 0x80055328, 0x80055300, 0x80055314: a bolt's sphere
			w8(s + 2, 0x15)
			w8(s + 3, 0x15)
			w16(s + 0xE, 0x40 if kind == 0x13 else (0xC0 if kind == 0x29 else 0))
			_from_nothing(s, u16(s + 0xE))
			for o in [0x2C, 0x2A, 0x28]:
				w16(s + o, 0)
			w16(s + 0x44, _trunc(int(args[1]), 4))   # and its sound (0x26): _spawn_sound
		TRAIL:                              # 0x80055738
			particle(s, int(args[4]), int(args[1]), int(args[6]) | 4)
			w16(s + 0x44, int(args[2]))
			w16(s + 0x10, int(args[3]))
			w16(s + 0x46, int(args[5]))
			w16(s + 0xE, (int(args[7]) & 0xFFFF) << 6)
		_:
			w8(s, 0xFF)                     # an arm not here: no effect at all
			KFInfo.note("effect: kind 0x%x is not in the port" % kind)
			return s
	_spawn_sound(s, kind, args)
	return s


# effect_spawn's sound by kind, sub_800532d4's a1 in each arm (tools/effects.py
# SPAWN_SOUND, which the game's own effect_spawn makes for every kind)
const SPAWN_SOUND := {0x00: 0x31, 0x01: 0x31, 0x3E: 0x31, 0x66: 0x31, 0x04: 0x90, 0x05: 0x91,
	0x06: 0x32, 0x33: 0x32, 0x07: 0x23, 0x16: 0x23, 0x5A: 0x23, 0x09: 0x92,
	0x0C: 0x95, 0x0D: 0x2B, 0x38: 0x2B, 0x10: 0x97, 0x11: 0x98, 0x13: 0x26,
	0x29: 0x26, 0x2D: 0x26, 0x5E: 0x26, 0x15: 0x9A, 0x2C: 0x04, 0x37: 0x63,
	0x3A: 0x64, 0x40: 0x67, 0x46: 0x2D, 0x5F: 0x2D, 0x4B: 0x66, 0x78: 0x66,
	0x7A: 0x66, 0x4C: 0x36, 0x71: 0x2E, 0x7D: 0x2E, 0x81: 0x2E, 0x7B: 0x65,
	0x7C: 0x65}


# The sound where the effect is: sound_cue_far(sound, s + 0x18, -, 0x6d60,
# 0x7148, 0); effect_tick's own three calls of sound_cue_far hand the same.
# @orig game:0x800532d4 sub_800532d4  status:verified -- through tools/effects.py, every check of the machine against the game's own logging what it hands sound_cue_far; the self-test this to it
func effect_sound(s: int, sound: int) -> void:
	heard.append(["far", sound, s32(s + 0x18), s32(s + 0x1C), s32(s + 0x20)])
	KFSound.bearing = KFCollision.KEEP
	if is_inside_tree():
		_heard()
	if KFSound.bearing != KFCollision.KEEP:   # its bearing worked out, deeper in a volley than in a cast
		coll.ratio = KFSound.bearing
		if volleying:
			coll.arctan_leaves(-0x68)
		KFCollision.low[1] = KFCollision.UNSAID
		KFCollision.low[2] = KFCollision.low[2] if volleying else KFCollision.UNSAID


# effect_spawn's sound, its arm's last call but one (none writes the place
# after it): SPAWN_SOUND's, and four by what the arm is handed -- fire storm's
# only the third of a cast's (args[2] 2), haze's only the player's (+0 & 0x40)
# with args[1] 3, tornado's only the first (args[2] 0), Seath's sword's 0x62
# for the player's and 0x2c else; the healing three sound_play_2d(9, 0x78).
# @orig game:0x80054138 effect_spawn+0x4b4  status:verified -- fire storm's call, and every arm's own (0x80053eb8, 0x80054034, 0x80054b24, 0x80054298, 0x80054940 and the rest, sub_800532d4's 23 calls and sound_play_2d's 3), held to the game's own through tools/effects.py's checks
func _spawn_sound(s: int, kind: int, args: Array) -> void:
	if kind == 0x17 or kind == 0x19 or kind == 0x1E:
		heard.append(["2d", 9, 0x78])
		if is_inside_tree():
			_heard()
		return
	var word := func(i: int) -> int:
		return int(args[i]) if i < args.size() and typeof(args[i]) == TYPE_INT else 0
	var snd := -1
	if kind == FIRE_STORM:
		snd = 0x2D if s32v(word.call(2)) == 2 else -1
	elif kind == HAZE:
		snd = 0x94 if (u8(s) & 0x40) != 0 and s32v(word.call(1)) == 3 else -1
	elif kind == TORNADO:
		snd = 0x96 if word.call(2) == 0 else -1
	elif kind == SEATHS:
		snd = 0x62 if (u8(s) & 0x40) != 0 else 0x2C
	else:
		snd = int(SPAWN_SOUND.get(kind, -1))
	if snd >= 0:
		effect_sound(s, snd)


# What shudom's and walwind's arms share (0x80054e54, 0x80054804): model
# `model`, mode 5 (+9), the yaw of the angles args[1] points at -- the view's,
# its fourth halfword 0 -- level (+0x3a 0), a life of 0x96.
# @orig game:0x80054e54 effect_spawn+0x11d0  status:verified -- shudom's arm, walwind's (0x80054804) the same but the model and scale; through spell_hit_check
func _flat(s: int, model: int, scale: int) -> void:
	w8(s + 8, 1)
	w8(s + 9, 5)
	w8(s + 2, model)
	w8(s + 3, model)
	w8(s + 0xC, 0x34)
	w16(s + 0x12, 0x1000)
	w8(s + 4, 0)
	for o in [0x34, 0x32, 0x30]:
		w16(s + o, scale)
	w16(s + 0x2A, int(world.field("vy")))
	w16(s + 0x2E, 0)
	w16(s + 0x28, 0)
	w16(s + 0x2C, 0)
	w16(s + 0x3A, 0)
	w16(s + 0x10, 0x96)
	w16(s + 0x44, 0)


# Seath's sword's spell (0x80054940): after its sound (0x62 with +0 & 0x40,
# else 0x2c, not here) set up as model 0x2d, scale 0x1000 and +0x34 0x1400, a
# life of 0x32, and the angles off the velocity as _aimed has them.
# @orig game:0x80054940 effect_spawn+0xcbc  status:verified -- tools/effects.py spell_hit_check and fire_check, 126 of 126 and 168 of 168 runs of the game's own; the self-test this to it
func _spawn_seaths(s: int) -> void:
	setup(s, 0x2D, 0x1000, 5)
	var vx := s16(s + 0x38)
	var vz := s16(s + 0x3C)
	w16(s + 0x34, 0x1400)
	w16(s + 0x10, 0x32)
	w8(s + 0x44, 0)
	w8(s + 0xD, 1)
	var ln := coll.isqrt(s32v((vx >> 3) * (vx >> 3) + (vz >> 3) * (vz >> 3)) & 0xFFFFFFFF) << 3
	w16(s + 0x28, coll.ratan2(s16(s + 0x3A), ln))
	w16(s + 0x2C, 0)
	w16(s + 0x2A, coll.ratan2(s16(s + 0x3C), s16(s + 0x38)) - 0x400)
	w16(s + 0xE, 0x40)


# What 0x1f's and 0x22's arms share (0x80054cf4, 0x80054d68): +8 1, +4 0x80,
# +2 and +3 the model, a life of 0x46, the scale 0x1800, and the angles off the
# velocity -- the pitch ratan2(vy, vec_length_2d(vx, vz)), the yaw
# ratan2(vz, vx) less a quarter.
# @orig game:0x80054cf4 effect_spawn+0x1070  status:verified -- the arms of 0x1f and 0x22 through tools/effects.py, 189 of 189 runs of the game's own
func _aimed(s: int, model: int) -> void:
	var vx := s16(s + 0x38)
	var vz := s16(s + 0x3C)
	w8(s + 8, 1)
	w8(s + 4, 0x80)
	w8(s + 2, model)
	w8(s + 3, model)
	w16(s + 0x10, 0x46)
	for o in [0x34, 0x32, 0x30]:
		w16(s + o, 0x1800)
	var ln := coll.isqrt(s32v((vx >> 3) * (vx >> 3) + (vz >> 3) * (vz >> 3)) & 0xFFFFFFFF) << 3
	w16(s + 0x28, coll.ratan2(s16(s + 0x3A), ln))
	w16(s + 0x2C, 0)
	w16(s + 0x2A, coll.ratan2(s16(s + 0x3C), s16(s + 0x38)) - 0x400)


# What the three protecting spells' marks share: drawn by mode 0xe, in front
# of the eye, at (0xa0, y + 0x78, 0), scale 0x100, turned by `angle`.
# @orig game:0x80053c20 sub_80053c20  status:verified -- through the arms of 0x1a, 0x1b and 0x1c, tools/effects.py magic_check, 126 of 126 runs of the game's own
func orbit(s: int, model: int, angle: int, y: int) -> void:
	w8(s + 8, 0xE)
	w8(s + 4, 0x80)
	w8(s + 9, 5)
	w8(s + 0xC, 0x34)
	w16(s + 0x12, 0x1000)
	for o in [0x32, 0x34, 0x30]:
		w16(s + o, 0x100)
	w8(s + 2, model)
	w8(s + 3, model)
	w32(s + 0x18, 0xA0)
	w32(s + 0x1C, y + 0x78)
	w32(s + 0x20, 0)
	w16(s + 0x28, angle)
	w16(s + 0x2C, 0)
	w16(s + 0x2A, 0)


# @orig game:0x80053ba8 effect_setup  status:verified -- through the spore's arm, the same 189 runs
func setup(s: int, a: int, scale: int, b: int) -> void:
	w8(s + 8, 1)
	w8(s + 4, 0x80)
	w8(s + 0xC, 0x34)
	w8(s + 2, a)
	w8(s + 3, a)
	w8(s + 9, b)
	w16(s + 0x12, 0x1000)
	for o in [0x34, 0x32, 0x30]:
		w16(s + o, scale)


# @orig game:0x80053be4 sub_80053be4  status:verified -- through the puff's arm, the same 189 runs
func particle(s: int, a: int, scale: int, b: int) -> void:
	w8(s + 8, 5)
	w8(s + 4, 0x80)
	w8(s + 0xC, 0x33)
	w8(s + 2, a)
	w8(s + 3, a)
	w8(s + 9, b)
	w16(s + 0x12, 0x1000)
	for o in [0x34, 0x32, 0x30]:
		w16(s + o, scale)


# --- running them ---------------------------------------------------------

# effect_driver: each live slot in turn, its life counted down, freed at -1,
# else its kind's arm.
# @orig game:0x8005bc50 effect_driver  status:verified -- 4702 of 4702 frames, all 128 slots, of the game's own (tools/effects.py), which the self-test holds this to
func driver() -> void:
	for k in COUNT:
		var s := k * STRIDE
		if m[s] == 0xFF:
			continue
		current = s
		var life := (u16(s + 0x10) - 1) & 0xFFFF
		w16(s + 0x10, life)
		if life == 0xFFFF:
			m[s] = 0xFF
		else:
			tick(s)


# effect_tick's switch on the kind (0x80056908), with the arms the port has.
# @orig game:0x800568bc effect_tick  status:verified 189/189 -- the switch and every arm: the 95 kinds', the 34 that do nothing, and kind 8's (_tick_08), which no slot reaches -- and their sounds; tools/effects.py's, which the game's own effect_driver holds over every check of the machine, every slot, frame and sound; the stack words one arm leaves the next are only the effects' own here (effect_tick+0x32ec)
func tick(s: int) -> void:
	match u8(s + 1):
		0x1F:
			_tick_bob(s)
		0x22:
			_tick_dart(s)
		0x23, 0x24:
			_tick_bolt(s)
		0x26, 0x27:
			_tick_spore(s)
		TRAIL:
			_tick_puff(s)
		FIRE_BALL, ANORIUM, 0x28:
			_tick_fire(s)
		CAPRICORN:
			_tick_capricorn(s)
		SEATHS:
			_tick_seaths(s)
		MORGULINE:
			_tick_morguline(s)
		VACULACIA:
			_tick_vaculacia(s)
		SPLASH:
			_tick_splash(s)
		STONE, 0x33:
			_tick_stone(s)
		0x20, 0x25:
			_tick_bolt20(s)
		0x21:
			_tick_bolt21(s)
		0x56:
			_tick_fire56(s)
		0x66, 0x32:
			_tick_shot66(s)
		0x34:
			_tick_shot34(s)
		0x2A:
			_tick_shot2a(s)
		0x2C:
			_tick_shot2c(s)
		0x2F:
			_tick_shot2f(s)
		0x30, 0x35:
			_tick_shot30(s)
		0x64:
			_tick_thrower64(s)
		0x2E:
			_tick_shot2e(s)
		0x50, 0x51, 0x53:
			_tick_arrow(s)
		0x52:
			_tick_arrow52(s)
		0x55:
			_tick_charge(s)
		WIND_CUTTER, RYU_GA:
			_tick_wind(s)
		HAZE:
			_tick_haze(s)
		SHUDOM:
			_tick_shudom(s)
		WALWIND:
			_tick_walwind(s)
		RING:
			_tick_ring(s)
		WAVE:
			_tick_wave(s)
		EARTH_WAVE, 0x16:
			_tick_earth_wave(s)
		BORTECTH:
			_tick_bortecth(s)
		HOLD:
			_tick_hold(s)
		METEOR:
			_tick_meteor(s)
		TORNADO:
			_tick_tornado(s)
		FIRE_WALL:
			_tick_fire_wall(s)
		FIRE_STORM:
			_tick_fire_storm(s)
		FLAME:
			_tick_flame(s)
		ORLADIN:
			_tick_orladin(s)
		BURST:
			_tick_burst(s)
		RAY:
			_tick_ray(s)
		BLAST:
			_tick_blast(s)
		0x1A:
			_mark(s, "b56a", 0x40)
		0x1B:
			_mark(s, "b56c", -0x100)
		0x1C:
			_mark(s, "b56e", -0x40)
		0x17:
			_tick_earth_heal(s)
		0x19:
			_tick_antidote(s)
		0x1E:
			_tick_blessings(s)
		EXCEL1, EXCEL2, 0x31:
			_tick_excellector(s)
		FALLER:
			_tick_faller(s)
		FANG:
			_tick_fang(s)
		FLASH, 0x14, 0x12:
			_tick_flash(s)
		MOON:
			_tick_moon(s)
		SPARK:
			_tick_spark(s)
		MARK:
			_tick_mark(s)
		MARK2:
			_tick_mark2(s)
		PILLAR, PILLAR2:
			_tick_pillar(s)
		MOON_BURST:
			_tick_moon_burst(s)
		SPHERE2, SPHERE:
			_tick_sphere(s)
		SLAYER2:
			_tick_slayer2(s)
		SLAYER:
			_tick_slayer(s)
		LIGHTNING, 0x7D, 0x81:
			_tick_lightning(s)
		0x72, 0x7E, 0x80:
			_tick_bolt_of(s)
		0x13, 0x29, 0x2D:
			_tick_bolt_sphere(s)
		FREEZE, THEDEK:
			_tick_freeze(s)
		SEGMENT, SEGMENT2:
			_tick_segment(s)
		BLADE:
			_tick_blade(s)
		0x08:
			_tick_08(s)


# Kind 8 (0x8005b8c8), whose spawning arm is the empty one, so no slot holds
# it long enough to tick: its sound 0x23 and a sphere growing 0x50 a frame to
# 0x1e0, striking between four times its sizes, 0xc00, 0x8000.
# @orig game:0x8005b8c8 effect_tick+0x500c  status:transcribed -- tools/effects.py _tick_08; no slot can hold kind 8, so no run reaches it
func _tick_08(s: int) -> void:
	effect_sound(s, 0x23)
	grow(0x4000, 0x1E0, 0x50, 0xC00, 0x8000)


# The fire ball (0x80056910): in flight (+7 0) effect_move at radius 0xb4 and
# the height's top bit, turning 0x12c a frame; a hit splashes on water within
# 0x1f4 under its surface, steps it back, half its velocity when
# game_isqrt((x - the player's x) ^ 2), the compiler's xor, is under 0x400,
# all of it otherwise, and hands what it hit to actor_attack_player from 8
# velocities back with 0x1388 and the caster's strength; then it grows by
# 0x800 two frames, +4 0x80 + the phase, and is gone at phase 3.
# @orig game:0x80056910 effect_tick+0x54  status:verified -- tools/effects.py fire_world_check, 210 of 210 runs of the game's own with its own collide_query, 34 hits on a creature and the splash among them; fire_check with the world stood in for; the self-test this to it
func _tick_fire(s: int) -> void:
	var ph := u8(s + 7)
	if ph == 0:
		var hit := move(0xB4, 0x80000000, -0x12C)
		if hit == 0:
			return
		_splash(s + 0x18, 3, 0x190, 0x2000, 0x2000, 0x400)
		var dx := (s32(s + 0x18) - int(world.field("px"))) & 0xFFFFFFFF
		if coll.isqrt(dx ^ 2) < 0x400:
			_half_back(s)
		else:
			undo(s)
		_attack(s, hit)
		w8(s + 7, 1)
	elif ph >= 3:
		w8(s, 0xFF)
		return
	w8(s + 4, (ph - 0x80) & 0xFF)
	var sc := (u16(s + 0x30) + 0x800) & 0xFFFF
	for o in [0x30, 0x32, 0x34]:
		w16(s + o, sc)
	w8(s + 7, u8(s + 7) + 1)


# effect_half_back (0x80056840), the fire ball's step back on a hit near the player: its place
# (+0x18, +0x1c, +0x20) less half its velocity (+0x38, +0x3a, +0x3c, signed
# halfwords, halved toward zero) -- on the effect effect_tick is running
# (0x801ba6f0).
# @orig game:0x80056840 effect_half_back  status:verified 300/300 -- tools/routines.py half_back_cases, the game's own over strewn places and velocities; and inside _tick_fire, fire_world_check; the self-test this to it
func _half_back(s: int) -> void:
	for i in 3:
		var h := s16(s + 0x38 + 2 * i)
		w32(s + 0x18 + 4 * i, s32(s + 0x18 + 4 * i) - (-((-h) >> 1) if h < 0 else h >> 1))


# Stone (0x800569e4): flying (+0x44 0) it spins its pitch 0xc8 a frame; its
# first hit strikes, steps it back and drops it from -0x64, falling by 0xd a
# frame (+0x44 1); the next hit strikes again and it lies (+0x44 2), +9 5,
# +0xc 0x32, fading +0x12 by 0x100 a frame from 0x400 to 0x1000. A splash a
# frame while it is in the water.
# @orig game:0x800569e4 effect_tick+0x128  status:verified -- tools/effects.py spell_hit_check, 63 of 63 runs of the game's own end to end, all 200 creatures; the self-test this to it
func _tick_stone(s: int) -> void:
	var b44 := u8(s + 0x44)
	if b44 == 2:
		var v := (u16(s + 0x12) + 0x100) & 0xFFFF
		w16(s + 0x12, v)
		if s16v(v) >= 0x1000:
			w8(s, 0xFF)
		return
	if b44 == 1:
		w16(s + 0x3A, u16(s + 0x3A) + 0xD)
	w16(s + 0x28, u16(s + 0x28) + 0xC8)
	var hit := move(0x1F4, 0x1F4, 0xFA)
	if hit != 0:
		_attack(s, hit)
		if u8(s + 0x44) == 1:
			w8(s + 0x44, 2)
			w8(s + 9, 5)
			w8(s + 0xC, 0x32)
			w16(s + 0x12, 0x400)
			return
		undo(s)
		w8(s + 0x44, 1)
		w16(s + 0x3C, 0)
		w16(s + 0x38, 0)
		w16(s + 0x3A, -0x64)
	_splash_one(s + 0x18, 0x4000, 0x4000, 0x1F4)


# Wind cutter (0x800574b4): flat, its yaw the view's turning 0x2bc a frame;
# each thing it passes it strikes once (+0x44 the latch, cleared on a clear
# frame), and the tiles (any of the low four bits) end it.
# @orig game:0x800574b4 effect_tick+0xbf8  status:verified -- tools/effects.py spell_hit_check, 63 of 63 runs of the game's own end to end; the self-test this to it
func _tick_wind(s: int) -> void:
	var hit := move(0xB4, 0x80000000, 0)
	if hit != 0:
		if hit & 0xF:
			w8(s, 0xFF)
		if u8(s + 0x44) == 0:
			w8(s + 0x44, 1)
			_attack(s, hit)
	else:
		w8(s + 0x44, 0)
	_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)
	w16(s + 0x2A, u16(s + 0x2A) + 0x2BC)


# Capricorn's spell (0x80057f78): +0xe flips 0x40 every frame; effect_move at
# radius 0xb4, no height, turning 0x258 a frame; what it meets it strikes and
# is gone (freed first when the tiles stopped it).
# @orig game:0x80057f78 effect_tick+0x16bc  status:verified -- tools/effects.py spell_hit_check, 126 of 126 runs of the game's own end to end; the self-test this to it
func _tick_capricorn(s: int) -> void:
	w16(s + 0xE, (u16(s + 0xE) + 0x40) & 0x40)
	var hit := move(0xB4, 0, -0x258)
	if hit == 0:
		return
	if hit & 0xF:
		w8(s, 0xFF)
	_attack(s, hit)
	w8(s, 0xFF)


# Seath's sword's spell (0x80058a00): effect_move at radius 0x64, height 0xc8;
# in flight a splash on water just under it, and what it meets it strikes and
# is gone.
# @orig game:0x80058a00 effect_tick+0x2144  status:verified -- tools/effects.py spell_hit_check and fire_check (the splash, the world stood in for), 126 of 126 and 168 of 168 runs of the game's own; the self-test this to it
func _tick_seaths(s: int) -> void:
	var hit := move(0x64, 0xC8, 0)
	if hit == 0:
		_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)
		return
	_attack(s, hit)
	w8(s, 0xFF)


# Morguline axe's spell (0x8005758c): turning 0xc8 a frame on two axes,
# falling 5 a frame faster, a still puff at its point (0xc00, -0x100, 8,
# 0x1c, 0, 1, 2), then effect_move at radius 0xb4, the height's top bit: what
# it meets it strikes and is gone.
# @orig game:0x8005758c effect_tick+0xcd0  status:verified -- tools/effects.py spell_hit_check, 126 of 126 runs of the game's own end to end (none reached a creature); the self-test this to it
func _tick_morguline(s: int) -> void:
	w16(s + 0x2A, u16(s + 0x2A) + 0xC8)
	w16(s + 0x3A, u16(s + 0x3A) + 5)
	w16(s + 0x28, u16(s + 0x28) + 0xC8)
	var v := PackedByteArray()
	v.resize(8)
	spawn(10, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [v, 0xC00, -0x100, 8, 0x1C, 0, 1, 2], true)
	var hit := move(0xB4, 0x80000000, 0)
	if hit != 0:
		w8(s, 0xFF)
		_attack(s, hit)


# Vaculacia sword's spell (0x8005763c): effect_move at radius 0xb4, the
# height's top bit, turning 0x1f4 a frame; what it meets it strikes and is
# gone in sixteen puffs flung from its point, each axis rand() * 500 >> 15
# less 0xfa (0x1400, -0x18, 0xa, 0x26, 0, 1, 2).
# @orig game:0x8005763c effect_tick+0xd80  status:verified -- tools/effects.py spell_hit_check, 126 of 126 runs of the game's own end to end; the self-test this to it
func _tick_vaculacia(s: int) -> void:
	var hit := move(0xB4, 0x80000000, -0x1F4)
	if hit == 0:
		return
	w8(s, 0xFF)
	_attack(s, hit)
	for k in 16:
		var v := PackedByteArray()
		v.resize(8)
		for i in 3:
			v.encode_s16(2 * i, ((500 * int(world.rand())) >> 15) - 0xFA)
		spawn(10, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [v, 0x1400, -0x18, 0xA, 0x26, 0, 1, 2], true)


# --- the weapons' other spells ----------------------------------------------

# The view's angles as an arm copies them (view_angles, 8 bytes): the pitch,
# the yaw, the roll; the fourth halfword 0.
# @port helper -- view_angles from the world's fields
func _view() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(8)
	b.encode_s16(0, int(world.field("vp")))
	b.encode_s16(2, int(world.field("vy")))
	b.encode_s16(4, int(world.field("vr")))
	return b


# +0x28 the pitch and +0x2a the yaw of the velocity, the yaw a quarter back --
# ratan2(vy, vec_length_2d(vx, vz)), ratan2(vz, vx) - 0x400.
# @port helper -- the aim along the velocity, as _aimed and _spawn_seaths have it, for the arms below
func _face(s: int) -> void:
	var vx := s16(s + 0x38)
	var vz := s16(s + 0x3C)
	var ln := coll.isqrt(s32v((vx >> 3) * (vx >> 3) + (vz >> 3) * (vz >> 3)) & 0xFFFFFFFF) << 3
	w16(s + 0x28, coll.ratan2(s16(s + 0x3A), ln))
	w16(s + 0x2A, coll.ratan2(vz, vx) - 0x400)


# What the arms of 0x48 and 0x44/0x45 share (0x800554d0, 0x80055618): model
# 0x15 from nothing, mode 0x34; +0xe `e`.
# @orig game:0x800554d0 effect_spawn+0x184c  status:verified -- 0x48's arm; 0x44's and 0x45's (0x80055618) the same but +0xe 0xc0 and +0x44 a halfword; tools/effects.py spell_hit_check, the moonlight swords' and dark slayer's against the game's own; the self-test this to it
func _from_nothing(s: int, e: int) -> void:
	w8(s + 8, 1)
	w8(s + 4, 0x80)
	w8(s + 9, 5)
	w8(s + 2, 0x15)
	w8(s + 3, 0x15)
	w8(s + 0xC, 0x34)
	w16(s + 0x12, 0x1000)
	for o in [0x34, 0x32, 0x30]:
		w16(s + o, 0)
	w16(s + 0xE, e)


# Flash's arm (0x80055424; 0x12's at 0x80055414): model 0x23, mode 0x39, the
# angles args[1] points at; the homing's four numbers out of args[2..5] -- the
# most, the pull, the turn, the pull up close -- and the life out of args[6].
# 0x12 has three frames' grace and +0xe 0x140.
# @orig game:0x80055414 effect_spawn+0x1790  status:verified -- 0x12's head, then the arm of 0x14 and 0x47 (0x80055424); tools/effects.py spell_hit_check, flash's and triple fang's second against the game's own; the self-test this to it
func _spawn_flash(s: int, kind: int, args: Array) -> void:
	if kind == 0x12:
		w8(s + 0xB, 3)
		w16(s + 0xE, 0x140)
	else:
		w16(s + 0xE, 0x100)
	w8(s + 8, 1)
	w8(s + 9, 5)
	w8(s + 4, 0x80)
	w8(s + 2, 0x23)
	w8(s + 3, 0x23)
	w8(s + 0xC, 0x39)
	w16(s + 0x12, 0x1000)
	put(s + 0x28, (args[1] as PackedByteArray).slice(0, 8))
	for o in [0x34, 0x32, 0x30]:
		w16(s + o, 0x1000)
	var at := [0x44, 0x46, 0x48, 0x4A, 0x10]
	for i in 5:
		w16(s + int(at[i]), int(args[2 + i]) if args.size() > 2 + i else 0)


# Both of the excellector's spells (0x80057aa8, and 0x31): effect_move at
# radius 0xb4, the height's top bit; the tiles end it. Each thing it meets it
# strikes once (+0x44 the latch, cleared on a clear frame), in seven puffs
# flung from its point, each axis rand() * 240 >> 15 less 0x78 (0x1400, 0, 7,
# 0xc, 0, 1, 1). A splash a frame on water just under it.
# @orig game:0x80057aa8 effect_tick+0x11ec  status:verified -- tools/effects.py spell_hit_check, the excellector's two against the game's own end to end; the self-test this to it
func _tick_excellector(s: int) -> void:
	var hit := move(0xB4, 0x80000000, 0)
	if hit == 0:
		w8(s + 0x44, 0)
	else:
		if hit & 0xF:
			w8(s, 0xFF)
		if u8(s + 0x44) == 0:
			w8(s + 0x44, 1)
			_attack(s, hit)
			for _k in 7:
				for i in 3:
					tick_frame.encode_s16(0xA0 + 2 * i, ((240 * int(world.rand())) >> 15) - 0x78)
				spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0xA0, 0xA8),
					0x1400, 0, 7, 0xC, 0, 1, 1], true)
	_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)


# 0x3c, no weapon's (0x80057ba8): falling 5 a frame faster until effect_move
# (0xb4, the height's top bit) meets something; then spreading 0x100 a frame
# across, gone past 0x1000. It strikes nothing.
# @orig game:0x80057ba8 effect_tick+0x12ec  status:verified -- tools/effects.py spell_hit_check against the game's own end to end; the self-test this to it
func _tick_faller(s: int) -> void:
	var n := s16(s + 0x44)
	if n == 0:
		if move(0xB4, 0x80000000, 0) != 0:
			w16(s + 0x44, u16(s + 0x44) + 1)
		w16(s + 0x3A, u16(s + 0x3A) + 5)
	elif n == 1:
		w16(s + 0x30, u16(s + 0x30) + 0x100)
		w16(s + 0x34, u16(s + 0x34) + 0x100)
		if s16(s + 0x30) >= 0x1001:
			w8(s, 0xFF)


# Triple fang's first (0x8005773c): rolling 0x190 a frame, aimed along its
# velocity. At a life of 0x2d -- fifteen frames out -- the cast's (+0x46 0)
# splits: two more (+0x46 1) at its point, the velocity turned an eighth either
# way. Then effect_move (0xb4, the height's top bit): what it meets it strikes,
# and it becomes a burst (0x58, 0x28 frames from nothing) with another beside
# it (+0 3, 0x80 across, the player struck too); else a puff behind it.
# @orig game:0x8005773c effect_tick+0xe80  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, the splits and the bursts among it; the self-test this to it
func _tick_fang(s: int) -> void:
	w16(s + 0x2C, u16(s + 0x2C) + 0x190)
	_face(s)
	if s16(s + 0x10) == 0x2D and s16(s + 0x46) == 0:
		var vx := s16(s + 0x38)
		var vy := s16(s + 0x3A)
		var vz := s16(s + 0x3C)
		for xz in [[(vx - vz + vx) >> 1, (vx + vz + vz) >> 1], [(vz + vx + vx) >> 1, (vz - vx + vz) >> 1]]:
			tick_frame.encode_s16(0xD8, s16v(int(xz[0])))
			tick_frame.encode_s16(0xDA, vy)
			tick_frame.encode_s16(0xDC, s16v(int(xz[1])))
			spawn(0xA, 0x43, FANG, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0xD8, 0xE0), 1], true)
	var hit := move(0xB4, 0x80000000, 0)
	if hit != 0:
		_attack(s, hit)
		w8(s + 1, BURST)
		w8(s + 8, 1)
		w8(s + 9, 5)
		w8(s + 2, 0x15)
		w8(s + 3, 0x15)
		w8(s + 0xC, 0x34)
		w16(s + 0x12, 0x1000)
		w16(s + 0x10, 0x28)
		w8(s + 4, 0)
		for o in [0x30, 0x32, 0x34, 0x28, 0x2A, 0x2C]:
			w16(s + o, 0)
		w16(s + 0xE, 0x40)
		effect_sound(s, 0x28)               # 0x800578d4
		spawn(0xA, 3, BURST, m.slice(s + 0x18, s + 0x28), [null, 0x80, 1], true)
		return
	for i in 3:
		tick_frame.encode_s16(0xD8 + 2 * i, ((20 * int(world.rand())) >> 15) - 0xA)
	spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0xD8, 0xE0), 0x1000,
		-0x280, 5, 0xC, 0, 1, 0], true)


# Flash, triple fang's second and 0x12 (0x80059ba8), by +7. Under 0x64 it
# homes (seek), counting up -- in flight a splash on water under it, rolling
# 0x80 a frame and a still puff behind it. Meeting something, or at 0x64,
# another of its kind where it is -- +0 | 3, handed its angles and the stack's
# last five words for the rest, +7 0x65, so it would burst two frames on --
# and it bursts: model 0x15, +7 0x6e, +0 | 3 (the player struck too), growing
# from nothing 0x46 a frame. The second one's life is the stack's word at
# sp+0x28: 1 when another's puff came before it in the pass, and it is freed
# before it bursts; what the frame's walking left there when none did (`low`,
# collision.gd), and then it bursts beside the first. Until 2026-12-26 it
# never did here.
# @orig game:0x80059ba8 effect_tick+0x32ec  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, flash and triple fang's second; the second one's life through tools/worldframe.py, 2640 of 2640 frames of the game's own with 17 second ones made in them, 3 of which burst, every slot after each; its +0x44 to +0x4b, the stack's, which nothing reads once it is out, are not the game's; the sounds held with it
func _tick_flash(s: int) -> void:
	var kind := u8(s + 1)
	var ph := u8(s + 7)
	if ph == 0x65:
		w8(s + 7, 0x66)
		return
	if ph == 0x6E:
		_flash_grow(s, kind)
		return
	if ph != 0x66:
		if ph != 0x64:
			if ph == 0:
				out_words([0x7148, 0])      # its sound's (0x2c) two words
				effect_sound(s, 0x2C)       # 0x80059c24
			w8(s + 7, ph + 1)
			var r := seek(s16(s + 0x44), s16(s + 0x46), s16(s + 0x48), 0xA0, 0, 0x1770,
				s16(s + 0x4A), 0x800)
			if r != -1:
				_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)
				w16(s + 0x2C, u16(s + 0x2C) + 0x80)
				for i in 3:
					tick_frame.encode_s16(0x170 + 2 * i, 0)
				spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0x170, 0x178),
					0xE10, -0x80, 3, 0x25, 0, 1, 0 if kind == 0x12 else 1], true)
				return
		var args := [null, m.slice(s + 0x28, s + 0x30)]
		for i in 5:
			args.append(tick_frame.decode_u32(0x18 + 4 * i))
		var c := spawn(0xA, u8(s) | 3, kind, m.slice(s + 0x18, s + 0x28), args, true)
		if c >= 0:
			w8(c + 7, 0x65)                 # the game's writes address 7 when no slot was free
	w8(s + 3, 0x15)
	w8(s + 7, 0x6E)
	for o in [0x34, 0x32, 0x30]:
		w16(s + o, 0)
	w16(s + 0xE, 0x40)
	w8(s, u8(s) | 3)
	effect_sound(s, 0x28)                   # 0x80059cd4
	_flash_grow(s, kind)


# Flash's burst (0x80059be0): 0x12 drawn plain (+0xe 0); effect_grow(0x2000,
# 0x31f, 0x46, 0xc00, 0x8000), then the mark's tail, a turn of 0x40.
# @orig game:0x80059be0 effect_tick+0x3324  status:verified -- through flash, the same runs
func _flash_grow(s: int, kind: int) -> void:
	if kind == 0x12:
		w16(s + 0xE, 0)
	out_words([0x8000])
	grow(0x2000, 0x31F, 0x46, 0xC00, 0x8000)
	w16(s + 0x2A, u16(s + 0x2A) + 0x40)


# effect_seek: a player's effect (+0 & 0x40) turns its angles towards the
# creature sub_8004d3c4 finds along them (0x5dc0, the cones, no noise) -- its
# middle -- by `turn` each (angle_approach), and is steered along them
# (effect_steer: `accel`, `near_accel` once the creature is within `near`; at
# most `most`). Any other effect asks sub_8002b80c (player_near) for the
# player within 0x5dc0 of it, along the ground, at any bearing -- the cone it
# hands is 0x1000, not `cone`, which is the creature's search alone -- and
# turns towards the player's eye (0x640 up). -1 when the move met something.
# @orig game:0x80055db0 effect_seek  status:verified -- both halves end to end against the game's own (tools/effects.py): the player's effects' through flash and the second moonlight sword's (spell_hit_check), the others' through a creature's flash, volley arms 0x12 and 0x14, 63 of 63 runs each (foe-0x12, foe-0x14), the player found 1314 and 1191 times; the self-test this to it
func seek(most: int, accel: int, turn: int, radius: int, height: int, near: int,
		near_accel: int, cone: int) -> int:
	var s := current
	out_words([height, near, near_accel, cone])
	var p := [s32(s + 0x18), s32(s + 0x1C), s32(s + 0x20)]
	var dist := -1
	var target: Array = []
	if u8(s) & 0x40:
		var r: Array = world.sight(p, s16(s + 0x2A), s16(s + 0x28), SEEK_REACH, cone, cone, 0)
		dist = int(r[1])
		if int(r[0]) != -1:
			target = world.actor_mid(int(r[0]))
	else:
		# the player's place as the world gives it: player.gd's, or a run's
		var at := Vector3i(int(world.field("px")), int(world.field("py")), int(world.field("pz")))
		dist = player_near(coll, at, p, s16(s + 0x2A), SEEK_REACH, SEEK_CONE)
		if dist != -1:
			target = [at.x, s32v(at.y - EYE_UP), at.z]
	if not target.is_empty():
		var ang := coll.vec_to_angles(s32v(int(target[0]) - int(p[0])), s32v(int(target[1]) - int(p[1])),
			s32v(int(target[2]) - int(p[2])))
		turn = s16v(turn)
		w16(s + 0x28, KFCreatureAI.angle_approach(s16(s + 0x28), s16v(int(ang[0])), turn))
		w16(s + 0x2A, KFCreatureAI.angle_approach(s16(s + 0x2A), s16v(int(ang[1])), turn))
	var d := coll.direction_from_angles(s16(s + 0x28), s16(s + 0x2A))
	if dist >= 0 and not near < dist:
		accel = near_accel
	return steer(accel, most, radius, height, [s16v(d[0]), s16v(d[1]), s16v(d[2])])


# sub_8002b80c: the player `at` within `radius` of point `p` along the
# ground -- in_range from the player with the height 0xffff, not asked, the
# player's own 0x6a4 and mode 0 (sub_8002b8d8) -- and seen from `p` within
# `cone` of `yaw`, either side; the distance, or -1. effect_seek asks it with
# 0x5dc0 and 0x1000, so for it any bearing will do.
# @orig game:0x8002b80c sub_8002b80c  status:verified -- 420 of 420 against the game's own (tools/against.py), sub_8002b8d8 and in_range among it
static func player_near(c: KFCollision, at: Vector3i, p: Array, yaw: int, radius: int,
		cone: int) -> int:
	var d: int = c.in_range(at.x, at.y, at.z, int(p[0]), 0xFFFF, int(p[2]), radius, BODY, 0)
	if d == -1:
		return -1
	var diff := (c.vec_angle(at.x - int(p[0]), at.z - int(p[2])) - yaw) & 0xFFF
	if diff >= 0x801:
		diff = 0x1000 - diff
	return -1 if cone < diff else d


# The second moonlight sword's second (0x80056c7c): aimed along its velocity,
# rolling 0xc8 a frame; effect_move at 0xb4, no height. Meeting something: a
# creature or an object (no tile bit) struck; gone in three bursts (0x58, +0
# 3, 0, 0x40 and 0x80 across). Every frame a splash on water under it, and on
# every third of its life a spark (3) where it is.
# @orig game:0x80056c7c effect_tick+0x3c0  status:verified -- tools/effects.py spell_hit_check against the game's own end to end; the self-test this to it
func _tick_moon(s: int) -> void:
	_face(s)
	w16(s + 0x2C, u16(s + 0x2C) + 0xC8)
	var hit := move(0xB4, 0, 0)
	if hit != 0:
		if hit & 0xF == 0:
			_attack(s, hit)
		w8(s, 0xFF)
		effect_sound(s, 0x27)               # 0x80056cf4, then the bursts
		for size in [0, 0x40, 0x80]:
			spawn(0xA, 3, BURST, m.slice(s + 0x18, s + 0x28), [null, size, 2], true)
	_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)
	for i in 3:
		tick_frame.encode_s16(0x68 + 2 * i, 0)
	var life := s16(s + 0x10)
	if (life - 3 * (life / 3)) & 0xFFFF == 0:
		spawn(0xA, 0, SPARK, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0x68, 0x70)], true)


# A spark (0x8005699c): 0x4b0 taller a frame, flickering -- +4 0x80 or 0x81
# and +0xe 0 or 0x40 by its life's last bit (the remainder's sign kept).
# @orig game:0x8005699c effect_tick+0xe0  status:verified -- through the second moonlight sword's second, tools/effects.py spell_hit_check
func _tick_spark(s: int) -> void:
	w16(s + 0x32, u16(s + 0x32) + 0x4B0)
	var life := s16(s + 0x10)
	w8(s + 4, (u8(s + 0x10) & 1) - 0x80)
	w16(s + 0xE, (life - 2 * (life / 2)) << 6)


# A moonlight sword's end: three bursts (0x48) where it is, +0 | 3, a frame
# apart; gone.
# @orig game:0x800585a8 effect_tick+0x1cec  status:verified -- the first sword's, the second's (0x80058500) the same after the move taken back; through spell_hit_check
func _moon_burst(s: int) -> void:
	for i in 3:
		spawn(0xA, u8(s) | 3, MOON_BURST, m.slice(s + 0x18, s + 0x28), [null, i], true)
	effect_sound(s, 0x27)                   # 0x8005856c, 0x80058614: after the bursts
	w8(s, 0xFF)


# The first moonlight sword's mark (0x8005857c): effect_move at 0xb4, 0x168
# high; meeting something, or with a frame left, three bursts; else a splash
# on water under it.
# @orig game:0x8005857c effect_tick+0x1cc0  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, its pillars among it; the self-test this to it
func _tick_mark(s: int) -> void:
	if move(0xB4, 0x168, 0) != 0 or s16(s + 0x10) < 2:
		_moon_burst(s)
		return
	_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)


# The second moonlight sword's mark (0x800584a4): homing (seek: 0x258 at most,
# pulled 0x28 -- 0x104 within 0x1000 -- turning 0x24, radius 0xb4, 0x168 high,
# cones 0x800); meeting something, or with a frame left, the move taken back
# and three bursts; else a splash on water under it.
# @orig game:0x800584a4 effect_tick+0x1be8  status:verified -- tools/effects.py spell_hit_check against the game's own end to end; the self-test this to it
func _tick_mark2(s: int) -> void:
	var r := seek(0x258, 0x28, 0x24, 0xB4, 0x168, 0x1000, 0x104, 0x800)
	if r == -1 or s16(s + 0x10) < 2:
		undo(s)
		_moon_burst(s)
		return
	_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)


# A mark's pillar (0x80058624, 0x5c and 0x5d): following on the ground under
# its mark, across by its velocity. While the mark lives (+0x44 0) it strikes
# what stands in it (no tiles: radius 0xa, its height), stands on the floor
# under the mark's height (collide_surface) and is half as high as the room
# there, 0x4000 at most; once the mark is gone (+0x44 1) it shrinks from that
# height to nothing in eight frames (fixed_madd, 0x200 a frame), then goes.
# @orig game:0x80058624 effect_tick+0x1d68  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, both phases; the self-test this to it
func _tick_pillar(s: int) -> void:
	w32(s + 0x18, s32(s + 0x18) + s16(s + 0x38))
	w32(s + 0x20, s32(s + 0x20) + s16(s + 0x3C))
	var k := u8(s + 0x45)
	var parent := STRIDE * (k - 0x100 if k >= 0x80 else k)
	var ph := u8(s + 0x44)
	if ph == 0:
		var x := s32(s + 0x18)
		var z := s32(s + 0x20)
		out_words([s16(s + 0x32), 0x30])
		var mask: int = world.collide_query(x, s32(s + 0x1C), z, 0xA, s16(s + 0x32), 0x30)
		_attack(s, mask)
		out_words([0])
		var sc: Array = world.surface_ceiling(x, s32(parent + 0x1C) if parent >= 0 else 0, z, 0, 0)
		w32(s + 0x1C, int(sc[0]))
		var d := s32v(int(sc[0]) - int(sc[1]))
		w16(s + 0x32, 0x4000 if 0x7FFF < d else d >> 1)
		if parent < 0 or u8(parent) == 0xFF:
			w8(s + 0x44, 1)
			w16(s + 0x46, 0)
			w16(s + 0x36, u16(s + 0x32))
	elif ph == 1:
		w16(s + 0x32, KFCreatureAI.lerp_fixed(s16(s + 0x36), 0, s16(s + 0x46)))
		w16(s + 0x46, u16(s + 0x46) + 0x200)
		if s16(s + 0x46) >= 0x1000:
			w8(s, 0xFF)


# A mark's burst (0x80058464): waiting +0x44 frames, then growing 0x46 a frame
# to 0x1f8, striking a shell 3.5 times it (effect_grow 0x3800, 0x800, 0x8000).
# @orig game:0x80058464 effect_tick+0x1ba8  status:verified -- through the moonlight swords, tools/effects.py spell_hit_check
func _tick_moon_burst(s: int) -> void:
	var n := u8(s + 0x44)
	if n != 0:
		w8(s + 0x44, n - 1)
		return
	out_words([0x8000])
	grow(0x3800, 0x1F8, 0x46, 0x800, 0x8000)


# Dark slayer's spheres (0x8005876c, 0x44 and 0x45): growing 0x46 a frame to
# +0x44, striking a shell four times it (effect_grow 0x4000, 0x800, 0x8000).
# @orig game:0x8005876c effect_tick+0x1eb0  status:verified -- through dark slayer's two, tools/effects.py spell_hit_check
func _tick_sphere(s: int) -> void:
	out_words([0x8000])
	grow(0x4000, s16(s + 0x44), 0x46, 0x800, 0x8000)


# Dark slayer's second (0x80058898): turning 0x190 a frame, on by its velocity
# through anything. A column 0x2710 high about its point, 0x1388 under it: the
# first creature standing in it (actor_spot_taken, 0x64) gets a sphere (0x44,
# growing to 0x4ec) where it stands; with none, the player alone in it
# (collide_query 0xb0 answering 0x80) gets one at the feet. Every frame it
# does. A splash on water within 0x2710 under the column's foot.
# @orig game:0x80058898 effect_tick+0x1fdc  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, at the creatures and back at the player; the self-test this to it
func _tick_slayer2(s: int) -> void:
	w16(s + 0x2A, u16(s + 0x2A) + 0x190)
	for i in 3:
		w32(s + 0x18 + 4 * i, s32(s + 0x18 + 4 * i) + s16(s + 0x38 + 2 * i))
	var x := s32(s + 0x18)
	var y := s32v(s32(s + 0x1C) + 0x1388)
	var z := s32(s + 0x20)
	out_words([0x2710])
	var a: int = world.spot_taken(x, y, z, 0x64, 0x2710)
	if a != -1:
		effect_sound(s, 0x27)               # 0x80058938
		spawn(0xA, u8(s), SPHERE2, world.actor_point(a), [null, 0x4EC], true)
	else:
		out_words([0x2710, 0xB0])
		world.collide_query(x, y, z, 0x64, 0x2710, 0xB0)
		if int(world.collide_mask) == 0x80:
			effect_sound(s, 0x27)           # 0x800589bc
			spawn(u8(s + 6), u8(s), SPHERE2, world.player_point(), [null, 0x4EC], true)
	_splash_one_at([x, y, z], 0x2000, 0x7FFF, 0x2710)


# Dark slayer's first (0x80058790): not drawn; on by its velocity, the tiles
# asked half a step back and where it is (collide_wrapper_actor, 5, 0xa) --
# either met, it is freed -- and a sphere (0x45, growing to 0x1a4) where it
# is every frame regardless, +0 its own (0xff once freed, so the sphere's slot
# stays free).
# @orig game:0x80058790 effect_tick+0x1ed4  status:verified -- tools/effects.py spell_hit_check against the game's own end to end; the self-test this to it
func _tick_slayer(s: int) -> void:
	var half := []
	for i in 3:
		half.append(s32v(s32(s + 0x18 + 4 * i) + (s16(s + 0x38 + 2 * i) >> 1)))
	for i in 3:
		w32(s + 0x18 + 4 * i, s32(s + 0x18 + 4 * i) + s16(s + 0x38 + 2 * i))
	out_words([0xA])
	if world.collide_wrapper(int(half[0]), int(half[1]), int(half[2]), 5, 0xA) != 0:
		w8(s, 0xFF)
	elif world.collide_wrapper(s32(s + 0x18), s32(s + 0x1C), s32(s + 0x20), 5, 0xA) != 0:
		w8(s, 0xFF)
	var f := u8(s)
	spawn(0xA if f & 0x40 else u8(s + 6), f, SPHERE, m.slice(s + 0x18, s + 0x28), [null, 0x1A4],
		true)


# --- lightning ------------------------------------------------------------

# Lightning (0x8005917c; the creatures' 0x7d and 0x81 the same), by +7. 0:
# level, effect_move at 0x32 (the height's top bit, turning 0x12c a frame),
# counting +0x44 down; the tiles stop it -- the move taken back, the level
# speed zeroed -- and it falls (+7 1). 1: falling 0x46 a frame faster, the
# level speed to 0xbb8/0x1000 each frame; with the floor under it -- the
# nearer of the surface and the water the last query found -- 0x1b58 or more
# below, over a drop, or once the tiles stop it (the move taken back,
# collide_surface asked), it strikes: +7 2, a bolt (0x72; 0x7e, 0x80) standing on the floor as high
# as it fell, and an earth wave (0x16) there, half that far at a sixteenth a
# frame -- their velocity the last puff's. 2: shrinking 0x80 a frame, gone at
# nothing. While 0 or 1, four puffs a frame where it is.
# @orig game:0x8005917c effect_tick+0x28c0  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, the player's and the creatures' kinds, the sounds among them; the self-test this to it
func _tick_lightning(s: int) -> void:
	var kind := u8(s + 1)
	var ph := u8(s + 7)
	if ph == 2:
		var v := (u16(s + 0x30) - 0x80) & 0xFFFF
		w16(s + 0x30, v)
		w16(s + 0x32, v)
		if s16v(v) <= 0:
			w8(s, 0xFF)
		return
	var hit := move(0x32, 0x80000000, -0x12C)
	var drop := 0
	var strike := false
	if hit != 0:
		if hit & 0xF:
			undo(s)
			if ph == 0:
				w16(s + 0x3C, 0)
				w16(s + 0x38, 0)
			else:
				out_words([0])
				world.surface(s32(s + 0x18), s32(s + 0x1C), s32(s + 0x20), 0x32, 0)
				drop = _floor_under(s)
				strike = true
		if not strike:
			w8(s + 7, 1)
	if not strike:
		if ph == 1:
			w16(s + 0x3A, u16(s + 0x3A) - 0x46)
			w16(s + 0x38, KFCreatureAI.lerp_fixed(0, s16(s + 0x38), 0xBB8))
			w16(s + 0x3C, KFCreatureAI.lerp_fixed(0, s16(s + 0x3C), 0xBB8))
			drop = _floor_under(s)
			strike = drop >= 0x1B58
		elif ph == 0:
			var c := u16(s + 0x44)
			w16(s + 0x44, c - 1)
			if s16v(c) <= 0:
				w8(s + 7, 1)
	if strike:
		w8(s + 7, 2)
		var point := PackedByteArray()
		point.resize(16)
		point.encode_s32(0, s32(s + 0x18))
		point.encode_s32(4, s32v(drop + s32(s + 0x1C)))
		point.encode_s32(8, s32(s + 0x20))
		point.encode_s32(12, tick_frame.decode_s32(0x15C))
		for i in 16:
			tick_frame[0x150 + i] = point[i]
		var vel := tick_frame.slice(0x160, 0x168)
		var bolt := 0x72
		var last := 1
		if kind == 0x7D:
			bolt = 0x7E
			last = 3
		elif kind == 0x81:
			bolt = 0x80
			last = 0
		spawn(0xA, u8(s) | 3, bolt, point, [vel, drop], true)
		spawn(0xA, u8(s), 0x16, point, [vel, drop >> 1, drop >> 4, 0x800, last], true)
		effect_sound(s, 0x27)                   # 0x80059448
	for _k in 4:
		for i in 3:
			tick_frame.encode_s16(0x160 + 2 * i, (int(world.rand()) >> 7) - 0x80)
		spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0x160, 0x168), 0x800,
			-0x80, 5, 0xC, 0, 1, 1], true)


# The nearer (higher) of collision_surface and surface_plane_18, as the last
# query left them, less the point's height (0x80059210).
# @orig game:0x80059210 effect_tick+0x2954  status:verified -- through lightning; the water's side of the choice never met in the check's runs
func _floor_under(s: int) -> int:
	var surf := int(world.field("cs"))
	var water := int(world.field("s18"))
	var f := surf if surf < water else water
	tick_frame.encode_s32(0x154, f)
	return s32v(f - s32(s + 0x1C))


# A lightning's bolt (0x80059518; 0x7e, 0x80): its first three frames (+7 0..2)
# a sphere (0x13; 0x29, 0x2d; +0 | 3) where it stands, as large as the cube of
# its height under two roots, an eighth (game_sqrt12 twice) -- its velocity the
# stack's. Flickering, and while +7 is under 9 a flash of light (0xc8, 0xb4,
# 0xa0) out to 0x7d00 when the player is nearer than that: (sin(+7 << 8) / 2
# + 0x400) times how much nearer, over 0x7d00. +7 counts.
# @orig game:0x80059518 effect_tick+0x2c5c  status:verified -- tools/effects.py spell_hit_check against the game's own end to end; the self-test this to it
func _tick_bolt_of(s: int) -> void:
	var kind := u8(s + 1)
	var ph := u8(s + 7)
	if ph < 3:
		var h := s16(s + 0x32)
		var a := s32v(h * (s32v(h * h) >> 12))
		var r := s32v(coll.sqrt12(coll.sqrt12(a))) >> 3
		var child := 0x13 if kind == 0x72 else (0x29 if kind == 0x7E else 0x2D)
		spawn(0xA, u8(s) | 3, child, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0x168, 0x170), r],
			true)
	w8(s + 4, (ph & 1) - 0x80)
	if u8(s + 7) < 9:
		var d := coll.vec_length_3d(s32v(int(world.field("px")) - s32(s + 0x18)),
			s32v(int(world.field("py")) - s32(s + 0x1C)), s32v(int(world.field("pz")) - s32(s + 0x20)))
		if d < 0x7D01:
			var v := s32v(((coll.game_sin(u8(s + 7) << 8) >> 1) + 0x400) * (0x7D00 - d))
			var k := s16v(_trunc(v, 0x7D00))
			out_words([0x7D00, k])
			world.lighting([0xC8, 0xB4, 0xA0], 0, 0x7D00, k)
	w8(s + 7, u8(s + 7) + 1)


# A bolt's sphere (0x80059688; 0x29, 0x2d): growing 0x80 a frame to +0x44,
# striking a shell 3.5 times it (effect_grow 0x3800, 0x400, 0x8000); a puff
# rising from it, each axis rand >> 6 less 0x100 across, -(rand >> 7) - 0x80
# up (0x2000, -0x80, 0xf, 0xc, 0xa, 1, 1); turning 0x40 a frame.
# @orig game:0x80059688 effect_tick+0x2dcc  status:verified -- through lightning, tools/effects.py spell_hit_check
func _tick_bolt_sphere(s: int) -> void:
	out_words([0x8000])
	grow(0x3800, s16(s + 0x44), 0x80, 0x400, 0x8000)
	tick_frame.encode_s16(0x168, (int(world.rand()) >> 6) - 0x100)
	tick_frame.encode_s16(0x16C, (int(world.rand()) >> 6) - 0x100)
	tick_frame.encode_s16(0x16A, -(int(world.rand()) >> 7) - 0x80)
	spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0x168, 0x170), 0x2000,
		-0x80, 0xF, 0xC, 0xA, 1, 1], true)
	w16(s + 0x2A, u16(s + 0x2A) + 0x40)


# --- freeze and thedek ------------------------------------------------------

# The trails freeze and thedek draw (0x801e7594): four buffers of 24 entries
# of 24 bytes -- a point and angles -- taken round by gp+0x124.
# @port helper -- a byte offset into trails for the address a slot keeps at +0x44
func _trail(addr: int) -> int:
	return (addr & 0xFFFFFFFF) - TRAILS


# Freeze's and thedek's arm (0x80054f5c; thedek's 0x8005506c): not drawn
# itself; the angles args[1] points at; the next of the four trails, its
# address at +0x44 and every entry the point and the angles; +0x48 its head,
# +0x49 0; a life of 0x96. Freeze +9 5 and +0xe 0x40, thedek +9 4 and 0.
# @orig game:0x80054f5c effect_spawn+0x12d8  status:verified -- freeze's; thedek's (0x8005506c) the same but +9 and +0xe; tools/effects.py spell_hit_check against the game's own; the self-test this to it
func _spawn_freeze(s: int, kind: int, args: Array) -> void:
	w8(s + 4, 0x80)
	w8(s + 9, 5 if kind == FREEZE else 4)
	for o in [0x34, 0x32, 0x30]:
		w16(s + o, 0x1000)
	w8(s + 0xC, 0x34)
	w8(s + 8, 0)
	w8(s + 2, 0)
	w8(s + 3, 0)
	w16(s + 0x12, 0x800)
	put(s + 0x28, (args[1] as PackedByteArray).slice(0, 8))
	var addr := TRAILS + 576 * trail_next
	w32(s + 0x44, addr)
	trail_next = (trail_next + 1) & 3
	var o := _trail(addr)
	for j in 24:
		for i in 16:
			trails[o + 24 * j + i] = m[s + 0x18 + i]
		for i in 8:
			trails[o + 24 * j + 16 + i] = m[s + 0x28 + i]
	w16(s + 0x10, 0x96)
	w8(s + 0x48, 0)
	w8(s + 0x49, 0)
	w16(s + 0xE, 0x40 if kind == FREEZE else 0)    # and its sound (0x97, 0x91): _spawn_sound


# Freeze (0x8005a64c) and thedek (0x8005ab20), by +7. 0: eight segments
# (0x74; 0x67) along its trail, and on. 1: homing (effect_seek: 0xfa at most,
# pulled 0x19 -- 0x64 within 0x400 -- turning 0x20, radius 0xc8, cones 0x800),
# a new head on its trail each frame; with under three frames left, or
# meeting anything but a creature, it ends (+7 3). Meeting a creature it hands
# it to actor_attack_player as 0x10010 -- held -- and, the creature flinching
# or dying (+0xe 2 or 3), takes it (+7 2): drawn round it as model 0x13, held
# every frame, set on its middle and circling it, growing to its size; thedek
# with eight blades (0x6c) about it and a puff off it a frame; at +0x49 0x3c
# it lets go (+7 4). 3: the trail wound back, then gone and the creature let
# go. 4: freeze 24 puffs, thedek two, the creature let go, gone.
# @orig game:0x8005a64c effect_tick+0x3d90  status:verified -- freeze's; thedek's (0x8005ab20) the same but its blades and puffs; tools/effects.py spell_hit_check against the game's own end to end, the sounds among them; the self-test this to it
func _tick_freeze(s: int) -> void:
	var kind := u8(s + 1)
	var ph := u8(s + 7)
	var seg := SEGMENT if kind == FREEZE else SEGMENT2
	if ph == 0:
		var c := -1
		for i in 8:
			c = spawn(0xA, 0, seg, m.slice(s + 0x18, s + 0x28), [m.slice(s + 0x38, s + 0x40),
				m.slice(s + 0x28, s + 0x30), i], true)
			if c >= 0:
				if i == 0:
					w8(c + 3, 0x10)
				w8(c + 0x45, i)
				w8(c + 0x44, s / STRIDE)
		if c >= 0:
			w8(c + 3, 0x12)
		w8(s + 7, 1)
		ph = 1
	if ph == 1:
		if s16(s + 0x10) < 3:
			_trail_end(s)
			return
		var r := seek(0xFA, 0x19, 0x20, 0xC8, 0, 0x400, 0x64, 0x800)
		if r != -1:
			_trail_head(s)
			return
		w16(s + 0x10, -1)
		if int(world.collide_mask) != 0x10:
			_trail_end(s)
			return
		_hand(s, 0x10010, 0x1388, null)
		var t := int(world.collide_actor) & 0xFF
		w8(s + 0x4A, t)
		if ((int(world.actor_op(t)) - 2) & 0xFFFFFFFF) >= 2:
			_trail_end(s)
			return
		var xz: Array = world.actor_xz(t)
		w8(s + 8, 1)
		w8(s + 3, 0x13)
		w8(s + 7, 2)
		w8(s + 0x49, 0)
		w16(s + 0x2C, 0)
		w16(s + 0x28, 0)
		w16(s + 0x2E, -coll.vec_angle(s32v(s32(s + 0x18) - int(xz[0])),
			s32v(s32(s + 0x20) - int(xz[1]))))
		if kind == THEDEK:
			for i in 8:
				spawn(0xA, 0, BLADE, world.actor_point(t), [null, i << 9], true)
		ph = 2
	if ph == 2:
		_circle(s, kind)
	elif ph == 3:
		_trail_step(s)
		if u8(s + 0x49) == 0:
			world.release(u8(s + 0x4A))
			w8(s, 0xFF)
		else:
			w8(s + 0x49, u8(s + 0x49) - 1)
	elif ph == 4:
		if kind == FREEZE:
			for i in 24:
				if ((0x17 - i) & 7) == 0:
					effect_sound(s, 0x27)       # 0x8005a9e0, every eighth
				tick_frame.encode_s16(0x1C8, _div7fff(600 * int(world.rand())) - 0x12C)
				tick_frame.encode_s16(0x1CA, _div7fff(-300 * int(world.rand())))
				tick_frame.encode_s16(0x1CC, _div7fff(600 * int(world.rand())) - 0x12C)
				spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0x1C8, 0x1D0),
					0x5DC, -0x80, 9, 0x30, 0, 1, 0], true)
		else:
			for _n in 2:
				tick_frame.encode_s16(0x1C8, _div7fff(200 * int(world.rand())) - 0x64)
				tick_frame.encode_s16(0x1CA, -_div7fff(200 * int(world.rand())) - 0xC8)
				tick_frame.encode_s16(0x1CC, _div7fff(200 * int(world.rand())) - 0x64)
				spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0x1C8, 0x1D0),
					0x1000, 0, 5, 0x1C, 0xA, 1, 1], true)
		world.release(u8(s + 0x4A))
		w8(s, 0xFF)


# The end of the homing (0x8005abc8): +7 3, no life, +0x49 the trail's 24.
# @orig game:0x8005abc8 effect_tick+0x430c  status:verified -- through freeze and thedek
func _trail_end(s: int) -> void:
	w8(s + 7, 3)
	w16(s + 0x10, -1)
	w8(s + 0x49, 0x18)


# @port helper -- +0x48, the trail's head, one on, round at 24
func _trail_step(s: int) -> void:
	var h := (u8(s + 0x48) + 1) & 0xFF
	w8(s + 0x48, 0 if h >= 0x18 else h)


# A new head on the trail (0x8005ad10): the point, its height by
# sin(+0x49 << 4) / 8, the angles with the pitch by cos(+0x49 << 4) / 16;
# +0x49 on by 8.
# @orig game:0x8005ad10 effect_tick+0x4454  status:verified -- through freeze and thedek
func _trail_head(s: int) -> void:
	_trail_step(s)
	var e := _trail(u32(s + 0x44)) + 24 * u8(s + 0x48)
	var a := u8(s + 0x49) << 4
	w8(s + 0x49, u8(s + 0x49) + 8)
	trails.encode_s32(e, s32(s + 0x18))
	trails.encode_s32(e + 8, s32(s + 0x20))
	trails.encode_s32(e + 4, s32v(s32(s + 0x1C) + (coll.game_sin(a) >> 3)))
	trails.encode_u16(e + 0x12, u16(s + 0x2A))
	trails.encode_u16(e + 0x14, u16(s + 0x2C))
	trails.encode_u16(e + 0x10, (u16(s + 0x28) + (coll.game_cos(a) >> 4)) & 0xFFFF)


# Holding a creature (0x8005a7e8; thedek's 0x8005adb8): it held (+0x28 bit
# 0x800); thedek a puff off it; the point on its middle (sub_8004eee0); for
# 16 frames growing to its radius across and its height; circling it,
# 0x186a0 over the radius a frame at 6400/4096 of it, each frame's place the
# trail's new head, bobbing by sin(2a) / 16; at 0x3c frames +7 4.
# @orig game:0x8005a7e8 effect_tick+0x3f2c  status:verified -- freeze's; thedek's (0x8005adb8) with its puff; through spell_hit_check
func _circle(s: int, kind: int) -> void:
	var t := u8(s + 0x4A)
	world.hold(t)
	if kind == THEDEK:
		tick_frame.encode_s16(0x1C8, _div7fff(100 * int(world.rand())) - 0x32)
		tick_frame.encode_s16(0x1CA, -_div7fff(160 * int(world.rand())) - 0xC8)
		tick_frame.encode_s16(0x1CC, _div7fff(100 * int(world.rand())) - 0x32)
		spawn(0xA, 0, TRAIL, world.actor_point(t), [tick_frame.slice(0x1C8, 0x1D0), 0x1000,
			0x200, 6, 0x1C, 2, 1, 2], true)
	_trail_step(s)
	var size: Array = world.actor_size(t)
	var radius := int(size[0])
	var height := int(size[1])
	put(s + 0x18, world.actor_target(t, 0x1B8 if kind == FREEZE else 0x1E8))
	w32(s + 0x1C, s32(s + 0x1C) - (height >> 1))
	var n := u8(s + 0x49)
	if n >= 0x3C:
		w8(s + 7, 4)
		return
	if n < 0x11:
		var v := KFCreatureAI.lerp_fixed(0, radius, n << 9)
		w16(s + 0x34, v)
		w16(s + 0x30, v)
		w16(s + 0x32, KFCreatureAI.lerp_fixed(0, height, 350 * n))
	var step := _trunc(0x186A0, radius) if radius != 0 else 0
	var r := (6400 * radius) >> 12
	var a := s16(s + 0x2E)
	w8(s + 0x49, n + 1)
	var e := _trail(u32(s + 0x44)) + 24 * u8(s + 0x48)
	w16(s + 0x2E, a + step)
	trails.encode_s32(e, s32v(((coll.game_sin(a) * r) >> 12) + s32(s + 0x18)))
	trails.encode_s32(e + 8, s32v(((coll.game_cos(a) * r) >> 12) + s32(s + 0x20)))
	trails.encode_s32(e + 4, s32v((coll.game_sin(a << 1) >> 4) + s32(s + 0x1C)))
	trails.encode_u16(e + 0x12, (-a - 0x400) & 0xFFFF)
	trails.encode_u16(e + 0x14, 0)
	trails.encode_u16(e + 0x10, (coll.game_cos(a << 1) >> 4) & 0xFFFF)


# A trail's segment (0x8005516c, freeze's 0x74; 0x800551e0, thedek's 0x67):
# model 0x11, the angles args[1] points at; freeze's +9 5, +0xe 0x40 and no
# life; thedek's +9 4, +0xe 0x80 and 0xc8 frames.
# @orig game:0x8005516c effect_spawn+0x14e8  status:verified -- 0x74's; 0x67's (0x800551e0) the same but +9, +0xe and the life; through spell_hit_check
func _spawn_segment(s: int, kind: int, args: Array) -> void:
	w8(s + 8, 1)
	w8(s + 4, 0x80)
	w8(s + 9, 5 if kind == SEGMENT else 4)
	w8(s + 2, 0x11)
	w8(s + 3, 0x11)
	w8(s + 0xC, 0x34)
	w16(s + 0x12, 0x800)
	for o in [0x34, 0x32, 0x30]:
		w16(s + o, 0x1000)
	put(s + 0x28, (args[1] as PackedByteArray).slice(0, 8))
	if kind == SEGMENT:
		w16(s + 0xE, 0x40)
	else:
		w16(s + 0x10, 0xC8)
		w16(s + 0xE, 0x80)


# A trail's segment (0x8005b234, 0x74; 0x8005b2c8, 0x67): where its head was
# 3 x its place in the line frames ago, on the trail of the slot +0x44 names;
# thedek's puffs off it once its life is under 0xbc. Once the head ends (+7 3
# or more) it lives 3 x its place frames more; gone when the head lets go.
# @orig game:0x8005b234 effect_tick+0x4978  status:verified -- 0x74's; 0x67's (0x8005b2c8) with its puffs; through spell_hit_check
func _tick_segment(s: int) -> void:
	var kind := u8(s + 1)
	var head := STRIDE * u8(s + 0x44)
	if kind == SEGMENT2 and s16(s + 0x10) < 0xBC:
		tick_frame.encode_s16(0x1F8, ((100 * int(world.rand())) >> 15) - 0x32)
		tick_frame.encode_s16(0x1FC, ((100 * int(world.rand())) >> 15) - 0x32)
		tick_frame.encode_s16(0x1FA, -0x78)
		spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0x1F8, 0x200), 0x1000,
			-0x100, 4, 0x16, 0, 2, 5], true)
	if u8(s + 7) == 0 and u8(head + 7) >= 3:
		w8(s + 7, 1)
		w16(s + 0x10, 3 * u8(s + 0x45))
	if u8(head + 7) == 4:
		w8(s, 0xFF)
		return
	var i := u8(head + 0x48) - 3 * u8(s + 0x45)
	if i < 0:
		i += 0x18
	var e := _trail(u32(head + 0x44)) + 24 * i
	for k in 16:
		m[s + 0x18 + k] = trails[e + k]
	for k in 8:
		m[s + 0x28 + k] = trails[e + 16 + k]


# A thedek blade (0x8005a280): effect_move at 0xb4 with no velocity, a
# creature met struck -- but its +0 is 0, which asks nothing; turning 0xc8 a
# frame, rising 0x100 a frame past 0x1068 (+0x44 0), standing 0x1e frames (1),
# sinking 0x100 and narrowing 0x80 a frame, gone under 0x78 (2).
# @orig game:0x8005a280 effect_tick+0x39c4  status:verified -- through thedek, tools/effects.py spell_hit_check
func _tick_blade(s: int) -> void:
	var hit := move(0xB4, 0, 0)
	if hit & 0x10:
		_attack(s, hit)
	var n := s16(s + 0x44)
	if n == 0:
		w16(s + 0x32, u16(s + 0x32) + 0x100)
		w16(s + 0x2A, u16(s + 0x2A) + 0xC8)
		if s16(s + 0x32) >= 0x1069:
			w16(s + 0x46, 0)
			w16(s + 0x44, u16(s + 0x44) + 1)
	elif n == 1:
		w16(s + 0x46, u16(s + 0x46) + 1)
		w16(s + 0x2A, u16(s + 0x2A) + 0xC8)
		if s16(s + 0x46) >= 0x1F:
			w16(s + 0x44, u16(s + 0x44) + 1)
	elif n == 2:
		w16(s + 0x32, u16(s + 0x32) - 0x100)
		w16(s + 0x34, u16(s + 0x34) - 0x80)
		w16(s + 0x30, u16(s + 0x30) - 0x80)
		w16(s + 0x2A, u16(s + 0x2A) + 0xC8)
		if s16(s + 0x32) < 0x78:
			w8(s, 0xFF)


# --- the creatures' own kinds -----------------------------------------------

# Bolts 0x20 and 0x25 (0x80058cd8, 0x80058dfc): a dart's -- the player struck
# within the scale / 8 as 0x81, the tiles alone met as 0x84, the move taken
# back and gone -- a puff (its last 5 or 7), rolling 0x12c a frame.
# @orig game:0x80058cd8 effect_tick+0x241c  status:verified -- 0x20's; 0x25's (0x80058dfc) the same but the puff; tools/effects.py foe_check against the game's own; the self-test this to it
func _tick_bolt20(s: int) -> void:
	w8(s, 0x81)
	strike(point_at(s + 0x18), 0, s16(s + 0x30) >> 3, 0x8000, 0x400, 0x1000)
	w8(s, 0x84)
	if move(0x64, 0xC8, 0) != 0:
		undo(s)
		w8(s, 0xFF)
	_puff(s, 1, 5 if u8(s + 1) == 0x20 else 7)
	w16(s + 0x2C, u16(s + 0x2C) + 0x12C)


# Bolt 0x21 (0x8005905c): 0x20's, moving as 0x81, the puff's last 8, no roll.
# @orig game:0x8005905c effect_tick+0x27a0  status:verified -- tools/effects.py foe_check against the game's own; the self-test this to it
func _tick_bolt21(s: int) -> void:
	w8(s, 0x81)
	strike(point_at(s + 0x18), 0, s16(s + 0x30) >> 3, 0x8000, 0x400, 0x1000)
	w8(s, 0x81)
	if move(0x64, 0xC8, 0) != 0:
		undo(s)
		w8(s, 0xFF)
	_puff(s, 1, 8)


# 0x56 (0x8005725c): the fire ball's flight with no height, turning 0x12c, a
# splash a frame on water; meeting anything the move taken back and the thing
# struck, then two frames growing 0x800, gone.
# @orig game:0x8005725c effect_tick+0x9a0  status:verified -- tools/effects.py foe_check against the game's own; the self-test this to it
func _tick_fire56(s: int) -> void:
	var ph := u8(s + 7)
	if ph == 0:
		var hit := move(0xB4, 0, -0x12C)
		if hit == 0:
			_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)
			return
		undo(s)
		_attack(s, hit)
		w8(s + 7, 1)
	elif ph >= 3:
		w8(s, 0xFF)
		return
	w8(s + 4, ph - 0x80)
	var v := (u16(s + 0x30) + 0x800) & 0xFFFF
	for o in [0x30, 0x32, 0x34]:
		w16(s + o, v)
	w8(s + 7, u8(s + 7) + 1)


# 0x66 and 0x32 (0x80057eec, 0x80057f20): effect_move at 0xb4, no height,
# turning 0x258 (0x32: 0x12c, growing 0x20 a frame); the tiles end it,
# anything else struck and gone.
# @orig game:0x80057eec effect_tick+0x1630  status:verified -- 0x66's; 0x32's (0x80057f20) with its growth; tools/effects.py foe_check against the game's own; the self-test this to it
func _tick_shot66(s: int) -> void:
	var spin := 0x258
	if u8(s + 1) == 0x32:
		for o in [0x30, 0x34, 0x32]:
			w16(s + o, u16(s + o) + 0x20)
		spin = 0x12C
	var hit := move(0xB4, 0, -spin)
	if hit == 0:
		return
	if hit & 0xF == 0:
		_attack(s, hit)
	w8(s, 0xFF)


# 0x34 (0x80057530): effect_move at 0xb4, the height's top bit; what it meets
# struck (not the tiles) and gone; a splash a frame, turning 0x12c.
# @orig game:0x80057530 effect_tick+0xc74  status:verified -- tools/effects.py foe_check against the game's own; the self-test this to it
func _tick_shot34(s: int) -> void:
	var hit := move(0xB4, 0x80000000, 0)
	if hit != 0:
		if hit & 0xF == 0:
			_attack(s, hit)
		w8(s, 0xFF)
	_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)
	w16(s + 0x2A, u16(s + 0x2A) + 0x12C)


# 0x2a (0x80059734): through what it meets, the tiles ending it, striking each
# thing once (+0x44 the latch); a splash a frame.
# @orig game:0x80059734 effect_tick+0x2e78  status:verified -- tools/effects.py foe_check against the game's own; the self-test this to it
func _tick_shot2a(s: int) -> void:
	var hit := move(0xB4, 0, 0)
	if hit == 0:
		w8(s + 0x44, 0)
	else:
		if hit & 0xF:
			w8(s, 0xFF)
		if u8(s + 0x44) == 0:
			w8(s + 0x44, 1)
			_attack(s, hit)
	_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)


# 0x2c (0x8005799c): rolling 0x190, aimed along its velocity; effect_move at
# 0xb4, the height's top bit: what it meets struck and gone; a puff a frame.
# @orig game:0x8005799c effect_tick+0x10e0  status:verified -- tools/effects.py foe_check against the game's own; the self-test this to it
func _tick_shot2c(s: int) -> void:
	w16(s + 0x2C, u16(s + 0x2C) + 0x190)
	_face(s)
	var hit := move(0xB4, 0x80000000, 0)
	if hit != 0:
		_attack(s, hit)
		w8(s, 0xFF)
	for i in 3:
		tick_frame.encode_s16(0xE0 + 2 * i, ((20 * int(world.rand())) >> 15) - 0xA)
	spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0xE0, 0xE8), 0x1400,
		-0x100, 4, 0x16, 0, 2, 5], true)


# 0x2f (0x800599a4): effect_move at 0xb4, the height's top bit: the tiles end
# it, anything else struck (and it goes on); a splash a frame; +0xe
# flickering 0..5 << 6.
# @orig game:0x800599a4 effect_tick+0x30e8  status:verified -- tools/effects.py foe_check against the game's own; the self-test this to it
func _tick_shot2f(s: int) -> void:
	var hit := move(0xB4, 0x80000000, 0)
	if hit != 0:
		if hit & 0xF:
			w8(s, 0xFF)
		else:
			_attack(s, hit)
	_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)
	var n := (u16(s + 0x44) + 1) & 0xFFFF
	w16(s + 0x44, 0 if s16v(n) >= 6 else n)
	w16(s + 0xE, u16(s + 0x44) << 6)


# 0x30 and 0x35 (0x8005978c): growing 0x20 a frame, rolling 0xc8; effect_move
# at 0xb4, no height: the tiles end it, anything else struck and gone; a
# splash a frame.
# @orig game:0x8005978c effect_tick+0x2ed0  status:verified -- tools/effects.py foe_check against the game's own; the self-test this to it
func _tick_shot30(s: int) -> void:
	for o in [0x30, 0x32, 0x34]:
		w16(s + o, u16(s + o) + 0x20)
	w16(s + 0x2C, u16(s + 0x2C) + 0xC8)
	var hit := move(0xB4, 0, 0)
	if hit != 0:
		if hit & 0xF == 0:
			_attack(s, hit)
		w8(s, 0xFF)
	_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)


# 0x64 (0x80059900): not drawn; once on, on every odd count its velocity's x
# shifted by (rand >> 6) - 0x100 and a 0x2e thrown along it (+0 0x81); gone at
# the seventh.
# @orig game:0x80059900 effect_tick+0x3044  status:verified -- tools/effects.py foe_check against the game's own; the self-test this to it
func _tick_thrower64(s: int) -> void:
	var n := s16(s + 0x44)
	if n == 0:
		w16(s + 0x46, 0)
		w16(s + 0x44, u16(s + 0x44) + 1)
	elif n == 1:
		if u16(s + 0x46) & 1:
			w16(s + 0x38, u16(s + 0x38) + (int(world.rand()) >> 6) - 0x100)
			spawn(0xA, 0x81, 0x2E, m.slice(s + 0x18, s + 0x28), [m.slice(s + 0x38, s + 0x40)], true)
		w16(s + 0x46, u16(s + 0x46) + 1)
		if s16(s + 0x46) >= 7:
			w8(s, 0xFF)


# 0x2e (0x8005980c): aimed along its velocity; effect_move at 0xb4, no
# height: what it meets struck, and it becomes a burst (0x58, 0x28 frames from
# nothing); else a splash, and the player's own (+0 & 0x40) falls 10 a frame
# faster up to 0x320.
# @orig game:0x8005980c effect_tick+0x2f50  status:verified -- tools/effects.py foe_check against the game's own; the self-test this to it
func _tick_shot2e(s: int) -> void:
	_face(s)
	var hit := move(0xB4, 0, 0)
	if hit != 0:
		_attack(s, hit)
		w8(s + 1, BURST)
		w8(s + 8, 1)
		w8(s + 9, 5)
		w8(s + 2, 0x15)
		w8(s + 3, 0x15)
		w8(s + 0xC, 0x34)
		w16(s + 0x12, 0x1000)
		w16(s + 0x10, 0x28)
		w8(s + 4, 0)
		for o in [0x30, 0x32, 0x34]:
			w16(s + o, 0)
		w16(s + 0xE, 0x40)
		return
	_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)
	if u8(s) & 0x40 and s16(s + 0x3A) < 0x320:
		w16(s + 0x3A, u16(s + 0x3A) + 0xA)


# effect_puff (0x800562f0): one puff (effect_spawn(10, 0, 0x6f, ...)) at
# the effect's place, or offset to vertex `vertex` of its head model when
# vertex is not -1. Its velocity by `mode`: -1 a second vertex (more[1] the
# effect-velocity scale, more[2] the vertex, more[3] its three scales) plus
# the effect's velocity times more[1] >> 12; -2 random within more[1..6]'s
# three ranges and bases; -3 zero plus the effect's velocity times more[1]
# >> 12; else 0x1e back along the effect's angles plus its velocity times
# `mode` >> 12. Spawned with `size`, `rise`, `life`, `model`, more[0], 1, 0.
# The point's fourth word and the velocity's fourth halfword are the stack's.
# @orig game:0x800562f0 effect_puff  status:transcribed -- every mode; mode -1, -2 and -3 read from the listing, which the game itself never asks (its two calls, 0x80057414 and 0x800574a4, are kind 0x55's), the normal mode held through kind 0x55's foe_check (tools/effects.py)
func puff(s: int, vertex: int, mode: int, size: int, rise: int, life: int, model: int,
		more: Array = []) -> void:
	var pt := [0, 0, 0]
	if vertex != -1:
		var ho := head(s, vertex)
		pt = [s32v(int(ho[0]) - s32(s + 0x18)), s32v(int(ho[1]) - s32(s + 0x1C)),
			s32v(int(ho[2]) - s32(s + 0x20))]
	var vel := [0, 0, 0]
	var k := 0
	if mode == -2:
		for i in 3:
			var rng: int = int(more[1 + 2 * i])
			var base: int = int(more[2 + 2 * i]) & 0xFFFF
			vel[i] = s16v(((int(world.rand()) * rng) >> 15) + base)
	elif mode == -3:
		k = int(more[1])
	elif mode == -1:
		var sc: Array = more[3] if more.size() > 3 else [s16(s + 0x30), s16(s + 0x32), s16(s + 0x34)]
		var vo := _vertex_offset(s, int(more[2]), sc)
		for i in 3:
			vel[i] = s16v(int(vo[i]) & 0xFFFF)
		k = int(more[1])
	else:
		var d := coll.direction_from_angles(s16(s + 0x28), s16(s + 0x2A))
		for i in 3:
			vel[i] = s16v(-((int(d[i]) * 0x1E) >> 12))
		k = mode
	if mode != -2:
		for i in 3:
			vel[i] = s16v((int(vel[i]) & 0xFFFF) + ((s16(s + 0x38 + 2 * i) * k) >> 12))
	var vb := PackedByteArray()
	vb.resize(8)
	for i in 3:
		vb.encode_s16(2 * i, int(vel[i]))
	var ptb := PackedByteArray()
	ptb.resize(16)
	for i in 3:
		ptb.encode_s32(4 * i, s32v(int(pt[i]) + s32(s + 0x18 + 4 * i)))
	spawn(0xA, 0, TRAIL, ptb, [vb, size, rise, life, model,
		int(more[0]) if more.size() > 0 else 0, 1, 0])


# effect_puff with no vertex (a1 -1), the effect's angles and its velocity
# times k: kind 0x55's puffs (rise -0x12c, more 0).
# @port helper -- effect_puff for the arms that ask it at the effect itself
func _puffs(s: int, k: int, size: int, life: int, model: int) -> void:
	puff(s, -1, k, size, -0x12C, life, model)


# A fire ball a creature charges (0x800572d0, kind 0x55). Held (+7 9): gone
# unless its creature (+0x44) is awake and in its volley (op 0x19); else on
# the creature's vertex +0x46 off where sub_8004eee0 puts it, growing 0x180 a
# frame to 0x1800, its velocity the step it took, puffing back along it
# (-0x2bc, life 3); once the creature's clock reaches +0x48 it is thrown --
# effect_aim at the player at 0x28a, five passes leading by the player's step
# -- with +7 0 and a life of 0x32. Thrown, a puff (0x100, life 2) and the fire
# ball's tick.
# @orig game:0x800572d0 effect_tick+0xa14  status:verified -- tools/effects.py foe_check (foe-0x55) against the game's own, the creature in its volley and its clock moving; the self-test this to it
func _tick_charge(s: int) -> void:
	if u8(s + 7) != 9:
		out_words([-0x12C, 2, 9, 0])
		_puffs(s, 0x100, s16(s + 0x30), 2, 9)
		_tick_fire(s)
		return
	var t := s16(s + 0x44)
	var c: Array = world.charger(t, s16(s + 0x46))
	if c.is_empty():
		w8(s, 0xFF)
		return
	var place: PackedByteArray = world.actor_target(t, 0xC8)
	var old := []
	for i in 3:
		old.append(u16(s + 0x18 + 4 * i))
	for i in 3:
		w32(s + 0x18 + 4 * i, int(c[i]) + place.decode_s32(4 * i))
	var g := s16v(u16(s + 0x30) + 0x180)
	w16(s + 0x30, 0x1800 if g > 0x1800 else g)
	w16(s + 0x34, u16(s + 0x30))
	w16(s + 0x32, u16(s + 0x30))
	for i in 3:
		w16(s + 0x38 + 2 * i, u16(s + 0x18 + 4 * i) - int(old[i]))
	out_words([-0x12C, 3, 9, 0])
	_puffs(s, -0x2BC, s16(s + 0x30), 3, 9)
	if int(c[3]) < u16(s + 0x48):
		return
	effect_sound(s, 0x33)               # 0x80057434, then effect_aim
	out_words([0, -1, 0x400, 5])
	var p := Vector3i(int(world.field("px")), int(world.field("py")), int(world.field("pz")))
	var a := aim(int(c[4]), int(c[5]), p, 0x28A, Vector3i(s32(s + 0x18), s32(s + 0x1C), s32(s + 0x20)),
		0x400, -1, 5)
	for i in 3:
		w16(s + 0x38 + 2 * i, int(a[i]))
	w8(s + 7, 0)
	w16(s + 0x10, 0x32)


# An arrow (0x80056ebc; 0x50, 0x51, 0x53): still while on the string (+7).
# Then its height off where it left (+0x44) by vy t + 10 t t / 2, t the frames
# flown; asked where it lands (radius and height 0x14), and if not, half a
# step and a quarter of one along the level, at the height it was.
# @orig game:0x80056ebc effect_tick+0x600  status:verified -- tools/effects.py foe_check and volley_check against the game's own; the self-test this to it
func _tick_arrow(s: int) -> void:
	if u8(s + 7):
		return
	if s16(s + 0x46) == 0:
		out_words([0x7148, 0])          # its sound (4): sub_80015688's two words
		effect_sound(s, 4)              # 0x80056ee8
	var t := s16v(u16(s + 0x46) + 1)
	w16(s + 0x46, t)
	var y0 := s32(s + 0x1C)
	var vx := s16(s + 0x38)
	var vz := s16(s + 0x3C)
	var x := s32(s + 0x18)
	var z := s32(s + 0x20)
	var p := Vector3i(s32v(x + vx), s32v(s16(s + 0x44) + s16(s + 0x3A) * t + ((10 * t * t) >> 1)),
		s32v(z + vz))
	var hit := collide(p, 0x14, 0x14)
	if hit == 0:
		hit = collide(Vector3i(s32v(x + (vx >> 1)), y0, s32v(z + (vz >> 1))), 0x14, 0x14)
	if hit == 0:
		hit = collide(Vector3i(s32v(x + (vx >> 2)), y0, s32v(z + (vz >> 2))), 0x14, 0x14)
	_arrow_on(s, p, hit, y0)


# The other bow's arrow (0x80057098, 0x52): still while on the string. Going
# anywhere along the level (vx or vz above 0) it homes -- effect_seek, 0x12c
# at most, pulled 0xa (0x30 within 0x2000), turning 0x100, radius 0x14, 0x168
# high, the cones 0x800; then down 5 a frame faster every second frame, asked
# where it lands and half a step back.
# @orig game:0x80057098 effect_tick+0x7dc  status:verified -- tools/effects.py foe_check and volley_check against the game's own; the self-test this to it
func _tick_arrow52(s: int) -> void:
	if u8(s + 7):
		return
	if s16(s + 0x38) > 0 or s16(s + 0x3C) > 0:
		seek(0x12C, 0xA, 0x100, 0x14, 0x168, 0x2000, 0x30, 0x800)
	if s16(s + 0x46) == 0:
		out_words([0x7148, 0])
		effect_sound(s, 4)              # 0x80057114
	var t := s16v(u16(s + 0x46) + 1)
	w16(s + 0x46, t)
	var y0 := s32(s + 0x1C)
	var x := s32(s + 0x18)
	var z := s32(s + 0x20)
	var p := Vector3i(s32v(x + s16(s + 0x38)), s32v(s16(s + 0x3A) + y0 + 5 * (t >> 1)),
		s32v(z + s16(s + 0x3C)))
	var hit := collide(p, 0x14, 0x14)
	if hit == 0:
		hit = collide(Vector3i((p.x + x) >> 1, (p.y + y0) >> 1, (p.z + z) >> 1), 0x14, 0x14)
	_arrow_on(s, p, hit, y0)


# What both arrows do after their asks: on to the new place, a splash on
# water under it; meeting something, that struck (0x20000 its bit) and gone;
# else +0xa the layer, and the angles along its velocity -- the fall the
# change in height.
# @orig game:0x8005701c effect_tick+0x760  status:verified -- the falling arrow's tail; through foe_check and volley_check
# @orig game:0x800571e0 effect_tick+0x924  status:verified -- the homing arrow's, the same code twice
func _arrow_on(s: int, p: Vector3i, hit: int, y0: int) -> void:
	w32(s + 0x18, p.x)
	w32(s + 0x1C, p.y)
	w32(s + 0x20, p.z)
	_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)
	if hit != 0:
		_attack(s, hit | 0x20000)
		w8(s, 0xFF)
		return
	w8(s + 0xA, 2 if world.layer_offset != 0 else 1)
	var a := coll.vec_to_angles(s16(s + 0x38), s32v(p.y - y0), s16(s + 0x3C))
	w16(s + 0x28, int(a[0]))
	w16(s + 0x2A, int(a[1]))
	w16(s + 0x2C, 0)


# Haze (0x80058164): each thing it meets it strikes once (+0x44 the latch,
# cleared on a clear frame), and the tiles end it -- the wind cutter's way,
# with nothing turned and no splash.
# @orig game:0x80058164 effect_tick+0x18a8  status:verified -- tools/effects.py spell_hit_check against the game's own end to end; the self-test this to it
func _tick_haze(s: int) -> void:
	var hit := move(0xB4, 0, 0)
	if hit != 0:
		if hit & 0xF:
			w8(s, 0xFF)
		if u8(s + 0x44) == 0:
			_attack(s, hit)
			w8(s + 0x44, 1)
	else:
		w8(s + 0x44, 0)


# Shudom (0x800581b8): level through anything, the tiles ending it; at counts
# 12, 18, 24 ... (11 or more, a multiple of 6) a ring (0x5e) where it is,
# turned as the view was when it was cast (+0x46).
# @orig game:0x800581b8 effect_tick+0x18fc  status:verified -- tools/effects.py spell_hit_check against the game's own end to end; the self-test this to it
func _tick_shudom(s: int) -> void:
	if move(0xFA, 0x80000000, 0) & 0xF:
		w8(s, 0xFF)
	var n := s16(s + 0x44)
	if n >= 0xB and n % 6 == 0:
		spawn(0xA, 0x42, RING, m.slice(s + 0x18, s + 0x28), [null, s16(s + 0x46)], true)
	_spin(s)


# Walwind (0x80058248): level, striking whatever it meets every frame, the
# tiles ending it; at counts 20, 30, 40 ... (16 or more, a multiple of 10) a
# wave (0x59) falling from where it is.
# @orig game:0x80058248 effect_tick+0x198c  status:verified -- tools/effects.py spell_hit_check against the game's own end to end; the self-test this to it
func _tick_walwind(s: int) -> void:
	var hit := move(0xFA, 0x80000000, 0)
	if hit != 0:
		if hit & 0xF:
			w8(s, 0xFF)
		_attack(s, hit)
	var n := s16(s + 0x44)
	if n >= 0x10 and n % 10 == 0:
		var v := PackedByteArray()
		v.resize(8)
		v.encode_s16(2, 0x54)
		spawn(0xA, 0x42, WAVE, m.slice(s + 0x18, s + 0x28), [v], true)
	_spin(s)


# What shudom's and walwind's arms end with (0x800582f4): +0x44 counted,
# +0x14 turned 0x80.
# @orig game:0x800582f4 effect_tick+0x1a38  status:verified -- through shudom and walwind
func _spin(s: int) -> void:
	w16(s + 0x44, u16(s + 0x44) + 1)
	w16(s + 0x14, (u16(s + 0x14) + 0x80) & 0xFFF)


# Shudom's ring (0x80059adc): growing 0xc0 a frame; from 0x300 it strikes the
# creatures between 15/16 and 9/8 of it from its middle, 0x3e8 under it,
# mode 0x8002 from the yaw it was given; past 0xc80 gone.
# @orig game:0x80059adc effect_tick+0x3220  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, the creatures it strikes among them; the self-test this to it
func _tick_ring(s: int) -> void:
	w16(s + 0x34, u16(s + 0x34) + 0xC0)
	w16(s + 0x30, u16(s + 0x30) + 0xC0)
	var sc := s16(s + 0x30)
	if sc >= 0x300:
		strike([s32(s + 0x18), s32v(s32(s + 0x1C) + 0x3E8), s32(s + 0x20), s16(s + 0x2A)],
			(15 * sc) >> 4, (9 * sc) >> 3, 0x8002, 0x400, 0x1000)
	if s16(s + 0x30) >= 0xC81:
		w8(s, 0xFF)


# Walwind's wave (0x80058314): turning 0x140 a frame. Falling until the tiles
# stop it (+0x44 0; its sound, 0x27, then); up 0xa0 once (1); then growing
# 0x280 a frame (2), from 0x300 striking the creatures between 29/32 and
# 35/32 of it, mode 0x800 -- and gone past 0x36b0, striking once more as +0
# 0xff: the player too, and the creatures as nobody's spell, no experience.
# @orig game:0x80058314 effect_tick+0x1a58  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, the creatures it strikes among them; the self-test this to it
func _tick_wave(s: int) -> void:
	w16(s + 0x2A, u16(s + 0x2A) + 0x140)
	var n := s16(s + 0x44)
	if n == 0:
		if move(0xB4, 0x80000000, 0) & 0xF:
			w16(s + 0x44, u16(s + 0x44) + 1)
			effect_sound(s, 0x27)           # 0x80058388
	elif n == 1:
		w16(s + 0x44, u16(s + 0x44) + 1)
		w32(s + 0x1C, s32(s + 0x1C) - 0xA0)
	elif n == 2:
		w16(s + 0x30, u16(s + 0x30) + 0x280)
		w16(s + 0x34, u16(s + 0x34) + 0x280)
		var sc := s16(s + 0x30)
		if sc >= 0x36B1:
			w8(s, 0xFF)
		if sc >= 0x300:
			strike([s32(s + 0x18), s32v(s32(s + 0x1C) + 0x3E8), s32(s + 0x20), 0],
				(29 * sc) >> 5, (35 * sc) >> 5, 0x800, 0x400, 0x1000)


# sub_800537e8: what was hit, handed to actor_attack_player from 8
# velocities back, with 0x1388 and the caster's strength.
# @orig game:0x800537e8 sub_800537e8  status:verified -- through the fire ball, stone and wind cutter, spell_hit_check
func _attack(s: int, hit: int) -> void:
	var back := []
	for i in 3:
		back.append(s32(s + 0x18 + 4 * i) - (s16(s + 0x38 + 2 * i) << 3))
	_hand(s, hit, 0x1388, back)


# sub_800536f8: actor_attack_player(code, +0, the record, strength, the
# caster's strength, +6, the point -- null for none).
# @orig game:0x800536f8 sub_800536f8  status:verified -- through every spell's hit and bortecth's, spell_hit_check
func _hand(s: int, code: int, strength: int, point) -> void:
	world.attack_hit(code, u8(s), u8(s + 1), strength, magic_strength(s), u8(s + 6), point)


# Earth wave (0x80057c34, kinds 7 and 0x16): a ring growing +0x46 a frame;
# from 0x300 it strikes between four times its last size and four times its
# size less one, 0x3e8 under its point, mode 0x7d0, at +0x48 throughout;
# gone past +0x44. Cast with +0 0x43, it strikes the player too -- who stands
# at its middle, nearer than it reaches.
# @orig game:0x80057c34 effect_tick+0x1378  status:verified -- tools/effects.py spell_hit_check against the game's own end to end; the self-test this to it
func _tick_earth_wave(s: int) -> void:
	var v := u16(s + 0x30) + u16(s + 0x46)
	w16(s + 0x30, v)
	w16(s + 0x34, v)
	var sc := s16(s + 0x30)
	if sc >= 0x300:
		strike([s32(s + 0x18), s32v(s32(s + 0x1C) + 0x3E8), s32(s + 0x20), 0],
			(sc - s16(s + 0x46)) << 2, (sc << 2) - 1, 0x7D0, 0x1000, s16(s + 0x48))
	if s16(s + 0x44) < s16(s + 0x30):
		w8(s, 0xFF)


# Bortecth (0x80057cd0): its first frame asks collide_query for the creatures
# and objects within 0x400 of its point, its height its scale; a creature
# alone (the mask 0x10 exactly) is handed actor_attack_player with code
# 0x10010 -- the hit, and its +0x28 bit 0x800, the hold -- 0x1388 and no
# point. Then its child 0x65 with the creature's slot, or -1. It turns 0x1a4
# a frame.
# @orig game:0x80057cd0 effect_tick+0x1414  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, the hold and its end among it; the self-test this to it
func _tick_bortecth(s: int) -> void:
	if s16(s + 0x44) == 0:
		var mask: int = world.collide_query(s32(s + 0x18), s32(s + 0x1C), s32(s + 0x20), 0x400,
			s16(s + 0x30), 0x30)
		if mask == 0x10:
			_hand(s, 0x10010, 0x1388, null)
		w16(s + 0x44, u16(s + 0x44) + 1)
		spawn(0xA, 0, HOLD, m.slice(s + 0x18, s + 0x28), [null, int(world.collide_actor)], true)
		w16(s + 0x48, 0)
		w16(s + 0x4A, 0)
	w16(s + 0x2A, u16(s + 0x2A) + 0x1A4)


# Bortecth's hold (0x80057d74, kind 0x65): rising 0x1b8 a frame for 12
# frames; from count 48 sinking again and letting the creature go (its +0x28
# bit 0x800); from 12 to 47 a puff (0x6f) a frame, its velocity three rands
# over 0x7fff. It turns -0x190 a frame.
# @orig game:0x80057d74 effect_tick+0x14b8  status:verified -- tools/effects.py spell_hit_check against the game's own end to end; the self-test this to it
func _tick_hold(s: int) -> void:
	var n := s16(s + 0x44)
	if n < 0xC:
		w16(s + 0x32, u16(s + 0x32) + 0x1B8)
	if n >= 0x30:
		w16(s + 0x32, u16(s + 0x32) - 0x1B8)
		var c := s16(s + 0x46)
		if c != -1:
			world.release(c)
	if ((u16(s + 0x44) - 0xC) & 0xFFFFFFFF) < 0x24:
		var v := PackedByteArray()
		v.resize(8)
		v.encode_s16(0, _div7fff(int(world.rand()) << 9) - 0x100)
		v.encode_s16(2, _div7fff(-(int(world.rand()) << 8)))
		v.encode_s16(4, _div7fff(int(world.rand()) << 9) - 0x100)
		spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [v, 0x1000, -0x80, 5, 0xC, 0, 1, 0], true)
	w16(s + 0x44, u16(s + 0x44) + 1)
	w16(s + 0x2A, u16(s + 0x2A) - 0x190)


# Meteor's arm of effect_spawn (0x8005593c): put down where it is to land --
# +0x48 that y -- then moved to a point within 0x514 of it each way by two
# rands, unless collide_wrapper_actor finds that point blocked; from there
# 0x9d8 back in x and z and 0x4000 up, falling (0x64, 0x28a, 0x64).
# @orig game:0x8005593c effect_spawn+0x1cb8  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, the blocked point among them; the self-test this to it
func _spawn_meteor(s: int) -> void:
	var y := s32(s + 0x1C)
	w8(s + 8, 1)
	w8(s + 4, 0x80)
	w8(s + 2, 0xF)
	w8(s + 3, 0xF)
	w16(s + 0x10, 0x2D)
	w32(s + 0x48, y)
	var x := s32v(s32(s + 0x18) - 0x514 + ((int(world.rand()) * 2600) >> 15))
	var z := s32v(s32(s + 0x20) - 0x514 + ((int(world.rand()) * 2600) >> 15))
	if int(world.collide_wrapper(x, y, z, 0xA, 0xA)) != 0:
		x = s32(s + 0x18)
		z = s32(s + 0x20)
	w32(s + 0x18, x - 0x9D8)
	w16(s + 0x38, 0x64)
	w16(s + 0x3C, 0x64)
	w32(s + 0x1C, y - 0x4000)
	w16(s + 0x3A, 0x28A)
	for o in [0x34, 0x32, 0x30]:
		w16(s + o, 0x1000)
	w16(s + 0xE, 0x80)
	w32(s + 0x20, z - 0x9D8)                # and its sound (0x2d): _spawn_sound


# Meteor (0x8005b8f8): falling, turning 0x100 a frame, asking collide_query
# for the creatures, objects and player within 0xa; meeting none, the floor
# under it at +0x48 (collide_surface): above it, six puffs a frame behind it
# (its velocity / 8 times 6 down to 1, scales 0xb86 down by 0x15e); at or
# past it, set on it. Then the impact: what it met struck (sub_800537e8), a
# blast (0x5a) with its own +0 -- 0x640 at 0x64 a frame, scale 0x800 -- four
# puffs about it, and gone.
# @orig game:0x8005b8f8 effect_tick+0x503c  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, on the floor and on a creature; the self-test this to it
func _tick_meteor(s: int) -> void:
	for i in 3:
		w32(s + 0x18 + 4 * i, s32(s + 0x18 + 4 * i) + s16(s + 0x38 + 2 * i))
	w16(s + 0x2A, u16(s + 0x2A) + 0x100)
	var x := s32(s + 0x18)
	var z := s32(s + 0x20)
	var mask: int = world.collide_query(x, s32(s + 0x1C), z, 0xA, 0xA, 0xB0)
	if mask == 0:
		var surf: int = world.surface(x, s32(s + 0x48), z, 0, 0)
		if s32(s + 0x1C) < surf:
			var scale := 0xB86
			for k in range(5, -1, -1):
				var v := m.slice(s + 0x38, s + 0x40)
				for i in 3:
					v.encode_s16(2 * i, s16v((s16(s + 0x38 + 2 * i) >> 3) * (k + 1)))
				spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28),
					[v, scale, -0x80, 5, 0x1C, 0, 1, 2], true)
				scale -= 0x15E
			return
		w32(s + 0x1C, surf)
	var point := m.slice(s + 0x18, s + 0x28)
	_attack(s, mask)
	var v0 := PackedByteArray()
	v0.resize(8)
	v0.encode_s16(2, -0x20)
	spawn(0xA, u8(s), BLAST, point, [v0, 0x640, 0x64, 0x800], true)
	for _k in 4:
		var pt := m.slice(s + 0x18, s + 0x28)
		pt.encode_s32(0, s32v(pt.decode_s32(0) - 0x1F4 + ((int(world.rand()) * 1000) >> 15)))
		pt.encode_s32(8, s32v(pt.decode_s32(8) - 0x1F4 + ((int(world.rand()) * 1000) >> 15)))
		var v := PackedByteArray()
		v.resize(8)
		v.encode_s16(2, -0x168)
		spawn(0xA, 0, TRAIL, pt, [v, 0x4000, -0x80, 5, 0x1D, 0, 1, 2], true)
	w8(s, 0xFF)


# Meteor's blast (0x80059a28): earth wave's ring, its two sizes kept apart,
# turning 0x200 a frame. With meteor's +0 (0x43) it strikes the player too.
# @orig game:0x80059a28 effect_tick+0x316c  status:verified -- tools/effects.py spell_hit_check against the game's own end to end; the self-test this to it
func _tick_blast(s: int) -> void:
	w16(s + 0x30, u16(s + 0x30) + u16(s + 0x46))
	w16(s + 0x34, u16(s + 0x34) + u16(s + 0x46))
	var sc := s16(s + 0x30)
	if sc >= 0x300:
		strike([s32(s + 0x18), s32v(s32(s + 0x1C) + 0x3E8), s32(s + 0x20), 0],
			(sc - s16(s + 0x46)) << 2, (sc << 2) - 1, 0x7D0, 0x1000, s16(s + 0x48))
	if s16(s + 0x44) < s16(s + 0x30):
		w8(s, 0xFF)
	w16(s + 0x2A, u16(s + 0x2A) + 0x200)


# Tornado (0x80056ac4): effect_move at 0xb4 with no height and no turn; the
# tiles (the hit's low two bits) take the move back and free it, and what it
# meets it strikes once (sub_800537e8, +0x44 the latch a clear frame lifts).
# Then a strike about its point -- radius its scale x / 8, mode its height /
# 2, 0x640: in_range's asker's height -- with +0 as it stands, so a tornado
# that has just met a wall, its +0 0xff, strikes the player too. The point is
# offset by the three halfwords at effect_tick's sp+0x50, which the arm
# writes only after, with its puff's velocity: within a frame the tornado
# before it; the first of a frame reads what the frame's walking left there
# (collision.gd low), often 0 or a step's place in its cell, or near a
# creature -10268 along z, and then it strikes at nobody.
# A puff (0x6f) a frame, velocity three rands over 0x7fff; a splash in the
# water; it turns 0x15e a frame.
# @orig game:0x80056ac4 effect_tick+0x208  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, 126 of 126 runs; the self-test this to it. The first of a frame's by tools/worldframe.py, whose frames with a tornado up are held like the rest but where the words are not worked out (KFCollision.UNSAID)
func _tick_tornado(s: int) -> void:
	var hit := move(0xB4, 0, 0)
	if hit != 0:
		if hit & 3:
			undo(s)
			w8(s, 0xFF)
		if u8(s + 0x44) == 0:
			w8(s + 0x44, 1)
			_attack(s, hit)
	else:
		w8(s + 0x44, 0)
	strike(_off_point(s, 0x50), 0, s16(s + 0x30) >> 3, s16(s + 0x32) >> 1, 0x400, 0x1000)
	tick_frame.encode_s16(0x50, s16v(_div7fff(int(world.rand()) << 9) - 0x100))
	tick_frame.encode_s16(0x52, s16v(_div7fff(-(int(world.rand()) << 8))))
	tick_frame.encode_s16(0x54, s16v(_div7fff(int(world.rand()) << 9) - 0x100))
	spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0x50, 0x58), 0x270F,
		-0x80, 5, 0x16, 0, 1, 1], true)
	w16(s + 0x2A, u16(s + 0x2A) + 0x15E)
	_splash_one(s + 0x18, 0x2000, 0x2000, 0x1F4)


# The slot's point offset by the three halfwords at effect_tick's sp+`at`:
# what an arm that writes its puff's velocity there left, read before this
# arm writes its own.
# @port helper -- a strike point off a stack leftover, tornado's and fire wall's
func _off_point(s: int, at: int) -> Array:
	return [s32v(s32(s + 0x18) + tick_frame.decode_s16(at)),
		s32v(s32(s + 0x1C) + tick_frame.decode_s16(at + 2)),
		s32v(s32(s + 0x20) + tick_frame.decode_s16(at + 4)), 0]


# What the frame's creatures leave where effect_tick's frame has sp+0x170 and
# +0x174 (ai.gd move_vertical's `left`), of which a fire wall reads three
# halfwords for its strike's offset: the low half of the kind's record, 0x8018
# -- 32744 up -- and the low half of the creature's record or of the height it
# falls to. So while a creature is awake the frame's first fire wall strikes at
# nobody, and hurts by what it meets alone. Until 2026-12-25 it kept the last
# wall's own puff here, and struck about itself.
# @port helper -- the stack's leftover two words, held to the game's own by tools/worldframe.py's frames with fire walls in them
func stack_left(words: Array) -> void:
	left = words
	tick_frame.encode_u32(0x170, int(words[0]) & 0xFFFFFFFF)
	tick_frame.encode_u32(0x174, int(words[1]) & 0xFFFFFFFF)


# Fire wall (0x8005a070): effect_move at 0xb4 and the height's top bit --
# walls do not stop it -- a creature it meets struck every frame
# (sub_800537e8). Then a strike about its point, radius its scale x / 4, mode
# its height, the point offset by the halfwords at effect_tick's sp+0x170,
# which flash, fire storm and this arm write their puffs' velocities to --
# this one only after. Rising (+0x44 0) 0x1f4 a frame and 0x230 wider to
# 0x1069, standing three frames (1), sinking (2), gone under 0x64; turning
# 0x1f4 a frame. A puff (0x6f) a frame, rising 0x64 to 0xc8.
# @orig game:0x8005a070 effect_tick+0x37b4  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, 126 of 126 runs; the self-test this to it; the leftover a frame's first reader takes is the last creature's (stack_left), and with none awake the last writer's
func _tick_fire_wall(s: int) -> void:
	var hit := move(0xB4, 0x80000000, 0)
	if hit & 0x10:
		_attack(s, hit)
	strike(_off_point(s, 0x170), 0, s16(s + 0x30) >> 2, s16(s + 0x32), 0x400, 0x1000)
	match s16(s + 0x44):
		0:
			w16(s + 0x30, u16(s + 0x30) + 0x230)
			w16(s + 0x32, u16(s + 0x32) + 0x1F4)
			w16(s + 0x34, u16(s + 0x34) + 0x230)
			w16(s + 0x2A, u16(s + 0x2A) + 0x1F4)
			if s16(s + 0x32) >= 0x1069:
				w16(s + 0x46, 0)
				w16(s + 0x44, u16(s + 0x44) + 1)
		1:
			w16(s + 0x46, u16(s + 0x46) + 1)
			w16(s + 0x2A, u16(s + 0x2A) + 0x1F4)
			if s16(s + 0x46) >= 3:
				w16(s + 0x44, u16(s + 0x44) + 1)
		2:
			w16(s + 0x32, u16(s + 0x32) - 0x1F4)
			w16(s + 0x34, u16(s + 0x34) - 0x230)
			w16(s + 0x30, u16(s + 0x30) - 0x230)
			w16(s + 0x2A, u16(s + 0x2A) + 0x1F4)
			if s16(s + 0x32) < 0x64:
				w8(s, 0xFF)
	tick_frame.encode_s16(0x170, 0)
	tick_frame.encode_s16(0x172, s16v(-((100 * int(world.rand())) >> 15) - 0x64))
	tick_frame.encode_s16(0x174, 0)
	spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0x170, 0x178), 0x1000, 0,
		8, 0x1C, 2, 1, 2], true)


# Fire storm (0x80059db8): at a creature (+0x44 its slot) it homes on its
# middle, effect_home at most 0x1c2 a frame, slowing within 0x64; at the
# player (0xfe) on the eye, 0x1f4, within 0xbb8; with none (0xff) it falls,
# 0xa a frame more, through effect_move. Meeting anything: what collide_query
# last answered (collide_mask) struck, six puffs about it, splashes in the
# water, gone. Else, from its seventh frame, a puff a frame behind.
# @orig game:0x80059db8 effect_tick+0x34fc  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, 126 of 126 runs, at a creature, the player and none; the self-test this to it
func _tick_fire_storm(s: int) -> void:
	var t := u8(s + 0x44)
	var met := false
	if t == 0xFF:
		w16(s + 0x3A, u16(s + 0x3A) + 0xA)
		met = move(0xA, 0x80000000, 0) != 0
	else:
		var target: Array
		var most := 0x1C2
		var near := 0x64
		if t == 0xFE:
			target = [int(world.field("px")), s32v(int(world.field("py")) - 0x640),
				int(world.field("pz"))]
			most = 0x1F4
			near = 0xBB8
		else:
			target = world.actor_mid(t)
		out_words([0, 0xA, 0x80000000])
		met = home(target, most, 0x3C, near, 0, 0xA, 0x80000000) == -1
	if met:
		_attack(s, int(world.collide_mask))
		for _k in 6:
			tick_frame.encode_s16(0x170, ((400 * int(world.rand())) >> 15) - 0xC8)
			tick_frame.encode_s16(0x174, ((400 * int(world.rand())) >> 15) - 0xC8)
			tick_frame.encode_s16(0x172, ((400 * int(world.rand())) >> 15) - 0xC8)
			spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0x170, 0x178),
				0x1D4C, -0x2EE, 8, 0x16, 0xA, 1, 2], true)
		_splash(s + 0x18, 5, 0x400, 0x2000, 0x4000, 0x1000)
		w8(s, 0xFF)
		return
	if s16(s + 0x10) < 0x4A:
		for at in [0x170, 0x172, 0x174]:
			tick_frame.encode_s16(at, ((60 * int(world.rand())) >> 15) - 0x1E)
		spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [tick_frame.slice(0x170, 0x178),
			0x1000, -0x100, 0xD, 0x1C, 0xA, 1, 2], true)


# effect_home: from the point to the target, vec_length_3d; -2 when not past
# `reach`; within `near` the velocity to three quarters (fixed_madd(0, v,
# 0xc00)); then effect_steer along the direction, each axis << 12 over the
# length.
# @orig game:0x80055f74 effect_home  status:verified -- through fire storm, tools/effects.py spell_hit_check against the game's own
func home(target: Array, most: int, accel: int, near: int, reach: int, radius: int,
		height: int) -> int:
	var s := current
	var d := []
	for i in 3:
		d.append(s32v(int(target[i]) - s32(s + 0x18 + 4 * i)))
	var ln := coll.vec_length_3d(d[0], d[1], d[2])
	if not reach < ln:
		return -2
	if not near < ln:
		for o in [0x38, 0x3A, 0x3C]:
			w16(s + o, (s16(s + o) * 0xC00) >> 12)
	var dirv := []
	for i in 3:
		dirv.append(s16v(_trunc(s32v(int(d[i]) << 12), ln)))
	return steer(accel, most, radius, height, dirv)


# effect_steer: the velocity += vec_scale(accel, dir), cut to `most` when
# longer, the point moved; then effect_collide there -- -1 met, 0 not;
# nothing asked with a height of -1.
# @orig game:0x80055bd8 effect_steer  status:verified -- through fire storm, tools/effects.py spell_hit_check against the game's own
func steer(accel: int, most: int, radius: int, height: int, dirv: Array) -> int:
	var s := current
	accel = s16v(accel)
	for i in 3:
		var o := s + 0x38 + 2 * i
		w16(o, u16(o) + ((int(dirv[i]) * accel) >> 12))
	var v := [s16(s + 0x38), s16(s + 0x3A), s16(s + 0x3C)]
	var ln := coll.vec_length_3d(v[0], v[1], v[2])
	if most < ln:
		for i in 3:
			w16(s + 0x38 + 2 * i, _trunc(int(v[i]) * most, ln))
	for i in 3:
		w32(s + 0x18 + 4 * i, s32(s + 0x18 + 4 * i) + s16(s + 0x38 + 2 * i))
	if height == -1:
		return 0
	return -1 if collide(Vector3i(s32(s + 0x18), s32(s + 0x1C), s32(s + 0x20)), radius,
		height) != 0 else 0


# MIPS div, toward 0.
# @port helper -- division as the R3000 does it
static func _trunc(a: int, b: int) -> int:
	var q := absi(a) / absi(b)
	return -q if (a < 0) != (b < 0) else q


# The middle of creature `t`, as fire storm aims at it: its place, half its
# height (+0x1e) up.
# @port helper -- an actor's middle from actors.gd, the world's answer to fire storm
func actor_mid(t: int) -> Array:
	var an := get_node_or_null("../Actors")
	if an == null or an.get("actors") == null:
		return [0, 0, 0]
	var list: Array = an.get("actors")
	if t >= list.size() or list[t] == null:
		return [0, 0, 0]
	var a = list[t]
	return [int(a["px"]), s32v(int(a["py"]) - (int(a["height"]) >> 1)), int(a["pz"])]


# Flame (0x8005a39c), by +7. 0, flying: effect_move at 0xfa and the height's
# top bit, the head's clock (+0x14) 0x80 a frame; with a creature marked
# (+0x45 shots left of five) a fire ball from the head's vertex 0 at its
# middle, 0x320 a frame; else one time in sixteen a look for one within
# 0x61a8 (sub_8004d3c4, cones 0x320, noise 0x200), and one in thirty-two,
# within 0x7530, two breaths (0x6e, the empty arm) from vertices 0x2f and
# 0x32. Meeting anything or at the end of its life: splashes, a second flame
# (+0 | 3) set at +7 2 to burst three frames on, and it bursts -- +7 1,
# model 0x15, +0 | 3, effect_grow(0x4000, 0x800, 0x4b, 0x400, 0x8000) and a
# turn of 0x40 a frame, the player struck too. 2..4 count to 5, which bursts.
# @orig game:0x8005a39c effect_tick+0x3ae0  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, 126 of 126 runs; the self-test this to it
func _tick_flame(s: int) -> void:
	var ph := u8(s + 7)
	if ph == 0:
		var hit := move(0xFA, 0x80000000, 0)
		if hit != 0 or s16(s + 0x10) < 2:
			_splash(s + 0x18, 8, 0x190, 0x2000, 0x8000, 0x400)
			var c := spawn(0xA, u8(s) | 3, FLAME, m.slice(s + 0x18, s + 0x28),
				[null, m.slice(s + 0x28, s + 0x30)], true)
			if c >= 0:
				w8(c + 7, 2)
				effect_sound(s, 0x27)       # 0x8005a450
			_flame_burst(s)
			return
		w16(s + 0x14, (u16(s + 0x14) + 0x80) & 0xFFF)
		if u8(s + 0x45) != 0:
			var p := head(s, 0)
			for i in 3:
				tick_frame.encode_s32(0x1D0 + 4 * i, int(p[i]))
			var t: Array = world.actor_mid(u8(s + 0x44))
			for i in 3:
				tick_frame.encode_s32(0x1C0 + 4 * i, int(t[i]))
			var v := vec_toward(p, t, 0x320)
			for i in 3:
				tick_frame.encode_s16(0x1B8 + 2 * i, int(v[i]))
			spawn(0xA, u8(s), FIRE_BALL, tick_frame.slice(0x1D0, 0x1E0),
				[tick_frame.slice(0x1B8, 0x1C0)], true)
			w8(s + 0x45, u8(s + 0x45) - 1)
		elif int(world.rand()) < 0x800:
			var k := _look(s, 0x61A8)
			if k >= 0:
				w8(s + 0x44, k)
				w8(s + 0x45, 5)
		if int(world.rand()) < 0x400 and _look(s, 0x7530) >= 0:
			breath(s, 0x2F)
			breath(s, 0x32)
		return
	if ph == 1:
		_flame_grow(s)
	elif ph == 5:
		_flame_burst(s)
	else:
		w8(s + 7, ph + 1)


# Flame's burst (0x8005a458): +7 1, model 0x15, its scale 0, a life that
# does not run out, +0 | 3; then its growth.
# @orig game:0x8005a458 effect_tick+0x3b9c  status:verified -- through flame, the same runs
func _flame_burst(s: int) -> void:
	w8(s + 7, 1)
	w8(s + 3, 0x15)
	w8(s + 0xC, 0x34)
	for o in [0x34, 0x32, 0x30]:
		w16(s + o, 0)
	w16(s + 0x10, -1)
	w8(s, u8(s) | 3)
	_flame_grow(s)


# Flame's growth (0x8005a628): effect_grow(0x4000, 0x800, 0x4b, 0x400,
# 0x8000), then the mark's tail, a turn of 0x40.
# @orig game:0x8005a628 effect_tick+0x3d6c  status:verified -- through flame, the same runs
func _flame_grow(s: int) -> void:
	grow(0x4000, 0x800, 0x4B, 0x400, 0x8000)
	w16(s + 0x2A, u16(s + 0x2A) + 0x40)


# sub_8004d3c4 from the effect's point along its angles, cones 0x320, noise
# 0x200; the distance left at effect_tick's sp+0x1e0. The slot, or -1.
# @port helper -- flame's look for a creature, through the world
func _look(s: int, reach: int) -> int:
	out_words([0x320, 0x320, 0x801FBE00, 0x200])     # the last: effect_tick's sp+0x1e0, as the check runs it
	var r: Array = world.sight([s32(s + 0x18), s32(s + 0x1C), s32(s + 0x20)], s16(s + 0x2A),
		s16(s + 0x28), reach, 0x320, 0x320, 0x200)
	tick_frame.encode_s32(0x1E0, int(r[1]))
	return int(r[0])


# sub_8004d3c4 for an effect: the player's list of the awake creatures,
# a rand for each one in the cones. [slot or -1, distance].
# @port helper -- the creature in sight from an effect, from player.gd's sight
func sight(point: Array, yaw: int, pitch: int, reach: int, ycone: int, pcone: int,
		noise: int) -> Array:
	if player == null or not player.has_method("sight_list"):
		return [-1, -1]
	var r: Array = player.sight(coll, player.call("sight_list"), point, yaw, pitch, reach, ycone,
		pcone, noise, rand)
	return [int(r[0][0]) if r[0] != null else -1, int(r[1])]


# sub_80053af4 (through 0x80053a0c and model_vertex): vertex `vertex` of the
# effect's animated model -- model_table[+3 + 0x28], animation +4, clock
# +0x14 -- each axis by its scale, turned by its angles with the yaw a half
# turn on (vec_rotate), from its point.
# @orig game:0x80053af4 sub_80053af4  status:verified -- through flame's fire balls, tools/effects.py spell_hit_check against the game's own
# @orig game:0x80053a0c sub_80053a0c  status:verified -- the same
func head(s: int, vertex: int) -> Array:
	var r := _vertex_offset(s, vertex, [s16(s + 0x30), s16(s + 0x32), s16(s + 0x34)])
	return [s32v(int(r[0]) + s32(s + 0x18)), s32v(int(r[1]) + s32(s + 0x1C)),
		s32v(int(r[2]) + s32(s + 0x20))]


# @port helper -- sub_80053a0c's own result: the model vertex by `scale`,
# turned by the effect's angles, from the effect (without its point)
func _vertex_offset(s: int, vertex: int, scale: Array) -> Array:
	var key := BANK_KEY + u8(s + 3) + 0x28
	if not KFAnim.models.has(key):
		KFAnim.load_from("res://anim%02d.json" % (int(player.call("_level")) if player and
			player.has_method("_level") else 0))
	var vs := KFAnim.vertices(key, u8(s + 4), u16(s + 0x14)) if KFAnim.models.has(key) else []
	var v := [0, 0, 0]
	if vertex >= 0 and vertex < vs.size():
		var w: Vector3i = vs[vertex]
		v = [s16v((w.x * int(scale[0])) >> 12), s16v((w.y * int(scale[1])) >> 12),
			s16v((w.z * int(scale[2])) >> 12)]
	return KFWeapon.vec_rotate(coll, s16(s + 0x28), s16v(u16(s + 0x2A) + 0x800), s16(s + 0x2C), v)


# sub_800561d8: from vertex `vertex` of the head, the yaw jittered by
# (rand >> 7) - 0x80, effect_spawn(10, +0, 0x6e, ...) with a velocity of 0 --
# the empty arm, so the slot is set up and freed -- and +7 2 written in it.
# @orig game:0x800561d8 sub_800561d8  status:verified -- through flame, the same runs
func breath(s: int, vertex: int) -> void:
	var p := head(s, vertex)
	var pt := PackedByteArray()
	pt.resize(16)
	for i in 3:
		pt.encode_s32(4 * i, int(p[i]))
	var _jitter := int(world.rand())        # the yaw's, for angles the empty arm never reads
	var zero := PackedByteArray()
	zero.resize(8)
	var c := spawn(0xA, u8(s), BREATH, pt, [zero, zero])
	if c >= 0:
		w8(c + 7, 2)


# 0x80016044: from a to b, `speed` long -- each axis times the speed over
# vec_length_3d, toward 0.
# @orig game:0x80016044 sub_80016044  status:verified -- through flame's fire balls, tools/effects.py spell_hit_check against the game's own
func vec_toward(a: Array, b: Array, speed: int) -> Array:
	var d := []
	for i in 3:
		d.append(s32v(int(b[i]) - int(a[i])))
	var ln := coll.vec_length_3d(d[0], d[1], d[2])
	var out := []
	for i in 3:
		out.append(s16v(_trunc(s32v(int(d[i]) * speed), ln)))
	return out


# Orladin (0x80057fc0): a puff a frame where it was (its velocity three
# rands, +-0x10), then effect_move at 0xb4 with no height and no turn; the
# tiles end it. Meeting a creature (bit 0x10) -- and it goes on through, so a
# creature it is still inside is met again -- two bursts (0x58) where it is,
# with +0 0x43, sized 0 and 0x80, and sixteen rays (0x5b) 0x4b0 above,
# flying out at 360 a frame.
# @orig game:0x80057fc0 effect_tick+0x1704  status:verified -- tools/effects.py spell_hit_check against the game's own end to end, 126 of 126 runs; the self-test this to it
func _tick_orladin(s: int) -> void:
	var v := PackedByteArray()
	v.resize(8)
	for i in 3:
		v.encode_s16(2 * i, ((int(world.rand()) << 5) >> 15) - 0x10)
	spawn(0xA, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [v, 0x1A90, -0x3E8, 4, 0x25, 0, 1, 1], true)
	var hit := move(0xB4, 0, 0)
	if hit == 0:
		return
	if hit & 0xF:
		w8(s, 0xFF)
	if hit & 0x10 == 0:
		return
	var point := m.slice(s + 0x18, s + 0x28)
	spawn(0xA, 0x43, BURST, point, [null, 0, 1], true)
	spawn(0xA, 0x43, BURST, point, [null, 0x80, 1], true)
	effect_sound(s, 0x25)                                     # 0x800580c4
	var x := s32(s + 0x18)
	var y := s32v(s32(s + 0x1C) + 0x4B0)
	var z := s32(s + 0x20)
	for a in range(0, 0x1000, 0x100):
		var pt := PackedByteArray()
		pt.resize(16)
		pt.encode_s32(0, x)
		pt.encode_s32(4, y)
		pt.encode_s32(8, z)
		var vr := PackedByteArray()
		vr.resize(8)
		vr.encode_s16(0, s16v((45 * coll.game_sin(a)) >> 9))
		vr.encode_s16(4, s16v((45 * coll.game_cos(a)) >> 9))
		spawn(0xA, 0, RAY, pt, [vr], true)


# Orladin's burst (0x80059b84, kind 0x58): growing 0x80 a frame from its
# size, striking a shell four times it -- the player too, its +0 is 0x43 --
# gone at 0x600; then fire resist's mark's tail (0x8005b5fc), turning 0x40.
# @orig game:0x80059b84 effect_tick+0x32c8  status:verified -- tools/effects.py spell_hit_check against the game's own end to end; the self-test this to it
# @orig game:0x8005b5fc effect_tick+0x4d40  status:verified -- the turn of the tail it shares with fire resist's mark
func _tick_burst(s: int) -> void:
	grow(0x4000, 0x600, 0x80, 0x400, 0x8000)
	w16(s + 0x2A, u16(s + 0x2A) + 0x40)


# effect_grow: a sphere growing `step` a frame, its three scales alike; it
# strikes between mult times its last size and mult times its size less
# one, `mode` and `edge`, at 0x1000; gone at `limit`.
# @orig game:0x80056134 effect_grow  status:verified -- through orladin's burst, tools/effects.py spell_hit_check against the game's own
func grow(mult: int, limit: int, step: int, edge: int, mode: int) -> void:
	var s := current
	var v := (u16(s + 0x30) + step) & 0xFFFF
	for o in [0x30, 0x34, 0x32]:
		w16(s + o, v)
	var r := s32v(mult * s16(s + 0x30)) >> 12
	strike(point_at(s + 0x18), r - (s32v(mult * step) >> 12), r - 1, mode, edge, 0x1000)
	if s16(s + 0x30) >= limit:
		w8(s, 0xFF)


# Orladin's ray (0x8005b4b8, kind 0x5b): out by its velocity while its life
# is 10 or more, back by it and 0x200 taller after, flickering (+4 0x80 and
# 0x81). It strikes from a step ahead within its scale, mode 0x8000 -- but
# its +0 is 0, so it strikes nothing.
# @orig game:0x8005b4b8 effect_tick+0x4bfc  status:verified -- tools/effects.py spell_hit_check against the game's own end to end; the self-test this to it
func _tick_ray(s: int) -> void:
	var sign := 1 if s16(s + 0x10) >= 0xA else -1
	w32(s + 0x18, s32(s + 0x18) + sign * s16(s + 0x38))
	w32(s + 0x20, s32(s + 0x20) + sign * s16(s + 0x3C))
	if sign < 0:
		w16(s + 0x32, u16(s + 0x32) + 0x200)
	w8(s + 4, (u8(s + 0x10) & 1) - 0x80)
	strike([s32v(s32(s + 0x18) + s16(s + 0x38)), s32v(s32(s + 0x1C) + s16(s + 0x3A)),
		s32v(s32(s + 0x20) + s16(s + 0x3C)), 0], 0, s16(s + 0x30), 0x8000, 0x400, 0x1000)


# collide_wrapper_actor for an effect: the tiles alone at the radius and
# height asked, the mask.
# @orig game:0x80033d08 collide_wrapper_actor  status:verified -- through meteor's landing point, tools/effects.py spell_hit_check against the game's own (movement.query its model)
func collide_wrapper(x: int, y: int, z: int, r: int, h: int) -> int:
	if coll == null:
		return 0
	var keep_r := coll.radius
	var keep_b := coll.body
	coll.radius = r
	coll.body = h & 0x0FFFFFFF
	coll.flags = h & 0xF0000000
	coll.surfaces.clear()
	var q := coll.query(x, y, z)
	coll.flags = 0
	coll.radius = keep_r
	coll.body = keep_b
	surface18 = int(coll.surfaces.get(0x18, 100000))
	collision_surface = int(q["floor"])
	return int(q["mask"])


# collide_surface for an effect: the nearest surface under the point, its
# layer from a flat y - 0x500 (collision.gd surface).
# @port helper -- collision.gd surface at the radius and height an effect asks with
func surface(x: int, y: int, z: int, r: int, h: int) -> int:
	return int(surface_ceiling(x, y, z, r, h)[0])


# collide_surface, and the ceiling tile_collision leaves beside the surface
# (collision_ceiling, 0x801e6478), as a mark's pillar reads them; the water's
# plane it finds kept, as tile_collision keeps it (0x801e647c).
# @port helper -- collision.gd query from a flat y - 0x500, [surface, ceiling]
func surface_ceiling(x: int, y: int, z: int, r: int, h: int) -> Array:
	if coll == null:
		return [100000, -40000]
	var keep_r := coll.radius
	var keep_b := coll.body
	coll.radius = r
	coll.body = h
	coll.surfaces.clear()
	var q := coll.query(x, y, z, y - 0x500)
	coll.radius = keep_r
	coll.body = keep_b
	surface18 = int(coll.surfaces.get(0x18, 100000))
	collision_surface = int(q["floor"])
	return [int(q["floor"]), int(q["ceil"])]


# actor_spot_taken for an effect, from actors.gd.
# @port helper -- the creature standing in a column, the world's answer to dark slayer's second
func spot_taken(x: int, y: int, z: int, r: int, own: int) -> int:
	var an := get_node_or_null("../Actors")
	if an == null or not an.has_method("spot_taken"):
		return -1
	return int(an.call("spot_taken", x, y, z, r, own))


# Creature t's place as an arm copies it, the 16 bytes from its +0x2c (+0x38
# is 0 on every awake creature of the snapshots).
# @port helper -- an actor's place from actors.gd, 16 bytes
func actor_point(t: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(16)
	var an := get_node_or_null("../Actors")
	if an == null or an.get("actors") == null:
		return b
	var list: Array = an.get("actors")
	if t < 0 or t >= list.size() or list[t] == null:
		return b
	b.encode_s32(0, int(list[t]["px"]))
	b.encode_s32(4, int(list[t]["py"]))
	b.encode_s32(8, int(list[t]["pz"]))
	return b


# A creature's behaviour opcode (+0xe), as freeze asks after its hit.
# @port helper -- an actor's op from actors.gd
func actor_op(t: int) -> int:
	var a = _actor(t)
	return int(a.get("op", 0)) if a != null else 0


# @port helper -- an actor's x and z from actors.gd
func actor_xz(t: int) -> Array:
	var a = _actor(t)
	return [int(a["px"]), int(a["pz"])] if a != null else [0, 0]


# @port helper -- an actor's radius (+0x1c) and height (+0x1e) from actors.gd
func actor_size(t: int) -> Array:
	var a = _actor(t)
	return [int(a["radius"]), int(a["height"])] if a != null else [0, 0]


# sub_8004eee0 (creature t, out at tick_frame `off`): by its +0x28 & 3, 0
# its place; 1 its place plus its kind's mark (entity +0xc..+0x10); 2 that
# mark turned by its angles plus its place -- written at `off`, whose fourth
# word is the frame's; 3 the 16 bytes at address 2, here nothing.
# @orig game:0x8004eee0 sub_8004eee0  status:verified -- modes 0, 1 and 2, the mark turned by pitch, yaw and roll: tools/routines.py creature_point_cases, 200 of 200 of the game's own; the self-test; mode 3, which no kind has, answers zeros where the game answers address 2
func actor_target(t: int, off: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(16)
	var a = _actor(t)
	if a == null:
		return b
	var mode := int(a.get("eflags", 0)) & 3
	if mode == 0:
		b.encode_s32(0, int(a["px"]))
		b.encode_s32(4, int(a["py"]))
		b.encode_s32(8, int(a["pz"]))
		return b
	if mode == 3:
		return b
	var an := get_node_or_null("../Actors")
	var kd: Dictionary = an.get("kinds").get(int(a["kind"]), {}) if an else {}
	var mark: Array = kd.get("mark", [0, 0, 0])
	var v := mark_at(coll, mode, a, mark)
	for i in 3:
		tick_frame.encode_s32(off + 4 * i, int(v[i]))
	return tick_frame.slice(off, off + 16)


# @port helper -- sub_8004eee0's modes 1 and 2: the kind's mark, turned by the creature's angles for 2, on its place
static func mark_at(c: KFCollision, mode: int, a: Dictionary, mark: Array) -> Array:
	var v := [int(mark[0]), int(mark[1]), int(mark[2])]
	if mode == 2:
		v = KFWeapon.vec_rotate(c, int(a.get("pitch", 0)) & 0xFFFF,
			int(a["ry"]) & 0xFFFF, int(a.get("roll", 0)) & 0xFFFF, v)
	return [s32v(int(v[0]) + int(a["px"])), s32v(int(v[1]) + int(a["py"])), s32v(int(v[2]) + int(a["pz"]))]


# What kind 0x55 asks of the creature holding it (0x800572d0): nothing unless
# it is awake and in its volley (op 0x19); else its vertex's point off it, as
# actors.gd puts a volley's (actor_vertex_point), its clock and its angles --
# [x, y, z, clock, pitch, yaw].
# @port helper -- a creature's charge, from actors.gd: its vertex's point, its
# clock and its angles (+0x40 pitch, +0x42 yaw)
func charger(t: int, vertex: int) -> Array:
	var a = _actor(t)
	var an := get_node_or_null("../Actors")
	if a == null or an == null or int(a.get("st", 0)) != 1 or int(a.get("op", 0)) != 0x19:
		return []
	var w: Array = an.call("vertex_offset", a, vertex)
	return [int(w[0]), int(w[1]), int(w[2]), int(a["clock"]) & 0xFFFF,
		int(a.get("pitch", 0)) & 0xFFFF, int(a["ry"]) & 0xFFFF]


# An effect holding creature c (+0x28 bit 0x800, 0x8005a810).
# @port helper -- the hold handed to actors.gd
func hold(c: int) -> void:
	var an := get_node_or_null("../Actors")
	if an and an.has_method("hold"):
		an.call("hold", c)


# @port helper -- the creature in slot t, actors.gd's, or null
func _actor(t: int):
	var an := get_node_or_null("../Actors")
	if an == null or an.get("actors") == null:
		return null
	var list: Array = an.get("actors")
	if t < 0 or t >= list.size():
		return null
	return list[t]


# player_pos as an arm copies it, 16 bytes; the fourth word (0x801b25fc,
# which only save_restore writes) the field "pw".
# @port helper -- the player's place, 16 bytes
func player_point() -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(16)
	b.encode_s32(0, int(world.field("px")))
	b.encode_s32(4, int(world.field("py")))
	b.encode_s32(8, int(world.field("pz")))
	b.encode_s32(12, int(world.field("pw")))
	return b


# x / 0x7fff as the compiler builds it, toward 0.
# @port helper -- the division by 0x7fff (0x80010003 and a shift of 14) as plain integer division
static func _div7fff(x: int) -> int:
	var q := absi(x) / 0x7FFF
	return -q if x < 0 else q


# The creature a hold lets go: its +0x28 bit 0x800 cleared (0x80057dd0).
# @port helper -- 0x80057dd0's write, handed to actors.gd
func release(c: int) -> void:
	var an := get_node_or_null("../Actors")
	if an and an.has_method("release"):
		an.call("release", c)


# @port helper -- _splash_one_at at a point in the slots
func _splash_one(point: int, size: int, bob: int, depth: int) -> void:
	_splash_one_at([s32(point), s32(point + 4), s32(point + 8)], size, bob, depth)


# @port helper -- object_interpreter's falling thing crosses the water:
# fall_step's drop calls this with the point it is at (sub_80056268, 0x1000,
# 0x1770, 0x12c)
func fall_splash(p: Array) -> void:
	_splash_one_at(p, 0x1000, 0x1770, 0x12C)


# sub_80056268: one splash on the surface the last query found, when the
# point is within `depth` under it.
# @orig game:0x80056268 sub_80056268  status:verified -- through stone and wind cutter, and dark slayer's second at its column's foot
func _splash_one_at(p: Array, size: int, bob: int, depth: int) -> void:
	var y := int(p[1])
	var surf := int(world.field("s18"))
	if y < surf or surf + depth < y:
		return
	var pt := PackedByteArray()
	pt.resize(16)
	pt.encode_s32(0, int(p[0]))
	pt.encode_s32(4, surf)
	pt.encode_s32(8, int(p[2]))
	var vel := PackedByteArray()
	vel.resize(8)
	spawn(0xA, 0, SPLASH, pt, [vel, size, bob])


# sub_80056580: splashes on the water, when the point is within 0x1f4 under
# the surface the last query found (surface_plane_18): n of kind 0x70 on the
# surface, the first at the point and the rest within `spread` of it, each
# sized by random_spread(wobble) + 0x1000 -- `size` across, `bob` its rise.
# Their velocity is the stack's leftover in the game, nothing here.
# @orig game:0x80056580 sub_80056580  status:verified -- through the fire ball, tools/effects.py fire_world_check and fire_check
func _splash(point: int, n: int, spread: int, size: int, bob: int, wobble: int) -> int:
	var y := s32(point + 4)
	var surf := int(world.field("s18"))
	if y < surf or surf + 0x1F4 < y:
		return 0
	var dx := 0
	var dz := 0
	for i in n:
		var pt := PackedByteArray()
		pt.resize(16)
		pt.encode_s32(0, s32(point) + dx)
		pt.encode_s32(4, surf)
		pt.encode_s32(8, s32(point + 8) + dz)
		var r := KFCreatureAI.random_spread(wobble, Callable(world, "rand"))
		var v := r + 0x1000
		var vel := PackedByteArray()
		vel.resize(8)
		spawn(0xA, 0, SPLASH, pt, [vel, s32v(size * v) >> 12, s32v(bob * v) >> 12])
		dx = ((int(world.rand()) * spread) >> 14) - spread
		dz = ((int(world.rand()) * spread) >> 14) - spread
	return 1


# A splash (0x8005b598): eight frames, its height scale sin(phase << 8) times
# +0x44, then gone.
# @orig game:0x8005b598 effect_tick+0x4cdc  status:verified -- through the fire ball's splashes, the same runs
func _tick_splash(s: int) -> void:
	var ph := (u8(s + 7) + 1) & 0xFF
	w8(s + 7, ph)
	w16(s + 0x32, s32v(coll.game_sin(ph << 8) * s16(s + 0x44)) >> 12)
	if ph >= 8:
		w8(s, 0xFF)


# sub_80053624: a player's effect (+0 0x40) strikes with the mean of the
# working skills whose bit its spell's group (+5) has; any other with 5.
# @orig game:0x80053624 sub_80053624  status:verified -- through the fire ball's hits, the same 168 runs
func magic_strength(s: int) -> int:
	if (u8(s) & 0x40) == 0:
		return 5
	var rec: PackedByteArray = records.get(u8(s + 1), PackedByteArray())
	var group := int(rec[5]) if rec.size() > 5 else 0
	var n := 0
	var total := 0
	for k in range(4, -1, -1):
		if group & (1 << k):
			n += 1
			total += int(world.field("w%d" % k))
	return ((total & 0xFFFF) / n) & 0xFFFF if n > 0 else total & 0xFFFF


# What an effect's hit hands actor_attack_player (0x800533e8): code 0x80
# the player -- player_take_hit with the record's attacks and effect, the
# strength its scale -- 0x10 the creature collide_query met (actors.gd
# take_spell), whose practice and experience go to the player. A code with
# other bits does nothing.
# @orig game:0x800533e8 actor_attack_player  status:verified -- tools/effects.py fire_hit_check, 84 of 84 runs of the game's own end to end; the player's half through player_take_hit
func attack_hit(code: int, flags: int, kind: int, strength: int, stat: int, pct: int, back) -> void:
	var rec: PackedByteArray = records.get(kind, PackedByteArray())
	if rec.size() < 0x16:
		return
	var att := []
	for o in [6, 8, 0xA, 0xC, 0xE, 0x10, 0x12, 0x14]:
		att.append(rec.decode_u16(o))
	var lo := code & 0xFFF0FFFF
	var point = null if back == null else Vector3i(int(back[0]), int(back[1]), int(back[2]))
	if lo == 0x80:
		if player and player.has_method("take_effect"):
			player.call("take_effect", att, int(rec[4]), strength & 0xFFFF, pct, point)
		return
	if lo != 0x10 or collide_actor < 0:
		return
	var an := get_node_or_null("../Actors")
	if an == null or not an.has_method("take_spell"):
		return
	var out: Dictionary = an.call("take_spell", collide_actor, stat, att, strength, flags,
		point, code & 0xF0000)
	if not out.is_empty() and player and player.has_method("spell_struck"):
		player.call("spell_struck", out, kind)


# The game's live effects, byte for byte, while the port follows the emulator
# (ghost.gd): {slot: its 76 bytes}. A slot not sent is free.
# @port check -- the game's effects laid over the port's, for the comparison
func follow(live: Dictionary) -> void:
	for k in COUNT:
		var s := k * STRIDE
		if live.has(k):
			put(s, live[k])
		else:
			m[s] = 0xFF


# world_slide's second loop: every live slot not drawn with +8 & 0xc 0xc.
# @port helper -- world_slide's part in the effects, whose marker loot.gd _slide carries
func slide(dx: int, dz: int) -> void:
	for k in COUNT:
		var s := k * STRIDE
		if m[s] != 0xFF and m[s + 8] & 0xC != 0xC:
			w32(s + 0x18, s32(s + 0x18) + dx)
			w32(s + 0x20, s32(s + 0x20) + dz)


# A trap's strike (object_interpreter's .L200), which has no spell record:
# its row's +0x12..+0x14 the first three attacks and +0x15 the effect --
# actor_attack_player's list is three attacks, the effect, five more attacks,
# here 0 -- strength 0x1388, stat 5, the point. Every trap's effect has 0x40,
# the hard push, and level 18's two of 0x43 poison. Until 2026-12-25 the
# fourth was taken for an attack: too much damage, a weak push, no poison.
# The mask whole, as attack_hit's: the player and a creature at once strike
# neither.
# @port helper -- attack_hit's two halves, for what a trap hands actor_attack_player
func trap_hit(code: int, att: Array, pct: int, p: Array) -> void:
	var at := [int(att[0]), int(att[1]), int(att[2]), 0, 0, 0, 0, 0]
	var lo := code & 0xFFF0FFFF
	var point := Vector3i(int(p[0]), int(p[1]), int(p[2]))
	if lo == 0x80:
		if player and player.has_method("take_effect"):
			player.call("take_effect", at, int(att[3]), 0x1388, pct, point)
		return
	if lo != 0x10 or collide_actor < 0:
		return
	var an := get_node_or_null("../Actors")
	if an and an.has_method("take_spell"):
		an.call("take_spell", collide_actor, 5, at, 0x1388, 0x80, point, code & 0xF0000)


# The protecting spells' marks (0x8005b5e4, 0x8005b610, 0x8005b63c): gone
# when their timer is, else turned by 0x40, -0x100 or -0x40 a frame.
# @orig game:0x8005b5e4 effect_tick+0x4d28  status:verified -- kinds 0x1a, 0x1b, 0x1c; tools/effects.py magic_check, 126 of 126 runs of the game's own, which the self-test holds this to
func _mark(s: int, timer: String, turn: int) -> void:
	if KFWeapon.s16(int(world.field(timer))) == 0:
		w8(s, 0xFF)
	w16(s + 0x2A, u16(s + 0x2A) + turn)


# earth heal (0x8005b668): 0x50 HP, to the most, four frames before its end;
# every frame the lighting pulsed toward (0xe6, 0xc8, 0xa0), near 0, far
# 0x59d8 by sin(life << 8).
# @orig game:0x8005b668 effect_tick+0x4dac  status:verified -- the same runs
func _tick_earth_heal(s: int) -> void:
	if s16(s + 0x10) == 4:
		_heal(0x50)
	var k := coll.game_sin((s16(s + 0x10) << 8) & 0xFFFFFFFF)
	world.lighting([0xE6, 0xC8, 0xA0], 0, 0x59D8, s16v(k))


# antidote (0x8005b6d4): the poison gone twelve frames before its end; a
# sparkle every frame; the lighting toward (0xa0, 0xb4, 0xdc), far 0x4650.
# @orig game:0x8005b6d4 effect_tick+0x4e18  status:verified -- the same runs
func _tick_antidote(s: int) -> void:
	if s16(s + 0x10) == 0xC:
		world.set_field("poison", 0)
	_sparkle(1, 2)
	var k := coll.game_sin((s16(s + 0x10) << 7) & 0xFFFFFFFF)
	world.lighting([0xA0, 0xB4, 0xDC], 0, 0x4650, s16v(k))


# blessings (0x8005b7a4): 0xc8 HP and the cure of the curse, the darkness,
# the poison, the slowing and the paralysis (sub_8002aa54(7)) twelve frames
# before its end; three sparkles a frame; the lighting toward (0xf0, 0xf0,
# 0xa0), far 0x4650.
# @orig game:0x8005b7a4 effect_tick+0x4ee8  status:verified -- the same runs
func _tick_blessings(s: int) -> void:
	if s16(s + 0x10) == 0xC:
		_heal(0xC8)
		cure(world, 7)
	for i in 3:
		_sparkle(1, 1)
	var k := coll.game_sin((s16(s + 0x10) << 7) & 0xFFFFFFFF)
	world.lighting([0xF0, 0xF0, 0xA0], 0, 0x4650, s16v(k))


# @port helper -- HP up by n, to its most, as both healing arms do it
func _heal(n: int) -> void:
	var hp := (int(world.field("hp")) + n) & 0xFFFF
	if int(world.field("hp_max")) < hp:
		hp = int(world.field("hp_max"))
	world.set_field("hp", hp)


# A sparkle in front of the eye: a puff (0x6f) at (rand >> 5 - 0x200,
# rand >> 8 + 0xc8, 0x400), drawn by mode 0xe, its +0xa 1.
# @orig game:0x8005b6ec effect_tick+0x4e30  status:verified -- the same runs
func _sparkle(b: int, e: int) -> void:
	var x := (int(world.rand()) >> 5) - 0x200
	var y := (int(world.rand()) >> 8) + 0xC8
	var pt := PackedByteArray()
	pt.resize(16)
	pt.encode_s32(0, x)
	pt.encode_s32(4, y)
	pt.encode_s32(8, 0x400)
	var vel := PackedByteArray()
	vel.resize(8)
	var t := spawn(0xA, 0, TRAIL, pt, [vel, 0x2BC, -0x1E, 0xA, 0x26, -0xA, b, e], true)
	if t >= 0:
		w8(t + 0xA, 1)
		w8(t + 8, 0xE)


# sub_8002aa54 on `w`'s fields: bit 1 the curse and 2 the darkness -- the
# level cut to 0x40, the timer 0, so it ramps out -- either the poison, 1 or
# 4 the slowing cut to 0x40, 4 the paralysis.
# @orig game:0x8002aa54 sub_8002aa54  status:verified -- through blessings, the same runs
static func cure(w, mask: int) -> void:
	for p in [[1, "curse_lv", "curse_t"], [2, "dark_lv", "dark_t"]]:
		if mask & int(p[0]):
			if KFWeapon.s16(int(w.field(p[1]))) >= 0x41:
				w.set_field(p[1], 0x40)
			w.set_field(p[2], 0)
	if mask & 3:
		w.set_field("poison", 0)
	if mask & 5 and KFWeapon.s16(int(w.field("slow"))) >= 0x41:
		w.set_field("slow", 0x40)
	if mask & 4:
		w.set_field("paralysis", 0)


# The player's fields the effects read and write, by tools/effects.py's
# names, when this node is its own world.
# @port helper -- a player field by name
func field(name: String) -> int:
	if player == null:
		return 0
	match name:
		"hp": return int(player.get("hp"))
		"hp_max": return int(player.get("hp_max"))
		"poison": return int(player.get("poison"))
		"curse_lv": return int(player.get("curse")[0])
		"curse_t": return int(player.get("curse")[1])
		"dark_lv": return int(player.get("dark")[0])
		"dark_t": return int(player.get("dark")[1])
		"slow": return int(player.get("caps")["slow"])
		"paralysis": return int(player.get("caps")["paralysis"])
		"b56a": return int(player.get("bonus")[0])
		"b56c": return int(player.get("shielded"))
		"b56e": return int(player.get("bonus")[1])
		"px": return int(player.get("gx"))
		"py": return int(player.get("gy"))
		"pz": return int(player.get("gz"))
		"s18": return surface18
		"cs": return collision_surface
		"vp", "vr":                     # view_angles as the controller's end, or a teleport's arm, left them
			return int(player.get("seen")[0 if name == "vp" else 2]) if player.get("seen") is Array else 0
		"pw": return 0                  # 0x801b25fc: not kept by the port
		"vy": return int(player.get("seen")[1]) & 0xFFFF if player.get("seen") is Array else int(player.get("facing"))
		"pvx": return int(player.get("step").x)
		"pvy": return int(player.get("step").y)
		"pvz": return int(player.get("step").z)
		"w0", "w1", "w2", "w3", "w4":
			return int(player.get("working")[int(name.substr(1))])
	return 0


# @port helper -- and written
func set_field(name: String, v: int) -> void:
	if player == null:
		return
	match name:
		"hp": player.set("hp", v)
		"poison": player.set("poison", v)
		"curse_lv": player.get("curse")[0] = v
		"curse_t": player.get("curse")[1] = v
		"dark_lv": player.get("dark")[0] = v
		"dark_t": player.get("dark")[1] = v
		"slow": player.get("caps")["slow"] = v
		"paralysis": player.get("caps")["paralysis"] = v


# @port helper -- KFRand.rand, the game's one sequence, for the sparkles
func rand() -> int:
	return KFRand.rand()


# sub_8003456c from an effect: into the frame's tile_look there and then, one
# effect's after another's. Until 2026-12-26 the frame's last alone, by the
# world's shader.
# @port helper -- an effect's lighting, KFLightTable.blend's
func lighting(rgb: Array, near: int, far: int, k: int) -> void:
	if coll != null:
		coll.look = KFLightTable.blend(coll.look, rgb, near, far, k)


# A bolt (0x80058f3c, kinds 0x23 and 0x24): its strike within a scale of
# 0x200, its flight -- taken back and the slot freed when it meets the tiles,
# an object or the player -- and the puff it leaves.
# @orig game:0x80058f3c effect_tick+0x2680  status:verified -- kinds 0x23 and 0x24; through tools/effects.py, 189 of 189 runs of the game's own
func _tick_bolt(s: int) -> void:
	w8(s, 0x81)
	strike(point_at(s + 0x18), 0, s16(s + 0x30) >> 3, 0x8000, 0x400, 0x1000)
	w8(s, 0x81)
	if move(0x64, 0xC8, 0) != 0:
		undo(s)
		w8(s, 0xFF)
	_puff(s, 1, 3)


# A bolt that bobs (0x80058a2c, kind 0x1f): its height speed +0x46 runs by 10
# a frame up or down as +0x44 says, turning at -0x45 and 0x46; it strikes
# within a scale of 0x180, meets the tiles alone -- and is freed there where it
# stands -- and leaves a puff.
# @orig game:0x80058a2c effect_tick+0x2170  status:verified -- kind 0x1f; through tools/effects.py, 189 of 189 runs of the game's own
func _tick_bob(s: int) -> void:
	w8(s, 0x81)
	w16(s + 0x46, u16(s + 0x46) + (0xA if s16(s + 0x44) != 0 else -0xA))
	w32(s + 0x1C, s32(s + 0x1C) + s16(s + 0x46))
	if s16(s + 0x46) < -0x45 and s16(s + 0x44) == 0:
		w16(s + 0x44, 1)
	if s16(s + 0x46) >= 0x46 and s16(s + 0x44) == 1:
		w16(s + 0x44, 0)
	strike(point_at(s + 0x18), 0, s16(s + 0x30) >> 4, 0x8000, 0x400, 0x1000)
	w8(s, 0x84)
	if move(0x64, 0xC8, 0) != 0:
		w8(s, 0xFF)
	_puff(s, 2, 5)


# A dart (0x80058bb4, kind 0x22): its strike within a scale of 0x180, its
# flight against the tiles alone -- taken back and freed when it meets them --
# and a puff.
# @orig game:0x80058bb4 effect_tick+0x22f8  status:verified -- kind 0x22; through tools/effects.py, 189 of 189 runs of the game's own
func _tick_dart(s: int) -> void:
	w8(s, 0x81)
	strike(point_at(s + 0x18), 0, s16(s + 0x30) >> 4, 0x8000, 0x400, 0x1000)
	w8(s, 0x84)
	if move(0x64, 0xC8, 0) != 0:
		undo(s)
		w8(s, 0xFF)
	_puff(s, 1, 4)


# The puff a bolt leaves at its point (kind 0x6f): two fifths of its velocity
# and effect_spawn(10, 0, 0x6f, point, v, 0xe10, -0x80, 5, 0x16, 0, b, e) --
# +9 is b | 4 and +0xe e << 6. The velocity's fourth halfword is the stack's
# leftover in the game; here it is 0.
# @port helper -- the trail's spawn the bolts' arms share, with their two last arguments
func _puff(s: int, b: int, e: int) -> void:
	var v := PackedByteArray()
	v.resize(8)
	for i in 3:
		v.encode_s16(2 * i, div5(2 * s16(s + 0x38 + 2 * i)))
	spawn(10, 0, TRAIL, m.slice(s + 0x18, s + 0x28), [v] + TRAIL_ARGS.slice(0, 5) + [b, e], true)


# A spore (0x80056de8): it swells for +0x44 frames, rises and then sinks,
# strikes with its whole x scale, and goes when it meets the tiles.
# @orig game:0x80056de8 effect_tick+0x52c  status:verified -- tools/effects.py: 118 of 118 frames of the recorded spores, and the game's own over the snapshots
func _tick_spore(s: int) -> void:
	if s16(s + 0x44) != 0:
		w16(s + 0x44, u16(s + 0x44) - 1)
		w16(s + 0x30, u16(s + 0x30) + GROW)
		w16(s + 0x34, u16(s + 0x34) + GROW)
	if s16(s + 0x32) < 0x1000:
		w16(s + 0x32, s16(s + 0x32) + GROW)
	w32(s + 0x1C, s32(s + 0x1C) + (-RISE if s16(s + 0x10) >= TURN else SINK))
	w8(s, 0x81)
	strike(point_at(s + 0x18), 0, s16(s + 0x30), 0x8000, 0x400, 0x1000)
	w8(s, 0x84)
	if move(0x64, 0xC8, 0) != 0:
		w8(s, 0xFF)


# A puff (0x8005b45c): the vertical speed by +0x46, the place by the speed,
# the three scales by +0x44.
# @orig game:0x8005b45c effect_tick+0x4ba0  status:verified -- kind 0x6f; through tools/effects.py, 189 of 189 runs of the game's own
func _tick_puff(s: int) -> void:
	var vy := (u16(s + 0x3A) + u16(s + 0x46)) & 0xFFFF
	w32(s + 0x18, s32(s + 0x18) + s16(s + 0x38))
	w16(s + 0x3A, vy)
	w32(s + 0x20, s32(s + 0x20) + s16(s + 0x3C))
	var sc := u16(s + 0x30) + u16(s + 0x44)
	for o in [0x30, 0x34, 0x32]:
		w16(s + o, sc)
	w32(s + 0x1C, s32(s + 0x1C) + s16(s + 0x3A))


# @orig game:0x80056800 sub_80056800  status:verified -- the move taken back; the same runs
func undo(s: int) -> void:
	for i in 3:
		w32(s + 0x18 + 4 * i, s32(s + 0x18 + 4 * i) - s16(s + 0x38 + 2 * i))


# effect_strike: bit 1 of +0 strikes the player through effect_hurt_player
# with the kind's spell_table record -- three attacks, the effect byte, five
# more; bit 2 the creatures (0x8004ceac, strike_creatures) with all eight, the
# caster's strength and the flags +0 & 0xc0 and 0x20. `p` the point's four
# words, the fourth the bearing mode 0x8002 turns from.
# @orig game:0x80053850 effect_strike  status:verified -- the player's half 3964 of 3964 calls handed what the game hands them; the creatures' through tools/effects.py spell_hit_check, shudom's and walwind's against the game's own
func strike(p: Array, a1: int, radius: int, mode: int, edge: int, scale: int) -> void:
	var s := current
	var rec: PackedByteArray = records.get(u8(s + 1), PackedByteArray())
	var r := func(o: int) -> int: return rec.decode_u16(o) if rec.size() >= o + 2 else 0
	if u8(s) & 1:
		world.hurt_player(Vector3i(int(p[0]), int(p[1]), int(p[2])), a1, radius,
			mode, edge & 0xFFFF, [r.call(6), r.call(8), r.call(0xA)],
			int(rec[4]) if rec.size() > 4 else 0,
			[r.call(0xC), r.call(0xE), r.call(0x10), r.call(0x12), r.call(0x14)],
			scale & 0xFFFF, u8(s + 6))
	if u8(s) & 2:
		var att := []
		for o in [6, 8, 0xA, 0xC, 0xE, 0x10, 0x12, 0x14]:
			att.append(r.call(o))
		world.strike_creatures(p, a1, radius, mode, edge & 0xFFFF, magic_strength(s) & 0xFFFF,
			att, scale & 0xFFFF, (u8(s) & 0xC0) | 0x20, u8(s + 1))


# @port helper -- a slot's point, its four words, as effect_strike is handed it
func point_at(o: int) -> Array:
	return [s32(o), s32(o + 4), s32(o + 8), s32(o + 12)]


# effect_strike's creature half handed to the creatures (actors.gd
# strike_area, 0x8004ceac); each hit's practice -- with the effect's own
# record, `kind` -- and experience to the player.
# @port helper -- the creatures' strike, from the effect to actors.gd and its leavings to the player
func strike_creatures(p: Array, near: int, radius: int, mode: int, edge: int, stat: int,
		att: Array, scale: int, flags: int, kind: int) -> void:
	var an := get_node_or_null("../Actors")
	if an == null or not an.has_method("strike_area"):
		return
	var outs: Array = an.call("strike_area", p, near, radius, mode, edge, stat, att, scale, flags)
	if player and player.has_method("spell_struck"):
		for out in outs:
			player.call("spell_struck", out, kind)


# effect_collide: a grace count first; then collide_query at the point, its y
# plus half the height, with the flags +0 & 7 chooses -- 0 answers 1 and
# 5..7 answer 4 without asking.
# @orig game:0x80053310 effect_collide  status:verified -- through effect_move, the same 189 runs
func collide(p: Vector3i, radius: int, height: int) -> int:
	var s := current
	var g := u8(s + 0xB)
	if g != 0:
		w8(s + 0xB, g - 1)
		return 0
	var f := u8(s) & 7
	if not QUERY.has(f):
		return 1 if f == 0 else 4
	return world.collide_query(p.x, p.y + ((height & 0xFFF) >> 1), p.z, radius, height, QUERY[f])


# effect_move: the velocity added, effect_collide there and, with +0xd, half a
# step back too; +0xa the layer the tiles were asked in, +0x2c turned by spin.
# @orig game:0x800566d4 effect_move  status:verified -- the same 189 runs
func move(radius: int, height: int, spin: int) -> int:
	var s := current
	for i in 3:
		w32(s + 0x18 + 4 * i, s32(s + 0x18 + 4 * i) + s16(s + 0x38 + 2 * i))
	var p := Vector3i(s32(s + 0x18), s32(s + 0x1C), s32(s + 0x20))
	var hit := collide(p, radius, height)
	if u8(s + 0xD) != 0 and hit == 0:
		hit = collide(Vector3i(p.x - (s16(s + 0x38) >> 1), p.y - (s16(s + 0x3A) >> 1),
			p.z - (s16(s + 0x3C) >> 1)), radius, height)
	w8(s + 0xA, 2 if world.layer_offset != 0 else 1)
	w16(s + 0x2C, (u16(s + 0x2C) - spin) & 0xFFF)
	return hit


# --- the world the effects meet -------------------------------------------

# collide_query for an effect: the tiles (the radius and the height the
# effect asks with), and where the cell is marked occupied, the objects and
# the player. The occupancy here is the objects' marks (coll.occ) and the
# player's own: player_controller unmarks and marks again every frame through
# grid_mark (0x80033c4c) of radius 0x320, and the creatures' by where they
# stand (KFCollision.marks: the radius and 0x800 more each way). Until
# 2026-12-25 the player's were taken without the 0x800, so an effect across
# a cell's edge, a step from the player, did not strike.
# @orig game:0x80033f38 collide_query  status:verified -- tools/routines.py world_query_cases, 1200 of 1200 calls of the game's own on eight levels with every flag word the effects, the traps and the doors hand it (none has 2, the fence): the mask, the surface, the layer and collide_actor; the self-test this to it
func collide_query(x: int, y: int, z: int, r: int, h: int, flags: int) -> int:
	if coll == null:
		return 0
	var mask := 0
	var inside := x >= 0 and x <= 0x27FFF and z >= 0 and z <= 0x27FFF
	if flags & 1:
		var keep_r := coll.radius
		var keep_b := coll.body
		coll.radius = r
		coll.body = h & 0x0FFFFFFF          # tile_collision's mask: the top bits are flags
		coll.flags = h & 0xF0000000
		coll.surfaces.clear()
		var q := coll.query(x, y, z)
		coll.flags = 0
		coll.radius = keep_r
		coll.body = keep_b
		surface18 = int(coll.surfaces.get(0x18, 100000))   # seeded 100000 (0x8003265c)
		collision_surface = int(q["floor"])
		mask = int(q["mask"])
	if not inside:
		return _kept(mask)
	var cx := x >> 11
	var cz := z >> 11
	var marked := 0
	if player:
		var px := int(player.get("gx"))
		var pz := int(player.get("gz"))
		marked = 1 if KFCollision.marks(px, pz, 0x320, cx, cz) else 0
	var an := get_node_or_null("../Actors")
	if (marked == 0 or not coll.drift.is_empty()) and an and an.has_method("marks_cell"):
		marked += int(an.call("marks_cell", cx, cz))
	collide_actor = -1
	if coll.count(cx, cz, marked) == 0:
		return _kept(mask)
	if flags & 0x10 and an and an.has_method("spot_taken"):
		collide_actor = int(an.call("spot_taken", x, y, z, r, h & 0x0FFFFFFF))
		if collide_actor != -1:
			mask |= 0x10
	elif flags & 0x40 and an and an.has_method("in_range_of"):
		# who it was is not kept: collide_actor is written over with -1 (0x800340b0)
		if int(an.call("in_range_of", x, y, z, r, h & 0x0FFFFFFF)) != -1:
			mask |= 0x10
	if flags & 0x20:
		var keep_r := coll.radius
		var keep_b := coll.body
		coll.radius = r
		coll.body = h & 0x0FFFFFFF
		var o := coll.object_collide(x, y, z)
		coll.radius = keep_r
		coll.body = keep_b
		if o != -1:
			mask |= 0x20
	if flags & 0x80 and player:
		if coll.in_range(int(player.get("gx")), int(player.get("gy")), int(player.get("gz")),
				x, y, z, r + 0x320, 0x6A4, h & 0x0FFFFFFF) != -1:
			mask |= 0x80
	return _kept(mask)


# collide_query's end: the answer kept at collide_mask before it is returned.
# @orig game:0x80034144 collide_query+0x20c  status:verified -- through fire storm's burst, which strikes with it; tools/effects.py spell_hit_check against the game's own
func _kept(mask: int) -> int:
	collide_mask = mask
	return mask


# effect_hurt_player: the player within the radius of the point, not nearer
# than a1, and the scale falling from `scale` to `edge` at the rim; then
# player_take_hit.
# @orig game:0x8002b114 effect_hurt_player  status:verified -- 118 of 118 strikes of bp26, scale and all; the bolts' through the same arithmetic; walwind's wave's mode 0x800 through tools/effects.py spell_hit_check
func hurt_player(p: Vector3i, a1: int, radius: int, mode: int, edge: int, attacks: Array,
		effect: int, more: Array, scale: int, pct: int) -> void:
	if player == null or not player.has_method("take_effect"):
		return
	var t := Vector3i(int(player.get("gx")), int(player.get("gy")), int(player.get("gz")))
	var hit := strike_scale(p, radius, t, edge, scale, a1, mode)
	if hit < 0:
		return
	player.call("take_effect", attacks + more, effect, hit, pct, p)


# How far the player is for effect_hurt_player, by the mode: 0x8000
# in_range_3d to the player's middle (0x6a4 / 2 up, radius 0x320); 0x8001 the
# same, a point above the player's top missing; any other in_range
# (0x8002b8d8) with the player's height and the mode as the asker's. Then the
# falloff: -1 a miss, else the scale handed on.
# @orig game:0x8002b1a4 effect_hurt_player+0x90  status:verified -- the distance by the mode; 118 strikes of bp26 (0x8000), walwind's wave (0x800) through tools/effects.py spell_hit_check
# @orig game:0x8002b8d8 sub_8002b8d8  status:verified -- in_range from the player, its height 0x6a4; through spell_hit_check
func strike_scale(p: Vector3i, radius: int, t: Vector3i, edge := EDGE, scale := 0x1000,
		near := 0, mode := 0x8000) -> int:
	var d: int
	if mode == 0x8001 and p.y < t.y - BODY:
		d = KFCollision.FAR
	elif mode == 0x8000 or mode == 0x8001:
		d = coll.in_range_3d(p, radius, t, OWN, BODY)
	else:
		d = coll.in_range(t.x, t.y, t.z, p.x, p.y, p.z, radius, BODY, mode)
		if d == -1:
			d = KFCollision.FAR
	return KFDamage.falloff(d, near, radius, edge, scale)


# --- what a volley throws -------------------------------------------------

# effect_aim: the bearing from the point to the target's eye (0x640 above
# its feet), its yaw pulled towards the creature's facing (+0x42) the further
# off it is -- wholly past `spread` -- and its pitch by its own distance from
# the creature's (+0x40); a velocity of `speed` along it. With more than one
# pass, each but the last moves the target to the player's place plus the
# player's last step (0x801b2600) times the distance from the point over the
# speed (vec_madd_s16), and aims again. [velocity x, y, z, the yaw].
# @orig game:0x8004f1d0 effect_aim  status:verified -- 600 of 600 random cases of the game's own as tools/effects.py aim, which the self-test holds this to; the passes through kind 0x55's throw, foe_check
func aim(apitch: int, ayaw: int, target: Vector3i, speed: int, point: Vector3i,
		spread := 0x400, pitch := -1, passes := 1) -> Array:
	var tg := target
	while true:
		var ang := coll.vec_to_angles(tg.x - point.x, tg.y - (point.y + 0x640), tg.z - point.z)
		if volleying:                        # on the stack, and then direction_from_angles' return and its matrix
			coll.arctan_leaves(-0x38)
			KFCollision.low[0] = 0x80016854
			KFCollision.low[1] = KFCollision.UNSAID
		var d: int = (int(ang[1]) - ayaw) & 0xFFF
		if d >= 0x800:
			d = 0x1000 - d
		var t: int = (d << 12) / spread
		if t > 0x1000:
			t = 0x1000
		ang[1] = s16v(KFCreatureAI.angle_lerp(int(ang[1]), ayaw, t))
		if pitch == -1:
			d = (int(ang[0]) - apitch) & 0xFFF
			if d >= 0x800:
				d = 0x1000 - d
			ang[0] = s16v(KFCreatureAI.angle_lerp(int(ang[0]), apitch, d))
		else:
			ang[0] = s16v(pitch)
		var v := coll.direction_from_angles(int(ang[0]), int(ang[1]))
		var sp := s16v(speed)
		passes -= 1
		if passes == 0:
			return [s16v((v[0] * sp) >> 12), s16v((v[1] * sp) >> 12), s16v((v[2] * sp) >> 12), ang[1]]
		var k := _trunc(coll.vec_length_3d(s32v(point.x - tg.x), s32v(point.y - tg.y),
			s32v(point.z - tg.z)), speed)
		tg = KFCreatureAI.vec_madd_s16(target, Vector3i(int(world.field("pvx")),
			int(world.field("pvy")), int(world.field("pvz"))), k)
	return []


# @port helper -- sign-extended halfword
static func s16v(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v & 0x8000 else v


# actor_animation_effects' arms after the point (0x8004f5b8 on), by the
# record's +0xc -- the arm, the effect's kind but for a few: [the speed
# effect_aim is handed, effect_spawn's a1, the kind or -1 for the arm's own,
# what follows the velocity ("angles" the creature's), the byte written at +0xb
# of the slot it gets or -1].
const VOLLEY := {
	0x00: [0x1F4, 0x83, -1, [], 3], 0x56: [0x1F4, 0x83, -1, [], 3], 0x66: [0x1F4, 0x83, -1, [], 3],
	0x26: [0, 0x81, -1, [], 0], 0x0D: [0x2A8, 0x83, -1, [], -1],
	0x2A: [0x258, 0x83, -1, ["angles"], -1], 0x2C: [0x1A4, 0x83, -1, [], -1],
	0x35: [0x12C, 0x81, -1, [], -1], 0x31: [0x258, 0x83, -1, [], -1],
	0x44: [0x226, 0x83, 0x7C, [], -1], 0x45: [0x2BC, 0x83, 0x7B, [], -1],
	0x02: [0x190, 0x83, -1, [0xFE, 2], -1], 0x57: [0x190, 0x83, -1, [0xFE, 2], -1],
	0x2E: [0x3C0, 0x83, 0x64, [], -1], 0x64: [0x3C0, 0x83, -1, [], -1],
	0x2F: [0x1A4, 0x83, -1, [], -1], 0x30: [0x1E0, 0x83, -1, [], -1],
	0x06: [0x12C, 0x83, -1, [], -1], 0x33: [0x12C, 0x83, -1, [], -1], 0x34: [0x12C, 0x83, -1, [], -1],
	0x1F: [0x12C, 0x83, -1, ["angles"], -1], 0x20: [0x12C, 0x83, -1, ["angles"], -1],
	0x21: [0x12C, 0x83, -1, ["angles"], -1], 0x22: [0x12C, 0x83, -1, ["angles"], -1],
	0x23: [0x12C, 0x83, -1, ["angles"], -1], 0x24: [0x12C, 0x83, -1, ["angles"], -1],
	0x25: [0x12C, 0x83, -1, ["angles"], -1],
}
var volley_left := PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0])   # the routine's sp+0x70: the last aim's velocity


# What a creature's volley throws from `point` (x y z, the fourth word `w4`,
# its frame's): each arm aims at the player's eye (effect_aim, one pass, the
# spread 0x400) and spawns -- fire balls with their grace 3, two tornados
# with no view, lightning with its level frames off the distance, four haze
# numbered, four of 0x32, Seath's bolt one step out along the bearing to the
# eye, earth wave handed the routine's leftover velocity, 0x28 along the
# creature's own angles, flash at the eye -- and 0x27 sets the creature's
# +0x28 bit 0x100 while the player is paralysed (actors.gd does). `angles`
# the creature's +0x40..+0x44; `aim_at_point`, for an 0x8004 entry, what
# it aims at instead of the player. True when the arm is here.
# @orig game:0x8004f5b8 actor_animation_effects+0x1a4  status:verified -- the arms after the point; tools/effects.py volley_check, 2772 of 2772 volleys of the game's own, every slot and creature, the lobbed 0x50 and 0x53 and the held 0x55 among them; the self-test this to it; 0x76 (a creature made in one of the last ten slots, sub_8004b524) not here, which no creature on the disc fires
func volley_fire(arm: int, pct: int, point: Vector3i, angles: Array, w4 := 0, who := -1,
		vertex := -1, word := 0, aim_at_point = null) -> bool:
	var ap := int(angles[0])
	var ay := int(angles[1])
	var target := Vector3i(int(world.field("px")), int(world.field("py")), int(world.field("pz")))
	if aim_at_point != null:          # an 0x8004 entry's: the routine's $s3 off the limb (actors.gd limb_point)
		target = aim_at_point
	var pt := PackedByteArray()
	pt.resize(16)
	pt.encode_s32(0, point.x)
	pt.encode_s32(4, point.y)
	pt.encode_s32(8, point.z)
	pt.encode_s32(12, w4)
	var ang := PackedByteArray()
	ang.resize(8)
	for i in 3:
		ang.encode_s16(2 * i, int(angles[i]) if angles.size() > i else 0)
	var aim_at := func(speed: int, pitch: int) -> PackedByteArray:
		var a := aim(ap, ay, target, speed, point, 0x400, pitch)
		for i in 3:
			volley_left.encode_s16(2 * i, int(a[i]))
		return volley_left.duplicate()
	if VOLLEY.has(arm):
		var row: Array = VOLLEY[arm]
		if int(row[4]) == 3:              # 0x8004f5cc: the fire ball's own, sound_cue_at(0x31, the point); silent here until 2026-12-26
			heard.append(["cue", 0x31, point.x, point.y, point.z])
			if is_inside_tree():
				_heard()
		var args := [aim_at.call(int(row[0]), -1)]
		for v in row[3]:
			args.append(ang if str(v) == "angles" else v)
		var s := spawn(pct & 0xFF, int(row[1]), arm if int(row[2]) < 0 else int(row[2]), pt, args)
		if s >= 0 and int(row[4]) >= 0:
			w8(s + 0xB, int(row[4]))
		return true
	match arm:
		0x27:                               # 0x8004f6a0: the flag is actors.gd's
			var s := spawn(pct & 0xFF, 0x81, arm, pt, [aim_at.call(0, -1)])
			if s >= 0:
				w8(s + 0xB, 0)
		TORNADO:                            # 0x8004f620: two, the view's pointer 0
			var v: PackedByteArray = aim_at.call(0x200, 0)
			spawn(pct & 0xFF, 0x81, arm, pt, [v, null, 0])
			spawn(pct & 0xFF, 0x81, arm, pt, [v, null, 1])
		0x13, 0x29, 0x7D, 0x2D, 0x81:       # 0x8004f724: lightning, its level frames
			var kind := LIGHTNING if arm == 0x13 else (0x7D if arm in [0x29, 0x7D] else 0x81)
			var v: PackedByteArray = aim_at.call(0x258, -1)
			var d := coll.vec_length_3d(s32v(point.x - target.x), s32v(point.y - target.y),
				s32v(point.z - target.z))
			spawn(pct & 0xFF, 0x83, kind, pt, [v, maxi(_trunc(s32v(d - 0x7D0), 600), 0)])
		HAZE:                               # 0x8004f7f0: four, numbered
			for i in 4:
				spawn(pct & 0xFF, 0x83, arm, pt, [aim_at.call(0xC8, -1), i])
		0x32:                               # 0x8004f85c: four
			for _i in 4:
				spawn(pct & 0xFF, 0x83, arm, pt, [aim_at.call(0xC8, -1)])
		SEATHS, 0x12, 0x14:                 # 0x8004f9bc, 0x8004fc74: at the eye
			var a := coll.vec_to_angles(s32v(target.x - point.x), s32v(target.y - (point.y + 0x640)),
				s32v(target.z - point.z))
			coll.arctan_leaves(0x20)
			var dv := coll.direction_from_angles(int(a[0]), int(a[1]))
			var sc := 0x400 if arm == SEATHS else (0xC8 if arm == 0x12 else 0x14)
			var v := volley_left.duplicate()
			for i in 3:
				v.encode_s16(2 * i, s16v((int(dv[i]) * sc) >> 12))
			volley_left = v.duplicate()
			if arm == SEATHS:
				for i in 3:
					pt.encode_s32(4 * i, s32v(pt.decode_s32(4 * i) + v.decode_s16(2 * i)))
				var aa := PackedByteArray()
				aa.resize(8)
				aa.encode_s16(0, int(a[0]))
				aa.encode_s16(2, int(a[1]))
				spawn(pct & 0xFF, 0x83, arm, pt, [v, aa])
			else:
				spawn(pct & 0xFF, 0x83, arm, pt, [v, ang, 0x258, 0x3C, 0x80, 0x8C, 0xA0])
		EARTH_WAVE:                         # 0x8004faf8: the leftover velocity
			spawn(pct & 0xFF, 0x83, arm, pt, [volley_left.duplicate(), 0x1000, 0x100, 0x1000, 1])
		0x55:                               # 0x8004fb38: a fire ball held at the vertex
			spawn(pct & 0xFF, 0x83, arm, pt, [null, who, vertex, word & 0xFFFF])
		0x50, 0x53:                         # 0x8004fe48: lobbed at where the player goes
			# six passes: the throw onto the target (lob_solve, 0xa a frame,
			# 0x320, from 0x578 above the point), and the target the player
			# led by its last step (0x801b2600) times the frames >> 6. A pass
			# with no throw keeps the frames and pitches 0x100; the first
			# keeps what the stack has there (KFCollision.lob).
			var step := Vector3i(int(world.field("pvx")), int(world.field("pvy")),
				int(world.field("pvz")))
			var player := target
			var lob_t := KFCollision.lob
			var lob_a := 0
			for n in range(5, -1, -1):
				var dd := coll.vec_length_2d(s32v(target.x - point.x), s32v(target.z - point.z))
				var l := coll.lob_solve(0, dd, s32v(point.y + 0x578 - target.y), 0xA, 0x320)
				if int(l[0]) == 0:
					lob_t = int(l[1])
					lob_a = int(l[2])
				else:
					lob_a = 0x100
				if n == 0:
					break
				target = KFCreatureAI.vec_madd_s16(player, step, lob_t >> 6)
			var a := aim(ap, ay, target, 0x320, point, 0xC00, s16v(lob_a))
			for i in 3:
				volley_left.encode_s16(2 * i, int(a[i]))
			var aa := PackedByteArray()
			aa.resize(8)
			aa.encode_s16(0, lob_a & 0xFFFF)
			aa.encode_s16(2, int(a[3]) & 0xFFFF)
			var s := spawn(pct & 0xFF, 0x83, arm, pt, [volley_left.duplicate(), aa])
			if s >= 0:
				w16(s + 0x10, 0x32)
				w8(s + 7, 0)
				w16(s + 0x44, point.y)
		0x28:                               # 0x8004fb78: along the creature's own angles
			var dv := coll.direction_from_angles(ap, ay)
			var v := volley_left.duplicate()
			for i in 3:
				v.encode_s16(2 * i, s16v((int(dv[i]) * 0x226) >> 12))
			volley_left = v.duplicate()
			var s := spawn(pct & 0xFF, 0x83, 0x28, pt, [v])
			if s >= 0:
				w8(s + 0xB, 3)
		_:
			return false
	return true


# --- drawing --------------------------------------------------------------

# render_walk's third loop: a slot whose +8 & 3 is not 0 is drawn by
# draw_model_plain, model_table[+3 + 0x28] at +0x18, turned by +0x28..
# through the scale +0x30..+0x34, against the matrix +8 & 0xc chooses
# (draw_transform).
# A slot whose +8 & 3 is 1 or 3 is drawn only while the frame's view_table
# byte at its +0x18 has a bit of its +0xa (KFView.effect_seen); 2 anywhere.
# @orig game:0x8004165c render_walk+0xb78  status:verified -- whole: the slots drawn, the view's test (view.gd effect_seen), +0xe into the scratchpad and each arm's arguments, and draw_model_plain for each (_draw_plain): tools/worldframe.py, the picture after every frame against the game's own render_walk, 60 830 of 60 830 frames over 28 levels; framecheck.gd
func _draw_all() -> void:
	var live := {}
	var v := KFView.frame
	var eye := Transform3D.IDENTITY
	var pitch := 0
	var eye_cell := [0, 0, 2]
	if camera and camera.is_inside_tree():
		eye = camera.global_transform.orthonormalized()
		pitch = int(player.call("view_angles")[0])
		eye_cell = [int(player.get("gx")), int(player.get("gz")), 1 if int(player.get("layer")) == 0 else 2]
	for k in COUNT:
		var s := k * STRIDE
		if m[s] == 0xFF or (m[s + 8] & 3) == 0:
			continue
		var seen := v == null or v.effect_seen(s32(s + 0x18), s32(s + 0x20), m[s + 8], m[s + 0xA])
		var model := u8(s + 3) + MODEL_BASE
		var n = nodes.get(k)
		if n == null or int(n[1]) != model:
			if n != null and n[0] != null:
				(n[0] as Node).queue_free()
			var tn := _template(model)
			var made: Node3D = (tn.duplicate() as Node3D) if tn else null
			if made:
				made.visible = true
				add_child(made)
			n = [made, model]
			nodes[k] = n
		live[k] = true
		var node: Node3D = n[0]
		if node == null:
			continue
		node.visible = seen
		if seen:
			_draw_plain(k, s, node, model, eye, pitch, eye_cell)
	for k in nodes.keys():
		if not live.has(k):
			var n = nodes[k]
			if n[0] != null:
				(n[0] as Node).queue_free()
			nodes.erase(k)
			lit.erase(k)
			skins.erase(k)


# A model's node for the effects to be made of, its materials and faces put as
# the draw wants them when the first of it comes up.
# @port engine -- a template of effectsNN.gltf, made ready once
func _template(model: int) -> Node3D:
	var holder: Node3D = templates.get(model)
	if holder == null or holder.has_meta("ready"):
		return holder
	holder.set_meta("ready", true)
	for ob in holder.get_children():
		KFProps.blend_modes(ob)              # the rates, as the GPU blends them
		if model in POSED:                   # their faces move: KFAnim's skin
			continue
		for mi in [ob] + ob.find_children("*", "MeshInstance3D", true, false):
			if mi is MeshInstance3D and (mi as MeshInstance3D).mesh != null:
				(mi as MeshInstance3D).mesh = faced((mi as MeshInstance3D).mesh)
	return holder


# The object of the model an effect is drawn as (draw_model_plain,
# 0x8003ee30): +4 from 0x80 names it, +4 & 0x7f -- the fire ball's frames,
# a burst's phase, a spark's flicker between two; under 0x80 it is the
# first, its vertices model_animate's -- posed by +4 at the clock +0x14 for
# a model with animations (0x51, 0x5a, 0x5b), its own for any other. Past
# the model's `count` objects the game reads on past its table; the port
# shows the first.
# @orig game:0x8003ee30 draw_model_plain+0xae4  status:verified -- the object from 0x80, the first through model_animate below: tools/routines.py effect_object_cases, 300 of 300 runs of the game's own over the bank's models; the self-test; the pose is _pose's
static func object_of(anim: int, count: int) -> int:
	var k := anim & 0x7F if anim >= 0x80 else 0
	return k if k < count else 0


# @port engine -- the object object_of names shown, the model's others hidden
static func _object(node: Node3D, anim: int) -> void:
	var n := node.get_child_count()
	var k := object_of(anim, n)
	for i in n:
		(node.get_child(i) as Node3D).visible = i == k


var skins := {}                    # slot -> [its node, the KFAnim skin of its first object]


# An effect's first object posed (draw_model_plain, 0x8003ee44): under 0x80,
# +4 is the animation and +0x14 its clock, model_animate's, on the three of
# the bank's models that have animations -- flame's head (0x51), walwind
# (0x5a) and shudom (0x5b), whose arms turn +0x14 0x80 a frame. A skin made
# anew takes the light again (_light), its surfaces being its own.
# @orig game:0x8003ee44 draw_model_plain+0xaf8  status:verified -- model_animate of the first object by +4 and +0x14 for +4 under 0x80; the vertices KFAnim's (model_animate): tools/worldframe.py, the picture after every frame against the game's own render_walk, 60 830 of 60 830 frames over 28 levels; framecheck.gd
func _pose(k: int, s: int, node: Node3D, model: int) -> void:
	var anim := m[s + 4]
	var key := BANK_KEY + model
	if anim >= 0x80 or not KFAnim.models.has(key) or node.get_child_count() == 0:
		return
	var sk = skins.get(k)
	if sk == null or sk[0] != node:
		var made := KFAnim.skin(node.get_child(0) as Node3D, key, KFPoseCache.EFFECT + k)
		if made.is_empty():
			return
		sk = [node, made]
		skins[k] = sk
		lit.erase(k)
	KFAnim.animate(sk[1], anim, u16(s + 0x14))


# The effects drawn, in their order, each asking for a pose as
# draw_model_plain has it ask.
# @orig game:0x8003ee44 draw_model_plain+0xaf8  status:transcribed -- model_animate asked for an effect's word, +4 under 0x80 its animation; the slots posecache.gd's
func ask_poses() -> void:
	var ks := nodes.keys()
	ks.sort()
	for k in ks:
		var n = nodes[k]
		if n[0] == null or not (n[0] as Node3D).visible:
			continue
		var anim := m[int(k) * STRIDE + 4]
		if anim < 0x80:
			KFPoseCache.ask(KFPoseCache.EFFECT + int(k), int(n[1]), KFAnim.moves(BANK_KEY + int(n[1])))


# A surface's material, where KFAnim's skin keeps it when the surface is a
# skin's -- the skin makes its surfaces again at each pose, which drops a
# node's override -- and as the node's override when not.
# @port engine -- a material onto an effect's surface, skinned or not
func _put(k: int, mi: MeshInstance3D, i: int, bm: Material) -> void:
	var sk = skins.get(k)
	if sk != null:
		for part in (sk[1] as Dictionary)["parts"]:
			if part["mesh"] == mi.mesh:
				part["surfaces"][i]["material"] = bm
				var own: ArrayMesh = part["mesh"]
				if i < own.get_surface_count():
					own.surface_set_material(i, bm)
				return
	mi.set_surface_override_material(i, bm)


# draw_model_plain for an effect, in its order: the object the animation
# names (object_of, 0x8003ee30) and the first posed (_pose, 0x8003ee44);
# the rotation and the translation the GTE is given, by the matrix +8 & 0xc
# chooses (draw_transform, 0x8003e458..0x8003ee00); the light of the cell
# and the second class, the walker the flags +9 choose and the palette row
# +0xe moves every CLUT by (_light: light_of, KFLight.semi_rate,
# _row_material). What it does with the ordering table -- each face's depth,
# the bias its caller hands it and the 0xf0 more for a place level with the
# eye or above it (0x8003e6b8) -- and the primitive buffer's budget, which
# drops the near walker within 0x7800 of the end (0x8003e440), Godot's depth
# buffer and its own buffers stand for.
# @orig game:0x8003e34c draw_model_plain  status:transcribed -- whole for an effect: the matrices (draw_transform, verified), the light (light_of, verified), the object (object_of, verified), the pose (KFAnim, verified), the walker (semi_rate, verified) and the palette row; the ordering table and the buffer's budget the engine's
func _draw_plain(k: int, s: int, node: Node3D, model: int, eye: Transform3D, pitch: int,
		eye_cell: Array) -> void:
	_object(node, m[s + 4])
	_pose(k, s, node, model)
	node.transform = draw_transform(m[s + 8], Vector3i(u16(s + 0x28), u16(s + 0x2A), u16(s + 0x2C)),
		Vector3i(s16(s + 0x30), s16(s + 0x32), s16(s + 0x34)),
		Vector3i(s32(s + 0x18), s32(s + 0x1C), s32(s + 0x20)), eye, pitch)
	if m[s + 8] & 0xC == 0xC:
		node.transform = on_pane(node.transform, eye)
	_light(k, s, node, eye_cell)
	var bias := -0x3C                  # what the depth of each of its faces is put off by: 0xf0 more for a place not under the eye, but with the flags' 0x80
	if m[s + 8] & 0xC == 0xC:
		bias = NO_BIAS
	elif m[s + 9] & 0x80 == 0 and s32(s + 0x1C) <= roundi(-eye.origin.y * 1000.0):
		bias += 0xF0
	for mi in (lit[k][1] if lit.has(k) else []):
		var g := mi as GeometryInstance3D
		g.set_instance_shader_parameter("bias", float(bias))
		# what blends goes one over another as deep as its faces are filed, where Godot goes by its middle
		var near: float = (g as MeshInstance3D).mesh.get_meta("near", 0.0) if g is MeshInstance3D and (g as MeshInstance3D).mesh else 0.0
		g.sorting_offset = 100.0 if bias == NO_BIAS else near * g.global_transform.basis.get_scale().x - bias * 0.004


const POSED := [0x51, 0x5A, 0x5B]   # the bank's three with animations (tools/anim.py BANK_ANIMATED)
const NO_BIAS := 1000000             # laid on the screen: no face asked how near it is


# The faces of an effect's model apart, each corner with the other two beside
# it (CUSTOM1, its w 2, and CUSTOM2), so that scroll.gd's shader can leave out
# the ones the console does: a face wider than 1023 dots or taller than 511,
# which its GPU does not draw a triangle of, one that NCLIP finds turned away by corners held to
# the GTE's 1024 dots (a corner behind the eye turns it), and one whose depth, a quarter of its corners'
# mean and the bias, falls out of the ordering table (0x80037f50). A quad is
# tried whole, by its first three corners (0x80037ff8) and by the depth of all
# four (0x800387a4), so each corner has the fourth of its quad (CUSTOM0). It is what
# keeps a fire ball that bursts about the eye from filling the screen: of the
# sixty-four faces of each of its eight spheres three or five are left.
# @port engine -- a mesh whose shader knows a corner's face
static func faced(mesh: Mesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	for i in mesh.get_surface_count():
		var ar := mesh.surface_get_arrays(i)
		var ix = ar[Mesh.ARRAY_INDEX]
		var order: PackedInt32Array = ix if ix != null and (ix as PackedInt32Array).size() > 0 \
			else PackedInt32Array(range((ar[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()))
		var had: PackedVector3Array = ar[Mesh.ARRAY_VERTEX]
		var made := []
		made.resize(Mesh.ARRAY_MAX)
		for kind in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
			if ar[kind] == null:
				continue
			var to = ar[kind].duplicate()
			to.resize(order.size())
			for j in order.size():
				to[j] = ar[kind][order[j]]
			made[kind] = to
		var one := PackedFloat32Array()
		var two := PackedFloat32Array()
		var quad := PackedFloat32Array()        # tools/level3d.py's: the corner of its quad a triangle lacks, and which its own is
		var has = ar[Mesh.ARRAY_CUSTOM0]
		for j in order.size():
			var b := had[order[j - j % 3 + (j + 1) % 3]]
			var c := had[order[j - j % 3 + (j + 2) % 3]]
			one.append_array([b.x, b.y, b.z, 2.0])
			two.append_array([c.x, c.y, c.z, float(j % 3)])
			quad.append_array((has as PackedFloat32Array).slice(4 * order[j], 4 * order[j] + 4) if has is PackedFloat32Array else [0.0, 0.0, 0.0, 0.0])
		made[Mesh.ARRAY_CUSTOM0] = quad
		made[Mesh.ARRAY_CUSTOM1] = one
		made[Mesh.ARRAY_CUSTOM2] = two
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, made, [], {},
			Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT | Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT | Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT)
		out.surface_set_material(i, mesh.surface_get_material(i))
	out.set_meta("near", _nearer(out))
	return out


# How much nearer than a model's middle the faces turned to the eye are, on
# the mean, looked at from its six sides: two thirds of the radius for a
# sphere, nothing for a flat flame.
# @port engine -- what Godot's order of the blending ones lacks of the ordering table's, which has each face by its own depth
static func _nearer(mesh: ArrayMesh) -> float:
	var middle := mesh.get_aabb().get_center()
	var sum := 0.0
	var sides := 0
	for side in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
		var far := 0.0
		var n := 0
		for i in mesh.get_surface_count():
			var v: PackedVector3Array = mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
			for j in range(0, v.size(), 3):
				if (v[j + 2] - v[j]).cross(v[j + 1] - v[j]).dot(side) > 1e-9:
					far += ((v[j] + v[j + 1] + v[j + 2]) / 3.0 - middle).dot(side)
					n += 1
		if n > 0:
			sum += far / n
			sides += 1
	return sum / sides if sides > 0 else 0.0


var lit := {}                      # slot -> [its node, its meshes, [mesh, surface, world material, its own]..., the rate, the light's key, the palette row]
static var fx_pages := {}          # a page -> its 256 rows of 128 bytes, one of eight bits a texel, + 0x80, of 256 (fxpagesNN.json)
static var fx_cluts := {}          # a CLUT word -> its sixteen colours, or 256
static var fx_level := -2          # the level they are of
var rows_made := {}                # [own material, +0xe] -> the world's material under that row


# The light and the rate an effect is drawn with: what each of render_walk's
# four arms hands draw_model_plain (0x80041744 the first) -- the floor +0xa,
# the second class +0xc and how far +0x12, the turn (0x800 on the yaw for
# the view's matrix), the draw flags +9 -- through KFLight.model_light into
# its meshes' instance parameters, by which scroll.gd's shader lights each
# face; with no matrix (+8 & 0xc 0xc) the class is the player's cell's at
# player_layer (0x8003e600), `eye_cell` [x, z, floor]. The flags' bit 4 draws
# every primitive semi-transparent at the rate & 3 (KFLight.semi_rate): 5,
# nearly every effect's, adds it all to what is behind. A primitive with no
# texture keeps the bake's light.
# @port engine -- light_of's light into the effect's meshes, in the world's shader, at KFLight.semi_rate's rate (the flags +9, verified)
func _light(k: int, s: int, node: Node3D, eye_cell: Array) -> void:
	if coll == null or coll.look.is_empty():
		return
	var have: Array = lit.get(k, [])
	if have.is_empty() or have[0] != node:
		var meshes: Array = node.find_children("*", "MeshInstance3D", true, false)
		if node is MeshInstance3D:
			meshes.append(node)
		var scroll := get_node_or_null("../Scroll")
		var base := []
		for mesh in meshes:
			var mi := mesh as MeshInstance3D
			for i in (mi.mesh.get_surface_count() if mi.mesh else 0):
				var cur = mi.get_active_material(i)
				if cur is BaseMaterial3D and (cur as BaseMaterial3D).albedo_texture != null \
						and scroll != null and scroll.has_method("world_of"):
					var w: ShaderMaterial = scroll.call("world_of", cur)
					_put(k, mi, i, w)
					base.append([mi, i, w, cur])
		have = [node, meshes, base, -2, null, 0]
		lit[k] = have
	if (have[2] as Array).is_empty():
		return
	var rate := KFLight.semi_rate(m[s + 9] & 0x7F)
	var row := u16(s + 0xE)
	if rate != int(have[3]) or row != int(have[5]):
		have[3] = rate
		have[5] = row
		var scroll := get_node_or_null("../Scroll")
		for b in have[2]:
			var bm: ShaderMaterial = b[2]
			if row != 0 and scroll != null:
				bm = _row_material(scroll, b[3] as BaseMaterial3D, row, bm)
			if rate >= 0 and scroll != null and scroll.has_method("semi_of"):
				bm = scroll.call("semi_of", bm, rate)
			_put(k, b[0] as MeshInstance3D, int(b[1]), bm)
	var key := [KFLightTable.gen, m[s + 8] & 0xC, u16(s + 0x28), u16(s + 0x2A), u16(s + 0x2C), m[s + 0xA], m[s + 0xC],
		u16(s + 0x12), s32(s + 0x18) >> 11, s32(s + 0x20) >> 11, eye_cell]
	if str(have[4]) == str(key):
		return
	have[4] = key
	KFLight.apply(have[1], light_of(coll, m[s + 8], Vector3i(u16(s + 0x28), u16(s + 0x2A), u16(s + 0x2C)),
		m[s + 0xA], m[s + 0xC], u16(s + 0x12), s32(s + 0x18), s32(s + 0x20), eye_cell))


# What an effect is lit by (_light): KFLight.model_light of its class -- its
# cell's at the floor `floor_bits` (+0xa), or with no matrix the eye's cell
# at player_layer, `eye_cell` [x, z, floor] -- blended toward `second`
# (+0xc) by `far` (+0x12), the light turned by the effect's own turn, 0x800
# on the yaw for the view's matrix.
# @orig game:0x80041744 render_walk+0xc60  status:verified -- the floor, the second class, how far and the turn each arm hands draw_model_plain, and draw_model_plain's cell for none (0x8003e600): tools/routines.py draw_matrix_cases, 400 of 400 runs of the game's own, the light and colour matrices, the background and the fog's near and far exactly, over level 0's grid and table; the self-test
static func light_of(c: KFCollision, mode: int, ang: Vector3i, floor_bits: int, second: int, far: int,
		x: int, z: int, eye_cell: Array) -> Array:
	var k := mode & 0xC
	var cls := KFLight.cell_class(c, int(eye_cell[0]), int(eye_cell[1]), int(eye_cell[2])) if k == 0xC \
		else KFLight.cell_class(c, x, z, floor_bits)
	var rot := KFLight.matrix_from_angles(c, ang.x & 0xFFFF, (ang.y + (0x800 if k == 0 else 0)) & 0xFFFF,
		ang.z & 0xFFFF)
	return KFLight.model_light(c.look, cls, second, far, rot)


# An effect's +0xe on the material of a surface: render_walk puts it at
# 0x1f800084 (0x800416cc) and the walker adds it to every primitive's CLUT
# word, so the page is sampled through a palette that many rows of 16
# halfwords further down VRAM -- the spore's 0x40, the marks' 0x80 and 0xc0.
# The material's own page and CLUT are in its name (tools/level3d.py
# material_for, tex_PPPP_CCCC); `world` is its material in the world's
# shader, kept for a page this level's file has not.
# @orig game:0x80037dd8 model_prims_semi+0x1ec  status:transcribed -- the CLUT word plus 0x1f800084 for every primitive, as model_prims_flag40 (0x80036a94), model_prims_lit (0x80038a10) and sub_80039428 (0x800395e0) do it too
func _row_material(scroll: Node, own: BaseMaterial3D, row: int, world: ShaderMaterial) -> ShaderMaterial:
	var key := [own, row]
	if rows_made.has(key):
		return rows_made[key]
	var made := world
	var parts := own.resource_name.split("_")
	if parts.size() >= 3 and parts[0] == "tex":
		var tpage := parts[1].hex_to_int()
		var clut := (parts[2].hex_to_int() + row) & 0x7FFF
		var img := page_image(tpage, clut, "_semi" in own.resource_name)
		if img != null:
			var dup := own.duplicate() as BaseMaterial3D
			dup.resource_name = own.resource_name
			dup.albedo_texture = ImageTexture.create_from_image(img)
			made = scroll.call("world_of", dup)
	rows_made[key] = made
	return made


# fxpagesNN.json, tools/level3d.py write_effect_pages's: the effects' pages
# and the palettes below their CLUTs, for page_image.
# @port data -- the effects' pages and CLUT rows of the level
static func load_pages(level: int, path := "") -> void:
	if fx_level == level:
		return
	fx_level = level
	fx_pages.clear()
	fx_cluts.clear()
	var at := path if path != "" else "res://fxpages%02d.json" % level
	if not FileAccess.file_exists(at):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(at))
	if typeof(d) != TYPE_DICTIONARY:
		return
	for pg in d.get("pages", {}):
		fx_pages[pg.hex_to_int()] = Marshalls.base64_to_raw(d["pages"][pg])
	for c in d.get("cluts", {}):
		fx_cluts[c.hex_to_int()] = (d["cluts"][c] as Array).map(func(v): return int(v))


# A page of four or eight bits a texel (tpage bits 7-8) through a CLUT as the
# GPU reads it, and as tools/rtim.py page bakes it: colour 0 clear; on a semi-transparent primitive a colour
# with STP (bit 15) at the page rate's share (tpage bits 5-6: 128, 255, 255
# or 64), any other solid, 252; five bits a channel widened to eight. null for a
# page or a CLUT the level's file has not.
# @port engine -- the texels and the palette into the RGBA a material samples
static func page_image(tpage: int, clut: int, semi: bool) -> Image:
	var raw: PackedByteArray = fx_pages.get(tpage & 0x9F, PackedByteArray())
	var pal: Array = fx_cluts.get(clut, [])
	var many := 256 if tpage & 0x80 else 16
	if raw.size() != 256 * (256 if tpage & 0x80 else 128) or pal.size() < many:
		return null
	var part: int = [128, 255, 255, 64][(tpage >> 5) & 3]
	var lut := PackedByteArray()
	lut.resize(4 * many)
	for i in many:
		var v: int = pal[i]
		var r := (v & 31) << 3
		var g := ((v >> 5) & 31) << 3
		var b := ((v >> 10) & 31) << 3
		lut[4 * i] = r | (r >> 5)
		lut[4 * i + 1] = g | (g >> 5)
		lut[4 * i + 2] = b | (b >> 5)
		lut[4 * i + 3] = 0 if v == 0 else (part if semi else 255) if (v & 0x8000) != 0 else 252
	var out := PackedByteArray()
	out.resize(256 * 256 * 4)
	var o := 0
	if many == 256:
		for byte in raw:
			for i in 4:
				out[o + i] = lut[4 * byte + i]
			o += 4
		return Image.create_from_data(256, 256, false, Image.FORMAT_RGBA8, out)
	for byte in raw:
		var lo := (byte & 15) * 4
		var hi := (byte >> 4) * 4
		out[o] = lut[lo]
		out[o + 1] = lut[lo + 1]
		out[o + 2] = lut[lo + 2]
		out[o + 3] = lut[lo + 3]
		out[o + 4] = lut[hi]
		out[o + 5] = lut[hi + 1]
		out[o + 6] = lut[hi + 2]
		out[o + 7] = lut[hi + 3]
		o += 8
	return Image.create_from_data(256, 256, false, Image.FORMAT_RGBA8, out)


# The four matrices +8 & 0xc chooses (0x800416d8), each draw_model_plain's
# rotation times the slot's own turn and scale, at its place in the world
# through the view (0x8003e558) -- or, with none, in the eye's own space
# (0x8003e600):
#   0    view_matrix, the turn with 0x800 on its yaw -- turned in the world
#   4    identity_matrix -- turned against the screen, whatever the eye's turn
#        (the particles, +8 5)
#   8    hand_matrix, the view's pitch alone -- upright, turned to the eye's yaw
#   0xc  none -- the place and the turn as they are, which draw_model_plain
#        takes for the screen's (on_pane: the protecting spells' marks and
#        the sparkles, +8 0xe)
# `eye` is the camera, `pitch` the view's (view_angles). The node's transform
# in the world.
# @orig game:0x800416d8 render_walk+0xbf4  status:verified -- the four arms and draw_model_plain's matrix after them (0x8003e34c..0x8003ee00, the GTE's rotation and translation); tools/routines.py draw_matrix_cases, 400 of 400 runs of the game's own over random views, places, turns and scales, through player.gd eye_basis; the self-test
static func draw_transform(mode: int, ang: Vector3i, sc: Vector3i, p: Vector3i, eye: Transform3D,
		pitch: int) -> Transform3D:
	var k := mode & 0xC
	var s := Vector3(float(sc.x), float(sc.y), float(sc.z)) / 4096.0
	var at := Vector3(float(p.x), float(-p.y), float(-p.z)) / 1000.0
	var turn := LOOT.game_basis(ang.x & 0xFFF, (ang.y + (0x800 if k == 0 else 0)) & 0xFFF,
		ang.z & 0xFFF).scaled_local(s)
	match k:
		0:
			return Transform3D(turn, at)
		4:
			return Transform3D(eye.basis * turn, at)
		8:
			return Transform3D(hand_basis(eye.basis, pitch) * turn, at)
	return eye * Transform3D(turn, at)


# With no matrix what comes out of the GTE's rotation and translation is the
# picture itself: draw_model_plain puts each corner's x and y on the screen as
# they are, a unit a dot, with no perspective, and files every face at the
# depth its caller names, 0x14 here -- before all of the world. So the place
# (0xa0, 0x78) is the middle of the screen; the sparkles' dots lie all over it
# and a mark is a band 256 dots across its middle. The port lays what `t` puts in
# the eye's space on a pane just past the camera's near plane, where a dot is
# PANE / 200 (H, 0xc8). Until 2026-12-27 it took the place for one in the eye's own
# space: the sparkles stood in a heap low on the right, and the marks under the eye.
# @orig game:0x8003f240 draw_model_plain+0xef4  status:transcribed -- each corner's MAC1 and MAC2 as its place on the screen (.L33 and .L45, a place with no matrix); the picture held to the game's own by tools/picture.py
static func on_pane(t: Transform3D, eye: Transform3D) -> Transform3D:
	var pane := Transform3D(Basis.from_scale(Vector3(5.0, 5.0, 0.001) * PANE), Vector3(-0.8, 0.6, -1.0) * PANE)
	return eye * pane * (eye.affine_inverse() * t)


const PANE := 0.06                   # past the camera's near, 0.05, and before the hand


# hand_matrix as the world sees it: view_pose_set makes it rot_matrix_x of
# the view's pitch alone (0x800358bc), and a model drawn against it in place
# of the view's matrix is turned, in the world, by the view's turn with that
# pitch taken back out -- upright, its yaw the eye's, its roll the view's.
# `eye` is the camera's basis, `pitch` the view's (view_angles).
# @orig game:0x800358bc view_pose_set+0xd4  status:verified -- hand_matrix, through draw_transform's +8 & 0xc 8 rows of tools/routines.py draw_matrix_cases (400 of 400; the pitch left out fails 73); the self-test
static func hand_basis(eye: Basis, pitch: int) -> Basis:
	return eye * Basis(Vector3.RIGHT, float(pitch) * TAU / 4096.0)
