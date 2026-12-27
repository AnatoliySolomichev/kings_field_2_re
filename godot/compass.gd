extends Control
# The compass: the ball with the N in the top-right corner.
#
# render_frame keeps the ball's yaw on a damped spring behind the view's
# (0x80042448), and draw_model_cell_lit (0x8003c35c) draws model_table[0] --
# FDAT.T entry 97 block 9, 26 vertices and 32 faces -- without perspective:
# the library's RotMatrix (0x80076168) of (view pitch, ball yaw, 0), scaled by
# the record's 0x55 over 4096, put through MVMVA alone, so x and y of R v plus
# (290, 32) are the screen position and z sorts the faces. model_prims drops a
# face whose NCLIP over its first three corners is not positive and hands the
# GPU a quad's four in the record's order, which it draws as the triangles
# 0 1 2 and 1 2 3 whichever way each turns -- so a quad seen edge on at the rim,
# its corners crossed in the whole-pixel arithmetic, still draws, as it does
# here (FORMATS.md, "The compass: a model drawn flat"). The light is class
# 0x30's, its direction matrix turned by the same R so it stays put on the
# screen; every face is semi-transparent, the STP texels mixing half and half.
# tools/compass.py has it all, and compass.json carries the model, the light
# and RotMatrix's own sine table, which is not the one game_sin reads.
#
# @exe game

const SCREEN_W := 320.0
const SCREEN_H := 240.0
const FAR := 5 << 4                  # the far colour (0x80035500)

var doc := {}
var rec := {}
var style := -1                    # compass_style (0x801b25de) as the record was last picked by it
var trig := PackedInt32Array()
var tex := {}                      # png -> Texture2D
# The ball's yaw and its speed, one pair in the game's memory whatever the
# level: a crossing leaves the ball where it hangs.
static var yaw := 0                # the record's +0x1a
static var vel := 0                # $gp+0xd8
var player: Node


# @port data -- reads compass.json: the model, the light, the records and RotMatrix's table, as tools/compass.py takes them
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	player = get_node_or_null("../../Player")
	var path := "res://compass.json"
	if not FileAccess.file_exists(path):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		return
	doc = d
	trig = PackedInt32Array(d["trig"])
	_pick(int(KFGame.display[1]))
	for f in d["faces"]:
		if not tex.has(f["png"]):
			tex[f["png"]] = load("res://" + str(f["png"]))


# render_frame (0x8004233c): compass_style's bit 0 switches compass record 0
# on, its bit 1 record 1 -- style 2, a new character's, the second; OPTION 2
# turns it to 1, the first, or 0, neither.
# @orig game:0x8004233c render_frame+0x84  status:verified -- every style (framecheck.gd _flat); compass_style's two bits over the records' +0
func _pick(to: int) -> void:
	style = to
	rec = {}
	for r in doc.get("records", []):
		if (style & 2 and int(r["index"]) == 1) or (not (style & 2) and style & 1 and int(r["index"]) == 0):
			rec = r
	queue_redraw()


# @port engine -- redraws every rendered frame, the record again when OPTION 2 has changed the style; the spring is render_step's
func _process(_dt: float) -> void:
	visible = not KFGame.bare
	if not doc.is_empty() and int(KFGame.display[1]) != style:
		_pick(int(KFGame.display[1]))
	if rec.is_empty() or player == null:
		return
	queue_redraw()


# The spring a game frame, as player.gd's render_frame calls it, behind
# the view's yaw (view_angles: the facing with the tilts); none with the
# style 0 (0x80042448), which render_frame_bare's frame has.
# @port engine -- _swing a game frame
func render_step() -> void:
	if not doc.is_empty() and int(KFGame.display[1]) != style:
		_pick(int(KFGame.display[1]))
	if rec.is_empty() or player == null or KFGame.bare:
		return
	_swing(int(player.call("view_angles")[1]) & 0xFFF if player.has_method("view_angles")
		else int(player.get("facing")) & 0xFFF)


# render_frame, 0x80042448: the spring the ball's yaw rides on -- the
# velocity at $gp+0xd8 pulled by angle_diff from the ball's yaw to the
# view's (0x801aec5e: the yaw with the knock-back's and a scene's tilts), a
# rounded eighth taken off it toward 0, and the yaw on by a sixty-fourth of
# it. [velocity, yaw].
# @orig game:0x80042448 render_frame+0x190  status:verified -- tools/routines.py compass_cases, 300 of 300 runs of the game's own stretch to 0x80042518, both styles' records; the self-test
static func spring(v: int, y: int, view_yaw: int) -> Array:
	v += KFCreatureAI.angle_diff(y, view_yaw)
	if v > 0:
		v -= (v + 7) >> 3
	elif v < 0:
		v -= (v - 7) >> 3
	return [v, (y + (v >> 6)) & 0xFFFF]


# @port helper -- the ball's spring a game frame, on this node's yaw and velocity
func _swing(view_yaw: int) -> void:
	var r := spring(vel, yaw, view_yaw)
	vel = int(r[0])
	yaw = int(r[1])


# @orig game:0x80076168 RotMatrix  status:verified -- through the compass's packets; the sine and cosine it looks up inline for each of the three angles, off its own table
func _sc(a: int) -> Vector2i:
	a &= 0xFFFF
	if a >= 0x8000:
		a -= 0x10000
	if a < 0:
		var i := (-a) & 0xFFF
		return Vector2i(-trig[2 * i], trig[2 * i + 1])
	var j := a & 0xFFF
	return Vector2i(trig[2 * j], trig[2 * j + 1])


# 0x80076168: Rx(ax) Ry(ay) Rz(az), carrying -sin y as the routine does.
# @orig game:0x80076168 RotMatrix  status:verified -- through the compass's packets (faces)
func _rot(ax: int, ay: int, az: int) -> Array:
	var x := _sc(ax)
	var y := _sc(ay)
	var z := _sc(az)
	var sx := x.x; var cx := x.y
	var sy := y.x; var cy := y.y
	var sz := z.x; var cz := z.y
	var ny := -sy
	return [[(cz * cy) >> 12, (-(sz * cy)) >> 12, sy],
		[((sz * cx) >> 12) - ((((cz * ny) >> 12) * sx) >> 12),
			((cz * cx) >> 12) + ((((sz * ny) >> 12) * sx) >> 12),
			(-(cy * sx)) >> 12],
		[((sz * sx) >> 12) + ((((cz * ny) >> 12) * cx) >> 12),
			((cz * sx) >> 12) - ((((sz * ny) >> 12) * cx) >> 12),
			(cy * cx) >> 12]]


# The GTE's lit colour for one normal (NCDS): the light over 0x1000 times the
# colour code draw_model_cell_lit hands it, the brightness, then toward the
# far colour (5 << 4 each) by `cue` over 0x1000, each step cut as the
# coprocessor cuts it. Three bytes. The cue is not a fog's:
# draw_model_cell_lit leaves the vertex's z itself where the other drawers
# leave the fog's share, so the ball is a hundredth part gone to black.
# @port helper -- the GTE's NCDS: the coprocessor's arithmetic, which model_prims asks for
func _shade(n: Array, l: Array, cue: int) -> Array:
	var ir := [0, 0, 0]
	for r in 3:
		var v: int = (int(l[r][0]) * int(n[0]) + int(l[r][1]) * int(n[1])
			+ int(l[r][2]) * int(n[2])) >> 12
		ir[r] = clampi(v, 0, 0x7FFF)
	var lcm: Array = doc["colour"]
	var bk: Array = doc["back"]
	var code := int(KFGame.sound[2]) & 0xFF
	var c := [0, 0, 0]
	for r in 3:
		var v: int = (int(bk[r]) * 4096 + int(lcm[r][0]) * ir[0]
			+ int(lcm[r][1]) * ir[1] + int(lcm[r][2]) * ir[2]) >> 12
		var mac := (code * clampi(v, 0, 0x7FFF)) << 4
		mac = (clampi(((FAR << 12) - mac) >> 12, -0x8000, 0x7FFF) * cue + mac) >> 12
		c[r] = clampi(mac >> 4, 0, 0xFF)
	return c


# The ball's faces as the GPU is handed them, in the order it draws them:
# [the depth, the corners on the 320 by 240 screen, the colours, the face].
# A face is filed by the mean of its corners' z / 4 (a third of three, a
# fourth of four), and of two at one depth the later goes to the head of the
# list.
# @orig game:0x8003c35c draw_model_cell_lit  status:verified -- the compass, orthographic, the class light turned by R: every packet of it, its corners, colours, depth and place in the list, off the game's own render_frame (tools/worldframe.py, framecheck.gd _flat: 32384 of 32384 frames over 28 levels)
# @orig game:0x80035ca4 model_prims  status:verified -- the faces NCLIP drops, the cue, the depth and the order, with it
func faces() -> Array:
	# the view's pitch, render_frame's 0x801aec5c into the record's +0x18
	# (0x800424f8): with the knock-back's and a scene's tilts and the nod, the
	# halfword as it stands -- 0xffd and -3 are one angle, which RotMatrix's
	# table answers a unit apart
	var pitch := 0
	if player and player.has_method("view_word"):
		pitch = int(player.call("view_word"))
	elif player:
		pitch = int(player.get("pitch"))
	var m := _rot(pitch, yaw, 0)
	var light: Array = doc["light"]
	var lp := []
	for i in 3:
		var row := []
		for j in 3:
			row.append((int(light[i][0]) * int(m[0][j]) + int(light[i][1]) * int(m[1][j])
				+ int(light[i][2]) * int(m[2][j])) >> 12)
		lp.append(row)
	var s: Array = rec["scale"]
	var place: Array = rec["place"]
	var ms := []
	for i in 3:
		ms.append([(int(m[i][0]) * int(s[0])) >> 12, (int(m[i][1]) * int(s[1])) >> 12,
			(int(m[i][2]) * int(s[2])) >> 12])
	var scr := []
	for v in doc["verts"]:
		var p := Vector3i()
		for i in 3:
			p[i] = ((int(ms[i][0]) * int(v[0]) + int(ms[i][1]) * int(v[1])
				+ int(ms[i][2]) * int(v[2])) >> 12) + int(place[i])
		scr.append(p)
	var out := []
	for f in doc["faces"]:
		var vs: Array = f["v"]
		var a: Vector3i = scr[int(vs[0])]
		var b: Vector3i = scr[int(vs[1])]
		var c: Vector3i = scr[int(vs[2])]
		var nclip := a.x * b.y + b.x * c.y + c.x * a.y - a.x * c.y - b.x * a.y - c.x * b.y
		if nclip <= 0:
			continue
		var zsum := 0
		var pts := []
		var cols := []
		for i in vs.size():
			var p: Vector3i = scr[int(vs[i])]
			zsum += p.z >> 2
			pts.append(Vector2i(p.x, p.y))
		for i in vs.size():
			cols.append(_shade(doc["normals"][int(f["n"][i])], lp, a.z))    # every corner by the first one's cue (0x800362f0)
		out.append([zsum >> 2 if vs.size() == 4 else zsum / 3, pts, cols, f, out.size()])
	out.sort_custom(func(p, q): return p[0] > q[0] or p[0] == q[0] and p[4] > q[4])
	return out


# @port engine -- the ball's faces on the port's canvas
func _draw() -> void:
	if rec.is_empty():
		return
	var k_scale := get_viewport_rect().size.y / SCREEN_H
	var right := get_viewport_rect().size.x
	for face in faces():
		var f: Dictionary = face[3]
		var pts := PackedVector2Array()
		var cols := PackedColorArray()
		var uvs := PackedVector2Array()
		for i in face[1].size():
			var p: Vector2i = face[1][i]
			pts.append(Vector2(right - (SCREEN_W - p.x) * k_scale, p.y * k_scale))
			var c: Array = face[2][i]
			cols.append(Color(c[0] / 128.0, c[1] / 128.0, c[2] / 128.0, 1.0))
			uvs.append(Vector2(float(f["uv"][i][0]) + 0.5, float(f["uv"][i][1]) + 0.5) / 256.0)
		# The GPU's two triangles of a quad, 0 1 2 and 1 2 3, whichever way each
		# turns; not a polygon, which draw_polygon would have to triangulate and
		# cannot when the corners of a quad seen edge on have crossed.
		var tris := PackedInt32Array([0, 1, 2, 1, 2, 3] if f["quad"] else [0, 1, 2])
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), tris, pts, cols, uvs,
			PackedInt32Array(), PackedFloat32Array(), tex[f["png"]].get_rid())
