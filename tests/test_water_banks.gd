extends "res://tests/TestCase.gd"
# game/world/WaterBanks.gd: rock boxes that reach out over the water are cut
# down to wading depth there, kept whole on the bank.

const WaterBanks = preload("res://game/world/WaterBanks.gd")


func _water(x0: int, x1: int, z0: int, z1: int, y: float) -> Dictionary:
	var w := {}
	for i in range(x0, x1):
		for j in range(z0, z1):
			w[Vector2i(i, j)] = y
	return w


func test_dry_box_untouched() -> void:
	check(WaterBanks.split(Vector3(0, 0, 0), Vector3(2, 1, 2), _water(10, 12, 10, 12, 0.4)).is_empty(), "no water under it: left as it is")


func test_box_half_over_water() -> void:
	# water in x 1..3 (cells 1, 2), the rock box spans x 0..2: the dry half keeps its top
	var w := _water(1, 3, 0, 2, 0.4)
	var p := WaterBanks.split(Vector3(0, 0, 0), Vector3(2, 1.2, 2), w)
	var dry_top := -1.0
	var wet_top := -1.0
	for b in p:
		var mid: float = ((b[0] as Vector3).x + (b[1] as Vector3).x) * 0.5
		if mid < 1.0:
			dry_top = (b[1] as Vector3).y
		else:
			wet_top = maxf(wet_top, (b[1] as Vector3).y)
	near(dry_top, 1.2, "the bank part keeps its full height")
	near(wet_top, 0.4 - WaterBanks.WADE, "over the water it ends wading-deep under the surface")


func test_box_low_under_water_dropped() -> void:
	var p := WaterBanks.split(Vector3(0, 0, 0), Vector3(1, 0.1, 1), _water(0, 1, 0, 1, 0.4))
	check(p.is_empty() or (p[0][1] as Vector3).y <= 0.4 - WaterBanks.WADE + 0.001, "a low box under the water never reaches the surface")
