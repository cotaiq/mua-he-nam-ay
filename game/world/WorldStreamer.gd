extends Node3D
# Streams the outer world's cells around the player (Outer World phase 1).
#
# Rings, by distance from a cell's centre to the player (or to where the
# player will be in PREFETCH_S seconds, whichever is nearer):
#   near (0): <= NEAR_IN, kept until > NEAR_OUT. 1 m / 2 m mesh + collider.
#   mid  (1): <= MID_IN,  kept until > MID_OUT.  4 m mesh, no collider.
#   far:     always, one 17 x 17 overview mesh per cell, hidden while that
#            cell's near or mid ground is showing.
# Cells entirely inside the core zone are never built; partial ones leave the
# core out (WorldCell).
#
# Background: each cell is one WorldCell job on WorkerThreadPool (at most
# MAX_JOBS running, nearest first). The main thread attaches a finished cell
# in stages, one stage per cell per frame, within BUDGET_USEC per frame:
#   near: collider -> ground -> builder 0 -> builder 1 ... -> cell_built
#   mid:            ground -> builder 0 -> ... -> cell_built
# A ring change keeps the old node until the new ground is up, then frees it.
#
# Freeing: a cell no longer wanted waits FREE_GRACE_MS (a re-request in that
# time cancels the free and reuses the node), then cell_freeing is emitted,
# every builder that built it gets save(), and only then queue_free().
#
# Builders (register_builder): any Object with
#   build(key: Vector2i, ring: int, node: Node3D, data: Dictionary, state_delta: Dictionary) -> void
#   save(key: Vector2i, ring: int, node: Node3D, state) -> void   (optional;
#       may run more than once: SaveGame calls flush_state() on every save)
# `node` has an identity transform (children go in world coordinates) and is
# freed with the cell. `data` is WorldTerrain.cell_data(key); state_delta is
# WorldState.delta(key).

signal cell_built(key: Vector2i, ring: int, node: Node3D) # ring: 0 near, 1 mid
signal cell_freeing(key: Vector2i, ring: int, node: Node3D) # before queue_free; builders write WorldState here

const WorldCell = preload("res://game/world/WorldCell.gd")
const Mountains = preload("res://RealismMountains.gd")

const NEAR_IN := 420.0
const NEAR_OUT := 560.0
const MID_IN := 1100.0
const MID_OUT := 1300.0
const PREFETCH_S := 3.0
const MAX_JOBS := 2
const MAX_NEAR := 25
const MAX_MID := 90
const BUDGET_USEC := 2000
const FREE_GRACE_MS := 1500
const EVAL_MS := 100
const FAR_PER_FRAME := 32
const SHADER_PATH := "res://shaders/world_terrain.gdshader"
const ARRAYS_DIR := "res://assets/world/"
const NEAR_LOD_RANGES := [[0.0, 220.0], [205.0, 0.0]] # 1 m, 2 m

var game
var terrain # WorldTerrain
var state # WorldState
var builders: Array = []
var uses_shader := false
var base_material: Material # ShaderMaterial template (per-cell duplicates) or the vertex-colour fallback
var far_material: StandardMaterial3D
var far_root: Node3D
var far_meshes := {} # Vector2i -> MeshInstance3D
var live: Array[Dictionary] = [{}, {}] # ring -> {Vector2i: Rec}
var stats := {"built": 0, "freed": 0, "cancelled": 0, "job_usec_max": 0}

var _jobs: Array = [] # Rec with a running task (incl. cancelled ones)
var _attach: Array = [] # Rec whose job finished, still attaching
var _queue: Array = [] # [[dist, key, ring]] wanted but not live, nearest first
var _want := {} # Vector2i -> ring
var _last_eval := -100000
var _has_updated := false # true once update() has run at least once
var _far_job = null
var _far_task := -1
var _far_items: Array = []


class Rec:
	var key := Vector2i.ZERO
	var ring := 0
	var job = null # WorldCell
	var task := -1
	var stage := -1 # -1 loading, then attach stages
	var node: Node3D = null
	var ground: Array = [] # MeshInstance3D
	var material: Material = null
	var collider_ready := false
	var ground_ready := false
	var ground_hidden := false
	var built := false
	var builders_done := 0
	var free_at := -1 # msec; -1 = wanted
	var last_wanted := 0
	var cancelled := false


func setup(g, t, s) -> void:
	game = g
	terrain = t
	state = s
	name = "WorldStreamer"
	far_material = StandardMaterial3D.new()
	far_material.vertex_color_use_as_albedo = true
	far_material.vertex_color_is_srgb = true
	far_material.roughness = 0.95
	if ResourceLoader.exists(SHADER_PATH):
		var sh: Resource = load(SHADER_PATH)
		if sh is Shader:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("cell_size", float(terrain.cell))
			for pair: Array in [["terrain_albedo", "terrain_albedo.res"], ["terrain_normal", "terrain_normal.res"], ["terrain_orm", "terrain_orm.res"]]:
				var p := ARRAYS_DIR.path_join(str(pair[1]))
				if ResourceLoader.exists(p):
					sm.set_shader_parameter(str(pair[0]), load(p))
			base_material = sm
			uses_shader = true
	if base_material == null:
		base_material = far_material # colour-by-mask vertex colours
	far_root = Node3D.new()
	far_root.name = "Far"
	add_child(far_root)
	_far_job = WorldCell.new()
	_far_job.setup(terrain, Vector2i.ZERO, 2, true)
	_far_task = WorkerThreadPool.add_task(_far_job.run, false, "world far")


func register_builder(b: Object) -> void:
	if b != null and not b in builders:
		# A builder registered after update() has already run never gets to
		# build the cells that came in before it (see the docstring above);
		# callers must register every builder up front. Debug builds catch a
		# late registration here instead of silently dropping cell content.
		assert(not _has_updated, "WorldStreamer.register_builder called after update() has run; this builder will miss any cell already attached")
		builders.append(b)


func is_ready_at(x: float, z: float) -> bool:
	if terrain == null or not terrain.ok or not terrain.covers(x, z):
		return true
	var rec: Rec = live[0].get(terrain.cell_of(x, z), null)
	return rec != null and rec.collider_ready


# The live node of a cell's ring, or null.
func cell_node(key: Vector2i, ring: int) -> Node3D:
	var rec: Rec = live[ring].get(key, null)
	return rec.node if rec != null else null


func update(player_pos: Vector3, velocity: Vector3) -> void:
	if terrain == null or not terrain.ok:
		return
	_has_updated = true
	var t0 := Time.get_ticks_usec()
	var now := Time.get_ticks_msec()
	_poll_jobs()
	if now - _last_eval >= EVAL_MS:
		_last_eval = now
		_evaluate(player_pos, velocity, now)
	_dispatch(now)
	_far_step(t0)
	_free_step(t0, now)
	_attach_step(t0)


# ------------------------------------------------------------ wanting

func _evaluate(pos: Vector3, vel: Vector3, now: int) -> void:
	var p := Vector2(pos.x, pos.z)
	var q := p + Vector2(vel.x, vel.z) * PREFETCH_S
	var near_c: Array = []
	var mid_c: Array = []
	for cz in int(terrain.cells):
		for cx in int(terrain.cells):
			var key := Vector2i(cx, cz)
			if terrain.cell_in_core(key):
				continue
			var c: Vector2 = terrain.cell_centre(key)
			var d := minf(c.distance_to(p), c.distance_to(q))
			var prev: int = _want.get(key, -1)
			if d <= NEAR_IN or (prev == 0 and d <= NEAR_OUT):
				near_c.append([d, key])
			elif d <= MID_IN or (prev >= 0 and d <= MID_OUT):
				mid_c.append([d, key])
	near_c.sort_custom(_by_dist)
	while near_c.size() > MAX_NEAR:
		mid_c.append(near_c.pop_back()) # over budget: the farthest near ones drop to mid
	mid_c.sort_custom(_by_dist)
	if mid_c.size() > MAX_MID:
		mid_c.resize(MAX_MID)
	var want := {}
	_queue.clear()
	for e: Array in near_c:
		want[e[1]] = 0
		if not live[0].has(e[1]):
			_queue.append([e[0], e[1], 0])
	for e: Array in mid_c:
		want[e[1]] = 1
		if not live[1].has(e[1]):
			_queue.append([e[0], e[1], 1])
	_queue.sort_custom(_by_ring_dist)
	_want = want
	# reconcile the live cells
	for ring in 2:
		for key: Vector2i in live[ring].keys():
			var rec: Rec = live[ring][key]
			var w: int = want.get(key, -1)
			if w == ring:
				rec.free_at = -1
				rec.last_wanted = now
				if rec.ground_hidden:
					_show_ground(rec, true)
			elif w == -1:
				if rec.free_at < 0:
					rec.free_at = now + FREE_GRACE_MS
			else:
				# wanted in the other ring: stays until that one's ground is up
				var other: Rec = live[w].get(key, null)
				if other != null and other.ground_ready:
					if rec.free_at < 0:
						rec.free_at = now
				else:
					rec.free_at = -1
					if rec.ground_hidden:
						_show_ground(rec, true)
	# budget (LRU): drop the longest-unwanted pending cells right away
	for ring in 2:
		var cap := MAX_NEAR if ring == 0 else MAX_MID
		while live[ring].size() > cap:
			var oldest: Rec = null
			for rec: Rec in live[ring].values():
				if rec.free_at >= 0 and (oldest == null or rec.last_wanted < oldest.last_wanted):
					oldest = rec
			if oldest == null:
				break
			_free_rec(oldest)


static func _by_dist(a: Array, b: Array) -> bool:
	return float(a[0]) < float(b[0])


static func _by_ring_dist(a: Array, b: Array) -> bool:
	if int(a[2]) != int(b[2]):
		return int(a[2]) < int(b[2])
	return float(a[0]) < float(b[0])


func _dispatch(now: int) -> void:
	while _jobs.size() < MAX_JOBS and not _queue.is_empty():
		var e: Array = _queue.pop_front()
		var key: Vector2i = e[1]
		var ring: int = e[2]
		if live[ring].has(key) or int(_want.get(key, -1)) != ring:
			continue
		var rec := Rec.new()
		rec.key = key
		rec.ring = ring
		rec.last_wanted = now
		var job = WorldCell.new()
		job.setup(terrain, key, ring, not uses_shader)
		rec.job = job
		rec.task = WorkerThreadPool.add_task(job.run, false, "world cell %d,%d" % [key.x, key.y])
		live[ring][key] = rec
		terrain.pin(key, true)
		_jobs.append(rec)


func _poll_jobs() -> void:
	var i := 0
	while i < _jobs.size():
		var rec: Rec = _jobs[i]
		if not WorkerThreadPool.is_task_completed(rec.task):
			i += 1
			continue
		WorkerThreadPool.wait_for_task_completion(rec.task)
		rec.task = -1
		_jobs.remove_at(i)
		if rec.cancelled:
			rec.job = null
			continue
		stats.job_usec_max = maxi(int(stats.job_usec_max), int(rec.job.usec))
		var d: Dictionary = rec.job.data
		if not d.is_empty():
			terrain.put_cell(rec.key, d)
		rec.stage = 0
		if rec.ring == 0:
			_attach.push_front(rec) # near cells (colliders) first
		else:
			_attach.append(rec)


# ------------------------------------------------------------ attaching

func _attach_step(t0: int) -> void:
	var i := 0
	var first := true
	while i < _attach.size():
		if not first and Time.get_ticks_usec() - t0 >= BUDGET_USEC:
			return
		first = false
		var rec: Rec = _attach[i]
		if _advance(rec, t0):
			_attach.remove_at(i)
		else:
			i += 1


# One stage of a finished cell. True when the cell is complete. The ground
# stage may span frames (its meshes are made here, on the main thread).
func _advance(rec: Rec, t0: int) -> bool:
	if rec.node == null:
		rec.node = Node3D.new()
		rec.node.name = "Cell %d,%d %s" % [rec.key.x, rec.key.y, "near" if rec.ring == 0 else "mid"]
		add_child(rec.node)
	var job = rec.job
	var ground_stage := 1 if rec.ring == 0 else 0
	if rec.ring == 0 and rec.stage == 0:
		var col: PackedFloat32Array = job.collider if job != null else PackedFloat32Array()
		if not col.is_empty():
			var body := StaticBody3D.new()
			body.name = "Ground body"
			body.collision_layer = 1 | Mountains.TERRAIN_LAYER
			var cs := CollisionShape3D.new()
			var hm := HeightMapShape3D.new()
			var gn := int(terrain.n)
			hm.map_width = gn
			hm.map_depth = gn
			hm.map_data = col
			cs.shape = hm
			cs.position = job.collider_pos
			body.add_child(cs)
			rec.node.add_child(body)
		rec.collider_ready = true
	elif rec.stage == ground_stage:
		if job != null and not _attach_ground(rec, job, t0):
			return false # more ground meshes next frame
		rec.ground_ready = true
		_refresh_far(rec.key)
		# a ring change: the other ring's node goes now
		var other: Rec = live[1 - rec.ring].get(rec.key, null)
		if other != null and int(_want.get(rec.key, -1)) == rec.ring:
			_show_ground(other, false)
			other.free_at = Time.get_ticks_msec()
	else:
		var b := rec.stage - ground_stage - 1
		if b >= 0 and b < builders.size():
			var builder: Object = builders[b]
			if builder != null and builder.has_method("build"):
				builder.build(rec.key, rec.ring, rec.node, terrain.cell_data(rec.key), state.delta(rec.key) if state != null else {})
			rec.builders_done = b + 1
	rec.stage += 1
	if rec.stage > ground_stage + builders.size():
		rec.built = true
		rec.job = null # meshes live on in the nodes, the data in the terrain cache
		stats.built = int(stats.built) + 1
		cell_built.emit(rec.key, rec.ring, rec.node)
		return true
	return false


# Makes the cell's ground meshes (hidden) within the frame budget, at least
# one per call; true once all are in, and then shows them together.
func _attach_ground(rec: Rec, job, t0: int) -> bool:
	if rec.material == null:
		rec.material = base_material
		if uses_shader:
			var sm: ShaderMaterial = base_material.duplicate()
			sm.set_shader_parameter("mask_a", ImageTexture.create_from_image(job.mask_a))
			sm.set_shader_parameter("mask_b", ImageTexture.create_from_image(job.mask_b))
			sm.set_shader_parameter("shore_tex", ImageTexture.create_from_image(job.shore_img))
			sm.set_shader_parameter("cell_origin", terrain.cell_origin(rec.key))
			sm.set_shader_parameter("cell_size", float(terrain.cell))
			rec.material = sm
	var meshes: Array = job.meshes
	var made := 0
	while rec.ground.size() < meshes.size():
		if made > 0 and Time.get_ticks_usec() - t0 >= BUDGET_USEC:
			return false
		var m: Dictionary = meshes[rec.ground.size()]
		var mi := MeshInstance3D.new()
		var lod: int = m.lod
		mi.name = "Ground L%d" % lod if lod >= 0 else "Ground"
		mi.mesh = WorldCell.make_mesh(m.arrays)
		mi.visible = false
		mi.material_override = rec.material
		mi.position = m.pos
		if lod >= 0:
			mi.visibility_range_begin = NEAR_LOD_RANGES[lod][0]
			mi.visibility_range_end = NEAR_LOD_RANGES[lod][1]
		else:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rec.node.add_child(mi)
		rec.ground.append(mi)
		made += 1
	for mi: MeshInstance3D in rec.ground:
		mi.visible = true
	return true


func _show_ground(rec: Rec, on: bool) -> void:
	rec.ground_hidden = not on
	for mi: MeshInstance3D in rec.ground:
		if is_instance_valid(mi):
			mi.visible = on
	_refresh_far(rec.key)


func _refresh_far(key: Vector2i) -> void:
	var mi: MeshInstance3D = far_meshes.get(key, null)
	if mi == null:
		return
	var covered := false
	for ring in 2:
		var rec: Rec = live[ring].get(key, null)
		if rec != null and rec.ground_ready and not rec.ground_hidden:
			covered = true
	mi.visible = not covered


func _far_step(t0: int) -> void:
	if _far_task >= 0:
		if not WorkerThreadPool.is_task_completed(_far_task):
			return
		WorkerThreadPool.wait_for_task_completion(_far_task)
		_far_task = -1
		_far_items = _far_job.far.duplicate()
		_far_job = null
	var added := 0
	while not _far_items.is_empty() and added < FAR_PER_FRAME:
		if added > 0 and Time.get_ticks_usec() - t0 >= BUDGET_USEC:
			return
		var item: Array = _far_items.pop_back()
		var key: Vector2i = item[0]
		var mi := MeshInstance3D.new()
		mi.name = "Far %d,%d" % [key.x, key.y]
		mi.mesh = WorldCell.make_mesh(item[1])
		mi.material_override = far_material
		var o: Vector2 = terrain.cell_origin(key)
		mi.position = Vector3(o.x, 0.0, o.y)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		far_root.add_child(mi)
		far_meshes[key] = mi
		_refresh_far(key)
		added += 1


# ------------------------------------------------------------ freeing

func _free_step(t0: int, now: int) -> void:
	var due: Array = []
	for ring in 2:
		for rec: Rec in live[ring].values():
			if rec.free_at >= 0 and now >= rec.free_at:
				due.append(rec)
	var first := true
	for rec: Rec in due:
		if not first and Time.get_ticks_usec() - t0 >= BUDGET_USEC:
			return
		first = false
		_free_rec(rec)


func _free_rec(rec: Rec) -> void:
	if live[rec.ring].get(rec.key, null) == rec:
		live[rec.ring].erase(rec.key)
	if rec.stage < 0:
		rec.cancelled = true # still loading: its result is dropped
		stats.cancelled = int(stats.cancelled) + 1
	else:
		_attach.erase(rec)
		if rec.node != null:
			cell_freeing.emit(rec.key, rec.ring, rec.node)
			_save_rec(rec)
			rec.node.queue_free()
			rec.node = null
		rec.ground.clear()
		rec.material = null
		rec.job = null
		stats.freed = int(stats.freed) + 1
	if not live[0].has(rec.key) and not live[1].has(rec.key):
		terrain.pin(rec.key, false)
	_refresh_far(rec.key)


func _save_rec(rec: Rec) -> void:
	for b in rec.builders_done:
		var builder: Object = builders[b] if b < builders.size() else null
		if builder != null and builder.has_method("save"):
			builder.save(rec.key, rec.ring, rec.node, state)


# Writes every live cell's builders' state into WorldState without freeing
# anything (SaveGame.collect calls this so a save has the latest deltas).
func flush_state() -> void:
	for ring in 2:
		for rec: Rec in live[ring].values():
			if rec.node != null and rec.builders_done > 0:
				_save_rec(rec)


# Live cell keys per ring (debug / smoke checks).
func live_keys(ring: int) -> Array:
	var out: Array = []
	for rec: Rec in live[ring].values():
		if rec.built:
			out.append(rec.key)
	return out


func busy() -> bool:
	return not _jobs.is_empty() or not _attach.is_empty() or _far_task >= 0 or not _far_items.is_empty()


func _exit_tree() -> void:
	for rec: Rec in _jobs:
		if rec.task >= 0:
			WorkerThreadPool.wait_for_task_completion(rec.task)
			rec.task = -1
	_jobs.clear()
	if _far_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_far_task)
		_far_task = -1
