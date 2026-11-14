extends RefCounted
# Small procedural mesh builder: ring lofts and ellipsoids with outward
# (Godot clockwise) winding and smooth normals.

const SEG := 16

var pos := PackedVector3Array()
var idx := PackedInt32Array()

# Flip any triangle in [from, idx.size()) whose normal points toward `inner`.
func _orient(from: int, inner: Callable) -> void:
	for i in range(from, idx.size(), 3):
		var a := pos[idx[i]]
		var b := pos[idx[i + 1]]
		var c := pos[idx[i + 2]]
		var n := (b - a).cross(c - a)
		var centroid := (a + b + c) / 3.0
		# Godot treats clockwise triangles as front faces
		if n.dot(centroid - inner.call(i, centroid)) > 0.0:
			var swap := idx[i + 1]
			idx[i + 1] = idx[i + 2]
			idx[i + 2] = swap

func ring_loft(rings: Array, cap_start: bool, cap_end: bool) -> void:
	# rings: [centre: Vector3, a: Vector3, b: Vector3]; ring = c + a cos t + b sin t
	var first_tri := idx.size()
	var base := pos.size()
	for r in rings:
		for i in SEG:
			var t := float(i) / float(SEG) * TAU
			pos.append(r[0] + r[1] * cos(t) + r[2] * sin(t))
	for k in rings.size() - 1:
		for i in SEG:
			var j := (i + 1) % SEG
			var a := base + k * SEG + i
			var b := base + k * SEG + j
			var c := base + (k + 1) * SEG + i
			var d := base + (k + 1) * SEG + j
			idx.append_array([a, c, b, b, c, d])
	if cap_start:
		var centre := pos.size()
		pos.append(rings[0][0])
		for i in SEG:
			idx.append_array([centre, base + i, base + (i + 1) % SEG])
	if cap_end:
		var centre := pos.size()
		pos.append(rings[-1][0])
		var last := base + (rings.size() - 1) * SEG
		for i in SEG:
			idx.append_array([centre, last + (i + 1) % SEG, last + i])
	var centres: Array[Vector3] = []
	for r in rings:
		centres.append(r[0])
	_orient(first_tri, func(_tri: int, p: Vector3) -> Vector3:
		# nearest point on the loft's centre polyline
		var best := centres[0]
		var best_d := INF
		for k in centres.size() - 1:
			var q := Geometry3D.get_closest_point_to_segment(p, centres[k], centres[k + 1])
			var d := q.distance_squared_to(p)
			if d < best_d:
				best_d = d
				best = q
		if best.is_equal_approx(centres[0]) and centres.size() > 1:
			best = centres[0] + (centres[0] - centres[1]).normalized() * -0.001
		elif best.is_equal_approx(centres[-1]) and centres.size() > 1:
			best = centres[-1] + (centres[-1] - centres[-2]).normalized() * -0.001
		return best)

func vertical(profile: Array, offset: Vector3 = Vector3.ZERO, caps := true) -> void:
	# profile: [y, rx, rz, z_shift]
	var rings := []
	for p in profile:
		rings.append([offset + Vector3(0.0, p[0], p[3] if p.size() > 3 else 0.0), Vector3(p[1], 0.0, 0.0), Vector3(0.0, 0.0, p[2])])
	ring_loft(rings, caps, caps)

func ellipsoid(c: Vector3, r: Vector3, keep: Callable = Callable()) -> void:
	var rows := 10
	var first_tri := idx.size()
	var base := pos.size()
	for y in rows + 1:
		var v := float(y) / float(rows) * PI
		for i in SEG:
			var t := float(i) / float(SEG) * TAU
			pos.append(c + Vector3(sin(v) * cos(t) * r.x, cos(v) * r.y, sin(v) * sin(t) * r.z))
	for y in rows:
		for i in SEG:
			var j := (i + 1) % SEG
			var a := base + y * SEG + i
			var b := base + y * SEG + j
			var cc := base + (y + 1) * SEG + i
			var d := base + (y + 1) * SEG + j
			if keep.is_valid() and not keep.call(pos[a] - c):
				continue
			idx.append_array([a, b, cc, b, d, cc])
	_orient(first_tri, func(_tri: int, _p: Vector3) -> Vector3: return c)

func to_arrays() -> Array:
	var nrm := PackedVector3Array()
	nrm.resize(pos.size())
	for i in range(0, idx.size(), 3):
		var n := (pos[idx[i + 2]] - pos[idx[i]]).cross(pos[idx[i + 1]] - pos[idx[i]])
		nrm[idx[i]] += n
		nrm[idx[i + 1]] += n
		nrm[idx[i + 2]] += n
	for i in nrm.size():
		nrm[i] = nrm[i].normalized() if nrm[i].length_squared() > 1e-12 else Vector3.UP
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_INDEX] = idx
	return arrays
