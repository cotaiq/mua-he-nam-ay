extends "res://tests/TestCase.gd"
# Golden (R4d): assets/village_life.json loads out to EXACTLY the const tables
# that used to live in NpcLife.gd, VillageNav.gd and AnimalBrain.gd, and the
# road graph built from it is exactly the old graph. If someone edits the JSON
# and means to, they edit this file too; if they break a table by accident,
# this goes red. Schedule.rand(id, day, salt) itself is untouched (git diff of
# NpcSchedule.gd is empty) — the seeded days still replay as before.

const LifeConfig = preload("res://game/life/npc/LifeConfig.gd")
const Nav = preload("res://game/life/npc/VillageNav.gd")

# --- the frozen expectations: the old consts, verbatim ---------------------------

const HOMES := {
	"Person_001": "V10_4", "Person_037": "V10_4", "Person_002": "V12_16", "Person_003": "V27_7",
	"Person_004": "V10_35", "Person_005": "S10", "Person_006": "V25_45", "Person_007": "S23",
	"Person_008": "V40_14", "Person_009": "H57_84", "Person_010": "H57_100", "Person_038": "S36",
	"Person_041": "H57_116",
	"Person_022": "V12_16", "Person_023": "H95_68", "Person_024": "H83_84", "Person_025": "H69_100",
	"Person_026": "H57_132", "Person_027": "H95_132", "Person_028": "H83_148", "Person_029": "H69_68",
	"Person_030": "H95_100", "Person_031": "H83_116", "Person_032": "H69_148", "Person_033": "S23",
	"Person_039": "H57_68", "Person_040": "H83_132",
}
const FIELDS_OF := {
	"Person_004": ["field:0", "field:3"], "Person_005": ["field:2", "field:4"],
	"Person_006": ["field:1", "field:0"], "Person_007": ["field:3", "field:0"],
	"Person_003": ["field:0"], "Person_041": ["field:3"],
}
const ROOMS := ["1C", "2C", "4A", "5B", "3B", "5A", "4B"]
const EXTRAS := [
	{"name": "Khach_0", "glb": "00003_Person_003", "seed": 103, "female": false, "shirt": "#d9d4c4", "pants": "#3a3a36", "home": "H95_84"},
	{"name": "Khach_1", "glb": "00002_Person_002", "seed": 104, "female": true, "shirt": "#7b5a44", "pants": "#1d1c1f", "home": "H69_84"},
	{"name": "Khach_2", "glb": "00006_Person_006", "seed": 105, "female": false, "shirt": "#6b7457", "pants": "#2e3238", "home": "H95_116"},
	{"name": "Khach_3", "glb": "00009_Person_009", "seed": 106, "female": true, "shirt": "#e8e4da", "pants": "#1f1f24", "home": "H69_132"},
	{"name": "Khach_4", "glb": "00010_Person_010", "seed": 107, "female": false, "shirt": "#4f6378", "pants": "#2b2b2b", "home": "H83_100"},
	{"name": "Khach_5", "glb": "00027_Person_038", "seed": 108, "female": true, "shirt": "#3e4a6a", "pants": "#1c1c20", "home": "H95_148"},
	{"name": "Khach_6", "glb": "00030_Person_041", "seed": 109, "female": false, "shirt": "#8a7a5e", "pants": "#34302b", "home": "H57_148"},
]
const CYCLISTS := [
	{"name": "XeDap_0", "glb": "00012_Person_023", "seed": 201, "kid": true, "paint": "#1d3f73", "home": "H83_68"},
	{"name": "XeDap_1", "glb": "00015_Person_026", "seed": 202, "kid": true, "paint": "#6a1d1a", "home": "H69_116"},
	{"name": "XeDap_2", "glb": "00019_Person_030", "seed": 203, "kid": true, "paint": "#27543a", "home": "H57_100"},
	{"name": "XeDap_3", "glb": "00004_Person_004", "seed": 204, "kid": false, "female": false, "paint": "#2b2b2b", "shirt": "#cfc8b4", "pants": "#2f2f33", "home": "H69_84"},
	{"name": "XeDap_4", "glb": "00008_Person_008", "seed": 205, "kid": false, "female": true, "paint": "#3b4a5a", "shirt": "#e6e1d3", "pants": "#1c1c20", "home": "H83_100"},
]
const LOOP_PLACES := {"loop:0": Vector2(-0.5, 48.0), "loop:1": Vector2(-18.0, 23.9), "loop:2": Vector2(-50.25, 40.0), "loop:3": Vector2(-26.0, 56.5)}

const ROADS := [
	["grid_x102", 3.5, [[-102.25, -40.25], [-102.25, -32.0], [-102.25, -16.0], [-102.25, -8.5], [-102.25, 0.0], [-102.25, 16.0], [-102.25, 23.9], [-102.25, 32.0], [-102.25, 48.0], [-102.25, 56.2]]],
	["grid_x76", 3.2, [[-76.0, -40.25], [-76.0, -32.0], [-76.0, -16.0], [-76.0, -8.5], [-76.0, 0.0], [-76.0, 16.0], [-76.0, 23.9], [-76.0, 32.0], [-76.0, 48.0], [-76.0, 56.2]]],
	["grid_x50", 3.5, [[-50.25, -40.25], [-50.25, -32.0], [-50.25, -16.0], [-50.25, -8.5], [-50.25, 0.0], [-50.25, 16.0], [-50.25, 23.9], [-50.25, 32.0], [-50.25, 40.0], [-50.25, 48.0], [-50.25, 56.3]]],
	["grid_z40", 3.5, [[-102.25, -40.25], [-89.0, -40.25], [-76.0, -40.25], [-63.0, -40.25], [-50.25, -40.25]]],
	["grid_z8", 3.2, [[-102.25, -8.5], [-89.0, -8.5], [-76.0, -8.5], [-63.0, -8.5], [-50.25, -8.5]]],
	["grid_z24", 3.2, [[-102.25, 23.9], [-89.0, 23.9], [-76.0, 23.9], [-63.0, 23.9], [-50.25, 23.9]]],
	["grid_z56", 3.5, [[-102.25, 56.2], [-89.0, 56.2], [-76.0, 56.2], [-63.0, 56.2], [-50.25, 56.3]]],
	["top_road", 3.0, [[-50.25, 23.9], [-44.0, 23.9], [-38.5, 23.9], [-32.0, 23.9], [-24.5, 23.9], [-18.0, 23.9], [-10.5, 23.9], [-6.0, 23.9], [-0.3, 23.9]]],
	["east_road", 3.0, [[-0.3, 23.9], [-0.4, 30.0], [-0.5, 40.0], [-0.5, 48.0], [-0.5, 50.7], [-2.3, 54.9], [-6.5, 56.7], [-14.0, 56.6], [-26.0, 56.5], [-36.0, 56.4], [-44.25, 56.3], [-50.25, 56.3]]],
	["dirt_north", 2.6, [[-0.3, 23.9], [-0.2, 16.0], [-0.2, 10.0], [-0.2, 0.0], [-0.2, -1.9], [-0.2, -9.0], [-0.2, -16.0], [-0.2, -23.0], [-0.2, -30.0], [-0.2, -35.0], [-0.2, -40.0], [-0.5, -43.0]]],
	["school_road", 2.8, [[-50.25, -40.25], [-44.0, -42.0], [-38.0, -44.6], [-32.0, -46.8], [-25.0, -49.4], [-20.4, -51.5]]],
	["school_path", 1.1, [[-20.4, -51.5], [-12.0, -47.6], [-4.0, -45.0], [-0.5, -43.0]]],
	["west_path", 1.1, [[-50.25, -32.0], [-47.0, -29.5], [-38.0, -26.0], [-31.5, -24.2], [-29.8, -21.4], [-25.0, -21.3], [-20.5, -21.8], [-15.0, -22.7], [-6.0, -23.3], [-0.2, -23.0]]],
	["field_path", 1.1, [[-0.2, -23.0], [5.0, -23.1], [10.5, -23.0], [18.0, -22.8], [25.0, -22.5], [35.0, -22.2], [44.0, -22.0], [55.0, -18.0], [62.0, -10.0], [70.0, 1.0], [76.0, 13.0], [81.0, 25.6]]],
	["bridge_south", 1.1, [[-0.2, -1.9], [4.0, -1.9], [7.0, -1.9], [10.5, -1.9], [14.0, -3.0]]],
	["lane_hedge", 0.9, [[-0.2, -9.0], [-5.6, -9.2], [-5.6, 0.0], [-5.6, 8.0]]],
	["lane_shops", 0.9, [[-18.0, 23.9], [-18.2, 17.0], [-19.0, 14.0]]],
	["school_gate", 1.6, [[-20.4, -51.5], [-20.3, -54.5], [-20.3, -57.5]]],
]
const CAR_ROADS := [
	[3.45, [[-102.25, -40.25], [-50.25, -40.25], [-50.25, 56.2], [-102.25, 56.2], [-102.25, -40.25]]],
	[3.0, [[-50.25, 23.9], [-0.4, 23.9], [-0.5, 56.7], [-50.25, 56.3]]],
	[3.0, [[-0.2, 23.9], [-0.2, -40.0]]],
]
const SHOP_X := [-38.5, -24.5, -10.5]
const SHOP_FRONT_Z := 21.9
const SHOP_STAND_Z := [20.1, 20.7]
const FIELDS := [
	["field:0", Rect2(13.0, -19.0, 22.0, 12.0), 18.0, -22.8],
	["field:1", Rect2(14.0, -42.0, 26.0, 13.0), 25.0, -22.5],
	["field:2", Rect2(53.0, -9.0, 16.0, 14.0), 62.0, -10.0],
	["field:3", Rect2(16.0, 2.0, 22.0, 16.0), 14.0, -3.0],
	["field:4", Rect2(72.0, -30.0, 18.0, 12.0), 55.0, -18.0],
]
const CLASS_DOORS := {
	"1C": Vector2(-36.0, -62.25), "2C": Vector2(-4.0, -62.25),
	"4A": Vector2(-36.75, -65.0), "5B": Vector2(-3.25, -65.0),
	"3B": Vector2(-36.75, -77.0), "5A": Vector2(-3.25, -77.0),
	"4B": Vector2(-3.25, -89.0),
}
const ANIMAL_KINDS := {
	"dog": {"walk": 1.7, "run": 4.4, "home_r": 13.0, "min_step": 2.5, "sleep": true,
		"graze_p": 0.2, "greet_r": 6.0, "greet_len": 10.0, "bark_p": 0.02, "greet_bark_p": 0.15},
	"buffalo": {"walk": 0.55, "run": 2.6, "home_r": 5.0, "min_step": 1.2,
		"graze_p": 0.7, "shy": 2.2, "moo_p": 0.02},
	"bird": {"walk": 2.6, "run": 6.5, "home_r": 12.0, "min_step": 4.0, "shy": 7.0},
	"fish": {"walk": 0.5, "run": 1.9, "home_r": 1.35, "min_step": 0.5,
		"graze_p": 0.4, "shy": 3.0, "splash_p": 0.01},
	"deer": {"walk": 0.9, "run": 5.0, "home_r": 4.0, "min_step": 1.5,
		"graze_p": 0.75, "shy": 6.5},
	"hare": {"walk": 1.1, "run": 4.2, "home_r": 3.5, "min_step": 1.0,
		"graze_p": 0.5, "shy": 5.0},
	"squirrel": {"walk": 1.0, "run": 3.8, "home_r": 3.0, "min_step": 0.8,
		"graze_p": 0.55, "shy": 4.0},
	"weasel": {"walk": 1.0, "run": 3.8, "home_r": 3.2, "min_step": 0.8,
		"graze_p": 0.5, "shy": 4.5},
}
# The graph as it was at f1ac46f, before the tables moved (probe 15/11).
const NODES := 164
const PLACES := 61
const PATH_H95_68_MARKET1 := [
	[-97.8, -32.0], [-102.25, -32.0], [-102.25, -16.0], [-102.25, -8.5],
	[-89.0, -8.5], [-76.0, -8.5], [-63.0, -8.5], [-50.25, -8.5],
	[-50.25, 0.0], [-50.25, 16.0], [-50.25, 23.9], [-44.0, 23.9],
	[-38.5, 23.9], [-32.0, 23.9], [-24.5, 23.9], [-24.5, 21.9],
]


# --- the compare: exact for words, a hair's width for floats -----------------------

func _same(a, b) -> bool:
	if a is Vector2 and b is Vector2:
		return (a as Vector2).distance_to(b as Vector2) < 0.0001
	if a is Rect2 and b is Rect2:
		return _same((a as Rect2).position, (b as Rect2).position) and _same((a as Rect2).size, (b as Rect2).size)
	if a is Array and b is Array:
		if (a as Array).size() != (b as Array).size():
			return false
		for i in (a as Array).size():
			if not _same(a[i], b[i]):
				return false
		return true
	if a is Dictionary and b is Dictionary:
		var ad: Dictionary = a
		var bd: Dictionary = b
		if ad.size() != bd.size():
			return false
		for k in ad:
			if not bd.has(k) or not _same(ad[k], bd[k]):
				return false
		return true
	if (a is float or a is int) and (b is float or b is int):
		return absf(float(a) - float(b)) < 0.0001
	return str(a) == str(b)


# The houses table the old houses() generated (order matters: the seeded
# fallback home pick hashes the array index).
func _old_houses() -> Array:
	var out: Array = []
	var cols := [[-95.0, -97.8, -102.25], [-83.0, -79.6, -76.0], [-69.0, -71.8, -76.0], [-57.0, -53.75, -50.25]]
	for c in cols:
		for hz in [-32.0, -16.0, 0.0, 16.0, 32.0, 48.0]:
			var door_x: float = c[1]
			if hz in [-16.0, 16.0, 48.0] and (c[0] == -95.0 or c[0] == -69.0):
				door_x -= 0.95
			out.append(["H%d_%d" % [int(-c[0]), int(hz + 100.0)], door_x, hz, c[2], hz])
	for hx in [-36.0, -23.0, -10.0]:
		out.append(["S%d" % int(-hx), hx, 31.3, hx, 23.9])
	out.append(["V10_35", -6.6, -35.0, -0.2, -35.0])
	out.append(["V12_16", -8.7, -16.0, -0.2, -16.0])
	out.append(["V40_14", -40.0, -10.5, -50.25, -8.5])
	out.append(["V27_7", -23.9, -7.0, -5.6, -9.2])
	out.append(["V10_4", -7.0, 8.3, -5.6, 8.0])
	out.append(["V25_45", -25.0, -47.2, -25.0, -49.4])
	out.append(["V25_25", -25.0, -22.0, -25.0, -21.3])
	out.append(["V39_35", -39.0, -32.6, -38.0, -26.0])
	out.append(["V23_12", -20.2, 12.0, -19.0, 14.0])
	return out


# --- the golden checks ---------------------------------------------------------------

func test_people_tables_load_out_to_the_old_consts() -> void:
	check(_same(LifeConfig.homes(), HOMES), "homes: the JSON is the old HOMES table")
	check(_same(LifeConfig.fields_of(), FIELDS_OF), "fields_of: the JSON is the old FIELDS_OF table")
	check(_same(LifeConfig.rooms(), ROOMS), "rooms: the JSON is the old ROOMS list")
	check(_same(LifeConfig.extras(), EXTRAS), "extras: the JSON is the old EXTRAS walkers")
	check(_same(LifeConfig.cyclists(), CYCLISTS), "cyclists: the JSON is the old CYCLISTS list")
	check(_same(LifeConfig.loop_places(), LOOP_PLACES), "loop_places: the JSON is the old LOOP_PLACES")


func test_nav_tables_load_out_to_the_old_consts() -> void:
	check(_same(LifeConfig.roads(), ROADS), "roads: the JSON is the old ROADS graph")
	check(_same(LifeConfig.car_roads(), CAR_ROADS), "car_roads: the JSON is the old CAR_ROADS")
	check(_same(LifeConfig.shop_x(), SHOP_X), "shop_x: the JSON is the old SHOP_X")
	check(absf(LifeConfig.shop_front_z() - SHOP_FRONT_Z) < 0.0001, "shop_front_z: %.2f" % LifeConfig.shop_front_z())
	check(_same(LifeConfig.shop_stand_z(), SHOP_STAND_Z), "shop_stand_z: the JSON is the old SHOP_STAND_Z")
	check(_same(LifeConfig.fields(), FIELDS), "fields: the JSON is the old FIELDS rects")
	check(_same(LifeConfig.class_doors(), CLASS_DOORS), "class_doors: the JSON is the old CLASS_DOORS")
	check(_same(LifeConfig.shop_row(), Rect2(-48.5, 23.0, 46.5, 1.8)), "shop_row: the JSON is the old SHOP_ROW")
	check(_same(LifeConfig.school_gate_out(), Vector2(-20.4, -51.5)), "school_gate_out")
	check(_same(LifeConfig.school_gate_in(), Vector2(-20.3, -57.5)), "school_gate_in")
	check(_same(LifeConfig.school_yard(), Rect2(-31.0, -80.0, 21.0, 20.0)), "school_yard")


func test_houses_load_out_to_the_old_generation() -> void:
	check(_same(Nav.houses(), _old_houses()), "houses: the JSON is the list the old generator built")


func test_animal_kinds_load_out_to_the_old_consts() -> void:
	check(_same(LifeConfig.animal_kinds(), ANIMAL_KINDS), "animal kinds: the JSON is the old KIND table")


func test_the_graph_built_from_the_json_is_the_old_graph() -> void:
	var v = Nav.new()
	v.build()
	check(v.pos.size() == NODES, "the road graph has its %d nodes (now %d)" % [NODES, v.pos.size()])
	check(v.places.size() == PLACES, "the graph has its %d places (now %d)" % [PLACES, v.places.size()])
	# (the loop:N corners are NpcLife's own additions on top of the graph)
	for k in ["H57_148", "V23_12", "market:2", "field:4", "class:4B", "school_yard"]:
		check(v.places.has(k), "place %s still exists" % k)
	var path: PackedVector3Array = v.astar.get_point_path(v.places["H95_68"], v.places["market:1"])
	check(path.size() == PATH_H95_68_MARKET1.size(), "the H95_68 -> market:1 route has its %d points (now %d)" % [PATH_H95_68_MARKET1.size(), path.size()])
	for i in mini(path.size(), PATH_H95_68_MARKET1.size()):
		check(Vector2(path[i].x, path[i].z).distance_to(Vector2(PATH_H95_68_MARKET1[i][0], PATH_H95_68_MARKET1[i][1])) < 0.001,
			"route point %d sits where it did (%s)" % [i, path[i]])
