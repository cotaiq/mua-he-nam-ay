extends Node3D
# Lốc Gió Đồng Quê (L), the whirlwind. Replaces the pre-authored loc_gio_dong_que
# clip (it had its own baked 10 s motion and did not follow the child) with a
# funnel that is welded to the player: it grows from the ground over the first
# moments, spins up and gets denser through the 2.5-3 s of the skill, and at the
# end bursts outward (the hurl) while the debris flies off.
#
#   Whirlwind.start(game, target, radius, duration)   (static, pooled in a meta of `game`)
#   whirl.burst()   the hurl (PlayerSkills calls it where it hurls the enemies)
#   whirl.stop()    cut it short (the player fainted), it fades quickly
#   build_at / power_at / funnel_radius   pure curves (unit tested)
#
# Parts (all children of this node, so they follow it in local space):
#   funnel   3 translucent layers of one spiral-streak tube (vfx_whirl_funnel),
#            counter-rotating, with warm dust near the ground
#   ground   a dust swirl on the ground out to the gameplay radius and the
#            shock ring of the hurl (vfx_whirl_ground)
#   leaves / straw / dust   MultiMesh debris riding the helix (vfx_whirl_debris)
# Pure visuals: the pulls and the hurl are PlayerSkills._tick_whirl / Combat.

const WaterJet = preload("res://game/vfx/WaterJet.gd")
const FUNNEL_SHADER = preload("res://shaders/vfx_whirl_funnel.gdshader")
const GROUND_SHADER = preload("res://shaders/vfx_whirl_ground.gdshader")
const DEBRIS_SHADER = preload("res://shaders/vfx_whirl_debris.gdshader")

const BUILD_T := 0.9 # s for the funnel to stand up
const BURST_T := 1.1 # s the hurl lasts before the node is released
const TUBE_A := 40
const TUBE_H := 22
const FUNNEL_HEIGHT := 3.1
const LEAVES := 70
const STRAW := 50
const DUST := 64

# [r_base factor, r_top factor, height factor, spin, twist, seed, alpha, line_amt, soft_amt, cloud_tint]
const LAYERS := [
	[1.0, 1.0, 1.0, 5.0, 3.0, 0.0, 1.0, 1.0, 0.14, 0.0],
	[1.1, 0.78, 0.92, -6.4, -2.2, 3.1, 0.8, 0.85, 0.12, 0.0],
	[1.35, 1.12, 0.85, 3.6, 4.0, 6.3, 0.25, 0.0, 0.4, 1.0], # the dust cloud: a veil, not a wall
]

var game
var target: Node3D
var radius := 3.5
var duration := 2.5
var age := 0.0
var burst_t := -1.0
var freeze_age := 0.0
var active := false
var _funnels: Array = [] # {mi, mat}
var _ground_mat: ShaderMaterial
var _ground: MeshInstance3D
var _debris: Array = [] # {mi, mat}
var _stopped := false
var _rng := RandomNumberGenerator.new()
static var _tube_mesh: ArrayMesh = null


# ------------------------------------------------------------------ pure curves

# 0..1: how tall and wide the funnel has grown (ease-out over BUILD_T).
static func build_at(a: float) -> float:
	var x := clampf(a / BUILD_T, 0.0, 1.0)
	return 1.0 - (1.0 - x) * (1.0 - x)


# 0..1: how strong the whirl is (spin speed, opacity, the number of pieces
# shown): 0.35 at the start up to 1.0 at the end of the skill.
static func power_at(a: float, dur: float) -> float:
	return clampf(0.35 + 0.65 * a / maxf(dur, 0.1), 0.0, 1.0)


# The funnel's top radius for a gameplay radius (the dust swirl covers the rest).
static func funnel_radius(gameplay_radius: float) -> float:
	return clampf(gameplay_radius * 0.36, 1.2, 1.7)


# ------------------------------------------------------------------ spawning

static func start(g, tgt: Node3D, rad: float, dur: float) -> Node3D:
	if g == null or g.get("scene_root") == null or tgt == null:
		return null
	var w = null
	if g.has_meta("whirlwind_fx"):
		w = g.get_meta("whirlwind_fx")
	if not is_instance_valid(w):
		w = load("res://game/vfx/Whirlwind.gd").new()
		w.game = g
		g.scene_root.add_child(w)
		w._build()
		g.set_meta("whirlwind_fx", w)
	w.begin(tgt, rad, dur)
	return w


func begin(tgt: Node3D, rad: float, dur: float) -> void:
	target = tgt
	radius = rad
	duration = dur
	age = 0.0
	burst_t = -1.0
	freeze_age = 0.0
	_stopped = false
	active = true
	visible = true
	set_process(true)
	if tgt.is_inside_tree():
		global_position = tgt.global_position
	_configure()
	_push(0.0)


# The hurl: the funnel blows outward and the debris flies off.
func burst() -> void:
	if not active or burst_t >= 0.0:
		return
	burst_t = 0.0
	freeze_age = age


# Cuts the effect short (the player fainted): it blows away quickly.
func stop() -> void:
	if not active:
		return
	_stopped = true
	if burst_t < 0.0:
		burst_t = 0.0
		freeze_age = age
	burst_t = maxf(burst_t, BURST_T * 0.55)


# ------------------------------------------------------------------ building

func _build() -> void:
	_rng.randomize()
	var mesh := _tube()
	for i in LAYERS.size():
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.custom_aabb = AABB(Vector3(-9.0, -1.0, -9.0), Vector3(18.0, 12.0, 18.0))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := ShaderMaterial.new()
		m.shader = FUNNEL_SHADER
		mi.material_override = m
		add_child(mi)
		_funnels.append({"mi": mi, "mat": m})
	# the ground swirl
	_ground = MeshInstance3D.new()
	_ground.mesh = PlaneMesh.new()
	_ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ground_mat = ShaderMaterial.new()
	_ground_mat.shader = GROUND_SHADER
	_ground.material_override = _ground_mat
	_ground.position = Vector3(0.0, 0.14, 0.0)
	add_child(_ground)
	# debris: leaves, straw, dust
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	for spec in [[0.0, LEAVES, 1.0, 1.0], [1.0, STRAW, 0.9, 1.0], [2.0, DUST, 0.5, 0.85]]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = quad
		mm.instance_count = int(spec[1])
		var buf := PackedFloat32Array()
		buf.resize(int(spec[1]) * 16)
		for i in int(spec[1]):
			var o := i * 16
			buf[o + 0] = 1.0
			buf[o + 5] = 1.0
			buf[o + 10] = 1.0
			buf[o + 12] = float(i) / float(spec[1]) + _rng.randf() * 0.4 / float(spec[1]) # phase
			buf[o + 13] = _rng.randf() # speed factor
			buf[o + 14] = _rng.randf() # shell factor
			buf[o + 15] = _rng.randf() # seed
		mm.buffer = buf
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.custom_aabb = AABB(Vector3(-12.0, -1.0, -12.0), Vector3(24.0, 14.0, 24.0))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m2 := ShaderMaterial.new()
		m2.shader = DEBRIS_SHADER
		m2.set_shader_parameter("kind", float(spec[0]))
		m2.set_shader_parameter("height_scale", float(spec[2]))
		m2.set_shader_parameter("piece_size", float(spec[3]))
		mi.material_override = m2
		add_child(mi)
		_debris.append({"mi": mi, "mat": m2})
	visible = false
	set_process(false)


static func _tube() -> ArrayMesh:
	if _tube_mesh != null:
		return _tube_mesh
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	for i in range(TUBE_H + 1):
		var h := float(i) / float(TUBE_H)
		for j in range(TUBE_A + 1):
			var a := float(j) / float(TUBE_A)
			verts.append(Vector3(0.0, h, 0.0))
			uvs.append(Vector2(a, h))
			norms.append(Vector3(cos(a * TAU), 0.0, sin(a * TAU)))
	for i in range(TUBE_H):
		for j in range(TUBE_A):
			var a := i * (TUBE_A + 1) + j
			var b := a + TUBE_A + 1
			idx.append_array(PackedInt32Array([a, a + 1, b, a + 1, b + 1, b]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_tube_mesh = m
	return m


# Per-cast constants: the radii follow the skill's gameplay radius.
func _configure() -> void:
	var rt := funnel_radius(radius)
	for i in _funnels.size():
		var L: Array = LAYERS[i]
		var m: ShaderMaterial = _funnels[i].mat
		m.set_shader_parameter("r_base", 0.72 * float(L[0]) * clampf(radius / 3.5, 0.9, 1.3))
		m.set_shader_parameter("r_top", rt * float(L[1]))
		m.set_shader_parameter("height", FUNNEL_HEIGHT * float(L[2]))
		m.set_shader_parameter("spin", float(L[3]))
		m.set_shader_parameter("twist", float(L[4]))
		m.set_shader_parameter("seed", float(L[5]))
		m.set_shader_parameter("layer_alpha", float(L[6]))
		m.set_shader_parameter("line_amt", float(L[7]))
		m.set_shader_parameter("soft_amt", float(L[8]))
		m.set_shader_parameter("cloud_tint", float(L[9]))
	for d in _debris:
		var m2: ShaderMaterial = d.mat
		m2.set_shader_parameter("r_base", 0.72)
		m2.set_shader_parameter("r_top", rt)
		m2.set_shader_parameter("height", FUNNEL_HEIGHT)
		m2.set_shader_parameter("spin", 5.2)
	var side := radius * 1.2
	(_ground.mesh as PlaneMesh).size = Vector2(side * 2.0, side * 2.0)
	_ground_mat.set_shader_parameter("spin", 5.0)


func _push(delta_unused: float) -> void:
	var build := build_at(age)
	var pw := power_at(age, duration)
	var light := WaterJet.light_color(game)
	var lv := Vector3(light.r, light.g, light.b)
	for f in _funnels:
		var m: ShaderMaterial = f.mat
		m.set_shader_parameter("age", age)
		m.set_shader_parameter("build", build)
		m.set_shader_parameter("power", pw)
		m.set_shader_parameter("burst", burst_t)
		m.set_shader_parameter("light_col", lv)
	_ground_mat.set_shader_parameter("age", age)
	_ground_mat.set_shader_parameter("build", build)
	_ground_mat.set_shader_parameter("power", pw)
	_ground_mat.set_shader_parameter("burst", burst_t)
	_ground_mat.set_shader_parameter("light_col", lv)
	for d in _debris:
		var m2: ShaderMaterial = d.mat
		m2.set_shader_parameter("age", age)
		m2.set_shader_parameter("freeze_age", freeze_age)
		m2.set_shader_parameter("build", build)
		m2.set_shader_parameter("power", pw)
		m2.set_shader_parameter("burst", burst_t)
		m2.set_shader_parameter("light_col", lv)


func _process(delta: float) -> void:
	if not active:
		return
	if target != null and is_instance_valid(target) and target.is_inside_tree():
		global_position = target.global_position
	age += delta
	if burst_t >= 0.0:
		burst_t += delta
		if burst_t > BURST_T:
			active = false
			visible = false
			set_process(false)
			return
	elif age > duration + 1.5:
		burst() # nobody called the hurl: do not hang around
	_push(delta)
