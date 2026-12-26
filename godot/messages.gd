class_name KFMessages
extends Control
# The banners along the bottom of the screen: "Locked", "Empty", "Can't Carry
# Any More", and so on.
#
# `announce` (0x80041eec) puts a code under 0xf0 into a ring of eight bytes at
# 0x801aeaed, at 0x801aeaf6, unless that place is still taken; for 0x19, the
# gold, the amount goes beside it at 0x801aead8. `message_tick` (0x80041f9c),
# which `render_frame` calls every frame -- object_give's own frames too --
# shows them one at a time, a state at 0x801aeaf7:
#
#   0  the next code (0x801aeaf5) is not 0xff: state 1, 15 frames to hold, the
#      brightness 0; its picture into sprite 0 -- u = 128 * (code / 18),
#      v = 14 * (code % 18), a 127 x 14 piece of the page at (640, 256) -- or,
#      for the gold, the word "Gold" into sprite 1 and the amount, four digits
#      right-aligned and blank-filled, into sprites 2 to 5
#   1  the brightness (0x801aeaf9) up by 0x14 until it reaches 0x64
#   2  the hold down by 1 to 0
#   3  the brightness down by 0x14 to 0; then the code is cleared, and the next
#      too while it is the same one -- except the gold -- and state 0
#
# `message_draw` (0x80041d9c) draws the six sprites at 0x80081928 that are on: bit 1 of a
# record's +0 as an additive SPRT, bit 2 as a subtractive one, both coloured
# by the brightness, and bit 4 as a subtractive one at a quarter of it. Every
# texel of the page has STP set, so both blend, and the subtraction goes in
# second -- drawn first, the ordering table being a stack: what is left is
# the brighter of the scene and the text.
#
# tools/hud.py writes the page (msgpage.png) and the six records
# (messages.json) out of GAME.EXE.
#
# @exe game

const RING := 8
const EMPTY := 0xFF
const GOLD := 0x19
const HOLD := 0xF
const FADE := 0x14
const FULL := 0x64
const PER_COLUMN := 18
const LINE := 14
const DIGIT_ROW := 238             # the digits' strip, v
const SCREEN_W := 320.0
const SCREEN_H := 240.0

static var ring := PackedInt32Array([EMPTY, EMPTY, EMPTY, EMPTY, EMPTY, EMPTY, EMPTY, EMPTY])
static var amounts := PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0])
static var put := 0                # 0x801aeaf6
static var take := 0               # 0x801aeaf5
static var state := 0              # 0x801aeaf7
static var hold := 0               # 0x801aeaf8
static var bright := 0             # 0x801aeaf9
static var on := PackedInt32Array([0, 0, 0, 0, 0, 0])   # each sprite's +0
static var uv := [Vector2i(), Vector2i(), Vector2i(), Vector2i(), Vector2i(), Vector2i()]

static var followed := false      # the game's banner laid in this frame (ghost.gd)

var sprites := []                  # messages.json: the six records
var rects := []                    # per sprite: [subtract, add] TextureRects
var page: Texture2D


# The banners as a game starts: nothing queued, the machine at rest, and the
# six sprites' +0 as GAME.EXE's own data has them, off. sub_80035394 does
# the ring, the state and the two places in it, among the display's setting
# up, which is Godot's. The port's ring lives the whole run, so until
# 2026-12-25 a banner still queued as a game was quit came up in the next.
# @orig game:0x80035598 sub_80035394+0x204  status:verified -- the message ring, its two places and its state: tools/routines.py game_start_cases, 20 of 20 runs of the game's own over a ring strewn; the self-test this to it. The zone's view byte and sky_on are objplace.gd's and sky.gd's, the props' clock props.gd's; the display, the GTE and the buffers are the engine's
static func reset() -> void:
	state = 0
	put = 0
	take = 0
	ring.fill(EMPTY)
	on.fill(0)


# A banner asked for: under 0xf0 (as a signed word), into the ring's slot at
# the put index if that is empty -- the code as a byte, gold's amount as a
# halfword beside it -- and the index on, mod 8.
# @orig game:0x80041eec announce  status:verified -- tools/routines.py announce_cases, 400 of 400 calls of the game's own over a strewn ring, put index and amounts and the code and value handed it, codes under 0 and past a byte and values past a halfword among them; the self-test
static func announce(code: int, value := 0) -> void:
	if code >= 0xF0 or ring[put] != EMPTY:
		return
	ring[put] = code & 0xFF
	if code == GOLD:
		amounts[put] = value & 0xFFFF
	put = (put + 1) & 7
	KFInfo.note("banner: %d%s" % [code, (" (%d)" % value) if code == GOLD else ""])


# sprite_digit (0x80041f8c): a digit's glyph on the message page's strip,
# u = digit << 3 as the sprite's byte +2 -- the digit taken as a byte.
# @orig game:0x80041f8c sprite_digit  status:verified 256/256 -- tools/routines.py, the game's own for every byte; the self-test this to it
static func sprite_digit(d: int) -> int:
	return ((d & 0xFF) << 3) & 0xFF


# @orig game:0x80041f9c message_tick  status:verified -- tools/routines.py message_cases, 600 of 600 calls of the game's own over strewn states, rings and sprites, the state, the ring and the six sprites' +0, u and v after; the self-test
static func tick() -> void:
	match state:
		0:
			var code := ring[take]
			if code == EMPTY:
				return
			state = 1
			hold = HOLD
			bright = 0
			if code == GOLD:
				on = PackedInt32Array([0, 3, 3, 3, 3, 3])
				uv[1] = Vector2i(0x80, 0x62)
				var d: Array = KFMenu.number_digits(int(amounts[take]), 4, 0, 0)
				for k in 4:                # sprite 2 the ones, 5 the thousands
					uv[2 + k] = Vector2i(sprite_digit(int(d[3 - k])), DIGIT_ROW)
			else:
				on = PackedInt32Array([3, 0, 0, 0, 0, 0])
				uv[0] = Vector2i((code / PER_COLUMN) << 7, (code % PER_COLUMN) * LINE)
		1:
			bright = (bright + FADE) & 0xFF
			if bright >= FULL:
				state = 2
		2:
			hold = (hold - 1) & 0xFF
			if hold == 0:
				state = 3
		3:
			bright = (bright - FADE) & 0xFF
			if bright != 0:
				return
			var code := ring[take]
			on = PackedInt32Array([code, code, code, code, code, code])
			while true:
				ring[take] = EMPTY
				take = (take + 1) & 7
				if ring[take] != code or code == GOLD:
					break
			state = 0


# @port data -- the page and the six records, and three rects for each: subtract, add and the quarter subtract
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if not FileAccess.file_exists("res://messages.json"):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://messages.json"))
	if typeof(d) != TYPE_DICTIONARY:
		return
	page = load("res://" + str(d["png"]))
	if page == null:
		return
	sprites = d["sprites"]
	for _s in sprites:
		var pair := []
		for mode in [CanvasItemMaterial.BLEND_MODE_SUB, CanvasItemMaterial.BLEND_MODE_ADD,
				CanvasItemMaterial.BLEND_MODE_SUB]:
			var r := TextureRect.new()
			var at := AtlasTexture.new()
			at.atlas = page
			r.texture = at
			r.stretch_mode = TextureRect.STRETCH_SCALE
			r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			r.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var m := CanvasItemMaterial.new()
			m.blend_mode = mode
			r.material = m
			r.visible = false
			pair.append(r)
		rects.append(pair)
	# one depth for them all, so the last filed is drawn first: the sprites from
	# the last, and of one the quarter, the subtracting, the adding
	for i in range(rects.size() - 1, -1, -1):
		for j in [2, 0, 1]:
			add_child(rects[i][j])


# @port engine -- the banner shown every rendered frame; message_tick is render_step's, beside the emulator the game's own banner instead
func _process(_dt: float) -> void:
	if not (KFGame.follow and followed):
		followed = false
	_show()


# message_tick a game frame, as player.gd's render_frame calls it -- in the
# frames a routine holds too (render_frame_bare) -- but not beside the
# emulator, whose banner is laid in.
# @port engine -- message_tick a game frame
static func render_step() -> void:
	if KFGame.follow and followed:
		return
	tick()


# Beside the emulator (ghost.gd, kfrec.lua's m=): what message_draw will draw
# this frame, as the game's message_tick left it -- the brightness and each
# sprite's +0, u and v -- in place of the port's own ring, which nothing feeds
# while the port's objects stand still.
# @port check -- the game's banner laid over the port's
static func follow(rows: Array) -> void:
	followed = true
	bright = int(rows[0][0])
	for i in 6:
		var r: Array = rows[1 + i]
		on[i] = int(r[0])
		uv[i] = Vector2i(int(r[1]), int(r[2]))


# What message_draw draws: each sprite that is on, its blends coloured by the
# brightness (0x80 leaves a texel as it is), the quarter one with the
# brightness over four. On level 10 hud_sprite puts a subtracting sprite a
# pixel right and down (0x80041b80): the dark of the letters is a shadow
# there. The game's 320 x 240 screen is centred in the port's window, scaled
# to its height.
# @orig game:0x80041ad4 hud_sprite  status:verified -- a banner's sprite with message_draw's packets, level 10's shadow among them
# @orig game:0x80041d9c message_draw  status:verified -- every packet of a banner off the game's own render_frame, and which is drawn first (tools/worldframe.py, framecheck.gd _flat: 32384 of 32384 frames over 28 levels); bits 1, 2 and 4 of +0: bit 1 additive, bit 2 subtractive, bit 4 subtractive at a quarter of the brightness (its colour bytes bright >> 2); the blend in Godot's materials, the ordering subtract first
func _show() -> void:
	if rects.is_empty():
		return
	var vs := get_viewport_rect().size
	var k := vs.y / SCREEN_H
	var left := (vs.x - SCREEN_W * k) * 0.5
	for i in rects.size():
		var s: Dictionary = sprites[i]
		var region := Rect2(uv[i].x, uv[i].y, int(s["w"]), int(s["h"]))
		for j in 3:
			var r: TextureRect = rects[i][j]
			var amount := (bright >> 2) if j == 2 else bright
			r.visible = amount != 0 and (on[i] & int([2, 1, 4][j])) != 0
			if not r.visible:
				continue
			var c := float(amount) / 128.0
			(r.texture as AtlasTexture).region = region
			var off := 1 if j != 1 and KFGame.current_level() == 10 else 0
			r.position = Vector2(left + (int(s["x"]) + off) * k, (int(s["y"]) + off) * k)
			r.size = Vector2(int(s["w"]), int(s["h"])) * k
			r.modulate = Color(c, c, c, 1.0)
