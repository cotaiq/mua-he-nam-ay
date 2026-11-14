extends "res://tests/TestCase.gd"
# Task 7: WorldState round-trip (removed/changed/spawned -> to_dict -> from_dict)
# and the SaveGame v2 -> v3 migration that carries it.

const WorldState = preload("res://game/world/WorldState.gd")
const SaveGame = preload("res://game/SaveGame.gd")
const PATH := "user://test_world_state.json"


func test_delta_starts_empty() -> void:
	var s := WorldState.new()
	var d: Dictionary = s.delta(Vector2i(3, 4))
	check((d.removed as Array).is_empty(), "no removed ids yet")
	check((d.changed as Dictionary).is_empty(), "no changed entries yet")
	check((d.spawned as Array).is_empty(), "nothing spawned yet")


func test_mark_removed_and_is_removed() -> void:
	var s := WorldState.new()
	var key := Vector2i(2, 5)
	check(not s.is_removed(key, "2_5_7"), "not removed before marking")
	s.mark_removed(key, "2_5_7")
	check(s.is_removed(key, "2_5_7"), "removed after marking")
	s.mark_removed(key, "2_5_7") # idempotent
	check((s.delta(key).removed as Array).count("2_5_7") == 1, "marking twice doesn't duplicate")


func test_round_trip_removed_changed_spawned() -> void:
	var s1 := WorldState.new()
	var kA := Vector2i(1, 1)
	var kB := Vector2i(9, 0)
	s1.mark_removed(kA, "1_1_3") # a picked seashell
	s1.set_changed(kA, "gate_east", {"open": true})
	s1.add_spawned(kB, {"type": "campfire", "pos": Vector3(10.0, 1.5, -20.0), "yaw": 1.2, "data": {"lit": true}})

	var d := s1.to_dict()
	check(int(d.get("v", -1)) == 1, "to_dict carries a version")

	var s2 := WorldState.new()
	s2.from_dict(d)

	var da := s2.delta(kA)
	check((da.removed as Array) == ["1_1_3"], "removed id round-trips")
	check(bool((da.changed as Dictionary).get("gate_east", {}).get("open", false)), "changed data round-trips")

	var db := s2.delta(kB)
	var spawned: Array = db.spawned
	check(spawned.size() == 1, "one spawned record round-trips")
	var rec: Dictionary = spawned[0]
	check(str(rec.get("type", "")) == "campfire", "spawned type round-trips")
	var pos: Array = rec.get("pos", [])
	check(pos.size() == 3 and is_equal_approx(float(pos[0]), 10.0) and is_equal_approx(float(pos[1]), 1.5) and is_equal_approx(float(pos[2]), -20.0), "spawned pos round-trips")
	check(is_equal_approx(float(rec.get("yaw", 0.0)), 1.2), "spawned yaw round-trips")
	check(bool((rec.get("data", {}) as Dictionary).get("lit", false)), "spawned data round-trips")


func test_take_spawned_clears_and_prunes() -> void:
	var s := WorldState.new()
	var key := Vector2i(4, 4)
	s.add_spawned(key, {"type": "raft", "pos": [0.0, 0.0, 0.0], "yaw": 0.0, "data": {}})
	check(s.cells.has(WorldState.key_str(key)), "cell entry exists after a spawn")
	var out := s.take_spawned(key)
	check(out.size() == 1, "take_spawned returns the one record")
	check((s.delta(key).spawned as Array).is_empty(), "spawned cleared after take_spawned")
	check(not s.cells.has(WorldState.key_str(key)), "an all-empty cell entry is pruned away")


func test_empty_cells_are_not_written() -> void:
	var s := WorldState.new()
	s.mark_removed(Vector2i(0, 0), "0_0_1")
	s.mark_removed(Vector2i(0, 0), "0_0_1")
	s.cells[WorldState.key_str(Vector2i(5, 5))] = {"removed": [], "changed": {}, "spawned": []}
	var d := s.to_dict()
	var cells: Dictionary = d.get("cells", {})
	check(cells.has("0_0"), "the cell with real data is written")
	check(not cells.has("5_5"), "an all-empty cell is pruned on to_dict")


# ------------------------------------------------------------ SaveGame v2 -> v3

func test_save_v2_migrates_with_empty_world_state() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"v": 2, "inventory": {"coins": 5, "slots": []}, "chest": {"coins": 0, "slots": []}, "clock": {"mode": "system"}, "home_id": "nha_em"}))
	f.close()
	var d: Dictionary = SaveGame.read(PATH)
	check(int(d.get("v", 0)) == SaveGame.VERSION, "migrated to the current version")
	check(d.get("world_state", null) is Dictionary, "world_state added as an empty dict")
	check((d.get("world_state", {}) as Dictionary).is_empty(), "migrated world_state starts empty")
	check(int(d.get("inventory", {}).get("coins", -1)) == 5, "v2 fields kept through the migration")


func test_save_v3_round_trips_world_state() -> void:
	var s1 := WorldState.new()
	var key := Vector2i(6, 2)
	s1.mark_removed(key, "6_2_9")
	s1.set_changed(key, "gate_south", {"open": false})

	var data := {"v": 3, "inventory": {"coins": 1, "slots": []}, "chest": {"coins": 0, "slots": []}, "clock": {"mode": "system"}, "home_id": "nha_em", "world_state": s1.to_dict()}
	check(SaveGame.write(data, PATH), "write ok")
	var loaded: Dictionary = SaveGame.read(PATH)
	check(int(loaded.get("v", 0)) == SaveGame.VERSION, "stays at the current version")

	var s2 := WorldState.new()
	s2.from_dict(loaded.get("world_state", {}))
	check(s2.is_removed(key, "6_2_9"), "removed id survives a v3 save round-trip")
	check(bool(s2.delta(key).changed.get("gate_south", {}).get("open", true)) == false, "changed data survives a v3 save round-trip")
