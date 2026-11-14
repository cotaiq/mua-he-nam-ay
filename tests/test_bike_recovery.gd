extends "res://tests/TestCase.gd"
# Plan 3, Task Q7: the bicycle can never be lost. Bicycle.lost() (more than 400 m
# from home on the ground plane, or in water), bring_home(), the morning recovery
# (on_new_day), where_hint() for ông trưởng thôn, and the bike_recall action
# (10 xu). The Bicycle is used without its mesh: only its position, state and the
# few `game` members these functions read.

const Bicycle = preload("res://game/life/vehicles/Bicycle.gd")
const BikeRecall = preload("res://game/quest/BikeRecall.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")

const HOME := Vector3(-5.6, 0.0, 2.6)


class FakeHome:
	extends RefCounted

	func bike_point() -> Vector3:
		return Vector3(-5.6, 0.0, 2.6)

	func bike_yaw() -> float:
		return 0.0


class FakeWater:
	extends RefCounted
	var boxes: Array = [] # Rect2 in x, z
	var sea_level := 0.0

	func is_water(x: float, z: float) -> bool:
		for b: Rect2 in boxes:
			if b.has_point(Vector2(x, z)):
				return true
		return false

	func is_sea(x: float, z: float) -> bool:
		return is_water(x, z)


class FakeDressing:
	extends FakeWater
	var fall_base := Vector3.INF

	func water_near(x: float, z: float, r: float) -> bool:
		for b: Rect2 in boxes:
			if b.grow(r).has_point(Vector2(x, z)):
				return true
		return false


class FakePlan:
	extends RefCounted
	var rect := Rect2(-200.0, -1300.0, 400.0, 400.0)


class FakeTown:
	extends RefCounted
	var plan_ready := true
	var plan = FakePlan.new()


class FakeGame:
	extends Node
	var home = FakeHome.new()
	var valley_dressing = FakeDressing.new()
	var world_ocean = FakeWater.new()
	var world_town = FakeTown.new()
	var player: Node3D = null
	var bike = null
	var toasts: Array = []

	func _ground_height(_x: float, _z: float, _ref := 0.0) -> float:
		return 0.0

	func _terrain_height(_x: float, _z: float) -> float:
		return 0.0

	func _toast(msg: String, _priority := false) -> void:
		toasts.append(msg)


func _make() -> Array:
	var g := FakeGame.new()
	var b = Bicycle.new()
	b.game = g
	g.bike = b
	g.add_child(b)
	return [b, g]


func _free(g) -> void:
	g.free()


func _at(b, x: float, z: float) -> void:
	b.position = Vector3(x, 0.0, z)


# ------------------------------------------------------------ lost()

func test_lost_by_distance_on_the_ground_plane() -> void:
	var m := _make()
	var b = m[0]
	_at(b, HOME.x, HOME.z)
	check(not b.lost(), "at home: not lost")
	_at(b, HOME.x + 399.0, HOME.z)
	check(not b.lost(), "399 m away: not lost")
	_at(b, HOME.x + 401.0, HOME.z)
	check(b.lost(), "401 m away: lost")
	_at(b, HOME.x + 300.0, HOME.z + 300.0) # 424 m diagonal
	check(b.lost(), "424 m on the diagonal: lost")
	b.position = Vector3(HOME.x + 10.0, 900.0, HOME.z)
	check(not b.lost(), "height does not count: 10 m away on a summit is not lost")
	_free(m[1])


func test_lost_in_water() -> void:
	var m := _make()
	var b = m[0]
	var g = m[1]
	g.valley_dressing.boxes = [Rect2(20.0, 20.0, 5.0, 5.0)]
	g.world_ocean.boxes = [Rect2(100.0, -50.0, 30.0, 30.0)]
	_at(b, 22.0, 22.0)
	check(b.lost(), "in the valley water (20 m from home): lost")
	_at(b, 30.0, 22.0)
	check(not b.lost(), "on the bank: not lost")
	_at(b, 110.0, -40.0)
	check(b.lost(), "in the sea (100 m from home): lost")
	g.valley_dressing = null
	g.world_ocean = null
	_at(b, 22.0, 22.0)
	check(not b.lost(), "no water maps: only the distance counts")
	_free(g)


# M3: a footbridge or plank over a canal, or dry sand at the beach edge, is not "in water".
func test_a_bike_on_a_deck_or_dry_sand_is_not_in_water() -> void:
	var m := _make()
	var b = m[0]
	var g = m[1]
	g.valley_dressing.boxes = [Rect2(20.0, 20.0, 5.0, 5.0)]
	g.world_ocean.boxes = [Rect2(100.0, -50.0, 30.0, 30.0)]
	b.position = Vector3(22.0, 0.1, 22.0)
	check(b.lost(), "on the canal bed: lost")
	b.position = Vector3(22.0, 0.9, 22.0)
	check(not b.lost(), "on the footbridge deck above the water: not lost")
	b.position = Vector3(110.0, 0.05, -40.0)
	check(b.lost(), "at the sea level: lost")
	b.position = Vector3(110.0, 1.2, -40.0)
	check(not b.lost(), "on the sand above the sea level: not lost")
	_free(g)


func test_lost_without_home_is_false() -> void:
	var m := _make()
	var b = m[0]
	m[1].home = null
	_at(b, 900.0, 900.0)
	check(not b.lost(), "no home to measure from: never lost")
	_free(m[1])


# ------------------------------------------------------------ bring_home / morning

func test_bring_home_parks_it_at_the_yard() -> void:
	var m := _make()
	var b = m[0]
	_at(b, 500.0, 0.0)
	b.state = Bicycle.State.FALLEN
	b.bring_home()
	check(Vector2(b.position.x - HOME.x, b.position.z - HOME.z).length() < 0.01, "at the home spot: %s" % b.position)
	check(b.state == Bicycle.State.PARKED, "parked again (a fallen bike is stood up)")
	check(not b.lost(), "no longer lost")
	_free(m[1])


func test_bring_home_leaves_a_ridden_bike_alone() -> void:
	var m := _make()
	var b = m[0]
	_at(b, 500.0, 0.0)
	b.state = Bicycle.State.RIDING
	b.bring_home()
	check(b.position.x > 400.0, "the rider keeps the bike")
	_free(m[1])


func test_morning_recovery() -> void:
	var m := _make()
	var b = m[0]
	var g = m[1]
	_at(b, 500.0, 0.0)
	check(b.on_new_day(), "lost and left alone: brought home")
	check(not b.lost(), "it is at the yard")
	check(g.toasts.size() == 1 and "công an" in str(g.toasts[0]) and "xe đạp" in str(g.toasts[0]), "Mẹ's toast: %s" % str(g.toasts))
	check(not b.on_new_day(), "at home: nothing happens")
	check(g.toasts.size() == 1, "and no second toast")
	_at(b, 500.0, 0.0)
	b.state = Bicycle.State.RIDING
	check(not b.on_new_day(), "the player is riding it: nothing happens")
	check(b.position.x > 400.0 and g.toasts.size() == 1, "still there, no toast")
	b.state = Bicycle.State.PARKED
	_at(b, 100.0, 0.0)
	check(not b.on_new_day(), "parked 100 m away is not lost")
	_free(g)


# I1: the recovery never takes the bike from a player who is standing near it.
func test_morning_recovery_leaves_a_bike_beside_the_player() -> void:
	var m := _make()
	var b = m[0]
	var g = m[1]
	g.player = Node3D.new()
	_at(b, 500.0, 0.0)
	g.player.position = Vector3(505.0, 0.0, 0.0)
	check(not b.on_new_day(), "the player is beside it: not moved")
	check(b.position.x > 400.0 and g.toasts.is_empty(), "still there, no toast")
	g.player.position = Vector3(500.0 + 149.0, 0.0, 0.0)
	check(not b.on_new_day(), "149 m away is still near")
	g.player.position = Vector3(500.0 + 151.0, 0.0, 0.0)
	check(b.on_new_day(), "151 m away: brought home")
	_at(b, 500.0, 0.0)
	g.player.position = HOME
	check(b.on_new_day(), "the player at home: brought home")
	g.player.free()
	_free(g)


# ------------------------------------------------------------ where_hint()

func test_where_hint_names_the_nearest_place() -> void:
	var m := _make()
	var b = m[0]
	var g = m[1]
	_at(b, HOME.x + 1.0, HOME.z)
	check(b.where_hint() == "ngay trong sân nhà", "in the yard: %s" % b.where_hint())
	_at(b, 3.5, 40.0) # 21 m beyond the notice board at (3.5, 19)
	check(b.where_hint() == "gần bảng tin", "near the board: %s" % b.where_hint())
	_at(b, -56.0, 50.0) # past the post office (-56.4, 19.4)... nearest named place wins
	var far: String = b.where_hint()
	check(far.begins_with("gần ") and far.length() > 5, "always a named place: %s" % far)
	var digit := RegEx.create_from_string("[0-9]")
	_at(b, 900.0, 900.0)
	check(b.where_hint() == "xa làng lắm", "far from every named place: %s" % b.where_hint())
	for spot in [Vector2(3.5, 40.0), Vector2(-56.0, 50.0), Vector2(300.0, 300.0), Vector2(900.0, 900.0)]:
		_at(b, spot.x, spot.y)
		check(digit.search(b.where_hint()) == null, "never a coordinate: %s" % b.where_hint())
	_free(g)


func test_where_hint_water_and_city() -> void:
	var m := _make()
	var b = m[0]
	var g = m[1]
	g.valley_dressing.boxes = [Rect2(150.0, 150.0, 6.0, 6.0)]
	_at(b, 158.0, 152.0)
	check(b.where_hint() == "gần chỗ nước chảy mạnh", "beside a stream: %s" % b.where_hint())
	g.valley_dressing.fall_base = Vector3(-100.0, 0.0, -100.0)
	_at(b, -95.0, -102.0)
	check(b.where_hint() == "gần chỗ nước chảy mạnh", "by the waterfall: %s" % b.where_hint())
	_at(b, 0.0, -1000.0)
	check(b.where_hint() == "ngoài phố", "in the city: %s" % b.where_hint())
	g.world_town.plan_ready = false
	check(b.where_hint() != "ngoài phố", "no city plan yet: not the city")
	_free(g)


# ------------------------------------------------------------ bike_recall

func _service(xu: int) -> Array:
	var core := CoreState.new()
	var inv := Inventory.new()
	inv.coins = xu
	var svc = LocalService.new().setup(core, inv)
	svc.today = func() -> int: return 10
	QuestActions.register(svc)
	return [svc, inv]


func test_recall_costs_ten_xu() -> void:
	var s := _service(20)
	var r: Dictionary = await s[0].request("bike_recall")
	check(bool(r.ok), "with 20 xu: ok (%s)" % str(r))
	check(s[1].coins == 10, "and it cost 10 (left %d)" % s[1].coins)
	var r2: Dictionary = await s[0].request("bike_recall")
	check(bool(r2.ok) and s[1].coins == 0, "with exactly 10 it works: %d left" % s[1].coins)


func test_recall_without_the_money_is_refused() -> void:
	var s := _service(5)
	var r: Dictionary = await s[0].request("bike_recall")
	check(not bool(r.ok) and str(r.error) == "cannot_afford", "5 xu: cannot_afford (%s)" % str(r))
	check(s[1].coins == 5, "nothing taken")


# ------------------------------------------------------------ the bus stop spot

class FakeTransit:
	extends RefCounted
	var stops := [{"name": "Bến xe Làng", "pos": Vector3(-46.0, 0.0, 12.0), "side": Vector2(1.0, 0.0)}]


func _recall_setup(xu: int) -> Array:
	var m := _make()
	var g = m[1]
	g.player = Node3D.new()
	g.add_child(g.player)
	g.set_meta("t", 1)
	var s := _service(xu)
	g.set_meta("svc", s[0])
	var r = BikeRecall.new()
	g.add_child(r)
	# a bare setup: the fakes stand in for transit / service / inventory
	r.game = g
	r.transit_override = FakeTransit.new()
	r.service_override = s[0]
	return [r, m[0], g, s[1]]


func test_stop_prompt_only_when_the_bike_is_far() -> void:
	var t := _recall_setup(20)
	var r = t[0]
	var b = t[1]
	var g = t[2]
	var spot: Vector3 = r.spot()
	check(spot != Vector3.INF, "the spot resolves from the stop")
	check(Vector2(spot.x + 46.0, spot.z - 12.0).length() > 2.0, "it is a few metres from the shelter's sign, so tickets still work")
	g.player.position = spot
	_at(b, HOME.x, HOME.z) # the bike is at home, 40+ m away from the stop
	check(r.prompt() == "E · Gọi xe đạp về (10 xu)", "bike far from the stop: %s" % r.prompt())
	_at(b, spot.x + 5.0, spot.z) # 5 m from the stop
	check(r.prompt() == "", "bike within 30 m: no prompt")
	_at(b, HOME.x, HOME.z)
	b.state = Bicycle.State.RIDING
	check(r.prompt() == "", "being ridden: no prompt")
	b.state = Bicycle.State.PARKED
	g.player.position = spot + Vector3(20.0, 0.0, 0.0)
	check(r.prompt() == "", "away from the spot: no prompt")
	_free(g)


func test_stop_interact_pays_and_brings_the_bike() -> void:
	var t := _recall_setup(20)
	var r = t[0]
	var b = t[1]
	var g = t[2]
	g.player.position = r.spot()
	_at(b, 300.0, -300.0)
	check(r.interact(), "E is taken")
	await r.wait_idle()
	check(t[3].coins == 10, "10 xu paid (left %d)" % t[3].coins)
	check(Vector2(b.position.x - HOME.x, b.position.z - HOME.z).length() < 0.01, "the bike is home")
	_free(g)


func test_stop_interact_without_xu_leaves_the_bike() -> void:
	var t := _recall_setup(4)
	var r = t[0]
	var b = t[1]
	var g = t[2]
	g.player.position = r.spot()
	_at(b, 300.0, -300.0)
	check(r.interact(), "E is taken (a toast says why not)")
	await r.wait_idle()
	check(t[3].coins == 4, "nothing paid")
	check(b.position.x > 200.0, "the bike stays where it is")
	check(g.toasts.size() == 1 and "xu" in str(g.toasts[0]), "a toast: %s" % str(g.toasts))
	_free(g)
