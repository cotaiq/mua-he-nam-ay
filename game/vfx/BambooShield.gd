extends Node3D
# Lá Chắn Tre Xanh (G). Replaces the pack's flat neon cage: a ring of real
# bamboo culms shoots up out of the ground round the child (lit, jointed, a
# tuft of leaves at the top), a clear jade dome of energy rises inside them,
# and a few leaves circle slowly. A blow the shield takes sends a ripple over
# the dome from the side it came from; when the shield runs out the culms sink
# back into the ground, or shatter into leaves if it was broken.
#
#   BambooShield.start(parent, target)   the node follows `target` by itself
#   shield.struck(from_world)            ripple (Combat calls it via PlayerSkills)
#   shield.stop(broken)                  sink back (or burst) and free itself
#   rise_at(t, delay) / sink_at(t)       pure curves (tested)
# Pure visuals: Combat owns the absorb amount and the 5 s.

const VfxTex = preload("res://game/vfx/VfxTex.gd")
const DOME_SHADER = preload("res://shaders/vfx_bamboo_dome.gdshader")

const CULMS := 11
const RING_R := 0.74
const RISE_T := 0.38
const STAGGER := 0.025
const SINK_T := 0.32
const NODE_STEP := 0.27
const SIDES := 8

var target: Node3D
var age := 0.0
var _ending := -1.0 # s since stop()
var _broken := false
var _culms: Array = [] # {node, delay, height}
var _dome: MeshInstance3D
var _dome_mat: ShaderMaterial
var _leaves: CPUParticles3D
var _light: OmniLight3D
var _hit_t := 9.0
static var _culm_mat: StandardMaterial3D = null
static var _leaf_mat: StandardMaterial3D = null


# ------------------------------------------------------------------ pure curves

# 0..1(+overshoot): how far culm `delay` has shot up at time t.
static func rise_at(t: float, delay: float) -> float:
	var x := clampf((t - delay) / RISE_T, 0.0, 1.0)
	var c1 := 1.9
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(x - 1.0, 3.0) + c1 * pow(x - 1.0, 2.0) if x > 0.0 else 0.0


# 1..0 while the culms sink back after stop().
static func sink_at(t: float) -> float:
	var x := clampf(t / SINK_T, 0.0, 1.0)
	return 1.0 - x * x


# ------------------------------------------------------------------ spawning

static func start(parent: Node, who: Node3D) -> Node3D:
	var fx: Node3D = load("res://game/vfx/BambooShield.gd").new()
	fx.name = "BambooShield"
	fx.target = who
	parent.add_child(fx)
	if is_instance_valid(who) and who.is_inside_tree():
		fx.global_position = who.global_position
	return fx


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	if _culm_mat == null:
		_culm_mat = StandardMaterial3D.new()
		_culm_mat.vertex_color_use_as_albedo = true
		_culm_mat.roughness = 0.5
		_culm_mat.rim_enabled = true
		_culm_mat.rim = 0.12
		_culm_mat.rim_tint = 0.3
		_culm_mat.emission_enabled = true # a whisper of jade, not a glowing stick
		_culm_mat.emission = Color(0.04, 0.14, 0.05)
		_culm_mat.emission_energy_multiplier = 0.35
		_leaf_mat = StandardMaterial3D.new()
		_leaf_mat.albedo_texture = VfxTex.leaf()
		_leaf_mat.albedo_color = Color(0.42, 0.66, 0.24)
		_leaf_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		_leaf_mat.alpha_scissor_threshold = 0.4
		_leaf_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_leaf_mat.roughness = 0.6
		_leaf_mat.backlight_enabled = true
		_leaf_mat.backlight = Color(0.35, 0.5, 0.15)
	var start_a := rng.randf() * TAU
	for i in CULMS:
		var a := start_a + TAU * float(i) / float(CULMS) + rng.randf_range(-0.12, 0.12)
		var r := RING_R * rng.randf_range(0.92, 1.08)
		var h := rng.randf_range(1.45, 2.05)
		var thick := rng.randf_range(0.04, 0.056)
		var pivot := Node3D.new()
		pivot.position = Vector3(cos(a) * r, 0.0, sin(a) * r)
		# lean a little outward and to the side, like a real clump
		var out := Vector3(cos(a), 0.0, sin(a))
		pivot.basis = Basis(out.cross(Vector3.UP).normalized(), -rng.randf_range(0.05, 0.14)) * Basis(Vector3.UP, rng.randf() * TAU)
		pivot.scale = Vector3(1.0, 0.001, 1.0)
		add_child(pivot)
		var culm := MeshInstance3D.new()
		culm.mesh = _culm_mesh(h, thick, rng)
		culm.material_override = _culm_mat
		culm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		pivot.add_child(culm)
		_add_leaves(pivot, h, rng)
		_culms.append({"node": pivot, "delay": STAGGER * float(i), "h": h})
	# the dome
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 40
	sphere.rings = 24
	_dome = MeshInstance3D.new()
	_dome.mesh = sphere
	_dome_mat = ShaderMaterial.new()
	_dome_mat.shader = DOME_SHADER
	_dome.material_override = _dome_mat
	_dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dome.scale = Vector3(1.85, 2.3, 1.85)
	_dome.position = Vector3(0.0, 1.12, 0.0)
	add_child(_dome)
	_leaves = _make_leaves()
	add_child(_leaves)
	_light = OmniLight3D.new()
	_light.light_color = Color(0.55, 1.0, 0.6)
	_light.omni_range = 3.2
	_light.light_energy = 0.0
	_light.shadow_enabled = false
	_light.position = Vector3(0.0, 1.0, 0.0)
	add_child(_light)
	_sync()


# A jointed culm along +Y: a slightly swollen ring at every node, greener
# between them and a pale band just under each node, tapering to the tip.
func _culm_mesh(h: float, r: float, rng: RandomNumberGenerator) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var green := Color(0.2, 0.36, 0.09).lerp(Color(0.3, 0.42, 0.12), rng.randf())
	var rows: Array = [] # [y, radius, colour]
	var y := 0.0
	var first := rng.randf_range(0.08, 0.2)
	var nodes: Array = []
	var ny := first
	while ny < h - 0.1:
		nodes.append(ny)
		ny += NODE_STEP * rng.randf_range(0.85, 1.15)
	rows.append([-0.05, r, green.darkened(0.25)])
	for n in nodes:
		rows.append([n - 0.03, r, green.lightened(0.18)])
		rows.append([n - 0.01, r * 1.14, green.darkened(0.2)])
		rows.append([n + 0.015, r * 1.08, green.darkened(0.1)])
		rows.append([n + 0.04, r, green])
	rows.append([h, r * 0.35, green.lightened(0.1)])
	for k in rows.size():
		var row: Array = rows[k]
		var taper := 1.0 - 0.3 * clampf(float(row[0]) / h, 0.0, 1.0)
		rows[k][1] = float(row[1]) * taper
	for k in rows.size() - 1:
		var r0: Array = rows[k]
		var r1: Array = rows[k + 1]
		for s in SIDES:
			var a0 := TAU * float(s) / SIDES
			var a1 := TAU * float(s + 1) / SIDES
			var p00 := Vector3(cos(a0) * r0[1], r0[0], sin(a0) * r0[1])
			var p01 := Vector3(cos(a1) * r0[1], r0[0], sin(a1) * r0[1])
			var p10 := Vector3(cos(a0) * r1[1], r1[0], sin(a0) * r1[1])
			var p11 := Vector3(cos(a1) * r1[1], r1[0], sin(a1) * r1[1])
			var n0 := Vector3(cos(a0), 0.0, sin(a0))
			var n1 := Vector3(cos(a1), 0.0, sin(a1))
			for v in [[p00, n0, r0[2]], [p10, n0, r1[2]], [p11, n1, r1[2]], [p00, n0, r0[2]], [p11, n1, r1[2]], [p01, n1, r0[2]]]:
				st.set_color(v[2])
				st.set_normal(v[1])
				st.add_vertex(v[0])
	return st.commit()


# A tuft of narrow leaves drooping from the top joints.
func _add_leaves(pivot: Node3D, h: float, rng: RandomNumberGenerator) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.1, 0.36)
	quad.center_offset = Vector3(0.0, 0.18, 0.0)
	for k in 7:
		var leaf := MeshInstance3D.new()
		leaf.mesh = quad
		leaf.material_override = _leaf_mat
		leaf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var yaw := rng.randf() * TAU
		var droop := rng.randf_range(0.7, 1.35)
		leaf.basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, droop) * Basis(Vector3.UP, rng.randf_range(-0.4, 0.4))
		leaf.position = Vector3(0.0, h - rng.randf_range(0.02, 0.4), 0.0)
		pivot.add_child(leaf)


func _make_leaves() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.local_coords = false
	p.amount = 14
	p.lifetime = 2.6
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = 0.95
	p.emission_ring_inner_radius = 0.6
	p.emission_ring_height = 1.2
	p.direction = Vector3.UP
	p.spread = 25.0
	p.initial_velocity_min = 0.15
	p.initial_velocity_max = 0.45
	p.gravity = Vector3(0.0, -0.25, 0.0)
	p.orbit_velocity_min = 0.18
	p.orbit_velocity_max = 0.32
	p.angle_max = 360.0
	p.angular_velocity_min = -120.0
	p.angular_velocity_max = 120.0
	p.scale_amount_min = 0.09
	p.scale_amount_max = 0.16
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.0))
	curve.add_point(Vector2(0.15, 1.0))
	curve.add_point(Vector2(0.85, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	p.scale_amount_curve = curve
	var qq := QuadMesh.new()
	qq.size = Vector2(1.0, 1.6)
	var m := VfxTex.sprite_material(VfxTex.leaf(), false)
	m.albedo_color = Color(0.5, 0.75, 0.3)
	m.vertex_color_use_as_albedo = false
	qq.material = m
	p.mesh = qq
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.emitting = true
	return p


# ------------------------------------------------------------------ gameplay hooks

func struck(from_world: Vector3) -> void:
	var d := from_world - (global_position + Vector3(0.0, 1.0, 0.0))
	if d.length() < 0.01:
		d = Vector3.FORWARD
	_dome_mat.set_shader_parameter("hit_dir", (global_basis.inverse() * d).normalized())
	_hit_t = 0.0


func stop(broken := false) -> void:
	if _ending >= 0.0:
		return
	_ending = 0.0
	_broken = broken
	_leaves.emitting = false
	if broken:
		_hit_t = 0.0


# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	age += delta
	_hit_t += delta
	if _ending >= 0.0:
		_ending += delta
		if _ending > SINK_T + 0.6:
			queue_free()
			return
	if is_instance_valid(target) and target.is_inside_tree():
		global_position = target.global_position
	_sync()


func _sync() -> void:
	var sink := sink_at(_ending) if _ending >= 0.0 else 1.0
	for c in _culms:
		var k := rise_at(age, float(c.delay)) * sink
		var n: Node3D = c.node
		n.scale = Vector3(1.0, maxf(0.001, k), 1.0)
		n.visible = k > 0.002
	var grow := clampf(age / (RISE_T + 0.15), 0.0, 1.0) * sink
	_dome_mat.set_shader_parameter("age", age)
	_dome_mat.set_shader_parameter("grow", grow)
	_dome_mat.set_shader_parameter("hit_t", _hit_t)
	var fade := (1.0 - clampf(_ending / 0.3, 0.0, 1.0)) if _ending >= 0.0 else 1.0
	_dome_mat.set_shader_parameter("alpha", fade * (1.0 + (1.5 if _broken else 0.0) * exp(-maxf(_ending, 0.0) * 8.0)))
	_light.light_energy = 0.7 * grow * fade + 1.2 * exp(-_hit_t * 5.0)
