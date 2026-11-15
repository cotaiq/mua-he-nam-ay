extends Node3D
class_name WorldFlora
# WorldStreamer builder (Outer World Task 4): trees (scatter kinds 0-10),
# shrubs (20-22), rocks (30-33, the Task 3 scanned glb models), tall plants
# (40-44) and seashell pickups (54). Also streams GPU grass/rice/dune-grass
# clumps near the camera independently of the cell ring (Step 3), since that
# needs a much tighter radius (60 m) than the near ring (up to 560 m).
#
# Registered with world_streamer.register_builder(WorldFlora.new().setup(...))
# in SceneRebuilder._ready, right after _world_setup() creates the streamer,
# and added as a scene child (like world_ocean) so its own _process can run
# the grass stream and the seashell pickup key.

const FloraMeshesScript = preload("res://game/world/FloraMeshes.gd")
const ImpostorsScript = preload("res://game/world/Impostors.gd")
const WorldTerrainScript = preload("res://game/world/WorldTerrain.gd")

# ------------------------------------------------------------ scatter kinds this builder owns
const KIND_TREE_MIN := 0
const KIND_TREE_MAX := 10
const KIND_SHRUB_MIN := 20
const KIND_SHRUB_MAX := 22
const KIND_ROCK_MIN := 30
const KIND_ROCK_MAX := 33
const KIND_PLANT_MIN := 40
const KIND_PLANT_MAX := 44
const KIND_SEASHELL := 54

var game # SceneRebuilder
var terrain # WorldTerrain
var state # WorldState

var flora_meshes: FloraMeshesScript
var impostors: ImpostorsScript
var _lib: Dictionary = {}

# ------------------------------------------------------------ streaming budget (fix round 1)
# build() only queues a CellJob: the scatter is grouped on a WorkerThreadPool
# task, and the nodes are attached here in _process within ATTACH_USEC per
# frame. The species library is built once on a worker task (materials made
# on the main thread first); impostors bake asynchronously, a few per frame.
const ATTACH_USEC := 1000
const COLLIDERS_PER_STEP := 12
const TILE_BIG := 64.0 # trees and rocks: per-tile MultiMesh so LOD distance is per tile, not per 256 m cell
const TILE_SMALL := 32.0 # shrubs and tall plants: short draw ranges
# [lod0 end, lod1 begin, lod1 end (0 = to the end of the near ring)]
const RANGE_TREE := [170.0, 150.0, 0.0]
const RANGE_SHRUB := [110.0, 95.0, 230.0]
const RANGE_ROCK := [90.0, 75.0, 0.0]
const RANGE_PEBBLE := [60.0, 50.0, 130.0]
const RANGE_PLANT := [85.0, 0.0, 0.0]

var _lib_task := -1
var _lib_ready := false
var _jobs: Array = [] # CellJob, oldest first
var _fallbacks: Array = [] # [WeakRef(MultiMeshInstance3D), kind, variant]: mid-ring trees drawn with lod1 until the impostor atlas is ready
var _imp_done := false
var city_plan = null # CityPlan, set by WorldTown once generated
var _deferred: Array = [] # cells waiting for the city plan
var stats := {"jobs": 0, "job_usec_max": 0, "attach_usec_max": 0, "attached_cells": 0, "library_usec": 0}


# Worker-side scatter grouping for one cell (no scene access in run()).
class CellJob extends RefCounted:
	var key: Vector2i
	var ring: int
	var node: Node3D
	var scatter: PackedFloat32Array
	var removed: Dictionary = {}
	var city = null # CityPlan (read-only): no plants on roofs or roadways
	var mask := PackedByteArray() # the cell's 8-channel surface mask (sand = channel 3)
	var mask_origin := Vector2.ZERO
	var mask_n := 257

	func _on_beach(px: float, py: float, pz: float) -> bool:
		if mask.is_empty():
			return py < 0.2
		var i := clampi(int(round(px - mask_origin.x)), 0, mask_n - 1)
		var j := clampi(int(round(pz - mask_origin.y)), 0, mask_n - 1)
		var k := (j * mask_n + i) * 8
		# sand, or under the sea (not a paddy pond: lotus / reeds live there)
		return mask[k + 3] > 40 or (py < 0.2 and mask[k + 5] < 50)
	var origin: Vector3
	var cx: int
	var cz: int
	var task := -1
	var usec := 0
	var groups: Array = [] # {kind, variant, origin: Vector3, buf: PackedFloat32Array, n: int, cap: PackedVector3Array, xf: Array}
	var shells: Array = [] # [Vector3, id]
	var steps: Array = []
	var step_i := 0

	func run() -> void:
		var t0 := Time.get_ticks_usec()
		var by: Dictionary = {}
		var i := 0
		var n := scatter.size()
		while i + 7 < n:
			var kind := int(scatter[i])
			var px: float = scatter[i + 1]
			var py: float = scatter[i + 2]
			var pz: float = scatter[i + 3]
			var yaw: float = scatter[i + 4]
			var sc: float = scatter[i + 5]
			var tint: float = scatter[i + 6]
			var idxr := int(scatter[i + 7])
			i += 8
			if not removed.is_empty() and removed.has("%d_%d_%d" % [cx, cz, idxr]):
				continue
			if city != null and city.contains(px, pz) and not city.allows_plant(px, pz):
				continue
			if kind == 54:
				if ring == 0:
					shells.append([Vector3(px, py, pz), "%d_%d_%d" % [cx, cz, idxr]])
				continue
			var vc: int = FloraMeshesScript.variant_count(kind)
			if vc <= 0:
				continue
			if kind >= 20 and kind <= 44 and not (kind >= 30 and kind <= 32) and kind != 44 and kind != 42 and _on_beach(px, py, pz):
				continue # the beach is clean sand: no tufts, shrubs or pebble heaps on it
			var is_tree := kind <= 10
			var is_rock := kind >= 30 and kind <= 33
			if ring != 0 and not is_tree and not (is_rock and kind != 33):
				continue # mid ring: trees (impostors) and big rocks only
			var variant: int = absi(hash(Vector3i(cx, cz, idxr))) % vc
			var tile_sz := 0.0
			if ring == 0:
				tile_sz = TILE_BIG if (is_tree or is_rock) else TILE_SMALL
			var tile := Vector2i.ZERO
			if tile_sz > 0.0:
				tile = Vector2i(floori((px - origin.x) / tile_sz), floori((pz - origin.z) / tile_sz))
			var gk := Vector4i(kind, variant, tile.x, tile.y)
			var grp: Dictionary = by.get(gk, {})
			if grp.is_empty():
				var to := origin
				if tile_sz > 0.0:
					to = origin + Vector3((float(tile.x) + 0.5) * tile_sz, 0.0, (float(tile.y) + 0.5) * tile_sz)
				to.y = py
				grp = {"kind": kind, "variant": variant, "origin": to, "buf": PackedFloat32Array(), "n": 0, "cap": PackedVector3Array(), "xf": []}
				by[gk] = grp
			var sink := 0.15 if is_rock else 0.0
			var o: Vector3 = grp.origin
			var local := Vector3(px - o.x, py - sink - o.y, pz - o.z)
			var s := maxf(sc, 0.05)
			var cy := cos(yaw) * s
			var sy := sin(yaw) * s
			# MultiMesh buffer: 3x4 row-major transform, then 4 custom floats
			var buf: PackedFloat32Array = grp.buf
			buf.append_array([cy, 0.0, sy, local.x, 0.0, s, 0.0, local.y, -sy, 0.0, cy, local.z, tint, tint, tint, 1.0])
			grp.buf = buf
			grp.n = int(grp.n) + 1
			if ring == 0:
				if is_rock:
					(grp.xf as Array).append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), local))
				else:
					var cap: PackedVector3Array = grp.cap
					cap.append(local)
					grp.cap = cap
		groups = by.values()
		usec = Time.get_ticks_usec() - t0


func setup(g, t, s) -> WorldFlora:
	game = g
	terrain = t
	state = s
	name = "World flora"
	flora_meshes = FloraMeshesScript.new().setup(g, g.mountains)
	flora_meshes.prepare() # materials: main thread
	_lib_task = WorkerThreadPool.add_task(_build_library_task, false, "world flora library")
	return self


func _build_library_task() -> void:
	var t0 := Time.get_ticks_usec()
	flora_meshes.build()
	stats.library_usec = Time.get_ticks_usec() - t0


# Blocking fallback (tools/tests): finishes the library on this thread.
func _ensure_library() -> void:
	if _lib_ready:
		return
	if _lib_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_lib_task)
		_lib_task = -1
	_lib = flora_meshes.library()
	_lib_ready = true
	_queue_impostors()


func _poll_library() -> void:
	if _lib_ready or _lib_task < 0:
		return
	if not WorkerThreadPool.is_task_completed(_lib_task):
		return
	WorkerThreadPool.wait_for_task_completion(_lib_task)
	_lib_task = -1
	_lib = flora_meshes.library()
	_lib_ready = true
	_queue_impostors()


func _queue_impostors() -> void:
	impostors = ImpostorsScript.new().setup(game)
	for kind in range(KIND_TREE_MIN, KIND_TREE_MAX + 1):
		var arr: Array = _lib.get(kind, [])
		for v in arr.size():
			var e: Dictionary = arr[v]
			var src: Mesh = e.get("lod0")
			if src != null:
				impostors.queue(src, "%d_%d" % [kind, v])


func _step_impostors() -> void:
	if _imp_done or impostors == null:
		return
	if not impostors.step():
		return
	_imp_done = true
	for kind in range(KIND_TREE_MIN, KIND_TREE_MAX + 1):
		var arr: Array = _lib.get(kind, [])
		for v in arr.size():
			(arr[v] as Dictionary)["lod2"] = impostors.cross_for("%d_%d" % [kind, v])
	for fb: Array in _fallbacks:
		var holder: MultiMeshInstance3D = (fb[0] as WeakRef).get_ref()
		if holder == null or not is_instance_valid(holder):
			continue
		var cross: Mesh = impostors.cross_for("%d_%d" % [int(fb[1]), int(fb[2])])
		if cross != null:
			holder.multimesh.mesh = cross
	_fallbacks.clear()


func _exit_tree() -> void:
	if _lib_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_lib_task)
		_lib_task = -1
	for job: CellJob in _jobs:
		if job.task >= 0:
			WorkerThreadPool.wait_for_task_completion(job.task)
			job.task = -1
	_jobs.clear()
	for gj: GrassJob in _grass_jobs:
		WorkerThreadPool.wait_for_task_completion(gj.task)
	_grass_jobs.clear()
	if impostors != null:
		impostors.free_viewports()


# ============================================================ WorldStreamer builder contract

# Cheap on the main thread: copies the scatter into a CellJob and hands it
# to a worker. The nodes appear over the next frames (_attach_jobs).
# Areas kept free of world flora (the archery range, the paintball field):
# each an oriented rectangle {c: Vector2, fwd: Vector2 (unit), half: Vector2
# (along fwd, across)}. keep_clear() adds one; cells built afterwards skip
# every tree, shrub or rock standing in it (cells already built are rebuilt).
var clear_zones: Array = []


func keep_clear(c: Vector2, fwd: Vector2, half: Vector2) -> void:
	clear_zones.append({"c": c, "fwd": fwd.normalized(), "half": half})
	stats["clear_zones"] = clear_zones.size()


func in_clear_zone(x: float, z: float) -> bool:
	for zn: Dictionary in clear_zones:
		var d := Vector2(x, z) - (zn.c as Vector2)
		var f: Vector2 = zn.fwd
		if absf(d.dot(f)) <= float(zn.half.x) and absf(d.dot(Vector2(-f.y, f.x))) <= float(zn.half.y):
			return true
	return false


# W4 fix (15/11/2026): no world tree, shrub or rock stands on the outer
# roads either. The transit roads cross the streamed cells and nothing here
# knew about them, so trees grew out of the asphalt between the village and
# the city. Same margin as the village flora: 1 m past the road's own width.
func _without_roads(scatter: PackedFloat32Array) -> PackedFloat32Array:
	var tr = game.get("transit") if game != null else null
	if tr == null or not tr.ok:
		return scatter
	var out := PackedFloat32Array()
	var i := 0
	while i + 7 < scatter.size():
		if not tr.on_road(scatter[i + 1], scatter[i + 3], 1.0):
			out.append_array(scatter.slice(i, i + 8))
		i += 8
	return out


# The scatter records (8 floats: kind, x, y, z, yaw, scale, tint, id) outside the clear zones.
func _without_cleared(scatter: PackedFloat32Array) -> PackedFloat32Array:
	if clear_zones.is_empty():
		return scatter
	var out := PackedFloat32Array()
	var i := 0
	while i + 7 < scatter.size():
		if not in_clear_zone(scatter[i + 1], scatter[i + 3]):
			out.append_array(scatter.slice(i, i + 8))
		i += 8
	return out


func build(key: Vector2i, ring: int, node: Node3D, data: Dictionary, state_delta: Dictionary) -> void:
	if terrain == null:
		return
	if city_plan == null and _city_pending(key):
		_deferred.append([key, ring, node, data, state_delta])
		return
	var job := CellJob.new()
	job.key = key
	job.ring = ring
	job.node = node
	job.city = city_plan
	job.mask = data.get("mask", PackedByteArray())
	job.mask_origin = terrain.cell_origin(key)
	job.mask_n = terrain.n
	job.scatter = data.get("scatter", PackedFloat32Array())
	job.scatter = _without_roads(job.scatter) # the outer roads stay clear of flora
	if city_plan != null and city_plan.trees_by_cell.has(key):
		# the city's street trees (CityPlan), standing on the drawn sidewalk
		var extra := PackedFloat32Array()
		var town = game.get("world_town")
		for ti: int in city_plan.trees_by_cell[key]:
			var tr: Array = city_plan.trees[ti]
			var ty: float = town.surface_height(float(tr[0]), float(tr[1])) if town != null else terrain.height(float(tr[0]), float(tr[1]))
			extra.append_array(PackedFloat32Array([float(tr[2]), float(tr[0]), ty, float(tr[1]), float(tr[4]), float(tr[3]), 0.5, 60000.0 + float(ti)]))
		job.scatter = job.scatter + extra
	job.scatter = _without_cleared(job.scatter)
	job.cx = int(data.get("cx", key.x))
	job.cz = int(data.get("cz", key.y))
	var centre: Vector2 = terrain.cell_centre(key)
	job.origin = Vector3(centre.x, 0.0, centre.y)
	for id in state_delta.get("removed", []):
		job.removed[String(id)] = true
	job.task = WorkerThreadPool.add_task(job.run, false, "flora cell %d,%d" % [key.x, key.y])
	_jobs.append(job)
	stats.jobs = int(stats.jobs) + 1


# A cell that overlaps the city waits for the plan (else trees would grow
# through the new houses).
func _city_pending(key: Vector2i) -> bool:
	var town = game.get("world_town") if game != null else null
	if town == null or town.plan_ready or town.plan == null:
		return false
	return town._city_cell(key)


func set_city_plan(p) -> void:
	city_plan = p
	var waiting := _deferred
	_deferred = []
	for w: Array in waiting:
		var node: Node3D = w[2]
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			build(w[0], w[1], node, w[3], w[4])
	# grass chunks already standing in the city get rebuilt without lawn
	for ck in _grass_chunks.keys():
		var n: Node3D = _grass_chunks[ck]
		if is_instance_valid(n) and p.rect.grow(12.0).has_point(Vector2(n.position.x, n.position.z)):
			n.queue_free()
			_grass_chunks.erase(ck)


func save(_key: Vector2i, _ring: int, _node: Node3D, _state) -> void:
	pass # scatter is read-only; removals are already written via mark_removed on pickup


# True while the library or any cell is still being built (tools wait on this).
func busy() -> bool:
	return not _jobs.is_empty() or not _lib_ready or not _deferred.is_empty()


func _owns_kind(kind: int) -> bool:
	return (kind >= KIND_TREE_MIN and kind <= KIND_TREE_MAX) \
		or (kind >= KIND_SHRUB_MIN and kind <= KIND_SHRUB_MAX) \
		or (kind >= KIND_ROCK_MIN and kind <= KIND_ROCK_MAX) \
		or (kind >= KIND_PLANT_MIN and kind <= KIND_PLANT_MAX)


func _variant_of(cx: int, cz: int, idx: int, count: int) -> int:
	var h: int = absi(hash(Vector3i(cx, cz, idx)))
	return h % count


# ------------------------------------------------------------ attaching (main thread, budgeted)

func _attach_jobs() -> void:
	if _jobs.is_empty() or not _lib_ready:
		return
	var t0 := Time.get_ticks_usec()
	var first := true
	while not _jobs.is_empty():
		var job: CellJob = _jobs[0]
		if not is_instance_valid(job.node) or job.node.is_queued_for_deletion():
			if job.task >= 0:
				WorkerThreadPool.wait_for_task_completion(job.task)
			_jobs.pop_front()
			continue
		if job.task >= 0:
			if not WorkerThreadPool.is_task_completed(job.task):
				break # keep order: the oldest (nearest-first) cell first
			WorkerThreadPool.wait_for_task_completion(job.task)
			job.task = -1
			stats.job_usec_max = maxi(int(stats.job_usec_max), job.usec)
			_plan_steps(job)
		while job.step_i < job.steps.size():
			if not first and Time.get_ticks_usec() - t0 >= ATTACH_USEC:
				stats.attach_usec_max = maxi(int(stats.attach_usec_max), Time.get_ticks_usec() - t0)
				return
			first = false
			var ts := Time.get_ticks_usec()
			_run_step(job, job.steps[job.step_i])
			var dt := Time.get_ticks_usec() - ts
			if dt > int(stats.get("step_usec_max", 0)):
				stats.step_usec_max = dt
				stats.step_max_kind = String(job.steps[job.step_i][0])
			job.step_i += 1
		_jobs.pop_front()
		stats.attached_cells = int(stats.attached_cells) + 1
	stats.attach_usec_max = maxi(int(stats.attach_usec_max), Time.get_ticks_usec() - t0)


func _ranges(kind: int) -> Array:
	if kind <= KIND_TREE_MAX:
		return RANGE_TREE
	if kind >= KIND_SHRUB_MIN and kind <= KIND_SHRUB_MAX:
		return RANGE_SHRUB
	if kind == 33:
		return RANGE_PEBBLE
	if kind >= KIND_ROCK_MIN and kind <= KIND_ROCK_MAX:
		return RANGE_ROCK
	return RANGE_PLANT


func _plan_steps(job: CellJob) -> void:
	job.steps = []
	for grp: Dictionary in job.groups:
		var kind: int = grp.kind
		var variants: Array = _lib.get(kind, [])
		if int(grp.variant) >= variants.size():
			continue
		var entry: Dictionary = variants[int(grp.variant)]
		if entry.is_empty():
			continue
		if job.ring != 0:
			job.steps.append(["mid", grp, entry])
			continue
		job.steps.append(["lod0", grp, entry])
		if entry.get("lod1") != null and entry.get("lod1") != entry.get("lod0"):
			job.steps.append(["lod1", grp, entry])
		var col := String(entry.get("collider", ""))
		var count := (grp.xf as Array).size() if col == "convex" else (grp.cap as PackedVector3Array).size()
		if col != "" and count > 0:
			job.steps.append(["body", grp, entry])
			var k := 0
			while k < count:
				job.steps.append(["cols", grp, entry, k, mini(k + COLLIDERS_PER_STEP, count)])
				k += COLLIDERS_PER_STEP
	for sh: Array in job.shells:
		job.steps.append(["shell", sh])


func _run_step(job: CellJob, st: Array) -> void:
	var what: String = st[0]
	if what == "shell":
		var sh: Array = st[1]
		_build_seashell(job.node, sh[0], String(sh[1]), job.key)
		return
	var grp: Dictionary = st[1]
	var entry: Dictionary = st[2]
	var kind: int = grp.kind
	var variant: int = grp.variant
	var rng: Array = _ranges(kind)
	match what:
		"lod0":
			var mm0 := _add_multimesh(job.node, grp, entry.get("lod0"), "flora_%d_%d_l0" % [kind, variant], entry.get("mat0"), true)
			if mm0 != null:
				mm0.visibility_range_end = rng[0]
				mm0.visibility_range_end_margin = 12.0
				if entry.get("lod1") != null and entry.get("lod1") != entry.get("lod0"):
					mm0.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		"lod1":
			var mm1 := _add_multimesh(job.node, grp, entry.get("lod1"), "flora_%d_%d_l1" % [kind, variant], entry.get("mat1"), false)
			if mm1 != null:
				mm1.visibility_range_begin = rng[1]
				mm1.visibility_range_begin_margin = 12.0
				mm1.visibility_range_end = rng[2]
				mm1.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		"mid":
			if kind <= KIND_TREE_MAX:
				var cross: Mesh = entry.get("lod2")
				if cross != null:
					_add_multimesh(job.node, grp, cross, "flora_%d_%d_imp" % [kind, variant], null, false)
				else:
					var mmf := _add_multimesh(job.node, grp, entry.get("lod1"), "flora_%d_%d_imp" % [kind, variant], null, false)
					if mmf != null and not _imp_done:
						_fallbacks.append([weakref(mmf), kind, variant])
			else:
				_add_multimesh(job.node, grp, entry.get("lod1"), "flora_%d_%d_far" % [kind, variant], entry.get("mat1"), false)
		"body":
			var body := StaticBody3D.new()
			body.name = "flora colliders %d_%d" % [kind, variant]
			body.position = grp.origin
			job.node.add_child(body)
			grp["_body"] = body
		"cols":
			var body2: StaticBody3D = grp.get("_body")
			if body2 == null or not is_instance_valid(body2):
				return
			var shape := _shape_for(entry)
			if shape == null:
				return
			var col := String(entry.get("collider", ""))
			var from: int = st[3]
			var to: int = st[4]
			if col == "capsule":
				var lift: float = float(entry.get("collider_h", 1.0)) * 0.5
				var cap: PackedVector3Array = grp.cap
				for k in range(from, to):
					var cs := CollisionShape3D.new()
					cs.shape = shape
					cs.position = cap[k] + Vector3(0.0, lift, 0.0)
					body2.add_child(cs)
			else:
				var xf: Array = grp.xf
				for k in range(from, to):
					var cs2 := CollisionShape3D.new()
					cs2.shape = shape
					cs2.transform = xf[k]
					body2.add_child(cs2)


func _shape_for(entry: Dictionary) -> Shape3D:
	var shape: Shape3D = entry.get("_shape")
	if shape != null:
		return shape
	if String(entry.get("collider", "")) == "capsule":
		var cap := CapsuleShape3D.new()
		cap.radius = maxf(entry.get("collider_r", 0.2), 0.05)
		cap.height = maxf(entry.get("collider_h", 1.0), maxf(cap.radius * 2.0, 0.2))
		shape = cap
	else:
		var pts: PackedVector3Array = entry.get("hull", PackedVector3Array())
		if pts.size() >= 4:
			var cv := ConvexPolygonShape3D.new()
			cv.points = pts
			shape = cv
	if shape != null:
		entry["_shape"] = shape
	return shape


func _add_multimesh(node: Node3D, grp: Dictionary, mesh: Mesh, label: String, mat_override: Material, shadow_on: bool) -> MultiMeshInstance3D:
	if mesh == null or mesh.get_surface_count() == 0 or not is_instance_valid(node):
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = int(grp.n)
	mm.buffer = grp.buf
	var holder := MultiMeshInstance3D.new()
	holder.name = label
	holder.multimesh = mm
	holder.position = grp.origin
	if mat_override != null:
		holder.material_override = mat_override
	if not shadow_on:
		holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(holder)
	return holder


# ------------------------------------------------------------ grass streaming (Step 3)
const GRASS_RADIUS := 60.0
const GRASS_FREE_RADIUS := 76.0
const GRASS_CHUNK := 12.0
const GRASS_CHUNKS_PER_FRAME := 2
const PICK_RANGE := 1.6

var _grass_root: Node3D
var _grass_chunks: Dictionary = {} # Vector2i -> Node3D
var _grass_pending: Array = []
var _grass_jobs: Array = [] # GrassJob
var _grass_material: ShaderMaterial
var _rice_material: ShaderMaterial
var _dune_material: ShaderMaterial
var _grass_clump: ArrayMesh
var _rice_card: ArrayMesh
var _grass_ready := false

var _shells: Dictionary = {} # id -> {area: Area3D, key: Vector2i}
var _shell_shape: SphereShape3D
var _shell_mesh: SphereMesh


# ------------------------------------------------------------ seashell pickup (Step 4)

func _build_seashell(node: Node3D, pos: Vector3, id: String, key: Vector2i) -> void:
	var area := Area3D.new()
	area.name = "seashell_%s" % id
	area.position = pos + Vector3(0.0, 0.08, 0.0)
	area.collision_layer = 0
	area.collision_mask = 1 # the player CharacterBody3D uses the default layer (1)
	if _shell_shape == null:
		_shell_shape = SphereShape3D.new()
		_shell_shape.radius = PICK_RANGE
		var shell := SphereMesh.new()
		shell.radius = 0.06
		shell.height = 0.09
		shell.radial_segments = 8
		shell.rings = 4
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.92, 0.86, 0.74)
		mat.roughness = 0.5
		shell.material = mat
		_shell_mesh = shell
	var cs := CollisionShape3D.new()
	cs.shape = _shell_shape
	area.add_child(cs)
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.mesh = _shell_mesh
	area.add_child(mesh_inst)
	node.add_child(area)
	area.body_entered.connect(_on_shell_body.bind(id, true))
	area.body_exited.connect(_on_shell_body.bind(id, false))
	_shells[id] = {"area": area, "key": key}


func _on_shell_body(body: Node3D, id: String, entering: bool) -> void:
	if game == null or body != game.player:
		return
	if not entering:
		return
	# Immediate pickup on touch keeps the Area3D contract simple (brief: "an
	# Area3D pickup... On interact: add the item, mark_removed, free it").
	_take_shell(id)


func _take_shell(id: String) -> void:
	var rec: Dictionary = _shells.get(id, {})
	if rec.is_empty():
		return
	_shells.erase(id)
	var area: Area3D = rec.area
	var key: Vector2i = rec.key
	if game != null:
		game.give_item("vo_so", 1, true)
	if state != null:
		state.mark_removed(key, id)
	if is_instance_valid(area):
		area.queue_free()


# ============================================================ grass streaming (Step 3)

func _ready() -> void:
	set_process(true)


func _ensure_grass() -> void:
	if _grass_ready:
		return
	_grass_ready = true
	_grass_root = Node3D.new()
	_grass_root.name = "World grass"
	add_child(_grass_root)
	_grass_clump = _build_grass_clump()
	_rice_card = _build_rice_card()
	_grass_material = ShaderMaterial.new()
	_grass_material.shader = load("res://shaders/realism_grass.gdshader")
	_grass_material.set_shader_parameter("noise_tex", load("res://assets/textures/noise_rgba.png"))
	_rice_material = ShaderMaterial.new()
	_rice_material.shader = load("res://shaders/realism_grass.gdshader")
	_rice_material.set_shader_parameter("noise_tex", load("res://assets/textures/noise_rgba.png"))
	_dune_material = ShaderMaterial.new()
	_dune_material.shader = load("res://shaders/realism_grass.gdshader")
	_dune_material.set_shader_parameter("noise_tex", load("res://assets/textures/noise_rgba.png"))


func _build_grass_clump() -> ArrayMesh:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 907
	for b in 10:
		var a := rng.randf() * TAU
		var r := rng.randf() * 0.09
		var root := Vector3(cos(a) * r, 0.0, sin(a) * r)
		var height := rng.randf_range(0.12, 0.32)
		var width := rng.randf_range(0.012, 0.022)
		var lean_dir := Vector3(cos(a + rng.randf_range(-0.6, 0.6)), 0.0, sin(a + rng.randf_range(-0.6, 0.6)))
		var lean := rng.randf_range(0.05, 0.2)
		var face := rng.randf() * TAU
		var side := Vector3(cos(face), 0.0, sin(face))
		var tint := rng.randf()
		var stiff := rng.randf()
		var base := pos.size()
		var segs := 3
		for s in segs + 1:
			var t := float(s) / float(segs)
			var centre := root + Vector3(0.0, t * height, 0.0) + lean_dir * lean * t * t
			var w := width * (1.0 - t * 0.9)
			var n := side.cross(Vector3.UP + lean_dir * lean).normalized()
			for k in [-1.0, 1.0]:
				pos.append(centre + side * w * k)
				nrm.append(n)
				col.append(Color(t, tint, stiff))
		for s in segs:
			var i0 := base + s * 2
			idx.append_array([i0, i0 + 1, i0 + 2, i0 + 1, i0 + 3, i0 + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_rice_card() -> ArrayMesh:
	# A dense little paddy tuft: taller and narrower than the lawn clump.
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1103
	for b in 7:
		var a := rng.randf() * TAU
		var root := Vector3(cos(a) * 0.05, 0.0, sin(a) * 0.05)
		var height := rng.randf_range(0.3, 0.46)
		var width := 0.01
		var lean_dir := Vector3(cos(a), 0.0, sin(a))
		var side := lean_dir.cross(Vector3.UP).normalized()
		var base := pos.size()
		for s in 3:
			var t := float(s) / 2.0
			var centre := root + Vector3(0.0, t * height, 0.0) + lean_dir * 0.08 * t * t
			var w := width * (1.0 - t * 0.8)
			for k in [-1.0, 1.0]:
				pos.append(centre + side * w * k)
				nrm.append(Vector3.UP)
				col.append(Color(t, 0.7, 0.5))
		for s in 2:
			var i0 := base + s * 2
			idx.append_array([i0, i0 + 1, i0 + 2, i0 + 1, i0 + 3, i0 + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


var _grass_accum := 0.0

func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_poll_library()
	_step_impostors()
	_attach_jobs()
	_poll_grass()
	_process_rest(delta)
	stats.process_usec_max = maxi(int(stats.get("process_usec_max", 0)), Time.get_ticks_usec() - t0)


func _process_rest(delta: float) -> void:
	if terrain == null or game == null or game.player == null:
		return
	if Input.is_action_just_pressed("act_pickup") and not _shells.is_empty():
		var pp: Vector3 = game.player.global_position
		for id in _shells.keys():
			var area = _shells[id].area # not typed: a freed Area3D cannot be assigned to a typed variable
			if is_instance_valid(area) and area.global_position.distance_to(pp) <= PICK_RANGE + 0.5:
				_take_shell(id)
				break
	_grass_accum += delta
	if _grass_accum < 0.35:
		return
	_grass_accum = 0.0
	_ensure_grass()
	var tg := Time.get_ticks_usec()
	_update_grass_chunks()
	stats.grass_usec_max = maxi(int(stats.get("grass_usec_max", 0)), Time.get_ticks_usec() - tg)


func _update_grass_chunks() -> void:
	var p: Vector3 = game.player.global_position
	if not terrain.covers(p.x, p.z):
		return
	var c0 := Vector2i(floori((p.x - GRASS_RADIUS) / GRASS_CHUNK), floori((p.z - GRASS_RADIUS) / GRASS_CHUNK))
	var c1 := Vector2i(floori((p.x + GRASS_RADIUS) / GRASS_CHUNK), floori((p.z + GRASS_RADIUS) / GRASS_CHUNK))
	var wanted: Dictionary = {}
	var built_this_frame := 0
	for cx in range(c0.x, c1.x + 1):
		for cz in range(c0.y, c1.y + 1):
			var ck := Vector2i(cx, cz)
			var cx_m := (float(cx) + 0.5) * GRASS_CHUNK
			var cz_m := (float(cz) + 0.5) * GRASS_CHUNK
			if Vector2(cx_m - p.x, cz_m - p.z).length() > GRASS_RADIUS:
				continue
			wanted[ck] = true
			if _grass_chunks.has(ck) or built_this_frame >= GRASS_CHUNKS_PER_FRAME:
				continue
			_build_grass_chunk(ck)
			built_this_frame += 1
	for ck in _grass_chunks.keys():
		var cx_m := (float(ck.x) + 0.5) * GRASS_CHUNK
		var cz_m := (float(ck.y) + 0.5) * GRASS_CHUNK
		if Vector2(cx_m - p.x, cz_m - p.z).length() > GRASS_FREE_RADIUS:
			var n: Node3D = _grass_chunks[ck]
			if is_instance_valid(n):
				n.queue_free()
			_grass_chunks.erase(ck)


func _build_grass_chunk(ck: Vector2i) -> void:
	# Fix round 1: the 480-sample mask/height scan runs on a worker (it was
	# ~5 ms per chunk on the main thread). The worker only reads copies of
	# the cached cell arrays (or the overview) captured here.
	var job := GrassJob.new()
	job.ck = ck
	job.origin = Vector2(float(ck.x) * GRASS_CHUNK, float(ck.y) * GRASS_CHUNK)
	job.x0 = terrain.x0
	job.z0 = terrain.z0
	job.cell = terrain.cell
	job.cells = terrain.cells
	job.n = terrain.n
	job.core = terrain.core
	job.city = city_plan
	job.ov_n = terrain.ov_n
	job.ov_x0 = terrain.ov_x0
	job.ov_z0 = terrain.ov_z0
	job.ov_step = terrain.ov_step
	job.ov_heights = terrain.ov_heights
	job.ov_mask = terrain.ov_mask
	for corner: Vector2 in [Vector2(0, 0), Vector2(GRASS_CHUNK, 0), Vector2(0, GRASS_CHUNK), Vector2(GRASS_CHUNK, GRASS_CHUNK)]:
		var key: Vector2i = terrain.cell_of(job.origin.x + corner.x, job.origin.y + corner.y)
		if job.cell_arrays.has(key) or not terrain._cache.has(key):
			continue
		var d: Dictionary = terrain._cache[key]
		job.cell_arrays[key] = [d.heights, d.mask]
	var holder := Node3D.new()
	holder.name = "grass %d,%d" % [ck.x, ck.y]
	holder.position = Vector3(job.origin.x + GRASS_CHUNK * 0.5, 0.0, job.origin.y + GRASS_CHUNK * 0.5)
	_grass_root.add_child(holder)
	job.holder = holder
	_grass_chunks[ck] = holder
	job.task = WorkerThreadPool.add_task(job.run, false, "grass chunk")
	_grass_jobs.append(job)


func _poll_grass() -> void:
	var i := 0
	while i < _grass_jobs.size():
		var job: GrassJob = _grass_jobs[i]
		if not WorkerThreadPool.is_task_completed(job.task):
			i += 1
			continue
		WorkerThreadPool.wait_for_task_completion(job.task)
		_grass_jobs.remove_at(i)
		if not is_instance_valid(job.holder):
			continue
		if job.lawn_n > 0:
			_grass_multimesh(job.holder, _grass_clump, job.lawn, job.lawn_n, _grass_material)
		if job.rice_n > 0:
			_grass_multimesh(job.holder, _rice_card, job.rice, job.rice_n, _rice_material)
		if job.dune_n > 0:
			_grass_multimesh(job.holder, _grass_clump, job.dune, job.dune_n, _dune_material)


func _grass_multimesh(holder: Node3D, mesh: ArrayMesh, buf: PackedFloat32Array, count: int, mat: Material) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	mm.buffer = buf
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(mi)


class GrassJob extends RefCounted:
	var ck: Vector2i
	var origin: Vector2
	var holder: Node3D
	var task := -1
	var x0: float
	var z0: float
	var cell: float
	var cells: int
	var n: int
	var core: Rect2
	var city = null # CityPlan: the built-up area is paved, no lawn
	var ov_n: int
	var ov_x0: float
	var ov_z0: float
	var ov_step: float
	var ov_heights: PackedFloat32Array
	var ov_mask: PackedByteArray
	var cell_arrays: Dictionary = {} # Vector2i -> [heights, mask]
	var lawn := PackedFloat32Array()
	var rice := PackedFloat32Array()
	var dune := PackedFloat32Array()
	var lawn_n := 0
	var rice_n := 0
	var dune_n := 0

	func run() -> void:
		var spacing := 0.55
		var chunk := 12.0
		var steps := int(chunk / spacing)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(ck)
		var hx := origin.x + chunk * 0.5
		var hz := origin.y + chunk * 0.5
		for ix in steps:
			for iz in steps:
				var x := origin.x + (float(ix) + rng.randf()) * spacing
				var z := origin.y + (float(iz) + rng.randf()) * spacing
				var yaw := 0.0
				if x < x0 or z < z0 or x > x0 + cell * cells or z > z0 + cell * cells:
					continue
				if x >= core.position.x and z >= core.position.y and x <= core.end.x and z <= core.end.y:
					continue
				if city != null and city.contains(x, z):
					continue
				var key := Vector2i(clampi(floori((x - x0) / cell), 0, cells - 1), clampi(floori((z - z0) / cell), 0, cells - 1))
				var grass_w := 0
				var rock_w := 0
				var sand_w := 0
				var paddy_w := 0
				var asphalt_w := 0
				var dirt_road_w := 0
				var h := 0.0
				if cell_arrays.has(key):
					var arrs: Array = cell_arrays[key]
					var hs: PackedFloat32Array = arrs[0]
					var mk: PackedByteArray = arrs[1]
					var ox := x0 + float(key.x) * cell
					var oz := z0 + float(key.y) * cell
					var i := clampi(int(round(x - ox)), 0, n - 1)
					var j := clampi(int(round(z - oz)), 0, n - 1)
					var k := (j * n + i) * 8
					grass_w = mk[k]
					rock_w = mk[k + 2]
					sand_w = mk[k + 3]
					paddy_w = mk[k + 5]
					asphalt_w = mk[k + 6]
					dirt_road_w = mk[k + 7]
					h = WorldTerrainScript.tri_height(hs, n, x - ox, z - oz)
				else:
					var oi := clampi(int(round((x - ov_x0) / ov_step)), 0, ov_n - 1)
					var oj := clampi(int(round((z - ov_z0) / ov_step)), 0, ov_n - 1)
					var ok4 := (oj * ov_n + oi) * 4
					grass_w = ov_mask[ok4]
					rock_w = ov_mask[ok4 + 1]
					sand_w = ov_mask[ok4 + 2]
					asphalt_w = ov_mask[ok4 + 3]
					h = WorldTerrainScript.tri_height(ov_heights, ov_n, (x - ov_x0) / ov_step, (z - ov_z0) / ov_step)
				if rock_w > 90 or asphalt_w > 60 or dirt_road_w > 90:
					continue
				# the beach is clean sand and the sea floor bare: no lawn, no
				# dune tufts on sand or anywhere near/below the waterline
				if sand_w > 40 or (h < 0.2 and paddy_w < 50):
					continue
				yaw = rng.randf() * TAU
				var c := cos(yaw)
				var s := sin(yaw)
				var row := [c, 0.0, s, x - hx, 0.0, 1.0, 0.0, h, -s, 0.0, c, z - hz]
				if paddy_w > 110:
					rice.append_array(row)
					rice_n += 1
				elif grass_w > 90 and rng.randf() < 0.85:
					lawn.append_array(row)
					lawn_n += 1
