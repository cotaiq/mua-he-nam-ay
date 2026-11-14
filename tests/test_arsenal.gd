extends "res://tests/TestCase.gd"
# Weapons, the new skills, the outer world's enemy types and zones, the city
# market stalls and the player controller's mode order (2026-09-28 pass).

const Weapons = preload("res://game/Weapons.gd")
const Tools = preload("res://game/life/Tools.gd")
const Items = preload("res://game/life/shops/Items.gd")
const Shops = preload("res://game/life/shops/Shops.gd")
const Skills = preload("res://game/Skills.gd")
const EnemyTypes = preload("res://game/EnemyTypes.gd")
const PlayerController = preload("res://game/PlayerController.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const SubdueRules = preload("res://game/core/SubdueRules.gd")


func test_weapons_are_tools_and_items() -> void:
	for id in ["kiem_go", "gay_tam_vong", "na_cao_su"]:
		check(id in Tools.CYCLE and id in Tools.BAG_TOOLS, "%s cycles in the hand" % id)
		check(Items.has(id), "%s is an item" % id)
		check(Weapons.DATA.has(id), "%s has weapon stats" % id)
	check(Items.has("soi") and str(Items.DATA.soi.kind) == "ammo", "pebbles are ammo")
	check(Weapons.is_melee("kiem_go") and Weapons.is_melee("gay") and Weapons.is_melee("tay_khong"), "melee set")
	check(Weapons.is_ranged("na_cao_su") and not Weapons.is_melee("na_cao_su"), "the slingshot is ranged only")
	check(not Weapons.is_melee("can_cau") and not Weapons.is_ranged("can_cau"), "a rod is neither")
	check(Weapons.stat("kiem_go", "dmg", 0.0) > Weapons.stat("gay", "dmg", 0.0), "the sword outhits the stick")
	check(Weapons.stat("gay_tam_vong", "reach", 0.0) > Weapons.stat("gay", "reach", 0.0), "the staff outreaches the stick")
	var inv := Inventory.new()
	inv.add("kiem_go", 1)
	check("kiem_go" in Tools.available(inv, false), "an owned sword can be held")


func test_market_stalls_sell_real_items() -> void:
	check(Shops.DEFS.size() == 3, "the village still has three counters")
	check(Shops.WORLD.size() >= 3, "the city market has its stalls")
	var sold := {}
	for def in Shops.WORLD:
		check(int(def.index) == -1, "%s is not a village counter" % def.id)
		for id in def.sells:
			check(Items.has(id), "%s sells a real item (%s)" % [def.id, id])
			sold[id] = true
	for id in ["kiem_go", "gay_tam_vong", "na_cao_su", "soi"]:
		check(sold.has(id), "%s can be bought somewhere" % id)
	check(Shops.buys_item(Shops.WORLD[1], "cua"), "the seafood stall buys crabs")


func test_new_skills() -> void:
	var k := Skills.new()
	for id in ["iron", "quake", "kick"]:
		check(Skills.DEFS.has(id) and id in Skills.ORDER, "%s is in the tree" % id)
		check(k.rank(id) == 0, "%s starts locked" % id)
		check((Skills.DEFS[id].unlock as Array).size() == 3, "%s has three ranks" % id)
	k.ranks["iron"] = 3
	check(is_equal_approx(k.v("iron", "cut"), 0.2), "Thiết bì rank 3 cuts a fifth")
	k.ranks["quake"] = 1
	check(k.v("quake", "radius") >= 5.0 and k.is_ready("quake"), "Chấn địa rank 1 ready, 5 m")
	k.trigger("quake")
	check(not k.is_ready("quake") and k.cooldown_left("quake") > 7.0, "then cooling down")
	for id in Skills.ORDER:
		check(Skills.DEFS.has(id), "ORDER entry %s defined" % id)
	var seen := {}
	for id in Skills.ORDER:
		check(not seen.has(id), "ORDER has %s once" % id)
		seen[id] = true
	check(seen.size() == Skills.DEFS.size(), "every skill is shown in the tree")


func test_enemy_types_are_complete() -> void:
	for id in EnemyTypes.DATA:
		var c: Dictionary = EnemyTypes.DATA[id]
		for key in ["name", "hp", "xp", "speed", "run", "sight", "leash", "poise", "radius", "fly", "attacks"]:
			check(c.has(key), "%s has %s" % [id, key])
		check(str(c.get("outcome", "")) in SubdueRules.OUTCOMES, "%s has a valid outcome" % id)
		for a in c.attacks:
			for key in ["id", "range", "windup", "dmg", "cooldown", "ring"]:
				check((a as Dictionary).has(key), "%s.%s has %s" % [id, a.get("id", "?"), key])
		for loot in c.get("loot", {}):
			check(Items.has(str(loot)), "%s drops a real item" % id)
	for id in ["stray", "crab", "snake", "thief"]:
		check(EnemyTypes.DATA.has(id), "outer world type %s" % id)
	check(EnemyTypes.DATA.thief.has("steal"), "the pickpocket steals")


func test_enemy_zones_file() -> void:
	var f := FileAccess.open("res://assets/world/enemy_zones.json", FileAccess.READ)
	check(f != null, "zones file exists")
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	check(d is Dictionary and d.has("zones"), "zones parse")
	var ids := {}
	var outer := 0
	for z in d.zones:
		check(EnemyTypes.DATA.has(str(z.type)), "%s: known type" % z.id)
		check(str(z.get("when", "night")) in ["always", "day", "dusk", "night"], "%s: known time" % z.id)
		check(z.has("points") != z.has("anchor"), "%s: points or an anchor, not both" % z.id)
		if z.has("anchor"):
			outer += 1
			check(str(z.anchor) in ["paddies", "city", "beach_east", "beach_south", "meadow"], "%s: anchor is a world spawn point" % z.id)
			check(str(z.get("placement", "land")) in ["land", "shore", "street"], "%s: known placement" % z.id)
		check(not ids.has(z.id), "%s: unique id" % z.id)
		ids[z.id] = true
	check(outer >= 8, "the outer world has its own zones")


class FakeStats:
	var dead := false


class FakeGame:
	var movement_locked := false
	var stats = FakeStats.new()
	var climbing := {}
	var roll_left := 0.0
	var flying := false
	var activity := {}


func test_player_modes_in_priority_order() -> void:
	var g := FakeGame.new()
	var c := PlayerController.new(g)
	check(c.mode_for(false) == PlayerController.Mode.WALK, "walking by default")
	check(c.mode_for(true) == PlayerController.Mode.SEA_SWIM, "deep sea: swimming")
	g.activity = {"id": "swim"}
	check(c.mode_for(true) == PlayerController.Mode.POND_SWIM, "the pond activity wins over the sea")
	g.flying = true
	check(c.mode_for(true) == PlayerController.Mode.FLY, "flying over the water")
	g.roll_left = 0.3
	check(c.mode_for(false) == PlayerController.Mode.ROLL, "a roll beats flight")
	g.climbing = {"tree": {}}
	check(c.mode_for(false) == PlayerController.Mode.CLIMB, "climbing beats rolling")
	g.stats.dead = true
	check(c.mode_for(false) == PlayerController.Mode.FAINTED, "fainted beats everything but a lock")
	g.movement_locked = true
	check(c.mode_for(false) == PlayerController.Mode.LOCKED, "a lock (sleep, bus) wins")
