extends RefCounted
# game/world/WaterBanks.gd — the scene export gave each rock along the canal
# and stream banks a 1.5 m box collider, much bigger than the drawn rock, so
# the boxes reached out over the water and the child stood on an invisible
# box top just above the surface ("standing on the water"). At start every
# box under scene_root/Collision that overlaps water cells (the 1 m water map
# of ValleyDressing) is split per cell column: dry runs keep the full box,
# runs over water are cut to WADE m under the surface (so the child wades
# there) or dropped. Thin posts (narrower than MIN_SIZE) and disabled boxes
# are left alone; bridges are not under Collision. Where WaterBed has laid a
# lower bed, it runs this again with `tops` (cell -> highest top allowed) so
# no box under the water stands above the new bed.

const WADE := 0.25 # m under the water surface the cut tops end
const MIN_SIZE := 0.6 # m: narrower boxes are posts, not rocks


# Splits the overlapping boxes under `root`. Returns [boxes changed, pieces made].
static func fix(root: Node, water: Dictionary, cell := 1.0, tops := {}) -> Array:
	if root == null or water.is_empty():
		return [0, 0]
	var changed := 0
	var made := 0
	for body in root.get_children():
		if not (body is StaticBody3D) or body.is_queued_for_deletion():
			continue # (a box an earlier pass this frame already replaced)
		var cs: CollisionShape3D = null
		for c in body.get_children():
			if c is CollisionShape3D:
				cs = c
				break
		if cs == null or cs.disabled or not (cs.shape is BoxShape3D) or (body as Node3D).rotation.length() > 0.001:
			continue
		var size: Vector3 = (cs.shape as BoxShape3D).size
		if minf(size.x, size.z) < MIN_SIZE:
			continue
		var c3: Vector3 = (body as Node3D).position + cs.position
		var lo := c3 - size * 0.5
		var hi := c3 + size * 0.5
		var pieces := split(lo, hi, water, cell, tops)
		if pieces.is_empty():
			continue # touches no water
		changed += 1
		for p in pieces:
			var nb := StaticBody3D.new()
			nb.collision_layer = (body as StaticBody3D).collision_layer
			nb.collision_mask = (body as StaticBody3D).collision_mask
			var ns := CollisionShape3D.new()
			var bx := BoxShape3D.new()
			bx.size = p[1] - p[0]
			ns.shape = bx
			nb.position = (p[0] + p[1]) * 0.5
			nb.add_child(ns)
			root.add_child(nb)
			made += 1
		body.queue_free()
	return [changed, made]


# The box lo..hi cut against the water map: [[lo, hi], ...], or [] when it
# touches no water cell (then it stays as it is).
static func split(lo: Vector3, hi: Vector3, water: Dictionary, cell := 1.0, tops := {}) -> Array:
	var i0 := floori(lo.x / cell)
	var i1 := floori((hi.x - 0.0001) / cell)
	var j0 := floori(lo.z / cell)
	var j1 := floori((hi.z - 0.0001) / cell)
	var wet := false
	for i in range(i0, i1 + 1):
		for j in range(j0, j1 + 1):
			var k0 := Vector2i(i, j)
			if water.has(k0) and hi.y > float(tops.get(k0, float(water[k0]) - WADE)) + 0.001:
				wet = true
	if not wet:
		return []
	var out: Array = []
	for i in range(i0, i1 + 1):
		var x0 := maxf(lo.x, i * cell)
		var x1 := minf(hi.x, (i + 1) * cell)
		if x1 - x0 < 0.001:
			continue
		var j := j0
		while j <= j1:
			var is_wet := water.has(Vector2i(i, j))
			var top := hi.y
			var k := j
			while k <= j1 and water.has(Vector2i(i, k)) == is_wet:
				if is_wet:
					top = minf(top, float(tops.get(Vector2i(i, k), float(water[Vector2i(i, k)]) - WADE)))
				k += 1
			var z0 := maxf(lo.z, j * cell)
			var z1 := minf(hi.z, k * cell)
			if z1 - z0 > 0.001 and top - lo.y > 0.05:
				out.append([Vector3(x0, lo.y, z0), Vector3(x1, top, z1)])
			j = k
	return out
