extends "res://tests/TestCase.gd"
# W1.13: the ten hook insertions all reach album_see through the one door
# AlbumActions.note(), and every source notes its own group (AC-07.1/07.2).
# Real objects with minimal stubs: Fishing._land_fish, Herbs.interact,
# Farming.perform harvest, SceneRebuilder._pick_fruit / _update_ambience /
# _update_life, Enemy._drop_loot, Enemies.spawn_swarm, CaveChests._on_events.
# Runs headless without assets/ (stub games carry the service).

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const AlbumActions = preload("res://game/core/actions/AlbumActions.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const Fishing = preload("res://game/life/activities/Fishing.gd")
const Herbs = preload("res://game/mountain/Herbs.gd")
const FarmingScript = preload("res://game/life/farm/Farming.gd")
const FarmRules = preload("res://game/life/farm/FarmRules.gd")
const PlayerStats = preload("res://game/PlayerStats.gd")
const EnemyScript = preload("res://game/Enemy.gd")
const EnemiesScript = preload("res://game/Enemies.gd")
const CaveChests = preload("res://game/cave2/CaveChests.gd")
const SceneRebuilder = preload("res://SceneRebuilder.gd")


class FakePlayerBody:
	extends RefCounted
	var global_position := Vector3.ZERO
	var velocity := Vector3.ZERO


class FakeFauna:
	extends RefCounted
	func add_bee(_b) -> void:
		pass
	func add(_e, _kind: String, _len: float, _tint, _scale: float) -> void:
		pass
	func play_once(_e, _clip: String, _t := 0.0) -> void:
		pass
	func remove(_e) -> void:
		pass


class StubCombat:
	extends Node
	var hittables: Array = []
	func register(h) -> void:
		hittables.append(h)
	func unregister(h) -> void:
		hittables.erase(h)


# A game stub every hook's caller can live with: a service wired to a real
# CoreState, a bag that really counts, and the few fields the touched code
# reads. Anything not declared here is fetched with .get() (null-safe) or not
# reached at all.
class StubGame:
	extends Node
	var service
	var inventory
	var stats = null
	var audio = null
	var player = FakePlayerBody.new()
	var enemies = null
	var combat = null
	var stimuli = null
	var player_skills = null
	var scene_root: Node3D = null
	var fishes: Array = []
	var toasts: Array = []
	# the bits of the real SceneRebuilder that Farming.perform and Enemy.setup
	# read directly (they are why the stub is a Node, not a RefCounted)
	var equipped := "tay_khong"
	var realism = null
	var player_rig := {}
	var heading_angle := 0.0
	var held_tool_meshes := {}

	func give_item(id: String, n: int, _toast := true) -> int:
		return inventory.add(id, n) if inventory != null else 0

	func _toast(msg: String, _priority := false) -> void:
		toasts.append(msg)

	func award_xp(_amount: int, _reason: String) -> void:
		pass

	func _ground_height(_x: float, _z: float, _ref := 0.0) -> float:
		return 0.0

	func _player_hand():
		return null


func _svc(game):
	var s = LocalService.new().setup(CoreState.new(), game.inventory)
	s.today = func() -> int: return 812
	AlbumActions.register(s)
	game.service = s
	return s


func _seen(svc, kind: String, id: String) -> bool:
	return svc.state.get_at("profile/album/%s/%s" % [kind, id], null) is Dictionary


# ---- (1) câu cá: _land_fish notes the species of the spot it was hooked at

func test_first_catch_and_second_catch() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var root := Node3D.new()
	tree.root.add_child(root)
	var g := StubGame.new()
	g.inventory = Inventory.new()
	root.add_child(g)
	var svc = _svc(g)
	var f = Fishing.new()
	f.game = g
	root.add_child(f)
	await tree.process_frame # the ring reads global positions
	f.species = "ca_loc"
	f.weight = 2.0
	f.spot = "canal"
	f._land_fish()
	check(_seen(svc, "ca", "ca_loc"), "the landed fish is noted")
	check(str(svc.state.get_at("profile/album/ca/ca_loc", {}).get("place", "")) == "kênh", "the place names the spot")
	check(int(svc.state.get_at("profile/album/ca/ca_loc", {}).get("day", -1)) == 812, "the day is the core day")
	tree.root.remove_child(root)
	root.free() # frees the game stub and the rod with it


func test_catch_with_a_full_bag_notes_nothing() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var root := Node3D.new()
	tree.root.add_child(root)
	var g := StubGame.new()
	g.inventory = null # give_item -> 0: the fish goes back
	root.add_child(g)
	var svc = _svc(g)
	var f = Fishing.new()
	f.game = g
	root.add_child(f)
	await tree.process_frame
	f.species = "ca_ro"
	f.weight = 0.2
	f.spot = "pond"
	f._land_fish()
	check(not _seen(svc, "ca", "ca_ro"), "a fish that never reached the bag is not met")
	tree.root.remove_child(root)
	root.free()


# ---- (2) hái herbs: interact notes the picked herb

func test_herb_pick_notes_linh_chi() -> void:
	var g := StubGame.new()
	g.inventory = Inventory.new()
	var svc = _svc(g)
	var h = Herbs.new()
	h.game = g
	h.linh_chi.append({"pos": Vector3(0.0, 1.0, 0.0), "taken": false, "node": null})
	check(h.interact(Vector3(0.0, 1.0, 0.5)), "picked")
	check(_seen(svc, "hoa", "linh_chi"), "linh chi noted")
	h.free()
	g.free()


func test_herb_with_a_full_bag_notes_nothing() -> void:
	var g := StubGame.new()
	g.inventory = null
	var svc = _svc(g)
	var h = Herbs.new()
	h.game = g
	h.lan_rung.append({"pos": Vector3(0.0, 1.0, 0.0), "taken": false, "node": null})
	h.interact(Vector3(0.0, 1.0, 0.5))
	check(not _seen(svc, "hoa", "lan_rung"), "nothing in the bag: not met")
	h.free()
	g.free()


# ---- (3) vườn nhà: a real hoe → plant → water → grow → harvest cycle

func test_farm_harvest_notes_the_crop() -> void:
	var g := StubGame.new()
	g.inventory = Inventory.new()
	g.stats = PlayerStats.new()
	var svc = _svc(g)
	var f = FarmingScript.new()
	f.setup(g)
	g.equipped = "cuoc"
	check(f.perform(0, "hoe", "cuoc").ok, "hoe")
	g.inventory.add("hat_cai", 2)
	check(f.perform(0, "plant", "hat_cai").ok, "plant")
	g.equipped = "binh_tuoi"
	check(f.perform(0, "water", "binh_tuoi").ok, "water")
	f.clock_offset += FarmRules.CROPS.cai.grow_s + 60
	f.advance_all()
	var res: Dictionary = f.perform(0, "harvest", "cai")
	check(res.ok, "harvest")
	check(_seen(svc, "hoa", "cai"), "the crop is noted")
	f.free()
	g.free()


# ---- (4) hái quả: _pick_fruit notes xoai

func test_fruit_pick_notes_xoai() -> void:
	var g := StubGame.new()
	g.inventory = Inventory.new()
	var svc = LocalService.new().setup(CoreState.new(), g.inventory)
	svc.today = func() -> int: return 812
	AlbumActions.register(svc)
	var sr = SceneRebuilder.new()
	sr.inventory = g.inventory
	sr.service = svc # note(self, ...) reads SceneRebuilder.service
	var node := Node3D.new()
	sr._pick_fruit({"node": node, "taken": false})
	check(_seen(svc, "hoa", "xoai"), "the mango is noted")
	node.free()
	sr.free()
	g.free()


# ---- (5) hạ thú có loot: only canh_hoa of the whole loot table is noted

func test_enemy_drop_notes_only_canh_hoa() -> void:
	var g := StubGame.new()
	g.inventory = Inventory.new()
	var svc = _svc(g)
	var e = EnemyScript.new()
	e.game = g
	e.cfg = {"loot": {"canh_hoa": 1, "nanh_soi": 2}}
	e._drop_loot()
	check(_seen(svc, "hoa", "canh_hoa"), "canh_hoa noted")
	check(not _seen(svc, "hoa", "nanh_soi"), "a non-album loot id is not noted")
	e.free()
	g.free()


# ---- (6) côn trùng: butterflies by colour / night, fireflies at night

func _butterfly(color: int) -> Dictionary:
	var left := Node3D.new()
	var right := Node3D.new()
	var node := Node3D.new()
	node.add_child(left)
	node.add_child(right)
	return {"node": node, "left": left, "right": right, "anchor": [0.0, 0.0], "phase": 0.0, "speed": 0.5, "r": 1.0, "color": color, "seen": false}


func test_butterfly_sight_by_colour_by_day() -> void:
	var g := StubGame.new()
	var svc = _svc(g)
	var sr = SceneRebuilder.new()
	sr.service = svc # note(self, ...) reads SceneRebuilder.service
	sr.player = CharacterBody3D.new()
	sr.firefly_group = Node3D.new()
	sr.ghost_group = Node3D.new()
	var ids := ["buom_vang", "buom_hong", "buom_trang", "buom_xanh"]
	for c in 4:
		sr.butterflies.append(_butterfly(c))
	sr._update_ambience(0.016, 0.0)
	for c in 4:
		check(_seen(svc, "con_trung", ids[c]), "colour %d noted (%s)" % [c, ids[c]])
		check(bool(sr.butterflies[c].seen), "once per butterfly")
	# far away: nothing more is noted (and no crash without new butterflies)
	sr._update_ambience(0.016, 1.0)
	sr.player.free()
	sr.free()
	g.free()


func test_butterfly_night_notes_buom_dem() -> void:
	var g := StubGame.new()
	var svc = _svc(g)
	var sr = SceneRebuilder.new()
	sr.service = svc # note(self, ...) reads SceneRebuilder.service
	sr.player = CharacterBody3D.new()
	sr.firefly_group = Node3D.new()
	sr.ghost_group = Node3D.new()
	sr.night = true
	sr.butterflies.append(_butterfly(0)) # vàng, but at night it is buom_dem
	sr._update_ambience(0.016, 0.0)
	check(_seen(svc, "con_trung", "buom_dem"), "night notes buom_dem")
	check(not _seen(svc, "con_trung", "buom_vang"), "the colour does not matter at night")
	# the night loop also notes đom đóm within 8 m
	sr.fireflies.append({"node": Node3D.new(), "anchor": [0.5, 0.5], "phase": 0.0, "speed": 0.3, "r": 0.5, "seen": false})
	sr._update_ambience(0.016, 1.0)
	check(_seen(svc, "con_trung", "dom_dom"), "the firefly is noted")
	sr.player.free()
	sr.free()
	g.free()


func test_butterfly_far_away_is_not_noted() -> void:
	var g := StubGame.new()
	var svc = _svc(g)
	var sr = SceneRebuilder.new()
	sr.service = svc # note(self, ...) reads SceneRebuilder.service
	sr.player = CharacterBody3D.new()
	sr.player.position = Vector3(500.0, 0.0, 500.0)
	sr.firefly_group = Node3D.new()
	sr.ghost_group = Node3D.new()
	sr.butterflies.append(_butterfly(1))
	sr._update_ambience(0.016, 0.0)
	check(not _seen(svc, "con_trung", "buom_hong"), "60 m away is not 'seen'")
	sr.player.free()
	sr.free()
	g.free()


func test_bee_sight_near_the_bee_tree() -> void:
	var g := StubGame.new()
	var svc = _svc(g)
	var sr = SceneRebuilder.new()
	sr.service = svc # note(self, ...) reads SceneRebuilder.service
	sr.player = CharacterBody3D.new()
	var bee_tree: Vector2 = sr.BEE_TREE
	sr.player.position = Vector3(bee_tree.x, 0.0, bee_tree.y) # under the tree itself
	sr.bees.append(Node3D.new())
	sr._update_life(0.016, 0.0)
	check(_seen(svc, "con_trung", "ong_mat"), "standing under the bee tree notes ong mật")
	check(sr._bee_seen, "once per session")
	sr.player.free()
	for b in sr.bees:
		b.free()
	sr.free()
	g.free()


# ---- (7) tổ ong vỡ: spawn_swarm notes ong_vo_to

func test_swarm_spawn_notes_ong_vo_to() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var root := Node3D.new()
	tree.root.add_child(root)
	var g := StubGame.new()
	g.inventory = Inventory.new()
	g.scene_root = root
	var svc = _svc(g)
	g.stats = PlayerStats.new()
	g.realism = {"fauna": FakeFauna.new()}
	var combat := StubCombat.new()
	root.add_child(combat)
	g.combat = combat
	var enemies_node = EnemiesScript.new()
	enemies_node.game = g
	enemies_node.combat = combat
	await tree.process_frame # the enemy reads global positions while spawning
	enemies_node.spawn_swarm(Vector3(0.0, 0.0, 0.0))
	check(_seen(svc, "con_trung", "ong_vo_to"), "the broken hive is noted")
	check(enemies_node.swarm_cool > 0.0, "the cooldown still runs")
	enemies_node.free()
	tree.root.remove_child(root)
	root.free() # frees the game stub, the combat stub and the swarm


# ---- (8) mở hòm: applied grants note only the tab's own ids

func test_chest_grant_notes_the_tab() -> void:
	var g := StubGame.new()
	var svc = _svc(g)
	var cc = CaveChests.new()
	cc.game = g
	# one batch = one request: the chest's own state write marks it a chest
	cc._on_events([
		{"type": "set", "path": "profile/flags/chests/c1", "value": {"opened": true}},
		{"type": "grant", "kind": "material", "id": "da_mau", "n": 2},
		{"type": "grant", "kind": "xu", "id": "", "n": 30},
		{"type": "grant", "kind": "page", "id": "dinh_than", "n": 1},
	])
	check(_seen(svc, "vat_pham_hang", "da_mau"), "the granted stone is noted")
	check(_seen(svc, "vat_pham_hang", "dinh_than"), "the granted page is noted")
	check(not _seen(svc, "vat_pham_hang", "sat_vun"), "what the chest did not give is not met")
	# the same grants without a chest write (a quest reward elsewhere) note nothing
	var g2 := StubGame.new()
	var svc2 = _svc(g2)
	var cc2 = CaveChests.new()
	cc2.game = g2
	cc2._on_events([{"type": "grant", "kind": "material", "id": "da_mau", "n": 2}])
	check(not _seen(svc2, "vat_pham_hang", "da_mau"), "a non-chest batch is not a chest")
	cc.free()
	cc2.free()
	g.free()
	g2.free()


# ---- (8b) the same batch words the diary line

func test_chest_grant_buffers_the_diary_line() -> void:
	var g := StubGame.new()
	var svc = _svc(g)
	preload("res://game/core/actions/DiaryActions.gd").register(svc)
	var cc = CaveChests.new()
	cc.game = g
	cc._on_events([
		{"type": "set", "path": "profile/flags/chests/c5", "value": {"opened": true}},
		{"type": "grant", "kind": "xu", "id": "", "n": 90},
		{"type": "grant", "kind": "page", "id": "dinh_than", "n": 1},
	])
	var buf: Dictionary = svc.state.get_at("profile/diary_day", {})
	check(str(buf.get("key", "")) == "opened_chest", "the chest opening buffers a diary line")
	var text: String = preload("res://game/core/DiaryRules.gd").render(buf)
	check(text.contains("nhận được 90 xu · 1 trang Định thân pháp."), "the loot is worded (%s)" % text)
	cc.free()
	g.free()


# ---- (9) tem: the new-day pulse re-derives the stamps

func test_new_day_pulse_runs_tem_sync() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var g := StubGame.new()
	var svc = _svc(g)
	# WorldPulse needs the real actions for world_new_day / quest_repair
	preload("res://game/core/actions/WorldActions.gd").register(svc)
	preload("res://game/core/actions/QuestActions.gd").register(svc)
	var pulse = preload("res://game/world/WorldPulse.gd").new()
	pulse.game = g
	await pulse._on_new_day()
	check(_seen(svc, "tem", "tem_khai_so"), "the day pulse granted tem_khai_so")
	pulse.free()
	g.free()
