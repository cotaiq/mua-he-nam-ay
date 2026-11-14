extends Node3D
# Plan 5b V1: a procedural Minsk motorbike (the Belarusian 125 every Vietnamese
# village knows): dark red tank and side covers, black dual seat, round
# headlight on a high handlebar, chrome exhaust down the right side, spoked
# wheels. About 2.1 x 0.75 x 1.15 m. The police officer rides it to a crook.
#
# Model space: origin on the ground between the wheels, +Z forward (like the
# other vehicles, yaw = atan2(dir.x, dir.z)), +Y up, the rider's right is -X.
#   build() -> Node3D      fills this node with the bike (also returns it);
#                          children `Rider` and `Pillion` (Marker3D) are the seats
#   drive(path, speed)     follows a PackedVector3Array (ground points, y kept)
#                          at up to `speed` m/s, slowing for bends and the end
#   signal arrived         it stopped at the end of the path (also fired, deferred,
#                          by drive() with fewer than 2 points, so `await arrived` never hangs)
#   stop()                 abandon the ride (footprint removed)
# While driving it registers its footprint in game.traffic each tick (system
# "minsk", like the trains and buses) and drops it on arrival / stop / exit.
# Add it under the world root (its transform is written in parent space).

signal arrived

const BikeRules = preload("res://game/life/vehicles/BikeRules.gd")
const MeshyFit = preload("res://game/world/MeshyFit.gd")

const WHEEL_R := 0.33
const AXLE_Y := 0.33
const RIDE_LIFT := 0.03 # m the whole bike sits above its ground point
const FRONT_Z := 0.78
const REAR_Z := -0.72
const WHEELBASE := 1.5
const HEAD := Vector3(0.0, 1.02, 0.47) # steering head (fork pivot)
const TRAFFIC_ID := 1800 # 1800-1899: below Traffic.RAIL_IDS (4000), clear of the fleet (1000+), transit (2000+) and city (3000+) ids
const HALF_W := 0.42
const HALF_L := 1.05
const ACCEL := 3.5 # m/s^2
const BRAKE := 6.0 # m/s^2
const END_BRAKE := 3.0 # m/s^2 used to plan the stop at the path's end
const LAT_ACCEL := 4.5 # m/s^2 a bend may ask
const MIN_SPEED := 3.0 # m/s slowest a bend slows it to
const LOOKAHEAD := 1.5 # m the bike looks along the path to steer

static var _next_id := 0

var game
var _mats := {}
var _fork: Node3D = null
var _wheel_r := WHEEL_R # the drawn wheels' radius (the Meshy model's own when it is in)
var _front_spin: Node3D = null
var _rear_spin: Node3D = null
var _built := false
var _id := 0

var _path := PackedVector3Array()
var _cum := PackedFloat32Array()
var _driving := false
var _s := 0.0
var _speed := 0.0
var _cruise := 9.0
var _yaw := 0.0
var _kappa := 0.0
var _lean := 0.0 # positive into a left turn
var _pitch := 0.0
var _spin := 0.0
var _has_footprint := false
# Park mode (police): when it stops (arrival, stop()) the bike keeps its
# footprint at the parked pose so traffic brakes for it, until it drives again
# (the same id keeps being updated), release_footprint() or it leaves the tree.
var hold_footprint := false


func setup(g) -> Node3D:
	game = g
	return self


# ------------------------------------------------------------ the bike

func _mat(key: String, albedo: Color, metal: float, rough: float, emit := Color(0, 0, 0), two_sided := false) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = metal
	m.roughness = rough
	if emit != Color(0, 0, 0):
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = 1.6
	if two_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[key] = m
	return m


func _materials() -> void:
	_mat("red", Color(0.46, 0.04, 0.06), 0.35, 0.32)
	_mat("red_fender", Color(0.40, 0.035, 0.05), 0.35, 0.35, Color(0, 0, 0), true)
	_mat("chrome", Color(0.66, 0.68, 0.72), 1.0, 0.22)
	_mat("engine", Color(0.34, 0.35, 0.38), 0.7, 0.45)
	_mat("frame", Color(0.06, 0.06, 0.07), 0.5, 0.5)
	_mat("seat", Color(0.025, 0.025, 0.03), 0.0, 0.75)
	_mat("tyre", Color(0.03, 0.03, 0.033), 0.0, 0.92)
	_mat("rubber", Color(0.02, 0.02, 0.02), 0.0, 0.9)
	_mat("lens", Color(0.92, 0.86, 0.68), 0.0, 0.1, Color(0.85, 0.75, 0.5))
	_mat("tail", Color(0.9, 0.05, 0.04), 0.0, 0.3, Color(0.85, 0.04, 0.03))
	_mat("plate", Color(0.9, 0.9, 0.86), 0.0, 0.6)
	_mat("dial", Color(0.05, 0.05, 0.06), 0.3, 0.4)


func _put(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, basis := Basis.IDENTITY, nm := "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = Transform3D(basis, pos)
	if nm != "":
		mi.name = nm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, basis := Basis.IDENTITY) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _put(parent, b, mat, pos, basis)


# A cylinder from a to b (parent space).
func _tube(parent: Node3D, a: Vector3, b: Vector3, r: float, mat: Material, r2 := -1.0) -> MeshInstance3D:
	var c := CylinderMesh.new()
	var d := b - a
	c.height = d.length()
	c.top_radius = r2 if r2 >= 0.0 else r
	c.bottom_radius = r
	c.radial_segments = 10
	c.rings = 1
	var up := d.normalized()
	var basis := Basis.IDENTITY
	if up.dot(Vector3.UP) < -0.9999:
		basis = Basis(Vector3.RIGHT, PI)
	elif up.dot(Vector3.UP) < 0.9999:
		basis = Basis(Quaternion(Vector3.UP, up))
	return _put(parent, c, mat, (a + b) * 0.5, basis)


func _ball(parent: Node3D, pos: Vector3, r: float, mat: Material, scale := Vector3.ONE) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 14
	s.rings = 8
	return _put(parent, s, mat, pos, Basis.from_scale(scale))


# A cylinder lying along X (axle, handlebar) or Z (headlight).
func _drum(parent: Node3D, pos: Vector3, r: float, length: float, mat: Material, along := "x") -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = length
	c.radial_segments = 16
	c.rings = 1
	var basis := Basis(Vector3.BACK, PI * 0.5) if along == "x" else Basis(Vector3.RIGHT, PI * 0.5)
	return _put(parent, c, mat, pos, basis)


# A strip of a cylinder round the X axis at `centre`: angles from the top
# (0) toward the front (positive), width along X. A mudguard.
func _fender(parent: Node3D, centre: Vector3, radius: float, width: float, a0: float, a1: float, mat: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 14
	var hw := width * 0.5
	for i in n:
		var t0 := lerpf(a0, a1, float(i) / n)
		var t1 := lerpf(a0, a1, float(i + 1) / n)
		var p0 := Vector3(0.0, cos(t0), sin(t0))
		var p1 := Vector3(0.0, cos(t1), sin(t1))
		var quad := [
			Vector3(-hw, p0.y * radius, p0.z * radius), Vector3(hw, p0.y * radius, p0.z * radius),
			Vector3(hw, p1.y * radius, p1.z * radius), Vector3(-hw, p1.y * radius, p1.z * radius)]
		var n0 := p0
		var n1 := p1
		for tri in [[0, 1, 2], [0, 2, 3]]:
			for k: int in tri:
				st.set_normal(n0 if k < 2 else n1)
				st.add_vertex(quad[k])
		# the rolled lips on both edges, so the guard has a body from the side
		var lip := 0.05
		for sx in [-1.0, 1.0]:
			var o0 := Vector3(sx * hw, p0.y * radius, p0.z * radius)
			var o1 := Vector3(sx * hw, p1.y * radius, p1.z * radius)
			var i0 := Vector3(sx * hw, p0.y * (radius - lip), p0.z * (radius - lip))
			var i1 := Vector3(sx * hw, p1.y * (radius - lip), p1.z * (radius - lip))
			st.set_normal(Vector3(sx, 0.0, 0.0))
			for v in [o0, o1, i1, o0, i1, i0]:
				st.add_vertex(v)
	return _put(parent, st.commit(), mat, centre)


func _wheel(parent: Node3D, nm: String, pos: Vector3) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = nm
	pivot.position = pos
	parent.add_child(pivot)
	var spin := Node3D.new()
	spin.name = "Spin"
	pivot.add_child(spin)
	# tyre: a torus round the X axis (the mesh's own axis is Y)
	var tyre := TorusMesh.new()
	tyre.inner_radius = 0.25
	tyre.outer_radius = WHEEL_R
	tyre.rings = 28
	tyre.ring_segments = 10
	_put(spin, tyre, _mats["tyre"], Vector3.ZERO, Basis(Vector3.BACK, PI * 0.5))
	# chrome rim ring
	var rim := TorusMesh.new()
	rim.inner_radius = 0.235
	rim.outer_radius = 0.262
	rim.rings = 28
	rim.ring_segments = 6
	_put(spin, rim, _mats["chrome"], Vector3.ZERO, Basis(Vector3.BACK, PI * 0.5))
	# 16 spokes, thin, radial, in a shallow cone like real spokes
	for i in 16:
		var a := TAU * float(i) / 16.0
		var side := 1.0 if i % 2 == 0 else -1.0
		var dir := Vector3(0.0, cos(a), sin(a))
		var b := _box(spin, Vector3(0.004, 0.2, 0.004), dir * 0.145 + Vector3(side * 0.012, 0.0, 0.0), _mats["chrome"], Basis(Vector3.RIGHT, a))
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# hub and brake drum
	_drum(spin, Vector3.ZERO, 0.055, 0.13, _mats["chrome"])
	_drum(spin, Vector3.ZERO, 0.095, 0.085, _mats["engine"])
	return spin


func build() -> Node3D:
	if _built:
		return self
	_built = true
	name = "Minsk"
	if MeshyFit.has("minsk"):
		return _build_meshy()
	_materials()
	var red: Material = _mats["red"]
	var chrome: Material = _mats["chrome"]
	var engine: Material = _mats["engine"]
	var frame: Material = _mats["frame"]

	# wheels
	_rear_spin = _wheel(self, "RearWheel", Vector3(0.0, AXLE_Y, REAR_Z))

	# frame: down tube, engine cradle, seat rails
	_tube(self, Vector3(0.0, 0.98, 0.42), Vector3(0.0, 0.52, 0.30), 0.028, frame)
	_tube(self, Vector3(0.0, 0.52, 0.30), Vector3(0.0, 0.36, 0.10), 0.026, frame)
	_tube(self, Vector3(0.0, 0.36, -0.30), Vector3(0.0, 0.34, REAR_Z), 0.022, frame)
	_tube(self, Vector3(0.0, 0.94, 0.30), Vector3(0.0, 0.74, -0.12), 0.026, frame)
	for sx in [-1.0, 1.0]:
		_tube(self, Vector3(sx * 0.09, 0.72, -0.10), Vector3(sx * 0.12, 0.70, -0.78), 0.02, frame)
		_tube(self, Vector3(sx * 0.10, 0.44, -0.20), Vector3(sx * 0.10, AXLE_Y, REAR_Z), 0.024, frame) # swing arm
		# rear shocks: chrome spring over a dark damper
		_tube(self, Vector3(sx * 0.15, 0.36, REAR_Z + 0.06), Vector3(sx * 0.15, 0.70, -0.58), 0.014, frame)
		_tube(self, Vector3(sx * 0.15, 0.42, REAR_Z + 0.05), Vector3(sx * 0.15, 0.62, -0.60), 0.028, chrome)
		# foot pegs
		_drum(self, Vector3(sx * 0.27, 0.30, -0.14), 0.015, 0.12, chrome)
		_drum(self, Vector3(sx * 0.27, 0.32, -0.62), 0.013, 0.10, chrome)
		# the brackets that hold them (pegs used to hang in the air)
		_tube(self, Vector3(sx * 0.10, 0.44, -0.18), Vector3(sx * 0.24, 0.30, -0.14), 0.013, frame)
		_tube(self, Vector3(sx * 0.10, 0.35, -0.62), Vector3(sx * 0.24, 0.32, -0.62), 0.012, frame)

	# engine: crankcase, gearbox, finned cylinder leaning forward, cylinder head
	_ball(self, Vector3(0.0, 0.42, 0.06), 0.5, engine, Vector3(0.27, 0.25, 0.38))
	_ball(self, Vector3(0.0, 0.39, -0.24), 0.5, engine, Vector3(0.25, 0.20, 0.32))
	_drum(self, Vector3(0.0, 0.40, 0.06), 0.085, 0.34, engine)
	_drum(self, Vector3(-0.17, 0.40, -0.02), 0.06, 0.05, engine) # magneto cover, right
	_drum(self, Vector3(0.17, 0.40, -0.02), 0.065, 0.05, chrome) # clutch cover, left
	var cyl := Node3D.new()
	cyl.name = "Cylinder"
	cyl.position = Vector3(0.0, 0.52, 0.10)
	cyl.rotation.x = deg_to_rad(28.0)
	add_child(cyl)
	var barrel := CylinderMesh.new()
	barrel.top_radius = 0.07
	barrel.bottom_radius = 0.075
	barrel.height = 0.25
	_put(cyl, barrel, engine, Vector3(0.0, 0.12, 0.0))
	for i in 5:
		var fin := CylinderMesh.new()
		fin.top_radius = 0.105
		fin.bottom_radius = 0.105
		fin.height = 0.012
		_put(cyl, fin, engine, Vector3(0.0, 0.03 + 0.048 * i, 0.0))
	var head := CylinderMesh.new()
	head.top_radius = 0.085
	head.bottom_radius = 0.10
	head.height = 0.09
	_put(cyl, head, engine, Vector3(0.0, 0.27, 0.0))
	_put(cyl, _cyl_mesh(0.02, 0.05), chrome, Vector3(0.0, 0.335, 0.0)) # spark plug cap

	# exhaust: chrome header down the right (-X) side into a long muffler
	var pipe := [Vector3(0.0, 0.69, 0.27), Vector3(-0.10, 0.62, 0.30), Vector3(-0.20, 0.44, 0.24), Vector3(-0.23, 0.31, 0.06), Vector3(-0.23, 0.29, -0.30)]
	for i in pipe.size() - 1:
		_tube(self, pipe[i], pipe[i + 1], 0.024, chrome)
		_ball(self, pipe[i + 1], 0.026, chrome)
	_tube(self, Vector3(-0.23, 0.29, -0.30), Vector3(-0.22, 0.33, -1.00), 0.057, chrome, 0.05)
	_tube(self, Vector3(-0.22, 0.33, -1.00), Vector3(-0.22, 0.34, -1.06), 0.05, chrome, 0.038)
	_drum(self, Vector3(-0.22, 0.335, -0.55), 0.062, 0.03, chrome, "z") # muffler band

	# tank and filler cap
	var tank := _ball(self, Vector3(0.0, 0.83, 0.13), 0.5, red, Vector3(0.38, 0.26, 0.70))
	tank.name = "Tank"
	_put(self, _cyl_mesh(0.035, 0.02), chrome, Vector3(0.0, 1.0, 0.18))

	# seat (a flattened capsule lying along Z) and its rear grab bar
	var cap := CapsuleMesh.new()
	cap.radius = 0.16
	cap.height = 0.90
	var seat := _put(self, cap, _mats["seat"], Vector3(0.0, 0.80, -0.38), Basis(Vector3.RIGHT, PI * 0.5) * Basis.from_scale(Vector3(1.0, 1.0, 0.52)))
	seat.name = "Seat"
	_ball(self, Vector3(0.0, 0.84, -0.76), 0.5, _mats["seat"], Vector3(0.28, 0.16, 0.42))

	# side covers under the seat, mudguard, tail light and plate
	for sx in [-1.0, 1.0]:
		var cover := _ball(self, Vector3(sx * 0.15, 0.55, -0.28), 0.5, red, Vector3(0.09, 0.22, 0.38))
		cover.name = "SideCover"
		_drum(self, Vector3(sx * 0.194, 0.55, -0.28), 0.03, 0.01, chrome) # badge
	_fender(self, Vector3(0.0, AXLE_Y, REAR_Z), WHEEL_R + 0.05, 0.15, deg_to_rad(-84.0), deg_to_rad(32.0), _mats["red_fender"])
	_box(self, Vector3(0.08, 0.05, 0.05), Vector3(0.0, 0.50, -1.09), _mats["tail"], Basis(Vector3.RIGHT, deg_to_rad(-15.0)))
	_box(self, Vector3(0.19, 0.11, 0.008), Vector3(0.0, 0.40, -1.10), _mats["plate"], Basis(Vector3.RIGHT, deg_to_rad(8.0)))

	# fork, wheel, headlight and handlebar all swing with the steering
	_fork = Node3D.new()
	_fork.name = "Fork"
	_fork.position = HEAD
	add_child(_fork)
	var axle := Vector3(0.0, AXLE_Y - HEAD.y, FRONT_Z - HEAD.z)
	for sx in [-1.0, 1.0]:
		var top := Vector3(sx * 0.10, 0.02, -0.005)
		var low := Vector3(sx * 0.10, axle.y, axle.z)
		_tube(_fork, top, top.lerp(low, 0.55), 0.03, chrome)
		_tube(_fork, top.lerp(low, 0.55), low, 0.022, chrome, 0.03)
		_tube(_fork, Vector3(sx * 0.10, axle.y + 0.02, axle.z), Vector3(sx * 0.10, axle.y, axle.z), 0.03, engine)
	_tube(_fork, Vector3(-0.10, 0.02, -0.005), Vector3(0.10, 0.02, -0.005), 0.026, frame) # top yoke
	_tube(_fork, Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.10, -0.01), 0.03, frame) # steering stem
	_front_spin = _wheel(_fork, "FrontWheel", axle)
	_fender(_fork, axle, WHEEL_R + 0.05, 0.15, deg_to_rad(-30.0), deg_to_rad(86.0), _mats["red_fender"])
	# handlebar: cross bar, swept-back ends, black grips, levers, mirrors
	_drum(_fork, Vector3(0.0, 0.11, -0.01), 0.013, 0.52, chrome)
	for sx in [-1.0, 1.0]:
		var end := Vector3(sx * 0.26, 0.11, -0.01)
		var tip := Vector3(sx * 0.35, 0.115, -0.14)
		_tube(_fork, end, tip, 0.013, chrome)
		_tube(_fork, end.lerp(tip, 0.45), tip, 0.02, _mats["rubber"])
		_tube(_fork, end.lerp(tip, 0.4) + Vector3(0.0, -0.01, 0.0), end.lerp(tip, 0.4) + Vector3(sx * 0.03, -0.02, 0.13), 0.007, chrome) # lever
		_tube(_fork, Vector3(sx * 0.31, 0.115, -0.02), Vector3(sx * 0.36, 0.20, -0.02), 0.006, chrome) # mirror stem
		_ball(_fork, Vector3(sx * 0.36, 0.22, -0.02), 0.5, chrome, Vector3(0.10, 0.075, 0.012))
	# headlight: chrome bucket, glowing lens, speedometer on top
	_drum(_fork, Vector3(0.0, -0.05, 0.16), 0.095, 0.12, chrome, "z")
	var lens := _ball(_fork, Vector3(0.0, -0.05, 0.225), 0.5, _mats["lens"], Vector3(0.165, 0.165, 0.07))
	lens.name = "Headlight"
	_put(_fork, _cyl_mesh(0.045, 0.05), _mats["dial"], Vector3(0.0, 0.075, 0.03))
	_tube(_fork, Vector3(-0.10, -0.05, 0.10), Vector3(-0.10, 0.0, 0.0), 0.008, frame)
	_tube(_fork, Vector3(0.10, -0.05, 0.10), Vector3(0.10, 0.0, 0.0), 0.008, frame)

	set_process(false) # nothing to do until drive()

	# seats for the rider and a passenger
	var rider := Marker3D.new()
	rider.name = "Rider"
	rider.position = Vector3(0.0, 0.88, -0.20)
	add_child(rider)
	var pillion := Marker3D.new()
	pillion.name = "Pillion"
	pillion.position = Vector3(0.0, 0.88, -0.62)
	add_child(pillion)
	# Everything rides RIDE_LIFT above the path: the tyres used to sink 2-3 cm into
	# the road surface, which stands slightly proud of the ground height.
	var chassis := Node3D.new()
	chassis.name = "Chassis"
	chassis.position.y = RIDE_LIFT
	for part in get_children():
		remove_child(part)
		chassis.add_child(part)
	add_child(chassis)
	_add_hull()
	return self


# The Meshy Minsk (tools/meshy_assets.py, fitted by MeshyFit): its body, and its
# two wheels cut out and turning round their measured axles. The fork is part
# of the drawn body, so the bike does not steer visibly (a wheel turning under
# a fixed fork would look broken); the rider's seat is the measured one.
func _build_meshy() -> Node3D:
	var f := MeshyFit.fitted("minsk")
	var sp := MeshyFit.spec("minsk")
	var chassis := Node3D.new()
	chassis.name = "Chassis"
	chassis.position.y = RIDE_LIFT
	add_child(chassis)
	var body := MeshyFit.instance("minsk")
	chassis.add_child(body)
	var spins: Array = []
	for pc in f.pieces:
		if not (pc is Dictionary) or (pc as Dictionary).is_empty():
			continue
		var w := MeshInstance3D.new()
		w.mesh = pc.mesh
		w.position = pc.centre
		w.set_meta("realism_keep", true)
		chassis.add_child(w)
		spins.append(w)
		_wheel_r = (pc.size as Vector3).y * 0.5
	spins.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.position.z > b.position.z)
	if spins.size() == 2:
		_front_spin = spins[0]
		_rear_spin = spins[1]
		_front_spin.name = "FrontWheel"
		_rear_spin.name = "RearWheel"
	_fork = Node3D.new() # steering has nothing to turn on this model
	_fork.name = "Fork"
	chassis.add_child(_fork)
	var seat: Array = (sp.get("rider", {}) as Dictionary).get("seat", [0.0, 0.75, -0.23])
	var rider := Marker3D.new()
	rider.name = "Rider"
	rider.position = Vector3(float(seat[0]), float(seat[1]), float(seat[2]))
	chassis.add_child(rider)
	var pillion := Marker3D.new()
	pillion.name = "Pillion"
	pillion.position = Vector3(0.0, float(seat[1]) + 0.01, float(seat[2]) - 0.42)
	chassis.add_child(pillion)
	set_process(false)
	_add_hull()
	return self


# A solid body that moves with the bike (the child walks into it, it does not
# pass through her): the Meshy model's own slices and a box per wheel, else
# one box round the procedural bike. On the vehicles' layer, like the traffic.
func _add_hull() -> void:
	var hull := AnimatableBody3D.new()
	hull.name = "Hull"
	hull.sync_to_physics = false
	hull.collision_layer = preload("res://game/life/vehicles/Vehicles.gd").VEHICLE_LAYER
	hull.collision_mask = 0
	var boxes: Array = []
	if MeshyFit.has("minsk"):
		boxes = MeshyFit.hull_boxes("minsk", 4, 3)
		for pc in MeshyFit.fitted("minsk").pieces:
			if pc is Dictionary and not (pc as Dictionary).is_empty():
				var r: float = (pc.size as Vector3).y * 0.5
				boxes.append([pc.centre, Vector3(0.12, r * 2.0, r * 2.0)])
	else:
		boxes = [[Vector3(0.0, 0.6, 0.0), Vector3(HALF_W * 2.0, 1.1, HALF_L * 2.0)]]
	for b: Array in boxes:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = b[1]
		cs.shape = box
		cs.position = (b[0] as Vector3) + Vector3(0.0, RIDE_LIFT, 0.0)
		hull.add_child(cs)
	add_child(hull)


func _cyl_mesh(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 12
	c.rings = 1
	return c


# ------------------------------------------------------------ driving

func is_driving() -> bool:
	return _driving


# The lean into the current bend, radians (positive: into a left turn).
func lean_angle() -> float:
	return _lean


func current_speed() -> float:
	return _speed


func drive(path: PackedVector3Array, speed := 9.0) -> void:
	if not _built:
		build()
	if path.size() < 2:
		# nothing to drive (route_to found no road): still answer whoever awaits `arrived`
		_finish(false)
		if is_inside_tree():
			arrived.emit.call_deferred()
		else:
			arrived.emit()
		return
	_path = path
	_cum = PackedFloat32Array([0.0])
	for k in path.size() - 1:
		_cum.append(_cum[k] + Vector2(path[k].x, path[k].z).distance_to(Vector2(path[k + 1].x, path[k + 1].z)))
	_cruise = maxf(speed, 1.0)
	_s = 0.0
	_speed = 0.0
	_kappa = 0.0
	_lean = 0.0
	_yaw = _yaw_at(0.0)
	_driving = true
	_pose()
	set_process(true)


func stop() -> void:
	_finish(false)


# Park mode on: stop where it is and keep the footprint registered there (call
# again after moving the parked bike by hand to move the footprint too).
func park() -> void:
	hold_footprint = true
	if _driving:
		_finish(false)
	else:
		_footprint()


# Park mode off: the parked footprint goes away.
func release_footprint() -> void:
	hold_footprint = false
	_drop_footprint()


func _exit_tree() -> void:
	_drop_footprint()


func _finish(emit: bool) -> void:
	var was := _driving
	_driving = false
	_speed = 0.0
	_lean = 0.0
	_kappa = 0.0
	if hold_footprint:
		if was or _has_footprint:
			_footprint()
	else:
		_drop_footprint()
	set_process(false)
	if was:
		_pose()
	if emit:
		arrived.emit()


func _drop_footprint() -> void:
	if _has_footprint and game != null and game.get("traffic") != null:
		game.traffic.drop(_id)
	_has_footprint = false


func _length() -> float:
	return _cum[_cum.size() - 1]


func _point_at(s: float) -> Vector3:
	s = clampf(s, 0.0, _length())
	var k := clampi(_cum.bsearch(s, true) - 1, 0, _path.size() - 2)
	var seg := _cum[k + 1] - _cum[k]
	return _path[k].lerp(_path[k + 1], (s - _cum[k]) / seg if seg > 0.0001 else 0.0)


# The heading of the path around arc length s (from s to s + LOOKAHEAD).
func _yaw_at(s: float) -> float:
	var a := _point_at(s)
	var b := _point_at(s + LOOKAHEAD)
	if Vector2(b.x - a.x, b.z - a.z).length() < 0.05:
		a = _point_at(s - LOOKAHEAD)
	var d := Vector2(b.x - a.x, b.z - a.z)
	if d.length() < 0.001:
		return _yaw
	return atan2(d.x, d.y)


func _process(delta: float) -> void:
	if not _driving:
		return
	delta = minf(delta, 0.1)
	var remaining := _length() - _s
	# bends ahead: the tightest heading change per metre over the next 12 m
	var y0 := _yaw_at(_s)
	var bend := 0.0
	for k in [4.0, 8.0, 12.0]:
		bend = maxf(bend, absf(angle_difference(y0, _yaw_at(_s + k))) / k)
	var v_bend := clampf(sqrt(LAT_ACCEL / maxf(bend, 0.0001)), MIN_SPEED, _cruise)
	var v_end := sqrt(2.0 * END_BRAKE * maxf(remaining - 0.2, 0.0)) + 0.6
	var target := minf(_cruise, minf(v_bend, v_end))
	if target > _speed:
		_speed = minf(_speed + ACCEL * delta, target)
	else:
		_speed = maxf(_speed - BRAKE * delta, target)
	var ds := _speed * delta
	_s = minf(_s + ds, _length())
	# steering: the yaw follows the path, its rate gives the bend the bike is in
	var ty := _yaw_at(_s)
	var new_yaw := lerp_angle(_yaw, ty, 1.0 - exp(-10.0 * delta))
	if ds > 0.001:
		var k_now := angle_difference(_yaw, new_yaw) / ds
		_kappa = lerpf(_kappa, clampf(k_now, -1.0, 1.0), 1.0 - exp(-6.0 * delta))
	_yaw = new_yaw
	var target_lean := BikeRules.lean(_speed, _kappa)
	_lean = lerpf(_lean, target_lean, 1.0 - exp(-8.0 * delta))
	_spin = fposmod(_spin + ds / _wheel_r, TAU)
	_pose()
	_footprint()
	if _length() - _s < 0.25:
		_s = _length()
		_pose()
		_finish(true)


# Writes the transform from the current arc length, yaw, slope and lean.
func _pose() -> void:
	if _path.size() < 2:
		return
	var p := _point_at(_s)
	var a := _point_at(_s - 0.75)
	var b := _point_at(_s + 0.75)
	var flat := Vector2(b.x - a.x, b.z - a.z).length()
	if flat > 0.2:
		_pitch = lerpf(_pitch, -atan2(b.y - a.y, flat), 0.35)
	var basis := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch) * Basis(Vector3.BACK, -_lean)
	transform = Transform3D(basis, p)
	if _front_spin != null:
		_front_spin.rotation.x = _spin
		_rear_spin.rotation.x = _spin
		_fork.rotation.y = clampf(atan(WHEELBASE * _kappa), -0.5, 0.5)


func _footprint() -> void:
	if game == null or game.get("traffic") == null:
		return
	if not _has_footprint:
		_id = TRAFFIC_ID + (_next_id % 100)
		_next_id += 1
	var p := position
	game.traffic.put(_id, "minsk", Vector2(p.x, p.z), _yaw, HALF_W, HALF_L)
	_has_footprint = true
