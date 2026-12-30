class_name KFCard
extends RefCounted
# The memory card, and the saves King's Field II keeps on it.
#
# save_load_slot (0x8002860c) -- what the list of saves calls with the slot
# picked -- opens bu00:BASLUS-00255 and the slot's digit, reads 0x6000 bytes,
# three of the card's 8 KB blocks, and believes them only if save_checksum
# (0x80028c74), the sum of the 0x5c00 bytes from +0x400, is the word at
# +0x200. Then save_restore (0x8005ffd0) puts back, from +0x400, 57 fields one
# at a time and ten blocks whole. tools/memcard.py is the same in Python, held
# to the game's own save_restore (534 566 of 534 566 bytes) and save_serialise
# (494 592 of 494 592); FORMATS.md §15, "On the card", has the file.
#
# The card is the console's: sixteen 8 KB blocks, the first a directory of
# 128-byte frames, each naming a file's first block (state 0x51, then 0x52
# and 0x53 down the chain, the next block at +8, the name at +0xa). The BIOS
# reads it for the game; this reads the emulator's card files, which
# tools/level3d.py names in cards.json.
#
# @exe game

const CARD_SIZE := 0x20000
const BLOCK := 0x2000
const FRAME := 0x80
const FIRST := 0x51
const NAME := "BASLUS-00255"       # 0x80081818, then the slot's digit
const FILE_SIZE := 0x6000          # what save_load_slot reads
const SUM_AT := 0x200
const DATA_AT := 0x400             # what save_restore is handed
const SUMMED := 0x5C00             # save_checksum's count
const FULL := 0x18000              # sub_800281c4: files past this leave no three blocks
const TRIES := 4                   # save_write_slot: a write, and three more

# save_restore, a field at a time: [buffer offset, bytes, address, name] --
# tools/memcard.py FIELDS, run of halves and bytes into consecutive addresses
# one entry.
const FIELDS := [
	[0x0000, 5, 0x8018FAD8, "block"],
	[0x5694, 4, 0x801B25F0, "x"],
	[0x5698, 4, 0x801B25F4, "y"],
	[0x569C, 4, 0x801B25F8, "z"],
	[0x56A0, 4, 0x801B25FC, "pos_w"],
	[0x56A4, 4, 0x801B2610, "pitch_facing"],
	[0x56A8, 4, 0x801B2614, "b2614"],
	[0x56AC, 4, 0x801B2588, "minutes"],
	[0x56B0, 4, 0x801B24E4, "exp"],
	[0x56B4, 4, 0x801B24E8, "exp_next"],
	[0x56B8, 4, 0x801B2534, "gold"],
	[0x56BC, 4, 0x801B24EC, "b24ec"],
	[0x56C0, 2, 0x801B2644, "b2644"],
	[0x56C2, 2, 0x801B24FA, "hp_max"],
	[0x56C4, 2, 0x801B24FC, "hp"],
	[0x56C6, 2, 0x801B24FE, "mp_max"],
	[0x56C8, 2, 0x801B2500, "mp"],
	[0x56CA, 2, 0x801B2516, "stat36"],
	[0x56CC, 10, 0x801B2518, "skills"],
	[0x56D6, 2, 0x801B2522, "b2522"],
	[0x56D8, 2, 0x801B2530, "wis"],
	[0x56DA, 2, 0x801B2508, "strong"],
	[0x56DC, 10, 0x801B250A, "b250a"],
	[0x56E6, 2, 0x801B2514, "b2514"],
	[0x56E8, 2, 0x801B255C, "poison"],
	[0x56EA, 28, 0x801B255E, "timers"],
	[0x5706, 1, 0x801B24F0, "level"],
	[0x5707, 1, 0x801B24F1, "b24f1"],
	[0x5708, 7, 0x801B25D4, "worn"],
	[0x570F, 3, 0x801B25AB, "in_hand"],
	[0x5712, 1, 0x801B25AF, "weapon"],
	[0x5713, 10, 0x801B25DB, "panel"],
]
# ...and the blocks it copies whole: [offset, bytes, address, stride, name].
const BLOCKS := [
	[0x0008, 0x100, 0x801BA988, 1, "flags"],
	[0x0108, 0x5000, 0x801BAA88, 1, "area"],
	[0x5108, 0x40, 0x801BFA88, 1, "index"],
	[0x5148, 0x3C0, 0x80198588, 1, "seq_state"],
	[0x5508, 0x12C, 0x800C85E8, 1, "inventory"],
	[0x5634, 0x60, 0x801B77EC, 24, "spells"],
	[0x571E, 0x280, 0x801B56CC, 1, "map_seen"],
	[0x599E, 0x96, 0x80081780, 1, "items_80081780"],
	[0x5A34, 0x96, 0x80080718, 1, "items_80080718"],
	[0x5ACA, 4, 0x8009C22C, 1, "c22c"],
]

# A save read and not yet taken: what save_restore put back, for the player
# to take up in its _ready (player.gd).
static var loaded = null
# The fields a save carries that nothing in the port reads, as the last save
# read had them, for a save written to carry again: {name: bytes}. A new
# game's are game_main's zeroes (KEPT).
static var kept := {}
const KEPT := ["pos_w", "b2614", "b2522", "b2514", "b24f1"]


# The card the port plays with, as the game's bu00: its own (port_card) once
# it has written a save; until then the emulator's first card, which it reads
# and never writes.
# @port engine -- the console's first card slot: the port's own card file, else the emulator's
static func card_paths() -> Array:
	if FileAccess.file_exists(port_card):
		return [port_card]
	return emulator_cards().slice(0, 1)


# @port data -- cards.json: the emulator's card files, as tools/level3d.py found them
static func emulator_cards() -> Array:
	var p := "res://cards.json"
	if not FileAccess.file_exists(p):
		return []
	var d = JSON.parse_string(FileAccess.get_file_as_string(p))
	return d.get("cards", []) if typeof(d) == TYPE_DICTIONARY else []


# The card's files: {name: bytes}, each followed down its chain of blocks.
# @port engine -- the BIOS's file system (firstfile, nextfile, read), over the emulator's card file
static func files(card: PackedByteArray) -> Dictionary:
	var out := {}
	if card.size() != CARD_SIZE or card[0] != 0x4D or card[1] != 0x43:     # "MC"
		return out
	for i in range(1, 16):
		var f := i * FRAME
		if card.decode_u32(f) != FIRST:
			continue
		var size := card.decode_u32(f + 4)
		var name := card.slice(f + 0xA, f + 0xA + 21).get_string_from_ascii()
		var data := PackedByteArray()
		var b := i - 1
		var seen := {}
		while not seen.has(b) and b >= 0 and b < 15:
			seen[b] = true
			data.append_array(card.slice((b + 1) * BLOCK, (b + 2) * BLOCK))
			b = card.decode_u16((b + 1) * FRAME + 8)
		out[name] = data.slice(0, size)
	return out


# A card as the BIOS formats it: "MC" in the first frame and the last, the
# fifteen directory frames free (0xa0, no next block), twenty saying no
# sector is broken, and each frame's last byte the XOR of the others.
# @port engine -- the console's card format, for the port's card when there is no emulator card to start it from
static func blank() -> PackedByteArray:
	var c := PackedByteArray()
	c.resize(CARD_SIZE)
	for f in [0, 63]:
		c[f * FRAME] = 0x4D
		c[f * FRAME + 1] = 0x43
		seal(c, f)
	for f in range(1, 16):
		c.encode_u32(f * FRAME, 0xA0)
		c.encode_u16(f * FRAME + 8, 0xFFFF)
		seal(c, f)
	for f in range(16, 36):
		c.encode_u32(f * FRAME, 0xFFFFFFFF)
		c.encode_u16(f * FRAME + 8, 0xFFFF)
		seal(c, f)
	return c


# @port engine -- a directory frame's last byte, the XOR of its others
static func seal(c: PackedByteArray, f: int) -> void:
	var x := 0
	for i in FRAME - 1:
		x ^= int(c[f * FRAME + i])
	c[f * FRAME + FRAME - 1] = x


# The BIOS's open with O_CREAT and the blocks, then write. When the card has
# no file of that name, the first free frames in order (a state 0xa0..0xaf),
# chained: 0x51 with the size and the name, 0x52 down the middle, 0x53 with
# no next block; when it has one, its own blocks are written over. The file's
# bytes go into the blocks a block each. false when there are not blocks
# enough.
# @port engine -- the BIOS's file system (open, write), over a card image
static func put_file(c: PackedByteArray, name: String, data: PackedByteArray) -> bool:
	var n := (data.size() + BLOCK - 1) / BLOCK
	var chain := []
	for i in range(1, 16):
		if c.decode_u32(i * FRAME) == FIRST \
				and c.slice(i * FRAME + 0xA, i * FRAME + 0xA + 21).get_string_from_ascii() == name:
			var b := i - 1
			while b >= 0 and b < 15 and not chain.has(b):
				chain.append(b)
				b = c.decode_u16((b + 1) * FRAME + 8)
			if chain.size() < n:
				return false
			break
	if chain.is_empty():
		for i in range(1, 16):
			if c.decode_u32(i * FRAME) & 0xF0 == 0xA0 and chain.size() < n:
				chain.append(i - 1)
		if chain.size() < n:
			return false
		for k in n:
			var f: int = (int(chain[k]) + 1) * FRAME
			for j in FRAME:
				c[f + j] = 0
			c.encode_u32(f, FIRST if k == 0 else (0x53 if k == n - 1 else 0x52))
			c.encode_u16(f + 8, int(chain[k + 1]) if k < n - 1 else 0xFFFF)
			if k == 0:
				c.encode_u32(f + 4, n * BLOCK)
				var a := name.to_ascii_buffer()
				for j in mini(a.size(), 20):
					c[f + 0xA + j] = a[j]
			seal(c, int(chain[k]) + 1)
	for k in n:
		var at: int = (int(chain[k]) + 1) * BLOCK
		for j in BLOCK:
			c[at + j] = data[k * BLOCK + j] if k * BLOCK + j < data.size() else 0
	return true


# save_write_slot's choice of the file and its write, over a card image: the
# slot's own file written over when the card has one; else, when the files on
# it take more than 0x18000 bytes -- three blocks not left (sub_800281c4) --
# 2, the card full; else the first number from 1 that no BASLUS-00255 file
# has, and its file made three blocks long. [the answer -- 0, or 1 when there
# is no header to write or the BIOS refused -- the slot written, the card].
# @orig game:0x80028750 save_write_slot  status:verified -- whole: the slot it settles on, the card full, the file made or written over (put_file), the file; the BIOS's own open, write and read are the port's card file's (write_slot); the game's own run whole over cards of any contents, the card byte for byte after it: tools/worldframe.py --only save, 16 440 frames and 403 menus (framecheck.gd)
static func write_card(c: PackedByteArray, slot: int, f: Dictionary) -> Array:
	var used := {}
	var total := used_bytes(c)
	for i in range(1, 16):
		if c.decode_u32(i * FRAME) != FIRST:
			continue
		var nm := c.slice(i * FRAME + 0xA, i * FRAME + 0xA + 21).get_string_from_ascii()
		if nm.begins_with(NAME) and nm.length() > NAME.length():
			var d := nm.unicode_at(NAME.length())          # atoi of the one character
			used[d - 0x30 if d >= 0x30 and d <= 0x39 else 0] = true
	var s := slot
	if not used.has(slot):
		if total > FULL:
			return [2, slot, c]
		for k in range(1, 16):
			if not used.has(k):
				s = k
				break
	var data := file(f, s)
	if data.is_empty() or not put_file(c, NAME + char(0x30 + s), data):
		return [1, s, c]
	return [0, s, c]


static var wrote := -1             # the slot write_slot wrote last


# What sub_800281c4 sums as it lists the card: the bytes of every file on it,
# by its first frame's size.
# @port helper -- the card's files' bytes, for the card full (write_card, room)
static func used_bytes(c: PackedByteArray) -> int:
	var total := 0
	for i in range(1, 16):
		if c.size() == CARD_SIZE and c.decode_u32(i * FRAME) == FIRST:
			total += c.decode_u32(i * FRAME + 4)
	return total


# sub_800281c4's answer for the card the port plays with, which menu_save asks
# before it lists the saves: whether a new one has its three blocks (the
# files no more than 0x18000 bytes). With no card yet the port's first save
# starts a blank one.
# @port helper -- the card full or not, for menu_save's "new" row
static func room() -> bool:
	return used_bytes(card_image()) <= FULL


# The card in the console's first slot, as the port has it: its own card file
# once it has one, else the emulator's first card, else a new card -- which
# comes formatted, as blank() lays it.
# @port engine -- the card in the slot: the port's card file, the emulator's, or a new one
static func card_image() -> PackedByteArray:
	var paths := card_paths()
	if paths.is_empty() or not FileAccess.file_exists(str(paths[0])):
		return blank()
	return FileAccess.get_file_as_bytes(str(paths[0]))


# @port helper -- "MC" in the first frame of a card of the right size: what the BIOS takes for formatted
static func formatted(c: PackedByteArray) -> bool:
	return c.size() == CARD_SIZE and c[0] == 0x4D and c[1] == 0x43


# card_state: the card's state, which the save (save_to_slot, and
# menu_save while it waits) and the title (read_overlay_arg2) ask. The four
# card events cleared (sub_80028d0c), _card_info(0), and which of them comes
# first (sub_80028c98) -- in the order sub_80027f2c opened them, by their
# specs: 4 the end of the I/O, the card there (0); 0x100 the time out, no
# card (1); 0x2000 a new card (2); 0x8000 an error (3). On 0 and 2 a file is
# made and taken away again -- bu00:BASLUS-00255TEMP, FileOpen with FCREAT,
# FileClose, erase -- and the answer is 2 when it could not be made, else 0;
# 1 and 3 are answered as they came. So 0 is a card that takes a file, 2 a
# new one that does not -- unformatted -- and the save offers it the format.
# @orig game:0x800280d4 card_state  status:verified 210/210 -- the answer for every event and descriptor, against the game's own with the BIOS stood in (tools/against.py; the self-test's against the game:)
static func answer(event: int, fd: int) -> int:
	if event != 0 and event != 2:
		return event
	return 2 if (fd & 0xFFFFFFFF) == 0xFFFFFFFF else 0


# card_state over the port's card: _card_info's event is the end of the
# I/O -- the port's card is never out of the slot, never broken, never newly
# put in -- and the file is made when the card is formatted, one with no block
# free among them: a recorded save over a card of five (20261111-190512, frame
# 40947) goes on to the write with no question, FileOpen asking for no block.
# @port engine -- the BIOS's _card_info and FileOpen(FCREAT) over the port's card file
static func check() -> int:
	return answer(event, 3 if formatted(card_image()) else -1)


# How long a box over the card stands, in vertical blanks, and the picture with it:
# the BIOS has a frame of a card, 128 bytes, read or written in two of them. By its
# calls, as the emulator the sessions were recorded in takes them (its Lua over two
# of the recorded saves and a load, every call at its blank, 2026-12-30): the card
# started 147 (sub_80028034); card_state 17, or 5 with no block free; the directory
# 2, and of every save in it the first 0x280 bytes, 12 with its opening; a save
# written 391 and read back 386, as one loaded is. Until then all of it was at once.
# @port engine -- the time of the BIOS's calls over the port's card file, by the box they are made under (menu.gd)
static func takes(box: String) -> int:
	var c := card_image()
	var listed := 2 + 12 * files(c).keys().filter(func(n): return str(n).begins_with(NAME)).size()
	var asked := 5 if used_bytes(c) >= 15 * BLOCK else 17
	match box:
		"load_probe":
			return 147 + listed
		"title_probe", "save_probe":
			return 147 + asked + listed
		"saving":
			return asked + 3 + 391 + 386
		"loading":
			return 386
	return 0


static var lost := 0               # the checks': so many writes refused, every other one spoilt instead
static var event := 0              # what _card_info brings: always the card there; the checks' others too


# card_format: the card formatted -- the BIOS's format of bu00: -- 0 when it
# was, 1 when not. The port's card made blank and written as its own card
# file; the emulator's it never writes.
# @orig game:0x800285dc card_format  status:verified -- the answer; the BIOS's format is blank() written to port_card; as save_write_slot
static func format() -> int:
	var out := FileAccess.open(port_card, FileAccess.WRITE)
	if out == null:
		return 1
	out.store_buffer(blank())
	out.close()
	return 0


# save_write_slot on the port's own card: the card read -- or, the first
# time, the emulator's first card copied, or a new one (card_image) -- the file put on
# it, the card written to port_card and the file read back, its sum held to
# the one written; three more tries if it is not. 0, 1 or 2 as the game's;
# `wrote` the slot it wrote. gp+0xac, the slot written, which nothing reads,
# is not kept.
# @orig game:0x80028aa0 save_write_slot+0x350  status:verified -- the write, the read back and its sum, three more tries: over a BIOS that refuses or spoils up to four writes (tools/memcard.py Bios.lost) the boxes, the words read and the card after byte for byte, 177 of 177 save menus over all 28 levels (tools/worldframe.py --only save); three tries or five fail it; the BIOS's open, write and read are the port's card file (port_card)
static func write_slot(slot: int, f: Dictionary) -> int:
	var c := card_image()
	if not formatted(c):
		return 1                      # the BIOS writes no file on a card unformatted
	for _try in TRIES:
		var spoilt := false            # the checks', as `lost`
		var r := write_card(c.duplicate(), slot, f)
		if int(r[0]) == 2:
			return 2
		if int(r[0]) != 0:
			continue
		if lost > 0:
			lost -= 1
			if lost % 2 == 0:
				continue
			spoilt = true
		var out := FileAccess.open(port_card, FileAccess.WRITE)
		if out == null:
			continue
		out.store_buffer(r[2])
		out.close()
		var back: PackedByteArray = files(FileAccess.get_file_as_bytes(port_card)).get(NAME + char(0x30 + int(r[1])), PackedByteArray())
		var want: PackedByteArray = files(r[2])[NAME + char(0x30 + int(r[1]))]
		if spoilt:
			back[0x500] ^= 1
		if back.size() >= FILE_SIZE and checksum(back) == checksum(want):
			wrote = int(r[1])
			return 0
	return 1


# card_list_saves (open:0x80014264) counts the files whose first twelve
# characters are BASLUS-00255 and files each at its digit; the slot is that
# digit. [{path, slot, data, title, valid}], by slot.
# @orig open:0x80014264 card_list_saves  status:verified -- how many it finds, after card_probe, on 60 cards of every kind: tools/title.py card_runs, OPEN.EXE's own, the self-test this to it; each at its digit, as GAME.EXE's copy lists them (0x800281c4); reading the directory is the BIOS's (files)
static func saves(paths := []) -> Array:
	var out := []
	for path in (paths if not paths.is_empty() else card_paths()):
		var card := FileAccess.get_file_as_bytes(str(path))
		var fs := files(card)
		for name in fs:
			var tail: String = str(name).substr(NAME.length())
			if not str(name).begins_with(NAME) or tail.length() != 1 or not tail.is_valid_int():
				continue
			var data: PackedByteArray = fs[name]
			out.append({"path": str(path), "slot": int(tail), "data": data,
				"title": title(data), "valid": valid(data)})
	out.sort_custom(func(a, b): return int(a["slot"]) < int(b["slot"]))
	return out


# @orig game:0x80028c74 save_checksum  status:verified -- all three saves on the emulator's card carry it (tools/memcard.py)
static func checksum(f: PackedByteArray) -> int:
	var s := 0
	for i in range(DATA_AT, mini(DATA_AT + SUMMED, f.size())):
		s += f[i]
	return s & 0xFFFFFFFF


# The file is believed when the sum is the word at +0x200.
# @orig game:0x800286ec save_load_slot+0xe0  status:verified -- the 0x6000 bytes read and the sum held to the word at +0x200; as save_load_slot, files with a sum that does not hold among them
static func valid(f: PackedByteArray) -> bool:
	return f.size() >= FILE_SIZE and checksum(f) == f.decode_u32(SUM_AT)


# The header's title -- KING'S FIELD 2-3 EXP 11 LV 1 -- the Shift-JIS of
# 0x80081828 and 0x80028b70's numbers turned into plain text: the full-width
# forms are the ASCII ones 0xfee0 up, the full-width space 0x8140.
# @port helper -- Shift-JIS's full-width letters, digits and signs as ASCII
static func title(f: PackedByteArray) -> String:
	var s := ""
	var i := 4
	while i + 1 < mini(0x44, f.size()):
		var hi := int(f[i])
		var lo := int(f[i + 1])
		if hi == 0:
			break
		if hi < 0x80:
			s += char(hi)
			i += 1
			continue
		var code := (hi << 8) | lo
		if code == 0x8140:
			s += " "
		elif code >= 0x824F and code <= 0x8258:
			s += char(0x30 + code - 0x824F)          # 0..9
		elif code >= 0x8260 and code <= 0x8279:
			s += char(0x41 + code - 0x8260)          # A..Z
		elif code >= 0x8281 and code <= 0x829A:
			s += char(0x61 + code - 0x8281)          # a..z
		elif code == 0x8166:
			s += "'"
		elif code == 0x817C or code == 0x815D:
			s += "-"
		else:
			s += "?"
		i += 2
	return " ".join(s.split(" ", false))


# save_restore's fields, by name: each the bytes it puts back, and the blocks
# whole (the spells one byte a record).
# @orig game:0x8005ffd0 save_restore  status:verified -- the table tools/memcard.py holds, which the game's own save_restore writes byte for byte (534 566 of 534 566); the self-test holds this to it field by field (savecheck.json)
static func restore(buf: PackedByteArray) -> Dictionary:
	var out := {}
	for f in FIELDS:
		out[f[3]] = buf.slice(int(f[0]), int(f[0]) + int(f[1]))
	for b in BLOCKS:
		out[b[4]] = buf.slice(int(b[0]), int(b[0]) + int(b[1]))
	return out


# save_load_slot (slot): the slot's file -- bu00: and BASLUS-00255 and its
# digit -- opened, its 0x6000 bytes read, the sum of the 0x5c00 from +0x400
# held to the word at +0x200, and save_restore over +0x400; three tries.
# [0, save_restore's fields], or [1] when the file is not there or shorter,
# [2] when the sum is wrong -- what menu_load's box says (sub_80020e6c). The
# port's card is a file, which answers alike every time, so one try is the
# three; gp+0xac, the slot read, which nothing reads, is not kept.
# @orig game:0x8002860c save_load_slot  status:verified -- the name, the read, the sum and the answer; the BIOS's open and read are the port's card file's (saves); the game's own run whole over cards of any contents, out of the pause menu, the frames on the save's level after it: tools/worldframe.py --only load, 15 785 frames and 136 menus (framecheck.gd)
static func load_slot(slot: int, paths := []) -> Array:
	for s in saves(paths):
		if int(s["slot"]) != slot:
			continue
		var d: PackedByteArray = s["data"]
		if d.size() < FILE_SIZE:
			return [1]
		if not valid(d):
			return [2]
		return [0, restore(d.slice(DATA_AT))]
	return [1]


# A slot read off the card: save_restore's fields, or {} when load_slot
# answers otherwise.
# @port helper -- load_slot's fields alone, for the title's CONTINUE
static func read_slot(slot: int, paths := []) -> Dictionary:
	var r := load_slot(slot, paths)
	return r[1] if int(r[0]) == 0 else {}


# @port helper -- a little-endian number out of one of restore's fields
static func num(f: Dictionary, name: String, signed := false) -> int:
	var b: PackedByteArray = f[name]
	var v := 0
	for i in range(b.size() - 1, -1, -1):
		v = (v << 8) | int(b[i])
	if signed and b.size() < 8 and v & (1 << (8 * b.size() - 1)):
		v -= 1 << (8 * b.size())
	return v


# @port helper -- a run of halves out of one of restore's fields
static func halves(f: Dictionary, name: String) -> Array:
	var b: PackedByteArray = f[name]
	var out := []
	for i in range(0, b.size() - 1, 2):
		out.append(b.decode_u16(i))
	return out


# What save_restore's blocks are to the port: the level block and the level
# (its first byte, which save_restore copies to current_level and 0x8018fada),
# the story flags, every level's stream (KFLevelState) and from them each
# conversation's place (KFTalk); the player's own fields wait in `loaded`.
# @orig game:0x8005ffd0 save_restore  status:verified -- as save_load_slot, what a save would hold byte for byte once the level is in and the frames after; whole: into the port's own state the block and the level, the flags, the level states and the conversations, the map's seen bits (KFMap), seq_state (KFSeq), the minutes, the panel's styles, volumes and control scheme (KFGame, KFPad) and the four lists' cursors (KFGame); the player's fields are player.gd's (take_save); what nothing in the port reads -- 0x801b25fc, 0x801b2616, 0x801b2522, 0x801b2514, 0x801b24f1, objects_forced_present -- is kept in KFCard.kept as it came, for a save written to carry again
static func put(f: Dictionary) -> void:
	var blk: PackedByteArray = f["block"]
	KFGame.block = [int(blk[0]), int(blk[0]), int(blk[0]), int(blk[3]), int(blk[4])]
	KFGame.level = int(blk[0])
	if f.has("items_80080718"):
		KFGame.shop0 = (f["items_80080718"] as PackedByteArray).duplicate()
	if f.has("items_80081780"):
		KFGame.guide_require = (f["items_80081780"] as PackedByteArray).duplicate()
		if KFGame.guide_require.count(0) == 0x96:      # no save of the game's: one of the port's before 2026-12-26 (gathered), its tables never set
			KFGame.guide_require = PackedByteArray()
			KFGame.shop0 = PackedByteArray()
	var flags: PackedByteArray = f["flags"]
	KFTalk.flags = []
	for v in flags:
		KFTalk.flags.append(int(v))
	KFTalk.speaker = int(flags[KFTalk.SPEAKER_AT])
	KFLevelState.put(f["area"], f["index"])
	if f.has("map_seen") and (f["map_seen"] as PackedByteArray).size() == 32 * 20:
		KFMap.seen = (f["map_seen"] as PackedByteArray).duplicate()
	if f.has("seq_state"):
		KFSeq.put_state(f["seq_state"])
	KFGame.minutes = num(f, "minutes")
	var pan: PackedByteArray = f["panel"]   # 0x801b25db..e4
	KFGame.sound = [int(pan[0]), int(pan[1]), int(pan[6])]
	KFGame.display = [int(pan[2]), int(pan[3]), int(pan[4]), int(pan[5]), int(pan[9])]
	KFPad.action_type = int(pan[7])        # 0x801b25e2, the control scheme
	KFPad.move_type = int(pan[8])          # 0x801b25e3
	KFGame.cursors = (f["c22c"] as PackedByteArray).duplicate()   # gp+0x18..0x1b
	kept = {}
	for n in KEPT:
		kept[n] = (f[n] as PackedByteArray).duplicate()
	kept["forced"] = (f["timers"] as PackedByteArray).slice(22, 24)   # 0x801b2574
	KFTalk.states = {}
	for lv in KFLevelState.LEVELS:
		var d := KFLevelState.decoded(lv)
		for t in d.get("talks", []):
			KFTalk.states["%d/%d" % [lv, int(t[0])]] = {"pc": int(t[1]), "retry": int(t[2])}
	loaded = f


# save_serialise: each field and block into `buf` where save_restore takes it
# from -- the inverse of restore, field by field; the spells a byte a record.
# What `f` does not have is left as `buf` has it, and the gaps between them
# too (save_write_slot zeroes the buffer first).
# @orig game:0x8005f7bc save_serialise  status:verified -- the game's own over every snapshot's RAM and strewn copies, every byte of the 0x5c00 it writes (tools/against.py)
static func serialise(f: Dictionary, buf: PackedByteArray) -> PackedByteArray:
	for x in FIELDS:
		if f.has(x[3]):
			var b: PackedByteArray = f[x[3]]
			for i in mini(int(x[1]), b.size()):
				buf[int(x[0]) + i] = b[i]
	for x in BLOCKS:
		if f.has(x[4]):
			var b: PackedByteArray = f[x[4]]
			for i in mini(int(x[1]), b.size()):
				buf[int(x[0]) + i] = b[i]
	return buf


const HEAD_SIZE := 0x280          # save_write_slot's header, laid over the front
const HEAD_TITLE := 0x40           # savehead.bin: the title first, to its NUL
const ICON := 0x20 + 3 * 0x80      # ...then a slot's palette and three frames, for slots 0..15
# The bytes of the header the game leaves as its stack had them -- the title
# field's last and the 28 after it, and all after the sum -- which nothing
# reads back: zeroes here.
const STACK_LEFT := [[0x43, 0x60], [0x204, 0x280]]
static var head := PackedByteArray()
# The port's own card, which it writes: a file of the console's card format;
# the checks point it elsewhere for their runs.
static var port_card := "user://card1.mcd"


# @port data -- savehead.bin: the title as 0x80081828 has it and each slot's icon out of entry 96's VRAM (tools/memcard.py export_head)
static func load_head() -> PackedByteArray:
	if head.is_empty() and FileAccess.file_exists("res://savehead.bin"):
		head = FileAccess.get_file_as_bytes("res://savehead.bin")
	return head


# sub_80028b70: the numbers put into the title, each a full-width digit
# (0x82, 0x4f + the digit) -- the slot's at the title's character 15, the
# experience's from character 25 leftwards, as many as it has and six at
# most, the level's from character 30, two at most. The experience is a
# signed word, divided as the multiply by 0x66666667 divides, towards 0.
# @orig game:0x80028b70 sub_80028b70  status:verified -- every save on the cards' title, written again from its own experience and level (selftest saves:)
static func put_numbers(h: PackedByteArray, slot: int, exp: int, level: int) -> void:
	h[0x22] = 0x82
	h[0x23] = (slot + 0x4F) & 0xFF
	var v := exp
	for i in 6:
		var at := 4 + (0x19 - i) * 2
		h[at] = 0x82
		var q := v / 10
		h[at + 1] = (v - q * 10 + 0x4F) & 0xFF
		v = q
		if v == 0:
			break
	var l := level & 0xFF
	for i in 2:
		var at := 4 + (0x1E - i) * 2
		h[at] = 0x82
		h[at + 1] = (l % 10 + 0x4F) & 0xFF
		l = l / 10
		if l == 0:
			break


# save_write_slot's header: "SC", 0x13 -- an icon of three frames -- and 3,
# the blocks; the title copied from 0x80081828 into +4, sub_80028b70's
# numbers in it; the slot's palette at +0x60 and its frames at +0x80, +0x100
# and +0x180, as StoreImage reads them from VRAM (0x50, 0x1ec + slot; 0x324,
# 0x328, 0x32c at 0x120 + 16 * slot), where entry 96 put them at game start;
# the sum at +0x200. Empty when savehead.bin is not there.
# @orig game:0x800288d4 save_write_slot+0x184  status:verified -- every save on the cards' header, written again but for the writer's stack (STACK_LEFT; selftest saves:)
static func header(slot: int, exp: int, level: int, sum: int) -> PackedByteArray:
	var src := load_head()
	var h := PackedByteArray()
	if src.size() < HEAD_TITLE + 16 * ICON:
		return h
	h.resize(HEAD_SIZE)
	h[0] = 0x53
	h[1] = 0x43
	h[2] = 0x13
	h[3] = 3
	for i in HEAD_TITLE - 1:
		h[4 + i] = src[i]
	put_numbers(h, slot, exp, level)
	var icon := HEAD_TITLE + (slot & 0xF) * ICON
	for i in ICON:
		h[0x60 + i] = src[icon + i]
	h.encode_u32(SUM_AT, sum & 0xFFFFFFFF)
	return h


# The file save_write_slot writes for slot `slot` out of save_restore's
# fields `f`: 0x6000 bytes zeroed, save_serialise into +0x400, save_checksum
# of that into the header's +0x200, the header over the front. Empty when
# there is no header to write it with.
# @orig game:0x80028750 save_write_slot  status:verified -- whole: the file zeroed, serialised, summed, the header over it; the card (write_slot) and the slot it settles on are put_file's; the file on the card byte for byte but the header's STACK_LEFT, as write_card
static func file(f: Dictionary, slot: int) -> PackedByteArray:
	var buf := PackedByteArray()
	buf.resize(SUMMED)
	serialise(f, buf)
	var out := PackedByteArray()
	out.resize(FILE_SIZE)
	for i in SUMMED:
		out[DATA_AT + i] = buf[i]
	var h := header(slot, num(f, "exp", true), num(f, "level"), checksum(out))
	if h.is_empty():
		return PackedByteArray()
	for i in HEAD_SIZE:
		out[i] = h[i]
	return out


# @port helper -- a number as `n` little-endian bytes
static func le(v: int, n: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(n)
	for i in n:
		b[i] = (v >> (8 * i)) & 0xFF
	return b


# @port helper -- halves as little-endian bytes
static func le_halves(a: Array) -> PackedByteArray:
	var b := PackedByteArray()
	for v in a:
		b.append_array(le(int(v), 2))
	return b


# What save_serialise reads, out of the port: the level block, the story
# flags, every level's state (KFLevelState), the talkers' lines (KFSeq), the
# map's seen bits (KFMap), the two 150-byte tables, the minutes, the panel's
# styles and volumes and the control scheme, the four lists' cursors, the
# player's own (player.gd save_fields) and what the port keeps of a save
# without reading it (kept).
# @port helper -- the port's state into save_restore's fields, for serialise
static func gathered(p: Node) -> Dictionary:
	var f: Dictionary = p.save_fields()
	var blk := PackedByteArray()
	for i in 5:
		blk.append(int(KFGame.block[i]) if i < KFGame.block.size() else 0)
	f["block"] = blk
	var fl := PackedByteArray()
	fl.resize(0x100)
	for i in mini(KFTalk.flags.size(), 0x100):
		fl[i] = int(KFTalk.flags[i])
	fl[KFTalk.SPEAKER_AT] = KFTalk.speaker & 0xFF
	f["flags"] = fl
	KFLevelState.flush()
	f["area"] = KFLevelState.area()
	f["index"] = KFLevelState.index()
	f["seq_state"] = KFSeq.state()
	if KFMap.seen.size() == 32 * 20:
		f["map_seen"] = KFMap.seen.duplicate()
	KFMenu.disc_tables()                   # until 2026-12-26 zeroes, when neither had been asked for yet
	if KFGame.guide_require.size() == 0x96:
		f["items_80081780"] = KFGame.guide_require.duplicate()
	if KFGame.shop0.size() == 0x96:
		f["items_80080718"] = KFGame.shop0.duplicate()
	f["minutes"] = le(KFGame.minutes, 4)
	f["panel"] = PackedByteArray([int(KFGame.sound[0]), int(KFGame.sound[1]), int(KFGame.display[0]),
		int(KFGame.display[1]), int(KFGame.display[2]), int(KFGame.display[3]), int(KFGame.sound[2]),
		KFPad.action_type, KFPad.move_type, int(KFGame.display[4])])
	f["c22c"] = KFGame.cursors.duplicate()
	return f


# @port helper -- a field the port keeps without reading it: the last save's, or a new game's zeroes
static func kept_bytes(name: String, n: int) -> PackedByteArray:
	if kept.has(name) and (kept[name] as PackedByteArray).size() == n:
		return (kept[name] as PackedByteArray).duplicate()
	return le(0, n)
