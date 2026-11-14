extends "res://tests/TestCase.gd"

const PaintballShots = preload("res://game/life/activities/paintball/PaintballShots.gd")
const PaintballMeshes = preload("res://game/life/activities/paintball/PaintballMeshes.gd")


func _shots() -> Array:
	var host := Node3D.new()
	Engine.get_main_loop().root.add_child(host)
	await (Engine.get_main_loop() as SceneTree).process_frame
	var s = PaintballShots.new()
	host.add_child(s)
	return [host, s]


func test_ball_flies_and_drops() -> void:
	var m: Array = await _shots()
	var s = m[1]
	s.fire(Vector3(0, 1.5, 0), Vector3(0, 0, PaintballShots.SPEED), 0, "p")
	for i in 30:
		s.step(1.0 / 60.0)
	var b: Dictionary = s.balls[0]
	check(absf(float(b.pos.z) - 30.0) < 0.05, "60 m/s for 0.5 s")
	check(absf(float(b.pos.y) - (1.5 - 0.5 * 9.8 * 0.25)) < 0.02, "drops under gravity")
	for i in 40:
		s.step(1.0 / 60.0)
	check(s.balls.is_empty(), "gone after its life")
	m[0].free()


func test_hits_the_other_team_only() -> void:
	var m: Array = await _shots()
	var host: Node3D = m[0]
	var s = m[1]
	var mate := Node3D.new()
	host.add_child(mate)
	mate.global_position = Vector3(0, 0, 5)
	var foe := Node3D.new()
	host.add_child(foe)
	foe.global_position = Vector3(0, 0, 10)
	s.targets = {"ti": {"node": mate, "radius": 0.3, "height": 1.3, "team": 0}, "b1": {"node": foe, "radius": 0.3, "height": 1.3, "team": 1}}
	var got: Array = []
	s.ball_hit.connect(func(info: Dictionary): got.append(info))
	s.fire(Vector3(0, 1.0, 0), Vector3(0, 0, PaintballShots.SPEED), 0, "p")
	for i in 20:
		s.step(1.0 / 60.0)
	check(got.size() == 1 and str(got[0].target) == "b1", "passes the teammate, breaks on the opponent")
	check(absf(float(got[0].pos.z) - 9.7) < 0.15, "breaks on the capsule's surface")
	m[0].free()


func test_capsule_distance() -> void:
	var d := PaintballShots.seg_capsule(Vector3(-1, 1, 0), Vector3(1, 1, 0), Vector3.ZERO, 1.3, 0.3)
	check(d.x <= 0.3 and absf(d.y - 0.35) < 0.02, "straight through the middle: enters at the surface (t %.3f)" % d.y)
	d = PaintballShots.seg_capsule(Vector3(-1, 2.0, 0), Vector3(1, 2.0, 0), Vector3.ZERO, 1.3, 0.3)
	check(d.x > 0.9, "over the head")


func test_meshes_build() -> void:
	var g: Node3D = PaintballMeshes.marker(0)
	check(g.get_node_or_null("Muzzle") != null and g.get_node_or_null("ForeGrip") != null, "marker has its muzzle and fore grip")
	g.free()
	for k in ["thung", "lop", "tuong", "uhoi", "uhoi_to"]:
		var r: Array = PaintballMeshes.bunker(k)
		check(r[0] is Node3D and (r[1] as Vector2).x > 0.2 and float(r[2]) > 0.5, "bunker %s" % k)
		(r[0] as Node).free()
