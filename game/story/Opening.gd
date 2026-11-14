extends CanvasLayer
# game/story/Opening.gd (plan 6, S4): the opening of a new game.
#
#   intro   a black screen; the grown-up narrator's lines, italic, one at a time
#           (spec §8: "Mùa hè năm ấy, tôi mười tuổi…"). Space / Enter / E / a click
#           bring the next line, Esc skips them all.
#   create  CharacterCreate: a name, boy or girl, a preview of the child.
#   wake    the black lifts, the player model takes the chosen gender, the game is
#           saved (so the next start skips all of this), and Mẹ calls the child
#           up through the shared Dialogue ("{player} ơi, dậy đi con ...").
#   done    the child is free; the intro quest nm_1 (plan 3) is already running.
#
# One Node added to the game by SceneRebuilder._maybe_opening; it frees itself at
# the end. Nothing here grants anything: the profile goes through the service
# (profile_set). Movement stays locked from the first line until Mẹ's dialogue
# takes over the lock. All words are data (assets/data/opening.json).
#
# Who runs it: Opening.wanted(). Only a new game (no name in the profile), only
# when the game was started as the project's main scene (never under --script: the
# tools and VerifyGame), never headless, never with --fresh unless --opening is also
# given; --opening forces it anywhere (captures); --no-opening always wins.

const CharacterCreate = preload("res://game/story/CharacterCreate.gd")
const Dialogue = preload("res://game/story/Dialogue.gd")
const DataStore = preload("res://game/core/DataStore.gd")

signal finished

const LAYER := 90
const BACKDROP := Color(0.015, 0.017, 0.022)
const INK := Color(0.93, 0.89, 0.8)
const FADE_IN := 1.1
const FADE_OUT := 0.8
const GAP := 0.35
const HOLD_MIN := 2.0
const HOLD_PER_CHAR := 0.05
const REVEAL := 1.2 # s the black takes to lift on Mẹ's line
const FONT_NAMES := ["Segoe UI", "Inter", "Roboto", "Noto Sans", "Arial"]

var game = null

var _phase := "idle"
var _root: Control
var _back: ColorRect
var _text: Label
var _hint: Label
var _create = null
var _dialogue = null
var _owns_lock := false

var _lines: Array = []
var _i := 0
var _line_t := 0.0
var _line_hold := 0.0
var _skip_all := false
var _wait_left := 0.0
var _waiting := false

signal _intro_done
signal _waited


# ------------------------------------------------------------ who runs it

static func wanted(saved_name: String, args: PackedStringArray, is_main := true, headless := false, engine_args := PackedStringArray()) -> bool:
	if "--no-opening" in args:
		return false
	if saved_name.strip_edges() != "":
		return false
	if "--opening" in args:
		return true
	if "--fresh" in args:
		return false
	# a tool script (VerifyGame, tools/*.gd, the MCP wrapper) is started with --script and
	# sets itself as current_scene, so neither is_main nor the save protects it
	if "--script" in engine_args:
		return false
	return is_main and not headless


static func lines() -> Array:
	var out: Array = []
	for l in DataStore.table("opening").get("lines", []):
		if str(l).strip_edges() != "":
			out.append(str(l))
	return out


# ------------------------------------------------------------ lifecycle

func setup(g) -> Node:
	game = g
	name = "Opening"
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	return self


func _ready() -> void:
	if _root == null:
		_build()


func _build() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	_back = ColorRect.new()
	_back.color = BACKDROP
	_back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_back)
	var f := SystemFont.new()
	f.font_names = PackedStringArray(FONT_NAMES)
	f.font_italic = true
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	_text = Label.new()
	_text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_text.offset_left = 160.0
	_text.offset_right = -160.0
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text.add_theme_font_override("font", f)
	_text.add_theme_font_size_override("font_size", 34)
	_text.add_theme_color_override("font_color", INK)
	_text.add_theme_constant_override("line_spacing", 8)
	_text.modulate.a = 0.0
	_root.add_child(_text)
	_hint = Label.new()
	_hint.text = str(DataStore.table("opening").get("skip_hint", ""))
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_hint.offset_top = -56.0
	_hint.offset_bottom = -20.0
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.add_theme_font_size_override("font_size", 14)
	_hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.3))
	_root.add_child(_hint)


func phase() -> String:
	return _phase


func creation():
	return _create


func dialogue():
	return _dialogue


# Starts the opening. Not a coroutine to its caller: the work goes on by itself
# (ticks from _process, and the awaits inside).
func run() -> void:
	var main := _main
	main.call()


func _main() -> void:
	if _root == null:
		_build()
	_lock()
	_phase = "intro"
	_lines = lines()
	_i = -1
	_skip_all = false
	_next_line()
	if _phase == "intro" and _i < _lines.size():
		await _intro_done
	_hint.visible = false
	_text.modulate.a = 0.0
	if is_queued_for_deletion():
		return
	_phase = "create"
	_create = CharacterCreate.new().setup(game)
	_root.add_child(_create)
	var picked = await _create.done
	var chosen: String = str(picked[1]) if picked is Array and picked.size() > 1 else "boy"
	if game != null and is_instance_valid(game):
		if game.has_method("apply_player_gender"):
			game.apply_player_gender(chosen)
		if game.has_method("save_now"):
			game.save_now() # the name is in the profile: the next start skips the opening
	_create.mouse_filter = Control.MOUSE_FILTER_IGNORE
	await _wait(0.5)
	_phase = "reveal"
	await _reveal()
	_root.visible = false
	_unlock() # Dialogue takes its own hold in the same frame, so the child never moves in between
	_phase = "wake"
	_dialogue = Dialogue.new()
	add_child(_dialogue)
	_dialogue.setup(game)
	await _dialogue.play(DataStore.table("opening").get("wake", []), {})
	for i in 4: # the closing press must not reach the world (Dialogue holds the lock 2 frames)
		await Engine.get_main_loop().process_frame
	_phase = "done"
	finished.emit()
	queue_free()


# ------------------------------------------------------------ the narration

func _next_line() -> void:
	_i += 1
	if _i >= _lines.size() or _skip_all:
		_intro_done.emit()
		return
	_text.text = str(_lines[_i])
	_line_t = 0.0
	_line_hold = maxf(HOLD_MIN, HOLD_PER_CHAR * float(_text.text.length()))


func _line_length() -> float:
	return FADE_IN + _line_hold + FADE_OUT + GAP


# Space / Enter / E / a click: the line in view fades out now, then the next.
func press() -> void:
	if _phase != "intro" or _i < 0 or _i >= _lines.size():
		return
	var out_at := FADE_IN + _line_hold
	if _line_t < out_at:
		_line_t = out_at


# Esc: no more narration, straight to the creation screen.
func skip_intro() -> void:
	if _phase == "intro":
		_skip_all = true


func tick(delta: float) -> void:
	if _phase == "intro" and _i >= 0:
		if _skip_all or _i >= _lines.size():
			_text.modulate.a = 0.0
			_i = _lines.size()
			_intro_done.emit()
			return
		_line_t += delta
		var a := 1.0
		if _line_t < FADE_IN:
			a = _line_t / FADE_IN
		elif _line_t > FADE_IN + _line_hold:
			a = 1.0 - (_line_t - FADE_IN - _line_hold) / FADE_OUT
		_text.modulate.a = clampf(a, 0.0, 1.0)
		if _line_t >= _line_length():
			_next_line()
	if _waiting:
		_wait_left -= delta
		if _wait_left <= 0.0:
			_waiting = false
			_waited.emit()
	if _phase == "reveal":
		_fade = maxf(0.0, _fade - delta / REVEAL)
		_root.modulate.a = _fade
		if _fade <= 0.0:
			_waiting = false
			_waited.emit()


var _fade := 1.0


func _wait(seconds: float) -> void:
	_wait_left = seconds
	_waiting = true
	await _waited


func _reveal() -> void:
	_fade = 1.0
	await _waited


func _process(delta: float) -> void:
	tick(delta)


func _input(event: InputEvent) -> void:
	if _phase == "idle" or _phase == "wake" or _phase == "done":
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		var code: int = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		# no key reaches the world meanwhile (F1-F7 quick travel, J journal ...): the
		# creation screen keeps the keys of its name box, and F-keys are still eaten
		if _phase != "create" or (code >= KEY_F1 and code <= KEY_F12):
			get_viewport().set_input_as_handled()
		if code == KEY_ESCAPE:
			if k.pressed and not k.echo:
				skip_intro()
			get_viewport().set_input_as_handled()
			return
		if _phase == "intro" and (code == KEY_SPACE or code == KEY_ENTER or code == KEY_KP_ENTER or code == KEY_E):
			if k.pressed and not k.echo:
				press()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and _phase == "intro":
		var m := event as InputEventMouseButton
		if m.button_index == MOUSE_BUTTON_LEFT and m.pressed:
			press()
			get_viewport().set_input_as_handled()


# ------------------------------------------------------------ the movement lock

func _lock() -> void:
	if game == null or not is_instance_valid(game) or not ("movement_locked" in game):
		return
	if not game.movement_locked:
		game.movement_locked = true
		_owns_lock = true


func _unlock() -> void:
	if _owns_lock and game != null and is_instance_valid(game):
		game.movement_locked = false
	_owns_lock = false


func _exit_tree() -> void:
	_unlock()
