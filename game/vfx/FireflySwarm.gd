extends Node3D
# game/vfx/FireflySwarm.gd — Triệu Hồi Đom Đóm (M) as a procedural effect.
#
# A loose swarm of small fireflies drifts round the child on lazy, noisy orbits
# (varying radius and height, each with its own blink) and follows the player
# with a lag. One OmniLight (no shadow) gently flickers so the swarm really
# lights the dark. `dart(target)` sends a firefly (and a follower) across to an
# enemy with a short light trail; the lead one lands, pops a spark and emits
# `struck` (PlayerSkills deals the damage then), and both fly back to the orbit.
# `finish()` lets them drift upward and fade, after which the node frees itself.
#
# All motion is driven by step(delta, player_position) so PlayerSkills (and the
# tests) own the clock. Positions are world positions kept in plain arrays; the
# node itself sits on the swarm's centre and the MultiMeshes are written
# relative to it. Two draw calls: the bodies and the glow sprites (the sprites
# also carry the dart trails and the sparks, from a small ring-buffer pool).
#
# Detail pass (look of the reference sheet): every firefly has a body and two
# pale wings that beat (a third MultiMesh), drags a long hair-thin gold thread
# of its own recent path (ImmediateMesh, shaders/vfx_gold_threads), the swarm
# is sprinkled with fine gold sparks (CPUParticles3D) and soft concentric
# rings drift outward on the ground under the child (shaders/vfx_gold_rings).

signal struck(target, point: Vector3, lead: bool)
signal dispersed

const COUNT := 16
const POOL := 128 # trail / spark sprites
const ORBIT := 0
const OUT := 1
const BACK := 2
const CENTER_LIFT := 1.25 # the swarm's centre sits at the child's chest
const FOLLOW := 3.0 # how briskly the centre catches up with the player (1/s)
const SPRING := 7.0 # how briskly a firefly catches up with its orbit spot (1/s)
const BACK_SPRING := 12.0 # how briskly a darting firefly rejoins its orbit spot (1/s).
# The spot itself moves (up to ~2.8 m/s on the widest orbit), and a first-order
# chase at rate k trails v/k behind it, so this has to stay high enough that the
# gap closes under the 0.45 m rejoin threshold in step(): at 5.0 the steady lag
# was ~0.6 m and a firefly stayed stuck in BACK forever (busy_count never 0);
# at 12.0 the worst lag is ~0.31 m, always inside.
const DISPERSE_TIME := 1.3
const AIM_LIFT := Vector3(0.0, 0.9, 0.0) # a target's position is at its feet
const GLOW_SHADER := preload("res://shaders/firefly_glow.gdshader")
const THREAD_SHADER := preload("res://shaders/vfx_gold_threads.gdshader")
const RINGS_SHADER := preload("res://shaders/vfx_gold_rings.gdshader")
const VfxTex = preload("res://game/vfx/VfxTex.gd")
const TRAIL_N := 28 # points of each firefly's thread
const TRAIL_DT := 0.05 # s between two of them (the thread is ~1.4 s of flight)
const WING := Vector2(0.11, 0.065) # one wing, metres (stylised: readable from the follow camera)

var count := COUNT
var is_done := false
var _t := 0.0
var _center := Vector3.ZERO
var _ending := false
var _end_t := 0.0
var _fade_in := 0.0
var _rng := RandomNumberGenerator.new()

# per firefly
var _pos := PackedVector3Array()
var _state := PackedInt32Array()
var _a0 := PackedFloat32Array() # orbit angle at t = 0
var _w := PackedFloat32Array() # angular speed (rad/s, signed)
var _r0 := PackedFloat32Array() # orbit radius
var _h0 := PackedFloat32Array() # height above the centre
var _ph := PackedFloat32Array() # noise phase
var _bs := PackedFloat32Array() # blink speed
var _tint := PackedColorArray()
var _rise := PackedFloat32Array() # speed of the final drift upward
var _bright := PackedFloat32Array() # last blink value (0..1), also read by the light
# darts
var _from := PackedVector3Array()
var _aim := PackedVector3Array() # last known aim point
var _dt := PackedFloat32Array() # seconds into the dart
var _dd := PackedFloat32Array() # dart duration
var _side := PackedFloat32Array()
var _bump := PackedFloat32Array()
var _lead := PackedInt32Array()
var _wait := PackedFloat32Array() # > 0: a follower waiting to launch
var _trail := PackedFloat32Array() # time since the last trail sprite
var _last := PackedVector3Array() # where the firefly was a step ago (trail sprites are spread along the path)
var _target: Array = []
# sprite pool
var _sp := PackedVector3Array()
var _sv := PackedVector3Array()
var _sage := PackedFloat32Array()
var _slife := PackedFloat32Array()
var _ssize := PackedFloat32Array()
var _scol := PackedColorArray()
var _sgrow := PackedFloat32Array() # +: grows over its life (a flash), -: shrinks
var _son := PackedByteArray()
var _cursor := 0

var _glow: MultiMesh
var _body: MultiMesh
var _wings: MultiMesh
var _light: OmniLight3D
var _threads: MeshInstance3D
var _threads_im: ImmediateMesh
var _sparks: CPUParticles3D
var _rings: MeshInstance3D
var _rings_mat: ShaderMaterial
var _anchor := Vector3.ZERO
# per firefly: its recent path (ring buffer of TRAIL_N points) and heading
var _hist := PackedVector3Array()
var _hist_head := PackedInt32Array()
var _hist_n := PackedInt32Array()
var _hist_t := 0.0
var _prev := PackedVector3Array()
var _head := PackedVector3Array()


func setup(n := COUNT, seed_value := 0) -> Node3D:
	name = "FireflySwarm"
	count = n
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	_pos.resize(n)
	_state.resize(n)
	_a0.resize(n)
	_w.resize(n)
	_r0.resize(n)
	_h0.resize(n)
	_ph.resize(n)
	_bs.resize(n)
	_tint.resize(n)
	_rise.resize(n)
	_bright.resize(n)
	_from.resize(n)
	_aim.resize(n)
	_dt.resize(n)
	_dd.resize(n)
	_side.resize(n)
	_bump.resize(n)
	_lead.resize(n)
	_wait.resize(n)
	_trail.resize(n)
	_last.resize(n)
	_target.resize(n)
	_hist.resize(n * TRAIL_N)
	_hist_head.resize(n)
	_hist_n.resize(n)
	_prev.resize(n)
	_head.resize(n)
	for i in n:
		var f := float(i) / float(maxi(n, 1))
		_a0[i] = f * TAU + _rng.randf_range(-0.3, 0.3)
		_w[i] = _rng.randf_range(0.35, 0.95) * (1.0 if _rng.randf() < 0.65 else -1.0)
		_r0[i] = _rng.randf_range(0.8, 2.3)
		_h0[i] = _rng.randf_range(-0.6, 0.85)
		_ph[i] = _rng.randf_range(0.0, TAU)
		_bs[i] = _rng.randf_range(1.5, 3.4)
		_rise[i] = _rng.randf_range(1.0, 2.6)
		var g := _rng.randf()
		_tint[i] = Color(1.0, 0.8 + 0.14 * g, 0.28 + 0.16 * (1.0 - g)) # warm gold, a few paler
		_target[i] = null
		_bright[i] = 0.5
	_sp.resize(POOL)
	_sv.resize(POOL)
	_sage.resize(POOL)
	_slife.resize(POOL)
	_ssize.resize(POOL)
	_scol.resize(POOL)
	_sgrow.resize(POOL)
	_son.resize(POOL)
	_build_nodes()
	return self


func _build_nodes() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var gmat := ShaderMaterial.new()
	gmat.shader = GLOW_SHADER
	quad.material = gmat
	_glow = MultiMesh.new()
	_glow.transform_format = MultiMesh.TRANSFORM_3D
	_glow.use_colors = true
	_glow.mesh = quad
	_glow.instance_count = count + POOL
	_glow.custom_aabb = AABB(Vector3(-40, -15, -40), Vector3(80, 45, 80))
	var gi := MultiMeshInstance3D.new()
	gi.name = "Glow"
	gi.multimesh = _glow
	gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(gi)
	var sphere := SphereMesh.new()
	sphere.radius = 0.018
	sphere.height = 0.036
	sphere.radial_segments = 8
	sphere.rings = 4
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.vertex_color_use_as_albedo = true
	sphere.material = bmat
	_body = MultiMesh.new()
	_body.transform_format = MultiMesh.TRANSFORM_3D
	_body.use_colors = true
	_body.mesh = sphere
	_body.instance_count = count
	_body.custom_aabb = _glow.custom_aabb
	var bi := MultiMeshInstance3D.new()
	bi.name = "Bodies"
	bi.multimesh = _body
	bi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bi)
	# two pale wings per firefly, beating
	var wq := QuadMesh.new()
	wq.size = Vector2.ONE
	var wmat := StandardMaterial3D.new()
	wmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wmat.albedo_texture = VfxTex.dot()
	wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	wmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	wmat.vertex_color_use_as_albedo = true
	wmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	wq.material = wmat
	_wings = MultiMesh.new()
	_wings.transform_format = MultiMesh.TRANSFORM_3D
	_wings.use_colors = true
	_wings.mesh = wq
	_wings.instance_count = count * 2
	_wings.custom_aabb = _glow.custom_aabb
	var wi := MultiMeshInstance3D.new()
	wi.name = "Wings"
	wi.multimesh = _wings
	wi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wi)
	# each firefly's gold thread (world space)
	_threads_im = ImmediateMesh.new()
	_threads = MeshInstance3D.new()
	_threads.name = "Threads"
	_threads.mesh = _threads_im
	var tmat := ShaderMaterial.new()
	tmat.shader = THREAD_SHADER
	tmat.set_shader_parameter("glow", 1.3)
	_threads.material_override = tmat
	_threads.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_threads.top_level = true
	_threads.extra_cull_margin = 30.0
	add_child(_threads)
	# fine gold sparks hanging round the swarm
	_sparks = CPUParticles3D.new()
	_sparks.name = "Sparks"
	_sparks.local_coords = false
	_sparks.amount = 150
	_sparks.lifetime = 1.8
	_sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_sparks.emission_sphere_radius = 2.0
	_sparks.direction = Vector3.UP
	_sparks.spread = 180.0
	_sparks.initial_velocity_min = 0.03
	_sparks.initial_velocity_max = 0.3
	_sparks.gravity = Vector3(0.0, 0.08, 0.0)
	_sparks.scale_amount_min = 0.018
	_sparks.scale_amount_max = 0.05
	var scurve := Curve.new()
	scurve.add_point(Vector2(0.0, 0.0))
	scurve.add_point(Vector2(0.3, 1.0))
	scurve.add_point(Vector2(1.0, 0.0))
	_sparks.scale_amount_curve = scurve
	_sparks.color = Color(1.0, 0.86, 0.45)
	var sq := QuadMesh.new()
	sq.size = Vector2.ONE
	sq.material = VfxTex.sprite_material(VfxTex.dot())
	_sparks.mesh = sq
	_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sparks.emitting = false
	add_child(_sparks)
	# soft gold rings on the ground under the child
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	_rings = MeshInstance3D.new()
	_rings.name = "Rings"
	_rings.mesh = plane
	_rings_mat = ShaderMaterial.new()
	_rings_mat.shader = RINGS_SHADER
	_rings_mat.set_shader_parameter("alpha", 0.0)
	_rings.material_override = _rings_mat
	_rings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rings.top_level = true
	add_child(_rings)
	_light = OmniLight3D.new()
	_light.name = "SwarmLight"
	_light.light_color = Color(1.0, 0.92, 0.55)
	_light.omni_range = 10.0
	_light.omni_attenuation = 1.3
	_light.light_energy = 0.0
	_light.shadow_enabled = false
	add_child(_light)
	for i in count + POOL:
		_glow.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
		_glow.set_instance_color(i, Color(0, 0, 0, 0))
	for i in count * 2:
		_wings.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
		_wings.set_instance_color(i, Color(0, 0, 0, 0))


# Starts the swarm round `anchor` (the player's feet): the fireflies pop out of
# the child's chest and spread onto their orbits.
func begin(anchor: Vector3) -> void:
	_center = anchor + Vector3(0.0, CENTER_LIFT, 0.0)
	_anchor = anchor
	position = _center
	for i in count:
		_state[i] = ORBIT
		_pos[i] = _center + Vector3(_rng.randf_range(-0.15, 0.15), _rng.randf_range(-0.15, 0.15), _rng.randf_range(-0.15, 0.15))
		_prev[i] = _pos[i]
		_head[i] = Vector3.FORWARD
		_hist_n[i] = 0
		_hist_head[i] = 0
	if _sparks.is_inside_tree():
		_sparks.global_position = _center
	_sparks.emitting = true
	_emit(_center, Vector3.ZERO, 0.28, 0.5, Color(1.0, 0.95, 0.6, 0.9), 3.0)
	for k in 12:
		_emit(_center, _random_dir() * _rng.randf_range(1.0, 2.4), 0.55, 0.1, Color(1.0, 0.95, 0.5, 1.0), -1.0)
	_write(0.0)


func center() -> Vector3:
	return _center


func firefly_pos(i: int) -> Vector3:
	return _pos[i]


func firefly_state(i: int) -> int:
	return _state[i]


# how many fireflies are away from the orbit (darting out, coming back, or about to go)
func busy_count() -> int:
	var n := 0
	for i in count:
		if _state[i] != ORBIT or _wait[i] > 0.0:
			n += 1
	return n


func max_distance_from(p: Vector3) -> float:
	var m := 0.0
	for i in count:
		m = maxf(m, _pos[i].distance_to(p))
	return m


func is_finishing() -> bool:
	return _ending


func finish() -> void:
	_ending = true


# Sends a firefly (and a follower a moment later) at `target`. The lead one
# lands first and emits `struck(target, point, true)`. Returns how many flew.
func dart(target) -> int:
	if _ending or is_done or target == null:
		return 0
	var aim: Vector3 = _aim_of(target)
	var lead := _pick_free(aim, -1)
	if lead < 0:
		return 0
	_launch(lead, target, aim, 0.0, 1)
	var second := _pick_free(aim, lead)
	if second < 0:
		return 1
	_launch(second, target, aim, 0.12, 0)
	return 2


func _pick_free(aim: Vector3, skip: int) -> int:
	var best := -1
	var best_d := INF
	for i in count:
		if i == skip or _state[i] != ORBIT or _wait[i] > 0.0:
			continue
		var d := _pos[i].distance_squared_to(aim)
		if d < best_d:
			best_d = d
			best = i
	return best


func _launch(i: int, target, aim: Vector3, wait: float, is_lead: int) -> void:
	_target[i] = target
	_aim[i] = aim
	_lead[i] = is_lead
	_wait[i] = wait
	_side[i] = 1.0 if _rng.randf() < 0.5 else -1.0
	_bump[i] = _rng.randf_range(0.35, 0.9)
	if wait <= 0.0:
		_start_out(i)


func _start_out(i: int) -> void:
	_wait[i] = 0.0
	_state[i] = OUT
	_from[i] = _pos[i]
	_dt[i] = 0.0
	_dd[i] = clampf(_pos[i].distance_to(_aim[i]) / 15.0, 0.22, 0.55)
	_trail[i] = 0.0
	_last[i] = _pos[i]


func _aim_of(target) -> Vector3:
	return target.global_position + AIM_LIFT


func _random_dir() -> Vector3:
	var v := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.3, 1), _rng.randf_range(-1, 1))
	return v.normalized() if v.length() > 0.01 else Vector3.UP


func step(delta: float, anchor: Vector3) -> void:
	if is_done:
		return
	delta = minf(delta, 0.1)
	_t += delta
	_fade_in = minf(1.0, _fade_in + delta / 0.5)
	var goal := anchor + Vector3(0.0, CENTER_LIFT, 0.0)
	_anchor = anchor
	if _center.distance_to(goal) > 14.0:
		_center = goal
	else:
		_center += (goal - _center) * (1.0 - exp(-FOLLOW * delta))
	position = _center
	var fade := _fade_in
	if _ending:
		_end_t += delta
		fade = clampf(1.0 - _end_t / DISPERSE_TIME, 0.0, 1.0)
	var sp := 1.0 - exp(-SPRING * delta)
	var avg := 0.0
	for i in count:
		var st := _state[i]
		if st == ORBIT:
			if _wait[i] > 0.0:
				_wait[i] -= delta
				if _wait[i] <= 0.0:
					_start_out(i)
			var des := _orbit_spot(i)
			if _ending:
				des.y += _rise[i] * _end_t * (0.6 + _end_t)
				des += Vector3(cos(_a0[i]), 0.0, sin(_a0[i])) * (_end_t * 0.8)
			_pos[i] += (des - _pos[i]) * sp
		elif st == OUT:
			_step_out(i, delta)
		else: # BACK: rejoin the orbit spot (which keeps moving — see BACK_SPRING)
			var des_b := _orbit_spot(i)
			_pos[i] += (des_b - _pos[i]) * (1.0 - exp(-BACK_SPRING * delta))
			_trail_tick(i, delta, 0.04, 0.12, 0.5)
			if _pos[i].distance_to(des_b) < 0.45:
				_state[i] = ORBIT
		avg += _bright[i]
	_update_sprites(delta)
	_track(delta)
	if _ending:
		_sparks.emitting = false
	if _ending and _end_t >= DISPERSE_TIME:
		is_done = true
		_light.light_energy = 0.0
		_write(0.0)
		dispersed.emit()
		queue_free()
		return
	var flick := 0.88 + 0.12 * sin(_t * 9.1 + 1.3) * sin(_t * 5.3)
	_light.light_energy = 1.7 * fade * flick * (0.55 + 0.45 * avg / maxf(count, 1))
	_light.position = Vector3(0.0, 0.2, 0.0)
	_write(fade)
	_draw_detail(fade)


# Heading of each firefly (for the wings) and the history its thread is drawn from.
func _track(delta: float) -> void:
	for i in count:
		var v := _pos[i] - _prev[i]
		if v.length() > 0.0005:
			_head[i] = _head[i].lerp(v.normalized(), minf(1.0, delta * 12.0)).normalized()
		_prev[i] = _pos[i]
	_hist_t += delta
	if _hist_t < TRAIL_DT:
		return
	_hist_t = fmod(_hist_t, TRAIL_DT)
	for i in count:
		var h := (_hist_head[i] + 1) % TRAIL_N
		_hist[i * TRAIL_N + h] = _pos[i]
		_hist_head[i] = h
		_hist_n[i] = mini(_hist_n[i] + 1, TRAIL_N)


# Wings, threads and the ground rings.
func _draw_detail(fade: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	# wings: two pale ovals over the body, beating fast, a little apart in phase
	for i in count:
		var hd: Vector3 = _head[i]
		var right := hd.cross(Vector3.UP)
		if right.length() < 0.01:
			right = Vector3.RIGHT
		right = right.normalized()
		var up := right.cross(hd).normalized()
		var beat := sin(_t * 46.0 + _ph[i] * 5.0) * 0.75 + 0.35
		var lp: Vector3 = _pos[i] - _center + up * 0.012
		for side in 2:
			var sgn := 1.0 if side == 0 else -1.0
			var out := (right * sgn * cos(beat) + up * sin(beat)).normalized()
			var nrm := out.cross(hd).normalized()
			var b := Basis(out * WING.x, hd * WING.y, nrm)
			_wings.set_instance_transform(i * 2 + side, Transform3D(b, lp + out * WING.x * 0.45 - hd * 0.01))
			_wings.set_instance_color(i * 2 + side, Color(1.0, 0.96, 0.82, 0.55 * fade))
	if _rings.is_inside_tree():
		_rings.global_transform = Transform3D(Basis().scaled(Vector3(1.7, 1.0, 1.7)), _anchor + Vector3(0.0, 0.06, 0.0))
	_rings_mat.set_shader_parameter("alpha", fade * 0.9)
	# threads
	_threads_im.clear_surfaces()
	if cam == null or fade <= 0.01:
		return
	var cpos := cam.global_position
	_threads_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var drawn := 0
	for i in count:
		var n := _hist_n[i]
		if n < 2:
			continue
		var c := _tint[i]
		var prev_a := Vector3.ZERO
		var prev_b := Vector3.ZERO
		var prev_col := Color()
		for k in n + 1:
			# k = 0 is the firefly itself, then back through its history
			var pt: Vector3 = _pos[i] if k == 0 else _hist[i * TRAIL_N + posmod(_hist_head[i] - (k - 1), TRAIL_N)]
			var nxt: Vector3 = _hist[i * TRAIL_N + posmod(_hist_head[i] - k, TRAIL_N)] if k < n else pt
			var tan_v := pt - nxt
			if tan_v.length() < 0.0001:
				tan_v = _head[i]
			var side := tan_v.cross(cpos - pt)
			side = side.normalized() * (0.017 * (1.0 - float(k) / float(n + 1)) + 0.004) if side.length() > 1e-5 else Vector3.ZERO
			var f := float(k) / float(n)
			var col := Color(1.0, lerpf(0.9, 0.6, f), lerpf(0.55, 0.2, f), pow(1.0 - f, 1.2) * 1.1 * fade * (0.5 + 0.5 * _bright[i]))
			var a := pt - side
			var b := pt + side
			if k > 0:
				for v in [[prev_a, prev_col, 0.0], [prev_b, prev_col, 1.0], [b, col, 1.0], [prev_a, prev_col, 0.0], [b, col, 1.0], [a, col, 0.0]]:
					_threads_im.surface_set_color(v[1])
					_threads_im.surface_set_uv(Vector2(f, v[2]))
					_threads_im.surface_add_vertex(v[0])
				drawn += 1
			prev_a = a
			prev_b = b
			prev_col = col
	if drawn == 0:
		_threads_im.surface_add_vertex(Vector3.ZERO) # an empty surface is an error; a lone vertex draws nothing
		_threads_im.surface_add_vertex(Vector3.ZERO)
		_threads_im.surface_add_vertex(Vector3.ZERO)
	_threads_im.surface_end()


func _orbit_spot(i: int) -> Vector3:
	var t := _t
	var ph := _ph[i]
	var a := _a0[i] + _w[i] * t + 0.6 * sin(t * 0.53 + ph)
	var r := _r0[i] * (1.0 + 0.22 * sin(t * 0.71 + ph * 1.7))
	var h := _h0[i] + 0.28 * sin(t * 1.1 + ph * 2.3)
	var wob := Vector3(sin(t * 2.7 + ph * 3.0) * 0.1, sin(t * 3.3 + ph * 5.0) * 0.08, cos(t * 2.3 + ph * 4.0) * 0.1)
	return _center + Vector3(cos(a) * r, h, sin(a) * r) + wob


func _step_out(i: int, delta: float) -> void:
	var tgt = _target[i]
	if tgt != null and is_instance_valid(tgt):
		_aim[i] = _aim_of(tgt)
	_dt[i] += delta
	var u := clampf(_dt[i] / _dd[i], 0.0, 1.0)
	var e := pow(u, 1.6)
	var a: Vector3 = _from[i]
	var b: Vector3 = _aim[i]
	var dir := b - a
	var lat := dir.cross(Vector3.UP)
	lat = lat.normalized() * _side[i] * dir.length() * 0.28 if lat.length() > 0.001 else Vector3.ZERO
	var c := (a + b) * 0.5 + lat + Vector3.UP * _bump[i]
	var q := 1.0 - e
	_pos[i] = a * (q * q) + c * (2.0 * q * e) + b * (e * e)
	_trail_tick(i, delta, 0.014, 0.3, 0.26)
	if u >= 1.0:
		_pos[i] = b
		_pop(b, _lead[i] == 1)
		struck.emit(tgt, b, _lead[i] == 1)
		_target[i] = null
		_state[i] = BACK


func _trail_tick(i: int, delta: float, every: float, life: float, size: float) -> void:
	var from: Vector3 = _last[i]
	var to: Vector3 = _pos[i]
	var c := _tint[i]
	var col := Color(c.r, c.g, c.b, 0.8)
	var n := int((_trail[i] + delta) / every)
	if n > 0:
		for k in n:
			# spread along the step so a slow frame still leaves a continuous trail
			var u := float(k + 1) / float(n)
			_emit(from.lerp(to, u), Vector3.ZERO, life - (1.0 - u) * delta, size, col, -0.6)
	_trail[i] = fmod(_trail[i] + delta, every)
	_last[i] = to


func _pop(point: Vector3, strong: bool) -> void:
	var k := 1.0 if strong else 0.6
	_emit(point, Vector3.ZERO, 0.2, 0.75 * k, Color(1.0, 0.97, 0.7, 1.0), 1.5)
	for n in int(8 * k):
		_emit(point, _random_dir() * _rng.randf_range(1.2, 3.0), 0.45, 0.13, Color(1.0, 0.95, 0.45, 1.0), -1.0)


func _emit(p: Vector3, v: Vector3, life: float, size: float, col: Color, grow: float) -> void:
	var k := _cursor
	_cursor = (_cursor + 1) % POOL
	_sp[k] = p
	_sv[k] = v
	_sage[k] = 0.0
	_slife[k] = life
	_ssize[k] = size
	_scol[k] = col
	_sgrow[k] = grow
	_son[k] = 1


func _update_sprites(delta: float) -> void:
	var drag := exp(-3.0 * delta)
	for k in POOL:
		if _son[k] == 0:
			continue
		_sage[k] += delta
		if _sage[k] >= _slife[k]:
			_son[k] = 2 # one more write to hide it
			continue
		_sp[k] += _sv[k] * delta
		_sv[k] *= drag


# Writes the multimeshes (relative to the node, which sits on the centre).
func _write(fade: float) -> void:
	var zero := Basis.from_scale(Vector3.ZERO)
	for i in count:
		var b := 0.0
		var big := 1.0
		if _state[i] == OUT:
			b = 1.0
			big = 1.5
		else:
			var s := sin(_t * _bs[i] + _ph[i] * 7.0)
			b = 0.18 + 0.82 * smoothstep(-0.25, 0.9, s)
			if _state[i] == BACK:
				b = maxf(b, 0.8)
		_bright[i] = b
		var lp: Vector3 = _pos[i] - _center
		var size := 0.22 * (0.6 + 0.55 * b) * big * (0.5 + 0.5 * fade) # a tight glow: the wings and body show
		_glow.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * size), lp))
		var c := _tint[i]
		_glow.set_instance_color(i, Color(c.r, c.g, c.b, b * fade))
		var dark := Color(0.32, 0.22, 0.08)
		var lit := Color(1.0, 1.0, 0.55)
		var bc := dark.lerp(lit, b)
		_body.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * (0.6 + 0.4 * fade)), lp))
		_body.set_instance_color(i, Color(bc.r, bc.g, bc.b, 1.0))
	for k in POOL:
		var on := _son[k]
		if on == 0:
			continue
		var idx := count + k
		if on == 2:
			_glow.set_instance_transform(idx, Transform3D(zero, Vector3.ZERO))
			_son[k] = 0
			continue
		var u := _sage[k] / _slife[k]
		var g := _sgrow[k]
		var sz := _ssize[k] * (1.0 + g * u if g > 0.0 else 1.0 + 0.6 * g * u)
		var a := (1.0 - u) * (1.0 - u)
		var col: Color = _scol[k]
		_glow.set_instance_transform(idx, Transform3D(Basis.from_scale(Vector3.ONE * maxf(sz, 0.001)), _sp[k] - _center))
		_glow.set_instance_color(idx, Color(col.r, col.g, col.b, col.a * a))
