extends "res://tests/TestCase.gd"

const DataStore = preload("res://game/core/DataStore.gd")


func test_names() -> void:
	DataStore.clear_cache()
	check(DataStore.material_name("ngoc_hang") == "Ngọc hang", "named")
	check(DataStore.material_name("khong_co") == "khong_co", "falls back to the id")


func test_loot_materials_exist() -> void:
	var mats: Dictionary = DataStore.table("materials").items
	for tier in DataStore.table("loot_tables").tables.cave_chest.tiers.values():
		for e in tier:
			if e.kind == "material":
				check(mats.has(e.id), "loot material %s is defined" % e.id)


func test_problems_check_materials() -> void:
	DataStore.clear_cache()
	check(DataStore.problems().is_empty(), "no data problems: %s" % str(DataStore.problems()))
