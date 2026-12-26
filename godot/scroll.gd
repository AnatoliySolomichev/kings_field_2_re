extends Node
# The water moves: one row of its texture a frame.
#
# game_main registers one scroll at start, texture_scroll_add(&{1016, 96, 32,
# 32}, 0, 1, 1) -- the rect is GAME.EXE data at 0x8009c214 -- which copies that
# 32x32 square of VRAM to a stash 32 halfwords to its left. Then every frame
# texture_scroll_step (0x800351fc), with a delay of 0 and a step of 1, adds one
# to the offset, wraps it at 32, and rebuilds the square from the stash with
# two MoveImages, so that row r shows stash row (r - offset) mod 32. Checked
# against eleven snapshots: each one's VRAM is the stash turned by the offset
# its RAM holds, or by the next one -- the VRAM was fetched a frame later.
#
# The square is page 0x0f, pixels 224..255 across and 96..127 down, and level
# 0's water is drawn from it. Rather than rewrite the texture every frame, this
# gives every material on page 0x0f a shader that samples the page the same way
# the scroll leaves it: inside the square, v moves by the offset; outside it,
# nothing changes. The offset is the game's own frame count at 15 a second
# (frame_limit), so it goes round in 32 frames, a little over two seconds.
#
# The same walk over the materials settles what a glTF cannot say about
# semi-transparency. tools/level3d.py gives a semi-transparent primitive a
# blended material whose texture alpha is how much each texel covers; the page's
# rate 0 mixes, which the glTF says itself, but rates 1 and 3 add and rate 2
# subtracts, and those materials carry "_add" or "_sub" in their names for this
# to act on. The water is rate 0.
#
# **And everything darkens with distance, as the game's does.** Every drawing
# routine hands fog_range_set (0x80035358) the near and far of the lighting
# class it draws with -- the record's +0x68 and +0x6a -- and draw_tmd_object
# (0x8003ab04) works out for each vertex t = (SZ - near) * 4096 / (far - near),
# 0 before near, capped at 0x1f0f, 0 altogether when near is 32000 or more; then
# NCDS gives colour + t * (FC - colour), clamped at 0, with the far colour FC
# set once to 5 << 4. So a face fades to near-black at `far` and to black past
# it: 18000 to 22000 on most of level 0, which is the black beyond ten cells in
# the game's screenshots and the distance the port used to draw to 400 metres.
# tools/level3d.py puts each vertex's near and far in UV2 and this shader, now
# on every material of the world, does the fade, a t to a vertex -- as the
# game's tile_prims (0x80039d50) does for every tile but the nearest, DPCS once
# a corner. The one difference it owns: the tiles draw_tmd_object draws, those
# within two cells of the eye, and the models' faces take one t a face, the
# mean of their three or four corners'.
#
# F2 turns the darkening off and on -- the port's own switch, not the game's,
# for seeing what the black hides.
#
# @exe game

const PAGE := "tex_000f_"            # the page the square is on
const X0 := 224.0                    # (1016 - 960) * 4 pixels
const Y0 := 96.0
const SIZE := 32.0
const STEP := 1.0                    # rows a frame

const FAR_COLOUR := 5.0 / 128.0      # FC, 5 << 4, over the texture's 128
const CUE_CAP := 7951.0 / 4096.0     # t is capped at 0x1f0f
const CUE_OFF := 32000.0             # a near this far means no cue at all
# What sub_80030e14 moves the near and far toward (player.gd status_tick):
# the darkness's 0x1388 and 0x1770, the light's far 0x4650.
const DARK_NEAR := 5000.0
const DARK_FAR := 6000.0
const LIGHT_FAR := 18000.0
# and the background colour toward: the darkness's (10, 10, 10), the light's
# (0xdc, 0xdc, 0xa0). The vertex colour's alpha is the class's own (its red
# byte; tools/level3d.py shade), moved as the record's is and the colour with
# it -- 16 times the byte over 0x1000 of light, as the GTE adds BK.
const DARK_BK := 10.0
# In a material's name: its vertex colours are sqrt(light / 4), the light the
# GTE works out before the colour code, which goes past 1 -- a face turned
# to a strong light is drawn up to twice as bright as its texture. A level
# built before 2026-12-25 has the light itself, cut at 1.
const LIT4 := "_lit4"
const LIGHT_BK := Vector3(220.0, 220.0, 160.0)

const CODE := """
shader_type spatial;
render_mode unshaded, %s, %s;
uniform sampler2D page : source_color, filter_nearest;
uniform float offset = 0.0;
uniform bool scrolls = false;
uniform bool cued = true;
uniform bool lit4 = false;
uniform float bright = 1.0;
uniform float dark_k = -1.0;
uniform float light_k = -1.0;
uniform bool worn_on = false;
uniform float worn_near = 0.0;
uniform float worn_far = 0.0;
uniform float worn_k = 0.0;
uniform vec3 worn_rgb = vec3(0.0);
uniform bool pulse_on = false;
uniform float pulse_near = 0.0;
uniform float pulse_far = 0.0;
uniform float pulse_k = 0.0;
uniform vec3 pulse_rgb = vec3(0.0);
uniform bool viewed = false;
uniform sampler2D drawn : filter_nearest;
uniform bool looked = false;
uniform sampler2D looks : filter_nearest;
instance uniform bool live = false;
instance uniform vec3 lm0 = vec3(0.0);
instance uniform vec3 lm1 = vec3(0.0);
instance uniform vec3 lm2 = vec3(0.0);
instance uniform vec3 cm0 = vec3(0.0);
instance uniform vec3 cm1 = vec3(0.0);
instance uniform vec3 cm2 = vec3(0.0);
instance uniform vec3 bkl = vec3(0.0);
instance uniform vec2 fogl = vec2(0.0);
varying float cue;
varying vec3 shift;
varying vec3 base;
void vertex() {
	float z = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z * 1000.0;
	float b0 = floor(COLOR.a * 255.0 + 0.5);
	base = lit4 ? COLOR.rgb * COLOR.rgb * 4.0 : COLOR.rgb;
	float nearz = UV2.x;
	float farz = UV2.y;
	vec3 l0 = lm0; vec3 l1 = lm1; vec3 l2 = lm2;
	vec3 c0 = cm0; vec3 c1 = cm1; vec3 c2 = cm2;
	vec3 back = bkl;
	vec2 fog = fogl;
	if (looked) {                  // a tile: its class's record of tile_look, the light matrix of its turn
		ivec2 at = ivec2(floor(CUSTOM0.zw + 0.5));
		l0 = texelFetch(looks, ivec2(3 * at.y, at.x), 0).rgb;
		l1 = texelFetch(looks, ivec2(3 * at.y + 1, at.x), 0).rgb;
		l2 = texelFetch(looks, ivec2(3 * at.y + 2, at.x), 0).rgb;
		c0 = texelFetch(looks, ivec2(12, at.x), 0).rgb;
		c1 = texelFetch(looks, ivec2(13, at.x), 0).rgb;
		c2 = texelFetch(looks, ivec2(14, at.x), 0).rgb;
		back = texelFetch(looks, ivec2(15, at.x), 0).rgb;
		fog = texelFetch(looks, ivec2(16, at.x), 0).rg;
	}
	if (live || looked) {
		vec3 n = vec3(NORMAL.x, -NORMAL.y, -NORMAL.z) * 4096.0;
		vec3 ir = clamp(floor(vec3(dot(l0, n), dot(l1, n), dot(l2, n)) / 4096.0), 0.0, 32767.0);
		base = clamp(floor((back * 4096.0 + vec3(dot(c0, ir), dot(c1, ir), dot(c2, ir))) / 4096.0)
			/ 4096.0, 0.0, 8.0);
		b0 = min(floor(back.x / 16.0), 254.0);
		nearz = fog.x;
		farz = fog.y;
	}
	vec3 bk = vec3(b0);
	if (b0 < 255.0) {
		if (dark_k >= 0.0) { bk += floor((vec3(%.1f) - bk) * dark_k / 4096.0); }
		if (light_k >= 0.0) { bk += floor((vec3(%.1f, %.1f, %.1f) - bk) * light_k / 4096.0); }
		if (worn_on) { bk += floor((worn_rgb - bk) * worn_k / 4096.0); }
		if (pulse_on) { bk += floor((pulse_rgb - bk) * pulse_k / 4096.0); }
	}
	shift = (bk - vec3(b0)) * 16.0 / 4096.0;
	if (dark_k >= 0.0) {
		nearz += floor((%.1f - nearz) * dark_k / 4096.0);
		if (farz - 4096.0 < nearz) { farz = nearz + 4096.0; }
		farz += floor((%.1f - farz) * dark_k / 4096.0);
		if (farz < nearz + 4096.0) { nearz = farz - 4096.0; }
	}
	if (light_k >= 0.0) {
		farz += floor((%.1f - farz) * light_k / 4096.0);
		if (farz < nearz + 4096.0) { nearz = farz - 4096.0; }
	}
	if (worn_on) {
		nearz += floor((worn_near - nearz) * worn_k / 4096.0);
		if (farz - 4096.0 < nearz) { farz = nearz + 4096.0; }
		farz += floor((worn_far - farz) * worn_k / 4096.0);
		if (farz < nearz + 4096.0) { nearz = farz - 4096.0; }
	}
	if (pulse_on) {
		nearz += floor((pulse_near - nearz) * pulse_k / 4096.0);
		if (farz - 4096.0 < nearz) { farz = nearz + 4096.0; }
		farz += floor((pulse_far - farz) * pulse_k / 4096.0);
		if (farz < nearz + 4096.0) { nearz = farz - 4096.0; }
	}
	cue = (!cued || nearz >= %.1f || farz <= nearz) ? 0.0
		: clamp((z - nearz) / (farz - nearz), 0.0, %.6f);
	if (viewed && texelFetch(drawn, ivec2(floor(CUSTOM0.xy + 0.5)), 0).r < 0.5) {
		VERTEX = vec3(0.0);        // a tile terrain.gd does not draw this frame: nowhere
	}
}
void fragment() {
	vec2 px = UV * 256.0;
	if (scrolls && px.x >= %.1f && px.y >= %.1f && px.y < %.1f) {
		px.y = %.1f + mod(px.y - %.1f - offset, %.1f);
	}
	vec4 c = texture(page, px / 256.0);
	vec3 lit = max(base + shift, 0.0) * bright;
	ALBEDO = c.rgb * clamp(lit + cue * (vec3(%.6f) - lit), vec3(0.0), vec3(255.0 / 128.0));
	%s
}
"""
const CUT := "ALPHA = c.a;\n\tALPHA_SCISSOR_THRESHOLD = 0.5;"
const MIXED := "if (c.a < 0.01) { discard; }\n\tALPHA = c.a;"

# A model drawn semi-transparent as a whole (model_prims_semi, light.gd
# semi_rate): each of its materials again with the GPU's rate as Godot's
# blend -- 0 half and half, 1 added, 2 taken away, 3 a quarter added --
# the texture's own transparent colour still left out. Nearly every colour
# of the creatures' palettes carries STP (12355 of 12383 on level 0's
# thirteen models), so the whole of one blends, as on the console.
const RATES := [["blend_mix", 0.5], ["blend_add", 1.0], ["blend_sub", 1.0], ["blend_add", 0.25]]
var semis := {}                 # [material, rate] -> its semi-transparent twin
var codes := {}                 # a material -> the shader key it was made with
var mats: Array[ShaderMaterial] = []
var every: Array[ShaderMaterial] = []   # all of them, for the F2 switch
var cued := true
var lights := [-1, -1]
var bright := 1.0               # the brightness over 0x80 (KFGame.bright), the colour code's
var worn_blend := []
var pulse := []
# texture_scroll_step's rows, a game frame each: one record in the game's
# memory (0x801aeb20) whatever the level, so the water goes on where it was.
static var frames := 0


# @port engine -- puts the shader in CODE on every material of the world
func _ready() -> void:
	var shaders := {}
	for root_name in ["../Level", "../Objects", "../Creatures", "../Gallery"]:
		var root := get_node_or_null(root_name)
		if root:
			_swap(root, shaders)
		if root_name == "../Level":            # the tiles' materials are the level's glTF's own
			terrain = TERRAIN.new(self, every.duplicate(), KFGame.level)


# The shader it hands each material is the depth cue below and the scroll's
# sampling; the blend modes are the GPU's semi-transparency rates.
# @orig game:0x80035358 fog_range_set  status:transcribed -- near and far per class, which tools/level3d.py puts in UV2
# @orig game:0x8003abfc draw_tmd_object+0xf8  status:transcribed -- t per vertex, capped at 0x1f0f, none from near 0x7d00, as tile_prims (0x80039d50) blends it corner by corner; the nearest tiles and the models take the mean of the face's corners
func _swap(n: Node, shaders: Dictionary) -> void:
	_shaders = shaders
	if n is MeshInstance3D and n.mesh:
		for i in n.mesh.get_surface_count():
			var m = n.get_active_material(i)
			if not (m is BaseMaterial3D) or m.albedo_texture == null:
				continue
			n.set_surface_override_material(i, world_of(m))
	for c in n.get_children():
		_swap(c, shaders)


var _shaders := {}
var _world := {}                # an imported material -> the world's twin of it
var pages := {}                 # the world's material -> the page the glTF gave it
var _sets := {}                 # a texture of a set's folder, loaded once


# The world's material for one the glTF brought: the depth cue and the
# scroll's sampling, the GPU's rate as the blend; one each. The creatures a
# skin made movable (anim.gd) come here from actors.gd, their surfaces being
# empty when _ready walks the tree.
# @port engine -- an imported material as the world's shader draws it
func world_of(m: BaseMaterial3D) -> ShaderMaterial:
	if _world.has(m):
		return _world[m]
	if m.resource_name.ends_with("_add"):
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	elif m.resource_name.ends_with("_sub"):
		m.blend_mode = BaseMaterial3D.BLEND_MODE_SUB
	var scrolls: bool = PAGE in m.albedo_texture.resource_path
	var cull: String = "cull_disabled" \
		if m.cull_mode == BaseMaterial3D.CULL_DISABLED else "cull_back"
	# By the name tools/level3d.py gives it: an imported blended material
	# need not come in as TRANSPARENCY_ALPHA, and cut at a half the water's
	# half-covering texels would all come out solid.
	var semi: bool = "_semi" in m.resource_name
	var blend: String = ["blend_mix", "blend_add", "blend_sub", "blend_mul"][m.blend_mode]
	var key := "%s %s %s" % [cull, blend, semi]
	if not _shaders.has(key):
		var sh := Shader.new()
		sh.code = CODE % [cull, blend, DARK_BK, LIGHT_BK.x, LIGHT_BK.y, LIGHT_BK.z,
			DARK_NEAR, DARK_FAR, LIGHT_FAR,
			CUE_OFF, CUE_CAP, X0, Y0, Y0 + SIZE,
			Y0, Y0, SIZE, FAR_COLOUR, MIXED if semi else CUT]
		_shaders[key] = sh
	var s := ShaderMaterial.new()
	s.shader = _shaders[key]
	s.set_shader_parameter("page", _page(m.albedo_texture))
	s.set_shader_parameter("scrolls", scrolls)
	s.set_shader_parameter("cued", cued)
	s.set_shader_parameter("lit4", LIT4 in m.resource_name)
	s.set_shader_parameter("bright", bright)
	pages[s] = m.albedo_texture
	codes[s] = [cull, scrolls]
	_world[m] = s
	every.append(s)
	if scrolls:
		mats.append(s)
	return s


# A page of the level's own as VRAM holds it: the level's own picture, or
# the one a set has for it (KFCrossing.texture_set -- levels 4, 11, 12 and
# 26, by the level the player came from, and on 12 the set its crossings
# loaded since).
# @port engine -- the pixels level_load's RTIM.T and the level before left at a page, as one texture or another
func _page(t: Texture2D) -> Texture2D:
	var folder := KFCrossing.texture_set()
	if folder == "" or t == null:
		return t
	var own := "res://tex/lv%02d/" % KFGame.level
	var name := t.resource_path.get_file()
	if not t.resource_path.begins_with(own) or not name in KFCrossing.retex["textures"]:
		return t
	var path := "res://%s/%s" % [folder, name]
	if not _sets.has(path):
		_sets[path] = load(path) if ResourceLoader.exists(path) else t
	return _sets[path]


# A crossing of the level's own loaded a texture set alone: every material
# of the world drawn again with what VRAM holds now, the semi-transparent
# twins with theirs.
# @port engine -- the pages after object_trigger's RTIM.T alone, on every material already made
func retexture() -> void:
	for m in pages:
		(m as ShaderMaterial).set_shader_parameter("page", _page(pages[m]))
	for k in semis:
		(semis[k] as ShaderMaterial).set_shader_parameter("page",
			(k[0] as ShaderMaterial).get_shader_parameter("page"))


var _semi_shaders := {}


# The semi-transparent twin of one of the world's materials at a rate.
# @port engine -- model_prims_semi's rate as one of Godot's blend modes, for the creatures light.gd's semi_rate draws so
func semi_of(m: ShaderMaterial, rate: int) -> ShaderMaterial:
	var k := [m, rate]
	if semis.has(k):
		return semis[k]
	var code: Array = codes.get(m, ["cull_disabled", false])
	var sk := "%s %d" % [code[0], rate]
	if not _semi_shaders.has(sk):
		var sh := Shader.new()
		sh.code = CODE % [code[0], RATES[rate][0], DARK_BK, LIGHT_BK.x, LIGHT_BK.y, LIGHT_BK.z,
			DARK_NEAR, DARK_FAR, LIGHT_FAR,
			CUE_OFF, CUE_CAP, X0, Y0, Y0 + SIZE,
			Y0, Y0, SIZE, FAR_COLOUR,
			"if (c.a < 0.01) { discard; }\n\tALPHA = %.2f;" % RATES[rate][1]]
		_semi_shaders[sk] = sh
	var s := ShaderMaterial.new()
	s.shader = _semi_shaders[sk]
	s.set_shader_parameter("page", m.get_shader_parameter("page"))
	s.set_shader_parameter("scrolls", code[1])
	s.set_shader_parameter("lit4", m.get_shader_parameter("lit4"))
	s.set_shader_parameter("bright", bright)
	semis[k] = s
	every.append(s)
	return s


# @port check -- F2: the darkening off and on, the port's own switch
func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_F2:
		cued = not cued
		for s in every:
			s.set_shader_parameter("cued", cued)


# The darkness's and the light's intensities this frame (-1: none), which the
# shader blends every vertex's near, far and background colour by, as
# sub_80034394 blends the record's -- the background off the vertex colour's
# alpha, the class's red byte (the one tinted background, class 54's, is
# past the 48 blended and no cell's).
# @orig game:0x8003456c sub_8003456c  status:transcribed -- the near, the far and the background colour per vertex
# @orig game:0x800344dc light_records_blend  status:transcribed -- the 48 records (0..0x2f) each through sub_80034394 (player.gd light_blend, verified), which the shader does per vertex by each one's class; the flag at 0x801aeef8 it sets for a light table turned again is the shader's uniforms here
func set_lights(dark_k: int, light_k: int) -> void:
	if lights == [dark_k, light_k]:
		return
	lights = [dark_k, light_k]
	for s in every:
		s.set_shader_parameter("dark_k", float(dark_k))
		s.set_shader_parameter("light_k", float(light_k))


# The brightness, as render_frame puts it into the colour word every frame
# (0x800422bc) and the drawing routines hand the GTE as its colour code: the
# lit colour times it over 0x80 before the depth cue, which goes to the far
# colour as it is, the whole at most 0xff (the shader's 255 / 128).
# @orig game:0x800422bc render_frame+0x4  status:verified -- the panel's and the compass's colours at five brightnesses (framecheck.gd _flat); the brightness byte into gp+0xcc, 0xcd and 0xce, the colour code of the world's primitives
func set_bright(b: float) -> void:
	if b == bright:
		return
	bright = b
	for s in every:
		s.set_shader_parameter("bright", b)


# What is worn's lighting this frame -- the groundal shield's, [near, far, k,
# rgb], or [] for none: blended after the darkness and the light and before
# an effect's, as player_controller's last stretch (0x80032450) runs after
# sub_80030e14 and before effect_driver.
# @orig game:0x8003456c sub_8003456c  status:transcribed -- the groundal shield's call: the near, the far and the background colour per vertex, as sub_80034394 moves the record's
func set_worn(p: Array) -> void:
	if p == worn_blend:
		return
	worn_blend = p
	for s in every:
		s.set_shader_parameter("worn_on", not p.is_empty())
		if not p.is_empty():
			s.set_shader_parameter("worn_near", float(p[0]))
			s.set_shader_parameter("worn_far", float(p[1]))
			s.set_shader_parameter("worn_k", float(p[2]))
			s.set_shader_parameter("worn_rgb", Vector3(float(p[3][0]), float(p[3][1]),
				float(p[3][2])))


# An effect's lighting this frame -- earth heal's, antidote's, blessings' --
# [near, far, k, rgb], or [] for none: blended after the darkness and the
# light, as effect_driver runs after player_controller.
# @orig game:0x8003456c sub_8003456c  status:transcribed -- an effect's call: the near, the far and the background colour per vertex, as sub_80034394 moves the record's
func set_pulse(p: Array) -> void:
	if p == pulse:
		return
	pulse = p
	for s in every:
		s.set_shader_parameter("pulse_on", not p.is_empty())
		if not p.is_empty():
			s.set_shader_parameter("pulse_near", float(p[0]))
			s.set_shader_parameter("pulse_far", float(p[1]))
			s.set_shader_parameter("pulse_k", float(p[2]))
			if p.size() > 3:
				s.set_shader_parameter("pulse_rgb", Vector3(float(p[3][0]), float(p[3][1]),
					float(p[3][2])))


const TERRAIN := preload("res://terrain.gd")
var terrain: TERRAIN


# @port engine -- the brightness every rendered frame (render_frame's first, 0x800422bc) and the terrain (terrain.gd); the scroll is step's
func _process(_dt: float) -> void:
	set_bright(KFGame.bright())
	var pl := get_node_or_null("../Player")
	if terrain and pl and pl.coll:
		terrain.draw(null if pl.flying else KFView.frame, pl.coll.look)


# texture_scroll_step a game frame, as player.gd's render_frame calls it: the
# squares one row on, wrapped at 32.
# @orig game:0x800351fc texture_scroll_step  status:verified -- delay 0, step 1, wrapped at 32, the offset after every frame of the game's own render_frame (tools/worldframe.py, framecheck.gd _flat: 32384 of 32384 frames over 28 levels); the shader samples the square the way its MoveImages leave it
func step() -> void:
	frames = (frames + 1) % int(SIZE)
	if mats.is_empty():
		return
	var offset := float(frames) * STEP
	for s in mats:
		s.set_shader_parameter("offset", offset)
