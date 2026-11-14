extends Node3D
# game/world/CityRiver.gd — water in the city river. The world bake carves
# the river's bed (world_terrain.meta.river, a centreline from x -1320 to 1720
# round z -800) below sea level, but nothing drew water in it: a dry green
# channel between the embankments. The child already swims there (the
# player's _sea_depth counts any ground under sea level), so the surface sits
# at sea level: a strip along the centreline as wide as the bed is under
# water, cut where the open sea (Ocean.is_sea) draws its own surface, in
# pieces of up to PIECE points so they cull. The water shader reads the flow
# from the vertex colour (vertex_flow): toward the mouth, BANK metres to the
# nearest bank, with the realism_water look tuned to a silty river. Its bed is
# drawn by world_terrain.gdshader (wet sand, gravel bars and silt under sea
# level); tufts of grass and reeds line the waterline once the world flora
# library is ready (_dress).

const PIECE := 40 # centreline points per mesh piece
const SPEED := 0.75 # m/s toward the sea
const ACROSS := [-1.0, -0.6, -0.25, 0.0, 0.25, 0.6, 1.0]
const MAX_HALF := 45.0

const TUFT_END := 110.0

var game
var pieces := 0
var _edges: Array = [] # [Vector2 waterline point, Vector2 outward normal]
var _rng := RandomNumberGenerator.new()


func setup(g) -> Node3D:
	game = g
	name = "City river"
	var wt = g.get("world_terrain")
	if wt == null or not wt.ok:
		return self
	var raw: Array = wt.meta.get("river", [])
	if raw.size() < 2:
		return self
	var pts: Array[Vector2] = []
	for p in raw:
		pts.append(Vector2(float(p[0]), float(p[1])))
	var sea: float = float(wt.sea_level)
	# which end meets the sea: the flow runs that way
	var ocean = g.get("world_ocean")
	var to_end := 1.0
	if ocean != null and ocean.has_method("is_sea"):
		var a: bool = ocean.is_sea(pts[0].x, pts[0].y)
		var b: bool = ocean.is_sea(pts[pts.size() - 1].x, pts[pts.size() - 1].y)
		if a and not b:
			to_end = -1.0
	elif float(wt.height(pts[0].x, pts[0].y)) < float(wt.height(pts[pts.size() - 1].x, pts[pts.size() - 1].y)):
		to_end = -1.0
	var mat := _material()
	var run: Array = [] # [centre, normal, tangent, half width]
	for i in pts.size():
		var c := pts[i]
		var t := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var n := Vector2(-t.y, t.x)
		var wet: bool = float(wt.height(c.x, c.y)) < sea - 0.05 and not (ocean != null and ocean.has_method("is_sea") and ocean.is_sea(c.x, c.y))
		if wet:
			var hw := _half_width(wt, c, n, sea)
			run.append([c, n, t * to_end, hw])
			_edges.append([c + n * (hw - 1.0), n])
			_edges.append([c - n * (hw - 1.0), -n])
		if (not wet or run.size() >= PIECE or i == pts.size() - 1) and run.size() >= 2:
			_piece(run, sea, mat)
			run = [run[run.size() - 1]] if wet else []
		elif not wet:
			run = []
	print("CITY RIVER: %d water pieces at sea level %.1f" % [pieces, sea])
	_rng.seed = 4421
	set_process(not _edges.is_empty())
	return self


# Waits for the world flora library (built on a worker), then plants once.
func _process(_delta: float) -> void:
	var wf = game.get("world_flora")
	if wf == null or not bool(wf.get("_lib_ready")):
		return
	set_process(false)
	_dress(wf._lib)


# Grass tufts and reeds along both waterlines, a few stones in the shallows.
func _dress(lib: Dictionary) -> void:
	var wt = game.world_terrain
	var sea: float = float(wt.sea_level)
	var groups := {}
	var made := 0
	for e: Array in _edges:
		var p0: Vector2 = e[0]
		var n: Vector2 = e[1]
		for i in 3:
			var along := Vector2(-n.y, n.x) * _rng.randf_range(-5.0, 5.0)
			# from a little in the water to a couple of metres up the bank
			var off := _rng.randf_range(-0.8, 2.6)
			var q := p0 + along + n * off
			var h: float = float(wt.height(q.x, q.y))
			if h < sea - 0.35 or h > sea + 1.2:
				continue
			var kind := 42 if (h < sea + 0.1 and _rng.randf() < 0.6) else (40 if _rng.randf() < 0.8 else 41)
			if h < sea - 0.1 and _rng.randf() < 0.25:
				kind = 33
			var arr: Array = lib.get(kind, [])
			if arr.is_empty():
				continue
			var variant := _rng.randi() % arr.size()
			var tile := Vector2i(floori(q.x / 128.0), floori(q.y / 128.0))
			var key := "%d|%d|%d|%d" % [kind, variant, tile.x, tile.y]
			if not groups.has(key):
				groups[key] = {"kind": kind, "variant": variant, "origin": Vector3((float(tile.x) + 0.5) * 128.0, 0.0, (float(tile.y) + 0.5) * 128.0), "xfs": []}
			var s := _rng.randf_range(0.35, 0.6) if kind == 33 else _rng.randf_range(0.6, 1.1)
			(groups[key].xfs as Array).append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(q.x, h - 0.04, q.y)))
			made += 1
	for key: String in groups:
		var g: Dictionary = groups[key]
		var entry: Dictionary = (lib[g.kind] as Array)[g.variant]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = entry.get("lod0")
		var xfs: Array = g.xfs
		mm.instance_count = xfs.size()
		var o: Vector3 = g.origin
		for i in xfs.size():
			var xf: Transform3D = xfs[i]
			mm.set_instance_transform(i, Transform3D(xf.basis, xf.origin - o))
			var tint := _rng.randf()
			mm.set_instance_custom_data(i, Color(tint, tint, tint, 1.0))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "bank_%s" % key.replace("|", "_")
		mmi.multimesh = mm
		mmi.position = o
		if entry.get("mat0") != null:
			mmi.material_override = entry.get("mat0")
		mmi.visibility_range_end = TUFT_END
		mmi.visibility_range_end_margin = 10.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
	print("CITY RIVER banks: %d tufts, reeds and stones" % made)


# Out from the centreline both ways until the ground rises over the surface.
func _half_width(wt, c: Vector2, n: Vector2, sea: float) -> float:
	var best := 4.0
	for side in [-1.0, 1.0]:
		var d := 2.0
		while d < MAX_HALF and float(wt.height(c.x + n.x * d * side, c.y + n.y * d * side)) < sea + 0.05:
			d += 1.5
		best = maxf(best, d)
	return minf(best + 1.0, MAX_HALF)


func _material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/realism_water.gdshader")
	var rl = game.get("realism")
	if rl != null and rl.get("water_normal") != null:
		m.set_shader_parameter("water_normal", rl.water_normal)
	m.set_shader_parameter("vertex_flow", true)
	m.set_shader_parameter("shallow_color", Color(0.32, 0.36, 0.26))
	m.set_shader_parameter("deep_color", Color(0.08, 0.11, 0.07))
	m.set_shader_parameter("scatter_color", Color(0.12, 0.15, 0.09)) # silty, green-brown
	m.set_shader_parameter("absorb", Vector3(0.9, 0.45, 0.4))
	m.set_shader_parameter("wave_scale", 0.12)
	preload("res://game/world/WaterSystem.gd").register(m)
	return m


func _piece(run: Array, y: float, mat: ShaderMaterial) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols := ACROSS.size()
	for r in run:
		var c: Vector2 = r[0]
		var n: Vector2 = r[1]
		var f: Vector2 = (r[2] as Vector2) * SPEED
		var hw: float = r[3]
		for a in ACROSS:
			var p := c + n * hw * float(a)
			var bank: float = hw * (1.0 - absf(float(a)))
			# flow slows toward the banks
			var fk := 0.35 + 0.65 * (1.0 - absf(float(a)))
			st.set_color(Color(f.x * fk / 4.0 * 0.5 + 0.5, f.y * fk / 4.0 * 0.5 + 0.5, clampf(bank / 8.0, 0.0, 1.0), 0.0))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(p.x, y, p.y))
	for i in run.size() - 1:
		for j in cols - 1:
			var a0 := i * cols + j
			var b0 := (i + 1) * cols + j
			st.add_index(a0)
			st.add_index(b0)
			st.add_index(a0 + 1)
			st.add_index(a0 + 1)
			st.add_index(b0)
			st.add_index(b0 + 1)
	var mi := MeshInstance3D.new()
	mi.name = "River %d" % pieces
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 1200.0
	mi.set_meta("realism_keep", true)
	add_child(mi)
	pieces += 1
