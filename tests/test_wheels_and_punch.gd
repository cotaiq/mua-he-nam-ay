extends "res://tests/TestCase.gd"
# The wheels of the city's and Transit's route vehicles roll (a Meshy wheel,
# side 0, used to stay still on the buses and xe ôm: Transit multiplied its
# spin by the side), and the bare-handed punch's shock rings stand across the
# punch direction.

const CityLifeScript = preload("res://game/world/CityLife.gd")
const FxScript = preload("res://game/Fx.gd")


func test_meshy_and_built_wheels_both_roll() -> void:
	var life = CityLifeScript.new()
	var meshy := Node3D.new()
	var left := Node3D.new()
	var right := Node3D.new()
	var a := {"speed": 6.0, "wheel_r": 0.3, "spin": 0.0, "wheels": [[meshy, 0.0], [left, -1.0], [right, 1.0]]}
	life.spin_wheels(a, 0.05)
	check(absf(meshy.rotation.x) > 0.5, "a Meshy wheel (side 0) turns (%.2f rad)" % meshy.rotation.x)
	check(absf(left.rotation.x) > 0.5 and absf(right.rotation.x) > 0.5, "built wheels turn on both sides")
	check(is_equal_approx(left.rotation.y, PI) and is_equal_approx(right.rotation.y, 0.0), "built wheels still face out")
	var before := meshy.rotation.x
	a.speed = 0.0
	life.spin_wheels(a, 0.05)
	check(is_equal_approx(meshy.rotation.x, before), "a stopped vehicle's wheels stand still")
	for n in [meshy, left, right]:
		n.free()
	life.free()


func test_punch_rings_face_the_punch() -> void:
	var fx = FxScript.new()
	for fwd in [Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0.6, 0, -0.8)]:
		var b: Basis = fx._facing(fwd)
		check(b.y.normalized().distance_to(fwd.normalized()) < 0.001, "the ring's normal is the punch direction %s" % fwd)
		check(absf(b.determinant() - 1.0) < 0.001, "a proper rotation")
	check(fx._facing(Vector3.UP).is_equal_approx(Basis()), "an upward normal is the flat ground ring")
	fx.free()
