extends RefCounted
# Enemy tuning copied from the spec. Damage values are before the
# difficulty multiplier (PlayerStats.enemy_damage).

const DATA := {
	"dog": {"name": "Chó dữ", "outcome": "scare", "hp": 60.0, "xp": 40, "speed": 4.2, "run": 7.0, "sight": 16.0, "leash": 40.0, "poise": 30.0, "radius": 0.5, "fly": false, "fauna": "Wolf", "fauna_len": 1.15, "tint": Color(0.75, 0.68, 0.6),
		"attacks": [
			{"id": "bite", "range": 1.7, "windup": 0.35, "dmg": 12.0, "cooldown": 1.1, "ring": 1.4, "clip": "Attack"},
			{"id": "lunge", "range": 4.5, "min": 2.4, "windup": 0.5, "dmg": 18.0, "cooldown": 3.0, "ring": 1.8, "dash": 11.0, "clip": "Attack"},
		]},
	"swarm": {"name": "Ong vỡ tổ", "outcome": "disperse", "hp": 45.0, "xp": 30, "speed": 5.2, "run": 5.2, "sight": 40.0, "leash": 45.0, "poise": 999.0, "radius": 0.9, "fly": true, "hover": 1.3, "stick_mult": 0.3,
		"attacks": [{"id": "sting", "range": 1.3, "windup": 0.0, "dmg": 4.0, "cooldown": 0.5, "ring": 0.0}]},
	# Ma đêm (feedback 2026-09-27 "can't kill the ghosts"): was 80 HP with
	# stick ×0.5; now a fair night fight, and chưởng (energy) hurts it more.
	"ghost": {"name": "Ma đêm", "outcome": "unmask", "hp": 55.0, "xp": 60, "speed": 2.4, "run": 3.4, "sight": 20.0, "leash": 45.0, "poise": 40.0, "radius": 0.55, "fly": true, "hover": 0.4, "stick_mult": 0.8, "energy_mult": 1.5, "loot": {"tinh_hon": 1},
		"attacks": [
			{"id": "orb", "range": 14.0, "min": 3.0, "windup": 0.6, "dmg": 14.0, "cooldown": 2.4, "ring": 0.0, "ranged": true, "speed": 9.0},
			{"id": "touch", "range": 1.5, "windup": 0.3, "dmg": 10.0, "cooldown": 1.4, "ring": 1.3},
		]},
	# Hồn ma: weak wisps drifting in the ruined manor (they used to be pure
	# decoration the player could hit through). Only fight back up close.
	"wisp": {"name": "Hồn ma", "outcome": "release", "hp": 25.0, "xp": 15, "speed": 0.8, "run": 1.8, "sight": 5.0, "leash": 9.0, "poise": 15.0, "radius": 0.5, "fly": true, "hover": 0.95, "stick_mult": 1.0, "energy_mult": 1.5, "loot": {"tinh_hon": 1},
		"attacks": [{"id": "touch", "range": 1.3, "windup": 0.6, "dmg": 5.0, "cooldown": 2.0, "ring": 1.0}]},
	"boss": {"name": "Oan hồn dinh thự", "outcome": "free", "hp": 900.0, "xp": 800, "speed": 2.6, "run": 3.6, "sight": 22.0, "leash": 30.0, "poise": 160.0, "radius": 1.3, "fly": true, "hover": 0.6, "stick_mult": 0.7, "bar_y": 4.0, "bar_always": true,
		"attacks": [
			{"id": "slam", "range": 4.0, "windup": 1.0, "dmg": 30.0, "cooldown": 3.2, "ring": 4.0, "aoe": 4.0},
			{"id": "orb", "range": 16.0, "min": 4.0, "windup": 0.7, "dmg": 14.0, "cooldown": 2.6, "ring": 0.0, "ranged": true, "speed": 10.0},
		]},
	# Wave 4 Task 5 (game/mountain/Wolf.gd, WolfAlpha.gd): a notch above the
	# village dogs. Their pack AI picks the moves; "attacks" holds the numbers.
	"wolf": {"name": "Sói núi", "outcome": "scare", "hp": 60.0, "xp": 55, "speed": 1.4, "run": 7.5, "sight": 24.0, "leash": 70.0, "poise": 30.0, "radius": 0.55, "fly": false,
		"attacks": [
			{"id": "bite", "range": 1.9, "windup": 0.3, "dmg": 14.0, "cooldown": 1.8, "ring": 1.0, "clip": "Attack"},
			{"id": "lunge", "range": 9.0, "min": 2.5, "windup": 0.45, "dmg": 14.0, "cooldown": 2.0, "ring": 1.2, "dash": 12.0, "clip": "Attack"},
		]},
	"wolf_alpha": {"name": "Sói đầu đàn", "outcome": "scare", "hp": 400.0, "xp": 150, "speed": 1.8, "run": 6.0, "sight": 20.0, "leash": 8.5, "poise": 140.0, "radius": 0.95, "fly": false,
		"attacks": [
			{"id": "leap", "range": 10.0, "min": 3.5, "windup": 0.7, "dmg": 26.0, "cooldown": 6.5, "ring": 3.5, "aoe": 3.5, "clip": "Gallop_Jump"},
			{"id": "combo", "range": 2.4, "windup": 0.35, "dmg": 12.0, "cooldown": 3.2, "ring": 2.0, "bites": 3, "clip": "Attack"},
			{"id": "howl", "range": 14.0, "windup": 0.0, "dmg": 0.0, "cooldown": 24.0, "ring": 0.0},
		]},
	# ---- the outer world (assets/world/enemy_zones.json, Enemies._zone_slots)
	# Chó hoang: thinner, browner street dogs round the city's back lanes at dusk.
	"stray": {"name": "Chó hoang", "outcome": "scare", "hp": 45.0, "xp": 30, "speed": 3.8, "run": 6.4, "sight": 14.0, "leash": 35.0, "poise": 25.0, "radius": 0.45, "fly": false, "fauna": "Wolf", "fauna_len": 0.95, "tint": Color(0.52, 0.4, 0.28),
		"attacks": [
			{"id": "bite", "range": 1.6, "windup": 0.35, "dmg": 9.0, "cooldown": 1.2, "ring": 1.2, "clip": "Attack"},
			{"id": "lunge", "range": 4.0, "min": 2.2, "windup": 0.5, "dmg": 13.0, "cooldown": 3.5, "ring": 1.6, "dash": 10.0, "clip": "Attack"},
		]},
	# Cáo ranh: quick and cheeky, in the meadows and on the hills by day and at dusk.
	"fox": {"name": "Cáo ranh", "outcome": "scare", "hp": 38.0, "xp": 28, "speed": 3.4, "run": 7.8, "sight": 13.0, "leash": 32.0, "poise": 16.0, "radius": 0.4, "fly": false, "fauna": "Fox", "fauna_len": 0.9, "bar_y": 0.9, "loot": {"da_cao": 1},
		"attacks": [
			{"id": "bite", "range": 1.4, "windup": 0.3, "dmg": 7.0, "cooldown": 1.1, "ring": 1.0, "clip": "Attack"},
			{"id": "pounce", "range": 4.2, "min": 2.0, "windup": 0.4, "dmg": 9.0, "cooldown": 2.6, "ring": 1.3, "dash": 10.0, "clip": "Attack"},
		]},
	# Chuột đồng: swarms of them in the rice, small and nippy.
	"field_rat": {"name": "Chuột đồng", "outcome": "scare", "hp": 22.0, "xp": 14, "speed": 2.4, "run": 5.6, "sight": 8.0, "leash": 20.0, "poise": 10.0, "radius": 0.3, "fly": false, "fauna": "Rat", "fauna_len": 0.5, "bar_y": 0.55,
		"attacks": [{"id": "nip", "range": 1.0, "windup": 0.25, "dmg": 4.0, "cooldown": 0.9, "ring": 0.7, "clip": "Attack"}]},
	# Nai húc: a stag that charges anyone who walks into its meadow.
	"stag": {"name": "Nai húc", "outcome": "scare", "hp": 95.0, "xp": 55, "speed": 2.6, "run": 8.2, "sight": 14.0, "leash": 40.0, "poise": 60.0, "radius": 0.8, "fly": false, "fauna": "Stag", "fauna_len": 1.9, "bar_y": 2.1, "loot": {"gac_nai": 1},
		"attacks": [
			{"id": "gore", "range": 2.3, "windup": 0.5, "dmg": 13.0, "cooldown": 1.8, "ring": 1.6, "clip": "Attack"},
			{"id": "charge", "range": 8.0, "min": 3.5, "windup": 0.6, "dmg": 17.0, "cooldown": 4.0, "ring": 2.0, "dash": 12.0, "clip": "Attack"},
		]},
	# Cua biển: sideways scuttlers on the resort beaches; pinch, drop a crab to eat.
	"crab": {"name": "Cua biển", "outcome": "catch", "hp": 30.0, "xp": 18, "speed": 1.4, "run": 3.0, "sight": 7.0, "leash": 14.0, "poise": 20.0, "radius": 0.4, "fly": false, "bar_y": 0.8, "loot": {"cua": 1},
		"attacks": [{"id": "pinch", "range": 1.2, "windup": 0.45, "dmg": 6.0, "cooldown": 1.3, "ring": 0.9}]},
	# Rắn nước: in the paddies by day; a quick strike and a darting lunge.
	"snake": {"name": "Rắn nước", "outcome": "scare", "hp": 32.0, "xp": 30, "speed": 1.6, "run": 4.2, "sight": 9.0, "leash": 16.0, "poise": 18.0, "radius": 0.4, "fly": false, "bar_y": 0.7,
		"attacks": [
			{"id": "strike", "range": 1.9, "windup": 0.4, "dmg": 10.0, "cooldown": 1.6, "ring": 1.1},
			{"id": "lunge", "range": 3.5, "min": 1.9, "windup": 0.55, "dmg": 12.0, "cooldown": 3.0, "ring": 1.4, "dash": 8.0},
		]},
	# ---- the mountain forest (game/mountain/Treant.gd, Boar fauna,
	# game/monsters/SnapJaw.gd). Zones are laid by tools/ScanForestZones.gd
	# into assets/world/enemy_zones.json (ids v_forest_*).
	# Người cây: a slow, heavy forest guardian. It watches a stranger crossing
	# its ground and only comes at them inside it; its blows shake the earth.
	"treant": {"name": "Người cây", "outcome": "scare", "hp": 240.0, "xp": 95, "speed": 1.0, "run": 2.6, "sight": 18.0, "leash": 26.0, "poise": 95.0, "radius": 1.0, "fly": false, "bar_y": 3.0, "loot": {"vo_cay": 1},
		"attacks": [
			{"id": "slam", "range": 3.2, "windup": 0.95, "dmg": 22.0, "cooldown": 3.4, "ring": 3.0, "aoe": 2.8},
			{"id": "swat", "range": 3.4, "windup": 0.55, "dmg": 15.0, "cooldown": 2.2, "ring": 1.8},
		]},
	# Lợn lòi: a wild boar that roots about the forest floor and charges
	# anyone who comes into its patch. The body is a Meshy boar grafted onto
	# the Stag's skeleton and clips (tools/boy/graft_animal.py).
	"boar": {"name": "Lợn lòi", "outcome": "scare", "hp": 130.0, "xp": 70, "speed": 2.2, "run": 8.6, "sight": 15.0, "leash": 36.0, "poise": 55.0, "radius": 0.7, "fly": false, "fauna": "Boar", "fauna_len": 1.75, "bar_y": 1.35, "loot": {"nanh_heo": 1},
		"attacks": [
			{"id": "gore", "range": 2.3, "windup": 0.45, "dmg": 15.0, "cooldown": 1.9, "ring": 1.6, "clip": "Attack"},
			{"id": "charge", "range": 9.0, "min": 3.0, "windup": 0.6, "dmg": 20.0, "cooldown": 4.2, "ring": 2.0, "dash": 13.0, "clip": "Attack"},
		]},
	# Bò rừng: a huge wild ox of the meadows and paddy edges. Slow to anger,
	# but once it lowers its head the charge flattens anything in the way;
	# it only gives up when its Lì is nearly gone. The body is a Meshy model
	# grafted onto the CowB skeleton and clips (tools/boy/graft_animal.py ->
	# assets/characters/animals/WildOx.glb).
	"wild_ox": {"name": "Bò rừng", "outcome": "scare", "hp": 190.0, "xp": 85, "speed": 1.5, "run": 8.8, "sight": 16.0, "leash": 34.0, "poise": 80.0, "radius": 0.95, "fly": false, "fauna": "WildOx", "fauna_len": 2.0, "bar_y": 2.1, "loot": {"da_bo": 1},
		"attacks": [
			{"id": "gore", "range": 2.6, "windup": 0.55, "dmg": 18.0, "cooldown": 2.0, "ring": 1.8, "clip": "Attack"},
			{"id": "charge", "range": 10.0, "min": 4.0, "windup": 0.7, "dmg": 24.0, "cooldown": 4.6, "ring": 2.4, "dash": 14.0, "clip": "Attack"},
		]},
	# Gấu ngựa: an Asiatic black bear of the mountain forest, out at night.
	# Huge and patient: it circles a campfire's light, then swipes and rears
	# up on its hind legs. The body is a Meshy model grafted onto the Stag's
	# skeleton and clips (tools/boy/graft_animal.py -> assets/characters/
	# animals/Bear.glb).
	"bear": {"name": "Gấu ngựa", "outcome": "scare", "hp": 320.0, "xp": 140, "speed": 1.6, "run": 6.4, "sight": 18.0, "leash": 30.0, "poise": 120.0, "radius": 1.1, "fly": false, "fauna": "Bear", "fauna_len": 2.2, "bar_y": 2.6, "loot": {"da_gau": 1},
		"attacks": [
			{"id": "swipe", "range": 3.0, "windup": 0.6, "dmg": 20.0, "cooldown": 2.2, "ring": 2.2, "clip": "Attack"},
			{"id": "rear", "range": 3.4, "windup": 0.8, "dmg": 26.0, "cooldown": 3.6, "ring": 2.6, "aoe": 2.6, "clip": "Attack"},
		]},
	# Hoa ăn thịt: a rooted carnivorous flower. It cannot walk (speed 0), so
	# it waits with its maw open and snaps at anything that steps into its
	# reach; at 0 Lì it wilts into the ground (outcome "wilt").
	"snap_jaw": {"name": "Hoa ăn thịt", "outcome": "wilt", "hp": 90.0, "xp": 60, "speed": 0.0, "run": 0.0, "sight": 10.0, "leash": 2.0, "poise": 28.0, "radius": 0.7, "fly": false, "bar_y": 2.1, "rooted": true, "loot": {"canh_hoa": 1},
		"attacks": [
			{"id": "snap", "range": 2.9, "windup": 0.7, "dmg": 18.0, "cooldown": 2.3, "ring": 2.3, "aoe": 2.4},
		]},
	# Bồn cầu nhảy (game/meme/Toilet.gd): a toilet with a cheeky head, rare,
	# anywhere; hops and bites, and from a few metres sings a ring that knocks
	# the child back. At 0 Lì it is flushed. Chú Camera comes to film it.
	"toilet": {"name": "Bồn cầu nhảy", "outcome": "flush", "hp": 70.0, "xp": 50, "speed": 1.8, "run": 4.2, "sight": 16.0, "leash": 30.0, "poise": 40.0, "radius": 0.5, "fly": false, "bar_y": 1.5,
		"attacks": [
			{"id": "bite", "range": 1.5, "windup": 0.45, "dmg": 8.0, "cooldown": 1.4, "ring": 1.0},
			{"id": "sing", "range": 5.5, "min": 2.2, "windup": 1.0, "dmg": 7.0, "cooldown": 5.0, "ring": 4.5, "aoe": 4.5},
		]},
	# Kẻ móc túi (game/Thief.gd): a city pickpocket at night. It sidles up,
	# snatches 10-30 xu and runs; knock it down to get the money back.
	"thief": {"name": "Kẻ móc túi", "outcome": "arrest", "hp": 50.0, "xp": 45, "speed": 1.3, "run": 5.4, "sight": 12.0, "leash": 60.0, "poise": 30.0, "radius": 0.4, "fly": false, "bar_y": 2.0, "steal": [10, 30],
		"attacks": [{"id": "snatch", "range": 1.3, "windup": 0.35, "dmg": 3.0, "cooldown": 2.0, "ring": 0.0}]},
	# Kẻ giả ma: a crook in a ghost sheet, revealed when the night Ma's mask
	# is pulled off (outcome "unmask"). Like the pickpocket but tougher, and
	# it steals nothing; it is arrested.
	"ghost_crook": {"name": "Kẻ giả ma", "outcome": "arrest", "hp": 40.0, "xp": 50, "speed": 1.3, "run": 5.4, "sight": 10.0, "leash": 60.0, "poise": 30.0, "radius": 0.4, "fly": false, "bar_y": 2.0,
		"attacks": [{"id": "snatch", "range": 1.3, "windup": 0.35, "dmg": 3.0, "cooldown": 2.0, "ring": 0.0}]},
}


# Damage multiplier a hit with `tags` gets against enemy type `type_id`:
# stick swings use stick_mult, chưởng / chi balls (energy) use energy_mult.
static func hit_mult(type_id: String, tags: Dictionary) -> float:
	var c: Dictionary = DATA.get(type_id, {})
	var m := 1.0
	if tags.get("stick", false):
		m *= float(c.get("stick_mult", 1.0))
	if tags.get("energy", false):
		m *= float(c.get("energy_mult", 1.0))
	return m


# Hits of `dmg_cycle` (repeated in order) needed to take `hp` down.
static func hits_to_kill(hp: float, dmg_cycle: Array, mult: float) -> int:
	var left := hp
	var n := 0
	while left > 0.0 and n < 999:
		left -= float(dmg_cycle[n % dmg_cycle.size()]) * mult
		n += 1
	return n


static func is_ghostly(type_id: String) -> bool:
	return type_id in ["ghost", "wisp", "boss"]
