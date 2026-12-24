class_name KFMusic
# The music. level_load's byte 4 = n reads VAB.T entry 0x222 + n whole and
# starts it while n is under 100 (sub_80015240); tools/vab.py writes it for
# the port as sound/seqNN.seq. It is libsnd's SEQ: "pQES", version 1, the
# ticks a quarter (480 in all 23), the tempo in microseconds a quarter
# (three bytes), the rhythm, then MIDI events with running status to
# ff 2f 00. Read here into its header and its events; not played yet --
# libsnd's sequence arms (snd_tick's, 0x80072b44 and the rest) are to come,
# and with them the music, through the voices libsnd.gd already keys.
#
# @exe game


# A sequence's header and its events, walked as tools/vab.py sequence()
# walks it: {resolution, tempo, rhythm, events -- [tick, status, a, b], a
# meta event [tick, 0xff, kind, its bytes] -- notes (note-ons of a
# velocity), channels, ticks, end (the offset after ff 2f 00, or -1 when the
# walk stops short)}.
# @port data -- a SEQ as libsnd's reader takes it, the header and the events to the end of the track; held to tools/vab.py sequence(), 23 of 23 sequences alike (the self-test, _music)
static func read(d: PackedByteArray) -> Dictionary:
	var out := {"resolution": 0, "tempo": 0, "rhythm": [0, 0], "events": [], "notes": 0,
		"channels": [], "ticks": 0, "end": -1}
	if d.size() < 15:
		return out
	out["resolution"] = (d[8] << 8) | d[9]
	out["tempo"] = (d[10] << 16) | (d[11] << 8) | d[12]
	out["rhythm"] = [d[13], d[14]]
	var events: Array = out["events"]
	var seen := {}
	var p := 15
	var status := -1
	var tick := 0
	while p < d.size():
		var dt := 0
		while p < d.size():
			var b := d[p]
			p += 1
			dt = (dt << 7) | (b & 0x7F)
			if not b & 0x80:
				break
		tick += dt
		if p >= d.size():
			break
		if d[p] & 0x80:
			status = d[p]
			p += 1
		if status < 0 or p >= d.size():
			break
		if status == 0xFF:
			if p + 1 >= d.size():
				break
			var kind := d[p]
			var n := d[p + 1]
			events.append([tick, 0xFF, kind, d.slice(p + 2, p + 2 + n)])
			p += 2 + n
			if kind == 0x2F:
				out["end"] = p
				break
			continue
		var hi := status >> 4
		seen[status & 15] = true
		if hi in [0x8, 0x9, 0xA, 0xB, 0xE]:
			if p + 1 >= d.size():
				break
			if hi == 0x9 and d[p + 1] != 0:
				out["notes"] += 1
			events.append([tick, status, d[p], d[p + 1]])
			p += 2
		elif hi in [0xC, 0xD]:
			events.append([tick, status, d[p], 0])
			p += 1
		else:
			break
	out["ticks"] = tick
	var chans := seen.keys()
	chans.sort()
	out["channels"] = chans
	return out
