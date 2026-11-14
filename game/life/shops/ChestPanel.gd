extends Control
# game/life/ChestPanel.gd — the home chest transfer panel (spec A4): two
# columns, bag and chest, where clicking an item moves one and shift-click
# moves the whole stack. Pauses the tree while open; Esc or "Đóng" closes it.

signal closed

const Items = preload("res://game/life/shops/Items.gd")
const UiKit = preload("res://game/life/UiKit.gd")
const INK := Color(0.96, 0.97, 0.95)
const MUTED := Color(0.96, 0.97, 0.95, 0.62)
const ACCENT := Color(0.93, 0.8, 0.55)

var game: Node
var home: Node # game/life/Home.gd — move_to_chest()/move_to_bag() live there
var hud
var bag_list: VBoxContainer
var chest_list: VBoxContainer


func open(g: Node, h: Node) -> void:
	game = g
	home = h
	hud = game.get_node_or_null("HUD") if game != null and game.has_method("get_node_or_null") else null
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	if game != null:
		if game.inventory != null and not game.inventory.changed.is_connected(refresh):
			game.inventory.changed.connect(refresh)
		if game.chest != null and not game.chest.changed.is_connected(refresh):
			game.chest.changed.connect(refresh)
	refresh()
	Engine.time_scale = 1.0 # don't let a mid hit-stop pause leave the game at 8% speed
	if game != null and "dragging" in game:
		game.dragging = false
	if is_inside_tree():
		get_tree().paused = true


func close() -> void:
	if is_inside_tree():
		get_tree().paused = false
	if game != null:
		if game.inventory != null and game.inventory.changed.is_connected(refresh):
			game.inventory.changed.disconnect(refresh)
		if game.chest != null and game.chest.changed.is_connected(refresh):
			game.chest.changed.disconnect(refresh)
	closed.emit()
	if is_inside_tree():
		queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


# --- UI ---

func _glass_style(radius: int, colour: Color, px: int = 12, py: int = 8) -> StyleBoxFlat:
	return UiKit.glass(hud, radius, colour, px, py)


func _mk_label(text: String, size: int, colour: Color = INK, weight: int = 400) -> Label:
	return UiKit.label(hud, text, size, colour, weight)


func _skin(button: Button) -> void:
	UiKit.skin(hud, button, 8)


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.015, 0.015, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(640, 460)
	panel.add_theme_stylebox_override("panel", _glass_style(16, Color(0.04, 0.05, 0.05, 0.9), 22, 18))
	center.add_child(panel)
	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", 12)
	panel.add_child(main)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	main.add_child(header)
	var title_label := _mk_label("Rương đồ", 20, INK, 600)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_label)
	var close_btn := Button.new()
	close_btn.text = "Đóng"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(72, 34)
	_skin(close_btn)
	close_btn.pressed.connect(close)
	header.add_child(close_btn)

	main.add_child(_mk_label("Bấm để chuyển 1 · Shift+bấm để chuyển cả chồng", 12, MUTED))

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 18)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(columns)

	var bag_col := VBoxContainer.new()
	bag_col.add_theme_constant_override("separation", 8)
	bag_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(bag_col)
	bag_col.add_child(_mk_label("TÚI ĐỒ", 13, ACCENT, 600))
	var bag_scroll := ScrollContainer.new()
	bag_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bag_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bag_col.add_child(bag_scroll)
	bag_list = VBoxContainer.new()
	bag_list.add_theme_constant_override("separation", 6)
	bag_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bag_scroll.add_child(bag_list)

	var chest_col := VBoxContainer.new()
	chest_col.add_theme_constant_override("separation", 8)
	chest_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(chest_col)
	chest_col.add_child(_mk_label("RƯƠNG", 13, ACCENT, 600))
	var chest_scroll := ScrollContainer.new()
	chest_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chest_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	chest_col.add_child(chest_scroll)
	chest_list = VBoxContainer.new()
	chest_list.add_theme_constant_override("separation", 6)
	chest_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chest_scroll.add_child(chest_list)


func refresh() -> void:
	if not is_instance_valid(bag_list) or not is_instance_valid(chest_list) or game == null:
		return
	_rebuild_side(bag_list, game.inventory, true)
	_rebuild_side(chest_list, game.chest, false)


func _rebuild_side(list: VBoxContainer, inv, to_chest: bool) -> void:
	for c in list.get_children():
		c.queue_free()
	if inv == null:
		return
	var seen := {}
	for s in inv.slots():
		var id: String = str(s.id)
		if seen.has(id) or not Items.has(id):
			continue
		seen[id] = true
		_add_row(list, id, inv.count(id), to_chest)


func _add_row(list: VBoxContainer, id: String, held: int, to_chest: bool) -> void:
	var data: Dictionary = Items.DATA[id]
	var row := Button.new()
	row.text = "%s  x%d" % [str(data.name), held]
	row.focus_mode = Control.FOCUS_NONE
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.custom_minimum_size = Vector2(0, 30)
	_skin(row)
	row.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var n := held if event.shift_pressed else 1
			if home != null:
				if to_chest:
					home.move_to_chest(id, n)
				else:
					home.move_to_bag(id, n))
	list.add_child(row)
