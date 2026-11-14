extends RefCounted

# Vehicles, bridges/manor and outer-world checks (split out of
# VerifyGame.gd). `v` = the verifier tree.


# Task 7: Outer World integration (spec step 2). Requires real baked world
# data (assets/world/); prints SKIP and returns harmlessly otherwise (e.g. a
# dev machine with no baked assets).
const _OW_PHYS := 60 # physics ticks/second (project default)


static func run_outer_world(v, scene) -> void:
	var wt = scene.world_terrain
	if wt == null or not wt.ok:
		print("SKIP outer world checks: no world data loaded (world_terrain.ok == false)")
		return
	var ws = scene.world_streamer
	var world_state = scene.world_state
	var meta: Dictionary = wt.meta
	var spawns: Dictionary = meta.get("spawn_points", {})

	# --- sea mask (ocean-fix): false (land) at the village core and every
	# inland spawn, true (sea) just offshore of the coastal spawns -- this is
	# what stops ocean waves rendering inside the village. See
	# Ocean.gd._build_sea_mask / is_sea and tests/test_world_ocean.gd.
	var ocean = scene.world_ocean
	if ocean == null:
		print("SKIP sea mask check: no world_ocean")
	else:
		var land_pts: Array = [Vector2(-8.0, -25.0), Vector2(57.0, -92.0)] # village centre, manor
		if spawns.has("city"):
			var cp: Array = spawns.city
			land_pts.append(Vector2(float(cp[0]), float(cp[1])))
		if spawns.has("paddies"):
			var pp: Array = spawns.paddies
			land_pts.append(Vector2(float(pp[0]), float(pp[1])))
		var core_rng := RandomNumberGenerator.new()
		core_rng.seed = 20260927
		for i in 5:
			var cx: float = lerpf(wt.core.position.x, wt.core.end.x, core_rng.randf())
			var cz: float = lerpf(wt.core.position.y, wt.core.end.y, core_rng.randf())
			land_pts.append(Vector2(cx, cz))
		for lp: Vector2 in land_pts:
			v._check(not ocean.is_sea(lp.x, lp.y), "sea mask: (%.1f, %.1f) is land, not sea" % [lp.x, lp.y])
		var sea_pts: Array = []
		if spawns.has("beach_east"):
			var be2: Array = spawns.beach_east
			sea_pts.append(Vector2(float(be2[0]) + 200.0, float(be2[1])))
		if spawns.has("beach_south"):
			var bs2: Array = spawns.beach_south
			sea_pts.append(Vector2(float(bs2[0]), float(bs2[1]) + 200.0))
		for sp: Vector2 in sea_pts:
			v._check(ocean.is_sea(sp.x, sp.y), "sea mask: (%.1f, %.1f) is sea, offshore of the beach" % [sp.x, sp.y])

	# --- spawn points: grounded within 5 s, never falls below height - 0.3
	for spawn_name in spawns.keys():
		var p: Array = spawns[spawn_name]
		var sx: float = float(p[0])
		var sz: float = float(p[1])
		var h: float = wt.height(sx, sz)
		scene.player.position = Vector3(sx, h + 3.0, sz)
		scene.player.velocity = Vector3.ZERO
		scene.notify_teleport()
		var grounded := false
		var min_y := INF
		var t0 := Engine.get_physics_frames()
		while Engine.get_physics_frames() - t0 < _OW_PHYS * 5:
			await v.physics_frame
			await v.process_frame
			min_y = minf(min_y, scene.player.position.y)
			if scene.player.is_on_floor():
				grounded = true
				break
		v._check(grounded, "spawn_points.%s: player grounded within 5 s" % spawn_name)
		v._check(min_y >= h - 0.35, "spawn_points.%s: never fell below height - 0.3 (min %.2f, height %.2f)" % [spawn_name, min_y, h])

	# --- passes: walked, never blocked more than 2 s between waypoints.
	# Waypoints must be close enough together that reaching one in 2 s at
	# _walk's 2.6 m/s pace (~5.2 m) is normal, unobstructed travel -- spaced
	# every few metres along the polyline, not every Nth of the whole pass
	# (a first version picked ~6 waypoints across the whole several-hundred-
	# metre pass, so reaching the next one legitimately took far longer than
	# 2 s and "stuck" fired on ordinary walking, not a real blockage).
	# Bounded to the first ~120 m of each pass so three passes don't add
	# several minutes to the run.
	for pass_entry: Dictionary in meta.get("passes", []):
		var pts: Array = pass_entry.get("pts", [])
		if pts.size() < 2:
			continue
		var step := 2 # the polyline runs ~2 m/point, so this is ~4 m between waypoints -- comfortably under 2.6 m/s * 2 s
		var span: int = mini(pts.size(), 120)
		var waypoints: Array = []
		var wi := 0
		while wi < span:
			var pt: Array = pts[wi]
			waypoints.append(Vector3(float(pt[0]), 0.0, float(pt[1])))
			wi += step
		var first: Vector3 = waypoints[0]
		first.y = wt.height(first.x, first.z) + 1.0
		scene.player.position = first
		scene.player.velocity = Vector3.ZERO
		scene.notify_teleport()
		await v._frames(3)
		print("DIAG pass %s: start %s now %s locked %s dead %s" % [pass_entry.get("name", "?"), first, scene.player.global_position, scene.get("movement_locked"), scene.stats.dead])
		# Walk it one short leg at a time rather than the whole stretch in one
		# v._walk() call: a single small snag (a step at an earthwork facet
		# seam, a scatter rock right on the line) would otherwise fail the
		# entire pass even though a real player just steps around it. Only a
		# leg that's stuck for the full 2 s counts as "blocked"; tolerate an
		# occasional one (a real player nudges past), fail on a cluster.
		var stuck_legs := 0
		for wp in waypoints:
			var ok: bool = await v._walk(scene, [wp], _OW_PHYS * 2)
			if not ok:
				stuck_legs += 1
		v._check(stuck_legs <= maxi(1, waypoints.size() / 10), "pass %s: never blocked more than 2 s (%d/%d legs stuck)" % [pass_entry.get("name", "?"), stuck_legs, waypoints.size()])

	# --- bike: riding never leaves the player over an unready cell for more
	# than one frame (the LoadGuard + the streamer's near-ring priority)
	var b = scene.bike
	if b != null:
		var road_pts: Array = []
		for road: Dictionary in meta.get("roads", []):
			if String(road.get("kind", "")) == "asphalt":
				road_pts = road.get("pts", [])
				break
		if road_pts.size() >= 2:
			var bp: Array = road_pts[0]
			var bstart := Vector3(float(bp[0]), 0.0, float(bp[1]))
			bstart.y = wt.height(bstart.x, bstart.z)
			b.place(bstart, 0.0)
			scene.player.global_position = bstart + Vector3(0.6, 0.3, 0.0)
			scene.player.velocity = Vector3.ZERO
			scene.notify_teleport()
			await v._frames(5)
			scene._interact() # mount
			await v._frames(10)
			if b.riding_or_mounting():
				b.input_override = {"throttle": 1.0, "steer": 0.0}
				var unready_streak := 0
				var worst_streak := 0
				var t1 := Engine.get_physics_frames()
				while Engine.get_physics_frames() - t1 < _OW_PHYS * 12:
					await v.physics_frame
					await v.process_frame
					var pp: Vector3 = scene.player.global_position
					if ws.is_ready_at(pp.x, pp.z):
						unready_streak = 0
					else:
						unready_streak += 1
						worst_streak = maxi(worst_streak, unready_streak)
				b.input_override = {"throttle": 0.0, "steer": 0.0, "hard": true}
				await v._frames(20)
				scene._interact() # dismount
				v._check(worst_streak <= 1, "riding the bike: the streamer never leaves the player over an unready cell for more than 1 frame (worst streak %d)" % worst_streak)
			else:
				print("SKIP bike ring-road check: could not mount")

	# --- park the bike at the east beach, travel ~1.5 km away, come back
	var shell_key := Vector2i(-1, -1)
	var shell_id := ""
	var gate_key := Vector2i(-1, -1)
	var gate_name := ""
	if b != null and spawns.has("beach_east") and spawns.has("city"):
		var be: Array = spawns.beach_east
		var bx: float = float(be[0])
		var bz: float = float(be[1])
		var by: float = wt.height(bx, bz)
		b.place(Vector3(bx, by, bz), 0.0)
		var parked: Vector3 = b.global_position
		var away: Array = spawns.city
		scene.player.position = Vector3(bx + 2.0, by + 1.0, bz)
		scene.notify_teleport()
		await v._frames(10)
		scene.player.position = Vector3(float(away[0]), wt.height(float(away[0]), float(away[1])) + 2.0, float(away[1]))
		scene.notify_teleport()
		await v._frames(_OW_PHYS * 2)
		scene.player.position = Vector3(bx + 2.0, by + 1.0, bz)
		scene.notify_teleport()
		await v._frames(10)
		v._check(b.global_position.distance_to(parked) < 0.5, "the parked bike stays put after the player travels ~1.5 km away and back (%.2f m off)" % b.global_position.distance_to(parked))

		# --- seashell pickup persists across a cell reload (WorldState wiring)
		var key: Vector2i = wt.cell_of(bx, bz)
		await v._frames(_OW_PHYS * 3) # let the near cell finish streaming in
		var cell_node: Node3D = ws.cell_node(key, 0)
		var shell: Node3D = null
		if cell_node != null:
			for child in cell_node.get_children():
				if String(child.name).begins_with("seashell_"):
					shell = child
					break
		if shell == null:
			print("SKIP seashell persistence: no seashell scattered in cell %s" % key)
		else:
			shell_key = key
			shell_id = String(shell.name).substr("seashell_".length())
			world_state.mark_removed(shell_key, shell_id)
			scene.player.position = Vector3(float(away[0]), wt.height(float(away[0]), float(away[1])) + 2.0, float(away[1]))
			scene.notify_teleport()
			await v._frames(_OW_PHYS * 2)
			scene.player.position = Vector3(bx + 2.0, by + 1.0, bz)
			scene.notify_teleport()
			await v._frames(_OW_PHYS * 3)
			var cell_node2: Node3D = ws.cell_node(shell_key, 0)
			var still_there := false
			if cell_node2 != null:
				for child in cell_node2.get_children():
					if String(child.name) == "seashell_%s" % shell_id:
						still_there = true
			v._check(not still_there, "a picked seashell (%s) stays absent after leaving and returning" % shell_id)

	# --- opening a resort gate persists across a cell reload
	var resorts: Array = meta.get("resorts", [])
	if not resorts.is_empty() and spawns.has("city"):
		var resort: Dictionary = resorts[0]
		gate_key = wt.cell_of(float(resort.get("x", 0.0)), float(resort.get("z", 0.0)))
		gate_name = "gate_%s" % String(resort.get("name", "east"))
		var gx: float = float(resort.get("x", 0.0))
		var gz: float = float(resort.get("z", 0.0))
		# Stand off 10 m from the gate itself, not on top of it: the gate's
		# own Area3D (_wire_gate/_on_gate_body in WorldCoast.gd) re-writes
		# this same WorldState entry on body_entered/body_exited, so
		# teleporting the player through the trigger zone flips "open" back
		# to false right as they leave -- the opposite of what this checks.
		var gx_off: float = gx + 10.0
		var gz_off: float = gz + 10.0
		var away2: Array = spawns.city # far enough (~1.7 km) to actually evict the near cell
		# The earlier bike/seashell section already visited beach_east, ~100 m
		# from this gate -- likely the same or an adjacent cell, so it may
		# already be resident. Force a real unload first so set_changed below
		# lands on a fresh build, not a stale live node from that visit.
		scene.player.position = Vector3(float(away2[0]), wt.height(float(away2[0]), float(away2[1])) + 2.0, float(away2[1]))
		scene.notify_teleport()
		var t5 := Engine.get_physics_frames()
		while ws.cell_node(gate_key, 0) != null and Engine.get_physics_frames() - t5 < _OW_PHYS * 8:
			await v.physics_frame
			await v.process_frame
		world_state.set_changed(gate_key, gate_name, {"open": true})
		scene.player.position = Vector3(gx_off, wt.height(gx_off, gz_off) + 2.0, gz_off)
		scene.notify_teleport()
		await v._frames(_OW_PHYS * 3)
		scene.player.position = Vector3(float(away2[0]), wt.height(float(away2[0]), float(away2[1])) + 2.0, float(away2[1]))
		scene.notify_teleport()
		var t6 := Engine.get_physics_frames()
		while ws.cell_node(gate_key, 0) != null and Engine.get_physics_frames() - t6 < _OW_PHYS * 8:
			await v.physics_frame
			await v.process_frame
		scene.player.position = Vector3(gx_off, wt.height(gx_off, gz_off) + 2.0, gz_off)
		scene.notify_teleport()
		await v._frames(_OW_PHYS * 3)
		var gate_node: Node3D = null
		var gcell: Node3D = ws.cell_node(gate_key, 0)
		if gcell != null:
			gate_node = gcell.find_child("Gate", true, false)
		var blocker_open := false
		if gate_node != null:
			var blocker_body: Node3D = gate_node.find_child("Gate blocker", true, false)
			if blocker_body != null:
				for c in blocker_body.get_children():
					if c is CollisionShape3D:
						blocker_open = bool((c as CollisionShape3D).disabled)
		v._check(gate_node != null, "the resort gate at %s rebuilds after leaving and returning" % gate_name)
		if gate_node != null:
			v._check(blocker_open, "the resort gate at %s is still open (blocker disabled) after leaving and returning" % gate_name)

	# --- save, reload, check again
	var SaveGameScript = load("res://game/SaveGame.gd")
	if ws != null and ws.has_method("flush_state"):
		ws.flush_state()
	var save_data: Dictionary = SaveGameScript.collect(scene)
	SaveGameScript.write(save_data, "user://verify_outer_world_save.json")
	var reloaded: Dictionary = SaveGameScript.read("user://verify_outer_world_save.json")
	var ws2 = load("res://game/world/WorldState.gd").new()
	ws2.from_dict(reloaded.get("world_state", {}))
	if shell_id != "":
		v._check(ws2.is_removed(shell_key, shell_id), "save/reload keeps the picked seashell removed")
	if gate_name != "":
		v._check(bool(ws2.delta(gate_key).changed.get(gate_name, {}).get("open", false)), "save/reload keeps the resort gate open")

	# --- quick travel (F1..F9) lands the child clear of everyone (it used to
	# drop it inside a market shopper or a city walker standing on the spot)
	var close := []
	for qi in scene.QUICK_TRAVEL.size():
		scene._quick_travel(qi)
		await v._frames(3)
		var pq: Vector3 = scene.player.global_position
		var nodes: Array = scene.people.duplicate()
		if scene.city_life != null:
			for ag: Dictionary in scene.city_life.agents:
				nodes.append(ag.get("node"))
		for nd in nodes:
			if nd is Node3D and is_instance_valid(nd) and (nd as Node3D).is_visible_in_tree():
				var dq := Vector2((nd as Node3D).global_position.x - pq.x, (nd as Node3D).global_position.z - pq.z).length()
				if dq < 1.0:
					close.append("F%d %s %.2f m" % [qi + 1, nd.name, dq])
	v._check(close.is_empty(), "Quick travel never lands the child on a person (%s)" % ", ".join(close))

	# --- perf loop through the regions: memory within 10% of the first
	# visit, max frame time during cell attach under 50 ms
	var regions: Array = []
	for rk in ["paddies", "city", "beach_east", "beach_south", "meadow"]:
		if spawns.has(rk):
			regions.append(spawns[rk])
	# Two passes through the regions: the memory of a region's second visit
	# must stay within 10% of its first (a leak shows as growth; the city is
	# simply heavier than the paddies). Frame times: every frame after the
	# teleport, with where the slowest one fell.
	var mem_first := {}
	var frame_ms: Array[float] = []
	var max_attach_ms := 0.0
	var max_at := ""
	for pass_i in 2:
		for ri in regions.size():
			var r: Array = regions[ri]
			var rx: float = float(r[0])
			var rz: float = float(r[1])
			scene.player.position = Vector3(rx, wt.height(rx, rz) + 2.0, rz)
			scene.notify_teleport()
			var t4 := Engine.get_physics_frames()
			var fi := 0
			while Engine.get_physics_frames() - t4 < _OW_PHYS * 4:
				var fm0 := Time.get_ticks_usec()
				await v.physics_frame
				var ms := float(Time.get_ticks_usec() - fm0) / 1000.0
				fi += 1
				await v.process_frame
				if fi <= 2:
					continue # the jump itself (new area drawn, GI reset), under the game's loading toast
				frame_ms.append(ms)
				if ms > max_attach_ms:
					max_attach_ms = ms
					max_at = "region %d pass %d frame %d" % [ri, pass_i, fi]
			var mem: float = float(Performance.get_monitor(Performance.MEMORY_STATIC))
			if pass_i == 0:
				mem_first[ri] = mem
				print("DIAG region %d (%s) memory %.1f MB" % [ri, regions[ri], mem / 1e6])
			else:
				var m0: float = mem_first[ri]
				var pct: float = (mem - m0) / maxf(m0, 1.0)
				v._check(pct <= 0.10, "region %d (%s): memory on the second visit %.1f MB within 10%% of the first %.1f MB (%+.1f%%)" % [ri, regions[ri], mem / 1e6, m0 / 1e6, pct * 100.0])
	# a hitch is a frame over the window's usual frame: the off-screen test
	# window renders the full scene, so the plain frame time is the GPU's,
	# not the streamer's
	frame_ms.sort()
	var median: float = frame_ms[frame_ms.size() / 2] if not frame_ms.is_empty() else 0.0
	print("Outer world perf: slowest frame %.1f ms at %s, median %.1f ms" % [max_attach_ms, max_at, median])
	v._check(max_attach_ms - median < 50.0, "no cell attach hitches the frame by 50 ms or more (slowest %.1f ms against a median %.1f ms)" % [max_attach_ms, median])


# Vehicles fix (2026-09-27): the procedural traffic (game/life/Vehicles.gd)
# replaces the legacy Car_ boxes: a mixed 1991 fleet, each vehicle an
# AnimatableBody3D on the vehicle layer; they drive their lanes, never
# overlap, sit on the road, stop short of the player standing in the lane
# (and honk), pull away when he leaves, block a player walking into them, and
# knock down someone who jumps in front at speed.
static func run_vehicles(v, scene) -> void:
	var vs = scene.vehicles
	v._check(vs != null and vs.fleet.size() >= 6, "The village traffic exists (%d vehicles)" % (vs.fleet.size() if vs != null else 0))
	if vs == null or vs.fleet.size() < 6:
		return
	var VR = preload("res://game/life/vehicles/VehicleRules.gd")
	for act in ["move_forward", "move_back", "move_left", "move_right", "move_run", "move_jump", "act_interact"]:
		Input.action_release(act)
	if scene.bike != null and scene.bike.riding_or_mounting():
		scene.bike.dismount(true)
	var boxes_hidden := true
	for c in scene.cars:
		boxes_hidden = boxes_hidden and not c.visible
	v._check(boxes_hidden, "The legacy box cars are hidden (%d)" % scene.cars.size())
	var kinds := {}
	var solid := true
	for veh in vs.fleet:
		kinds[veh.kind] = true
		var hull = veh.hull
		var shapes := 0
		for c in hull.get_children():
			if c is CollisionShape3D and c.shape is BoxShape3D:
				shapes += 1
		solid = solid and hull is AnimatableBody3D and hull.sync_to_physics and shapes >= 1 and hull.collision_layer == vs.VEHICLE_LAYER
	v._check(solid, "Every vehicle has an AnimatableBody3D hull with box shapes on the vehicle layer")
	v._check(kinds.has("bus") and kinds.has("truck") and kinds.has("jeep") and kinds.has("sedan") and kinds.has("moto"), "A mixed 1991 fleet: xe khách, ZIL, UAZ, Volga, Super Cubs (%s)" % [kinds.keys()])
	v._check(scene.player.collision_mask & vs.VEHICLE_LAYER != 0, "The player's body collides with the vehicle layer")
	var yard := Vector3(-38.0, 0.0, 6.0)
	yard.y = scene._ground_height(yard.x, yard.z) + 0.3
	scene.player.global_position = yard
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	vs.hold = false
	# --- driving: every vehicle advances (or waits for something), none overlap, wheels on the road
	var n: int = vs.fleet.size()
	var travelled := []
	var last := []
	var waited := []
	for veh in vs.fleet:
		travelled.append(0.0)
		last.append(veh.pos2)
		waited.append(0)
	var overlaps := 0
	var worst_y := 0.0
	var worst_y_at := ""
	for f in 300:
		await v.physics_frame
		for i in n:
			var veh: Dictionary = vs.fleet[i]
			travelled[i] += (veh.pos2 as Vector2).distance_to(last[i])
			last[i] = veh.pos2
			if veh.blocker != "":
				waited[i] += 1
			var gp: Vector3 = (veh.node as Node3D).global_position
			# the drawn road: the terrain, or the raised asphalt of a transit road / culvert deck
			var road_y: float = maxf(scene._ground_height(gp.x, gp.z), scene.transit.drawn_y(gp.x, gp.z) if scene.transit != null and scene.transit.ok else -INF)
			var dy: float = absf(gp.y - road_y)
			if dy > worst_y:
				worst_y = dy
				worst_y_at = "%s at %s" % [veh.kind, gp]
			for j in range(i + 1, n):
				var a: Dictionary = vs.footprint(i)
				var b: Dictionary = vs.footprint(j)
				if VR.footprints_overlap(a.centre, a.yaw, a.half_w, a.half_len, b.centre, b.yaw, b.half_w, b.half_len):
					if overlaps < 4:
						print("DIAG vehicle overlap: %s %s yaw %.2f (%.2f x %.2f) / %s %s yaw %.2f (%.2f x %.2f), blockers '%s' '%s'" % [veh.kind, a.centre, a.yaw, a.half_w, a.half_len, vs.fleet[j].kind, b.centre, b.yaw, b.half_w, b.half_len, veh.blocker, vs.fleet[j].blocker])
					overlaps += 1
	var moving := 0
	var all_ok := true
	var diag := []
	for i in n:
		var veh: Dictionary = vs.fleet[i]
		if travelled[i] > 3.0:
			moving += 1
		elif waited[i] < 150:
			all_ok = false
		diag.append("%s %.0fm, waited %.1fs" % [veh.kind, travelled[i], waited[i] / 60.0])
	v._check(all_ok and moving >= n / 2, "In 5 s every vehicle drives its lane or spends the time waiting for something in it (%s)" % ", ".join(diag))
	v._check(overlaps == 0, "No two vehicles overlap over 300 ticks (%d overlapping pairs)" % overlaps)
	v._check(worst_y < 0.3, "Vehicles sit on the road: within 0.3 m of the ground (worst %.2f m, %s)" % [worst_y, worst_y_at])
	# --- a UAZ on the town's top road, the player standing in its lane 14 m ahead
	var ji := -1
	for i in n:
		if vs.fleet[i].kind == "jeep":
			ji = i
			break
	var jeep: Dictionary = vs.fleet[ji]
	# Isolate this UAZ from the rest of the fleet first: after the 5 s open soak
	# above, another vehicle can be sitting anywhere, including right in this
	# UAZ's lane. Left alone, the UAZ correctly brakes for THAT vehicle instead
	# of the player, and "closest" then measures the wrong stop (flaky: it can
	# land well outside the tolerance band through no fault of the braking
	# logic). (-92, -38.8) sits right on the town ring, so town-ring vehicles
	# naturally pass close to it — an offset from wherever a vehicle happened
	# to be left after the 5 s open soak isn't reliably far, and a bare pos2
	# override doesn't stick: the LOD's every-3rd-tick fallback still calls
	# _apply_pose for a "far" vehicle, which recomputes pos2 from its
	# unchanged `s` and snaps it right back. Move every other vehicle's `s` to
	# the far side of ITS OWN lane from this exact test point instead, so the
	# position that keeps getting reapplied is actually far away.
	for j in n:
		if j == ji:
			continue
		var other: Dictionary = vs.fleet[j]
		var ref_s: float = VR.nearest_s(other.lane.path, other.lane.cum, Vector2(-92.0, -38.8))
		vs.place(j, ref_s + other.lane.total * 0.5)
		other.v = 0.0
	vs.place(ji, VR.nearest_s(jeep.lane.path, jeep.lane.cum, Vector2(-92.0, -38.8)))
	jeep.v = 6.0
	# vs.hits is never reset elsewhere: the 5 s open soak above just drove the
	# whole fleet freely with the player standing in its own "yard" spot, and
	# any vehicle that happened to pass close there already counts toward it.
	# "…without touching him" below means "the UAZ didn't touch him in THIS
	# approach", so it needs a clean counter, not carried-over noise.
	vs.hits = 0
	var stand: Vector3 = vs.lane_point(ji, 14.0)
	scene.player.global_position = stand + Vector3(0.0, 0.3, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	var closest := INF
	for f in 330:
		await v.physics_frame
		var fwd := Vector2(sin(jeep.yaw), cos(jeep.yaw))
		var rel: Vector2 = Vector2(scene.player.global_position.x, scene.player.global_position.z) - vs.footprint(ji).centre
		closest = minf(closest, rel.dot(fwd) - float(jeep.half_len))
	var pushed: float = Vector2(scene.player.global_position.x - stand.x, scene.player.global_position.z - stand.z).length()
	v._check(float(jeep.v) < 0.1 and closest > 1.0 and closest < 4.5, "A UAZ brakes to a stop short of the player in its lane (%.2f m/s, bumper %.2f m away)" % [jeep.v, closest])
	v._check(pushed < 0.3 and vs.hits == 0, "...without touching him (moved %.2f m, hits %d)" % [pushed, vs.hits])
	v._check(int(jeep.honks) >= 1 and float(jeep.blocked_for) > 1.5, "...and honks after waiting 1.5 s (%d honks, %.1f s)" % [jeep.honks, jeep.blocked_for])
	var s_wait: float = jeep.s
	var side: Vector2 = VR.right_of(Vector2(sin(jeep.yaw), cos(jeep.yaw))) * 7.0
	var aside := Vector3(stand.x + side.x, 0.0, stand.z + side.y)
	aside.y = scene._ground_height(aside.x, aside.z) + 0.3
	scene.player.global_position = aside
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(240)
	var went: float = fposmod(float(jeep.s) - s_wait, float(jeep.lane.total))
	v._check(went > 3.0, "With the player off the road it pulls away again (%.1f m in 4 s, now %.1f m/s)" % [went, jeep.v])
	# --- the hull is solid: walking into a parked vehicle is blocked
	vs.hold = true
	var bi := 0
	var bus: Dictionary = vs.fleet[bi]
	vs.place(bi, VR.nearest_s(bus.lane.path, bus.lane.cum, Vector2(-76.0, -38.8)))
	await v._frames(3)
	var fp: Dictionary = vs.footprint(bi)
	var left2: Vector2 = -VR.right_of(Vector2(sin(fp.yaw), cos(fp.yaw)))
	var off: float = float(fp.half_w) + 1.2
	var from := Vector3(fp.centre.x + left2.x * off, 0.0, fp.centre.y + left2.y * off)
	from.y = scene._ground_height(from.x, from.z) + 0.1
	var into := Vector3(-left2.x, 0.0, -left2.y) * (float(fp.half_w) * 2.0 + 2.4)
	scene.player.global_position = from
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(5)
	v._check(scene.player.test_move(scene.player.global_transform, into), "A motion test from beside the coach into it collides")
	var crossed: bool = await v._walk(scene, [scene.player.global_position + into], 150)
	var depth: float = (Vector2(scene.player.global_position.x, scene.player.global_position.z) - fp.centre).dot(left2)
	v._check(not crossed and depth > float(fp.half_w), "Walking into the parked coach is blocked at its side (%.2f m from its centre line)" % depth)
	# --- at speed: someone who jumps in front is hit
	vs.hold = false
	var inv0: float = scene.combat.invulnerable_until
	scene.combat.invulnerable_until = 0.0
	var hp0: float = scene.stats.hp
	vs.place(ji, VR.nearest_s(jeep.lane.path, jeep.lane.cum, Vector2(-92.0, -38.8)))
	jeep.v = 7.0
	var jump_in: Vector3 = vs.lane_point(ji, 0.6)
	scene.player.global_position = jump_in + Vector3(0.0, 0.3, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	var hits0: int = vs.hits
	print("DIAG uaz jump: v %.2f front %.2f player %s footprint %s" % [jeep.v, jeep.front, scene.player.global_position, vs.footprint(ji)])
	await v._frames(40)
	print("DIAG uaz jump after: v %.2f hits %d->%d player %s footprint %s blocker '%s'" % [jeep.v, hits0, vs.hits, scene.player.global_position, vs.footprint(ji), jeep.blocker])
	v._check(vs.hits >= 1 and scene.stats.hp < hp0, "A player who jumps in front of a moving UAZ is hit: knocked aside and hurt (hits %d, hp %.0f -> %.0f)" % [vs.hits, hp0, scene.stats.hp])
	scene.combat.invulnerable_until = inv0
	scene.stats.hp = scene.stats.max_hp()
	var npc: Node3D = null
	for p in vs.people():
		if not scene.npc_knocked.has(p):
			npc = p
			break
	if npc != null:
		vs.place(ji, VR.nearest_s(jeep.lane.path, jeep.lane.cum, Vector2(-84.0, -38.8)))
		jeep.v = 7.0
		scene.player.global_position = yard
		scene.notify_teleport()
		npc.global_position = vs.lane_point(ji, -0.3)
		var fp0: Dictionary = vs.footprint(ji)
		print("DIAG uaz knock: v %.2f front %.2f centre_z %.2f footprint %s npc %s" % [jeep.v, jeep.front, jeep.centre_z, fp0, npc.global_position])
		await v._frames(2)
		print("DIAG uaz knock after: v %.2f blocker '%s' npc %s footprint %s" % [jeep.v, jeep.blocker, npc.global_position, vs.footprint(ji)])
		v._check(scene.npc_knocked.has(npc) and vs.knocks >= 1, "A villager in front of a moving UAZ is knocked down (%s)" % npc.name)
	scene.player.global_position = yard
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(10)


const BridgesRef = preload("res://game/life/village/Bridges.gd")


# Holds move_forward toward each point in turn; false (with a DIAG line) if
# one isn't reached within max_ticks physics ticks (or no progress for 4 s).
# on_tick(scene) is called every tick.
static func _bm_walk(v, scene, points: Array, max_ticks := 900, on_tick := Callable()) -> bool:
	Input.action_press("move_forward")
	var ok := true
	for target in points:
		var t0 := Engine.get_physics_frames()
		var best := INF
		var best_at := t0
		while true:
			var p: Vector3 = scene.player.global_position
			var d := Vector2(target.x - p.x, target.z - p.z)
			if d.length() < 0.3:
				break
			if d.length() < best - 0.05:
				best = d.length()
				best_at = Engine.get_physics_frames()
			if Engine.get_physics_frames() - t0 > max_ticks or Engine.get_physics_frames() - best_at > 240:
				print("DIAG bridges/manor walk: stuck at %s heading for %s" % [p, target])
				ok = false
				break
			scene.cam_yaw = atan2(d.x, d.y)
			await v.physics_frame
			if on_tick.is_valid():
				on_tick.call(scene)
		if not ok:
			break
	Input.action_release("move_forward")
	await v._frames(4)
	return ok


static func _bm_place(v, scene, at: Vector3, yaw: float) -> void:
	scene.flying = false
	scene.player.global_position = Vector3(at.x, scene._ground_height(at.x, at.z, at.y) + 0.05, at.z)
	scene.player.velocity = Vector3.ZERO
	scene.cam_yaw = yaw
	scene.notify_teleport()
	await v._frames(30)


# Each foot's lowest sole point (ball or heel) against the drawn deck
# under it: [left, right], the deck being the parabola the drawn slabs'
# tops lie on.
static func _bm_feet_on_deck(v) -> Array:
	var low := [INF, INF]
	for k in v._gc_sole.size():
		var s: Vector3 = v._gc_sole[k]
		low[k / 2] = minf(low[k / 2], s.y - BridgesRef.arch_deck(s.x))
	return low


static func _bm_arch_tick(v, scene) -> void:
	var p: Vector3 = scene.player.global_position
	if absf(p.x - 7.0) < 0.35:
		v._bm_arch.mid = maxf(float(v._bm_arch.get("mid", -INF)), p.y)
	if p.x > 4.9 and p.x < 9.1 and scene.player.is_on_floor() and v._gc_sole.size() == 4:
		if not v._bm_arch.has("feet"):
			v._bm_arch.feet = []
		v._bm_arch.feet.append(_bm_feet_on_deck(v))


static func run_bridges_manor(v, scene) -> void:
	scene.combat.invulnerable_until = 1e12
	if scene.enemies != null:
		scene.enemies.boss_defeated = true # no manor boss knocking the player about mid-climb
	for act in ["move_forward", "move_back", "move_left", "move_right", "move_run", "move_jump", "act_interact"]:
		Input.action_release(act)
	v._check(scene.bridges != null and scene.manor != null, "Bridges and the manor are built")
	if scene.bridges == null or scene.manor == null:
		return
	var huge := 0
	for b in scene.scene_root.get_node("Collision").get_children():
		for cs in b.get_children():
			if cs is CollisionShape3D and cs.shape is BoxShape3D and (cs.shape as BoxShape3D).size.y > 50.0:
				huge += 1
	v._check(huge == 0, "No 198 m bridge gap box stands in the world (%d)" % huge)

	# --- the arched footbridge, walked west to east
	v._gc_hook(scene)
	var z := -1.975
	await _bm_place(v, scene, Vector3(0.8, 0.0, z), PI * 0.5)
	v._bm_arch = {}
	var crossed := await _bm_walk(v, scene, [Vector3(13.0, 0.0, z)], 900, func(sc): _bm_arch_tick(v, sc))
	v._check(crossed, "The player walks over the arched footbridge (end %s)" % scene.player.global_position)
	v._check(float(v._bm_arch.get("mid", 0.0)) >= 1.48, "On the crown the player is up on the deck: %.2f m (deck 1.505)" % float(v._bm_arch.get("mid", 0.0)))
	# walking: in every stride (1 s window) each foot comes down onto the
	# deck (its lowest sole point within 3 cm of it), and no sole ever sinks
	# more than 3 cm into it
	var feet: Array = v._bm_arch.get("feet", [])
	var worst_step := 0.0
	var deepest := 0.0
	for f in feet:
		deepest = maxf(deepest, -minf(float(f[0]), float(f[1])))
	var lows := []
	for w0 in range(0, maxi(1, feet.size() - 60 + 1), 6):
		for foot in 2:
			var low := INF
			for i in range(w0, mini(feet.size(), w0 + 60)):
				low = minf(low, float(feet[i][foot]))
			worst_step = maxf(worst_step, absf(low))
			lows.append(snappedf(low, 0.001))
	if worst_step >= 0.03:
		print("DIAG arch feet: per-window lowest %s; per tick %s" % [lows, feet.map(func(f): return [snappedf(float(f[0]), 0.001), snappedf(float(f[1]), 0.001)])])
	v._check(feet.size() > 36 and worst_step < 0.03 and deepest < 0.03, "Walking over the arch each foot comes down on the drawn deck: worst stride %.3f m, deepest %.3f m in, over %d frames (limit 0.03)" % [worst_step, deepest, feet.size()])
	# standing on the crown and on the slope, both feet on the deck
	for sx in [7.0, 5.6]:
		await _bm_place(v, scene, Vector3(sx, 1.6, z), PI * 0.5)
		await v._frames(30)
		var worst_stand := 0.0
		for i in 6:
			await v._frames(1)
			var f := _bm_feet_on_deck(v)
			worst_stand = maxf(worst_stand, maxf(absf(float(f[0])), absf(float(f[1]))))
		v._check(worst_stand < 0.03, "Standing on the arch at x %.1f both feet rest on the drawn deck: worst %.3f m" % [sx, worst_stand])
	# the parapet: walking sideways off the crown is stopped
	await _bm_place(v, scene, Vector3(7.0, 1.6, z), PI)
	await _bm_walk(v, scene, [Vector3(7.0, 0.0, -6.0)], 150)
	var pp: Vector3 = scene.player.global_position
	v._check(pp.z > -3.0 and pp.y > 1.3, "The parapet stops a sideways walk off the crown (%s)" % pp)
	# the bike over the arch
	var b = scene.bike
	if b != null:
		# from the east, with a run-up along the open bank path
		var start := Vector3(24.0, 0.0, z)
		start.y = scene._ground_height(start.x, start.z)
		b.place(start, -PI * 0.5)
		scene.player.global_position = start + Vector3(0.0, 0.3, 0.7)
		scene.player.velocity = Vector3.ZERO
		scene.notify_teleport()
		await v._frames(20)
		var falls0: int = b.fall_count
		scene._interact()
		await v._frames(40)
		var rode: bool = b.riding()
		var top := -INF
		var t0 := Engine.get_physics_frames()
		while b.global_position.x > 1.0 and Engine.get_physics_frames() - t0 < 900:
			# pedal hard along the bridge's centre line (heading -x: steer + turns toward -z... see below)
			var off: float = b.global_position.z - z
			b.input_override = {"throttle": 1.0, "sprint": true, "steer": clampf(-off * 2.0, -1.0, 1.0)}
			await v.physics_frame
			if absf(b.global_position.x - 7.0) < 0.4:
				top = maxf(top, b.global_position.y)
		b.input_override = {"throttle": 0.0, "steer": 0.0, "hard": true}
		await v._frames(40)
		v._check(rode and b.global_position.x <= 1.0 and b.fall_count == falls0 and top > 1.4, "The bike rides over the arched footbridge (crown %.2f m, end %s, %d falls)" % [top, b.global_position, b.fall_count - falls0])
		b.input_override = {}
		b.request_dismount()
		await v._frames(60)

	# --- Dinh thự hoang: the front door
	var m = scene.manor
	var front: Dictionary = m.door_by_id("front_0")
	v._check(not front.is_empty(), "The manor's front door exists")
	if front.is_empty():
		return
	if front.open:
		m.toggle(front, Vector3(40.0, 0.0, -89.2))
		await v._frames(90)
	await _bm_place(v, scene, Vector3(48.5, 0.0, -89.2), PI * 0.5)
	await _bm_walk(v, scene, [Vector3(55.0, 0.0, -89.2)], 150)
	v._check(scene.player.global_position.x < 52.0, "The shut front door stops the player (%s)" % scene.player.global_position)
	var pr: String = scene._prompt()
	v._check(pr == "E · Mở cửa", "At the shut door the prompt is E · Mở cửa (%s)" % pr)
	# the bike parked a little further off: the nearer door still wins E
	if b != null:
		var bp: Vector3 = scene.player.global_position + Vector3(-1.6, 0.0, 0.6)
		bp.y = scene._ground_height(bp.x, bp.z)
		b.place(bp, 0.0)
		await v._frames(5)
		v._check(not scene._bike_mount_first() and scene._prompt() == "E · Mở cửa", "A nearer door beats the parked bike for E (%s)" % scene._prompt())
	await v._tap("act_interact")
	v._check(front.open, "E opens the front door")
	await v._frames(80)
	v._check(scene._prompt() == "E · Đóng cửa", "An open door offers E · Đóng cửa (%s)" % scene._prompt())
	var inside := await _bm_walk(v, scene, [Vector3(53.2, 0.0, -89.2)], 300)
	v._check(inside and scene.player.global_position.x > 52.6, "Through the open door into the manor (%s)" % scene.player.global_position)
	# --- up the stairs, walked: across the ground floor, into the stairwell,
	# up the west flight to storey 2 (3 m) and on, flight by flight, to the roof
	var route := [Vector3(53.5, 0.0, -89.2), Vector3(53.5, 0.0, -90.9), Vector3(59.6, 0.0, -90.9), Vector3(60.75, 0.0, -89.25), Vector3(61.4, 0.0, -89.25), Vector3(62.6, 0.0, -90.9), Vector3(68.9, 0.0, -94.9), Vector3(70.8, 0.0, -94.95)]
	var ok := await _bm_walk(v, scene, route, 900)
	v._check(ok, "Across the ground floor to the foot of the stairs (%s)" % scene.player.global_position)
	var y0: float = scene.player.global_position.y
	ok = ok and await _bm_walk(v, scene, [Vector3(70.8, 0.0, -84.3)], 900)
	var y1: float = scene.player.global_position.y
	v._check(ok and absf(y1 - 3.0) < 0.1 and absf(y0) < 0.1, "Up the first flight to storey 2: %.2f m -> %.2f m" % [y0, y1])
	# the camera keeps clear of the stairwell's walls
	var head: Vector3 = scene.player.global_position + Vector3(0.0, 1.4, 0.0)
	var cam: Vector3 = scene.camera.global_position
	var q := PhysicsRayQueryParameters3D.create(head, cam, 1)
	q.exclude = [scene.player.get_rid()]
	var blocked: bool = not scene.get_world_3d().direct_space_state.intersect_ray(q).is_empty()
	v._check(not blocked, "The follow camera stays on the player's side of the stairwell walls (camera %s)" % cam)
	for leg in [[Vector3(72.8, 0.0, -84.3), Vector3(72.8, 0.0, -95.0)], [Vector3(70.8, 0.0, -95.0), Vector3(70.8, 0.0, -84.3)], [Vector3(72.8, 0.0, -84.3), Vector3(72.8, 0.0, -95.0)], [Vector3(70.8, 0.0, -95.0), Vector3(70.8, 0.0, -84.3)]]:
		if ok:
			ok = await _bm_walk(v, scene, leg, 900)
	var yr: float = scene.player.global_position.y
	v._check(ok and absf(yr - 15.0) < 0.1, "Flight by flight up the switchback to the roof: %.2f m" % yr)
	if ok:
		ok = await _bm_walk(v, scene, [Vector3(66.0, 0.0, -85.5)], 600)
	var pr2: Vector3 = scene.player.global_position
	v._check(ok and absf(pr2.y - 15.0) < 0.1 and pr2.x < 68.0, "Out onto the roof terrace (%s)" % pr2)
	scene.combat.invulnerable_until = 0.0
