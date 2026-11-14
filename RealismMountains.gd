extends RefCounted
# Rugged, walkable mountains (replaces the three smooth MountainRing meshes).
#
# tools/gen_mountains.py bakes a 1 m heightfield from the original rings
# (SceneRebuilder._raw_terrain) with ridged relief, gullies, cliff bands,
# rock outcrops, a talus-limited (walkable) surface and a worn footpath, plus
# surface masks and a vegetation scatter. Everything here reads that one
# grid:
#  * the visual terrain: flat chunk grids lifted by realism_mountain.gdshader
#    (LOD 1/2/4 m, skirts at the seams),
#  * the colliders: one HeightMapShape3D per chunk on the same samples and
#    the same triangle split (see height()),
#  * SceneRebuilder._ground_height() -> height(), so the player, animals,
#    grass and every placed tree, rock and plant sit on the drawn surface.
#
# The old rings were a coarse chord mesh of the analytic surface (trees on
# the analytic surface floated up to ~0.9 m above it on convex ground) whose
# collision faces pointed down (nothing could stand on them); both go away.

const DIR := "res://assets/mountains/"
const CHUNK := 64
const ZONE_R := 118.0 # inside this radius the valley keeps its own ground
const TERRAIN_LAYER := 1 << 9 # physics layer 10: mountain ground only (raycasts)
const SINK := 0.35 # trunks go this far below the lowest ground under them
const FoliageCards = preload("res://game/FoliageCards.gd")

var game
var ok := false
var n := 0
var x0 := 0.0
var z0 := 0.0
var heights := PackedFloat32Array()
var mask_img: Image
var meta := {}
var trail: Array = [] # Vector3 samples every 2 m, village edge -> summits
var summits: Array = [] # Vector3
var goals: Array = []
var root: Node3D
var material: ShaderMaterial
var tree_cull := 0
var tree_kept := 0


func _init(owner) -> void:
	game = owner


func load_data() -> bool:
	var mf := FileAccess.open(DIR + "meta.json", FileAccess.READ)
	if mf == null:
		push_warning("Mountain heightfield missing: run tools/gen_mountains.py")
		return false
	meta = JSON.parse_string(mf.get_as_text())
	n = int(meta.n)
	x0 = float(meta.x0)
	z0 = float(meta.z0)
	heights = FileAccess.get_file_as_bytes(DIR + "height.bin").to_float32_array()
	var mask_bytes := FileAccess.get_file_as_bytes(DIR + "mask.bin")
	if heights.size() != n * n or mask_bytes.size() != n * n * 4:
		push_warning("Mountain data has the wrong size")
		return false
	mask_img = Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, mask_bytes)
	for p in meta.get("trail", []):
		trail.append(Vector3(p[0], p[1], p[2]))
	for s in meta.get("summits", []):
		summits.append(Vector3(s[0], s[1], s[2]))
	for g in meta.get("goals", []):
		goals.append(Vector3(g[0], g[1], g[2]))
	ok = true
	return true


func in_zone(x: float, z: float) -> bool:
	if not ok:
		return false
	var fx := x - x0
	var fz := z - z0
	if fx < 0.0 or fz < 0.0 or fx > float(n - 1) or fz > float(n - 1):
		return false
	return Vector2(x + 8.0, z + 25.0).length() >= ZONE_R


# Exact surface of the drawn mesh and the HeightMapShape3D: each 1 m cell is
# split along its (1,0)-(0,1) diagonal, like Godot's heightmap shape.
func height(x: float, z: float) -> float:
	var fx := clampf(x - x0, 0.0, float(n - 1) - 0.0001)
	var fz := clampf(z - z0, 0.0, float(n - 1) - 0.0001)
	var ix := int(fx)
	var iz := int(fz)
	var u := fx - float(ix)
	var v := fz - float(iz)
	var i := iz * n + ix
	var h00 := heights[i]
	var h10 := heights[i + 1]
	var h01 := heights[i + n]
	if u + v <= 1.0:
		return h00 + (h10 - h00) * u + (h01 - h00) * v
	var h11 := heights[i + n + 1]
	return h11 + (h01 - h11) * (1.0 - u) + (h10 - h11) * (1.0 - v)


# Lowest surface point under a footprint of the given radius.
func ground_min(x: float, z: float, radius: float) -> float:
	var y := height(x, z)
	for k in 6:
		var a := float(k) * TAU / 6.0
		y = minf(y, height(x + cos(a) * radius, z + sin(a) * radius))
	return y


func mask_at(x: float, z: float) -> Color:
	var ix := clampi(int(round(x - x0)), 0, n - 1)
	var iz := clampi(int(round(z - z0)), 0, n - 1)
	return mask_img.get_pixel(ix, iz)


func slope_at(x: float, z: float) -> float:
	var gx := height(x + 0.7, z) - height(x - 0.7, z)
	var gz := height(x, z + 0.7) - height(x, z - 0.7)
	return Vector2(gx, gz).length() / 1.4


# Lawn grass (RealismGrass) on gentle, grassy mountain ground.
func grass_at(x: float, z: float) -> bool:
	var m := mask_at(x, z)
	return m.r < 0.3 and m.a < 0.25 and m.g < 0.55


# ------------------------------------------------------------ build

func build(parent: Node3D, realism) -> void:
	if not ok:
		return
	root = Node3D.new()
	root.name = "Mountains"
	parent.add_child(root)
	material = ShaderMaterial.new()
	material.shader = load("res://shaders/realism_mountain.gdshader")
	var himg := Image.create_from_data(n, n, false, Image.FORMAT_RF, heights.to_byte_array())
	var nimg := Image.create_from_data(n, n, false, Image.FORMAT_RGB8, FileAccess.get_file_as_bytes(DIR + "normal.bin"))
	material.set_shader_parameter("height_tex", ImageTexture.create_from_image(himg))
	material.set_shader_parameter("normal_tex", ImageTexture.create_from_image(nimg))
	material.set_shader_parameter("mask_tex", ImageTexture.create_from_image(mask_img))
	material.set_shader_parameter("grid_origin", Vector2(x0, z0))
	material.set_shader_parameter("grid_n", float(n))
	if realism != null:
		material.set_shader_parameter("albedo_layers", realism.albedo_layers)
		material.set_shader_parameter("pack_layers", realism.pack_layers)
		material.set_shader_parameter("noise_tex", realism.noise_tex)
		for pair in [["luma_grass", 0], ["luma_dirt", 1], ["luma_mud", 10], ["luma_hedge", 13]]:
			material.set_shader_parameter(pair[0], realism.layer_luma[pair[1]])
	var lods := [_grid_mesh(1), _grid_mesh(2), _grid_mesh(4)]
	var ranges := [[0.0, 240.0], [230.0, 520.0], [510.0, 0.0]]
	var chunks: Array = meta.chunks
	var per_side := (n - 1) / CHUNK
	var ground := Node3D.new()
	ground.name = "Mountain ground"
	root.add_child(ground)
	var bodies := Node3D.new()
	bodies.name = "Mountain collision"
	root.add_child(bodies)
	for cz in per_side:
		for cx in per_side:
			var mm: Array = chunks[cz * per_side + cx]
			if float(mm[1]) <= 0.0:
				continue # all valley floor
			var origin := Vector3(x0 + float(cx * CHUNK), 0.0, z0 + float(cz * CHUNK))
			var aabb := AABB(Vector3(0.0, float(mm[0]) - 5.0, 0.0), Vector3(CHUNK, float(mm[1]) - float(mm[0]) + 6.0, CHUNK))
			for l in 3:
				var mi := MeshInstance3D.new()
				mi.name = "Chunk %d,%d L%d" % [cx, cz, l]
				mi.mesh = lods[l]
				mi.material_override = material
				mi.position = origin
				mi.custom_aabb = aabb
				mi.visibility_range_begin = ranges[l][0]
				mi.visibility_range_end = ranges[l][1]
				if l == 2:
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				ground.add_child(mi)
			var body := StaticBody3D.new()
			body.name = "Mountain body %d,%d" % [cx, cz]
			body.collision_layer = 1 | TERRAIN_LAYER
			var cs := CollisionShape3D.new()
			var hm := HeightMapShape3D.new()
			hm.map_width = CHUNK + 1
			hm.map_depth = CHUNK + 1
			var data := PackedFloat32Array()
			for r in CHUNK + 1:
				var start := (cz * CHUNK + r) * n + cx * CHUNK
				data.append_array(heights.slice(start, start + CHUNK + 1))
			hm.map_data = data
			cs.shape = hm
			cs.position = origin + Vector3(CHUNK * 0.5, 0.0, CHUNK * 0.5)
			body.add_child(cs)
			bodies.add_child(body)


# A flat CHUNK x CHUNK grid at `step` m with a skirt hanging from its rim
# (UV.y = 1 marks skirt vertices; the shader drops them). Triangles follow the
# HeightMapShape3D split and Godot's clockwise front faces.
func _grid_mesh(step: int) -> ArrayMesh:
	var cells := CHUNK / step
	var row := cells + 1
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in row:
		for i in row:
			pos.append(Vector3(i * step, 0.0, j * step))
			uv.append(Vector2(0.0, 0.0))
	for j in cells:
		for i in cells:
			var a := j * row + i
			idx.append_array([a, a + 1, a + row, a + 1, a + row + 1, a + row])
	# skirts: walk the rim, duplicating each rim vertex as a dropped one
	var rim: Array[int] = []
	for i in row: rim.append(i)
	for j in range(1, row): rim.append(j * row + cells)
	for i in range(cells - 1, -1, -1): rim.append(cells * row + i)
	for j in range(cells - 1, 0, -1): rim.append(j * row)
	var first := pos.size()
	for k in rim.size():
		pos.append(pos[rim[k]])
		uv.append(Vector2(0.0, 1.0))
	for k in rim.size():
		var k2 := (k + 1) % rim.size()
		var a := rim[k]
		var b := rim[k2]
		var da := first + k
		var db := first + k2
		idx.append_array([a, db, b, a, da, db, a, b, db, a, db, da]) # both sides
	var nrm := PackedVector3Array()
	nrm.resize(pos.size())
	nrm.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# ------------------------------------------------------------ the scene's
# own mountain trees, rocks and tufts (scene.json instanceGroups) were laid
# out on the analytic rings: move each onto the new ground, cull the ones
# that now stand on bare rock, cliffs or the footpath, and stretch every
# trunk down so its base is SINK below the lowest ground around it.

var _trunk_hash := {} # Vector2i(4 m cell) -> [[x, z, delta, culled, bottom_y]]


func _in_zone_xf(t: Transform3D) -> bool:
	return in_zone(t.origin.x, t.origin.z)


func _group_aabb(group: Dictionary) -> AABB:
	var asset: Dictionary = game._asset_by_id(str(group.get("assetId", "")))
	var packed: PackedScene = game._load_packed("res://assets/" + str(asset.get("file", "")))
	if packed == null:
		return AABB()
	var template := packed.instantiate()
	var box := AABB()
	var first := true
	for mi in template.find_children("", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var b: AABB = game._relative_transform(template, mi) * mi.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	template.free()
	return box


func _nearest_trunk(x: float, z: float, reach: float) -> Array:
	var best: Array = []
	var best_d := reach
	var c := Vector2i(floori(x / 4.0), floori(z / 4.0))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for rec in _trunk_hash.get(c + Vector2i(dx, dz), []):
				var d := Vector2(rec[0] - x, rec[1] - z).length()
				if d < best_d:
					best_d = d
					best = rec
	return best


func _bad_tree_ground(x: float, z: float) -> bool:
	var m := mask_at(x, z)
	return m.r > 0.45 or m.a > 0.3 or slope_at(x, z) > 0.95


func _ground_new(x: float, z: float) -> float:
	return maxf(height(x, z), 0.0)


# Fills group["_xf"] (Array of Transform3D, null = culled) for every group.
func adjust_groups(groups: Array, foliage: Dictionary) -> void:
	var instanced: Dictionary = foliage.get("instanced", {})
	var others: Array = []
	for group in groups:
		var xf: Array = []
		var any := false
		for t in group.get("transforms", []):
			var tr: Transform3D = game._transform_from_matrix(t.get("localMatrix", []))
			xf.append(tr)
			any = any or (ok and _in_zone_xf(tr))
		group["_xf"] = xf
		if not any:
			continue
		var box := _group_aabb(group)
		var s0: Vector3 = xf[0].basis.get_scale().abs()
		var world := box.size * s0
		var file := str(game._asset_by_id(str(group.get("assetId", ""))).get("file", ""))
		if world.y > 3.0 and world.y > 4.0 * maxf(world.x, world.z):
			_adjust_trunks(xf, box)
		else:
			others.append([group, box, instanced.has(file)])
	for entry in others:
		_adjust_others(entry[0]["_xf"], entry[1], entry[2])
	print("MOUNTAINS trees: %d kept on the new ground, %d culled off rock, cliffs and the path" % [tree_kept, tree_cull])


func _adjust_trunks(xf: Array, box: AABB) -> void:
	for i in xf.size():
		var t: Transform3D = xf[i]
		var o := t.origin
		if not in_zone(o.x, o.z):
			continue
		var delta: float = _ground_new(o.x, o.z) - game._raw_terrain(o.x, o.z)
		var key := Vector2i(floori(o.x / 4.0), floori(o.z / 4.0))
		if not _trunk_hash.has(key):
			_trunk_hash[key] = []
		if _bad_tree_ground(o.x, o.z):
			_trunk_hash[key].append([o.x, o.z, delta, true, 0.0])
			xf[i] = null
			tree_cull += 1
			continue
		t.origin.y += delta
		var top := (t * Vector3(0.0, box.end.y, 0.0)).y
		var bottom := (t * Vector3(0.0, box.position.y, 0.0)).y
		var radius := maxf(0.4, box.size.x * 0.5 * t.basis.get_scale().x)
		var target := maxf(ground_min(o.x, o.z, radius), 0.0) - SINK
		if bottom > target and top - bottom > 0.01:
			var k := (top - target) / (top - bottom)
			t.basis.y *= k
			t.origin.y = top - t.basis.y.y * box.end.y
			bottom = target
		xf[i] = t
		_trunk_hash[key].append([o.x, o.z, delta, false, bottom])
		tree_kept += 1


func _adjust_others(xf: Array, box: AABB, crown: bool) -> void:
	for i in xf.size():
		var t = xf[i]
		if t == null:
			continue
		var o: Vector3 = t.origin
		if not in_zone(o.x, o.z):
			continue
		var rec := _nearest_trunk(o.x, o.z, 2.6 if crown else 1.2)
		var delta: float
		if not rec.is_empty():
			if rec[3]:
				xf[i] = null
				continue
			delta = rec[2]
		else:
			if crown and _bad_tree_ground(o.x, o.z):
				xf[i] = null
				continue
			if mask_at(o.x, o.z).a > 0.35: # nothing lies on the footpath
				xf[i] = null
				continue
			delta = _ground_new(o.x, o.z) - game._raw_terrain(o.x, o.z)
		t.origin.y += delta
		if not crown and rec.is_empty():
			# stones and tufts: no gap under them
			var bottom: float = (t * Vector3(0.0, box.position.y, 0.0)).y
			var reach := maxf(0.2, maxf(box.size.x, box.size.z) * 0.5 * t.basis.get_scale().x)
			var ground := maxf(ground_min(o.x, o.z, reach), 0.0) - 0.06
			if bottom > ground:
				t.origin.y -= bottom - ground
		xf[i] = t


# Scene collision entries (trunk boxes) follow their trees.
func adjust_collider(data: Dictionary) -> bool:
	var x := float(data.get("x", 0.0))
	var z := float(data.get("z", 0.0))
	if not in_zone(x, z):
		return true
	var kind := str(data.get("kind", "solid"))
	if kind == "water" or kind == "canal":
		return true
	var rec := _nearest_trunk(x, z, 0.8) if kind == "trunk" else []
	var delta: float = _ground_new(x, z) - game._raw_terrain(x, z)
	if not rec.is_empty():
		if rec[3]:
			return false
		delta = rec[2]
	data["top"] = float(data.get("top", 0.0)) + delta
	data["bottom"] = float(data.get("bottom", 0.0)) + delta
	if not rec.is_empty():
		data["bottom"] = minf(float(data.bottom), float(rec[4]))
	return true



# ------------------------------------------------------------ vegetation
# The baked scatter (tools/gen_mountains.py: density by rock / dirt / lush
# masks, slope and altitude) as MultiMeshes in 128 m tiles. Every instance
# is placed on height() - trees and rocks sunk below the lowest ground under
# their footprint - so nothing floats. Small plants fade out with distance
# and cast no shadows; trees and big boulders get simple colliders.

const Geo = preload("res://RealismGeo.gd")
const TILE := 128.0
enum { K_BOULDER, K_STONE, K_SHRUB, K_FERN, K_TUFT, K_PINE, K_BAMBOO, K_CANOPY }
const KIND_NAMES := ["boulder", "stone", "shrub", "fern", "tuft", "pine", "bamboo", "canopy"]
# per kind: visibility end (m, 0 = always) and whether it casts shadows
const KIND_RANGE := [650.0, 140.0, 300.0, 130.0, 120.0, 0.0, 700.0, 0.0]
const KIND_SHADOW := [true, false, true, false, false, true, true, true]

var tree_bases: Array = [] # [Vector3 base, footprint radius] of the new trees (VerifyGame)
var _rng := RandomNumberGenerator.new()


func build_vegetation(parent: Node3D) -> void:
	if not ok:
		return
	var raw := FileAccess.get_file_as_bytes(DIR + "scatter.bin").to_float32_array()
	var realism = game.realism
	var leaf_mat: Material = game.foliage_material if game.foliage_material != null else FoliageCards.shader_material()
	var bark: Material = realism._bark(Color(0.42, 0.33, 0.25)) if realism != null else StandardMaterial3D.new()
	var rock_tan: Material = _rock_material(realism, Color(0.6, 0.52, 0.4))
	var rock_grey: Material = _rock_material(realism, Color(0.5, 0.49, 0.45))
	# per kind: variants of [mesh, material override or null (mesh carries its own)]
	var variants := {
		K_BOULDER: [[_boulder_mesh(3, 0.55), rock_tan], [_boulder_mesh(7, 0.7), rock_grey], [_boulder_mesh(11, 0.45), rock_tan]],
		K_STONE: [[_boulder_mesh(17, 0.6), rock_grey], [_boulder_mesh(19, 0.5), rock_tan]],
		K_SHRUB: [[_shrub_mesh(5.0), leaf_mat], [_shrub_mesh(9.0), leaf_mat], [_shrub_mesh(13.0), leaf_mat]],
		K_FERN: [[_fern_mesh(21), _plant_material(realism, Color(0.26, 0.42, 0.12), 0.7)], [_fern_mesh(23), _plant_material(realism, Color(0.3, 0.46, 0.14), 0.6)]],
		K_TUFT: [[_tuft_mesh(31), _plant_material(realism, Color(0.4, 0.5, 0.18), 0.8)], [_tuft_mesh(37), _plant_material(realism, Color(0.5, 0.52, 0.22), 0.7)]],
		K_PINE: [[_pine_mesh(41, bark, leaf_mat, 11.0), null], [_pine_mesh(43, bark, leaf_mat, 8.5), null], [_pine_mesh(47, bark, leaf_mat, 13.5), null]],
		K_BAMBOO: [[_bamboo_mesh(51, realism, leaf_mat), null], [_bamboo_mesh(53, realism, leaf_mat), null]],
		K_CANOPY: [[_canopy_mesh(61, bark, leaf_mat, 7.0, 3.4), null], [_canopy_mesh(67, bark, leaf_mat, 9.5, 4.2), null], [_canopy_mesh(71, bark, leaf_mat, 5.5, 2.8), null]],
	}
	_rng.seed = 1991
	var buckets := {} # "kind|variant|tx|tz" -> [kind, variant, Array[Transform3D]]
	var colliders := {} # tile -> Array of [shape, Transform3D]
	var count := raw.size() / 6
	for r in count:
		var kind := int(raw[r * 6])
		var x := raw[r * 6 + 1]
		var z := raw[r * 6 + 2]
		var yaw := raw[r * 6 + 3]
		var sc := raw[r * 6 + 4]
		var tint := raw[r * 6 + 5]
		if not in_zone(x, z):
			continue
		var var_list: Array = variants[kind]
		var vi := int(tint * 7919.0) % var_list.size()
		var basis := Basis(Vector3.UP, yaw)
		var y := height(x, z)
		var tile := Vector2i(floori(x / TILE), floori(z / TILE))
		match kind:
			K_BOULDER, K_STONE:
				# half buried, tilted into the slope
				basis = Basis.from_euler(Vector3(_rng.randf_range(-0.25, 0.25), yaw, _rng.randf_range(-0.25, 0.25))).scaled(Vector3(sc, sc * _rng.randf_range(0.6, 0.95), sc * _rng.randf_range(0.8, 1.1)))
				y = ground_min(x, z, sc * 0.45) - sc * 0.12
				if kind == K_BOULDER and sc > 1.2:
					var sh := SphereShape3D.new()
					sh.radius = sc * 0.42
					_add_collider(colliders, tile, sh, Transform3D(Basis(), Vector3(x, y + sc * 0.2, z)))
			K_PINE, K_CANOPY, K_BAMBOO:
				basis = basis.scaled(Vector3(sc, sc * _rng.randf_range(0.9, 1.1), sc))
				var radius := (0.35 if kind != K_BAMBOO else 0.7) * sc
				y = ground_min(x, z, radius) - SINK
				tree_bases.append([Vector3(x, y, z), radius])
				var cyl := CylinderShape3D.new()
				cyl.radius = (0.22 if kind != K_BAMBOO else 0.5) * sc
				cyl.height = 4.0
				_add_collider(colliders, tile, cyl, Transform3D(Basis(), Vector3(x, height(x, z) + 1.6, z)))
			_:
				basis = basis.scaled(Vector3(sc, sc, sc))
				y = ground_min(x, z, 0.3 * sc) - 0.06
		var key := "%d|%d|%d|%d" % [kind, vi, tile.x, tile.y]
		if not buckets.has(key):
			buckets[key] = [kind, vi, tile, []]
		buckets[key][3].append(Transform3D(basis, Vector3(x, y, z)))
	var veg := Node3D.new()
	veg.name = "Mountain vegetation"
	root.add_child(veg)
	var total := 0
	for key in buckets:
		var b: Array = buckets[key]
		var list: Array = b[3]
		var pair: Array = variants[b[0]][b[1]]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = pair[0]
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var holder := MultiMeshInstance3D.new()
		holder.name = "Mountain %s %d tile %d,%d" % [KIND_NAMES[b[0]], b[1], b[2].x, b[2].y]
		holder.multimesh = mm
		if pair[1] != null:
			holder.material_override = pair[1]
		# broadleaf crowns take a colour each (foliage_palette); pines, bamboo and shrubs stay green
		if b[0] in [K_CANOPY, K_PINE, K_BAMBOO, K_SHRUB]:
			holder.set_instance_shader_parameter("palette_mode", 1 if b[0] == K_CANOPY else 2)
		if KIND_RANGE[b[0]] > 0.0:
			holder.visibility_range_end = KIND_RANGE[b[0]]
			holder.visibility_range_end_margin = 12.0
			holder.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if not KIND_SHADOW[b[0]]:
			holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		veg.add_child(holder)
		total += list.size()
	for tile in colliders:
		var body := StaticBody3D.new()
		body.name = "Mountain obstacles %d,%d" % [tile.x, tile.y]
		for item in colliders[tile]:
			var cs := CollisionShape3D.new()
			cs.shape = item[0]
			cs.transform = item[1]
			body.add_child(cs)
		veg.add_child(body)
	print("MOUNTAINS vegetation: %d instances in %d batches, %d new trees" % [total, buckets.size(), tree_bases.size()])


func _add_collider(colliders: Dictionary, tile: Vector2i, shape: Shape3D, xf: Transform3D) -> void:
	if not colliders.has(tile):
		colliders[tile] = []
	colliders[tile].append([shape, xf])


func _rock_material(realism, colour: Color) -> Material:
	if realism == null:
		return StandardMaterial3D.new()
	return realism._surface({"base": colour, "top": realism.HEDGE, "side": realism.ROCK, "tint_top": 0.45, "tint_side": 0.55, "top_start": 0.72, "top_end": 0.93, "normal": 2.0, "tile": 3.0, "macro": 0.35})


func _plant_material(realism, colour: Color, height_m: float) -> Material:
	var pm := ShaderMaterial.new()
	pm.shader = load("res://shaders/realism_plant.gdshader")
	if realism != null:
		pm.set_shader_parameter("noise_tex", realism.noise_tex)
	pm.set_shader_parameter("base_color", colour)
	pm.set_shader_parameter("plant_height", height_m)
	pm.set_shader_parameter("plant_base", 0.0)
	pm.set_shader_parameter("wind_strength", 0.1)
	return pm


# Unit boulder: a sphere pushed out by layered noise, flat-shaded facets
# like fractured stone (as RealismWaterfall roughens the fall's boulders),
# its base flattened so it beds into the ground.
func _boulder_mesh(seed: int, rough: float) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 14
	sphere.rings = 9
	var arr := sphere.get_mesh_arrays()
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 1.4
	noise.fractal_octaves = 3
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for v in verts.size():
		var p := verts[v]
		var d := noise.get_noise_3dv(p * 2.0) * 0.32 * rough + noise.get_noise_3dv(p * 6.0) * 0.08
		p += p.normalized() * d
		if p.y < -0.18:
			p.y = -0.18 + (p.y + 0.18) * 0.25
		verts[v] = p
	arr[Mesh.ARRAY_VERTEX] = verts
	var st := SurfaceTool.new()
	st.create_from_arrays(arr)
	st.deindex()
	var flat := st.commit_to_arrays()
	flat[Mesh.ARRAY_NORMAL] = null
	flat[Mesh.ARRAY_TANGENT] = null
	var out := SurfaceTool.new()
	out.create_from_arrays(flat)
	out.generate_normals()
	return out.commit()


func _shrub_mesh(seed: float) -> ArrayMesh:
	var g: Dictionary = FoliageCards.geo_new()
	FoliageCards.grow(g, {"x": 0.0, "y": 0.5, "z": 0.0, "sx": 0.85, "sy": 0.55, "sz": 0.8}, seed, 1.2)
	FoliageCards.grow(g, {"x": 0.35, "y": 0.35, "z": -0.25, "sx": 0.55, "sy": 0.4, "sz": 0.5}, seed + 3.0, 1.2)
	return FoliageCards.build_leaf_mesh(g)


func _arrays(pos: PackedVector3Array, nrm: PackedVector3Array, idx: PackedInt32Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# Fern: arching fronds of paired leaflets around a crown.
func _fern_mesh(seed: int) -> ArrayMesh:
	_rng.seed = seed
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var idx := PackedInt32Array()
	var fronds := 9
	for f in fronds:
		var a := TAU * float(f) / fronds + _rng.randf_range(-0.25, 0.25)
		var dir := Vector3(cos(a), 0.0, sin(a))
		var side := dir.cross(Vector3.UP).normalized()
		var length := _rng.randf_range(0.6, 0.95)
		var lift := _rng.randf_range(0.55, 0.9)
		var segs := 9
		var prev := Vector3(0.0, 0.03, 0.0)
		for sgi in segs:
			var t := float(sgi + 1) / segs
			# arch: rises, then droops toward the tip
			var p := dir * length * t + Vector3(0.0, lift * sin(t * PI * 0.8) * (1.0 - 0.35 * t), 0.0)
			var w := 0.16 * sin(minf(t * 1.25, 1.0) * PI * 0.95) * length
			var mid := (prev + p) * 0.5
			var up := (p - prev).cross(side).normalized()
			if up.y < 0.0:
				up = -up
			for k in [-1.0, 1.0]:
				var tip: Vector3 = mid + side * w * k + dir * w * 0.35 - Vector3(0.0, w * 0.25, 0.0)
				var b := pos.size()
				pos.append_array([prev, p, tip])
				nrm.append_array([up, up, up])
				idx.append_array([b, b + 1, b + 2])
			prev = p
	return _arrays(pos, nrm, idx)


# Tall grass clump: bent, tapering blades.
func _tuft_mesh(seed: int) -> ArrayMesh:
	_rng.seed = seed
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var idx := PackedInt32Array()
	for b in 26:
		var a := _rng.randf() * TAU
		var r := _rng.randf() * 0.14
		var root_p := Vector3(cos(a) * r, 0.0, sin(a) * r)
		var height_b := _rng.randf_range(0.35, 0.85)
		var width := _rng.randf_range(0.012, 0.028)
		var lean_dir := Vector3(cos(a + _rng.randf_range(-0.7, 0.7)), 0.0, sin(a + _rng.randf_range(-0.7, 0.7)))
		var lean := _rng.randf_range(0.1, 0.45)
		var face := _rng.randf() * TAU
		var side := Vector3(cos(face), 0.0, sin(face))
		var base := pos.size()
		var segs := 4
		for sgi in segs + 1:
			var t := float(sgi) / segs
			var c := root_p + Vector3(0.0, t * height_b, 0.0) + lean_dir * lean * t * t * height_b
			var w := width * (1.0 - t * 0.9)
			var n2 := side.cross(Vector3.UP + lean_dir * lean).normalized()
			pos.append_array([c - side * w, c + side * w])
			nrm.append_array([n2, n2])
		for sgi in segs:
			var i := base + sgi * 2
			idx.append_array([i, i + 1, i + 2, i + 1, i + 3, i + 2])
	return _arrays(pos, nrm, idx)


# Tapered trunk from 0.6 m below the ground line up to height_m.
func _trunk_arrays(height_m: float, r0: float, r1: float, lean: Vector3) -> Array:
	var geo := Geo.new()
	var rings := []
	var steps := 6
	for i in steps + 1:
		var t := float(i) / steps
		var r := lerpf(r0, r1, t) * (1.0 + 0.35 * pow(1.0 - t, 6.0))
		rings.append([lean * t * t + Vector3(0.0, t * (height_m + 0.6) - 0.6, 0.0), Vector3(r, 0.0, 0.0), Vector3(0.0, 0.0, r)])
	geo.ring_loft(rings, false, true)
	return geo.to_arrays()


func _two_surface_mesh(trunk: Array, bark: Material, leaves: Dictionary, leaf_mat: Material) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, trunk)
	mesh.surface_set_material(0, bark)
	var leaf_mesh: ArrayMesh = FoliageCards.build_leaf_mesh(leaves)
	if leaf_mesh != null:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, leaf_mesh.surface_get_arrays(0))
		mesh.surface_set_material(1, leaf_mat)
	return mesh


# Conifer: a straight tapering trunk and drooping tiers of dark needle
# sprays, widest low down and narrowing to a spire.
func _pine_mesh(seed: int, bark: Material, leaf_mat: Material, height_m: float) -> ArrayMesh:
	_rng.seed = seed
	var trunk := _trunk_arrays(height_m, 0.2 * height_m / 10.0, 0.03, Vector3.ZERO)
	var g: Dictionary = FoliageCards.geo_new()
	var tiers := 9
	for k in tiers:
		var t := float(k) / (tiers - 1)
		var y := lerpf(height_m * 0.28, height_m * 0.97, t)
		var reach := lerpf(height_m * 0.24, height_m * 0.04, pow(t, 0.9))
		var branches := int(lerpf(9.0, 4.0, t))
		for b in branches:
			var a := TAU * float(b) / branches + _rng.randf_range(-0.3, 0.3) + k * 0.7
			var dir := Vector3(cos(a), 0.0, sin(a))
			var cards := 5 if reach > 1.2 else 3
			for c in cards:
				var f := (float(c) + 0.8) / cards
				var p := Vector3(0.0, y, 0.0) + dir * reach * f - Vector3(0.0, reach * f * f * 0.45, 0.0)
				var normal := (dir * 0.6 + Vector3(0.0, 0.8, 0.0)).normalized()
				var facing := (normal + Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(-0.2, 0.3), _rng.randf_range(-0.3, 0.3))).normalized()
				var tint := Color(0.5, 0.7, 0.58).lerp(Color(0.62, 0.78, 0.6), _rng.randf())
				FoliageCards.card(g, p, normal, facing, _rng.randf() * TAU, clampf(reach * 0.5, 0.55, 1.1) * _rng.randf_range(0.8, 1.2), 1, tint, clampf(f, 0.25, 1.0))
	FoliageCards.card(g, Vector3(0.0, height_m * 1.02, 0.0), Vector3.UP, Vector3(1, 0.2, 0).normalized(), 0.0, 0.7, 1, Color(0.55, 0.72, 0.58), 1.0)
	return _two_surface_mesh(trunk, bark, g, leaf_mat)


# Broadleaf canopy tree: a leaning trunk and a lobed crown.
func _canopy_mesh(seed: int, bark: Material, leaf_mat: Material, height_m: float, spread: float) -> ArrayMesh:
	_rng.seed = seed
	var lean := Vector3(_rng.randf_range(-0.6, 0.6), 0.0, _rng.randf_range(-0.6, 0.6))
	var trunk_h := height_m * 0.78
	var trunk := _trunk_arrays(trunk_h, 0.26 * height_m / 7.0, 0.1, lean)
	var g: Dictionary = FoliageCards.geo_new()
	var top := lean + Vector3(0.0, trunk_h, 0.0)
	FoliageCards.grow(g, {"x": top.x, "y": top.y + spread * 0.25, "z": top.z, "sx": spread, "sy": spread * 0.62, "sz": spread * 0.95}, float(seed), 0.9)
	for lobe in 2:
		var a := _rng.randf() * TAU
		var c := top + Vector3(cos(a) * spread * 0.6, -spread * 0.15 + lobe * spread * 0.3, sin(a) * spread * 0.6)
		FoliageCards.grow(g, {"x": c.x, "y": c.y, "z": c.z, "sx": spread * 0.6, "sy": spread * 0.45, "sz": spread * 0.6}, float(seed + 7 + lobe), 0.9)
	return _two_surface_mesh(trunk, bark, g, leaf_mat)


# Bamboo clump: a fan of tall curving green culms with leaf sprays arching
# out of the upper half.
func _bamboo_mesh(seed: int, realism, leaf_mat: Material) -> ArrayMesh:
	_rng.seed = seed
	var geo := Geo.new()
	var g: Dictionary = FoliageCards.geo_new()
	for c in 16:
		var a := _rng.randf() * TAU
		var out := Vector3(cos(a), 0.0, sin(a))
		var base := out * _rng.randf_range(0.05, 0.55)
		var h := _rng.randf_range(6.0, 9.5)
		var bend := _rng.randf_range(0.8, 2.2)
		var r := _rng.randf_range(0.03, 0.05)
		var rings := []
		var steps := 8
		var pts: Array[Vector3] = []
		for i in steps + 1:
			var t := float(i) / steps
			var p := base + out * bend * t * t + Vector3(0.0, t * (h + 0.6) - 0.6, 0.0)
			pts.append(p)
			rings.append([p, Vector3(r, 0.0, 0.0), Vector3(0.0, 0.0, r)])
		geo.ring_loft(rings, false, false)
		for i in range(4, steps + 1):
			for k in 2:
				var d := (out + Vector3(_rng.randf_range(-0.6, 0.6), _rng.randf_range(-0.4, 0.1), _rng.randf_range(-0.6, 0.6))).normalized()
				var q: Vector3 = pts[i] + d * 0.45
				FoliageCards.card(g, q, (d + Vector3.UP * 0.4).normalized(), d, _rng.randf() * TAU, _rng.randf_range(0.8, 1.2), 1, Color(0.9, 1.0, 0.7).lerp(Color(1.1, 1.1, 0.8), _rng.randf()), 0.8)
	var culm_mat: Material
	if realism != null:
		culm_mat = realism._surface({"base": Color(0.46, 0.56, 0.24), "top": realism.WOOD, "side": realism.WOOD, "tint": 0.85, "object_space": true, "tile": 0.6, "normal": 0.8})
	else:
		culm_mat = StandardMaterial3D.new()
	return _two_surface_mesh(geo.to_arrays(), culm_mat, g, leaf_mat)
