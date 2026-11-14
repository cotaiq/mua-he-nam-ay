extends Node3D
# Wave 4, Task 4: three hidden treasure chests in the mountains, found by
# following map fragments (manh_ban_do). The rules (order, payouts, no
# double open, the hint texts) are game/life/TreasureRules.gd; this node owns
# the scene side:
#  * the first fragment, tied in a cloth bundle to the sign-post at the mouth
#    of Hang Dơi (F picks it up);
#  * chest 1 at the far end of the cave, chest 2 under a rock ledge beside
#    the waterfall's plunge pool, chest 3 among boulders on the summit ridge;
#  * E at a chest plays the Chest_Open clip, swings the lid open and pays
#    out (coins, a rare herb, the next fragment; the last one the mũ cối);
#  * the HUD compass (TreasureCompass.gd) while a fragment is in the bag;
#  * the mũ cối, worn on the player's head bone once it's in the bag.
# Hooked into SceneRebuilder.gd only through its `_treasure_*` functions.

const Rules = preload("res://game/life/shops/TreasureRules.gd")
const Items = preload("res://game/life/shops/Items.gd")
const SceneCache = preload("res://game/SceneCache.gd")
const CHEST_MODEL := "res://assets/meshy/chest/treasure_chest.glb"
const OPEN_RANGE := 1.9
const PICK_RANGE := 2.1
const WATERFALL_BASE := Vector3(43.0, 0.48, -213.04) # RealismWaterfall's sheet base
const RIDGE_GUESS := Vector2(80.0, -326.5) # the summit ridge, east of the main summit

var game
var cave
var opened: Array = Rules.fresh()
var sign_taken := false
var helmet_on := true
var chests: Array = [] # [{pos: Vector3, yaw, node, lid, glow, loot}]
var bundle: Node3D
var sign_pos := Vector3.ZERO
var bundle_pos := Vector3.ZERO
var compass
var helmet: Node3D
var _opening := -1
static var _chest_shapes := {}


func setup(g, c) -> void:
	game = g
	cave = c
	name = "Treasure"
	var spots := chest_spots()
	if g.scene_root != null:
		g.scene_root.add_child(self)
	for i in spots.size():
		var sp: Dictionary = spots[i]
		var node := _build_chest(sp.pos, sp.facing)
		chests.append({"pos": sp.pos, "facing": sp.facing, "node": node, "lid": node.get_meta("lid"), "loot": node.get_meta("loot"), "glow": node.get_meta("glow")})
	if cave != null and cave.ok:
		_build_sign()
	_build_ridge_boulders()
	_build_waterfall_ledge()
	var hud = g.get_node_or_null("HUD")
	if hud != null and "root" in hud and hud.root != null:
		compass = preload("res://game/mountain/TreasureCompass.gd").new()
		hud.root.add_child(compass)
	_apply_visuals()


# Where the three chests stand: {pos (on the ground), facing (unit, the
# chest's front)}.
func chest_spots() -> Array:
	var out: Array = []
	if cave != null and cave.ok:
		out.append(cave.chest_spot())
	else:
		out.append({"pos": Vector3(60.0, 0.0, -360.0), "facing": Vector3.BACK})
	# beside the plunge pool, tucked against the waterfall's rock outcrop:
	# the dry, level spot nearest the falling water on the west bank
	out.append({"pos": _waterfall_spot(), "facing": Vector3(0.75, 0.0, 0.66).normalized()})
	# the flattest high point on the ridge near RIDGE_GUESS
	var m = game.mountains
	var best := Vector3(RIDGE_GUESS.x, 0.0, RIDGE_GUESS.y)
	if m != null and m.ok:
		var best_score := -INF
		for dz in range(-5, 6):
			for dx in range(-5, 6):
				var x := RIDGE_GUESS.x + dx
				var z := RIDGE_GUESS.y + dz
				var score: float = m.height(x, z) - m.slope_at(x, z) * 6.0
				if score > best_score:
					best_score = score
					best = Vector3(x, 0.0, z)
		best.y = m.ground_min(best.x, best.z, 0.35)
	else:
		best.y = game._ground_height(best.x, best.z)
	out.append({"pos": best, "facing": Vector3(-1.0, 0.0, 0.3).normalized()})
	return out


# The gorge under the waterfall is a steep V with the stream in its bottom:
# the chest sits on a flat rock shelf at the plunge pool's west edge, just
# in front of the falling sheet, under an overhang of the gorge wall.
func _waterfall_spot() -> Vector3:
	var p := WATERFALL_BASE + Vector3(-1.25, 0.0, 2.75)
	p.y = maxf(game._ground_height(p.x, p.z), WATERFALL_BASE.y - 0.1) + 0.14
	return p


# ---------------------------------------------------------------- chests

func _wood_material(tint: Color) -> Material:
	var realism = game.realism if game != null else null
	if realism != null:
		return realism._surface({"base": tint, "top": realism.WOOD, "side": realism.WOOD, "tint": 0.8, "object_space": true, "tile": 0.7, "normal": 1.2})
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	return m


# The chest node (a child of `parent`, default this node). Public wrappers for
# other builders (the secret cave's chests): build_chest_node, animate_lid, pose_lid.
func build_chest_node(pos: Vector3, facing: Vector3, parent: Node = null) -> Node3D:
	return _build_chest(pos, facing, parent)


# The Meshy chest (assets/meshy/chest/treasure_chest.glb: ChestBody +
# ChestLid nodes). Null keeps the procedural shell (tests, missing asset).
func _chest_scene() -> PackedScene:
	if not ResourceLoader.exists(CHEST_MODEL):
		return null
	return load(CHEST_MODEL) as PackedScene


func _build_chest(pos: Vector3, facing: Vector3, parent: Node = null) -> Node3D:
	var root := Node3D.new()
	root.name = "Treasure chest"
	(parent if parent != null else self).add_child(root)
	var basis := Basis.looking_at(-facing, Vector3.UP)
	if root.is_inside_tree():
		root.global_position = pos
		root.global_transform.basis = basis
	else: # built off the tree (tests): the parents sit at the origin
		root.position = pos
		root.basis = basis
	var ps := _chest_scene()
	if ps != null and _build_chest_model(root, ps):
		var loot := _chest_loot(root, 0.55, pos)
		var glow := _chest_glow(root, 0.75)
		root.set_meta("lid", root.get_node("Lid hinge"))
		root.set_meta("loot", loot)
		root.set_meta("glow", glow)
		_opening_glints(root, 0.56)
		return root
	var wood := _wood_material(Color(0.42, 0.27, 0.15))
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.13, 0.12, 0.11)
	iron.metallic = 0.75
	iron.roughness = 0.55
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.72, 0.55, 0.22)
	brass.metallic = 0.9
	brass.roughness = 0.35
	var w := 0.64
	var h := 0.36
	var d := 0.42
	_box(root, Vector3(w, h, d), Vector3(0.0, h * 0.5, 0.0), wood)
	for x in [-w * 0.5 + 0.06, w * 0.5 - 0.06]:
		_box(root, Vector3(0.035, h + 0.01, d + 0.015), Vector3(x, h * 0.5, 0.0), iron)
	_box(root, Vector3(w + 0.012, 0.03, d + 0.012), Vector3(0.0, 0.03, 0.0), iron)
	# loot: coins heaped inside, seen once the lid is up
	var loot := _chest_loot(root, h, pos)
	# the lid: hinged at the back top edge
	var pivot := Node3D.new()
	pivot.name = "Lid hinge"
	pivot.position = Vector3(0.0, h, -d * 0.5)
	root.add_child(pivot)
	var lid := MeshInstance3D.new()
	var lm := CylinderMesh.new()
	lm.top_radius = d * 0.5
	lm.bottom_radius = d * 0.5
	lm.height = w
	lm.radial_segments = 18
	lid.mesh = lm
	lid.material_override = wood
	lid.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	lid.scale = Vector3(0.42, 1.0, 1.0) # (x of the cylinder = world y after the roll)
	lid.position = Vector3(0.0, 0.0, d * 0.5)
	pivot.add_child(lid)
	for x in [-w * 0.5 + 0.06, w * 0.5 - 0.06]:
		var band := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = d * 0.5 + 0.008
		bm.bottom_radius = d * 0.5 + 0.008
		bm.height = 0.035
		bm.radial_segments = 18
		band.mesh = bm
		band.material_override = iron
		band.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		band.scale = Vector3(0.44, 1.0, 1.0)
		band.position = Vector3(x, 0.0, d * 0.5)
		pivot.add_child(band)
	var lock := MeshInstance3D.new()
	var lkm := BoxMesh.new()
	lkm.size = Vector3(0.08, 0.1, 0.02)
	lock.mesh = lkm
	lock.material_override = brass
	lock.position = Vector3(0.0, -0.02, d + 0.005)
	pivot.add_child(lock)
	# a warm glint from the gold when it opens
	var glow := _chest_glow(root, h + 0.2)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(w + 0.04, h + 0.18, d + 0.04)
	cs.shape = shape
	cs.position = Vector3(0.0, (h + 0.18) * 0.5, 0.0)
	sb.add_child(cs)
	root.add_child(sb)
	root.set_meta("lid", pivot)
	root.set_meta("loot", loot)
	root.set_meta("glow", glow)
	_opening_glints(root, h)
	return root


# The Meshy chest body: ChestBody as a plain MeshInstance3D ("Chest body")
# with a convex hull collider, ChestLid on a hinge pivot at the back top edge
# ("Lid hinge", the meta "lid") carrying its own hull. Returns false when the
# scene lacks the two parts so the caller falls back to the shell.
func _build_chest_model(root: Node3D, ps: PackedScene) -> bool:
	var inst := ps.instantiate()
	var body_src := inst.get_node_or_null("ChestBody") as MeshInstance3D
	var lid_src := inst.get_node_or_null("ChestLid") as MeshInstance3D
	if body_src == null or lid_src == null or body_src.mesh == null or lid_src.mesh == null:
		inst.free()
		return false
	var body := MeshInstance3D.new()
	body.name = "Chest body"
	body.mesh = body_src.mesh
	body.transform = body_src.transform
	root.add_child(body)
	var sb := StaticBody3D.new()
	sb.name = "Chest collision"
	var cs := CollisionShape3D.new()
	cs.shape = body_src.mesh.create_convex_shape()
	cs.transform = body_src.transform
	sb.add_child(cs)
	root.add_child(sb)
	# the lid hinge: the GLB lid sits in model space (y 0.354..0.54, front +Z);
	# the pivot goes on the back top edge so rotation_degrees.x opens it up
	var hinge := Node3D.new()
	hinge.name = "Lid hinge"
	hinge.position = Vector3(0.0, 0.354, -0.21)
	root.add_child(hinge)
	var lid := MeshInstance3D.new()
	lid.name = "Chest lid mesh"
	lid.mesh = lid_src.mesh
	lid.transform = Transform3D(Basis(), -hinge.position) * lid_src.transform
	hinge.add_child(lid)
	var lb := StaticBody3D.new()
	lb.name = "Lid collision"
	var lcs := CollisionShape3D.new()
	var lhull := lid_src.mesh.create_convex_shape() as ConvexPolygonShape3D
	var pts := PackedVector3Array()
	for p in lhull.points:
		pts.append(lid.transform * p)
	var lshape := ConvexPolygonShape3D.new()
	lshape.points = pts
	lcs.shape = lshape
	lb.add_child(lcs)
	hinge.add_child(lb)
	inst.free()
	return true


# The coin heap inside (both chest shells share it).
func _chest_loot(root: Node3D, h: float, pos: Vector3) -> Node3D:
	var loot := Node3D.new()
	loot.name = "Loot"
	root.add_child(loot)
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(0.95, 0.72, 0.25)
	gold.metallic = 1.0
	gold.roughness = 0.25
	gold.emission_enabled = true
	gold.emission = Color(0.9, 0.6, 0.2)
	gold.emission_energy_multiplier = 0.25
	var rng := RandomNumberGenerator.new()
	rng.seed = int(absf(pos.x * 31.0 + pos.z * 17.0))
	var heap := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.24
	hm.height = 0.16
	heap.mesh = hm
	heap.material_override = gold
	heap.position = Vector3(0.0, h - 0.07, 0.0)
	heap.scale = Vector3(1.05, 1.0, 0.72)
	loot.add_child(heap)
	for k in 9:
		var coin := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.028
		cm.bottom_radius = 0.028
		cm.height = 0.006
		cm.radial_segments = 12
		coin.mesh = cm
		coin.material_override = gold
		coin.position = Vector3(rng.randf_range(-0.2, 0.2), h - 0.005 + rng.randf_range(0.0, 0.03), rng.randf_range(-0.1, 0.1))
		coin.rotation = Vector3(rng.randf_range(-0.5, 0.5), rng.randf() * TAU, rng.randf_range(-0.5, 0.5))
		loot.add_child(coin)
	loot.visible = false
	return loot


# The warm glint from the gold when the lid opens.
func _chest_glow(root: Node3D, y: float) -> OmniLight3D:
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.75, 0.38)
	glow.light_energy = 0.0
	glow.omni_range = 2.2
	glow.position = Vector3(0.0, y, 0.05)
	glow.visible = false
	root.add_child(glow)
	return glow


func _opening_glints(root: Node3D, height: float) -> void:
	var particles := GPUParticles3D.new()
	particles.name = "Opening glints"
	particles.emitting = false
	particles.one_shot = true
	particles.amount = 24
	particles.lifetime = 1.2
	particles.explosiveness = 0.8
	particles.local_coords = false
	particles.position.y = height + 0.02
	particles.visibility_aabb = AABB(Vector3(-1.0, -0.5, -1.0), Vector3(2.0, 2.5, 2.0))
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(0.22, 0.025, 0.12)
	process.direction = Vector3.UP
	process.spread = 32.0
	process.initial_velocity_min = 0.35
	process.initial_velocity_max = 0.75
	process.gravity = Vector3(0.0, -0.2, 0.0)
	process.scale_min = 0.025
	process.scale_max = 0.06
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.15, 1.0])
	fade.colors = PackedColorArray([Color(1.0, 0.9, 0.55, 0.0), Color(1.0, 0.85, 0.4), Color(1.0, 0.6, 0.15, 0.0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	particles.process_material = process
	var sprite := QuadMesh.new()
	sprite.size = Vector2.ONE
	var tex := preload("res://game/vfx/VfxTex.gd")
	sprite.material = tex.sprite_material(tex.star())
	particles.draw_pass_1 = sprite
	root.add_child(particles)


func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = at
	parent.add_child(mi)
	return mi


# The waterfall chest's rock: a flat shelf under it (solid, level with the
# stream bank), an overhang bedded in the gorge wall above it and two
# boulders at its sides.
func _build_waterfall_ledge() -> void:
	var m = game.mountains
	if m == null or chests.size() < 2:
		return
	var p: Vector3 = chests[1].pos
	var f: Vector3 = chests[1].facing
	var side := Vector3(-f.z, 0.0, f.x)
	var rock: Material = m._rock_material(game.realism, Color(0.46, 0.45, 0.42))
	var parts := [
		# [offset (f, side, up), scale, seed]
		[Vector3(-0.1, 0.0, -0.33), Vector3(1.9, 0.62, 1.6), 29], # the shelf under the chest
		[Vector3(-0.95, -0.2, 1.75), Vector3(1.7, 0.45, 1.5), 33], # the overhang
		[Vector3(-1.1, -0.3, 0.55), Vector3(1.2, 1.5, 1.1), 35], # the wall behind, holding the overhang
		[Vector3(0.05, 0.95, 0.05), Vector3(0.75, 0.7, 0.7), 37],
		[Vector3(-0.05, -1.0, 0.1), Vector3(0.85, 0.8, 0.75), 39],
	]
	for part in parts:
		var o: Vector3 = part[0]
		var b := MeshInstance3D.new()
		b.name = "Waterfall ledge"
		b.mesh = m._boulder_mesh(int(part[2]), 0.4)
		b.material_override = rock
		b.position = p + f * o.x + side * o.y + Vector3(0.0, o.z, 0.0)
		b.scale = part[1]
		b.rotation = Vector3(0.0, atan2(f.x, f.z), 0.0)
		add_child(b)
	var sb := StaticBody3D.new()
	var shelf := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.7, 0.5, 1.4)
	shelf.shape = box
	shelf.position = p - Vector3(0.0, 0.25, 0.0) - f * 0.1
	shelf.rotation = Vector3(0.0, atan2(f.x, f.z), 0.0)
	sb.add_child(shelf)
	for o2 in [Vector3(0.05, 0.95, 0.3), Vector3(-0.05, -1.0, 0.3)]:
		var cs := CollisionShape3D.new()
		var sh := SphereShape3D.new()
		sh.radius = 0.33
		cs.shape = sh
		cs.position = p + f * o2.x + side * o2.y + Vector3(0.0, o2.z, 0.0)
		sb.add_child(cs)
	add_child(sb)


# Boulders ringing the ridge chest, open toward the summit.
func _build_ridge_boulders() -> void:
	var m = game.mountains
	if m == null or not m.ok or chests.size() < 3:
		return
	var p: Vector3 = chests[2].pos
	var f: Vector3 = chests[2].facing
	var rock_a: Material = m._rock_material(game.realism, Color(0.6, 0.52, 0.4))
	var rock_b: Material = m._rock_material(game.realism, Color(0.5, 0.49, 0.45))
	var sb := StaticBody3D.new()
	add_child(sb)
	var n := 7
	for k in n:
		var ang := atan2(f.z, f.x) + PI * 0.42 + float(k) / float(n - 1) * PI * 1.16
		var r := 1.9 + 0.5 * sin(k * 2.3)
		var sc := 0.9 + 0.55 * fposmod(sin(k * 7.1) * 91.3, 1.0)
		var q := p + Vector3(cos(ang), 0.0, sin(ang)) * r
		q.y = m.ground_min(q.x, q.z, sc * 0.45) - sc * 0.16
		var b := MeshInstance3D.new()
		b.name = "Ridge boulder"
		b.mesh = m._boulder_mesh(40 + k, 0.65)
		b.material_override = rock_a if k % 2 == 0 else rock_b
		b.position = q
		b.scale = Vector3(sc * 1.15, sc * 0.85, sc)
		b.rotation = Vector3(0.15 * sin(k), k * 1.3, 0.1 * cos(k))
		add_child(b)
		var cs := CollisionShape3D.new()
		var sh := SphereShape3D.new()
		sh.radius = sc * 0.42
		cs.shape = sh
		cs.position = q + Vector3(0.0, sc * 0.18, 0.0)
		sb.add_child(cs)


# ---------------------------------------------------------------- the sign

func _build_sign() -> void:
	var wood := _wood_material(Color(0.36, 0.25, 0.15))
	var base: Vector3 = cave.mouth - cave.fwd * 4.6 + cave.right * 3.1
	base.y = game.mountains.ground_min(base.x, base.z, 0.2)
	sign_pos = base
	var post_root := Node3D.new()
	post_root.name = "Cave sign"
	add_child(post_root)
	post_root.global_position = base
	# the board faces the path, back to the cliff
	post_root.global_transform.basis = Basis.looking_at(cave.fwd, Vector3.UP)
	var post := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.055
	pm.bottom_radius = 0.07
	pm.height = 1.55
	post.mesh = pm
	post.material_override = wood
	post.position = Vector3(0.0, 1.55 * 0.5 - 0.2, 0.0)
	post.rotation_degrees = Vector3(2.0, 0.0, -3.0)
	post_root.add_child(post)
	var board := _box(post_root, Vector3(0.78, 0.3, 0.035), Vector3(0.0, 1.12, 0.06), wood)
	board.rotation_degrees = Vector3(0.0, 0.0, 4.0)
	var label := Label3D.new()
	label.text = "HANG DƠI"
	label.font_size = 64
	label.pixel_size = 0.0021
	label.modulate = Color(0.13, 0.08, 0.04)
	label.outline_size = 0
	label.position = Vector3(0.0, 1.13, 0.08)
	label.rotation_degrees = Vector3(0.0, 0.0, 4.0)
	label.shaded = true
	label.double_sided = false
	post_root.add_child(label)
	var label2 := Label3D.new()
	label2.text = "Trong hang tối lắm!"
	label2.font_size = 30
	label2.pixel_size = 0.0021
	label2.modulate = Color(0.16, 0.1, 0.05)
	label2.outline_size = 0
	label2.position = Vector3(0.0, 1.04, 0.08)
	label2.rotation_degrees = Vector3(0.0, 0.0, 4.0)
	label2.shaded = true
	post_root.add_child(label2)
	# the bundle: a knotted cloth sack with a rolled paper, tied to the post
	bundle = Node3D.new()
	bundle.name = "Map bundle"
	post_root.add_child(bundle)
	bundle.position = Vector3(0.12, 0.0, -0.14)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(0.55, 0.28, 0.2)
	cloth.roughness = 0.95
	var sack := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.13
	sm.height = 0.22
	sack.mesh = sm
	sack.material_override = cloth
	sack.position = Vector3(0.0, 0.1, 0.0)
	sack.scale = Vector3(1.1, 0.9, 1.0)
	bundle.add_child(sack)
	var knot := MeshInstance3D.new()
	var km := SphereMesh.new()
	km.radius = 0.045
	km.height = 0.09
	knot.mesh = km
	knot.material_override = cloth
	knot.position = Vector3(0.0, 0.22, 0.0)
	bundle.add_child(knot)
	var paper := MeshInstance3D.new()
	var pc := CylinderMesh.new()
	pc.top_radius = 0.022
	pc.bottom_radius = 0.022
	pc.height = 0.26
	paper.mesh = pc
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.86, 0.78, 0.6)
	pmat.roughness = 0.9
	paper.material_override = pmat
	paper.position = Vector3(0.05, 0.2, 0.04)
	paper.rotation_degrees = Vector3(0.0, 0.0, 58.0)
	bundle.add_child(paper)
	bundle_pos = post_root.global_transform * Vector3(0.12, 0.1, -0.14)


# ---------------------------------------------------------------- prompts

func _nearest_chest(ppos: Vector3) -> int:
	var best := -1
	var best_d := OPEN_RANGE
	for i in chests.size():
		var c: Vector3 = chests[i].pos
		if absf(ppos.y - c.y) > 2.2:
			continue
		var d := Vector2(ppos.x - c.x, ppos.z - c.z).length()
		if d < best_d:
			best_d = d
			best = i
	return best


# Flat distance to the chest E would act on, INF if none in range.
func chest_dist(ppos: Vector3) -> float:
	var i := _nearest_chest(ppos)
	if i < 0:
		return INF
	var c: Vector3 = chests[i].pos
	return Vector2(ppos.x - c.x, ppos.z - c.z).length()


# E prompt (chests). An open chest has nothing more to do.
func prompt(ppos: Vector3) -> String:
	var i := _nearest_chest(ppos)
	if i < 0 or Rules.is_open(opened, i) or _opening == i:
		return ""
	return "E · Mở rương" if Rules.can_open(opened, i) else "E · Xem rương (đang khóa)"


func interact(ppos: Vector3) -> bool: # a coroutine: call it with await
	var i := _nearest_chest(ppos)
	if i < 0 or Rules.is_open(opened, i) or _opening == i:
		return false
	if not Rules.can_open(opened, i):
		game._toast("Rương khóa chặt. Phải lần theo mảnh bản đồ, mở những rương trước đã.")
		return true
	await open_chest(i)
	return true


func bundle_available() -> bool:
	return bundle != null and not sign_taken and not Rules.is_open(opened, 0)


# F prompt (the fragment at the sign).
func pickup_prompt(ppos: Vector3) -> String:
	if not bundle_available():
		return ""
	if Vector2(ppos.x - bundle_pos.x, ppos.z - bundle_pos.z).length() > PICK_RANGE or absf(ppos.y - bundle_pos.y) > 2.5:
		return ""
	return "F · Nhặt mảnh bản đồ"


func pickup(ppos: Vector3) -> bool:
	if pickup_prompt(ppos) == "":
		return false
	sign_taken = true
	_apply_visuals()
	if game.get("player_skills") != null:
		game.player_skills.play_clip("Farm_Harvest", 0.8)
	game.give_item("manh_ban_do", 1, false)
	game._toast(Rules.hint_for(0), true)
	return true


# ---------------------------------------------------------------- opening

# A coroutine (the GameService answers "treasure_open"): call it with await.
# Returns {coins, items, hint, last}, or {} when the chest stays locked.
func open_chest(i: int) -> Dictionary:
	if _opening >= 0 or not Rules.can_open(opened, i):
		return {}
	_opening = i
	# only the intent goes out: which chests are open is the service's state
	var r: Dictionary = await game.service.request("treasure_open", {"i": i})
	if not r.ok:
		_opening = -1
		return {}
	var mirrored := _core_opened()
	if mirrored.is_empty():
		while opened.size() < Rules.count():
			opened.append(false)
		opened[i] = true
	else:
		opened = mirrored
	# the reward, rebuilt from the events the service applied
	var reward := {"coins": 0, "items": {}, "hint": "", "last": false}
	for e in r.events:
		match str(e.get("type", "")):
			"grant":
				if str(e.kind) == "xu":
					reward.coins = int(reward.coins) + int(e.n)
				elif str(e.kind) == "item":
					reward.items[str(e.id)] = int(reward.items.get(str(e.id), 0)) + int(e.n)
			"treasure_opened":
				reward.hint = str(e.hint)
				reward.last = bool(e.last)
	var c: Dictionary = chests[i]
	# face the chest and play the reach-and-lift clip
	if game.player != null:
		var d: Vector3 = c.pos - game.player.global_position
		game.heading_angle = atan2(d.x, d.z)
	if game.get("player_skills") != null:
		game.player_skills.play_clip("Chest_Open", 0.9)
	if game.audio != null:
		game.audio.play_sfx("chest_open", c.pos)
	_animate_parts(c.lid, c.loot, c.glow)
	# the service has paid out (and used up the fragment that led here)
	var parts: Array[String] = ["+%d xu" % int(reward.coins)]
	var items: Dictionary = reward.items
	for id in items:
		parts.append("+%d %s" % [int(items[id]), Items.name_of(id)])
	var title := "Mở được %s!" % str(Rules.CHESTS[i].name)
	game._toast(title + "  " + "  ".join(parts), true)
	if str(reward.hint) != "":
		game._toast(str(reward.hint), true)
	elif bool(reward.last):
		game._toast("Tìm đủ ba rương báu! Đội mũ cối lên trông thật oai.", true)
	_opening = -1
	_apply_visuals()
	if game.has_method("save_now"):
		game.save_now()
	return reward


# The lid swinging up, the coins showing and the warm glint of a chest node
# made by build_chest_node.
func animate_lid(node: Node3D) -> void:
	if node == null or not node.has_meta("lid"):
		return
	_animate_parts(node.get_meta("lid"), node.get_meta("loot"), node.get_meta("glow"))


# The chest already open (no animation) or shut again.
func pose_lid(node: Node3D, open: bool) -> void:
	if node == null or not node.has_meta("lid"):
		return
	var glow: OmniLight3D = node.get_meta("glow")
	var lid: Node3D = node.get_meta("lid")
	for part in [lid, glow]:
		if part.has_meta("opening"):
			(part.get_meta("opening") as Tween).kill()
			part.remove_meta("opening")
	lid.rotation_degrees.x = -108.0 if open else 0.0
	(node.get_meta("loot") as Node3D).visible = open
	glow.visible = open
	glow.light_energy = 0.35 if open else 0.0
	var glints := node.get_node_or_null("Opening glints") as GPUParticles3D
	if glints != null:
		glints.emitting = false


func _animate_parts(lid: Node3D, loot: Node3D, glow: OmniLight3D) -> void:
	if lid.has_meta("opening"):
		return
	loot.visible = true
	glow.visible = true
	var glints := lid.get_parent().get_node_or_null("Opening glints") as GPUParticles3D
	if lid.is_inside_tree():
		var tw := lid.create_tween()
		lid.set_meta("opening", tw)
		tw.tween_interval(0.25)
		tw.tween_property(lid, "rotation_degrees:x", -108.0, 0.75).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_callback(func(): lid.remove_meta("opening"))
		var tg := glow.create_tween()
		glow.set_meta("opening", tg)
		tg.tween_interval(0.35)
		if glints != null:
			tg.tween_callback(glints.restart)
		tg.tween_property(glow, "light_energy", 1.4, 0.4)
		tg.tween_property(glow, "light_energy", 0.35, 2.5)
		tg.tween_callback(func(): glow.remove_meta("opening"))
	else:
		lid.rotation_degrees.x = -108.0
		glow.light_energy = 0.35
		if glints != null:
			glints.emitting = true


# ---------------------------------------------------------------- per frame

func update(_delta: float) -> void:
	_update_helmet()
	if compass == null:
		return
	var nxt := Rules.next_chest(opened)
	var show: bool = nxt >= 0 and game.inventory != null and game.inventory.has("manh_ban_do") and not bool(game.get("overview")) and game.camera != null and game.player != null
	compass.visible = show
	if not show:
		return
	var target := Rules.fuzzy_target(chests[nxt].pos, nxt)
	var p: Vector3 = game.player.global_position
	var to := Vector3(target.x - p.x, 0.0, target.z - p.z)
	var cam_f: Vector3 = -game.camera.global_transform.basis.z
	cam_f.y = 0.0
	if cam_f.length() < 0.01 or to.length() < 0.01:
		compass.set_bearing(0.0, to.length(), true)
		return
	cam_f = cam_f.normalized()
	var ang := atan2(cam_f.cross(to.normalized()).y, cam_f.dot(to.normalized()))
	compass.set_bearing(-ang, to.length(), to.length() < Rules.NEAR_M)


func _apply_visuals() -> void:
	if bundle != null:
		bundle.visible = bundle_available()
	for i in chests.size():
		var c: Dictionary = chests[i]
		var open := Rules.is_open(opened, i)
		if _opening == i or (open and (c.lid as Node3D).has_meta("opening")):
			continue
		(c.lid as Node3D).rotation_degrees.x = -108.0 if open else 0.0
		(c.loot as Node3D).visible = open
		var glow: OmniLight3D = c.glow
		glow.visible = open
		if open and glow.light_energy <= 0.0:
			glow.light_energy = 0.35


# The mũ cối stays in the bag only: the user asked for it off the player's head.
const SHOW_HELMET := false


func _update_helmet() -> void:
	var owned: bool = SHOW_HELMET and game.inventory != null and game.inventory.has("mu_coi") and helmet_on
	if helmet == null:
		if not owned:
			return
		helmet = _attach_helmet()
		if helmet == null:
			return
	helmet.visible = owned


func _attach_helmet() -> Node3D:
	var info: Dictionary = game.player_rig.get("realism", {})
	if info.is_empty() and game.has_method("_player_hand"):
		game._player_hand() # resolves the rig's realism info
		info = game.player_rig.get("realism", {})
	var model: Node = info.get("model")
	if model == null:
		return null
	var skel: Skeleton3D = null
	for s in model.find_children("", "Skeleton3D", true, false):
		skel = s
		break
	if skel == null or skel.find_bone("Head") < 0:
		return null
	var sc: float = float(info.get("scale", 1.0))
	var attach := BoneAttachment3D.new()
	attach.name = "Mu coi attachment"
	attach.bone_name = "Head"
	skel.add_child(attach)
	var holder := Node3D.new()
	attach.add_child(holder)
	var idx := skel.find_bone("Head")
	var rest := skel.get_bone_global_rest(idx)
	# oriented like the skeleton's rest space (the rig's bone axes are not
	# aligned with the body), at the crown of the child's head
	var crown := Vector3(0.0, 0.19 * 1.3 / 1.66 / sc - 0.05 / sc, 0.012 / sc)
	var fit := 1.0
	if bool(info.get("ai", false)):
		# the player's own model (scholar_rig.glb): Head bone at 0.92 m, a big
		# head of hair about 0.30 m wide whose crown sits round 1.15 m
		crown = Vector3(0.0, 0.2 / sc, -0.02 / sc)
		fit = 1.38
	holder.transform = rest.affine_inverse() * Transform3D(Basis.IDENTITY, rest.origin + crown)
	var hat := helmet_mesh()
	# wider over the big hair, but no taller (a scaled dome turns into a cone),
	# and the brim kept narrow so it doesn't read as a sombrero
	hat.scale = Vector3(fit, minf(fit, 1.0), fit) / maxf(sc, 0.001)
	if fit > 1.0:
		for part in hat.get_children():
			if part is MeshInstance3D and (part as MeshInstance3D).mesh is CylinderMesh and ((part as MeshInstance3D).mesh as CylinderMesh).bottom_radius > 0.14:
				part.scale *= Vector3(0.82, 1.0, 0.82)
	holder.add_child(hat)
	return attach


# A pith helmet (mũ cối): an olive-khaki dome, a narrow band and a brim
# sloping down all round, sized for a child's head.
static func helmet_mesh() -> Node3D:
	var root := Node3D.new()
	root.name = "Mu coi"
	var felt := StandardMaterial3D.new()
	felt.albedo_color = Color(0.4, 0.42, 0.27)
	felt.roughness = 0.78
	var band_m := StandardMaterial3D.new()
	band_m.albedo_color = Color(0.3, 0.31, 0.2)
	band_m.roughness = 0.7
	var dome := MeshInstance3D.new()
	var dm := SphereMesh.new()
	dm.radius = 0.106
	dm.height = 0.212
	dm.is_hemisphere = true
	dm.radial_segments = 24
	dm.rings = 10
	dome.mesh = dm
	dome.material_override = felt
	dome.scale = Vector3(1.0, 0.86, 1.08)
	root.add_child(dome)
	var brim := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.112
	bm.bottom_radius = 0.152
	bm.height = 0.03
	bm.radial_segments = 28
	brim.mesh = bm
	brim.material_override = felt
	brim.position = Vector3(0.0, -0.01, 0.0)
	brim.scale = Vector3(1.0, 1.0, 1.1)
	root.add_child(brim)
	var band := MeshInstance3D.new()
	var bn := CylinderMesh.new()
	bn.top_radius = 0.107
	bn.bottom_radius = 0.109
	bn.height = 0.022
	bn.radial_segments = 24
	band.mesh = bn
	band.material_override = band_m
	band.position = Vector3(0.0, 0.012, 0.0)
	band.scale = Vector3(1.0, 1.0, 1.08)
	root.add_child(band)
	var knob := MeshInstance3D.new()
	var kn := SphereMesh.new()
	kn.radius = 0.014
	kn.height = 0.018
	knob.mesh = kn
	knob.material_override = band_m
	knob.position = Vector3(0.0, 0.09, 0.0)
	root.add_child(knob)
	return root


# ---------------------------------------------------------------- save

# The service's copy of the opened chests (profile/flags/treasure_opened), or []
# when core has none yet. The local `opened` only mirrors it for the scene.
func _core_opened() -> Array:
	var core = game.get("core") if game != null else null
	if core == null:
		return []
	var v = core.get_at("profile/flags/treasure_opened", null)
	if not (v is Array):
		return []
	var out: Array = Rules.fresh()
	for k in mini((v as Array).size(), out.size()):
		out[k] = bool(v[k])
	return out


func to_dict() -> Dictionary:
	return Rules.to_dict(opened, sign_taken, helmet_on)


func from_dict(d: Dictionary) -> void:
	var st := Rules.from_dict(d)
	opened = st.opened
	var mirrored := _core_opened()
	if not mirrored.is_empty():
		opened = mirrored # core is the truth once it has the chests
	sign_taken = st.sign_taken
	helmet_on = st.helmet_on
	_apply_visuals()
