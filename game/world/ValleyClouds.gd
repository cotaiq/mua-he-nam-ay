extends Node3D
# game/world/ValleyClouds.gd: the clouds and mist that make the valley a
# humid mountain basin (shaders/valley_cloud.gdshader, one MultiMesh per kind):
#   0 caps:  soft cloud hanging round the crests of the far ranges
#            (game/world/Backdrop.gd), partly hiding the peaks;
#   1 bands: long low banks of cloud lying between the mountains, round the
#            valley at 110-260 m, never over the village;
#   2 slope mist: patches of mist drifting through the forested hollows of
#            the mountain ring and round its summits, thickest in the morning;
#   3 water mist: a thin veil over the river, the canals, the pond and the
#            plunge pool of the waterfall.
# Everything drifts with the wind (game/world/Wind.gd, global wind_state) and
# is lit from the sun each frame (day, dusk, night).

const SHADER := "res://shaders/valley_cloud.gdshader"

var game
var counts := [0, 0, 0, 0]
var _mats: Array = [] # ShaderMaterial per kind
var _rng := RandomNumberGenerator.new()
var _items: Array = [[], [], [], []] # per kind: [Vector3 pos, Vector2 size, opacity]


func setup(g) -> Node3D:
	game = g
	name = "Valley clouds"
	if "--no-clouds" in OS.get_cmdline_user_args():
		return self
	_rng.seed = 5150
	_caps()
	_bands()
	_slope_mist()
	_water_mist()
	var drift := [[900.0, 1.6], [700.0, 2.2], [120.0, 0.9], [40.0, 0.35]]
	var soft := [220.0, 120.0, 25.0, 4.0]
	for k in 4:
		var mat := ShaderMaterial.new()
		mat.shader = load(SHADER)
		if game.realism != null:
			mat.set_shader_parameter("noise_tex", game.realism.noise_tex)
		mat.set_shader_parameter("drift_len", drift[k][0])
		mat.set_shader_parameter("drift_speed", drift[k][1])
		mat.set_shader_parameter("soft_depth", soft[k])
		mat.set_shader_parameter("near_fade", 1.0 if k < 2 else 0.6)
		mat.render_priority = k - 4 # the far kinds first, the mist over them
		_mats.append(mat)
		_build(k, mat)
	print("VALLEY CLOUDS: %d caps, %d band puffs, %d slope mist, %d water mist" % counts)
	_update(true)
	return self


func _process(_delta: float) -> void:
	_update(false)


var _last_update := -1.0


func _update(force: bool) -> void:
	if _mats.is_empty():
		return
	var now := Time.get_ticks_msec() * 0.001
	if not force and now - _last_update < 0.25:
		return
	_last_update = now
	var rl = game.realism
	var night := 0.0
	var to_sun := Vector3(0.3, 0.8, 0.2)
	var sun_c := Color(1.0, 0.97, 0.92)
	if rl != null and rl.sun != null:
		night = float(rl.night_blend)
		to_sun = rl.sun.global_transform.basis.z.normalized()
		sun_c = rl.sun.light_color
	var minute: float = float(game.minute) if "minute" in game else 600.0
	var hour := minute / 60.0
	# morning mist, burnt off by midday, a little back in the evening
	var morning := 1.0 - smoothstep(7.5, 11.0, hour)
	var evening := smoothstep(17.0, 19.5, hour)
	var mist := clampf(0.4 + 0.6 * morning + 0.25 * evening, 0.0, 1.0)
	var low_sun := 1.0 - smoothstep(0.05, 0.4, to_sun.y)
	var lit := Color(sun_c.r, sun_c.g, sun_c.b).lerp(Color(1.0, 0.72, 0.5), low_sun * 0.6)
	var shade := Color(0.56, 0.63, 0.74).lerp(Color(0.5, 0.45, 0.52), low_sun * 0.5)
	var bright := lerpf(1.55, 0.07, night) * lerpf(1.0, 0.75, low_sun)
	var dens := [1.0, 0.85 + 0.15 * mist, mist, 0.35 + 0.65 * mist]
	for k in _mats.size():
		var m: ShaderMaterial = _mats[k]
		m.set_shader_parameter("sun_dir", to_sun if night < 1.0 else Vector3(0.2, 0.6, -0.7))
		m.set_shader_parameter("sun_col", Vector3(lit.r, lit.g, lit.b))
		m.set_shader_parameter("shade_col", Vector3(shade.r, shade.g, shade.b))
		m.set_shader_parameter("brightness", bright)
		m.set_shader_parameter("density", dens[k] * lerpf(1.0, 0.6, night))


# ---------------------------------------------------------------- placement

func _put(kind: int, pos: Vector3, w: float, h: float, opacity: float) -> void:
	(_items[kind] as Array).append([pos, Vector2(w, h), opacity])
	counts[kind] += 1


func _caps() -> void:
	var bd = game.backdrop
	if bd == null or bd._land.is_empty():
		return
	var steps: int = bd.A_STEPS
	var a_idx := 0.0
	while a_idx < float(steps):
		var a := TAU * a_idx / float(steps)
		var land: float = bd._land[int(a_idx) % steps]
		a_idx += float(steps) / 64.0 * _rng.randf_range(0.7, 1.3)
		if land < 0.5:
			continue
		# the highest ground along this bearing
		var best_h := -1.0
		var best_r := 0.0
		var r0: float = bd._edge(a) + 1400.0
		var r := r0
		while r < r0 + 5600.0:
			var x := cos(a) * r
			var z := sin(a) * r
			var hh: float = bd.height_at(a * float(steps) / TAU, r, x, z)
			if hh > best_h:
				best_h = hh
				best_r = r
			r += 150.0
		if best_h < 450.0:
			continue
		var c := Vector3(cos(a) * best_r, best_h, sin(a) * best_r)
		var puffs := _rng.randi_range(3, 6)
		for i in puffs:
			var off := Vector3(_rng.randf_range(-520.0, 520.0), 0.0, _rng.randf_range(-520.0, 520.0))
			var y := best_h * _rng.randf_range(0.62, 0.98)
			var w := _rng.randf_range(380.0, 820.0)
			_put(0, Vector3(c.x + off.x, y, c.z + off.z), w, w * _rng.randf_range(0.45, 0.7), _rng.randf_range(0.75, 1.0))


func _bands() -> void:
	var bd = game.backdrop
	var n := 11
	for b in n:
		var a := TAU * (float(b) + _rng.randf_range(-0.3, 0.3)) / float(n)
		var r := _rng.randf_range(650.0, 1800.0)
		var y := _rng.randf_range(120.0, 300.0)
		var tangent := Vector3(-sin(a), 0.0, cos(a))
		var length := _rng.randf_range(500.0, 1100.0)
		var puffs := int(length / 120.0)
		var sea_side := false
		if bd != null and not bd._land.is_empty():
			sea_side = bd._land[int(fposmod(a / TAU, 1.0) * float(bd.A_STEPS)) % bd.A_STEPS] < 0.3
		for i in puffs:
			var t := (float(i) / float(maxi(puffs - 1, 1)) - 0.5) * length
			var p := Vector3(cos(a) * r, y, sin(a) * r) + tangent * t
			p += Vector3(_rng.randf_range(-60.0, 60.0), _rng.randf_range(-18.0, 18.0), _rng.randf_range(-60.0, 60.0))
			var w := _rng.randf_range(170.0, 300.0)
			if _rng.randf() < 0.25:
				continue # a break in the bank
			var op := _rng.randf_range(0.45, 0.75) * (0.6 if sea_side else 1.0)
			# thinner at the ends of a bank
			op *= 0.55 + 0.45 * (1.0 - absf(t / (length * 0.5)))
			_put(1, p, w, w * _rng.randf_range(0.28, 0.42), op)


func _slope_mist() -> void:
	var mt = game.mountains
	var vf = game.valley_forest
	if mt == null or not mt.ok:
		return
	var placed := 0
	var tries := 0
	while placed < 30 and tries < 4000:
		tries += 1
		var x := _rng.randf_range(mt.x0 + 20.0, mt.x0 + float(mt.n) - 20.0)
		var z := _rng.randf_range(mt.z0 + 20.0, mt.z0 + float(mt.n) - 20.0)
		if Vector2(x + 8.0, z + 25.0).length() < 175.0:
			continue # the village and its fields stay clear
		if not mt.in_zone(x, z):
			continue
		var mk: Color = mt.mask_at(x, z)
		var f: float = vf.forest_at(x, z) if vf != null and vf._mass != null else 0.5
		# damp hollows and forest
		if mk.b + f * 0.6 < 0.55:
			continue
		var y: float = mt.height(x, z)
		# a few big, faint banks and more small wisps
		var big := pow(_rng.randf(), 2.2)
		var w := lerpf(30.0, 150.0, big)
		_put(2, Vector3(x, y + _rng.randf_range(8.0, 22.0) + big * 12.0, z), w, w * _rng.randf_range(0.28, 0.42), lerpf(0.5, 0.28, big) * _rng.randf_range(0.7, 1.0))
		placed += 1
	for s: Vector3 in mt.summits:
		for i in 2:
			var w := _rng.randf_range(50.0, 90.0)
			var off := Vector3(_rng.randf_range(-40.0, 40.0), _rng.randf_range(6.0, 22.0), _rng.randf_range(-40.0, 40.0))
			_put(2, s + off, w, w * 0.4, _rng.randf_range(0.3, 0.5))


func _water_mist() -> void:
	var rl = game.realism
	if rl == null or game.scene_root == null:
		return
	var shader: Shader = rl.water_shader
	var seen := {}
	for mi in game.scene_root.find_children("", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not m.is_visible_in_tree():
			continue
		var is_water := false
		for si in m.mesh.get_surface_count():
			var mat := m.get_active_material(si) as ShaderMaterial
			if mat != null and mat.shader == shader:
				is_water = true
				break
		if not is_water:
			continue
		var xf := m.global_transform
		for si in m.mesh.get_surface_count():
			var arr := m.mesh.surface_get_arrays(si)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var step := maxi(1, verts.size() / 400)
			for i in range(0, verts.size(), step):
				var p := xf * verts[i]
				var k := Vector2i(floori(p.x / 16.0), floori(p.z / 16.0))
				if seen.has(k):
					continue
				seen[k] = true
				if _rng.randf() > 0.55:
					continue
				var w := _rng.randf_range(10.0, 20.0)
				_put(3, p + Vector3(0.0, _rng.randf_range(0.5, 1.4), 0.0), w, w * _rng.randf_range(0.16, 0.24), _rng.randf_range(0.1, 0.2))
	# the plunge pool: spray drifting off the fall
	var fall := game.scene_root.find_child("Waterfall mist", true, false) as Node3D
	if fall != null:
		var c := fall.global_position
		for i in 9:
			var w := _rng.randf_range(10.0, 22.0)
			var off := Vector3(_rng.randf_range(-9.0, 9.0), _rng.randf_range(1.0, 9.0), _rng.randf_range(0.0, 14.0))
			_put(3, c + off, w, w * _rng.randf_range(0.4, 0.6), _rng.randf_range(0.35, 0.55))
		# and a breath of cloud in the gorge above it
		for i in 4:
			var w := _rng.randf_range(30.0, 50.0)
			_put(2, c + Vector3(_rng.randf_range(-25.0, 25.0), _rng.randf_range(18.0, 34.0), _rng.randf_range(-20.0, 10.0)), w, w * 0.4, _rng.randf_range(0.3, 0.45))


# ---------------------------------------------------------------- build

func _build(kind: int, mat: ShaderMaterial) -> void:
	var list: Array = _items[kind]
	if list.is_empty():
		return
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = list.size()
	var box := AABB()
	for i in list.size():
		var it: Array = list[i]
		var p: Vector3 = it[0]
		var sz: Vector2 = it[1]
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(sz.x, sz.y, 1.0)), p))
		mm.set_instance_custom_data(i, Color(_rng.randf(), float(it[2]), _rng.randf(), float(kind)))
		var b := AABB(p - Vector3(sz.x, sz.y, sz.x), Vector3(sz.x, sz.y, sz.x) * 2.0)
		box = b if i == 0 else box.merge(b)
	var holder := MultiMeshInstance3D.new()
	holder.name = ["Cloud caps", "Cloud bands", "Slope mist", "Water mist"][kind]
	holder.multimesh = mm
	holder.material_override = mat
	holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var drift: float = mat.get_shader_parameter("drift_len")
	holder.custom_aabb = box.grow(drift)
	add_child(holder)
