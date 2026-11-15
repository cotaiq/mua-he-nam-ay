extends Node3D
# W1.5 S2 (ADR-04): the scene assembly moved out of SceneRebuilder.gd -
# manifest -> environment/camera/lights -> terrain -> assets/instance groups
# -> colliders -> tree crowns, plus the analytic terrain queries. Shared
# state (scene_root, scene_data, prefab_cache, the world/streamer vars,
# live_trees, trunk_spots, ...) stays on the game node and is reached
# through `game`; SceneRebuilder keeps same-name one-line forwarders.
# No expression was changed in the move.

var game  # SceneRebuilder.gd
const FoliageCards = preload("res://game/FoliageCards.gd")

func _read_manifest() -> Dictionary:
	var file := FileAccess.open(game.MANIFEST_PATH, FileAccess.READ)
	if file == null:
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		push_error("Unable to parse Godot scene metadata: " + json.get_error_message())
		return {}
	return json.data as Dictionary


func _create_environment() -> void:
	game.realism = preload("res://Realism.gd").new(game)
	game.environment_settings = game.realism.create_environment(game.scene_root)


func _create_camera() -> void:
	game.camera = Camera3D.new()
	game.camera.name = "PlayCanvas Camera"
	game.camera.position = Vector3(0.0, 4.0, 25.0)
	game.camera.fov = game.CAM_FOV
	game.camera.near = 0.08
	game.camera.far = 16000.0 # the game.backdrop ranges stand up to ~9 km out
	game.camera.current = true
	game.scene_root.add_child(game.camera)
	# The real game opens in first person; tools, tests, captures and headless
	# runs keep the follow boom (their fixtures assume it).
	var args := OS.get_cmdline_args()
	var scripted: bool = args.has("--script") or args.has("--write-movie") or DisplayServer.get_name() == "headless"
	if not scripted:
		game.cam_angle = game.CAM_ANGLE_FIRST


func _create_lights() -> void:
	# A single physically based game.sun/moon; sky light and GI replace the old
	# cartoon fill, rim and bounce lights.
	game.sun = game.realism.create_sun(game.scene_root)
	game.realism.update_time(game.minute, game.night, 10.0)


func _add_terrain() -> void:
	var packed := _load_packed(game.TERRAIN_PATH)
	if packed == null:
		return
	var terrain := packed.instantiate()
	_restore_vertex_colors(terrain)
	terrain.name = "Terrain"
	game.scene_root.add_child(terrain)
	game.mountains = preload("res://RealismMountains.gd").new(game)
	var rugged: bool = game.mountains.load_data()
	for mesh_instance in terrain.find_children("", "MeshInstance3D", true, false):
		if rugged and str(mesh_instance.name).begins_with("MountainRing"):
			# replaced by the baked heightfield (RealismMountains.gd)
			mesh_instance.get_parent().remove_child(mesh_instance)
			mesh_instance.free()
			continue
		if not str(mesh_instance.name).begins_with("MountainRing"):
			# terrain.glb's old flat base plane (±500 m); it overlaps the
			# outer world's cells between the core edge (~416 m) and its own
			# edge. _world_setup() shrinks it to the core square once the
			# outer world's data loads (see _clip_flat_plane_to_core).
			game._terrain_flat_plane = mesh_instance
		mesh_instance.create_trimesh_collision()
	if rugged:
		game.mountains.build(game.scene_root, game.realism)
	_world_setup()


# The streamed outer world (Outer World phase 1): only when its baked data
# loads; otherwise the game keeps the old 390 m radius. --world-dir=<path>
# points it at another data folder (e.g. a test fixture).
func _world_setup() -> void:
	var t = preload("res://game/world/WorldTerrain.gd").new()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--world-dir="):
			t.data_dir = a.substr(12)
	if not t.load_meta():
		return
	game.world_terrain = t
	_clip_flat_plane_to_core()
	game.world_state = preload("res://game/world/WorldState.gd").new()
	game.world_streamer = preload("res://game/world/WorldStreamer.gd").new()
	game.add_child(game.world_streamer)
	game.world_streamer.setup(game, game.world_terrain, game.world_state)
	# Register game.world_streamer's cell builders here, right after it exists and
	# before the first update() -- a builder registered later never runs for
	# cells that already got built (see WorldStreamer.gd's docstring).
	game.world_coast = preload("res://game/world/WorldCoast.gd").new().setup(game, game.world_terrain, game.world_state)
	game.add_child(game.world_coast) # ticks its worker jobs
	game.world_streamer.register_builder(game.world_coast)
	game.world_flora = preload("res://game/world/WorldFlora.gd").new().setup(game, game.world_terrain, game.world_state)
	game.add_child(game.world_flora)
	# the archery range and the paintball field stay free of world trees and
	# shrubs (with a margin, so the game.camera behind the game.player is not in leaves)
	for zone: Array in [preload("res://game/life/activities/ArcheryRange.gd").clear_zone(), preload("res://game/life/activities/paintball/PaintballArena.gd").clear_zone()]:
		game.world_flora.keep_clear(zone[0], zone[1], zone[2])
	game.world_streamer.register_builder(game.world_flora)
	game.world_town = preload("res://game/world/WorldTown.gd").new().setup(game, game.world_terrain, game.world_state)
	game.add_child(game.world_town) # ticks the city plan / cell jobs
	game.world_streamer.register_builder(game.world_town)
	game.city_life = preload("res://game/world/CityLife.gd").new().setup(game, game.world_town)
	game.add_child(game.city_life) # the city's pedestrians and traffic
	game.register_interactable(game.city_life) # E: talk to city people, buy at market stalls
	game.transit = preload("res://game/world/Transit.gd").new().setup(game)
	game.add_child(game.transit) # roads, buses and bus stops between the village and the world
	game.register_interactable(game.transit)
	game.railway = preload("res://game/world/Railway.gd").new().setup(game)
	game.add_child(game.railway) # the game.railway loop round the valley: track, stations, crossings, trains
	game.power_lines = preload("res://game/world/PowerLines.gd").new().setup(game)
	game.add_child(game.power_lines) # the electricity network along the roads
	game.beach_life = preload("res://game/world/BeachLife.gd").new().setup(game, game.world_terrain)
	game.add_child(game.beach_life) # swimmers, sunbathers, strollers at the resorts
	game.world_ocean = preload("res://game/world/Ocean.gd").new()
	game.add_child(game.world_ocean)
	game.world_ocean.setup(game, game.world_terrain)
	game.city_river = preload("res://game/world/CityRiver.gd").new()
	game.add_child(game.city_river)
	game.city_river.setup(game) # water in the city river (after the ocean: it stops where the sea starts)
	game.backdrop = preload("res://game/world/Backdrop.gd").new().setup(game)
	game.add_child(game.backdrop) # range behind range round the landward sides


# terrain.glb's flat base plane used to span the whole old ±500 m playable
# radius; the outer world's cells now render the ground from the core edge
# (~416 m) out to 2048 m, so the plane must not stick out past the core
# square any more (it would double-render, and z-fight, under cells 416-500
# m out). Rebuild its local transform so its footprint exactly matches
# game.world_terrain.core instead of the original 500 m square. Keeping the Y
# scale/origin untouched preserves its thin below-sea-level thickness.
func _clip_flat_plane_to_core() -> void:
	if game._terrain_flat_plane == null or game.world_terrain == null or not game.world_terrain.ok:
		return
	var c: Rect2 = game.world_terrain.core
	var half_x := c.size.x * 0.5
	var half_z := c.size.y * 0.5
	var cx := c.position.x + half_x
	var cz := c.position.y + half_z
	var t: Transform3D = game._terrain_flat_plane.transform
	var b := t.basis
	b.x = b.x.normalized() * half_x
	b.z = b.z.normalized() * half_z
	game._terrain_flat_plane.transform = Transform3D(b, Vector3(cx, t.origin.y, cz))


func _add_assets() -> void:
	for asset in game.scene_data.get("assets", []):
		if asset.get("kind") == "instancedPrefab":
			continue
		var instance := _instantiate_asset(asset)
		if instance != null:
			game.scene_root.add_child(instance)


const INSTANCE_TILE := 32.0

func _add_instance_groups() -> void:
	for group in game.scene_data.get("instanceGroups", []):
		var source_asset := _asset_by_id(str(group.get("assetId", "")))
		if source_asset.is_empty():
			continue
		# "_xf": transforms already moved onto the rugged mountain ground,
		# null where RealismMountains culled a tree off rock or the path
		var transforms: Array = group.get("_xf", group.get("transforms", [])).filter(func(t): return t != null)
		if transforms.is_empty():
			continue
		var packed := _load_packed("res://assets/" + str(source_asset.get("file", "")))
		if packed == null:
			continue
		var template := packed.instantiate()
		_restore_vertex_colors(template)
		var mesh_entries: Array = []
		for mesh_instance in template.find_children("", "MeshInstance3D", true, false):
			mesh_entries.append([mesh_instance.mesh, _relative_transform(template, mesh_instance)])
		template.free()
		# one MultiMesh per 32 m tile, not one across the whole village: each
		# tile is frustum/shadow-cascade culled and picks its own mesh LOD
		var tiles := {}
		for t in transforms:
			var tx: Transform3D = t if t is Transform3D else _transform_from_matrix(t.get("localMatrix", []))
			# W4 fix (15/11/2026): the corridor is tested against every mesh
			# part's real position - the parts sit at their own offset inside
			# the packed asset (entry[1]), and the holder under game.scene_root
			# carries the export's ~1 mm root offset while the roads are laid
			# out in world space. Testing the bare group origin let plants
			# stand in the roads (mesh_852 at -108,-85.7).
			var in_corridor := false
			for entry in mesh_entries:
				var part: Transform3D = game.scene_root.global_transform * (tx * (entry[1] as Transform3D))
				if _flora_on_corridor(part.origin.x, part.origin.z):
					in_corridor = true
					break
			if in_corridor:
				continue
			var tk := Vector2i(floori(tx.origin.x / INSTANCE_TILE), floori(tx.origin.z / INSTANCE_TILE))
			if not tiles.has(tk):
				tiles[tk] = []
			tiles[tk].append(tx)
		for entry in mesh_entries:
			for tk: Vector2i in tiles:
				var list: Array = tiles[tk]
				var multimesh := MultiMesh.new()
				multimesh.transform_format = MultiMesh.TRANSFORM_3D
				multimesh.mesh = entry[0]
				multimesh.instance_count = list.size()
				var holder := MultiMeshInstance3D.new()
				holder.name = "%s_mesh%d_%d_%d" % [str(group.get("name", "Instance")), mesh_entries.find(entry), tk.x, tk.y]
				holder.multimesh = multimesh
				game.scene_root.add_child(holder)
				var xfs: Array = [] # kept for GroundCover.gd: a MultiMesh can't be read back under the headless renderer
				for i in list.size():
					var instance_transform: Transform3D = list[i]
					multimesh.set_instance_transform(i, instance_transform * entry[1])
					xfs.append(instance_transform * entry[1])
				holder.set_meta("instance_xf", xfs)


# The export planted two village trees right in the mountain footpath's line
# (x = 20 behind the football field): a walker on the path ran into their
# trunks. Trees whose trunk stands within TRAIL_CLEAR of the trail's village
# stretch lose their collider and their drawn instances.
const TRAIL_CLEAR := 0.9
var _trail_trees: Array = []


func _is_on_road(x: float, z: float, pad := 0.6) -> bool:
	# W4 fix (15/11/2026): this used to return game.transit.on_road alone whenever
	# the game.transit existed, so nothing ever tested the VILLAGE roads and the
	# exported village flora grew straight into the lanes (Thuong: trees and
	# bamboo standing in the middle of the roads). Both are tested now.
	if game.transit != null and game.transit.has_method("on_road") and game.transit.on_road(x, z, pad):
		return true
	if x >= -48.0 - pad and x <= 2.0 + pad and z >= 18.5 - pad and z <= 26.5 + pad:
		return true
	var vnav = preload("res://game/life/npc/VillageNav.gd")
	for r_def in vnav.ROADS:
		var hw: float = float(r_def[1]) + pad
		var pts: Array = r_def[2]
		for k in pts.size() - 1:
			var a := Vector2(float(pts[k][0]), float(pts[k][1]))
			var b := Vector2(float(pts[k + 1][0]), float(pts[k + 1][1]))
			var ab := b - a
			var t := clampf((Vector2(x, z) - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			if (a + ab * t).distance_to(Vector2(x, z)) < hw:
				return true
	return false


# The corridor every piece of scatter flora must keep out of (W4 fix,
# 15/11/2026): the drawn roads - village lanes at their Nav half width, the
# game.transit roads at their own width - plus FLORA_MARGIN, and the mountain
# footpath's village stretch at TRAIL_PATH_HALF + FLORA_MARGIN. Not just the
# road centre line: half width + 1 m, or the trunks still stripe the surface.
const FLORA_MARGIN := 1.0
const TRAIL_PATH_HALF := 1.1 # the drawn footpath's half width


func _flora_on_corridor(x: float, z: float) -> bool:
	if _is_on_road(x, z, FLORA_MARGIN):
		return true
	if game.mountains == null or not game.mountains.ok:
		return false
	var tr: Array = game.mountains.trail
	for i in mini(tr.size() - 1, 40):
		var a := Vector2(tr[i].x, tr[i].z)
		var b := Vector2(tr[i + 1].x, tr[i + 1].z)
		var ab := b - a
		var t := clampf((Vector2(x, z) - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		if (a + ab * t).distance_to(Vector2(x, z)) < TRAIL_PATH_HALF + FLORA_MARGIN:
			return true
	return false


func _on_trail(x: float, z: float) -> bool:
	if game.mountains == null or not game.mountains.ok:
		return false
	var tr: Array = game.mountains.trail
	for i in mini(tr.size() - 1, 40):
		var a := Vector2(tr[i].x, tr[i].z)
		var b := Vector2(tr[i + 1].x, tr[i + 1].z)
		var ab := b - a
		var t := clampf((Vector2(x, z) - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		if (a + ab * t).distance_to(Vector2(x, z)) < TRAIL_CLEAR:
			return true
	return false


func _clear_trail_trees() -> void:
	for c: Vector2 in _trail_trees:
		preload("res://game/world/AreaClear.gd").clear(game.scene_root, [c, Vector2(0.0, 1.0), Vector2(0.9, 0.9)])


func _add_colliders() -> void:
	var collision_root := Node3D.new()
	collision_root.name = "Collision"
	game.scene_root.add_child(collision_root)
	for data in game.scene_data.get("collision", []):
		var kind := str(data.get("kind", "solid"))
		if game.mountains != null and game.mountains.ok and not game.mountains.adjust_collider(data):
			continue # its tree was culled off the rock (RealismMountains)
		if kind == "trunk":
			var cx := float(data.get("x", 0.0))
			var cz := float(data.get("z", 0.0))
			# world point for the corridor test: the collider sits under
			# game.scene_root with the export's ~1 mm root offset (W4 fix)
			var wpos: Vector3 = game.scene_root.global_transform * Vector3(cx, 0.0, cz)
			if _flora_on_corridor(wpos.x, wpos.z):
				_trail_trees.append(Vector2(cx, cz))
				continue # a village tree standing in the trail or road: taken out (_clear_trail_trees)
			game.trunk_spots.append([cx, cz])
		elif kind == "water" or kind == "canal":
			game.water_spots.append([float(data.get("x", 0.0)), float(data.get("z", 0.0))])
			continue
		elif kind == "gap":
			continue # a hole cut through the canal bank for a bridge (top 99, bottom -99), not a solid: game/life/Bridges.gd
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		var height := float(data.get("top", 0.0)) - float(data.get("bottom", 0.0))
		box.size = Vector3(float(data.get("rx", 0.5)) * 2.0, height, float(data.get("rz", 0.5)) * 2.0)
		shape.shape = box
		body.position = Vector3(float(data.get("x", 0.0)), float(data.get("bottom", 0.0)) + height * 0.5, float(data.get("z", 0.0)))
		body.add_child(shape)
		collision_root.add_child(body)


func _relative_transform(root: Node3D, node: Node3D) -> Transform3D:
	var result := Transform3D.IDENTITY
	var current := node
	while current != null and current != root:
		result = current.transform * result
		current = current.get_parent()
	return result


func _instantiate_asset(asset: Dictionary) -> Node3D:
	var packed := _load_packed("res://assets/" + str(asset.get("file", "")))
	if packed == null:
		return null
	var instance := packed.instantiate() as Node3D
	if instance != null:
		_restore_vertex_colors(instance)
	if instance == null:
		return null
	instance.name = str(asset.get("name", "Entity"))
	_apply_transform(instance, asset.get("transform", {}))
	return instance


func _load_packed(path: String) -> PackedScene:
	if game.prefab_cache.has(path):
		return game.prefab_cache[path]
	var loaded := ResourceLoader.load(path)
	if loaded is PackedScene:
		game.prefab_cache[path] = loaded
		return loaded
	push_warning("Unable to import GLB: " + path)
	return null


func _asset_by_id(id: String) -> Dictionary:
	for asset in game.scene_data.get("assets", []):
		if asset.get("id") == id:
			return asset
	return {}


func _restore_vertex_colors(root_node: Node) -> void:
	var meshes := root_node.find_children("", "MeshInstance3D", true, false)
	if root_node is MeshInstance3D:
		meshes.append(root_node)
	for mi: MeshInstance3D in meshes:
		if mi.mesh == null:
			continue
		for surface in mi.mesh.get_surface_count():
			if not (mi.mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR):
				continue
			var original := mi.get_active_material(surface) as BaseMaterial3D
			if original != null and original.vertex_color_use_as_albedo:
				continue
			var colored: BaseMaterial3D
			if original != null:
				colored = original.duplicate() as BaseMaterial3D
			else:
				colored = StandardMaterial3D.new()
			colored.vertex_color_use_as_albedo = true
			colored.vertex_color_is_srgb = true
			colored.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			mi.mesh.surface_set_material(surface, colored)
			mi.set_surface_override_material(surface, colored)


func _apply_transform(node: Node3D, transform_data: Dictionary) -> void:
	if transform_data.has("worldMatrix"):
		node.transform = _transform_from_matrix(transform_data.worldMatrix)
		return
	if transform_data.has("localMatrix"):
		node.transform = _transform_from_matrix(transform_data.localMatrix)
		return
	node.position = _vector3(transform_data.get("position", [0.0, 0.0, 0.0]))
	node.quaternion = _quaternion(transform_data.get("rotationQuaternion", [0.0, 0.0, 0.0, 1.0]))
	node.scale = _vector3(transform_data.get("scale", [1.0, 1.0, 1.0]))


func _transform_from_matrix(values: Array) -> Transform3D:
	if values.size() != 16:
		return Transform3D.IDENTITY
	return Transform3D(
		Basis(
			Vector3(float(values[0]), float(values[1]), float(values[2])),
			Vector3(float(values[4]), float(values[5]), float(values[6])),
			Vector3(float(values[8]), float(values[9]), float(values[10]))
		),
		Vector3(float(values[12]), float(values[13]), float(values[14]))
	)


func _vector3(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))


func _quaternion(values: Array) -> Quaternion:
	return Quaternion(float(values[0]), float(values[1]), float(values[2]), float(values[3]))


func _color(values: Array) -> Color:
	return Color(float(values[0]), float(values[1]), float(values[2]))


# --- Analytic ground height, ported from src/terrain.js ---

func _meadow_bump(x: float, z: float) -> float:
	var n := Vector2((x - 100.0) / 26.0, (z - 2.0) / 30.0).length()
	if n >= 1.0:
		return 0.0
	var e: float = minf(1.0, (1.0 - n) / 0.3)
	return e * (sin(x * 0.31 + 1.1) * 0.4 + cos(z * 0.27 - 0.6) * 0.45 + sin((x + z) * 0.12) * 0.5)


func _raw_terrain(x: float, z: float) -> float:
	var dx := x + 8.0
	var dz := z + 25.0
	var r := Vector2(dx, dz).length()
	var a := atan2(dz, dx)
	var h := 0.0
	var inners := [150.0, 210.0, 278.0]
	var outers := [243.0, 320.0, 395.0]
	var heights := [30.0, 48.0, 64.0]
	for ring in 3:
		var inner: float = inners[ring]
		var outer: float = outers[ring]
		if r < inner - 14.0 or r > outer + 14.0:
			continue
		var wave := 8.0 * sin(a * 3.0 + 0.8) + 5.0 * sin(a * 7.0 + ring)
		var t := clampf((r - inner) / (outer - inner), 0.0, 1.0)
		for k in 5:
			t = clampf((r - inner - wave * sin(t * PI)) / (outer - inner), 0.0, 1.0)
		var v: float = pow(sin(t * PI), 1.45) * (heights[ring] + 10.0 * sin(a * 5.0 + ring * 0.8) + 6.0 * sin(a * 9.0 + 1.4) + 3.4 * sin(a * 17.0))
		if ring == 0 and z > -214.0 and z < -159.0:
			v *= 1.0 - exp(-pow((x - 43.0) / 8.0, 2.0))
		h = maxf(h, v - 0.15)
	return h + _meadow_bump(x, z)


func _terrain_height(x: float, z: float) -> float:
	if x > 16.2 and x < 21.1 and absf(z - 43.0) < 1.7:
		return 0.8
	if Vector2(x - 10.0, z + 101.0).length() < 5.0:
		return 0.58
	if game.mountains != null and game.mountains.in_zone(x, z):
		return maxf(game.mountains.height(x, z), 0.0)
	if game.world_terrain != null and game.world_terrain.covers(x, z):
		return game.world_terrain.height(x, z)
	return _raw_terrain(x, z)


func _floor_height(x: float, z: float) -> float:
	return 0.16 if (x > -44.0 and x < 4.0 and z > -101.0 and z < -55.0) else 0.0


# Dinh thự hoang's floors, landings and stair ramps (game/life/Manor.gd):
# the same surfaces as its colliders.
func _manor_ground(x: float, z: float, ref_y: float) -> float:
	return game.ManorScript.ground(x, z, ref_y)


func _ground_height(x: float, z: float, ref_y: float = 0.0) -> float:
	var cave_floor: float = game._cave_ground(x, z, ref_y) # inside Hang Dơi (wave 4 Task 4)
	if cave_floor > -INF:
		return cave_floor
	var arch: float = game.BridgesScript.arch_ground(x, z) # the arched footbridge and its approach ramps (game/life/Bridges.gd)
	if arch > -INF:
		return maxf(arch, _terrain_height(x, z))
	if x > 4.75 and x < 9.25 and z > -24.15 and z < -21.85:
		return 0.41
	var h := maxf(_terrain_height(x, z), maxf(_floor_height(x, z), _manor_ground(x, z, ref_y)))
	if game.home_floor_y > 0.0 and game.home_floor.has_point(Vector2(x, z)):
		return maxf(h, game.home_floor_y)
	return h


# Where a wandering animal's feet go: the mountain ground under it
# (RealismMountains), else the level it was placed at in the valley.
func _animal_ground(x: float, z: float, base_y: float) -> float:
	if game.mountains != null and game.mountains.in_zone(x, z):
		return maxf(game.mountains.height(x, z), 0.0)
	if game.world_terrain != null and game.world_terrain.covers(x, z):
		return maxf(game.world_terrain.height(x, z), 0.0)
	return base_y


# --- Procedural foliage ---
# The exporter strips round "blob" crowns from the GLBs and records their
# bounding boxes in foliage.json. Each crown is regrown from alpha-cut leaf
# cards (a 2x2 atlas of photographic-style leaf clusters) scattered through
# the crown volume with outward normals, per-card tint and depth AO.
# The card geometry itself is game/FoliageCards.gd (also used by
# FootballField and CaveJungle); _enhance_trees owns the live state here.

func _enhance_trees() -> void:
	game.foliage_data = FoliageCards.read()
	if game.foliage_data.is_empty():
		return
	game.foliage_material = FoliageCards.shader_material()
	var foliage_root := Node3D.new()
	foliage_root.name = "Tán cây"
	game.scene_root.add_child(foliage_root)
	var crown_boxes: Array = []
	# Instanced batches: one leaf geometry per source file, instanced by the
	# group's transforms split into near/far bands like the original.
	var instanced: Dictionary = game.foliage_data.get("instanced", {})
	for group in game.scene_data.get("instanceGroups", []):
		var source_asset := _asset_by_id(str(group.get("assetId", "")))
		var parts: Array = instanced.get(str(source_asset.get("file", "")), [])
		if parts.is_empty():
			continue
		var bands: Array = [[], []]
		for t in group.get("_xf", group.get("transforms", [])):
			if t == null:
				continue
			var tr: Transform3D = t if t is Transform3D else _transform_from_matrix(t.get("localMatrix", []))
			if _flora_on_corridor((game.scene_root.global_transform * tr).origin.x, (game.scene_root.global_transform * tr).origin.z):
				continue
			bands[0 if Vector2(tr.origin.x + 8.0, tr.origin.z + 25.0).length() < 145.0 else 1].append(tr)
			for part in parts:
				crown_boxes.append(FoliageCards.xform_box(tr, _vector3(part.get("c", [0, 0, 0])), _vector3(part.get("h", [0, 0, 0]))))
		for band in 2:
			if bands[band].is_empty():
				continue
			var g := FoliageCards.geo_new()
			var pi := 0
			var largest_scale := 1.0
			for placement: Transform3D in bands[band]:
				var scale_value := placement.basis.get_scale().abs()
				largest_scale = maxf(largest_scale, maxf(scale_value.x, maxf(scale_value.y, scale_value.z)))
			for part in parts:
				var unit: bool = Vector3(part.h[0], part.h[1], part.h[2]).length() > 1.5 and largest_scale > 1.5
				FoliageCards.grow(g, {"x": part.c[0], "y": part.c[1], "z": part.c[2], "sx": part.h[0], "sy": part.h[1], "sz": part.h[2]}, float(pi + 7), 0.8 if band == 0 else 0.6, 1.0 / largest_scale, unit)
				pi += 1
			var mesh := FoliageCards.build_leaf_mesh(g)
			if mesh == null:
				continue
			# tiled like the instance groups (culling per tile, not per village)
			var ftiles := {}
			for placement: Transform3D in bands[band]:
				var fk := Vector2i(floori(placement.origin.x / 48.0), floori(placement.origin.z / 48.0))
				if not ftiles.has(fk):
					ftiles[fk] = []
				ftiles[fk].append(placement)
			for fk: Vector2i in ftiles:
				var flist: Array = ftiles[fk]
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = mesh
				mm.instance_count = flist.size()
				for i in flist.size():
					mm.set_instance_transform(i, flist[i])
				var holder := MultiMeshInstance3D.new()
				holder.name = "Foliage %s %s %d_%d" % [source_asset.get("file", ""), "near" if band == 0 else "far", fk.x, fk.y]
				holder.multimesh = mm
				holder.material_override = game.foliage_material
				holder.set_instance_shader_parameter("palette_mode", 1) # one colour per placed tree
				if band == 1:
					holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				foliage_root.add_child(holder)
	# Placed-asset crowns: world-space leaf geometry grouped into 24 m tiles.
	var tiles := {}
	var bi := 0
	for arr in game.foliage_data.get("boxes", []):
		if _flora_on_corridor(arr[0], arr[2]):
			continue
		crown_boxes.append({"center": Vector3(arr[0], arr[1], arr[2]), "half": Vector3(arr[3], arr[4], arr[5])})
		var key := Vector2i(int(floor(arr[0] / 24.0)), int(floor(arr[2] / 24.0)))
		if not tiles.has(key):
			tiles[key] = FoliageCards.geo_new()
		FoliageCards.grow(tiles[key], {"x": arr[0], "y": arr[1], "z": arr[2], "sx": arr[3], "sy": arr[4], "sz": arr[5]}, FoliageCards.hash2(arr[0], arr[2]) * 100.0 + float(bi))
		bi += 1
	for key in tiles:
		var tile_mesh := FoliageCards.build_leaf_mesh(tiles[key])
		if tile_mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Leaf branches %d,%d" % [key.x, key.y]
		mi.mesh = tile_mesh
		mi.material_override = game.foliage_material
		foliage_root.add_child(mi)
	# Live trees (climbable / fruit-bearing), ported from enhanceTrees.
	for cb in crown_boxes:
		var center: Vector3 = cb.center
		var half: Vector3 = cb.half
		if center.y < 2.0 and half.y < 0.65:
			continue
		if Vector2(center.x + 8.0, center.z + 25.0).length() > 145.0:
			continue
		var dup := false
		for tree in game.live_trees:
			if Vector2(tree.x - center.x, tree.z - center.z).length() < 2.6:
				dup = true
				break
		if dup:
			continue
		var tx := center.x
		var tz := center.z
		var nearest := 3.5
		for spot in game.trunk_spots:
			var d := Vector2(spot[0] - center.x, spot[1] - center.z).length()
			if d < nearest:
				nearest = d
				tx = spot[0]
				tz = spot[1]
		for tree in game.live_trees:
			if Vector2(tree.x - tx, tree.z - tz).length() < 1.4:
				dup = true
				break
		if dup:
			continue
		var ground := maxf(0.0, _ground_height(tx, tz))
		if center.y < ground + 2.0:
			continue
		game.live_trees.append({"x": tx, "z": tz, "ground": ground, "crownY": center.y, "scale": 1.0,
			"kind": "fruit" if FoliageCards.hash2(center.x, center.z) < 0.2 else "shade", "climbable": true,
			"radius": maxf(0.6, half.x), "fruits": [], "cool": -1.0})
	# These original bamboo refuges belong to the bee activity, not harvest trees.
	for spot in [[-2.6, -24.0], [3.5, -23.0]]:
		var ground := maxf(0.0, _ground_height(spot[0], spot[1]))
		game.live_trees = game.live_trees.filter(func(t): return Vector2(t.x - spot[0], t.z - spot[1]).length() > 1.4)
		game.live_trees.append({"x": spot[0], "z": spot[1], "ground": ground, "crownY": ground + 3.5, "scale": 1.0,
			"kind": "bamboo", "climbable": false, "fruits": [], "radius": 1.1, "hide": true, "cool": -1.0})
	# Pickable fruit on the fruit trees.
	var fruit_mesh := SphereMesh.new()
	fruit_mesh.radius = 0.09
	fruit_mesh.height = 0.18
	var fruit_mat: Material = game._lit_material("#b89a3b")
	for tree in game.live_trees.filter(func(t): return t.kind == "fruit").slice(0, 24):
		for i in 3:
			var a := float(i) * 2.4
			var e := MeshInstance3D.new()
			e.name = "Trái cây"
			e.mesh = fruit_mesh
			e.material_override = fruit_mat
			e.position = Vector3(tree.x + cos(a) * 0.65, tree.crownY - 0.35, tree.z + sin(a) * 0.65)
			e.scale = Vector3(0.8, 1.4, 0.8)
			foliage_root.add_child(e)
			game.pick_fruits.append({"node": e, "tree": tree, "taken": false, "baseY": tree.crownY - 0.35, "home": e.position})
			tree.fruits.append(e.position)
