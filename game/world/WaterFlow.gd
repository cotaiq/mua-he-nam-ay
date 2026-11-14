extends RefCounted
# game/world/WaterFlow.gd — which way the valley's water runs, baked once from
# ValleyDressing's 1 m water map (cell -> surface height). Pure statics.
#
# Downstream: in every connected body of water, a geodesic distance from its
# source (the highest cells: the top of the waterfall, the head of the stream)
# over the water cells; the flow runs down that distance's gradient, so it
# follows the channel round its bends and out into side branches. Speed comes
# from the surface's fall along the flow: a still pond barely drifts, the
# stream below the fall runs. Bank distance: metres to the nearest dry cell.
# Foam source: how close the floor comes to the surface (rocks, shallows).
#
# The result is one RGBA half-float image over the water's bounds:
#   R, G  flow (m/s, world x / z)
#   B     bank distance (m, up to 8)
#   A     foam source 0..1
# read by shaders/realism_water.gdshader through flow_tex / flow_rect.

const SPEED_MIN := 0.12 # m/s: still water still creeps
const SPEED_MAX := 3.2
const SPEED_PER_SLOPE := 9.0 # m/s per unit surface slope along the flow
const BANK_MAX := 8.0
const SHALLOW := 0.6 # m: a floor this close under the surface starts to foam


# Connected bodies of water (8-neighbour) as arrays of cells.
static func bodies(water: Dictionary) -> Array:
	var seen := {}
	var out: Array = []
	for k in water:
		if seen.has(k):
			continue
		var body: Array = []
		var stack: Array = [k]
		seen[k] = true
		while not stack.is_empty():
			var c: Vector2i = stack.pop_back()
			body.append(c)
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					var n := c + Vector2i(dx, dz)
					if (dx != 0 or dz != 0) and water.has(n) and not seen.has(n):
						seen[n] = true
						stack.append(n)
		out.append(body)
	return out


# Geodesic distance (m) from the body's source cells over its water cells:
# Dijkstra on the 8-neighbour grid. The sources are the cells within 5 cm of
# the body's highest surface.
static func from_source(water: Dictionary, body: Array, cell: float) -> Dictionary:
	var top := -INF
	for c in body:
		top = maxf(top, float(water[c]))
	var dist := {}
	var open: Array = [] # [d, cell], kept sorted by insertion (binary)
	for c in body:
		if float(water[c]) >= top - 0.05:
			dist[c] = 0.0
			open.append([0.0, c])
	while not open.is_empty():
		var cur: Array = open.pop_front()
		var c: Vector2i = cur[1]
		if float(cur[0]) > float(dist.get(c, INF)):
			continue
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				if dx == 0 and dz == 0:
					continue
				var n := c + Vector2i(dx, dz)
				if not water.has(n):
					continue
				var nd := float(cur[0]) + cell * (1.41421 if dx != 0 and dz != 0 else 1.0)
				if nd < float(dist.get(n, INF)):
					dist[n] = nd
					_insert(open, [nd, n])
	return dist


static func _insert(open: Array, item: Array) -> void:
	var lo := 0
	var hi := open.size()
	while lo < hi:
		var mid := (lo + hi) >> 1
		if float(open[mid][0]) < float(item[0]):
			lo = mid + 1
		else:
			hi = mid
	open.insert(lo, item)


# Distance (m) from each water cell to the nearest dry cell (two-pass chamfer).
static func bank_distance(water: Dictionary, cell: float) -> Dictionary:
	var d := {}
	for k in water:
		var edge := false
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				if not water.has(k + Vector2i(dx, dz)):
					edge = true
		d[k] = 0.5 * cell if edge else BANK_MAX
	var keys: Array = water.keys()
	keys.sort_custom(func(a, b): return a.y < b.y or (a.y == b.y and a.x < b.x))
	for pass_i in 2:
		var order: Array = keys if pass_i == 0 else keys.duplicate()
		if pass_i == 1:
			order.reverse()
		for k in order:
			var best: float = d[k]
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					var n: Vector2i = k + Vector2i(dx, dz)
					if d.has(n):
						best = minf(best, float(d[n]) + cell * (1.41421 if dx != 0 and dz != 0 else 1.0))
			d[k] = minf(best, BANK_MAX)
	return d


# Flow (m/s, world xz) at every water cell.
static func flow(water: Dictionary, cell: float) -> Dictionary:
	var out := {}
	for body in bodies(water):
		var dist := from_source(water, body, cell)
		for c in body:
			var g := Vector2.ZERO
			var drop := 0.0
			var n_drop := 0
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					if dx == 0 and dz == 0:
						continue
					var n: Vector2i = c + Vector2i(dx, dz)
					if not dist.has(n):
						continue
					var dd := float(dist[n]) - float(dist[c])
					var off := Vector2(dx, dz)
					g += off.normalized() * dd
					if dd > 0.0: # downstream neighbour: how far the surface falls toward it
						drop += (float(water[c]) - float(water[n])) / (off.length() * cell)
						n_drop += 1
			var dir := g.normalized() if g.length() > 0.0001 else Vector2.ZERO
			var slope := maxf(0.0, drop / float(n_drop)) if n_drop > 0 else 0.0
			var speed := clampf(SPEED_MIN + SPEED_PER_SLOPE * slope, SPEED_MIN, SPEED_MAX)
			out[c] = dir * speed
	return out


# The baked image and where it lies: {image, origin (Vector2, m), size (Vector2, m)}.
# `floor_of` maps a cell to the height of the floor under it (rocks, the bed),
# or is empty to skip the foam source.
static func bake(water: Dictionary, cell: float, floor_of := {}) -> Dictionary:
	if water.is_empty():
		return {}
	var lo := Vector2i(1 << 30, 1 << 30)
	var hi := -lo
	for k in water:
		lo = Vector2i(mini(lo.x, k.x), mini(lo.y, k.y))
		hi = Vector2i(maxi(hi.x, k.x), maxi(hi.y, k.y))
	lo -= Vector2i(1, 1) # one dry border so the edge texels read as still
	hi += Vector2i(1, 1)
	var w := hi.x - lo.x + 1
	var h := hi.y - lo.y + 1
	var fl := flow(water, cell)
	var bank := bank_distance(water, cell)
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBAH)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	for k in water:
		var f: Vector2 = fl.get(k, Vector2.ZERO)
		var foam := 0.0
		if floor_of.has(k):
			foam = clampf((float(floor_of[k]) - (float(water[k]) - SHALLOW)) / SHALLOW, 0.0, 1.0)
		img.set_pixel(k.x - lo.x, k.y - lo.y, Color(f.x, f.y, float(bank.get(k, 0.0)), foam))
	return {"image": img, "origin": Vector2(lo.x, lo.y) * cell, "size": Vector2(w, h) * cell}
