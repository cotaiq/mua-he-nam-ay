extends RefCounted
# Plan 5b V3: somewhere soft for a crook to land after the finishing hit.
# find(g, from, dir, exclude := []) looks up to REACH metres along the hit
# direction (and a little to either side) and returns
# {"pos": Vector3, "kind": "rom" | "ao", "surface": float} or {} when there is
# nothing soft that the player can also reach to tie the crook.
#   "rom"  a haystack: nodes in the group `soft_landing` (Node3D, optional meta
#          `soft_radius`), and the haystack behind Nha em (HouseBuilder.haystack_centre)
#          while the home lot exists. The crook lands beside it, on the near side.
#   "ao"   water (pond, canal): g.valley_dressing.is_water, the 1 m water map of
#          every realism water surface. The edge is found to 0.1 m and the
#          crook lands EDGE_IN (0.4 m, never more than 0.6) inside it, so the
#          player can tie it from the bank (TIE_RANGE 1.8 m).
# A candidate is rejected when
#   - a physics ray from the crook to it is blocked (walls, railings, roofs;
#     the low ray at 0.6 m catches railings, the arc rays walls and roofs),
#   - the water is too deep (over MAX_DEPTH), or there is none under the bridge
#     deck / culvert road (surface at or below the ground), judged with
#     g.fishing.water_height when it has a surface there (else the ground must
#     not be higher than the bank),
#   - the water is only a sliver (no water 1.5 m further on).
# `exclude` is a list of RIDs the rays ignore (the crook, the player). `peak` is
# the flight's apex height above the line (3 m for the finisher, 6 m for the fan).
# The nearest candidate along the hit wins. Pure lookups, nothing is created.

const HouseBuilder = preload("res://game/life/village/HouseBuilder.gd")

const REACH := 12.0
const MIN_REACH := 2.0
const STEP := 1.0
const SIDE_ANGLES := [0.0, 0.35, -0.35]
const HAY_RADIUS := 1.6
const HAY_LATERAL := 2.5
const EDGE_IN := 0.4 # m inside the water's edge the crook lands
const MAX_IN := 0.6 # never further than this past the edge
const MIN_DEPTH := 0.05
const MAX_DEPTH := 1.4
const RAY_MASK := 0xFFFFFFFF & ~(1 << 18) # Combat.LEGACY_RAY_MASK: all but the ray-only ground cover
const ARC_PEAK := 3.0 # Finisher.FLIGHT_PEAK


static func haystack_centre() -> Vector3:
	return HouseBuilder.haystack_centre()


static func _ground(g, x: float, z: float, ref_y: float) -> float:
	if g != null and g.has_method("_ground_height"):
		return float(g._ground_height(x, z, ref_y))
	return ref_y


static func _flat(v: Vector3) -> Vector3:
	var f := Vector3(v.x, 0.0, v.z)
	return f.normalized() if f.length() > 0.001 else Vector3.ZERO


static func _haystacks(g) -> Array:
	var out: Array = []  # [centre: Vector3, radius: float]
	if g is Node and (g as Node).is_inside_tree():
		for n in (g as Node).get_tree().get_nodes_in_group("soft_landing"):
			if n is Node3D and is_instance_valid(n):
				out.append([(n as Node3D).global_position, float((n as Node3D).get_meta("soft_radius", HAY_RADIUS))])
	if g != null and g.get("home") != null:
		out.append([haystack_centre(), HAY_RADIUS])
	return out


# True when the world geometry is between a and b. A test game may answer it
# itself with soft_ray_blocked(a, b); otherwise a physics ray in the game's world.
static func _blocked(g, a: Vector3, b: Vector3, exclude: Array) -> bool:
	if g.has_method("soft_ray_blocked"):
		return bool(g.soft_ray_blocked(a, b))
	if not (g is Node3D) or not (g as Node3D).is_inside_tree():
		return false
	var space: PhysicsDirectSpaceState3D = (g as Node3D).get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(a, b, RAY_MASK)
	q.exclude = exclude
	return not space.intersect_ray(q).is_empty()


# The crook's path from its chest to the landing point: a low straight ray
# (railings, low walls) and the two halves of the arc (walls, roofs, branches).
static func _path_blocked(g, from: Vector3, to: Vector3, exclude: Array, peak := ARC_PEAK) -> bool:
	var low := Vector3(0.0, 0.6, 0.0)
	if _blocked(g, from + low, to + low, exclude):
		return true
	var apex := (from + to) * 0.5 + Vector3(0.0, peak, 0.0)
	var chest := from + Vector3(0.0, 1.0, 0.0)
	return _blocked(g, chest, apex, exclude) or _blocked(g, apex, to + Vector3(0.0, 1.0, 0.0), exclude)


# Water surface height at (x, z) from the village water meshes, or NAN.
static func _surface(g, x: float, z: float) -> float:
	var f = g.get("fishing")
	if f != null and f.has_method("water_height"):
		return float(f.water_height(x, z))
	return NAN


static func _water_ok(g, dr, p: Vector3, dd: Vector3, bank_y: float) -> bool:
	var ahead := p + dd * 1.5
	if not dr.is_water(ahead.x, ahead.z):
		return false  # a sliver, not a pond
	var ground := _ground(g, p.x, p.z, bank_y)
	var surf := _surface(g, p.x, p.z)
	if is_nan(surf):
		return ground <= bank_y + 0.1  # no depth data: at least not a raised deck
	var depth := surf - ground
	return depth >= MIN_DEPTH and depth <= MAX_DEPTH


static func _water_candidate(g, dr, from: Vector3, d: Vector3, angle: float, exclude: Array, peak := ARC_PEAK) -> Dictionary:
	var dd := d.rotated(Vector3.UP, angle)
	var dist := MIN_REACH
	while dist <= REACH:
		var p := from + dd * dist
		if dr.is_water(p.x, p.z):
			# the edge, to 0.1 m: between the last dry sample and this wet one
			var edge := dist
			if dist > MIN_REACH:
				var s := dist - 0.1
				while s >= dist - STEP + 0.05:
					var q := from + dd * s
					if not dr.is_water(q.x, q.z):
						break
					edge = s
					s -= 0.1
			var land_at := from + dd * (edge + EDGE_IN)
			if not dr.is_water(land_at.x, land_at.z):
				land_at = from + dd * edge
			land_at.y = _ground(g, land_at.x, land_at.z, from.y)
			if not _water_ok(g, dr, land_at, dd, from.y) or _path_blocked(g, from, land_at, exclude, peak):
				return {}
			var surf := _surface(g, land_at.x, land_at.z)
			return {"pos": land_at, "kind": "ao", "surface": surf if not is_nan(surf) else land_at.y, "along": edge}
		dist += STEP
	return {}


static func find(g, from: Vector3, dir: Vector3, exclude: Array = [], peak := ARC_PEAK) -> Dictionary:
	var d := _flat(dir)
	if d == Vector3.ZERO or g == null:
		return {}
	var cands: Array = []
	# a haystack near the line of the hit
	for h in _haystacks(g):
		var c: Vector3 = h[0]
		var rel := Vector3(c.x - from.x, 0.0, c.z - from.z)
		var along := rel.dot(d)
		var lateral := absf(rel.x * d.z - rel.z * d.x)
		if along < MIN_REACH + float(h[1]) or along > REACH + float(h[1]) or lateral > HAY_LATERAL:
			continue
		var p := c - d * (float(h[1]) + 0.2)
		p.y = _ground(g, p.x, p.z, from.y)
		cands.append({"pos": p, "kind": "rom", "surface": p.y, "along": along})
	# water
	var dr = g.get("valley_dressing")
	if dr != null and dr.has_method("is_water"):
		for a: float in SIDE_ANGLES:
			var w := _water_candidate(g, dr, from, d, a, exclude, peak)
			if not w.is_empty():
				cands.append(w)
	cands.sort_custom(func(x, y): return float(x.along) < float(y.along))
	for c in cands:
		if c.kind == "rom" and _path_blocked(g, from, c.pos, exclude, peak):
			continue
		c.erase("along")
		return c
	return {}


# How high a body at `from` can rise before a ceiling (a roof, an awning, cave
# rock) stops it: `want`, or less when a ray straight up hits something. Used for
# the in-place fan lift, where no landing spot was ray-checked.
static func headroom(g, from: Vector3, want: float, exclude: Array = []) -> float:
	if g == null or not (g is Node3D) or not (g as Node3D).is_inside_tree():
		return want
	var top := from + Vector3(0.0, 1.0, 0.0)
	var space: PhysicsDirectSpaceState3D = (g as Node3D).get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(top, top + Vector3(0.0, want + 1.0, 0.0), RAY_MASK)
	q.exclude = exclude
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return want
	return clampf(float(hit.position.y) - top.y - 0.9, 0.0, want)
