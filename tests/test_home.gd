extends "res://tests/TestCase.gd"
# Home's game-state API (spec A4): move_to_chest()/move_to_bag(),
# talk_mother() (once per 6:00 day), to_dict()/from_dict() and sleep().
# Home.setup() builds the house (HouseBuilder, covered by test_house.gd), the
# mother NPC and the world label from a real scene_root/realism, so it isn't
# run here; these methods only touch game.inventory/chest/clock/stats/
# player_skills and save_now()/_toast(), so `game` is a FakeGame set directly
# on a fresh Home — the same shortcut test_shop_panel.gd takes for
# ShopPanel's buy()/sell().

const HomeScript = preload("res://game/life/village/Home.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const Clock = preload("res://game/life/GameClock.gd")
const PlayerStats = preload("res://game/PlayerStats.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const HomeActions = preload("res://game/core/actions/HomeActions.gd")

class FakePlayerSkills:
	extends RefCounted
	var last_anim := ""
	func play_clip(anim: String, seconds: float) -> void:
		last_anim = anim


class FakeGame:
	extends Node
	var audio = null # AudioManager stub: absent by default, like a real Node before AudioManager.setup()
	var inventory
	var chest
	var clock
	var stats
	var player_skills
	var core = CoreState.new()
	var service
	var movement_locked := false
	var toasts: Array = []
	var saved := false
	func _toast(msg: String, priority: bool = false) -> void:
		toasts.append(msg)
	func save_now() -> void:
		saved = true


# 2026-09-25 local h:m:00 -> unix for that local time (same formula as
# test_clock.gd's _at()), so real_day_index() is deterministic in tests.
func _at(h: int, m: int) -> float:
	return Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 9, "day": 25, "hour": h, "minute": m, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0


func _make_game() -> FakeGame:
	var g := FakeGame.new()
	g.inventory = Inventory.new()
	g.chest = Inventory.new()
	g.chest.max_slots = 40
	g.chest.coins = 0
	g.clock = Clock.new()
	g.clock.set_mode("free")
	g.clock.free_day = 3
	g.clock.override_unix = _at(9, 0)
	g.stats = PlayerStats.new()
	g.player_skills = FakePlayerSkills.new()
	g.service = LocalService.new().setup(g.core, g.inventory)
	# Mẹ's pocket money is once per 6:00 day (the clock's core day)
	g.service.today = func() -> int: return g.clock.core_day_index()
	HomeActions.register(g.service)
	return g


func _make_home(g: FakeGame) -> HomeScript:
	var home := HomeScript.new()
	home.game = g
	return home


func test_move_to_chest_transfers_item() -> void:
	var g := _make_game()
	g.inventory.add("banh_mi", 4)
	var home := _make_home(g)
	check(home.move_to_chest("banh_mi", 3), "moves into the chest")
	check(g.inventory.count("banh_mi") == 1, "bag count reduced")
	check(g.chest.count("banh_mi") == 3, "chest count increased")
	home.free()
	g.free()


func test_move_to_chest_fails_without_enough_in_bag() -> void:
	var g := _make_game()
	g.inventory.add("banh_mi", 1)
	var home := _make_home(g)
	check(not home.move_to_chest("banh_mi", 3), "refused: not enough held")
	check(g.chest.count("banh_mi") == 0, "nothing moved")
	home.free()
	g.free()


func test_move_to_chest_fails_when_chest_full() -> void:
	var g := _make_game()
	g.chest.max_slots = 1
	g.chest.add("cuoc", 1) # fills the only chest slot with an unrelated tool
	g.inventory.add("banh_mi", 2)
	var home := _make_home(g)
	check(not home.move_to_chest("banh_mi", 2), "refused: chest full")
	check(g.inventory.count("banh_mi") == 2, "bag untouched on failed move")
	home.free()
	g.free()


func test_move_to_bag_transfers_item_back() -> void:
	var g := _make_game()
	g.chest.add("ca_ro", 5)
	var home := _make_home(g)
	check(home.move_to_bag("ca_ro", 2), "moves into the bag")
	check(g.chest.count("ca_ro") == 3, "chest count reduced")
	check(g.inventory.count("ca_ro") == 2, "bag count increased")
	home.free()
	g.free()


func test_move_to_bag_fails_without_enough_in_chest() -> void:
	var g := _make_game()
	g.chest.add("ca_ro", 1)
	var home := _make_home(g)
	check(not home.move_to_bag("ca_ro", 2), "refused: not enough held")
	check(g.inventory.count("ca_ro") == 0, "nothing moved")
	home.free()
	g.free()


func test_talk_mother_gives_10_xu_once_per_day() -> void:
	var g := _make_game()
	var home := _make_home(g)
	var coins0: int = g.inventory.coins
	var line1: String = await home.talk_mother()
	check(line1 == "Mẹ cho con 10 xu mua quà sáng.", "first talk today gives pocket money")
	check(g.inventory.coins == coins0 + 10, "10 xu added")
	check(not g.toasts.is_empty(), "toast shown")
	var line2: String = await home.talk_mother()
	check(line2 in HomeScript.MOTHER_LINES, "second talk today is one of the motherly lines")
	check(g.inventory.coins == coins0 + 10, "coins not given twice the same day")
	g.clock.override_unix = _at(9, 0) + 86400.0 # the next real day
	var line3: String = await home.talk_mother()
	check(line3 == "Mẹ cho con 10 xu mua quà sáng.", "next day gives pocket money again")
	check(g.inventory.coins == coins0 + 20, "20 xu total across two days")
	home.free()
	g.free()


# Task 1: switching clock mode must not let a player re-trigger the payout on
# the same real day (the old bug: talk_mother() gated on day_index(), which
# in free mode is the fake free_day the player can advance/reset).
func test_talk_mother_gated_by_real_day_regardless_of_clock_mode() -> void:
	var g := _make_game()
	g.clock.set_mode("system")
	var home := _make_home(g)
	var coins0: int = g.inventory.coins
	var line1: String = await home.talk_mother()
	check(line1 == "Mẹ cho con 10 xu mua quà sáng.", "first talk today (system mode) pays out")
	check(g.inventory.coins == coins0 + 10, "10 xu added")
	g.clock.set_mode("free")
	g.clock.free_day = 999 # would look like a brand-new day if day_index() were used
	var coins_before_second: int = g.inventory.coins
	var line2: String = await home.talk_mother()
	check(line2 in HomeScript.MOTHER_LINES, "talking again after switching to free mode is a plain line")
	check(g.inventory.coins == coins_before_second, "switching clock mode does not re-pay the same real day")
	home.free()
	g.free()


# The once-a-day rule is service state now (it survives a new Home), and an
# old save's mother_last_day still loads without effect.
func test_no_second_payout_after_a_reload_and_old_saves_load() -> void:
	var g := _make_game()
	var home := _make_home(g)
	await home.talk_mother() # pays out today (free_day = 3), records _mother_last_day
	var saved := home.to_dict()
	home.free()

	# A second Home (e.g. after a reload) restores that day from the save
	# and must refuse a second payout on the same day.
	var home2 := _make_home(g)
	home2.from_dict(saved)
	var coins_before: int = g.inventory.coins
	var line: String = await home2.talk_mother()
	check(line in HomeScript.MOTHER_LINES, "same-day talk after a reload is a plain motherly line")
	check(g.inventory.coins == coins_before, "no second payout on the same day after from_dict()")
	home2.free()
	g.free()


func test_sleep_restores_and_saves_immediately_without_a_fade() -> void:
	# Home isn't added to a SceneTree here (is_inside_tree() is false, like
	# ShopPanel's tests), so sleep() has nowhere to run the fade-then-mutate
	# sequence and must fall back to mutating right away — the same
	# test-visible result a real fade-then-wake would settle on.
	var g := _make_game()
	g.stats.hp = 1.0
	g.stats.stamina = 1.0
	g.stats.chi = 1.0
	g.clock.free_minute = 100.0
	var home := _make_home(g)
	home.sleep()
	check(g.player_skills.last_anim == "LayToIdle", "plays the lay-down clip")
	check(g.stats.hp == g.stats.max_hp(), "hp restored to max")
	check(g.stats.stamina == g.stats.max_stamina(), "stamina restored to max")
	check(g.stats.chi == g.stats.max_chi(), "chi restored to max")
	check(g.clock.free_minute == 360.0, "free-mode clock jumps to 06:00")
	check(g.saved, "save_now() runs")
	check(not g.toasts.is_empty() and g.toasts.back() == "Ngủ một giấc ngon lành. Đã lưu.", "toast shown")
	home.free()
	g.free()


class FakeCombatHud:
	extends RefCounted
	var _fade_target := 1.0


# 3b Task 0: fainting mid-sleep hands the fade to Combat — the wake-up must
# not lift it (nor restore/save), or the screen would clear over the faint.
func test_sleep_wake_leaves_the_fade_to_combat_when_fainted() -> void:
	var g := _make_game()
	g.stats.hp = 0.0
	g.stats.dead = true
	var home := _make_home(g)
	var hud := FakeCombatHud.new()
	home._sleep_wake(hud)
	check(hud._fade_target == 1.0, "fade target untouched while the player is fainted")
	check(not g.saved, "no save over the faint")
	check(not g.movement_locked, "movement unlocked")
	home.free()
	g.free()
