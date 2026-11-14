extends "res://tests/TestCase.gd"
# Wave 4, Task 4: the treasure chain (game/life/TreasureRules.gd and
# game/mountain/Treasure.gd) and Hang Dơi's geometry (game/mountain/Cave.gd).

const Rules = preload("res://game/life/shops/TreasureRules.gd")
const Treasure = preload("res://game/mountain/Treasure.gd")
const Cave = preload("res://game/mountain/Cave.gd")
const Mountains = preload("res://RealismMountains.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const Items = preload("res://game/life/shops/Items.gd")
const Tools = preload("res://game/life/Tools.gd")
const Shops = preload("res://game/life/shops/Shops.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const TreasureActions = preload("res://game/core/actions/TreasureActions.gd")


class FakeSkills:
	extends Node
	var clips: Array = []
	func play_clip(a: String, _b: float) -> void:
		clips.append(a)


class FakeGame:
	extends Node
	var audio = null # AudioManager stub: absent by default, like a real Node before AudioManager.setup()
	var inventory
	var player_skills
	var player = null
	var core = CoreState.new()
	var service
	var heading_angle := 0.0
	var toasts: Array = []
	func _toast(msg: String, _priority := false) -> void:
		toasts.append(msg)
	func give_item(id: String, n: int, _toast_it := true) -> int:
		return inventory.add(id, n)


func _fake_treasure() -> Array:
	var g := FakeGame.new()
	g.inventory = Inventory.new()
	g.inventory.coins = 0
	g.player_skills = FakeSkills.new()
	g.service = LocalService.new().setup(g.core, g.inventory)
	g.service.today = func() -> int: return 5
	TreasureActions.register(g.service)
	var t := Treasure.new()
	t.game = g
	for i in 3:
		var root := Node3D.new()
		var lid := Node3D.new()
		var loot := Node3D.new()
		var glow := OmniLight3D.new()
		root.add_child(lid)
		root.add_child(loot)
		root.add_child(glow)
		t.chests.append({"pos": Vector3(i * 50.0, 0.0, 0.0), "facing": Vector3.BACK, "node": root, "lid": lid, "loot": loot, "glow": glow})
	return [t, g]


func test_chain_order() -> void:
	var opened := Rules.fresh()
	check(opened.size() == 3, "three chests")
	check(Rules.next_chest(opened) == 0, "the chain starts at the cave chest")
	check(Rules.can_open(opened, 0), "chest 1 opens first")
	check(not Rules.can_open(opened, 1), "chest 2 is locked before chest 1")
	check(not Rules.can_open(opened, 2), "chest 3 is locked before chest 1")
	check(Rules.open(opened, 2).is_empty(), "opening chest 3 out of order pays nothing")
	check(not opened[2], "...and leaves it closed")
	check(not Rules.open(opened, 0).is_empty(), "chest 1 opens")
	check(Rules.next_chest(opened) == 1, "then the chain points at chest 2")
	check(Rules.can_open(opened, 1) and not Rules.can_open(opened, 2), "chest 2 opens next, chest 3 still locked")
	Rules.open(opened, 1)
	check(Rules.next_chest(opened) == 2, "then chest 3")
	var last := Rules.open(opened, 2)
	check(bool(last.get("last", false)), "chest 3 is the last")
	check(Rules.next_chest(opened) == -1, "all open: no next chest")


func test_no_double_open() -> void:
	var opened := Rules.fresh()
	var first := Rules.open(opened, 0)
	var second := Rules.open(opened, 0)
	check(not first.is_empty(), "the first open pays")
	check(second.is_empty(), "a second open of the same chest pays nothing")
	check(not Rules.can_open(opened, 0), "an open chest can't be opened again")


func test_fragments_point_along_the_chain() -> void:
	var opened := Rules.fresh()
	check(Rules.hint_for(0) != "" and "Hang Dơi" in Rules.hint_for(0), "the first fragment (at the cave sign) points into the cave")
	var r0 := Rules.open(opened, 0)
	check(int((r0.items as Dictionary).get("manh_ban_do", 0)) == 1 and str(r0.hint) == Rules.hint_for(1), "chest 1 holds the fragment to chest 2")
	var r1 := Rules.open(opened, 1)
	check(int((r1.items as Dictionary).get("manh_ban_do", 0)) == 1 and str(r1.hint) == Rules.hint_for(2), "chest 2 holds the fragment to chest 3")
	var r2 := Rules.open(opened, 2)
	check(int((r2.items as Dictionary).get("mu_coi", 0)) == 1 and str(r2.hint) == "", "chest 3 holds the mũ cối and no more fragments")
	for c in Rules.CHESTS:
		check(int(c.coins) >= 50 and int(c.coins) <= 120, "%s pays 50-120 xu (%d)" % [c.name, int(c.coins)])
		for id in c.items:
			check(Items.has(id), "%s's %s is a real item" % [c.name, id])
	check(str(Items.DATA["mu_coi"].kind) == "cosmetic", "mu_coi is a cosmetic")
	check(not bool(Items.DATA["manh_ban_do"].get("sellable", true)), "map fragments can't be sold")


func test_compass_target_is_rough_but_close() -> void:
	for i in 3:
		var c := Vector3(10.0 * i, 5.0, -20.0 * i)
		var t := Rules.fuzzy_target(c, i)
		var d := Vector2(t.x - c.x, t.z - c.z).length()
		check(d > 2.0 and d <= 15.0, "chest %d: the compass points within 15 m of it, not at it (%.1f m)" % [i, d])
		check(t.is_equal_approx(Rules.fuzzy_target(c, i)), "the fuzzy target is fixed")


func test_save_roundtrip_and_old_saves() -> void:
	var opened := Rules.fresh()
	Rules.open(opened, 0)
	var d := Rules.to_dict(opened, true, false)
	var back := Rules.from_dict(JSON.parse_string(JSON.stringify(d)))
	check(back.opened == [true, false, false], "opened chests round-trip (%s)" % str(back.opened))
	check(back.sign_taken and not back.helmet_on, "the sign fragment and helmet flags round-trip")
	var old := Rules.from_dict({})
	check(old.opened == [false, false, false] and not old.sign_taken and old.helmet_on, "an old save: nothing opened, the fragment still at the sign, the helmet worn once owned")


func test_treasure_node_opens_once_and_uses_the_fragment() -> void:
	var pair := _fake_treasure()
	var t = pair[0]
	var g = pair[1]
	g.inventory.add("manh_ban_do", 1)
	var r: Dictionary = await t.open_chest(0)
	check(not r.is_empty(), "chest 1 opens")
	check(g.inventory.coins == 60, "chest 1 pays 60 xu (%d)" % g.inventory.coins)
	check(g.inventory.count("manh_ban_do") == 1, "the used fragment is swapped for the next one (%d)" % g.inventory.count("manh_ban_do"))
	check(g.inventory.count("lan_rung") == 1, "chest 1 also holds a lan rừng")
	check("Chest_Open" in g.player_skills.clips, "opening plays the Chest_Open clip")
	check(is_equal_approx(t.chests[0].lid.rotation_degrees.x, -108.0), "the lid is up")
	var again: Dictionary = await t.open_chest(0)
	check(again.is_empty() and g.inventory.coins == 60, "no double open: nothing more paid (%d)" % g.inventory.coins)
	check((await t.open_chest(2)).is_empty() and g.inventory.coins == 60, "chest 3 stays locked until chest 2 is open")
	await t.open_chest(1)
	await t.open_chest(2)
	check(g.inventory.has("mu_coi"), "the last chest gives the mũ cối")
	check(not g.inventory.has("manh_ban_do"), "no fragment left once every chest is open")
	var d: Dictionary = t.to_dict()
	var t2 = _fake_treasure()[0]
	t2.from_dict(d)
	check(t2.opened == [true, true, true], "the opened chests load back")
	check((await t2.open_chest(1)).is_empty(), "a loaded open chest can't pay again")


func test_flashlight_is_a_bag_tool_sold_at_tap_hoa() -> void:
	check("den_pin" in Tools.CYCLE, "den_pin is in the tool cycle")
	var inv := Inventory.new()
	check(not ("den_pin" in Tools.available(inv, false)), "not available until owned")
	inv.add("den_pin", 1)
	check("den_pin" in Tools.available(inv, false), "available once in the bag")
	check(Tools.next("binh_tuoi", ["tay_khong", "binh_tuoi", "den_pin"]) == "den_pin", "cycles after the watering can")
	check(str(Items.DATA["den_pin"].kind) == "tool" and int(Items.DATA["den_pin"].price) == 30, "den_pin is a 30 xu tool")
	check("den_pin" in Shops.DEFS[2].sells and str(Shops.DEFS[2].id) == "tap_hoa", "Tạp hóa Cô Lan sells the flashlight")


func _cave() -> Node3D:
	var m = Mountains.new(null)
	if not m.load_data():
		return null
	var c = Cave.new()
	c.plan(m)
	return c


func test_cave_layout() -> void:
	var c = _cave()
	check(c != null and c.ok, "the cave plans on the heightfield")
	if c == null or not c.ok:
		return
	check(c.end_s >= 60.0 and c.end_s <= 92.0, "the tunnel is about 60-90 m long (%.1f)" % c.end_s)
	var ch: Vector2 = c.big_chamber_floor()
	check(ch.x >= 14.0 and ch.y >= 14.0, "the big chamber's flat floor is at least 14 m across both ways (%.1f x %.1f)" % [ch.x, ch.y])
	var mid: Vector3 = c.big_chamber_center()
	var f0: float = c.ground_at(mid.x, mid.z, mid.y + 0.5)
	for off in [Vector2(-6, 0), Vector2(6, 0), Vector2(0, -6), Vector2(0, 6), Vector2(4, 4)]:
		var p: Vector3 = mid + c.right * off.x + c.tangent_at(62.0) * off.y
		near(c.ground_at(p.x, p.z, mid.y + 0.5), f0, "the big chamber floor is flat at %s" % off, 0.05)
	check(c.cover_min > 0.4, "past the mouth the tunnel never breaks the surface (least rock %.2f m at s %.1f)" % [c.cover_min, c.cover_at])
	# the mouth sits at the foot of a real cliff
	var above: Vector3 = c.mouth + c.fwd * 2.5
	check(c.mtn.height(above.x, above.z) - c.floor0 > 4.0, "the mouth opens at the foot of a cliff (%.1f m face)" % (c.mtn.height(above.x, above.z) - c.floor0))
	# walkable: no step along the floor steeper than a gentle ramp
	var prev: float = c.floor_s(0.0)
	var worst := 0.0
	var s := 0.5
	while s < c.end_s - 3.0:
		var fl: float = c.floor_s(s)
		worst = maxf(worst, absf(fl - prev) / 0.5)
		prev = fl
		s += 0.5
	check(worst < 0.2, "the tunnel floor is gentle (worst grade %.2f)" % worst)
	c.free()


func test_cave_walls_face_inward() -> void:
	var c = _cave()
	if c == null or not c.ok:
		return
	var mat: ShaderMaterial = c._rock_material(null)
	c._build_tube(mat)
	var checked_floor := 0
	var checked_roof := 0
	var bad := 0
	for mi in c.tube_meshes:
		if str(mi.name) == "Cave lip":
			continue
		var arr: Array = mi.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		for k in range(0, verts.size(), 7):
			var q: Vector3 = c.local(verts[k])
			var pr: Vector2 = c.profile(q.x)
			if q.x < Cave.HOLE_END + 1.0 or q.x > c.end_s - 4.0:
				continue
			if q.z < 0.05 and absf(q.y) < pr.x * 0.5:
				checked_floor += 1
				if nrm[k].y < 0.6:
					bad += 1
			elif q.z > pr.y * (1.0 + Cave.K_CUT) * 0.85 and absf(q.y) < pr.x * 0.3:
				checked_roof += 1
				if nrm[k].y > -0.6:
					bad += 1
	check(checked_floor > 100 and checked_roof > 50, "sampled floor and roof vertices (%d, %d)" % [checked_floor, checked_roof])
	check(bad == 0, "floor normals point up and roof normals down, into the tunnel (%d wrong)" % bad)
	# the rock lip faces out of the mountain
	for mi in c.tube_meshes:
		if str(mi.name) != "Cave lip":
			continue
		var arr2: Array = mi.mesh.surface_get_arrays(0)
		var v2: PackedVector3Array = arr2[Mesh.ARRAY_VERTEX]
		var n2: PackedVector3Array = arr2[Mesh.ARRAY_NORMAL]
		var up_ok := 0
		var up_n := 0
		for k in v2.size():
			var q2: Vector3 = c.local(v2[k])
			if q2.x > 1.0 and q2.x < 3.5 and absf(q2.y) < 0.6 and q2.z > 3.0:
				up_n += 1
				if n2[k].y > 0.5:
					up_ok += 1
		check(up_n > 0 and up_ok == up_n, "the lip's top faces up, out of the rock (%d/%d)" % [up_ok, up_n])
	c.free()


func test_side_trail_reaches_the_mouth() -> void:
	var c = _cave()
	if c == null or not c.ok:
		return
	var tr: Array = c.find_side_trail()
	check(tr.size() > 20, "a side trail is found (%d points)" % tr.size())
	if tr.is_empty():
		return
	var start: Vector3 = tr[0]
	var end: Vector3 = tr[tr.size() - 1]
	var from_path := INF
	for p in c.mtn.trail:
		from_path = minf(from_path, Vector2(p.x - start.x, p.z - start.z).length())
	check(from_path < 1.5, "it leaves from the footpath (%.1f m)" % from_path)
	check(Vector2(end.x - c.apron_point().x, end.z - c.apron_point().z).length() < 1.5, "it ends on the mouth's apron")
	c.free()


func test_treasure_node_mirrors_the_service_state() -> void:
	var pair := _fake_treasure()
	var t = pair[0]
	var g = pair[1]
	await t.open_chest(0)
	check(g.core.get_at("profile/flags/treasure_opened") == [true, false, false], "the service recorded chest 1")
	check(t.opened == [true, false, false], "the node mirrors core")
	# a load with core already holding the chests uses core, whatever the save block says
	g.core.set_at("profile/flags/treasure_opened", [true, true, false])
	t.from_dict({"opened": [false, false, false]})
	check(t.opened == [true, true, false], "core wins on load (%s)" % str(t.opened))
	var r: Dictionary = g.service.request_now("treasure_open", {"i": 0, "opened": [false, false, false]})
	check(not r.ok and r.error == "locked", "a forged array is ignored by the handler")
