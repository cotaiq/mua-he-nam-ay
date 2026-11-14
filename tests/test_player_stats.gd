extends "res://tests/TestCase.gd"

const Stats = preload("res://game/PlayerStats.gd")

func test_base_values() -> void:
	var s = Stats.new()
	near(s.max_hp(), 100.0, "hp")
	near(s.max_stamina(), 100.0, "stamina")
	near(s.max_chi(), 60.0, "chi")
	check(Stats.xp_to_next(1) == 60, "xp to level 2 is 60")
	check(Stats.xp_to_next(2) == round(60.0 * pow(2.0, 1.6)), "xp curve")

func test_level_up_grants_points_and_refills() -> void:
	var s = Stats.new()
	s.hp = 10.0
	var gained: int = s.add_xp(60)
	check(gained == 1 and s.level == 2, "one level")
	check(s.points == 1, "one point")
	near(s.hp, 112.0, "refilled to new max hp")

func test_milestone_levels_give_two_points() -> void:
	var s = Stats.new()
	var total := 0
	for l in range(1, 5):
		total += Stats.xp_to_next(l)
	s.add_xp(total)
	check(s.level == 5, "reached level 5")
	check(s.points == 5, "levels 2-4 give 1 each, level 5 gives 2")

func test_max_level_caps() -> void:
	var s = Stats.new()
	s.add_xp(10000000)
	check(s.level == 20 and s.xp == 0, "capped at 20")

func test_stamina_spend_and_regen() -> void:
	var s = Stats.new()
	check(s.spend_stamina(30.0), "spend ok")
	near(s.stamina, 70.0, "spent")
	check(not s.spend_stamina(80.0), "cannot overspend")
	s.tick(0.5, false, false)
	near(s.stamina, 70.0, "no regen before 0.6 s")
	s.tick(0.6, false, false)
	near(s.stamina, 88.0, "30/s once the 0.5 s ease-in is done (one 0.6 s tick at since = 1.1)")
	s.stamina = 50.0
	s.tick(1.0, false, false)
	near(s.stamina, 80.0, "30/s standing")
	s.tick(1.0, true, false)
	near(s.stamina, 98.0, "18/s while walking")

func test_drain_stops_at_zero() -> void:
	var s = Stats.new()
	check(s.drain_stamina(12.0, 5.0), "still positive")
	check(not s.drain_stamina(12.0, 10.0), "hits zero")
	near(s.stamina, 0.0, "clamped")

func test_damage_death_and_revive() -> void:
	var s = Stats.new()
	var died := [false]
	s.died.connect(func(): died[0] = true)
	s.difficulty = 2
	s.xp = 50
	near(s.take_damage(30.0), 30.0, "dealt")
	near(s.take_damage(500.0), 70.0, "dealt only remaining hp")
	check(s.dead and died[0], "died signal")
	near(s.take_damage(5.0), 0.0, "no damage when dead")
	s.revive()
	check(not s.dead, "revived")
	near(s.hp, 100.0, "full hp")
	check(s.xp == 50, "fainting no longer costs any KN")

func test_hp_regen_after_four_seconds() -> void:
	var s = Stats.new()
	s.take_damage(20.0)
	s.tick(3.5, false, false)
	near(s.hp, 80.0, "no regen yet")
	s.tick(1.0, false, false)
	near(s.hp, 83.3, "3 + 0.3 x level 1 = 3.3/s once more than 4 s have passed")

func test_meditation_regen() -> void:
	var s = Stats.new()
	s.chi = 0.0
	s.meditate_chi = 12.0
	s.tick(1.0, false, true)
	near(s.chi, 13.5, "1.5 base + 12 meditation")

func test_difficulty_multipliers() -> void:
	var s = Stats.new()
	s.difficulty = 0
	near(s.enemy_damage(10.0), 6.0, "easy dmg")
	near(s.enemy_hp(100.0), 70.0, "easy hp")
	s.difficulty = 2
	near(s.enemy_damage(10.0), 15.0, "hard dmg")

func test_serialisation_round_trip() -> void:
	var s = Stats.new()
	s.add_xp(500)
	s.difficulty = 1
	var t = Stats.new()
	t.from_dict(s.to_dict())
	check(t.level == s.level and t.xp == s.xp and t.points == s.points and t.difficulty == 1, "round trip")
