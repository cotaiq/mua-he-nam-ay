extends Control
# game/life/activities/paintball/PaintballPanel.gd — the referee's panel at
# the Sân súng sơn: how hard the blue team plays (Dễ / Vừa / Khó) and the
# three modes with their rule line and the player's record; "Vào trận" starts
# one (PaintballArena.start) and closes the panel. Smoked glass like the shop
# panel; pauses the tree while open, Esc or "Đóng" closes it.

signal closed

const PaintballRules = preload("res://game/core/PaintballRules.gd")
const UiKit = preload("res://game/life/UiKit.gd")
const INK := Color(0.96, 0.97, 0.95)
const MUTED := Color(0.96, 0.97, 0.95, 0.62)
const ACCENT := Color(0.93, 0.8, 0.55)
const DIFFS := ["de", "vua", "kho"]

var game: Node
var arena
var hud
var diff := "vua"
var _diff_buttons := {}


func open(g: Node, a) -> void:
	game = g
	arena = a
	hud = game.get_node_or_null("HUD") if game != null else null
	diff = str(arena.diff_id) if arena != null else "vua"
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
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


func pick(m: String) -> void:
	close()
	if arena != null:
		arena.start(m, diff)


func set_diff(d: String) -> void:
	diff = d
	for k in _diff_buttons:
		(_diff_buttons[k] as Button).modulate = Color(1, 1, 1) if k == d else Color(1, 1, 1, 0.45)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _build() -> void:
	var t := PaintballRules.table()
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
	panel.custom_minimum_size = Vector2(600, 0)
	panel.add_theme_stylebox_override("panel", UiKit.glass(hud, 16, Color(0.04, 0.05, 0.05, 0.9), 22, 18))
	center.add_child(panel)
	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", 10)
	panel.add_child(main)
	var header := HBoxContainer.new()
	main.add_child(header)
	var title := UiKit.label(hud, "Sân súng sơn", 20, INK, 600)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "Đóng"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(72, 34)
	UiKit.skin(hud, close_btn, 8)
	close_btn.pressed.connect(close)
	header.add_child(close_btn)
	main.add_child(UiKit.label(hud, "Đội Đỏ giữ đồn đất và chòi canh: bạn, Cu Tí, Cái Hoa, Thằng Tèo.\nĐội Xanh giữ dinh thự: năm bạn trong làng.\nTrúng một phát sơn là bị loại. Chuột phải ngắm, chuột trái bắn, R nạp đạn ở trại.", 13, MUTED))
	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 8)
	main.add_child(diff_row)
	diff_row.add_child(UiKit.label(hud, "Đội Xanh chơi:", 14, INK))
	for d in DIFFS:
		var b := Button.new()
		b.text = str(t.get("difficulty", {}).get(d, {}).get("name", d))
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(72, 32)
		UiKit.skin(hud, b, 8)
		b.pressed.connect(set_diff.bind(d))
		diff_row.add_child(b)
		_diff_buttons[d] = b
	set_diff(diff)
	var rec: Dictionary = arena.records() if arena != null else {}
	for m in PaintballRules.MODES:
		var md: Dictionary = t.get("modes", {}).get(m, {})
		var r: Dictionary = rec.get(m, {})
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		main.add_child(row)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(col)
		col.add_child(UiKit.label(hud, str(md.get("name", m)), 17, INK, 600))
		col.add_child(UiKit.label(hud, str(md.get("how", "")), 13, MUTED))
		col.add_child(UiKit.label(hud, "Đã thắng %d trận · bắn trúng nhiều nhất %d phát" % [int(r.get("wins", 0)), int(r.get("best_hits", 0))], 13, ACCENT))
		var go := Button.new()
		go.text = "Vào trận"
		go.focus_mode = Control.FOCUS_NONE
		go.custom_minimum_size = Vector2(96, 38)
		UiKit.skin(hud, go, 8)
		go.pressed.connect(pick.bind(m))
		row.add_child(go)
