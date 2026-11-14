extends Node3D
# Hang Bí Mật, the secret cave behind the waterfall (plan 4a): floor 1 as
# baked by tools/gen_secret_cave.py into assets/cave2/ (floor1_meta.json +
# floor1_mesh.bin). This node loads the rock mesh (the cave rock shader of
# Hang Dơi), its trimesh collision and the dark pool, cuts the mouth through
# the cliff behind the fall (TerrainHole.gd), fits a short sleeve of rock
# between the baked mesh and the cliff face, and answers the queries the
# player, the camera, the darkness and the audio ask (inside, ground_at,
# darkness_at). SceneRebuilder's _cave_* hooks call it next to Hang Dơi.

const META := "res://assets/cave2/floor1_meta.json"
const BIN := "res://assets/cave2/floor1_mesh.bin"
const TerrainHole = preload("res://game/cave2/TerrainHole.gd")
const NAME := "Hang Bí Mật"
const DARK_LAYER := 1 << 19 # render layer 20: deep rock the sun never lights (as Cave.gd)
const CAVE_LAYER := 1 << 10 # physics layer 11: cave rock (camera rays)
const DEPTH_FULL := 35.0 # the bake's COLOR.r = walking depth / 35 m
const DEEP := 7.0 # triangles all deeper than this (m) go on the dark layer
# the mouth's hole through the cliff (TerrainHole.cut)
const HOLE_HALF_W := 2.4
const HOLE_HALF_H := 2.9
const HOLE_SPAN := Vector2(-1.3, 3.5)
const HOLE_WOBBLE := 0.1
const FRAME_SCALE := 1.9 # the rock plate round the sleeve reaches this far past the hole's ellipse
const LIGHT_DAY := 1.2
const LIGHT_NIGHT := 0.1

var game
var mtn
var ok := false
var meta: Dictionary = {}
var mouth := Vector3.ZERO
var clip_z := 0.0
var cells_cut := 0
var body: StaticBody3D
var mouth_light: SpotLight3D
var traps: Node3D # the four traps (Traps.gd)
var camp: Node3D # the rest camp (Camp.gd)

var _motes: Node3D
var _hint_cool := 0.0
var _was_at_mouth := false
var hole_mat: ShaderMaterial # TerrainHole's copy of the mountain material on the waterfall's chunk
var _sync_t := 0.0
var _bytes := PackedByteArray()
var _x0 := 0.0
var _z0 := 0.0
var _res := 0.5
var _nx := 0
var _nz := 0
var _floor := PackedFloat32Array()
var _ceil := PackedFloat32Array()
var _depth := PackedFloat32Array()


# --- data (pure: no scene needed, used by the headless tests) ---

func load_data() -> bool:
	ok = false
	if not FileAccess.file_exists(META) or not FileAccess.file_exists(BIN):
		push_warning("SecretCave: no bake (run python tools/gen_secret_cave.py)")
		return false
	var m = JSON.parse_string(FileAccess.get_file_as_string(META))
	if not (m is Dictionary):
		return false
	meta = m
	_bytes = FileAccess.get_file_as_bytes(BIN)
	var mp: Dictionary = meta.map
	_x0 = float(mp.x0)
	_z0 = float(mp.z0)
	_res = float(mp.res)
	_nx = int(mp.nx)
	_nz = int(mp.nz)
	var n := _nx * _nz
	_floor = _slice_f32("floor", n)
	_ceil = _slice_f32("ceil", n)
	_depth = _slice_f32("depth", n)
	if _floor.size() != n or _ceil.size() != n or _depth.size() != n:
		push_warning("SecretCave: the bake's maps are truncated")
		return false
	mouth = Vector3(float(meta.mouth[0]), float(meta.mouth[1]), float(meta.mouth[2]))
	clip_z = float(meta.clip_z)
	ok = true
	return true


func _slice_f32(name: String, count: int) -> PackedFloat32Array:
	var off := int(meta.offsets[name])
	return _bytes.slice(off, off + count * 4).to_float32_array()


# Nearest map cell to (x, z), or -1 off the grid.
func _map_index(x: float, z: float) -> int:
	var i := roundi((x - _x0) / _res)
	var k := roundi((z - _z0) / _res)
	if i < 0 or k < 0 or i >= _nx or k >= _nz:
		return -1
	return k * _nx + i


# Floor height of the open column at (x, z), NaN outside the cave. Bilinear
# between the four cells when all have a floor (smooth on the slopes).
func floor_at(x: float, z: float) -> float:
	if not ok:
		return NAN
	var idx := _map_index(x, z)
	if idx < 0 or is_nan(_floor[idx]):
		return NAN
	var fx := (x - _x0) / _res
	var fz := (z - _z0) / _res
	var i0 := floori(fx)
	var k0 := floori(fz)
	if i0 >= 0 and k0 >= 0 and i0 + 1 < _nx and k0 + 1 < _nz:
		var a := _floor[k0 * _nx + i0]
		var b := _floor[k0 * _nx + i0 + 1]
		var c := _floor[(k0 + 1) * _nx + i0]
		var d := _floor[(k0 + 1) * _nx + i0 + 1]
		if not (is_nan(a) or is_nan(b) or is_nan(c) or is_nan(d)):
			var tx := fx - i0
			var tz := fz - k0
			return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)
	return _floor[idx]


func ceil_at(x: float, z: float) -> float:
	var idx := _map_index(x, z) if ok else -1
	return NAN if idx < 0 else _ceil[idx]


# Walking distance from the mouth (m), NaN outside or where nobody walks.
func depth_at(x: float, z: float) -> float:
	var idx := _map_index(x, z) if ok else -1
	return NAN if idx < 0 else _depth[idx]


# In the open volume of the cave, grown by `margin` metres. The mouth strip
# in front of the baked mesh (z > clip_z) counts only up to 0.3 m, plus up to
# 0.6 m of the margin: that is the sleeve through the cliff, where the
# terrain's height would otherwise snap the player onto the mountain.
func inside(p: Vector3, margin := 0.0) -> bool:
	if not ok or p.z > clip_z + 0.3 + minf(margin, 0.6):
		return false
	var f := floor_at(p.x, p.z)
	if is_nan(f):
		return false
	var c := ceil_at(p.x, p.z)
	if is_nan(c):
		return false
	return p.y >= f - 0.6 - margin and p.y <= c + margin


# Where the player stands in the cave, -INF when (x, ref_y, z) is not in it.
# Callers must pass ref_y (the height they stand at): a query without one
# (ref_y 0) returns -INF by design. Anything placed inside the cave by later
# tasks (chests, traps, props) must use floor_at(), not the game's ground.
# A ref_y more than 0.35 m under the floor is not someone in the cave: the
# callers that pass no height (ref_y 0: grass, props, NPCs) want the
# mountain's surface, and every floor here is above 0.45 m.
func ground_at(x: float, z: float, ref_y: float) -> float:
	if not inside(Vector3(x, ref_y, z), 1.5):
		return -INF
	var f := floor_at(x, z)
	if ref_y < f - 0.35:
		return -INF
	return f


# 0 outside .. 1 deep inside.
func darkness_at(p: Vector3) -> float:
	if not inside(p, 0.6):
		return 0.0
	var d := _near_depth(p.x, p.z, 4)
	if is_nan(d):
		d = maxf(0.0, clip_z - p.z) # a column nobody walks: rough distance from the mouth
	return smoothstep(2.0, 12.0, d)


# The walking depth at (x, z), else the least one within `r` cells, else NaN.
func _near_depth(x: float, z: float, r: int) -> float:
	var d := depth_at(x, z)
	if not is_nan(d):
		return d
	var i := roundi((x - _x0) / _res)
	var k := roundi((z - _z0) / _res)
	var best := NAN
	var best_r2 := INF
	for dk in range(-r, r + 1):
		for di in range(-r, r + 1):
			var ii := i + di
			var kk := k + dk
			if ii < 0 or kk < 0 or ii >= _nx or kk >= _nz:
				continue
			var v := _depth[kk * _nx + ii]
			var r2 := float(di * di + dk * dk)
			if not is_nan(v) and r2 < best_r2:
				best_r2 = r2
				best = v
	return best


# The child is at the mouth (on the walkway in front of the fall, or the first
# steps of the sleeve): the "bật đèn pin" hint, like Hang Dơi's mouth.
func at_mouth(p: Vector3) -> bool:
	if not ok:
		return false
	var s := mouth.z - p.z # metres into the cave
	return s > -5.0 and s < 4.0 and absf(p.x - mouth.x) < 4.0 and absf(p.y - mouth.y) < 3.0


# Once per arrival at the mouth (8 s apart at most), unless the torch is lit.
# Independent of Hang Dơi: the hint fires even when that cave is missing.
func update_hint(player_pos: Vector3, delta: float) -> String:
	_hint_cool -= delta
	var at := at_mouth(player_pos)
	var msg := ""
	var lit: bool = game != null and game.cave != null and game.cave.flashlight_lit()
	if at and not _was_at_mouth and not lit and _hint_cool <= 0.0:
		_hint_cool = 8.0
		msg = hint_text()
	_was_at_mouth = at
	return msg


func hint_text() -> String:
	var has_torch: bool = game != null and game.inventory != null and game.inventory.has("den_pin")
	if has_torch:
		return "Trong hang tối om, cần đèn pin. Cầm đèn (phím 1 / 2) rồi bấm F để bật."
	return "Trong hang tối om, cần đèn pin. Tạp hóa Cô Lan có bán."


# Where a child who faints in the cave wakes up (the camp's flag is set).
func camp_point() -> Vector3:
	var c = anchor("camp")
	if c == null:
		return mouth
	return Vector3(float(c[0]), float(c[1]), float(c[2])) + Vector3(0.0, 0.3, 0.0)


func anchor(name: String) -> Variant:
	if not meta.has("anchors"):
		return null
	return meta.anchors.get(name, null)


# --- scene ---

func setup(g) -> void:
	game = g
	name = "Secret cave"
	if not load_data():
		return
	mtn = g.mountains
	if mtn == null or not mtn.ok:
		push_warning("SecretCave: no mountain heightfield, no cave")
		ok = false
		return
	var realism = g.realism
	var mat := _rock_material(realism)
	var geo := _read_mesh()
	_build_rock(geo, mat)
	_build_mouth(geo, mat)
	_build_pool(realism)
	var hole_o := mouth + Vector3(0.0, -0.15, -1.0)
	cells_cut = TerrainHole.cut(mtn, hole_o, Vector2(0.0, -1.0), HOLE_HALF_W, HOLE_HALF_H, HOLE_SPAN, HOLE_WOBBLE)
	hole_mat = TerrainHole.hole_material(mtn, hole_o)
	if hole_mat == null:
		push_warning("SecretCave: the terrain hole's material was not found; its chunk will not follow the valley's dressing")
	# the valley's dressing sets more of the mountain material's uniforms
	# after this (SceneRebuilder: ValleyDressing, ValleyForest): copy them
	# over once the scene is built, then keep checking once a second
	_sync_hole.call_deferred()
	_build_mouth_light()
	_open_outcrop()
	_trim_foam()
	traps = preload("res://game/cave2/Traps.gd").new()
	add_child(traps)
	traps.setup(g, self, meta.anchors.traps)
	camp = preload("res://game/cave2/Camp.gd").new()
	add_child(camp)
	camp.setup(g, self)
	if camp.has_anchors(): # a bake without the anchors has no camp at all
		g.register_interactable(camp)
		if g.get("service") != null:
			camp.register(g.service)
	if realism != null and realism.sun != null:
		realism.sun.light_cull_mask &= ~DARK_LAYER
	_bytes = PackedByteArray() # the maps are sliced out; the rest was for the mesh
	print("CAVE %s: mouth %s, %d tris, %d terrain cells opened, rock cover >= %.1f m" % [NAME, mouth, int(meta.counts.tris), cells_cut, float(meta.get("min_cover", 0.0))])


func _process(delta: float) -> void:
	if game == null:
		return
	_sync_t += delta
	if _sync_t > 1.0:
		_sync_t = 0.0
		_sync_hole()
	if mouth_light != null:
		var want: float = LIGHT_NIGHT if game.night else LIGHT_DAY
		mouth_light.light_energy = move_toward(mouth_light.light_energy, want, delta * 2.0)
	# the traps go off only when the child is in the cave (or near its mouth)
	if traps != null and game.player != null:
		traps.update(delta, inside(game.player.global_position, 4.0))
	# the sunlit dust motes round the camera have no place in here (Cave.gd
	# shows them again each frame outside Hang Dơi; children run after it)
	if game.camera != null and inside(game.camera.global_position, 1.0):
		if _motes == null and game.scene_root != null:
			_motes = game.scene_root.get_node_or_null("Bụi nắng")
		if _motes != null:
			_motes.visible = false


# Cave.gd's _rock_material: the cave rock shader with the realism layers.
func _rock_material(realism) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/realism_cave.gdshader")
	if realism != null:
		m.set_shader_parameter("albedo_layers", realism.albedo_layers)
		m.set_shader_parameter("pack_layers", realism.pack_layers)
		m.set_shader_parameter("noise_tex", realism.noise_tex)
		m.set_shader_parameter("luma_rock", realism.layer_luma[8])
		m.set_shader_parameter("luma_dirt", realism.layer_luma[1])
	return m


func _read_mesh() -> Dictionary:
	var nv := int(meta.counts.verts)
	var nt := int(meta.counts.tris)
	var off: Dictionary = meta.offsets
	var pf := _bytes.slice(int(off.pos), int(off.pos) + nv * 12).to_float32_array()
	var nf := _bytes.slice(int(off.nrm), int(off.nrm) + nv * 12).to_float32_array()
	var cf := _bytes.slice(int(off.col), int(off.col) + nv * 16).to_float32_array()
	var idx := _bytes.slice(int(off.idx), int(off.idx) + nt * 12).to_int32_array()
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var col := PackedColorArray()
	var wd := PackedFloat32Array() # walking depth of each vertex (m)
	wd.resize(nv)
	pos.resize(nv)
	nrm.resize(nv)
	col.resize(nv)
	for i in nv:
		pos[i] = Vector3(pf[i * 3], pf[i * 3 + 1], pf[i * 3 + 2])
		nrm[i] = Vector3(nf[i * 3], nf[i * 3 + 1], nf[i * 3 + 2])
		var c := Color(cf[i * 4], cf[i * 4 + 1], cf[i * 4 + 2], cf[i * 4 + 3])
		var dv := c.r * DEPTH_FULL
		if dv > DEPTH_FULL - 0.1:
			# the bake gives rock whose nearest map cell nobody walks the full
			# depth (pitch dark AO even by the mouth): take the nearest walked one
			var d := _near_depth(pos[i].x, pos[i].z, 6)
			if not is_nan(d):
				dv = d
		wd[i] = dv
		# realism_cave.gdshader's COLOR.r as Hang Dơi feeds it: 0 at the
		# mouth .. 1 some 13 m in (the ambient AO and the daylight moss follow it)
		c.r = smoothstep(1.5, 13.0, dv)
		# the glowing moss: only the bake's strongest patches, on the walls
		# (not the floor or the roof, where the shader's noise shows as
		# stripes), and fainter
		var wall := 1.0 - smoothstep(0.35, 0.6, absf(nrm[i].y))
		c.b = smoothstep(0.6, 1.0, c.b) * 0.45 * wall
		col[i] = c
	return {"pos": pos, "nrm": nrm, "col": col, "idx": idx, "depth": wd}


# The rock: two meshes (by the mouth, lit by the sun through it; deeper in,
# on the dark layer the sun skips) and one trimesh collision.
func _build_rock(geo: Dictionary, mat: Material) -> void:
	var pos: PackedVector3Array = geo.pos
	var col: PackedColorArray = geo.col
	var wd: PackedFloat32Array = geo.depth
	var idx: PackedInt32Array = geo.idx
	var near_idx := PackedInt32Array()
	var deep_idx := PackedInt32Array()
	var faces := PackedVector3Array()
	faces.resize(idx.size())
	for t in idx.size() / 3:
		var a := idx[t * 3]
		var b := idx[t * 3 + 1]
		var c := idx[t * 3 + 2]
		faces[t * 3] = pos[a]
		faces[t * 3 + 1] = pos[b]
		faces[t * 3 + 2] = pos[c]
		if minf(wd[a], minf(wd[b], wd[c])) > DEEP:
			deep_idx.append_array([a, b, c])
		else:
			near_idx.append_array([a, b, c])
	for part in [["Secret cave rock", near_idx, 1], ["Secret cave rock deep", deep_idx, DARK_LAYER]]:
		var ids: PackedInt32Array = part[1]
		if ids.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = pos
		arrays[Mesh.ARRAY_NORMAL] = geo.nrm
		arrays[Mesh.ARRAY_COLOR] = col
		arrays[Mesh.ARRAY_INDEX] = ids
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.name = part[0]
		mi.mesh = am
		mi.material_override = mat
		mi.layers = part[2]
		# seen from inside: both sides must block the sun
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		add_child(mi)
	_add_collision(faces, "Secret cave collision")


func _add_collision(faces: PackedVector3Array, label: String) -> void:
	if faces.is_empty():
		return
	if body == null:
		body = StaticBody3D.new()
		body.name = "Secret cave rock body"
		body.collision_layer = 1 | CAVE_LAYER
		add_child(body)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.name = label
	cs.shape = shape
	body.add_child(cs)


# --- the mouth: from the baked mesh's open end to the cliff face ---
# The bake drops every face in front of clip_z, a little behind the cliff.
# Its open rim is extruded forward to the face (the sleeve), a plate of rock
# fills the face round it out past the terrain's hole (and blocks the cells
# TerrainHole takes out of the terrain's collision), and a short ramp takes
# the floor down to the ground in front.

# The z where the cliff face stands at (x, y), searching forward from z0.
func _face_z(x: float, y: float, z0: float) -> float:
	var z := z0
	while z < z0 + 2.5 and mtn.height(x, z + 0.02) > y + 0.02:
		z += 0.02
	return z


# Appends triangle (a, b, c) so that its front faces along `want`
# (Godot: clockwise seen from the front).
func _tri(st: SurfaceTool, faces: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, want: Vector3, na: Vector3, nb: Vector3, nc: Vector3, col: Color) -> void:
	if (b - a).cross(c - a).length_squared() < 1e-10:
		return
	if (b - a).cross(c - a).dot(want) > 0.0:
		var t := b
		b = c
		c = t
		var tn := nb
		nb = nc
		nc = tn
	for v in [[a, na], [b, nb], [c, nc]]:
		st.set_color(col)
		st.set_normal(v[1])
		st.add_vertex(v[0])
	faces.append_array([a, b, c])


func _build_mouth(geo: Dictionary, mat: Material) -> void:
	var pos: PackedVector3Array = geo.pos
	var nrm: PackedVector3Array = geo.nrm
	var idx: PackedInt32Array = geo.idx
	# the open rim: edges used by one triangle, near the clip
	var count := {}
	var zmin := clip_z - 1.5
	for t in idx.size() / 3:
		for e in 3:
			var a := idx[t * 3 + e]
			var b := idx[t * 3 + (e + 1) % 3]
			if pos[a].z < zmin or pos[b].z < zmin:
				continue
			var key := Vector2i(mini(a, b), maxi(a, b))
			count[key] = int(count.get(key, 0)) + 1
	var rim: Array = []
	for key in count:
		if int(count[key]) == 1:
			rim.append(key)
	if rim.is_empty():
		push_warning("SecretCave: the baked mesh has no open mouth rim")
		return
	var floor_y := INF
	for key in rim:
		floor_y = minf(floor_y, minf(pos[key.x].y, pos[key.y].y))
	var o := mouth + Vector3(0.0, -0.15, -1.0)
	var ec := Vector2(o.x, o.y + TerrainHole.K_CUT * HOLE_HALF_H) # the hole ellipse's centre (x, y)
	var front := {} # rim vertex -> its point on the cliff face
	var outer := {} # rim vertex -> the plate's outer point
	var ramp := {} # floor rim vertex -> the ramp's foot in front
	for key in rim:
		for vi in [key.x, key.y]:
			if front.has(vi):
				continue
			var v: Vector3 = pos[vi]
			front[vi] = Vector3(v.x, v.y, _face_z(v.x, maxf(v.y, floor_y), v.z))
			var dxy := Vector2(v.x, v.y) - ec
			if dxy.length() < 0.01:
				dxy = Vector2(0.0, -1.0)
			var u := dxy.normalized()
			var re := 1.0 / sqrt(pow(u.x / HOLE_HALF_W, 2.0) + pow(u.y / HOLE_HALF_H, 2.0))
			var q := ec + u * maxf(re * FRAME_SCALE, dxy.length() + 0.3)
			q.y = maxf(q.y, floor_y - 0.6)
			outer[vi] = Vector3(q.x, q.y, _face_z(q.x, maxf(q.y, floor_y), v.z) - 0.03)
			if v.y < floor_y + 0.2:
				var fz: float = front[vi].z + 1.3
				ramp[vi] = Vector3(v.x, minf(mtn.height(v.x, fz) - 0.05, v.y - 0.1), fz)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	var rock := Color(0.02, 0.1, 0.0, 1.0)
	var out := Vector3(0.0, 0.0, 1.0)
	var ends := {} # floor rim vertex -> number of floor edges it is on
	for key in rim:
		var a: int = key.x
		var b: int = key.y
		var pa: Vector3 = pos[a]
		var pb: Vector3 = pos[b]
		var fa: Vector3 = front[a]
		var fb: Vector3 = front[b]
		var inward := nrm[a] + nrm[b]
		# the sleeve: the rim pushed forward to the face
		_tri(st, faces, pa, pb, fb, inward, nrm[a], nrm[b], nrm[b], rock)
		_tri(st, faces, pa, fb, fa, inward, nrm[a], nrm[b], nrm[a], rock)
		# the plate on the face round it
		var oa: Vector3 = outer[a]
		var ob: Vector3 = outer[b]
		_tri(st, faces, fa, fb, ob, out, out, out, out, rock)
		_tri(st, faces, fa, ob, oa, out, out, out, out, rock)
		# the ramp down from the floor
		if ramp.has(a) and ramp.has(b):
			var ra: Vector3 = ramp[a]
			var rb: Vector3 = ramp[b]
			_tri(st, faces, fa, fb, rb, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, rock)
			_tri(st, faces, fa, rb, ra, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, rock)
			ends[a] = int(ends.get(a, 0)) + 1
			ends[b] = int(ends.get(b, 0)) + 1
	# the ramp's open sides go down into the ground
	for vi in ends:
		if int(ends[vi]) != 1:
			continue
		var fa: Vector3 = front[vi]
		var ra: Vector3 = ramp[vi]
		var down := Vector3(0.0, -0.8, 0.0)
		var side := Vector3(signf(fa.x - o.x), 0.0, 0.0)
		_tri(st, faces, fa, ra, ra + down, side, side, side, side, rock)
		_tri(st, faces, fa, ra + down, fa + down, side, side, side, side, rock)
	var mi := MeshInstance3D.new()
	mi.name = "Secret cave mouth sleeve"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	add_child(mi)
	_add_collision(faces, "Secret cave mouth collision")


# The still, black pool in the big hall (Cave._build_puddle's water).
func _build_pool(realism) -> void:
	if not meta.has("pool"):
		return
	var pl: Dictionary = meta.pool
	var centre := Vector3(float(pl.c[0]), float(pl.y), float(pl.c[1]))
	var rx := float(pl.r[0])
	var rz := float(pl.r[1])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 32
	for k in sides:
		var a0 := TAU * float(k) / sides
		var a1 := TAU * float(k + 1) / sides
		for p in [centre, centre + Vector3(cos(a1) * rx, 0.0, sin(a1) * rz), centre + Vector3(cos(a0) * rx, 0.0, sin(a0) * rz)]:
			st.set_normal(Vector3.UP)
			st.add_vertex(p)
	var mi := MeshInstance3D.new()
	mi.name = "Secret cave pool"
	mi.mesh = st.commit()
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
void fragment() {
	vec3 w = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 r = texture(noise_tex, w.xz * 0.35 + TIME * 0.004).rg - 0.5;
	ALBEDO = vec3(0.015, 0.017, 0.016);
	ROUGHNESS = 0.03;
	SPECULAR = 0.7;
	AO = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(r.x * 0.05, 1.0, r.y * 0.05, 0.0)).xyz);
}
"""
	m.shader = sh
	if realism != null:
		m.set_shader_parameter("noise_tex", realism.noise_tex)
	mi.material_override = m
	mi.layers = DARK_LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# The daylight spilling in through the mouth and the falling water.
func _build_mouth_light() -> void:
	mouth_light = SpotLight3D.new()
	mouth_light.name = "Secret cave mouth light"
	mouth_light.light_color = Color(0.8, 0.87, 0.95)
	mouth_light.light_energy = LIGHT_NIGHT if game != null and game.night else LIGHT_DAY
	mouth_light.spot_range = 12.0
	mouth_light.spot_angle = 55.0
	mouth_light.spot_angle_attenuation = 0.7
	mouth_light.spot_attenuation = 1.6
	mouth_light.light_specular = 0.15
	mouth_light.shadow_enabled = false
	mouth_light.light_cull_mask = 0xFFFFF # the deep rock's render layer too
	add_child(mouth_light)
	# just inside the sleeve: in front of the cliff it lit the falling
	# water and its spray as a glowing disc
	mouth_light.light_volumetric_fog_energy = 0.0
	var from := mouth + Vector3(0.0, 2.5, -1.3)
	mouth_light.global_position = from
	mouth_light.look_at(from + Vector3(0.0, -0.22, -1.0), Vector3.UP)


# RealismWaterfall's "Waterfall outcrop" (the rock mound the fall pours
# from, drawn one-sided, no collision) stands across the cliff face behind
# the water and would wall the mouth off from outside: its triangles in the
# mouth's way are dropped.
func _open_outcrop() -> void:
	if game == null or game.scene_root == null:
		return
	var mi := game.scene_root.find_child("Waterfall outcrop", true, false) as MeshInstance3D
	if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
		push_warning("SecretCave: no \"Waterfall outcrop\" mesh found; the mouth may be walled off from outside")
		return
	var arrays: Array = mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if ids.is_empty():
		ids.resize(verts.size())
		for i in verts.size():
			ids[i] = i
	var xf := mi.global_transform
	var o := mouth + Vector3(0.0, -0.15, -1.0)
	var ec := Vector2(o.x, o.y + TerrainHole.K_CUT * HOLE_HALF_H)
	var keep := PackedInt32Array()
	var dropped := 0
	for t in ids.size() / 3:
		var hit := false
		var cen := Vector3.ZERO
		for k in 3:
			var w: Vector3 = xf * verts[ids[t * 3 + k]]
			cen += w / 3.0
			hit = hit or _in_mouth(w, ec)
		hit = hit or _in_mouth(cen, ec)
		if hit:
			dropped += 1
		else:
			keep.append_array([ids[t * 3], ids[t * 3 + 1], ids[t * 3 + 2]])
	if dropped == 0:
		return
	arrays[Mesh.ARRAY_INDEX] = keep
	var mat: Material = mi.mesh.surface_get_material(0)
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if mat != null:
		am.surface_set_material(0, mat)
	mi.mesh = am
	print("CAVE %s: %d outcrop triangles cleared from the mouth" % [NAME, dropped])


# In the mouth's way: inside the hole's ellipse (grown a little), from the
# water's foot back to past the sleeve.
func _in_mouth(w: Vector3, ec: Vector2) -> bool:
	if w.z > mouth.z + 1.2 or w.z < clip_z - 3.0:
		return false
	var e := Vector2((w.x - ec.x) / (HOLE_HALF_W * 1.2), (w.y - ec.y) / (HOLE_HALF_H * 1.2))
	return e.length_squared() < 1.0 and w.y > mouth.y - 0.4


# RealismWaterfall's "Waterfall pool foam" is a flat plane 5 cm over the
# pool, reaching a few metres behind the cliff: in the mouth it lay over the
# cave floor as a white sheet. It is rebuilt ending at the cliff face with
# the PlaneMesh's own UVs over the part that stays (the foam's pattern does
# not move), and a copy of its material fades it out over the last 0.8 m
# so the cut is no hard white line across the mouth.
const FOAM_FADE := 0.8
const WALK_HALF := 8.0 # the foam mask reaches this far to each side of the mouth (m)
const WALK_CELL := 0.25


func _trim_foam() -> void:
	if game == null or game.scene_root == null:
		return
	var mi := game.scene_root.find_child("Waterfall pool foam", true, false) as MeshInstance3D
	if mi == null or not (mi.mesh is PlaneMesh):
		push_warning("SecretCave: no \"Waterfall pool foam\" plane found; the foam may lie over the cave floor")
		return
	var pm: PlaneMesh = mi.mesh
	if pm.orientation != PlaneMesh.FACE_Y or not mi.global_basis.is_equal_approx(Basis.IDENTITY):
		push_warning("SecretCave: the waterfall's foam plane is turned; left as it is")
		return
	var c := mi.global_position
	var hx := pm.size.x * 0.5
	var hz := pm.size.y * 0.5
	var z_cut := mouth.z - 0.45 # the cliff's foot at the mouth
	if c.z - hz >= z_cut:
		return
	var v0 := (z_cut - (c.z - hz)) / pm.size.y
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [Vector3(-hx, 0.0, z_cut - c.z), Vector3(hx, 0.0, z_cut - c.z), Vector3(hx, 0.0, hz), Vector3(-hx, 0.0, hz)]
	# PlaneMesh (Godot 4.7): UV.x 0 -> 1 along +x, UV.y 0 -> 1 along +z
	var uvs := [Vector2(0.0, v0), Vector2(1.0, v0), Vector2(1.0, 1.0), Vector2(0.0, 1.0)]
	for k in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.UP)
		st.set_uv(uvs[k])
		st.add_vertex(corners[k])
	mi.mesh = st.commit()
	# the soft edge: alpha fades to 0 at the cut
	var src := mi.material_override as ShaderMaterial
	var line := "ALPHA = foam * 0.85;"
	if src == null or src.shader == null or src.shader.code.find(line) < 0:
		push_warning("SecretCave: the foam's shader changed; its cut edge stays hard")
		return
	var m: ShaderMaterial = src.duplicate()
	var sh := Shader.new()
	sh.code = src.shader.code.replace("void fragment() {", "uniform float cut_z = -1e6;
uniform float cut_fade = 0.8;
uniform sampler2D walk_tex : filter_linear, repeat_disable;
uniform vec4 walk_rect = vec4(0.0, 0.0, 1.0, 1.0);
void fragment() {").replace(line, "vec3 wpos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 wuv = (wpos.xz - walk_rect.xy) / walk_rect.zw;
	float walk = (wuv.x > 0.0 && wuv.x < 1.0 && wuv.y > 0.0 && wuv.y < 1.0) ? texture(walk_tex, wuv).r : 0.0;
	ALPHA = foam * 0.85 * smoothstep(cut_z, cut_z + cut_fade, wpos.z) * (1.0 - walk);")
	m.shader = sh
	m.set_shader_parameter("cut_z", z_cut)
	m.set_shader_parameter("cut_fade", FOAM_FADE)
	var rect := _walk_rect()
	m.set_shader_parameter("walk_rect", rect)
	m.set_shader_parameter("walk_tex", _walk_mask(rect, c.y - 0.05, z_cut))
	mi.material_override = m


# The ground plan round the mouth where the child walks (the sleeve's ramp
# and the shore up to it), for the foam to keep off: x, z, width, depth.
func _walk_rect() -> Vector4:
	return Vector4(mouth.x - WALK_HALF, mouth.z - 2.0, WALK_HALF * 2.0, 14.0)


# A mask, 1 where the ground is at (or a hand below) the water and the foam
# would lie over stone: the mouth's plate and ramp, and the terrain that
# reaches the pool's surface. Open, deeper water stays 0 and keeps its foam.
func _walk_mask(rect: Vector4, water_y: float, z_cut: float) -> ImageTexture:
	var w := int(rect.z / WALK_CELL)
	var h := int(rect.w / WALK_CELL)
	var img := Image.create(w, h, false, Image.FORMAT_R8)
	for j in h:
		for i in w:
			var x := rect.x + (float(i) + 0.5) * WALK_CELL
			var z := rect.y + (float(j) + 0.5) * WALK_CELL
			var v := smoothstep(water_y - 0.5, water_y - 0.05, mtn.height(x, z))
			# the plate and the ramp in front of the cliff face
			var dx := absf(x - mouth.x)
			if z < z_cut + 5.0 and dx < HOLE_HALF_W * FRAME_SCALE:
				v = maxf(v, 1.0 - smoothstep(HOLE_HALF_W * 1.2, HOLE_HALF_W * FRAME_SCALE, dx)) * (1.0 - smoothstep(z_cut + 2.6, z_cut + 5.0, z))
			img.set_pixel(i, j, Color(v, v, v, 1.0))
	return ImageTexture.create_from_image(img)


func _sync_hole() -> void:
	if hole_mat != null and mtn != null:
		TerrainHole.sync(mtn, hole_mat)
