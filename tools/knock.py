#!/usr/bin/env python3
"""Knock-back: what a blow does to the player after the HP, and the recording
that holds it to account.

    python3 tools/knock.py            the check, frame by frame where it differs
    python3 tools/knock.py --check    the check alone
    python3 tools/knock.py --game     aftermath against the game's own
                                      apply_damage, every snapshot
    python3 tools/knock.py 14 50      the push, shake and length of a 14 on 50 HP

## The blow

`actor_blow` (`0x8004d254`) is opcode 4's strike: `(0, rec+0xe, rec+0xf,
rec+0x10)` for the nearest, the reach, the lift and the arc, and on the stack
`rec+0x12`, `+0x14`, `+0x16` -- slash, blow, stab -- and `rec+0x11`. It hands
`player_take_hit` (`0x8002ab18`) **three** attacks in a0..a2 and `rec+0x11` in
a3, the five magic types zero, the scales 0x1000 and 0xa, and a pointer to the
creature's position lifted by `rec+0xf << 5`. **a3 is not an attack.** The
routine calls `damage_of_type` eight times -- a0, a1, a2 and arg4..arg8, against
the eight halves at `0x801b254a`..`0x801b2558` -- and a3 goes to a seven-arm
switch on its low nibble (the effects: `0x801b2560`, `0x801b2564`, the resisted
one at `0x801b255a`/`0x801b255c`, `0x801b2568`, `turn_slow_timer`, a cure, MP
drain) and on to `apply_damage` as its third argument. Its 0x40 and 0x80 bits
are read there.

## apply_damage (0x8002a6f4)

    nothing in player state 0x11, nothing for a damage of 0
    hp  = max(hp - dmg, 0)
    s2  = min((dmg << 12) / hp_max, 0x3b6)           the hit as a share of the HP
    s1  = s2 >> 2
    with an attacker:
      angles from it to the player, its Y raised by 0x352 (sub_80016c90:
        yaw = vec_angle(dx, dz), pitch = -vec_angle(dy, vec_length_2d) & 0xfff)
      s1  = max(s1, 0x50); kind & 0x40: min(s1 * 5, 0x258), else min(s1, 0x1c2)
      push = direction_from_angles(pitch, yaw) * s1 >> 12, its Y held to +-0xc8
    n   = max((0x514 - (s2 >> 1)) >> 2, 0x46)
    hp now 0          player_throw(push); 0x801b2658 = 0xdac, 0x801b265a = n
    no attacker       0x801b2658 = 0xdac, 0x801b265a = n and nothing else
    else  shake = isqrt(s2 << 2) held to 0x10..0x2a, doubled for kind & 0x40
      kind & 0x80     (0, 0, -shake or +shake on rand() < 0x4001) and
                      player_knock_hard (0x800309c8): state 0x12
      else            one of eight by ((yaw - view yaw 0x801b260a) + 0x100) >> 9:
                      (-s,0) (-s,s) (0,s) (s,s) (s,0) (s,-s) (0,-s) (-s,-s)
                      as (pitch, roll), and player_knock (0x80030908)

`player_knock`, unless the player is in state 7, 8 or 9: state 0x10, the push
into `player_velocity` (`0x801b266c`), the shake into the tilt velocity
(`0x801b2674`), vertical state 0x40 with the push's Y as its velocity.

## State 0x10 (the controller's arm at 0x80031b98)

    player_turn, player_look, player_walk          the player still steers
    player_velocity.y = 1
    player_move                                    the push, below
    0x8003047c                                     the tilt spring
    all three tilts 0: 0x8003078c                  state 0, both speeds 0, the
                                                   tilts and the angle offsets 0
    player_vertical

`player_move` (`0x8002f320`), with the collision at the player's radius, body
and 0x31:

    n = p + v                          clear: commit
    n.y = p.y                          clear: v.y = 1, shorten by 0x20, commit
    anything outside 0x205, or the surface more than 0x100 above the feet:
                                       stay, v unchanged
    else n.y = surface                 shorten by 0x38, commit
    shorten by c: L = vec_length_2d(v.x, v.z); L <= c: v = 0 and stay,
                  else v.xz = v.xz * (L - c) / L
    commit: p = n, v.y += 0x20

so on the ground the push loses 0x20 of length a frame and the player keeps
the step it had -- the shortened velocity is next frame's.

The tilt spring, per axis (`0x80016168` with target 0, 8 and 4):

    within 4 of the target and |vel| <= 8:  vel = target - tilt   (snap)
    else  vel -+= 8 towards the target, then 4 of friction off it
    tilt += vel

The view adds the tilts to its angles (`0x80032028`): pitch at `0x801b2608` is
`player_pitch + tilt.x + 0x801b2620 + 0x801b2628`, the yaw adds `tilt.y`, the
roll at `0x801b260c` adds `tilt.z`. A shake of 0x2a settles in **28 frames**;
0x10 in 4, 0x20 in 16.

## Checked

`emu/bp16.lua`'s recording has two knock-backs, both from level 0's first
kind (blow 40, stab 30), both 28 frames in state 0x10 -- what the spring gives
a shake of 0x2a, the cap every hit of 12 or more on 50 HP reaches. The landing
out of state 0x40 falls through into 0x50 in the same frame: 15 -> -285 with a
crouch of 4 in one, 22 -> -278 and 6 in the other, then 0 and 0, as
`movement.walk_step` now has it. The first push, where no button is held, is
reproduced frame by frame from its first step; the second is predicted from the
creature's logged position before it happens.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import movement                                                      # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")

SHARE_CAP = 0x3B6        # 0x8002a790
PUSH_MIN = 0x50          # 0x8002a7e4
PUSH_CAP = 0x1C2         # 0x8002a814
PUSH_CAP_HEAVY = 0x258   # 0x8002a800
PUSH_Y = 0xC8            # 0x8002a848
RAISE = 0x352            # 0x8002a7cc: the attacker's point, raised
SHAKE_MIN, SHAKE_MAX = 0x10, 0x2A
FLASH = 0xDAC            # 0x801b2658
FLASH_BASE, FLASH_MIN = 0x514, 0x46
HEAVY, HARD = 0x40, 0x80
SHAKES = ((-1, 0), (-1, 1), (0, 1), (1, 1), (1, 0), (1, -1), (0, -1), (-1, -1))
SPRING_ACCEL, SPRING_FRICTION = 8, 4      # 0x80030488, 0x800304b0
CUT, CUT_STEP = 0x20, 0x38                # 0x8002f4a0, 0x8002f590
STEP = 0x100                              # 0x8002f578
GRAVITY = 0x20                            # 0x8002f408
SOFT = 0x205                              # what player_move lets it step onto


def s16(v):
    return movement.s16(v)


def vec_length_2d(a, b):
    """0x80016c08: through the game's own root, not a true one."""
    return movement.game_isqrt((a >> 3) ** 2 + (b >> 3) ** 2) << 3


def angles(dx, dy, dz):
    """sub_80016c90: (pitch, yaw) of a vector, 0x1000 to the turn."""
    yaw = movement.vec_angle(dx, dz)
    pitch = (-movement.vec_angle(dy, vec_length_2d(dx, dz))) & 0xFFF
    return pitch, yaw


def apply_damage(hp, hp_max, dmg, player=None, attacker=None, kind=0,
                 view_yaw=0, rand=None, state=0):
    """apply_damage's arithmetic. Returns a dict: hp, and when it knocks,
    push (x, y, z), shake (pitch, roll), state (0x10 or 0x12), flash."""
    if state == 0x11 or dmg == 0:
        return {"hp": hp}
    left = max(hp - dmg, 0)
    s2 = min(movement.trunc(dmg << 12, hp_max), SHARE_CAP)
    s1 = s2 >> 2
    push = (0, 0, 0)
    yaw = 0
    if attacker is not None:
        pitch, yaw = angles(player[0] - attacker[0],
                            player[1] - (attacker[1] + RAISE),
                            player[2] - attacker[2])
        s1 = max(s1, PUSH_MIN)
        s1 = min(s1 * 5, PUSH_CAP_HEAVY) if kind & HEAVY else min(s1, PUSH_CAP)
        d = movement.direction_from_angles(pitch, yaw)
        push = [s16((c * s16(s1)) >> 12) for c in d]
        push[1] = max(-PUSH_Y, min(PUSH_Y, push[1]))
        push = tuple(push)
    n = max((FLASH_BASE - (s2 >> 1)) >> 2, FLASH_MIN)
    out = {"hp": left, "flash": (FLASH, n), "push": push}
    if left == 0:                        # player_throw (0x80030a6c): state
        out["thrown"] = True             # 0x11 with the push as the velocity
        out["state"], out["shake"] = 0x11, (0, 0)
        return out
    if attacker is None:
        return out
    s = max(SHAKE_MIN, min(SHAKE_MAX, movement.game_isqrt(s2 << 2)))
    if kind & HEAVY:
        s <<= 1
    if kind & HARD:
        out["shake"] = (0, -s if rand() < 0x4001 else s)
        out["state"] = 0x12
    else:
        i = (((yaw - s16(view_yaw)) + 0x100) >> 9) & 7
        out["shake"] = (SHAKES[i][0] * s, SHAKES[i][1] * s)
        out["state"] = 0x10
    return out


def fall_damage(v):
    """0x8002ef80: a landing at 0x1e0 or faster costs t^3 / 118000, t = v^2 >>
    12 -- the multiply by 0x8e2e0727 and the shift by 16 are that division."""
    t = (v * v) >> 12
    c = t * t * t
    c = (c & 0xFFFFFFFF) - (0x100000000 if c & 0x80000000 else 0)
    hi = (c * (0x8E2E0727 - 0x100000000)) >> 32
    return ((hi + c) >> 16) - (c >> 31)


def facing_test(a, b, tol):
    d = (a - b) & 0xFFF
    return d <= tol or d >= 0x1000 - tol


def spring(target, cur, vel, accel=SPRING_ACCEL, friction=SPRING_FRICTION):
    """0x80016168: the velocity that takes `cur` towards `target`."""
    if facing_test(target, cur, accel >> 1) and -accel <= vel <= accel:
        return target - cur
    if cur != target:
        vel += -accel if ((cur - target) & 0xFFF) < 0x801 else accel
    if vel > 0:
        return vel - friction
    if vel < 0:
        return vel + friction
    return vel


def tilt_step(tilt, vel):
    """0x8003047c on the three axes; returns the new (tilt, vel)."""
    vel = [s16(spring(0, s16(t), v)) for t, v in zip(tilt, vel)]
    tilt = [s16(t + v) for t, v in zip(tilt, vel)]
    return tilt, vel


def settle(shake):
    """How many frames a shake of (pitch, roll) keeps the player in 0x10."""
    tilt, vel = [0, 0, 0], [shake[0], 0, shake[1]]
    n = 0
    while True:
        n += 1
        tilt, vel = tilt_step(tilt, vel)
        if tilt == [0, 0, 0]:
            return n


def player_move(lvl, p, v, actors=None):
    """0x8002f320. Returns (position, velocity, moved)."""
    x, y, z = p
    vx, vy, vz = v
    n = [x + vx, y + vy, z + vz]
    mask, surf, _o = movement.query_all(lvl, *n, actors=actors)
    if mask:
        n[1] = y
        mask, surf, _o = movement.query_all(lvl, *n, actors=actors)
        cut = CUT
        if mask == 0:
            vy = 1
        elif mask & ~SOFT or surf + STEP < y:
            return p, (vx, vy, vz), False
        else:
            n[1] = surf
            cut = CUT_STEP
        length = vec_length_2d(vx, vz)
        if not cut < length:
            return p, (0, vy, 0), False
        vx = movement.trunc(vx * (length - cut), length)
        vz = movement.trunc(vz * (length - cut), length)
    return tuple(n), (vx, s16(vy + GRAVITY), vz), True


def frame(lvl, r, nxt, v):
    """One frame of state 0x10 from the logged `r` towards `nxt`: the walk,
    player_move with v.y = 1, and player_vertical. Returns (position, v).

    The facing and the speeds the walk used are the ones logged at the next
    frame's start -- except on the frame the state ends, whose 0x8003078c
    zeroes both speeds after the walk; that frame ramps them itself."""
    import replay
    fwd, stf = nxt["fwd"], nxt["stf"]
    if nxt["pst"] != 0x10:
        B = replay.BIND
        fwd = movement.accelerate(r["fwd"], r["btn"] & B["forward"],
                                  r["btn"] & B["back"], r["max"])
        stf = movement.accelerate(r["stf"], r["btn"] & B["strafe_pos"],
                                  r["btn"] & B["strafe_neg"], r["max"], 2)
    # player_horizontal takes no step up outside player state 0 (0x8002e5cc)
    p = replay.step_horizontal(lvl, r["p"], nxt["ang"], fwd, stf, r.get("act"),
                               state=r["pst"])
    p, v, _moved = player_move(lvl, p, (v[0], 1, v[2]), r.get("act"))
    p, _st, _vv = movement.walk_step(lvl, p, 0, 0, r["vst"], r["vv"], r["mag"])
    return p, v


_RECS = {}


def onset(r, lv=0):
    """The push at the first frame of a knock-back: the logged velocity when
    the log has it (bp16's pv=), else apply_damage's from the creature in
    r's act= that struck, with the damage a fresh character takes from it;
    None when neither is there."""
    if r.get("pv"):
        return r["pv"]
    if lv not in _RECS:
        _RECS[lv] = strike_records(lv)
    att, rec = _attacker(r, _RECS[lv])
    if att is None:
        return None
    return apply_damage(50, 50, 14, r["p"], att, rec[0x11], r["ang"])["push"]


def episodes(rows):
    """The runs of frames in player state 0x10, with the frame before."""
    out, cur = [], None
    for i, r in enumerate(rows):
        if r["pst"] == 0x10:
            if cur is None:
                cur = [rows[i - 1]] if i else []
            cur.append(r)
        elif cur is not None:
            cur.append(r)
            out.append(cur)
            cur = None
    return out


def _attacker(r, recs):
    """The creature in r's act= that struck, and its record: the one running
    opcode 4 (+0xe) with the player inside its record's reach (rec+0xe << 6
    from its point raised by rec+0xf << 5, actor_blow's in_range)."""
    for a in r.get("act") or ():
        rec = recs.get(a["slot"])
        if rec is None or a["b0e"] != 4:
            continue
        ax, ay, az = a["pos"]
        pt = (ax, ay - (rec[0xF] << 5), az)
        if movement.in_range(r["p"], pt[0], pt[1], pt[2], rec[0xE] << 6,
                             0x6A4, 0) != -1:
            return pt, rec
    return None, None


def strike_records(lv=0):
    """{slot: the bytes of its kind's opcode-4 record}, for the level's
    placed creatures."""
    import ai
    import actors
    kinds = {k["kind"]: k for k in ai.kinds(lv)}
    out = {}
    for slot, a in enumerate(actors.table(lv)):
        if a is None:
            continue
        kd = kinds.get(a["kind"])
        if kd is None:
            continue
        for b in kd["behaviours"]:
            if b and b["op"] == 4:
                out[slot] = bytes(b["raw"])
                break
    return out


def check(out=sys.stdout, verbose=False):
    import replay
    rows, _binds = replay.load(os.path.join(ROOT, "out", "lua_bp16.log"))
    eps = episodes(rows)
    if not eps:
        print("  no knock-back in out/lua_bp16.log: ./emu/run.sh debug "
              "bp16.lua and let something hit you", file=out)
        return True
    lvl = movement.level(0)
    good = True
    want = settle((SHAKE_MAX, 0))
    # a knock-back hit again before it settles -- vertical state 0x40 anew --
    # starts the push and the shake over, so only the single ones say how long
    # one shake lasts
    def hits(e):
        return sum(1 for a, b in zip(e, e[1:]) if b["vst"] == 0x40 and a["vst"] != 0x40
                   and b["pst"] == 0x10)
    single = [e for e in eps if hits(e) == 1]
    lengths = [sum(1 for r in e if r["pst"] == 0x10) for e in single]
    ok_len = sum(1 for n in lengths if n == want)
    print(f"  {len(eps)} knock-backs ({len(eps) - len(single)} hit again before "
          f"they settled); the single ones last {sorted(set(lengths))} frames in "
          f"state 0x10, and the spring settles a shake of {SHAKE_MAX:#x} in "
          f"{want}: {ok_len} of {len(single)}", file=out)
    good &= ok_len == len(single)
    import replay
    try:
        doors_ = replay.doors(0)
    except Exception:
        doors_ = []

    def at_door(r):
        return any(abs(o["x"] - r["p"][0]) < replay.DOOR_REACH
                   and abs(o["z"] - r["p"][2]) < replay.DOOR_REACH for o in doors_)
    # the landing: state 0x40 with the push's Y, into 0x50 in the same frame
    land_ok = land_n = 0
    for e in eps:
        a, b, c = e[1], e[2], e[3]
        if a["vst"] != 0x40 or at_door(a):
            continue
        land_n += 1
        cam = {"crouch": 0, "dip": 0}
        _p, st, vv = movement.walk_step(lvl, a["p"], 0, 0, a["vst"], a["vv"],
                                        a["mag"], cam)
        cam2 = dict(cam)
        _p, st2, vv2 = movement.walk_step(lvl, b["p"], 0, 0, st, vv, b["mag"],
                                          cam2)
        if (st, vv, st2, vv2) == (b["vst"], b["vv"], c["vst"], c["vv"]):
            land_ok += 1
        elif verbose:
            print(f"  landing f={a['f']}: model {(st, vv, st2, vv2)}, game "
                  f"{(b['vst'], b['vv'], c['vst'], c['vv'])}", file=out)
    print(f"  {land_ok} of {land_n} landings out of state 0x40: the state and "
          f"velocity after it and the frame after that", file=out)
    good &= land_ok == land_n
    # the push itself, frame by frame with the walk the controller still runs:
    # predicted from the creature where the log names it, else taken from the
    # first frame's step
    recs = strike_records(0)
    steps_ok = steps = vel_ok = vels = near_door = 0
    for e in eps:
        v = onset(e[1])             # the logged velocity, else the creature's
        for i, (r, nxt) in enumerate(zip(e[1:], e[2:])):
            if r["pst"] != 0x10:
                break
            if i and r["vst"] == 0x40 and e[i]["vst"] != 0x40:
                v = onset(r)          # hit again: player_knock starts it over
            first = v is None
            if first:
                v = (nxt["p"][0] - r["p"][0], 1, nxt["p"][2] - r["p"][2])
            p = frame(lvl, r, nxt, v)
            p, v = p
            if at_door(r):
                near_door += 1       # the door's shove and its restamped
                continue             # cells are not in a recording of the player
            if nxt.get("pv") and nxt["pst"] == 0x10 and not (
                    nxt["vst"] == 0x40 and r["vst"] != 0x40):
                # (a new hit's push comes from the creature's tick, after ours)
                vels += 1                 # bp16's pv=, from 2026-09-28 on
                vel_ok += tuple(v) == nxt["pv"]
                if tuple(v) != nxt["pv"] and verbose:
                    print(f"  f={r['f']}: velocity {tuple(v)}, logged {nxt['pv']}",
                          file=out)
            if first:
                continue
            steps += 1
            if p == nxt["p"]:
                steps_ok += 1
            elif verbose:
                print(f"  f={r['f']}: model {p}, game {nxt['p']}", file=out)
    print(f"  {steps_ok} of {steps} frames of a knock-back land where the game "
          f"put the player -- the walk, player_move and player_vertical, the "
          f"push carried across the whole episode; {near_door} more within "
          f"reach of a swinging door, set apart as the replay sets them",
          file=out)
    good &= steps_ok == steps
    if vels:
        print(f"  {vel_ok} of {vels} frames leave player_velocity what the "
              f"game logged (pv=)", file=out)
        good &= vel_ok == vels
    # the push predicted from the creature, where the log names it: against
    # a fresh character (14 on 50) the Y it gives; where bp16 logged the
    # velocity itself, the direction -- some strength 0x50..0x258 along the
    # angles from the creature must give the logged vector exactly (the log
    # does not hold the HP that decides the strength)
    pred_ok = pred_n = 0
    for e in eps:
        for i, r1 in enumerate(e):
            if not (r1["pst"] == 0x10 and r1["vst"] == 0x40
                    and (i == 0 or e[i - 1]["vst"] != 0x40)):
                continue
            att, rec = _attacker(r1, recs)
            if att is None:
                continue
            pred_n += 1
            if r1.get("pv"):
                pitch, yaw = angles(r1["p"][0] - att[0],
                                    r1["p"][1] - (att[1] + RAISE),
                                    r1["p"][2] - att[2])
                d = movement.direction_from_angles(pitch, yaw)
                good_one = any(
                    (s16((d[0] * k) >> 12),
                     max(-PUSH_Y, min(PUSH_Y, s16((d[1] * k) >> 12))),
                     s16((d[2] * k) >> 12)) == tuple(r1["pv"])
                    for k in range(PUSH_MIN, PUSH_CAP_HEAVY + 1))
            else:
                hit = apply_damage(50, 50, 14, r1["p"], att, rec[0x11], r1["ang"])
                good_one = hit["push"][1] == r1["vv"]
            pred_ok += good_one
            if not good_one and verbose:
                print(f"  f={r1['f']}: the push from the creature does not give "
                      f"the logged {r1.get('pv') or r1['vv']}", file=out)
    print(f"  {pred_ok} of {pred_n} pushes predicted from the creature's "
          f"logged position (the logged velocity's direction, or the Y a fresh "
          f"character takes)", file=out)
    good &= pred_ok == pred_n
    return good


# --- what a hit does, against the game's own ------------------------------

APPLY_DAMAGE = 0x8002A6F4
RAND = 0x800796C0
SOUND_PLAY_2D = 0x8001576C
STATE, VSTATE, VVEL = 0x801B25E5, 0x801B25E8, 0x801B2656
HP, HP_MAX = 0x801B24FC, 0x801B24FA
POS = 0x801B25F0                 # x; y at +4, z at +8
VIEW_YAW = 0x801B260A
VELOCITY, TILT_VEL = 0x801B266C, 0x801B2674
FLASH_COLOUR, FLASH_FRAMES, DEATH_FRAMES = 0x801B2658, 0x801B265A, 0x801B261E
THROW_SOUND = (6, 0x6E)          # player_throw's sound_play_2d
KNOCK_SKIP = (7, 8, 9)           # player_knock and player_knock_hard do nothing in these
# the halfword after each vector player_knock copies two words at a time: the
# stack's leftover in apply_damage's frame, which no routine it calls writes
PADS = (VELOCITY + 6, TILT_VEL + 6)


def aftermath(state, hp, hp_max, pos, point, dmg, effect, view_yaw, rand):
    """apply_damage (0x8002a6f4) and the three it hands the hit to, as the
    fields they leave: player_throw (0x80030a6c) on a killing blow -- unless
    already in state 0x11, state 0x11, its sound, the push into
    player_velocity, the pitch's tilt velocity alone and death_frames 0 --
    then the flash; with no point the flash alone; else player_knock
    (0x80030908) or, for effect 0x80, player_knock_hard (0x800309c8), which
    in states 7, 8 and 9 do nothing at all -- not the flash either -- and
    otherwise state 0x10 or 0x12, the push, the shake as the tilt velocity
    (pitch, 0, roll) and the flash, and player_knock the vertical state 0x40
    with the push's Y as its velocity. The stun's rand is drawn before that
    test. ({address: (size, value)}, [sounds])."""
    h = apply_damage(hp, hp_max, dmg, pos, point, effect, view_yaw, rand, state)
    w, heard = {}, []
    if "flash" not in h:
        return w, heard
    w[HP] = (2, h["hp"])
    push = h["push"]
    flash = {FLASH_COLOUR: (2, FLASH), FLASH_FRAMES: (2, h["flash"][1])}
    if h.get("thrown"):
        if state != 0x11:
            w[STATE] = (1, 0x11)
            heard.append(THROW_SOUND)
            for i in range(3):
                w[VELOCITY + 2 * i] = (2, push[i])
            w[TILT_VEL] = (2, 0)
            w[DEATH_FRAMES] = (2, 0)
        w.update(flash)
        return w, heard
    if point is None:
        w.update(flash)
        return w, heard
    if state in KNOCK_SKIP:
        return w, heard
    w[STATE] = (1, h["state"])
    for i in range(3):
        w[VELOCITY + 2 * i] = (2, push[i])
    sh = h["shake"]
    for i, v in enumerate((sh[0], 0, sh[1])):
        w[TILT_VEL + 2 * i] = (2, v)
    w.update(flash)
    if h["state"] == 0x10:
        w[VSTATE] = (1, 0x40)
        w[VVEL] = (2, push[1])
    return w, heard


def game_check(out=sys.stdout, per=60, seed=0x4B1):
    """aftermath against the game's own apply_damage, run by
    tools/mipsrun.py over every snapshot with the four routines it reaches
    as GAME.EXE has them: the player's state (7, 8, 9 and 0x11 among them),
    HP and most, place and the view's yaw, the damage (0 among them), the
    effect's 0x40 and 0x80 and the attacker's point or none at random, and
    every field the four write strewn first, rand answering a sequence and
    sound_play_2d logged -- all of RAM but the stack and the two halfwords
    PADS name, and the sounds in order."""
    import random
    import memcard
    import mipsrun
    rng = random.Random(seed)
    ok = n = 0
    first = None
    tally = {"thrown": 0, "knocked": 0, "stunned": 0, "left": 0, "flash": 0, "none": 0}
    lo, hi = (mipsrun.STACK - 0x2000) & 0x1FFFFF, mipsrun.STACK & 0x1FFFFF
    skip = {(a + i) & 0x1FFFFF for a in PADS for i in range(2)}
    for path in memcard._snapshots():
        ram0 = open(path, "rb").read()
        for _ in range(per):
            cpu = mipsrun.CPU(ram0)
            state = rng.choice((0, 0, 0, 0x10, 0x12, 7, 8, 9, 0x11, 0x40, rng.randrange(256)))
            hp_max = rng.choice((50, 57, 120, 999, rng.randrange(1, 0x10000)))
            hp = rng.choice((hp_max, rng.randrange(1, hp_max + 1), 1))
            dmg = rng.choice((0, 1, 3, 12, 30, hp, hp - 1, hp + 7, rng.randrange(1, 300)))
            effect = rng.choice((0, 0, 0x40, 0x80, 0xC0, rng.randrange(256)))
            pos = (rng.randrange(80 << 11), -rng.randrange(0x4000), rng.randrange(80 << 11))
            view_yaw = mipsrun.s32(rng.randrange(0x10000) << 16) >> 16
            point = None if rng.random() < 0.25 else (
                pos[0] + rng.randrange(-3000, 3000), pos[1] + rng.randrange(-2000, 2000),
                pos[2] + rng.randrange(-3000, 3000))
            cpu.wr(STATE, 1, state)
            cpu.wr(HP, 2, hp & 0xFFFF)
            cpu.wr(HP_MAX, 2, hp_max & 0xFFFF)
            for i, v in enumerate(pos):
                cpu.wr(POS + 4 * i, 4, v & 0xFFFFFFFF)
            cpu.wr(VIEW_YAW, 2, view_yaw & 0xFFFF)
            # what the four write, strewn first so that a write of what was
            # there is seen
            for a in range(VELOCITY, TILT_VEL + 8, 2):
                cpu.wr(a, 2, rng.randrange(0x10000))
            for a in (FLASH_COLOUR, FLASH_FRAMES, VVEL, DEATH_FRAMES):
                cpu.wr(a, 2, rng.randrange(0x10000))
            cpu.wr(VSTATE, 1, rng.randrange(256))
            at = 0
            if point is not None:
                at = 0x801FF000
                for i, v in enumerate(point):
                    cpu.wr(at + 4 * i, 4, v & 0xFFFFFFFF)
            draws = [rng.randrange(0x8000) for _ in range(4)]
            seq = list(draws)
            cpu.hooks[RAND] = lambda c, seq=seq: seq.pop(0)
            heard = []
            cpu.hooks[SOUND_PLAY_2D] = lambda c, heard=heard: heard.append(
                (c.r[4], c.r[5])) or 0
            before = bytes(cpu.ram)
            cpu.call(APPLY_DAMAGE, at, dmg & 0xFFFFFFFF, effect)
            seq2 = list(draws)
            want_w, want_heard = aftermath(state, hp, hp_max, pos, point, dmg, effect,
                                           view_yaw, lambda: seq2.pop(0))
            want = bytearray(before)
            for a, (size, v) in want_w.items():
                o = a & 0x1FFFFF
                want[o:o + size] = (v & ((1 << (8 * size)) - 1)).to_bytes(size, "little")
            bad = [i for i in range(len(want)) if want[i] != cpu.ram[i]
                   and not lo <= i < hi and i not in skip] if want != cpu.ram else []
            same = not bad and heard == want_heard and len(seq) == len(seq2)
            n += 1
            ok += same
            kind = ("none" if not want_w else "thrown" if STATE in want_w and want_w[STATE][1] == 0x11
                    else "stunned" if STATE in want_w and want_w[STATE][1] == 0x12
                    else "knocked" if STATE in want_w else "left" if point is not None
                    else "flash")
            tally[kind] += 1
            if not same and first is None:
                first = (f"{os.path.basename(path)} state {state:#x} hp {hp}/{hp_max} dmg {dmg} "
                         f"effect {effect:#x} point {point}: bytes "
                         f"{[(hex(0x80000000 + i), cpu.ram[i], want[i]) for i in bad[:6]]}; "
                         f"sounds {heard} {want_heard}; rand {len(seq)} {len(seq2)}")
    print(f"  what a hit does to the player, against the game's own apply_damage, "
          f"player_knock, player_knock_hard and player_throw over every snapshot: {ok} of "
          f"{n} runs -- all of RAM but the stack and the two pads, the sounds and the "
          f"rand draws; {tally['thrown']} thrown, {tally['knocked']} knocked, "
          f"{tally['stunned']} stunned, {tally['left']} left alone in states 7 to 9, "
          f"{tally['flash']} with no point, {tally['none']} that did nothing", file=out)
    if first:
        print(f"  first difference: {first}", file=out)
    return ok == n


# the port's fields (godot/player.gd) for what aftermath writes
PORT_FIELDS = {STATE: ("pstate", None), VELOCITY: ("push", 0), VELOCITY + 2: ("push", 1),
               VELOCITY + 4: ("push", 2), TILT_VEL: ("tilt_vel", 0),
               TILT_VEL + 2: ("tilt_vel", 1), TILT_VEL + 4: ("tilt_vel", 2),
               FLASH_COLOUR: ("flash_colour", None), FLASH_FRAMES: ("flash", None),
               VSTATE: ("vstate", None), VVEL: ("vvel", None),
               DEATH_FRAMES: ("death_frames", None), HP: ("hp", None)}


def hit_cases(n=400, seed=0x4B2):
    """aftermath over hits drawn as game_check draws them, in the port's
    fields: [{state, hp, hp_max, dmg, pos, point, effect, yaw, draws,
    before, after}] -- before and after the port's pstate, push, tilt_vel,
    flash, flash_colour, vstate, vvel, death_frames and hp."""
    import random
    rng = random.Random(seed)
    out = []
    for _ in range(n):
        state = rng.choice((0, 0, 0, 0x10, 0x12, 7, 8, 9, 0x11, 0x40, rng.randrange(256)))
        hp_max = rng.choice((50, 57, 120, 999, rng.randrange(1, 0x10000)))
        hp = rng.choice((hp_max, rng.randrange(1, hp_max + 1), 1))
        dmg = rng.choice((0, 1, 3, 12, 30, hp, hp - 1, hp + 7, rng.randrange(1, 300)))
        effect = rng.choice((0, 0, 0x40, 0x80, 0xC0, rng.randrange(256)))
        pos = (rng.randrange(80 << 11), -rng.randrange(0x4000), rng.randrange(80 << 11))
        yaw = s16(rng.randrange(0x10000))
        point = None if rng.random() < 0.25 else (
            pos[0] + rng.randrange(-3000, 3000), pos[1] + rng.randrange(-2000, 2000),
            pos[2] + rng.randrange(-3000, 3000))
        draws = [rng.randrange(0x8000) for _ in range(4)]
        before = {"pstate": state, "push": [s16(rng.randrange(0x10000)) for _ in range(3)],
                  "tilt_vel": [s16(rng.randrange(0x10000)) for _ in range(3)],
                  "flash": rng.randrange(0x8000), "flash_colour": rng.randrange(0x10000),
                  "vstate": rng.randrange(256), "vvel": s16(rng.randrange(0x10000)),
                  "death_frames": rng.randrange(0x8000), "hp": hp}
        seq = list(draws)
        w, _heard = aftermath(state, hp, hp_max, pos, point, dmg, effect, yaw,
                              lambda: seq.pop(0))
        after = {k: (list(v) if isinstance(v, list) else v) for k, v in before.items()}
        for a, (_size, v) in w.items():
            name, i = PORT_FIELDS[a]
            v = v if name in ("pstate", "vstate", "hp") else s16(v)
            if i is None:
                after[name] = v
            else:
                after[name][i] = v
        out.append({"state": state, "hp": hp, "hp_max": hp_max, "dmg": dmg,
                    "pos": list(pos), "point": list(point) if point else None,
                    "effect": effect, "yaw": yaw, "draws": draws,
                    "before": before, "after": after})
    return out


def export(out_dir, lv=0):
    """knockcheck.json: cases for godot/selftest.gd -- apply_damage and the
    three it calls over a spread of hits (hit_cases, which the game's own
    holds through game_check), the spring's length for every shake, fall
    damage, and player_move from every position of the recorded
    knock-backs."""
    import json
    hits = hit_cases()
    springs = [[sh, settle((sh, 0))] for sh in range(0, 0x60)]
    falls = [[v, fall_damage(v)] for v in range(0x1E0, 0x900, 0x1C)]
    moves = []
    try:
        import replay
        rows, _b = replay.load(os.path.join(ROOT, "out", "lua_bp16.log"))
        lvl = movement.level(lv)
        for e in episodes(rows):
            for r in e:
                for d in range(8):
                    for ln in (0x50, 0xE0, 0x1C2):
                        a = d * 0x200
                        v = ((movement.game_cos(a) * ln) >> 12, 1,
                             (movement.game_sin(a) * ln) >> 12)
                        p, v2, _m = player_move(lvl, r["p"], v)
                        moves.append([*r["p"], v[0], v[2], *p, v2[0], v2[1],
                                      v2[2]])
    except Exception as ex:                                  # noqa: BLE001
        print(f"  knockcheck: no player_move cases ({ex})")
    path = os.path.join(out_dir, "knockcheck.json")
    with open(path, "w") as fh:
        json.dump({"_note": "tools/knock.py's answers, for selftest.gd",
                   "hits": hits, "springs": springs, "falls": falls,
                   "moves": moves}, fh, separators=(",", ":"))
    return path


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) >= 2 and a[0].lstrip("-").isdigit():
        dmg, hp_max = int(a[0]), int(a[1])
        s2 = min(movement.trunc(dmg << 12, hp_max), SHARE_CAP)
        s = max(SHAKE_MIN, min(SHAKE_MAX, movement.game_isqrt(s2 << 2)))
        print(f"  push {min(max(s2 >> 2, PUSH_MIN), PUSH_CAP)}, shake {s}, "
              f"{settle((s, 0))} frames in state 0x10, flash "
              f"{max((FLASH_BASE - (s2 >> 1)) >> 2, FLASH_MIN)}")
    elif "--game" in a:
        sys.exit(0 if game_check() else 1)
    else:
        sys.exit(0 if check(verbose="--check" not in a) else 1)
