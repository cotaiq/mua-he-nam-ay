extends Node3D
# Bước Nhảy Sao (J), drawn from the real jump (VFX wave, STAR):
#   launch(feet, dir)       take-off burst at the feet
#   track(body, vel, dt)    every frame of the flight: the star trail is the player's own path
#                           (Hermite-filled between frames, so a short or blocked jump draws short)
#   land(feet, normal, R)   "sao sa" landing at the exact touch-down point: flash, ground
#                           shockwave ring scaled to the skill radius, star shards, gold dust
#   end()                   flight cut without a landing (death): the trail just fades
# Pure visuals; PlayerSkills owns the gameplay. No per-frame allocations beyond rebuilding
# two small ImmediateMesh strips; at most one short light, no shadows.

const VfxTex = preload("res://game/vfx/VfxTex.gd")

const TRAIL_LIFE := 1.4 # s a trail point stays visible (the whole arc hangs in the air a moment)
const TRAIL_MAX := 200
const THREADS := 12 # fine gold threads braided along the arc
const GOLD := Color(1.0, 0.82, 0.32)
const HOT := Color(1.0, 0.9, 0.5)
const AMBER := Color(1.0, 0.55, 0.16)
const SHARDS := 18
const SHARD_GRAVITY := 14.0

static var _sh_trail: Shader = null
static var _sh_ring: Shader = null
static var _sh_threads: Shader = null
static var _sh_swirl: Shader = null

var flying := false
var landed := false
var impact_pos := Vector3.ZERO
var impact_radius := 0.0
var takeoff_pos := Vector3.ZERO

var _p: Array = [] # trail points, oldest first
var _v: Array = [] # their velocities
var _age: Array = [] # seconds since each point
var _last_vel := Vector3.ZERO
var _head := Vector3.ZERO
var _have_head := false
var _trail: MeshInstance3D
var _trail_im: ImmediateMesh
var _comet: MeshInstance3D
var _threads: MeshInstance3D
var _threads_im: ImmediateMesh
var _thread_seed: Array = [] # per thread: [angle, radius, phase, width, brightness]
var _stars: CPUParticles3D
var _dust: CPUParticles3D
var _comet_im: ImmediateMesh
var _glow: MeshInstance3D
var _glow_mat: StandardMaterial3D
var _spark: CPUParticles3D
var _timers: Array = [] # {node, mat, kind, t, life, a, b}
var _shards: MultiMeshInstance3D
var _shard_state: Array = []
var _shard_t := -1.0
var _shard_normal := Vector3.UP
var _since_end := 0.0
var _light: OmniLight3D


static func start(parent: Node, feet: Vector3, dir: Vector3) -> Node3D:
	var fx: Node3D = load("res://game/vfx/StarLeapFx.gd").new()
	fx.name = "StarLeapFx"
	parent.add_child(fx)
	fx.launch(feet, dir)
	return fx


func _ready() -> void:
	_build_flight_nodes()


func _build_flight_nodes() -> void:
	if _trail != null:
		return
	if _sh_trail == null:
		_sh_trail = load("res://shaders/vfx_trail.gdshader")
		_sh_ring = load("res://shaders/vfx_shock_ring.gdshader")
		_sh_threads = load("res://shaders/vfx_gold_threads.gdshader")
		_sh_swirl = load("res://shaders/vfx_gold_swirl.gdshader")
	_trail_im = ImmediateMesh.new()
	_trail = _mesh_node(_trail_im, 0.32) # now only the soft glow under the threads
	_threads_im = ImmediateMesh.new()
	_threads = MeshInstance3D.new()
	_threads.mesh = _threads_im
	var tm := ShaderMaterial.new()
	tm.shader = _sh_threads
	tm.set_shader_parameter("glow", 1.6)
	_threads.material_override = tm
	_threads.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_threads.top_level = true
	_threads.extra_cull_margin = 16.0
	add_child(_threads)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9113
	for j in THREADS:
		_thread_seed.append([TAU * float(j) / THREADS + rng.randf_range(-0.3, 0.3), rng.randf_range(0.05, 0.3), rng.randf() * TAU, rng.randf_range(0.008, 0.02), rng.randf_range(0.55, 1.0)])
	# five-pointed stars tumbling off the arc, and a sprinkle of fine gold dust
	_stars = _star5_emitter(30, 1.5)
	add_child(_stars)
	_dust = _dust_emitter(260, 1.5)
	add_child(_dust)
	_comet_im = ImmediateMesh.new()
	_comet = _mesh_node(_comet_im, 1.1)
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	_glow = MeshInstance3D.new()
	_glow.mesh = q
	_glow_mat = VfxTex.sprite_material(VfxTex.dot())
	_glow_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_glow_mat.vertex_color_use_as_albedo = false
	_glow_mat.albedo_color = Color(1.0, 0.85, 0.45, 0.0)
	_glow.material_override = _glow_mat
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.visible = false
	_glow.top_level = true
	add_child(_glow)
	_spark = _sparkle_emitter(90, 0.7, 0.0)
	_spark.emitting = false
	_spark.one_shot = false
	_spark.explosiveness = 0.0
	_spark.emission_sphere_radius = 0.28
	_spark.initial_velocity_min = 0.2
	_spark.initial_velocity_max = 1.0
	_spark.gravity = Vector3(0.0, -1.0, 0.0)
	_spark.scale_amount_min = 0.2
	_spark.scale_amount_max = 0.5
	add_child(_spark)


func _mesh_node(im: ImmediateMesh, glow: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = im
	var m := ShaderMaterial.new()
	m.shader = _sh_trail
	m.set_shader_parameter("glow", glow)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	mi.extra_cull_margin = 16.0
	add_child(mi)
	return mi


# A CPUParticles3D of star sprites (world space, so they hang where they were born).
func _sparkle_emitter(amount: int, life: float, explosive: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.top_level = true
	p.amount = amount
	p.lifetime = life
	p.explosiveness = explosive
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = 180.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.2
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.2))
	curve.add_point(Vector2(0.25, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	p.scale_amount_curve = curve
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	ramp.colors = PackedColorArray([HOT, GOLD, Color(AMBER.r, AMBER.g, AMBER.b, 0.0)])
	p.color_ramp = ramp
	p.particle_flag_rotate_y = false
	p.angle_min = -30.0
	p.angle_max = 30.0
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.material = VfxTex.sprite_material(VfxTex.star())
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


func _star5_emitter(amount: int, life: float) -> CPUParticles3D:
	var p := _sparkle_emitter(amount, life, 0.0)
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.material = VfxTex.sprite_material(VfxTex.star5())
	p.mesh = q
	p.emission_sphere_radius = 0.35
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 1.1
	p.gravity = Vector3(0.0, -0.5, 0.0)
	p.damping_min = 0.4
	p.damping_max = 1.0
	p.scale_amount_min = 0.1
	p.scale_amount_max = 0.3
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.angular_velocity_min = -160.0
	p.angular_velocity_max = 160.0
	p.emitting = false
	return p


func _dust_emitter(amount: int, life: float) -> CPUParticles3D:
	var p := _sparkle_emitter(amount, life, 0.0)
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.material = VfxTex.sprite_material(VfxTex.dot())
	p.mesh = q
	p.emission_sphere_radius = 0.45
	p.initial_velocity_min = 0.05
	p.initial_velocity_max = 0.7
	p.gravity = Vector3(0.0, -0.35, 0.0)
	p.scale_amount_min = 0.025
	p.scale_amount_max = 0.075
	p.emitting = false
	return p


# ------------------------------------------------------------------ take-off
func launch(feet: Vector3, dir: Vector3) -> void:
	_build_flight_nodes()
	takeoff_pos = feet
	flying = true
	_since_end = 0.0
	_ring(feet, Vector3.UP, 1.5, 0.45, 0.0, 0.75)
	_flash(feet + Vector3(0.0, 0.25, 0.0), 1.6, 0.2, 0.5)
	var b := _sparkle_emitter(22, 0.7, 0.95)
	b.one_shot = true
	b.top_level = true
	b.initial_velocity_min = 1.5
	b.initial_velocity_max = 4.0
	b.spread = 55.0
	b.gravity = Vector3(0.0, -4.0, 0.0)
	b.scale_amount_min = 0.14
	b.scale_amount_max = 0.34
	b.emission_sphere_radius = 0.3
	add_child(b)
	b.global_position = feet + Vector3(0.0, 0.2, 0.0)
	b.emitting = true
	_timers.append({"node": b, "kind": "free", "t": 0.0, "life": 1.3})
	_spark.global_position = feet + Vector3(0.0, 0.9, 0.0)
	_spark.emitting = true
	for e in [_stars, _dust]:
		e.global_position = feet + Vector3(0.0, 0.9, 0.0)
		e.emitting = true


# ------------------------------------------------------------------ flight
# body = the player's body centre this frame, vel = its real velocity.
func track(body: Vector3, vel: Vector3, dt: float) -> void:
	if not flying:
		return
	if _have_head and dt > 0.0:
		# fill the gap between two frames with a Hermite arc through both velocities
		var n := clampi(int(ceil(dt / 0.022)), 1, 8)
		for i in range(1, n + 1):
			var s := float(i) / float(n)
			var s2 := s * s
			var s3 := s2 * s
			var pt := _head * (2.0 * s3 - 3.0 * s2 + 1.0) + _last_vel * dt * (s3 - 2.0 * s2 + s) + body * (-2.0 * s3 + 3.0 * s2) + vel * dt * (s3 - s2)
			_push(pt, _last_vel.lerp(vel, s), dt * (1.0 - s))
	else:
		_push(body, vel, 0.0)
	_head = body
	_last_vel = vel
	_have_head = true
	_spark.global_position = body
	_stars.global_position = body
	_dust.global_position = body


func _push(pt: Vector3, v: Vector3, age: float) -> void:
	_p.append(pt)
	_v.append(v)
	_age.append(age)
	if _p.size() > TRAIL_MAX:
		_p.remove_at(0)
		_v.remove_at(0)
		_age.remove_at(0)


# The trail as the points it currently holds (oldest first): tests read this.
func trail_points() -> Array:
	return _p.duplicate()


func head_position() -> Vector3:
	return _head


# Flight cut short (fainted mid-air): no landing, the trail fades out.
func end() -> void:
	flying = false
	_spark.emitting = false
	_stars.emitting = false
	_dust.emitting = false


# Immediate removal (same contract as PlayerSkills._free_fx: stop() then free).
func stop() -> void:
	flying = false
	set_process(false)


# ------------------------------------------------------------------ landing
func land(feet: Vector3, normal: Vector3, radius: float) -> void:
	_build_flight_nodes()
	flying = false
	landed = true
	impact_pos = feet
	impact_radius = radius
	_spark.emitting = false
	_stars.emitting = false
	_dust.emitting = false
	if normal.length() < 0.5:
		normal = Vector3.UP
	normal = normal.normalized()
	_shard_normal = normal
	var base := feet
	_flash(base + normal * 0.5, radius * 1.15, 0.26, 0.9)
	_flash(base + normal * 0.3, radius * 0.5, 0.4, 0.8, true)
	_ring(base, normal, radius * 1.15, 0.55, 0.0, 1.0)
	_ring(base, normal, radius * 0.72, 0.5, 0.07, 0.7)
	_ring(base, normal, radius * 0.38, 0.4, 0.14, 0.55)
	_swirl(base, normal, radius * 1.05, 1.5)
	# a fountain of five-pointed stars
	var st := _star5_emitter(16, 1.3)
	st.one_shot = true
	st.explosiveness = 0.9
	st.direction = normal
	st.spread = 60.0
	st.initial_velocity_min = 2.0
	st.initial_velocity_max = 4.5
	st.gravity = Vector3(0.0, -5.0, 0.0)
	st.scale_amount_min = 0.16
	st.scale_amount_max = 0.36
	add_child(st)
	st.global_position = base + normal * 0.3
	st.emitting = true
	_timers.append({"node": st, "kind": "free", "t": 0.0, "life": 1.8})
	# gold dust thrown up and out
	var d := _sparkle_emitter(34, 1.0, 0.97)
	d.one_shot = true
	d.initial_velocity_min = 2.5
	d.initial_velocity_max = 6.0
	d.spread = 70.0
	d.direction = normal
	d.gravity = Vector3(0.0, -7.0, 0.0)
	d.scale_amount_min = 0.12
	d.scale_amount_max = 0.3
	d.emission_sphere_radius = radius * 0.2
	add_child(d)
	d.global_position = base + normal * 0.15
	d.emitting = true
	_timers.append({"node": d, "kind": "free", "t": 0.0, "life": 1.6})
	_start_shards(base, normal, radius)
	if _light == null:
		_light = OmniLight3D.new()
		_light.shadow_enabled = false
		_light.light_color = Color(1.0, 0.82, 0.45)
		_light.top_level = true
		add_child(_light)
	_light.omni_range = radius * 2.6
	_light.light_energy = 3.5
	_light.global_position = base + normal * 0.9
	_shard_t = 0.0


func _flash(pos: Vector3, size: float, life: float, strength: float, soft := false) -> void:
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var mi := MeshInstance3D.new()
	mi.mesh = q
	var m := VfxTex.sprite_material(VfxTex.dot() if soft else VfxTex.star())
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.vertex_color_use_as_albedo = false
	m.albedo_color = Color(1.0, 0.92, 0.6, 0.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	add_child(mi)
	mi.global_position = pos
	mi.scale = Vector3.ONE * size * 0.3
	_timers.append({"node": mi, "mat": m, "kind": "flash", "t": 0.0, "life": life, "a": size, "b": strength})


func _ring(pos: Vector3, normal: Vector3, radius: float, life: float, delay: float, strength: float) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	var m := ShaderMaterial.new()
	m.shader = _sh_ring
	m.set_shader_parameter("t", 0.0)
	m.set_shader_parameter("strength", strength)
	m.set_shader_parameter("tint", Color(1.0, 0.68, 0.14))
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	mi.visible = delay <= 0.0
	add_child(mi)
	mi.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, normal)).scaled(Vector3(radius, 1.0, radius)), pos + normal * 0.16)
	_timers.append({"node": mi, "mat": m, "kind": "ring", "t": -delay, "life": life})


# The golden pool that swirls out on the ground where the child lands.
func _swirl(pos: Vector3, normal: Vector3, radius: float, life: float) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	var m := ShaderMaterial.new()
	m.shader = _sh_swirl
	m.set_shader_parameter("t", 0.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	add_child(mi)
	mi.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, normal)).scaled(Vector3(radius, 1.0, radius)), pos + normal * 0.12)
	_timers.append({"node": mi, "mat": m, "kind": "swirl", "t": 0.0, "life": life})


func _start_shards(base: Vector3, normal: Vector3, radius: float) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var m := VfxTex.sprite_material(VfxTex.star5())
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	q.material = m
	mm.mesh = q
	mm.instance_count = SHARDS
	_shards = MultiMeshInstance3D.new()
	_shards.multimesh = mm
	_shards.top_level = true
	_shards.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shards.extra_cull_margin = 16.0
	add_child(_shards)
	var t1 := normal.cross(Vector3.RIGHT)
	if t1.length() < 0.1:
		t1 = normal.cross(Vector3.FORWARD)
	t1 = t1.normalized()
	var t2 := normal.cross(t1)
	_shard_state.clear()
	for i in SHARDS:
		var a := TAU * (float(i) + randf() * 0.7) / SHARDS
		var h := t1 * cos(a) + t2 * sin(a)
		var sp := randf_range(0.45, 1.0) * (2.4 + radius * 1.5)
		_shard_state.append({
			"pos": base + normal * 0.2 + h * 0.3,
			"vel": h * sp + normal * randf_range(3.6, 7.5),
			"size": randf_range(0.26, 0.5),
			"life": randf_range(0.9, 1.5),
			"hot": randf() < 0.45,
			"ph": randf() * TAU,
			"bounces": 0,
		})


# ------------------------------------------------------------------ per frame
func _process(delta: float) -> void:
	if not flying and not landed:
		_since_end += delta
	for i in range(_age.size()):
		_age[i] += delta
	while not _age.is_empty() and _age[0] > TRAIL_LIFE:
		_p.remove_at(0)
		_v.remove_at(0)
		_age.remove_at(0)
	_draw_trail()
	_draw_comet()
	_update_glow(delta)
	_update_timers(delta)
	_update_shards(delta)
	if not flying and not landed and _age.is_empty() and _timers.is_empty():
		queue_free()
	elif landed and _p.is_empty() and _timers.is_empty() and _shard_t < 0.0:
		queue_free()


func _camera_dir(at: Vector3) -> Vector3:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return Vector3.BACK
	return (cam.global_position - at).normalized()


func _draw_trail() -> void:
	_trail_im.clear_surfaces()
	_threads_im.clear_surfaces()
	var n := _p.size()
	if n < 2:
		return
	_draw_threads(n)
	_trail_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for k in range(n - 1, -1, -1): # head first
		var pt: Vector3 = _p[k]
		var tan_v: Vector3 = (_p[mini(k + 1, n - 1)] - _p[maxi(k - 1, 0)])
		if tan_v.length() < 0.0001:
			tan_v = _v[k] if (_v[k] as Vector3).length() > 0.01 else Vector3.UP
		var side := tan_v.normalized().cross(_camera_dir(pt)).normalized()
		var f := clampf(float(_age[k]) / TRAIL_LIFE, 0.0, 1.0)
		var w := 0.04 + 0.3 * pow(1.0 - f, 0.8)
		var col := HOT.lerp(GOLD, minf(f * 2.2, 1.0)).lerp(AMBER, clampf((f - 0.4) * 1.6, 0.0, 1.0))
		col.a = pow(1.0 - f, 1.15)
		_trail_im.surface_set_color(col)
		_trail_im.surface_set_uv(Vector2(f, 0.0))
		_trail_im.surface_add_vertex(pt - side * w)
		_trail_im.surface_set_color(col)
		_trail_im.surface_set_uv(Vector2(f, 1.0))
		_trail_im.surface_add_vertex(pt + side * w)
	_trail_im.surface_end()


# The braid: THREADS hair-thin gold lines round the path, close together at the
# head and fanning apart as they age, each waving a little on its own.
func _draw_threads(n: int) -> void:
	var sides: Array = []
	var bins: Array = []
	for k in n:
		var pt: Vector3 = _p[k]
		var tan_v: Vector3 = (_p[mini(k + 1, n - 1)] - _p[maxi(k - 1, 0)])
		if tan_v.length() < 0.0001:
			tan_v = _v[k] if (_v[k] as Vector3).length() > 0.01 else Vector3.UP
		tan_v = tan_v.normalized()
		var side := tan_v.cross(_camera_dir(pt)).normalized()
		sides.append(side)
		bins.append(tan_v.cross(side).normalized())
	var now := Time.get_ticks_msec() * 0.001
	_threads_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in THREADS:
		var sd: Array = _thread_seed[j]
		var prev_a := Vector3.ZERO
		var prev_b := Vector3.ZERO
		var prev_c := Color()
		var have := false
		for k in range(n - 1, -1, -1):
			var f := clampf(float(_age[k]) / TRAIL_LIFE, 0.0, 1.0)
			var spread: float = float(sd[1]) * (0.18 + 0.82 * pow(f, 0.6))
			var ang: float = float(sd[0]) + sin(float(k) * 0.21 + float(sd[2]) + now * 2.0) * 0.35
			var side: Vector3 = sides[k]
			var bin: Vector3 = bins[k]
			var c: Vector3 = _p[k] + side * cos(ang) * spread + bin * sin(ang) * spread * 0.6
			var w: float = float(sd[3]) * (1.0 - 0.5 * f)
			var col := HOT.lerp(GOLD, minf(f * 1.6, 1.0)).lerp(AMBER, clampf((f - 0.5) * 2.0, 0.0, 1.0))
			col.a = pow(1.0 - f, 1.3) * float(sd[4])
			var a := c - side * w
			var b := c + side * w
			if have:
				for v in [[prev_a, prev_c, 0.0], [prev_b, prev_c, 1.0], [b, col, 1.0], [prev_a, prev_c, 0.0], [b, col, 1.0], [a, col, 0.0]]:
					_threads_im.surface_set_color(v[1])
					_threads_im.surface_set_uv(Vector2(f, v[2]))
					_threads_im.surface_add_vertex(v[0])
			prev_a = a
			prev_b = b
			prev_c = col
			have = true
	_threads_im.surface_end()


# The falling-star streak: a straight bright tail behind the child along the real velocity,
# longest when diving, so the last moments before the touch-down read as a shooting star.
func _draw_comet() -> void:
	_comet_im.clear_surfaces()
	if not flying or not _have_head:
		return
	var sp := _last_vel.length()
	if sp < 2.0:
		return
	var dir := _last_vel / sp
	var dive := clampf(-_last_vel.y / 8.0, 0.0, 1.0)
	var len := clampf(sp * 0.18, 0.6, 2.6) * (0.55 + 0.9 * dive)
	var amp := 0.5 + 0.5 * dive
	var side := dir.cross(_camera_dir(_head)).normalized()
	var w := 0.16 + 0.2 * dive
	var mid := _head - dir * len * 0.45
	var tail := _head - dir * len
	_comet_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var c0 := Color(HOT.r, HOT.g, HOT.b, amp)
	var c1 := Color(GOLD.r, GOLD.g, GOLD.b, amp * 0.55)
	var c2 := Color(AMBER.r, AMBER.g, AMBER.b, 0.0)
	var pts := [_head + dir * 0.12, mid, tail]
	var cols := [c0, c1, c2]
	var ws := [w, w * 0.8, 0.0]
	for i in 3:
		_comet_im.surface_set_color(cols[i])
		_comet_im.surface_set_uv(Vector2(float(i) / 2.0, 0.0))
		_comet_im.surface_add_vertex(pts[i] - side * ws[i])
		_comet_im.surface_set_color(cols[i])
		_comet_im.surface_set_uv(Vector2(float(i) / 2.0, 1.0))
		_comet_im.surface_add_vertex(pts[i] + side * ws[i])
	_comet_im.surface_end()


func _update_glow(_delta: float) -> void:
	if not flying or not _have_head:
		_glow.visible = false
		return
	var dive := clampf(-_last_vel.y / 8.0, 0.0, 1.0)
	_glow.visible = true
	var s := 1.0 + 0.6 * dive + 0.1 * sin(Time.get_ticks_msec() * 0.03)
	_glow.scale = Vector3.ONE * s
	var back := -_last_vel.normalized() * 0.3 if _last_vel.length() > 0.1 else Vector3.ZERO
	_glow.global_position = _head + back
	_glow_mat.albedo_color = Color(1.0, 0.82, 0.42, 0.3 + 0.25 * dive)


func _update_timers(delta: float) -> void:
	var i := _timers.size() - 1
	while i >= 0:
		var e: Dictionary = _timers[i]
		e.t += delta / maxf(float(e.life), 0.01)
		var t: float = e.t
		var node: Node3D = e.node
		if t >= 1.0:
			node.queue_free()
			_timers.remove_at(i)
		elif e.kind == "swirl":
			(e.mat as ShaderMaterial).set_shader_parameter("t", t)
		elif e.kind == "ring":
			if t >= 0.0:
				node.visible = true
				(e.mat as ShaderMaterial).set_shader_parameter("t", t)
		elif e.kind == "flash":
			var up := 1.0 - pow(1.0 - minf(t * 2.5, 1.0), 3.0)
			var s: float = float(e.a) * (0.3 + 0.9 * up)
			node.scale = Vector3.ONE * s
			var a: float = float(e.b) * (1.0 - t) * (1.0 - t)
			(e.mat as StandardMaterial3D).albedo_color = Color(1.0, 0.92, 0.6, a)
		i -= 1


func _update_shards(delta: float) -> void:
	if _shard_t < 0.0 or _shards == null:
		return
	_shard_t += delta
	if _light != null:
		_light.light_energy = maxf(0.0, 3.5 * (1.0 - _shard_t / 0.35))
	var mm := _shards.multimesh
	var alive := 0
	for i in range(_shard_state.size()):
		var s: Dictionary = _shard_state[i]
		var tt := _shard_t
		if tt >= s.life:
			mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
			continue
		alive += 1
		var v: Vector3 = s.vel
		v += Vector3.DOWN * SHARD_GRAVITY * delta
		var pos: Vector3 = s.pos + v * delta
		var h := (pos - impact_pos).dot(_shard_normal)
		if h < 0.09 and v.dot(_shard_normal) < 0.0:
			pos += _shard_normal * (0.09 - h)
			var vn := _shard_normal * v.dot(_shard_normal)
			v = (v - vn) * 0.7 - vn * 0.45 # a bounce that loses most of its energy
			s.bounces += 1
		s.vel = v
		s.pos = pos
		var f: float = tt / float(s.life)
		var size: float = float(s.size) * (0.7 + 0.3 * sin(tt * 18.0 + float(s.ph))) * (1.0 - smoothstep(0.7, 1.0, f))
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * size), pos))
		var c := HOT if s.hot else GOLD
		mm.set_instance_color(i, Color(c.r, c.g, c.b, 1.0 - smoothstep(0.65, 1.0, f)))
	if alive == 0:
		_shard_t = -1.0
		_shards.queue_free()
		_shards = null
