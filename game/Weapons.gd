extends RefCounted
# What each thing in the hand does in a fight (weapons pass, 2026-09-28).
# PlayerSkills reads this for the Q combo / spin (damage multiplier, reach,
# arc, stamina multiplier, swing clip, trail colour) and fires the slingshot
# from it. Bare hands and the picked-up stick keep their old numbers
# (dmg 0.75 / 1.0); the three bought weapons come from the city market's
# "Đồ chơi và võ cụ" stall (Shops.WORLD).

const DATA := {
	"tay_khong": {"name": "Tay không", "dmg": 0.75, "reach": 2.2, "arc": 70.0, "cost": 0.8, "clip": "Punch_Cross", "trail": Color(0.95, 0.95, 1.0, 0.5), "spin_r": 2.6},
	"gay": {"name": "Gậy", "dmg": 1.0, "reach": 2.6, "arc": 80.0, "cost": 1.0, "clip": "Sword_Attack", "trail": Color(1.0, 0.78, 0.42, 0.75), "spin_r": 3.0},
	# Kiếm gỗ: a carved wooden sword; hits harder, quicker follow-ups.
	"kiem_go": {"name": "Kiếm gỗ", "dmg": 1.3, "reach": 2.5, "arc": 75.0, "cost": 1.1, "clip": "Sword_Attack", "trail": Color(1.0, 0.62, 0.2, 0.85), "spin_r": 3.2, "combo_window": 1.0},
	# Gậy tầm vông: a long bamboo staff; wide sweeps, long reach, heavy on stamina.
	"gay_tam_vong": {"name": "Gậy tầm vông", "dmg": 1.15, "reach": 3.4, "arc": 115.0, "cost": 1.35, "clip": "Sword_Attack", "trail": Color(0.45, 0.85, 0.35, 0.8), "spin_r": 4.3, "push": 1.6},
	# Quạt Ba Tiêu: a giant banana-leaf fan from the cave (a technique page). No
	# combo: Q makes a gust in a 70 degree cone, 6 m, that lifts crooks and wild
	# animals 6 m up and drops them dazed 1.6 s later (Combat.fan_gust). It needs
	# a rest between swings. Villagers are never touched.
	"quat_ba_tieu": {"name": "Quạt Ba Tiêu", "dmg": 0.6, "reach": 6.0, "arc": 70.0, "cost": 1.6, "clip": "Sword_Attack", "trail": Color(0.55, 0.9, 0.45, 0.75), "spin_r": 3.6, "combo_window": 1.0, "lift": 6.0, "air_time": 1.6, "swing_cost": 14.0, "cooldown": 3.5},
	# Ná cao su: the slingshot; Q flings a pebble (đạn sỏi), no melee.
	"na_cao_su": {"name": "Ná cao su", "ranged": true, "dmg": 16.0, "speed": 26.0, "ammo": "soi", "cost": 3.0, "cooldown": 0.45},
}

const MELEE := ["tay_khong", "gay", "kiem_go", "gay_tam_vong", "quat_ba_tieu"]


static func is_melee(id: String) -> bool:
	return id in MELEE


static func is_ranged(id: String) -> bool:
	return bool(DATA.get(id, {}).get("ranged", false))


static func stat(id: String, key: String, fallback: float) -> float:
	return float(DATA.get(id, DATA["tay_khong"]).get(key, fallback))


static func of(id: String) -> Dictionary:
	return DATA.get(id, DATA["tay_khong"])
