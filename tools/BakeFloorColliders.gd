extends "res://tools/CaptureWorld.gd"
# tools/BakeFloorColliders.gd — R3 (Sếp's wave 2, 15/11): REAL colliders for
# raised floors, generated from the very meshes that draw them. No hand
# coordinates anywhere: the walkable faces come from
# `mi.global_transform * mi.mesh.get_faces()` (the same data source
# GroundCover.gd bakes its ray-only layer from), the drop/keep rules are
# measured against `SceneRebuilder._terrain_height`, and the output boxes are
# what the runtime loader (game/life/village/FloorColliders.gd) turns into one
# StaticBody3D of BoxShape3Ds — so move_and_slide, not a height function,
# decides where the player's feet stand.
#
# Rules (FINDINGS-1115.md §B, Pha 1):
#   - a face qualifies when it faces up (|normal.y| >= GroundCover.MIN_UP),
#     is flat enough to be a floor (normal.y >= FLAT_UP — kerb bevels and
#     ramps stay ray-only for the feet), every corner sits more than NEAR_TERRAIN
#     above the terrain (faces ON the ground are GroundCover's job, not boxes)
#     and its centre is no higher than MAX_RISE (roofs, walls' caps, shelves);
#   - qualifying faces are merged per plane: adjacent faces become one box,
#     footprint under AREA_MIN (bench tops, counter tops — PropColliders.gd
#     already covers those) is dropped;
#   - a box's top is the floor face; it reaches down to the terrain under it
#     minus SHELL, so the capsule lands ON the floor and never on the terrain
#     under it, and its side gives _try_step_up a real step to climb.
#
# Usage (village only, like AuditCollision's default window):
#   godot --headless --path . --script res://tools/BakeFloorColliders.gd
# Output: res://assets/floor_colliders.json ([centre x,y,z, size x,y,z], the
# same format as prop_colliders.json) + the FLOOR BAKE summary line, which
# also answers the number FINDINGS-1115 could not measure: how far the shop
# floors sit above the terrain.

const GroundCoverRef = preload("res://game/life/village/GroundCover.gd")
const Nav = preload("res://game/life/npc/VillageNav.gd") # SHOP_ROW / SCHOOL_YARD: the named places, from village_life.json
const NEAR_TERRAIN := 0.05 # a face this close to the terrain is ground cover, not a floor
const MAX_RISE := 0.5 # the band the hand functions covered (GroundCover.MAX_ABOVE): floors and platforms sit here; roofs (the home house's 0.93) are out
const FLAT_UP := 0.95 # normal.y/length: a floor, not a kerb bevel or a ramp
const AREA_MIN := 0.5 # m^2 per emitted rectangle: keeps floors and terraces, drops single tiles, bush caps and bench tops (PropColliders.gd already covers those)
const SIDE_MIN := 0.5 # m: a floor is at least half a metre across; slats, kerb strips and tile rows are not
const CELL := 0.1 # raster cell for adjacency + footprint, m
const SHELL := 0.05 # the box sinks this far below the terrain under it

# plane bucket -> (cell ix, cell iz) -> component id; union-find over cells.
# A component's top (the floor face the box stands level with) rides along in
# _tops and is merged at every union, so the root always holds the max.
var _parent: Array = []
var _tops := {} # comp id -> highest floor face of the component


func _find(a: int) -> int:
	while _parent[a] != a:
		_parent[a] = _parent[_parent[a]]
		a = _parent[a]
	return a


func _union(a: int, b: int) -> void:
	a = _find(a)
	b = _find(b)
	if a == b:
		return
	_parent[a] = b
	_tops[b] = maxf(float(_tops.get(b, -INF)), float(_tops.get(a, -INF)))


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	# Settle until the drawn ground has finished baking (its spread-out bake
	# is what makes a fixed frame count non-deterministic: two runs of the
	# baker would walk the village at different build stages). Cap it so a
	# broken GroundCover cannot hang the bake.
	for i in 3000:
		await physics_frame
		await process_frame
		if scene.ground_cover != null and scene.ground_cover.done:
			break
	for i in 60:
		await physics_frame
	var t0 := Time.get_ticks_msec()
	var lo := Vector2(-140.0, -175.0) # the village (AuditCollision's default window)
	var hi := Vector2(140.0, 75.0)

	# GroundCover's own candidate filters: what it bakes for the feet is what
	# we may lift into solid boxes. Transit's meshes (the asphalt and its
	# shoulders sit ROAD_LIFT 0.1 over the terrain — walk fine as rays today)
	# are left out on purpose: ringing every road with a 10 cm ledge trades a
	# non-bug for a new one. The bus-stop slab (0.12 m, Transit.gd) stays
	# ray-only for now and is listed as follow-up.
	var skip_roots: Array = [scene.player, scene.get("bike")]
	if scene.mountains != null and scene.mountains.root != null:
		skip_roots.append(scene.mountains.root)
	var prefixes: Array = GroundCoverRef.SKIP_PREFIXES.duplicate()
	if scene.realism != null:
		prefixes.append_array(scene.realism.DYNAMIC_PREFIXES)
	var water: Shader = scene.realism.water_shader
	var plant: Shader = scene.realism.plant_shader

	var planes := {} # qy -> {cell key -> comp id}
	var faces_kept := 0
	var meshes_walked := 0
	for mi in scene.scene_root.find_children("", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not m.is_visible_in_tree() or m.skeleton != NodePath(""):
			continue
		var debug: bool = "--why" in OS.get_cmdline_user_args()
		var ab := m.global_transform * m.get_aabb()
		var near_target: bool = Nav.SHOP_ROW.grow(8.0).intersects(Rect2(ab.position.x, ab.position.z, ab.size.x, ab.size.z)) or Nav.SCHOOL_YARD.grow(8.0).intersects(Rect2(ab.position.x, ab.position.z, ab.size.x, ab.size.z))
		var solid := false
		for c in m.get_children():
			if c is StaticBody3D:
				solid = true # the terrain itself, or already-colliding floors (manor, market, station)
		if solid:
			if near_target and debug:
				print("FLOOR WHY   %s: skipped, has a StaticBody3D child" % m.name)
			continue
		var ok := true
		for s in m.mesh.get_surface_count():
			ok = ok and GroundCoverRef.material_ok(m.get_active_material(s), water, plant)
		if not ok or not GroundCoverRef.node_ok(m, scene.scene_root, skip_roots, prefixes):
			if near_target and debug:
				print("FLOOR WHY   %s: skipped, material/node filter (material ok=%s)" % [m.name, ok])
			continue
		if ab.end.x < lo.x or ab.position.x > hi.x or ab.end.z < lo.y or ab.position.z > hi.y:
			continue
		meshes_walked += 1
		var faces: PackedVector3Array = m.global_transform * m.mesh.get_faces()
		var kept_now := _harvest(faces, scene, planes, str(m.name))
		faces_kept += kept_now
		if near_target and debug:
			var drops := _drop_kinds(faces, scene)
			var span := _rise_span(faces, scene)
			print("FLOOR WHY   %s: aabb %s..%s faces %d kept %d  drops %s  rise %s" % [m.name, ab.position, ab.end, faces.size() / 3, kept_now, drops, span])
	# The village's buildings (the three shops among them) are instanceGroups:
	# MultiMesh tiles, the very same source GroundCover bakes its ray layer
	# from (_bake_multimesh). Walk every instance's faces in world space too.
	for mmi in scene.scene_root.find_children("", "MultiMeshInstance3D", true, false):
		var mm: MultiMesh = mmi.multimesh
		if mm == null or mm.mesh == null or mm.instance_count == 0 or not mmi.is_visible_in_tree():
			continue
		var mm_ok := true
		for s in mm.mesh.get_surface_count():
			mm_ok = mm_ok and GroundCoverRef.material_ok(mm.mesh.surface_get_material(s), water, plant)
		if not mm_ok or not GroundCoverRef.node_ok(mmi, scene.scene_root, skip_roots, prefixes):
			continue
		meshes_walked += 1
		var base: PackedVector3Array = mm.mesh.get_faces()
		var local_box: AABB = mm.mesh.get_aabb()
		var mm_kept := 0
		for xf in GroundCoverRef._instance_xfs(mmi):
			var t: Transform3D = mmi.global_transform * xf
			var bb: AABB = t * local_box
			if bb.end.x < lo.x or bb.position.x > hi.x or bb.end.z < lo.y or bb.position.z > hi.y:
				continue
			mm_kept += _harvest(t * base, scene, planes, str(mmi.name))
		faces_kept += mm_kept
		if mm_kept > 0 and "--why" in OS.get_cmdline_user_args():
			print("FLOOR WHY   multimesh %s: kept %d of %d instances" % [mmi.name, mm_kept, mm.instance_count])
	# The transit roads hang off the game node, not scene_root — the very same
	# sources GroundCover adds by hand (GroundCover.gd:209-219). The village
	# shop fronts sit on one of those roads: their drawn surface (y 0.089,
	# ROAD_LIFT 0.1 over the terrain) is the floor Sếp saw the player sink
	# under, so the asphalt's faces bake like any other floor. The bus stops
	# and culverts already have their own colliders; the dup check drops them.
	if scene.get("transit") != null:
		for mi in scene.transit.find_children("*", "MeshInstance3D", true, false):
			var m2 := mi as MeshInstance3D
			if m2.mesh == null or not m2.is_visible_in_tree() or m2.skeleton != NodePath(""):
				continue
			var t_ok := true
			for s in m2.mesh.get_surface_count():
				t_ok = t_ok and GroundCoverRef.material_ok(m2.get_active_material(s), water, plant)
			if not t_ok or not GroundCoverRef.node_ok(m2, scene.transit, skip_roots, prefixes):
				continue
			var tab := m2.global_transform * m2.get_aabb()
			if tab.end.x < lo.x or tab.position.x > hi.x or tab.end.z < lo.y or tab.position.z > hi.y:
				continue
			meshes_walked += 1
			var tfaces: PackedVector3Array = m2.global_transform * m2.mesh.get_faces()
			var tkept := _harvest(tfaces, scene, planes, str(m2.name))
			faces_kept += tkept
			if "--why" in OS.get_cmdline_user_args():
				if tkept > 0:
					print("FLOOR WHY   transit %s: kept %d of %d faces" % [m2.name, tkept, tfaces.size() / 3])
				elif str(m2.name).contains("road") or str(m2.name).contains("Road"):
					print("FLOOR WHY   transit %s: kept 0 of %d faces  drops %s  rise %s  aabb %s" % [m2.name, tfaces.size() / 3, _drop_kinds(tfaces, scene), _rise_span(tfaces, scene), tab])
	_stitch(planes)
	if faces_kept == 0:
		print("FLOOR BAKE: no floor faces found — nothing to write.")
		quit(1)
		return

	# Components -> rectangles of their cell raster -> boxes. A floor patch is
	# decomposed into maximal grid rectangles (greedy), because a bbox would
	# overfill the gaps of a tile carpet (the shop fronts) and the empty
	# corners around a sparse yard; rectangles leave the gaps as gaps.
	# A rectangle whose volume already holds a solid (the home house's plinth,
	# the market's slabs, the railway platform — AuditCollision's own test)
	# is left to that collider.
	var boxes: Array = []
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	var solid_mask: int = scene.player.collision_mask
	var comps := {}
	for qy in planes:
		var cells: Dictionary = planes[qy]
		for key in cells:
			var comp: int = _find(cells[key])
			if not comps.has(comp):
				comps[comp] = {"cells": {}, "top": -INF}
			var c: Dictionary = comps[comp]
			c.cells[key] = true
			c.top = maxf(c.top, float(_tops.get(comp, -INF)))
	var rect_count := 0
	for comp in comps:
		var c: Dictionary = comps[comp]
		var top: float = c.top
		var srcs: Dictionary = _srcs.get(comp, {})
		for rect in _rectangles(c.cells):
			var x0: float = rect.position.x * CELL
			var z0: float = rect.position.y * CELL
			var x1: float = (rect.position.x + rect.size.x) * CELL
			var z1: float = (rect.position.y + rect.size.y) * CELL
			var area := (x1 - x0) * (z1 - z0)
			if area < AREA_MIN or minf(x1 - x0, z1 - z0) < SIDE_MIN:
				continue # a single tile, a bush cap, a bench top, a bed slat: not a floor
			# already floored here? A solid whose top sits level with this
			# floor face (the home house's plinth, the market's slabs, the
			# railway platform) already provides the surface — leave it alone.
			# A counter or a bench standing ON the floor is not a floor: it
			# only counts when the ray lands on this very plane.
			# The FloorColliders body itself never counts: re-baking with a
			# floor_colliders.json already loaded would otherwise judge every
			# real floor its own duplicate and drop the lot (measured: 615
			# boxes degenerated to 94, the shop row to 0).
			var dup := false
			for sx in [0.29, 0.5, 0.71]:
				for sz in [0.29, 0.5, 0.71]:
					var rq := PhysicsRayQueryParameters3D.create(
						Vector3(lerpf(x0, x1, sx), top + 2.0, lerpf(z0, z1, sz)),
						Vector3(lerpf(x0, x1, sx), top - 2.0, lerpf(z0, z1, sz)), solid_mask)
					var rh: Dictionary = space.intersect_ray(rq)
					if not rh.is_empty() and absf(float(rh.position.y) - top) <= 0.05 and str((rh.collider as Node).name) != "Floor colliders":
						dup = true
						break
				if dup:
					break
			if dup:
				continue
			# the terrain under the rectangle, coarse: the box may not poke
			# through a dip, so the bottom follows the LOWEST ground below it
			var ground := INF
			var nx := mini(20, maxi(2, int((x1 - x0) / 0.5)))
			var nz := mini(20, maxi(2, int((z1 - z0) / 0.5)))
			for i in nx:
				for j in nz:
					ground = minf(ground, scene._terrain_height(x0 + (x1 - x0) * (float(i) + 0.5) / nx, z0 + (z1 - z0) * (float(j) + 0.5) / nz))
			if ground > top - NEAR_TERRAIN:
				continue # the "floor" is at ground level here: GroundCover's job
			var bottom: float = ground - SHELL
			rect_count += 1
			boxes.append({
				"c": Vector3((x0 + x1) * 0.5, (top + bottom) * 0.5, (z0 + z1) * 0.5),
				"s": Vector3(x1 - x0, top - bottom, z1 - z0),
				"x0": x0, "z0": z0, "x1": x1, "z1": z1,
				"top": top, "d": top - scene._terrain_height((x0 + x1) * 0.5, (z0 + z1) * 0.5),
				"area": area, "src": ", ".join(PackedStringArray(srcs.keys())),
			})
	# The underside copies: a slab's bottom face is a few cm under its top and
	# baked as its own rectangle. Sort by top, highest first, and drop any
	# rectangle a kept, higher rectangle already covers (3 of 5 sample points)
	# — the higher box gives the capsule its floor, the lower one is a ghost.
	boxes.sort_custom(func(a, b): return (a.top as float) > (b.top as float))
	var kept_boxes: Array = []
	var kept_grid := {} # 4 m cell -> kept boxes overlapping it
	var GRID := 4.0
	for b in boxes:
		var covered := 0
		for p in [Vector2(0.5, 0.5), Vector2(0.2, 0.2), Vector2(0.8, 0.2), Vector2(0.2, 0.8), Vector2(0.8, 0.8)]:
			var px: float = lerpf(b.x0, b.x1, p.x)
			var pz: float = lerpf(b.z0, b.z1, p.y)
			var ck := Vector2i(floori(px / GRID), floori(pz / GRID))
			for k in kept_grid.get(ck, []):
				if px >= k.x0 and px <= k.x1 and pz >= k.z0 and pz <= k.z1:
					covered += 1
					break
		if covered < 3:
			kept_boxes.append(b)
			var gx0 := floori(b.x0 / GRID)
			var gx1 := floori(b.x1 / GRID)
			var gz0 := floori(b.z0 / GRID)
			var gz1 := floori(b.z1 / GRID)
			for gx in range(gx0, gx1 + 1):
				for gz in range(gz0, gz1 + 1):
					var key := Vector2i(gx, gz)
					if not kept_grid.has(key):
						kept_grid[key] = []
					(kept_grid[key] as Array).append(b)
	boxes = kept_boxes
	if rect_count > 3000:
		print("FLOOR BAKE WARNING: %d rectangles — consider raising AREA_MIN" % rect_count)
	boxes.sort_custom(func(a, b): return (a.c as Vector3).length_squared() < (b.c as Vector3).length_squared())

	# The village shop row (Nav.SHOP_ROW, from village_life.json): the floor
	# the player fell through — call its delta out by name.
	var shop := [0, 0]
	var out: Array = []
	print("FLOOR BAKE boxes (centre, size, rise over terrain, footprint):")
	for b in boxes:
		out.append([snappedf(b.c.x, 0.01), snappedf(b.c.y, 0.01), snappedf(b.c.z, 0.01), snappedf(b.s.x, 0.01), snappedf(b.s.y, 0.01), snappedf(b.s.z, 0.01)])
		var near_shop: bool = Nav.SHOP_ROW.has_point(Vector2(b.c.x, b.c.z))
		if near_shop:
			shop[0] += 1
		print("FLOOR BAKE   at (%7.2f,%6.2f,%7.2f)  size %5.2f x %4.2f x %5.2f  rise %5.2f m  area %6.1f m2%s  [%s]" % [
			b.c.x, b.c.y, b.c.z, b.s.x, b.s.y, b.s.z, b.d, b.area, "  <== SHOP ROW" if near_shop else "", b.src])
	var f := FileAccess.open("res://assets/floor_colliders.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({
		"version": 1,
		"note": "Solid boxes for raised floors the meshes draw but nothing collides with (tools/BakeFloorColliders.gd, R3 15/11); game/life/village/FloorColliders.gd adds them. Generated from the meshes' own faces — no hand coordinates.",
		"boxes": out,
	}))
	f.close()
	print("FLOOR BAKE: %d meshes walked, %d floor faces, %d boxes (of %d patches, area >= %.1f m2), %d in the shop row; wrote assets/floor_colliders.json in %d ms" % [
		meshes_walked, faces_kept, boxes.size(), comps.size(), AREA_MIN, shop[0], Time.get_ticks_msec() - t0])
	quit(0)


# Feeds the qualifying faces of one mesh into the per-plane cell raster.
# Returns how many faces were kept. `src` names the mesh for the bake log.
# Winding: the village's exported meshes AND the transit quads wind flat faces
# pointing down (GroundCover.gd bakes with backface_collision for the same
# reason), so "flat" is |normal.y| — the face's own level decides whether it
# is a floor, not the direction its triangles happen to wind. The underside
# copies (a slab's bottom 3 cm under its top) are sorted out later, when the
# rectangles are stacked: anything a higher rectangle already covers goes.
func _harvest(faces: PackedVector3Array, scene, planes: Dictionary, src: String) -> int:
	var kept := 0
	var n_faces := faces.size() - faces.size() % 3
	for k in range(0, n_faces, 3):
		var a := faces[k]
		var b := faces[k + 1]
		var c := faces[k + 2]
		var n := (b - a).cross(c - a)
		var l := n.length()
		if l < 1e-9 or absf(n.y) < GroundCoverRef.MIN_UP * l or absf(n.y) < FLAT_UP * l:
			continue
		# every corner clear of the terrain: a floor, not ground cover
		var on_ground := false
		for v in [a, b, c]:
			if v.y - scene._terrain_height(v.x, v.z) <= NEAR_TERRAIN:
				on_ground = true
				break
		if on_ground:
			continue
		var m := (a + b + c) / 3.0
		if m.y - scene._terrain_height(m.x, m.z) > MAX_RISE:
			continue
		var top := maxf(a.y, maxf(b.y, c.y))
		var qy := roundi(top * 20.0) # 5 cm planes: the floor's own flat plane
		if not planes.has(qy):
			planes[qy] = {}
		var cells: Dictionary = planes[qy]
		var first := -1
		# every qualifying face claims at least its centroid's cell: village
		# floors tessellate finer than CELL, so the cell-centre raster alone
		# can miss a whole floor of 5 cm triangles.
		var cc := Vector2i(floori(m.x / CELL), floori(m.z / CELL))
		if not cells.has(cc):
			_parent.append(_parent.size())
			cells[cc] = _parent.size() - 1
		if not _tops.has(cells[cc]):
			_tops[cells[cc]] = top
		first = cells[cc]
		_tag(first, src)
		var ix0 := floori(minf(a.x, minf(b.x, c.x)) / CELL)
		var ix1 := ceili(maxf(a.x, maxf(b.x, c.x)) / CELL)
		var iz0 := floori(minf(a.z, minf(b.z, c.z)) / CELL)
		var iz1 := ceili(maxf(a.z, maxf(b.z, c.z)) / CELL)
		for i in range(ix0, ix1):
			for j in range(iz0, iz1):
				var p := Vector3((float(i) + 0.5) * CELL, top, (float(j) + 0.5) * CELL)
				if not _in_tri(p, a, b, c):
					continue
				var key := Vector2i(i, j)
				if not cells.has(key):
					_parent.append(_parent.size())
					cells[key] = _parent.size() - 1
				var id: int = cells[key]
				if not _tops.has(id):
					_tops[id] = top
				_union(first, id)
				_tag(id, src)
		kept += 1
	return kept


# The meshes a patch grew from (first three names; the bake log prints them).
var _srcs := {}


func _tag(comp: int, src: String) -> void:
	var key: int = _find(comp)
	if not _srcs.has(key):
		_srcs[key] = {}
	var names: Dictionary = _srcs[key]
	if names.size() < 3 and not names.has(src):
		names[src] = true


# Adjacent coplanar cells belong together even when the faces that rastered
# them only share an edge: a floor is dozens of small triangles, and without
# this stitch each would be its own (too small) patch. 4-connectivity, per
# plane bucket.
func _stitch(planes: Dictionary) -> void:
	for qy in planes:
		var cells: Dictionary = planes[qy]
		var keys := cells.keys()
		for key in keys:
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var nk: Vector2i = key + d
				if cells.has(nk):
					_union(cells[key], cells[nk])


# Greedy maximal-rectangle decomposition of a component's cells: scan
# row-major; from each unclaimed cell grow right, then down while every new
# row is fully claimed-able. Returns Rect2i (inclusive ends) — a dense carpet
# becomes a few big rectangles, a sparse chain becomes small ones and the
# gaps stay gaps.
static func _rectangles(cells: Dictionary) -> Array:
	var claimed := {}
	var out: Array = []
	var keys := cells.keys()
	keys.sort_custom(func(a, b): return (a as Vector2i).y < (b as Vector2i).y if (a as Vector2i).y != (b as Vector2i).y else (a as Vector2i).x < (b as Vector2i).x)
	for k in keys:
		if claimed.has(k):
			continue
		var x0: int = k.x
		var z0: int = k.y
		var x1 := x0
		while cells.has(Vector2i(x1 + 1, z0)) and not claimed.has(Vector2i(x1 + 1, z0)):
			x1 += 1
		var z1 := z0
		var full := true
		while full:
			for x in range(x0, x1 + 1):
				if not cells.has(Vector2i(x, z1 + 1)) or claimed.has(Vector2i(x, z1 + 1)):
					full = false
					break
			if full:
				z1 += 1
		for x in range(x0, x1 + 1):
			for z in range(z0, z1 + 1):
				claimed[Vector2i(x, z)] = true
		out.append(Rect2i(Vector2i(x0, z0), Vector2i(x1 - x0 + 1, z1 - z0 + 1)))
	return out


static func _in_tri(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> bool:
	# barycentric on the XZ plane at the face's own height (flat faces only get here)
	var v0 := c - a
	var v1 := b - a
	var v2 := p - a
	var den := v0.x * v1.z - v1.x * v0.z
	if absf(den) < 1e-9:
		return false
	var u := (v2.x * v1.z - v1.x * v2.z) / den
	var v := (v0.x * v2.z - v2.x * v0.z) / den
	return u >= -0.02 and v >= -0.02 and u + v <= 1.02


# --why diagnostics: why a mesh's faces were dropped (--why flag, bake-time only)
static func _drop_kinds(faces: PackedVector3Array, scene) -> Dictionary:
	var out := {"flat": 0, "on_ground": 0, "too_high": 0, "ok": 0}
	var n_faces := faces.size() - faces.size() % 3
	for k in range(0, n_faces, 3):
		var a := faces[k]
		var b := faces[k + 1]
		var c := faces[k + 2]
		var n := (b - a).cross(c - a)
		var l := n.length()
		if l < 1e-9 or absf(n.y) < GroundCoverRef.MIN_UP * l or absf(n.y) < FLAT_UP * l:
			out.flat += 1
			continue
		var on_ground := false
		for v in [a, b, c]:
			if v.y - scene._terrain_height(v.x, v.z) <= NEAR_TERRAIN:
				on_ground = true
				break
		if on_ground:
			out.on_ground += 1
			continue
		var m := (a + b + c) / 3.0
		if m.y - scene._terrain_height(m.x, m.z) > MAX_RISE:
			out.too_high += 1
			continue
		out.ok += 1
	return out


# --why diagnostics: the rise-over-terrain range of a mesh's flat, off-ground
# faces (min..max, m) — the number FINDINGS-1115 §B could not measure.
static func _rise_span(faces: PackedVector3Array, scene) -> String:
	var lo := INF
	var hi := -INF
	var n_faces := faces.size() - faces.size() % 3
	for k in range(0, n_faces, 3):
		var a := faces[k]
		var b := faces[k + 1]
		var c := faces[k + 2]
		var n := (b - a).cross(c - a)
		var l := n.length()
		if l < 1e-9 or absf(n.y) < GroundCoverRef.MIN_UP * l or absf(n.y) < FLAT_UP * l:
			continue
		var on_ground := false
		for v in [a, b, c]:
			if v.y - scene._terrain_height(v.x, v.z) <= NEAR_TERRAIN:
				on_ground = true
				break
		if on_ground:
			continue
		var m := (a + b + c) / 3.0
		var d: float = m.y - scene._terrain_height(m.x, m.z)
		lo = minf(lo, d)
		hi = maxf(hi, d)
	if lo > hi:
		return "none"
	return "%.2f..%.2f" % [lo, hi]
