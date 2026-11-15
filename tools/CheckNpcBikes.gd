extends "res://VerifyGame.gd"
# W4 fix (15/11/2026): the NPC cyclists' wheels must sit ON the drawn road,
# not sink into it. Village roads (and yards) are a ray-only GroundCover
# layer ~10 cm above the terrain collision, and _pose_cyclist used to place
# the bike at the terrain height, so both wheels rode ~10 cm under the
# surface (Thuong's screenshot: children cycling on the village road with
# the wheels cut into the ground).
#
# This probe pins a late-afternoon clock (17:10 — the pupils ride their
# after-school loops, the grown-ups run errands), waits for the ground-cover
# bake, then samples every visible, moving NPC bike: the bike's origin y
# versus the drawn surface under it (a physics ray onto the GroundCover +
# terrain layers) must stay within 2 cm at >= 10 distinct points that lie on
# a drawn surface (the surface at least 3 cm above the terrain, so bare
# terrain samples do not dilute the check).
#
# Usage: godot --headless --path . --script res://tools/CheckNpcBikes.gd
# Output: per-sample lines, then "NPC BIKE CHECK: PASS" or the failures.

const GROUND_COVER := 1 << 18
const TOLERANCE := 0.02 # m: the frame may sit at the wheels' average
const MIN_POINTS := 10
const MIN_LIFT := 0.03 # m over the terrain that makes a point "drawn surface"


func _surface_y(space, x: float, z: float, base: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, base + 1.2, z), Vector3(x, base - 1.0, z), GROUND_COVER | 1)
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return NAN
	return float(hit.position.y)


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 17, "minute": 10, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	await _frames(12)
	scene.combat.invulnerable_until = 1e9
	# the ground-cover bake spreads over the first frames; the roads are not
	# ray-solid until it is done
	for i in 300:
		var gc = scene.get("ground_cover")
		if gc != null and bool(gc.get("done")):
			break
		await _frames(4)
	var life = scene.get("npc_life")
	_check(life != null and not life.cyclists.is_empty(), "the village cyclists exist (%d)" % (life.cyclists.size() if life != null else 0))
	if life == null or life.cyclists.is_empty():
		print("NPC BIKE CHECK: ", str(failures))
		_hb_stop()
		quit(1)
		return
	var space = (scene as Node3D).get_world_3d().direct_space_state
	var samples: Array = [] # [x, z, delta, on-drawn]
	var seen := {} # 0.5 m grid -> worst delta in that cell
	var worst := 0.0
	var riding := 0
	for i in 1500: # ~25 s of frames at 2 frames a sample
		await _frames(2)
		for n in life.cyclists:
			var b = n.bike
			if b == null or not is_instance_valid(b) or not b.visible:
				continue
			if n.mode == "hidden":
				continue
			riding += 1
			var p: Vector3 = b.global_position
			var base: float = float(scene._ground_height(p.x, p.z))
			var road: float = _surface_y(space, p.x, p.z, base)
			if is_nan(road) or road - base < MIN_LIFT:
				continue # bare terrain under the wheels: says nothing about the bug
			var delta: float = p.y - road
			worst = maxf(worst, absf(delta))
			var key := Vector2i(roundi(p.x * 2.0), roundi(p.z * 2.0))
			if not seen.has(key):
				seen[key] = absf(delta)
				samples.append([p.x, p.z, delta])
		if samples.size() >= 40:
			break
	_check(riding > 0, "some cyclist is out with a bike (%d sightings)" % riding)
	_check(samples.size() >= MIN_POINTS, "at least %d distinct points on drawn surfaces measured (%d)" % [MIN_POINTS, samples.size()])
	for s in samples:
		print("NPC BIKE SAMPLE  x %8.2f  z %8.2f   bike y - road y = %+6.3f m" % [float(s[0]), float(s[1]), float(s[2])])
	_check(worst <= TOLERANCE, "every NPC bike sits on the drawn road within 2 cm (worst %.3f m over %d points)" % [worst, samples.size()])
	print("NPC BIKE CHECK: ", "PASS" if failures.is_empty() else str(failures))
	_hb_stop()
	quit(0 if failures.is_empty() else 1)
