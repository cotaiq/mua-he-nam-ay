extends Node
# Pooled one-shot effects shared by the player, combat, enemies and traffic:
#   dust(pos, k)      a puff of kicked-up dirt (landing, dash, skid, slam)
#   splash(pos, k)    water landing: droplets arcing up and falling, a short spray
#                     column and three staggered ripple rings on the surface
#   straw(pos, k)     haystack landing: loose straw pieces, golden chaff dust
#   slash(o, yaw...)  a fading arc ribbon along a melee swing
#   ring(pos, r, c)   a flat shock ring racing outwards on the ground
#   burst(pos, c, k)  an impact flash: a small soft additive glow, a few frames,
#                     never bright enough to hide the body it sits on
#   exhaust(pos, dir) a small grey-blue exhaust puff (motorbikes, buses)
#   confetti(pos, k)  40 slow-falling paper scraps when an opponent's Li runs out
#   leaf_whirl(pos, dir, k)  banana leaves and swirl of green scraps flung along dir
#                     (Quạt Ba Tiêu's gust; dust() is called next to it for the dirt)
# Everything is pooled (no allocation per hit) and unshaded/shadowless, so a
# busy fight costs a handful of draw calls.

const GhostVisual = preload("res://game/GhostVisual.gd")

const DUST_POOL := 8
const SPLASH_POOL := 6
const SLASH_POOL := 4
const RING_POOL := 10
const BURST_POOL := 6
const SPRAY_POOL := 4
const STRAW_POOL := 3
const CHAFF_POOL := 3
const BURST_SIZE := 0.5 # metres of glow per unit k at the start (was 0.9)
const BURST_ALPHA := 0.55 # peak opacity of the additive glow
const SPLASH_RINGS := [[0.0, 0.0, 0.7], [0.12, 0.45, 0.5], [0.3, 0.9, 0.35]] # [delay s, extra radius m, alpha]
const STRAW_COLORS := [
	Color(0.93, 0.78, 0.32), Color(0.85, 0.68, 0.25), Color(0.97, 0.86, 0.45),
	Color(0.78, 0.6, 0.2), Color(0.9, 0.74, 0.38),
]
const EXHAUST_POOL := 10
const CONFETTI_POOL := 4
const LEAF_POOL := 3
const LEAF_PIECES := 34
const LEAF_COLORS := [
	Color(0.27, 0.62, 0.16), Color(0.42, 0.75, 0.22), Color(0.2, 0.5, 0.14),
	Color(0.62, 0.8, 0.3), Color(0.36, 0.55, 0.12),
]
const CONFETTI_PIECES := 40
const CONFETTI_SIZE := 0.06 # metres, one paper quad
const CONFETTI_COLORS := [
	Color(0.95, 0.22, 0.2), Color(1.0, 0.85, 0.2), Color(0.3, 0.8, 0.3),
	Color(0.25, 0.5, 0.95), Color(1.0, 0.5, 0.75),
]

var game
var _dust: Array = []
var _drops: Array = []
var _slashes: Array = [] # {node, mat, t, life}
var _rings: Array = []
var _bursts: Array = []
var _exhaust: Array = []
var _confetti: Array = []
var _leaves: Array = []
var _spray: Array = []
var _straw: Array = []
var _chaff: Array = []
var _i := {}
var _active: Array = [] # entries of _slashes/_rings/_bursts currently animating

const RIBBON_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.95, 0.8, 1.0);
uniform float t = 0.0;
void fragment() {
	// mixed, not added: an added trail vanishes against bright sand at noon
	// UV.x runs along the swing (0 = start), UV.y across it (1 = the tip)
	float head = t * 1.6;
	float along = smoothstep(head - 0.9, head, UV.x) * (1.0 - smoothstep(head, head + 0.05, UV.x));
	float across = smoothstep(0.0, 0.55, UV.y) * (1.0 - smoothstep(0.92, 1.0, UV.y));
	float a = along * across * (1.0 - t);
	ALBEDO = mix(tint.rgb, vec3(1.0), 0.35 * along);
	ALPHA = clamp(a * tint.a * 0.85, 0.0, 1.0);
}
"""

const RING_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.9, 0.7, 1.0);
uniform float t = 0.0;
void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float edge = 0.55 + 0.4 * t;
	float band = smoothstep(edge - 0.22, edge, r) * (1.0 - smoothstep(edge, edge + 0.05, r));
	ALBEDO = tint.rgb;
	ALPHA = clamp(band * (1.0 - t * t) * tint.a, 0.0, 1.0);
}
"""


func setup(g) -> void:
	game = g
	name = "Fx"
	for i in DUST_POOL:
		_dust.append(_particles(Color(0.5, 0.42, 0.31, 0.75), false, 18, 0.9))
	for i in SPLASH_POOL:
		_drops.append(_particles(Color(0.92, 0.97, 1.0, 0.85), true, 34, 0.8))
	for i in SPRAY_POOL:
		_spray.append(_spray_particles())
	for i in STRAW_POOL:
		_straw.append(_straw_particles())
	for i in CHAFF_POOL:
		_chaff.append(_particles(Color(0.9, 0.76, 0.38, 0.7), false, 16, 1.0))
	for i in EXHAUST_POOL:
		_exhaust.append(_particles(Color(0.55, 0.58, 0.62, 0.35), false, 6, 1.4))
	for i in CONFETTI_POOL:
		_confetti.append(_confetti_particles())
	for i in LEAF_POOL:
		_leaves.append(_leaf_particles())
	var ribbon := Shader.new()
	ribbon.code = RIBBON_SHADER
	var arc := _arc_mesh()
	for i in SLASH_POOL:
		var mi := MeshInstance3D.new()
		mi.mesh = arc
		var m := ShaderMaterial.new()
		m.shader = ribbon
		mi.material_override = m
		_hide(mi)
		_slashes.append({"kind": "slash", "node": mi, "mat": m, "t": 1.0, "life": 0.22, "grow": 0.0})
	var ring_shader := Shader.new()
	ring_shader.code = RING_SHADER
	var quad := PlaneMesh.new()
	quad.size = Vector2(2.0, 2.0)
	for i in RING_POOL:
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		var m := ShaderMaterial.new()
		m.shader = ring_shader
		mi.material_override = m
		_hide(mi)
		_rings.append({"kind": "ring", "node": mi, "mat": m, "t": 1.0, "life": 0.5, "grow": 1.0})
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow.albedo_texture = GhostVisual.soft_dot()
	glow.no_depth_test = false
	for i in BURST_POOL:
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2.ONE
		mi.mesh = q
		var m := glow.duplicate() as StandardMaterial3D
		mi.material_override = m
		_hide(mi)
		_bursts.append({"kind": "burst", "node": mi, "mat": m, "t": 1.0, "life": 0.25, "grow": 1.0})


func _hide(mi: MeshInstance3D) -> void:
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	game.scene_root.add_child(mi)


func _particles(c: Color, droplets: bool, amount: int, life: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 0.9
	p.direction = Vector3.UP
	p.spread = 35.0 if droplets else 80.0
	p.initial_velocity_min = 2.2 if droplets else 0.4
	p.initial_velocity_max = 4.2 if droplets else 1.6
	p.gravity = Vector3(0.0, -9.0, 0.0) if droplets else Vector3(0.0, 0.25, 0.0)
	p.damping_min = 0.0 if droplets else 1.2
	p.damping_max = 0.2 if droplets else 2.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.25
	p.scale_amount_min = 0.05 if droplets else 0.25
	p.scale_amount_max = 0.11 if droplets else 0.6
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.4))
	curve.add_point(Vector2(0.3, 1.0))
	curve.add_point(Vector2(1.0, 1.0 if droplets else 1.6))
	p.scale_amount_curve = curve
	var ramp := Gradient.new()
	ramp.set_color(0, c)
	ramp.set_color(1, Color(c.r, c.g, c.b, 0.0))
	p.color_ramp = ramp
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.albedo_texture = GhostVisual.soft_dot()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	game.scene_root.add_child(p)
	return p


# Paper scraps: a random pick from five hard colour stops, tumbling about Y
# so each scrap flickers as it turns, falling slowly with a little drag.
func _confetti_particles() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = CONFETTI_PIECES
	p.lifetime = 1.8
	p.explosiveness = 0.95
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 4.5
	p.gravity = Vector3(0.0, -2.2, 0.0)
	p.damping_min = 1.0
	p.damping_max = 2.2
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.2
	p.particle_flag_rotate_y = true
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.angular_velocity_min = -540.0
	p.angular_velocity_max = 540.0
	var ramp := Gradient.new()
	ramp.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	ramp.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8])
	ramp.colors = PackedColorArray(CONFETTI_COLORS)
	p.color_initial_ramp = ramp
	var q := QuadMesh.new()
	q.size = Vector2(CONFETTI_SIZE, CONFETTI_SIZE)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	game.scene_root.add_child(p)
	return p


# The short spray column of a splash: soft white-blue puffs shooting almost
# straight up, swelling a little and fading before they fall.
func _spray_particles() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = 14
	p.lifetime = 0.6
	p.explosiveness = 0.8
	p.direction = Vector3.UP
	p.spread = 9.0
	p.initial_velocity_min = 2.4
	p.initial_velocity_max = 4.6
	p.gravity = Vector3(0.0, -7.0, 0.0)
	p.damping_min = 0.5
	p.damping_max = 1.2
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.18
	p.scale_amount_min = 0.16
	p.scale_amount_max = 0.34
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.5))
	curve.add_point(Vector2(0.5, 1.0))
	curve.add_point(Vector2(1.0, 1.4))
	p.scale_amount_curve = curve
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.95, 0.98, 1.0, 0.55))
	ramp.set_color(1, Color(0.9, 0.96, 1.0, 0.0))
	p.color_ramp = ramp
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.albedo_texture = GhostVisual.soft_dot()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	game.scene_root.add_child(p)
	return p


# Loose straw: thin yellow strips thrown up and out, tumbling as they sink.
func _straw_particles() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = 36
	p.lifetime = 1.5
	p.explosiveness = 0.9
	p.direction = Vector3.UP
	p.spread = 62.0
	p.initial_velocity_min = 1.8
	p.initial_velocity_max = 5.0
	p.gravity = Vector3(0.0, -5.5, 0.0)
	p.damping_min = 0.4
	p.damping_max = 1.1
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.35
	p.particle_flag_rotate_y = true
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.angular_velocity_min = -420.0
	p.angular_velocity_max = 420.0
	var ramp := Gradient.new()
	ramp.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	ramp.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8])
	ramp.colors = PackedColorArray(STRAW_COLORS)
	p.color_initial_ramp = ramp
	var q := QuadMesh.new()
	q.size = Vector2(0.3, 0.025) # one straw
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	game.scene_root.add_child(p)
	return p


# Leaf scraps for the fan's gust: flung out along a direction (set per burst),
# swirling sideways as they go (tangential push) and tumbling, then sinking.
func _leaf_particles() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = LEAF_PIECES
	p.lifetime = 1.3
	p.explosiveness = 0.85
	p.direction = Vector3.FORWARD
	p.spread = 28.0
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 9.0
	p.gravity = Vector3(0.0, -1.6, 0.0)
	p.damping_min = 1.5
	p.damping_max = 3.0
	p.tangential_accel_min = -7.0
	p.tangential_accel_max = 7.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.35
	p.particle_flag_rotate_y = true
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.angular_velocity_min = -720.0
	p.angular_velocity_max = 720.0
	var ramp := Gradient.new()
	ramp.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	ramp.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8])
	ramp.colors = PackedColorArray(LEAF_COLORS)
	p.color_initial_ramp = ramp
	var q := QuadMesh.new()
	q.size = Vector2(0.16, 0.07) # a torn strip of banana leaf
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	game.scene_root.add_child(p)
	return p


# A 120° ribbon in the XZ plane around the origin, radius 0.35..1 (scaled by
# the reach), sweeping from -60° to +60° about +Z. UV.x along, UV.y outwards.
func _arc_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 18
	for i in seg:
		var a0 := deg_to_rad(-60.0 + 120.0 * float(i) / seg)
		var a1 := deg_to_rad(-60.0 + 120.0 * float(i + 1) / seg)
		var u0 := float(i) / seg
		var u1 := float(i + 1) / seg
		var in0 := Vector3(sin(a0), 0.0, cos(a0)) * 0.35
		var out0 := Vector3(sin(a0), 0.0, cos(a0))
		var in1 := Vector3(sin(a1), 0.0, cos(a1)) * 0.35
		var out1 := Vector3(sin(a1), 0.0, cos(a1))
		for v: Array in [[in0, u0, 0.0], [out0, u0, 1.0], [out1, u1, 1.0], [in0, u0, 0.0], [out1, u1, 1.0], [in1, u1, 0.0]]:
			st.set_uv(Vector2(v[1], v[2]))
			st.add_vertex(v[0])
	return st.commit()


func _next(pool: Array, key: String):
	var i: int = int(_i.get(key, 0))
	_i[key] = i + 1
	return pool[i % pool.size()]


func _emit(p: CPUParticles3D, pos: Vector3, k: float) -> void:
	p.global_position = pos
	p.speed_scale = 1.0
	p.restart()
	p.emitting = true


func dust(pos: Vector3, k := 1.0) -> void:
	if game == null or _dust.is_empty():
		return
	_emit(_next(_dust, "dust"), pos + Vector3(0.0, 0.1, 0.0), k)


func confetti(pos: Vector3, k := 1.0) -> void:
	if game == null or _confetti.is_empty():
		return
	var p: CPUParticles3D = _next(_confetti, "confetti")
	p.initial_velocity_max = 4.5 * clampf(k, 0.5, 2.0)
	_emit(p, pos + Vector3(0.0, 0.3, 0.0), k)


func leaf_whirl(pos: Vector3, dir: Vector3, k := 1.0) -> void:
	if game == null or _leaves.is_empty():
		return
	var p: CPUParticles3D = _next(_leaves, "leaf")
	p.direction = dir.normalized() if dir.length() > 0.01 else Vector3.UP
	p.initial_velocity_max = 9.0 * clampf(k, 0.5, 2.0)
	_emit(p, pos, k)


func splash(pos: Vector3, k := 1.0) -> void:
	if game == null or _drops.is_empty():
		return
	var kk := clampf(k, 0.5, 2.0)
	# droplets: thrown up and out, they arc over and fall back into the water
	var d: CPUParticles3D = _next(_drops, "splash")
	d.initial_velocity_min = 2.2 * kk
	d.initial_velocity_max = 4.2 * kk
	d.lifetime = 0.55 + 0.3 * kk
	_emit(d, pos, k)
	# the spray column
	if not _spray.is_empty():
		var sp: CPUParticles3D = _next(_spray, "spray")
		sp.initial_velocity_min = 2.0 * kk
		sp.initial_velocity_max = 3.8 * kk
		_emit(sp, pos + Vector3(0.0, 0.05, 0.0), k)
	if game.get("water") != null:
		game.water.add_ripple(pos, clampf(k, 0.5, 1.5)) # rings in the water shader itself
	# ripples: three rings spreading one after another
	for r: Array in SPLASH_RINGS:
		ring(pos + Vector3(0.0, 0.03, 0.0), 0.7 + 0.8 * k + float(r[1]), Color(0.85, 0.95, 1.0, float(r[2])), 0.7, float(r[0]))


# A haystack landing: loose straw pieces and a puff of golden chaff.
func straw(pos: Vector3, k := 1.0) -> void:
	if game == null or _straw.is_empty():
		return
	var kk := clampf(k, 0.5, 2.0)
	var s: CPUParticles3D = _next(_straw, "straw")
	s.initial_velocity_max = 5.0 * kk
	_emit(s, pos + Vector3(0.0, 0.3, 0.0), k)
	if not _chaff.is_empty():
		_emit(_next(_chaff, "chaff"), pos + Vector3(0.0, 0.2, 0.0), k)


func exhaust(pos: Vector3, back: Vector3) -> void:
	if game == null or _exhaust.is_empty():
		return
	var p: CPUParticles3D = _next(_exhaust, "exhaust")
	p.direction = (back + Vector3(0.0, 0.4, 0.0)).normalized()
	_emit(p, pos, 1.0)


func slash(origin: Vector3, yaw: float, reach: float, color := Color(1.0, 0.93, 0.75, 0.9), life := 0.3) -> void:
	if game == null or _slashes.is_empty():
		return
	var e: Dictionary = _next(_slashes, "slash")
	var mi: MeshInstance3D = e.node
	mi.global_transform = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(reach, 1.0, reach)), origin)
	e.mat.set_shader_parameter("tint", color)
	_start(e, life)


func ring(pos: Vector3, radius: float, color := Color(1.0, 0.85, 0.6, 0.9), life := 0.5, delay := 0.0, normal := Vector3.UP) -> void:
	if game == null or _rings.is_empty():
		return
	var e: Dictionary = _next(_rings, "ring")
	e.grow = radius
	e.pos = pos
	e.basis = _facing(normal)
	e.mat.set_shader_parameter("tint", color)
	e.mat.set_shader_parameter("t", 0.0)
	_start(e, life)
	e.t = -maxf(delay, 0.0) / maxf(life, 0.01) # waits (hidden) until t reaches 0
	if delay > 0.0:
		(e.node as MeshInstance3D).visible = false
	else:
		_place_ring(e, 0.0)


func burst(pos: Vector3, color := Color(1.0, 0.85, 0.55), k := 1.0) -> void:
	if game == null or _bursts.is_empty():
		return
	var e: Dictionary = _next(_bursts, "burst")
	e.grow = BURST_SIZE * k
	e.color = color
	(e.node as MeshInstance3D).global_position = pos
	_start(e, 0.1 + 0.06 * k)


func _start(e: Dictionary, life: float) -> void:
	e.t = 0.0
	e.life = life
	(e.node as MeshInstance3D).visible = true
	if not (e in _active):
		_active.append(e)


func _place_ring(e: Dictionary, t: float) -> void:
	var r: float = float(e.grow) * (0.25 + 0.75 * t)
	var b: Basis = e.get("basis", Basis())
	(e.node as MeshInstance3D).global_transform = Transform3D(b * Basis().scaled(Vector3(r, 1.0, r)), e.pos)


# A basis whose Y axis (the ring quad's normal) is n.
func _facing(n: Vector3) -> Basis:
	var y := n.normalized() if n.length() > 0.01 else Vector3.UP
	if absf(y.dot(Vector3.UP)) > 0.99:
		return Basis() if y.y > 0.0 else Basis(Vector3.RIGHT, PI)
	var x := Vector3.UP.cross(y).normalized()
	return Basis(x, y, x.cross(y))


# A bare-handed blow landing: a white flash at the fist and two shock rings
# standing across the punch direction, the second one a beat later and wider
# (no swing ribbon: a fist travels straight, it doesn't sweep an arc).
func punch(fist: Vector3, fwd: Vector3, k := 1.0) -> void:
	if game == null:
		return
	var f := Vector3(fwd.x, 0.0, fwd.z).normalized() if Vector3(fwd.x, 0.0, fwd.z).length() > 0.01 else Vector3.FORWARD
	burst(fist, Color(1.0, 0.97, 0.9), 0.55 * k)
	ring(fist, 0.38 * k, Color(1.0, 0.98, 0.92, 0.85), 0.16, 0.0, f)
	ring(fist + f * 0.25 * k, 0.6 * k, Color(1.0, 0.95, 0.85, 0.55), 0.2, 0.04, f)


func _process(delta: float) -> void:
	for e: Dictionary in _active.duplicate():
		e.t = minf(1.0, float(e.t) + delta / maxf(0.01, float(e.life)))
		var t: float = e.t
		var mi: MeshInstance3D = e.node
		if e.kind == "ring":
			if t < 0.0:
				continue # a delayed ripple, not yet started
			if not mi.visible:
				mi.visible = true
			_place_ring(e, t)
			e.mat.set_shader_parameter("t", t)
		elif e.kind == "burst":
			var s: float = float(e.grow) * (0.5 + t * 0.9)
			mi.scale = Vector3(s, s, s)
			var c: Color = e.color
			var fade := (1.0 - t) * (1.0 - t)
			(e.mat as StandardMaterial3D).albedo_color = Color(c.r, c.g, c.b, BURST_ALPHA * fade)
		else:
			e.mat.set_shader_parameter("t", t)
		if t >= 1.0:
			mi.visible = false
			_active.erase(e)
