extends Node3D
# game/life/NpcLife.gd — the villagers' days (village life: NPC daily
# schedules). Owns every NPC's movement: the scene's Person_ villagers,
# farmers, pupils and shop clerks, Mẹ in her yard, a few extra adult
# pedestrians and the NPC cyclists.
#
#   NpcSchedule says what each one does now (seeded by id + day, so a day
#   replays the same); VillageNav routes them over the roads, keeping to the
#   right-hand edge; this node walks them along those lines, then acts out
#   the activity at the destination: farmers kneel in the fields and move
#   down the rows, villagers browse the shop fronts, visit a neighbour's door,
#   do chores round their own door or stroll; pupils play in the school yard
#   or go into class; clerks keep their counter; Mẹ moves between the door,
#   the yard and her vegetable plot. Two or three standing near each other
#   fall to chatting. At night everyone goes indoors (hidden) and comes out
#   again in the morning.
#
#   The player within ENGAGE_RANGE stops the nearest one, who turns to face
#   them (so the E / T prompt and the action always name the same person);
#   the others step round the player and each other.
#
#   Far from the camera an NPC is cheap: its AnimationPlayer runs by hand at
#   a lower rate (or not at all), no rays, and past LOD_HIDE it isn't drawn.
#   After a jump of the clock (a test, a save, the start of the game) every
#   NPC is put straight where its schedule has it (resync()).
#
# SceneRebuilder keeps the knock-down (npc_knocked) and the npc_states dicts;
# a state's "speed" <= 0 holds that NPC where it is (VerifyGame moves a job
# giver by hand), and knocked NPCs are left to SceneRebuilder until they
# stand up again.

const Schedule = preload("res://game/life/npc/NpcSchedule.gd")
const Nav = preload("res://game/life/npc/VillageNav.gd")
const Bicycle = preload("res://game/life/vehicles/Bicycle.gd")
const BikePose = preload("res://game/life/vehicles/BikePose.gd")
const BikeRules = preload("res://game/life/vehicles/BikeRules.gd")
const HouseBuilder = preload("res://game/life/village/HouseBuilder.gd")

const GROUND_COVER := 1 << 18
const VEHICLE_LAYER := 1 << 11
const RAY_MASK := 0xFFFFFFFF & ~GROUND_COVER & ~VEHICLE_LAYER # walls, fences, trees
const LOD_NEAR := 32.0 # full rate: rays, ground ray, animation every frame
const LOD_MID := 95.0 # animation at ~12 Hz, flat ground height
const LOD_HIDE := 165.0 # not drawn, animation stopped, moved twice a second
const BIKE_IK_RANGE := 60.0 # cyclists nearer than this get the full BikePose rider
const ENGAGE_RANGE := 3.0 # = SceneRebuilder._aff_nearest_villager's reach
const RELEASE_RANGE := 3.6
const ENGAGE_HOLD := 12.0 # s the player stands about before the villager gives up waiting and walks on (R4c)
const ENGAGE_REARM := 1.5 # m the player must walk off before anyone engages again
const STILL_EPS := 0.35 # m of shuffling that still counts as standing still
const PASS_BY_R := 2.4 # m: a villager walking past the player may say hello (R4c)
const PASS_BY_P := 0.3 # chance per second while passing
const PASS_LINES := ["Chào cháu nhé!", "Đi đâu đấy cháu?", "Trời nắng thế, cháu nhớ đội nón nhé!", "Cháu đi học đấy à?"]

# Micro-life (R4c): the poses an idle NPC drifts through at a place — the
# market browser folds their arms, a visitor talks, someone resting squats
# in the shade. _rest_pose picks the pose on arrival; a fidget is a seeded
# change while they stand, so a long stay does not freeze in one clip.
const FIDGET_POSES := {
	"market": ["Idle", "Idle_FoldArms_Loop"],
	"visit": ["Idle_Talking", "Idle_FoldArms_Loop", "Idle"],
	"door": ["Idle_FoldArms_Loop", "Idle"],
	"rest": ["Crouch_Idle", "Idle"],
	"yard": ["Idle", "Idle_FoldArms_Loop", "Fixing_Kneeling"],
	"school": ["Idle", "Idle_Talking"],
}
const FIDGET_GAP := [9.0, 26.0] # s between fidgets
const WALK_REF_ADULT := 1.3 # m/s the Walk clip covers at speed_scale 1
const WALK_REF_KID := 1.02
const JOG_REF_KID := 2.5
const CLOSED_TEXT := "Quán đã đóng cửa — mai quay lại nhé"
const NOT_OPEN_TEXT := "Quán chưa mở cửa — sáng mai 6 giờ quay lại nhé"

# Home of each scene villager (a VillageNav house key). Families share.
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

# The extra adult pedestrians: 1991 village dress (áo bà ba, plain shirts).
const EXTRAS := [
	{"name": "Khach_0", "glb": "00003_Person_003", "seed": 103, "female": false, "shirt": "#d9d4c4", "pants": "#3a3a36", "home": "H95_84"},
	{"name": "Khach_1", "glb": "00002_Person_002", "seed": 104, "female": true, "shirt": "#7b5a44", "pants": "#1d1c1f", "home": "H69_84"},
	{"name": "Khach_2", "glb": "00006_Person_006", "seed": 105, "female": false, "shirt": "#6b7457", "pants": "#2e3238", "home": "H95_116"},
	{"name": "Khach_3", "glb": "00009_Person_009", "seed": 106, "female": true, "shirt": "#e8e4da", "pants": "#1f1f24", "home": "H69_132"},
	{"name": "Khach_4", "glb": "00010_Person_010", "seed": 107, "female": false, "shirt": "#4f6378", "pants": "#2b2b2b", "home": "H83_100"},
	{"name": "Khach_5", "glb": "00027_Person_038", "seed": 108, "female": true, "shirt": "#3e4a6a", "pants": "#1c1c20", "home": "H95_148"},
	{"name": "Khach_6", "glb": "00030_Person_041", "seed": 109, "female": false, "shirt": "#8a7a5e", "pants": "#34302b", "home": "H57_148"},
]
# The NPC cyclists: pupils in uniform to and from school, adults on errands.
const CYCLISTS := [
	{"name": "XeDap_0", "glb": "00012_Person_023", "seed": 201, "kid": true, "paint": "#1d3f73", "home": "H83_68"},
	{"name": "XeDap_1", "glb": "00015_Person_026", "seed": 202, "kid": true, "paint": "#6a1d1a", "home": "H69_116"},
	{"name": "XeDap_2", "glb": "00019_Person_030", "seed": 203, "kid": true, "paint": "#27543a", "home": "H57_100"},
	{"name": "XeDap_3", "glb": "00004_Person_004", "seed": 204, "kid": false, "female": false, "paint": "#2b2b2b", "shirt": "#cfc8b4", "pants": "#2f2f33", "home": "H69_84"},
	{"name": "XeDap_4", "glb": "00008_Person_008", "seed": 205, "kid": false, "female": true, "paint": "#3b4a5a", "shirt": "#e6e1d3", "pants": "#1c1c20", "home": "H83_100"},
]
# The race loop's four corners, for the pupils' after-school ride.
const LOOP_PLACES := {"loop:0": Vector2(-0.5, 48.0), "loop:1": Vector2(-18.0, 23.9), "loop:2": Vector2(-50.25, 40.0), "loop:3": Vector2(-26.0, 56.5)}

var game = null
var nav = null
var npcs: Array = [] # every NPC's dict (see _new_npc)
var by_node := {} # node -> its dict
var cyclists: Array = [] # the cyclists' dicts (also in npcs)
var extras: Array = [] # the extra pedestrians' nodes
var mother = null # Mẹ's dict
var day := -1
var engaged: Node3D = null # the NPC stopped by the player
var resyncs := 0
var update_usec := 0 # the last update()'s cost (PerfNpc / captures)
var nav_blocked := 0
var nav_validated := false # the edges were checked against the walls (_validate_nav, after the ground cover bake)
var _last_minute := -1.0
var _frame := 0
var _cam := Vector3.ZERO
var _player := Vector3.ZERO
var _space: PhysicsDirectSpaceState3D = null
var _exclude: Array[RID] = []
var _clock := 0.0 # real seconds, for the once-a-second rolls
var _still_anchor := Vector3.ZERO # where the player stood last
var _still_t := 0.0 # s they have stood about there (R4c: the engage release)
var _engage_released := {} # node -> true: walked on from a player who just stands there


func setup(g) -> void:
	game = g
	name = "NpcLife"
	nav = Nav.new()
	nav.build()
	for key in LOOP_PLACES:
		nav.places[key] = nav.nearest_node(LOOP_PLACES[key], true)
	if game.is_inside_tree():
		_space = game.get_world_3d().direct_space_state
		if game.player != null:
			_exclude.append(game.player.get_rid())
		var pb = game.get("bike")
		if pb != null and pb.get("body") != null:
			_exclude.append(pb.body.get_rid()) # the player's bike: wherever it's parked
	if _nav_ground_ready():
		_validate_nav()
	_register_people()
	_make_extras()
	_make_cyclists()
	_register_mother()
	for n in npcs:
		_manual_anim(n)
	resync()
	print("NPC LIFE: %d people (%d extra walkers, %d cyclists), nav %d nodes, %s" % [npcs.size(), extras.size(), cyclists.size(), nav.pos.size(), ("%d blocked edges" % nav_blocked) if nav_validated else "edges checked once the ground cover is baked"])


# The edges are checked against the walls with rays at knee and chest height
# over the walked-on ground (_ray_ground). The drawn roads, yards and floors
# only get their collision from the ground cover bake, which runs over the
# first frames after _ready; before it the rays start from the flat terrain
# (in the school yard 0.2 m under the yard) and clip knee-high props beside
# the way. So the check waits for the bake (update() runs it then).
func _nav_ground_ready() -> bool:
	var gc = game.get("ground_cover") if game != null else null
	return gc == null or bool(gc.get("done"))


func _validate_nav() -> void:
	nav_validated = true
	if _space == null:
		return
	var blocked: Array = nav.validate(_space, RAY_MASK, func(x: float, z: float) -> float: return _ray_ground(x, z), _exclude)
	nav_blocked = blocked.size()
	for e in blocked:
		var hit: Dictionary = Nav.edge_hit(_space, RAY_MASK, func(x: float, z: float) -> float: return _ray_ground(x, z), nav.pos[e[0]], nav.pos[e[1]], _exclude)
		var what = hit.get("collider")
		print("NPC nav: edge %s -> %s is blocked by %s at %s" % [nav.pos[e[0]], nav.pos[e[1]], what.get_path() if what is Node else what, hit.get("position")])
	print("NPC nav: edges checked, %d blocked" % nav_blocked)


# --- setup ------------------------------------------------------------------------

func _new_npc(node: Node3D, id: String, role: String, info: Dictionary, rig: Dictionary, kid: bool, speed: float) -> Dictionary:
	var n := {
		"node": node, "id": id, "role": role, "info": info, "rig": rig, "kid": kid,
		"speed": speed, "plan": [], "seg": {}, "mode": "hidden", "line": PackedVector2Array(),
		"s": 0.0, "len": 0.0, "cur": 0, "anchor": -1, "dest": "", "goal": Vector2.ZERO,
		"spot": Vector2.INF, "wait": 0.0, "pose": "Idle", "face": NAN, "partner": null,
		"dodge": 0.0, "blocked": 0.0, "walked": 0.0, "anim_acc": 0.0, "lod": 0, "slow_acc": 0.0,
		"was_held": false, "run": false, "stroll_n": 0, "spot_n": 0, "gy": node.position.y, "gy_t": 0.0,
		"bike": null, "cur_s": 0.0, "snap": false, "cur_speed": 0.0, "target_id": -1, "gy_off": 0.0,
	}
	n.slot = npcs.size()
	npcs.append(n)
	by_node[node] = n
	return n


func _rig_info(node: Node3D) -> Dictionary:
	var rigs = game.npc_rigs.get(node, {})
	if rigs is Dictionary and rigs.has("realism"):
		return rigs.realism
	if game.realism == null:
		return {}
	for leg in node.find_children("*Leg_L", "Node3D", true, false):
		var info: Dictionary = game.realism.rigs.get(leg.get_parent(), {})
		if not info.is_empty():
			if rigs is Dictionary:
				rigs["realism"] = info
			return info
	return {}


func _register_people() -> void:
	var houses: Array = nav.house_keys()
	var clerks := {}
	for i in game.shop_clerks.size():
		if game.shop_clerks[i] != null:
			clerks[game.shop_clerks[i]] = i
	for person in game.people:
		var id := str(person.name)
		var state: Dictionary = game.npc_states.get(person, {})
		var role := str(state.get("role", "villager"))
		var pupil: bool = game.realism != null and game.realism.is_pupil(id)
		var life := role
		if clerks.has(person):
			life = "clerk"
		elif pupil:
			life = "pupil"
		elif role == "farmer":
			life = "farmer"
		var home := str(HOMES.get(id, houses[absi(id.hash()) % houses.size()]))
		var info := {"home": home, "markets": 3, "rooms": ROOMS, "fields": FIELDS_OF.get(id, []),
			"houses": _friends(id, home, houses), "group": home.get_slice("_", 0)}
		var speed := 0.95 + Schedule.rand(id, 0, "speed") * 0.3
		if life == "farmer":
			speed = 0.9 + Schedule.rand(id, 0, "speed") * 0.2
		elif life == "pupil":
			speed = 1.0 + Schedule.rand(id, 0, "speed") * 0.25
		var n := _new_npc(person, id, life, info, _rig_info(person), pupil, speed)
		if life == "clerk":
			var i: int = clerks[person]
			n["shop"] = i
			var post: Vector3 = game.shop_clerk_homes[i]
			var yaw: float = game.shop_clerk_face.get(person, 0.0)
			n["post"] = Vector2(post.x, post.z)
			n["back"] = Vector2(post.x, post.z) - Vector2(sin(yaw), cos(yaw)) * 1.4
		state["speed"] = speed # the old clerks had 0: that now means "held"


# A few neighbours' doors an NPC may drop in on (stable per NPC).
func _friends(id: String, home: String, houses: Array) -> Array:
	var out: Array = []
	for k in 6:
		var h = Schedule.pick(id, 0, "friend%d" % k, houses)
		if h != null and str(h) != home and not out.has(h):
			out.append(h)
	return out


func _build_body(glb: String, node_name: String, child: bool, seed: int, outfit: Dictionary) -> Dictionary:
	var path := "res://assets/models/%s.glb" % glb
	if not ResourceLoader.exists(path) or game.realism == null or game.realism.characters == null:
		return {}
	var wrapper := (load(path) as PackedScene).instantiate() as Node3D
	if wrapper == null:
		return {}
	wrapper.name = node_name
	add_child(wrapper)
	var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
	if legs.is_empty():
		return {"node": wrapper, "info": {}}
	var body := legs[0].get_parent() as Node3D
	var info: Dictionary = game.realism.characters.build(body, child, seed, outfit)
	body.set_meta("retargeted", true)
	var rig := {
		"legs": [wrapper.find_child("*Leg_L", true, false), wrapper.find_child("*Leg_R", true, false)],
		"arms": [wrapper.find_child("*Arm_L", true, false), wrapper.find_child("*Arm_R", true, false)],
		"realism": info,
	}
	return {"node": wrapper, "info": info, "rig": rig}


func _outfit(spec: Dictionary) -> Dictionary:
	var o := {}
	if not bool(spec.get("kid", false)):
		o["scarf"] = false # the red scarf is the pupils' (khăn quàng đỏ)
	if spec.has("female"):
		o["female"] = bool(spec.female)
		if bool(spec.female):
			o["hair_style"] = "Hair_Buns"
			o["hair"] = Color("#1b1714")
	if spec.has("shirt"):
		o["shirt"] = Color(str(spec.shirt))
		o["sleeve"] = 1.0
	if spec.has("pants"):
		o["pants"] = Color(str(spec.pants))
		o["pants_len"] = 1.0
	return o


func _make_extras() -> void:
	var houses: Array = nav.house_keys()
	for spec in EXTRAS:
		var built := _build_body(str(spec.glb), str(spec.name), false, int(spec.seed), _outfit(spec))
		if built.is_empty():
			continue
		var node: Node3D = built.node
		var id := str(spec.name)
		extras.append(node)
		game.people.append(node)
		game.npc_rigs[node] = built.get("rig", {"legs": [], "arms": []})
		var speed := 0.95 + Schedule.rand(id, 0, "speed") * 0.3
		game.npc_states[node] = {"role": "walker", "points": [], "target": 0, "speed": speed}
		game.entity_bases[node] = node.position
		var home := str(spec.home)
		var info := {"home": home, "markets": 3, "fields": [], "houses": _friends(id, home, houses), "group": home.get_slice("_", 0)}
		_new_npc(node, id, "walker", info, built.get("info", {}), false, speed)


func _make_cyclists() -> void:
	var houses: Array = nav.house_keys()
	var i := 0
	for spec in CYCLISTS:
		var kid := bool(spec.kid)
		var built := _build_body(str(spec.glb), str(spec.name), kid, int(spec.seed), _outfit(spec))
		if built.is_empty():
			continue
		var b = Bicycle.new()
		b.setup(null)
		b.name = "NpcBike_%d" % i
		add_child(b)
		b._mat("paint").albedo_color = Color(str(spec.paint))
		b.scale = Vector3.ONE * b.rider_scale(not kid) # a grown-up's bicycle is bigger
		b.set_process(false) # NpcLife sets the rider pose's weight itself
		b.set_physics_process(false)
		if b.body != null:
			b.body.collision_layer = 0 # a moving bike: the player isn't blocked by a frame box
			b.body.collision_mask = 0
		var info: Dictionary = built.get("info", {})
		if not info.is_empty():
			var skels: Array = (info.model as Node).find_children("", "Skeleton3D", true, false)
			if not skels.is_empty() and info.get("anim") != null:
				var mod = BikePose.new()
				mod.name = "BikePose"
				mod.bike = b
				mod.setup(skels[0], info.anim)
				mod.active = false
				mod.influence = 0.0
				skels[0].add_child(mod)
				b.modifier = mod
				var leg: float = mod.leg_length(skels[0])
				if leg > 0.05:
					b.scale = Vector3.ONE * b.fit_leg(leg, not kid) # sized to this rider's legs
		b.state = Bicycle.State.RIDING
		var id := str(spec.name)
		var home := str(spec.home)
		var info2 := {"home": home, "markets": 3, "fields": ["field:0", "field:3"], "houses": _friends(id, home, houses), "group": home.get_slice("_", 0)}
		var speed := (3.2 if kid else 3.8) + Schedule.rand(id, 0, "speed") * 0.9
		var n := _new_npc(built.node, id, "cyclist_kid" if kid else "cyclist_adult", info2, info, kid, speed)
		n.bike = b
		# one of the people: the traffic brakes for them, E greets them, a
		# stick or a Kamehameha knocks them off the bike
		var node: Node3D = built.node
		game.people.append(node)
		game.npc_rigs[node] = built.get("rig", {"legs": [], "arms": []})
		game.npc_states[node] = {"role": "student" if kid else "walker", "points": [], "target": 0, "speed": speed}
		game.entity_bases[node] = node.position
		n["body_scale"] = 0.94 if kid else 1.0
		cyclists.append(n)
		i += 1


func _register_mother() -> void:
	var home = game.get("home")
	if home == null or home.mother == null:
		return
	var info: Dictionary = home.get("_mother_info") if home.get("_mother_info") != null else {}
	mother = _new_npc(home.mother, "me", "mother", {"home": "me"}, info, false, 0.8)


# Every NPC's AnimationPlayer is advanced by hand (LOD).
func _manual_anim(n: Dictionary) -> void:
	var anim: AnimationPlayer = n.rig.get("anim")
	if anim != null:
		if game.get("anim_lod") != null:
			game.anim_lod.release(anim) # advanced here, not by AnimLod as well
		anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL


# --- clock --------------------------------------------------------------------------

func _minute() -> float:
	return float(game.clock.minute()) if game.clock != null else float(game.minute)


func _day() -> int:
	return int(game.clock.day_index()) if game.clock != null else 0


# Real seconds per game minute.
func _sec_per_min() -> float:
	if game.clock != null and str(game.clock.mode) == "free":
		return 1.0 / float(game.clock.FREE_RATE)
	return 60.0


func _plan(n: Dictionary) -> Array:
	if int(n.get("plan_day", -99)) != day:
		n.plan = Schedule.day_plan(str(n.role), str(n.id), day, n.info)
		n["plan_day"] = day
	return n.plan


# Everyone straight to where the schedule has them now: travellers part way
# along their route (by the time since they set off), the rest at their spot.
func resync() -> void:
	day = _day()
	var minute := _minute()
	_last_minute = minute
	resyncs += 1
	engaged = null
	_engage_released = {} # a clock jump starts the engage rules afresh
	_still_t = 0.0
	for n in npcs:
		n.partner = null
		n.stroll_n = 0
		n.spot_n = 0
		n.dodge = 0.0
		var plan := _plan(n)
		var seg := Schedule.segment_at(plan, minute)
		n.seg = seg
		var prev: Dictionary = plan[int(seg.index) - 1] if int(seg.index) > 0 else seg
		# from home (so the same day always replays the same way)
		var home_id: int = nav.places.get(str(n.info.get("home", "")), -1)
		n.anchor = home_id
		if home_id >= 0:
			_place_at(n, nav.pos[home_id])
		# where they set off from: the previous segment's place
		var start := _resolve(n, str(prev.dest), int(seg.index) - 1)
		var start_pos: Vector2 = start.end if start.end != Vector2.INF else nav.pos.get(start.id, Vector2(n.node.position.x, n.node.position.z))
		n.anchor = int(start.id)
		_place_at(n, start_pos)
		_go(n, seg)
		var elapsed: float = maxf(0.0, (minute - float(seg.start)) * _sec_per_min())
		n.snap = true
		_move_on_line(n, minf(float(n.len), float(n.speed) * elapsed))
		if n.bike != null:
			n.cur_speed = float(n.speed) * 0.8
			_pose_cyclist(n, 0.0)
		if float(n.s) >= float(n.len) - 0.01:
			_arrive(n)
		elif n.bike == null:
			_pose(n, "Walk")
		n.snap = false


# --- destinations ---------------------------------------------------------------------

# Where `dest` is for NPC n: {id: nav node (-1 = none), end: the spot to stand
# on (INF = the node itself), direct: a straight walk (no roads), hide, face}.
func _resolve(n: Dictionary, dest: String, salt: int) -> Dictionary:
	var out := {"id": -1, "end": Vector2.INF, "direct": false, "face": NAN}
	var id := str(n.id)
	var r1 := Schedule.rand(id, day, "spot%d_%s" % [salt, dest])
	var r2 := Schedule.rand(id, day, "spot%d_%s_b" % [salt, dest])
	if str(n.role) == "mother": # Mẹ never leaves her lot: straight walks in the yard
		out.direct = true
		out.end = _mother_spot(dest, r1, r2)
		out.face = atan2(-1.0, 0.0) if dest == "door" else NAN
		return out
	match dest:
		"home":
			out.id = nav.places.get(str(n.info.home), -1)
		"yard":
			out.id = nav.places.get(str(n.info.home), -1)
			out.end = _yard_spot(n, r1, r2)
		"counter":
			out.direct = true
			out.end = n.get("post", Vector2.ZERO)
		"back":
			out.direct = true
			out.end = n.get("back", Vector2.ZERO)
		"door", "garden":
			out.direct = true
			out.end = _mother_spot(dest, r1, r2)
		"stroll":
			out.id = _stroll_node(n, salt)
		"school_yard":
			out.id = nav.places.get("school_yard", -1)
			out.end = _area_spot(nav.place_area["school_yard"], nav.place_pos("school_yard"), r1, r2)
		_:
			if dest.begins_with("market:"):
				out.id = nav.places.get(dest, -1)
				var i := int(dest.get_slice(":", 1))
				var front: Vector2 = nav.place_pos(dest)
				out.end = _checked(front, Vector2(Nav.SHOP_X[i] - 2.2 + r1 * 4.4, lerpf(Nav.SHOP_STAND_Z[0], Nav.SHOP_STAND_Z[1], r2)))
				out.face = atan2(Nav.SHOP_X[i] - out.end.x, 18.8 - out.end.y)
			elif dest.begins_with("field:"):
				out.id = nav.places.get(dest, -1)
				out.end = _field_spot(dest, r1, r2, nav.place_pos(dest))
			elif dest.begins_with("class:") or dest.begins_with("loop:") or dest == "school_gate_in":
				out.id = nav.places.get(dest, -1)
			elif nav.has_place(dest): # a house: stand before its door
				out.id = nav.places[dest]
				var door: Vector2 = nav.place_pos(dest)
				var road: Vector2 = nav.pos[_road_of(out.id)]
				var away := (road - door).normalized()
				out.end = _checked(door, Nav.off_traffic(door + away * 1.3 + Nav.right_of(away) * (r1 - 0.5)))
				out.face = atan2(door.x - out.end.x, door.y - out.end.y)
	# a cyclist riding about passes by on the road (only wheels the bike in
	# to the place itself when the errand is due)
	if n.bike != null and str(n.seg.get("act", "")) == "ride" and int(out.id) >= 0 and float(nav.half_w[int(out.id)]) <= 0.0:
		out.id = _road_of(int(out.id))
		out.end = Vector2.INF
	return out


# The road node a place hangs off.
func _road_of(place_id: int) -> int:
	for c in nav.astar.get_point_connections(place_id):
		if float(nav.half_w[c]) > 0.0:
			return c
	return place_id


func _yard_spot(n: Dictionary, r1: float, r2: float) -> Vector2:
	var pid: int = nav.places.get(str(n.info.home), -1)
	if pid < 0:
		return Vector2.INF
	var door: Vector2 = nav.pos[pid]
	var road: Vector2 = nav.pos[_road_of(pid)]
	var away := (road - door).normalized()
	# along the front of the house, a step or so out from the door (not out
	# on the road)
	var out := minf(0.5 + r1 * 1.0, maxf(0.3, door.distance_to(road) - 3.8))
	return _checked(door, Nav.off_traffic(door + away * out + Nav.right_of(away) * (r2 - 0.5) * 5.0))


func _area_spot(area: Rect2, from: Vector2, r1: float, r2: float) -> Vector2:
	return _checked(from, Vector2(area.position.x + r1 * area.size.x, area.position.y + r2 * area.size.y))


func _field_spot(key: String, r1: float, r2: float, from: Vector2) -> Vector2:
	var area: Rect2 = nav.place_area.get(key, Rect2(from, Vector2.ONE))
	for k in 4:
		var p := Vector2(area.position.x + fposmod(r1 + k * 0.37, 1.0) * area.size.x, area.position.y + fposmod(r2 + k * 0.61, 1.0) * area.size.y)
		if _in_pen(p) or _wet(p):
			continue
		var q := _checked(from, p)
		if q.distance_to(from) > 1.0 or k == 3:
			return q
	return from


func _in_pen(p: Vector2) -> bool:
	var vj = game.get("village_jobs")
	return vj != null and vj.has_method("pen_contains") and vj.pen_contains(Vector3(p.x, 0.0, p.y))


func _wet(p: Vector2) -> bool:
	var f = game.get("fishing")
	return f != null and f.has_method("near_water") and f.near_water(Vector3(p.x, 0.0, p.y))


# Mẹ's spots in the lot's local frame (+z toward the road, the yard in front
# of the house; the vegetable plot VEG_PLOT on the right).
const MOTHER_YARD := [Vector3(-1.5, 0.0, 2.9), Vector3(-5.6, 0.0, 3.4), Vector3(-4.2, 0.0, 5.3), Vector3(0.6, 0.0, 3.8), Vector3(-7.0, 0.0, 2.4), Vector3(-2.2, 0.0, 5.6)]

func _mother_spot(dest: String, r1: float, r2: float) -> Vector2:
	var local: Vector3
	if dest == "garden":
		local = Vector3(lerpf(HouseBuilder.VEG_PLOT[0] + 0.6, HouseBuilder.VEG_PLOT[2] - 0.6, r1), 0.0, lerpf(HouseBuilder.VEG_PLOT[1] + 0.9, HouseBuilder.VEG_PLOT[3] - 0.6, r2))
	elif dest == "door":
		local = HouseBuilder.MOTHER
	else:
		local = MOTHER_YARD[mini(int(r1 * MOTHER_YARD.size()), MOTHER_YARD.size() - 1)]
	var w := HouseBuilder.to_world(local)
	return Vector2(w.x, w.z)


# A road node 20..70 m off for a stroll (seeded by the NPC and the count).
func _stroll_node(n: Dictionary, salt: int) -> int:
	var here: Vector2 = Vector2(n.node.position.x, n.node.position.z)
	if int(n.anchor) >= 0 and nav.pos.has(int(n.anchor)):
		here = nav.pos[int(n.anchor)]
	var ids: Array = nav.pos.keys()
	var k := int(n.stroll_n)
	for attempt in 12:
		var r := Schedule.rand(str(n.id), day, "stroll%d_%d_%d" % [salt, k, attempt])
		var id: int = ids[mini(int(r * ids.size()), ids.size() - 1)]
		if float(nav.half_w[id]) <= 0.0:
			continue
		var d := (nav.pos[id] as Vector2).distance_to(here)
		if d > 20.0 and d < 70.0:
			return id
	return nav.nearest_node(here, true)


# `to` if the straight way from `from` is clear of walls, else a point short
# of the obstacle (or `from`).
func _checked(from: Vector2, to: Vector2) -> Vector2:
	if _space == null or from == Vector2.INF:
		return to
	var d := to - from
	if d.length() < 0.05:
		return to
	for h in [0.5, 1.2]:
		var a := Vector3(from.x, _ray_ground(from.x, from.y) + h, from.y)
		var b := Vector3(to.x, _ray_ground(to.x, to.y) + h, to.y)
		var q := PhysicsRayQueryParameters3D.create(a, b + (b - a).normalized() * 0.45, RAY_MASK)
		q.exclude = _exclude
		var hit := _space.intersect_ray(q)
		if not hit.is_empty() and (hit.normal as Vector3).y < 0.6:
			var p: Vector3 = hit.position
			var back := Vector2(p.x, p.z) - d.normalized() * 0.6
			return back if back.distance_to(from) > 0.3 and d.dot(back - from) > 0.0 else from
	return to


# --- moving ---------------------------------------------------------------------------

# Sets NPC n off toward segment `seg`'s destination.
func _go(n: Dictionary, seg: Dictionary) -> void:
	var dest := str(seg.dest)
	n.dest = dest
	n.partner = null
	n.spot = Vector2.INF
	n.face = NAN
	var t := _resolve(n, dest, int(seg.get("index", 0)))
	var here := Vector2(n.node.position.x, n.node.position.z)
	var line: PackedVector2Array
	if bool(t.direct):
		line = PackedVector2Array([here, _checked(here, t.end)])
	elif int(t.id) < 0:
		line = PackedVector2Array([here])
	else:
		var gap: float = Nav.BIKE_GAP if n.bike != null else Nav.PED_GAP
		line = _route_from(n, here, int(t.id), gap, t.end)
	n.line = line
	n.len = Nav.length_of(line)
	n.s = 0.0
	n.cur = 0
	n.cur_s = 0.0
	n.goal = line[line.size() - 1] if line.size() > 0 else here
	n.face = t.face
	n.target_id = int(t.id)
	n.mode = "travel"
	n.run = false
	if n.bike == null and bool(n.kid) and str(seg.act) == "school" and Schedule.rand(str(n.id), day, "run%d" % int(seg.get("index", 0))) < 0.25:
		n.run = true # late for school: running


# The line from `here`: out of the place it is at (its anchor node) first,
# then over the roads.
func _route_from(n: Dictionary, here: Vector2, to_id: int, gap: float, end: Vector2) -> PackedVector2Array:
	var anchor := int(n.anchor)
	if anchor < 0 or not nav.pos.has(anchor) or anchor == to_id:
		if anchor == to_id and anchor >= 0:
			var pts := PackedVector2Array([here])
			if end != Vector2.INF:
				pts.append(end)
			else:
				pts.append(nav.pos[to_id])
			return pts
		return nav.route(here, to_id, gap, end)
	var ids: PackedInt64Array = nav.astar.get_id_path(anchor, to_id)
	if ids.is_empty():
		return nav.route(here, to_id, gap, end)
	return nav.line_through(here, ids, gap, end)


func _place_at(n: Dictionary, p: Vector2) -> void:
	var node: Node3D = n.node
	node.position = Vector3(p.x, _flat_ground(p.x, p.y), p.y)


# Moves n `step` metres further along its line (s), with the sideways dodge.
func _move_on_line(n: Dictionary, step: float) -> void:
	var line: PackedVector2Array = n.line
	if line.is_empty():
		return
	n.s = minf(float(n.s) + step, float(n.len))
	# walk the cursor to the segment holding s
	var cur := int(n.cur)
	var acc: float = float(n.get("cur_s", 0.0)) if cur > 0 else 0.0
	if cur == 0:
		acc = 0.0
	while cur < line.size() - 2 and acc + line[cur].distance_to(line[cur + 1]) < float(n.s):
		acc += line[cur].distance_to(line[cur + 1])
		cur += 1
	n.cur = cur
	n.cur_s = acc
	var p: Vector2
	var dir := Vector2.ZERO
	if line.size() == 1:
		p = line[0]
	else:
		var a := line[cur]
		var b := line[cur + 1]
		var seg := a.distance_to(b)
		p = a.lerp(b, clampf((float(n.s) - acc) / maxf(seg, 0.001), 0.0, 1.0))
		dir = (b - a) / maxf(seg, 0.001)
	if dir != Vector2.ZERO:
		p += Nav.right_of(dir) * -float(n.dodge) # dodge to the left
		n["dir"] = dir
	var node: Node3D = n.node
	var y := _ground(n, p)
	node.position = Vector3(p.x, y, p.y)


# --- the frame ------------------------------------------------------------------------

func update(delta: float) -> void:
	if game == null:
		return
	if not nav_validated and _nav_ground_ready():
		_validate_nav()
	_frame += 1
	var minute := _minute()
	var d := _day()
	# a jump of the clock (a test, a loaded save, the N preview doesn't move
	# the minute): straight to the schedule
	var expect := delta / _sec_per_min()
	if d != day or _last_minute < 0.0 or absf(minute - _last_minute - expect) > 2.0:
		resync()
	_last_minute = minute
	if game.player != null:
		_player = game.player.global_position
	var cam: Camera3D = game.get("camera")
	_cam = cam.global_position if cam != null and cam.is_inside_tree() else _player
	var t0 := Time.get_ticks_usec()
	_clock += delta
	_update_engaged(delta)
	for n in npcs:
		_update_npc(n, delta, minute)
	update_usec = Time.get_ticks_usec() - t0


func _dist_view(p: Vector3) -> float:
	return minf(Vector2(p.x - _cam.x, p.z - _cam.z).length(), Vector2(p.x - _player.x, p.z - _player.z).length())


# The nearest visible Person_/extra to the player within ENGAGE_RANGE stops
# and turns to them (what _aff_nearest_villager / _greet_nearest would pick).
# A player who only stands there ENGAGE_HOLD seconds lets them go: they walk
# on with their day (and will not stop again until the player has walked
# ENGAGE_REARM off, so it does not flicker) — R4c, less of the village
# freezing because someone is watching.
func _update_engaged(delta: float) -> void:
	var drift := _still_anchor.distance_to(_player)
	if drift > ENGAGE_REARM:
		_still_anchor = _player
		_still_t = 0.0
		_engage_released = {}
	elif drift <= STILL_EPS:
		_still_t += delta
	# a player who only stands there ENGAGE_HOLD seconds: the villager walks
	# on with their day, and will not stop for them again until they have
	# actually walked ENGAGE_REARM away
	if engaged != null and is_instance_valid(engaged) and _still_t >= ENGAGE_HOLD:
		_engage_released[engaged] = true
		engaged = null
	var best: Node3D = null
	var best_d := ENGAGE_RANGE
	if engaged != null and is_instance_valid(engaged) and engaged.visible:
		var ed := Vector2(_player.x - engaged.position.x, _player.z - engaged.position.z).length()
		if ed < RELEASE_RANGE:
			best = engaged
			best_d = ed
	for p in game.people:
		if not p.visible or not by_node.has(p) or _engage_released.has(p):
			continue
		var d := Vector2(_player.x - p.position.x, _player.z - p.position.z).length()
		if d < best_d:
			best_d = d
			best = p
	if mother != null and not _engage_released.has(mother.node):
		var md := Vector2(_player.x - mother.node.position.x, _player.z - mother.node.position.z).length()
		if md < 2.2 and md < best_d:
			best = mother.node
	engaged = best


func _update_npc(n: Dictionary, delta: float, minute: float) -> void:
	var node: Node3D = n.node
	if not is_instance_valid(node):
		return
	var dist := _dist_view(node.global_position)
	var lod := 0 if dist < LOD_NEAR else (1 if dist < LOD_MID else 2)
	n.lod = lod
	var hidden: bool = n.mode == "hidden"
	var knocked: bool = game.npc_knocked.has(node)
	var held: bool = float(game.npc_states.get(node, {}).get("speed", 1.0)) <= 0.0
	var show: bool = not hidden and (dist < LOD_HIDE or knocked or held)
	if node.visible != show:
		node.visible = show
	if n.bike != null:
		n.bike.visible = show
	if knocked or held:
		n.was_held = true
		if n.bike != null and n.bike.modifier != null:
			n.bike.modifier.active = false # knocked off the bike
		_tick_anim(n, delta, lod)
		return
	if n.was_held:
		# back on their feet (or let go by a test): on from where they stand
		n.was_held = false
		n.anchor = -1
		_go(n, n.seg)
	# the schedule moves on
	if minute >= float(n.seg.get("end", -1.0)) or minute < float(n.seg.get("start", 0.0)):
		var seg := Schedule.segment_at(_plan(n), minute)
		var old: Dictionary = n.seg
		n.seg = seg
		if str(seg.dest) != str(old.get("dest", "")) or str(seg.act) != str(old.get("act", "")):
			_go(n, seg) # (out of the door if they were indoors)
	# far away: move in coarse steps a couple of times a second
	var dt := delta
	if lod == 2:
		n.slow_acc = float(n.slow_acc) + delta
		if n.slow_acc < 0.5:
			return
		dt = n.slow_acc
		n.slow_acc = 0.0
	if n.bike != null:
		_update_cyclist(n, dt)
	elif n.mode == "travel":
		_update_travel(n, dt)
	elif n.mode == "at":
		_update_at(n, dt)
	_tick_anim(n, dt, lod)


func _update_travel(n: Dictionary, dt: float) -> void:
	var node: Node3D = n.node
	if is_same(engaged, node):
		_face_player(n, dt)
		_pose(n, "Idle")
		return
	_pass_by_greet(n)
	var speed: float = float(n.speed) * (2.1 if n.run else 1.0)
	var yielding: bool = n.get("yielding", false)
	if int(n.lod) == 0 and (_frame + int(n.get("slot", 0))) % 3 == 0:
		yielding = _avoid(n, dt * 3.0) # every 3rd frame, staggered
		n.yielding = yielding
	elif int(n.lod) != 0:
		yielding = false
	if yielding:
		n.blocked = float(n.blocked) + dt
		if float(n.blocked) < 3.0:
			speed *= 0.15
	else:
		n.blocked = 0.0
	var before: Vector3 = node.position
	_move_on_line(n, speed * dt)
	n.walked = float(n.walked) + Vector2(node.position.x - before.x, node.position.z - before.z).length()
	var dir: Vector2 = n.get("dir", Vector2.ZERO)
	if dir != Vector2.ZERO:
		node.rotation.y = lerp_angle(node.rotation.y, atan2(dir.x, dir.y), minf(1.0, dt * 7.0))
	node.rotation.x = 0.0
	node.rotation.z = 0.0
	if n.run:
		_pose(n, "Jog_Fwd", speed / (JOG_REF_KID if n.kid else 3.2))
	else:
		_pose(n, "Walk", speed / (WALK_REF_KID if n.kid else WALK_REF_ADULT))
	if float(n.s) >= float(n.len) - 0.01:
		_arrive(n)


# A villager walking past the player may say hello (R4c): once a second, a
# seeded chance while within PASS_BY_R, and the toast itself is rate-limited
# on the game side. Ambience only — the affinity greeting stays on the E key.
func _pass_by_greet(n: Dictionary) -> void:
	if int(n.lod) != 0 or n.partner != null or n.bike != null:
		return
	var node: Node3D = n.node
	var d := Vector2(_player.x - node.position.x, _player.z - node.position.z).length()
	if d >= PASS_BY_R:
		return
	var s := int(_clock)
	if int(n.get("pass_s", -1)) == s:
		return # one roll a second, whatever the frame rate
	n["pass_s"] = s
	if Schedule.rand(str(n.id), day, "pass%d" % s) > PASS_BY_P:
		return
	if game.has_method("_npc_pass_greet"):
		game._npc_pass_greet(node, str(Schedule.pick(str(n.id), day, "pline", PASS_LINES)))


# Something just ahead (another NPC, the player, a cyclist): step aside to
# the left and slow down. True while held up.
func _avoid(n: Dictionary, dt: float) -> bool:
	var node: Node3D = n.node
	var dir: Vector2 = n.get("dir", Vector2.ZERO)
	var want := 0.0
	var held_up := false
	if dir != Vector2.ZERO:
		var here := Vector2(node.position.x, node.position.z)
		var obstacles: Array = [Vector2(_player.x, _player.z)]
		for m in npcs:
			if m == n or int(m.lod) != 0 or not m.node.visible or m.bike != null:
				continue
			obstacles.append(Vector2(m.node.position.x, m.node.position.z))
		for o in obstacles:
			var to: Vector2 = o - here
			var ahead := to.dot(dir)
			var side := to.dot(Nav.right_of(dir)) + float(n.dodge)
			if ahead > 0.1 and ahead < 1.6 and absf(side) < 0.75:
				want = 0.8
				if ahead < 0.8:
					held_up = true
	n.dodge = move_toward(float(n.dodge), want, dt * 1.2)
	return held_up


func _arrive(n: Dictionary) -> void:
	var seg: Dictionary = n.seg
	n.anchor = int(n.get("target_id", -1))
	n.spot = Vector2.INF
	n.wait = 1.0 + Schedule.rand(str(n.id), day, "arrive%d" % int(seg.get("index", 0))) * 4.0
	if str(seg.act) == "indoors":
		# indoors (home at night, in class, in the back room, a cyclist's
		# bike wheeled in at the end of an errand)
		n.mode = "hidden"
		n.node.visible = false
		if n.bike != null:
			n.bike.visible = false
			if n.bike.modifier != null:
				n.bike.modifier.active = false
		n.partner = null
		return
	if str(seg.act) == "ride":
		# riding about until the errand is due: round the loop's next corner,
		# or (grown-ups) past a shop, a friend's house, the fields
		n.seg = seg.duplicate()
		n.stroll_n = int(n.stroll_n) + 1
		if str(seg.dest).begins_with("loop:") and bool(n.kid):
			n.seg.dest = Schedule.LOOP_KEYS[(int(str(seg.dest).get_slice(":", 1)) + 1) % Schedule.LOOP_KEYS.size()]
		else:
			var opts: Array = Schedule.LOOP_KEYS + ["market:0", "market:1", "market:2"] + n.info.get("houses", []) + n.info.get("fields", [])
			var pick = Schedule.pick(str(n.id), day, "tour%d" % int(n.stroll_n), opts)
			n.seg.dest = str(pick) if str(pick) != str(seg.dest) else "loop:0"
		n.mode = "at"
		n.wait = 0.5
		return
	if str(seg.dest) == "stroll":
		# a stroll / ride goes on: pause, then another stretch
		n.mode = "at"
		n.stroll_n = int(n.stroll_n) + 1
		n.wait = 3.0 + Schedule.rand(str(n.id), day, "pause%d" % int(n.stroll_n)) * 8.0
		return
	n.mode = "at"
	_pose(n, _rest_pose(n))


func _rest_pose(n: Dictionary) -> String:
	match str(n.seg.get("act", "")):
		"work", "garden":
			return "Fixing_Kneeling"
		"rest":
			return "Crouch_Idle"
		"visit":
			return "Idle_Talking"
		"door":
			return "Idle_FoldArms_Loop"
		"market":
			return "Idle" if Schedule.rand(str(n.id), day, "mk%d" % int(n.spot_n)) < 0.6 else "Idle_FoldArms_Loop"
		"yard":
			var r := Schedule.rand(str(n.id), day, "yd%d" % int(n.spot_n))
			if bool(n.kid): # children play, grown-ups do the chores
				return "Idle_Talking" if r < 0.3 else "Idle"
			return "Fixing_Kneeling" if r < 0.3 else ("Idle_FoldArms_Loop" if r < 0.5 else "Idle")
	return "Idle"


# At the destination: stand / kneel / chat, now and then move to another spot.
func _update_at(n: Dictionary, dt: float) -> void:
	var node: Node3D = n.node
	var act := str(n.seg.get("act", ""))
	if is_same(engaged, node):
		_face_player(n, dt)
		_pose(n, "Idle_Talking" if act == "shop" else "Idle")
		return
	if act == "shop":
		if game.has_method("_face_clerk"):
			game._face_clerk(node, dt)
		var near_player := Vector2(_player.x - node.position.x, _player.z - node.position.z).length() < 4.5
		_pose(n, "Idle_Talking" if near_player else "Idle")
		return
	# walking a short leg to a new spot
	if n.spot != Vector2.INF:
		var here := Vector2(node.position.x, node.position.z)
		var to: Vector2 = n.spot - here
		var d := to.length()
		var run: bool = bool(n.kid) and act == "school" and bool(n.get("spot_run", false))
		var speed: float = float(n.speed) * (0.8 if not run else 2.2)
		if d < 0.08:
			n.spot = Vector2.INF
			_pose(n, "Idle_Talking" if n.partner != null else _rest_pose(n))
		else:
			var step := minf(d, speed * dt)
			var p := here + to / d * step
			node.position = Vector3(p.x, _ground(n, p), p.y)
			node.rotation.y = lerp_angle(node.rotation.y, atan2(to.x, to.y), minf(1.0, dt * 7.0))
			n.walked = float(n.walked) + step
			if run:
				_pose(n, "Jog_Fwd", speed / JOG_REF_KID)
			else:
				_pose(n, "Walk", speed / (WALK_REF_KID if n.kid else WALK_REF_ADULT))
			return
	# standing: face what they're here for, the chat partner, or a passing
	# player (ten times a second is plenty)
	n.idle_acc = float(n.get("idle_acc", 0.0)) + dt
	if float(n.idle_acc) < 0.1:
		return
	dt = n.idle_acc
	n.idle_acc = 0.0
	var face: float = n.face
	if n.partner != null and is_instance_valid(n.partner.node):
		var pn: Node3D = n.partner.node
		face = atan2(pn.position.x - node.position.x, pn.position.z - node.position.z)
	elif Vector2(_player.x - node.position.x, _player.z - node.position.z).length() < 5.0 and str(n.pose) != "Fixing_Kneeling":
		face = atan2(_player.x - node.position.x, _player.z - node.position.z)
	if not is_nan(face):
		node.rotation.y = lerp_angle(node.rotation.y, face, minf(1.0, dt * 3.0))
	# micro-life (R4c): a long stand does not freeze in one clip
	if n.partner == null:
		n["fidget_t"] = float(n.get("fidget_t", 0.0)) - dt
		if float(n.fidget_t) <= 0.0:
			var pose := _fidget_pose(n)
			n.fidget_t = FIDGET_GAP[0] + Schedule.rand(str(n.id), day, "fgap%d" % int(n.get("fidget_n", 0))) * (FIDGET_GAP[1] - FIDGET_GAP[0])
			if pose != "" and pose != str(n.pose):
				_pose(n, pose)
	n.wait = float(n.wait) - dt
	if float(n.wait) > 0.0:
		return
	_next_idle(n)


# The pose a standing NPC fidgets into (R4c): a seeded pick from the act's
# set — the market browser folds their arms, someone resting squats in the
# shade, a pupil at school turns to chat. "" when the act has none (work
# keeps its kneel, the clerk keeps the counter). Pure rules: the headless
# tests drive it with a bare dict.
func _fidget_pose(n: Dictionary) -> String:
	var poses: Array = FIDGET_POSES.get(str(n.seg.get("act", "")), [])
	if poses.is_empty() or n.partner != null:
		return ""
	n["fidget_n"] = int(n.get("fidget_n", 0)) + 1
	return str(Schedule.pick(str(n.id), day, "fidget%d" % int(n.fidget_n), poses))


# What next at the destination: another spot, a chat, or on with the stroll.
func _next_idle(n: Dictionary) -> void:
	var node: Node3D = n.node
	var act := str(n.seg.get("act", ""))
	var id := str(n.id)
	n.spot_n = int(n.spot_n) + 1
	var k := int(n.spot_n)
	var r := Schedule.rand(id, day, "idle%d" % k)
	var r2 := Schedule.rand(id, day, "idle%d_b" % k)
	var r3 := Schedule.rand(id, day, "idle%d_c" % k)
	# end a chat
	if n.partner != null:
		var p = n.partner
		n.partner = null
		if p.partner == n:
			p.partner = null
			p.wait = minf(float(p.wait), 2.0)
	if str(n.seg.get("dest", "")) == "stroll" or act == "ride":
		_go(n, n.seg) # the next stretch of the stroll
		return
	var here := Vector2(node.position.x, node.position.z)
	match act:
		"work", "garden":
			# down the row: a step or two along, kneel again
			var step := Vector2(1.2 + r * 1.8, (r2 - 0.5) * 1.2) * (1.0 if r3 < 0.5 else -1.0)
			var to := here + step
			if act == "work":
				var area: Rect2 = nav.place_area.get(str(n.seg.dest), Rect2(here - Vector2.ONE, Vector2.ONE * 2.0))
				if not area.grow(0.5).has_point(to) or _in_pen(to) or _wet(to):
					to = here - step
			else:
				to = _mother_spot("garden", r, r2)
			n.spot = _checked(here, to)
			n.wait = 20.0 + r3 * 40.0
		"school":
			if r < 0.35 and _try_chat(n):
				pass
			else:
				n.spot = _area_spot(nav.place_area["school_yard"], here, r2, r3)
				n["spot_run"] = r < 0.65
			n.wait = 4.0 + r3 * 14.0
		"market", "yard", "visit", "rest", "door":
			if act in ["market", "yard"] and r < 0.4 and _try_chat(n):
				pass
			elif act == "rest" or act == "visit" or act == "door":
				n.wait = 30.0 + r * 60.0
				return
			else:
				var t := _resolve(n, str(n.seg.dest), 100 + k)
				if t.end != Vector2.INF:
					n.spot = _checked(here, t.end)
					n.face = t.face
			n.wait = 15.0 + r3 * 35.0
		_:
			n.wait = 10.0 + r * 20.0


# Two or three standing near each other fall to talking: n walks up to a
# neighbour at the same place and both turn to each other.
func _try_chat(n: Dictionary) -> bool:
	var node: Node3D = n.node
	var here := Vector2(node.position.x, node.position.z)
	for m in npcs:
		if m == n or m.bike != null or m.mode != "at" or m.partner != null or is_same(engaged, m.node):
			continue
		if str(m.seg.get("dest", "")) != str(n.seg.get("dest", "")) and str(m.seg.get("act", "")) != str(n.seg.get("act", "")):
			continue
		if bool(m.kid) != bool(n.kid) or str(m.seg.get("act", "")) in ["work", "shop", "indoors"]:
			continue
		var there := Vector2(m.node.position.x, m.node.position.z)
		var d := here.distance_to(there)
		if d > 9.0 or d < 0.3 or m.spot != Vector2.INF:
			continue
		n.partner = m
		m.partner = n
		var stand := there + (here - there).normalized() * 1.1
		if Nav.in_traffic(stand):
			continue # not a chat in the road
		n.spot = _checked(here, stand)
		n["spot_run"] = false
		m.wait = 25.0 + Schedule.rand(str(m.id), day, "chat%d" % int(n.spot_n)) * 35.0
		n.wait = float(m.wait)
		_pose(m, "Idle_Talking")
		return true
	return false


func _face_player(n: Dictionary, dt: float) -> void:
	var node: Node3D = n.node
	var to := Vector2(_player.x - node.position.x, _player.z - node.position.z)
	if to.length() > 0.2:
		node.rotation.y = lerp_angle(node.rotation.y, atan2(to.x, to.y), minf(1.0, dt * 5.0))


# --- cyclists ---------------------------------------------------------------------------

func _update_cyclist(n: Dictionary, dt: float) -> void:
	var b = n.bike
	var node: Node3D = n.node
	if n.mode == "hidden":
		return
	if n.mode == "at":
		# a pause at the end of a stretch: stopped in the lane, then on
		n.wait = float(n.wait) - dt
		n.cur_speed = move_toward(float(n.get("cur_speed", 0.0)), 0.0, dt * 3.0)
		if float(n.wait) <= 0.0:
			_go(n, n.seg)
		_pose_cyclist(n, dt)
		return
	var target: float = n.speed
	# slow for a corner ahead, stop for the player / a pedestrian in the lane
	# (looked for every third frame)
	var kappa := _line_kappa(n, float(n.s) + 3.0)
	target = minf(target, sqrt(4.0 / maxf(absf(kappa), 0.01)))
	var scan: bool = (_frame + int(n.slot)) % 3 == 0 or int(n.lod) == 2
	if not scan:
		target = minf(target, float(n.get("ahead_cap", INF)))
	elif int(n.lod) > 1:
		n.ahead_cap = INF
	if int(n.lod) <= 1 and scan:
		var cap := INF
		var here := Vector2(b.global_position.x, b.global_position.z)
		var dir: Vector2 = n.get("dir", Vector2(sin(b.heading), cos(b.heading)))
		var obstacles: Array = [Vector2(_player.x, _player.z)]
		for m in npcs:
			if m != n and m.node.visible and int(m.lod) == 0:
				obstacles.append(Vector2(m.node.position.x, m.node.position.z) if m.bike == null else Vector2(m.bike.global_position.x, m.bike.global_position.z))
		var vs = game.get("vehicles")
		if vs != null and vs.get("fleet") != null:
			for v in vs.fleet:
				var vn = v.get("node")
				if vn != null and is_instance_valid(vn):
					obstacles.append(Vector2(vn.global_position.x, vn.global_position.z))
		for o in obstacles:
			var to: Vector2 = o - here
			var ahead := to.dot(dir)
			if ahead > 0.3 and ahead < 6.0 and absf(to.dot(Nav.right_of(dir))) < 0.9:
				cap = minf(cap, maxf(0.0, (ahead - 1.6) * 0.9))
		# held up more than 4 s (someone standing in the lane): ease past them
		if cap < 0.3:
			n.blocked = float(n.blocked) + dt * 3.0
		else:
			n.blocked = 0.0
		if float(n.blocked) > 4.0 or float(n.len) - float(n.s) < 2.5:
			cap = maxf(cap, 1.2)
		n.ahead_cap = cap
		target = minf(target, cap)
	var v := move_toward(float(n.get("cur_speed", 0.0)), target, dt * (1.6 if float(n.get("cur_speed", 0.0)) < target else 4.0))
	n.cur_speed = v
	var before: Vector3 = b.global_position
	_move_on_line(n, v * dt)
	n.walked = float(n.walked) + Vector2(node.position.x - before.x, node.position.z - before.z).length()
	n.kappa = kappa
	_pose_cyclist(n, dt)
	if float(n.s) >= float(n.len) - 0.01:
		_arrive(n)


# Curvature of n's line at distance s (turning rate per metre).
func _line_kappa(n: Dictionary, s: float) -> float:
	var line: PackedVector2Array = n.line
	if line.size() < 3:
		return 0.0
	var a := Nav.point_along(line, s - 1.5)
	var m := Nav.point_along(line, s)
	var c := Nav.point_along(line, s + 1.5)
	var d1 := m - a
	var d2 := c - m
	if d1.length() < 0.2 or d2.length() < 0.2:
		return 0.0
	return d1.angle_to(d2) / ((d1.length() + d2.length()) * 0.5)


# The bike at n's place on its line: heading, lean into the turn, wheels and
# crank turning with the speed, the rider in the frame (BikePose near the
# camera, the "Driving" clip's seated pose further off).
func _pose_cyclist(n: Dictionary, dt: float) -> void:
	var b = n.bike
	var node: Node3D = n.node
	var p := Vector2(node.position.x, node.position.z)
	var dir: Vector2 = n.get("dir", Vector2(sin(b.heading), cos(b.heading)))
	var yaw := atan2(dir.x, dir.y)
	var v: float = float(n.get("cur_speed", 0.0))
	var kappa: float = float(n.get("kappa", 0.0)) if n.mode == "travel" else 0.0
	var heading := yaw if bool(n.get("snap", false)) else lerp_angle(float(b.heading), yaw, minf(1.0, dt * 6.0))
	var fwd := Vector2(sin(heading), cos(heading))
	# W4 fix (15/11/2026): the wheels must sit on the drawn surface, not the
	# terrain — village roads are a ray-only layer 10 cm above the terrain
	# (GroundCover), so _flat_ground sank both wheels into the road. _ray_ground
	# is the same probe the player's Bicycle uses (a physics ray down, else the
	# terrain height).
	var rear: float = _ray_ground(p.x - fwd.x * 0.5, p.y - fwd.y * 0.5)
	var front: float = _ray_ground(p.x + fwd.x * 0.5, p.y + fwd.y * 0.5)
	b.speed = v
	b.heading = heading
	b.steer = lerpf(float(b.steer), atan(kappa * BikeRules.WHEELBASE) * 1.2, minf(1.0, dt * 6.0))
	b.lean = lerpf(float(b.lean), BikeRules.lean(v, kappa), minf(1.0, dt * 5.0))
	b.pitch = atan2(front - rear, BikeRules.WHEELBASE)
	b.wheel_angle = wrapf(float(b.wheel_angle) + b.spin_rate(v) * dt, 0.0, TAU)
	var rpm: float = BikeRules.crank_rpm(v, 1.0 if v < float(n.speed) * 0.95 and v > 0.3 else 0.35)
	b.pedalling = rpm > 0.0 and v > 0.3
	if b.pedalling:
		b.crank = wrapf(float(b.crank) + rpm / 60.0 * TAU * dt, 0.0, TAU)
	b.stand = 0.0
	b.rock = 0.0
	b.global_position = Vector3(p.x, (rear + front) * 0.5, p.y)
	b.rotation = Vector3(0.0, heading, 0.0)
	b._apply_visuals()
	var ik: bool = _dist_view(b.global_position) < BIKE_IK_RANGE and node.visible
	if b.modifier != null:
		b.modifier.active = ik
		b.modifier.influence = 1.0 if ik else 0.0
	if not ik:
		_pose(n, "Driving")
	var ft: Transform3D = b.frame.global_transform
	var k: float = float(n.get("body_scale", 1.0))
	node.global_transform = Transform3D(ft.basis.orthonormalized().scaled(Vector3.ONE * k), ft.origin)


# --- ground, animation ------------------------------------------------------------------

func _flat_ground(x: float, z: float) -> float:
	return maxf(float(game._ground_height(x, z)), -0.2)


# The walked-on surface (a bridge deck, a verandah, a drawn road) by a ray
# down, else the terrain.
func _ray_ground(x: float, z: float) -> float:
	var base := _flat_ground(x, z)
	if _space == null:
		return base
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, base + 1.2, z), Vector3(x, base - 1.0, z), 0xFFFFFFFF & ~VEHICLE_LAYER)
	q.exclude = _exclude
	var hit := _space.intersect_ray(q)
	if hit.is_empty() or (hit.normal as Vector3).y < 0.6:
		return base
	return float(hit.position.y)


# Ground under an NPC: near the camera a ray onto the drawn roads / floors
# (a few times a second), else the terrain height.
func _ground(n: Dictionary, p: Vector2) -> float:
	var base := _flat_ground(p.x, p.y)
	if int(n.lod) != 0 or _space == null:
		return base
	n.gy_t = float(n.gy_t) - get_physics_process_delta_time()
	if float(n.gy_t) <= 0.0:
		n.gy_t = 0.15
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, base + 1.0, p.y), Vector3(p.x, base - 1.0, p.y), GROUND_COVER | 1)
		q.exclude = _exclude
		var hit := _space.intersect_ray(q)
		n.gy_off = (float(hit.position.y) - base) if not hit.is_empty() and float(hit.position.y) - base < 0.4 else 0.0
	return base + float(n.get("gy_off", 0.0))


func _pose(n: Dictionary, anim: String, speed := 1.0) -> void:
	var info: Dictionary = n.rig
	if info.is_empty() or game.realism == null or game.realism.characters == null:
		return
	var player: AnimationPlayer = info.get("anim")
	if player == null:
		return
	if not player.has_animation(anim):
		anim = "Idle"
	n.pose = anim
	game.realism.characters.play(info, anim, clampf(speed, 0.4, 2.2))


# The AnimationPlayer by hand: every frame near the camera, ~12 Hz further
# off, not at all when far or hidden.
func _tick_anim(n: Dictionary, dt: float, lod: int) -> void:
	var player: AnimationPlayer = n.rig.get("anim")
	if player == null or not n.node.visible:
		return
	n.anim_acc = float(n.anim_acc) + dt
	var every := 0.0 if lod == 0 else (0.066 if lod == 1 else 0.5)
	if float(n.anim_acc) >= every:
		player.advance(float(n.anim_acc))
		n.anim_acc = 0.0


# --- queries (SceneRebuilder, VerifyGame, captures) ------------------------------------------

func npc_of(node: Node) -> Dictionary:
	return by_node.get(node, {})


# The shop is open while its clerk is on shift at the counter (a clerk
# knocked away or held by a test keeps it open, as before).
func shop_open(i: int) -> bool:
	if i < 0 or i >= game.shop_clerks.size() or game.shop_clerks[i] == null:
		return true
	var n: Dictionary = by_node.get(game.shop_clerks[i], {})
	if n.is_empty():
		return true
	if str(n.seg.get("act", "")) != "shop":
		return false
	if game.npc_knocked.has(n.node) or n.was_held:
		return true
	return n.mode == "at"


func closed_text() -> String:
	return NOT_OPEN_TEXT if _minute() < 720.0 else CLOSED_TEXT


# Where an NPC is bound and what for (tests): {act, dest, mode, goal, s, len}.
func status(node: Node) -> Dictionary:
	var n: Dictionary = by_node.get(node, {})
	if n.is_empty():
		return {}
	return {"act": str(n.seg.get("act", "")), "dest": str(n.seg.get("dest", "")), "mode": str(n.mode), "goal": n.goal, "s": float(n.s), "len": float(n.len), "walked": float(n.walked), "role": str(n.role)}


func present(node: Node) -> bool:
	var n: Dictionary = by_node.get(node, {})
	return n.is_empty() or n.mode != "hidden"


func role_of(node: Node) -> String:
	return str(by_node.get(node, {}).get("role", ""))
