#!/usr/bin/env python3
"""The world's whole frame, sequence after sequence: game_main's loop, the
game's own, against the port's.

    python3 tools/worldframe.py                              level 0's sequences, and what they went through
    python3 tools/worldframe.py --export DIR [LEVEL ...]     worldframes.json, for godot/framecheck.gd
                                [--seed N] [--sequences N] [--frames N]
                                [--only fight|caster|maker|blade|spell|talk|scene|use|item|creature|object|signal|menu|pace|cross|bow|spin|through|away|load|save|start]

tools/playframe.py runs the player's frame with no creature awake,
tools/actorframe.py the creatures' about a player on a path, and
tools/objectframe.py the objects' about one who stands. This runs what
game_main's loop runs (0x80014f24), in its order: light_table_reset,
object_interpreter, player_controller, actor_tick_driver, effect_driver,
level_overlay_tick, cutscene_step and light_table_step, over a level the
game's own loader, actor_table_build and entry 5 made, FRAMES frames at a
time. The player -- strewn as playframe's, a weapon in the hand and spells on
the buttons -- is put down by a creature, before an object USE has an arm for,
by an object with an arm or anywhere, or by one who talks, and a scripted pad walks, turns, strikes,
casts, shoots, runs and presses USE; what they strike dies and drops, what strikes
them does what it does.

Stood in for: rand (the port's rule from a seed), the sound chip (sound_play,
its words kept), PadRead, and
the menus -- the save's, a shop's, the sage's, the inn's and the smith's are
cancelled as they come up (MENUS), the pause menu answered with a thing or a
spell (pause), where a thing taken, a page, a fountain or a conversation runs
whole inside its own frame, and a scene's movie and fades are nothing; and a
sequence ends where the
level's code asks for a warp or another level. level_load is not called,
nothing being asked of it but by a crossing walked through (--only through),
whose reads are in as many frames later as they were in the recordings. The models are the disc's, given to model_ptr as they
are asked for (_models), so the strikes' and the volleys' vertices are the
game's own.

With --only menu, and in the last four sequences of a level when nothing is
asked for by --only, the menus are not stood in for but run whole on words of
their own (tools/menuframe.py); with --only pace, and in one sequence more of
each level, over buttons held and let go, the pad's own three routines let run
and every look they take at it kept with its blank; with --only load and save the card's menus
too, over a card of the sequence's own.

A sequence carries what the port is given -- the player's block, the pack,
the table as it comes in -- and after every frame the bytes that changed in
the player's block, the object table, the creatures', the effects', the story
flags and the pack.

And after every frame the picture: camera_pose, view_pose_set,
view_table_build and render_walk, the game's own, run too (_drawing), what
they ask to be drawn, by whom and with what words, kept with how far each
model reaches as it is posed (_extent). So is every sound the frame asks for,
in order -- what sound_play_3d and sound_play are handed -- and the listener
audio_listener_set leaves; vblank_count goes four on a frame.
"""
import functools
import hashlib
import json
import os
import random
import struct
import sys
from concurrent.futures import ProcessPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import against                                                       # noqa: E402
import ai                                                            # noqa: E402
import anim                                                          # noqa: E402
import crossing                                                      # noqa: E402
import effects                                                       # noqa: E402
import gpuframe                                                      # noqa: E402
import memcard                                                       # noqa: E402
import menuframe                                                     # noqa: E402
import mips                                                          # noqa: E402
import mipsrun                                                       # noqa: E402
import movement                                                      # noqa: E402
import objectframe as O                                              # noqa: E402
import playframe as P                                                # noqa: E402
import objload                                                       # noqa: E402
import routines as R                                                 # noqa: E402
import tmd                                                           # noqa: E402
from menuframe import DOWN, UP                                       # noqa: E402
from tarc import TArc                                                # noqa: E402

LEVELS = (0,)
SEED, SEQUENCES, FRAMES, MENU_SEQUENCES = 0x3F1, 8, 60, 4
LOOP = (0x800341E8, 0x80034180, O.INTERPRETER, P.PLAYER_CONTROLLER, 0x80052E5C, 0x8005BC50, None,
        0x8005EB20, 0x80061940, 0x80034300)
SPAWN_ANYWHERE, ACTOR_FRAMES = 0x801B24F2, 0x8018FACC
MODEL_TABLE, MODEL_PTR, HEAP, HEAP_END = 0x801A92B0, 0x800405E8, 0x80120000, 0x8014D000
FLAT, FLAT_END = HEAP_END, 0x8014F000          # and past the models the packets of what render_frame draws flat
SOUND_PLAY, SOUND_PLAY_3D, OBJECT_SOUND, UI_SOUND, LISTENER = 0x80015790, 0x80015410, 0x8004482C, 0x8002792C, 0x800156BC
HEARS, VBLANK = 0x801B0A10, 0x801C12E8            # the listener, and vblank_count
LEVEL_LOAD, IN_HAND = 0x80018358, 0x8018FAD8
CUTSCENE_STEP, GRID_READ = 0x80061940, 7       # game_main's call after level_load's; and the frames between the trigger's and the grid's, as recorded
PACK = O.PACK
MENU_INN = 0x8002200C
MENUS = {0x80021114: 0, 0x80021AAC: -1, 0x80021D94: -1}   # a shop's, the sage's, the smith's, and what each answers cancelled
GIVE, LOAD_ENTRY = 0x8005DB30, 0x800441D4      # run whole
HEARD, HEARD_SIZE, TALKERS, LINES = 0x801983A8, 0x5A0, 0x80198468, 0x80198588      # seq_index, the talkers' table and seq_state, a byte a line
FLASH, RENDER_FRAME, POSE_CACHE_FLUSH, UPLOADS = 0x8005D948, 0x800422B8, 0x800438E0, (0x80018CD0, 0x80015A48, 0x80019538)
EXP, EXP_NEXT = 0x801B24E4, 0x801B24E8
BUTTONS = 0x801B265C
DRIVER, NOBODYS = 0x8005BC50, 0x13572468           # the effects' own pass, and a word nothing writes
LOW_WORDS = [mipsrun.STACK - 0x2E0 + o for o in (0x28, 0x50, 0x54)]        # effect_tick's frame's words the walking reaches
EFFECT_TICK, TICK_STACK, WALL = 0x800568BC, 0x2B8, 0x170      # its frame, and where in it a fire wall's offset is left
DROP_COUNTS = 0x8019839A             # how many the three rings of made things have had
ENTITY_TABLE = 0x8018C7E8
ONLY = {"cross": 0.7, "menu": 0.4, "fight": 0, "spell": 0, "talk": 0.4, "scene": 0.4, "use": 0.5, "item": 0.5, "creature": 0.7, "object": 0.9, "signal": 0.9, "bow": 0, "spin": 0.7,
        "caster": 0, "maker": 0, "blade": 0, "through": 0.99, "away": 0.99, "load": 0.99, "save": 0.5, "start": 0.5}   # _job's ways to begin
ANSWER = O.CLASSES + (0x0D, 0x0E, 0x12, 0x16)      # objectframe's, a sign, a save point, the fountains
PAUSE_MENU, MENU, ITEM_CONSUME, CAST_SPELL, ITEM_B, WISE = 0x8001A774, 5, 0x8001B254, 0x8002DEEC, 0x801B25AD, 0x801B2530
SIGNALLED = {**dict.fromkeys((0, 1, 2, 3, 4, 5, 0x1B, 0x54, 0x5F, 0x17, 0x53, 0x6, 0x7, 0x18, 0x1A), 0x38), 0x58: 0x39, 0x56: 0x3A, 0x51: 0x3D,
             0x52: 0x3F, 0x55: 0x3F, 0x5A: 0x3F}       # object_signal's, by opcode where the group's number stands; and some that only stand by
OBJECT_SIGNAL = 0x800463BC
BLADES, UNLOCKED = (2, 8, 9, 11, 12, 13, 14, 15, 16, 17, 23, 0x21), (0x801BA9AF, 0x801BA9B5)       # the weapons with a spell and the flame rod, flags 39 and 45
EQUIPPED, WEAPON_TABLE, WEAPON_METER, MAGIC_METER, STRENGTH, SKILLS = 0x801B25AF, 0x801D37A4, 0x801B2502, 0x801B2506, 0x801B2516, 0x801B2518
PAUSE_SCREEN, PAUSE = 0x8001A634, 13
THINGS, SPELL_USED, PLACES = range(0x65, 0x96), 0x1000, 0x96     # what USE ITEM hands on, a spell's mark, Ichrius' key's places
WANTED = {4: ((0x7B, 141),), 6: ((0x80, 0x5B), (0x80, 0x53)), 8: ((0x81, 0x34),), 17: ((0x8F, 0xB),)}   # the thing a level's own code wants, and before what
ENDING = 0x65                        # the flag level_overlay_tick begins the finale on
TOLD = (0, 0, 0.1, 0.4, 0.8)          # how many of the story's flags are up as the level comes in
BUSY, PENDING = 0x8018FAD4, 0x8018FAE4        # level_change_busy, and the block asked for, its first byte the level's grid
STR_PLAY, CLEAR_MOVEMENT, CUT_NUMBER, CUT_RECORD = 0x80060D20, 0x8002B6F0, 0x801E8260, 0x801E825C
MOVIES = 0x10                        # a scene's record below it names its movie, the inns' a dream by rand
CUTSCENE_RESET, SCENE_OP, PAD_OP, GOLD, INN_PRICE = 0x80061918, 0xE4, 0xEB, 0x801B2534, 150
# res_wait, MoveImage, DrawSync, SsSetMVol, SsSeqPause, SsSeqReplay and screen_capture: the frames and the sound of a scene or a teleport
FADE_FRAMES, SCREEN = 0x80046C00, 0x801AEAFA        # screen_fade's mode and three colours
SCENERY = (0x80019AB4, 0x80079E90, 0x80079BA0, 0x800699D8, 0x8007311C, 0x80067ACC, 0x8003DAEC)
HOME = {0x82: 4, 0x83: 17, 0x84: 5, **{PLACES + i: i for i in range(12)}}      # the things that take the player to a level, and which
PEDESTALS = {0x101: 0x8D, 0x102: 0x88, 0x13F: 0x86, 0x140: 0x85}      # their types, and the key each holds
FACED = 0x140                        # the one that asks to be faced
NO_WEAPON = (18, 19, 25, 26)         # ids the disc has no model for, and no level a thing of
GRID, GRID_SIZE = 0x801D4464, 64000  # level_grid: 80 x 80 cells of ten bytes
TELEPORT_OP = 0xE8
READ_ENTRY, LEVELS_ARCHIVE = 0x80019D48, 4     # read_archive_entry, and FDAT.T's number
LOAD_STANDS = (0x80043894, 0x80019518, 0x80018C60, 0x80019E48, 0x80015CE0, 0x8001947C, 0x80019474, 0x800677E8, 0x80071F9C,
               0x80072CE8, 0x80015240)      # what level_load frees, sends to VRAM and asks of the sound
SPELLS = 0x801B77EC                  # spell_table: 96 records of 24, +0 whether it is learned
FROM = (0, 1, 3, 4, 6, 9, 13, 18, 22)      # levels a fight comes from
SAVED_ON = tuple(k for k in range(28) if k not in (20, 21))
KEPT_AT = {2: (10, 38, 4, 5), 7: (0x3E, 0, 9, 0xC)}      # menu_use_item's two places: the lake's four things, and Ichrius' key by its pedestal
MINUTES, GUIDE_TABLE, UNREAD = 0x801B2588, 0x80081780, ((0x801B2522, 2), (0x801B2514, 2), (0x801B24F1, 1))      # play_minutes, the guide's 150 bytes, and what a save carries for nobody
MENU_SAVE, SERIALISE, SAVE, SAVE_SIZE = 0x8002008C, 0x8005F7BC, 0x801F0000, 0x5C00
GAME_MAIN, GAME_LOOP = 0x80014BD4, 0x80014F24      # game_main and its loop
READ_ENTRY_B = 0x8001A154
START_STANDS = (0x8001A438, 0x8003C9DC, 0x8001509C, 0x8001A34C, 0x80018C60, 0x80015CE0, 0x80073204, 0x800699D8, 0x80027F2C,
                0x80079310, 0x800795C0, 0x8007311C, 0x8007910C, 0x80079B04, 0x80079700, 0x80079970, 0x80074C68, 0x8007E3C8, 0x8007E488,
                0x8007A274, 0x8007A178, 0x80043828)      # the timers, the card up, the sound, the archives, VRAM, the banks, the pad and the graphics library
CARDS, SAVE_POINT = ("load", "save"), 0x0E      # the ways that run the card's menus, and a save point's class
MARK_SEEN, BLOCK_ZERO, MAP_SEEN, WALKED, LEVEL_STATE_WRITE, HP, BOW_MODEL = 0x8001BEA8, 0x80018FBC, 0x801B56CC, 0x801B594C, 0x8005EFD4, 0x801B24FC, 0x801B2598
DYING, DEATH_FRAMES, CRYSTAL = 0x11, 0x801B261E, 107      # player_state, its clock, and the thing that brings the player back
AWAY = ("through", "away", "load", "save", "start")           # the ways to begin that go on on another level
WARPED = 7                           # player_state while a pad or a scene has the player
PAGE_STANDS = (0x8001A154, 0x80043B38, 0x80079D34, 0x80079E2C, 0x80079DC8, 0x80079BA0, 0x80079E90) + (0x80035700, 0x80019614, 0x80043940)      # a page's read, its pictures into VRAM and out, and the frame's end
CAMERA_POSE, DRAW_TILE, DRAW_HELD, DRAW_SLOTS = 0x8002B330, 0x8003BB04, 0x8003DF50, 0x80199158
FRAME_END = (0x80035700, 0x80019614, 0x80043940)       # frame_end_3d, frame_limit and resource_sweep
WEAPON, SWING, PHASE = 0x801B25AF, 0x801B25A4, 0x801B25AE
LOOKS = (0x801B25DD, 0x801B25DE, 0x801B25E1)           # hud_style, compass_style and the brightness
SCROLLED = 0x801AEB20                # the water's row, texture_scroll_step's first record
BANNER, BANNERS, COMPASS, BALL_SPEED = 0x801AEAED, 0x80081928, (0x80081C3A, 0x80081C5E), mipsrun.GP + 0xD8
DRAWS = {0x8003E34C: 0, 0x8003F304: 1}      # draw_model_plain and draw_model_lit, which take the same words
DRAW_AT_EYE, MODELS_KEEP, BANKS_KEEP, MARKS = 0x800400AC, 0x800409C8, 0x800408D0, 0x270      # the last the banks' marks, in the scratchpad
AGAINST = {0x801AEB4C: 0, 0x8007E4C4: 1, 0x801AEC0C: 2, 0: 3}      # view_matrix, identity_matrix, hand_matrix, none
SPANS = ((1, 0, 0), (0, 1, 0), (0, 0, 1), (1, 1, 1), (1, 1, -1), (1, -1, 1), (-1, 1, 1))
PROPS, PROP_STRIDE, PROPS_INIT, PROPS_CLOCK = 0x80182968, 24, 0x80043A08, 0x80182964
VIEW_ANGLES, VIEW_TABLE, SKY_ON = 0x801AEC5C, 0x801AEC84, 0x801AEAEA      # zone_view_byte just before the last
SKY_KEPT = 0x8018FAF4                          # where the last sky drawn lies kept, 0 for none
WATCHED = {"player": (P.BLOCK, P.BLOCK_END - P.BLOCK), "objects": (O.TABLE, O.STRIDE * O.COUNT),
           "actors": (R.ACTOR_TABLE, R.ACTOR_STRIDE * 200), "effects": (effects.SLOTS, effects.STRIDE * effects.COUNT),
           "flags": (O.FLAGS, 0x100), "things": (PACK, 300)}
LOOK = {"look": (0x801AEEFC, 64 * 108)}        # tile_look, the light every class has this frame
LIT_FROM = (0x80081C8C, 64 * 48)               # light_table_source, which the levels' own code moves and the next frame reads
LISTENED = {"heard": (HEARD, HEARD_SIZE)}


def _models(lv, cpu):
    """model_ptr's answers: the resident bank's as they stand, a creature's
    (0x80 and on) and an object's (0x100 and on) off the disc."""
    at = [HEAP]
    where = {}                                    # a model: where it lies and where it ends

    def model_ptr(c):
        m = c.r[4] & 0xFFFF
        if m >= 0x80 and m not in where:
            raw = anim.load(m - 0x80).raw         # model_of_type has the level's bank in it already
            if at[0] + len(raw) >= HEAP_END:      # full: round again, over the ones read longest ago
                at[0] = HEAP
            lo, hi = at[0], at[0] + len(raw)
            for k in [k for k, (a, b) in where.items() if a < hi and lo < b]:
                del where[k]
            where[m] = lo, hi
            c.ram[lo & 0x1FFFFF:(lo & 0x1FFFFF) + len(raw)] = raw
            at[0] = hi + 3 & ~3
        if m >= 0x80 and where[m][1] > HEAP_END:  # level 27's last one is longer than that: its end over the draw buffers, which a menu's frames fill
            lo, hi = (a & 0x1FFFFF for a in where[m])
            raw = anim.load(m - 0x80).raw
            if c.ram[lo:hi] != raw:
                c.ram[lo:hi] = raw
        c.wr(c.r[5], 4, where[m][0] if m >= 0x80 else c.rd(MODEL_TABLE + 4 * m, 4))
        return 0
    model_ptr.forget = lambda: (where.clear(), at.__setitem__(0, HEAP))      # another level's come
    return model_ptr


def _says(cpu, a):
    """Whether the creature at a has a conversation, as script_interpreter looks."""
    if cpu.rd(a, 1) in (0xFF, 3, 4):
        return False
    at = cpu.rd(ENTITY_TABLE + 120 * cpu.rd(a + 2, 1) + 0x38, 4)
    return at >> 24 == 0x80 and cpu.rd(at, 1) == 0x70


def _at_them(cpu, bind, rg, magic=False, bow=False):
    """A frame's word for a player after the nearest creature that is up:
    turned to it, walked at it, and ATTACK or ACTION tapped once it is near --
    ACTION alone, and from further off, for one who casts, and ATTACK drawn
    out and let go for one with a bow."""
    x, z, face = R.s32(cpu.rd(R.PLAYER_POS, 4)), R.s32(cpu.rd(R.PLAYER_POS + 8, 4)), cpu.rd(0x801B2612, 2)
    near = None
    for k in range(200):
        a = R.ACTOR_TABLE + R.ACTOR_STRIDE * k
        if cpu.rd(a, 1) == 0xFF or cpu.rd(a + 9, 1) != 1 or cpu.rd(a + 0xE, 1) == 3:
            continue
        dx, dz = R.s32(R.s32(cpu.rd(a + 0x2C, 4)) - x), R.s32(R.s32(cpu.rd(a + 0x34, 4)) - z)
        d = max(abs(dx), abs(dz)) - cpu.rd(a + 0x1C, 2)
        if near is None or d < near[0]:
            near = d, dx, dz
    if near is None or near[0] > 0x4000:
        return bind[P.FORWARD]
    off = (movement.vec_angle(near[1], near[2]) - face) & 0xFFF
    w = 0
    if 0x60 < off < 0xFA0:
        w |= bind[P.RIGHT if off < 0x800 else P.LEFT]
    if near[0] > 0x500 and (off < 0x300 or off > 0xD00):
        w |= bind[P.FORWARD]
    if bow:
        return w & ~bind[P.FORWARD] | bind[P.ATTACK] * (rg.random() < 0.93)
    if rg.random() < (0.5 if near[0] < (0x2000 if magic else 0x900) else 0.12):
        w |= bind[P.ACTION if magic else rg.choice((P.ATTACK, P.ATTACK, P.ACTION))]
    return w


def _throws(cpu, kind):
    """Whether a kind of the level has a volley (opcode 0x19) among its behaviours."""
    for i in range(16):
        at = cpu.rd(ENTITY_TABLE + 120 * kind + 0x38 + 4 * i, 4)
        if not at:
            return False
        if cpu.rd(at, 1) == 0x19:
            return True
    return False


def _makers(cpu, lv, kind, rg):
    """The volleys of `kind` given arm 0x76 of actor_animation_effects, which
    no record on the disc has: a creature made of the kind the list's fourth
    word names, one of the level's that hangs on no other. What the port is
    to lay in its own: [the kind, the behaviour, its bytes]."""
    import ai
    doc = ai.kinds_doc(lv)["kinds"]
    placed = {cpu.rd(R.ACTOR_TABLE + R.ACTOR_STRIDE * k + 1, 1) for k in range(190) if cpu.rd(R.ACTOR_TABLE + R.ACTOR_STRIDE * k, 1) != 0xFF}
    made = [int(k) for k in doc if not cpu.rd(ENTITY_TABLE + 120 * int(k) + 0x34, 4) & 0x10
            and cpu.rd(ENTITY_TABLE + 120 * int(k), 1) in placed]              # the port has the models of those the level places
    out, at = [], ENTITY_TABLE + 0x32C0         # what level_load copies, whose end no level's records reach
    for i, raw in enumerate(doc[str(kind)]["behaviours"]):
        if raw[0] == 0x19 and made:            # a record of its own: the lists stand one against the next
            raw, at = list(raw[:0x22]), at - 0x40
            raw[0xC] = 0x76
            raw[0x1A:0x22] = struct.pack("<4H", raw[0x1A] | raw[0x1B] << 8 if raw[0x1B] < 0x80 else 0, 0x8000, 0, rg.choice(made))
            for j, v in enumerate(raw):
                cpu.wr(at + j, 1, v)
            cpu.wr(ENTITY_TABLE + 120 * kind + 0x38 + 4 * i, 4, at)
            out.append([kind, i, raw])
    return out


def _with_blade(cpu, bind, rg):
    """The pad's words, without end, of one who casts by the weapon: ATTACK
    and ACTION held once the swing is in the window the weapon's record has
    for it (now and then out of it), or the three buttons one after another,
    ACTION now and then held on; then a few steps."""
    a, b, c = bind[P.USE], bind[P.ATTACK], bind[P.ACTION]
    yield from [0] * rg.randrange(9, 14)       # equip_weapon's pause, ten frames without a swing
    while True:
        r = WEAPON_TABLE + 68 * cpu.rd(EQUIPPED, 1)
        if rg.random() < (0.5 if cpu.rd(r + 4, 1) != 0xFF else 0.95) and cpu.rd(r + 3, 1) != 0xFF:
            rate, lo, hi = max(cpu.rd(r + 0x1C, 2), 1), cpu.rd(r + 0x20, 2), cpu.rd(r + 0x22, 2)
            at = rg.randint(-(-lo // rate) - 1, max(hi // rate, -(-lo // rate)) - 1) + (rg.choice((-1, 1, 2)) if rg.random() < 0.25 else 0)
            words = [b] + [0] * max(at - 1, 1) + [c] * rg.randrange(1, 16)
        else:
            words = [a] * rg.randrange(1, 3) + [0] * rg.randrange(4) + [b] * rg.randrange(1, 3) + [0] * rg.randrange(4) \
                + [c] * rg.choice((1, 2, 3, 12, 25))
        words += [0] * rg.randrange(4, 26)
        words += [bind[rg.choice((P.FORWARD, P.BACK, P.LEFT, P.RIGHT))]] * rg.randrange(8)
        yield from words


def _before_them(w, bind, rg):
    """A frame's word for a player who stays in a caster's reach: the
    script's, seldom forward or back, a step aside now and then."""
    w &= ~(bind[P.FORWARD] | bind[P.BACK] | bind[P.LEFT] | bind[P.RIGHT] | bind[P.USE])
    return w | (bind[rg.choice((P.STRAFE_L, P.STRAFE_R, P.BACK, P.FORWARD))] if rg.random() < 0.2 else 0)


class Ends(Exception):
    """The frame under way leaves the level."""


def _seen(cpu, k):
    a, n = (WATCHED | LISTENED | LOOK)[k]
    return bytes(cpu.ram[a & 0x1FFFFF:(a & 0x1FFFFF) + n])


def _grid(cpu):
    return bytes(cpu.ram[GRID & 0x1FFFFF:(GRID & 0x1FFFFF) + GRID_SIZE])


def _entry_read(cpu, lv):
    """The load buffer as the level's own reads leave it: the end of entry 3n
    past entry 3n + 1, up to the weapons' table, which view_table_build takes
    for cells above the grid's first row (tools/view.py edges)."""
    arc, at = TArc(objload.FDAT), mipsrun.FDAT_BUFFER & 0x1FFFFF
    raw, over, end = arc.raw(3 * lv), len(arc.raw(3 * lv + 1)), 0x1D37A4
    cpu.ram[at + over:end] = bytes(raw[over:]) + bytes(end - at - len(raw))


def _changed(was, now):
    """[index, byte, ...] of what differs, a chunk alike passed over."""
    if was == now:
        return []
    return [v for o in range(0, len(now), 256) if now[o:o + 256] != was[o:o + 256]
            for i in range(o, min(o + 256, len(now))) if now[i] != was[i] for v in (i, now[i])]


@functools.lru_cache(None)
def _model(m):
    """Model m of model_table -- the resident bank's, or MO.T's and MOF.T's
    from 0x80 -- and, for each object of it, the vertices its faces have and
    the triangles, each as its points go round."""
    mo = anim.load_bank(m) if m < 0x80 else anim.load(m - 0x80)
    data, used, tris = mo.raw[mo.tmd:], [], []
    for i in range(struct.unpack_from("<I", data, 8)[0]):
        o = tmd.Obj(data, struct.unpack_from("<7i", data, tmd.HDR + 28 * i))
        prims = [p for p in o.prims if p.tex and len(set(p.verts)) >= 3 and max(p.verts) < o.nv]      # the walkers take no other
        faces = [f for p in prims for f in ((p.verts[:3], [p.verts[i] for i in (1, 3, 2)]) if p.quad else (p.verts[:3],))]
        used.append(sorted({v for f in faces if len(set(f)) == 3 for v in f}))
        tris.append(faces)
    return mo, used, anim.objects(mo), tris


@functools.lru_cache(4096)
def _extent(m, a, clock):
    """How far the model drawn at animation a and that clock goes along SPANS,
    the least and the most of each, over the vertices its faces have, how
    many triangles it is, and which way round they go: the sum of the three
    parts of each one's cross product, and of its volume from the origin."""
    mo, used, objs, tris = _model(m)
    k = a & 0x7F if a >= 0x80 else 0
    v = anim.vertices(mo, a, clock) if a < 0x80 and mo.nanim else objs[k] if k < len(objs) else []
    at = [v[i] for i in used[k]] if v else []
    along = [[sx * x + sy * y + sz * z for x, y, z in at] for sx, sy, sz in SPANS]
    way = [0, 0, 0, 0]
    for a, b, c in ([v[i] for i in f] for f in tris[k]) if at else ():
        p, q = [b[i] - a[i] for i in range(3)], [c[i] - a[i] for i in range(3)]
        n = (p[1] * q[2] - p[2] * q[1], p[2] * q[0] - p[0] * q[2], p[0] * q[1] - p[1] * q[0])
        way = [way[i] + n[i] for i in range(3)] + [way[3] + sum(x * y for x, y in zip(a, n))]
    return [f(n) for n in along for f in (min, max)] + [len(tris[k])] + way if at else []


def asked(c, how):
    """What draw_model_plain or draw_model_lit is called for, at its entry:
    [whose, the slot] and the words, with how far the model reaches."""
    at = [c.rd(c.r[29] + 0x10 + 4 * i, 4) for i in range(9)]
    place = [R.s32(c.rd(c.r[6] + 4 * i, 4)) for i in range(3)]
    turn = [c.rd(c.r[7] + 2 * i, 2) for i in range(3)]
    scale = [R.s16(c.rd(at[0] + 2 * i, 2)) for i in range(3)] if at[0] else [0x1000] * 3
    whose = next(((n, (at[1] - a) // k) for n, a, k in (("actor", R.ACTOR_TABLE, R.ACTOR_STRIDE), ("object", O.TABLE, O.STRIDE),
                  ("effect", effects.SLOTS, effects.STRIDE)) if a <= at[1] < a + 400 * k and at[1] - a < 0x8000), None)
    return whose or ("prop", (c.r[6] - PROPS) // PROP_STRIDE), [how, c.r[5] & 0xFFFF, c.r[4] & 0xFF] + place + turn + scale + [
        AGAINST[at[2]], at[3] & 0xFF, at[4] & 0xFFFF, at[5] & 0xFF, at[6] & 0xFFFF, at[7] & 0xFF, R.s32(at[8])] \
        + _extent(c.r[5] & 0xFFFF, at[3] & 0xFF, at[4] & 0xFFFF if at[3] & 0xFF < 0x80 else 0)


def seen_so(cpu, tiles, marks):
    """The view of the frame just drawn: its angles, the sky's switch and the
    zone's byte, view_table, the marks for the banks and the tiles."""
    at = VIEW_TABLE & 0x1FFFFF
    return [cpu.rd(VIEW_ANGLES + 2 * i, 2) for i in range(3)] + [cpu.rd(SKY_ON, 1), cpu.rd(SKY_ON - 1, 1), bytes(cpu.ram[at:at + 624]).hex()] + marks \
        + [[len(tiles), sum((t + 1) * (t % 977 + 1) for t in tiles) & 0x7FFFFFFF]]


def in_hand(cpu):
    """What draw_held_item draws, at its entry: the weapon, the swing's clock and the phase, or nothing."""
    clock = R.s16(cpu.rd(SWING, 2))
    return [] if clock == -1 else [cpu.rd(WEAPON, 1), clock, cpu.rd(PHASE, 1)]


def _drawing(cpu):
    """What game_main does after the frame's logic, the drawing itself stood
    in for: camera_pose and render_frame whole, but for the walkers of the
    terrain's and the models' faces, the GPU and the wait for the blank.
    Returns a function that runs them and answers every model asked to be
    drawn -- by [whose, the slot] the words draw_model_plain, draw_model_lit
    or draw_model_at_eye was handed -- the view, with the marks for the
    banks, and what is drawn flat, packet by packet: the hand, if it is up,
    the panel, the banner, the compass and what goes over the screen."""
    drawn, marks, tiles = {}, [], []

    def tile(c):
        tiles.append(c.r[4] - GRID)            # a cell's +0 or its +5
        return 0

    def words(c, how):
        whose, drawn_as = asked(c, how)
        drawn[whose] = drawn_as
        return 0

    def eye(c):
        drawn["sky", (c.r[6] - O.TABLE) // O.STRIDE] = [2, c.r[4] & 0xFFFF]
        return 0

    def keep(c):
        marks.append(bytes(c.scratch[MARKS:MARKS + c.r[7]]).hex())
        return 0
    def held(c):
        hand.append(in_hand(c))
        return 0

    def model(c):
        m = c.r[4] & 0xFFFF
        c.wr(c.r[5], 4, HEAP if m >= 0x80 else c.rd(MODEL_TABLE + 4 * m, 4))
        return 0
    hand = []
    for i in range(2):                          # the two buffers' packets past the models, which lie where the game has its own
        cpu.wr(DRAW_SLOTS + 12 * i, 4, FLAT)
        cpu.wr(DRAW_SLOTS + 12 * i + 4, 4, FLAT_END)
    mipsrun.geom(cpu)
    stands = {DRAW_HELD: held, mipsrun.CLEAR_OTAG_R: mipsrun.clear_otag_r, **{a: lambda c: 0 for a in FRAME_END},
              DRAW_TILE: tile, MODEL_PTR: model, DRAW_AT_EYE: eye, MODELS_KEEP: lambda c: 0, BANKS_KEEP: keep,
              **{a: (lambda c, how=how: words(c, how)) for a, how in DRAWS.items()}}

    def draw():
        keep = {a: cpu.hooks.get(a) for a in stands}
        lo = (mipsrun.STACK - 0x1000) & 0x1FFFFF
        stack = bytes(cpu.ram[lo:lo + 0x1000])                # what a frame leaves on it is the logic's own
        cpu.hooks.update(stands)
        drawn.clear()
        marks.clear()
        tiles.clear()
        hand.clear()
        whole = cpu.hooks.pop(RENDER_FRAME)
        cpu.call(CAMERA_POSE, mipsrun.STACK - 0x800, mipsrun.STACK - 0x7F0)
        cpu.call(LISTENER, mipsrun.STACK - 0x800, mipsrun.STACK - 0x7F0)
        cpu.call(RENDER_FRAME, mipsrun.STACK - 0x800, mipsrun.STACK - 0x7F0)
        cpu.hooks[RENDER_FRAME] = whole
        for a, fn in keep.items():
            if fn is None:
                del cpu.hooks[a]
            else:
                cpu.hooks[a] = fn
        cpu.ram[lo:lo + 0x1000] = stack
        return dict(drawn), seen_so(cpu, tiles, marks), hand + [[cpu.rd(COMPASS[1], 2), R.s32(cpu.rd(BALL_SPEED, 4)), cpu.rd(SCROLLED, 2)]] + _flat(cpu)
    return draw


def _flat(cpu):
    """The frame's packets in the order the GPU draws them: a sprite's depth,
    place, size, corner of the page, CLUT, page, rate and colour; a face's
    depth, points, corners, CLUT, page, whether it blends and its colours."""
    out = []
    for depth, p in gpuframe.frame(cpu.ram, cpu.ram[mipsrun.DRAW_BUFFER & 0x1FFFFF]):
        if p["kind"] == "sprite":
            out.append([depth] + [p[k] for k in ("x", "y", "w", "h", "u", "v", "clut", "tpage", "abr", "rgb")])
        else:
            out.append([depth, [v for t in p["pts"] for v in t], [v for t in p["uvs"] for v in t], p["clut"], p["tpage"],
                        int(p["semi"]), p.get("rgbs") or [p["rgb"]]])
    return out


def ear(cpu):
    """The listener: the eye, its cell layer and the view's angles."""
    return [R.s32(cpu.rd(HEARS + 4 * i, 4)) for i in range(3)] + [cpu.rd(HEARS + 0x10 + 2 * i, 2) for i in range(4)]


def given(cpu, lv, seed):
    """What the port is given of level `lv` as the machine has it, rand at `seed`."""
    was = {k: _seen(cpu, k) for k in WATCHED}
    return {"level": lv, "weapon": cpu.rd(EQUIPPED, 1), "anywhere": cpu.rd(SPAWN_ANYWHERE, 1), "seed": seed,
            "bind": [cpu.rd(P.BINDINGS + 2 * i, 2) for i in range(14)], "block": was["player"].hex(),
            "speaker": cpu.rd(against.SCRIPT_SPEAKER, 1),
            "drops": [cpu.rd(DROP_COUNTS + 2 * i, 2) for i in range(3)],
            "table": was["objects"].hex(), "actors": was["actors"].hex(), "effects": was["effects"].hex(), "flags": was["flags"].hex(),
            "pack": bytes(cpu.ram[PACK & 0x1FFFFF:][:300]).hex(), "grid": _grid(cpu), "kept": menuframe.kept(cpu), "look": _seen(cpu, "look").hex(),
            "guide": bytes(cpu.ram[GUIDE_TABLE & 0x1FFFFF:][:150]).hex(),
            "seen": bytes(cpu.ram[MAP_SEEN & 0x1FFFFF:][:0x280]).hex(),
            "source": bytes(cpu.ram[LIT_FROM[0] & 0x1FFFFF:][:LIT_FROM[1]]).hex(),
            "said": _seen(cpu, "heard").hex(), "spells": [cpu.rd(SPELLS + 24 * k, 1) for k in range(96)], "held": [], "frames": [],
            "vblank": cpu.rd(VBLANK, 4), "ear": ear(cpu),
            "props": [cpu.rd(PROPS_CLOCK, 4)] + [cpu.rd(PROPS + PROP_STRIDE * k + 5, 1) for k in range(128) if cpu.rd(PROPS + PROP_STRIDE * k, 2) != 0xFFFF]}


def _brought(cpu, rg, lv, seed):
    """A fight of some frames on another level, and the effects it ends with
    put here about the player as world_shift moves them (routines.py
    shift_cases): whole cells, 128s of height, the ones by something else as
    they are."""
    other = _job((rg.choice([k for k in FROM if k != lv]), seed, SEED, rg.randrange(8, 40), "spell"))
    slots, block = bytearray.fromhex(other["effects"]), bytearray.fromhex(other["block"])
    for f in other["frames"]:
        for t, ch in ((slots, f[5]), (block, f[2])):
            for i, v in zip(ch[::2], ch[1::2]):
                t[i] = v
    was = struct.unpack_from("<3i", block, R.PLAYER_POS - P.BLOCK)
    by = [(R.s32(cpu.rd(R.PLAYER_POS + 4 * i, 4)) >> k) - (was[i] >> k) << k for i, k in enumerate((11, 7, 11))]
    for k in range(effects.COUNT):
        o = effects.STRIDE * k
        if slots[o] != 0xFF and slots[o + 8] & 0xC != 0xC:
            for i in range(3):
                struct.pack_into("<i", slots, o + 0x18 + 4 * i, R.s32(struct.unpack_from("<i", slots, o + 0x18 + 4 * i)[0] + by[i]))
    at = effects.SLOTS & 0x1FFFFF
    cpu.ram[at:at + len(slots)] = slots


def _saved(cpu):
    """What save_write_slot has save_serialise write of the game as it stands."""
    keep, pc = list(cpu.r), cpu.pc
    cpu.ram[SAVE & 0x1FFFFF:(SAVE & 0x1FFFFF) + SAVE_SIZE] = bytes(SAVE_SIZE)
    cpu.r[29] -= 0x800
    cpu.call(SERIALISE, SAVE)
    cpu.r[:], cpu.pc = keep, pc
    return bytes(cpu.ram[SAVE & 0x1FFFFF:(SAVE & 0x1FFFFF) + SAVE_SIZE])


def _elsewhere(rg, lv, seed):
    """A save made after some frames on another level, or on this one: what
    object_interact's arm for a save point does before menu_save, and the save."""
    for _ in range(20):
        saved = []
        _job((lv if rg.random() < 0.2 else rg.choice(SAVED_ON), seed, rg.randrange(1 << 16), rg.randrange(8, 40), rg.choice((None, "use", "spell"))), saved)
        if saved:
            return saved[0]


def _card(rg, lv, seed, real):
    """A memory card: some saves of this game -- `real` and what is left of
    the time spoilt, short or with a sum that does not hold; or, with none
    real, any bytes, or with None no save at all -- their titles' numbers any, and other games' files, up
    to all fifteen blocks; now and then one not formatted. And what
    _card_info answers."""
    card, bios = mipsrun.CPU(bytearray(0x200000)), None
    bios = memcard.Bios(card, memcard.blank())
    kept, digits = [], [] if real is None else rg.sample("123456789", rg.randrange(0 if not real else 1, 6))
    title = bytes(mips.load("game").bytes(memcard.TITLE, 0x40)).split(b"\0")[0]
    for k, d in enumerate(digits):
        data = real[k % len(real)] if real else rg.randbytes(SAVE_SIZE)
        head = bytearray(b"SC\x13\x03" + title.ljust(0x3C, b"\0")) + bytes(0x240)
        for at, n in ((0x2C, 6), (0x3E, 2)):
            digit = rg.randrange(n)
            for j in range(n):
                head[at + 2 * j:at + 2 * j + 2] = b"\x81\x40" if j < digit else bytes((0x82, 0x4F + rg.randrange(10)))
        struct.pack_into("<I", head, memcard.SUM_AT, sum(data) + (rg.random() < 0.15) & 0xFFFFFFFF)
        whole = bytes(head).ljust(memcard.DATA_AT, b"\0") + data
        if rg.random() < 0.1:
            whole = whole[:memcard.BLOCK * rg.randrange(1, 3)]
        kept.append((memcard.NAME + d.encode(), whole))
    for k in range(rg.choice((0, 0, 1, 2, 5) if digits else (0, 5, 5))):      # with none of its own a full one still offers "new"
        kept.append((b"BISLPS-0%04d%d" % (rg.randrange(10000), k), rg.randbytes(memcard.BLOCK * rg.randrange(1, 5))))
    rg.shuffle(kept)
    for name, data in kept:                    # each made and written as a game makes its own
        blocks = len(data) // memcard.BLOCK
        memcard.put(card, 0x80100000, b"bu00:" + name + b"\0")
        memcard.put(card, 0x80110000, data)
        card.r[4], card.r[5] = 0x80100000, blocks << 16 | 0x200
        if bios.open(card) != 0xFFFFFFFF:
            card.r[5] = 2
            card.r[4], card.r[5], card.r[6] = bios.open(card), 0x80110000, len(data)
            bios.write(card)
    event = rg.choice((0, 0, 0, 0, 0, 1, 2, 3))
    return bytes(bios.image) if event not in (1, 3) and rg.random() < 0.85 else bytes(memcard.CARD_SIZE), event


def _job(job, saves=None):
    lv, n, seed, most, only = job
    pace, only = only == "pace", "menu" if only == "pace" else only      # the menus' pad by its blanks, menuframe.py's
    rg = random.Random((seed * 100 + lv) * 100 + n)
    cpu = mipsrun.level_cpu(lv)
    st = {"next": 1, "pad": 0, "held": [], "pages": [], "left": [], "menus": [], "wants": -1, "gone": False, "asked": [], "due": 0}

    def rand(_c):
        st["next"] = (st["next"] * 0x41C64E6D + 0x3039) & 0xFFFFFFFF
        return (st["next"] >> 16) & 0x7FFF
    cpu.hooks[R.RAND] = rand
    sounds = st["sounds"] = []                  # what the frame asks to hear, as sound_play_3d, sound_play and ui_sound are handed it

    def cue(c):
        sounds.append(["at", c.r[4]] + [R.s32(c.rd(c.r[5] + 4 * i, 4)) for i in range(3)]
                      + [R.s32(v) for v in (c.r[7], c.rd(c.r[29] + 0x10, 4), c.rd(c.r[29] + 0x14, 4))])
    cpu.watch[SOUND_PLAY_3D] = cue
    cpu.hooks.pop(OBJECT_SOUND, None)           # level_cpu's, for the loader
    cpu.hooks[SOUND_PLAY] = lambda c: sounds.append(["play"] + [R.s32(c.r[i]) for i in (4, 5, 6, 7)]) or 0
    cpu.hooks[UI_SOUND] = lambda c: sounds.append(["ui", c.r[4]]) or 0
    inside = [0]                                # the pad's reads since a thing's flight began, 0 outside one

    def pad(_c):
        if st["reading"]:
            words, read, *_ = st["reading"]
            read.append(words.pop(0) if words else 0x8000 * (len(read) % 2))
            return read[-1]
        if not inside[0]:
            return st["pad"]
        inside[0] += 1
        return st["use"] if inside[0] % 60 == 0 else 0

    def give(c):
        ra, inside[0] = c.r[31], 1
        st["held"].append("thing")

        def done(c2):
            inside[0] = 0
            del c2.watch[ra]
        c.watch[ra] = done
    cpu.hooks[mipsrun.PAD_READ] = pad
    cpu.watch[GIVE] = give
    st["reading"] = None                        # a page up: the words its pad gives, those read, the brightness of each frame

    for a in (POSE_CACHE_FLUSH,) + UPLOADS:
        cpu.hooks[a] = lambda c: 0

    def renders(c):
        """A frame a routine draws of its own: the panel's and the compass's style in it."""
        st["styles"] = [c.rd(LOOKS[0], 1), c.rd(LOOKS[1], 1)]
        if FLASH <= c.r[31] < FLASH + 0x140:       # one of a light's: the look and the screen's fade it is drawn under
            st["flashes"].append([hashlib.md5(_seen(c, "look")).hexdigest()] + [c.rd(SCREEN + i, 1) for i in range(4)])
        return 0
    st["flashes"] = []
    cpu.hooks[RENDER_FRAME] = renders

    def page(c):
        """load_entry, whole but for the reads and the GPU: the button that
        opened it still down for a while, up, and one that may be another,
        now and then pressed again as it fades out."""
        use, by = st["use"], lambda: rg.choice((st["use"], st["use"], 0x8000, 0x1000, st["use"] | 0x8000))
        words = [use] * rg.choice((0, 1, 3, 12)) + [0] * rg.choice((1, 1, 4, 12)) + [by()] * rg.choice((1, 2, 5, 10)) \
            + [0] * rg.randrange(5) + [by()] * rg.randrange(3)
        st["held"].append("page")
        st["reading"], ra = (words, [], [], [c.r[4] & 0xFFFF, c.r[5] & 0xFFFF]), c.r[31]      # and which: the archive and its entry
        keep = {a: c.hooks.get(a) for a in PAGE_STANDS + (mipsrun.CLEAR_OTAG_R,)}
        c.hooks.update({a: lambda c: 0 for a in PAGE_STANDS})
        c.hooks[mipsrun.CLEAR_OTAG_R] = mipsrun.clear_otag_r
        c.hooks[FRAME_END[0]] = lambda c: st["reading"][2].append(R.s32(c.r[18] - c.rd(c.r[29] + 0x10, 4))) or 0

        def done(c2):
            st["pages"].append(st["reading"][1:])
            st["reading"] = None
            for a, fn in keep.items():
                if fn is None:
                    del c2.hooks[a]
                else:
                    c2.hooks[a] = fn
            del c2.watch[ra]
        c.watch[ra] = done
    cpu.watch[LOAD_ENTRY] = page
    for a, v in MENUS.items():
        cpu.hooks[a] = lambda c, v=v: st["held"].append("menu") or v

    def save(c):
        """menu_save, cancelled: but what it would have saved."""
        st["held"].append("menu")
        st["menus"].append({"save": _saved(c).hex()})
        return 0
    cpu.hooks[MENU_SAVE] = save
    cpu.watch[FLASH] = lambda c: st["held"].append("light")

    def run(c, a, *args):
        """A routine of the game's own inside a call stood in for."""
        keep, pc = list(c.r), c.pc
        c.r[29] -= 0x800
        c.call(a, *args)
        c.r[:], c.pc = keep, pc

    def inn(c):
        """menu_inn (n): a night half the time -- 150 gold at inn 0 -- or cancelled."""
        n, gold = c.r[4] & 0xF, c.rd(GOLD, 4)
        stays = only == "scene" and rg.random() < 0.7 and (n != 0 or gold >= INN_PRICE)
        if stays and n == 0:
            c.wr(GOLD, 4, gold - INN_PRICE)
        st["held"].append("menu")
        st["menus"].append(0 if stays else -1)
        return 0 if stays else -1
    cpu.hooks[MENU_INN] = inn

    def movie(c):
        """str_play, its streaming aside."""
        run(c, CLEAR_MOVEMENT)
        if c.rd(c.rd(CUT_RECORD, 4), 1) >= MOVIES:
            rand(c)
        st["held"].append("movie")
        return 0
    cpu.hooks[STR_PLAY] = movie
    for a in SCENERY:
        cpu.hooks[a] = lambda c: 0

    def fades(c):
        """fade_frames (mode, from, to, step): its last frame's bytes at once."""
        v = min(0xFF, c.r[6] * c.r[6] >> 16)
        for i, b in enumerate((c.r[4] & 0xFF, v, v, v)):
            c.wr(SCREEN + i, 1, b)
        return 0
    cpu.hooks[FADE_FRAMES] = fades

    def pause(c):
        """pause_menu's answer: nothing, a spell cast, or a thing of the pack
        -- eaten first as menu_use_item's end has it (0x8001adc0)."""
        held = [i for i in THINGS if c.rd(PACK + i, 1)] + [st["wants"]] * (only == "away")
        cells = [R.s32(c.rd(R.PLAYER_POS + i, 4)) for i in (0, 8)]
        cx, cz = (int(v / 2048) for v in cells)
        thing, how = -1, rg.random()
        if how < 0.2:
            thing = SPELL_USED | rg.randrange(0x20)
            run(c, CAST_SPELL, thing & 0xFFF)
        elif held and how < 0.9:
            thing = st["wants"] if st["wants"] in held and rg.random() < 0.6 else rg.choice(held)
            if thing == 0x85 and lv not in (25, 27) and not (lv == 7 and 0x3E <= cx < 0x47 and cz < 0xC):
                thing = PLACES + rg.randrange(12)
            if rg.random() < 0.2:                 # and to a place on this very level
                thing = rg.choice([k for k, to in HOME.items() if to == lv] or [thing])
            if 0x68 <= thing <= 0x78 and not (lv == 2 and 10 <= cx < 14 and 38 <= cz < 43 and thing in (0x68, 0x6B, 0x6C, 0x6D)):
                run(c, ITEM_CONSUME, thing)
        st["held"].append("menu")
        st["menus"].append(thing)
        return -1 if thing & SPELL_USED else thing
    cpu.hooks[PAUSE_MENU] = pause
    cpu.hooks[PAUSE_SCREEN] = lambda c: st["held"].append("menu")

    if only in ("away", "start", *CARDS):               # a level entered anew waits, and a new character's hand reads its model
        cpu.hooks.update({a: lambda c: 0 for a in (mipsrun.VSYNC,) + tuple(P.WEAPON_STANDS) if a not in cpu.hooks})

    if only in CARDS:                          # as below, and the card's menus among them
        image, event = _card(rg, lv, seed, [_elsewhere(rg, lv, (seed * 1000 + n) * 10 + k) for k in range(rg.choice((1, 1, 2)))] if only == "load" else [])
        st["saving"] = only == "save"
        bios = memcard.Bios(cpu, image, event)
        bios.lost = random.Random(seed * 1000 + lv * 30 + n).choice((0, 0, 1, 2, 3, 4)) if only == "save" else 0
        menuframe.install(cpu, st, rg, bios)
        some = lambda: [rg.choice((UP, DOWN)) for _ in range(rg.randrange(6))]
        st["script"] = ([DOWN] * 5 + ["confirm"] * 2 if only == "load" else []) + some() + ["confirm"] * 2
    if only == "menu":                         # the menus' own code, whole, now and then to QUIT GAME's "yes" first
        st["pace"] = pace
        menuframe.install(cpu, st, rg)
        if not pace and rg.random() < 0.2:
            st["script"] = [UP, "confirm", UP, "confirm"] + [0, DOWN, DOWN][:rg.choice((0, 0, 1, 3))] + [rg.choice((UP, DOWN)), "confirm"]

    def load(c):
        """level_load, its reads in at once: a change that names another level ends the sequence."""
        if c.rd(BUSY, 2):
            if c.rd(PENDING, 1) not in (0xFF, c.rd(IN_HAND, 1)):
                if only not in AWAY:
                    raise Ends
                goes_on()
                st["gone"] = True
                return 0
            for i in range(5):
                if c.rd(PENDING + i, 1) != 0xFF:
                    c.wr(IN_HAND + i, 1, c.rd(PENDING + i, 1))
            c.wr(BUSY, 2, 0)
        return 0
    cpu.hooks[LEVEL_LOAD] = load

    cpu.hooks.setdefault(READ_ENTRY_B, lambda c: memcard.put(c, c.r[6], TArc(objload.FDAT).raw(c.r[5] & 0xFFFF)) or 0)      # the weapon again, of one the crystal brings back
    cpu.hooks.setdefault(mipsrun.VSYNC, lambda c: 0)      # and the blanks waited for there

    def goes_on(steps=400):
        """level_load itself, to the end of its machine or for so many steps:
        the grid, the level's code and its records off the disc by the next one,
        the look and the sound none."""
        asked, keep = st["asked"], {a: cpu.hooks.pop(a, None) for a in (LEVEL_LOAD, READ_ENTRY, OBJECT_SOUND) + LOAD_STANDS}

        def read(c):
            archive, entry, to, then = (c.r[i] for i in (4, 5, 6, 7))
            asked.append((to, TArc(objload.FDAT).raw(entry & 0xFFFF) if archive & 0xFFFF == LEVELS_ARCHIVE else b"", then))
            return 0
        cpu.hooks.update({a: lambda c: 0 for a in LOAD_STANDS})
        cpu.hooks[READ_ENTRY] = read
        if steps > 1:
            cpu.hooks[MODEL_PTR].forget()
        for _ in range(steps):
            if not cpu.rd(BUSY, 2):
                break
            while asked:                       # each read's own word that it is in: the machine's next state
                to, raw, then = asked.pop(0)
                memcard.put(cpu, to, raw)
                run(cpu, then, 0)
            run(cpu, LEVEL_LOAD)
        assert steps == 1 or not cpu.rd(BUSY, 2), "the level does not come in"
        for a, fn in keep.items():
            cpu.hooks.pop(a, None)
            if fn is not None:
                cpu.hooks[a] = fn

    def armed(c):
        """equip_weapon's own reads: a bow's model where it is read to."""
        weapon, ra = c.r[4], c.r[31]

        def done(c2):
            del c2.watch[ra]
            if weapon in P.BOWS:
                keep = c2.hooks.pop(P.MODEL_INSTALL, None)
                buf, raw = c2.rd(BOW_MODEL, 4), TArc(objload.FDAT).raw(0x62 + weapon)
                memcard.put(c2, buf, raw)
                run(c2, P.MODEL_INSTALL, 0x20, buf)
                if keep:
                    c2.hooks[P.MODEL_INSTALL] = keep
        c.watch[ra] = done

    def starts(saved):
        """The executable loaded anew over all of this, and game_main run to
        its loop, its read_overlay_arg2 whole among it: the title's choice, a
        card with `saved` on it or none, and what is pressed; a new game, or a
        save's slot. What the title's screen left."""
        exe = mips.load("game")
        memcard.put(cpu, exe.base, bytes(exe.bytes(exe.base, exe.size)))
        hooks, watch = dict(cpu.hooks), dict(cpu.watch)
        cpu.hooks.update({a: lambda c: 0 for a in START_STANDS})
        image, event = _card(rg, lv, seed, saved or None)
        script = [rg.choice((UP, DOWN, DOWN)) for _ in range(rg.randrange(5))] + ["confirm"] * 2
        shown = menuframe.title(cpu, rg, memcard.Bios(cpu, image, event), rg.choice((0, 1, 1, 1, 1)), script)
        cpu.hooks[START_STANDS[0]] = lambda c: c.wr(VBLANK, 4, 0) or 0
        cpu.hooks[READ_ENTRY_B] = lambda c: memcard.put(c, c.r[6], TArc(objload.FDAT).raw(c.r[5] & 0xFFFF)) or 0      # entry 97, and the new character's weapon
        cpu.watch[P.EQUIP_WEAPON] = armed
        plays = []
        cpu.watch[STR_PLAY] = lambda c: plays.append(c.rd(c.rd(CUT_RECORD, 4), 1))      # a new game's scene, by its record's first byte
        cpu.r[29], cpu.r[31], cpu.pc = mipsrun.STACK, mipsrun.RETURN, GAME_MAIN
        cpu.until(frozenset((GAME_LOOP,)), 60_000_000)
        cpu.r[29] = mipsrun.STACK
        for now, was in (cpu.hooks, hooks), (cpu.watch, watch):
            now.clear()
            now.update(was)
        return {**shown[0], "movie": (plays + [-1])[0]}

    def first_effect(c):
        """The three halfwords the frame's first effect finds left on the stack."""
        if not st["left"] and any(c.rd(R.ACTOR_TABLE + R.ACTOR_STRIDE * k, 1) != 0xFF
                                  and c.rd(R.ACTOR_TABLE + R.ACTOR_STRIDE * k + 9, 1) == 1 for k in range(200)):
            st["left"] = [R.s16(c.rd(c.r[29] - TICK_STACK + WALL + i, 2)) for i in (0, 2, 4)]
    cpu.watch[EFFECT_TICK] = first_effect
    cpu.hooks[MODEL_PTR] = _models(lv, cpu)
    cpu.call(O.RESET_STORY_FLAGS)
    rf = random.Random((seed * 100 + lv) * 1000 + n + 1)       # the story so far: a new game's, or some of its flags up
    p = rf.choice(TOLD)
    for i in range(128):
        if rf.random() < p and i != ENDING:
            cpu.wr(O.FLAGS + i, 1, 1)
    for a in UNLOCKED if only == "blade" else ():
        cpu.wr(a, 1, 1)
    told = _seen(cpu, "flags")
    cpu.wr(BUSY, 2, 0)
    cpu.wr(SKY_KEPT, 4, 0)
    cpu.call(CUTSCENE_RESET)
    O._in_hand(cpu, lv)
    for i, v in enumerate(next((t["block"] for t in crossing.triggers(lv) if t["block"][1] == lv and 0xFF not in t["block"]), [lv] * 5)):
        cpu.wr(IN_HAND + i, 1, v)              # as its own crossings ask for it, the bank and the music too (crossing.gd own_block)
    for i in range(3):
        cpu.wr(R.PLAYER_POS + 4 * i, 4, 0)
    o = effects.SLOTS & 0x1FFFFF
    cpu.ram[o:o + effects.STRIDE * effects.COUNT] = bytes(effects.STRIDE * effects.COUNT)
    for k in range(effects.COUNT):
        cpu.ram[o + effects.STRIDE * k] = 0xFF
    O._creatures(cpu, lv)
    at = mipsrun.FDAT_BUFFER                   # level_props_init over the level's block 4, and game_main's sky and reach
    for _ in range(4):
        at += cpu.rd(at, 4) + 4
    cpu.call(PROPS_INIT, at + 4)
    at += cpu.rd(at, 4) + 4                    # and block 5, the map's rectangles
    cpu.ram[against.MAP_RECTS & 0x1FFFFF:(against.MAP_RECTS & 0x1FFFFF) + 640] = cpu.ram[at + 4 & 0x1FFFFF:(at + 4 & 0x1FFFFF) + 640]
    cpu.wr(SKY_ON - 1, 1, 13)
    cpu.wr(SKY_ON, 1, 1)
    O._comes_in(cpu, lv)
    # the player: a weapon, what is worn, the skills and the meters, as playframe's
    weapon = rg.choice(P.WEAPONS if only != "bow" else P.BOWS)
    if only == "blade":                        # one with a spell of its own, the two flags that unlock them set
        weapon = rg.choice(BLADES)
    if weapon != 0xFF:
        loads = {a: (lambda c: 0) for a in P.WEAPON_STANDS if a not in cpu.hooks}
        cpu.hooks.update(loads)
        cpu.call(P.EQUIP_WEAPON, weapon)
        for a in loads:
            del cpu.hooks[a]
    if weapon in P.BOWS:                       # its model where equip_weapon reads it to, and a few arrows
        buf = cpu.rd(BOW_MODEL, 4)
        raw = TArc(objload.FDAT).raw(0x62 + weapon)
        cpu.ram[buf & 0x1FFFFF:(buf & 0x1FFFFF) + len(raw)] = raw
        cpu.call(P.MODEL_INSTALL, 0x20, buf)
        for i in range(2):
            cpu.wr(P.ARROWS + i, 1, rg.choice((0, 1, 2, 9)) if only != "bow" else rg.choice((1, 5, 30)))
    P._strew(rg, cpu)
    if only == "blade":                        # both meters full, the MP, and the skills it asks for
        for a, v in ((WEAPON_METER, 5000), (MAGIC_METER, 5000), (0x801B24FE, 900), (0x801B2500, 900), (STRENGTH, 160)):
            cpu.wr(a, 2, v)
        for i in range(5):
            cpu.wr(SKILLS + 2 * i, 2, max(cpu.rd(SKILLS + 2 * i, 2), 60))
        cpu.call(P.RECALC)
    if rg.random() < 0.1:                      # the groundal shield, whose light no other thing makes
        cpu.call(P.EQUIP_ARMOUR, 0x3A, 2)
        cpu.call(P.RECALC)
    # and now and then what a longer play has: a spell on each button and the MP
    # for it, a level an enemy away, or a blow away from death
    if only in ("spell", "menu") or rg.random() < 0.6:
        for a in (0x801B25AB, 0x801B25AC):
            cpu.wr(a, 1, rg.randrange(0x1F if only in ("menu", *CARDS) or saves is not None else 0x20))         # a menu names them, of a save read too: no 0x1f
        for a in (0x801B24FE, 0x801B2500):
            cpu.wr(a, 2, 900)
    for a in (0x801B25AB, 0x801B25AC):         # and what _strew left there
        if cpu.rd(a, 1) == 0x1F and (only in ("menu", *CARDS) or saves is not None):
            cpu.wr(a, 1, 0xFF)
    if rg.random() < 0.5:
        cpu.wr(EXP, 4, max(cpu.rd(EXP_NEXT, 4) - rg.randrange(1, 12), 0))
    if rg.random() < 0.15:
        cpu.wr(0x801B24FC, 2, rg.randrange(1, 12))
    if only in ("item", "menu") or rg.random() < 0.4:    # and a pack: the keys, and enough of a thing to have no room for more
        for i in range(150):
            if rg.random() < 0.4:
                cpu.wr(PACK + i, 1, rg.choice((1, 1, 2, 9, 99)))
    if only == "menu":                         # the storage, the spells and the wise fruits as strewn
        for k in range(0x1F):                  # the magic learned
            cpu.wr(SPELLS + 24 * k, 1, int(rg.random() < 0.6))
        for a in range(4):                     # where the lists were left
            cpu.wr(menuframe.CURSORS + a, 1, rg.randrange(60))
        cpu.wr(menuframe.SELL_CURSOR, 1, rg.randrange(60))
        if rg.random() < 0.25:                 # and USE ITEM's on Ichrius' key, which asks where to
            cpu.wr(PACK + 0x85, 1, 1)
            cpu.wr(menuframe.CURSORS, 1, sum(1 for i in range(0x5F, 0x85) if cpu.rd(PACK + i, 1)))
        cpu.wr(WISE, 2, rg.choice((0, 1, 2, 3, 4, 4, 4)))
        for k in range(0x30):                  # and what the talkers have said
            r = TALKERS + 6 * k
            if cpu.rd(r, 1) == 0xFF:
                break
            for line in range(cpu.rd(HEARD + 4 * k + 1, 1)):
                if rg.random() < 0.3:
                    cpu.wr(LINES + cpu.rd(r + 4, 2) + line, 1, rg.choice((3, 3, 0)))
        for i in range(150):
            if rg.random() < 0.3:
                cpu.wr(PACK + 150 + i, 1, rg.choice((1, 2, 9, 98, 99)))
    for i in NO_WEAPON:
        cpu.wr(PACK + i, 1, 0)
        cpu.wr(PACK + 150 + i, 1, 0)
    if only in ("scene", "menu"):
        cpu.wr(GOLD, 4, rg.randrange(1000))
    if only == "item":
        cpu.wr(ITEM_B, 1, rg.choice((0x65, rg.choice(THINGS))))      # the truth glass, whose page comes mid-turn
    creatures = [k for k in range(200) if cpu.rd(R.ACTOR_TABLE + R.ACTOR_STRIDE * k, 1) in (0, 1, 2, 5)]
    working = [k for k in range(O.COUNT) if cpu.rd(O.TABLE + O.STRIDE * k + 4, 1) != 0xFF]
    answering = {}                             # by class, so that a level's many of one leave room for its few
    for k in range(O.COUNT):
        t = cpu.rd(O.TABLE + O.STRIDE * k + 6, 2)
        if t != 0xFF and cpu.rd(R.OBJECT_TYPES + 24 * t, 1) in ANSWER:
            answering.setdefault(cpu.rd(R.OBJECT_TYPES + 24 * t, 1), []).append(k)
    talkers = [k for k in range(200) if _says(cpu, R.ACTOR_TABLE + R.ACTOR_STRIDE * k)]
    scenes = [k for k in working if cpu.rd(O.TABLE + O.STRIDE * k + 4, 1) == SCENE_OP
              or cpu.rd(O.TABLE + O.STRIDE * k + 4, 1) == PAD_OP and cpu.rd(O.TABLE + O.STRIDE * k + 0x38, 1) == lv]
    how, face = rg.random() if only is None else ONLY[only], rg.randrange(0x1000)
    before = fight = talk = woken = False
    if only in ("caster", "maker"):            # those with a volley to throw, a kind as likely as another
        kinds = {}
        for k in creatures:
            kinds.setdefault(cpu.rd(R.ACTOR_TABLE + R.ACTOR_STRIDE * k + 2, 1), []).append(k)
        kinds = [v for k, v in sorted(kinds.items()) if _throws(cpu, k)]
        if not kinds:
            return {"frames": []}
        creatures = rg.choice(kinds)
        if only == "maker":
            st["arms"] = _makers(cpu, lv, cpu.rd(R.ACTOR_TABLE + R.ACTOR_STRIDE * creatures[0] + 2, 1), rg)
        cpu.wr(HP, 2, 999)                     # and a player who stands it
        cpu.wr(HP - 2, 2, 999)
    if creatures and how < 0.4:                # face to face with one, and at it
        a = R.ACTOR_TABLE + R.ACTOR_STRIDE * rg.choice(creatures)
        x, y, z = (R.s32(cpu.rd(a + 0x2C + 4 * i, 4)) for i in range(3))
        far = cpu.rd(a + 0x1C, 2) + (rg.randrange(0x340, 0x900) if only not in ("caster", "maker") else rg.randrange(0x600, 0x2800))
        x, y, z = x - (movement.game_cos(face + 0x400) * far >> 12), y - 0x40, z - (movement.game_sin(face + 0x400) * far >> 12)
        face, fight = movement.vec_angle(R.s32(R.s32(cpu.rd(a + 0x2C, 4)) - x), R.s32(R.s32(cpu.rd(a + 0x34, 4)) - z)) & 0xFFF, True
    elif scenes and only == "scene":           # where a scene begins
        k = O.TABLE + O.STRIDE * rg.choice(scenes)
        x, y, z = (R.s32(cpu.rd(k + 0x14 + 4 * i, 4)) for i in range(3))
        w, h = (cpu.rd(k + 0x38, 1), cpu.rd(k + 0x39, 1)) if cpu.rd(k + 4, 1) == SCENE_OP else (1, 1)       # or on a pad
        x, z = (x & ~0x7FF) + rg.randrange(w << 11), (z & ~0x7FF) + rg.randrange(h << 11)
        y -= 0x100
    elif talkers and 0.4 <= how < 0.48 and (only != "menu" or rg.random() < 0.5):        # before one with something to say
        a = R.ACTOR_TABLE + R.ACTOR_STRIDE * rg.choice(talkers)
        x, y, z = (R.s32(cpu.rd(a + 0x2C + 4 * i, 4)) for i in range(3))
        far = cpu.rd(a + 0x1C, 2) + rg.randrange(0x330, 0x600)
        x, z = x - (movement.game_cos(face + 0x400) * far >> 12), z - (movement.game_sin(face + 0x400) * far >> 12)
        face, talk = movement.vec_angle(R.s32(R.s32(cpu.rd(a + 0x2C, 4)) - x), R.s32(R.s32(cpu.rd(a + 0x34, 4)) - z)) & 0xFFF, True
    elif answering and how < 0.6:
        k = rg.choice(answering[SAVE_POINT if only == "save" and SAVE_POINT in answering else rg.choice(sorted(answering))])
        free = [k for k in range(O.COUNT) if cpu.rd(O.TABLE + O.STRIDE * k + 6, 2) in PEDESTALS]
        if only == "item" and lv in WANTED and rg.random() < 0.5:
            st["wants"], k = rg.choice(WANTED[lv])
        elif only == "item" and free and rg.random() < 0.5:
            faced = [k for k in free if cpu.rd(O.TABLE + O.STRIDE * k + 6, 2) == FACED]
            k = rg.choice(faced if faced and rg.random() < 0.6 else free)
            st["wants"] = PEDESTALS[cpu.rd(O.TABLE + O.STRIDE * k + 6, 2)]
        elif only == "item":
            k = rg.choice([k] + [k for k in range(O.COUNT) if cpu.rd(O.TABLE + O.STRIDE * k + 6, 2) != 0xFF
                                 and cpu.rd(O.TABLE + O.STRIDE * k + 0x38, 1) in THINGS] * 2)
            st["wants"] = cpu.rd(O.TABLE + O.STRIDE * k + 0x38, 1)
        if only == "item" and st["wants"] in THINGS:
            cpu.wr(PACK + st["wants"], 1, 1)
        (x, y, z), face = O._before(rg, cpu, k)
        before = True
        if only == "item" and cpu.rd(O.TABLE + O.STRIDE * k + 6, 2) == FACED:
            face, far = cpu.rd(O.TABLE + O.STRIDE * k + 0x26, 2) + 0x800 + rg.randrange(-0x140, 0x140) & 0xFFF, rg.randrange(0x300, 0x600)
            x = R.s32(cpu.rd(O.TABLE + O.STRIDE * k + 0x14, 4)) - (movement.game_cos(face + 0x400) * far >> 12)
            z = R.s32(cpu.rd(O.TABLE + O.STRIDE * k + 0x1C, 4)) - (movement.game_sin(face + 0x400) * far >> 12)
    elif creatures and how < 0.85:
        whirls = [k for k in creatures if cpu.rd(R.ACTOR_TABLE + R.ACTOR_STRIDE * k + 0x28, 4) & 8] if only == "spin" else []
        a = R.ACTOR_TABLE + R.ACTOR_STRIDE * rg.choice(whirls or creatures)
        off = 0x1000 if not whirls else 0x200  # and into one that spins who stands in it
        x, y, z = (R.s32(cpu.rd(a + 0x2C + 4 * i, 4)) for i in range(3))
        x, y, z = x + rg.randrange(-off, off), y - 0x100, z + rg.randrange(-off, off)
    elif working and how < 0.95:
        k = rg.choice(working)
        if only == "signal":                   # one that a lever, a key or a pad works, an opcode as likely as another, and mostly told
            told_to = {}
            for i in working:
                op = cpu.rd(O.TABLE + O.STRIDE * i + 4, 1)
                if op in SIGNALLED:
                    told_to.setdefault(op, []).append(i)
            if not told_to:
                return {"frames": []}
            op = rg.choice(sorted(told_to))
            k = rg.choice(told_to[op])
            if rg.random() < 0.8:
                v = cpu.rd(O.TABLE + O.STRIDE * k + SIGNALLED[op], 1)
                st["tell"] = v & 0xFE if op in (0, 1, 2, 3, 4, 5, 0x1B) and 0x96 <= v < 0xC7 else v       # locks turned by the even id
        x, y, z = O._by(rg, cpu, k)
        gates = [O.TABLE + O.STRIDE * k for k in working if cpu.rd(O.TABLE + O.STRIDE * k + 4, 1) == TELEPORT_OP]
        if gates and rg.random() < 0.5:        # level 7's awake, as Ichrius' key leaves them, and in one
            for a in gates:
                cpu.wr(a + 1, 1, 0x81)
                cpu.wr(a + 0x40, 1, 0)
            a, woken = rg.choice(gates), True
            x, z = ((cpu.rd(a + 0x38 + i, 1) << 11) + rg.randrange(max(cpu.rd(a + 0x3A + i, 1), 1) << 11) for i in (0, 1))
            y = R.s32(cpu.rd(a + 0x18, 4)) - 0x100
    else:
        x, y, z = rg.randrange(0x1000, 0x27000), -0x3000, rg.randrange(0x1000, 0x27000)
    x, z = min(max(x, 0x1000), 0x27000), min(max(z, 0x1000), 0x27000)
    if only == "through":                      # in a crossing's cells or a few steps from them, and at them
        ways = [t for t in crossing.triggers(lv) if t["block"][0] not in (0xFF, lv)]
        if not ways:
            return {"frames": []}
        t, off = rg.choice(ways), rg.choice((0, 0x1000, 0x2000, 0x3000))
        x, z = ((t[c] << 11) + rg.randrange(t[n] << 11) for c, n in (("cx", "w"), ("cz", "h")))
        x, z = x - (movement.game_cos(face + 0x400) * off >> 12), z - (movement.game_sin(face + 0x400) * off >> 12)
        y = t["y"] - 0x40
    if only == "menu" and lv in KEPT_AT and rg.random() < 0.7:      # about the cells where USE ITEM keeps a thing
        cx, cz, w, h = KEPT_AT[lv]
        x, z = ((max(c - 1, 1) << 11) + rg.randrange(n + 2 << 11) for c, n in ((cx, w), (cz, h)))
        y = -0x3000
        for i in (0x68, 0x6B, 0x6C, 0x6D) if lv == 2 else (0x85,):
            cpu.wr(PACK + i, 1, 2)
        cpu.wr(menuframe.CURSORS, 1, sum(1 for i in range(0x5F, rg.choice((0x68, 0x6B, 0x6C, 0x6D)) if lv == 2 else 0x85) if cpu.rd(PACK + i, 1)))
        st["script"] = ["confirm"] * rg.choice((2, 3, 4))      # USE ITEM, that thing, and yes
    pads = [O.TABLE + O.STRIDE * k for k in working if cpu.rd(O.TABLE + O.STRIDE * k + 4, 1) == PAD_OP
            and cpu.rd(O.TABLE + O.STRIDE * k + 0x38, 1) != 0xFF] if only == "away" and rg.random() < 0.6 else []
    dies = rg.random() < 0.5
    if pads:
        pad_at = rg.choice(pads)
        off = rg.choice((0, 0x500, 0x900))
        x, y, z = (R.s32(cpu.rd(pad_at + 0x14 + 4 * i, 4)) for i in range(3))
        x, y, z = x - (movement.game_cos(face + 0x400) * off >> 12), y - 0x40, z - (movement.game_sin(face + 0x400) * off >> 12)
    for i, v in enumerate((x, y, z)):
        cpu.wr(R.PLAYER_POS + 4 * i, 4, v & 0xFFFFFFFF)
    for a, w, v in ((R.PLAYER_STATE, 1, 0), (R.PLAYER_LAYER, 2, rg.choice((0, 5))), (0x801B25E8, 1, 0),
                    (0x801B2656, 2, 0), (0x801B2654, 2, 0), (0x801B2628, 2, 0), (0x801B2612, 2, face),
                    (0x801B2608, 2, 0), (0x801B260A, 2, face), (0x801B260C, 2, 0), (0x801B2610, 2, 0),
                    (0x801B2614, 2, 0), (0x801AEC5E, 2, face), (0x801B25A4, 2, 0xFFFF), (0x801B265C, 2, 0),
                    (0x801B265E, 2, 0)):
        cpu.wr(a, w, v)
    cpu.call(R.GRID_MARK, x, z, 0x320, 1)
    if only == "cross":                        # what flew on the level before, shifted with the player
        _brought(cpu, rg, lv, seed * 1000 + n)
    bind = [cpu.rd(P.BINDINGS + 2 * i, 2) for i in range(14)]
    blade = _with_blade(cpu, bind, rg)
    st["use"] = bind[P.USE]
    words = [w & ~bind[P.MAP] if only != "item" else w | bind[MENU] * (f % 13 == 2) | bind[PAUSE] * (rg.random() < 0.03) for f, w in enumerate(P.pad_script(rg, bind, most))]
    if talk:                                   # USE, and again for the lines after
        words = [bind[P.USE] if f % 9 == 4 else 0 for f in range(most)]
    if before:                                 # stood still and USE pressed at once
        words[:5] = [0, bind[P.USE], bind[P.USE], 0, 0] if only != "item" else [0, 0, bind[MENU], 0, 0]
    if only == "away":
        if pads:                               # off it a while, and on it
            words = [w | bind[P.FORWARD] for w in words]
        elif dies:
            cpu.wr(0x801B24FC, 2, 0)
            cpu.wr(R.PLAYER_STATE, 1, DYING)
            cpu.wr(DEATH_FRAMES, 2, rg.randrange(0x30, 0x41))
            cpu.wr(PACK + CRYSTAL, 1, rg.randrange(2))
        else:                                  # one of the twelve places of Ichrius' things
            st["wants"] = PLACES + rg.randrange(12)
            words = [w | bind[MENU] * (f % 13 == 2) for f, w in enumerate(words)]
    if only == "load":                         # the menu up, in time, and LOAD chosen
        at = rg.randrange(2, 20)
        words = [w & ~bind[MENU] | bind[MENU] * (f == at) for f, w in enumerate(words)]
    if only == "through":
        words = [w | bind[P.FORWARD] * (rg.random() < 0.8) for w in words]
    st["next"] = rg.randrange(1 << 32)
    cpu.wr(ACTOR_FRAMES, 4, 0)
    for i in range(13):                        # no banner up, and the compass's ball at north
        cpu.wr(BANNER + i, 1, 0xFF if i < 8 else 0)
    for i in range(6):
        cpu.wr(BANNERS + 20 * i, 1, 0)
    for a in COMPASS:
        cpu.wr(a, 2, 0)
    cpu.wr(BALL_SPEED, 4, 0)
    cpu.wr(SCROLLED, 2, 0)
    if rf.random() < 0.5:                      # OPTION 2's panel, compass and brightness as somebody may have them
        for a, v in zip(LOOKS, (rf.randrange(3), rf.randrange(3), rf.choice((0x80, 0x20, 0x58, 0xA8, 0xFF)))):
            cpu.wr(a, 1, v)
    anywhere = int(fight or talk) or rg.randrange(2)                 # 1 as a level has just come in, its every creature looked at
    cpu.wr(SPAWN_ANYWHERE, 1, anywhere)

    draw = _drawing(cpu)
    _entry_read(cpu, lv)

    def begins():
        """What the port is given of the level as its frames begin."""
        return {**({"arms": st["arms"]} if "arms" in st else {}), **given(cpu, lv, st["next"]), "weapon": weapon, "bind": bind, "told": told.hex(), "woken": woken}

    def stands():
        return {k: _seen(cpu, k) for k in (*WATCHED, *LOOK)}, _grid(cpu), _seen(cpu, "heard")
    cpu.call(BLOCK_ZERO, WALKED, 0, 0xC8)      # level_load's: no cell walked yet
    first = seq = begins()
    base = _saved(cpu)
    (was, grid, said), shown, looked, lying = stands(), {}, None, None
    if "tell" in st:                           # the lever pulled, on both sides, before the first frame
        first["tell"] = st["tell"]
        cpu.call(OBJECT_SIGNAL, st["tell"])

    sounds.clear()                             # the first pass over the objects sounded too, as the level came in

    def coming():
        return cpu.rd(BUSY, 2) and cpu.rd(PENDING, 1) != 0xFF

    def frame(w):
        st["pad"] = w
        cpu.wr(VBLANK, 4, cpu.rd(VBLANK, 4) + 4)
        for a in LOOP:
            if a is None:
                cpu.wr(SPAWN_ANYWHERE, 1, 0)
            else:
                if a == P.PLAYER_CONTROLLER:              # what the walking leaves where effect_tick's frame has these words, if anything
                    were = [cpu.rd(at, 4) for at in LOW_WORDS]
                    for at in LOW_WORDS:
                        cpu.wr(at, 4, NOBODYS)
                elif a == DRIVER:
                    st["low"] = [None if (v := cpu.rd(at, 4)) == NOBODYS else v for at in LOW_WORDS]
                    for at, w, v in zip(LOW_WORDS, were, st["low"]):
                        if v is None:
                            cpu.wr(at, 4, w)
                if a == CUTSCENE_STEP and only == "through" and coming() and not st["asked"]:      # level_load's phase 0, in its place
                    goes_on(1)
                    st["due"] = GRID_READ
                cpu.call(a, limit=3_000_000 if only not in ("menu", *CARDS) else 60_000_000)      # a menu's frames are drawn
    begin_at = rg.randrange(1, 15) if only == "start" else -1
    if only == "start":
        saved = [_elsewhere(rg, lv, (seed * 1000 + n) * 10 + k) for k in range(rg.choice((0, 1, 1, 1, 2)))]
    try:
        for f, w in enumerate(words):
            if f == begin_at:
                seq["start"] = starts(saved)
                lv, draw = cpu.rd(IN_HAND, 1), _drawing(cpu)
                st.update(gone=False, pages=[], held=[], left=[], menus=[])
                sounds.clear()
                seq["then"] = seq = {**begins(), "save": _saved(cpu).hex(), "begun": seq["start"]["movie"]}
                (was, grid, said), shown, looked, lying = stands(), {}, None, None
            if only == "menu" and len(seq["frames"]) % 13 == 2 and not talk:      # the menu's button as the options have it now
                w |= cpu.rd(P.BINDINGS + 2 * MENU, 2)
            if fight:
                w = _before_them(w, bind, rg) if only in ("caster", "maker") else next(blade) if only == "blade" \
                    else _at_them(cpu, bind, rg, only == "spell", only == "bow")
            frame(w)
            if st["gone"]:                                # warp_to or level_enter_anew: the frame ended on the level it led to
                load(cpu)
                st["gone"], lv = False, cpu.rd(IN_HAND, 1)
                seq["leaving"] = [w, st["pages"], st["menus"]]
                draw()                                    # the frame's last calls: the listener
                st["pages"], st["held"], st["left"], st["menus"] = [], [], [], []
                sounds.clear()
                seq["then"] = seq = {**begins(), "save": _saved(cpu).hex()}
                (was, grid, said), shown, looked, lying = stands(), {}, None, None
                continue
            if cpu.rd(R.PLAYER_STATE, 1) == WARPED and cpu.rd(CUT_NUMBER, 1) == 0xFF or coming() and only != "through":
                break                                     # a pad's, a scene's or a crossing's from here
            if not coming():
                load(cpu)
            now, floor = {k: _seen(cpu, k) for k in (*WATCHED, *LOOK)}, _grid(cpu)
            seq["held"] += st["held"]
            menu = "menu" in st["held"]                   # its own noises, stood in for, or menuframe.py's
            pages, left, menus, st["pages"], st["held"], st["left"], st["menus"] = st["pages"], st["left"], st["menus"], [], [], [], []
            seq["frames"].append([w, st["next"]] + [_changed(was[k], now[k]) for k in WATCHED]
                                 + [pages, left, menus, _changed(grid, floor), _changed(said, _seen(cpu, "heard"))])
            now_shown, view, flat = draw()        # what is drawn otherwise than the frame before, null no more; and the view when it moved
            seq["frames"][-1] += [[[*k, now_shown.get(k)] for k in {**shown, **now_shown} if now_shown.get(k) != shown.get(k)],
                                  view if view != looked else None, flat if flat != lying else None,
                                  None if only in ("menu", *CARDS) or menu else sounds[:], ear(cpu), _changed(was["look"], now["look"]), st["low"], st["flashes"]]
            st["flashes"] = []
            sounds.clear()
            shown, looked, lying = now_shown, view, flat
            was, grid, said = now, floor, _seen(cpu, "heard")
            if coming() and st["due"]:
                st["due"] -= 1
            elif coming():                                # and the frames after are of the level it leads to
                goes_on()
                lv = cpu.rd(IN_HAND, 1)
                seq["then"] = seq = {**begins(), "save": _saved(cpu).hex()}
                (was, grid, said), shown, looked, lying = stands(), {}, None, None
    except Ends:
        cpu.r[29] = mipsrun.STACK
        saves = None
    except (mipsrun.Stop, AssertionError) as e:
        cpu.r[29] = mipsrun.STACK
        print(f"level {lv}: the sequence ends at frame {len(seq['frames'])}: {e}", file=sys.stderr)
        saves = None
    if any(isinstance(m, dict) and ("save" in m or "card" in m) for f in seq["frames"] for m in f[10]) or "then" in first:
        first["base"] = base.hex()                 # what a save of it as it began would have been
    rs = random.Random(seed * 1000 + n)
    if saves is not None and cpu.rd(R.PLAYER_STATE, 1) == 0 and 0 < cpu.rd(HP, 2) < 0x8000:
        cpu.call(MARK_SEEN)
        cpu.call(BLOCK_ZERO, WALKED, 0, 0xC8)
        cpu.call(LEVEL_STATE_WRITE, cpu.rd(IN_HAND, 1))
        # and what no play of a second or two moves: the minutes, the options,
        # the lists' cursors, the two tables, the speaker, what nothing reads
        cpu.wr(MINUTES, 4, rs.randrange(6000))
        for a, vs in zip(range(menuframe.OPTIONS, menuframe.OPTIONS + menuframe.OPTIONS_SIZE),
                         ((0x80, 0x40, 0), (0x50, 0x20, 0), (0, 1, 2), (0, 1, 2), (0, 1), (0, 1), (0x80, 0x20, 0xA8), (0, 1, 2, 3), range(7), (0, 1))):
            cpu.wr(a, 1, rs.choice(vs))
        for i in range(4):
            cpu.wr(menuframe.CURSORS + i, 1, rs.randrange(30))
        for a in (menuframe.SHOP0, GUIDE_TABLE):
            for i in rs.sample(range(150), 20):
                cpu.wr(a + i, 1, rs.randrange(1, 100) if a == menuframe.SHOP0 else rs.randrange(6))
        cpu.wr(against.SCRIPT_SPEAKER, 1, rs.randrange(0x40))
        for a, w in UNREAD:
            cpu.wr(a, w, rs.randrange(1, 1 << 8 * w))
        saves.append(_saved(cpu))
    return first


def sequences(levels=LEVELS, seed=SEED, count=SEQUENCES, most=FRAMES, only=None):
    jobs = [(lv, n, seed, most, only) for lv in levels for n in range(count)]
    if only is None:                           # and a few with the menus run whole
        jobs += [(lv, n, seed, most, "menu") for lv in levels for n in range(MENU_SEQUENCES)] + [(lv, 0, seed, most, m) for m in ("pace", "blade", "caster", "signal", "maker") for lv in levels]
    with ProcessPoolExecutor(12) as pool:
        return together([s for s in pool.map(_job, jobs) if s["frames"]])


def together(made):
    """The sequences as godot/framecheck.gd reads them."""
    grids = {}
    for s in made:                             # a level's grid once, a sequence's what differs from it
        while s:
            first = grids.setdefault(s["level"], s["grid"])
            s["grid"] = _changed(first, s["grid"])
            s = s.get("then")
    return {"player": P.BLOCK, "grids": {lv: g.hex() for lv, g in grids.items()}, "sequences": made}


def export(out, levels=LEVELS, seed=SEED, count=SEQUENCES, most=FRAMES, only=None):
    made = sequences(levels, seed, count, most, only)
    with open(os.path.join(out, "worldframes.json"), "w") as f:
        json.dump(made, f, separators=(",", ":"))
    return made


def tally(made):
    """What the sequences went through."""
    n = {"frames": 0, "with an effect": 0, "with a creature awake": 0, "the HP moved": 0, "USE pressed": 0,
         "a creature hurt": 0, "one dead": 0, "things taken": 0, "pages": 0, "lights": 0, "menus": 0, "movies": 0,
         "a flag moved": 0, "menus whole": 0, "words in them": 0}
    for s in made["sequences"]:
        act = {}
        for k, name in (("things taken", "thing"), ("pages", "page"), ("lights", "light"), ("menus", "menu"), ("movies", "movie")):
            n[k] += s["held"].count(name)
        for f in s["frames"]:
            n["frames"] += 1
            n["a flag moved"] += bool(f[6])
            whole = [m for m in f[10] if isinstance(m, dict) and "words" in m]
            n["menus whole"] += len(whole)
            n["words in them"] += sum(len(m["words"]) for m in whole)
            for i, v in zip(f[4][::2], f[4][1::2]):
                if i % R.ACTOR_STRIDE == 9:
                    act[i // R.ACTOR_STRIDE] = v
            n["with a creature awake"] += 1 in act.values()
            n["with an effect"] += bool(f[5])
            hurt = [i // R.ACTOR_STRIDE for i in f[4][::2] if i % R.ACTOR_STRIDE == 0x1A]
            n["a creature hurt"] += any(act.get(k) == 1 for k in hurt)
            n["one dead"] += any(i % R.ACTOR_STRIDE == 0xE and v == 3 for i, v in zip(f[4][::2], f[4][1::2]))
            n["USE pressed"] += f[0] & s["bind"][P.USE] != 0
            n["the HP moved"] += any(i in (0x1C, 0x1D) for i in f[2][::2])
    return n


def main(argv):
    out, levels, only, got = None, [], None, {"--seed": SEED, "--sequences": SEQUENCES, "--frames": FRAMES}
    it = iter(argv)
    for a in it:
        if a == "--export":
            out = next(it)
        elif a == "--only":
            only = next(it)
        elif a in got:
            got[a] = int(next(it), 0)
        else:
            levels.append(int(a))
    levels = levels or LEVELS
    asked = levels, got["--seed"], got["--sequences"], got["--frames"], only
    made = export(out, *asked) if out else sequences(*asked)
    print(f"{len(made['sequences'])} sequences of the game's own loop over levels {', '.join(map(str, levels))}: "
          + ", ".join(f"{v} {k}" for k, v in tally(made).items()))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
