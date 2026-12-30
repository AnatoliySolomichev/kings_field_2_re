extends RefCounted
# The time of a routine that holds the frame it was called in: object_give's
# flight, a light, a talker's animation, a fade. The game draws such a frame
# with render_frame, which waits until four vertical blanks have gone since the
# last (frame_limit, 0x80019614): the first is drawn at once, inside the frame
# that began the hold, and each of the others a fifteenth of a second after.
# After a page or a menu in the same frame, whose own frames do not go through
# frame_limit, the four are gone by, and the first stands only as long as its
# drawing takes: one to three blanks in the recordings, by what is in view. The
# nodes that act a hold out count its frames with this. Until 2026-12-27 each had a
# clock that began with the hold, and the first frame came a fifteenth late; until
# 2026-12-30 one after a page stood a single blank.
#
# @port-file engine -- a hold's frames by Godot's clock
# @exe game

const FRAME := 1.0 / 15.0
const MOST := 0.25                 # seconds caught up with, as player.gd's own
const GONE_BY := 8                 # the blanks since the last frame drawn by which a page or a menu has been up: a frame of the loop's own never takes so many
const DRAWN := 2                   # and those the drawing of a frame takes after one, more often than not

static var drawn := DRAWN          # the console's own, which livecheck.gd has from the recordings

var acc := 0.0
var fresh := true                  # the next frame is a hold's first
var stands := false                # a hold's last frame is on the screen, and its time not out


# @port engine -- nothing holds: what comes next is a hold's first frame
func rest() -> void:
	fresh = true


# @port engine -- the frame just drawn was a hold's last: it stands its four blanks before anything goes on
func last() -> void:
	stands = true


# @port engine -- whether it still does after dt more seconds; what comes after it is due at once
func standing(dt: float) -> bool:
	if not stands:
		return false
	acc += dt
	stands = acc < FRAME
	fresh = not stands
	return stands


# @port engine -- how many of the hold's frames are due after dt more seconds
func due(dt: float) -> int:
	acc = minf(acc + dt, MOST) if not fresh else FRAME if KFGame.frame_vblanks < GONE_BY else FRAME + (4 - drawn) / 60.0
	fresh = false
	var n := 0
	while acc >= FRAME:
		acc -= FRAME
		n += 1
	return n
