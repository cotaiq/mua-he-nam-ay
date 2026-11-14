extends "res://tests/TestCase.gd"

const Inv = preload("res://game/life/shops/Inventory.gd")
const Items = preload("res://game/life/shops/Items.gd")

func test_items_table_has_spec_ids() -> void:
	for id in ["ca_ro", "ca_diec", "ca_tre", "ca_chep", "ca_loc", "lua", "rau_muong", "cai", "bi_ngo", "xoai", "hat_lua", "hat_rau_muong", "hat_cai", "hat_bi_ngo", "banh_mi", "che", "nuoc_mia", "keo_lac", "can_cau", "cung", "cuoc", "binh_tuoi", "mui_ten", "moi_giun", "long_chim", "vo", "but"]:
		check(Items.has(id), id)

func test_start_coins_and_stacking() -> void:
	var inv = Inv.new()
	check(inv.coins == 120, "start 120 xu")
	check(inv.add("ca_ro", 5) == 5, "add 5")
	check(inv.count("ca_ro") == 5 and inv.slots().size() == 1, "one stack")
	var stack: int = Items.DATA["ca_ro"].stack
	inv.add("ca_ro", stack)
	check(inv.slots().size() == 2, "overflow opens a second slot")

func test_slot_limit() -> void:
	var inv = Inv.new()
	inv.max_slots = 2
	inv.add("cung", 1)
	inv.add("cuoc", 1)
	check(inv.add("binh_tuoi", 1) == 0, "bag full")

func test_remove_and_coins() -> void:
	var inv = Inv.new()
	inv.add("moi_giun", 3)
	check(inv.remove("moi_giun", 2) and inv.count("moi_giun") == 1, "remove 2")
	check(not inv.remove("moi_giun", 5), "cannot remove more than held")
	check(inv.remove("moi_giun", 1) and inv.slots().is_empty(), "empty slot dropped")
	check(inv.spend_coins(20) and inv.coins == 100, "spend")
	check(not inv.spend_coins(1000), "cannot overspend")

func test_round_trip() -> void:
	var inv = Inv.new()
	inv.add("xoai", 4)
	inv.coins = 77
	var b = Inv.new()
	b.from_dict(inv.to_dict())
	check(b.coins == 77 and b.count("xoai") == 4, "round trip")
	b.from_dict({"coins": 5, "slots": [{"id": "khong_co", "n": 3}]})
	check(b.slots().is_empty(), "unknown ids dropped")
