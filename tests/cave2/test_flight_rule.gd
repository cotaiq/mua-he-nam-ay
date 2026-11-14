extends "res://tests/TestCase.gd"
# Wings are refused inside a cave (FlightRule), so take-off cannot snap the
# child through the rock to the mountain's surface.

const FlightRule = preload("res://game/cave2/FlightRule.gd")


class FakeCave:
	var here := false
	func inside(_p: Vector3, _margin := 0.0) -> bool:
		return here


class FakePlayer:
	var global_position := Vector3(43.0, 1.0, -230.0)


class FakeGame:
	var player := FakePlayer.new()
	var cave = null
	var secret_cave = null


func test_open_air_allows_flight() -> void:
	var g := FakeGame.new()
	check(not FlightRule.blocked(g), "no caves at all")
	g.cave = FakeCave.new()
	g.secret_cave = FakeCave.new()
	check(not FlightRule.blocked(g), "outside both caves")


func test_secret_cave_refuses_flight() -> void:
	var g := FakeGame.new()
	g.secret_cave = FakeCave.new()
	g.secret_cave.here = true
	check(FlightRule.blocked(g), "inside Hang Bí Mật")


func test_hang_doi_refuses_flight() -> void:
	var g := FakeGame.new()
	g.cave = FakeCave.new()
	g.cave.here = true
	check(FlightRule.blocked(g), "inside Hang Dơi")


func test_text() -> void:
	check(FlightRule.TEXT == "Trong hang chật quá, không bay được!", "toast text")
