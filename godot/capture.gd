class_name KFCapture
extends CanvasLayer
# screen_capture (0x8003daec), which opcode 0xe8 calls on either side of a
# teleport (KFTeleports.arm: dir 1 before the player is moved, -1 after):
# the frame last drawn kept -- StoreImage puts aside what VRAM holds at
# (320, 0), MoveImage copies the drawn buffer there -- and drawn back over
# the screen for 32 frames as two POLY_FT4s, the kept frame's columns 0 to
# 191 out of page 0x105 and 192 to 319 out of 0x108, under a colour that
# steps by 3 a frame (dir 0 or more) or by -4 (under 0). The outer corners
# move 4 across and 3 down a frame times dir and the seam at column 192
# stays, so with dir 1 the frame swells and whitens (to 224 of 128) and
# with -1 it shrinks and goes black. Both draw areas' isbg is 0 meanwhile:
# nothing is cleared, a texel of 0x0000 is not drawn, and what each buffer
# held two frames before shows through and around. A frame is one vertical
# blank (frame_end_3d's VSync(0), and no frame_limit), so the 32 take about
# half a second with nothing else going on; the second call keeps the last
# frame the first drew, the world having been drawn not once between them.
# Then LoadImage puts VRAM back, and the next frame_end_3d shows the last.
#
# Here the game's two buffers at VRAM (0, 0) and (0, 240) are two Images of
# 320 by 240, drawn into in turn, the screen showing the one drawn the frame
# before (disp_env[i] shows the buffer draw_env[i] does not draw); the kept
# frame is the port's last rendered frame brought down to 320 by 240.
#
# @exe game

const FRAMES := 0x20                  # 0x20($sp), the loop's count
const SEAM := 0xC0                    # the first page's columns; the second's 0x80 go from there
const PAGES := [0x105, 0x108]         # GetTPage(2, 0, 0x140, 0) and (2, 0, 0x200, 0), as the game computes them
const GREY := [0x80, 0x80, 0x80]      # 0x8009c304, the colour 0xe8 hands it
const SIZE := Vector2i(0x140, 0xF0)   # the RECT at 0x8009c2d0: the kept frame at VRAM (0x140, 0)
const RATE := 60.0                    # a vertical blank a frame

var dirs := []                        # the calls still to come, by their dir
var packets := []                     # the frames of the call drawing
var kept: Image = null                # the frame kept, alpha 0 where its texel is 0x0000
var bufs := []                        # the two buffers
var texs := []
var drawn := 0                        # the buffer drawn last
var acc := 0.0
var last := false                     # the last frame on the screen, a frame to go
var view: TextureRect


# @port engine -- the layer the frames are shown on, over the panel and everything else
func _ready() -> void:
	layer = 100
	view = TextureRect.new()
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_SCALE
	view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(view)
	visible = false


# The calls one frame of object_interpreter's makes, by their dir, played in
# turn: the frame the port drew last kept and on the screen at once, both
# buffers holding it, and the world held (KFGame.modal) until the last.
# @port engine -- screen_capture's calls (game:0x8003daec): the frame kept, the world held
func play(calls: Array) -> void:
	if calls.is_empty():
		return
	dirs.append_array(calls)
	if visible:
		return
	var img := _screen(get_viewport())
	bufs = [img, img.duplicate()]
	texs = [ImageTexture.create_from_image(bufs[0]), ImageTexture.create_from_image(bufs[1])]
	drawn = 0
	acc = 0.0
	last = false
	view.texture = texs[0]
	visible = true
	KFGame.modal = true


# The frames screen_capture fills, each two POLY_FT4s as [r, g, b, code, x0,
# y0, x1, y1, x2, y2, x3, y3, u0, v0, u1, v1, u2, v2, u3, v3, clut, page]:
# the colour stepped before each frame, w and h after it, the corners at
# 0x140 - w and w across, 0xf0 - h and h down, each a halfword.
# @port engine -- screen_capture's packets (game:0x8003daec .L1 to .L4), held to the game's own: tools/routines.py, 40 of 40 runs, every field of both packets of all 32 frames; the self-test this to it
static func frames(rgb: Array, w: int, h: int, dir: int) -> Array:
	var out := []
	var c := [int(rgb[0]), int(rgb[1]), int(rgb[2])]
	var d := -4 if _s32(dir) < 0 else 3
	var cw := _s32(w)
	var ch := _s32(h)
	for k in FRAMES:
		for i in 3:
			c[i] += d
		var col := [c[0] & 0xFF, c[1] & 0xFF, c[2] & 0xFF, 0x2C]
		var top := _s16(0xF0 - ch)
		var foot := _s16(ch)
		var left := _s16(0x140 - cw)
		var right := _s16(cw)
		out.append([col + [left, top, SEAM, top, left, foot, SEAM, foot,
				0, 0, SEAM, 0, 0, 0xF0, SEAM, 0xF0, 0, PAGES[0]],
			col + [SEAM, top, right, top, SEAM, foot, right, foot,
				0, 0, 0x80, 0, 0, 0xF0, 0x80, 0xF0, 0, PAGES[1]]])
		cw = _s32(cw + _s32(dir) * 4)
		ch = _s32(ch + _s32(dir) * 3)
	return out


# A frame of the game's a vertical blank, the calls one after another; the
# last frame drawn on the screen a frame more, then the world's again.
# @port engine -- screen_capture's frames at the vertical blank's rate
func _process(dt: float) -> void:
	if not visible:
		return
	acc = minf(acc + dt, 0.1)
	while acc >= 1.0 / RATE:
		acc -= 1.0 / RATE
		if last:
			_finish()
			return
		if packets.is_empty():
			if dirs.is_empty():
				view.texture = texs[drawn]
				last = true
				continue
			_begin(_s32(int(dirs.pop_front())))
		_frame(packets.pop_front())


# A call's start: the frame kept is the buffer drawn last (the world's, or
# the call before's last), its texels that come to 0x0000 in 15 bits not to
# be drawn.
# @port engine -- StoreImage and MoveImage's kept frame, and the call's packets
func _begin(dir: int) -> void:
	kept = _keep(bufs[drawn])
	packets = frames(GREY, SIZE.x, SIZE.y, dir)


# One frame: the other buffer drawn into, not cleared, and the one drawn the
# frame before on the screen.
# @port engine -- frame_begin_3d to frame_end_3d of one of screen_capture's frames
func _frame(fr: Array) -> void:
	drawn = 1 - drawn
	var buf: Image = bufs[drawn]
	for q in fr:
		_quad(buf, q)
	(texs[drawn] as ImageTexture).update(buf)
	view.texture = texs[1 - drawn]


# A POLY_FT4 of the kept frame: its page's columns from u0 to u1 and rows
# v0 to v2, stretched over the corners, clipped to the screen, under the
# colour -- 0x80 the texel as it is, 0xe0 three quarters again, held to
# white -- and not drawn where the texel is 0x0000. The three colours are
# one in every call the game makes, so the first stands for all three.
# @port engine -- the GPU's textured quad, as Image's resize, adjust_bcs and blit_rect_mask
func _quad(buf: Image, q: Array) -> void:
	var x0 := int(q[4])
	var y0 := int(q[5])
	var w := int(q[6]) - x0
	var h := int(q[9]) - y0
	if w <= 0 or h <= 0:
		return
	var col := (int(q[21]) & 0xF) * 64 - 0x140 + int(q[12])
	var part := kept.get_region(Rect2i(col, int(q[13]), int(q[14]) - int(q[12]),
		int(q[17]) - int(q[13])))
	part.resize(w, h, Image.INTERPOLATE_NEAREST)
	if int(q[0]) != 0x80:
		part.adjust_bcs(int(q[0]) / 128.0, 1.0, 1.0)
	var vis := Rect2i(x0, y0, w, h).intersection(Rect2i(Vector2i.ZERO, SIZE))
	if vis.has_area():
		buf.blit_rect_mask(part, part, Rect2i(vis.position - Vector2i(x0, y0), vis.size),
			vis.position)


# The calls over: LoadImage's VRAM is Godot's; the layer goes and the world
# goes on.
# @port engine -- screen_capture's end: the world let go
func _finish() -> void:
	visible = false
	packets = []
	dirs = []
	kept = null
	KFGame.modal = false


# A level left while the frames run lets the world go with it.
# @port engine -- the hold not left behind
func _exit_tree() -> void:
	if visible:
		KFGame.modal = false


# The port's last rendered frame as a 320 by 240 buffer; black where there
# is none to read (headless).
# @port engine -- the drawn buffer MoveImage copies, out of Godot's viewport
static func _screen(vp: Viewport) -> Image:
	var img: Image = null
	if DisplayServer.get_name() != "headless" and vp != null and vp.get_texture() != null:
		img = vp.get_texture().get_image()
	if img == null or img.is_empty():
		img = Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGB8)
	img.convert(Image.FORMAT_RGB8)              # a buffer is opaque
	img.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_NEAREST)
	img.convert(Image.FORMAT_RGBA8)
	return img


# A buffer as a texture page: alpha 0 where all three colours come to 0 in
# five bits -- the console's 0x0000, which a textured primitive does not draw.
# @port engine -- the GPU's transparent texel, on the kept frame
static func _keep(img: Image) -> Image:
	var d := img.get_data()
	for i in range(0, d.size(), 4):
		d[i + 3] = 0 if d[i] < 8 and d[i + 1] < 8 and d[i + 2] < 8 else 0xFF
	return Image.create_from_data(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8, d)


# @port helper -- a word as the MIPS holds it
static func _s32(v: int) -> int:
	v &= 0xFFFFFFFF
	return v - 0x100000000 if v & 0x80000000 else v


# @port helper -- a halfword as sh leaves it, read back signed
static func _s16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v & 0x8000 else v
