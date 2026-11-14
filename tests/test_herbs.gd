extends "res://tests/TestCase.gd"
# Wave 4, Task 6: rare herbs on cliff ledges (game/mountain/Herbs.gd) — spot
# picking is a pure function of the baked heightfield (deterministic, steep
# ground only), the F pick gives the item and toasts, and picked spots regrow
# on a new real_day_index (same pattern as SceneRebuilder's fruit_regrow_check).

const Herbs = preload("res://game/mountain/Herbs.gd")
const Mountains = preload("res://RealismMountains.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const WALK_MAX := 0.8391 # tan(40 deg)


class FakeSkills:
	extends Node
	func play_clip(_a: String, _b: float) -> void:
		pass


class FakeGame:
	extends Node
	var audio = null # AudioManager stub: absent by default, like a real Node before AudioManager.setup()
	var inventory
	var player_skills
	var toasts: Array = []
	var day := 0
	func _toast(msg: String, _priority := false) -> void:
		toasts.append(msg)
	func give_item(id: String, n: int, _toast_it := true) -> int:
		return inventory.add(id, n)
	func _aff_day() -> int:
		return day


func _load_mountains() -> RefCounted:
	var m = Mountains.new(null)
	check(m.load_data(), "mountain data loads")
	return m


func _make_game() -> Node:
	var g := FakeGame.new()
	g.inventory = Inventory.new()
	g.player_skills = FakeSkills.new()
	return g


func test_spot_picking_is_deterministic_and_on_steep_ground() -> void:
	var m = _load_mountains()
	if not m.ok:
		return
	var h1 := Herbs.new()
	var s1: Dictionary = h1._pick_spots(m)
	var h2 := Herbs.new()
	var s2: Dictionary = h2._pick_spots(m)
	check(s1.linh_chi.size() == 12, "12 linh chi spots (%d)" % s1.linh_chi.size())
	check(s1.lan_rung.size() == 8, "8 lan rừng spots (%d)" % s1.lan_rung.size())
	check(s1.linh_chi.size() == s2.linh_chi.size() and s1.lan_rung.size() == s2.lan_rung.size(), "same counts across runs")
	for i in s1.linh_chi.size():
		check((s1.linh_chi[i] as Vector3).is_equal_approx(s2.linh_chi[i]), "linh chi spot %d is deterministic" % i)
	for i in s1.lan_rung.size():
		check((s1.lan_rung[i] as Vector3).is_equal_approx(s2.lan_rung[i]), "lan rừng spot %d is deterministic" % i)
	var worst := INF
	var all: Array = s1.linh_chi + s1.lan_rung
	for p in all:
		check(m.slope_at(p.x, p.z) > WALK_MAX, "spot at (%.1f,%.1f) is steep, > 40 deg" % [p.x, p.z])
	for i in all.size():
		for j in range(i + 1, all.size()):
			var d: float = Vector2(all[i].x - all[j].x, all[i].z - all[j].z).length()
			worst = minf(worst, d)
	check(worst >= 9.9, "every pair of herb spots is at least 10 m apart (closest %.1f m)" % worst)


func test_daily_regrow() -> void:
	var m = _load_mountains()
	if not m.ok:
		return
	var g := _make_game()
	var h := Herbs.new()
	var spots: Dictionary = h._pick_spots(m)
	if spots.linh_chi.is_empty():
		return
	for p in spots.linh_chi:
		h.linh_chi.append({"pos": p, "taken": false, "node": null})
	h.game = g
	g.day = 5
	check(not h.regrow_check(), "the first check just settles today's day (a load already decided)")
	h.linh_chi[0].taken = true
	check(not h.regrow_check(), "same real day: still picked, no regrow")
	check(h.linh_chi[0].taken, "stays picked the same day")
	g.day = 6
	check(h.regrow_check(), "a new real_day_index regrows the herbs")
	check(not h.linh_chi[0].taken, "the picked spot is back")


func test_pick_gives_the_item_and_toasts_and_the_prompt_agrees() -> void:
	var m = _load_mountains()
	if not m.ok:
		return
	var g := _make_game()
	var h := Herbs.new()
	h.game = g
	var spots: Dictionary = h._pick_spots(m)
	if spots.linh_chi.is_empty() or spots.lan_rung.is_empty():
		return
	h.linh_chi.append({"pos": spots.linh_chi[0], "taken": false, "node": null})
	h.lan_rung.append({"pos": spots.lan_rung[0], "taken": false, "node": null})
	var pos: Vector3 = spots.linh_chi[0]
	check(h.prompt(pos) != "", "prompt shows near an untaken spot")
	check(h.prompt(pos + Vector3(0.5, -3.8, 0.0)) == "", "no prompt from the cliff foot 3.8 m below the herb")
	check(h.prompt(pos + Vector3(0.0, 2.0, 0.0)) == "", "no prompt flying 2 m over the herb")
	check(not h.interact(pos + Vector3(0.5, -3.8, 0.0)), "F from the cliff foot picks nothing")
	check(h.prompt(pos + Vector3(0.0, 1.2, 0.0)) != "", "the prompt still shows 1.2 m above (standing on the ledge)")
	check(h.interact(pos), "F picks the herb")
	check(g.inventory.count("linh_chi") == 1, "linh chi is added to the bag")
	check(str(g.toasts[-1]) == "Hái được Linh chi!", "toast 'Hái được Linh chi!' (got %s)" % g.toasts[-1])
	check(h.prompt(pos) == "", "the prompt is gone once the spot is picked")
	check(not h.interact(pos), "a picked spot can't be picked again the same day")
	var lan_pos: Vector3 = spots.lan_rung[0]
	check(h.interact(lan_pos), "F picks the orchid too")
	check(g.inventory.count("lan_rung") == 1, "lan rừng is added to the bag")
	check(str(g.toasts[-1]) == "Hái được Lan rừng!", "toast 'Hái được Lan rừng!' (got %s)" % g.toasts[-1])


func test_save_round_trip() -> void:
	var m = _load_mountains()
	if not m.ok:
		return
	var g := _make_game()
	var h := Herbs.new()
	h.game = g
	var spots: Dictionary = h._pick_spots(m)
	if spots.linh_chi.size() < 2:
		return
	for p in spots.linh_chi:
		h.linh_chi.append({"pos": p, "taken": false, "node": null})
	for p in spots.lan_rung:
		h.lan_rung.append({"pos": p, "taken": false, "node": null})
	g.day = 9
	h.regrow_check() # settle today's day, like scene.fruit_regrow_check() before a save
	h.interact(spots.linh_chi[1])
	var d: Dictionary = h.to_dict()
	check(d.day == 9 and 1 in d.linh_taken, "to_dict records today and the picked index")
	var h2 := Herbs.new()
	h2.game = g
	for p in spots.linh_chi:
		h2.linh_chi.append({"pos": p, "taken": false, "node": null})
	for p in spots.lan_rung:
		h2.lan_rung.append({"pos": p, "taken": false, "node": null})
	h2.from_dict(d)
	check(h2.linh_chi[1].taken and not h2.linh_chi[0].taken, "loading the same day keeps exactly that herb picked")
	g.day = 10
	h2.from_dict(d) # now a save from an earlier day (d.day == 9, today == 10)
	check(not h2.linh_chi[1].taken, "a save from an earlier day loads with the herb grown back")
