extends Node
class_name BeachLife
# game/world/BeachLife.gd — people at the resorts' beaches: sunbathers on the
# loungers, a crowd at the beach bar, strollers along the waterline and
# swimmers bobbing beyond the surf. Active only while the player is within
# ACTIVE_R of a resort; a fixed pool of bodies is built lazily (two per
# frame) and re-placed around whichever resort the player is at.

const ACTIVE_R := 320.0
const PIER_CLEAR := 6.0 # metres either side of the pier line kept clear of people
const N := 26
const ADULTS := ["00001_Person_001", "00002_Person_002", "00003_Person_003", "00004_Person_004", "00005_Person_005",
	"00006_Person_006", "00007_Person_007", "00008_Person_008", "00009_Person_009", "00010_Person_010",
	"00026_Person_037", "00027_Person_038", "00028_Person_039", "00029_Person_040", "00030_Person_041"]
const SWIM := ["#2a5a9a", "#c0392b", "#f1c40f", "#16a085", "#8e44ad", "#e67e22", "#1f1f24"]
const Vehicles = preload("res://game/life/vehicles/Vehicles.gd")

var game
var terrain
var agents: Array = []
var resort_i := -1
var _rng := RandomNumberGenerator.new()
var _t := 0.0


func setup(g, t) -> BeachLife:
	game = g
	terrain = t
	name = "BeachLife"
	_rng.seed = 424242
	for i in N:
		agents.append({"built": false, "node": null})
	return self


func _process(delta: float) -> void:
	if game == null or game.player == null or terrain == null or not terrain.ok:
		return
	_t += delta
	var p: Vector3 = game.player.global_position
	var near := -1
	var resorts: Array = terrain.meta.get("resorts", [])
	for i in resorts.size():
		var r: Dictionary = resorts[i]
		if Vector2(float(r.x) - p.x, float(r.z) - p.z).length() < ACTIVE_R:
			near = i
	if near != resort_i:
		resort_i = near
		for a: Dictionary in agents:
			a.erase("role")
			if a.node != null:
				a.node.visible = false
			if a.get("hull") != null:
				(a.hull as Node3D).global_position = Vector3(0, -500, 0)
	if resort_i < 0:
		return
	var built := 0
	for idx in agents.size():
		var a: Dictionary = agents[idx]
		if not a.built:
			if built >= 2:
				continue
			_build(a, idx)
			built += 1
		if not a.has("role"):
			_place(a, idx, resorts[resort_i])
		_step(a, delta, p)


func _build(a: Dictionary, idx: int) -> void:
	a.built = true
	var root := Node3D.new()
	root.name = "Beach_%d" % idx
	root.visible = false
	add_child(root)
	a.node = root
	var path := "res://assets/models/%s.glb" % ADULTS[_rng.randi() % ADULTS.size()]
	if not ResourceLoader.exists(path) or game.realism == null or game.realism.characters == null:
		return
	var wrapper := (load(path) as PackedScene).instantiate() as Node3D
	root.add_child(wrapper)
	var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
	if legs.is_empty():
		return
	var female := _rng.randf() < 0.5
	# beachwear: bare arms and legs, bright swimsuits / shorts
	var outfit := {"scarf": false, "female": female, "shirt": Color(SWIM[_rng.randi() % SWIM.size()]), "sleeve": 0.0,
		"pants": Color(SWIM[_rng.randi() % SWIM.size()]), "pants_len": 0.25}
	if female:
		outfit["hair_style"] = "Hair_Buns"
		outfit["hair"] = Color("#1b1714")
	var body := legs[0].get_parent() as Node3D
	a.info = game.realism.characters.build(body, false, 1500 + idx, outfit)
	body.set_meta("retargeted", true)
	var hb := AnimatableBody3D.new()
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
	hb.global_position = Vector3(0, -500, 0)
	a.hull = hb


# The resort's frame: the pier root on the sand, the seaward direction, the
# waterline distance along it.
func _frame(r: Dictionary) -> Dictionary:
	if r.has("_frame"):
		return r._frame
	var pier: Array = r.get("pier", [])
	var p0 := Vector2(float(r.x), float(r.z))
	var dir := Vector2(1, 0)
	if pier.size() >= 2:
		p0 = Vector2(float(pier[0][0]), float(pier[0][1]))
		dir = (Vector2(float(pier[1][0]), float(pier[1][1])) - p0).normalized()
	var wl := 0.0
	while wl < 140.0 and terrain.height(p0.x + dir.x * wl, p0.y + dir.y * wl) > 0.12:
		wl += 1.5
	var f := {"p0": p0, "dir": dir, "side": Vector2(-dir.y, dir.x), "wl": wl}
	r["_frame"] = f
	return f


func _place(a: Dictionary, idx: int, r: Dictionary) -> void:
	if a.node == null or a.get("info") == null:
		return
	var f := _frame(r)
	var p0: Vector2 = f.p0
	var dir: Vector2 = f.dir
	var side: Vector2 = f.side
	var wl: float = f.wl
	# never on the pier's line (±PIER_CLEAR m either side of it)
	var side_off := _rng.randf_range(PIER_CLEAR, 80.0) * (1.0 if _rng.randf() < 0.5 else -1.0)
	var role: String = ["swim", "swim", "swim", "walk", "walk", "walk", "bar", "bar", "sun", "sun", "sun", "sun", "stand"][idx % 13]
	var pos := Vector2.ZERO
	var yaw := 0.0
	var anim := "Idle"
	match role:
		"swim":
			pos = p0 + dir * (wl + _rng.randf_range(10.0, 30.0)) + side * side_off
			anim = "Swim_Idle"
			yaw = _rng.randf() * TAU
		"walk":
			pos = p0 + dir * (wl - _rng.randf_range(1.5, 4.0)) + side * side_off
			a.lane_sign = signf(side_off)
			anim = "Walk"
			a.dirsign = 1.0 if _rng.randf() < 0.5 else -1.0
			yaw = atan2(side.x * a.dirsign, side.y * a.dirsign)
		"bar":
			var bar := p0 - dir * 14.0 + side * 16.0
			pos = bar + dir * _rng.randf_range(3.3, 4.3) + side * _rng.randf_range(-2.0, 2.0)
			yaw = atan2(-dir.x, -dir.y) + _rng.randf_range(-0.6, 0.6) # facing the counter
			anim = "Idle_Talking" if _rng.randf() < 0.6 else "Idle"
		"sun":
			# sitting on the sand facing the sea, between the resort and the water
			pos = p0 + dir * _rng.randf_range(wl * 0.35, wl - 8.0) + side * side_off * 0.75
			yaw = atan2(dir.x, dir.y) + _rng.randf_range(-0.4, 0.4)
			anim = "Sitting_Idle"
		_:
			pos = p0 + dir * _rng.randf_range(wl * 0.5, wl - 2.0) + side * side_off * 0.6
			yaw = _rng.randf() * TAU
			anim = "Idle_Talking" if _rng.randf() < 0.5 else "Idle"
	a.role = role
	a.yaw = yaw
	a.anim = anim
	a.base2 = pos
	a.phase = _rng.randf() * TAU
	a.node.visible = true
	game.realism.characters.play(a.info, anim, 1.0)
	_pose(a, pos)


func _pose(a: Dictionary, pos: Vector2) -> void:
	var y: float
	if a.role == "swim":
		y = -1.25 + 0.08 * sin(_t * 1.6 + float(a.phase))
	elif a.role == "sun":
		y = game._ground_height(pos.x, pos.y) - 0.42
	else:
		y = game._ground_height(pos.x, pos.y)
	a.node.global_position = Vector3(pos.x, y, pos.y)
	a.node.rotation = Vector3(0.0, float(a.yaw), 0.0)
	if a.get("hull") != null and a.role != "swim":
		(a.hull as Node3D).global_transform = a.node.global_transform


func _step(a: Dictionary, delta: float, p: Vector3) -> void:
	if not a.has("role"):
		return
	var pos: Vector2 = a.base2
	if a.role == "walk":
		var f := _frame(game.world_terrain.meta.get("resorts", [])[resort_i])
		var side: Vector2 = f.side
		pos += side * float(a.dirsign) * 1.2 * delta
		var off: float = (pos - (f.p0 as Vector2)).dot(side) * float(a.get("lane_sign", 1.0))
		# stay on this side of the pier: turn back before reaching it, and at the far end
		if (off < PIER_CLEAR and float(a.dirsign) * float(a.get("lane_sign", 1.0)) < 0.0) or (off > 85.0 and float(a.dirsign) * float(a.get("lane_sign", 1.0)) > 0.0):
			a.dirsign = -float(a.dirsign)
			a.yaw = atan2(side.x * float(a.dirsign), side.y * float(a.dirsign))
		a.base2 = pos
	_pose(a, pos)
