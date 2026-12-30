class_name KFDocument
extends Control
# What the player reads: an inscription, a plaque, a gravestone.
#
# object_interact's .L38 (classes 0x0d and 0x14) calls load_entry (0x800441d4)
# with ITEM.T entry 0x96 + the object's u16 at +0x38. That loads the entry's
# TIMs into a cleared 4-bit page at VRAM (960, 256) -- the words sit where each
# TIM says -- keeps the screen as it is, and runs load_wait_screen
# (0x80043bb8), its own frames:
#
#   each frame   the kept screen, darkened to 0x80 - s2 / 2; over it the page's
#                256 x 208 at (32, 32), twice: subtracted one texel down and to
#                the right, then added, both at s2 -- the words and a shadow
#   s2           0 up by 0xc a frame while it is 1..0x77: ten frames to 0x6c.
#                The pad is read after each: up first, then a press ends it
#   then         if no press came: wait for one, the pad up first, drawing
#                nothing; and fade out from 0x50, or from where the press
#                caught it, by 0xc a frame: seven frames from 0x50
#
# A frame is a vertical blank (frame_end_3d's VSync(0), and no frame_limit): a
# page is up in a sixth of a second and gone in an eighth. Until 2026-12-27 the
# port took render_frame's four blanks to each.
#
# The world stands still meanwhile (KFGame.modal); godot/loot.gd starts it.
# tools/readables.py is the same in Python, and writes the pages, read/N.png.
# Beside the emulator godot/ghost.gd lays the game's own page in instead
# (follow). The node comes after the panel, the banner and the compass
# (tools/level3d.py), so the darkening falls on them as on the kept screen.
#
# @exe game

const FADE := 0xC
const OUT_FROM := 0x50
const AT := Vector2(32, 32)
const SCREEN_W := 320.0
const SCREEN_H := 240.0
const FRAME_HZ := 60.0

var phase := 0                     # 0 shut, 1 fading in, 2 waiting, 3 fading out, LAST its last frame on the screen
var s2 := 0
var armed := -1                    # load_wait_screen's local: -1, then -2 once the pad is up
var shown := -1                    # the s2 of the frame on screen
# The word that last said how it was shut: with USE in it load_entry puts USE
# into `buttons` (0x801b265c), else takes it out, and script_interpreter asks
# there whether the next line follows. The press the wait meets says so, one
# that cuts a fade short, and a button still down as a fade ends.
var closed_by := 0
var down := 0                      # the pad as the fade under way last read it
var page: Texture2D
var dim: ColorRect
var words := []                    # [subtract, add]
var acc := 0.0
var reading := 0                   # the vertical blanks its read still takes, nothing drawn yet
var put_up := false                # a fade's frame stands, and the look at the pad a blank after it is to come
var gone := Callable()             # told in the blank the page goes: loot.gd, whose turn of it is over by then
# Beside the emulator (follow): the game's page, as load_entry was handed it,
# and nothing of this file's own frames running.
var followed := false
var followed_at := Vector2i(-1, -1)  # (archive, entry)

const LAST := 5                    # phase: drawn, and up until the frame after takes its place
const FOLLOWED := 4                # phase: the game's frames, laid in by follow


# @port engine -- the darkening and the two passes of the page, as nodes
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.visible = false
	add_child(dim)
	for mode in [CanvasItemMaterial.BLEND_MODE_SUB, CanvasItemMaterial.BLEND_MODE_ADD]:
		var r := TextureRect.new()
		r.stretch_mode = TextureRect.STRETCH_SCALE
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var m := CanvasItemMaterial.new()
		m.blend_mode = mode
		r.material = m
		r.visible = false
		add_child(r)
		words.append(r)


# load_entry's start: the page, and load_wait_screen(0, 0xc). A sign's page is
# ITEM.T 0x96 + n, read/N.png; a conversation's line TALK.T n, talk/N.png.
# @orig game:0x800441d4 load_entry  status:verified -- whole: the page's frames, the words read and the buttons left, tools/readables.py game, 60 of 60 pages of the game's own load_entry run whole over pad words, the self-test this to it, and inside the whole loop's frames (tools/worldframe.py); the page comes ready-made from tools/readables.py (read/N.png, talk/N.png) rather than through VRAM, and load_wait_screen is the port's document node
func open(n: int) -> bool:
	return open_entry(6, 0x96 + n)


# The page tools/readables.py or tools/talk.py wrote for what load_entry is
# handed: archive 6, ITEM.T, from entry 0x96 on (the signs, use_item's
# pictures and area names); archive 7, TALK.T, a conversation's lines. "" for
# any other.
# @port helper -- load_entry's (archive, entry) as the port's page
static func page_path(archive: int, entry: int) -> String:
	if archive == 6 and entry >= 0x96:
		return "res://read/%d.png" % (entry - 0x96)
	if archive == 7:
		return "res://talk/%d.png" % entry
	return ""


# The page the game beside the emulator shows (godot/ghost.gd, kfrec.lua
# page_arm): load_entry's archive and entry, at the s2 load_wait_screen draws
# this frame -- through _show, as the port's own. Archive -1 puts it away. A
# page the port has none of still darkens the screen, as the game's does.
# @port check -- the game's shown entry laid over the port's world
func follow(archive: int, entry: int, at: int) -> void:
	if archive < 0:
		if followed:
			followed = false
			followed_at = Vector2i(-1, -1)
			phase = 0
			shown = -1
			_show()
		return
	var key := Vector2i(archive, entry)
	if key != followed_at:
		followed_at = key
		var path := page_path(archive, entry)
		page = load(path) if path != "" and ResourceLoader.exists(path) else null
		for r in words:
			(r as TextureRect).texture = _cut(page)
		if page == null:
			KFInfo.note("page: archive %d entry %d, which the port has no page for" % [archive, entry])
	followed = true
	phase = FOLLOWED
	shown = at
	_show()


# The entry is read first, the picture standing (disc.gd takes); `after` is the
# four blanks a render_frame just drawn stands before the call.
# @port helper -- load_entry on a page tools/readables.py or tools/talk.py wrote
func open_entry(archive: int, entry: int, after := 0) -> bool:
	var path := page_path(archive, entry)
	if path == "" or not ResourceLoader.exists(path):
		return false
	show_page(load(path))
	var n := KFDisc.takes(archive, entry)
	reading = n + after if n > 0 else 0
	return true


# @port helper -- load_entry's start on the page itself
func show_page(t: Texture2D) -> void:
	page = t
	for r in words:
		(r as TextureRect).texture = _cut(page)
	phase = 1
	s2 = 0
	armed = -1
	shown = -1
	closed_by = 0
	down = 0
	reading = 0
	put_up = false


# The page as its quads take it: u 0 to 0xff across 256 pixels, a texel less
# than there are, so one in the middle is twice as wide.
# @port helper -- the page's texture less its last column
static func _cut(t: Texture2D) -> Texture2D:
	if t == null:
		return null
	var c := AtlasTexture.new()
	c.atlas = t
	c.region = Rect2(0, 0, t.get_width() - 1, t.get_height())
	return c


# @port helper -- still up
func is_open() -> bool:
	return phase != 0


# One step of load_entry: a frame of load_wait_screen, drawn and then the pad
# looked at, or a look of the wait between them. `pad` is the pad's word; true
# when it was looked at.
# @orig game:0x80043bb8 load_wait_screen  status:verified -- the fade, the pad and what the last word leaves of USE: tools/readables.py game, 60 of 60 pages of the game's own load_entry run whole over pad words, the self-test this to it
# @orig game:0x800442c8 load_entry+0xf4  status:verified -- the wait between the fades: the same 60 pages
func step(pad: int) -> bool:
	match phase:
		1, 3:
			shown = s2
			s2 += FADE if phase == 1 else -FADE
			if s2 - 1 < 0 or s2 - 1 >= 0x77:
				phase = LAST if phase == 3 else 2
				if down != 0:           # 0x80044134: still down
					closed_by = down
				return false
			down = pad
			if armed == -1:
				if pad == 0:
					armed = -2
			elif pad != 0:              # 0x800440cc: cut short
				closed_by = pad
				if phase == 1:          # a press while it fades in: out from here
					phase = 3
					armed = -1
					down = 0
				else:
					phase = LAST
			return true
		2:
			if armed == -1:
				if pad == 0:
					armed = -2
			elif pad != 0:
				closed_by = pad
				s2 = OUT_FROM
				phase = 3
				armed = -1
				down = 0
			return true
		LAST:
			phase = 0
	return false


# @port helper -- whether the next step draws a frame
func draws() -> bool:
	return phase == 1 or phase == 3


# load_wait_screen's frames and load_entry's wait, by the vertical blank. A
# frame is drawn, its blank waited for and the pad looked at, and the next is
# drawn in that same blank: so is the first one out, in the blank of the press,
# and the frame the page held goes on in the blank after its last. Until
# 2026-12-30 the look was in the frame's own blank, and a page took two more to go.
# @port engine -- step() by the blank, the look a blank after the frame it is of
func _process(dt: float) -> void:
	if phase == 0 or followed:
		_show()
		return
	acc = minf(acc + dt, 0.25)
	while acc >= 1.0 / FRAME_HZ and phase != 0:
		acc -= 1.0 / FRAME_HZ
		if reading > 0:
			reading -= 1
			continue
		if put_up:
			put_up = false
			step(KFPad.now)
			if phase == LAST:
				step(0)
		if phase == 2:
			step(KFPad.now)
		if draws():
			shown = s2
			put_up = true
	_show()
	if phase == 0 and gone.is_valid() and can_process():      # not in the checks that run the nodes themselves
		gone.call()


# What one frame of load_wait_screen puts on the screen at s2: the scene at
# 0x80 - s2 / 2, the shadow and the words at s2.
# @orig game:0x80043bb8 load_wait_screen  status:verified -- the four primitives: two of the kept screen, the page subtracted at (33, 33) and added at (32, 32), its u 0 to 0xff; every frame's quads of tools/readables.py game, 60 of 60 pages of the game's own load_entry run whole over pad words, the self-test this to it
func _show() -> void:
	_lay(get_viewport_rect().size if is_inside_tree() else Vector2(SCREEN_W, SCREEN_H))


# @port helper -- _show on a view of size `vs`
func _lay(vs: Vector2) -> void:
	var up := phase != 0 and shown >= 0
	dim.visible = up
	for r in words:
		(r as TextureRect).visible = up and page != null
	if not up:
		return
	var k := vs.y / SCREEN_H
	var left := (vs.x - SCREEN_W * k) * 0.5
	dim.position = Vector2.ZERO
	dim.size = vs
	var s4 := 0x80 - (shown >> 1)       # of the kept screen, over all of it
	dim.color = Color(0, 0, 0, 1.0 - float(s4) / 128.0)
	var c := float(shown) / 128.0
	if page == null:
		return
	for i in 2:
		var r: TextureRect = words[i]
		var at := AT + (Vector2.ONE if i == 0 else Vector2.ZERO)
		r.position = Vector2(left, 0) + at * k
		r.size = Vector2(page.get_width(), page.get_height()) * k
		r.modulate = Color(c, c, c, 1.0)
