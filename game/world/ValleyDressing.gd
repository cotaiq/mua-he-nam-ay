extends Node3D
# game/world/ValleyDressing.gd: the wet and the roadside places of the valley.
#   * the waterfall (RealismWaterfall): scanned boulders round the plunge pool
#     and at the foot of the cliff, a humid fringe of ferns, reeds, bamboo,
#     banana and big crowns framing the gorge, a dark wet patch of ground
#     round the pool (realism_mountain.gdshader wet_spot), and a clearing in
#     front of it so the fall shows from the valley;
#   * the banks of the stream, the river and the ponds on the mountain ground:
#     reeds and tall grass at the edge, shrubs and stones a little back;
#   * the verges of the mountain roads (Transit): grass, wild flowers, shrubs
#     and loose stones between the asphalt and the forest.
# The water map it builds (1 m cells under every village water surface) also
# keeps the forest (ValleyForest) out of the water.
# Plants and rocks come from the world flora library (FloraMeshes).

const CELL := 1.0
const PLANT_END := 110.0
const ROCK_END := 260.0

var game
var mountains
var fall_base := Vector3.INF # foot of the fall, on the pool
var fall_fwd := Vector3.FORWARD # out of the cliff, downstream
var fall_width := 6.0
var _water := {} # Vector2i (1 m) -> the water surface's height there
var _rng := RandomNumberGenerator.new()
var _groups := {} # "kind|variant|tx|tz" -> {kind, variant, origin, xfs: Array}
var counts := {"fall": 0, "bank": 0, "verge": 0}


func setup(g) -> Node3D:
	game = g
	name = "Valley dressing"
	mountains = g.mountains
	_rng.seed = 2468
	_map_water()
	_find_fall()
	return self


# ---------------------------------------------------------------- queries

func is_water(x: float, z: float) -> bool:
	return _water.has(Vector2i(floori(x / CELL), floori(z / CELL)))


# The water surface's height at (x, z), or -INF where there is no water.
func water_y(x: float, z: float) -> float:
	return float(_water.get(Vector2i(floori(x / CELL), floori(z / CELL)), -INF))


func water_near(x: float, z: float, r: float) -> bool:
	var k := Vector2i(floori(x / CELL), floori(z / CELL))
	var n := int(ceil(r / CELL))
	for dz in range(-n, n + 1, 2 if n > 3 else 1):
		for dx in range(-n, n + 1, 2 if n > 3 else 1):
			if _water.has(k + Vector2i(dx, dz)):
				return true
	return false


# True where the forest leaves the view of the fall open: the pool and a
# corridor down its stream.
func fall_clearing(x: float, z: float) -> bool:
	if fall_base == Vector3.INF:
		return false
	var d := Vector2(x - fall_base.x, z - fall_base.z)
	if d.length() < 22.0:
		return true
	var f := Vector2(fall_fwd.x, fall_fwd.z).normalized()
	var along := d.dot(f)
	var across := absf(d.dot(Vector2(-f.y, f.x)))
	return along > 0.0 and along < 110.0 and across < 10.0 + along * 0.22


# ---------------------------------------------------------------- water map

func _map_water() -> void:
	var rl = game.realism
	if rl == null or game.scene_root == null:
		return
	var shader: Shader = rl.water_shader
	for mi in game.scene_root.find_children("", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		for si in m.mesh.get_surface_count():
			var mat := m.get_active_material(si) as ShaderMaterial
			if mat == null or mat.shader != shader:
				continue
			var arr := m.mesh.surface_get_arrays(si)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var xf := m.global_transform
			var tri_n := idx.size() / 3 if not idx.is_empty() else verts.size() / 3
			for t in tri_n:
				var a := xf * verts[idx[t * 3] if not idx.is_empty() else t * 3]
				var b := xf * verts[idx[t * 3 + 1] if not idx.is_empty() else t * 3 + 1]
				var c := xf * verts[idx[t * 3 + 2] if not idx.is_empty() else t * 3 + 2]
				_raster(Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z), (a.y + b.y + c.y) / 3.0)


func _raster(a: Vector2, b: Vector2, c: Vector2, y := 0.0) -> void:
	var lo := Vector2(minf(a.x, minf(b.x, c.x)), minf(a.y, minf(b.y, c.y)))
	var hi := Vector2(maxf(a.x, maxf(b.x, c.x)), maxf(a.y, maxf(b.y, c.y)))
	if (hi - lo).length() > 400.0:
		return
	var tri := PackedVector2Array([a, b, c])
	for j in range(floori(lo.y / CELL), floori(hi.y / CELL) + 1):
		for i in range(floori(lo.x / CELL), floori(hi.x / CELL) + 1):
			var p := Vector2((float(i) + 0.5) * CELL, (float(j) + 0.5) * CELL)
			if Geometry2D.is_point_in_polygon(p, tri):
				_water[Vector2i(i, j)] = y


func _find_fall() -> void:
	var sheet := game.scene_root.find_child("Waterfall sheet 0", true, false) as Node3D
	if sheet == null:
		return
	fall_base = sheet.global_position
	var f := sheet.global_transform.basis.z
	fall_fwd = Vector3(f.x, 0.0, f.z).normalized()
	var mesh := (sheet as MeshInstance3D).mesh
	if mesh != null:
		fall_width = mesh.get_aabb().size.x


# ---------------------------------------------------------------- planting

func plant() -> void:
	if mountains == null or not mountains.ok or game.world_flora == null:
		return
	var t0 := Time.get_ticks_msec()
	game.world_flora._ensure_library()
	var lib: Dictionary = game.world_flora._lib
	_dress_fall(lib)
	_dress_banks(lib)
	_dress_verges(lib)
	_build(lib)
	print("VALLEY DRESSING: %d round the waterfall, %d on the banks, %d on the verges, %d water cells, in %d ms" % [counts.fall, counts.bank, counts.verge, _water.size(), Time.get_ticks_msec() - t0])


func _ok_ground(x: float, z: float) -> bool:
	if not mountains.in_zone(x, z):
		return false
	var tr = game.transit
	if tr != null and tr.ok and tr.on_road(x, z, 1.2):
		return false
	var vf = game.valley_forest
	if vf != null and vf._blocked.has(Vector2i(floori(x / 2.0), floori(z / 2.0))):
		return false # the footpath, the race lines, the summits, the cave apron
	return true


func _put(kind: int, lib: Dictionary, x: float, z: float, s: float, sink := 0.05, tilt := 0.0) -> void:
	var arr: Array = lib.get(kind, [])
	if arr.is_empty():
		return
	var variant := _rng.randi() % arr.size()
	var y: float = mountains.ground_min(x, z, 0.4 * s) - sink * s
	var basis := Basis(Vector3.UP, _rng.randf() * TAU)
	if tilt > 0.0:
		basis = Basis.from_euler(Vector3(_rng.randf_range(-tilt, tilt), _rng.randf() * TAU, _rng.randf_range(-tilt, tilt)))
	var xf := Transform3D(basis.scaled(Vector3.ONE * s), Vector3(x, y, z))
	var tile := Vector2i(floori(x / 64.0), floori(z / 64.0))
	var key := "%d|%d|%d|%d" % [kind, variant, tile.x, tile.y]
	if not _groups.has(key):
		_groups[key] = {"kind": kind, "variant": variant, "origin": Vector3((float(tile.x) + 0.5) * 64.0, 0.0, (float(tile.y) + 0.5) * 64.0), "xfs": []}
	(_groups[key].xfs as Array).append(xf)


func _dress_fall(lib: Dictionary) -> void:
	if fall_base == Vector3.INF:
		return
	var f := fall_fwd
	var r := Vector3(-f.z, 0.0, f.x) # across the fall
	var pool := fall_base + f * 2.5
	var half := fall_width * 0.5
	# the dark wet ground round the pool
	if mountains.material != null:
		mountains.material.set_shader_parameter("wet_spot", Vector4(pool.x, pool.z, 42.0, 1.0))
	# boulders round the pool rim, leaving the outlet open
	for i in 16:
		var a := _rng.randf_range(0.55, TAU - 0.55)
		var rad := _rng.randf_range(half + 2.2, half + 5.0)
		var dir := f.rotated(Vector3.UP, a)
		var p := pool + dir * rad
		_put(30 if _rng.randf() < 0.6 else 33, lib, p.x, p.z, _rng.randf_range(0.7, 1.7), 0.25, 0.35)
		counts.fall += 1
	# big blocks at the foot of the cliff either side of the water
	for side in [-1.0, 1.0]:
		for i in 4:
			var p: Vector3 = fall_base + r * side * _rng.randf_range(half + 2.5, half + 9.0) + f * _rng.randf_range(-0.5, 3.0)
			_put(31 if i == 0 else 30, lib, p.x, p.z, _rng.randf_range(0.8, 1.2) if i == 0 else _rng.randf_range(1.4, 2.6), 0.3, 0.25)
			counts.fall += 1
	# humid fringe: ferns and reeds at the water, bamboo, banana and big
	# crowns further out, framing the gorge but not in front of it
	for i in 70:
		var a := _rng.randf() * TAU
		var dir2 := f.rotated(Vector3.UP, a)
		if dir2.dot(f) > 0.75:
			continue # the view down the stream stays open
		var rad2 := _rng.randf_range(half + 4.0, half + 22.0)
		var p2 := pool + dir2 * rad2
		if is_water(p2.x, p2.z) or not _ok_ground(p2.x, p2.z):
			continue
		var k := 40
		var u := _rng.randf()
		if rad2 < half + 9.0:
			k = 42 if u < 0.4 else (40 if u < 0.7 else 20)
		elif u < 0.25:
			k = 0 # bamboo
		elif u < 0.45:
			k = 1 # banana
		elif u < 0.6:
			k = 3 # big crown
		elif u < 0.8:
			k = 20
		_put(k, lib, p2.x, p2.z, _rng.randf_range(0.8, 1.3) if k <= 10 else _rng.randf_range(0.9, 1.6), 0.2 if k <= 10 else 0.05)
		counts.fall += 1


func _dress_banks(lib: Dictionary) -> void:
	# walk the water map: cells next to water are the bank
	var done := {}
	for k: Vector2i in _water.keys():
		var c := Vector2i(floori(float(k.x) / 3.0), floori(float(k.y) / 3.0))
		if done.has(c):
			continue
		done[c] = true
		if _rng.randf() > 0.6:
			continue
		var wx := (float(k.x) + 0.5) * CELL
		var wz := (float(k.y) + 0.5) * CELL
		var a := _rng.randf() * TAU
		for step in range(1, 7):
			var x := wx + cos(a) * float(step)
			var z := wz + sin(a) * float(step)
			if is_water(x, z):
				continue
			if not _ok_ground(x, z) or fall_clearing(x, z) and Vector2(x - fall_base.x, z - fall_base.z).length() < 8.0:
				break
			var back := float(step)
			var kind := 42 # reeds at the edge
			var u := _rng.randf()
			if back > 2.5:
				kind = 40 if u < 0.45 else (20 if u < 0.75 else (33 if u < 0.9 else 41))
			elif u > 0.7:
				kind = 40
			var sc := _rng.randf_range(0.8, 1.4)
			if kind == 33:
				sc = _rng.randf_range(0.6, 1.2)
			_put(kind, lib, x, z, sc, 0.2 if kind == 33 else 0.05, 0.3 if kind == 33 else 0.0)
			counts.bank += 1
			break


func _dress_verges(lib: Dictionary) -> void:
	var tr = game.transit
	if tr == null or not tr.ok:
		return
	var half: float = float(tr.data.get("road_width", 6.0)) * 0.5
	for road: Dictionary in tr.data.get("pave", []):
		var pts: Array = road.get("pts", [])
		for i in range(1, pts.size()):
			var a := Vector2(float(pts[i - 1][0]), float(pts[i - 1][1]))
			var b := Vector2(float(pts[i][0]), float(pts[i][1]))
			var seg := b - a
			var n := int(seg.length() / 2.5)
			if n <= 0:
				continue
			var nrm := Vector2(-seg.y, seg.x).normalized()
			for s in n:
				if _rng.randf() > 0.55:
					continue
				var side := -1.0 if _rng.randf() < 0.5 else 1.0
				var off := half + _rng.randf_range(1.6, 5.5)
				var p := a + seg * (float(s) + _rng.randf()) / float(n) + nrm * side * off
				if not _ok_ground(p.x, p.y) or water_near(p.x, p.y, 1.0):
					continue
				var u := _rng.randf()
				var kind := 40 if u < 0.45 else (41 if u < 0.62 else (20 if u < 0.85 else 33))
				var sc := _rng.randf_range(0.8, 1.5) if kind != 33 else _rng.randf_range(0.5, 1.1)
				_put(kind, lib, p.x, p.y, sc, 0.2 if kind == 33 else 0.05, 0.3 if kind == 33 else 0.0)
				counts.verge += 1


func _build(lib: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "Valley dressing"
	game.scene_root.add_child(root)
	var body := StaticBody3D.new()
	body.name = "Waterfall boulders"
	root.add_child(body)
	for grp: Dictionary in _groups.values():
		var kind: int = grp.kind
		var entry: Dictionary = (lib[kind] as Array)[int(grp.variant)]
		var xfs: Array = grp.xfs
		var o: Vector3 = grp.origin
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = entry.get("lod0")
		mm.instance_count = xfs.size()
		for i in xfs.size():
			var xf: Transform3D = xfs[i]
			mm.set_instance_transform(i, Transform3D(xf.basis, xf.origin - o))
			var tint := _rng.randf()
			mm.set_instance_custom_data(i, Color(tint, tint, tint, 1.0))
		var holder := MultiMeshInstance3D.new()
		holder.name = "dress_%d_%d" % [kind, int(grp.variant)]
		holder.multimesh = mm
		holder.position = o
		var mat0 = entry.get("mat0")
		if mat0 != null:
			holder.material_override = mat0
		var is_rock := kind >= 30 and kind <= 33
		var is_tree := kind <= 10
		holder.visibility_range_end = ROCK_END if (is_rock or is_tree) else PLANT_END
		holder.visibility_range_end_margin = 10.0
		holder.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if not (is_rock or is_tree):
			holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(holder)
		# boulders and trunks you can not walk through
		if is_rock and kind != 33 or is_tree:
			for xf: Transform3D in xfs:
				var s := xf.basis.get_scale().x
				var cs := CollisionShape3D.new()
				var sh := CylinderShape3D.new()
				sh.radius = clampf(float(entry.get("collider_r", 0.4)) * s, 0.2, 2.5)
				sh.height = maxf(float(entry.get("collider_h", 1.0)) * s, 1.0)
				cs.shape = sh
				cs.position = xf.origin + Vector3(0.0, sh.height * 0.5, 0.0)
				body.add_child(cs)
