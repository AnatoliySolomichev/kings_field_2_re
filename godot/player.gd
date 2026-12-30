extends Node3D
# Movement, transcribed from the game's own player_vertical at 0x8002ed60.
#
#   F1  walk / fly      G  the collision, drawn      Esc  release the mouse
#   the game's buttons on the emulator's keys (godot/pad.gd): arrows, Q/R, Z, X...
#   Shift  faster       PgUp/PgDn  up / down, flying
#
# This was a guess -- "take the floor from the position you tried to reach and
# snap to it" -- and then briefly a different mistake: `player_move` at
# 0x8002f320, read carefully out of the MIPS and wrong about which routine
# matters. A recording settled it: that one ran 69 times in a whole session,
# every time in the knockback after dying, while the player walked about for
# eight hundred frames without it.
#
# What walking actually does is not a physics model. Each frame the height moves
# toward the surface by a limited amount, and inside 0x80 it is *placed* on the
# surface exactly:
#
#   d = surface - y            (Y is down, so d < 0 means the ground is higher)
#   |d| < 0x80      y = surface        placed, not eased
#   |d| < 0x100     y += 0x80  toward it
#   |d| < 0x200     y += 0x100
#   |d| < 0x400     y += 0x200 rising only
#   d < -0x400      state 0x20: launched upward at -0x96, decaying by 0x0a
#   d >  0x400      state 0x40: a fall from 0x28, gaining 0x28 a frame
#   0x200 < d       state 0x10: a shorter drop, gaining 0x50 -- twice as fast
#
# Descending also asks the collision at y+1 first and stays put if that is
# blocked -- which is what keeps you on a bridge instead of dropping to the
# floor of the room beneath it. State 0x40 is the one that tests the collision
# mask rather than the surface, so it is what carries you off a ledge.
#
# So there is no gravity while walking and no jump: you are carried up steps and
# down them at a fixed rate, and only a gap wider than 0x400 becomes a fall.
#
# Flying moves the position directly and asks the collision nothing, which is
# the point -- this level has rooms the game never lets anyone reach.
#
# Every constant below is read off the code and checked against the game:
# emu/bp15.lua watched the player's own coordinates and named each instruction
# that stores the height, and tools/movement.py picks the same one on 48 of 48.
#
# The horizontal is read now too, and checked the same way: over three minutes of
# ordinary play, tools/replay.py reproduces 6682 of 6682 frames of the height and
# 6186 of 6682 of the ground move -- and every one of the 496 that differ is a
# frame where the step is blocked, which is the wall slide. That is the one piece
# still missing: the game turns a refused step along the wall's own facing, out
# of 0x801e6498 and 0x801e649c, and tools/collision.py does not compute those.
# Walking into a wall therefore stops dead here where the game would slide.
# *Update:* the refusals and the slides were read since -- _horizontal below,
# 124 891 of 125 116 ground frames of the recording.
#
# @exe game

const UNIT := 1000.0
const CELL := 2048.0
const LOOT := preload("res://loot.gd")   # fixed_madd and angle_lerp, for a scene's walk
const HOLD := preload("res://hold.gd")
const SPEED_MAX := 200               # 0x801b2664 in the recorded session; the
                                     # acceleration is a quarter of it, the decay an eighth
const SPEED_MAX_RUN := 400           # not the game's -- its run is USE held, to 336
                                     # (frame_caps); Shift, with F4 on (IMPROVEMENTS.md 3)
const FLY := 9000.0
const STEP_UP := 0x500               # player_horizontal: the most a step may climb
const SHRINK := 0x16                 # and how much shorter each retry is
const AROUND := 0x370                # how far past an object's radius the push-out goes
const STEEP_PUSH := 0x40             # the least push a taken step gains
const CREATURE_BIT := 0x10           # collide_query's mask bit for a creature
const PLAYER_ACTOR_MASK := 4         # 0x8018faa8 while the player moves
const RECT_TRIES := [0x400, 0x400, 0x3E8, 0x3E8, 0x418, 0x418]   # the turns back
                                     # along a rectangle's axes, one a try
const PITCH_LIMIT := 0x2bc           # player_look stops the pitch here, either way
const EYE := 1.6
# Read off the code, no longer a guess. The game's clock is the vertical blank:
# vblank_tick (0x80019570), hooked to root counter 3 by 0x8001a438, adds one to
# 0x801c12ec every blank -- and one minute of play to 0x801b2588 every 3600 of
# them, so 60 a second. render_frame ends every pass of game_main's loop with
# frame_limit (0x80019614), which calls VSync(0) until that count reaches 4 and
# then zeroes it: **a frame lasts at least four blanks, so the game runs at 15
# frames a second**, slower only when a frame's own work overruns. This was 30
# for a long time, from two wall-clock measurements an uncapped emulator could
# not give -- which made the port walk and turn twice as fast as the game.
const TICK_HZ := 15.0

# player_vertical's own constants, at the addresses named
const V_START := 0x28                # 0x8002f254, the seed for either fall
const V_ACCEL_SHORT := 0x50          # 0x8002ee20, state 0x10
const V_ACCEL_LONG := 0x28           # 0x8002ef18, state 0x40 -- the longer fall
const V_ACCEL_RISE := 0xA            # 0x8002eebc, state 0x20
const V_RECOIL := 0x12C              # 0x8002f0ac, state 0x50
const V_LAND_SLACK := 0x64           # 0x8002ee2c
const V_SQUASH := 0x200              # 0x8002efec
const FALL_HURTS := 0x1E0            # 0x8002ef74
const V_LAUNCH := -0x96              # 0x8002f1ac
const V_LAUNCH_FAST := -0x12C        # 0x8002f1b4: from a step of 0xc9 or more (player_speed_mag)

# The head bob, 0x8002f298. The phase accumulates the walking speed every frame
# and the height follows a *rectified* sine -- two lifts a stride, one a footfall.
# It accumulates whether or not the step was taken, which is why walking into a
# wall still bobs the camera. That is the game's behaviour, so it is the port's.
const BOB_SHIFT := 5                 # 0x8002f2c4
const EYE_UNITS := 1600.0            # 0x640 at 0x80028e10

# The buttons come through the game's own binding table now -- see godot/pad.gd
# and BOOT.md. player_controller (0x80030fcc) reads the pad once a frame, keeps
# the word at 0x801b265c and hands it to player_walk and player_turn, which ask
# the table which button each of their slots holds. With the default scheme
# that is: forward and back on UP and DOWN, strafe on L1 and R1, turn on LEFT
# and RIGHT, and this port's keyboard stands in for those.
# The turn, read off player_look (0x8002f5c0) and the cap the controller sets
# before calling it (0x80031194). It is the same shape as the walk: a rate that
# ramps towards a cap by a quarter of it each frame and decays to zero by the
# same quarter, and the facing is that rate added to 0x801b2612 every frame,
# wrapped to 0xfff.
#
# The cap is not constant, and this is a thing a player can feel: 0x28 standing
# still and 0x20 with forward or back held (0x800311a8 writes 0x28 only when
# neither `bind_forward` nor `bind_back` is down). So you turn about a fifth
# faster when you are not walking. Out of 0x1000 to the circle, 0x20 is 2.81
# degrees a frame and 0x28 is 3.52.
#
# And a third: while turn_slow_timer (0x801b2566, player_take_hit's effect 5)
# is running, 0x80031254 halves the cap every frame and counts it down --
# frame_caps, with the run.
# Dying, out of player_controller. All 128 ai_slots go to 0xff, and then
# either item 107 -- "this crystal gives total recovery to the injured body and
# mind" -- is consumed and the player is put back at a fixed spot, or the
# character is made anew and the story flags are cleared.
#
# -0x3a80 is -128 * 117, and 117 is the height byte of cell (57, 24) on level
# 0, so the spot is a real place with the floor under it.
const REVIVE_ITEM := 107             # 0x6b, at 0x8002a558 in player_controller
const REVIVE_POS := Vector3i(0x1C800, -0x3A80, 0xC000)
const REVIVE_FACING := 0x2D5
const REVIVE_LAYER := 5

const TURN_MAX_STILL := 0x28         # 0x800311a8
const TURN_MAX_MOVING := 0x20        # 0x8003118c

var coll := KFCollision.new()
var have_coll := false
# view_table (0x801aec84), which render_frame builds every frame from the pose
# view_pose_set keeps and render_walk asks before it draws (KFView.frame)
var view := KFView.new()
var flying := true
# 0x801b2610, the view pitch, 0x1000 to the turn and positive looking down, and
# 0x801b264e, the rate player_look drives it by.
var pitch := 0
var pitch_rate := 0
var look_acc := 0.0
# the position the game would keep: world units, Y increasing downward
var gx := 0
var gy := 0
var gz := 0
# the vertical state machine: the byte at 0x801b25e8 and the s16 at 0x801b2656
var vstate := 0
var vvel := 0
var step := Vector3i.ZERO          # 0x801b2600: the last step player_horizontal took, x z, and player_vertical's y
# 0x801b2644: the floor the player stands on, as collision_layer_offset was
# when player_horizontal last took a step -- 0 the cell's lower layer, 5 its
# upper; new_character and the crystal's revive put 5 (0x8002b614,
# 0x80031dcc). use_item's truth glass asks it.
var layer := 5
# 0x801b2648 and 0x801b2646: the two ground speeds the ramp drives;
# 0x801b264a, the magnitude of the step they come to
var fwd_speed := 0
var stf_speed := 0
var speed_mag := 0
# 0x801b264c, the turn rate the ramp drives, and 0x801b2612, the facing itself
var turn_rate := 0
var facing := 0
# view_angles (0x801b2608), the sums as the controller's end leaves them
# (_end_view), unmasked: what the casts aim along and the effects are handed.
# A cast in player_turn comes before this frame's turn, so it is last frame's.
var seen := [0, 0, 0]
# 0x801b265c and 0x801b265e, the button word player_controller read this frame
# and the one of the frame before (_pad_frame)
var buttons_now := 0
var buttons_prev := 0
# 0x801b2652 and 0x801b2650: the bob's phase and the lift it produces
var bob_phase := 0
var bob := 0
var acc := 1.0 / TICK_HZ             # a level's first frame is run before anything of it is drawn
var last_surface := KFCollision.NO_SURFACE
# What the panel shows (hud.gd): HP 0x801b24fc, MP 0x801b2500, and the weapon
# and magic meters 0x801b2502 and 0x801b2506, full at 5000. A new character has
# 50 and 30, the weapon's meter 0 (equip_weapon) and the magic one what it was:
# 0 as a game begins. While comparing they follow the game's.
var hp := 50
var hp_max := 50
var mp := 30
var weapon_meter := 5000
var magic_meter := 0                # game_main's block_zero: a new game fills it from nothing
# What a blow leaves behind (tools/knock.py): player_state (0x801b25e5) 0x10
# while knocked back and 0x12 while stunned; the push (player_velocity,
# 0x801b266c); the tilt the view gets (0x801b2618, pitch yaw roll) and its
# velocity (0x801b2674); the landing's crouch (0x801b2654) and the view's nod
# while falling (0x801b2628); the flash's length (0x801b265a).
var pstate := 0
# 0x801b25ee: warp_to sets it 1 for a record below 0xc; the levels' entry 3
# read it at the warp's arrival and clear it once the player steps out
var warped := 0
var push := [0, 0, 0]
var tilt := [0, 0, 0]
var tilt_vel := [0, 0, 0]
var crouch := 0
# The three planes the last tile_collision left -- collision opcodes 0x17,
# 0x18 (the water) and 0x19; 100000 where its shape had none --
# surface_plane_17, _18 and _19 (0x801e6484, 0x801e647c, 0x801e6480), and
# what plane_depth_check makes of them against the eye: depth_under_plane_18
# and _19 (0x801b2638, 0x801b263c) and camera_height (0x801b2640), 0x2710
# as sub_80028e9c leaves them.
var planes := [KFCollision.NO_SURFACE, KFCollision.NO_SURFACE, KFCollision.NO_SURFACE]
var depth18 := 0x2710
var depth19 := 0x2710
var eye_room := 0x2710
var fell := 0                       # 0x801b25ed: player_move's fall to death, which player_restore clears
# A scene's walk (states 7, 8, 9; KFScenes): the view's third set of offsets
# (0x801b2620, pitch yaw roll), which player_controller adds into
# view_angles with the tilt and the nod; the view's own roll (0x801b2614);
# the state's scene (0x801b266c) and the walk's count (0x801b266d), the two
# bytes of the push's first halfword; and the view as the walk began: the
# pitch and the facing in the push's other two, the roll at 0x801b2672, and
# the halfword after it, 0, in the pitch's tilt velocity. A throw that names
# no push of its own (_plane_depth's) goes by what a scene left there.
var scene_tilt := [0, 0, 0]
var roll := 0
var scene_arg: int:
	get: return int(push[0]) & 0xFF
	set(v): push[0] = KFWeapon.s16((int(push[0]) & 0xFF00) | (v & 0xFF))
var walk: int:
	get: return (int(push[0]) >> 8) & 0xFF
	set(v): push[0] = KFWeapon.s16((int(push[0]) & 0xFF) | ((v & 0xFF) << 8))
var saved_roll := 0
var dip := 0
var flash := 0
# The hit's flash itself, 0x801b2658: 0xdac from apply_damage, 0x960 from the
# poison; sub_80030e14 takes `flash` off it every frame and adds red over the
# screen by it.
var flash_colour := 0
var light_frames := 0               # how many flash_frame has drawn, for the checks
var flash_rgb := []                  # a light ramp's colour this frame (flash_frame), else []
# What player_recalc_stats leaves (KFEquip.recalc, recalc_stats below): the
# eight offense ratings a blow carries (0x801b2538), the eight defence ones a
# hit meets (0x801b254a), the effective stat (0x801b2524) both scale by, and
# the five working skills (0x801b2526) the magic meter refills by. A fresh
# character's: the excellector's offense (weapon 0), the leather plate's
# [13, 6, 4] and 20.
var offense: Array = [39, 32, 9, 0, 0, 0, 0, 0]
var defence: Array = [13, 6, 4, 0, 0, 0, 0, 0]
var stat := 20
var working: Array = [0, 0, 0, 0, 10]
# What is worn, 0x801b25d4..0x801b25da, 0xff for nothing: new_character puts
# the leather plate (42) in the second (0x8002bb84(0x2a, 1)).
var worn: Array = [0xFF, 42, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]
var equip := KFEquip.new()
# The magic in hand and the button's spell or thing (0x801b25ab, 0x801b25ac,
# 0x801b25ad): new_character clears all three, and every snapshot has them so.
var spell_a := 0xFF
var spell_b := 0xFF
var item_b := 0xFF
# equip_armour's slots 0..6 are the worn bytes 0x801b25d4, d5, d7, d8, d6, d9
# and da -- head, body, arms, feet, shield and the two items
const WORN_OF_SLOT := [0, 1, 3, 4, 2, 5, 6]
const NO_WEAPON := 0xFF
# The weapon in hand (0x801b25af) and its swing (tools/weapon.py): the clock
# 0x801b25a4, the pause 0x801b24f3, the hit and sound times 0x801b25a6 and
# 0x801b25a8, the strength 0x801b2504; the meter is weapon_meter. The
# character's level and experience (award_exp), and 0x801b2508, the strong
# blows counted towards the stat.
var weapon_id := 0
var wstate := {"clock": -1, "meter": 5000, "pause": 0, "hit": 0,
	"sound": 0, "strength": 0}
# The combination (player_turn 0x80030298): 0x801b25aa, the frames left for
# the next press, as time, and the pointer 0x801b258c as next.
var combo := {"time": 0, "next": 0}
# Every bit a rendered frame newly pressed, kept until a game frame reads the
# pad (_pad_frame): a press shorter than a game frame, or one between two.
var edge_latch := 0
var character := {}
var strong_hits := 0
# Dying (player state 0x11): the frames counted at 0x801b261e, and the fade
# screen_fade (KFGame) takes the screen down with; the inventory (inventory_a
# and _b, KFItems), whose crystal (item 107) revives, and the gold (player_gold).
var death_frames := 0

# Where the game keeps each of the fields above that it has, for what holds
# the port to the game's own code byte for byte (tools/against.py, the
# self-test's _against): [address, bytes, signed, field, element or -1] --
# the element an array's index, or a dictionary's key.
# One the port works out rather than keeps is mem_set's.
const MEM := [
	[0x801B24FA, 2, false, "hp_max", -1], [0x801B24FC, 2, false, "hp", -1],
	[0x801B25E5, 1, false, "pstate", -1], [0x801B25E8, 1, false, "vstate", -1],
	[0x801B25F0, 4, true, "gx", -1], [0x801B25F4, 4, true, "gy", -1],
	[0x801B25F8, 4, true, "gz", -1],
	[0x801B2618, 2, true, "tilt", 0], [0x801B261A, 2, true, "tilt", 1],
	[0x801B261C, 2, true, "tilt", 2], [0x801B261E, 2, true, "death_frames", -1],
	[0x801B2608, 2, true, "seen", 0], [0x801B260C, 2, true, "seen", 2],
	[0x801B2656, 2, true, "vvel", -1], [0x801B2658, 2, false, "flash_colour", -1],
	[0x801B265A, 2, true, "flash", -1],
	[0x801B266C, 2, true, "push", 0], [0x801B266E, 2, true, "push", 1],
	[0x801B2670, 2, true, "push", 2],
	[0x801B2674, 2, true, "tilt_vel", 0], [0x801B2676, 2, true, "tilt_vel", 1],
	[0x801B2678, 2, true, "tilt_vel", 2],
	[0x801B2650, 2, true, "bob", -1], [0x801B2654, 2, true, "crouch", -1],
	[0x801B2638, 4, true, "depth18", -1], [0x801B263C, 4, true, "depth19", -1],
	[0x801B2640, 4, true, "eye_room", -1], [0x801B25ED, 1, false, "fell", -1],
	[0x801E6484, 4, true, "planes", 0], [0x801E647C, 4, true, "planes", 1],
	[0x801E6480, 4, true, "planes", 2],
	[0x801B24FE, 2, false, "character", "mp_max"], [0x801B2500, 2, false, "mp", -1],
	[0x801B255C, 2, false, "poison", -1], [0x801B255E, 2, false, "curse", 0],
	[0x801B2560, 2, false, "curse", 1], [0x801B2562, 2, false, "dark", 0],
	[0x801B2564, 2, false, "dark", 1], [0x801B2566, 2, false, "caps", "slow"],
	[0x801B2568, 2, false, "caps", "paralysis"], [0x801B256A, 2, false, "bonus", 0],
	[0x801B256C, 2, false, "shielded", -1], [0x801B256E, 2, false, "bonus", 1],
	[0x801B2570, 2, false, "light", 0], [0x801B2572, 2, false, "light", 1],
	[0x801B2576, 2, false, "mp_hold", -1], [0x801B2578, 2, false, "bonus", 2],
	[0x801B2652, 2, false, "bob_phase", -1], [0x801B2628, 2, true, "dip", -1],
	[0x801B2646, 2, true, "stf_speed", -1], [0x801B2648, 2, true, "fwd_speed", -1],
	[0x801B264A, 2, false, "speed_mag", -1], [0x801B264C, 2, true, "turn_rate", -1],
	[0x801B264E, 2, true, "pitch_rate", -1], [0x801B265C, 2, false, "buttons_now", -1],
	[0x801B2620, 2, true, "scene_tilt", 0], [0x801B2622, 2, true, "scene_tilt", 1],
	[0x801B2624, 2, true, "scene_tilt", 2], [0x801B24F8, 2, false, "damage_k", -1],
	[0x801B25E9, 1, false, "pending", -1], [0x801B24F5, 1, false, "caps", "run"],
	[0x801B24F6, 2, true, "caps", "mod"],
	[0x801B2610, 2, true, "pitch", -1], [0x801B2612, 2, false, "facing", -1],
	[0x801B2614, 2, false, "roll", -1],
	# what equip_armour, equip_weapon and player_recalc_stats read and write
	[0x801B2516, 2, false, "character", "stat36"], [0x801B2524, 2, false, "stat", -1],
	[0x801B2526, 2, false, "working", 0], [0x801B2528, 2, false, "working", 1],
	[0x801B252A, 2, false, "working", 2], [0x801B252C, 2, false, "working", 3],
	[0x801B252E, 2, false, "working", 4],
	[0x801B2538, 2, false, "offense", 0], [0x801B253A, 2, false, "offense", 1],
	[0x801B253C, 2, false, "offense", 2], [0x801B253E, 2, false, "offense", 3],
	[0x801B2540, 2, false, "offense", 4], [0x801B2542, 2, false, "offense", 5],
	[0x801B2544, 2, false, "offense", 6], [0x801B2546, 2, false, "offense", 7],
	[0x801B254A, 2, false, "defence", 0], [0x801B254C, 2, false, "defence", 1],
	[0x801B254E, 2, false, "defence", 2], [0x801B2550, 2, false, "defence", 3],
	[0x801B2552, 2, false, "defence", 4], [0x801B2554, 2, false, "defence", 5],
	[0x801B2556, 2, false, "defence", 6], [0x801B2558, 2, false, "defence", 7],
	[0x801B255A, 2, false, "resist", -1],
	[0x801B25D4, 1, false, "worn", 0], [0x801B25D5, 1, false, "worn", 1],
	[0x801B25D6, 1, false, "worn", 2], [0x801B25D7, 1, false, "worn", 3],
	[0x801B25D8, 1, false, "worn", 4], [0x801B25D9, 1, false, "worn", 5],
	[0x801B25DA, 1, false, "worn", 6], [0x801B25AF, 1, false, "weapon_id", -1],
	[0x801B24F3, 1, false, "wstate", "pause"], [0x801B2502, 2, false, "weapon_meter", -1],
	[0x801B2502, 2, false, "wstate", "meter"], [0x801B2504, 2, false, "wstate", "strength"],
	[0x801B25A4, 2, true, "wstate", "clock"], [0x801B25AA, 1, false, "combo", "time"],
	[0x801B25B4, 1, false, "guard", -1],
	# what new_character writes besides
	[0x801B24E4, 4, true, "character", "exp"], [0x801B24E8, 4, true, "character", "exp_next"],
	[0x801B24EC, 4, true, "character", "excel"], [0x801B24F0, 1, false, "character", "level"],
	[0x801B24FA, 2, false, "character", "hp_max"], [0x801B2530, 2, false, "character", "wis"],
	[0x801B2534, 4, true, "gold", -1], [0x801B2644, 2, false, "layer", -1],
	[0x801B25AB, 1, false, "spell_a", -1], [0x801B25AC, 1, false, "spell_b", -1],
	[0x801B25AD, 1, false, "item_b", -1],
]
# What the port works out rather than keeps, or keeps elsewhere: the view's
# yaw, 0x801b260a, player_controller's sum (0x80032028) of the facing, the
# tilt's yaw, the scene's (0x801b2622) and the nod's (0x801b262a), which the
# port has no field for and takes as 0 (view_angles); the five skills
# (0x801b2518..), the character's "grow"; the seven worn things' records
# (0x801b25b8.., equip_armour's: armour_table + 32 * (id - 34), 0 for none)
# and the weapon's (held_item_record, equip_weapon's: weapon_table + 68 *
# id), which the port finds by the id; the spells' learnt bytes
# (spell_table's +0, 0x801b77ec + 24 * k), the character's "spells"; the
# story flags (KFTalk.flags) and the level block's byte 0 (KFGame.block);
# casting_spell (0x801b2590), the record of `casting` or 0; play_minutes
# (KFGame.minutes) and 0x801b2522, which the port keeps as a save's
# (KFCard.kept) and nothing reads.
const SPELL_TABLE := 0x801B77EC
const ARMOUR_RECORDS := 0x801E6078        # armour_table less 34 records
const WEAPON_TABLE := 0x801D37A4
const HELD_RECORD := 0x801B2594
const STORY_FLAGS := 0x801BA988
const LEVEL_BLOCK := 0x8018FAD8
const SPELLS := 0x60
const CASTING_SPELL := 0x801B2590
const MEM_WORKED := [[0x801B260A, 2, true],
	[0x801B2518, 2, false], [0x801B251A, 2, false], [0x801B251C, 2, false],
	[0x801B251E, 2, false], [0x801B2520, 2, false],
	[0x801B25B8, 4, false], [0x801B25BC, 4, false], [0x801B25C0, 4, false],
	[0x801B25C4, 4, false], [0x801B25C8, 4, false], [0x801B25CC, 4, false],
	[0x801B25D0, 4, false], [HELD_RECORD, 4, false],
	[STORY_FLAGS + 39, 1, false], [STORY_FLAGS + 45, 1, false],
	[STORY_FLAGS + 0x61, 1, false], [LEVEL_BLOCK, 1, false],
	[CASTING_SPELL, 4, false], [0x801B2588, 4, false], [0x801B2522, 2, false],
	[0x80081868, 2, false], [0x8008186A, 2, false], [0x8008186C, 2, false],
	[0x8008186E, 2, false], [0x80081870, 2, false], [0x80081872, 2, false],
	[0x80081874, 2, false], [0x80081876, 2, false], [0x80081878, 2, false],
	[0x8008187A, 2, false], [0x8008187C, 2, false], [0x8008187E, 2, false],
	[0x80081880, 2, false], [0x80081882, 2, false],
	[0x801B25E2, 1, false], [0x801B25E3, 1, false],
	[0x8009C24C, 4, false], [0x8009C250, 4, false], [0x8009C254, 4, false],
	[0x8009C258, 4, false],
	[SPELL_TABLE + 24 * 0x00, 1, false], [SPELL_TABLE + 24 * 0x01, 1, false], [SPELL_TABLE + 24 * 0x02, 1, false],
	[SPELL_TABLE + 24 * 0x03, 1, false], [SPELL_TABLE + 24 * 0x04, 1, false], [SPELL_TABLE + 24 * 0x05, 1, false],
	[SPELL_TABLE + 24 * 0x06, 1, false], [SPELL_TABLE + 24 * 0x07, 1, false], [SPELL_TABLE + 24 * 0x08, 1, false],
	[SPELL_TABLE + 24 * 0x09, 1, false], [SPELL_TABLE + 24 * 0x0A, 1, false], [SPELL_TABLE + 24 * 0x0B, 1, false],
	[SPELL_TABLE + 24 * 0x0C, 1, false], [SPELL_TABLE + 24 * 0x0D, 1, false], [SPELL_TABLE + 24 * 0x0E, 1, false],
	[SPELL_TABLE + 24 * 0x0F, 1, false], [SPELL_TABLE + 24 * 0x10, 1, false], [SPELL_TABLE + 24 * 0x11, 1, false],
	[SPELL_TABLE + 24 * 0x12, 1, false], [SPELL_TABLE + 24 * 0x13, 1, false], [SPELL_TABLE + 24 * 0x14, 1, false],
	[SPELL_TABLE + 24 * 0x15, 1, false], [SPELL_TABLE + 24 * 0x16, 1, false], [SPELL_TABLE + 24 * 0x17, 1, false],
	[SPELL_TABLE + 24 * 0x18, 1, false], [SPELL_TABLE + 24 * 0x19, 1, false], [SPELL_TABLE + 24 * 0x1A, 1, false],
	[SPELL_TABLE + 24 * 0x1B, 1, false], [SPELL_TABLE + 24 * 0x1C, 1, false], [SPELL_TABLE + 24 * 0x1D, 1, false],
	[SPELL_TABLE + 24 * 0x1E, 1, false], [SPELL_TABLE + 24 * 0x1F, 1, false], [SPELL_TABLE + 24 * 0x20, 1, false],
	[SPELL_TABLE + 24 * 0x21, 1, false], [SPELL_TABLE + 24 * 0x22, 1, false], [SPELL_TABLE + 24 * 0x23, 1, false],
	[SPELL_TABLE + 24 * 0x24, 1, false], [SPELL_TABLE + 24 * 0x25, 1, false], [SPELL_TABLE + 24 * 0x26, 1, false],
	[SPELL_TABLE + 24 * 0x27, 1, false], [SPELL_TABLE + 24 * 0x28, 1, false], [SPELL_TABLE + 24 * 0x29, 1, false],
	[SPELL_TABLE + 24 * 0x2A, 1, false], [SPELL_TABLE + 24 * 0x2B, 1, false], [SPELL_TABLE + 24 * 0x2C, 1, false],
	[SPELL_TABLE + 24 * 0x2D, 1, false], [SPELL_TABLE + 24 * 0x2E, 1, false], [SPELL_TABLE + 24 * 0x2F, 1, false],
	[SPELL_TABLE + 24 * 0x30, 1, false], [SPELL_TABLE + 24 * 0x31, 1, false], [SPELL_TABLE + 24 * 0x32, 1, false],
	[SPELL_TABLE + 24 * 0x33, 1, false], [SPELL_TABLE + 24 * 0x34, 1, false], [SPELL_TABLE + 24 * 0x35, 1, false],
	[SPELL_TABLE + 24 * 0x36, 1, false], [SPELL_TABLE + 24 * 0x37, 1, false], [SPELL_TABLE + 24 * 0x38, 1, false],
	[SPELL_TABLE + 24 * 0x39, 1, false], [SPELL_TABLE + 24 * 0x3A, 1, false], [SPELL_TABLE + 24 * 0x3B, 1, false],
	[SPELL_TABLE + 24 * 0x3C, 1, false], [SPELL_TABLE + 24 * 0x3D, 1, false], [SPELL_TABLE + 24 * 0x3E, 1, false],
	[SPELL_TABLE + 24 * 0x3F, 1, false], [SPELL_TABLE + 24 * 0x40, 1, false], [SPELL_TABLE + 24 * 0x41, 1, false],
	[SPELL_TABLE + 24 * 0x42, 1, false], [SPELL_TABLE + 24 * 0x43, 1, false], [SPELL_TABLE + 24 * 0x44, 1, false],
	[SPELL_TABLE + 24 * 0x45, 1, false], [SPELL_TABLE + 24 * 0x46, 1, false], [SPELL_TABLE + 24 * 0x47, 1, false],
	[SPELL_TABLE + 24 * 0x48, 1, false], [SPELL_TABLE + 24 * 0x49, 1, false], [SPELL_TABLE + 24 * 0x4A, 1, false],
	[SPELL_TABLE + 24 * 0x4B, 1, false], [SPELL_TABLE + 24 * 0x4C, 1, false], [SPELL_TABLE + 24 * 0x4D, 1, false],
	[SPELL_TABLE + 24 * 0x4E, 1, false], [SPELL_TABLE + 24 * 0x4F, 1, false], [SPELL_TABLE + 24 * 0x50, 1, false],
	[SPELL_TABLE + 24 * 0x51, 1, false], [SPELL_TABLE + 24 * 0x52, 1, false], [SPELL_TABLE + 24 * 0x53, 1, false],
	[SPELL_TABLE + 24 * 0x54, 1, false], [SPELL_TABLE + 24 * 0x55, 1, false], [SPELL_TABLE + 24 * 0x56, 1, false],
	[SPELL_TABLE + 24 * 0x57, 1, false], [SPELL_TABLE + 24 * 0x58, 1, false], [SPELL_TABLE + 24 * 0x59, 1, false],
	[SPELL_TABLE + 24 * 0x5A, 1, false], [SPELL_TABLE + 24 * 0x5B, 1, false], [SPELL_TABLE + 24 * 0x5C, 1, false],
	[SPELL_TABLE + 24 * 0x5D, 1, false], [SPELL_TABLE + 24 * 0x5E, 1, false], [SPELL_TABLE + 24 * 0x5F, 1, false]]
# held_item_record as it was given, for no weapon in hand, which leaves it;
# the game's startup leaves it at 0x8009f5c4 (sub_8002b64c), a default
# record with no weapon, until equip_weapon or a save points it elsewhere
const HELD_DEFAULT := 0x8009F5C4
var _held_given := HELD_DEFAULT


# MEM and the pack's first array (0x800c85e8, 150 counts), for what holds the
# port to the game's own code over item_consume (tools/against.py).
# @port check -- MEM plus inventory_a's counts
func mem_fields() -> Array:
	var out := MEM.duplicate(true)
	for i in KFItems.COUNT:
		out.append([0x800C85E8 + i, 1, false, "inventory", i])
	return out


# The fields MEM_WORKED names, put as the game's bytes would leave them.
# @port check -- MEM_WORKED's fields put back where the port keeps them, for tools/against.py's cases
func mem_set(addr: int, v: int) -> void:
	if addr == 0x801B260A:
		facing = (v - int(tilt[1]) - int(scene_tilt[1])) & 0xFFF
	elif addr >= 0x801B2518 and addr <= 0x801B2520:
		var g: Array = (character.get("grow", [0, 0, 0, 0, 0]) as Array).duplicate()
		g[(addr - 0x801B2518) >> 1] = v
		character["grow"] = g
	elif addr == HELD_RECORD:
		_held_given = v
	elif addr >= SPELL_TABLE and addr < SPELL_TABLE + 24 * 0x60:
		var sp: Array = (character.get("spells", []) as Array).duplicate()
		var k := (addr - SPELL_TABLE) / 24
		while sp.size() <= k:
			sp.append(0)
		sp[k] = v
		character["spells"] = sp
	elif addr >= STORY_FLAGS and addr < STORY_FLAGS + KFTalk.FLAG_COUNT:
		if KFTalk.flags.size() < KFTalk.FLAG_COUNT:
			KFTalk.flags.resize(KFTalk.FLAG_COUNT)
			for i in KFTalk.FLAG_COUNT:
				KFTalk.flags[i] = int(KFTalk.flags[i]) if KFTalk.flags[i] != null else 0
		KFTalk.flags[addr - STORY_FLAGS] = v
	elif addr == LEVEL_BLOCK:
		KFGame.block = [v, v, v, 0xFF, 0xFF]
	elif addr == CASTING_SPELL:
		var k := (v - SPELL_TABLE) / 24
		casting = k if v >= SPELL_TABLE and k < SPELLS and (v - SPELL_TABLE) % 24 == 0 else -1
	elif addr == 0x801B2588:
		KFGame.minutes = v
	elif addr == 0x801B2522:
		KFCard.kept["b2522"] = PackedByteArray([v & 0xFF, (v >> 8) & 0xFF])
	elif addr >= 0x80081868 and addr <= 0x80081882 and (addr & 1) == 0:
		if KFPad.binding.is_empty():
			KFPad.apply()
		KFPad.binding[(addr - 0x80081868) >> 1] = v
	elif addr == 0x801B25E2:
		KFPad.action_type = v & 0xFF
	elif addr == 0x801B25E3:
		KFPad.move_type = v & 0xFF
	elif addr >= 0x8009C24C and addr <= 0x8009C258 and (addr & 3) == 0:
		KFPad.menu_buttons[(addr - 0x8009C24C) >> 2] = v


# @port check -- the fields MEM_WORKED names, as the game's bytes would hold them
func mem_get(addr: int) -> int:
	if addr == 0x801B260A:
		return int(view_angles()[1])
	if addr >= 0x801B2518 and addr <= 0x801B2520:
		var g: Array = character.get("grow", [0, 0, 0, 0, 0])
		return int(g[(addr - 0x801B2518) >> 1])
	if addr >= 0x801B25B8 and addr <= 0x801B25D0:
		var id := int(worn[(addr - 0x801B25B8) >> 2])
		return 0 if id == 0xFF else ARMOUR_RECORDS + 32 * id
	if addr == HELD_RECORD:
		return _held_given if weapon_id == NO_WEAPON else WEAPON_TABLE + 68 * weapon_id
	if addr >= SPELL_TABLE and addr < SPELL_TABLE + 24 * 0x60:
		var sp: Array = character.get("spells", [])
		var k := (addr - SPELL_TABLE) / 24
		return int(sp[k]) if k < sp.size() else 0
	if addr >= STORY_FLAGS and addr < STORY_FLAGS + KFTalk.FLAG_COUNT:
		var i := addr - STORY_FLAGS
		return int(KFTalk.flags[i]) if i < KFTalk.flags.size() else 0
	if addr == LEVEL_BLOCK:
		return int(KFGame.block[0]) if not KFGame.block.is_empty() else _level()
	if addr == CASTING_SPELL:
		return 0 if casting < 0 else SPELL_TABLE + 24 * casting
	if addr == 0x801B2588:
		return KFGame.minutes
	if addr == 0x801B2522:
		var b := KFCard.kept_bytes("b2522", 2)
		return int(b[0]) | int(b[1]) << 8
	if addr >= 0x80081868 and addr <= 0x80081882 and (addr & 1) == 0:
		if KFPad.binding.is_empty():
			KFPad.apply()
		return int(KFPad.binding[(addr - 0x80081868) >> 1])
	if addr == 0x801B25E2:
		return KFPad.action_type
	if addr == 0x801B25E3:
		return KFPad.move_type
	if addr >= 0x8009C24C and addr <= 0x8009C258 and (addr & 3) == 0:
		return int(KFPad.menu_buttons[(addr - 0x8009C24C) >> 2])
	return 0
var fade := 0
var inventory := KFItems.new()
var gold := 0
# object_give writes the view's pitch (0x801b2608) itself while it runs:
# -1 when camera_pose's own goes, else the angle the view is drawn at.
var view_pitch := -1
# The USE button held (player_turn, 0x8003002c): both meters drain, and
# damage_scale (0x801b24f8), the K the stat's share of the defence is scaled
# by in damage_of_type, falls; the magic meter's pause is 0x801b24f4.
var damage_k := 0x1000
# Poison (0x801b255c): frames left; player_take_hit's effect 3 sets it to
# 0x384 unless the roll against the resistance (0x801b255a, the ninth defence
# half -- 0 for a new character) goes the player's way.
var poison := 0
var resist := 0
# player_clock (0x801b2580): the frames since the level was entered --
# place_player_on_terrain zeroes it, player_controller's last instruction adds
# one -- which what is worn takes its periods against (worn_tick).
var clock := 0
# The rest of what a hit can leave (player_take_hit, tools/status.py): the
# curse, the darkness and the light, each a level and a timer the status ramp
# runs (0x801b255e/0x801b2560, 0x801b2562/0x801b2564, 0x801b2570/0x801b2572);
# 0x801b25b4 and 0x801b256c, either of which lets no hit through; and the
# three bonus timers player_recalc_stats reads (0x801b256a, 0x801b256e,
# 0x801b2578). The save holds all of them but 0x801b25b4.
var curse := [0, 0]
var dark := [0, 0]
var light := [0, 0]
var guard := 0
var shielded := 0
var bonus := [0, 0, 0]
var save_spawns: Array = []         # save_loaded_fixup's effect_spawn calls, for tools/against.py
# Casting (tools/magic.py): the action pending (0x801b25e9, 0xff none), the
# shots it has left (0x801b25ea), the frames between them (0x801b25eb) and
# to the next (0x801b25ec); the cast's offset from the eye (0x801b2630,
# 0x801b2632, 0x801b2634); the spell being cast (casting_spell, 0x801b2590,
# -1 none); the five practice counts (0x801b250a..0x801b2512); and
# 0x801b2576, which holds MP at its most while it runs.
var pending := 0xFF
var shots := 0
var shot_gap := 0
var shot_delay := 0
var cast_off := [0, 0, 0]
var casting := -1
var practice := [0, 0, 0, 0, 0]
var mp_hold := 0
var magic_pause := 0
# What player_controller makes of the frame's caps (0x800311b4..0x800313ec),
# and the run: while USE has been held two frames running, player_turn counts
# 0x801b24f5 down to 0, and the next frame player_controller ramps 0x801b24f6
# by 0x320 to 0xaf0 -- the speed cap 200 grows by 0xaf0 / 0x1000 of itself,
# to 336, and the turn by half that; let go, it sets 0x801b24f5 back to 1 and
# the ramp falls back. turn_slow_timer (0x801b2566) runs it the other way, to
# -0xce4, with the turn halved; and 0x801b2568, the paralysis, stops both.
# A new character and a loaded save start them at 0 (sub_80028e9c).
var caps := {"run": 0, "mod": 0, "slow": 0, "paralysis": 0}
var speed_cap := SPEED_MAX
var turn_cap := TURN_MAX_STILL
# The creatures in the way this frame, as [x, y, z, radius, height, flags]:
# actors.gd's awake ones, taken before the step because the game moves the
# player before actor_tick_driver.
var creatures: Array = []


# @orig game:0x80031d60 checks_item_107  status:verified -- both branches, with item 107 the crystal's spot, map_mark_seen, level_state_write, player_restore and recalc, without it the new character and the flags cleared, in _dying and here: the player dying in tools/worldframe.py --only away, the frame of the change and those after it on level 0 (framecheck.gd)
func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	KFGame.level = _level()             # a new game's is the project's own (-1 till here), which the terrain, the retextures and the menu ask for after
	have_coll = coll.load_from("res://coll%02d.json" % _level())
	# game_main's reset and step before its loop: tile_look made out of
	# light_table_source as the game makes it, when the project has the source
	if KFLightTable.load_source():
		coll.look = KFLightTable.step(KFLightTable.reset(coll.look))
	KFWeapon.load_from()
	equip.load_tables()
	# a new game, or a death without the crystal (over the one who died):
	# new_character and its place -- a world opened by itself, with no title
	# before it, the world's node's; a crossing, the crystal and a save off
	# the card bring their own, over a fresh one
	if arrive is Dictionary and bool(arrive.get("anew", false)):
		_arrive(arrive)             # new_character goes over the one who died: what it writes nothing of stays
		stats_was = arrive.get("died", {})
		arrive = null
		new_character()
	elif arrive == null and KFCard.loaded == null:
		new_character()
	else:
		character = KFLevels.fresh()
	if arrive == null and KFCard.loaded == null and KFCrossing.place_back:
		flying = false              # a game begun on the title: on foot, at new_character's place
		rotation.y = 0.0
		_to_godot()
	else:
		gx = int(position.x * UNIT)
		gy = int(-position.y * UNIT)
		gz = int(-position.z * UNIT)
		facing = int(rotation.y / TAU * 4096.0) & 0xFFF
		seen[1] = facing
	inventory.start()               # a new game's; a crossing's or the crystal's own come with `arrive`
	recalc_stats()
	var au := KFAudio.get_audio()       # the hand's banks, as equip_weapon and set_spell_a/b left them
	if not au.loaded.has(2):            # a level run by itself: in a game equip_weapon has asked it
		au.weapon_bank(weapon_id)
		au.spell_bank(0, spell_a)
		au.spell_bank(1, spell_b)
	if respawn is Array:
		flying = false              # back on foot after a death
		if respawn.size() == 4:     # the crystal's spot (0x80031d60)
			gx = int(respawn[0])
			gy = int(respawn[1])
			gz = int(respawn[2])
			facing = int(respawn[3])
			seen[1] = facing
			rotation.y = float(facing) * TAU / 4096.0
			_to_godot()
	respawn = null
	var stood := arrive is Dictionary
	if stood:                       # walked in from another level (crossing.gd), or the crystal's
		flying = false
		_arrive(arrive)
		if bool(arrive.get("restore", false)):
			_restore()                  # player_restore, then player_recalc_stats (0x80031dfc)
			stats_was = arrive.get("died", {})
			recalc_stats()
		rotation.y = float(facing) * TAU / 4096.0
		_to_godot()
	arrive = null
	stats_was = {}
	if KFCrossing.leaving and not resume.is_empty():
		held_at = int(resume[0])
		held_controller = bool(resume[1])
		thing_due = bool(resume[2])
		menu_due = bool(resume[3])
		KFInterpret.next_at = int(resume[4])
	resume = []
	if KFCard.loaded is Dictionary:  # a save off the card, picked in loadscreen.gd or, over the player as they stood, in the menu
		take_save(KFCard.loaded, stood)
		KFCard.loaded = null
	_refresh()
	_screen()                           # its rectangles made: the first frame of a world entered anew is black


# Where the frame stands that a warp, a death or a save loaded cut short: the
# next world's player ends it there, as the game's routines return into it on
# the level they have loaded. Until 2026-12-26 the old world ended it.
static var resume := []
static var kept_acc := 0.0           # and how far on the frame's time was


# @port engine -- the frame under way handed to the next world
func _exit_tree() -> void:
	if KFCrossing.leaving:
		var lt := get_node_or_null("../Loot")
		resume = [held_at, held_controller, thing_due, menu_due, lt.interp.at if lt != null and lt.interp != null else 0]
		kept_acc = acc


# What a crossing takes over into the other level's world (crossing.gd):
# every field of the player's block the port keeps (CARRIED) -- the game's
# change of level writes none of them but the place (tools/crossing.py
# player_writes) -- and where the player stands, shifted.
# @port engine -- the player's state, kept across the change of world
func carry_over(p: Vector3i) -> void:
	var d := {"pos": [p.x, p.y, p.z]}
	for n in CARRIED:
		var v = get(n)
		d[n] = v.duplicate(true) if v is Array or v is Dictionary else v
	arrive = d


# @port engine -- what carry_over kept, put back in the new world's player
func _arrive(d: Dictionary) -> void:
	for n in CARRIED:
		set(n, d[n])
	if d.has("look"):                   # the light of the frame under way (crossing.gd _stood)
		coll.look = d["look"]
	var p: Array = d["pos"]
	gx = int(p[0])
	gy = int(p[1])
	gz = int(p[2])


# A save, as save_restore put it back (KFCard.restore): where the player
# stands and faces, the character, what is carried, worn and wielded, the
# magic in hand, HP and MP, the poison and the strong blows. Then what
# save_loaded_fixup (0x80028f90) does before the level is entered:
# sub_80028e9c clears the bob, the crouch, the fall and the player's state;
# equip_weapon takes the weapon up again, its meter at 0, and recalculates the
# stats. The magic meter nothing restores: 0 of game_main's block_zero after
# the title, and after the pause menu's LOAD (`stood`: the fields as they were
# are in already, _arrive's) what it was, as the flash and the push are.
# @orig game:0x8005ffd0 save_restore  status:verified -- tools/routines.py load_cases, 200 of 200 runs of the game's own save_restore, save_loaded_fixup and clear_movement_state over a player who stood otherwise, every field of MEM and the magic meter; whole: the player's fields the port keeps, the curse and the timers among them, into take_save; what it keeps without reading (0x801b2522, 0x801b2514, 0x801b24f1, objects_forced_present) is KFCard.kept, the panel's bytes and the minutes KFCard.put's
func take_save(f: Dictionary, stood := false) -> void:
	flying = false
	gx = KFCard.num(f, "x", true)
	gy = KFCard.num(f, "y", true)
	gz = KFCard.num(f, "z", true)
	var pf := KFCard.num(f, "pitch_facing")
	pitch = coll._s16(pf & 0xFFFF)
	facing = (pf >> 16) & 0xFFF
	roll = KFCard.num(f, "b2614") & 0xFFFF      # 0x801b2614, which sub_80028e9c leaves as it came
	layer = KFCard.num(f, "b2644")
	hp = KFCard.num(f, "hp")
	hp_max = KFCard.num(f, "hp_max")
	mp = KFCard.num(f, "mp")
	gold = KFCard.num(f, "gold")
	poison = KFCard.num(f, "poison")
	strong_hits = KFCard.num(f, "strong")
	var spells := []
	for v in (f["spells"] as PackedByteArray):
		spells.append(int(v))
	character = {"exp": KFCard.num(f, "exp"), "exp_next": KFCard.num(f, "exp_next"),
		"level": KFCard.num(f, "level"), "hp_max": hp_max,
		"mp_max": KFCard.num(f, "mp_max"), "stat36": KFCard.num(f, "stat36"),
		"grow": KFCard.halves(f, "skills"), "wis": KFCard.num(f, "wis"),
		"spells": spells, "excel": KFCard.num(f, "b24ec", true)}
	var inv: PackedByteArray = f["inventory"]
	inventory = KFItems.new()
	inventory.a = inv.slice(0, KFItems.COUNT)
	inventory.b = inv.slice(KFItems.COUNT, 2 * KFItems.COUNT)
	worn = []
	for v in (f["worn"] as PackedByteArray):
		worn.append(int(v))
	var hand: PackedByteArray = f["in_hand"]
	spell_a = int(hand[0])
	spell_b = int(hand[1])
	item_b = int(hand[2])
	# sub_80028e9c (0x80028e9c); the player block's block_zero (game_main)
	vstate = 0
	vvel = 0
	pstate = 0
	bob = 0
	bob_phase = 0
	crouch = 0
	fwd_speed = 0
	stf_speed = 0
	if not stood:
		magic_meter = 0
	var tm: Array = KFCard.halves(f, "timers")     # 0x801b255e..0x801b2578
	caps = {"run": 0, "mod": 0, "slow": int(tm[4]), "paralysis": int(tm[5])}
	curse = [int(tm[0]), int(tm[1])]
	dark = [int(tm[2]), int(tm[3])]
	light = [int(tm[9]), int(tm[10])]
	shielded = int(tm[7])
	bonus = [int(tm[6]), int(tm[8]), int(tm[13])]
	mp_hold = int(tm[12])
	practice = KFCard.halves(f, "b250a")
	guard = 0
	weapon_id = KFCard.num(f, "weapon")         # save_restore's 0x801b25af, before the fixup
	save_loaded_fixup()
	rotation.y = float(facing) * TAU / 4096.0
	_to_godot()
	KFInfo.note("save: level %d at (%d, %d, %d), facing 0x%x; %d exp, %d gold" % [
		_level(), gx, gy, gz, facing, int(character["exp"]), gold])


# save_loaded_fixup (0x80028f90): equip_armour(0xff, 0xff), equip_weapon on
# the weapon in hand, set_spell_a and set_spell_b on the two in hand (the
# button's thing cleared when a spell is there), sub_80028e9c's clearing, the
# three bonus timers' effects spawned -- 0x1a twice for 0x801b256a, 0x1b once
# for 0x801b256c, 0x1c twice for 0x801b256e -- player_recalc_stats and
# apply_control_scheme.
# @orig game:0x80028f90 save_loaded_fixup  status:verified -- tools/against.py, 420 of 420 cases of the game's own: equip_armour(0xff, 0xff), equip_weapon, set_spell_a/b's banks, item_b cleared, sub_80028e9c, the three bonus timers' effects, recalc_stats and apply_control_scheme
func save_loaded_fixup() -> void:
	equip_armour(0xFF, 0xFF)
	equip_weapon(weapon_id)
	set_spell_a(spell_a)
	set_spell_b(spell_b)
	_clear_motion()
	save_spawns = []
	if int(bonus[0]) != 0:
		_save_effects(0x1A)
	if int(shielded) != 0:
		_save_effects(0x1B)
	if int(bonus[1]) != 0:
		_save_effects(0x1C)
	recalc_stats()
	KFPad.apply(KFPad.move_type, KFPad.action_type)


# set_spell_a (0x8002b928): the spell in A, and its bank unless none -- or
# the slot is in a region's bank already -- loaded by KFAudio.spell_bank.
# @orig game:0x8002b928 set_spell_a  status:verified -- through save_loaded_fixup's 420 cases of the game's own (tools/against.py), new_character's, and the equipment screens' set_spell_a (tools/ui.py equip_screens_check)
func set_spell_a(spell: int) -> void:
	spell_a = spell & 0xFF
	KFAudio.get_audio().spell_bank(0, spell_a)


# set_spell_b (0x8002ba38): the spell in B, its bank, and the button's thing
# cleared when B holds a spell.
# @orig game:0x8002ba38 set_spell_b  status:verified -- through save_loaded_fixup's 420 cases of the game's own (tools/against.py), new_character's, and the BUTTON page's set_spell_b (tools/ui.py equip_screens_check)
func set_spell_b(spell: int) -> void:
	spell_b = spell & 0xFF
	KFAudio.get_audio().spell_bank(1, spell_b)
	if spell_b != 0xFF:
		item_b = 0xFF


# What save_loaded_fixup spawns at the player's place: the protecting marks'
# 0x1a and 0x1c twice each, with the second stack word 0 and 1, the refusal's
# 0x1b once. The spawns are recorded for tools/against.py's case.
# @port helper -- save_loaded_fixup's effect_spawn calls
func _save_effects(kind: int) -> void:
	var pt := PackedByteArray()
	pt.resize(16)
	pt.encode_s32(0, gx)
	pt.encode_s32(4, gy)
	pt.encode_s32(8, gz)
	var n := 2 if kind != 0x1B else 1
	var fx := get_node_or_null("../Effects")
	for i in n:
		var second := i if kind != 0x1B else 0
		save_spawns.append(["effect_spawn", 0xA, 0x40, kind, gx, gy, gz, second])
		if fx != null and fx.has_method("spawn"):
			fx.spawn(0xA, 0x40, kind, pt, [null, second])


# What save_serialise reads of the player, out of the port: take_save the
# other way round -- the place, the pitch and facing, the view's roll, the
# character, HP and MP, the strong blows, the practice, the poison, the curse
# and the timers, what is worn, wielded and in hand, the pack and the spells'
# flags; and what the port keeps of a save without reading it (KFCard.kept:
# the place's fourth word, 0x801b2616, 0x801b2522, 0x801b2514, 0x801b24f1,
# objects_forced_present).
# @port helper -- the player's fields as save_restore takes them (KFCard.FIELDS), for KFCard.gathered
func save_fields() -> Dictionary:
	var le := func(v: int, n: int) -> PackedByteArray: return KFCard.le(v, n)
	var f := {}
	f["x"] = le.call(gx, 4)
	f["y"] = le.call(gy, 4)
	f["z"] = le.call(gz, 4)
	f["pos_w"] = KFCard.kept_bytes("pos_w", 4)
	f["pitch_facing"] = le.call((pitch & 0xFFFF) | ((facing & 0xFFFF) << 16), 4)
	var hi := KFCard.kept_bytes("b2614", 4)
	f["b2614"] = le.call((roll & 0xFFFF) | (hi.decode_u16(2) << 16), 4)
	f["exp"] = le.call(int(character.get("exp", 0)), 4)
	f["exp_next"] = le.call(int(character.get("exp_next", 0)), 4)
	f["gold"] = le.call(gold, 4)
	f["b24ec"] = le.call(int(character.get("excel", -1)), 4)
	f["b2644"] = le.call(layer, 2)
	f["hp_max"] = le.call(hp_max, 2)
	f["hp"] = le.call(hp, 2)
	f["mp_max"] = le.call(int(character.get("mp_max", 0)), 2)
	f["mp"] = le.call(mp, 2)
	f["stat36"] = le.call(int(character.get("stat36", 0)), 2)
	f["skills"] = KFCard.le_halves(character.get("grow", [0, 0, 0, 0, 0]))
	f["b2522"] = KFCard.kept_bytes("b2522", 2)
	f["wis"] = le.call(int(character.get("wis", 0)), 2)
	f["strong"] = le.call(strong_hits, 2)
	f["b250a"] = KFCard.le_halves(practice)
	f["b2514"] = KFCard.kept_bytes("b2514", 2)
	f["poison"] = le.call(poison, 2)
	var forced := KFCard.kept_bytes("forced", 2).decode_u16(0)
	f["timers"] = KFCard.le_halves([curse[0], curse[1], dark[0], dark[1], caps.get("slow", 0),
		caps.get("paralysis", 0), bonus[0], shielded, bonus[1], light[0], light[1], forced,
		mp_hold, bonus[2]])
	f["level"] = le.call(int(character.get("level", 1)), 1)
	f["b24f1"] = KFCard.kept_bytes("b24f1", 1)
	var w := PackedByteArray()
	for v in worn:
		w.append(int(v) & 0xFF)
	f["worn"] = w
	f["in_hand"] = PackedByteArray([spell_a & 0xFF, spell_b & 0xFF, item_b & 0xFF])
	f["weapon"] = le.call(weapon_id, 1)
	var inv := PackedByteArray()
	inv.append_array(inventory.a)
	inv.append_array(inventory.b)
	f["inventory"] = inv
	var sp := PackedByteArray()
	for v in character.get("spells", []):
		sp.append(int(v) & 0xFF)
	f["spells"] = sp
	return f


# player_recalc_stats is the game's after anything that changes what it reads:
# a level, a strong blow, something put on or eaten, a curse. This gathers what
# it reads -- the character's stat 36 and five skills, the curse's level, the
# three bonus timers, the weapon and the worn things, story flag 0x61
# (0x801ba9e9) and the level block's byte 0 (current_level_block, 0x8018fad8:
# the level whose code runs, which is what the +0x32 on 0x1a asks; the
# block's byte 1 is the one KFGame.level keeps) -- and keeps what it writes.
# It used to hand KFEquip.recalc a story byte of 0 and the level of byte 1.
# @port helper -- what KFEquip.recalc reads, out of the player, and what it writes, back
func recalc_stats() -> void:
	_take_recalc(equip.recalc(_recalc_state()))


var stats_was := {}                  # flag 0x61 and the block's byte 0 where a death works the stats out: before the flags are cleared and level 0 is loaded


# @port helper -- what player_recalc_stats reads, out of the player
func _recalc_state() -> Dictionary:
	return {"stat36": int(character.get("stat36", 20)),
		"skills": character.get("grow", [0, 0, 0, 0, 10]), "curse": int(curse[0]),
		"b56a": int(bonus[0]), "b56e": int(bonus[1]), "b578": int(bonus[2]),
		"weapon": weapon_id, "worn": worn,
		"story": int(stats_was.get("story", KFTalk.flags[0x61] if KFTalk.flags.size() > 0x61 else 0)),
		"level": int(stats_was["level"]) if stats_was.has("level") else int(KFGame.block[0]) if not KFGame.block.is_empty() else _level()}


# @port helper -- what player_recalc_stats writes, into the player
func _take_recalc(r: Dictionary) -> void:
	offense = r["offense"]
	defence = r["defense"]
	working = r["working"]
	stat = int(r["stat"])
	resist = int(r["resist"])


# equip_weapon (0x8002bdc0), from the equipment screen and new_character:
# the swing's pause 0xa, the meter and the swing's strength emptied, the
# weapon in the slot (its byte); unless it is none (0xff), its record
# (held_item_record, which mem_get works out from the id), its model --
# FDAT.T entry 0x62 + id into model slot 0x20, which is the engine's
# (data/engine.json: read_entry_b, model_install; held.gd draws the model the
# id names) -- and its sound bank (KFAudio.weapon_bank); the swing's clock -1,
# 0x801b259c 0 (nothing reads it), the combination's time and the guard 0;
# with story flag 39 the swords' spells of the first group learnt, with flag
# 45 the second's (levels 6's and 8's lessons); and the stats again.
# @orig game:0x8002bdc0 equip_weapon  status:verified -- tools/against.py, 420 of 420 runs of the game's own over every snapshot: every field, the bank's vab_load, the stats; the model's read and install are the engine's (held.gd)
func equip_weapon(id: int) -> void:
	id &= 0xFF
	wstate["pause"] = 0xA
	weapon_meter = 0
	wstate["meter"] = 0
	wstate["strength"] = 0
	weapon_id = id
	if id != 0xFF:
		KFDisc.stands = KFDisc.takes(4, 0x62 + id)      # read_entry_b, waited for on the spot
	KFAudio.get_audio().weapon_bank(id)
	wstate["clock"] = -1
	combo["time"] = 0
	guard = 0                         # 0x8002bf74
	# 0x8002be9c: with story flag 39 the swords' spells of the first group,
	# with flag 45 the second's, unlocked (levels 6's and 8's lessons)
	var sp: Array = character.get("spells", [])
	for g in [[39, [0x38, 0x3A, 0x3C, 0x3E, 0x40, 0x4C]],
			[45, [0x36, 0x37, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4A, 0x4B]]]:
		if KFTalk.flags.size() > int(g[0]) and int(KFTalk.flags[int(g[0])]) != 0:
			while sp.size() < 0x4D:
				sp.append(0)
			for k in g[1]:
				sp[k] = 1
	if not sp.is_empty():
		character["spells"] = sp
	recalc_stats()
	KFInfo.note("player: weapon %d in hand" % id)


# new_character (0x8002b468), a new game's and a death's without the crystal:
# the character at level 1 off level_table's first row (KFLevels.fresh: the
# experience 0, the excellector's mark -1, HP and MP most, stat 36, the five
# skills from the row's +6, which is 0, and 10 more on the fifth, the next
# level's experience, 0x801b2530 0); 0x801b2522, the gold, the flash and
# play_minutes 0; nothing worn, equip_armour(0xff, 0xff), nothing cast;
# set_spell_a(0xff), equip_weapon(0), the leather plate in slot 1
# (equip_armour(0x2a, 1)), set_spell_b(0xff) and set_button_item(0xff) --
# with 0xff none of the three loads a bank or touches the other two's byte;
# the place (0x1f000, -0x3c00, 0x4000), the pitch, the facing and the roll
# 0, the floor 5; every spell's learnt byte cleared -- after equip_weapon,
# which may have set the swords' -- and light's (29) set; player_restore.
# @orig game:0x8002b468 new_character  status:verified -- tools/against.py, 420 of 420 runs of the game's own over every snapshot, the block strewn; set_spell_a/b's region byte (0x801b09fc) is the bank loader's, which KFAudio.spell_bank takes as its argument
func new_character() -> void:
	character = KFLevels.fresh()
	hp_max = int(character["hp_max"])
	KFCard.kept["b2522"] = PackedByteArray([0, 0])
	gold = 0
	flash_colour = 0
	flash = 0
	KFGame.minutes = 0
	worn = [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]
	equip_armour(0xFF, 0xFF)
	casting = -1
	set_spell_a(0xFF)                 # set_spell_a(0xff)
	equip_weapon(0)
	equip_armour(0x2A, 1)
	set_spell_b(0xFF)                 # set_spell_b(0xff); set_button_item(0xff)
	item_b = 0xFF
	gy = -0x3C00
	gz = 0x4000
	pitch = 0
	facing = 0
	roll = 0
	gx = 0x1F000
	layer = 5
	character["spells"] = KFLevels.new_spells()
	_restore()


# equip_armour (0x8002bb84): a thing worn in one of the seven slots -- slot
# 0..6 is the worn byte 0x801b25d4, d5, d7, d8, d6, d9 or da (head, body,
# arms, feet, shield, the two items), any other slot none -- then the seven
# records beside them (0x801b25b8.., which mem_get works out from the ids)
# and the stats again.
# @orig game:0x8002bb84 equip_armour  status:verified -- tools/against.py, 420 of 420 runs of the game's own over every snapshot: the slot, the records and the stats
func equip_armour(id: int, slot: int) -> void:
	slot &= 0xFF
	if slot < WORN_OF_SLOT.size():
		worn[int(WORN_OF_SLOT[slot])] = id & 0xFF
	recalc_stats()
	KFInfo.note("player: %d worn in slot %d, defence %s" % [id & 0xFF, slot, str(defence)])


# The level out/godot was built for: tools/level3d.py names the project
# "King's Field II - level N". This returned 0 whatever the build, so on any
# other level the port read level 0's collision, doors and sky.
# @port engine -- the level this world is of (KFGame.current_level)
func _level() -> int:
	return KFGame.current_level()


# render_frame's fourth call, view_table_build, over the pose view_pose_set
# leaves: camera_pose's three angles (view_angles: the pitch the view is
# drawn at, the yaw with the knock-back's tilt), the eye's cell (player_pos
# >> 11, 0x801aec64/68), zone_view_byte (the class-0xe3 zone the player is
# in, sky.gd) and player_state. KFView.frame is the table render_walk's tests
# read (actors.gd, effects.gd, props.gd); none without the grid, and then
# everything is drawn.
# @orig game:0x800422f0 render_frame+0x38  status:verified -- view_table_build each frame from view_pose_set's pose (0x800357e8: the eye's cell), the table and the three angles after every frame of the game's: tools/worldframe.py, 60 830 of 60 830 frames over 28 levels; framecheck.gd; the port builds it every rendered frame too
func _see() -> void:
	if not have_coll:
		KFView.frame = null
		return
	view.coll = coll
	var ang := view_angles()
	var sky := get_node_or_null("../Sky")
	var zone := 13
	if sky != null and sky.get("view_byte") != null:
		zone = int(sky.get("view_byte"))
	var at: Vector3i = posed[0] if eye_kept else Vector3i(gx, gy, gz)
	view.build(int(ang[0]) & 0xFFFF, int(ang[1]) & 0xFFFF, at.x >> 11, at.z >> 11, zone, pstate)
	KFView.frame = view


# @port engine -- the game's position into the node's
func _to_godot() -> void:
	var at: Vector3i = posed[0] if eye_kept else Vector3i(gx, gy, gz)
	position = Vector3(float(at.x) / UNIT, float(-at.y) / UNIT, float(-at.z) / UNIT)


# @port check -- the readout's lines, for the info window (info.gd) or the screen
func _refresh() -> void:
	var hud := get_node_or_null("../UI/Hud")
	if KFPad.binding.is_empty():
		KFPad.apply()
	var cx := int(floor(float(gx) / CELL))
	var cz := int(floor(float(gz) / CELL))
	var note := "FLY" if flying else "WALK"
	if KFGame.test:
		note += "   TEST: hits do nothing to you, every blow kills (F3)"
	if KFGame.enhanced:
		note += "   ENHANCED: the port's improvements on (F4)"
	if not have_coll:
		note += "  (no collision data)"
	var above := "-"
	if last_surface != KFCollision.NO_SURFACE:
		above = str(last_surface - gy)
	var text := ("%s   cell (%d, %d)   height %d\n" +
		"state %d   vy %d   speed %d/%d   %s above the surface\n" +
		"F1 walk/fly   F2 darkening   F3 test   F4 improvements   G collision   Esc mouse   PgUp/PgDn fly up/down\n" +
		"forward %s   strafe %s/%s   turn %s/%s   attack %s   use %s   menu %s   pause %s\n") % [
		note, cx, cz, -gy, vstate, vvel, fwd_speed, stf_speed, above,
		KFPad.slot_key(KFPad.FORWARD), KFPad.slot_key(KFPad.ALT_A),
		KFPad.slot_key(KFPad.ALT_C), KFPad.slot_key(KFPad.LEFT_SLOT),
		KFPad.slot_key(KFPad.RIGHT_SLOT), KFPad.slot_key(KFPad.ATTACK),
		KFPad.slot_key(KFPad.USE), KFPad.slot_key(KFPad.MENU_SLOT),
		KFPad.slot_key(KFPad.PAUSE)]
	if hud:
		hud.text = text
	KFInfo.status = text + ("position %d %d %d   facing %03x   pitch %03x\n" +
		"HP %d/%d   MP %d   gold %d   weapon meter %d   magic meter %d   poison %d") % [
		gx, gy, gz, facing, pitch, hp, hp_max, mp, gold, weapon_meter,
		magic_meter, poison]


# @port engine -- the mouse turns the facing and the pitch; F1, F3, F11, G, Esc and Tab are the port's keys
func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# The mouse moves the game's own facing rather than the node, so that
		# looking about and the turn buttons do not fight over the rotation.
		facing = int(facing - e.relative.x * 2.0) & 0xFFF
		rotation.y = float(facing) * TAU / 4096.0
		# The mouse moves the game's own pitch, held to the same limits.
		var sp := _signed(pitch) + int(e.relative.y * 2.0)
		pitch = clampi(sp, -PITCH_LIMIT, PITCH_LIMIT) & 0xFFF
		_aim()
	elif e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_F1:
				flying = not flying
				vstate = 0
				vvel = 0
				_refresh()
			KEY_F3:
				KFGame.test = not KFGame.test
				if KFGame.test:
					_test_clear()
				KFInfo.note("test: %s -- nothing a hit does to the player, every blow of the player's kills" % [
					"on" if KFGame.test else "off"])
				_refresh()
			KEY_F4:
				KFGame.enhanced = not KFGame.enhanced
				KFInfo.note("improvements: %s (IMPROVEMENTS.md)" % ["on" if KFGame.enhanced else "off"])
				_refresh()
			KEY_F11:
				_learn_all()
			KEY_G:
				var v := get_node_or_null("../CollisionView")
				if v:
					v.visible = not v.visible
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			KEY_TAB:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# F3's test, the port's: what a hit would have left shown as the shortest
# flash apply_damage makes, and nothing else.
# @port check -- F3: a hit's flash, and no more
func _test_flash() -> void:
	flash = 0x46
	flash_colour = 0xDAC


# F3 turned on, the port's: what hits had left taken off -- the poison, the
# paralysis, the slowing, the curse (and the stats recalculated without it)
# and the darkness. A push under way runs out by itself.
# @port check -- F3 on: the statuses a hit left taken off
func _test_clear() -> void:
	poison = 0
	caps["paralysis"] = 0
	caps["slow"] = 0
	var cursed := int(curse[0]) != 0
	curse = [0, 0]
	dark = [0, 0]
	if cursed:
		recalc_stats()


# F11, the port's own: every spell the game can give learned and the MP
# raised to the cap (0x3e7) and filled -- to try what the game gives late, on
# level 0. The spells then stand in the MAGIC and BUTTON lists of the
# equipment screen and in "use magic". "Every spell" is the 25 in
# skill_unlock's five lists, the only thing that sets the unlocked byte of one
# the menus list (equip_weapon and the hooks of levels 6 and 8 set the
# weapons' records, 0x36..0x4c, past the lists' end): the six with no name
# (3, 10, 14, 0x12, 0x16, 0x18) are in none, have no code, and the game never
# lists them.
# @port check -- F11: every spell the game gives, and MP to spare
func _learn_all() -> void:
	var sp: Array = character.get("spells", KFLevels.new_spells())
	while sp.size() < KFLevels.SPELLS:
		sp.append(0)
	KFLevels.load_from()
	for lst in KFLevels.skills.get("unlock", []):
		for k in lst:
			if int(k) != 0xFF and int(k) < sp.size():
				sp[int(k)] = 1
	character["spells"] = sp
	character["mp_max"] = KFLevels.STAT_CAP
	mp = KFLevels.STAT_CAP
	KFInfo.note("player: F11 -- every spell, MP %d of %d" % [mp, KFLevels.STAT_CAP])


# @orig game:0x80019614 frame_limit  status:transcribed -- the 15 frames a second _tick and _look run at; the pad's poll, flying and the kept presses are the port's
func _process(dt: float) -> void:
	# The pad is read once a *rendered* frame here, and what was newly pressed
	# is kept until the game's frame reads its own word (_pad_frame).
	KFPad.poll()
	_plane_tints()
	_screen()
	if KFGame.modal or (held_at != 0 and _holds()):   # the frames of a hold are its own (hold_frame)
		_to_godot()
		_see()
		if held_at != 0 and can_process():      # not in the checks that run the nodes themselves
			_let_go.call_deferred()
		return
	edge_latch |= KFPad.now & ~KFPad.prev
	var dir := Vector3.ZERO
	if KFPad.held(KFPad.FORWARD): dir -= transform.basis.z
	if KFPad.held(KFPad.BACK): dir += transform.basis.z
	if KFPad.held(KFPad.ALT_A): dir -= transform.basis.x
	if KFPad.held(KFPad.ALT_C): dir += transform.basis.x

	if flying:
		# the port's own flight: the game's look buttons tilt the view there too
		look_acc = minf(look_acc + dt, 0.25)
		while look_acc >= 1.0 / TICK_HZ:
			look_acc -= 1.0 / TICK_HZ
			_pad_frame()
			_look()
		if Input.is_key_pressed(KEY_PAGEDOWN): dir -= Vector3.UP
		if Input.is_key_pressed(KEY_PAGEUP): dir += Vector3.UP
		var fast := 3.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0
		var d := dir.normalized() * FLY * fast * dt
		gx += int(d.x)
		gy -= int(d.y)
		gz -= int(d.z)
	# The model is per frame, not per second, so it runs on its own clock and
	# the renderer's frame rate does not change how anything moves; in F1's
	# flight, or with no collision read, the world's frame goes on without the
	# player's controller.
	if held_at != 0:
		_go_on(dir, dt)
	acc = minf(acc + dt, 0.25)
	while acc >= 1.0 / TICK_HZ and not KFGame.modal:
		acc -= 1.0 / TICK_HZ
		_tick(dir, have_coll and not flying)
		_drawn()
		if held_at == 0:
			acc -= _stood()
	_to_godot()
	_see()
	_refresh()


# @port helper -- the seconds a read waited for in the frame just gone by has the next one late
func _stood() -> float:
	var n := KFDisc.stands
	KFDisc.stands = 0
	return n / 60.0


# A hold ends in the node that has it, which comes after this one in the tree: the
# frame it cut short goes on in the same blank, as the game's does.
# @port engine -- the end of a held frame, once every node has had its turn of the rendered one
func _let_go() -> void:
	if held_at != 0 and is_inside_tree() and not KFGame.modal and not _holds():
		_go_on(Vector3.ZERO, 0.0)


# The end of the frame a hold cut short, `dt` of the next rendered one's time
# still to be counted. frame_limit's four blanks go by from the last frame drawn,
# one inside the hold too (hold.gd ends). A level that stood up inside one
# (crossing.gd _stood) takes no time of it.
# @port engine -- _tick from where it was held, drawn, and how soon the next comes
func _go_on(dir: Vector3, dt: float) -> void:
	var goes := held_at == 8
	var ends := HOLD.ends()
	_tick(dir)
	_drawn()
	acc = kept_acc + minf(dt, 1.0 / 60.0) - dt if goes else 1.0 / TICK_HZ - ends / 60.0 - dt
	if held_at == 0:
		acc -= _stood()


# game_main's sixteenth, render_frame: once the frame's logic is through. Until
# 2026-12-27 it ran on a clock of its own, in a hold too.
# @port engine -- render_frame after each frame's logic, one cut short aside
func _drawn() -> void:
	if held_at == 0:
		if passed.is_valid():
			passed.call()
		_render_frame()


var passed: Callable                 # the checks': a frame's logic through, before its drawing
var hold_asked: Callable             # the checks': asked before such a frame, false to leave it out
var posed := []                      # the eye the last frame was drawn from: the place, the bob, the crouch, the three angles
var eye_kept := false                # and the picture stands by it: a hold is under way
enum { KEPT, TURNED, POSED }         # what a hold's frame is drawn from: that eye, that place by view_angles, or camera_pose anew


# render_frame as a routine that holds the frame calls it, each of its callers
# but game_main: a frame of a thing's flight or of the wait for its model
# (0x8005dec4 and four more), of a light (0x8005da08), of a fade (0x80046c7c),
# of a talker's animation (0x8005c148) or a statue's scene (0x8005cf20), and
# the one before a line of a conversation (0x8005c5e4), before the sage's page
# (0x8005c70c), before a menu (render_frame_bare, 0x80030568) and after one that
# hands a thing back (0x800306f4). A menu's own frames and a page's do not go
# through it: they are laid over the frame it left, and the water, the flames,
# the banner and the compass stand still under them. And but for a fade's, which
# ask camera_pose, they are handed 0 for the place, and view_pose_set keeps
# the last: the step and the turn of the frame under way are not in the picture
# before that frame's own. A flight's are handed view_angles, whose pitch it moves,
# and which hold what the frame before left until player_controller's end.
# @port engine -- render_frame where a hold's code calls it
func hold_frame(how := KEPT, bare := false) -> void:
	if how == POSED or posed.is_empty():
		eye_kept = false
		posed = _pose()
	elif how == TURNED:
		posed[3] = [view_pitch if view_pitch >= 0 else int(seen[0]), int(seen[1]), int(seen[2])]
	eye_kept = true
	_view()
	KFGame.bare = bare
	if not hold_asked.is_valid() or hold_asked.call():
		var late := KFGame.frame_vblanks >= HOLD.GONE_BY
		_render_frame(bare)
		if late:                            # after a page or a menu: it stands for its drawing alone
			KFGame.frame_vblanks = 4 - HOLD.drawn


# render_frame_bare (0x80030568), which sub_800305d8 calls before pause_menu,
# object_interact before a save point's menu and script_interpreter before a
# service: hud_style and compass_style 0 for one frame and put back after, so
# that the menu stands over a world with no panel and no compass, and the
# compass's ball, which render_frame swings by that style, waits.
# @orig game:0x80030568 render_frame_bare  status:verified -- whole: the styles' zeroing, as KFGame.bare, which hud.gd and compass.gd read: the styles the game's own render_frame finds in the frame behind a menu against what the port's panel and compass show there, 470 of 470 menus (tools/worldframe.py --only menu and save), and the ball after it (tools/recorded.py)
func bare_frame() -> void:
	hold_frame(KEPT, true)


# The eye where a hold's frame has it, on a world that has drawn none: that was
# drawn before the menu waited for this one (crossing.gd stand_first).
# @port engine -- the view of such a frame, with nothing moved and no model asked for
func still_frame() -> void:
	if posed.is_empty():
		eye_kept = false
		posed = _pose()
	eye_kept = true
	KFGame.bare = true
	_view()
	_to_godot()
	_see()


# The place is the player's now, and the angles are view_angles, as player_controller's
# end left them (_end_view) or who put the player down since: a warp, a teleport,
# sub_80028e9c. So a scene's fade to black, which the walk's last frame runs before that
# end, looks where the frame before did. Until 2026-12-31 the port had turned already.
# @port helper -- what camera_pose makes of the player as they stand
func _pose() -> Array:
	return [Vector3i(gx, gy, gz), bob, crouch, [(view_pitch if view_pitch >= 0 else int(seen[0])) & 0xFFFF, int(seen[1]), int(seen[2])]]


# render_frame's steps that move what the port keeps, in its order
# (0x800422b8): texture_scroll_step (scroll.gd step), message_tick
# (messages.gd render_step), the compass ball's spring (compass.gd, its
# _swing at 0x80042448), and render_walk's (_render_walk). The
# drawing itself -- view_pose_set's camera, view_table_build, the hand, the
# panel, the compass, the terrain, render_walk's models, the planes and the
# fade -- the nodes do each rendered frame from what these leave; the GPU's
# frame (frame_begin_3d, frame_end_3d, frame_limit) and the caches
# (pose_cache_age, resource_sweep) are Godot's.
# @orig game:0x800422b8 render_frame  status:verified -- run whole by tools/worldframe.py after every frame of the loop: what it draws flat packet for packet, the terrain's cells, the models' words, the view and what it moves (framecheck.gd _flat, _terrain, _pictured: 32384 of 32384 frames over 28 levels); here its steps that move state, in its order, each a module's, the drawing the nodes' each rendered frame
func _render_frame(bare := false) -> void:
	KFGame.frame_vblanks = 0            # frame_limit's, at the end of the four blanks there
	KFGame.bare = bare
	KFCrossing.let_go()
	var sc := get_node_or_null("../Scroll")
	if sc and sc.has_method("step"):
		sc.step()
	KFMessages.render_step()
	_to_godot()
	_see()
	var eye := get_viewport().get_camera_3d() if is_inside_tree() else null
	if eye != null:
		KFCapture.saw(eye.global_transform)
	var cp := get_node_or_null("../UI/Compass")
	if cp and cp.has_method("render_step"):
		cp.render_step()
	_render_walk()
	_overlaid()


# What is laid over the world, with the frame it belongs to: the node that ends a
# hold comes after these in the tree. A blank late, a world just in was seen before
# its black, and a menu went into a frame with neither the panel nor the compass.
# @port engine -- the fade, the panel and the compass brought up to the frame just asked for
func _overlaid() -> void:
	_screen()
	for n in ["../UI/Panel", "../UI/Compass"]:
		var nd := get_node_or_null(n)
		if nd != null:
			nd._process(0.0)


# render_walk's steps that move what the port keeps, in its order
# (0x80040ae4): after the creatures and before the effects, the objects'
# loop -- each object's light and walker, then the marks for the banks
# (walk.gd render_step) -- and last the props' clock (props.gd render_step).
# Its draws are the nodes', each rendered frame, every loop's under its own
# markers: the creatures (actors.gd _shown, _draw_basis, _light, _banks),
# the sky and the zones (sky.gd, ambient.gd), the objects (walk.gd cull,
# light.gd object_light, props.gd's trees), the effects (effects.gd
# _draw_all, _draw_plain) and the props (props.gd _draw_all).
# @orig game:0x80040ae4 render_walk  status:verified -- its five loops each a module's, under their own markers, what they draw and how held to the game's own run whole: tools/worldframe.py, the picture after every frame against the game's own render_walk, 60 830 of 60 830 frames over 28 levels; framecheck.gd; its steps that move state here in its order
func _render_walk() -> void:
	var lt := get_node_or_null("../Loot")
	if lt and lt.has_method("render_step"):
		lt.render_step()
	var an := get_node_or_null("../Actors")
	if an and an.has_method("render_step"):
		an.render_step()
	KFAudio.get_audio().disc.next(KFDisc.drawn)
	var wk := get_node_or_null("../Walk")
	if wk and wk.has_method("render_step"):
		wk.render_step()
	var pr := get_node_or_null("../Props")
	if pr and pr.has_method("render_step"):
		pr.render_step()
	if KFModels.on:
		_ask_poses(an, wk)


# Which of what this frame draws is posed, in the order it is drawn: the
# weapon in the hand while it swings, the creatures, the objects, the effects.
# @orig game:0x80042300 render_frame+0x48  status:transcribed -- pose_cache_age before the draws and resource_sweep after them (posecache.gd), what asks in between the loops' own order; the arrow and the level's props have no animation
func _ask_poses(an: Node, wk: Node) -> void:
	var before := KFPoseCache.vain
	KFPoseCache.begin()
	if int(wstate["clock"]) != -1:
		KFPoseCache.ask(KFPoseCache.HELD, 0x20, true)
	for n in [an, wk, get_node_or_null("../Effects")]:
		if n != null and n.has_method("ask_poses"):
			n.ask_poses()
	KFPoseCache.sweep()
	KFPoseCache.shown(before)


# 0x8002f9bc: accelerate by max/4 while held, decay when not, clamping at zero by
# sign. The forward ramp decays by max/8 (sra 3 at 0x8002fad4) and the strafe by
# max/4 (sra 2 at 0x8002fc38) -- two different rates, and a replay caught each of
# them before either was read.
# @orig game:0x8002f9bc player_walk  status:verified -- tools/replay.py: 6186 of 6682 ground frames, and all 496 that differ are the wall slide
func _ramp(speed: int, pos: bool, neg: bool, cap: int, decay := 3) -> int:
	if pos:
		return mini(speed + (cap >> 2), cap)
	if neg:
		return maxi(speed - (cap >> 2), -cap)
	var step := cap >> decay
	if speed > 0:
		return maxi(speed - step, 0)
	if speed < 0:
		return mini(speed + step, 0)
	return 0


# game_main's frame, in the game's order (game.gd has the sixteen steps):
# light_table_reset and render_flags_reset; object_interpreter (loot.gd
# objects_frame, interpret.gd's walk in slot order); player_controller; actor_tick_driver (actors.gd game_frame);
# effect_driver (effects.gd game_frame); level_overlay_tick (loot.gd level_frame);
# cutscene_step (loot.gd scene_main); light_table_step. Until 2026-12-24 each
# of those ticked on a clock of its own in the scene tree's order, which put
# the player before the objects and the creatures before the doors.
# @orig game:0x80030fcc player_controller  status:verified 1280/1280 -- tools/playframe.py, the game's own run whole over a scripted pad, 32 sequences of 40 frames on eight levels, every field after every frame (the self-test's the player's frames:), no creature awake, the effects, USE and the menu stood in for; one frame in the game's order: the cell walked, sub_80030e14 (_status), the pause, the caps (_caps), the state's arm (_frame), then whatever the state the poison, the timers, the view and the spot test (_end_view), held_item_tick (_weapon) and what is worn (_worn); the player's grid_mark off and back not called, the port's marks being worked out from where things stand
func _tick(dir: Vector3, controller := true) -> void:
	# @orig game:0x80014f24 game_main+0x350  status:verified -- the loop's calls up to the drawing, in its order, the first light_table_reset (lighttable.gd) over the port's tile_look: tools/worldframe.py, 480 of 480 frames of the game's own on level 0, every field of the player, the objects, the creatures and the effects after each; framecheck.gd
	var from := held_at             # a frame a hold cut short goes on from there, and no other starts
	held_at = 0
	eye_kept = false
	if from == 0:
		if not KFLightTable.source.is_empty():
			coll.look = KFLightTable.reset(coll.look)
		KFGame.render_flags_reset()
	else:
		controller = held_controller
	held_controller = controller
	var lt := get_node_or_null("../Loot")
	if from < 1 and lt and lt.has_method("objects_frame"):
		lt.objects_frame()          # object_interpreter, slot by slot (interpret.gd)
		if _held(-1 if lt.interp != null and lt.interp.at > 0 else 1):
			return
	var an := get_node_or_null("../Actors")
	if from >= 2 and an and an.has_method("solid"):
		creatures = an.solid()      # those there now, another level's maybe
	if from < 2:
		KFCollision.lob = -1            # what the walking of this frame leaves on the stack (collision.gd low)
		KFCollision.low.fill(KFCollision.KEEP)
	elif from < 6:
		KFCollision.low.fill(KFCollision.UNSAID)      # a menu, a page, a talk came between
	if from < 2 and controller:     # not in F1's flight, the port's own, where the world goes on
		KFMap.walk(gx, gz)          # player_controller's first: the cell walked (map.gd)
		creatures = an.solid() if an and an.has_method("solid") else []
		_status()                   # sub_80030e14
		_pad_frame()
		_pause_test()
		if _held(2):
			return
	if from < 4 and controller:
		if from < 3:
			_caps()
		thing_due = false
		menu_due = false
		_frame(dir, from == 3)
		if _held(3 if thing_due else 4 if menu_due else 5):
			return
	if from == 4:
		_use_and_menu(true)
		if _held(5):
			return
	if from < 6:
		if controller:
			_poison()
			_timers()
			_end_view()
			_weapon()               # held_item_tick, 0x80032150
			_worn()
		if an and an.has_method("game_frame"):
			an.game_frame()         # actor_tick_driver, game_main's fifth
		var fx := get_node_or_null("../Effects")
		if fx and fx.has_method("game_frame"):
			fx.game_frame()         # effect_driver, its sixth
		if lt and lt.has_method("level_frame"):
			lt.level_frame()        # level_overlay_tick, its eighth
		if _held(6):
			return
	var cr := get_node_or_null("../Crossing")
	if from < 7 and cr and cr.has_method("level_load"):
		cr.level_load()             # its ninth: a step of a change of level, which may stand the next one up
		if _held(8):
			return
	if from != 7 and lt and lt.has_method("scene_main"):
		lt.scene_main()             # cutscene_step, its tenth; after a fade this frame began too, as the game's blocking one
		if _held(7):
			return
	_listen()                       # camera_pose and audio_listener_set, its eleventh and twelfth
	# @orig game:0x80014f8c game_main+0x3b8  status:verified -- the thirteenth, light_table_step, after the scene's step
	if not KFLightTable.source.is_empty():
		coll.look = KFLightTable.step(coll.look)
	KFAudio.get_audio().frame_look(KFDisc.looked)      # res_upload_spu, its fifteenth


# USE and the menu hold the world inside the call that asks for them: the
# flight of a thing taken, a page, a talk, the menu are frames object_interact
# or pause_menu draw themselves, and when they are done the frame that was
# under way goes on -- the rest of player_controller, the creatures, the
# effects, the level's code. The port's holds are the nodes' (loot.gd _process,
# menu.gd), so the frame stops where it stands and _process ends it once
# nothing holds. Until 2026-12-25 the rest ran at once, before the thing was
# taken, and the level's code not at all that frame. A scene's movie and its
# fades are among them, and the frames either side of a teleport (capture.gd,
# until 2026-12-26 the rest of that frame was lost); and a warp to another
# level, whose world ends the frame (resume).
var held_at := 0                     # where the frame cut short goes on: -1 the objects' walk, 1 the controller, 2 its caps and arm, 3 the turn past the button's thing, 4 the menu's test, 5 its end, 6 level_load, 8 the scene's step, 7 the last; 0 none
var held_controller := true
var thing_due := false               # held in the button's thing, the rest of player_turn still to come
var menu_due := false                # held in object_interact, the menu's own test still to come


# @port engine -- whether what the frame has just done holds the world; if so, where the frame goes on
func _held(at: int) -> bool:
	if not KFGame.modal or not _holds():
		return false
	held_at = at
	eye_kept = not posed.is_empty()
	return true


# A menu lets the world go as it closes, before loot.gd has gone on with the
# walk or the conversation that asked for it; the frame waits for that too.
# @port engine -- whether a call the frame was inside is still being acted out by the nodes
func _holds() -> bool:
	var lt := get_node_or_null("../Loot")
	var m := get_node_or_null("../UI/Menu")
	var an := get_node_or_null("../Actors")
	var cr := get_node_or_null("../Crossing")
	if KFCrossing.leaving or cr != null and (bool(cr.get("scene_held")) or not cr.rounds.is_empty()):
		return true
	var cap := get_node_or_null("../Capture")
	if cap != null and bool(cap.get("visible")):       # screen_capture's frames, inside a teleport's arm
		return true
	return (lt != null and lt.has_method("_inside") and lt._inside()) or (m != null and str(m.get("state")) != "") \
		or (an != null and an.get("statue") != null and not an.statue.is_empty())


# The end of player_controller (0x80031e78), whatever the state: the poison
# counts down, and on every multiple of 30 -- 0x384 is one -- the screen
# flashes and one HP goes (hp_add, 0x8002a6a0; at 0 the player is thrown).
# So a spore that keeps striking, setting it back to 0x384 each frame, takes
# one HP a frame: 31 of 32 such frames in bp26, the other a roll resisted.
# @orig game:0x80031e78 player_controller+0xeac  status:verified -- a label inside player_controller; tools/effects.py against bp26; F3's test keeps the HP (the port's)
func _poison() -> void:
	if poison == 0:
		return
	if poison % 30 == 0:
		flash_colour = 0x960
		flash = 0x3C
		if not KFGame.test:          # F3's test, the port's: the poison takes nothing
			_hp_add(-1)
		elif hp == 0:
			_throw(null)
	poison -= 1


# hp_add(delta): the HP moved by delta; at 0 or below, 0 and the player
# thrown (player_throw(0)).
# @orig game:0x8002a6a0 hp_add  status:verified -- tools/against.py, the game's own over every snapshot (420 of 420 cases, byte for byte, and its sound); the self-test
func _hp_add(delta: int) -> void:
	var left := hp + delta
	if left <= 0:
		left = 0
		_throw(null)
	hp = left


# --- what is held or worn, every frame -----------------------------------------

const EARTH_SHIELD := 0x35           # 0x801b25d6: an MP every 900 frames under the sky
const GROUNDAL_SHIELD := 0x3A        # 0x801b25d6: the view dimmed every frame
const EVIL_CRESCENT := 0x16          # in hand: paralysis, 1 in 8 every 150 frames
const EVIL_RING := 0x52              # 0x801b25d9 or da: poison, 1 frame in 256
# sub_8003456c's arguments for the groundal shield (0x80032450): the
# background, near and far half way to (10, 10, 10), 0xd05 and 6000
const GROUNDAL_BLEND := [10, 10, 10, 0xD05, 0x1770, 0x800]


# hp_add_capped (0x80030be0): the HP plus `d`; at 0 or under, 0 and
# player_throw(0) -- a ["throw"] in `calls`; over the most, the most.
# @orig game:0x80030be0 hp_add_capped  status:verified -- through worn_tick, tools/worn.py: 4200 of 4200 runs of the game's own; the self-test this to it
static func hp_add_capped(st: Dictionary, d: int, calls: Array) -> void:
	var v := int(st["hp"]) + d
	if v <= 0:
		st["hp"] = 0
		calls.append(["throw", 0])
	elif int(st["hp_max"]) < v:
		st["hp"] = int(st["hp_max"])
	else:
		st["hp"] = v


# sub_80030c4c, which actor_take_hit calls when the player's weapon 0x1f
# strikes a creature it hurts: hp_add_capped with what it rolled (1 to 9) --
# the HP up to the most; at 0 or under the throw, which a heal cannot reach.
# @orig game:0x80030c4c sub_80030c4c  status:verified -- tools/against.py, 420 of 420 cases of the game's own over every snapshot, the roll and a step past either end: the HP, the throw at 0 and its sound; the self-test this to it
func drain_heal(d: int) -> void:
	var st := {"hp": hp, "hp_max": hp_max}
	var calls := []
	hp_add_capped(st, d, calls)
	hp = int(st["hp"])
	if not calls.is_empty():
		_throw(null)


# mp_add_capped (0x80030c6c): the same for the MP, with no throw.
# @orig game:0x80030c6c mp_add_capped  status:verified -- through worn_tick, tools/worn.py: 4200 of 4200 runs of the game's own; the self-test this to it
static func mp_add_capped(st: Dictionary, d: int) -> void:
	var v := int(st["mp"]) + d
	if v <= 0:
		st["mp"] = 0
	elif int(st["mp_max"]) < v:
		st["mp"] = int(st["mp_max"])
	else:
		st["mp"] = v


# player_controller's last stretch (0x80032158), after held_item_tick and
# whatever the state: with a weapon in hand, one HP when `clock` is a multiple
# of its record's +0x16 and one MP of +0x18, and the earth shield's MP every
# 900 frames while sky_on; then for each of the seven worn pieces regen_hp and
# regen_mp on its record's four periods (`periods`, KFEquip's: HP gained,
# lost, MP gained, lost); the evil crescent's paralysis (a draw only on the
# 150th frame), the groundal shield's blend (["blend", r, g, b, near, far,
# k] in `calls`), the evil ring's poison (a draw every frame); the clock + 1.
# `st` holds "clock", "weapon", "worn", "hp", "hp_max", "mp", "mp_max",
# "sky", "paralysis" and "poison"; `weapons` the 68-byte records; `rnd` rand.
# @orig game:0x80032158 player_controller+0x118c  status:verified -- tools/worn.py: 4200 of 4200 runs of the game's own over 21 snapshots, the fields, the calls in order, the draws and all of RAM but the stack; the self-test this to it
# @orig game:0x80030cbc regen_hp  status:verified -- the armour's +0x14 and +0x16, as worn_tick's loop
# @orig game:0x80030d68 regen_mp  status:verified -- the armour's +0x18 and +0x1a, as worn_tick's loop
static func worn_tick(st: Dictionary, weapons: Array, periods: Array, rnd: Callable,
		calls: Array) -> void:
	var clock_now := int(st["clock"])
	var worn_now: Array = st["worn"]
	var weapon := int(st["weapon"])
	if weapon != NO_WEAPON and weapon < weapons.size():
		var rec: PackedByteArray = weapons[weapon]
		if _period(clock_now, KFWeapon.u16(rec, 0x16)):
			hp_add_capped(st, 1, calls)
		if _period(clock_now, KFWeapon.u16(rec, 0x18)):
			mp_add_capped(st, 1)
		if int(worn_now[2]) == EARTH_SHIELD and int(st["sky"]) != 0 and clock_now % 900 == 0:
			mp_add_capped(st, 1)
	for k in 7:
		var id := int(worn_now[k])
		if id == KFEquip.NONE or id - KFEquip.ARMOUR_FIRST >= periods.size():
			continue
		var p: Array = periods[id - KFEquip.ARMOUR_FIRST]
		if _period(clock_now, int(p[0])):
			hp_add_capped(st, 1, calls)
		if _period(clock_now, int(p[1])):
			hp_add_capped(st, -1, calls)
		if _period(clock_now, int(p[2])):
			mp_add_capped(st, 1)
		if _period(clock_now, int(p[3])):
			mp_add_capped(st, -1)
	if weapon == EVIL_CRESCENT and clock_now % 150 == 0:
		if int(rnd.call()) >> 12 == 0:
			st["paralysis"] = 200
	if int(worn_now[2]) == GROUNDAL_SHIELD:
		calls.append(["blend"] + GROUNDAL_BLEND)
	if int(worn_now[5]) == EVIL_RING or int(worn_now[6]) == EVIL_RING:
		if int(rnd.call()) >> 7 == 0:
			st["poison"] = 0x384
	st["clock"] = (clock_now + 1) & 0xFFFFFFFF


# @port helper -- divu and mfhi: the clock a multiple of the period, 0 never
static func _period(c: int, period: int) -> bool:
	return period != 0 and c % period == 0


# worn_tick on the player, at the controller's end: what it leaves in the
# HP, MP, the paralysis and the poison; a throw at 0 HP; the groundal
# shield's blend into the frame's tile_look, when it is worn. F3's test,
# the port's, keeps the HP it would take, as it does the poison's.
# @port helper -- worn_tick on the player, the light table and the throw
func _worn() -> void:
	var sky := get_node_or_null("../Sky")
	var st := {"clock": clock, "weapon": weapon_id, "worn": worn, "hp": hp,
		"hp_max": hp_max, "mp": mp, "mp_max": int(character.get("mp_max", 30)),
		"sky": 1 if sky == null or bool(sky.get("on")) else 0,
		"paralysis": int(caps["paralysis"]), "poison": poison}
	var calls := []
	worn_tick(st, KFWeapon.records, equip.periods, _rand, calls)
	clock = int(st["clock"])
	mp = int(st["mp"])
	caps["paralysis"] = int(st["paralysis"])
	poison = int(st["poison"])
	var blend := []
	var thrown := false
	for c in calls:
		if str(c[0]) == "blend":
			blend = [int(c[4]), int(c[5]), int(c[6]), [int(c[1]), int(c[2]), int(c[3])]]
		elif str(c[0]) == "throw":
			thrown = true
	if KFGame.test and int(st["hp"]) < hp:     # F3's test: nothing taken
		thrown = false
	else:
		hp = int(st["hp"])
	if thrown:
		_throw(null)
	if not blend.is_empty():
		coll.look = KFLightTable.blend(coll.look, blend[3], int(blend[0]), int(blend[1]), int(blend[2]))


# --- casting -------------------------------------------------------------------

const CAST_ARMS := {
	0x04: [[0, -0x200, 0x7D0], 1, 1], 0x4C: [[0, 0, 0x258], 1, 1],
	0x01: [[-0x7D0, 0x640, 0x3E8], 5, 3], 0x38: ["y", 3, 1], 0x0D: ["y", 1, 1],
	0x40: [null, 3, 1], 0x42: [null, 1, 1], 0x09: [[0, -0x190, 0x190], 1, 1],
	0x11: [[0, -0x258, 0x258], 1, 1], 0x14: ["x", 5, 2], 0x47: ["x", 5, 2],
	0x02: [null, 3, 1], 0x0B: [null, 0xC, 1], 0x07: [[0, 0, 0], 2, 1],
	0x08: [null, 4, 2],
}
const ONE_SHOT := [0x00, 0x05, 0x06, 0x0C, 0x0F, 0x10, 0x13, 0x15, 0x1D, 0x36, 0x37,
	0x3A, 0x3C, 0x3E, 0x44, 0x45, 0x46, 0x48, 0x49, 0x4B]
const TIMED := {0x1A: ["b56a", 0x708, 2], 0x1C: ["b56e", 0x708, 2], 0x1B: ["b56c", 0xC8, 1]}
# The weapons' five marks' offsets (0x800818e4): x, y, z, 0
const WEAPON_MARKS := [[0, 0, 100, 0], [-1500, 0, 0, 0], [-3000, 0, -2000, 0],
	[1500, 0, 0, 0], [3000, 0, -2000, 0]]


# cast_spell, tools/magic.py's: nothing while an action is pending; the cost
# the record's +0x16, doubled by the groundal crown (head 0x26), halved by
# orladin's mail (body 0x2e), announce 9 when MP is short; nothing with weapon
# 0x1f; the eight healing and protecting spells' conditions (0x80011920) --
# light (0x1d) set there and done, 0x801b2572 = 0x384 -- each with one shot;
# then the magic meter must be full; the healing five practise; the meter
# and the swing's pause 0, MP spent, the spell pending a frame on, the eye
# offset -200, 200, 400 and what the spell's own arm of 0x80011940 makes of
# it and of the shots and their interval. `st` holds tools/magic.py's
# fields; `records` the spell_table records by index; `calls` collects
# ["announce", n], ["unlock", k], ["recalc"].
# @orig game:0x8002deec cast_spell  status:verified -- tools/magic.py: 1260 of 1260 casts as the game's own over 21 snapshots, fields and calls; the self-test this to it
static func cast_spell(st: Dictionary, spell: int, records: Dictionary, calls: Array) -> void:
	if int(st["pending"]) != 0xFF or spell == 0xFF:
		return
	var rec: PackedByteArray = records.get(spell, PackedByteArray())
	if rec.size() < 24:
		return
	var cost := int(rec[0x16]) | (int(rec[0x17]) << 8)
	if int(st["worn"][0]) == 0x26:
		cost <<= 1
	if int(st["worn"][1]) == 0x2E:
		cost >>= 1
	if int(st["mp"]) < cost:
		calls.append(["announce", 9])
		return
	if int(st["weapon"]) == 0x1F:
		return
	var one := false
	var k := spell - 0x17
	if k >= 0 and k < 8:
		match k:
			0:
				if int(st["hp"]) == int(st["hp_max"]):
					return
				one = true
			2:
				if int(st["poison"]) == 0:
					return
				one = true
			3, 4, 5:
				if int(st[["b56a", "b56c", "b56e"][k - 3]]) != 0:
					return
				one = true
			6:
				if int(st["light_t"]) != 0:
					return
				st["light_t"] = 0x384
				st["mp"] = (int(st["mp"]) - cost) & 0xFFFF
				skill_practice(st, rec, calls)
				return
			7:
				if not (int(st["hp"]) != int(st["hp_max"]) or int(st["curse_lv"]) != 0
						or int(st["dark_lv"]) != 0 or int(st["slow"]) != 0
						or int(st["paralysis"]) != 0):
					return
				one = true
	if one:
		st["count"] = 1
		st["interval"] = 1
	if int(st["meter"]) < 0x1388:
		return
	if spell == 0x17 or (spell >= 0x19 and spell <= 0x1C) or spell == 0x1E:
		skill_practice(st, rec, calls)
	st["off_x"] = -0xC8
	st["off_y"] = 0xC8
	st["off_z"] = 0x190
	st["meter"] = 0
	st["swing_pause"] = 0
	st["pending"] = spell
	st["delay"] = 1
	st["mp"] = (int(st["mp"]) - cost) & 0xFFFF
	if spell in ONE_SHOT:
		st["count"] = 1
		st["interval"] = 1
	elif CAST_ARMS.has(spell):
		var arm: Array = CAST_ARMS[spell]
		var offs = arm[0]
		if offs is String:
			if offs == "y":
				st["off_y"] = 0x1F4
			else:
				st["off_x"] = -0xC8
		elif offs != null:
			st["off_x"] = int(offs[0])
			st["off_y"] = int(offs[1])
			st["off_z"] = int(offs[2])
		st["count"] = int(arm[1])
		st["interval"] = int(arm[2])
	st["casting"] = spell


# skill_practice: for each skill k whose bit 1 << k the record's group (+5)
# has, its +3 into the count at 0x801b250a + 2k; at 400 the count is 0 again
# and the skill one higher -- 999 at most, announce 0x12 + k below that --
# then skill_unlock(k) and the stats.
# @orig game:0x8002a10c skill_practice  status:verified -- through cast_spell, the same 1260 casts
static func skill_practice(st: Dictionary, rec: PackedByteArray, calls: Array) -> void:
	var group := int(rec[5])
	for k in range(4, -1, -1):
		if group & (1 << k) == 0:
			continue
		st["practice"][k] = (int(st["practice"][k]) + int(rec[3])) & 0xFFFF
		if int(st["practice"][k]) < 0x190:
			continue
		st["practice"][k] = 0
		st["skills"][k] = (int(st["skills"][k]) + 1) & 0xFFFF
		if int(st["skills"][k]) >= 0x3E8:
			st["skills"][k] = 0x3E7
		else:
			calls.append(["announce", 0x12 + k])
		calls.append(["unlock", k])
		calls.append(["recalc"])


# player_action's arms for the healing and protecting spells: fire resist and
# missile shield two effects of their kind at the player and 0x801b256a /
# 0x801b256e to 0x708, refusal one and 0x801b256c to 0xc8, each then the
# stats; earth heal, antidote and blessings their effect alone.
# ["spawn", a0, a1, kind, point, the second stack word or null].
# @orig game:0x8002cd2c player_action+0xa20  status:verified -- the arms of 0x17, 0x19, 0x1a, 0x1b, 0x1c and 0x1e: tools/magic.py, 1260 of 1260 as the game's own; the attacking arms are not here
static func player_action(st: Dictionary, spell: int, calls: Array) -> void:
	if TIMED.has(spell):
		var t: Array = TIMED[spell]
		var n := int(t[2])
		for i in n:
			calls.append(["spawn", 0xA, 0x40, spell, 0x801B25F0, i if n == 2 else null])
		st[t[0]] = int(t[1])
		calls.append(["recalc"])
	elif spell in [0x17, 0x19, 0x1E]:
		calls.append(["spawn", 0xA, 0x40, spell, 0x801B25F0, null])


# player_turn's pending action, a frame (0x8002ff88): the delay down, and at 0
# player_action and a shot less -- nothing pending after the last, else the
# delay the interval again.
# @orig game:0x8002ff88 player_turn+0x16c  status:verified -- tools/magic.py, 1260 of 1260 frames as the game's own
static func pending_tick(st: Dictionary, calls: Array) -> void:
	if int(st["pending"]) == 0xFF:
		return
	st["delay"] = (int(st["delay"]) - 1) & 0xFF
	if int(st["delay"]) != 0:
		return
	calls.append(["action", int(st["pending"])])
	st["count"] = (int(st["count"]) - 1) & 0xFF
	if int(st["count"]) == 0:
		st["pending"] = 0xFF
	else:
		st["delay"] = int(st["interval"])


# The timers at player_controller's end (0x80031f0c): 0x801b256a, 256c and
# 256e down, the stats when one reaches 0; 0x801b2576 down holding MP at its
# most, announce 0x1b at its end; 0x801b2578 down, the stats and announce 0x1b
# at its end.
# @orig game:0x80031f0c player_controller+0xf40  status:verified -- tools/magic.py, 1260 of 1260 frames as the game's own
static func timers_tick(st: Dictionary, calls: Array) -> void:
	for name in ["b56a", "b56c", "b56e"]:
		if int(st[name]) != 0:
			st[name] = KFWeapon.s16(int(st[name]) - 1)
			if int(st[name]) == 0:
				calls.append(["recalc"])
	if int(st["b576"]) != 0:
		st["b576"] = KFWeapon.s16(int(st["b576"]) - 1)
		st["mp"] = int(st["mp_max"])
		if int(st["b576"]) == 0:
			calls.append(["announce", 0x1B])
	if int(st["b578"]) != 0:
		st["b578"] = KFWeapon.s16(int(st["b578"]) - 1)
		if int(st["b578"]) == 0:
			calls.append(["recalc"])
			calls.append(["announce", 0x1B])


# --- the attacking arms --------------------------------------------------------

const AIM_PLAIN := {
	0x00: [0x384, -1, []], 0x06: [0x1F4, -1, []], 0x37: [0x1F4, -1, []],
	0x40: [0x1B8, -1, []], 0x4C: [0x1C2, -1, []], 0x3C: [0x140, -1, []],
	0x3A: [0x226, -1, []], 0x3E: [0x2EE, -1, []], 0x4B: [0x2D0, -1, []],
	0x46: [0x1F4, -1, [0]], 0x15: [0x104, -1, []],
	0x38: [0x2BC, -1, ["view"]], 0x39: [0x2BC, -1, ["view"]], 0x0D: [0x2BC, -1, ["view"]],
	0x04: [0xFA, -1, ["view"]], 0x09: [0xFA, -1, ["view"]], 0x11: [0xFA, -1, ["view"]],
	0x10: [0xFA, -1, ["view"]], 0x05: [0xFA, -1, ["view"]], 0x42: [0x384, -1, ["view"]],
	0x44: [0x3E8, 0x7C, []], 0x45: [0x3E8, 0x7B, ["view"]],
}


# sub_8004d3c4: the awake creature (not +0xe 3) within `reach` -- twice it for
# flag 0x20000 -- whose bearing and pitch from `point` are nearest `yaw` and
# `pitch`: inside the two cones, or for flag 0x20000 a quarter of the distance
# and 0x200 off each instead; scored by the two differences and the distance
# over 128. `list` is the awake creatures in slot order, [slot, +0xe, +0x28,
# x, y, z, ...]; [its entry or null, the distance or -1].
# @orig game:0x8004d3c4 sub_8004d3c4  status:verified -- through spell_aim; tools/magic.py attack_check, 840 of 840 casts of the game's own player_action; the noise (a rand for each creature in the cones) through flame, tools/effects.py spell_hit_check
static func sight(c: KFCollision, list: Array, point: Array, yaw: int, pitch: int,
		reach: int, ycone: int, pcone: int, noise := 0, rnd: Callable = Callable()) -> Array:
	var best := 0x7530
	var chosen = null
	var dist := -1
	for e in list:
		if int(e[1]) == 3:
			continue
		var flags := int(e[2])
		var r := reach << 1 if flags & 0x20000 else reach
		var d := c.in_range(int(e[3]), int(e[4]), int(e[5]), int(point[0]), 0xFFFF,
			int(point[2]), r, 0, 0)
		if d == -1:
			continue
		var dx := _s32(int(e[3]) - int(point[0]))
		var dy := _s32(int(e[4]) - int(point[1]))
		var dz := _s32(int(e[5]) - int(point[2]))
		var ayaw := KFWeapon.s16(c.vec_angle(dx, dz))
		var ln := c.isqrt(_s32((dx >> 3) * (dx >> 3) + (dz >> 3) * (dz >> 3)) & 0xFFFFFFFF) << 3
		var apitch := (-c.vec_angle(dy, ln)) & 0xFFF
		var by := (ayaw - yaw) & 0xFFF
		if by >= 0x800:
			by = 0x1000 - by
		var bp := (apitch - pitch) & 0xFFF
		if bp >= 0x800:
			bp = 0x1000 - bp
		if flags & 0x20000 and noise >= 0:
			d >>= 2
			by = KFWeapon.s16(by - 0x200)
			bp = KFWeapon.s16(bp - 0x200)
		elif ycone < by or pcone < bp:
			continue
		var score := by + bp + (d >> 7)
		if noise > 0:
			score += _s32(int(rnd.call()) * noise) >> 15
		if score < best:
			best = score
			chosen = e
			dist = d
	return [chosen, dist]


# sub_8002c164: a spell's start -- the cast offset turned by the view's
# angles (the pitch negated) from the eye, 0x640 above the feet -- the
# creature in sight within 0x55f0 and 0x200 either way, woken by its
# behaviour 0x82 unless its +0x28 has 0x100, and the velocity, the view's
# direction times `speed`. [point, velocity, the creature's entry or null,
# its distance].
# @orig game:0x8002c164 sub_8002c164  status:verified -- tools/magic.py attack_check, 840 of 840 casts of the game's own; the self-test this to it
static func spell_aim(st: Dictionary, speed: int, w, c: KFCollision, calls: Array) -> Array:
	var view: Array = st["view"]
	var pos: Array = st["pos"]
	var v := KFWeapon.vec_rotate(c, KFWeapon.s16(-int(view[0])), int(view[1]), int(view[2]),
		[int(st["off_x"]), int(st["off_y"]), int(st["off_z"])])
	var point := [_s32(int(v[0]) + int(pos[0])), _s32(int(v[1]) - 0x640 + int(pos[1])),
		_s32(int(v[2]) + int(pos[2]))]
	c.ratio = KFCollision.KEEP
	var found := sight(c, w.sight_list(), pos, KFWeapon.s16(int(view[1])),
		KFWeapon.s16(int(view[0])), 0x55F0, 0x200, 0x200)
	c.arctan_leaves(int(st.get("deep", 0)))
	var t = found[0]
	st["target"] = int(t[0]) if t != null else -1
	if t != null:
		var rec = w.kind_op(int(t[0]), 0x82)
		if rec != null and (int(t[2]) & 0x100) == 0:
			w.actor_switch(int(t[0]), rec)
			calls.append(["switch", int(t[0])])
	var d := c.direction_from_angles(int(view[0]), int(view[1]))
	if st.has("deep") and int(st["deep"]) == -0x100:      # the weapon's: the last words the aim leaves on the stack
		KFCollision.low[0] = 0x1000
		KFCollision.low[1] = int(d[2]) & 0xFFFFFFFF
		KFCollision.low[2] = speed
	var vel := []
	for i in 3:
		vel.append(KFWeapon.s16((int(d[i]) * KFWeapon.s16(speed)) >> 12))
	return [point, vel, t, int(found[1])]


# player_action's attacking arms (0x8002c364 on): each aims and spawns its
# effects -- ["spawn", a1, kind, point, [["vel", x, y, z], "view" or a
# number ...]] -- as tools/magic.py attack makes them. Meteor (8) leads its
# creature by its velocity and keeps it where the lead would collide;
# lightning (0x13) sends kind 0x71 with the distance / 600 - 8 (2 least, 10
# with no creature); fire storm (2) its creature's slot; the weapons' 0x48,
# 0x49 and 0x4a a mark and four more round it, from offsets at 0x800818e4.
# `w` answers the world: sight_list, kind_op, actor_switch, collide, spawn
# (the slot, or 0), rand.
# @orig game:0x8002c364 player_action+0x58  status:verified -- the attacking arms; tools/magic.py attack_check, 840 of 840 casts of the game's own, every spawn, the creature woken, the state left; the self-test this to it
static func attack_action(st: Dictionary, action: int, w, c: KFCollision, calls: Array) -> void:
	if AIM_PLAIN.has(action):
		var arm: Array = AIM_PLAIN[action]
		var r := spell_aim(st, int(arm[0]), w, c, calls)
		_spawn(w, calls, 0x42, action if int(arm[1]) < 0 else int(arm[1]), r[0],
			[["vel"] + (r[1] as Array)] + (arm[2] as Array))
		return
	match action:
		0x36:
			for i in 4:
				st["off_z"] = KFWeapon.s16(800 * (3 - i))
				var r := spell_aim(st, 0x1F4, w, c, calls)
				_spawn(w, calls, 0x42, 0x36, r[0], [["vel"] + (r[1] as Array), 3 - i])
		0x0F:
			var r := spell_aim(st, 0x12C, w, c, calls)
			var pt: Array = r[0]
			pt[1] = _s32(int(pt[1]) + 0x540)
			var vel: Array = r[1]
			vel[1] = 0
			_spawn(w, calls, 0x42, 0x0F, pt, [["vel"] + vel, "view", 0])
			_spawn(w, calls, 0x42, 0x0F, pt, [["vel"] + vel, "view", 1])
		0x07:
			_spawn(w, calls, 0x43, 0x07, st["pos"], [0, 0x1000, 0x100, 0x1000, 1])
		0x08, 0x0C:
			var r := spell_aim(st, 0x1B58, w, c, calls)
			var pt: Array = r[0]
			var vel: Array = r[1]
			var t = r[2]
			if t == null:
				pt = [_s32(int(pt[0]) + int(vel[0])), int(st["pos"][1]), _s32(int(pt[2]) + int(vel[2]))]
			elif action == 0x0C:
				pt = [int(t[3]), int(t[4]), int(t[5])]
			else:
				pt = []
				for i in 3:
					var v := _s32(int(t[6 + i]) << 14)
					var q := (v * 0x64D319FF) >> 32
					pt.append(_s32((q >> 8) - (v >> 31) + int(t[3 + i])))
				calls.append(["collide", int(pt[0]), int(pt[1]), int(pt[2])])
				if w.collide(int(pt[0]), int(pt[1]), int(pt[2])):
					pt = [int(t[3]), int(t[4]), int(t[5])]
			_spawn(w, calls, 0x43 if action == 0x08 else 0x42, 0x5F if action == 0x08 else 0x0C,
				pt, [0])
		0x0B:
			var r := spell_aim(st, 0x104, w, c, calls)
			var vel: Array = r[1]
			vel[0] = KFWeapon.s16(int(vel[0]) - 0x10 + (int(w.rand()) >> 10))
			vel[1] = KFWeapon.s16(int(vel[1]) - 0x10 + (int(w.rand()) >> 10))
			_spawn(w, calls, 0x42, 0x0B, r[0], [["vel"] + vel, _s32(0xE - int(st["count"]))])
		0x13:
			var r := spell_aim(st, 0x258, w, c, calls)
			var d := int(r[3])
			if d != -1:
				d = d / 600 - 8
				if d < 2:
					d = 2
			else:
				d = 0xA
			var vel: Array = r[1]
			vel[1] = 0
			_spawn(w, calls, 0x42, 0x71, r[0], [["vel"] + vel, d])
		0x02:
			var r := spell_aim(st, 0x1F4, w, c, calls)
			var t = r[2]
			_spawn(w, calls, 0x42, 0x02, r[0], [["vel"] + (r[1] as Array),
				int(t[0]) if t != null else 0xFF, int(st["count"])])
		0x01:
			var r := spell_aim(st, 0x23A, w, c, calls)
			_spawn(w, calls, 0x42, 0x01, r[0], [["vel"] + (r[1] as Array), "view"])
			st["off_x"] = KFWeapon.s16(int(st["off_x"]) + 0x3E8)
		0x14, 0x47:
			var view: Array = st["view"]
			var yaw := int(view[1])
			st["view"] = [int(view[0]), (yaw - 2 * int(st["off_x"])) & 0xFFFF, int(view[2])]
			var r := spell_aim(st, 0xAA, w, c, calls)
			st["off_x"] = KFWeapon.s16(int(st["off_x"]) + 0x64)
			st["view"] = [int(view[0]), yaw, int(view[2])]
			_spawn(w, calls, 0x42, action, r[0], [["vel"] + (r[1] as Array), "view",
				0x258, 0x3C, 0x80, 0x8C, 0xA0])
		0x48, 0x49, 0x4A:
			var kind := 0x78 if action == 0x48 else 0x7A
			var child := 0x5C if action == 0x48 else 0x5D
			var offs: Array = st["offsets"]
			_set_off(st, offs[0])
			var r := spell_aim(st, 0x258, w, c, calls)
			var got := _spawn(w, calls, 0x42, kind, r[0], [["vel"] + (r[1] as Array), "view"])
			if got != 0:
				for i in range(1, 5):
					_set_off(st, offs[i])
					var r2 := spell_aim(st, 0x258, w, c, calls)
					_spawn(w, calls, 0x42, child, r2[0], [["vel"] + (r2[1] as Array), got - 1])


# @port helper -- an arm's spawn: recorded, and handed to the world; the slot's number + 1, or 0
static func _spawn(w, calls: Array, a1: int, kind: int, point: Array, args: Array) -> int:
	calls.append(["spawn", a1, kind, point.duplicate(), args.duplicate(true)])
	return int(w.spawn(a1, kind, point, args))


# @port helper -- the cast offset off one of the weapons' marks at 0x800818e4
static func _set_off(st: Dictionary, o: Array) -> void:
	st["off_x"] = int(o[0])
	st["off_y"] = int(o[1])
	st["off_z"] = int(o[2])
	st["off_w"] = int(o[3])


# The world the attacking arms ask, when the player casts: the creatures from
# actors.gd, their behaviour 0x82 and the switch to it, the effects' spawn.
# @port helper -- the awake creatures for sight, in slot order
func sight_list() -> Array:
	var out := []
	var an := get_node_or_null("../Actors")
	if an == null or an.get("actors") == null:
		return out
	var list: Array = an.get("actors")
	for k in list.size():
		var a = list[k]
		if a == null or int(a.get("st", 0)) != 1:
			continue
		out.append([k, int(a.get("op", 0)), int(a.get("eflags", 0)), int(a["px"]), int(a["py"]),
			int(a["pz"]), int(a.get("vx", 0)), int(a.get("vy", 0)), int(a.get("vz", 0))])
	return out


# @port helper -- kind_behaviour_with_op for a creature, by its slot
func kind_op(slot: int, op: int):
	var an := get_node_or_null("../Actors")
	if an and an.has_method("behaviour_of"):
		return an.call("behaviour_of", slot, op)
	return null


# @port helper -- actor_switch on a creature, by its slot
func actor_switch(slot: int, rec) -> void:
	var an := get_node_or_null("../Actors")
	if an and an.get("actors") != null and an.get("actors")[slot] != null:
		KFCreatureAI.switch_to(an.get("actors")[slot], rec)


# collide_wrapper_actor for meteor's lead (radius and height 0xa): the
# tiles there, through effects.gd's.
# @port helper -- meteor's lead test, handed to effects.gd collide_wrapper
func collide(x: int, y: int, z: int) -> bool:
	var fx := get_node_or_null("../Effects")
	return fx != null and int(fx.call("collide_wrapper", x, y, z, 0xA, 0xA)) != 0


# @port helper -- an arm's effect into effects.gd; its slot's number + 1, or 0
func spawn(a1: int, kind: int, point: Array, args: Array) -> int:
	var fx := get_node_or_null("../Effects")
	if fx == null:
		return 0
	var pt := PackedByteArray()
	pt.resize(16)
	for i in 3:
		pt.encode_s32(4 * i, int(point[i]))
	var out := []
	for a in args:
		if a is Array:
			var b := PackedByteArray()
			b.resize(8)
			for i in 3:
				b.encode_s16(2 * i, int(a[1 + i]))
			out.append(b)
		elif a is String:
			var b := PackedByteArray()
			b.resize(8)
			for i in 3:
				b.encode_s16(2 * i, int(seen[i]))
			out.append(b)
		else:
			out.append(int(a))
	var s := int(fx.call("spawn", 0xA, a1, kind, pt, out))
	return s / 0x4C + 1 if s >= 0 else 0


# @port helper -- KFRand.rand, the game's one sequence, for haze
func rand() -> int:
	return KFRand.rand()


# @port helper -- the player's casting fields as tools/magic.py's state
func _magic_state() -> Dictionary:
	return {"pending": pending, "count": shots, "interval": shot_gap,
		"delay": shot_delay, "mp": mp, "mp_max": int(character.get("mp_max", 30)),
		"hp": hp, "hp_max": hp_max, "weapon": weapon_id, "poison": poison,
		"curse_lv": curse[0], "dark_lv": dark[0], "slow": caps["slow"],
		"paralysis": caps["paralysis"], "b56a": bonus[0], "b56c": shielded,
		"b56e": bonus[1], "b576": mp_hold, "b578": bonus[2], "light_t": light[1],
		"meter": magic_meter, "swing_pause": int(wstate["pause"]),
		"off_x": cast_off[0], "off_y": cast_off[1], "off_z": cast_off[2],
		"casting": casting, "worn": worn, "practice": practice,
		"skills": character.get("grow", [0, 0, 0, 0, 10])}


# @port helper -- the state back into the player, and what it asked for done
func _magic_put(st: Dictionary, calls: Array) -> void:
	pending = int(st["pending"])
	shots = int(st["count"])
	shot_gap = int(st["interval"])
	shot_delay = int(st["delay"])
	mp = int(st["mp"])
	bonus = [int(st["b56a"]), int(st["b56e"]), int(st["b578"])]
	shielded = int(st["b56c"])
	mp_hold = int(st["b576"])
	light[1] = int(st["light_t"])
	magic_meter = int(st["meter"])
	wstate["pause"] = int(st["swing_pause"])
	cast_off = [int(st["off_x"]), int(st["off_y"]), int(st["off_z"])]
	casting = int(st["casting"])
	for c in calls:
		match str(c[0]):
			"announce":
				KFMessages.announce(int(c[1]))
			"unlock":
				for b in KFLevels.skill_unlock(character, int(c[1]), KFTalk.flags):
					KFMessages.announce(int(b))
			"recalc":
				recalc_stats()
			"spawn":
				var fx := get_node_or_null("../Effects")
				if fx and fx.has_method("spawn"):
					var pt := PackedByteArray()
					pt.resize(16)
					pt.encode_s32(0, gx)
					pt.encode_s32(4, gy)
					pt.encode_s32(8, gz)
					fx.call("spawn", int(c[1]), int(c[2]), int(c[3]), pt,
						[null, c[5]])
			"action":
				_action(st, int(c[1]), (shots + 1) & 0xFF)     # before the shot is counted off


# player_action (0x8002c30c), what an action -- a spell cast, a weapon's
# shot, the pending action's turn -- becomes: the switch on it (77 arms,
# 0x800117e8) into the healing and protecting arms (player_action, on the
# magic state; their effects, timers and stats), the attacking ones
# (_attack), and for the other 35 and anything past 0x4c, nothing.
# @orig game:0x8002c30c player_action  status:verified -- every action 0..0x4c and four past the bound against the game's own over every snapshot (tools/magic.py whole_check: 1512 of 1512 attacking, 252 of 252 healing and protecting, 1638 of 1638 doing nothing); its table's 77 arms are 36, 6 and 35 to the end; the arms are the functions below and their own markers
func _action(st: Dictionary, action: int, count := shots) -> void:
	if action >= 0x4D:
		return
	var more := []
	player_action(st, action, more)
	_magic_put(st, more)
	_attack(action, count)


# player_action's attacking arms on the player: the view, the place, the cast
# offset and the shots as the arms read them, and the offset as they leave it;
# `deep` where on the stack the aim works, off player_turn's.
# @port helper -- attack_action on the player's fields, the player as its world
func _attack(action: int, count := shots, deep := 0) -> void:
	if not (AIM_PLAIN.has(action) or action in [0x36, 0x0F, 0x07, 0x08, 0x0C, 0x0B,
			0x13, 0x02, 0x01, 0x14, 0x47, 0x48, 0x49, 0x4A]):
		return
	var st := {"view": [int(seen[0]) & 0xFFFF, int(seen[1]) & 0xFFFF, int(seen[2])], "pos": [gx, gy, gz],
		"off_x": cast_off[0], "off_y": cast_off[1], "off_z": cast_off[2], "off_w": 0,
		"count": count, "offsets": WEAPON_MARKS, "target": -1, "deep": deep}
	var calls := []
	attack_action(st, action, self, coll, calls)
	cast_off = [int(st["off_x"]), int(st["off_y"]), int(st["off_z"])]


# spell_begin (spell, commit, n): with the MP for its cost, the spell is the
# one cast; on the commit -- a weapon's first shot -- the magic meter and its
# pause go to 0, the MP pays and 0x36 sounds 0x63; 0x47 sounds 0x61 every time;
# the eye's offset for the spell (0x42's turned by n << 9, 0x47's 300 n - 300
# across, every other 200, 200, 400) and player_action at once. Until
# 2026-12-26 the port played neither sound.
# @orig game:0x8002d130 spell_begin  status:verified -- tools/weapon.py spell_begin, 200 of 200 as the game's own, player_action stood in for (magic_check); whole, the two sounds among it, in the world's frames of one who casts by the weapon (tools/worldframe.py --only blade, 14 940 of 14 940; either sound left out, or the charged spell after the swing's sound, caught there)
func spell_begin(spell: int, commit: bool, n: int) -> void:
	var rec: PackedByteArray = _spell_records().get(spell, PackedByteArray())
	if rec.size() < 24:
		return
	var cost := int(rec[0x16]) | (int(rec[0x17]) << 8)
	if mp < cost:
		return
	casting = spell
	if commit:
		magic_meter = 0
		magic_pause = 0
		mp = (mp - cost) & 0xFFFF
		if spell == 0x36:
			KFAudio.get_audio().play_2d(0x63, 0x6E)
	if spell == 0x42:
		var a := (n << 9) & 0xFFFFFFFF
		cast_off = [coll._s16(coll.game_cos(a) >> 3), coll._s16(coll.game_sin(a) >> 3), 0x258]
	elif spell == 0x47:
		KFAudio.get_audio().play_2d(0x61, 0x6E)
		cast_off = [0, coll._s16(300 * n - 300), 0x190]
	else:
		cast_off = [0xC8, 0xC8, 0x190]
	KFInfo.note("player: the weapon's spell 0x%x%s" % [spell, ", the MP paid" if commit else ""])
	_attack(spell, shots, -0x100)


# @port helper -- the three buttons player_turn writes into the combination's table (gp+0x1b8): bind_use, bind_attack, bind_action
func _combo_buttons() -> Array:
	if KFPad.binding.is_empty():
		KFPad.apply()
	return [KFPad.binding[KFPad.USE], KFPad.binding[KFPad.ATTACK], KFPad.binding[KFPad.ACTION]]


# @port helper -- spell_table's records, as the effects hold them (fxrecords.json)
func _spell_records() -> Dictionary:
	var fx := get_node_or_null("../Effects")
	if fx and fx.get("records") != null:
		return fx.get("records")
	return {}


# player_turn (0x8002fe1c), the controller's first call each frame: the
# combination's table (bind_use, bind_attack, bind_action -- _combo_buttons),
# the casting buttons and the pending action (_cast_buttons), the USE stretch
# (_use), and unless USE is held the combination and a swing on the attack
# button's edge when the pause after the last blow is over and no
# combination is under way (KFWeapon.combo). swing_start starts nothing with
# no weapon in hand or while paralysed (0x801b2568); following the emulator,
# the swing is the game's (ghost.gd).
# @orig game:0x8002fe1c player_turn  status:verified -- whole, tools/magic.py turn_check: 1260 of 1260 frames of the game's own over every snapshot, the calls in order (cast_spell, item_consume, use_item, player_action, weapon_may_cast, swing_start), magic's fields, the combination's place and table; its stretches are the functions it calls here, each with its own marker
func _player_turn(on := false) -> bool:
	if not _cast_buttons(on):
		return false
	var rest := _use()
	if rest and weapon_id < KFWeapon.records.size() and not KFGame.follow:
		var rec: PackedByteArray = KFWeapon.records[weapon_id]
		var full := int(wstate["meter"]) == KFWeapon.FULL and magic_meter == KFWeapon.FULL
		var may := KFWeapon.may_cast(weapon_id, rec, 1, character.get("spells", []), stat, working)
		var three := _combo_buttons()
		var any := int(three[0]) | int(three[1]) | int(three[2])
		var press := buttons_now if buttons_now & any != 0 and buttons_prev & any == 0 else 0
		var ph := KFWeapon.combo(combo, rec, press, _hit_slot(KFPad.ATTACK), three, may, full,
			int(wstate["pause"]))
		if ph >= 0 and int(caps["paralysis"]) == 0:
			KFWeapon.start(wstate, rec, magic_meter, ph)
			if ph == 1:
				KFInfo.note("player: the combination -- the weapon's second swing")
	return true


# player_turn's buttons (0x8002fe1c on): the action button's edge casts magic
# A unless the weapon's own magic is firing (0x801b25b2, its shots left) or a
# combination is under way (0x801b25aa); the square button's (bind_map) the
# button's spell, or uses its thing (button_calls). Then the pending action.
# False when the thing holds the world -- a page, a talk, a level's scene, frames
# inside use_item -- and the pending action and the rest wait for it (`on`).
# @port helper -- the casting buttons and the pending action on the player's fields, as _player_turn runs them
func _cast_buttons(on := false) -> bool:
	var st := _magic_state()
	var calls := []
	var recs := _spell_records()
	if not on and _hit_slot(KFPad.ACTION) and int(wstate.get("shots", 0)) == 0 and int(combo["time"]) == 0:
		cast_spell(st, spell_a, recs, calls)
	if not on and _hit_slot(KFPad.MAP):
		var held := int(inventory.a[item_b]) if item_b >= 0 and item_b < inventory.a.size() else 0
		var todo := button_calls(spell_b, item_b, held)
		var thing := false
		for c in todo:
			if str(c[0]) == "cast":
				cast_spell(st, int(c[1]), recs, calls)
			else:
				thing = true
		if thing:
			# the thing acts on the player itself: what the casts left, first
			_magic_put(st, calls)
			calls = []
			for c in todo:
				match str(c[0]):
					"announce":
						KFMessages.announce(int(c[1]))
					"consume":
						item_consume(int(c[1]))
					"use":
						var lt := get_node_or_null("../Loot")
						if lt:
							lt.use_item(int(c[1]))
			if KFGame.modal and _holds():
				thing_due = true
				return false
			st = _magic_state()
	pending_tick(st, calls)
	_magic_put(st, calls)
	return true


# The square button's edge (0x8002fef8): the button's spell (0x801b25ac)
# cast, and its thing (0x801b25ad) -- held, eaten first by item_consume when
# eats() says so and then used (use_item from player_pos and player_pitch);
# held none, "Nothing happens" (0xa). The calls in order: ["cast", spell],
# ["announce", 0xa], ["consume", thing], ["use", thing].
# @orig game:0x8002febc player_turn+0xa0  status:verified -- 1260 of 1260 runs of the game's own stretch over the snapshots, the calls in order (tools/magic.py button_check)
static func button_calls(spell: int, thing: int, held: int) -> Array:
	var out := []
	if spell != 0xFF:
		out.append(["cast", spell])
	if thing == 0xFF:
		return out
	if held == 0:
		out.append(["announce", 0xA])
		return out
	if eats(thing):
		out.append(["consume", thing])
	out.append(["use", thing])
	return out


# item_eaten_first (0x8002fddc): whether item_consume eats the thing before
# use_item has it -- the herbs and stones 0x68..0x6d, the two fruits 0x6f and
# 0x70 (whose arms are use_item's) and the potions 0x77 and 0x78, seventeen
# arms from 0x80011a78; verdite and the crystals are use_item's alone.
# @orig game:0x8002fddc item_eaten_first  status:verified -- through player_turn's stretch, 1260 of 1260 runs of the game's own (tools/magic.py)
static func eats(thing: int) -> bool:
	return (thing >= 0x68 and thing <= 0x6D) or thing == 0x6F or thing == 0x70 \
		or thing == 0x77 or thing == 0x78


# item_consume (0x8001b254): one of a thing out of inventory_a and its good --
# the earth herb HP +50, the antidote the poison and HP +15, the herbal liquid
# HP to the full, the dragon crystal HP and MP to the full, the blood stone
# the paralysis off and the slowing held to 0x40, the moon stone MP +40, the
# blue potion HP +100, the gold potion HP +200 and MP +100, each held to its
# most; the fruits only counted down (use_item has their arms), a potion's
# crystal flask back; the blood stone and sub_8001b4f8 hold the curse and the
# darkness timers to 0x40, and sub_8001b4f8 (the dragon crystal and the gold
# potion) clears the poison, the paralysis and the slowing first; the sound 9
# as it is eaten. Verdite, the crystals and a thing not held are left. True
# when it ate.
# @orig game:0x8001b254 item_consume  status:verified -- tools/against.py, 420 of 420 cases of the game's own: every eaten thing's good and cure, the crystal flask, the clamp and the sound 9
func item_consume(id: int) -> bool:
	if id == 0x6E or (id >= 0x71 and id <= 0x76) or int(inventory.a[id]) == 0:
		return false
	match id:
		0x68:
			hp = (hp + 0x32) & 0xFFFF
		0x69:
			poison = 0
			hp = (hp + 0xF) & 0xFFFF
		0x6A:
			hp = hp_max
		0x6B:
			hp = hp_max
			mp = int(character.get("mp_max", mp))
			_cure_conditions()                  # sub_8001b4f8 (0x8001b434)
		0x6C:                                       # the blood stone (0x8001b350)
			if coll._s16(int(caps["paralysis"])) > 0:
				caps["paralysis"] = 0
			if coll._s16(int(caps["slow"])) >= 0x41:
				caps["slow"] = 0x40
			_curse_hold()
			_dark_hold()
		0x6D:
			mp = (mp + 0x28) & 0xFFFF
		0x77:
			hp = (hp + 0x64) & 0xFFFF
		0x78:
			hp = (hp + 0xC8) & 0xFFFF
			mp = (mp + 0x64) & 0xFFFF
			_cure_conditions()
	if hp > hp_max:
		hp = hp_max
	if mp > int(character.get("mp_max", mp)):
		mp = int(character.get("mp_max", mp))
	inventory.a[id] = int(inventory.a[id]) - 1
	if id == 0x77 or id == 0x78:
		inventory.a[0x76] = (int(inventory.a[0x76]) + 1) & 0xFF   # the crystal flask back
	KFAudio.get_audio().ui(9)
	return true


# sub_8001b4f8 (0x8001b4f8): the paralysis let go, the slowing held to 0x40,
# the poison gone, and the curse and darkness timers held down (below).
# @orig game:0x8001b4f8 sub_8001b4f8  status:verified -- through item_consume, tools/against.py, 420 of 420 cases of the game's own, the dragon crystal's and the gold potion's
func _cure_conditions() -> void:
	if coll._s16(int(caps["paralysis"])) > 0:
		caps["paralysis"] = 0
	if coll._s16(int(caps["slow"])) >= 0x41:
		caps["slow"] = 0x40
	poison = 0
	_curse_hold()
	_dark_hold()


# sub_8001b594 (0x8001b594): the curse's timer held down to 0x40 and its
# level cleared when it was above.
# @orig game:0x8001b594 sub_8001b594  status:verified -- through item_consume, tools/against.py, 420 of 420 cases of the game's own
func _curse_hold() -> void:
	if coll._s16(int(curse[0])) >= 0x41:
		curse[0] = 0x40
		curse[1] = 0


# sub_8001b564 (0x8001b564): the darkness's timer held down to 0x40 and its
# level cleared when it was above.
# @orig game:0x8001b564 sub_8001b564  status:verified -- through item_consume, tools/against.py, 420 of 420 cases of the game's own
func _dark_hold() -> void:
	if coll._s16(int(dark[0])) >= 0x41:
		dark[0] = 0x40
		dark[1] = 0


# pause_menu's end (0x8001a978): what "use magic" handed back, with 0x1000
# set, cast as the menu goes -- after the screen behind it is put back and
# before sub_800305d8's clear_movement_state. It waits as the pending action
# for player_turn, as a button's cast does.
# @orig game:0x8001a978 pause_menu+0x204  status:verified -- tools/worldframe.py --only item, 31 534 of 31 534 frames of the game's own loop over all 28 levels (framecheck.gd), a fifth of its menus a spell of the thirty-two
func cast_from_menu(spell: int) -> void:
	var st := _magic_state()
	var calls := []
	cast_spell(st, spell, _spell_records(), calls)
	_magic_put(st, calls)


# @port helper -- timers_tick on the player, at the controller's end
func _timers() -> void:
	var st := _magic_state()
	var calls := []
	timers_tick(st, calls)
	_magic_put(st, calls)


# An effect's strike (effect_strike 0x80053850 -> effect_hurt_player
# 0x8002b114 -> player_take_hit 0x8002ab18): the eight attacks and the effect
# of its spell_table record, the scale its distance gave and its percentage.
# @port helper -- an effect's strike into take_hit, from its point
func take_effect(attacks: Array, effect: int, scale: int, pct: int, point: Vector3i) -> void:
	_hit(attacks, effect, scale, pct, point)


# player_take_hit, tools/status.py's: nothing at all while 0x801b25b4 is set
# or 0x801b256c runs; else the five durations as what is worn leaves them,
# the attacks less what it turns away -- rnd drawn just where the game draws
# rand -- the effect's arm, and the damage of the eight, which apply_damage
# is handed. `st` holds what it reads and writes: "worn", "guard",
# "shielded", "resist", "mp", "mp_max", "poison", "curse_lv", "curse_t",
# "dark_t", "light_t", "paralysis", "slow", "defence", "stat", "k" and
# "recalc", player_recalc_stats's state, which the curse runs with the curse
# on before the damage; it leaves the recalculation in "recalced". The damage,
# or -1 when nothing gets through.
# @orig game:0x8002ab18 player_take_hit  status:verified -- tools/status.py: 840 of 840 hits as the game's own takes them over 21 snapshots, status, damage and rand draws; the self-test this to it
static func take_hit(st: Dictionary, attacks: Array, effect: int, scale: int, pct: int,
		rnd: Callable, eq: KFEquip) -> int:
	if int(st["guard"]) != 0 or int(st["shielded"]) != 0:
		return -1
	var d := hit_durations(st["worn"])
	var a := hit_shield(st["worn"], attacks, rnd)
	match effect & 0xF:
		1:
			st["curse_t"] = int(d[3])
			st["curse_lv"] = 1
			var rs: Dictionary = (st["recalc"] as Dictionary).duplicate()
			rs["curse"] = 1
			var r := eq.recalc(rs)
			st["defence"] = r["defense"]
			st["stat"] = int(r["stat"])
			st["recalced"] = r
		2:
			st["dark_t"] = int(d[2])
			st["light_t"] = 0
		3:
			if int(st["resist"]) < (100 * int(rnd.call())) >> 15:
				st["poison"] = int(d[1])
		4:
			st["paralysis"] = int(d[0])
		5:
			st["slow"] = int(d[4])
		6:
			var cut := int(st["mp_max"]) >> 4
			st["mp"] = int(st["mp"]) - cut if cut < int(st["mp"]) else 0
		7:
			st["poison"] = 0
	var base := 0
	for i in 8:
		base += KFDamage.of_type(int(a[i]), int(st["defence"][i]), int(st["stat"]), int(st["k"]))
	var s1 := _s32(scale * base + 0x8000) >> 16
	return _s32(pct * s1) / 10


# The five durations -- paralysis, poison, darkness, curse, slowing -- from
# 0xc8, 0x384, 0xa8c, 0x546 and 0x1c2 as what is worn cuts them: silver arms
# (0x41), silver boots (0x4a), groundal boots (0x4c), the silver and gold
# rings (0x53, 0x56), the globe amulet (0x58), the luster wing (0x5b),
# ichrius' helm (0x29) and boots (0x4f). `worn` is 0x801b25d4..0x801b25da.
# @orig game:0x8002abb4 player_take_hit+0x9c  status:verified -- through take_hit
static func hit_durations(worn: Array) -> Array:
	var para := 0xC8
	var poi := 0x384
	var dk := 0xA8C
	var cu := 0x546
	var sl := 0x1C2
	var head := int(worn[0])
	var arms := int(worn[3])
	var feet := int(worn[4])
	var items := [int(worn[5]), int(worn[6])]
	if arms == 0x41:
		para = 0x96
	if feet == 0x4A:
		poi = 0x2A3
	if feet == 0x4C:
		para >>= 1
		dk = 0x546
		cu = 0x2A3
		sl = 0xE1
	if 0x53 in items:
		poi >>= 2
	if 0x56 in items:
		para >>= 2
	if 0x58 in items:
		dk >>= 1
		cu >>= 1
		sl >>= 1
	if 0x5B in items:
		dk >>= 2
		cu >>= 2
		sl >>= 2
	if head == 0x29:
		dk >>= 2
		cu >>= 2
		sl >>= 2
	if feet == 0x4F:
		para >>= 2
		poi >>= 2
	return [para, poi, dk, cu, sl]


# The attacks less what is worn turns away: the fire mail (0x2d) the fire;
# slash, blow and stab one time in four for the dragon head (0x27), groundal
# mail (0x30) and ichrius' armor (0x31), always for the five promeus pieces;
# the five magic one in four for the groundal and ichrius' shields (0x3a,
# 0x3c), one in two for the ebony bracelet (0x55). rand is drawn only for a
# piece worn.
# @orig game:0x8002ad08 player_take_hit+0x1f0  status:verified -- through take_hit
static func hit_shield(worn: Array, attacks: Array, rnd: Callable) -> Array:
	var a: Array = []
	for i in 8:
		a.append(int(attacks[i]) if i < attacks.size() else 0)
	var head := int(worn[0])
	var body := int(worn[1])
	var shld := int(worn[2])
	var items := [int(worn[5]), int(worn[6])]
	if body == 0x2D:
		a[4] = 0
	if head == 0x27 and int(rnd.call()) < 0x2000:
		a[0] = 0; a[1] = 0; a[2] = 0
	if head == 0x28 and body == 0x2F and shld == 0x3B and int(worn[3]) == 0x45 \
			and int(worn[4]) == 0x4E:
		a[0] = 0; a[1] = 0; a[2] = 0
	if body == 0x30 and int(rnd.call()) < 0x2000:
		a[0] = 0; a[1] = 0; a[2] = 0
	if body == 0x31 and int(rnd.call()) < 0x2000:
		a[0] = 0; a[1] = 0; a[2] = 0
	if shld == 0x3A and int(rnd.call()) < 0x2000:
		for i in range(3, 8): a[i] = 0
	if shld == 0x3C and int(rnd.call()) < 0x2000:
		for i in range(3, 8): a[i] = 0
	if 0x55 in items and int(rnd.call()) < 0x4000:
		for i in range(3, 8): a[i] = 0
	return a


# @port helper -- a hit: the player's fields into take_hit and back, then apply_damage (from `at`, or from no point); F3's test leaves it the flash alone
func _hit(attacks: Array, effect: int, scale: int, pct: int, at: Vector3i, has_at := true) -> void:
	if KFGame.test:                  # F3's test, the port's: no damage, no status, no push
		_test_flash()
		return
	var st := {"worn": worn, "guard": guard, "shielded": shielded, "resist": resist,
		"mp": mp, "mp_max": int(character.get("mp_max", 30)), "poison": poison,
		"curse_lv": curse[0], "curse_t": curse[1], "dark_t": dark[1],
		"light_t": light[1], "paralysis": caps["paralysis"], "slow": caps["slow"],
		"defence": defence, "stat": stat, "k": damage_k, "recalc": _recalc_state()}
	var dmg := take_hit(st, attacks, effect, scale, pct, _rand, equip)
	if dmg < 0:
		return
	mp = int(st["mp"])
	poison = int(st["poison"])
	curse = [int(st["curse_lv"]), int(st["curse_t"])]
	dark[1] = int(st["dark_t"])
	light[1] = int(st["light_t"])
	caps["paralysis"] = int(st["paralysis"])
	caps["slow"] = int(st["slow"])
	if st.has("recalced"):
		_take_recalc(st["recalced"])
	_apply_damage(dmg, has_at, at, effect)


# @port helper -- KFRand.rand, the game's one sequence, 0..0x7fff
static func _rand() -> int:
	return KFRand.rand()


# @port helper -- two's complement of a 32-bit product, as mflo leaves it
static func _s32(v: int) -> int:
	v &= 0xFFFFFFFF
	return v - 0x100000000 if v & 0x80000000 else v


# The controller's own read of the pad: last frame's word is what the frame
# left in `buttons` -- masked by clear_movement_state or written by level 3's
# smith as it may be -- and this frame's PadRead, with what was pressed on a
# rendered frame since the last read, so no press is lost between two.
# @orig game:0x80031120 player_controller+0x154  status:verified 1280/1280 -- PadRead into buttons (0x801b265c): tools/playframe.py
# @orig game:0x80031e84 player_controller+0xeb8  status:verified 1280/1280 -- tools/playframe.py, through every edge asked: buttons into buttons_prev (0x801b265e) at the frame's end, here at the next one's start: nothing reads it between
func _pad_frame() -> void:
	if KFPad.binding.is_empty():
		KFPad.apply()
	buttons_prev = buttons_now
	buttons_now = (KFPad.now | edge_latch) & 0xFFFF
	edge_latch = 0


# @port helper -- the test made inline by every reader of a slot: this frame's word & the slot
func _held_slot(slot: int) -> bool:
	return (buttons_now & int(KFPad.binding[slot])) != 0


# @port helper -- the same, newly down: and not in last frame's word
func _hit_slot(slot: int) -> bool:
	return _held_slot(slot) and (buttons_prev & int(KFPad.binding[slot])) == 0


# Before the switch, whatever the state: the speed and turn caps
# (0x80031180), which the paralysis halves with the two speeds -- flashing
# orange every fourth frame (0x80031364) -- and Seath's sword's guard halves
# again (0x800313b4).
# @orig game:0x80031364 player_controller+0x398  status:verified -- the paralysis's orange flash, every fourth frame, into status_tick's records: what the frame draws flat, packet for packet (tools/worldframe.py --only fight, 7753 of 7753 frames), and caught there when left out
func _caps() -> void:
	var held := _held_slot(KFPad.FORWARD) or _held_slot(KFPad.BACK)
	var c := frame_caps(caps, held)
	speed_cap = int(c[0])
	turn_cap = int(c[1])
	if int(c[2]):                     # the paralysis halves the speeds
		fwd_speed = coll._s16(fwd_speed) >> 1
		stf_speed = coll._s16(stf_speed) >> 1
		# and every fourth frame flashes orange (0x800313ac), into this
		# frame's records after sub_80030e14's
		if (int(caps["paralysis"]) & 3) == 3:
			_tint(KFGame.tints, 1, [0x3C, 0x1E, 0], 0xC00, true)
			_tints(KFGame.tints)
	# 0x800313b4: Seath's sword's guard (0x801b25b4) halves both caps
	if guard != 0:
		speed_cap >>= 1
		turn_cap >>= 1


# The switch on the state (0x8003141c, 19 arms): 0 and 4 walk; 3 is thrown
# (player_move, and the state reset once it stops); 5 spins (below); 7, 8
# and 9 a scene's; 0x10 knocked back; 0x11 dying; 0x12 stunned. 1, 2, 6 and
# 0xa..0xf, and anything from 0x13, go straight to the end. Of them only 0,
# 0x10, 0x11, 0x12 and 7..9 are set by code the game reaches: 3 and 4 by
# routines nothing calls (0x800308b8, 0x800308f4), 5 by the end's spot test
# (sub_80030af8).
# @orig game:0x800313fc player_controller+0x430  status:verified -- the switch on the state: tools/routines.py state_arm_cases, 300 of 300 frames of the game's own arm for each of 0, 3, 4, 5, 0x10, 0x11 and 0x12, and scene_walk_cases for 7 and 9
# @orig game:0x80031b98 player_controller+0xbcc  status:verified -- state 0x10 after the walk: the push, the tilt spring, the end: tools/routines.py state_arm_cases, 300 of 300 frames of the game's own arm over strewn tilts, velocities, angles and speeds, what it calls but the spring and player_state_reset stood in for: every field after and the calls in order; the self-test through _frame
# @orig game:0x80031c14 player_controller+0xc48  status:verified -- state 0x12, the stun: the same check, 300 of 300
# @orig game:0x80031adc player_controller+0xb10  status:verified -- state 3: player_move, and player_state_reset when it stops: the same check, 300 of 300
# @orig game:0x80030424 player_turn+0x608  status:verified 1280/1280 -- tools/playframe.py, the swings its pads begin: a swing begins on the attack edge once the pause is over
func _frame(dir: Vector3, on := false) -> void:     # `on`: past the button's thing, which held the world
	match pstate:
		0x11:
			_dying()
		# 0x80031c14, state 0x12 -- a stun: the tilt spring and nothing else, no
		# turn, no walk, no height, until the view has settled.
		0x12:
			_tilt()
			if tilt == [0, 0, 0]:
				_knock_end()
			_use_and_menu()                 # .L45, which the stun's arm goes on to
		# states 7, 8, 9 -- a scene's (KFScenes): the walk to its place, the
		# movie, the walk back; no turn, no walk of the player's own
		7, 8, 9:
			_scene_frame()
		3:
			if _push():
				_knock_end()
			_use_and_menu()
		5:
			_spin(on)
			if thing_due:
				return
			_use_and_menu()
		0, 4, 0x10:
			if not _player_turn(on):
				return
			# The controller's own order, off its call list: player_turn (the
			# button edges), player_look (the turn and the pitch), player_walk
			# (the speeds), then player_vertical or player_move. So the facing
			# for this frame's step is this frame's turn, not last frame's.
			_turn()
			var mag := _walk()
			# 0x80031b98, state 0x10 -- knocked back: after the walk, the push
			# with its Y held at 1, the tilt spring, and the end once all three
			# tilts are 0 (0x80031bd0 reads the first two as one word).
			if pstate == 0x10:
				push[1] = 1
				_push()
				_tilt()
				if tilt == [0, 0, 0]:
					_knock_end()
			_vertical(mag)
			_use_and_menu()                 # .L45, after player_vertical (0x80031c04)


# player_walk's speeds and steps: each speed ramped to the cap (_ramp), and
# the two steps of player_step_distances along the facing + 0x400 and the
# facing. The size of the step, for the bob. SHIFT's run to 400 is the
# port's own, and only with F4 on (IMPROVEMENTS.md 3): the game's run is USE
# held, to 336.
# @port helper -- player_walk's speeds and player_step_distances' steps, taken
func _walk() -> int:
	var run := KFGame.enhanced and Input.is_key_pressed(KEY_SHIFT)
	var cap := SPEED_MAX_RUN if run else speed_cap
	# 0x8002f9bc reads the forward slot at 0x80081868 and the back one at
	# 0x8008186a; the strafe pair is 0x8008187c, which accelerates the speed,
	# and 0x80081878, which decelerates it -- so 0x7c is the positive
	# direction and with the default scheme that makes R1 strafe right.
	fwd_speed = _ramp(fwd_speed, _held_slot(KFPad.FORWARD),
		_held_slot(KFPad.BACK), cap)
	stf_speed = _ramp(stf_speed, _held_slot(KFPad.ALT_C),
		_held_slot(KFPad.ALT_A), cap, 2)
	var st := step_distances(coll, fwd_speed, stf_speed)
	speed_mag = int(st[2])
	# player_walk steps twice, forward along facing + 0x400 and the strafe along
	# the facing, each through player_horizontal; then the height. Both calls
	# are made even for a step of nothing (0x8002fda0, 0x8002fdb4): that still
	# takes a steep ramp's push, so standing on one slides you down it.
	_horizontal((facing + 0x400) & 0xFFF, int(st[0]))
	_horizontal(facing & 0xFFF, int(st[1]))
	return speed_mag


# player_step_distances (0x8002fc94, player_walk's tail): the distances are
# not the speeds. Each is speed^2 / isqrt(the sum of their squares) -- the
# root taken as a halfword, the speed's sign kept, the step a halfword --
# which normalises a diagonal and, because the root is a unit short, makes a
# straight walk one unit longer; and player_speed_mag, the root of the two
# steps' squares as a halfword, written before either step is taken.
# [forward step, strafe step, the magnitude].
# @orig game:0x8002fc94 player_step_distances  status:verified 600/600 -- tools/routines.py step_cases: the game's own over strewn speeds and facings, player_horizontal stood in and its two calls logged, player_speed_mag read after; the self-test this to it
static func step_distances(c: KFCollision, fwd: int, stf: int) -> Array:
	var ss := (stf * stf) & 0xFFFFFFFF
	var ff := (fwd * fwd) & 0xFFFFFFFF
	var h := c._s16(c.isqrt((ss + ff) & 0xFFFFFFFF))
	var sd := 0
	var fd := 0
	if h != 0:
		sd = KFTicks.s32(ss) / h
		if stf < 0:
			sd = -sd
		fd = KFTicks.s32(ff) / h
		if fwd < 0:
			fd = -fd
	sd = c._s16(sd)
	fd = c._s16(fd)
	var mag := c.isqrt((sd * sd + fd * fd) & 0xFFFFFFFF) & 0xFFFF
	return [fd, sd, mag]


# @port helper -- player_vertical whole: the height (_move), its bob, and plane_depth_check last (0x8002f2f4) on the planes the query left
func _vertical(mag: int) -> void:
	_move(0, 0)
	_bob(mag)
	_planes_now()
	_plane_depth()


# State 5, the player spun round where a creature that crushes stands
# (0x80031afc): player_turn, player_look and player_walk as when walking,
# the bob 0 before player_vertical, and after it the bob less 0x100 plus
# cos(the spin) >> 4 and the roll (0x801b2624) sin(the spin) >> 6; the spin,
# player_velocity's first halfword, 0x80 on a frame, and once round -- 32
# frames -- the roll 0 and player_state_reset.
# @orig game:0x80031afc player_controller+0xb30  status:verified -- state 5, the spin: tools/routines.py state_arm_cases, 300 of 300 frames of the game's own arm over strewn tilts, velocities, angles and speeds, what it calls but the spring and player_state_reset stood in for: every field after and the calls in order; the self-test through _frame
func _spin(on := false) -> void:
	if not _player_turn(on):
		return
	_turn()
	var mag := _walk()
	bob = 0
	_vertical(mag)
	var v := coll._s16(int(push[0]))
	bob = coll._s16(bob - 0x100 + (coll.game_cos(v) >> 4))
	scene_tilt[2] = coll._s16(coll.game_sin(v) >> 6)
	push[0] = coll._s16((int(push[0]) + 0x80) & 0xFFF)
	if int(push[0]) == 0:
		scene_tilt[2] = 0
		_knock_end()


# The end's stretch after the timers (0x8003202c): the view's three angles,
# the player's mark back in the grid -- which the port does not keep, its
# marks being worked out from where things stand -- and actor_spot_taken at
# the player's place (radius 1, height 0x6a4, actor_skip_mask 0): a
# creature there whose +0x28 has 8 spins the player from state 0
# (sub_80030af8: state 5, the spin 0).
# @orig game:0x80032028 player_controller+0x105c  status:verified -- the view's sums (_view, view_angles) and the spot test: the player set down among the creatures that spin, 8012 of 8012 frames (tools/worldframe.py --only spin), the test left out caught there; grid_mark not called, the port's marks being worked out from where things stand
func _end_view() -> void:
	seen = [coll._s16(pitch + int(tilt[0]) + int(scene_tilt[0]) + dip),
		coll._s16(facing + int(tilt[1]) + int(scene_tilt[1])),
		coll._s16(roll + int(tilt[2]) + int(scene_tilt[2]))]
	_view()
	var an := get_node_or_null("../Actors")
	if an == null or not an.has_method("spot_taken"):
		return
	var k: int = an.spot_taken(gx, gy, gz, 1, 0x6A4)
	if k != -1 and int(an.actors[k].get("eflags", 0)) & 8:
		_spin_start()


# The spin begun, from state 0 alone: state 5, the angle 0.
# @orig game:0x80030af8 sub_80030af8  status:verified -- tools/against.py, 420 of 420 cases of the game's own over the player strewn; the self-test
func _spin_start() -> void:
	if pstate != 0:
		return
	pstate = 5
	push[0] = 0


# A scene's frame of the player's (states 7, 8, 9), the record at seq_data +
# 52 * scene_arg (loot.gd's scene_record). 7: 33 frames from the view as the
# walk began to the record's place (+0xc, +0x10, +0x14 unless -1, by
# fixed_madd at t = count * 128 + 1) -- the view's own pitch and roll eased to
# 0 while a scene's offsets take +4 and +8, the facing eased to +6 -- then
# state 8 with the angles set outright, cutscene_pending 1 and, with +0xa,
# fade_frames(+0x22, 0, 0x1000, 0x100). 8: cutscene_step (the movie, and the
# machine putting state 9), then by +0x22 the fade back -- 0x82 from black,
# 1 from white -- or one frame of fade_frames(1, 0, 0, 0). 9: the same 33
# frames back to +0x24..+0x2c and +0x1c..+0x20 at t = count * 128, then
# player_state_reset, the angles set and cutscene_pending 1. The chip's main
# volume goes with the walk, 4 a frame: down to 0 on the way there, where the
# music is paused on the last frame, and up again on the way back, where it
# plays on from the first. Until 2026-12-25 the port left both out, and the
# music played on under every scene.
# @orig game:0x80031444 player_controller+0x478  status:verified -- state 8: cutscene_step and the fade back: tools/worldframe.py --only scene, 20 160 of 20 160 frames of the game's own loop over the nine levels with one, 31 movies (stood in for) and three of them an inn's night (framecheck.gd); MoveImage is Godot's
func _scene_frame() -> void:
	var lt := get_node_or_null("../Loot")
	var rec: PackedByteArray = lt.scene_record(scene_arg) if lt and lt.has_method("scene_record") \
		else PackedByteArray()
	if rec.size() < 0x30:
		_knock_end()
		return
	if pstate == 8:
		var turn := coll._s16(rec.decode_u16(0x22))
		var runs: Array = [[1, 0, 0, 0]]
		match turn:
			0x82:
				runs = [[0x82, 0x1000, 0x1000, 0], [0x82, 0x1000, 0, -0x100]]
			1:
				runs = [[1, 0x1000, 0x1000, 0], [1, 0x1000, 0, -0x100]]
		lt.scene_step(runs, turn == 0x82)
		return
	var au := KFAudio.get_audio()
	var st := {"walk": walk, "pos": [gx, gy, gz], "saved": [int(push[1]), int(push[2]), saved_roll], "angles": [pitch, facing, roll],
		"tilt": scene_tilt, "on": int(KFGame.sound[1]), "playing": au.music_playing, "seq": au.music_seq}
	var calls := scene_walk(st, rec, pstate == 9)
	walk = int(st["walk"])
	gx = int(st["pos"][0])
	gy = int(st["pos"][1])
	gz = int(st["pos"][2])
	var over := false
	for c in calls:
		match str(c[0]):
			"volume":
				au.main_volume(int(c[1]))
			"cue_sound":
				au.lib.seq_pause(int(c[1]))
			"replay":
				au.lib.seq_replay(int(c[1]))
			"player_in_scene":
				pstate = 8                 # sub_800307f4
				over = true
			"player_state_reset":
				_knock_end()
				over = true
			"fade_frames":
				var cr := get_node_or_null("../Crossing")
				if cr:
					cr.scene_fade([c.slice(1)])
	scene_tilt = st["tilt"]
	pitch = int(st["angles"][0]) & 0xFFF
	facing = int(st["angles"][1]) & 0xFFF
	roll = int(st["angles"][2]) & 0xFFF
	rotation.y = float(facing) * TAU / 4096.0
	_to_godot()
	if over:
		lt.scene_pending()


# A frame of state 7's walk to the scene's place, or of state 9's walk back
# (`back`), over `st`: the count of frames, the place, the angles the view
# had, the player's three and the scene's three, and the music's byte, word
# and number. The calls it makes, in order: SsSetMVol ("volume"), cue_sound,
# SsSeqReplay ("replay"), player_in_scene, player_state_reset and
# fade_frames. cutscene_pending is 1 with either's last frame.
# @orig game:0x800315f4 player_controller+0x628  status:verified -- state 7 whole: tools/routines.py scene_walk_cases, 400 of 400 frames of the game's own over strewn records, places, angles and counts, the library, player_in_scene and fade_frames stood in for: the place, the angles, the count, the calls in order; the self-test this to it
# @orig game:0x80031874 player_controller+0x8a8  status:verified -- state 9 whole, the same check's other 400 of 400, player_state_reset the game's own
static func scene_walk(st: Dictionary, rec: PackedByteArray, back: bool) -> Array:
	var h := func(o: int) -> int: return KFWeapon.s16(rec.decode_u16(o))
	var calls := []
	var count := int(st["walk"]) & 0xFF
	var t := count << 7
	if not back:
		t += 1
	var p0 := 0x24 if back else 0xC
	var a0 := 0x1C if back else 4
	var pos: Array = (st["pos"] as Array).duplicate()
	if rec.decode_s32(p0) != -1:
		pos[0] = KFCreatureAI.lerp_fixed(int(pos[0]), rec.decode_s32(p0), t)
		pos[2] = KFCreatureAI.lerp_fixed(int(pos[2]), rec.decode_s32(p0 + 8), t)
	if rec.decode_s32(p0 + 4) != -1:
		pos[1] = KFCreatureAI.lerp_fixed(int(pos[1]), rec.decode_s32(p0 + 4), t)
	st["pos"] = pos
	var ang: Array = (st["angles"] as Array).duplicate()
	var tlt: Array = (st["tilt"] as Array).duplicate()
	var to := [int(h.call(a0)), int(h.call(a0 + 2)), int(h.call(a0 + 4))]
	if to[0] != -1:
		tlt[0] = KFCreatureAI.angle_lerp(0, to[0], t)
		ang[0] = KFCreatureAI.angle_lerp(int(st["saved"][0]), 0, t)
	if to[1] != -1:
		tlt[1] = 0
		ang[1] = KFCreatureAI.angle_lerp(int(st["saved"][1]), to[1], t)
	if to[2] != -1:
		tlt[2] = KFCreatureAI.angle_lerp(0, to[2], t)
		ang[2] = KFCreatureAI.angle_lerp(int(st["saved"][2]), 0, t)
	var music: bool = int(st["on"]) != 0 and int(st["playing"]) == 1
	if back and count == 0 and music:
		calls.append(["replay", int(st["seq"])])
	var v := mini(count << 2, 0x7F) if back else maxi(0x7F - (count << 2), 0)
	calls.append(["volume", v, v])
	st["walk"] = (count + 1) & 0xFF
	if count >= 0x20:
		if back:
			calls.append(["player_state_reset"])
			tlt = [0, 0, 0]
		else:
			if music:
				calls.append(["cue_sound", int(st["seq"])])
			calls.append(["player_in_scene"])
		for i in 3:
			if to[i] != -1:
				ang[i] = to[i]
				tlt[i] = 0
		if not back and int(h.call(0xA)) != 0:
			calls.append(["fade_frames", int(h.call(0x22)), 0, 0x1000, 0x100])
	st["angles"] = ang
	st["tilt"] = tlt
	return calls


# player_controller's caps for the frame, before player_turn runs (0x80031180
# on): the speed 200 and the turn 0x20 walking or 0x28 standing; then
# 0x801b24f6 -- under turn_slow_timer down by 0x64 to -0xce4 (up again once
# the timer is under 0x40) with the turn halved and the timer counted down,
# else up by 0x320 to 0xaf0 while 0x801b24f5 is 0 and down to 0 while not --
# grows the speed by mod / 0x1000 and the turn by mod / 0x2000 of themselves;
# and the paralysis (0x801b2568) makes both 0, counts down and halves the two
# speeds. [speed cap, turn cap, paralysed].
# @orig game:0x800311b4 player_controller+0x1e8  status:verified -- the run: tools/replay.py, 150129 of 150129 frames of bp16's speed caps, and the self-test this to it; the slowing and the paralysis transcribed (the paralysis's flash and the guard's halving, 0x800313b4, are _frame's)
static func frame_caps(c: Dictionary, walking: bool) -> Array:
	var speed := 0xC8
	var turn := TURN_MAX_MOVING if walking else TURN_MAX_STILL
	var mod := int(c["mod"])
	if int(c["slow"]) != 0:
		if int(c["slow"]) < 0x40:
			mod = KFWeapon.s16(mod + 0x64)
			if mod > 0:
				mod = 0
		else:
			mod = KFWeapon.s16(mod - 0x64)
			if mod < -0xCE4:
				mod = -0xCE4
		turn >>= 1
		c["slow"] = int(c["slow"]) - 1
	elif int(c["run"]) == 0:
		mod = KFWeapon.s16(mod + 0x320)
		if mod > 0xAF0:
			mod = 0xAF0
	else:
		mod = KFWeapon.s16(mod - 0x320)
		if mod < 0:
			mod = 0
	c["mod"] = mod
	speed += (mod * speed) >> 12
	turn += (mod * turn) >> 13
	var para := int(c["paralysis"]) != 0
	if para:
		speed = 0
		turn = 0
		c["paralysis"] = int(c["paralysis"]) - 1
	return [speed, turn, 1 if para else 0]


# player_turn on 0x801b24f5: USE held this frame and the last counts it down to
# 0 -- and with the groundal boots (0x4c) on the feet (0x801b25d8) USE held
# does nothing at all -- else it is 1 again (0x800302a8).
# @orig game:0x8003005c player_turn+0x240  status:verified -- through frame_caps, the same 150129 frames
static func run_flag(c: Dictionary, held: bool) -> void:
	if held:
		if int(c["run"]) != 0:
			c["run"] = int(c["run"]) - 1
	else:
		c["run"] = 1


# player_turn's USE stretch (0x80030010), tools/magic.py's: held this frame
# and the last, and the feet not the groundal boots (0x4c), the run's flag
# counts down (run_flag), 500 goes from each meter -- an empty one pauses 60
# frames, 1 and 0 with the fu-jin or ichrius' boots (0x4d, 0x4f) -- and 0x80
# from damage_scale down to 0x400, and player_turn returns there: no swing
# starts. Otherwise the magic meter's pause runs down or it refills by
# meter_gain(the five working skills' mean, the cast record's +1 -- a quarter
# less with helm 0x25, twice with armour 0x30), to 5000; damage_scale climbs
# by 0x80 to 0x1000; the run's flag is 1; 0x801b25aa counts down, or
# 0x801b258c is 0x8009c3cc. `st` holds tools/magic.py's fields; true when the
# rest of player_turn runs.
# @orig game:0x80030010 player_turn+0x1f4  status:verified -- tools/magic.py, 1260 of 1260 frames as the game's own over 21 snapshots; tools/weapon.py use_held, 817 of 817 of bp25; the self-test this to it
static func use_tick(st: Dictionary, records: Dictionary) -> bool:
	var feet := int(st["worn"][4])
	var held: bool = (int(st["buttons"]) & int(st["use"])) != 0 \
		and (int(st["buttons_prev"]) & int(st["use"])) != 0
	if held and feet != 0x4C:
		run_flag(st, true)
		st["swing_pause"] = 1
		st["weapon_meter"] = (int(st["weapon_meter"]) - 500) & 0xFFFF
		if KFWeapon.s16(int(st["weapon_meter"])) <= 0:
			st["weapon_meter"] = 0
			st["swing_pause"] = 1 if feet == 0x4D or feet == 0x4F else 0x3C
		st["magic_pause"] = 1
		st["meter"] = (int(st["meter"]) - 500) & 0xFFFF
		if KFWeapon.s16(int(st["meter"])) <= 0:
			st["meter"] = 0
			st["magic_pause"] = 0 if feet == 0x4D or feet == 0x4F else 0x3C
		st["damage_scale"] = (int(st["damage_scale"]) - 0x80) & 0xFFFF
		if KFWeapon.s16(int(st["damage_scale"])) < 0x400:
			st["damage_scale"] = 0x400
		return false
	var total := 0
	for v in st["working"]:
		total += int(v)
	var avg := total / 5
	if int(st["magic_pause"]) != 0:
		st["magic_pause"] = int(st["magic_pause"]) - 1
	else:
		var rate := 0
		if int(st["casting"]) >= 0 and records.has(int(st["casting"])):
			rate = int((records[int(st["casting"])] as PackedByteArray)[1])
			if int(st["worn"][0]) == 0x25:
				rate -= rate >> 2
			if int(st["worn"][1]) == 0x30:
				rate <<= 1
		st["meter"] = (int(st["meter"]) + KFWeapon.gain(avg, rate)) & 0xFFFF
	if int(st["meter"]) >= 0x1389:
		st["meter"] = 0x1388
	st["damage_scale"] = (int(st["damage_scale"]) + 0x80) & 0xFFFF
	if KFWeapon.s16(int(st["damage_scale"])) > 0x1000:
		st["damage_scale"] = 0x1000
	run_flag(st, false)
	if int(st["b25aa"]) != 0:
		st["b25aa"] = int(st["b25aa"]) - 1
	else:
		st["b258c"] = 0x8009C3CC
	return true


# @port helper -- use_tick on the player's fields; true when player_turn goes on
func _use() -> bool:
	var st := {"buttons": buttons_now, "buttons_prev": buttons_prev,
		"use": int(KFPad.binding[KFPad.USE]), "worn": worn, "run": caps["run"], "swing_pause": int(wstate["pause"]),
		"weapon_meter": int(wstate["meter"]), "magic_pause": magic_pause,
		"meter": magic_meter, "damage_scale": damage_k, "working": working,
		"casting": casting, "b25aa": 0, "b258c": 0}
	var rest := use_tick(st, _spell_records())
	caps["run"] = int(st["run"])
	wstate["pause"] = int(st["swing_pause"])
	wstate["meter"] = int(st["weapon_meter"])
	weapon_meter = int(st["weapon_meter"])
	magic_pause = int(st["magic_pause"])
	magic_meter = int(st["meter"])
	damage_k = int(st["damage_scale"])
	return rest


# held_item_tick (0x8002d2a0), last in the controller (0x80032150): a bow's
# draw (0x1b, 0x1c), or the swing, or between swings the meter's refill; the
# blow is actors.gd's to land. The swing's sound (sound_play_2d(the
# record's +0, 0x50), 0x8002d938) and the bow's (0x60 at 0x6e, 0x8002d4a4)
# are played here off the events KFWeapon hands back.
# @orig game:0x8002d2a0 held_item_tick  status:verified -- which of its three paths runs, the bow, the swing or the refill, each held to the game's own in its stretch (weapon.gd, actors.gd strike), and the two sounds: the world's fights with a weapon and with a bow, 7753 of 7753 and 8029 of 8029 frames (tools/worldframe.py --only fight, bow), either sound left out caught there
func _weapon() -> void:
	# held_item_tick's .L47: with no weapon (0xff), nothing at all; and
	# following the emulator the swing and the meter are the game's
	if weapon_id >= KFWeapon.records.size() or KFGame.follow:
		return
	var rec: PackedByteArray = KFWeapon.records[weapon_id]
	if KFWeapon.BOWS.has(weapon_id):
		_bow(rec)
		weapon_meter = int(wstate["meter"])
		return
	if int(wstate["clock"]) == -1:
		KFWeapon.refill(wstate, rec, stat, _held_slot(KFPad.ATTACK), int(worn[3]))
	else:
		var may := KFWeapon.may_cast(weapon_id, rec, 0, character.get("spells", []), stat, working)
		var charged := int(wstate.get("phase", 0)) == 0
		var ev := KFWeapon.swing(wstate, rec, _held_slot(KFPad.ACTION), may, weapon_id, magic_meter)
		if charged:                    # the charged window's spell, 0x8002d8cc, ahead of the swing's sound
			_weapon_casts(ev["shot"])
		if bool(ev["sound"]):          # 0x8002d938: the swing's own sound, the record's +0, at 0x50
			KFAudio.get_audio().play_2d(int(rec[0]), 0x50)
		if wstate.has("guard"):       # the blow's frame sets or clears 0x801b25b4
			guard = int(wstate["guard"])
			wstate.erase("guard")
		if bool(ev["fire"]):
			# 0x8002d9bc: the flame rod's fire ball, aimed as spell 0 is from
			# (-200, 200, 400), paid for by nothing
			cast_off = [-0xC8, 0xC8, 0x190]
			var heard: KFCollision = KFAudio.get_audio().coll
			heard.ratio = KFCollision.KEEP
			_attack(0, shots, -0x58)
			heard.arctan_leaves(-0x18)      # on the stack, the bearing its sound came from
		if not charged:                # the combination's, 0x8002dacc, with the blow
			_weapon_casts(ev["shot"])
		if int(ev["hit"]) >= 0:
			_blow(rec, int(ev["hit"]), bool(ev["push"]))
	weapon_meter = int(wstate["meter"])


# @port helper -- spell_begin of what KFWeapon.swing answers, [spell, commit, n], or nothing of []
func _weapon_casts(shot: Array) -> void:
	if not shot.is_empty():
		spell_begin(int(shot[0]), bool(shot[1]), int(shot[2]))


# A bow's frame over the player's own: the arrows counted in inventory_a
# alone (0x800c85e8, not take_item's fallback to the second array), the HP
# the second bow costs and the throw when the last of it goes, and the arrow
# on the effects node, put on the hand's model as held.gd draws it -- the
# swing's phase and clock, and the sound 0x60 as the draw first fills.
# @port helper -- hands KFWeapon.bow the player, the effects node and the hand's model; F3's test keeps the HP
func _bow(rec: PackedByteArray) -> void:
	var fx = get_node_or_null("../Effects")
	if fx == null:
		return
	var item: int = KFWeapon.BOWS[weapon_id][1]
	var p := {"pos": [gx, gy, gz, 0], "view": seen, "bob": bob, "crouch": crouch,
		"hp": hp, "arrows": {item: int(inventory.a[item])}, "rand": func() -> int: return rand()}
	var key := KFWeapon.MODEL_KEY + weapon_id
	var verts := func(ph: int, c: int) -> Array:
		return KFAnim.vertices(key, ph, c) if KFAnim.models.has(key) else []
	var ev := KFWeapon.bow(wstate, rec, weapon_id, _held_slot(KFPad.ATTACK), p, fx, verts)
	if "sound" in ev:                 # 0x8002d4a4: the draw's first full frame
		KFAudio.get_audio().play_2d(0x60, 0x6E)
	var a := inventory.a
	a[item] = int(p["arrows"][item])
	inventory.a = a
	if not KFGame.test:              # F3's test, the port's: the second bow costs nothing
		hp = int(p["hp"])
	if ev.has("thrown") and not KFGame.test:
		_throw(null)


# The halfword at 0x801b2608: the pitch and its tilts summed and not cut to
# twelve bits, so a look a little up from level is 0xffd without the nod
# (the pitch keeps its twelve) and 0xffba in one.
# @port helper -- view_angles' first as it stands, which the compass's RotMatrix tells from its twelve bits
func view_word() -> int:
	if eye_kept:
		return int(posed[3][0])
	return view_pitch if view_pitch >= 0 else view_pitch_now()


# The view's angles as 0x801b2608 holds them for what reads it: the pitch the
# view draws at, the yaw with the knock-back's tilt, and its roll.
# @port helper -- [pitch, yaw, roll], as _view draws them
func view_angles() -> Array:
	if eye_kept:
		return (posed[3] as Array).map(func(v): return _signed(int(v) & 0xFFF))
	return [_signed(view_word()), _signed((facing + int(tilt[1]) + int(scene_tilt[1])) & 0xFFF),
		_signed((roll + int(tilt[2]) + int(scene_tilt[2])) & 0xFFF)]


# The blow: the probe's step off the pitch and facing, the offense ratings --
# the weapon's own eight, which is all player_recalc_stats adds for a fresh
# character -- against the creature, and what comes back: experience through
# award_exp, and a strong blow counted towards the stat (0x8002a074, one in
# a hundred).
# @port engine -- the strike actors.gd's, a strong one counted (strong_blow), the experience levelup.gd's
func _blow(rec: PackedByteArray, strength: int, push_back: bool) -> void:
	var an := get_node_or_null("../Actors")
	if an == null or not an.has_method("strike"):
		return
	var step := KFWeapon.probe(coll, pitch, facing, KFWeapon.u16(rec, 0x1A))
	# held_item_tick hands actor_take_hit the effective stat and the eight
	# offense ratings (0x8002db64)
	var words := KFCollision.low.duplicate()
	KFCollision.low[1] = KFCollision.KEEP
	var r: Dictionary = an.strike(Vector3i(gx, gy, gz), step,
		coll._s16(facing + int(tilt[1])), stat, offense, strength, push_back)
	var pushed: bool = KFCollision.low[1] != KFCollision.KEEP      # actor_take_hit's own, which comes after the experience
	if not pushed:
		KFCollision.low[1] = words[1]
		KFCollision.low[2] = words[2]
	if r.is_empty():
		return
	_strong(r)
	var was := int(character.get("level", 0))
	_award(r)
	if int(character.get("level", 0)) != was and not pushed:      # on the stack, skill_unlock's last: the first skill's place, and 0
		KFCollision.low[1] = 0x801B2518
		KFCollision.low[2] = 0


# actor_take_hit's call of strong_blow (0x8004c9f4) for a hit that asks for it:
# a weapon's, and an effect's that carries a blow's flags -- a bow's arrow,
# which the port left out until 2026-12-25.
# @port helper -- strong_blow over the player's fields, its banner and the stats
func _strong(r: Dictionary) -> void:
	if not bool(r.get("strong", false)):
		return
	var st := {"count": strong_hits, "stat": int(character["stat36"])}
	var calls := strong_blow(st)
	strong_hits = int(st["count"])
	character["stat36"] = int(st["stat"])
	for c in calls:
		if str(c[0]) == "announce":
			KFMessages.announce(int(c[1]))
		else:
			recalc_stats()


# strong_blow (0x8002a074): a strong blow counted; the hundredth is one more
# to stat 36, the count 0 again and the stats worked out -- and announced, by
# banner 1, unless the stat was at its 999. Until 2026-12-25 the port said
# nothing. The calls it makes, over `st`'s count and stat.
# @orig game:0x8002a074 strong_blow  status:verified -- tools/routines.py strong_blow_cases, 300 of 300 calls of the game's own over strewn counts and stats, announce and player_recalc_stats stood in for: both after and the calls in order; the self-test
static func strong_blow(st: Dictionary) -> Array:
	st["count"] = (int(st["count"]) + 1) & 0xFFFF
	if int(st["count"]) < 100:
		return []
	st["stat"] = (int(st["stat"]) + 1) & 0xFFFF
	st["count"] = 0
	if int(st["stat"]) < 1000:
		return [["announce", 1], ["recalc"]]
	st["stat"] = 999
	return [["recalc"]]


# What an effect's hit on a creature leaves the player (actor_take_hit's calls
# out): skill_practice with the spell's record when it was the player's spell
# and the creature had HP, an arrow's strong blow, the experience when it died.
# @port helper -- a spell's or an arrow's hit's practice, strong blow and experience, from effects.gd
func spell_struck(out: Dictionary, kind: int) -> void:
	if bool(out.get("practice", false)):
		var recs := _spell_records()
		if recs.has(kind):
			var st := _magic_state()
			var calls := []
			skill_practice(st, recs[kind], calls)
			_magic_put(st, calls)
	_strong(out)
	_award(out)


# award_exp (0x8002a310) through levelup.gd, as actor_take_hit calls it when
# a creature dies of the player's blow or spell ("award" in what the hit
# leaves, the experience 0 or not): the pack and the weapon in hand for the
# excellector's growth, its equip_weapon, the banners and the stats.
# @port helper -- the experience a creature's death gives, with the excellector, its banners and the stats
func _award(r: Dictionary) -> void:
	if bool(r.get("award", false)):
		var before := int(character["level"])
		character = KFLevels.award(character, int(r.get("exp", 0)), KFTalk.flags, inventory,
			weapon_id)
		hp_max = int(character["hp_max"])
		var to := int(character["equip"])
		if to >= 0:
			equip_weapon(to)                     # the excellector grown in hand
		for b in character.get("banners", []):
			KFMessages.announce(int(b))          # "grown", "level up", "new spell"
		for k in ["banners", "equip", "rolls"]:
			character.erase(k)
		if int(character["level"]) != before:    # 0x8002a59c, inside the levels' loop alone
			recalc_stats()
		KFInfo.note("player: %d experience, %d of %d, level %d" % [int(r.get("exp", 0)),
			int(character["exp"]), int(character["exp_next"]), int(character["level"])])
		if int(character["level"]) != before:
			KFInfo.note("player: level %d, HP max %d" % [int(character["level"]), hp_max])


# 0x8002ef80: a landing at 0x1e0 or faster hurts, t^3 / 118000 with t the
# velocity squared over 0x1000 -- the multiply by 0x8e2e0727 and the shift by
# 16 at 0x8002ef9c are a division by exactly 118000. 0x1e0 costs 1 HP, 0x300 25.
# @orig game:0x8002ef80 player_vertical+0x220  status:verified -- tools/routines.py fall_cases, 1084 of 1084 runs of the game's own stretch, every velocity from 0x1e0 to 0x3ff and a sweep to 0x7fff, the damage apply_damage is handed; the self-test
static func fall_damage(v: int) -> int:
	var t := (v * v) >> 12
	var c := t * t * t
	c = (c & 0xFFFFFFFF) - (0x100000000 if c & 0x80000000 else 0)
	var hi := (c * (0x8E2E0727 - 0x100000000)) >> 32
	return ((hi + c) >> 16) - (c >> 31)


# A creature's blow, from actors.gd: actor_blow (0x8004d254) found the player in
# reach and arc and hands player_take_hit (0x8002ab18) its own last four
# arguments -- slash, blow and stab (a record's +0x12, +0x14 and +0x16 for
# the most), the effect (+0x11) -- the five magic attacks 0, the scales 0x1000
# and 10, and its own point raised by lift << 5. `args` is actor_blow's eight
# (ai.gd blow_args).
# @orig game:0x8004d348 actor_blow+0xf4  status:verified -- the call, the three attacks and the effect it was handed and the rest 0: tools/routines.py actor_blow_cases, 400 of 400 of the game's own; the self-test
func take_blow(a: Dictionary, args: Array) -> void:
	var attacks := [int(args[4]), int(args[5]), int(args[6]), 0, 0, 0, 0, 0]
	var at := Vector3i(int(a["px"]), int(a["py"]) - (int(args[2]) << 5),
		int(a["pz"]))
	_hit(attacks, int(args[7]), KFDamage.ARG9, KFDamage.ARG10, at)


# A creature's own player_take_hit (actor_tick's 0x1c and 0x1e): its eleven
# arguments -- three attacks, the effect, five magic attacks, the two scales
# -- and the place it struck from (ai.gd _struck).
# @port helper -- actor_tick's player_take_hit calls, into _hit
func take_struck(h: Array) -> void:
	_hit([int(h[0]), int(h[1]), int(h[2]), int(h[4]), int(h[5]), int(h[6]), int(h[7]),
		int(h[8])], int(h[3]), int(h[9]), int(h[10]), Vector3i(int(h[11]), int(h[12]), int(h[13])))


# A creature fallen onto the player (actor_move_vertical, 0x8004e4d4 and
# 0x8004e68c): player_take_hit with the blow it hands -- its kind's +6 as
# the second attack, the rest 0, 0x1000 and 0xa -- from the creature's place.
# @port helper -- actor_move_vertical's player_take_hit, into _hit
func take_crush(a: Dictionary, args: Array) -> void:
	_hit([int(args[0]), int(args[1]), int(args[2]), int(args[4]), int(args[5]), int(args[6]),
		int(args[7]), int(args[8])], int(args[3]), int(args[9]), int(args[10]),
		Vector3i(int(a["px"]), int(a["py"]), int(a["pz"])))


# apply_damage (0x8002a6f4), tools/knock.py's: the HP; with an attacker, a push
# away from its point raised 0x352 -- the share of the HP the hit took, a
# quarter of (dmg << 12) / hp_max held to 0x3b6, at least 0x50 and at most
# 0x1c2 (x5 up to 0x258 for effect bit 0x40), its Y held to +-0xc8 -- and a
# shake of isqrt(share << 2) held to 0x10..0x2a, one of eight by the bearing
# against the view's yaw (0x801b260a, view_angles: the scene's yaw among it,
# which this left out), into player_knock; effect bit 0x80 makes it a stun,
# its roll's sign by a rand drawn before player_knock_hard looks at the state.
# The flash is the two knocks' to set, so in states 7, 8 and 9 a blow from a
# point leaves it as it was; a killing blow (after player_throw) and one with
# no point -- a fall -- set it here. `rnd` stands in for the BIOS's rand.
# @orig game:0x8002a6f4 apply_damage  status:verified -- the game's own over every snapshot, byte for byte with its sounds and draws (tools/against.py, 420 of 420 cases); tools/knock.py aftermath alike (1260 of 1260); 83 of 83 recorded knock-back frames. F3's test leaves the flash alone (the port's)
func _apply_damage(dmg: int, has_at: bool, at: Vector3i, effect: int, rnd := Callable()) -> void:
	if pstate == 0x11 or dmg == 0:
		return
	if KFGame.test:                  # F3's test, the port's: a fall too, the flash alone
		_test_flash()
		return
	var left := maxi(hp - dmg, 0)
	var share := mini(coll._idiv(dmg << 12, hp_max), 0x3B6)
	hp = left
	var s1 := share >> 2
	var pv := [0, 0, 0]
	var yaw := 0
	if has_at:
		var dx := gx - at.x
		var dz := gz - at.z
		yaw = coll.vec_angle(dx, dz)
		var pitch_to := (-coll.vec_angle(gy - (at.y + 0x352), coll.vec_length_2d(dx, dz))) & 0xFFF
		coll.arctan_leaves(-0x40)
		s1 = maxi(s1, 0x50)
		s1 = mini(s1 * 5, 0x258) if effect & 0x40 else mini(s1, 0x1C2)
		var d := coll.direction_from_angles(pitch_to, yaw)
		for i in 3:
			pv[i] = coll._s16((int(d[i]) * s1) >> 12)
		pv[1] = clampi(pv[1], -0xC8, 0xC8)
	var frames := maxi((0x514 - (share >> 1)) >> 2, 0x46)
	if left == 0 or not has_at:
		if left == 0:
			_throw(pv)              # 0x8002a8b0: thrown by the blow that killed
		flash = frames
		flash_colour = 0xDAC
		return
	var sh := clampi(coll.isqrt(share << 2), 0x10, 0x2A)
	if effect & 0x40:
		sh <<= 1
	if effect & 0x80:
		var r := int(rnd.call()) if rnd.is_valid() else _rand()
		_knock_hard(pv, [0, 0, -sh if r < 0x4001 else sh], frames)
		return
	var i := (((yaw - int(view_angles()[1])) + 0x100) >> 9) & 7
	var way: Array = SHAKES[i]
	_knock(pv, [int(way[0]) * sh, 0, int(way[1]) * sh], frames)


# player_knock(push, shake, frames): unless in state 7, 8 or 9, state 0x10,
# the push as the velocity, the shake as the tilt velocity, the flash, and
# the vertical state 0x40 with the push's Y as its velocity.
# @orig game:0x80030908 player_knock  status:verified -- the game's own over every snapshot, byte for byte (tools/against.py, 420 of 420 cases), and through apply_damage's
func _knock(pv: Array, shake: Array, frames: int) -> void:
	if pstate == 7 or pstate == 8 or pstate == 9:
		return
	pstate = 0x10
	push = pv
	tilt_vel = shake
	flash_colour = 0xDAC
	flash = frames
	vstate = 0x40
	vvel = int(pv[1])


# player_knock_hard(push, shake, frames): the same, the stun: state 0x12, and
# the vertical state left as it is.
# @orig game:0x800309c8 player_knock_hard  status:verified -- the game's own over every snapshot, byte for byte (tools/against.py, 420 of 420 cases), and through apply_damage's
func _knock_hard(pv: Array, shake: Array, frames: int) -> void:
	if pstate == 7 or pstate == 8 or pstate == 9:
		return
	pstate = 0x12
	push = pv
	tilt_vel = shake
	flash_colour = 0xDAC
	flash = frames


const SHAKES := [[-1, 0], [-1, 1], [0, 1], [1, 1], [1, 0], [1, -1], [0, -1],
	[-1, -1]]


# player_move (0x8002f320), only ever run while thrown: the push whole if the
# way is clear; else at the same height, the push 0x20 shorter after; else up a
# step of at most 0x100 if nothing but floor and wall (0x205) is in the way,
# 0x38 shorter; else not at all. A push shorter than what it loses stops.
# The push whole, falling at 0x12c or more with the floor the query found
# more than 0x5000 below: player_throw and 0x801b25ed 1, a fall to death
# (0x8002f3a4). Where the player moved, plane_depth_check (0x8002f59c).
# The answer: true where it stopped (1), false where it moved (0).
# @orig game:0x8002f320 player_move  status:verified -- tools/routines.py player_move_cases, 480 of 480 throws of the game's own on eight levels, objects, creatures, steps and the fall to death (0x8002f3a4) in the way, its own queries, plane_depth_check aside (verified alone); the self-test; and tools/knock.py: 83 of 83 frames of the recorded knock-backs
func _push() -> bool:
	var nx: int = gx + int(push[0])
	var ny: int = gy + int(push[1])
	var nz: int = gz + int(push[2])
	var q := _query31(nx, ny, nz)
	if coll.rect != KFCollision.KEEP:
		KFCollision.lob = coll.body
	if int(q["mask"]) == 0 and int(push[1]) >= 0x12C and int(q["floor"]) - gy > 0x5000:
		_throw(null)
		fell = 1
	if int(q["mask"]) != 0:
		ny = gy
		q = _query31(nx, ny, nz)
		if coll.rect != KFCollision.KEEP:
			KFCollision.lob = coll.body
		var cut := 0x20
		var mask: int = q["mask"]
		if mask == 0:
			push[1] = 1
		elif (mask & ~0x205) != 0 or int(q["floor"]) + 0x100 < gy:
			return true
		else:
			ny = int(q["floor"])
			cut = 0x38
		var ln := coll.vec_length_2d(int(push[0]), int(push[2]))
		if not cut < ln:
			push[0] = 0
			push[2] = 0
			return true
		push[0] = coll._idiv(int(push[0]) * (ln - cut), ln)
		push[2] = coll._idiv(int(push[2]) * (ln - cut), ln)
	gx = nx
	gy = ny
	gz = nz
	push[1] = coll._s16(int(push[1]) + 0x20)
	_planes_now()
	_plane_depth()
	return false


# The planes the collision's last query left, where plane_depth_check reads them.
# @port helper -- KFCollision.surfaces as the game's three words
func _planes_now() -> void:
	var s: Dictionary = coll.surfaces
	planes = [int(s.get(0x17, KFCollision.NO_SURFACE)), int(s.get(0x18, KFCollision.NO_SURFACE)),
		int(s.get(0x19, KFCollision.NO_SURFACE))]


# plane_depth_check (0x80028d54), from player_vertical, player_move and
# place_player_on_terrain once the player has moved: the eye -- the height,
# the bob and the landing's crouch -- against the three planes the last
# tile_collision left, each plane + 0x640 less the eye. The water's (0x18)
# more than 0x3e8 above the eye, or either of the others at or above it,
# throws the player (player_throw(0)): drowned, or past the floor of the
# world. What it leaves is depth_under_plane_18, _19 and camera_height.
# @orig game:0x80028d54 plane_depth_check  status:verified -- the game's own over every snapshot, the planes and the eye strewn about each bound (tools/against.py), byte for byte with player_throw's sound
func _plane_depth() -> void:
	var eye: int = bob + gy + crouch
	depth18 = _s32(int(planes[1]) + KFGame.EYE_HEIGHT - eye)
	if depth18 < -0x3E8:
		_throw(null)
	depth19 = _s32(int(planes[2]) + KFGame.EYE_HEIGHT - eye)
	if depth19 <= 0:
		_throw(null)
	eye_room = _s32(int(planes[0]) + KFGame.EYE_HEIGHT - eye)
	if eye_room <= 0:
		_throw(null)


# player_restore (0x8002b3a8), the crystal's revival: every timer and effect
# of the block at 0x801b255c..0x801b2578 -- the poison, the curse and the
# dark, the slow and the paralysis, the three bonuses, the shield, the
# light, objects_forced_present, the MP's hold -- and the fall to death
# (0x801b25ed) to 0, the HP and the MP to their most, then sub_80028e9c.
# @orig game:0x8002b3a8 player_restore  status:verified -- the game's own over every snapshot, the block strewn (tools/against.py), byte for byte; objects_forced_present is KFCard.kept's, the save's, which nothing else in the port keeps
func _restore() -> void:
	bonus = [0, 0, 0]
	mp_hold = 0
	KFCard.kept["forced"] = PackedByteArray([0, 0])
	light = [0, 0]
	shielded = 0
	caps["paralysis"] = 0
	caps["slow"] = 0
	dark = [0, 0]
	curse = [0, 0]
	poison = 0
	fell = 0
	hp = hp_max
	mp = int(character.get("mp_max", mp))
	_clear_motion()


# sub_80028e9c: the bob, the crouch, the fall and the player's state 0; the
# nod and the tilts, the view's and a scene's, 0; view_angles the pitch,
# facing and roll as they stand; damage_scale 0x1000; no action pending;
# the run's two bytes 0; the three planes' depths 0x2710. player_restore's
# last call, and save_loaded_fixup's first.
# @orig game:0x80028e9c sub_80028e9c  status:verified -- through player_restore's cases (tools/against.py); the nod's pair at 0x801b262a the port has no field for
func _clear_motion() -> void:
	bob = 0
	bob_phase = 0
	crouch = 0
	vstate = 0
	vvel = 0
	pstate = 0
	dip = 0
	scene_tilt = [0, 0, 0]
	tilt = [0, 0, 0]
	seen = [KFWeapon.s16(pitch), KFWeapon.s16(facing), KFWeapon.s16(roll)]
	damage_k = 0x1000
	pending = 0xFF
	caps["run"] = 0
	caps["mod"] = 0
	depth18 = 0x2710
	depth19 = 0x2710
	eye_room = 0x2710


# collide_target (0x80033d84): what collide_query last ran into, for the
# player's push-out and landing -- the creature when it ran into one (its
# place, radius and height: actors.gd solid's [x, y, z, radius, height]),
# else the object in slot k, off its record and its type row as the game
# reads them: its place (+0x14, +0x18, +0x1c), the radius by its byte +3 --
# the row's +4 scaled by +0x38 over 128 on bit 0x10, else the row's +0x10 on
# bit 4 (and the row's +0xe at 0x801e64b4), else the row's +4 -- and the
# height the row's +8, unscaled, which a scaled object draws and collides
# taller than. The player's own case, mask 0x80 (0x320 and 0x6a4), which the
# creatures' moves ask, is ai.gd's. [x, y, z, radius, height, the row's +0xe
# on bit 4 or -1]; [] when it ran into neither, where the game leaves what
# the last call wrote.
# @orig game:0x80033d84 collide_target  status:verified -- the object's case held to the game's own over every level's solid objects, 2115 of 2115 (tools/routines.py, the self-test); the creature's over actors.gd solid in player_move_cases' steps, and the player's ai.gd's
func collide_target(who: int, k: int) -> Array:
	if who != -1:
		var c: Array = creatures[who]
		return [int(c[0]), int(c[1]), int(c[2]), int(c[3]), int(c[4]), -1]
	if k == -1:
		return []
	if KFObjTable.bytes.size() != KFObjTable.SIZE or k >= KFObjTable.COUNT:
		# no table yet: the export's entry (movement.solids'), its top scaled
		for o in coll.objects:
			if int(o[0]) == k:
				return [int(o[5]), int(o[6]), int(o[7]), int(o[10]), int(o[8]), -1]
		return []
	var t := KFObjTable.u16(k, 6)
	var f := KFObjTable.u8(k, 3)
	var r := KFObjTable.type_u16(t, 4)
	var e := -1
	if f & 0x10:
		r = ((r * KFObjTable.u8(k, 0x38)) >> 7) & 0xFFFF
	elif f & 4:
		e = KFObjTable.type_u16(t, 0xE)
		r = KFObjTable.type_u16(t, 0x10)
	return [KFObjTable.s32(k, 0x14), KFObjTable.s32(k, 0x18), KFObjTable.s32(k, 0x1C), r,
		KFObjTable.type_u16(t, 8), e]


# collide_query with the player's 0x31: tiles, objects and the creatures.
# @orig game:0x80033f38 collide_query  status:verified -- the player's 0x31, the tiles, the objects and the creatures: in player_move_cases' heights (tools/routines.py, 480 of 480)
func _query31(x: int, y: int, z: int) -> Dictionary:
	var q := coll.query_all(x, y, z)
	if _creature_at(x, y, z) != -1:
		q["mask"] = int(q["mask"]) | CREATURE_BIT
	return q


# 0x8003047c: each tilt driven back to 0 by the spring at 0x80016168 -- within
# 4 of it and no faster than 8, snap; else 8 towards it and 4 of friction.
# @orig game:0x8003047c player_tilt_spring  status:verified -- tools/against.py, 420 of 420 cases of the game's own over tilts and velocities strewn, the snap's bound among them; the self-test; and a shake of 0x2a lasts 28 frames, both recorded knock-backs
func _tilt() -> void:
	for i in 3:
		tilt_vel[i] = coll._s16(_spring(coll._s16(int(tilt[i])), int(tilt_vel[i])))
	for i in 3:
		tilt[i] = coll._s16(int(tilt[i]) + int(tilt_vel[i]))


# @port helper -- spring_to as player_tilt_spring calls it: target 0, accel 8, friction 4
static func _spring(cur: int, vel: int) -> int:
	return KFCreatureAI.spring_to(0, cur, vel, 8, 4)


# player_throw (0x80030a6c): state 0x11, sound 6 at 0x6e, the push that
# killed as the velocity, the view's pitch tilt velocity 0 -- the pitch's
# alone, a halfword (this zeroed the yaw's too) -- the count from 0.
# @orig game:0x80030a6c player_throw  status:verified -- the game's own over every snapshot, byte for byte with its sound (tools/against.py, 420 of 420 cases), and through apply_damage's and hp_add's
func _throw(pv) -> void:
	if pstate == 0x11:
		return
	pstate = 0x11
	KFAudio.get_audio().play_2d(6, 0x6E)
	if pv != null:
		push = [int(pv[0]), int(pv[1]), int(pv[2])]
	tilt_vel[0] = 0
	death_frames = 0


# The controller's arm for state 0x11 (0x80031c54): no turn, no walk, no
# height -- the HP held at 0, the view's pitch springing to -0x400 (8, 4, and
# half again of the velocity each frame), the head bob sinking the eye by 0x1f4
# a frame to 0x5dc, the throw through player_move with its own gravity. From
# frame 0x20 the screen fades out over 0x20 frames (0x8003d624), and at 0x41:
# with item 107 the crystal revives -- a fixed spot on level 0, the item taken,
# HP and MP full (0x8002b3a8) -- else a new character (0x8002b468) and the
# story flags cleared, and level 0 entered anew either way (level_enter_anew).
# @orig game:0x80031c54 player_controller+0xc88  status:verified -- its frames to the 0x40th (tools/routines.py state_arm_cases, 300 of 300 frames of the game's own arm), and its two ways out, every effect let go before either (0x80031d3c): tools/worldframe.py --only away, the player dying on every level, the frame that ends on level 0 and those after it (framecheck.gd)
func _dying() -> void:
	hp = 0
	tilt_vel[0] = coll._s16(KFCreatureAI.spring_to(-0x400, coll._s16(int(tilt[0])), int(tilt_vel[0]), 8, 4))
	tilt[0] = coll._s16(int(tilt[0]) + ((3 * int(tilt_vel[0])) >> 1))
	# down by 0x1f4 a frame, and held at 0x5dc once it is there or past it --
	# which it is by its bob, as the port left it until 2026-12-25
	bob = coll._s16(bob + 0x1F4) if bob < 0x5DC else 0x5DC
	_push()
	death_frames += 1
	if death_frames < 0x20:
		return
	if death_frames < 0x41:
		fade = (0xFF * ((death_frames - 0x20) << 7)) >> 12
		KFGame.screen_fade(0x82, fade, fade, fade)
		return
	var fx := get_node_or_null("../Effects")      # every effect's slot free (0x80031d3c): what flies goes with the dead
	if fx != null and fx.has_method("free_all"):
		fx.free_all()
	var died := {"story": int(KFTalk.flags[0x61]) if KFTalk.flags.size() > 0x61 else 0,
		"level": int(KFGame.block[0]) if not KFGame.block.is_empty() else _level()}
	var revive: bool = inventory.has_item(REVIVE_ITEM)
	if revive:
		# the creatures caught dying finished off first (actors_retire_marked,
		# 0x80031d70), then level_state_write for the level left
		# (0x80031df4): the scene's objects write its table as they leave,
		# and KFLevelState its stream
		var an := get_node_or_null("../Actors")
		if an and an.has_method("retire_marked"):
			an.retire_marked()
		inventory.take_item(REVIVE_ITEM)
		# the crystal's spot (0x80031d80): the facing, the height, the place,
		# the pitch and the view's roll 0, the floor 5 -- and the rest of the
		# player's block as it stands, carried into the reloaded world as a
		# crossing carries it, where player_restore and player_recalc_stats
		# (0x80031dfc, 0x80031e04) are _ready's
		facing = REVIVE_FACING
		pitch = 0
		roll = 0
		layer = REVIVE_LAYER
		carry_over(REVIVE_POS)
		arrive["restore"] = true
		respawn = [REVIVE_POS.x, REVIVE_POS.y, REVIVE_POS.z, REVIVE_FACING]
	else:
		# a new character (0x8002b468), where it puts a new game: bp25's session
		# began at (0x1f000, -0x3c00, 0x4000) too; reset_story_flags
		# (0x80031e2c) clears the flags and every level's record, and
		# story_flags + 9 is set again (0x80031e3c)
		respawn = [0x1F000, -0x3C00, 0x4000, 0]
		carry_over(Vector3i(gx, gy, gz))
		arrive["anew"] = true
		# no map_mark_seen on this way out, only the crystal's (0x80031dd0):
		# the walked cells go with the level, the seen ones stay
		KFMap.walked = PackedByteArray()
		KFMap.walked.resize(800)
		KFLevelState.reset_story_flags(inventory)
		KFTalk.states = {}
		KFTalk.load_level(0)
		KFTalk.flags[9] = 1
		KFSeq.reset()                     # build_seq_index (0x80031e40)
		# new_character itself is the reloaded world's player's (_ready); the
		# model its equip_weapon(0) reads is waited for here, before the level's
		KFDisc.stands = KFDisc.takes(4, 0x62)
	arrive["died"] = died
	fade = 0
	# either way level 0, entered anew (level_enter_anew(0, 0, 0, 0, 0, 0xff),
	# 0x80031e70): on the ground, and the fade back
	KFCrossing.enter_anew([0, 0, 0, 0, 0])


# Where _ready puts the player after a death reloads the level: the crystal's
# spot, or [] for a new game's start.
static var respawn = null
# Where a crossing puts the player down in the next level's world, and how:
# {pos, and every name in CARRIED}.
static var arrive = null
# The fields of the player's block (0x801b24e0..0x801b2680) the port keeps,
# by name -- the place aside, which the crossing shifts. A change of level
# writes none of them in the game: of the 114 routines object_trigger and
# level_load reach, the only stores into the block are world_shift's to
# player_pos and level_load's to spawn_anywhere (tools/crossing.py
# player_writes), so the timers, the curse, the dark and the light, the
# bonuses, the pending cast, the swing and the rest go on as they were.
const CARRIED := ["facing", "pitch", "pitch_rate", "roll", "vstate", "vvel", "step", "layer",
	"fwd_speed", "stf_speed", "turn_rate", "bob_phase", "bob", "hp", "hp_max", "mp",
	"weapon_meter", "magic_meter", "pstate", "push", "tilt", "tilt_vel", "crouch", "dip",
	"flash", "flash_colour", "offense", "defence", "stat", "working", "worn", "spell_a",
	"spell_b", "item_b", "weapon_id", "wstate", "combo", "character", "strong_hits",
	"death_frames", "inventory", "gold", "damage_k", "poison", "resist", "curse", "dark",
	"light", "guard", "shielded", "bonus", "pending", "shots", "shot_gap", "shot_delay",
	"cast_off", "casting", "practice", "mp_hold", "magic_pause", "caps", "warped", "clock",
	"seen", "scene_tilt", "speed_cap", "turn_cap", "speed_mag", "buttons_now", "buttons_prev",
	"planes", "depth18", "depth19", "eye_room", "fell"]


# sub_80030e14, called by player_controller each frame before the pad
# (0x80031118), tools/status.py's: four ramps of a level and a timer through
# sub_80030b24 -- the level climbs a frame at a time while it is under the
# timer, which is then zeroed, and falls back; the intensity is level * scale
# / 0x40, scale from 0x40 up, -1 once both are 0. The darkness (0x801b2562)
# blends the lighting toward a background of (10, 10, 10), near 0x1388 and far
# 0x1770 and sets a grey (0x80) subtracted by a quarter of it; the light
# (0x801b2570) the background toward (0xdc, 0xdc, 0xa0) and the far toward
# 0x4650; the hit's flash falls by its step and adds red (0x3c) by itself,
# 0x1000 at most; the curse (0x801b255e) adds (0x1e, 0x1e, 0xa), and its
# level back at 0 runs player_recalc_stats. `st` holds the eight fields;
# the answer is the two rectangles' records ([count, mode, r, g, b], mode 1
# adding and 2 subtracting) with these on what `tints` had, the two lighting intensities (-1: none) and the
# recalculations.
# @orig game:0x80030e14 sub_80030e14  status:verified -- tools/status.py: 84 of 84 runs, the game's own over the snapshots frame for frame, fields, tints and the 48 lighting records; the self-test this to it
# @orig game:0x80030b24 sub_80030b24  status:verified -- through status_tick
static func status_tick(st: Dictionary, tints := KFGame.no_tints()) -> Dictionary:
	var out := {"tints": tints, "dark": -1, "light": -1, "recalc": 0}
	var r := _ramp_status(st, "dark_lv", "dark_t", 0x40, 0xC00)
	if r != -1:
		out["dark"] = r
		_tint(tints, 2, [0x80, 0x80, 0x80], r >> 2, false)
	r = _ramp_status(st, "light_lv", "light_t", 0x40, 0xE10)
	if r != -1:
		out["light"] = r
	if KFWeapon.s16(int(st["flash"])) != 0:
		var f := (int(st["flash"]) - int(st["flash_step"])) & 0xFFFF
		if KFWeapon.s16(f) < 0:
			f = 0
		st["flash"] = f
		_tint(tints, 1, [0x3C, 0, 0], mini(KFWeapon.s16(f), 0x1000), true)
	r = _ramp_status(st, "curse_lv", "curse_t", 0x40, 0xC00)
	if r != -1:
		if KFWeapon.s16(int(st["curse_lv"])) == 0:
			out["recalc"] = 1
		_tint(tints, 1, [0x1E, 0x1E, 0xA], r, true)
	return out


# @port helper -- sub_80030b24 on two of status_tick's fields, written back unless -1
static func _ramp_status(st: Dictionary, lk: String, tk: String, most: int, scale: int) -> int:
	var lv := int(st[lk]) & 0xFFFF
	var t := int(st[tk]) & 0xFFFF
	if KFWeapon.s16(lv) == 0 and t == 0:
		return -1
	if KFWeapon.s16(lv) < KFWeapon.s16(t):
		lv = (lv + 1) & 0xFFFF
	else:
		t = 0
		lv = (lv - 1) & 0xFFFF
	st[lk] = lv
	st[tk] = t
	var v := KFWeapon.s16(lv)
	if v < most:
		v = _s32(v * scale) / most
	else:
		v = scale
	return KFWeapon.s16(v)


# sub_8003d8ec (adding) and sub_8003da10 (setting) on render_frame's two
# records: the count up, the mode, and each colour times k >> 12.
# @orig game:0x8003d8ec sub_8003d8ec  status:verified -- through status_tick
# @orig game:0x8003da10 sub_8003da10  status:verified -- through status_tick
static func _tint(tints: Array, mode: int, rgb: Array, k: int, add: bool) -> void:
	var rec: Array = tints[mode - 1]
	rec[0] = (int(rec[0]) + 1) & 0xFF
	rec[1] = mode
	for i in 3:
		var d := _s32(int(rgb[i]) * k) >> 12
		rec[2 + i] = KFWeapon.s16((int(rec[2 + i]) if add else 0) + d)


# The darkness's lighting toward (10, 10, 10), 0x1388 and 0x1770, the light's
# toward (0xdc, 0xdc, 0xa0) and a far of 0x4650, into tile_look (0x80030e40..).
# sub_8003da10 as the levels' code calls it, on level 6's lesson and level 8's
# fountain with (0, 0, 0, 0, 1): what the frame has added to the picture so
# far, a blow's red among it, is put out.
# @port helper -- the record set and the rectangles drawn again
func tint_set(call: Array) -> void:
	_tint(KFGame.tints, int(call[4]), call.slice(0, 3), int(call[3]), false)
	_tints(KFGame.tints)


# @port helper -- status_tick on the player's fields, its rectangles drawn and its lighting into the frame's tile_look
func _status() -> void:
	var st := {"dark_lv": dark[0], "dark_t": dark[1], "light_lv": light[0],
		"light_t": light[1], "curse_lv": curse[0], "curse_t": curse[1],
		"flash": flash_colour, "flash_step": flash}
	var out := status_tick(st, KFGame.tints)
	dark = [int(st["dark_lv"]), int(st["dark_t"])]
	light = [int(st["light_lv"]), int(st["light_t"])]
	curse = [int(st["curse_lv"]), int(st["curse_t"])]
	flash_colour = int(st["flash"])
	if int(out["recalc"]) > 0:
		recalc_stats()
	if not flash_rgb.is_empty():
		_tint(KFGame.tints, 1, flash_rgb, KFFountains.HALF, true)
	_tints(KFGame.tints)
	if int(out["dark"]) != -1:
		coll.look = KFLightTable.blend(coll.look, [0xA, 0xA, 0xA], 0x1388, 0x1770, int(out["dark"]))
	if int(out["light"]) != -1:
		coll.look = KFLightTable.blend(coll.look, [0xDC, 0xDC, 0xA0], KFLightTable.NONE, 0x4650, int(out["light"]))


# A frame of sub_8005d948, the light ramp a fountain runs in frames of its own
# (godot/fountains.gd): its colour added at half into render_frame's adding
# record (sub_8003d8ec, mode 1, 0x800) -- which sums with status_tick's own,
# the order not mattering -- and status_tick (0x80030e14), drawn; the world
# itself stands still meanwhile (KFGame.modal).
# @orig game:0x8005d9b0 sub_8005d948+0x68  status:verified -- a frame's colour through sub_8003d8ec and status_tick, with light_table_reset, render_flags_reset and light_table_step: the look and the screen's fade every frame of a fountain's light is drawn under, and all it leaves, the game's own run whole, tools/worldframe.py --only use, 216 frames of light over all 28 levels; without the reset, the flags, the status or the colour it fails (the step turns what stands turned); render_frame is the port's own
func flash_frame(rgb: Array) -> void:
	if not KFLightTable.source.is_empty():
		coll.look = KFLightTable.reset(coll.look)
	KFGame.render_flags_reset()
	if not KFLightTable.source.is_empty():
		coll.look = KFLightTable.step(coll.look)
	flash_rgb = rgb
	_status()
	flash_rgb = []
	light_frames += 1


# render_frame's two rectangles over the whole screen (sub_8003d64c, adding,
# and sub_8003d79c, subtracting): each record asked for this frame draws its
# colour over its count, a byte a channel, at the rate its mode gives -- a
# quad of a white texel under it, as screen_fade_draw's (KFGame.fade_quad), so
# 0x80 is the whole of white and more no more -- under the panel, which is
# drawn nearer. At one depth, so the later, the subtracting one, is drawn
# first. Until 2026-12-26 the port took 0xff for the whole, and every flash
# was half as strong.
# @orig game:0x8003d64c sub_8003d64c  status:verified -- the quad, its colour, rate and place in the list off the game's own render_frame (tools/worldframe.py, framecheck.gd _flat: 32384 of 32384 frames over 28 levels); a ColorRect blended as the GPU's B+F
# @orig game:0x8003d79c sub_8003d79c  status:verified -- with it, B-F
func _tints(tints: Array) -> void:
	var layer := get_node_or_null("Tints")
	if layer == null:
		layer = CanvasLayer.new()
		layer.name = "Tints"
		layer.layer = -1              # their depth 0x30 over the planes' and the fade's 0x40
		for m in [2, 1]:
			var r := ColorRect.new()
			r.name = "Rate%d" % m
			r.set_anchors_preset(Control.PRESET_FULL_RECT)
			r.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var mat := CanvasItemMaterial.new()
			mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD if m == 1 \
				else CanvasItemMaterial.BLEND_MODE_SUB
			r.material = mat
			r.visible = false
			layer.add_child(r)
		add_child(layer)
	for i in 2:
		var rec: Array = tints[i]
		var r := layer.get_node("Rate%d" % (i + 1)) as ColorRect
		var n := int(rec[0])
		r.visible = n > 0
		if n > 0:
			r.color = KFGame.tinted(KFGame.tint([31, 31, 31], [(int(rec[2]) / n) & 0xFF, (int(rec[3]) / n) & 0xFF, (int(rec[4]) / n) & 0xFF]))


# screen_fade_draw's quad (KFGame.fade_quad) as Godot draws it, every
# rendered frame: a rectangle over the view whose blend is the mode's -- mix
# at a half, add, subtract, add a quarter -- under the planes' tints, which its
# call comes after at their depth, or for bit 0x80 (the dying's 0x82, which
# takes the screen to black) over the panel and the compass and under the
# banner, whose depth 1 it has; a warp's 1 adds white until it is white.
# @port engine -- the screen's fade, as a layer over the view
func _screen() -> void:
	var q := KFGame.fade_quad(KFGame.screen)
	var rects := [_fade_rect(false), _fade_rect(true)]
	for r in rects:
		r.visible = false
	if q.is_empty():
		return
	var rect: ColorRect = rects[int(bool(q["over"]))]
	rect.visible = true
	var mat := rect.material as CanvasItemMaterial
	var c := KFGame.tinted(q["eight"])
	match int(q["blend"]):
		0:
			mat.blend_mode = CanvasItemMaterial.BLEND_MODE_MIX
			c.a = 0.5
		1:
			mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		2:
			mat.blend_mode = CanvasItemMaterial.BLEND_MODE_SUB
		3:
			mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			c.a = 0.25
	rect.color = c


# The rectangle of either, made as the world comes in (_ready): in the frame it is made
# in, Godot has the compass over it still.
# @port engine -- the fade's rectangle under the panel, or over it
func _fade_rect(over: bool) -> ColorRect:
	var ui := get_node_or_null("../UI") if over else null
	var had := (ui.get_node_or_null("FadeOver") if ui != null else get_node_or_null("ScreenFade/Quad")) as ColorRect
	if had != null:
		return had
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = CanvasItemMaterial.new()
	rect.visible = false
	if ui != null:
		rect.name = "FadeOver"
		ui.add_child(rect)
		if ui.has_node("Messages"):
			ui.move_child(rect, ui.get_node("Messages").get_index())
		return rect
	var layer := CanvasLayer.new()
	layer.name = "ScreenFade"
	layer.layer = -3
	rect.name = "Quad"
	layer.add_child(rect)
	add_child(layer)
	return rect


# The planes' tints (KFGame.plane_quads, off depth18, depth19 and eye_room)
# as Godot draws them, every rendered frame: each added one a rectangle from
# its row -- of the game's 240 -- to the foot of the view, under the panel as
# their depth 0x40 is; the water's opaque one, filed at the very back of the
# ordering table, as what shows where nothing nearer was drawn: the world
# environment's background colour, put back when it goes.
# @port engine -- the planes' tints, as a layer over the view and the background
func _plane_tints() -> void:
	var quads := KFGame.plane_quads(depth18, depth19, eye_room)
	var layer := get_node_or_null("PlaneTints") as CanvasLayer
	if layer == null and quads.is_empty() and bg_keep == null:
		return
	if layer == null:
		layer = CanvasLayer.new()
		layer.name = "PlaneTints"
		layer.layer = -2
		for i in 3:
			var r := ColorRect.new()
			r.name = "T%d" % i
			r.anchor_left = 0.0
			r.anchor_right = 1.0
			r.anchor_bottom = 1.0
			r.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var mat := CanvasItemMaterial.new()
			mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			r.material = mat
			layer.add_child(r)
		add_child(layer)
	var env_node := get_node_or_null("../WorldEnvironment") as WorldEnvironment
	var env: Environment = env_node.environment if env_node else null
	var shown := 0
	var back = null
	for q in quads:
		var c := KFGame.tinted(q["eight"])
		if bool(q["back"]):
			back = c
			continue
		var r := layer.get_node("T%d" % shown) as ColorRect
		r.anchor_top = clampf(int(q["y0"]) / 240.0, 0.0, 1.0)
		r.offset_top = 0
		r.offset_bottom = 0
		r.offset_left = 0
		r.offset_right = 0
		r.color = c
		r.visible = true
		shown += 1
	for i in range(shown, 3):
		(layer.get_node("T%d" % i) as ColorRect).visible = false
	if env:
		if back != null:
			if bg_keep == null:
				bg_keep = env.background_color
			env.background_color = back
		elif bg_keep != null:
			env.background_color = bg_keep
			bg_keep = null
var bg_keep = null                  # the world's background colour while the water's back quad stands for it


# 0x8003078c: back to state 0 with both speeds and every view offset at 0.
# @orig game:0x8003078c player_state_reset  status:verified -- tools/against.py, 420 of 420 cases of the game's own over the player strewn: every field, and nothing else touched; the self-test
func _knock_end() -> void:
	pstate = 0
	fwd_speed = 0
	stf_speed = 0
	tilt = [0, 0, 0]
	scene_tilt = [0, 0, 0]
	dip = 0


# The view, as camera_pose (0x8002b330) hands it to RotMatrix: the eye bob and
# crouch below 0x640 (Y grows down), pitch + tilt.x + a scene's + the nod,
# yaw + tilt.y + a scene's, roll + tilt.z + a scene's (player_controller's
# sums, 0x8003202c), as Rx(pitch) Ry(yaw) Rz(roll) from the world to the eye.
# The player node carries the facing, so the camera takes what is left of it.
# @orig game:0x8002b330 camera_pose  status:verified -- whole: the eye's bob and crouch, and the three view angles with the tilts, which place the listener and the picture of every frame of tools/worldframe.py (39 000 and more over 28 levels), the crouch left out caught by the listener
func _view() -> void:
	var va: Array = view_angles()
	var cam := get_node_or_null("Camera")
	if cam == null:
		return
	cam.position.y = (EYE_UNITS - float(posed[1] if eye_kept else bob) - float(posed[2] if eye_kept else crouch)) / UNIT
	cam.basis = Basis(Vector3.UP, float(facing) * TAU / 4096.0).inverse() * eye_basis(va)


# What the sounds are heard from, once a frame of the game's after the whole
# of its logic: a frame's sounds are heard from where the frame before left
# the player. Until 2026-12-26 the ear went with the camera, ahead of the
# creatures and the effects.
# @orig game:0x80014f74 game_main+0x3a0  status:verified -- the eleventh and the twelfth, camera_pose for audio_listener_set: the eye, its cell layer and the angles as they stand, unmasked; tools/worldframe.py, the listener's words after every frame, 54 556 of 54 556 over 28 levels (framecheck.gd _heard)
func _listen() -> void:
	var eye := KFGame.camera_pose(gx, gy, gz, bob, crouch)
	var cx: int = eye.x >> 11
	var cz: int = eye.z >> 11
	var layer := 0
	if cx >= 0 and cx < KFCollision.W and cz >= 0 and cz < KFCollision.W:
		layer = 5 if coll._layer((cz * KFCollision.W + cx) * 6, eye.y) == 3 else 0
	posed = _pose()
	KFAudio.get_audio().listen([eye.x, eye.y, eye.z, 0], posed[3] + [0], layer)


# view_pose_set's view matrix, RotMatrix of the view's angles (Rx Ry Rz, from
# the world to the eye; 0x800358b0), as the camera's basis in the world: its
# transpose in Godot's axes, Rz(roll) Ry(yaw) Rx(-pitch). [pitch, yaw, roll]
# as view_angles gives them.
# @orig game:0x800357e8 view_pose_set  status:verified -- whole: view_matrix (RotMatrix) as the camera's basis, held to the game's own through draw_model_plain's matrices and draw_tile's (tools/routines.py draw_matrix_cases, 400 of 400, draw_tile_cases, 300 of 300, the self-test); the four turns into tile_rotations through draw_tile's; hand_matrix is effects.gd draw_transform's, the pose and its cell _view's and view.gd's
static func eye_basis(va: Array) -> Basis:
	var k := TAU / 4096.0
	return Basis(Vector3.BACK, float(int(va[2])) * k) * Basis(Vector3.UP, float(int(va[1])) * k) \
		* Basis(Vector3.RIGHT, -float(int(va[0])) * k)


# player_horizontal (0x8002e3f8): a step of `dist` along `angle`, and what the
# game does when collide_query at the player's height says no. Before this the
# port took every step and let player_vertical lift it onto whatever it had
# walked into, so any wall could be climbed; a player noticed. Read off the
# listing, in its order, and the same in tools/movement.py, where the
# recording checks it:
#
#   clear                        take it, but first: a steep ramp's push of
#                                0x40 or more is added once and the step asked
#                                again -- a slide back down
#   nothing outside 0x207, the surface no more than 0x500 above the feet,
#   player state 0 (0x8002e5cc -- none while knocked back), the ceiling more
#   than a body above it
#                                a step up: take it, the same way
#   an object with a rectangle   (its byte +3 has bit 4) slide along one of its
#                                axes: the step turned into its frame, one part
#                                kept, turned back by its angle + 0x400, 0x3e8
#                                or 0x418; six tries
#   anything else in the way     go round it: the target moves to the thing's
#                                centre plus its radius plus 0x370, along the
#                                bearing from the centre -- a creature first,
#                                an object only when no creature was hit; a
#                                second thing in the way and the player stays
#   otherwise, a wall            try it 0x16 shorter at a time, once; then
#                                slide, the X part dropped, then only the X
#                                part; a diagonal wall (bit 2) slides along the
#                                diagonal the rotation of the cell the last
#                                query looked at gives; else stay
#
# The creatures are the awake ones in `creatures`, asked as actor_spot_taken
# asks for the player (_creature_at). Whichever way it ends, the step it ends
# on goes to 0x801b2600 and 0x801b2604 (0x8002ec7c) -- `step`, which a
# creature's lob leads the player by; called twice a frame, the strafe last,
# so that is the strafe's.
#
# One place differs, on purpose: with the diagonal's turn taken, both parts of
# the step at 0 and a diagonal wall still in the way -- the player already
# inside one -- the game's own never returns (0x8002ebd4, 0x8002ebf8 back to
# 0x8002ebc4), and the console hangs. This one stays where it is.
# @orig game:0x8002e3f8 player_horizontal  status:verified -- tools/routines.py player_move_cases, 480 of 480 steps of the game's own on eight levels, their objects and strewn creatures in the way, its own queries; the self-test; tools/replay.py: 124 891 of 125 116 ground frames
func _horizontal(angle: int, dist: int) -> void:
	var s4: int = (coll.game_cos(angle) * dist) >> 12
	var s2: int = (coll.game_sin(angle) * dist) >> 12
	var first_x := s4
	var first_z := s2
	var shrunk := false
	var diag := false
	var tries := 0
	var pushes := 0
	var rel := 0
	var slid := false
	var last := -1                    # the cell and layer 0x801e6468 points at
	var x := gx
	var z := gz
	for _i in 64:
		var tx := x + s4
		var tz := z + s2
		var q := coll.query_all(tx, gy, tz)
		coll.ratio = coll.rect
		coll.arctan_leaves(-0x10)
		last = int(q["at"])
		var mask: int = int(q["mask"])
		var who := _creature_at(tx, gy, tz)
		if who != -1:
			mask |= CREATURE_BIT
		var take := mask == 0
		var blocked := false
		if not take and mask & ~0x207 == 0:
			if not (int(q["floor"]) + STEP_UP < gy) and pstate == 0 \
					and int(q["ceil"]) - int(q["floor"]) < -coll.body:
				take = true
			elif not (mask & 2):
				blocked = true
		if take:
			var push: int = q["push"]
			if push >= STEEP_PUSH and not slid:
				slid = true
				var pa: int = -int(q["push_angle"]) - 0x400
				s4 += (coll.game_cos(pa) * push) >> 12
				s2 += (coll.game_sin(pa) * push) >> 12
				continue
			gx = tx
			gz = tz
			layer = coll.layer_offset     # 0x8002e590: the layer that step was asked on
			step.x = s4                   # 0x8002ec7c: whatever it ends on
			step.z = s2
			return
		var oi: int = q["object"]                 # the slot it ran into (object_collide)
		var orect: Array = coll.object_rect(oi) if oi != -1 else [false, 0]
		if oi != -1 and bool(orect[0]) and tries < RECT_TRIES.size():
			tries += 1
			var d := absi(dist)
			if tries == 1:
				rel = coll._s16(coll.ratan2(s2, s4) - 0x400 - (int(orect[1]) & 0xFFFF))
			var u: int = (d * coll.game_cos(rel)) >> 12
			var v: int = (d * coll.game_sin(rel)) >> 12
			if tries & 1:
				if v != 0: u = 0
			elif u != 0:
				v = 0
			var turn: int = coll._s16(int(orect[1])) + RECT_TRIES[tries - 1]
			var c := coll.game_cos(turn)
			var sn := coll.game_sin(turn)
			s4 = ((u * c) >> 12) - ((v * sn) >> 12)
			s2 = ((u * sn) >> 12) + ((v * c) >> 12)
			continue
		if mask & 0x30:
			pushes += 1
			if pushes == 2:
				break
			var tg := collide_target(who, oi)   # 0x8002ea28
			var ox := int(tg[0])
			var oz := int(tg[2])
			var r := AROUND + int(tg[3])
			var bearing := coll.ratan2(s2 - (oz - z), s4 - (ox - x))
			s4 = _trunc12(coll.game_cos(bearing) * r) + ox - x
			s2 = _trunc12(coll.game_sin(bearing) * r) + oz - z
			continue
		if not shrunk:
			shrunk = true
			var s0 := dist - SHRINK
			while s0 >= 0:
				var vx: int = coll.game_cos(angle) * s0
				var vz: int = coll.game_sin(angle) * s0
				var nx := x + ((vx + 0xFFF if vx < 0 else vx) >> 12)
				var nz := z + ((vz + 0xFFF if vz < 0 else vz) >> 12)
				s0 -= SHRINK
				var sq := coll.query_all(nx, gy, nz)
				coll.ratio = coll.rect
				coll.arctan_leaves(-0x10)
				last = int(sq["at"])
				if int(sq["mask"]) == 0 and _creature_at(nx, gy, nz) == -1:
					x = nx
					z = nz
					break
		if blocked or (mask & 1):
			if s4 != 0:
				s4 = 0
				continue
			if s2 != 0:
				s4 = first_x
				s2 = 0
				continue
		if not (mask & 2):
			break
		if diag:
			if s4 != 0:
				s4 = 0
				continue
			if s2 != 0:
				s4 = first_x
				s2 = 0
				continue
			break
		var rot := 0
		if last >= 0:
			rot = coll.cells[last + 1] & 3
		if rot == 0 or rot == 2:
			s4 = (first_x + first_z) >> 1
			s2 = s4
		else:
			s4 = (first_x - first_z) >> 1
			s2 = -s4
		diag = true
	gx = x
	gz = z
	step.x = s4
	step.z = s2


# actor_spot_taken (0x8004d644) as the player asks it: the first creature, in
# slot order, that is awake and not dying -- the list holds only those, each
# where actor_spot_taken asks it (actors.gd asked_at: a part's lift, a
# vertex's place) -- whose flags have no bit in common with 4, the byte
# player_controller puts at 0x8018faa8 while it moves the player
# (0x80031004), and that in_range puts within its radius plus the player's,
# bodies overlapping in height. Level 0's ten of kind 15, flags 0x404, are
# the ones it lets through.
# @orig game:0x8004d644 actor_spot_taken  status:verified -- the player's side, over actors.gd solid()'s list, in player_move_cases' steps and heights (tools/routines.py, 960 of 960); the walk whole is actors.gd first_at, held to the game's own
func _creature_at(x: int, y: int, z: int) -> int:
	var cx := x >> 11
	var cz := z >> 11
	if not coll.drift.is_empty() and cx >= 0 and cx < KFCollision.W and cz >= 0 and cz < KFCollision.W \
			and coll.count(cx, cz, int(coll.others.call(cx, cz))) == 0:
		return -1                     # a cell a warp took a mark from: nobody is asked after there
	for i in creatures.size():
		var c: Array = creatures[i]
		if int(c[5]) & PLAYER_ACTOR_MASK:
			continue
		if coll.in_range(int(c[0]), int(c[1]), int(c[2]), x, y, z,
				int(c[3]) + coll.radius, int(c[4]), coll.body) != -1:
			return i
	return -1


# A product over 4096 rounded towards zero, the way player_horizontal's
# push-out does it (`addiu 0xfff` before the shift when negative).
# @port helper -- a product over 4096 rounded towards zero, as player_horizontal's push-out does it
static func _trunc12(v: int) -> int:
	return (v + 0xFFF if v < 0 else v) >> 12


# The turn rate ramps to the cap and decays back to zero by a quarter of the cap
# a frame -- the same rule player_walk uses for the ground speed, and the reason
# a turn keeps going for a few frames after the button is let go. Then the
# facing takes the rate and wraps: `facing = (facing + rate) & 0xfff`, at
# 0x8002f738.
#
# The rate is kept in the game's own units, 0x1000 to the circle, so it can be
# compared with 0x801b264c directly; the Godot rotation is derived from the
# facing at the end, the way ghost.gd reads the game's own.
# @port helper -- player_look whole on this player, the frame's word: the yaw, then the pitch (_look)
func _turn() -> void:
	var r := turn_step(facing, turn_rate, turn_cap, _held_slot(KFPad.LEFT_SLOT), _held_slot(KFPad.RIGHT_SLOT))
	facing = int(r[0])
	turn_rate = int(r[1])
	rotation.y = float(facing) * TAU / 4096.0
	_look()


# player_look's yaw (0x8002f5c0): the rate a quarter of the cap (frame_caps'
# 0x801b2668) up while left is held, down while right is, else back toward
# 0 by as much; the facing on by it, wrapped. [facing, rate].
# @orig game:0x8002f5c0 player_look  status:verified -- both halves: tools/routines.py look_cases, 600 of 600 calls of the game's own over strewn buttons, caps, rates, facings and pitches, the facing, the turn's rate, the pitch and its rate after; the self-test
static func turn_step(face: int, rate: int, cap: int, left: bool, right: bool) -> Array:
	var step := cap >> 2
	if left:                                          # 0x8002f5e0
		rate += step
		if rate > cap:
			rate = cap
	elif right:                                       # 0x8002f648
		rate -= step
		if rate < -cap:
			rate = -cap
	elif rate > 0:                                    # 0x8002f6b4, the decay
		rate -= step
		if rate < 0:
			rate = 0
	elif rate < 0:                                    # 0x8002f6ec
		rate += step
		if rate > 0:
			rate = 0
	return [(face + rate) & 0xFFF, rate]             # 0x8002f738


# The other half of player_look: the pitch. look_b (R2 in scheme A) adds 3 to
# the rate a frame up to 0x20, look_a (L2) takes 3 away down to -0x20, neither
# lets it decay by 3 to nothing, and both bring the view back to level -- the
# rate steps by 8 towards the pitch that is left, no more than a quarter of it.
# The pitch then takes the rate and stops at 0x2bc either way. Against the
# recording, the rate this predicts is the one the game logged on 118 501 of
# 118 502 frames, 1086 of them with a look button or the rate active.
# @port helper -- player_look's pitch half on this player, the frame's word
func _look() -> void:
	var r := look_step(pitch, pitch_rate, _held_slot(KFPad.ALT_B), _held_slot(KFPad.ALT_D))
	pitch = int(r[0])
	pitch_rate = int(r[1])
	_aim()


# player_look's pitch, `up` bind_look_a and `down` bind_look_b. [pitch, rate].
# @orig game:0x8002f758 player_look+0x198  status:verified -- the pitch half, through look_cases
static func look_step(p: int, rate: int, up: bool, down: bool) -> Array:
	if down and up:
		var sp := _signed(p)
		if sp >= 0:                                   # at or below level: back up
			rate -= 8
			if rate < -(sp >> 2):
				rate = -(sp >> 2)
				if rate == 0:
					rate = -sp
		elif sp < 0:                                  # above level: back down
			rate += 8
			if (-sp) >> 2 < rate:
				rate = (-sp) >> 2
				if rate == 0:
					rate = -sp
	elif down:
		rate = mini(rate + 3, 0x20)
	elif up:
		rate = maxi(rate - 3, -0x20)
	elif rate > 0:
		rate = maxi(rate - 3, 0)
	elif rate < 0:
		rate = mini(rate + 3, 0)
	if rate > 0:
		p = (p + rate) & 0xFFF
		if _signed(p) > PITCH_LIMIT:
			p = PITCH_LIMIT
	elif rate < 0:
		p = (p + rate) & 0xFFF
		if _signed(p) < -PITCH_LIMIT:
			p = (-PITCH_LIMIT) & 0xFFF
	return [p, rate]


# The camera follows the pitch the way ghost.gd has it: negated, 0x1000 a turn.
# @port engine -- the camera after a change of pitch
func _aim() -> void:
	_view()


# The view's pitch as camera_pose leaves it in 0x801b2608: the player's,
# the knock-back's tilt and the landing's nod.
# @port helper -- the pitch _view draws at, for object_give to start from
func view_pitch_now() -> int:
	return (pitch + int(tilt[0]) + int(scene_tilt[0]) + dip) & 0xFFFF


# place_player_on_terrain (0x8002b760): player_clock 0, the height
# collide_at_cell finds at the player's x and z on the layer 0x801b2644 names
# (5 the upper, 0 the lower), spawn_anywhere, the vertical state, its speed
# and the player's state 0, clear_movement_state.
# @orig game:0x8002b760 place_player_on_terrain  status:verified -- tools/routines.py player_move_cases, 240 of 240 places of the game's own on eight levels, on either layer; the self-test; not grid_mark of the player's cells (the port keeps no player in the grid: the marks are worked out where they are asked)
func place_on_terrain() -> void:
	clock = 0                       # 0x8002b774
	gy = coll.at_cell(2 if layer != 0 else 1, gx, gz)
	_planes_now()                   # plane_depth_check (0x8002b7ac), before the state is put to 0
	_plane_depth()
	var an := get_node_or_null("../Actors")
	if an:
		an.spawn_anywhere = true
	vstate = 0
	vvel = 0
	pstate = 0
	clear_movement()
	_to_godot()


# clear_movement_state (0x8002b6f0): the five halfwords at 0x801b2646..4e
# zeroed -- the two speeds, their magnitude, the turn rate and the pitch rate
# -- and buttons_now masked down to the attack, action, use and map slots
# (0x80081870, 74, 76 and 80).
# @orig game:0x8002b6f0 clear_movement_state  status:verified -- tools/against.py, 420 of 420 cases of the game's own: the five speeds zeroed and buttons_now masked
func clear_movement() -> void:
	if KFPad.binding.is_empty():
		KFPad.apply()
	fwd_speed = 0
	stf_speed = 0
	speed_mag = 0
	turn_rate = 0
	pitch_rate = 0
	buttons_now &= (int(KFPad.binding[KFPad.ATTACK]) | int(KFPad.binding[KFPad.ACTION])
		| int(KFPad.binding[KFPad.USE]) | int(KFPad.binding[KFPad.MAP]))


# player_controller after its PadRead, whatever the state (0x80031128): the
# map's slot held calls sub_80019f58(3), which returns at once; the pause's
# slot (bind_pause, START) held -- not newly pressed: the screen lets every
# button go before it ends -- calls sub_8001a634, the PAUSE screen (menu.gd
# pause_screen), after which the frame goes on.
# @orig game:0x80031128 player_controller+0x15c  status:verified -- the two tests and their calls, the PAUSE screen before the rest of the frame: tools/worldframe.py --only item, 31 534 of 31 534 frames of the game's own loop over all 28 levels (framecheck.gd)
func _pause_test() -> void:
	if KFPad.binding.is_empty():
		KFPad.apply()
	if buttons_now & int(KFPad.binding[KFPad.PAUSE]):
		var m := get_node_or_null("../UI/Menu")
		if m != null and m.has_method("pause_screen"):
			m.pause_screen()


# sub_800305d8, which player_controller runs at the end of the arms for the
# states 0, 3, 4, 5, 0x10 and 0x12 (0x80031c04), after the move: unless the
# player is dying -- state 0x11, whose arm never calls it, tested anyway --
# USE newly down (this frame's word and not last frame's, the slot at
# 0x80081876) runs object_interact over the player's place and pitch; then
# the menu's slot (0x80081872) newly down, with no swing under way
# (swing_clock -1), brings the menu up (pause_calls). Both on one frame, in
# that order. What it calls, in order.
# @orig game:0x800305d8 sub_800305d8  status:verified 420/420 -- the tests and the calls, with pause_calls and menu_answered: tools/against.py, the game's own over every snapshot with its callees stood in for, the self-test this to it
static func use_and_menu(st: int, buttons: int, prev: int, use_bind: int, menu_bind: int,
		clock: int) -> Array:
	var out := []
	if st == 0x11:
		return out
	if buttons & use_bind and not (prev & use_bind):
		out.append(["object_interact"])
	if buttons & menu_bind and not (prev & menu_bind) and clock == -1:
		out.append(["pause"])
	return out


# sub_800305d8's way into the menu (0x8003068c): render_frame_bare -- a frame
# with neither the panel nor the compass -- then res_upload_wait and
# level_load over and over while level_change_busy is 1 and 0x8018faeb is 0,
# the level's load under way waited out ("wait": crossing.gd stand_first, before
# the menu is asked for); map_mark_seen; sub_800290d8 over the level in hand,
# its models let go of; pause_menu.
# @orig game:0x8003068c sub_800305d8+0xb4  status:verified 420/420 -- with use_and_menu, the loop as one wait
static func pause_calls(block: int) -> Array:
	return [["render_frame_bare"], ["wait"], ["map_mark_seen"], ["sub_800290d8", block],
		["pause_menu"]]


# pause_menu's answer as sub_800305d8 takes it (0x800306e8): a thing (0 up)
# is a frame drawn, render_frame(0, 0), and use_item over it; -2 (QUIT GAME)
# game_exit 2, which game_main ends the executable on; -3 (a save loaded)
# save_loaded_fixup and level_enter_anew over the block the save put back --
# its first byte thrice, 0x8018fadb and 0x8018fadc, 0xff -- and any other
# (-1: nothing, or a spell pause_menu cast) nothing; clear_movement_state
# after each of them.
# @orig game:0x800306e8 sub_800305d8+0x110  status:verified 420/420 -- with use_and_menu, every answer
static func menu_answered(answer: int, b0: int, b3: int, b4: int) -> Array:
	var out := []
	if answer >= 0:
		out.append(["render_frame", 0, 0])
		out.append(["use_item", answer])
	elif answer == -2:
		out.append(["game_exit", 2])
	elif answer == -3:
		out.append(["save_loaded_fixup"])
		out.append(["level_enter_anew", b0, b0, b0, b3, b4, 0xFF])
	out.append(["clear_movement_state"])
	return out


# sub_800305d8 in the port's frame: use_and_menu's calls on the two words, made
# on the port's nodes -- object_interact is loot.gd's (its walk KFInteract's,
# the doors among the rest), and the menu menu.gd's (pause, which runs
# pause_calls and, once the menu answers, menu_answered).
# @port engine -- use_and_menu's calls acted out on the port's nodes
func _use_and_menu(used := false) -> void:
	if KFPad.binding.is_empty():
		KFPad.apply()
	for c in use_and_menu(pstate, buttons_now, buttons_prev, 0 if used else int(KFPad.binding[KFPad.USE]),
			int(KFPad.binding[KFPad.MENU_SLOT]), int(wstate["clock"])):
		match str(c[0]):
			"object_interact":
				var n := get_node_or_null("../Loot")
				if n != null and n.has_method("use"):
					n.use()
				# the menu's test after it, on the word as it is by then: a
				# conversation and a thing taken mask the menu's button away
				# (clear_movement), a sign leaves it
				if KFGame.modal and _holds():
					menu_due = true
				else:
					_use_and_menu(true)
				return
			"pause":
				var cr := get_node_or_null("../Crossing")
				if cr != null and cr.has_method("stand_first") and cr.stand_first():
					bare_frame()
					menu_due = true          # once the level that is on its way stands (0x8003069c), whose world opens it
					return
				var m := get_node_or_null("../UI/Menu")
				if m != null and m.has_method("pause"):
					m.pause()


# @port helper -- an angle, 0x1000 to the turn, as -0x800..0x7ff
static func _signed(a: int) -> int:
	a &= 0xFFF
	return a - 0x1000 if a >= 0x800 else a


# 0x8002f298, the tail of player_vertical: the phase walks forward by the
# magnitude of the step and the lift is three quarters of |sin| shifted down by
# five, so it peaks at 96 units and never goes negative. Grounded only: in the
# air (.L29) every path goes past it and the bob stays as it is -- the port
# had it 0 there, read without the branch, which wiped what _dying adds to it
# while the player is thrown -- and with OPTION 2's walking effect off
# (0x801b25e0) it is 0 (.L31).
# @orig game:0x8002f270 player_vertical+0x510  status:verified -- .L29, the state and the walking effect tested before the bob: player_move_cases' heights (tools/routines.py, 480 of 480)
# @orig game:0x8002f298 player_bob  status:verified -- a label inside player_vertical, not a routine of its own: the same check
func _bob(mag: int) -> void:
	if vstate != 0:
		return
	if int(KFGame.display[3]) == 0:
		bob = 0
		return
	bob_phase = (bob_phase + mag) & 0xFFF
	var v := coll.game_sin(bob_phase) >> BOB_SHIFT
	if v < 0:
		v = -v
	bob = v - (v >> 2)


# player_vertical_pre (0x8002ecbc), first in each of player_vertical's
# moving states -- 0x10, 0x20 and 0x40: falling at 0x190 or more with the
# surface collide_surface found where the player stands (0x8002ed98) more
# than 0x5000 below -- 100000, none, among it -- player_throw(0) and
# 0x801b25ed 1: a fall too deep to live, whatever the HP. player_move asks
# the same of a throw (_push).
# @orig game:0x8002ecbc player_vertical_pre  status:verified -- tools/against.py, 420 of 420 cases of the game's own over every snapshot, the velocity and the depth about their bounds, the state 0x11 among them; the self-test this to it
func _vertical_pre(surf: int) -> void:
	if vvel >= 0x190 and surf - gy > 0x5000:
		_throw(null)
		fell = 1


# @port engine -- landing_sound asked of the port's sound
func _landed(v: int) -> void:
	KFAudio.get_audio().landing(v)


# player_vertical (0x8002ed60). The horizontal is the caller's; this is the
# height, and the state machine that owns it. Every branch here was matched
# against the instruction the game actually took -- see tools/movement.py bp15.
# The height's step goes to 0x801b2602 (`step.y`): 0 (0x8002eda0), or the
# velocity before this frame's pull in the rise, the short drop and a clear
# frame of the fall.
# Until 2026-12-25 a fall or a rise begun out of a landing's recoil kept its
# crouch and its nod, which the game clears, so the eye stayed low until the
# next landing; and the landing's own frame asked the floor anew.
# @orig game:0x8002ed60 player_vertical  status:verified -- whole: tools/routines.py player_move_cases, 480 of 480 frames of the game's own on eight levels, their objects and strewn creatures in the way, its own queries; the self-test (the height, the step's y, the state, the velocity, the crouch, the nod, the bob, the sound's speed, the damage and a throw); and 48 of 48 of the game's own height stores, tools/movement.py bp15
func _move(dx: int, dz: int) -> void:
	gx += dx
	gz += dz
	step.y = 0                                        # 0x8002eda0; the falls' velocity below
	var landed := false

	if vstate == 0x20:                                # 0x8002ee50, rising
		var surf20 := coll.surface(gx, gy, gz)
		_vertical_pre(surf20)
		last_surface = surf20
		var ry := gy + vvel
		if not (surf20 < ry and vvel < 0):
			if surf20 < gy:
				ry = surf20
			vstate = 0
		gy = ry
		step.y = vvel
		vvel += V_ACCEL_RISE
		return

	if vstate == 0x10:                                # 0x8002edf4, a short drop
		var surf10 := coll.surface(gx, gy, gz)
		_vertical_pre(surf10)
		last_surface = surf10
		var ny := gy + vvel
		if surf10 + V_LAND_SLACK < ny:
			gy = surf10
			vstate = 0
		else:
			gy = ny
		step.y = vvel
		vvel += V_ACCEL_SHORT
		return

	if vstate == 0x40:                                # 0x8002eec8, a real fall
		_vertical_pre(coll.surface(gx, gy, gz))       # collide_surface's, at 0x8002ed98
		var fy := gy + vvel
		var q40 := _query31(gx, fy, gz)               # the player's 0x31: tiles, creatures, objects
		last_surface = int(q40["floor"])
		if int(q40["mask"]) == 0:
			gy = fy
			step.y = vvel
			vvel = coll._s16(vvel + V_ACCEL_LONG)
			dip = vvel >> 1                           # 0x8002ef30, the view nods
			return
		if vvel < 0:
			vvel = 0                                  # into a ceiling: stopped
			return
		_landed(vvel)                                 # 0x8002ef60
		if vvel >= FALL_HURTS:                        # 0x8002efc0
			_apply_damage(fall_damage(vvel), false, Vector3i.ZERO, 0)
		if int(q40["mask"]) & KFCollision.FLOOR_BIT:  # 0x8002efc8: onto the floor
			gy = last_surface if vvel < V_SQUASH else last_surface - (vvel >> 1)
		else:
			# 0x8002f008: onto a creature or an object -- its top, one above,
			# if the player fits there; else where the fall stopped
			var oi := int(q40.get("object", -1))    # the slot (object_collide)
			var tg := collide_target(_creature_at(gx, fy, gz), oi)
			if not tg.is_empty():
				var ty := int(tg[1]) - int(tg[4]) - 1
				var q41 := _query31(gx, ty, gz)
				last_surface = int(q41["floor"])
				if int(q41["mask"]) == 0:
					gy = ty
		landed = true
		crouch = 1                                    # 0x8002f058
		vstate = 0x50                                 # and into 0x50 now

	# 0x50 is the landing recoil and owns no height (0x8002f068): the crouch
	# takes a quarter of the velocity while it is positive, the velocity loses
	# 0x12c, the nod gains 0xa while the velocity is positive and loses 0x1e
	# after, and both spent ends it. Then state 0's code, below -- the landing
	# frame too: tools/knock.py, 2 of 2 recorded landings.
	if vstate == 0x50:
		if crouch > 0:
			crouch = coll._s16(crouch + (vvel >> 2))
		vvel = coll._s16(vvel - V_RECOIL)
		if dip > 0:
			dip = coll._s16(dip + (0xA if vvel > 0 else -0x1E))
		if crouch <= 0 and dip <= 0:
			vstate = 0
			vvel = 0
			crouch = 0
			dip = 0

	# 0x8002f120, grounded: against collision_surface as the last query left
	# it -- the frame of a landing that is the fall's own, not the one under
	# the player where the landing put them
	var surf: int = last_surface if landed else coll.surface(gx, gy, gz)
	last_surface = surf
	var d := surf - gy                                # over a cell with no floor too: 100000, and a fall
	if d < 0:                                         # the ground is above
		if d < -0x400:
			vstate = 0x20
			vvel = V_LAUNCH if speed_mag < 0xC9 else V_LAUNCH_FAST   # 0x8002f1a4
			crouch = 0                                # 0x8002f264: off the ground, the last landing is over
			dip = 0
		elif d < -0x200:
			gy -= 0x200
		elif d < -0x100:
			gy -= 0x100
		elif d < -0x80:
			gy -= 0x80
		else:
			gy = surf                                 # placed, not eased
	elif d > 0:                                       # the ground is below
		if int(_query31(gx, gy + 1, gz)["mask"]) != 0:
			return                                    # 0x8002f1e0: something under us -- a creature or an object too
		if d < 0x81:
			gy = surf
		elif d < 0x101:
			gy += 0x80
		elif d < 0x201:
			gy += 0x100
		else:
			vstate = 0x10 if d < 0x401 else 0x40
			vvel = V_START
			crouch = 0
			dip = 0
