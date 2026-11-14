extends Node3D
# game/story/props/CayGao.gd (plan 6, S6): the old kapok (cây gạo) at the village entrance,
# beyond the footbridge, where the legend "Bóng áo trắng dưới gốc gạo" happens.
#
#   - a tall grey trunk with buttress ridges and thorns, tiers of horizontal branches;
#   - in spring and early summer (game.season.id in BLOOM_SEASONS), once the legend is done
#     and during its finale it is bare and covered with red blossoms, else green leaves;
#   - a hollow in the trunk and two more spots on the ground where the three pieces of the
#     torn letter (item manh_thu) lie while the investigation quest is on (E picks them up);
#   - a bench at the foot of the trunk where Bà Lụa sits at night (WhiteLady.gd builds her);
#   - blossom petals that fall (start_rain) when the legend ends.
# The tree and the memorial (NhaBia.gd) share a few statics: say() plays one of the story's
# dialogues through the StoryRunner's dialogue box, quest_state() reads the quest book.
# Nothing here writes state: pieces go to the bag through game.give_item, the quest sees the
# bag (QuestTracker). Words are data (assets/data/stories/cay_gao.json).

const Places = preload("res://game/Places.gd")
const StoryRules = preload("res://game/core/StoryRules.gd")
const FoliageCards = preload("res://game/FoliageCards.gd")

const STORY_ID := "cay_gao"
const BLOOM_SEASONS := ["tet", "mua_he"]
const ITEM := "manh_thu"
const PIECE_QUEST := "story_cay_gao_2"
const FINALE_QUEST := "story_cay_gao_4"
const BUILD_DELAY := 4 # physics frames: the village and the streamer must exist
const REACH := 2.4 # m: E picks a piece up from here
const TRUNK_H := 15.5
const CLEAR_R := 7.5 # m round the trunk where the paddy is cleared
const BARK := Color(0.2, 0.185, 0.165)
const BLOOM_A := Color(0.62, 0.07, 0.04)
const BLOOM_B := Color(0.9, 0.22, 0.07)

var game
var tree_pos := Vector3.INF
var bloom := false
var hold := false # tools pin the look of the crown (blossoms or leaves) whatever the season says
var pieces: Array = [] # {node, pos, taken, hollow}
var petals: CPUParticles3D = null
var bench_pos := Vector3.INF
var bench_yaw := 0.0

var _wait := BUILD_DELAY
var _built := false
var _crown: Node3D = null
var _poll := 0.0
var _rain_left := 0.0
var _rained := false
var _hollow_node: Node3D = null


func setup(g) -> Node3D:
	game = g
	name = "CayGao"
	return self


# ------------------------------------------------------------ pure rules

# Red blossoms: spring (Tết) and early summer, for good once the legend is done, and for the finale.
static func blooming(season_id: String, story_done: bool, finale: bool) -> bool:
	return story_done or finale or (season_id in BLOOM_SEASONS)


# The trunk's radius at height y: a flare at the foot and a slow taper.
static func trunk_radius(y: float) -> float:
	return 0.82 + 0.8 * exp(-maxf(y, 0.0) / 1.3) - 0.3 * clampf(y / TRUNK_H, 0.0, 1.0)


# 0..1: how far a buttress ridge stands out at this angle (5 ridges).
static func ridge(theta: float) -> float:
	return pow(maxf(0.0, cos(5.0 * theta)), 4.0)


static func radius_at(y: float, theta: float) -> float:
	return trunk_radius(y) * (1.0 + 0.5 * ridge(theta) * exp(-maxf(y, 0.0) / 1.7))


# ------------------------------------------------------------ the story, for the props

# The story def as the running game knows it ({} when it is not loaded).
static func story_def(game) -> Dictionary:
	var include_test := false
	var svc = game.get("service") if game != null else null
	if svc != null:
		include_test = bool(svc.get_meta("include_test", false))
	return StoryRules.stories(include_test).get(STORY_ID, {})


# {quests, story} as the state has them.
static func states(game) -> Dictionary:
	var svc = game.get("service") if game != null else null
	if svc == null:
		return {"quests": {}, "story": {}}
	var q = svc.state.get_at("quests", {})
	var s = svc.state.get_at("story", {})
	return {"quests": q if q is Dictionary else {}, "story": s if s is Dictionary else {}}


static func quest_of(st: Dictionary, id: String) -> Dictionary:
	var q = st.get("quests", {}).get(id, {})
	return q if q is Dictionary else {}


static func story_done(st: Dictionary) -> bool:
	var s = st.get("story", {}).get(STORY_ID, {})
	return s is Dictionary and bool(s.get("done", false))


# Plays one of the story's dialogues (by id) through the runner's dialogue box, unless a story
# piece is on the screen. A coroutine; the caller may leave it running.
static func say(game, dialogue_id: String) -> void:
	var runner = game.get("story_runner") if game != null else null
	var def := story_def(game)
	var lines = def.get("dialogues", {}).get(dialogue_id, [])
	if runner == null or not (lines is Array) or (lines as Array).is_empty():
		return
	await runner.say(lines, def.get("cast", {}))


# Is a dialogue box or a story piece up (an E press should not start another talk)?
static func talking(game) -> bool:
	var runner = game.get("story_runner") if game != null else null
	return runner != null and runner.ui_busy()


static func ground_at(game, x: float, z: float) -> float:
	return game._ground_height(x, z) if game != null and game.has_method("_ground_height") else 0.0


# Takes the scene's grass tufts and paddy plants (multimesh instances) off a disc.
static func clear_plants(game, x: float, z: float, radius: float) -> int:
	if game == null or game.get("scene_root") == null:
		return 0
	var removed := 0
	for mmi in game.scene_root.find_children("", "MultiMeshInstance3D", true, false):
		var mm: MultiMesh = (mmi as MultiMeshInstance3D).multimesh
		if mm == null or mm.mesh == null or mm.mesh.get_aabb().size.y > 2.5:
			continue
		var gx: Transform3D = (mmi as MultiMeshInstance3D).global_transform
		var ab: AABB = gx * (mmi as MultiMeshInstance3D).get_aabb()
		if ab.end.x < x - radius or ab.position.x > x + radius or ab.end.z < z - radius or ab.position.z > z + radius:
			continue
		var xfs: Array = (mmi as Node).get_meta("instance_xf", [])
		var from_meta := xfs.size() == mm.instance_count
		for i in mm.instance_count:
			var lx: Transform3D = xfs[i] if from_meta else mm.get_instance_transform(i)
			if lx.basis.get_scale().x < 0.001:
				continue
			var o := (gx * lx).origin
			if Vector2(o.x - x, o.z - z).length() <= radius:
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.0001), lx.origin))
				removed += 1
	return removed


# ------------------------------------------------------------ building

func _physics_process(_delta: float) -> void:
	if _built or game == null or game.get("scene_root") == null:
		return
	_wait -= 1
	if _wait <= 0:
		_built = true
		build_world()


func _mat(c: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func build_world() -> void:
	var p := Places.point("cay_gao")
	p.y = ground_at(game, p.x, p.z)
	tree_pos = p
	reparent(game.scene_root) # the game holds it until the village exists
	global_position = p
	var removed := clear_plants(game, p.x, p.z, CLEAR_R)
	print("CAY GAO at (%.1f, %.1f, %.1f), %d plants cleared" % [p.x, p.y, p.z, removed])
	_build_earth()
	_build_trunk()
	_build_body()
	_build_bench()
	_build_hollow()
	_build_pieces()
	_build_petals()
	_apply_state(true)
	if game.has_method("register_interactable"):
		game.register_interactable(self)
	var svc = game.get("service")
	if svc != null and svc.has_signal("events_emitted"):
		svc.events_emitted.connect(func(_e: Array) -> void: _refresh())


# A flat patch of trodden earth round the foot (the paddy is cleared here).
func _build_earth() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6101
	var n := 40
	var rim: Array = []
	for i in n:
		var a := TAU * float(i) / float(n)
		rim.append(Vector2(cos(a), sin(a)) * (CLEAR_R * 0.62 + rng.randf_range(-0.5, 0.6)))
	for i in n:
		var a: Vector2 = rim[i]
		var b: Vector2 = rim[(i + 1) % n]
		for v in [Vector2.ZERO, a, b]:
			var gy := ground_at(game, global_position.x + v.x, global_position.z + v.y) - global_position.y + 0.035
			st.set_color(Color(0.11, 0.085, 0.055) if v == Vector2.ZERO else Color(0.09, 0.11, 0.045))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(v.x, gy, v.y))
	var mi := MeshInstance3D.new()
	mi.name = "Earth"
	mi.mesh = st.commit()
	var m := _mat(Color.WHITE, 1.0)
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_trunk() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6102
	var rings := 34
	var segs := 40
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grid: Array = []
	for i in rings + 1:
		var y := TRUNK_H * pow(float(i) / float(rings), 1.25) - 0.25
		var row: Array = []
		for j in segs:
			var th := TAU * float(j) / float(segs)
			var r := radius_at(y, th) * (1.0 + 0.035 * sin(th * 23.0 + y * 0.6) + 0.03 * sin(th * 9.0 + y * 1.3) + rng.randf_range(-0.012, 0.012))
			var v := Vector3(cos(th) * r, y, sin(th) * r)
			var shade := 0.85 + 0.35 * sin(th * 23.0 + y * 0.6) * 0.5 + 0.2 * sin(th * 5.0 - y * 0.2) + rng.randf_range(-0.1, 0.1)
			row.append([v, BARK * shade])
		grid.append(row)
	for i in rings:
		for j in segs:
			var j2 := (j + 1) % segs
			var a: Array = grid[i][j]
			var b: Array = grid[i][j2]
			var c: Array = grid[i + 1][j]
			var d: Array = grid[i + 1][j2]
			for tri in [[a, c, b], [b, c, d]]:
				for vtx in tri:
					st.set_color(vtx[1])
					st.add_vertex(vtx[0])
	st.generate_normals()
	var trunk := MeshInstance3D.new()
	trunk.name = "Trunk"
	trunk.mesh = st.commit()
	var m := _mat(Color.WHITE, 0.96)
	m.vertex_color_use_as_albedo = true
	trunk.material_override = m
	add_child(trunk)
	# thorns: small cones on the lower trunk
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.035
	cone.height = 0.1
	cone.radial_segments = 5
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = cone
	var count := 260
	mm.instance_count = count
	for i in count:
		var th := rng.randf() * TAU
		var y := rng.randf_range(2.2, 10.0)
		var r := radius_at(y, th) - 0.02
		var out := Vector3(cos(th), 0.0, sin(th))
		var basis := Basis.looking_at(out, Vector3.UP) * Basis(Vector3.RIGHT, PI * 0.5) # the cone's +y along `out`
		mm.set_instance_transform(i, Transform3D(basis, Vector3(out.x * r, y, out.z * r) + out * 0.06))
	var thorns := MultiMeshInstance3D.new()
	thorns.name = "Thorns"
	thorns.multimesh = mm
	thorns.material_override = _mat(BARK.darkened(0.25), 0.95)
	add_child(thorns)


func _build_body() -> void:
	var body := StaticBody3D.new()
	body.name = "CayGaoBody"
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 1.25
	sh.height = 6.0
	cs.shape = sh
	cs.position = Vector3(0.0, 3.0, 0.0)
	body.add_child(cs)
	add_child(body)


# A low wooden bench on the west side, under the boughs: Bà Lụa's seat at night.
func _build_bench() -> void:
	var p3 := Places.point("ba_lua")
	var yaw := atan2(global_position.x - p3.x, global_position.z - p3.z) + PI # she looks away from the trunk
	bench_yaw = yaw
	bench_pos = Vector3(p3.x, ground_at(game, p3.x, p3.z), p3.z)
	var root := Node3D.new()
	root.name = "Bench"
	game.scene_root.add_child(root)
	root.global_position = bench_pos
	root.rotation.y = yaw
	var wood := _mat(Color(0.34, 0.24, 0.15), 0.9)
	var dark := _mat(Color(0.24, 0.17, 0.11), 0.9)
	var seat_h := 0.4
	for i in 3: # three planks across the width
		var pl := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1.5, 0.05, 0.14)
		pl.mesh = bm
		pl.material_override = wood
		pl.position = Vector3(0.0, seat_h, -0.16 + 0.16 * float(i))
		root.add_child(pl)
	for sx in [-0.62, 0.62]:
		for sz in [-0.16, 0.16]:
			var leg := MeshInstance3D.new()
			var lm := BoxMesh.new()
			lm.size = Vector3(0.08, seat_h, 0.08)
			leg.mesh = lm
			leg.material_override = dark
			leg.position = Vector3(sx, seat_h * 0.5, sz)
			root.add_child(leg)
	var body := StaticBody3D.new()
	body.name = "BenchBody"
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.5, 0.6, 0.5)
	cs.shape = bs
	cs.position = Vector3(0.0, 0.3, 0.0)
	body.add_child(cs)
	root.add_child(body)


func hollow_pos() -> Vector3:
	var p := Places.point("manh_thu_1")
	return Vector3(p.x, ground_at(game, p.x, p.z), p.z)


# The hollow: a dark opening in the bark on the side facing the bridge, a rim of torn wood.
func _build_hollow() -> void:
	var hp := hollow_pos()
	var local := hp - global_position
	var out := Vector3(local.x, 0.0, local.z).normalized()
	var r := radius_at(1.25, atan2(out.z, out.x))
	var root := Node3D.new()
	root.name = "Hollow"
	add_child(root)
	root.position = Vector3(out.x * (r - 0.03), 1.25, out.z * (r - 0.03))
	root.basis = Basis.looking_at(-out, Vector3.UP)
	var hole := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 14
	sm.rings = 8
	hole.mesh = sm
	hole.scale = Vector3(0.26, 0.42, 0.14)
	var dark := _mat(Color(0.02, 0.015, 0.012), 1.0)
	hole.material_override = dark
	root.add_child(hole)
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.16
	tm.outer_radius = 0.26
	tm.rings = 16
	tm.ring_segments = 6
	rim.mesh = tm
	rim.rotation.x = PI * 0.5
	rim.scale = Vector3(0.9, 1.0, 1.55)
	rim.position = Vector3(0.0, 0.0, 0.05)
	rim.material_override = _mat(BARK.darkened(0.15), 1.0)
	root.add_child(rim)
	_hollow_node = root


func piece_spots() -> Array:
	var out: Array = []
	for i in 3:
		var p := Places.point("manh_thu_%d" % (i + 1))
		out.append(Vector3(p.x, ground_at(game, p.x, p.z), p.z))
	return out


func _piece_mesh(hollow: bool) -> Node3D:
	var n := Node3D.new()
	var paper := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.24, 0.006, 0.17)
	paper.mesh = bm
	var m := _mat(Color(0.93, 0.9, 0.8), 0.95)
	m.emission_enabled = true
	m.emission = Color(0.9, 0.85, 0.65)
	m.emission_energy_multiplier = 0.25
	paper.material_override = m
	n.add_child(paper)
	if not hollow:
		var glow := OmniLight3D.new() # a soft glint so the paper can be found at dusk
		glow.light_color = Color(1.0, 0.92, 0.7)
		glow.light_energy = 0.35
		glow.omni_range = 1.8
		glow.shadow_enabled = false
		glow.position = Vector3(0.0, 0.25, 0.0)
		n.add_child(glow)
	return n


func _build_pieces() -> void:
	var spots := piece_spots()
	for i in spots.size():
		var hollow := i == 0
		var node := _piece_mesh(hollow)
		node.name = "ManhThu%d" % (i + 1)
		game.scene_root.add_child(node)
		var pos: Vector3 = spots[i]
		if hollow:
			node.global_position = pos + Vector3(0.0, 1.05, 0.0) # sticking out of the hollow
			node.rotation = Vector3(0.6, 0.4, 0.3)
			node.scale = Vector3.ONE * 1.4
		else:
			node.global_position = pos + Vector3(0.0, 0.03, 0.0)
			node.rotation.y = 0.7 * float(i)
		pieces.append({"node": node, "pos": pos, "taken": false, "hollow": hollow})


func _build_petals() -> void:
	petals = CPUParticles3D.new()
	petals.name = "Petals"
	petals.emitting = false
	petals.amount = 320
	petals.lifetime = 13.0
	petals.one_shot = false
	petals.explosiveness = 0.0
	petals.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	petals.emission_box_extents = Vector3(9.0, 0.5, 9.0)
	petals.direction = Vector3(0.25, -1.0, 0.1)
	petals.spread = 25.0
	petals.initial_velocity_min = 0.2
	petals.initial_velocity_max = 0.6
	petals.gravity = Vector3(0.15, -0.75, 0.05)
	petals.angular_velocity_min = -90.0
	petals.angular_velocity_max = 90.0
	petals.angle_max = 360.0
	petals.scale_amount_min = 0.7
	petals.scale_amount_max = 1.5
	var quad := QuadMesh.new()
	quad.size = Vector2(0.08, 0.055)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.85, 0.15, 0.07)
	m.emission_enabled = true
	m.emission = Color(0.95, 0.25, 0.1)
	m.emission_energy_multiplier = 0.3
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
	quad.material = m
	petals.mesh = quad
	petals.color_ramp = null
	add_child(petals)
	petals.position = Vector3(3.5, 11.0, 2.0) # over the tree and the way to the memorial (east)


# ------------------------------------------------------------ the crown

func _apply_state(force := false) -> void:
	var st := states(game)
	var sid := str(game.season.get("id", "")) if game != null and game.get("season") is Dictionary else ""
	var fq := quest_of(st, FINALE_QUEST)
	var finale: bool = str(fq.get("s", "")) == "done" or (str(fq.get("s", "")) == "active" and int(fq.get("step", 0)) >= 3)
	var want := bloom if (hold and _crown != null) else blooming(sid, story_done(st), finale)
	if force or want != bloom or _crown == null:
		bloom = want
		_build_crown()
	for p in pieces:
		var q := quest_of(st, PIECE_QUEST)
		p.node.visible = not bool(p.taken) and str(q.get("s", "")) == "active"
	if str(quest_of(st, FINALE_QUEST).get("s", "")) == "done" and not _rained:
		start_rain(45.0)


func _refresh() -> void:
	if _built:
		_apply_state(false)


func _build_crown() -> void:
	if _crown != null and is_instance_valid(_crown):
		_crown.queue_free()
	_crown = Node3D.new()
	_crown.name = "Crown"
	add_child(_crown)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6103
	var tiers := [[7.6, 5, 5.2], [10.4, 5, 5.6], [12.9, 4, 4.8], [14.9, 3, 3.6]]
	var bark_mat := _mat(BARK.darkened(0.08), 0.95)
	var clusters: Array = [] # Transform3D + colour
	var phase := rng.randf() * TAU
	for t in tiers:
		var y0: float = t[0]
		var n: int = t[1]
		var length: float = t[2]
		for k in n:
			var th := phase + TAU * float(k) / float(n) + rng.randf_range(-0.25, 0.25)
			var dir := Vector3(cos(th), 0.0, sin(th))
			var len := length * rng.randf_range(0.85, 1.15)
			var lift := rng.randf_range(0.1, 0.28)
			var branch := _limb(dir, len, lift, radius_at(y0, th) * 0.32, bark_mat)
			branch.position = Vector3(dir.x * 0.3, y0 + rng.randf_range(-0.3, 0.3), dir.z * 0.3)
			_crown.add_child(branch)
			var end := branch.position + (branch.basis * Vector3(0.0, len, 0.0))
			# twigs
			for tw in 2:
				var side := Vector3(-dir.z, 0.0, dir.x) * (1.0 if tw == 0 else -1.0)
				var d2 := (dir * 0.7 + side * 0.55).normalized()
				var l2 := len * rng.randf_range(0.32, 0.45)
				var base := branch.position + branch.basis * Vector3(0.0, len * rng.randf_range(0.45, 0.62), 0.0)
				var twig := _limb(d2, l2, lift + 0.1, 0.1, bark_mat)
				twig.position = base
				_crown.add_child(twig)
				clusters.append(base + twig.basis * Vector3(0.0, l2, 0.0))
			clusters.append(end)
			clusters.append(branch.position + branch.basis * Vector3(0.0, len * 0.66, 0.0) + Vector3(0.0, 0.5, 0.0))
	clusters.append(Vector3(0.0, TRUNK_H + 0.4, 0.0))
	clusters.append(Vector3(0.6, TRUNK_H - 0.6, 0.4))
	_add_foliage(clusters, rng)
	if bloom:
		_add_fallen_blossoms(rng)


# A tapered limb leaning from the trunk: the returned node sits at the limb's foot and its
# local +y is the way the limb grows.
func _limb(dir: Vector3, length: float, lift: float, r0: float, mat: Material) -> Node3D:
	var cm := CylinderMesh.new()
	cm.bottom_radius = maxf(r0, 0.12)
	cm.top_radius = 0.05
	cm.height = length
	cm.radial_segments = 7
	cm.rings = 2
	var holder := Node3D.new()
	var up := (dir + Vector3(0.0, lift, 0.0)).normalized()
	var x := Vector3.UP.cross(up).normalized()
	if x.length() < 0.01:
		x = Vector3.RIGHT
	var z := x.cross(up).normalized()
	holder.basis = Basis(x, up, z)
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = mat
	mi.position = Vector3(0.0, length * 0.5, 0.0)
	holder.add_child(mi)
	return holder


# Procedural 5-petaled red kapok blossom (Hoa Gạo Đỏ):
# Curved thick fleshy petals, central dark stamen cluster, calyx cup, and warm emission.
static func _build_blossom_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 1. Olive calyx cup
	var calyx_col := Color(0.24, 0.28, 0.14)
	var c_segs := 5
	for i in c_segs:
		var a0 := TAU * float(i) / float(c_segs)
		var a1 := TAU * float(i + 1) / float(c_segs)
		var v_bot := Vector3(0.0, -0.02, 0.0)
		var v0 := Vector3(cos(a0) * 0.035, 0.015, sin(a0) * 0.035)
		var v1 := Vector3(cos(a1) * 0.035, 0.015, sin(a1) * 0.035)
		var n := (v0 + v1).normalized()
		st.set_color(calyx_col)
		st.set_normal(n)
		st.add_vertex(v_bot)
		st.add_vertex(v0)
		st.add_vertex(v1)

	# 2. Five curved, cupped petals
	for k in 5:
		var mid_angle := TAU * float(k) / 5.0
		var dir := Vector3(cos(mid_angle), 0.0, sin(mid_angle))
		var side := Vector3(-dir.z, 0.0, dir.x)

		# 3 segments curving outward: base -> mid -> tip
		var p_base := dir * 0.03 + Vector3(0.0, 0.02, 0.0)
		var w_base := 0.022
		var col_base := Color(0.68, 0.08, 0.04)

		var p_mid := dir * 0.075 + Vector3(0.0, 0.065, 0.0)
		var w_mid := 0.042
		var col_mid := Color(0.88, 0.16, 0.05)

		var p_tip := dir * 0.125 + Vector3(0.0, 0.085, 0.0)
		var w_tip := 0.032
		var col_tip := Color(0.96, 0.28, 0.06)

		var b_l := p_base - side * w_base
		var b_r := p_base + side * w_base
		var m_l := p_mid - side * w_mid
		var m_r := p_mid + side * w_mid
		var t_l := p_tip - side * w_tip
		var t_r := p_tip + side * w_tip
		var t_c := p_tip + dir * 0.025 + Vector3(0.0, 0.005, 0.0)

		var n_out := (dir + Vector3(0.0, 0.4, 0.0)).normalized()

		# Lower quad
		st.set_normal(n_out)
		st.set_color(col_base)
		st.add_vertex(b_l)
		st.set_color(col_mid)
		st.add_vertex(m_l)
		st.add_vertex(m_r)

		st.set_normal(n_out)
		st.set_color(col_base)
		st.add_vertex(b_l)
		st.set_color(col_mid)
		st.add_vertex(m_r)
		st.set_color(col_base)
		st.add_vertex(b_r)

		# Upper quad
		st.set_normal(n_out)
		st.set_color(col_mid)
		st.add_vertex(m_l)
		st.set_color(col_tip)
		st.add_vertex(t_l)
		st.add_vertex(t_r)

		st.set_normal(n_out)
		st.set_color(col_mid)
		st.add_vertex(m_l)
		st.set_color(col_tip)
		st.add_vertex(t_r)
		st.set_color(col_mid)
		st.add_vertex(m_r)

		# Tip cap triangle
		st.set_normal(n_out)
		st.set_color(col_tip)
		st.add_vertex(t_l)
		st.add_vertex(t_c)
		st.add_vertex(t_r)

	# 3. Central stamen filaments (Nhị hoa)
	var stamen_col := Color(0.20, 0.05, 0.03)
	for s in 8:
		var sa := TAU * float(s) / 8.0
		var sr := 0.016
		var p0 := Vector3(cos(sa) * sr, 0.02, sin(sa) * sr)
		var p1 := Vector3(cos(sa) * (sr + 0.008), 0.06, sin(sa) * (sr + 0.008))
		var sw := Vector3(-sin(sa), 0.0, cos(sa)) * 0.004
		st.set_normal(Vector3.UP)
		st.set_color(stamen_col)
		st.add_vertex(p0 - sw)
		st.add_vertex(p1)
		st.add_vertex(p0 + sw)

	return st.commit()


func _add_foliage(spots: Array, rng: RandomNumberGenerator) -> void:
	# Photoreal leaf foliage cards (using realism_foliage shader matching village trees)
	var g := FoliageCards.geo_new()
	var leaf_detail := 0.35 if bloom else 1.25
	for s in spots:
		var box := {
			"x": s.x,
			"y": s.y,
			"z": s.z,
			"sx": 2.2,
			"sy": 1.4,
			"sz": 2.2,
		}
		FoliageCards.grow(g, box, rng.randf() * 10000.0, leaf_detail, 1.0)
	var leaf_mesh := FoliageCards.build_leaf_mesh(g)
	if leaf_mesh != null:
		var mi := MeshInstance3D.new()
		mi.name = "Leaves"
		mi.mesh = leaf_mesh
		mi.material_override = FoliageCards.shader_material()
		_crown.add_child(mi)

	# When blooming: add authentic 3D 5-petaled red Hoa Gạo blossoms clustered along the branches
	if bloom:
		var blossom_mesh := _build_blossom_mesh()
		var per := 14
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = blossom_mesh
		mm.instance_count = spots.size() * per
		var idx := 0
		for s in spots:
			for k in per:
				var off := Vector3(rng.randf_range(-1.8, 1.8), rng.randf_range(-0.5, 0.7), rng.randf_range(-1.8, 1.8))
				var sc := rng.randf_range(1.1, 1.6)
				var pitch := rng.randf_range(-0.35, 0.35)
				var yaw := rng.randf() * TAU
				var roll := rng.randf_range(-0.35, 0.35)
				var b := Basis.from_euler(Vector3(pitch, yaw, roll)).scaled(Vector3.ONE * sc)
				var col: Color = BLOOM_A.lerp(BLOOM_B, rng.randf())
				mm.set_instance_transform(idx, Transform3D(b, s + off))
				mm.set_instance_color(idx, col)
				idx += 1
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Blossoms"
		mmi.multimesh = mm
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = 0.78
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.emission_enabled = true
		mat.emission = Color(0.92, 0.20, 0.07)
		mat.emission_energy_multiplier = 0.16
		mmi.material_override = mat
		_crown.add_child(mmi)


# Authentic 3D red blossoms lying on the ground round the foot.
func _add_fallen_blossoms(rng: RandomNumberGenerator) -> void:
	var blossom_mesh := _build_blossom_mesh()
	var count := 180
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = blossom_mesh
	mm.instance_count = count
	for i in count:
		var a := rng.randf() * TAU
		var d := 1.5 + rng.randf() * rng.randf() * 5.8
		var gy := ground_at(game, global_position.x + cos(a) * d, global_position.z + sin(a) * d) - global_position.y + 0.04
		var sc := rng.randf_range(0.9, 1.35)
		var b := Basis.from_euler(Vector3(rng.randf_range(-0.2, 0.2), rng.randf() * TAU, rng.randf_range(-0.2, 0.2))).scaled(Vector3.ONE * sc)
		mm.set_instance_transform(i, Transform3D(b, Vector3(cos(a) * d, gy, sin(a) * d)))
		mm.set_instance_color(i, BLOOM_A.lerp(BLOOM_B, rng.randf()))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "FallenBlossoms"
	mmi.multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.85
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.emission_enabled = true
	mat.emission = Color(0.85, 0.16, 0.05)
	mat.emission_energy_multiplier = 0.10
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_crown.add_child(mmi)


# Petals fall for `seconds` (the finale); already in the air when they start.
func start_rain(seconds: float) -> void:
	if petals == null:
		return
	_rained = true
	_rain_left = seconds
	petals.preprocess = 9.0
	petals.emitting = true


func raining() -> bool:
	return petals != null and petals.emitting


func _process(delta: float) -> void:
	if not _built:
		return
	if _rain_left > 0.0:
		_rain_left -= delta
		if _rain_left <= 0.0 and petals != null:
			petals.emitting = false
	_poll += delta
	if _poll >= 1.5:
		_poll = 0.0
		_apply_state(false)


# ------------------------------------------------------------ interactable (the letter pieces)

func priority() -> int:
	return 12


func _player_pos():
	var pl = game.get("player") if game != null else null
	if pl == null or not (pl is Node3D):
		return null
	return pl.global_position if pl.is_inside_tree() else pl.position


func _nearest_piece() -> int:
	var pp = _player_pos()
	if pp == null:
		return -1
	var best := -1
	var bd := REACH
	for i in pieces.size():
		var p: Dictionary = pieces[i]
		if bool(p.taken) or not p.node.visible:
			continue
		var d := Vector2(pp.x - p.pos.x, pp.z - p.pos.z).length()
		if d < bd:
			bd = d
			best = i
	return best


func pieces_left() -> int:
	var n := 0
	for p in pieces:
		if not bool(p.taken):
			n += 1
	return n


func prompt() -> String:
	var i := _nearest_piece()
	if i < 0 or talking(game):
		return ""
	return "E · Thò tay vào hốc cây" if bool(pieces[i].hollow) else "E · Nhặt mảnh giấy cũ"


func interact() -> bool:
	var i := _nearest_piece()
	if i < 0 or talking(game):
		return false
	take_piece(i)
	return true


func take_piece(i: int) -> void:
	var p: Dictionary = pieces[i]
	var got: int = game.give_item(ITEM, 1, false)
	if got <= 0:
		game._toast("Túi đầy rồi, không cầm thêm mảnh giấy được.")
		return
	p.taken = true
	p.node.visible = false
	var have := mini(int(game.inventory.count(ITEM)), 3)
	if pieces_left() == 2:
		say(game, "hoc_cay" if bool(p.hollow) else "manh_giay") # a coroutine left running
	game._toast("Nhặt được một mảnh thư rách (%d/3)." % have)
