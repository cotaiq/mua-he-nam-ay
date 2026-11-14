extends SceneTree
# tools/MapProbe.gd — samples the live game for the 2D map bake
# (tools/gen_map.py). Loads Main.tscn, waits for the ground cover, then writes
# artifacts/map/:
#   core_probe.bin  "MPB1", u32 n, f32 x0, f32 z0, f32 step, then n*n bytes:
#                   bit 0 water, bit 1 paved (ground cover / road), bit 2 roof
#                   (a solid surface > 1.8 m over the terrain), rows = z
#   pois.json       named places read from the live objects (world x, z)
#   city.json       the CityPlan's buildings and streets (the outer town)
#   godot --path D:/game --script res://tools/MapProbe.gd   (windowed is not needed)

const OUT := "res://artifacts/map/"
const STEP := 1.0
const GroundCover = preload("res://game/life/village/GroundCover.gd")

var scene


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await _frames(30)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 120000:
		var gc = scene.get("ground_cover")
		var town = scene.get("world_town")
		if (gc == null or gc.done) and (town == null or town.plan_ready):
			break
		await _frames(10)
	await physics_frame
	await physics_frame
	_core_grid()
	_pois()
	_city()
	print("MAPPROBE DONE")
	quit(0)


func _core_grid() -> void:
	var x0 := -424.0
	var z0 := -441.0
	var n := 833
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	var vd = scene.get("valley_dressing")
	var tr = scene.get("transit")
	var out := PackedByteArray()
	out.resize(n * n)
	var q_cover := PhysicsRayQueryParameters3D.new()
	q_cover.collision_mask = GroundCover.LAYER
	var q_solid := PhysicsRayQueryParameters3D.new()
	q_solid.collision_mask = 1
	var counts := [0, 0, 0]
	for j in n:
		var z := z0 + j * STEP
		for i in n:
			var x := x0 + i * STEP
			var b := 0
			if vd != null and vd.is_water(x, z):
				b |= 1
			var ground: float = scene._terrain_height(x, z)
			q_cover.from = Vector3(x, ground + 3.0, z)
			q_cover.to = Vector3(x, ground - 2.0, z)
			if not space.intersect_ray(q_cover).is_empty() or (tr != null and tr.on_road(x, z, 0.0)):
				b |= 2
			q_solid.from = Vector3(x, ground + 40.0, z)
			q_solid.to = Vector3(x, ground + 1.8, z)
			var hit := space.intersect_ray(q_solid)
			if not hit.is_empty() and (hit.normal as Vector3).y > 0.25:
				b |= 4
			out[j * n + i] = b
			for k in 3:
				if b & (1 << k):
					counts[k] += 1
	var f := FileAccess.open(OUT + "core_probe.bin", FileAccess.WRITE)
	f.store_buffer("MPB1".to_ascii_buffer())
	f.store_32(n)
	f.store_float(x0)
	f.store_float(z0)
	f.store_float(STEP)
	f.store_buffer(out)
	f.close()
	print("MAPPROBE core grid %dx%d water %d paved %d roof %d" % [n, n, counts[0], counts[1], counts[2]])


func _add(list: Array, name: String, kind: String, p, tier := 1) -> void:
	if p == null:
		return
	var v: Vector2
	if p is Vector3:
		v = Vector2(p.x, p.z)
	elif p is Vector2:
		v = p
	elif p is Array and p.size() >= 2:
		v = Vector2(float(p[0]), float(p[p.size() - 1]))
	else:
		return
	list.append({"name": name, "kind": kind, "x": snappedf(v.x, 0.1), "z": snappedf(v.y, 0.1), "tier": tier})


func _pois() -> void:
	var list: Array = []
	# quest givers (stations, the board, the elder) from the data the Givers build from
	var givers: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/givers.json"))
	for g: Dictionary in givers.get("givers", []):
		var name := String(g.get("sign", "")) if g.get("sign") != null and String(g.get("sign", "")) != "" else String(g.get("name", ""))
		_add(list, name.capitalize() if name == name.to_upper() and false else name, "giver", g.get("pos"), 2)
	# classrooms, shops, landmarks of the village export
	var gp: Dictionary = scene.scene_data.get("gameplay", {})
	for item in gp.get("shops", []):
		_add(list, String(item.get("name", "")), "shop", item.get("position"), 2)
	for item in gp.get("landmarks", []):
		_add(list, String(item.get("name", "")), "landmark", item.get("position"), 1)
	var rooms: Array = gp.get("classrooms", [])
	if not rooms.is_empty():
		var c := Vector2.ZERO
		for item in rooms:
			c += Vector2(float(item.position[0]), float(item.position[2]))
		c /= float(rooms.size())
		_add(list, "Trường làng", "school", c, 1)
	# home, the football ground, the caves, the waterfall
	if scene.home_floor.size != Vector2.ZERO:
		_add(list, "Nhà em", "home", scene.home_floor.get_center(), 1)
	elif scene.get("home") != null:
		_add(list, "Nhà em", "home", scene.home.bike_point(), 1)
	if scene.get("football") != null:
		_add(list, "Sân bóng", "sport", Vector2(-0.5, -134.0), 2)
	var sc = scene.get("secret_cave")
	if sc != null:
		_add(list, "Hang Bí Mật", "cave", Vector2(43.0, -212.6), 1)
		_add(list, "Thác nước", "waterfall", Vector2(43.0, -216.0), 1)
	var cave = scene.get("cave")
	if cave != null and cave.get("mouth") != null:
		_add(list, "Hang Dơi", "cave", cave.mouth, 1)
	else:
		_add(list, "Hang Dơi", "cave", Vector2(68.1, -378.0), 1)
	# places.json points that have player-facing names
	var named := {"cho": "Chợ quê", "cay_gao": "Cây gạo", "nha_bia": "Nhà bia", "dinh_thu": "Dinh thự hoang", "bai_rac": "Bãi rác", "trai_lam_tac": "Trại lâm tặc", "bee_tree": "Cây tổ ong"}
	var places: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/places.json"))
	for k in named:
		var p = places.get("points", {}).get(k)
		if p != null:
			_add(list, named[k], "place", p, 2)
	# bus stops and routes' names
	var tr = scene.get("transit")
	if tr != null:
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/world/transit.json"))
		var seen := {}
		for r: Dictionary in data.get("routes", []):
			var pts: Array = r.get("pts", [])
			for st in r.get("stops", []):
				var nm := String(st.get("name", ""))
				if seen.has(nm) or nm.begins_with("Ga "):
					continue # rail stations are labelled from the bake
				seen[nm] = true
				var want := float(st.get("s", 0.0))
				var acc := 0.0
				var at := Vector2(float(pts[0][0]), float(pts[0][1]))
				for i in range(1, pts.size()):
					var a := Vector2(float(pts[i - 1][0]), float(pts[i - 1][1]))
					var b := Vector2(float(pts[i][0]), float(pts[i][1]))
					var l := a.distance_to(b)
					if acc + l >= want:
						at = a.lerp(b, (want - acc) / maxf(l, 0.001))
						break
					acc += l
					at = b
				_add(list, nm, "bus", at, 2)
	# summits (with heights)
	var mm: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/mountains/meta.json"))
	var si := 0
	for s in mm.get("summits", []):
		si += 1
		list.append({"name": "%d m" % int(round(float(s[1]))), "kind": "summit", "x": float(s[0]), "z": float(s[2]), "tier": 2})
	var f := FileAccess.open(OUT + "pois.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"pois": list}, " "))
	f.close()
	print("MAPPROBE pois %d" % list.size())


func _city() -> void:
	var town = scene.get("world_town")
	var out := {"buildings": [], "streets": []}
	if town != null and town.plan != null and town.plan.ok:
		for b: Dictionary in town.plan.buildings:
			out.buildings.append([snappedf(b.x, 0.1), snappedf(b.z, 0.1), snappedf(b.yaw, 0.001), snappedf(b.w, 0.1), snappedf(b.d, 0.1), int(b.floors)])
		for s: Dictionary in town.plan.streets:
			var pts := []
			for p: Vector2 in s.pts:
				pts.append([snappedf(p.x, 0.1), snappedf(p.y, 0.1)])
			out.streets.append({"w": s.w, "kind": s.kind, "name": s.get("name", ""), "pts": pts})
	var f := FileAccess.open(OUT + "city.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	print("MAPPROBE city buildings %d streets %d" % [out.buildings.size(), out.streets.size()])
