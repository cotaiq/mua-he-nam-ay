extends RefCounted
# Replaces the block animals with animated Quaternius animals (CC0): dog,
# water buffalo, deer/stags, small forest animals, rats and pond fish. Birds
# (egrets) and bees are procedural. Game code keeps moving the original
# nodes; this module only swaps visuals and picks idle/walk/run clips from
# how fast each node actually moves.

const ROOT := "res://assets/thirdparty/quaternius/animals/"
# Meshy-made bodies grafted onto the same skeletons and clips (tools/boy/graft_animal.py)
const MESHY_ROOT := "res://assets/characters/animals/"
const Geo = preload("res://RealismGeo.gd")

var realism
var scenes := {}
var animals: Array = []
var fliers: Array = []
var materials := {}


func _init(owner) -> void:
	realism = owner


func _scene(name: String) -> PackedScene:
	if not scenes.has(name):
		var path := MESHY_ROOT + name + ".glb"
		scenes[name] = load(path if ResourceLoader.exists(path) else ROOT + name + ".glb")
	return scenes[name]


func _hide_original(node: Node) -> void:
	for mi in node.find_children("", "MeshInstance3D", true, false):
		if not mi.has_meta("realism_animal"):
			mi.visible = false


func _model_box(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi in model.find_children("", "MeshInstance3D", true, false):
		var xf := Transform3D.IDENTITY
		var n: Node = mi
		while n != null and n != model:
			if n is Node3D:
				xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var b: AABB = xf * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


# length: target nose-to-tail length in metres. tint: optional colour
# multiplier applied to every material.
func add(node: Node3D, model_name: String, length: float, tint := Color(1, 1, 1), speed_ref := 1.2) -> void:
	if node == null:
		return
	var scn := _scene(model_name)
	if scn == null:
		return
	var model: Node3D = scn.instantiate()
	model.name = "Realistic " + model_name
	var box := _model_box(model)
	var parent_scale := node.scale.x if node.scale.x > 0.0 else 1.0
	var k := length / maxf(maxf(box.size.z, box.size.x), 0.001) / parent_scale
	model.scale = Vector3.ONE * k
	model.position = Vector3(-box.get_center().x * k, -box.position.y * k, -box.get_center().z * k)
	_hide_original(node)
	node.add_child(model)
	var meshy := ResourceLoader.exists(MESHY_ROOT + model_name + ".glb")
	for mi in model.find_children("", "MeshInstance3D", true, false):
		mi.set_meta("realism_animal", true)
		if meshy:
			_finish_meshy(mi, tint)
		else:
			_finish_mesh(mi, model_name, tint)
	var player: AnimationPlayer = null
	var found := model.find_children("", "AnimationPlayer", true, false)
	if not found.is_empty():
		player = found[0]
	var clips := {}
	if player != null:
		for want in ["Idle", "Walk", "Gallop", "Eating", "Swim", "Run", "Attack", "Death", "Gallop_Jump", "Idle_HitReact_Left"]:
			for a in player.get_animation_list():
				var s := str(a)
				if s.ends_with(want) or s.ends_with("_" + want) or s.ends_with("|" + want):
					clips[want] = s
					# Attack/Death are one-shots played via play_once(); looping
					# them would replay the bite/death pose forever.
					if want in ["Idle", "Walk", "Gallop", "Eating", "Swim", "Run"]:
						player.get_animation(s).loop_mode = Animation.LOOP_LINEAR
					break
		if not clips.has("Attack"):
			for a in player.get_animation_list():
				if str(a).contains("Attack"):
					clips["Attack"] = str(a)
					break
		var start: String = clips.get("Swim", clips.get("Idle", ""))
		if start != "":
			player.play(start)
			player.seek(randf() * 2.0, true)
	animals.append({"node": node, "player": player, "clips": clips, "last": node.global_position, "current": "", "ref": speed_ref, "phase": randf() * 10.0, "hold": 0.0})


# Play a one-off clip (Attack, Death, …) and keep it for `seconds` before the
# speed-driven idle/walk/gallop selection resumes.
func play_once(node: Node3D, clip_key: String, seconds: float) -> void:
	for a in animals:
		if a.node == node and a.player != null and a.clips.has(clip_key):
			a.current = a.clips[clip_key]
			a.hold = seconds
			a.player.play(a.current, 0.1)
			a.player.speed_scale = 1.0
			return


# Wave 4 Task 5: a mountain wolf (Quaternius Wolf.glb; its clips are Idle,
# Walk, Gallop, Attack, Death, Gallop_Jump, Idle_HitReact_*, Eating). Returns
# the model's Skeleton3D so the wolf can add its howl pose, or null.
func add_wolf(node: Node3D, length: float, tint: Color, speed_ref: float) -> Skeleton3D:
	add(node, "Wolf", length, tint, speed_ref)
	for a in animals:
		if a.node == node:
			a.clips.erase("Eating") # a hunting wolf standing still must not graze
			a["backward_ok"] = true # its model faces the node's +Z: a backward step plays Walk reversed
	var model := node.get_node_or_null("Realistic Wolf")
	if model == null:
		return null
	for mi in model.find_children("", "MeshInstance3D", true, false):
		(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var skels := model.find_children("", "Skeleton3D", true, false)
	return skels[0] if not skels.is_empty() else null


func remove(node: Node3D) -> void:
	animals = animals.filter(func(a): return a.node != node)


func _finish_mesh(mi: MeshInstance3D, model_name: String, tint: Color) -> void:
	var mesh := mi.mesh as ArrayMesh
	if mesh == null:
		return
	var out := ArrayMesh.new()
	var box := mesh.get_aabb()
	var tile := maxf(box.size.x, maxf(box.size.y, box.size.z)) / 18.0
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		for ci in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
			arrays[ci] = null
		# weld flat-shaded normals into smooth ones for a softer, furred look
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var nrm: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var sums := {}
		for v in verts.size():
			var key := verts[v].snapped(Vector3.ONE * 1e-5)
			sums[key] = sums.get(key, Vector3.ZERO) + nrm[v]
		for v in verts.size():
			nrm[v] = (sums[verts[v].snapped(Vector3.ONE * 1e-5)] as Vector3).normalized()
		arrays[Mesh.ARRAY_NORMAL] = nrm
		arrays[Mesh.ARRAY_TANGENT] = null
		var flags := mesh.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(s), arrays, [], {}, flags)
		var src := mesh.surface_get_material(s) as BaseMaterial3D
		var c := (src.albedo_color if src != null else Color(0.5, 0.45, 0.4)) * tint
		out.surface_set_material(s, _fur(c, tile, model_name.begins_with("Fish")))
		out.surface_set_name(s, src.resource_name if src != null else "") # e.g. Wolf.gd finds "Eyes_Black"
	mi.mesh = out


# A textured Meshy body keeps its texture; the tint (meant for the flat
# Quaternius colours, up to 2x) only shades it a little: normalised, half strength.
func _finish_meshy(mi: MeshInstance3D, tint: Color) -> void:
	mi.set_meta("realism_keep", true)
	var top := maxf(tint.r, maxf(tint.g, tint.b))
	var t := Color(tint.r / top, tint.g / top, tint.b / top) if top > 0.0 else Color.WHITE
	t = Color.WHITE.lerp(t, 0.5)
	var mesh := mi.mesh
	for si in mesh.get_surface_count():
		var mat := mesh.surface_get_material(si)
		if mat is BaseMaterial3D:
			mat = mat.duplicate()
			mat.albedo_color = t
			mat.metallic = 0.0
			mat.roughness = 0.85
			mi.set_surface_override_material(si, mat)


func _fur(c: Color, tile: float, wet: bool) -> Material:
	var key := "%s|%.5f|%s" % [c.to_html(), tile, wet]
	if materials.has(key):
		return materials[key]
	var R = realism
	var dark := c.v < 0.12
	var p := {"base": R._adjust(c, 0.72, 0.85), "top": R.FABRIC, "side": R.FABRIC, "tint": 1.0, "tile": tile, "normal": 1.4, "rough": 1.0, "object_space": true, "macro": 0.0}
	if wet:
		p = {"base": R._adjust(c, 0.6, 0.8), "top": R.SKIN, "side": R.SKIN, "tint": 1.0, "tile": tile, "rough": 0.35, "spec": 0.7, "object_space": true, "macro": 0.0}
	elif dark:
		p.rough = 0.6 # hide, horns, hooves, eyes
		p.spec = 0.55
	var m: Material = R._surface(p)
	materials[key] = m
	return m


# ---------------------------------------------------------------- birds & bees

func add_egret(node: Node3D) -> void:
	if node == null:
		return
	_hide_original(node)
	var parts := {"body": Geo.new(), "beak": Geo.new(), "legs": Geo.new()}
	var body: Geo = parts.body
	body.ellipsoid(Vector3(0.0, 0.0, 0.0), Vector3(0.11, 0.1, 0.24))
	body.ring_loft([
		[Vector3(0.0, 0.04, 0.18), Vector3(0.05, 0.0, 0.0), Vector3(0.0, 0.05, 0.0)],
		[Vector3(0.0, 0.14, 0.26), Vector3(0.032, 0.0, 0.0), Vector3(0.0, 0.0, 0.032)],
		[Vector3(0.0, 0.22, 0.22), Vector3(0.026, 0.0, 0.0), Vector3(0.0, 0.0, 0.026)],
		[Vector3(0.0, 0.3, 0.28), Vector3(0.024, 0.0, 0.0), Vector3(0.0, 0.0, 0.024)]], false, false)
	body.ellipsoid(Vector3(0.0, 0.31, 0.3), Vector3(0.035, 0.035, 0.05))
	(parts.beak as Geo).ring_loft([[Vector3(0.0, 0.305, 0.34), Vector3(0.012, 0.0, 0.0), Vector3(0.0, 0.01, 0.0)], [Vector3(0.0, 0.3, 0.45), Vector3(0.002, 0.0, 0.0), Vector3(0.0, 0.002, 0.0)]], true, true)
	for side in [-1.0, 1.0]:
		(parts.legs as Geo).ring_loft([[Vector3(side * 0.03, -0.05, -0.15), Vector3(0.008, 0.0, 0.0), Vector3(0.0, 0.008, 0.0)], [Vector3(side * 0.03, -0.07, -0.48), Vector3(0.006, 0.0, 0.0), Vector3(0.0, 0.006, 0.0)]], true, true)
	var mesh := ArrayMesh.new()
	var colours := {"body": Color(0.93, 0.93, 0.9), "beak": Color(0.85, 0.66, 0.2), "legs": Color(0.12, 0.11, 0.1)}
	for key in parts:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, (parts[key] as Geo).to_arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, realism._surface({"base": colours[key], "top": realism.PAINT, "side": realism.PAINT, "tint": 1.0, "rough": 0.9, "object_space": true, "tile": 0.3, "macro": 0.0}))
	var root := Node3D.new()
	root.name = "Egret"
	root.scale = Vector3.ONE / maxf(node.scale.x, 0.01)
	node.add_child(root)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.set_meta("realism_animal", true)
	root.add_child(mi)
	var wings: Array = []
	for side in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.position = Vector3(side * 0.08, 0.05, 0.04)
		root.add_child(pivot)
		var w := MeshInstance3D.new()
		w.mesh = _wing_mesh(side)
		w.set_meta("realism_animal", true)
		w.material_override = _feather_material()
		pivot.add_child(w)
		wings.append(pivot)
	# folded wings (Task 5 fix round 1): feathered shells hugging each flank,
	# shown instead of the spread wing when the bird lies dead on the ground
	var folds: Array = []
	for side in [-1.0, 1.0]:
		var fold := MeshInstance3D.new()
		fold.name = "WingFolded"
		fold.mesh = _fold_mesh(side)
		fold.set_meta("realism_animal", true)
		fold.material_override = _feather_material()
		fold.visible = false
		root.add_child(fold)
		folds.append(fold)
	fliers.append({"wings": wings, "folds": folds, "phase": randf() * 10.0, "rate": 5.5 + randf() * 1.5, "amp": 38.0, "bird": node})


# Archery (wave 3b Task 5): how a bird's wings move while Archery.gd drives
# it. "fall" = shot, tumbling down with the wings flailing up; "down" = lying
# on the ground with the wings limp and half-spread; "flee" = scattered by a
# passing arrow, beating hard to climb away; "" = back to the normal flap.
var bird_states := {}

func set_bird_state(node: Node3D, state: String) -> void:
	if state == "":
		bird_states.erase(node)
	else:
		bird_states[node] = state


# An egret wing (Task 5 fix round 1: was a flat single-sided fan). A 10 × 5
# grid over the old planform — broad arm, swept hand, rounded tip — arched
# into an aerofoil: a cambered upper surface over a flatter underside, thick
# at the leading edge and thinning to the trailing feathers, with a closed
# leading edge and tip. UV.x runs root → tip and UV.y trailing → leading, as
# the feather shader's vanes and dark trailing edge expect.
const WING_S := 10
const WING_C := 5

func _wing_outline(s: float) -> Vector2:
	# leading- and trailing-edge z at span fraction s (root 0 → tip 1)
	var le_k := [[0.0, 0.12], [0.47, 0.10], [0.86, 0.03], [1.0, -0.03]]
	var te_k := [[0.0, -0.14], [0.42, -0.18], [0.86, -0.14], [1.0, -0.05]]
	return Vector2(_piecewise(le_k, s), _piecewise(te_k, s))


func _piecewise(keys: Array, x: float) -> float:
	for i in range(1, keys.size()):
		if x <= keys[i][0]:
			var t: float = (x - keys[i - 1][0]) / maxf(0.0001, keys[i][0] - keys[i - 1][0])
			return lerpf(keys[i - 1][1], keys[i][1], t)
	return keys[keys.size() - 1][1]


func _wing_point(side: float, s: float, c: float, upper: bool) -> Vector3:
	var edge := _wing_outline(s)
	var z := lerpf(edge.x, edge.y, c)
	var camber := 0.028 * sin(PI * pow(c, 0.8)) * (1.0 - 0.55 * s) + 0.018 * s * s
	var thick := 0.013 * (1.0 - 0.7 * s) * pow(1.0 - c, 1.3) + 0.0008
	var y := camber + thick * 0.5 if upper else camber * 0.55 - thick * 0.5
	return Vector3(side * 0.72 * s, y, z)


func _wing_mesh(side: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
		for v in [[a, ua], [b, ub], [c, uc], [b, ub], [d, ud], [c, uc]]:
			st.set_uv(v[1])
			st.add_vertex(v[0])
	for i in WING_S:
		var s0 := float(i) / WING_S
		var s1 := float(i + 1) / WING_S
		for j in WING_C:
			var c0 := float(j) / WING_C
			var c1 := float(j + 1) / WING_C
			var uv00 := Vector2(s0, 1.0 - c0)
			var uv10 := Vector2(s1, 1.0 - c0)
			var uv01 := Vector2(s0, 1.0 - c1)
			var uv11 := Vector2(s1, 1.0 - c1)
			# upper and lower skins, wound opposite ways
			quad.call(_wing_point(side, s0, c0, true), _wing_point(side, s1, c0, true), _wing_point(side, s0, c1, true), _wing_point(side, s1, c1, true), uv00, uv10, uv01, uv11)
			quad.call(_wing_point(side, s0, c0, false), _wing_point(side, s0, c1, false), _wing_point(side, s1, c0, false), _wing_point(side, s1, c1, false), uv00, uv01, uv10, uv11)
		# closed leading edge
		var uvl0 := Vector2(s0, 1.0)
		var uvl1 := Vector2(s1, 1.0)
		quad.call(_wing_point(side, s0, 0.0, false), _wing_point(side, s1, 0.0, false), _wing_point(side, s0, 0.0, true), _wing_point(side, s1, 0.0, true), uvl0, uvl1, uvl0, uvl1)
	# closed tip
	for j in WING_C:
		var c0 := float(j) / WING_C
		var c1 := float(j + 1) / WING_C
		quad.call(_wing_point(side, 1.0, c0, true), _wing_point(side, 1.0, c1, true), _wing_point(side, 1.0, c0, false), _wing_point(side, 1.0, c1, false), Vector2(1.0, 1.0 - c0), Vector2(1.0, 1.0 - c1), Vector2(1.0, 1.0 - c0), Vector2(1.0, 1.0 - c1))
	st.index()
	st.generate_normals()
	return st.commit()


# A folded wing: a feathered shell hugging one flank of the egret's body
# (ellipsoid 0.11 × 0.1 × 0.24) from the shoulder back, the primaries
# running on past the tail as a tapering blade, with a thickened lower edge.
func _fold_point(side: float, t: float, u: float, outer: bool) -> Vector3:
	var z := lerpf(0.15, -0.42, t)
	var tail := clampf((t - 0.62) / 0.38, 0.0, 1.0)
	var k := sqrt(maxf(0.0, 1.0 - pow(minf(absf(z), 0.24) / 0.25, 2.0)))
	k = lerpf(maxf(k, 0.3), 0.22, tail)
	var phi := lerpf(lerpf(0.3, 0.55, tail), lerpf(1.5, 0.95, tail), u)
	var grow := 1.07 + (0.035 if outer else 0.0) * (1.0 - 0.6 * tail)
	var y_lift := 0.012 + 0.03 * tail
	return Vector3(side * 0.11 * grow * k * sin(phi), 0.1 * grow * k * cos(phi) + y_lift, z)


func _fold_mesh(side: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n_t := 12
	var n_u := 6
	var quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
		for v in [[a, ua], [b, ub], [c, uc], [b, ub], [d, ud], [c, uc]]:
			st.set_uv(v[1])
			st.add_vertex(v[0])
	for i in n_t:
		var t0 := float(i) / n_t
		var t1 := float(i + 1) / n_t
		for j in n_u:
			var u0 := float(j) / n_u
			var u1 := float(j + 1) / n_u
			var a := Vector2(u0, 1.0 - t0)
			var b := Vector2(u0, 1.0 - t1)
			var c := Vector2(u1, 1.0 - t0)
			var d := Vector2(u1, 1.0 - t1)
			quad.call(_fold_point(side, t0, u0, true), _fold_point(side, t1, u0, true), _fold_point(side, t0, u1, true), _fold_point(side, t1, u1, true), a, b, c, d)
			quad.call(_fold_point(side, t0, u0, false), _fold_point(side, t0, u1, false), _fold_point(side, t1, u0, false), _fold_point(side, t1, u1, false), a, c, b, d)
		# the lower edge, where the wing's thickness shows
		quad.call(_fold_point(side, t0, 1.0, true), _fold_point(side, t1, 1.0, true), _fold_point(side, t0, 1.0, false), _fold_point(side, t1, 1.0, false), Vector2(1.0, 1.0 - t0), Vector2(1.0, 1.0 - t1), Vector2(1.0, 1.0 - t0), Vector2(1.0, 1.0 - t1))
	st.index()
	st.generate_normals()
	return st.commit()


var feather: ShaderMaterial

func _feather_material() -> ShaderMaterial:
	if feather == null:
		feather = ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = """shader_type spatial;
render_mode cull_disabled, diffuse_burley;
void fragment() {
	// primaries: parallel feather vanes toward the trailing edge
	float vane = 0.5 + 0.5 * sin((UV.x * 22.0 + UV.y * 3.0) * 3.14159);
	float edge = smoothstep(0.0, 0.25, UV.y);
	vec3 c = vec3(0.92, 0.92, 0.89) * mix(0.8, 1.0, vane * edge);
	c = mix(c * 0.85, c, smoothstep(0.1, 0.6, UV.y));
	// the gaps between individual flight feathers, and a faint shaft down each
	float f = fract(UV.x * 11.0 + UV.y * 1.6);
	c *= mix(0.74, 1.0, smoothstep(0.0, 0.09, min(f, 1.0 - f)));
	c *= mix(0.9, 1.0, smoothstep(0.0, 0.03, abs(f - 0.5)));
	ALBEDO = c;
	ROUGHNESS = 0.85;
	BACKLIGHT = c * 0.6;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}
"""
		feather.shader = sh
	return feather


func add_bee(node: Node3D) -> void:
	if node == null:
		return
	_hide_original(node)
	var g := Geo.new()
	var head := Geo.new()
	g.ellipsoid(Vector3(0, 0, -0.006), Vector3(0.0045, 0.0045, 0.0075))
	head.ellipsoid(Vector3(0, 0.001, 0.006), Vector3(0.004, 0.004, 0.004))
	head.ellipsoid(Vector3(0, 0.0, 0.0105), Vector3(0.003, 0.0032, 0.0028))
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, g.to_arrays())
	mesh.surface_set_material(0, _bee_stripes())
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, head.to_arrays())
	mesh.surface_set_material(1, realism._surface({"base": Color(0.2, 0.14, 0.08), "top": realism.FABRIC, "side": realism.FABRIC, "tint": 1.0, "object_space": true, "tile": 0.004, "macro": 0.0}))
	var root := Node3D.new()
	root.name = "Bee"
	root.scale = Vector3.ONE * 2.2 / maxf(node.scale.x, 0.01)
	node.add_child(root)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.set_meta("realism_animal", true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	var wings: Array = []
	for side in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.position = Vector3(side * 0.003, 0.004, 0.002)
		root.add_child(pivot)
		var w := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.012, 0.006)
		q.center_offset = Vector3(side * 0.006, 0.0, 0.0)
		w.mesh = q
		w.rotation_degrees.x = -90.0
		w.material_override = _glass_wing()
		w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		w.set_meta("realism_animal", true)
		pivot.add_child(w)
		wings.append(pivot)
	fliers.append({"wings": wings, "phase": randf() * 10.0, "rate": 60.0, "amp": 50.0})


var bee_body: ShaderMaterial
var bee_wing: StandardMaterial3D

func _bee_stripes() -> ShaderMaterial:
	if bee_body == null:
		bee_body = ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = """shader_type spatial;
varying vec3 v;
void vertex() { v = VERTEX; }
void fragment() {
	float band = step(0.5, fract((v.z + 0.02) * 260.0));
	ALBEDO = mix(vec3(0.03, 0.025, 0.02), vec3(0.78, 0.55, 0.08), band);
	ROUGHNESS = 0.7;
}
"""
		bee_body.shader = sh
	return bee_body


func _glass_wing() -> StandardMaterial3D:
	if bee_wing == null:
		bee_wing = StandardMaterial3D.new()
		bee_wing.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bee_wing.albedo_color = Color(0.85, 0.9, 0.95, 0.28)
		bee_wing.roughness = 0.1
		bee_wing.cull_mode = BaseMaterial3D.CULL_DISABLED
	return bee_wing


# ---------------------------------------------------------------- driving

func update(delta: float, time: float) -> void:
	if delta <= 0.0:
		return
	for a in animals:
		var node: Node3D = a.node
		if not is_instance_valid(node):
			continue
		var p := node.global_position
		var speed := Vector2(p.x - a.last.x, p.z - a.last.z).length() / delta
		a["prev"] = a.last
		a.last = p
		var player: AnimationPlayer = a.player
		if player == null:
			continue
		if a.hold > 0.0:
			a.hold -= delta
			continue
		var clips: Dictionary = a.clips
		var want := ""
		var rate := 1.0
		if clips.has("Swim"):
			want = clips.Swim
			rate = clampf(0.6 + speed, 0.6, 2.0)
		elif speed > a.ref * 2.2 and clips.has("Gallop"):
			want = clips.Gallop
			rate = clampf(speed / (a.ref * 3.0), 0.7, 1.6)
		elif speed > a.ref * 2.2 and clips.has("Run"):
			want = clips.Run
		elif speed > 0.08 and clips.has("Walk"):
			want = clips.Walk
			rate = clampf(speed / a.ref, 0.5, 1.8)
			# stepping back (wolves: Sói đầu đàn giving ground while it faces
			# the player): the walk cycle runs backwards, so the paws push
			# the body back instead of striding forward in place
			if a.get("backward_ok", false):
				var step := Vector3(p.x - a.prev.x, 0.0, p.z - a.prev.z)
				var fwd := node.global_basis.z
				fwd.y = 0.0
				if step.length() > 0.0001 and fwd.length() > 0.01 and step.normalized().dot(fwd.normalized()) < -0.5:
					rate = -rate
		else:
			var grazing := fmod(time + a.phase, 14.0) > 8.0 and clips.has("Eating")
			want = clips.get("Eating") if grazing else clips.get("Idle", "")
		if want != "" and want != a.current:
			a.current = want
			player.play(want, 0.3)
		player.speed_scale = rate
	fliers = fliers.filter(func(f): return f.wings.any(func(w): return is_instance_valid(w)))
	for f in fliers:
		var flap: float = sin(time * f.rate + f.phase) * f.amp
		var bird_state := str(bird_states.get(f.get("bird"), ""))
		match bird_state:
			"fall": # flailing: wings thrown up (a +z roll lowers the tips), fluttering fast and irregular
				flap = -(62.0 + sin(time * 23.0 + f.phase) * 22.0 + sin(time * 37.0) * 8.0)
			"flee": # hard, fast beats to climb away
				flap = sin(time * f.rate * 1.9 + f.phase) * f.amp * 1.25
		var folds: Array = f.get("folds", [])
		var i := 0
		for w in f.wings:
			if not is_instance_valid(w):
				continue
			var pivot := w as Node3D
			if bird_state == "down":
				# Lying on its left (-X) side (Archery rolls the body 90°): the
				# upper (+X) wing is folded against the body (its shell shows),
				# the lower one lies half-spread on the grass, stretched out
				# along the ground over the back and swept toward the tail.
				pivot.visible = i == 0
				pivot.rotation_degrees = Vector3(-28.0, 0.0, -90.0)
			else:
				pivot.visible = true
				pivot.rotation_degrees = Vector3(0.0, 0.0, flap if i == 0 else -flap)
			if i < folds.size() and is_instance_valid(folds[i]):
				(folds[i] as Node3D).visible = bird_state == "down" and i == 1
			i += 1
