class_name KFMenu
extends Control
# The menu: pause_menu (0x8001a774) on the menu button, its six lines, and the
# "use item" screen with its prompt -- drawn the way the game draws them,
# primitive for primitive (tools/ui.py, FORMATS.md "The menus, as they are
# drawn"), out of the pages ui.json and ui/ hold.
#
# Every screen files sprites and quads into an ordering table: a deeper one is
# drawn first, and within a depth the one filed last first. Here a screen is a
# Dictionary depth -> [primitive], and _draw walks it in that order.
#
#   ui_draw_label   each glyph twice: at (x - 1, y - 1) in the text colour at
#                   depth 2, at (x, y) in the shadow's at depth 3, 7 apart
#   ui_frame        33-square corners and 28-long edges at depth 50 -- a frame
#                   lower than 66 has a middle row of negative height, flipped
#   ui_panel        a list: the rows, the mode's numbers, the frame, the
#                   chosen row's pulsing bar, the button legend
#
# The world stands still while it is up (KFGame.modal). The lists that show
# things turn the chosen one's model behind them (godot/menumodel.gd), its
# faces filed with the screen's own primitives (_model_draw, _draw_poly).
#
# @exe game

const SCREEN_W := 320.0
const SCREEN_H := 240.0
const FRAME_HZ := 60.0              # the menu's own frames: frame_begin/frame_end, no frame_limit
const LABEL_STYLE := "0x8007e570"
const NUMBER_STYLE := "0x8007e564"
const SMALL_STYLE := "0x8007e57c"
const RECORDS := 0x8007E588
const UP := 0x1000
const DOWN := 0x4000
const LEFT := 0x8000
const RIGHT := 0x2000
const USE_WORD := [0x14, 0x12, 0x04, 0xFF]                    # "use"
const STORE_WORD := [0x12, 0x13, 0x0E, 0x11, 0x04, 0xFF]      # "store", ui_prompt's kind 1
const MOVE_WORD := [0x0C, 0x0E, 0x15, 0x04, 0xFF]             # "move", its kind 0xa
const MAKEIT_WORD := [0x0C, 0x00, 0x0A, 0x04, 0x08, 0x13, 0xFF]   # "makeit", its kind 9 (0x80024d64..)
const QTY_WORD := [0x10, 0x13, 0x18, 0xFF]                    # "qty"
const YES_NO_KINDS := [2, 3, 4, 6, 7, 8]                      # ui_prompt's kinds that ask "yes" or "no"
const STORE_LAST := 0x95                                      # the storage's lists run 0..0x95
const CANCEL_WORD := [0x02, 0x00, 0x0D, 0x02, 0x04, 0x0B, 0xFF]   # "cancel"
const MAP_THING := 0x60                                       # the fairy's map (sub_8001babc)
const KEY_THING := 0x85                                       # Ichrius' key, whole (sub_8001c030)
# the lists that turn the chosen thing, and what each names its rows' things by
const MODEL_SCREENS := ["use_item", "equip_list", "button_list", "storage_list", "shop_list", "sage"]
# the screens whose pad is ui_menu_chrome's, which lets the latch go while
# SELECT or START is held
const CHROME_SCREENS := ["use_item", "equip_list", "button_list", "storage_list", "shop_list",
	"sage", "equip", "magic_list", "use_magic", "smith"]
# The equipment's three lists and their prompts, whose loops ask for the
# guide themselves after the chrome (equip_screen_press)
const EQUIP_SCREENS := ["equip_list", "magic_list", "button_list", "equip_prompt", "magic_prompt",
	"button_prompt", "use_magic", "use_magic_prompt"]
# The screens whose loop reads the pad without pad_drain_press first: the
# PAUSE screen (sub_8001a634), the boxes and the waits; and the two views
# (sub_8001babc, sub_8001b5c4), which read it every frame they draw.
const UNDRAINED := ["pause", "load_box", "title_box", "save_box", "load_probe", "loading",
	"title_probe", "save_probe", "saving", "please_wait"]
const EVERY_FRAME := ["map", "paper"]
const WAITING := -2                  # pad_blank: a blank spent in pad_drain_press or a VSync, no frame drawn
const FIRST_THING := 0x5F
const LAST_THING := 0x95
# ui_panel's modes with no count column
const NO_COUNTS := [2, 3, 4, 8, 9, 0x10]
# ui_ratings_page's lines, as its sb's leave the label record for each: two
# spaces, and SLASH, BLOW, STAB, then HOLY, FIRE, EARTH, WIND, WATER MAGIC
# on the offense side; POISON and DARK MAGIC in their places on the defense
const SP2 := [0x7F, 0x7F]
const MAGIC := [0x7F, 0x0C, 0x00, 0x06, 0x08, 0x02]
const R_SLASH := [0x12, 0x0B, 0x00, 0x12, 0x07]
const R_BLOW := [0x01, 0x0B, 0x0E, 0x16]
const R_STAB := [0x12, 0x13, 0x00, 0x01]
const R_HOLY := [0x07, 0x0E, 0x0B, 0x18]
const R_FIRE := [0x05, 0x08, 0x11, 0x04]
const R_EARTH := [0x04, 0x00, 0x11, 0x13, 0x07]
const R_WIND := [0x16, 0x08, 0x0D, 0x03]
const R_WATER := [0x16, 0x00, 0x13, 0x04, 0x11]
const R_POISON := [0x0F, 0x0E, 0x08, 0x12, 0x0E, 0x0D]
const R_DARK := [0x03, 0x00, 0x11, 0x0A]
# ui_equip_page's lines: the range of things each lists, and the slot of
# equip_armour it hands the choice to (line 0 is equip_weapon's)
const EQUIP_RANGES := {0: [0x00, 0x21], 2: [0x33, 0x3E], 3: [0x22, 0x29], 4: [0x2A, 0x32],
	5: [0x3F, 0x47], 6: [0x48, 0x50], 7: [0x51, 0x5E], 8: [0x51, 0x5E]}
const ARMOUR_SLOT := {2: 4, 3: 0, 4: 1, 5: 2, 6: 3, 7: 5, 8: 6}
# ui_status_page's five icons: (working skill, u, CLUT) in the order drawn --
# light, fire, earth, wind, water -- 14 square at v 0xc0 of page 0x1d, depth 0x1e
const SKILL_ICONS := [[4, 0x00, 0x7D04], [0, 0x10, 0x7D44], [1, 0x20, 0x7D84],
	[3, 0x30, 0x7DC4], [2, 0x40, 0x7E04]]
const ICON_PAGE := 0x1D
const ICON_V := 0xC0
const ICON_SIZE := 0xE
const ICON_DEPTH := 0x1E

static var data := {}
# What the screens asked to hear, in the game's order, as tools/ui.py HEARD:
# ui_sound's mode, or ["play", sound, left, right, note, the effects' volume]
# (OPTION 1's sliders), or ["music", left, right]; the menu plays and empties
# it after each pad word (_heard)
static var heard: Array = []
static var tex := {}                # "tpage_clut" -> [solid, semi], the same on every level
var ot := {}                        # the screen being drawn: depth -> [prim]
var look := {"box": 0x78, "text": 0x80, "shadow": 0x30, "pulse": 0,
	"confirm": 3, "cancel": 1, "semi": 1, "bright": 0x80, "pulse2": 0}
var readout := false               # pause_menu's $s2 && $s1: R1 and L1 held at the main page's last word
var state := ""                     # "", "main", "use_item", "prompt", "use_magic", "use_magic_prompt", "equip", ...
var main_sel := 0
var list := {}                      # the use-item screen's list
var spells := {}                    # the use-magic screen's list
var storage_sel := 0                # item_menu's line: store, take out
var stash := {}                     # the storage's list while it is up
# where the four lists' cursors were left (gp+0x18..0x1b) is KFGame.cursors:
# a save carries them
var system_sel := 0                 # menu_system's line
var config := {}                    # BUTTON CONFIG's schemes and row while it is up
var display := {}                   # OPTION 2's five values and row while it is up
var sound := {}                     # OPTION 1's three sliders and row while it is up
var quit_sel := 1                   # QUIT GAME's answer lit
var wait_left := 0                  # menu_system's "please wait": the boxes still to show
var wait_volume := 0                # and the music's volume as it fades (0x8001e63c)
var save_slot := 0                  # menu_save's row's slot, handed to save_to_slot
var save_box := ""                  # the answer save_to_slot shows: CARD_BOXES' "no_card", "failed", "unformatted" or "full"
var load_slot := 0                  # menu_load's row's slot, handed to save_load_slot
var music_paused := false           # menu_load's or menu_save's pause of the music is on
var music_asked := -1               # what that pause asked: -1 the music byte, else gp+0x170's copy
var format_sel := 1                 # card_format_question's answer lit: 0 "yes", 1 "no"
var title := false                  # the title's screen (read_overlay_arg2), with no world under it
var title_arg2 := 0                 # what the title menu chose: 0 NEW, 1 CONTINUE (overlay_arg2)
var title_box := ""                 # the title's box: "required" or "vacant"
var on_title := Callable()          # handed read_overlay_arg2's answer and what save_load_slot read
var talk_st := {}                    # text_pager's talkers, lines and pages
var smith := {}                      # smith_choose's list, and its prompt while it asks
var smith_answer := -1               # the thing it answered, or -1
var sage := {}                       # sage_choose's list
var sage_answer := -1                # its page, or -1
var load_answer := 0                # save_load_slot's answer, which sub_80020e6c's box says
var saves := {}                     # LOAD's list while it is up
var shop := -1                      # the shop a conversation has opened, or -1
var shop_sel := 0                   # its page's line: buy, sell
var stall := {}                     # its list while it is up
var inn := {}                       # the inn a conversation has opened: "n", "sel", "gold"
var guide := {}                     # the guide while it is up: its list, its page, the state it came from
var map_st := {}                    # the fairy's map while it is up: the level, the player, the frames drawn
var paper_st := {}                  # a paper while it is up (things 95, 97..100): the thing, the level, the player
var key_st := {}                    # Ichrius' key's choice while it is up: the place chosen, the frames since a word
var guide_tex := {}                 # ITEM.T's pages, by entry
var prompt_sel := 0
var equip_sel := 0                  # the equipment screen's line
var records_sel := 0                # status/records' line: offense/defense, conversation
var chooser := {}                   # ui_equip_page's list while it is up
var player: Node
var acc := 0.0
var pad_st := pad_state()           # the screens' loop between their reads of the pad (pad_blank)
var pad_screen := ""                # the screen pad_st is of
var over_screen := ""               # the screen at its end, which stands while its last waits go by (state "over")
var over_waits := []                # they, as pad_st's plan has them
var over_then := Callable()         # and what comes after them
var ate := false                    # the thing chosen was eaten among them (_eaten)
var gone := Callable()              # told in the blank a menu goes, as document.gd's
var moved := false                  # gp+0x54: the choice moved this frame
var model_drawn := false            # sub_80025be8 drew the turning model this frame (KFMenuModel)


# The two tables a save carries as GAME.EXE comes off the disc with them, where
# nothing has put others there: shop 0's stock and the guide's.
# @port data -- 0x80080718 and 0x80081780 out of ui.json, 150 bytes each
static func disc_tables() -> void:
	if not load_data():
		return
	if KFGame.shop0.is_empty():
		KFGame.shop0 = PackedByteArray(data["shops"]["stock"].slice(0, 150))
	if KFGame.guide_require.is_empty():
		KFGame.guide_require = PackedByteArray(data["guide_require"])


# @port data -- ui.json and the pages under ui/, tools/ui.py export
static func load_data() -> bool:
	if not data.is_empty():
		return true
	if not FileAccess.file_exists("res://ui.json"):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://ui.json"))
	if typeof(d) != TYPE_DICTIONARY:
		return false
	data = d
	return true


# @port engine -- the pages, and the player for the inventory
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	player = get_node_or_null("../../Player")
	if not load_data():
		return
	visible = false
	if not tex.is_empty():
		return
	var keys: Array = (data["pages"] as Dictionary).keys()
	if KFMenuModel.load_models():
		keys.append_array(KFMenuModel.doc["pages"])
	for key in keys:
		var pair := []
		for part in ["_solid", "_semi"]:
			var path := "res://ui/%s%s.png" % [key, part]
			pair.append(load(path) if ResourceLoader.exists(path) else null)
		tex[key] = pair


# -- the drawing, as tools/ui.py has it ---------------------------------------

# @port helper -- a descriptor of 0x8007e588 and its neighbours: tpage, clut, u, v, w, h
static func rec(addr) -> Array:
	var key: String = addr if addr is String else "0x%x" % int(addr)
	return data["records"][key]


# @port helper -- grey: the colour byte in all three channels
static func grey(v: int) -> int:
	v &= 0xFF                           # the solid panel's text is below 0 past a brightness of 0xe0
	return v | (v << 8) | (v << 16)


# @port helper -- AddPrim: at the head of the depth's list
static func add(o: Dictionary, depth: int, p: Dictionary) -> void:
	if not o.has(depth):
		o[depth] = []
	(o[depth] as Array).append(p)


# ui_set_tpage (0x80027610): the page, filed one deeper than what uses it.
# @orig game:0x80027610 ui_set_tpage  status:verified -- every word's picture against the game's own run whole: tools/worldframe.py --only menu, 18 208 of 18 208 frames over all 28 levels; filed a depth off, two of three levels part ways
static func set_tpage(o: Dictionary, depth: int, tpage: int) -> void:
	add(o, depth + 1, {"kind": "tpage", "tpage": tpage})


# @port helper -- SetSprt's fields as tools/gpuframe.py reads them back
static func sprite(x: int, y: int, w: int, h: int, u: int, v: int, clut: int, col: int) -> Dictionary:
	return {"kind": "sprite", "x": x, "y": y, "w": w, "h": h, "u": u & 0xFF,
		"v": v & 0xFF, "clut": clut, "rgb": col}


# ui_prim_quad (0x80027494): (x, y) (x+w, y) (x, y+h) (x+w, y+h), a height
# below 0 flipping it.
# @orig game:0x80027494 ui_prim_quad  status:verified -- tools/ui.py, 116 of 116 primitives of inv1 and inv2
static func quad(x: int, y: int, w: int, h: int, u: int, v: int, uw: int, vh: int,
		tpage: int, clut: int, col: int, semi: int) -> Dictionary:
	return {"kind": "quad", "pts": [[x, y], [x + w, y], [x, y + h], [x + w, y + h]],
		"uvs": [[u & 0xFF, v & 0xFF], [(u + uw) & 0xFF, v & 0xFF],
			[u & 0xFF, (v + vh) & 0xFF], [(u + uw) & 0xFF, (v + vh) & 0xFF]],
		"tpage": tpage, "clut": clut, "rgb": col, "semi": semi != 0}


# @orig game:0x800261dc ui_draw_label  status:verified -- tools/ui.py against inv1 and inv2
static func draw_label(o: Dictionary, lk: Dictionary, style: Array, x: int, y: int,
		glyphs: Array, text := -1) -> void:
	set_tpage(o, 3, int(style[0]))
	var col := grey(int(lk["text"])) if text < 0 else text
	var i := 0
	for g in glyphs:
		if int(g) == 0xFF:
			break
		var u := (int(g) & 0xF) << 3
		var v := (int(g) >> 4) * 15
		add(o, 2, sprite(x + 7 * i - 1, y - 1, int(style[4]), int(style[5]), u, v, int(style[1]), col))
		add(o, 3, sprite(x + 7 * i, y, int(style[4]), int(style[5]), u, v, int(style[1]), grey(int(lk["shadow"]))))
		i += 1


# @orig game:0x8002636c ui_draw_number  status:verified -- tools/ui.py against inv1 and inv2
static func draw_number(o: Dictionary, lk: Dictionary, style: Array, x: int, y: int, chars: Array) -> void:
	set_tpage(o, 3, int(style[0]))
	var i := 0
	for c in chars:
		if int(c) == 0xFF:
			break
		var u := int(style[2]) if int(c) < 0xB else int(style[2]) + 7
		var v := int(c) * 15 if int(c) < 0xB else (int(c) - 0xB) * 15
		add(o, 2, sprite(x + 7 * i - 1, y - 1, int(style[4]), int(style[5]), u, v, int(style[1]), grey(int(lk["text"]))))
		add(o, 3, sprite(x + 7 * i, y, int(style[4]), int(style[5]), u, v, int(style[1]), grey(int(lk["shadow"]))))
		i += 1


# number_digits: value as n digits right-aligned, the rest 0xa (fill 0) or
# 0, the prefixes of modes 1 to 5; a negative value's digits its remainders
# towards 0 as bytes, so -1 is one 0xff, the string's end.
# @orig game:0x800277c0 number_digits  status:verified -- through the game's own ui_panel in every mode (tools/ui.py panel_modes_check), -1 and seven-digit values in six among them
static func number_digits(value: int, n: int, fill: int, mode: int) -> Array:
	var ln := n + int({1: 1, 2: 1, 3: 2, 5: 2, 4: 3}.get(mode, 0))
	var out := []
	for _i in ln:
		out.append(0xA if fill == 0 else 0)
	out.append(0xFF)
	var last := ln - 1
	match mode:
		1:
			out[0] = 0x13
		2:
			out[ln - 1] = 0xD
			last = ln - 2
		3:
			out[0] = 0xF
			out[1] = 0x10
		4:
			out[0] = 0xC
			out[1] = 0x12
			out[2] = 0x10
		5:
			out[0] = 0xE
			out[1] = 0x11
	var i := last
	while i >= 0:
		out[i] = (value % 10) & 0xFF        # towards 0, as the CPU divides: -1 leaves 0xff, the string's end
		value /= 10
		if value == 0:
			break
		i -= 1
	return out


# @orig game:0x80025f38 ui_label_plate  status:verified -- tools/ui.py against inv1 and inv2
static func label_plate(o: Dictionary, lk: Dictionary, r: Array, x: int, y: int) -> void:
	add(o, 50, quad(x - 6, y - 6, int(r[4]), int(r[5]), int(r[2]), int(r[3]), int(r[4]), int(r[5]),
		int(r[0]), int(r[1]), grey(int(lk["box"])), int(lk["semi"])))


# @port helper -- ui_panel's pulse: the chosen row's colours from gp+0x4c
static func bar_colour(lk: Dictionary) -> Array:
	var a := int(lk["pulse"])
	var b := int(lk["box"])
	if a < 0x30:
		return [a + b, (a >> 1) + b]
	return [b + 0x5F - a, b + 0x2F - (a >> 1)]


# sub_80026020 (rec, label, pulse): a plate in the pulsing colour -- of the
# selection's pulse (gp+0x4c) for every caller but ui_display_values, which hands
# it the second (gp+0x50, lk["pulse2"]).
# @orig game:0x80026020 sub_80026020  status:verified -- every word's picture against the game's own run whole: tools/worldframe.py --only menu, 18 208 of 18 208 frames over all 28 levels; a pixel off or in the other pulse it fails
static func lit_plate(o: Dictionary, lk: Dictionary, r: Array, x: int, y: int, pulse := -1) -> void:
	var c: Array = bar_colour(lk)
	if pulse >= 0:
		c = bar_colour({"pulse": pulse, "box": lk["box"]})
	add(o, 50, quad(x - 6, y - 6, int(r[4]), int(r[5]), int(r[2]), int(r[3]), int(r[4]), int(r[5]),
		int(r[0]), int(r[1]), int(c[0]) | (int(c[0]) << 8) | (int(c[1]) << 16), int(lk["semi"])))


# @orig game:0x80026158 sub_80026158  status:verified -- every word's picture against the game's own run whole: tools/worldframe.py --only menu, 18 208 of 18 208 frames over all 28 levels, the solid look among them
static func dim_label(o: Dictionary, lk: Dictionary, style: Array, x: int, y: int, glyphs: Array) -> void:
	var col := 0x57 | (0x57 << 8) | ((int(lk["text"]) & 0xFF) << 16)
	if int(lk["semi"]) == 0:
		col = 0x47 | (0x47 << 8) | (0x57 << 16)
	draw_label(o, lk, style, x, y, glyphs, col)


# @orig game:0x80026acc ui_frame  status:verified -- tools/ui.py, the list's 30 pieces in inv1 and inv2
static func frame(o: Dictionary, lk: Dictionary, x: int, y: int, w: int, h: int) -> void:
	var col := grey(int(lk["box"]))
	var semi := int(lk["semi"])
	var s5 := x
	var s6 := y
	var t0 := h - 0x42
	var k := 9
	for s4 in 6:
		if s4 == 3:
			s5 = x
			k += 3
			s6 = s6 + 0x21 + (t0 if t0 >= 0 else 0)
		var r: Array = rec(RECORDS + 12 * k)
		var s3: int
		var fv: int
		if s4 >= 3 and t0 < 0:
			s3 = h - 0x21
			fv = int(r[3]) + 0x42 - h
		else:
			s3 = int(r[5])
			fv = int(r[3])
		var s0 := int(r[4])
		var s2 := w - 0x42
		while true:
			add(o, 50, quad(s5, s6, s0, s3, int(r[2]), fv, s0, s3, int(r[0]), int(r[1]), col, semi))
			s5 += s0
			if s4 != 1 and s4 != 4:
				break
			s2 -= s0
			if s2 == 0:
				break
			if s2 < s0:
				s0 = s2
		k += 1
	var left := t0
	s6 = y + 0x21
	while true:
		var s3 := 0
		for kk in [12, 13, 14]:
			var r: Array = rec(RECORDS + 12 * kk)
			s3 = int(r[5]) if not left < int(r[5]) else left
			var s0 := int(r[4])
			var s2 := w - 0x42
			if kk == 12:
				s5 = x
			while true:
				add(o, 50, quad(s5, s6, s0, s3, int(r[2]), int(r[3]), s0, s3, int(r[0]), int(r[1]), col, semi))
				s5 += s0
				if kk != 13:
					break
				s2 -= s0
				if s2 == 0:
					break
				if s2 < s0:
					s0 = s2
		s6 += 0x1C
		left -= s3
		if left == 0:
			break


# @orig game:0x800269c0 ui_button  status:verified -- tools/ui.py against inv1 and inv2
static func button(o: Dictionary, lk: Dictionary, x: int, y: int, b: int) -> void:
	var r: Array = rec(RECORDS + 12 * 3)
	set_tpage(o, 6, int(r[0]))
	var s0 := (int(lk["bright"]) - 0x80) >> 1 if int(lk["bright"]) > 0x80 else 0
	add(o, 6, sprite(x, y, int(r[4]), int(r[5]), int(r[2]) + (b << 4), int(r[3]), int(r[1]), grey(s0 + 0x70)))


# ui_small_text (x, y, ascii, shadow, row): lower-case ASCII in 8 x 8
# letters, at depth 5 -- or, shadowed, in the text colour a pixel up and left
# at depth 5 over the shadow's at depth 6; row 1 takes the letters 16 lower.
# @orig game:0x80026570 ui_small_text  status:verified -- tools/ui.py against inv1 and inv2; the shadowed form through options_check, 112 of 112 frames of the game's own options_screen
static func small_text(o: Dictionary, lk: Dictionary, x: int, y: int, text: Array,
		shadow := 0, row := 0) -> void:
	var r: Array = rec(SMALL_STYLE)
	set_tpage(o, 6, int(r[0]))
	var s0 := ((int(lk["bright"]) - 0x80) >> 1 if int(lk["bright"]) > 0x80 else 0) + 0x70
	var s6 := 16 if row > 0 else 0
	var i := 0
	for ch in text:
		var u := int(r[2]) + (int(ch) - 0x61) * int(r[4])
		if shadow == 0:
			add(o, 5, sprite(x + 8 * i, y, int(r[4]), int(r[5]), u, int(r[3]) + s6, int(r[1]), grey(s0)))
		else:
			add(o, 5, sprite(x + 8 * i - 1, y - 1, int(r[4]), int(r[5]), u, int(r[3]) + s6,
				int(r[1]), grey(int(lk["text"]))))
			add(o, 6, sprite(x + 8 * i, y, int(r[4]), int(r[5]), u, int(r[3]) + s6,
				int(r[1]), grey(int(lk["shadow"]))))
		i += 1


# The legend under a list (ui_panel's tail, 0x80025a2c).
# @orig game:0x80025a2c ui_panel+0x5c4  status:verified -- the three-button legend of inv1 and inv2; the two-button one transcribed
static func legend(o: Dictionary, lk: Dictionary, two: bool) -> void:
	var words: Dictionary = data["words"]
	if two:
		button(o, lk, 0x5F, 0xD6, int(lk["confirm"]))
		small_text(o, lk, 0x69, 0xD6, words["select"])
		button(o, lk, 0xA0, 0xD6, int(lk["cancel"]))
		small_text(o, lk, 0xAA, 0xD6, words["return"])
		return
	button(o, lk, 0x42, 0xD6, int(lk["confirm"]))
	small_text(o, lk, 0x4C, 0xD6, words["select"])
	button(o, lk, 0x83, 0xD6, 0)
	small_text(o, lk, 0x8D, 0xD6, words["guide"])
	button(o, lk, 0xBC, 0xD6, int(lk["cancel"]))
	small_text(o, lk, 0xC6, 0xD6, words["return"])


# ui_panel (0x80025468): the title, the rows, the frame, the chosen row's bar
# and the legend. Mode 3 puts a second name 0x54 to the right of each row's
# (the equipment screen's), every mode but 2, 3, 4, 8, 9 and 0x10 the count
# "x N" at x + 0xe9; the legend is two buttons for modes 3, 8, 9 and 12 and
# with flag 0x8000; modes 2 and 4 the cost behind the MP sign, one arm (.L8)
# for both; the shops' 0xa, 0xb, 0xd, 0xe and 0xf the price. The names step
# by the label's length (+0x23), which every list has at 0x18.
# @orig game:0x80025468 ui_panel  status:verified -- every mode from 0 to 0x12 with and without 0x8000, any list (the label's length 0x18, as every list's): tools/ui.py panel_modes_check, 380 of 380 frames of the game's own over menu1, primitive for primitive; and the screens' own, 116 of 116 primitives of inv1 and inv2, panel_check 160 of 160, load_check, shop_check; the self-test this to it
static func panel(o: Dictionary, lk: Dictionary, s: Dictionary, mode: int) -> void:
	var style: Array = rec(LABEL_STYLE)
	var m := mode & 0xFFF
	if not (s["title"] as Array).is_empty():
		label_plate(o, lk, rec(RECORDS + 12 * 2), int(s["tx"]), int(s["ty"]))
		draw_label(o, lk, style, int(s["tx"]), int(s["ty"]), s["title"])
	for row in int(s["rows"]):
		if row >= int(s["count"]):
			break
		var k := int(s["first"]) + row
		var x := int(s["x"]) + 0xD
		var y := int(s["y"]) + 8 + (row << 4)
		draw_label(o, lk, style, x, y, (s["names"][k] as Array).slice(0, int(s["length"])))
		if m == 3:
			draw_label(o, lk, style, x + 0x54, y,
				(s["names2"][k] as Array).slice(0, 0x18) + [0xFF])
		if (m == 2 or m == 4) and int(s["costs"][k]) != -1:
			# .L8, for modes 2 and 4 alike: the u32 column (+0x30), three
			# digits behind the MP sign
			x += 0xCE
			draw_number(o, lk, rec(NUMBER_STYLE), x, y,
				number_digits(int(s["costs"][k]), 3, 0, 3))
		if m in [0xA, 0xB, 0xD, 0xE, 0xF]:
			# .L6, the shops' modes: the u32 column (+0x30), the price, in six
			# digits and the G behind at x + 0xa1, with no -1 test
			x += 0xA1
			draw_number(o, lk, rec(NUMBER_STYLE), x, y, number_digits(int(s["costs"][k]), 6, 0, 2))
		if m == 8 or m == 9:
			# .L9: the u32 column (+0x30) in seven digits behind its prefix at
			# x + 0x73 unless -1, then the u8 one (+0x2c) in three at 0x5b on
			# unless 0xff -- LOAD's EXP and LV
			if int(s["costs"][k]) != -1:
				x += 0x73
				draw_number(o, lk, rec(NUMBER_STYLE), x, y, number_digits(int(s["costs"][k]), 7, 0, 4))
			if int(s["counts"][k]) != 0xFF:
				x += 0x5B
				draw_number(o, lk, rec(NUMBER_STYLE), x, y, number_digits(int(s["counts"][k]), 3, 0, 5))
		if m == 0x10:
			# .L14: the thing's count, then a spell's cost, each moving the
			# place on from where the last left it
			if int(s["counts"][k]) != 0xFF:
				x += 0xDC
				draw_number(o, lk, rec(NUMBER_STYLE), x, y,
					number_digits(int(s["counts"][k]), 2, 0, 1))
			if int(s["costs"][k]) != -1:
				x += 0xCE
				draw_number(o, lk, rec(NUMBER_STYLE), x, y,
					number_digits(int(s["costs"][k]), 3, 0, 3))
		if not (m in NO_COUNTS) and int(s["counts"][k]) != 0xFF:
			draw_number(o, lk, rec(NUMBER_STYLE), int(s["x"]) + 0xE9, y,
				number_digits(int(s["counts"][k]), 2, 0, 1))
	frame(o, lk, int(s["x"]), int(s["y"]), 0x10A, (int(s["rows"]) << 4) | 0xC)
	for row in int(s["rows"]):
		if row != int(s["sel_row"]):
			continue
		var c: Array = bar_colour(lk)
		var r: Array = rec(RECORDS + 12 * 8)
		add(o, 49, quad(int(s["x"]) + 6, int(s["y"]) + (row << 4) + 5, int(r[4]), int(r[5]),
			int(r[2]), int(r[3]), int(r[4]), int(r[5]), int(r[0]), int(r[1]),
			int(c[0]) | (int(c[0]) << 8) | (int(c[1]) << 16), 1))
	if m == 7:
		quantity(o, lk, int(s.get("qty", 1)))
	elif m in [0xA, 0xB, 0xE]:
		quantity(o, lk, int(s.get("qty", 1)), int(s.get("gold", 0)))
	elif m == 0xD:
		gold_readout(o, lk, int(s.get("gold", 0)))
	legend(o, lk, m in [3, 8, 9, 0xC] or (mode & 0x8000) != 0)


# ui_quantity (0x80025db8), ui_panel's after the bar: a plate at (0xb7, 0x2e)
# with "QTY" on it and the quantity (gp+0x48) in two digits 0x54 to the
# right -- its 0, mode 7's; its 1, the shops' 0xa, 0xb and 0xe, draws the gold
# first (gold >= 0) and the plate at y 0x4a.
# @orig game:0x80025db8 ui_quantity  status:verified -- tools/ui.py quantity, through the game's own ui_panel: mode 7 40 of 40 frames (panel_check), modes 0xa and 0xb with the gold (shop_check)
static func quantity(o: Dictionary, lk: Dictionary, qty: int, gold := -1) -> void:
	var y := 0x2E
	if gold >= 0:
		gold_readout(o, lk, gold)
		y = 0x4A
	label_plate(o, lk, rec(RECORDS + 12 * 2), 0xB7, y)
	draw_label(o, lk, rec(LABEL_STYLE), 0xB7, y, QTY_WORD)
	draw_number(o, lk, rec(NUMBER_STYLE), 0xB7 + 0x54, y, number_digits(qty, 2, 0, 1))


const GOLD_WORD := [0x06, 0x0E, 0x0B, 0x03, 0xFF]           # "gold"


# sub_80025e80: a plate at (0xb7, 0x2e) with "GOLD" on it and the gold in
# seven digits behind its G, 0x31 to the right -- mode 0xd's, and ui_quantity(1)'s first.
# @orig game:0x80025e80 ui_gold  status:verified -- tools/ui.py gold_readout, through the game's own ui_panel in the shops' modes (shop_check, 45 of 45 frames)
static func gold_readout(o: Dictionary, lk: Dictionary, gold: int) -> void:
	label_plate(o, lk, rec(RECORDS + 12 * 2), 0xB7, 0x2E)
	draw_label(o, lk, rec(LABEL_STYLE), 0xB7, 0x2E, GOLD_WORD)
	draw_number(o, lk, rec(NUMBER_STYLE), 0xB7 + 0x31, 0x2E, number_digits(gold, 7, 0, 2))


# item_list (0x8001aea4): the things first..last carried in inventory_a --
# 95..149 for "use item", a line's range for the equipment.
# @orig game:0x8001aea4 item_list  status:verified -- tools/routines.py item_list_cases, 300 of 300 calls of the game's own over strewn packs and ranges: the answer, the ids and the counts (the names by the same ids); the 0xff after the counts is the port's own, taken off or never read past the count by the callers; the self-test
static func item_list(inv: PackedByteArray, first := FIRST_THING, last := LAST_THING) -> Dictionary:
	var names := []
	var counts := []
	var ids := []
	for i in range(first, last + 1):
		if int(inv[i]) != 0:
			names.append(data["names"][i])
			counts.append(int(inv[i]))
			ids.append(i)
	counts.append(0xFF)
	return {"names": names, "counts": counts, "ids": ids}


# ui_menu_label(0, 0) and sub_80027728: the list under "use item" -- x 27,
# y 147, three rows -- its selection held to it, the first row and the bar.
# @orig game:0x80027688 ui_menu_label  status:verified -- the list's place in inv1 and inv2
static func use_item_list(inv: PackedByteArray, selected: int) -> Dictionary:
	var l := item_list(inv)
	var title: Array = data["labels"][0][0][2]
	var s := {"tx": 0x1F, "ty": 0x20, "title": title, "x": 0x1B, "y": 0x93, "rows": 3,
		"length": 0x18, "count": (l["ids"] as Array).size(), "names": l["names"],
		"counts": l["counts"], "ids": l["ids"], "sel": 0, "first": 0, "sel_row": 0}
	place(s, selected)
	return s


# list_place: the selection held to the list, the first row shown and the
# bar's row worked out from it; the index as its low byte, an empty list left
# as it was.
# @orig game:0x80027728 list_place  status:verified -- tools/routines.py list_place_cases, 300 of 300 calls of the game's own over strewn counts, rows, indices and what the list held before; the self-test
static func place(s: Dictionary, selected: int) -> void:
	var n := int(s["count"]) & 0xFF
	if n == 0:
		return
	var rows := int(s["rows"]) & 0xFF
	var sel := selected & 0xFF
	if n - 1 < sel:
		sel = n - 1
	s["sel"] = sel
	if n - sel < rows:
		if n < rows:
			s["first"] = 0
			s["sel_row"] = sel
		else:
			s["first"] = n - rows
			s["sel_row"] = sel - (n - rows)
	else:
		s["first"] = sel
		s["sel_row"] = 0


# @port helper -- a sound asked for, into heard
static func hear(c) -> void:
	heard.append(c)


# ui_menu_chrome's up and down (0x800223a4..0x800224d0): the selection
# moves one, the bar with it until it reaches the edge of the rows shown and
# then the rows under it; past either end it goes round -- to the last, the
# rows showing the end of the list, or to the first.
# @orig game:0x800223a4 ui_menu_chrome+0xa8  status:verified -- the up and down: the rows shown after them as inv3 holds them, and through chrome_pad 200 of 200 runs of the storage as the game's own (storage_check); the sound (0xc) not here
static func chrome_move(s: Dictionary, press: int) -> bool:
	var n := int(s["count"])
	var rows := int(s["rows"])
	if n == 0:
		return false
	if press & UP:
		if int(s["sel"]) != 0:
			s["sel"] = int(s["sel"]) - 1
			if int(s["sel_row"]) != 0:
				s["sel_row"] = int(s["sel_row"]) - 1
			else:
				s["first"] = int(s["first"]) - 1
		else:
			s["sel"] = n - 1
			if n < rows:
				s["first"] = 0
				s["sel_row"] = n - 1
			else:
				s["first"] = n - rows
				s["sel_row"] = rows - 1
		return true
	if press & DOWN:
		if int(s["sel"]) < n - 1:
			s["sel"] = int(s["sel"]) + 1
			if int(s["sel_row"]) == rows - 1:
				s["first"] = int(s["first"]) + 1
			else:
				s["sel_row"] = int(s["sel_row"]) + 1
		else:
			s["sel"] = 0
			s["first"] = 0
			s["sel_row"] = 0
		return true
	return false


# equip_names (0x8001c9c0): the equipment screen's ten names -- the weapon,
# magic A, the shield, head, body, arms, feet, the two items, and the
# button's spell or, with none, its thing; a spell's name for magic A and a
# spell on the button, a thing's otherwise, 0xff for nothing.
# @orig game:0x8001c9c0 equip_names  status:verified -- tools/routines.py equip_names_cases, 300 of 300 calls of the game's own over the weapon, the three in hand and the seven worn strewn, 0xff often: the ten names byte for byte, the first byte alone for nothing; the self-test
static func equip_names(st: Dictionary) -> Array:
	var out := []
	var ids := equip_ids(st)
	for i in ids.size():
		var ident := int(ids[i])
		if ident == 0xFF:
			out.append([0xFF])
		elif i == 1 or (i == 9 and int(st["spell_b"]) != 0xFF):
			out.append(data["equip"]["spells"][ident])
		else:
			out.append(data["names"][ident])
	return out


# @port helper -- equip_names' ten bytes, out of the player's slots
static func equip_ids(st: Dictionary) -> Array:
	var w: Array = st["worn"]
	var last := int(st["spell_b"]) if int(st["spell_b"]) != 0xFF else int(st["item_b"])
	return [int(st["weapon"]), int(st["spell_a"]), int(w[2]), int(w[0]), int(w[1]),
		int(w[3]), int(w[4]), int(w[5]), int(w[6]), last]


# menu_equipment (0x8001c7a8): ui_menu_label's list with no title, ten rows
# from x 0x1b, y 0x23 -- the headings and, in mode 3, the names beside them.
# @orig game:0x8001c7a8 menu_equipment  status:verified -- the ten lines, drawn as the game draws them (equip1, equip4: 4 of 4 buffers); its loop (menu.gd _step's "equip": the chrome, the confirm's sound, each line's screen) run whole with the screens under it against the game's own, tools/ui.py equip_screens_check (500 of its 2500 runs), the self-test the screens' presses to it
static func equipment_list(st: Dictionary, sel: int) -> Dictionary:
	return {"tx": 0, "ty": 0x20, "title": [], "x": 0x1B, "y": 0x23, "rows": 10,
		"length": 0x18, "count": 10, "sel": sel, "first": 0, "sel_row": sel,
		"names": data["equip"]["headings"], "names2": equip_names(st),
		"counts": [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]}


# ui_equip_page's list (0x8001cbb8) for a line: what is carried in its range
# and "TAKE OFF", the other item line's thing counted one less, the
# selection on what is worn now -- under ui_menu_label's title "EQUIPMENT".
# @orig game:0x8001cbb8 ui_equip_page  status:verified -- whole: the list, the list and prompt drawn as the game draws them (equip2, equip3: 4 of 4 buffers), and its loop (equip_screen_press: the chrome, the confirm's sound, the prompt, the guide, the equipping) run whole against the game's own, tools/ui.py equip_screens_check; the turning model -- the pick past "take off" alone, a frame each (menu.gd _model_frame), let go on the way out. The other item slot's thing the game holds one less in inventory_a while the page is up (0x8001cd10, given back at 0x8001d07c); the port counts it in a copy, which nothing tells apart
static func equip_list(inv: PackedByteArray, line: int, st: Dictionary) -> Dictionary:
	var counted := inv.duplicate()
	if line == 7 or line == 8:
		var other := int(st["worn"][6 if line == 7 else 5])
		if other != 0xFF:
			counted[other] = int(counted[other]) - 1
	var range_: Array = EQUIP_RANGES[line]
	var l := item_list(counted, int(range_[0]), int(range_[1]))
	var names: Array = l["names"]
	var ids: Array = l["ids"]
	var counts: Array = l["counts"]
	counts.pop_back()
	names.append(data["equip"]["take_off"])
	counts.append(0xFF)
	ids.append(0xFF)
	var now := int(equip_ids(st)[line])
	var sel := 0
	for i in ids.size() - 1:
		if int(ids[i]) == now:
			sel = i
			break
	var s := {"tx": 0x1F, "ty": 0x20, "title": data["labels"][0][2][2], "x": 0x1B,
		"y": 0x93, "rows": 3, "length": 0x18, "count": ids.size(), "names": names,
		"counts": counts, "ids": ids, "sel": 0, "first": 0, "sel_row": 0, "line": line,
		"screen": "equip", "mode": 0, "prompt": 0, "qty": 1}
	place(s, sel)
	return s


# sub_8001c6c0: the names, MP costs and ids of the spells first..last whose
# record's +0 is 1 -- `table` the 96 records' bytes.
# @orig game:0x8001c6c0 sub_8001c6c0  status:verified -- through panel_check's lists, 80 of 80 frames of the game's own ui_panel
static func spell_rows(table: PackedByteArray, first: int, last: int) -> Dictionary:
	var names := []
	var costs := []
	var ids := []
	for k in range(first, last + 1):
		if int(table[24 * k]) == 1:
			names.append(data["equip"]["spells"][k])
			costs.append(int(table[24 * k + 0x16]) | (int(table[24 * k + 0x17]) << 8))
			ids.append(k)
	return {"names": names, "costs": costs, "ids": ids}


# menu_use_magic's list (0x8001c48c): the healing and protecting spells
# 0x17..0x1e unlocked, their MP beside them in mode 2, under ui_menu_label(0,
# 1)'s title "USE MAGIC" -- four rows from y 0x83, no "TAKE OFF" -- the
# selection where gp+0x19 left it (list_place).
# @orig game:0x8001c48c menu_use_magic  status:verified -- whole: the list up to list_place, 40 of 40 as the game's own builds it over menu1 (tools/ui.py panel_check), and its loop (equip_screen_press, menu.gd _step's "use_magic"), 2000 of 2000 runs of the game's own (use_magic_check); the self-test both to them
static func use_magic_list(table: PackedByteArray, cursor: int) -> Dictionary:
	var r := spell_rows(table, 0x17, 0x1E)
	var ids: Array = r["ids"]
	var s := {"tx": 0x1F, "ty": 0x20, "title": data["labels"][0][1][2], "x": 0x1B,
		"y": 0x83, "rows": 4, "length": 0x18, "count": ids.size(), "names": r["names"],
		"costs": r["costs"], "counts": [], "ids": ids, "sel": 0, "first": 0, "sel_row": 0,
		"screen": "use_magic", "mode": 0, "prompt": 0, "qty": 1}
	place(s, cursor)
	return s


# item_list_unheld (0x8001af88): item_list's names, counts and ids, but a thing worn or held
# -- the weapon (0x801b25af), the seven worn bytes 0x801b25d4..da, the
# button's thing (0x801b25ad) -- counted one less, two less when both item
# slots (d9, da) hold it, and left out when that leaves none.
# @orig game:0x8001af88 item_list_unheld  status:verified -- through storage_check, 200 of 200 lists as the game's own builds them over menu1
static func store_rows(inv: PackedByteArray, st: Dictionary) -> Dictionary:
	var w: Array = st["worn"]
	var held := [int(st["weapon"]), int(st["item_b"])]
	for b in w:
		held.append(int(b))
	var names := []
	var counts := []
	var ids := []
	for i in STORE_LAST + 1:
		var c := int(inv[i])
		if c == 0:
			continue
		if i in held:
			c = (c - 2 if i == int(w[5]) and i == int(w[6]) else c - 1) & 0xFF
		if c == 0:
			continue
		names.append(data["names"][i])
		counts.append(c)
		ids.append(i)
	return {"names": names, "counts": counts, "ids": ids}


# item_menu's two lists, under ui_menu_label(2, which): "STORE" (0,
# menu_store) the things carried as item_list_unheld counts them, "TAKE OUT"
# (1, menu_take_out) the things in storage, inventory_b, as item_list does;
# three rows from y 0x93, the selection where gp+0x1a or gp+0x1b left it, the
# quantity 1 as ui_menu_label leaves it.
# @orig game:0x8001dee4 menu_store  status:verified -- whole: "store", the list 200 of 200 as the game's own builds it and runs of pad words through storage_press as the game's own runs them, over menu1 (tools/ui.py storage_check, the model stood in for there), the guide, and the turning model -- picked as the list comes up, a frame each (menu.gd _model_frame); the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, STORE
# @orig game:0x8001e1b4 menu_take_out  status:verified -- whole: "take out", as menu_store, its list and pad verified by the same check; the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, TAKE OUT
static func storage_list(which: int, inv: PackedByteArray, st: Dictionary, cursor: int) -> Dictionary:
	var l := store_rows(inv, st) if which == 0 else item_list(inv, 0, STORE_LAST)
	var counts: Array = l["counts"]
	if which == 1:
		counts.pop_back()
	var n := (l["ids"] as Array).size()
	var costs := []
	for k in n:
		costs.append(-1)
	var s := {"tx": 0x1F, "ty": 0x20, "title": data["labels"][2][which][2], "x": 0x1B,
		"y": 0x93, "rows": 3, "length": 0x18, "count": n, "names": l["names"],
		"counts": counts, "costs": costs, "ids": l["ids"], "which": which, "qty": 1,
		"mode": 0, "prompt": 0, "sel": 0, "first": 0, "sel_row": 0}
	place(s, cursor)
	return s


# One pad word on the storage's list: while the list is up (s["mode"] 0)
# its ui_menu_chrome with kind 2 -- the confirm refused, back to the list,
# when the chosen row's count is under the quantity or the other side would
# reach 100 -- and while ui_prompt(s, 1 or 0xa, 7) asks (mode 1, s["prompt"]
# the answer lit) "STORE" or "MOVE", and "CANCEL" back to the list. The first
# answer moves the quantity across. -0x63 while the screen is up, -1 when it
# goes, or the id of the thing moved.
# @orig game:0x8001dfcc menu_store+0xe8  status:verified -- whole: its loop, tools/ui.py storage_press verified, storage_check 200 of 200 runs of both screens as the game's own, the sounds among them, the self-test this to it; the guide and the turning model are menu.gd's _open_guide and _model_frame over storage_list's rows; the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, STORE
# @orig game:0x8001e29c menu_take_out+0xe8  status:verified -- whole: the same loop, take out's, verified with it; its guide and model likewise through _open_guide and _model_frame; the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, TAKE OUT
static func storage_press(s: Dictionary, press: int, inv_a: PackedByteArray,
		inv_b: PackedByteArray, confirm: int, cancel: int) -> int:
	if int(s["mode"]) == 1:
		var r := prompt_press(int(s["prompt"]), press, confirm, cancel)
		s["prompt"] = int(r[0])
		if r[1] == null:
			return -0x63
		if int(r[1]) == 0:
			var i := int(s["ids"][int(s["sel"])])
			var q := int(s["qty"])
			if int(s["which"]) == 0:
				inv_a[i] = (int(inv_a[i]) - q) & 0xFF
				inv_b[i] = (int(inv_b[i]) + q) & 0xFF
			else:
				inv_a[i] = (int(inv_a[i]) + q) & 0xFF
				inv_b[i] = (int(inv_b[i]) - q) & 0xFF
			return i
		s["mode"] = 0
		return -0x63
	var c := chrome_pad(s, press, 2, confirm, cancel, s["ids"])
	if int(c[1]) == -1:
		return -1
	if int(c[0]) == 1:
		var k := int(s["sel"])
		var other := inv_b if int(s["which"]) == 0 else inv_a
		if not (int(s["counts"][k]) < int(s["qty"]) \
				or int(other[int(s["ids"][k])]) + int(s["qty"]) >= 0x64):
			hear(0xD)
			s["mode"] = 1
			s["prompt"] = 0
		else:
			hear(0xE)
	return -0x63


# ui_menu_chrome (0x800222fc), whole: one word read, one thing done, in
# this order -- an empty list goes at any button; UP and DOWN move the
# selection (chrome_move) and, for a list that names its rows' things
# (`ids`, the game's a1), pick the new row's thing for the turning model,
# which puts the quantity back to 1 (menu_model_pick); RIGHT raises the
# quantity (s["qty"], gp+0x48) -- with kind 2 (the storage, selling) while
# the chosen row's count holds one more, with kind 1 (buying) while the gold
# pays for one more at the row's price and what is carried stays under 100
# with it -- and with any kind LEFT lowers it to no less than 1; the confirm
# asks (mode 1), the cancel leaves (-1). Then, whatever was done, SELECT or
# START held turns or moves the model (KFMenuModel.chrome_turn).
# [mode, result -0x63 or -1].
# @orig game:0x800222fc ui_menu_chrome  status:verified -- tools/against.py, the game's own over every snapshot: the list's five bytes, the quantity, the two answers, the model's words, the sounds in order (the self-test's against the game:); before, storage_check and shop_check (200 of 200 runs each) with the pick stood in, which hid the quantity's going back to 1
static func chrome_pad(s: Dictionary, press: int, kind: int, confirm: int, cancel: int,
		ids = []) -> Array:
	var r := [0, -0x63]
	if int(s["count"]) == 0:
		if press != 0:
			hear(0xE)
			r = [0, -1]
	elif press & (UP | DOWN):
		hear(0xC)
		chrome_move(s, press)
		if ids.size() > 0:
			s["qty"] = KFMenuModel.pick(KFMenuModel.m, int(ids[int(s["sel"])]), int(KFGame.display[2]) != 0)
	elif press & RIGHT:
		var k := int(s["sel"])
		if kind == 2:
			if int(s["counts"][k]) >= int(s["qty"]) + 1:
				hear(0xC)
				s["qty"] = int(s["qty"]) + 1
			else:
				hear(0xE)
		elif kind == 1:
			if int(s["gold"]) >= (int(s["qty"]) + 1) * int(s["costs"][k]) \
					and int(s["counts"][k]) + 1 + int(s["qty"]) < 0x64:
				hear(0xC)
				s["qty"] = int(s["qty"]) + 1
			else:
				hear(0xE)
	elif press & LEFT:
		if kind != 0 and int(s["qty"]) >= 2:
			hear(0xC)
			s["qty"] = int(s["qty"]) - 1
	elif press & confirm:
		r = [1, -0x63]
	elif press & cancel:
		hear(0xE)
		r = [0, -1]
	KFMenuModel.chrome_turn(KFMenuModel.m, press)
	return r


# One pad word on one of the equipment's three lists -- ui_equip_page's
# ("equip"), the MAGIC line's (sub_8001d0c4, "magic") or the BUTTON line's
# (sub_8001d3a0, "button") -- or on USE MAGIC's (menu_use_magic,
# "use_magic"), whose loop is MAGIC's but for its prompt's kind (0: the same
# words) and its cursor. While the list is up (s["mode"] 0) the list's
# ui_menu_chrome with kind 0 -- the rows' things handed to it by the
# equipment's and BUTTON's, none by MAGIC's or USE MAGIC's -- its confirm
# heard 0xd and the prompt up (an empty list, USE MAGIC's alone, goes at any
# button); while ui_prompt asks (mode 1, s["prompt"] the answer lit) "USE"
# ends the screen with the row and "CANCEL" goes back to the list. TRIANGLE
# read on the list, with neither SELECT nor START, asks for the guide at the
# loop's next turn (s["guide"] [kind, id], else []): kind 0 and the chosen
# row's thing, or for a spell (MAGIC's rows, BUTTON's spell rows) kind 1 and
# the spell; "TAKE OFF" none.
# -0x63 while the screen is up, -1 when it goes, or the row used.
# @orig game:0x8001ce64 ui_equip_page+0x2ac  status:verified -- the loop: tools/ui.py equip_screens_check, 2000 of 2000 runs of the three screens' own press by press over menu1 (the sounds, the guide's calls and the equipping in order, both control types' confirm), and the self-test holds this to it
# @orig game:0x8001d21c sub_8001d0c4+0x158  status:verified -- MAGIC's loop, the same check
# @orig game:0x8001d5b8 sub_8001d3a0+0x218  status:verified -- BUTTON's loop, the same check
# @orig game:0x8001c540 menu_use_magic+0xb4  status:verified -- USE MAGIC's loop: tools/ui.py use_magic_check, 2000 of 2000 runs of the game's own (what it returns, the cursor, the sounds, the guide's calls); menu.gd _step's "use_magic" writes the cursor and casts
static func equip_screen_press(s: Dictionary, press: int, screen: String, confirm: int,
		cancel: int) -> int:
	s["guide"] = []
	if int(s["mode"]) == 1:
		var r := prompt_press(int(s["prompt"]), press, confirm, cancel)
		s["prompt"] = int(r[0])
		if r[1] == null:
			return -0x63
		if int(r[1]) == 0:
			return int(s["sel"])
		s["mode"] = 0
		return -0x63
	var things: Array = []
	if screen != "magic" and screen != "use_magic":
		things = s["items"] if screen == "button" else s["ids"]
	var c := chrome_pad(s, press, 0, confirm, cancel, things)
	if int(c[1]) == -1:
		return -1
	if int(c[0]) == 1:
		hear(0xD)
		s["mode"] = 1
		s["prompt"] = 0
		return -0x63
	if press & 0x10 and not (press & 0x900):
		var k := int(s["sel"])
		var kind := 1
		var ident := 0xFF
		if screen == "magic" or screen == "use_magic":
			ident = int(s["ids"][k])
		elif screen == "button" and int(s["items"][k]) == 0xFF:
			ident = int(s["spells"][k])
		else:
			kind = 0
			ident = int(things[k])
		if ident != 0xFF:
			s["guide"] = [kind, ident]
	return -0x63


# One word of ui_prompt's loop: UP or DOWN turns between its two answers,
# the confirm answers -- 0 for the first, -1 for the second -- and the
# cancel answers -1. [sel, the answer or null].
# @orig game:0x80024e84 ui_prompt+0x214  status:verified -- whole: the answer and its sounds, verified through storage_check, 200 of 200 runs as the game's own; its drawing is the callers' (panel, options) and the turning model is menu.gd _model_frame's; the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, its prompts in every list
static func prompt_press(sel: int, press: int, confirm: int, cancel: int) -> Array:
	if press & (UP | DOWN):
		hear(0xC)
		return [1 - sel, null]
	if press & confirm:
		hear(0xD)
		return [sel, -sel]
	if press & cancel:
		hear(0xE)
		return [sel, -1]
	return [sel, null]


# options_screen's two switches, read with their delay slots: for each
# action scheme the word beside each of the four buttons, and for each
# movement scheme the action beside each of the six after them
const OPTION_ACTIONS := [[0, 1, 2, 3], [2, 1, 0, 3], [0, 3, 2, 1], [2, 3, 0, 1]]
const OPTION_MOVES := [[0, 1, 2, 3, 4, 5], [1, 3, 0, 2, 4, 5], [0, 2, 1, 3, 4, 5],
	[7, 1, 8, 3, 4, 6], [1, 3, 7, 8, 4, 6], [7, 8, 1, 3, 4, 6], [3, 0, 1, 2, 4, 5]]


# options_screen, BUTTON CONFIG's page: buttons 0..3 at x 0x89 from y 0x31,
# 14 apart, each with its word for the action scheme beside it at x 0x9b;
# buttons 4..9 from y 0x6f with their actions for the movement scheme;
# "action" and the action scheme's name, "move" and the movement scheme's --
# all shadowed; the pulsing bar 0x35 x 0xf at x 0x37 on the row chosen; the
# frame 0x102 x 0xb0 at (0x1f, 0x20); its own legend, button 9 "select" and
# the cancel's "return".
# @orig game:0x80023fd4 options_screen  status:verified -- tools/ui.py options_page, 112 of 112 frames of the game's own over menu1 (every scheme, both rows, two pulses; options_check); the self-test this to it
static func options_page(o: Dictionary, lk: Dictionary, action: int, move: int, row: int) -> void:
	var w: Dictionary = data["options"]
	for i in 4:
		button(o, lk, 0x89, 0x31 + 14 * i, i)
		small_text(o, lk, 0x9B, 0x32 + 14 * i, w["buttons"][int(OPTION_ACTIONS[action][i])], 1, 0)
	for i in 6:
		button(o, lk, 0x89, 0x6F + 14 * i, 4 + i)
		small_text(o, lk, 0x9B, 0x70 + 14 * i, w["actions"][int(OPTION_MOVES[move][i])], 1, 0)
	small_text(o, lk, 0x32, 0x32, w["action"], 1, 0)
	small_text(o, lk, 0x3A, 0x40, w["schemes"][action], 1, 0)
	small_text(o, lk, 0x32, 0x70, w["move"], 1, 0)
	small_text(o, lk, 0x3A, 0x7E, w["schemes"][move], 1, 0)
	var c: Array = bar_colour(lk)
	var r: Array = rec(RECORDS + 12 * 8)
	add(o, 49, quad(0x37, 0x7A if row != 0 else 0x3C, 0x35, 0xF, int(r[2]), int(r[3]),
		int(r[4]), int(r[5]), int(r[0]), int(r[1]),
		int(c[0]) | (int(c[0]) << 8) | (int(c[1]) << 16), 1))
	frame(o, lk, 0x1F, 0x20, 0x102, 0xB0)
	button(o, lk, 0x5B, 0xD6, 9)
	small_text(o, lk, 0x69, 0xD6, data["words"]["select"])
	button(o, lk, 0xA0, 0xD6, int(lk["cancel"]))
	small_text(o, lk, 0xAA, 0xD6, data["words"]["return"])


# One pad word on BUTTON CONFIG: the cancel leaves; UP or DOWN turns between
# the rows, the action scheme (0) and the movement scheme (1); LEFT lowers
# the row's scheme and RIGHT raises it, held to 0..3 and 0..6. `st` holds
# "action", "move", "row"; true when it leaves, the caller then storing the
# two (0x801b25e2, e3) and running apply_control_scheme.
# @orig game:0x8001f31c menu_button_config  status:verified 120/120 -- the pad and its sounds, tools/ui.py button_config_press, 120 of 120 runs as the game's own runs them whole (options_check); the self-test this to it; its frame is options_page, its end the caller's (the two bytes, apply_control_scheme)
static func button_config_press(st: Dictionary, press: int, cancel: int) -> bool:
	if press & cancel:
		hear(0xE)
		return true
	if press & (UP | DOWN):
		hear(0xC)
		st["row"] = 1 if int(st["row"]) == 0 else 0
	elif press & LEFT:
		hear(0xC)
		var k := "move" if int(st["row"]) != 0 else "action"
		if int(st[k]) != 0:
			st[k] = int(st[k]) - 1
	elif press & RIGHT:
		hear(0xC)
		var k := "move" if int(st["row"]) != 0 else "action"
		st[k] = mini(int(st[k]) + 1, 6 if int(st["row"]) != 0 else 3)
	return false


# ui_display_values's words, immediates in its code: the three plates' letters,
# and "on"/"off" -- "clear"/"solid" on the last row
const STYLE_LETTERS := [[0x00, 0xFF], [0x01, 0xFF], [0x02, 0xFF]]
const WORD_ON := [0x7F, 0x7F, 0x0E, 0x0D, 0xFF]
const WORD_OFF := [0x7F, 0x7F, 0x0E, 0x05, 0x05, 0xFF]
const WORD_CLEAR := [0x02, 0x0B, 0x04, 0x00, 0x11, 0xFF]
const WORD_SOLID := [0x12, 0x0E, 0x0B, 0x08, 0x03, 0xFF]


# ui_display_values (0x800246bc), OPTION 2's five values beside its lines: the two styles, rows
# at y 0x3a and 0x54, three plates (record 5) at x 0xab, 0xc7 and 0xe3
# lettered A, B, C -- A lit for 2, B for 1, C for 0 -- each letter 4 right of
# its plate's place; the three switches, from y 0x6e 26 apart, two smaller
# plates (record 1) at 0xab and 0xe5, "on" and "off" ("clear" and "solid" on
# the last), the first lit for 1. The lit plates pulse with gp+0x50.
# @orig game:0x800246bc ui_display_values  status:verified -- tools/ui.py display_values, 72 of 72 frames of the game's own over menu1, half with the panel solid (display_check); the self-test this to it
static func display_values(o: Dictionary, lk: Dictionary, values: Array) -> void:
	var style: Array = rec(LABEL_STYLE)
	var big: Array = rec(RECORDS + 12 * 5)
	var small: Array = rec(RECORDS + 12 * 1)
	var y := 0x3A
	for row in 2:
		var v := int(values[row])
		var lit := 0 if v == 2 else (1 if v == 1 else 2)
		var i := 0
		for x in [0xAB, 0xC7, 0xE3]:
			if i == lit:
				lit_plate(o, lk, big, x, y, int(lk["pulse2"]))
				draw_label(o, lk, style, x + 4, y, STYLE_LETTERS[i])
			else:
				label_plate(o, lk, big, x, y)
				dim_label(o, lk, style, x + 4, y, STYLE_LETTERS[i])
			i += 1
		y += 0x1A
	for row in 3:
		var one: Array = WORD_CLEAR if row == 2 else WORD_ON
		var two: Array = WORD_SOLID if row == 2 else WORD_OFF
		if int(values[2 + row]) == 1:
			lit_plate(o, lk, small, 0xAB, y, int(lk["pulse2"]))
			draw_label(o, lk, style, 0xAB, y, one)
			label_plate(o, lk, small, 0xE5, y)
			dim_label(o, lk, style, 0xE5, y, two)
		else:
			label_plate(o, lk, small, 0xAB, y)
			dim_label(o, lk, style, 0xAB, y, one)
			lit_plate(o, lk, small, 0xE5, y, int(lk["pulse2"]))
			draw_label(o, lk, style, 0xE5, y, two)
		y += 0x1A


# OPTION 2's frame: sub_800252f4(5, 5, row, 1) -- page 5's five lines, the
# row chosen lit, button 9's legend -- and the values beside them.
# @port helper -- the two calls of OPTION 2's frame (0x8001f1e0)
static func display_page(o: Dictionary, lk: Dictionary, values: Array, row: int) -> void:
	menu_page(o, lk, 5, 5, row, 1)
	display_values(o, lk, values)


# One pad word on OPTION 2: UP and DOWN move round the five rows; the
# confirm, RIGHT or LEFT change the row's value -- the two styles stepping 2,
# 1, 0, 2 on the confirm and RIGHT and the other way on LEFT, the three
# switches turned over by any of them -- and the cancel leaves. `st` holds
# "values" (five) and "row"; true when it leaves, the caller then storing the
# five and running panel_colours.
# @orig game:0x8001f004 menu_display  status:verified 120/120 -- the pad and its sounds, tools/ui.py display_press, 120 of 120 runs as the game's own runs them whole (display_check); the self-test this to it; its frame is display_page, its end the caller's (the five bytes, panel_colours)
static func display_press(st: Dictionary, press: int, confirm: int, cancel: int) -> bool:
	var v: Array = st["values"]
	var r := int(st["row"])
	if press & UP:
		hear(0xC)
		st["row"] = 4 if r == 0 else r - 1
	elif press & DOWN:
		hear(0xC)
		st["row"] = 0 if r == 4 else r + 1
	elif press & (confirm | RIGHT | LEFT):
		hear(0xD)
		if r >= 2:
			v[r] = 1 if int(v[r]) < 1 else 0
		elif press & (confirm | RIGHT):
			v[r] = 2 if int(v[r]) == 0 else int(v[r]) - 1
		else:
			v[r] = 0 if int(v[r]) == 2 else int(v[r]) + 1
	elif press & cancel:
		hear(0xE)
		return true
	return false


# panel_colours (0x8001f274): the menus' colours for the panel's switch (0x801b25e4) and the
# brightness (0x801b25e1) -- clear (1): boxes 0x78, the shadow 0x30, the text
# 0x80 plus half what the brightness is over 0x80; solid (0): boxes 0x57, the
# shadow 0x80, the text 0x30 less that half. The halving rounds toward zero.
# @orig game:0x8001f274 panel_colours  status:verified -- tools/ui.py panel_look, 20 of 20 colour sets as the game's own leaves gp+0x58..0x68 (display_check); the self-test this to it
static func panel_look(semi: int, bright: int) -> Dictionary:
	var d := bright - 0x80
	var half := -((-d) >> 1) if d < 0 else d >> 1
	if semi == 0:
		return {"box": 0x57, "text": 0x30 - half if bright >= 0x81 else 0x30, "shadow": 0x80}
	return {"box": 0x78, "text": half + 0x80, "shadow": 0x30}


# sub_80024a78: OPTION 1's three sliders -- the track (record 7) at (0xa5,
# 0x34) at depth 0x32, the knob (record 6, its u 16 on with the panel clear)
# at x 0xac + 96 * v / 128, y 0x3c, depth 0x31 -- 26 apart, in the boxes' grey.
# @orig game:0x80024a78 sub_80024a78  status:verified -- tools/ui.py sound_sliders, 48 of 48 frames of the game's own over menu1, half with the panel solid (sound_check); the self-test this to it
static func sound_sliders(o: Dictionary, lk: Dictionary, values: Array) -> void:
	var tr: Array = rec(RECORDS + 12 * 7)
	var kn: Array = rec(RECORDS + 12 * 6)
	set_tpage(o, 0x32, int(tr[0]))
	for i in 3:
		add(o, 0x32, sprite(0xA5, 0x34 + 0x1A * i, int(tr[4]), int(tr[5]), int(tr[2]),
			int(tr[3]), int(tr[1]), grey(int(lk["box"]))))
		add(o, 0x31, sprite(0xAC + ((96 * int(values[i])) >> 7), 0x3C + 0x1A * i, int(kn[4]),
			int(kn[5]), int(kn[2]) + (int(lk["semi"]) << 4), int(kn[3]), int(kn[1]),
			grey(int(lk["box"]))))


# @port helper -- the two calls of OPTION 1's frame (0x8001eefc): page 4's three lines and the sliders
static func sound_page(o: Dictionary, lk: Dictionary, values: Array, row: int) -> void:
	menu_page(o, lk, 4, 3, row, 1)
	sound_sliders(o, lk, values)


# One pad word on OPTION 1: UP and DOWN round the three rows; RIGHT moves the
# row's slider 3 on, to 0x80 at most; LEFT 3 back, to 0; the cancel leaves.
# Then, with RIGHT or LEFT, by the row now chosen (0x8001ee30): the effects'
# slider plays sound 0xc at its new volume, which stays the effects' volume
# (0x801b25db) while the screen is up; the music's plays it at the music's
# while no music plays (gp + 0x170, "music_on"), else sets the music's
# volume; the brightness makes the menu's noise.
# @orig game:0x8001ec84 menu_sound  status:verified 160/160 -- the pad, the sliders, the bytes stored and the sounds, tools/ui.py sound_press, 160 of 160 runs as the game's own runs them whole (sound_check), what the sliders play among them; the self-test this to it; the music's volume it asks for is set by _heard (SsSeqSetVol on the music's number)
static func sound_press(st: Dictionary, press: int, cancel: int) -> bool:
	var v: Array = st["values"]
	var r := int(st["row"])
	var left := false
	if press & UP:
		hear(0xC)
		st["row"] = 2 if r == 0 else r - 1
	elif press & DOWN:
		hear(0xC)
		st["row"] = 0 if r == 2 else r + 1
	elif press & RIGHT:
		v[r] = mini((int(v[r]) + 3) & 0xFF, 0x80)
	elif press & LEFT:
		v[r] = int(v[r]) - 3 if int(v[r]) >= 3 else 0
	elif press & cancel:
		hear(0xE)
		left = true
	if press & (RIGHT | LEFT):
		var row := int(st["row"])
		if row == 0:
			st["sfx"] = int(v[0])
			hear(["play", 0xC, 0x80, 0x80, 0, int(v[0])])
		elif row == 1 and not bool(st.get("music_on", false)):
			hear(["play", 0xC, 0x80, 0x80, 0, int(v[1])])
		elif row == 1:
			var m := 0 if int(v[1]) == 0 else mini(int(v[1]) - 1, 0x7F)
			hear(["music", m, m])
		else:
			hear(0xC)
	return left


# The MAGIC line's list (0x8001d0c4): the attacking spells 0..0x16 unlocked,
# their MP beside them in mode 4, and "TAKE OFF"; four rows from y 0x83, the
# selection on magic A.
# @orig game:0x8001d0c4 sub_8001d0c4  status:verified -- whole: the list (panel_check), and its loop -- the chrome with no things, the confirm's sound, ui_prompt(s, 5, 4, 0xff), the guide of kind 1, set_spell_a and its bank (menu.gd _equip_end) -- run whole against the game's own, tools/ui.py equip_screens_check
static func magic_list(table: PackedByteArray, st: Dictionary) -> Dictionary:
	var r := spell_rows(table, 0, 0x16)
	var names: Array = r["names"]
	var costs: Array = r["costs"]
	var ids: Array = r["ids"]
	names.append((data["equip"]["take_off"] as Array) + [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
	costs.append(-1)
	ids.append(0xFF)
	var out := {"tx": 0x1F, "ty": 0x20, "title": data["labels"][0][2][2], "x": 0x1B,
		"y": 0x83, "rows": 4, "length": 0x18, "count": ids.size(), "names": names,
		"costs": costs, "counts": [], "ids": ids, "sel": 0, "first": 0, "sel_row": 0,
		"screen": "magic", "mode": 0, "prompt": 0, "qty": 1}
	var sel := 0
	for i in ids.size() - 1:
		if int(ids[i]) == int(st["spell_a"]):
			sel = i
			break
	place(out, sel)
	return out


# The BUTTON line's list (0x8001d3a0): the things 0x65..0x92 carried, not
# 0x85, with their counts, then every spell unlocked with its MP, mode 0x10,
# then "TAKE OFF"; the selection on the button's spell or, with none, its
# thing.
# @orig game:0x8001d3a0 sub_8001d3a0  status:verified -- whole: the list (panel_check), and its loop -- the chrome with the rows' things, the confirm's sound, the prompt, the guide (kind 0 for a thing's row, 1 for a spell's), set_spell_b with its bank and set_button_item -- run whole against the game's own, tools/ui.py equip_screens_check; the turning model of a thing's row (a spell's is 0xff: none)
static func button_list(inv: PackedByteArray, table: PackedByteArray, st: Dictionary) -> Dictionary:
	var counted := inv.duplicate()
	counted[0x85] = 0
	var l := item_list(counted, 0x65, 0x92)
	var names: Array = l["names"]
	var counts: Array = l["counts"]
	counts.pop_back()
	var items: Array = l["ids"]
	var spells := []
	var costs := []
	for i in items.size():
		spells.append(0xFF)
		costs.append(-1)
	var r := spell_rows(table, 0, 0x1E)
	for i in (r["ids"] as Array).size():
		names.append(r["names"][i])
		counts.append(0xFF)
		costs.append(int(r["costs"][i]))
		spells.append(int(r["ids"][i]))
		items.append(0xFF)
	names.append((data["equip"]["take_off"] as Array) + [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
	counts.append(0xFF)
	costs.append(-1)
	spells.append(0xFF)
	items.append(0xFF)
	var out := {"tx": 0x1F, "ty": 0x20, "title": data["labels"][0][2][2], "x": 0x1B,
		"y": 0x93, "rows": 3, "length": 0x18, "count": items.size(), "names": names,
		"counts": counts, "costs": costs, "items": items, "spells": spells,
		"sel": 0, "first": 0, "sel_row": 0, "screen": "button", "mode": 0, "prompt": 0, "qty": 1}
	var sel := 0
	if not (int(st["spell_b"]) == 0xFF and int(st["item_b"]) == 0xFF):
		for i in items.size():
			var hit: bool = (int(items[i]) == int(st["item_b"])) if int(st["spell_b"]) == 0xFF \
				else (int(spells[i]) == int(st["spell_b"]))
			if hit:
				sel = i
				break
	place(out, sel)
	return out


# The "use item" screen's 2D part, as tools/ui.py draws it.
# @orig game:0x8001aa84 menu_use_item  status:verified -- whole: the list, its pad through ui_menu_chrome (verified), the confirm's sound and the prompt, the turning model (KFMenuModel, sub_80025be8 a frame with the row's thing), the map, the papers, the key and the guide (menu.gd _step's "use_item" and "prompt"); not run whole against the game's own; the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, USE ITEM
static func use_item_screen(lk: Dictionary, s: Dictionary) -> Dictionary:
	var o := {}
	panel(o, lk, s, 1)
	return o


# The prompt's two answers at the places ui_prompt keeps (0x8007e778,
# 0x8007e794), the kind's word and "cancel".
# @port helper -- ui_prompt's two labels handed to sub_80025b24
static func options(o: Dictionary, lk: Dictionary, sel: int, word: Array = USE_WORD) -> void:
	var one: Array = rec("0x8007e778")
	var two: Array = rec("0x8007e794")
	answers(o, lk, [int(one[0]), int(one[1]), word], [int(two[0]), int(two[1]), CANCEL_WORD], sel)


# ui_prompt (s, kind, mode, thing), whole: its two answers by the kind --
# the first "USE" for kinds 0 and 5, "STORE" for 1, "YES" for 2, 3, 4, 6, 7
# and 8, "MAKE IT" for 9 and "MOVE" for any other; the second "NO" with
# "YES", "CANCEL" with the rest (0x80024cd4..0x80024e7c) -- at 0x8007e778
# and 0x8007e794. The callers ask 0 (use item, use magic), 1 (store), 3 and
# 4 (buy, sell), 5 (the equipment's three lists), 6 (load), 7 (save), 9 (the
# smith) and 0xa (take out); nobody 2 or 8. Its loop is prompt_press, its
# frames prompt_frame, the thing's model the caller's (_model_frame).
# [one, two], each [x, y, glyphs].
# @orig game:0x80024c70 ui_prompt  status:verified -- whole: the words, 104 of 104 frames of the game's own over menu1 for every kind 0..0xc (tools/ui.py prompt_check); the answer and its sounds through every screen's run whole (storage_check, equip_screens_check, use_magic_check, shop_check); the self-test the frames to tools/ui.py
static func prompt_words(kind: int) -> Array:
	var one: Array = USE_WORD
	if kind == 1:
		one = STORE_WORD
	elif kind in YES_NO_KINDS:
		one = YES_WORD
	elif kind == 9:
		one = MAKEIT_WORD
	elif kind != 0 and kind != 5:
		one = MOVE_WORD
	var a: Array = rec("0x8007e778")
	var b: Array = rec("0x8007e794")
	return [[int(a[0]), int(a[1]), one],
		[int(b[0]), int(b[1]), NO_WORD if kind in YES_NO_KINDS else CANCEL_WORD]]


# One frame of ui_prompt's (0x80024f18..): the list in mode | 0x8000, then
# the kind's two answers, the chosen one lit.
# @orig game:0x80024f18 ui_prompt+0x2a8  status:verified -- its frames, through prompt_check with prompt_words
static func prompt_frame(o: Dictionary, lk: Dictionary, s: Dictionary, kind: int, mode: int,
		sel: int) -> void:
	panel(o, lk, s, mode | 0x8000)
	var w := prompt_words(kind)
	answers(o, lk, w[0], w[1], sel)


# sub_80025b24 (one, two, sel): two answers [x, y, glyphs] on plates
# (record 1), the chosen one lit.
# @orig game:0x80025b24 sub_80025b24  status:verified -- through tools/ui.py, the prompts' frames, and QUIT GAME's 8 of 8 of the game's own (quit_check)
static func answers(o: Dictionary, lk: Dictionary, one: Array, two: Array, sel: int) -> void:
	var r: Array = rec(RECORDS + 12 * 1)
	var style: Array = rec(LABEL_STYLE)
	if sel == 0:
		lit_plate(o, lk, r, int(one[0]), int(one[1]))
		label_plate(o, lk, r, int(two[0]), int(two[1]))
		draw_label(o, lk, style, int(one[0]), int(one[1]), one[2])
		dim_label(o, lk, style, int(two[0]), int(two[1]), two[2])
	else:
		label_plate(o, lk, r, int(one[0]), int(one[1]))
		lit_plate(o, lk, r, int(two[0]), int(two[1]))
		dim_label(o, lk, style, int(one[0]), int(one[1]), one[2])
		draw_label(o, lk, style, int(two[0]), int(two[1]), two[2])


# sub_8001eb3c (title, lines, n, x, y, w, h, legend), one of its two frames:
# the system page's line `title` -- under 8 -- on its plate where its record
# puts it, the lines [x, y, glyphs], ui_frame(x, y, w, h), and with legend 1
# the cancel button at (0x80, 0xd6) and "return" at 0x8a.
# @orig game:0x8001eb3c sub_8001eb3c  status:verified -- tools/ui.py message_box, 4 of 4 boxes as the game's own draws them over menu1 (box_check); the self-test this to it
static func message_box(o: Dictionary, lk: Dictionary, title: int, lines: Array, x: int, y: int,
		w: int, h: int, legend: int) -> void:
	var style: Array = rec(LABEL_STYLE)
	if title < 8:
		var t: Array = data["labels"][3][title]
		label_plate(o, lk, rec(RECORDS + 12 * 2), int(t[0]), int(t[1]))
		draw_label(o, lk, style, int(t[0]), int(t[1]), t[2])
	for l in lines:
		draw_label(o, lk, style, int(l[0]), int(l[1]), l[2])
	frame(o, lk, x, y, w, h)
	if legend == 1:
		button(o, lk, 0x80, 0xD6, int(lk["cancel"]))
		small_text(o, lk, 0x8A, 0xD6, data["words"]["return"])


# menu_system's "please wait", an immediate in its code
const PLEASE_WAIT := [0x78, 0x70, [0x0F, 0x0B, 0x04, 0x00, 0x12, 0x04, 0x7F, 0x16, 0x00, 0x08,
	0x13, 0xFF]]


# save_title_numbers' two numbers out of a save's first 0x280 bytes: the six
# full-width digits of its title at +0x2c (100000s down) and the two at
# +0x3e, each Shift-JIS 0x82 0x4f..0x58 adding its digit, a full-width space
# (0x81 0x40) nothing -- the title's EXP and LV. The name's check against
# BASLUS-00255 and the slot's digit are KFCard.saves'.
# @orig game:0x80028398 save_title_numbers  status:verified -- tools/ui.py save_numbers, 33 of 33 titles as the game's own reads them, the emulator's card's three saves among them (load_check)
static func save_numbers(head: PackedByteArray) -> Array:
	var out := []
	for pair in [[0x2C, 6], [0x3E, 2]]:
		var at := int(pair[0])
		var n := int(pair[1])
		var v := 0
		var k := int(pow(10, n - 1))
		for i in n:
			var b0 := int(head[at + 2 * i])
			var b1 := int(head[at + 2 * i + 1])
			if not (b0 == 0x81 and b1 == 0x40):
				v += ((b1 if b1 < 0x80 else b1 - 0x100) - 0x4F) * k
			k /= 10
		out.append(v)
	return out


# LOAD's list: ui_menu_label(3, 0)'s, five rows from y 0x73, a row for each
# save -- "data" and the slot's digit, the EXP behind the seven-digit column,
# the LV behind the three-digit one, ui_panel mode 8. `saves` is KFCard.saves'
# (by slot here; the game goes down the card's directory).
# @orig game:0x8001ea34 load_rows  status:verified -- the rows: which slots and in what order, as menu_load and menu_save choose out of them (tools/worldframe.py --only load and save); the numbers in them save_numbers'
static func load_list(saves: Array) -> Dictionary:
	var names := []
	var levels := []
	var exps := []
	var slots := []
	for sv in saves:
		var num := save_numbers((sv["data"] as PackedByteArray).slice(0, 0x280))
		var slot := int(sv["slot"])
		names.append([0x03, 0x00, 0x13, 0x00, (slot + 0x20) & 0xFF, 0xFF])
		levels.append(int(num[1]) & 0xFF)
		exps.append(int(num[0]))
		slots.append(slot)
	return {"tx": 0x1F, "ty": 0x20, "title": data["labels"][3][0][2], "x": 0x1B, "y": 0x73,
		"rows": 5, "length": 0x18, "count": slots.size(), "names": names, "counts": levels,
		"costs": exps, "ids": slots, "sel": 0, "first": 0, "sel_row": 0}


# ui_prompt's kind 6: "yes" and "no"
const YES_WORD := [0x18, 0x04, 0x12, 0xFF]
const NO_WORD := [0x0D, 0x0E, 0xFF]
# menu_save's last row, "new", immediates in its code (0x800201e0..0x800201fc)
const NEW_WORD := [0x0D, 0x04, 0x16, 0xFF]
const NEW_SLOT := 0xFF             # the row's slot: save_write_slot's first free number


# menu_save's list: load_rows over the card's saves, page 3's line 5 its
# title (ui_menu_label(3, 5)), and a last row "new" for slot 0xff -- no EXP
# (-1), no LV (0xff) -- unless the card is full and has saves on it
# (sub_800281c4's answer and its count, 0x800201ac..0x800201bc).
# @orig game:0x800201ac menu_save+0x120  status:verified -- the "new" row and when it is there, as menu_save; the rows are load_rows'
static func save_list(saves: Array, room: bool) -> Dictionary:
	var s := load_list(saves)
	s["title"] = data["labels"][3][5][2]
	if room or saves.is_empty():
		(s["names"] as Array).append(NEW_WORD.duplicate())
		(s["counts"] as Array).append(0xFF)
		(s["costs"] as Array).append(-1)
		(s["ids"] as Array).append(NEW_SLOT)
		s["count"] = int(s["count"]) + 1
	return s


# shop_buy's list (0x80021298): item_list over shop n's stock 0..0x95, and
# sub_800216a4 beside it -- each row's count what the player carries, its
# price off the shop's table -- under ui_menu_label(6, 0), "BUY"; three rows
# from y 0x93, opening at the row the shop's byte at 0x8009c298 gives.
# @orig game:0x800216a4 shop_rows  status:verified -- the counts and prices, through shop_check's runs (200 of 200 as the game's own)
static func shop_buy_list(n: int, stock: PackedByteArray, inv: PackedByteArray, gold: int) -> Dictionary:
	var l := item_list(stock, 0, 0x95)
	var ids: Array = l["ids"]
	var price: Array = data["shops"]["price"][n]
	var counts := []
	var costs := []
	for i in ids:
		counts.append(int(inv[int(i)]))
		costs.append(int(price[int(i)]))
	var s := {"tx": 0x1F, "ty": 0x20, "title": data["labels"][6][0][2], "x": 0x1B, "y": 0x93,
		"rows": 3, "length": 0x18, "count": ids.size(), "names": l["names"], "counts": counts,
		"costs": costs, "ids": ids, "qty": 1, "gold": gold, "mode": 0, "prompt": 0, "shop": n,
		"buy": true, "sel": 0, "first": 0, "sel_row": 0}
	place(s, int(data["shops"]["start"][n]))
	return s


# shop_sell's list (0x80021724): item_list_unheld over the things carried,
# each at shop n's paying price (sub_80021a4c), under ui_menu_label(6, 1),
# "SELL"; the selection where gp+0x89 left it.
# @orig game:0x80021a4c shop_pays_rows  status:verified -- the paying prices, through shop_check's runs
static func shop_sell_list(n: int, inv: PackedByteArray, st: Dictionary, gold: int, cursor: int) -> Dictionary:
	var l := store_rows(inv, st)
	var ids: Array = l["ids"]
	var pays: Array = data["shops"]["pays"][n]
	var costs := []
	for i in ids:
		costs.append(int(pays[int(i)]))
	var s := {"tx": 0x1F, "ty": 0x20, "title": data["labels"][6][1][2], "x": 0x1B, "y": 0x93,
		"rows": 3, "length": 0x18, "count": ids.size(), "names": l["names"], "counts": l["counts"],
		"costs": costs, "ids": ids, "qty": 1, "gold": gold, "mode": 0, "prompt": 0, "shop": n,
		"buy": false, "sel": 0, "first": 0, "sel_row": 0}
	place(s, cursor)
	return s


# @port helper -- ui_panel's mode for a shop's list: 0xd buying from shop 0, 0xa from the others, 0xb selling
static func shop_mode(s: Dictionary) -> int:
	if not bool(s["buy"]):
		return 0xB
	return 0xD if int(s["shop"]) == 0 else 0xA


# One pad word on a shop's list. Buying: ui_menu_chrome with kind 1 (shop 0
# kind 0, no quantity); the confirm refused when the gold is short of the
# price (times the quantity) or what is carried would reach 100;
# ui_prompt(s, 3) "yes"/"no"; yes takes the gold, adds the quantity (shop 0
# one) and at shop 0 takes one off its stock unless the thing is 0x6b.
# Selling: kind 2, refused when the row's count is under the quantity,
# ui_prompt(s, 4); yes adds the gold, takes the quantity, and puts it into
# shop 0's stock, held to 99. -0x63 while up, -1 when it goes, or the id.
# @orig game:0x80021298 shop_buy  status:verified -- whole: the pad, the checks and the purchase, verified: tools/ui.py shop_press, 200 of 200 runs of both as the game's own (the model stood in for there) and 5 of 5 aimed at shop 0's stock (shop_check); the self-test this to it, the sounds among them; the guide, and the turning model picked as the list comes up, a frame each (menu.gd _model_frame); the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, 132 shops
# @orig game:0x80021724 shop_sell  status:verified -- whole: the same, selling, verified with it; the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, 132 shops
static func shop_press(s: Dictionary, press: int, inv: PackedByteArray, stock0: PackedByteArray,
		confirm: int, cancel: int) -> int:
	var n := int(s["shop"])
	if int(s["mode"]) == 1:
		var r := prompt_press(int(s["prompt"]), press, confirm, cancel)
		s["prompt"] = int(r[0])
		if r[1] == null:
			return -0x63
		if int(r[1]) != 0:
			s["mode"] = 0
			return -0x63
		var k := int(s["sel"])
		var i := int(s["ids"][k])
		if bool(s["buy"]):
			if n == 0:
				s["qty"] = 1
			s["gold"] = int(s["gold"]) - int(s["costs"][k]) * int(s["qty"])
			inv[i] = (int(inv[i]) + int(s["qty"])) & 0xFF
			if n == 0 and i != 0x6B:
				stock0[i] = (int(stock0[i]) - 1) & 0xFF
		else:
			s["gold"] = int(s["gold"]) + int(s["costs"][k]) * int(s["qty"])
			inv[i] = (int(inv[i]) - int(s["qty"])) & 0xFF
			var v := (int(stock0[i]) + int(s["qty"])) & 0xFF
			stock0[i] = v if v < 0x64 else 0x63
		return i
	var kind := 2
	if bool(s["buy"]):
		kind = 1 if n > 0 else 0
	var c := chrome_pad(s, press, kind, confirm, cancel, s["ids"])
	if int(c[1]) == -1:
		return -1
	if int(c[0]) == 1:
		var k := int(s["sel"])
		var i := int(s["ids"][k])
		var bad := false
		if bool(s["buy"]):
			var q := 1 if n == 0 else int(s["qty"])
			bad = int(s["gold"]) < int(s["costs"][k]) * q or int(inv[i]) + q >= 0x64
		else:
			bad = int(s["counts"][k]) < int(s["qty"])
		if not bad:
			hear(0xD)
			s["mode"] = 1
			s["prompt"] = 0
		else:
			hear(0xE)
	return -0x63


# One pad word on the inn: sub_800221e8 over its two lines; "stay" at inn 0
# takes 150 gold, or with less is refused and the choosing goes on; at
# another inn it is free. 0 for a night, -1 for "do not stay" or the cancel,
# -0x63 while it asks. `st` holds "n", "sel" and "gold".
# @orig game:0x8002200c menu_inn  status:verified -- tools/ui.py inn_press, 100 of 100 runs as the game's own runs it whole (inn_check), the sounds among them -- the page's 0xc as it opens is the caller's here; the self-test this to it
static func inn_press(st: Dictionary, press: int, confirm: int, cancel: int) -> int:
	var sel := int(st["sel"])
	var line := -1
	if press & UP:
		hear(0xC)
		sel = 1 if sel == 0 else sel - 1
	elif press & DOWN:
		hear(0xC)
		sel = 0 if sel == 1 else sel + 1
	elif press & confirm:
		hear(0xD)
		line = sel
	elif press & cancel:
		hear(0xE)
		return -1
	st["sel"] = sel
	if line == 1:
		return -1
	if line == 0:
		if int(st["n"]) != 0:
			return 0
		if int(st["gold"]) >= 0x96:
			st["gold"] = int(st["gold"]) - 0x96
			return 0
		hear(0xE)
	return -0x63


# @port helper -- the inn's frame (0x80022064): page 7, "stay" and "do not stay", and at inn 0 the gold
static func inn_page(o: Dictionary, lk: Dictionary, n: int, sel: int, gold: int) -> void:
	menu_page(o, lk, 7, 2, sel, 0)
	if n == 0:
		gold_readout(o, lk, gold)


# The ITEM.T entry sub_80024f88 (list, kind, id) loads: kind 0, a thing's
# description, 0x186 + id -- or 0x21c + id while the wise fruits' count
# (0x801b2530) is under the thing's byte at 0x80081780; kind 1 a spell's,
# 0x2b2 + id; kind 2 a thing's, 0x186 + id, whatever the count.
# @orig game:0x80025018 ui_guide+0x90  status:verified -- the page it picks: tools/ui.py guide_entry, through guide_check and guide_runs_check
static func guide_entry(kind: int, ident: int, wis: int, require: PackedByteArray) -> int:
	if kind == 0:
		return ident + (0x21C if wis < int(require[ident]) else 0x186)
	if kind == 1:
		return ident + 0x2B2
	return ident + 0x186


# sub_80024f88 (list, kind, id) opening: ui_sound(0xd), and the entry
# guide_entry picks -- any kind past 2 also setting the thing's byte in
# `require` to 4 (0x8002509c; no caller asks one). Then the page is read
# (Godot's: guide/<entry>.png) and shown, its loop guide_press, its frames
# guide_frame with the thing's model turning for kinds but 1 (_model_frame).
# The model's read state (gp+0x1c) it borrows for its own read and puts
# back. The entry.
# @orig game:0x80024f88 ui_guide  status:verified -- whole: the page, its frame (guide_check, 12 of 12 against the game's own over menu1) and its run (guide_runs_check: the sounds, the words read, the entry, the model's thing, the table and gp+0x1c put back, 150 of 150 runs of the game's own, every kind 0..4); the self-test both to tools/ui.py; the read off the CD is Godot's
static func guide_open(kind: int, ident: int, wis: int, require: PackedByteArray) -> int:
	hear(0xD)
	var entry := guide_entry(kind, ident, wis, require)
	if kind != 0 and kind != 1 and kind != 2:
		require[ident] = 4
	return entry


# One word of the guide's loop (0x80025134): only the cancel ends it, heard
# 0xe; then pad_wait_release. True when it goes.
# @orig game:0x80025134 ui_guide+0x1ac  status:verified -- through guide_runs_check
static func guide_press(press: int, cancel: int) -> bool:
	if press & cancel:
		hear(0xE)
		return true
	return false


# One frame of the guide: the list's title on its plate (when it has one),
# ui_frame(0x1b, 0x70, 0x10a, 0x5f), the description -- the top 0xfe x 0x50 of
# the page loaded at VRAM (960, 256), tpage 0x1f, CLUT 0x7806 -- in the text
# colour at (0x20, 0x76), depth 0x1d, and in the shadow's a pixel down and
# right, depth 0x1e; and the cancel button with "return". `entry` names the
# page, which _draw takes from guide/<entry>.png.
# @orig game:0x8002517c ui_guide+0x1f4  status:verified -- its frame, primitive for primitive: tools/ui.py guide_frame, 12 of 12 against the game's own (guide_check)
static func guide_frame(o: Dictionary, lk: Dictionary, s: Dictionary, entry: int) -> void:
	var style: Array = rec(LABEL_STYLE)
	if int(s["tx"]) != 0:
		label_plate(o, lk, rec(RECORDS + 12 * 2), int(s["tx"]), int(s["ty"]))
		draw_label(o, lk, style, int(s["tx"]), int(s["ty"]), s["title"])
	frame(o, lk, 0x1B, 0x70, 0x10A, 0x5F)
	var q := quad(0x20, 0x76, 0xFE, 0x50, 0, 0, 0xFE, 0x50, 0x1F, 0x7806, grey(int(lk["text"])), 0)
	q["image"] = entry
	add(o, 0x1D, q)
	var sh := quad(0x21, 0x77, 0xFE, 0x50, 0, 0, 0xFE, 0x50, 0x1F, 0x7806, grey(int(lk["shadow"])), 0)
	sh["image"] = entry
	add(o, 0x1E, sh)
	button(o, lk, 0x80, 0xD6, int(lk["cancel"]))
	small_text(o, lk, 0x8A, 0xD6, data["words"]["return"])


# QUIT GAME's answers, immediates in its code
const QUIT_YES := [0xAB, 0xA2, [0x18, 0x04, 0x12, 0xFF]]
const QUIT_NO := [0xE5, 0xA2, [0x0D, 0x0E, 0xFF]]


# @port helper -- QUIT GAME's frame (0x8001fa0c): the system page, its last line lit, and the two answers
static func quit_page(o: Dictionary, lk: Dictionary, sel: int) -> void:
	menu_page(o, lk, 3, 5, 4, 0)
	answers(o, lk, QUIT_YES, QUIT_NO, sel)


# One pad word on QUIT GAME: any of the four directions turns between the
# answers; the confirm answers 0 on "yes" (and sets overlay_arg to 1), -1 on
# "no"; the cancel -1. [sel, the answer or null]; it starts on "no", 1.
# @orig game:0x8001f8b4 menu_quit  status:verified -- tools/ui.py quit_press, 100 of 100 runs as the game's own runs it whole (quit_check), the sounds among them; the self-test this to it
static func quit_press(sel: int, press: int, confirm: int, cancel: int) -> Array:
	if press & (UP | DOWN | LEFT | RIGHT):
		hear(0xC)
		return [1 - sel, null]
	if press & confirm:
		hear(0xD)
		return [sel, 0 if sel == 0 else -1]
	if press & cancel:
		hear(0xE)
		return [sel, -1]
	return [sel, null]


# sub_800221e8 (sel, last, &chosen, &moved, &cancelled), one pad word: UP
# goes up round to `last`, DOWN down round to 0, each with ui_sound(0xc) and
# the pulse put back (gp+0x54); the confirm sounds 0xd and chooses `sel`, the
# cancel sounds 0xe and cancels -- the first of them the word has, in that
# order. [sel, the row chosen or -1, cancelled].
# @orig game:0x800221e8 sub_800221e8  status:verified 100/100 -- through format_press, tools/cardq.py's runs as the game's own runs them, the sounds among them
static func choice_press(sel: int, last: int, press: int, confirm: int, cancel: int) -> Array:
	if press & UP:
		hear(0xC)
		return [last if sel == 0 else sel - 1, -1, false]
	if press & DOWN:
		hear(0xC)
		return [0 if sel == last else sel + 1, -1, false]
	if press & confirm:
		hear(0xD)
		return [sel, sel, false]
	if press & cancel:
		hear(0xE)
		return [sel, -1, true]
	return [sel, -1, false]


# card_format_question's loop, one pad word: sub_800221e8 over its two answers --
# "yes" 0 answers 0, "no" 1 answers -1, and the cancel -1. [sel, the answer
# or null]; it opens on "no".
# @orig game:0x80020560 card_format_question  status:verified 40/40, 100/100 -- its frames (format_page) and its runs on scripted pads, the answer, the words it takes and the sounds, as the game's own (tools/cardq.py; the self-test's the card's question:)
static func format_press(sel: int, press: int, confirm: int, cancel: int) -> Array:
	var c := choice_press(sel, 1, press, confirm, cancel)
	if bool(c[2]) or int(c[1]) == 1:
		return [int(c[0]), -1]
	if int(c[1]) == 0:
		return [int(c[0]), 0]
	return [int(c[0]), null]


# card_format_question's three lines: x 0x4c, its y, the glyphs of the address --
# "memory card is not / formatted yet. do you / want to format it?"
const FORMAT_LINES := [[0x7A, 0x8007F590], [0x89, 0x8007F500], [0x98, 0x8007F518]]


# One frame of card_format_question: the two answers (sub_80025b24, "yes" and "no" as
# ui_prompt's kind 6 has them), the system page's line 5 on its plate, the
# three lines, the frame (0x32, 0x68, 0xdc, 0x51), and the legend -- the
# confirm button and "select" at 0x5f, the cancel and "return" at 0xa0.
# @orig game:0x80020810 card_format_question+0x2b0  status:verified 40/40 -- its frames, primitive for primitive, as the game's own draws them (tools/cardq.py)
static func format_page(o: Dictionary, lk: Dictionary, sel: int) -> void:
	var one: Array = rec("0x8007e778")
	var two: Array = rec("0x8007e794")
	answers(o, lk, [int(one[0]), int(one[1]), YES_WORD], [int(two[0]), int(two[1]), NO_WORD], sel)
	var lines := []
	for l in FORMAT_LINES:
		lines.append([CARD_X, int(l[0]), data["card_texts"]["0x%x" % int(l[1])]])
	message_box(o, lk, 5, lines, 0x32, 0x68, 0xDC, 0x51, 0)
	button(o, lk, 0x5F, 0xD6, int(lk["confirm"]))
	small_text(o, lk, 0x69, 0xD6, data["words"]["select"])
	button(o, lk, 0xA0, 0xD6, int(lk["cancel"]))
	small_text(o, lk, 0xAA, 0xD6, data["words"]["return"])


# sub_800252f4: a page of the menu's lines on their plates, the chosen one lit,
# and the two-button legend. Page 0 is the menu itself, with no title.
# The legend by the fourth argument (0x800253c4): 0 the confirm button at
# 0x5f, 1 button 9 at 0x5b (OPTION 1 and 2), anything else none (no caller
# passes one); "select", then the cancel button and "return", each time.
# @orig game:0x800252f4 sub_800252f4  status:verified -- every word's picture against the game's own run whole: tools/worldframe.py --only menu, 18 208 of 18 208 frames over all 28 levels; with the other legend it fails
static func menu_page(o: Dictionary, lk: Dictionary, page: int, n: int, sel: int,
		legend_mode := 0) -> void:
	var style: Array = rec(LABEL_STYLE)
	var plate: Array = rec(RECORDS + 12 * 2)
	var title: Array = data["page_minus"] if page == 0 else data["labels"][page - 1][8]
	if page != 0 and int(title[0]) != 0:
		label_plate(o, lk, plate, int(title[0]), int(title[1]))
		draw_label(o, lk, style, int(title[0]), int(title[1]), title[2])
	for i in n:
		var line: Array = data["labels"][page][i]
		var x := int(line[0])
		var y := int(line[1])
		if i == sel:
			lit_plate(o, lk, plate, x, y)
			draw_label(o, lk, style, x, y, line[2])
		else:
			label_plate(o, lk, plate, x, y)
			dim_label(o, lk, style, x, y, line[2])
	if legend_mode == 0:
		legend(o, lk, true)
		return
	if legend_mode == 1:
		button(o, lk, 0x5B, 0xD6, 9)
	small_text(o, lk, 0x69, 0xD6, data["words"]["select"])
	button(o, lk, 0xA0, 0xD6, int(lk["cancel"]))
	small_text(o, lk, 0xAA, 0xD6, data["words"]["return"])


# ui_status_page (0x800227ec), behind the main page every frame: experience,
# level, HP and MP over their maxima, the effective stat and 0x801b2530 + 1,
# the five working skills under their icons -- light, fire, earth, wind,
# water -- the condition and the gold, in a frame. Two records on the stack
# carry it, a label's (x, y, glyphs) and a number's, each moved and
# overwritten in place as the routine goes; `ps` holds the values.
# @orig game:0x800227ec ui_status_page  status:verified -- as tools/ui.py draws it, which is the game's frame: 2 of 2 buffers of menu1, 428 primitives each
static func status_page(o: Dictionary, lk: Dictionary, ps: Dictionary) -> void:
	var style: Array = rec(LABEL_STYLE)
	var nstyle: Array = rec(NUMBER_STYLE)
	var words: Dictionary = data["status"]["labels"]
	var lx := 0xA3
	var ly := 0x24
	var lg: Array = (words["experience"] as Array).duplicate()
	draw_label(o, lk, style, lx, ly, lg)
	var nx := lx + 0x4D
	var ny := ly
	draw_number(o, lk, nstyle, nx, ny, number_digits(int(ps["exp"]), 7, 0, 0))
	ly += 0x11
	_put(lg, words["level"])
	draw_label(o, lk, style, lx, ly, lg)
	ny += 0x11
	draw_number(o, lk, nstyle, nx, ny, number_digits(int(ps["level"]), 7, 0, 0))
	for which in ["hp", "mp"]:
		if which == "hp":
			_put(lg, [0x07, 0x0F, 0xFF])                 # "HP"
		else:
			lg[0] = 0x0C                                # and "MP" off it
		ly += 0x11
		draw_label(o, lk, style, lx, ly, lg)
		nx = lx + 0x3F
		ny += 0x11
		draw_number(o, lk, nstyle, nx, ny, number_digits(int(ps[which]), 4, 0, 0))
		nx += 0x1C
		draw_number(o, lk, nstyle, nx, ny, [0x14, 0xFF])            # the stroke
		nx += 7
		draw_number(o, lk, nstyle, nx, ny, number_digits(int(ps[which + "_max"]), 4, 0, 0))
	_put(lg, [0x0F, 0x16, 0x11, 0x3B, 0x16, 0x08, 0x12, 0xFF])
	ly += 0x11
	draw_label(o, lk, style, lx, ly, lg)
	nx = lx + 0x46
	ny = ly
	draw_number(o, lk, nstyle, nx, ny, number_digits(int(ps["stat"]), 5, 0, 0))
	nx = lx + 0x62
	draw_number(o, lk, nstyle, nx, ny, number_digits(int(ps["wis"]) + 1, 4, 0, 0))
	_put(lg, [0x3B, 0xFF])
	lx += 0x69
	draw_label(o, lk, style, lx, ly, lg)
	lx = 0xA3
	_put(lg, [0x0C, 0x00, 0x06, 0xFF])
	ly += 0x11
	draw_label(o, lk, style, lx, ly, lg)
	lx += 0x23
	for i in SKILL_ICONS.size():
		var ic: Array = SKILL_ICONS[i]
		if i == 2 or i == 4:
			lx = 0xC6
			ly += 0xF
		elif i > 0:
			lx += 0x31
		add(o, ICON_DEPTH, quad(lx, ly - 1, ICON_SIZE, ICON_SIZE, int(ic[1]), ICON_V,
			ICON_SIZE, ICON_SIZE, ICON_PAGE, int(ic[2]), grey(0x80), 0))
		nx = lx
		ny = ly
		draw_number(o, lk, nstyle, nx, ny, number_digits(int(ps["working"][int(ic[0])]), 6, 0, 0))
	lx = 0xA3
	ly += 0x11
	_put(lg, words["condition"])
	draw_label(o, lk, style, lx, ly, lg)
	nx = lx + 0x38
	ny += 0x11
	var text: Array = []
	for c in data["status"]["conditions"]:
		if str(c[0]) == "" or int(ps.get(str(c[0]), 0)) != 0:
			text = c[1]
			break
	draw_label(o, lk, style, nx, ny, text)
	ly += 0x11
	_put(lg, words["gold"])
	draw_label(o, lk, style, lx, ly, lg)
	nx = lx + 0x4D
	ny += 0x11
	draw_number(o, lk, nstyle, nx, ny, number_digits(int(ps["gold"]), 7, 0, 0))
	frame(o, lk, 0x9B, 0x1A, 0x8D, 0xB4)


# ui_ratings_page (0x80023300), under status/records' first line: OFFENSE at
# (30, 34) and its eight ratings below it 16 apart, DEFENSE at (164, 34) and
# its nine halves 17 apart -- the ninth, the poison resistance (0x801b255a),
# fourth -- each number in six digits 0x4d right of its label; the frame
# (20, 26, 276, 180) round them, and "return" under it. tools/mipsrun.py runs
# the routine itself over a snapshot's RAM for the self-test's cases.
# @orig game:0x80023300 ui_ratings_page  status:verified -- the game's own code run over menu1's RAM draws what this draws, four sets of ratings (tools/mipsrun.py)
static func ratings_page(o: Dictionary, lk: Dictionary, off: Array, dfn: Array) -> void:
	var style: Array = rec(LABEL_STYLE)
	var nstyle: Array = rec(NUMBER_STYLE)
	var words: Dictionary = data["ratings"]
	var sides := [
		[30, 34, 16, 50, words["offense"], [
			[R_SLASH, 0], [R_BLOW, 1], [R_STAB, 2], [R_HOLY + MAGIC, 3],
			[R_FIRE + MAGIC, 4], [R_EARTH + MAGIC, 5], [R_WIND + MAGIC, 6],
			[R_WATER + MAGIC, 7]], off],
		[164, 34, 17, 51, words["defense"], [
			[R_SLASH, 0], [R_BLOW, 1], [R_STAB, 2], [R_POISON, 8],
			[R_DARK + MAGIC, 3], [R_FIRE + MAGIC, 4], [R_EARTH + MAGIC, 5],
			[R_WIND + MAGIC, 6], [R_WATER + MAGIC, 7]], dfn],
	]
	for side in sides:
		var x := int(side[0])
		draw_label(o, lk, style, x, int(side[1]), side[4])
		var y := int(side[3])
		for line in side[5]:
			draw_label(o, lk, style, x, y, SP2 + line[0] + [0xFF])
			var v: Array = side[6]
			var k := int(line[1])
			draw_number(o, lk, nstyle, x + 0x4D, y,
				number_digits(int(v[k]) if k < v.size() else 0, 6, 0, 0))
			y += int(side[2])
	frame(o, lk, 20, 26, 276, 180)
	button(o, lk, 128, 214, int(lk["cancel"]))
	small_text(o, lk, 138, 214, data["words"]["return"])


# @port helper -- bytes copied over the front of a record on the stack, as lwl/lwr and sb do
static func _put(dst: Array, src: Array) -> void:
	for i in src.size():
		dst[i] = int(src[i])


# @port helper -- the ordering table in the order the GPU draws it, each sprite with its page
static func order(o: Dictionary) -> Array:
	var depths := o.keys()
	depths.sort()
	depths.reverse()
	var out := []
	var tp = null
	for d in depths:
		var lst: Array = o[d]
		for i in range(lst.size() - 1, -1, -1):
			var p: Dictionary = lst[i]
			if p["kind"] == "tpage":
				tp = p["tpage"]
				continue
			var q := p.duplicate()
			if q["kind"] == "sprite":
				q["tpage"] = tp
			out.append([d, q])
	return out


# -- the menu's flow ----------------------------------------------------------

# A screen's loop between its reads of the pad, fresh: the next blank reads.
# @port helper -- pad_blank's state as a screen opens
static func pad_state() -> Dictionary:
	return {"phase": 0, "drain": -1, "wait": 0, "polled": false, "put_back": false, "read": false, "plan": [], "blank": 0, "last": 0, "let_go": false, "until": -1}


# One blank of a menu screen's loop, as the game's screens run it, `word`
# the pad as that blank leaves it (PadRead's buffer, which the BIOS fills at
# the blank). A screen reads the pad (pad_read_latch, the word whole) and
# draws two frames, frame_end waiting a blank after each (kind 0: the PAUSE
# screen, the boxes); the menus call pad_drain_press before the read (kind
# 1): while the latch is set -- the last word read held something -- it lets
# it go and looks at the pad again a blank at a time, without drawing,
# while anything is held, up to eight blanks; then it gives up and puts the
# pulse back (gp+0x4c 0), and the read takes the word still held. So a press
# moves a list once, and a button held on moves it again every ten blanks.
# The fairy's map and the papers read the pad after every frame (kind 2).
# A chrome screen's VSync(2) with SELECT or START held is st "wait".
# The word read, -1 on a blank with no read, WAITING on a blank the drain or
# a wait holds (no frame drawn); st "polled" is whether pad_drain_press looked
# at the pad this blank, "put_back" whether it gave up.
# @orig game:0x800279d8 pad_drain_press  status:verified 300/300 -- tools/cardq.py held_runs: card_format_question run whole as the game's own runs it on a pad that changes a blank at a time, every look and every read at its blank and the sounds at theirs (the self-test's the card's question:)
static func pad_blank(st: Dictionary, word: int, kind: int) -> int:
	word &= 0xFFFF
	st["polled"] = false
	st["put_back"] = false
	st["read"] = false
	if int(st["wait"]) > 0:
		st["wait"] = int(st["wait"]) - 1
		return WAITING
	var d := int(st["drain"])
	if d < 0:
		if kind != 2 and int(st["phase"]) == 1:
			st["phase"] = 0                 # the second frame's blank
			return -1
		if kind != 1 or not KFPad.latched:
			st["phase"] = 1
			st["read"] = true
			return KFPad.read_latch(word)
		KFPad.latched = false               # 0x800279f4: the latch let go
		d = 0
	st["polled"] = true                     # 0x800279f8: PadRead, the drain's look
	if word != 0 and d < 8:
		st["drain"] = d + 1                 # VSync(0), and look again
		return WAITING
	if word != 0:
		st["put_back"] = true               # 0x80027a28: eight blanks held, gp+0x4c 0
	st["drain"] = -1
	st["phase"] = 1
	st["read"] = true
	return KFPad.read_latch(word)


# The screens that turn a thing, by whose loop it is: the CD's callbacks are
# taken as one comes up (sub_80027bb4) and put back as it goes (sub_80027c8c),
# each ending in two VSync(4), in which nothing is drawn. A question, a page or
# a map over such a list leaves its model be.
const MODEL_OWNERS := {"use_item": 1, "use_magic": 2, "equip_list": 3, "magic_list": 4, "button_list": 5,
	"storage": 6, "storage_list": 6, "shop": 7, "shop_list": 7, "sage": 8}
# The three views (sub_8001babc, sub_8001b5c4, sub_8001c030) and the guide's
# page read theirs off the disc: a VSync(2) at the least, and the buttons.
const VIEWS := ["map", "paper", "key"]
const OVER_LIST := ["prompt", "guide", "map", "paper", "key", "use_magic_prompt", "equip_prompt", "magic_prompt", "button_prompt"]
var model_owner := 0
var from_view := false               # whether the screen before is one of the views


# The screen up, and in a list whose question is of the same state, which of
# the two: what pad_wait_release is asked by.
# @port helper -- the state, told apart where the game has two loops
func _screen() -> String:
	match state:
		"shop_list":
			return state + str(stall.get("mode", 0))
		"storage_list":
			return state + str(stash.get("mode", 0))
		"smith":
			return state + str(int(bool(smith.get("asking", false))))
	return state


# Whether this blank goes by before the screen reads the pad, by what is left
# of its plan: `f` a frame, `w` the buttons let go, a number that VSync, so
# many blanks from the last frame or VSync, one at the least; or something done
# between them, which says what has to be waited for after it. All but the
# frames take no blank of their own once they are done.
# @orig game:0x80027c64 sub_80027bb4+0xb0  status:verified -- its two VSync(4): tools/worldframe.py --only pace, 59 507 looks at the pad in 8076 of 8076 frames over all 28 levels, each at the game's own blank; left out either way, or the wait, and it fails
# @orig game:0x80027d60 sub_80027c8c+0xd4  status:verified -- and its own two, the same
func _stands() -> bool:
	var plan: Array = pad_st["plan"]
	pad_st["blank"] = int(pad_st["blank"]) + 1
	var now := int(pad_st["blank"])
	while not plan.is_empty():
		if plan[0] is String and plan[0] == "f":
			plan.remove_at(0)
			pad_st["last"] = now + 1
			pulse_step()
			return true
		if plan[0] is String:
			if not pad_st["let_go"]:
				if not KFPad.releasing:     # else asked for by the word itself
					KFPad.wait_release()
					KFPad.releasing = KFPad.now != 0
				pad_st["let_go"] = true
			if KFPad.releasing:
				return true
			pad_st["let_go"] = false
			plan.remove_at(0)
			continue
		if plan[0] is Callable:
			var brings: Array = (plan.pop_front() as Callable).call()
			plan.append_array(brings)
			continue
		if int(pad_st["until"]) < 0:
			pad_st["until"] = maxi(int(pad_st["last"]) + int(plan[0]), now + 1)
		if now < int(pad_st["until"]):
			return true
		pad_st["last"] = now
		pad_st["until"] = -1
		plan.remove_at(0)
	return false


# A view's page or the guide's, off ITEM.T by read_entry_c and waited for two
# blanks at a time (0x8001bb14): two at the least, and the drive's own time.
# @port engine -- the VSync(2)s while gp+0x1c is 1
func _read_wait() -> int:
	var entry: int = {"guide": guide.get("entry", -1), "map": 0x2D1 + int(map_st.get("level", 0)),
		"paper": paper_entry(int(paper_st.get("thing", 0))), "key": 0x2F1}.get(state, -1)
	return maxi(2, (KFDisc.takes(6, entry) + 1) / 2 * 2)


# @port engine -- the menu button opens it; its own frames at 60 a second while it is up, a blank each
func _process(dt: float) -> void:
	if data.is_empty() or (player == null and not title):
		return
	if state == "follow" or (state == "" and KFGame.follow):
		return                          # the game's menu (follow), or the game's world
	if state == "":
		pad_screen = ""
		return                          # the menu's button is player.gd's (use_and_menu, pause)
	acc = minf(acc + dt, 0.25)
	while acc >= 1.0 / FRAME_HZ and state != "":
		acc -= 1.0 / FRAME_HZ
		KFMenuModel.left -= 1
		var screen := _screen()
		if screen != pad_screen:
			# a screen come up: the game has every one wait for every button
			# to be let go first (pad_wait_release's 36 callers, pause_menu's
			# at 0x8001a7f4 among them, each after the choice that opened it),
			# once the two frames of the word that chose it are out; it draws
			# none while it waits, and its loop reads on the very blank they
			# are let go
			pad_st = pad_state()
			var owner: int = MODEL_OWNERS.get(state, model_owner if state in OVER_LIST else 0)
			var plan: Array = ["f", "w"]
			if state == "over":
				plan = over_waits.duplicate()
			elif pad_screen == "":         # two frames as it comes up, and a shop's or the sage's model
				plan = ["w"] if state in UNDRAINED else ["f", "f", "w"] + ([4, 4] if owner != 0 else [])
			elif state in VIEWS:
				plan = [_read_wait(), "w", "f", "f"]
			elif from_view:                 # back from one of them
				plan = ["w", "f", "f"]
			elif state == "guide":
				plan = ["f", _read_wait(), "w"]
			elif owner != model_owner:
				plan += ([4, 4] if model_owner != 0 else []) + ([4, 4] if owner != 0 else [])
			var stood := KFDisc.stands + (KFCard.takes(state) if KFDisc.timed and not KFGame.enhanced else 0)
			KFDisc.stands = 0               # a weapon's model read into the hand, or the card under its box
			pad_st["plan"] = plan + ([stood] if stood > 0 else [])
			from_view = state in VIEWS
			model_owner = owner
			pad_screen = screen
		if _stands():
			continue
		if state == "over":
			over_then.call()
			break
		var kind := 2 if state in EVERY_FRAME else (0 if state in UNDRAINED else 1)
		# the word as the pad leaves it this blank (KFPad.poll's is the frame's)
		var w := pad_blank(pad_st, KFPad.now, kind)
		if bool(pad_st["put_back"]):
			look["pulse"] = 0               # pad_drain_press gave up: gp+0x4c 0
		if w == WAITING:
			continue                        # no frame drawn this blank
		if w >= 0:
			_step(w)
			if state == "main":
				readout_test(KFPad.now)
			_heard()
			if state != pad_screen and (state in VIEWS or pad_screen in VIEWS):
				continue                    # the word that opens a view or shuts it has no frames of its own
		pulse_step()
	if state == "":
		pad_screen = ""
	_build()
	queue_redraw()
	if state == "" and gone.is_valid() and can_process():
		gone.call()


# A screen's last word answered, and what the game does before the menu is gone:
# the word's second frame ("f"), every button let go ("w", pad_wait_release), and
# after a list with a model in it the two VSync(4) in which the CD's callbacks are
# put back (sub_80027c8c); `then` comes after, the screen standing meanwhile. With
# nothing on the pad -- the checks that hand a screen its words one by one -- it
# comes at once. Until 2026-12-30 the menu was gone with the press.
# @port engine -- the waits between a menu's last word and its end
func _ends(waits: Array, then: Callable) -> void:
	if KFPad.now & 0xFFFF == 0:
		then.call()
		return
	over_screen = state
	over_waits = waits
	over_then = then
	state = "over"


# @port helper -- the screen that stands: the one at its end while its last waits go by
func _up() -> String:
	return over_screen if state == "over" else state


# What the screens asked to hear this pad word, played: ui_sound's modes and
# the sliders' sound at the volume they set; the music's volume asked for is
# dropped, the port having no music.
# @port engine -- heard handed to KFAudio
func _heard() -> void:
	var a := KFAudio.get_audio()
	for c in heard:
		if c is Array:
			if String(c[0]) == "play":
				a.play_at(int(c[1]), int(c[2]), int(c[3]), int(c[4]), int(c[5]))
			elif String(c[0]) == "music":
				# SsSeqSetVol on the music's number (0x801b0a08), as the
				# quit's wait turns it down a step each time round
				a.lib.seq_set_vol(a.music_seq, int(c[1]), int(c[2]))
		else:
			a.ui(int(c))
	heard.clear()


# The game's menu frame while the port follows the emulator (ghost.gd), one
# line of menu.txt as kfrec.lua's menu_arm writes it: the game frame, the menu
# frame, K= the colours, then the drawing routines the game called, in order,
# with what they were handed -- each run through this file's copy of it, so
# what stands on the screen is how the port draws what the game drew. "" puts
# it away.
# @port check -- the game's menu calls run through the port's copies, for the comparison
func follow(line: String) -> void:
	if line == "":
		if state == "follow":
			state = ""
			visible = false
			ot = {}
			queue_redraw()
		return
	if data.is_empty():
		return
	var o := {}
	for t in line.split(" ", false).slice(2):
		var body: String = t.substr(2)
		var parts := body.split("|")
		var v := _ints(parts[0])
		match t.substr(0, 2):
			"K=":
				look = {"box": v[0], "text": v[1], "shadow": v[2], "pulse": v[3], "pulse2": v[4],
					"confirm": v[5], "cancel": v[6], "semi": v[7], "bright": v[8]}
			"S=":
				status_page(o, look, {"exp": v[0], "level": v[1], "hp": v[2], "hp_max": v[3],
					"mp": v[4], "mp_max": v[5], "stat": v[6], "wis": v[7], "working": v.slice(8, 13),
					"paralyze": v[13], "curse": v[14], "slow": v[15], "poison": v[16], "dark": v[17],
					"gold": v[18]})
			"P=":
				menu_page(o, look, v[0], v[1], v[2], v[3])
			"L=":
				panel(o, look, _list(parts), v[0])
			"A=":
				answers(o, look, _label(parts[1]), _label(parts[2]), v[0])
			"G=":
				gold_readout(o, look, v[0])
			"O=":
				options_page(o, look, v[0], v[1], v[2])
			"D=":
				display_values(o, look, Array(body.hex_decode()))
			"V=":
				sound_sliders(o, look, Array(body.hex_decode()))
			"B=":
				var lines := []
				for p in parts.slice(1):
					lines.append(_label(p))
				message_box(o, look, v[0], lines, v[1], v[2], v[3], v[4], v[5])
			"R=":
				ratings_page(o, look, v.slice(0, 8), v.slice(8, 17))
	ot = o
	state = "follow"
	visible = true
	queue_redraw()


# @port helper -- "1,2,3" as [1, 2, 3]; a field that is not a number (a title's hex) as 0
static func _ints(s: String) -> Array:
	var out := []
	for x in s.split(","):
		out.append(int(x) if x.is_valid_int() else 0)
	return out


# @port helper -- a label kfrec.lua sent, x/y/glyphs in hex, as [x, y, glyphs]
static func _label(s: String) -> Array:
	var p := s.split("/")
	return [int(p[0]), int(p[1]), Array(p[2].hex_decode())]


# A list record as kfrec.lua sent it, as panel takes one: the head's fields,
# then a row/name/second name/count/cost for each row shown; the rows not shown
# are not drawn, and stand empty.
# @port helper -- ui_panel's record, out of menu.txt
static func _list(parts: PackedStringArray) -> Dictionary:
	var h := parts[0].split(",")
	var n := int(h[6])
	var names := []
	var names2 := []
	var counts := []
	var costs := []
	for k in n:
		names.append([])
		names2.append([])
		counts.append(0xFF)
		costs.append(-1)
	for p in parts.slice(1):
		var r := p.split("/")
		var k := int(r[0])
		if k < 0 or k >= n:
			continue
		names[k] = Array(r[1].hex_decode())
		names2[k] = Array(r[2].hex_decode())
		counts[k] = int(r[3])
		costs[k] = int(r[4])
	return {"tx": int(h[1]), "ty": int(h[2]), "title": Array(h[3].hex_decode()) if int(h[1]) != 0 else [],
		"x": int(h[4]), "y": int(h[5]), "count": n, "rows": int(h[7]), "first": int(h[8]),
		"sel": int(h[9]), "sel_row": int(h[10]), "length": int(h[11]), "qty": int(h[12]),
		"gold": int(h[13]), "names": names, "names2": names2, "counts": counts, "costs": costs}


# frame_begin (0x80026fe4): the chosen row's pulse goes round 0..0x5f, one a
# frame, and starts again from 0x30 when the choice has just moved (gp+0x54);
# the second (gp+0x50) goes round beside it and is never put back.
# @orig game:0x80027090 frame_begin+0xac  status:verified -- both pulses through the lit plates, every word's picture against the game's own run whole: tools/worldframe.py --only menu, 18 208 of 18 208 frames over all 28 levels; a pulse begun at 0x31, or the second two a frame, fails
func pulse_step() -> void:
	look["pulse"] = (int(look["pulse"]) + 1) % 0x60
	look["pulse2"] = (int(look["pulse2"]) + 1) % 0x60
	if moved:
		look["pulse"] = 0x30
		moved = false
	if state == "map":
		map_st["frames"] = int(map_st.get("frames", 0)) + 1
	if state == "paper":
		paper_st["frames"] = int(paper_st.get("frames", 0)) + 1
	if state == "key":
		key_st["frames"] = int(key_st.get("frames", 0)) + 1
	_model_frame()


# The turning model's frame on the screens that show one: the read under
# way taken as done (Godot's resources are at hand), then sub_80025be8 --
# every list hands it the chosen row's thing after frame_begin -- USE ITEM
# (0x8001ad80), the equipment's list and BUTTON list (0x8001cf70,
# 0x8001d6e8), STORE and TAKE OUT (0x8001e10c, 0x8001e3dc), buying and
# selling (0x8002159c, 0x80021944), the sage (0x80021c40) -- and so does
# their ui_prompt (0x80024f20); a list with no rows nothing; the guide its
# thing, but for a spell's page (ui_guide 0x800251b4).
# @port engine -- sub_80025be8 a frame, as the lists' loops and ui_prompt's call it after frame_begin
func _model_frame() -> void:
	model_drawn = false
	var w := KFMenuModel.m
	KFMenuModel.read_done(w)
	var on := int(KFGame.display[2]) != 0
	var s := _model_list()
	if not s.is_empty() and int(s.get("count", 0)) > 0:
		var ids: Array = s["items"] if s.has("items") else s["ids"]
		model_drawn = KFMenuModel.turn(w, int(ids[int(s["sel"])]), on, true)
	elif state == "guide" and str(guide["back"]) in MODEL_SCREENS and int(guide["kind"]) != 1:
		model_drawn = KFMenuModel.turn(w, int(guide["thing"]), on, true)   # ui_guide 0x800251b4


# The list up now whose chosen row's thing the model is -- USE ITEM, the
# equipment's list and its BUTTON list (its things; a spell's row 0xff),
# the storage, the shops and the sage, and their prompts -- or {}.
# @port helper -- which of the port's lists stands for the routine calling sub_80025be8
func _model_list() -> Dictionary:
	match _up():
		"use_item", "prompt":
			return list
		"equip_list", "equip_prompt", "button_list", "button_prompt":
			return chooser
		"storage_list":
			return stash
		"shop_list":
			return stall
		"sage":
			return sage
	return {}


# menu_model_pick from a screen of the port's: the row's thing kept to be
# read while OPTION 2's switch is on; the quantity it answers is the list's.
# @port helper -- KFMenuModel.pick on the port's window with the switch as KFGame keeps it
static func model_pick(id: int) -> int:
	return KFMenuModel.pick(KFMenuModel.m, id, int(KFGame.display[2]) != 0)


# sub_800305d8's way into the menu, player.gd's pause_calls acted out:
# render_frame_bare (bare_frame),
# the level's load waited out (crossing.gd stand_first has, before this is
# called), map_mark_seen, sub_800290d8 (Godot's -- the port
# lets go of nothing), pause_menu (_open). Not while the port follows the
# emulator, whose menu is the game's, or another screen is up.
# @port engine -- pause_calls on the port's nodes
func pause() -> void:
	if data.is_empty() or player == null or state != "" or KFGame.follow or KFGame.modal:
		return
	var b0 := int(KFGame.block[0]) if KFGame.block.size() > 0 else KFGame.level
	for c in player.pause_calls(b0):
		match str(c[0]):
			"render_frame_bare":
				if KFCrossing.bared:           # drawn before a level was waited for
					player.still_frame()
				else:
					player.bare_frame()
				KFCrossing.bared = false
			"map_mark_seen":
				if KFMap.rects.size() == KFMap.SLOTS * 4:
					KFMap.mark_seen()
			"pause_menu":
				_open()


# pause_menu's answer, player.gd's menu_answered acted out: the screen put
# away, then a thing to use_item (godot/useitem.gd, through loot.gd) after
# render_frame's frame; game_exit 2 to _quit, game_main's
# arm for it; save_loaded_fixup as the save laid where the coming world
# takes it (KFCard.put, player.gd take_save), level_enter_anew to
# KFCrossing.enter_anew; clear_movement_state to clear_movement. `b` is the
# block the answer goes with: the loaded save's for -3, the one in hand else.
# @port engine -- menu_answered's calls on the port's nodes
func _answer(a: int, loaded := {}) -> void:
	_close(1 if a == -3 or a == -2 else 0)    # pause_menu's sub_80027310 (0x8001a954)
	var b = loaded["block"] if loaded.has("block") else KFGame.block   # PackedByteArray or Array
	var bb := []
	for i in 5:
		bb.append(int(b[i]) if i < b.size() else 0)
	for c in player.menu_answered(a, int(bb[0]), int(bb[3]), int(bb[4])):
		match str(c[0]):
			"render_frame":
				player.hold_frame()
			"use_item":
				var lt := get_node_or_null("../../Loot")
				if lt:
					lt.use_item(int(c[1]))
			"game_exit":
				_quit()
			"save_loaded_fixup":
				KFCard.put(loaded)
				player.carry_over(Vector3i(player.gx, player.gy, player.gz))   # what the save has not stays as it is
				var w := KFCard.num(loaded, "weapon") & 0xFF
				KFDisc.stands = 0 if w == 0xFF else KFDisc.takes(4, 0x62 + w)     # its equip_weapon's model, read before the level
				KFInfo.note("menu: a save loaded, level %d" % KFGame.level)
			"level_enter_anew":
				var cr := get_node_or_null("../../Crossing")
				if cr != null and KFDisc.timed and not KFGame.enhanced:
					cr._keep_picture(true)      # the "loading" box, which stands through the level's reads
				KFCrossing.enter_anew([int(c[1]), int(c[2]), int(c[3]), int(c[4]), int(c[5])])
			"clear_movement_state":
				player.clear_movement()


# sub_8001a634, the PAUSE screen, which player_controller calls while the
# pause's slot is held (0x80031168), whatever the player's state: over the
# frame on the screen (sub_80027198 -- the port's world, held), the music cued
# off (pause_music), ui_sound(0xc), every button let go; then its frames
# (pause_frame) and a pad word every two of them until one holds the slot
# again (_step). The movement is left as it was: nothing here clears it.
# @orig game:0x8001a634 sub_8001a634  status:verified 100/100 -- the music's two cues, the sounds and the words it takes, with pause_press and pause_music; tools/pausescreen.py, the game's own run whole over menu1 (the self-test's the PAUSE screen:); the cues are said, the port having no music to cue
func pause_screen() -> void:
	if data.is_empty() or player == null or state != "" or KFGame.follow or KFGame.modal:
		return
	KFGame.modal = true
	_set_aside()
	state = "pause"
	visible = true
	acc = 0.0
	_pause_music(false)
	hear(0xC)
	_heard()
	KFPad.wait_release()
	KFInfo.note("menu: the pause")


# The PAUSE screen as it goes, once every button is let go (0x8001a718): the
# music on, sub_80027310(0), and the frame that was under way.
# @port helper -- pause_screen's end
func _pause_over() -> void:
	_pause_music(true)
	_music_back(0)
	state = ""
	visible = false
	KFGame.modal = false
	KFInfo.note("menu: the pause over")


# sub_8001a634's frame, two of them a pad word: ui_label_plate of the record
# at 0x8007e5a0 at (0x6a, 0x71), and "pause" (gp + 0x6c) in the small
# letters, shadowed, row 0, at (0x8c, 0x74).
# @orig game:0x8001a6a8 sub_8001a634+0x74  status:verified 40/40 -- frames primitive for primitive against the game's own over menu1 (tools/pausescreen.py)
static func pause_frame(o: Dictionary, lk: Dictionary) -> void:
	label_plate(o, lk, rec("0x8007e5a0"), 0x6A, 0x71)
	small_text(o, lk, 0x8C, 0x74, data["words"]["pause"], 1, 0)


# The word that ends the PAUSE screen: one holding the pause's slot
# (bind_pause, 0x80081882).
# @orig game:0x8001a6f0 sub_8001a634+0xbc  status:verified 100/100 -- the words it takes, against the game's own (tools/pausescreen.py)
static func pause_press(word: int, pause: int) -> bool:
	return (word & pause) != 0


# The music around the PAUSE screen: with the music on (0x801b25dc) and
# playing (0x801b0a04 1), cue_sound of what plays (0x801b0a08) as it comes up
# and sub_80067acc of it as it goes; else nothing.
# @orig game:0x8001a644 sub_8001a634+0x10  status:verified 100/100 -- the calls over the three bytes strewn, both ends (tools/pausescreen.py)
static func pause_music(on: int, playing: int, cue: int, back: bool) -> Array:
	if on == 0 or playing != 1:
		return []
	return [["sub_80067acc" if back else "cue_sound", cue]]


# pause_music over the port's state: the music on is OPTION 1's music byte
# (0x801b25dc, KFGame.sound[1]) unless `on` says otherwise -- menu_load's
# gp+0x170, KFGame.music_kept; playing and the sequence's number KFAudio
# keeps (0x801b0a08); its calls carried out -- cue_sound pauses the
# sequence (SsSeqPause), sub_80067acc plays it on from where it stood.
# @port engine -- pause_music's calls, to libsnd.gd's seq_pause and seq_replay
func _pause_music(back: bool, on := -1) -> void:
	var au := KFAudio.get_audio()
	var music := int(KFGame.sound[1]) if on < 0 else on
	for c in pause_music(music, au.music_playing, int(au.music_seq), back):
		if String(c[0]) == "cue_sound":
			au.lib.seq_pause(int(c[1]))
		else:
			au.lib.seq_replay(int(c[1]))
		KFInfo.note("menu: the music: %s" % str(c))


# pause_menu's main page after its word (sub_800221e8): PadRead(1), the
# buttons held, and R1 (8) and L1 (4) both held put the cell readout
# (cell_readout) into the next two frames, before the status page.
# @orig game:0x8001a8e8 pause_menu+0x174  status:verified -- the held word's two bits, kept for the frames, against the main page's own picture, the figures up and not: tools/worldframe.py --only menu, 9322 of 9322 frames over all 28 levels, 11 250 pictures; with R1 alone, or never, it fails
func readout_test(held: int) -> void:
	readout = (held & 8) != 0 and (held & 4) != 0


# sub_8001a9dc, pause_menu's hidden readout: the level loaded (0x8018fadd)
# times 10000, the player's cell across (x >> 11) times 100 and along
# (z >> 11), in six digits with leading zeroes (number_digits(v, 6, 1, 0):
# the last six of a bigger one), in the menus' figures at (0xf7, 0xd2).
# @orig game:0x8001a9dc sub_8001a9dc  status:verified 40/40 -- frames primitive for primitive against the game's own over menu1, the level and the place strewn (tools/pausescreen.py)
static func cell_readout(o: Dictionary, lk: Dictionary, lv: int, x: int, z: int) -> void:
	draw_number(o, lk, rec(NUMBER_STYLE), 0xF7, 0xD2,
		number_digits(lv * 10000 + (x >> 11) * 100 + (z >> 11), 6, 1, 0))


# pause_menu's start (0x80027198 and its first frames): the world held, the
# main page up.
# @orig game:0x8001a774 pause_menu  status:verified -- whole: the six lines, the status page behind them, its 0xc as it comes up (0x8001a7ec), the lines through sub_800221e8 with their sounds (_step's "main"), the six screens and what USE ITEM, USE MAGIC and SYSTEM answer, the spell cast; its loop's model held to the game's own run whole, tools/ui.py pages_check (3000 of 3000 runs of the five pages: the sounds, the screens opened, what each returns); the screen kept and put back (sub_80027198, sub_80027310) is the port's world held; the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, 2731 pause menus
func _open() -> void:
	KFGame.modal = true
	_set_aside()
	readout = false                     # its first frames test nothing
	main_sel = 0                        # 0x8001a77c: the first line, wherever it was left
	state = "main"
	visible = true
	acc = 0.0
	hear(0xC)                           # 0x8001a7ec, ui_sound(0xc) after the first frames
	_heard()
	KFInfo.note("menu: open")


# read_overlay_arg2 (0x8001fa60), GAME.EXE's first screen, which game_main
# runs once its block of initialisation is done: over what is on the screen
# (sub_80027198 -- the "Data Loading" card), "checking memory card" with no
# title (sub_8002090c, sub_8001eb3c(9, ...)), the card started (sub_80028034),
# then _title_probe. With no world under it: the title's own node puts it
# up (loadscreen.gd) and `on_title` takes the answer.
# @orig game:0x8001fa60 read_overlay_arg2  status:verified -- whole, inside game_main: 84 of 84 screens of the game's own over the 28 levels, the boxes, the words read, the sounds, the slot and the card after (tools/worldframe.py --only start, godot/framecheck.gd); sub_80027310(0) at its end, the music put back, not run there
func open_title(arg2: int, answer: Callable) -> void:
	title = true
	_set_aside()
	title_arg2 = arg2
	on_title = answer
	state = "title_probe"
	visible = true
	acc = 0.0
	KFInfo.note("menu: the title's screen, overlay_arg2 %d" % arg2)


# read_overlay_arg2 under its box: card_state up to ten times while it
# answers otherwise than 0 -- the port's card file answers alike each time.
# Anything but 0 and 2 puts up "memory card is required for playing this
# game" (sub_8001fe9c), wider; else sub_800281c4 lists the card (twice when
# it says full and lists nothing). Saves on it: on CONTINUE (overlay_arg2 1)
# ui_sound(0xc) and sub_8001fc5c's list, on NEW -1. None: a full card puts
# up "vacant block is less then required" (sub_8001ff94), and -1 either way.
# @port engine -- the card asked (KFCard), and title_way's way taken
func _title_probe() -> void:
	var found := KFCard.saves()
	var way := title_way(KFCard.check(), found.size(), KFCard.room(), title_arg2)
	match way:
		"required", "vacant":
			title_box = way
			state = "title_box"
		"list":
			hear(0xC)                      # 0x8001fc08
			saves = title_list(found)
			state = "load"
		_:
			_title_answer(-1, {})


# read_overlay_arg2's way, from the card's state (card_state's last
# answer), how many saves sub_800281c4 listed, whether it said the card had
# room, and overlay_arg2: "required", "vacant", "list" (CONTINUE with saves)
# or "new" (-1 with no box).
# @orig game:0x8001fad8 read_overlay_arg2+0x78  status:verified 120/120 -- card_state's loop, the boxes, the listing and the way to the list, as the game's own takes them over every answer (tools/cardq.py; the self-test's the title's screen:)
static func title_way(card: int, count: int, room: bool, arg2: int) -> String:
	if card != 0 and card != 2:
		return "required"
	if count != 0:
		return "list" if arg2 == 1 else "new"
	return "new" if room else "vacant"


# The title's boxes as sub_8001eb3c is handed them: [title, the lines, x, y,
# w, h, legend] -- the title 9, none; "required" wider, from 0x3c.
# @orig game:0x8001fac0 read_overlay_arg2+0x60  status:verified 120/120 -- the three boxes' arguments and lines, as the game's own hands them over (tools/cardq.py)
static func title_box_args(which: String) -> Array:
	match which:
		"probe":
			return [9, card_box("probe"), 0x46, 0x57, 0xB2, 0x42, 0]
		"required":
			return [9, card_box("required"), 0x3C, 0x57, 0xC6, 0x42, 1]
	return [9, card_box("vacant"), 0x46, 0x57, 0xB2, 0x42, 1]


# sub_8001fc5c's list: load_rows over the card's saves, page 3's line 6 its
# title (ui_menu_label(3, 6)), five rows from y 0x73 in ui_panel mode 8 --
# then the loop menu_load runs (_step's "load", "load_prompt"): the chrome,
# ui_sound(0xc) on a row, ui_prompt(s, 6, 8), the cancel answering -1.
# @orig game:0x8001fc5c sub_8001fc5c  status:verified -- as read_overlay_arg2, its lists among them; the loop shared with menu_load's, the loading and its box _title_load's
static func title_list(found: Array) -> Dictionary:
	var s := load_list(found)
	s["title"] = data["labels"][3][6][2]
	return s


# sub_8001fc5c's "yes": "loading" with no title (sub_80020dec,
# sub_8001eb3c(9, ...)), save_load_slot -- its 0 answers the slot; anything
# else puts up sub_80020e6c's box for it until a button, and answers the
# slot all the same (0x8001fe70: nothing puts -1 back), so game_main goes on
# as though the save had come in.
# @orig game:0x8001fdcc sub_8001fc5c+0x170  status:verified -- as read_overlay_arg2: 27 slots, 8 of them with the failure's box and the slot answered all the same
func _title_load(slot: int) -> void:
	var r := KFCard.load_slot(slot)
	if int(r[0]) == 0:
		_title_answer(slot, r[1])
		return
	KFInfo.note("menu: the title's slot %d could not be read: %d" % [slot, int(r[0])])
	load_answer = int(r[0])
	state = "load_box"


# The title's screen down and its answer handed on: the slot, or -1, and
# what save_load_slot read of it ({} when it read nothing).
# @port engine -- read_overlay_arg2's answer handed to loadscreen.gd, which game_main's branch is
func _title_answer(slot: int, f: Dictionary) -> void:
	state = ""
	visible = false
	title = false
	queue_redraw()
	if on_title.is_valid():
		on_title.call(slot, f)


# smith_choose's list: item_list over the smith's table (0x80080a06, ui.json
# smith_stock -- five things on the disc), the first five rows' counts made
# what is carried and stored of each (inventory_a + inventory_b, a byte),
# under ui_menu_label(8, 1): page 8's line 1, x 0x1b, y 0x93, three rows,
# the quantity 1.
# @orig game:0x80021dc0 smith_choose+0x2c  status:verified 40/40 -- the list, its counts and its label, through the frames as the game's own draws them (tools/smith.py; the self-test's the smith:)
static func smith_list(inv_a: PackedByteArray, inv_b: PackedByteArray) -> Dictionary:
	var l := item_list(PackedByteArray(data["smith_stock"]), 0, 0x95)
	var ids: Array = l["ids"]
	var counts: Array = l["counts"]
	for i in mini(5, ids.size()):
		counts[i] = (int(inv_a[int(ids[i])]) + int(inv_b[int(ids[i])])) & 0xFF
	return {"tx": 0x1F, "ty": 0x20, "title": data["labels"][8][1][2], "x": 0x1B, "y": 0x93,
		"rows": 3, "length": 0x18, "count": ids.size(), "names": l["names"], "counts": counts,
		"ids": ids, "sel": 0, "first": 0, "sel_row": 0, "qty": 1, "asking": false, "prompt": 0}


# One pad word of smith_choose: on the list, ui_menu_chrome kind 0 -- the
# cancel answers -1, a row chosen sounds ui_sound(0xd) and asks
# ui_prompt(s, 9, 0xc), "makeit" and "cancel"; in the prompt, its first
# answer answers the row's thing and anything else is the list again. The
# thing, -1, or null to go on.
# @orig game:0x80021ea8 smith_choose+0x114  status:verified 100/100 -- the loop, the prompt and the answer, as the game's own on scripted pads, the sounds among them (tools/smith.py)
static func smith_press(s: Dictionary, press: int, confirm: int, cancel: int):
	if bool(s["asking"]):
		var q := prompt_press(int(s["prompt"]), press, confirm, cancel)
		s["prompt"] = int(q[0])
		if q[1] == null:
			return null
		s["asking"] = false
		if int(q[1]) != -1:
			return int(s["ids"][int(s["sel"])])
		return null
	var c := chrome_pad(s, press, 0, confirm, cancel)
	if int(c[1]) == -1:
		return -1
	if int(c[0]) == 1:
		hear(0xD)                       # 0x80021ee0
		s["asking"] = true
		s["prompt"] = 0
	return null


# smith_choose's end for a thing chosen: one of thing 124 gone -- out of the
# pack, else out of the storage, if either has one.
# @orig game:0x80021f7c smith_choose+0x1e8  status:verified 100/100 -- thing 124's two counts after, as the game's own leaves them
static func smith_take(inv_a: PackedByteArray, inv_b: PackedByteArray) -> void:
	if int(inv_a[0x7C]) != 0:
		inv_a[0x7C] = int(inv_a[0x7C]) - 1
	elif int(inv_b[0x7C]) != 0:
		inv_b[0x7C] = int(inv_b[0x7C]) - 1


# smith_choose (0x80021d94), which level 3's entry 4, arm 1, asks for: the
# list over what stands on the screen, with the turning model off while it
# runs (0x801b25df 0, put back), ui_sound(0xc), then the loop; `smith_answer`
# the thing or -1 (loot.gd hands it back to the arm).
# @orig game:0x80021d94 smith_choose  status:verified -- whole: the list, the loop, the prompt, the answer and thing 124 taken, verified (tools/smith.py); its turning model is off while it runs (0x801b25df 0), and its list hands ui_menu_chrome no things, so no model -- the port's "smith" picks none and turns none; the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, the smith 8 times
func open_smith(inv_a: PackedByteArray, inv_b: PackedByteArray) -> void:
	KFGame.modal = true
	_set_aside()
	smith = smith_list(inv_a, inv_b)
	smith_answer = -1
	state = "smith"
	visible = true
	acc = 0.0
	hear(0xC)                           # 0x80021e98, after the first two frames
	_heard()
	KFInfo.note("menu: the smith, %d things" % int(smith["count"]))


# text_pager (0x8001d944), status/records' CONVERSATION, as it opens: how
# many talkers the records have (records_talkers), each listed
# (records_talker); with any, the first's page fetched (_records_fetch).
# `reads` are the STALK.T entries read, in order -- the port's pages are
# stalk/<entry>.png and stalk/face<id>.png (tools/records.py).
# @orig game:0x8001d944 text_pager  status:verified 40/40, 100/100 -- the talkers, the lines, the pad's arms and their sounds, as the game's own runs them over menu1 (tools/records.py; the self-test's the records:)
static func records_open(m: PackedByteArray) -> Dictionary:
	var n := KFSeq.talkers(m)
	var ids := []
	for k in n:
		ids.append(KFSeq.talker(m, k))
	var st := {"ids": ids, "k": 0, "j": 0, "lines": [], "page": -1, "reads": []}
	if n > 0:
		_records_fetch(st, m)
	return st


# text_fetch_page for the k-th talker: STALK.T 0x348 + its id, its
# portrait; the list of its lines heard; then the first drawn.
# @orig game:0x8001dbc4 text_fetch_page  status:verified 100/100 -- the portrait's entry and the list (KFSeq.heard_lines); the disc's read and the upload into VRAM are the port's pictures
static func _records_fetch(st: Dictionary, m: PackedByteArray) -> void:
	var k := int(st["k"])
	(st["reads"] as Array).append(0x348 + int(st["ids"][k]))
	st["lines"] = KFSeq.heard_lines(m, k)
	st["j"] = 0
	_records_draw(st, m)


# text_draw_page (k, the line): the page cleared and, when records_line gives
# an entry -- none over 0xf000 -- that STALK.T entry on it.
# @orig game:0x8001dcd0 text_draw_page  status:verified 100/100 -- the entry and whether it is read; the clearing and the read are the port's picture or none
static func _records_draw(st: Dictionary, m: PackedByteArray) -> void:
	var lines: Array = st["lines"]
	var jv: int = int(lines[int(st["j"])]) if int(st["j"]) < lines.size() else 0
	var e := KFSeq.line_entry(m, int(st["k"]), jv)
	if e > 0xF000:
		st["page"] = -1
		return
	st["page"] = e
	(st["reads"] as Array).append(e)


# One pad word of text_pager: with no talker any button ends it, ui_sound(0xe);
# else the cancel ends it so; UP and DOWN go through the talker's lines,
# LEFT and RIGHT through the talkers, each with ui_sound(0xc), at the ends
# as well -- in that order. True when it ends.
# @orig game:0x8001da4c text_pager+0x108  status:verified 100/100 -- the loop's arms, as the game's own on scripted pads
static func records_press(st: Dictionary, m: PackedByteArray, press: int, cancel: int) -> bool:
	var n: int = (st["ids"] as Array).size()
	if n == 0:
		if press != 0:
			hear(0xE)
			return true
		return false
	if press & cancel:
		hear(0xE)
		return true
	var count: int = (st["lines"] as Array).size()
	if press & UP:
		hear(0xC)
		if int(st["j"]) > 0:
			st["j"] = int(st["j"]) - 1
			_records_draw(st, m)
	elif press & DOWN:
		hear(0xC)
		if int(st["j"]) < count - 1:
			st["j"] = int(st["j"]) + 1
			_records_draw(st, m)
	elif press & LEFT:
		hear(0xC)
		if int(st["k"]) > 0:
			st["k"] = int(st["k"]) - 1
			_records_fetch(st, m)
	elif press & RIGHT:
		hear(0xC)
		if int(st["k"]) < n - 1:
			st["k"] = int(st["k"]) + 1
			_records_fetch(st, m)
	return false


# sub_80023ce8 (talker), a frame of CONVERSATION: the frame (0x1f, 0x20,
# 0x102, 0xb0); buttons 8 and 9 with "talk" and "character", shadowed, and
# the cancel with "return"; and for a talker, -1 none: its line's page (0xf8
# by 0xc8 at (0x2c, 0x24), page 0x1f, CLUT 0x7806, the text's colour, depth
# 0x1e) and, with the boxes clear, its shadow a pixel down and right (grey
# 0x10, 0x1f); the portrait (0x40 by 0x2f at (0x28, 0x98), UV (0, 0xd0) of
# page 0xbf -- GetTPage(1, 1, 0x3c0, 0x100) -- CLUT 0x7f80, grey 0x60); the
# name, shadowed, at (0x6b, 0x9a).
# @orig game:0x80023ce8 records_frame  status:verified 40/40 -- its frames, primitive for primitive, as the game's own draws them over menu1 (tools/records.py)
static func records_frame(o: Dictionary, lk: Dictionary, st: Dictionary) -> void:
	var words: Dictionary = data["talk_records"]
	frame(o, lk, 0x1F, 0x20, 0x102, 0xB0)
	button(o, lk, 0x7D, 0xBE, 8)
	small_text(o, lk, 0x8C, 0xBF, words["talk"], 1)
	button(o, lk, 0xB2, 0xBE, 9)
	small_text(o, lk, 0xC1, 0xBF, words["character"], 1)
	button(o, lk, 0x80, 0xD6, int(lk["cancel"]))
	small_text(o, lk, 0x8A, 0xD6, data["words"]["return"])
	var ids: Array = st["ids"]
	if ids.is_empty():
		return
	var id := int(ids[int(st["k"])])
	var img := "stalk/%d" % int(st["page"]) if int(st["page"]) >= 0 else "stalk/none"
	var q := quad(0x2C, 0x24, 0xF8, 0xC8, 0, 0, 0xF8, 0xC8, 0x1F, 0x7806, grey(int(lk["text"])), 0)
	q["image"] = img
	add(o, 0x1E, q)
	if int(lk["semi"]) == 1:
		var sh := quad(0x2D, 0x25, 0xF8, 0xC8, 0, 0, 0xF8, 0xC8, 0x1F, 0x7806, grey(0x10), 0)
		sh["image"] = img
		add(o, 0x1F, sh)
	var f := quad(0x28, 0x98, 0x40, 0x2F, 0, 0xD0, 0x40, 0x2F, 0xBF, 0x7F80, grey(0x60), 0)
	f["image"] = "stalk/face%d" % id
	add(o, 0x1E, f)
	small_text(o, lk, 0x6B, 0x9A, words["names"][id] if id < (words["names"] as Array).size() else [], 1)


# sage_rows (0x8001b150) over inventory_a 0..0x95 -- the things carried whose
# byte in the guide's table (0x80081780) is 5: each its name, its count and
# its number -- under ui_menu_label(8, 0): page 8's line 0 its title, x 0x1b,
# y 0x93, three rows of 24-letter names, the selection 0, the quantity 1.
# @orig game:0x8001b150 sage_rows  status:verified 40/40, 80/80 -- through sage_choose's frames and runs as the game's own (tools/sage.py; the self-test's the sage:)
# @orig game:0x80021ad8 sage_choose+0x2c  status:verified 40/40 -- sage_rows over the pack and ui_menu_label(8, 0), the count, the names and the counts into the list
static func sage_list(inv: PackedByteArray, req: PackedByteArray) -> Dictionary:
	var names := []
	var counts := []
	var ids := []
	for i in range(0, 0x96):
		if int(inv[i]) != 0 and int(req[i]) == 5:
			names.append(data["names"][i])
			counts.append(int(inv[i]))
			ids.append(i)
	return {"tx": 0x1F, "ty": 0x20, "title": data["labels"][8][0][2], "x": 0x1B, "y": 0x93,
		"rows": 3, "length": 0x18, "count": ids.size(), "names": names, "counts": counts,
		"ids": ids, "sel": 0, "first": 0, "sel_row": 0, "qty": 1}   # ui_menu_label's gp+0x48 1


# One pad word of sage_choose's loop: ui_menu_chrome on the list -- its
# second argument the list's numbers, neither of the two kinds that move a
# quantity -- and ui_sound(0xd) on a row chosen; the cancel, or any button
# on an empty list, answers -1. The thing chosen, -1, or null to go on.
# @orig game:0x80021ba8 sage_choose+0xfc  status:verified 80/80 -- the loop: the chrome, the sound, the answer, as the game's own runs it on scripted pads (tools/sage.py)
static func sage_press(s: Dictionary, press: int, confirm: int, cancel: int):
	var c := chrome_pad(s, press, 3, confirm, cancel, s["ids"])
	if int(c[1]) == -1:
		return -1
	if int(c[0]) == 1:
		hear(0xD)                       # 0x80021c20
		return int(s["ids"][int(s["sel"])])
	return null


# sage_choose's end for the thing chosen: its byte in the guide's table made
# 4 -- the full description, the guide's from then on -- and the page: one
# of 300..318 for the nineteen things the switch at 0x800114e8 names
# (ui.json sage_pages), the thing's own number for any other.
# @orig game:0x80021c78 sage_choose+0x1cc  status:verified 80/80 -- the byte and the page, as the game's own answers and leaves the table
static func sage_page(ident: int, req: PackedByteArray) -> int:
	req[ident] = 4
	return int(data["sage_pages"].get(str(ident), ident))


# sage_choose (0x80021aac), the service 0x30 of a conversation's end when
# the wise fruits' count is 4 (script_interpreter's .L23): the list, two
# frames, ui_sound(0xc), then the loop; `sage_answer` the page -- ITEM.T
# 0x1e8 + it is what script_interpreter shows (loot.gd) -- or -1.
# @orig game:0x80021aac sage_choose  status:verified -- whole: the list, the loop, the byte and the page, verified (tools/sage.py, the model stood in for there); the turning model picked before its first frames, a frame each (menu.gd _model_frame), let go as it ends; the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, the sage 14 times
func open_sage(inv: PackedByteArray) -> void:
	KFGame.modal = true
	_set_aside()
	disc_tables()
	sage = sage_list(inv, KFGame.guide_require)
	sage_answer = -1
	if int(sage["count"]) > 0:
		model_pick(int(sage["ids"][int(sage["sel"])]))
	state = "sage"
	visible = true
	acc = 0.0
	hear(0xC)                           # 0x80021b90, after the first two frames
	_heard()
	KFInfo.note("menu: the sage, %d things" % int(sage["count"]))


# LOAD answered "yes", under the "loading" box: save_load_slot reads the
# slot. Its 0 is menu_system's -3, and sub_800305d8 runs save_loaded_fixup
# and the level's state -- in the port the same way the title's CONTINUE
# goes (loadscreen.gd): the save put back, its level loaded. Anything else
# puts up sub_80020e6c's box for the answer until a button, and menu_load's
# -1 has menu_system back on its page (0x8001e978..0x8001e9c4).
# @orig game:0x8001e710 menu_load  status:verified -- the game's own run whole over cards of any contents, out of the pause menu, the frames on the save's level after it: tools/worldframe.py --only load, 15 785 frames and 136 menus (framecheck.gd); the "checking" box, the list, the choice, the prompt, the "loading" box, the load and the failure's box until a button, and the music's pause and return through pause_music over gp+0x170 (KFGame.music_kept, sub_80027198's copy of the music byte as the pause menu came up), KFAudio.music_playing and music_seq (_set_music_pause); the card's probe (sub_80028034, sub_800281c4 up to five times while it lists nothing) is answered at once by the port's card file
func _load(slot: int) -> void:
	var r := KFCard.load_slot(slot)
	if int(r[0]) != 0:
		KFInfo.note("menu: slot %d could not be read: %d" % [slot, int(r[0])])
		load_answer = int(r[0])
		state = "load_box"
		return
	var f: Dictionary = r[1]
	var lv := int((f["block"] as PackedByteArray)[0])
	if not ResourceLoader.exists("res://world%02d.tscn" % lv):
		KFInfo.note("level %d is not built (python3 tools/level3d.py %d)" % [lv, lv])
		state = "system"
		_set_music_pause(false)
		return
	KFInfo.note("menu: slot %d read" % slot)
	# menu_system's and pause_menu's -3: sub_800305d8's save_loaded_fixup and
	# level_enter_anew over the save's block (_answer, menu_answered)
	_answer(-3, f)


# save_to_slot (slot), "yes" in menu_save's prompt: the card checked
# (card_state, KFCard.check) -- 0 goes on to the write; 1, no card, puts
# up sub_8002098c's box; 2, a card that takes no file, asks card_format_question's
# question, whose "yes" formats it (card_format, its answer not looked at)
# and goes on to the write, and whose "no" puts up sub_80020b7c's box; any
# other answer puts up sub_80020a84's. Each box stays until a button.
# @orig game:0x800203c8 save_to_slot  status:verified -- the game's own run whole over cards of any contents, the card byte for byte after it: tools/worldframe.py --only save, 16 440 frames and 403 menus (framecheck.gd); the card's answer and the way each goes, the question, the format, the "saving" box, the write, its answers' boxes and the button that ends them
func _save_check(slot: int) -> void:
	save_slot = slot
	var card := KFCard.check()
	KFInfo.note("menu: the card answers %d" % card)
	if card == 0:
		state = "saving"
	elif card == 2:
		format_sel = 1                  # card_format_question's $s1: the question opens on "no"
		state = "format"
	else:
		save_box = "no_card" if card == 1 else "failed"
		state = "save_box"


# The write under the "saving" box (save_to_slot's .L5): save_write_slot
# over the port's state gathered -- 0 ends it, 1 puts up the "failed" box
# and 2 the "full" one, each until a button.
# @orig game:0x800204c0 save_to_slot+0xf8  status:verified -- save_write_slot and its answers' boxes, as save_to_slot; that the write fails is not met
func _save(slot: int) -> void:
	var r := KFCard.write_slot(slot, KFCard.gathered(player))
	KFInfo.note("menu: saved into slot %d as %d: %d" % [slot, KFCard.wrote, r])
	if r == 0:
		_close()
		return
	save_box = "failed" if r == 1 else "full"
	state = "save_box"


# The card's boxes: what each of the game's builders writes into its
# caller's buffer before sub_8001eb3c draws it -- a line of 0x1c bytes each,
# x 0x4c, its y, and the 24 glyphs it copies from the address (ui.json
# card_texts, tools/ui.py CARD_TEXTS). One line of 0x70 for a box under way,
# two of 0x69 and 0x78 for an answer.
const CARD_BOXES := {
	"required": [[0x69, 0x8007F488], [0x78, 0x8007F4A0]],      # sub_8001fe9c: "memory card is required / for playing this game"
	"vacant": [[0x69, 0x8007F4D0], [0x78, 0x8007F4E8]],        # sub_8001ff94: "vacant block is less / then required"
	"probe": [[0x70, 0x8007F470]],                             # sub_8002090c: "checking memory card"
	"no_card": [[0x69, 0x8007F590], [0x78, 0x8007F5C0]],       # sub_8002098c: "memory card is not / inserted into the slot"
	"failed": [[0x69, 0x8007F548], [0x78, 0x8007F4B8]],        # sub_80020a84: "cannot save / check memory card"
	"unformatted": [[0x69, 0x8007F530], [0x78, 0x8007F5D8]],   # sub_80020b7c: "cannot save if memory / card is not formatted"
	"full": [[0x69, 0x8007F5F0], [0x78, 0x8007F608]],          # sub_80020c74: "memory card is full / insert a different card"
	"saving": [[0x70, 0x8007F320]],                            # sub_80020d6c: "saving"
	"loading": [[0x70, 0x8007F5A8]],                           # sub_80020dec: "loading"
}
const CARD_X := 0x4C


# The lines of one of the card's boxes, [x, y, glyphs] each; "load_failed" is
# sub_80020e6c's, whose first line is save_load_slot's answer -- 1, the file
# not read, "cannot load", anything else "data error" -- over "check memory
# card".
# @orig game:0x8001fe9c sub_8001fe9c  status:verified 21/21 -- the bytes it writes into its buffer, against the game's own over every snapshot (tools/against.py; the self-test's against the game:)
# @orig game:0x8001ff94 sub_8001ff94  status:verified 21/21 -- the same
# @orig game:0x8002090c sub_8002090c  status:verified 21/21 -- the same
# @orig game:0x8002098c sub_8002098c  status:verified 21/21 -- the same
# @orig game:0x80020a84 sub_80020a84  status:verified 21/21 -- the same
# @orig game:0x80020b7c sub_80020b7c  status:verified 21/21 -- the same
# @orig game:0x80020c74 sub_80020c74  status:verified 21/21 -- the same
# @orig game:0x80020d6c sub_80020d6c  status:verified 21/21 -- the same
# @orig game:0x80020dec sub_80020dec  status:verified 21/21 -- the same
# @orig game:0x80020e6c sub_80020e6c  status:verified 84/84 -- the same, with save_load_slot's two answers and others
static func card_box(which: String, answer := 0) -> Array:
	var spec: Array
	if which == "load_failed":
		spec = [[0x69, 0x8007F560 if answer == 1 else 0x8007F578], [0x78, 0x8007F4B8]]
	else:
		spec = CARD_BOXES[which]
	var out := []
	for l in spec:
		out.append([CARD_X, int(l[0]), data["card_texts"]["0x%x" % int(l[1])]])
	return out


# sub_80020fe8 (lines, n, x, y, w, h, legend): sub_8001eb3c's box with the
# system page's line 5 its title, always -- menu_save's and save_to_slot's.
# @orig game:0x80020fe8 sub_80020fe8  status:verified -- message_box with page 3's line 5 for its title, which sub_8001eb3c reads by its argument: the save's boxes sprite for sprite in the game's own run whole, tools/worldframe.py --only save; line 4 fails it
func save_message(o: Dictionary, lines: Array, x: int, y: int, w: int, h: int, legend: int) -> void:
	message_box(o, look, 5, lines, x, y, w, h, legend)


# QUIT GAME answered "yes" and the "please wait" shown: overlay_arg 1,
# menu_system's -2, pause_menu's, sub_800305d8's game state 2, and game_main's
# arm for it -- next_exe 0, back to the shell, which runs OPEN.EXE; open_main,
# seeing overlay_arg 1, goes straight to the title. The music's fade during
# the wait is _step's (the steps acted by _heard), and the sound's end is
# sub_80015064's, KFGame.shutdown, on the way out.
# @orig game:0x8001e620 menu_system+0x19c  status:verified -- the "please wait" box, 0x5a times, and the music's fade a step each (menu.gd _step's "please_wait"; SsSeqSetVol acted by _heard), the picture and every step of the fade against the game's own run whole: tools/worldframe.py --only menu, 40 games quit in 12 593 of 12 593 frames over all 28 levels; the CD's stop (sub_80061e00) is Godot's
func _quit() -> void:
	KFInfo.note("menu: quit game")
	_close()
	load("res://boot.gd").overlay_arg = 1
	KFGame.leave(get_tree(), KFGame.Exit.TO_OPENING)


# The service at a conversation's end that is a shop (+0x12's high nibble
# 0): render_frame_bare, then menu_shop(n) -- page 6, "buy" and "sell" -- and
# the conversation's end after it.
# @orig game:0x8005c6a8 script_interpreter+0x3a0  status:verified -- .L21: the shop's service, cancelled, and the frame after it: tools/worldframe.py --only talk, 5850 of 5850 frames of the game's own loop over every level with a talker, 27 services among them; framecheck.gd
# @orig game:0x80021114 menu_shop  status:verified -- whole: the page, its 0xc as it comes up (0x80021184), sub_800221e8 over its two lines with their sounds, a list for each, the cancel ending it; its loop's model held to the game's own run whole, tools/ui.py pages_check (3000 of 3000 runs of the five pages: the sounds, the screens opened, what each returns); the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, 132 shops
func open_shop(n: int) -> void:
	KFGame.modal = true
	_set_aside()
	shop = n
	shop_sel = 0
	state = "shop"
	visible = true
	acc = 0.0
	hear(0xC)                           # 0x80021184, ui_sound(0xc) after the first frames
	_heard()
	disc_tables()
	KFInfo.note("menu: shop %d" % n)


# The service at a conversation's end that is an inn (+0x12's high nibble
# 4): render_frame_bare, then the inn's question; its 0 starts the night.
# @orig game:0x8005c6e0 script_interpreter+0x3d8  status:verified -- .L24: the inn's service, and the scene it starts (n & 3): three nights taken in tools/worldframe.py --only scene, 20 160 of 20 160 frames of the game's own loop over the nine levels with one (framecheck.gd); and menu_inn's noise as its page is up (0x8002209c)
func open_inn(n: int) -> void:
	KFGame.modal = true
	_set_aside()
	inn = {"n": n & 0xF, "sel": 0, "gold": int(player.gold)}
	state = "inn"
	visible = true
	acc = 0.0
	hear(0xC)                           # menu_inn's own, 0x8002209c, its page drawn
	_heard()
	KFInfo.note("menu: inn %d" % (n & 0xF))


# menu_save (0x8002008c), which the save point opens: the card looked at
# under its box (sub_8002090c's), its saves listed with the "new" row
# (save_list), ui_sound(0xc), then the list's loop -- a row chosen asks
# ui_prompt(s, 7, 9), and "yes" runs save_to_slot for its slot; the cancel
# ends it. The music's pause around it (cue_sound, 0x80067acc) and the
# menu's own setting aside (0x80027198, 0x80027310) are _set_aside and
# _music_back; nothing clears the movement.
# @orig game:0x8002008c menu_save  status:verified -- the game's own run whole over cards of any contents, the card byte for byte after it: tools/worldframe.py --only save, 16 440 frames and 403 menus (framecheck.gd); the box, the card's wait (card_state while it answers otherwise, at once for the port's card), the list, the choice, the prompt and the save, and the music's pause and return through pause_music (_set_music_pause); the menu's setting aside (0x80027198, 0x80027310) is KFGame.modal's held frame, its music _set_aside's and _music_back's
func open_save() -> void:
	KFGame.modal = true
	_set_aside()
	state = "save_probe"
	visible = true
	acc = 0.0
	_set_music_pause(true)
	KFInfo.note("menu: save")


# Whether a list's last word asks for the guide: looked at on the loop's next
# turn, so the word has moved the list first and the guide is of the row it
# came to -- after a confirm refused as well, and after a view gone back from.
# @orig game:0x8001abd4 menu_use_item+0x150  status:verified -- with the storage's (0x8001e02c, 0x8001e2fc) and the shops' (0x80021454, 0x80021888) alike, the menus run whole in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus, 70 737 words
static func _guide_asked(word: int) -> bool:
	return word & 0x10 != 0 and word & 0x900 == 0


# @port helper -- USE ITEM's list again after the map, a paper or the key's choice, whose word may ask for the guide
func _back_to_things() -> void:
	state = "use_item"
	if _guide_asked(int(list["word"])):
		_open_guide()


# TRIANGLE on a list -- with neither SELECT nor START held, and no prompt up
# -- opens the guide on the chosen row: each list's own call of sub_80024f88,
# kind 0 for a thing, 1 for a spell, 2 buying; the BUTTON list's thing rows
# 0 and its spell rows 1, and no row of "TAKE OFF". False when there is none.
# @port helper -- the lists' calls of sub_80024f88 (menu_use_item 0x8001abf8, menu_use_magic 0x8001c604, ui_equip_page 0x8001cf14, the MAGIC and BUTTON lists 0x8001d2e8 and 0x8001d68c, the storage 0x8001e050 and 0x8001e320, the shops 0x80021478 and 0x800218ac)
func _open_guide() -> bool:
	var s := {}
	var kind := 0
	var ident := 0xFF
	match state:
		"use_item":
			s = list
		"use_magic":
			s = spells
			kind = 1
		"equip_list":
			s = chooser
		"magic_list":
			s = chooser
			kind = 1
		"button_list":
			s = chooser
			if int(s["count"]) > 0 and int(s["items"][int(s["sel"])]) == 0xFF:
				kind = 1
				ident = int(s["spells"][int(s["sel"])])
		"storage_list":
			if int(stash["mode"]) == 1:
				return false
			s = stash
		"shop_list":
			if int(stall["mode"]) == 1:
				return false
			s = stall
			kind = 2 if bool(stall["buy"]) else 0
		_:
			return false
	if int(s["count"]) == 0:
		return false
	if ident == 0xFF:
		var ids: Array = s["items"] if state == "button_list" else s["ids"]
		ident = int(ids[int(s["sel"])])
	if ident == 0xFF:
		return false
	disc_tables()
	var wis := int(player.character.get("wis", 0))
	guide = {"list": s, "entry": guide_open(kind, ident, wis, KFGame.guide_require), "back": state,
		"kind": kind, "thing": ident}
	state = "guide"
	KFInfo.note("menu: the guide, ITEM.T %d" % int(guide["entry"]))
	return true


# @port helper -- shop n's stock: shop 0's the live one, the others' as the disc has them
func _shop_stock(n: int) -> PackedByteArray:
	if n == 0:
		return KFGame.shop0
	return PackedByteArray((data["shops"]["stock"] as Array).slice(150 * n, 150 * n + 150))


# The music's pause around menu_load and menu_save: pause_music's cue_sound
# as it goes down and sub_80067acc as it comes back, both ends asking the
# same byte -- menu_save the music byte itself (0x800200b8, 0x80020374),
# menu_load gp+0x170 (0x8001e714, 0x8001e9d4), the copy sub_80027198 took as
# the pause menu came up: `on`, kept for the return.
# @port helper -- menu_load's and menu_save's music pause over the port's state
func _set_music_pause(paused: bool, on := -1) -> void:
	if paused == music_paused:
		return
	music_paused = paused
	if paused:
		music_asked = on
	_pause_music(not paused, music_asked)


# The music as a menu goes, sub_80027310's part of it (the resource buffers'
# pointers and both draw areas' isbg and dfe, which it puts back too, are
# Godot's): `a0` 1 stops it (sub_800152f8) -- pause_menu's for its answers
# -3 and -2; else the music byte now against the one kept as the menu came
# up (gp+0x170, KFGame.music_kept): turned on, started (sub_80015240);
# turned off, stopped; else left as it plays.
# @orig game:0x80027310 sub_80027310  status:verified -- the music, whether a sequence is open after every menu: tools/worldframe.py --only menu, 18 208 of 18 208 frames over all 28 levels; the buffers' pointers and the draw areas' isbg and dfe are Godot's
func _music_back(a0 := 0) -> void:
	var au := KFAudio.get_audio()
	if a0 == 1:
		au.music_stop()
		return
	var on := int(KFGame.sound[1]) & 0xFF
	var kept := int(KFGame.music_kept) & 0xFF
	if on != 0 and kept == 0:
		au.music_start()
	elif on == 0 and kept != 0:
		au.music_stop()


# What sub_80027198 keeps as any of the eight screens that call it comes up
# (the PAUSE screen, the menu, the title's, the save's, a shop's, the sage's,
# the inn's and the smith's): the music byte into gp+0x170, for sub_80027310
# to hold the byte against as the screen goes (_music_back).
# And panel_colours (0x8001f274): the menus' look by OPTION 2's last and OPTION
# 1's brightness, whichever game or level it was set in. Until 2026-12-26 the
# port's stood as the option's own page had left it, so a save read or another
# level gone to had the boxes clear and the brightness plain again.
# @orig game:0x800272a0 sub_80027198+0x108  status:verified -- the music byte's copy, and panel_colours before every menu, every word's picture against the game's own run whole: tools/worldframe.py --only menu, 18 208 of 18 208 frames over all 28 levels; with the look left as it stood, or the byte 0, it fails; the poses' cache, the resource buffers' pointers, the draw areas and the screen kept are Godot's
func _set_aside() -> void:
	KFGame.music_kept = int(KFGame.sound[1])
	look["confirm"] = int(KFPad.menu_buttons[2])      # the scheme's, of a save read just now
	look["cancel"] = int(KFPad.menu_buttons[3])
	look["semi"] = int(KFGame.display[4])
	look["bright"] = int(KFGame.sound[2])
	look.merge(panel_look(int(look["semi"]), int(look["bright"])), true)


# The movement is left as it was: what clears it is the caller's -- the
# menu's answer (menu_answered's last call), a conversation's end -- and
# nobody's after the save's (0x8005ea04).
# @port helper -- the menu closed, the world going again, the music as sub_80027310 leaves it
func _close(music_a0 := 0) -> void:
	_set_music_pause(false)
	_music_back(music_a0)
	KFMenuModel.close(KFMenuModel.m)
	state = ""
	visible = false
	KFGame.modal = false
	KFInfo.note("menu: closed")


# One frame of whichever screen is up, on the buttons newly down.
# @orig game:0x8001d784 menu_records  status:verified -- whole: status/records' two lines through sub_800221e8 with their sounds, OFFENSE/DEFENSE (menu_ratings) and CONVERSATION (text_pager, records_open); its loop's model held to the game's own run whole, tools/ui.py pages_check (3000 of 3000 runs of the five pages: the sounds, the screens opened, what each returns); the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, STATUS/RECORDS
# @orig game:0x8001d8a4 menu_ratings  status:verified -- the ratings page until a button is pressed; the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, its 0xe as the page goes, which the port had not
# @orig game:0x8001dd94 item_menu  status:verified -- whole: the storage's page, sub_800221e8 over page 2's two lines with their sounds, a list for each, the cancel back to the main page; its loop's model held to the game's own run whole, tools/ui.py pages_check (3000 of 3000 runs of the five pages: the sounds, the screens opened, what each returns); the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, STORAGE
# @orig game:0x8001e484 menu_system  status:verified -- whole: the page, sub_800221e8 over page 3's five lines with their sounds, LOAD, OPTION 1, OPTION 2, BUTTON CONFIG and QUIT GAME and what LOAD and QUIT answer, the cancel back to the main page, the music's fade during QUIT GAME's "please wait"; its loop's model held to the game's own run whole, tools/ui.py pages_check (3000 of 3000 runs of the five pages: the sounds, the screens opened, what each returns); the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, SYSTEM, LOAD and QUIT GAME answered as cancelled there
func _step(press: int) -> void:
	# the confirm and the cancel as apply_control_scheme left them
	look["confirm"] = int(KFPad.menu_buttons[2])
	look["cancel"] = int(KFPad.menu_buttons[3])
	var confirm := int(KFPad.menu_buttons[0])
	var cancel := int(KFPad.menu_buttons[1])
	if state in CHROME_SCREENS and not _screen().ends_with("1") and press & (KFMenuModel.SELECT | KFMenuModel.START):
		# ui_menu_chrome lets pad_read_latch's latch go while SELECT or START
		# is held, and waits for the blank after next (VSync(2)): no drain
		# before the next read, so the model turns, and a move repeats, every
		# four blanks for as long as they are held
		KFPad.latched = false            # @orig game:0x800227a8 ui_menu_chrome+0x4ac  status:verified -- tools/worldframe.py --only pace, 59 507 looks at the pad over all 28 levels at the game's own blanks
		pad_st["wait"] = 2
	elif state == "sound" and press & (KFMenuModel.SELECT | KFMenuModel.START):
		KFPad.latched = false            # @orig game:0x8001ee20 menu_sound+0x19c  status:verified -- tools/worldframe.py --only pace, as the chrome's
		pad_st["wait"] = 1               # its own copy of it, with a VSync(0)
	match state:
		"pause":
			# sub_8001a634's loop: one pad word every two frames until one holds
			# the pause's slot; ui_sound(0xc), every button let go, the music
			# cued back and sub_80027310(0) -- the frame as it stood
			if pause_press(press, int(KFPad.binding[KFPad.PAUSE])):
				hear(0xC)
				KFPad.wait_release()
				_ends(["w"], _pause_over)
		"main":
			# pause_menu's loop: sub_800221e8 over the six lines (choice_press,
			# its sounds), a line chosen opening its screen
			var c := choice_press(main_sel, 5, press, confirm, cancel)
			moved = moved or int(c[0]) != main_sel
			main_sel = int(c[0])
			if int(c[1]) != -1:
				if main_sel == 0:
					list = use_item_list(player.inventory.a, int(KFGame.cursors[0]))
					if int(list["count"]) > 0:      # 0x8001ab3c
						model_pick(int(list["ids"][int(list["sel"])]))
					state = "use_item"
				elif main_sel == 1:
					spells = use_magic_list(_spell_table(), int(KFGame.cursors[1]))
					state = "use_magic"
				elif main_sel == 2:
					equip_sel = 0                       # ui_menu_label's 0
					state = "equip"
				elif main_sel == 3:
					records_sel = 0
					state = "records"
				elif main_sel == 4:
					storage_sel = 0
					state = "storage"
				elif main_sel == 5:
					system_sel = 0
					state = "system"
			elif bool(c[2]):                    # pause_menu's -1, nothing chosen, after its loop's pad_wait_release (0x8001a820)
				_ends(["f", "w"], _answer.bind(-1))
		"use_item":
			# menu_use_item's loop: ui_menu_chrome on the list with its things
			# (the pick, the sounds, the model's turning), the cursor into
			# gp+0x18 after it; the confirm's ui_sound(0xd), then the map, a
			# paper, Ichrius' key's choice or ui_prompt; the way out lets the
			# model go (sub_80027c8c)
			var c := chrome_pad(list, press, 0, confirm, cancel, list["ids"])
			KFGame.cursors[0] = int(list.get("sel", 0)) & 0xFF   # gp+0x18 (0x8001ac2c)
			if int(c[1]) == -1:
				KFMenuModel.close(KFMenuModel.m)                  # 0x8001adb0
				state = "main"
			elif int(c[0]) == 1:
				hear(0xD)                                         # 0x8001ac3c
				var id := int(list["ids"][int(list["sel"])])
				list["word"] = press                              # $s1, which a view leaves as it is
				if id == MAP_THING:
					_open_map()
				elif id >= 0x5F and id <= 0x64:
					_open_paper(id)
				elif id == KEY_THING and _key_chooses():
					_open_key()
				else:
					prompt_sel = 0
					state = "prompt"
			elif _guide_asked(press):
				_open_guide()
		"prompt":
			# ui_prompt(list, 0, 1, thing): "use" or "cancel", its sounds
			var was := prompt_sel
			var r := prompt_press(prompt_sel, press, confirm, cancel)
			prompt_sel = int(r[0])
			if prompt_sel != was:
				moved = true
			if r[1] != null:
				if int(r[1]) == 0:                  # ui_prompt's wait (0x80024e44) and sub_80027c8c (0x8001adb0)
					var id := int(list["ids"][int(list["sel"])])
					_ends(["f", "w", 4, 4, _eaten.bind(id)], _use.bind(id))
				else:
					state = "use_item"
		"use_magic", "use_magic_prompt":
			# menu_use_magic's loop (equip_screen_press, as MAGIC's): the chrome
			# -- an empty list goes at any button -- the cursor back into
			# gp+0x19 after it (0x8001c62c), the confirm's ui_sound(0xd),
			# ui_prompt(s, 0, 2, 0xff) and the guide; "USE" hands the spell back
			# with 0x1000 to pause_menu, which closes the menu and casts it
			var asked := int(spells["mode"]) == 1
			var lit := int(spells["prompt"])
			var end := equip_screen_press(spells, press, "use_magic", confirm, cancel)
			prompt_sel = int(spells["prompt"])
			if asked and prompt_sel != lit:         # not as the question comes up with "use" lit again
				moved = true
			if not asked:
				KFGame.cursors[1] = int(spells["sel"]) & 0xFF
			if end == -1:
				KFMenuModel.close(KFMenuModel.m)    # sub_80027c8c (0x8001c674)
				state = "main"
			elif end >= 0:                      # ui_prompt's wait, and sub_80027c8c (0x8001c674)
				_ends(["f", "w", 4, 4], _cast.bind(int(spells["ids"][end])))
			else:
				state = "use_magic_prompt" if int(spells["mode"]) == 1 else "use_magic"
				if (spells["guide"] as Array).size() > 0:
					_open_guide()
		"records":
			# menu_records: sub_800221e8 over page 1's two lines (choice_press)
			var c := choice_press(records_sel, 1, press, confirm, cancel)
			moved = moved or int(c[0]) != records_sel
			records_sel = int(c[0])
			if int(c[1]) != -1:
				if records_sel == 0:
					state = "ratings"
				else:
					talk_st = records_open(KFSeq.state_run())
					state = "talk_records"
			elif bool(c[2]):
				state = "main"
		"storage":
			# item_menu: sub_800221e8 over page 2's two lines (choice_press)
			var c := choice_press(storage_sel, 1, press, confirm, cancel)
			moved = moved or int(c[0]) != storage_sel
			storage_sel = int(c[0])
			if int(c[1]) != -1:
				var inv: KFItems = player.inventory
				stash = storage_list(storage_sel, inv.b if storage_sel == 1 else inv.a,
					_equip_state(), int(KFGame.cursors[2 + storage_sel]))
				if int(stash["count"]) > 0:
					model_pick(int(stash["ids"][int(stash["sel"])]))
				state = "storage_list"
			elif bool(c[2]):
				KFMenuModel.close(KFMenuModel.m)    # item_menu's sub_80027c8c (0x8001debc)
				state = "main"
		"storage_list":
			var inv: KFItems = player.inventory
			var was := int(stash["prompt"])
			var asking := int(stash["mode"]) == 1
			var end := storage_press(stash, press, inv.a, inv.b, confirm, cancel)
			if asking and int(stash["prompt"]) != was:
				moved = true
			KFGame.cursors[2 + storage_sel] = int(stash["sel"]) & 0xFF   # gp+0x1a, gp+0x1b (0x8001e084, 0x8001e354)
			if end == -1:
				state = "storage"
			elif end != -0x63:
				KFInfo.note("menu: %d of %d %s" % [int(stash["qty"]), end,
					"stored" if storage_sel == 0 else "taken out"])
				state = "storage"
			elif not asking and int(stash["mode"]) == 0 and _guide_asked(press):
				_open_guide()
		"system":
			# menu_system: sub_800221e8 over page 3's five lines (choice_press)
			var c := choice_press(system_sel, 4, press, confirm, cancel)
			moved = moved or int(c[0]) != system_sel
			system_sel = int(c[0])
			if int(c[1]) != -1:
				if system_sel == 3:
					config = {"action": KFPad.action_type, "move": KFPad.move_type, "row": 0}
					state = "button_config"
				elif system_sel == 2:
					display = {"values": KFGame.display.duplicate(), "row": 0}
					state = "display"
				elif system_sel == 4:
					quit_sel = 1
					state = "quit"
				elif system_sel == 0:
					state = "load_probe"
					_set_music_pause(true, int(KFGame.music_kept))
				elif system_sel == 1:
					# menu_sound's start: the music's byte one on unless 0, the
					# brightness's 0xc0 on
					var b: Array = KFGame.sound
					sound = {"values": [int(b[0]), 0 if int(b[1]) == 0 else int(b[1]) + 1,
						(int(b[2]) + 0xC0) & 0xFF], "row": 0,
						"music_on": int(KFGame.music_kept) != 0}   # gp+0x170 (0x8001ee64)
					state = "sound"
			elif bool(c[2]):
				state = "main"
		"display":
			var was := int(display["row"])
			if display_press(display, press, confirm, cancel):
				# menu_display's end: the five stored, and panel_colours
				KFGame.display = (display["values"] as Array).duplicate()
				var semi := int(KFGame.display[4])
				look.merge(panel_look(semi, int(look["bright"])), true)
				look["semi"] = semi
				KFInfo.note("menu: display %s" % str(KFGame.display))
				state = "system"
			elif int(display["row"]) != was:
				moved = true
		"sound":
			var was := int(sound["row"])
			var gone := sound_press(sound, press, cancel)
			if sound.has("sfx"):
				# 0x8001ee88: the effects' slider is the effects' volume as it moves
				KFGame.sound[0] = int(sound["sfx"])
			if gone:
				# menu_sound's end: the three stored, and with the panel clear
				# the text from the brightness
				var v: Array = sound["values"]
				KFGame.sound = [int(v[0]), 0 if int(v[1]) == 0 else int(v[1]) - 1,
					(int(v[2]) + 0x40) & 0xFF]
				look["bright"] = int(KFGame.sound[2])
				if int(look["semi"]) == 1:
					look["text"] = int(panel_look(1, int(look["bright"]))["text"])
				KFInfo.note("menu: sound %s" % str(KFGame.sound))
				state = "system"
			elif int(sound["row"]) != was:
				moved = true
		"quit":
			var q := quit_press(quit_sel, press, confirm, cancel)
			if int(q[0]) != quit_sel or q[1] != null:      # and by the confirm and the cancel, as no other question (0x8001f9ac, 0x8001f9e4)
				moved = true
			quit_sel = int(q[0])
			if q[1] != null:
				if int(q[1]) == 0:
					# menu_system's -2 (0x8001e620): "please wait" under the
					# "quit" title, 0x5a times two frames, while the music fades
					wait_left = 0x5A
					wait_volume = int(KFGame.sound[1])     # 0x801b25dc, OPTION 1's music byte
					state = "please_wait"
				else:
					state = "system"
		"load":
			# LOAD's loop: ui_menu_chrome kind 0 on the list -- an empty one goes
			# at any button -- a row chosen ui_sound(0xc) (0x8001e8e8) -- then
			# ui_prompt(s, 6, 8): "yes" loads the save
			var c := chrome_pad(saves, press, 0, confirm, cancel)
			if int(c[1]) == -1:
				if title:
					_title_answer(-1, {})          # sub_8001fc5c's -1: a new game after all
				else:
					state = "system"
					_set_music_pause(false)
			elif int(c[0]) == 1:
				hear(0xC)
				prompt_sel = 0
				state = "load_prompt"
		"load_prompt":
			var q := prompt_press(prompt_sel, press, confirm, cancel)
			if int(q[0]) != prompt_sel:
				moved = true
			prompt_sel = int(q[0])
			if q[1] != null:
				if int(q[1]) == 0:
					load_slot = int(saves["ids"][int(saves["sel"])])
					state = "loading"
				else:
					state = "load"
		"load_probe":
			# menu_load: the card looked at under its box, then its list
			saves = load_list(KFCard.saves())
			state = "load"
		"loading":
			if title:
				_title_load(load_slot)
			else:
				_load(load_slot)
		"load_box":
			# sub_80020e6c's answer up until a button (0x80027a70), and back to
			# the system page -- on the title, the slot answered all the same
			if press != 0:
				if title:
					_title_answer(load_slot, {})
				else:
					state = "system"
					_set_music_pause(false)
		"talk_records":
			if records_press(talk_st, KFSeq.state_run(), press, cancel):
				state = "records"
		"smith":
			var asking := bool(smith["asking"])
			var was := int(smith["prompt"])
			var r = smith_press(smith, press, confirm, cancel)
			if asking and int(smith["prompt"]) != was:
				moved = true
			if r != null:
				if int(r) >= 0:
					smith_take(player.inventory.a, player.inventory.b)
				smith_answer = int(r)
				KFInfo.note("menu: the smith answers %d" % smith_answer)
				_ends(["f", "w"], func():             # back into the conversation, which holds the world still
					state = ""
					visible = false)
		"sage":
			var r = sage_press(sage, press, confirm, cancel)
			if r != null:
				sage_answer = sage_page(int(r), KFGame.guide_require) if int(r) >= 0 else -1
				KFInfo.note("menu: the sage answers %d" % sage_answer)
				_ends(["f", "w", 4, 4], _close)       # sage_choose's pad_wait_release and sub_80027c8c
		"title_probe":
			_title_probe()
		"title_box":
			# sub_8001fe9c's or sub_8001ff94's box until a button (0x8001fbd0),
			# and read_overlay_arg2's -1
			if press != 0:
				_title_answer(-1, {})
		"save_probe":
			# menu_save: the card looked at under its box -- sub_80028034, and
			# card_state up to ten times while it answers otherwise than 0
			# (0x80020130..0x80020148), which the port's card file answers
			# alike each time -- then its list and ui_sound(0xc) (0x80020258)
			saves = save_list(KFCard.saves(), KFCard.room())
			hear(0xC)
			state = "save"
		"save":
			# menu_save's loop: ui_menu_chrome kind 0 on the list -- a row chosen
			# ui_sound(0xc) (0x80020308) -- then ui_prompt(s, 7, 9, 0xff): "yes"
			# saves into the row's slot; the cancel ends it
			var c := chrome_pad(saves, press, 0, confirm, cancel)
			if int(c[1]) == -1:
				_ends(["f", "w"], _close)
			elif int(c[0]) == 1:
				hear(0xC)
				prompt_sel = 0
				state = "save_prompt"
		"save_prompt":
			var q := prompt_press(prompt_sel, press, confirm, cancel)
			if int(q[0]) != prompt_sel:
				moved = true
			prompt_sel = int(q[0])
			if q[1] != null:
				if int(q[1]) == 0:
					_save_check(int(saves["ids"][int(saves["sel"])]))
				else:
					state = "save"
		"format":
			# card_format_question's question: its "yes" formats the card and goes on
			# to the write (0x80020488), its "no" puts up sub_80020b7c's box
			var f := format_press(format_sel, press, confirm, cancel)
			if int(f[0]) != format_sel:
				moved = true
			format_sel = int(f[0])
			if f[1] != null:
				if int(f[1]) == 0:
					KFInfo.note("menu: the card formatted: %d" % KFCard.format())
					state = "saving"
				else:
					save_box = "unformatted"
					state = "save_box"
		"saving":
			_save(save_slot)
		"save_box":
			# save_to_slot's answer up until a button (0x80027a70), and it let go
			if press != 0:
				_ends(["w"], _close)
		"shop":
			# menu_shop (0x80021114): sub_800221e8 over page 6's two lines
			# (choice_press); the cancel ends it, and the conversation with it
			var c := choice_press(shop_sel, 1, press, confirm, cancel)
			moved = moved or int(c[0]) != shop_sel
			shop_sel = int(c[0])
			if int(c[1]) != -1:
				var inv: KFItems = player.inventory
				var stock: PackedByteArray = _shop_stock(shop)
				stall = shop_buy_list(shop, stock, inv.a, int(player.gold)) if shop_sel == 0 \
					else shop_sell_list(shop, inv.a, _equip_state(), int(player.gold), KFGame.sell_cursor)
				if int(stall["count"]) > 0:
					model_pick(int(stall["ids"][int(stall["sel"])]))
				state = "shop_list"
			elif bool(c[2]):
				_ends(["f", "w", 4, 4], _close)       # menu_shop's pad_wait_release and sub_80027c8c
		"shop_list":
			var inv: KFItems = player.inventory
			var was := int(stall["prompt"])
			var asking := int(stall["mode"]) == 1
			var end := shop_press(stall, press, inv.a, KFGame.shop0, confirm, cancel)
			if asking and int(stall["prompt"]) != was:
				moved = true
			if not bool(stall["buy"]):
				KFGame.sell_cursor = int(stall["sel"])                # gp+0x89
			if end != -0x63:
				if end >= 0:
					player.gold = int(stall["gold"])
					KFInfo.note("shop %d: %s %d of %d, gold %d" % [shop,
						"bought" if bool(stall["buy"]) else "sold", int(stall["qty"]), end,
						int(player.gold)])
				state = "shop"
			elif not asking and int(stall["mode"]) == 0 and _guide_asked(press):
				_open_guide()
		"inn":
			var was := int(inn["sel"])
			var a := inn_press(inn, press, confirm, cancel)
			if int(inn["sel"]) != was:
				moved = true
			if a == 0:
				# script_interpreter's service arm 0x40: the night,
				# cutscene_phase 1 and cutscene_number n & 3 -- the scene
				# machine takes it from there (KFScenes, loot.gd scene_main)
				player.gold = int(inn["gold"])
				KFInfo.note("inn %d: a night, gold %d" % [int(inn["n"]), int(player.gold)])
				_ends(["f", "w"], func():
					KFScenes.phase = 1
					KFScenes.number = int(inn["n"]) & 3
					_close())
			elif a == -1:
				_ends(["f", "w"], _close)
		"guide":
			# sub_80024f88's loop: the page up until the cancel, heard 0xe
			if guide_press(press, cancel):
				KFPad.wait_release()
				state = str(guide["back"])
		"map":
			# sub_8001babc's loop: two frames at least, then any button
			# (view_press); ui_sound(0xe) as menu_use_item goes back to the list
			if view_press(int(map_st["frames"]), press):
				hear(0xE)
				model_pick(MAP_THING)               # 0x8001ad58
				_back_to_things()
		"paper":
			# sub_8001b5c4's loop, as the map's
			if view_press(int(paper_st["frames"]), press):
				hear(0xE)
				model_pick(int(paper_st["thing"]))  # 0x8001ad58
				_back_to_things()
		"key":
			# sub_8001c030's loop: a word every two frames; the place chosen
			# is used as thing 0x96 + its number (warp_to, godot/useitem.gd)
			if press != 0 and int(key_st["frames"]) >= 2:
				var a := key_press(key_st, press, confirm, cancel)
				key_st["frames"] = 0
				if a >= 0:                      # sub_8001c030's wait, no frame before it (0x8001c45c), and sub_80027c8c
					_ends(["w", 4, 4], _use.bind(0x96 + a))
				elif a == -1:
					model_pick(KEY_THING)           # 0x8001ad58
					_back_to_things()
		"please_wait":
			# a step of the music's fade each time round (0x8001e68c): one less
			# while above 0, to the sequence's both sides (sub_800677e8)
			if wait_volume > 0:
				wait_volume -= 1
			hear(["music", wait_volume, wait_volume])
			wait_left -= 1
			if wait_left <= 0:
				_answer(-2)                     # menu_system's and pause_menu's -2
		"button_config":
			if button_config_press(config, press, cancel):
				KFPad.apply(int(config["move"]), int(config["action"]))
				KFInfo.note("menu: control type %d, movement type %d" % [int(config["action"]),
					int(config["move"])])
				state = "system"
		"ratings":
			# menu_ratings: the page until any button is pressed, ui_sound(0xe)
			if press != 0:
				hear(0xE)
				state = "records"
		"equip":
			# menu_equipment's loop (0x8001c8b8): ui_menu_chrome over the ten
			# lines, kind 0 and no things; the confirm's ui_sound(0xd) and the
			# line's screen -- MAGIC's (1), BUTTON's (9), ui_equip_page for the
			# rest -- and back to the lines after it; the cancel to the main page
			var s := equipment_list(_equip_state(), equip_sel)
			var c := chrome_pad(s, press, 0, confirm, cancel)
			equip_sel = int(s["sel"])
			if int(c[1]) == -1:
				state = "main"
			elif int(c[0]) == 1:
				hear(0xD)
				if EQUIP_RANGES.has(equip_sel):
					chooser = equip_list(player.inventory.a, equip_sel, _equip_state())
					if int(chooser["count"]) >= 2:    # ui_equip_page 0x8001ce54: past "take off" alone
						model_pick(int(chooser["ids"][int(chooser["sel"])]))
					state = "equip_list"
				elif equip_sel == 1:
					chooser = magic_list(_spell_table(), _equip_state())
					state = "magic_list"
				elif equip_sel == 9:
					chooser = button_list(player.inventory.a, _spell_table(), _equip_state())
					if int(chooser["count"]) >= 2:    # sub_8001d3a0 0x8001d5a8
						model_pick(int(chooser["items"][int(chooser["sel"])]))
					state = "button_list"
		"equip_list", "magic_list", "button_list", "equip_prompt", "magic_prompt", "button_prompt":
			# ui_equip_page's, sub_8001d0c4's and sub_8001d3a0's loops, a word a
			# frame (equip_screen_press): the list's chrome, the confirm's
			# ui_sound(0xd) and the prompt; the guide when TRIANGLE asked for it;
			# the way out lets the model go (sub_80027c8c: 0x8001cfa0,
			# 0x8001d354, 0x8001d718) and a row used goes into its slot
			var screen := str(chooser["screen"])
			var asked := int(chooser["mode"]) == 1
			var lit := int(chooser["prompt"])
			var end := equip_screen_press(chooser, press, screen, confirm, cancel)
			prompt_sel = int(chooser["prompt"])
			if asked and prompt_sel != lit:
				moved = true
			if end != -0x63:
				KFMenuModel.close(KFMenuModel.m)
				if end >= 0:
					_equip_end(screen, end)
				state = "equip"
			else:
				state = screen + ("_prompt" if int(chooser["mode"]) == 1 else "_list")
				if (chooser["guide"] as Array).size() > 0:
					_open_guide()


# The equipment's three lists' ends with the row used: ui_equip_page's
# switch (0x8001cfd4) -- equip_weapon for the weapon's line, equip_armour
# for the rest -- sub_8001d0c4's set_spell_a (0x8001d370), sub_8001d3a0's
# set_spell_b and set_button_item (0x8001d734); "TAKE OFF" puts 0xff.
# @orig game:0x8001d36c sub_8001d0c4+0x2a8  status:verified -- set_spell_a with the row's spell, through equip_screens_check (player.gd set_spell_a)
func _equip_end(screen: String, k: int) -> void:
	if screen == "equip":
		_equip(int(chooser["line"]), int(chooser["ids"][k]))
	elif screen == "magic":
		player.set_spell_a(int(chooser["ids"][k]))
	else:
		_set_button(int(chooser["spells"][k]), int(chooser["items"][k]))


# pause_menu's end with a spell chosen (0x8001a974..0x8001a9a4): the menu gone,
# cast_spell, and -1.
# @port helper -- menu_use_magic's answer, to player.gd's cast
func _cast(spell: int) -> void:
	KFMenuModel.close(KFMenuModel.m)
	KFInfo.note("menu: use magic %d" % spell)
	player.cast_from_menu(spell)
	_answer(-1)


# menu_use_item for the fairy's map (0x8001ac6c..0x8001aca4), after the
# confirm's ui_sound(0xd): the model let go, and the view -- its picture up, map_mark_seen (the walked
# cells left as they are), then its frames until a button. The player's
# place and the view's yaw as they stand, the boxes' byte OPTION 2's last.
# @orig game:0x8001babc sub_8001babc  status:verified -- whole: the page (ITEM.T 0x2d1 + the level, map/<level>.png), map_mark_seen, the frames (map_view, verified) and the button that ends them (view_press, verified: tools/mapview.py view_runs), the model's state word left 0 (KFMenuModel.release); the read off the disc is Godot's; the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, the map and its button
func _open_map() -> void:
	KFMenuModel.release(KFMenuModel.m)    # menu_read_wait and sub_80027b5c first (0x8001ac6c)
	KFMap.mark_seen()
	map_st = {"level": KFMap.level, "x": int(player.gx), "z": int(player.gz),
		"yaw": int(player.seen[1]), "semi": int(KFGame.display[4]), "frames": 0}
	state = "map"


# menu_use_item for a paper (0x8001ac9c), after the confirm's ui_sound(0xd):
# the model let go, and the paper's view until a button.
# @orig game:0x8001b5c4 sub_8001b5c4  status:verified -- whole: the page (paper_entry, item/<entry>.png), the frames (paper_view, verified) and the button that ends them (view_press, verified: tools/mapview.py view_runs), the model's state word left 0 (KFMenuModel.release); the read off the disc is Godot's; the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, the papers and their button
func _open_paper(thing: int) -> void:
	KFMenuModel.release(KFMenuModel.m)    # menu_read_wait and sub_80027b5c first (0x8001ac6c)
	paper_st = {"thing": thing, "level": KFMap.level, "x": int(player.gx), "z": int(player.gz),
		"yaw": int(player.seen[1]), "semi": int(KFGame.display[4]),
		"bright": int(KFGame.sound[2]), "frames": 0}
	state = "paper"


# menu_use_item for Ichrius' key (0x8001acb4): its choice, unless the level
# in hand is 25 or 27, or it is 7 and the player stands in its cells 0x3e
# to 0x46 across and short of 0xc along -- by the pedestal, where the key is
# used as any thing is.
# @orig game:0x8001acb4 menu_use_item+0x230  status:verified -- the test before sub_8001c030, the cells rounded towards 0: tools/worldframe.py --only menu, 1635 of 1635 frames about the cells of level 2's lake and level 7's pedestal and 6339 of 6339 over the 28 levels
func _key_chooses() -> bool:
	var lv := KFMap.level
	if lv == 0x19 or lv == 0x1B:
		return false
	if lv != 7:
		return true
	var cx: int = (player.gx + 0x7FF if player.gx < 0 else player.gx) >> 11
	var cz: int = (player.gz + 0x7FF if player.gz < 0 else player.gz) >> 11
	return not (cx >= 0x3E and cx < 0x47 and cz < 0xC)


# menu_use_item for Ichrius' key's choice, after the confirm's
# ui_sound(0xd): the model let go, then the choice on the kingdom's map.
# @orig game:0x8001c030 sub_8001c030  status:verified -- whole: the first place (the level in hand under 12 but 8, else 0), the page (ITEM.T 0x2f1, item/753.png), the frames (key_view) and the words (key_press, tools/mapview.py key_runs), the model's state word left 0 (KFMenuModel.release); as 0x8001acb4; the read off the disc is Godot's
func _open_key() -> void:
	KFMenuModel.release(KFMenuModel.m)    # menu_read_wait and sub_80027b5c first (0x8001ac6c)
	key_st = {"sel": key_first(KFMap.level), "semi": int(KFGame.display[4]),
		"bright": int(KFGame.sound[2]), "frames": 0}
	state = "key"


# menu_use_item's end (0x8001adc0): a thing of 0x68..0x78 goes to
# item_consume (player.gd), which eats what it eats -- but on level 2 (the
# level loaded, 0x8018fadd), in the cells 10..13 across and 38..42 along, the
# earth herb, the dragon crystal, the blood stone and the moon stone are kept,
# for the level's own entry 2 to have; then the menu closes and use_item runs
# (godot/useitem.gd, through loot.gd).
# @orig game:0x8001adc0 menu_use_item+0x33c  status:verified -- as 0x8001acb4
func _use(id: int) -> void:
	var eaten := ate or _eats(id)
	ate = false
	KFInfo.note("use: item %d%s" % [id, " eaten" if eaten else ""])
	_answer(id)                         # pause_menu's answer: the thing, to use_item


# @port helper -- the thing to item_consume where menu_use_item gives it one, and whether it ate it
func _eats(id: int) -> bool:
	return id >= 0x68 and id <= 0x78 and not _kept(id) and player.item_consume(id)


# item_consume's ui_sound(9) plays one ear, waits two blanks and plays the other
# (0x80027970, 0x80027978), and only then does the menu answer.
# @port engine -- _eats inside the waits of the list's end, with the two it takes
func _eaten(id: int) -> Array:
	ate = _eats(id)
	return [0, 0] if ate else []


# @port helper -- menu_use_item's level-2 test: the player's cell, rounded towards 0 as the sra after addiu 0x7ff does
func _kept(id: int) -> bool:
	if player._level() != 2 or not (id == 0x68 or id == 0x6B or id == 0x6C or id == 0x6D):
		return false
	var cx: int = (player.gx + 0x7FF if player.gx < 0 else player.gx) >> 11
	var cz: int = (player.gz + 0x7FF if player.gz < 0 else player.gz) >> 11
	return cx >= 0xA and cx < 0xE and cz >= 0x26 and cz < 0x2B


# The BUTTON page's end (0x8001d734): set_spell_b with the row's spell, then
# set_button_item with its thing -- either clears the other when it puts
# one, so a spell's row leaves no thing and a thing's no spell.
# @orig game:0x8002bb5c set_button_item  status:verified -- the slot, and the spell cleared with one; set_spell_b is player.gd's now; the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, what the buttons hold after them
func _set_button(spell: int, item: int) -> void:
	player.set_spell_b(spell)
	player.item_b = item
	if item != 0xFF:
		player.spell_b = 0xFF


# @port helper -- spell_table's 96 records as the lists read them: +0 the unlocked flag off the character
func _spell_table() -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(96 * 24)
	var fx := get_node_or_null("../../Effects")
	var recs: Dictionary = fx.get("records") if fx and fx.get("records") != null else {}
	var unlocked: Array = player.character.get("spells", [])
	for k in 96:
		var r: PackedByteArray = recs.get(k, PackedByteArray())
		for i in mini(r.size(), 24):
			t[24 * k + i] = r[i]
		t[24 * k] = int(unlocked[k]) if k < unlocked.size() else 0
	return t


# @port helper -- the slots equip_names reads, out of the player
func _equip_state() -> Dictionary:
	return {"weapon": player.weapon_id, "spell_a": player.spell_a,
		"spell_b": player.spell_b, "item_b": player.item_b, "worn": player.worn}


# ui_equip_page's end (0x8001cfa0): the line's slot gets the choice --
# equip_weapon for the weapon, equip_armour for the rest; "TAKE OFF" is 0xff.
# @orig game:0x8001cfa0 ui_equip_page+0x3e8  status:verified -- the game's own run whole, screen inside screen, in the world's frame: tools/worldframe.py --only menu, 2895 of 2895 menus alike over all 28 levels, 70 737 words, what is worn after them
func _equip(line: int, id: int) -> void:
	if line == 0:
		player.equip_weapon(id)
	elif ARMOUR_SLOT.has(line):
		player.equip_armour(id, int(ARMOUR_SLOT[line]))


# @port helper -- what ui_status_page reads, out of the player
func _status() -> Dictionary:
	var ch: Dictionary = player.character
	return {"exp": int(ch.get("exp", 0)), "level": int(ch.get("level", 1)),
		"hp": player.hp, "hp_max": player.hp_max, "mp": player.mp,
		"mp_max": int(ch.get("mp_max", player.mp)), "stat": player.stat,
		"wis": int(ch.get("wis", 0)), "working": player.working,
		"paralyze": int(player.caps.get("paralysis", 0)), "curse": int(player.curse[0]),
		"slow": int(player.caps.get("slow", 0)), "poison": player.poison, "dark": int(player.dark[0]),
		"gold": player.gold}


# @port engine -- a quad drawn from an ITEM.T page the guide loaded (guide/<entry>.png), coloured as the GPU colours a texel
func _draw_page(p: Dictionary, left: float, k: float) -> void:
	var entry = p["image"]
	if not guide_tex.has(entry):
		var path := ("res://%s.png" % entry) if entry is String else ("res://guide/%d.png" % int(entry))
		guide_tex[entry] = load(path) if ResourceLoader.exists(path) else null
	var t: Texture2D = guide_tex[entry]
	if t == null:
		return
	var c := int(p["rgb"])
	var col := Color(float(c & 0xFF) / 128.0, float((c >> 8) & 0xFF) / 128.0,
		float((c >> 16) & 0xFF) / 128.0, 1.0)
	var pts: Array = p["pts"]
	var x0 := float(int(pts[0][0]))
	var y0 := float(int(pts[0][1]))
	var w := float(int(pts[1][0]) - int(pts[0][0]))
	var h := float(int(pts[2][1]) - int(pts[0][1]))
	var uvs: Array = p["uvs"]
	var src := Rect2(int(uvs[0][0]), int(uvs[0][1]), int(uvs[1][0]) - int(uvs[0][0]),
		int(uvs[2][1]) - int(uvs[0][1]))
	draw_texture_rect_region(t, Rect2(left + x0 * k, y0 * k, w * k, h * k), src, col)


# The model sub_80025be8 drew this frame, into the screen's table under
# everything the list files (its depths are 0x64 and over).
# @port engine -- sub_8004290c's packets filed with the screen's
func _model_draw() -> void:
	if model_drawn:
		KFMenuModel.draw(ot, KFMenuModel.m, KFMenuModel.shown)


# A face of the turning model as the GPU draws it: a triangle, or a quad as
# the triangles 0 1 2 and 1 2 3, each corner its own colour over the
# texel (0x80 the texel as it is); the texels with STP blended on a
# semi-transparent face, half and half, the rest solid.
# @port engine -- the GPU's textured gouraud triangles, on Godot's canvas
func _draw_poly(p: Dictionary, left: float, k: float) -> void:
	var key := "%d_%04x" % [int(p["tpage"]) & 0x7FF, int(p["clut"])]
	if not tex.has(key):
		return
	var pair: Array = tex[key]
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	for i in (p["pts"] as Array).size():
		pts.append(Vector2(left + int(p["pts"][i][0]) * k, int(p["pts"][i][1]) * k))
		uvs.append(Vector2(float(p["uvs"][i][0]) + 0.5, float(p["uvs"][i][1]) + 0.5) / 256.0)
		var c := int(p["cols"][i])
		cols.append(Color(float(c & 0xFF) / 128.0, float((c >> 8) & 0xFF) / 128.0,
			float((c >> 16) & 0xFF) / 128.0, 1.0))
	var tris := PackedInt32Array([0, 1, 2, 1, 2, 3] if pts.size() == 4 else [0, 1, 2])
	for j in 2:
		var t: Texture2D = pair[j]
		if t == null:
			continue
		var cs := cols
		if j == 1 and bool(p["semi"]):
			cs = PackedColorArray()
			for c in cols:
				cs.append(Color(c.r, c.g, c.b, 0.5))
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), tris, pts, cs, uvs,
			PackedInt32Array(), PackedFloat32Array(), t.get_rid())


# @port engine -- the screen up now, as primitives
func _build() -> void:
	ot = {}
	match _up():
		"main":
			if readout:                     # 0x8001a904: R1 and L1 held at the last word
				cell_readout(ot, look, KFMap.level, int(player.gx), int(player.gz))
			status_page(ot, look, _status())
			menu_page(ot, look, 0, 6, main_sel)
		"pause":
			pause_frame(ot, look)
		"use_item":
			_model_draw()
			panel(ot, look, list, 1)
		"prompt":
			_model_draw()
			prompt_frame(ot, look, list, 0, 1, prompt_sel)              # 0x8001ab98
		"use_magic":
			panel(ot, look, spells, 2)
		"use_magic_prompt":
			prompt_frame(ot, look, spells, 0, 2, prompt_sel)            # 0x8001c580
		"records":
			menu_page(ot, look, 1, 2, records_sel)
		"storage":
			menu_page(ot, look, 2, 2, storage_sel)
		"system":
			menu_page(ot, look, 3, 5, system_sel)
		"button_config":
			options_page(ot, look, int(config["action"]), int(config["move"]), int(config["row"]))
		"display":
			display_page(ot, look, display["values"], int(display["row"]))
		"sound":
			sound_page(ot, look, sound["values"], int(sound["row"]))
		"quit":
			quit_page(ot, look, quit_sel)
		"please_wait":
			message_box(ot, look, 7, [PLEASE_WAIT], 0x46, 0x57, 0xB2, 0x42, 0)
		"guide":
			_model_draw()
			guide_frame(ot, look, guide["list"], int(guide["entry"]))
		"map":
			map_view(ot, look, map_st)
		"paper":
			paper_view(ot, look, paper_st)
		"key":
			key_view(ot, look, key_st)
		"shop":
			menu_page(ot, look, 6, 2, shop_sel)
		"inn":
			inn_page(ot, look, int(inn["n"]), int(inn["sel"]), int(inn["gold"]))
		"shop_list":
			_model_draw()
			if int(stall["mode"]) == 1:
				# shop_buy's ui_prompt(s, 3, mode), shop_sell's (s, 4, 0xb)
				prompt_frame(ot, look, stall, 3 if bool(stall["buy"]) else 4, shop_mode(stall),
					int(stall["prompt"]))
			else:
				panel(ot, look, stall, shop_mode(stall))
		"load":
			panel(ot, look, saves, 8)
		"load_prompt":
			prompt_frame(ot, look, saves, 6, 8, prompt_sel)             # 0x8001e87c, 0x8001fd28
		"load_probe":
			message_box(ot, look, 6, card_box("probe"), 0x46, 0x57, 0xB2, 0x42, 0)   # menu_load, 0x8001e7a4
		"loading":
			# menu_load's under its title 6 (0x8001e95c), sub_8001fc5c's with none (9, 0x8001fe0c)
			message_box(ot, look, 9 if title else 6, card_box("loading"), 0x46, 0x57, 0xB2, 0x42, 0)
		"load_box":
			message_box(ot, look, 9 if title else 6, card_box("load_failed", load_answer), 0x46, 0x57,
				0xB2, 0x42, 1)                                           # 0x8001e9a0, 0x8001fe50
		"talk_records":
			records_frame(ot, look, talk_st)
		"smith":
			if bool(smith["asking"]):
				prompt_frame(ot, look, smith, 9, 0xC, int(smith["prompt"]))   # 0x80021ef4
			else:
				panel(ot, look, smith, 0xC)                              # 0x80021e7c
		"sage":
			_model_draw()
			panel(ot, look, sage, 0xC)                                   # ui_panel(s, 0xc), 0x80021b74
		"title_probe", "title_box":
			var b := title_box_args("probe" if state == "title_probe" else title_box)
			message_box(ot, look, int(b[0]), b[1], int(b[2]), int(b[3]), int(b[4]), int(b[5]), int(b[6]))
		"save_probe":
			save_message(ot, card_box("probe"), 0x46, 0x57, 0xB2, 0x42, 0)        # menu_save, 0x80020120
		"save":
			panel(ot, look, saves, 9)                                    # ui_panel(s, 9), 0x8002031c
		"save_prompt":
			prompt_frame(ot, look, saves, 7, 9, prompt_sel)             # 0x800202ac
		"saving":
			save_message(ot, card_box("saving"), 0x46, 0x57, 0xB2, 0x42, 0)       # save_to_slot, 0x800204b8
		"format":
			format_page(ot, look, format_sel)
		"save_box":
			if save_box == "full":
				save_message(ot, card_box("full"), 0x3C, 0x57, 0xC6, 0x42, 1)    # 0x80020524 after sub_80020c74
			else:
				save_message(ot, card_box(save_box), 0x46, 0x57, 0xB2, 0x42, 1)
		"storage_list":
			_model_draw()
			if int(stash["mode"]) == 1:
				# menu_store's ui_prompt(s, 1, 7, thing), menu_take_out's (s, 0xa, 7, thing)
				prompt_frame(ot, look, stash, 0xA if storage_sel == 1 else 1, 7, int(stash["prompt"]))
			else:
				panel(ot, look, stash, 7)
		"ratings":
			ratings_page(ot, look, player.offense, player.defence + [player.resist])
		"equip":
			panel(ot, look, equipment_list(_equip_state(), equip_sel), 3)
		"equip_list":
			_model_draw()
			panel(ot, look, chooser, 5)
		"equip_prompt":
			_model_draw()
			prompt_frame(ot, look, chooser, 5, 5, prompt_sel)           # 0x8001cea8
		"magic_list":
			panel(ot, look, chooser, 4)
		"magic_prompt":
			prompt_frame(ot, look, chooser, 5, 4, prompt_sel)           # 0x8001d25c
		"button_list":
			_model_draw()
			panel(ot, look, chooser, 0x10)
		"button_prompt":
			_model_draw()
			prompt_frame(ot, look, chooser, 5, 0x10, prompt_sel)        # 0x8001d5f8


# The primitives, in the order the GPU draws them: sprites and quads out of the
# pages, coloured as the GPU colours a texel (x / 0x80), a semi-transparent
# quad's STP texels half and half with what is under them.
# ui_draw_map: each of the level's rectangles seen (KFMap), from the last
# slot, a quad of the level's picture -- loaded at VRAM (960, 256), page 0x1f
# (GetTPage(0, 0, 960, 256)), CLUT 0x7806 -- at (x + 0x50, 0xc4 - z - h), UV
# (x, 0xa0 - z - h), its own size, grey 0x7f, depth 0x1e; the picture is
# map/<level>.png.
# @orig game:0x8001bd48 ui_draw_map  status:verified -- primitive for primitive, the game's own over menu1 (tools/mapview.py), the self-test this to it
static func ui_draw_map(o: Dictionary, lv: int) -> void:
	var base := 20 * lv
	for k in range(KFMap.SLOTS - 1, -1, -1):
		if base + (k >> 3) >= KFMap.seen.size() or not KFMap._bit(KFMap.seen, base, k):
			continue
		var r := 4 * k
		var rx := int(KFMap.rects[r])
		var rz := int(KFMap.rects[r + 1])
		var rw := int(KFMap.rects[r + 2])
		var rh := int(KFMap.rects[r + 3])
		var q := quad(rx + 0x50, 0xC4 - rz - rh, rw, rh, rx, 0xA0 - rz - rh, rw, rh, 0x1F, 0x7806,
			grey(0x7F), 0)
		q["image"] = "map/%d" % lv
		add(o, 0x1E, q)


# sub_80026e4c (x, y, w, h): the map's box -- page 0x1c's (0, 0x30) to
# (0x80, 0xf8) under CLUT 0x7b05 stretched over it, grey 0x40, semi-
# transparent as the menus' boxes are set (`semi`, 0x801b25e4), depth 0x32;
# and the same of page 0x3c (GetTPage(0, 1, 768, 256)), always
# semi-transparent, depth 0x31.
# @orig game:0x80026e4c sub_80026e4c  status:verified -- through the map view's frames, the game's own over menu1 (tools/mapview.py)
static func map_box(o: Dictionary, x: int, y: int, w: int, h: int, semi: int) -> void:
	add(o, 0x32, quad(x, y, w, h, 0, 0x30, 0x80, 0xC8, 0x1C, 0x7B05, grey(0x40), semi))
	add(o, 0x31, quad(x, y, w, h, 0, 0x30, 0x80, 0xC8, 0x3C, 0x7B05, grey(0x40), 1))


# @port helper -- an arithmetic shift right that rounds towards 0, as an addiu before the sra does for a negative
static func _sra0(v: int, n: int) -> int:
	return (v + ((1 << n) - 1) if v < 0 else v) >> n


# @port helper -- a halfword's sign, as sll 16 and sra 16 leave it
static func _h16(v: int) -> int:
	v &= 0xFFFF
	return v - 0x10000 if v & 0x8000 else v


# The fairy's map view, one frame of it (sub_8001babc's loop): the level's
# picture uncovered where it has been seen (ui_draw_map), the player's arrow
# -- page 0x1e, CLUT 0x7e45, 15 by 15 from (0x80 + 16 e, 0x90) for the eighth
# e of the view's yaw, at ((x >> 10) + 0x48, 0xbc - (z >> 10)), (0x98, 0x70)
# on levels 25 and 27, its grey the pulse's triangle less 0x80, depth 0x1d --
# the box (0x32, 0x1a, 0xdc, 0xb4), the cancel button and "return". `st`:
# the level, the player's x and z, the view's yaw, the boxes' byte.
# @orig game:0x8001bb7c sub_8001babc+0xc0  status:verified -- the frame, primitive for primitive, the game's own over menu1 (tools/mapview.py); the self-test this to it
static func map_view(o: Dictionary, lk: Dictionary, st: Dictionary) -> void:
	var lv := int(st["level"])
	ui_draw_map(o, lv)
	var pulse := int(lk["pulse"])
	var s := pulse if pulse < 0x30 else 0x60 - pulse
	var e := ((int(st["yaw"]) & 0xFFF) + 0x100) >> 9
	if e == 8:
		e = 0
	var x := 0x98
	var y := 0x70
	if lv != 0x19 and lv != 0x1B:
		x = _h16(_sra0(int(st["x"]), 10) + 0x48)
		y = _h16(0xBC - _sra0(int(st["z"]), 10))
	add(o, 0x1D, quad(x, y, 0xF, 0xF, _h16(16 * e + 0x80), 0x90, 0xF, 0xF, 0x1E, 0x7E45,
		grey((s - 0x80) & 0xFF), 0))
	map_box(o, 0x32, 0x1A, 0xDC, 0xB4, int(st["semi"]))
	button(o, lk, 0x80, 0xD6, int(lk["cancel"]))
	small_text(o, lk, 0x8A, 0xD6, data["words"]["return"])


# The map's and the papers' views' loop (0x8001bcf4, 0x8001b834): two
# frames, then a pad word each frame (pad_read_latch) until one is not 0;
# 0x80027a70 (PadRead until something is held, as it is already) and
# pad_wait_release then. True when the view goes.
# @orig game:0x8001bd00 sub_8001babc+0x244  status:verified -- tools/mapview.py view_runs, 200 of 200 runs of the game's own map and paper views on scripted pads (the page read, the words taken, gp+0x1c left 0, no sound); the self-test this to them
# @orig game:0x8001b840 sub_8001b5c4+0x27c  status:verified -- the papers' loop, the same runs
# @orig game:0x80027a70 sub_80027a70  status:verified -- the wait for any button: a view's in the same runs; a card's box goes by it too, at the first word that is not 0
static func view_press(frames: int, press: int) -> bool:
	return frames >= 2 and press != 0


# sub_8001b5c4's page for a paper: 95's (the kingdom's map) ITEM.T 0x2f1,
# 99's (Lyn's letter) 0x2f2, the rest 0x2f3 (Leon's).
# @orig game:0x8001b5d0 sub_8001b5c4+0xc  status:verified -- the ITEM.T entry it reads, through view_runs
static func paper_entry(thing: int) -> int:
	return 0x2F1 if thing == 0x5F else (0x2F2 if thing == 0x63 else 0x2F3)


# sub_8001b88c (thing): the paper's page as it lies in VRAM from (960, 256),
# twice over the same place -- page 0x1f, semi-transparent as the menus'
# boxes are set (0x801b25e4), depth 0x1e, and page 0x3f always blended,
# 0x1d -- grey 0x40 and a quarter of the brightness over 0x80 (OPTION 1's
# third byte); 0xea by 0xb2 at (0x2b, 0x17) for the kingdom's map, 0xa0 by
# 0xb4 at (0x50, 0x16) for Lyn's letter, 0xb4 by 0xb4 at (0x46, 0x16) else.
# @orig game:0x8001b88c sub_8001b88c  status:verified -- through the papers' frames, the game's own over menu1 (tools/mapview.py)
static func paper_page(o: Dictionary, thing: int, bright: int, semi: int) -> void:
	var b := 0
	if bright > 0x80:
		b = (bright - 0x80) >> 2
	var r := [0x46, 0x16, 0xB4, 0xB4]
	if thing == 0x5F:
		r = [0x2B, 0x17, 0xEA, 0xB2]
	elif thing == 0x63:
		r = [0x50, 0x16, 0xA0, 0xB4]
	var img := "item/%d" % paper_entry(thing)
	for i in 2:
		var q := quad(int(r[0]), int(r[1]), int(r[2]), int(r[3]), 0, 0, int(r[2]), int(r[3]),
			0x1F if i == 0 else 0x3F, 0x7806, grey((b + 0x40) & 0xFF), semi if i == 0 else 1)
		q["image"] = img
		add(o, 0x1E - i, q)


# @port helper -- the high word of a signed product, as mult and mfhi leave it
static func _hi(a: int, b: int) -> int:
	return (a * b) >> 32


# One frame of a paper's view (sub_8001b5c4's loop): its page, and on the
# kingdom's map, on the first twelve levels, the player's arrow -- as the
# fairy's map's, but at (x / 2560 + 0x28 + 56 (level & 3), 0xbc - z / 2560 -
# 56 (level >> 2)), each divided towards 0, depth 0x1c -- the cancel button
# and "return". `st`: the thing, the level, the player's x and z, the view's
# yaw, the boxes' byte, the brightness.
# @orig game:0x8001b6a0 sub_8001b5c4+0xdc  status:verified -- the frame, primitive for primitive, the game's own over menu1 (tools/mapview.py); the self-test this to it
static func paper_view(o: Dictionary, lk: Dictionary, st: Dictionary) -> void:
	var thing := int(st["thing"])
	var lv := int(st["level"])
	paper_page(o, thing, int(st["bright"]), int(st["semi"]))
	if lv < 0xC and thing == 0x5F:
		var pulse := int(lk["pulse"])
		var s := pulse if pulse < 0x30 else 0x60 - pulse
		var e := ((int(st["yaw"]) & 0xFFF) + 0x100) >> 9
		if e == 8:
			e = 0
		var px := int(st["x"])
		var pz := int(st["z"])
		var dx := (_hi(px, 0x66666667) >> 10) - (-1 if px < 0 else 0)
		var dz := (_hi(pz, 0x66666667) >> 10) - (-1 if pz < 0 else 0)
		var x := _h16(56 * (lv & 3) + dx + 0x28)
		var y := _h16(0xBC - dz - 56 * (lv >> 2))
		add(o, 0x1C, quad(x, y, 0xF, 0xF, _h16(16 * e + 0x80), 0x90, 0xF, 0xF, 0x1E, 0x7E45,
			grey((s - 0x80) & 0xFF), 0))
	button(o, lk, 0x80, 0xD6, int(lk["cancel"]))
	small_text(o, lk, 0x8A, 0xD6, data["words"]["return"])


# Ichrius' key's choice opens on the level in hand when it is one of the
# kingdom's twelve and not 8, else on the first (0x8001c0c8).
# @port helper -- sub_8001c030's first place
static func key_first(lv: int) -> int:
	return lv if lv < 0xC and lv != 8 else 0


# One frame of Ichrius' key's choice (sub_8001c030's loop): the kingdom's
# map (sub_8001b88c(0x5f)), the mark on the place chosen -- page 0x1e, CLUT
# 0x7d85, 16 by 16 from (0xa0, 0x80), at the place's x and z off GAME.EXE's
# two tables (ui.json key_places) times 4 / 5 towards 0, plus 0x28 + 56 (sel
# & 3) and from 0xbc less 56 (sel >> 2), its red and green the pulse's
# triangle less 0x60 and its blue half that less 0x60, depth 0x1c -- and the
# confirm button with "select", the cancel with "return".
# @orig game:0x8001c180 sub_8001c030+0x150  status:verified -- the frame, primitive for primitive, the game's own over menu1 (tools/mapview.py); the self-test this to it
static func key_view(o: Dictionary, lk: Dictionary, st: Dictionary) -> void:
	paper_page(o, 0x5F, int(st["bright"]), int(st["semi"]))
	var sel := int(st["sel"])
	var pulse := int(lk["pulse"])
	var s := pulse if pulse < 0x30 else 0x60 - pulse
	var rg := (s - 0x60) & 0xFF
	var b := ((s >> 1) - 0x60) & 0xFF
	var pl: Array = data["key_places"][sel]
	var ax := 4 * int(pl[0])
	var az := 4 * int(pl[1])
	var x := _h16(56 * (sel & 3) + 0x28 + (_hi(ax, 0x66666667) >> 1) - (-1 if ax < 0 else 0))
	var y := _h16(0xBC - ((_hi(az, 0x66666667) >> 1) - (-1 if az < 0 else 0)) - 56 * (sel >> 2))
	add(o, 0x1C, quad(x, y, 0x10, 0x10, 0xA0, 0x80, 0x10, 0x10, 0x1E, 0x7D85,
		rg | (rg << 8) | (b << 16), 0))
	button(o, lk, 0x5F, 0xD6, int(lk["confirm"]))
	small_text(o, lk, 0x69, 0xD6, data["words"]["select"])
	button(o, lk, 0xA0, 0xD6, int(lk["cancel"]))
	small_text(o, lk, 0xAA, 0xD6, data["words"]["return"])


# One word of the choice, as pad_read_latch hands it whole: UP four places
# on (8 to the first, past 11 round), DOWN four back (-4 to 4, below 0
# round), RIGHT one on along its row (3 and 7 to the row's first, 11 to 9),
# LEFT one back (0 and 4 to the row's last, 9 to 11) -- level 8's place is
# never reached -- each with ui_sound(0xc); the confirm answers the place,
# ui_sound(0xd), and the cancel -1, ui_sound(0xe); any other word nothing.
# -2 while it is not answered.
# @orig game:0x8001c320 sub_8001c030+0x2f0  status:verified -- the game's own run whole on scripted pads, the answer, the words taken and the sounds (tools/mapview.py key_runs); the self-test this to it
static func key_press(st: Dictionary, press: int, confirm: int, cancel: int) -> int:
	var s0 := int(st["sel"])
	if press == 0x1000:
		hear(0xC)
		s0 += 4
		if s0 == 8:
			s0 = 0
		elif s0 >= 0xC:
			s0 -= 0xC
	elif press == 0x4000:
		hear(0xC)
		s0 -= 4
		if s0 == -4:
			s0 = 4
		elif s0 < 0:
			s0 += 0xC
	elif press == 0x2000:
		hear(0xC)
		if s0 == 3 or s0 == 7:
			s0 -= 3
		elif s0 == 0xB:
			s0 = 9
		else:
			s0 += 1
	elif press == 0x8000:
		hear(0xC)
		if s0 == 0 or s0 == 4:
			s0 += 3
		elif s0 == 9:
			s0 = 0xB
		else:
			s0 -= 1
	elif press == confirm:
		hear(0xD)
		return s0
	elif press == cancel:
		hear(0xE)
		return -1
	st["sel"] = s0
	return -2


# @port engine -- the GPU's drawing of SPRT and POLY_FT4, on a 320 x 240 screen centred in the window
func _draw() -> void:
	if state == "":
		return
	var vs := get_viewport_rect().size
	var k := vs.y / SCREEN_H
	var left := (vs.x - SCREEN_W * k) * 0.5
	for e in order(ot):
		var p: Dictionary = e[1]
		if p.has("image"):
			_draw_page(p, left, k)
			continue
		if p["kind"] == "poly":
			_draw_poly(p, left, k)
			continue
		var key := "%d_%04x" % [int(p.get("tpage", 0)) & 0x7FF, int(p["clut"])]
		if not tex.has(key):
			continue
		var c := int(p["rgb"])
		var col := Color(float(c & 0xFF) / 128.0, float((c >> 8) & 0xFF) / 128.0,
			float((c >> 16) & 0xFF) / 128.0, 1.0)
		var pair: Array = tex[key]
		if p["kind"] == "sprite":
			var dst := Rect2(left + int(p["x"]) * k, int(p["y"]) * k, int(p["w"]) * k, int(p["h"]) * k)
			var src := Rect2(int(p["u"]), int(p["v"]), int(p["w"]), int(p["h"]))
			for t in pair:
				if t:
					draw_texture_rect_region(t, dst, src, col)
		else:
			var pts := PackedVector2Array()
			var uvs := PackedVector2Array()
			if int(p["pts"][0][1]) == int(p["pts"][2][1]) or int(p["pts"][0][0]) == int(p["pts"][1][0]):
				continue                                # no area: the GPU draws nothing either
			for i in [0, 1, 3, 2]:
				pts.append(Vector2(left + int(p["pts"][i][0]) * k, int(p["pts"][i][1]) * k))
				uvs.append(Vector2(int(p["uvs"][i][0]), int(p["uvs"][i][1])) / 256.0)
			if pair[0]:
				draw_polygon(pts, PackedColorArray([col, col, col, col]), uvs, pair[0])
			if pair[1]:
				var c2 := col
				if bool(p["semi"]):
					c2.a = 0.5
				draw_polygon(pts, PackedColorArray([c2, c2, c2, c2]), uvs, pair[1])
