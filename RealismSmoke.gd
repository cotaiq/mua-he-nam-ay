extends RefCounted
# Kitchen smoke (wave 3b Task 5 fix round 2). The imported scene drew its
# kitchen-smoke plumes as chains of flat plates in AtmosphereRoot_* (mesh_232
# instances, small at the roof and growing as they drift up). Under the
# realism materials those plates became an opaque grey stepped column, so
# convert_scene() hides them and this replaces each chain (up to 4) with a
# soft GPU-particle smoke column rising from the chain's source: billboard
# puffs with a noisy radial alpha sprite, unshaded, alpha-blended, depth-faded and
# shadowless, that rise 6–10 m, swell, fade and drift with the sky's wind.

const MAX_PLUMES := 4
const DAY := Color(0.74, 0.74, 0.73)
const NIGHT := Color(0.16, 0.17, 0.21)

var realism
var game
var materials: Array[StandardMaterial3D] = []
var plumes: Array[GPUParticles3D] = []
var sources: Array[Vector3] = []
var _sprite: Texture2D


func _init(owner, scene) -> void:
	realism = owner
	game = scene


# Hides the smoke plates under `atmo` (an AtmosphereRoot_* node) and returns
# the world-space source of each plate chain found there.
func take_plates(atmo: Node) -> Array[Vector3]:
	var plates: Array = [] # [centre, size]
	for mi in atmo.find_children("", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var ab := m.global_transform * m.mesh.get_aabb()
		# the plates are thin flat squares; the big atmosphere dome is not one
		var dims := [ab.size.x, ab.size.y, ab.size.z]
		dims.sort()
		if dims[2] > 12.0 or dims[0] > 0.35 * dims[2]:
			continue
		plates.append([ab.get_center(), dims[2]])
		m.visible = false
	plates.sort_custom(func(a, b): return a[1] < b[1])
	var found: Array[Vector3] = []
	if plates.is_empty():
		return found
	var smallest: float = plates[0][1]
	for p in plates:
		if p[1] > smallest * 1.35:
			break
		var c: Vector3 = p[0]
		var dup := false
		for s in found:
			if s.distance_to(c) < 3.0:
				dup = true
		if not dup:
			# the smallest plate hovers just above the roof: start a touch lower
			found.append(c - Vector3(0.0, float(p[1]) * 0.35, 0.0))
	return found


func build(root: Node, at: Array[Vector3]) -> void:
	for pos in at:
		if plumes.size() >= MAX_PLUMES:
			break
		sources.append(pos)
		plumes.append(_plume(root, pos))
	print("REALISM smoke: ", plumes.size(), " plume(s) at ", sources)


# The sky shader scrolls its clouds by -cloud_wind (world x, z): the smoke
# leans the same way.
func wind_dir() -> Vector3:
	var w := Vector2(0.004, 0.0015)
	if realism != null and realism.get("sky_material") != null:
		var v = realism.sky_material.get_shader_parameter("cloud_wind")
		if v is Vector2 and (v as Vector2).length() > 0.0:
			w = v
	var d := -w.normalized()
	return Vector3(d.x, 0.0, d.y)


func _plume(root: Node, pos: Vector3) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Kitchen smoke"
	p.amount = 60
	p.lifetime = 9.0
	p.preprocess = 9.0
	p.randomness = 0.4
	p.fixed_fps = 30
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.18
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 9.0
	pm.initial_velocity_min = 0.95
	pm.initial_velocity_max = 1.3
	# buoyancy fades as it cools; the breeze carries it off to one side
	var wind := wind_dir()
	pm.gravity = wind * 0.14 + Vector3(0.0, 0.02, 0.0)
	pm.damping_min = 0.02
	pm.damping_max = 0.06
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -9.0
	pm.angular_velocity_max = 9.0
	pm.scale_min = 0.45
	pm.scale_max = 0.7
	var grow := Curve.new()
	grow.max_value = 6.0
	grow.add_point(Vector2(0.0, 0.8))
	grow.add_point(Vector2(0.35, 2.4))
	grow.add_point(Vector2(1.0, 5.2))
	var gt := CurveTexture.new()
	gt.curve = grow
	pm.scale_curve = gt
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0.0))
	ramp.add_point(0.06, Color(1, 1, 1, 0.5))
	ramp.add_point(0.35, Color(0.97, 0.97, 0.97, 0.42))
	ramp.add_point(0.7, Color(0.95, 0.95, 0.95, 0.24))
	ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0.0))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	m.albedo_color = DAY
	m.albedo_texture = _smoke_sprite()
	# unshaded: a thin, sunlit smoke reads as one soft grey-white against the
	# sky; lit quads went brown on their shadow side. update() dims it at night.
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 1.2
	m.disable_receive_shadows = true
	q.material = m
	materials.append(m)
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-14.0, -1.0, -14.0), Vector3(28.0, 16.0, 28.0))
	root.add_child(p)
	p.global_position = pos
	return p


# A soft puff: radial falloff broken up by two octaves of noise, so the
# overlapping quads read as billowing smoke rather than round discs.
func _smoke_sprite() -> Texture2D:
	if _sprite != null:
		return _sprite
	var n := 96
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.07
	noise.fractal_octaves = 3
	noise.seed = 1991
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5 - n * 0.5, y + 0.5 - n * 0.5).length() / (n * 0.5)
			var nz := noise.get_noise_2d(x, y) * 0.5 + 0.5
			var r := clampf(1.0 - d * (0.85 + 0.35 * (1.0 - nz)), 0.0, 1.0)
			var a := r * r * (3.0 - 2.0 * r) * lerpf(0.55, 1.0, nz)
			var shade := lerpf(0.86, 1.0, nz)
			img.set_pixel(x, y, Color(shade, shade, shade, a))
	_sprite = ImageTexture.create_from_image(img)
	return _sprite


# Grey-white by day, a dim bluish grey under the moon.
var _last_blend := -1.0

func update(night_blend: float) -> void:
	if night_blend == _last_blend:
		return
	_last_blend = night_blend
	var c := DAY.lerp(NIGHT, night_blend)
	for m in materials:
		m.albedo_color = c
