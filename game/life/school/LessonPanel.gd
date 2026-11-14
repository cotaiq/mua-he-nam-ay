extends Control
# game/life/LessonPanel.gd — the lesson at the player's desk (3c Task 3), in
# the same smoked glass as ShopPanel: question number, a subject chip, the
# question and four answers (keys 1–4 or the mouse). Each answer shows at
# once in green or red with the right one highlighted; after the fifth, the
# score, "+X KN +Y xu" and, for 5/5, "Điểm 10!" and a Vở. Pauses the tree
# while open; closing (Esc, or E/Enter/the button on the results) stands the
# player up via SchoolDay.

signal closed

const UiKit = preload("res://game/life/UiKit.gd")
const Items = preload("res://game/life/shops/Items.gd")
const INK := Color(0.96, 0.97, 0.95)
const MUTED := Color(0.96, 0.97, 0.95, 0.62)
const ACCENT := Color(0.93, 0.8, 0.55)
const GOOD := Color(0.3, 0.62, 0.38, 0.95)
const BAD := Color(0.72, 0.26, 0.22, 0.95)
const CHIP := {
	"Toán": Color(0.27, 0.45, 0.62, 0.9),
	"Chính tả": Color(0.55, 0.36, 0.6, 0.9),
	"Tiếng Việt": Color(0.66, 0.42, 0.22, 0.9),
	"Tự nhiên – Xã hội": Color(0.28, 0.54, 0.36, 0.9),
}
const ADVANCE_S := 1.6

var game: Node
var school: Node
var hud
var questions: Array = []
var index := 0
var correct := 0
var answered := false
var finished := false
var result: Dictionary = {}

var number_label: Label
var chip: PanelContainer
var chip_label: Label
var question_label: Label
var feedback_label: Label
var next_button: Button
var answer_buttons: Array = []
var body_box: VBoxContainer
var result_box: VBoxContainer
var _advance_id := 0


func open(g: Node, s: Node, qs: Array) -> void:
	game = g
	school = s
	questions = qs
	hud = game.get_node_or_null("HUD") if game != null and game.has_method("get_node_or_null") else null
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	_show_question()
	Engine.time_scale = 1.0
	if game != null and "dragging" in game:
		game.dragging = false
	if is_inside_tree():
		get_tree().paused = true


func close() -> void:
	if is_inside_tree():
		get_tree().paused = false
	closed.emit()
	if is_inside_tree():
		queue_free()


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key: int = event.physical_keycode
	var handled := true
	if key >= KEY_1 and key <= KEY_4:
		answer(key - KEY_1)
	elif key >= KEY_KP_1 and key <= KEY_KP_4:
		answer(key - KEY_KP_1)
	elif key == KEY_ESCAPE:
		close()
	elif key == KEY_ENTER or key == KEY_KP_ENTER or key == KEY_SPACE or key == KEY_E:
		advance()
	else:
		# every other key is swallowed too: no HUD hotkey (bag, map…) may
		# open over the lesson and unpause the game behind it
		handled = key < KEY_F1 or key > KEY_F12
	if handled and is_inside_tree():
		get_viewport().set_input_as_handled()


# --- Lesson flow (also driven directly by tests) ---

func current() -> Dictionary:
	return questions[index] if index < questions.size() else {}


# Picks choice i (0–3) for the current question. Returns whether it was
# right; ignored (false) once the question is answered.
func answer(i: int) -> bool:
	if finished or answered or i < 0 or i > 3 or index >= questions.size():
		return false
	answered = true
	var q := current()
	var right := i == int(q.answer_index)
	if right:
		correct += 1
	_paint_answers(i, int(q.answer_index))
	if feedback_label != null:
		feedback_label.text = "Đúng rồi! Giỏi lắm." if right else "Chưa đúng. Đáp án: %s" % str(q.choices[int(q.answer_index)])
		feedback_label.add_theme_color_override("font_color", Color(0.62, 0.9, 0.66) if right else Color(1.0, 0.66, 0.6))
	if next_button != null:
		next_button.visible = true
		next_button.text = "Câu tiếp theo" if index + 1 < questions.size() else "Xem kết quả"
	if is_inside_tree():
		_advance_id += 1
		var id := _advance_id
		get_tree().create_timer(ADVANCE_S, true).timeout.connect(func():
			if id == _advance_id:
				advance())
	return right


# Next question, or the results after the last; on the results, closes.
func advance() -> void:
	if finished:
		close()
		return
	if not answered:
		return
	_advance_id += 1
	index += 1
	answered = false
	if index >= questions.size():
		_finish()
	else:
		_show_question()


func _finish() -> void:
	finished = true
	if school != null and school.has_method("finish_lesson"):
		result = school.finish_lesson(correct)
	else:
		result = {"correct": correct, "xp": correct * 8, "xu": correct * 2, "vo": 0}
	_show_results()


# --- UI ---

func _glass_style(radius: int, colour: Color, px: int = 12, py: int = 8) -> StyleBoxFlat:
	return UiKit.glass(hud, radius, colour, px, py)


func _mk_label(text: String, size: int, colour: Color = INK, weight: int = 400) -> Label:
	return UiKit.label(hud, text, size, colour, weight)


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.015, 0.015, 0.22)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	# the panel sits low, leaving the board and the teacher in view above it
	var frame := VBoxContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.offset_bottom = -132
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(frame)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(spacer)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(620, 0)
	panel.add_theme_stylebox_override("panel", _glass_style(16, Color(0.04, 0.05, 0.05, 0.9), 26, 20))
	center.add_child(panel)
	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", 14)
	panel.add_child(main)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	main.add_child(header)
	var title := _mk_label("TIẾT HỌC · LỚP 3A", 13, ACCENT, 600)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	number_label = _mk_label("", 14, MUTED)
	header.add_child(number_label)

	body_box = VBoxContainer.new()
	body_box.add_theme_constant_override("separation", 14)
	main.add_child(body_box)
	var chip_row := HBoxContainer.new()
	body_box.add_child(chip_row)
	chip = PanelContainer.new()
	chip.add_theme_stylebox_override("panel", _glass_style(11, CHIP["Toán"], 12, 4))
	chip_row.add_child(chip)
	chip_label = _mk_label("", 13, INK, 600)
	chip.add_child(chip_label)
	question_label = _mk_label("", 22, INK, 500)
	question_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	question_label.custom_minimum_size = Vector2(560, 64)
	body_box.add_child(question_label)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	body_box.add_child(grid)
	for i in 4:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(274, 46)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 17)
		UiKit.skin(hud, b, 10)
		var n := i
		b.pressed.connect(func(): answer(n))
		grid.add_child(b)
		answer_buttons.append(b)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	body_box.add_child(foot)
	feedback_label = _mk_label("Chọn đáp án: bấm phím 1–4 hoặc nhấp chuột.", 15, MUTED)
	feedback_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(feedback_label)
	next_button = Button.new()
	next_button.focus_mode = Control.FOCUS_NONE
	next_button.custom_minimum_size = Vector2(130, 36)
	UiKit.skin(hud, next_button, 8)
	next_button.pressed.connect(advance)
	next_button.visible = false
	foot.add_child(next_button)

	result_box = VBoxContainer.new()
	result_box.add_theme_constant_override("separation", 12)
	result_box.alignment = BoxContainer.ALIGNMENT_CENTER
	result_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	result_box.visible = false
	main.add_child(result_box)


func _show_question() -> void:
	var q := current()
	if q.is_empty() or question_label == null:
		return
	number_label.text = "Câu %d/%d" % [index + 1, questions.size()]
	chip_label.text = str(q.subject)
	chip.add_theme_stylebox_override("panel", _glass_style(11, CHIP.get(str(q.subject), CHIP["Toán"]), 12, 4))
	question_label.text = str(q.q)
	for i in 4:
		var b: Button = answer_buttons[i]
		b.text = "  %d   %s" % [i + 1, str(q.choices[i])]
		b.disabled = false
		for st in ["normal", "hover", "pressed", "disabled"]:
			b.remove_theme_stylebox_override(st)
		b.remove_theme_color_override("font_disabled_color")
		UiKit.skin(hud, b, 10)
	feedback_label.text = "Chọn đáp án: bấm phím 1–4 hoặc nhấp chuột."
	feedback_label.add_theme_color_override("font_color", MUTED)
	next_button.visible = false


# Green on the right answer; red on the pick if it was wrong; the rest dim.
func _paint_answers(picked: int, right: int) -> void:
	for i in answer_buttons.size():
		var b: Button = answer_buttons[i]
		b.disabled = true
		var colour := Color(0.06, 0.07, 0.07, 0.55)
		if i == right:
			colour = GOOD
		elif i == picked:
			colour = BAD
		b.add_theme_stylebox_override("disabled", _glass_style(10, colour, 12, 8))
		b.add_theme_color_override("font_disabled_color", INK if (i == right or i == picked) else MUTED)


func _show_results() -> void:
	if result_box == null:
		return
	body_box.visible = false
	number_label.text = "Kết thúc tiết học"
	result_box.visible = true
	var n: int = int(result.get("correct", correct))
	if n == questions.size():
		var ten := _mk_label("Điểm 10!", 44, Color(1.0, 0.45, 0.35), 700)
		ten.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		result_box.add_child(ten)
	var score := _mk_label("Em trả lời đúng %d/%d câu" % [n, questions.size()], 22, INK, 500)
	score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_box.add_child(score)
	var reward := _mk_label("+%d KN   +%d xu" % [int(result.get("xp", 0)), int(result.get("xu", 0))], 20, ACCENT, 600)
	reward.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_box.add_child(reward)
	if n == questions.size():
		var gift := "Cô thưởng em 1 %s." % Items.name_of("vo") if int(result.get("vo", 0)) > 0 else "Cô định thưởng em 1 %s, nhưng túi đầy rồi." % Items.name_of("vo")
		var gift_label := _mk_label(gift, 16, INK)
		gift_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		result_box.add_child(gift_label)
	elif n >= 3:
		var ok := _mk_label("Khá lắm! Về nhà ôn bài thêm nhé.", 16, MUTED)
		ok.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		result_box.add_child(ok)
	else:
		var more := _mk_label("Cố gắng lên em, lần sau sẽ tốt hơn!", 16, MUTED)
		more.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		result_box.add_child(more)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	result_box.add_child(row)
	var stand := Button.new()
	stand.text = "Đứng dậy  (E)"
	stand.focus_mode = Control.FOCUS_NONE
	stand.custom_minimum_size = Vector2(170, 40)
	UiKit.skin(hud, stand, 8)
	stand.pressed.connect(close)
	row.add_child(stand)
