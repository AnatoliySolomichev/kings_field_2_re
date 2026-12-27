extends RefCounted
# A colour as it is to stand on the screen, through what Godot does to one on
# the way there. The Compatibility renderer takes a spatial shader's colour out
# of sRGB and puts it back, by a curve of its own that is quick and not quite
# the inverse: what a shader hands on as 8 of 255 comes out 1, 16 as 12, 24 as
# 21, and from about 48 up nothing is lost. The game is dark, and a spell is
# twenty faint faces one over another, each of which lost that much. SHADER is
# the exact way back through the same curve (measured, and three steps of
# Newton's leave a thousandth of one of the 255), for the last line of a shader.
# @port-file engine -- the GPU's colours unspoilt by Godot's own curve

const SHADER := """
vec3 screen(vec3 c) {
	vec3 want = pow((clamp(c, 0.0, 1.0) + 0.055) / 1.055, vec3(2.4));
	vec3 y = clamp(c, 0.03, 1.0);
	for (int i = 0; i < 3; i++) {
		y -= (y * (y * (y * 0.305306011 + 0.682171111) + 0.012522878) - want)
			/ (y * (y * 0.915918033 + 1.364342222) + 0.012522878);
	}
	return y;
}
"""
