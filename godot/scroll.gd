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
# a corner. A flat face of a tile draw_tmd_object draws, within two cells of the
# eye, or of a model has one t, the mean of its three or four corners', and a
# model's gouraud face its first corner's: so every corner has the others of its
# face beside it (tools/level3d.py mates_of). Until 2026-12-27 each had its own.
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
# In a material's name: its vertex colours are sqrt(light / 4), the light the
# GTE works out before the colour code, which goes past 1 -- a face turned
# to a strong light is drawn up to twice as bright as its texture. A level
# built before 2026-12-25 has the light itself, cut at 1.
const LIT4 := "_lit4"

const SCREEN := preload("res://screen.gd")
const CODE := """
shader_type spatial;
render_mode unshaded, %s, %s;
uniform sampler2D page : source_color, filter_nearest;
uniform float offset = 0.0;
uniform bool scrolls = false;
uniform bool cued = true;
uniform bool lit4 = false;
uniform float bright = 1.0;
uniform bool stp = false;      // not the picture but its texels' bit 15 (capture.gd)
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
instance uniform float face = 0.0;
instance uniform float bias = 0.0;
instance uniform bool nigh = false;      // a tile by itself, by draw_tmd_object (terrain.gd)
varying float cue;
varying vec3 base;
""" + SCREEN.SHADER + """
// a corner on the console's screen, in dots, as RTPS leaves it, and its depth
vec3 dot_of(vec3 v) {
	float far = clamp(floor(-v.z * 1000.0), 0.0, 65535.0);
	vec2 at = vec2(v.x, -v.y) * 1000.0 * (far > 100.0 ? 200.0 / far : 2.0);
	return vec3(clamp(floor(at + vec2(160.0, 120.0)), -1024.0, 1023.0), far);
}
// the depth cue's t of a corner this deep, between a near and a far
float t_of(float z, vec2 f) {
	return clamp((z - f.x) / (f.y - f.x), 0.0, %.6f);
}
void vertex() {
	float z = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z * 1000.0;
	base = lit4 ? COLOR.rgb * COLOR.rgb * 4.0 : COLOR.rgb;
	float nearz = UV2.x;
	float farz = UV2.y;
	vec3 l0 = lm0; vec3 l1 = lm1; vec3 l2 = lm2;
	vec3 c0 = cm0; vec3 c1 = cm1; vec3 c2 = cm2;
	vec3 back = bkl;
	vec2 fog = fogl;
	if (looked) {                  // a tile: its class's record of tile_look, the light matrix of its turn
		int its = int(floor(CUSTOM0.y + 0.5));
		ivec2 at = ivec2(its / 4, its %% 4);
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
		nearz = fog.x;
		farz = fog.y;
	}
	bool dim = cued && nearz < %.1f && farz > nearz;
	vec2 range = vec2(nearz, farz);
	cue = dim ? t_of(z, range) : 0.0;
	bool close = nigh;
	if (viewed) {
		int cell = int(floor(CUSTOM0.x + 0.5));
		float how = texelFetch(drawn, ivec2(cell %% 80, cell / 80), 0).r;
		close = how > 0.9;         // draw_tmd_object's; the others are tile_prims'
		if (how < 0.5) {
			VERTEX = vec3(0.0);    // a tile terrain.gd does not draw this frame: nowhere
		}
	}
	float over = CUSTOM1.w < 0.0 ? floor(0.5 - CUSTOM1.w) : 0.0;      // how the cue goes over the face (tools/level3d.py mates_of)
	if (over > 9.5) {
		over = close ? over - 10.0 : 0.0;
	}
	if (dim && over > 0.5) {
		vec4 deep = -1000.0 * vec4(MODELVIEW_MATRIX[0].z, MODELVIEW_MATRIX[1].z, MODELVIEW_MATRIX[2].z, MODELVIEW_MATRIX[3].z);
		float second = t_of(dot(deep, vec4(CUSTOM1.xyz, 1.0)), range);
		if (over > 2.5) {
			cue = second;          // a gouraud face: its first corner's
		} else {
			cue += second + t_of(dot(deep, vec4(CUSTOM2.xyz, 1.0)), range);
			if (over > 1.5) {
				cue = (cue + t_of(dot(deep, vec4(CUSTOM0.zw, CUSTOM2.w, 1.0)), range)) / 4.0;
			} else {
				cue /= 3.0;
			}
		}
	}
	bool held = false;             // a corner of its face is nearer than the GTE divides by, or behind the eye
	float filed = -1.0;           // how deep its face is filed, in metres
	vec3 dot3 = vec3(0.0);
	if (CUSTOM1.w > 1.5 && bias < 100000.0) {      // an effect's face (effects.gd faced)
		vec3 a = dot_of((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
		vec3 b = dot_of((MODELVIEW_MATRIX * vec4(CUSTOM1.xyz, 1.0)).xyz);
		vec3 c = dot_of((MODELVIEW_MATRIX * vec4(CUSTOM2.xyz, 1.0)).xyz);
		vec3 size = max(a, max(b, c)) - min(a, min(b, c));
		float depth = floor((a.z + b.z + c.z) / 12.0);
		vec3 p = a; vec3 q = b; vec3 r = c;
		bool bent = CUSTOM0.w > 7.5;       // gouraud
		float part = bent ? CUSTOM0.w - 8.0 : CUSTOM0.w;
		vec3 first = CUSTOM2.w < 0.5 ? a : CUSTOM2.w < 1.5 ? c : b;
		float sum = t_of(a.z, range) + t_of(b.z, range) + t_of(c.z, range);
		if (part > 0.5) {          // a quad's: tried by its first three corners, and as deep as its four
			vec3 d = dot_of((MODELVIEW_MATRIX * vec4(CUSTOM0.xyz, 1.0)).xyz);
			depth = floor(floor((a.z + b.z + c.z + d.z) / 4.0) / 4.0);
			sum = (sum + t_of(d.z, range)) * 0.75;
			first = part > 1.5 ? d : first;
			if (part > 1.5) {
				p = d;             // Godot's order is glTF's the other way round
				q = part < 2.5 ? a : part < 3.5 ? b : c;
				r = part < 2.5 ? c : part < 3.5 ? a : b;
			}
		}
		cue = !dim ? 0.0 : bent ? t_of(first.z, range) : sum / 3.0;
		float turned = (q.x - p.x) * (r.y - p.y) - (r.x - p.x) * (q.y - p.y);      // NCLIP
		if (turned <= 0.0 || size.x > 1023.0 || size.y > 511.0 || depth < 1.0 || depth + bias < 0.0 || depth + bias > 8191.0) {
			VERTEX = vec3(0.0);
		} else {
			filed = max((depth + bias) * 0.004, 0.06);
			held = min(a.z, min(b.z, c.z)) <= 100.0;      // where RTPS leaves it, then, and flat as the GPU draws it
			dot3 = a;
		}
	}
	if (face > 0.0 && face * 200.0 > 511.0 * z) {
		VERTEX = vec3(0.0);        // a tree so near that a face of it is taller than the GPU draws (props.gd)
	}
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (filed > 0.0) {             // the whole face as deep as the ordering table has it
		vec4 at = PROJECTION_MATRIX * vec4(0.0, 0.0, -filed, 1.0);
		if (held) {
			POSITION = vec4((dot3.x - 160.0) / 200.0 * PROJECTION_MATRIX[0][0], (120.0 - dot3.y) / 200.0 * PROJECTION_MATRIX[1][1], 0.0, 1.0);
		}
		POSITION.z = at.z / at.w * POSITION.w;
	}
}
void fragment() {
	vec2 px = UV * 256.0;
	if (scrolls && px.x >= %.1f && px.y >= %.1f && px.y < %.1f) {
		px.y = %.1f + mod(px.y - %.1f - offset, %.1f);
	}
	vec4 c = texture(page, px / 256.0);
	vec3 lit = max(base, 0.0) * bright;
	if (looked) {                  // tile_prims lights a corner first (NCCS), which holds it to a byte, and then fogs that (DPCS); a model's NCDS does both at once
		lit = min(lit, vec3(255.0 / 128.0));
	}
	ALBEDO = screen(c.rgb * clamp(lit + cue * (vec3(%.6f) - lit), vec3(0.0), vec3(255.0 / 128.0)));
	%s
	if (stp) {
		ALBEDO = vec3(abs(c.a * 255.0 - 252.0) < 0.5 ? 0.0 : 1.0);
	}
}
"""
const CUT := "ALPHA = c.a;\n\tALPHA_SCISSOR_THRESHOLD = 0.5;"
# A semi-transparent primitive blends only the texels whose colour has STP; the
# others, which tools/rtim.py page leaves at 252, are drawn solid,
# in a pass of their own (_solids).
const IS_SOLID := "abs(c.a * 255.0 - 252.0) < 0.5"
const RATED := "if (c.a < 0.01 || " + IS_SOLID + ") { discard; }\n\tALPHA = c.a;\n\tif (stp) { ALPHA = 1.0; }"
const SOLIDS := "if (!(" + IS_SOLID + ")) { discard; }"

# A model drawn semi-transparent as a whole (model_prims_semi, light.gd
# semi_rate): each of its materials again with the GPU's rate as Godot's
# blend -- 0 half and half, 1 added, 2 taken away, 3 a quarter added --
# the texture's own transparent colour still left out, and the texels
# without STP solid as ever: few on most creatures, a fifth of level 4's
# model 21.
const RATES := [["blend_mix", 0.5], ["blend_add", 1.0], ["blend_sub", 1.0], ["blend_add", 0.25]]
var semis := {}                 # [material, rate] -> its semi-transparent twin
var codes := {}                 # a material -> the shader key it was made with
var mats: Array[ShaderMaterial] = []
var every: Array[ShaderMaterial] = []   # all of them, for the F2 switch
var cued := true
var bright := 1.0               # the brightness over 0x80 (KFGame.bright), the colour code's
# texture_scroll_step's rows, a game frame each: one record in the game's
# memory (0x801aeb20) whatever the level, so the water goes on where it was.
static var frames := 0


# @port engine -- puts the shader in CODE on every material of the world
func _ready() -> void:
	var shaders := {}
	for root_name in ["../Level", "../Objects", "../Creatures"]:      # and the gallery as labels.gd shows it
		var root := get_node_or_null(root_name)
		if root:
			_swap(root, shaders)
		if root_name == "../Level":            # the tiles' materials are the level's glTF's own
			terrain = TERRAIN.new(self, every.duplicate(), KFGame.level)


# The shader it hands each material is the depth cue below and the scroll's
# sampling; the blend modes are the GPU's semi-transparency rates.
# @orig game:0x80035358 fog_range_set  status:transcribed -- near and far per class, which tools/level3d.py puts in UV2
# @orig game:0x8003abfc draw_tmd_object+0xf8  status:transcribed -- t per vertex, capped at 0x1f0f, none from near 0x7d00, as tile_prims (0x80039d50) blends it corner by corner; a flat face of the nearest tiles (0x8003af7c, 0x8003b434) and of the models the mean of its corners', a model's gouraud face its first corner's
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


# @port engine -- a node come after _ready in the world's shader
func dress(n: Node) -> void:
	_swap(n, _shaders)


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
		sh.code = CODE % [cull, blend, CUE_CAP, CUE_OFF, X0, Y0, Y0 + SIZE,
			Y0, Y0, SIZE, FAR_COLOUR,
			RATED if semi else CUT]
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
	if semi:
		pages[_solids(s, cull)] = m.albedo_texture
	if scrolls:
		mats.append(s)
		if s.next_pass:
			mats.append(s.next_pass)
	return s


# The texels of `s` whose colour has no STP, in a pass of their own after it:
# the console leaves them solid in a semi-transparent primitive.
# @port engine -- what of a semi-transparent primitive the GPU does not blend
func _solids(s: ShaderMaterial, cull: String) -> ShaderMaterial:
	if not _semi_shaders.has(cull):
		var sh := Shader.new()
		sh.code = CODE % [cull, "blend_mix", CUE_CAP, CUE_OFF, X0, Y0, Y0 + SIZE,
			Y0, Y0, SIZE, FAR_COLOUR, SOLIDS]
		_semi_shaders[cull] = sh
	var n := ShaderMaterial.new()
	n.shader = _semi_shaders[cull]
	for p in ["page", "scrolls", "cued", "lit4", "bright"]:
		n.set_shader_parameter(p, s.get_shader_parameter(p))
	s.next_pass = n
	every.append(n)
	return n


# A page of the level's own as VRAM holds it: the level's own picture, or
# the one a set has for it (KFCrossing.texture_set -- levels 4, 9, 11,
# 12 and 26, by the levels the player came through, and on 12 the set its crossings
# loaded since).
# @port engine -- the pixels level_load's RTIM.T and the level before left at a page, as one texture or another
func _page(t: Texture2D) -> Texture2D:
	if t == null:
		return t
	var own := "res://tex/lv%02d/" % KFGame.level
	var name := t.resource_path.get_file()
	var other := KFCrossing.texture_set(name) if t.resource_path.begins_with(own) else ""
	if other == "":
		return t
	var path := "res://" + other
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
		if semis[k].next_pass:
			semis[k].next_pass.set_shader_parameter("page", semis[k].get_shader_parameter("page"))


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
		sh.code = CODE % [code[0], RATES[rate][0],
			CUE_CAP, CUE_OFF, X0, Y0, Y0 + SIZE,
			Y0, Y0, SIZE, FAR_COLOUR,
			RATED.replace("c.a;", "%.2f;" % RATES[rate][1])]
		_semi_shaders[sk] = sh
	var s := ShaderMaterial.new()
	s.shader = _semi_shaders[sk]
	s.set_shader_parameter("page", m.get_shader_parameter("page"))
	s.set_shader_parameter("scrolls", code[1])
	s.set_shader_parameter("lit4", m.get_shader_parameter("lit4"))
	s.set_shader_parameter("bright", bright)
	s.set_shader_parameter("cued", cued)
	semis[k] = s
	every.append(s)
	_solids(s, str(code[0]))
	return s


# The world drawn white where what it draws has the STP bit and black where not,
# for one picture nobody sees: the bit the GPU writes beside a pixel's colour,
# by which a black one of a kept frame is solid or not drawn (capture.gd).
# @port engine -- bit 15 of the frame buffer, as a picture of its own
func stp(on: bool) -> void:
	for s in every:
		s.set_shader_parameter("stp", on)


# @port check -- F2: the darkening off and on, the port's own switch
func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_F2:
		cued = not cued
		for s in every:
			s.set_shader_parameter("cued", cued)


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
