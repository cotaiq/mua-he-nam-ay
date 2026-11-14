extends "res://tests/TestCase.gd"

const PaintballArena = preload("res://game/life/activities/paintball/PaintballArena.gd")
const PaintballRules = preload("res://game/core/PaintballRules.gd")
const PaintballBot = preload("res://game/life/activities/paintball/PaintballBot.gd")
const PaintballShots = preload("res://game/life/activities/paintball/PaintballShots.gd")


class FakeGame extends Node3D:
	var player: CharacterBody3D
	var cam_yaw := 0.0
	var heading_angle := 0.0
	var movement_locked := false
	func _ground_height(_x: float, _z: float) -> float:
		return 0.0
	func _ready() -> void:
		# the village's terrain collider stands in as a flat floor
		var floor_body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		cs.shape = WorldBoundaryShape3D.new()
		floor_body.add_child(cs)
		add_child(floor_body)


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


# The field built at its real place (no manor, no village: the bare field).
func _make(with_player := false) -> Array:
	var g := FakeGame.new()
	_tree().root.add_child(g)
	await _tree().process_frame
	g.player = CharacterBody3D.new()
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.3
	cs.shape = cap
	cs.position = Vector3(0, 0.65, 0)
	g.player.add_child(cs)
	g.add_child(g.player)
	g.player.global_position = Vector3(40.0, 0.0, -60.0) # off the field
	var a = PaintballArena.new()
	g.add_child(a)
	a.game = g
	a.include_player = with_player
	a.setup_at(Vector3(89.0, 0.0, -87.0), Vector3(65.3, 0.0, -85.8))
	await _tree().physics_frame
	await _tree().physics_frame
	return [g, a]


# Starts a match and lets the navmesh come in (a physics frame after the bake)
# so the spots are resolved before the clock runs.
func _begin(a, mode: String, diff: String) -> bool:
	if not a.start(mode, diff):
		return false
	a.step(0.05)
	await _tree().physics_frame
	await _tree().physics_frame
	a.step(0.05)
	return not a.spots.is_empty()


func _ray(a, from: Vector3, to: Vector3) -> Dictionary:
	return a.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1))


func _run(a, secs: float, dt := 0.05) -> float:
	var t := 0.0
	while a.running() != "" and t < secs:
		a.step(dt)
		a.shots.step(dt)
		t += dt
	return t


func test_frame_and_bases() -> void:
	var m: Array = await _make()
	var a = m[1]
	check(a.wpos(89.0, -87.0).is_equal_approx(Vector3(89.0, 0.0, -87.0)), "the layout sits at its place")
	check(a.lpos(a.wpos(70.0, -90.0)).is_equal_approx(Vector2(70.0, -90.0)), "lpos undoes wpos")
	check(a.base_point(0).x > 100.0 and a.base_point(1).x < 70.0, "red holds the fort (east), blue the manor (west)")
	check(a.local(a.base_point(1)).x > 15.0 and a.local(a.base_point(0)).x < -12.0, "s runs toward the blue base")
	check(a.at_base(a.base_point(0), 0) and not a.at_base(a.base_point(1), 0), "at_base")
	check(not a.at_base(a.base_point(1) + Vector3(0, 3.0, 0), 1), "the floor above the blue base is not the base")
	m[0].free()


func test_field_is_solid() -> void:
	var m: Array = await _make()
	var a = m[1]
	var top: Dictionary = _ray(a, Vector3(87.6, 5.0, -87.0), Vector3(87.6, -1.0, -87.0))
	check(not top.is_empty() and absf(float(top.position.y) - 1.1) < 0.15, "the mound's top is 1.1 m up (%s)" % str(top.get("position", "none")))
	var wall: Dictionary = _ray(a, Vector3(95.0, 0.9, -87.0), Vector3(106.0, 0.9, -87.0))
	check(not wall.is_empty() and float(wall.position.x) > 100.5 and float(wall.position.x) < 102.6, "the fort's west rampart stops a ball (%s)" % str(wall.get("position", "none")))
	var deck: Dictionary = _ray(a, Vector3(108.5, 5.0, -82.0), Vector3(108.5, 0.5, -82.0))
	check(not deck.is_empty() and absf(float(deck.position.y) - 2.4) < 0.1, "the tower's deck is 2.4 m up (%s)" % str(deck.get("position", "none")))
	var stair: Dictionary = _ray(a, Vector3(106.9, 5.0, -86.4), Vector3(106.9, -1.0, -86.4))
	check(not stair.is_empty() and float(stair.position.y) > 0.9 and float(stair.position.y) < 1.5, "the stair climbs halfway there (%s)" % str(stair.get("position", "none")))
	var trench: Dictionary = _ray(a, Vector3(90.0, 0.6, -86.0), Vector3(90.0, 0.6, -65.0))
	check(not trench.is_empty() and float(trench.position.z) < -76.0, "the trench's south berm shields the north lane (%s)" % str(trench.get("position", "none")))
	m[0].free()


func test_navmesh_reaches_every_post() -> void:
	var m: Array = await _make()
	var a = m[1]
	check(await _begin(a, "loai", "vua"), "a match starts with its spots on the navmesh")
	check(a.nav.polygons > 50, "the navmesh is baked (%d polygons)" % a.nav.polygons)
	var p: PackedVector3Array = a.nav_path(a.base_point(0), a.base_point(1))
	check(p.size() >= 2 and p[p.size() - 1].distance_to(a.base_point(1)) < 0.8, "a path runs from the fort to the manor's base")
	var bad: Array = []
	for sp in a.spots:
		if sp.kind == "window" or str(sp.id) == "b_breach":
			continue # the manor is not in this bare test field
		var from: Vector3 = a.base_point(int(sp.team) if int(sp.team) >= 0 else 0)
		var path: PackedVector3Array = a.nav_path(from, sp.hold)
		if path.size() < 2 or path[path.size() - 1].distance_to(sp.hold) > 0.7:
			bad.append(str(sp.id))
	check(bad.is_empty(), "every spot can be walked to (%s)" % str(bad))
	var tower: Dictionary = {}
	for sp in a.spots:
		if sp.id == "r_tower_1":
			tower = sp
	check(not tower.is_empty() and absf(float(tower.p.y) - 2.4) < 0.2, "the tower's post is on its deck (%s)" % str(tower.get("p", "none")))
	a.cancel()
	m[0].free()


func test_cover_hides_and_lets_you_shoot() -> void:
	var m: Array = await _make()
	var a = m[1]
	await _begin(a, "loai", "vua")
	var hill: Vector3 = a.hill_centre() + Vector3(0, 1.08, 0)
	for id in ["r_fort_2", "h_west", "r_trench_c", "r_hut"]:
		var sp: Dictionary = {}
		for s in a.spots:
			if s.id == id:
				sp = s
		if sp.is_empty():
			check(false, "spot %s exists" % id)
			continue
		var crouched: Vector3 = sp.hold + Vector3(0, 0.75, 0)
		var face: Vector3 = sp.face
		check(not a.sees(face, crouched), "%s: a crouched child is hidden from where it faces" % id)
		check(a.sees(sp.p + Vector3(0, PaintballBot.EYE, 0), face) or id == "r_trench_c", "%s: standing up it sees out" % id)
	# balls aimed at a head just over the fort's rampart from the hill break on the bags
	var hits := 0
	var shots = a.shots
	shots.targets = {"dummy": {"node": a.get_node("."), "radius": 0.3, "height": 1.3, "team": 0}}
	var dummy := Node3D.new()
	a.add_child(dummy)
	dummy.global_position = Vector3(104.7, 0.0, -87.0)
	shots.targets.dummy.node = dummy
	var got: Array = []
	shots.ball_hit.connect(func(info): got.append(info))
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for k in 120:
		var from: Vector3 = hill + Vector3(rng.randf_range(-1.5, 1.5), 0.0, rng.randf_range(-1.5, 1.5))
		var dir := preload("res://game/life/activities/ArrowRules.gd").aim_for(from, dummy.global_position + Vector3(0, 1.2, 0), PaintballShots.SPEED)
		dir = dir.rotated(Vector3.UP, rng.randfn(0.0, deg_to_rad(1.5))).rotated(dir.cross(Vector3.UP).normalized(), rng.randfn(0.0, deg_to_rad(1.0)))
		shots.fire(from, dir * PaintballShots.SPEED, 1, "b")
		for i in 20:
			shots.step(1.0 / 60.0)
	for g in got:
		if str(g.target) == "dummy":
			hits += 1
	check(hits <= 3, "a child standing behind the rampart is all but safe (%d / 120 balls)" % hits)
	a.cancel()
	m[0].free()


func test_bot_matches_end_without_anyone_stuck() -> void:
	for mode in PaintballRules.MODES:
		var m: Array = await _make()
		var a = m[1]
		check(await _begin(a, mode, "kho"), "%s starts" % mode)
		var t := _run(a, 200.0)
		check(a.running() == "", "%s ended within the time (%.0f s)" % [mode, t])
		m[0].free()


func test_bots_keep_moving_and_out_of_walls() -> void:
	var m: Array = await _make()
	var a = m[1]
	await _begin(a, "doi", "vua")
	var stuck := 0
	var inside := 0
	var space: PhysicsDirectSpaceState3D = a.get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.15
	cap.height = 0.8
	q.shape = cap
	q.collision_mask = 1
	var t := 0.0
	while a.running() != "" and t < 60.0:
		a.step(0.05)
		a.shots.step(0.05)
		t += 0.05
		if int(t * 20.0) % 40 == 0:
			for b in a.bots:
				q.transform = Transform3D(Basis(), b.pos + Vector3(0, 0.75, 0))
				if not space.intersect_shape(q, 1).is_empty():
					inside += 1
	for b in a.bots:
		stuck += b.stuck_events
	check(stuck <= 4, "the bots hardly ever get stuck (%d times in 60 s)" % stuck)
	check(inside == 0, "no bot ends up inside a wall (%d)" % inside)
	var moved := 0
	for b in a.bots:
		if b.pos.distance_to(a.base_point(b.team)) > 6.0:
			moved += 1
	check(moved >= 5, "they spread over the field (%d of %d left their base)" % [moved, a.bots.size()])
	a.cancel()
	m[0].free()


# "Không quá dễ": standing in the open on the mound, the player is hit soon
# after the blue team sees them.
func test_standing_in_the_open_gets_you_hit() -> void:
	var times: Array = []
	for run in 3:
		var m: Array = await _make(true)
		var a = m[1]
		await _begin(a, "loai", "vua")
		_run(a, 3.1)
		var g = m[0]
		var spot: Vector3 = a.hill_centre() + Vector3(-2.0, 0.0, 0.0)
		var seen_t := -1.0
		var t := 0.0
		while t < 40.0 and not a.player_out and a.running() != "":
			g.player.global_position = spot
			a.step(0.05)
			a.shots.step(0.05)
			t += 0.05
			if seen_t < 0.0:
				for b in a.bots:
					if b.team == 1 and b.alive():
						for f in a.visible_foes(b):
							if f.id == "player":
								seen_t = t
		if a.player_out and seen_t >= 0.0:
			times.append(t - seen_t)
		else:
			times.append(99.0)
		a.cancel()
		m[0].free()
	times.sort()
	check(times[1] <= 3.5, "hit within ~3 s of being seen in the open (runs: %s)" % str(times))


# The legend's spots round the manor keep their ground: nothing of the field
# is built within 3 m of them, and the plant clearing stops at the manor's face.
func test_story_spots_keep_clear() -> void:
	var t: Dictionary = preload("res://game/core/DataStore.gd").table("paintball_arena")
	var Places = preload("res://game/Places.gd")
	var bad: Array = []
	for id in ["dinh_thu", "gieng", "hon_sen", "mo_sen", "gia_pha", "cua_so_den", "oan_hon"]:
		var sp: Vector2 = Places.xz(id)
		for s in t.get("structures", []):
			for k in ["a", "b", "c", "arc"]:
				if s.has(k):
					var p := Vector2(float(s[k][0]), float(s[k][1]))
					if p.distance_to(sp) < 3.0:
						bad.append("%s near %s" % [s.type, id])
	check(bad.is_empty(), "no structure within 3 m of a story spot (%s)" % str(bad))
	var zone: Array = PaintballArena.clear_zone()
	for id in ["dinh_thu", "gieng", "hon_sen", "mo_sen"]:
		var sp: Vector2 = Places.xz(id)
		check(not preload("res://game/world/AreaClear.gd").inside(zone, sp.x, sp.y), "the yard's %s keeps its plants" % id)
