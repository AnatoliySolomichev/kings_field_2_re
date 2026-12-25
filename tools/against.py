#!/usr/bin/env python3
"""The port against the game's own code, routine by routine, with nothing of
this project's in between: the game is the model.

    python3 tools/against.py                  every routine it knows, the game's
                                              own over its cases: what each reads
                                              and leaves
    python3 tools/against.py apply_damage     one, and every address it touches
    python3 tools/against.py --export DIR     against.json, for godot/selftest.gd

**Why.** Every check before this had two halves: the game's own code against a
Python reading of it (tools/*.py), then the GDScript copy against the Python
(the self-test, through a JSON file each check had its own format for). So
each routine was written three times -- the reading, the port, and the harness
between -- and the reading had to be whole before the port could be held to
anything. Here the game itself answers the port.

**How.** `Tracer` runs a routine by tools/mipsrun.py and keeps, of every data
access it makes outside the stack, the bytes it read before it wrote them --
its inputs -- the bytes it wrote, with what it left in them -- its outputs --
and every call to a routine stood in for (`rand`, the sounds), with its
arguments. An input still equal to GAME.EXE's own byte at that address is
marked as the executable's (the sine table, a switch table) rather than state.
A `Spec` says, for one routine, how to make its cases over the RAM snapshots --
what to strew at random, what its arguments are -- what to stand in for, which
outputs the port has no field for and why, and which function of which script
of the port answers for it.

The self-test (godot/selftest.gd `_against`) takes each case, gives a fresh
copy of that script the inputs through the script's own map of where in the
game's memory each of its fields lives (`MEM`, and `mem_set` for a field it
works out rather than keeps), calls the port's function the way the case's
arguments say, and holds it to the case: every output byte through the same
map; every field of the map the game did not write, unchanged; every sound it
plays, in order; every rand it draws. An output with no field in the map is a
difference too, unless the Spec says why the port need not keep it. So a new
routine costs its Spec here and a few lines of its call there: no Python
model, no case format of its own, no comparison of its own.

**What it does not do.** It holds one call of the port's function to one call
of the game's. What calls it, when in the frame, and how the port's fields
carry from one call to the next are the recordings' and the other checks'
business. An input the port works out rather than keeps (the view's yaw, from
the facing and the tilts) goes through the map's setter, which states the
working-out; a difference in the working-out itself would not show here.
"""
import json
import os
import random
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mipsrun                                                       # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
STACK_LO, STACK_HI = mipsrun.STACK - 0x10000, mipsrun.STACK + 0x1000
ARGS = 0x801FF000                # where a case puts what its arguments point at

RAND = 0x800796C0
SOUND_PLAY_2D = 0x8001576C


class Tracer(mipsrun.CPU):
    """A machine that keeps what a routine read before writing, what it
    wrote, and what it asked of the routines stood in for."""

    def __init__(self, ram):
        super().__init__(ram)
        self.inputs = {}             # address -> the byte first read, unwritten
        self.written = set()
        self.calls = []
        self.fetching = False

    @staticmethod
    def key(a):
        """The byte's address as the case keeps it -- RAM in kseg0, the
        scratchpad as itself -- or None outside both and on the stack."""
        p = a & 0x1FFFFFFF
        if p < 0x800000:
            k = 0x80000000 | (p & 0x1FFFFF)
            return None if STACK_LO <= k < STACK_HI else k
        if 0x1F800000 <= p < 0x1F800400:
            return p
        return None

    def rd(self, a, n):
        v = super().rd(a, n)
        if not self.fetching:
            for i in range(n):
                k = self.key(a + i)
                if k is not None and k not in self.written and k not in self.inputs:
                    self.inputs[k] = (v >> (8 * i)) & 0xFF
        return v

    def wr(self, a, n, v):
        super().wr(a, n, v)
        for i in range(n):
            k = self.key(a + i)
            if k is not None:
                self.written.add(k)

    def step(self):
        """mipsrun.CPU.step, the two fetches not counted as reads."""
        if self.pc in self.watch:
            self.watch[self.pc](self)
        if self._hooked():
            return
        self.fetching = True
        w = self.rd(self.pc, 4)
        self.fetching = False
        self.steps += 1
        nxt = self.exec(w, self.pc)
        if nxt is None:
            self.pc = (self.pc + 4) & 0xFFFFFFFF
            return
        slot = self.pc + 4
        self.steps += 1
        self.fetching = True
        w = self.rd(slot, 4)
        self.fetching = False
        if self.exec(w, slot) is not None:
            raise mipsrun.Stop(f"a branch in a delay slot at {slot:#x}")
        self.pc = nxt & 0xFFFFFFFF

    def byte(self, k):
        m, o = self._where(k)
        return m[o] if m is not None else 0


def put(cpu, addr, size, value):
    cpu.wr(addr, size, value & ((1 << (8 * size)) - 1))


def runs(d):
    """{address: byte} as [[address, "hex"], ...], one run per stretch."""
    out = []
    for a in sorted(d):
        if out and out[-1][0] + len(out[-1][1]) // 2 == a:
            out[-1][1] += f"{d[a]:02x}"
        else:
            out.append([a, f"{d[a]:02x}"])
    return out


class Spec:
    """One routine: its address and name, the script of the port and its
    function that answer for it, how to make a case (`make(rng, cpu)`, which
    strews the state and returns the arguments), how many rand draws to have
    ready, the routines to stand in for ({address: (name, arguments)}), the
    outputs the port need keep no field for ({address: why}), and the
    stretches of memory around it whose every byte a case carries
    (`context`, [(address, bytes)]) -- so that a field the port changes and
    the game does not is seen even where the game never reads it."""

    def __init__(self, name, address, script, function, make, stand_ins=(), draws=0,
                 allow=None, per=20, context=(), arm=False, ram=None, unmade=None, ret=False):
        self.name, self.address = name, address
        self.script, self.function = script, function
        self.make, self.stand_ins, self.draws = make, dict(stand_ins), draws
        self.allow = allow or {}
        self.per = per
        self.context = context        # [(address, bytes)], or a function of the arguments
        self.arm = arm                # one slot's arm of object_interpreter, its slot the argument
        self.ram = ram                # the RAM the cases start from, when not the snapshots'
        self.unmade = unmade or {}    # {call: why}: calls the game makes and the port does not yet
        self.ret = ret                # whether its answer, $v0, is the port's to give too


def run(spec, ram, rng, image):
    """One case of `spec` over `ram`: the game's own run by a Tracer."""
    cpu = Tracer(ram)
    draws = [rng.randrange(0x8000) for _ in range(spec.draws)]
    left = list(draws)

    def stand(name, nargs):
        if name is None:              # the engine's (data/engine.json): run as nothing, unheard
            return lambda c: 0
        def fn(c):
            if name == "rand":
                c.calls.append(["rand"])
                return left.pop(0)
            if callable(nargs):                   # what it reads of what it is handed
                c.calls.append([name] + list(nargs(c)))
                return 0
            c.calls.append([name] + [c.r[4 + i] & 0xFFFFFFFF for i in range(nargs)])
            return 0
        return fn
    for addr, (name, nargs) in spec.stand_ins.items():
        cpu.hooks[addr] = stand(name, nargs)
    args = spec.make(rng, cpu)
    if spec.arm:
        _arm_setup(cpu, args[0])
    cpu.inputs, cpu.written = {}, set()          # what make() put is the state
    around = {}
    for a, n in list(spec.context(args) if callable(spec.context) else spec.context) + \
            list(getattr(cpu, "more_context", [])):
        for i in range(n):
            around[a + i] = cpu.byte(a + i)
    if spec.arm:
        _arm_run(cpu)
    else:
        cpu.call(spec.address, *args)
    base, data = image
    state, rom = {}, {}
    for k, v in cpu.inputs.items():
        o = k - base
        (rom if 0 <= o < len(data) and data[o] == v else state)[k] = v
    out = {k: cpu.byte(k) for k in cpu.written}
    return {"args": [a & 0xFFFFFFFF for a in args], "in": runs(state), "rom": runs(rom),
            "out": runs(out), "around": runs(around),
            "calls": [c for c in cpu.calls if c[0] != "rand"],
            "rand": sum(1 for c in cpu.calls if c[0] == "rand"), "draws": draws,
            **({"ret": cpu.r[2] & 0xFFFFFFFF} if spec.ret else {}),
            **({"extra": cpu.extra} if hasattr(cpu, "extra") else {})}


def _arm_setup(cpu, slot):
    """What object_interpreter's loop hands one slot's arm (mipsrun.object_arm):
    $s5 the record, $s2 the record + 8, $s3 its type row, $s7 1, the two
    current_ words, the loop's count in its frame."""
    rec = mipsrun.OBJECT_TABLE + mipsrun.OBJECT_STRIDE * slot
    row = mipsrun.OBJECT_TYPES + 24 * cpu.rd(rec + 6, 2)
    cpu.wr(mipsrun.CURRENT_OBJECT, 4, rec)
    cpu.wr(mipsrun.CURRENT_TYPE, 4, row)
    r = cpu.r
    r[21], r[18], r[19], r[23] = rec, rec + 8, row, 1
    r[29] = mipsrun.STACK - 0x120
    cpu.wr(r[29] + 0xC8, 4, 0x18C)
    cpu.arm_pc = cpu.rd(mipsrun.OBJECT_OP_TABLE + 4 * cpu.rd(rec + 4, 1), 4)


def _arm_run(cpu, limit=2_000_000):
    """The arm, from its opcode's target to the loop's continue."""
    cpu.pc = cpu.arm_pc
    n0 = cpu.steps
    while cpu.pc not in mipsrun.OBJECT_CONTINUE:
        if cpu.steps - n0 > limit:
            raise mipsrun.Stop("an arm ran away")
        cpu.step()
    cpu.r[29] = mipsrun.STACK


_rams = {}


def level_ram(lv):
    """A snapshot's RAM with level `lv` put in and loaded by the game's own
    load_object_placement (mipsrun.level_cpu): its grid, its type rows,
    its object table."""
    if lv not in _rams:
        _rams[lv] = bytes(mipsrun.level_cpu(lv).ram)
    return _rams[lv]


def cases(spec, seed=0xA6A1):
    """The cases of `spec` over every snapshot with GAME.EXE in it."""
    import memcard
    import mips
    exe = mips.load("game")
    image = (exe.base, exe.bytes(exe.base, exe.size))
    rng = random.Random(seed ^ spec.address)
    out = []
    if spec.ram:
        r = spec.ram()
        rams = r if isinstance(r, list) else [r]
    else:
        rams = [open(p, "rb").read() for p in memcard._snapshots()]
    for ram in rams:
        for _ in range(spec.per):
            out.append(run(spec, ram, rng, image))
    return out


# --- the player ------------------------------------------------------------

STATE, VSTATE, VVEL = 0x801B25E5, 0x801B25E8, 0x801B2656
HP, HP_MAX = 0x801B24FC, 0x801B24FA
POS = 0x801B25F0                 # x; y at +4, z at +8
VIEW_YAW = 0x801B260A
VELOCITY, TILT_VEL = 0x801B266C, 0x801B2674
FLASH_COLOUR, FLASH_FRAMES, DEATH_FRAMES = 0x801B2658, 0x801B265A, 0x801B261E
STATES = (0, 0, 0, 0x10, 0x12, 7, 8, 9, 0x11, 0x40)
PLAYER_BLOCK = [(0x801B24F0, 0x190)]   # every player field MEM names, and around them
# The halfword after each vector the knocks and the throw copy a word at a
# time: what the caller's frame held there, which nothing the port keeps.
PADS = {VELOCITY + 6: "player_velocity's fourth halfword: the caller's leftover",
        VELOCITY + 7: "player_velocity's fourth halfword: the caller's leftover",
        TILT_VEL + 6: "view_tilt_vel's fourth halfword: the caller's leftover",
        TILT_VEL + 7: "view_tilt_vel's fourth halfword: the caller's leftover"}


def _player(rng, cpu, hp_max=None):
    """The player's fields the hits read and write, at random: the state (7,
    8, 9 and 0x11 among them), HP and most, place, the view's yaw, and what
    they write strewn first, so that a write of what was there is seen."""
    put(cpu, STATE, 1, rng.choice(STATES + (rng.randrange(256),)))
    hp_max = hp_max or rng.choice((50, 57, 120, 999, rng.randrange(1, 0x10000)))
    put(cpu, HP_MAX, 2, hp_max)
    put(cpu, HP, 2, rng.choice((hp_max, rng.randrange(1, hp_max + 1), 1)))
    pos = (rng.randrange(80 << 11), -rng.randrange(0x4000), rng.randrange(80 << 11))
    for i, v in enumerate(pos):
        put(cpu, POS + 4 * i, 4, v)
    put(cpu, VIEW_YAW, 2, rng.randrange(0x10000))
    for a in range(VELOCITY, TILT_VEL + 8, 2):
        put(cpu, a, 2, rng.randrange(0x10000))
    for a in (FLASH_COLOUR, FLASH_FRAMES, VVEL, DEATH_FRAMES):
        put(cpu, a, 2, rng.randrange(0x10000))
    put(cpu, VSTATE, 1, rng.randrange(256))
    return pos


def _vector(rng, cpu, at, lo=-0x8000, hi=0x8000):
    for i in range(4):
        put(cpu, at + 2 * i, 2, rng.randrange(lo, hi))


def make_apply_damage(rng, cpu):
    pos = _player(rng, cpu)
    hp = cpu.rd(HP, 2)
    dmg = rng.choice((0, 1, 3, 12, 30, hp, hp - 1, hp + 7, rng.randrange(1, 300)))
    effect = rng.choice((0, 0, 0x40, 0x80, 0xC0, rng.randrange(256)))
    if rng.random() < 0.25:
        return [0, dmg, effect]
    for i, v in enumerate((pos[0] + rng.randrange(-3000, 3000),
                           pos[1] + rng.randrange(-2000, 2000),
                           pos[2] + rng.randrange(-3000, 3000))):
        put(cpu, ARGS + 4 * i, 4, v)
    return [ARGS, dmg, effect]


def make_hp_add(rng, cpu):
    _player(rng, cpu)
    hp = cpu.rd(HP, 2)
    return [rng.choice((-1, -1, -5, 1, 30, -hp, -hp - 3, -hp + 1, rng.randrange(-300, 300)))]


def make_player_throw(rng, cpu):
    _player(rng, cpu)
    if rng.random() < 0.3:
        return [0]
    _vector(rng, cpu, ARGS)
    return [ARGS]


COLLISION_SURFACE = 0x801E6474


def make_vertical_pre(rng, cpu):
    """The player strewn as for the hits, the vertical velocity about 0x190
    and the surface collide_surface left about 0x5000 below the feet --
    a unit either side of each bound -- or none (100000), or anywhere."""
    pos = _player(rng, cpu)
    put(cpu, VVEL, 2, rng.choice((0x18F, 0x190, 0x191, 0x400, 0, rng.randrange(0x10000))))
    below = rng.choice((0x5000, 0x5001, 0x4FFF, 0x8000, -0x100, None,
                        rng.randrange(-0x10000, 0x10000)))
    put(cpu, COLLISION_SURFACE, 4, 100000 if below is None else (pos[1] + below) & 0xFFFFFFFF)
    return []


# The player's block but the view's sums (0x801b2608..260e), which the game
# works out at player_controller's end and the port whenever it asks, so that
# a tilt changed changes them.
TILTED = [(0x801B24F0, 0x118), (0x801B2610, 0x70)]


def make_player_alone(rng, cpu):
    """The player strewn as for the hits, and what player_state_reset puts
    away: the two speeds, the nod, the scene's three angles."""
    _player(rng, cpu)
    for a in (0x801B2646, 0x801B2648, 0x801B2628, 0x801B2620, 0x801B2622, 0x801B2624):
        put(cpu, a, 2, rng.randrange(0x10000))
    return []


def make_tilt_spring(rng, cpu):
    """The player strewn, and the three tilts and their velocities: about
    the spring's 4 either side of 0, at rest, and anywhere."""
    _player(rng, cpu)
    for i in range(3):
        v = rng.choice((0, rng.randrange(-9, 10), rng.randrange(-0x100, 0x100), rng.randrange(-0x8000, 0x8000)))
        put(cpu, 0x801B2618 + 2 * i, 2, v)
        put(cpu, TILT_VEL + 2 * i, 2, rng.choice((0, -v, rng.randrange(-9, 10), rng.randrange(-0x100, 0x100),
                                                  rng.randrange(-0x8000, 0x8000))))
    return []


def make_drain_heal(rng, cpu):
    """The player strewn as for the hits (HP and its most among them), and
    what weapon 0x1f's blow rolls, 1 to 9 -- or a step past either end."""
    _player(rng, cpu)
    return [rng.choice((1, 5, 9, rng.randrange(1, 10), 0, -3, 0x7FFF))]


def make_player_knock(rng, cpu):
    _player(rng, cpu)
    _vector(rng, cpu, ARGS, -0x1C3, 0x1C3)
    _vector(rng, cpu, ARGS + 8, -0x55, 0x55)
    return [ARGS, ARGS + 8, rng.randrange(0x46, 0x146)]


PLANES = (0x801E6484, 0x801E647C, 0x801E6480)   # surface_plane_17, _18, _19
BOB, CROUCH = 0x801B2650, 0x801B2654


def make_plane_depth(rng, cpu):
    """The player strewn as for the hits, the bob and the crouch, and each of
    the three planes none (100000), anywhere, or about its bound against the
    eye -- the water's at 0x3e8 above it, the others at it -- a unit either
    side; plane_depth_check's player_throw the game's own."""
    _player(rng, cpu)
    put(cpu, BOB, 2, rng.choice((0, rng.randrange(0x60), rng.randrange(0x5DC))))
    put(cpu, CROUCH, 2, rng.choice((0, 0, 1, rng.randrange(-0x40, 0x100))))
    y = mipsrun.s32(cpu.rd(POS + 4, 4))
    eye = y + _s16(cpu.rd(BOB, 2)) + _s16(cpu.rd(CROUCH, 2))
    for i, a in enumerate(PLANES):
        edge = -0x3E8 if i == 1 else 0
        put(cpu, a, 4, rng.choice((100000, 100000, eye - 0x640 + edge + rng.choice((-1, 0, 1)),
                                   eye - 0x640 + rng.randrange(-0x2000, 0x2000),
                                   rng.randrange(-0x20000, 0x20000))))
    return []


# What player_restore and sub_80028e9c write that the port keeps no field
# of the player's for.
RESTORE_ALLOW = {
    **{a: "objects_forced_present: KFCard.kept's, the save's, which player.gd _restore zeroes"
       for a in (0x801B2574, 0x801B2575)},
    **{a: "view_angles' pitch and roll: the port works view_angles out every frame from "
          "the pitch, the facing, the roll and the tilts (player.gd view_angles)"
       for a in (0x801B2608, 0x801B2609, 0x801B260C, 0x801B260D, 0x801B260E, 0x801B260F)},
    **{a: "the nod's pair at 0x801b262a, which the port has no field for (view_angles)"
       for a in range(0x801B262A, 0x801B262E)},
}


def make_restore(rng, cpu):
    """The player strewn as for the hits, and every field player_restore and
    sub_80028e9c clear, at random: the timers at 0x801b255c..0x801b2578,
    the fall's byte, MP and its most, the bob and its phase, the crouch,
    the nod, the tilts, a scene's offsets, damage_scale, the pending action
    and the run's two bytes, the planes' depths; and the view as it stands."""
    _player(rng, cpu)
    for a in range(0x801B255C, 0x801B257A, 2):
        put(cpu, a, 2, rng.choice((0, 1, rng.randrange(0x400), rng.randrange(0x10000))))
    put(cpu, 0x801B25ED, 1, rng.choice((0, 1, rng.randrange(256))))
    mp_max = rng.choice((30, 120, 999, rng.randrange(1, 0x10000)))
    put(cpu, 0x801B24FE, 2, mp_max)
    put(cpu, 0x801B2500, 2, rng.randrange(mp_max + 1))
    for a in (BOB, 0x801B2652, CROUCH, 0x801B2628, 0x801B262A, 0x801B262C,
              0x801B2620, 0x801B2622, 0x801B2624, 0x801B2618, 0x801B261A, 0x801B261C):
        put(cpu, a, 2, rng.randrange(0x10000))
    for a in (0x801B2610, 0x801B2614, 0x801B2616, 0x801B2608, 0x801B260C):
        put(cpu, a, 2, rng.randrange(0x10000))
    # the facing under 0x800: sub_80028e9c copies it into the view's yaw as
    # it stands, and the port's view yaw (view_angles) is the same angle in
    # -0x800..0x7ff -- one angle, not one halfword, from 0x800 up
    put(cpu, 0x801B2612, 2, rng.randrange(0x800))
    put(cpu, 0x801B24F8, 2, rng.choice((0x1000, 0x400, rng.randrange(0x10000))))
    put(cpu, 0x801B25E9, 1, rng.choice((0xFF, rng.randrange(256))))
    put(cpu, 0x801B24F5, 1, rng.randrange(256))
    put(cpu, 0x801B24F6, 2, rng.randrange(0x10000))
    for a in (0x801B2638, 0x801B263C, 0x801B2640):
        put(cpu, a, 4, rng.randrange(1 << 32))
    return []


# --- what is worn and wielded -------------------------------------------

READ_ENTRY_B, MODEL_INSTALL, VAB_LOAD = 0x8001A154, 0x80042C64, 0x80015CE0
# equip_weapon's model, FDAT.T entry 0x62 + id into model slot 0x20: the
# engine's (data/engine.json), which held.gd draws by the id -- run as nothing
WEAPON_STANDS = {READ_ENTRY_B: (None, 0), MODEL_INSTALL: (None, 0),
                 VAB_LOAD: ("vab_load", 3)}
EQUIP_ALLOW = {
    **{a: "player_recalc_stats' copy of 0x801b2584 into 0x801c12f0, which nothing the "
          "port has reads (vblank_tick's note)" for a in range(0x801C12F0, 0x801C12F4)},
    **{a: "equip_weapon's 0x801b259c, zeroed and read by nothing in the four executables"
       for a in range(0x801B259C, 0x801B25A0)},
}


def _strew_equipment(rng, cpu):
    """What player_recalc_stats reads, at random -- stat 36, the five skills,
    the curse, the three bonus timers, the weapon and the seven worn things
    (none, or any armour id), story flag 0x61 and the level block's byte 0,
    0x1a and 1 the more often -- and what it and its callers write, so that
    a write of what was there is seen: the ratings, the stat, the skills,
    the resistance, the records."""
    put(cpu, 0x801B2516, 2, rng.choice((20, rng.randrange(1000), rng.randrange(0x10000))))
    for k in range(5):
        put(cpu, 0x801B2518 + 2 * k, 2,
            rng.choice((0, 10, rng.randrange(1000), rng.randrange(0x10000))))
    for a in (0x801B255E, 0x801B256A, 0x801B256E, 0x801B2578):
        put(cpu, a, 2, rng.choice((0, 0, rng.randrange(1, 4), rng.randrange(0x400))))
    put(cpu, 0x801B25AF, 1, rng.choice((0xFF, rng.randrange(34))))
    for i in range(7):
        put(cpu, 0x801B25D4 + i, 1, rng.choice((0xFF, 0xFF, rng.randrange(34, 100))))
    put(cpu, 0x801BA9E9, 1, rng.choice((0, 1, 1, rng.randrange(256))))
    put(cpu, 0x8018FAD8, 1, rng.choice((0x1A, 0x1A, rng.randrange(28))))
    for a in range(0x801B2524, 0x801B2530, 2):
        put(cpu, a, 2, rng.randrange(0x10000))
    for a in range(0x801B2538, 0x801B255C, 2):
        put(cpu, a, 2, rng.randrange(0x10000))
    for a in range(0x801B25B8, 0x801B25D4, 4):
        put(cpu, a, 4, rng.randrange(1 << 32))


def make_equip_armour(rng, cpu):
    """The equipment strewn; an armour id or none into a slot -- the seven,
    or one past them (none written)."""
    _strew_equipment(rng, cpu)
    return [rng.choice((0xFF, rng.randrange(34, 100))),
            rng.choice((rng.randrange(7), rng.randrange(7), rng.randrange(256)))]


def make_equip_weapon(rng, cpu):
    """The equipment strewn, story flags 39 and 45 either way, and what
    equip_weapon writes strewn first -- the swing's pause, the meter, the
    strength, the clock, held_item_record, the combination's time, the
    guard; a weapon id or none."""
    _strew_equipment(rng, cpu)
    for a in (0x801BA9AF, 0x801BA9B5):
        put(cpu, a, 1, rng.choice((0, 0, 1, rng.randrange(256))))
    put(cpu, 0x801B24F3, 1, rng.randrange(256))
    for a in (0x801B2502, 0x801B2504, 0x801B25A4, 0x801B25AA):
        put(cpu, a, 2, rng.randrange(0x10000))
    # held_item_record as its one writer, equip_weapon, leaves it: the record
    # of the weapon in hand, or anything with none
    held = cpu.rd(0x801B25AF, 1)
    put(cpu, 0x801B2594, 4, rng.randrange(1 << 32) if held == 0xFF
        else 0x801D37A4 + 68 * held)
    put(cpu, 0x801B25B4, 1, rng.randrange(256))
    return [rng.choice((0xFF, rng.randrange(34), rng.randrange(34)))]


def make_save_fixup(rng, cpu):
    """save_loaded_fixup over a snapshot: the equipment strewn as for
    equip_weapon, the two spells in hand (a bank's, none, or anything), the
    button's thing, the three bonus timers, the place, and the two control
    schemes."""
    make_equip_weapon(rng, cpu)
    for a in (0x801B256C,):
        put(cpu, a, 2, rng.choice((0, 0, rng.randrange(1, 0x400))))
    # the two spells in hand: a bank's, none, or anything; not both in the
    # same bank slot (vab_load is stood in for here, and the game's own would
    # find the slot loaded when the second came to it)
    banks = (0xFF, 0xFF, 4, 5, 8, 9, 11, 12, 15, 16, 17, 21)
    bank_slot = {4: 3, 5: 4, 8: 5, 9: 5, 11: 7, 12: 8, 15: 9, 16: 10, 17: 11,
                 21: 13}
    a = rng.choice(banks + (rng.randrange(0x60),))
    b = rng.choice(banks + (rng.randrange(0x60),))
    if a in bank_slot and b in bank_slot and bank_slot[a] == bank_slot[b]:
        b = 0xFF
    put(cpu, 0x801B25AB, 1, a)
    put(cpu, 0x801B25AC, 1, b)
    put(cpu, 0x801B25AD, 1, rng.randrange(256))
    # the facing under 0x800, as make_restore keeps it: the view's yaw is the
    # same angle in -0x800..0x7ff, not one halfword from 0x800 up
    put(cpu, 0x801B2612, 2, rng.randrange(0x800))
    for i, v in enumerate((rng.randrange(-0x100000, 0x100000),
                           rng.randrange(-0x10000, 0x10000),
                           rng.randrange(-0x100000, 0x100000))):
        put(cpu, POS + 4 * i, 4, v)
    put(cpu, 0x801B25E2, 1, rng.randrange(4))
    put(cpu, 0x801B25E3, 1, rng.randrange(7))
    return []


def make_new_character(rng, cpu):
    """The player strewn as for player_restore and the equipment as for
    equip_weapon, and everything else new_character writes: the character's
    block (the experience, the next level's, the mark, the level, 0x801b2530,
    0x801b2522, the gold), the minutes, what is cast, the hand's three and
    the spells' learnt bytes."""
    make_restore(rng, cpu)
    make_equip_weapon(rng, cpu)
    for a in (0x801B24E4, 0x801B24E8, 0x801B24EC, 0x801B2534, 0x801B2588):
        put(cpu, a, 4, rng.choice((0, rng.randrange(100000), rng.randrange(1 << 32))))
    put(cpu, 0x801B24F0, 1, rng.randrange(1, 256))
    for a in (0x801B2530, 0x801B2522, 0x801B2658, 0x801B265A, 0x801B2644):
        put(cpu, a, 2, rng.randrange(0x10000))
    k = rng.choice((-1, rng.randrange(0x60)))
    put(cpu, 0x801B2590, 4, 0 if k < 0 else 0x801B77EC + 24 * k)
    for a in (0x801B25AB, 0x801B25AC, 0x801B25AD):
        put(cpu, a, 1, rng.randrange(256))
    for k in range(0x60):
        put(cpu, 0x801B77EC + 24 * k, 1, rng.choice((0, 1)))
    return []


def make_clear_movement(rng, cpu):
    """clear_movement_state over a snapshot: the five speeds and their
    magnitude, the turn and pitch rates strewn; the attack, action, use and
    map slots and this frame's button word too."""
    for a in (0x801B2646, 0x801B2648, 0x801B264A, 0x801B264C, 0x801B264E):
        put(cpu, a, 2, rng.choice((0, rng.randrange(1, 0x400), rng.randrange(0x10000))))
    for a in (0x80081870, 0x80081874, 0x80081876, 0x80081880):
        put(cpu, a, 2, rng.choice((0, 0x10, 0x20, 0x40, 0x80, rng.randrange(0x10000))))
    put(cpu, 0x801B265C, 2, rng.choice((0, 0xFFFF, rng.randrange(0x10000))))
    return []


def make_item_consume(rng, cpu):
    """item_consume over a snapshot: the eight eaten things, the two fruits
    and the flask strewn in inventory_a's counts; HP and MP and their most,
    the poison, the paralysis, the slowing, the curse and the darkness with
    their levels at random; an eaten thing, a fruit, the flask or one of the
    ids that are left."""
    for i in (0x68, 0x69, 0x6A, 0x6B, 0x6C, 0x6D, 0x6F, 0x70, 0x76, 0x77, 0x78):
        put(cpu, 0x800C85E8 + i, 1, rng.choice((0, 0, 1, 1, 2, rng.randrange(3, 256))))
    hp_max = rng.choice((1, 50, 120, 999, 0xFF00, 0xFFFF, rng.randrange(0x10000)))
    put(cpu, 0x801B24FA, 2, hp_max)
    put(cpu, 0x801B24FC, 2, rng.choice((0, hp_max, 0xFFFE, rng.randrange(0x10000))))
    mp_max = rng.choice((0, 30, 120, 999, 0xFFFF, rng.randrange(0x10000)))
    put(cpu, 0x801B24FE, 2, mp_max)
    put(cpu, 0x801B2500, 2, rng.choice((0, mp_max, 0xFFFE, rng.randrange(0x10000))))
    put(cpu, 0x801B255C, 2, rng.choice((0, 1, 0x384, rng.randrange(0x10000))))
    for a in (0x801B2566, 0x801B2568):
        put(cpu, a, 2, rng.choice((0, 1, 0x40, 0x41, 0x100, 0x8000, 0xFFFF,
                                   rng.randrange(0x10000))))
    for a in (0x801B255E, 0x801B2560, 0x801B2562, 0x801B2564):
        put(cpu, a, 2, rng.choice((0, 0, 1, 0x40, 0x41, 0x100, 0x8000, 0xFFFF,
                                   rng.randrange(0x10000))))
    return [rng.choice((0x68, 0x69, 0x6A, 0x6B, 0x6C, 0x6D, 0x6F, 0x70, 0x77, 0x78,
                        0x6E, 0x71, 0x72, 0x73, 0x74, 0x75, 0x76,
                        rng.choice(tuple(range(0x68, 0x79)))))]


def make_reset_story(rng, cpu):
    """What reset_story_flags writes, strewn first so that a write of what
    was there is seen: the flags, level_state and its index, the pack."""
    for a in range(0x801BA988, 0x801BAA88, 4):
        put(cpu, a, 4, rng.randrange(1 << 32))
    for a in range(0x801BAA88, 0x801BFAC8, 4):
        put(cpu, a, 4, rng.choice((0, rng.randrange(1 << 32))))
    for a in range(0x800C85E8, 0x800C8714, 4):
        put(cpu, a, 4, rng.randrange(1 << 32))
    return []


def make_object_lerp(rng, cpu):
    """object_lerp's six: a slot of the object table, and in the argument
    area a place to come from and one to go to -- within the grid or about
    it, as object_give hands them -- and two angle triples, either `from`
    left out (0) at times; t from 0 to 0x1000, its two ends the more often."""
    rec = OBJECT + mipsrun.OBJECT_STRIDE * rng.randrange(396)
    for o in range(0x14, 0x2A):
        put(cpu, rec + o, 1, rng.randrange(256))
    at = ARGS
    for i in range(6):
        put(cpu, at + 4 * i, 4, rng.choice((rng.randrange(-0x10000, 0x90000),
                                             rng.randrange(-0x8000, 0x8000))))
    for i in range(6):
        put(cpu, at + 0x18 + 2 * i, 2, rng.randrange(0x10000))
    t = rng.choice((0, 0x1000, rng.randrange(0x1001), rng.randrange(0x1001)))
    return [rec, rng.choice((at, at, 0)), at + 0xC, rng.choice((at + 0x18, at + 0x18, 0)),
            at + 0x1E, t]


# --- the objects' arms --------------------------------------------------

OBJECT = mipsrun.OBJECT_TABLE
SPLASH = 0x80056268              # sub_80056268, a splash where the water is


def _record(args):
    """A case's context for one slot's arm (its argument): its whole record."""
    return [(OBJECT + mipsrun.OBJECT_STRIDE * args[0], mipsrun.OBJECT_STRIDE)]


EFFECT_SPAWN = 0x80053C84
OBJECT_SOUND = 0x8004482C


def _s16(v):
    return v - 0x10000 if v & 0x8000 else v


def _spawn_args(c):
    """What effect_spawn is handed, as the bytes its pointers name: a0, a1, the
    kind, the point's three words, the velocity's three halfwords (the fifth
    argument) and the angles' (the sixth)."""
    sp = c.r[29]
    vp, ap = c.rd(sp + 0x10, 4), c.rd(sp + 0x14, 4)
    return ([c.r[4] & 0xFFFFFFFF, c.r[5] & 0xFFFFFFFF, c.r[6] & 0xFFFFFFFF]
            + [mipsrun.s32(c.rd(c.r[7] + 4 * i, 4)) for i in range(3)]
            + [_s16(c.rd(vp + 2 * i, 2)) for i in range(3)]
            + [c.rd(ap + 2 * i, 2) for i in range(3)])


def _save_spawn(c):
    """save_loaded_fixup's effect_spawn: a0, a1, the kind, the three words of
    the place, and the 0 or 1 its second stack word gives the paired marks
    (not the single 0x1b's stale word)."""
    sp = c.r[29]
    return ([c.r[4] & 0xFFFFFFFF, c.r[5] & 0xFFFFFFFF, c.r[6] & 0xFFFFFFFF]
            + [mipsrun.s32(c.rd(c.r[7] + 4 * i, 4)) for i in range(3)]
            + [c.rd(sp + 0x14, 4) if (c.r[6] & 0xFFFFFFFF) != 0x1B else 0])


def make_lid(rng, cpu):
    """A chest of level 0 by opcode 6: its state, lock, lid angle, spring,
    trap and yaw at random, the player about it; the case carries the
    record of what it holds too."""
    import objload
    L = objload.Load(0)
    chests = [k for k, r in sorted(L.recs.items()) if r["cls"] == 0x06]
    k = rng.choice(chests)
    at = OBJECT + mipsrun.OBJECT_STRIDE * k
    put(cpu, at + 8, 2, rng.choice((0, 1, 2, 2, 2, 3)))
    put(cpu, at + 0x38, 1, rng.choice((0xFE, 0xFE, 0xFF, rng.randrange(256))))
    put(cpu, at + 0x24, 2, rng.choice((0, 0xA00, 0xFEC, rng.randrange(0x1000))))
    put(cpu, at + 0x26, 2, rng.choice((0, 0x400, 0x800, rng.randrange(0x1000))))
    put(cpu, at + 0x40, 2, rng.choice((0, -0x10, rng.randrange(-0x40, 0x40))))
    put(cpu, at + 0x3C, 1, rng.choice((0xFF, 0xFF, 0)))
    x, y, z = (mipsrun.s32(cpu.rd(at + 0x14 + 4 * i, 4)) for i in range(3))
    for i, v in enumerate((x + rng.randrange(-4000, 4000), y + rng.randrange(-800, 800),
                           z + rng.randrange(-4000, 4000))):
        put(cpu, POS + 4 * i, 4, v)
    inside = cpu.rd(at + 0x3A, 2)
    cpu.more_context = [(POS, 12)] + ([(OBJECT + mipsrun.OBJECT_STRIDE * inside,
                                        mipsrun.OBJECT_STRIDE)] if inside < 396 else [])
    return [k]


SCRIPT_SPEAKER, STORY_FLAGS, SCRIPT_STATE = 0x801BAA2E, 0x801BA988, 0x801B2530
SCRIPT_KIND = 77                     # an entity's row the cases lay a talker in
_talks = []


def make_script(rng, cpu):
    """script_interpreter whole over every conversation of the disc, one after
    another: the block laid in the argument area, an entity's row and an
    actor of it; the story flags the script tests at the value it asks or
    not, the pc one a call or some leave (tools/talk.py), the retry flag,
    the speaker, the actor's clock, step and animation strewn; at each line
    the buttons with USE or without (extra.uses), the shop, the sage and the
    inn with an answer (extra.answer), the level's entry 4 logged."""
    import escript
    import talk
    if not _talks:
        for lv, k, rec, h, code in escript.conversations():
            _talks.append((lv, k, rec[0], dict(h), bytes(code)))
    made = getattr(make_script, "made", 0)
    make_script.made = made + 1
    lv, k, kind, h, code = _talks[made % len(_talks)]
    flags = [0] * 256
    for i in range(len(code) - 3):
        if code[i] == 0xF9:
            flags[code[i + 1]] = rng.choice((code[i + 2], code[i + 2], 0, 1, rng.randrange(256)))
        if code[i] == 0xFE or code[i] == 0xF9:
            for j in range(i + 1, min(i + 4, len(code))):
                if rng.random() < 0.3:
                    flags[code[j]] = rng.randrange(3)
    state = {"pc": 0, "retry": 0}
    sc = {"code": list(code) + [0xFF], "header": h}
    fl, sp = list(flags), -1
    for _ in range(rng.randrange(5)):
        try:
            _s, _h, sp, _w = talk.call(sc, state, fl, sp, 9, lambda i: rng.random() < 0.7)
        except IndexError:
            state = {"pc": 0, "retry": 0}
            break
    if rng.random() < 0.6:
        flags = fl
    if 0xF0 in code[state["pc"]:] and rng.random() < 0.3:      # set by 0xf0 alone, so one lies ahead
        state["retry"] = 1
    svc = h["service"]
    if rng.random() < 0.15:
        svc = rng.choice((0xFF, 0x03, 0x10, 0x21, 0x30, 0x42, 0x55))
    block = bytes([0x70, h["anim"]]) + bytes(6) + h["anim_arg"].to_bytes(2, "little") + bytes(2) \
        + h["talk"].to_bytes(2, "little") + h["end_arg"].to_bytes(2, "little") \
        + bytes([state["pc"] & 0xFF, h["end_anim"], svc, state["retry"]]) + code + b"\xff"
    for i, b in enumerate(block):
        put(cpu, ARGS + i, 1, b)
    a = ACTOR_TABLE + ACTOR_STRIDE * 5
    row = ENTITY_TABLE + 120 * SCRIPT_KIND
    model = rng.choice((9, 9, 0x31))
    for at, w, v in ((row, 1, kind), (row + 0x38, 4, ARGS), (a + 1, 1, model), (a + 2, 1, SCRIPT_KIND),
                     (a + 0xC, 1, rng.randrange(256)), (a + 0x18, 2, rng.choice((0, 0, rng.randrange(0x1000)))),
                     (a + 0x66, 2, rng.randrange(0x200)), (SCRIPT_SPEAKER, 1, rng.choice((9, 0x31, 0xFF))),
                     (SCRIPT_STATE, 2, rng.choice((4, 4, 0, 3)))):
        put(cpu, at, w, v)
    for i in range(128):
        put(cpu, STORY_FLAGS + i, 1, flags[i])
    use = cpu.rd(0x80081876, 2)
    answer = rng.choice((-1, 0, 3))
    cpu.extra = {"header": dict(h, service=svc), "code": list(code) + [0xFF], "uses": [], "answer": answer,
                 "flags": flags[:128], "actor": [model, cpu.rd(a + 0xC, 1), cpu.rd(a + 0x18, 2), cpu.rd(a + 0x66, 2)],
                 "kind": kind, "speaker": cpu.rd(SCRIPT_SPEAKER, 1), "wis": cpu.rd(SCRIPT_STATE, 2),
                 "pc": state["pc"], "retry": state["retry"]}

    def page(c):
        c.calls.append(["load_entry", c.r[4], c.r[5]])
        if c.r[4] == 7:
            held = rng.random() < 0.7
            cpu.extra["uses"].append(int(held))
            mipsrun.CPU.wr(c, 0x801B265C, 2, (use if held else 0) | rng.choice((0, 0x10)))   # the pad, not the routine's
        return 0
    cpu.hooks[0x800441D4] = page
    cpu.hooks[0x8005C0D4] = lambda c: c.calls.append(
        ["animate", c.r[5], _s16(c.r[6] & 0xFFFF), _s16(c.r[7] & 0xFFFF), c.rd(c.r[29] + 0x10, 4)]) or 0
    cpu.hooks[cpu.rd(cpu.rd(0x8018FAE0, 4) + 0x10, 4)] = lambda c: c.calls.append(["hook", c.r[5]]) or 0
    cpu.hooks[0x80021AAC] = lambda c: (c.calls.append(["sage"]), answer & 0xFFFFFFFF)[1]
    cpu.hooks[0x8002200C] = lambda c: (c.calls.append(["inn", c.r[4]]), answer & 0xFFFFFFFF)[1]
    cpu.more_context = [(a, ACTOR_STRIDE), (SCRIPT_SPEAKER, 1)]
    return [a]


COLLIDE_QUERY = 0x80033F38
STAMP_TABLE = 0x800443C8


def make_opens(op):
    """A door by opcode `op` -- a gate (2), a lift door (3 to 5) or a big
    chest (7) -- one of the level's own, at random: its state among those it
    has, its counter about each value it turns on, the lock, +0, the yaw, and
    collide_query's answer about the doorway, which the case carries
    (extra.clear) with the addresses of its two stamp tables."""
    def make(rng, cpu):
        import objload
        slots = [k for k in range(396) if cpu.rd(OBJECT + mipsrun.OBJECT_STRIDE * k + 4, 1) == op]
        k = rng.choice(slots)
        at = OBJECT + mipsrun.OBJECT_STRIDE * k
        states = {7: (0, 1, 1, 2, 2, 3)}.get(op, (0, 1, 1, 1, 2, 0x13, 0x14, 0x14, 0x15, 0x15))
        put(cpu, at + 8, 2, rng.choice(states))
        put(cpu, at + 0xA, 2, rng.choice((0, 0x48, 0xBD0, 0xC18, 0xF7F, 0xF80, 0xFC0, 0xFFF,
                                          rng.randrange(0x1000))))
        put(cpu, at + 0x38, 1, rng.choice((0xFE, 0xFE, 0xFF, 0x97, 0xA0, rng.randrange(256))))
        put(cpu, at + 3, 1, rng.randrange(256))
        put(cpu, at, 1, rng.choice((1, 2, 2)))
        put(cpu, at + 0x26, 2, rng.choice((0, 0x400, 0x800, 0xC00)))
        clear = rng.random() < 0.7
        cpu.extra = {"clear": clear, "tables": list(objload.DOOR_TABLES.get(op, (0, 0)))}

        def query(c):
            c.calls.append(["collide_query"] + [c.r[4 + i] & 0xFFFFFFFF for i in range(4)]
                           + [c.rd(c.r[29] + 0x10 + 4 * i, 4) for i in range(2)])
            return 0 if clear else 0x80
        cpu.hooks[COLLIDE_QUERY] = query
        if op == 7:
            inside = cpu.rd(at + 0x3A, 2)
            x, z = (cpu.rd(at + o, 4) >> 11 for o in (0x14, 0x1C))
            cpu.more_context = [(mipsrun.LEVEL_GRID + 10 * (80 * z + x), 10)] + (
                [(OBJECT + mipsrun.OBJECT_STRIDE * inside, mipsrun.OBJECT_STRIDE)]
                if inside < 396 else [])
        return [k]
    return make


SWING_SAVED = 0x8009C3DC         # $gp+0x1c8, the facing USE found opcode 1's door at
VIEW_NOW, STRAFE_SPEED, FORWARD_SPEED = 0x801AEC5E, 0x801B2646, 0x801B2648


def make_swing(rng, cpu):
    """A door of one leaf (opcode 1), one of the level's own: the state, the
    counter about each value it turns on, the yaw it stands at and the yaw it
    swung to, +3 (its bit 7 the depth bias), the player about it with the
    facing found and the one kept, and collide_query's answer (extra.clear)."""
    slots = [k for k in range(396) if cpu.rd(OBJECT + mipsrun.OBJECT_STRIDE * k + 4, 1) == 1]
    k = rng.choice(slots)
    at = OBJECT + mipsrun.OBJECT_STRIDE * k
    put(cpu, at + 8, 2, rng.choice((0, 1, 1, 2, 2, 2, 2, 2)))
    put(cpu, at + 0x40, 2, rng.choice((0, 1, 0x13, 0x14, 0x15, 0x17, 0x18, 0x19, 0x1E, 0x1F, 0x20,
                                       0x118, 0x12B, 0x12C, 0x12C, 0x12C, 0x12D, 0x14B, 0x14C,
                                       0x3E7, 0xFFFF, rng.randrange(0x14D), rng.randrange(0x18))))
    yaw0 = rng.choice((0, 0x400, 0x800, 0xC00, 0xFC00, rng.randrange(0x10000)))
    put(cpu, at + 0x42, 2, yaw0)
    put(cpu, at + 0x26, 2, yaw0 + 0x20 * rng.randrange(0x21))
    put(cpu, at + 3, 1, rng.randrange(256))
    x, z = (mipsrun.s32(cpu.rd(at + o, 4)) for o in (0x14, 0x1C))
    put(cpu, POS, 4, x + rng.randrange(-0xC00, 0xC00))
    put(cpu, POS + 8, 4, z + rng.randrange(-0xC00, 0xC00))
    look = (yaw0 + 0x800 + rng.choice((0, rng.randrange(-0x500, 0x500)))) & 0xFFFF
    put(cpu, VIEW_NOW, 2, look)
    put(cpu, SWING_SAVED, 2, rng.choice((look, rng.randrange(0x10000))))
    put(cpu, STRAFE_SPEED, 2, rng.randrange(1, 0x100))
    put(cpu, FORWARD_SPEED, 2, rng.randrange(1, 0x100))
    clear = rng.random() < 0.6
    cpu.extra = {"clear": clear}
    cpu.more_context = [(POS, 12), (VIEW_NOW, 2), (SWING_SAVED, 2), (STRAFE_SPEED, 4)]

    def query(c):
        c.calls.append(["collide_query"] + [c.r[4 + i] & 0xFFFFFFFF for i in range(4)]
                       + [c.rd(c.r[29] + 0x10 + 4 * i, 4) for i in range(2)])
        return 0 if clear else 0x40
    cpu.hooks[COLLIDE_QUERY] = query
    return [k]


def _table_args(c):
    """stamp_table's seven: +0, x and z, the angle, the table, its half, the flag."""
    sp = c.r[29]
    return [c.r[4 + i] & 0xFFFFFFFF for i in range(4)] + [c.rd(sp + 0x10 + 4 * i, 4) for i in range(3)]


ZONE_VIEW, SKY_ON = 0x801AEAE9, 0x801AEAEA


def make_zone(rng, cpu):
    """Opcode 0xe3 over a level's zones: the player in, about its edge or
    out, the two bytes strewn; the case says what they were (extra)."""
    k = rng.choice(_slots_of(cpu, (0xE3,)))
    at = OBJECT + mipsrun.OBJECT_STRIDE * k
    if rng.random() < 0.5:
        for o in (0x38, 0x39, 0x3A, 0x3B):
            put(cpu, at + o, 1, rng.choice((0, 1, 2, 5, 0x28, rng.randrange(256))))
    cx, cz = (mipsrun.s32(cpu.rd(at + o, 4)) for o in (0x14, 0x1C))
    w, h = cpu.rd(at + 0x38, 1), cpu.rd(at + 0x39, 1)
    put(cpu, POS, 4, cx + rng.choice((0, rng.randrange(-(w + 3) << 11, (w + 3) << 11))))
    put(cpu, POS + 4, 4, -rng.randrange(0x8000))
    put(cpu, POS + 8, 4, cz + rng.choice((0, rng.randrange(-(h + 3) << 11, (h + 3) << 11))))
    was = [rng.randrange(256), rng.randrange(256)]
    put(cpu, ZONE_VIEW, 1, was[0])
    put(cpu, SKY_ON, 1, was[1])
    cpu.extra = {"was": was}
    cpu.more_context = [(POS, 12), (ZONE_VIEW, 2)]
    return [k]


def make_fall(op):
    """A thing of level 0 falling by opcode `op` (0x60, 0x61 or 0x62): one of
    the level's own records of class 0x40 put to the opcode, a state it has
    one for, a place over the level's cells and a height above their floors,
    the speed (+0x3e), the angles, the angle of rest (+0x2a) and +0 at random."""
    def make(rng, cpu):
        import objload
        L = objload.Load(0)
        things = [k for k, r in sorted(L.recs.items()) if r["cls"] == 0x40]
        k = rng.choice(things)
        at = OBJECT + mipsrun.OBJECT_STRIDE * k
        put(cpu, at + 4, 1, op)
        put(cpu, at, 1, rng.choice((1, 2, 2, rng.randrange(256))))
        states = {0x60: (0, 0, 1), 0x61: (0, 0, 5), 0x62: (0, 1, 2, 2, 7)}[op]
        put(cpu, at + 8, 2, rng.choice(states))
        cx, cz = rng.randrange(1, 79), rng.randrange(1, 79)
        put(cpu, at + 0x14, 4, (cx << 11) + rng.randrange(2048))
        put(cpu, at + 0x18, 4, -rng.randrange(0x3000) + rng.choice((0, 0, 0x400)))
        put(cpu, at + 0x1C, 4, (cz << 11) + rng.randrange(2048))
        put(cpu, at + 0x3E, 2, rng.choice((0, 0x10, 0x60, rng.randrange(-0x200, 0x200))))
        for i in range(3):
            put(cpu, at + 0x24 + 2 * i, 2, rng.choice((0, 0x400, rng.randrange(0x1000))))
        put(cpu, at + 0x2A, 2, rng.choice((0, 0x400)))
        return [k]
    return make


STEP = 0x801B2600                # the player's last step, x y z halfwords


def make_aim(rng, cpu):
    """sub_80046dcc over random aims: an object's angles (a slot of level 0's
    table), the player's place and step, the point, the speed, the pitch (-1
    or given), the limit and how many times."""
    _player(rng, cpu)
    for i in range(3):
        put(cpu, STEP + 2 * i, 2, rng.randrange(-0x200, 0x200))
    k = rng.randrange(350)
    at = OBJECT + mipsrun.OBJECT_STRIDE * k
    for i in range(3):
        put(cpu, at + 0x24 + 2 * i, 2, rng.choice((0, 0x400, 0xa00, rng.randrange(0x1000))))
    px, py, pz = (cpu.rd(POS + 4 * i, 4) for i in range(3))
    px, py, pz = (mipsrun.s32(v) for v in (px, py, pz))
    for i, v in enumerate((px + rng.randrange(-6000, 6000), py + rng.randrange(-3000, 1000),
                           pz + rng.randrange(-6000, 6000))):
        put(cpu, ARGS + 4 * i, 4, v)
    speed = rng.choice((0x190, 0x190, rng.randrange(0x40, 0x400)))
    pitch = rng.choice((-1, -1, rng.randrange(0x1000)))
    limit = rng.choice((0x400, 0x400, rng.randrange(0x100, 0x800)))
    n = rng.choice((1, 1, 2, 3))
    return [at, POS, speed, ARGS, ARGS + 0x20, pitch & 0xFFFFFFFF, limit, n]


def _out_aim(args):
    return [(ARGS + 0x20, 6)]


def make_player_near(rng, cpu):
    """sub_8002b80c over random asks: the player's place strewn, a point about
    it -- within the radius and past it, at any height, since the routine
    asks none -- the yaw a halfword as effect_seek hands it, the radius
    0x5dc0 as effect_seek asks or another, and the cone 0x1000 as it asks or
    a narrower one, so the bearing's test is run both ways."""
    px, py, pz = _player(rng, cpu)
    r = rng.choice((0x5DC0, 0x5DC0, rng.randrange(0x100, 0x8000)))
    far = r + 0x1000
    for i, v in enumerate((px + rng.randrange(-far, far), py + rng.randrange(-0x8000, 0x8000),
                           pz + rng.randrange(-far, far))):
        put(cpu, ARGS + 4 * i, 4, v)
    yaw = mipsrun.s32(rng.randrange(0x10000) << 16) >> 16
    cone = rng.choice((0x1000, 0x1000, rng.randrange(0x900)))
    return [ARGS, yaw & 0xFFFFFFFF, r, cone]


PAD_READ, RENDER_FRAME, MODEL_PTR = 0x800785AC, 0x800422B8, 0x800405E8
FIND_FREE_SLOT, LEVEL_HOOKS = 0x80046034, 0x8018FAE0
VIEW_ANGLES, PLAYER_FACING_NOW, GOLD_WORD = 0x801B2608, 0x801AEC5E, 0x801B2534
INVENTORY_A, INVENTORY_B, LEVEL_BYTE = 0x800C85E8, 0x800C867E, 0x8018FAD8


def make_object_give(rng, cpu):
    """object_give whole, over a level's things (class 0x40): one of them
    handed over, or -- one time in three -- a type alone, a gift, made in a
    slot find_free_slot is said to answer; its lock, the gold, a key on its
    pedestal with the gate's state, a type 0x85 on level 7, its place and
    angles, the player's place, pitch and yaw, the two counts of the pack
    strewn. The pad is a script: held or not as it comes, then nothing, then
    a button at a frame of the flight or the spin, USE or another (extra.pad,
    a word a read). render_frame is asked for the record as it would draw it
    -- the place, the angles, +0xe -- and the view's pitch."""
    things = [k for k in range(396) if (lambda a: cpu.rd(a + 6, 2) < 0xFF and cpu.rd(a, 1)
              and cpu.rd(OBJECT_TYPES + 24 * cpu.rd(a + 6, 2), 1) == 0x40)(OBJECT + 68 * k)]
    k = rng.choice(things)
    at = OBJECT + mipsrun.OBJECT_STRIDE * k
    gift = rng.random() < 0.34
    typ = cpu.rd(at + 6, 2)
    level = cpu.rd(LEVEL_BYTE, 1)
    link = None
    if gift:
        k = rng.randrange(350, 360)
        at = OBJECT + mipsrun.OBJECT_STRIDE * k
        for o in range(68):
            put(cpu, at + o, 1, rng.randrange(256))
        typ = rng.choice((typ, 0x74, 0x93, 0x94, 0x52, 0x83, 0x95))
    else:
        put(cpu, at + 0x38, 1, rng.choice((0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFE, 0)))
        typ = rng.choice((typ, typ, typ, 0x93, 0x94, 0x95, 0x85, 0x86, 0x8D))
        put(cpu, at + 6, 2, typ)
        if typ == 0x85:
            level = rng.choice((7, 7, level))
            put(cpu, LEVEL_BYTE, 1, level)
        if typ in (0x86, 0x8D):
            put(cpu, at + 4, 1, rng.choice((0x70, 0x70, 0xFF)))
            ped, gate = rng.sample(range(100, 300), 2)
            put(cpu, at + 0x40, 2, ped)
            put(cpu, OBJECT + 68 * ped + 0x3B, 1, gate & 0xFF)
            gate &= 0xFF
            if ped != k and gate != k and gate != ped:
                put(cpu, OBJECT + 68 * gate + 4, 1, rng.choice((2, 2, 3)))
                put(cpu, OBJECT + 68 * gate + 8, 2, rng.choice((0, 1, 2)))
            link = gate
        for o in range(3):
            put(cpu, at + 0x24 + 2 * o, 2, rng.randrange(0x1000))
        put(cpu, at + 0xE, 2, rng.choice((0, 0xC8, rng.randrange(-0x200, 0x200))))
        put(cpu, at + 0x3A, 2, rng.randrange(0x400))
    x, y, z = (mipsrun.s32(cpu.rd(at + 0x14 + 4 * i, 4)) for i in range(3)) if not gift else (
        rng.randrange(0x4000, 0x24000), -rng.randrange(0x4000), rng.randrange(0x4000, 0x24000))
    for i, v in enumerate((x + rng.randrange(-0xA00, 0xA00), y + rng.randrange(-0x400, 0x800),
                           z + rng.randrange(-0xA00, 0xA00))):
        put(cpu, POS + 4 * i, 4, v)
    yaw = rng.randrange(0x1000)
    put(cpu, VIEW_ANGLES, 2, rng.choice((0, 0, 0xFFF, 0x100, 0xE80, rng.randrange(-0x400, 0x400))))
    put(cpu, VIEW_ANGLES + 2, 2, yaw)
    put(cpu, PLAYER_FACING_NOW, 2, yaw)
    put(cpu, PLAYER_FACING, 2, yaw if rng.random() < 0.5 or typ != 0x85 else
        cpu.rd(at + 0x26, 2) + 0x800 + rng.randrange(-0x180, 0x180))
    room = rng.choice(((3, 0), (99, 5), (99, 99), (99, 99), (0x5F, 0), (0x62, 98), (0x5B, 0)))
    put(cpu, INVENTORY_A + (typ & 0xFF), 1, room[0])
    put(cpu, INVENTORY_B + (typ & 0xFF), 1, room[1])
    for t in (0x93, 0x94):
        cpu.rd(INVENTORY_A + t, 1)
    use = cpu.rd(0x80081876, 2)
    press = rng.choice((use, use, use, 0x10, use | 0x10))
    held = rng.choice((0, 0, use, 0x4000))
    script = [held] * rng.randrange(1, 5) + [0] * rng.choice((1, 3, 9, 10, 14, 25)) + [press]
    cpu.extra = {"pad": [], "use": use, "slot": k, "gift": int(gift), "type": typ, "gate": -1 if link is None else link}

    def pad(c):
        n = len(cpu.extra["pad"])
        v = script[n] if n < len(script) else press
        cpu.extra["pad"].append(v)
        return v
    cpu.hooks[PAD_READ] = pad
    seed = [rng.randrange(1 << 32)]
    cpu.extra["seed"] = seed[0]

    def roll(c):                                 # the BIOS's rand, KFRand's rule
        seed[0] = (seed[0] * 0x41C64E6D + 0x3039) & 0xFFFFFFFF
        return (seed[0] >> 16) & 0x7FFF
    cpu.hooks[RAND] = roll

    def frame(c):
        c.calls.append(["frame"] + [mipsrun.s32(c.rd(at + 0x14 + 4 * i, 4)) for i in range(3)]
                       + [c.rd(at + 0x24 + 2 * i, 2) for i in range(3)] + [c.rd(at + 0xE, 2)]
                       + [c.rd(VIEW_ANGLES, 2)])
        return 0
    cpu.hooks[RENDER_FRAME] = frame
    cpu.hooks[FIND_FREE_SLOT] = lambda c: at
    cpu.hooks[MODEL_PTR] = lambda c: (c.wr(c.r[5], 4, 1), 0)[1]
    cpu.hooks[cpu.rd(cpu.rd(LEVEL_HOOKS, 4) + 0x18, 4)] = lambda c: 0
    t = typ & 0xFF
    cpu.more_context = [(at, 68), (INVENTORY_A, 300), (GOLD_WORD, 4), (POS, 12), (VIEW_ANGLES, 6),
                        (PLAYER_FACING_NOW, 2), (PLAYER_FACING, 2), (LEVEL_BYTE, 1),
                        (OBJECT_TYPES + 24 * typ, 24)]
    return [0 if gift else at, typ]


# object_interact's walk, the arms with frames of their own stood in for
INTERACT_STAND = {
    0x80041EEC: ("announce", 1),
    0x8005DB30: ("object_give", 1),
    0x800441D4: ("load_entry", 2),
    0x8005D948: ("flash", lambda c: [c.r[4], c.r[5], c.r[6], c.r[7], c.rd(c.r[29] + 0x10, 4),
                                     c.rd(c.r[29] + 0x14, 4), c.rd(c.r[29] + 0x18, 4)]),
    0x8002AA54: ("cure", 1),
    0x8002B6F0: ("clear", 0),                  # clear_movement_state
    0x80019AB4: ("res_wait", 0),
    0x8001BEA8: ("map_mark_seen", 0),
    0x80018FBC: ("block_zero", 3),
    0x8005EFD4: ("level_state_write", 1),
    0x80030568: ("render_frame_bare", 0),
    0x8002008C: ("menu_save", 0),
    0x8005C308: ("script_interpreter", 1),
}
INTERACT_SPOT = 0x8004D644                     # actor_spot_taken: no one to talk to
# the classes object_interact has an arm for, which the cases put the player before
INTERACT_CLASSES = (0, 1, 2, 3, 4, 5, 6, 7, 8, 0x0D, 0x0E, 0x12, 0x14, 0x16, 0x17, 0x1B, 0x40,
                    0x51, 0x52, 0x53, 0x57, 0xA5, 0xFF)
INTERACT_LOCKS = (0xFF, 0xFF, 0xFF, 0xFF, 0xFE, 0xFE, 0xF1, 0xF0, 0x96, 0x98, 0x9A, 0xF2, 0xFD,
                  0x88, 0x00)


def make_interact(rng, cpu):
    """object_interact over a level's table as its loader leaves it: the
    player put before one of its objects of a class object_interact answers
    -- a door, a lift, a lid, a chest, a seal, a thing, a page, the save
    point, a fountain, a trap, a lever, a banner -- or now and then any, near
    it, at the edge of its reach or past it, facing it or not quite; its
    state, lock, +0x3d and +0x3e strewn, the fountains' yaw, and
    level_change_busy now and then. No one to talk to (actor_spot_taken
    answers -1); the level's entry 0 stood in for, as the arms' calls."""
    import barrels
    import movement
    objs = []
    for k in range(396):
        rec = mipsrun.OBJECT_TABLE + mipsrun.OBJECT_STRIDE * k
        t = cpu.rd(rec + 6, 2)
        if t != 0xFF:
            objs.append((k, t, cpu.rd(mipsrun.OBJECT_TYPES + 24 * t, 1)))
    answering = [o for o in objs if o[2] in INTERACT_CLASSES and o[2] != 0xFF
                 or o[1] in (0xF8, 0xF9)]
    if not objs:                                # a level that places nothing: the walk ends at once
        for i, v in enumerate((rng.randrange(80 << 11), -rng.randrange(0x4000), rng.randrange(80 << 11))):
            put(cpu, ARGS + 4 * i, 4, v)
        put(cpu, ARGS + 0x12, 2, rng.randrange(0x1000))
        cpu.hooks[INTERACT_SPOT] = lambda c: 0xFFFFFFFF
        cpu.hooks[barrels.overlay_entry(cpu)] = lambda c: c.calls.append(["entry0"])
        return [ARGS, ARGS + 0x10]
    by_class = {}
    for o in answering:
        by_class.setdefault(0xF8 if o[1] in (0xF8, 0xF9) else o[2], []).append(o)
    if by_class and rng.randrange(8):           # a class at random, then one of its objects
        k, t, cls = rng.choice(by_class[rng.choice(sorted(by_class))])
    else:
        k, t, cls = rng.choice(objs)
    rec = mipsrun.OBJECT_TABLE + mipsrun.OBJECT_STRIDE * k
    ox, oy, oz = (mipsrun.s32(cpu.rd(rec + 0x14 + 4 * i, 4)) for i in range(3))
    reach = cpu.rd(mipsrun.OBJECT_TYPES + 24 * t + 6, 2) + barrels.ADD
    # where find_object asks from: the player's point, but for a door (classes
    # 1, 0 and 0x1b) that point moved along the door's own yaw
    yaw = mipsrun.s32(cpu.rd(rec + 0x26, 2) << 16) >> 16
    a = rng.randrange(0x1000)
    if cls in (6, 8, 0x0D, 0x14) and rng.randrange(4):     # before it, as a lid or a page asks
        a = (yaw + 0x800 + rng.randrange(-0x100, 0x101)) & 0xFFF
    d = rng.choice((rng.randrange(reach // 2 + 1), rng.randrange(reach // 2 + 1),
                    rng.randrange(reach + 1), rng.randrange(reach + 0x400)))
    qx = ox - ((movement.game_sin(a) * d) >> 12)
    qz = oz - ((movement.game_cos(a) * d) >> 12)
    off = {0x1B: 0x700, 0: -0x700, 1: -0x400}.get(cls, 0)
    px = qx - ((movement.game_cos(yaw) * off) >> 12)
    pz = qz - ((movement.game_sin(yaw) * off) >> 12)
    py = oy - barrels.USE_UP + rng.choice((0, 0, 0, -0x200, rng.randrange(-0x800, 0x800)))
    face = movement.vec_angle(mipsrun.s32(ox - qx), mipsrun.s32(oz - qz))
    facing = (face + rng.choice((0, 0, rng.randrange(-0x1C0, 0x1C1), rng.randrange(-0x280, 0x281),
                                 rng.randrange(-0x800, 0x800)))) & 0xFFFF
    put(cpu, rec + 8, 2, rng.choice((0, 0, 0, 0, 0, 1, 2, cpu.rd(rec + 8, 2))))
    put(cpu, rec + 0x38, 1, rng.choice(INTERACT_LOCKS + (cpu.rd(rec + 0x38, 1),) * 4))
    put(cpu, rec + 0x3D, 1, rng.choice((0, 0xFF, 0xFF, cpu.rd(rec + 0x3D, 1))))
    put(cpu, rec + 0x3E, 1, rng.choice((0, 1, 1, cpu.rd(rec + 0x3E, 1))))
    if cls in (0x12, 0x16):                     # its yaw about the way that faces the player
        put(cpu, rec + 0x26, 2, (facing + 0x400 + rng.choice((0, rng.randrange(-0x500, 0x501),
                                                              rng.randrange(0x1000)))) & 0xFFFF)
    put(cpu, 0x8018FAD4, 2, rng.choice((0, 0, 0, 1, 2)))      # level_change_busy
    for i, v in enumerate((px, py, pz)):
        put(cpu, ARGS + 4 * i, 4, v)
    put(cpu, ARGS + 0x10, 2, rng.randrange(0x1000))           # the angles: the pitch, the facing
    put(cpu, ARGS + 0x12, 2, facing)
    cpu.extra = {"slot": k, "class": cls}
    cpu.hooks[INTERACT_SPOT] = lambda c: 0xFFFFFFFF
    cpu.hooks[barrels.overlay_entry(cpu)] = lambda c: c.calls.append(["entry0"])
    return [ARGS, ARGS + 0x10]


def make_hide(rng, cpu):
    """Opcode 9 over level 0's records of class 9 and 0x15, the slot its
    +0x3a names at random: its own, any of the 396, one of the 46 a level
    starts with nothing in, one made to hold nothing (its type 0xff), or
    0xffff; the case carries that record too. Not one past the table, which
    no record names: the game would write past it, the port does not."""
    import objload
    L = objload.Load(0)
    nine = [k for k, r in sorted(L.recs.items()) if r["cls"] in (0x09, 0x15)]
    k = rng.choice(nine)
    at = OBJECT + mipsrun.OBJECT_STRIDE * k
    t = rng.choice((cpu.rd(at + 0x3A, 2), rng.randrange(396), rng.randrange(350, 396),
                    0xFFFF))
    put(cpu, at + 0x3A, 2, t)
    if t < 396:
        tat = OBJECT + mipsrun.OBJECT_STRIDE * t
        if rng.random() < 0.2:
            put(cpu, tat + 6, 2, 0xFF)
        put(cpu, tat, 1, rng.choice((0, 2, rng.randrange(256))))
        put(cpu, tat + 0x38, 1, rng.choice((0, 0xFF, rng.randrange(256))))
        cpu.more_context = [(tat, mipsrun.OBJECT_STRIDE)]
    return [k]


def _slots_of(cpu, ops):
    """The slots of the table in `cpu` whose opcode (+4) is one of `ops`."""
    return [k for k in range(396)
            if cpu.rd(OBJECT + mipsrun.OBJECT_STRIDE * k + 4, 1) in ops]


def make_depth_bias(rng, cpu):
    """Opcode 0xe6 over the level's own records of it: the player in its
    rectangle or about it, above, below or level with its +0x18 (0x8000, no
    height, now and then), +0x40 at 0, 1 or anything; the slot +0x3a names,
    the count +0x3c (1 up, never past the table: 0 would run the loop
    through all of memory, and no record has it) and the bias +0x3d as the
    record has them or at random, the +0xe of the records it names strewn.
    The case carries those records too. One record names slots past the
    table, level 0's slot 84 (+0x3a 0xf01, two of them): the game adds its
    127 to two halfwords of tile_shapes_staging, 0x801d16ae and 0x801d16f2,
    which nothing reads once the level is in; the port writes nothing past
    its table, and that record's cases name a slot at random."""
    k = rng.choice(_slots_of(cpu, (0xE6,)))
    at = OBJECT + mipsrun.OBJECT_STRIDE * k
    if rng.random() < 0.5 or cpu.rd(at + 0x3A, 2) + cpu.rd(at + 0x3C, 1) > 396:
        t = rng.randrange(396)
        put(cpu, at + 0x3A, 2, t)
        put(cpu, at + 0x3C, 1, rng.randrange(1, min(8, 396 - t) + 1))
    if rng.random() < 0.3:
        put(cpu, at + 0x3D, 1, rng.choice((0x7F, 0xFF, rng.randrange(256))))
    if rng.random() < 0.15:
        put(cpu, at + 0x18, 4, 0x8000)
    put(cpu, at + 0x40, 1, rng.choice((0, 0, 1, 1, rng.randrange(256))))
    cx, cz = cpu.rd(at + 0x14, 4) >> 11, cpu.rd(at + 0x1C, 4) >> 11
    w, h = cpu.rd(at + 0x38, 1), cpu.rd(at + 0x39, 1)
    x = (cx + rng.randrange(-1, w + 1)) * 2048 + rng.randrange(2048)
    z = (cz + rng.randrange(-1, h + 1)) * 2048 + rng.randrange(2048)
    y = mipsrun.s32(cpu.rd(at + 0x18, 4)) + rng.choice((0, -0xC7F, -0xC81, 0x800, 0x801,
                                                       rng.randrange(-0x2000, 0x2000)))
    for i, v in enumerate((x, y, z)):
        put(cpu, POS + 4 * i, 4, v)
    t, n = cpu.rd(at + 0x3A, 2), cpu.rd(at + 0x3C, 1)
    for i in range(n):
        if t + i < 396:
            put(cpu, OBJECT + mipsrun.OBJECT_STRIDE * (t + i) + 0xE, 2,
                rng.choice((0, 0x7F, 0xFFFF, rng.randrange(0x10000))))
    cpu.more_context = [(POS, 12)] + [(OBJECT + mipsrun.OBJECT_STRIDE * (t + i),
                                       mipsrun.OBJECT_STRIDE) for i in range(n) if t + i < 396]
    return [k]


def make_clock(rng, cpu):
    """Opcodes 0x12 and 0x16 over the level's own records of them:
    vblank_count anywhere, wrapping included, and +0x40 behind it, at it,
    ahead of it, or anywhere."""
    k = rng.choice(_slots_of(cpu, (0x12, 0x16)))
    at = OBJECT + mipsrun.OBJECT_STRIDE * k
    vb = rng.choice((rng.randrange(1 << 32), 0x7FFFFFF0, 0xFFFFFFF0, rng.randrange(0x10000)))
    put(cpu, VBLANK, 4, vb)
    put(cpu, at + 0x40, 4, rng.choice((vb, vb - 1, vb + 1, vb + 0x1E, vb - 0x1E,
                                       vb + 0x80000000, rng.randrange(1 << 32))))
    cpu.more_context = [(VBLANK, 4)]
    return [k]


def _changed_to(rng, cpu, op):
    """A record of the level's own -- any slot in use -- changed to opcode
    `op`, which no level places: the arm read on whatever record it is
    given. Its slot and address."""
    k = rng.choice([k for k in range(396)
                    if cpu.rd(OBJECT + mipsrun.OBJECT_STRIDE * k + 6, 2) != 0xFF])
    at = OBJECT + mipsrun.OBJECT_STRIDE * k
    put(cpu, at + 4, 1, op)
    return k, at


def make_spin(rng, cpu):
    """Opcode 0x31 on a record of level 0 changed to it, its +0x28 at random,
    0 among it."""
    k, at = _changed_to(rng, cpu, 0x31)
    put(cpu, at + 0x28, 2, rng.choice((0, 0x10, 0x20, rng.randrange(0x10000))))
    return [k]


def make_vanish(rng, cpu):
    """Opcode 0x59 on a record of level 0 changed to it: its state 0 to 6
    (the five it has and two it has not), the wait +0x40 at 0, 1 or
    anything, the fade +0x10 about its ends and its sign, +0 1 or not, +0x3a,
    +0x3c and +0x42 at random, its place over the level's cells. The case
    carries the cell's ten bytes, both layers."""
    k, at = _changed_to(rng, cpu, 0x59)
    put(cpu, at + 8, 2, rng.choice((0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6)))
    put(cpu, at + 0x40, 2, rng.choice((0, 0, 1, 2, rng.randrange(0x10000))))
    put(cpu, at + 0x10, 2, rng.choice((0, 0x100, 0x101, 0xFF, 0x1000, 0xF00, 0xF01, 0xFFF,
                                       0x8000, 0x80FF, 0xFFFF, rng.randrange(0x10000))))
    put(cpu, at, 1, rng.choice((1, 1, 0, 2, rng.randrange(256))))
    put(cpu, at + 0x3A, 2, rng.randrange(0x10000))
    put(cpu, at + 0x3C, 2, rng.randrange(0x10000))
    put(cpu, at + 0x42, 1, rng.randrange(256))
    cx, cz = rng.randrange(80), rng.randrange(80)
    put(cpu, at + 0x14, 4, (cx << 11) + rng.randrange(2048))
    put(cpu, at + 0x1C, 4, (cz << 11) + rng.randrange(2048))
    cpu.more_context = [(mipsrun.LEVEL_GRID + 10 * (80 * cz + cx), 10)]
    return [k]


FADE_FRAMES, GRID_MARK, PLACE_PLAYER = 0x80046C00, 0x80033C4C, 0x8002B760
RES_WAIT, SCREEN_FADE = 0x80019AB4, 0x8003D624
PLAYER_LAYER, PLAYER_FACING = 0x801B2644, 0x801B2612
YAW_OFFSETS = (0x801B261A, 0x801B2622, 0x801B262A)


def make_fade_teleport(rng, cpu):
    """Opcode 0xe7 on level 7's teleports (0xe8) changed to it -- the one
    run and others at random, so that the loop sets each -- its +0x40 at 0,
    1, 0xff or anything, the height +0x18 at random or 0x8000 (none), +0xa at
    random; the player in its rectangle or about it, above, below or level
    with it; the layer, the facing and the yaw's three offsets strewn."""
    tele = _slots_of(cpu, (0xE8,))
    k = rng.choice(tele)
    for j in tele:
        if j == k or rng.random() < 0.4:
            put(cpu, OBJECT + mipsrun.OBJECT_STRIDE * j + 4, 1, 0xE7)
    at = OBJECT + mipsrun.OBJECT_STRIDE * k
    put(cpu, at + 0x40, 1, rng.choice((0, 0, 0, 1, 0xFF, rng.randrange(256))))
    put(cpu, at + 0xA, 2, rng.randrange(0x10000))
    if rng.random() < 0.3:
        put(cpu, at + 0x18, 4, 0x8000)
    cx, cz = cpu.rd(at + 0x38, 1), cpu.rd(at + 0x39, 1)
    w, h = cpu.rd(at + 0x3A, 1), cpu.rd(at + 0x3B, 1)
    inside = rng.random() < 0.6
    x = (cx + (rng.randrange(max(w, 1)) if inside else rng.randrange(-1, w + 1))) * 2048 \
        + rng.randrange(2048)
    z = (cz + (rng.randrange(max(h, 1)) if inside else rng.randrange(-1, h + 1))) * 2048 \
        + rng.randrange(2048)
    y = mipsrun.s32(cpu.rd(at + 0x18, 4)) + rng.choice((0, 0, 0, -0xC7F, -0xC81, 0x800, 0x801,
                                                       rng.randrange(-0x2000, 0x2000)))
    for i, v in enumerate((x, y, z)):
        put(cpu, POS + 4 * i, 4, v)
    put(cpu, PLAYER_LAYER, 2, rng.choice((0, 5)))
    put(cpu, PLAYER_FACING, 2, rng.randrange(0x10000))
    for a in YAW_OFFSETS:
        put(cpu, a, 2, rng.choice((0, rng.randrange(0x10000))))
    return [k]


STAMP_RECT = 0x800445B8


def _stamp_args(c):
    """stamp_rect's nine: the layer, the template's cell, where it is laid,
    its size, the angle (a halfword sign-extended) and the mask -- four in
    the registers, five on the stack."""
    sp = c.r[29]
    return [c.r[4 + i] & 0xFFFFFFFF for i in range(4)] + [c.rd(sp + 0x10 + 4 * i, 4)
                                                          for i in range(5)]


def make_flash(rng, cpu):
    """Opcode 0x57, which no level places, on a record of level 0 changed to
    it: its state 0 to 4 (the three it has and two it has not), +0xa about
    the ends of its two ramps and its wrap, +0, the template's and the
    place's bytes (+0x39..+0x3e) and the yaw at random."""
    k, at = _changed_to(rng, cpu, 0x57)
    put(cpu, at + 8, 2, rng.choice((0, 1, 1, 2, 2, 2, 3, 3, 3, 4, rng.randrange(0x10000))))
    put(cpu, at + 0xA, 2, rng.choice((0, 0x6FF, 0x700, 0x701, 0x7FF, 0xFBE, 0xFBF, 0xFC0, 0xFFE,
                                      0xFFF, 0xFF00, 0xFFC0, rng.randrange(0x10000))))
    put(cpu, at, 1, rng.choice((0, 1, rng.randrange(256))))
    for i in range(0x39, 0x3F):
        put(cpu, at + i, 1, rng.randrange(256))
    put(cpu, at + 0x26, 2, rng.choice((0, 0x400, 0x800, 0xC00, rng.randrange(0x10000))))
    return [k]


OBJECT_TYPES = 0x8018FB3C
MODE_CLASSES = (0x09, 0x0D, 0x14, 0x15, 0x40, 0x40, 0x53, 0x08, 0x13, 0x16, 0x41, 0x52, 0x54)


def _strew_mode_target(rng, cpu, slot):
    """The record object_mode will be asked of: its type's class one of
    those it tells apart, their neighbours or anything, now and then gold
    (type 0x95); its +0, +0x38..+0x3f (0xff among them), +0xe and place at
    random."""
    at = OBJECT + mipsrun.OBJECT_STRIDE * slot
    t = 0x95 if rng.random() < 0.1 else rng.randrange(300)
    put(cpu, at + 6, 2, t)
    put(cpu, OBJECT_TYPES + 24 * t, 1, rng.choice(MODE_CLASSES + (rng.randrange(256),)))
    put(cpu, at, 1, rng.randrange(256))
    for i in range(0x38, 0x40):
        put(cpu, at + i, 1, rng.choice((0, 0xFF, rng.randrange(256))))
    put(cpu, at + 0xE, 2, rng.randrange(0x10000))
    put(cpu, at + 0x18, 4, rng.randrange(1 << 32))
    return at


def make_object_mode(rng, cpu):
    """object_mode(slot, mode, value) over level 0's table: the slot any,
    now and then 0xffff (none); the mode 0 to 3, or 4 or anything; the value
    at random; the record strewn as _strew_mode_target says."""
    if rng.random() < 0.05:
        return [0xFFFF, rng.randrange(4), rng.randrange(1 << 16)]
    k = rng.randrange(396)
    _strew_mode_target(rng, cpu, k)
    return [k, rng.choice((0, 0, 1, 1, 2, 2, 3, 4, rng.randrange(1 << 16))), rng.randrange(1 << 16)]


def _mode_record(args):
    """object_mode's context: the record its slot names, all of it."""
    return [] if args[0] == 0xFFFF else _record(args)


def make_slide(rng, cpu):
    """Opcode 0x08, which no level places, on a record of level 0 changed to
    it: its state 0 to 5 or anything, +0x38 0xfe or not, the count +0x40
    about 1, the tilt +0x24 about 0xd44, the yaw and place at random; the
    thing it names (+0x3a) any other record, strewn for object_mode, or
    0xffff."""
    k, at = _changed_to(rng, cpu, 0x08)
    put(cpu, at + 8, 2, rng.choice((0, 0, 1, 1, 2, 2, 2, 3, 3, 4, 5, rng.randrange(0x10000))))
    put(cpu, at + 0x38, 1, rng.choice((0xFE, 0xFE, 0, 0xFF, rng.randrange(256))))
    put(cpu, at + 0x40, 2, rng.choice((0, 1, 1, 2, 0x10, rng.randrange(0x10000))))
    put(cpu, at + 0x24, 2, rng.choice((0, 0xD44, 0xD12, 0xD13, 0xD43, 0xD45, 0xD76, 0xD77,
                                       0x1D44, rng.randrange(0x10000))))
    put(cpu, at + 0x26, 2, rng.choice((0, 0x400, 0x800, rng.randrange(0x10000))))
    for i in (0x14, 0x1C):
        put(cpu, at + i, 4, rng.randrange(1 << 32))
    if rng.random() < 0.1:
        put(cpu, at + 0x3A, 2, 0xFFFF)
        cpu.more_context = []
    else:
        j = rng.choice([x for x in range(396) if x != k])
        put(cpu, at + 0x3A, 2, j)
        cpu.more_context = [(_strew_mode_target(rng, cpu, j), mipsrun.OBJECT_STRIDE)]
    return [k]


PEDESTAL_KEYS = 380              # 0x80197f4c: a pedestal's key is in slot 380 + its +0x39


def make_pedestal(rng, cpu):
    """Opcode 0x11, which no level places, on a record of level 4 changed to
    it -- the pedestals' level, and its keys' slots: its state 0, 1, 0x63 or
    anything, +0x38 0xff or a key's type, its key's slot (+0x39) one of the
    sixteen, +0x3a's bits and +0x3b's gate at random, +0x40 about its ends,
    its angles and place at random; the key's record its type 0xff, 0x85,
    0x88 or another, its +0x38 0 or not; the gate's +0x38; a level changing
    or not. The case carries the key's and the gate's records."""
    k, at = _changed_to(rng, cpu, 0x11)
    put(cpu, at + 8, 2, rng.choice((0, 0, 1, 1, 1, 0x63, rng.randrange(0x10000))))
    put(cpu, at + 0x38, 1, rng.choice((0xFF, 0x86, 0x88, rng.randrange(256))))
    ring = rng.randrange(16)
    put(cpu, at + 0x39, 1, ring)
    put(cpu, at + 0x3A, 1, rng.randrange(256))
    gate = rng.randrange(396)
    put(cpu, at + 0x3B, 1, gate)
    put(cpu, at + 0x40, 1, rng.choice((0, 1, 18, 19, 20, 21, 0xFF, rng.randrange(256))))
    for i in range(3):
        put(cpu, at + 0x24 + 2 * i, 2, rng.choice((0, rng.randrange(0x10000))))
        put(cpu, at + 0x14 + 4 * i, 4, rng.randrange(-0x40000, 0x40000))
    key = OBJECT + mipsrun.OBJECT_STRIDE * (PEDESTAL_KEYS + ring)
    for i in range(0, mipsrun.OBJECT_STRIDE, 4):
        put(cpu, key + i, 4, rng.randrange(1 << 32))
    put(cpu, key + 6, 2, rng.choice((0xFF, 0xFF, 0x85, 0x88, 0x86, 0x8D, rng.randrange(0x10000))))
    put(cpu, key + 0x38, 1, rng.choice((0, 0, 1, rng.randrange(256))))
    g = OBJECT + mipsrun.OBJECT_STRIDE * gate
    put(cpu, g + 0x38, 1, rng.randrange(256))
    put(cpu, LEVEL_BUSY, 2, rng.choice((0, 0, 0, 1)))
    cpu.more_context = [(key, mipsrun.OBJECT_STRIDE), (g, mipsrun.OBJECT_STRIDE)]
    return [k]


# --- the light table -------------------------------------------------------

LIGHT_SOURCE, TILE_LOOK, LIGHT_PENDING = 0x80081C8C, 0x801AEEFC, 0x801AEEF8


def make_turn(rng, cpu):
    """light_matrix_turn over nine random halfwords: every count, a few it
    has no arm for, and a dst apart from its src, on it, or a row or a
    halfword into it."""
    for i in range(9):
        put(cpu, ARGS + 2 * i, 2, rng.choice((0, 0x1000, -0x1000, rng.randrange(-0x8000, 0x8000))))
    dst = ARGS + rng.choice((0x20, 0x20, 0, 2, 6, 0x12))
    q = rng.choice((0, 1, 2, 3, 1, 2, 3, 4, -1, 0x101))
    return [ARGS, dst, q & 0xFFFFFFFF]


def make_light_reset(rng, cpu):
    """light_table_reset over the snapshot's light_table_source, a quarter
    of its bytes strewn at random."""
    for i in range(64 * 48):
        if rng.random() < 0.25:
            put(cpu, LIGHT_SOURCE + i, 1, rng.randrange(256))
    return []


def make_light_step(rng, cpu):
    """light_table_step over tile_look with its light matrices strewn and
    the reset's word set (to 1 or to anything), or clear."""
    for k in range(64):
        for i in range(9):
            if rng.random() < 0.5:
                put(cpu, TILE_LOOK + 108 * k + 2 * i, 2, rng.randrange(0x10000))
    put(cpu, LIGHT_PENDING, 4, rng.choice((0, 1, 1, rng.randrange(1, 1 << 32))))
    return []


# --- the map ---------------------------------------------------------------

MAP_SEEN, MAP_WALKED, MAP_RECTS, LEVEL_LOADED = 0x801B56CC, 0x801B594C, 0x801BA6FC, 0x8018FADD


def make_render_flags(rng, cpu):
    """render_flags_reset: its writes fixed, nothing read (the snapshot only
    gives the case count)."""
    return []


def make_vblank_tick(rng, cpu):
    """vblank_tick over a snapshot: frame_vblanks, vblank_count, 0x801c12f0
    and play_minutes strewn, vblank_count one before a multiple of 3600, at
    one, wrapping and anywhere."""
    put(cpu, 0x801C12EC, 4, rng.choice((0, rng.randrange(1 << 32), 0xFFFFFFFF)))
    put(cpu, 0x801C12F0, 4, rng.choice((0, rng.randrange(1 << 32), 0xFFFFFFFF)))
    put(cpu, 0x801C12E8, 4, rng.choice((0, 1, 3599, 7199, 3600 * 10 - 1,
                                       0xFFFFFFFF, rng.randrange(1 << 32))))
    put(cpu, 0x801B2588, 4, rng.choice((0, 1, 0xFFFFFFFF, rng.randrange(1 << 32))))
    return []


def make_map_seen(rng, cpu):
    """map_mark_seen over a level's own rectangles, put where level_load
    puts them, with the walked cells strewn -- none, a few, a path, many --
    and the seen bits of every level at random, half of them clear."""
    import levelmap
    lv = rng.randrange(28)
    rects = levelmap.raw_rects(lv)
    for i, b in enumerate(rects):
        put(cpu, MAP_RECTS + i, 1, b)
    put(cpu, LEVEL_LOADED, 1, lv)
    density = rng.choice((0.0, 0.002, 0.01, 0.05, 0.3))
    for i in range(800):
        put(cpu, MAP_WALKED + i, 1, sum(1 << b for b in range(8) if rng.random() < density))
    if rng.random() < 0.5:                    # a path, cell by cell
        x, z = rng.randrange(80), rng.randrange(80)
        for _ in range(rng.randrange(1, 200)):
            a = MAP_WALKED + x * 10 + (z >> 3)
            put(cpu, a, 1, cpu.rd(a, 1) | (1 << (7 - (z & 7))))
            x = min(79, max(0, x + rng.choice((-1, 0, 1))))
            z = min(79, max(0, z + rng.choice((-1, 0, 1))))
    for i in range(32 * 20):
        put(cpu, MAP_SEEN + i, 1, rng.randrange(256) if rng.random() < 0.5 else 0)
    return []


# --- the talkers' lines ----------------------------------------------------

SEQ_INDEX, SEQ_TABLE, SEQ_STATE = 0x801983A8, 0x80198468, 0x80198588


def _strew_seq(rng, cpu, table):
    """seq_state, and the table now and then, strewn: not heard, heard,
    passed over, anything."""
    for i in range(0x3C0):
        put(cpu, SEQ_STATE + i, 1, rng.choice((0xFF, 0xFF, 3, 0, rng.randrange(256))))
    if table:
        for i in range(0x120):
            put(cpu, SEQ_TABLE + i, 1, rng.randrange(256))


def make_seq_build(rng, cpu):
    """build_seq_index over the disc's index (the snapshot's), or a strewn
    one -- ids at random with an 0xff to end it early or none, counts that
    keep every run inside seq_state -- over a table and a seq_state strewn,
    so what it leaves is seen."""
    _strew_seq(rng, cpu, True)
    if rng.random() < 0.3:
        return []
    n = rng.choice((0, 1, 5, 20, 39, 0x30))
    left = 0x3C0
    for k in range(0x30):
        if k == n:
            put(cpu, SEQ_INDEX + 4 * k, 1, 0xFF)
            break
        count = rng.randrange(0, max(1, min(40, left // max(1, 0x30 - k) - 1)))
        left -= count + 1
        put(cpu, SEQ_INDEX + 4 * k, 1, rng.choice((0x20, 0x21, 1, 7, 0xF, rng.randrange(0xFF))))
        put(cpu, SEQ_INDEX + 4 * k + 1, 1, count)
        put(cpu, SEQ_INDEX + 4 * k + 2, 2, rng.randrange(0x10000))
    return []


def make_seq_lookup(rng, cpu):
    """seq_lookup over the table the disc's index makes (the snapshot's), or
    a strewn one -- ids at random, a repeat or two, an 0xff to end it,
    offsets that keep every line inside seq_state -- seq_state strewn, and
    an id the table has, one of those folded onto another, or any, with a
    line of 0, of the talker's count or about it, or any byte."""
    strewn = rng.random() < 0.4
    _strew_seq(rng, cpu, False)
    ids = []
    for k in range(0x30):
        t = SEQ_TABLE + 6 * k
        if strewn:
            if rng.random() < 0.04:
                put(cpu, t, 1, 0xFF)
                break
            v = rng.choice((0x20, 1, 7, 0xF, 0x24, 0x25, rng.randrange(0xFF)))
            put(cpu, t, 1, v)
            put(cpu, t + 2, 2, rng.randrange(0x10000))
            put(cpu, t + 4, 2, rng.randrange(0x3C0 - 0x100))
        v = cpu.rd(t, 1)
        if v == 0xFF:
            break
        ids.append(v)
    folded = (1, 2, 7, 0x25, 0xF, 0x24, 0x20, 0x21, 0x22)
    key = rng.choice([rng.choice(ids)] * 3 + [rng.choice(folded), rng.randrange(0x100),
                     rng.randrange(0x100) | 0x100] if ids else [rng.randrange(0x100)])
    line = rng.choice((0, 1, 2, 3, rng.randrange(8), rng.randrange(40), rng.randrange(0x100),
                       rng.randrange(0x100) | 0x300))
    k = key & 0xFF                     # the record it finds, as seq_lookup folds it,
    k = 1 if ((k - 1) & 0xFF) < 2 else k   # so that its line stays inside seq_state
    k = 7 if k in (7, 0x25) else k     # (past it is the next table, which the port
    k = 0xF if k in (0xF, 0x24) else k     # does not hold)
    k = 0x20 if ((k - 0x20) & 0xFF) < 2 or k == 0x22 else k
    if k in ids:
        off = cpu.rd(SEQ_TABLE + 6 * ids.index(k) + 4, 2)
        if off + (line & 0xFF) >= 0x3C0:
            line = rng.randrange(max(1, 0x3C0 - off))
    return [key, line]


# --- the records of what was heard -------------------------------------------

def _strew_records(rng, cpu):
    """The table as build_seq_index lays it out -- a talker, a byte, the first
    STALK.T entry, where its run begins in seq_state, now and then no run
    (0xffff); fewer than 0x30 records and then 0xff -- and each run strewn:
    heard (3), passed over (0), not heard (0xff, which ends it), the other
    bits; its last byte 0xff. The talkers' ids now and then alike. Returns
    the number of records."""
    _strew_seq(rng, cpu, True)
    n = rng.choice((0, 1, 3, 8, 20, 39, rng.randrange(0x2F)))
    ids = [rng.choice((0x20, 0x21, 1, 2, 7, 0xF, 0x24, 0x25, rng.randrange(0xFF))) for _ in range(n)]
    off = 0
    for k in range(n):
        t = SEQ_TABLE + 6 * k
        put(cpu, t, 1, ids[k])
        put(cpu, t + 2, 2, rng.choice((0, 0x100, 0x2F0, rng.randrange(0xF000))))
        count = rng.randrange(0, 14)
        if rng.random() < 0.1 or off + count + 1 >= 0x3C0:
            put(cpu, t + 4, 2, 0xFFFF)
            continue
        put(cpu, t + 4, 2, off)
        heardness = rng.choice((0.3, 0.7, 0.95))
        for i in range(count):
            v = rng.choice((3, 3, 0, 1, 2, 7, 0xFB)) if rng.random() < heardness else 0xFF
            put(cpu, SEQ_STATE + off + i, 1, v)
        put(cpu, SEQ_STATE + off + count, 1, 0xFF)
        off += count + 1
    put(cpu, SEQ_TABLE + 6 * n, 1, 0xFF)
    return n


def make_talkers(rng, cpu):
    _strew_records(rng, cpu)
    return []


def make_talker(rng, cpu):
    n = _strew_records(rng, cpu)
    return [rng.randrange(n + 3)]


def make_record_of(rng, cpu):
    n = _strew_records(rng, cpu)
    ids = [cpu.rd(SEQ_TABLE + 6 * k, 1) for k in range(n)]
    return [rng.choice(ids + [rng.randrange(0x100)]) if ids else rng.randrange(0x100)]


def make_line_entry(rng, cpu):
    n = _strew_records(rng, cpu)
    return [rng.randrange(n + 2), rng.choice((0, 1, 2, rng.randrange(14), rng.randrange(0x100)))]


LINES_BUFFER = ARGS + 0x100
STALK_STANDS = {0x80019CC4: ("read_entry_a", 3), 0x800194F0: ("sub_800194f0", 1),
                0x8001A154: ("read_entry_b", 3), 0x80043B38: ("sub_80043b38", 1),
                0x80079BA0: ("DrawSync", 1), 0x80019518: ("free_resource", 1)}


def make_fetch(rng, cpu):
    """text_fetch_page (the talker, k, the list's buffer): the talker's page
    read off the disc and into VRAM, which is stood in for, then the list."""
    n = _strew_records(rng, cpu)
    for i in range(0x100):
        put(cpu, LINES_BUFFER + i, 1, rng.randrange(256))
    return [rng.randrange(0x100), rng.randrange(n + 2), LINES_BUFFER]


def _lines_buffer(args):
    return [(LINES_BUFFER, 0x100)]


# --- the allocator and level_state ------------------------------------------

HEAP_OWNERS = ARGS               # 32 words: the owners a strewn heap's blocks name
HEAP = ARGS + 0x100              # the strewn heap, up to 0xe00 bytes: RAM ends 0x1000 past ARGS
LEVEL_STATE, LEVEL_STATE_INDEX = 0x801BAA88, 0x801BFA88


def _strew_heap(rng, cpu, at, size, owners, used_only=False, fill=None):
    """A heap at `at` of `size` bytes, blocks one after another to its end:
    free, in use and to be given back (or only free and in use), their sizes
    words, a used block's owner a word of `owners` holding its address (each
    once), a free block's owner 0 or anything; the bytes of each block
    `fill(k)`'s or at random. Returns [(header, state, size, k)]."""
    out = []
    b, end, k = at, at + size - 4, 0
    states = (0, 2) if used_only else (0, 0, 1, 2, 2, 2)
    while True:
        room = end - b - 0xC - 0xC           # and a header left for the last free block
        if room < 4 or k >= 32 or rng.random() < 0.06:
            break
        n = 4 * rng.randrange(1, max(2, min(room, rng.choice((0x40, 0x100, 0x200, 0x900, 0x1400))) // 4))
        if n > room:
            break
        st = rng.choice(states)
        put(cpu, b, 1, st)
        put(cpu, b + 4, 4, n)
        if st == 0:
            put(cpu, b + 8, 4, rng.choice((0, 0, rng.randrange(1 << 32))))
        elif owners is not None:
            put(cpu, b + 8, 4, owners + 4 * k)
            put(cpu, owners + 4 * k, 4, b + 0xC if rng.random() < 0.9 else rng.randrange(1 << 32))
        data = fill(k) if fill else None
        for i in range(n):
            put(cpu, b + 0xC + i, 1, data[i] if data and i < len(data) else rng.randrange(256))
        out.append((b, st, n, k))
        k += 1
        b += 0xC + n
    put(cpu, b, 1, 0)                              # the rest one free block, and the end
    put(cpu, b + 4, 4, end - b - 0xC)
    put(cpu, b + 8, 4, 0)
    put(cpu, end, 1, 0xFF)
    out.append((b, 0, end - b - 0xC, -1))
    return out


def make_take(rng, cpu):
    """sub_8001939c over a strewn heap: a size that fits a free block, a run
    to be given back, only after compaction, or nothing, with an owner or
    none -- and now and then a first block free and big, the size asked
    leaving about 0x80c of it, where a block is split or taken whole."""
    owner = rng.choice((HEAP_OWNERS + 4 * 31, HEAP_OWNERS + 4 * 31, 0))
    if rng.random() < 0.3:
        n = 4 * rng.randrange(0x820 // 4, 0xD00 // 4)
        put(cpu, HEAP, 1, 0)
        put(cpu, HEAP + 4, 4, n)
        put(cpu, HEAP + 8, 4, 0)
        _strew_heap(rng, cpu, HEAP + 0xC + n, 0xE00 - 0xC - n, HEAP_OWNERS)
        return [HEAP, n - 0xC - 0x80C + rng.choice((-8, -4, 0, 0, 4, 8)), owner]
    size = rng.choice((0x200, 0x400, 0x800, 0xE00))
    blocks = _strew_heap(rng, cpu, HEAP, size, HEAP_OWNERS)
    biggest = max(n for _b, _s, n, _k in blocks)
    want = rng.choice((4, 0x40, 4 * rng.randrange(1, max(2, biggest // 4 + 1)),
                       biggest, biggest + 4, 4 * rng.randrange(1, size // 4), size))
    return [HEAP, want, owner]


def make_give_back(rng, cpu):
    """sub_80019454 over a strewn heap: a block in use, to be given back or
    free, its owner named or not."""
    blocks = _strew_heap(rng, cpu, HEAP, rng.choice((0x200, 0x400, 0xE00)), HEAP_OWNERS)
    b = rng.choice(blocks)[0]
    if rng.random() < 0.2:
        put(cpu, b + 8, 4, 0)
    return [b + 0xC]


def _level_streams(ram):
    """Each level's stream in a snapshot's level_state, by its index."""
    import levelstate
    m = ram
    area = m[LEVEL_STATE & 0x1FFFFF:(LEVEL_STATE & 0x1FFFFF) + 0x5000]
    idx = m[LEVEL_STATE_INDEX & 0x1FFFFF:(LEVEL_STATE_INDEX & 0x1FFFFF) + 0x40]
    out = []
    for lv in range(32):
        b = levelstate.stream_of(area, idx, lv)
        if b is not None:
            out.append(b[:levelstate.decode(b)[3]])
    return out


def make_level_state_write(rng, cpu):
    """level_state_write over the snapshot's actors, conversations and
    objects, for any level, into the snapshot's level_state as it is, as
    reset_story_flags leaves it, or a heap strewn with streams -- the
    snapshots' and random bytes -- for levels at random, room to spare or so
    little that only compaction makes it; the stack the stream is built on
    zeroed, so the word the game copies past the stream's end is 0 as the
    port's is."""
    for a in range(mipsrun.STACK - 0x1000, mipsrun.STACK, 4):
        put(cpu, a, 4, 0)
    how = rng.choice(("as is", "as is", "reset", "strewn", "strewn", "full"))
    if how == "reset":
        for a in range(LEVEL_STATE, LEVEL_STATE + 0x5000, 4):
            put(cpu, a, 4, 0)
        put(cpu, LEVEL_STATE, 1, 0)
        put(cpu, LEVEL_STATE + 4, 4, 0x5000 - 0x10)
        put(cpu, LEVEL_STATE + 0x5000 - 4, 1, 0xFF)
        for lv in range(32):
            put(cpu, LEVEL_STATE_INDEX + 2 * lv, 2, 0xFFFF)
    elif how in ("strewn", "full"):
        streams = _level_streams(bytes(cpu.ram)) or [b"\xff\xff"]
        levels = list(range(32))
        rng.shuffle(levels)
        for lv in range(32):
            put(cpu, LEVEL_STATE_INDEX + 2 * lv, 2, 0xFFFF)
        blocks = _strew_heap(rng, cpu, LEVEL_STATE, 0x5000, None, used_only=True,
                             fill=lambda k: rng.choice(streams))
        free = list(levels)

        def own(b):                         # owned by a level: 4 * level, as packed
            lv = free.pop()
            put(cpu, b, 1, 2)
            put(cpu, b + 8, 4, 4 * lv)
            put(cpu, LEVEL_STATE_INDEX + 2 * lv, 2, (b + 0xC - LEVEL_STATE) & 0xFFFF)
        for b, st, n, k in blocks:
            if st == 2:
                own(b)
        if how == "full":                   # the free ones small, so that only compaction finds room
            for b, st, n, k in blocks:      # -- but some room: a heap with none, compacted, loses
                if st == 0 and n > 0x300 and len(free) > 1 and k >= 0:   # its end and the game
                    own(b)                  # walks on for ever
    return [rng.choice(list(range(28)) + [rng.randrange(32)])]


# --- the save --------------------------------------------------------------

SAVE_BUFFER = 0x80100000          # anywhere the routine does not read: it only writes


def make_serialise(rng, cpu):
    """save_serialise over the snapshot's RAM, or with its fields and blocks
    strewn -- each now and then -- so that a field at the wrong offset cannot
    hide behind a zero."""
    import memcard
    if rng.random() < 0.7:
        for _off, n, addr, _name in memcard.FIELDS:
            if rng.random() < 0.5:
                for k in range(n):
                    put(cpu, addr + k, 1, rng.randrange(256))
        for _off, n, addr, stride, _name in memcard.BLOCKS:
            if rng.random() < 0.3:
                for k in range(n):
                    put(cpu, addr + k * stride, 1, rng.randrange(256))
    return [SAVE_BUFFER]


# --- the card's boxes -------------------------------------------------------

# Each builder writes its lines -- x, y and the 24 glyphs it copies, 0x1c
# bytes a line -- into the buffer it is handed, which its caller draws with
# sub_8001eb3c: menu.gd card_box answers for every one of them.
CARD_BOXES = {"sub_8001fe9c": 0x8001FE9C, "sub_8001ff94": 0x8001FF94,
              "sub_8002090c": 0x8002090C, "sub_8002098c": 0x8002098C,
              "sub_80020a84": 0x80020A84, "sub_80020b7c": 0x80020B7C,
              "sub_80020c74": 0x80020C74, "sub_80020d6c": 0x80020D6C,
              "sub_80020dec": 0x80020DEC, "sub_80020e6c": 0x80020E6C}
BOX_BUFFER = ARGS


def _box_buffer(args):
    """The buffer and past it: two lines' worth, and one more."""
    return [(BOX_BUFFER, 0x54)]


def make_card_box(rng, cpu):
    """The buffer strewn, so that a byte left as it was is seen."""
    for i in range(0x54):
        put(cpu, BOX_BUFFER + i, 1, rng.randrange(256))
    return [BOX_BUFFER]


def make_load_failed(rng, cpu):
    """sub_80020e6c with save_load_slot's answers -- 1, the file not read; 2,
    the sum -- and others it is never handed."""
    make_card_box(rng, cpu)
    return [BOX_BUFFER, rng.choice((1, 1, 2, 2, 0, 3, 0xFFFFFFFF, rng.randrange(1 << 32)))]


# --- the card's state ------------------------------------------------------

CARD_EVENTS = mipsrun.GP + 0x194     # sub_80027f2c's four OpenEvent(SwCARD, ...) handles
TEST_EVENT, CARD_INFO = 0x800795B0, 0x80061BE4
FILE_OPEN, FILE_CLOSE, ERASE = 0x800795E0, 0x80079320, 0x80079350


def make_card_state(rng, cpu):
    """card_state with the BIOS stood in: the four handles at random, the
    event that comes -- the end of the I/O, the time out, a new card, an error
    -- after the four tests that clear them, and what FileOpen hands back: a
    descriptor, -1, or another word. The event and the descriptor go to the
    self-test as the case's `extra`."""
    ev = rng.choice((0, 0, 1, 2, 2, 3))
    fd = rng.choice((-1, -1, 0, 1, 3, 15, -2, 0x7FFFFFFF, rng.randrange(1 << 32)))
    handles = rng.sample(range(0xF1000000, 0xF1001000), 4)
    for k, h in enumerate(handles):
        put(cpu, CARD_EVENTS + 4 * k, 4, h)
    seen = {"tests": 0}

    def test_event(c):
        seen["tests"] += 1
        if seen["tests"] <= 4:                       # sub_80028d0c's clearing
            return 0
        return 1 if (c.r[4] & 0xFFFFFFFF) == handles[ev] else 0
    cpu.hooks[TEST_EVENT] = test_event
    cpu.hooks[CARD_INFO] = lambda c: 1
    cpu.hooks[FILE_OPEN] = lambda c: fd & 0xFFFFFFFF
    cpu.hooks[FILE_CLOSE] = lambda c: 1
    cpu.hooks[ERASE] = lambda c: 1
    cpu.extra = {"event": ev, "fd": fd & 0xFFFFFFFF}
    return []


# --- USE and the menu's button ---------------------------------------------

STATE_P, BUTTONS, BUTTONS_PREV = 0x801B25E5, 0x801B265C, 0x801B265E
BIND_USE, BIND_MENU, SWING_CLOCK = 0x80081876, 0x80081872, 0x801B25A4
LEVEL_BUSY, LEVEL_BLOCK, GAME_EXIT = 0x8018FAD4, 0x8018FAD8, 0x8009C3F8
RES_UPLOAD_WAIT, LEVEL_LOAD, PAUSE_MENU = 0x80019538, 0x80018358, 0x8001A774
# pad.py's four action schemes' USE and menu slots (CIRCLE/CROSS either way)
USE_MENU_BINDS = ((0x20, 0x40), (0x20, 0x40), (0x40, 0x20), (0x40, 0x20))
USE_STANDS = {
    0x8005E2D0: ("object_interact", 0),
    0x80030568: ("render_frame_bare", 0),
    0x8001BEA8: ("map_mark_seen", 0),
    0x800290D8: ("sub_800290d8", 1),
    0x800422B8: ("render_frame", 2),
    0x8005CBE0: ("use_item", lambda c: [c.r[6] & 0xFFFFFFFF]),
    0x80028F90: ("save_loaded_fixup", 0),
    0x80029188: ("level_enter_anew", lambda c: [c.r[4], c.r[5], c.r[6], c.r[7],
                                                c.rd(c.r[29] + 0x10, 4), c.rd(c.r[29] + 0x14, 4)]),
    0x8002B6F0: ("clear_movement_state", 0),
}


def make_use_menu(rng, cpu):
    """sub_800305d8 over a snapshot, its callees stood in for: the player's
    state (0x11 among them), this frame's and last frame's words with the USE
    and menu slots of a scheme now set, now not, the swing's clock, the block
    in hand and game_exit at random. level_load ends the level's load after
    one to three rounds of the wait (level_change_busy put to 0 behind the
    trace's back: the load's own progress, which the port has no part of);
    pause_menu answers a thing, -1, -2, -3 or another word, which goes to the
    self-test as the case's `extra`."""
    use, menu = rng.choice(USE_MENU_BINDS) if rng.random() < 0.8 else \
        (1 << rng.randrange(16), 1 << rng.randrange(16))
    put(cpu, STATE_P, 1, rng.choice((0, 0, 0, 0x10, 0x12, 0x11, 3, 4, 5, rng.randrange(256))))
    put(cpu, BIND_USE, 2, use)
    put(cpu, BIND_MENU, 2, menu)

    def word():
        w = rng.randrange(0x10000) if rng.random() < 0.3 else 0
        if rng.random() < 0.5:
            w |= use
        if rng.random() < 0.5:
            w |= menu
        return w
    put(cpu, BUTTONS, 2, word())
    put(cpu, BUTTONS_PREV, 2, word() if rng.random() < 0.5 else 0)
    put(cpu, SWING_CLOCK, 2, rng.choice((-1, -1, -1, 0, 5, rng.randrange(0x10000))))
    put(cpu, LEVEL_BUSY, 2, rng.choice((1, 1, 0, 2)))
    put(cpu, LEVEL_BUSY + 0x17, 1, rng.choice((0, 0, 1)))
    for i in range(5):
        put(cpu, LEVEL_BLOCK + i, 1, rng.choice((rng.randrange(28), 0xFF, rng.randrange(256))))
    put(cpu, GAME_EXIT, 4, rng.choice((0, 0, 3, rng.randrange(1 << 32))))
    rounds = rng.randrange(1, 4)
    answer = rng.choice((-1, -1, -2, -3, -3, rng.randrange(150), rng.randrange(150), 0,
                         -4, -0x63, rng.randrange(1 << 31)))
    seen = {"loads": 0}

    def wait(c):
        c.calls.append(["res_upload_wait"])
        return 0

    def load(c):
        c.calls.append(["level_load"])
        seen["loads"] += 1
        if seen["loads"] >= rounds:
            mipsrun.CPU.wr(c, LEVEL_BUSY, 2, 0)
        return 0

    def pause(c):
        c.calls.append(["pause_menu"])
        return answer & 0xFFFFFFFF
    cpu.hooks[RES_UPLOAD_WAIT] = wait
    cpu.hooks[LEVEL_LOAD] = load
    cpu.hooks[PAUSE_MENU] = pause
    cpu.extra = {"answer": answer}
    return []


# --- the loader ------------------------------------------------------------

LEVEL = 0x8018FAD9               # the level in hand: the case's, the loader reads none of it
VBLANK = 0x801C12E8              # vblank_count, the loader's clock for classes 0x1f, 0x16, 0x12
FORCED = 0x801B2574              # objects_forced_present, which object_set_present tests
PLACE = mipsrun.FDAT_BUFFER + 0x4250   # the 350 records, where level_load hands them over
# The classes whose arms copy cells by the record's bytes (stamp_rect,
# stamp_table): strewn, their rectangles would run off the grid into the
# rest of RAM, which the port's grid does not hold.
STAMPERS = (0x00, 0x01, 0x02, 0x1B, 0x57, 0x5A, 0x03, 0x04, 0x05, 0x54)
_levels_made = {}


def loader_rams():
    """Every level as level_load hands it to load_object_placement
    (mipsrun.level_setup): its grid, type rows, overlay and records in, the
    table blank, and its number at LEVEL for the case to know it by."""
    out = []
    _levels_made.clear()
    for lv in range(28):
        cpu = mipsrun.level_setup(lv)
        cpu.ram[LEVEL & 0x1FFFFF] = lv
        out.append(bytes(cpu.ram))
    return out


def make_loader(rng, cpu):
    """A level's records as on the disc (each level's first case), or strewn
    at random: of the records whose class stamps nothing, the layer, the
    yaw, the fine offsets and the eight bytes the record keeps at +0x38, and
    now and then another type of such a class -- with the frame count,
    objects_forced_present and the player's place (in one of the level's
    zones, now and then) at random."""
    import objops
    lv = cpu.rd(LEVEL, 1)
    n = _levels_made.get(lv, 0)
    _levels_made[lv] = n + 1
    cpu.extra = {"level": lv}
    put(cpu, VBLANK, 4, rng.randrange(1 << 32))
    if n == 0:
        return [PLACE]
    rows = objops.type_rows(level=lv)
    # another type by its class first, so that a class with one row comes up
    # as often as one with forty; 0x57 too, whose rectangle is put in reach
    by_class = {}
    for t, r in enumerate(rows):
        if r and len(r) == 24 and (r[0] not in STAMPERS or r[0] == 0x57):
            by_class.setdefault(r[0], []).append(t)
    put(cpu, FORCED, 2, rng.choice((0, 0, 0, 1)))
    # bit 0x80 of a layer's +4 here and there, which a gate's stamp_table clears
    for c in range(80 * 80):
        for o in (4, 9):
            if rng.random() < 0.3:
                a = mipsrun.LEVEL_GRID + 10 * c + o
                put(cpu, a, 1, cpu.rd(a, 1) | 0x80)
    zones = []
    ours = [k for k in range(350) if (lambda t: t != 0xFF and t < len(rows) and rows[t]
                                      and rows[t][0] not in STAMPERS)(cpu.rd(PLACE + 24 * k + 4, 2))]
    # every class the level's rows have, on one record at least
    given = dict(zip(rng.sample(ours, min(len(ours), len(by_class))), sorted(by_class)))
    for k in range(350):
        at = PLACE + 24 * k
        t = cpu.rd(at + 4, 2)
        if k not in ours:
            continue                    # 0xff is no object: its cell is often (255, 255)
        if k in given or rng.random() < 0.5:
            if k in given or rng.random() < 0.2:
                t = rng.choice(by_class[given[k] if k in given else rng.choice(sorted(by_class))])
                put(cpu, at + 4, 2, t)
            cls = rows[t][0]
            put(cpu, at, 1, rng.choice((0, 1, 2, 2, 3)))
            put(cpu, at + 6, 2, rng.randrange(0x10000))
            if 1 <= cpu.rd(at + 1, 1) <= 78 and 1 <= cpu.rd(at + 2, 1) <= 78:
                for o in (8, 0xA):
                    put(cpu, at + o, 2, rng.randrange(-0x400, 0x400))
            put(cpu, at + 0xC, 2, rng.randrange(-0x2000, 0x800))
            if cls == 0xE0 and rng.random() < 0.3:
                put(cpu, at + 0xA, 2, 0xFF)
            for i in range(8):
                if rng.random() < 0.5:
                    put(cpu, at + 0x10 + i, 1,
                        rng.choice((0, 0xFF, rng.randrange(8), rng.randrange(256))))
            if cls == 0x57:
                # its rectangle: where to (+0x39, +0x3a), from (+0x3b + w, +0x3c),
                # w and h (+0x3d, +0x3e), all well inside the grid
                for i, v in enumerate((rng.randrange(5, 70), rng.randrange(5, 70),
                                       rng.randrange(5, 65), rng.randrange(5, 70),
                                       rng.randrange(1, 4), rng.randrange(1, 4))):
                    put(cpu, at + 0x11 + i, 1, v)
        t = cpu.rd(at + 4, 2)
        if t < len(rows) and rows[t] and rows[t][0] == 0xE3:
            zones.append(at)
    x, z = rng.randrange(80 << 11), rng.randrange(80 << 11)
    if zones and rng.random() < 0.7:
        at = rng.choice(zones)
        cx = cpu.rd(at + 2, 1) + _s16(cpu.rd(at + 0xA, 2)) // 2048
        cz = cpu.rd(at + 1, 1) + _s16(cpu.rd(at + 8, 2)) // 2048
        x = ((cx + rng.randrange(max(cpu.rd(at + 0x10, 1), 1))) << 11) + rng.randrange(2048)
        z = ((cz + rng.randrange(max(cpu.rd(at + 0x11, 1), 1))) << 11) + rng.randrange(2048)
    put(cpu, POS, 4, x)
    put(cpu, POS + 8, 4, z)
    return [PLACE]


def _whole_table(args):
    """The loader's context: the whole object table, every byte of its 396 slots."""
    return [(OBJECT, 396 * mipsrun.OBJECT_STRIDE)]


# --- the creatures' table ----------------------------------------------------

ACTOR_TABLE, ACTOR_STRIDE, ACTOR_SLOTS = 0x80185DA8, 0x88, 200
ENTITY_TABLE, ENTITY_STRIDE = 0x8018C7E8, 120
# What collide_at_cell and tile_collision leave of their working: the cell
# and the layer they read, the base height, the surface, the ceiling, the
# mask, the push -- the port's KFCollision.query keeps all of it in locals
# and answers the surface, which is what actor_stand_at_home keeps.
COLLISION_WORK = {a: "tile_collision's working state (collision_cell_ptr .. the push), "
                     "which the port's query keeps in locals and answers"
                  for a in range(0x801E6460, 0x801E64C0)}
_actor_levels = {}


def actor_rams():
    """Every level as level_load hands it to actor_table_build: what
    loader_rams has (the entry's chain at fdat_load_buffer) with link 0
    block_copy'd into entity_table, as level_load+0x3f8 copies it."""
    out = []
    _actor_levels.clear()
    for ram in loader_rams():
        cpu = mipsrun.CPU(bytearray(ram))
        n = cpu.rd(mipsrun.FDAT_BUFFER, 4)
        for i in range(n):
            cpu.ram[(ENTITY_TABLE + i) & 0x1FFFFF] = cpu.ram[(mipsrun.FDAT_BUFFER + 4 + i) & 0x1FFFFF]
        out.append(bytes(cpu.ram))
    return out


def make_actor_table(rng, cpu):
    """A level's 200 records as on the disc (each level's first case), or
    strewn at random: the category (the follower's 3 and 4 among them, 0xff
    an empty slot), the kind among the level's forty, the flags, the home
    cell well inside the grid, the chance, the floor, the yaw, the fine
    offsets and the height (-1 now and then, which a follower's category 3
    fills from its kind); and of the forty kinds the bytes it copies -- the
    model, +9, the radius, the height, +0x1a, +0x1c, +0x32 and the flags,
    0x10 (a follower) and 0x400 (on the floor's base) turned now and then."""
    lv = cpu.rd(LEVEL, 1)
    n = _actor_levels.get(lv, 0)
    _actor_levels[lv] = n + 1
    cpu.extra = {"level": lv}
    recs = mipsrun.FDAT_BUFFER + cpu.rd(mipsrun.FDAT_BUFFER, 4) + 8
    if n == 0:
        return [recs]
    stamped = _stamped_cells(lv)
    for k in range(40):
        if rng.random() < 0.5:
            continue
        e = ENTITY_TABLE + ENTITY_STRIDE * k
        put(cpu, e, 1, rng.randrange(256))
        put(cpu, e + 9, 1, rng.randrange(256))
        put(cpu, e + 0x12, 2, rng.choice((0x100, 0x200, 0x320, 0x400, rng.randrange(0x40, 0x1000))))
        put(cpu, e + 0x14, 2, rng.choice((0x400, 0x6A4, 0x800, rng.randrange(0x40, 0x2000))))
        put(cpu, e + 0x1A, 2, rng.choice((0xFFFF, rng.randrange(0x200), rng.randrange(0x10000))))
        put(cpu, e + 0x1C, 2, rng.choice((0xFFFF, rng.randrange(0x400), rng.randrange(0x10000))))
        put(cpu, e + 0x32, 2, rng.choice((0x1000, rng.randrange(0x10000))))
        put(cpu, e + 0x34, 4, cpu.rd(e + 0x34, 4) ^ rng.choice((0, 0x10, 0x400, 0x410,
                                                                rng.randrange(1 << 32))))
    for k in range(ACTOR_SLOTS):
        at = recs + 16 * k
        if rng.random() < 0.4:
            # as on the disc, but off a stamped cell: a kind strewn may no
            # longer stand on the floor's base there, as level 19's slot 26
            # does on (3, 16)
            if (cpu.rd(at + 4, 1), cpu.rd(at + 3, 1)) in stamped:
                cz, cx = rng.randrange(1, 79), rng.randrange(1, 79)
                while (cx, cz) in stamped:
                    cz, cx = rng.randrange(1, 79), rng.randrange(1, 79)
                put(cpu, at + 3, 1, cz)
                put(cpu, at + 4, 1, cx)
            continue
        put(cpu, at, 1, rng.choice((0, 1, 2, 3, 3, 4, 5, 8, 0xFF, rng.randrange(256))))
        put(cpu, at + 1, 1, rng.randrange(40))
        put(cpu, at + 2, 1, rng.randrange(256))
        cz, cx = rng.randrange(1, 79), rng.randrange(1, 79)
        while (cx, cz) in stamped:
            cz, cx = rng.randrange(1, 79), rng.randrange(1, 79)
        put(cpu, at + 3, 1, cz)
        put(cpu, at + 4, 1, cx)
        put(cpu, at + 5, 1, rng.randrange(256))
        put(cpu, at + 6, 1, rng.randrange(256))
        put(cpu, at + 7, 1, rng.choice((0, 1, 2, 2, rng.randrange(256))))
        put(cpu, at + 8, 2, rng.randrange(0x10000))
        for o in (10, 12):
            put(cpu, at + o, 2, rng.choice((0xFFFF, rng.randrange(0x800), rng.randrange(0x800))))
        put(cpu, at + 14, 2, rng.choice((0xFFFF, 0, rng.randrange(-0x800, 0x800))))
    return [recs]


_stamped = {}


def _stamped_cells(lv):
    """The cells load_object_placement stamps on level `lv` -- whose
    collision fields (each layer's height and shape, the rotation in its +2's
    low bits) differ between the grid off the
    disc and the grid the loader leaves -- and every cell next to one, which
    a creature's radius reaches. actor_table_build runs before the loader;
    the port's collision (collNN.json) is the grid after it. No level places
    a creature on one (each level's first case, its records as on the disc),
    and the strewn cases keep off them (BACKLOG.md §12, the collision off
    KFGrid)."""
    if lv not in _stamped:
        import collision
        import objload
        pre, post = objload.grid_of(lv), collision.Level(lv).grid
        near = set()
        for c in range(80 * 80):
            if any(pre[10 * c + o] != post[10 * c + o] for o in (1, 3, 6, 8)) or \
                    any((pre[10 * c + o] ^ post[10 * c + o]) & 3 for o in (2, 7)):
                for dx in (-1, 0, 1):
                    for dz in (-1, 0, 1):
                        near.add((c % 80 + dx, c // 80 + dz))
        _stamped[lv] = near
    return _stamped[lv]


def make_actor_clear(rng, cpu):
    """The snapshot's table as it stands, the frame the creatures' choosing
    counts and actor_skip_mask strewn, so that their zeroes are seen."""
    put(cpu, 0x8018FACC, 4, rng.randrange(1 << 32))
    put(cpu, 0x8018FAA8, 1, rng.randrange(1, 256))
    return []


_entity_levels = {}


def entity_rams():
    """actor_rams, the count of each level's cases begun again."""
    _entity_levels.clear()
    return actor_rams()


def make_entity_init(rng, cpu):
    """A level's forty kinds as level_load copies them (each level's first
    case), or their sixteen words at +0x38 strewn -- -1 now and then, an
    offset into what follows the records, anything -- and now and then a
    kind's +0 0xff, where the walk stops."""
    lv = cpu.rd(LEVEL, 1)
    n = _entity_levels.get(lv, 0)
    _entity_levels[lv] = n + 1
    if n == 0:
        return []
    for k in range(40):
        e = ENTITY_TABLE + ENTITY_STRIDE * k
        if rng.random() < 0.04:
            put(cpu, e, 1, 0xFF)
        for i in range(16):
            if rng.random() < 0.3:
                put(cpu, e + 0x38 + 4 * i, 4, rng.choice((0xFFFFFFFF, rng.randrange(0x2000),
                                                          rng.randrange(1 << 32))))
    return []


def _kinds(args):
    """entity_table_init's context: the forty records."""
    return [(ENTITY_TABLE, 40 * ENTITY_STRIDE)]


LEVEL_HOOKS = 0x8018FAE0          # the word that points at the level's overlay's entries


def make_retire(rng, cpu):
    """A snapshot's creatures, a dozen of the slots in use strewn: the
    category (1 mostly), the state (+9, 1 mostly), the opcode and phase
    (+0xe 3 and +0xf 0xf0 mostly: dying), +0x70 and the clock (+0x18) about
    0x800, and the place (+0x2c..+0x34) anywhere, so that a creature sent
    home is seen to move. The level's entry 19 -- the word at level_hooks +
    0x4c -- stood in and logged with its slot. The home is each slot's own
    as the snapshot has it, off the cells the object loader stamps."""
    lv = cpu.rd(LEVEL, 1)
    cpu.extra = {"level": lv}
    hook = cpu.rd(cpu.rd(LEVEL_HOOKS, 4) + 0x4C, 4)

    def entry19(c):
        c.calls.append(["entry19", ((c.r[4] & 0xFFFFFFFF) - ACTOR_TABLE) // ACTOR_STRIDE])
        return 0
    cpu.hooks[hook] = entry19
    stamped = _stamped_cells(lv) if lv < 28 else set()
    used = [k for k in range(ACTOR_SLOTS)
            if cpu.rd(ACTOR_TABLE + ACTOR_STRIDE * k, 1) != 0xFF
            and (cpu.rd(ACTOR_TABLE + ACTOR_STRIDE * k + 8, 1),
                 cpu.rd(ACTOR_TABLE + ACTOR_STRIDE * k + 7, 1)) not in stamped]
    for k in rng.sample(used, min(12, len(used))):
        at = ACTOR_TABLE + ACTOR_STRIDE * k
        put(cpu, at, 1, rng.choice((1, 1, 1, 0, 2, 8)))
        put(cpu, at + 9, 1, rng.choice((1, 1, 1, 0, 2, 3)))
        put(cpu, at + 0xE, 1, rng.choice((3, 3, 3, 2, rng.randrange(256))))
        put(cpu, at + 0xF, 1, rng.choice((0xF0, 0xF0, 0xF0, 0, 0xFF)))
        put(cpu, at + 0x70, 2, rng.choice((0, 0, 0, 1, 0x63, 0x8000, rng.randrange(0x10000))))
        put(cpu, at + 0x18, 2, rng.choice((0x800, 0x801, 0, 0x400, 0xFFFF, rng.randrange(0x10000))))
        for i in range(3):
            put(cpu, at + 0x2C + 4 * i, 4, rng.randrange(-0x40000, 0x40000))
    return []


def _whole_actor_table(args):
    """actor_table_build's context: every byte of the 200 slots."""
    return [(ACTOR_TABLE, ACTOR_SLOTS * ACTOR_STRIDE)]


# --- the menus' turning model ----------------------------------------------

MODEL_SWITCH = 0x801B25DF        # OPTION 2's third switch: the lists turn the chosen thing
MODEL_AT = mipsrun.GP + 0x1C     # godot/menumodel.gd's window, gp+0x1c .. gp+0x194
MODEL_SIZE = 0x178
QUANTITY = mipsrun.GP + 0x48
PLAYER_GOLD = 0x801B2534
READ_ENTRY_A, READ_ENTRY_C = 0x80019CC4, 0x80027D88
FILE_CHECKSUM = 0x80019B68
MODEL_DRAW = 0x8004290C          # sub_8004290c: the posed model under the menu's light
PAD_READ_LATCH, PAD_DRAIN = 0x800279A4, 0x800279D8
# The read, the buffer, the CD and the GTE: Godot's (data/engine.json).
MODEL_STANDS = {0x80061E00: (None, 0),             # the CD paused before the sum
                0x800194F0: (None, 0),             # the read's buffer taken
                0x80019518: (None, 0),             # free_resource
                0x80035C44: (None, 0),             # the model posed into slot 3
                0x80076168: (None, 0),             # RotMatrix
                0x80077C9C: (None, 0), 0x80074A64: (None, 0),   # the light matrix
                0x80074A94: (None, 0),             # the colour matrix
                0x80074A34: (None, 0), 0x80074AC4: (None, 0)}   # rotation, translation
MODEL_ALLOW = {a: "the read's sectors and buffer (gp+0x20, gp+0x168, gp+0x16c): "
                  "Godot's resources, which the port's read is"
               for a in list(range(mipsrun.GP + 0x20, mipsrun.GP + 0x24))
               + list(range(mipsrun.GP + 0x168, mipsrun.GP + 0x170))}
CHROME_ALLOW = {a: "pad_read_latch's latch (gp+0x34), which SELECT or START held lets go: "
                   "the port's pad, menu.gd _process, has no latch to let go"
                for a in range(mipsrun.GP + 0x34, mipsrun.GP + 0x38)}


def _strew_model(rng, cpu):
    """The turning model's words at random -- no read, one under way, done,
    failed; posed or not; nothing picked, 0xff, a thing, anything; a sum to
    check or none; the thing read or checked; the place and the angles as a
    read leaves them or anything, the spin 4 or anything -- and the switch,
    mostly on."""
    put(cpu, MODEL_SWITCH, 1, rng.choice((1, 1, 1, 0)))
    put(cpu, mipsrun.GP + 0x1C, 4, rng.choice((0, 1, 2, 2, 2, 3)))
    put(cpu, mipsrun.GP + 0x24, 4, rng.choice((0, 1, 1)))
    put(cpu, mipsrun.GP + 0x28, 4, rng.choice((-1, -1, -1, 0xFF, rng.randrange(150),
                                               rng.randrange(1 << 32))))
    put(cpu, mipsrun.GP + 0x2C, 4, rng.choice((0, 0, 1, rng.randrange(1, 64))))
    put(cpu, mipsrun.GP + 0x30, 4, rng.choice((-1, -1, rng.randrange(150))))
    for i in range(3):
        put(cpu, mipsrun.GP + 0x180 + 2 * i, 2,
            rng.choice((0, 0x3E8 if i == 2 else 0, rng.randrange(0x10000))))
        put(cpu, mipsrun.GP + 0x188 + 2 * i, 2,
            rng.choice((0, rng.randrange(0x1000), rng.randrange(0x10000))))
    put(cpu, mipsrun.GP + 0x190, 4, rng.choice((4, 4, 0, -3, 0x7FFF, rng.randrange(1 << 32))))


def make_model_pick(rng, cpu):
    """menu_model_pick over a snapshot: the switch and the words strewn, a
    thing's id or anything."""
    _strew_model(rng, cpu)
    put(cpu, QUANTITY, 4, rng.choice((1, 2, 7, 99)))
    return [rng.choice((rng.randrange(150), 0xFF, rng.randrange(1 << 32)))]


def make_model_turn(rng, cpu):
    """sub_80025be8 over a snapshot, its words strewn and its argument the
    chosen row's thing -- now and then 0xff, none, or anything above it.
    read_entry_c answers 1 (the logic asks only whether the sectors
    are 0) and file_checksum good or bad; the draw is a call, ["draw"]."""
    _strew_model(rng, cpu)
    answer = rng.choice((0, 0, 0, 1, 0x5A))

    def read_a(c):
        c.calls.append(["read_entry_a", c.r[4], c.r[5]])
        return 0x2000

    def read_c(c):
        c.calls.append(["read_entry_c", c.r[4], c.r[5] & 0xFFFF])
        return 1

    def summed(c):
        c.calls.append(["file_checksum"])
        return answer

    def draw(c):
        c.calls.append(["draw"])
        return 0
    cpu.hooks[READ_ENTRY_A] = read_a
    cpu.hooks[READ_ENTRY_C] = read_c
    cpu.hooks[FILE_CHECKSUM] = summed
    cpu.hooks[MODEL_DRAW] = draw
    cpu.extra = {"good": answer == 0}
    return [rng.choice((rng.randrange(150), rng.randrange(150), 0xFF, rng.randrange(1 << 32)))]


CHROME_WORDS = (0x1000, 0x4000, 0x2000, 0x8000, 0x20, 0x40, 0x10, 0x80, 0)


def make_chrome(rng, cpu):
    """ui_menu_chrome over a snapshot: a list's record at ARGS -- its count
    (none, a few, many), rows, the rows shown, the selection and its row,
    mostly as a list keeps them -- its counts, prices and things, the kind
    (0 none, 1 buying, 2 storing or selling, 3), the gold, the quantity, the
    scheme's confirm and cancel, the model's words; one word read, a button
    or SELECT or START with the shoulders, the triangle and the square, or
    anything; the two answers' words strewn."""
    _strew_model(rng, cpu)
    n = rng.choice((0, 1, 2, 3, 5, 12, 40, 150, rng.randrange(256)))
    rows = rng.choice((3, 5, 8, rng.randrange(1, 12)))
    if n and rng.random() < 0.85:
        sel = rng.randrange(n)
        row = min(sel, rng.randrange(rows))
        first = sel - row
    else:
        sel, row, first = rng.randrange(256), rng.randrange(256), rng.randrange(256)
    rec = ARGS
    put(cpu, rec + 0x1E, 1, n)
    put(cpu, rec + 0x1F, 1, rows)
    put(cpu, rec + 0x20, 1, first)
    put(cpu, rec + 0x21, 1, sel)
    put(cpu, rec + 0x22, 1, row)
    put(cpu, rec + 0x2C, 4, ARGS + 0x100)
    put(cpu, rec + 0x30, 4, ARGS + 0x200)
    for i in range(256):
        put(cpu, ARGS + 0x100 + i, 1, rng.choice((1, 2, 5, 98, 99, rng.randrange(256))))
        put(cpu, ARGS + 0x200 + 4 * i, 4, rng.choice((10, 100, 3000, rng.randrange(1 << 20))))
        put(cpu, ARGS + 0x700 + i, 1, rng.randrange(256))
    put(cpu, PLAYER_GOLD, 4, rng.choice((0, 50, 1000, 99999, rng.randrange(1 << 32))))
    put(cpu, QUANTITY, 4, rng.choice((1, 1, 2, 5, 98, 99)))
    confirm, cancel = rng.choice(((0x20, 0x40), (0x40, 0x20)))
    put(cpu, mipsrun.GP + 0x38, 4, confirm)
    put(cpu, mipsrun.GP + 0x3C, 4, cancel)
    put(cpu, ARGS + 0x80, 4, rng.randrange(1 << 32))
    put(cpu, ARGS + 0x84, 4, rng.choice((-0x63, rng.randrange(1 << 32))))
    r = rng.random()
    if r < 0.45:
        word = rng.choice(CHROME_WORDS)
    elif r < 0.85:
        word = rng.choice((0x100, 0x800, 0x900)) | sum(
            b for b in (0x8, 0x2, 0x4, 0x1, 0x10, 0x80) if rng.random() < 0.3)
        if rng.random() < 0.3:
            word |= rng.choice(CHROME_WORDS)
    else:
        word = rng.randrange(0x10000)

    def latch(c):
        return word
    cpu.hooks[PAD_READ_LATCH] = latch
    cpu.hooks[PAD_DRAIN] = lambda c: 0
    cpu.hooks[mipsrun.VSYNC] = lambda c: 0
    cpu.extra = {"word": word}
    return [rec, rng.choice((0, ARGS + 0x700)), ARGS + 0x80, ARGS + 0x84,
            rng.choice((0, 1, 2, 3))]


SPECS = {s.name: s for s in (
    Spec("apply_damage", 0x8002A6F4, "player.gd", "_apply_damage", make_apply_damage,
         {RAND: ("rand", 0), SOUND_PLAY_2D: ("sound_play_2d", 2)}, draws=2, allow=PADS, context=PLAYER_BLOCK),
    Spec("hp_add", 0x8002A6A0, "player.gd", "_hp_add", make_hp_add,
         {SOUND_PLAY_2D: ("sound_play_2d", 2)}, context=PLAYER_BLOCK),
    Spec("player_throw", 0x80030A6C, "player.gd", "_throw", make_player_throw,
         {SOUND_PLAY_2D: ("sound_play_2d", 2)}, allow=PADS, context=PLAYER_BLOCK),
    Spec("player_knock", 0x80030908, "player.gd", "_knock", make_player_knock, allow=PADS,
         context=PLAYER_BLOCK),
    Spec("player_vertical_pre", 0x8002ECBC, "player.gd", "_vertical_pre", make_vertical_pre,
         {SOUND_PLAY_2D: ("sound_play_2d", 2)}, allow=PADS, context=PLAYER_BLOCK),
    Spec("sub_80030c4c", 0x80030C4C, "player.gd", "drain_heal", make_drain_heal,
         {SOUND_PLAY_2D: ("sound_play_2d", 2)}, allow=PADS, context=PLAYER_BLOCK),
    Spec("player_knock_hard", 0x800309C8, "player.gd", "_knock_hard", make_player_knock,
         allow=PADS, context=PLAYER_BLOCK),
    Spec("plane_depth_check", 0x80028D54, "player.gd", "_plane_depth", make_plane_depth,
         {SOUND_PLAY_2D: ("sound_play_2d", 2)}, allow=PADS, context=PLAYER_BLOCK),
    Spec("player_restore", 0x8002B3A8, "player.gd", "_restore", make_restore,
         allow={**PADS, **RESTORE_ALLOW}, context=PLAYER_BLOCK),
    Spec("player_state_reset", 0x8003078C, "player.gd", "_knock_end", make_player_alone,
         allow={0x801B262A + i: "the view nod's other two, which nothing in the port sets" for i in range(4)},
         context=TILTED),
    Spec("player_tilt_spring", 0x8003047C, "player.gd", "_tilt", make_tilt_spring, context=TILTED),
    Spec("sub_80030af8", 0x80030AF8, "player.gd", "_spin_start", make_player_alone, context=PLAYER_BLOCK),
    Spec("clear_movement_state", 0x8002B6F0, "player.gd", "clear_movement",
         make_clear_movement, context=PLAYER_BLOCK),
    Spec("item_consume", 0x8001B254, "player.gd", "item_consume", make_item_consume,
         {mipsrun.UI_SOUND: ("ui_sound", 1)},
         context=lambda args: PLAYER_BLOCK + [(0x800C85E8, 150)]),
    Spec("equip_armour", 0x8002BB84, "player.gd", "equip_armour", make_equip_armour,
         allow=EQUIP_ALLOW, context=PLAYER_BLOCK),
    Spec("equip_weapon", 0x8002BDC0, "player.gd", "equip_weapon", make_equip_weapon,
         WEAPON_STANDS, allow=EQUIP_ALLOW, context=PLAYER_BLOCK),
    Spec("new_character", 0x8002B468, "player.gd", "new_character", make_new_character,
         WEAPON_STANDS, allow={**PADS, **RESTORE_ALLOW, **EQUIP_ALLOW, **{
             0x801B09FC: "set_spell_a/b's region byte, which vab_load reads for the bank "
                         "it loads; KFAudio.spell_bank takes the region as its argument"}},
         context=lambda args: PLAYER_BLOCK + [(0x801B77EC, 24 * 0x60)]),
    Spec("save_loaded_fixup", 0x80028F90, "player.gd", "save_loaded_fixup", make_save_fixup,
         {**WEAPON_STANDS, EFFECT_SPAWN: ("effect_spawn", _save_spawn)},
         allow={**PADS, **RESTORE_ALLOW, **EQUIP_ALLOW, **{
             0x801B09FC: "set_spell_a/b's region byte, which vab_load reads for the bank "
                         "it loads; KFAudio.spell_bank takes the region as its argument"}},
         context=PLAYER_BLOCK),
    Spec("reset_story_flags", 0x8005EA64, "static", "levelstate.gd reset_story_flags",
         make_reset_story, per=1),
    Spec("object_lerp", 0x8005BEE0, "static", "loot.gd object_lerp", make_object_lerp,
         ram=lambda: level_ram(0), per=420),
    Spec("script_interpreter", 0x8005C308, "static", "talk.gd begin, advance, closed", make_script,
         {0x800422B8: (None, 0), 0x80030568: (None, 0), 0x800608EC: ("seq_lookup", 2),
          0x80021114: ("shop", 1), 0x8002B6F0: (None, 0)}, per=860, ram=lambda: level_ram(0)),
    Spec("object_give", 0x8005DB30, "objtable", "loot.gd give_step", make_object_give,
         {0x80041EEC: ("announce", lambda c: [c.r[4], c.r[5]] if c.r[4] == 0x19 else [c.r[4]]), 0x80018CD0: (None, 0), 0x80015A48: (None, 0),
          0x8002B6F0: ("clear", 0)},
         ram=lambda: [level_ram(lv) for lv in (0, 1, 7, 14)], per=150),
    Spec("sub_80046dcc", 0x80046DCC, "static", "loot.gd object_aim", make_aim,
         ram=lambda: level_ram(0), per=300, ret=True),
    Spec("sub_8002b80c", 0x8002B80C, "static", "effects.gd player_near", make_player_near,
         ret=True),
    Spec("object_interact", 0x8005E2D0, "static", "interact.gd check_walk", make_interact,
         stand_ins=INTERACT_STAND, ram=lambda: [level_ram(lv) for lv in range(28)], per=30),
    Spec("object_interpreter 0x06", 0x80048790, "objtable", "loot.gd lid_step", make_lid,
         {EFFECT_SPAWN: ("effect_spawn", _spawn_args), OBJECT_SOUND: ("object_sound", 2)},
         arm=True, ram=lambda: level_ram(0), context=_record, per=300),
    Spec("object_interpreter 0x01", 0x8004814C, "objtable", "doors.gd swing_step", make_swing,
         {STAMP_RECT: ("stamp_rect", lambda c: _stamp_args(c)), OBJECT_SOUND: ("object_sound", 2)},
         arm=True, ram=lambda: [level_ram(lv) for lv in (0, 1, 4, 5, 6)], context=_record, per=200),
    Spec("object_interpreter 0x02", 0x800475F8, "objtable", "doors.gd gate_step", make_opens(2),
         {STAMP_RECT: ("stamp_rect", lambda c: _stamp_args(c)), OBJECT_SOUND: ("object_sound", 2)},
         arm=True, ram=lambda: [level_ram(lv) for lv in (4, 9, 12)], context=_record, per=200),
    Spec("object_interpreter 0x03", 0x800470C4, "objtable", "doors.gd lift_step", make_opens(3),
         {STAMP_TABLE: ("stamp_table", _table_args), OBJECT_SOUND: ("object_sound", 2)},
         arm=True, ram=lambda: [level_ram(lv) for lv in (0, 12)], context=_record, per=200),
    Spec("object_interpreter 0x04", 0x80047290, "objtable", "doors.gd lift_step", make_opens(4),
         {STAMP_TABLE: ("stamp_table", _table_args), OBJECT_SOUND: ("object_sound", 2)},
         arm=True, ram=lambda: level_ram(12), context=_record, per=400),
    Spec("object_interpreter 0x05", 0x80047444, "objtable", "doors.gd lift_step", make_opens(5),
         {STAMP_TABLE: ("stamp_table", _table_args), OBJECT_SOUND: ("object_sound", 2)},
         arm=True, ram=lambda: [level_ram(lv) for lv in (8, 13, 14, 23)], context=_record, per=100),
    Spec("object_interpreter 0x07", 0x80048960, "objtable", "loot.gd big_step", make_opens(7),
         {OBJECT_SOUND: ("object_sound", 2)}, arm=True,
         ram=lambda: [level_ram(lv) for lv in (0, 1, 12, 14, 15)], context=_record, per=100),
    Spec("object_interpreter 0x60", 0x8004B228, "objtable", "loot.gd fall_step", make_fall(0x60),
         arm=True, ram=lambda: level_ram(0), context=_record, per=200),
    Spec("object_interpreter 0x61", 0x8004B300, "objtable", "loot.gd fall_step", make_fall(0x61),
         arm=True, ram=lambda: level_ram(0), context=_record, per=200),
    Spec("object_interpreter 0x62", 0x8004B388, "objtable", "loot.gd fall_step", make_fall(0x62),
         {SPLASH: ("splash", 4)}, arm=True, ram=lambda: level_ram(0), context=_record, per=200),
    Spec("light_matrix_turn", 0x80016290, "static", "lighttable.gd matrix_turn", make_turn,
         ram=lambda: level_ram(0), per=300),
    Spec("light_table_reset", 0x800341E8, "static", "lighttable.gd reset", make_light_reset,
         per=6),
    Spec("light_table_step", 0x80034300, "static", "lighttable.gd step", make_light_step,
         ram=lambda: level_ram(0), per=30),
    Spec("render_flags_reset", 0x80034180, "static", "game.gd render_flags_reset",
         make_render_flags, per=1),
    Spec("vblank_tick", 0x80019570, "static", "game.gd vblank_tick", make_vblank_tick,
         per=20),
    Spec("map_mark_seen", 0x8001BEA8, "static", "map.gd mark_seen", make_map_seen,
         ram=lambda: level_ram(0), per=200),
    Spec("object_interpreter 0xe3", 0x8004A954, "objtable", "sky.gd zone_arm", make_zone, arm=True,
         ram=lambda: [level_ram(lv) for lv in (0, 3, 7)], context=_record, per=150),
    Spec("object_interpreter 0x09", 0x80048C34, "objtable", "objects.gd hide_named", make_hide,
         arm=True, ram=lambda: level_ram(0), context=_record, per=200),
    Spec("object_interpreter 0xe6", 0x8004AA60, "objtable", "objects.gd depth_bias",
         make_depth_bias, arm=True, ram=lambda: [level_ram(lv) for lv in (0, 1, 6)],
         context=_record, per=100),
    Spec("object_interpreter 0x12", 0x8004B204, "objtable", "objects.gd clock", make_clock,
         arm=True, ram=lambda: [level_ram(lv) for lv in (1, 2, 9)], context=_record, per=60),
    Spec("object_interpreter 0x31", 0x8004B154, "objtable", "objects.gd spin", make_spin,
         arm=True, ram=lambda: level_ram(0), context=_record, per=60),
    Spec("object_interpreter 0x59", 0x8004AC90, "objtable", "objects.gd vanish", make_vanish,
         arm=True, ram=lambda: level_ram(0), context=_record, per=400),
    Spec("object_interpreter 0xe7", 0x8004A120, "static", "teleports.gd fade_arm",
         make_fade_teleport, {FADE_FRAMES: ("fade_frames", 4), GRID_MARK: ("grid_mark", 4),
                              PLACE_PLAYER: ("place", 0), RES_WAIT: ("res_wait", 0),
                              SCREEN_FADE: ("screen_fade", 4)},
         arm=True, ram=lambda: level_ram(7), context=_record, per=300),
    Spec("object_mode", 0x80044900, "static", "objects.gd mode", make_object_mode,
         ram=lambda: level_ram(0), context=_mode_record, per=600),
    Spec("object_interpreter 0x08", 0x80048A8C, "static", "objects.gd slide", make_slide,
         {OBJECT_SOUND: ("object_sound", 2)},
         arm=True, ram=lambda: level_ram(0), context=_record, per=600),
    Spec("object_interpreter 0x57", 0x80049574, "static", "objects.gd flash", make_flash,
         {STAMP_RECT: ("stamp", _stamp_args), OBJECT_SOUND: ("object_sound", 2)},
         arm=True, ram=lambda: level_ram(0), context=_record, per=400),
    Spec("object_interpreter 0x11", 0x8004AE34, "static", "pedestals.gd arm", make_pedestal,
         {OBJECT_SOUND: ("object_sound", 2)},
         arm=True, ram=lambda: level_ram(4), context=_record, per=400),
    Spec("build_seq_index", 0x80060800, "static", "seq.gd build", make_seq_build, per=20),
    Spec("seq_lookup", 0x800608EC, "static", "seq.gd lookup", make_seq_lookup, per=40),
    Spec("sub_8001939c", 0x8001939C, "static", "heap.gd take", make_take, per=20, ret=True),
    Spec("sub_80019454", 0x80019454, "static", "heap.gd give_back", make_give_back, per=10),
    Spec("level_state_write", 0x8005EFD4, "static", "levelstate.gd store", make_level_state_write,
         per=12),
    Spec("save_serialise", 0x8005F7BC, "static", "card.gd serialise", make_serialise, per=4),
    Spec("records_talkers", 0x80060B0C, "static", "seq.gd talkers", make_talkers, per=20, ret=True),
    Spec("records_talker", 0x80060C54, "static", "seq.gd talker", make_talker, per=20, ret=True),
    Spec("seq_record_of", 0x80060CD0, "static", "seq.gd record_of", make_record_of, per=20,
         ret=True),
    Spec("records_line", 0x80060A10, "static", "seq.gd line_entry", make_line_entry, per=40,
         ret=True),
    Spec("text_fetch_page", 0x8001DBC4, "static", "seq.gd heard_lines", make_fetch,
         STALK_STANDS, context=_lines_buffer, per=20, ret=True),
    Spec("card_state", 0x800280D4, "static", "card.gd answer", make_card_state, per=10,
         ret=True),
    *(Spec(n, a, "static", "menu.gd card_box",
           make_load_failed if n == "sub_80020e6c" else make_card_box,
           context=_box_buffer, per=4 if n == "sub_80020e6c" else 1)
      for n, a in CARD_BOXES.items()),
    Spec("load_object_placement", 0x80044D9C, "objplace", "objplace.gd load_placement",
         make_loader, ram=loader_rams, context=_whole_table, per=2),
    Spec("sub_800305d8", 0x800305D8, "static", "player.gd use_and_menu", make_use_menu,
         USE_STANDS, per=20),
    Spec("actor_table_clear", 0x8004B8FC, "static", "actortable.gd clear", make_actor_clear,
         context=_whole_actor_table, per=2),
    Spec("entity_table_init", 0x80053084, "static", "actortable.gd entity_init", make_entity_init,
         ram=entity_rams, context=_kinds, per=3),
    Spec("actors_retire_marked", 0x8004B794, "static", "actors.gd retire_marked", make_retire,
         context=_whole_actor_table, allow=COLLISION_WORK, per=10),
    Spec("actor_table_build", 0x800530F8, "static", "actortable.gd build", make_actor_table,
         ram=actor_rams, context=_whole_actor_table, allow=COLLISION_WORK, per=3),
    Spec("menu_model_pick", 0x80027A9C, "static", "menumodel.gd pick", make_model_pick, per=10),
    Spec("sub_80025be8", 0x80025BE8, "static", "menumodel.gd turn", make_model_turn,
         MODEL_STANDS, allow=MODEL_ALLOW, per=40),
    Spec("ui_menu_chrome", 0x800222FC, "static", "menu.gd chrome_pad", make_chrome,
         {mipsrun.UI_SOUND: ("ui_sound", 1)}, allow=CHROME_ALLOW, per=60),
)}


def report(spec, cs, out=sys.stdout):
    """What the game's own read and left over `spec`'s cases, address by
    address, the executable's own data apart."""
    seen_in, seen_out, seen_rom = {}, {}, set()
    for c in cs:
        for a, h in c["in"]:
            for i in range(len(h) // 2):
                seen_in[a + i] = seen_in.get(a + i, 0) + 1
        for a, h in c["out"]:
            for i in range(len(h) // 2):
                seen_out[a + i] = seen_out.get(a + i, 0) + 1
        for a, h in c["rom"]:
            seen_rom.update(range(a, a + len(h) // 2))
    calls = sorted({c[0] for k in cs for c in k["calls"]})
    rand = sum(c["rand"] for c in cs)
    print(f"  {spec.name} ({spec.address:#x}, the port's {spec.script} {spec.function}): "
          f"{len(cs)} cases over the snapshots -- {len(seen_in)} bytes of state read, "
          f"{len(seen_out)} written, {len(seen_rom)} of the executable's own data; "
          f"calls {calls or 'none'}, {rand} rand draws", file=out)
    return seen_in, seen_out


def _cases_of(name):
    return cases(SPECS[name])


def export(out_dir):
    """against.json: every Spec's cases, for godot/selftest.gd _against. The
    Specs are run in four processes, each Spec drawing from its own seed, and
    written in their order."""
    import multiprocessing
    doc = {"_note": "tools/against.py: the game's own code over its cases -- what each "
                    "routine read before writing (in: state, rom: the executable's own), "
                    "what it left (out), the calls it made to what was stood in for "
                    "(calls) and its rand draws -- for the self-test to hold the port's "
                    "function to, through its script's MEM",
           "routines": []}
    with multiprocessing.get_context("fork").Pool(4) as pool:
        made = pool.map(_cases_of, list(SPECS), chunksize=1)
    for spec, cs in zip(SPECS.values(), made):
        doc["routines"].append({
            "routine": spec.name, "address": spec.address, "script": spec.script,
            "function": spec.function, "allow": {str(k): v for k, v in spec.allow.items()},
            "unmade": spec.unmade,
            "cases": cs})
    path = os.path.join(out_dir, "against.json")
    with open(path, "w") as fh:
        json.dump(doc, fh, separators=(",", ":"))
    return path


def main():
    a = sys.argv[1:]
    if a and a[0] == "--export":
        print(export(a[1] if len(a) > 1 else os.path.join(ROOT, "out", "godot")))
        return 0
    names = [x for x in a if not x.startswith("-")] or list(SPECS)
    for name in names:
        spec = SPECS[name]
        cs = cases(spec)
        seen_in, seen_out = report(spec, cs)
        if a and name in a:
            print("    read:  " + " ".join(f"{k:#x}" for k in sorted(seen_in)))
            print("    wrote: " + " ".join(f"{k:#x}" for k in sorted(seen_out)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
