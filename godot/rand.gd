class_name KFRand
extends RefCounted
# The game's one random sequence. rand (0x800796c0) is a thunk into the
# BIOS, A0:2F: next = next * 0x41c64e6d + 0x3039, the answer (next >> 16) &
# 0x7fff. Every caller -- 26 routines in GAME.EXE: the creatures' choices,
# a hit's roll, the experience's, the effects' scatter, the dreams, a drop's
# arrows -- moves the same `next` along, and nothing in the four
# executables seeds it (no srand: A0:30 is called nowhere), so where it
# starts is the BIOS's and a session's own (OpenBIOS keeps it at 0x85ec).
#
# The port kept six -- actors.gd's and audio.gd's of this rule, effects.gd,
# player.gd, levelup.gd, crossing.gd, loot.gd and props.gd asking Godot's
# randi() -- where the game has the one; since 2026-12-24 every one asks
# this. The checks that feed a routine recorded draws still do so through
# their own seams (ai.gd's rand, effects.gd's world.rand(), levelup.gd's
# roll). The seed is 1, the port's; from any state of the game's on the draws
# are the game's, its parts asking in the game's order (tools/recorded.py).
#
# @exe game

static var next := 1


# @orig game:0x800796c0 rand  status:verified -- BIOS A0:2F behind it: the state after each pass of the recordings gone on with, 512 380 of 512 380 (tools/recorded.py --live --frames 100000), and that is the emulator's own BIOS's in the 495 867 frames which are the recordings' to the byte; where it starts is the port's
static func rand() -> int:
	next = (next * 0x41C64E6D + 0x3039) & 0xFFFFFFFF
	return (next >> 16) & 0x7FFF
