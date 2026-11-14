extends Control
# game/puzzle/ChuongDaScene.gd: the stone bells (plan 4b M4), a memory game. The
# bells ring in the puzzle's sequence, 0.6 s a note, then the player rings them
# back in the same order. A wrong bell is told, the sequence plays again and
# nothing is sent; a complete right sequence goes out. Each bell has its own
# colour and its own note (a soft synthesised bell: there is no bell sound in
# the audio manifest). Mouse: click a bell. Keyboard: 1-9 ring a bell, R plays
# the sequence again, Esc gives up.

const Ui = preload("res://game/puzzle/PuzzleUi.gd")

signal submitted(answer)
signal cancelled

const NOTE_SECONDS := 0.6
const LIT_SECONDS := 0.45   # of each note the bell glows this long
const LEAD_SECONDS := 0.6   # a short pause before the first note
const PRESS_LIT := 0.3
const BELL_SIZE := 92.0
# C major pentatonic over two octaves: any two bells sound different but agree
const NOTES := [261.63, 293.66, 329.63, 392.0, 440.0, 523.25, 587.33, 659.25, 783.99, 880.0, 1046.5, 1174.66]

static var _tones: Dictionary = {}

var _bells := 4
var _seq: Array = []
var _mode := "listen"
var _t := 0.0
var _last_note := -1
var _entered: Array = []
var _press_bell := -1
var _press_t := 0.0
var _buttons: Array = []
var _dots_row: Control
var _title: Label
var _msg: Label
var _players: Dictionary = {}
var _shown_lit := -2


func setup(puzzle: Dictionary) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_buttons = []
	_players = {}
	_bells = clampi(int(puzzle.get("bells", 4)), 2, 12)
	_seq = []
	for v in puzzle.get("sequence", []):
		_seq.append(int(v))
	_entered = []
	_build()
	for i in _bells:
		_tone(float(NOTES[i % NOTES.size()]))   # build the tones now, not at the first ring
	replay()


func _build() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	Ui.fit(self, box)
	_title = Ui.label("", 17, Ui.ACCENT, 600)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)

	var centre := CenterContainer.new()
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(centre)
	var grid := GridContainer.new()
	grid.columns = mini(_bells, 6)
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 16)
	centre.add_child(grid)
	for i in _bells:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(BELL_SIZE, BELL_SIZE)
		b.text = str(i + 1)
		b.add_theme_font_override("font", Ui.font(700))
		b.add_theme_font_size_override("font_size", 26)
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_disabled_color"]:
			b.add_theme_color_override(state, Color(0.05, 0.06, 0.06, 0.85))
		b.pressed.connect(func(): press(i))
		grid.add_child(b)
		_buttons.append(b)

	_dots_row = Control.new()
	_dots_row.custom_minimum_size = Vector2(0, 20)
	_dots_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dots_row.draw.connect(_draw_dots)
	box.add_child(_dots_row)

	_msg = Ui.label("", 16, Ui.INK)
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_msg)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 18)
	box.add_child(foot)
	var again := Ui.button("Nghe lại", Vector2(140, 42), 17)
	again.pressed.connect(replay)
	foot.add_child(again)
	var keys := Ui.label("Bấm chuông hoặc phím số 1-%d   R nghe lại" % mini(_bells, 9), 13, Ui.MUTED)
	keys.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(keys)
	_style_all(-1)
	_style_dots()


func bell_colour(i: int, lit: bool) -> Color:
	var h := float(i) / float(maxi(_bells, 1))
	return Color.from_hsv(h, 0.55 if lit else 0.42, 1.0 if lit else 0.62)


func _style_all(lit: int) -> void:
	_shown_lit = lit
	for i in _buttons.size():
		var is_lit := i == lit
		var col := bell_colour(i, is_lit)
		var style := StyleBoxFlat.new()
		style.bg_color = col
		style.set_corner_radius_all(int(BELL_SIZE * 0.5))
		style.anti_aliasing = true
		style.set_border_width_all(5 if is_lit else 2)
		style.border_color = Color(1, 1, 1, 0.95) if is_lit else Color(0, 0, 0, 0.35)
		if is_lit:
			style.shadow_color = Color(col.r, col.g, col.b, 0.75)
			style.shadow_size = 18
		else:
			style.shadow_color = Color(0, 0, 0, 0.3)
			style.shadow_size = 5
		for state in ["normal", "hover", "pressed", "disabled"]:
			var s: StyleBoxFlat = style
			if state == "hover" and not is_lit:
				s = style.duplicate()
				s.bg_color = bell_colour(i, false).lightened(0.15)
			(_buttons[i] as Button).add_theme_stylebox_override(state, s)
		(_buttons[i] as Button).add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _style_dots() -> void:
	if _dots_row != null:
		_dots_row.queue_redraw()


# One dot per note of the sequence; filled as the player gets them right.
func _draw_dots() -> void:
	var n := _seq.size()
	var gap := 24.0
	var x0 := _dots_row.size.x * 0.5 - gap * (n - 1) * 0.5
	for i in n:
		var c := Vector2(x0 + gap * i, 10.0)
		if i < _entered.size():
			_dots_row.draw_circle(c, 7.0, Ui.ACCENT)
		else:
			_dots_row.draw_circle(c, 7.0, Color(1, 1, 1, 0.08))
			_dots_row.draw_arc(c, 6.5, 0.0, TAU, 20, Color(1, 1, 1, 0.3), 1.5, true)


func mode() -> String:
	return _mode


func entered() -> Array:
	return _entered.duplicate()


func bell_count() -> int:
	return _buttons.size()


func note_seconds() -> float:
	return NOTE_SECONDS


func note_index() -> int:
	return _last_note


# The bell glowing now (from the sequence or from a press), -1 for none.
func lit_bell() -> int:
	if _press_t > 0.0:
		return _press_bell
	if _mode == "listen":
		var k := floori((_t - LEAD_SECONDS) / NOTE_SECONDS)
		if _t >= LEAD_SECONDS and k >= 0 and k < _seq.size() and fmod(_t - LEAD_SECONDS, NOTE_SECONDS) < LIT_SECONDS:
			return int(_seq[k])
	return -1


func replay() -> void:
	_mode = "listen"
	_t = 0.0
	_last_note = -1
	_entered = []
	_press_t = 0.0
	if _title != null:
		_title.text = "Nghe chuông đá…"
		_title.add_theme_color_override("font_color", Ui.ACCENT)
		_msg.text = "Nhớ thứ tự các chuông."
		_msg.add_theme_color_override("font_color", Ui.MUTED)
		_style_dots()


func skip_listen() -> void:
	_mode = "repeat"
	_last_note = -1
	_t = 0.0
	_press_t = 0.0
	_show_repeat()


func _show_repeat() -> void:
	if _title != null:
		_title.text = "Đến lượt em: bấm lại đúng thứ tự"
		_msg.text = ""


func _process(delta: float) -> void:
	advance(delta)


func advance(delta: float) -> void:
	_press_t = maxf(_press_t - delta, 0.0)
	if _mode == "listen":
		var before := _t
		_t += delta
		for k in _seq.size():
			var start := LEAD_SECONDS + NOTE_SECONDS * k
			if before < start and _t >= start:
				_last_note = k
				_ring(int(_seq[k]))
		if _t >= LEAD_SECONDS + NOTE_SECONDS * _seq.size():
			_mode = "repeat"
			_show_repeat()
	var lit := lit_bell()
	if lit != _shown_lit:
		_style_all(lit)


func press(i: int) -> void:
	if _mode != "repeat" or i < 0 or i >= _bells or _entered.size() >= _seq.size():
		return
	_press_bell = i
	_press_t = PRESS_LIT
	_style_all(i)
	_ring(i)
	if i == int(_seq[_entered.size()]):
		_entered.append(i)
		_style_dots()
		if _entered.size() == _seq.size():
			_mode = "done"
			_title.text = "Đúng cả rồi!"
			_msg.text = ""
			submitted.emit(_entered.duplicate())
	else:
		replay()
		_msg.text = "Sai nốt rồi! Nghe lại nhé."
		_msg.add_theme_color_override("font_color", Ui.BAD)


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and handle_event(event):
		get_viewport().set_input_as_handled()


func handle_event(event: InputEvent) -> bool:
	if Ui.is_key(event, KEY_ESCAPE):
		cancelled.emit()
		return true
	if Ui.is_key(event, KEY_R):
		replay()
		return true
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var k := event as InputEventKey
		var code: int = k.keycode if k.keycode != KEY_NONE else k.physical_keycode
		if code >= KEY_1 and code <= KEY_9:
			if code - KEY_1 < _bells:
				press(code - KEY_1)
			return true
	return false


# Test aid: skips the listening and rings the sequence back through press().
func demo_answer(solution) -> void:
	skip_listen()
	for i in solution:
		press(int(i))


# --- sound ---

func _ring(i: int) -> void:
	if not is_inside_tree():
		return
	var p: AudioStreamPlayer = _players.get(i)
	if p == null:
		p = AudioStreamPlayer.new()
		p.stream = _tone(float(NOTES[i % NOTES.size()]))
		p.volume_db = -8.0
		if AudioServer.get_bus_index("SFX") >= 0:
			p.bus = "SFX"
		add_child(p)
		_players[i] = p
	p.play()


static func _tone(freq: float) -> AudioStreamWAV:
	if _tones.has(freq):
		return _tones[freq]
	var rate := 22050
	var count := int(rate * 1.2)
	var data := PackedByteArray()
	data.resize(count * 2)
	for n in count:
		var t := float(n) / rate
		var env := exp(-t * 3.4) * minf(t * 250.0, 1.0)
		var v := sin(TAU * freq * t) * 0.7 \
			+ sin(TAU * freq * 2.0 * t) * 0.18 * exp(-t * 5.0) \
			+ sin(TAU * freq * 2.76 * t) * 0.12 * exp(-t * 9.0)
		data.encode_s16(n * 2, int(clampf(v * env * 0.6, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	_tones[freq] = wav
	return wav
