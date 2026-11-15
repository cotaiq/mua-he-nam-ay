extends Node3D
# W1.5 S2 (ADR-04): the world's small life moved out of SceneRebuilder.gd -
# falling leaves, butterflies, fireflies, dust motes, night ghosts and the
# world labels / facade signs. Shared state (scene_root, falling_leaves,
# butterflies, fireflies, motes, ghosts, world_labels, player, night, ...)
# stays on the game node and is reached through `game`. No expression was
# changed in the move.

var game  # SceneRebuilder.gd
const AlbumActions = preload("res://game/core/actions/AlbumActions.gd")

func _unlit_material(color_hex: String, opacity: float = 1.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color_hex)
	if opacity < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color.a = opacity
		material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return material


func _lit_material(color_hex: String, emissive_hex: String = "", double_side: bool = false) -> Material:
	if game.realism != null and emissive_hex == "" and not double_side:
		return game.realism.prop_material(Color(color_hex))
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color_hex)
	if emissive_hex != "":
		material.emission_enabled = true
		material.emission = Color(emissive_hex)
	if double_side:
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


func _respawn_leaf(leaf: Dictionary) -> void:
	var spot := [0.0, 0.0]
	if game.trunk_spots.size() > 0:
		spot = game.trunk_spots[randi() % game.trunk_spots.size()]
	leaf.node.position = Vector3(spot[0] + randf() * 3.6 - 1.8, 3.6 + randf() * 2.6, spot[1] + randf() * 3.6 - 1.8)


func _build_ambience() -> void:
	var leaf_mesh := QuadMesh.new()
	leaf_mesh.size = Vector2(0.18, 0.28)
	var leaf_mats := [_lit_material("#8eae47", "", true), _lit_material("#b7a444", "", true), _lit_material("#6c994c", "", true)]
	for i in 56:
		var leaf := MeshInstance3D.new()
		leaf.mesh = leaf_mesh
		leaf.material_override = leaf_mats[i % 3]
		game.scene_root.add_child(leaf)
		var entry := {"node": leaf, "phase": randf(), "speed": 0.45 + randf() * 0.4}
		game.falling_leaves.append(entry)
		_respawn_leaf(entry)
		leaf.position.y = randf() * 5.5

	var body_mesh := CylinderMesh.new()
	body_mesh.top_radius = 0.04
	body_mesh.bottom_radius = 0.04
	body_mesh.height = 0.36
	var wing_mesh := SphereMesh.new()
	wing_mesh.radius = 0.5
	wing_mesh.height = 1.0
	var body_mat := _lit_material("#4a3d2e")
	var butterfly_colors := ["#f2d06b", "#e8a7c0", "#f4efe0", "#9fc7e8"]
	var butterfly_spots := [[6.5, -10.0], [6.8, 6.0], [-20.0, -68.0], [-24.0, -80.0], [33.0, 40.0], [30.0, 52.0], [-14.0, 8.0], [-25.0, 4.0], [2.0, -32.0], [8.0, 20.0], [-40.0, 30.0], [7.0, -60.0]]
	var spot_i := 0
	for spot in butterfly_spots:
		var b := Node3D.new()
		game.scene_root.add_child(b)
		var body := MeshInstance3D.new()
		body.mesh = body_mesh
		body.material_override = body_mat
		body.rotation_degrees.x = 90.0
		b.add_child(body)
		var pair := []
		for side in [-1.0, 1.0]:
			var wing := MeshInstance3D.new()
			wing.mesh = wing_mesh
			wing.material_override = _lit_material(butterfly_colors[spot_i % 4])
			wing.position = Vector3(side * 0.055, 0.02, 0.0)
			wing.scale = Vector3(0.3, 0.035, 0.22)
			b.add_child(wing)
			pair.append(wing)
		game.butterflies.append({"node": b, "left": pair[0], "right": pair[1], "anchor": spot, "phase": randf(), "speed": 0.5 + randf() * 0.4, "r": 1.6 + randf() * 1.8, "color": spot_i % 4, "seen": false})
		spot_i += 1

	game.firefly_group = Node3D.new()
	game.firefly_group.name = "Đom đóm"
	game.firefly_group.visible = false
	game.scene_root.add_child(game.firefly_group)
	var glow_mesh := SphereMesh.new()
	glow_mesh.radius = 0.04
	glow_mesh.height = 0.08
	var glow_mat := _unlit_material("#d8ff8a")
	var anchors := []
	for i in 26:
		if game.water_spots.size() > 0:
			anchors.append(game.water_spots[(i * 37) % game.water_spots.size()])
	for i in 10:
		if game.trunk_spots.size() > 0:
			anchors.append(game.trunk_spots[(i * 211) % game.trunk_spots.size()])
	for anchor in anchors:
		var f := MeshInstance3D.new()
		f.mesh = glow_mesh
		f.material_override = glow_mat
		game.firefly_group.add_child(f)
		game.fireflies.append({"node": f, "anchor": anchor, "phase": randf(), "speed": 0.3 + randf() * 0.5, "r": 1.1 + randf() * 2.2, "seen": false})

	var dust_mesh := SphereMesh.new()
	dust_mesh.radius = 0.035
	dust_mesh.height = 0.07
	var dust_mat := _unlit_material("#f0e6c4", 0.35)
	var motes_root := Node3D.new()
	motes_root.name = "Bụi nắng"
	game.scene_root.add_child(motes_root)
	for i in 40:
		var e := MeshInstance3D.new()
		e.mesh = dust_mesh
		e.material_override = dust_mat
		e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		motes_root.add_child(e)
		game.motes.append({"node": e, "phase": i * 0.37, "r": 4.0 + (i % 5)})

	game.ghost_group = Node3D.new()
	game.ghost_group.name = "Ma đêm"
	game.ghost_group.visible = false
	game.scene_root.add_child(game.ghost_group)
	var ghost_mat := StandardMaterial3D.new()
	ghost_mat.albedo_color = Color(0.84, 0.89, 0.97, 0.46)
	ghost_mat.emission_enabled = true
	ghost_mat.emission = Color(0.5, 0.62, 0.8)
	ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var eye_mat := _lit_material("#2c3440")
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.34
	head_mesh.height = 0.68
	var skirt_mesh := CylinderMesh.new()
	skirt_mesh.top_radius = 0.0
	skirt_mesh.bottom_radius = 0.4
	skirt_mesh.height = 0.95
	var arm_mesh := SphereMesh.new()
	arm_mesh.radius = 0.1
	arm_mesh.height = 0.2
	var ghost_spots := [[3.0, -38.0], [-4.0, 16.0], [7.0, -62.0], [-6.0, 28.0], [1.0, -82.0], [10.0, 44.0], [-58.0, 8.0], [-20.0, -44.0]]
	var gi := 0
	for spot in ghost_spots:
		game.ghosts.append(_spawn_ghost(game.ghost_group, spot[0], spot[1], ghost_mat, eye_mat, head_mesh, skirt_mesh, arm_mesh))
		game.ghosts[gi].phase = gi * 1.37
		game.ghosts[gi].dir = 1.0 if gi % 2 else -1.0
		gi += 1
	# The manor's game.ghosts are real game.enemies now (Hồn ma wisps, placed by
	# Enemies.manor_wisp_points()); manor_ghosts stays empty.


func _spawn_ghost(parent: Node3D, x: float, z: float, ghost_mat: Material, eye_mat: Material, head_mesh: Mesh, skirt_mesh: Mesh, arm_mesh: Mesh) -> Dictionary:
	var g := Node3D.new()
	parent.add_child(g)
	var part := func(geo: Mesh, y: float, sx: float, sy: float, sz: float, ox: float, oz: float, mat: Material) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.mesh = geo
		mi.material_override = mat
		mi.position = Vector3(ox, y, oz)
		mi.scale = Vector3(sx, sy, sz)
		g.add_child(mi)
		return mi
	part.call(skirt_mesh, 0.62, 1.0, 1.0, 1.0, 0.0, 0.0, ghost_mat)
	part.call(head_mesh, 1.28, 1.0, 1.0, 1.0, 0.0, 0.0, ghost_mat)
	part.call(arm_mesh, 0.95, 1.0, 1.5, 1.0, -0.36, 0.05, ghost_mat).rotation_degrees.z = 50.0
	part.call(arm_mesh, 0.95, 1.0, 1.5, 1.0, 0.36, 0.05, ghost_mat).rotation_degrees.z = -50.0
	part.call(head_mesh, 1.32, 0.14, 0.17, 0.12, -0.12, 0.27, eye_mat)
	part.call(head_mesh, 1.32, 0.14, 0.17, 0.12, 0.12, 0.27, eye_mat)
	part.call(head_mesh, 1.08, 0.11, 0.16, 0.08, 0.0, 0.29, eye_mat)
	g.position = Vector3(x, 0.4, z)
	return {"node": g, "base": [x, z], "phase": randf() * 6.28, "dir": 1.0 if randf() < 0.5 else -1.0, "drift": 1.0, "floor": 0.0}


func _update_ambience(delta: float, time: float) -> void:
	for leaf in game.falling_leaves:
		var node: Node3D = leaf.node
		var sway := sin(time * 1.6 + leaf.phase * 6.28)
		node.position.x += sway * delta * 0.8
		node.position.y -= leaf.speed * delta
		node.position.z += cos(time * 1.2 + leaf.phase * 4.0) * delta * 0.5
		node.rotation_degrees = Vector3(time * 55.0 + leaf.phase * 180.0, leaf.phase * 360.0, sway * 24.0)
		if node.position.y < maxf(0.0, game._ground_height(node.position.x, node.position.z)) + 0.04:
			_respawn_leaf(leaf)
	for b in game.butterflies:
		var a: float = time * b.speed + b.phase * 6.28
		var node: Node3D = b.node
		node.position = Vector3(b.anchor[0] + sin(a) * b.r, 0.9 + sin(time * 1.9 + b.phase * 9.0) * 0.45 + sin(a * 0.7) * 0.3, b.anchor[1] + sin(a * 0.83) * b.r)
		node.rotation.y = -a
		var flap := sin(time * 16.0 + b.phase * 7.0) * 0.95
		b.left.rotation_degrees.z = -flap * 55.0
		b.right.rotation_degrees.z = flap * 55.0
		# W1.13: seen once the child comes near (spec §2.2-6, 6 m, once per
		# butterfly per session). Night notes buom_dem whatever the colour.
		if not b.seen and game.player != null:
			if Vector2(node.position.x - game.player.position.x, node.position.z - game.player.position.z).length() <= 6.0:
				b.seen = true
				var id: String = "buom_dem" if game.night else ["buom_vang", "buom_hong", "buom_trang", "buom_xanh"][int(b.get("color", 0)) % 4]
				AlbumActions.note(game, "con_trung", id, "trên đường đi")

	var drift_ghost := func(gh: Dictionary) -> void:
		var t: float = time * 0.5 + gh.phase
		var gx: float = gh.base[0] + sin(t * 0.7) * 2.4 * gh.drift
		var gz: float = gh.base[1] + cos(t * 0.45) * 5.0 * gh.dir * gh.drift
		var gy: float = 0.95 + sin(time * 1.2 + gh.phase) * 0.32 + (gh.floor if gh.floor > 0.0 else maxf(0.0, game._ground_height(gx, gz)))
		gh.node.position = Vector3(gx, gy, gz)
		gh.node.rotation = Vector3(sin(time * 0.9 + gh.phase) * 0.1, sin(t * 0.3) * 0.7, sin(time * 1.5 + gh.phase * 3.0) * 0.12)
	var ambient: bool = game.night and game.enemies == null
	if game.ghost_group.visible != ambient:
		game.ghost_group.visible = ambient
	if ambient:
		for gh in game.ghosts:
			drift_ghost.call(gh)
	if game.firefly_group.visible != game.night:
		game.firefly_group.visible = game.night
	if game.night:
		for f in game.fireflies:
			var a: float = time * f.speed + f.phase * 6.28
			var node: Node3D = f.node
			node.position = Vector3(f.anchor[0] + sin(a) * f.r, 0.5 + sin(time * 1.3 + f.phase * 11.0) * 0.5 + sin(a * 0.5) * 0.25, f.anchor[1] + cos(a * 0.9) * f.r)
			var s := 0.6 + absf(sin(time * 2.4 + f.phase * 20.0)) * 0.9
			node.scale = Vector3(s, s, s)
			# W1.13: seen once the child stands near the water (spec §2.2-6,
			# 8 m, once per firefly per session).
			if not f.seen and game.player != null:
				if Vector2(node.position.x - game.player.position.x, node.position.z - game.player.position.z).length() <= 8.0:
					f.seen = true
					AlbumActions.note(game, "con_trung", "dom_dom", "bờ nước")

	var player_pos: Vector3 = game.player.position
	var mote_i := 0
	for mote in game.motes:
		var node: Node3D = mote.node
		var a: float = time * 0.35 + mote.phase
		node.position = Vector3(player_pos.x + sin(a) * mote.r, player_pos.y + 1.2 + sin(time * 0.9 + mote_i) * 1.1, player_pos.z + cos(a * 0.8) * mote.r)
		var s := 0.0 if game.night else 0.6 + absf(sin(time * 2.0 + mote_i)) * 0.8
		node.scale = Vector3(s, s, s)
		node.visible = not game.night
		mote_i += 1


# --- World labels + HUD ---

func _add_world_labels() -> void:
	var gameplay: Dictionary = game.scene_data.get("gameplay", {})
	for item in gameplay.get("classrooms", []):
		_make_world_label("LỚP " + str(item.get("name", "")), game._vector3(item.get("position", [0, 0, 0])) + Vector3(0, 2.9, 0), Color("#d9bd68"), 15.0, "classroom")
	for item in gameplay.get("shops", []):
		_make_world_label(str(item.get("name", "")), game._vector3(item.get("position", [0, 0, 0])) + Vector3(0, 2.5, 0), Color("#78965f"), 24.0, "shop")
	for item in gameplay.get("landmarks", []):
		_make_world_label(str(item.get("name", "")), game._vector3(item.get("position", [0, 0, 0])), Color("#8f7bb8"), float(item.get("range", 40)), "landmark")


func _make_world_label(text: String, position: Vector3, color: Color, max_range: float, kind := "") -> void:
	var label := Label3D.new()
	label.text = text
	label.modulate = color
	label.font_size = 64
	label.outline_size = 12
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = position
	game.scene_root.add_child(label)
	game.world_labels.append({"node": label, "range": max_range, "kind": kind})


# The shop / classroom names become boards fixed on their facades
# (WorldSigns), once the colliders the facade rays need are in the world.
func _mount_signs() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	print("WORLD SIGNS mounted on their facades: %d / %d" % [preload("res://game/life/village/WorldSigns.gd").mount(game, game.world_labels), game.world_labels.size()])


func _update_world_labels() -> void:
	if game.overview:
		for item in game.world_labels:
			item.node.visible = false
		return
	var player_pos: Vector3 = game.player.position
	for item in game.world_labels:
		if item.get("mounted", false):
			continue # a real signboard now (WorldSigns): always there
		var node: Label3D = item.node
		var d := Vector2(player_pos.x - node.position.x, player_pos.z - node.position.z).length()
		node.visible = d <= item.range
