extends RefCounted
# game/world/MeshyFit.gd — a Meshy model (assets/meshy/<group>/<name>.glb, made
# by tools/meshy_assets.py) fitted into the game: turned so its front faces +z,
# scaled to its real size, standing on y = 0 and centred in x / z, with parts
# cut away (bogies and wheels the game draws and turns itself), baked into one
# ArrayMesh with its own textured material (distance LODs: `lod_mesh`,
# `add_lods`). The fit of each model is data: assets/meshy/fit.json, measured
# on the sheets of tools/meshy/make_sheets.py:
#   "front": "+x" | "-x" | "+z" | "-z"  the model axis that is the front;
#   "size": [w, h, l]  metres after turning (0 = keep the others' scale);
#   "cut": [[x0, x1, y0, y1, z0, z1], ...]  boxes (or the shapes of `_in_cut`)
#          in the model's own units: the triangles whose centre is inside leave
#          the body and become that cut's piece (a wheel, a fork, a saddle);
#   "lift": metres added to y after grounding (the wheels the game adds).
# Colliders come from the same fitted geometry (`hull_boxes`, `convex`), never
# from hand-typed sizes, so what you see is what you bump into.

const DIR := "res://assets/meshy/"
const FIT := "res://assets/meshy/fit.json"

static var _spec := {}
static var _cache := {}


static func specs() -> Dictionary:
	if _spec.is_empty() and FileAccess.file_exists(FIT):
		var d = JSON.parse_string(FileAccess.get_file_as_string(FIT))
		if d is Dictionary:
			_spec = d
	return _spec


static func spec(name: String) -> Dictionary:
	return specs().get(name, {})


static func path_of(name: String) -> String:
	return DIR + str(spec(name).get("group", "")) + "/" + name + ".glb"


# True when the model is fitted (in fit.json) and its glb is in the project.
static func has(name: String) -> bool:
	return not spec(name).is_empty() and ResourceLoader.exists(path_of(name))


static func _source(name: String) -> Array:
	return _source_at(path_of(name))


static func _source_at(path: String) -> Array:
	var ps = load(path)
	if ps == null:
		return []
	var root: Node = ps.instantiate() if ps is PackedScene else null
	if root == null:
		return []
	var found: Array = []
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			found.append(n)
		for c in n.get_children():
			stack.append(c)
	var out: Array = []
	for mi: MeshInstance3D in found:
		var xf: Transform3D = Transform3D.IDENTITY
		var p: Node = mi
		while p != null and p != root:
			if p is Node3D:
				xf = (p as Node3D).transform * xf
			p = p.get_parent()
		for si in mi.mesh.get_surface_count():
			var mat: Material = mi.get_active_material(si)
			out.append([mi.mesh.surface_get_arrays(si), mat, xf])
	root.free()
	return out


static func _yaw_of(front: String) -> float:
	match front:
		"+x":
			return -PI * 0.5
		"-x":
			return PI * 0.5
		"-z":
			return PI
	return 0.0


# {mesh: ArrayMesh (LODs), material, aabb: AABB, points: PackedVector3Array
# (the fitted vertices, for colliders), scale: Vector3} or {} when the model is missing.
static func fitted(name: String) -> Dictionary:
	if _cache.has(name):
		return _cache[name]
	if not has(name):
		return {}
	var sp := spec(name)
	var parts := _source(name)
	if parts.is_empty():
		return {}
	var rot := Basis(Vector3.UP, _yaw_of(str(sp.get("front", "+z"))))
	var cuts: Array = sp.get("cut", [])
	# pass 1: the turned bounds of what is kept
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for part in parts:
		var arr: Array = part[0]
		var xf: Transform3D = part[2]
		for v: Vector3 in arr[Mesh.ARRAY_VERTEX]:
			var w := rot * (xf * v)
			lo = lo.min(w)
			hi = hi.max(w)
	var dims := hi - lo
	var want: Array = sp.get("size", [0, 0, 0])
	var sc := Vector3.ONE
	var known: Array = []
	for a in 3:
		if float(want[a]) > 0.0:
			sc[a] = float(want[a]) / maxf(dims[a], 1e-6)
			known.append(sc[a])
	var mean := 1.0
	if not known.is_empty():
		mean = 0.0
		for k in known:
			mean += float(k)
		mean /= known.size()
	for a in 3:
		if float(want[a]) <= 0.0:
			sc[a] = mean
	var centre := Vector3((lo.x + hi.x) * 0.5, lo.y, (lo.z + hi.z) * 0.5)
	var lift := float(sp.get("lift", 0.0))
	var mesh := ArrayMesh.new()
	var mat: Material = null
	var pts := PackedVector3Array()
	var blo := Vector3(INF, INF, INF)
	var bhi := -blo
	for part in parts:
		var arr: Array = (part[0] as Array).duplicate()
		var xf: Transform3D = part[2]
		var src: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var verts := PackedVector3Array()
		verts.resize(src.size())
		for i in src.size():
			var w := rot * (xf * src[i]) - centre
			verts[i] = Vector3(w.x * sc.x, w.y * sc.y + lift, w.z * sc.z)
		var normals = arr[Mesh.ARRAY_NORMAL]
		if normals is PackedVector3Array and (normals as PackedVector3Array).size() == src.size():
			var nn := PackedVector3Array()
			nn.resize(src.size())
			for i in src.size():
				var n := rot * (xf.basis * (normals as PackedVector3Array)[i])
				nn[i] = Vector3(n.x / sc.x, n.y / sc.y, n.z / sc.z).normalized()
			arr[Mesh.ARRAY_NORMAL] = nn
		arr[Mesh.ARRAY_TANGENT] = null # Meshy materials have no normal map (only albedo)
		var idx = arr[Mesh.ARRAY_INDEX]
		var ind := PackedInt32Array()
		if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
			ind = idx
		else:
			ind.resize(src.size())
			for i in src.size():
				ind[i] = i
		var keep := PackedInt32Array()
		for t in range(0, ind.size() - 2, 3):
			var a := ind[t]
			var b := ind[t + 1]
			var c := ind[t + 2]
			if not cuts.is_empty():
				var pa: Vector3 = xf * src[a]
				var pb: Vector3 = xf * src[b]
				var pc: Vector3 = xf * src[c]
				if _tri_cut(pa, pb, pc, cuts) >= 0:
					continue
			keep.append(a)
			keep.append(b)
			keep.append(c)
			for vi in [a, b, c]:
				blo = blo.min(verts[vi])
				bhi = bhi.max(verts[vi])
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_INDEX] = keep
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var m: Material = part[1]
		if m is BaseMaterial3D:
			m = (m as BaseMaterial3D).duplicate()
			(m as BaseMaterial3D).texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			(m as BaseMaterial3D).roughness = float(sp.get("roughness", 0.75))
			(m as BaseMaterial3D).metallic = 0.0
		mesh.surface_set_material(mesh.get_surface_count() - 1, m)
		if mat == null:
			mat = m
		for k in keep:
			pts.append(verts[k])
	# no Godot auto-LOD: it barely simplifies these meshes and dents what it
	# does (seen on the sedan and bus); the far models are `lod_mesh` / `add_lods`
	var out := {"mesh": mesh, "material": mat, "aabb": AABB(blo, bhi - blo), "points": pts, "scale": sc, "rot": rot, "centre": centre, "lift": lift, "pieces": _pieces(parts, cuts, rot, centre, sc, lift)}
	_cache[name] = out
	return out


# Is model-space point `p` inside cut `cut`: a box [x0, x1, y0, y1, z0, z1], or
# a dictionary (any of them may carry "z": [z0, z1], the model-z band it holds):
#   {"cyl": [x, y, r]}  a disc round the model's z axis (a wheel: the tyre and
#       rim only, so a fork or swingarm beside it stays on the body), with
#       optional "r0" (a ring: r0 .. r) and "ang": [a0, a1] (degrees from +x
#       toward +y: a mudguard's arc);
#   {"half": [x, y, nx, ny], "off": d}  the side of a line in the x-y plane
#       the normal points to, shifted back by d (a fork and bars in front of
#       the head tube);
#   {"seg": [x0, y0, x1, y1, r]}  a tube round a segment in the x-y plane;
#   {"any": [cuts], "not": [cuts]}  in any of these and none of those;
#   {"big": a}  a triangle of at least this area (model units²) that is not a
#       face along x or y (a side, top or bottom): a generator's stray flaps
#       across a bookcase's front, with "z" to keep it to the front.
static func _in_cut(p: Vector3, cut, area := 0.0, n := Vector3.ZERO) -> bool:
	if cut is Array:
		var box: Array = cut
		return p.x >= float(box[0]) and p.x <= float(box[1]) and p.y >= float(box[2]) and p.y <= float(box[3]) and p.z >= float(box[4]) and p.z <= float(box[5])
	var d: Dictionary = cut
	if d.has("z") and (p.z < float(d.z[0]) or p.z > float(d.z[1])):
		return false
	if d.has("big"):
		return area >= float(d.big) and absf(n.x) < 0.95 and absf(n.y) < 0.95
	if d.has("any"):
		var hit := false
		for c in d.any:
			if _in_cut(p, c, area, n):
				hit = true
				break
		if not hit:
			return false
		for c in d.get("not", []):
			if _in_cut(p, c, area, n):
				return false
		return true
	if d.has("cyl"):
		var c: Array = d.cyl
		var v := Vector2(p.x - float(c[0]), p.y - float(c[1]))
		var r := v.length()
		if r > float(c[2]) or r < float(d.get("r0", 0.0)):
			return false
		if d.has("ang"):
			var a := rad_to_deg(v.angle())
			var a0 := float(d.ang[0])
			var a1 := float(d.ang[1])
			return fposmod(a - a0, 360.0) <= fposmod(a1 - a0, 360.0)
		return true
	if d.has("half"):
		var h: Array = d.half
		var hn := Vector2(float(h[2]), float(h[3])).normalized()
		return (Vector2(p.x, p.y) - Vector2(float(h[0]), float(h[1]))).dot(hn) >= -float(d.get("off", 0.0))
	if d.has("seg"):
		var g: Array = d.seg
		var a := Vector2(float(g[0]), float(g[1]))
		var b := Vector2(float(g[2]), float(g[3]))
		var q := Vector2(p.x, p.y)
		var t := clampf((q - a).dot(b - a) / maxf((b - a).length_squared(), 1e-9), 0.0, 1.0)
		return q.distance_to(a.lerp(b, t)) <= float(g[4])
	return false


# The cut a model-space point belongs to: the first one that holds it (so a
# wheel listed before the fork keeps its spokes), or -1.
static func _cut_of(p: Vector3, cuts: Array, area := 0.0, n := Vector3.ZERO) -> int:
	for i in cuts.size():
		if _in_cut(p, cuts[i], area, n):
			return i
	return -1


# The cut a model-space triangle goes to, or -1. A wheel ("cyl") takes a
# triangle only when all three corners are inside its disc and band: a sliver
# from the tyre to the wheel arch, or a mudguard's lip, stays on the body
# instead of spinning with the wheel as a shard.
static func _tri_cut(pa: Vector3, pb: Vector3, pc: Vector3, cuts: Array) -> int:
	var mc := (pa + pb + pc) / 3.0
	var cr := (pb - pa).cross(pc - pa)
	var area := cr.length() * 0.5
	var n := cr.normalized()
	for i in cuts.size():
		var cut = cuts[i]
		if not _in_cut(mc, cut, area, n):
			continue
		if cut is Dictionary and (cut as Dictionary).has("cyl") and not (_in_cut(pa, cut) and _in_cut(pb, cut) and _in_cut(pc, cut)):
			continue
		return i
	return -1


# The cut-away parts as their own meshes (a bogie, a wheel): for each "cut" box
# the triangles inside it, fitted like the body, with their origin moved to the
# piece's own centre (x / z of its bounds, y of the box's middle for a wheel's
# axle) so the game can turn or spin it there. [{mesh, centre: Vector3}, ...]
static func _pieces(parts: Array, cuts: Array, rot: Basis, centre: Vector3, sc: Vector3, lift: float) -> Array:
	var out: Array = []
	# a piece keeps its own shape round: its length (z) takes the height's scale,
	# so a wheel or a bogie on a body stretched lengthwise is not drawn oval
	var psc := Vector3(sc.x, sc.y, sc.y)
	for ci in cuts.size():
		var cut = cuts[ci]
		var tris: Array = []
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		var mat: Material = null
		for part in parts:
			var arr: Array = part[0]
			var xf: Transform3D = part[2]
			var src: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var uv = arr[Mesh.ARRAY_TEX_UV]
			var nrm = arr[Mesh.ARRAY_NORMAL]
			var idx = arr[Mesh.ARRAY_INDEX]
			var ind: PackedInt32Array = idx if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0 else PackedInt32Array(range(src.size()))
			for t in range(0, ind.size() - 2, 3):
				var pa: Vector3 = xf * src[ind[t]]
				var pb: Vector3 = xf * src[ind[t + 1]]
				var pc: Vector3 = xf * src[ind[t + 2]]
				if _tri_cut(pa, pb, pc, cuts) != ci:
					continue
				var tri: Array = []
				for k in 3:
					var vi: int = ind[t + k]
					var w := rot * (xf * src[vi]) # turned, model units
					lo = lo.min(w)
					hi = hi.max(w)
					var n := Vector3.UP
					if nrm is PackedVector3Array and (nrm as PackedVector3Array).size() > vi:
						n = rot * (xf.basis * (nrm as PackedVector3Array)[vi])
					tri.append([w, (uv as PackedVector2Array)[vi] if uv is PackedVector2Array and (uv as PackedVector2Array).size() > vi else Vector2.ZERO, n])
				tris.append(tri)
			if mat == null:
				mat = part[1]
		if tris.is_empty():
			out.append({})
			continue
		var cr := (lo + hi) * 0.5 # the piece's centre, turned model units
		if cut is Dictionary and (cut as Dictionary).has("pivot"):
			var pv: Array = cut.pivot
			cr = rot * Vector3(float(pv[0]), float(pv[1]), float(pv[2])) # a fork turns round its steering axis
		elif cut is Dictionary and (cut as Dictionary).has("cyl"):
			var ax: Array = cut.cyl
			var zb: Array = cut.get("z", [0.0, 0.0])
			cr = rot * Vector3(float(ax[0]), float(ax[1]), (float(zb[0]) + float(zb[1])) * 0.5) # a wheel turns round its axle
		var d := cr - centre
		if cut is Dictionary and (cut as Dictionary).has("shift"):
			var sh: Array = cut.shift
			d += rot * Vector3(float(sh[0]), float(sh[1]), float(sh[2])) # drawn this far from where it was modelled
		var c := Vector3(d.x * sc.x, d.y * sc.y + lift, d.z * sc.z) # where it sits on the fitted body
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for tri: Array in tris:
			for k in 3:
				var n: Vector3 = tri[k][2]
				st.set_normal(Vector3(n.x / psc.x, n.y / psc.y, n.z / psc.z).normalized())
				st.set_uv(tri[k][1])
				st.add_vertex(((tri[k][0] as Vector3) - cr) * psc)
		var m: Material = mat
		if m is BaseMaterial3D:
			m = (m as BaseMaterial3D).duplicate()
			(m as BaseMaterial3D).texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			(m as BaseMaterial3D).metallic = 0.0
		st.set_material(m)
		out.append({"mesh": st.commit(), "centre": c, "size": (hi - lo) * psc})
	return out


# A distance LOD of a fitted model (tools/meshy/make_lods.py: the shape
# simplified, its colour baked onto UVs of its own: assets/meshy/<group>/lod/
# <name>_l<level>.glb + .png): fitted with the full model's own turn, centre and
# scale, drawn with a copy of its material wearing the baked texture (the same
# shader, so nothing new compiles). null when there is none (Godot's own LOD
# pass can't simplify these meshes: their UV atlas splits nearly every vertex).
static func lod_mesh(name: String, level: int) -> ArrayMesh:
	var key := "%s#l%d" % [name, level]
	if _cache.has(key):
		return _cache[key]
	var f := fitted(name)
	var path := DIR + str(spec(name).get("group", "")) + "/lod/%s_l%d.glb" % [name, level]
	if f.is_empty() or not ResourceLoader.exists(path):
		_cache[key] = null
		return null
	var rot: Basis = f.rot
	var centre: Vector3 = f.centre
	var sc: Vector3 = f.scale
	var lift := float(f.lift)
	var mat: Material = f.material
	var png := path.get_basename() + ".png"
	if mat is BaseMaterial3D and ResourceLoader.exists(png):
		mat = (mat as BaseMaterial3D).duplicate()
		(mat as BaseMaterial3D).albedo_texture = load(png) # Meshy materials carry only an albedo map
	var mesh := ArrayMesh.new()
	for part in _source_at(path):
		var arr: Array = (part[0] as Array).duplicate()
		var xf: Transform3D = part[2]
		var src: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var verts := PackedVector3Array()
		verts.resize(src.size())
		for i in src.size():
			var w := rot * (xf * src[i]) - centre
			verts[i] = Vector3(w.x * sc.x, w.y * sc.y + lift, w.z * sc.z)
		arr[Mesh.ARRAY_VERTEX] = verts
		var normals = arr[Mesh.ARRAY_NORMAL]
		if normals is PackedVector3Array and (normals as PackedVector3Array).size() == src.size():
			var nn := PackedVector3Array()
			nn.resize(src.size())
			for i in src.size():
				var n := rot * (xf.basis * (normals as PackedVector3Array)[i])
				nn[i] = Vector3(n.x / sc.x, n.y / sc.y, n.z / sc.z).normalized()
			arr[Mesh.ARRAY_NORMAL] = nn
		arr[Mesh.ARRAY_TANGENT] = null
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	_cache[key] = mesh
	return mesh


# The distance LODs of a fitted model as children of `parent` (L1 from `near`
# to `mid` metres, L2 past it), or false when it has none; the caller ends its
# full model, and the parts it turns itself, at `near`.
static func add_lods(name: String, parent: Node3D, near: float, mid: float, margin := 5.0) -> bool:
	var l1 := lod_mesh(name, 1)
	var l2 := lod_mesh(name, 2)
	if l1 == null or l2 == null:
		return false
	for lv: Array in [[l1, near, mid, "Lod1"], [l2, mid, 0.0, "Lod2"]]:
		var mi := MeshInstance3D.new()
		mi.name = lv[3]
		mi.mesh = lv[0]
		mi.set_meta("realism_keep", true)
		mi.visibility_range_begin = float(lv[1]) - margin
		mi.visibility_range_begin_margin = margin
		mi.visibility_range_end = float(lv[2])
		mi.visibility_range_end_margin = margin if float(lv[2]) > 0.0 else 0.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if float(lv[2]) <= 0.0:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
	return true


# A point given in the model's own units (a saddle, a crank axle measured on the
# sheets) where it sits on the fitted model.
static func at(name: String, p: Vector3) -> Vector3:
	var f := fitted(name)
	if f.is_empty():
		return p
	var sc: Vector3 = f.scale
	var w: Vector3 = (f.rot as Basis) * p - (f.centre as Vector3)
	return Vector3(w.x * sc.x, w.y * sc.y + float(f.lift), w.z * sc.z)


# A MeshInstance3D of the fitted model (its own textured material kept: Realism
# leaves it alone), or null when the model is missing.
static func instance(name: String) -> MeshInstance3D:
	var f := fitted(name)
	if f.is_empty():
		return null
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = f.mesh
	mi.set_meta("realism_keep", true)
	return mi


# Colliders from the fitted geometry: the model sliced into `nz` pieces along
# its length (z) and `ny` bands of height; each cell's box is the bounds of the
# vertices in it (so a cab and a lower cargo bed get their own heights, a
# bonnet slopes in steps). Empty cells are skipped. Returns [[centre, size], ...].
static func hull_boxes(name: String, nz := 4, ny := 2, shrink := 0.02, min_size := 0.05) -> Array:
	var f := fitted(name)
	if f.is_empty():
		return []
	return boxes_of(f.points, f.aabb, nz, ny, shrink, min_size)


# The same slicing over any points (a cut-away piece's vertices placed on the body).
static func boxes_of(pts: PackedVector3Array, bb: AABB, nz := 4, ny := 2, shrink := 0.02, min_size := 0.05) -> Array:
	var out: Array = []
	for iz in nz:
		var z0 := bb.position.z + bb.size.z * float(iz) / nz
		var z1 := bb.position.z + bb.size.z * float(iz + 1) / nz
		for iy in ny:
			var y0 := bb.position.y + bb.size.y * float(iy) / ny
			var y1 := bb.position.y + bb.size.y * float(iy + 1) / ny
			var lo := Vector3(INF, INF, INF)
			var hi := -lo
			var n := 0
			for p in pts:
				if p.z >= z0 and p.z <= z1 and p.y >= y0 and p.y <= y1:
					lo = lo.min(p)
					hi = hi.max(p)
					n += 1
			if n < 12:
				continue
			# the cell spans its whole slab in z / y (no gaps between neighbours), its
			# own x; the outermost slabs keep their own faces (a ground floor is not
			# walled out to the balconies over it, a roof not lifted to the next band)
			lo.z = z0 if iz > 0 else lo.z
			hi.z = z1 if iz < nz - 1 else hi.z
			lo.y = y0 if iy > 0 else lo.y
			hi.y = y1 if iy < ny - 1 else hi.y
			var size := (hi - lo) - Vector3.ONE * shrink * 2.0
			if size.x <= min_size or size.y <= min_size or size.z <= min_size:
				continue
			out.append([(lo + hi) * 0.5, size])
	return out


# A piece's vertices where they sit on the fitted body (its mesh is drawn round
# its own centre), and their bounds: [points, AABB].
static func piece_points(pc: Dictionary) -> Array:
	var pts := PackedVector3Array()
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	var m: Mesh = pc.get("mesh")
	if m == null:
		return [pts, AABB()]
	var c: Vector3 = pc.centre
	for si in m.get_surface_count():
		for v: Vector3 in m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
			var w := v + c
			pts.append(w)
			lo = lo.min(w)
			hi = hi.max(w)
	return [pts, AABB(lo, hi - lo)]


# The colliders of a fitted model as [[Transform3D, Shape3D], ...] in its own
# frame, by its fit.json "collide": {"kind": "boxes", "nz", "ny"} (the default:
# `hull_boxes`), {"kind": "cyl"} (a round thing: a basket boat, a jar) or
# {"kind": "convex"}.
static func shapes(name: String) -> Array:
	var key := name + "#shapes" # in the model's own frame: one list serves every placement
	if _cache.has(key):
		return _cache[key]
	var f := fitted(name)
	if f.is_empty():
		return []
	var c: Dictionary = spec(name).get("collide", {})
	var bb: AABB = f.aabb
	var out: Array = []
	match str(c.get("kind", "boxes")):
		"cyl":
			var cyl := CylinderShape3D.new()
			cyl.radius = maxf(bb.size.x, bb.size.z) * 0.5 * float(c.get("r", 1.0))
			cyl.height = bb.size.y * float(c.get("h", 1.0))
			out.append([Transform3D(Basis.IDENTITY, Vector3(bb.get_center().x, bb.position.y + cyl.height * 0.5, bb.get_center().z)), cyl])
		"convex":
			out.append([Transform3D.IDENTITY, convex(name)])
		_:
			for b: Array in hull_boxes(name, int(c.get("nz", 4)), int(c.get("ny", 2)), float(c.get("shrink", 0.02)), float(c.get("min", 0.05))):
				var box := BoxShape3D.new()
				box.size = b[1]
				out.append([Transform3D(Basis.IDENTITY, b[0]), box])
	_cache[key] = out
	return out


# Loads, fits and slices the colliders of these models now (on the main thread,
# at setup), so a streamed cell that places one later only instances it. The
# cache is a plain static dictionary: never fill it from a worker thread.
static func warm(names: Array) -> void:
	for n in names:
		if has(String(n)):
			shapes(String(n))
			lod_mesh(String(n), 1)
			lod_mesh(String(n), 2)


# One convex collider wrapping the fitted model (furniture, small props).
static func convex(name: String) -> Shape3D:
	var f := fitted(name)
	if f.is_empty():
		return null
	return (f.mesh as ArrayMesh).create_convex_shape(true, false) # the real hull of every vertex
