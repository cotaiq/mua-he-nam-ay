extends "res://VerifyGame.gd"
# W4 fix round (15/11/2026): bamboo culms and trees were growing in the middle
# of the roads (Thuong's screenshot: green-striped culms striping a concrete
# road, taller than the roofs, canopy floating high above).
#
# Headless Godot cannot read MultiMesh instance transforms back (they decode
# as identity), so this probe only uses renderer-independent books:
#   - RealismMountains.tree_bases (every pine / bamboo / canopy of the
#     mountain scatter, with its footprint radius),
#   - ValleyForest._trees (every planted valley tree),
#   - SceneRebuilder.live_trees (the village's live fruit / shade trees),
#   - the SceneRebuilder instance groups' "instance_xf" meta (the exported
#     village flora),
#   - WorldFlora's "flora colliders" physics bodies (the streamed outer-world
#     trees and rocks; colliders live in the physics server, not the
#     renderer).
# Each trunk/instance origin is tested against the road corridors:
#   - the village nav roads (VillageNav.ROADS, half_w + 1 m margin),
#   - the transit roads (Transit.on_road with a 1 m pad),
#   - the mountain footpath (mountains.trail, 1.1 m + 1 m) - reported
#     separately.
# Trees and bamboo (tall flora) inside a corridor are hits; big rocks are
# hits too (Thuong also reported objects on the road). Cave jungle is not
# scanned: the jungle inside Hang Dori's tunnels is intentional.
#
# Usage: godot --headless --path . --script res://tools/CheckFloraOnRoads.gd
# Output: one line per hit (system, kind, coordinates), then
# "FLORA ON ROADS: PASS" or the failures.

const VILLAGE_NAV = preload("res://game/life/npc/VillageNav.gd")
const MARGIN := 1.0 # m past the road's own half width
const TRAIL_HALF := 1.1 # the drawn footpath's half width
const TALL := 2.0 # m: tree / bamboo / big shrub

var _hits: Array = [] # [system, kind, x, z, corridor]
var scene


static func _seg_dist(x: float, z: float, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((Vector2(x, z) - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	return (a + ab * t).distance_to(Vector2(x, z))


func _where(x: float, z: float) -> String:
	for r in VILLAGE_NAV.ROADS:
		var hw: float = float(r[1]) + MARGIN
		var pts: Array = r[2]
		for k in pts.size() - 1:
			if _seg_dist(x, z, Vector2(float(pts[k][0]), float(pts[k][1])), Vector2(float(pts[k + 1][0]), float(pts[k + 1][1]))) < hw:
				return "nav:" + str(r[0])
	var tr = scene.get("transit")
	if tr != null and tr.ok and tr.has_method("on_road") and bool(tr.on_road(x, z, MARGIN)):
		return "transit"
	var m = scene.get("mountains")
	if m != null and m.ok:
		var tl: Array = m.trail
		for i in mini(tl.size() - 1, 40):
			if _seg_dist(x, z, Vector2(tl[i].x, tl[i].z), Vector2(tl[i + 1].x, tl[i + 1].z)) < TRAIL_HALF + MARGIN:
				return "trail"
	return ""


func _record(system: String, kind: String, x: float, z: float) -> void:
	var w := _where(x, z)
	if w == "":
		return
	_hits.append([system, kind, x, z, w])
	print("FLORA HIT  %-22s %-24s %9.2f %9.2f   in %s" % [system, kind, x, z, w])


func _run() -> void:
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	for i in 300:
		var gc = scene.get("ground_cover")
		if gc != null and bool(gc.get("done")):
			break
		await _frames(4)
	await _frames(30) # let the outer-world streamer start
	var wflora = scene.get("world_flora")
	if wflora != null:
		for i in 900:
			if not wflora.busy():
				break
			await _frames(4)

	# --- the mountain scatter's trees, straight from its own bookkeeping
	var m = scene.get("mountains")
	if m != null and m.ok:
		for b in m.tree_bases:
			_record("Mountains scatter", "tree", (b[0] as Vector3).x, (b[0] as Vector3).z)

	# --- ValleyForest's planted trees
	var vf = scene.get("valley_forest")
	if vf != null:
		for cell in vf._trees.values():
			for p in cell:
				_record("Valley forest", "forest tree", float(p.x), float(p.y))

	# --- the live village trees (fruit / shade; the bamboo refuges are hidden)
	for t in scene.live_trees:
		if bool(t.get("hide", false)):
			continue
		_record("Live village trees", "live %s" % str(t.kind), float(t.x), float(t.z))

	# --- the exported village flora (SceneRebuilder instance groups), from
	# the "instance_xf" meta the builder keeps precisely because headless
	# cannot read a MultiMesh back
	var checked_meta := 0
	for mmi in (scene.get("scene_root") as Node).find_children("", "MultiMeshInstance3D", true, false):
		var xfs: Array = mmi.get_meta("instance_xf", [])
		var mm: MultiMesh = mmi.multimesh
		if xfs.is_empty() or mm == null or mm.mesh == null or xfs.size() != mm.instance_count:
			continue
		var aabb_h: float = mm.mesh.get_aabb().size.y
		for xf in xfs:
			var w: Transform3D = (mmi.global_transform * xf)
			if w.basis.get_scale().x < 0.01:
				continue # cleared (AreaClear / _clear_verges)
			checked_meta += 1
			if aabb_h * w.basis.get_scale().y >= TALL * 0.5: # crown meshes overhang; trunks matter less here
				_record("Scene instance group", str(mmi.name), w.origin.x, w.origin.z)

	# --- the streamed outer world: WorldFlora's physics colliders (they sit
	# under the streamer's cell nodes, not under the WorldFlora node itself)
	var checked_wf := 0
	for body in scene.find_children("flora colliders *", "StaticBody3D", true, false):
		var parts := str(body.name).split(" ")
		var kind := int(parts[2].split("_")[0]) if parts.size() > 2 else -1
		var is_tree := kind >= 0 and kind <= 10
		var is_rock := kind >= 30 and kind <= 33
		for cs in body.get_children():
			if cs is CollisionShape3D:
				checked_wf += 1
				if is_tree:
					_record("World flora", "tree kind %d" % kind, cs.global_position.x, cs.global_position.z)
				elif is_rock:
					var r3: Shape3D = cs.shape
					var big := (r3 is CapsuleShape3D and (r3 as CapsuleShape3D).height > 1.2) or (r3 is SphereShape3D and (r3 as SphereShape3D).radius > 0.5)
					if big:
						_record("World flora", "rock kind %d" % kind, cs.global_position.x, cs.global_position.z)

	# --- verdict
	var trees := 0
	var rocks := 0
	var trail_hits := 0
	for h in _hits:
		if str(h[4]) == "trail":
			trail_hits += 1
		elif str(h[1]).begins_with("rock"):
			rocks += 1
		else:
			trees += 1
	print("FLORA CHECK: %d scene-group instances + %d outer-world colliders checked; %d trees/bamboo + %d rocks in road corridors (nav + transit), %d on the mountain trail" % [checked_meta, checked_wf, trees, rocks, trail_hits])
	_check(trees == 0, "no tree or bamboo stands in a road corridor (nav half_w + 1 m, transit + 1 m): %d found" % trees)
	_check(rocks == 0, "no big rock sits in a road corridor: %d found" % rocks)
	_check(trail_hits == 0, "no tree or bamboo stands on the mountain footpath: %d found" % trail_hits)
	print("FLORA ON ROADS: ", "PASS" if failures.is_empty() else str(failures))
	_hb_stop()
	quit(0 if failures.is_empty() else 1)
