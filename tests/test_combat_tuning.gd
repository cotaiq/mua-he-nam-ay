extends "res://tests/TestCase.gd"
# Stamina / flight / enemy-damage rules from the 2026-09-27 feedback round
# ("flying drains all stamina", "can't kill the ghosts").

const Stats = preload("res://game/PlayerStats.gd")
const SkillsScript = preload("res://game/Skills.gd")
const Types = preload("res://game/EnemyTypes.gd")


func test_max_stamina_grows_ten_per_level() -> void:
	var s = Stats.new()
	near(s.max_stamina(), 100.0, "level 1")
	s.level = 5
	near(s.max_stamina(), 140.0, "level 5")


func test_regen_delay_and_ease_in() -> void:
	near(Stats.stamina_regen_rate(0.5, false, false), 0.0, "nothing inside the 0.6 s delay")
	near(Stats.stamina_regen_rate(0.85, false, false), 15.0, "half-way through the ease-in")
	near(Stats.stamina_regen_rate(2.0, false, false), 30.0, "standing")
	near(Stats.stamina_regen_rate(2.0, true, false), 18.0, "walking")
	near(Stats.stamina_regen_rate(2.0, false, true), 6.0, "airborne, not flapping")


func test_hp_regen_scales_with_level() -> void:
	var s = Stats.new()
	near(s.hp_regen_rate(), 3.3, "level 1")
	s.level = 10
	near(s.hp_regen_rate(), 6.0, "level 10")


func test_flight_drain_rates() -> void:
	near(SkillsScript.flight_drain(1, false, false), 3.5, "rank 1 hover")
	near(SkillsScript.flight_drain(1, true, false), 6.0, "rank 1 ascending")
	near(SkillsScript.flight_drain(2, false, false), 2.8, "rank 2 hover x0.8")
	near(SkillsScript.flight_drain(3, true, false), 3.6, "rank 3 ascending x0.6")
	near(SkillsScript.flight_drain(1, false, true), 4.0, "Shift boost adds 0.5/s")
	check(SkillsScript.FLIGHT_BOOST_SPEED > 1.0, "Shift in flight is faster, not slower")


func test_level_one_hovers_long_enough() -> void:
	var s = Stats.new()
	var k = SkillsScript.new()
	check(s.spend_stamina(k.FLIGHT_TAKEOFF), "take-off paid")
	var t := 0.0
	while s.stamina > 0.0 and t < 120.0:
		s.drain_stamina(SkillsScript.flight_drain(k.rank("flight"), false, false), 0.05)
		s.tick(0.05, false, false, false)
		t += 0.05
	check(t >= 22.0, "level-1 hover lasts >= 22 s (got %.1f s)" % t)


func test_new_games_default_to_thuong() -> void:
	var s = Stats.new()
	check(s.difficulty == 1, "new stats start on Thường")
	var t = Stats.new()
	t.from_dict({"level": 3, "difficulty": 2})
	check(t.difficulty == 2, "an old save keeps its stored Khó")
	var u = Stats.new()
	u.from_dict({"level": 3})
	check(u.difficulty == 1, "a save without the key gets Thường")


func test_chi_ball_starts_unlocked() -> void:
	var k = SkillsScript.new()
	check(k.rank("chi_ball") == 1, "rank 1 from the start")
	k.from_dict({"ranks": {"chi_ball": 0}})
	check(k.rank("chi_ball") == 1, "old saves get it too")


func test_ghost_damage_rules() -> void:
	near(Types.hit_mult("ghost", {"stick": true}), 0.8, "stick vs Ma đêm")
	near(Types.hit_mult("ghost", {"energy": true}), 1.5, "chưởng vs Ma đêm")
	near(Types.hit_mult("dog", {"stick": true}), 1.0, "dogs take full stick damage")
	near(Types.hit_mult("swarm", {"stick": true}), 0.3, "bees still shrug off the stick")
	var s = Stats.new()
	var hp: float = s.enemy_hp(float(Types.DATA.ghost.hp))
	near(hp, 55.0, "Ma đêm has 55 HP on Thường")
	var swings: int = Types.hits_to_kill(hp, [10.0, 14.0, 20.0], Types.hit_mult("ghost", {"stick": true}))
	check(swings <= 6, "Ma đêm falls to <= 6 stick swings (got %d)" % swings)
	check(float(swings) * 6.0 <= s.max_stamina() * 0.5, "the swings cost at most half a level-1 stamina bar")
	var kame: float = SkillsScript.KAME_DMG[0] * Types.hit_mult("ghost", {"energy": true})
	check(kame >= hp, "a level-1 Kamehameha (40 x 1.5) kills a Ma đêm outright")


func test_manor_wisps_are_weak_and_drop_loot() -> void:
	var w: Dictionary = Types.DATA.wisp
	near(float(w.hp), 25.0, "25 HP")
	check(float(w.sight) <= 6.0, "only aggressive up close")
	check(Types.hits_to_kill(float(w.hp), [10.0, 14.0, 20.0], Types.hit_mult("wisp", {"stick": true})) <= 3, "three swings at most")
	check(w.loot.has("tinh_hon"), "drops Tinh hồn")
	var Items = preload("res://game/life/shops/Items.gd")
	check(Items.has("tinh_hon") and int(Items.DATA.tinh_hon.price) > 0, "Tinh hồn is an item with a price")
	var Shops = preload("res://game/life/shops/Shops.gd")
	check(Shops.buys_item(Shops.DEFS[2], "tinh_hon"), "Tạp hóa Cô Lan buys it")
	check(Types.is_ghostly("wisp") and Types.is_ghostly("ghost") and not Types.is_ghostly("dog"), "ghostly kinds")
