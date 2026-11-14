extends Control
# game/puzzle/PuzzlePanel.gd: the frame every chest mini-game sits in (plan 4b
# M4): a title, the chest's rarity, a "Bỏ" button, a hint line, the play area
# and a status line. Smoked glass like ShopPanel. Pauses the game while it is in
# the tree and always unpauses again (close, cancel, free, leaving the tree).
# The Esc key is handled by the play scene inside (it emits `cancelled`); the
# host listens to both.

const Ui = preload("res://game/puzzle/PuzzleUi.gd")

signal cancelled
signal closed

var _title := ""
var _tier := ""
var _hint := ""
var _status: Label
var _holder: CenterContainer
var _hint_label: Label
var _tier_label: Label
var _paused_by_me := false
var _closing := false


func setup(title: String, tier: String, hint: String = "") -> void:
	_title = title
	_tier = tier
	_hint = hint


func _ready() -> void:
	_ensure_built()
	Engine.time_scale = 1.0 # a hit-stop left the game at 8% speed: do not pause in slow motion
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and not tree.paused:
		tree.paused = true
		_paused_by_me = true


func _exit_tree() -> void:
	_unpause()


func _unpause() -> void:
	if _paused_by_me:
		_paused_by_me = false
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null:
			tree.paused = false


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.015, 0.015, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(720, 0)
	panel.add_theme_stylebox_override("panel", Ui.glass(16, Color(0.04, 0.05, 0.05, 0.92), 26, 20))
	center.add_child(panel)
	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", 12)
	panel.add_child(main)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	main.add_child(header)
	var title := Ui.label(_title, 22, Ui.INK, 600)
	header.add_child(title)
	_tier_label = Ui.label(Ui.tier_name(_tier), 13, Ui.tier_colour(_tier), 600)
	var chip := PanelContainer.new()
	var chip_style := Ui.glass(10, Color(0.0, 0.0, 0.0, 0.35), 10, 2)
	chip_style.border_color = Ui.tier_colour(_tier)
	chip.add_theme_stylebox_override("panel", chip_style)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.add_child(_tier_label)
	header.add_child(chip)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var give_up_button := Ui.button("Bỏ (Esc)", Vector2(96, 34), 15)
	give_up_button.pressed.connect(give_up)
	header.add_child(give_up_button)

	_hint_label = Ui.label(_hint, 15, Ui.MUTED)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.custom_minimum_size = Vector2(660, 0)
	_hint_label.visible = _hint != ""
	main.add_child(_hint_label)

	_holder = CenterContainer.new()
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main.add_child(_holder)

	_status = Ui.label("", 16, Ui.ACCENT, 500)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.custom_minimum_size = Vector2(660, 26)
	main.add_child(_status)


# The play scene goes in the middle. Call after the panel is in the tree, or
# before: the node is parked until _ready has built the frame.
func set_content(content: Control) -> void:
	_ensure_built()
	for c in _holder.get_children():
		_holder.remove_child(c)
		c.queue_free()
	_holder.add_child(content)


# The frame is built once, by _ready or by the first call that needs it
# (the host may fill the panel before adding it to the tree).
func _ensure_built() -> void:
	if _holder != null:
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()


func set_status(text: String, tone: String = "info") -> void:
	_ensure_built()
	_status.text = text
	var colour := Ui.ACCENT
	match tone:
		"good":
			colour = Ui.GOOD
		"warn", "bad":
			colour = Ui.BAD
		"muted":
			colour = Ui.MUTED
	_status.add_theme_color_override("font_color", colour)


func status_text() -> String:
	return _status.text if _status != null else ""


func tier_label_text() -> String:
	return _tier_label.text if _tier_label != null else ""


func give_up() -> void:
	cancelled.emit()


# Unpauses and removes the panel. Safe to call twice.
func close() -> void:
	if _closing:
		return
	_closing = true
	_unpause()
	closed.emit()
	if is_inside_tree():
		queue_free()
