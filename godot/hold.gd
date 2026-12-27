extends RefCounted
# The time of a routine that holds the frame it was called in: object_give's
# flight, a light, a talker's animation, a fade. The game draws such a frame
# with render_frame, which waits until four vertical blanks have gone since the
# last (frame_limit, 0x80019614): the first is drawn at once, inside the frame
# that began the hold, and each of the others a fifteenth of a second after.
# The nodes that act a hold out count its frames with this. Until 2026-12-27
# each had a clock that began with the hold, and the first frame came a
# fifteenth late.
#
# @port-file engine -- a hold's frames by Godot's clock
# @exe game

const FRAME := 1.0 / 15.0
const MOST := 0.25                 # seconds caught up with, as player.gd's own

var acc := 0.0
var fresh := true                  # the next frame is a hold's first


# @port engine -- nothing holds: what comes next is a hold's first frame
func rest() -> void:
	fresh = true


# @port engine -- how many of the hold's frames are due after dt more seconds
func due(dt: float) -> int:
	acc = FRAME if fresh else minf(acc + dt, MOST)
	fresh = false
	var n := 0
	while acc >= FRAME:
		acc -= FRAME
		n += 1
	return n
