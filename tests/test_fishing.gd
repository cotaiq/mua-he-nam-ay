extends "res://tests/TestCase.gd"
# game/life/Fishing.gd pieces that don't need the 3D scene (3b Task 3):
# water reach, cast-target search, the water-surface triangle lookup and the
# FishingHUD tension bar.

const Fishing = preload("res://game/life/activities/Fishing.gd")
const FishingHUD = preload("res://game/life/activities/FishingHUD.gd")


class StubGame extends Node:
	var scene_data := {"collision": [
		{"kind": "water", "x": 0.0, "z": 10.0, "r": 3.0},
		{"kind": "canal", "x": 50.0, "z": 0.0, "rx": 2.0, "rz": 8.0},
	]}
	var combat = null
	var realism = null
	var scene_root = null
	var toasts: Array = []

	func _ground_height(_x: float, _z: float, _ref := 0.0) -> float:
		return 0.25

	func _toast(msg: String, _priority := false) -> void:
		toasts.append(msg)


func _make() -> Array:
	var g := StubGame.new()
	var f = Fishing.new()
	f.game = g
	for data in g.scene_data.collision:
		f._spots.append([data.kind, float(data.x), float(data.z), float(data.get("r", -1.0)), float(data.get("rx", 1.0)), float(data.get("rz", 1.0))])
	return [g, f]


func test_near_water() -> void:
	var m := _make()
	var f = m[1]
	check(f.near_water(Vector3(0.0, 0.0, 5.0)), "2 m from the pond edge is near water")
	check(not f.near_water(Vector3(0.0, 0.0, 4.0)), "3 m from the pond edge is not")
	check(f.near_water(Vector3(46.0, 0.0, 0.0)), "2 m from the canal box is near water")
	check(f.near_water(Vector3(43.0, 0.0, -200.0)), "the falls pool counts as water")
	check(not f.near_water(Vector3(100.0, 0.0, 100.0)), "open field is not near water")
	m[0].free()
	f.free()


func test_find_target() -> void:
	var m := _make()
	var f = m[1]
	# standing at z=5 facing +z (heading 0): the pond (centre z=10, r=3) is 4–7 m ahead
	var hit: Dictionary = f._find_target(Vector3(0.0, 0.0, 5.0), 0.0)
	check(not hit.is_empty(), "finds water ahead")
	if not hit.is_empty():
		var p: Vector3 = hit.point
		var d := Vector2(p.x, p.z).distance_to(Vector2(0.0, 5.0))
		check(d >= 3.99 and d <= 7.01, "cast lands 4-7 m out (got %.2f)" % d)
		check(Vector2(p.x, p.z).distance_to(Vector2(0.0, 10.0)) <= 3.0, "cast lands in the pond")
		near(p.y, 0.27, "no water mesh: surface is ground + 0.02")
		var b: Vector3 = hit.bank
		check(b.z > 5.0 and b.z < p.z, "bank lies between the player and the bobber")
	# facing away (heading PI) the fan still turns up to 80 degrees only
	check(f._find_target(Vector3(0.0, 0.0, 5.0), PI).is_empty(), "no water behind the player")
	m[0].free()
	f.free()


func test_tri_height() -> void:
	var f = Fishing.new()
	var tri := [Vector3(0, 1, 0), Vector3(2, 1, 0), Vector3(0, 3, 2)]
	near(f._tri_height(tri, 0.5, 0.5), 1.5, "interpolates height inside the triangle")
	check(is_nan(f._tri_height(tri, 3.0, 3.0)), "outside the triangle is NAN")
	f.free()


func test_hud_bar() -> void:
	var h = FishingHUD.new()
	h.setup(null)
	check(not h.visible, "hidden until a fight")
	h.show_fight(50.0, 12.34, true)
	check(h.visible, "shown during a fight")
	check(h.distance_label.text == "Còn 12.3 m", "distance readout")
	near(h.marker.position.x, FishingHUD.TRACK_W * 0.5 - 1.5, "marker at 50%")
	check(h.fill.color == FishingHUD.GREEN, "green inside the zone")
	h.show_fight(95.0, 3.0, true)
	check(h.fill.color == FishingHUD.DANGER and h.hint_label.text.find("thả F") != -1, "danger + release hint above the zone")
	h.show_fight(5.0, 3.0, false)
	check(h.hint_label.text.find("giữ F") != -1, "reel hint below the zone")
	h.hide_fight()
	check(not h.visible, "hidden after")
	h.free()
