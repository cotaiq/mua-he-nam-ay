extends "res://tests/TestCase.gd"
# game/world/WaterFlow.gd on small made-up water maps.

const WaterFlow = preload("res://game/world/WaterFlow.gd")


# A straight channel along +x, 3 cells wide, falling `fall` m per cell.
func _channel(n: int, fall: float) -> Dictionary:
	var w := {}
	for i in n:
		for j in 3:
			w[Vector2i(i, j)] = 10.0 - i * fall
	return w


func test_a_sloped_channel_flows_downhill_and_fast() -> void:
	var f := WaterFlow.flow(_channel(20, 0.15), 1.0)
	var v: Vector2 = f[Vector2i(10, 1)]
	check(v.x > 0.0 and absf(v.y) < v.x * 0.3, "it runs down the channel (+x): %s" % v)
	check(v.length() > 1.0, "a 15 % fall runs fast (%.2f m/s)" % v.length())


func test_flat_water_creeps() -> void:
	var f := WaterFlow.flow(_channel(20, 0.0), 1.0)
	var v: Vector2 = f[Vector2i(10, 1)]
	check(v.length() <= WaterFlow.SPEED_MIN + 0.001, "a level pond barely moves (%.2f m/s)" % v.length())


func test_the_flow_turns_an_l_bend() -> void:
	# down +x for 10 cells, then down +z for 10 more
	var w := {}
	for i in 10:
		for j in 3:
			w[Vector2i(i, j)] = 10.0 - i * 0.1
	for j in range(3, 13):
		for i in range(7, 10):
			w[Vector2i(i, j)] = 9.0 - (j - 2) * 0.1
	var f := WaterFlow.flow(w, 1.0)
	var a: Vector2 = f[Vector2i(3, 1)]
	var b: Vector2 = f[Vector2i(8, 9)]
	check(a.x > absf(a.y), "the first leg runs along x: %s" % a)
	check(b.y > absf(b.x), "past the bend it runs along z: %s" % b)


func test_bank_distance() -> void:
	var w := {}
	for i in 11:
		for j in 11:
			w[Vector2i(i, j)] = 0.0
	var d := WaterFlow.bank_distance(w, 1.0)
	check(float(d[Vector2i(0, 5)]) <= 0.5, "0.5 m at the edge")
	check(float(d[Vector2i(5, 5)]) >= 4.5, "about 5 m in the middle (%.1f)" % float(d[Vector2i(5, 5)]))


func test_bake_image_and_foam() -> void:
	var w := _channel(6, 0.1)
	var floor := {Vector2i(2, 1): 9.75} # a rock just under the surface (9.8)
	var b := WaterFlow.bake(w, 1.0, floor)
	var img: Image = b.image
	check(img.get_width() == 8 and img.get_height() == 5, "the bounds plus one dry border (%dx%d)" % [img.get_width(), img.get_height()])
	var o: Vector2 = b.origin
	check(o == Vector2(-1, -1), "origin one cell outside the water")
	var px := img.get_pixel(2 + 1, 1 + 1)
	check(px.a > 0.8, "the rock under the surface foams (%.2f)" % px.a)
	check(img.get_pixel(0, 0).a == 0.0 and img.get_pixel(0, 0).r == 0.0, "the dry border is still")
