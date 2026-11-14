extends Node
# game/story/Cutscene.gd (plan 6, S3): a short film made of camera shots.
#
#   var cs = preload("res://game/story/Cutscene.gd").new()   # then add_child(cs)
#   cs.setup(game)          # game.camera is the gameplay camera, game.movement_locked the lock
#   await cs.play(shots)    # shots = [{"cam": [x,y,z], "look": [x,y,z], "t": seconds, "text"?, "who"?, "cut"?}]
#
# The cutscene makes its own Camera3D current (copying the gameplay camera's fov,
# environment and attributes) and gives the gameplay camera back when the shots are
# over, on Esc (skip) and when the node leaves the tree. Two black bars slide in
# (letterbox). Each shot holds its `cam` / `look` for max(t, the time to read its
# text), pushing in a little; the last BLEND seconds of a shot glide (ease in-out)
# onto the next shot's pose, unless the next shot has "cut": true. A shot's text goes
# through the Dialogue box (narrator unless `who` says otherwise): `cast` is handed on.
# The child cannot walk meanwhile (movement_locked, taken only if nobody holds it,
# given back only by whoever took it). The words are data; nothing is written here.

const Dialogue = preload("res://game/story/Dialogue.gd")

signal finished

const BAR := 0.12 # of the screen height, each bar
const BAR_TIME := 0.6 # s to slide in
const OUTRO := 0.4 # s to slide out
const BLEND := 1.2 # s: the glide onto the next shot
const PUSH := 0.06 # fraction of the way to `look` a shot pushes in over its length
const READ_CPS := 25.0 # a text is held at least len / this + READ_PAD
const READ_PAD := 1.5
const LAYER := 36
const NARRATOR_DIM := 0.12 # a narrator line barely darkens a film (Dialogue's own is 0.55)

var game = null
var dialogue = null # the Dialogue box; made on first use unless the caller gives one

var _cam: Camera3D = null
var _prev_cam: Camera3D = null
var _layer: CanvasLayer
var _top: ColorRect
var _bottom: ColorRect
var _shots: Array = []
var _cast: Dictionary = {}
var _i := 0
var _t := 0.0
var _bars := 0.0 # 0..1
var _busy := false
var _outro := -1.0 # >= 0 while the bars slide out
var _pass_id := 0
var _closing := false
var _owns_lock := false
var _release_wait := 0
var _hid_hud = null
var _hud_was_visible := true
var _esc_was_down := false


func _init() -> void:
	name = "Cutscene"
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.name = "Letterbox"
	_layer.layer = LAYER
	_layer.visible = false
	add_child(_layer)
	_top = _bar_rect(true)
	_bottom = _bar_rect(false)


func setup(g) -> Node:
	game = g
	return self


# ------------------------------------------------------------ pure pose maths

static func shot_length(shot: Dictionary) -> float:
	var t := maxf(0.1, float(shot.get("t", 3.0)))
	var text := str(shot.get("text", ""))
	if text != "":
		t = maxf(t, float(text.length()) / READ_CPS + READ_PAD)
	return t


static func _v3(a, fallback := Vector3.ZERO) -> Vector3:
	if a is Array and (a as Array).size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


static func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


# {pos, look} of shot `i` at `t` seconds into it. The shot pushes in a little; near
# its end it glides onto the next shot's first pose (ease in-out).
static func pose_at(shots: Array, i: int, t: float) -> Dictionary:
	if shots.is_empty():
		return {"pos": Vector3.ZERO, "look": Vector3.FORWARD}
	i = clampi(i, 0, shots.size() - 1)
	var shot: Dictionary = shots[i]
	var length := shot_length(shot)
	var pos := _v3(shot.get("cam"))
	var look := _v3(shot.get("look"), pos + Vector3.FORWARD)
	var p := clampf(t / length, 0.0, 1.0)
	var cur_pos := pos + (look - pos) * (PUSH * _ease(p))
	if i + 1 < shots.size() and not bool((shots[i + 1] as Dictionary).get("cut", false)):
		var b := minf(BLEND, length * 0.5)
		var w := _ease((t - (length - b)) / b)
		if w > 0.0:
			var nxt: Dictionary = shots[i + 1]
			var npos := _v3(nxt.get("cam"))
			var nlook := _v3(nxt.get("look"), npos + Vector3.FORWARD)
			return {"pos": cur_pos.lerp(npos, w), "look": look.lerp(nlook, w)}
	return {"pos": cur_pos, "look": look}


# ------------------------------------------------------------ public

func play(shots: Array, cast: Dictionary = {}) -> void:
	while _busy and not _closing:
		await finished
	if _closing:
		return
	var usable: Array = []
	for s in shots:
		if s is Dictionary and (s as Dictionary).get("cam") is Array and (s as Dictionary).get("look") is Array:
			usable.append(s)
	if usable.is_empty():
		return
	_busy = true
	_pass_id += 1
	var mine := _pass_id
	_shots = usable
	_cast = cast if cast is Dictionary else {}
	_i = 0
	_t = 0.0
	_bars = 0.0
	_outro = -1.0
	_esc_was_down = Input.is_key_pressed(KEY_ESCAPE) # an Esc still held from the last piece is not ours
	_lock()
	_take_camera()
	_hide_hud()
	_layer.visible = true
	_begin_shot()
	_place_camera()
	while _busy and _pass_id == mine:
		await finished


func is_playing() -> bool:
	return _busy


func camera() -> Camera3D:
	return _cam


func shot_index() -> int:
	return _i


func skip() -> void:
	if _busy:
		_finish(true)


func tick(delta: float) -> void:
	if _owns_lock and not _lock_held():
		_owns_lock = false
		_release_wait = 0
	if _release_wait > 0:
		_release_wait -= 1
		if _release_wait == 0:
			_unlock()
	if not _busy:
		return
	if _outro >= 0.0:
		_outro += delta
		_set_bars(1.0 - clampf(_outro / OUTRO, 0.0, 1.0))
		if _outro >= OUTRO:
			_finish(false)
		return
	_t += delta
	_set_bars(minf(1.0, _bars + delta / BAR_TIME))
	if _t >= shot_length(_shots[_i]):
		_end_shot()
		if _i + 1 >= _shots.size():
			_start_outro()
			return
		_i += 1
		_t = 0.0
		_begin_shot()
	_place_camera()


# ------------------------------------------------------------ engine hooks

func _process(delta: float) -> void:
	if _busy:
		# Esc: polled, so the dialogue box taking the key does not hide it from us
		var down := Input.is_key_pressed(KEY_ESCAPE)
		if down and not _esc_was_down:
			skip()
		_esc_was_down = down
	tick(delta)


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
		_finish(false)
	else:
		_restore_dim()
		_release_camera()
		_restore_hud()
		_unlock()


# ------------------------------------------------------------ internals

func _begin_shot() -> void:
	var shot: Dictionary = _shots[_i]
	var text := str(shot.get("text", ""))
	if text == "":
		return
	if dialogue == null or not is_instance_valid(dialogue):
		dialogue = Dialogue.new()
		add_child(dialogue)
		dialogue.setup(game)
	dialogue.narrator_dim = NARRATOR_DIM
	var line := {"who": str(shot.get("who", "narrator")), "text": text}
	dialogue.call("play", [line], _cast) # fire and forget: the shot's clock ends it


func _end_shot() -> void:
	if dialogue != null and is_instance_valid(dialogue) and dialogue.is_playing():
		dialogue.skip()


func _restore_dim() -> void:
	if dialogue != null and is_instance_valid(dialogue):
		dialogue.narrator_dim = Dialogue.DIM_NARRATOR


func _start_outro() -> void:
	_outro = 0.0
	_release_camera() # the gameplay camera comes back as the bars leave
	_restore_hud()


func _finish(_skipped: bool) -> void:
	if not _busy:
		return
	_end_shot()
	_restore_dim()
	_busy = false
	_release_camera()
	_restore_hud()
	_layer.visible = false
	_set_bars(0.0)
	_unlock() # Esc is not an interact press: the lock goes back at once
	_shots = []
	finished.emit()


func _place_camera() -> void:
	if _cam == null or not is_instance_valid(_cam) or _shots.is_empty():
		return
	var pose := pose_at(_shots, _i, _t)
	var pos: Vector3 = pose.pos
	var look: Vector3 = pose.look
	if pos.distance_to(look) < 0.01:
		look = pos + Vector3.FORWARD
	var dir := (look - pos).normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
	if _cam.is_inside_tree():
		_cam.look_at_from_position(pos, look, up)
	else:
		_cam.position = pos


func _take_camera() -> void:
	_release_camera()
	_prev_cam = null
	var main = game.get("camera") if game != null and is_instance_valid(game) else null
	if main is Camera3D and is_instance_valid(main):
		_prev_cam = main
	_cam = Camera3D.new()
	_cam.name = "CutsceneCamera"
	_cam.top_level = true
	if _prev_cam != null:
		_cam.fov = _prev_cam.fov
		_cam.near = _prev_cam.near
		_cam.far = _prev_cam.far
		_cam.environment = _prev_cam.environment
		_cam.attributes = _prev_cam.attributes
	add_child(_cam)
	if is_inside_tree():
		_cam.make_current()


# The gameplay camera is current again, ours is gone.
func _release_camera() -> void:
	if _cam != null and is_instance_valid(_cam):
		_cam.current = false
		if _cam.is_inside_tree():
			_cam.queue_free()
		else:
			_cam.free()
		_cam = null
		if _prev_cam != null and is_instance_valid(_prev_cam) and _prev_cam.is_inside_tree():
			_prev_cam.make_current()
	_prev_cam = null


func _hide_hud() -> void:
	if game == null or not is_instance_valid(game):
		return
	var hud = game.get("hud")
	if hud == null and game.has_method("get_node_or_null"):
		hud = game.get_node_or_null("HUD")
	if hud != null and is_instance_valid(hud) and "visible" in hud:
		_hid_hud = hud
		_hud_was_visible = bool(hud.visible)
		hud.visible = false


func _restore_hud() -> void:
	if _hid_hud != null and is_instance_valid(_hid_hud):
		_hid_hud.visible = _hud_was_visible
	_hid_hud = null


func _bar_rect(top: bool) -> ColorRect:
	var r := ColorRect.new()
	r.color = Color.BLACK
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.anchor_left = 0.0
	r.anchor_right = 1.0
	r.anchor_top = 0.0 if top else 1.0
	r.anchor_bottom = 0.0 if top else 1.0
	_layer.add_child(r)
	return r


func _set_bars(v: float) -> void:
	_bars = clampf(v, 0.0, 1.0)
	var e := _ease(_bars)
	_top.anchor_bottom = BAR * e
	_bottom.anchor_top = 1.0 - BAR * e


func _lock_held() -> bool:
	return game != null and is_instance_valid(game) and "movement_locked" in game and bool(game.movement_locked)


func _lock() -> void:
	if game == null or not is_instance_valid(game) or not ("movement_locked" in game):
		return
	if _owns_lock:
		_release_wait = 0
	elif not game.movement_locked:
		game.movement_locked = true
		_owns_lock = true


func _unlock() -> void:
	if _owns_lock:
		if game != null and is_instance_valid(game):
			game.movement_locked = false
		_owns_lock = false
