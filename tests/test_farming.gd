extends "res://tests/TestCase.gd"
# Farming (3c Task 2): garden layout inside Nhà em's vegetable plot, the E
# action chooser (hoe / plant with an auto-picked seed / water / harvest),
# perform()'s bag / XP / toast side effects, the clock_offset test hook and
# save round trips. Farming.setup() on a FakeGame without a scene_root builds
# no visuals, so this runs headless.

const FarmingScript = preload("res://game/life/farm/Farming.gd")
const FarmRules = preload("res://game/life/farm/FarmRules.gd")
const HouseBuilder = preload("res://game/life/village/HouseBuilder.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const PlayerStats = preload("res://game/PlayerStats.gd")
const SaveGame = preload("res://game/SaveGame.gd")
const CropMeshes = preload("res://game/life/farm/CropMeshes.gd")


class FakeCombat:
	extends Node
	signal fainted


class FakeGame:
	extends Node
	var audio = null # AudioManager stub: absent by default, like a real Node before AudioManager.setup()
	var inventory
	var stats
	var combat
	var equipped := "tay_khong"
	var movement_locked := false
	var toasts: Array = []
	func _toast(msg: String, _priority := false) -> void:
		toasts.append(msg)
	func give_item(id: String, n: int, _toast_it := true) -> int:
		return inventory.add(id, n)


func _make() -> Array:
	var g := FakeGame.new()
	g.inventory = Inventory.new()
	g.stats = PlayerStats.new()
	g.combat = FakeCombat.new()
	var f := FarmingScript.new()
	f.setup(g)
	return [g, f]


func _free(pair: Array) -> void:
	pair[1].free()
	pair[0].combat.free()
	pair[0].free()


func test_layout_six_beds_and_a_paddy_inside_the_plot() -> void:
	var pair := _make()
	var f = pair[1]
	check(f.tiles.size() == 7, "6 beds + 1 paddy")
	var plot := Rect2(HouseBuilder.VEG_PLOT[0], HouseBuilder.VEG_PLOT[1], HouseBuilder.VEG_PLOT[2] - HouseBuilder.VEG_PLOT[0], HouseBuilder.VEG_PLOT[3] - HouseBuilder.VEG_PLOT[1])
	var rects: Array = []
	for i in f.tiles.size():
		var kind: String = f.tiles[i].kind
		check(kind == ("paddy" if i == 6 else "bed"), "tile %d kind" % i)
		check(f.tiles[i].state == "wild", "tile %d starts wild" % i)
		var c: Vector2 = FarmingScript.tile_local_centre(i)
		var s: Vector2 = FarmingScript.tile_size(i)
		var r := Rect2(c - s * 0.5, s)
		check(plot.encloses(r), "tile %d inside VEG_PLOT" % i)
		rects.append(r)
	check(FarmingScript.tile_size(0) == Vector2(1.6, 0.9), "bed 1.6 x 0.9 m")
	check(FarmingScript.tile_size(6) == Vector2(3.0, 3.0), "paddy 3 x 3 m")
	for a in rects.size():
		for b in range(a + 1, rects.size()):
			check(not (rects[a] as Rect2).grow(0.24).intersects((rects[b] as Rect2).grow(0.24)), "tiles %d/%d keep a 0.5 m path" % [a, b])
	_free(pair)


func test_nearest_tile_within_range() -> void:
	var pair := _make()
	var f = pair[1]
	# on the path just south of bed 0 (local z 0.95 - 0.2)
	var c: Vector2 = FarmingScript.tile_local_centre(0)
	var p := HouseBuilder.to_world(Vector3(c.x, 0.0, c.y - 0.45 - 0.25))
	check(f.nearest_tile(p) == 0, "path beside bed 0 -> bed 0")
	var pc: Vector2 = FarmingScript.tile_local_centre(6)
	check(f.nearest_tile(HouseBuilder.to_world(Vector3(pc.x, 0.0, pc.y))) == 6, "standing in the paddy -> paddy")
	check(f.nearest_tile(HouseBuilder.to_world(Vector3(-5.0, 0.0, -5.0))) == -1, "inside the house -> none")
	check(f.nearest_tile(Vector3(0.0, 0.0, 16.0)) == -1, "road spawn -> none")
	_free(pair)


func test_full_cycle_hoe_plant_water_harvest() -> void:
	var pair := _make()
	var g = pair[0]
	var f = pair[1]
	check(f.action_for(0).action == "", "wild without a hoe: hint only")
	g.equipped = "cuoc"
	var a: Dictionary = f.action_for(0)
	check(a.action == "hoe" and str(a.text).begins_with("E ·"), "hoe with cuoc, E prompt")
	check(f.perform(0, "hoe", "cuoc").ok, "hoe ok")
	check(f.tiles[0].state == "tilled", "tilled")
	check(f.action_for(0).action == "", "tilled, no seed: hint")
	g.inventory.add("hat_lua", 2)
	check(f.action_for(0).action == "", "rice seed does not go in a bed")
	g.inventory.add("hat_cai", 2)
	a = f.action_for(0)
	check(a.action == "plant" and a.id == "hat_cai", "auto-picks hat_cai for a bed")
	check(f.perform(0, "plant", a.id).ok, "plant ok")
	check(g.inventory.count("hat_cai") == 1, "a seed is used")
	check(f.tiles[0].crop == "cai", "cải planted")
	g.equipped = "binh_tuoi"
	a = f.action_for(0)
	check(a.action == "water", "water with the can")
	check(f.perform(0, "water", "binh_tuoi").ok, "water ok")
	check(f.is_wet(f.tiles[0]), "soil wet")
	# fast-forward the unix clock past the (watered) grow time
	f.clock_offset += FarmRules.CROPS.cai.grow_s + 60
	f.advance_all()
	check(FarmRules.stage(f.tiles[0]) == 3, "ripe after grow_s")
	a = f.action_for(0)
	check(a.action == "harvest", "harvest when ripe")
	var xp_before: int = g.stats.xp + g.stats.level * 100000
	var res: Dictionary = f.perform(0, "harvest", a.id)
	check(res.ok, "harvest ok")
	var n: int = g.inventory.count("cai")
	check(n >= 2 and n <= 4, "2..4 cải (got %d)" % n)
	check(str(g.toasts[-1]).begins_with("Thu hoạch %d cải" % n), "toast 'Thu hoạch n cải' (got %s)" % g.toasts[-1])
	check(g.stats.xp + g.stats.level * 100000 > xp_before, "XP awarded")
	check(f.tiles[0].state == "tilled" and f.tiles[0].crop == "", "back to tilled")
	# the paddy only takes rice
	g.equipped = "cuoc"
	f.perform(6, "hoe", "cuoc")
	a = f.action_for(6)
	check(a.action == "plant" and a.id == "hat_lua", "paddy picks hat_lua")
	_free(pair)


func test_interact_without_scene_toasts_hint() -> void:
	var pair := _make()
	var g = pair[0]
	var f = pair[1]
	var c: Vector2 = FarmingScript.tile_local_centre(2)
	var p := HouseBuilder.to_world(Vector3(c.x, 0.0, c.y - 0.7))
	check(f.interact(p), "E near a bed is taken")
	check(g.toasts.size() == 1 and str(g.toasts[0]).contains("cuốc"), "hint toast mentions the hoe")
	check(not f.interact(Vector3(0.0, 0.0, 16.0)), "E far away falls through")
	check(f.prompt(p) != "", "prompt near a bed")
	_free(pair)


func test_save_round_trip_through_json() -> void:
	var pair := _make()
	var g = pair[0]
	var f = pair[1]
	g.equipped = "cuoc"
	f.perform(1, "hoe", "cuoc")
	g.inventory.add("hat_bi_ngo", 1)
	f.perform(1, "plant", "hat_bi_ngo")
	f.tiles[1].progress = 0.5
	var text: String = JSON.stringify(f.to_dict())
	var back: Dictionary = JSON.parse_string(text)
	var pair2 := _make()
	var f2 = pair2[1]
	f2.from_dict(back)
	check(f2.tiles[1].state == "planted" and f2.tiles[1].crop == "bi_ngo", "planted bí ngô restored")
	check(f2.tiles[1].progress >= 0.5, "progress restored (and advanced)")
	check(typeof(f2.tiles[1].planted_unix) == TYPE_INT, "unix times come back as ints")
	check(f2.tiles[0].state == "wild", "other tiles untouched")
	f2.from_dict({})
	check(f2.tiles[1].state == "planted", "empty farm dict keeps the garden")
	f2.from_dict({"tiles": [{"state": "bogus"}]})
	check(f2.tiles[0].state == "wild", "bad state -> wild")
	_free(pair)
	_free(pair2)


func test_save_game_farm_key() -> void:
	var path := "user://test_farm_v1.json"
	SaveGame.write({"v": 1, "stats": {}}, path)
	var d: Dictionary = SaveGame.read(path)
	check(d.has("farm") and d.farm.has("tiles"), "v1 migration adds a default farm key")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_offline_growth_uses_unix_clock() -> void:
	var pair := _make()
	var g = pair[0]
	var f = pair[1]
	g.equipped = "cuoc"
	f.perform(2, "hoe", "cuoc")
	g.inventory.add("hat_rau_muong", 1)
	f.perform(2, "plant", "hat_rau_muong")
	var saved: Dictionary = f.to_dict()
	# "close the game" for a whole grow time, unwatered: DRY_RATE growth
	var pair2 := _make()
	var f2 = pair2[1]
	f2.clock_offset = FarmRules.CROPS.rau_muong.grow_s
	f2.from_dict(saved)
	near(float(f2.tiles[2].progress), FarmRules.DRY_RATE, "grew while closed at DRY_RATE", 0.02)
	_free(pair)
	_free(pair2)


func test_crop_meshes_build_every_stage() -> void:
	var cm = CropMeshes.new()
	for crop in ["rau_muong", "cai", "bi_ngo", "lua"]:
		var last := 0
		for st in 4:
			var size := Vector2(2.4, 2.4) if crop == "lua" else Vector2(1.5, 0.8)
			var mesh: ArrayMesh = cm.build(crop, st, size, 7)
			check(mesh.get_surface_count() >= 1, "%s stage %d has geometry" % [crop, st])
			var vc: int = cm.vertex_count()
			check(vc < 160000, "%s stage %d vertex budget (%d)" % [crop, st, vc])
			if crop == "lua" and st == 3:
				check(vc <= 50000, "ripe paddy stays within 50k vertices (%d)" % vc)
			if st > 0:
				check(vc > last * 0.8, "%s grows with the stage" % crop)
			last = vc
			var aabb := mesh.get_aabb()
			check(aabb.position.y > -0.08, "%s stage %d not sunk into the soil" % [crop, st])
	var pm: ArrayMesh = cm.build("bi_ngo", 3, Vector2(1.5, 0.8), 7)
	var names: Array = []
	for s in pm.get_surface_count():
		names.append(pm.surface_get_name(s))
	check("fruit" in names, "ripe bí ngô has the pumpkin surface")


# Fix round 1: E starts the clip; the action (bag, XP, tile) lands at the
# clip's hit point; fainting before it cancels with no payout and releases
# the movement lock at once.
func _ripe_bed(pair: Array, i: int) -> Vector3:
	var g = pair[0]
	var f = pair[1]
	g.equipped = "cuoc"
	f.perform(i, "hoe", "cuoc")
	g.inventory.add("hat_cai", 1)
	f.perform(i, "plant", "hat_cai")
	f.tiles[i].progress = 1.0
	g.equipped = "tay_khong"
	var c: Vector2 = FarmingScript.tile_local_centre(i)
	return HouseBuilder.to_world(Vector3(c.x, 0.0, c.y - 0.7))


func test_faint_mid_clip_cancels_without_payout() -> void:
	var pair := _make()
	var g = pair[0]
	var f = pair[1]
	var p := _ripe_bed(pair, 0)
	var xp_before: int = g.stats.xp
	check(f.interact(p), "E on a ripe bed")
	check(f.busy() and g.movement_locked, "harvest clip running, movement locked")
	check(g.inventory.count("cai") == 0, "nothing paid out at the start of the clip")
	f._update_clip(0.3) # before the hit point
	g.combat.fainted.emit()
	check(not f.busy(), "faint ends the clip")
	check(not g.movement_locked, "faint releases the movement lock")
	check(g.inventory.count("cai") == 0 and g.stats.xp == xp_before, "no crop, no XP")
	check(f.tiles[0].state == "planted" and FarmRules.stage(f.tiles[0]) == 3, "the crop is still there, ripe")
	f._update_clip(5.0) # a stray late tick after cancel must be harmless
	check(g.inventory.count("cai") == 0, "still no payout")
	# without a faint the same harvest pays out at the hit
	check(f.interact(p), "E again")
	f._update_clip(2.0)
	check(g.inventory.count("cai") >= 2, "harvest paid at the hit point")
	f._update_clip(1.0)
	check(not f.busy() and not g.movement_locked, "clip ends, lock released")
	_free(pair)


func test_dead_player_cancels_even_without_signal() -> void:
	var pair := _make()
	var g = pair[0]
	var f = pair[1]
	var p := _ripe_bed(pair, 1)
	f.interact(p)
	g.stats.dead = true
	f._update_clip(2.0)
	check(not f.busy() and not g.movement_locked, "dead -> clip cancelled")
	check(g.inventory.count("cai") == 0, "dead -> no payout")
	_free(pair)


func test_plant_requires_the_seed_in_the_bag() -> void:
	var pair := _make()
	var g = pair[0]
	var f = pair[1]
	g.equipped = "cuoc"
	f.perform(3, "hoe", "cuoc")
	var res: Dictionary = f.perform(3, "plant", "hat_cai")
	check(not res.ok, "no seed in the bag -> refused")
	check(f.tiles[3].state == "tilled", "tile stays tilled")
	g.inventory.add("hat_lua", 1)
	res = f.perform(3, "plant", "hat_lua")
	check(not res.ok and g.inventory.count("hat_lua") == 1, "wrong tile kind: refused, seed kept")
	g.inventory.add("hat_cai", 1)
	check(f.perform(3, "plant", "hat_cai").ok and g.inventory.count("hat_cai") == 0, "with the seed: planted, seed used")
	_free(pair)


func test_cai_gets_brighter_every_stage() -> void:
	var cm = CropMeshes.new()
	var last := -1.0
	for st in 4:
		var mesh: ArrayMesh = cm.build("cai", st, Vector2(1.5, 0.8), 7)
		var cols: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var sum := 0.0
		for c in cols:
			sum += c.g
		var mean := sum / float(maxi(cols.size(), 1))
		check(mean > last, "cải stage %d greener/brighter than the stage before (%.3f > %.3f)" % [st, mean, last])
		last = mean
