extends CanvasLayer
# game/story/Dialogue.gd (plan 6, S2): the one dialogue box of the game, shared
# by the quests, the elder, the friends and the village legends.
#
#   var d = preload("res://game/story/Dialogue.gd").new()   # then add_child(d)
#   d.setup(game)                                           # optional; needs game.core, game.movement_locked
#   await d.play([{"who": "ba", "text": "Ngày xưa..."}, ...], {cast})
#
# A line is {"who", "text"}; `who` is narrator, player, me, ba, ti, hoa, teo,
# truong_thon (StoryRules.WHO) or an id of the story's `cast` ({id: {name,
# color?}}, passed as the second argument). Bottom box 76 % wide (dark glass, a
# gold rule on top), a round portrait (colour + initial, gold ring) raised half
# out of its top-left edge, the speaker's name on a plate beside it, text typed
# at 40 chars/s and a bobbing gold chevron when the line is complete. E / Space /
# Enter / a tap: the first press shows the whole line, the next moves on; Esc or
# the "Bỏ qua" pill skips the rest of the passage. Narrator lines have no
# portrait, are italic and dim the whole screen. Every handled input is
# consumed, so the world does not also see it.
#
# Movement: while a passage runs the player cannot walk (game.movement_locked),
# taken only if nobody else holds it and released only by whoever took it (the
# ownership rule of cave2/Traps.gd). The tree is never paused, other panels can
# open meanwhile. One passage at a time: a second play() while one runs WAITS,
# then plays after the first (it is not refused, not interleaved).
#
# The words are data (the story tables). The names and colours of the fixed cast (Mẹ, Bà,
# Tí, Hoa, Tèo, Trưởng thôn) come from assets/data/cast.json; the constants below are only
# the fallback. The one text here is the key hint.

const UiKit = preload("res://game/life/UiKit.gd")
const Cast = preload("res://game/story/Cast.gd")

signal finished # a passage ended (read to the end, or skipped)

const CPS := 40.0 # characters per second
const LAYER := 40
const WIDTH := 0.76 # of the screen
const DIM_NARRATOR := 0.55
const RELEASE_FRAMES := 2 # frames the lock outlives the last press (see _end)
const DIM_RATE := 4.0 # alpha per second the dimming moves
const PORTRAIT := 104
const GOLD := Color(0.93, 0.78, 0.45)
const BOX_FILL := Color(0.045, 0.05, 0.06, 0.9)
const TEXT_LEFT := 138.0 # the text column starts right of the raised portrait
const FONT_NAMES := ["Segoe UI", "Inter", "Roboto", "Noto Sans", "Arial"] # GameHUD's family
const INK := Color(0.96, 0.97, 0.95)
const MUTED := Color(0.96, 0.97, 0.95, 0.55)
const NARRATOR_INK := Color(0.93, 0.89, 0.8)
const GLASS := Color(0.035, 0.045, 0.045, 0.84)
const GLASS_NARRATOR := Color(0.02, 0.02, 0.025, 0.5)

const NAMES := {
	"me": "Mẹ", "ba": "Bà", "ti": "Tí", "hoa": "Hoa", "teo": "Tèo", "truong_thon": "Trưởng thôn",
}
const COLOURS := {
	"me": Color(0.92, 0.52, 0.66),
	"ba": Color(0.72, 0.62, 0.9),
	"ti": Color(0.96, 0.62, 0.24),
	"hoa": Color(0.42, 0.76, 0.38),
	"teo": Color(0.33, 0.58, 0.92),
	"truong_thon": Color(0.56, 0.38, 0.22),
	"player": Color(0.3, 0.74, 0.72),
}
const FALLBACK_COLOUR := Color(0.6, 0.62, 0.66)

var game = null
var narrator_dim := DIM_NARRATOR # how far a narrator line darkens the screen (a cutscene lowers it)

var _root: Control
var _dim: ColorRect
var _box: PanelContainer
var _portrait: Panel
var _letter: Label
var _name: Label
var _text: Label
var _hint: Label
var _more: Label
var _font: SystemFont
var _font_italic: SystemFont
var _plate: PanelContainer # the speaker's name plate on the box's top edge
var _skip: Button # "Bỏ qua" (touch has no Esc)
var _next_icon: TextureRect # the bobbing gold chevron when the line is complete
var _text_pad: MarginContainer
var _skip_placed := false # the floaters were laid out on the box (before that the pill sits at 0, 0)

var _lines: Array = []
var _cast: Dictionary = {}
var _index := 0
var _cur_text := ""
var _cur_who := "narrator"
var _shown := 0.0
var _busy := false
var _pass_id := 0
var _owns_lock := false
var _release_wait := 0 # frames left before an owned lock is handed back
var _closing := false # leaving the tree: no new passage starts, waiters return
var _dim_target := 0.0
var _blink := 0.0


func _init() -> void:
	name = "Dialogue"
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()


func setup(g) -> void:
	game = g


# ------------------------------------------------------------ public

# Show the lines one after the other; returns when the last one was read or the
# passage was skipped. Waits if another passage is running.
func play(lines: Array, cast: Dictionary = {}) -> void:
	while _busy and not _closing:
		await finished
	if _closing:
		return
	var usable: Array = []
	for l in lines:
		if l is Dictionary and str(l.get("text", "")) != "":
			usable.append(l)
	if usable.is_empty():
		return
	_busy = true
	_pass_id += 1
	var mine := _pass_id
	_lines = usable
	_cast = cast if cast is Dictionary else {}
	_index = -1
	_lock()
	_root.visible = true
	_next_line()
	while _busy and _pass_id == mine:
		await finished


func is_playing() -> bool:
	return _busy


func line_index() -> int:
	return _index


func current_text() -> String:
	return _cur_text


func shown_chars() -> int:
	return int(floorf(_shown + 0.000001))


func is_narrator() -> bool:
	return _busy and _cur_who == "narrator"


func portrait_visible() -> bool:
	return _busy and _portrait.visible


func portrait_letter() -> String:
	return _letter.text


func dim_alpha() -> float:
	return _dim_target


func text_font() -> Font:
	return _text.get_theme_font("font")


func text_is_italic() -> bool:
	var f := text_font()
	return f is SystemFont and (f as SystemFont).font_italic


# What E / Space / a click do: finish the line being typed, else the next line.
func press() -> void:
	if not _busy:
		return
	var total := _cur_text.length()
	if _shown < float(total):
		_shown = float(total)
		_apply_shown()
		return
	_next_line()


# Esc: drop the rest of the passage.
func skip() -> void:
	if _busy:
		_end()


# {player} -> the name in the profile, else "cháu".
func resolve(text: String) -> String:
	if not text.contains("{player}"):
		return text
	var who := _player_name()
	return text.replace("{player}", who if who != "" else "cháu")


func speaker_name(who: String, cast: Dictionary = {}) -> String:
	var c = cast.get(who)
	if c is Dictionary and str(c.get("name", "")) != "":
		return str(c.name)
	if who == "player":
		var n := _player_name()
		return n if n != "" else "Cháu"
	var listed := Cast.name_of(who) # assets/data/cast.json: the fixed cast's names
	if listed != "":
		return listed
	if NAMES.has(who):
		return str(NAMES[who])
	return who


func speaker_color(who: String, cast: Dictionary = {}) -> Color:
	var c = cast.get(who)
	if c is Dictionary:
		var v = c.get("color")
		if v is String and Color.html_is_valid(v):
			return Color(v)
		if v is Color:
			return v
	if Cast.has(who) and Color.html_is_valid(str(Cast.entry(who).get("color", ""))):
		return Cast.color_of(who)
	if COLOURS.has(who):
		return COLOURS[who]
	return FALLBACK_COLOUR


# Feed an input event; true when the dialogue took it.
func handle_input(event: InputEvent) -> bool:
	if not _busy:
		return false
	if event is InputEventKey:
		var k := event as InputEventKey
		var code: int = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		if code == KEY_E or k.is_action("act_interact") or code == KEY_SPACE or code == KEY_ENTER or code == KEY_KP_ENTER:
			if k.pressed and not k.echo:
				press()
			return true
		if code == KEY_ESCAPE:
			if k.pressed and not k.echo:
				skip()
			return true
		return false
	if event is InputEventMouseButton:
		var m := event as InputEventMouseButton
		if m.button_index == MOUSE_BUTTON_LEFT:
			if m.pressed:
				if _skip_placed and _skip.is_visible_in_tree() and _skip.get_global_rect().has_point(m.position):
					skip()
				else:
					press()
			return true
	return false


# Move the typewriter and the fades (also called by _process; tests call it).
func tick(delta: float) -> void:
	if _owns_lock and not _lock_held():
		_owns_lock = false # somebody else let the player go
		_release_wait = 0
	if _release_wait > 0:
		_release_wait -= 1
		if _release_wait == 0:
			_unlock()
	if not _busy:
		return
	var total := float(_cur_text.length())
	if _shown < total:
		_shown = minf(total, _shown + CPS * delta)
		_apply_shown()
	_blink += delta
	_more.modulate.a = 0.35 + 0.65 * (0.5 + 0.5 * sin(_blink * 5.0)) if _shown >= total else 0.0
	_next_icon.modulate.a = 1.0 if _shown >= total else 0.0
	_next_icon.position.y = _next_base_y() + sin(_blink * 6.0) * 3.0
	_dim.color.a = move_toward(_dim.color.a, _dim_target, DIM_RATE * delta)
	_place_floaters()


# ------------------------------------------------------------ engine hooks

func _process(delta: float) -> void:
	tick(delta / maxf(Engine.time_scale, 0.05)) # real time: a hit-stop does not slow the text


func _input(event: InputEvent) -> void:
	if handle_input(event):
		get_viewport().set_input_as_handled()


# Leaving the tree (or freed) while a passage runs: end it so every awaiting
# play() returns (the running one and any queued), never start a queued one,
# and never leave the player locked. A reparent ends the passage too.
func _exit_tree() -> void:
	_close()


func _enter_tree() -> void:
	_closing = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_close()


func _close() -> void:
	_closing = true
	if _busy:
		_end(false)
	else:
		_unlock()


# ------------------------------------------------------------ internals

func _next_line() -> void:
	_index += 1
	if _index >= _lines.size():
		_end()
		return
	var line: Dictionary = _lines[_index]
	_cur_who = str(line.get("who", "narrator"))
	if _cur_who == "":
		_cur_who = "narrator"
	_cur_text = resolve(str(line.get("text", "")))
	_shown = 0.0
	_blink = 0.0
	_show_line()


# `_busy` false does NOT mean the player is free yet: SceneRebuilder polls
# Input.is_action_just_pressed later in the frame the closing E / Space / click
# arrived, and only movement_locked stops that press from also interacting,
# jumping or attacking. So an owned lock is held RELEASE_FRAMES more frames
# (counted in tick) unless `hold_lock` is false (leaving the tree).
func _end(hold_lock := true) -> void:
	_busy = false
	_lines = []
	_root.visible = false
	_dim.color.a = 0.0
	_dim_target = 0.0
	if hold_lock and _owns_lock:
		_release_wait = RELEASE_FRAMES
	else:
		_unlock()
	finished.emit()


func _show_line() -> void:
	var narrator := _cur_who == "narrator"
	_dim_target = narrator_dim if narrator else 0.0
	_portrait.visible = not narrator
	_name.visible = not narrator
	_plate.visible = not narrator
	_text.text = _cur_text
	_text.visible_characters = 0
	_text.add_theme_font_override("font", _font_italic if narrator else _font)
	_text.add_theme_color_override("font_color", NARRATOR_INK if narrator else INK)
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if narrator else HORIZONTAL_ALIGNMENT_LEFT
	_text_pad.add_theme_constant_override("margin_left", 0 if narrator else int(TEXT_LEFT - 26.0))
	_box.add_theme_stylebox_override("panel", _box_style(narrator, speaker_color(_cur_who, _cast)))
	if not narrator:
		var col := speaker_color(_cur_who, _cast)
		var sb := StyleBoxFlat.new()
		sb.bg_color = col.darkened(0.15)
		sb.set_corner_radius_all(PORTRAIT / 2)
		sb.set_border_width_all(4)
		sb.border_color = GOLD
		sb.shadow_color = Color(0, 0, 0, 0.45)
		sb.shadow_size = 8
		sb.shadow_offset = Vector2(0, 3)
		sb.anti_aliasing = true
		_portrait.add_theme_stylebox_override("panel", sb)
		var nm := speaker_name(_cur_who, _cast)
		_letter.text = nm.substr(0, 1).to_upper()
		_name.text = nm
		_name.add_theme_color_override("font_color", Color.WHITE)
		var pl := StyleBoxFlat.new()
		pl.bg_color = col.darkened(0.25)
		pl.border_color = GOLD
		pl.set_border_width_all(2)
		pl.set_corner_radius_all(14)
		pl.content_margin_left = 18
		pl.content_margin_right = 18
		pl.content_margin_top = 3
		pl.content_margin_bottom = 4
		pl.anti_aliasing = true
		_plate.add_theme_stylebox_override("panel", pl)
	_more.modulate.a = 0.0
	_place_floaters.call_deferred()


# The dialogue panel: dark glass, a thin gold rule along the top, the speaker's
# colour as a soft wash on the left; the narrator gets a plain cinematic band.
func _box_style(narrator: bool, col: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = GLASS_NARRATOR if narrator else BOX_FILL
	sb.set_corner_radius_all(18)
	sb.border_color = Color(GOLD, 0.0 if narrator else 0.85)
	sb.border_width_top = 0 if narrator else 2
	sb.border_width_bottom = 0
	sb.border_width_left = 0
	sb.border_width_right = 0
	sb.shadow_color = Color(0, 0, 0, 0.0 if narrator else 0.4)
	sb.shadow_size = 14
	sb.content_margin_left = 26
	sb.content_margin_right = 26
	sb.content_margin_top = 26
	sb.content_margin_bottom = 18
	sb.anti_aliasing = true
	if not narrator:
		sb.bg_color = BOX_FILL.lerp(col.darkened(0.7), 0.12)
	return sb


# The portrait and the name plate sit on the box's top edge (half out of it);
# the chevron in its lower-right corner. Placed from the box's live rect.
func _place_floaters() -> void:
	if _box == null or not _box.is_inside_tree():
		return
	var r := _box.get_rect()
	_portrait.position = Vector2(r.position.x + 22.0, r.position.y - PORTRAIT * 0.42)
	_plate.position = Vector2(r.position.x + TEXT_LEFT, r.position.y - 17.0)
	_skip.position = Vector2(r.end.x - _skip.size.x - 14.0, r.position.y - _skip.size.y - 8.0)
	_next_icon.position.x = r.end.x - 46.0
	_skip_placed = r.size.x > 200.0


func _next_base_y() -> float:
	return _box.get_rect().end.y - 50.0 if _box != null else 0.0


func _apply_shown() -> void:
	_text.visible_characters = shown_chars()


func _hud():
	if game == null or not is_instance_valid(game):
		return null
	if "hud" in game:
		return game.hud
	var h = game.get_node_or_null("HUD") if game.has_method("get_node_or_null") else null
	return h if h != null and h.has_method("_glass") else null


func _player_name() -> String:
	if game == null or not is_instance_valid(game):
		return ""
	var core = game.get("core")
	if core == null:
		return ""
	return str(core.get_at("profile/name", "")).strip_edges()


func _lock_held() -> bool:
	return game != null and is_instance_valid(game) and "movement_locked" in game and bool(game.movement_locked)


func _lock() -> void:
	if game == null or not is_instance_valid(game) or not ("movement_locked" in game):
		return
	if _owns_lock:
		_release_wait = 0 # a passage follows straight on: keep the lock we hold
	elif not game.movement_locked:
		game.movement_locked = true
		_owns_lock = true


func _unlock() -> void:
	if _owns_lock:
		if game != null and is_instance_valid(game):
			game.movement_locked = false
		_owns_lock = false


func _sys_font(italic: bool) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(FONT_NAMES)
	f.font_weight = 400
	f.font_italic = italic
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	return f


func _outlined(l: Label) -> void:
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.add_theme_constant_override("shadow_outline_size", 3)


func _build() -> void:
	_font = _sys_font(false)
	_font_italic = _sys_font(true)
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.visible = false
	add_child(_root)
	_dim = ColorRect.new()
	_dim.color = Color(0.0, 0.0, 0.02, 0.0)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_dim)
	_box = PanelContainer.new()
	_box.name = "Box"
	_box.anchor_left = (1.0 - WIDTH) * 0.5
	_box.anchor_right = 1.0 - (1.0 - WIDTH) * 0.5
	_box.anchor_top = 1.0
	_box.anchor_bottom = 1.0
	_box.offset_top = -232.0
	_box.offset_bottom = -42.0
	_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_theme_stylebox_override("panel", _box_style(false, FALLBACK_COLOUR))
	_root.add_child(_box)
	_text_pad = MarginContainer.new()
	_text_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text_pad.add_theme_constant_override("margin_left", int(TEXT_LEFT - 26.0))
	_box.add_child(_text_pad)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text_pad.add_child(col)
	_text = Label.new()
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text.custom_minimum_size = Vector2(0, 96)
	_text.add_theme_font_size_override("font_size", 23)
	_text.add_theme_font_override("font", _font)
	_text.add_theme_color_override("font_color", INK)
	_text.add_theme_constant_override("line_spacing", 6)
	_outlined(_text)
	col.add_child(_text)
	var hint_row := HBoxContainer.new()
	hint_row.alignment = BoxContainer.ALIGNMENT_END
	hint_row.add_theme_constant_override("separation", 10)
	hint_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(hint_row)
	_more = Label.new()
	_more.text = ""
	_more.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_more.modulate.a = 0.0
	hint_row.add_child(_more)
	_hint = Label.new()
	_hint.text = "Chạm hoặc E để tiếp"
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.add_theme_font_size_override("font_size", 13)
	_hint.add_theme_color_override("font_color", MUTED)
	_hint.add_theme_font_override("font", _font)
	hint_row.add_child(_hint)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(34, 0)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_row.add_child(spacer)
	# raised round portrait (colour + initial) on the box's top-left edge
	_portrait = Panel.new()
	_portrait.custom_minimum_size = Vector2(PORTRAIT, PORTRAIT)
	_portrait.size = Vector2(PORTRAIT, PORTRAIT)
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_portrait)
	_letter = Label.new()
	_letter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_letter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_letter.add_theme_font_size_override("font_size", 50)
	_letter.add_theme_color_override("font_color", Color(1, 1, 1, 0.96))
	var bold := _sys_font(false)
	bold.font_weight = 700
	_letter.add_theme_font_override("font", bold)
	_outlined(_letter)
	_portrait.add_child(_letter)
	# the name plate on the top edge
	_plate = PanelContainer.new()
	_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_plate)
	_name = Label.new()
	_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name.add_theme_font_size_override("font_size", 19)
	var semibold := _sys_font(false)
	semibold.font_weight = 700
	_name.add_theme_font_override("font", semibold)
	_outlined(_name)
	_plate.add_child(_name)
	# "Bỏ qua" over the box's top-right corner (Esc on a keyboard)
	_skip = Button.new()
	_skip.text = "Bỏ qua  »"
	_skip.focus_mode = Control.FOCUS_NONE
	_skip.mouse_filter = Control.MOUSE_FILTER_IGNORE # clicks are read in handle_input
	_skip.add_theme_font_override("font", semibold)
	_skip.add_theme_font_size_override("font_size", 15)
	_skip.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	var ks := StyleBoxFlat.new()
	ks.bg_color = Color(0.04, 0.05, 0.06, 0.72)
	ks.border_color = Color(1, 1, 1, 0.3)
	ks.set_border_width_all(1)
	ks.set_corner_radius_all(16)
	ks.content_margin_left = 16
	ks.content_margin_right = 16
	ks.content_margin_top = 6
	ks.content_margin_bottom = 7
	ks.anti_aliasing = true
	for st in ["normal", "hover", "pressed", "focus"]:
		_skip.add_theme_stylebox_override(st, ks)
	_root.add_child(_skip)
	_skip.size = _skip.get_combined_minimum_size()
	# the gold "next" chevron
	_next_icon = TextureRect.new()
	_next_icon.texture = preload("res://game/HudIcons.gd").tex("next", 26)
	_next_icon.custom_minimum_size = Vector2(26, 26)
	_next_icon.size = Vector2(26, 26)
	_next_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_next_icon.modulate.a = 0.0
	_root.add_child(_next_icon)
