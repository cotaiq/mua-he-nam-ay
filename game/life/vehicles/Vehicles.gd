extends Node3D
# Village traffic (vehicles fix, 2026-09-27): the six legacy box cars are
# replaced by a mixed 1991 fleet built procedurally (game/life/VehicleMeshes.gd)
# — a provincial coach, a ZIL lorry, two UAZ jeeps, a Volga and three Honda
# Super Cubs with adult riders — driving on the drawn roads, on the right-hand
# side (VehicleRules builds each lane from the road's centre corners).
#
# Each vehicle is an AnimatableBody3D on its own physics layer (VEHICLE_LAYER,
# added to the player's collision mask), moved from the game's physics tick,
# so the player (on foot or on the bike) is blocked by it. Every tick each
# vehicle looks ~10 m down its own lane for the player, villagers, the dog,
# the buffalo, race riders and other vehicles, brakes smoothly to a stop
# short of them, honks (a generated "bíp bíp") when held up more than 1.5 s
# and pulls away when the lane clears. Something that still ends up in front
# of it at speed is hit: villagers are knocked down (the stick/kame
# knock-down), the player is knocked aside and hurt through Combat.
# Headlights and lamps come on at night (Realism.night_blend); tail lamps
# brighten while braking.

const MeshLod = preload("res://game/world/MeshLod.gd")
const VehicleRules = preload("res://game/life/vehicles/VehicleRules.gd")
const VehicleMeshes = preload("res://game/life/vehicles/VehicleMeshes.gd")
const MeshyFit = preload("res://game/world/MeshyFit.gd")

const VEHICLE_LAYER := 1 << 11 # physics layer 12: moving vehicles
const GROUND_COVER_LAYER := 1 << 18 # SceneRebuilder.GROUND_COVER_LAYER: drawn roads (rays only)

# Road centre corners (x, z), measured from the drawn road meshes (the town
# grid is 7 m wide, the east village road 6 m). The town ring carries two-way
# traffic. The village loop ("east", the Vòng quanh làng course) is one-way,
# the same way round as the race: the street past the shops (z 23.6) has
# fence posts on one side and a bamboo clump on the other, room for one lane.
# The shop street is full of customers standing about, so only the Super
# Cubs use the village loop (a Cub squeezes round people); the cars, lorry
# and coach keep to the 7 m town roads. Posts and clumps standing in a lane are
# steered round (VehicleRules.smooth_offsets, on the first tick).
const ROUTES := {
	"town": {"corners": [[-102.25, -40.25], [-50.2, -40.25], [-50.2, 56.3], [-102.25, 56.3]], "radius": 7.0, "right_radius": 3.0},
	"east": {"corners": [[-50.2, 56.3], [-0.5, 56.7], [-0.4, 23.6], [-50.2, 23.6]], "radius": 6.0, "right_radius": 3.5},
}

# at: start position as a fraction of the lane's length
const FLEET := [
	{"kind": "bus", "route": "town", "reverse": false, "lane": 1.4, "right_radius": 6.0, "cruise": 5.5, "at": 0.05, "paint": Color(0.2, 0.36, 0.52), "paint2": Color(0.86, 0.83, 0.72), "accent": Color(0.66, 0.16, 0.12), "plate": "29K-0715", "horn": "bus"},
	{"kind": "truck", "route": "town", "reverse": true, "lane": 1.4, "cruise": 6.5, "at": 0.3, "paint": Color(0.36, 0.5, 0.48), "paint2": Color(0.3, 0.3, 0.28), "accent": Color(0.3, 0.3, 0.3), "plate": "29H-2461", "horn": "bus"},
	{"kind": "sedan", "route": "town", "reverse": false, "lane": 1.5, "cruise": 8.0, "at": 0.55, "paint": Color(0.72, 0.7, 0.6), "paint2": Color(0.72, 0.7, 0.6), "accent": Color(0.5, 0.5, 0.5), "plate": "29A-1991", "horn": "car"},
	{"kind": "jeep", "route": "town", "reverse": false, "lane": 1.5, "cruise": 7.5, "at": 0.3, "paint": Color(0.3, 0.34, 0.2), "paint2": Color(0.3, 0.34, 0.2), "accent": Color(0.3, 0.3, 0.3), "plate": "KA-3017", "horn": "car"},
	{"kind": "jeep", "route": "town", "reverse": true, "lane": 1.5, "cruise": 7.0, "at": 0.62, "paint": Color(0.36, 0.38, 0.26), "paint2": Color(0.36, 0.38, 0.26), "accent": Color(0.3, 0.3, 0.3), "plate": "29C-0452", "horn": "car"},
	{"kind": "moto", "route": "east", "reverse": false, "lane": 1.3, "cruise": 8.5, "at": 0.3, "paint": Color(0.16, 0.26, 0.5), "paint2": Color(0.9, 0.88, 0.8), "accent": Color(0.5, 0.5, 0.5), "plate": "29L-4827", "horn": "moto", "rider": "00001_Person_001", "seed": 1, "model": "moto_underbone"},
	{"kind": "moto", "route": "east", "reverse": false, "lane": 1.3, "cruise": 9.0, "at": 0.75, "paint": Color(0.45, 0.08, 0.1), "paint2": Color(0.9, 0.88, 0.8), "accent": Color(0.5, 0.5, 0.5), "plate": "29L-1360", "horn": "moto", "rider": "00005_Person_005", "seed": 5, "model": "moto_cub"},
	{"kind": "moto", "route": "town", "reverse": true, "lane": 2.2, "cruise": 9.0, "at": 0.8, "paint": Color(0.2, 0.36, 0.26), "paint2": Color(0.9, 0.88, 0.8), "accent": Color(0.5, 0.5, 0.5), "plate": "29L-5209", "horn": "moto", "rider": "00008_Person_008", "seed": 8, "model": "moto_scooter"},
]

const OBSTACLE_R := {"player": 0.45, "bike": 0.9, "person": 0.4, "dog": 0.45, "buffalo": 1.3, "rider": 0.8}

var game = null
var fleet: Array = []
var lanes := {} # route key -> {path, cum, lim, total}
var mats := {}
var paint_mats := {} # Color -> material
var wheel_meshes := {}
var kinds := {} # kind -> VehicleMeshes build result
var horn_streams := {}
var hold := false # tests/captures: freeze every vehicle where it is
var hits := 0 # vehicles that hit the player (VerifyGame reads it)
var knocks := 0 # villagers knocked down by a vehicle
var paused_for_race := false # a Vòng quanh làng race closes the village roads
var _relaxed := false
var _last_other := {}
var update_usec := 0 # the last tick's cost (perf report)
var _tick := 0
var _people_cache: Array = []
const ZONE_R := 9.0 # m: a loop corner's junction box
const TRAFFIC_ID := 1000 # this fleet's ids in game.traffic (Traffic.gd): 1000 + fleet index
const FAR_LOD := 70.0 # m from the player beyond which a vehicle steps every third tick
var _hit_cooldown := 0.0
var _push := Vector3.ZERO
var _push_left := 0.0


func setup(g) -> void:
	game = g
	name = "Vehicles"
	_make_materials()
	for c in game.get("cars") if game.get("cars") != null else []:
		if is_instance_valid(c):
			c.visible = false # the legacy box cars stay as (hidden) nodes
	for i in FLEET.size():
		_spawn(i, FLEET[i])
	_spread()
	for v in fleet:
		_apply_pose(v, 1.0, true)
	if game.player != null:
		game.player.collision_mask |= VEHICLE_LAYER
	# every loop corner is a junction box (Traffic.zones): the loops run both
	# ways and meet there, and a turning vehicle sweeps across the other lanes
	if game.get("traffic") != null:
		for route: String in ROUTES:
			for c: Array in ROUTES[route].corners:
				game.traffic.add_zone(Vector2(float(c[0]), float(c[1])), ZONE_R)


# --- materials -------------------------------------------------------------------

func _mat(albedo: Color, rough: float, metal := 0.0, extra := {}) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = rough
	m.metallic = metal
	m.vertex_color_use_as_albedo = true
	for k in extra:
		m.set(k, extra[k])
	return m


func _make_materials() -> void:
	mats = {
		"glass": _mat(Color(0.16, 0.2, 0.22), 0.03, 0.35, {"metallic_specular": 1.0}),
		"chrome": _mat(Color(0.78, 0.78, 0.76), 0.22, 1.0),
		"rim": _mat(Color(0.32, 0.32, 0.3), 0.55, 0.6),
		"rubber": _mat(Color(0.06, 0.06, 0.06), 0.92),
		"trim": _mat(Color(0.05, 0.05, 0.05), 0.6),
		"engine": _mat(Color(0.14, 0.14, 0.13), 0.7, 0.4),
		"seat": _mat(Color(0.09, 0.07, 0.06), 0.55),
		"plate": _mat(Color(0.92, 0.92, 0.88), 0.5),
		"canvas": _mat(Color(0.42, 0.42, 0.3), 0.97),
		"wood": _mat(Color(0.42, 0.3, 0.2), 0.85),
		"cargo": _mat(Color(1.0, 1.0, 1.0), 0.95),
		"head": _mat(Color(0.95, 0.93, 0.85), 0.08, 0.0, {"emission_enabled": true, "emission": Color(1.0, 0.92, 0.75), "emission_energy_multiplier": 0.0}),
		"tail": _mat(Color(0.5, 0.04, 0.03), 0.2, 0.0, {"emission_enabled": true, "emission": Color(1.0, 0.08, 0.04), "emission_energy_multiplier": 0.0}),
		"tail_brake": _mat(Color(0.8, 0.06, 0.04), 0.2, 0.0, {"emission_enabled": true, "emission": Color(1.0, 0.1, 0.05), "emission_energy_multiplier": 2.5}),
		"paint": _paint(Color(0.6, 0.6, 0.6)),
		"paint2": _paint(Color(0.8, 0.8, 0.8)),
		"accent": _paint(Color(0.5, 0.5, 0.5)),
	}


func _paint(c: Color) -> StandardMaterial3D:
	var key := c.to_html()
	if not paint_mats.has(key):
		paint_mats[key] = _mat(c, 0.42, 0.15, {"clearcoat_enabled": true, "clearcoat": 0.3, "clearcoat_roughness": 0.4})
	return paint_mats[key]


# The Meshy model a vehicle of `spec` is drawn with ("" for the procedural kit):
# a traffic bike names its model in FLEET (else one of three, by its seed).
static func meshy_model(spec: Dictionary) -> String:
	var kind := str(spec.get("kind", "sedan"))
	var name := kind
	if kind == "moto":
		name = str(spec.get("model", ["moto_underbone", "moto_cub", "moto_scooter"][int(spec.get("seed", 0)) % 3]))
	return name if MeshyFit.has(name) else ""


# A kit (the same contract as VehicleMeshes' kits) from a Meshy model fitted by
# MeshyFit: the body with its wheels cut out, the wheels as their own pieces
# turning round their measured axles, lamps where fit.json says, the colliders
# from the body's own slices plus a box per wheel.
func _meshy_kit(name: String) -> Dictionary:
	var f := MeshyFit.fitted(name)
	var sp := MeshyFit.spec(name)
	var bb: AABB = f.aabb
	var moto := sp.has("rider")
	var front := bb.end.z
	var rear := bb.position.z
	var wheels: Array = []
	var hull: Array = MeshyFit.hull_boxes(name, 6 if not moto else 4, 3)
	var zf := -INF
	var zr := INF
	var wr := 0.0
	for pc in f.pieces:
		if not (pc is Dictionary) or (pc as Dictionary).is_empty():
			continue
		var c: Vector3 = pc.centre
		var r: float = (pc.size as Vector3).y * 0.5
		wr += r
		zf = maxf(zf, c.z)
		zr = minf(zr, c.z)
		wheels.append({"pos": c, "side": 1.0 if moto else signf(c.x), "steer": c.z > 0.0, "mesh": pc.mesh, "own": true})
		hull.append([c, Vector3(maxf((pc.size as Vector3).x, 0.08), r * 2.0, r * 2.0)])
	wr /= maxf(1.0, float(wheels.size()))
	var lamps: Array = []
	var head: Vector3
	if moto:
		var t: Array = sp.tail
		lamps = [[Vector3(float(t[0]), float(t[1]), float(t[2])), Vector3(0.12, 0.07, 0.03)]]
		var h: Array = sp.head
		head = Vector3(float(h[0]), float(h[1]), float(h[2]))
	else:
		var tx := float(sp.get("tail_x", bb.size.x * 0.35))
		var ty := float(sp.get("tail_y", bb.size.y * 0.45))
		for sgn in [1.0, -1.0]:
			lamps.append([Vector3(tx * sgn, ty, rear - 0.005), Vector3(0.24, 0.1, 0.03)])
		head = Vector3(0.0, float(sp.get("head_y", bb.size.y * 0.4)), front + 0.05)
	var k := {"mesh": f.mesh, "meshy": name, "tail": VehicleMeshes._tail_mesh(mats, lamps), "wheels": wheels, "head": [head], "plates": [],
		"hull": hull, "half_w": bb.size.x * 0.5, "half_len": bb.size.z * 0.5 + 0.05, "centre_z": bb.get_center().z,
		"wheelbase": maxf(0.5, zf - zr), "wheel_r": maxf(0.1, wr)}
	if moto:
		var rd: Dictionary = sp.rider
		var v3 := func(a: Array) -> Vector3: return Vector3(float(a[0]), float(a[1]), float(a[2]))
		k["seat"] = v3.call(rd.seat)
		k["rider_fit"] = {"hip": v3.call(rd.hip), "peg": v3.call(rd.peg), "grip_in": v3.call(rd.grip_in), "grip_out": v3.call(rd.grip_out)}
	return k


func _kind(kind: String) -> Dictionary:
	if MeshyFit.has(kind):
		if not kinds.has(kind):
			kinds[kind] = _meshy_kit(kind)
		return kinds[kind]
	if not kinds.has(kind):
		match kind:
			"bus":
				kinds[kind] = VehicleMeshes.bus(mats)
			"truck":
				kinds[kind] = VehicleMeshes.truck(mats)
			"jeep":
				kinds[kind] = VehicleMeshes.jeep(mats)
			"moto":
				kinds[kind] = VehicleMeshes.moto(mats)
			_:
				kinds[kind] = VehicleMeshes.sedan(mats)
		if (kinds[kind] as Dictionary).has("mesh") and kinds[kind]["mesh"] is ArrayMesh:
			kinds[kind]["mesh"] = MeshLod.with_lods(kinds[kind]["mesh"])
	return kinds[kind]


# Past MESHY_NEAR a Meshy vehicle is drawn by its decimated models
# (MeshyFit.add_lods; the wheels are in them, standing still: nobody sees a
# wheel turn at 45 m) and `near` (the full body and the wheels it turns) ends
# there. Also used by CityLife.
const MESHY_NEAR := 45.0
const MESHY_MID := 120.0


func _far_lods(name: String, body: Node3D, near: Array) -> void:
	if not MeshyFit.add_lods(name, body, MESHY_NEAR, MESHY_MID):
		return
	for n: GeometryInstance3D in near:
		n.visibility_range_end = MESHY_NEAR
		n.visibility_range_end_margin = 5.0
		n.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


func _wheel_mesh(size: String) -> ArrayMesh:
	if not wheel_meshes.has(size):
		match size:
			"truck":
				wheel_meshes[size] = VehicleMeshes.wheel(mats, 0.5, 0.27, 0.56, "lug")
			"jeep":
				wheel_meshes[size] = VehicleMeshes.wheel(mats, 0.4, 0.22, 0.6, "lug")
			"moto":
				wheel_meshes[size] = VehicleMeshes.wheel(mats, 0.29, 0.07, 0.74, "spoke")
			_:
				wheel_meshes[size] = VehicleMeshes.wheel(mats, 0.34, 0.19, 0.62, "cap")
		wheel_meshes[size] = MeshLod.with_lods(wheel_meshes[size])
	return wheel_meshes[size]


# --- lanes ---------------------------------------------------------------------

func lane(route: String, reverse: bool, lane_off: float, top: float, right_radius := -1.0) -> Dictionary:
	var key := "%s%s%.2f%s" % [route, "-" if reverse else "+", lane_off, "" if right_radius < 0.0 else "r%.1f" % right_radius]
	if not lanes.has(key):
		var def: Dictionary = ROUTES[route]
		var corners: Array = []
		for c in def.corners:
			corners.append(Vector2(c[0], c[1]))
		if reverse:
			corners.reverse()
		var rr: float = right_radius if right_radius >= 0.0 else float(def.get("right_radius", -1.0))
		var path: PackedVector2Array = VehicleRules.build_route(corners, lane_off, def.radius, true, rr)
		var cum: PackedFloat32Array = VehicleRules.cumulative(path, true)
		lanes[key] = {"key": key, "path": path, "cum": cum, "lim": VehicleRules.curve_limits(path, 12.0), "total": VehicleRules.length_of(cum), "half_w": 0.0, "swerves": 0}
	return lanes[key]


# Steers each lane round static colliders standing in it (lamp posts, the
# bamboo clump): a box as wide as the widest vehicle using the lane, swept
# along it; a blocked sample moves toward the road's centre (or, failing
# that, the kerb) until clear, then the offsets are eased (smooth_offsets).
func _relax_lanes() -> void:
	if not is_inside_tree():
		return
	var space := get_world_3d().direct_space_state
	var ex: Array[RID] = []
	if game.player != null:
		ex.append(game.player.get_rid())
	var bike = game.get("bike")
	if bike != null and bike.get("body") != null:
		ex.append(bike.body.get_rid())
	for key in lanes:
		var ln: Dictionary = lanes[key]
		var box := BoxShape3D.new()
		box.size = Vector3(float(ln.half_w) * 2.0 + 0.3, 1.8, 1.2)
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = box
		q.collision_mask = 1
		q.exclude = ex
		var old_total: float = ln.total
		for round_i in 6: # re-check after easing: a neighbour's swerve may not be enough here
			var path: PackedVector2Array = ln.path
			var n := path.size()
			var raw := PackedFloat32Array()
			raw.resize(n)
			var moved := 0
			for i in n:
				var d := (path[(i + 1) % n] - path[(i - 1 + n) % n]).normalized()
				var toward := -VehicleRules.right_of(d) # the lane's left: the road's centre
				var basis := Basis(Vector3.UP, atan2(d.x, d.y))
				for k in 21:
					# toward the centre first (up to 2.5 m), only then toward the kerb
					var off := 0.25 * float(k) if k <= 10 else -0.25 * float(k - 10)
					var p := path[i] + toward * off
					q.transform = Transform3D(basis, Vector3(p.x, game._ground_height(p.x, p.y) + 1.25, p.y))
					if space.intersect_shape(q, 1).is_empty():
						raw[i] = off
						break
				if raw[i] != 0.0:
					moved += 1
			if moved == 0:
				break
			ln.swerves += moved
			ln.path = VehicleRules.shift_path(path, VehicleRules.smooth_offsets(raw, true))
		ln.erase("h") # heights were taken before the ground cover rays were live
		if ln.swerves > 0:
			ln.cum = VehicleRules.cumulative(ln.path, true)
			ln.lim = VehicleRules.curve_limits(ln.path, 12.0)
			ln.total = VehicleRules.length_of(ln.cum)
			for v in fleet:
				if v.lane == ln:
					v.s = fposmod(float(v.s) * ln.total / old_total, ln.total)
	for v in fleet:
		_apply_pose(v, 1.0, true)


# --- building --------------------------------------------------------------------

func _spawn(i: int, spec: Dictionary) -> void:
	var mname := meshy_model(spec)
	var k := _kind(mname if mname != "" else str(spec.kind))
	var root := Node3D.new()
	root.name = "Veh_%s_%d" % [spec.kind, i]
	add_child(root)
	var body := Node3D.new()
	body.name = "Body"
	root.add_child(body)
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = k.mesh
	body.add_child(mi)
	if k.has("meshy"):
		mi.set_meta("realism_keep", true) # its own textured material
	var mesh: ArrayMesh = k.mesh
	for si in mesh.get_surface_count():
		var sname := mesh.surface_get_name(si)
		if sname in ["paint", "paint2", "accent"]:
			mi.set_surface_override_material(si, _paint(spec.get(sname, Color(0.5, 0.5, 0.5))))
	var tail := MeshInstance3D.new()
	tail.name = "Tail"
	tail.mesh = k.tail
	tail.material_override = mats.tail
	body.add_child(tail)
	var wheels: Array = []
	for w in k.wheels:
		var wn := MeshInstance3D.new()
		wn.mesh = w.mesh if w.has("mesh") else _wheel_mesh(w.size)
		wn.position = w.pos
		if w.has("mesh"):
			wn.set_meta("realism_keep", true)
		body.add_child(wn)
		wheels.append({"node": wn, "side": w.side, "steer": w.steer, "own": w.get("own", false)})
	if k.has("meshy"):
		_far_lods(str(k.meshy), body, [mi] + wheels.map(func(w): return w.node))
	if k.has("spare"):
		var sp := MeshInstance3D.new()
		sp.mesh = _wheel_mesh(k.spare.size)
		sp.position = k.spare.pos
		sp.rotation = Vector3(0.0, -PI * 0.5, 0.0)
		body.add_child(sp)
	for p in k.plates:
		var lab := Label3D.new()
		lab.text = spec.plate
		lab.font_size = 40
		lab.pixel_size = 0.0019 if spec.kind != "moto" else 0.0011
		lab.modulate = Color(0.06, 0.06, 0.06)
		lab.outline_size = 0
		lab.shaded = true
		lab.double_sided = false
		lab.position = p[0] + (Vector3(0.0, 0.0, 0.004) if p[1] == 0.0 else Vector3(0.0, 0.0, -0.004))
		lab.rotation.y = p[1]
		body.add_child(lab)
	if k.has("board"):
		var board := Label3D.new()
		board.text = "SƠN TÂY – HÀ NỘI"
		board.font_size = 48
		board.pixel_size = 0.0026
		board.modulate = Color(0.08, 0.1, 0.18)
		board.outline_size = 0
		board.shaded = true
		board.double_sided = false
		board.position = k.board + Vector3(0.0, 0.0, 0.004)
		body.add_child(board)
	# the collider: one box per hull part. It is not parented to the moving
	# vehicle (a sync_to_physics body reverts parent-driven moves): it hangs
	# off this (static) node and _apply_pose sets its transform every tick.
	var hull := AnimatableBody3D.new()
	hull.name = "Hull_%s_%d" % [spec.kind, i]
	hull.sync_to_physics = true
	hull.collision_layer = VEHICLE_LAYER
	hull.collision_mask = 0
	for h in k.hull:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = h[1]
		cs.shape = box
		cs.position = h[0]
		hull.add_child(cs)
	add_child(hull)
	var spot := SpotLight3D.new()
	spot.name = "Headlight"
	spot.position = k.head[0]
	spot.rotation = Vector3(-0.12, PI, 0.0) # SpotLight3D shines down its -z; the vehicle's front is +z
	spot.spot_range = 24.0 if spec.kind != "moto" else 16.0
	spot.spot_angle = 34.0
	spot.light_color = Color(1.0, 0.9, 0.72)
	spot.light_energy = 0.0
	spot.shadow_enabled = false
	spot.visible = false
	body.add_child(spot)
	var horn := AudioStreamPlayer3D.new()
	horn.name = "Horn"
	horn.stream = _horn(spec.get("horn", "car"))
	horn.unit_size = 10.0
	horn.max_distance = 90.0
	root.add_child(horn)
	var ln := lane(spec.route, spec.reverse, spec.lane, spec.cruise, float(spec.get("right_radius", -1.0))) # a long coach swings wide
	ln.half_w = maxf(float(ln.half_w), float(k.half_w))
	var centre_z: float = k.get("centre_z", 0.0)
	var v := {
		"i": i, "spec": spec, "kind": spec.kind, "node": root, "body": body, "hull": hull, "mesh": mi, "tail": tail, "wheels": wheels,
		"spot": spot, "horn": horn, "lane": ln, "s": ln.total * float(spec.at), "v": 0.0, "cruise": float(spec.cruise),
		"half_w": float(k.half_w), "half_len": float(k.half_len), "centre_z": centre_z, "front": float(k.half_len) + centre_z, "rear": float(k.half_len) - centre_z,
		"wheelbase": float(k.wheelbase), "wheel_r": float(k.wheel_r), "track": 1.5 if spec.kind != "moto" else 0.2,
		"yaw": 0.0, "pitch": 0.0, "roll": 0.0, "y": 0.0, "steer": 0.0, "spin": 0.0, "pos2": Vector2.ZERO,
		"blocked_for": 0.0, "last_honk": -1.0, "free": INF, "blocker": "", "braking": false, "honks": 0,
		"lat": 0.0, "lat_goal": 0.0, "lat_clear": 0.0, "lat_rate": 0.0, "honked": 0, "unstuck": 0,
	}
	if spec.has("rider"):
		_add_rider(v, k, spec)
	fleet.append(v)


func _add_rider(v: Dictionary, k: Dictionary, spec: Dictionary) -> void:
	var path := "res://assets/models/%s.glb" % spec.rider
	if not ResourceLoader.exists(path) or game == null or game.get("realism") == null or game.realism.get("characters") == null:
		return
	var wrapper := (load(path) as PackedScene).instantiate() as Node3D
	wrapper.name = "Rider"
	v.body.add_child(wrapper)
	var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
	if legs.is_empty():
		wrapper.queue_free()
		return
	var person := legs[0].get_parent() as Node3D
	var info: Dictionary = game.realism.characters.build(person, false, int(spec.get("seed", 1)), {})
	person.set_meta("retargeted", true)
	if info.is_empty():
		wrapper.queue_free()
		return
	game.realism.characters.play(info, "Idle")
	wrapper.position = k.seat + RIDER_OFFSET
	v["rider"] = wrapper
	v["rider_info"] = info
	# the bicycle's rider solver (BikePose) seats the body, puts both fists
	# on the grips and the feet on the footpegs — or one foot on the ground
	# at a stop — from MotoRider's targets
	var skels: Array = (info.model as Node).find_children("", "Skeleton3D", true, false)
	if not skels.is_empty() and info.get("anim") != null:
		var rig := MotoRider.new()
		rig.v = v
		rig.game = game
		var mod = BikePose.new()
		mod.name = "MotoPose"
		mod.bike = rig
		mod.setup(skels[0], info.anim)
		mod.active = true
		mod.influence = 1.0
		skels[0].add_child(mod)
		v["pose"] = mod
		v["rig"] = rig


const RIDER_OFFSET := Vector3(0.0, -0.52, -0.06)
const BikePose = preload("res://game/life/vehicles/BikePose.gd")


# The Super Cub as BikePose sees it (world-space targets, the bicycle's
# rider_targets contract). Model space of VehicleMeshes.moto: the seat top
# at y 0.855, the grips at (±0.315, 1.04, 0.315), footpegs at (±0.2, 0.26, 0).
# `foot` (0..1) puts the left foot down on the road as the bike stops.
class MotoRider extends RefCounted:
	const HIP := Vector3(0.0, 0.93, -0.17) # hip joints' midpoint, seated
	const HIP_STOP := Vector3(0.04, -0.05, 0.0) # sliding toward the planted foot
	const PEG := Vector3(0.2, 0.28, 0.02)
	const GRIP_IN := Vector3(0.26, 1.035, 0.33)
	const GRIP_OUT := Vector3(0.37, 1.045, 0.3)
	const FOOT_OUT := 0.3 # the planted foot beside the bike
	var v: Dictionary
	var game
	var foot := 0.0
	# this bike's own seat, footpegs and grips (a Meshy model's, measured into
	# assets/meshy/fit.json), else the procedural Cub's
	var hip := HIP
	var peg := PEG
	var grip_in := GRIP_IN
	var grip_out := GRIP_OUT

	func rider_targets() -> Dictionary:
		var body: Node3D = v.body
		if body == null or not body.is_inside_tree():
			return {}
		var t := body.global_transform
		var b := t.basis.orthonormalized()
		var k := foot * foot * (3.0 - 2.0 * foot)
		var d := {"fwd": b.z, "up": b.y, "lean": float(v.roll), "steer": float(v.steer), "stand": 0.0,
			"rock": 0.0, "upright": 0.75 + 0.25 * k, "grip_phi": 20.0}
		for i in 2:
			var side := "l" if i == 0 else "r"
			var sgn := 1.0 if i == 0 else -1.0
			var ball: Vector3 = t * Vector3(peg.x * sgn, peg.y + 0.026, peg.z + 0.07)
			var fdir: Vector3 = b * Vector3(sgn * 0.12, -sin(deg_to_rad(12.0)), cos(deg_to_rad(12.0))).normalized()
			if i == 0 and k > 0.0:
				# the left foot on the road beside the bike, a little forward
				var g: Vector3 = t * Vector3(FOOT_OUT, 0.0, 0.12)
				var gy: float = game._ground_height(g.x, g.z) if game != null else g.y
				var on_ground := Vector3(g.x, gy + 0.035, g.z)
				var flat: Vector3 = (b.z + b.x * 0.2).normalized()
				flat.y = 0.0
				flat = (flat.normalized() * cos(deg_to_rad(30.0)) + Vector3.DOWN * sin(deg_to_rad(30.0))).normalized()
				ball = ball.lerp(on_ground, k) + Vector3.UP * sin(k * PI) * 0.05
				fdir = fdir.lerp(flat, k).normalized()
			d["ball_" + side] = ball
			d["foot_dir_" + side] = fdir
			d["down_" + side] = k if i == 0 else 0.0
			var gin: Vector3 = t * Vector3(grip_in.x * sgn, grip_in.y, grip_in.z)
			var gout: Vector3 = t * Vector3(grip_out.x * sgn, grip_out.y, grip_out.z)
			d["grip_" + side] = gin.lerp(gout, 0.45)
			d["grip_dir_" + side] = (gin - gout).normalized()
		d["hip"] = t * (hip + HIP_STOP * k)
		return d


# Start spacing: no two vehicles begin overlapping (or closer than 6 m).
func _spread() -> void:
	for i in fleet.size():
		var v: Dictionary = fleet[i]
		for tries in 80:
			_apply_pose(v, 1.0, true)
			var clash := false
			for j in i:
				if _too_close(v, fleet[j], 6.0):
					clash = true
					break
			if not clash:
				break
			v.s = fposmod(v.s + 4.0, v.lane.total)


func _too_close(a: Dictionary, b: Dictionary, gap: float) -> bool:
	return VehicleRules.footprints_overlap(_centre(a), a.yaw, a.half_w + gap * 0.5, a.half_len + gap * 0.5, _centre(b), b.yaw, b.half_w, b.half_len)


func _centre(v: Dictionary) -> Vector2:
	return v.pos2 + Vector2(sin(v.yaw), cos(v.yaw)) * float(v.centre_z)


# --- horn ------------------------------------------------------------------------

func _horn(kind: String) -> AudioStreamWAV:
	if not horn_streams.has(kind):
		var f: Array = {"bus": [290.0, 350.0], "moto": [560.0, 690.0]}.get(kind, [410.0, 500.0])
		horn_streams[kind] = make_horn(f[0], f[1], [[0.16, 0.09], [0.32, 0.0]])
	return horn_streams[kind]


# "bíp bíp": two soft-clipped dual tones, pattern = [[on s, gap s], ...].
static func make_horn(f1: float, f2: float, pattern: Array, rate := 22050) -> AudioStreamWAV:
	var data := PackedByteArray()
	var t := 0.0
	for seg in pattern:
		var on := int(float(seg[0]) * rate)
		for n in on:
			var tt := float(n) / float(rate)
			var env := minf(1.0, minf(tt / 0.012, (float(seg[0]) - tt) / 0.02))
			var x := tanh(3.0 * sin(TAU * f1 * t)) + 0.8 * tanh(3.0 * sin(TAU * f2 * t))
			var sample := int(clampf(x * 0.3 * env, -1.0, 1.0) * 32000.0)
			data.append(sample & 0xFF)
			data.append((sample >> 8) & 0xFF)
			t += 1.0 / float(rate)
		for n in int(float(seg[1]) * rate):
			data.append(0)
			data.append(0)
			t += 1.0 / float(rate)
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.stereo = false
	s.data = data
	return s


# --- per tick ----------------------------------------------------------------------

# Called from SceneRebuilder._update_life (the physics tick).
func update(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_update(delta)
	update_usec = Time.get_ticks_usec() - t0


func _update(delta: float) -> void:
	if not _relaxed:
		_relaxed = true
		_relax_lanes()
	_update_lights()
	_race_pause()
	if hold or paused_for_race:
		return
	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)
	var obs := _obstacles()
	var n := fleet.size()
	# far from the player a vehicle is stepped every third tick (with the
	# summed time): the traffic stays on schedule at a third of the cost
	_tick += 1
	var active: Array = []
	var pp: Vector3 = game.player.global_position if game.player != null else Vector3.ZERO
	for i in n:
		var v: Dictionary = fleet[i]
		v.acc = float(v.get("acc", 0.0)) + delta
		var far: bool = (v.pos2 as Vector2).distance_to(Vector2(pp.x, pp.z)) > FAR_LOD
		active.append(not far or (_tick + i) % 3 == 0)
		if active[i]:
			v.pts = VehicleRules.lane_points(v.lane.path, v.lane.cum, v.s, float(v.front) + VehicleRules.LOOK)
	var free_other: Array = []
	var free_veh: Array = []
	var blocker: Array = []
	for i in n:
		var v: Dictionary = fleet[i]
		if not active[i]:
			free_other.append(INF)
			free_veh.append(INF)
			blocker.append(-1)
			continue
		var reach: float = v.front + VehicleRules.LOOK + 3.0
		var near: Array = []
		for o in obs:
			if (o.pos as Vector2).distance_to(v.pos2) < reach + float(o.r):
				near.append(o)
		# the lane, moved sideways while going round something (lat_goal)
		var left0: Vector2 = -VehicleRules.right_of(VehicleRules.dir_at(v.lane.path, v.lane.cum, v.s))
		_pass_check(v, i, left0, float(v.acc))
		var lat_use: float = v.lat_goal if absf(float(v.lat_goal)) > 0.01 else float(v.lat)
		var margin: float = VehicleRules.DODGE_MARGIN if absf(float(v.lat_goal)) > 0.01 else VehicleRules.SIDE_MARGIN
		var fo := _gap(v, _shifted(near, left0 * lat_use), margin)
		free_other.append(fo)
		var what := ""
		if fo < INF: # name what it waits for (tests, diagnostics, the dodge)
			var best_d := INF
			for o in near:
				var d := (o.pos as Vector2).distance_to(v.pos2)
				if d < best_d:
					best_d = d
					what = str(o.kind)
					_last_other[i] = "%s %s" % [o.kind, (o.node as Node).name if o.node is Node else ""]
		var best := INF
		var who := -1
		for j in n:
			if j == i:
				continue
			var gap := _gap_to_vehicle(v, fleet[j], reach, left0 * lat_use)
			if gap < best:
				best = gap
				who = j
		# the route buses/motos and anything else on these roads (Traffic)
		var tr = game.get("traffic")
		if tr != null:
			var foreign: float = tr.gap(TRAFFIC_ID + i, v.pts, float(v.front), float(v.half_w), "village", minf(best, fo))
			if foreign < best:
				best = foreign
				who = -1
				_last_other[i] = "route vehicle"
			elif who >= 0 and best < INF:
				tr.waiting_on[TRAFFIC_ID + i] = TRAFFIC_ID + who # (the gridlock breaker follows these too)
			if tr.has_priority(TRAFFIC_ID + i):
				best = INF # let through to break a gridlock (Traffic._resolve)
				who = -1
		free_veh.append(best)
		blocker.append(who)
		_dodge(v, near, left0, fo, best, what, float(v.acc))
	# two vehicles each waiting for the other (a junction): the lower index goes
	for i in n:
		var j: int = blocker[i]
		var dodging_i: bool = absf(float(fleet[i].lat_goal)) > 0.01
		var dodging_j: bool = j >= 0 and absf(float(fleet[j].lat_goal)) > 0.01
		# the one going round something goes first, else the lower index
		if j >= 0 and blocker[j] == i and (dodging_i if dodging_i != dodging_j else i < j):
			var best := INF
			for k in n:
				if k != i and k != j:
					best = minf(best, _gap_to_vehicle(fleet[i], fleet[k], fleet[i].front + VehicleRules.LOOK + 3.0))
			free_veh[i] = best
	for i in n:
		var v: Dictionary = fleet[i]
		if not active[i]:
			continue
		var dt: float = v.acc
		v.acc = 0.0
		var free: float = minf(free_other[i], free_veh[i])
		v.free = free
		v.blocker = "" if free == INF else ("vehicle" if free_veh[i] <= free_other[i] else str(_last_other.get(i, "other")))
		var limit := VehicleRules.limit_at(v.lane.lim, v.lane.cum, v.s)
		var target := minf(minf(v.cruise, limit), VehicleRules.target_speed(free, v.cruise))
		var old_v: float = v.v
		v.v = VehicleRules.step_speed(v.v, target, dt)
		if float(v.get("stun", 0.0)) > 0.0: # a Kamehameha-scale blast stopped it dead
			v.stun = float(v.stun) - dt
			v.v = 0.0
			v.blocked_for = maxf(float(v.get("blocked_for", 0.0)), 0.2) # it sits a moment, then goes
		v.hard_with = -1
		if float(v.get("rev_hold", 0.0)) > 0.0:
			# backed up for an oncoming one: waits while it gets by
			v.rev_hold = float(v.rev_hold) - dt
			v.v = 0.0
			target = 0.0
		var s0: float = v.s
		var lat0: float = v.lat
		var s1: float = s0 + v.v * dt if v.v > 0.0 else s0
		var reversing := false
		if float(v.get("rev", 0.0)) > 0.0:
			var back := minf(REV_SPEED * dt, float(v.rev))
			if _back_clear(v, i, s0 - back, lat0):
				s1 = s0 - back
				reversing = true
				v.rev = float(v.rev) - back
				if float(v.rev) <= 0.0:
					v.rev_hold = REV_HOLD
			else:
				v.rev = 0.0
				v.rev_hold = REV_HOLD * 0.5
			v.v = 0.0
			target = 0.0
		var lat_speed: float = float(v.v) * 0.6
		# out of lane and nose to nose with a vehicle: pull back in (slowly,
		# even at a standstill) unless the one being gone round is right there
		if absf(float(v.lat)) > 0.01 and float(v.v) < 0.2 and v.blocker == "vehicle" and float(v.blocked_for) > 1.0 and not _someone_in_lane(v):
			v.lat_goal = 0.0
			lat_speed = 0.4
		var lat_want := _lat_target(v)
		if absf(float(v.lat_goal)) <= 0.01 and float(v.pass_hold) > 0.0:
			lat_speed = maxf(lat_speed, PASS_LAT_SPEED) # easing over for the oncoming one, even stopped
		var lat1: float = move_toward(lat0, lat_want, lat_speed * dt)
		# the sideways part first: easing over is allowed unless it touches
		# someone (easing away from one whose margin it already touches is
		# fine: that is how two meet and pass on a narrow lane)
		var p0 := VehicleRules.pose(v.lane.path, v.lane.cum, s0, v.wheelbase)
		var side0 := Vector2(cos(p0.yaw), -sin(p0.yaw))
		var fwd0 := Vector2(sin(p0.yaw), cos(p0.yaw))
		var c0: Vector2 = p0.pos + side0 * lat0 + fwd0 * float(v.centre_z)
		if lat1 != lat0:
			var cl: Vector2 = p0.pos + side0 * lat1 + fwd0 * float(v.centre_z)
			for j in n:
				if j == i:
					continue
				var oc := _centre(fleet[j])
				if (oc - cl).length_squared() > 225.0:
					continue
				if VehicleRules.footprints_overlap(cl, p0.yaw, v.half_w + 0.05, v.half_len + 0.1, oc, fleet[j].yaw, fleet[j].half_w, fleet[j].half_len):
					var away := cl.distance_to(oc) > c0.distance_to(oc) + 0.0005
					if not away or VehicleRules.footprints_overlap(cl, p0.yaw, v.half_w, v.half_len, oc, fleet[j].yaw, fleet[j].half_w, fleet[j].half_len):
						lat1 = lat0
						break
		# hard rule: never step into another vehicle's footprint -- checked
		# against the candidate pose (s1, lat1)
		var p := VehicleRules.pose(v.lane.path, v.lane.cum, s1, v.wheelbase)
		var c: Vector2 = p.pos + Vector2(cos(p.yaw), -sin(p.yaw)) * lat1 + Vector2(sin(p.yaw), cos(p.yaw)) * float(v.centre_z)
		var tr_p = game.get("traffic")
		if s1 != s0 and not reversing and not (tr_p != null and tr_p.has_priority(TRAFFIC_ID + i)):
			for j in n:
				if j == i:
					continue
				var oc := _centre(fleet[j])
				if (oc - c).length_squared() > 225.0:
					continue # far enough that no plausible pose this tick reaches it
				if VehicleRules.footprints_overlap(c, p.yaw, v.half_w + 0.05, v.half_len + 0.1, oc, fleet[j].yaw, fleet[j].half_w, fleet[j].half_len):
					if (oc - c0).dot(fwd0) < 0.0 and c.distance_to(oc) >= c0.distance_to(oc):
						continue # behind it and pulling away
					s1 = s0
					p = p0
					c = p0.pos + side0 * lat1 + fwd0 * float(v.centre_z)
					v.v = 0.0
					v.hard = int(v.get("hard", 0)) + 1
					v.hard_with = j
					if tr_p != null:
						tr_p.waiting_on[TRAFFIC_ID + i] = TRAFFIC_ID + j # (the gridlock breaker follows this)
					target = 0.0 # counts as held up (horn, unstick)
					if free == INF:
						free = 0.0
						v.blocker = "vehicle"
					break
		var trf = game.get("traffic")
		if s1 != s0 and not reversing and trf != null and trf.overlaps(TRAFFIC_ID + i, c, p.yaw, v.half_w + 0.05, v.half_len + 0.1, "village"):
			s1 = s0 # a route vehicle is there: hold
			v.hard_with = -2
			var cl2: Vector2 = p0.pos + side0 * lat1 + fwd0 * float(v.centre_z)
			if trf.overlaps(TRAFFIC_ID + i, cl2, p0.yaw, v.half_w, v.half_len, "village"):
				lat1 = lat0
			v.v = 0.0
			target = 0.0
			if free == INF:
				free = 0.0
				v.blocker = "vehicle"
		if int(v.hard_with) == -1 and float(v.v) < 0.1 and free < 1.0 and v.blocker == "vehicle":
			v.hard_with = int(blocker[i]) if int(blocker[i]) >= 0 else -2 # stopped right up against it
		if int(v.hard_with) != -1 and float(v.blocked_for) > 1.5 and float(v.get("rev", 0.0)) <= 0.0 and float(v.get("rev_hold", 0.0)) <= 0.0:
			_maybe_back_up(v, i)
		v.s = fposmod(s1, v.lane.total)
		v.lat = lat1
		v.lat_rate = (lat1 - lat0) / maxf(dt, 0.0001)
		if absf(float(v.lat) - _lat_target(v)) > 0.2:
			# creeping round, slowed by the brakes (no car sheds 5 m/s in a frame)
			v.v = minf(float(v.v), maxf(2.5, old_v - VehicleRules.HARD_DECEL * dt))
		var was_braking: bool = bool(v.get("braking", false))
		v.braking = v.v < old_v - 0.3 * dt or (v.v < 0.2 and free < INF)
		# the tyre squeal is for a real emergency stop only: the brake lights
		# show every slow-down, an ordinary one (DECEL) makes no sound
		var decel := (old_v - float(v.v)) / maxf(dt, 0.0001)
		var now_s := Time.get_ticks_msec() * 0.001
		if v.braking and not was_braking and old_v > SQUEAL_FROM and decel > SQUEAL_DECEL \
				and now_s - float(v.get("squeal_at", -100.0)) > SQUEAL_GAP and game.audio != null:
			v.squeal_at = now_s
			game.audio.play_sfx("car_brake", v.node)
		_apply_pose(v, dt, false)
		# the yard is not a road: baskets, stools and stalls under the wheels
		# get thrown (LooseProps.run_over — a bus through the market breaks things)
		var lp = game.get("loose_props")
		if lp != null and float(v.v) > 0.8 and not reversing:
			var wp: Vector3 = v.node.global_position
			lp.run_over(wp, Vector3(sin(v.yaw), 0.0, cos(v.yaw)), float(v.half_w), float(v.half_len), float(v.v))
		if game.audio != null:
			var eng_name: String = {"bus": "bus_engine_loop", "truck": "truck_engine_loop", "moto": "moto_cub_loop"}.get(str(v.kind), "car_engine_loop")
			game.audio.play_loop("vehicle_engine_%d" % int(v.i), eng_name, v.node, -6.0)
		# waiting: the horn after 1.5 s, then every 4 s
		if target < 0.3 and free < INF:
			v.blocked_for += dt
			if VehicleRules.honk_due(v.blocked_for, v.last_honk, int(v.honked)):
				v.honked = 0 if int(v.honked) >= VehicleRules.HONK_MAX else int(v.honked) + 1
				v.last_honk = v.blocked_for
				v.honks += 1
				if game.audio != null:
					var horn_sfx: String = {"bus": "bus_horn", "moto": "moto_horn"}.get(str(v.spec.get("horn", "car")), "car_horn")
					game.audio.play_sfx(horn_sfx, v.node)
				elif v.horn.is_inside_tree():
					v.horn.play()
			_unstick(v, dt)
		else:
			v.blocked_for = 0.0
			v.last_honk = -1.0
			v.honked = 0
		if v.v > VehicleRules.HIT_SPEED:
			_check_hits(v)
	if _push_left > 0.0 and game.player != null:
		_push_left -= delta
		game.player.move_and_collide(_push * delta)


# Nose to nose with one coming the other way (or across) where neither can
# get by (a corner of a 3.5 m lane between walls): one backs up REV_DIST m,
# the way drivers do, and waits REV_HOLD s for the other to pass. Of two
# village vehicles the higher index gives way; a route vehicle (it can't
# reverse) is always given way to.
const SQUEAL_FROM := 5.0 # m/s: slower than this a stop never squeals
const SQUEAL_DECEL := 5.5 # m/s^2: harder than comfortable braking (VehicleRules.DECEL 3.2)
const SQUEAL_GAP := 10.0 # s between two squeals of one vehicle
const REV_SPEED := 1.3
const REV_DIST := 5.0
const REV_HOLD := 3.5


func _maybe_back_up(v: Dictionary, i: int) -> void:
	var hw := int(v.hard_with)
	var oyaw := 0.0
	if hw >= 0:
		var o: Dictionary = fleet[hw]
		if float(o.get("rev", 0.0)) > 0.0 or float(o.get("rev_hold", 0.0)) > 0.0 or i < hw:
			return
		oyaw = float(o.yaw)
	else:
		var tr = game.get("traffic")
		var tid := int(tr.waiting_on.get(TRAFFIC_ID + i, -1)) if tr != null else -1
		if tid < 0 or not tr.entries.has(tid) or tid >= 4000:
			return
		oyaw = float(tr.entries[tid].yaw)
	if cos(oyaw - float(v.yaw)) > 0.5:
		return # the same way: a queue, not a stand-off
	v.rev = REV_DIST
	v.backups = int(v.get("backups", 0)) + 1


# Is the pose at arc length s (lateral lat) free to back into? Touching one
# is fine only if the step takes it further away (the one it is backing
# away from).
func _back_clear(v: Dictionary, i: int, s: float, lat: float) -> bool:
	var p := VehicleRules.pose(v.lane.path, v.lane.cum, s, v.wheelbase)
	var c: Vector2 = p.pos + Vector2(cos(p.yaw), -sin(p.yaw)) * lat + Vector2(sin(p.yaw), cos(p.yaw)) * float(v.centre_z)
	var c0 := _centre(v)
	for j in fleet.size():
		if j == i:
			continue
		var oc := _centre(fleet[j])
		if (oc - c).length_squared() > 225.0:
			continue
		if VehicleRules.footprints_overlap(c, p.yaw, v.half_w, v.half_len, oc, fleet[j].yaw, fleet[j].half_w, fleet[j].half_len) and c.distance_to(oc) <= c0.distance_to(oc):
			return false
	var tr = game.get("traffic")
	if tr != null:
		for oid in tr.entries:
			var e: Dictionary = tr.entries[oid]
			if e.sys == "village" or (e.pos2 as Vector2).distance_squared_to(c) > 225.0:
				continue
			if VehicleRules.footprints_overlap(c, p.yaw, v.half_w, v.half_len, e.pos2, e.yaw, e.half_w, e.half_len) and c.distance_to(e.pos2) <= c0.distance_to(e.pos2):
				return false
	return true


# Meeting one coming the other way on a narrow lane (a bus and a truck on a
# 3.5 m village road don't fit side by side in their lanes): both keep to
# the right, easing onto the verge by up to PASS_SHIFT where it is clear of
# walls and trees, and creep past each other. v.pass_hold keeps the shift
# for a moment after the other has gone by.
const PASS_SHIFT := 0.6
const PASS_LAT_SPEED := 0.45
const PASS_AHEAD := 16.0


func _pass_check(v: Dictionary, i: int, left0: Vector2, dt: float) -> void:
	v.pass_hold = maxf(0.0, float(v.get("pass_hold", 0.0)) - dt)
	var fwd := Vector2(sin(v.yaw), cos(v.yaw))
	var right := VehicleRules.right_of(fwd)
	var met := false
	for j in fleet.size():
		if j != i and _meets(v, fwd, right, fleet[j].pos2, float(fleet[j].yaw), float(fleet[j].half_len)):
			met = true
			break
	var tr = game.get("traffic")
	if not met and tr != null:
		for oid in tr.entries:
			var e: Dictionary = tr.entries[oid]
			if e.sys != "village" and _meets(v, fwd, right, e.pos2, float(e.yaw), float(e.half_len)):
				met = true
				break
	if not met:
		return
	if float(v.pass_hold) <= 0.0 or float(v.get("pass_lat", 0.0)) == 0.0:
		# how far over there is room for (checked once per meeting)
		v.pass_lat = 0.0
		for cand: float in [PASS_SHIFT, PASS_SHIFT * 0.6, PASS_SHIFT * 0.3]:
			if _space_clear(v, left0 * -cand):
				v.pass_lat = -cand
				break
	v.pass_hold = 1.5


func _meets(v: Dictionary, fwd: Vector2, right: Vector2, pos: Vector2, yaw: float, half_len: float) -> bool:
	var of := Vector2(sin(yaw), cos(yaw))
	if of.dot(fwd) > -0.5:
		return false
	var rel: Vector2 = pos - (v.pos2 as Vector2)
	var ahead := rel.dot(fwd)
	return ahead > -(float(v.half_len) + half_len) and ahead < PASS_AHEAD + half_len and absf(rel.dot(right)) < 4.0


# Where the vehicle steers sideways to: round an obstacle (lat_goal), over
# to the right for an oncoming one (pass_lat), else its lane.
func _lat_target(v: Dictionary) -> float:
	if absf(float(v.lat_goal)) > 0.01:
		return float(v.lat_goal)
	if float(v.get("pass_hold", 0.0)) > 0.0:
		return float(v.get("pass_lat", 0.0))
	return 0.0


func _gap_to_vehicle(v: Dictionary, o: Dictionary, reach: float, shift := Vector2.ZERO) -> float:
	var rel: Vector2 = (o.pos2 as Vector2) - (v.pos2 as Vector2)
	if rel.length() > reach + float(o.half_len) + 1.0:
		return INF
	if rel.dot(Vector2(sin(v.yaw), cos(v.yaw))) < -(float(o.half_len) + float(v.rear) + 1.0):
		return INF # wholly behind
	# the other vehicle as a row of circles along its length
	var fwd := Vector2(sin(o.yaw), cos(o.yaw))
	var c := _centre(o)
	var r: float = o.half_w
	var circles: Array = []
	var along: float = -o.half_len + r
	while along < o.half_len - r * 0.5:
		var q := c + fwd * along
		circles.append(Vector3(q.x, q.y, r))
		along += r * 1.2
	var q2: Vector2 = c + fwd * (float(o.half_len) - r)
	circles.append(Vector3(q2.x, q2.y, r))
	if shift != Vector2.ZERO:
		for k in circles.size():
			circles[k] = Vector3(circles[k].x - shift.x, circles[k].y - shift.y, circles[k].z)
	# oncoming traffic in its own lane passes close by: only a real overlap counts
	var head_on := fwd.dot(Vector2(sin(v.yaw), cos(v.yaw))) < -0.5
	return _gap(v, circles, -0.1 if head_on else VehicleRules.SIDE_MARGIN)


func _gap(v: Dictionary, obstacles: Array, margin: float) -> float:
	if not v.has("pts"):
		v.pts = VehicleRules.lane_points(v.lane.path, v.lane.cum, v.s, float(v.front) + VehicleRules.LOOK)
	return VehicleRules.gap_pts(v.pts, v.front, v.half_w, obstacles, margin)


# Obstacles as gap_ahead wants them, moved by -shift (= the lane moved by +shift).
func _shifted(near: Array, shift: Vector2) -> Array:
	var out: Array = []
	for o in near:
		out.append(Vector3(o.pos.x - shift.x, o.pos.y - shift.y, o.r))
	return out


# Going round a villager, the dog or the buffalo standing in the lane: after
# the horn has had its chance (3 s waiting), if a path 1.3-2.5 m toward the
# road's centre is clear of them, of other vehicles and of anything solid, the
# vehicle creeps round (the lateral move is tied to its forward speed) and
# returns to its lane once they are behind it. The player is never gone
# round: a vehicle waits for him.
func _dodge(v: Dictionary, near: Array, left0: Vector2, fo: float, fv: float, what: String, delta: float) -> void:
	var dodging := absf(float(v.lat_goal)) > 0.01
	if dodging: # back into the lane once the lane itself is clear again for a moment
		var fo0 := _gap(v, _shifted(near, Vector2.ZERO), VehicleRules.SIDE_MARGIN)
		v.lat_clear = float(v.lat_clear) + delta if fo0 == INF else 0.0
		if float(v.lat_clear) > 0.8:
			v.lat_goal = 0.0
			return
	if fo == INF or float(v.blocked_for) < 3.0 or what == "player" or what == "" or fv < INF:
		return
	v.dodge_t = float(v.get("dodge_t", 0.0)) + delta
	if float(v.dodge_t) < 0.5:
		return
	v.dodge_t = 0.0
	if _oncoming(v, 45.0):
		return
	for cand in [0.6, 0.9, 1.2, 1.5, 1.8, 2.1, 2.5, -0.4, -0.7]:
		if absf(cand - float(v.lat_goal)) < 0.05:
			continue
		var sh: Vector2 = left0 * cand
		if _gap(v, _shifted(near, sh), VehicleRules.DODGE_MARGIN) < INF:
			continue
		var clear := true
		for o in fleet:
			if o != v and _gap_to_vehicle(v, o, float(v.front) + VehicleRules.LOOK + 3.0, sh) < INF:
				clear = false
				break
		if clear and _space_clear(v, sh):
			v.lat_goal = cand
			v.lat_clear = 0.0
			return


# Someone standing where the vehicle would be back in its own lane.
func _someone_in_lane(v: Dictionary) -> bool:
	var lane_left := Vector2(cos(v.yaw), -sin(v.yaw))
	var c: Vector2 = _centre(v) - lane_left * float(v.lat)
	for o in _obstacles():
		if o.kind != "player" and VehicleRules.in_footprint(o.pos, c, v.yaw, float(v.half_w), float(v.half_len), float(o.r)):
			return true
	return false


# Another vehicle coming the other way within `dist` ahead, near this lane.
func _oncoming(v: Dictionary, dist: float) -> bool:
	var fwd := Vector2(sin(v.yaw), cos(v.yaw))
	for o in fleet:
		if o == v:
			continue
		var of := Vector2(sin(o.yaw), cos(o.yaw))
		var rel: Vector2 = (o.pos2 as Vector2) - (v.pos2 as Vector2)
		var ahead := rel.dot(fwd)
		if of.dot(fwd) < -0.3 and float(o.v) > 0.3 and ahead > 0.0 and ahead < dist and absf(rel.dot(VehicleRules.right_of(fwd))) < 5.0:
			return true
	return false


# Last resort for a jam nobody can clear (a villager who stays put in the
# lane, two vehicles nose to nose): after 20 s, and only where the player
# can't see it happen (out of the camera's view and not right beside him),
# the vehicle moves on along
# its lane to the next stretch where it fits clear of everything.
const UNSTICK_AFTER := 20.0


func _unstick(v: Dictionary, delta: float) -> void:
	if float(v.blocked_for) < UNSTICK_AFTER or game == null or game.player == null:
		return
	v.unstick_t = float(v.get("unstick_t", 0.0)) + delta
	if float(v.unstick_t) < 2.0:
		return
	v.unstick_t = 0.0
	if _seen((v.node as Node3D).global_position):
		return
	var ln: Dictionary = v.lane
	var s0: float = v.s
	var obs := _obstacles()
	for step in range(6, 160, 4):
		v.s = fposmod(s0 + float(step), ln.total)
		v.lat = 0.0
		v.lat_goal = 0.0
		v.lat_rate = 0.0
		_apply_pose(v, 1.0, true)
		if _seen((v.node as Node3D).global_position):
			continue
		var ok := true
		for o in fleet:
			if o != v and VehicleRules.footprints_overlap(_centre(v), v.yaw, float(v.half_w) + 1.0, float(v.half_len) + 4.0, _centre(o), o.yaw, o.half_w, o.half_len):
				ok = false
				break
		if ok:
			for o in obs:
				if VehicleRules.in_footprint(o.pos, _centre(v), v.yaw, float(v.half_w) + 1.0, float(v.half_len) + 6.0, float(o.r)):
					ok = false
					break
		if ok:
			v.blocked_for = 0.0
			v.last_honk = -1.0
			v.honked = 0
			v.v = 0.0
			v.unstuck = int(v.unstuck) + 1
			v.erase("pts")
			return
	v.s = s0
	_apply_pose(v, 1.0, true)


# Whether the player could watch p: near him, or in the camera's view.
func _seen(p: Vector3) -> bool:
	var pp: Vector3 = game.player.global_position
	if p.distance_to(pp) < 14.0:
		return true
	var cam: Camera3D = game.get("camera")
	return cam != null and cam.is_inside_tree() and cam.is_position_in_frustum(p) and p.distance_to(cam.global_position) < 120.0


# Nothing solid (posts, walls) where the vehicle would drive, moved by shift.
func _space_clear(v: Dictionary, shift: Vector2) -> bool:
	if not is_inside_tree():
		return true
	var box := BoxShape3D.new()
	var ahead: float = float(v.front) + 6.0
	box.size = Vector3(float(v.half_w) * 2.0 + 0.2, 1.6, ahead + float(v.rear))
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.collision_mask = 1
	var ex: Array[RID] = []
	if game.player != null:
		ex.append(game.player.get_rid())
	q.exclude = ex
	var fwd := Vector2(sin(v.yaw), cos(v.yaw))
	var c: Vector2 = v.pos2 + shift + fwd * (ahead - float(v.rear)) * 0.5
	q.transform = Transform3D(Basis(Vector3.UP, v.yaw), Vector3(c.x, float(v.y) + 1.1, c.y))
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


# Everything a driver brakes for: [{pos: Vector2, r, kind, node}]
func _obstacles() -> Array:
	var out: Array = []
	if game.player != null:
		var riding: bool = game.get("bike") != null and game.bike.has_method("riding_or_mounting") and game.bike.riding_or_mounting()
		var pp: Vector3 = game.player.global_position
		out.append({"pos": Vector2(pp.x, pp.z), "r": OBSTACLE_R.bike if riding else OBSTACLE_R.player, "kind": "player", "node": game.player})
	var bike = game.get("bike")
	if bike != null and is_instance_valid(bike) and bike.is_inside_tree() and not (bike.has_method("riding_or_mounting") and bike.riding_or_mounting()):
		out.append({"pos": Vector2(bike.global_position.x, bike.global_position.z), "r": 0.9, "kind": "bike", "node": bike})
	for p in people():
		out.append({"pos": Vector2(p.global_position.x, p.global_position.z), "r": OBSTACLE_R.person, "kind": "person", "node": p})
	for key in ["dog", "buffalo"]:
		var a = game.get(key)
		if a != null and is_instance_valid(a) and a.is_inside_tree() and a.visible:
			out.append({"pos": Vector2(a.global_position.x, a.global_position.z), "r": OBSTACLE_R[key], "kind": key, "node": a})
	# NpcLife's cyclists (their bicycles run ahead of the rider's body)
	var life = game.get("npc_life")
	if life != null and life.get("cyclists") != null:
		for n in life.cyclists:
			var b = n.get("bike") if n is Dictionary else null
			if b != null and is_instance_valid(b) and b is Node3D and b.is_inside_tree() and b.is_visible_in_tree():
				out.append({"pos": Vector2(b.global_position.x, b.global_position.z), "r": OBSTACLE_R.rider, "kind": "rider", "node": b})
	return out


# The villagers, read through their nodes (whatever system moves them).
func people() -> Array:
	if _people_tick == _tick and _tick > 0:
		return _people_cache
	_people_tick = _tick
	_people_cache = _people_list()
	return _people_cache


var _people_tick := -1


func _people_list() -> Array:
	var out: Array = []
	var list = game.get("people")
	if list == null:
		return out
	for p in list:
		if p != null and is_instance_valid(p) and p is Node3D and p.is_inside_tree() and p.visible:
			out.append(p)
	return out


func _check_hits(v: Dictionary) -> void:
	var c := _centre(v)
	var fwd := Vector2(sin(v.yaw), cos(v.yaw))
	if game.player != null and _hit_cooldown <= 0.0:
		var pp: Vector3 = game.player.global_position
		if pp.y < v.y + 1.8 and VehicleRules.in_footprint(Vector2(pp.x, pp.z), c, v.yaw, v.half_w, v.half_len, 0.4):
			_hit_player(v, fwd)
	var knocked = game.get("npc_knocked")
	if knocked == null:
		return
	var reach: float = float(v.half_len) + 1.5
	for p in people():
		var q: Vector3 = p.global_position
		if absf(q.x - c.x) > reach or absf(q.z - c.y) > reach or knocked.has(p):
			continue
		if VehicleRules.in_footprint(Vector2(q.x, q.z), c, v.yaw, v.half_w, v.half_len, 0.3):
			var side := VehicleRules.right_of(fwd)
			var s := signf(side.dot(Vector2(q.x, q.z) - c))
			if s == 0.0:
				s = 1.0
			var away := Vector3(fwd.x, 0.0, fwd.y) * float(v.v) * 0.8 + Vector3(side.x, 0.0, side.y) * s * 2.5
			knocked[p] = {"vel": away + Vector3(0.0, 3.6, 0.0), "spin": randf_range(4.0, 8.0) * (1.0 if randf() < 0.5 else -1.0), "down": 0.0}
			knocks += 1
			if game.audio != null:
				game.audio.play_sfx("vehicle_impact", v.node)


# A blast wave (Kamehameha, quake) crossing the road: every vehicle caught in
# the corridor is stopped dead for a moment, then carries on. Returns how
# many were caught.
func beam_hit(origin: Vector3, dir: Vector3, length: float, width: float) -> int:
	var d := Vector2(dir.x, dir.z)
	if d.length() < 0.01:
		return 0
	d = d.normalized()
	var o := Vector2(origin.x, origin.z)
	var n := 0
	for i in fleet.size():
		var v: Dictionary = fleet[i]
		var node = v.get("node")
		if node == null or not is_instance_valid(node):
			continue
		var p := Vector2(node.global_position.x, node.global_position.z)
		var rel := p - o
		var along := rel.dot(d)
		if along < -1.0 or along > length:
			continue
		if absf(rel.x * d.y - rel.y * d.x) > width * 0.5 + float(v.half_w) + 0.8:
			continue
		if float(v.get("stun", 0.0)) <= 0.0:
			v.v = 0.0
			v.stun = 1.4 + randf() * 0.6
			n += 1
			if game.audio != null:
				game.audio.play_sfx("vehicle_impact", node, -3.0, 0.15)
	if n > 0 and game.cam_shake != null:
		game.cam_shake = maxf(float(game.cam_shake), 0.3)
	return n


# Any strong blast (Kamehameha, quake, a big hit_sphere) centred at `at`:
# every vehicle inside the radius is stopped for a moment, longer and harder
# the stronger the blow. Returns how many were caught.
func blast_hit(at: Vector3, radius: float, s: float) -> int:
	var n := 0
	for i in fleet.size():
		var v: Dictionary = fleet[i]
		var node = v.get("node")
		if node == null or not is_instance_valid(node):
			continue
		var p: Vector3 = node.global_position
		var d := Vector2(p.x - at.x, p.z - at.z).length()
		if d > radius + float(v.half_len) + 1.0:
			continue
		var stun := clampf(0.8 + 1.4 * s, 0.8, 2.6)
		v.stun = maxf(float(v.get("stun", 0.0)), stun)
		v.v = 0.0
		n += 1
		if game.audio != null:
			game.audio.play_sfx("vehicle_impact", node, -4.0, 0.15)
	if n > 0 and game.cam_shake != null:
		game.cam_shake = maxf(float(game.cam_shake), 0.25)
	return n


func _hit_player(v: Dictionary, fwd: Vector2) -> void:
	_hit_cooldown = 1.5
	hits += 1
	var pp: Vector3 = game.player.global_position
	var side := VehicleRules.right_of(fwd)
	var s := signf(side.dot(Vector2(pp.x, pp.z) - _centre(v)))
	if s == 0.0:
		s = 1.0
	_push = Vector3(side.x, 0.0, side.y) * s * 7.0 + Vector3(fwd.x, 0.0, fwd.y) * float(v.v) * 0.6
	_push_left = 0.25
	var combat = game.get("combat")
	if combat != null and combat.has_method("hurt_player"):
		combat.hurt_player(4.0 + float(v.v) * 0.8, Vector3(_centre(v).x, pp.y, _centre(v).y), null, false)
	game.cam_shake = maxf(float(game.cam_shake), 0.45)
	if game.has_method("_toast"):
		game._toast("Cẩn thận xe!", true)
	if game.audio != null:
		game.audio.play_sfx("vehicle_impact", v.node)
		var horn_sfx: String = {"bus": "bus_horn", "moto": "moto_horn"}.get(str(v.spec.get("horn", "car")), "car_horn")
		game.audio.play_sfx(horn_sfx, v.node)
	elif v.horn.is_inside_tree():
		v.horn.play()


# --- pose ------------------------------------------------------------------------

# Road height at arc length s of a lane: each 1 m sample is measured once
# (the drawn road via its ray-only ground cover, else the terrain), then
# interpolated.
func _lane_height(ln: Dictionary, s: float) -> float:
	var path: PackedVector2Array = ln.path
	var n := path.size()
	if not ln.has("h") or (ln.h as PackedFloat32Array).size() != n:
		var h := PackedFloat32Array()
		h.resize(n)
		h.fill(NAN)
		ln.h = h
	var total: float = ln.total
	s = fposmod(s, total)
	var cum: PackedFloat32Array = ln.cum
	var i := clampi(cum.bsearch(s, true) - 1, 0, n - 1)
	var j := (i + 1) % n
	var hs: PackedFloat32Array = ln.h
	for k in [i, j]:
		if is_nan(hs[k]):
			var q := path[k]
			var g: float = game._ground_height(q.x, q.y) if game != null else 0.0
			hs[k] = _height(q.x, q.y, g) if _relaxed else g
	ln.h = hs
	var seg := cum[i + 1] - cum[i]
	return lerpf(hs[i], hs[j], (s - cum[i]) / seg if seg > 0.0001 else 0.0)


func _height(x: float, z: float, ref_y: float) -> float:
	var h: float = game._ground_height(x, z) if game != null and game.has_method("_ground_height") else 0.0
	if is_inside_tree():
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, ref_y + 1.5, z), Vector3(x, ref_y - 2.0, z), GROUND_COVER_LAYER)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			h = maxf(h, float(hit.position.y))
	return h


# The drawn road under an axle where the vehicle really is (sideways on the
# verge, going round someone, over a transit road's raised asphalt): the
# lane's cached profile under it, the drawn ground cover and the transit
# asphalt, whichever is highest. (Only the lane profile left the wheels
# sunk into a raised patch the lane itself didn't cross.)
func _axle_height(v: Dictionary, pos2: Vector2, fwd: Vector3, along: float) -> float:
	var q := pos2 + Vector2(fwd.x, fwd.z) * along
	var h := _lane_height(v.lane, float(v.s) + along)
	if is_inside_tree():
		var ref: float = float(v.get("y", h))
		var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(q.x, ref + 1.2, q.y), Vector3(q.x, ref - 1.5, q.y), GROUND_COVER_LAYER))
		if not hit.is_empty() and not (hit.collider is AnimatableBody3D):
			h = maxf(h, float(hit.position.y))
	var tr = game.get("transit") if game != null else null
	if tr != null and tr.ok:
		h = maxf(h, float(tr.drawn_y(q.x, q.y)))
	return h


func _apply_pose(v: Dictionary, delta: float, snap: bool) -> void:
	var p := VehicleRules.pose(v.lane.path, v.lane.cum, v.s, v.wheelbase)
	var yaw: float = p.yaw
	var lane_left := Vector2(cos(yaw), -sin(yaw))
	if absf(float(v.lat_rate)) > 0.001 and float(v.v) > 0.1:
		yaw += atan2(float(v.lat_rate), float(v.v)) # nosing out while going round
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	var pos2: Vector2 = p.pos + lane_left * float(v.lat)
	# road height under each axle from the lane's cached profile (the roads
	# are drawn flat across, so no side-to-side sampling is needed)
	var hf := _axle_height(v, pos2, fwd, float(v.wheelbase) * 0.5)
	var hr := _axle_height(v, pos2, fwd, -float(v.wheelbase) * 0.5)
	var pitch := atan2(hf - hr, float(v.wheelbase))
	var curv := tan(float(p.steer)) / float(v.wheelbase)
	var lat_acc := float(v.v) * float(v.v) * curv
	var roll := 0.0
	if v.kind == "moto":
		roll = clampf(-atan(lat_acc / 9.8), -0.4, 0.4) # leaning into the bend
		if v.has("rig"):
			var rig = v.rig
			var want: float = 1.0 if float(v.v) < 0.9 else (0.0 if float(v.v) > 1.6 else float(rig.foot))
			rig.foot = 1.0 if snap and want > 0.5 else move_toward(float(rig.foot), want, delta * 2.5)
			var k: float = rig.foot
			roll -= 0.1 * k * k * (3.0 - 2.0 * k) # resting on the left foot (left side down)
	else:
		roll = clampf(lat_acc * 0.012, -0.05, 0.05) # body roll on its springs
	var y := (hf + hr) * 0.5
	var k := 1.0 if snap else minf(1.0, delta * 10.0)
	v.yaw = yaw if snap else lerp_angle(v.yaw, yaw, minf(1.0, delta * 14.0))
	v.pitch = lerpf(v.pitch, pitch, k)
	v.roll = lerpf(v.roll, roll, minf(1.0, delta * 4.0) if not snap else 1.0)
	v.y = y if snap else lerpf(v.y, y, k)
	v.steer = lerpf(v.steer, float(p.steer), k)
	v.pos2 = pos2
	var basis := Basis(Vector3.UP, v.yaw) * Basis(Vector3.RIGHT, -v.pitch) * Basis(Vector3.BACK, v.roll)
	var root: Node3D = v.node
	root.global_transform = Transform3D(basis, Vector3(pos2.x, v.y, pos2.y))
	var trf = game.get("traffic") if game != null else null
	if trf != null:
		trf.put(TRAFFIC_ID + int(v.i), "village", _centre(v), float(v.yaw), float(v.half_w), float(v.half_len))
	(v.hull as Node3D).global_transform = root.global_transform
	_exhaust(v, delta)
	v.spin = VehicleRules.wheel_spin(v.spin, float(v.v) * delta, v.wheel_r)
	for w in v.wheels:
		var steer: float = v.steer * 1.6 if w.steer else 0.0
		if w.get("own", false): # a Meshy wheel: its own left / right geometry, no mirroring turn
			(w.node as Node3D).rotation = Vector3(v.spin, steer, 0.0)
		else:
			(w.node as Node3D).rotation = Vector3(v.spin * float(w.side), (0.0 if w.side > 0.0 else PI) + steer, 0.0)


# The village loop race (Races "vong_lang") shares these roads: while it
# runs the traffic is off the roads (hidden, no collision) and comes back
# where it was when the race ends.
func _race_pause() -> void:
	var races = game.get("races") if game != null else null
	var racing: bool = races != null and races.has_method("racing") and races.racing() and str(races.course.get("id", "")) == "vong_lang"
	if racing == paused_for_race:
		return
	paused_for_race = racing
	for v in fleet:
		(v.node as Node3D).visible = not racing
		(v.hull as AnimatableBody3D).collision_layer = 0 if racing else VEHICLE_LAYER
		v.v = 0.0
		if racing and game.get("traffic") != null:
			game.traffic.drop(TRAFFIC_ID + int(v.i))


# --- lights ------------------------------------------------------------------------

func night_amount() -> float:
	if game == null:
		return 0.0
	var realism = game.get("realism")
	if realism != null and realism.get("night_blend") != null:
		return float(realism.night_blend)
	return 1.0 if game.get("night") else 0.0


func _update_lights() -> void:
	var nb := night_amount()
	(mats.head as StandardMaterial3D).emission_energy_multiplier = nb * 5.0
	(mats.tail as StandardMaterial3D).emission_energy_multiplier = nb * 1.2
	(mats.tail_brake as StandardMaterial3D).emission_energy_multiplier = 2.0 + nb * 2.5
	for v in fleet:
		var spot: SpotLight3D = v.spot
		if spot != null:
			spot.visible = nb > 0.05
			spot.light_energy = nb * (3.0 if v.kind != "moto" else 1.8)
		var want: Material = mats.tail_brake if v.braking else mats.tail
		if (v.tail as MeshInstance3D).material_override != want:
			(v.tail as MeshInstance3D).material_override = want


# --- test hooks ------------------------------------------------------------------

# Puts vehicle i at arc length s of its lane, stopped.
func place(i: int, s: float) -> void:
	var v: Dictionary = fleet[i]
	v.s = fposmod(s, v.lane.total)
	v.v = 0.0
	v.blocked_for = 0.0
	v.last_honk = -1.0
	v.lat = 0.0
	v.lat_goal = 0.0
	v.lat_rate = 0.0
	v.erase("pts")
	_apply_pose(v, 1.0, true)


# A point in vehicle i's lane `ahead` metres past its front bumper.
func lane_point(i: int, ahead: float) -> Vector3:
	var v: Dictionary = fleet[i]
	var q := VehicleRules.point_at(v.lane.path, v.lane.cum, v.s + v.front + ahead)
	return Vector3(q.x, _height(q.x, q.y, v.y), q.y)


func footprint(i: int) -> Dictionary:
	var v: Dictionary = fleet[i]
	return {"centre": _centre(v), "yaw": v.yaw, "half_w": v.half_w, "half_len": v.half_len}



# A puff of exhaust from the tail pipe now and then while near the player,
# quicker while pulling away (game/Fx.gd pools them).
func _exhaust(v: Dictionary, delta: float) -> void:
	if game == null or game.get("fx") == null or game.fx == null or game.player == null or delta <= 0.0:
		return
	var root: Node3D = v.node
	if root.global_position.distance_to(game.player.global_position) > 40.0:
		return
	var sp := float(v.v)
	var accel := sp - float(v.get("fx_v", sp))
	v.fx_v = sp
	v.fx_t = float(v.get("fx_t", 0.0)) - delta
	if float(v.fx_t) > 0.0:
		return
	v.fx_t = 0.18 if accel > 0.01 else (0.6 if sp > 0.5 else 1.1)
	var back := -float(v.half_len) + 0.1
	game.fx.exhaust(root.global_transform * Vector3(0.2 if v.kind == "moto" else 0.45, 0.3, back), -root.global_transform.basis.z)
