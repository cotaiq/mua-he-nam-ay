extends Node
# What the player's techniques do to the world (not to enemies: that stays in
# Combat). Combat's hit_sphere / hit_beam / hit_arc / fan_gust call impact()
# every time, whether or not an enemy was in reach, and this:
#  - throws real physics debris (RigidBody3D clods, pebbles, grass clumps; a
#    pool of POOL, bouncing on the terrain and the ground cover, never on the
#    player's layer) from where the blow lands;
#  - flattens the grass and bends the tree crowns away in a shock wave that
#    springs back (four slots of the global shader parameters skill_force_*,
#    read by shaders/skill_force.gdshaderinc);
#  - shakes the live trees (leaves, a fruit, the bees of the bee tree), kicks
#    the football, makes the villagers in the way jump aside, scatters the
#    wild animals, the buffalo, the birds and the fish (their wander centre is
#    pushed away and drifts back later), splashes the water it hits, and leaves
#    a scorch mark under an energy blast.
# A beam stops at the first wall or slope it meets (a physics ray), and the
# crater is there, not at the end of its range in the air.

const POOL := 30
const DEBRIS_LIFE := 3.6
const DEBRIS_LAYER := 1 << 20
const DEBRIS_MASK := 1 | (1 << 18) # the terrain / static colliders and the ray-only ground cover
const LEGACY_RAY_MASK := 0xFFFFFFFF & ~(1 << 18)
const SLOT_LIFE := 2.6
const MAX_DECALS := 6
const FLEE_SPEED := 9.0
const FLEE_HOLD := 9.0 # s before a scattered animal starts back

var game
var _slots: Array = [] # {a: Vector4, r, s, age}
var _debris: Array = [] # {body, mesh, left}
var _next := 0
var _mats := {}
var _decals: Array = [] # {node, age}
var _scorch_tex: Texture2D
var _flee := {} # node -> {home: Vector3, vel: Vector3, t: float}


func setup(g) -> Node:
	game = g
	name = "SkillForces"
	for i in 4:
		_slots.append({"a": Vector4.ZERO, "r": 0.0, "s": 0.0, "age": 0.0})
	return self


# shape: "sphere" (a = centre), "beam" (a = origin, b = the end of its range),
# "cone" (a blow or a gust: a = origin, b = origin + forward * reach).
func impact(shape: String, a: Vector3, b: Vector3, radius: float, push: float, tags := {}) -> void:
	if game == null or not is_inside_tree() or not (game is Node3D):
		return
	if tags.get("stick", false):
		# melee swings are too small and too frequent to tear the ground, but
		# they still shove the loose props: a swung gậy sends a basket flying
		# and can shatter something fragile (LooseProps.push does the rest).
		var lp0 = game.get("loose_props")
		if lp0 != null and lp0.has_method("push"):
			var dir0 := Vector3.ZERO
			if shape == "cone" or shape == "beam":
				dir0 = (b - a)
				dir0.y = 0.0
			lp0.push(a, b, radius, clampf(push / 9.0, 0.12, 0.75), dir0, tags)
		_stick_scares_dog(a)
		return
	var s := clampf(push / 7.0, 0.25, 1.4)
	var light := push < 3.0 # a whirlwind's tug, a firefly: only the grass feels it
	if light and radius < 2.5:
		return
	match shape:
		"beam":
			var hit := _ray(a, b)
			var end: Vector3 = hit.position if not hit.is_empty() else b
			_blast(end, radius, s, tags)
			# the ki is energy, not a punch: walls mark where it lands (crater,
			# fear blast) but the corridor shoves everything in its path — props,
			# villagers, animals — for the beam's whole length
			_slot(a, b, radius + 1.2, s)
			_react(a, b, radius + 1.5, s, (b - a).normalized(), tags)
			if not hit.is_empty():
				_crater(end, 2.2 + radius * 0.6, s, (end - a).normalized(), tags)
		"cone":
			var fwd := b - a
			fwd.y = 0.0
			var reach := fwd.length()
			var mid := a + fwd * 0.7
			_blast(mid, maxf(radius, reach * 0.55), s * (0.8 if tags.get("gust", false) else 1.0), tags)
			_slot(a, mid, maxf(radius, reach * 0.55), s * (1.2 if tags.get("gust", false) else 0.9))
			_react(a, mid, maxf(radius, reach * 0.55), s, fwd.normalized(), tags)
			if not light and not tags.get("gust", false):
				var g := _ground(mid)
				if not g.is_empty():
					_throw(g.position, fwd.normalized(), int(4 + 4 * s), s * 0.8, tags)
			elif tags.get("gust", false):
				var g2 := _ground(a + fwd * 0.4)
				if not g2.is_empty():
					_throw(g2.position, fwd.normalized(), 6, s * 0.7, {"gust": true})
		_:
			_slot(a, a, radius * 1.3, s)
			if light:
				return
			_blast(a, radius, s, tags)
			_react(a, a, radius + 1.0, s, Vector3.ZERO, tags)
			var g := _ground(a)
			if not g.is_empty() and a.y - g.position.y < 2.0:
				_crater(g.position, radius, s, Vector3.ZERO, tags)


# What the animals and the crooks feel of a technique: a "blast" stimulus that
# carries 10 m plus the blow's size; EnemyMind turns it into fear by how near and
# how strong (power = s), so a big enough blast can rout a pack without a hit.
func _blast(at: Vector3, radius: float, s: float, tags: Dictionary) -> void:
	var st = game.get("stimuli")
	if st != null:
		st.emit("blast", at, 10.0 + radius * 2.0 + 8.0 * s, "player", {"power": s, "water": bool(tags.get("water", false))})
	# the traffic feels every real blast the same way (a gust of leaves does not)
	if s >= 0.55 and not tags.get("gust", false):
		var veh = game.get("vehicles")
		if veh != null and veh.has_method("blast_hit"):
			veh.blast_hit(at, radius, s)
		var city = game.get("city_life")
		if city != null and city.has_method("blast_hit"):
			city.blast_hit(at, radius, s)
		var town = game.get("world_town")
		if town != null and town.has_method("parked_blast"):
			town.parked_blast(at, radius, s)


# ------------------------------------------------------------ the shock wave
func _slot(a: Vector3, b: Vector3, r: float, s: float) -> void:
	var best := 0
	for i in _slots.size():
		if _slots[i].s <= 0.0:
			best = i
			break
		if _slots[i].age > _slots[best].age:
			best = i
	_slots[best] = {"a": Vector4(a.x, a.z, b.x, b.z), "r": r, "s": s, "age": 0.0}


func _push_slots() -> void:
	for i in _slots.size():
		var sl: Dictionary = _slots[i]
		var k := 0.0
		if sl.s > 0.0:
			# a quick shove, then the grass and crowns spring back
			k = sl.s * minf(1.0, sl.age / 0.08) * exp(-sl.age * 1.6)
		RenderingServer.global_shader_parameter_set("skill_force_%da" % i, sl.a)
		RenderingServer.global_shader_parameter_set("skill_force_%db" % i, Vector4(sl.r, k, sl.age, 0.0))


# ------------------------------------------------------------ the ground
func _crater(at: Vector3, radius: float, s: float, dir: Vector3, tags: Dictionary) -> void:
	var vd = game.get("valley_dressing")
	if vd != null and vd.has_method("water_y"):
		var wy: float = vd.water_y(at.x, at.z)
		if wy > -INF:
			if game.fx != null:
				game.fx.splash(Vector3(at.x, wy, at.z), clampf(0.8 + s, 0.8, 2.0))
				game.fx.splash(Vector3(at.x, wy, at.z) + Vector3(randf() - 0.5, 0.0, randf() - 0.5) * radius, 0.9)
			if game.audio != null:
				game.audio.play_sfx("water_splash_big", Vector3(at.x, wy, at.z))
			return
	var oc = game.get("world_ocean")
	if oc != null and oc.has_method("is_sea") and oc.is_sea(at.x, at.z):
		var sy: float = oc.surface_at(at.x, at.z)
		if at.y < sy + 0.5 and game.fx != null:
			game.fx.splash(Vector3(at.x, sy, at.z), clampf(0.8 + s, 0.8, 2.0))
			return
	_throw(at, dir, int(clampf(6.0 + 6.0 * s * radius / 3.0, 6.0, 14.0)), s, tags)
	if game.fx != null:
		if tags.get("water", false):
			game.fx.splash(at + Vector3(0.0, 0.1, 0.0), 1.2) # the jet bursts on what it hits
			return
		game.fx.dust(at, clampf(0.8 + s * 0.6, 0.8, 2.0))
	if tags.get("energy", false) or tags.get("launch", false):
		_scorch(at, clampf(radius * 0.8, 1.2, 4.0), tags.get("energy", false))


func _throw(at: Vector3, dir: Vector3, n: int, s: float, tags: Dictionary) -> void:
	var gust: bool = tags.get("gust", false)
	for i in n:
		var d := _next_debris()
		var body: RigidBody3D = d.body
		var ang := randf() * TAU
		var out := Vector3(cos(ang), 0.0, sin(ang))
		if dir != Vector3.ZERO:
			out = (out * 0.5 + dir * 0.9).normalized()
		var kind := 2 if gust else (0 if randf() < 0.5 else (1 if randf() < 0.55 else 2))
		_dress(d, kind)
		body.freeze = false
		body.visible = true
		body.global_position = at + out * randf_range(0.1, 0.5) + Vector3(0.0, 0.18, 0.0)
		var up := randf_range(3.5, 7.5) * (0.5 if gust else 1.0)
		body.linear_velocity = out * randf_range(2.5, 6.5) * s + Vector3.UP * up * clampf(s, 0.5, 1.2)
		body.angular_velocity = Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 18.0
		body.sleeping = false
		d.mesh.scale = Vector3(randf_range(0.7, 1.3), randf_range(0.6, 1.1), randf_range(0.7, 1.3)) * randf_range(0.8, 1.2)
		d.left = DEBRIS_LIFE + randf() * 0.8


func _next_debris() -> Dictionary:
	if _debris.size() < POOL:
		var body := RigidBody3D.new()
		body.collision_layer = DEBRIS_LAYER
		body.collision_mask = DEBRIS_MASK
		body.mass = 0.25
		body.continuous_cd = true
		var pm := PhysicsMaterial.new()
		pm.bounce = 0.25
		pm.friction = 0.9
		body.physics_material_override = pm
		body.angular_damp = 1.5
		var cs := CollisionShape3D.new()
		var sh := SphereShape3D.new()
		sh.radius = 0.07
		cs.shape = sh
		body.add_child(cs)
		var mi := MeshInstance3D.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(mi)
		add_child(body)
		var d := {"body": body, "mesh": mi, "left": 0.0}
		_debris.append(d)
		return d
	var d2: Dictionary = _debris[_next % _debris.size()]
	_next += 1
	return d2


# 0 = a clod of earth, 1 = a pebble, 2 = a tuft of grass / leaves
func _dress(d: Dictionary, kind: int) -> void:
	var key := "m%d" % kind
	if not _mats.has(key):
		var mesh: Mesh
		var m := StandardMaterial3D.new()
		m.roughness = 0.95
		match kind:
			0:
				var cm := SphereMesh.new() # a lumpy low-poly clod, squashed per throw
				cm.radius = 0.08
				cm.height = 0.11
				cm.radial_segments = 5
				cm.rings = 3
				mesh = cm
				m.albedo_color = Color(0.36, 0.26, 0.17)
			1:
				var sm := SphereMesh.new()
				sm.radius = 0.07
				sm.height = 0.1
				sm.radial_segments = 6
				sm.rings = 3
				mesh = sm
				m.albedo_color = Color(0.5, 0.49, 0.46)
			_:
				var qm := QuadMesh.new()
				qm.size = Vector2(0.13, 0.09)
				mesh = qm
				m.albedo_color = Color(0.3, 0.45, 0.16)
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
		mesh.surface_set_material(0, m)
		_mats[key] = mesh
	(d.mesh as MeshInstance3D).mesh = _mats[key]
	(d.mesh as MeshInstance3D).set_meta("realism_keep", true)


func _scorch(at: Vector3, radius: float, energy: bool) -> void:
	if _scorch_tex == null:
		_scorch_tex = _make_scorch()
	var dc := Decal.new()
	dc.texture_albedo = _scorch_tex
	dc.size = Vector3(radius * 2.0, 1.6, radius * 2.0)
	dc.modulate = Color(0.12, 0.09, 0.07) if energy else Color(0.3, 0.22, 0.14)
	dc.albedo_mix = 0.85
	dc.cull_mask = 1
	add_child(dc)
	dc.global_position = at
	dc.rotation.y = randf() * TAU
	_decals.append({"node": dc, "age": 0.0})
	while _decals.size() > MAX_DECALS:
		var old: Dictionary = _decals.pop_front()
		if is_instance_valid(old.node):
			old.node.queue_free()


func _make_scorch() -> Texture2D:
	var n := 96
	var img := Image.create(n, n, true, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var lobes: Array = []
	for i in 9:
		lobes.append(rng.randf_range(0.75, 1.0))
	for y in n:
		for x in n:
			var p := Vector2(x + 0.5, y + 0.5) / float(n) * 2.0 - Vector2.ONE
			var ang := fposmod(p.angle(), TAU) / TAU * 9.0
			var i0 := int(ang) % 9
			var edge: float = lerpf(lobes[i0], lobes[(i0 + 1) % 9], ang - floorf(ang))
			var r := p.length() / edge
			var a := clampf(1.0 - smoothstep(0.35, 1.0, r), 0.0, 1.0)
			a *= 0.75 + 0.25 * rng.randf()
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------ what moves
# Weight 0..1 of a point inside the shape: a segment a-b with radius r.
static func weight(p: Vector2, a: Vector2, b: Vector2, r: float) -> float:
	var seg := b - a
	var t := clampf((p - a).dot(seg) / maxf(seg.length_squared(), 0.0001), 0.0, 1.0)
	var d := p.distance_to(a + seg * t)
	return 1.0 - smoothstep(r * 0.5, r, d)


# A stick swung near the dog sends it off (R4): the pet is not hittable,
# it just takes fright and runs.
func _stick_scares_dog(a: Vector3) -> void:
	var al = game.get("animal_life")
	var dg = game.get("dog")
	if al == null or not (dg is Node3D) or not is_instance_valid(dg):
		return
	var dgp: Vector3 = (dg as Node3D).global_position
	if Vector2(dgp.x - a.x, dgp.z - a.z).length() < 4.5:
		al.scare(dg, a, 2.0)


func _away(p: Vector3, a: Vector3, b: Vector3, dir: Vector3) -> Vector3:
	var seg := Vector2(b.x - a.x, b.z - a.z)
	var t := clampf(Vector2(p.x - a.x, p.z - a.z).dot(seg) / maxf(seg.length_squared(), 0.0001), 0.0, 1.0)
	var c := Vector2(a.x, a.z) + seg * t
	var off := Vector3(p.x - c.x, 0.0, p.z - c.y)
	if off.length() < 0.05:
		off = dir if dir != Vector3.ZERO else Vector3(randf() - 0.5, 0.0, randf() - 0.5)
	off = off.normalized()
	if dir != Vector3.ZERO:
		off = (off + Vector3(dir.x, 0.0, dir.z) * 0.6).normalized()
	return off


func _react(a: Vector3, b: Vector3, r: float, s: float, dir: Vector3, tags: Dictionary) -> void:
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	# the loose objects: knocked over, small ones broken (LooseProps)
	var lp = game.get("loose_props")
	if lp != null and lp.has_method("push"):
		lp.push(a, b, r, s, dir, tags)
	# live trees: leaves, a fruit, the bees (SceneRebuilder._shake_tree)
	var shaken := 0
	for tree in game.get("live_trees") if game.get("live_trees") != null else []:
		if shaken >= 5:
			break
		if weight(Vector2(tree.x, tree.z), a2, b2, r + 1.5) > 0.0:
			game._shake_tree(tree, true)
			shaken += 1
	# the football
	var fb = game.get("football")
	if fb != null and is_instance_valid(fb) and fb.has_method("kick_ball"):
		var bp: Vector3 = fb.ball_pos
		var w := weight(Vector2(bp.x, bp.z), a2, b2, r + 0.5)
		if w > 0.0 and absf(bp.y - a.y) < 4.0:
			fb.kick_ball(_away(bp, a, b, dir), 7.0 + 9.0 * s * w, 2.5 + 4.0 * s * w)
	# villagers: a light tap only startles them (a line, a hop); a real blast
	# throws them — off their feet and their bicycles — and they get up again
	var knocked = game.get("npc_knocked")
	for person in game.get("people") if game.get("people") != null else []:
		if not (person is Node3D) or not person.visible or person == game.get("player"):
			continue
		if weight(Vector2(person.position.x, person.position.z), a2, b2, r + 1.0) <= 0.0:
			continue
		if s >= 0.85 and knocked is Dictionary:
			var rel := Vector3(person.position.x - a.x, 0.0, person.position.z - a.z)
			var away := Vector3(dir.x, 0.0, dir.z) if dir != Vector3.ZERO else (rel.normalized() if rel.length() > 0.05 else Vector3.FORWARD)
			knocked[person] = {"vel": away * (4.5 + 5.0 * s) + Vector3.UP * (3.2 + 2.5 * s),
				"spin": randf_range(4.0, 8.0) * (1.0 if randf() < 0.5 else -1.0), "down": 0.0}
		else:
			game._npc_dodge(person)
	# animals: scattered (birds climb away, fish dart off with a splash)
	var bases = game.get("entity_bases")
	if bases == null:
		return
	var herds: Array = []
	for key in ["wildlife", "birds", "fishes"]:
		var arr = game.get(key)
		if arr is Array:
			herds.append_array(arr)
	var buf = game.get("buffalo")
	if buf != null:
		herds.append(buf)
	for node in herds:
		if not (node is Node3D) or not is_instance_valid(node) or not bases.has(node):
			continue
		var np: Vector3 = (node as Node3D).global_position
		if weight(Vector2(np.x, np.z), a2, b2, r + 6.0) <= 0.0 or absf(np.y - a.y) > 12.0:
			continue
		var away := _away(np, a, b, dir)
		var f: Dictionary = _flee.get(node, {"home": bases[node]})
		f.vel = away * FLEE_SPEED * clampf(s, 0.6, 1.3)
		f.t = 0.0
		if game.get("birds") is Array and node in game.birds:
			f.vel += Vector3.UP * 4.0
		_flee[node] = f
		if game.get("fishes") is Array and node in game.fishes and game.fx != null:
			game.fx.splash(np, 0.6)
	# the pet dog bolts too (R4): its home is the Places "dog_home" spot, so
	# its brain runs rather than its base being pushed
	var al = game.get("animal_life")
	var dg = game.get("dog")
	if al != null and dg is Node3D and is_instance_valid(dg):
		var dgp: Vector3 = (dg as Node3D).global_position
		if weight(Vector2(dgp.x, dgp.z), a2, b2, r + 5.0) > 0.0 and absf(dgp.y - a.y) < 10.0:
			al.scare(dg, a, 2.5 + s)


# ------------------------------------------------------------ helpers
func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, LEGACY_RAY_MASK)
	var ex: Array[RID] = []
	var pl = game.get("player")
	if pl is CollisionObject3D:
		ex.append((pl as CollisionObject3D).get_rid())
	for d in _debris:
		ex.append((d.body as CollisionObject3D).get_rid())
	q.exclude = ex
	return (game as Node3D).get_world_3d().direct_space_state.intersect_ray(q)


func _ground(p: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0.0, 2.0, 0.0), p - Vector3(0.0, 25.0, 0.0), DEBRIS_MASK)
	var pl = game.get("player")
	if pl is CollisionObject3D:
		q.exclude = [(pl as CollisionObject3D).get_rid()]
	return (game as Node3D).get_world_3d().direct_space_state.intersect_ray(q)


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	for sl in _slots:
		if sl.s > 0.0:
			sl.age += delta
			if sl.age > SLOT_LIFE:
				sl.s = 0.0
	_push_slots()
	for d in _debris:
		if d.left <= 0.0:
			continue
		d.left -= delta
		var body: RigidBody3D = d.body
		if d.left < 0.5:
			d.mesh.scale = d.mesh.scale.lerp(Vector3.ONE * 0.01, minf(1.0, delta * 8.0))
		if d.left <= 0.0 or body.global_position.y < -50.0:
			d.left = 0.0
			body.freeze = true
			body.visible = false
			body.global_position = Vector3(0.0, -200.0, 0.0)
	for e in _decals:
		e.age += delta
		var n: Decal = e.node
		if is_instance_valid(n) and e.age > 8.0:
			n.modulate.a = clampf(1.0 - (e.age - 8.0) / 6.0, 0.0, 1.0)
	for i in range(_decals.size() - 1, -1, -1):
		var e: Dictionary = _decals[i]
		if not is_instance_valid(e.node) or e.age >= 14.0:
			if is_instance_valid(e.node):
				e.node.queue_free()
			_decals.remove_at(i)
	var bases = game.get("entity_bases") if game != null else null
	if bases == null:
		return
	for node in _flee.keys():
		if not is_instance_valid(node) or not bases.has(node):
			_flee.erase(node)
			continue
		var f: Dictionary = _flee[node]
		f.t += delta
		if f.vel.length() > 0.05:
			bases[node] += f.vel * delta
			f.vel *= exp(-delta * 1.4)
			if f.vel.y != 0.0:
				f.vel.y *= exp(-delta * 1.0)
		elif f.t > FLEE_HOLD:
			var to_home: Vector3 = f.home - bases[node]
			var step := 0.8 * delta
			if to_home.length() <= step:
				bases[node] = f.home
				_flee.erase(node)
			else:
				bases[node] += to_home.normalized() * step
