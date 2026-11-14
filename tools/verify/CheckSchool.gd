extends RefCounted

# School lessons and archery checks (split out of VerifyGame.gd).
# `v` = the verifier tree.

const LessonBank = preload("res://game/life/school/LessonBank.gd")


# School lessons (3c Task 3): walk in through lớp 3A's opened door to the
# seat, sit (Sitting_Idle), answer with the keys while tool cycling stays
# off, get paid, stand up; then the cooldown toast, and nobody in class at
# night.
static func run_school(v, scene, player_anim: AnimationPlayer, start: Vector3, pinned_unix: float) -> void:
	var sd = scene.school
	v._check(sd != null, "SchoolDay is set up")
	if sd == null:
		return
	sd.lesson_last_unix = -1.0
	scene.combat.invulnerable_until = 1e9
	scene.player.position = Vector3(-35.8, scene._ground_height(-35.8, -89.0) + 0.5, -89.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(20)
	v._check(sd.teacher != null and sd.teacher.visible, "The teacher is at the board in class hours")
	# the school's repairs: solid benches, gable walls, an open doorway, a marked class
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.2
	var bench_hits := 0
	for c in [Vector2(-34.9, -86.0), Vector2(-31.1, -86.0), Vector2(-8.9, -68.0), Vector2(-5.1, -68.0)]:
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = cap
		q.transform = Transform3D(Basis.IDENTITY, Vector3(c.x, scene._ground_height(c.x, c.y) + 0.9, c.y))
		q.collision_mask = scene.player.collision_mask
		if not space.intersect_shape(q, 1).is_empty():
			bench_hits += 1
	v._check(bench_hits == 4, "The stone benches in the school yard are solid (%d of 4 hit)" % bench_hits)
	v._check(scene.scene_root.find_child("School gables", true, false) != null, "The classroom roofs have their gable walls")
	v._check(scene.scene_root.find_child("Lop3A door leaf", true, false) != null, "The open 3A door leaf is solid")
	v._check(sd._marker != null, "Lớp 3A is marked for the player (gold sign, arrow)")
	var flag_cloth := scene.scene_root.find_child("School flag", true, false) as MeshInstance3D
	v._check(flag_cloth != null and flag_cloth.material_override is ShaderMaterial and (flag_cloth.mesh as ArrayMesh).get_surface_count() == 1, "The school flag is wind-blown cloth with its whole star")
	var pole_q := PhysicsShapeQueryParameters3D.new()
	var pole_cap := CapsuleShape3D.new()
	pole_cap.radius = 0.25
	pole_cap.height = 1.2
	pole_q.shape = pole_cap
	pole_q.transform = Transform3D(Basis.IDENTITY, Vector3(-20.0, 1.3, -87.0))
	pole_q.collision_mask = scene.player.collision_mask
	v._check(not space.intersect_shape(pole_q, 1).is_empty(), "The flagpole and its top step are solid")
	var seat: Vector3 = sd.seat_point()
	var walked: bool = await v._walk(scene, [Vector3(-37.0, 0.0, -89.0), Vector3(-38.7, 0.0, -89.0), Vector3(seat.x + 0.72, 0.0, seat.z)])
	v._check(walked, "The player walks into lớp 3A through its door to the seat")
	await v._frames(4)
	var school_prompt: String = scene._prompt()
	v._check(school_prompt == "E · Vào học", "The seat prompts E · Vào học (got %s)" % school_prompt)
	var coins0: int = scene.inventory.coins
	var vo0: int = scene.inventory.count("vo")
	var equipped0: String = scene.equipped
	var st = scene.stats
	var xp0: int = v._total_xp(st)
	scene._interact()
	await v._frames(50)
	v._check(sd.seated and sd.panel != null and v.paused, "E at the seat sits the player and opens the lesson")
	v._check(player_anim != null and player_anim.current_animation == "Sitting_Idle", "Seated player plays Sitting_Idle (got %s)" % (player_anim.current_animation if player_anim != null else "none"))
	var sp: Vector3 = scene.player.position
	v._check(Vector2(sp.x - seat.x, sp.z - seat.z).length() < 0.1, "The player is snapped to the seat")
	await v._capture("godot-lesson.png")
	var panel = sd.panel
	if panel == null:
		return
	# The first question is answered with the number key matching its actual
	# correct index (read from the panel), so the whole lesson scores 5/5 and
	# the reward totals below are exact; the tool keys must not cycle meanwhile.
	var q0: Dictionary = panel.current()
	var key := InputEventKey.new()
	var key_code := KEY_1 + int(q0.answer_index)
	key.physical_keycode = key_code
	key.keycode = key_code
	key.pressed = true
	Input.parse_input_event(key)
	await v._frames(3)
	var key_up := key.duplicate()
	key_up.pressed = false
	Input.parse_input_event(key_up)
	await v._frames(2)
	v._check(panel.answered and panel.correct == 1, "The number key matching the correct choice answers Q1 right")
	v._check(scene.equipped == equipped0, "Number keys do not cycle tools while the lesson is open")
	panel.advance()
	while not panel.finished:
		panel.answer(int(panel.current().answer_index))
		panel.advance()
	var n: int = panel.correct
	v._check(n == LessonBank.QUESTIONS, "Answering with the correct indices scores 5/5")
	# panel.result is finish_lesson()'s own payout dict (the old +120 quest bonus
	# is gone; the lesson pays only its own KN and xu)
	var result: Dictionary = panel.result
	v._check(int(result.get("xp", 0)) == 40, "5/5 pays 40 KN-worth (8 per correct answer)")
	v._check(int(result.get("xu", 0)) == 10, "5/5 pays 10 xu (2 per correct answer)")
	v._check(scene.inventory.coins == coins0 + 10, "The lesson's 10 xu land in the bag")
	v._check(v._total_xp(st) - xp0 >= 40, "The lesson's KN is actually credited")
	v._check(scene.inventory.count("vo") == vo0 + 1, "5/5 earns a Vở")
	v._check(sd.lesson_done_today(), "Học một tiết is done today")
	panel.advance() # the results: E closes
	await v._frames(5)
	v._check(not v.paused and not sd.seated and not scene.movement_locked, "Closing the lesson stands the player up")
	await v._frames(30)
	scene._interact()
	var cool_toast := "Em vừa học xong, nghỉ chút đã (còn 30 phút)."
	v._check(scene.toast_label.text == cool_toast or cool_toast in scene.toast_queue, "Cooldown toast after a lesson (got %s / %s)" % [scene.toast_label.text, scene.toast_queue])
	scene.clock.override_unix = pinned_unix + 9.0 * 3600.0 # 18:00
	await v._frames(75)
	v._check(sd.teacher != null and not sd.teacher.visible, "No teacher outside class hours")
	v._check(sd.refusal() == "Giờ này lớp nghỉ rồi.", "At 18:00 the class is closed")
	scene.clock.override_unix = pinned_unix
	sd.lesson_last_unix = -1.0
	scene.combat.invulnerable_until = 0.0
	scene.player.position = start
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(20)


# Archery (3b Task 5): the Bow_Draw clip actually moves the arms, a shot at a
# frozen bird hits and downs it for long_chim, and a stuck arrow can be
# picked back up.
static func run_archery(v, scene, player_anim: AnimationPlayer, start: Vector3) -> void:
	var arch = scene.archery
	v._check(arch != null, "Archery node exists")
	if arch == null:
		return
	# Open, dry ground (already used for the combat spawns above), not the
	# pond bank _check_fishing left the player standing on — a shot fired
	# over water would fly forever instead of sticking.
	scene.player.global_position = Vector3(start.x, scene._ground_height(start.x, start.z) + 0.5, start.z)
	scene.notify_teleport()
	scene.player.velocity = Vector3.ZERO
	scene.heading_angle = 0.0
	if scene.player_visual != null:
		scene.player_visual.rotation = Vector3(0.0, 0.0, 0.0)
	await v._frames(3)
	var info: Dictionary = scene.player_rig.get("realism", {})
	var model: Node = info.get("model")
	var skel: Skeleton3D = null
	if model != null:
		var skels := model.find_children("", "Skeleton3D", true, false)
		if not skels.is_empty():
			skel = skels[0]
	v._check(skel != null, "Player skeleton is reachable for the bow-clip check")

	# "Bow clips move the arms": after 0.8 s of Bow_Draw the left hand is
	# farther from spine_03 than at Idle (drawing a bow pulls the bow arm
	# out). Driven through the real begin_draw()/hold_override path — not a
	# direct player_anim.play() — because SceneRebuilder re-asserts
	# PlayerSkills.anim_override() every physics tick, which would just fight
	# a clip set from outside that machinery.
	if skel != null and player_anim != null and player_anim.has_animation("Bow_Draw"):
		var hand_i: int = preload("res://game/PlayerBones.gd").find(skel, "hand_l")
		var spine_i: int = preload("res://game/PlayerBones.gd").find(skel, "spine_03")
		scene.equip("tay_khong", false)
		arch.hold_override = 0
		var idle_seen := [0.0]
		var on_idle := func() -> void:
			idle_seen[0] = maxf(float(idle_seen[0]), (skel.get_bone_global_pose(hand_i).origin).distance_to(skel.get_bone_global_pose(spine_i).origin) * skel.global_transform.basis.get_scale().x)
		skel.skeleton_updated.connect(on_idle)
		await v._frames(6)
		skel.skeleton_updated.disconnect(on_idle)
		var idle_dist: float = idle_seen[0]
		scene.inventory.add("cung", 1)
		scene.inventory.add("mui_ten", 5)
		scene.equip("cung", false)
		arch.hold_override = 1
		# the drawn pose is laid over the legs' clip by UpperBodyOverlay /
		# BowAimModifier inside the skeleton's update: read it there (between
		# updates a pose read can land before the modifiers ran)
		var seen := [0.0]
		var on_pose := func() -> void:
			seen[0] = maxf(float(seen[0]), (skel.get_bone_global_pose(hand_i).origin).distance_to(skel.get_bone_global_pose(spine_i).origin) * skel.global_transform.basis.get_scale().x)
		skel.skeleton_updated.connect(on_pose)
		var draw_t0: float = scene.elapsed
		while scene.elapsed - draw_t0 < 0.8:
			await v._frames(1)
		skel.skeleton_updated.disconnect(on_pose)
		var draw_dist: float = seen[0]
		if draw_dist <= idle_dist:
			print("DIAG bow clip: idle_dist=%.3f draw_dist=%.3f anim=%s" % [idle_dist, draw_dist, player_anim.current_animation])
		v._check(draw_dist > idle_dist, "Bow_Draw (0.8 s) moves the left hand farther from spine_03 than Idle")
		scene.toast_label.text = "" # clear any leftover toast (e.g. fishing's) for a clean capture
		await v._capture("godot-archery.png") # drawn bow, camera blended over the right shoulder
		arch.hold_override = -1
		await v._frames(90) # let the string release back down before the next sub-check
		scene.equip("tay_khong", false)
		await v._frames(2)

	# "Stuck arrows can be picked up": a shot at open ground (away from any
	# bird) sticks, and F within range picks it up for one mui_ten.
	var fwd := Vector3(sin(scene.heading_angle), 0.0, cos(scene.heading_angle))
	var ground_target: Vector3 = scene.player.global_position + fwd * 6.0
	ground_target.y = scene._ground_height(ground_target.x, ground_target.z)
	var arrows0: int = scene.inventory.count("mui_ten")
	var shot_ok: bool = arch.draw_and_shoot(ground_target, 1.0)
	v._check(shot_ok, "Drawing fully and shooting at open ground looses an arrow")
	var stick_ticks0 := Engine.get_physics_frames()
	while arch.stuck.is_empty() and Engine.get_physics_frames() - stick_ticks0 < 2 * Engine.physics_ticks_per_second:
		await v.physics_frame
	v._check(not arch.stuck.is_empty(), "The arrow sticks where it lands")
	if not arch.stuck.is_empty():
		var arrow_node: Node3D = arch.stuck[0].node
		scene.player.global_position = arrow_node.global_position
		scene.notify_teleport()
		scene.player.velocity = Vector3.ZERO
		await v._frames(3)
		var picked: bool = arch.try_pickup()
		if not picked:
			print("DIAG stuck pickup: player=%s arrow=%s stuck=%d" % [scene.player.global_position, arrow_node.global_position, arch.stuck.size()])
		v._check(picked and arch.stuck.is_empty() and scene.inventory.count("mui_ten") == arrows0, "Stuck arrows can be picked up (spent arrow returned)")

	# "Arrow hits a bird": bird 0, frozen 10 m ahead at chest height, is hit,
	# downed, lands, and the pickup gives long_chim.
	v._check(scene.birds.size() > 0, "At least one bird exists")
	if scene.birds.is_empty():
		return
	var bird0: Node3D = scene.birds[0]
	var chest: Vector3 = scene.player.global_position + Vector3(0.0, 1.2, 0.0) + fwd * 10.0
	# birds_frozen only stops the natural flight loop from moving a bird once
	# it has a snapshot of that bird's transform; grab one frame of freeze
	# first, then move the bird and overwrite the snapshot itself so it stays
	# put at `chest` on every following tick instead of snapping back.
	arch.birds_frozen = true
	await v._frames(2)
	bird0.global_position = chest
	if arch._frozen.has(bird0):
		arch._frozen[bird0] = bird0.transform
	await v._frames(3)
	var hit_ok: bool = arch.draw_and_shoot(bird0.global_position, 1.0)
	v._check(hit_ok, "Drawing fully and shooting at the frozen bird looses an arrow")
	var hit_ticks0 := Engine.get_physics_frames()
	while arch.last_hit_bird != bird0 and Engine.get_physics_frames() - hit_ticks0 < 2 * Engine.physics_ticks_per_second:
		await v.physics_frame
	v._check(arch.last_hit_bird == bird0 and arch.downed.has(bird0), "The arrow hits the frozen bird")
	var land_ticks0 := Engine.get_physics_frames()
	while arch.downed.has(bird0) and not arch.downed[bird0].landed and Engine.get_physics_frames() - land_ticks0 < 3 * Engine.physics_ticks_per_second:
		await v.physics_frame
	var bird_landed: bool = arch.downed.has(bird0) and arch.downed[bird0].landed
	if not bird_landed:
		print("DIAG bird land: downed=%s" % [arch.downed.get(bird0)])
	v._check(bird_landed, "The hit bird falls and lands")
	scene.player.global_position = bird0.global_position
	scene.notify_teleport()
	scene.player.velocity = Vector3.ZERO
	await v._frames(3)
	var feather0: int = scene.inventory.count("long_chim")
	var picked_bird: bool = arch.try_pickup()
	v._check(picked_bird and scene.inventory.count("long_chim") > feather0, "Picking up the downed bird gives long_chim")
	arch.birds_frozen = false
	scene.equip("tay_khong", false)
	await v._frames(2)
