extends Node
class_name WorldCoast
# WorldStreamer builder: the resorts and the beach furniture (see
# BeachMeshes.gd for the geometry). Registered with
# world_streamer.register_builder(...) in SceneRebuilder._world_setup() and
# added to the tree (it ticks its jobs).
#
# Only the near ring builds anything: these are physical props with colliders.
# Per near cell: resort lots (stilted bungalows, the terrace pool), and for a
# resort whose anchor lies in the cell its pier, beach bar, lifeguard tower,
# volleyball net and boats; plus every umbrella (52) / lounger (53) of the
# bake's scatter. The geometry is built on a worker (SurfaceTool arrays and a
# collider list, heights from a thread-safe copy of the terrain samples) and
# attached here a few pieces per frame. The resort gate (an Area3D that opens
# as the player walks up, state in WorldState) is still made on the main
# thread by ResortMeshes.

const MeshyFit = preload("res://game/world/MeshyFit.gd")
const ResortMeshes = preload("res://game/world/ResortMeshes.gd")
const BeachMeshes = preload("res://game/world/BeachMeshes.gd")
const WorldTerrainScript = preload("res://game/world/WorldTerrain.gd")

const ATTACH_USEC := 1800
const BOXES_PER_STEP := 80
const SIGN_FONT = preload("res://ui/fonts/Baloo2.ttf")

var game # SceneRebuilder
var terrain # WorldTerrain
var state # WorldState
var _jobs: Array = []
var stats := {"jobs": 0, "job_usec_max": 0}


func setup(g, t, s) -> WorldCoast:
	game = g
	terrain = t
	state = s
	name = "WorldCoast"
	for k in BeachMeshes.KEYS:
		BeachMeshes.mat(k) # load the textures now, not mid-game
	MeshyFit.warm(["basket_boat", "fishing_boat"]) # fitted, sliced and their LODs loaded now, only instanced per cell
	for k in BeachMeshes.KEYS:
		preload("res://game/MaterialWarm.gd").warm(BeachMeshes.mat(String(k))) # textures and shaders now, not on the first resort attached in play (a 190 ms frame)
	return self


func _exit_tree() -> void:
	for job: CoastJob in _jobs:
		if job.task >= 0:
			WorkerThreadPool.wait_for_task_completion(job.task)
	_jobs.clear()


func busy() -> bool:
	return not _jobs.is_empty()


func build(key: Vector2i, ring: int, node: Node3D, data: Dictionary, state_delta: Dictionary) -> void:
	if ring != 0 or terrain == null:
		return
	var job := CoastJob.new()
	job.key = key
	for mn in ["basket_boat", "fishing_boat"]:
		if MeshyFit.has(mn):
			job.meshy[mn] = true
	job.node = node
	job.sampler = _sampler_for(key)
	var removed: Array = state_delta.get("removed", [])
	var cx := int(data.get("cx", key.x))
	var cz := int(data.get("cz", key.y))
	# umbrellas / loungers from the bake's scatter
	var scatter: PackedFloat32Array = data.get("scatter", PackedFloat32Array())
	var i := 0
	while i + 7 < scatter.size():
		var kind := int(scatter[i])
		if kind == 52 or kind == 53:
			var id := "%d_%d_%d" % [cx, cz, int(scatter[i + 7])]
			if not removed.has(id):
				job.props.append([kind, Vector3(scatter[i + 1], scatter[i + 2], scatter[i + 3]), float(scatter[i + 4]), int(scatter[i + 7])])
		i += 8
	# resort lots in this cell
	for lot: Dictionary in terrain.meta.get("lots", []):
		if String(lot.get("zone", "")) != "resort":
			continue
		if terrain.cell_of(float(lot.get("x", 0.0)), float(lot.get("z", 0.0))) != key:
			continue
		job.lots.append(lot)
	# resort anchors (pier, bar, tower, boats) and their gates
	var changed: Dictionary = state_delta.get("changed", {})
	for resort: Dictionary in terrain.meta.get("resorts", []):
		if terrain.cell_of(float(resort.get("x", 0.0)), float(resort.get("z", 0.0))) != key:
			continue
		job.resorts.append(resort)
		_build_gate_for_resort(key, node, resort, String(resort.get("name", "resort")), changed)
	if job.props.is_empty() and job.lots.is_empty() and job.resorts.is_empty():
		return
	job.task = WorkerThreadPool.add_task(job.run, false, "coast cell %d,%d" % [key.x, key.y])
	_jobs.append(job)
	stats.jobs = int(stats.jobs) + 1


func save(_key: Vector2i, _ring: int, _node: Node3D, _state) -> void:
	pass # gate state is written as it changes (_on_gate_body)


# The terrain heights around a cell, copied for the worker (the terrain's own
# cache is not thread-safe): the 3×3 cached cells plus the overview.
func _sampler_for(key: Vector2i) -> Sampler:
	var s := Sampler.new()
	s.x0 = terrain.x0
	s.z0 = terrain.z0
	s.cell = terrain.cell
	s.n = terrain.n
	s.ov_heights = terrain.ov_heights
	s.ov_n = terrain.ov_n
	s.ov_x0 = terrain.ov_x0
	s.ov_z0 = terrain.ov_z0
	s.ov_step = terrain.ov_step
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var k := key + Vector2i(dx, dz)
			if terrain._cache.has(k):
				s.cells[k] = (terrain._cache[k] as Dictionary).heights
	return s


class Sampler extends RefCounted:
	var cells := {}
	var x0 := 0.0
	var z0 := 0.0
	var cell := 256.0
	var n := 257
	var ov_heights := PackedFloat32Array()
	var ov_n := 0
	var ov_x0 := 0.0
	var ov_z0 := 0.0
	var ov_step := 16.0

	func height(x: float, z: float) -> float:
		var k := Vector2i(floori((x - x0) / cell), floori((z - z0) / cell))
		if cells.has(k):
			return WorldTerrainScript.tri_height(cells[k], n, x - (x0 + float(k.x) * cell), z - (z0 + float(k.y) * cell))
		return WorldTerrainScript.tri_height(ov_heights, ov_n, (x - ov_x0) / ov_step, (z - ov_z0) / ov_step)


class CoastJob extends RefCounted:
	var key: Vector2i
	var node: Node3D
	var sampler: Sampler
	var props: Array = []
	var lots: Array = []
	var resorts: Array = []
	var task := -1
	var usec := 0
	var surfaces: Array = [] # [key, arrays]
	var cols: Array = []
	var waters: Array = [] # [centre, size, yaw]
	var labels: Array = [] # [pos, yaw, text, width]
	var meshy := {} # Meshy models the builders may place (names), set on the main thread
	var placed: Array = [] # [name, Transform3D]: Meshy models to instance on attach
	var step := 0

	func run() -> void:
		var t0 := Time.get_ticks_usec()
		var sts := BeachMeshes.new_tools()
		sts["_meshy"] = meshy
		sts["_placed"] = placed
		var used := {}
		for pr: Array in props:
			var rng := RandomNumberGenerator.new()
			rng.seed = int(pr[3]) * 7919 + key.x * 131 + key.y
			var pos: Vector3 = pr[1]
			pos.y = sampler.height(pos.x, pos.z)
			if int(pr[0]) == 52:
				BeachMeshes.umbrella(sts, cols, pos, float(pr[2]), rng, rng.randf() < 0.35)
			else:
				BeachMeshes.lounger(sts, cols, pos, float(pr[2]), rng)
		for li in lots.size():
			var lot: Dictionary = lots[li]
			var kind := String(lot.get("kind", "house"))
			var gy := sampler.height(float(lot.x), float(lot.z))
			if kind == "pool":
				continue # the pool comes from meta.resorts[].pool (below)
			BeachMeshes.bungalow(sts, cols, lot, gy, int(hash(Vector2(float(lot.x), float(lot.z)))))
		for r: Dictionary in resorts:
			_resort_extras(sts, r)
		for k in BeachMeshes.KEYS:
			var st: SurfaceTool = sts[k]
			st.generate_normals()
			var arrays: Array = st.commit_to_arrays()
			if arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array and (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() > 0:
				for part: Array in preload("res://game/world/MeshChunks.gd").split(arrays, 12000):
					surfaces.append([k, part]) # a resort's planks are ~70k vertices: a piece per attach step
		usec = Time.get_ticks_usec() - t0

	func _resort_extras(sts: Dictionary, r: Dictionary) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(String(r.get("name", "r")))
		var pier: Array = r.get("pier", [])
		var c := Vector2(float(r.x), float(r.z))
		if r.has("pool"):
			var p: Dictionary = r.pool
			waters.append(BeachMeshes.pool(sts, cols, p, sampler.height(float(p.x), float(p.z)), 17))
		if pier.size() < 2:
			return
		var p0 := Vector2(float(pier[0][0]), float(pier[0][1]))
		var p1 := Vector2(float(pier[1][0]), float(pier[1][1]))
		BeachMeshes.pier(sts, cols, sampler, p0, p1, float(r.get("pier_width", 3.0)), 23)
		var dir := (p1 - p0).normalized()
		var side := Vector2(-dir.y, dir.x)
		var sea_yaw := atan2(-dir.x, -dir.y) # local -z (the bar's front) faces the sea
		# on the sand: the beach bar beside the pier's root, a lifeguard tower
		# and a volleyball court up the beach, boats drawn up at the waterline
		var bar := p0 - dir * 14.0 + side * 16.0
		BeachMeshes.beach_bar(sts, cols, Vector3(bar.x, sampler.height(bar.x, bar.y), bar.y), sea_yaw, rng)
		var bar3 := Vector3(bar.x, sampler.height(bar.x, bar.y), bar.y)
		labels.append([bar3 + Basis(Vector3.UP, sea_yaw) * Vector3(0.0, 3.3, -3.55), sea_yaw + PI, "QUÁN BIỂN", 2.3])
		var gate_yaw := atan2(dir.x, dir.y)
		var g3 := Vector3(c.x, sampler.height(c.x, c.y), c.y)
		var sp := BeachMeshes.entrance(sts, cols, g3, gate_yaw)
		labels.append([sp, gate_yaw + PI, "KHU NGHỈ DƯỠNG " + String(r.get("name", "")).to_upper().replace("EAST", "BIỂN ĐÔNG").replace("SOUTH", "BIỂN NAM"), 3.3])
		var tower := p0 - dir * 4.0 - side * 38.0
		BeachMeshes.lifeguard_tower(sts, cols, Vector3(tower.x, sampler.height(tower.x, tower.y), tower.y), sea_yaw)
		var court := p0 - dir * 18.0 - side * 22.0
		BeachMeshes.volleyball_net(sts, cols, Vector3(court.x, sampler.height(court.x, court.y), court.y), atan2(dir.x, dir.y))
		# the waterline: walk out along the pier until the sand meets the sea
		var wl := 0.0
		while wl < 120.0:
			var q := p0 + dir * wl
			if sampler.height(q.x, q.y) < 0.15:
				break
			wl += 2.0
		for i in 4:
			var along := side * (30.0 + float(i) * 9.0) * (1.0 if i % 2 == 0 else -1.0)
			var bp := p0 + dir * (wl - 5.0 - rng.randf() * 4.0) + along
			var by := maxf(sampler.height(bp.x, bp.y), 0.0)
			if i < 3:
				BeachMeshes.basket_boat(sts, cols, Vector3(bp.x, by + 0.02, bp.y), rng)
			else:
				BeachMeshes.fishing_boat(sts, cols, Vector3(bp.x, by, bp.y), atan2(dir.x, dir.y) + rng.randf_range(-0.4, 0.4), rng)


func _process(_delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	while not _jobs.is_empty():
		var job: CoastJob = _jobs[0]
		if not is_instance_valid(job.node) or job.node.is_queued_for_deletion():
			if job.task >= 0:
				WorkerThreadPool.wait_for_task_completion(job.task)
			_jobs.pop_front()
			continue
		if job.task >= 0:
			if not WorkerThreadPool.is_task_completed(job.task):
				return
			WorkerThreadPool.wait_for_task_completion(job.task)
			job.task = -1
			stats.job_usec_max = maxi(int(stats.job_usec_max), job.usec)
		while Time.get_ticks_usec() - t0 < ATTACH_USEC:
			var ts := Time.get_ticks_usec()
			var st0 := job.step
			var more := _attach_step(job)
			var took := Time.get_ticks_usec() - ts
			if took > int(stats.get("step_max_usec", 0)):
				stats["step_max_usec"] = took
				stats["step_max_kind"] = ("surface %s:%d" % [job.surfaces[st0][0], (job.surfaces[st0][1][Mesh.ARRAY_VERTEX] as PackedVector3Array).size()]) if st0 < job.surfaces.size() else ("boxes" if st0 < job.surfaces.size() + int(ceil(float(job.cols.size()) / float(BOXES_PER_STEP))) else "labels+boats %d" % job.placed.size())
			if not more:
				_jobs.pop_front()
				break
		if Time.get_ticks_usec() - t0 >= ATTACH_USEC:
			return


func _attach_step(job: CoastJob) -> bool:
	var ns := job.surfaces.size()
	var nb := int(ceil(float(job.cols.size()) / float(BOXES_PER_STEP)))
	if job.step < ns:
		var e: Array = job.surfaces[job.step]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, e[1])
		var mi := MeshInstance3D.new()
		mi.name = "Coast_" + String(e[0])
		mi.mesh = mesh
		mi.material_override = BeachMeshes.mat(String(e[0]))
		job.node.add_child(mi)
		job.step += 1
		return true
	if job.step < ns + nb:
		var body: StaticBody3D = job.node.get_node_or_null("CoastCollision")
		if body == null:
			body = StaticBody3D.new()
			body.name = "CoastCollision"
			job.node.add_child(body)
		var b0 := (job.step - ns) * BOXES_PER_STEP
		for i in range(b0, mini(b0 + BOXES_PER_STEP, job.cols.size())):
			var bx: Array = job.cols[i]
			var cs := CollisionShape3D.new()
			var shape := BoxShape3D.new()
			shape.size = bx[1]
			cs.shape = shape
			cs.transform = bx[0]
			body.add_child(cs)
		job.step += 1
		return true
	if job.step == ns + nb:
		job.step += 1
		for l: Array in job.labels:
			var lab := Label3D.new()
			lab.text = String(l[2])
			lab.font = SIGN_FONT
			lab.font_size = 72
			lab.outline_size = 14
			lab.modulate = Color(1.0, 0.97, 0.88)
			lab.outline_modulate = Color(0.08, 0.12, 0.16)
			lab.pixel_size = minf(0.0065, float(l[3]) * 0.92 / (float(String(l[2]).length()) * 72.0 * 0.6))
			lab.shaded = true
			lab.position = l[0]
			lab.rotation = Vector3(0.0, float(l[1]), 0.0)
			lab.visibility_range_end = 90.0
			job.node.add_child(lab)
		# the Meshy boats, with the colliders of their own shape
		for pm: Array in job.placed:
			var mi := MeshyFit.instance(String(pm[0]))
			if mi == null:
				continue
			var xf: Transform3D = pm[1]
			mi.transform = xf
			job.node.add_child(mi)
			# far away: its decimated LODs (MeshyFit.lod_mesh)
			var l1 := MeshyFit.lod_mesh(String(pm[0]), 1)
			var l2 := MeshyFit.lod_mesh(String(pm[0]), 2)
			if l1 != null and l2 != null:
				mi.visibility_range_end = 60.0
				mi.visibility_range_end_margin = 5.0
				mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				for lv in [[l1, 55.0, 180.0], [l2, 175.0, 0.0]]:
					var lm := MeshInstance3D.new()
					lm.mesh = lv[0]
					lm.transform = xf
					lm.set_meta("realism_keep", true)
					lm.visibility_range_begin = float(lv[1])
					lm.visibility_range_begin_margin = 5.0
					lm.visibility_range_end = float(lv[2])
					lm.visibility_range_end_margin = 5.0 if float(lv[2]) > 0.0 else 0.0
					lm.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
					job.node.add_child(lm)
			var body: StaticBody3D = job.node.get_node_or_null("CoastCollision")
			if body == null:
				body = StaticBody3D.new()
				body.name = "CoastCollision"
				job.node.add_child(body)
			for sh: Array in MeshyFit.shapes(String(pm[0])):
				var cs := CollisionShape3D.new()
				cs.shape = sh[1]
				cs.transform = xf * (sh[0] as Transform3D)
				body.add_child(cs)
		for w: Array in job.waters:
			var water := MeshInstance3D.new()
			water.name = "PoolWater"
			var plane := PlaneMesh.new()
			plane.size = (w[1] as Vector2) - Vector2(0.1, 0.1)
			water.mesh = plane
			water.material_override = ResortMeshes._pool_water_material()
			water.position = w[0]
			water.rotation.y = float(w[2])
			job.node.add_child(water)
		return true
	return false


# ------------------------------------------------------------ the gate (main thread, as before)

func _build_gate_for_resort(key: Vector2i, node: Node3D, resort: Dictionary, rname: String, changed: Dictionary) -> void:
	var rx: float = resort.get("x", 0.0)
	var rz: float = resort.get("z", 0.0)
	var y: float = terrain.height(rx, rz)
	var yaw := 0.0
	var pier: Array = resort.get("pier", [])
	if pier.size() >= 2:
		var d: Vector2 = _pt(pier[1]) - _pt(pier[0])
		if d.length() > 0.01:
			yaw = atan2(d.x, d.y)
	var gate_name := "gate_%s" % rname
	var open := false
	if changed.has(gate_name):
		open = bool((changed[gate_name] as Dictionary).get("open", false))
	var gate := ResortMeshes.build_gate(node, Vector3(rx, y, rz), yaw, open)
	var area: Area3D = gate.get("area", null)
	if area != null:
		area.body_entered.connect(_on_gate_body.bind(key, gate_name, gate, true))
		area.body_exited.connect(_on_gate_body.bind(key, gate_name, gate, false))


func _on_gate_body(body: Node3D, key: Vector2i, gate_name: String, gate: Dictionary, entering: bool) -> void:
	if game == null or body != game.player:
		return
	ResortMeshes.set_gate_open(gate, entering)
	if state != null:
		state.set_changed(key, gate_name, {"open": entering})


static func _pt(p: Variant) -> Vector2:
	var a: Array = p as Array
	return Vector2(float(a[0]), float(a[1]))
