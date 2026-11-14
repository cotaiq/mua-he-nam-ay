extends Node
class_name CityLife
# game/world/CityLife.gd — the city's people and traffic ("thành phố ma à?").
#
# Only runs while the player is in or near the city (CityPlan.rect grown by
# ACTIVE_MARGIN). A fixed pool of pedestrians, motorbikes (with riders) and
# cars lives on the streets around the player: each walks/rides along one
# street of the plan (pedestrians on the sidewalks, vehicles in the right-hand
# lane of their direction), keeps its distance from whatever is ahead in the
# same lane (and stops for the player), and when it runs off the end of its
# street or falls too far behind the player it is recycled onto another
# street near the player. Bodies are built lazily, a couple per frame, so
# entering the city never hitches. Vehicle meshes, paint, wheels and riders
# come from the village traffic (game/life/Vehicles.gd).

const ACTIVE_MARGIN := 150.0
const LIVE_RADIUS := 170.0 # agents farther than this from the player get recycled
const SPAWN_MIN := 25.0
const SPAWN_MAX := 150.0
const N_WALKERS := 30
const N_MOTOS := 26
const N_CARS := 8
const N_IDLE := 16 # standing / sitting at shop fronts
const N_VENDORS := 22 # sitting behind the market stalls
const N_SHOPPERS := 16 # strolling the market aisles
const MARKET_RADIUS := 110.0 # the market's people only exist while the player is this close
const BUILD_PER_FRAME := 2
const TRAFFIC_ID := 3000 # city traffic ids in game.traffic (Traffic.gd): 3000 + agent index
const HALF := {"moto": Vector2(0.42, 0.95), "car": Vector2(0.92, 2.25), "bus": Vector2(1.25, 5.6)} # half width, half length
const ADULTS := ["00001_Person_001", "00002_Person_002", "00003_Person_003", "00004_Person_004", "00005_Person_005",
	"00006_Person_006", "00007_Person_007", "00008_Person_008", "00009_Person_009", "00010_Person_010",
	"00026_Person_037", "00027_Person_038", "00028_Person_039", "00029_Person_040", "00030_Person_041"]
const SHIRTS := ["#e8e4da", "#3e4a6a", "#8a2b2b", "#d9d4c4", "#4f6378", "#6b7457", "#c9a23a", "#f2f0ea", "#2f5d50", "#7b5a44"]
const PANTS := ["#1d1c1f", "#2f2f33", "#3a3a36", "#243447", "#4a3b2e", "#1f1f24"]
const MOTO_PAINT := [Color(0.72, 0.1, 0.1), Color(0.12, 0.2, 0.5), Color(0.08, 0.08, 0.08), Color(0.85, 0.85, 0.82), Color(0.2, 0.36, 0.26), Color(0.55, 0.12, 0.3)]
const CAR_PAINT := [Color(0.9, 0.9, 0.88), Color(0.12, 0.12, 0.13), Color(0.55, 0.57, 0.6), Color(0.6, 0.08, 0.08), Color(0.15, 0.25, 0.45), Color(0.8, 0.72, 0.5)]

var game
var town # WorldTown
var plan # CityPlan
var active := false
var agents: Array = [] # {kind, node, body, hull, street, dir, s, speed, cruise, lane, info, built, yaw}
var _lanes: Array = [] # street indices usable by traffic / walkers
var _cum: Array = [] # per street: PackedFloat32Array arc lengths
var _rng := RandomNumberGenerator.new()
var _pending_build := 0
var _on_street := {} # street index -> the lane agents on it this frame (_process)


func setup(g, t) -> CityLife:
	game = g
	town = t
	name = "CityLife"
	_rng.seed = 5150
	return self


func _ready_plan() -> bool:
	if plan != null:
		return true
	if town == null or not town.plan_ready or town.plan == null or not town.plan.ok:
		return false
	plan = town.plan
	for si in plan.streets.size():
		var pts: PackedVector2Array = plan.streets[si].pts
		var cum := PackedFloat32Array([0.0])
		for k in pts.size() - 1:
			cum.append(cum[k] + pts[k].distance_to(pts[k + 1]))
		_cum.append(cum)
		if cum[cum.size() - 1] > 40.0:
			_lanes.append(si)
	for i in N_WALKERS:
		agents.append({"kind": "walk", "built": false, "node": null})
	for i in N_MOTOS:
		agents.append({"kind": "moto", "built": false, "node": null})
	for i in N_CARS:
		agents.append({"kind": "car", "built": false, "node": null})
	for i in N_IDLE:
		agents.append({"kind": "idle", "built": false, "node": null})
	for i in N_VENDORS:
		agents.append({"kind": "vendor", "built": false, "node": null})
	for i in N_SHOPPERS:
		agents.append({"kind": "shopper", "built": false, "node": null})
	return true


func _process(delta: float) -> void:
	if game == null or game.player == null or not _ready_plan():
		return
	var p: Vector3 = game.player.global_position
	var near: bool = plan.rect.grow(ACTIVE_MARGIN).has_point(Vector2(p.x, p.z))
	if near != active:
		active = near
		for a: Dictionary in agents:
			if a.node != null:
				a.node.visible = active and a.has("street")
			if a.get("hull") != null:
				(a.hull as CollisionObject3D).process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
				a.hull.collision_layer = Vehicles.VEHICLE_LAYER if active else 0
		if active:
			for a: Dictionary in agents:
				a.erase("street") # re-place everyone around the player
	_tick_bubble(delta)
	if not active:
		return
	var density := _density()
	var built_now := 0
	var pp := Vector2(p.x, p.z)
	# who drives / walks a lane of each street this frame (the gap scan in _step
	# looked at every agent for every agent: ~14k pairs a frame)
	_on_street.clear()
	for o: Dictionary in agents:
		if o.has("street") and o.has("lane") and o.kind != "idle":
			var si: int = o.street
			if not _on_street.has(si):
				_on_street[si] = []
			(_on_street[si] as Array).append(o)
	for idx in agents.size():
		var a: Dictionary = agents[idx]
		if not a.built:
			if built_now >= BUILD_PER_FRAME:
				continue
			_build(a, idx)
			built_now += 1
		if not a.has("street"):
			if float(idx % 10) / 10.0 >= density or not _place(a, pp):
				if a.node != null:
					_hide(a)
				continue
		a.tid = TRAFFIC_ID + idx
		_step(a, delta, pp)


# Fewer people out at night: 1.0 by day, ~0.35 late at night.
func _density() -> float:
	var minute: float = float(game.get("minute")) if game.get("minute") != null else 600.0
	var h := minute / 60.0
	if h >= 6.0 and h <= 21.0:
		return 1.0
	if h > 21.0 or h < 5.0:
		return 0.35
	return 0.6


# ------------------------------------------------------------ building bodies

func _build(a: Dictionary, idx: int) -> void:
	a.built = true
	var root := Node3D.new()
	root.name = "City_%s_%d" % [a.kind, idx]
	root.visible = false
	add_child(root)
	a.node = root
	match String(a.kind):
		"walk", "idle", "vendor", "shopper":
			a.cruise = _rng.randf_range(1.1, 1.55) if a.kind != "shopper" else _rng.randf_range(0.8, 1.15)
			var glb: String = ADULTS[_rng.randi() % ADULTS.size()]
			var path := "res://assets/models/%s.glb" % glb
			if ResourceLoader.exists(path) and game.realism != null and game.realism.characters != null:
				var wrapper := (load(path) as PackedScene).instantiate() as Node3D
				root.add_child(wrapper)
				var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
				if not legs.is_empty():
					var female := _rng.randf() < 0.5
					var outfit := {"scarf": false, "female": female, "shirt": Color(SHIRTS[_rng.randi() % SHIRTS.size()]), "sleeve": 1.0 if _rng.randf() < 0.5 else 0.3,
						"pants": Color(PANTS[_rng.randi() % PANTS.size()]), "pants_len": 1.0}
					if female:
						outfit["hair_style"] = "Hair_Buns"
						outfit["hair"] = Color("#1b1714")
					var body := legs[0].get_parent() as Node3D
					a.info = game.realism.characters.build(body, false, 700 + idx, outfit)
					body.set_meta("retargeted", true)
					game.realism.characters.play(a.info, "Walk", a.cruise / 1.3)
					_manual_anim(a)
			# a body the player bumps into instead of walking through
			var hb := AnimatableBody3D.new()
			hb.name = "CityPerson_%d" % idx
			hb.sync_to_physics = false
			hb.collision_layer = Vehicles.VEHICLE_LAYER
			hb.collision_mask = 0
			var cs := CollisionShape3D.new()
			var cap := CapsuleShape3D.new()
			cap.radius = 0.28
			cap.height = 1.7
			cs.shape = cap
			cs.position = Vector3(0.0, 0.85, 0.0)
			hb.add_child(cs)
			add_child(hb)
			a.hull = hb
		"moto", "car", "bus":
			var veh = game.vehicles
			if veh == null:
				return
			var kind := "moto" if a.kind == "moto" else ("bus" if a.kind == "bus" else ("sedan" if _rng.randf() < 0.75 else "jeep"))
			if kind == "moto":
				# a Meshy bike when the models are in (Vehicles.meshy_model picks by seed)
				var mm: String = veh.meshy_model({"kind": "moto", "seed": _rng.randi() % 3})
				if mm != "":
					kind = mm
			var k: Dictionary = veh._kind(kind)
			var body := Node3D.new()
			body.name = "Body"
			root.add_child(body)
			a.body = body
			var mi := MeshInstance3D.new()
			mi.mesh = k.mesh
			body.add_child(mi)
			if k.has("meshy"):
				mi.set_meta("realism_keep", true)
			var mesh: ArrayMesh = k.mesh
			var paint: Color = a.get("paint", (MOTO_PAINT if a.kind == "moto" else CAR_PAINT)[_rng.randi() % 6])
			for si in mesh.get_surface_count():
				var sname := mesh.surface_get_name(si)
				if sname == "paint":
					mi.set_surface_override_material(si, veh._paint(paint))
				elif sname in ["paint2", "accent"]:
					mi.set_surface_override_material(si, veh._paint(Color(0.88, 0.86, 0.8) if sname == "paint2" else Color(0.5, 0.5, 0.5)))
			var tail := MeshInstance3D.new()
			tail.mesh = k.tail
			tail.material_override = veh.mats.tail
			body.add_child(tail)
			a.wheels = []
			for w: Dictionary in k.wheels:
				var wn := MeshInstance3D.new()
				wn.mesh = w.mesh if w.has("mesh") else veh._wheel_mesh(w.size)
				wn.position = w.pos
				if w.has("mesh"):
					wn.set_meta("realism_keep", true)
				body.add_child(wn)
				a.wheels.append([wn, 0.0 if w.get("own", false) else float(w.side)]) # 0: a Meshy wheel, no mirroring turn
			if k.has("meshy"):
				veh._far_lods(str(k.meshy), body, [mi] + a.wheels.map(func(w): return w[0]))
			a.spin = 0.0
			a.half_len = float(k.half_len)
			a.wheel_r = float(k.wheel_r)
			a.cruise = _rng.randf_range(7.0, 10.0) if a.kind == "moto" else (_rng.randf_range(11.0, 13.0) if a.kind == "bus" else _rng.randf_range(8.0, 11.0))
			var hull := AnimatableBody3D.new()
			hull.name = "CityHull_%d" % idx
			hull.sync_to_physics = false
			hull.collision_layer = Vehicles.VEHICLE_LAYER
			hull.collision_mask = 0
			for h: Array in k.hull:
				var cs := CollisionShape3D.new()
				var box := BoxShape3D.new()
				box.size = h[1]
				cs.shape = box
				cs.position = h[0]
				hull.add_child(cs)
			add_child(hull)
			a.hull = hull
			if a.kind == "moto":
				# a rider on the Super Cub in the seated "Driving" clip; the
				# village traffic's IK solver (BikePose) is far too costly for a
				# whole street of bikes
				var glb: String = ADULTS[_rng.randi() % ADULTS.size()]
				var path := "res://assets/models/%s.glb" % glb
				if ResourceLoader.exists(path) and game.realism != null and game.realism.characters != null:
					var wrapper := (load(path) as PackedScene).instantiate() as Node3D
					wrapper.name = "Rider"
					body.add_child(wrapper)
					var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
					if legs.is_empty():
						wrapper.queue_free()
					else:
						var person := legs[0].get_parent() as Node3D
						var outfit := {"scarf": false, "shirt": Color(SHIRTS[_rng.randi() % SHIRTS.size()]), "sleeve": 1.0, "pants": Color(PANTS[_rng.randi() % PANTS.size()]), "pants_len": 1.0}
						var info: Dictionary = game.realism.characters.build(person, false, 900 + idx, outfit)
						person.set_meta("retargeted", true)
						wrapper.position = k.seat + Vehicles.RIDER_OFFSET
						game.realism.characters.play(info, "Idle")
						a.info = info
						_manual_anim(a)
						# hands on the grips, feet on the pegs: the village's rider
						# solver (BikePose) poses the body for a few frames once
						# the bike is out on the street, then the pose is kept
						# and the solver removed (per-frame IK on a street full
						# of bikes cost ~70 ms)
						var skels: Array = (info.model as Node).find_children("", "Skeleton3D", true, false)
						if not skels.is_empty() and info.get("anim") != null:
							var rig := Vehicles.MotoRider.new()
							rig.v = {"body": body, "roll": 0.0, "steer": 0.0}
							rig.game = game
							if k.has("rider_fit"):
								var rf: Dictionary = k.rider_fit
								rig.hip = rf.hip
								rig.peg = rf.peg
								rig.grip_in = rf.grip_in
								rig.grip_out = rf.grip_out
							var mod = BikePose.new()
							mod.name = "MotoPose"
							mod.bike = rig
							mod.setup(skels[0], info.anim)
							mod.active = false # _bake_rider runs it once the bike is in view
							mod.influence = 1.0
							mod.keep_pose = true
							skels[0].add_child(mod)
							a.pose_mod = mod
							a.pose_skel = skels[0]
							a.pose_rig = rig
							a.pose_frames = 4


# Animation and shadows by distance (like NpcLife): every frame up close,
# ~12 Hz within 60 m, ~4 Hz beyond; shadows only within 35 m.
func _manual_anim(a: Dictionary) -> void:
	var player: AnimationPlayer = (a.info as Dictionary).get("anim") if a.get("info") != null else null
	if player != null:
		if game.get("anim_lod") != null:
			game.anim_lod.release(player) # advanced here, not by AnimLod as well
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	a.anim_acc = 0.0
	a.shadow = true
	a.geoms = (a.node as Node).find_children("", "GeometryInstance3D", true, false)


func _tick_anim(a: Dictionary, delta: float, dist: float) -> void:
	if a.get("info") == null:
		return
	var player: AnimationPlayer = (a.info as Dictionary).get("anim")
	if player == null:
		return
	a.anim_acc = float(a.get("anim_acc", 0.0)) + delta
	var every := 0.0 if dist < 25.0 else (0.08 if dist < 60.0 else 0.25)
	if float(a.anim_acc) >= every:
		player.advance(float(a.anim_acc))
		a.anim_acc = 0.0
	var want_shadow := dist < 35.0
	if want_shadow != bool(a.get("shadow", true)):
		a.shadow = want_shadow
		for g: GeometryInstance3D in a.get("geoms", []):
			if is_instance_valid(g):
				g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if want_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# Let BikePose seat the rider for a few frames, then keep that pose: the
# skeleton holds its last bone poses once neither the solver nor the
# AnimationPlayer (manual mode, no longer advanced) writes them.
func _bake_rider(a: Dictionary) -> void:
	var m = a.get("pose_mod")
	if not (a.node as Node3D).is_visible_in_tree():
		# a skeleton runs its modifiers even while hidden: a bike that was never
		# seen kept its full IK solver going every frame (29 of them in the
		# paddies, ~1800 Pose.fk calls a frame)
		if is_instance_valid(m):
			m.active = false
		return
	if is_instance_valid(m):
		m.active = true
	a.pose_frames = int(a.pose_frames) - 1
	if int(a.pose_frames) > 0:
		return
	var mod: Node = a.pose_mod
	if is_instance_valid(mod) and int(mod.get("posed_frame")) > 0 and not (mod.get("last_rot") as Array).is_empty():
		var skel: Skeleton3D = a.pose_skel
		var rots: Array = mod.get("last_rot")
		var poss: Array = mod.get("last_pos")
		mod.queue_free()
		for b in rots.size():
			skel.set_bone_pose_rotation(b, rots[b])
			skel.set_bone_pose_position(b, poss[b])
		a.erase("pose_mod")
		a.erase("pose_rig")
		a.posed = true
	else:
		a.pose_frames = 2 # not posed yet: try again shortly


# ------------------------------------------------------------ placement and motion

func _at(si: int, s: float) -> Array:
	var pts: PackedVector2Array = plan.streets[si].pts
	var cum: PackedFloat32Array = _cum[si]
	var lo := 0
	var hi := cum.size() - 1
	while hi - lo > 1:
		var m := (lo + hi) / 2
		if cum[m] <= s:
			lo = m
		else:
			hi = m
	var seg: float = maxf(cum[hi] - cum[lo], 0.0001)
	var p := pts[lo].lerp(pts[hi], clampf((s - cum[lo]) / seg, 0.0, 1.0))
	return [p, (pts[hi] - pts[lo]) / seg]


# The lane `lane` m right of the centreline, from arc length s0 `reach` m on
# in direction `dir`, as points VehicleRules.GAP_STEP apart (what _at gives
# point by point, with one search for the segment instead of one per point).
func _lane_ahead(si: int, s0: float, dir: float, reach: float, lane: float) -> PackedVector2Array:
	var pts: PackedVector2Array = plan.streets[si].pts
	var cum: PackedFloat32Array = _cum[si]
	var last := cum.size() - 1
	var lo := 0
	var hi := last
	while hi - lo > 1:
		var m := (lo + hi) / 2
		if cum[m] <= s0:
			lo = m
		else:
			hi = m
	var out := PackedVector2Array()
	var dd := 0.0
	while dd <= reach:
		var s := s0 + dd * dir
		while dir > 0.0 and lo < last - 1 and cum[lo + 1] <= s:
			lo += 1
		while dir < 0.0 and lo > 0 and cum[lo] > s:
			lo -= 1
		var seg: float = maxf(cum[lo + 1] - cum[lo], 0.0001)
		var t := (pts[lo + 1] - pts[lo]) / seg
		var q := pts[lo].lerp(pts[lo + 1], clampf((s - cum[lo]) / seg, 0.0, 1.0))
		out.append(q + Vector2(-t.y, t.x) * dir * lane)
		dd += 0.5
	return out


# Put the agent on a random street point SPAWN_MIN..SPAWN_MAX from the player.
func _place(a: Dictionary, pp: Vector2) -> bool:
	if a.kind == "idle":
		return _place_idle(a, pp)
	if a.kind == "vendor" or a.kind == "shopper":
		return _place_market(a, pp)
	for attempt in 12:
		var si: int = _lanes[_rng.randi() % _lanes.size()]
		var s: Dictionary = plan.streets[si]
		var kind := String(s.kind)
		if a.kind != "walk" and kind == "alley":
			continue
		if a.kind == "car" and kind != "main" and _rng.randf() < 0.6:
			continue
		var total: float = _cum[si][_cum[si].size() - 1]
		var sp := _rng.randf_range(5.0, total - 5.0)
		var at := _at(si, sp)
		var d: float = (at[0] as Vector2).distance_to(pp)
		if d < SPAWN_MIN or d > SPAWN_MAX:
			continue
		a.street = si
		a.s = sp
		a.erase("lane_now")
		a.erase("lane_want")
		a.wait = 0.0
		a.dir = 1.0 if _rng.randf() < 0.5 else -1.0
		a.speed = a.cruise
		var hw: float = float(s.w) * 0.5
		if a.kind == "walk":
			var side := 1.0 if _rng.randf() < 0.5 else -1.0
			a.lane = side * (hw + (0.5 if kind == "alley" else _rng.randf_range(1.0, 2.2)))
		elif a.kind == "moto":
			a.lane = hw * _rng.randf_range(0.45, 0.8) # right-hand side, motorbikes hug the kerb
		else:
			a.lane = hw * 0.35
		var t0: Vector2 = at[1]
		var p0: Vector2 = (at[0] as Vector2) + Vector2(-t0.y, t0.x) * float(a.dir) * float(a.lane)
		a.node.global_position = Vector3(p0.x, town.surface_height(p0.x, p0.y), p0.y)
		a.node.visible = true
		a.yaw = NAN
		return true
	return false


# A shopkeeper or customer at an open shop front near the player: sitting at
# the eateries, standing (or chatting) at the others.
func _place_idle(a: Dictionary, pp: Vector2) -> bool:
	var ck: Vector2i = game.world_terrain.cell_of(pp.x, pp.y)
	var pool: Array = []
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			pool.append_array(plan.by_cell.get(ck + Vector2i(dx, dz), []))
	if pool.is_empty():
		return false
	for attempt in 10:
		var b: Dictionary = plan.buildings[pool[_rng.randi() % pool.size()]]
		if int(b.style) != 0:
			continue
		var sk := TownMeshes.shop_kind(int(b.seed))
		if sk < 0:
			continue
		var basis := Basis(Vector3.UP, float(b.yaw))
		var local := Vector3(_rng.randf_range(-0.35, 0.35) * float(b.w), 0.0, -float(b.d) * 0.5 - _rng.randf_range(0.9, 1.9))
		var w3: Vector3 = Vector3(float(b.x), 0.0, float(b.z)) + basis * local
		var d := Vector2(w3.x, w3.z).distance_to(pp)
		if d < 12.0 or d > SPAWN_MAX:
			continue
		var sit := sk == 1 and _rng.randf() < 0.7
		a.street = -1
		a.pos3 = Vector3(w3.x, town.surface_height(w3.x, w3.z, 0.08 if not sit else -0.12), w3.z)
		a.yaw = float(b.yaw) + PI + _rng.randf_range(-1.2, 1.2) # facing the street, more or less
		a.anim = "Sitting_Idle" if sit else ("Idle_Talking" if _rng.randf() < 0.4 else "Idle")
		a.node.global_position = a.pos3
		a.node.rotation = Vector3(0.0, float(a.yaw), 0.0)
		a.node.visible = true
		if a.get("hull") != null:
			(a.hull as Node3D).global_transform = a.node.global_transform
		if a.get("info") != null:
			game.realism.characters.play(a.info, String(a.anim))
		return true
	return false


# ------------------------------------------------------------ the market's people

var _vendor_taken := {} # vendor spot index -> true


func _market_near(pp: Vector2) -> bool:
	var info: Dictionary = town.market_info if town != null else {}
	if info.is_empty():
		return false
	var c: Vector3 = info.centre
	return Vector2(c.x, c.z).distance_to(pp) < MARKET_RADIUS


# A vendor on the stool behind a stall (the free spot nearest the player), or
# a shopper somewhere along one of the aisles.
func _place_market(a: Dictionary, pp: Vector2) -> bool:
	if not _market_near(pp):
		return false
	var info: Dictionary = town.market_info
	if a.kind == "vendor":
		var spots: Array = info.vendors
		var best := -1
		var best_d := INF
		for k in 24:
			var i := _rng.randi() % spots.size()
			if _vendor_taken.has(i):
				continue
			var sp: Vector3 = spots[i][0]
			var dd := Vector2(sp.x, sp.z).distance_to(pp)
			if dd < best_d:
				best_d = dd
				best = i
		if best < 0:
			return false
		_vendor_taken[best] = true
		a.spot = best
		a.street = -1
		a.pos3 = (spots[best][0] as Vector3) + Vector3(0.0, -0.1, 0.0)
		a.yaw = float(spots[best][1])
		a.anim = "Sitting_Idle"
		a.node.global_position = a.pos3
		a.node.rotation = Vector3(0.0, float(a.yaw), 0.0)
		a.node.visible = true
		if a.get("hull") != null:
			(a.hull as Node3D).global_transform = a.node.global_transform
		if a.get("info") != null:
			game.realism.characters.play(a.info, "Sitting_Idle")
		return true
	var aisles: Array = info.aisles
	var ai: Array = aisles[_rng.randi() % aisles.size()]
	a.street = -1
	a.aisle = ai
	a.t = _rng.randf()
	# never put a shopper down on the child (a quick travel lands at the gate)
	for k in 8:
		var at: Vector3 = (ai[0] as Vector3).lerp(ai[1] as Vector3, float(a.t))
		if Vector2(at.x, at.z).distance_to(pp) > 2.5:
			break
		ai = aisles[_rng.randi() % aisles.size()]
		a.aisle = ai
		a.t = _rng.randf()
	a.dir = 1.0 if _rng.randf() < 0.5 else -1.0
	a.pause = 0.0
	a.yaw = NAN
	a.node.visible = true
	_step_market(a, 0.0, pp)
	return true


func _step_market(a: Dictionary, delta: float, pp: Vector2) -> void:
	if not _market_near(pp):
		if a.kind == "vendor":
			_vendor_taken.erase(int(a.get("spot", -1)))
		a.erase("street")
		_hide(a)
		return
	if a.kind == "vendor":
		var here3: Vector3 = a.pos3
		_tick_anim(a, delta, Vector2(here3.x, here3.z).distance_to(pp))
		return
	var ai: Array = a.aisle
	var p0: Vector3 = ai[0]
	var p1: Vector3 = ai[1]
	var length := maxf(p0.distance_to(p1), 1.0)
	var moving := true
	if float(a.pause) > 0.0:
		a.pause = float(a.pause) - delta
		moving = false
	else:
		a.t = float(a.t) + float(a.dir) * float(a.cruise) * delta / length
		if float(a.t) > 1.0 or float(a.t) < 0.0:
			a.dir = -float(a.dir)
			a.t = clampf(float(a.t), 0.0, 1.0)
		elif _rng.randf() < delta * 0.12:
			a.pause = _rng.randf_range(2.0, 5.0) # stops to look at a stall
	var along := (p1 - p0).normalized() * float(a.dir)
	var side := Vector3(-along.z, 0.0, along.x)
	var p := p0.lerp(p1, float(a.t)) + side * 0.55 # keep to the right of the aisle
	var yaw := atan2(along.x, along.z)
	if not moving:
		yaw += PI * 0.5 * (1.0 if int(a.get("look", 0)) % 2 == 0 else -1.0)
	elif _rng.randf() < 0.01:
		a.look = int(a.get("look", 0)) + 1
	if is_nan(float(a.yaw)):
		a.yaw = yaw
	a.yaw = lerp_angle(float(a.yaw), yaw, minf(1.0, delta * 4.0))
	a.node.global_position = p
	a.node.rotation = Vector3(0.0, float(a.yaw), 0.0)
	if a.get("hull") != null:
		(a.hull as Node3D).global_transform = a.node.global_transform
	_tick_anim(a, delta, Vector2(p.x, p.z).distance_to(pp))
	if a.get("info") != null:
		game.realism.characters.play(a.info, "Walk" if moving else "Idle", float(a.cruise) / 1.3)


# A beam (Kamehameha) crossing the streets: every agent caught in the corridor
# is stopped for a moment — walkers freeze, riders and vehicles stall.
func beam_hit(origin: Vector3, dir: Vector3, length: float, width: float) -> int:
	var d := Vector2(dir.x, dir.z)
	if d.length() < 0.01:
		return 0
	d = d.normalized()
	var o := Vector2(origin.x, origin.z)
	var n := 0
	for a: Dictionary in agents:
		if not bool(a.get("built", false)) or a.node == null or not (a.node as Node3D).visible:
			continue
		var p := (a.node as Node3D).global_position
		var rel := Vector2(p.x, p.z) - o
		var along := rel.dot(d)
		if along < -1.0 or along > length:
			continue
		var hd: Vector2 = HALF.get(String(a.kind), Vector2(0.4, 0.9))
		if absf(rel.x * d.y - rel.y * d.x) > width * 0.5 + maxf(hd.x, hd.y) * 0.5 + 0.5:
			continue
		_stun_agent(a, 1.3)
		n += 1
	if n > 0 and game != null and game.audio != null:
		game.audio.play_sfx("vehicle_impact", origin, -4.0, 0.15)
	return n


# Any strong blast centred at `at`: agents inside the radius are stopped.
func blast_hit(at: Vector3, radius: float, s: float) -> int:
	var n := 0
	for a: Dictionary in agents:
		if not bool(a.get("built", false)) or a.node == null or not (a.node as Node3D).visible:
			continue
		var p := (a.node as Node3D).global_position
		var d := Vector2(p.x - at.x, p.z - at.z).length()
		var hd: Vector2 = HALF.get(String(a.kind), Vector2(0.4, 0.9))
		if d > radius + maxf(hd.x, hd.y) + 1.0:
			continue
		_stun_agent(a, clampf(0.8 + 1.2 * s, 0.8, 2.4))
		n += 1
	if n > 0 and game != null and game.audio != null:
		game.audio.play_sfx("vehicle_impact", at, -4.0, 0.15)
	return n


func _stun_agent(a: Dictionary, seconds: float) -> void:
	a.stun = maxf(float(a.get("stun", 0.0)), seconds)
	if String(a.kind) != "walk":
		a.speed = 0.0
		if game != null and game.audio != null:
			game.audio.play_sfx("vehicle_impact", (a.node as Node3D).global_position, -6.0, 0.2)


func _step(a: Dictionary, delta: float, pp: Vector2) -> void:
	if a.kind == "vendor" or a.kind == "shopper":
		_step_market(a, delta, pp)
		return
	if a.kind == "idle":
		var here3: Vector3 = a.pos3
		var dist := Vector2(here3.x, here3.z).distance_to(pp)
		if dist > LIVE_RADIUS:
			a.erase("street")
			_hide(a)
			return
		_tick_anim(a, delta, dist)
		return
	var si: int = a.street
	var total: float = _cum[si][_cum[si].size() - 1]
	# keep distance from what's ahead in the same lane, and from the player
	var gap := INF
	var ahead_need := 2.2 if a.kind == "walk" else (4.5 if a.kind == "moto" else 7.5)
	var here: Vector2 = _pos2(a)
	for o: Dictionary in _on_street.get(si, []):
		if o == a or not o.has("street") or int(o.street) != si or float(o.get("dir", 0.0)) != float(a.dir):
			continue # (market vendors and shoppers keep a "street" of their own, with no lane)
		if (o.kind == "walk") != (a.kind == "walk"):
			continue
		var ds: float = (float(o.s) - float(a.s)) * float(a.dir)
		if ds > 0.0 and ds < gap and absf(float(o.lane) - float(a.lane)) < 1.4:
			gap = ds
	var fwd: Vector2 = _dir2(a)
	var to_player := pp - here
	var along := to_player.dot(fwd)
	if along > 0.0 and absf(to_player.cross(fwd)) < (0.9 if a.kind == "walk" else 1.6):
		gap = minf(gap, along)
	if a.kind == "walk" and String(plan.streets[si].kind) != "alley":
		gap = minf(gap, _steer_walker(a, si, delta))
	elif a.kind != "walk" and a.has("tid") and game.get("traffic") != null:
		var hd: Vector2 = HALF.get(String(a.kind), Vector2(0.9, 2.2))
		var reach := hd.y + 8.0 + float(a.speed) * 1.5
		var lane_pts := _lane_ahead(si, float(a.s), float(a.dir), reach, float(a.get("lane_now", a.lane)))
		gap = minf(gap, game.traffic.gap(int(a.tid), lane_pts, hd.y, hd.x))
	var target: float = a.cruise
	if float(a.get("talk", 0.0)) > 0.0:
		a.talk = float(a.talk) - delta
		gap = 0.0 # stands and chats (CityLife.interact)
	if gap < ahead_need:
		target = 0.0
	elif gap < ahead_need * 3.0:
		target = a.cruise * (gap - ahead_need) / (ahead_need * 2.0)
	a.speed = move_toward(float(a.speed), target, (6.0 if target < a.speed else 2.5) * delta)
	if float(a.get("stun", 0.0)) > 0.0: # caught in a blast: stopped dead for a moment
		a.stun = float(a.stun) - delta
		a.speed = 0.0
	a.s = float(a.s) + float(a.speed) * float(a.dir) * delta
	if a.s < 1.0 or a.s > total - 1.0 or here.distance_to(pp) > LIVE_RADIUS:
		a.erase("street") # recycled next frame onto a street near the player
		_hide(a)
		return
	var at := _at(si, float(a.s))
	var p2: Vector2 = at[0]
	var t: Vector2 = at[1]
	var right := Vector2(-t.y, t.x) * float(a.dir)
	var p := p2 + right * float(a.get("lane_now", a.lane))
	var y: float = town.surface_height(p.x, p.y, 0.08 if a.kind == "walk" else 0.05)
	var yaw := atan2(t.x * float(a.dir), t.y * float(a.dir))
	if float(a.get("talk", 0.0)) > 0.0:
		yaw = atan2(pp.x - p.x, pp.y - p.y) # turned to the player
	if is_nan(float(a.yaw)):
		a.yaw = yaw
	a.yaw = lerp_angle(float(a.yaw), yaw, minf(1.0, delta * 6.0))
	a.node.global_position = Vector3(p.x, y, p.y)
	a.node.rotation = Vector3(0.0, float(a.yaw), 0.0)
	if a.get("pose_mod") != null:
		_bake_rider(a)
	elif a.kind == "walk" or a.get("posed") == null:
		_tick_anim(a, delta, p.distance_to(pp))
	if a.kind == "walk":
		if a.get("hull") != null:
			(a.hull as Node3D).global_transform = a.node.global_transform
		if a.get("info") != null:
			var moving: bool = float(a.speed) > 0.2
			var talking := float(a.get("talk", 0.0)) > 0.0
			game.realism.characters.play(a.info, "Walk" if moving else ("Idle_Talking" if talking else "Idle"), maxf(float(a.speed), 0.6) / 1.3)
	else:
		vehicle_fx(a, delta, pp)
		spin_wheels(a, delta)
		if a.get("hull") != null:
			(a.hull as Node3D).global_transform = a.node.global_transform
		a.v = a.speed
		if a.has("tid") and game.get("traffic") != null:
			var hd2: Vector2 = HALF.get(String(a.kind), Vector2(0.9, 2.2))
			game.traffic.put(int(a.tid), "city", Vector2(p.x, p.y), float(a.yaw), hd2.x, hd2.y)


# Sidewalk walkers keep clear of what stands on the sidewalk (stools,
# tables, parked bikes, trees, posts): look ahead along the current line,
# and if it is blocked side-step to the nearest clear line across the
# sidewalk; with none clear, stop (returns the gap to hold), and after a
# while turn back.
const WALK_R := 0.32
const WALK_LOOK := [0.7, 1.4]


func _steer_walker(a: Dictionary, si: int, delta: float) -> float:
	var s: Dictionary = plan.streets[si]
	var hw: float = float(s.w) * 0.5
	var lo := hw + 0.45
	var hi := hw + CityPlan.SIDEWALK - 0.4
	var sgn := signf(float(a.lane))
	var cur: float = absf(float(a.get("lane_now", a.lane)))
	var want: float = float(a.get("lane_want", absf(float(a.lane))))
	if _line_clear(a, si, want, sgn):
		pass
	elif _line_clear(a, si, cur, sgn):
		want = cur
	else:
		var best := -1.0
		for k in 8:
			for side2: float in [-1.0, 1.0]:
				var c := cur + side2 * 0.3 * float(k + 1)
				if c < lo or c > hi:
					continue
				if _line_clear(a, si, c, sgn):
					best = c
					break
			if best >= 0.0:
				break
		if best < 0.0:
			a.wait = float(a.get("wait", 0.0)) + delta
			if float(a.wait) > 2.5:
				a.dir = -float(a.dir) # nowhere to pass: turn round
				a.lane = -float(a.lane)
				a.lane_now = -float(a.get("lane_now", a.lane))
				a.wait = 0.0
			return 0.0
		want = best
	a.wait = 0.0
	a.lane_want = want
	cur = move_toward(cur, want, 1.2 * delta)
	a.lane_now = cur * sgn
	# drift back to the walker's own line once past the obstacle
	if absf(want - absf(float(a.lane))) > 0.05 and _line_clear(a, si, absf(float(a.lane)), sgn):
		a.lane_want = absf(float(a.lane))
	return INF


func _line_clear(a: Dictionary, si: int, off: float, sgn: float) -> bool:
	for look: float in WALK_LOOK:
		var at := _at(si, float(a.s) + look * float(a.dir))
		var t: Vector2 = at[1]
		var q: Vector2 = (at[0] as Vector2) + Vector2(-t.y, t.x) * float(a.dir) * off * sgn
		if town.blocked(q.x, q.y, WALK_R):
			return false
	return true


# Off the street: invisible, and its collider moved out of the way (a hidden
# body left standing would be an invisible wall).
func _hide(a: Dictionary) -> void:
	if a.node != null:
		a.node.visible = false
	if a.has("tid") and game != null and game.get("traffic") != null:
		game.traffic.drop(int(a.tid))
	if a.get("hull") != null:
		(a.hull as Node3D).global_position = Vector3(0.0, -500.0, 0.0)
	if is_instance_valid(a.get("pose_mod")):
		a.pose_mod.active = false # an unbaked rider's solver sleeps while hidden


func _pos2(a: Dictionary) -> Vector2:
	var n: Node3D = a.node
	return Vector2(n.global_position.x, n.global_position.z) if n != null and n.is_inside_tree() else Vector2.INF


func _dir2(a: Dictionary) -> Vector2:
	return Vector2(sin(float(a.get("yaw", 0.0))), cos(float(a.get("yaw", 0.0)))) if not is_nan(float(a.get("yaw", 0.0))) else Vector2.ZERO


const Vehicles = preload("res://game/life/vehicles/Vehicles.gd")
const BikePose = preload("res://game/life/vehicles/BikePose.gd")
const TownMeshes = preload("res://game/world/TownMeshes.gd")



# ------------------------------------------------------------ talking (E)
# City people are not named villagers (no schedule, no affinity), but they
# answer: E near a walker, a shop-front idler or a market shopper gets a line
# fitting who they are and the time of day, and they stop and turn to the
# player for a moment. A market vendor opens their stall (Shops.WORLD). A
# stick swing that catches one gets a startled telling-off.
const TALK_R := 2.3
const LINES := {
	"walk": ["Cháu đi đâu đấy? Nhớ đi trên vỉa hè nhé!", "Phố đông lắm, cẩn thận xe máy cháu ạ.", "Chợ ở ngay đằng kia, rẽ phải là tới.", "Hôm nay nắng thế, đội mũ vào cháu.", "Cháu ở làng lên phố chơi à? Giỏi quá!"],
	"idle": ["Vào xem hàng đi cháu, rẻ lắm!", "Chú ngồi đây từ sáng, bán được mỗi mấy món.", "Muốn ra biển thì bắt xe buýt ở bến kia.", "Tối nay có phim chiếu ngoài bãi đấy!", "Ngoan thế, học lớp mấy rồi?"],
	"shopper": ["Rau hôm nay tươi quá.", "Cô đang tìm mua con cá cho bữa trưa.", "Đi chợ phải mặc cả cháu ạ, hì hì.", "Cháu có thấy hàng bánh đa đâu không?"],
	"night": ["Tối rồi, về nhà sớm đi cháu, phố đêm có kẻ móc túi đấy.", "Khuya thế này còn đi chơi à?", "Giữ chặt túi tiền nhé cháu!"],
	"poked": ["Ối! Sao lại đánh cô?", "Này! Hư quá, mách bố mẹ bây giờ!", "Ái da! Cẩn thận cái gậy!", "Trẻ con gì mà nghịch thế!"],
}
var _bubble: Label3D
var _bubble_left := 0.0
var _bubble_owner: Dictionary = {}
var _talk_i := 0


func _talkable(a: Dictionary) -> bool:
	return a.get("built", false) and a.node != null and a.node.visible and String(a.kind) in ["walk", "idle", "vendor", "shopper"] and a.has("street")


func nearest_person(p: Vector3, r: float) -> Dictionary:
	if not active:
		return {}
	var best: Dictionary = {}
	var best_d := r
	for a: Dictionary in agents:
		if not _talkable(a):
			continue
		var q: Vector3 = (a.node as Node3D).global_position
		var d := Vector2(q.x - p.x, q.z - p.z).length()
		if d < best_d and absf(q.y - p.y) < 2.0:
			best_d = d
			best = a
	return best


func prompt() -> String:
	if game == null or game.player == null:
		return ""
	var a := nearest_person(game.player.global_position, TALK_R)
	if a.is_empty():
		return ""
	return "E · Mua bán ở sạp" if a.kind == "vendor" else "E · Nói chuyện"


func interact() -> bool:
	if game == null or game.player == null:
		return false
	var a := nearest_person(game.player.global_position, TALK_R)
	if a.is_empty():
		return false
	if a.kind == "vendor":
		var defs: Array = preload("res://game/life/shops/Shops.gd").WORLD
		var def: Dictionary = defs[int(a.get("spot", 0)) % defs.size()]
		_say(a, "Mua gì cháu ơi? Sạp %s đây!" % String(def.name).to_lower())
		game.open_shop_def(def)
		return true
	var pool: Array = LINES["night"] if game.night and _rng.randf() < 0.6 else LINES.get(String(a.kind), LINES["walk"])
	_talk_i += 1
	_say(a, String(pool[(_talk_i + int(a.get("spot", 0))) % pool.size()]))
	a.talk = 3.5
	if a.kind == "shopper":
		a.pause = maxf(float(a.get("pause", 0.0)), 3.5)
	return true


# A stick swing near a city person (SceneRebuilder._stick_swing): no
# knock-down (they are strangers, not the villagers), just a telling-off
# and a quick step away.
func poke(p: Vector3) -> bool:
	var a := nearest_person(p, 1.9)
	if a.is_empty():
		return false
	var pool: Array = LINES["poked"]
	_say(a, String(pool[_rng.randi() % pool.size()]))
	if a.kind == "walk":
		a.talk = 0.0
		a.speed = float(a.cruise) * 2.2 # hurries off
	return true


func _say(a: Dictionary, text: String) -> void:
	if _bubble == null:
		_bubble = Label3D.new()
		_bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_bubble.no_depth_test = true
		_bubble.font_size = 34
		_bubble.outline_size = 9
		_bubble.pixel_size = 0.0042
		_bubble.width = 520.0
		_bubble.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_bubble.modulate = Color(1.0, 0.98, 0.9)
		_bubble.outline_modulate = Color(0.08, 0.06, 0.04, 0.9)
		add_child(_bubble)
	_bubble.text = text
	_bubble.visible = true
	_bubble_owner = a
	_bubble_left = 2.2 + text.length() * 0.045
	_place_bubble()


func _place_bubble() -> void:
	if _bubble_owner.is_empty() or _bubble_owner.node == null:
		return
	var sit := String(_bubble_owner.get("anim", "")) == "Sitting_Idle"
	_bubble.global_position = (_bubble_owner.node as Node3D).global_position + Vector3(0.0, 1.55 if sit else 2.05, 0.0)


func _tick_bubble(delta: float) -> void:
	if _bubble == null or not _bubble.visible:
		return
	_bubble_left -= delta
	_place_bubble()
	if _bubble_left <= 0.0 or not active or _bubble_owner.is_empty() or not (_bubble_owner.node as Node3D).visible:
		_bubble.visible = false
		_bubble_owner = {}



# ------------------------------------------------------------ traffic touches
# Shared by the city's traffic and Transit's route vehicles: the wheels roll
# with the speed. A wheel entry is [node, side]: side 0 is a Meshy wheel cut
# from its own model (already the right way round), +-1 a built wheel turned
# to face out on the left/right.
func spin_wheels(a: Dictionary, delta: float) -> void:
	a.spin = fposmod(float(a.get("spin", 0.0)) + float(a.speed) * delta / maxf(float(a.get("wheel_r", 0.3)), 0.1), TAU)
	for w: Array in a.get("wheels", []):
		if float(w[1]) == 0.0:
			(w[0] as Node3D).rotation = Vector3(float(a.spin), 0.0, 0.0)
		else:
			(w[0] as Node3D).rotation = Vector3(float(a.spin) * float(w[1]), 0.0 if float(w[1]) > 0.0 else PI, 0.0)


# Shared by the city's traffic and Transit's route vehicles: a moto leans into
# its turns (from the yaw rate at its speed), and near the player every
# engine puffs a little exhaust from the tail — more when pulling away.
const EXHAUST_R := 45.0
const TAIL := {"moto": -0.95, "car": -2.25, "bus": -5.3}


func vehicle_fx(a: Dictionary, delta: float, pp: Vector2) -> void:
	var node: Node3D = a.node
	if node == null or delta <= 0.0:
		return
	var yaw := float(a.yaw)
	var last := float(a.get("fx_yaw", yaw))
	a.fx_yaw = yaw
	var sp := float(a.speed)
	if a.kind == "moto" and a.get("body") != null:
		var rate := wrapf(yaw - last, -PI, PI) / delta
		var lean := clampf(-rate * sp / 9.8, -0.35, 0.35)
		var b: Node3D = a.body
		b.rotation.z = lerpf(b.rotation.z, lean, minf(1.0, delta * 5.0))
	var here := Vector2(node.global_position.x, node.global_position.z)
	if here.distance_to(pp) > EXHAUST_R or game.fx == null:
		return
	var accel := sp - float(a.get("fx_v", sp))
	a.fx_v = sp
	a.fx_t = float(a.get("fx_t", randf())) - delta
	if float(a.fx_t) <= 0.0:
		a.fx_t = 0.18 if accel > 0.02 else (0.6 if sp > 0.5 else 1.1)
		var tail := float(TAIL.get(String(a.kind), -2.0))
		var side := 0.18 if a.kind == "moto" else 0.45
		game.fx.exhaust(node.global_transform * Vector3(side, 0.32, tail), -node.global_transform.basis.z)
