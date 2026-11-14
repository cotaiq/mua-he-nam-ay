extends Node
# Wave 4, Task 3: 5 summit flags on the mountain heightfield, first-touch
# rewards and a title once all 5 are found. Hooked into SceneRebuilder.gd
# through the small `_summit_*` functions only (see task-3-brief.md); this
# file owns everything else: picking the 5 tops, the flag/cairn/name-board
# visuals, the touch check, the journal line and the save dict.

const NAMES := ["Đỉnh Mây", "Đỉnh Gió", "Đỉnh Thông", "Đỉnh Đá", "Đỉnh Chim"]
const TOUCH_RADIUS := 3.0
const TOUCH_HEIGHT := 6.0 # generous vertical slop: cairn/flag sit a bit above ground
const XP_REWARD := 40
const COIN_REWARD := 20
const TITLE_COIN_REWARD := 100 # simpler than a binoculars item (implementer's choice)
const CHECK_PERIOD := 0.2

var game
var points: Array = [] # [{name, pos: Vector3, reached: bool}]
var title_given := false
var _check_timer := 0.0
var _flag_shader: Shader = preload("res://shaders/realism_flag.gdshader")


func setup(g) -> void:
	game = g
	var mtn = g.get("mountains")
	var picks: Array = _pick_summits(mtn)
	for i in picks.size():
		var nm: String = NAMES[i] if i < NAMES.size() else "Đỉnh %d" % (i + 1)
		points.append({"name": nm, "pos": picks[i], "reached": false})
		_build_flag(picks[i], nm)


# Picks 5 well-separated summits from the baked heightfield data (all of
# which the mountain generator's flood fill already proved reachable): the
# main summit nearest the footpath's end, then 4 more chosen greedily to
# maximise separation from every summit picked so far.
func _pick_summits(mtn) -> Array:
	if mtn == null or not ("summits" in mtn) or mtn.summits.is_empty():
		return [Vector3(57.0, 61.9, -331.0)]
	var all: Array = mtn.summits.duplicate()
	var target := Vector2(57.0, -331.0)
	var best_i := 0
	var best_d := INF
	for i in all.size():
		var v: Vector3 = all[i]
		var d: float = Vector2(v.x - target.x, v.z - target.y).length()
		if d < best_d:
			best_d = d
			best_i = i
	var chosen: Array = [all[best_i]]
	all.remove_at(best_i)
	while chosen.size() < 5 and not all.is_empty():
		var pick_i := 0
		var pick_d := -1.0
		for i in all.size():
			var v: Vector3 = all[i]
			var d := INF
			for c in chosen:
				d = minf(d, Vector2(v.x - c.x, v.z - c.z).length())
			if d > pick_d:
				pick_d = d
				pick_i = i
		chosen.append(all[pick_i])
		all.remove_at(pick_i)
	return chosen


# --- Visuals: flag pole + waving flag, a small stone cairn, a name board ---

func _build_flag(pos: Vector3, label: String) -> void:
	var root := Node3D.new()
	root.name = "Summit_" + label
	root.position = pos
	game.scene_root.add_child(root)

	var pole := MeshInstance3D.new()
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.045
	pole_mesh.bottom_radius = 0.06
	pole_mesh.height = 3.0
	pole.mesh = pole_mesh
	pole.position.y = 1.5
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.42, 0.32, 0.2)
	pole_mat.roughness = 0.75
	pole.material_override = pole_mat
	root.add_child(pole)

	var flag: MeshInstance3D = preload("res://game/world/ClothFlag.gd").make(1.2, 0.8)
	flag.position = Vector3(0.0, 2.9, 0.0)
	root.add_child(flag)

	_build_cairn(root)

	game._make_world_label(label, pos + Vector3(0.0, 3.35, 0.0), Color("#c94b3a"), 45.0, "summit")


# A small cloth grid (8x5 quads) so the vertex-shader wave ripples instead of
# just tilting a single flat quad. Hoist (UV.x = 0) is glued to the pole.
func _make_flag_mesh() -> ArrayMesh:
	const COLS := 8
	const ROWS := 5
	const W := 0.9
	const H := 0.56
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in ROWS:
		for col in COLS:
			var u0 := float(col) / COLS
			var u1 := float(col + 1) / COLS
			var v0 := float(row) / ROWS
			var v1 := float(row + 1) / ROWS
			var a := Vector3(u0 * W, -v0 * H, 0.0)
			var b := Vector3(u1 * W, -v0 * H, 0.0)
			var c := Vector3(u1 * W, -v1 * H, 0.0)
			var d := Vector3(u0 * W, -v1 * H, 0.0)
			st.set_uv(Vector2(u0, v0))
			st.add_vertex(a)
			st.set_uv(Vector2(u1, v1))
			st.add_vertex(c)
			st.set_uv(Vector2(u1, v0))
			st.add_vertex(b)
			st.set_uv(Vector2(u0, v0))
			st.add_vertex(a)
			st.set_uv(Vector2(u0, v1))
			st.add_vertex(d)
			st.set_uv(Vector2(u1, v1))
			st.add_vertex(c)
	st.generate_normals()
	return st.commit()


func _build_cairn(root: Node3D) -> void:
	var cairn := Node3D.new()
	cairn.name = "Cairn"
	root.add_child(cairn)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.53, 0.5)
	mat.roughness = 0.95
	var rng := RandomNumberGenerator.new()
	rng.seed = 1013
	var sizes := [0.36, 0.3, 0.24, 0.19, 0.14]
	var y := 0.0
	for i in sizes.size():
		var stone := MeshInstance3D.new()
		var sm := BoxMesh.new()
		var s: float = sizes[i]
		sm.size = Vector3(s, s * 0.7, s)
		stone.mesh = sm
		stone.material_override = mat
		stone.position = Vector3(rng.randf_range(-0.05, 0.05), y + s * 0.35, rng.randf_range(-0.05, 0.05))
		stone.rotation.y = rng.randf_range(0.0, TAU)
		y += s * 0.6
		cairn.add_child(stone)


# --- First-touch check, called from SceneRebuilder._physics_process ---

func update(delta: float) -> void:
	if game == null or game.player == null:
		return
	_check_timer -= delta
	if _check_timer > 0.0:
		return
	_check_timer = CHECK_PERIOD
	var ppos: Vector3 = game.player.global_position
	for pt in points:
		if pt.reached:
			continue
		var pos: Vector3 = pt.pos
		var flat: float = Vector2(ppos.x - pos.x, ppos.z - pos.z).length()
		if flat < TOUCH_RADIUS and absf(ppos.y - pos.y) < TOUCH_HEIGHT:
			_reach(pt, pos)


func _reach(pt: Dictionary, pos: Vector3) -> void:
	pt.reached = true
	if game.audio != null:
		game.audio.play_sfx("summit_flag", pos)
	game._toast("Chinh phục %s! +%d KN +%d xu" % [pt.name, XP_REWARD, COIN_REWARD])
	if game.stats != null:
		game.stats.add_xp(XP_REWARD)
	if game.inventory != null:
		game.inventory.add_coins(COIN_REWARD)
	_spawn_sparkle(pos)
	game._refresh_quests()
	if not title_given and reached_count() >= points.size():
		title_given = true
		if game.inventory != null:
			game.inventory.add_coins(TITLE_COIN_REWARD)
		game._toast("Nhà leo núi nhí! +%d xu" % TITLE_COIN_REWARD)


func _spawn_sparkle(pos: Vector3) -> void:
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = 24
	p.lifetime = 0.9
	p.explosiveness = 0.9
	p.position = pos + Vector3(0.0, 1.0, 0.0)
	var mat := ParticleProcessMaterial.new()
	mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	mat.emission_sphere_radius = 0.4
	mat.direction = Vector3(0.0, 1.0, 0.0)
	mat.spread = 40.0
	mat.gravity = Vector3(0.0, -0.6, 0.0)
	mat.initial_velocity_min = 1.0
	mat.initial_velocity_max = 2.2
	mat.scale_min = 0.6
	mat.scale_max = 1.2
	p.process_material = mat
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.12)
	var qmat := StandardMaterial3D.new()
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	qmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qmat.albedo_color = Color(2.5, 2.2, 0.8)
	qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	q.material = qmat
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	game.scene_root.add_child(p)
	var t: SceneTreeTimer = game.get_tree().create_timer(p.lifetime + 0.3)
	t.timeout.connect(func(): if is_instance_valid(p): p.queue_free())


# --- Journal + save ---

func reached_count() -> int:
	var n := 0
	for pt in points:
		if pt.reached:
			n += 1
	return n


func quest_lines() -> Array[String]:
	var n := reached_count()
	var done: bool = n >= points.size() and points.size() > 0
	return ["%s  Đỉnh núi   %d/%d" % ["✓" if done else "·", n, points.size()]]


func to_dict() -> Dictionary:
	var reached: Array = []
	for pt in points:
		if pt.reached:
			reached.append(pt.name)
	return {"reached": reached, "title": title_given}


func from_dict(d: Dictionary) -> void:
	var reached: Array = d.get("reached", [])
	for pt in points:
		pt.reached = pt.name in reached # a summit not in the save is not reached (was left stale)
	title_given = bool(d.get("title", false))
