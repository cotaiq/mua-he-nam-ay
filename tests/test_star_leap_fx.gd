extends "res://tests/TestCase.gd"
# VFX wave (STAR): Bước Nhảy Sao's effect is drawn from the real jump. The trail
# rides the points the player really flew through (also a short or blocked jump),
# and the landing impact sits exactly at the touch-down point, scaled to the skill radius.

const StarLeapFx = preload("res://game/vfx/StarLeapFx.gd")
const PlayerSkillsScript = preload("res://game/PlayerSkills.gd")
const SkillsScript = preload("res://game/Skills.gd")
const Stats = preload("res://game/PlayerStats.gd")
const CombatScript = preload("res://game/Combat.gd")


func _root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root


# The runner calls tests from _initialize, before the root is inside the tree: wait a frame.
func _tree() -> void:
	if not _root().is_inside_tree():
		await (Engine.get_main_loop() as SceneTree).process_frame


# A ballistic jump like PlayerSkills._star_leap's: vel = dir * dist/1.1 + up 9, gravity 16.
func _fly(fx: Node3D, feet: Vector3, vel0: Vector3, seconds: float, dt := 1.0 / 60.0) -> Vector3:
	var pos := feet + Vector3(0.0, 0.9, 0.0)
	var vel := vel0
	var t := 0.0
	while t < seconds:
		vel.y -= 16.0 * dt
		pos += vel * dt
		fx.track(pos, vel, dt)
		fx._process(dt)
		t += dt
	return pos


func test_trail_follows_the_flight_path() -> void:
	await _tree()
	var fx: Node3D = StarLeapFx.start(_root(), Vector3(2.0, 0.0, 3.0), Vector3.RIGHT)
	check(fx.flying, "flying after launch")
	var end := _fly(fx, Vector3(2.0, 0.0, 3.0), Vector3(7.5, 9.0, 0.0) , 0.5)
	var pts: Array = fx.trail_points()
	check(pts.size() > 20, "the trail holds many points (%d)" % pts.size())
	var last: Vector3 = pts[pts.size() - 1]
	check(last.distance_to(end) < 0.01, "the trail head is the player's current position (%s vs %s)" % [last, end])
	check(fx.head_position().distance_to(end) < 0.01, "head_position() agrees")
	var rising := true
	var apex := -1e9
	for p in pts:
		apex = maxf(apex, (p as Vector3).y)
	check(apex > 2.0 and apex <= end.y + 3.0, "points climb with the arc (apex %f)" % apex)
	# every point lies on the real parabola x = 2 + 7.5 t: x grows monotonically along the trail
	for i in range(1, pts.size()):
		if (pts[i] as Vector3).x < (pts[i - 1] as Vector3).x - 0.001:
			rising = false
	check(rising, "points are ordered along the path")
	fx.stop()
	fx.free()


func test_low_fps_is_filled_between_frames() -> void:
	await _tree()
	var fx: Node3D = StarLeapFx.start(_root(), Vector3.ZERO, Vector3.RIGHT)
	_fly(fx, Vector3.ZERO, Vector3(7.0, 9.0, 0.0), 0.5, 0.125) # 8 fps
	var pts: Array = fx.trail_points()
	check(pts.size() > 12, "Hermite fill gives a smooth ribbon at 8 fps (%d)" % pts.size())
	var max_gap := 0.0
	for i in range(1, pts.size()):
		max_gap = maxf(max_gap, (pts[i] as Vector3).distance_to(pts[i - 1]))
	check(max_gap < 0.5, "no big straight segments (%f m)" % max_gap)
	fx.stop()
	fx.free()


func test_blocked_short_jump_draws_a_short_trail() -> void:
	await _tree()
	var fx: Node3D = StarLeapFx.start(_root(), Vector3.ZERO, Vector3.RIGHT)
	_fly(fx, Vector3.ZERO, Vector3(7.5, 9.0, 0.0), 0.12) # stopped by a wall after 0.12 s
	fx.end() # the leap was cut
	var pts: Array = fx.trail_points()
	var far := 0.0
	for p in pts:
		far = maxf(far, (p as Vector3).x)
	check(far < 1.2, "a cut jump never draws the baked 7.5 m arc (reach %f m)" % far)
	check(not fx.flying, "no longer flying")
	# fades out and frees itself
	for i in 80:
		fx._process(0.02)
	check(fx.trail_points().is_empty(), "the old trail has faded away")
	fx.stop()
	fx.free()


func test_impact_is_at_the_landing_point() -> void:
	await _tree()
	var fx: Node3D = StarLeapFx.start(_root(), Vector3(1.0, 0.0, 1.0), Vector3.RIGHT)
	_fly(fx, Vector3(1.0, 0.0, 1.0), Vector3(6.0, 9.0, 0.0), 0.6)
	var land := Vector3(5.2, 0.4, 1.0) # where the player really touched down (a slope, not the baked spot)
	fx.land(land, Vector3(0.0, 0.98, 0.2).normalized(), 3.5)
	check(fx.landed and not fx.flying, "landed")
	check(fx.impact_pos == land, "impact recorded at the landing point")
	near(fx.impact_radius, 3.5, "impact radius is the skill radius")
	var rings := 0
	var biggest := 0.0
	for e in fx._timers:
		if e.kind == "ring":
			rings += 1
			var n: Node3D = e.node
			check(n.global_position.distance_to(land) < 0.2, "ring centred on the landing point (%s)" % n.global_position)
			biggest = maxf(biggest, n.global_transform.basis.get_scale().x)
	check(rings >= 3, "main ring and two ripples (%d)" % rings)
	check(biggest >= 3.5 and biggest < 6.0, "the biggest ring is scaled to the radius (%f)" % biggest)
	# the shards start from the landing point too
	check((fx._shard_state[0].pos as Vector3).distance_to(land) < 1.0, "shards burst from the landing point")
	# everything finishes and the node frees itself
	for i in 200:
		fx._process(0.02)
	check(fx._timers.is_empty(), "all impact pieces expired")
	check(fx._shards == null, "shards expired")
	fx.stop()
	fx.free()


func test_shards_bounce_on_the_ground() -> void:
	await _tree()
	var fx: Node3D = StarLeapFx.start(_root(), Vector3.ZERO, Vector3.RIGHT)
	fx.land(Vector3(0.0, 0.0, 0.0), Vector3.UP, 3.0)
	var min_h := 1e9
	var bounced := false
	for i in 60:
		fx._process(1.0 / 60.0)
		for s in fx._shard_state:
			min_h = minf(min_h, (s.pos as Vector3).y)
			if s.bounces > 0:
				bounced = true
	check(min_h > -0.01, "no shard goes through the ground (%f)" % min_h)
	check(bounced, "shards bounce")
	fx.stop()
	fx.free()


# ---- PlayerSkills wiring: a stand-in player flies the real ballistic arc.
class FakeBody:
	extends Node3D
	var velocity := Vector3.ZERO
	var on_floor := true
	var normal := Vector3.UP

	func is_on_floor() -> bool:
		return on_floor

	func get_floor_normal() -> Vector3:
		return normal


class FakeFx:
	extends RefCounted
	var dusts: Array = []

	func dust(pos: Vector3, k := 1.0) -> void:
		dusts.append([pos, k])

	func ring(_pos: Vector3, _r: float, _c := Color.WHITE, _l := 0.5) -> void:
		pass


class FakeGame:
	extends RefCounted
	var heading_angle := PI * 0.5
	var player := FakeBody.new()
	var scene_root := Node3D.new()
	var fx := FakeFx.new()
	var audio = null
	var flying := false
	var roll_left := 0.0
	var cam_shake := 0.0
	var toasts: Array = []

	func _toast(text: String, _big := false) -> void:
		toasts.append(text)


class FakeCombat:
	extends "res://game/Combat.gd"
	var hits: Array = []

	func hit_sphere(center: Vector3, radius: float, _dmg: float, _kb: float, _opts := {}) -> int:
		hits.append([center, radius])
		return 0


func test_player_skills_trail_and_impact_follow_the_player() -> void:
	await _tree()
	var g := FakeGame.new()
	_root().add_child(g.scene_root)
	g.scene_root.add_child(g.player)
	var stats := Stats.new()
	var skills := SkillsScript.new()
	skills.ranks["star_leap"] = 3
	var c := FakeCombat.new()
	var ps: Node = PlayerSkillsScript.new()
	ps.setup(g, stats, skills, c)
	stats.stamina = stats.max_stamina()
	g.player.position = Vector3(0.0, 0.0, 0.0)
	ps._star_leap()
	check(ps.leaping(), "leap started")
	var fx: Node3D = ps._leap_fx
	check(is_instance_valid(fx) and fx.flying, "the effect is started with the leap")
	# the player flies: gravity 16, blocked by a "wall" at x = 3: velocity.x is cut at t = 0.4
	var dt := 1.0 / 60.0
	var t := 0.0
	g.player.on_floor = false
	var landed_at := Vector3.ZERO
	while t < 3.0 and ps.leaping():
		var v := g.player.velocity
		v.y -= 16.0 * dt
		if g.player.position.x >= 3.0:
			v.x = 0.0
		g.player.velocity = v
		g.player.position += v * dt
		if g.player.position.y <= 0.0 and v.y < 0.0:
			g.player.position.y = 0.0
			g.player.on_floor = true
			landed_at = g.player.position
		ps._tick_leap(dt)
		fx._process(dt)
		t += dt
	check(not ps.leaping(), "leap finished")
	check(landed_at.x > 2.9 and landed_at.x < 3.5, "the wall cut the jump short (%s)" % landed_at)
	check(fx.landed, "impact fired")
	check(fx.impact_pos.distance_to(landed_at) < 0.001, "impact sits at the real landing point (%s vs %s)" % [fx.impact_pos, landed_at])
	near(fx.impact_radius, skills.v("star_leap", "radius"), "scaled to the skill radius")
	check(c.hits.size() == 1 and (c.hits[0][0] as Vector3).distance_to(landed_at) < 0.001, "damage lands at the same point")
	var reach := 0.0
	for p in fx.trail_points():
		reach = maxf(reach, (p as Vector3).x)
	check(reach < 3.6, "the trail never goes past where the player was (%f)" % reach)
	fx.stop()
	fx.free()
	ps.free()
	c.free()
	g.scene_root.free()
