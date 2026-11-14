extends Node3D
# game/quest/Elder.gd (plan 3, Q5): ông trưởng thôn. An old man in a brown áo
# with white hair and beard, who sits on a bamboo stool in front of his house
# by day (a standing old man if the rig has no sitting clip) and is indoors at
# night. He takes over the `truong_thon` spot of Givers: game.elder exists, so
# Givers skips its own prompt/interact there (its door sign stays).
# E opens one panel with two parts:
#   Hỏi ông      the topics of hints.json; the answer (a HINT, never the plain
#                answer) comes from a HintProvider and is shown in a speech
#                frame with his portrait; "Ông ngẫm nghĩ…" shows while it is
#                on its way (a future AI provider may take a while);
#   Ông nhờ việc the quests he has on offer, accepted through Givers.accept
#                (same service call, same error texts as the other givers).
# interact() is synchronous (E is asked every frame from _physics_process):
# the coroutines inside are fire-and-forget. Nothing here writes state: the
# questions are counted by the hint_asked action, quests by quest_accept.
#
# game.elder.hints is the HintProvider (ScriptedHints by default): swap it for
# an AI agent later; the panel only ever does `await hints.ask(topic, state)`.

const DataStore = preload("res://game/core/DataStore.gd")
const UiKit = preload("res://game/life/UiKit.gd")
const Givers = preload("res://game/quest/Givers.gd")
const ScriptedHints = preload("res://game/quest/ScriptedHints.gd")

const GIVER_ID := "truong_thon"
const NEAR := 2.8 # m from his stool (or his door): the prompt shows
const PANEL_AWAY := 4.2 # m: the panel closes
const BUILD_DELAY := 3 # physics frames: the village must exist before he is put down
const SEAT_OUT := 2.0 # m in front of the door
const SEAT_SIDE := 1.5 # m to the side of the door
const TURN_LIMIT := 1.2 # rad he can turn on the stool towards the player
const STOOL_H := 0.4
const MODEL := "00006_Person_006"
const NIGHT_LINE := "Khuya rồi, mai cháu sang ông kể cho."
const GREETING := "Cháu sang chơi đấy à? Muốn biết gì cứ hỏi ông. Ông chỉ gợi ý thôi, đường thì cháu tự đi."
const THINKING := "Ông ngẫm nghĩ…"
const NO_ANSWER := "Ông chưa nghĩ ra, lát nữa cháu hỏi lại nhé."
const THANKS := "Ừ, cháu nhận thì ông yên tâm. Đi cẩn thận nhé."
const OUTFIT := {"female": false, "shirt": Color("#94663a"), "sleeve": 1.0, "pants": Color("#3f3429"), "pants_len": 1.0,
	"scarf": false, "hair": Color("#dcdcd6"), "hair_style": "Hair_SimpleParted", "shoe": Color("#3a2c20"), "soft": true, "age": "old", "npc": "elder"}
const BEARD := Color("#e6e6e0")
const HAIR_GREY := Color(0.82, 0.82, 0.8)
const BROW_GREY := Color(0.6, 0.6, 0.58)
const SEAT_FWD := 0.12 # m: the sitting rig's hips are behind its root
const BAMBOO := Color(0.74, 0.64, 0.34)
const BAMBOO_DARK := Color(0.55, 0.46, 0.22)

var game
var hints # a HintProvider: ask() is a coroutine
var think_delay := 0.7 # s "Ông ngẫm nghĩ…" stays at least (tests set 0)
var panel: Control = null

var seated := false
var _wrapper: Node3D = null
var _rig: Dictionary = {}
var _body: StaticBody3D = null
var _base_yaw := 0.0
var _speech: Label = null
var _speech_text := GREETING
var _speech_thinking := false
var _pick: Array = [] # [{k: "topic"|"quest", id}] by number key
var _ask_seq := 0
var _wait := BUILD_DELAY
var _built := false


func setup(g, provider = null) -> Node3D:
	game = g
	name = "Elder"
	hints = provider if provider != null else ScriptedHints.new()
	return self


# ------------------------------------------------------------ where he is

func _entry() -> Dictionary:
	var gv = game.get("givers") if game != null else null
	if gv != null:
		var e: Dictionary = gv.entry(GIVER_ID)
		if not e.is_empty():
			return e
	for e in DataStore.table("givers").get("givers", []):
		if e is Dictionary and str(e.get("id", "")) == GIVER_ID:
			return e
	return {}


func _ground(x: float, z: float) -> float:
	if game != null and game.has_method("_ground_height"):
		return game._ground_height(x, z)
	return 0.0


# The door of his house (the truong_thon spot of Givers).
func door() -> Vector3:
	var gv = game.get("givers") if game != null else null
	if gv != null:
		var p: Vector3 = gv.pos_of(GIVER_ID)
		if is_finite(p.x):
			return p
	var p = _entry().get("pos")
	if p is Array and p.size() >= 3:
		return Vector3(float(p[0]), _ground(float(p[0]), float(p[2])), float(p[2]))
	return Vector3.INF


func _yaw() -> float:
	return float(_entry().get("yaw", 0.0))


# Where his stool stands: in front of the door, a little to the side.
func spot() -> Vector3:
	var d := door()
	if not is_finite(d.x):
		return d
	var yaw := _yaw()
	var out := Vector3(sin(yaw), 0.0, cos(yaw))
	var side := Vector3(out.z, 0.0, -out.x)
	var v := d + out * SEAT_OUT + side * SEAT_SIDE
	v.y = _ground(v.x, v.z)
	return v


func _player_pos():
	var pl = game.get("player") if game != null else null
	if pl == null or not (pl is Node3D):
		return null
	return pl.global_position if pl.is_inside_tree() else pl.position


func _is_night() -> bool:
	var c = game.get("clock") if game != null else null
	return c != null and c.has_method("is_night") and bool(c.is_night())


# Metres from the player to him (by day) or to his door (at night), INF unknown.
func _dist() -> float:
	var pp = _player_pos()
	var p := door() if _is_night() else spot()
	if pp == null or not is_finite(p.x):
		return INF
	var best := Vector2(pp.x - p.x, pp.z - p.z).length()
	if not _is_night():
		var d := door() # the doorstep counts too
		best = minf(best, Vector2(pp.x - d.x, pp.z - d.z).length())
	return best


# ------------------------------------------------------------ interactable

func priority() -> int:
	return 10 # same as Givers: the quest people come before ordinary interactables


func prompt() -> String:
	if _dist() > NEAR:
		return ""
	if _is_night():
		return "E · Gõ cửa"
	return "E · Hỏi ông trưởng thôn"


func interact() -> bool:
	if _dist() > NEAR:
		return false
	var tr = game.get("quest_tracker")
	if _is_night():
		# C1: the child knocks and a voice answers through the door; that still
		# counts as the visit, so the intro never waits for morning.
		if tr != null:
			tr.notify({"type": "talk", "target": GIVER_ID})
		if game.has_method("_toast"):
			game._toast(NIGHT_LINE)
		return true
	if _panel_open():
		return true
	if tr != null:
		tr.notify({"type": "talk", "target": GIVER_ID})
	_speech_text = GREETING
	open_panel()
	return true


# ------------------------------------------------------------ asking

# The state a provider may look at (see HintProvider).
func hint_state() -> Dictionary:
	var svc = game.get("service") if game != null else null
	var st := {"flags": {}, "quests": {}, "level": 1}
	if svc != null:
		var f = svc.state.get_at("profile/flags", {})
		var q = svc.state.get_at("quests", {})
		st.flags = (f as Dictionary).duplicate() if f is Dictionary else {}
		st.quests = (q as Dictionary).duplicate() if q is Dictionary else {}
		if svc.level.is_valid():
			st.level = int(svc.level.call())
	var bike = game.get("bike") if game != null else null
	if bike != null and bike.has_method("where_hint"):
		var h := str(bike.where_hint())
		if h != "":
			st.bike_hint = h
	return st


# Asks the provider about `topic` and shows the answer. A coroutine: callers
# that are not coroutines themselves just start it. An answer that arrives after
# the panel was closed or another question was asked is dropped.
func ask_topic(topic: String) -> void:
	_ask_seq += 1
	var seq := _ask_seq
	var state := hint_state()
	_say(THINKING, true)
	if think_delay > 0.0 and is_inside_tree():
		await get_tree().create_timer(think_delay).timeout
	var line: String = str(await hints.ask(topic, state))
	if seq != _ask_seq or not _panel_open():
		return
	_say(line if line != "" else NO_ANSWER)
	var svc = game.get("service")
	if svc != null:
		await svc.request("hint_asked", {"topic": topic})


# Nhận: quest_accept through Givers (same texts for a refusal), then the list
# is drawn again.
func accept(qid: String) -> void:
	var gv = game.get("givers") if game != null else null
	if gv == null:
		return
	await gv.accept(qid)
	if _panel_open():
		_speech_text = THANKS if str(game.service.state.get_at("quests/%s/s" % qid, "")) == "active" else _speech_text
		open_panel()


# The panel key or button number `n` (0-based) was chosen.
func choose(n: int) -> void:
	if n < 0 or n >= _pick.size():
		return
	var it: Dictionary = _pick[n]
	if str(it.k) == "topic":
		ask_topic(str(it.id))
	else:
		accept(str(it.id))


# ------------------------------------------------------------ the panel

func _panel_open() -> bool:
	return panel != null and is_instance_valid(panel) and not panel.is_queued_for_deletion()


func _say(text: String, thinking := false) -> void:
	_speech_text = text
	_speech_thinking = thinking
	if _speech != null and is_instance_valid(_speech):
		_speech.text = text
		_speech.add_theme_color_override("font_color", Color(0.78, 0.8, 0.82) if thinking else Color(0.97, 0.95, 0.9))


func _free_panel() -> void:
	if panel != null and is_instance_valid(panel):
		if panel.is_inside_tree():
			panel.queue_free()
		else:
			panel.free()
	panel = null
	_speech = null
	_pick = []


func close_panel() -> void:
	_ask_seq += 1 # an answer still on its way is dropped
	_free_panel()


func _portrait(hud) -> Control:
	var c := Panel.new()
	c.name = "Portrait"
	c.custom_minimum_size = Vector2(76, 76)
	c.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.5, 0.36, 0.22)
	sb.set_corner_radius_all(38)
	sb.border_color = Color(0.9, 0.85, 0.7)
	sb.set_border_width_all(3)
	c.add_theme_stylebox_override("panel", sb)
	var l := UiKit.label(hud, "Ông", 20, Color(0.98, 0.96, 0.88), 700)
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	c.add_child(l)
	return c


func open_panel() -> void:
	_free_panel()
	var hud: Node = game.get_node_or_null("HUD") if game != null and game.has_method("get_node_or_null") else null
	var root: Control = hud.root if hud != null and "root" in hud else null
	var pc := PanelContainer.new()
	pc.name = "ElderPanel"
	pc.add_theme_stylebox_override("panel", UiKit.glass(hud, 16, Color(0.06, 0.08, 0.1, 0.92), 22, 18))
	# on the right of the screen, so he stays in view on the left
	pc.anchor_left = 1.0
	pc.anchor_right = 1.0
	pc.anchor_top = 0.5
	pc.anchor_bottom = 0.5
	pc.offset_left = -560
	pc.offset_right = -24
	pc.offset_top = -290
	pc.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	pc.grow_vertical = Control.GROW_DIRECTION_END
	pc.custom_minimum_size = Vector2(536, 0)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	pc.add_child(vb)
	# the portrait and his words
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	head.add_child(_portrait(hud))
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_child(UiKit.label(hud, "Ông trưởng thôn", 22, Color(1, 0.92, 0.7), 700))
	var frame := PanelContainer.new()
	frame.name = "SpeechFrame"
	frame.add_theme_stylebox_override("panel", UiKit.glass(hud, 10, Color(1, 1, 1, 0.07), 12, 8))
	var sp := UiKit.label(hud, _speech_text, 16, Color(0.97, 0.95, 0.9))
	sp.name = "Speech"
	sp.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sp.custom_minimum_size = Vector2(390, 66)
	frame.add_child(sp)
	words.add_child(frame)
	head.add_child(words)
	vb.add_child(head)
	_speech = sp
	_say(_speech_text, _speech_thinking)
	# Hỏi ông
	_pick = []
	vb.add_child(UiKit.label(hud, "Hỏi ông (phím số)", 15, Color(0.85, 0.88, 0.9)))
	for t in hints.topics():
		var n := _pick.size()
		_pick.append({"k": "topic", "id": str(t.id)})
		var b := Button.new()
		b.name = "Topic_" + str(t.id)
		b.text = "%s · %s" % [str(n + 1) if n < 9 else " ", str(t.title)]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 30)
		UiKit.skin(hud, b, 10)
		var tid := str(t.id)
		b.pressed.connect(func(): ask_topic(tid))
		vb.add_child(b)
	# Ông nhờ việc
	var gv = game.get("givers")
	var offers: Array = gv.offers_for(GIVER_ID) if gv != null else []
	if not offers.is_empty():
		vb.add_child(UiKit.label(hud, "Ông nhờ việc", 15, Color(0.85, 0.88, 0.9)))
		var defs: Dictionary = game.quest_tracker.defs() if game.get("quest_tracker") != null else {}
		for qid in offers:
			var n := _pick.size()
			_pick.append({"k": "quest", "id": str(qid)})
			var d: Dictionary = defs.get(qid, {})
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 12)
			var col := VBoxContainer.new()
			col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			col.add_child(UiKit.label(hud, "%s · %s" % [str(n + 1) if n < 9 else " ", str(d.get("title", qid))], 17, Color(1, 1, 1), 700))
			var line: String = gv._describe(d)
			if line != "":
				var sub := UiKit.label(hud, line, 14, Color(0.8, 0.84, 0.86))
				sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				sub.custom_minimum_size = Vector2(380, 0)
				col.add_child(sub)
			row.add_child(col)
			var ab := Button.new()
			ab.name = "Accept_" + str(qid)
			ab.text = "Nhận"
			ab.focus_mode = Control.FOCUS_NONE
			ab.custom_minimum_size = Vector2(90, 40)
			UiKit.skin(hud, ab, 10)
			var q := str(qid)
			ab.pressed.connect(func(): accept(q))
			row.add_child(ab)
			vb.add_child(row)
	var close := Button.new()
	close.name = "Close"
	close.text = "Thôi, cảm ơn ông (Esc)"
	close.focus_mode = Control.FOCUS_NONE
	UiKit.skin(hud, close, 10)
	close.pressed.connect(close_panel)
	vb.add_child(close)
	if root != null:
		root.add_child(pc)
	else:
		game.add_child(pc)
	panel = pc


# Closes the panel when the player has walked away, or night has fallen.
func check_panel() -> void:
	if not _panel_open():
		return
	if _is_night() or _dist() > PANEL_AWAY:
		close_panel()


func _unhandled_input(event: InputEvent) -> void:
	if not _panel_open() or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		close_panel()
		get_viewport().set_input_as_handled()
		return
	var n: int = int(event.keycode) - KEY_1
	if n >= 0 and n < mini(9, _pick.size()):
		choose(n)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	check_panel()
	if _built:
		_update_body(delta)


func _physics_process(_delta: float) -> void:
	if _built or game == null or game.get("scene_root") == null:
		return
	_wait -= 1
	if _wait <= 0:
		_built = true
		build_world()


# ------------------------------------------------------------ the world

func build_world() -> void:
	var p := spot()
	if not is_finite(p.x):
		return
	var yaw := _yaw()
	_base_yaw = yaw
	_build_person(p, yaw)
	if seated:
		_build_stool(p, yaw)
	_build_body(p)


func _build_person(p: Vector3, yaw: float) -> void:
	if game.get("realism") == null or game.realism.characters == null:
		return
	var path := "res://assets/models/%s.glb" % MODEL
	if not ResourceLoader.exists(path):
		return
	var wrapper := (load(path) as PackedScene).instantiate() as Node3D
	if wrapper == null:
		return
	wrapper.name = "Elder_Person"
	game.scene_root.add_child(wrapper)
	wrapper.global_position = p
	wrapper.rotation.y = yaw
	var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
	if legs.is_empty():
		return
	var body := legs[0].get_parent() as Node3D
	var chars = game.realism.characters
	var rig: Dictionary = chars.build(body, false, 77, OUTFIT)
	body.set_meta("retargeted", true)
	if rig.is_empty():
		return
	var gv = game.get("givers")
	if gv != null and gv.has_method("_hide_hat"):
		gv._hide_hat(rig) # no nón lá: the white hair shows
	_add_beard(chars, rig)
	var ap: AnimationPlayer = rig.get("anim")
	seated = ap != null and ap.has_animation("Sitting_Idle")
	if seated:
		wrapper.global_position = p + Vector3(sin(yaw), 0.0, cos(yaw)) * SEAT_FWD
	chars.play(rig, "Sitting_Idle" if seated else "Idle", 1.0)
	_wrapper = wrapper
	_rig = rig


# A white beard from the hair kit, skinned to the head like the hair.
func _add_beard(chars, rig: Dictionary) -> void:
	var model: Node3D = rig.get("model")
	if model == null:
		return
	var sks := model.find_children("", "Skeleton3D", true, false)
	if sks.is_empty():
		return
	var beard: MeshInstance3D = chars._hair("Hair_Beard")
	if beard == null:
		return
	var sk: Skeleton3D = sks[0]
	sk.add_child(beard)
	beard.skeleton = NodePath("..")
	chars._tint_hair(beard, BEARD)
	_whiten(sk)


# Old man's hair: the kit's tint tops out at mid grey, which reads as black
# under the village light, so the hair, beard and brows get a light grey.
func _whiten(sk: Skeleton3D) -> void:
	for mi in sk.get_children():
		if not (mi is MeshInstance3D):
			continue
		var n := str(mi.name)
		var grey := HAIR_GREY if n.begins_with("Hair") else (BROW_GREY if n == "Eyebrows" else Color.TRANSPARENT)
		if grey.a == 0.0:
			continue
		var m := mi as MeshInstance3D
		for sfc in m.mesh.get_surface_count():
			var src: Material = m.get_surface_override_material(sfc)
			if src == null:
				src = m.get_active_material(sfc)
			if src is BaseMaterial3D:
				var d := src.duplicate() as BaseMaterial3D
				d.albedo_color = grey
				d.albedo_texture = null
				m.set_surface_override_material(sfc, d)


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	return m


func _cyl(parent: Node3D, r: float, h: float, at: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 10
	mi.mesh = cm
	mi.position = at
	mi.material_override = mat
	parent.add_child(mi)
	return mi


# A bamboo stool: a seat of poles laid side by side on four splayed legs,
# with a walking stick leaning on it.
func _build_stool(p: Vector3, yaw: float) -> void:
	var root := Node3D.new()
	root.name = "BambooStool"
	game.scene_root.add_child(root)
	root.global_position = p
	root.rotation.y = yaw
	var light := _mat(BAMBOO)
	var dark := _mat(BAMBOO_DARK)
	for i in 7: # the seat poles run front to back
		var pole := _cyl(root, 0.026, 0.36, Vector3((float(i) - 3.0) * 0.052, STOOL_H - 0.03, 0.0), light)
		pole.rotation.x = PI * 0.5
	for sz in [-1.0, 1.0]: # two battens across, under the poles
		var bat := _cyl(root, 0.02, 0.42, Vector3(0.0, STOOL_H - 0.075, sz * 0.12), dark)
		bat.rotation.z = PI * 0.5
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var leg := _cyl(root, 0.026, STOOL_H - 0.05, Vector3(sx * 0.19, (STOOL_H - 0.05) * 0.5, sz * 0.14), dark)
			leg.rotation = Vector3(sz * 0.08, 0.0, -sx * 0.08)
	var stick := _cyl(root, 0.014, 1.05, Vector3(-0.4, 0.5, 0.05), _mat(Color(0.32, 0.22, 0.13)))
	stick.rotation = Vector3(0.0, 0.0, -0.2)


func _build_body(p: Vector3) -> void:
	_body = StaticBody3D.new()
	_body.name = "ElderBody"
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 0.42
	sh.height = 1.3
	cs.shape = sh
	cs.position = Vector3(0.0, 0.65, 0.0)
	_body.add_child(cs)
	game.scene_root.add_child(_body)
	_body.global_position = p


# By day he turns a little towards the player; at night he is indoors.
func _update_body(delta: float) -> void:
	var night := _is_night()
	if _wrapper != null and is_instance_valid(_wrapper):
		_wrapper.visible = not night
		var want := _base_yaw
		var pp = _player_pos()
		if pp != null and not night:
			var d: Vector3 = pp - _wrapper.global_position
			if Vector2(d.x, d.z).length() < 6.0:
				want = _base_yaw + clampf(angle_difference(_base_yaw, atan2(d.x, d.z)), -TURN_LIMIT, TURN_LIMIT)
		_wrapper.rotation.y = lerp_angle(_wrapper.rotation.y, want, clampf(delta * 4.0, 0.0, 1.0))
	if _body != null and is_instance_valid(_body):
		_body.collision_layer = 0 if night else 1
