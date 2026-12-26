class_name KFUseItem
# A thing used: use_item (0x8005cbe0), whole.
#
# What a thing does once the menu has closed on it, or the button's thing is
# used: the answer (0x801ba984) cleared, a switch on item - 0x65 (61 arms from
# 0x800131a0), and whatever the arm, the level's own entry 2, "Nothing
# happens" (announce 0xa) unless something answered, and clear_movement_state.
# FORMATS.md, "A thing used", has the arms; tools/useitem.py is the same in
# Python, held to the game's own use_item run over every level, and the
# self-test holds this to it.
#
# The world `w` is the game's state as the routine reads it, and it changes
# as RAM would:
#
#   pos [x, y, z], pitch, facing     player_pos, player_pitch, player_facing
#   layer                            0x801b2644, the floor the player stands on
#   block, busy, pending             current_level_block, level_change_busy,
#                                    pending_level
#   inv                              the pack (KFItems)
#   skills, stat36, wis, b578        0x801b2518.., 0x801b2516, 0x801b2530,
#                                    0x801b2578
#   drops                            drop_count_gold
#   spells, flags                    spell_table's +0 flags, story_flags
#   objects                          396 slots: null, or the record's fields
#                                    (OBJECT_FIELDS, the lock +0x38 as "lock")
#   creatures                        the awake ones: [slot, +0xe, +0x28, x, y,
#                                    z, model (+1), floor (+3), radius (+0x1c),
#                                    height (+0x1e), leader (+0x22), lift (+0x26)]
#   cats                             the 200 creatures' categories (+0)
#   skip_mask, cur_index             actor_skip_mask, current_actor_index
#
# run() returns the calls it makes beyond what it runs, in order, for the
# caller to act out: ["announce", code], ["load_entry", 6, entry],
# ["sound_key_fits"], ["recalc"], ["put_key", slot, item], ["hook", "use" |
# "give" | "take"] (the level's entries 2, 6 and 11), ["warp", record],
# ["talk", slot] (script_interpreter for the creature), ["clear"].
#
# @exe game

const PLAYER := preload("res://player.gd")
const LOOT := preload("res://loot.gd")

const TRUTH_GLASS := 0x65
const EATEN := [0x68, 0x69, 0x6A, 0x6B, 0x6C, 0x6D, 0x77, 0x78]   # item_consume's
const VERDITE := 0x6E
const POWER_FRUIT := 0x6F
const WISE_FRUIT := 0x70
const FIRST_CRYSTAL := 0x71
const FLASK := 0x76
const FOUNTAINS := {0xFE: 0x77, 0xFB: 0x78}   # the type found, the potion it gives
const STATUE_THING := 0x80
# Block 6's two statues, by their slots: the creature each wakes, the story
# flag it sets (0x801ba9ab, 0x801ba9b0) and whether the creature is switched
# to its entrance (op 0x15) first -- actors.gd statue_scene runs the scene
const STATUES := {0x5B: [3, 0x23, false], 0x53: [58, 0x28, true]}
const STATUE_BLOCK := 6
const ICHRIUS := {0x82: 1, 0x83: 6, 0x84: 9}  # Ichrius' eye, wings, crown: the warp records
const NO_WARP := [0x19, 0x1B]                 # blocks the warp refuses
const KEYS := [0x87, 0x89, 0x8A, 0x8B, 0x8C, 0x8E, 0x90]
const ORLADIN_KEY := 0x88
const ORLADIN_LOCK := 0xA2
const ORLADIN_PEDESTAL := 0x102
const SILVIERA_KEY := 0x8D
const SILVIERA_PEDESTAL := 0x101
const RING := 0x15E                           # the gold ring, ten slots, drop_count_gold's
const RING_SIZE := 0xA
const AREA_CLASS := 0xE2                      # the class of the named rectangles
const TRUTH_CREATURE := 0x10E                 # ITEM.T: + a creature's model
const TRUTH_SLOT11 := 0x131                   # ITEM.T: slot 11 of block 0x11
const TRUTH_AREA := 0x32A                     # ITEM.T: + a rectangle's +0x3a
const ITEM_ARCHIVE := 6
const BONUS_FRAMES := 0x384                   # 0x801b2578: five on every skill
const STAT_CAP := 0x3E7
const WIS_CAP := 5
const FIND_ADD := 0x320                       # find_object: past the type's reach
const FIND_OWN := 0x6A4                       # the point's height
const FIND_TOL := 0x200                       # of the facing
const NOTHING_HAPPENS := 0xA
const WRONG_KEY := 7
const FILLED := 0xC
const FULL := 0xB                             # give_item's own "can't carry"
const NEW_SPELL := 3

const OBJECT_FIELDS := ["slot", "type", "cls", "b0", "op", "state", "x", "y", "z", "yaw",
	"height", "reach", "top", "lock", "b39", "h3a", "h3c", "b40", "b3d", "b3f", "clk"]
const LEVEL_USE := [1, 2, 4, 5, 7, 8, 17, 20, 23, 25, 27]   # the levels whose entry 2 is read
# Level 4's: the charm (0x7b) at object 141 while story flag 0x19
# (0x801ba9a1) is not 1 -- taken, creatures 7 and 26 to categories 8 and 1,
# the object's light faded out over sixteen frames and the level's light
# blended over sixteen more (["scene"], ["look", n], loot.gd's frames), then
# objects 141 and 159 gone, door 74's lock 0xff and banner 0x18 when it was
# under 0xfd, the flag 1
const LEVEL4_THING := 0x7B
const LEVEL4_SLOT := 141
const LEVEL4_FLAG := 0x19
const LEVEL4_GONE := 159
const LEVEL4_DOOR := 74
const LEVEL4_BANNER := 0x18
const LEVEL4_CATS := {7: 8, 26: 1}
const LEVEL4_FRAMES := 16
const LEVEL4_LOOK := [0x801E8E74, 0x801E8EA4, 0x8008255C]   # its look's two records and the source's 47th
# Level 17's: the thing 0x8f at slot 11, Orladin's portrait, while story flag
# 0x53 (0x801ba9db) is 0 -- an object of its type made in the gold ring and
# flown from the player to 0x32 above the portrait's place by object_lerp at
# t 0, 0x40 .. 0xfc0 (63/64 of the way); flags 0x53 1 and 0x54 0
const LEVEL17_THING := 0x8F
const LEVEL17_SLOT := 0xB
const LEVEL17_FLAG := 0x53
const LEVEL17_STEP := 0x40
# Level 8's: the thing out of the dragon fountain at object 0x34 while story
# flag 0x2c (0x801ba9b4) is 0: sub_8005d948's two flashes, sub_8003da10's
# tint, the flag 1 -- which its entry 5 reads to put creature 1 up
const LEVEL8_THING := 0x81
const LEVEL8_SLOT := 0x34
const LEVEL8_FLAG := 0x2C
const LEVEL8_FLASHES := [[0x200, 0, 0, 0, 0x80, 0x80, 0xC8], [0x200, 0x80, 0x80, 0xC8, 0, 0, 0]]
const HAND_KEY := 0x85                        # levels 7's and 23's own keys, for their own pedestals
const STONE_KEY := 0x86
const NO_USE := 0x23                          # the banner levels 7, 25 and 27 raise for 0x85
const BLOOD_HERB := 0x7F                      # level 1's: to the creature in slot 20
const LEVEL1_ASKED := 0xA                     # story flag 0xa, 0x801ba992: given
const LEVEL1_TAKER := 20
const LEVEL1_DOOR := 71                       # the door whose lock 0xc8 the herb lifts
const LEVEL1_CATS := {22: 8, 39: 1}           # held, and up: the slots the herb moves
const LEVEL2_WANTED := 0x10                   # story byte 0x801ba998: the thing slot 4 wants
const LEVEL2_TAKER := 4
const LEVEL2_STAGE := {0x68: 1, 0x6C: 2, 0x6D: 3, 0x6B: 4}   # the byte after each is given
const LEVEL2_SIGNAL := 0x9A                   # object_signal's id: gate 44's lock
const GIVE_R := 0x578                         # actor_spot_taken from the feet: radius,
const GIVE_OWN := 0x6A4                       # and the point's height

static var warps: Array = []                  # warp_to's fourteen records


# @port data -- reads useitem.json, warp_to's records as tools/useitem.py wrote them
static func load_from(path := "res://useitem.json") -> bool:
	if not FileAccess.file_exists(path):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		return false
	warps = d["warps"]
	return true


# The routine: the arm, then the level's entry 2 (level_use), the banner, the stop.
# @orig game:0x8005cbe0 use_item  status:verified -- every arm: tools/useitem.py 2800 of 2800 runs of the game's own over every level, and block 6's statues apart, 120 of 120 with their scene's frames stood in (statue_check; the scene's frames are actors.gd statue_scene's, run after the tail here); the self-test this to it; the level's own entry 2 is in for levels 1, 2, 5, 7, 20, 23, 25 and 27 (level_use), and logged for the rest, as entries 6 and 11 are
# @orig game:0x8005d60c use_item+0xa2c  status:verified -- the eaten things' arm: answered, item_consume has eaten them
# @orig game:0x8005d748 use_item+0xb68  status:verified -- the tail: the level's entry 2, "Nothing happens", clear_movement_state
static func run(w: Dictionary, item: int, c: KFCollision) -> Array:
	var calls := []
	w["answer"] = 0
	if item == TRUTH_GLASS:
		_truth(w, c, calls)
	elif item in EATEN:
		w["answer"] = 1
	elif item == VERDITE or item == POWER_FRUIT or item == WISE_FRUIT \
			or (item >= FIRST_CRYSTAL and item < FIRST_CRYSTAL + 5):
		_figures(w, item, calls)
	elif item == FLASK:
		_flask(w, c, calls)
	elif item == STATUE_THING:
		_statues(w, item, c, calls)
	elif ICHRIUS.has(item) or (item >= 0x96 and item <= 0xA1):
		_warp(w, item, calls)
	elif item in KEYS:
		_keys(w, item, c, calls)
	elif item == ORLADIN_KEY:
		_orladin(w, item, c, calls)
	elif item == SILVIERA_KEY:
		_silviera(w, item, c, calls)
	level_use(w, item, c, calls)
	if int(w["answer"]) == 0:
		calls.append(["announce", NOTHING_HAPPENS])
	calls.append(["clear"])
	return calls


# The level's own entry 2 (level_hooks + 8: player_pos, player_pitch, the
# thing), for the levels whose entry is read (tools/useitem.py level_use);
# the others' is logged, ["hook", "use"]. w["overlay"] is the level whose
# code is loaded.
#   5   0x66 on find_object's first object, if its opcode is 0x53 and the
#       thing its +0x3d names (under 0x97) is held: while its clock +0xa is
#       0 or at 0xfff, its +8 to 1, answered
#   7   0x85 on the first object: none -- answered, banner 0x23; a type-0x140
#       pedestal facing the player (facing + 0x800 within 0x100 of its yaw)
#       with +0x38 0xff -- the key's number, +8 0, the key taken and
#       pedestal_put_key; anything else key_test, 3 "Wrong key!"
#   20  0x7e with the player in cells 0x26..0x28 by 0x10..0x11: 0x7d held and
#       flag 0x56 0 -- the flag 1, 0x57 0, the thing taken; 0x7d not held and
#       the flag 0 -- banner 0x10; answered either way
#   23  0x86 as 7's 0x85, on a type-0x13f pedestal, no facing asked, and with
#       nothing found nothing said
#   25, 27  0x85: answered, banner 0x23
#   4   0x7b while flag 0x19 is not 1: find_object's walk on to object 141
#       -- taken, creatures 7 and 26 to categories 8 and 1, the scene's
#       frames (the object's light out, the level's look blended 1..16 with
#       light_table_reset, _step and sub_80030e14 a frame), objects 141 and
#       159 gone, door 74's lock 0xff and banner 0x18 when under 0xfd, the
#       flag 1, answered -- and on past it
#   17  0x8f while flag 0x53 is 0: find_object's walk on to slot 11 -- an
#       object of its type made in the gold ring, flown from the feet to the
#       portrait (["fly"], loot.gd's frames), flags 0x53 1 and 0x54 0, taken,
#       answered -- and on past it
#   8   0x81 while flag 0x2c is 0: find_object's walk on to object 0x34 --
#       two flashes up to (0x80, 0x80, 0xc8) and down, the tint set to
#       nothing, the flag 1, taken, answered -- and on past it
#   1   0x7f to the creature actor_spot_taken finds from the feet (0x578 by
#       0x6a4), when it is slot 20 and flag 0xa is 0: taken, the flag 1,
#       its conversation, door 71's lock 0xc8 to 0xff, slot 22's category
#       8 and 39's 1, answered
#   2   0x68, 0x6c, 0x6d or 0x6b while story byte 0x10 names it, to slot 4
#       the same way: the byte 1, 2, 3 or 4, taken, its conversation,
#       object_signal(0x9a) -- gate 44's lock turned over -- answered
# @orig game:0x8005d75c use_item+0xb7c  status:verified -- the call of the level's entry 2 (level_hooks + 8); levels 1, 2, 4, 5, 7, 8, 17, 20, 23, 25 and 27's own entries, out of their overlays, written out here as tools/useitem.py level_use, which the overlays' own code holds inside 2800 of 2800 runs of the game's use_item, and levels 4's, 8's and 17's apart, 120 of 120 each before their objects (own_use_check, the frames stood in); the other levels' logged -- every level's that has one is read now
static func level_use(w: Dictionary, item: int, c: KFCollision, calls: Array) -> void:
	var lv := int(w.get("overlay", w["block"]))
	if not (lv in LEVEL_USE):
		calls.append(["hook", "use"])
		return
	var flags: Array = w["flags"]
	var inv: KFItems = w["inv"]
	var pos: Array = w["pos"]
	match lv:
		1:
			if item != BLOOD_HERB or int(flags[LEVEL1_ASKED]) != 0 \
					or spot_taken(w, int(pos[0]), int(pos[1]), int(pos[2]), GIVE_R, GIVE_OWN, c) != LEVEL1_TAKER:
				return
			_take(w, item, calls)
			flags[LEVEL1_ASKED] = 1           # set in the call's delay slot: before it talks
			calls.append(["talk", LEVEL1_TAKER])
			var door = w["objects"][LEVEL1_DOOR]
			if door != null and int(door["lock"]) == 0xC8:
				door["lock"] = 0xFF
			for k in LEVEL1_CATS:
				w["cats"][k] = LEVEL1_CATS[k]
			w["answer"] = 1
		2:
			if not LEVEL2_STAGE.has(item) or int(flags[LEVEL2_WANTED]) != item \
					or spot_taken(w, int(pos[0]), int(pos[1]), int(pos[2]), GIVE_R, GIVE_OWN, c) != LEVEL2_TAKER:
				return
			flags[LEVEL2_WANTED] = LEVEL2_STAGE[item]
			_take(w, item, calls)
			calls.append(["talk", LEVEL2_TAKER])
			object_signal(w, LEVEL2_SIGNAL)
			w["answer"] = 1
		25, 27:
			if item == HAND_KEY:
				w["answer"] = 1
				calls.append(["announce", NO_USE])
		4:
			if item != LEVEL4_THING or int(flags[LEVEL4_FLAG]) == 1:
				return
			var k := find_object(w, 0, c)
			while k != -1:
				if k == LEVEL4_SLOT:
					_level4_scene(w, item, calls)
				k = find_object(w, k + 1, c)
		17:
			if item != LEVEL17_THING or int(flags[LEVEL17_FLAG]) != 0:
				return
			var k := find_object(w, 0, c)
			while k != -1:
				if k == LEVEL17_SLOT:
					_level17_make(w, item, calls)
				k = find_object(w, k + 1, c)
		8:
			if item != LEVEL8_THING or int(flags[LEVEL8_FLAG]) != 0:
				return
			var k := find_object(w, 0, c)
			while k != -1:
				if k == LEVEL8_SLOT:
					for f in LEVEL8_FLASHES:
						calls.append(["flash"] + f)
					calls.append(["tint", 0, 0, 0, 0, 1])
					flags[LEVEL8_FLAG] = 1        # in take_item's delay slot
					_take(w, item, calls)
					w["answer"] = 1
				k = find_object(w, k + 1, c)
		20:
			if item != 0x7E or not KFObjects.player_in_rect(int(w["pos"][0]), int(w["pos"][2]), 0x26, 0x10, 3, 2):
				return
			if inv.has_item(0x7D):
				if int(flags[0x56]) == 0:
					flags[0x56] = 1
					flags[0x57] = 0
					_take(w, 0x7E, calls)
					w["answer"] = 1
			elif int(flags[0x56]) == 0:
				calls.append(["announce", 0x10])
				w["answer"] = 1
		5:
			if item != 0x66:
				return
			var k := find_object(w, 0, c)
			if k == -1:
				return
			var o: Dictionary = w["objects"][k]
			if int(o["op"]) != 0x53 or int(o["b3d"]) >= 0x97 or not inv.has_item(int(o["b3d"])):
				return
			if int(o["clk"]) == 0 or int(o["clk"]) >= 0xFFF:
				o["state"] = 1
				w["answer"] = 1
		7, 23:
			var key := HAND_KEY if lv == 7 else STONE_KEY
			if item != key:
				return
			var k := find_object(w, 0, c)
			if k == -1:
				if lv == 7:
					w["answer"] = 1
					calls.append(["announce", NO_USE])
				return
			var o: Dictionary = w["objects"][k]
			if int(o["type"]) == (0x140 if lv == 7 else 0x13F):
				if lv == 7 and not KFCreatureAI.facing_test(KFWeapon.s16(int(w["facing"]) + 0x800),
						KFWeapon.s16(int(o["yaw"])), 0x100):
					return
				if int(o["lock"]) != 0xFF:
					return
				o["lock"] = item
				o["state"] = 0
				w["answer"] = 1
				_take(w, item, calls)
				calls.append(["put_key", k, item])
			elif LOOT.key_test(o, "lock", item) == 3:
				calls.append(["announce", WRONG_KEY])
				w["answer"] = 1


# The truth glass: the creature in sight on the player's floor -- its page
# ITEM.T 0x10e + its model; else find_object's first object, slot 11 on
# block 0x11 (its +0 not 0), ITEM.T 0x131; else the first class-0xe2
# rectangle on that floor holding the player's cell, ITEM.T 0x32a + its
# +0x3a. The floor: 2 when 0x801b2644 is not 0, else 1 -- a creature's +3 and
# a rectangle's +0x40 say it the same way.
# @orig game:0x8005d584 use_item+0x9a4  status:verified -- tools/useitem.py, the creature, slot 11 and the areas among 2800 runs of the game's own
static func _truth(w: Dictionary, c: KFCollision, calls: Array) -> void:
	var fl := 2 if int(w["layer"]) != 0 else 1
	var pos: Array = w["pos"]
	var seen: Array = PLAYER.sight(c, w["creatures"], pos, int(w["facing"]), int(w["pitch"]),
		0x1F40, 0x1F4, 0x1F4, -1)
	var who = seen[0]
	if who != null and int(who[7]) == fl:
		calls.append(["load_entry", ITEM_ARCHIVE, int(who[6]) + TRUTH_CREATURE])
		w["answer"] = 1
		return
	var k := find_object(w, 0, c)
	if k != -1 and int(w["objects"][k]["b0"]) != 0 and k == 0xB and int(w["block"]) == 0x11:
		calls.append(["load_entry", ITEM_ARCHIVE, TRUTH_SLOT11])
		w["answer"] = 1
		return
	for o in w["objects"]:
		if o == null or int(o["cls"]) != AREA_CLASS or int(o["b40"]) != fl:
			continue
		if KFObjects.player_in_rect(int(pos[0]), int(pos[2]), int(o["x"]) >> 11,
				int(o["z"]) >> 11, int(o["lock"]), int(o["b39"])):
			calls.append(["load_entry", ITEM_ARCHIVE, (int(o["h3a"]) + TRUTH_AREA) & 0xFFFF])
			w["answer"] = 1
			return


# The things that raise a figure: verdite every skill once from 4 down, a
# crystal its own skill three times -- each taken -- the power fruit stat 36
# three times, the wise fruit 0x801b2530 once to 4 (those two item_consume
# has taken). Each step under 1000: skill_unlock (run: a spell it unlocks says
# so, announce 3, and answers), the stats, and a banner the first time --
# 0xd, 0x12 + k, 1, 2. At 1000 the figure is 999 and the step says nothing.
# @orig game:0x8005cc4c use_item+0x6c  status:verified -- the crystals' arm; tools/useitem.py, among 2800 runs of the game's own, skill_unlock run
# @orig game:0x8005cd04 use_item+0x124  status:verified -- verdite's arm
# @orig game:0x8005cd90 use_item+0x1b0  status:verified -- the power fruit's arm
# @orig game:0x8005ce10 use_item+0x230  status:verified -- the wise fruit's arm
static func _figures(w: Dictionary, item: int, calls: Array) -> void:
	var sk: Array = w["skills"]
	if item == WISE_FRUIT:
		w["wis"] = (int(w["wis"]) + 1) & 0xFFFF
		if int(w["wis"]) >= WIS_CAP:
			w["wis"] = WIS_CAP - 1
			return
		calls.append(["recalc"])
		if int(w["answer"]) == 0:
			w["answer"] = 1
			calls.append(["announce", 2])
		return
	if item == POWER_FRUIT:
		for _i in 3:
			w["stat36"] = (int(w["stat36"]) + 1) & 0xFFFF
			if int(w["stat36"]) >= 1000:
				w["stat36"] = STAT_CAP
				continue
			calls.append(["recalc"])
			if int(w["answer"]) == 0:
				w["answer"] = 1
				calls.append(["announce", 1])
		return
	_take(w, item, calls)
	var ks := [4, 3, 2, 1, 0]
	if item != VERDITE:
		var k0 := item - FIRST_CRYSTAL
		ks = [k0, k0, k0]
	for k in ks:
		sk[k] = (int(sk[k]) + 1) & 0xFFFF
		if int(sk[k]) >= 1000:
			sk[k] = STAT_CAP
			continue
		var st := {"grow": sk, "spells": w["spells"]}
		for b in KFLevels.skill_unlock(st, k, w["flags"]):
			calls.append(["announce", int(b)])
			w["answer"] = 1
		calls.append(["recalc"])
		if int(w["answer"]) == 0:
			w["answer"] = 1
			calls.append(["announce", 0xD if item == VERDITE else 0x12 + k])


# The crystal flask: find_object's first object, a fountain of type 0xfe
# fills it with a blue potion, one of 0xfb with a gold one -- given, announce
# 0xc and the flask taken; the pack full, give_item's own banner (0xb) and
# the flask kept. Either way it answers.
# @orig game:0x8005d450 use_item+0x870  status:verified -- tools/useitem.py: filled, and the pack full, among 2800 runs of the game's own
static func _flask(w: Dictionary, c: KFCollision, calls: Array) -> void:
	var k := find_object(w, 0, c)
	if k == -1 or not FOUNTAINS.has(int(w["objects"][k]["type"])):
		return
	var inv: KFItems = w["inv"]
	if inv.give_item(int(FOUNTAINS[int(w["objects"][k]["type"])])):
		calls.append(["hook", "give"])
		calls.append(["announce", FILLED])
		_take(w, FLASK, calls)
	else:
		calls.append(["announce", FULL])
	w["answer"] = 1


# The thing 0x80: on block 6, find_object's walk on, object by object, to
# one of the two statues -- the answer, the thing taken, and its scene, which
# the game runs here, frames and all, and the port as actors.gd's
# (["statue", slot], loot.gd). Anywhere else, or with no statue in front:
# taken and 0x801b2578 900 frames -- five on every skill, as
# player_recalc_stats reads it -- and the stats.
# @orig game:0x8005ce7c use_item+0x29c  status:verified -- tools/useitem.py statue_check, 120 of 120 runs of the game's own on block 6 with its scene's frames stood in, the model holding the walk, the thing taken and the call; the self-test this to it
static func _statues(w: Dictionary, item: int, c: KFCollision, calls: Array) -> void:
	if int(w["block"]) == STATUE_BLOCK:
		var k := find_object(w, 0, c)
		while k != -1 and not STATUES.has(k):
			k = find_object(w, k + 1, c)
		if k != -1:
			w["answer"] = 1
			_take(w, STATUE_THING, calls)
			calls.append(["statue", k])
			return
	_take(w, item, calls)
	w["b578"] = BONUS_FRAMES
	w["answer"] = 1
	calls.append(["recalc"])


# Ichrius' eye, wings and crown, and the ids 0x96..0xa1 nothing holds:
# warp_to with record 1, 6 or 9 (item - 0x96 for the rest) -- not on
# blocks 0x19 and 0x1b, nor while a change to one is under way. It answers
# itself, unless its record's level is 0xff (record 8).
# @orig game:0x8005d500 use_item+0x920  status:verified -- tools/useitem.py, the warp's call and its refusal among 2800 runs of the game's own; the warp itself stood in for
static func _warp(w: Dictionary, item: int, calls: Array) -> void:
	var i: int = int(ICHRIUS.get(item, item - 0x96))
	if int(w["block"]) in NO_WARP or (int(w["busy"]) == 1 and int(w["pending"]) in NO_WARP):
		return
	calls.append(["warp", i])
	if warp_answers(i):
		w["answer"] = 1


# Whether warp_to(i) answers: it returns at once for a record whose
# level is 0xff (0x8005c938), and sets 0x801ba984 below record 0xc
# (0x8005cb94).
# @port helper -- what warp_to answers, read off it; the warp itself is the caller's
static func warp_answers(i: int) -> bool:
	if (i < 0xC or i == 0xD) and i < warps.size() and int(warps[i][0]) == 0xFF:
		return false
	return i < 0xC


# warp_to (0x8005c864), what it leaves in the port's terms. Record i of
# warp_records (0x800130f0): +0 the level, +1 and +2 the block's bytes 3 and
# 4, +3 and +4 the cell, +5 the height in 128s, +6 the facing negated. Below
# record 0xc, or 0xd, a level of 0xff does nothing (record 8: {}). Then
# object_trigger for the level -- (L, L, L, -, -) from another block, (-, -,
# L, -, -) on the one in hand, which also sets spawn_anywhere -- and the
# player at the cell + 0x400 across and along, -(+5 << 7) high, facing
# -(+6); record 0xd puts the pitch at 0 and the player 0x7d0 along rather
# than 0x400, and the others ask object_trigger again for (-, -, -, +1, +2).
# Below 0xc it answers. A byte the trigger leaves as - keeps the block's in
# hand, as the crossings' do. And the fades: below 0xc, or 0xd, out to white
# first (fade_frames(1, 0, 0x1000, 0x100)); but for 0xd, back after -- one
# frame white and seventeen to clear -- and screen_fade(0xff). `block` is the
# five bytes in hand; the plan: {level, block, same, pos, facing, pitch,
# answer, out, back, clear}, out and back fade_frames' arguments. crossing.gd
# _jump also clears the view's tilt (0x801b2618) and view additions
# (0x801b2620..24) as warp_to does, the view's angles following pitch, facing
# and roll; the tilt_vel is the port's own reset.
# @orig game:0x8005c864 warp_to  status:verified -- the place, the facing, the pitch, the block, the answer and the fades' arguments: tools/useitem.py warp_check, 280 of 280 runs of the game's own, the self-test this to it; actors_retire_marked after the fade out is crossing.gd's (_fading), 0x801b25ee too, from the answer; crossing.gd _jump's clearing of the view's tilt (0x801b2618) and the view's additions (0x801b2620) read off the listing, outside the 280 runs; view_angles follows pitch, facing and roll
static func warp_plan(i: int, block: Array, pitch: int) -> Dictionary:
	if i < 0 or i >= warps.size():
		return {}
	var rec: Array = warps[i]
	var lv := int(rec[0])
	if (i < 0xC or i == 0xD) and lv == 0xFF:
		return {}
	var b := block.duplicate()
	var same := lv == int(block[0])
	var trig := [[0xFF, 0xFF, lv, 0xFF, 0xFF]] if same else [[lv, lv, lv, 0xFF, 0xFF]]
	var z := (int(rec[4]) << 11) + 0x400
	if i == 0xD:
		pitch = 0
		z = (int(rec[4]) << 11) + 0x7D0
	else:
		trig.append([0xFF, 0xFF, 0xFF, int(rec[1]), int(rec[2])])
	for t in trig:
		for k in 5:
			if int(t[k]) != 0xFF:
				b[k] = int(t[k])
	return {"level": int(b[1]), "block": b, "same": same,
		"pos": [(int(rec[3]) << 11) + 0x400, -(int(rec[5]) << 7), z],
		"facing": (-(int(rec[6]) | (int(rec[7]) << 8))) & 0xFFFF, "pitch": pitch,   # the halfword whole, till the player turns (0x8005cac0)
		"answer": 1 if i < 0xC else 0,
		"sound": [0xFF, 0xFF] if i == 0xD else [int(rec[1]), int(rec[2])],
		"out": [1, 0, 0x1000, 0x100] if i < 0xC or i == 0xD else [],
		"back": [] if i == 0xD else [[1, 0x1000, 0x1000, 0], [1, 0x1000, 0, -0x100]],
		"clear": i != 0xD}


# The seven keys of the shared arm: each object find_object finds in turn has
# the key tried on it (key_test): 1 it fitted -- the lock 0xff, open to USE
# -- and the sound; 3 or 4 "Wrong key!"; anything else the next object. The
# key is kept.
# @orig game:0x8005d188 use_item+0x5a8  status:verified -- tools/useitem.py, fits and wrong among 2800 runs of the game's own; not the sound when one fits (sound_key_fits), which is logged
static func _keys(w: Dictionary, item: int, c: KFCollision, calls: Array) -> void:
	var k := 0
	while true:
		k = find_object(w, k, c)
		if k == -1:
			return
		var got := LOOT.key_test(w["objects"][k], "lock", item)
		if got == 1:
			calls.append(["sound_key_fits"])
			w["answer"] = 1
			return
		if got == 3 or got == 4:
			calls.append(["announce", WRONG_KEY])
			w["answer"] = 1
			return
		k += 1


# Orladin's key: every object find_object finds. A type-0xa2 lock that asks
# for it (+0x38 0x88) is 0xfe after, and the key taken; a free type-0x102
# pedestal (+0x38 0xff) holds the key's number, its state 0, the key taken
# and the key's own object made in the gold ring -- find_free_slot with
# drop_count_gold, init_object_record, its type the key's and its +0x3c the
# count -- the pedestal's +0x39 its place; anything else a 3 from key_test
# "Wrong key!".
# @orig game:0x8005d300 use_item+0x720  status:verified -- tools/useitem.py, the locks, the pedestals and wrong among 2800 runs of the game's own; what it leaves is loot.gd's seal_step and orladin_step, and loot.gd makes the key's object
static func _orladin(w: Dictionary, item: int, c: KFCollision, calls: Array) -> void:
	var k := 0
	while true:
		k = find_object(w, k, c)
		if k == -1:
			return
		var o: Dictionary = w["objects"][k]
		if int(o["type"]) == ORLADIN_LOCK:
			if int(o["lock"]) == ORLADIN_KEY:
				o["lock"] = 0xFE
				w["answer"] = 1
				_take(w, item, calls)
		elif int(o["type"]) == ORLADIN_PEDESTAL:
			if int(o["lock"]) == 0xFF:
				o["lock"] = item
				o["state"] = 0
				w["answer"] = 1
				_take(w, item, calls)
				var m := free_slot(w, RING, RING_SIZE, int(w["drops"]))
				if m < 0:                     # every one as new as now: the game's is address 0
					k += 1
					continue
				var made := {}
				if w["objects"][m] != null:
					made = (w["objects"][m] as Dictionary).duplicate()
				else:
					for f in OBJECT_FIELDS:
						made[f] = 0
					made["slot"] = m
					made["lock"] = 0xFF
					made["b39"] = 0xFF
				made["b0"] = 0                # init_object_record (0x800448b8)
				made["op"] = 0xFF
				made["made"] = true
				made["h3c"] = int(w["drops"])
				made["b3d"] = (int(w["drops"]) >> 8) & 0xFF
				w["drops"] = (int(w["drops"]) + 1) & 0xFFFF
				made["type"] = item
				made["lock"] = 0
				w["objects"][m] = made
				o["b39"] = (m - 0x5E) & 0xFF
		elif LOOT.key_test(o, "lock", item) == 3:
			calls.append(["announce", WRONG_KEY])
			w["answer"] = 1
		k += 1


# Level 4's charm at object 141: taken; creature 7's category 8 and 26's 1;
# ["scene", 141] -- sixteen frames of its light fading out, which loot.gd
# runs -- then sixteen of the level's look routine at n / 16 with
# light_table_reset, light_table_step and sub_80030e14 (["look", n] and the
# three); then objects 141 and 159 gone (["gone", k] once the frames have
# run), 141's +4 0xff and +0 0, door 74's lock 0xff and banner 0x18 when it
# was under 0xfd, flag 0x19 1, answered.
# @port helper -- level 4's entry 2, split out of level_use (whose marker it is under): the overlay's own code holds tools/useitem.py's (own_use_check, 120 of 120, the 64 calls of its frames in order and the object's every byte among them), the self-test this to it
static func _level4_scene(w: Dictionary, item: int, calls: Array) -> void:
	_take(w, item, calls)
	for slot in LEVEL4_CATS:
		w["cats"][slot] = LEVEL4_CATS[slot]
	calls.append(["scene", LEVEL4_SLOT])
	for n in range(1, LEVEL4_FRAMES + 1):
		calls.append(["look", n])
		calls.append(["light_reset"])
		calls.append(["light_step"])
		calls.append(["frame_e14"])
	var o = w["objects"][LEVEL4_SLOT]
	if o != null:
		o["type"] = 0xFF
		o["op"] = 0xFF
		o["b0"] = 0
	if w["objects"][LEVEL4_GONE] != null:
		w["objects"][LEVEL4_GONE]["type"] = 0xFF
	calls.append(["gone", LEVEL4_SLOT])
	calls.append(["gone", LEVEL4_GONE])
	var door = w["objects"][LEVEL4_DOOR]
	if door != null and int(door["lock"]) < 0xFD:
		door["lock"] = 0xFF
		calls.append(["announce", LEVEL4_BANNER])
	w["flags"][LEVEL4_FLAG] = 1
	w["answer"] = 1


# Level 17's thing at the portrait: find_free_slot in the gold ring by
# drop_count_gold, init_object_record, the count one up; its type the thing's,
# +0 2, +0x38 0, +0x3c the count, the portrait's yaw, and its place where
# object_lerp leaves it at t 0xfc0, from the feet to 0x32 above the
# portrait; ["fly", slot, from, to] for loot.gd to run the frames. Then
# flags 0x53 1 and 0x54 0, the thing taken, answered.
# @port helper -- level 17's entry 2, split out of level_use (whose marker it is under): the overlay's own code holds tools/useitem.py's (own_use_check, 120 of 120, the made object's every byte and its place after the 64 frames among them), the self-test this to it
static func _level17_make(w: Dictionary, item: int, calls: Array) -> void:
	var count := int(w["drops"])
	var m := free_slot(w, RING, RING_SIZE, count)
	if m >= 0:
		var made := {}
		if w["objects"][m] != null:
			made = (w["objects"][m] as Dictionary).duplicate()
		else:
			for f in OBJECT_FIELDS:
				made[f] = 0
			made["slot"] = m
			made["b39"] = 0xFF
		var p: Dictionary = w["objects"][LEVEL17_SLOT]
		var pos: Array = w["pos"]
		var from := [int(pos[0]), int(pos[1]), int(pos[2])]
		var to := [int(p["x"]), PLAYER._s32(int(p["y"]) - 0x32), int(p["z"])]
		var t := 0x1000 - LEVEL17_STEP
		made["b0"] = 2                    # over init_object_record's 0
		made["op"] = 0xFF
		made["made"] = true
		made["h3c"] = count
		made["b3d"] = (count >> 8) & 0xFF
		made["type"] = item
		made["lock"] = 0
		made["yaw"] = int(p["yaw"])
		made["x"] = LOOT.madd32(from[0], to[0], t)
		made["y"] = LOOT.madd32(from[1], to[1], t)
		made["z"] = LOOT.madd32(from[2], to[2], t)
		w["objects"][m] = made
		w["drops"] = (count + 1) & 0xFFFF
		calls.append(["fly", m, from, to])
	var flags: Array = w["flags"]
	flags[LEVEL17_FLAG] = 1
	flags[LEVEL17_FLAG + 1] = 0
	_take(w, item, calls)
	w["answer"] = 1


# Silviera's key: find_object's first object, and that one only. A free
# type-0x101 pedestal (+0x38 0xff) takes it -- the lock the key's number, the
# state 0, the key out of the pack -- and pedestal_put_key stands it there;
# anything else has the key tried on it, and a 3 is "Wrong key!". A key that
# fits says nothing.
# @orig game:0x8005d244 use_item+0x664  status:verified -- tools/useitem.py, put and wrong among 2800 runs of the game's own; held to silv1 and silv2 through tools/chests.py check_pedestal
static func _silviera(w: Dictionary, item: int, c: KFCollision, calls: Array) -> void:
	var k := find_object(w, 0, c)
	if k == -1:
		return
	var o: Dictionary = w["objects"][k]
	if int(o["type"]) == SILVIERA_PEDESTAL:
		if int(o["lock"]) != 0xFF:
			return
		o["lock"] = item
		o["state"] = 0
		w["answer"] = 1
		_take(w, item, calls)
		calls.append(["put_key", k, item])
	elif LOOT.key_test(o, "lock", item) == 3:
		calls.append(["announce", WRONG_KEY])
		w["answer"] = 1


# actor_spot_taken (0x8004d644) over the world's creatures, as the levels'
# entry 2 asks it: the first awake one (current_actor left out -- the
# world's list has none of it), not dying (+0xe 3), whose flags share no bit
# with actor_skip_mask, in range of the point at its radius + r, its height
# as the top and `own` as the point's; a follower (flag 0x10) +0x26 higher,
# and skipped when its +0x22 is current_actor_index; one with flag 0x400000
# at the vertex's place actors.gd asked_at gives (the row's last three, which
# loot.gd _awake puts in). The slot, or -1.
# @orig game:0x8004d644 actor_spot_taken  status:verified -- as the levels' entry 2 asks it from use_item: tools/useitem.py, among 2800 runs of the game's own, the self-test this to it; the vertex's place (flag 0x400000) is actors.gd asked_at's, held with first_at
static func spot_taken(w: Dictionary, x: int, y: int, z: int, r: int, own: int, c: KFCollision) -> int:
	var mask := int(w.get("skip_mask", 4))
	for a in w["creatures"]:
		if int(a[1]) == 3 or int(a[2]) & mask & 0xFF:
			continue
		var ax := int(a[3])
		var ay := int(a[4])
		var az := int(a[5])
		if int(a[2]) & 0x10:
			if int(a[10]) == int(w.get("cur_index", 200)):
				continue
			ay += int(a[11])
		elif int(a[2]) & 0x400000 and a.size() >= 15:
			ax = int(a[12])
			ay = int(a[13])
			az = int(a[14])
		if c.in_range(ax, ay, az, x, y, z, int(a[8]) + r, int(a[9]), own) >= 0:
			return int(a[0])
	return -1


# object_signal (0x800463bc): `sig` handed to every object by its opcode --
# a door's (0..5, 0x1b) lock: an id in 0x96..0xc6 turns over the lock that
# is it with bit 0 off (odd opens, even shuts); else the lock that is it,
# 0xc8 and up lifted to 0xff, below that the door started (+8 1 from 0)
# and from 0x64 lifted too. 0x51's +0x3d and 0x52's, 0x55's and 0x5a's +0x3f
# turn +0x38 between 0 and 0xff; 0x54's, 0xa2's and 0xa3's +0x38 lifted;
# 0x56's +0x3a turns +0x39; 0x58's +0x39 starts it and turns +0x38 between 0
# and 1; 0x59's +0x38 starts it; 0x5f's +0x38 starts it and turns +0x3f. An id
# of 0xff is none.
# @orig game:0x800463bc object_signal  status:verified -- tools/useitem.py signal_check, 280 of 280 runs of the game's own over every level, all 396 records; through level 2's entry 2 among 2800 runs of use_item, the self-test this to it; and what it sets going, in the world's frames after it (tools/worldframe.py --only signal, 20 810 of 20 810 over 28 levels)
static func object_signal(w: Dictionary, sig: int) -> void:
	sig &= 0xFF
	if sig == 0xFF:
		return
	var turned := ((sig + 0x6A) & 0xFF) < 0x31
	for o in w["objects"]:
		if o == null:
			continue
		var op := int(o["op"])
		if op <= 5 or op == 0x1B:
			if turned:
				if int(o["lock"]) & 0xFE == sig:
					o["lock"] = int(o["lock"]) ^ 1
			elif int(o["lock"]) == sig:
				if sig >= 0xC8:
					o["lock"] = 0xFF
				elif int(o["state"]) == 0:
					o["state"] = 1
					if sig >= 0x64:
						o["lock"] = 0xFF
		elif op == 0x51:
			if int(o["b3d"]) == sig:
				o["lock"] = 0xFF if int(o["lock"]) == 0 else 0
		elif op == 0x52 or op == 0x55 or op == 0x5A:
			if int(o.get("b3f", 0xFF)) == sig:
				o["lock"] = 0xFF if int(o["lock"]) == 0 else 0
		elif op == 0x54 or op == 0xA2 or op == 0xA3:
			if int(o["lock"]) == sig:
				o["lock"] = 0xFF
		elif op == 0x56:
			if int(o["h3a"]) & 0xFF == sig:
				o["b39"] = 0xFF if int(o["b39"]) == 0 else 0
		elif op == 0x58:
			if int(o["b39"]) == sig:
				o["state"] = 1
				o["lock"] = 1 if int(o["lock"]) == 0 else 0
		elif op == 0x59:
			if int(o["lock"]) == sig:
				o["state"] = 1
		elif op == 0x5F:
			if int(o["lock"]) == sig:
				o["state"] = 1
				o["b3f"] = 1 if int(o.get("b3f", 0xFF)) == 0 else 0


# take_item on the pack, and the level's entry 11 when one was taken.
# @port helper -- KFItems.take_item, which is the game's, and the hook it calls logged
static func _take(w: Dictionary, item: int, calls: Array) -> void:
	var inv: KFItems = w["inv"]
	if inv.take_item(item):
		calls.append(["hook", "take"])


# find_object (0x80045c7c) from the player's feet along the facing, as
# use_item asks it -- 0x320 past the type's reach, 0x6a4 as the point's
# height, within 0x200: from slot `start` on, the first object whose type is
# not 0xff in range and, but for type 0x95, faced. A class-0x1b door is asked
# from 0x700 ahead of the point along its own yaw, a class-0 one from 0x700
# behind and a class-1 one from 0x400 behind, the record's +0xc its top;
# anything else from the point, the type's +8 its top.
# @orig game:0x80045c7c find_object  status:verified -- through use_item, tools/useitem.py: 2800 of 2800 runs of the game's own over every level, the doors among them
static func find_object(w: Dictionary, start: int, c: KFCollision) -> int:
	var pos: Array = w["pos"]
	var objs: Array = w["objects"]
	for k in range(maxi(start, 0), objs.size()):
		var o = objs[k]
		if o == null or int(o["type"]) == 0xFF:
			continue
		var cls := int(o["cls"])
		var door := cls == 0x1B or cls == 0 or cls == 1
		var x := int(pos[0])
		var z := int(pos[2])
		var top := int(o["top"])
		if door:
			var off := 0x700 if cls == 0x1B else (-0x700 if cls == 0 else -0x400)
			x += (c.game_cos(int(o["yaw"])) * off) >> 12
			z += (c.game_sin(int(o["yaw"])) * off) >> 12
			top = int(o["height"])
		if c.in_range(int(o["x"]), int(o["y"]), int(o["z"]), x, int(pos[1]), z,
				int(o["reach"]) + FIND_ADD, top, FIND_OWN) < 0:
			continue
		if not door and int(o["type"]) == 0x95:
			return k
		var ang := KFWeapon.s16(c.vec_angle(PLAYER._s32(int(o["x"]) - x), PLAYER._s32(int(o["z"]) - z)))
		var d := (int(w["facing"]) - ang) & 0xFFF
		if d <= FIND_TOL or d >= 0x1000 - FIND_TOL:
			return k
	return -1


# find_free_slot (0x80046034) over the world: of `count` slots from `start`,
# the first whose type is 0xff, else the oldest by `counter` minus its +0x3c,
# mod 0x10000; -1 when none is older than now, where the game's answer is 0.
# @orig game:0x80046034 find_free_slot  status:verified -- through use_item's Orladin arm, tools/useitem.py among 2800 runs of the game's own; and tools/routines.py free_slot_cases, 400 of 400 calls of the game's own over strewn rings, counts, counters (-1 among them), types and ages; the self-test
static func free_slot(w: Dictionary, start: int, count: int, counter: int) -> int:
	var chosen := -1
	var age := 0
	for k in range(start, start + count):
		var o = w["objects"][k]
		if o == null or int(o["type"]) == 0xFF:
			return k
		if counter == -1:
			continue
		var d := counter - int(o["h3c"])
		if d < 0:
			d += 0x10000
		if age < d:
			chosen = k
			age = d
	return chosen
