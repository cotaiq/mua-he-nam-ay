extends "res://tests/TestCase.gd"
# A closed Meshy prop must not be mistaken for an openable chest: the lid
# must rise without taking the body, collider or loot with it.

const Treasure = preload("res://game/mountain/Treasure.gd")


class MissingModel:
	extends "res://game/mountain/Treasure.gd"
	func _chest_scene() -> PackedScene:
		return null


func _bounds(node: Node3D, relative: Transform3D = Transform3D.IDENTITY) -> AABB:
	var bounds := AABB()
	var first := true
	if node is MeshInstance3D and node.mesh != null:
		bounds = relative * node.mesh.get_aabb()
		first = false
	for child in node.get_children():
		if not child is Node3D or child is CollisionObject3D:
			continue
		var b := _bounds(child, relative * child.transform)
		if b.size.length_squared() <= 0.000001:
			continue
		bounds = b if first else bounds.merge(b)
		first = false
	return bounds


func test_textured_chest_lid_opens_from_the_back_without_moving_the_box() -> void:
	var builder := Treasure.new()
	var chest := builder.build_chest_node(Vector3.ZERO, Vector3.BACK)
	var lid: Node3D = chest.get_meta("lid")
	var body := chest.get_node_or_null("Chest body") as MeshInstance3D
	check(body != null and body.mesh is ArrayMesh, "the chest uses the textured Meshy body, not the old solid box")
	if body != null:
		var material := body.mesh.surface_get_material(0) as BaseMaterial3D
		check(material != null and material.albedo_texture != null, "the wood grain and brass use the generated texture")
		var before := body.transform
		var bounds := _bounds(chest)
		check(bounds.size.x > 0.55 and bounds.size.x < 0.72 and bounds.size.y < 0.62 and bounds.size.z < 0.52, "the new prop fits the existing small chest footprint: %s" % bounds)
		var lid_bounds := _bounds(lid)
		var front := lid_bounds.get_center()
		front.z = lid_bounds.end.z
		var closed := lid.transform * front
		builder.pose_lid(chest, true)
		var raised := lid.transform * front
		check(raised.y > closed.y + 0.2, "opening lifts the front of the lid instead of sinking it into the box")
		check(body.transform == before, "only the lid moves")
		check((chest.get_meta("loot") as Node3D).visible, "opening reveals the loot")
		builder.pose_lid(chest, false)
		check(not (chest.get_meta("loot") as Node3D).visible and is_zero_approx(lid.rotation.x), "closing restores the original pose")
	builder.free()


func test_fitted_collision_and_hollow_interior_follow_the_two_shells() -> void:
	var builder := Treasure.new()
	var chest := builder.build_chest_node(Vector3.ZERO, Vector3.BACK)
	var body := chest.get_node_or_null("Chest body") as MeshInstance3D
	var lid: Node3D = chest.get_meta("lid")
	var fixed := chest.get_node_or_null("Chest collision") as StaticBody3D
	var moving := lid.get_node_or_null("Lid collision") as StaticBody3D
	check(fixed != null and moving != null, "the body and moving lid each have a fitted collider")
	if fixed != null and moving != null and body != null:
		var a := fixed.get_child(0) as CollisionShape3D
		var b := moving.get_child(0) as CollisionShape3D
		check(a.shape is ConvexPolygonShape3D and b.shape is ConvexPolygonShape3D, "collision comes from the fitted meshes")
		var hull := a.shape as ConvexPolygonShape3D
		var bounds := body.mesh.get_aabb()
		for point in hull.points:
			check(bounds.grow(0.002).has_point(point), "body collision stays within the drawn shell")
		var was := moving.transform
		builder.pose_lid(chest, true)
		check(moving.transform == was and moving.get_parent() == lid, "the lid carries its collider while the fixed box stays put")
		check(body.mesh.get_surface_count() >= 2, "the open box has its own wooden lining, not an empty back face")
	builder.free()


func test_missing_model_keeps_the_procedural_chest_openable() -> void:
	var builder := MissingModel.new()
	var chest := builder.build_chest_node(Vector3.ZERO, Vector3.BACK)
	check(chest.get_node_or_null("Chest body") == null, "a missing asset uses the procedural shell")
	check(chest.get_meta("lid") is Node3D and chest.get_meta("loot") is Node3D and chest.get_meta("glow") is OmniLight3D, "the fallback keeps the public chest parts")
	var solid := false
	for child in chest.get_children():
		if child is StaticBody3D and child.get_child_count() > 0:
			solid = child.get_child(0) is CollisionShape3D
	check(solid, "the fallback still blocks the player")
	builder.pose_lid(chest, true)
	near((chest.get_meta("lid") as Node3D).rotation_degrees.x, -108.0, "the fallback opens to the same angle")
	check((chest.get_meta("loot") as Node3D).visible, "the fallback reveals its gold")
	builder.free()


func test_opening_has_a_finite_gold_sparkle_but_loading_open_does_not_replay_it() -> void:
	var builder := Treasure.new()
	var chest := builder.build_chest_node(Vector3.ZERO, Vector3.BACK)
	var particles := chest.find_child("Opening glints", true, false) as GPUParticles3D
	check(particles != null, "the chest has a small opening effect")
	if particles != null:
		check(particles.one_shot and not particles.emitting and particles.amount <= 32, "closed chests spend nothing on a looping effect")
		builder.pose_lid(chest, true)
		check(not particles.emitting, "restoring an opened save does not burst again")
		builder.pose_lid(chest, false)
		builder.animate_lid(chest)
		check(particles.emitting, "a real opening starts the brief gold glints")
	builder.free()


func test_sync_keeps_a_live_opening_swing_and_closing_cancels_it() -> void:
	var builder := Treasure.new()
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child.call_deferred(builder)
	await tree.process_frame
	var chest := builder.build_chest_node(Vector3.ZERO, Vector3.BACK)
	var lid: Node3D = chest.get_meta("lid")
	builder.chests.append({"node": chest, "lid": lid, "loot": chest.get_meta("loot"), "glow": chest.get_meta("glow")})
	builder.opened = [true]
	builder.animate_lid(chest)
	builder._apply_visuals()
	near(lid.rotation_degrees.x, 0.0, "a state sync must not snap the lid past its opening animation")
	await tree.create_timer(0.55).timeout
	check(lid.rotation_degrees.x < -1.0 and lid.rotation_degrees.x > -108.0, "the live tween lifts the lid gradually")
	builder.pose_lid(chest, false)
	await tree.create_timer(0.6).timeout
	near(lid.rotation_degrees.x, 0.0, "a restored closed pose stays closed after the old tween would finish")
	check(not (chest.get_meta("loot") as Node3D).visible, "closing also hides the loot")
	builder.queue_free()
	await tree.process_frame
