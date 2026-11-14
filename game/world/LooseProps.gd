extends Node3D
# The village's loose objects (jars, baskets, stools, chairs, buckets, crates,
# pots ...), cut out of the merged meshes they were exported in so the
# techniques can knock them over and break them. The list is baked by
# tools/BakeLooseProps.gd into assets/loose_props.json (node path, surface,
# triangle numbers). At start each object's triangles leave its merged
# surface and become its own MeshInstance3D under a frozen RigidBody3D (a box
# the size of the object, on layer 1: the child bumps into it as before; the
# static boxes that stood in for it in scene.json / prop_colliders.json are
# removed). SkillForces calls push(): the object wakes up and is thrown; a
# small one hit hard (BREAK_AT) shatters into pieces that fly apart and fade.

const FILE := "res://assets/loose_props.json"
const BREAK_AT := 0.62
const BREAK_FRAIL := 0.3 # a light thing (a vase, a basket of eggs) gives way to a hard swing
const FRAIL_MASS := 6.0
const SMALL := 0.85 # m: anything up to this across and tall can break
const PIECE_LIFE := 7.0
const MAX_PIECES := 60
const PROP_MASK := 1 | (1 << 18) | (1 << 20)
const CERAMIC := ["chum_nuoc", "noi_dat"] # clay: they shatter, they don't crack

var game
var props: Array = [] # {body, mesh, size: Vector3, mass, breakable, broken}
var _pieces: Array = [] # {body, left}
var _by_body := {} # RigidBody3D -> prop entry, for projectile hits
var removed_boxes := 0


func setup(g) -> Node3D:
	game = g
	name = "LooseProps"
	for a in OS.get_cmdline_user_args():
		if a == "--no-loose":
			return self
	if str(OS.get_cmdline_args()).contains("BakeLooseProps") or str(OS.get_cmdline_args()).contains("AuditCollision"):
		return self # the bake and the audit must see the meshes whole
	if not FileAccess.file_exists(FILE):
		return self
	var data = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	if not (data is Dictionary):
		return self
	var t0 := Time.get_ticks_msec()
	_build(data.get("props", []))
	print("LOOSE PROPS: %d objects cut loose, %d stand-in boxes removed, in %d ms" % [props.size(), removed_boxes, Time.get_ticks_msec() - t0])
	return self


func _build(list: Array) -> void:
	# group by mesh node + surface
	var by_node := {}
	for e in list:
		var path := str(e.path)
		# never cut triangles out of LOD shells or drivable vehicles: those
		# meshes belong to other systems (Vehicles, CityLife, Impostors)
		if "/Lod" in path or "Vehicles/" in path or "City_bus" in path:
			continue
		if not by_node.has(path):
			by_node[path] = {}
		var key := path
		var per_s: Dictionary = by_node[key]
		var s := int(e.s)
		if not per_s.has(s):
			per_s[s] = []
		(per_s[s] as Array).append(e)
	var made: Array = []
	for path in by_node:
		var m := game.get_node_or_null(NodePath(path)) as MeshInstance3D
		if m == null or not (m.mesh is ArrayMesh):
			continue
		var am: ArrayMesh = m.mesh
		var xf := m.global_transform
		var nb := xf.basis.inverse().transposed()
		var cut := {} # surface -> {triangle: true}
		var surf_arrays := {}
		for s in by_node[path]:
			if s >= am.get_surface_count():
				continue
			var arr := am.surface_get_arrays(s)
			surf_arrays[s] = arr
			var gone := {}
			var mat: Material = m.get_active_material(s)
			for e in by_node[path][s]:
				var o := _make(arr, e, xf, nb, mat)
				if o.is_empty():
					continue
				for t in e.tris:
					gone[int(t)] = true
				made.append(o)
			cut[s] = gone
		if cut.is_empty():
			continue
		# the merged mesh again, without the objects' triangles
		var nm := ArrayMesh.new()
		var overrides: Array = []
		for s in am.get_surface_count():
			overrides.append(m.get_surface_override_material(s))
			var arr2: Array = surf_arrays[s] if surf_arrays.has(s) else am.surface_get_arrays(s)
			if cut.has(s):
				var idx = arr2[Mesh.ARRAY_INDEX]
				var keep := PackedInt32Array()
				var n: int = idx.size() if idx != null else (arr2[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
				for t in n / 3:
					if not cut[s].has(t):
						if idx != null:
							keep.append(idx[t * 3])
							keep.append(idx[t * 3 + 1])
							keep.append(idx[t * 3 + 2])
						else:
							keep.append(t * 3)
							keep.append(t * 3 + 1)
							keep.append(t * 3 + 2)
				if keep.is_empty():
					keep = PackedInt32Array([0, 0, 0]) # a degenerate triangle keeps the surface (and its override) in place
				arr2[Mesh.ARRAY_INDEX] = keep
			nm.add_surface_from_arrays(am.surface_get_primitive_type(s), arr2)
			nm.surface_set_material(s, am.surface_get_material(s))
			nm.surface_set_name(s, am.surface_get_name(s))
		m.mesh = nm
		for s in overrides.size():
			if overrides[s] != null:
				m.set_surface_override_material(s, overrides[s])
	for o in made:
		add_child(o.body)
		o.body.global_position = o.base
		_fill_under(o)
		props.append(o)
		_by_body[o.body] = o
	_remove_stand_ins()


# One object: its triangles re-indexed into a mesh around its foot.
# A standing object cut out without its legs (the school yard's bench seats,
# 11 cm over the slab): its box floated, and the child's capsule rode up onto
# its edge. While it stands, a box fills the gap down to the ground under it
# (up to UNDER_MAX); it goes when the object is knocked loose.
const UNDER_MAX := 0.45


func _fill_under(o: Dictionary) -> void:
	if game == null or not game.has_method("_ground_height"):
		return
	var base: Vector3 = o.base
	var size: Vector3 = o.size
	var g: float = game._ground_height(base.x, base.z, base.y + 0.05)
	var gap := base.y - g
	if gap < 0.05 or gap > UNDER_MAX:
		return
	var cs := CollisionShape3D.new()
	cs.name = "Underside"
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(size.x, 0.08) * 0.92, gap, maxf(size.z, 0.08) * 0.92)
	cs.shape = box
	cs.position = Vector3(0.0, -gap * 0.5, 0.0)
	(o.body as Node).add_child(cs)


func _make(arr: Array, e: Dictionary, xf: Transform3D, nb: Basis, mat: Material) -> Dictionary:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx = arr[Mesh.ARRAY_INDEX]
	var nrm = arr[Mesh.ARRAY_NORMAL]
	var tan = arr[Mesh.ARRAY_TANGENT]
	var col = arr[Mesh.ARRAY_COLOR]
	var uv = arr[Mesh.ARRAY_TEX_UV]
	var uv2 = arr[Mesh.ARRAY_TEX_UV2]
	var remap := {}
	var pv := PackedVector3Array()
	var pn := PackedVector3Array()
	var pt := PackedFloat32Array()
	var pc := PackedColorArray()
	var pu := PackedVector2Array()
	var pu2 := PackedVector2Array()
	var pi := PackedInt32Array()
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for t in e.tris:
		for k in 3:
			var vi: int = idx[int(t) * 3 + k] if idx != null else int(t) * 3 + k
			if vi >= v.size():
				return {}
			if not remap.has(vi):
				remap[vi] = pv.size()
				var w := xf * v[vi]
				lo = lo.min(w)
				hi = hi.max(w)
				pv.append(w)
				if nrm != null:
					pn.append((nb * (nrm as PackedVector3Array)[vi]).normalized())
				if tan != null:
					var tv := Vector3(tan[vi * 4], tan[vi * 4 + 1], tan[vi * 4 + 2])
					tv = (xf.basis * tv).normalized()
					pt.append_array([tv.x, tv.y, tv.z, tan[vi * 4 + 3]])
				if col != null:
					pc.append((col as PackedColorArray)[vi])
				if uv != null:
					pu.append((uv as PackedVector2Array)[vi])
				if uv2 != null:
					pu2.append((uv2 as PackedVector2Array)[vi])
			pi.append(remap[vi])
	var base := Vector3((lo.x + hi.x) * 0.5, lo.y, (lo.z + hi.z) * 0.5)
	for i in pv.size():
		pv[i] -= base
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = pv
	out[Mesh.ARRAY_INDEX] = pi
	if nrm != null:
		out[Mesh.ARRAY_NORMAL] = pn
	if tan != null:
		out[Mesh.ARRAY_TANGENT] = pt
	if col != null:
		out[Mesh.ARRAY_COLOR] = pc
	if uv != null:
		out[Mesh.ARRAY_TEX_UV] = pu
	if uv2 != null:
		out[Mesh.ARRAY_TEX_UV2] = pu2
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	mesh.surface_set_material(0, mat)
	var size := hi - lo
	var body := RigidBody3D.new()
	body.name = "Loose %s" % str(e.path).get_file()
	body.collision_layer = 1
	body.collision_mask = PROP_MASK
	body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	body.freeze = true
	var vol := maxf(size.x, 0.1) * maxf(size.y, 0.1) * maxf(size.z, 0.1)
	body.mass = clampf(vol * 180.0, 1.5, 45.0)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.8
	pm.bounce = 0.1
	body.physics_material_override = pm
	body.angular_damp = 0.8
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(size.x, 0.08), maxf(size.y, 0.08), maxf(size.z, 0.08)) * 0.92
	cs.shape = box
	cs.position = Vector3(0.0, size.y * 0.5, 0.0)
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.set_meta("realism_keep", true)
	body.add_child(mi)
	return {"body": body, "mesh": mi, "size": size, "base": base, "mass": body.mass, "src": str(e.path).get_file(),
		"breakable": maxf(size.x, size.z) <= SMALL and size.y <= SMALL,
		"demolishable": bool(e.get("big", false)), "broken": false,
		"aabb": AABB(lo, size)}


# The static boxes that stood in for these objects (scene.json's collision
# list, prop_colliders.json) would now be invisible walls: off with them.
func _remove_stand_ins() -> void:
	var shapes: Array = []
	var coll = game.scene_root.get_node_or_null("Collision") if game.get("scene_root") != null else null
	if coll != null:
		for b in coll.get_children():
			for c in b.get_children():
				if c is CollisionShape3D and (c as CollisionShape3D).shape is BoxShape3D:
					shapes.append(c)
	var pc = game.get_node_or_null("PropColliders")
	if pc != null:
		for c in pc.find_children("", "CollisionShape3D", true, false):
			if (c as CollisionShape3D).shape is BoxShape3D:
				shapes.append(c)
	for c in shapes:
		var cs := c as CollisionShape3D
		var bsz: Vector3 = (cs.shape as BoxShape3D).size
		var at := cs.global_position
		for o in props:
			var ab: AABB = (o.aabb as AABB).grow(0.12)
			if ab.has_point(at) and bsz.x * bsz.z <= maxf(o.size.x * o.size.z * 2.5, 0.2):
				cs.disabled = true
				removed_boxes += 1
				break


# A technique's shock wave (SkillForces): segment a-b, radius r, strength s.
func push(a: Vector3, b: Vector3, r: float, s: float, dir: Vector3, tags: Dictionary) -> int:
	var n := 0
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	var SF = preload("res://game/world/SkillForces.gd")
	for o in props.duplicate():
		if o.broken or not is_instance_valid(o.body):
			continue
		var body: RigidBody3D = o.body
		var p := body.global_position + Vector3(0.0, o.size.y * 0.5, 0.0)
		var w: float = SF.weight(Vector2(p.x, p.z), a2, b2, r + 0.4)
		if w <= 0.0 or absf(p.y - a.y) > 3.5:
			continue
		if not _clear(a + Vector3(0.0, 0.6, 0.0), p, body):
			continue # behind a wall
		var away: Vector3 = game.skill_forces._away(p, a, b, dir)
		var k := s * w
		if o.get("soft", false):
			# a haystack stays put: it sheds straw and shivers
			if game.get("fx") != null:
				game.fx.straw(p + away * 0.6, clampf(0.6 + k, 0.6, 1.6))
			var mesh_node: Node3D = o.mesh
			var tw := mesh_node.create_tween()
			tw.tween_property(mesh_node, "scale", Vector3(1.0 + 0.06 * k, 1.0 - 0.05 * k, 1.0 + 0.06 * k), 0.08)
			tw.tween_property(mesh_node, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
			n += 1
			continue
		# a heavy thing (a full water jar, a stone mortar) moves less than a basket
		var heft := clampf(pow(8.0 / body.mass, 0.45), 0.2, 1.2)
		var break_at: float = BREAK_FRAIL if body.mass <= FRAIL_MASS else BREAK_AT
		# a demolishable (stall, cart, trough) only breaks under a really heavy
		# blow; otherwise it just topples over like any loose prop
		if (o.breakable and k >= break_at or o.demolishable and k >= break_at * 1.5) and not tags.get("gust", false):
			_shatter(o, away, k)
			n += 1
			continue
		body.freeze = false
		body.sleeping = false
		var under: Node = body.get_node_or_null("Underside")
		if under != null:
			under.queue_free() # thrown: only the object itself flies
		var speed := (2.0 + 5.0 * k) * heft
		var lift := (1.0 + 2.6 * k) * heft
		if tags.get("gust", false):
			lift += 2.0
		# pushed above the middle, so it tips over as it slides
		body.apply_impulse((away * speed + Vector3.UP * lift) * body.mass, body.global_basis * Vector3(0.0, o.size.y * 0.75, 0.0))
		body.angular_velocity += Vector3(away.z, 0.0, -away.x) * (2.0 + 6.0 * k)
		if k > 0.4 and game.get("audio") != null:
			game.audio.play_sfx("basket_slam" if o.demolishable else "stick_hit", p, -9.0, 0.12)
		n += 1
	return n


# Wake a standing prop and drop its underside filler (shared by every hit path).
func _wake(o: Dictionary) -> RigidBody3D:
	var body: RigidBody3D = o.body
	if body.freeze:
		body.freeze = false
		body.sleeping = false
		var under: Node = body.get_node_or_null("Underside")
		if under != null:
			under.queue_free()
	return body


# A vehicle's footprint rolled over the yard: every prop inside it is thrown
# along the travel direction. speed in m/s scales the violence — a motorbike
# shoves baskets aside, a bus coming through the market stalls sends them
# flying (and breaks the fragile ones). Cheap 2D scan, no raycasts: the
# vehicle already owns the space it covers.
func run_over(at: Vector3, fwd: Vector3, half_w: float, half_len: float, speed: float) -> int:
	var n := 0
	var f2 := Vector2(fwd.x, fwd.z)
	if f2.length() < 0.01:
		return 0
	f2 = f2.normalized()
	var r2 := Vector2(-f2.y, f2.x)
	var k := clampf(speed / 9.0, 0.15, 1.8)
	var d := Vector3(f2.x, 0.0, f2.y)
	var loud := false
	for o in props.duplicate():
		if o.broken or not is_instance_valid(o.body):
			continue
		var body: RigidBody3D = o.body
		var rel := Vector2(body.global_position.x - at.x, body.global_position.z - at.z)
		var reach := maxf(half_len, half_w) + maxf(o.size.x, o.size.z) * 0.6 + 1.4
		if rel.length() > reach:
			continue
		var rad := maxf(o.size.x, o.size.z) * 0.5 + 0.35
		if absf(rel.dot(f2)) > half_len + rad or absf(rel.dot(r2)) > half_w + rad:
			continue
		var break_at: float = BREAK_FRAIL if body.mass <= FRAIL_MASS else BREAK_AT
		# vehicles hit harder than a hand: fragile things go at once, stalls
		# and carts only under a real speed
		if (o.breakable and k >= break_at * 1.2) or (o.demolishable and k >= break_at * 2.2):
			_shatter(o, d, k)
			n += 1
			continue
		if o.get("soft", false):
			continue # a haystack just compresses under a wheel
		body = _wake(o)
		var p := body.global_position + Vector3(0.0, o.size.y * 0.5, 0.0)
		body.apply_impulse((d * (4.0 + 9.0 * k) + Vector3.UP * (1.5 + 4.0 * k)) * body.mass,
			body.global_basis * Vector3(0.0, o.size.y * 0.75, 0.0))
		body.angular_velocity += Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 12.0
		var rh := p + d * 0.8
		var rv := d * minf(speed * 0.4, 3.5) + Vector3.UP * 1.2
		body.apply_impulse(rv * body.mass * 0.25, rh - body.global_position)
		if not loud and game.get("audio") != null:
			loud = true
			game.audio.play_sfx("basket_slam", p, -6.0, 0.15)
		n += 1
	return n


# A fast-moving small thing (the football, a rolling ball) swept along
# segment a->b: returns the first loose prop in the way as
# {body, point, dir} or {} — callers decide how to bounce off and damage it.
func sweep(a: Vector3, b: Vector3, radius: float) -> Dictionary:
	var best := {}
	var bd := INF
	var seg := b - a
	var seg2 := seg.length_squared()
	for o in props:
		if o.broken or not is_instance_valid(o.body):
			continue
		var body: RigidBody3D = o.body
		var c := body.global_position + Vector3(0.0, o.size.y * 0.5, 0.0)
		if absf(c.y - a.y) > o.size.y + 1.2:
			continue
		var t := 0.0 if seg2 < 0.0001 else clampf((c - a).dot(seg) / seg2, 0.0, 1.0)
		var d := a + seg * t - c
		d.y = 0.0
		var lim := radius + maxf(o.size.x, o.size.z) * 0.5
		if d.length() < lim and d.length() < bd:
			bd = d.length()
			best = {"body": body, "point": a + seg * t, "dir": seg.normalized() if seg.length() > 0.01 else Vector3.FORWARD}
	return best


# A projectile (arrow, slingshot stone, energy orb) struck `body` dead-on:
# wake it and throw it along dir; a fragile small one can shatter outright.
# Returns true when the body is one of ours.
func strike(body: RigidBody3D, dir: Vector3, force: float) -> bool:
	var o = _by_body.get(body)
	if o == null:
		for e in props: # YardProps registers into props but not _by_body
			if e.body == body:
				o = e
				break
	if o == null or o.broken or not is_instance_valid(body):
		return false
	body = _wake(o)
	var d := dir.normalized() if dir.length() > 0.01 else Vector3.UP
	var k := clampf(force / 18.0, 0.3, 1.6)
	if o.breakable and k >= (BREAK_FRAIL if body.mass <= FRAIL_MASS else BREAK_AT):
		_shatter(o, d, k)
		return true
	body.apply_impulse((d * (3.0 + 7.0 * k) + Vector3.UP * (1.5 + 3.0 * k)) * body.mass,
		body.global_basis * Vector3(0.0, o.size.y * 0.6, 0.0))
	body.angular_velocity += Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 10.0
	return true


func _clear(from: Vector3, to: Vector3, body: RigidBody3D) -> bool:
	var extra: Array = []
	var pl = game.get("player")
	for _try in 3:
		var q := PhysicsRayQueryParameters3D.create(from, to, 0xFFFFFFFF & ~(1 << 18) & ~(1 << 20))
		var ex: Array[RID] = [body.get_rid()]
		if pl is CollisionObject3D:
			ex.append((pl as CollisionObject3D).get_rid())
		ex.append_array(extra)
		q.exclude = ex
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			return true
		var c = hit.get("collider")
		if c is RigidBody3D or c is CharacterBody3D: # another loose thing or an enemy: still reached
			return true
		# a wall that ends right at the prop is the house box the prop stands
		# against (yard props live inside it): step past it once, don't give up
		if (hit.get("position") as Vector3).distance_to(to) < 0.9 and c != null:
			extra.append(c.get_rid())
			continue
		return false
	return false


# Breaks a small object into chunks (k-means over its triangles' centres),
# each a little rigid body thrown out from the centre.
func _shatter(o: Dictionary, away: Vector3, k: float) -> void:
	o.broken = true
	var body: RigidBody3D = o.body
	var st = game.get("stimuli") if game != null else null
	if st != null and is_instance_valid(body):
		st.emit("crash", body.global_position, 14.0, "player")
		st.deed("vandal", body.global_position, {}) # someone's jar: villagers who see it remember (Witness)
	var mi: MeshInstance3D = o.mesh
	var mesh: ArrayMesh = mi.mesh
	var arr := mesh.surface_get_arrays(0)
	var mat := mesh.surface_get_material(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var tri_n := idx.size() / 3
	var parts := clampi(tri_n / 10, 3, 7)
	var cent := PackedVector3Array()
	for t in tri_n:
		cent.append((v[idx[t * 3]] + v[idx[t * 3 + 1]] + v[idx[t * 3 + 2]]) / 3.0)
	var seeds: Array = []
	for i in parts:
		seeds.append(cent[(i * 7919) % tri_n])
	var owner_of := PackedInt32Array()
	owner_of.resize(tri_n)
	for it in 5:
		var sums: Array = []
		var counts: Array = []
		for i in parts:
			sums.append(Vector3.ZERO)
			counts.append(0)
		for t in tri_n:
			var best := 0
			var bd := INF
			for i in parts:
				var d: float = cent[t].distance_squared_to(seeds[i])
				if d < bd:
					bd = d
					best = i
			owner_of[t] = best
			sums[best] += cent[t]
			counts[best] += 1
		for i in parts:
			if counts[i] > 0:
				seeds[i] = sums[i] / float(counts[i])
	var origin := body.global_transform
	var mid := Vector3(0.0, o.size.y * 0.5, 0.0)
	for i in parts:
		var tris: Array = []
		for t in tri_n:
			if owner_of[t] == i:
				tris.append(t)
		if tris.is_empty():
			continue
		var sub := {"path": "", "tris": tris}
		var piece := _make(arr, sub, Transform3D.IDENTITY, Basis.IDENTITY, mat)
		if piece.is_empty():
			continue
		var pb: RigidBody3D = piece.body
		pb.collision_layer = 1 << 20 # pieces: not in the child's way
		pb.collision_mask = 1 | (1 << 18)
		pb.mass = maxf(0.3, o.mass / float(parts))
		pb.freeze = false
		add_child(pb)
		pb.global_transform = Transform3D(origin.basis, origin * piece.base)
		var out: Vector3 = ((piece.base + Vector3(0.0, piece.size.y * 0.5, 0.0)) - mid)
		out = (origin.basis * out).normalized() if out.length() > 0.01 else Vector3.UP
		pb.linear_velocity = (out * (2.0 + 4.0 * k) + away * (3.0 + 6.0 * k) + Vector3.UP * (2.0 + 3.0 * k))
		pb.angular_velocity = Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 14.0
		_pieces.append({"body": pb, "left": PIECE_LIFE + randf()})
	while _pieces.size() > MAX_PIECES:
		var old: Dictionary = _pieces.pop_front()
		if is_instance_valid(old.body):
			old.body.queue_free()
	var at := body.global_position + mid
	if game.get("fx") != null:
		game.fx.dust(at, 0.9)
		if str(o.get("src", "")) == "chum_nuoc":
			game.fx.splash(body.global_position + Vector3(0.0, 0.2, 0.0), 1.2) # a full water jar bursts
		game.fx.burst(at, Color(0.8, 0.6, 0.4), 0.8)
	if game.get("audio") != null:
		# the break sounds like what it was: clay pots ping and scatter, a
		# stall or cart comes down with a deep crash, the rest is wood
		var snd := "stall_crash" if o.demolishable else ("pot_shatter" if str(o.get("src", "")) in CERAMIC else "wood_crack")
		game.audio.play_sfx(snd, at, 0.0, 0.12 if o.demolishable else 0.08)
		if o.demolishable:
			game.cam_shake = maxf(game.cam_shake, 0.25)
	body.queue_free()
	props.erase(o)


func _process(delta: float) -> void:
	for i in range(_pieces.size() - 1, -1, -1):
		var p: Dictionary = _pieces[i]
		p.left -= delta
		if not is_instance_valid(p.body):
			_pieces.remove_at(i)
			continue
		if p.left < 0.6:
			for c in p.body.get_children():
				if c is MeshInstance3D:
					c.scale = c.scale.lerp(Vector3.ONE * 0.01, minf(1.0, delta * 6.0))
		if p.left <= 0.0:
			p.body.queue_free()
			_pieces.remove_at(i)
