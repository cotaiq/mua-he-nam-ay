extends "res://tests/TestCase.gd"
# Wave 4, Task 5: the wolf pack's rules (game/life/WolfRules.gd), Sói đầu
# đàn's 3-real-day respawn timer and save dict, the dens chosen on the
# mountain (game/mountain/WolfPack.gd) and the wolf drops.

const Rules = preload("res://game/life/WolfRules.gd")
const WolfPack = preload("res://game/mountain/WolfPack.gd")
const Mountains = preload("res://RealismMountains.gd")
const Items = preload("res://game/life/shops/Items.gd")
const Shops = preload("res://game/life/shops/Shops.gd")
const Prices = preload("res://game/life/shops/Prices.gd")
const Types = preload("res://game/EnemyTypes.gd")

const DAY := 86400.0


class FakeGame:
	extends Node
	var audio = null # AudioManager stub: absent by default, like a real Node before AudioManager.setup()
	var mountains = null


func test_pack_size_is_three_or_four() -> void:
	var seen := {}
	for s in range(-20, 40):
		var n := Rules.pack_size(s)
		check(n >= 3 and n <= 4, "pack of %d for seed %d" % [n, s])
		seen[n] = true
	check(seen.has(3) and seen.has(4), "both 3- and 4-wolf packs occur")


func test_ring_slots_hold_6_to_8_m_evenly_spread() -> void:
	var c := Vector3(10.0, 4.0, -3.0)
	for n in [1, 2, 3, 4, 6]:
		var angles: Array = []
		for i in n:
			var p := Rules.slot_point(c, i, n, 0.7)
			var r := Vector2(p.x - c.x, p.z - c.z).length()
			check(r >= 5.99 and r <= 8.01, "slot %d/%d at %.2f m" % [i, n, r])
			near(p.y, c.y, "slots keep the centre's height")
			angles.append(Rules.slot_angle(i, n, 0.7))
		for i in range(1, n):
			near(float(angles[i]) - float(angles[i - 1]), TAU / float(n), "slots %d/%d evenly spaced" % [i, n], 0.001)
	near(Rules.ring_radius(0, 4), 6.0, "the first wolf holds 6 m")
	near(Rules.ring_radius(3, 4), 8.0, "the last wolf holds 8 m")


func test_flee_at_half_the_pack_down() -> void:
	check(not Rules.should_flee(3, 0) and not Rules.should_flee(3, 1), "a pack of 3 holds with 1 down")
	check(Rules.should_flee(3, 2), "a pack of 3 flees with 2 down")
	check(not Rules.should_flee(4, 1), "a pack of 4 holds with 1 down")
	check(Rules.should_flee(4, 2), "a pack of 4 flees with 2 of 4 down (50 %)")
	check(not Rules.should_flee(0, 0), "an empty record never flees")


func test_lunger_comes_from_the_flank() -> void:
	var pl := Vector3.ZERO
	var facing := Vector3(0.0, 0.0, 1.0)
	var front := Vector3(0.5, 0.0, 7.0)
	var flank := Vector3(7.0, 0.0, -1.0)
	var behind := Vector3(0.0, 0.0, -7.0)
	near(Rules.flank_angle(pl, facing, front), 4.1, "front is ~4 deg off the facing", 0.2)
	near(Rules.flank_angle(pl, facing, flank), 98.1, "flank is ~98 deg off", 0.2)
	check(Rules.pick_lunger(pl, facing, [front, flank, behind], [true, true, true]) == 1, "the flank wolf lunges, not the one in front or behind")
	check(Rules.pick_lunger(pl, facing, [front, flank, behind], [true, false, true]) == 2, "if the flank wolf is busy, the one behind goes")
	check(Rules.pick_lunger(pl, facing, [front], [true]) == -1, "never from in front of the player")
	check(Rules.pick_lunger(pl, facing, [front], [true], true) == 0, "...unless the player kept facing them too long")
	check(Rules.pick_lunger(pl, facing, [], []) == -1, "no wolves, no lunge")


func test_spawn_spots_only_on_mountain_slopes() -> void:
	check(not Rules.is_mountain_spawn(0.0, 0.0, 10.0, 0.2, false), "outside the mountain zone: never")
	check(not Rules.is_mountain_spawn(-8.0 + 130.0, -25.0, 10.0, 0.2, true), "130 m from the village centre: too close")
	check(not Rules.is_mountain_spawn(150.0, -200.0, 2.0, 0.2, true), "the valley floor / river level: no")
	check(not Rules.is_mountain_spawn(150.0, -200.0, 20.0, 1.2, true), "a cliff: no")
	check(Rules.is_mountain_spawn(150.0, -200.0, 20.0, 0.4, true), "a grassy slope far from the village: yes")


func test_alpha_respawns_after_3_real_days() -> void:
	var t := 1_780_000_000.0
	check(Rules.alpha_alive_at(-1.0, t), "never beaten: it is there")
	near(Rules.alpha_back_in(-1.0, t), 0.0, "never beaten: no wait")
	check(not Rules.alpha_alive_at(t, t + 60.0), "a minute later: still gone")
	check(not Rules.alpha_alive_at(t, t + 2.99 * DAY), "2.99 days later: still gone")
	near(Rules.alpha_back_in(t, t + DAY), 2.0 * DAY, "a day later: back in 2 days", 0.5)
	check(Rules.alpha_alive_at(t, t + 3.0 * DAY), "3 real days later: back")
	check(Rules.alpha_alive_at(t, t + 10.0 * DAY), "long after: back")
	check(not Rules.pack_ready(t, t + 3600.0) and Rules.pack_ready(t, t + 3.0 * 3600.0) and Rules.pack_ready(-1.0, t), "a scattered pack waits 3 real hours")


func test_alpha_save_round_trip_and_old_saves() -> void:
	var wp = WolfPack.new()
	check(wp.alpha_defeated_unix < 0.0, "fresh: never beaten")
	wp.alpha_defeated_unix = 1_780_000_123.5
	var d: Dictionary = JSON.parse_string(JSON.stringify(wp.to_dict()))
	var wp2 = WolfPack.new()
	wp2.from_dict(d)
	near(wp2.alpha_defeated_unix, 1_780_000_123.5, "the defeat time survives JSON")
	wp2.from_dict({})
	check(wp2.alpha_defeated_unix < 0.0, "an old save (no 'wolves' key) means never beaten")
	wp.free()
	wp2.free()


func test_summons_capped_at_two() -> void:
	check(Rules.summon_count(0) == 2 and Rules.summon_count(1) == 1 and Rules.summon_count(2) == 0 and Rules.summon_count(5) == 0, "the howl tops the pack up to 2, never more")


func test_alpha_move_choice() -> void:
	var ready := {}
	check(Rules.alpha_move(1.8, ready, 1.0, 0) == "combo", "up close: bite combo")
	check(Rules.alpha_move(6.0, ready, 1.0, 0) == "leap", "mid range: leap slam")
	check(Rules.alpha_move(13.0, ready, 1.0, 0) == "", "far: keep stalking")
	check(Rules.alpha_move(6.0, ready, 0.6, 0) == "howl", "hurt: howls for the pack first")
	check(Rules.alpha_move(6.0, ready, 0.6, 2) == "leap", "two helpers alive: no howl")
	check(Rules.alpha_move(6.0, {"leap": 2.0}, 1.0, 0) == "", "leap on cooldown: stalk")
	var alpha: Dictionary = Types.DATA["wolf_alpha"]
	var wolf: Dictionary = Types.DATA["wolf"]
	near(float(alpha.hp), 400.0, "Sói đầu đàn has 400 HP")
	near(float(wolf.hp), 60.0, "a wolf has 60 HP")
	var bite: float = 0.0
	for a in wolf.attacks:
		if a.id == "bite":
			bite = float(a.dmg)
	near(bite, 14.0, "a wolf bites for 14")
	check(int(alpha.xp) == 150, "the alpha is worth 150 KN")


func test_wolf_drops_sell_high_at_tap_hoa() -> void:
	for id in ["nanh_soi", "da_soi"]:
		check(Items.has(id), "%s is an item" % id)
		check(Shops.buys_item(Shops.DEFS[2], id), "Tạp hóa Cô Lan buys %s" % id)
		check(not Shops.buys_item(Shops.DEFS[0], id), "Nông sản does not buy %s" % id)
		check(Prices.sell(id, 100) >= 30, "%s sells for a good price (%d)" % [id, Prices.sell(id, 100)])


func test_alpha_rewards_are_a_broken_fang() -> void:
	# plan 5 P2: the alpha retreats instead of falling; it leaves one fang, no pelt
	check(WolfPack.REWARDS == {"nanh_soi": 1}, "Sói đầu đàn leaves one nanh_soi (got %s)" % str(WolfPack.REWARDS))
	for id in WolfPack.REWARDS:
		check(Items.has(id), "alpha reward %s is an item" % id)


func test_dens_are_on_mountain_slopes() -> void:
	var m = Mountains.new(null)
	if not m.load_data():
		check(false, "mountain data loads")
		return
	var g := FakeGame.new()
	g.mountains = m
	var wp = WolfPack.new()
	wp.game = g
	wp._find_dens()
	check(wp.dens.size() == Rules.PACK_COUNT, "two dens (got %d)" % wp.dens.size())
	for den in wp.dens:
		var d: Vector3 = den
		check(wp.spot_ok(d.x, d.z), "den %s is wolf ground" % d)
		check(Vector2(d.x, d.z).distance_to(Rules.VILLAGE_CENTRE) >= Rules.VILLAGE_CLEAR_R, "den %s is far from the village" % d)
		near(d.y, m.height(d.x, d.z), "den sits on the heightfield", 0.001)
		for k in 6:
			var a := float(k) * TAU / 6.0
			check(wp.spot_ok(d.x + cos(a) * 3.0, d.z + sin(a) * 3.0), "the ground round den %s is good too" % d)
	if wp.dens.size() == 2:
		check((wp.dens[0] as Vector3).distance_to(wp.dens[1]) > 40.0, "the two dens are apart")
	wp.free()
	g.free()
