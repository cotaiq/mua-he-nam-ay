extends SceneTree
# tools/paintball/ProbeWalk.gd — one bot at a time walks from its base to
# every spot of its side on the bare paintball field; prints the ones it
# cannot reach in 25 s (and where it stopped).

const PaintballArena = preload("res://game/life/activities/paintball/PaintballArena.gd")
const PaintballBot = preload("res://game/life/activities/paintball/PaintballBot.gd")


class FakeGame extends Node3D:
	var player: CharacterBody3D
	var cam_yaw := 0.0
	var heading_angle := 0.0
	var movement_locked := false
	func _ground_height(_x: float, _z: float) -> float:
		return 0.0
	func _ready() -> void:
		var floor_body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		cs.shape = WorldBoundaryShape3D.new()
		floor_body.add_child(cs)
		add_child(floor_body)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var g := FakeGame.new()
	root.add_child(g)
	await process_frame
	g.player = CharacterBody3D.new()
	g.add_child(g.player)
	g.player.global_position = Vector3(40, 0, -60)
	var a = PaintballArena.new()
	g.add_child(a)
	a.game = g
	a.include_player = false
	a.setup_at(Vector3(89, 0, -87), Vector3(65.3, 0, -85.8))
	await physics_frame
	await physics_frame
	a.start("loai", "vua")
	a.step(0.05)
	await physics_frame
	await physics_frame
	a.step(0.05)
	print("WALK nav ready %s spots %d" % [a.nav.ready(), a.spots.size()])
	for sp in a.spots:
		if sp.id == "r_yard_hay":
			print("WALK yard p=%s hold=%s closest(hold)=%s" % [sp.p, sp.hold, a.nav_closest(sp.hold + Vector3(0, 0.3, 0))])
	var bot = a.bots[0]
	for b in a.bots:
		if b != bot:
			b.teleport(Vector3(40 + a.bots.find(b) * 2.0, 0.0, -60.0))
	var fails := 0
	for sp in a.spots:
		var team := int(sp.team) if int(sp.team) >= 0 else 0
		bot.team = team
		bot.teleport(a.base_point(team) + Vector3(0, 0.3, 0))
		bot.spot = sp
		bot.goal = sp.hold
		bot.set_state(PaintballBot.S.MOVE)
		bot.path = PackedVector3Array()
		var t := 0.0
		var ok := false
		while t < 25.0:
			bot.tick(0.05)
			t += 0.05
			if bot._arrived(sp.hold):
				ok = true
				break
		if not ok:
			fails += 1
			print("WALK FAIL %s hold=%s stopped at %s (stuck %d) path %s i=%d on_floor=%s wall=%s" % [sp.id, sp.hold, bot.pos, bot.stuck_events, bot.path, bot.path_i, bot.body.is_on_floor(), bot.body.is_on_wall()])
			for k in bot.body.get_slide_collision_count():
				var c: KinematicCollision3D = bot.body.get_slide_collision(k)
				print("   hit ", c.get_collider(), " ", (c.get_collider() as Node).get_parent().name if c.get_collider() is Node else "", " at ", c.get_position(), " n ", c.get_normal())
		else:
			print("WALK ok %s in %.1f s" % [sp.id, t])
	print("WALK %d / %d spots reached" % [a.spots.size() - fails, a.spots.size()])
	quit()
