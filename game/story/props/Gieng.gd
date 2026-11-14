extends Node3D
# game/story/props/Gieng.gd (plan 6, S7): the old well in the yard of Dinh thự hoang, where the
# legend "Ánh đèn trong dinh thự hoang" (assets/data/stories/dinh_thu.json) happens.
#
#   - a well of stone blocks with a wooden frame, a roller, a rope and a fishing hook. While the
#     legend is on (steps 1-4) something glints at the bottom. On the well step (quest 4) the
#     child looks down (E), lets the rope with the hook down (E) and pulls it up in three
#     pulls (E, E, E): the third brings up the jade (item ngoc_gieng). There is no public
#     function of the fishing rod to reuse (Fishing.gd is a rod-and-water state machine), so
#     the hook is this small pull-the-rope step;
#   - Chị Sen's spirit, a soft blue figure by the well, shown for the meeting after the fight;
#   - her memorial stone, shown once the village has cleared her name.
# The statics below are the rules the manor, the family book (GiaPha.gd) and the tests share:
# which step the legend is on, whether the manor's boss may appear, what shows when.
# Nothing here writes state: the jade goes to the bag through game.give_item and the quest sees
# the bag (QuestTracker). Words are data (assets/data/stories/dinh_thu.json).

const Places = preload("res://game/Places.gd")
const StoryRules = preload("res://game/core/StoryRules.gd")
const GhostVisual = preload("res://game/GhostVisual.gd")

const STORY_ID := "dinh_thu"
const QUEST_PREFIX := "story_dinh_thu_"
# the steps of the legend (assets/data/stories/dinh_thu.json; the tests check these against the ids)
const S_TO_MO := 1
const S_GIA_PHA := 2
const S_CU_GIA := 3
const S_GIENG := 4
const S_DOI_MAT := 5
const S_MINH_OAN := 6
const S_DUNG_MO := 7
const STEP_IDS := ["ba_ke", "to_mo", "gia_pha", "cu_gia", "gieng", "doi_mat", "minh_oan", "dung_mo"]
const JADE := "ngoc_gieng"
const PULLS := 3
const BUILD_DELAY := 4 # physics frames: the village and the manor must exist
const REACH := 2.3 # m from the well's centre
const PULL_GAP := 0.7 # s between two pulls
const RING_R := 0.72
const RING_H := 0.9
const ROLLER_Y := 1.85
const DEEP_Y := 0.32 # the hook at the bottom (the water disc is at 0.42)

var game
var centre := Vector3.INF
var stage := 0 # 0 not looked yet, 1 looked, 2 rope down, then pulls count
var pulls := 0
var spirit: Node3D = null
var grave: Node3D = null

var _wait := BUILD_DELAY
var _built := false
var _busy := false
var _st: Dictionary = {"quests": {}, "story": {}} # the state as the last refresh saw it
var _poll := 0.0
var _t := 0.0
var _pull_cool := 0.0
var _hook_y := 1.7
var _hook: Node3D = null
var _rope: MeshInstance3D = null
var _jade_on_hook: MeshInstance3D = null
var _glint: MeshInstance3D = null
var _glint_light: OmniLight3D = null
var _smoke: CPUParticles3D = null
var _tips: Array = []
var _glint_on := false
var _spirit_on := false
var _grave_on := false


func setup(g) -> Node3D:
	game = g
	name = "GiengCo"
	return self


# ------------------------------------------------------------ pure rules

# {quests, story} as the state has them.
static func states(game) -> Dictionary:
	var svc = game.get("service") if game != null else null
	if svc == null:
		return {"quests": {}, "story": {}}
	var q = svc.state.get_at("quests", {})
	var s = svc.state.get_at("story", {})
	return {"quests": q if q is Dictionary else {}, "story": s if s is Dictionary else {}}


static func quest_id(step: int) -> String:
	return QUEST_PREFIX + str(step)


static func quest_of(st: Dictionary, step: int) -> Dictionary:
	var q = st.get("quests", {}).get(quest_id(step), {})
	return q if q is Dictionary else {}


static func quest_s(st: Dictionary, step: int) -> String:
	return str(quest_of(st, step).get("s", ""))


# -1 not started, 0.. the step it is on, 99 finished.
static func story_step(st: Dictionary) -> int:
	var s = st.get("story", {}).get(STORY_ID, {})
	if not (s is Dictionary) or (s as Dictionary).is_empty():
		return -1
	if bool(s.get("done", false)):
		return 99
	return int(s.get("step", 0))


# May the manor's boss (Oan hồn) appear? While the legend is on and has not reached the face
# to face, the child goes through the manor and the yard without it. {allowed, rematch}: rematch =
# the fight is the step the story is on, so the boss comes back even if it was freed before
# (it is the story's fight; Manor.gd clears Enemies.boss_defeated for it).
static func boss_gate(st: Dictionary) -> Dictionary:
	var step := story_step(st)
	if step < 0 or step >= 99:
		return {"allowed": true, "rematch": false}
	if step < S_DOI_MAT:
		return {"allowed": false, "rematch": false}
	if step == S_DOI_MAT and quest_s(st, S_DOI_MAT) == "active":
		return {"allowed": true, "rematch": true, "substep": int(quest_of(st, S_DOI_MAT).get("step", 0))}
	return {"allowed": true, "rematch": false}


# The odd light in the manor's window: from the night of the dare until the jade is found.
static func lamp_lit(st: Dictionary) -> bool:
	var step := story_step(st)
	return step >= S_TO_MO and step <= S_GIENG


# Something glints in the well while the legend is on and the jade is still down there.
static func glint_shown(st: Dictionary) -> bool:
	var step := story_step(st)
	return step >= S_TO_MO and step <= S_GIENG


# Chị Sen's spirit stands by the well for the meeting after the fight (the fight quest is done,
# the story has not moved on yet).
static func spirit_shown(st: Dictionary) -> bool:
	return story_step(st) == S_DOI_MAT and quest_s(st, S_DOI_MAT) == "done"


# Her memorial stone: once the village has cleared her name (the delivery quest is done) for good.
static func grave_shown(st: Dictionary) -> bool:
	var step := story_step(st)
	return step >= S_DUNG_MO or (step >= 0 and quest_s(st, S_MINH_OAN) == "done")


# Is the jade still owed to the story? From the well step until the elder has it. (Then the well lets
# the child pull it up again if it is somehow lost.)
static func jade_needed(st: Dictionary) -> bool:
	var step := story_step(st)
	if step == S_GIENG:
		return quest_s(st, S_GIENG) == "active"
	if step == S_DOI_MAT:
		return true
	if step == S_MINH_OAN:
		return quest_s(st, S_MINH_OAN) == "active" and int(quest_of(st, S_MINH_OAN).get("step", 0)) < 1
	return false


# Is the family book still owed to the story? From its step until the elder has it (the table gives
# it again if it is somehow lost).
static func book_needed(st: Dictionary) -> bool:
	var step := story_step(st)
	if step == S_GIA_PHA:
		return quest_s(st, S_GIA_PHA) == "active"
	if step >= S_CU_GIA and step <= S_DOI_MAT:
		return true
	if step == S_MINH_OAN:
		return quest_s(st, S_MINH_OAN) == "active" and int(quest_of(st, S_MINH_OAN).get("step", 0)) < 2
	return false


# What E does at the well: look (first), lower (the rope), pull (n more pulls), or idle.
static func well_mode(st: Dictionary, has_jade: bool, stage_now: int) -> String:
	if has_jade or not jade_needed(st):
		return "idle"
	if stage_now <= 0:
		return "look"
	if stage_now == 1:
		return "lower"
	return "pull"


# The story def as the running game knows it ({} when it is not loaded).
static func story_def(game) -> Dictionary:
	var include_test := false
	var svc = game.get("service") if game != null else null
	if svc != null:
		include_test = bool(svc.get_meta("include_test", false))
	return StoryRules.stories(include_test).get(STORY_ID, {})


# Plays one of the story's dialogues (by id) through the runner's dialogue box, unless a story
# piece is on the screen. A coroutine; the caller may leave it running.
static func say(game, dialogue_id: String) -> void:
	var runner = game.get("story_runner") if game != null else null
	var def := story_def(game)
	var lines = def.get("dialogues", {}).get(dialogue_id, [])
	if runner == null or not (lines is Array) or (lines as Array).is_empty() or runner.ui_busy():
		return
	runner._ensure_dialogue()
	await runner.dialogue.play(lines, def.get("cast", {}))


# Is a dialogue box or a story piece up (an E press should not start another talk)?
static func talking(game) -> bool:
	var runner = game.get("story_runner") if game != null else null
	if runner == null:
		return false
	if runner.ui_busy():
		return true
	return runner.dialogue != null and is_instance_valid(runner.dialogue) and runner.dialogue.is_playing()


static func ground_at(game, x: float, z: float) -> float:
	return game._ground_height(x, z) if game != null and game.has_method("_ground_height") else 0.0


# The bare-grass rectangles the manor asks of RealismGrass for the yard's props.
static func grass_rects() -> Array:
	var out: Array = []
	for pair in [["gieng", 1.9], ["hon_sen", 1.6], ["mo_sen", 2.6]]:
		var p := Places.point(str(pair[0]))
		var r: float = pair[1]
		out.append(Rect2(p.x - r, p.z - r, r * 2.0, r * 2.0))
	return out


# ------------------------------------------------------------ building

func _physics_process(_delta: float) -> void:
	if _built or game == null or game.get("scene_root") == null or game.get("player") == null:
		return
	_wait -= 1
	if _wait <= 0:
		_built = true
		build_world()


func _mat(c: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _glow_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material, solid := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = at
	mi.material_override = mat
	parent.add_child(mi)
	if solid:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		body.add_child(cs)
		mi.add_child(body)
	return mi


func _cyl(parent: Node3D, r_top: float, r_bot: float, h: float, at: Vector3, mat: Material, segs := 12) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.position = at
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func build_world() -> void:
	var p := Places.point("gieng")
	p.y = ground_at(game, p.x, p.z)
	centre = p
	global_position = p
	_build_well()
	_build_frame()
	_build_hook()
	_build_glint()
	_build_spirit()
	_build_grave()
	if game.has_method("register_interactable"):
		game.register_interactable(self)
	var svc = game.get("service")
	if svc != null and svc.has_signal("events_emitted"):
		svc.events_emitted.connect(func(_e: Array) -> void: _refresh())
	_refresh()
	print("GIENG at (%.1f, %.1f, %.1f)" % [p.x, p.y, p.z])


func _build_well() -> void:
	var stone := _mat(Color(0.36, 0.36, 0.33), 0.95)
	var moss := _mat(Color(0.3, 0.38, 0.22), 1.0)
	var n := 12
	for i in n:
		var a := TAU * float(i) / float(n)
		var block := _box(self, Vector3(0.36, RING_H, 0.3), Vector3(cos(a) * RING_R, RING_H * 0.5, sin(a) * RING_R), stone if i % 3 != 0 else moss)
		block.rotation.y = -a + PI * 0.5
	# a coping course on top, a little proud of the blocks
	for i in n:
		var a2 := TAU * (float(i) + 0.5) / float(n)
		var cap := _box(self, Vector3(0.42, 0.08, 0.4), Vector3(cos(a2) * (RING_R + 0.02), RING_H + 0.04, sin(a2) * (RING_R + 0.02)), stone.duplicate())
		cap.rotation.y = -a2 + PI * 0.5
	# the ring is solid from a cylinder, the water is a dark disc well below the rim
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = RING_R + 0.2
	shape.height = RING_H
	cs.shape = shape
	cs.position = Vector3(0.0, RING_H * 0.5, 0.0)
	body.add_child(cs)
	add_child(body)
	var water := _cyl(self, RING_R - 0.16, RING_R - 0.16, 0.02, Vector3(0.0, 0.34, 0.0), _mat(Color(0.03, 0.07, 0.09), 0.08), 20)
	water.name = "Water"
	var wm := water.material_override as StandardMaterial3D
	wm.metallic = 0.4
	# a stone flag round the base
	var flags := _mat(Color(0.4, 0.39, 0.36), 1.0)
	for i in 8:
		var a3 := TAU * float(i) / 8.0 + 0.2
		var slab := _box(self, Vector3(0.62, 0.05, 0.5), Vector3(cos(a3) * 1.25, 0.02, sin(a3) * 1.25), flags)
		slab.rotation.y = -a3


func _build_frame() -> void:
	var wood := _mat(Color(0.3, 0.2, 0.13), 0.85)
	var dark := _mat(Color(0.2, 0.13, 0.09), 0.85)
	var tiles := _mat(Color(0.42, 0.22, 0.15), 0.85)
	# two posts either side, a crossbeam and a roller with a crank
	for sx in [-1.0, 1.0]:
		_box(self, Vector3(0.14, 2.3, 0.14), Vector3(sx * 0.95, 1.15, 0.0), wood, true)
	_box(self, Vector3(2.2, 0.14, 0.16), Vector3(0.0, 2.25, 0.0), dark)
	var roller := _cyl(self, 0.09, 0.09, 1.8, Vector3(0.0, ROLLER_Y, 0.0), wood, 10)
	roller.rotation.z = PI * 0.5
	# a small hip roof, two boards
	for side in [-1.0, 1.0]:
		var slope := _box(self, Vector3(2.5, 0.06, 0.8), Vector3(0.0, 2.55, side * 0.34), tiles)
		slope.rotation.x = side * -0.5
	# the crank
	var crank := _box(self, Vector3(0.05, 0.05, 0.4), Vector3(1.0, ROLLER_Y, 0.2), dark)
	crank.rotation.x = 0.3
	# the rope from the roller to the hook
	_rope = MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.013
	rm.bottom_radius = 0.013
	rm.height = 1.0
	rm.radial_segments = 6
	_rope.mesh = rm
	_rope.material_override = _mat(Color(0.55, 0.45, 0.28), 1.0)
	add_child(_rope)


func _build_hook() -> void:
	_hook = Node3D.new()
	_hook.name = "Hook"
	add_child(_hook)
	var iron := _mat(Color(0.5, 0.5, 0.52), 0.4)
	iron.metallic = 0.7
	_cyl(_hook, 0.01, 0.01, 0.16, Vector3(0.0, -0.08, 0.0), iron, 6)
	var barb := _cyl(_hook, 0.01, 0.01, 0.1, Vector3(0.04, -0.18, 0.0), iron, 6)
	barb.rotation.z = 0.7
	_jade_on_hook = MeshInstance3D.new()
	var jm := SphereMesh.new()
	jm.radius = 0.06
	jm.height = 0.1
	jm.radial_segments = 10
	jm.rings = 5
	_jade_on_hook.mesh = jm
	var jmat := StandardMaterial3D.new()
	jmat.albedo_color = Color(0.1, 0.55, 0.42)
	jmat.roughness = 0.15
	jmat.emission_enabled = true
	jmat.emission = Color(0.15, 0.8, 0.6)
	jmat.emission_energy_multiplier = 0.8
	_jade_on_hook.material_override = jmat
	_jade_on_hook.position = Vector3(0.05, -0.22, 0.0)
	_jade_on_hook.visible = false
	_hook.add_child(_jade_on_hook)
	_set_hook(1.7)


func _set_hook(y: float) -> void:
	_hook_y = y
	if _hook != null:
		_hook.position = Vector3(0.0, y, 0.0)
	if _rope != null:
		var len := maxf(0.05, ROLLER_Y - y)
		(_rope.mesh as CylinderMesh).height = len
		_rope.position = Vector3(0.0, y + len * 0.5, 0.0)


func _build_glint() -> void:
	_glint = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.05
	sm.height = 0.1
	sm.radial_segments = 8
	sm.rings = 4
	_glint.mesh = sm
	_glint.material_override = _glow_mat(Color(0.55, 1.0, 0.85))
	_glint.position = Vector3(0.12, 0.36, -0.1)
	_glint.visible = false
	add_child(_glint)
	_glint_light = OmniLight3D.new()
	_glint_light.light_color = Color(0.5, 1.0, 0.8)
	_glint_light.light_energy = 0.0
	_glint_light.omni_range = 2.6
	_glint_light.shadow_enabled = false
	_glint_light.position = Vector3(0.12, 0.6, -0.1)
	add_child(_glint_light)


func spirit_spot() -> Vector3:
	var p := Places.point("hon_sen")
	return Vector3(p.x, ground_at(game, p.x, p.z), p.z)


func grave_spot() -> Vector3:
	var p := Places.point("mo_sen")
	return Vector3(p.x, ground_at(game, p.x, p.z), p.z)


func _build_spirit() -> void:
	spirit = Node3D.new()
	spirit.name = "HonSen"
	spirit.visible = false
	add_child(spirit)
	spirit.global_position = spirit_spot() + Vector3(0.0, 0.25, 0.0)
	spirit.rotation.y = -PI * 0.5 # faces the gate (west)
	var ghost := GhostVisual.build("ghost")
	spirit.add_child(ghost)
	# gentle: softer eyes than the wandering ghosts
	var face := ghost.get_node_or_null("Mặt")
	if face is MeshInstance3D and (face as MeshInstance3D).material_override is ShaderMaterial:
		((face as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("eye_glow_gain", 0.15)
	var warm := OmniLight3D.new()
	warm.light_color = Color(0.8, 0.9, 1.0)
	warm.light_energy = 0.9
	warm.omni_range = 5.0
	warm.shadow_enabled = false
	warm.position = Vector3(0.0, 1.3, 0.6)
	spirit.add_child(warm)


func _build_grave() -> void:
	grave = Node3D.new()
	grave.name = "MoSen"
	grave.visible = false
	add_child(grave)
	grave.global_position = grave_spot()
	grave.rotation.y = -PI * 0.5 # the stone faces the gate
	var earth := MeshInstance3D.new()
	var em := SphereMesh.new()
	em.radius = 0.85
	em.height = 1.7
	em.radial_segments = 14
	em.rings = 6
	earth.mesh = em
	earth.scale = Vector3(1.0, 0.16, 1.5)
	earth.position = Vector3(0.0, 0.0, 0.0)
	earth.material_override = _mat(Color(0.32, 0.26, 0.18), 1.0)
	grave.add_child(earth)
	var grass := MeshInstance3D.new()
	var gm := SphereMesh.new()
	gm.radius = 0.86
	gm.height = 1.72
	gm.radial_segments = 14
	gm.rings = 6
	grass.mesh = gm
	grass.scale = Vector3(0.9, 0.12, 1.35)
	grass.position = Vector3(0.0, 0.06, 0.0)
	grass.material_override = _mat(Color(0.2, 0.3, 0.14), 1.0)
	grave.add_child(grass)
	var stone := _mat(Color(0.5, 0.5, 0.47), 0.85)
	var base := _box(grave, Vector3(0.7, 0.16, 0.34), Vector3(0.0, 0.08, -1.05), stone.duplicate(), true)
	base.name = "Base"
	var slab := _box(grave, Vector3(0.52, 0.86, 0.12), Vector3(0.0, 0.59, -1.05), stone, true)
	slab.name = "Stele"
	var cap := _box(grave, Vector3(0.62, 0.08, 0.2), Vector3(0.0, 1.06, -1.05), stone.duplicate())
	cap.name = "Cap"
	var carving := Label3D.new()
	carving.text = "CHỊ SEN"
	carving.font_size = 34
	carving.pixel_size = 0.0028
	carving.modulate = Color(0.16, 0.16, 0.15)
	carving.outline_size = 0
	carving.position = Vector3(0.0, 0.68, -0.985)
	grave.add_child(carving)
	var carving2 := Label3D.new()
	carving2.text = "người hầu hiền"
	carving2.font_size = 24
	carving2.pixel_size = 0.0026
	carving2.modulate = Color(0.2, 0.2, 0.19)
	carving2.outline_size = 0
	carving2.position = Vector3(0.0, 0.46, -0.985)
	grave.add_child(carving2)
	# chrysanthemums in a jar and an incense bowl with three sticks
	var jar := _cyl(grave, 0.07, 0.05, 0.18, Vector3(-0.32, 0.09, -0.62), _mat(Color(0.7, 0.66, 0.55), 0.5), 10)
	jar.name = "Binh"
	for k in 5:
		var fl := MeshInstance3D.new()
		var fm := SphereMesh.new()
		fm.radius = 0.055
		fm.height = 0.08
		fm.radial_segments = 8
		fm.rings = 4
		fl.mesh = fm
		fl.material_override = _mat(Color(0.96, 0.75, 0.15) if k % 2 == 0 else Color(0.97, 0.94, 0.86), 0.9)
		fl.position = Vector3(-0.32 + (float(k) - 2.0) * 0.045, 0.25 + float(k % 3) * 0.03, -0.62 + (float(k % 2) - 0.5) * 0.06)
		grave.add_child(fl)
	var bowl := _cyl(grave, 0.1, 0.07, 0.09, Vector3(0.28, 0.05, -0.68), _mat(Color(0.5, 0.36, 0.16), 0.4), 12)
	bowl.name = "LuHuong"
	for i in 3:
		var stick := _cyl(grave, 0.005, 0.005, 0.24, Vector3(0.28 + (float(i) - 1.0) * 0.035, 0.2, -0.68), _mat(Color(0.5, 0.15, 0.1), 0.9), 5)
		stick.rotation.z = (float(i) - 1.0) * -0.07
		var tip := MeshInstance3D.new()
		var tm := SphereMesh.new()
		tm.radius = 0.011
		tm.height = 0.022
		tip.mesh = tm
		tip.material_override = _glow_mat(Color(1.0, 0.45, 0.12))
		tip.position = stick.position + Vector3(stick.rotation.z * -0.12, 0.13, 0.0)
		grave.add_child(tip)
		_tips.append(tip)
	_smoke = CPUParticles3D.new()
	_smoke.name = "IncenseSmoke"
	_smoke.emitting = false
	_smoke.amount = 20
	_smoke.lifetime = 4.0
	_smoke.direction = Vector3(0.0, 1.0, 0.0)
	_smoke.spread = 8.0
	_smoke.initial_velocity_min = 0.12
	_smoke.initial_velocity_max = 0.2
	_smoke.gravity = Vector3(0.02, 0.02, 0.0)
	_smoke.scale_amount_min = 0.5
	_smoke.scale_amount_max = 1.2
	var sq := SphereMesh.new()
	sq.radius = 0.04
	sq.height = 0.08
	sq.radial_segments = 6
	sq.rings = 3
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.85, 0.85, 0.85, 0.15)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sq.material = smat
	_smoke.mesh = sq
	_smoke.position = Vector3(0.28, 0.4, -0.68)
	grave.add_child(_smoke)


# ------------------------------------------------------------ state

func has_jade() -> bool:
	var inv = game.get("inventory") if game != null else null
	return inv != null and int(inv.count(JADE)) > 0


func _refresh() -> void:
	if not _built:
		return
	var st := states(game)
	_st = st
	_glint_on = glint_shown(st) and not has_jade() and story_step(st) <= S_GIENG
	_spirit_on = spirit_shown(st)
	_grave_on = grave_shown(st)
	if _glint != null:
		_glint.visible = _glint_on
	if spirit != null:
		spirit.visible = _spirit_on
	if grave != null:
		grave.visible = _grave_on
		if _smoke != null:
			_smoke.emitting = _grave_on
		for t in _tips:
			t.visible = _grave_on
	if stage > 0 and not has_jade() and (stage >= 3 or well_mode(st, false, stage) == "idle"):
		# the step is not (or no longer) on: the rope is up again
		stage = 0
		pulls = 0
		_set_hook(1.7)
		if _jade_on_hook != null:
			_jade_on_hook.visible = false


func _process(delta: float) -> void:
	if not _built:
		return
	_t += delta
	_pull_cool = maxf(0.0, _pull_cool - delta)
	_poll += delta
	if _poll >= 1.0:
		_poll = 0.0
		_refresh()
	if _glint_on:
		var k := 0.6 + 0.4 * sin(_t * 3.1)
		_glint.scale = Vector3.ONE * (0.7 + 0.5 * k)
		_glint_light.light_energy = 0.5 * k
	else:
		_glint_light.light_energy = 0.0
	if _spirit_on and spirit != null:
		spirit.position.y = spirit_spot().y - centre.y + 0.25 + sin(_t * 1.4) * 0.06


# ------------------------------------------------------------ interactable

func priority() -> int:
	return 12


func _player_pos():
	var pl = game.get("player") if game != null else null
	if pl == null or not (pl is Node3D):
		return null
	return pl.global_position if pl.is_inside_tree() else pl.position


func near() -> bool:
	var pp = _player_pos()
	if pp == null or not _built:
		return false
	return Vector2(pp.x - centre.x, pp.z - centre.z).length() <= REACH


func _mode() -> String:
	return well_mode(_st, has_jade(), stage if stage < 2 else 2 + pulls)


func prompt() -> String:
	if _busy or not near() or talking(game):
		return ""
	match _mode():
		"look":
			return "E · Nhìn xuống giếng"
		"lower":
			return "E · Thả dây có móc xuống giếng"
		"pull":
			return "E · Kéo dây lên (%d/%d)" % [pulls + 1, PULLS]
	return "E · Nhìn xuống giếng"


func interact() -> bool:
	if _busy or not near() or talking(game):
		return false
	_use.call()
	return true


func _use() -> void:
	_busy = true
	match _mode():
		"look":
			stage = 1
			await say(game, "d_gieng_nhin")
		"lower":
			stage = 2
			pulls = 0
			var tw := create_tween()
			tw.tween_method(_set_hook, _hook_y, DEEP_Y, 1.4)
			await say(game, "d_gieng_tha")
			if tw.is_valid():
				await tw.finished
		"pull":
			await _pull()
		_:
			await say(game, "d_gieng_sau")
	_busy = false


# One pull on the rope; the last one brings the jade up.
func _pull() -> void:
	if _pull_cool > 0.0:
		return
	_pull_cool = PULL_GAP
	pulls += 1
	var to_y: float = lerpf(DEEP_Y, 1.7, float(pulls) / float(PULLS))
	var tw := create_tween()
	tw.tween_method(_set_hook, _hook_y, to_y, 0.5)
	var audio = game.get("audio")
	if audio != null and audio.has_method("play_sfx"):
		audio.play_sfx("item_pickup")
	if pulls < PULLS:
		game._toast("Kéo dây... (%d/%d)" % [pulls, PULLS])
		await tw.finished
		return
	await tw.finished
	if _jade_on_hook != null:
		_jade_on_hook.visible = true
	var got: int = game.give_item(JADE, 1, false)
	if got <= 0:
		game._toast("Túi đầy rồi, chưa cầm thêm được viên ngọc.")
		pulls = PULLS - 1
		if _jade_on_hook != null:
			_jade_on_hook.visible = false
		return
	game._toast("Móc câu kéo lên một viên ngọc bích!")
	_glint_on = false
	_glint.visible = false
	stage = 3
