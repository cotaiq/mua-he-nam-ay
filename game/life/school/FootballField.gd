extends Node3D
# game/life/FootballField.gd — the kids' football ground behind the school
# (sân bóng tự phát). A patch of trodden yellow-brown earth on the open land
# between the school's back yard and the road north, weeds thick at its
# edges and behind the goal, no lines, no stands. At its east end an old
# white-painted pipe goal with a sagging net, a chain-link fence behind it
# and a row of big trees along the canal; at the west end the other goal is
# two piles of bricks. Sandals kicked off at the side, water bottles, two
# bicycles leaning by the trees, school bags in a heap.
#
# Twelve village kids play a pickup game: two sides chase the ball, the one
# on it dribbles and shoots, a keeper minds the real goal, two watch from the
# side. The ball rolls, bounces, hits the posts and settles in the net; the
# player can run into it and kick it too.

const Kick = preload("res://game/life/school/KickPose.gd")
const FoliageCards = preload("res://game/FoliageCards.gd")

const CENTRE := Vector2(-0.5, -134.0) # world XZ of the centre spot
const HALF := Vector2(14.0, 8.5) # the played ground: half length (x), half width (z)
const MESH_HALF := Vector2(17.5, 11.5)
const STEP := 0.5
const GOAL_U := 14.2 # the pipe goal's line (+x end)
const GOAL_HALF_W := 2.5
const GOAL_H := 2.0
const GOAL_DEPTH := 1.3
const BRICK_U := -13.8 # the brick goal (-x end)
const FENCE_U := 16.0 # (the mountain footpath and the races' finish run along x = 20 behind it)
const LAWN_LIFT := 0.1 # the village lawn meshes lie this far over the terrain here
const RACE_GAP := Vector2(-3.8, 1.8) # v range kept clear of trees: the races' finish gate at z -135
const BALL_R := 0.11
const ACTIVE_R := 140.0 # the kids play while the player is this near (else they stand still)

var game
var ok := false
var centre := Vector3.ZERO # world, at the ground
var axis := Vector3(1, 0, 0) # along the pitch, toward the pipe goal
var kids: Array = [] # {node, anim, kick, team, role, pos: Vector2 (local), yaw, speed, home: Vector2, clip, t}
var ball_pos := Vector3.ZERO # world
var ball_vel := Vector3.ZERO
var goals := 0
var _ball: MeshInstance3D
var _heights := PackedFloat32Array() # the ground under the mesh grid
var _gw := 0
var _gh := 0
var _state := "play" # play | goal | out
var _state_t := 0.0
var _carrier := -1
var _touch_t := 0.0
var _think_t := 0.0
var _rng := RandomNumberGenerator.new()
var _player_touch := 0.0
var _mat_cache := {}
var _hinted := false


func setup(g) -> Node3D:
	game = g
	name = "FootballField"
	_rng.seed = 1991_07
	return self


func _ready() -> void:
	var y: float = _ground(CENTRE.x, CENTRE.y)
	centre = Vector3(CENTRE.x, y, CENTRE.y)
	_sample_heights()
	_build_ground()
	_build_goal()
	_build_brick_goal()
	_build_fence()
	_build_trees()
	_build_props()
	_build_ball()
	_spawn_kids()
	_filter_grass()
	_clear_tufts()
	_floor()
	_build_signs()
	ok = true
	print("FOOTBALL FIELD at %s: %d kids" % [centre, kids.size()])


# ------------------------------------------------------------ frame

func world(u: float, v: float) -> Vector3:
	return Vector3(CENTRE.x + u, height_at(u, v), CENTRE.y + v)


func local(p: Vector3) -> Vector2:
	return Vector2(p.x - CENTRE.x, p.z - CENTRE.y)


# The drawn ground (the lawn meshes' ray-only colliders, else the terrain).
func _ground(x: float, z: float) -> float:
	var h: float = game._ground_height(x, z)
	if is_inside_tree():
		var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, h + 2.0, z), Vector3(x, h - 1.0, z), 1 << 18))
		if not hit.is_empty():
			h = maxf(h, float(hit.position.y))
	return h + LAWN_LIFT


func _sample_heights() -> void:
	_gw = int(MESH_HALF.x * 2.0 / STEP) + 1
	_gh = int(MESH_HALF.y * 2.0 / STEP) + 1
	_heights.resize(_gw * _gh)
	for j in _gh:
		for i in _gw:
			var u := -MESH_HALF.x + float(i) * STEP
			var v := -MESH_HALF.y + float(j) * STEP
			var bump := (_vnoise(u * 0.35, v * 0.35) - 0.5) * 0.06 + (_vnoise(u * 1.3 + 7.0, v * 1.3) - 0.5) * 0.02
			_heights[j * _gw + i] = _ground(CENTRE.x + u, CENTRE.y + v) + 0.02 + bump - 0.025 * _wear(u, v)


# The ground surface at local (u, v), as drawn.
func height_at(u: float, v: float) -> float:
	if _heights.is_empty():
		return _ground(CENTRE.x + u, CENTRE.y + v)
	var fi := clampf((u + MESH_HALF.x) / STEP, 0.0, float(_gw - 1) - 0.001)
	var fj := clampf((v + MESH_HALF.y) / STEP, 0.0, float(_gh - 1) - 0.001)
	var i := int(fi)
	var j := int(fj)
	var tx := fi - float(i)
	var tz := fj - float(j)
	var a := lerpf(_heights[j * _gw + i], _heights[j * _gw + i + 1], tx)
	var b := lerpf(_heights[(j + 1) * _gw + i], _heights[(j + 1) * _gw + i + 1], tx)
	return lerpf(a, b, tz)


# 0..1 how much bare earth: a rounded patch thinning at its edges, weedier
# along the sides and behind the goal.
func earth(u: float, v: float) -> float:
	var q := Vector2(absf(u), absf(v)) - (HALF - Vector2(4.0, 4.0))
	var d := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - 4.0
	var r := clampf(-d / 4.5 + 0.2, 0.0, 1.0)
	r *= 1.0 - 0.35 * smoothstep(5.5, 9.5, absf(v))
	if u > GOAL_U - 0.5:
		r *= 1.0 - smoothstep(GOAL_U - 0.5, GOAL_U + 1.8, u) * 0.8
	r *= 0.85 + 0.3 * _vnoise(u * 0.21 + 3.0, v * 0.21 - 5.0)
	return clampf(r, 0.0, 1.0)


# 0..1 how trodden: the middle and the two goal mouths.
func _wear(u: float, v: float) -> float:
	var mid := exp(-(pow(u / 10.5, 2.0) + pow(v / 4.2, 2.0)))
	var g1 := exp(-(pow((u - (GOAL_U - 2.2)) / 3.0, 2.0) + pow(v / 2.8, 2.0)))
	var g2 := exp(-(pow((u - (BRICK_U + 2.0)) / 3.0, 2.0) + pow(v / 2.8, 2.0)))
	return clampf(maxf(mid * 0.8, maxf(g1, g2)), 0.0, 1.0)


func _vnoise(x: float, z: float) -> float:
	var xi := floorf(x)
	var zi := floorf(z)
	var fx := x - xi
	var fz := z - zi
	fx = fx * fx * (3.0 - 2.0 * fx)
	fz = fz * fz * (3.0 - 2.0 * fz)
	var a := _h(xi, zi)
	var b := _h(xi + 1.0, zi)
	var c := _h(xi, zi + 1.0)
	var d := _h(xi + 1.0, zi + 1.0)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fz)


static func _h(x: float, z: float) -> float:
	return fposmod(sin(x * 127.1 + z * 311.7) * 43758.5453, 1.0)


# ------------------------------------------------------------ the ground

func _build_ground() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in _gh - 1:
		for i in _gw - 1:
			var corners: Array = []
			for k: Vector2i in [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i + 1, j + 1), Vector2i(i, j + 1)]:
				var u := -MESH_HALF.x + float(k.x) * STEP
				var v := -MESH_HALF.y + float(k.y) * STEP
				corners.append([Vector3(CENTRE.x + u, _heights[k.y * _gw + k.x], CENTRE.y + v), Color(earth(u, v), _wear(u, v), 0.0)])
			var skip := true
			for c: Array in corners:
				if (c[1] as Color).r > 0.02:
					skip = false
			if skip:
				continue
			# Godot's front face is clockwise seen from above (+y)
			for tri: Array in [[0, 1, 2], [0, 2, 3]]:
				for t: int in tri:
					st.set_color(corners[t][1])
					st.set_normal(Vector3.UP)
					st.add_vertex(corners[t][0])
	st.generate_normals()
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/field_dirt.gdshader")
	m.set_shader_parameter("albedo_layers", game.realism.albedo_layers)
	m.set_shader_parameter("pack_layers", game.realism.pack_layers)
	m.set_shader_parameter("noise_tex", game.realism.noise_tex)
	var mi := MeshInstance3D.new()
	mi.name = "Field ground"
	mi.mesh = st.commit()
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# The lawn's grass blades keep off the bare earth, a few weeds stay on it.
func _filter_grass() -> void:
	var rl = game.realism
	if rl == null or rl.grass == null or not ("road_filter" in rl.grass):
		return
	var before: Callable = rl.grass.road_filter
	rl.grass.road_filter = func(x: float, z: float) -> bool:
		if before.is_valid() and before.call(x, z):
			return true
		var u := x - CENTRE.x
		var v := z - CENTRE.y
		if absf(u) > MESH_HALF.x or absf(v) > MESH_HALF.y:
			return false
		var e := earth(u, v) + (_vnoise(x * 0.19, z * 0.19) - 0.5) * 0.6
		if e < 0.4:
			return false
		return _h(x * 3.1, z * 2.7) > 0.05 * (1.0 - _wear(u, v))
	rl.grass.set_density(rl.grass.density)


# The scene's big grass tufts come off the bare earth (a few stay as weeds).
func _clear_tufts() -> void:
	var removed := 0
	for mmi in game.scene_root.find_children("", "MultiMeshInstance3D", true, false):
		var mm: MultiMesh = (mmi as MultiMeshInstance3D).multimesh
		if mm == null or mm.mesh == null or mm.mesh.get_aabb().size.y > 2.5:
			continue
		var gx: Transform3D = (mmi as MultiMeshInstance3D).global_transform
		var ab: AABB = gx * (mmi as MultiMeshInstance3D).get_aabb()
		if ab.end.x < CENTRE.x - MESH_HALF.x or ab.position.x > CENTRE.x + MESH_HALF.x or ab.end.z < CENTRE.y - MESH_HALF.y or ab.position.z > CENTRE.y + MESH_HALF.y:
			continue
		var xfs: Array = (mmi as Node).get_meta("instance_xf", [])
		var from_meta := xfs.size() == mm.instance_count
		for i in mm.instance_count:
			var lx: Transform3D = xfs[i] if from_meta else mm.get_instance_transform(i)
			if lx.basis.get_scale().x < 0.001:
				continue
			var o := (gx * lx).origin
			var u := o.x - CENTRE.x
			var v := o.z - CENTRE.y
			if absf(u) > MESH_HALF.x or absf(v) > MESH_HALF.y:
				continue
			if earth(u, v) + (_h(o.x, o.z) - 0.5) * 0.3 > 0.3 and _h(o.z * 1.7, o.x) > 0.06:
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.0001), lx.origin))
				removed += 1
	print("FOOTBALL FIELD cleared %d grass tufts off the earth" % removed)


# Walkable at the drawn height (the lawn meshes lie over the terrain here).
func _floor() -> void:
	var body := StaticBody3D.new()
	body.name = "Field floor"
	add_child(body)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(HALF.x * 2.0 + 4.0, 0.3, HALF.y * 2.0 + 4.0)
	cs.shape = box
	cs.position = Vector3(CENTRE.x, centre.y - 0.15, CENTRE.y)
	body.add_child(cs)


# ------------------------------------------------------------ signposts

const WorldSigns = preload("res://game/life/village/WorldSigns.gd")

# Two painted boards on wooden posts so the ground can be found: one on the
# way in from the school gate, pointing the way (the walk round the school
# is 130 m), one at the field's own entrance.
func _build_signs() -> void:
	_signpost(Vector2(-9.0, -52.0), Vector3(0, 0, 1), "SÂN BÓNG LÀNG  →  130 m", Color("#5a7a3a"))
	_signpost(Vector2(4.5, -124.0), Vector3(0, 0, 1), "SÂN BÓNG LÀNG", Color("#5a7a3a"))


func _signpost(at: Vector2, out: Vector3, text: String, paint: Color) -> void:
	var y: float = game._ground_height(at.x, at.y)
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.modulate = paint
	add_child(l)
	var font: Font = ThemeDB.fallback_font
	var w := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, 64).x * WorldSigns.PIXEL + WorldSigns.MARGIN.x * 2.0
	var board_y := y + 1.9
	WorldSigns._board(game, l, Vector3(at.x, board_y, at.y), out, false)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var side := Vector3(out.z, 0.0, -out.x)
	for k: float in [-1.0, 1.0]:
		var foot := Vector3(at.x, y, at.y) + side * (w * 0.5 - 0.12) * k - out * 0.09
		_pipe(st, foot - Vector3(0, 0.25, 0), foot + Vector3(0, 2.3, 0), 0.055, Color(0.36, 0.26, 0.18), 6)
	st.generate_normals()
	_mesh(st, "brick", "Signpost " + text.left(12))
	var body := StaticBody3D.new()
	add_child(body)
	for k: float in [-1.0, 1.0]:
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.07
		cyl.height = 2.2
		cs.shape = cyl
		cs.position = Vector3(at.x, y + 1.1, at.y) + side * (w * 0.5 - 0.12) * k - out * 0.09
		body.add_child(cs)


# ------------------------------------------------------------ materials

func _mat(key: String) -> Material:
	if _mat_cache.has(key):
		return _mat_cache[key]
	if key == "bark":
		_mat_cache[key] = game.realism.prop_material(Color(0.36, 0.3, 0.24))
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.75
	match key:
		"pipe":
			m.roughness = 0.5
			m.metallic_specular = 0.6
		"net":
			m.vertex_color_use_as_albedo = false
			m.albedo_texture = _net_texture(false)
			m.albedo_color = Color(0.9, 0.9, 0.86)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.4
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.roughness = 0.95
		"fence":
			m.vertex_color_use_as_albedo = false
			m.albedo_texture = _net_texture(true)
			m.albedo_color = Color(0.62, 0.63, 0.62)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.4
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.metallic = 0.5
			m.roughness = 0.55
		"brick":
			m.roughness = 0.95
		"plastic":
			m.roughness = 0.35
		"bottle":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.1
			m.metallic_specular = 0.8
	_mat_cache[key] = m
	return m


# A tiling net (square mesh, 10 cm) or chain-link (diamonds) texture.
func _net_texture(chain: bool) -> ImageTexture:
	var n := 64
	var img := Image.create(n, n, true, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in n:
		for x in n:
			var on := false
			if chain:
				var a := posmod(x + y, 32)
				var b := posmod(x - y, 32)
				on = a < 3 or b < 3
			else:
				on = posmod(x, 32) < 3 or posmod(y, 32) < 3
			if on:
				img.set_pixel(x, y, Color(1, 1, 1, 1))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _mesh(st: SurfaceTool, key: String, name_: String, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name_
	mi.mesh = st.commit()
	mi.material_override = _mat(key)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 220.0
	add_child(mi)
	return mi


# ------------------------------------------------------------ the pipe goal

func _build_goal() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := 0.045
	var u0 := GOAL_U
	var u1 := GOAL_U + GOAL_DEPTH
	var paint := Color(0.86, 0.85, 0.8)
	var posts: Array = []
	for s: float in [-1.0, 1.0]:
		var foot := world(u0, s * GOAL_HALF_W)
		var top := foot + Vector3(0.0, GOAL_H, 0.0)
		# old paint: rust and mud splashed up the feet
		_pipe(st, foot - Vector3(0, 0.1, 0), foot + Vector3(0, 0.45, 0), r, Color(0.5, 0.4, 0.3))
		_pipe(st, foot + Vector3(0, 0.45, 0), top, r, paint)
		posts.append(top)
		# the back: a low rear post, a stay up to the crossbar, a ground bar
		var back := world(u1, s * GOAL_HALF_W)
		_pipe(st, back - Vector3(0, 0.05, 0), back + Vector3(0, 0.9, 0), r * 0.8, paint.darkened(0.12))
		_pipe(st, back + Vector3(0, 0.9, 0), top, r * 0.8, paint.darkened(0.08))
		_pipe(st, foot + Vector3(0, 0.03, 0), back + Vector3(0, 0.03, 0), r * 0.7, Color(0.55, 0.48, 0.4))
	_pipe(st, (posts[0] as Vector3) - Vector3(0, 0, r), (posts[1] as Vector3) + Vector3(0, 0, r), r, paint)
	_pipe(st, world(u1, -GOAL_HALF_W) + Vector3(0, 0.03, 0), world(u1, GOAL_HALF_W) + Vector3(0, 0.03, 0), r * 0.7, Color(0.55, 0.48, 0.4))
	# rust spots
	for k in 7:
		var s := -1.0 if k % 2 == 0 else 1.0
		var hgt := _rng.randf_range(0.5, 1.9)
		var p := world(u0, s * GOAL_HALF_W) + Vector3(0.0, hgt, 0.0)
		_pipe(st, p, p + Vector3(0, _rng.randf_range(0.03, 0.12), 0), r + 0.004, Color(0.55, 0.33, 0.2).lerp(paint, 0.3))
	for k in 5:
		var z := _rng.randf_range(-GOAL_HALF_W + 0.3, GOAL_HALF_W - 0.3)
		var p := world(u0, 0.0) + Vector3(0.0, GOAL_H, z)
		_pipe(st, p, p + Vector3(0, 0, _rng.randf_range(0.04, 0.16)), r + 0.004, Color(0.58, 0.4, 0.26).lerp(paint, 0.35))
	st.generate_normals()
	_mesh(st, "pipe", "Goal frame")
	_build_net(u0, u1)
	# the frame stops a player like the real thing
	var body := StaticBody3D.new()
	body.name = "Goal posts"
	add_child(body)
	for s: float in [-1.0, 1.0]:
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.06
		cyl.height = GOAL_H
		cs.shape = cyl
		cs.position = world(u0, s * GOAL_HALF_W) + Vector3(0, GOAL_H * 0.5, 0)
		body.add_child(cs)


# The net: roof, back and sides, hanging slack from the frame.
func _build_net(u0: float, u1: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nu := 12
	var nv := 10
	var net := func(fa: Callable, uv_w: float, uv_h: float) -> void:
		for j in nv:
			for i in nu:
				var q: Array = []
				for c: Vector2 in [Vector2(i, j), Vector2(i + 1, j), Vector2(i + 1, j + 1), Vector2(i, j + 1)]:
					q.append([fa.call(c.x / float(nu), c.y / float(nv)), Vector2(c.x / float(nu) * uv_w, c.y / float(nv) * uv_h) / 0.1])
				for t: Array in [[0, 1, 2], [0, 2, 3]]:
					for k: int in t:
						st.set_normal(Vector3.UP)
						st.set_uv(q[k][1])
						st.add_vertex(q[k][0])
	var W := GOAL_HALF_W
	# the back: from the stays down to the rear bar, bellied out behind and
	# sagging in the middle
	var back_fn := func(a: float, b: float) -> Vector3:
		var z := lerpf(-W, W, a)
		var top := world(u1 - 0.1, z) + Vector3(0, GOAL_H * 0.92, 0)
		var bot := world(u1, z) + Vector3(0, 0.03, 0)
		var belly := sin(b * PI) * sin(a * PI)
		return top.lerp(bot, b) + axis * belly * 0.35 - Vector3(0, belly * 0.18 + sin(a * PI) * 0.1 * (1.0 - b), 0)
	net.call(back_fn, W * 2.0, GOAL_H)
	# the roof: crossbar back to the stays, drooping
	var roof_fn := func(a: float, b: float) -> Vector3:
		var z := lerpf(-W, W, a)
		var front := world(u0, z) + Vector3(0, GOAL_H, 0)
		var back := world(u1 - 0.1, z) + Vector3(0, GOAL_H * 0.92, 0)
		return front.lerp(back, b) - Vector3(0, sin(a * PI) * sin(b * PI) * 0.28 + sin(a * PI) * 0.1 * b, 0)
	net.call(roof_fn, W * 2.0, GOAL_DEPTH)
	# the sides: between post, stay and ground bar
	for s: float in [-1.0, 1.0]:
		var side_fn := func(a: float, b: float) -> Vector3:
			var z := s * W
			var top := world(u0, z).lerp(world(u1 - 0.1, z), a) + Vector3(0, lerpf(GOAL_H, GOAL_H * 0.92, a), 0)
			var bot := world(lerpf(u0, u1, a), z) + Vector3(0, 0.03, 0)
			return top.lerp(bot, b) + Vector3(0, 0, s * sin(b * PI) * sin(a * PI) * 0.12)
		net.call(side_fn, GOAL_DEPTH, GOAL_H)
	_mesh(st, "net", "Goal net", false)


func _pipe(st: SurfaceTool, a: Vector3, b: Vector3, r: float, col: Color, sides := 8) -> void:
	var d := b - a
	if d.length() < 0.001:
		return
	var ax := d.normalized()
	var u := ax.cross(Vector3.UP if absf(ax.y) < 0.95 else Vector3.RIGHT).normalized()
	var v := ax.cross(u).normalized()
	st.set_color(col)
	for k in sides:
		var a0 := TAU * float(k) / float(sides)
		var a1 := TAU * float(k + 1) / float(sides)
		var n0 := u * cos(a0) + v * sin(a0)
		var n1 := u * cos(a1) + v * sin(a1)
		_tri(st, a + n0 * r, b + n0 * r, b + n1 * r, n0 + n1)
		_tri(st, a + n0 * r, b + n1 * r, a + n1 * r, n0 + n1)


static func _tri(st: SurfaceTool, p: Vector3, q: Vector3, r: Vector3, out: Vector3) -> void:
	if (r - p).cross(q - p).dot(out) < 0.0:
		var t := q
		q = r
		r = t
	st.add_vertex(p)
	st.add_vertex(q)
	st.add_vertex(r)


func _box(st: SurfaceTool, c: Vector3, basis: Basis, size: Vector3, col: Color) -> void:
	st.set_color(col)
	var h := size * 0.5
	for f: Array in [[Vector3.RIGHT, Vector3.BACK, Vector3.UP], [Vector3.UP, Vector3.RIGHT, Vector3.BACK], [Vector3.BACK, Vector3.UP, Vector3.RIGHT]]:
		for s: float in [-1.0, 1.0]:
			var n: Vector3 = (f[0] as Vector3) * s
			var e1: Vector3 = f[1]
			var e2: Vector3 = f[2]
			var o := n * h
			var a1 := e1 * h
			var a2 := e2 * h
			var pts := [o - a1 - a2, o + a1 - a2, o + a1 + a2, o - a1 + a2]
			for k in 4:
				pts[k] = c + basis * (pts[k] as Vector3)
			var wn := (basis * n).normalized()
			_tri(st, pts[0], pts[1], pts[2], wn)
			_tri(st, pts[0], pts[2], pts[3], wn)


# ------------------------------------------------------------ the other goal

# Two piles of bricks for posts, a school bag on one of them.
func _build_brick_goal() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s: float in [-1.0, 1.0]:
		var base := world(BRICK_U, s * 2.3)
		for k in 3:
			var yaw := _rng.randf_range(-0.4, 0.4)
			var off := Vector3(_rng.randf_range(-0.05, 0.05), 0.035 + float(k) * 0.065, _rng.randf_range(-0.05, 0.05))
			_box(st, base + off, Basis(Vector3.UP, yaw), Vector3(0.22, 0.065, 0.105), Color(0.62, 0.3, 0.2).darkened(_rng.randf() * 0.2))
	st.generate_normals()
	_mesh(st, "brick", "Brick goal")


# ------------------------------------------------------------ the fence

func _build_fence() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sn := SurfaceTool.new()
	sn.begin(Mesh.PRIMITIVE_TRIANGLES)
	var v0 := -9.5
	var v1 := 9.5
	var n := 8
	var prev_top := Vector3.ZERO
	var prev_bot := Vector3.ZERO
	var galv := Color(0.55, 0.56, 0.55)
	for k in n + 1:
		var v := lerpf(v0, v1, float(k) / float(n))
		var lean := Vector3(_rng.randf_range(-0.06, 0.1), 0.0, _rng.randf_range(-0.05, 0.05))
		var foot := world(FENCE_U + _rng.randf_range(-0.1, 0.1), v)
		var top := foot + Vector3(0, 2.1, 0) + lean
		_pipe(st, foot - Vector3(0, 0.2, 0), top, 0.03, galv.darkened(_rng.randf() * 0.25), 6)
		if k > 0:
			_pipe(st, prev_top, top, 0.022, galv, 6)
			# the chain-link panel, bulging a little where the kids lean on it
			var bulge := Vector3(-_rng.randf_range(0.0, 0.12), 0, 0)
			var rows := 4
			for j in rows:
				var b0 := float(j) / float(rows)
				var b1 := float(j + 1) / float(rows)
				var pa0 := prev_top.lerp(prev_bot, b0) + bulge * sin(b0 * PI)
				var pb0 := top.lerp(foot + Vector3(0, 0.08, 0), b0) + bulge * sin(b0 * PI)
				var pa1 := prev_top.lerp(prev_bot, b1) + bulge * sin(b1 * PI)
				var pb1 := top.lerp(foot + Vector3(0, 0.08, 0), b1) + bulge * sin(b1 * PI)
				var wlen := pa0.distance_to(pb0)
				for t: Array in [[pa0, Vector2(0, b0), pb0, Vector2(wlen, b0), pb1, Vector2(wlen, b1)], [pa0, Vector2(0, b0), pb1, Vector2(wlen, b1), pa1, Vector2(0, b1)]]:
					for q in 3:
						sn.set_normal(Vector3.LEFT)
						sn.set_uv((t[q * 2 + 1] as Vector2) * Vector2(1.0, 2.1) / 0.12)
						sn.add_vertex(t[q * 2])
		prev_top = top
		prev_bot = foot + Vector3(0, 0.08, 0)
	st.generate_normals()
	_mesh(st, "pipe", "Fence posts")
	_mesh(sn, "fence", "Fence mesh", false)
	var body := StaticBody3D.new()
	body.name = "Fence"
	add_child(body)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.1, 2.1, v1 - v0)
	cs.shape = box
	cs.position = world(FENCE_U, 0.0) + Vector3(0, 1.05, 0)
	body.add_child(cs)


# ------------------------------------------------------------ the trees

# A row of big trees behind the fence (along the canal) and a couple at the
# sides, crowns thick and uneven.
func _build_trees() -> void:
	var trunks := SurfaceTool.new()
	trunks.begin(Mesh.PRIMITIVE_TRIANGLES)
	var g: Dictionary = FoliageCards.geo_new()
	var spots: Array = []
	for k in 9:
		var v := lerpf(-11.0, 11.0, float(k) / 8.0) + _rng.randf_range(-0.8, 0.8)
		if v > RACE_GAP.x and v < RACE_GAP.y:
			continue
		spots.append(Vector2(FENCE_U + 1.1 + _rng.randf_range(0.0, 1.0), v))
	spots.append(Vector2(-16.5, -9.5))
	spots.append(Vector2(-17.0, 8.5))
	spots.append(Vector2(5.0, -11.0))
	var body := StaticBody3D.new()
	body.name = "Tree trunks"
	add_child(body)
	for s: Vector2 in spots:
		var base := world(s.x, s.y)
		var h := _rng.randf_range(4.5, 7.5)
		var r := _rng.randf_range(0.18, 0.32)
		var lean := Vector3(_rng.randf_range(-0.5, 0.5), 0.0, _rng.randf_range(-0.5, 0.5))
		var top := base + Vector3(0, h, 0) + lean
		_pipe(trunks, base - Vector3(0, 0.3, 0), top, r, Color(0.36, 0.3, 0.24), 9)
		# two or three limbs into the crown
		for b in _rng.randi_range(2, 3):
			var a := _rng.randf() * TAU
			var limb := top + Vector3(cos(a) * 1.6, _rng.randf_range(0.8, 1.8), sin(a) * 1.6)
			_pipe(trunks, top - Vector3(0, 0.6, 0), limb, r * 0.5, Color(0.34, 0.28, 0.22), 6)
		var cr := Vector3(_rng.randf_range(2.6, 4.2), _rng.randf_range(2.0, 3.2), _rng.randf_range(2.6, 4.2))
		var cc := top + Vector3(0, cr.y * 0.7, 0)
		FoliageCards.grow(g, {"x": cc.x, "y": cc.y, "z": cc.z, "sx": cr.x, "sy": cr.y, "sz": cr.z}, _rng.randf() * 100.0, 1.0, 1.0)
		# a second lobe: the crowns are not round
		var c2 := cc + Vector3(_rng.randf_range(-1.8, 1.8), _rng.randf_range(-0.6, 1.2), _rng.randf_range(-1.8, 1.8))
		FoliageCards.grow(g, {"x": c2.x, "y": c2.y, "z": c2.z, "sx": cr.x * 0.7, "sy": cr.y * 0.7, "sz": cr.z * 0.7}, _rng.randf() * 100.0, 1.0, 1.0)
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = r
		cyl.height = 3.0
		cs.shape = cyl
		cs.position = base + Vector3(0, 1.5, 0)
		body.add_child(cs)
	# tall weeds in clumps along the fence and the field's edges
	for k in 26:
		var u: float
		var v: float
		if k < 10:
			u = FENCE_U + _rng.randf_range(-0.6, 0.9)
			v = _rng.randf_range(-9.0, 9.0)
		else:
			var side := 1.0 if k % 2 == 0 else -1.0
			u = _rng.randf_range(-17.0, 17.0)
			v = side * _rng.randf_range(9.3, 11.5)
		var p := world(u, v)
		var sz := _rng.randf_range(0.35, 0.6)
		FoliageCards.grow(g, {"x": p.x, "y": p.y + sz * 0.8, "z": p.z, "sx": sz * 1.4, "sy": sz, "sz": sz * 1.4}, _rng.randf() * 100.0, 1.0, 0.6)
	trunks.generate_normals()
	var tm := _mesh(trunks, "bark", "Tree trunks")
	tm.visibility_range_end = 400.0
	var mesh: ArrayMesh = FoliageCards.build_leaf_mesh(g)
	if mesh != null:
		var leaves := MeshInstance3D.new()
		leaves.name = "Tree crowns"
		leaves.mesh = mesh
		leaves.material_override = game.foliage_material
		leaves.visibility_range_end = 450.0
		add_child(leaves)


# ------------------------------------------------------------ the odds and ends

func _build_props() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sb := SurfaceTool.new()
	sb.begin(Mesh.PRIMITIVE_TRIANGLES)
	# sandals kicked off in pairs along the south side
	var sandal_cols := [Color(0.15, 0.3, 0.7), Color(0.85, 0.2, 0.2), Color(0.15, 0.15, 0.15), Color(0.95, 0.75, 0.2), Color(0.2, 0.55, 0.3), Color(0.9, 0.9, 0.88)]
	for k in 7:
		var u := _rng.randf_range(-12.0, 10.0)
		var v := HALF.y + _rng.randf_range(0.2, 1.4)
		var col: Color = sandal_cols[k % sandal_cols.size()]
		for f in 2:
			var p := world(u + float(f) * 0.14 + _rng.randf_range(-0.05, 0.05), v + _rng.randf_range(-0.08, 0.2))
			var yaw := _rng.randf_range(-PI, PI) if _rng.randf() < 0.4 else _rng.randf_range(-0.3, 0.3)
			var b := Basis(Vector3.UP, yaw)
			if _rng.randf() < 0.2:
				b = b * Basis(Vector3.FORWARD, PI) # one flipped over
			_box(st, p + Vector3(0, 0.012, 0), b, Vector3(0.095, 0.02, 0.23), col)
			_box(st, p + Vector3(0, 0.03, 0) + b * Vector3(0, 0, 0.03), b, Vector3(0.09, 0.012, 0.018), col.darkened(0.3))
	# water bottles, one knocked over
	for k in 3:
		var p := world(_rng.randf_range(-6.0, 8.0), HALF.y + _rng.randf_range(0.4, 1.2))
		var upright := k != 1
		var a := p + Vector3(0, 0.0, 0)
		var b := a + (Vector3(0, 0.24, 0) if upright else Vector3(0.22, 0.035, 0.08))
		if not upright:
			a += Vector3(0, 0.035, 0)
		_pipe(sb, a, b, 0.035, Color(0.7, 0.85, 0.95, 0.45), 10)
		_pipe(sb, b, b + (b - a).normalized() * 0.03, 0.015, Color(0.2, 0.45, 0.85, 1.0), 8)
	# the school bags in a heap by the brick goal
	for k in 4:
		var p := world(BRICK_U - 1.8 + _rng.randf_range(-0.4, 0.4), 4.0 + _rng.randf_range(-0.5, 0.5))
		_box(st, p + Vector3(0, 0.08 + float(k) * 0.03, 0), Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.RIGHT, 1.3), Vector3(0.3, 0.14, 0.38), [Color(0.2, 0.3, 0.55), Color(0.55, 0.15, 0.15), Color(0.3, 0.3, 0.3), Color(0.2, 0.45, 0.35)][k])
	st.generate_normals()
	_mesh(st, "plastic", "Sandals and bags", true)
	sb.generate_normals()
	_mesh(sb, "bottle", "Water bottles", false)
	# two bicycles leaning on their stands by the trees
	var Bicycle = load("res://game/life/vehicles/Bicycle.gd")
	for k in 2:
		var b = Bicycle.new()
		b.setup(null)
		b.name = "Field bike %d" % k
		add_child(b)
		b._mat("paint").albedo_color = [Color(0.12, 0.25, 0.45), Color(0.45, 0.12, 0.1)][k]
		b.set_process(false)
		b.set_physics_process(false)
		if b.body != null:
			b.body.collision_layer = 0
			b.body.collision_mask = 0
		var p := world(FENCE_U + 0.9 + float(k) * 0.7, -7.5 + float(k) * 1.1)
		b.global_transform = Transform3D(Basis(Vector3.UP, 1.3 + float(k) * 0.4) * Basis(Vector3.FORWARD, 0.16), p)


# ------------------------------------------------------------ the ball

func _build_ball() -> void:
	_ball = MeshInstance3D.new()
	_ball.name = "Football"
	var sm := SphereMesh.new()
	sm.radius = BALL_R
	sm.height = BALL_R * 2.0
	sm.radial_segments = 16
	sm.rings = 8
	_ball.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_texture = _ball_texture()
	m.roughness = 0.6
	_ball.material_override = m
	add_child(_ball)
	ball_pos = world(0.0, 0.0) + Vector3(0, BALL_R, 0)
	_ball.global_position = ball_pos


# The classic black-and-white ball, scuffed: black patches round the twelve
# icosahedron directions, painted in the sphere's equirectangular UVs.
func _ball_texture() -> ImageTexture:
	var w := 128
	var h := 64
	var img := Image.create(w, h, true, Image.FORMAT_RGB8)
	var t := (1.0 + sqrt(5.0)) * 0.5
	var dirs: Array = []
	for v: Vector3 in [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0), Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t), Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]:
		dirs.append(v.normalized())
	for y in h:
		for x in w:
			var lon := float(x) / float(w) * TAU
			var lat := (0.5 - float(y) / float(h)) * PI
			var d := Vector3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon))
			var best := 0.0
			for q: Vector3 in dirs:
				best = maxf(best, d.dot(q))
			var black := best > 0.95
			var dirt := _h(float(x) * 0.37, float(y) * 0.71) * 0.12
			var c := Color(0.1, 0.1, 0.1) if black else Color(0.88 - dirt, 0.86 - dirt, 0.8 - dirt * 1.3)
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func kick_ball(dir: Vector3, speed: float, lift := 0.0) -> void:
	dir.y = 0.0
	if dir.length() < 0.01:
		return
	ball_vel = dir.normalized() * speed + Vector3(0, lift, 0)


func _step_ball(delta: float) -> void:
	var l := local(ball_pos)
	var ground := height_at(l.x, l.y) + BALL_R
	ball_vel.y -= 9.8 * delta
	var next := ball_pos + ball_vel * delta
	if next.y <= ground:
		next.y = ground
		if ball_vel.y < -1.2:
			ball_vel.y = -ball_vel.y * 0.45 # a bounce
			ball_vel.x *= 0.85
			ball_vel.z *= 0.85
		else:
			ball_vel.y = 0.0
		# rolling on rough earth
		var k := exp(-1.1 * delta)
		ball_vel.x *= k
		ball_vel.z *= k
	# the posts, the crossbar and the net
	var nl := local(next)
	var gu := GOAL_U
	var goal_y := next.y - (height_at(nl.x, nl.y))
	for s: float in [-1.0, 1.0]:
		var post := Vector2(gu, s * GOAL_HALF_W)
		var d := nl - post
		if d.length() < BALL_R + 0.05 and goal_y < GOAL_H:
			var n := d.normalized()
			var vv := Vector2(ball_vel.x, ball_vel.z)
			vv = vv - 2.0 * vv.dot(n) * n
			ball_vel.x = vv.x * 0.6
			ball_vel.z = vv.y * 0.6
			nl = post + n * (BALL_R + 0.05)
			next.x = CENTRE.x + nl.x
			next.z = CENTRE.y + nl.y
			_thud(ball_pos, -8.0)
	if nl.x > gu - BALL_R and nl.x < gu + GOAL_DEPTH and absf(nl.y) < GOAL_HALF_W and absf(goal_y - GOAL_H) < BALL_R + 0.05 and ball_vel.y > 0.0:
		ball_vel.y = -ball_vel.y * 0.5 # off the bar
	if nl.x > gu and nl.x < gu + GOAL_DEPTH + 0.3 and absf(nl.y) < GOAL_HALF_W + 0.1 and goal_y < GOAL_H:
		# in the net: it takes the pace off
		var back := gu + GOAL_DEPTH - 0.15 - (goal_y / GOAL_H) * 0.2
		if nl.x > back:
			next.x = CENTRE.x + back
			ball_vel.x = -absf(ball_vel.x) * 0.15
		ball_vel.z *= 0.9
		if absf(nl.y) > GOAL_HALF_W - BALL_R:
			ball_vel.z = -ball_vel.z * 0.2
	# the fence
	if nl.x > FENCE_U - BALL_R and absf(nl.y) < 9.5:
		next.x = CENTRE.x + FENCE_U - BALL_R
		ball_vel.x = -absf(ball_vel.x) * 0.3
	# a ball whipped into the yard hits whatever is loose there (LooseProps):
	# it knocks the thing flying and loses most of its pace
	var lp = game.get("loose_props") if game != null else null
	if lp != null and ball_vel.length() > 2.5:
		var hit: Dictionary = lp.sweep(ball_pos, next, BALL_R + 0.1)
		if not hit.is_empty():
			var hb: RigidBody3D = hit.body
			lp.strike(hb, hit.dir, ball_vel.length() * 1.6)
			ball_vel = ball_vel * 0.35
			next = ball_pos + ball_vel * delta
	# the rolling look
	var moved := Vector3(next.x - ball_pos.x, 0.0, next.z - ball_pos.z)
	if moved.length() > 0.0001:
		var ax := Vector3.UP.cross(moved.normalized())
		_ball.global_transform.basis = Basis(ax, moved.length() / BALL_R) * _ball.global_transform.basis
	ball_pos = next
	_ball.global_position = ball_pos


# ------------------------------------------------------------ the kids

const KIDS := [
	# team 0 attacks the pipe goal (+x), team 1 the bricks (-x)
	{"glb": "00012_Person_023", "seed": 311, "team": 0, "role": "field", "home": Vector2(4, -3), "shirt": "#c81e1e", "pants": "#15151a", "shoe": "#e8e8e8", "sleeve": 0.4},
	{"glb": "00015_Person_026", "seed": 312, "team": 0, "role": "field", "home": Vector2(-2, 4), "shirt": "#1b2a55", "pants": "#1b2a55", "shoe": "skin", "sleeve": 0.4},
	{"glb": "00019_Person_030", "seed": 313, "team": 0, "role": "field", "home": Vector2(8, 2), "shirt": "skin", "pants": "#1d2d6b", "shoe": "#222222", "sleeve": 0.0},
	{"glb": "00016_Person_027", "seed": 314, "team": 0, "role": "field", "home": Vector2(-6, -4), "shirt": "#f0f0ea", "pants": "#111111", "shoe": "#b31b1b", "sleeve": 0.4},
	{"glb": "00017_Person_028", "seed": 315, "team": 0, "role": "field", "home": Vector2(11, -5), "shirt": "#e8c320", "pants": "#2a4b8d", "shoe": "skin", "sleeve": 0.3},
	{"glb": "00013_Person_024", "seed": 321, "team": 1, "role": "keeper", "home": Vector2(GOAL_U - 0.7, 0), "shirt": "#2f9e6a", "pants": "#222222", "shoe": "#2a2a2a", "sleeve": 0.9},
	{"glb": "00018_Person_029", "seed": 322, "team": 1, "role": "field", "home": Vector2(10, 3), "shirt": "skin", "pants": "#f2f2f2", "shoe": "skin", "sleeve": 0.0, "big": true},
	{"glb": "00014_Person_025", "seed": 323, "team": 1, "role": "field", "home": Vector2(2, 5), "shirt": "#5ec8d8", "pants": "#1c1c1c", "shoe": "#dddddd", "sleeve": 0.4},
	{"glb": "00020_Person_031", "seed": 324, "team": 1, "role": "field", "home": Vector2(-4, -1), "shirt": "#7b1d2a", "pants": "#131313", "shoe": "skin", "sleeve": 0.4},
	{"glb": "00011_Person_022", "seed": 325, "team": 1, "role": "field", "home": Vector2(-10, 3), "shirt": "#e0e7ef", "pants": "#2a3d7a", "shoe": "#1e1e1e", "sleeve": 0.4, "big": true},
	{"glb": "00012_Person_023", "seed": 331, "team": 2, "role": "watch", "home": Vector2(-3, HALF.y + 1.6), "shirt": "#3a6fb8", "pants": "#252525", "shoe": "skin", "sleeve": 0.4},
	{"glb": "00016_Person_027", "seed": 332, "team": 2, "role": "watch", "home": Vector2(-15.2, -5.5), "shirt": "#f5f5f0", "pants": "#1b2a55", "shoe": "#1b1b1b", "sleeve": 0.4, "scarf": true},
]
const SKIN := "#c89a78"


func _spawn_kids() -> void:
	if game.realism == null or game.realism.characters == null:
		return
	for i in KIDS.size():
		var spec: Dictionary = KIDS[i]
		var path := "res://assets/models/%s.glb" % str(spec.glb)
		if not ResourceLoader.exists(path):
			continue
		var wrapper := (load(path) as PackedScene).instantiate() as Node3D
		wrapper.name = "Field kid %d" % i
		add_child(wrapper)
		var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
		if legs.is_empty():
			wrapper.queue_free()
			continue
		var body := legs[0].get_parent() as Node3D
		var outfit := {
			"scarf": bool(spec.get("scarf", false)),
			"shirt": Color(SKIN) if str(spec.shirt) == "skin" else Color(str(spec.shirt)),
			"sleeve": float(spec.sleeve),
			"pants": Color(str(spec.pants)),
			"pants_len": 0.45 + _rng.randf() * 0.12,
			"shoe": Color(SKIN) if str(spec.shoe) == "skin" else Color(str(spec.shoe)),
		}
		var info: Dictionary = game.realism.characters.build(body, true, int(spec.seed), outfit)
		body.set_meta("retargeted", true)
		if info.is_empty():
			wrapper.queue_free()
			continue
		if bool(spec.get("big", false)):
			wrapper.scale = Vector3.ONE * 1.12 # an older boy playing with them
		var kick = null
		var skels: Array = (info.model as Node).find_children("", "Skeleton3D", true, false)
		if not skels.is_empty():
			kick = Kick.new()
			kick.name = "KickPose"
			(skels[0] as Skeleton3D).add_child(kick)
		var home: Vector2 = spec.home
		var k := {"node": wrapper, "anim": info.anim, "kick": kick, "team": int(spec.team), "role": str(spec.role), "big": bool(spec.get("big", false)),
			"home": home, "pos": home + Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)), "yaw": 0.0, "speed": 0.0,
			"target": home, "clip": "", "t": _rng.randf() * 3.0, "cool": 0.0, "cheer": 0.0}
		kids.append(k)
		_place_kid(k, 0.0)


func _place_kid(k: Dictionary, delta: float) -> void:
	var p: Vector2 = k.pos
	var node: Node3D = k.node
	node.global_position = world(p.x, p.y) - Vector3(0, 0.02, 0)
	node.rotation.y = k.yaw
	var sp: float = k.speed
	var want := "Idle_Loop"
	var rate := 1.0
	if float(k.cheer) > 0.0:
		want = "Yes" if k.role == "keeper" else "Dance_Loop"
	elif sp > 3.4:
		want = "Sprint_Loop"
		rate = sp / 4.6
	elif sp > 0.35:
		want = "Jog_Fwd_Loop"
		rate = maxf(sp / 2.7, 0.55)
	elif k.role == "watch":
		want = "Idle_FoldArms_Loop" if int(k.home.x) % 2 == 0 else "Idle_Loop"
	var anim: AnimationPlayer = k.anim
	if anim != null:
		var clip := want if anim.has_animation(want) else (want.trim_suffix("_Loop") if anim.has_animation(want.trim_suffix("_Loop")) else "Idle")
		if clip != str(k.clip):
			anim.play(clip, 0.25)
			k.clip = clip
		anim.speed_scale = rate


# ------------------------------------------------------------ the game

func _physics_process(delta: float) -> void:
	if not ok or game.player == null:
		return
	var pp: Vector3 = game.player.global_position
	var near := Vector2(pp.x, pp.z).distance_to(CENTRE) < ACTIVE_R
	if not _hinted and Vector2(pp.x, pp.z).distance_to(CENTRE) < 40.0:
		_hinted = true
		game._toast("Sân bóng làng: mấy bạn đang đá bóng. Chạy vào quả bóng để sút!")
	for k: Dictionary in kids:
		var anim: AnimationPlayer = k.anim
		if anim != null:
			anim.active = near
	if not near:
		return
	_player_kick(pp, delta)
	_step_ball(delta)
	_referee(delta)
	_think_t -= delta
	if _think_t <= 0.0:
		_think_t = 0.25
		_think()
	for i in kids.size():
		_move_kid(i, delta)


# The player running into the ball knocks it on ahead.
func _player_kick(pp: Vector3, delta: float) -> void:
	_player_touch = maxf(0.0, _player_touch - delta)
	var d := Vector2(ball_pos.x - pp.x, ball_pos.z - pp.z)
	if d.length() > 0.55 or absf(ball_pos.y - pp.y) > 1.2 or _player_touch > 0.0:
		return
	var v: Vector3 = game.player.velocity
	var hv := Vector2(v.x, v.z)
	var dir := hv.normalized() if hv.length() > 0.5 else d.normalized()
	var speed := clampf(hv.length() * 1.9, 2.5, 11.0)
	kick_ball(Vector3(dir.x, 0, dir.y), speed, 0.6 if speed > 7.0 else 0.0)
	_player_touch = 0.35
	_thud(ball_pos, -2.0)


# Goals, the ball out of play.
func _referee(delta: float) -> void:
	var l := local(ball_pos)
	var y := ball_pos.y - height_at(l.x, l.y)
	match _state:
		"play":
			if l.x > GOAL_U + 0.1 and absf(l.y) < GOAL_HALF_W and y < GOAL_H:
				_goal(0)
			elif l.x < BRICK_U - 0.1 and absf(l.y) < 2.3 and y < 1.6:
				_goal(1)
			elif absf(l.x) > HALF.x + 2.5 or absf(l.y) > HALF.y + 2.0:
				_state = "out"
				_state_t = 0.0
		"goal":
			_state_t += delta
			if _state_t > 4.0:
				# the keeper (or whoever is nearest) puts it back in play
				_restart_from(l)
		"out":
			_state_t += delta
			var ci := _nearest_kid(l, -1)
			if ci >= 0:
				var kp: Vector2 = kids[ci].pos
				if kp.distance_to(l) < 0.7:
					var aim := Vector2(-l.x * 0.4, -l.y) - l
					kick_ball(Vector3(aim.x, 0, aim.y), clampf(aim.length() * 0.9, 4.0, 9.0), 1.5)
					_kick_anim(ci)
					_state = "play"
			if _state_t > 20.0: # it rolled off somewhere nobody can reach: a fresh ball
				ball_pos = world(0.0, 0.0) + Vector3(0, BALL_R, 0)
				ball_vel = Vector3.ZERO
				_state = "play"


func _goal(team: int) -> void:
	_state = "goal"
	_state_t = 0.0
	goals += 1
	for k: Dictionary in kids:
		if int(k.team) == team:
			k.cheer = 2.8



func _restart_from(l: Vector2) -> void:
	var ki := -1
	for i in kids.size():
		if kids[i].role == "keeper" and l.x > 0.0:
			ki = i
	if ki < 0:
		ki = _nearest_kid(l, -1)
	ball_vel = Vector3.ZERO
	var start := Vector2(GOAL_U - 1.5, 0.0) if l.x > 0.0 else Vector2(BRICK_U + 1.5, 0.0)
	ball_pos = world(start.x, start.y) + Vector3(0, BALL_R, 0)
	if ki >= 0:
		kids[ki].pos = start + Vector2(0.5 if l.x > 0.0 else -0.5, 0.0)
		kick_ball(Vector3(-signf(l.x), 0, _rng.randf_range(-0.4, 0.4)), _rng.randf_range(9.0, 13.0), 3.0)
		_kick_anim(ki)
	_state = "play"


func _nearest_kid(p: Vector2, team: int) -> int:
	var best := -1
	var bd := INF
	for i in kids.size():
		var k: Dictionary = kids[i]
		if k.role == "watch" or (team >= 0 and int(k.team) != team):
			continue
		if k.role == "keeper" and absf(p.x - GOAL_U) > 5.0:
			continue
		var d := (k.pos as Vector2).distance_to(p)
		if d < bd:
			bd = d
			best = i
	return best


# Every quarter second: who goes for the ball, where the rest stand.
func _think() -> void:
	var bl := local(ball_pos)
	var bv := Vector2(ball_vel.x, ball_vel.z)
	var lead := bl + bv * 0.35 # run to where it is going
	_carrier = _nearest_kid(bl, -1) if _state == "play" else -1
	var chasers := {}
	for t in 2:
		var c := _nearest_kid(bl, t)
		if c >= 0:
			chasers[c] = true
	for i in kids.size():
		var k: Dictionary = kids[i]
		if float(k.cheer) > 0.0:
			k.target = k.pos
			continue
		match str(k.role):
			"watch":
				k.target = k.home
			"keeper":
				var z := clampf(bl.y * 0.45, -GOAL_HALF_W + 0.4, GOAL_HALF_W - 0.4)
				var out := 0.6 + (1.5 if bl.x > GOAL_U - 6.0 else 0.0)
				k.target = Vector2(GOAL_U - out, z)
				if bl.x > GOAL_U - 4.0 and absf(bl.y) < 4.0 and bv.length() < 3.0 and _state == "play":
					k.target = lead # comes out and smothers it
			_:
				if i == _carrier or chasers.has(i):
					k.target = lead
				else:
					# loosely in their half, drifting with the ball
					var home: Vector2 = k.home
					var toward := 0.45 if int(k.team) == 0 else 0.45
					var t := home.lerp(bl, toward) + Vector2(_rng.randf_range(-1.5, 1.5), _rng.randf_range(-1.5, 1.5))
					t.x = clampf(t.x, -HALF.x + 0.5, HALF.x - 0.5)
					t.y = clampf(t.y, -HALF.y + 0.5, HALF.y - 0.5)
					if (t - (k.target as Vector2)).length() > 2.5 or _rng.randf() < 0.15:
						k.target = t


func _move_kid(i: int, delta: float) -> void:
	var k: Dictionary = kids[i]
	k.cheer = maxf(0.0, float(k.cheer) - delta)
	k.cool = maxf(0.0, float(k.cool) - delta)
	var p: Vector2 = k.pos
	var to: Vector2 = (k.target as Vector2) - p
	var dist := to.length()
	var bl := local(ball_pos)
	var chasing := i == _carrier
	var want := 0.0
	if dist > 0.25:
		if chasing:
			want = 4.4 if dist > 3.0 else 3.2
		elif k.role == "keeper":
			want = minf(dist * 2.0, 3.5)
		elif dist > 5.0:
			want = 3.6
		elif dist > 1.0:
			want = 2.2
		else:
			want = dist * 1.5
	if bool(k.big):
		want *= 1.1
	k.speed = move_toward(float(k.speed), want, delta * 6.0)
	if dist > 0.05:
		var dir := to / maxf(dist, 0.001)
		# keep out of each other's way
		for j in kids.size():
			if j == i:
				continue
			var o: Vector2 = kids[j].pos
			var d := p - o
			if d.length() < 0.8 and d.length() > 0.001:
				dir += d.normalized() * (0.8 - d.length()) * 1.5
		dir = dir.normalized()
		p += dir * float(k.speed) * delta
		var want_yaw := atan2(dir.x, dir.y)
		k.yaw = lerp_angle(float(k.yaw), want_yaw, minf(1.0, delta * 8.0))
	elif float(k.speed) < 0.3:
		# stood: face the ball
		var fb := bl - p
		if fb.length() > 0.5:
			k.yaw = lerp_angle(float(k.yaw), atan2(fb.x, fb.y), minf(1.0, delta * 3.0))
	k.pos = p
	# on the ball: dribble, pass or shoot
	if chasing and _state == "play" and p.distance_to(bl) < 0.55 and float(k.cool) <= 0.0 and ball_pos.y - height_at(bl.x, bl.y) < 0.5:
		_play_ball(i)
	_place_kid(k, delta)


func _play_ball(i: int) -> void:
	var k: Dictionary = kids[i]
	var p: Vector2 = k.pos
	var team: int = k.team
	var goal := Vector2(GOAL_U + 0.5, 0.0) if team == 0 else Vector2(BRICK_U - 0.5, 0.0)
	if k.role == "keeper":
		# the keeper boots it up the field
		var up := Vector2(-1.0, _rng.randf_range(-0.5, 0.5))
		kick_ball(Vector3(up.x, 0, up.y), _rng.randf_range(10.0, 14.0), 3.2)
		k.cool = 1.0
		_kick_anim(i)
		return
	var to_goal := goal - p
	if to_goal.length() < 11.0 and _rng.randf() < 0.55:
		# a shot: at the goal, not always on target
		var aim := goal + Vector2(0.0, _rng.randf_range(-GOAL_HALF_W - 1.2, GOAL_HALF_W + 1.2))
		var d := (aim - p).normalized()
		kick_ball(Vector3(d.x, 0, d.y), _rng.randf_range(9.0, 15.0), _rng.randf_range(0.5, 4.0))
		k.cool = 1.2
		_kick_anim(i)
		return
	# a pass to a teammate further up, now and then
	if _rng.randf() < 0.25:
		var best := -1
		var bs := -INF
		for j in kids.size():
			var o: Dictionary = kids[j]
			if j == i or int(o.team) != team or o.role != "field":
				continue
			var gain := ((o.pos as Vector2) - p).dot(to_goal.normalized())
			if gain > bs and (o.pos as Vector2).distance_to(p) < 14.0:
				bs = gain
				best = j
		if best >= 0:
			var d2: Vector2 = (kids[best].pos as Vector2) - p
			kick_ball(Vector3(d2.x, 0, d2.y), clampf(d2.length() * 1.1, 4.0, 10.0), 0.2)
			k.cool = 0.9
			_kick_anim(i)
			return
	# a dribble: a touch on ahead, wobbling round the others
	var d3 := to_goal.normalized().rotated(_rng.randf_range(-0.7, 0.7))
	kick_ball(Vector3(d3.x, 0, d3.y), _rng.randf_range(3.2, 5.0), 0.0)
	k.cool = 0.35
	if _rng.randf() < 0.5:
		_kick_anim(i)


func _kick_anim(i: int) -> void:
	var kp = kids[i].kick
	if kp != null:
		kp.kick()
	_thud((kids[i].node as Node3D).global_position + Vector3(0, 0.2, 0), -2.0)


# ------------------------------------------------------------ sound

var _thud_stream: AudioStreamWAV
var _thud_players: Array = []
var _thud_next := 0

# The dull "bộp" of a foot on a rubber ball: a low damped thump and a short
# scuff, synthesised once.
func _thud(at: Vector3, vol_db: float) -> void:
	if _thud_stream == null:
		var rate := 22050
		var n := int(rate * 0.16)
		var data := PackedByteArray()
		data.resize(n * 2)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for i in n:
			var t := float(i) / float(rate)
			var s := sin(TAU * (95.0 + 60.0 * exp(-t * 60.0)) * t) * exp(-t * 32.0) * 0.8
			s += rng.randf_range(-1.0, 1.0) * exp(-t * 110.0) * 0.35
			data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 30000.0))
		_thud_stream = AudioStreamWAV.new()
		_thud_stream.format = AudioStreamWAV.FORMAT_16_BITS
		_thud_stream.mix_rate = rate
		_thud_stream.data = data
		for k in 3:
			var p := AudioStreamPlayer3D.new()
			p.stream = _thud_stream
			p.max_distance = 60.0
			p.unit_size = 6.0
			p.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
			add_child(p)
			_thud_players.append(p)
	var pl: AudioStreamPlayer3D = _thud_players[_thud_next]
	_thud_next = (_thud_next + 1) % _thud_players.size()
	pl.global_position = at
	pl.volume_db = vol_db
	pl.pitch_scale = randf_range(0.9, 1.1)
	pl.play()
