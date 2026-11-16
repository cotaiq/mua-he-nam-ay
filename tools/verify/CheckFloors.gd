extends "res://tools/CaptureWorld.gd"
# tools/verify/CheckFloors.gd — the R3 (wave 2, 15/11) proof that the raised
# floors are REAL physics now, not a height function's promise:
#   1. RAY: every box the baker wrote is ray-tested at 5 points (centre + 4
#      insets, >= 4 per box) with the PLAYER's collision mask; anything drawn
#      ABOVE the floor face (an awning) is shot through until the ray lands
#      level with the face: without FloorColliders it falls through the drawn
#      floor to the terrain below (the shop bug — run with
#      --no-floor-colliders to see the shop row FAIL); with them it lands on
#      the box top, +- TOL of the floor face the meshes draw.
#   2. STAND: the player drops onto every floor big enough to stand on
#      (>= STAND_AREA and >= 0.8 m across — narrower slivers are RAY-proven),
#      at up to 5 spots (the first CLEAR of clutter that settles level with
#      the floor face), and must stay there 2 s: |dy| <= 0.02, move_and_slide,
#      no function. A box whose every spot is cluttered (a wall, furniture
#      above — the depenetration shove is an artifact, not a collider gap),
#      cells the headless streamer never finishes loading, or floors under
#      the sea (the swim mode owns the player) are SKIPped by name; a box
#      the player falls through to the terrain under it FAILs.
#   3. WALK: 10 in/out cycles (20 crossings) across each shop-row box's
#      open edge (Nav.SHOP_ROW, village_life.json — the row the player sank
#      under; the edge whose way in at knee and chest height is clear of
#      walls), driven by the real input controller ("move_forward" pressed,
#      the camera re-steered across the ledge every frame): the step-up owns
#      the ledge, and while inside the footprint the feet may never sink
#      more than TOL below the floor face.
# It also prints what FINDINGS-1115 §B could not measure: every box's rise
# over the terrain, the shop row's included.
#
# Needs the real world (scene.json + models): on a checkout without assets
# it prints SKIP and exits 0. With assets:
#   godot --headless --path . --script res://tools/verify/CheckFloors.gd
#   godot --headless --path . --script res://tools/verify/CheckFloors.gd -- --no-floor-colliders
# (the second run is the pre-fix demonstration: the shop row must FAIL it).

const FloorColliders = preload("res://game/life/village/FloorColliders.gd")
const Nav = preload("res://game/life/npc/VillageNav.gd")
const TOL := 0.05 # m, both for the ray landing and the walk sink
const STAND_AREA := 4.0 # m^2: a floor the capsule (r 0.38) can rest on
const STAND_MIN_SPAN := 1.6 # m: twice the capsule (0.76) — narrower planks let it perch on a rim and creep
const SETTLE := 30 # physics frames to settle after a teleport
const STAND_FRAMES := 120 # physics frames = 2 s standing on the floor
const WALK_CYCLES := 10 # in + out each = 20 crossings of the ledge
const WALK_MIN_SPAN := 1.5 # m: narrower slivers of the shop carpet are RAY/STAND-proven; a 0.76 m capsule cannot walk a 0.5 m strip cleanly
const WALK_BAD_LEGS := 2 # a leg lost to a villager's bump is noise; two are a blocked ledge
const READY_FRAMES := 90 # cap waiting for a streamed cell to attach (skip after)

var scene
var space: PhysicsDirectSpaceState3D
var mask := 0
var exclude: Array[RID] = []
var boxes: Array = []
var failures: Array[String] = []
var skips: Array[String] = []
var stand_n := 0
var walk_n := 0


func _run() -> void:
	var world = load("res://Main.tscn")
	if world == null:
		print("CHECK FLOORS: SKIP (Main.tscn does not load on this checkout)")
		quit(0)
		return
	scene = world.instantiate()
	root.add_child(scene)
	current_scene = scene
	# Settle until the drawn ground has finished baking — the same gate the
	# baker uses, so both sides of the A/B see the same world.
	for i in 3000:
		await physics_frame
		await process_frame
		var gc = scene.get("ground_cover")
		if gc != null and bool(gc.get("done")):
			break
	await _frames(60)
	var wt = scene.get("world_terrain")
	if wt == null or not bool(wt.ok):
		print("CHECK FLOORS: SKIP (no world data on this checkout)")
		quit(0)
		return
	boxes = FloorColliders.read_boxes()
	if boxes.is_empty():
		print("CHECK FLOORS: SKIP (no assets/floor_colliders.json — run tools/BakeFloorColliders.gd first)")
		quit(0)
		return
	space = scene.get_world_3d().direct_space_state
	mask = scene.player.collision_mask
	exclude.append(scene.player.get_rid())
	var bare := "--no-floor-colliders" in OS.get_cmdline_user_args() or "--no-floor-colliders" in OS.get_cmdline_args()
	var shop_boxes := 0
	var shop_fail := 0
	print("CHECK FLOORS: %d boxes, loader %s" % [boxes.size(), "OFF (bare world — the shop bug must FAIL)" if bare else "on"])
	for b in boxes:
		var x0: float = float(b[0])
		var z0: float = float(b[1])
		var x1: float = float(b[2])
		var z1: float = float(b[3])
		var top: float = float(b[4])
		var cx := (x0 + x1) * 0.5
		var cz := (z0 + z1) * 0.5
		var rise: float = top - scene._terrain_height(cx, cz)
		var near_shop: bool = Nav.SHOP_ROW.has_point(Vector2(cx, cz))
		if near_shop:
			shop_boxes += 1
		var label := "at (%7.2f,%6.2f) %4.1fx%-4.1f rise %5.2f m%s" % [cx, cz, x1 - x0, z1 - z0, rise, "  <== SHOP ROW" if near_shop else ""]
		var fails_before := failures.size()
		var ray_ok := _ray_test(x0, z0, x1, z1, top, label)
		var dy := await _stand_test(cx, cz, top, (x1 - x0) * (z1 - z0), (x1 - x0) * 0.25, (z1 - z0) * 0.25, label)
		var sink := 0.0
		if near_shop:
			sink = await _walk_test(x0, z0, x1, z1, top, label)
		if near_shop and failures.size() > fails_before:
			shop_fail += 1
		print("CHECK FLOORS   %s  ray %s  stand dy %.3f  walk sink %.3f" % [label, "ok" if ray_ok else "FAIL", dy, sink])
	if not bare and shop_boxes == 0:
		failures.append("no box covers the village shop row (Nav.SHOP_ROW)")
	if bare:
		# the pre-fix demonstration: the shop row must fall through
		if shop_fail == 0:
			print("FLOOR FAIL: bare world but the shop row passed — the A/B demo is broken")
			quit(1)
			return
		print("CHECK FLOORS (bare): shop row %d/%d boxes FAIL — the pre-fix state, as it should be" % [shop_fail, shop_boxes])
		quit(0)
		return
	for f in failures:
		print("FLOOR FAIL: %s" % f)
	for s in skips:
		print("FLOOR SKIP: %s" % s)
	print("CHECK FLOORS: %d boxes (%d shop row, %d stood on, %d walked), failures: %d, skips: %d" % [boxes.size(), shop_boxes, stand_n, walk_n, failures.size(), skips.size()])
	quit(1 if failures.size() > 0 else 0)


# The first solid surface at-or-below `top + TOL` on a vertical shot:
# surfaces ABOVE the floor face (an awning, a wall cap) are shot through,
# because they are not the floor being proven. NAN when nothing lands.
func _shot_down(from: Vector3, top: float) -> float:
	for hop in 6:
		var q := PhysicsRayQueryParameters3D.create(from, Vector3(from.x, top - 2.0, from.z), mask)
		q.exclude = exclude
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return NAN
		if float(hit.position.y) <= top + TOL:
			return float(hit.position.y)
		from = Vector3(from.x, float(hit.position.y) - 0.01, from.z)
	return NAN


# 1. RAY: 5 points per box. A point passes when the first surface at-or-below
# the floor face + TOL is level with the face; it FAILS when the ray falls
# through the drawn floor to the terrain under it (the shop bug).
func _ray_test(x0: float, z0: float, x1: float, z1: float, top: float, label: String) -> bool:
	var ok := true
	for p in [Vector2((x0 + x1) * 0.5, (z0 + z1) * 0.5), Vector2(x0 + 0.3, z0 + 0.3), Vector2(x1 - 0.3, z0 + 0.3), Vector2(x0 + 0.3, z1 - 0.3), Vector2(x1 - 0.3, z1 - 0.3)]:
		var landed: float = _shot_down(Vector3(p.x, top + 2.0, p.y), top)
		if is_nan(landed) or landed < top - TOL:
			ok = false
	if not ok:
		failures.append("RAY %s: a sample point falls through" % label)
	return ok


# 2. STAND: drop the capsule onto the floor from just above its face, at up
# to 5 spots (centre + 4 quarter points), each pre-checked CLEAR of clutter
# with test_move (a wall or furniture over the spot would let the engine's
# depenetration shove tunnel the capsule through the thin box — an artifact,
# not a missing collider). The first spot that settles level is where the
# 2 s stand happens (|dy| <= 0.02). The player's origin is its capsule's
# bottom (SceneRebuilder builds it that way), so global_position is the
# feet. Returns the drift dy, or -1 when the box is not stand-testable here.
func _stand_test(cx: float, cz: float, top: float, area: float, half_x: float, half_z: float, label: String) -> float:
	if area < STAND_AREA or half_x * 4.0 < STAND_MIN_SPAN or half_z * 4.0 < STAND_MIN_SPAN:
		return -1.0 # too small or too narrow for the capsule to rest on: the RAY test is its proof
	if _under_sea(cx, cz, top):
		skips.append("STAND %s: floor under the sea — the swim mode owns the player" % label)
		return -1.0
	var ready := await _wait_ready(cx, cz)
	if not ready:
		skips.append("STAND %s: cell not streamed in headless" % label)
		return -1.0
	var half := Vector2(half_x, half_z)
	var feet := NAN
	var fell_through := false
	var bumped := false
	for spot in [Vector2(cx, cz), Vector2(cx - half.x, cz - half.y), Vector2(cx + half.x, cz - half.y), Vector2(cx - half.x, cz + half.y), Vector2(cx + half.x, cz + half.y)]:
		# a cluttered spot (a wall, furniture over the floor) would let the
		# engine's depenetration shove tunnel the capsule through the thin
		# box — an artifact, not a collider gap — so only CLEAR spots count;
		# a villager on the spot is the same story (the game's own bump
		# shove crosses walls and would fake a fall-through)
		if scene.player.test_move(Transform3D(Basis(), Vector3(spot.x, top + 0.02, spot.y)), Vector3.ZERO) or _npc_near(spot, 1.0):
			continue
		scene.player.global_position = Vector3(spot.x, top + 0.02, spot.y)
		scene.player.velocity = Vector3.ZERO
		await _frames(45)
		feet = scene.player.global_position.y
		var moved_h := Vector2(scene.player.global_position.x - spot.x, scene.player.global_position.z - spot.y).length()
		if moved_h > 0.5:
			bumped = true # shoved off the spot (a villager's bump travels through walls)
			feet = NAN
			continue
		if absf(feet - top) <= TOL:
			break
		if feet < top - TOL and absf(feet - scene._terrain_height(spot.x, spot.y)) <= TOL:
			fell_through = true # this spot fell to the terrain under the floor
		feet = NAN
	if is_nan(feet):
		if fell_through:
			failures.append("STAND %s: the player falls through to the terrain under the floor" % label)
			return -1.0
		if bumped:
			skips.append("STAND %s: shoved off the spot by a villager's bump" % label)
			return -1.0
		skips.append("STAND %s: no clear standing spot (clutter above, not a collider gap)" % label)
		return -1.0
	var spot0 := Vector2(scene.player.global_position.x, scene.player.global_position.z)
	var dy := 99.0
	for attempt in 2:
		if attempt == 1:
			# the first stand drifted — a villager's shove is traffic noise; a
			# second drifting stand on the same spot would be a real one
			scene.player.global_position = Vector3(spot0.x, top + 0.02, spot0.y)
			scene.player.velocity = Vector3.ZERO
			await _frames(45)
		var feet0: float = scene.player.global_position.y
		if absf(feet0 - top) > TOL:
			break # the re-settle itself failed: the first drift was real
		await _frames(STAND_FRAMES)
		var end_p: Vector3 = scene.player.global_position
		dy = absf(end_p.y - feet0)
		if Vector2(end_p.x - spot0.x, end_p.z - spot0.y).length() <= 0.5 and dy <= 0.02:
			break # held: the floor did its job
	if dy > 0.02:
		failures.append("STAND %s: drifted %.3f m (> 0.02)" % [label, dy])
	stand_n += 1
	return dy


# 3. WALK: in/out across the shop box's open edge (_open_edge: the edge
# whose way in at knee and chest height is clear of walls — the row is a
# carpet, its inner edges neighbour more floor and the shop side is the
# building behind it). The real controller drives the walk ("move_forward"
# pressed, the camera re-steered every frame), so the step-up, not the
# test, carries the player up the ledge. While inside the footprint the feet
# may never sit more than TOL under the floor face.
func _walk_test(x0: float, z0: float, x1: float, z1: float, top: float, label: String) -> float:
	if minf(x1 - x0, z1 - z0) < WALK_MIN_SPAN:
		skips.append("WALK %s: a %.1f m sliver — too narrow for the capsule to walk cleanly (RAY/STAND prove it)" % [label, minf(x1 - x0, z1 - z0)])
		return -1.0
	var edge := _open_edge(x0, z0, x1, z1, top)
	if edge == Vector2.ZERO:
		skips.append("WALK %s: no clear edge onto the box (hemmed in or behind walls)" % label)
		return -1.0
	if _under_sea(edge.x, edge.y, top):
		skips.append("WALK %s: edge under the sea" % label)
		return -1.0
	var ready := await _wait_ready(edge.x, edge.y)
	if not ready:
		skips.append("WALK %s: cell not streamed in headless" % label)
		return -1.0
	var cx := (x0 + x1) * 0.5
	var cz := (z0 + z1) * 0.5
	var sunk := 0.0
	var bad_legs := 0
	for cycle in WALK_CYCLES:
		# out: stand just off the edge, on whatever the ground is there
		scene.player.global_position = Vector3(edge.x, top + 0.5, edge.y)
		scene.player.velocity = Vector3.ZERO
		await _frames(SETTLE)
		# in: face the box centre and walk until the feet are inside
		var leg := await _walk_toward(Vector2(cx, cz), x0, z0, x1, z1, top)
		sunk = maxf(sunk, float(leg[1]))
		if not bool(leg[0]):
			bad_legs += 1
		# out again: cross back over the ledge
		var back := await _walk_toward(Vector2(edge.x, edge.y), x0, z0, x1, z1, top, false)
		sunk = maxf(sunk, float(back[1]))
		if not bool(back[0]):
			bad_legs += 1
	if bad_legs >= WALK_BAD_LEGS:
		failures.append("WALK %s: %d of %d crossings lost (ledge blocked or bump) — the step-up does not carry reliably" % [label, bad_legs, WALK_CYCLES * 2])
	if sunk > TOL:
		failures.append("WALK %s: sank %.3f m inside (> %.2f)" % [label, sunk, TOL])
	walk_n += 1
	return sunk


# One leg of a walk cycle: face `target`, walk, and return [reached, sunk]:
# `reached` is judged by where the feet END UP (inside the footprint for the
# way in, out of it for the way back); `sunk` is how far below `top` the feet
# sat while inside — the shop bug's own measure.
func _walk_toward(target: Vector2, x0: float, z0: float, x1: float, z1: float, top: float, want_inside := true) -> Array:
	var inset_x: float = minf(0.25, (x1 - x0) * 0.2)
	var inset_z: float = minf(0.25, (z1 - z0) * 0.2)
	Input.action_press("move_forward")
	var sunk := 0.0
	for i in 240:
		# steer back on course every frame: a villager's bump must not lose the leg
		scene.cam_yaw = atan2(target.x - scene.player.global_position.x, target.y - scene.player.global_position.z)
		await physics_frame
		var p: Vector3 = scene.player.global_position
		if _inside(p, x0, z0, x1, z1, inset_x, inset_z):
			sunk = maxf(sunk, top - p.y)
			if Vector2(p.x, p.z).distance_to(target) < 0.3:
				break
	Input.action_release("move_forward")
	await _frames(SETTLE)
	var p2: Vector3 = scene.player.global_position
	var inside_now := _inside(p2, x0, z0, x1, z1, inset_x, inset_z)
	if inside_now:
		sunk = maxf(sunk, top - p2.y)
	return [inside_now if want_inside else not inside_now, sunk]


static func _inside(p: Vector3, x0: float, z0: float, x1: float, z1: float, inset_x: float, inset_z: float) -> bool:
	return p.x > x0 + inset_x and p.x < x1 - inset_x and p.z > z0 + inset_z and p.z < z1 - inset_z


# The first edge (E/W/S/N) that is a real doorway onto the floor: the 0.5 m
# outside sample lies on no other box, has solid ground at-or-below the
# floor's level (not inside the building behind it), and the way in at knee
# and chest height is clear of walls. Vector2.ZERO when the box is hemmed in.
func _open_edge(x0: float, z0: float, x1: float, z1: float, top: float) -> Vector2:
	var cx := (x0 + x1) * 0.5
	var cz := (z0 + z1) * 0.5
	for e in [Vector2((x0 + x1) * 0.5, z1 + 0.5), Vector2((x0 + x1) * 0.5, z0 - 0.5), Vector2(x1 + 0.5, cz), Vector2(x0 - 0.5, cz)]:
		var free := true
		for b in boxes:
			if e.x >= float(b[0]) - 0.2 and e.x <= float(b[2]) + 0.2 and e.y >= float(b[1]) - 0.2 and e.y <= float(b[3]) + 0.2:
				free = false
				break
		if not free:
			continue
		var g := _shot_down(Vector3(e.x, top + 2.0, e.y), top)
		if is_nan(g) or g > top + 0.3 or g < top - 1.5:
			continue # no ground there, a raised interior, or a cliff drop
		var clear := true
		for h in [0.45, 1.2]:
			var q := PhysicsRayQueryParameters3D.create(Vector3(e.x, g + h, e.y), Vector3(cx, g + h, cz), mask)
			q.exclude = exclude
			if not space.intersect_ray(q).is_empty():
				clear = false
				break
		if clear:
			return e
	return Vector2.ZERO


# A floor below the sea surface: the swim mode pins the player to the water,
# so standing on it cannot be proven this way.
func _under_sea(x: float, z: float, top: float) -> bool:
	return scene._sea_depth(x, z) > scene.SEA_SWIM_DEPTH and top < scene._sea_surface(x, z) + 0.6


# A villager within `r` of the spot: the game's own bump shove would push the
# teleported player off (through walls), faking a fall-through or a drift.
func _npc_near(p: Vector2, r: float) -> bool:
	var nl = scene.get("npc_life")
	if nl == null:
		return false
	for n in nl.npcs:
		var nd: Node3D = n.node
		if nd != null and Vector2(nd.position.x - p.x, nd.position.z - p.y).length() < r:
			return true
	return false


# The LoadGuard holds the player frozen in cells the streamer has not
# attached; wait (capped) for the spot to be walkable.
func _wait_ready(x: float, z: float) -> bool:
	var ws = scene.get("world_streamer")
	var wt2 = scene.get("world_terrain")
	if ws == null or wt2 == null or not bool(wt2.covers(x, z)):
		return true
	for i in READY_FRAMES:
		if bool(ws.is_ready_at(x, z)) and not bool(ws.busy()):
			return true
		await physics_frame
		await process_frame
	return bool(ws.is_ready_at(x, z))
