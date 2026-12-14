class_name KFPedestals
# A pedestal and the key that stands on it, over the game's own bytes:
# object_use_state, which every pedestal's arm calls -- Silviera's (opcode
# 0x18), Orladin's (0x8a), Ichrius' (level 7's entry 9) -- and opcode 0x11's
# arm, which no level places.
#
# A pedestal's record: +8 its state (0 empty, 1 the key coming down, 0x63 at
# rest), +0x38 the key's type it waits for (0xff: none), +0x39 its key's
# slot less 380 -- the sixteen slots at the table's end that object_give
# fills -- +0x3a the bits it gives a gate, +0x3b the gate's slot, +0x40 the
# frames the key has come.
#
# Written as it is there, over the game's addresses: `m` is KFLevelIn's
# {"mem", "calls"} -- the object table KFObjTable's when m says "objtable".
# loot.gd's own use_state is the same routine on its rows.
#
# @exe game

const OP := 0x11
const KEYS := 380                      # 0x80197f4c: a pedestal's key is in slot 380 + its +0x39
const START := [0, -100, 300]          # 0x8009c308: where 0x11's key is set down, turned by the pedestal
const END := [0, 0, 64]                # 0x8009c310: where it comes to rest
const FRAMES := 20                     # the frames it takes
const BUSY := 0x8018FAD4               # level_change_busy: no sound while it is set
const KEY_OP := 0x70                   # what a key coming down is run by
const AT_REST := 0x63


# object_use_state over the bytes: pedestal `k`, its key `key` (slots), the
# two vectors (the pedestal's angles turn them), `glow` (the fifth argument:
# not 0, the key's +1 is 0 and its +0xa climbs by 0xcc to 0xfff) and the
# frames. At state 0 with a +0x38 other than 0xff: +0x40 is frames - 1 if
# the key's +0x38 is not 0, else 0; state 1; init_object_record on the key,
# its opcode 0x70, its +0 the pedestal's, the type 0x85's +0xe -0xdc, the
# type 0x88's +0x24 0x400 and +0xe 0x64; +1; its +0x40 the pedestal's slot,
# its +0x26 the pedestal's yaw. (It sets the key's place
# from `from` too, which the stretch below writes over the same call.) At
# state 1 -- or just come to it -- +0x40 one on, the key at the pedestal plus
# fixed_madd from `from` to `to`, (+0x40 << 12) / frames of the way; when
# +0x40 reaches the frames, object_sound(the key, 0x12) unless a level is
# changing, the key's +0x38 0xff, state 0x63, and the answer true.
# @orig game:0x80046914 object_use_state  status:verified -- the game's own under opcode 0x11's arm, every state and both key types that change it (tools/against.py); the fifth argument not 0, which none of its three callers gives, transcribed only
static func use_state(m: Dictionary, c: KFCollision, k: int, key: int, from: Array, to: Array,
		glow: int, frames: int) -> bool:
	var p := KFLevelIn.O(k)
	var q := KFLevelIn.O(key)
	var state := KFLevelIn.rd(m, p + 8, 2)
	if state == 0:
		if KFLevelIn.rd(m, p + 0x38) == 0xFF:
			return false
		KFLevelIn.wr(m, p + 0x40, (frames - 1) & 0xFF if KFLevelIn.rd(m, q + 0x38) != 0 else 0)
		KFLevelIn.wr(m, p + 8, 1, 2)
		KFLevelIn.init_record(m, key)
		KFLevelIn.wr(m, q + 4, KEY_OP)
		KFLevelIn.wr(m, q, KFLevelIn.rd(m, p))
		match KFLevelIn.rd(m, q + 6, 2):
			0x85:
				KFLevelIn.wr(m, q + 0xE, -0xDC & 0xFFFF, 2)
			0x88:
				KFLevelIn.wr(m, q + 0x24, 0x400, 2)
				KFLevelIn.wr(m, q + 0xE, 0x64, 2)
		KFLevelIn.wr(m, q + 1, 0 if glow != 0 else 0x80)
		KFLevelIn.wr(m, q + 0x40, k, 2)
		KFLevelIn.wr(m, q + 0x26, KFLevelIn.rd(m, p + 0x26, 2), 2)
	elif state != 1:
		return false
	if glow != 0:
		var g := (KFLevelIn.rd(m, q + 0xA, 2) + 0xCC) & 0xFFFF
		KFLevelIn.wr(m, q + 0xA, g if g < 0x1000 else 0xFFF, 2)
	var ax := KFLevelIn.rd(m, p + 0x24, 2)
	var ay := KFLevelIn.rd(m, p + 0x26, 2)
	var az := KFLevelIn.rd(m, p + 0x28, 2)
	var a: Array = KFWeapon.vec_rotate(c, ax, ay, az, from)
	var b: Array = KFWeapon.vec_rotate(c, ax, ay, az, to)
	var n := (KFLevelIn.rd(m, p + 0x40) + 1) & 0xFF
	KFLevelIn.wr(m, p + 0x40, n)
	var t := (n << 12) / frames
	for i in 3:
		var at := KFTicks.s32(KFLevelIn.rd(m, p + 0x14 + 4 * i, 4))
		KFLevelIn.wr(m, q + 0x14 + 4 * i, (_lerp(int(a[i]), int(b[i]), t) + at) & 0xFFFFFFFF, 4)
	if n < frames:
		return false
	if glow != 0:
		KFLevelIn.wr(m, q + 0xA, 0xFFF, 2)
	if KFLevelIn.rd(m, BUSY, 2) == 0:
		m["calls"].append(["object_sound", q, 0x12])
	KFLevelIn.wr(m, q + 0x38, 0xFF)
	KFLevelIn.wr(m, p + 8, AT_REST, 2)
	return true


# Opcode 0x11, a pedestal that gives its gate bits: not empty (+8) and its
# key's slot holding nothing (type 0xff, the key taken), it waits again --
# +0x38 0xff, state 0 -- and the gate (+0x3b) loses the bits (+0x3a); then
# object_use_state with START and END, 0 and twenty frames, and on the frame
# the key comes to rest the gate takes the bits. Silviera's 0x18 is the same
# with its own vectors and a second mask to take away (+0x3d).
# @orig game:0x8004ae34 object_interpreter+0x3e24  status:verified -- opcode 0x11's arm, the game's own over records changed to it, the calls in order and every byte written (tools/against.py)
static func arm(m: Dictionary, c: KFCollision, k: int) -> void:
	var p := KFLevelIn.O(k)
	var key := KEYS + KFLevelIn.rd(m, p + 0x39)
	if KFLevelIn.rd(m, p + 8, 2) != 0 and KFLevelIn.rd(m, KFLevelIn.O(key, 6), 2) == 0xFF:
		KFLevelIn.wr(m, p + 0x38, 0xFF)
		KFLevelIn.wr(m, p + 8, 0, 2)
		var g := KFLevelIn.O(KFLevelIn.rd(m, p + 0x3B), 0x38)
		KFLevelIn.wr(m, g, KFLevelIn.rd(m, g) & ~KFLevelIn.rd(m, p + 0x3A) & 0xFF)
	if use_state(m, c, k, key, START, END, 0, FRAMES):
		var g := KFLevelIn.O(KFLevelIn.rd(m, p + 0x3B), 0x38)
		KFLevelIn.wr(m, g, KFLevelIn.rd(m, g) | KFLevelIn.rd(m, p + 0x3A))


# @port helper -- fixed_madd (0x80017158) as the 32-bit multiply leaves it
static func _lerp(a: int, b: int, t: int) -> int:
	return a + (KFTicks.s32(((b - a) * t) & 0xFFFFFFFF) >> 12)
