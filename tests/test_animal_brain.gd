extends "res://tests/TestCase.gd"
# AnimalBrain (village life R4): the animals' seeded state machines — the dog
# that used to ride a sine curve now wanders Poisson-disk points round its
# home, greets the player, sleeps at night, bolts from a blast, and never
# walks through a wall. Pure brains: the world is two callables and a
# dictionary, so a whole minute of dog runs in a blink.

const Brain = preload("res://game/life/animals/AnimalBrain.gd")

const DT := 0.25 # the driver's worst-case tick (SceneRebuilder caps it there)


# A world with no walls, nobody about, home at `home`.
func _world(player := Vector2.INF, night := false, home := Vector2.ZERO, wall_x := INF) -> Dictionary:
	var roads: Array = []
	return {"player": player, "night": night, "home": home, "roads": roads,
		"clear": func(from: Vector2, to: Vector2) -> bool:
			if wall_x == INF:
				return true
			return not ((from.x - wall_x) * (to.x - wall_x) < 0.0) }


func _sim(brain, seconds: float, world: Dictionary) -> Dictionary:
	var out := {"cells": {}, "barks": 0, "saw_greet": false, "saw_flee": false,
		"max_home": 0.0, "min_player": INF, "wall_crossed": false}
	var wall_x: float = world.get("_wall", INF)
	for i in range(int(seconds / DT)):
		brain.advance(DT, world)
		var cell := Vector2i(floori(brain.pos.x / 5.0), floori(brain.pos.y / 5.0))
		out.cells[cell] = true
		out.max_home = maxf(out.max_home, brain.pos.distance_to(brain.home))
		if world.player != Vector2.INF:
			out.min_player = minf(out.min_player, brain.pos.distance_to(world.player))
		if brain.state == "greet":
			out.saw_greet = true
		if brain.state == "flee":
			out.saw_flee = true
		if "bark" in brain.events:
			out.barks += 1
		if wall_x != INF and brain.pos.x > wall_x + 0.01:
			out.wall_crossed = true
	return out


func test_unknown_kind_is_tame_but_alive() -> void:
	var b = Brain.new("X", "duck", {"walk": 0.5, "home_r": 2.0, "min_step": 0.5})
	var r := _sim(b, 10.0, _world())
	check(r.max_home <= 2.1, "an animal with an override cfg still honours its leash (%.1f m)" % r.max_home)


func test_same_seed_replays_the_same_walk() -> void:
	var a = Brain.new("Dog", "dog")
	var b = Brain.new("Dog", "dog")
	var wa := _world()
	var wb := _world()
	for i in range(int(60.0 / DT)):
		a.advance(DT, wa)
		b.advance(DT, wb)
		if i % 20 == 0:
			check(a.pos == b.pos and a.state == b.state, "tick %d: the same seed walks the same walk" % i)


func test_dog_tours_three_areas_and_leaves_home() -> void:
	var b = Brain.new("Dog", "dog")
	var r := _sim(b, 60.0, _world())
	check(r.cells.size() >= 3, "60 s: the dog visits %d areas of the village (needs >= 3)" % r.cells.size())
	check(r.max_home >= 10.0, "60 s: the dog gets at least 10 m from where it started (%.1f m)" % r.max_home)


func test_dog_never_crosses_a_wall() -> void:
	var world := _world(Vector2.INF, false, Vector2.ZERO, 5.0)
	world["_wall"] = 5.0
	var b = Brain.new("Dog", "dog")
	b.pos = Vector2(0.0, 0.0)
	var r := _sim(b, 60.0, world)
	check(not r.wall_crossed, "60 s against a wall at x=5: the dog never crosses (max x %.2f)" % b.pos.x)


func test_dog_greets_the_player() -> void:
	var b = Brain.new("Dog", "dog")
	b.pos = Vector2(0.0, 0.0)
	var r := _sim(b, 60.0, _world(Vector2(3.0, 0.0)))
	check(r.saw_greet, "the player 3 m off: the dog comes over")
	check(r.min_player <= 1.6, "it comes right up (%.2f m at the closest)" % r.min_player)
	check(r.barks >= 1, "it says hello out loud (%d barks)" % r.barks)


func test_dog_sleeps_at_night() -> void:
	var b = Brain.new("Dog", "dog")
	b.pos = Vector2(9.0, 0.0) # out and about when night falls
	_sim(b, 40.0, _world(Vector2.INF, true))
	check(b.state == "sleep", "at night the dog is asleep, not wandering (%s)" % b.state)
	check(b.pos.distance_to(b.home) < 0.5, "asleep at home, not in the road (%.2f m off)" % b.pos.distance_to(b.home))


func test_scare_runs_then_returns() -> void:
	var b = Brain.new("Dog", "dog")
	b.scare(Vector2(2.0, 0.0), 3.0)
	_sim(b, 2.0, _world())
	check(b.state == "flee" and b.pos.distance_to(Vector2(2.0, 0.0)) > 3.0,
		"a scare sends it running from the spot (%.1f m away)" % b.pos.distance_to(Vector2(2.0, 0.0)))
	var r2 := _sim(b, 30.0, _world())
	check(b.state != "flee", "the fright passes")
	check(b.pos.distance_to(b.home) <= 13.0 * 1.05, "and it is back inside its leash (%.1f m)" % b.pos.distance_to(b.home))


func test_shy_wildlife_bolts_from_the_player() -> void:
	var b = Brain.new("Wild_3", "deer")
	b.pos = Vector2(0.0, 0.0)
	var r := _sim(b, 60.0, _world(Vector2(4.0, 0.0)))
	check(r.saw_flee, "the player crowds a deer: it bolts")
	check(r.max_home > 2.0, "and it puts real ground between them (%.1f m out)" % r.max_home)


func test_fish_stays_in_its_pond() -> void:
	var b = Brain.new("Fish_7", "fish")
	b.pos = Vector2(30.0, 12.0) # dropped in its pond, home at its centre
	var r := _sim(b, 60.0, _world(Vector2.INF, false, Vector2(30.0, 12.0)))
	check(r.max_home <= 1.5, "a fish never swims out of its pond (%.2f m out)" % r.max_home)


func test_buffalo_grazes_more_than_it_walks() -> void:
	var b = Brain.new("Buffalo", "buffalo")
	var still := 0
	var world := _world()
	for i in range(int(120.0 / DT)):
		b.advance(DT, world)
		if b.state == "graze" or b.state == "rest":
			still += 1
	check(float(still) / (120.0 / DT) > 0.5, "a buffalo spends most of two minutes grazing (%d%%)" % (100 * still / int(120.0 / DT)))


func test_buffalo_moves_off_when_crowded() -> void:
	var b = Brain.new("Buffalo", "buffalo")
	var r := _sim(b, 20.0, _world(Vector2(1.5, 0.0)))
	check(r.saw_flee, "the player steps right up to a grazing buffalo: it moves off")
