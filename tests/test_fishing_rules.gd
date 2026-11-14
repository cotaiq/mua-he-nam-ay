extends "res://tests/TestCase.gd"

const FishingRules = preload("res://game/life/activities/FishingRules.gd")

class StubGame extends RefCounted:
	var scene_data: Dictionary


func _make_game() -> StubGame:
	var g := StubGame.new()
	g.scene_data = {
		"collision": [
			{"kind": "water", "x": 0.0, "z": 0.0, "r": 3.0},
			{"kind": "canal", "x": 100.0, "z": 100.0, "rx": 2.0, "rz": 8.0},
			{"kind": "solid", "x": 5.0, "z": 5.0, "rx": 1.0, "rz": 1.0},
		],
	}
	return g


func test_spot_type() -> void:
	var g := _make_game()
	check(FishingRules.spot_type(Vector2(0.5, -0.5), g) == "pond", "inside water circle is pond")
	check(FishingRules.spot_type(Vector2(101.0, 105.0), g) == "canal", "inside canal box is canal")
	check(FishingRules.spot_type(Vector2(43.0, -212.0), g) == "falls", "at waterfall base is falls")
	check(FishingRules.spot_type(Vector2(43.0, -220.0), g) == "falls", "within 12m of waterfall base is falls")
	check(FishingRules.spot_type(Vector2(500.0, 500.0), g) == "", "far from any spot is empty")
	check(FishingRules.spot_type(Vector2(5.0, 5.0), g) == "", "solid collision is not a fishing spot")


func test_species_spots_and_times() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	# ca_tre: night-only, pond-only.
	for i in 200:
		var id: String = FishingRules.pick_species("pond", 1200.0, rng) # night
		check(id == "ca_ro" or id == "ca_tre", "night pond only yields ca_ro/ca_tre (got %s)" % id)
	for i in 200:
		var id: String = FishingRules.pick_species("canal", 1200.0, rng) # night
		check(id != "ca_tre", "ca_tre never at canal (got %s)" % id)
	for i in 200:
		var id: String = FishingRules.pick_species("pond", 720.0, rng) # midday, not morning/evening
		check(id != "ca_tre" and id != "ca_chep", "midday pond excludes ca_tre/ca_chep (got %s)" % id)
	# ca_chep: morning/evening only, pond or falls.
	for i in 200:
		var id: String = FishingRules.pick_species("pond", 400.0, rng) # morning
		check(id == "ca_ro" or id == "ca_diec" or id == "ca_chep", "morning pond species valid (got %s)" % id)
	for i in 200:
		var id: String = FishingRules.pick_species("falls", 1000.0, rng) # evening
		check(id == "ca_chep" or id == "ca_loc", "evening falls species valid (got %s)" % id)
	for i in 200:
		var id: String = FishingRules.pick_species("falls", 1200.0, rng) # night
		check(id == "ca_loc", "night falls only ca_loc (got %s)" % id)
	# Saw both allowed species show up across trials (sanity, not a hard guarantee but seed-stable).
	var seen_night_pond: Dictionary = {}
	for i in 400:
		seen_night_pond[FishingRules.pick_species("pond", 1200.0, rng)] = true
	check(seen_night_pond.has("ca_tre"), "ca_tre does appear at night in the pond")


func test_weight_range() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for id in FishingRules.SPECIES:
		var def: Dictionary = FishingRules.SPECIES[id]
		for i in 100:
			var w: float = FishingRules.roll_weight(id, rng)
			check(w >= float(def.weight_min) and w <= float(def.weight_max), "%s weight in range (got %s)" % [id, w])


func test_bite_delay_range() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in 200:
		var d: float = FishingRules.bite_delay(rng)
		check(d >= 3.0 and d <= 12.0, "bite delay in [3,12] (got %s)" % d)


func test_xp_for_range() -> void:
	for id in FishingRules.SPECIES:
		var xp: int = FishingRules.xp_for(id)
		check(xp >= 12 and xp <= 40, "%s xp in [12,40] (got %d)" % [id, xp])


func test_fight_lands_with_keep_in_zone_policy() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var fight := FishingRules.FightSim.new(2.0, rng)
	var steps := 0
	while not fight.snapped and not fight.landed and steps < 4000:
		var reeling: bool = fight.tension < 60.0
		fight.step(0.05, reeling)
		steps += 1
	check(fight.landed, "keep-in-zone policy lands the fish")
	check(not fight.snapped, "keep-in-zone policy does not snap the line")


func test_fight_snaps_with_always_reel_policy() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	var fight := FishingRules.FightSim.new(1.5, rng)
	var steps := 0
	while not fight.snapped and not fight.landed and steps < 4000:
		fight.step(0.05, true)
		steps += 1
	check(fight.snapped, "always-reel policy snaps the line")
	check(not fight.landed, "always-reel policy does not land before snapping")


func test_fight_never_reel_does_not_land() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var fight := FishingRules.FightSim.new(1.0, rng)
	var steps := 0
	while not fight.snapped and not fight.landed and steps < 4000:
		fight.step(0.05, false)
		steps += 1
	check(not fight.landed, "never-reel policy never lands the fish")
	# slack drains tension below the 15 floor, so the line goes loose and the fish escapes
	check(fight.snapped, "never-reel policy ends with the fish escaping (slack out of band)")
	check(steps < 4000, "never-reel fight ends on its own")
