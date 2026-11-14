extends Node3D
# Quạt Ba Tiêu (Q with the fan): one gust. Replaces the pack's neon leaf cards
# with wind you can read: white streaks racing out over the gameplay cone
# (Combat.fan_gust's reach and arc), waving and lifting as they go, and a few
# curls rolling forward (shaders/vfx_wind_streak.gdshader). The leaves and the
# dust it kicks up stay with Fx (leaf_whirl, dust). Pooled: one node, reused.
#
#   FanGust.cast(game, origin, dir, reach, arc_deg, power)
# Pure visuals.

const WaterJet = preload("res://game/vfx/WaterJet.gd")
const SHADER = preload("res://shaders/vfx_wind_streak.gdshader")
const LIFE := 0.8
const STREAKS := 42
const SEGMENTS := 16

var game
var age := 99.0
var _mi: MeshInstance3D
var _mat: ShaderMaterial


static func cast(g, origin: Vector3, dir: Vector3, reach: float, arc_deg: float, power := 1.0) -> Node3D:
	if g == null or g.get("scene_root") == null:
		return null
	var gust = g.get_meta("fan_gust") if g.has_meta("fan_gust") else null
	if not is_instance_valid(gust):
		gust = load("res://game/vfx/FanGust.gd").new()
		gust.game = g
		g.scene_root.add_child(gust)
		gust._build()
		g.set_meta("fan_gust", gust)
	gust.fire(origin, dir, reach, arc_deg, power)
	return gust


func _build() -> void:
	_mi = MeshInstance3D.new()
	_mi.mesh = _strips()
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mi.material_override = _mat
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mi)
	visible = false
	set_process(false)


func fire(origin: Vector3, dir: Vector3, reach: float, arc_deg: float, power: float) -> void:
	var d := Vector3(dir.x, 0.0, dir.z)
	d = d.normalized() if d.length() > 0.001 else Vector3.FORWARD
	global_transform = Transform3D(Basis.looking_at(d, Vector3.UP), origin)
	_mi.custom_aabb = AABB(Vector3(-reach, -2.0, -reach - 1.0), Vector3(reach * 2.0, 5.0, reach + 2.0))
	_mat.set_shader_parameter("reach", reach)
	_mat.set_shader_parameter("half_angle", deg_to_rad(arc_deg) * 0.5)
	_mat.set_shader_parameter("power", power)
	_mat.set_shader_parameter("life", LIFE)
	var c := WaterJet.light_color(game)
	_mat.set_shader_parameter("light_col", Vector3(c.r, c.g, c.b))
	age = 0.0
	visible = true
	set_process(true)
	_mat.set_shader_parameter("age", 0.0)


func _process(delta: float) -> void:
	age += delta
	if age > LIFE:
		visible = false
		set_process(false)
		return
	_mat.set_shader_parameter("age", age)


static func _strips() -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7731
	for i in STREAKS:
		var seed := Color(rng.randf(), rng.randf(), rng.randf(), rng.randf())
		var base := verts.size()
		for k in SEGMENTS:
			var u := float(k) / float(SEGMENTS - 1)
			for side in 2:
				verts.append(Vector3.ZERO)
				uvs.append(Vector2(u, float(side)))
				cols.append(seed)
			if k < SEGMENTS - 1:
				var a := base + k * 2
				idx.append_array(PackedInt32Array([a, a + 1, a + 2, a + 1, a + 3, a + 2]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m
