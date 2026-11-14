extends "res://tests/TestCase.gd"
# Affinity rules (3c Task 4): greeting, clamping, gifts, thresholds, the
# thank-you gift and the save round-trip.

const Affinity = preload("res://game/life/npc/Affinity.gd")
const SaveGame = preload("res://game/SaveGame.gd")
const Items = preload("res://game/life/shops/Items.gd")
const PATH := "user://test_affinity_save.json"


class FakeGame:
	extends Node
	var audio = null # AudioManager stub: absent by default, like a real Node before AudioManager.setup()
	var last_safe_pos := Vector3.ZERO
	var stats = preload("res://game/PlayerStats.gd").new()
	var skills = preload("res://game/Skills.gd").new()
	var enemies = null
	var books_taken := 0
	var fruit_taken := 0
	var talk_count := 0
	var school_done := false
	var climb_done := false
	var books: Array = []
	var pick_fruits: Array = []
	var player: Node3D = null
	var minute := 540.0
	var night := false
	var home_id := "nha_em"
	var affinity = preload("res://game/life/npc/Affinity.gd").new()
	func _init() -> void:
		player = Node3D.new()
	func _refresh_quests() -> void:
		pass
	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE and player != null:
			player.free()


func test_starts_at_20() -> void:
	var a := Affinity.new()
	check(a.value("Person_004") == 20, "a villager starts at 20")
	check(a.value("me") == 20, "Mẹ starts at 20")


func test_greet_once_per_day() -> void:
	var a := Affinity.new()
	check(a.greet("Person_004", 10), "first greeting of the day counts")
	check(a.value("Person_004") == 23, "+3 on the first greeting")
	check(not a.greet("Person_004", 10), "second greeting the same day does not")
	check(a.value("Person_004") == 23, "no extra points the same day")
	check(a.greet("Person_004", 11), "the next day counts again")
	check(a.value("Person_004") == 26, "+3 again the next day")
	check(a.value("Person_005") == 20, "other villagers untouched")


func test_clamp() -> void:
	var a := Affinity.new()
	for i in 20:
		a.job_done("Person_001")
	check(a.value("Person_001") == 100, "jobs clamp at 100")
	var b := Affinity.new()
	check(not b.has_method("hit"), "there is no hit penalty any more")
	b.job_done("Person_002")
	check(b.value("Person_002") == 30, "a job is +10")
	b.from_dict({"points": {"Person_003": 250, "Person_009": -4}})
	check(b.value("Person_003") == 100 and b.value("Person_009") == 0, "loaded values clamp")


func test_gift_value_formula() -> void:
	for id in Items.DATA:
		var kind := str(Items.DATA[id].kind)
		var want := clampi(5 + int(Items.DATA[id].price) / 5, 5, 12) if kind in ["fruit", "crop", "fish"] else 0
		check(Affinity.gift_value(id) == want, "gift value of %s" % id)
	check(Affinity.gift_value("xoai") == 6, "xoai (5 xu) is +6")
	check(Affinity.gift_value("rau_muong") == 5, "rau muống (4 xu) is +5")
	check(Affinity.gift_value("ca_chep") == 11, "cá chép (30 xu) is +11")
	check(Affinity.gift_value("ca_loc") == 12, "cá lóc (40 xu) caps at +12")
	check(Affinity.gift_value("vo") == 0 and Affinity.gift_value("banh_mi") == 0 and Affinity.gift_value("khan_quang") == 0, "school items, food and cosmetics are not gifts")


func test_gift_once_per_day() -> void:
	var a := Affinity.new()
	check(a.gift("Person_004", "vo", 3) == 0 and a.can_gift("Person_004", 3), "a non-gift is refused without using the day's gift")
	check(a.gift("Person_004", "ca_chep", 3) == 11, "cá chép gives +11")
	check(a.value("Person_004") == 31, "now 31")
	check(not a.can_gift("Person_004", 3), "no second gift today")
	check(a.gift("Person_004", "ca_loc", 3) == 0 and a.value("Person_004") == 31, "the second gift today is refused")
	check(a.gift("Person_005", "xoai", 3) == 6, "another villager can still get one today")
	check(a.gift("Person_004", "xoai", 4) == 6, "tomorrow is a new gift")


func test_thresholds() -> void:
	var a := Affinity.new()
	a.points["v"] = 39
	check(not a.story_unlocked("v"), "no story at 39")
	a.points["v"] = 40
	check(a.story_unlocked("v"), "story at 40")
	check(a.discount("v") == 1.0, "no discount below 60")
	check(a.small_gift_roll("v", 0.0) == "", "no small gift below 60")
	a.points["v"] = 60
	check(is_equal_approx(a.discount("v"), 0.9), "0.9 discount at 60")
	var got := a.small_gift_roll("v", 0.05, 2)
	check(got != "" and Items.has(got) and str(Items.DATA[got].kind) in ["fruit", "food"], "small gift at 60 on a lucky roll is fruit/food")
	check(a.small_gift_roll("v", 0.1) == "" and a.small_gift_roll("v", 0.5) == "", "90 % of rolls give nothing")


func test_hearts() -> void:
	var a := Affinity.new()
	check(a.hearts("x") == "♥♡♡♡♡", "20 is one heart")
	a.points["x"] = 45
	check(a.hearts("x") == "♥♥♡♡♡", "45 is two hearts")
	a.points["x"] = 0
	check(a.hearts("x") == "♡♡♡♡♡", "0 is no hearts")
	a.points["x"] = 100
	check(a.hearts("x") == "♥♥♥♥♥", "100 is five hearts")


func test_thanks_gift_once() -> void:
	var a := Affinity.new()
	a.points["Person_004"] = 79
	check(a.thanks_gift("Person_004").is_empty(), "nothing at 79")
	a.points["Person_004"] = 80
	var g: Dictionary = a.thanks_gift("Person_004")
	check(int(g.get("coins", 0)) == 30 and g.get("items", {}).has("vo") and g.get("items", {}).has("but"), "a villager gives vở + bút + 30 xu at 80")
	check(a.thanks_gift("Person_004").is_empty(), "only once")
	a.points["Person_004"] = 100
	check(a.thanks_gift("Person_004").is_empty(), "still once at 100")
	a.points["me"] = 85
	var m: Dictionary = a.thanks_gift("me")
	check(m.get("items", {}).has("khan_quang") and int(m.get("coins", 0)) == 0, "Mẹ gives the khăn quàng")
	check(Items.has("khan_quang") and str(Items.DATA["khan_quang"].kind) == "cosmetic", "khan_quang is a cosmetic item")


func test_stories() -> void:
	check(Affinity.STORIES.size() >= 8, "at least 8 stories")
	for s in Affinity.STORIES:
		var lines: int = str(s).split("\n").size()
		check(lines >= 2 and lines <= 3, "a story is 2–3 lines")
	check(Affinity.story_for("Person_004") == Affinity.story_for("Person_004"), "stable per villager")
	check(Affinity.story_for("Person_004") in Affinity.STORIES, "a villager story")
	check(Affinity.story_for("me") in Affinity.MOTHER_STORIES, "Mẹ has her own")
	check(Affinity.display_name("me") == "Mẹ", "Mẹ's name")
	check(Affinity.display_name("Person_004", false) in Affinity.NAMES_M and Affinity.display_name("Person_004", true) in Affinity.NAMES_F, "names by gender")


func test_save_round_trip() -> void:
	var g := FakeGame.new()
	g.affinity.greet("Person_004", 7)
	g.affinity.gift("Person_004", "ca_loc", 7)
	g.affinity.job_done("Person_010")
	g.affinity.points["me"] = 85
	g.affinity.thanks_gift("me")
	var data: Dictionary = SaveGame.collect(g)
	check(data.has("affinity"), "save has an affinity key")
	check(SaveGame.write(data, PATH), "write")
	var g2 := FakeGame.new()
	SaveGame.apply(g2, SaveGame.read(PATH))
	check(g2.affinity.value("Person_004") == 35, "points restored")
	check(g2.affinity.value("Person_010") == 30, "a job restored")
	check(not g2.affinity.greet("Person_004", 7), "today's greeting remembered")
	check(not g2.affinity.can_gift("Person_004", 7), "today's gift remembered")
	check(g2.affinity.thanks_gift("me").is_empty(), "the thank-you stays given")
	# an older save without the key: everyone back at 20
	var old: Dictionary = data.duplicate(true)
	old.erase("affinity")
	var g3 := FakeGame.new()
	SaveGame.apply(g3, old)
	check(g3.affinity.value("Person_004") == 20, "missing key defaults to 20")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	g.free()
	g2.free()
	g3.free()


# ShopPanel's buy side follows the bound clerk's affinity (fix round 1): the
# fake game answers aff_shop_discount() from a real Affinity, keyed by the
# clerk id, the same way SceneRebuilder does from shop_clerks[def.index].
class FakeShopGame:
	extends Node
	var inventory = preload("res://game/life/shops/Inventory.gd").new()
	var clock = preload("res://game/life/GameClock.gd").new()
	var affinity = preload("res://game/life/npc/Affinity.gd").new()
	var clerk_ids := ["Person_034", "Person_035", "Person_036"]
	var dragging := false
	var core = preload("res://game/core/CoreState.gd").new()
	var service
	func _toast(_m: String, _p: bool = false) -> void:
		pass
	func aff_shop_discount(def: Dictionary) -> float:
		return affinity.discount(clerk_ids[int(def.index)])


func test_shop_discount_follows_clerk() -> void:
	var Shops = preload("res://game/life/shops/Shops.gd")
	var Prices = preload("res://game/life/shops/Prices.gd")
	var g := FakeShopGame.new()
	g.clock.set_mode("free")
	g.clock.free_day = 5
	g.inventory.coins = 1000
	var day: int = g.clock.day_index()
	g.service = preload("res://game/core/LocalService.gd").new().setup(g.core, g.inventory)
	g.service.today = func() -> int: return day
	preload("res://game/core/actions/ShopActions.gd").register(g.service)
	var panel = preload("res://game/life/shops/ShopPanel.gd").new()
	panel.open(g, Shops.DEFS[2])
	check(str(panel.buy_rows["cung"].price_label.text) == "%d xu" % Prices.buy("cung", day), "clerk at 20: full price")
	g.affinity.points["Person_036"] = 60
	panel.refresh()
	var cheap: int = Prices.buy("cung", day, 0.9)
	check(cheap < Prices.buy("cung", day), "0.9 is cheaper")
	check(str(panel.buy_rows["cung"].price_label.text) == "%d xu" % cheap, "clerk at 60: the row shows 10 % less")
	var c0: int = g.inventory.coins
	check(await panel.buy("cung", 1) and c0 - g.inventory.coins == cheap, "buy() charges the discounted price")
	g.inventory.add("ca_ro", 1)
	var c1: int = g.inventory.coins
	check(await panel.sell("ca_ro", 1) and g.inventory.coins - c1 == Prices.sell("ca_ro", day), "sell price unchanged")
	g.affinity.points["Person_034"] = 100
	g.affinity.points["Person_036"] = 59
	panel.refresh()
	check(str(panel.buy_rows["cung"].price_label.text) == "%d xu" % Prices.buy("cung", day), "another shop's clerk does not discount this one")
	panel.close()
	panel.free()
	g.free()
