extends Node
class_name WorldTown
# WorldStreamer builder: the city in the north and the rural hamlets in the
# west paddies. Registered with world_streamer.register_builder(...) in
# SceneRebuilder._world_setup() and added to the tree (it ticks its jobs).
#
# The city (fix round 2, after "nhà cửa là các hình hộp à?"): the bake's
# sparse row of lots is replaced by CityPlan.gd — extra streets, hẻm and a
# continuous wall of tube houses and tall blocks along every one — on paved
# ground with asphalt streets, centre lines and tiled sidewalks
# (CityMeshes.gd). The plan is generated once on a worker; each city cell's
# geometry is built on a worker (SurfaceTool arrays only) and attached here a
# few meshes/colliders per frame within ATTACH_USEC. Market, station,
# bridges, power poles/lamps and the hamlets still come from the bake's lots
# and scatter (TownMeshes.gd), filtered against the plan.
#
# A lot/building belongs to the cell that contains its centre and is built
# whole there. The near ring gets full detail plus box colliders; the mid
# ring gets one cheap merged mesh and no colliders.

const TownMeshes = preload("res://game/world/TownMeshes.gd")
const CityMeshes = preload("res://game/world/CityMeshes.gd")
const CityPlanScript = preload("res://game/world/CityPlan.gd")
const GroundCover = preload("res://game/life/village/GroundCover.gd")
const MeshyFit = preload("res://game/world/MeshyFit.gd")
const MeshLod = preload("res://game/world/MeshLod.gd")
const MarketMeshes = preload("res://game/world/MarketMeshes.gd")

const ATTACH_USEC := 1800
const BOXES_PER_STEP := 80
const MAX_TASKS := 2
const HOUSES_PER_MESH := 24
const DETAIL_RANGE := 190.0
const INTERIOR_RANGE := 70.0
const INTERIOR_BATCH := 6
const LABELS_PER_STEP := 40
const LABEL_RANGE := 75.0
const SIGN_FONT = preload("res://ui/fonts/Baloo2.ttf")

var game # SceneRebuilder
var terrain # WorldTerrain
var state # WorldState
var plan: CityPlanScript = null
var plan_ready := false
var _plan_task := -1
var _lamps_by_node: Dictionary = {} # Node instance id -> Array[OmniLight3D]
var _waiting: Array = [] # [key, ring, node] city cells asked for before the plan was ready
var _jobs: Array = [] # CityJob, oldest first
var stats := {"jobs": 0, "job_usec_max": 0, "attach_usec_max": 0}


func setup(g, t, s) -> WorldTown:
	game = g
	terrain = t
	state = s
	name = "WorldTown"
	if game != null and "world_streamer" in game and game.world_streamer != null:
		game.world_streamer.cell_freeing.connect(_on_cell_freeing)
	if terrain != null and terrain.ok:
		CityMeshes.preload_all()
		_realism_materials()
		TownMeshes.mat_facade()
		TownMeshes.mat_roof()
		plan = CityPlanScript.new()
		_plan_task = WorkerThreadPool.add_task(plan.generate.bind(terrain), false, "city plan")
		_town_table()
	return self


# The Meshy shop-houses and towers (tools/meshy_assets.py "town", fitted by
# assets/meshy/fit.json at their natural storey height): what the city jobs
# choose from. Loaded, fitted and sliced into colliders here on the main
# thread; the workers only read this table (plain data) and emit placements.
const TOWN_MODELS := ["shop_2f_market", "shop_2f_old", "shop_2f_yellow", "shop_3f_flower", "shop_3f_glass",
	"shop_3f_mint", "shop_3f_white", "shop_4f_hotel", "shop_4f_pink", "shop_5f_tall",
	"tower_apartment", "tower_hotel", "tower_modern", "tower_office"]
const MESHY_TILE := 64.0 # m: a cell's Meshy houses are drawn in tiles this size (culling + LOD per tile)
# the Meshy houses' distance LODs (full model, MeshyFit.lod_mesh 1 and 2), by
# the camera's distance to a tile: [begin, end] metres
const MESHY_LOD_RANGES := [[0.0, 70.0], [60.0, 220.0], [205.0, 0.0]]
var _town_models: Array = [] # [{name, nat: Vector3, lo: Vector3, floors, tower, boxes: [[centre, size]]}]
# the rural hamlets' houses (tools/meshy_assets.py "village"): the same table
const VILLAGE_MODELS := ["village_tile_3bay", "village_thatch", "village_flat_1f", "village_2f", "village_veranda"]
var _village_models: Array = []


func _town_table() -> void:
	if "--no-meshy-town" in OS.get_cmdline_user_args():
		return # A/B: the city and the hamlets drawn in code only
	_town_models = _model_table(TOWN_MODELS)
	_village_models = _model_table(VILLAGE_MODELS)
	MeshyFit.warm(PARKED_MESHY) # the parked bikes' LODs too
	_warm_parked.call_deferred() # their merged meshes: built at load, not on the first parked row in play (a 280 ms frame)


func _warm_parked() -> void:
	if game != null and game.get("vehicles") != null:
		_parked_meshy_meshes()
	# the town's and the market's materials load their textures on first use:
	# at load, not on the first market or street attached in play (a 250 ms frame)
	# (put on a throwaway instance, so their shaders compile too: MaterialWarm)
	var MW = preload("res://game/MaterialWarm.gd")
	for key in MarketMeshes.KEYS:
		MW.warm(MarketMeshes.mat(String(key)))
	CityMeshes.preload_all()
	for key in ["paving", "sidewalk", "asphalt", "marks"]:
		MW.warm(CityMeshes.mat(key))
	for key in ["facade", "roof", "trim", "glass", "tile_roof", "interior"]:
		MW.warm(_material(key, 0))
	MW.warm(_material("facade", 1))
	for t: Dictionary in _town_models + _village_models:
		MW.warm(MeshyFit.fitted(String(t.name)).get("material"))


static func _model_table(names: Array) -> Array:
	MeshyFit.warm(names)
	var out: Array = []
	for n: String in names:
		if not MeshyFit.has(n):
			continue
		var f := MeshyFit.fitted(n)
		var sp := MeshyFit.spec(n)
		var boxes: Array = []
		for sh: Array in MeshyFit.shapes(n):
			if sh[1] is BoxShape3D:
				boxes.append([(sh[0] as Transform3D).origin, (sh[1] as BoxShape3D).size])
		var bb: AABB = f.aabb
		out.append({"name": n, "nat": bb.size, "lo": bb.position, "floors": int(sp.get("floors", 2)), "tower": bool(sp.get("tower", false)), "boxes": boxes})
	return out


# A hamlet house as a Meshy village house (centred on its lot, turned so its
# front faces the lot's -z like TownMeshes.build_hamlet_house's door, stretched
# to the lot within limits), with its three distance LODs and, near (`body`
# given), the colliders of its own shape. false when no model fits: the house
# is drawn in code.
func _place_hamlet(node: Node3D, body: StaticBody3D, lot: Dictionary, seed_id: int) -> bool:
	if _village_models.is_empty():
		return false
	var w: float = maxf(4.0, float(lot.get("w", 7.0)))
	var d: float = maxf(5.0, float(lot.get("d", 8.0)))
	var floors: int = clampi(int(lot.get("floors", 1)), 1, 2)
	var h := seed_id & 0x7fffffff
	var best: Array = []
	var best_score := INF
	for i in _village_models.size():
		var m: Dictionary = _village_models[i]
		var nat: Vector3 = m.nat
		var sx := w / nat.x
		if sx < 0.8 or sx > 1.25:
			continue
		var sz := clampf(d / nat.z, 0.8, 1.25)
		var score := absf(float(int(m.floors) - floors)) * 2.0 + absf(log(sx)) * 3.0 + absf(log(d / nat.z)) * 1.5 + float((h >> (i * 3 % 24)) & 7) * 0.12
		if score < best_score:
			best_score = score
			best = [i, sx, sz]
	if best.is_empty():
		return false
	var m: Dictionary = _village_models[int(best[0])]
	var name: String = m.name
	var sc := Vector3(float(best[1]), 1.0, float(best[2]))
	var yaw := float(lot.get("yaw", 0.0))
	var rot := Basis(Vector3.UP, yaw + PI)
	var x := float(lot.get("x", 0.0))
	var z := float(lot.get("z", 0.0))
	# on the lowest ground under the footprint, sunk a little (its plinth hides the step)
	var y := INF
	for c: Vector2 in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5), Vector2.ZERO]:
		var q: Vector3 = Basis(Vector3.UP, yaw) * Vector3(c.x * w, 0.0, c.y * d)
		y = minf(y, terrain.height(x + q.x, z + q.z) if terrain != null and terrain.ok else float(lot.get("y", 0.0)))
	var origin := Vector3(x, y - 0.12, z)
	var xf := Transform3D(rot * Basis.from_scale(sc), origin)
	for lv in 3:
		var mesh: Mesh = MeshyFit.fitted(name).mesh if lv == 0 else MeshyFit.lod_mesh(name, lv)
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Hamlet_%s_l%d" % [name, lv]
		mi.mesh = mesh
		mi.transform = xf
		mi.set_meta("realism_keep", true)
		var r: Array = MESHY_LOD_RANGES[lv]
		var last := lv == 2 or MeshyFit.lod_mesh(name, lv + 1) == null
		mi.visibility_range_begin = float(r[0])
		mi.visibility_range_begin_margin = 10.0 if lv > 0 else 0.0
		mi.visibility_range_end = 0.0 if last else float(r[1])
		mi.visibility_range_end_margin = 0.0 if last else 10.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if body == null:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mi)
		if last:
			break
	if body != null:
		for bx: Array in m.boxes:
			var c: Vector3 = bx[0]
			var cs := CollisionShape3D.new()
			var shape := BoxShape3D.new()
			shape.size = (bx[1] as Vector3) * sc
			cs.shape = shape
			cs.transform = Transform3D(rot, origin + rot * (c * sc))
			body.add_child(cs)
	return true


# The town in the village's style: Realism's triplanar surface shader with
# the vertex colours as the base colour (plaster walls with dirt near the
# ground, concrete roofs, painted trim).
func _realism_materials() -> void:
	var rl = game.realism if game != null and "realism" in game else null
	if rl == null or not rl.has_method("_surface") or rl.albedo_layers == null:
		return
	var gy := 0.0
	var n := 0
	for lot: Dictionary in terrain.meta.get("lots", []):
		if String(lot.get("zone", "")) == "city":
			gy += float(lot.get("y", 0.0))
			n += 1
	gy = gy / float(maxi(n, 1))
	const PLASTER := 2
	const CONCRETE := 6
	const PAINT := 11
	var facade: ShaderMaterial = rl._surface({"vertex": true, "top": CONCRETE, "side": PLASTER, "tint_top": 0.9, "tint_side": 0.95, "grime": 1.0, "normal": 1.2, "macro": 0.2})
	var roof: ShaderMaterial = rl._surface({"vertex": true, "top": CONCRETE, "side": CONCRETE, "tint": 0.9, "grime": 0.5, "macro": 0.25})
	var trim: ShaderMaterial = rl._surface({"vertex": true, "top": PAINT, "side": PAINT, "tint": 1.0, "rough": 0.85, "grime": 0.35, "macro": 0.1})
	for m: ShaderMaterial in [facade, roof, trim]:
		m.set_shader_parameter("ground_level", gy)
	TownMeshes.realism_mats = {"facade": facade, "roof": roof, "trim": trim, "mid": facade}


# The city's walkable surface at (x, z) for people and vehicles placed at
# runtime (CityLife): the same max-filtered height CityMeshes draws at, plus
# the sidewalk / road lift.
func surface_height(x: float, z: float, lift := CityMeshes.Y_WALK) -> float:
	var h: float = terrain.height(x, z)
	for o: Vector2 in [Vector2(1.3, 0.0), Vector2(-1.3, 0.0), Vector2(0.0, 1.3), Vector2(0.0, -1.3)]:
		h = maxf(h, terrain.height(x + o.x, z + o.y))
	return h + lift


# Draw every city material once, tiny and out of sight, while the game is
# loading: their shaders compile on first use, which cost 150–350 ms in the
# middle of play the first time a city cell attached.
func _ready() -> void:
	if plan == null:
		return
	var warm := Node3D.new()
	warm.name = "MaterialWarmup"
	add_child(warm)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.01, 0.01)
	var mats: Array = [TownMeshes.mat_facade(), TownMeshes.mat_roof(), TownMeshes.mat_trim(), TownMeshes.mat_glass(), TownMeshes.mat_mid()]
	for k in ["paving", "sidewalk", "asphalt", "marks"]:
		mats.append(CityMeshes.mat(k))
	for m: Material in mats:
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = m
		mi.extra_cull_margin = 16384.0 # never frustum-culled: always drawn once
		warm.add_child(mi)
	get_tree().create_timer(3.0).timeout.connect(warm.queue_free)


func _exit_tree() -> void:
	if _plan_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_plan_task)
		_plan_task = -1
	for job: CityJob in _jobs:
		if job.task >= 0:
			WorkerThreadPool.wait_for_task_completion(job.task)
	_jobs.clear()
	for mj: MarketJob in _markets:
		if mj.task >= 0:
			WorkerThreadPool.wait_for_task_completion(mj.task)
	_markets.clear()


# True while the plan or any city cell is still being built (tools wait on this).
func busy() -> bool:
	return not plan_ready or not _jobs.is_empty() or not _waiting.is_empty() or not _markets.is_empty()


func _city_cell(key: Vector2i) -> bool:
	if plan == null:
		return false
	var lo: Vector2 = terrain.cell_origin(key)
	var r := Rect2(lo, Vector2(terrain.cell, terrain.cell))
	# before the plan is ready its rect is unknown: use the bake's city lots' box
	var city_box: Rect2 = plan.rect if plan_ready else _lots_box()
	return r.intersects(city_box)


var _lots_box_cache := Rect2()


func _lots_box() -> Rect2:
	if _lots_box_cache.size != Vector2.ZERO:
		return _lots_box_cache
	var first := true
	for lot: Dictionary in terrain.meta.get("lots", []):
		if String(lot.get("zone", "")) != "city":
			continue
		var p := Vector2(float(lot.x), float(lot.z))
		if first:
			_lots_box_cache = Rect2(p, Vector2.ZERO)
			first = false
		else:
			_lots_box_cache = _lots_box_cache.expand(p)
	_lots_box_cache = _lots_box_cache.grow(45.0)
	return _lots_box_cache


func build(key: Vector2i, ring: int, node: Node3D, data: Dictionary, state_delta: Dictionary) -> void:
	if terrain == null:
		return
	if _city_cell(key) and not plan_ready:
		_waiting.append([key, ring, node])
		return
	_build_now(key, ring, node, data)


func save(_key: Vector2i, _ring: int, _node: Node3D, _state) -> void:
	pass # the town is read-only


func _build_now(key: Vector2i, ring: int, node: Node3D, data: Dictionary) -> void:
	var meta: Dictionary = terrain.meta
	var lots: Array = meta.get("lots", [])
	var city_lots: Array = []
	var hamlet_lots: Array = []
	for i in lots.size():
		var lot: Dictionary = lots[i]
		var zone := String(lot.get("zone", ""))
		if zone != "city" and zone != "hamlet":
			continue
		if terrain.cell_of(float(lot.get("x", 0.0)), float(lot.get("z", 0.0))) != key:
			continue
		if zone == "city":
			var kind := String(lot.get("kind", "house"))
			if kind == "market" or kind == "station" or plan == null or not plan.ok:
				city_lots.append([i, lot]) # the bake's houses only when there is no plan
		else:
			hamlet_lots.append([i, lot])
	if ring == 0:
		_build_near(key, node, data, city_lots, hamlet_lots)
	elif ring == 1:
		_build_mid(node, city_lots, hamlet_lots)
	if plan != null and plan.ok and plan.by_cell.has(key) or (plan != null and plan.ok and plan.streets_by_cell.has(key)):
		_queue_city(key, ring, node, data)


func _process(_delta: float) -> void:
	if not plan_ready and _plan_task >= 0 and WorkerThreadPool.is_task_completed(_plan_task):
		WorkerThreadPool.wait_for_task_completion(_plan_task)
		_plan_task = -1
		plan_ready = true
		print("CITY PLAN: %d buildings, %d streets, %d cells" % [plan.buildings.size(), plan.streets.size(), plan.by_cell.size()])
		if game != null and game.get("world_flora") != null and game.world_flora.has_method("set_city_plan"):
			game.world_flora.set_city_plan(plan)
		var waiting := _waiting
		_waiting = []
		for w: Array in waiting:
			var node: Node3D = w[2]
			if is_instance_valid(node) and not node.is_queued_for_deletion():
				_build_now(w[0], w[1], node, terrain.cell_data(w[0]))
	_attach_jobs()
	if not _markets.is_empty():
		_attach_markets()


# ------------------------------------------------------------ sidewalk obstacles (CityLife's walkers steer round them)

const OBST_GRID := 2.0
var _obst := {} # Vector2i -> Array of [x, z, radius, owner node id]
var _obst_keys := {} # owner node id -> Array[Vector2i]


func add_obstacle(x: float, z: float, r: float, owner: int) -> void:
	var k := Vector2i(floori(x / OBST_GRID), floori(z / OBST_GRID))
	if not _obst.has(k):
		_obst[k] = []
	_obst[k].append([x, z, r, owner])
	if not _obst_keys.has(owner):
		_obst_keys[owner] = []
	_obst_keys[owner].append(k)


# Small solid things (stools, tables, shelves, parked bikes, stalls, posts)
# from a collider list: [Transform3D, Vector3 size].
func _add_obstacle_boxes(boxes: Array, owner: int) -> void:
	for bx: Array in boxes:
		var size: Vector3 = bx[1]
		if maxf(size.x, size.z) > 3.2 or size.y < 0.25:
			continue
		var o: Vector3 = (bx[0] as Transform3D).origin
		add_obstacle(o.x, o.z, Vector2(size.x, size.z).length() * 0.5, owner)


func _drop_obstacles(owner: int) -> void:
	if not _obst_keys.has(owner):
		return
	for k: Vector2i in _obst_keys[owner]:
		if not _obst.has(k):
			continue
		var kept: Array = []
		for o: Array in _obst[k]:
			if int(o[3]) != owner:
				kept.append(o)
		if kept.is_empty():
			_obst.erase(k)
		else:
			_obst[k] = kept
	_obst_keys.erase(owner)


# True when a body of radius r at (x, z) would touch an obstacle.
func blocked(x: float, z: float, r: float) -> bool:
	var k0 := Vector2i(floori(x / OBST_GRID), floori(z / OBST_GRID))
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var list = _obst.get(k0 + Vector2i(dx, dz))
			if list == null:
				continue
			for o: Array in list:
				var ox: float = o[0]
				var oz: float = o[1]
				var rr: float = float(o[2]) + r
				if (ox - x) * (ox - x) + (oz - z) * (oz - z) < rr * rr:
					return true
	return false


# ------------------------------------------------------------ city cells (worker job + budgeted attach)

class CityJob extends RefCounted:
	var key: Vector2i
	var ring := 0
	var node: Node3D
	var plan
	var ground # CityMeshes.Ground
	var lo := Vector2.ZERO
	var size := 256.0
	var task := -1
	var usec := 0
	var surfaces: Array = [] # [name, material key, arrays]
	var boxes: Array = [] # [Transform3D, Vector3 size]
	var foot_faces := PackedVector3Array()
	var parked: Array = [] # [Transform3D, colour index]
	var labels: Array = [] # [Vector3 pos, float yaw, String text, float width]
	var models: Array = [] # WorldTown._town_models (read only here)
	var placed: Array = [] # [model index, Transform3D]: Meshy houses to draw
	var step := 0

	func run() -> void:
		var t0 := Time.get_ticks_usec()
		var names := ["paving", "sidewalk", "asphalt", "marks", "facade", "roof", "trim", "glass", "interior"]
		var sts := {}
		for n in names:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			sts[n] = st
		var used := {}
		var idx: Array = plan.by_cell.get(key, [])
		if ring == 0:
			if CityMeshes.build_paving(sts.paving, plan, ground, lo, size) > 0:
				used["paving"] = true
			for sk: Array in plan.streets_by_cell.get(key, []):
				var s: Dictionary = plan.streets[int(sk[0])]
				CityMeshes.build_street_segment(sts.asphalt, sts.sidewalk, sts.marks, sts.paving, ground, s, int(sk[1]))
				used["paving"] = true
				used["marks"] = true
				if String(s.kind) != "alley":
					used["asphalt"] = true
					used["sidewalk"] = true
			var in_batch := 0
			var in_room := 0
			for bi: int in idx:
				if in_batch >= HOUSES_PER_MESH:
					_flush(sts, ["facade", "roof", "trim", "glass"])
					in_batch = 0
				if in_room >= INTERIOR_BATCH:
					# small batches: each culls by its own nearby bounds
					_flush(sts, ["interior"])
					in_room = 0
				in_batch += 1
				in_room += 1
				var b: Dictionary = plan.buildings[bi]
				var y := _base_y(b)
				var pick := _pick_meshy(b)
				if not pick.is_empty():
					_place_meshy(b, y, pick, true)
					_park(b, y)
					continue
				if int(b.style) == 1:
					CityMeshes.build_tower(sts.facade, sts.roof, sts.trim, sts.glass, b, y)
				else:
					var lot := {"x": b.x, "z": b.z, "w": b.w, "d": b.d, "yaw": b.yaw, "floors": b.floors, "y": y}
					TownMeshes.build_house_near(sts.facade, sts.roof, sts.trim, sts.glass, null, lot, int(b.seed), -1.0, boxes, sts.interior)
				var h := float(b.floors) * (3.1 if int(b.style) == 1 else TownMeshes.FLOOR_H)
				var basis := Basis(Vector3.UP, float(b.yaw))
				_park(b, y)
				if int(b.style) == 0:
					var name := TownMeshes.shop_name(int(b.seed))
					if name != "":
						var lp: Vector3 = Vector3(float(b.x), y, float(b.z)) + basis * Vector3(0.0, TownMeshes.SHOP_H + 0.5, -float(b.d) * 0.5 - 0.125)
						labels.append([lp, float(b.yaw) + PI, name, float(b.w) * 0.86])
				if int(b.style) == 1:
					boxes.append([Transform3D(basis, Vector3(float(b.x), y + h * 0.5, float(b.z))), Vector3(float(b.w), h, float(b.d))])
			if not idx.is_empty():
				_flush(sts, ["facade", "roof", "trim", "glass", "interior"])
		else:
			for bi: int in idx:
				var b: Dictionary = plan.buildings[bi]
				var pick := _pick_meshy(b)
				if not pick.is_empty():
					_place_meshy(b, _base_y(b), pick, false)
					continue
				var lot := {"x": b.x, "z": b.z, "w": b.w, "d": b.d, "yaw": b.yaw, "floors": b.floors, "y": _base_y(b)}
				TownMeshes.build_house_mid(sts.facade, lot, int(b.seed))
				used["facade"] = true
		for n in names:
			if not used.has(n):
				continue
			var st: SurfaceTool = sts[n]
			if n in ["facade", "roof", "trim", "glass", "interior"]:
				st.generate_normals()
			var arrays: Array = st.commit_to_arrays()
			if n in ["paving", "sidewalk", "asphalt"] and ring == 0:
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				foot_faces.append_array(verts)
			surfaces.append([n, arrays])
		usec = Time.get_ticks_usec() - t0

	# The Meshy model for a plan building: [model index, x stretch, z stretch], or
	# [] to draw it in code. One walk-in shop in four keeps its open ground-floor
	# room (drawn in code, the same test as TownMeshes.build_house_near; the
	# Meshy shop-houses have their own shop fronts). Among the models of its kind that
	# fit the lot within the stretch limits, the closest storey count and the
	# least stretch win, with a little of the seed for variety (deterministic, so
	# the near and mid rings agree).
	func _pick_meshy(b: Dictionary) -> Array:
		if models.is_empty():
			return []
		var tower := int(b.style) == 1
		if not tower:
			var bw := maxf(3.0, float(b.w)) - 0.15
			var bd := maxf(4.0, float(b.d)) - 0.15
			if TownMeshes.shop_kind(int(b.seed)) >= 0 and minf(bd * 0.6, 7.5) >= 4.0 and bw >= 3.4 and ((int(b.seed) & 0x7fffffff) >> 9) % 4 == 0:
				return []
		var lim := Vector2(0.75, 1.3) if tower else Vector2(0.8, 1.25)
		var h := int(b.seed) & 0x7fffffff
		var best: Array = []
		var best_score := INF
		for i in models.size():
			var m: Dictionary = models[i]
			if bool(m.tower) != tower:
				continue
			var nat: Vector3 = m.nat
			var sx := float(b.w) / nat.x
			if sx < lim.x or sx > lim.y:
				continue
			# a deeper lot stretches the house back (its side walls hide between the
			# neighbours) up to a point, then keeps it at the front (a back yard)
			var sz := minf(float(b.d) / nat.z, 1.3 if tower else 1.5)
			if sz < 0.75:
				continue
			var score := absf(float(int(m.floors) - int(b.floors))) + absf(log(sx)) * 3.0 + absf(log(sz)) * 1.5 + float((h >> (i % 24)) & 7) * 0.15
			if score < best_score:
				best_score = score
				best = [i, sx, sz]
		return best

	# Places the picked model on the lot: turned so its front (+z) faces the
	# street (the lot's -z), stretched to the frontage, its front on the lot's
	# front edge; with `solid` its collider boxes go to `boxes` (world boxes, the
	# stretch folded into their sizes: no scaled shapes).
	func _place_meshy(b: Dictionary, y: float, pick: Array, solid: bool) -> void:
		var m: Dictionary = models[int(pick[0])]
		var nat: Vector3 = m.nat
		var lo: Vector3 = m.lo
		var sc := Vector3(float(pick[1]), 1.0, float(pick[2]))
		var rot := Basis(Vector3.UP, float(b.yaw) + PI)
		var oz := sc.z * (lo.z + nat.z) - float(b.d) * 0.5
		var origin := Vector3(float(b.x), y, float(b.z)) + Basis(Vector3.UP, float(b.yaw)) * Vector3(0.0, 0.0, oz)
		placed.append([int(pick[0]), Transform3D(rot * Basis.from_scale(sc), origin)])
		if solid:
			for bx: Array in m.boxes:
				var c: Vector3 = bx[0]
				boxes.append([Transform3D(rot, origin + rot * (c * sc)), (bx[1] as Vector3) * sc])

	# One or two Super Cubs parked nose-in on the sidewalk in front of a shop.
	func _park(b: Dictionary, y: float) -> void:
		if String(b.get("kind", "")) == "alley":
			return
		var rng := RandomNumberGenerator.new()
		rng.seed = int(b.seed) ^ 0x5eed
		if rng.randf() > 0.55:
			return
		var basis := Basis(Vector3.UP, float(b.yaw))
		var count := 1 if rng.randf() < 0.6 else 2
		for i in count:
			var x := (rng.randf() - 0.5) * float(b.w) * 0.7
			var local := Vector3(x, 0.0, -float(b.d) * 0.5 - 1.25)
			var p: Vector3 = Vector3(float(b.x), 0.0, float(b.z)) + basis * local
			p.y = ground.at(p.x, p.z) + CityMeshes.Y_WALK
			var yaw := float(b.yaw) + rng.randf_range(-0.25, 0.25)
			parked.append([Transform3D(Basis(Vector3.UP, yaw), p), rng.randi() % 4])
			boxes.append([Transform3D(Basis(Vector3.UP, yaw), p + Vector3(0.0, 0.55, 0.0)), Vector3(0.62, 1.1, 1.85)])

	# Commit these SurfaceTools as their own surfaces (so no single mesh
	# upload is huge) and start them afresh.
	func _flush(sts: Dictionary, names: Array) -> void:
		for n: String in names:
			var st: SurfaceTool = sts[n]
			st.generate_normals()
			var arrays: Array = st.commit_to_arrays()
			if arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array and (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() > 0:
				surfaces.append([n, arrays])
			var fresh := SurfaceTool.new()
			fresh.begin(Mesh.PRIMITIVE_TRIANGLES)
			sts[n] = fresh

	func _base_y(b: Dictionary) -> float:
		# the lowest ground under the footprint, sunk a little so no gap shows
		var basis := Basis(Vector3.UP, float(b.yaw))
		var lowest := INF
		for c: Vector2 in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5), Vector2.ZERO]:
			var p: Vector3 = basis * Vector3(c.x * float(b.w), 0.0, c.y * float(b.d))
			lowest = minf(lowest, ground.at(float(b.x) + p.x, float(b.z) + p.z))
		return lowest - 0.15


func _queue_city(key: Vector2i, ring: int, node: Node3D, data: Dictionary) -> void:
	var job := CityJob.new()
	job.key = key
	job.ring = ring
	job.node = node
	job.plan = plan
	job.models = _town_models
	var g := CityMeshes.Ground.new()
	g.heights = data.get("heights", PackedFloat32Array())
	g.n = int(data.get("n", terrain.n))
	g.origin = terrain.cell_origin(key)
	if g.heights.size() < g.n * g.n:
		return
	job.ground = g
	job.lo = g.origin
	job.size = terrain.cell
	_jobs.append(job)
	stats.jobs = int(stats.jobs) + 1


func _attach_jobs() -> void:
	# keep at most MAX_TASKS workers busy
	var running := 0
	for job: CityJob in _jobs:
		if job.task >= 0 and not WorkerThreadPool.is_task_completed(job.task):
			running += 1
	for job: CityJob in _jobs:
		if running >= MAX_TASKS:
			break
		if job.task < 0 and job.step == 0 and job.surfaces.is_empty() and job.usec == 0:
			job.task = WorkerThreadPool.add_task(job.run, false, "city cell %d,%d" % [job.key.x, job.key.y])
			running += 1
	var t0 := Time.get_ticks_usec()
	while not _jobs.is_empty():
		var job: CityJob = _jobs[0]
		if not is_instance_valid(job.node) or job.node.is_queued_for_deletion():
			if job.task >= 0:
				WorkerThreadPool.wait_for_task_completion(job.task)
			_jobs.pop_front()
			continue
		if job.task < 0 and job.usec == 0:
			return # not started yet
		if job.task >= 0:
			if not WorkerThreadPool.is_task_completed(job.task):
				return
			WorkerThreadPool.wait_for_task_completion(job.task)
			job.task = -1
			stats.job_usec_max = maxi(int(stats.job_usec_max), job.usec)
			if job.ring == 0:
				_add_obstacle_boxes(job.boxes, job.node.get_instance_id())
				for pk: Array in job.parked:
					var po: Vector3 = (pk[0] as Transform3D).origin
					var pf: Vector3 = (pk[0] as Transform3D).basis.z
					add_obstacle(po.x + pf.x * 0.45, po.z + pf.z * 0.45, 0.55, job.node.get_instance_id())
					add_obstacle(po.x - pf.x * 0.45, po.z - pf.z * 0.45, 0.55, job.node.get_instance_id())
				for ti: int in plan.trees_by_cell.get(job.key, []):
					var tr: Array = plan.trees[ti]
					add_obstacle(float(tr[0]), float(tr[1]), 0.45, job.node.get_instance_id())
		# one surface, one batch of boxes or the foot collider per step
		while true:
			if Time.get_ticks_usec() - t0 >= ATTACH_USEC:
				stats.attach_usec_max = maxi(int(stats.attach_usec_max), Time.get_ticks_usec() - t0)
				return
			var ts := Time.get_ticks_usec()
			var what := _step_kind(job)
			if not _attach_step(job):
				break
			var took := Time.get_ticks_usec() - ts
			if took > int(stats.get("step_max_usec", 0)):
				stats["step_max_usec"] = took
				stats["step_max_kind"] = what
		_jobs.pop_front()


func _step_kind(job: CityJob) -> String:
	var ns := job.surfaces.size()
	if job.step < ns:
		return "mesh:%s:%d" % [job.surfaces[job.step][0], (job.surfaces[job.step][1][Mesh.ARRAY_VERTEX] as PackedVector3Array).size()]
	if job.step < ns + int(ceil(float(job.boxes.size()) / float(BOXES_PER_STEP))):
		return "boxes"
	return "foot:%d" % job.foot_faces.size()


# false when the job has nothing left to attach
func _attach_step(job: CityJob) -> bool:
	var ns := job.surfaces.size()
	var nb := int(ceil(float(job.boxes.size()) / float(BOXES_PER_STEP)))
	if job.step < ns:
		var entry: Array = job.surfaces[job.step]
		var arrays: Array = entry[1]
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if verts.size() > 0:
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var mi := MeshInstance3D.new()
			mi.name = "City_" + String(entry[0])
			mi.mesh = mesh
			mi.material_override = _material(String(entry[0]), job.ring)
			if String(entry[0]) in ["paving", "sidewalk", "asphalt", "marks"]:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if job.ring == 1:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			elif String(entry[0]) == "interior":
				# shop interiors and their goods: only near enough to look in
				mi.visibility_range_end = INTERIOR_RANGE
				mi.visibility_range_end_margin = 10.0
				mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			elif String(entry[0]) in ["trim", "glass"]:
				# balconies, windows, signs, clutter: only up close (the plaster
				# shells and roofs carry the town at a distance)
				mi.visibility_range_end = DETAIL_RANGE
				mi.visibility_range_end_margin = 20.0
				mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				if String(entry[0]) == "trim":
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			job.node.add_child(mi)
		job.step += 1
		return true
	if job.step < ns + nb:
		var body: StaticBody3D = job.node.get_node_or_null("CityCollision")
		if body == null:
			body = StaticBody3D.new()
			body.name = "CityCollision"
			job.node.add_child(body)
		var b0 := (job.step - ns) * BOXES_PER_STEP
		for i in range(b0, mini(b0 + BOXES_PER_STEP, job.boxes.size())):
			var bx: Array = job.boxes[i]
			var cs := CollisionShape3D.new()
			var shape := BoxShape3D.new()
			shape.size = bx[1]
			cs.shape = shape
			cs.transform = bx[0]
			body.add_child(cs)
		job.step += 1
		return true
	if job.step == ns + nb + 1:
		job.step += 1
		var tp := Time.get_ticks_usec()
		if not job.parked.is_empty():
			_attach_parked(job)
		var th := Time.get_ticks_usec()
		if not job.placed.is_empty():
			_attach_meshy_houses(job)
		stats["parked_usec_max"] = maxi(int(stats.get("parked_usec_max", 0)), th - tp)
		stats["houses_usec_max"] = maxi(int(stats.get("houses_usec_max", 0)), Time.get_ticks_usec() - th)
		return true
	var nl := int(ceil(float(job.labels.size()) / float(LABELS_PER_STEP)))
	if job.step >= ns + nb + 2 and job.step < ns + nb + 2 + nl:
		var tl := Time.get_ticks_usec()
		var l0 := (job.step - ns - nb - 2) * LABELS_PER_STEP
		for i in range(l0, mini(l0 + LABELS_PER_STEP, job.labels.size())):
			_shop_label(job.node, job.labels[i])
		stats["labels_usec_max"] = maxi(int(stats.get("labels_usec_max", 0)), Time.get_ticks_usec() - tl)
		job.step += 1
		return true
	if job.step == ns + nb:
		job.step += 1
		var tf := Time.get_ticks_usec()
		_attach_foot(job)
		stats["foot_usec_max"] = maxi(int(stats.get("foot_usec_max", 0)), Time.get_ticks_usec() - tf)
		return true
	return false


func _attach_foot(job: CityJob) -> void:
	if job.ring == 0 and job.foot_faces.size() >= 3:
		# the paved surface on the feet's ray-only layer (FootIK), so soles
		# rest on the drawn paving rather than the terrain a few cm below
		var foot := StaticBody3D.new()
		foot.name = "CityFootGround"
		# a real floor: the player stands on the drawn paving (layer 1),
		# and the feet's IK rays see it too
		foot.collision_layer = 1 | GroundCover.LAYER
		foot.collision_mask = 0
		var cs2 := CollisionShape3D.new()
		var tri := ConcavePolygonShape3D.new()
		tri.backface_collision = true
		tri.set_faces(job.foot_faces)
		cs2.shape = tri
		foot.add_child(cs2)
		job.node.add_child(foot)


const PARKED_CHUNK := 40.0 # m: parked motos are drawn in tiles this size (culling + LOD per tile)
const PARKED_RANGE := 150.0
const PARKED_LOD := [35.0, 90.0] # m: full Meshy bike, then its LOD 1, then LOD 2 out to PARKED_RANGE
const PARKED_COLOURS: Array[Color] = [Color(0.72, 0.1, 0.1), Color(0.12, 0.2, 0.5), Color(0.08, 0.08, 0.08), Color(0.85, 0.85, 0.82)]
var _parked_mesh: ArrayMesh = null # body + wheels in one LOD'd mesh; paint tinted per instance
var _parked_meshy: Array = [] # the Meshy bikes (body + wheel pieces merged), when they are in
const PARKED_MESHY := ["moto_underbone", "moto_cub", "moto_scooter"]


func _parked_moto_mesh() -> ArrayMesh:
	if _parked_mesh != null:
		return _parked_mesh
	var veh = game.vehicles
	var k: Dictionary = veh._kind("moto")
	var tint: StandardMaterial3D = (veh._paint(Color(1.0, 1.0, 1.0)) as StandardMaterial3D).duplicate()
	tint.vertex_color_use_as_albedo = true
	var parts: Array = [[k.mesh, Transform3D.IDENTITY]]
	for w: Dictionary in k.wheels:
		parts.append([veh._wheel_mesh(w.size), Transform3D(Basis(Vector3.UP, 0.0 if float(w.side) > 0.0 else PI), w.pos)])
	_parked_mesh = MeshLod.merged(parts, {"paint": tint, "paint2": veh._paint(Color(0.88, 0.86, 0.8)), "accent": veh._paint(Color(0.5, 0.5, 0.5))})
	return _parked_mesh


# The Meshy parked bikes: each model's body with its own wheels merged (their
# textures carry the colour), [] when the models are not in the project.
func _parked_meshy_meshes() -> Array:
	if not _parked_meshy.is_empty():
		return _parked_meshy
	var veh = game.vehicles
	for name: String in PARKED_MESHY:
		if not MeshyFit.has(name):
			return []
		var k: Dictionary = veh._kind(name)
		var parts: Array = [[k.mesh, Transform3D.IDENTITY]]
		for w: Dictionary in k.wheels:
			parts.append([w.mesh, Transform3D(Basis.IDENTITY, w.pos)])
		_parked_meshy.append(MeshLod.merged(parts))
	return _parked_meshy


# Parked Super Cubs as small tiled MultiMeshes: each tile is frustum-culled,
# picks its own LOD and fades out past PARKED_RANGE (one multimesh per cell
# drew every moto of the cell at full detail, ~9 M triangles).
func _attach_parked(job: CityJob) -> void:
	if game == null or game.vehicles == null:
		return
	var meshy := _parked_meshy_meshes()
	var mesh := _parked_moto_mesh() if meshy.is_empty() else null
	var tiles := {}
	for pk: Array in job.parked:
		var xf: Transform3D = pk[0]
		# with the Meshy bikes, the colour pick chooses the model (its texture is its paint)
		var model: int = 0 if meshy.is_empty() else int(pk[1]) % meshy.size()
		var t := Vector3i(floori(xf.origin.x / PARKED_CHUNK), floori(xf.origin.z / PARKED_CHUNK), model)
		if not tiles.has(t):
			tiles[t] = []
		tiles[t].append(pk)
	for t: Vector3i in tiles:
		var list: Array = tiles[t]
		# the Meshy bikes swap to their decimated LODs (MeshyFit.lod_mesh) with distance
		var levels: Array = [[mesh if meshy.is_empty() else meshy[t.z], 0.0, PARKED_RANGE]]
		if not meshy.is_empty():
			var l1: Mesh = MeshyFit.lod_mesh(PARKED_MESHY[t.z], 1)
			var l2: Mesh = MeshyFit.lod_mesh(PARKED_MESHY[t.z], 2)
			if l1 != null and l2 != null:
				levels = [[meshy[t.z], 0.0, PARKED_LOD[0]], [l1, PARKED_LOD[0] - 5.0, PARKED_LOD[1]], [l2, PARKED_LOD[1] - 5.0, PARKED_RANGE]]
		for lv: Array in levels:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = meshy.is_empty()
			mm.mesh = lv[0]
			mm.instance_count = list.size()
			for i in list.size():
				mm.set_instance_transform(i, list[i][0])
				if mm.use_colors:
					mm.set_instance_color(i, PARKED_COLOURS[int(list[i][1]) % PARKED_COLOURS.size()])
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "ParkedMotos"
			mmi.multimesh = mm
			mmi.visibility_range_begin = float(lv[1])
			mmi.visibility_range_begin_margin = 5.0 if float(lv[1]) > 0.0 else 0.0
			mmi.visibility_range_end = float(lv[2])
			mmi.visibility_range_end_margin = 15.0 if float(lv[2]) >= PARKED_RANGE else 5.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			job.node.add_child(mmi)
			_parked_mm.append({"mmi": mmi, "base": list.map(func(pk): return pk[0])})


# ------------------------------------------------------------ parked motorbikes vs skills
# The parked Super Cubs are MultiMesh instances, not physics bodies, so a
# Kamehameha or a blast can't move them through LooseProps. A hit retires the
# instance (its transform is scaled to nothing) and spawns a real RigidBody3D
# with the same mesh and a box collider: the bike then tumbles, bounces and
# lies where physics puts it — and can be knocked again like any prop.
var _parked_mm: Array = [] # {mmi: MultiMeshInstance3D, base: Array} per tile/LOD
var _parked_bodies: Array = [] # {home: Vector3, body: RigidBody3D}


func parked_impact(origin: Vector3, dir: Vector3, length: float, width: float) -> int:
	var d := Vector2(dir.x, dir.z)
	if d.length() < 0.01:
		return 0
	d = d.normalized()
	var o := Vector2(origin.x, origin.z)
	var spots: Array = [] # hit points, one per bike (its LOD copies share the spot)
	for rec: Dictionary in _parked_mm:
		var mmi: MultiMeshInstance3D = rec.get("mmi")
		if mmi == null or not is_instance_valid(mmi) or not mmi.visible:
			continue
		var mm: MultiMesh = mmi.multimesh
		var base: Array = rec.get("base", [])
		for i in mini(mm.instance_count, base.size()):
			var xf: Transform3D = base[i]
			var p := xf.origin
			var rel := Vector2(p.x, p.z) - o
			var along := rel.dot(d)
			if along < -1.0 or along > length:
				continue
			if absf(rel.x * d.y - rel.y * d.x) > width * 0.5 + 1.3:
				continue
			spots.append(p) # LOD copies repeat the spot; _launch_parked_at dedupes
	var n := 0
	for p: Vector3 in spots:
		var push_dir := Vector3(p.x - origin.x, 0.0, p.z - origin.z)
		if push_dir.length() < 0.05:
			push_dir = Vector3(d.x, 0.0, d.y)
		push_dir = push_dir.normalized()
		var dist := Vector2(p.x - origin.x, p.z - origin.z).length()
		if _launch_parked_at(p, push_dir * (9.0 + dist * 0.15) + Vector3.UP * 4.5,
				Vector3(randf_range(-8.0, 8.0), randf_range(-4.0, 4.0), randf_range(-8.0, 8.0))):
			n += 1
	# wrecks from earlier hits are real bodies now: the beam shoves them too
	for b: Dictionary in _parked_bodies:
		var body: RigidBody3D = b.get("body")
		if body == null or not is_instance_valid(body):
			continue
		var p := body.global_position
		var rel := Vector2(p.x, p.z) - o
		var along := rel.dot(d)
		if along < -1.0 or along > length:
			continue
		if absf(rel.x * d.y - rel.y * d.x) > width * 0.5 + 1.3:
			continue
		body.sleeping = false
		body.apply_impulse((Vector3(d.x, 0.0, d.y) * 6.0 + Vector3.UP * 2.5) * body.mass)
		body.angular_velocity += Vector3(randf_range(-5.0, 5.0), randf_range(-3.0, 3.0), randf_range(-5.0, 5.0))
		n += 1
	if n > 0 and game != null and game.audio != null:
		game.audio.play_sfx("vehicle_impact", origin, -4.0, 0.2)
		if game.cam_shake != null:
			game.cam_shake = maxf(float(game.cam_shake), 0.25)
	return n


func parked_blast(at: Vector3, radius: float, s: float) -> int:
	var spots: Array = []
	for rec: Dictionary in _parked_mm:
		var mmi: MultiMeshInstance3D = rec.get("mmi")
		if mmi == null or not is_instance_valid(mmi) or not mmi.visible:
			continue
		var mm: MultiMesh = mmi.multimesh
		var base: Array = rec.get("base", [])
		for i in mini(mm.instance_count, base.size()):
			var p: Vector3 = (base[i] as Transform3D).origin
			var away := Vector3(p.x - at.x, 0.0, p.z - at.z)
			var dist := away.length()
			if dist > radius + 1.6:
				continue
			spots.append([p, dist]) # LOD copies repeat the spot; _launch dedupes
	var n := 0
	for sp: Array in spots:
		var p: Vector3 = sp[0]
		var dist: float = sp[1]
		var away := Vector3(p.x - at.x, 0.0, p.z - at.z)
		away = away.normalized() if dist > 0.05 else Vector3(sin(p.x), 0.0, cos(p.z))
		if _launch_parked_at(p, away * (5.0 + 7.0 * s * (1.0 - dist / (radius + 1.6))) + Vector3.UP * (3.0 + 3.0 * s),
				Vector3(randf_range(-8.0, 8.0), randf_range(-4.0, 4.0), randf_range(-8.0, 8.0))):
			n += 1
	for b: Dictionary in _parked_bodies:
		var body: RigidBody3D = b.get("body")
		if body == null or not is_instance_valid(body):
			continue
		var p := body.global_position
		var away2 := Vector3(p.x - at.x, 0.0, p.z - at.z)
		var dist2 := away2.length()
		if dist2 > radius + 1.6:
			continue
		body.sleeping = false
		body.apply_impulse((away2.normalized() * (4.0 + 6.0 * s) + Vector3.UP * (2.5 + 2.5 * s)) * body.mass)
		body.angular_velocity += Vector3(randf_range(-6.0, 6.0), randf_range(-3.0, 3.0), randf_range(-6.0, 6.0))
		n += 1
	return n


# Retire the bike parked at `spot` and throw a real physics body instead.
# The copies are separate MultiMeshes but one logical bike: every LOD copy of
# the instance is hidden and one RigidBody3D takes over. `vel` is the launch
# velocity, `spin` the tumble rate. Deduped by where the bike was parked.
func _launch_parked_at(spot: Vector3, vel: Vector3, spin := Vector3.ZERO) -> bool:
	for b: Dictionary in _parked_bodies:
		var body: RigidBody3D = b.get("body")
		if body != null and is_instance_valid(body) and (b.home as Vector3).distance_to(spot) < 1.2:
			return false # already a wreck here
	var matches: Array = []
	for rec: Dictionary in _parked_mm:
		var mmi: MultiMeshInstance3D = rec.get("mmi")
		if mmi == null or not is_instance_valid(mmi):
			continue
		var mm: MultiMesh = mmi.multimesh
		var base: Array = rec.get("base", [])
		for i in mini(mm.instance_count, base.size()):
			var xf: Transform3D = base[i]
			# a wreck keeps its spot in `base` (hidden transform); its home is
			# where it was parked, stored on the body record instead
			if xf.origin.distance_to(spot) <= 0.4 and xf.basis.get_scale().x > 0.01:
				matches.append([rec, i, xf])
	if matches.is_empty():
		return false
	# the highest-detail copy's mesh becomes the wreck's look
	var best: Array = matches[0]
	for m: Array in matches:
		if float((m[0] as Dictionary).mmi.visibility_range_begin) < float((best[0] as Dictionary).mmi.visibility_range_begin):
			best = m
	var mesh: Mesh = (best[0] as Dictionary).mmi.multimesh.mesh
	var xf: Transform3D = best[2]
	# hide every copy of this instance in its MultiMesh
	for m: Array in matches:
		var rec2: Dictionary = m[0]
		var mm2: MultiMesh = rec2.mmi.multimesh
		var hidden := Transform3D(Basis.from_scale(Vector3.ONE * 0.001), (m[2] as Transform3D).origin)
		mm2.set_instance_transform(m[1], hidden)
		(rec2.get("base", []) as Array)[m[1]] = hidden
	# the wreck: real rigid body, same mesh, a box the size of the bike
	var body := RigidBody3D.new()
	body.name = "ParkedMotoWreck"
	body.mass = 110.0
	body.collision_layer = 1
	body.collision_mask = 0xFFFFFFFF & ~(1 << 18)
	body.linear_velocity = vel
	body.angular_velocity = spin if spin != Vector3.ZERO else Vector3(randf_range(-7.0, 7.0), randf_range(-3.0, 3.0), randf_range(-7.0, 7.0))
	body.can_sleep = true
	(best[0] as Dictionary).mmi.get_parent().add_child(body)
	body.global_transform = xf
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	body.add_child(mi)
	var ab := mesh.get_aabb()
	var box := BoxShape3D.new()
	box.size = ab.size * 0.85
	var cs := CollisionShape3D.new()
	cs.shape = box
	cs.position = ab.get_center()
	body.add_child(cs)
	_parked_bodies.append({"home": spot, "body": body})
	if game != null and game.audio != null:
		game.audio.play_sfx("vehicle_impact", spot, -6.0, 0.3)
	return true


# The Meshy houses of a job as MultiMeshes, one per model per MESHY_TILE tile
# (each tile is culled and picks its LOD on its own). Mid-ring tiles cast no
# shadow, like the code-drawn mid houses.
func _attach_meshy_houses(job: CityJob) -> void:
	var tiles := {}
	for pm: Array in job.placed:
		var xf: Transform3D = pm[1]
		var t := Vector3i(floori(xf.origin.x / MESHY_TILE), floori(xf.origin.z / MESHY_TILE), int(pm[0]))
		if not tiles.has(t):
			tiles[t] = []
		tiles[t].append(xf)
	for t: Vector3i in tiles:
		var name: String = _town_models[t.z].name
		var list: Array = tiles[t]
		for lv in 3:
			var mesh: Mesh = MeshyFit.fitted(name).mesh if lv == 0 else MeshyFit.lod_mesh(name, lv)
			if mesh == null:
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = list.size()
			for i in list.size():
				mm.set_instance_transform(i, list[i])
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "Meshy_%s_l%d" % [name, lv]
			mmi.multimesh = mm
			var r: Array = MESHY_LOD_RANGES[lv]
			# with no LOD meshes the full model draws at every distance
			var last := lv == 2 or MeshyFit.lod_mesh(name, lv + 1) == null
			mmi.visibility_range_begin = float(r[0])
			mmi.visibility_range_begin_margin = 10.0 if lv > 0 else 0.0
			mmi.visibility_range_end = 0.0 if last else float(r[1])
			mmi.visibility_range_end_margin = 0.0 if last else 10.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			if job.ring == 1 or lv == 2:
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # the far LOD: its shadow is out of the cascades anyway
			job.node.add_child(mmi)


# The shop's name on its sign board: bold white letters with a dark outline,
# shrunk to fit the board.
func _shop_label(node: Node3D, l: Array) -> void:
	var text: String = l[2]
	var lab := Label3D.new()
	lab.text = text
	lab.font = SIGN_FONT # Baloo 2 has the Vietnamese diacritics (the default font drops them)
	lab.font_size = 72
	lab.outline_size = 14
	lab.modulate = Color(1.0, 0.98, 0.9)
	lab.outline_modulate = Color(0.12, 0.08, 0.06)
	lab.pixel_size = minf(0.0062, float(l[3]) * 0.92 / (float(text.length()) * 72.0 * 0.62))
	lab.double_sided = false
	lab.shaded = true
	lab.position = l[0]
	lab.rotation = Vector3(0.0, float(l[1]), 0.0)
	lab.visibility_range_end = LABEL_RANGE
	lab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(lab)


func _material(key: String, ring: int) -> Material:
	match key:
		"facade":
			return TownMeshes.mat_facade() if ring == 0 else TownMeshes.mat_mid()
		"roof":
			return TownMeshes.mat_roof()
		"trim", "interior":
			return TownMeshes.mat_trim()
		"glass":
			return TownMeshes.mat_glass()
		"marks":
			return CityMeshes.mat("marks")
		_:
			return CityMeshes.mat(key)


# ------------------------------------------------------------ the market (worker job + budgeted attach)

const CHUNK_VERTS := 12000 # vertices per market mesh piece (one piece per attach step)
const WorldTownChunks = preload("res://game/world/MeshChunks.gd")


class MarketJob extends RefCounted:
	var node: Node3D
	var lot: Dictionary
	var seed_id := 0
	var terrain
	var task := -1
	var surfaces: Array = [] # [material key, arrays, vertex count]
	var result: Dictionary = {}
	var step := 0

	func run() -> void:
		var sts := MarketMeshes.new_tools()
		result = MarketMeshes.build(sts, lot, terrain.height, seed_id)
		for k: String in MarketMeshes.KEYS:
			var arrays: Array = (sts[k] as SurfaceTool).commit_to_arrays()
			if arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array and (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() > 0:
				# one goods surface is ~190k vertices: its upload took 185 ms in
				# one frame, so big surfaces go in pieces of CHUNK_VERTS, one per
				# attach step (meshes made on this worker don't help: the
				# rendering server runs their uploads at its next main-thread sync)
				for part: Array in WorldTownChunks.split(arrays, CHUNK_VERTS):
					surfaces.append([k, part, (part[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()])


var _markets: Array = [] # MarketJob
var market_info: Dictionary = {} # MarketMeshes.layout() of the built market (CityLife's vendors and shoppers)


func _queue_market(node: Node3D, lot: Dictionary, seed_id: int) -> void:
	var job := MarketJob.new()
	job.node = node
	job.lot = lot
	job.seed_id = seed_id
	job.terrain = terrain
	job.task = WorkerThreadPool.add_task(job.run, false, "market")
	_markets.append(job)


func _attach_markets() -> void:
	var t0 := Time.get_ticks_usec()
	for i in range(_markets.size() - 1, -1, -1):
		var job: MarketJob = _markets[i]
		if job.task >= 0:
			if not WorkerThreadPool.is_task_completed(job.task):
				continue
			WorkerThreadPool.wait_for_task_completion(job.task)
			job.task = -1
		if not is_instance_valid(job.node) or job.node.is_queued_for_deletion():
			_markets.remove_at(i)
			continue
		while Time.get_ticks_usec() - t0 < ATTACH_USEC:
			var tm := Time.get_ticks_usec()
			var st := job.step
			var more := _market_step(job)
			var took := Time.get_ticks_usec() - tm
			if took > int(stats.get("market_usec_max", 0)):
				stats["market_usec_max"] = took
				stats["market_step"] = "%d/%d %s" % [st, job.surfaces.size(), (String(job.surfaces[st][0]) + ":" + str(job.surfaces[st][2])) if st < job.surfaces.size() else "tail"]
			if not more:
				_markets.remove_at(i)
				break
		return


func _market_step(job: MarketJob) -> bool:
	var ns := job.surfaces.size()
	if job.step < ns:
		var e: Array = job.surfaces[job.step]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, e[1])
		var mi := MeshInstance3D.new()
		mi.name = "Market_" + String(e[0])
		mi.mesh = mesh
		mi.material_override = MarketMeshes.mat(String(e[0]))
		if String(e[0]) in ["produce", "plastic", "cloth", "denim", "sack", "wicker", "metal", "water", "bulb"]:
			# the goods: only up close, and no shadows of their own
			mi.visibility_range_end = 140.0
			mi.visibility_range_end_margin = 15.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if String(e[0]) in ["floor", "tile"]:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		job.node.add_child(mi)
		job.step += 1
		return true
	if job.step == ns:
		job.step += 1
		_add_obstacle_boxes(job.result.get("cols", []), job.node.get_instance_id())
		var body := StaticBody3D.new()
		body.name = "MarketCollision"
		for c: Array in job.result.get("cols", []):
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = c[1]
			cs.shape = box
			cs.transform = c[0]
			body.add_child(cs)
		job.node.add_child(body)
		return true
	if job.step == ns + 1:
		job.step += 1
		for l: Array in job.result.get("labels", []):
			_market_label(job.node, l)
		for b: Vector3 in job.result.get("bulbs", []):
			_add_lamp_light(job.node, b + Vector3(0.0, -0.2, 0.0))
		return true
	if job.step == ns + 2:
		job.step += 1
		var parked: Array = job.result.get("parked", [])
		if not parked.is_empty() and game != null and game.vehicles != null:
			var tmp := CityJob.new()
			tmp.node = job.node
			tmp.parked = parked
			_attach_parked(tmp)
		market_info = MarketMeshes.layout(job.lot, float(job.result.get("base_y", 0.0)))
		return true
	return false


func _market_label(node: Node3D, l: Array) -> void:
	var text: String = l[2]
	var lab := Label3D.new()
	lab.text = text
	lab.font = SIGN_FONT
	lab.font_size = 96
	lab.outline_size = 12
	var big := float(l[4]) > 2.0
	lab.modulate = Color(1.0, 0.86, 0.35) if big else (Color(0.12, 0.1, 0.08) if float(l[3]) < 0.5 else Color(1.0, 0.98, 0.92))
	lab.outline_modulate = Color(0.35, 0.05, 0.02) if big else (Color(0.9, 0.82, 0.64, 0.0) if float(l[3]) < 0.5 else Color(0.1, 0.08, 0.06))
	lab.pixel_size = float(l[3]) * 0.9 / (maxf(float(text.length()), 2.0) * 96.0 * 0.6)
	lab.double_sided = false
	lab.shaded = true
	lab.position = l[0]
	lab.rotation = Vector3(0.0, float(l[1]), 0.0)
	lab.visibility_range_end = 160.0 if big else 30.0
	lab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(lab)


# ------------------------------------------------------------ bake lots: market, station, hamlets, bridges, poles

func _build_near(key: Vector2i, node: Node3D, data: Dictionary, city_lots: Array, hamlet_lots: Array) -> void:
	var st_f := SurfaceTool.new()
	st_f.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_r := SurfaceTool.new()
	st_r.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_t := SurfaceTool.new()
	st_t.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_g := SurfaceTool.new()
	st_g.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := StaticBody3D.new()
	body.name = "TownCollision"
	var has_f := false
	var has_r := false
	var has_t := false
	var has_g := false
	var has_body := false
	var house_lots: Array = []
	for entry: Array in city_lots:
		var i: int = entry[0]
		var lot: Dictionary = entry[1]
		var kind := String(lot.get("kind", "house"))
		if kind == "pool":
			continue # resort pools; WorldCoast.gd owns them, not us
		if kind == "market":
			_queue_market(node, lot, i)
		elif kind == "station":
			TownMeshes.build_station(st_f, st_r, st_t, st_g, body, lot, i)
			has_f = true
			has_r = true
			has_t = true
			has_g = true
			has_body = true
		else:
			house_lots.append(entry)
	for idx in house_lots.size():
		var entry: Array = house_lots[idx]
		var lot: Dictionary = entry[1]
		TownMeshes.build_house_near(st_f, st_r, st_t, st_g, body, lot, int(entry[0]), _fill_width(lot, house_lots, idx))
		has_f = true
		has_r = true
		has_t = true
		has_g = true
		has_body = true
	for entry: Array in hamlet_lots:
		if _place_hamlet(node, body, entry[1], int(entry[0])):
			has_body = true
			continue
		TownMeshes.build_hamlet_house(st_f, st_r, st_t, st_g, body, entry[1], int(entry[0]))
		has_f = true
		has_r = true
		has_t = true
		has_g = true
		has_body = true
	if _build_streets(key, node, data, st_t, st_f, body):
		has_t = true
		has_f = true
		has_body = true
	if has_body:
		node.add_child(body)
	else:
		body.free()
	if has_f:
		_commit(node, st_f, TownMeshes.mat_facade(), "TownFacade")
	if has_r:
		_commit(node, st_r, TownMeshes.mat_roof(), "TownRoof")
	if has_t:
		_commit(node, st_t, TownMeshes.mat_trim(), "TownTrim")
	if has_g:
		_commit(node, st_g, TownMeshes.mat_glass(), "TownGlass")


# Only used when there's no city plan (the bake's own sparse lots).
func _fill_width(lot: Dictionary, house_lots: Array, idx: int) -> float:
	var w: float = maxf(3.0, float(lot.get("w", 6.0)))
	var lx: float = lot.get("x", 0.0)
	var lz: float = lot.get("z", 0.0)
	var best := INF
	for j in house_lots.size():
		if j == idx:
			continue
		var other: Dictionary = house_lots[j][1]
		var dd := Vector2(float(other.get("x", 0.0)) - lx, float(other.get("z", 0.0)) - lz).length()
		best = minf(best, dd)
	if not is_finite(best):
		return w
	return clampf(best * 0.94, w, w * 1.6)


func _commit(node: Node3D, st: SurfaceTool, mat: Material, mesh_name: String) -> void:
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	mi.mesh = st.commit()
	mi.material_override = mat
	node.add_child(mi)


func _build_mid(node: Node3D, city_lots: Array, hamlet_lots: Array) -> void:
	if city_lots.is_empty() and hamlet_lots.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var drawn := 0
	for entry: Array in city_lots:
		var lot: Dictionary = entry[1]
		if String(lot.get("kind", "house")) in ["pool", "market"]:
			continue # (the market hall only exists up close)
		TownMeshes.build_house_mid(st, lot, entry[0])
		drawn += 1
	for entry: Array in hamlet_lots:
		if _place_hamlet(node, null, entry[1], int(entry[0])):
			continue
		TownMeshes.build_house_mid(st, entry[1], entry[0])
		drawn += 1
	if drawn == 0:
		return
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "TownMid"
	mi.mesh = st.commit()
	mi.material_override = TownMeshes.mat_mid()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(mi)


func _build_streets(key: Vector2i, node: Node3D, data: Dictionary, st_t: SurfaceTool, st_f: SurfaceTool, body: StaticBody3D) -> bool:
	var any := false
	if (plan == null or not plan.ok) and _build_kerbs(key, st_t):
		any = true # the plan draws the city's own streets and sidewalks
	if _build_poles_and_lamps(node, data, st_t):
		any = true
	if _build_bridges(key, st_f, st_t, body):
		any = true
	return any


func _build_kerbs(key: Vector2i, st: SurfaceTool) -> bool:
	var roads: Array = terrain.meta.get("roads", [])
	var lo: Vector2 = terrain.cell_origin(key)
	var hi: Vector2 = lo + Vector2(terrain.cell, terrain.cell)
	var any := false
	for road: Dictionary in roads:
		if String(road.get("kind", "")) != "asphalt":
			continue
		var width: float = road.get("width", 7.0)
		var pts: Array = road.get("pts", [])
		for i in pts.size() - 1:
			var a: Array = pts[i]
			var b: Array = pts[i + 1]
			var a2 := Vector2(a[0], a[1])
			var b2 := Vector2(b[0], b[1])
			var mid := (a2 + b2) * 0.5
			if mid.x < lo.x or mid.x >= hi.x or mid.y < lo.y or mid.y >= hi.y:
				continue
			TownMeshes.build_kerb_segment(st, a2, b2, width, terrain)
			any = true
	return any


func _build_poles_and_lamps(node: Node3D, data: Dictionary, st: SurfaceTool) -> bool:
	var scatter: PackedFloat32Array = data.get("scatter", PackedFloat32Array())
	var poles: Array = []
	var any := false
	var i := 0
	var city: bool = plan != null and plan.ok
	while i + 7 < scatter.size():
		var kind := int(scatter[i])
		if kind == 50 or kind == 51:
			var pos := Vector3(scatter[i + 1], scatter[i + 2], scatter[i + 3])
			if city and plan.contains(pos.x, pos.z) and plan.mark_at(pos.x, pos.z) != CityPlanScript.SIDEWALK_MARK:
				i += 8
				continue # the new houses / streets took this spot
			if kind == 50:
				if game.power_lines != null:
					i += 8
					continue # PowerLines runs the network along the roads now
				poles.append(TownMeshes.build_power_pole(st, pos))
				add_obstacle(pos.x, pos.z, 0.3, node.get_instance_id())
			else:
				_add_lamp_light(node, TownMeshes.build_street_lamp(st, pos))
				add_obstacle(pos.x, pos.z, 0.25, node.get_instance_id())
			any = true
		i += 8
	for pair: Array in _chain_poles(poles):
		var a: Vector3 = poles[pair[0]]
		var b: Vector3 = poles[pair[1]]
		if a.distance_to(b) < 45.0:
			TownMeshes.build_wire_catenary(st, a, b, 0.9)
	return any


# Greedy nearest-neighbour chain, so wires only connect poles that are
# actually close together (the bake doesn't give us a road-order index).
func _chain_poles(poles: Array) -> Array:
	var pairs: Array = []
	if poles.size() < 2:
		return pairs
	var used := {0: true}
	var order: Array = [0]
	while order.size() < poles.size():
		var last: Vector3 = poles[order[order.size() - 1]]
		var best := -1
		var best_d := INF
		for k in poles.size():
			if used.has(k):
				continue
			var dd: float = last.distance_to(poles[k])
			if dd < best_d:
				best_d = dd
				best = k
		if best < 0:
			break
		order.append(best)
		used[best] = true
	for i in order.size() - 1:
		pairs.append([order[i], order[i + 1]])
	return pairs


func _add_lamp_light(node: Node3D, pos: Vector3) -> void:
	var light := OmniLight3D.new()
	light.name = "StreetLamp light"
	light.position = pos
	light.light_color = Color(1.0, 0.85, 0.55)
	light.omni_range = 9.0
	light.omni_attenuation = 1.2
	light.light_energy = 0.0
	light.shadow_enabled = false
	light.visible = false
	node.add_child(light)
	var rl = game.realism if game != null and "realism" in game else null
	if rl != null and "lamps" in rl:
		rl.lamps.append({"light": light, "energy": 1.6, "fire": false, "phase": 0.0})
		var nid := node.get_instance_id()
		if not _lamps_by_node.has(nid):
			_lamps_by_node[nid] = []
		_lamps_by_node[nid].append(light)


func _build_bridges(key: Vector2i, st_f: SurfaceTool, st_t: SurfaceTool, body: StaticBody3D) -> bool:
	var bridges: Array = terrain.meta.get("bridges", [])
	var any := false
	for bridge: Dictionary in bridges:
		var mid := Vector2((float(bridge.get("x0", 0.0)) + float(bridge.get("x1", 0.0))) * 0.5, (float(bridge.get("z0", 0.0)) + float(bridge.get("z1", 0.0))) * 0.5)
		if terrain.cell_of(mid.x, mid.y) != key:
			continue
		TownMeshes.build_bridge(st_f, st_t, body, bridge)
		any = true
	return any


func _on_cell_freeing(_key: Vector2i, _ring: int, node: Node3D) -> void:
	for i in range(_waiting.size() - 1, -1, -1):
		if _waiting[i][2] == node:
			_waiting.remove_at(i)
	var nid := node.get_instance_id()
	_drop_obstacles(nid)
	if not _lamps_by_node.has(nid):
		return
	var mine: Array = _lamps_by_node[nid]
	var rl = game.realism if game != null and "realism" in game else null
	if rl != null and "lamps" in rl:
		var kept: Array = []
		for entry: Dictionary in rl.lamps:
			if not mine.has(entry.get("light")):
				kept.append(entry)
		rl.lamps = kept
	_lamps_by_node.erase(nid)
