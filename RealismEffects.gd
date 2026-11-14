extends RefCounted
# Photoreal versions of the game's effect objects, applied after the scene
# is built: the energy beam and charge ball (plasma + sparks), feathered
# flight wings, falling leaves, butterflies, fireflies, sun motes and fruit.

var realism
var game
var sparks: GPUParticles3D
var beam_sparks: GPUParticles3D


func _init(owner, scene) -> void:
	realism = owner
	game = scene


func _shader_mat(path: String, params: Dictionary = {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


func apply() -> void:
	_energy()
	_wings()
	_leaves()
	_butterflies()
	_glows()
	_fruit()


# ---------------------------------------------------------------- energy

func _energy() -> void:
	var noise: Texture2D = realism.noise_tex
	if game.kame_ball != null:
		game.kame_ball.material_override = _shader_mat("res://shaders/realism_energy.gdshader", {"noise_tex": noise, "intensity": 1.1, "flow": 1.5, "core_color": Color(0.55, 0.8, 1.0)})
		game.kame_ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sparks = _spark_emitter(0.35, 90)
		game.kame_ball.add_child(sparks)
	if game.kame_beam_root != null:
		var i := 0
		for beam in game.kame_beam_root.get_children():
			if beam is MeshInstance3D:
				var outer := i == 0
				beam.material_override = _shader_mat("res://shaders/realism_energy.gdshader", {
					"noise_tex": noise, "intensity": 3.2 if outer else 7.0, "flow": 4.0,
					"glow_color": Color(0.12, 0.45, 1.0) if outer else Color(0.5, 0.8, 1.0)})
				beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if beam.mesh is CylinderMesh:
					var cyl := (beam.mesh as CylinderMesh).duplicate() as CylinderMesh
					cyl.cap_top = false
					cyl.cap_bottom = false
					cyl.radial_segments = 48
					cyl.rings = 24
					beam.mesh = cyl
				i += 1
		beam_sparks = _spark_emitter(0.5, 160)
		var box := ParticleProcessMaterial.new()
		box.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		box.emission_box_extents = Vector3(0.4, 0.4, game.KAME_RANGE * 0.5)
		_spark_process(box)
		beam_sparks.process_material = box
		beam_sparks.position = Vector3(0.0, 0.0, game.KAME_RANGE * 0.5)
		beam_sparks.visibility_aabb = AABB(Vector3(-2, -2, -game.KAME_RANGE * 0.5 - 2), Vector3(4, 4, game.KAME_RANGE + 4))
		game.kame_beam_root.add_child(beam_sparks)
	if game.kame_light != null:
		game.kame_light.light_color = Color(0.55, 0.78, 1.0)
		game.kame_light.light_volumetric_fog_energy = 0.25
		game.kame_light.omni_attenuation = 2.0


func _spark_process(m: ParticleProcessMaterial) -> void:
	m.direction = Vector3(0, 1, 0)
	m.spread = 180.0
	m.initial_velocity_min = 0.6
	m.initial_velocity_max = 2.6
	m.gravity = Vector3(0, 0.4, 0)
	m.damping_min = 1.5
	m.damping_max = 3.0
	m.scale_min = 0.5
	m.scale_max = 1.3
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.8, 0.95, 1.0, 1.0))
	ramp.set_color(1, Color(0.1, 0.4, 1.0, 0.0))
	var tex := GradientTexture1D.new()
	tex.gradient = ramp
	m.color_ramp = tex


func _spark_emitter(radius: float, amount: int) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = 0.7
	p.local_coords = false
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = radius
	_spark_process(m)
	p.process_material = m
	var q := QuadMesh.new()
	q.size = Vector2(0.06, 0.06)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(3.0, 4.0, 6.0)
	mat.albedo_texture = _dot_texture()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	q.material = mat
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


var _dot: Texture2D

func _dot_texture() -> Texture2D:
	if _dot == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(0.5, 0.0)
		t.width = 32
		t.height = 32
		_dot = t
	return _dot


func update() -> void:
	if sparks != null:
		sparks.emitting = game.kame_ball.visible
	if beam_sparks != null:
		beam_sparks.emitting = game.kame_beam_root.visible


# ---------------------------------------------------------------- wings

func _wings() -> void:
	var mat := _shader_mat("res://shaders/realism_feather.gdshader")
	# ride on the realistic body's upper back instead of the old chibi pose
	var info: Dictionary = {}
	for body in realism.rigs:
		if body == game.player_visual or (game.player_visual != null and game.player_visual.is_ancestor_of(body)):
			info = realism.rigs[body]
	if not info.is_empty() and game.wings_node != null:
		var model: Node3D = info.model
		var skeleton: Skeleton3D = model.find_children("", "Skeleton3D", true, false)[0]
		var s: float = info.scale
		var holder: Node3D = realism.characters._holder(skeleton, "spine_03", Vector3(0.0, 0.06, -0.1) / s)
		game.wings_node.get_parent().remove_child(game.wings_node)
		holder.add_child(game.wings_node)
		game.wings_node.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.8 / s), Vector3.ZERO)
	for wing in [game.wing_l, game.wing_r]:
		if wing == null:
			continue
		var side := -1.0 if wing == game.wing_l else 1.0
		wing.mesh = _feather_wing(side)
		wing.material_override = mat
		wing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


# Layered feather cards: long primaries fanning to the tip, secondaries
# along the trailing edge and short coverts over the leading edge.
func _feather_wing(side: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := [
		# [count, root_start, root_end, length_min, length_max, width, fan_from, fan_to, lift]
		[10, 0.55, 0.95, 0.55, 0.85, 0.11, -0.35, -1.25, 0.0],
		[9, 0.05, 0.55, 0.42, 0.55, 0.12, -1.35, -1.55, 0.01],
		[12, 0.05, 0.9, 0.2, 0.3, 0.1, -0.9, -1.2, 0.025],
	]
	for row in rows:
		var n: int = row[0]
		for i in n:
			var t := float(i) / float(maxi(n - 1, 1))
			var along := lerpf(row[1], row[2], t)
			var root := Vector3(side * along * 0.8, 0.16 * sin(along * PI) + row[8], 0.0)
			var ang := lerpf(row[6], row[7], t)
			var dir := Vector3(side * cos(ang + PI * 0.5) * -1.0, -0.1, sin(ang + PI * 0.5) * -1.0).normalized()
			dir = Vector3(side * absf(dir.x), dir.y, -absf(dir.z))
			var length := lerpf(row[3], row[4], t)
			var width: float = row[5]
			var right := dir.cross(Vector3.UP).normalized() * width * 0.5
			var a := root - right
			var b := root + right
			var c := root + dir * length + right
			var d := root + dir * length - right
			for v in [[a, Vector2(0, 0)], [b, Vector2(1, 0)], [c, Vector2(1, 1)], [a, Vector2(0, 0)], [c, Vector2(1, 1)], [d, Vector2(0, 1)]]:
				st.set_normal(Vector3.UP)
				st.set_uv(v[1])
				st.add_vertex(v[0])
	return st.commit()


# ---------------------------------------------------------------- leaves & butterflies

func _leaves() -> void:
	var colours := [Color("5f7a33"), Color("a08c3a"), Color("4c6b33")]
	var mats := []
	for i in 3:
		mats.append(_shader_mat("res://shaders/realism_leaf.gdshader", {"color": colours[i], "dry": 0.6 if i == 1 else 0.1}))
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.2)
	var i := 0
	for leaf in game.falling_leaves:
		var node: MeshInstance3D = leaf.node
		node.mesh = q
		node.material_override = mats[i % 3]
		i += 1


func _butterflies() -> void:
	var palette := [Color("e6b73c"), Color("d9d4c4"), Color("c7643a"), Color("7a9bc4")]
	var i := 0
	for b in game.butterflies:
		var mat := _shader_mat("res://shaders/realism_butterfly.gdshader", {"color": palette[i % 4]})
		for side_node in [b.left, b.right]:
			var wing: MeshInstance3D = side_node
			var side := -1.0 if side_node == b.left else 1.0
			var q := QuadMesh.new()
			q.size = Vector2(0.075, 0.07)
			q.center_offset = Vector3(0.0375, 0.0, 0.0)
			q.orientation = PlaneMesh.FACE_Y
			wing.mesh = q
			wing.scale = Vector3(side, 1.0, 1.0)
			wing.position = Vector3(side * 0.004, 0.005, 0.0)
			wing.material_override = mat
		for child in b.node.get_children():
			if child is MeshInstance3D and child != b.left and child != b.right:
				var capsule := CapsuleMesh.new()
				capsule.radius = 0.0045
				capsule.height = 0.034
				(child as MeshInstance3D).mesh = capsule
				(child as MeshInstance3D).material_override = realism._surface({"base": Color(0.08, 0.07, 0.06), "top": realism.FABRIC, "side": realism.FABRIC, "tint": 1.0, "object_space": true, "tile": 0.004, "macro": 0.0})
		i += 1


# ---------------------------------------------------------------- glows & fruit

func _glows() -> void:
	var q := QuadMesh.new()
	q.size = Vector2(0.22, 0.22)
	var fly := _shader_mat("res://shaders/realism_glow_sprite.gdshader", {"color": Color(0.75, 1.0, 0.35), "intensity": 4.0, "flicker": 1.0})
	for f in game.fireflies:
		var node: MeshInstance3D = f.node
		node.mesh = q
		node.material_override = fly
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mq := QuadMesh.new()
	mq.size = Vector2(0.05, 0.05)
	var mote := _shader_mat("res://shaders/realism_glow_sprite.gdshader", {"color": Color(1.0, 0.95, 0.8), "intensity": 0.6, "flicker": 0.6})
	for m in game.motes:
		var node: MeshInstance3D = m.node
		node.mesh = mq
		node.material_override = mote


func _fruit() -> void:
	var mango: Material = realism._surface({"base": Color(0.62, 0.66, 0.2), "top": realism.SKIN, "side": realism.SKIN, "tint": 1.0, "rough": 0.55, "spec": 0.65, "object_space": true, "tile": 0.06, "macro": 0.0})
	var ripe: Material = realism._surface({"base": Color(0.86, 0.66, 0.18), "top": realism.SKIN, "side": realism.SKIN, "tint": 1.0, "rough": 0.5, "spec": 0.65, "object_space": true, "tile": 0.06, "macro": 0.0})
	var i := 0
	for f in game.pick_fruits:
		(f.node as MeshInstance3D).material_override = mango if i % 3 else ripe
		i += 1
