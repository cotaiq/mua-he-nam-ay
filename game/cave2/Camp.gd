extends Node3D
# The rest camp of Hang Bí Mật (plan 4a, K4): a paper lantern on a flat stone,
# a woven mat and a ring of hearth stones by the cave's first bend (the
# bake's anchors.lantern / anchors.camp). E next to the lantern rests: hp,
# stamina and chi come back full, the game is saved, and the visit is
# remembered as the flag cave2_camp through the service, so a child who
# faints in the cave wakes up here (SceneRebuilder.respawn_point) instead of
# at home. Registered with game.register_interactable (prompt / interact).

const Events = preload("res://game/core/Events.gd")
const ACTION := "cave2_camp"
const REACH := 2.5 # metres from the lantern or from the mat (where a fainted child wakes)
const COOLDOWN := 120.0 # seconds of real time between two full rests
const LIGHT_COLOR := Color(1.0, 0.72, 0.4)
const LIGHT_RANGE := 7.0
const LIGHT_ENERGY := 1.6
const LANTERN_UP := 0.95 # the flame's height over the floor

var game
var cave
var lantern := Vector3.ZERO # on the floor, by the stone
var camp := Vector3.ZERO # where a child who faints wakes
var light: OmniLight3D
var _t := 0.0
var _last_rest := -INF # real seconds of the last full rest
var _fake_now := -1.0 # tests: the clock, when >= 0


# The service side: remembers the visit and says so. Pure state, no nodes.
static func register(service) -> void:
	service.register(ACTION, _rest)


static func _rest(_svc, _p: Dictionary) -> Dictionary:
	return {"ok": true, "events": [Events.flag(ACTION, true), Events.toast("Nghỉ ở trại. Sức khỏe hồi đầy, đã lưu.")]}


func setup(g, c) -> void:
	game = g
	cave = c
	name = "Trại nghỉ"
	var la = c.anchor("lantern")
	var ca = c.anchor("camp")
	if la == null or ca == null:
		push_warning("Camp: the bake has no lantern / camp anchors")
		return
	lantern = _floor_of(Vector3(float(la[0]), float(la[1]), float(la[2])))
	camp = _floor_of(Vector3(float(ca[0]), float(ca[1]), float(ca[2])))
	_build()


func _floor_of(p: Vector3) -> Vector3:
	var f: float = cave.floor_at(p.x, p.z) if cave != null else NAN
	if not is_nan(f):
		p.y = f
	return p


func _mat(col: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m


func _add(mesh: Mesh, m: Material, pos: Vector3, rot_y := 0.0, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.rotation.y = rot_y
	mi.scale = scl
	add_child(mi)
	return mi


func _build() -> void:
	var stone := _mat(Color(0.36, 0.34, 0.31))
	# a flat stone the lantern stands on
	var slab := CylinderMesh.new()
	slab.top_radius = 0.34
	slab.bottom_radius = 0.42
	slab.height = 0.34
	slab.radial_segments = 9
	_add(slab, stone, lantern + Vector3(0.0, 0.17, 0.0), 0.4)
	# the lantern: a paper body, a dark cap and base, a glowing core
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(1.0, 0.8, 0.5)
	glow.emission_enabled = true
	glow.emission = LIGHT_COLOR
	glow.emission_energy_multiplier = 3.0
	var body := CylinderMesh.new()
	body.top_radius = 0.1
	body.bottom_radius = 0.1
	body.height = 0.34
	body.radial_segments = 10
	_add(body, glow, lantern + Vector3(0.0, 0.34 + 0.2, 0.0))
	var core := SphereMesh.new()
	core.radius = 0.17
	core.height = 0.34
	core.radial_segments = 12
	core.rings = 6
	_add(core, glow, lantern + Vector3(0.0, 0.34 + 0.2, 0.0))
	var iron := _mat(Color(0.12, 0.1, 0.09), 0.6)
	var cap := CylinderMesh.new()
	cap.top_radius = 0.04
	cap.bottom_radius = 0.14
	cap.height = 0.1
	cap.radial_segments = 10
	_add(cap, iron, lantern + Vector3(0.0, 0.34 + 0.42, 0.0))
	var foot := CylinderMesh.new()
	foot.top_radius = 0.12
	foot.bottom_radius = 0.12
	foot.height = 0.05
	foot.radial_segments = 10
	_add(foot, iron, lantern + Vector3(0.0, 0.34 + 0.025, 0.0))
	light = OmniLight3D.new()
	light.name = "Đèn lồng trại"
	light.light_color = LIGHT_COLOR
	light.omni_range = LIGHT_RANGE
	light.light_energy = LIGHT_ENERGY
	light.shadow_enabled = false
	light.light_cull_mask = 0xFFFFF # the cave rock too, and the dark layer (render layer 20)
	light.position = lantern + Vector3(0.0, LANTERN_UP, 0.0)
	add_child(light)
	# the mat, a thin box of straw colour, and the hearth stones round a dead fire
	var mat_pos := camp + Vector3(-0.2, 0.03, 0.4)
	var mat_mesh := BoxMesh.new()
	mat_mesh.size = Vector3(1.0, 0.05, 1.9)
	var reed := _add(mat_mesh, _mat(Color(0.5, 0.42, 0.24)), mat_pos, 0.25)
	reed.name = "Chiếu"
	var ring := 7
	var pit := camp + Vector3(1.7, 0.0, -0.5)
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 0.5
	rock_mesh.height = 1.0
	rock_mesh.radial_segments = 8
	rock_mesh.rings = 4
	for i in ring:
		var a := TAU * float(i) / float(ring)
		var p := pit + Vector3(cos(a) * 0.45, 0.06, sin(a) * 0.45)
		_add(rock_mesh, stone, p, a * 1.7, Vector3(0.2, 0.13, 0.17) * (1.0 + 0.2 * sin(a * 3.0)))
	var ash := CylinderMesh.new()
	ash.top_radius = 0.34
	ash.bottom_radius = 0.34
	ash.height = 0.03
	ash.radial_segments = 10
	_add(ash, _mat(Color(0.1, 0.09, 0.09)), pit + Vector3(0.0, 0.015, 0.0))


func _process(delta: float) -> void:
	if light == null:
		return
	_t += delta
	light.light_energy = LIGHT_ENERGY * (1.0 + 0.08 * sin(_t * 9.0) + 0.05 * sin(_t * 23.0 + 1.3))


# False when the bake gave no anchors: lantern and camp are still (0, 0, 0),
# which is the village, so nobody may rest "at" them.
func has_anchors() -> bool:
	return lantern != Vector3.ZERO


func _now() -> float:
	return _fake_now if _fake_now >= 0.0 else float(Time.get_ticks_msec()) / 1000.0


func _near() -> bool:
	if not has_anchors() or game == null or game.player == null:
		return false
	var p: Vector3 = game.player.global_position
	return p.distance_to(lantern) < REACH or (camp != Vector3.ZERO and p.distance_to(camp) < REACH)


func prompt() -> String:
	return "E · Nghỉ ở trại" if _near() else ""


# Synchronous (the interact loop does not await it): a full rest at most once
# per COOLDOWN; the service round trip and the healing run as a coroutine
# started here. Returns true when E was taken (rested or told to wait).
func interact() -> bool:
	if not _near():
		return false
	var wait := COOLDOWN - (_now() - _last_rest)
	if wait > 0.0:
		if game.has_method("_toast"):
			game._toast("Con vừa nghỉ xong rồi, đợi thêm %d giây nữa nhé." % ceili(wait))
		return true
	_last_rest = _now() # before the coroutine: a second press cannot slip in
	Callable(self, "_rest_run").call() # fire-and-forget coroutine
	return true


func _rest_run() -> void:
	if game.service != null:
		var r: Dictionary = await game.service.request(ACTION)
		if not bool(r.get("ok", false)):
			_last_rest = -INF
			return
	var st = game.stats
	if st != null:
		st.hp = st.max_hp()
		st.stamina = st.max_stamina()
		if "chi" in st:
			st.chi = st.max_chi()
		if st.has_signal("changed"):
			st.changed.emit()
	if game.has_method("save_now"):
		game.save_now()
