class_name KFLibSnd
extends RefCounted
# libsnd's voices as GAME.EXE links them: what SsUtKeyOn writes for the SPU,
# and the tick that hands it over every vertical blank.
#
# The Sony library, which the port's share leaves out of its count; but its
# numbers are the sound -- which voice, its pitch, both volumes, its envelope
# and its sample -- so it is here as it is in the game, on the same bytes:
# tools/libsnd.py is the same in Python, held to the library's own code over
# every snapshot byte for byte, and the self-test holds this to it.
#
#   voice  24 x 52 bytes, 0x8009e9dc: +0 the sample, +2 its age, +4 the pitch,
#          +6 the envelope as last read (0x7fff at a key-on), +0xc the note,
#          +0xe 0x21 (SsUtKeyOn's; a sequence's channel otherwise), +0x10 the
#          program's index, +0x12 the program, +0x14 the tone, +0x16 the vab,
#          +0x18 the priority, +0x1b 0 off, 1 on, 2 noise
#   regs   24 x 16 bytes, 0x8009e844: the voice's registers as they will go
#          to the SPU -- +0 +2 the volumes, +4 the pitch, +6 the sample's
#          address / 8, +8 +0xa the ADSR
#   dirty  0x8009e9c4: which changed -- 1 the volumes, 4 the pitch, 8 the
#          address, 0x10 the ADSR
#   masks  0x8009eec4: sixteen words, the voices silent at each of the last
#          sixteen ticks; mask_at (0x8009eebc) this tick's
#   cur    0x801b569c: the call's own record, 32 bytes
#
# A bank is what vab_open_head (SsVabOpenHeadSticky) leaves in place:
# {"limit", "hdr" (0x20 bytes), "prog" (16 * limit), "tone"}, by vab id.
#
# @exe game

const VOICES := 24
const STRIDE := 52
const MARK := 0x21

var voice := PackedByteArray()
var regs := PackedByteArray()
var dirty := PackedByteArray()
var masks := PackedInt64Array()
var cur := PackedByteArray()
var mask_at := 0
var hold := 0                        # 0x801ba97c: set, no voice is let go
var in_use := VOICES                 # 0x801b2684
var busy := 0                        # 0x80185d68
var mono := 0                        # 0x8014f15c
var adsr2_add := 0                   # 0x800c8904
var progs_max := 0x80                # 0x80185d70
var kon := [0, 0]                    # 0x8009f0f0, 0x8009f0f8
var koff := [0, 0]                   # 0x801e82f8, 0x801e8300
var rev := [0, 0]                    # 0x8009f100, 0x8009f108
var open := PackedByteArray()        # 0x801b56bc: 1 open
var banks: Array = []                # by vab id
var bank := -1                       # the one SsUtKeyOn selected (0x80185d90/7c/98)
# 0x8008363c, 12 x 16 halfwords, with the 192 before it and the 64 after
# that a note far below a tone's centre or a fine tune past an octave of
# steps reads (tools/libsnd.py pitch_table: nine of those bytes borrowed from
# the snapshots, where libsnd's start-up writes them)
var pitch_table := PackedInt32Array()
const PITCH_BEFORE := 192
var spu: Array = []                  # what goes to the SPU: [offset from 0x1f801c00, value]
# The sequences. Two numbers of one record each (SsSetTableSize's, at the
# words 0x801e6cf8 and 0x801e6cfc: 0x800c8768 and 0x800c8814), 0xac bytes:
# +4 the cursor, +8 the track's start, +0xc its loop's, +0x17 + c channel c's
# pan, +0x2c + c its program, +0x4a the ticks a quarter, +0x4c the vab id,
# +0x4e + 2c the channel's volume, +0x6e the calls a tick (-1: +0x70 ticks a
# call), +0x7c and +0x88 the delta time, +0x80 its sum, +0x84 and +0x8c the
# beats a minute. A pointer is the game's own: the music lies at SEQ_AT, where
# level_load reads it, and `seq_data` holds it from there.
const SEQ_REC := 0xAC
const SEQ_AT := 0x801B268C
var to_send := 0                     # 0x800835dc: the bytes of a bank's samples not sent yet
var sending := -1                    # 0x800835e0: that bank's id
var sent := 0                        # the bytes the last send_part sent
var seq_mask := 0                    # 0x801b5694: a bit for each number open
var tick_rate := 60                  # 0x801c12cc, SsSetTickMode's: the vertical blank
var scores: Array = [PackedByteArray(), PackedByteArray()]
var seq_data := PackedByteArray()
var said: Array = []                 # the library's messages (printf), by their gist
# The one call of the sequences' arms not carried out -- the next sequence
# (0x8007175c), which ff 2f starts only when the loops run out and +0x3c
# names one, never in the game -- as [name, args...], each a halfword.
var vm: Array = []


# @orig game:0x8006bf1c sub_8006bf1c  status:partial -- the voice table's defaults, every voice off; not the SPU's own registers it clears, the banks' flags or the sequences
func _init() -> void:
	voice.resize(VOICES * STRIDE)
	regs.resize(VOICES * 16)
	dirty.resize(VOICES)
	masks.resize(16)
	cur.resize(0x20)
	open.resize(16)
	banks.resize(16)
	scores = []
	for i in 2:                      # made here: a cast of a loop's element would resize a copy
		var b := PackedByteArray()
		b.resize(SEQ_REC)
		scores.append(b)
	for v in VOICES:
		_w16(v, 0x2, 0x18)
		_w16(v, 0x0, 0xFF)
		_w16(v, 0xE, -1)
		_w16(v, 0x14, 0xFF)
		voice[v * STRIDE + 0xA] = 0x40


# @port helper -- a voice's halfword
func _u16(v: int, o: int) -> int:
	return voice.decode_u16(v * STRIDE + o)


# @port helper -- a voice's halfword, signed
func _h16(v: int, o: int) -> int:
	return voice.decode_s16(v * STRIDE + o)


# @port helper -- a voice's halfword written
func _w16(v: int, o: int, x: int) -> void:
	voice.encode_u16(v * STRIDE + o, x & 0xFFFF)


# @port helper -- a halfword's sign
static func s16(x: int) -> int:
	x &= 0xFFFF
	return x - 0x10000 if x & 0x8000 else x


# @port helper -- a word's sign
static func s32(x: int) -> int:
	x &= 0xFFFFFFFF
	return x - 0x100000000 if x & 0x80000000 else x


# @port helper -- the MIPS div, toward zero
static func tdiv(a: int, b: int) -> int:
	var q := absi(a) / absi(b)
	return -q if (a < 0) != (b < 0) else q


# @port helper -- the call's record: a byte at 0x801b569c + o
func _c(o: int) -> int:
	return cur[o]


# @orig game:0x80068fdc sub_80068fdc  status:partial -- the header left in place as the library leaves it, at the SPU address the caller gives (vab_open_head's sticky form); not SpuMalloc, the id the caller names or the open count; tools/libsnd.py open_head, which 102 of 102 banks open in the snapshots hold byte for byte
static func open_head(vh: PackedByteArray, base: int) -> Dictionary:
	if vh.size() < 0x20 or (vh.decode_u32(0) >> 8) != 0x564142:
		return {}
	var ver := vh.decode_u32(4)
	var limit := 0x80 if (vh[0] == 0x70 and ver >= 5) else 0x40
	var ps := vh.decode_u16(0x12)
	if limit < ps:
		return {}
	var prog := vh.slice(0x20, 0x20 + 16 * limit)
	var k := 0
	for i in limit:
		prog.encode_u32(16 * i + 8, k)
		if prog[16 * i] != 0:
			k += 1
	var tones_at := 0x20 + 16 * limit
	var tone := vh.slice(tones_at, tones_at + 512 * ps)
	var vs := vh[0x16]
	var sizes_at := tones_at + 512 * ps
	var total := 0
	for j in vs + 1:
		total += vh.decode_u16(sizes_at + 2 * j) << (2 if ver < 5 else 3)
		prog.encode_u16(16 * (j >> 1) + (0xE if j & 1 else 0xC), ((base + total) >> 3) & 0xFFFF)
	return {"limit": limit, "hdr": vh.slice(0, 0x20), "prog": prog, "tone": tone, "total": total}


# A bank's header opened at `base` in the chip's memory: the first vab id not
# taken, or -1 when all sixteen are; its samples still to come (2), so that
# SsUtKeyOn (_select) refuses it until the last is in.
# @orig game:0x80068f7c vab_open_head  status:verified -- tools/banks.py load_runs: the id and the sixteen ids' states after every header of 160 banks loaded by the game's own, some with every id taken; the self-test this to it
func open_bank(vh: PackedByteArray, base: int) -> int:
	for id in 16:
		if open[id] == 0:
			var b := open_head(vh, base)
			if b.is_empty():
				return -1
			banks[id] = b
			open[id] = 2
			progs_max = int(b["limit"])
			return id
	return -1


# SsVabClose: an open bank's id free again; one whose samples are still to
# come, or no bank's, is left.
# @orig game:0x80072808 sub_80072808  status:verified -- the same check: the ids' states after every load that closes one; not the chip's memory given back (SpuFree), which the game's own addresses never take from it
func close_bank(id: int) -> void:
	if (id & 0xFFFF) < 0x10 and open[id] == 1:
		open[id] = 0


# SsVabTransBodyPartly: the next `size` bytes of the bank's samples, or what
# is left of them, into the chip; -2 with more to come, the id when that was
# the last and the bank is whole, -1 for no bank that waits for any.
# @orig game:0x80067500 vab_send_part  status:verified -- the same check: how many bytes each piece sends, and the states after it
func send_part(size: int, vab: int) -> int:
	if (vab & 0xFFFF) >= 0x11 or open[vab] != 2:
		return -1
	if to_send == 0:
		to_send = int(banks[vab]["total"])
		sending = vab
	if sending != vab:
		return -1
	sent = mini(size, to_send)
	to_send -= sent
	if to_send != 0:
		return -2
	sending = -1
	open[vab] = 1
	return vab


# @orig game:0x8006ee9c sub_8006ee9c  status:verified -- through tools/libsnd.py, 1260 of 1260 runs of the library's own SsUtKeyOn
func _select(vab: int, prog: int) -> bool:
	if (vab & 0xFFFF) >= 0x10:
		return false
	var a0 := s16(vab)
	if open[a0] != 1:
		return false
	var a1 := s16(prog)
	if not a1 < progs_max:
		return false
	cur[0x1] = vab & 0xFF
	cur[0x6] = prog & 0xFF
	bank = a0
	cur[0x7] = _p8((a1 << 4) + 8)
	return true


# @port helper -- a byte of the selected bank's program rows, 0 outside them or with none selected
func _p8(at: int) -> int:
	if bank < 0 or banks[bank] == null:
		return 0
	var pr: PackedByteArray = banks[bank]["prog"]
	return pr[at] if at >= 0 and at < pr.size() else 0


# @port helper -- the tone's 32 bytes' offset in the bank's tone rows
func _tone_at() -> int:
	return (cur[0xC] + (cur[0x7] << 4)) << 5


# @port helper -- a byte of the selected tone
func _t8(o: int) -> int:
	var t: PackedByteArray = banks[bank]["tone"]
	var at := _tone_at() + o
	return t[at] if at < t.size() else 0


# @port helper -- a halfword of the selected tone
func _t16(o: int) -> int:
	var t: PackedByteArray = banks[bank]["tone"]
	var at := _tone_at() + o
	return t.decode_u16(at) if at + 1 < t.size() else 0


# @orig game:0x80069dbc sub_80069dbc  status:verified -- through tools/libsnd.py, 1260 of 1260 runs of the library's own SsUtKeyOn, all voices busy and their ties among them
func _alloc() -> int:
	var n := in_use
	var s0 := 0x63
	var t1 := 0x63
	var t2 := 0
	var t3 := 0xFFFF
	var t0 := 0
	var t4 := cur[0xF]
	var a3 := 0
	while a3 < n:
		if voice[a3 * STRIDE + 0x1B] == 0 and _u16(a3, 6) == 0:
			s0 = a3
			break
		var a2 := _h16(a3, 0x18)
		var a0 := t4 & 0xFFFF
		if a2 < a0:
			t4 = a2
			t3 = _u16(a3, 6)
			t0 = _u16(a3, 2)
			t1 = a3
			t2 = 1
		elif a2 == a0:
			a0 = t3 & 0xFFFF
			var a1 := _u16(a3, 6)
			t2 += 1
			if a1 < a0:
				t3 = a1
				t0 = _u16(a3, 2)
				t1 = a3
			elif a1 == a0:
				var age := _h16(a3, 2)
				if s32(t0) < age:
					t0 = age
					t1 = a3
		a3 += 1
	if (s0 & 0xFF) == 0x63:
		s0 = t1
		if (t2 & 0xFF) == 0:
			s0 = in_use
	if not (s0 & 0xFF) < in_use:
		return s0 & 0xFF
	for v in in_use:
		_w16(v, 2, _u16(v, 2) + 1)
	var k := s0 & 0xFF
	_w16(k, 2, 0)
	_w16(k, 0x18, cur[0xF])
	if voice[k * STRIDE + 0x1B] == 2:
		_noise_off()
	return k


# The noise turned off on every voice, 0x8006ed70(0, 0xffffff): the SPU's
# noise-on registers, which the port does not keep, written 0.
# @orig game:0x8006ed70 sub_8006ed70  status:verified -- through tools/libsnd.py, with every write to the SPU
func _noise_off() -> void:
	spu.append([0x194, 0])
	spu.append([0x196, 0])


# @orig game:0x8006a6d8 sub_8006a6d8  status:verified -- through tools/libsnd.py, 1260 of 1260 runs of the library's own SsUtKeyOn
func _setup() -> void:
	var v := s16(cur.decode_u16(0x1A))
	cur.encode_u16(0x1C, (v << 3) & 0xFFFF)
	cur.encode_u16(0x1E, cur[0xC] + (cur[0x7] << 4))
	_w16(v, 6, 0x7FFF)
	for i in 16:
		masks[i] = masks[i] & ~(1 << (v & 31)) & 0xFFFFFFFF
	var vag := cur.decode_u16(0x18)
	var k := tdiv(s16(vag) - 1, 2)
	var pr: PackedByteArray = banks[bank]["prog"]
	var at := (k << 4) + (0xC if vag & 1 else 0xE)
	regs.encode_u16(16 * v + 6, pr.decode_u16(at) if at >= 0 and at + 1 < pr.size() else 0)
	dirty[v] |= 8
	regs.encode_u16(16 * v + 8, _t16(0x10))
	regs.encode_u16(16 * v + 0xA, (_t16(0x12) + adsr2_add) & 0xFFFF)
	dirty[v] |= 0x30


# @orig game:0x8006b0a8 sub_8006b0a8  status:verified -- through tools/libsnd.py, 1260 of 1260 runs of the library's own SsUtKeyOn, the fine tune past an octave of steps among them
func note_pitch(note: int, fine: int) -> int:
	var f := (fine & 0xFFFF) + _t8(5)
	var o := f >> 3
	var carry := 0
	if not o < 0x10:
		carry = 1
		o -= 0x10
	var n := s16(carry + (note + 0x3C - _t8(4)))
	var q := tdiv(n, 12)
	var r := n - q * 12
	var idx := (r << 4) + s16(o) + PITCH_BEFORE
	var p := pitch_table[idx] if idx >= 0 and idx < pitch_table.size() else 0
	var sh := s16(q - 5)
	if sh > 0:
		p = (p << sh) & 0xFFFFFFFF
	elif sh < 0:
		p = (p & 0xFFFF) >> (-sh)
	return p & 0xFFFF


# @port helper -- one of sub_8006a060's three pans: below 0x40 the right scaled, else the left
static func _pan(pan: int, a1: int, a2: int, a3: int, first: bool) -> Array:
	if pan < 0x40:
		a2 = ((a2 * pan) & 0xFFFFFFFF) / 0x3F
		if first:
			a1 = a3
	else:
		a1 = (((a3 if first else a1) * (0x7F - pan)) & 0xFFFFFFFF) / 0x3F
	return [a1, a2]


# The volumes and the pitch into the voice, its state on, the key-on,
# key-off and reverb masks; for a sequence's voice (the mark not 0x21) its
# two volumes, +0x74 and +0x76 of the sequence's record, first.
# @orig game:0x8006a060 sub_8006a060  status:verified -- whole: through tools/libsnd.py, 1260 of 1260 runs of the library's own SsUtKeyOn and 1260 of 1260 of its _SsVmKeyOn and _SsVmKeyOff, a sequence's two volumes among them
func _volume(pitch: int) -> void:
	var mv: int = banks[bank]["hdr"][0x18]
	var v0 := s32(cur[4] * ((mv << 14) - mv))
	var a3 := tdiv(v0, 0x3F01) & 0xFFFFFFFF
	var x := (a3 * cur[0xA]) & 0xFFFFFFFF
	x = (x * cur[0xD]) & 0xFFFFFFFF
	var a2 := x / 0x3F01
	a3 = a2
	var mark := cur.decode_u16(0x16)
	if s16(mark) != MARK and (mark & 0xFF) < scores.size():
		var r: PackedByteArray = scores[mark & 0xFF]
		a3 = ((a2 * r.decode_u16(0x74)) & 0xFFFFFFFF) / 0x7F
		a2 = ((a2 * r.decode_u16(0x76)) & 0xFFFFFFFF) / 0x7F
	var p := _pan(cur[0xE], 0, a2, a3, true)
	p = _pan(cur[0xB], p[0], p[1], 0, false)
	p = _pan(cur[0x5], p[0], p[1], 0, false)
	var a1: int = p[0]
	a2 = p[1]
	if mono == 1:
		if a1 < a2:
			a1 = a2
		else:
			a2 = a1
	var v := s16(cur.decode_u16(0x1A))
	regs.encode_u16(16 * v + 4, pitch)
	regs.encode_u16(16 * v + 0, (((a1 * a1) & 0xFFFFFFFF) / 0x3FFF) & 0xFFFF)
	regs.encode_u16(16 * v + 2, (((a2 * a2) & 0xFFFFFFFF) / 0x3FFF) & 0xFFFF)
	dirty[v] |= 7
	_w16(v, 4, pitch)
	voice[v * STRIDE + 0x1B] = 1
	var lo := (1 << v) if v < 0x10 else 0
	var hi := 0 if v < 0x10 else (1 << (v - 0x10))
	if cur[0x14] & 4:
		rev[0] = (rev[0] | lo) & 0xFFFF
		rev[1] = (rev[1] | hi) & 0xFFFF
	else:
		rev[0] = rev[0] & ~lo & 0xFFFF
		rev[1] = rev[1] & ~hi & 0xFFFF
	kon[0] = (kon[0] | lo) & 0xFFFF
	kon[1] = (kon[1] | hi) & 0xFFFF
	koff[0] = koff[0] & ~kon[0] & 0xFFFF
	koff[1] = koff[1] & ~kon[1] & 0xFFFF


# The voice, or -1.
# @orig game:0x8006dce8 SsUtKeyOn  status:partial -- every arm but a sample of 0xff, the noise (sub_8006a910, not read; no bank on the disc has one); tools/libsnd.py, which 1260 of 1260 runs of the library's own hold byte for byte; the self-test this to it
func key_on(vab: int, prog: int, tone: int, note: int, fine: int, left: int, right: int) -> int:
	if busy == 1:
		return -1
	busy = 1
	if not _select(s16(vab), s16(prog)):
		busy = 0
		return -1
	cur.encode_u16(0x16, MARK)
	cur[0x2] = note & 0xFF
	cur[0x3] = fine & 0xFF
	cur[0xC] = tone & 0xFF
	var lv := s16(left)
	var rv := s16(right)
	if lv == rv:
		cur[0x5] = 0x40
		cur[0x4] = left & 0xFF
	elif rv < lv:
		cur[0x4] = left & 0xFF
		cur[0x5] = tdiv(s32(rv << 6), lv) & 0xFF
	else:
		cur[0x4] = right & 0xFF
		cur[0x5] = (0x7F - tdiv(s32(lv << 6), rv)) & 0xFF
	var po := s16(prog) << 4
	cur[0xA] = _p8(po + 1)
	cur[0xB] = _p8(po + 4)
	cur[0x0] = _p8(po + 0)
	cur[0xF] = _t8(0)
	var vag := _t16(0x16)
	cur.encode_u16(0x18, vag)
	cur[0xD] = _t8(2)
	cur[0xE] = _t8(3)
	cur[0x10] = _t8(4)
	cur[0x11] = _t8(5)
	cur[0x14] = _t8(1)
	cur[0x12] = _t8(6)
	cur[0x13] = _t8(7)
	if s16(vag) == 0:
		busy = 0
		return -1
	var v := _alloc()
	if v == in_use:
		busy = 0
		return -1
	cur.encode_u16(0x1A, v)
	_w16(v, 0xE, MARK)
	_w16(v, 0x16, vab)
	_w16(v, 0x12, prog)
	_w16(v, 0x10, cur[0x7])
	_w16(v, 0, cur.decode_u16(0x18))
	_w16(v, 0xC, note)
	voice[v * STRIDE + 0x1B] = 1
	_w16(v, 2, 0)
	_w16(v, 0x14, cur[0xC])
	_setup()
	if s16(cur.decode_u16(0x18)) == 0xFF:
		busy = 0
		return -1                   # the noise, sub_8006a910: not read
	_volume(note_pitch(s16(note), s16(fine)))
	busy = 0
	return v


# The program's tones (+0 of the call's record) whose range, +6 to +7, holds
# the note: each one's sample (+0x16, a byte) and its index, in order.
# @orig game:0x8006a628 sub_8006a628  status:verified -- whole: tools/libsnd.py seq_tones, through 1260 of 1260 runs of the library's own _SsVmKeyOn and _SsVmKeyOff; the self-test this to it
func seq_tones() -> Array:
	var vags := []
	var idxs := []
	var t: PackedByteArray = banks[bank]["tone"]
	for i in cur[0]:
		var at := ((cur[0x7] << 4) + i) << 5
		var lo := t[at + 6] if at + 6 < t.size() else 0
		var hi := t[at + 7] if at + 7 < t.size() else 0
		if cur[0x2] < lo or hi < cur[0x2]:
			continue
		vags.append(t[at + 0x16] if at + 0x16 < t.size() else 0)
		idxs.append(i)
	return [vags, idxs]


# A sequence voice's pitch: the note + 0x3c - the tone's centre in octaves
# and semitones, the semitone's row of the table at the tone's shift / 8 (15
# at most), shifted by the octave less 5 -- no fine tune, no carry.
# @orig game:0x8006afec sub_8006afec  status:verified -- whole: tools/libsnd.py seq_pitch, through 1260 of 1260 runs of the library's own _SsVmKeyOn; the self-test this to it
func seq_pitch() -> int:
	var v := cur[0x2] + 0x3C - cur[0x10]
	var q := tdiv(v, 12)
	var r := v - q * 12
	var o := cur[0x11] >> 3
	if o >= 0x10:
		o = 0xF
	var idx := r * 16 + o + PITCH_BEFORE
	var p := pitch_table[idx] if idx >= 0 and idx < pitch_table.size() else 0
	var e := q - 5
	if e > 0:
		p = (p << (e & 31)) & 0xFFFFFFFF
	elif e < 0:
		p = (p & 0xFFFF) >> ((-e) & 31)
	return p & 0xFFFF


# The voice at the call's +0x1a off -- its state, pitch and sample 0 -- into
# the key-off masks, and the new key-off masks out of the key-on ones.
# @orig game:0x8006a54c sub_8006a54c  status:verified -- whole: tools/libsnd.py voice_off, through 1260 of 1260 runs of the library's own _SsVmKeyOff; the self-test this to it
func voice_off() -> void:
	var v := cur.decode_u16(0x1A)
	var lo := (1 << v) & 0xFFFF if v < 0x10 else 0
	var hi := 0 if v < 0x10 else (1 << (v - 0x10)) & 0xFFFF
	voice[v * STRIDE + 0x1B] = 0
	_w16(v, 4, 0)
	_w16(v, 0, 0)
	koff[0] = (lo | koff[0]) & 0xFFFF
	koff[1] = (hi | koff[1]) & 0xFFFF
	kon[0] = kon[0] & ~koff[0] & 0xFFFF
	kon[1] = kon[1] & ~koff[1] & 0xFFFF


# A noise voice off -- its state and pitch 0 -- and the chip's noise
# registers 0. No bank on the disc has a noise sample.
# @orig game:0x8006afa0 sub_8006afa0  status:transcribed -- whole; no bank on the disc has a noise sample, so no run reaches it
func noise_voice_off(v: int) -> void:
	voice[(v & 0xFF) * STRIDE + 0x1B] = 0
	_w16(v & 0xFF, 4, 0)
	spu.append([0x194, 0])
	spu.append([0x196, 0])


# _SsVmKeyOff (0x8006d034): every voice in use whose note, program, sequence
# mark (+0xe) and vab id are these let go; how many.
# @orig game:0x8006d034 _SsVmKeyOff  status:verified -- whole: tools/libsnd.py vm_key_off, 1260 of 1260 runs of the library's own with _SsVmKeyOn over every snapshot; the self-test this to it
func vm_key_off(ss: int, vab: int, prog: int, note: int) -> int:
	var n := 0
	var v := 0
	while v < in_use:
		if _h16(v, 0xC) == (note & 0xFFFF) and _h16(v, 0x12) == s16(prog) \
				and _h16(v, 0xE) == s16(ss) and _h16(v, 0x16) == s16(vab):
			if _h16(v, 0) == 0xFF:
				noise_voice_off(v)
			else:
				cur.encode_u16(0x1A, v)
				voice_off()
			n += 1
		v += 1
	return n


# _SsVmKeyOn (0x8006cad4), a sequence's note: the bank and program, -1 when
# they will not; the call's record -- the mark, the note, the volume
# (velocity times the channel's volume over 127), the pan, the program's
# volume, pan and tones -- -1 for a program index past the header's count;
# no velocity keys the note off. Else each tone whose range holds the note
# gets a voice: its entry (the velocity at +8, the pan at +0xa), its set-up,
# the pitch and the volumes; the voices' bits, -1 once one has none. A noise
# sample, which no bank on the disc has, is not sounded here.
# @orig game:0x8006cad4 _SsVmKeyOn  status:verified -- every arm but the noise (no bank on the disc has a noise sample): tools/libsnd.py vm_key_on, 1260 of 1260 runs of the library's own over every snapshot, layered tones and no voice free among them; the self-test this to it
func vm_key_on(ss: int, vab: int, prog: int, note: int, vel: int, pan: int) -> int:
	ss &= 0xFFFFFFFF
	var seq := ss & 0xFF
	if seq >= scores.size():
		return -1
	var rec: PackedByteArray = scores[seq]
	if not _select(s16(vab), s16(prog)):
		return -1
	cur.encode_u16(0x16, ss & 0xFFFF)
	cur[0x2] = note & 0xFF
	cur[0x3] = 0
	var ch := rec[0x12]
	var vol := tdiv(s32((vel & 0xFFFF) * rec.decode_s16(0x4E + 2 * ch)), 0x7F)
	var po := s16(prog) << 4
	cur[0x5] = pan & 0xFF
	cur[0x4] = vol & 0xFF
	cur[0xA] = _p8(po + 1)
	cur[0xB] = _p8(po + 4)
	cur[0x0] = _p8(po + 0)
	var hdr: PackedByteArray = banks[bank]["hdr"]
	if not cur[0x7] < hdr.decode_u16(0x12):
		return -1
	if vel & 0xFFFF == 0:
		return vm_key_off(s16(ss & 0xFFFF), s16(vab), s16(prog), note & 0xFFFF)
	var tv: Array = seq_tones()
	var keyed := 0
	for k in (tv[0] as Array).size():
		cur.encode_u16(0x18, int(tv[0][k]))
		cur[0xC] = int(tv[1][k])
		cur[0xF] = _t8(0)
		cur[0xD] = _t8(2)
		cur[0xE] = _t8(3)
		cur[0x10] = _t8(4)
		cur[0x11] = _t8(5)
		cur[0x14] = _t8(1)
		cur[0x12] = _t8(6)
		cur[0x13] = _t8(7)
		var v := _alloc() & 0xFF
		cur.encode_u16(0x1A, v)
		if not v < in_use:
			keyed = -1
			continue
		voice[v * STRIDE + 0x1B] = 1
		_w16(v, 2, 0)
		_w16(v, 0xE, ss & 0xFFFF)
		_w16(v, 0x16, cur[0x1])
		_w16(v, 0x10, cur[0x7])
		_w16(v, 0x12, prog)
		if s16(ss & 0xFFFF) != MARK:
			_w16(v, 8, vel)
		voice[v * STRIDE + 0xA] = pan & 0xFF
		_w16(v, 0x14, cur[0xC])
		_w16(v, 0xC, note)
		_w16(v, 0x18, cur[0xF])
		_w16(v, 0, cur.decode_u16(0x18))
		_setup()
		if s16(cur.decode_u16(0x18)) != 0xFF:
			_volume(seq_pitch())
		keyed = (keyed | (1 << s16(cur.decode_u16(0x1A)))) & 0xFFFFFFFF
	return s32(keyed)


# 0x8006d554: every voice in use with the sequence's mark (+0xe) let go.
# @orig game:0x8006d554 sub_8006d554  status:verified -- whole: tools/libsnd.py vm_seq_off, through vm2_check, 1260 of 1260 runs of the library's own with 0x8006d770 and 0x8006d2bc over every snapshot; the self-test this to it
func vm_seq_off(ss: int) -> void:
	var v := 0
	while v < in_use:
		if _h16(v, 0xE) == s16(ss):
			cur.encode_u16(0x1A, v)
			voice_off()
		v += 1


# 0x8006d2bc: the sequence's two volumes (+0x74, +0x76), each held to 0x7f;
# with mode 1 every voice in use with its mark gets 129 times the volumes as
# given into its registers; the mark, back.
# @orig game:0x8006d2bc sub_8006d2bc  status:verified -- whole: tools/libsnd.py vm_seq_vol, through vm2_check's 1260 of 1260; the self-test this to it
func vm_seq_vol(ss: int, left: int, right: int, mode: int) -> int:
	ss &= 0xFFFFFFFF
	cur.encode_u16(0x16, ss & 0xFFFF)
	var seq := ss & 0xFF
	if seq < scores.size():
		var r: PackedByteArray = scores[seq]
		r.encode_u16(0x74, left & 0xFFFF)
		r.encode_u16(0x76, right & 0xFFFF)
		if r.decode_u16(0x74) >= 0x80:
			r.encode_u16(0x74, 0x7F)
		if r.decode_u16(0x76) >= 0x80:
			r.encode_u16(0x76, 0x7F)
	var l129 := ((left & 0xFFFF) * 129) & 0xFFFF
	var r129 := ((right & 0xFFFF) * 129) & 0xFFFF
	if s16(mode) == 1:
		var v := 0
		while v < in_use:
			if _u16(v, 0xE) == (s16(ss) & 0xFFFF):
				regs.encode_u16(16 * v + 0, l129)
				regs.encode_u16(16 * v + 2, r129)
				dirty[v] |= 3
			v += 1
	return s16(cur.decode_u16(0x16))


# 0x8006d770, a channel's volume or pan (controllers 7 and 10): the bank and
# program selected (its answer not looked at), the mark; then every voice in
# use of this mark, program and vab -- the channel's volume (+0x4e) made 1 if
# it was 0 and is not the new one -- its velocity times the new volume over
# 127, the bank's master volume, the program's volume (by the program's
# number) and the tone's (that number's row, the voice's +0x14), the
# sequence's two volumes; then the tone's pan (the voice's +0x14 alone: the
# row of program 0), the program's (the voice's program index, +0x10) and
# the channel's `pan`, mono, and the squares over 0x3fff into the
# registers; how many.
# @orig game:0x8006d770 sub_8006d770  status:verified -- whole: tools/libsnd.py vm_set_vol, through vm2_check's 1260 of 1260 (433 reaching voices, 94 a channel's volume of 0 made 1); the self-test this to it
func vm_set_vol(ss: int, vab: int, prog: int, vol: int, pan: int) -> int:
	ss &= 0xFFFFFFFF
	var seq := ss & 0xFF
	if seq >= scores.size():
		return 0
	var rec: PackedByteArray = scores[seq]
	_select(s16(vab), s16(prog))
	cur.encode_u16(0x16, ss & 0xFFFF)
	var n := 0
	var p := s16(prog)
	var v := 0
	var hdr: PackedByteArray = banks[bank]["hdr"] if bank >= 0 and banks[bank] != null else PackedByteArray()
	var mv: int = hdr[0x18] if hdr.size() > 0x18 else 0
	var t: PackedByteArray = banks[bank]["tone"] if bank >= 0 and banks[bank] != null else PackedByteArray()
	while v < in_use:
		if _h16(v, 0xE) != s16(ss) or _h16(v, 0x12) != p or _h16(v, 0x16) != s16(vab):
			v += 1
			continue
		var ch := rec[0x12]
		var cv := rec.decode_s16(0x4E + 2 * ch)
		if cv != (vol & 0xFFFF) and cv == 0:
			rec.encode_u16(0x4E + 2 * ch, 1)
		var a0 := tdiv(s32(_h16(v, 8) * (vol & 0xFFFF)), 0x7F)
		var a3 := tdiv(s32(a0 * ((mv << 14) - mv)), 0x3F01)
		var pv := _p8((p << 4) + 1)
		var at := ((p << 4) + _h16(v, 0x14)) << 5
		var tv := t[at + 2] if at >= 0 and at + 2 < t.size() else 0
		var x := (((a3 * pv) & 0xFFFFFFFF) * tv) & 0xFFFFFFFF
		x = x / 0x3F01
		a3 = ((x * rec.decode_u16(0x74)) & 0xFFFFFFFF) / 0x7F
		var t1 := ((x * rec.decode_u16(0x76)) & 0xFFFFFFFF) / 0x7F
		var pat := (_h16(v, 0x14) << 5) + 3
		var tp := t[pat] if pat >= 0 and pat < t.size() else 0
		var a1 := 0
		if tp < 0x40:
			t1 = ((t1 * tp) & 0xFFFFFFFF) / 0x3F
			a1 = a3
		else:
			a1 = ((a3 * (0x7F - tp)) & 0xFFFFFFFF) / 0x3F
		var pp := _p8((_h16(v, 0x10) << 4) + 4)
		if pp < 0x40:
			t1 = ((t1 * pp) & 0xFFFFFFFF) / 0x3F
		else:
			a1 = ((a1 * (0x7F - pp)) & 0xFFFFFFFF) / 0x3F
		var cp := pan & 0xFF
		if cp < 0x40:
			t1 = ((t1 * cp) & 0xFFFFFFFF) / 0x3F
		else:
			a1 = ((a1 * (0x7F - cp)) & 0xFFFFFFFF) / 0x3F
		if mono == 1:
			if a1 < t1:
				a1 = t1
			else:
				t1 = a1
		regs.encode_u16(16 * v + 0, (((a1 * a1) & 0xFFFFFFFF) / 0x3FFF) & 0xFFFF)
		regs.encode_u16(16 * v + 2, (((t1 * t1) & 0xFFFFFFFF) / 0x3FFF) & 0xFFFF)
		dirty[v] |= 3
		n += 1
		v += 1
	return n


# Every vertical blank: `envx` the 24 voices' envelopes as the SPU has them.
# What goes to the SPU is appended to `spu`, as [offset from 0x1f801c00, value].
# @orig game:0x8006c720 sub_8006c720  status:partial -- not a voice's vibrato or portamento (+0x1c, +0x28: 0x8006b5b0, 0x8006bb54), which only a sequence sets and no snapshot has; tools/libsnd.py, which 1260 of 1260 runs of the library's own hold, every write to the SPU in order
func voice_tick(envx: Array) -> void:
	var k := (mask_at + 1) & 0xF
	mask_at = k
	masks[k] = 0
	for v in in_use:
		_w16(v, 6, int(envx[v]))
		if int(envx[v]) == 0:
			masks[k] = masks[k] | (1 << v)
	if hold == 0:
		var quiet := 0xFFFFFFFF
		for i in 15:
			quiet &= masks[i]
		for v in in_use:
			if quiet & (1 << v):
				if voice[v * STRIDE + 0x1B] == 2:
					_noise_off()
				voice[v * STRIDE + 0x1B] = 0
	kon[0] = kon[0] & ~koff[0] & 0xFFFF
	kon[1] = kon[1] & ~koff[1] & 0xFFFF
	for v in VOICES:
		var d := dirty[v]
		if d & 1:
			spu.append([16 * v + 0, regs.decode_u16(16 * v + 0)])
			spu.append([16 * v + 2, regs.decode_u16(16 * v + 2)])
		if d & 4:
			spu.append([16 * v + 4, regs.decode_u16(16 * v + 4)])
		if d & 8:
			spu.append([16 * v + 6, regs.decode_u16(16 * v + 6)])
		if d & 0x10:
			spu.append([16 * v + 8, regs.decode_u16(16 * v + 8)])
			spu.append([16 * v + 0xA, regs.decode_u16(16 * v + 0xA)])
		dirty[v] = 0
	var w := [[0x18C, koff[0]], [0x18E, koff[1]], [0x188, kon[0]], [0x18A, kon[1]],
		[0x198, rev[0]], [0x19A, rev[1]]]
	koff = [0, 0]
	kon = [0, 0]
	for x in w:
		spu.append(x)


# @port helper -- a byte of the sequence's data, by the game's address
func _sb(at: int) -> int:
	var i := at - SEQ_AT
	return seq_data[i] if i >= 0 and i < seq_data.size() else 0


# _SsReadDeltaValue (0x800711a0): the variable-length number at the record's
# cursor (+4), read past; 0 for a first byte of 0, else ten times it, which
# is added to +0x80 as well.
# @orig game:0x800711a0 _SsReadDeltaValue  status:verified -- whole, for sub-sequence 0, the game's only: tools/libsnd.py read_delta, through SsSeqOpen's 840 of 840 runs of the library's own; the self-test this to it
func read_delta(seq: int) -> int:
	var r: PackedByteArray = scores[seq]
	var p := r.decode_u32(4)
	var b := _sb(p)
	p += 1
	r.encode_u32(4, p)
	if b == 0:
		return 0
	var v := b
	if b & 0x80:
		v = b & 0x7F
		while true:
			var c := _sb(p)
			p += 1
			r.encode_u32(4, p)
			v = ((v << 7) + (c & 0x7F)) & 0xFFFFFFFF
			if not c & 0x80:
				break
	var d := (v * 10) & 0xFFFFFFFF
	r.encode_u32(0x80, (r.decode_u32(0x80) + d) & 0xFFFFFFFF)
	return d


# _SsInitSoundSeq (0x8006f14c): the record set for the SEQ at `at` -- the
# vab id, the state 0, +0xa8 0x7f, each channel's program its number, its
# pan 0x40 and its volume 0x7f, +0x6e 1; "pQES" (or an 'S' first) and
# version 1, else -1 -- a first byte neither is 0; the ticks a quarter, the
# beats a minute (60 000 000 over the microseconds a quarter, up by one past
# a half), the first delta time, the track's start, and at the tick rate T
# for a quarter of R ticks at B a minute: R * B * 10 under T * 60 gives the
# calls a tick, T * 600 / (R * B), in +0x6e and +0x70; else +0x6e -1 and
# +0x70 the ticks a call, (R * B * 10) / (T * 60), up by one past T * 30
# over; +0x72 +0x70.
# @orig game:0x8006f14c _SsInitSoundSeq  status:verified -- whole: tools/libsnd.py seq_init, through SsSeqOpen's 840 of 840 runs of the library's own over every snapshot, both records byte for byte; the self-test this to it
func seq_init(seq: int, vab: int, at: int) -> int:
	var r: PackedByteArray = scores[seq]
	for o in [0x13, 0x14, 0x29, 0x15, 0x16, 0x2A, 0x12, 0x2B, 0x27, 0x28, 0x10, 0x11]:
		r[o] = 0
	for o in [0x7C, 0x80, 0x84, 0x88]:
		r.encode_u32(o, 0)
	r.encode_u16(0x4C, vab & 0xFFFF)
	r.encode_u16(0x4A, 0)
	r.encode_u16(0x72, 0)
	r.encode_u16(0x48, 0)
	r.encode_u16(0xA8, 0x7F)
	r.encode_u16(0xAA, 0)
	for c in 16:
		r[0x2C + c] = c
		r[0x17 + c] = 0x40
		r.encode_u16(0x4E + 2 * c, 0x7F)
	r.encode_u16(0x6E, 1)
	r.encode_u32(4, at)
	if not _sb(at) in [0x53, 0x70]:
		said.append("old")
		return 0
	r.encode_u32(4, at + 8)
	if _sb(at + 7) != 1:
		said.append("not SEQ")
		return -1
	r.encode_u32(4, at + 0xA)
	r.encode_u16(0x4A, (_sb(at + 8) << 8) | _sb(at + 9))
	var tempo := (_sb(at + 0xA) << 16) | (_sb(at + 0xB) << 8) | _sb(at + 0xC)
	var q := 60000000 / tempo
	var rem := 60000000 % tempo
	var bpm := q + 1 if (tempo >> 1) < rem else q
	r.encode_u32(0x84, bpm)
	r.encode_u32(0x8C, bpm)
	r.encode_u32(4, at + 0xF)
	var d := read_delta(seq)
	r.encode_u32(0x7C, d)
	r.encode_u32(0x88, d)
	var cur_at := r.decode_u32(4)
	r.encode_u32(0xC, cur_at)
	r.encode_u32(8, cur_at)
	var per := (s16(r.decode_u16(0x4A)) * bpm) & 0xFFFFFFFF
	var t60 := (tick_rate * 60) & 0xFFFFFFFF
	if (per * 10) & 0xFFFFFFFF < t60:
		var calls := ((tick_rate * 600) & 0xFFFFFFFF) / per
		r.encode_u16(0x6E, calls & 0xFFFF)
		r.encode_u16(0x70, calls & 0xFFFF)
	else:
		var big := (per * 10) & 0xFFFFFFFF
		var n := big / t60
		r.encode_u16(0x6E, 0xFFFF)
		r.encode_u16(0x70, (n + 1 if ((tick_rate * 30) & 0xFFFFFFFF) < big % t60 else n) & 0xFFFF)
	r.encode_u16(0x72, r.decode_u16(0x70))
	return 0


# SsSeqOpen (0x8006f488): the lowest number clear in the open mask, its bit
# set and its record set for the data at `at` (seq_init); -1 when every bit
# is set, or the data is not a SEQ -- whose bit stays set. The game has two
# records and opens the music alone; a third number has none here.
# @orig game:0x8006f488 SsSeqOpen  status:verified -- whole for the numbers with a record: tools/libsnd.py seq_open, 840 of 840 runs of the library's own over every snapshot; the self-test this to it
func seq_open(at: int, vab: int) -> int:
	if seq_mask == 0xFFFFFFFF:
		said.append("full")
		return -1
	var seq := 0
	while seq_mask & (1 << seq):
		seq += 1
	seq_mask |= 1 << seq
	if seq >= scores.size():
		return -1
	return -1 if seq_init(seq, s16(vab), at) == -1 else seq


# @port helper -- a voice-manager call, its arguments as halfwords
func _vm(args: Array) -> void:
	var a := [args[0]]
	for i in range(1, args.size()):
		a.append(int(args[i]) & 0xFFFF)
	vm.append(a)


# SsSepPlay (0x8007197c): +0x90's 0x200 and 4 off, the loops (+0x46); mode 1
# -- play -- its bit 1 on, +0x48 0, +0x2b 1 and the sequence's volume
# (+0x74, +0x76 to the voice manager); mode 0 -- pause -- its bit 2.
# @orig game:0x8007197c sub_8007197c  status:verified -- whole: tools/libsnd.py sep_play, through the 23 sequences played against the library's own (play_check); the self-test this to it
func sep_play(seq: int, sep: int, mode: int, loops: int) -> void:
	var r: PackedByteArray = scores[seq]
	r.encode_u32(0x90, r.decode_u32(0x90) & ~0x200 & ~4 & 0xFFFFFFFF)
	r.encode_u16(0x46, loops & 0xFFFF)
	mode &= 0xFF
	if mode == 1:
		r.encode_u32(0x90, r.decode_u32(0x90) | 1)
		r.encode_u16(0x48, 0)
		r[0x2B] = 1
		vm_seq_vol((sep << 8) | seq, r.decode_u16(0x74), r.decode_u16(0x76), 0)
	elif mode == 0:
		r.encode_u32(0x90, r.decode_u32(0x90) | 2)


# SsSeqPlay (0x80071a7c): SsSepPlay of sub-sequence 0.
# @orig game:0x80071a7c sub_80071a7c  status:verified -- whole: tools/libsnd.py seq_play, 23 of 23 sequences played against the library's own; the self-test this to it
func seq_play(seq: int, mode: int, loops: int) -> void:
	sep_play(s16(seq), 0, mode & 0xFF, s16(loops))


# A note (0x8006f8f4): nothing for a channel muted in +0xaa or a sequence
# whose left volume (+0x74) is 0; a velocity keys it on through the voice
# manager -- the vab id, the channel's program and pan -- and is kept at
# +0xa8; none keys it off.
# @orig game:0x8006f8f4 sub_8006f8f4  status:verified -- whole: tools/libsnd.py note_arm, every call to the voice manager in order over the 23 sequences played (37 360) against the library's own; the self-test this to it
func note_arm(seq: int, sep: int, note: int, vel: int) -> void:
	var r: PackedByteArray = scores[seq]
	var ch := r[0x12]
	var pan := r[0x17 + ch]
	if (r.decode_s16(0xAA) >> ch) & 1 or r.decode_u16(0x74) == 0:
		return
	if vel != 0:
		vm_key_on((sep << 8) | seq, r.decode_s16(0x4C), r[0x2C + ch], note & 0xFF, vel & 0xFF, pan)
		r.encode_u16(0xA8, vel)
	else:
		vm_key_off((sep << 8) | seq, r.decode_s16(0x4C), r[0x2C + ch], note & 0xFF)


# A program change (0x8006f9d8): the channel's program, the next delta time.
# @orig game:0x8006f9d8 sub_8006f9d8  status:verified -- whole: tools/libsnd.py program_arm, through the 23 sequences played against the library's own; the self-test this to it
func program_arm(seq: int, prog: int) -> void:
	var r: PackedByteArray = scores[seq]
	r[0x2C + r[0x12]] = prog
	r.encode_u32(0x88, read_delta(seq))


# A controller (0x8006fa50): the value after it; 0 the vab id, 7 the
# channel's volume and 10 its pan, each through the voice manager first,
# with the volume and pan the voices are to have; past 0x79 and what the
# table sends nowhere, nothing; then the next delta time. The table's other
# arms -- 6, 11, 64, 65, 91, 98 to 101, 121 -- no sequence on the disc
# reaches, and are not here.
# @orig game:0x8006fa50 sub_8006fa50  status:partial -- the controllers the disc's 23 sequences use, 7 and 10, with 0 and those the table passes over; not 6, 11, 64, 65, 91, 98 to 101 and 121 (0x80070530 and the rest), which none reaches; tools/libsnd.py control_arm through the 23 played against the library's own
func control_arm(seq: int, sep: int, c: int) -> void:
	var r: PackedByteArray = scores[seq]
	var q := r.decode_u32(4)
	r.encode_u32(4, q + 1)
	var val := _sb(q)
	var ch := r[0x12]
	if c == 0:
		r.encode_u16(0x4C, val)
	elif c == 7:
		vm_set_vol((sep << 8) | seq, r.decode_s16(0x4C), r[0x2C + ch], val, r[0x17 + ch])
		r.encode_u16(0x4E + 2 * ch, val)
	elif c == 10:
		vm_set_vol((sep << 8) | seq, r.decode_s16(0x4C), r[0x2C + ch],
			r.decode_s16(0x4E + 2 * ch), val)
		r[0x17 + ch] = val
	r.encode_u32(0x88, read_delta(seq))


# @port helper -- +0x6e and +0x70 for a tempo, as _SsInitSoundSeq and the tempo event work them out
func _speed(r: PackedByteArray, bpm: int) -> void:
	var per := (r.decode_s16(0x4A) * bpm) & 0xFFFFFFFF
	var t60 := (tick_rate * 60) & 0xFFFFFFFF
	if (per * 10) & 0xFFFFFFFF < t60:
		var calls := ((tick_rate * 600) & 0xFFFFFFFF) / per
		r.encode_u16(0x6E, calls & 0xFFFF)
		r.encode_u16(0x70, calls & 0xFFFF)
	else:
		var big := (per * 10) & 0xFFFFFFFF
		var n := big / t60
		r.encode_u16(0x6E, 0xFFFF)
		r.encode_u16(0x70, (n + 1 if ((tick_rate * 30) & 0xFFFFFFFF) < big % t60 else n) & 0xFFFF)


# A meta event (0x80070e38). ff 2f -- one more time round (+0x48); for loops
# 0 (the game's) or not yet done, back to the track's start, the sums and the
# delta 0, so the next event is at once; done, the sequence stopped (+0x90's
# 1, 8 and 2 off, 0x200 and 4 on), its voices off, the next sequence (+0x3c)
# when there is one, +0x88 the ticks a call. ff 51 -- the tempo: the beats a
# minute (+0x8c, not rounded), the speed again, the next delta. Anything
# else, nothing.
# @orig game:0x80070e38 sub_80070e38  status:verified -- whole: tools/libsnd.py meta_arm, every sequence past its end and round again against the library's own (play_check); the tempo arm by reading, which no sequence on the disc has; the self-test this to it
func meta_arm(seq: int, sep: int, k: int) -> void:
	var r: PackedByteArray = scores[seq]
	if k == 0x2F:
		var n := (r.decode_u16(0x48) + 1) & 0xFFFF
		r.encode_u16(0x48, n)
		var loops := r.decode_s16(0x46)
		if loops == 0 or s16(n) < loops:
			r.encode_u32(4, r.decode_u32(8))
			r.encode_u32(0x80, 0)
			r[0x27] = 0
			r.encode_u32(0x88, 0)
			if loops != 0:
				r.encode_u32(0xC, r.decode_u32(8))
			return
		var f := r.decode_u32(0x90) & 0xFFFFFFFE & 0xFFFFFFF7 & 0xFFFFFFFD
		r.encode_u32(0x90, f | 0x200 | 4)
		r[0x2B] = 0
		r.encode_u32(0xC, r.decode_u32(8))
		if r[0x3C] != 0xFF:
			_vm(["chain", r[0x3C], r[0]])
			r[0x2B] = 0
			vm_seq_off((sep << 8) | seq)
		vm_seq_off((sep << 8) | seq)
		r.encode_u32(0x88, r.decode_s16(0x70) & 0xFFFFFFFF)
	elif k == 0x51:
		var q := r.decode_u32(4)
		var tempo := (_sb(q) << 16) | (_sb(q + 1) << 8) | _sb(q + 2)
		r.encode_u32(4, q + 3)
		var bpm := 60000000 / tempo
		r.encode_u32(0x8C, bpm)
		_speed(r, bpm)
		r.encode_u32(0x88, read_delta(seq))


# _SsGetSeqData (0x8006f65c): one event. A status byte sets the channel
# (+0x12) and the kind (+0x11, 0xff for 0xf0's); a data byte goes on in the
# kind before. A note reads its velocity and the next delta time (+0x88)
# before its arm; the others' arms read the delta themselves; a kind no arm
# takes -- 0x80, 0xa0, 0xd0 -- is passed over. Pitch bend (0x80070d8c) no
# sequence on the disc has.
# @orig game:0x8006f65c sub_8006f65c  status:partial -- every kind but pitch bend, 0xe0, which no sequence on the disc has; tools/libsnd.py get_seq_data through the 23 played against the library's own; the self-test this to it
func get_seq_data(seq: int, sep: int) -> void:
	var r: PackedByteArray = scores[seq]
	var p := r.decode_u32(4)
	r.encode_u32(4, p + 1)
	var b := _sb(p)
	var note := 0
	var vel := 0
	if b & 0x80:
		var kind := b & 0xF0
		r[0x12] = b & 0xF
		var q := r.decode_u32(4)
		if kind == 0x90:
			r[0x11] = 0x90
			r.encode_u32(4, q + 2)
			note = _sb(q)
			vel = _sb(q + 1)
		elif kind == 0xB0:
			r[0x11] = 0xB0
			r.encode_u32(4, q + 1)
			control_arm(seq, sep, _sb(q))
			return
		elif kind == 0xC0:
			r[0x11] = 0xC0
			r.encode_u32(4, q + 1)
			program_arm(seq, _sb(q))
			return
		elif kind == 0xF0:
			r[0x11] = 0xFF
			r.encode_u32(4, q + 1)
			meta_arm(seq, sep, _sb(q))
			return
		else:
			return
	else:
		var kind := r[0x11]
		if kind == 0x90:
			r.encode_u32(4, p + 2)
			note = b
			vel = _sb(p + 1)
		elif kind == 0xB0:
			control_arm(seq, sep, b)
			return
		elif kind == 0xC0:
			program_arm(seq, b)
			return
		elif kind == 0xFF:
			meta_arm(seq, sep, b)
			return
		else:
			return
	r.encode_u32(0x88, read_delta(seq))
	note_arm(seq, sep, note, vel)


# _SsSndPlay (0x8006f54c), a tick of a sequence playing: while what is left
# of the delta (+0x88) is more than the ticks a call (+0x70), a call less to
# wait (+0x6e above 0), or at 0 the count again and a tick off the delta, or
# (+0x6e -1) the ticks a call off it; else the events, each with its delta,
# until a call's worth is spent, the rest left.
# @orig game:0x8006f54c sub_8006f54c  status:verified -- whole: tools/libsnd.py snd_play, the 23 sequences each past its end and round again (94 605 ticks) against the library's own, the record byte for byte after every tick; the self-test this to it
func snd_play(seq: int, sep: int) -> void:
	var r: PackedByteArray = scores[seq]
	var per := r.decode_s16(0x70)
	var rem := s32(r.decode_u32(0x88))
	if rem - per > 0:
		var calls := r.decode_s16(0x6E)
		if calls > 0:
			r.encode_u16(0x6E, (calls - 1) & 0xFFFF)
		elif calls == 0:
			r.encode_u16(0x6E, per & 0xFFFF)
			r.encode_u32(0x88, (rem - 1) & 0xFFFFFFFF)
		else:
			r.encode_u32(0x88, (rem - per) & 0xFFFFFFFF)
		return
	if per < rem:
		return
	var total := rem
	while true:
		get_seq_data(seq, sep)
		var d := s32(r.decode_u32(0x88))
		if d == 0:
			continue
		total += d
		if total < r.decode_s16(0x70):
			continue
		r.encode_u32(0x88, (total - r.decode_s16(0x70)) & 0xFFFFFFFF)
		return


# SsSepStop (0x80071e2c): +0x90's 1, 2 and 8 off and 4 on, the sequence's
# voices let go, and the record back at the start -- the state 0, the first
# delta, the tempo, the ticks a call, the cursor at the track's start, each
# channel's program its number, pan 0x40 and volume 0x7f, +0x78 and +0x7a
# 0x7f.
# @orig game:0x80071e2c sub_80071e2c  status:verified -- whole: tools/libsnd.py sep_stop, through tick_seq_check, 23 of 23 sequences played, stopped and closed under the library's own whole tick; the self-test this to it
func sep_stop(seq: int, sep: int) -> void:
	var r: PackedByteArray = scores[seq]
	r.encode_u32(0x90, (r.decode_u32(0x90) & 0xFFFFFFFE & 0xFFFFFFFD & 0xFFFFFFF7) | 4)
	vm_seq_off((sep << 8) | seq)
	for o in [0x2B, 0x27, 0x13, 0x14, 0x29, 0x15, 0x16, 0x2A, 0x12, 0x28, 0x10, 0x11]:
		r[o] = 0
	r.encode_u32(0x80, 0)
	r.encode_u16(0x48, 0)
	r.encode_u32(0x88, r.decode_u32(0x7C))
	r.encode_u32(0x8C, r.decode_u32(0x84))
	r.encode_u16(0x70, r.decode_u16(0x72))
	r.encode_u32(4, r.decode_u32(8))
	r.encode_u32(0xC, r.decode_u32(8))
	for c in 16:
		r[0x2C + c] = c
		r[0x17 + c] = 0x40
		r.encode_u16(0x4E + 2 * c, 0x7F)
	r.encode_u16(0x78, 0x7F)
	r.encode_u16(0x7A, 0x7F)


# SsSeqStop (0x80071f9c): SsSepStop of sub-sequence 0.
# @orig game:0x80071f9c sub_80071f9c  status:verified -- whole: tools/libsnd.py seq_stop, tick_seq_check's 23 of 23; the self-test this to it
func seq_stop(seq: int) -> void:
	sep_stop(s16(seq), 0)


# SsSeqClose (0x80072ce8 -> 0x80072b70): the sequence's voices at volume 0
# and let go, its bit out of the open mask, its record's +0x90, +0, +0x3e,
# +0x40, +0x42, +0x44, +0x94, +0x98, +0x9c, +0xa0, +0xa4 0, +0x3c 0xff, the
# two volumes 0x7f.
# @orig game:0x80072b70 sub_80072b70  status:verified -- whole: tools/libsnd.py seq_close, tick_seq_check's 23 of 23; the self-test this to it
# @orig game:0x80072ce8 sub_80072ce8  status:verified -- the wrapper, with it
func seq_close(seq: int) -> void:
	seq = s16(seq)
	vm_seq_vol(seq, 0, 0, 1)
	vm_seq_off(seq)
	seq_mask &= ~(1 << seq) & 0xFFFFFFFF
	if seq < 0 or seq >= scores.size():
		return
	var r: PackedByteArray = scores[seq]
	r.encode_u32(0x90, 0)
	r[0x3C] = 0xFF
	r[0] = 0
	for o in [0x3E, 0x40, 0x42, 0x44]:
		r.encode_u16(o, 0)
	for o in [0x94, 0x98, 0xA4, 0xA0, 0x9C]:
		r.encode_u32(o, 0)
	r.encode_u16(0x74, 0x7F)
	r.encode_u16(0x76, 0x7F)


# SsSeqSetVol (0x800677e8 -> SsSepSetVol, 0x800677a4): the sequence's two
# volumes, mode 0 -- its voices left as they sound.
# @orig game:0x800677e8 sub_800677e8  status:verified -- whole: tools/libsnd.py seq_set_vol, tick_seq_check's 23 of 23; the self-test this to it
# @orig game:0x800677a4 sub_800677a4  status:verified -- with it
func seq_set_vol(seq: int, left: int, right: int) -> void:
	vm_seq_vol(s16(seq), s16(left), s16(right), 0)


# 0x8006d43c: the mark into the call's record, the sequence's two volumes
# (+0x74, +0x76) back.
# @orig game:0x8006d43c sub_8006d43c  status:verified -- whole: tools/libsnd.py vm_get_seq_vol, through tick_seq_check's pauses; the self-test this to it
func vm_get_seq_vol(ss: int) -> Array:
	ss &= 0xFFFFFFFF
	cur.encode_u16(0x16, ss & 0xFFFF)
	var seq := ss & 0xFF
	if seq >= scores.size():
		return [0, 0]
	var r: PackedByteArray = scores[seq]
	return [r.decode_u16(0x74), r.decode_u16(0x76)]


# SsSepPause (0x8007304c): the two volumes kept at +0x78 and +0x7a, +0x90's
# 1 and 8 off and 2 on -- the tick lets its voices go.
# @orig game:0x8007304c sub_8007304c  status:verified -- whole: tools/libsnd.py sep_pause, tick_seq_check's 23 of 23, a pause and a replay in each; the self-test this to it
func sep_pause(seq: int, sep: int) -> void:
	var r: PackedByteArray = scores[seq]
	var v: Array = vm_get_seq_vol((sep << 8) | seq)
	r.encode_u16(0x78, int(v[0]))
	r.encode_u16(0x7A, int(v[1]))
	r.encode_u32(0x90, (r.decode_u32(0x90) & 0xFFFFFFFE & 0xFFFFFFF7) | 2)


# SsSetMVol (0x800699d8): the chip's main volume, each side's halfword by 129
# -- 0x7f is 0x3fff, the whole -- its 15 bits into 0x1f801d80 and 0x1f801d82
# at once, not with the tick. The writes, as `spu` holds the tick's.
# @orig game:0x800699d8 sub_800699d8  status:verified -- tools/routines.py main_volume_cases, 300 of 300 calls of the library's own with libspu's SpuSetCommonAttr under it: the two registers' halfwords; the self-test this to it
static func main_volume(left: int, right: int) -> Array:
	return [[0x180, (129 * s16(left)) & 0x7FFF], [0x182, (129 * s16(right)) & 0x7FFF]]


# cue_sound (0x8007311c), SsSeqPause: SsSepPause of sub-sequence 0.
# @orig game:0x8007311c cue_sound  status:verified -- whole: tools/libsnd.py seq_pause, with SsSepPause's; the self-test this to it
func seq_pause(seq: int) -> void:
	seq = s16(seq)
	if seq >= 0 and seq < scores.size():
		sep_pause(seq, 0)


# SsSepReplay (0x80067a28): unless +0x90 has 0x204 or 0x100, its 2 off and 8
# and 1 on -- the tick goes on from where it stood.
# @orig game:0x80067a28 sub_80067a28  status:verified -- whole: tools/libsnd.py sep_replay, tick_seq_check's 23 of 23; the self-test this to it
func sep_replay(seq: int, sep: int) -> void:
	var r: PackedByteArray = scores[seq]
	var f := r.decode_u32(0x90)
	if f & 0x204 or f & 0x100:
		return
	r.encode_u32(0x90, (f & 0xFFFFFFFD) | 8 | 1)


# 0x80067acc, SsSeqReplay: SsSepReplay of sub-sequence 0.
# @orig game:0x80067acc sub_80067acc  status:verified -- whole: tools/libsnd.py seq_replay, with SsSepReplay's; the self-test this to it
func seq_replay(seq: int) -> void:
	seq = s16(seq)
	if seq >= 0 and seq < scores.size():
		sep_replay(seq, 0)


# The whole of libsnd's tick, on our disc every vertical blank: nothing while
# a call is inside; the voices; then for every number open, by its +0x90 --
# bit 1 a tick of it (0x80072b44 -> snd_play); 2, paused (0x80072228): its
# voices let go, +0x2b 0, the bit off; 8, played again (0x800727a0): +0x2b
# 1, the bit off; 4, SsSepStop and +0x90 0.
# @orig game:0x80071ff0 snd_tick  status:partial -- the busy test, the voices (0x8006c720), the sequences playing (1), paused (2), played again (8) and stopped (4); not the fades (0x10 to 0x80), which the game's music does not ask; tools/libsnd.py snd_tick, tick_seq_check's 23 of 23 under the library's own whole tick
# @orig game:0x80072228 sub_80072228  status:verified -- the pause's arm, with snd_tick
# @orig game:0x800727a0 sub_800727a0  status:verified -- the replay's arm, with snd_tick
func tick(envx: Array) -> void:
	if busy == 1:
		return
	busy = 1
	voice_tick(envx)
	for seq in scores.size():
		if not seq_mask & (1 << seq):
			continue
		var r: PackedByteArray = scores[seq]
		if r.decode_u32(0x90) & 1:
			snd_play(seq, 0)
		if r.decode_u32(0x90) & 2:
			vm_seq_off(seq)
			r[0x2B] = 0
			r.encode_u32(0x90, r.decode_u32(0x90) & 0xFFFFFFFD)
		if r.decode_u32(0x90) & 8:
			r[0x2B] = 1
			r.encode_u32(0x90, r.decode_u32(0x90) & 0xFFFFFFF7)
		if r.decode_u32(0x90) & 4:
			sep_stop(seq, 0)
			r.encode_u32(0x90, 0)
	busy = 0
