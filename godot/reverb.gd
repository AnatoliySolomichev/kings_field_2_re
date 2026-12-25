class_name KFReverb
extends Node
# The sound chip's reverb: the room the voices with their EON bit are heard
# in. The game sets it once, as its sound comes up (GAME.EXE's
# sub_8001509c: SsUtSetReverbType(4), SsUtReverbOn, SsUtSetReverbDepth(0x28,
# 0x28); OPEN.EXE's init_sound type 5 at 0x30), and all but 19 of the
# disc's 445 tones ask for it (the tones' mode & 4). What it does with the
# registers is the hardware's (psx-spx, "SPU Reverb Formula"): at 22050 a
# second, each side, two echoes with a wall's loss into the work area, four
# combs read back out of it and two all-pass filters. tools/spu.py's Reverb
# is the same written out plainly, and the self-test holds `run` to it.
#
# The voices that ask for it play on two buses of their own, whose signal
# AudioEffectCapture hands to a thread here; what the reverb makes of it goes
# back through an AudioStreamGenerator.
#
# What differs from the chip, and is said here so it is not taken for the
# game: the chip goes down to 22050 and back up through a filter of 39 taps,
# where two samples are averaged on the way in and Godot resamples on the way
# out; and the way through Godot takes a piece of the driver's and CUSHION,
# which is taken back by reading the combs that much earlier (no echo of
# either type comes sooner than 43 ms), so the echoes keep their time to a
# few milliseconds with a driver whose pieces are under 26 ms, as Godot's
# default 15 ms latency gives.

const RATE := 22050
const CUSHION := 330                 # samples the output keeps ahead: 15 ms
const PIECES := 40                   # pieces of the driver's the lead is worked out over

# The places in the work area: whether the combs' lead is theirs, the
# register that says where, and the one taken off it (-1 none).
const SHIFT := [
	[0, 10, -1], [0, 11, -1],          # the two echoes written: the same side,
	[0, 16, -1], [0, 17, -1],          # and what comes back to it off the wall
	[0, 18, -1], [0, 19, -1],          # the other side's
	[0, 24, -1], [0, 25, -1],
	[1, 12, -1], [1, 13, -1], [1, 14, -1], [1, 15, -1],     # the four combs
	[1, 20, -1], [1, 21, -1], [1, 22, -1], [1, 23, -1],
	[0, 26, -1], [0, 27, -1], [0, 28, -1], [0, 29, -1],     # the all-pass filters
	[0, 26, 0], [0, 27, 0], [0, 28, 1], [0, 29, 1],
]

var regs := PackedInt32Array()       # 0x1f801dc0..0x1f801dfe, signed where they are volumes
var out := [0, 0]                    # the depth, 0x1f801d84 and 0x1f801d86
var base := 0                        # mBASE, 0x1f801da2: the work area is from here to the end
var on := false                      # SPUCNT's bit 7
var lead := 0                        # samples the combs are read early by

var area := PackedInt32Array()
var at := 0
var lock := Mutex.new()
var thread: Thread = null
var stop := false
var taps: Array = []                 # the left bus's capture and the right's
var player: AudioStreamPlayer = null
var into := [0.0, 0.0]              # the samples being averaged down to 22050, each side
var into_n := 0
var clock := 0.0


# @port engine -- the registers and the work area, all 0
func _init() -> void:
	regs.resize(32)


# @port engine -- one of the reverb's registers written; the work area is made anew when its start moves
func write(off: int, value: int) -> void:
	lock.lock()
	match off:
		0x184, 0x186:
			out[(off - 0x184) >> 1] = _s16(value)
		0x1A2:
			base = value & 0xFFFF
			area = PackedInt32Array()
			area.resize(maxi(0, 0x10000 - base) * 4 if base > 0 else 0)
			at = 0
		0x1AA:
			on = value & 0x80 != 0
		_:
			if off >= 0x1C0 and off < 0x200:
				regs[(off - 0x1C0) >> 1] = value & 0xFFFF
	lock.unlock()
	if on and thread == null and is_inside_tree():
		_start()


# SpuInit: the depth 0, the reverb off, nothing left in the room.
# @port engine -- the reverb as a chip reset leaves it
func reset() -> void:
	lock.lock()
	out = [0, 0]
	on = false
	area.fill(0)
	lock.unlock()


# @port helper -- a halfword's sign
static func _s16(v: int) -> int:
	return ((v & 0xFFFF) ^ 0x8000) - 0x8000


# `src` through the room: pairs of samples at 22050, 16 bits and signed, in
# and out, the left first. The work area is a ring the places move along
# together, a sample a step; it is walked in runs up to where one of them
# comes round.
# @port engine -- psx-spx's reverb formula, held to tools/spu.py's Reverb
func run(src: PackedInt32Array) -> PackedInt32Array:
	var n := area.size()
	var made := PackedInt32Array()
	made.resize(src.size())
	if n == 0 or not on:
		return made
	var r := regs
	var iir := _s16(r[2])
	var c1 := _s16(r[3])
	var c2 := _s16(r[4])
	var c3 := _s16(r[5])
	var c4 := _s16(r[6])
	var wall := _s16(r[7])
	var p1 := _s16(r[8])
	var p2 := _s16(r[9])
	var inl := _s16(r[30])
	var inr := _s16(r[31])
	var outl: int = out[0]
	var outr: int = out[1]
	var left := src.size() / 2
	var s := 0
	while left > 0:
		var a := area
		var p := PackedInt32Array()
		for k in 24:
			p.append((at + SHIFT[k][0] * lead + 4 * (r[SHIFT[k][1]] - (r[SHIFT[k][2]] if SHIFT[k][2] >= 0 else 0)) + 4 * n) % n)
		var most := left
		for q in p:
			most = mini(most, n - q)
		var lsame := p[0]
		var rsame := p[1]
		var lsame0 := p[2]
		var rsame0 := p[3]
		var ldiff := p[4]
		var rdiff := p[5]
		var ldiff0 := p[6]
		var rdiff0 := p[7]
		var lk1 := p[8]
		var rk1 := p[9]
		var lk2 := p[10]
		var rk2 := p[11]
		var lk3 := p[12]
		var rk3 := p[13]
		var lk4 := p[14]
		var rk4 := p[15]
		var lf1 := p[16]
		var rf1 := p[17]
		var lf2 := p[18]
		var rf2 := p[19]
		var lf1b := p[20]
		var rf1b := p[21]
		var lf2b := p[22]
		var rf2b := p[23]
		# what each echo's place held a sample before
		var ls := a[(lsame + n - 1) % n]
		var rs := a[(rsame + n - 1) % n]
		var ld := a[(ldiff + n - 1) % n]
		var rd := a[(rdiff + n - 1) % n]
		for i in most:
			var il := (inl * src[s]) >> 15
			var ir := (inr * src[s + 1]) >> 15
			ls = clampi(ls + (((clampi(il + ((a[lsame0 + i] * wall) >> 15) - ls, -0x8000, 0x7FFF)) * iir) >> 15), -0x8000, 0x7FFF)
			rs = clampi(rs + (((clampi(ir + ((a[rsame0 + i] * wall) >> 15) - rs, -0x8000, 0x7FFF)) * iir) >> 15), -0x8000, 0x7FFF)
			ld = clampi(ld + (((clampi(il + ((a[rdiff0 + i] * wall) >> 15) - ld, -0x8000, 0x7FFF)) * iir) >> 15), -0x8000, 0x7FFF)
			rd = clampi(rd + (((clampi(ir + ((a[ldiff0 + i] * wall) >> 15) - rd, -0x8000, 0x7FFF)) * iir) >> 15), -0x8000, 0x7FFF)
			a[lsame + i] = ls
			a[rsame + i] = rs
			a[ldiff + i] = ld
			a[rdiff + i] = rd
			var l := clampi((c1 * a[lk1 + i] + c2 * a[lk2 + i] + c3 * a[lk3 + i] + c4 * a[lk4 + i]) >> 15, -0x8000, 0x7FFF)
			var t := clampi(l - ((p1 * a[lf1b + i]) >> 15), -0x8000, 0x7FFF)
			l = clampi(((t * p1) >> 15) + a[lf1b + i], -0x8000, 0x7FFF)
			a[lf1 + i] = t
			t = clampi(l - ((p2 * a[lf2b + i]) >> 15), -0x8000, 0x7FFF)
			l = clampi(((t * p2) >> 15) + a[lf2b + i], -0x8000, 0x7FFF)
			a[lf2 + i] = t
			made[s] = (l * outl) >> 15
			l = clampi((c1 * a[rk1 + i] + c2 * a[rk2 + i] + c3 * a[rk3 + i] + c4 * a[rk4 + i]) >> 15, -0x8000, 0x7FFF)
			t = clampi(l - ((p1 * a[rf1b + i]) >> 15), -0x8000, 0x7FFF)
			l = clampi(((t * p1) >> 15) + a[rf1b + i], -0x8000, 0x7FFF)
			a[rf1 + i] = t
			t = clampi(l - ((p2 * a[rf2b + i]) >> 15), -0x8000, 0x7FFF)
			l = clampi(((t * p2) >> 15) + a[rf2b + i], -0x8000, 0x7FFF)
			a[rf2 + i] = t
			made[s + 1] = (l * outr) >> 15
			s += 2
		area = a
		at = (at + most) % n
		left -= most
	return made


# The two buses the reverb hears, "KF left room" and "KF right room": the
# same as the plain ones, with a capture before the panner.
# @port engine -- a capture on each side's room bus, and the player of what comes back
func listen(names: Array) -> void:
	taps = []
	for name in names:
		var c := AudioEffectCapture.new()
		c.buffer_length = 0.5
		AudioServer.add_bus_effect(AudioServer.get_bus_index(name), c, 0)
		taps.append(c)
	player = AudioStreamPlayer.new()
	var g := AudioStreamGenerator.new()
	g.mix_rate = RATE
	g.buffer_length = 0.25
	player.stream = g
	add_child(player)
	if on:
		_start()


# @port engine -- the output playing and the thread behind it
func _start() -> void:
	if taps.is_empty() or thread != null or not is_inside_tree():
		return
	player.play()
	stop = false
	thread = Thread.new()
	thread.start(_work.bind(player.get_stream_playback()))


# @port engine -- in the tree the thread may run; out of it, or gone, it is ended first
func _notification(what: int) -> void:
	if what == NOTIFICATION_READY and on:
		_start()
	if (what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_PREDELETE) and thread != null:
		stop = true
		thread.wait_to_finish()
		thread = null


# The thread: what the two captures hold, brought down to 22050, through
# `run` and into the generator, every few milliseconds. The sound driver
# mixes in pieces, and a piece heard now is answered in the next one: that,
# and the cushion the output keeps so a late thread is not heard, is what
# `lead` takes back, off the mean size of the pieces it has seen.
# @port engine -- the reverb's own clock, the sound's
func _work(back: AudioStreamGeneratorPlayback) -> void:
	for t in taps:
		(t as AudioEffectCapture).clear_buffer()
	var room_for := back.get_frames_available()
	var per := AudioServer.get_mix_rate() / RATE
	var pieces := 0
	var total := 0
	while not stop:
		OS.delay_msec(4)
		var n := mini((taps[0] as AudioEffectCapture).get_frames_available(),
			(taps[1] as AudioEffectCapture).get_frames_available())
		if n <= 0:
			continue
		var src := _down((taps[0] as AudioEffectCapture).get_buffer(n),
			(taps[1] as AudioEffectCapture).get_buffer(n), per)
		lock.lock()
		if pieces < PIECES:
			pieces += 1
			total += src.size() / 2
			lead = clampi(total / pieces + CUSHION, 0, soonest() - 8)
		var made := run(src)
		lock.unlock()
		var frames := PackedVector2Array()
		var queued := room_for - back.get_frames_available()
		if queued < CUSHION / 4:                 # run dry, or the first
			frames.resize(CUSHION - queued)
		if queued < 4 * CUSHION:                 # else let it run down
			for i in made.size() / 2:
				frames.append(Vector2(made[2 * i], made[2 * i + 1]) / 32768.0)
		back.push_buffer(frames.slice(0, mini(frames.size(), back.get_frames_available())))


# The soonest any echo comes back, in samples at 22050: from the nearest
# place written above each comb's, 948 for GAME.EXE's room and 992 for
# OPEN.EXE's.
# @port helper -- how early the combs may be read
func soonest() -> int:
	var least := 0x40000
	for k in [12, 13, 14, 15, 20, 21, 22, 23]:
		for w in [10, 11, 18, 19]:
			if regs[w] >= regs[k]:
				least = mini(least, (regs[w] - regs[k]) * 4)
	return maxi(least, 8)


# The mix's samples to 22050 a second, each the mean of those that fall in
# its time, 16 bits and signed. A bus kept to one side by its panner is mono
# before it: the first of its two channels.
# @port engine -- the way into the reverb, a mean where the chip has its filter
func _down(l: PackedVector2Array, r: PackedVector2Array, per: float) -> PackedInt32Array:
	var src := PackedInt32Array()
	for i in l.size():
		into[0] += l[i].x
		into[1] += r[i].x
		into_n += 1
		clock += 1.0
		if clock >= per:
			clock -= per
			src.append(clampi(int(into[0] / into_n * 32768.0), -0x8000, 0x7FFF))
			src.append(clampi(int(into[1] / into_n * 32768.0), -0x8000, 0x7FFF))
			into = [0.0, 0.0]
			into_n = 0
	return src
