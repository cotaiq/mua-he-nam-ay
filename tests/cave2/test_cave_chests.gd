extends "res://tests/TestCase.gd"
# The five locked chests of Hang Bí Mật (game/cave2/CaveChests.gd): built at the
# baked anchors, the lock in the rarity colour, the clue props of the
# combination lock, the prompt, opening through the puzzle host, the Chìa vạn
# năng (item, shop, chest_key end to end).

const CaveChests = preload("res://game/cave2/CaveChests.gd")
const SecretCave = preload("res://game/cave2/SecretCave.gd")
const Treasure = preload("res://game/mountain/Treasure.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const ChestActions = preload("res://game/core/actions/ChestActions.gd")
const ShopActions = preload("res://game/core/actions/ShopActions.gd")
const PuzzleRules = preload("res://game/core/PuzzleRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const Items = preload("res://game/life/shops/Items.gd")
const Shops = preload("res://game/life/shops/Shops.gd")

const SEED := 777
var fake_time := 5000000


class FakeHost:
	extends Node
	var opened_ids: Array = []
	var _is_open := false
	func is_open() -> bool:
		return _is_open
	func open(_g, id: String) -> void:
		opened_ids.append(id)


class FakeFx:
	extends RefCounted
	var bursts := 0
	func burst(_p, _c := Color.WHITE, _k := 1.0) -> void:
		bursts += 1


class FakeAudio:
	extends RefCounted
	var sfx: Array = []
	func play_sfx(n: String, _p = null) -> void:
		sfx.append(n)


class FakeGame:
	extends Node
	var secret_cave = null
	var service = null
	var inventory = null
	var realism = null
	var audio = FakeAudio.new()
	var fx = FakeFx.new()
	var puzzle_host = null
	var player_pos := Vector3(0.0, 0.0, 0.0)
	var toasts: Array = []
	var saved := 0
	var player = null
	func _toast(msg: String, _priority := false) -> void:
		toasts.append(msg)
	func save_now() -> void:
		saved += 1


# The fake player: CaveChests only reads global_position.
class Stand:
	extends RefCounted
	var global_position := Vector3.ZERO


func _make(seed := SEED) -> Array:
	var cave = SecretCave.new()
	check(cave.load_data(), "the bake loads")
	var g := FakeGame.new()
	g.secret_cave = cave
	g.inventory = Inventory.new()
	g.service = LocalService.new().setup(CoreState.new(), g.inventory)
	g.service.state.set_at("profile/seed", seed)
	g.service.today = func() -> int: return 7
	g.service.now = func() -> int: return fake_time
	ChestActions.register(g.service)
	ShopActions.register(g.service)
	g.player = Stand.new()
	g.puzzle_host = FakeHost.new()
	var cc = CaveChests.new()
	cc.setup(g)
	return [cc, g]


func _free(a: Array) -> void:
	(a[0] as Node).free()
	if a[1].puzzle_host != null:
		a[1].puzzle_host.free()
	a[1].secret_cave.free()
	(a[1] as Node).free()


func _anchor(cave, id: String) -> Dictionary:
	for a in cave.anchor("chests"):
		if str(a.id) == id:
			return a
	return {}


func _room(cave, id: String) -> Dictionary:
	for r in cave.meta.rooms:
		if str(r.id) == id:
			return r
	return {}


func _stand_at(a: Array, id: String, dist := 1.0) -> void:
	var cc = a[0]
	var p: Vector3 = cc.chest_pos(id)
	a[1].player.global_position = p + Vector3(0.0, 0.0, dist)


func _puzzle_for(id: String, attempt: int) -> Dictionary:
	var def: Dictionary = DataStore.table("chests").chests[id]
	return PuzzleRules.generate(str(def.puzzle), str(def.tier), [SEED, id, attempt])


func test_five_chests_at_the_anchors() -> void:
	var a := _make()
	var cc = a[0]
	var cave = a[1].secret_cave
	check(cc.chest_ids().size() == 5, "five chests (%d)" % cc.chest_ids().size())
	for id in ["c1", "c2", "c3", "c4", "c5"]:
		var an := _anchor(cave, id)
		var p: Vector3 = cc.chest_pos(id)
		check(Vector2(p.x - float(an.p[0]), p.z - float(an.p[2])).length() < 0.05, "%s at its anchor (%s)" % [id, p])
		var f: float = cave.floor_at(p.x, p.z)
		check(absf(p.y - f) < 0.05, "%s stands on the cave floor (%s vs %s)" % [id, p.y, f])
		check(cc.chest_node(id) != null, "%s has a node" % id)
	_free(a)


func test_chests_face_the_room_centre_back_to_the_wall() -> void:
	var a := _make()
	var cc = a[0]
	var cave = a[1].secret_cave
	for id in ["c1", "c2", "c3", "c4", "c5"]:
		var an := _anchor(cave, id)
		var room := _room(cave, str(an.room))
		var p: Vector3 = cc.chest_pos(id)
		var to := Vector3(float(room.c[0]) - p.x, 0.0, float(room.c[1]) - p.z)
		if to.length() < 0.5:
			continue
		# the chest's front is its local +z
		var front: Vector3 = (cc.chest_node(id) as Node3D).basis * Vector3.BACK
		front.y = 0.0
		check(front.normalized().dot(to.normalized()) > 0.98, "%s faces the centre of %s (dot %.2f)" % [id, an.room, front.normalized().dot(to.normalized())])
	_free(a)


func test_lock_glows_in_the_rarity_colour() -> void:
	var a := _make()
	var cc = a[0]
	var want := {"c1": "#e8e8e8", "c2": "#6fcf5a", "c5": "#4aa3ff"}
	for id in want:
		var lock = cc.lock_body(id)
		check(lock != null, "%s has a lock" % id)
		if lock == null:
			continue
		var m: StandardMaterial3D = lock.material_override
		check(m.emission_enabled, "%s lock glows" % id)
		var col := Color(str(want[id]))
		check(absf(m.emission.r - col.r) < 0.02 and absf(m.emission.g - col.g) < 0.02 and absf(m.emission.b - col.b) < 0.02, "%s lock in the rarity colour (%s)" % [id, m.emission])
		check(cc.lock_root(id).visible, "%s lock is shown" % id)
	_free(a)


func test_an_opened_chest_has_its_lid_up_and_no_lock() -> void:
	var g := _make_opened()
	var cc = g[0]
	check(cc.is_opened("c1") and not cc.is_opened("c2"), "c1 opened, c2 not")
	var lid: Node3D = cc.chest_node("c1").get_meta("lid")
	check(absf(lid.rotation_degrees.x - (-108.0)) < 0.5, "c1's lid is up (%s)" % lid.rotation_degrees.x)
	check(not cc.lock_root("c1").visible, "c1 has no lock")
	var lid2: Node3D = cc.chest_node("c2").get_meta("lid")
	check(absf(lid2.rotation_degrees.x) < 0.5 and cc.lock_root("c2").visible, "c2 shut and locked")
	_stand_at(g, "c1")
	check(cc.prompt() == "", "nothing to do at an open chest")
	check(not cc.interact(), "interact refuses an open chest")
	_free(g)


func _make_opened() -> Array:
	var cave = SecretCave.new()
	cave.load_data()
	var g := FakeGame.new()
	g.secret_cave = cave
	g.inventory = Inventory.new()
	g.service = LocalService.new().setup(CoreState.new(), g.inventory)
	g.service.state.set_at("profile/seed", SEED)
	g.service.now = func() -> int: return fake_time
	ChestActions.register(g.service)
	g.service.state.set_at("profile/flags/chests/c1", {"opened": true, "attempt": 0, "locked_until": 0})
	g.player = Stand.new()
	g.puzzle_host = FakeHost.new()
	var cc = CaveChests.new()
	cc.setup(g)
	return [cc, g]


func test_prompts() -> void:
	var a := _make()
	var cc = a[0]
	var g = a[1]
	g.player.global_position = Vector3(0.0, 0.0, 0.0)
	check(cc.prompt() == "", "no prompt far away")
	_stand_at(a, "c1", 1.0)
	check(cc.prompt() == "E · Mở khóa hòm (Chuông đá nhớ nhịp)", "c1 prompt (%s)" % cc.prompt())
	_stand_at(a, "c2", 1.5)
	check(cc.prompt() == "E · Mở khóa hòm (Khóa số xoay)", "c2 prompt (%s)" % cc.prompt())
	_stand_at(a, "c2", 2.6)
	check(cc.prompt() == "", "no prompt beyond 2 m")
	# a key: only thuong / tot chests say so
	g.inventory.add("chia_van_nang", 1)
	_stand_at(a, "c2", 1.5)
	check(cc.prompt() == "E · Mở khóa hòm (Khóa số xoay) · F · Dùng Chìa vạn năng", "c2 with a key (%s)" % cc.prompt())
	_stand_at(a, "c5", 1.5)
	check(cc.prompt() == "E · Mở khóa hòm (Nối ống dẫn nước)", "c5 is hiem: no key text (%s)" % cc.prompt())
	g.inventory.remove("chia_van_nang", 1)
	# a wrong answer locks it: the countdown, then it is open again
	var wrong: Dictionary = g.service.request_now("chest_try", {"id": "c1", "answer": [9, 9, 9, 9]})
	check(not wrong.ok, "a wrong answer")
	_stand_at(a, "c1", 1.0)
	check(cc.prompt() == "Hòm đang khóa (60 giây)", "locked prompt (%s)" % cc.prompt())
	fake_time += 25
	check(cc.prompt() == "Hòm đang khóa (35 giây)", "counts down (%s)" % cc.prompt())
	g.inventory.add("chia_van_nang", 1)
	check(cc.prompt() == "Hòm đang khóa (35 giây) · F · Dùng Chìa vạn năng", "a key ignores the lock (%s)" % cc.prompt())
	fake_time += 40
	check(cc.prompt().begins_with("E · Mở khóa hòm"), "unlocked again (%s)" % cc.prompt())
	fake_time -= 65
	_free(a)


func test_interact_is_synchronous_and_asks_the_host() -> void:
	var a := _make()
	var cc = a[0]
	var g = a[1]
	g.player.global_position = Vector3(0.0, 0.0, 0.0)
	check(not cc.interact(), "nothing near: false")
	_stand_at(a, "c4", 1.2)
	check(cc.interact(), "interact took E")
	check(g.puzzle_host.opened_ids == ["c4"], "the host was asked to open c4 (%s)" % [g.puzzle_host.opened_ids])
	g.puzzle_host._is_open = true
	check(cc.interact() and g.puzzle_host.opened_ids.size() == 1, "while a panel is up E only takes the key")
	_free(a)


# --- the combination lock's clue props (c2) ---

func _sum(arr: Array) -> int:
	var s := 0
	for v in arr:
		s += int(v)
	return s


func test_c2_clues_count_the_digits() -> void:
	var a := _make()
	var cc = a[0]
	var full := _puzzle_for("c2", 0)
	var props: Array = cc.clue_nodes("c2", true)
	check(props.size() == _sum(full._solution), "true props = sum of the digits (%d vs %d)" % [props.size(), _sum(full._solution)])
	# per digit: the group with that order has exactly that many props
	for i in full._solution.size():
		var n := 0
		for p in props:
			if int(p.get_meta("clue").order) == i:
				n += 1
		check(n == int(full._solution[i]), "digit %d: %d props (want %d)" % [i, n, full._solution[i]])
	var all: Array = cc.clue_nodes("c2", false)
	var decoys := all.size() - props.size()
	var want_decoys := 0
	for c in full._clues:
		if not bool(c["true"]):
			want_decoys += int(c.count)
	check(decoys == want_decoys and decoys > 0, "decoy props are separate (%d, want %d)" % [decoys, want_decoys])
	_free(a)


func test_c2_true_clues_in_its_room_decoys_elsewhere() -> void:
	var a := _make()
	var cc = a[0]
	var cave = a[1].secret_cave
	var room := _room(cave, "kho_nho")
	var c := Vector2(float(room.c[0]), float(room.c[1]))
	for p in cc.clue_nodes("c2", true):
		var at: Vector3 = p.get_meta("clue").at
		var q := Vector2(at.x, at.z)
		check(q.distance_to(c) < 4.5, "a true prop stays in kho_nho (%.1f from the centre)" % q.distance_to(c))
		check(str(p.get_meta("clue").room) == "kho_nho", "tagged with its room")
	for p in cc.clue_nodes("c2", false):
		var m: Dictionary = p.get_meta("clue")
		if bool(m["true"]):
			continue
		check(str(m.room) != "kho_nho", "a decoy is in another room (%s)" % m.room)
		var r2 := _room(cave, str(m.room))
		var at2: Vector3 = m.at
		var q2 := Vector2(at2.x, at2.z)
		check(q2.distance_to(Vector2(float(r2.c[0]), float(r2.c[1]))) < 5.0, "a decoy sits in its room")
	_free(a)


func test_c2_carved_numerals_and_props_of_each_kind() -> void:
	var a := _make()
	var cc = a[0]
	var full := _puzzle_for("c2", 0)
	var numerals: Array = cc.numerals("c2")
	check(numerals.size() == int(full.digits), "one numeral per digit (%d)" % numerals.size())
	var want: Array = ["I", "II", "III", "IV"]
	for i in numerals.size():
		check(str(numerals[i]) == want[i], "numeral %d is %s" % [i, want[i]])
	check(cc.roman(9) == "IX" and cc.roman(5) == "V" and cc.roman(1) == "I", "roman()")
	var kinds := {}
	for p in cc.clue_nodes("c2", false):
		kinds[str(p.get_meta("clue").prop)] = true
	for c in full._clues:
		check(kinds.has(str(c.prop)), "props of kind %s exist" % c.prop)
	_free(a)


func test_c2_clues_are_rebuilt_when_the_attempt_changes() -> void:
	var a := _make()
	var cc = a[0]
	var g = a[1]
	var first: Array = cc.clue_nodes("c2", true)
	var sum0 := first.size()
	check(sum0 == _sum(_puzzle_for("c2", 0)._solution), "attempt 0 props")
	var wrong: Dictionary = g.service.request_now("chest_try", {"id": "c2", "answer": [0, 0, 0, 0]})
	check(not wrong.ok and wrong.error == "wrong", "a wrong answer")
	var again: Array = cc.clue_nodes("c2", true)
	var want := _sum(_puzzle_for("c2", 1)._solution)
	check(again.size() == want, "attempt 1 props follow the new code (%d vs %d)" % [again.size(), want])
	# the old nodes are gone
	for p in first:
		check(not is_instance_valid(p) or p.is_queued_for_deletion() or p.get_parent() == null, "the old prop is gone")
	_free(a)


func test_other_chests_have_no_clue_props() -> void:
	var a := _make()
	var cc = a[0]
	for id in ["c1", "c3", "c4", "c5"]:
		check(cc.clue_nodes(id, false).is_empty(), "%s has no clue props" % id)
	_free(a)


# --- the key ---

func test_key_item_and_shop() -> void:
	check(Items.has("chia_van_nang"), "the item exists")
	var d: Dictionary = Items.DATA["chia_van_nang"]
	check(str(d.name) == "Chìa vạn năng" and int(d.stack) == 3 and int(d.price) == 150 and str(d.kind) == "tool", "item row")
	check(str(d.desc) == "Mở ngay một hòm Thường hoặc Tốt.", "item description")
	var sold := false
	for def in Shops.DEFS:
		if str(def.id) == "tap_hoa" and "chia_van_nang" in def.sells:
			sold = true
	check(sold, "sold at the village grocery")
	# buying it through the service
	var inv := Inventory.new()
	inv.coins = 400
	var s = LocalService.new().setup(CoreState.new(), inv)
	s.today = func() -> int: return 7
	ShopActions.register(s)
	var r: Dictionary = s.request_now("shop_buy", {"shop": "tap_hoa", "id": "chia_van_nang", "n": 1, "discount": 1.0})
	check(r.ok, "buys a key (%s)" % r.error)
	check(inv.count("chia_van_nang") == 1 and inv.coins < 400 and inv.coins >= 400 - 200, "a key for about 150 xu (%d keys, %d xu left)" % [inv.count("chia_van_nang"), inv.coins])
	# kind "tool" (the brief): one at a time, and not while one is in the bag
	check(s.request_now("shop_buy", {"shop": "tap_hoa", "id": "chia_van_nang", "n": 1, "discount": 1.0}).error == "owned", "not a second while one is held")


func test_the_key_opens_a_chest_end_to_end() -> void:
	var a := _make()
	var cc = a[0]
	var g = a[1]
	_stand_at(a, "c2", 1.0)
	check(not cc.use_key(), "no key: F is left to the flashlight")
	g.inventory.add("chia_van_nang", 2)
	check(cc.use_key(), "F with a key took the press")
	check(g.inventory.count("chia_van_nang") == 1, "one key spent (%d)" % g.inventory.count("chia_van_nang"))
	check(bool(g.service.state.get_at("profile/flags/chests/c2/opened")), "c2 open in the state")
	check(cc.is_opened("c2"), "the chest node followed")
	var lid: Node3D = cc.chest_node("c2").get_meta("lid")
	check(absf(lid.rotation_degrees.x - (-108.0)) < 0.5, "c2's lid is up")
	check(not cc.lock_root("c2").visible, "no lock any more")
	check(g.fx.bursts == 1 and g.audio.sfx == ["chest_open"], "burst and sound once (%d, %s)" % [g.fx.bursts, g.audio.sfx])
	check(g.saved >= 1, "saved")
	check(cc.prompt() == "", "nothing left at c2")
	check(not cc.use_key(), "F does nothing at an open chest")
	# a rare chest wants the puzzle
	_stand_at(a, "c5", 1.0)
	check(not cc.use_key(), "hiem chest: the key is refused, F is not taken")
	check(g.inventory.count("chia_van_nang") == 1, "key kept")
	_free(a)


func test_a_solved_puzzle_shows_at_the_chest() -> void:
	var a := _make()
	var cc = a[0]
	var g = a[1]
	_stand_at(a, "c1", 3.0)
	var r: Dictionary = g.service.request_now("chest_try", {"id": "c1", "answer": _puzzle_for("c1", 0)._sequence})
	check(r.ok, "solved (%s)" % r.error)
	check(cc.is_opened("c1"), "the chest opens by itself when its state does")
	check(g.fx.bursts == 1, "one burst")
	_free(a)


# --- fix round 1 ---

func _digit_sum_for(seed: int, attempt := 0) -> int:
	var def: Dictionary = DataStore.table("chests").chests["c2"]
	return _sum(PuzzleRules.generate(str(def.puzzle), str(def.tier), [seed, "c2", attempt])._solution)


func test_clues_follow_a_seed_that_changes_after_setup() -> void:
	# SceneRebuilder loads the save after _cave_setup, which replaces profile/seed
	var a := _make(SEED)
	var cc = a[0]
	var g = a[1]
	var other := SEED
	for cand in range(1, 200):
		if cand != SEED and _digit_sum_for(cand) != _digit_sum_for(SEED):
			other = cand
			break
	check(other != SEED, "found a seed with another digit sum")
	check(cc.clue_nodes("c2", true).size() == _digit_sum_for(SEED), "props of the first seed")
	g.service.state.set_at("profile/seed", other)
	cc._process(0.6) # the poll
	check(cc.clue_nodes("c2", true).size() == _digit_sum_for(other), "props regenerate for the new seed (%d vs %d)" % [cc.clue_nodes("c2", true).size(), _digit_sum_for(other)])
	var def: Dictionary = DataStore.table("chests").chests["c2"]
	var full := PuzzleRules.generate(str(def.puzzle), str(def.tier), [other, "c2", 0])
	for i in full._solution.size():
		var n := 0
		for p in cc.clue_nodes("c2", true):
			if int(p.get_meta("clue").order) == i:
				n += 1
		check(n == int(full._solution[i]), "new seed, digit %d: %d props (want %d)" % [i, n, full._solution[i]])
	_free(a)


func test_a_loaded_open_chest_is_posed_not_replayed() -> void:
	var a := _make()
	var cc = a[0]
	var g = a[1]
	_stand_at(a, "c2", 1.0)
	# a save is loaded: the core state changes without any event
	g.service.state.set_at("profile/flags/chests/c2", {"opened": true, "attempt": 0, "locked_until": 0})
	cc._process(0.6)
	check(cc.is_opened("c2"), "the chest follows the loaded state")
	var lid: Node3D = cc.chest_node("c2").get_meta("lid")
	check(absf(lid.rotation_degrees.x - (-108.0)) < 0.5, "lid up")
	check(g.fx.bursts == 0 and g.audio.sfx.is_empty() and g.saved == 0, "no burst, sound or save (%d, %s, %d)" % [g.fx.bursts, g.audio.sfx, g.saved])
	_free(a)


func test_markers_are_low_or_on_the_wall() -> void:
	var a := _make()
	var cc = a[0]
	var cave = a[1].secret_cave
	var root: Node = cc.recs["c2"].clues
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh is BoxMesh:
			check((mi.mesh as BoxMesh).size.y <= 0.3, "no tall free-standing slab (%s)" % [(mi.mesh as BoxMesh).size])
	# every numeral is a dark Label3D: on a wall at eye height, or lying on a low stone
	var labels: Array = root.find_children("*", "Label3D", true, false)
	check(labels.size() == 4, "one numeral per digit (%d)" % labels.size())
	for l in labels:
		check(l.modulate.r < 0.1 and l.modulate.g < 0.1, "carved dark")
	# a marker stone is sunk into the floor and does not tilt
	for n in root.find_children("Đá đánh dấu", "Node3D", true, false):
		var f: float = cave.floor_at(n.position.x, n.position.z)
		check(absf(n.rotation.x) < 0.001 and absf(n.rotation.z) < 0.001, "flat")
		check(n.position.y - 0.05 <= f + 0.09, "sunk into the floor (%s vs %s)" % [n.position.y, f])
	_free(a)


func test_numerals_sit_on_pale_plaques_beside_the_tally() -> void:
	# plan 4b I2: a carved numeral is on its own pale round plaque, so it cannot be
	# read as one more groove; on a wall it is level with the tally row, not above it
	for sd in [SEED, 3, 11, 29, 57]:
		var a := _make(sd)
		var cc = a[0]
		var root: Node = cc.recs["c2"].clues
		var labels: Array = root.find_children("*", "Label3D", true, false)
		for l in labels:
			var plaque: Node = l.get_parent()
			check(str(plaque.name).begins_with("Bảng số"), "seed %d: the numeral sits on a plaque (%s)" % [sd, plaque.name])
			var disc: MeshInstance3D = plaque.get_node_or_null("Bảng số") as MeshInstance3D
			check(disc != null and disc.mesh is CylinderMesh, "seed %d: a round plaque" % sd)
			if disc != null:
				var col: Color = (disc.material_override as StandardMaterial3D).albedo_color
				check(col.r > 0.6 and col.g > 0.6, "seed %d: pale, lighter than the dark grooves" % sd)
			check(plaque.get_node_or_null("Viền số") != null, "seed %d: with a rim" % sd)
		# a wall numeral next to a tally is level with it (the plaque is not above the grooves)
		for grp in root.get_children():
			var notch_y := NAN
			var plaque_y := NAN
			for n in grp.find_children("Vạch khắc", "Node3D", true, false):
				notch_y = n.position.y
			for p in grp.get_children():
				if str(p.name).begins_with("Bảng số"):
					plaque_y = p.position.y
			if not is_nan(notch_y) and not is_nan(plaque_y):
				check(absf(notch_y - plaque_y) < 0.05, "seed %d: level with the tally (%.2f vs %.2f)" % [sd, notch_y, plaque_y])
		_free(a)


func test_bats_hang_within_reach_with_eyes() -> void:
	var seed_bat := -1
	for cand in range(1, 300):
		var cl: Array = PuzzleRules.generate("khoa_so", "tot", [cand, "c2", 0])._clues
		for c in cl:
			if bool(c["true"]) and str(c.prop) == "bat":
				seed_bat = cand
		if seed_bat > 0:
			break
	check(seed_bat > 0, "a seed with a bat clue")
	var a := _make(seed_bat)
	var cc = a[0]
	var cave = a[1].secret_cave
	var bats := 0
	for p in cc.clue_nodes("c2", false):
		if str(p.get_meta("clue").prop) != "bat":
			continue
		bats += 1
		var f: float = cave.floor_at(p.position.x, p.position.z)
		check(p.position.y - f <= 3.05 and p.position.y - f > 1.5, "a bat perches about 3 m up (%.2f)" % (p.position.y - f))
		var eyes := 0
		for c in p.get_children():
			if str(c.name).begins_with("Mắt") and (c.material_override as StandardMaterial3D).emission_enabled:
				eyes += 1
		check(eyes == 2, "two glowing eyes (%d)" % eyes)
	check(bats > 0, "bats were placed")
	_free(a)


func test_wall_numerals_do_not_overlap() -> void:
	# several seeds: no two carved numerals within a metre of each other on the wall
	for sd in [SEED, 3, 11, 29, 57]:
		var a := _make(sd)
		var cc = a[0]
		var labels: Array = (cc.recs["c2"].clues as Node).find_children("*", "Label3D", true, false)
		var pts: Array = []
		for l in labels:
			if l.has_meta("wall_pos"): # a numeral on a wall (the others lie on a stone)
				pts.append(l.get_meta("wall_pos"))
		for i in pts.size():
			for j in range(i + 1, pts.size()):
				var d := Vector2(pts[i].x - pts[j].x, pts[i].z - pts[j].z).length()
				check(d >= 1.0, "seed %d: two wall numerals %.2f m apart" % [sd, d])
		_free(a)
