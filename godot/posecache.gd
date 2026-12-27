class_name KFPoseCache
extends RefCounted
# The twelve slots the game keeps posed vertices in (0x801aab64, 0x14 bytes
# each): which of the models it draws this frame are posed. One that finds no
# slot free is drawn as its own vertices stand, and the weapon in the hand not
# at all. The poses themselves are anim.gd's, worked out afresh each time;
# here is only who has a slot.
#
# render_frame ages the slots, the weapon asks first, then render_walk's
# creatures, objects and effects as they are drawn, and its last call frees
# what nothing asked for: a slot is held through the frame after its last.
#
# @exe game

const SLOTS := 12
const HELD := -1                     # the weapon's owner; a creature's is its slot
const OBJECT := 0x1000               # and an object's or an effect's from these up
const EFFECT := 0x2000
const NOBODY := -2                   # a skin that asks for no slot

static var age := PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])      # +0: 0 free, 1 last frame's, 2 this one's
static var model := PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])    # +2
static var owner := PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])    # +0x10
static var at := {}                  # an owner -> its slot, the word +0x10 points back at
static var vain := {}                # the owners that asked this frame and got none
static var skins := {}               # an owner -> the KFAnim skin it is drawn with


# Every slot in use last frame's.
# @orig game:0x80043858 pose_cache_age  status:verified -- tools/posecache.py: every slot after every one of 1440 frames of the game's own, 120 runs over the snapshots; the self-test this to it
static func begin() -> void:
	vain = {}
	for i in SLOTS:
		if age[i] != 0:
			age[i] = 1


# A slot freed, its owner's word 0.
# @orig game:0x80043894 free_object_resource  status:verified -- by the same frames; the vertices' memory is Godot's
static func let_go(i: int) -> void:
	age[i] = 0
	at.erase(owner[i])


# A slot for `who`'s model `m` this frame: 1 for a model with no animation,
# which gives up the slot its owner had; the owner's own, whatever model was in
# it; the first free one; or 0, and it goes unposed. The game's memory for the
# vertices -- 77 KB, where the twelve largest there are would take 94 -- can
# run out before the slots do, and then all twelve are freed at once
# (pose_cache_flush): the port's does not.
# @orig game:0x800431e8 model_animate  status:verified -- its slots, by the same frames: every answer, 13 796 asked for; the vertices are KFAnim's
# @orig game:0x800439b0 pose_cache_take  status:verified -- the first of the twelve that is free, by the same frames, 1 791 asked in vain
static func ask(who: int, m: int, moves: bool) -> int:
	var i: int = at.get(who, -1)
	if not moves:
		if i >= 0:
			let_go(i)
		return 1
	if i < 0:
		i = age.find(0)
		if i < 0:
			vain[who] = true
			return 0
		owner[i] = who
		at[who] = i
	model[i] = m
	age[i] = 2
	return 2


# The slots nothing asked for this frame freed.
# @orig game:0x80043940 resource_sweep  status:verified -- by the same frames, every slot after each
static func sweep() -> void:
	for i in SLOTS:
		if age[i] == 1:
			let_go(i)


# All twelve free, as a level torn down leaves them.
# @orig game:0x800438e0 pose_cache_flush  status:verified -- every run of the same check begins with it
static func flush() -> void:
	for i in SLOTS:
		if age[i] != 0:
			let_go(i)
	vain = {}
	skins = {}
	KFAnim.cuts = {}


# Whether `who` was left without a slot this frame -- with F4 on none is
# (IMPROVEMENTS.md 7), nor where every model is given (models.gd), as the
# checks' pictures of the game are made with a slot for each.
# @port helper -- what the draws ask of the frame's answers
static func unposed(who: int) -> bool:
	return KFModels.on and not KFGame.enhanced and vain.has(who)


# The owner of an object's skin, by its node's name -- a letter and its slot.
# @port helper -- the word at the record's +0x20, by the slot
static func object(nd: Node) -> int:
	var nm := str(nd.name)
	return OBJECT + nm.substr(1).to_int() if nm.length() == 4 and nm.substr(1).is_valid_int() else NOBODY


# The skins of those that lost their slot this frame, or have one again, moved
# to what they are to look like.
# @port engine -- the frame's answers onto what is on the screen
static func shown(before: Dictionary) -> void:
	for who in before.keys() + vain.keys():
		var sk = skins.get(who)
		if sk != null and before.has(who) != vain.has(who):
			KFAnim.animate(sk, int(sk["want"][0]), int(sk["want"][1]))
