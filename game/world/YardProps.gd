extends Node3D
# Village props made with Meshy (assets/props/meshy/<kind>.glb, tools/meshy_props.py):
# water jars, pickling jars, bamboo baskets, winnowing trays, stools, bamboo
# chairs, buckets, chicken coops, firewood, stone mortars, clay pots, carrying
# poles, bamboo daybeds and haystacks (cây rơm). Placed from
# assets/props/yard_props.json: by hand in Nhà em's yard (HouseBuilder's lot
# frame), and scattered on free lawn round every village house (scene.json
# collision kind "house"), each spot checked against the colliders, the roads,
# yards and water. Each prop is a frozen RigidBody3D handed to LooseProps, so
# the techniques knock it over or break it like the objects cut out of the
# village meshes. A haystack is soft: it stays and sheds straw when hit, and it
# is a SoftLanding spot (group soft_landing).

const FILE := "res://assets/props/yard_props.json"
const DIR := "res://assets/props/meshy/"
const HouseBuilder = preload("res://game/life/village/HouseBuilder.gd")

var game
var _kinds := {}
var _proto := {} # kind -> {mesh: ArrayMesh, size: Vector3} or null
var placed := 0
var _spots: Array = [] # [Vector2, radius] of every prop placed (the physics space only sees them a frame later)


func setup(g) -> Node3D:
	game = g
	name = "YardProps"
	if "--no-loose" in OS.get_cmdline_user_args() or str(OS.get_cmdline_args()).contains("BakeLooseProps"):
		return self
	if not FileAccess.file_exists(FILE):
		return self
	var data = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	if not (data is Dictionary):
		return self
	_kinds = data.get("kinds", {})
	_place.call_deferred(data)
	return self


func _place(data: Dictionary) -> void:
	# the colliders built this frame must be in the physics space before the spot checks
	await get_tree().physics_frame
	await get_tree().physics_frame
	var t0 := Time.get_ticks_msec()
	for e in data.get("home", []):
		var w := HouseBuilder.to_world(Vector3(float(e[1]), 0.0, float(e[2])))
		_spawn(str(e[0]), w, deg_to_rad(float(e[3])) - PI * 0.5, false)
	for e in data.get("outside_home", []):
		var w2 := HouseBuilder.to_world(Vector3(float(e[1]), 0.0, float(e[2])))
		_spawn(str(e[0]), w2, deg_to_rad(float(e[3])), true)
	# market stalls and other wayside pieces, at world coordinates already
	for e in data.get("market", []):
		_spawn(str(e[0]), Vector3(float(e[1]), 0.0, float(e[2])), deg_to_rad(float(e[3])), true)
	_scatter(data.get("scatter", {}))
	print("YARD PROPS: %d placed in %d ms" % [placed, Time.get_ticks_msec() - t0])


func _scatter(cfg: Dictionary) -> void:
	var pool: Array = cfg.get("pool", [])
	if pool.is_empty() or game.get("scene_data") == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(cfg.get("seed", 1))
	var per := int(cfg.get("per_house", 3))
	var hay_every := int(cfg.get("haystack_every", 0))
	var lot := HouseBuilder.lot_rect().grow(2.0)
	var houses: Array = []
	for c in game.scene_data.get("collision", []):
		if str(c.get("kind", "")) == "house":
			houses.append(c)
	var i := 0
	for h in houses:
		var hc := Vector2(float(h.x), float(h.z))
		if lot.has_point(hc):
			continue # Nhà em is dressed by hand
		var rx := float(h.get("rx", 2.0))
		var rz := float(h.get("rz", 2.0))
		var want := per
		var kinds: Array = []
		for k in want:
			kinds.append(pool[rng.randi() % pool.size()])
		if hay_every > 0 and i % hay_every == 0:
			kinds.append("cay_rom")
		i += 1
		for kind in kinds:
			var hay: bool = kind == "cay_rom"
			for tries in 14:
				# round the house, just off its walls (a haystack further out)
				var side := rng.randi() % 4
				var off := rng.randf_range(0.9, 2.2) if not hay else rng.randf_range(3.0, 6.0)
				var along := rng.randf_range(-1.0, 1.0)
				var p := hc
				match side:
					0: p += Vector2(rx + off, along * rz)
					1: p += Vector2(-rx - off, along * rz)
					2: p += Vector2(along * rx, rz + off)
					_: p += Vector2(along * rx, -rz - off)
				if _spawn(kind, Vector3(p.x, 0.0, p.y), rng.randf() * TAU, true) != null:
					break


# One prop at world (x, z) on the ground. check: test the spot first (free of
# colliders, not on a road / yard / water); returns the body or null.
func _spawn(kind: String, at: Vector3, yaw: float, check: bool):
	var pr = _prototype(kind)
	if pr == null:
		return null
	var size: Vector3 = pr.size
	var k: Dictionary = _kinds.get(kind, {})
	var ground: float = game._ground_height(at.x, at.z)
	at.y = ground
	var rr := maxf(size.x, size.z) * 0.5
	if check:
		for sp in _spots:
			if Vector2(at.x, at.z).distance_to(sp[0]) < rr + float(sp[1]) + (1.5 if kind == "cay_rom" else 0.4):
				return null
		if not _free(at, size, yaw, kind == "cay_rom"):
			return null
	_spots.append([Vector2(at.x, at.z), rr])
	var soft: bool = k.get("soft", false)
	var body := RigidBody3D.new()
	body.name = "Prop " + kind
	body.collision_layer = 1
	body.collision_mask = 1 | (1 << 18) | (1 << 20)
	body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	body.freeze = true
	body.mass = float(k.get("mass", 5.0))
	var pm := PhysicsMaterial.new()
	pm.friction = 0.85
	pm.bounce = 0.08
	body.physics_material_override = pm
	body.angular_damp = 0.8
	var cs := CollisionShape3D.new()
	if soft:
		var cyl := CylinderShape3D.new()
		cyl.radius = maxf(size.x, size.z) * 0.42
		cyl.height = size.y * 0.8
		cs.shape = cyl
		cs.position = Vector3(0.0, size.y * 0.4, 0.0)
	else:
		var box := BoxShape3D.new()
		box.size = Vector3(maxf(size.x, 0.08), maxf(size.y, 0.08), maxf(size.z, 0.08)) * 0.9
		cs.shape = box
		cs.position = Vector3(0.0, size.y * 0.5, 0.0)
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = pr.mesh
	mi.set_meta("realism_keep", true)
	body.add_child(mi)
	add_child(body)
	body.global_transform = Transform3D(Basis(Vector3.UP, yaw), at)
	if soft:
		body.add_to_group("soft_landing")
		body.set_meta("soft_radius", maxf(size.x, size.z) * 0.5)
	var lp = game.get("loose_props")
	if lp != null:
		lp.props.append({"body": body, "mesh": mi, "size": size, "base": at, "mass": body.mass, "src": kind,
			"breakable": bool(k.get("break", false)), "demolishable": bool(k.get("big", false)), "broken": false, "soft": soft,
			"aabb": AABB(at - Vector3(size.x, 0.0, size.z) * 0.5, size)})
	if soft:
		var rl = game.get("realism")
		if rl != null and rl.get("grass") != null and "exclusions" in rl.grass:
			var r := maxf(size.x, size.z) * 0.5
			rl.grass.exclusions.append(Rect2(at.x - r, at.z - r, r * 2.0, r * 2.0))
	placed += 1
	return body


func _free(at: Vector3, size: Vector3, yaw: float, hay: bool) -> bool:
	# the archery range and the paintball field keep their ground
	if preload("res://game/life/activities/paintball/PaintballArena.gd").reserved(at.x, at.z) or preload("res://game/world/AreaClear.gd").inside(preload("res://game/life/activities/ArcheryRange.gd").clear_zone(), at.x, at.z):
		return false
	var vd = game.get("valley_dressing")
	var r := maxf(size.x, size.z) * 0.5 + 0.3
	if vd != null and vd.has_method("water_near") and vd.water_near(at.x, at.z, r + 0.5):
		return false
	if _near_path(Vector2(at.x, at.z), r + 0.7):
		return false
	var tr = game.get("transit")
	if tr != null and tr.has_method("on_road") and tr.on_road(at.x, at.z, r + 1.0):
		return false
	var space := get_world_3d().direct_space_state
	# a drawn road, yard or floor under it (the ray-only ground cover)
	var q := PhysicsRayQueryParameters3D.create(at + Vector3(0.0, 3.0, 0.0), at + Vector3(0.0, -1.0, 0.0), 1 << 18)
	if not space.intersect_ray(q).is_empty():
		return false
	if absf(at.y - game._ground_height(at.x + r, at.z)) > 0.35 or absf(at.y - game._ground_height(at.x, at.z + r)) > 0.35:
		return false # on a slope or a bank
	var box := BoxShape3D.new()
	box.size = Vector3(size.x + 0.5, maxf(size.y - 0.2, 0.2), size.z + 0.5) if not hay else Vector3(size.x + 1.0, 2.0, size.z + 1.0)
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = box
	sq.transform = Transform3D(Basis(Vector3.UP, yaw), at + Vector3(0.0, 0.2 + box.size.y * 0.5, 0.0))
	sq.collision_mask = 1 | (1 << 2) | (1 << 3)
	var pl = game.get("player")
	if pl is CollisionObject3D:
		sq.exclude = [(pl as CollisionObject3D).get_rid()]
	return space.intersect_shape(sq, 1).is_empty()


# The kind's mesh, baked once: every surface of the glb in one ArrayMesh, feet
# at 0, centred, scaled to its height (h) or longest side (len).
func _prototype(kind: String):
	if _proto.has(kind):
		return _proto[kind]
	_proto[kind] = null
	var path := DIR + kind + ".glb"
	if not ResourceLoader.exists(path):
		return _proc_prototype(kind) # procedural kinds (sap_cho, rao_truc) need no glb
	var scene: Node3D = (load(path) as PackedScene).instantiate()
	var parts: Array = []
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for m in scene.find_children("", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		var xf := Transform3D.IDENTITY
		var n: Node = mi
		while n != null and n != scene:
			if n is Node3D:
				xf = (n as Node3D).transform * xf
			n = n.get_parent()
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			for i in v.size():
				v[i] = xf * v[i]
				lo = lo.min(v[i])
				hi = hi.max(v[i])
			arr[Mesh.ARRAY_VERTEX] = v
			if arr[Mesh.ARRAY_NORMAL] != null:
				var nr: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
				var nb := xf.basis.inverse().transposed()
				for i in nr.size():
					nr[i] = (nb * nr[i]).normalized()
				arr[Mesh.ARRAY_NORMAL] = nr
			arr[Mesh.ARRAY_TANGENT] = null
			parts.append([arr, mi.get_active_material(s)])
	scene.free()
	if parts.is_empty():
		return null
	var k: Dictionary = _kinds.get(kind, {})
	var raw := hi - lo
	var sc := float(k.get("h", 0.0)) / maxf(raw.y, 0.001) if k.has("h") else float(k.get("len", 1.0)) / maxf(maxf(raw.x, raw.z), 0.001)
	if k.has("h"):
		# a model that came out flatter than asked must not grow huge sideways
		sc = minf(sc, float(k.h) * 2.5 / maxf(maxf(raw.x, raw.z), 0.001))
	var base := Vector3((lo.x + hi.x) * 0.5, lo.y, (lo.z + hi.z) * 0.5)
	var mesh := ArrayMesh.new()
	for pa in parts:
		var arr: Array = pa[0]
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in v.size():
			v[i] = (v[i] - base) * sc
		arr[Mesh.ARRAY_VERTEX] = v
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mat = pa[1]
		if mat is BaseMaterial3D:
			mat = (mat as BaseMaterial3D).duplicate()
			mat.metallic = 0.55 if kind == "xo_nhom" else 0.0
			mat.roughness = 0.45 if kind == "xo_nhom" else 0.88
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	_proto[kind] = {"mesh": mesh, "size": raw * sc}
	return _proto[kind]


# Kinds built in code (no Meshy glb): a market stall and a bamboo fence
# section. Real-scale meshes, feet at y = 0, centred on x/z. Both are
# "big" in yard_props.json, so LooseProps topples them and a heavy enough
# blow shatters them into planks and thatch.
func _proc_prototype(kind: String):
	match kind:
		"sap_cho":
			var wood := _pmat(Color("8a6a42"), 0.85)
			var thatch := _pmat(Color("a8843c"), 0.95)
			var bamboo := _pmat(Color("b99b58"), 0.8)
			var parts := []
			for sx in [-1.05, 1.05]:
				for sz in [-0.7, 0.7]:
					parts.append([_box(0.07, 2.3, 0.07), Transform3D(Basis(), Vector3(sx, 1.15, sz)), wood])
			parts.append([_box(2.1, 0.8, 0.85), Transform3D(Basis(), Vector3(0.0, 0.55, 0.28)), wood]) # counter
			parts.append([_box(0.55, 0.32, 0.45), Transform3D(Basis(), Vector3(-0.5, 1.05, 0.28)), thatch]) # goods
			parts.append([_box(0.5, 0.28, 0.4), Transform3D(Basis(Vector3.UP, 0.4), Vector3(0.45, 1.02, 0.3)), bamboo])
			parts.append([_box(2.5, 0.06, 1.75), Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-14.0)), Vector3(0.0, 2.38, -0.05)), thatch]) # roof
			parts.append([_box(2.5, 0.05, 0.5), Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-14.0)), Vector3(0.0, 2.16, 0.72)), thatch]) # roof lip
			_proto[kind] = {"mesh": _proc_mesh(parts), "size": Vector3(2.5, 2.45, 1.8)}
			return _proto[kind]
		"rao_truc":
			var bam := _pmat(Color("b99b58"), 0.8)
			var parts := []
			for x in [-0.9, 0.0, 0.9]:
				parts.append([_box(0.07, 1.05, 0.07), Transform3D(Basis(), Vector3(x, 0.52, 0.0)), bam])
			parts.append([_box(1.95, 0.07, 0.045), Transform3D(Basis(), Vector3(0.0, 0.36, 0.0)), bam])
			parts.append([_box(1.95, 0.07, 0.045), Transform3D(Basis(), Vector3(0.0, 0.8, 0.0)), bam])
			_proto[kind] = {"mesh": _proc_mesh(parts), "size": Vector3(1.95, 1.05, 0.15)}
			return _proto[kind]
	return null


func _pmat(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b


# Merge primitive parts ([mesh, transform, material]) into one ArrayMesh.
func _proc_mesh(parts: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for p in parts:
		var arr: Array = (p[0] as Mesh).surface_get_arrays(0)
		var xf: Transform3D = p[1]
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nb := xf.basis.inverse().transposed()
		for i in v.size():
			v[i] = xf * v[i]
		arr[Mesh.ARRAY_VERTEX] = v
		if arr[Mesh.ARRAY_NORMAL] != null:
			var nr: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			for i in nr.size():
				nr[i] = (nb * nr[i]).normalized()
			arr[Mesh.ARRAY_NORMAL] = nr
		arr[Mesh.ARRAY_TANGENT] = null
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, p[2])
	return mesh


# The villagers' walking network (NpcLife's VillageNav): roads and the paths to
# every door. A prop must stand clear of each way (its half-width + pad), or the
# nav check finds the edge blocked and the villagers lose that house.
var _nav_segs: Array = []


func _near_path(p: Vector2, pad: float) -> bool:
	if _nav_segs.is_empty():
		var life = game.get("npc_life")
		var nav = life.get("nav") if life != null else null
		if nav == null:
			return false
		for e in nav.edges():
			var w := maxf(float(nav.half_w[e[0]]), float(nav.half_w[e[1]]))
			_nav_segs.append([nav.pos[e[0]], nav.pos[e[1]], maxf(w, 0.6)])
		if _nav_segs.is_empty():
			_nav_segs.append([Vector2.INF, Vector2.INF, 0.0])
	for sg in _nav_segs:
		if sg[0] == Vector2.INF:
			return false
		if Geometry2D.get_closest_point_to_segment(p, sg[0], sg[1]).distance_to(p) < float(sg[2]) + pad:
			return true
	return false

