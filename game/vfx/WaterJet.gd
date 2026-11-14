extends Node3D
# Cầu Nước (U), the water jet. Replaces the pre-authored cau_nuoc clip (a glossy
# cyan tube with opaque marbles) with a stream that follows the gameplay: it
# leaves the child's hands, arcs down to the ground under the end of its reach
# (or stops on a wall), and splashes there and on every enemy the beam hits.
#
#   WaterJet.cast(game, origin, dir, reach, power, victims)   (static, pooled)
#   WaterJet.plan(...)     the pure geometry/strength numbers (unit tested)
#   WaterJet.beam_hits(..) the chest points of the targets a beam hits (pure)
#   WaterJet.head_at / tail_at / dissolve_at / stream_alive   the timeline (pure)
#
# Parts, all pooled in ONE node that is reused for every cast (nothing is
# created after the first cast; a cast writes two instance buffers and some
# uniforms):
#   stream   a bent tube (shaders/vfx_water_jet.gdshader): refraction, fresnel
#            rim, foam streaks, pressure waves; front races out, rear detaches,
#            then the water tears into foam
#   drops    streaked (camera-facing, velocity-stretched) droplets shed by the stream and the splash crown
#            (shaders/vfx_water_drops.gdshader, MultiMesh)
#   mist     soft spray / foam puffs along the stream, at the hands and at the
#            impacts (shaders/vfx_mist.gdshader, MultiMesh)
#   ring     a lacy foam ring that spreads where the jet lands
#            (shaders/vfx_splash_ring.gdshader)
#   decal    wet darkening on the ground that fades (not on water)
# Near water (power 1.3) the stream is thicker, the crown higher and the spray
# denser. Pure visuals: the damage / push is Combat.hit_beam, unchanged.

const STREAM_SHADER = preload("res://shaders/vfx_water_jet.gdshader")
const DROPS_SHADER = preload("res://shaders/vfx_water_drops.gdshader")
const MIST_SHADER = preload("res://shaders/vfx_mist.gdshader")
const RING_SHADER = preload("res://shaders/vfx_splash_ring.gdshader")

const HEAD_T := 0.16 # s for the front to reach the end
const HEAD_MAX := 1.12 # the front runs a little past the end so it is never tapered
const HOLD_T := 0.55 # s the full stream stays
const BREAK_T := 0.4 # s it takes to detach and tear apart
const TOTAL := 1.7 # s until the last droplet / puff is gone
const DECAL_HOLD := 1.4
const DECAL_END := 3.6

const TUBE_U := 64
const TUBE_A := 20
const SHED := 230
const CROWN_END := 220
const VICTIM_DROPS := 24
const MAX_VICTIMS := 3
const MIST_STREAM := 56
const MIST_HANDS := 6
const MIST_END := 26
const MIST_VICTIM := 6

var game
var age := 99.0
var _stream: MeshInstance3D
var _stream_mat: ShaderMaterial
var _shed: MultiMeshInstance3D
var _shed_mat: ShaderMaterial
var _crown: MultiMeshInstance3D
var _crown_mat: ShaderMaterial
var _mist: MultiMeshInstance3D
var _mist_mat: ShaderMaterial
var _ring: MeshInstance3D
var _ring_mat: ShaderMaterial
var _decal: Decal
var _buf := PackedFloat32Array()
var _rng := RandomNumberGenerator.new()
var _use_decal := true
var _ring_time := 0.0
var _ring_on := true
static var _wet_tex: Texture2D = null
static var _tube_mesh: ArrayMesh = null

# last cast (read by tests)
var last_plan := {}


# ------------------------------------------------------------------ pure logic

static func ease_out(x: float) -> float:
	var c := clampf(x, 0.0, 1.0)
	return 1.0 - (1.0 - c) * (1.0 - c)


# The front of the stream, 0 at the hands up to HEAD_MAX.
static func head_at(t: float) -> float:
	return HEAD_MAX * ease_out(t / HEAD_T)


# Where the rear of the stream begins: 0 while held, then it runs out to the end.
static func tail_at(t: float) -> float:
	var x := clampf((t - HOLD_T) / BREAK_T, 0.0, 1.0)
	return x * x * 1.15


# 0..1: how much of the water has torn into foam.
static func dissolve_at(t: float) -> float:
	var x := clampf((t - HOLD_T) / BREAK_T, 0.0, 1.0)
	return x


static func stream_alive(t: float) -> bool:
	return t < HOLD_T + BREAK_T + 0.05


# A point on the stream's arc, the same curve as the shader (local frame: -Z
# forward, Y up). u is 0 at the hands and 1 at the end.
static func arc_y(u: float, drop: float, arch: float) -> float:
	return arch * 4.0 * u * (1.0 - u) - drop * u


# The numbers of one cast. origin = the child's hands (world), dir = horizontal
# aim, reach = the skill's reach, power = 1.0 or 1.3 (near water), end_y = the
# height of the ground (or the water) under the end of the jet, wall = distance
# at which something solid stops the jet (-1 for none).
static func plan(origin: Vector3, dir: Vector3, reach: float, power: float, end_y: float, wall := -1.0, dive := 0.0) -> Dictionary:
	var d := Vector3(dir.x, 0.0, dir.z)
	d = d.normalized() if d.length() > 0.001 else Vector3(0.0, 0.0, -1.0)
	var r := reach
	if wall > 0.5 and wall < reach:
		r = wall
	var strong := power > 1.05
	var end := origin + d * r
	end.y = end_y
	var drop := clampf(origin.y - (end_y + 0.17 * clampf(power, 1.0, 1.6) - dive), -1.5, 3.0)
	var density := 1.0 if strong else 0.68
	return {
		"dir": d,
		"reach": r,
		"drop": drop,
		"arch": 0.12 + 0.05 * (power - 1.0) / 0.3 if strong else 0.12,
		"thick": clampf(power, 1.0, 1.6),
		"strong": strong,
		"end": end,
		"shed": int(SHED * density),
		"crown": int(CROWN_END * density),
		"crown_speed": 3.6 * (1.0 if not strong else 1.22),
		"crown_up": 4.6 * (1.0 if not strong else 1.25),
		"mist_peak": 0.26 if not strong else 0.36,
		"stopped": r < reach - 0.01,
	}


# The chest points of the targets that the beam (Combat.hit_beam's own test)
# will hit. targets: Array of [Vector3 position, float radius]. Returns at most `limit`.
static func beam_hits(targets: Array, origin: Vector3, dir: Vector3, length: float, width: float, limit := MAX_VICTIMS) -> Array:
	var out: Array = []
	var d := dir.normalized()
	for t in targets:
		var pos: Vector3 = t[0]
		var rel: Vector3 = pos + Vector3(0.0, 0.6, 0.0) - origin
		var along := rel.dot(d)
		if along < 0.0 or along > length:
			continue
		if (rel - d * along).length() <= width * 0.5 + float(t[1]):
			out.append(pos + Vector3(0.0, 0.9, 0.0))
			if out.size() >= limit:
				break
	return out


# The light the effect's unshaded parts are tinted with: the sun/moon colour and
# strength, with a floor so night spray is still readable.
static func light_color(g) -> Color:
	var c := Color(1, 1, 1)
	if g != null and g.get("realism") != null and g.realism.get("sun") != null:
		var sun = g.realism.sun
		var e := clampf(float(sun.light_energy) / 2.4, 0.0, 1.1)
		var f := 0.28 + 0.72 * e
		c = Color(sun.light_color.r * f, sun.light_color.g * f, sun.light_color.b * f)
	return c


# ------------------------------------------------------------------ the cast

# Casts the jet. victims = world points of hit enemies (from beam_hits).
static func cast(g, origin: Vector3, dir: Vector3, reach: float, power := 1.0, victims := []) -> Node3D:
	if g == null or g.get("scene_root") == null:
		return null
	var jet = null
	if g.has_meta("water_jet"):
		jet = g.get_meta("water_jet")
	if not is_instance_valid(jet):
		jet = load("res://game/vfx/WaterJet.gd").new()
		jet.game = g
		g.scene_root.add_child(jet)
		jet.top_level = true
		jet.global_transform = Transform3D.IDENTITY
		jet._build()
		g.set_meta("water_jet", jet)
	jet.fire(origin, dir, reach, power, victims)
	return jet


func _ground_at(x: float, z: float, ref_y: float) -> float:
	# A physics ray first: the outer world (beach, city, roads) is not in
	# _ground_height's village terrain, and there the jet used to arc UP into the air.
	var pl = game.get("player") if game != null else null
	if pl is CollisionObject3D and (pl as Node3D).is_inside_tree():
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, ref_y + 4.0, z), Vector3(x, ref_y - 30.0, z), 1 | (1 << 18))
		q.exclude = [(pl as CollisionObject3D).get_rid()]
		var hit := (pl as Node3D).get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			return float(hit.position.y)
	if game != null and game.has_method("_ground_height"):
		return float(game._ground_height(x, z, ref_y))
	return ref_y - 1.0


# Water under (x, z): the surface height, or NAN.
func _water_at(x: float, z: float) -> float:
	var vd = game.get("valley_dressing") if game != null else null
	if vd != null and vd.has_method("is_water") and vd.is_water(x, z):
		var fi = game.get("fishing")
		if fi != null and fi.has_method("water_height"):
			var w: float = fi.water_height(x, z)
			if not is_nan(w):
				return w
		return _ground_at(x, z, 0.0) + 0.05
	var oc = game.get("world_ocean") if game != null else null
	if oc != null and oc.has_method("is_sea") and oc.is_sea(x, z):
		return float(oc.surface_at(x, z))
	return NAN


# Distance to something solid along the jet, -1 for none. Only a real wall stops
# it: five rays (centre, above, below, left, right of the stream) must all hit, so
# a fence rail, a post or a pole never swallows the whole jet.
func _wall_dist(origin: Vector3, d: Vector3, reach: float) -> float:
	var pl = game.get("player") if game != null else null
	if pl == null or not pl.is_inside_tree():
		return -1.0
	var space: PhysicsDirectSpaceState3D = pl.get_world_3d().direct_space_state
	var side := Vector3(-d.z, 0.0, d.x)
	var offsets := [Vector3.ZERO, Vector3(0.0, 0.3, 0.0), Vector3(0.0, -0.35, 0.0), side * 0.35, -side * 0.35]
	var best := INF
	var hits := 0
	for off in offsets:
		var a: Vector3 = origin + off
		var q := PhysicsRayQueryParameters3D.create(a, a + d * reach, 0xFFFFFFFF & ~(1 << 18))
		q.exclude = [pl.get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		if hit.get("collider") is CharacterBody3D:
			continue # an enemy: the jet goes on through (the beam pierces)
		hits += 1
		best = minf(best, a.distance_to(hit.position))
	if hits < 5:
		return -1.0
	return best - 0.1


func fire(origin: Vector3, dir: Vector3, reach: float, power: float, victims: Array) -> void:
	var d := Vector3(dir.x, 0.0, dir.z)
	d = d.normalized() if d.length() > 0.001 else Vector3(0.0, 0.0, -1.0)
	var end_xz := origin + d * reach
	var end_y := _ground_at(end_xz.x, end_xz.z, origin.y - 1.0)
	var water := _water_at(end_xz.x, end_xz.z)
	_use_decal = is_nan(water)
	if not is_nan(water):
		end_y = water
	var wall := _wall_dist(origin, d, reach)
	last_plan = plan(origin, d, reach, power, end_y, wall, 0.0 if _use_decal else 0.3)
	if last_plan.stopped:
		# stopped by a wall: the jet ends at the hit height, not the ground
		end_y = maxf(end_y, origin.y - 0.4)
		last_plan = plan(origin, d, reach, power, end_y, wall, 0.0)
		_use_decal = false
	age = 0.0
	_ring_time = 0.0
	visible = true
	set_process(true)
	_place(origin)
	# No impact splashes beyond the wall that stopped the stream/gameplay.
	var visible_victims: Array = []
	for point in victims:
		if ((point as Vector3) - origin).dot(d) <= float(last_plan.reach):
			visible_victims.append(point)
	_fill_instances(origin, visible_victims)
	_light()


func _build() -> void:
	_rng.randomize()
	# stream
	_stream = MeshInstance3D.new()
	_stream.mesh = _tube()
	_stream_mat = ShaderMaterial.new()
	_stream_mat.shader = STREAM_SHADER
	_stream.material_override = _stream_mat
	_stream.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stream.top_level = true
	add_child(_stream)
	# droplets shed along the stream
	var drop_mesh := QuadMesh.new()
	drop_mesh.size = Vector2.ONE
	_shed = _multi(drop_mesh, SHED)
	_shed_mat = _mat(DROPS_SHADER)
	_shed_mat.set_shader_parameter("emit_mode", 0.0)
	_shed.material_override = _shed_mat
	_crown = _multi(drop_mesh, CROWN_END + VICTIM_DROPS * MAX_VICTIMS)
	_crown_mat = _mat(DROPS_SHADER)
	_crown_mat.set_shader_parameter("emit_mode", 1.0)
	_crown.material_override = _crown_mat
	# mist
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_mist = _multi(quad, MIST_STREAM + MIST_HANDS + MIST_END + MIST_VICTIM * MAX_VICTIMS)
	_mist_mat = _mat(MIST_SHADER)
	_mist.material_override = _mist_mat
	# foam ring
	_ring = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	_ring.mesh = plane
	_ring_mat = _mat(RING_SHADER)
	_ring.material_override = _ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.top_level = true
	_ring.visible = false
	add_child(_ring)
	# wet patch
	_decal = Decal.new()
	_decal.texture_albedo = _wet_texture()
	_decal.size = Vector3(2.6, 1.2, 2.6)
	_decal.upper_fade = 0.3
	_decal.lower_fade = 0.3
	_decal.normal_fade = 0.0
	_decal.top_level = true
	_decal.visible = false
	add_child(_decal)


func _multi(mesh: Mesh, count: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = count
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	add_child(mi)
	return mi


func _mat(shader: Shader) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	return m


static func _tube() -> ArrayMesh:
	if _tube_mesh != null:
		return _tube_mesh
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	for i in range(TUBE_U + 1):
		var u := float(i) / float(TUBE_U)
		for j in range(TUBE_A + 1):
			var a := float(j) / float(TUBE_A)
			verts.append(Vector3(0.0, 0.0, -u))
			uvs.append(Vector2(u, a))
			norms.append(Vector3(cos(a * TAU), sin(a * TAU), 0.0))
	for i in range(TUBE_U):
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


# An irregular dark blob: the wet patch left on dry ground.
static func _wet_texture() -> Texture2D:
	if _wet_tex != null:
		return _wet_tex
	var n := 96
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.09
	for y in n:
		for x in n:
			var px := (float(x) + 0.5) / n * 2.0 - 1.0
			var py := (float(y) + 0.5) / n * 2.0 - 1.0
			var r := sqrt(px * px + py * py)
			var wob := noise.get_noise_2d(x, y) * 0.32
			var a := clampf(smoothstep(1.0, 0.35, r + wob) * 0.72, 0.0, 1.0)
			# drier rim, wettest in the middle
			img.set_pixel(x, y, Color(0.045, 0.06, 0.08, a))
	_wet_tex = ImageTexture.create_from_image(img)
	return _wet_tex


func _place(origin: Vector3) -> void:
	var p := last_plan
	var d: Vector3 = p.dir
	var reach: float = p.reach
	_stream.global_transform = Transform3D(Basis.looking_at(d, Vector3.UP), origin)
	_stream.custom_aabb = AABB(Vector3(-2.5, -4.0, -reach - 2.5), Vector3(5.0, 8.0, reach + 5.0))
	_stream_mat.set_shader_parameter("reach", reach)
	_stream_mat.set_shader_parameter("drop", p.drop)
	_stream_mat.set_shader_parameter("arch", p.arch)
	# drawn a third thicker than the plan's number: from the usual camera
	# behind the child the plain stream read as a thin glass thread
	_stream_mat.set_shader_parameter("thick", p.thick * 1.35)
	var box := AABB(origin - Vector3(reach + 4.0, 6.0, reach + 4.0), Vector3(2.0 * (reach + 4.0), 12.0, 2.0 * (reach + 4.0)))
	for mi in [_shed, _crown, _mist]:
		mi.custom_aabb = box
	_shed_mat.set_shader_parameter("jet_dir", d)
	_shed_mat.set_shader_parameter("speed", 3.0 * p.thick)
	_shed_mat.set_shader_parameter("up_speed", 1.6)
	_shed_mat.set_shader_parameter("ground_y", float(p.end.y) - 0.15)
	_crown_mat.set_shader_parameter("jet_dir", d)
	_crown_mat.set_shader_parameter("speed", p.crown_speed)
	_crown_mat.set_shader_parameter("up_speed", p.crown_up)
	_crown_mat.set_shader_parameter("ground_y", float(p.end.y) - 0.1)
	_mist_mat.set_shader_parameter("jet_dir", d)
	_mist_mat.set_shader_parameter("peak", p.mist_peak)
	_mist_mat.set_shader_parameter("drift", 1.0 * p.thick)
	_mist_mat.set_shader_parameter("forward", 1.1)
	_mist_mat.set_shader_parameter("growth", 1.3)
	# the foam ring and the wet patch where it lands
	var e: Vector3 = p.end
	var rr: float = 2.1 * p.thick
	_ring.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3(rr, 1.0, rr)), e + Vector3(0.0, 0.05, 0.0))
	_ring_mat.set_shader_parameter("power", 1.0 if not p.strong else 1.2)
	_ring.visible = false
	_decal.visible = false
	_ring_on = not p.stopped
	if _use_decal:
		_decal.size = Vector3(2.5 * p.thick, 1.6, 2.5 * p.thick)
		_decal.global_transform = Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), e + Vector3(0.0, 0.1, 0.0))
		_decal.modulate = Color(1, 1, 1, 0.0)


# Writes one droplet / puff: birth point, birth time, life, size, seed.
func _put(i: int, pos: Vector3, birth: float, life: float, size: float, seed: float) -> void:
	var o := i * 16
	_buf[o + 0] = 1.0
	_buf[o + 1] = 0.0
	_buf[o + 2] = 0.0
	_buf[o + 3] = pos.x
	_buf[o + 4] = 0.0
	_buf[o + 5] = 1.0
	_buf[o + 6] = 0.0
	_buf[o + 7] = pos.y
	_buf[o + 8] = 0.0
	_buf[o + 9] = 0.0
	_buf[o + 10] = 1.0
	_buf[o + 11] = pos.z
	_buf[o + 12] = birth
	_buf[o + 13] = life
	_buf[o + 14] = size
	_buf[o + 15] = seed


func _along(origin: Vector3, u: float, jitter: float) -> Vector3:
	var p := last_plan
	var d: Vector3 = p.dir
	var side := Vector3(-d.z, 0.0, d.x) # perpendicular, horizontal
	var pt := origin + d * (u * float(p.reach))
	pt.y += arc_y(u, float(p.drop), float(p.arch))
	var r := (0.05 + 0.08 * smoothstep(0.0, 0.4, u) + 0.05 * u) * float(p.thick)
	return pt + side * _rng.randf_range(-1.0, 1.0) * r * jitter + Vector3(0.0, _rng.randf_range(-1.0, 1.0) * r * jitter, 0.0)


func _fill_instances(origin: Vector3, victims: Array) -> void:
	var p := last_plan
	var thick: float = p.thick
	var reach: float = p.reach
	var dead := -100.0
	var end: Vector3 = p.end
	# shed droplets
	_buf.resize(SHED * 16)
	var n_shed: int = p.shed
	for i in SHED:
		if i >= n_shed:
			_put(i, origin, dead, 0.1, 0.0, 0.0)
			continue
		var u := _rng.randf_range(0.1, 1.0)
		var b: float
		if i % 2 == 0:
			b = u * HEAD_T + _rng.randf() * (HOLD_T - u * HEAD_T)
		else:
			b = HOLD_T + _rng.randf() * BREAK_T
		_put(i, _along(origin, u, 1.1), b, _rng.randf_range(0.35, 0.75), _rng.randf_range(0.022, 0.05) * (0.8 + 0.3 * thick), _rng.randf() * 100.0)
	_shed.multimesh.buffer = _buf
	# crown at the end, plus the hit enemies
	var total_c := CROWN_END + VICTIM_DROPS * MAX_VICTIMS
	_buf.resize(total_c * 16)
	var n_crown: int = p.crown
	for i in CROWN_END:
		if i >= n_crown:
			_put(i, end, dead, 0.1, 0.0, 0.0)
			continue
		var ang := _rng.randf() * TAU
		var rad := _rng.randf() * 0.3 * thick
		var pos := end + Vector3(cos(ang) * rad, 0.04, sin(ang) * rad)
		var b2 := HEAD_T * 0.92 + _rng.randf() * (HOLD_T - HEAD_T + 0.12) * (0.4 + 0.6 * _rng.randf())
		_put(i, pos, b2, _rng.randf_range(0.5, 0.95), _rng.randf_range(0.018, 0.04) * (0.9 + 0.3 * thick), _rng.randf() * 100.0)
	for v in MAX_VICTIMS:
		for k in VICTIM_DROPS:
			var i2 := CROWN_END + v * VICTIM_DROPS + k
			if v >= victims.size():
				_put(i2, end, dead, 0.1, 0.0, 0.0)
				continue
			var vp: Vector3 = victims[v]
			var dist := clampf(origin.distance_to(vp) / maxf(reach, 1.0), 0.0, 1.0)
			_put(i2, vp, HEAD_T * dist + _rng.randf() * 0.32, _rng.randf_range(0.4, 0.8), _rng.randf_range(0.018, 0.036), _rng.randf() * 100.0)
	_crown.multimesh.buffer = _buf
	# mist
	var total_m := MIST_STREAM + MIST_HANDS + MIST_END + MIST_VICTIM * MAX_VICTIMS
	_buf.resize(total_m * 16)
	var m := 0
	for i in MIST_STREAM:
		var u2 := 0.2 + 0.8 * pow(_rng.randf(), 0.7)
		_put(m, _along(origin, u2, 0.8), u2 * HEAD_T + _rng.randf() * HOLD_T, _rng.randf_range(0.75, 1.25), _rng.randf_range(0.34, 0.62) * (0.85 + 0.3 * thick), _rng.randf() * 100.0)
		m += 1
	for i in MIST_HANDS:
		_put(m, origin + Vector3(0.0, 0.0, 0.0) + _rng.randf_range(-0.05, 0.05) * Vector3.ONE, _rng.randf() * HOLD_T, _rng.randf_range(0.5, 0.85), _rng.randf_range(0.1, 0.2), _rng.randf() * 100.0)
		m += 1
	for i in MIST_END:
		var a3 := _rng.randf() * TAU
		var r3 := _rng.randf() * 0.5 * thick
		_put(m, end + Vector3(cos(a3) * r3, 0.15, sin(a3) * r3), HEAD_T * 0.9 + _rng.randf() * 0.5, _rng.randf_range(0.8, 1.4), _rng.randf_range(0.35, 0.7) * (0.85 + 0.3 * thick), _rng.randf() * 100.0)
		m += 1
	for v in MAX_VICTIMS:
		for k in MIST_VICTIM:
			if v >= victims.size():
				_put(m, end, dead, 0.1, 0.0, 0.0)
			else:
				var vp2: Vector3 = victims[v]
				var dist2 := clampf(origin.distance_to(vp2) / maxf(reach, 1.0), 0.0, 1.0)
				_put(m, vp2 + Vector3(_rng.randf_range(-0.2, 0.2), _rng.randf_range(-0.3, 0.2), _rng.randf_range(-0.2, 0.2)), HEAD_T * dist2 + _rng.randf() * 0.25, _rng.randf_range(0.5, 0.9), _rng.randf_range(0.3, 0.55), _rng.randf() * 100.0)
			m += 1
	_mist.multimesh.buffer = _buf


func _light() -> void:
	var c := light_color(game)
	var v := Vector3(c.r, c.g, c.b)
	_shed_mat.set_shader_parameter("light_col", v)
	_crown_mat.set_shader_parameter("light_col", v)
	_mist_mat.set_shader_parameter("light_col", v)
	_ring_mat.set_shader_parameter("light_col", v)
	_stream_mat.set_shader_parameter("daylight", clampf(maxf(c.r, maxf(c.g, c.b)), 0.25, 1.0))


func _process(delta: float) -> void:
	if age > DECAL_END + 0.2:
		visible = false
		_decal.visible = false
		_ring.visible = false
		set_process(false)
		return
	age += delta
	var t := age
	var alive := stream_alive(t)
	_stream.visible = alive
	if alive:
		_stream_mat.set_shader_parameter("age", t)
		_stream_mat.set_shader_parameter("head", head_at(t))
		_stream_mat.set_shader_parameter("tail", tail_at(t))
		_stream_mat.set_shader_parameter("dissolve", dissolve_at(t))
	var drops_on := t < TOTAL
	_shed.visible = drops_on
	_crown.visible = drops_on
	_mist.visible = drops_on
	if drops_on:
		_shed_mat.set_shader_parameter("age", t)
		_crown_mat.set_shader_parameter("age", t)
		_mist_mat.set_shader_parameter("age", t)
	# foam ring from the moment the front lands
	var rt := (t - HEAD_T * 0.9) / 0.85
	_ring.visible = _ring_on and rt >= 0.0 and rt < 1.0
	if _ring.visible:
		_ring_mat.set_shader_parameter("t", rt)
	# the wet patch darkens as the jet lands, then dries
	if _use_decal:
		var wet := smoothstep(HEAD_T, HEAD_T + 0.35, t) * (1.0 - smoothstep(DECAL_HOLD, DECAL_END, t))
		_decal.visible = wet > 0.01
		_decal.modulate = Color(1, 1, 1, wet)
