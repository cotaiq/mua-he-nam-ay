extends RefCounted
# A hole through the mountain heightfield (RealismMountains) where a cave's
# mouth passes through the cliff: Hang Dơi's recipe (game/mountain/Cave.gd
# _cut_terrain + _cell_blocks) made reusable for any cave.
#
# The hole is an elliptic tube along dir2 (horizontal), from span.x to span.y
# metres past `origin`; its cross-section has half width half_w, half height
# half_h and its centre 0.55 * half_h above origin. Drawing: the touched
# terrain chunks get their own copy of the mountain material compiled with
# CAVE_HOLE (realism_mountain.gdshader discards the fragments inside the
# tube, double-sided so the rim reads from inside the mouth). Collision: the
# touched chunks' HeightMapShape3D is rebuilt as a ConcavePolygonShape3D
# without the heightfield cells whose surface rises into the tube's walkable
# volume. The cave's own mesh and collision fill the hole.

const CHUNK: int = preload("res://RealismMountains.gd").CHUNK
const K_CUT := 0.55 # the ellipse centre stands this many half-heights above origin
const FLOOR_CLEAR := 0.5 # terrain this close above origin is at floor level: harmless


# Cuts the hole; returns the number of heightfield cells taken out of the
# terrain's collision.
static func cut(mtn, origin: Vector3, dir2: Vector2, half_w: float, half_h: float, span: Vector2, wobble: float) -> int:
	if mtn == null or mtn.root == null or mtn.heights.is_empty():
		return 0
	var root: Node = mtn.root
	var d := dir2.normalized()
	var side := Vector2(-d.y, d.x) # the shader's lateral axis: vec2(-cave_dir.y, cave_dir.x)
	var o2 := Vector2(origin.x, origin.z)
	# the ground plan the hole covers (plus a margin for the cell test)
	var box := Rect2(o2 + d * span.x, Vector2.ZERO)
	for s in [span.x, span.y + 1.0]:
		for l in [-half_w - 2.0, half_w + 2.0]:
			box = box.expand(o2 + d * float(s) + side * float(l))
	# terrain cells whose surface enters the tube's walkable volume
	var removed := {}
	for gz in range(floori(box.position.y - mtn.z0), ceili(box.end.y - mtn.z0) + 1):
		for gx in range(floori(box.position.x - mtn.x0), ceili(box.end.x - mtn.x0) + 1):
			if gx < 0 or gz < 0 or gx >= mtn.n - 1 or gz >= mtn.n - 1:
				continue
			if _cell_blocks(mtn, gx, gz, origin, d, side, half_w, half_h, span):
				removed[Vector2i(gx, gz)] = true
	# visuals: a private copy of the mountain material with the hole
	var hole_mat: ShaderMaterial = mtn.material.duplicate()
	var sh := Shader.new()
	sh.code = mtn.material.shader.code.replace("shader_type spatial;", "shader_type spatial;\n#define CAVE_HOLE").replace("depth_draw_opaque;", "depth_draw_opaque, cull_disabled;")
	hole_mat.shader = sh
	hole_mat.set_shader_parameter("cave_origin", origin)
	hole_mat.set_shader_parameter("cave_dir", d)
	hole_mat.set_shader_parameter("cave_hole", Vector3(half_w, half_h, K_CUT * half_h))
	hole_mat.set_shader_parameter("cave_wobble", wobble)
	hole_mat.set_shader_parameter("cave_span", span)
	hole_mat.set_meta("terrain_hole", origin) # hole_material() finds it by this
	var hole_box := Rect2(o2, Vector2.ZERO)
	for s in [span.x, span.y]:
		for l in [-half_w - 2.0, half_w + 2.0]:
			hole_box = hole_box.expand(o2 + d * float(s) + side * float(l))
	var ground: Node = root.get_node_or_null("Mountain ground")
	var chunk := float(CHUNK)
	if ground != null:
		for mi in ground.get_children():
			if not (mi is MeshInstance3D):
				continue
			var p: Vector3 = mi.position
			if not Rect2(Vector2(p.x, p.z), Vector2(chunk, chunk)).intersects(hole_box):
				continue
			if mi.material_override != mtn.material:
				# one hole per chunk: the shader has a single set of cave_* uniforms
				push_warning("TerrainHole: %s already has a hole of its own; left as it is" % mi.name)
				continue
			mi.material_override = hole_mat
	# collision: rebuild the touched chunks without the removed cells
	var bodies: Node = root.get_node_or_null("Mountain collision")
	if bodies == null:
		return removed.size()
	var touched := {}
	for cell in removed:
		touched[Vector2i(int(cell.x) / CHUNK, int(cell.y) / CHUNK)] = true
	for ck in touched:
		var node: Node = bodies.get_node_or_null("Mountain body %d,%d" % [ck.x, ck.y])
		if node == null or node.get_child_count() == 0:
			continue
		var cs: CollisionShape3D = node.get_child(0)
		var gone: Dictionary = node.get_meta("removed_cells", {})
		if not (cs.shape is HeightMapShape3D) and gone.is_empty():
			# rebuilt by someone else (Hang Dơi) who did not record its cells
			push_warning("TerrainHole: %s was already rebuilt elsewhere; collision left as it is" % node.name)
			continue
		for cell in removed:
			if Vector2i(int(cell.x) / CHUNK, int(cell.y) / CHUNK) == ck:
				gone[cell] = true
		node.set_meta("removed_cells", gone)
		var faces := PackedVector3Array()
		var off: Vector3 = cs.position
		for j in CHUNK:
			for i in CHUNK:
				var gx: int = ck.x * CHUNK + i
				var gz: int = ck.y * CHUNK + j
				if gone.has(Vector2i(gx, gz)):
					continue
				var h00: float = mtn.heights[gz * mtn.n + gx]
				var h10: float = mtn.heights[gz * mtn.n + gx + 1]
				var h01: float = mtn.heights[(gz + 1) * mtn.n + gx]
				var h11: float = mtn.heights[(gz + 1) * mtn.n + gx + 1]
				var x: float = mtn.x0 + gx
				var z: float = mtn.z0 + gz
				var p00 := Vector3(x, h00, z) - off
				var p10 := Vector3(x + 1.0, h10, z) - off
				var p01 := Vector3(x, h01, z + 1.0) - off
				var p11 := Vector3(x + 1.0, h11, z + 1.0) - off
				faces.append_array([p00, p10, p01, p10, p11, p01])
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		cs.shape = shape
	return removed.size()


# True when the terrain surface in heightfield cell (gx, gz) rises into the
# tube's walkable volume (it would block the entrance). The cliff behind a
# waterfall can climb 30 m within one cell, so each sample takes the height
# range a quarter cell around it rather than a single height.
static func _cell_blocks(mtn, gx: int, gz: int, origin: Vector3, d: Vector2, side: Vector2, half_w: float, half_h: float, span: Vector2) -> bool:
	var a := half_w + 0.25
	var b := half_h + 0.25
	var yc := origin.y + K_CUT * half_h
	for sj in 5:
		for si in 5:
			var x: float = mtn.x0 + gx + float(si) * 0.25
			var z: float = mtn.z0 + gz + float(sj) * 0.25
			var rel := Vector2(x - origin.x, z - origin.z)
			var sa := rel.dot(d)
			if sa < span.x + 0.2 or sa > span.y + 1.0:
				continue
			var l := rel.dot(side)
			if absf(l) >= a:
				continue
			var reach := b * sqrt(1.0 - (l / a) * (l / a))
			var lo := maxf(yc - reach, origin.y + FLOOR_CLEAR)
			var hi := yc + reach
			if lo >= hi:
				continue
			var h0 := INF
			var h1 := -INF
			for q in [Vector2(0.0, 0.0), Vector2(-0.125, -0.125), Vector2(0.125, -0.125), Vector2(-0.125, 0.125), Vector2(0.125, 0.125)]:
				var h: float = mtn.height(x + q.x, z + q.y)
				h0 = minf(h0, h)
				h1 = maxf(h1, h)
			if h1 >= lo and h0 <= hi:
				return true
	return false


# The hole material cut() made at `origin` (on the "Mountain ground" chunks),
# or null.
static func hole_material(mtn, origin: Vector3) -> ShaderMaterial:
	if mtn == null or mtn.root == null:
		return null
	var ground: Node = mtn.root.get_node_or_null("Mountain ground")
	if ground == null:
		return null
	for mi in ground.get_children():
		if mi is MeshInstance3D and mi.material_override is ShaderMaterial:
			var m: ShaderMaterial = mi.material_override
			if m.has_meta("terrain_hole") and (m.get_meta("terrain_hole") as Vector3).is_equal_approx(origin):
				return m
	return null


# Copies every uniform of the mountain material onto a hole material except
# the hole's own cave_* ones: the terrain's dressing (ValleyDressing's
# wet_spot, ValleyForest's forest_tex/forest_span, Cave's mask upload...) is
# set on mtn.material after the hole is cut. Returns how many changed.
static func sync(mtn, hole_mat: ShaderMaterial) -> int:
	if mtn == null or mtn.material == null or mtn.material.shader == null or hole_mat == null:
		return 0
	var changed := 0
	for u in mtn.material.shader.get_shader_uniform_list():
		var n: String = u.name
		if n.begins_with("cave_"):
			continue
		var v = mtn.material.get_shader_parameter(n)
		var cur = hole_mat.get_shader_parameter(n)
		if typeof(v) != typeof(cur) or v != cur:
			hole_mat.set_shader_parameter(n, v)
			changed += 1
	return changed
