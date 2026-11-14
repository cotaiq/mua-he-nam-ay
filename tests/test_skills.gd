extends "res://tests/TestCase.gd"

const Stats = preload("res://game/PlayerStats.gd")
const SkillsScript = preload("res://game/Skills.gd")

func test_starting_ranks() -> void:
	var k = SkillsScript.new()
	for id in ["combo", "kame", "chi_ball", "dash", "flight", "climb"]:
		check(k.rank(id) == 1, id + " owned")
	for id in ["spin", "parry", "launch", "meditate", "shield", "double_jump", "dive"]:
		check(k.rank(id) == 0, id + " locked")

func test_upgrade_needs_points_and_level() -> void:
	var k = SkillsScript.new()
	var s = Stats.new()
	check(k.upgrade_block("parry", s) != "", "no points")
	s.points = 3
	check(k.upgrade_block("parry", s) != "", "level 1 < unlock 2")
	s.level = 2
	check(k.upgrade("parry", s), "upgrade ok")
	check(k.rank("parry") == 1 and s.points == 2, "rank 1, point spent")
	check(not k.upgrade("parry", s), "rank 2 needs level 6")

func test_shield_needs_scroll() -> void:
	var k = SkillsScript.new()
	var s = Stats.new()
	s.points = 5
	s.level = 10
	check(k.upgrade_block("shield", s) != "", "scroll required")
	k.grant_scroll("shield")
	check(k.upgrade("shield", s), "unlocked after scroll")

func test_max_rank_three() -> void:
	var k = SkillsScript.new()
	var s = Stats.new()
	s.points = 10
	s.level = 20
	check(k.upgrade("combo", s) and k.upgrade("combo", s), "rank 3")
	check(not k.upgrade("combo", s), "cannot exceed 3")

func test_cooldowns() -> void:
	var k = SkillsScript.new()
	check(k.is_ready("kame"), "ready")
	k.trigger("kame")
	check(not k.is_ready("kame"), "cooling")
	near(k.cooldown_left("kame"), 6.0, "6 s")
	k.tick(6.1)
	check(k.is_ready("kame"), "ready again")
	check(not k.is_ready("spin"), "locked skill is never ready")

func test_values_follow_rank() -> void:
	var k = SkillsScript.new()
	near(k.v("dash", "dist"), 4.0, "rank 1 dash")
	k.ranks["dash"] = 3
	near(k.v("dash", "dist"), 7.0, "rank 3 dash")
	near(k.v("spin", "dmg"), 0.0, "locked skill value is 0")

func test_kame_levels() -> void:
	var k = SkillsScript.new()
	check(k.kame_level(0.2) == 0, "too short")
	check(k.kame_level(0.5) == 1 and k.kame_level(1.2) == 2 and k.kame_level(2.0) == 3, "charge levels")

func test_round_trip() -> void:
	var k = SkillsScript.new()
	k.ranks["spin"] = 2
	k.grant_scroll("shield")
	var j = SkillsScript.new()
	j.from_dict(k.to_dict())
	check(j.rank("spin") == 2 and j.scrolls.has("shield"), "round trip")
