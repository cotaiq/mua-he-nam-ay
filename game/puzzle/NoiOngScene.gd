extends Control
# game/puzzle/NoiOngScene.gd: the rotating pipes (plan 4b M4). A square grid of
# pipe pieces drawn with _draw; a click turns a piece a quarter turn clockwise
# (N -> E, the same turn as core/puzzles/NoiOng.gd), a right click the other
# way. Water (teal) runs live from the source on the west edge through every
# piece that connects to it; when it reaches the outlet on the east edge the
# valve is ready and "Mở van" sends the turn counts. The ports of a piece and
# the water (wet_depths / wet_cells) come from NoiOng.gd itself; the scene only
# animates the fill.
# Keyboard: arrows move the cursor, Space or R turns, Enter opens the valve.

const Ui = preload("res://game/puzzle/PuzzleUi.gd")
const Rules = preload("res://game/core/puzzles/NoiOng.gd")

signal submitted(answer)
signal cancelled

const PAD_X := 76.0
const PAD_Y := 14.0
const SPIN_TIME := 0.16
const FILL_STEP := 0.05   # seconds between one piece filling and the next

var _n := 4
var _src := 0
var _dst := 0
var _grid: Array = []
var _turns: Array = []
var _masks: Array = []
var _depth: Dictionary = {}       # cell index -> water depth (steps from the source)
var _connected := false
var _alpha: Array = []            # drawn water level per cell, 0..1
var _spin: Array = []             # turn animation left per cell, -1..1
var _fill_clock := 0.0
var _cursor := 0
var _hover := -1
var _show_cursor := false
var _cell := 72.0
var _canvas: Control
var _msg: Label
var _valve: Button
var _clock := 0.0


func setup(puzzle: Dictionary) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_n = clampi(int(puzzle.get("size", 4)), Rules.MIN_SIZE, Rules.MAX_SIZE)
	_src = int(puzzle.get("src", 0))
	_dst = int(puzzle.get("dst", 0))
	_grid = []
	for cell in puzzle.get("grid", []):
		_grid.append({"shape": str(cell.get("shape", "-")), "rot": int(cell.get("rot", 0))})
	while _grid.size() < _n * _n:
		_grid.append({"shape": "-", "rot": 0})
	_turns = []
	_alpha = []
	_spin = []
	for i in _n * _n:
		_turns.append(0)
		_alpha.append(0.0)
		_spin.append(0.0)
	_cell = clampf(floorf(384.0 / _n), 56.0, 80.0)
	_cursor = 0
	_hover = -1
	_show_cursor = false
	_fill_clock = 0.0
	_build()
	_recompute()
	# the water already there at the start is drawn full (no fill-in at the opening)
	for idx in _depth:
		_alpha[idx] = 1.0


func _build() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	Ui.fit(self, row)
	_canvas = Control.new()
	_canvas.custom_minimum_size = Vector2(_cell * _n + PAD_X * 2.0, _cell * _n + PAD_Y * 2.0)
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.draw.connect(_draw_grid)
	_canvas.gui_input.connect(_canvas_input)
	_canvas.mouse_exited.connect(func(): _hover = -1)
	row.add_child(_canvas)

	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 12)
	side.custom_minimum_size = Vector2(214, 0)
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(side)
	var head := Ui.label("Xoay ống cho nước chảy từ nguồn tới van", 17, Ui.ACCENT, 600)
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.custom_minimum_size = Vector2(214, 0)
	side.add_child(head)
	var how := Ui.label("Bấm vào ống để xoay theo chiều kim đồng hồ, chuột phải xoay ngược lại.", 14, Ui.MUTED)
	how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	how.custom_minimum_size = Vector2(214, 0)
	side.add_child(how)
	_msg = Ui.label("", 15, Ui.INK)
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg.custom_minimum_size = Vector2(214, 44)
	side.add_child(_msg)
	_valve = Ui.button("Mở van", Vector2(214, 46), 18)
	_valve.pressed.connect(open_valve)
	side.add_child(_valve)
	side.add_child(Ui.label("↑↓←→ chọn ô, Space xoay", 13, Ui.MUTED))
	side.add_child(Ui.label("Enter mở van", 13, Ui.MUTED))


# --- rules (all from NoiOng.gd) ---

func _recompute() -> void:
	_masks = Rules._masks(_grid, _turns)
	_connected = Rules._flows(_masks, _n, _src, _dst)
	_depth = Rules.wet_depths(_masks, _n, _src)
	_fill_clock = 0.0
	if _msg != null:
		if _connected:
			_msg.text = "Nước đã tới van! Bấm \"Mở van\"."
			_msg.add_theme_color_override("font_color", Ui.WATER)
		else:
			_msg.text = "Nước chưa tới van."
			_msg.add_theme_color_override("font_color", Ui.MUTED)


func connected() -> bool:
	return _connected


func is_wet(row: int, col: int) -> bool:
	return _depth.has(row * _n + col)


func mask_at(i: int) -> int:
	return int(_masks[i])


func turns_now() -> Array:
	return _turns.duplicate()


func masks_now() -> Array:
	return _masks.duplicate()


func cursor() -> int:
	return _cursor


# --- input ---

func click_cell(i: int, button: int = MOUSE_BUTTON_LEFT) -> void:
	if i < 0 or i >= _n * _n:
		return
	_cursor = i
	_show_cursor = true
	if button == MOUSE_BUTTON_RIGHT:
		_turns[i] = (int(_turns[i]) + 3) % 4
		_spin[i] = -1.0
	else:
		_turns[i] = (int(_turns[i]) + 1) % 4
		_spin[i] = 1.0
	_recompute()


func open_valve() -> void:
	if not _connected:
		_msg.text = "Nước chưa tới van, xoay thêm ống nhé."
		_msg.add_theme_color_override("font_color", Ui.BAD)
		return
	submitted.emit(_turns.duplicate())


func _cell_at(p: Vector2) -> int:
	var x := int(floorf((p.x - PAD_X) / _cell))
	var y := int(floorf((p.y - PAD_Y) / _cell))
	if x < 0 or x >= _n or y < 0 or y >= _n:
		return -1
	return y * _n + x


func _canvas_input(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion:
		_hover = _cell_at((ev as InputEventMouseMotion).position)
	elif ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
		var b := ev as InputEventMouseButton
		if b.button_index == MOUSE_BUTTON_LEFT or b.button_index == MOUSE_BUTTON_RIGHT:
			click_cell(_cell_at(b.position), b.button_index)


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and handle_event(event):
		get_viewport().set_input_as_handled()


@warning_ignore("integer_division")
func handle_event(event: InputEvent) -> bool:
	if Ui.is_key(event, KEY_ESCAPE):
		cancelled.emit()
		return true
	if Ui.is_key(event, KEY_ENTER) or Ui.is_key(event, KEY_KP_ENTER):
		open_valve()
		return true
	if Ui.is_key(event, KEY_SPACE) or Ui.is_key(event, KEY_R):
		click_cell(_cursor, MOUSE_BUTTON_LEFT)
		return true
	var row := _cursor / _n
	var col := _cursor % _n
	if Ui.is_key(event, KEY_LEFT):
		col = maxi(col - 1, 0)
	elif Ui.is_key(event, KEY_RIGHT):
		col = mini(col + 1, _n - 1)
	elif Ui.is_key(event, KEY_UP):
		row = maxi(row - 1, 0)
	elif Ui.is_key(event, KEY_DOWN):
		row = mini(row + 1, _n - 1)
	else:
		return false
	_cursor = row * _n + col
	_show_cursor = true
	return true


# Test aid: clicks each piece its solution count of times, then opens the valve.
func demo_answer(solution) -> void:
	for i in _n * _n:
		for k in int(solution[i]):
			click_cell(i, MOUSE_BUTTON_LEFT)
	open_valve()


# --- drawing ---

func _process(delta: float) -> void:
	advance(delta)


func advance(delta: float) -> void:
	_clock += delta
	_fill_clock += delta
	for i in _n * _n:
		if float(_spin[i]) != 0.0:
			_spin[i] = move_toward(float(_spin[i]), 0.0, delta / SPIN_TIME)
		if _depth.has(i):
			if _fill_clock >= float(_depth[i]) * FILL_STEP:
				_alpha[i] = minf(float(_alpha[i]) + delta * 7.0, 1.0)
		else:
			_alpha[i] = maxf(float(_alpha[i]) - delta * 6.0, 0.0)
	if _canvas != null:
		_canvas.queue_redraw()


@warning_ignore("integer_division")
func _cell_rect(i: int) -> Rect2:
	return Rect2(PAD_X + float(i % _n) * _cell, PAD_Y + float(i / _n) * _cell, _cell, _cell)


func _draw_pipe(c: Control, mask: int, half: float, width: float, colour: Color, hub: bool) -> void:
	# ports run from the middle of the piece to the middle of each edge (the origin is the centre)
	for b in [Rules.N, Rules.E, Rules.S, Rules.W]:
		if mask & b:
			var d := Vector2(Rules._step(b).y, Rules._step(b).x)   # (col step, row step) = (x, y)
			c.draw_line(Vector2.ZERO, d * half, colour, width, true)
	if hub:
		c.draw_circle(Vector2.ZERO, width * 0.5, colour)


func _draw_grid() -> void:
	var c := _canvas
	var font := Ui.font(600)
	var half := _cell * 0.5
	var pipe_w := _cell * 0.26
	# the source and the outlet stubs
	var sy := PAD_Y + (float(_src) + 0.5) * _cell
	var dy := PAD_Y + (float(_dst) + 0.5) * _cell
	var right := PAD_X + _cell * _n
	c.draw_line(Vector2(PAD_X - 34.0, sy), Vector2(PAD_X, sy), Color(0.03, 0.04, 0.04), pipe_w + 4.0, true)
	c.draw_line(Vector2(PAD_X - 34.0, sy), Vector2(PAD_X, sy), Ui.WATER, pipe_w * 0.56, true)
	c.draw_string(font, Vector2(6.0, sy - pipe_w * 0.6 - 8.0), "Nguồn", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Ui.WATER)
	c.draw_line(Vector2(right, dy), Vector2(right + 30.0, dy), Color(0.03, 0.04, 0.04), pipe_w + 4.0, true)
	c.draw_line(Vector2(right, dy), Vector2(right + 30.0, dy), Ui.WATER if _connected else Ui.PIPE, pipe_w * 0.56, true)
	var valve := Vector2(right + 40.0, dy)
	var valve_col := Ui.WATER if _connected else Color(0.55, 0.57, 0.55)
	c.draw_circle(valve, 13.0, Color(0.03, 0.04, 0.04))
	c.draw_arc(valve, 11.0, 0.0, TAU, 28, valve_col, 3.0, true)
	c.draw_line(valve + Vector2(-9, 0), valve + Vector2(9, 0), valve_col, 3.0)
	c.draw_line(valve + Vector2(0, -9), valve + Vector2(0, 9), valve_col, 3.0)
	c.draw_string(font, Vector2(right + 20.0, dy - 22.0), "Van", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, valve_col)

	for i in _n * _n:
		var tile := _cell_rect(i).grow(-0.5)
		c.draw_rect(tile, Ui.TILE)
		c.draw_rect(tile, Ui.TILE_EDGE, false, 1.0)
	# the pipes over all the tiles, so a pipe end meets its neighbour's across the seam
	for i in _n * _n:
		var r := _cell_rect(i)
		var mask: int = _masks[i]
		var spin: float = _spin[i]
		c.draw_set_transform(r.get_center(), -spin * PI * 0.5, Vector2.ONE)
		if str(_grid[i].shape) == "-":
			c.draw_circle(Vector2(-4, 3), _cell * 0.2, Color(0.16, 0.17, 0.17))
			c.draw_circle(Vector2(6, -6), _cell * 0.15, Color(0.2, 0.21, 0.21))
			c.draw_circle(Vector2(6, 8), _cell * 0.1, Color(0.13, 0.14, 0.14))
		else:
			_draw_pipe(c, mask, half, pipe_w + 4.0, Color(0.02, 0.03, 0.03), true)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for i in _n * _n:
		var r := _cell_rect(i)
		var mask: int = _masks[i]
		var spin: float = _spin[i]
		c.draw_set_transform(r.get_center(), -spin * PI * 0.5, Vector2.ONE)
		if str(_grid[i].shape) != "-":
			_draw_pipe(c, mask, half + 1.0, pipe_w, Ui.PIPE, true)
			var a: float = _alpha[i]
			if a > 0.01:
				_draw_pipe(c, mask, half + 1.0, pipe_w * 0.56, Color(Ui.WATER.r, Ui.WATER.g, Ui.WATER.b, a), true)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for i in _n * _n:
		var tile := _cell_rect(i).grow(-0.5)
		if i == _hover:
			c.draw_rect(tile, Color(1, 1, 1, 0.08))
		if i == _cursor and _show_cursor:
			c.draw_rect(tile.grow(-1.0), Ui.ACCENT, false, 2.0)
