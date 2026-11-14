extends Control
# game/puzzle/KhoaSoScene.gd: the combination lock (plan 4b M4). n number wheels;
# the code is a count of things in the cave room, so the scene only lists what to
# count (the clue wordings) and never the digits. Mouse: the wheel or the arrows
# change a number. Keyboard: Up/Down change, Left/Right pick a wheel, 0-9 type a
# digit, Enter tries the lock, Esc gives up.

const Ui = preload("res://game/puzzle/PuzzleUi.gd")

signal submitted(answer)
signal cancelled

var _digits: Array = []
var _sel := 0
var _wheel_panels: Array = []
var _wheel_labels: Array = []
var _clues: Array = []


func setup(puzzle: Dictionary) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for c in get_children():
		remove_child(c)
		c.queue_free()
	var n := clampi(int(puzzle.get("digits", 3)), 1, 9)
	_digits = []
	for i in n:
		_digits.append(0)
	_sel = 0
	_clues = []
	for c in puzzle.get("clues", []):
		if c is Dictionary:
			_clues.append(str(c.get("text", "")))
	_wheel_panels = []
	_wheel_labels = []
	_build(n)
	_refresh()


func _build(n: int) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	Ui.fit(self, box)
	var head := Ui.label("Manh mối ở trong phòng", 17, Ui.ACCENT, 600)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	var sub := Ui.label("Đếm kỹ những thứ dưới đây, mỗi con số là một bánh của khóa.", 14, Ui.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	# plan 4b I2: the list is shuffled and holds a decoy, the wheel order is on the walls
	var order_note := Ui.label("Số La Mã (I, II, III...) khắc trên bảng tròn cạnh mỗi nhóm cho biết đó là bánh thứ mấy, đếm từ trái sang phải. Nhóm nào không có số La Mã là manh mối giả.", 14, Ui.ACCENT)
	order_note.name = "OrderNote"
	order_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	order_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	order_note.custom_minimum_size = Vector2(620, 0)
	box.add_child(order_note)
	if not _clues.is_empty():
		var clue_panel := PanelContainer.new()
		clue_panel.add_theme_stylebox_override("panel", Ui.glass(10, Color(0, 0, 0, 0.28), 16, 10))
		box.add_child(clue_panel)
		var list := VBoxContainer.new()
		list.add_theme_constant_override("separation", 4)
		clue_panel.add_child(list)
		for t in _clues:
			var l := Ui.label("•  " + t, 15, Ui.INK)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size = Vector2(600, 0)
			list.add_child(l)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	for i in n:
		row.add_child(_make_wheel(i))

	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 18)
	box.add_child(foot)
	var go := Ui.button("Thử mở", Vector2(140, 42), 17)
	go.pressed.connect(try_open)
	foot.add_child(go)
	var keys := Ui.label("↑↓ đổi số   ←→ đổi bánh   Enter thử mở", 13, Ui.MUTED)
	keys.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(keys)


func _make_wheel(i: int) -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	var up := Ui.button("▲", Vector2(78, 30), 14)
	up.pressed.connect(func(): _select(i); step(1))
	col.add_child(up)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(78, 96)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.gui_input.connect(func(ev): _wheel_input(i, ev))
	var label := Ui.label("0", 46, Ui.INK, 700)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(label)
	col.add_child(panel)
	var down := Ui.button("▼", Vector2(78, 30), 14)
	down.pressed.connect(func(): _select(i); step(-1))
	col.add_child(down)
	_wheel_panels.append(panel)
	_wheel_labels.append(label)
	return col


func _wheel_input(i: int, ev: InputEvent) -> void:
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
		match (ev as InputEventMouseButton).button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_select(i)
				step(1)
			MOUSE_BUTTON_WHEEL_DOWN:
				_select(i)
				step(-1)
			MOUSE_BUTTON_LEFT:
				_select(i)


func _select(i: int) -> void:
	_sel = clampi(i, 0, _digits.size() - 1)
	_refresh()


func step(delta: int) -> void:
	if _digits.is_empty():
		return
	_digits[_sel] = ((int(_digits[_sel]) + delta) % 10 + 10) % 10
	_refresh()


func _refresh() -> void:
	for i in _wheel_labels.size():
		(_wheel_labels[i] as Label).text = str(_digits[i])
		var picked := i == _sel
		var style := Ui.glass(12, Color(0.09, 0.11, 0.11, 0.95) if picked else Color(0.05, 0.06, 0.06, 0.9), 4, 4)
		style.border_color = Ui.ACCENT if picked else Ui.EDGE
		style.set_border_width_all(2 if picked else 1)
		(_wheel_panels[i] as PanelContainer).add_theme_stylebox_override("panel", style)


func wheel_count() -> int:
	return _digits.size()


func digits_now() -> Array:
	return _digits.duplicate()


func selected() -> int:
	return _sel


func try_open() -> void:
	submitted.emit(_digits.duplicate())


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and handle_event(event):
		get_viewport().set_input_as_handled()


# The keyboard, apart from _input so a test can drive it. True when used.
func handle_event(event: InputEvent) -> bool:
	if not (event is InputEventKey):
		return false
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return false
	var code: int = k.keycode if k.keycode != KEY_NONE else k.physical_keycode
	match code:
		KEY_UP:
			step(1)
		KEY_DOWN:
			step(-1)
		KEY_LEFT:
			_select(_sel - 1)
		KEY_RIGHT:
			_select(_sel + 1)
		KEY_ENTER, KEY_KP_ENTER:
			try_open()
		KEY_ESCAPE:
			cancelled.emit()
		_:
			if (code >= KEY_0 and code <= KEY_9) or (code >= KEY_KP_0 and code <= KEY_KP_9):
				_digits[_sel] = code - (KEY_0 if code <= KEY_9 else KEY_KP_0)
				_select(_sel + 1)
			else:
				return false
	return true


# Test aid: types the solution through the keyboard path, then Enter.
func demo_answer(solution) -> void:
	_select(0)
	for i in _digits.size():
		if i > 0:
			handle_event(Ui.key(KEY_RIGHT))
		var want := int(solution[i])
		while int(_digits[_sel]) != want:
			handle_event(Ui.key(KEY_UP))
	handle_event(Ui.key(KEY_ENTER))
