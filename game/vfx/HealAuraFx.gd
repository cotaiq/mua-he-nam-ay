extends Node3D
# Hào Quang Hồi Phục (P), VFX wave (STAR). Follows the target for the whole skill:
#   0 .. heal_dur  (3 s)   golden-green light rising round the child, a rune/leaf circle turning on
#                          the ground, sparkles and a few small leaves drifting up, a soft warm light
#   heal_dur .. buff_dur   (10 s) only a tasteful reminder: a faint slow circle at the feet, a
#                          whisper of glow on the child and the odd sparkle; fades before the buff ends
# Pure visuals: PlayerSkills owns the healing and the damage buff.

const VfxTex = preload("res://game/vfx/VfxTex.gd")

const GOLD := Color(1.0, 0.86, 0.4)
const LEAF := Color(0.6, 0.95, 0.42)
const GROUND_LIFT := 0.14
const BODY_Y := 0.95

static var _sh_rune: Shader = null
static var _sh_col: Shader = null
static var _sh_ring: Shader = null

var target: Node3D = null
var heal_dur := 3.0
var buff_dur := 10.0
var elapsed := 0.0
var _floor_y := 0.0

var _rune: MeshInstance3D
var _rune_mat: ShaderMaterial
var _column: MeshInstance3D
var _col_mat: ShaderMaterial
var _glow: MeshInstance3D
var _glow_mat: StandardMaterial3D
var _motes: CPUParticles3D
var _leaves: CPUParticles3D
var _light: OmniLight3D
var _spin := 0.0
var _pulses: Array = [] # {node, mat, t, life}
var _done_pulse := false


static func start(parent: Node, who: Node3D, heal_seconds := 3.0, buff_seconds := 10.0) -> Node3D:
	var fx: Node3D = load("res://game/vfx/HealAuraFx.gd").new()
	fx.name = "HealAuraFx"
	fx.target = who
	fx.heal_dur = heal_seconds
	fx.buff_dur = buff_seconds
	parent.add_child(fx)
	return fx


func _ready() -> void:
	if _sh_rune == null:
		_sh_rune = load("res://shaders/vfx_rune.gdshader")
		_sh_col = load("res://shaders/vfx_light_column.gdshader")
		_sh_ring = load("res://shaders/vfx_shock_ring.gdshader")
	_floor_y = target.global_position.y if is_instance_valid(target) else 0.0
	# the circle on the ground
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	_rune = MeshInstance3D.new()
	_rune.mesh = plane
	_rune_mat = ShaderMaterial.new()
	_rune_mat.shader = _sh_rune
	_rune.material_override = _rune_mat
	_rune.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rune.top_level = true
	add_child(_rune)
	# the column of light
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.62
	cyl.bottom_radius = 0.82
	cyl.height = 2.5
	cyl.radial_segments = 28
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	_column = MeshInstance3D.new()
	_column.mesh = cyl
	_col_mat = ShaderMaterial.new()
	_col_mat.shader = _sh_col
	_column.material_override = _col_mat
	_column.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_column.top_level = true
	add_child(_column)
	# a soft glow behind the child's chest
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	_glow = MeshInstance3D.new()
	_glow.mesh = q
	_glow_mat = VfxTex.sprite_material(VfxTex.dot())
	_glow_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_glow_mat.vertex_color_use_as_albedo = false
	_glow_mat.albedo_color = Color(1.0, 0.9, 0.5, 0.0)
	_glow.material_override = _glow_mat
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.top_level = true
	add_child(_glow)
	_motes = _make_motes()
	add_child(_motes)
	_leaves = _make_leaves()
	add_child(_leaves)
	_light = OmniLight3D.new()
	_light.shadow_enabled = false
	_light.light_color = Color(1.0, 0.9, 0.55)
	_light.omni_range = 4.5
	_light.light_energy = 0.0
	_light.top_level = true
	add_child(_light)
	_pulse(1.0, 0.7, 0.8) # the cast: a ring runs out from the child's feet
	_sync(0.0)


func _make_motes() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.top_level = true
	p.local_coords = false
	p.amount = 80
	p.lifetime = 1.9
	p.explosiveness = 0.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = 0.95
	p.emission_ring_inner_radius = 0.25
	p.emission_ring_height = 0.1
	p.direction = Vector3.UP
	p.spread = 12.0
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 1.3
	p.gravity = Vector3(0.0, 0.1, 0.0)
	p.damping_min = 0.0
	p.damping_max = 0.3
	p.scale_amount_min = 0.22
	p.scale_amount_max = 0.5
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.0))
	curve.add_point(Vector2(0.2, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	p.scale_amount_curve = curve
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	ramp.colors = PackedColorArray([Color(1.0, 0.95, 0.7, 1.0), Color(0.85, 1.0, 0.55, 0.9), Color(0.6, 1.0, 0.5, 0.0)])
	p.color_ramp = ramp
	p.angle_min = -20.0
	p.angle_max = 20.0
	var qq := QuadMesh.new()
	qq.size = Vector2.ONE
	qq.material = VfxTex.sprite_material(VfxTex.star())
	p.mesh = qq
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.emitting = true
	return p


func _make_leaves() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.top_level = true
	p.local_coords = false
	p.amount = 9
	p.lifetime = 2.4
	p.explosiveness = 0.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = 1.1
	p.emission_ring_inner_radius = 0.5
	p.emission_ring_height = 0.1
	p.direction = Vector3.UP
	p.spread = 20.0
	p.initial_velocity_min = 0.45
	p.initial_velocity_max = 0.9
	p.gravity = Vector3(0.0, 0.0, 0.0)
	p.damping_min = 0.1
	p.damping_max = 0.3
	p.scale_amount_min = 0.18
	p.scale_amount_max = 0.3
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.angular_velocity_min = -90.0
	p.angular_velocity_max = 90.0
	p.orbit_velocity_min = 0.12
	p.orbit_velocity_max = 0.25 # a slow turn round the child
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.0))
	curve.add_point(Vector2(0.15, 1.0))
	curve.add_point(Vector2(0.8, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	p.scale_amount_curve = curve
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	ramp.colors = PackedColorArray([Color(0.55, 0.9, 0.38, 0.9), Color(0.78, 0.96, 0.45, 0.75), Color(1.0, 0.9, 0.5, 0.0)])
	p.color_ramp = ramp
	var qq := QuadMesh.new()
	qq.size = Vector2.ONE
	qq.material = VfxTex.sprite_material(VfxTex.leaf(), false)
	p.mesh = qq
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.emitting = true
	return p


# One expanding ground ring (the cast, and a soft closing pulse when the 3 s heal ends).
func _pulse(radius: float, life: float, strength: float) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	var m := ShaderMaterial.new()
	m.shader = _sh_ring
	m.set_shader_parameter("t", 0.0)
	m.set_shader_parameter("strength", strength)
	m.set_shader_parameter("spokes", 14.0)
	m.set_shader_parameter("tint", Color(0.8, 0.95, 0.4))
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	add_child(mi)
	var c := _feet()
	mi.global_transform = Transform3D(Basis().scaled(Vector3(radius * 1.6, 1.0, radius * 1.6)), c + Vector3(0.0, GROUND_LIFT + 0.02, 0.0))
	_pulses.append({"node": mi, "mat": m, "t": 0.0, "life": life})


func _feet() -> Vector3:
	if not is_instance_valid(target):
		return global_position
	var p := target.global_position
	if not target.has_method("is_on_floor") or target.is_on_floor():
		_floor_y = p.y
	return Vector3(p.x, _floor_y, p.z)


# 0..1 weights (read by tests): the strong 3 s heal look, and the faint 10 s buff look.
func heal_k() -> float:
	return smoothstep(0.0, 0.35, elapsed) * (1.0 - smoothstep(heal_dur, heal_dur + 0.8, elapsed))


func buff_k() -> float:
	return smoothstep(0.1, 0.8, elapsed) * (1.0 - smoothstep(buff_dur - 0.9, buff_dur, elapsed))


func stop() -> void:
	set_process(false)
	visible = false


func _process(delta: float) -> void:
	elapsed += delta
	if elapsed >= buff_dur + 0.2 or not is_instance_valid(target):
		queue_free()
		return
	_spin += delta
	_sync(delta)
	var i := _pulses.size() - 1
	while i >= 0:
		var e: Dictionary = _pulses[i]
		e.t += delta / float(e.life)
		if e.t >= 1.0:
			(e.node as Node3D).queue_free()
			_pulses.remove_at(i)
		else:
			(e.mat as ShaderMaterial).set_shader_parameter("t", e.t)
		i -= 1
	if not _done_pulse and elapsed >= heal_dur:
		_done_pulse = true
		_pulse(1.5, 0.9, 0.5)


func _sync(_delta: float) -> void:
	var feet := _feet()
	var h := heal_k()
	var b := buff_k()
	var pop := 1.0 - pow(1.0 - clampf(elapsed / 0.55, 0.0, 1.0), 3.0)
	# rune circle: wide and bright while healing, small and faint while the buff lasts
	var rad := lerpf(0.95, 1.7, h) * (0.35 + 0.65 * pop)
	_rune.global_transform = Transform3D(Basis().scaled(Vector3(rad, 1.0, rad)), feet + Vector3(0.0, GROUND_LIFT, 0.0))
	_rune_mat.set_shader_parameter("alpha", (0.26 + 0.74 * h) * b * (0.9 + 0.1 * sin(elapsed * 4.0)))
	_rune_mat.set_shader_parameter("spin", _spin * 0.55)
	# column of light (healing only)
	_column.global_position = feet + Vector3(0.0, 1.25, 0.0)
	var wide := lerpf(0.9, 1.0, h)
	_column.scale = Vector3(wide, 1.0, wide)
	_col_mat.set_shader_parameter("alpha", h * 0.6) # a shaft of light, the sparkles and the circle carry the effect
	_column.visible = h > 0.01
	# glow on the child
	_glow.global_position = feet + Vector3(0.0, BODY_Y, 0.0)
	_glow.scale = Vector3.ONE * (2.0 + 0.5 * h + 0.1 * sin(elapsed * 3.0))
	_glow_mat.albedo_color = Color(1.0, 0.9, 0.52, (0.07 + 0.2 * h) * b)
	# sparkle sources: dense while healing, a few later
	_motes.global_position = feet + Vector3(0.0, 0.05, 0.0)
	_leaves.global_position = feet + Vector3(0.0, 0.1, 0.0)
	# healing: a steady stream; buff: a short twinkle now and then
	_motes.emitting = h > 0.05 or (b > 0.05 and fmod(elapsed, 1.3) < 0.2)
	_leaves.emitting = h > 0.05
	_light.global_position = feet + Vector3(0.0, 1.2, 0.0)
	_light.light_energy = 0.9 * h + 0.1 * b
