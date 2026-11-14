extends Control
# game/puzzle/CanhNhipScene.gd: the timing lock-pick (plan 4b M4). A needle runs
# back and forth over a bar at `speed` (bar lengths per second); for each pin
# the player stops it inside the gold band (mark +- window). A miss shakes the
# bar and the pin is tried again (nothing is sent); when every pin is set the
# stop positions go out. Space / Enter / a click on the bar stops the needle,
# Esc gives up.

const Ui = preload("res://game/puzzle/PuzzleUi.gd")

signal submitted(answer)
signal cancelled

const BAR_W := 640.0
const BAR_H := 112.0
const TRACK_X := 20.0
const TRACK_W := 600.0
const TRACK_Y := 58.0
const TRACK_H := 34.0
const SHAKE_TIME := 0.4
const OK_FLASH := 0.3

var _pins := 3
var _speed := 0.6
var _window := 0.16
var _marks: Array = []
var _pos := 0.0
var _dir := 1.0
var _idx := 0
var _stops: Array = []
var _shake := 0.0
var _flash := 0.0
var _finished := false
var _bar: Control
var _msg: Label
var _clock := 0.0


func setup(puzzle: Dictionary) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_pins = int(puzzle.get("pins", 3))
	_speed = float(puzzle.get("speed", 0.6))
	_window = float(puzzle.get("window", 0.16))
	_marks = []
	for m in puzzle.get("marks", []):
		_marks.append(float(m))
	_pos = 0.0
	_dir = 1.0
	_idx = 0
	_stops = []
	_shake = 0.0
	_flash = 0.0
	_finished = false
	_build()


func _build() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	Ui.fit(self, box)
	var head := Ui.label("Dừng kim trong vạch vàng để bật từng chốt", 17, Ui.ACCENT, 600)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	_bar = Control.new()
	_bar.custom_minimum_size = Vector2(BAR_W, BAR_H)
	_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_bar.draw.connect(_draw_bar)
	_bar.gui_input.connect(_bar_input)
	box.add_child(_bar)
	_msg = Ui.label(_pin_text(), 16, Ui.INK)
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_msg)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 18)
	box.add_child(foot)
	var go := Ui.button("Dừng kim", Vector2(140, 42), 17)
	go.pressed.connect(stop)
	foot.add_child(go)
	var keys := Ui.label("Space / Enter / bấm vào thanh để dừng", 13, Ui.MUTED)
	keys.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(keys)


func _pin_text() -> String:
	if _finished:
		return "Mở được rồi!"
	return "Chốt %d / %d" % [mini(_idx + 1, _pins), _pins]


func _process(delta: float) -> void:
	advance(delta)
	if _bar != null:
		_bar.queue_redraw()


func advance(delta: float) -> void:
	_clock += delta
	_shake = maxf(_shake - delta, 0.0)
	_flash = maxf(_flash - delta, 0.0)
	if _finished:
		return
	_pos += _dir * _speed * delta
	# bounce off both ends (a long frame can bounce more than once)
	for i in 4:
		if _pos > 1.0:
			_pos = 2.0 - _pos
			_dir = -1.0
		elif _pos < 0.0:
			_pos = -_pos
			_dir = 1.0
		else:
			break
	_pos = clampf(_pos, 0.0, 1.0)


func stop() -> void:
	if _finished or _idx >= _marks.size():
		return
	if absf(_pos - float(_marks[_idx])) <= _window:
		_stops.append(_pos)
		_idx += 1
		_flash = OK_FLASH
		if _idx >= _pins or _idx >= _marks.size():
			_finished = true
			_msg.text = _pin_text()
			submitted.emit(_stops.duplicate())
		else:
			_msg.text = _pin_text()
			_msg.add_theme_color_override("font_color", Ui.GOOD)
	else:
		_shake = SHAKE_TIME
		_msg.text = "Trượt rồi! Thử lại chốt %d." % (_idx + 1)
		_msg.add_theme_color_override("font_color", Ui.BAD)


func needle() -> float:
	return _pos


func set_needle(p: float) -> void:
	_pos = clampf(p, 0.0, 1.0)


func pin_index() -> int:
	return _idx


func stops() -> Array:
	return _stops.duplicate()


func shake_time() -> float:
	return _shake


func _bar_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed \
			and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		stop()


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and handle_event(event):
		get_viewport().set_input_as_handled()


func handle_event(event: InputEvent) -> bool:
	if Ui.is_key(event, KEY_SPACE) or Ui.is_key(event, KEY_ENTER) or Ui.is_key(event, KEY_KP_ENTER):
		stop()
		return true
	if Ui.is_key(event, KEY_ESCAPE):
		cancelled.emit()
		return true
	return false


# Test aid: sets the needle on each target and stops it, as the player would.
func demo_answer(solution) -> void:
	for t in solution:
		set_needle(float(t))
		stop()


# --- drawing ---

func _x_of(p: float) -> float:
	return TRACK_X + p * TRACK_W


func _draw_bar() -> void:
	var b := _bar
	var font := Ui.font(600)
	var shake_x := sin(_clock * 70.0) * 9.0 * (_shake / SHAKE_TIME) if _shake > 0.0 else 0.0
	# pins row
	var gap := 44.0
	var x0 := BAR_W * 0.5 - gap * (_pins - 1) * 0.5
	for k in _pins:
		var c := Vector2(x0 + gap * k, 22.0)
		var done := k < _idx
		var now := k == _idx and not _finished
		var col := Ui.GOOD if done else (Ui.ACCENT if now else Color(1, 1, 1, 0.18))
		b.draw_circle(c, 14.0, Color(col.r, col.g, col.b, 0.22))
		b.draw_arc(c, 14.0, 0.0, TAU, 32, col, 2.0, true)
		var txt := str(k + 1)
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		b.draw_string(font, c + Vector2(-w * 0.5, 5.5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Ui.INK if (done or now) else Ui.MUTED)
	b.draw_set_transform(Vector2(shake_x, 0.0))
	# track
	var track := Rect2(TRACK_X, TRACK_Y, TRACK_W, TRACK_H)
	b.draw_rect(track.grow(6.0), Color(0.02, 0.025, 0.025, 0.85))
	var edge := Ui.BAD if _shake > 0.0 else Color(1, 1, 1, 0.22)
	b.draw_rect(track.grow(6.0), edge, false, 2.0)
	b.draw_rect(track, Color(0.1, 0.12, 0.12, 1.0))
	# ticks
	for i in 21:
		var tx := _x_of(float(i) / 20.0)
		b.draw_line(Vector2(tx, TRACK_Y + TRACK_H), Vector2(tx, TRACK_Y + TRACK_H + (8.0 if i % 5 == 0 else 4.0)), Color(1, 1, 1, 0.25), 1.0)
	# stops already set
	for i in _stops.size():
		var sx := _x_of(float(_stops[i]))
		b.draw_rect(Rect2(sx - 3.0, TRACK_Y, 6.0, TRACK_H), Color(Ui.GOOD.r, Ui.GOOD.g, Ui.GOOD.b, 0.75))
	# the gold band of the current pin
	if not _finished and _idx < _marks.size():
		var m := float(_marks[_idx])
		var gold := Color(0.96, 0.8, 0.32)
		var lo := _x_of(maxf(m - _window, 0.0))
		var hi := _x_of(minf(m + _window, 1.0))
		b.draw_rect(Rect2(lo, TRACK_Y, hi - lo, TRACK_H), Color(gold.r, gold.g, gold.b, 0.32))
		b.draw_rect(Rect2(lo, TRACK_Y, hi - lo, TRACK_H), gold, false, 2.0)
		b.draw_line(Vector2(_x_of(m), TRACK_Y - 2.0), Vector2(_x_of(m), TRACK_Y + TRACK_H + 2.0), gold, 3.0)
	# the needle
	var nx := _x_of(_pos)
	var lit := Color(0.75, 1.0, 0.8) if _flash > 0.0 else Ui.INK
	b.draw_line(Vector2(nx, TRACK_Y - 12.0), Vector2(nx, TRACK_Y + TRACK_H + 12.0), lit, 3.0, true)
	b.draw_colored_polygon(PackedVector2Array([Vector2(nx - 9.0, TRACK_Y - 24.0), Vector2(nx + 9.0, TRACK_Y - 24.0), Vector2(nx, TRACK_Y - 9.0)]), lit)
	b.draw_set_transform(Vector2.ZERO)
