class_name KFSpu
extends Node
# The sound chip: what the game's sound is once libsnd has written its
# registers. The game has no code for this -- it is the PlayStation's SPU --
# so everything here is the port's own, and what it does is the hardware's as
# documented (psx-spx, "SPU ADSR Envelope", "SPU Voice Flags"), not read off
# the game: the one part of the sound that is not.
#
# 24 voices. A voice's registers, as libsnd's tick sends them (KFLibSnd.spu,
# offsets from 0x1f801c00): +0 +2 the volumes (0x4000 the whole), +4 the
# pitch (0x1000 the sample's own 44100 a second), +6 the sample's address / 8,
# +8 +0xa the ADSR; 0x188/0x18a key on, 0x18c/0x18e key off, 0x198/0x19a
# the reverb's voices, 0x194/0x196 the noise's; 0x180/0x182 the main volume,
# left and right, 15 bits and signed (0x4000 the whole); 0x184/0x186, 0x1a2,
# bit 7 of 0x1aa and 0x1c0 to 0x1fe the reverb's (KFReverb).
#
# A key-on starts the voice's envelope from 0 in its attack; it rises, decays
# to the sustain level, holds or moves as the sustain says, and a key-off
# releases it. The sample plays from its address; at the block flagged as its
# end it loops back if the end repeats and otherwise the voice falls silent at
# once. The envelope is what the SPU reads back as ENVX, which libsnd's tick
# reads every vertical blank (KFLibSnd.voice_tick) and sound_play asks after
# (SpuGetAllKeysStatus) -- so a voice's life here is counted in samples, as
# the chip counts it, and only its sound is handed to Godot.
#
# What differs from the chip, and is said here so it is not taken for the
# game: the sample is decoded once (tools/vab.py voice_decode), so a loop's
# first samples come round with the first pass's filter state; Godot
# resamples linearly where the SPU interpolates over four, and the samples come
# filtered for the difference (tools/vab.py as_played); the envelope
# reaches Godot's players at each vertical blank, as the mean of what it does
# until the next (_coming), not each sample; the
# noise is not here; the pitch's modulation is not; the main volume is laid on
# the voices before the reverb hears them, not on what comes back; and a
# movie's sound, which on the console passes the main volume with the voices,
# is Godot's own player's.

const RATE := 44100
const VBLANK := 735                  # samples a vertical blank, 44100 / 60
const VOICES := 24
enum { OFF, ATTACK, DECAY, SUSTAIN, RELEASE }

var regs := PackedInt32Array()       # 24 x 8 halfwords
var phase := PackedInt32Array()
var level := PackedInt32Array()      # ENVX
var wait := PackedInt32Array()       # samples to the envelope's next step
var pend := PackedInt32Array()       # and the step it takes then
var under := 0                       # what _envelope's last run lay over: the level times its samples, added up
var pos := PackedFloat64Array()      # where in its sample, in samples
var sample: Array = []               # the sample each voice plays, or {}
var samples := {}                    # address / 8 -> {"stream", "length", "loop"}
var players: Array = []              # [left, right] AudioStreamPlayers a voice
var reverb := 0                      # the voices the reverb hears, a bit each
var room: KFReverb = null
var plain: Array = []                # the buses, left and right: a voice's own,
var wet: Array = []                  # and one the reverb hears it on too
var main := PackedInt32Array([0x3FFF, 0x3FFF])   # the main volume's two registers


# @port engine -- the voices, and two players each on a bus that keeps only its own ear: all before the tree has it, so the sound can be asked for at once
func _init() -> void:
	regs.resize(VOICES * 8)
	phase.resize(VOICES)
	level.resize(VOICES)
	wait.resize(VOICES)
	pend.resize(VOICES)
	pos.resize(VOICES)
	sample.resize(VOICES)
	plain = [_bus("KF left", -1.0), _bus("KF right", 1.0)]
	for v in VOICES:
		sample[v] = {}
		var pair := []
		for b in plain:
			var p := AudioStreamPlayer.new()
			p.bus = b
			add_child(p)
			pair.append(p)
		players.append(pair)


# The room buses, one pair for each chip there is: the opening's and the
# game's are two here.
# @port engine -- in the tree, the reverb made and its two buses with it
func _ready() -> void:
	wet = [_bus("KF left room %d" % get_instance_id(), -1.0), _bus("KF right room %d" % get_instance_id(), 1.0)]
	room = KFReverb.new() if room == null else room
	add_child(room)
	room.listen(wet)
	_route(reverb)


# @port engine -- the chip gone, its two buses with it
func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE:
		return
	if room != null and is_instance_valid(room) and not room.is_inside_tree() and room.get_parent() == null:
		room.free()
	for b in wet:
		var i := AudioServer.get_bus_index(b)
		if i >= 0:
			AudioServer.remove_bus(i)


# @port engine -- the voices of `which` put on the bus their EON bit says
func _route(which: int) -> void:
	if wet.is_empty():
		return
	for v in VOICES:
		if which & (1 << v):
			for i in 2:
				(players[v][i] as AudioStreamPlayer).bus = wet[i] if reverb & (1 << v) else plain[i]


# @port engine -- a bus panned all the way to one side, once
static func _bus(name: String, pan: float) -> String:
	if AudioServer.get_bus_index(name) >= 0:
		return name
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, name)
	var e := AudioEffectPanner.new()
	e.pan = pan
	AudioServer.add_bus_effect(i, e)
	return name


# A sample at an address, as a bank put it into the chip's memory.
# @port engine -- the samples by address, as open_head lays the addresses out
func place(addr8: int, pcm: PackedByteArray, loop: int) -> void:
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = pcm
	var n := pcm.size() / 2
	if loop >= 0 and loop < n:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = loop
		s.loop_end = n
	samples[addr8] = {"stream": s, "length": n, "loop": loop}


# libsnd's writes, as its tick sends them.
# @port engine -- the chip's registers written: a key-on starts a voice, a key-off releases it
func write(off: int, value: int) -> void:
	value &= 0xFFFF
	if off < VOICES * 16:
		regs[off >> 1] = value
		var v := off >> 4
		if (off & 0xF) == 4 and phase[v] != OFF:
			_pitch(v)
		elif (off & 0xF) < 4 and phase[v] != OFF:
			_gain(v)
		return
	match off:
		0x180, 0x182:
			main[(off - 0x180) >> 1] = value
			for v in VOICES:
				_gain(v)
		0x188, 0x18A:
			var base := 0 if off == 0x188 else 16
			for b in 16:
				if value & (1 << b) and base + b < VOICES:
					_key_on(base + b)
		0x18C, 0x18E:
			var base := 0 if off == 0x18C else 16
			for b in 16:
				if value & (1 << b) and base + b < VOICES and phase[base + b] != OFF:
					phase[base + b] = RELEASE
					_begin(base + b)
					_gain(base + b)
		0x198:
			var was := reverb
			reverb = (reverb & 0xFF0000) | value
			_route(was ^ reverb)
		0x19A:
			var was := reverb
			reverb = (reverb & 0xFFFF) | ((value & 0xFF) << 16)
			_route(was ^ reverb)
		_:
			if off in [0x184, 0x186, 0x1A2, 0x1AA] or off >= 0x1C0:
				if room == null:
					room = KFReverb.new()
				room.write(off, value)


# @port engine -- a key-on: the envelope from 0 in its attack, the sample from its address
func _key_on(v: int) -> void:
	phase[v] = ATTACK
	level[v] = 0
	_begin(v)
	pos[v] = 0.0
	var s: Dictionary = samples.get(regs[v * 8 + 3], {})
	sample[v] = s
	for p in players[v]:
		(p as AudioStreamPlayer).stop()
	if s.is_empty():
		phase[v] = OFF
		return
	for p in players[v]:
		var ap := p as AudioStreamPlayer
		ap.stream = s["stream"]
	_pitch(v)
	_gain(v)                          # as loud as its attack gets it to by the next blank, from the first sample
	for p in players[v]:
		if (p as AudioStreamPlayer).is_inside_tree():
			(p as AudioStreamPlayer).play()


# @port engine -- the pitch register as Godot's pitch scale (0x1000 the sample's own rate; the chip goes no higher than 0x3fff)
func _pitch(v: int) -> void:
	var p := mini(regs[v * 8 + 2], 0x3FFF)
	for ap in players[v]:
		(ap as AudioStreamPlayer).pitch_scale = maxf(p / 4096.0, 0.01)


# SpuInit, as SsInit runs it: every voice silent at once, its registers and
# its envelope 0, the main volume 0. The samples stay where they were put: the chip's memory is
# not cleared.
# @port engine -- the chip reset, its voices off
func reset() -> void:
	main = PackedInt32Array([0, 0])
	if room != null:
		room.reset()
	var was := reverb
	reverb = 0
	_route(was)
	for v in VOICES:
		phase[v] = OFF
		level[v] = 0
		pos[v] = 0.0
		sample[v] = {}
		for i in 8:
			regs[v * 8 + i] = 0
		for p in players[v]:
			(p as AudioStreamPlayer).stop()


# The envelopes, for libsnd's tick: ENVX of each voice.
# @port engine -- the chip's ENVX registers
func envx() -> Array:
	return Array(level)


# One vertical blank of the chip: every voice's envelope and place in its
# sample on by 735 samples, a voice that came to its end without a repeat
# silent at once, and what Godot plays set to it.
# @port engine -- the chip's 735 samples a vertical blank
func vblank() -> void:
	for v in VOICES:
		if phase[v] == OFF:
			continue
		var s: Dictionary = sample[v]
		var step := VBLANK * mini(regs[v * 8 + 2], 0x3FFF) / 4096.0
		pos[v] += step
		if int(s["loop"]) < 0 and pos[v] >= float(s["length"]):
			phase[v] = OFF
			level[v] = 0
		else:
			_envelope(v, VBLANK)
		_gain(v)


# The main volume's register as a share of the whole: its 15 bits signed, a
# negative one the wave upside down, as loud.
# @port engine -- psx-spx's main volume in its fixed mode
static func main_gain(reg: int) -> float:
	var v := reg & 0x7FFF
	return absi(v - 0x8000 if v & 0x4000 else v) / 16384.0


# @port engine -- the voice's two volumes times its envelope and the main volume, onto its players
func _gain(v: int) -> void:
	var on := phase[v] != OFF
	var e := _coming(v) / 32768.0 if on else 0.0
	for i in 2:
		var ap := players[v][i] as AudioStreamPlayer
		if not on:
			if ap.playing:
				ap.stop()
			continue
		var reg := regs[v * 8 + i]
		var g := (reg & 0x7FFF) / 16384.0 if (reg & 0x8000) == 0 else 0.0
		ap.volume_db = linear_to_db(maxf(g * e * main_gain(main[i]), 0.00001))


# How loud the voice's envelope is over the blank to come: Godot's players
# take a volume at a blank and not a sample, so they are given the mean of
# the levels its samples have, the voice's own left as it stands. Until
# 2026-12-26 they had the level at the blank before, which for a voice just
# keyed on is 0: the first sixtieth of a second of every sound was silent,
# and with it the blow of a blow.
# @port engine -- the chip's envelope as Godot's volumes take it
func _coming(v: int) -> float:
	if pend[v] == 0:
		return level[v]
	var keep := [phase[v], level[v], wait[v], pend[v]]
	_envelope(v, VBLANK)
	phase[v] = keep[0]
	level[v] = keep[1]
	wait[v] = keep[2]
	pend[v] = keep[3]
	return float(under) / VBLANK


# The ADSR's four parts: [shift, step, exponential, decreasing] for the
# voice's phase, off its two words.
# @port engine -- psx-spx's ADSR word layout, as tools/spu.py rate
func _rate(v: int) -> Array:
	var a1 := regs[v * 8 + 4]
	var a2 := regs[v * 8 + 5]
	match phase[v]:
		ATTACK:
			return [(a1 >> 10) & 0x1F, 7 - ((a1 >> 8) & 3), (a1 >> 15) & 1, false]
		DECAY:
			return [(a1 >> 4) & 0xF, -8, 1, true]
		SUSTAIN:
			var dec := ((a2 >> 14) & 1) == 1
			var st := (a2 >> 6) & 3
			return [(a2 >> 8) & 0x1F, (-8 + st) if dec else (7 - st), (a2 >> 15) & 1, dec]
		RELEASE:
			return [a2 & 0x1F, -8, (a2 >> 5) & 1, true]
	return [0, 0, 0, false]


# The next wait and the step at its end, off the level it begins at: every
# `cycles` samples the level moves by `step`, an exponential rise waiting four
# times as long past 0x6000 and an exponential fall stepping by its step
# times the level / 0x8000.
# @port engine -- psx-spx's envelope step, as tools/spu.py Voice._begin
func _begin(v: int) -> void:
	var r := _rate(v)
	var shift: int = r[0]
	var cycles := 1 << maxi(0, shift - 11)
	var st: int = int(r[1]) << maxi(0, 11 - shift)
	if int(r[2]) == 1 and not r[3] and level[v] > 0x6000:
		cycles *= 4
	if int(r[2]) == 1 and r[3]:
		st = (st * level[v]) >> 15
	wait[v] = cycles
	pend[v] = st


# `n` samples of the voice's envelope, as tools/spu.py takes them one at a
# time: the attack ends at 0x7fff, the decay at the sustain level ((ADSR1 &
# 0xf) + 1) * 0x800, the release at 0, where the voice is off. Steps that
# would come out alike -- the same wait and step, no end of a phase among
# them -- are taken together, so a long fall costs a few steps, not a sample
# each; the self-test holds the result to the sample-by-sample reference.
# @port engine -- psx-spx's envelope, counted in samples (tools/spu.py)
func _envelope(v: int, n: int) -> void:
	var sustain := ((regs[v * 8 + 4] & 0xF) + 1) * 0x800
	under = 0
	while n > 0 and phase[v] != OFF:
		if wait[v] > n:
			under += n * level[v]
			wait[v] -= n
			return
		under += wait[v] * level[v]
		n -= wait[v]
		level[v] = clampi(level[v] + pend[v], 0, 0x7FFF)
		match phase[v]:
			ATTACK:
				if level[v] >= 0x7FFF:
					phase[v] = DECAY
			DECAY:
				if level[v] <= sustain:
					phase[v] = SUSTAIN
			RELEASE:
				if level[v] <= 0:
					phase[v] = OFF
		if phase[v] == OFF:
			return
		_begin(v)
		var k := _alike(v, sustain)
		if k > 0:
			k = mini(k, n / wait[v])
			under += wait[v] * (k * level[v] + pend[v] * k * (k - 1) / 2)
			level[v] += k * pend[v]
			n -= k * wait[v]


# How many steps after this one would come out the same as it -- the same
# wait and the same step, the level never at a phase's end or the edges --
# so they can be taken at once: the levels each would begin at must lie
# where the wait and step are this one's.
# @port helper -- the run of envelope steps alike, for _envelope
func _alike(v: int, sustain: int) -> int:
	var st := pend[v]
	if st == 0:
		return 1 << 30
	var r := _rate(v)
	var expo := int(r[2]) == 1
	var dec: bool = r[3]
	var lo := 0
	var hi := 0x7FFF
	match phase[v]:
		ATTACK:
			hi = 0x7FFE
		DECAY:
			lo = sustain + 1
		RELEASE:
			lo = 1
	if expo and not dec:
		if level[v] > 0x6000:
			lo = maxi(lo, 0x6001)
		else:
			hi = mini(hi, 0x6000)
	if expo and dec:
		var st0: int = int(r[1]) << maxi(0, 11 - int(r[0]))
		hi = mini(hi, (-st * 32768) / (-st0))
		lo = maxi(lo, (-(st + 1) * 32768) / (-st0) + 1)
	var lv := level[v]
	if lv < lo or lv > hi:
		return 0
	if st > 0:
		return maxi(0, (hi - lv) / st)
	return maxi(0, (lv - lo) / (-st))


# The envelope alone, for the self-test: voice 0 keyed on with these two
# words and no sample, keyed off before blank `off` (or never), and ENVX
# after each blank; into `mean`, the levels of each blank's samples added up.
# @port check -- the envelope against tools/spu.py's, a blank at a time
func envelope_run(a1: int, a2: int, blanks: int, off: int, mean := []) -> Array:
	if regs.is_empty():
		regs.resize(VOICES * 8)
		phase.resize(VOICES)
		level.resize(VOICES)
		wait.resize(VOICES)
		pend.resize(VOICES)
	regs[4] = a1
	regs[5] = a2
	phase[0] = ATTACK
	level[0] = 0
	_begin(0)
	var out := []
	for b in blanks:
		if b == off and phase[0] != OFF:
			phase[0] = RELEASE
			_begin(0)
		mean.append(roundi(_coming(0) * VBLANK) if phase[0] != OFF else 0)
		_envelope(0, VBLANK)
		out.append(level[0])
	return out
