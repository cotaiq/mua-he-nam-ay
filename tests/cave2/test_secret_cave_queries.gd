extends "res://tests/TestCase.gd"

const SecretCave = preload("res://game/cave2/SecretCave.gd")


func _cave():
	var c = SecretCave.new()
	check(c.load_data(), "loads the bake")
	return c


func test_floor_and_inside() -> void:
	var c = _cave()
	var f: float = c.floor_at(43.0, -232.0)
	check(absf(f - 1.0) < 0.3, "camp floor ~1.0 (%s)" % f)
	check(c.inside(Vector3(43.0, f + 1.0, -232.0)), "standing in the camp is inside")
	check(not c.inside(Vector3(43.0, 30.0, -232.0)), "the hillside above is not")
	check(not c.inside(Vector3(0.0, 1.0, 0.0)), "the village is not")
	check(is_nan(c.floor_at(10.0, -230.0)), "outside the map -> NaN")
	c.free()


func test_ground_at() -> void:
	var c = _cave()
	check(absf(c.ground_at(43.0, -232.0, 1.5) - c.floor_at(43.0, -232.0)) < 0.01, "floor under the player")
	check(c.ground_at(43.0, -232.0, 31.0) == -INF, "on the mountain above: not the cave")
	check(c.ground_at(43.0, -232.0, 0.0) == -INF, "no height given (ref_y 0: grass, props): the surface, not the cave")
	check(absf(c.ground_at(43.0, -213.4, 0.5) - 0.46) < 0.1, "the sleeve through the cliff: still the cave floor")
	c.free()


func test_darkness() -> void:
	var c = _cave()
	check(c.darkness_at(Vector3(43.0, 1.0, -215.0)) < 0.3, "light at the mouth")
	check(c.darkness_at(Vector3(44.5, 4.0, -261.0)) > 0.9, "dark in the big hall")
	check(c.darkness_at(Vector3(0.0, 1.0, 0.0)) == 0.0, "no darkness outside")
	c.free()


class FakeInventory:
	var torch := false
	func has(id: String) -> bool:
		return torch and id == "den_pin"


class FakeGame:
	var cave = null # no Hang Dơi at all
	var inventory := FakeInventory.new()


func test_flashlight_hint_at_the_mouth_without_hang_doi() -> void:
	var c = _cave()
	var g := FakeGame.new()
	c.game = g
	var far := Vector3(43.0, 0.6, -190.0)
	var mouth := Vector3(43.0, 0.6, -214.0)
	check(c.update_hint(far, 0.1) == "", "nothing far away")
	var msg: String = c.update_hint(mouth, 0.1)
	check("đèn pin" in msg and "Tạp hóa" in msg, "hint at the mouth for a child without a torch (%s)" % msg)
	check(c.update_hint(mouth, 0.1) == "", "not again while standing there")
	c.update_hint(far, 0.1)
	check(c.update_hint(mouth, 1.0) == "", "not again within 8 s")
	c.update_hint(far, 9.0)
	g.inventory.torch = true
	msg = c.update_hint(mouth, 0.1)
	check("phím 1 / 2" in msg, "torch owner is told how to switch it on (%s)" % msg)
	c.free()
