extends Node3D
# game/world/WaterBed.gd — game.water_bed: a real bed under the village water.
# The export drew the canals, the stream and the ponds as a water sheet a
# hand's breadth (25 cm) over the flat village ground, so the water read as a
# film on a floor. Here:
#   * the old floor under each wet cell is found from the big ground meshes
#     (find_floor: the highest up-facing face under the surface, BAND deep at
#     most; the mountain chunks keep their own carved beds);
#   * those floor faces are clipped out cell by cell (cut_arrays / cut_faces,
#     drawn meshes and the trimesh colliders alike, attributes interpolated
#     along the cuts) so nothing is left between the water and the new bed;
#   * a bed is laid over the wet cells (bed_heights): at the old floor where
#     it meets the bank, sinking up to DEEP below it in the middle with the
#     distance to the bank (REACH), with a trimesh collider so the child
#     wades in up to the chest;
#   * shaders/water_bed.gdshader draws wet sand, gravel bars along the banks
#     and silt in the wide still parts (vertex colour r gravel, g silt);
#   * pebbles on the bottom and tufts of grass and reeds at the waterline
#     (world flora library, FloraMeshes kinds 33 / 40 / 42).
# Built right after ValleyDressing maps the water, before WaterSystem bakes
# the flow (its foam reads the floor) and before GroundCover bakes the meshes;
# dress() plants the tufts and pebbles once the flora library is there.

const ManorBreach = preload("res://game/life/village/ManorBreach.gd")
const CELL := 1.0
const BAND := 1.2 # m under the surface where an up-facing face counts as the floor
const SKIN := 0.03 # m over the surface a floor face may still reach (the teal slabs)
const UNDER := 0.01 # m the bed stays under the surface where it meets the bank (flush with it: the water
# map's cells reach a little past the drawn water, a lower edge showed as a trench)
const STRIP := 0.6 # m: a face narrower than this near the surface is a coping, kept
const DEEP := 0.75 # m the bed sinks below the old floor at most
const REACH := 1.3 # m: how fast it sinks going out from the bank
const MIN_MESH := 6.0 # m: a mesh smaller than this across is a stone or a prop, not the floor
const CHUNK := 32 # cells per side of one bed mesh piece
const TUFT_END := 90.0
const PEBBLE_END := 70.0

var game
var water: Dictionary = {}
var floor_y := {} # Vector2i wet cell -> the old floor's height
var bed := {} # Vector2i corner -> the bed's height
var reach := {} # Vector2i corner -> metres to the nearest bank
var cut_drawn := 0
var cut_solid := 0
var _rng := RandomNumberGenerator.new()


func setup(g, water_map: Dictionary) -> Node3D:
	game = g
	name = "Water bed"
	water = water_map
	_rng.seed = 9137
	var root: Node = g.scene_root
	if root == null or water.is_empty() or "--no-water-bed" in OS.get_cmdline_user_args():
		return self
	var t0 := Time.get_ticks_msec()
	var cached := _load_cache(root)
	if not cached:
		var used: Array = []
		floor_y = find_floor(floor_meshes(root, water), water, used)
		if floor_y.is_empty():
			return self
		var cut_meshes: Array = []
		var cut_shapes: Array = []
		for mi: MeshInstance3D in used:
			var before := _vcount(mi.mesh)
			var n := cut_mesh(mi, floor_y, water)
			if n > 0:
				cut_drawn += n
				cut_meshes.append([mi, before])
		for cs in root.find_children("", "CollisionShape3D", true, false):
			var before2 := (cs.shape as ConcavePolygonShape3D).get_faces().size() if cs.shape is ConcavePolygonShape3D else 0
			var n2 := cut_shape(cs, floor_y, water)
			if n2 > 0:
				cut_solid += n2
				cut_shapes.append([cs, before2])
		_save_cache(root, cut_meshes, cut_shapes)
	bed_heights()
	# no box collider under the water may stand over the new bed (WaterBanks
	# had cut them WADE under the surface, which was the old floor)
	var tops := {}
	for k: Vector2i in floor_y:
		tops[k] = minf(minf(float(bed[k]), float(bed[k + Vector2i(1, 0)])), minf(float(bed[k + Vector2i(0, 1)]), float(bed[k + Vector2i(1, 1)]))) - 0.02
	var wb: Array = preload("res://game/world/WaterBanks.gd").fix(root.get_node_or_null("Collision"), water, CELL, tops)
	root.add_child(self)
	_build_bed()
	print("WATER BED: %d wet cells, %s, %d boxes lowered to the bed, bed %.2f m below the old floor at most, %d ms" % [floor_y.size(), "cuts from the cache" if cached else "%d drawn and %d solid floor faces cut" % [cut_drawn, cut_solid], wb[0], DEEP, Time.get_ticks_msec() - t0])
	return self


# The bed's height at (x, z), or -INF off the bed (bilinear over the corners).
func height(x: float, z: float) -> float:
	var k := Vector2i(floori(x / CELL), floori(z / CELL))
	if not floor_y.has(k):
		return -INF
	var fx := x / CELL - float(k.x)
	var fz := z / CELL - float(k.y)
	var a: float = bed.get(k, 0.0)
	var b: float = bed.get(k + Vector2i(1, 0), a)
	var c: float = bed.get(k + Vector2i(0, 1), a)
	var d: float = bed.get(k + Vector2i(1, 1), a)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fz)


# ---------------------------------------------------------------- the old floor

# The ground and bed meshes of the export: big, static, not the mountain, and
# reaching down under the water somewhere (16 m tiles of the water map).
static func floor_meshes(root: Node, water_map: Dictionary) -> Array:
	var tiles := {}
	var wlo := INF
	var whi := -INF
	for k: Vector2i in water_map:
		tiles[Vector2i(k.x >> 4, k.y >> 4)] = true
		wlo = minf(wlo, float(water_map[k]))
		whi = maxf(whi, float(water_map[k]))
	var out: Array = []
	for n in root.find_children("", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or not (mi.mesh is ArrayMesh) or mi.skin != null or not mi.is_visible_in_tree():
			continue
		if String(mi.name).begins_with("Chunk ") or mi.get_meta("realism_keep", false) or not _is_ground(mi):
			continue
		var ab: AABB = mi.global_transform * mi.get_aabb()
		if ab.size.x < MIN_MESH and ab.size.z < MIN_MESH:
			continue
		if ab.position.y > whi + SKIN or ab.end.y < wlo - BAND:
			continue
		if _over_tiles(ab, tiles):
			out.append(mi)
	return out


# The heights a floor face can have anywhere: [lowest, highest].
static func _span(water_map: Dictionary) -> Vector2:
	var lo := INF
	var hi := -INF
	for k in water_map:
		lo = minf(lo, float(water_map[k]))
		hi = maxf(hi, float(water_map[k]))
	return Vector2(lo - BAND, hi + SKIN + 0.07)


# The node's world transform (its own transform outside the tree, in tests).
static func _xf(n: Node3D) -> Transform3D:
	return n.global_transform if n.is_inside_tree() else n.transform


# Drawn with the realism surface shader (ground, slabs, walls): not the
# water itself, leaf cards, rocks or characters.
static func _is_ground(mi: MeshInstance3D) -> bool:
	for si in mi.mesh.get_surface_count():
		var m := mi.get_active_material(si) as ShaderMaterial
		if m == null or m.shader == null or not m.shader.resource_path.ends_with("realism_surface.gdshader"):
			return false
	return true


static func _over_tiles(ab: AABB, tiles: Dictionary) -> bool:
	for tz in range(floori(ab.position.z) >> 4, (floori(ab.end.z) >> 4) + 1):
		for tx in range(floori(ab.position.x) >> 4, (floori(ab.end.x) >> 4) + 1):
			if tiles.has(Vector2i(tx, tz)):
				return true
	return false


# Wet cell -> the highest flat face under its centre, from BAND under the
# surface up to SKIN over it (the export's canal floors are teal slabs whose
# top is level with the water). `used` gets the meshes that gave a floor.
static func find_floor(meshes: Array, water_map: Dictionary, used: Array = []) -> Dictionary:
	var out := {}
	var span := _span(water_map)
	for mi: MeshInstance3D in meshes:
		var before := out.size()
		var changed := false
		var xf := _xf(mi)
		var mesh := mi.mesh as ArrayMesh
		for sfc in mesh.get_surface_count():
			if mesh.surface_get_primitive_type(sfc) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arr := mesh.surface_get_arrays(sfc)
			var w: PackedVector3Array = xf * (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array) # one native call
			var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(w.size()))
			for t in ix.size() / 3:
				var a := w[ix[t * 3]]
				var b := w[ix[t * 3 + 1]]
				var c := w[ix[t * 3 + 2]]
				if minf(a.y, minf(b.y, c.y)) > span.y or maxf(a.y, maxf(b.y, c.y)) < span.x:
					continue
				if _floor_tri(a, b, c, water_map, out):
					changed = true
		if changed or out.size() != before:
			used.append(mi)
	return out


static func _floor_tri(a: Vector3, b: Vector3, c: Vector3, water_map: Dictionary, out: Dictionary) -> bool:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-10 or absf(n.normalized().y) < 0.7:
		return false
	var lo := Vector2(minf(a.x, minf(b.x, c.x)), minf(a.z, minf(b.z, c.z)))
	var hi := Vector2(maxf(a.x, maxf(b.x, c.x)), maxf(a.z, maxf(b.z, c.z)))
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	var c2 := Vector2(c.x, c.z)
	var den := (b2.y - c2.y) * (a2.x - c2.x) + (c2.x - b2.x) * (a2.y - c2.y)
	if absf(den) < 1e-9:
		return false
	var hit := false
	for j in range(floori(lo.y / CELL), floori(hi.y / CELL) + 1):
		for i in range(floori(lo.x / CELL), floori(hi.x / CELL) + 1):
			var k := Vector2i(i, j)
			if not water_map.has(k):
				continue
			var p := Vector2((float(i) + 0.5) * CELL, (float(j) + 0.5) * CELL)
			var wa := ((b2.y - c2.y) * (p.x - c2.x) + (c2.x - b2.x) * (p.y - c2.y)) / den
			var wb := ((c2.y - a2.y) * (p.x - c2.x) + (a2.x - c2.x) * (p.y - c2.y)) / den
			var wc := 1.0 - wa - wb
			if wa < -1e-4 or wb < -1e-4 or wc < -1e-4:
				continue
			var h := a.y * wa + b.y * wb + c.y * wc
			var wy: float = water_map[k]
			if h < wy + SKIN and h > wy - BAND:
				hit = true
				if h > float(out.get(k, -INF)):
					out[k] = h
	return hit


# ---------------------------------------------------------------- cutting

# Is a piece with this centre part of the old floor of a wet cell?
static func _drop(c: Vector3, floors: Dictionary, water_map: Dictionary) -> bool:
	var k := Vector2i(floori(c.x / CELL), floori(c.z / CELL))
	if not floors.has(k):
		return false
	return c.y <= float(floors[k]) + 0.06 and c.y > float(water_map[k]) - BAND


static func cut_mesh(mi: MeshInstance3D, floors: Dictionary, water_map: Dictionary) -> int:
	var mesh := mi.mesh as ArrayMesh
	var out := ArrayMesh.new()
	var total := 0
	for sfc in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(sfc)
		if mesh.surface_get_primitive_type(sfc) == Mesh.PRIMITIVE_TRIANGLES:
			total += cut_arrays(arrays, _xf(mi), floors, water_map)
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(sfc), arrays)
		out.surface_set_material(sfc, mesh.surface_get_material(sfc))
		out.surface_set_name(sfc, mesh.surface_get_name(sfc))
	if total > 0:
		mi.mesh = out
	return total


# In place on one surface: each up-facing triangle over a wet cell is split
# along the cell grid and its pieces that are the old floor of a wet cell
# are dropped (attributes interpolated along the cuts, as ManorBreach does).
static func cut_arrays(arrays: Array, xf: Transform3D, floors: Dictionary, water_map: Dictionary) -> int:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx = arrays[Mesh.ARRAY_INDEX]
	if idx == null or (idx is PackedInt32Array and idx.is_empty()):
		idx = PackedInt32Array(range(verts.size()))
	idx = PackedInt32Array(idx)
	var inv := xf.affine_inverse()
	var normals = arrays[Mesh.ARRAY_NORMAL]
	var tangents = arrays[Mesh.ARRAY_TANGENT]
	var colors = arrays[Mesh.ARRAY_COLOR]
	var uvs = arrays[Mesh.ARRAY_TEX_UV]
	var uv2s = arrays[Mesh.ARRAY_TEX_UV2]
	var keep := PackedInt32Array()
	var cut := 0
	var span := _span(water_map)
	var wv: PackedVector3Array = xf * verts # the original vertices in world space, one native call
	for t in idx.size() / 3:
		var i0: int = idx[t * 3]
		var i1: int = idx[t * 3 + 1]
		var i2: int = idx[t * 3 + 2]
		var a := wv[i0]
		var b := wv[i1]
		var c := wv[i2]
		if minf(a.y, minf(b.y, c.y)) > span.y or maxf(a.y, maxf(b.y, c.y)) < span.x or not _touches(a, b, c, floors, water_map):
			keep.append(i0)
			keep.append(i1)
			keep.append(i2)
			continue
		var tri := [i0, i1, i2]
		var poly: Array = [ManorBreach._vrec(verts, normals, tangents, colors, uvs, uv2s, tri[0]),
			ManorBreach._vrec(verts, normals, tangents, colors, uvs, uv2s, tri[1]),
			ManorBreach._vrec(verts, normals, tangents, colors, uvs, uv2s, tri[2])]
		var pieces := _grid_split(poly, a, b, c, inv, floors)
		var kept: Array = []
		for pc: Array in pieces:
			var cen := Vector3.ZERO
			for rec in pc:
				cen += xf * (rec[0] as Vector3)
			cen /= float(pc.size())
			if not _drop(cen, floors, water_map):
				kept.append(pc)
		if kept.size() == pieces.size():
			keep.append_array(PackedInt32Array(tri))
			continue
		cut += 1
		for pc: Array in kept:
			var base := verts.size()
			for rec in pc:
				verts.append(rec[0])
				if normals != null:
					normals.append(rec[1])
				if tangents != null:
					var tg: Plane = rec[2]
					tangents.append_array(PackedFloat32Array([tg.normal.x, tg.normal.y, tg.normal.z, tg.d]))
				if colors != null:
					colors.append(rec[3])
				if uvs != null:
					uvs.append(rec[4])
				if uv2s != null:
					uv2s.append(rec[5])
			for j in range(1, pc.size() - 1):
				keep.append_array(PackedInt32Array([base, base + j, base + j + 1]))
	arrays[Mesh.ARRAY_VERTEX] = verts
	if normals != null:
		arrays[Mesh.ARRAY_NORMAL] = normals
	if tangents != null:
		arrays[Mesh.ARRAY_TANGENT] = tangents
	if colors != null:
		arrays[Mesh.ARRAY_COLOR] = colors
	if uvs != null:
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	if uv2s != null:
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = keep
	return cut


# An up-facing triangle whose box covers a wet cell.
static func _touches(a: Vector3, b: Vector3, c: Vector3, floors: Dictionary, water_map: Dictionary) -> bool:
	var lo := Vector2(minf(a.x, minf(b.x, c.x)), minf(a.z, minf(b.z, c.z)))
	var hi := Vector2(maxf(a.x, maxf(b.x, c.x)), maxf(a.z, maxf(b.z, c.z)))
	# a narrow strip level with the water is a coping or a kerb, not floor
	if minf(hi.x - lo.x, hi.y - lo.y) < STRIP:
		var kc := Vector2i(floori((lo.x + hi.x) * 0.5 / CELL), floori((lo.y + hi.y) * 0.5 / CELL))
		if water_map.has(kc) and maxf(a.y, maxf(b.y, c.y)) > float(water_map[kc]) - 0.05:
			return false
	var any := false
	for j in range(floori(lo.y / CELL), floori(hi.y / CELL) + 1):
		for i in range(floori(lo.x / CELL), floori(hi.x / CELL) + 1):
			if floors.has(Vector2i(i, j)):
				any = true
				break
		if any:
			break
	if not any:
		return false
	var n := (b - a).cross(c - a)
	return n.length_squared() > 1e-10 and absf(n.normalized().y) >= 0.7


# A polygon of attribute records (local positions) cut into the cells of the
# wet cells it covers, the rest left in as few pieces as possible: it is
# peeled one grid line at a time (linear, not every piece against every line)
# and only along lines that border a wet cell, so a 300 m² ground triangle
# with a canal through it does not shatter into 300 pieces.
static func _grid_split(poly: Array, a: Vector3, b: Vector3, c: Vector3, inv: Transform3D, floors: Dictionary) -> Array:
	var i0 := floori(minf(a.x, minf(b.x, c.x)) / CELL)
	var i1 := floori(maxf(a.x, maxf(b.x, c.x)) / CELL)
	var j0 := floori(minf(a.z, minf(b.z, c.z)) / CELL)
	var j1 := floori(maxf(a.z, maxf(b.z, c.z)) / CELL)
	var wet_cols := {}
	for i in range(i0, i1 + 1):
		for j in range(j0, j1 + 1):
			if floors.has(Vector2i(i, j)):
				wet_cols[i] = true
				break
	var out: Array = []
	var strips: Array = [] # [poly, column or -INF for a run of dry columns]
	var rest := poly
	for i in range(i0 + 1, i1 + 1):
		if not (wet_cols.has(i - 1) or wet_cols.has(i)):
			continue
		var pl := inv * Plane(Vector3(1, 0, 0), float(i) * CELL)
		var left := ManorBreach.clip(rest, pl, false)
		rest = ManorBreach.clip(rest, pl, true)
		if left.size() >= 3:
			strips.append([left, i - 1 if wet_cols.has(i - 1) else null])
		if rest.size() < 3:
			break
	if rest.size() >= 3:
		strips.append([rest, i1 if wet_cols.has(i1) else null])
	for st: Array in strips:
		if st[1] == null:
			out.append(st[0])
			continue
		var col: int = st[1]
		var r2: Array = st[0]
		for j in range(j0 + 1, j1 + 1):
			if not (floors.has(Vector2i(col, j - 1)) or floors.has(Vector2i(col, j))):
				continue
			var pz := inv * Plane(Vector3(0, 0, 1), float(j) * CELL)
			var near := ManorBreach.clip(r2, pz, false)
			r2 = ManorBreach.clip(r2, pz, true)
			if near.size() >= 3:
				out.append(near)
			if r2.size() < 3:
				break
		if r2.size() >= 3:
			out.append(r2)
	return out


# The same on a trimesh collider (positions only).
static func cut_shape(cs: CollisionShape3D, floors: Dictionary, water_map: Dictionary) -> int:
	var sh := cs.shape as ConcavePolygonShape3D
	if sh == null or cs.disabled:
		return 0
	var xf := _xf(cs)
	var faces := sh.get_faces()
	var out := PackedVector3Array()
	var cut := 0
	var inv := xf.affine_inverse()
	var span := _span(water_map)
	var wf: PackedVector3Array = xf * faces
	for t in faces.size() / 3:
		var la := faces[t * 3]
		var lb := faces[t * 3 + 1]
		var lc := faces[t * 3 + 2]
		var a := wf[t * 3]
		var b := wf[t * 3 + 1]
		var c := wf[t * 3 + 2]
		if minf(a.y, minf(b.y, c.y)) > span.y or maxf(a.y, maxf(b.y, c.y)) < span.x or not _touches(a, b, c, floors, water_map):
			out.append(la)
			out.append(lb)
			out.append(lc)
			continue
		var pieces := _grid_split([_prec(la), _prec(lb), _prec(lc)], a, b, c, inv, floors)
		var kept: Array = []
		for pc: Array in pieces:
			var cen := Vector3.ZERO
			for rec in pc:
				cen += xf * (rec[0] as Vector3)
			if not _drop(cen / float(pc.size()), floors, water_map):
				kept.append(pc)
		if kept.size() == pieces.size():
			out.append_array(PackedVector3Array([la, lb, lc]))
			continue
		cut += 1
		for pc: Array in kept:
			for j in range(1, pc.size() - 1):
				out.append_array(PackedVector3Array([pc[0][0], pc[j][0], pc[j + 1][0]]))
	if cut > 0:
		var ns := ConcavePolygonShape3D.new()
		ns.backface_collision = sh.backface_collision
		ns.set_faces(out)
		cs.shape = ns
	return cut


# A bare position as an attribute record ManorBreach.clip can interpolate.
static func _prec(p: Vector3) -> Array:
	return [p, Vector3.UP, Plane(1, 0, 0, 1), Color.WHITE, Vector2.ZERO, Vector2.ZERO]


# ---------------------------------------------------------------- cache
# The cut takes seconds (a million triangles to look through), so the cut
# meshes and colliders and the floor map are kept in user:// and reused while
# the water map and the meshes they came from are the same.

const CACHE := "user://water_bed"
const CACHE_VERSION := 1 # bump when BAND, SKIN, STRIP, MIN_MESH or _is_ground change


static func _vcount(mesh: Mesh) -> int:
	var n := 0
	for si in mesh.get_surface_count():
		n += mesh.surface_get_array_len(si)
	return n


func _water_key() -> String:
	var h := 0.0
	for k: Vector2i in water:
		h += float(water[k]) * float((k.x * 73856093) ^ (k.y * 19349663) & 1023)
	return "%d|%d|%.3f" % [CACHE_VERSION, water.size(), h]


func _save_cache(root: Node, meshes: Array, shapes: Array) -> void:
	DirAccess.make_dir_recursive_absolute(CACHE)
	var info := {"key": _water_key(), "floor": [], "meshes": [], "shapes": []}
	for k: Vector2i in floor_y:
		(info.floor as Array).append([k.x, k.y, floor_y[k]])
	for i in meshes.size():
		var mi: MeshInstance3D = meshes[i][0]
		var bare := ArrayMesh.new() # arrays only: the materials stay the scene's own
		for si in mi.mesh.get_surface_count():
			bare.add_surface_from_arrays(mi.mesh.surface_get_primitive_type(si), mi.mesh.surface_get_arrays(si))
		var f := "%s/m%d.res" % [CACHE, i]
		ResourceSaver.save(bare, f)
		(info.meshes as Array).append({"path": String(root.get_path_to(mi)), "before": meshes[i][1], "file": f})
	for i in shapes.size():
		var cs: CollisionShape3D = shapes[i][0]
		var f2 := "%s/s%d.res" % [CACHE, i]
		ResourceSaver.save(cs.shape, f2)
		(info.shapes as Array).append({"path": String(root.get_path_to(cs)), "before": shapes[i][1], "file": f2})
	var fa := FileAccess.open(CACHE + "/info.json", FileAccess.WRITE)
	if fa != null:
		fa.store_string(JSON.stringify(info))


# True when every cached piece still fits the scene; then they are applied.
func _load_cache(root: Node) -> bool:
	if "--no-cache" in OS.get_cmdline_user_args() or not FileAccess.file_exists(CACHE + "/info.json"):
		return false
	var info = JSON.parse_string(FileAccess.get_file_as_string(CACHE + "/info.json"))
	if not (info is Dictionary) or String(info.get("key", "")) != _water_key():
		return false
	var apply: Array = []
	for e: Dictionary in info.meshes:
		var mi := root.get_node_or_null(NodePath(e.path)) as MeshInstance3D
		if mi == null or mi.mesh == null or _vcount(mi.mesh) != int(e.before) or not FileAccess.file_exists(e.file):
			return false
		apply.append([mi, e.file])
	for e: Dictionary in info.shapes:
		var cs := root.get_node_or_null(NodePath(e.path)) as CollisionShape3D
		if cs == null or not (cs.shape is ConcavePolygonShape3D) or (cs.shape as ConcavePolygonShape3D).get_faces().size() != int(e.before) or not FileAccess.file_exists(e.file):
			return false
		apply.append([cs, e.file])
	for a: Array in apply:
		var res = ResourceLoader.load(a[1], "", ResourceLoader.CACHE_MODE_IGNORE)
		if a[0] is MeshInstance3D:
			var mi: MeshInstance3D = a[0]
			var mesh := res as ArrayMesh
			for si in mini(mesh.get_surface_count(), mi.mesh.get_surface_count()):
				mesh.surface_set_material(si, mi.mesh.surface_get_material(si))
			mi.mesh = mesh
		else:
			(a[0] as CollisionShape3D).shape = res
	for row: Array in info.floor:
		floor_y[Vector2i(int(row[0]), int(row[1]))] = float(row[2])
	return true


# ---------------------------------------------------------------- the new bed

# Corner heights: the old floor where a corner touches the bank, sinking with
# the distance to the nearest dry cell inside.
func bed_heights() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 51
	noise.frequency = 0.09
	var corners := {}
	for k: Vector2i in floor_y:
		for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			corners[k + d] = true
	for q: Vector2i in corners:
		var sum := 0.0
		var n := 0
		var edge := false
		for d in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]:
			var k: Vector2i = q + d
			if floor_y.has(k):
				sum += float(floor_y[k])
				n += 1
			else:
				edge = true
		var old := minf(sum / float(n), _water_at(q) - UNDER)
		var dist := 0.0 if edge else _bank_distance(q)
		reach[q] = dist
		var sink := DEEP * (1.0 - exp(-dist / REACH)) * (0.8 + 0.4 * (noise.get_noise_2d(q.x, q.y) * 0.5 + 0.5))
		bed[q] = old - sink


# The water surface over corner q: the lowest of the wet cells round it.
func _water_at(q: Vector2i) -> float:
	var wy := INF
	for d in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]:
		var k: Vector2i = q + d
		if floor_y.has(k):
			wy = minf(wy, float(water[k]))
	return wy


# Metres from corner q to the nearest cell that is not wet (searching 6 m).
func _bank_distance(q: Vector2i) -> float:
	var best := 6.0
	var p := Vector2(q) * CELL
	for dz in range(-6, 6):
		for dx in range(-6, 6):
			var k := q + Vector2i(dx, dz)
			if floor_y.has(k):
				continue
			var lo := Vector2(k) * CELL
			var c := Vector2(clampf(p.x, lo.x, lo.x + CELL), clampf(p.y, lo.y, lo.y + CELL))
			best = minf(best, p.distance_to(c))
	return best


func _corner_normal(q: Vector2i) -> Vector3:
	var h: float = bed[q]
	var l: float = bed.get(q - Vector2i(1, 0), h)
	var r: float = bed.get(q + Vector2i(1, 0), h)
	var u: float = bed.get(q - Vector2i(0, 1), h)
	var d: float = bed.get(q + Vector2i(0, 1), h)
	return Vector3(l - r, 2.0 * CELL, u - d).normalized()


func _build_bed() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/water_bed.gdshader")
	var tex := "res://assets/thirdparty/polyhaven/textures/"
	mat.set_shader_parameter("sand_alb", load(tex + "damp_beach_sand/damp_beach_sand_2k_diffuse.jpg"))
	mat.set_shader_parameter("sand_nrm", load(tex + "damp_beach_sand/damp_beach_sand_2k_normal.jpg"))
	mat.set_shader_parameter("gravel_alb", load(tex + "bicolour_gravel/bicolour_gravel_2k_diffuse.jpg"))
	mat.set_shader_parameter("gravel_nrm", load(tex + "bicolour_gravel/bicolour_gravel_2k_normal.jpg"))
	mat.set_shader_parameter("mud_alb", load(tex + "brown_mud_02/brown_mud_02_2k_diffuse.jpg"))
	mat.set_shader_parameter("mud_nrm", load(tex + "brown_mud_02/brown_mud_02_2k_normal.jpg"))
	mat.set_shader_parameter("noise_tex", load("res://assets/textures/noise_rgba.png"))
	var chunks := {}
	for k: Vector2i in floor_y:
		var ck := Vector2i(floori(float(k.x) / CHUNK), floori(float(k.y) / CHUNK))
		if not chunks.has(ck):
			chunks[ck] = []
		(chunks[ck] as Array).append(k)
	var body := StaticBody3D.new()
	body.name = "Water bed collision"
	add_child(body)
	for ck: Vector2i in chunks:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var index := {}
		var faces := PackedVector3Array()
		for k: Vector2i in chunks[ck]:
			var ids: Array = []
			for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var q: Vector2i = k + d
				if not index.has(q):
					index[q] = index.size()
					var dist: float = reach.get(q, 0.0)
					var y: float = bed[q]
					var wy: float = water.get(k, y)
					# gravel along the banks and the shallows, silt where it is wide and still
					var gravel := clampf(1.0 - dist / 1.4, 0.0, 1.0)
					var silt := clampf((dist - 2.0) / 3.0, 0.0, 1.0)
					st.set_color(Color(gravel, silt, clampf((wy - y) / 1.5, 0.0, 1.0), 1.0))
					st.set_normal(_corner_normal(q))
					st.set_uv(Vector2(float(q.x), float(q.y)) * CELL)
					st.add_vertex(Vector3(float(q.x) * CELL, y, float(q.y) * CELL))
				ids.append(index[q])
			# two triangles, clockwise seen from above (Godot's front face): a
			# back face would be lit with its normal flipped, from below
			for tri in [[0, 1, 2], [0, 2, 3]]:
				for j in tri:
					st.add_index(ids[j])
			var p0 := Vector3(float(k.x) * CELL, float(bed[k]), float(k.y) * CELL)
			var p1 := Vector3(float(k.x + 1) * CELL, float(bed[k + Vector2i(1, 0)]), float(k.y) * CELL)
			var p2 := Vector3(float(k.x + 1) * CELL, float(bed[k + Vector2i(1, 1)]), float(k.y + 1) * CELL)
			var p3 := Vector3(float(k.x) * CELL, float(bed[k + Vector2i(0, 1)]), float(k.y + 1) * CELL)
			faces.append_array(PackedVector3Array([p0, p1, p2, p0, p2, p3]))
		st.generate_tangents()
		var mi := MeshInstance3D.new()
		mi.name = "Bed %d,%d" % [ck.x, ck.y]
		mi.mesh = st.commit()
		mi.material_override = mat
		mi.set_meta("realism_keep", true)
		add_child(mi)
		var cs := CollisionShape3D.new()
		var sh := ConcavePolygonShape3D.new()
		sh.backface_collision = true
		sh.set_faces(faces)
		cs.shape = sh
		body.add_child(cs)


# ---------------------------------------------------------------- dressing

# Called with ValleyDressing.plant (the world flora library exists by then).
func dress() -> void:
	if floor_y.is_empty():
		return
	var wf = game.get("world_flora")
	if wf == null:
		return
	wf._ensure_library()
	var lib: Dictionary = wf._lib
	var groups := {} # kind|variant -> transforms
	for k: Vector2i in floor_y:
		var cx := (float(k.x) + _rng.randf()) * CELL
		var cz := (float(k.y) + _rng.randf()) * CELL
		var y := height(cx, cz)
		var wy: float = water[k]
		var q := Vector2i(roundi(cx / CELL), roundi(cz / CELL))
		var dist: float = reach.get(q, 0.0)
		# tufts at the waterline: their roots in the shallow edge, blades out of the water
		if dist < 0.5 and wy - y < 0.45 and _rng.randf() < 0.45:
			var reeds := _rng.randf() < 0.35
			_add(groups, lib, 42 if reeds else 40, Vector3(cx, y - 0.03, cz), _rng.randf_range(0.45, 0.8) if reeds else _rng.randf_range(0.3, 0.55))
		# pebbles on the bottom, thicker on the gravel by the banks
		if _rng.randf() < (0.22 if dist < 1.2 else 0.07):
			_add(groups, lib, 33, Vector3(cx, y - 0.04, cz), _rng.randf_range(0.18, 0.42), 0.4)
	for key: String in groups:
		var g: Dictionary = groups[key]
		var entry: Dictionary = (lib[g.kind] as Array)[g.variant]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = entry.get("lod0")
		var xfs: Array = g.xfs
		mm.instance_count = xfs.size()
		var o: Vector3 = g.origin
		for i in xfs.size():
			var xf: Transform3D = xfs[i]
			mm.set_instance_transform(i, Transform3D(xf.basis, xf.origin - o))
			var tint := _rng.randf()
			mm.set_instance_custom_data(i, Color(tint, tint, tint, 1.0))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "bed_%s" % key.replace("|", "_")
		mmi.multimesh = mm
		mmi.position = o
		if entry.get("mat0") != null:
			mmi.material_override = entry.get("mat0")
		var rock: bool = int(g.kind) == 33
		mmi.visibility_range_end = PEBBLE_END if rock else TUFT_END
		mmi.visibility_range_end_margin = 8.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)


func _add(groups: Dictionary, lib: Dictionary, kind: int, p: Vector3, s: float, tilt := 0.0) -> void:
	var arr: Array = lib.get(kind, [])
	if arr.is_empty():
		return
	var variant := _rng.randi() % arr.size()
	var tile := Vector2i(floori(p.x / 64.0), floori(p.z / 64.0))
	var key := "%d|%d|%d|%d" % [kind, variant, tile.x, tile.y]
	if not groups.has(key):
		groups[key] = {"kind": kind, "variant": variant, "origin": Vector3((float(tile.x) + 0.5) * 64.0, 0.0, (float(tile.y) + 0.5) * 64.0), "xfs": []}
	var basis := Basis(Vector3.UP, _rng.randf() * TAU)
	if tilt > 0.0:
		basis = Basis.from_euler(Vector3(_rng.randf_range(-tilt, tilt), _rng.randf() * TAU, _rng.randf_range(-tilt, tilt)))
	(groups[key].xfs as Array).append(Transform3D(basis.scaled(Vector3.ONE * s), p))
