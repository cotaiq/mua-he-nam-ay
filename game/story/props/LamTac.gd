extends Node3D
# game/story/props/LamTac.gd (plan 6, S8): the mountain side of the story "Sói đầu đàn".
#
#   - paw prints as big as a rice bowl in the earth by the hen yard (step 1, night);
#   - the loggers' camp in the valley behind the football ground: blue tarp tents, a fire,
#     a chainsaw on a stump, a heap of logs and the stumps of the felled forest;
#   - three loggers (Enemy kind "thief", outcome arrest: dazed, tied with E, led away by the
#     police like every crook; they only shove, they steal nothing, nobody is hurt);
#   - the den of the wolf cubs in the rock at the foot of the hill to the west, three sleeping
#     cubs, and the alpha (a puppet) who stands in front of them in the cutscene and stands on
#     the hillside, howls and goes at the end of the last one.
# What shows follows the story's state (the pure `camp_visible` ... below); nothing here writes
# state. The loggers are made again as long as the quest still needs them (a crook that woke
# up and ran off is replaced). Words are data (assets/data/stories/soi_dau_dan.json).

const Places = preload("res://game/Places.gd")
const CayGao = preload("res://game/story/props/CayGao.gd")
const StoryRules = preload("res://game/core/StoryRules.gd")
const Cutscene = preload("res://game/story/Cutscene.gd")
const WolfScript = preload("res://game/mountain/Wolf.gd")

const STORY_ID := "soi_dau_dan"
const Q := "story_soi_dau_dan_"
const BUILD_DELAY := 6
const LOGGERS := 3
const LOGGER_WAKE := 75.0 # m from the camp: the loggers are made while the child is this close
const LOGGER_MIN := 14.0 # m from the child: a logger is never made right under the child's nose
const LOGGER_TAG := "lam_tac" # the tag of the step's subdue events and of the loggers' meta "story_tag"
const KILL_GRACE := 4.0 # s after an arrest before a replacement is made (the quest counts it first)
const ALPHA_LENGTH := 2.35
const CUB_LENGTH := 0.8
const STUMP_COUNT := 18
const STUMP_RECT := Rect2(18.0, -238.0, 22.0, 26.0) # the felled ground: the bare hilltop and its shoulders (x, z, width, depth)
const FINALE_HOWL_SHOT := 4 # shot of cs_hoa_giai on which the alpha howls
const FINALE_LEAVE_SHOT := 7 # ... and on which it trots off
const FINALE_SHOW_SHOT := 3 # ... and where it appears on the hill
const WOOD_LIGHT := Color(0.78, 0.62, 0.4)
const WOOD_RING := Color(0.66, 0.48, 0.28)
const BARK := Color(0.24, 0.17, 0.12)

var game
var camp_pos := Vector3.INF
var den_pos := Vector3.INF
var guard_pos := Vector3.INF
var ridge_pos := Vector3.INF
var force := {} # captures / tests: {"prints"|"camp"|"stumps"|"den"|"cubs"|"alpha": bool} shown whatever the state says
var loggers: Array = []
var alpha_puppet: Dictionary = {} # {node, skel, howl, mode}
var cubs: Array = []
var force_ridge := false # captures: the alpha is on the hillside (the finale), whatever the state

var _wait := BUILD_DELAY
var _built := false
var _prints: Node3D
var _camp: Node3D
var _stumps: Node3D
var _den: Node3D
var _cubs_root: Node3D
var _fire_light: OmniLight3D = null
var _flicker := 0.0
var _poll := 0.0
var _logger_poll := 0.0
var _last_kill := -100.0
var _clock := 0.0
var _shouted := false
var _finale_t := -1.0
var _cum: Array = [] # start time of each shot of cs_hoa_giai
var _bodies: Array = []
var _stump_spots: Array = []
var _print_spots: Array = [] # Vector2: where the paw prints are (the lawn keeps off them)
var _coop_spot := Vector2.INF


func setup(g) -> Node3D:
	game = g
	name = "LamTac"
	return self


# ------------------------------------------------------------ pure rules (the story's state)

static func _q(st: Dictionary, i: int) -> Dictionary:
	return CayGao.quest_of(st, Q + str(i))


static func _qs(st: Dictionary, i: int) -> String:
	return str(_q(st, i).get("s", ""))


# The step the story is on: -1 not started, 5 done.
static func story_step(st: Dictionary) -> int:
	var s = st.get("story", {}).get(STORY_ID, {})
	if not (s is Dictionary) or (s as Dictionary).is_empty():
		return -1
	if bool(s.get("done", false)):
		return 5
	return int(s.get("step", 0))


static func done(st: Dictionary) -> bool:
	return story_step(st) >= 5


# Paw prints by the hen yard: the night of the howl and the day after.
static func prints_visible(st: Dictionary) -> bool:
	var s := story_step(st)
	return s == 1 or s == 2


# The camp stands from the day the child goes to look for it until the loggers are led away.
static func camp_visible(st: Dictionary) -> bool:
	var s := story_step(st)
	return s == 2 or s == 3


# The felled ground and the den in the rock stay for good once the child has been sent up.
static func stumps_visible(st: Dictionary) -> bool:
	return story_step(st) >= 2


static func den_visible(st: Dictionary) -> bool:
	return story_step(st) >= 2


# The cubs are seen from the moment the child heads for the den.
static func cubs_visible(st: Dictionary) -> bool:
	var s := story_step(st)
	if s >= 3:
		return true
	return s == 2 and (_qs(st, 2) == "done" or (_qs(st, 2) == "active" and int(_q(st, 2).get("step", 0)) >= 2))


# The alpha shows for the two cutscenes: in front of the den, then on the hillside.
static func alpha_mode(st: Dictionary) -> String:
	var s := story_step(st)
	if s == 3 and _qs(st, 3) == "done":
		return "guard"
	if s == 4 and _qs(st, 4) == "done":
		return "ridge"
	return ""


# The event a logger's arrest sends: the step "subdue thief, tag lam_tac" counts only this.
# `uid` keeps two arrests in one frame apart (the tracker merges equal waiting events).
static func logger_event(uid: int = 0) -> Dictionary:
	return {"type": "subdue", "kind": "thief", "tag": LOGGER_TAG, "uid": uid}


# How many loggers the quest still needs on the field.
static func loggers_wanted(st: Dictionary) -> int:
	if story_step(st) != 3 or _qs(st, 3) != "active":
		return 0
	return clampi(LOGGERS - int(_q(st, 3).get("n", 0)), 0, LOGGERS)


# The pieces of the camp: [name, offset x, offset z, yaw]. Two tents, the fire, the heap of logs.
const CAMP_LAYOUT := {
	"tent_a": [4.2, 1.6, 4.4],
	"tent_b": [3.9, -3.0, 4.9],
	"fire": [-0.6, 0.4, 0.0],
	"logs": [-4.0, -4.2, 0.4],
	"saw": [1.9, 2.6, 0.0],
	"crates": [-2.4, -2.8, 0.5],
	"pot": [-0.6, 0.4, 0.0],
}


# Where the loggers stand (they patrol a few metres round it): three places round the camp.
static func logger_spots(c: Vector3) -> Array:
	return [c + Vector3(0.0, 0.0, -2.3), c + Vector3(-3.4, 0.0, 2.0), c + Vector3(3.3, 0.0, -3.4)]


# A seeded scatter of stump spots inside the valley mouth and floor, clear of `avoid` circles
# ([x, z, r]) and of the footpath samples (Vector3, kept `path_r` off). `ok` is asked for the
# ground (slope): Callable(x, z) -> bool.
static func scatter_stumps(seed_value: int, n: int, avoid: Array, path: Array, path_r: float, ok: Callable) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var out: Array = []
	var tries := 0
	while out.size() < n and tries < 2500:
		tries += 1
		var x := rng.randf_range(STUMP_RECT.position.x, STUMP_RECT.end.x)
		var z := rng.randf_range(STUMP_RECT.position.y, STUMP_RECT.end.y)
		var bad := false
		for a in avoid:
			if Vector2(x - float(a[0]), z - float(a[1])).length() < float(a[2]):
				bad = true
				break
		if bad:
			continue
		for p in path:
			if Vector2(x - p.x, z - p.z).length() < path_r:
				bad = true
				break
		if bad:
			continue
		for q in out:
			if Vector2(x - q.x, z - q.y).length() < 2.6:
				bad = true
				break
		if bad or not bool(ok.call(x, z)):
			continue
		out.append(Vector2(x, z))
	return out


# ------------------------------------------------------------ the story, for the props

static func story_def(game) -> Dictionary:
	var include_test := false
	var svc = game.get("service") if game != null else null
	if svc != null:
		include_test = bool(svc.get_meta("include_test", false))
	return StoryRules.stories(include_test).get(STORY_ID, {})


# Plays one of the story's dialogues through the runner's dialogue box, unless a story piece
# is up. A coroutine; the caller may leave it running.
static func say(game, dialogue_id: String) -> void:
	var runner = game.get("story_runner") if game != null else null
	var def := story_def(game)
	var lines = def.get("dialogues", {}).get(dialogue_id, [])
	if runner == null or not (lines is Array) or (lines as Array).is_empty() or runner.ui_busy():
		return
	runner._ensure_dialogue()
	await runner.dialogue.play(lines, def.get("cast", {}))


static func first_line(game, dialogue_id: String) -> String:
	var lines = story_def(game).get("dialogues", {}).get(dialogue_id, [])
	if lines is Array and not (lines as Array).is_empty():
		return str(lines[0].get("text", ""))
	return ""


# ------------------------------------------------------------ helpers

func _mat(c: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _ground(x: float, z: float) -> float:
	return CayGao.ground_at(game, x, z)


func _mountains():
	return game.get("mountains") if game != null else null


func _slope_ok(x: float, z: float) -> bool:
	var m = _mountains()
	if m == null or not m.ok:
		return true
	return m.slope_at(x, z) < 0.55


func _mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, r_top: float, r_bot: float, h: float, mat: Material, pos: Vector3, rot := Vector3.ZERO, seg := 10) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = seg
	cm.rings = 1
	return _mesh(parent, cm, mat, pos, rot)


func _box(parent: Node3D, size: Vector3, mat: Material, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	return _mesh(parent, bm, mat, pos, rot)


func _ball(parent: Node3D, radius: float, squash: Vector3, mat: Material, pos: Vector3) -> MeshInstance3D:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 10
	sm.rings = 6
	var mi := _mesh(parent, sm, mat, pos)
	mi.scale = squash
	return mi


func _body_box(parent: Node3D, size: Vector3, pos: Vector3, yaw := 0.0) -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	sb.add_child(cs)
	sb.position = pos
	sb.rotation.y = yaw
	parent.add_child(sb)
	_bodies.append(sb)


func _body_cyl(parent: Node3D, r: float, h: float, pos: Vector3) -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = r
	sh.height = h
	cs.shape = sh
	sb.add_child(cs)
	sb.position = pos
	parent.add_child(sb)
	_bodies.append(sb)


func _solid(node: Node3D, on: bool) -> void:
	for sb in node.find_children("", "StaticBody3D", true, false):
		(sb as StaticBody3D).collision_layer = 1 if on else 0


# ------------------------------------------------------------ building

func _physics_process(delta: float) -> void:
	if not _built:
		if game == null or game.get("scene_root") == null:
			return
		_wait -= 1
		if _wait <= 0:
			_built = true
			build_world()
		return
	_clock += delta


func build_world() -> void:
	if game.get("realism") == null:
		return
	reparent(game.scene_root) # the game holds it until the village exists
	var c := Places.point("trai_lam_tac")
	camp_pos = Vector3(c.x, _ground(c.x, c.z), c.z)
	var d := Places.point("hang_soi_con")
	den_pos = Vector3(d.x, _ground(d.x, d.z), d.z)
	var g := Places.point("soi_dung")
	guard_pos = Vector3(g.x, _ground(g.x, g.z), g.z)
	var r := Places.point("soi_dinh")
	ridge_pos = Vector3(r.x, _ground(r.x, r.z), r.z)
	_prints = Node3D.new()
	_prints.name = "PawPrints"
	game.scene_root.add_child(_prints)
	_build_prints()
	var cp := Places.point("dau_chan")
	_build_coop(Vector3(cp.x, 0.0, cp.z + 5.4))
	_camp = Node3D.new()
	_camp.name = "LoggersCamp"
	game.scene_root.add_child(_camp)
	_build_camp()
	_stumps = Node3D.new()
	_stumps.name = "FelledForest"
	game.scene_root.add_child(_stumps)
	_build_stumps()
	_den = Node3D.new()
	_den.name = "WolfDen"
	game.scene_root.add_child(_den)
	_build_den()
	_cubs_root = Node3D.new()
	_cubs_root.name = "WolfCubs"
	game.scene_root.add_child(_cubs_root)
	_build_cubs()
	_build_alpha()
	for pp3 in _print_spots:
		CayGao.clear_plants(game, pp3.x, pp3.y, 0.5)
	if _coop_spot.is_finite():
		CayGao.clear_plants(game, _coop_spot.x, _coop_spot.y, 2.6)
	_filter_grass()
	var def := story_def(game)
	var t := 0.0
	for shot in def.get("scenes", {}).get("cs_hoa_giai", {}).get("shots", []):
		_cum.append(t)
		t += Cutscene.shot_length(shot)
	_cum.append(t)
	var combat = game.get("combat")
	if combat != null:
		combat.enemy_killed.connect(_on_killed)
	if game.has_method("register_interactable"):
		game.register_interactable(self)
	_apply_state()
	print("LAM TAC camp (%.1f, %.1f, %.1f) den (%.1f, %.1f, %.1f) stumps %d" % [camp_pos.x, camp_pos.y, camp_pos.z, den_pos.x, den_pos.y, den_pos.z, _stump_spots.size()])


# The lawn grass of the mountain keeps off the camp's bare earth (while the camp stands), the
# den's floor and the little plots; RealismGrass asks `road_filter` for every blade.
func _filter_grass() -> void:
	var rl = game.realism
	if rl == null or rl.grass == null or not ("road_filter" in rl.grass):
		return
	var before: Callable = rl.grass.road_filter
	var discs: Array = [[den_pos.x, den_pos.z, 3.4], [guard_pos.x, guard_pos.z, 2.2]]
	for i in 5:
		var pp := Places.point("o_cay_%d" % (i + 1))
		discs.append([pp.x, pp.z, 0.9])
	var kp := Places.point("kiem_lam_nui")
	discs.append([kp.x, kp.z, 2.4])
	for pp2 in _print_spots:
		discs.append([pp2.x, pp2.y, 0.6])
	if _coop_spot.is_finite():
		discs.append([_coop_spot.x, _coop_spot.y, 2.6])
	var camp := camp_pos
	rl.grass.road_filter = func(x: float, z: float) -> bool:
		if before.is_valid() and before.call(x, z):
			return true
		if _camp != null and _camp.visible and Vector2(x - camp.x, z - camp.z).length() < 5.4:
			return true
		for d in discs:
			if Vector2(x - float(d[0]), z - float(d[1])).length() < float(d[2]):
				return true
		return false
	rl.grass.set_density(rl.grass.density)


# --- the hen coop by the school's west wall (the game calls the place "chuồng gà"): a small wooden house on legs
# with a tin roof and a bamboo fence, and the paw prints leading away from it, north, towards the mountain

func _build_coop(at: Vector3) -> void:
	var coop := Node3D.new()
	coop.name = "HenCoop"
	game.scene_root.add_child(coop)
	coop.global_position = Vector3(at.x, _ground(at.x, at.z), at.z)
	_coop_spot = Vector2(at.x, at.z + 1.6)
	var wood := _mat(Color(0.5, 0.36, 0.2), 0.9)
	var dark := _mat(Color(0.3, 0.21, 0.12), 0.9)
	var tin := _mat(Color(0.48, 0.44, 0.4), 0.6)
	for sx in [-0.65, 0.65]:
		for sz in [-0.4, 0.4]:
			_cyl(coop, 0.05, 0.05, 0.5, dark, Vector3(sx, 0.25, sz), Vector3.ZERO, 6)
	_box(coop, Vector3(1.6, 0.06, 1.0), wood, Vector3(0.0, 0.52, 0.0))
	_box(coop, Vector3(1.5, 0.75, 0.9), wood, Vector3(0.0, 0.93, 0.0))
	_box(coop, Vector3(0.36, 0.42, 0.04), _mat(Color(0.05, 0.04, 0.03), 1.0), Vector3(0.35, 0.86, 0.46))
	_box(coop, Vector3(1.8, 0.04, 0.62), tin, Vector3(0.0, 1.47, 0.26), Vector3(0.42, 0.0, 0.0))
	_box(coop, Vector3(1.8, 0.04, 0.62), tin, Vector3(0.0, 1.47, -0.26), Vector3(-0.42, 0.0, 0.0))
	_box(coop, Vector3(0.3, 0.03, 0.8), dark, Vector3(0.35, 0.28, 0.85), Vector3(-0.5, 0.0, 0.0))
	# the fence: bamboo posts and two rails round a small yard in front (to the south)
	var yard := 3.2
	var bamboo := _mat(Color(0.72, 0.62, 0.32), 0.8)
	var posts: Array = []
	for i in 5:
		var u := -yard * 0.5 + yard * float(i) / 4.0
		posts.append(Vector3(u, 0.0, yard * 0.45 + 0.5))
	for j in 3:
		posts.append(Vector3(-yard * 0.5, 0.0, 0.5 + yard * 0.45 * float(j) / 2.0))
		posts.append(Vector3(yard * 0.5, 0.0, 0.5 + yard * 0.45 * float(j) / 2.0))
	for pz in posts:
		var gy := _ground(at.x + pz.x, at.z + pz.z) - coop.global_position.y
		_cyl(coop, 0.03, 0.035, 0.85, bamboo, Vector3(pz.x, gy + 0.42, pz.z), Vector3.ZERO, 6)
	for rail_y in [0.35, 0.7]:
		_cyl(coop, 0.02, 0.02, yard, bamboo, Vector3(0.0, rail_y, yard * 0.45 + 0.5), Vector3(0.0, 0.0, PI * 0.5), 5)
	_body_box(coop, Vector3(1.6, 1.6, 1.0), Vector3(0.0, 0.8, 0.0))


# --- paw prints: a bowl-sized pad with four toes, in a line leading north from the hen coop

func _build_prints() -> void:
	var p := Places.point("dau_chan")
	var pad := _mat(Color(0.13, 0.09, 0.06), 1.0)
	pad.cull_mode = BaseMaterial3D.CULL_DISABLED
	var n := 9
	for i in n:
		var side := 1.0 if i % 2 == 0 else -1.0
		var x := p.x + side * 0.22 + sin(float(i) * 0.7) * 0.25
		var z := p.z - 0.9 * float(i) + 4.0
		var y := _ground(x, z) + 0.04
		_print_spots.append(Vector2(x, z))
		var yaw := PI + sin(float(i) * 0.9) * 0.15 # walking north
		var root := Node3D.new()
		root.position = Vector3(x, y, z)
		root.rotation.y = yaw
		_prints.add_child(root)
		var palm := _cyl(root, 0.11, 0.11, 0.012, pad, Vector3.ZERO, Vector3.ZERO, 14)
		palm.scale = Vector3(1.0, 1.0, 1.25)
		for k in 4:
			var a := (float(k) - 1.5) * 0.5
			var toe := _cyl(root, 0.045, 0.045, 0.012, pad, Vector3(sin(a) * 0.17, 0.0, cos(a) * 0.21 + 0.06), Vector3.ZERO, 8)
			toe.scale = Vector3(0.8, 1.0, 1.2)


# --- the camp

func _tent(parent: Node3D, pos: Vector3, yaw: float, tone: float) -> void:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	parent.add_child(root)
	var tl := 3.0
	var tw := 2.3
	var th := 1.6
	var blue := Color(0.05, 0.24, 0.55) * tone
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# two roof panels, a back triangle and a front triangle
	var a := Vector3(-tw * 0.5, 0.0, -tl * 0.5)
	var b := Vector3(tw * 0.5, 0.0, -tl * 0.5)
	var c := Vector3(0.0, th, -tl * 0.5)
	var d := Vector3(-tw * 0.5, 0.0, tl * 0.5)
	var e := Vector3(tw * 0.5, 0.0, tl * 0.5)
	var f := Vector3(0.0, th, tl * 0.5)
	for tri in [[a, c, f], [a, f, d], [b, e, f], [b, f, c], [a, b, c]]:
		for v in tri:
			st.set_color(blue)
			st.add_vertex(v)
	st.generate_normals()
	var mesh := st.commit()
	var m := _mat(Color.WHITE, 0.85)
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh(root, mesh, m, Vector3.ZERO)
	# the dark open front and a ridge rope
	var front := SurfaceTool.new()
	front.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in [d, f, e]:
		front.add_vertex(v)
	front.generate_normals()
	var dark := _mat(Color(0.03, 0.04, 0.05), 1.0)
	dark.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh(root, front.commit(), dark, Vector3(0.0, 0.0, -0.02))
	_cyl(root, 0.03, 0.03, tl + 0.4, _mat(Color(0.75, 0.7, 0.55)), Vector3(0.0, th + 0.02, 0.0), Vector3(PI * 0.5, 0.0, 0.0), 6)
	for sx in [-1.0, 1.0]:
		_cyl(root, 0.025, 0.025, th + 0.4, _mat(BARK), Vector3(0.0, th * 0.5, sx * (tl * 0.5 + 0.05)), Vector3(0.0, 0.0, 0.0), 6)
	_body_box(parent, Vector3(tw, 1.2, tl), pos + Vector3(0.0, 0.6, 0.0), yaw)


func _build_camp() -> void:
	var c := camp_pos
	var cmp := CAMP_LAYOUT
	# trodden earth: rings of quads that follow the ground, and the grass tufts under it taken off
	CayGao.clear_plants(game, c.x, c.z, 5.6)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8101
	var segs := 32
	var rings := 6
	var radius := 5.2
	var grid: Array = []
	for ri in rings + 1:
		var row: Array = []
		var rr := radius * float(ri) / float(rings) * (1.0 + (rng.randf_range(-0.08, 0.1) if ri == rings else 0.0))
		for si in segs:
			var ang := TAU * float(si) / float(segs)
			var v := Vector2(cos(ang), sin(ang)) * rr
			var gy := _ground(c.x + v.x, c.z + v.y) - c.y + 0.07
			var shade := lerpf(0.9, 1.0, float(ri) / float(rings))
			row.append([Vector3(v.x, gy, v.y), Color(0.075, 0.055, 0.032) * shade if ri < rings - 1 else Color(0.07, 0.065, 0.035)])
		grid.append(row)
	for ri in rings:
		for si in segs:
			var s2 := (si + 1) % segs
			var a: Array = grid[ri][si]
			var b: Array = grid[ri][s2]
			var cc: Array = grid[ri + 1][si]
			var dd: Array = grid[ri + 1][s2]
			for tri in [[a, cc, b], [b, cc, dd]]:
				for vtx in tri:
					st.set_color(vtx[1])
					st.set_normal(Vector3.UP)
					st.add_vertex(vtx[0])
	var earth := MeshInstance3D.new()
	earth.mesh = st.commit()
	var em := _mat(Color.WHITE, 1.0)
	em.vertex_color_use_as_albedo = true
	em.cull_mode = BaseMaterial3D.CULL_DISABLED
	earth.material_override = em
	earth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	earth.position = c
	_camp.add_child(earth)
	# tents
	for key in ["tent_a", "tent_b"]:
		var o: Array = cmp[key]
		var p := c + Vector3(o[0], 0.0, o[1])
		p.y = _ground(p.x, p.z)
		_tent(_camp, p, o[2] + (0.0 if key == "tent_a" else 0.3), 1.0 if key == "tent_a" else 0.86)
	# the fire: ring of stones, charred logs, embers, a light
	var fo: Array = cmp["fire"]
	var fp := c + Vector3(fo[0], 0.0, fo[1])
	fp.y = _ground(fp.x, fp.z)
	var stone := _mat(Color(0.42, 0.4, 0.37), 0.95)
	for i in 9:
		var ang := TAU * float(i) / 9.0
		_ball(_camp, 0.17, Vector3(1.0, 0.7, 1.0), stone, fp + Vector3(cos(ang) * 0.62, 0.09, sin(ang) * 0.62))
	var charcoal := _mat(Color(0.06, 0.05, 0.045), 1.0)
	for i in 3:
		var ang := float(i) * 1.05 + 0.3
		_cyl(_camp, 0.06, 0.07, 0.8, charcoal, fp + Vector3(0.0, 0.16, 0.0), Vector3(PI * 0.5 - 0.15, ang, 0.0), 6)
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.55, 0.16)
	var flame := _cyl(_camp, 0.0, 0.16, 0.42, glow, fp + Vector3(0.0, 0.36, 0.0), Vector3.ZERO, 7)
	flame.name = "Flame"
	_fire_light = OmniLight3D.new()
	_fire_light.light_color = Color(1.0, 0.62, 0.3)
	_fire_light.light_energy = 1.3
	_fire_light.omni_range = 11.0
	_fire_light.omni_attenuation = 1.2
	_fire_light.shadow_enabled = false
	_fire_light.position = fp + Vector3(0.0, 0.9, 0.0)
	_camp.add_child(_fire_light)
	# a tripod and a blackened pot over the fire
	var wood := _mat(BARK, 0.9)
	for i in 3:
		var ang := TAU * float(i) / 3.0 + 0.5
		_cyl(_camp, 0.025, 0.03, 1.5, wood, fp + Vector3(cos(ang) * 0.35, 0.72, sin(ang) * 0.35), Vector3(sin(ang) * 0.32, 0.0, -cos(ang) * 0.32), 5)
	_cyl(_camp, 0.2, 0.17, 0.26, _mat(Color(0.09, 0.09, 0.1), 0.6), fp + Vector3(0.0, 0.7, 0.0), Vector3.ZERO, 12)
	# the heap of logs
	var lo: Array = cmp["logs"]
	var lp := c + Vector3(lo[0], 0.0, lo[1])
	lp.y = _ground(lp.x, lp.z)
	_log_pile(_camp, lp, lo[2])
	# a chainsaw on the biggest stump, a red can beside it
	var so: Array = cmp["saw"]
	var sp := c + Vector3(so[0], 0.0, so[1])
	sp.y = _ground(sp.x, sp.z)
	_cyl(_camp, 0.42, 0.5, 0.5, _mat(WOOD_RING), sp + Vector3(0.0, 0.25, 0.0), Vector3.ZERO, 14)
	_cyl(_camp, 0.4, 0.4, 0.02, _mat(WOOD_LIGHT), sp + Vector3(0.0, 0.51, 0.0), Vector3.ZERO, 14)
	_body_cyl(_camp, 0.45, 0.55, sp + Vector3(0.0, 0.27, 0.0))
	var saw := Node3D.new()
	saw.position = sp + Vector3(0.0, 0.55, 0.0)
	saw.rotation.y = 0.6
	_camp.add_child(saw)
	_box(saw, Vector3(0.22, 0.2, 0.38), _mat(Color(0.9, 0.42, 0.06), 0.5), Vector3(0.0, 0.1, -0.05))
	_box(saw, Vector3(0.05, 0.1, 0.62), _mat(Color(0.6, 0.6, 0.62), 0.35), Vector3(0.0, 0.1, 0.5))
	_box(saw, Vector3(0.06, 0.2, 0.2), _mat(Color(0.08, 0.08, 0.08), 0.7), Vector3(0.0, 0.18, -0.24))
	var can := _box(_camp, Vector3(0.3, 0.42, 0.16), _mat(Color(0.72, 0.1, 0.07), 0.5), sp + Vector3(0.75, 0.21, 0.35))
	can.rotation.y = 0.5
	# crates, a rolled mat, sawdust
	var co: Array = cmp["crates"]
	var cp := c + Vector3(co[0], 0.0, co[1])
	cp.y = _ground(cp.x, cp.z)
	_box(_camp, Vector3(0.9, 0.55, 0.6), _mat(Color(0.5, 0.36, 0.2)), cp + Vector3(0.0, 0.28, 0.0), Vector3(0.0, co[2], 0.0))
	_box(_camp, Vector3(0.7, 0.45, 0.5), _mat(Color(0.44, 0.31, 0.17)), cp + Vector3(0.2, 0.78, 0.05), Vector3(0.0, co[2] + 0.4, 0.0))
	_body_box(_camp, Vector3(1.0, 1.0, 0.7), cp + Vector3(0.0, 0.5, 0.0), co[2])
	var dust := _mat(Color(0.86, 0.72, 0.46), 1.0)
	for i in 6:
		var ang := float(i) * 1.1
		var dp := c + Vector3(cos(ang) * (1.6 + float(i) * 0.4), 0.0, sin(ang) * (1.4 + float(i) * 0.4))
		dp.y = _ground(dp.x, dp.z)
		_cyl(_camp, 0.0, 0.32, 0.12, dust, dp + Vector3(0.0, 0.06, 0.0), Vector3.ZERO, 8)


func _log_pile(parent: Node3D, base: Vector3, yaw: float) -> void:
	var root := Node3D.new()
	root.position = base
	root.rotation.y = yaw
	parent.add_child(root)
	var bark := _mat(BARK, 0.95)
	var cut := _mat(WOOD_LIGHT, 0.8)
	var rows := [[3, 0.0], [2, 0.25], [1, 0.5]]
	var y := 0.3
	for r in rows:
		var cnt: int = r[0]
		for i in cnt:
			var x: float = (float(i) - float(cnt - 1) * 0.5) * 0.62
			var lg := Node3D.new()
			lg.position = Vector3(x, y, 0.0)
			root.add_child(lg)
			_cyl(lg, 0.28, 0.28, 3.4, bark, Vector3.ZERO, Vector3(PI * 0.5, 0.0, 0.0), 10)
			_cyl(lg, 0.26, 0.26, 0.02, cut, Vector3(0.0, 0.0, 1.71), Vector3(PI * 0.5, 0.0, 0.0), 10)
			_cyl(lg, 0.26, 0.26, 0.02, cut, Vector3(0.0, 0.0, -1.71), Vector3(PI * 0.5, 0.0, 0.0), 10)
		y += 0.5
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(2.0, 1.2, 3.4)
	cs.shape = sh
	sb.add_child(cs)
	sb.position = Vector3(0.0, 0.6, 0.0)
	root.add_child(sb)
	_bodies.append(sb)


# --- the felled forest: stumps and a few lying trunks over the valley mouth and floor

func _build_stumps() -> void:
	var m = _mountains()
	var path: Array = m.trail if m != null and m.ok else []
	var avoid: Array = [[camp_pos.x, camp_pos.z, 7.5], [den_pos.x, den_pos.z, 7.0], [guard_pos.x, guard_pos.z, 4.0]]
	for i in 5:
		var pp := Places.point("o_cay_%d" % (i + 1))
		avoid.append([pp.x, pp.z, 3.2])
	var kp := Places.point("kiem_lam_nui")
	avoid.append([kp.x, kp.z, 3.0])
	_stump_spots = scatter_stumps(8102, STUMP_COUNT, avoid, path, 4.2, Callable(self, "_slope_ok"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 8103
	var bark := _mat(BARK, 0.95)
	var cut := _mat(WOOD_LIGHT, 0.85)
	var ring := _mat(WOOD_RING, 0.9)
	var body := StaticBody3D.new()
	body.name = "StumpBodies"
	_stumps.add_child(body)
	_bodies.append(body)
	for s in _stump_spots:
		var r := rng.randf_range(0.24, 0.46)
		var h := rng.randf_range(0.28, 0.6)
		var gy := _ground(s.x, s.y)
		var root := Node3D.new()
		root.position = Vector3(s.x, gy, s.y)
		root.rotation.y = rng.randf() * TAU
		_stumps.add_child(root)
		_cyl(root, r * 0.9, r * 1.25, h, bark, Vector3(0.0, h * 0.5 - 0.04, 0.0), Vector3.ZERO, 12)
		_cyl(root, r * 0.9, r * 0.9, 0.02, cut, Vector3(0.0, h - 0.03, 0.0), Vector3.ZERO, 12)
		_cyl(root, r * 0.55, r * 0.55, 0.021, ring, Vector3(0.0, h - 0.029, 0.0), Vector3.ZERO, 10)
		_cyl(root, r * 0.22, r * 0.22, 0.022, cut, Vector3(0.0, h - 0.028, 0.0), Vector3.ZERO, 8)
		var cs := CollisionShape3D.new()
		var sh := CylinderShape3D.new()
		sh.radius = r
		sh.height = h + 0.1
		cs.shape = sh
		cs.position = Vector3(s.x, gy + (h + 0.1) * 0.5 - 0.05, s.y)
		body.add_child(cs)
	# a few trunks lying where they fell, ends cut pale
	for i in 4:
		var s = _stump_spots[(i * 5) % maxi(_stump_spots.size(), 1)] if not _stump_spots.is_empty() else Vector2(-24.0, -205.0)
		var lp := Vector3(s.x + 1.8, 0.0, s.y + 1.2)
		lp.y = _ground(lp.x, lp.z)
		var lg := Node3D.new()
		lg.position = lp + Vector3(0.0, 0.3, 0.0)
		lg.rotation.y = rng.randf() * TAU
		_stumps.add_child(lg)
		var llen := rng.randf_range(4.0, 6.0)
		_cyl(lg, 0.26, 0.31, llen, bark, Vector3.ZERO, Vector3(PI * 0.5, 0.0, 0.0), 10)
		_cyl(lg, 0.25, 0.25, 0.02, cut, Vector3(0.0, 0.0, llen * 0.5 + 0.005), Vector3(PI * 0.5, 0.0, 0.0), 10)
		_cyl(lg, 0.3, 0.3, 0.02, cut, Vector3(0.0, 0.0, -llen * 0.5 - 0.005), Vector3(PI * 0.5, 0.0, 0.0), 10)
		var lb := StaticBody3D.new()
		var lcs := CollisionShape3D.new()
		var lsh := BoxShape3D.new()
		lsh.size = Vector3(0.6, 0.6, llen)
		lcs.shape = lsh
		lb.add_child(lcs)
		lg.add_child(lb)
		_bodies.append(lb)


# --- the den: a hollow in the rock at the west rim of the hilltop, open to the east, a bed of dry leaves

func _build_den() -> void:
	var p := den_pos
	var rock_a := _mat(Color(0.46, 0.42, 0.36), 0.97)
	var rock_b := _mat(Color(0.38, 0.35, 0.3), 0.97)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8104
	CayGao.clear_plants(game, p.x, p.z, 3.6)
	CayGao.clear_plants(game, guard_pos.x, guard_pos.z, 2.6)
	# a horseshoe of boulders: the back to the west, the arms to the north and south, the mouth to the east
	var boulders := [[-2.2, 0.0, 1.8, 1.7], [-1.6, -1.6, 1.5, 1.4], [-1.6, 1.6, 1.5, 1.4], [-0.1, -2.3, 1.3, 1.2], [-0.1, 2.3, 1.3, 1.2], [-2.7, -0.9, 1.4, 1.3], [-2.7, 0.9, 1.3, 1.2]]
	for b in boulders:
		var r: float = b[2]
		var at := p + Vector3(b[0], 0.0, b[1])
		at.y = _ground(at.x, at.z) + b[3] * 0.3
		var node := _ball(_den, r, Vector3(1.0, b[3] / r * 0.75, 1.05), rock_a if rng.randf() < 0.5 else rock_b, at)
		node.rotation.y = rng.randf() * TAU
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var sh := SphereShape3D.new()
		sh.radius = r * 0.85
		cs.shape = sh
		sb.add_child(cs)
		sb.position = at
		_den.add_child(sb)
		_bodies.append(sb)
	# the dark hollow behind, and the bed of dry leaves and moss
	var hollow := _mat(Color(0.015, 0.012, 0.01), 1.0)
	var hp := p + Vector3(-1.2, 0.0, 0.0)
	_ball(_den, 1.4, Vector3(0.6, 0.75, 1.15), hollow, Vector3(hp.x, _ground(hp.x, hp.z) + 0.5, hp.z))
	var bed := _mat(Color(0.42, 0.3, 0.16), 1.0)
	_cyl(_den, 1.5, 1.5, 0.06, bed, p + Vector3(0.0, 0.05, 0.0), Vector3.ZERO, 16)
	var leaf := _mat(Color(0.55, 0.34, 0.12), 1.0)
	for i in 12:
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.2, 1.3)
		_box(_den, Vector3(0.14, 0.01, 0.09), leaf, p + Vector3(cos(a) * d, 0.09, sin(a) * d), Vector3(0.0, rng.randf() * TAU, 0.0))
	# ferns at the mouth: a few spiky fronds each
	var fern := _mat(Color(0.12, 0.3, 0.09), 0.9)
	for i in 5:
		var a := rng.randf_range(-0.9, 0.9)
		var fp := p + Vector3(2.4 + cos(a) * 0.5, 0.0, sin(a) * 1.6)
		var gy := _ground(fp.x, fp.z)
		for k in 6:
			var ang := TAU * float(k) / 6.0 + rng.randf()
			_cyl(_den, 0.0, 0.05, 0.5, fern, Vector3(fp.x + cos(ang) * 0.14, gy + 0.22, fp.z + sin(ang) * 0.14), Vector3(sin(ang) * 0.6, 0.0, -cos(ang) * 0.6), 4)
	# a few small stones on the way in
	for i in 5:
		var sp := p + Vector3(rng.randf_range(1.6, 3.6), 0.0, rng.randf_range(-2.0, 2.0))
		_ball(_den, rng.randf_range(0.16, 0.3), Vector3(1.0, 0.65, 1.0), rock_b, Vector3(sp.x, _ground(sp.x, sp.z) + 0.05, sp.z))


func _wolf_model(node: Node3D, length: float, tint: Color) -> Skeleton3D:
	var fauna = game.realism.fauna
	if fauna == null:
		return null
	return fauna.add_wolf(node, length, tint, 1.4)


func _build_cubs() -> void:
	var spots := [Vector3(-0.6, 0.0, 0.5), Vector3(0.7, 0.0, 0.2), Vector3(0.0, 0.0, 1.1)]
	var yaws := [0.6, -0.4, 2.2]
	for i in 3:
		var node := Node3D.new()
		node.name = "Cub%d" % i
		_cubs_root.add_child(node)
		var pos: Vector3 = den_pos + spots[i]
		pos.y = _ground(pos.x, pos.z) + 0.05
		node.global_position = pos
		node.rotation.y = yaws[i]
		var skel := _wolf_model(node, CUB_LENGTH, Color(1.22, 1.18, 1.12))
		cubs.append({"node": node, "skel": skel})


func _build_alpha() -> void:
	var node := Node3D.new()
	node.name = "AlphaPuppet"
	node.visible = false
	game.scene_root.add_child(node)
	var skel := _wolf_model(node, ALPHA_LENGTH, Color(1.02, 1.0, 1.04))
	var howl = null
	if skel != null:
		howl = WolfScript.HowlPose.new()
		howl.name = "HowlPose"
		howl.pivot = node
		skel.add_child(howl)
	alpha_puppet = {"node": node, "skel": skel, "howl": howl, "mode": "", "howl_w": 0.0}
	node.global_position = guard_pos
	node.rotation.y = PI * 0.5


# ------------------------------------------------------------ what shows

func _shown(key: String, natural: bool) -> bool:
	return bool(force[key]) if force.has(key) else natural


func _apply_state() -> void:
	if not _built:
		return
	var st := CayGao.states(game)
	_prints.visible = _shown("prints", prints_visible(st))
	var camp_on := _shown("camp", camp_visible(st))
	if camp_on != _camp.visible:
		_camp.visible = camp_on
		var rl = game.realism
		if rl != null and rl.grass != null:
			rl.grass.set_density(rl.grass.density) # the lawn grows back (or leaves) where the camp is
	_camp.visible = camp_on
	_solid(_camp, camp_on)
	var stumps_on := _shown("stumps", stumps_visible(st))
	_stumps.visible = stumps_on
	_solid(_stumps, stumps_on)
	var den_on := _shown("den", den_visible(st))
	_den.visible = den_on
	_solid(_den, den_on)
	_cubs_root.visible = _shown("cubs", cubs_visible(st))
	var mode := alpha_mode(st)
	if force.has("alpha"):
		mode = "guard" if bool(force.alpha) else ""
	if force_ridge:
		mode = "ridge"
	_set_alpha_mode(mode)


func _set_alpha_mode(mode: String) -> void:
	if alpha_puppet.is_empty():
		return
	var node: Node3D = alpha_puppet.node
	if str(alpha_puppet.mode) == mode:
		return
	alpha_puppet.mode = mode
	_finale_t = 0.0 if mode == "ridge" else -1.0
	match mode:
		"guard":
			node.visible = true
			node.global_position = guard_pos
			node.rotation.y = PI * 0.5 + 0.15
			alpha_puppet.howl_w = 0.0
		"ridge":
			node.visible = false
			node.global_position = ridge_pos
			var plot := Places.point("o_cay_3")
			node.rotation.y = atan2(plot.x - ridge_pos.x, plot.z - ridge_pos.z) # looks across at the plots
			alpha_puppet.howl_w = 0.0
		_:
			node.visible = false


func _on_killed(e) -> void:
	if e in loggers:
		_last_kill = _clock
		# the story's step counts only its own loggers: a tagged subdue event (the tracker's
		# plain "subdue thief" for the same arrest counts for the other quests, not this one)
		var tr = game.get("quest_tracker") if game != null else null
		if tr != null:
			tr.notify(logger_event(e.get_instance_id()))


func _process(delta: float) -> void:
	if not _built:
		return
	_flicker += delta
	if _fire_light != null and _camp.visible:
		_fire_light.light_energy = 1.2 + 0.35 * sin(_flicker * 13.0) * sin(_flicker * 5.3) + 0.15 * sin(_flicker * 31.0)
	_poll += delta
	if _poll >= 1.0:
		_poll = 0.0
		_apply_state()
	_logger_poll += delta
	if _logger_poll >= 1.0:
		_logger_poll = 0.0
		_tick_loggers()
	_tick_alpha(delta)
	_tick_cubs(delta)


# --- the alpha puppet: pitched onto the ground; in the finale it appears, howls, trots away

func _puppet_ground(node: Node3D, delta: float) -> void:
	var p := node.global_position
	var f := Vector3(sin(node.rotation.y), 0.0, cos(node.rotation.y))
	var half := ALPHA_LENGTH * 0.36
	var g0 := _ground(p.x, p.z)
	var gf := _ground(p.x + f.x * half, p.z + f.z * half)
	var gb := _ground(p.x - f.x * half, p.z - f.z * half)
	node.global_position.y = g0
	var pitch := clampf(-atan2(gf - gb, half * 2.0), -0.6, 0.6)
	node.rotation.x = lerp_angle(node.rotation.x, pitch, minf(1.0, delta * 8.0))


func _tick_alpha(delta: float) -> void:
	if alpha_puppet.is_empty():
		return
	var node: Node3D = alpha_puppet.node
	if not node.visible and str(alpha_puppet.mode) != "ridge":
		return
	var howl = alpha_puppet.howl
	var want_howl := 0.0
	if str(alpha_puppet.mode) == "ridge":
		_finale_t += delta
		var show_t: float = _cum[FINALE_SHOW_SHOT] if _cum.size() > FINALE_SHOW_SHOT else 0.0
		var howl_t: float = _cum[FINALE_HOWL_SHOT] if _cum.size() > FINALE_HOWL_SHOT else 0.0
		var leave_t: float = _cum[FINALE_LEAVE_SHOT] if _cum.size() > FINALE_LEAVE_SHOT else 0.0
		if force_ridge:
			show_t = 0.0
			howl_t = 1e9
			leave_t = 1e9
		node.visible = _finale_t >= show_t
		if _finale_t >= howl_t and _finale_t < howl_t + 4.5:
			want_howl = 1.0
		if _finale_t >= leave_t:
			# trots off up the hill to the north-west, away from the child
			var dir := Vector3(-1.0, 0.0, -0.45).normalized()
			node.rotation.y = lerp_angle(node.rotation.y, atan2(dir.x, dir.z), minf(1.0, delta * 3.0))
			node.global_position += dir * 2.6 * delta
			if _finale_t > leave_t + 9.0:
				node.visible = false
	if howl != null:
		alpha_puppet.howl_w = move_toward(float(alpha_puppet.howl_w), want_howl, delta * 2.0)
		howl.weight = float(alpha_puppet.howl_w)
	if node.visible:
		_puppet_ground(node, delta)


func _tick_cubs(delta: float) -> void:
	if not _cubs_root.visible:
		return
	var pl = _player()
	for i in cubs.size():
		var n: Node3D = cubs[i].node
		if pl != null:
			var d: Vector3 = pl - n.global_position
			if Vector2(d.x, d.z).length() < 9.0:
				n.rotation.y = lerp_angle(n.rotation.y, atan2(d.x, d.z), minf(1.0, delta * 1.2))


func _player():
	var pl = game.get("player") if game != null else null
	if pl == null or not (pl is Node3D):
		return null
	return pl.global_position if pl.is_inside_tree() else pl.position


# --- the loggers

func _live_loggers() -> int:
	var n := 0
	for e in loggers.duplicate():
		if not is_instance_valid(e):
			loggers.erase(e)
			continue
		if e.is_queued_for_deletion():
			loggers.erase(e)
			continue
		var fleeing: bool = bool(e.get("fleeing")) if e.get("fleeing") != null else false
		if (e.is_alive() and not fleeing) or int(e.state) == 9 or int(e.state) == 10: # STUNNED / TIED
			n += 1
	return n


func _tick_loggers() -> void:
	var enemies = game.get("enemies")
	if enemies == null:
		return
	var st := CayGao.states(game)
	var want := loggers_wanted(st)
	var pp = _player()
	if want <= 0 or pp == null:
		# nothing to do: the ones that are left (a story reloaded, a quest given up) go
		for e in loggers.duplicate():
			if is_instance_valid(e) and e.is_alive():
				enemies.enemies.erase(e)
				e.despawn()
			loggers.erase(e)
		return
	if Vector2(pp.x - camp_pos.x, pp.z - camp_pos.z).length() > LOGGER_WAKE:
		return
	var live := _live_loggers()
	if live >= want or _clock - _last_kill < KILL_GRACE:
		_maybe_shout(pp)
		return
	var spots := logger_spots(camp_pos)
	for i in spots.size():
		if live >= want:
			break
		var s: Vector3 = spots[i]
		s.y = _ground(s.x, s.z)
		if Vector2(pp.x - s.x, pp.z - s.z).length() < LOGGER_MIN:
			continue
		if _logger_near(s):
			continue
		var e = enemies.spawn("thief", s)
		# a logger, not a pickpocket: it steals nothing (only shoves) and has its own name
		e.cfg = (e.cfg as Dictionary).duplicate()
		e.cfg.erase("steal")
		e.cfg["name"] = "Lâm tặc"
		e.name = "Enemy Lâm tặc"
		e.set_meta("story_tag", LOGGER_TAG)
		loggers.append(e)
		live += 1
	_maybe_shout(pp)


func _logger_near(p: Vector3) -> bool:
	for e in loggers:
		if is_instance_valid(e) and e.is_alive() and e.global_position.distance_to(p) < 2.0:
			return true
	return false


# A logger tells the child to keep away, once, in a floating word (the words are the story's).
func _maybe_shout(pp: Vector3) -> void:
	if _shouted:
		return
	for e in loggers:
		if is_instance_valid(e) and e.is_alive() and e.global_position.distance_to(pp) < 13.0:
			_shouted = true
			e._say(first_line(game, "lam_tac_nghi"), Color(1.0, 0.75, 0.4))
			return


# ------------------------------------------------------------ interactable: the cubs

func priority() -> int:
	return 12


func _near_cubs() -> bool:
	var pp = _player()
	if pp == null or not _cubs_root.visible or not _built:
		return false
	return Vector2(pp.x - den_pos.x, pp.z - den_pos.z).length() < 3.6


func prompt() -> String:
	if _near_cubs() and not CayGao.talking(game) and loggers_wanted(CayGao.states(game)) == 0:
		return "E · Ngắm sói con"
	return ""


func interact() -> bool:
	if not _near_cubs() or CayGao.talking(game) or loggers_wanted(CayGao.states(game)) > 0:
		return false
	say(game, "soi_con")
	return true
