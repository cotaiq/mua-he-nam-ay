extends RefCounted
# The three village shops (spec A3). `index` matches scene.json
# gameplay.shops; `buys` lists item kinds or ids the shop will purchase.

const Items = preload("res://game/life/shops/Items.gd")

const DEFS := [
	{"id": "nong_san", "name": "Nông sản quê", "index": 0, "sells": ["hat_lua", "hat_rau_muong", "hat_cai", "hat_bi_ngo", "xoai"], "buys": ["crop", "fruit", "herb"]},
	{"id": "quan_nuoc", "name": "Quán nước Bến Lúa", "index": 1, "sells": ["banh_mi", "che", "nuoc_mia", "keo_lac"], "buys": []},
	{"id": "tap_hoa", "name": "Tạp hóa Cô Lan", "index": 2, "sells": ["can_cau", "moi_giun", "cung", "mui_ten", "cuoc", "binh_tuoi", "den_pin", "chia_van_nang", "vo", "but"], "buys": ["fish", "long_chim", "nanh_soi", "da_soi", "tinh_hon", "da_cao", "gac_nai", "tool"]},
]


# The city market's stalls (CityLife: a vendor's stall is WORLD[spot % size]).
# Not counters in the village: no clerk binding, no affinity discount.
const WORLD := [
	{"id": "cho_do_choi", "name": "Đồ chơi và võ cụ", "index": -1, "sells": ["kiem_go", "gay_tam_vong", "na_cao_su", "soi", "mui_ten", "den_pin"], "buys": ["material"]},
	{"id": "cho_hai_san", "name": "Hải sản", "index": -1, "sells": ["cua", "ca_chep", "moi_giun"], "buys": ["fish", "cua"]},
	{"id": "cho_hoa_qua", "name": "Hoa quả và quà vặt", "index": -1, "sells": ["xoai", "banh_mi", "che", "nuoc_mia", "keo_lac"], "buys": ["fruit", "crop", "herb"]},
]

static func buys_item(def: Dictionary, item_id: String) -> bool:
	if not Items.has(item_id):
		return false
	if not bool(Items.DATA[item_id].get("sellable", true)):
		return false # quest items (the letter) are never bought
	for b in def.buys:
		if b == item_id or b == Items.DATA[item_id].kind:
			return true
	return false
