extends RefCounted
# game/life/GroundCover.gd — the drawn ground as ray-only collision (feet
# fix, 2026-09-27). The terrain collision lies up to ~20 cm under the roads,
# yards, patches and road stones drawn over it; the capsule stands on the
# terrain and FootIK (game/life/FootIK.gd) lifts the body and feet onto what
# its rays find on this layer.
#
# Why triangles, not whole meshes: the exported meshes are merged per
# material across the whole village, so one mesh holds flat road next to
# raised kerbs, walls or steps and a whole-mesh size test threw the road away
# with them. Here every candidate mesh (and every low MultiMesh instance:
# road stones, ground patches, kerbs) gives only its walkable triangles:
# facing up (|normal.y| >= MIN_UP, i.e. not a wall) with every corner within
# [-MAX_BELOW, MAX_ABOVE] of the ground height under it.
#
# Why world space: the old per-mesh trimesh was a child of its (often
# 20-75x scaled) MeshInstance3D; Godot physics does not handle scaled
# bodies, and rays went straight through the main road's cover (mesh_312,
# scale 75). The faces are baked into world space on one top-level,
# unscaled StaticBody3D.
#
# No body collides with this layer (collision_mask 0, and no body's mask
# includes it), so the zero-thickness rims never become ledges.

const LAYER := 1 << 18 # physics layer 19: drawn ground cover, rays only
const MIN_UP := 0.3 # |normal.y| of a walkable triangle: up to ~72 degrees, so a kerb's or a
# stone's bevelled edge is there for the feet too (a heel on a kerb's 64 degree edge
# sank 5.6 cm without it); walls and slab rims (vertical) are not
const MAX_ABOVE := 0.5 # highest a walkable face's middle lies over the ground, m
const MAX_BELOW := 1.0 # lowest a face's middle lies under the ground, m: a face under the solid
# ground is never hit first, so this only drops deep clutter
const BIG_FACE := 1.0 # a face with an edge longer than this is also tried at its corners, m
# grass is walked through, not on; the home paddy's soil is soft
const SKIP_NAMES := ["Paddy", "Realism grass"]
const SKIP_PREFIXES := ["GrassTufts", "TownGrassTufts", "Bicycle", "Bike", "Vehicle", "Car_", "Cart", "Boat"]


# Appends to `out` the triangles of `faces` (world space, 3 corners each)
# that are walkable ground: facing up or down within MIN_UP of vertical,
# with the middle within [-max_below, max_above] of ground.call(x, z) or,
# for a face over BIG_FACE across, any corner so: a big merged road's or
# yard's corners and middle may lie under a raised floor, the mountain's
# edge or over the canal's dip.
# `floors` (Pha 2, R3): the [x0, z0, x1, z1, top] rects of FloorColliders'
# boxes — a face lying on a box's top already has a REAL collider, so it
# leaves the ray-only layer 19 to the ground that has none.
# Returns the number of triangles added.
# `cache` (optional, shared between calls) keeps the ground height per 25 cm
# cell: the ground height is the slow part (~6 us a call).
static func walkable_faces(faces: PackedVector3Array, ground: Callable, out: PackedVector3Array, max_above := MAX_ABOVE, max_below := MAX_BELOW, min_up := MIN_UP, cache := {}, floors: Array = []) -> int:
	var added := 0
	var n_faces := faces.size() - faces.size() % 3
	for k in range(0, n_faces, 3):
		var a := faces[k]
		var b := faces[k + 1]
		var c := faces[k + 2]
		var n := (b - a).cross(c - a)
		var l := n.length()
		if l < 1e-9 or absf(n.y) < min_up * l:
			continue
		var m := (a + b + c) / 3.0
		if not floors.is_empty() and _on_floor(a, b, c, floors):
			continue
		var dm: float = m.y - _ground_at(m, ground, cache)
		if dm > max_above or dm < -max_below:
			# a big face may still lie on the ground at a corner, its middle
			# over the canal's dip or a raised floor
			if maxf(a.distance_squared_to(b), maxf(b.distance_squared_to(c), c.distance_squared_to(a))) < BIG_FACE * BIG_FACE:
				continue
			var on := false
			for v in [a, b, c]:
				var dv: float = v.y - _ground_at(v, ground, cache)
				if dv <= max_above and dv >= -max_below:
					on = true
					break
			if not on:
				continue
		out.append(a)
		out.append(b)
		out.append(c)
		added += 1
	return added


static func _ground_at(v: Vector3, ground: Callable, cache: Dictionary) -> float:
	var key := Vector2i(roundi(v.x * 4.0), roundi(v.z * 4.0))
	var g = cache.get(key)
	if g == null:
		g = float(ground.call(v.x, v.z))
		cache[key] = g
	return float(g)


# Pha 2 (R3): is this face the top of a FloorColliders box already? Its
# corners sit inside the box's footprint and level with its top (2.5 cm).
static func _on_floor(a: Vector3, b: Vector3, c: Vector3, floors: Array) -> bool:
	var lo := Vector2(minf(a.x, minf(b.x, c.x)), minf(a.z, minf(b.z, c.z)))
	var hi := Vector2(maxf(a.x, maxf(b.x, c.x)), maxf(a.z, maxf(b.z, c.z)))
	var y := (a.y + b.y + c.y) / 3.0
	for f in floors:
		if lo.x >= float(f[0]) and hi.x <= float(f[2]) and lo.y >= float(f[1]) and hi.y <= float(f[3]) and absf(y - float(f[4])) <= 0.025:
			return true
	return false


# A node is ground-cover material unless it (or an ancestor) is one of the
# skip roots, a named skip (grass, paddy, vehicles, the DYNAMIC_PREFIXES
# actors) or a moving thing (a non-static physics body, or a scripted node
# carrying one or an AnimationPlayer).
static func node_ok(n: Node, stop: Node, skip_roots: Array, prefixes: Array) -> bool:
	while n != null and n != stop:
		if n in skip_roots:
			return false
		var nm := str(n.name)
		if nm in SKIP_NAMES:
			return false
		for p in prefixes:
			if nm.begins_with(p):
				return false
		if n is PhysicsBody3D and not n is StaticBody3D:
			return false
		if n.get_script() != null:
			for c in n.get_children():
				if c is AnimationPlayer or (c is PhysicsBody3D and not c is StaticBody3D):
					return false
		n = n.get_parent()
	return true


# Opaque, not water, not a plant / foliage / grass shader.
static func material_ok(m: Material, water: Shader, plant: Shader) -> bool:
	if m == null:
		return true
	if m is BaseMaterial3D:
		return (m as BaseMaterial3D).transparency == BaseMaterial3D.TRANSPARENCY_DISABLED
	if m is ShaderMaterial:
		var sh: Shader = (m as ShaderMaterial).shader
		if sh == null:
			return true
		if sh == water or sh == plant:
			return false
		var path := sh.resource_path.get_file()
		for word in ["water", "plant", "foliage", "grass", "leaf"]:
			if word in path:
				return false
	return true


# --- The builder. GroundCover.new(game) puts the (empty) top-level body in
# the scene and lists the candidate sources (cheap node and material
# filters); step() bakes them nearest the player first within a time budget
# (all of them is ~2 s of GDScript, spread over the first frames instead of
# the load), retarget() re-sorts after a teleport, finish() bakes whatever
# is left at once. One CollisionShape3D per source mesh or MultiMesh, meta
# "src" its name.

var game
var body: StaticBody3D
var sources := 0 # source meshes / MultiMeshes with walkable triangles
var tris := 0
var work_ms := 0.0 # time spent baking
var done := false
var _pending: Array = [] # [distance, node], nearest last
var _sorted := false
var _cache := {}
var _ground: Callable
var _floors: Array = [] # FloorColliders' boxes (Pha 2): faces on them are solid already
var _skip_roots: Array = []
var _prefixes: Array = []
# Faces wait here and go into the body as one shape per batch: one shape per
# source (~1200 of them) made every add re-touch all the body's earlier shapes
# (quadratic), which cost ~30 ms a frame for the 20 s after loading.
const BATCH_VERTS := 24000 # 8000 faces
const BATCH_MAX_WAIT := 400 # ms: the ground near the child is never held back for long
var _batch := PackedVector3Array()
var _batch_srcs: PackedStringArray = []
var _batch_since := 0


func _init(g) -> void:
	game = g
	var t0 := Time.get_ticks_usec()
	if game.mountains != null and game.mountains.root != null:
		_skip_roots.append(game.mountains.root) # exact HeightMapShape3D there
	for r in [game.player, game.get("bike")]:
		if r != null:
			_skip_roots.append(r)
	_prefixes = SKIP_PREFIXES.duplicate()
	var water: Shader = null
	var plant: Shader = null
	if game.realism != null:
		_prefixes.append_array(game.realism.DYNAMIC_PREFIXES)
		water = game.realism.water_shader
		plant = game.realism.plant_shader
	# Pha 2 (R3, 15/11): the anchor is the pure TERRAIN height — the built
	# floors (FloorColliders) are real colliders now, so the drawn ground's
	# ingestion window is measured against the terrain alone, and the faces
	# that became boxes leave layer 19 (floors, below).
	_ground = Callable(game, "_terrain_height")
	_floors = preload("res://game/life/village/FloorColliders.gd").read_boxes()
	body = StaticBody3D.new()
	body.name = "GroundCover"
	body.top_level = true # faces are in world space: an identity, unscaled body
	body.collision_layer = LAYER
	body.collision_mask = 0
	game.add_child(body)
	body.global_transform = Transform3D.IDENTITY
	var root: Node = game.scene_root
	for mi in root.find_children("", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.is_visible_in_tree() or mi.skeleton != NodePath(""):
			continue
		var solid := false
		for c in mi.get_children():
			if c is StaticBody3D:
				solid = true # the terrain itself, or already solid
		if solid or (mi.global_transform * mi.get_aabb()).position.y > 2.0:
			continue
		var ok := true
		for s in mi.mesh.get_surface_count():
			ok = ok and material_ok(mi.get_active_material(s), water, plant)
		if ok and node_ok(mi, root, _skip_roots, _prefixes):
			_pending.append([0.0, mi])
	for mmi in root.find_children("", "MultiMeshInstance3D", true, false):
		var mm: MultiMesh = mmi.multimesh
		if mm == null or mm.mesh == null or mm.instance_count == 0 or not mmi.is_visible_in_tree():
			continue
		var ok := true
		for s in mm.mesh.get_surface_count():
			ok = ok and material_ok(mmi.material_override if mmi.material_override != null else mm.mesh.surface_get_material(s), water, plant)
		if ok and node_ok(mmi, root, _skip_roots, _prefixes):
			_pending.append([0.0, mmi])
	# The transit roads hang off the game node, not scene_root: the asphalt,
	# its marks, shoulders and the junctions are drawn ROAD_LIFT over the
	# terrain and have no collision of their own, so without this the bike
	# and the feet sank into every road between the village and the world.
	if game.get("transit") != null:
		# (a second mesh of the same name is renamed "@MeshInstance3D@N": don't
		# filter on "Transit *", skip the bus stops' and the culverts' props)
		for mi in game.transit.find_children("*", "MeshInstance3D", true, false):
			var nm := str(mi.name)
			if mi.mesh != null and mi.is_visible_in_tree() and not nm.begins_with("BusStop") and not nm.begins_with("TransitCulvert"):
				_pending.append([0.0, mi])
	work_ms += (Time.get_ticks_usec() - t0) / 1000.0


# Bakes pending sources until budget_usec is spent (at least one). True
# once everything is baked.
func step(budget_usec: int) -> bool:
	if done:
		return true
	var t0 := Time.get_ticks_usec()
	if not _sorted:
		_sort()
	while not _pending.is_empty():
		var src = _pending.pop_back()[1]
		if is_instance_valid(src) and src.is_inside_tree():
			if src is MultiMeshInstance3D:
				_bake_multimesh(src)
			else:
				_bake_mesh(src)
		if Time.get_ticks_usec() - t0 >= budget_usec:
			break
	done = _pending.is_empty()
	if done or _batch.size() >= BATCH_VERTS or (not _batch.is_empty() and Time.get_ticks_msec() - _batch_since >= BATCH_MAX_WAIT):
		_flush()
	work_ms += (Time.get_ticks_usec() - t0) / 1000.0
	if done:
		_cache.clear()
	return done


func _queue(faces: PackedVector3Array, src: String) -> void:
	if _batch.is_empty():
		_batch_since = Time.get_ticks_msec()
	_batch.append_array(faces)
	_batch_srcs.append(src)


func _flush() -> void:
	if _batch.is_empty():
		return
	var label := ", ".join(_batch_srcs.slice(0, 6)) + (" (+%d)" % (_batch_srcs.size() - 6) if _batch_srcs.size() > 6 else "")
	_add(body, _batch, label)
	_batch = PackedVector3Array()
	_batch_srcs = PackedStringArray()


func finish() -> void:
	step(1 << 62)


# The player moved (a teleport): bake around the new spot next.
func retarget() -> void:
	if game.player != null and game.player.global_position.distance_to(_sorted_at) > 15.0:
		_sorted = false


# Nearest the player last (popped first), by each source's world box
# (worked out once: a MultiMesh's box is its instances' box).
var _sorted_at := Vector3(INF, INF, INF)


func _sort() -> void:
	_sorted = true
	var p: Vector3 = game.player.global_position if game.player != null else Vector3.ZERO
	_sorted_at = p
	for e in _pending:
		var n = e[1]
		if not is_instance_valid(n):
			continue
		if e.size() < 3:
			e.append(n.global_transform * n.get_aabb())
		var box: AABB = e[2]
		var q := Vector3(clampf(p.x, box.position.x, box.end.x), clampf(p.y, box.position.y, box.end.y), clampf(p.z, box.position.z, box.end.z))
		e[0] = p.distance_to(q)
	_pending.sort_custom(func(a, b): return a[0] > b[0])


static func _instance_xfs(mmi: MultiMeshInstance3D) -> Array:
	var mm := mmi.multimesh
	var xfs: Array = mmi.get_meta("instance_xf", []) # SceneRebuilder._add_instance_groups
	if xfs.size() != mm.instance_count:
		xfs = []
		for i in mm.instance_count:
			xfs.append(mm.get_instance_transform(i)) # (identity under the headless renderer)
	return xfs


func _bake_mesh(mi: MeshInstance3D) -> void:
	var out := PackedVector3Array()
	var n := walkable_faces(mi.global_transform * mi.mesh.get_faces(), _ground, out, MAX_ABOVE, MAX_BELOW, MIN_UP, _cache, _floors)
	if n > 0:
		_queue(out, str(mi.name))
		sources += 1
		tris += n


func _bake_multimesh(mmi: MultiMeshInstance3D) -> void:
	var mm := mmi.multimesh
	var local_box: AABB = mm.mesh.get_aabb()
	var base: PackedVector3Array = mm.mesh.get_faces()
	var out := PackedVector3Array()
	var n := 0
	for xf in _instance_xfs(mmi):
		var t: Transform3D = mmi.global_transform * xf
		var bb: AABB = t * local_box
		if bb.position.y > 2.0:
			continue
		var c := bb.get_center()
		if bb.position.y - float(_ground.call(c.x, c.z)) > MAX_ABOVE + 0.2:
			continue # a leaf up in a tree, a thing on a shelf
		n += walkable_faces(t * base, _ground, out, MAX_ABOVE, MAX_BELOW, MIN_UP, _cache, _floors)
	if n > 0:
		_queue(out, str(mmi.name))
		sources += 1
		tris += n


static func _add(body: StaticBody3D, faces: PackedVector3Array, src: String) -> void:
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true # rays from above hit a face whichever way it winds
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.set_meta("src", src)
	body.add_child(cs)
