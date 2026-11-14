extends "res://tests/TestCase.gd"
# NpcLife checks its road edges against the walls only once the ground cover
# (the drawn roads' and yards' collision) is baked: before it, the knee-high
# rays start from the flat terrain, 0.2 m under the school yard, and clip the
# props beside the way (VerifyGame "clear of walls (1 blocked)").

const NpcLife = preload("res://game/life/npc/NpcLife.gd")


class FakeCover:
	var done := false


class FakeGame:
	var ground_cover = null


func test_the_edge_check_waits_for_the_ground_cover_bake() -> void:
	var life = NpcLife.new()
	var g := FakeGame.new()
	g.ground_cover = FakeCover.new()
	life.game = g
	check(not life._nav_ground_ready(), "while the ground cover bakes, the edges are not checked yet")
	g.ground_cover.done = true
	check(life._nav_ground_ready(), "once it is baked, they are")
	g.ground_cover = null
	check(life._nav_ground_ready(), "no ground cover at all: checked at once")
	check(not life.nav_validated, "nothing checked before _validate_nav()")
	life._validate_nav() # no physics space (a unit test): marks it done, no rays
	check(life.nav_validated and life.nav_blocked == 0, "_validate_nav() marks the check as done")
	life.free()
