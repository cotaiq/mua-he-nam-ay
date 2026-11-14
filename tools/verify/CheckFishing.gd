extends RefCounted

# Fishing check (split out of VerifyGame.gd). `v` = the verifier tree.


# Fishing (3b Task 3): a real cast from the lotus pond's bank lands the
# bobber on the water, a forced bite is hooked, and a scripted reel policy
# (FishingRules.FightSim via Fishing.auto_reel) lands a fish for one bait.
static func run(v, scene) -> void:
	var f = scene.fishing
	v._check(f != null, "Fishing node exists")
	if f == null:
		return
	var FR = preload("res://game/life/activities/FishingRules.gd")
	scene.inventory.add("can_cau", 1)
	scene.give_item("moi_giun", 6, false) # one cast lands a fish, the rest cover the bait-rule sub-checks below
	scene.equip("can_cau", false)
	f.stand_at_water(Vector2(33.0, 42.0), Vector2(0.0, -1.0))
	await v._frames(6)
	v._check(scene._prompt() == "F · Quăng câu", "Rod near the pond prompts F · Quăng câu")
	var bait0: int = scene.inventory.count("moi_giun")
	var fish0 := 0
	for id in FR.SPECIES:
		fish0 += scene.inventory.count(id)
	v._check(f.press() and f.state != 0, "F with the rod near water casts")
	for i in 240:
		await v._frames(1)
		if f.state == 3: # Fishing.State.WAIT
			break
	# One more frame so the line has been redrawn since the landing tick.
	# Fishing updates the rod and the line's root from the player skeleton's
	# skeleton_updated (after the pose and its modifiers are applied and
	# hand_r has moved), so points[0] is the tip of the pose on screen.
	await v._frames(1)
	var landed_ok: bool = f.state == 3 and f.bobber.visible and absf(f.bobber_pos.y - f.surface_y(f.target.x, f.target.z)) < 0.05
	v._check(landed_ok, "The bobber lands on the water surface")
	var tip_now: Vector3 = f._tip()
	v._check(f.points.size() == 13 and f.points[0].distance_to(tip_now) < 0.1, "The line hangs from the rod tip")
	v._check(f.force_bite() and f.hook(), "A forced bite can be hooked")
	f.auto_reel = true
	await v._frames(20) # a couple seconds into the fight, for the mid-fight capture
	await v._capture("godot-fishing.png")
	var ticks0 := Engine.get_physics_frames()
	while f.state == 5 and Engine.get_physics_frames() - ticks0 < 30 * Engine.physics_ticks_per_second: # Fishing.State.FIGHT
		await v.physics_frame
	f.auto_reel = false
	var fish1 := 0
	for id in FR.SPECIES:
		fish1 += scene.inventory.count(id)
	if fish1 != fish0 + 1:
		print("DIAG fishing: state=%d result=%s fish0=%d fish1=%d bait=%d toast=%s" % [f.state, f.result_kind, fish0, fish1, scene.inventory.count("moi_giun"), scene.toast_label.text])
	v._check(fish1 == fish0 + 1 and scene.inventory.count("moi_giun") == bait0 - 1, "Fishing lands a fish for one bait")
	f.cancel()
	scene.equip("tay_khong", false)
	await v._frames(2)
	v._check(f.state == 0 and not f.bobber.visible and not f.line_node.visible, "Fishing state resets on cancel")

	# Bait ledger (3b Task 3 ruling, carried into Task 6): a cancel before any
	# bite (move or E) spends nothing; only a bite's outcome — landed, late,
	# or snapped — consumes the bait already committed to that cast.
	scene.equip("can_cau", false)
	f.stand_at_water(Vector2(33.0, 42.0), Vector2(0.0, -1.0))
	await v._frames(4)
	var bait_cancel0: int = scene.inventory.count("moi_giun")
	v._check(f.press() and f.state != 0, "Cast for the cancel-keeps-bait check")
	for i in 240:
		await v._frames(1)
		if f.state == 3: # State.WAIT
			break
	f.cancel("Thôi câu.")
	await v._frames(2)
	v._check(f.state == 0 and scene.inventory.count("moi_giun") == bait_cancel0, "Cancelling before any bite keeps the bait")

	# A late hook (no F within HOOK_WINDOW of the plunge) still consumes the
	# bait: Fishing._physics_process auto-misses past FishingRules.HOOK_WINDOW.
	f.stand_at_water(Vector2(33.0, 42.0), Vector2(0.0, -1.0))
	await v._frames(4)
	var bait_late0: int = scene.inventory.count("moi_giun")
	v._check(f.press() and f.state != 0, "Cast for the late-hook check")
	for i in 240:
		await v._frames(1)
		if f.state == 3: # State.WAIT
			break
	v._check(f.force_bite(), "Force a bite for the late-hook check")
	var late_ticks0 := Engine.get_physics_frames()
	while f.state == 4 and Engine.get_physics_frames() - late_ticks0 < 2 * Engine.physics_ticks_per_second: # State.BITE
		await v.physics_frame
	if f.state == 4:
		print("DIAG late hook: still in BITE after 2s, t=%.2f" % f.t)
	v._check(f.state != 4, "An untouched bite times out")
	for i in 90:
		await v._frames(1)
		if f.state == 0:
			break
	v._check(scene.inventory.count("moi_giun") == bait_late0 - 1, "A late hook still consumes the bait")

	# A snapped line (tension pinned out of the safe band for too long) also
	# consumes the bait: force it by reeling nonstop past FightSim's 90-tension
	# ceiling.
	scene.equip("can_cau", false)
	f.stand_at_water(Vector2(33.0, 42.0), Vector2(0.0, -1.0))
	await v._frames(4)
	var bait_snap0: int = scene.inventory.count("moi_giun")
	v._check(f.press() and f.state != 0, "Cast for the snapped-line check")
	for i in 240:
		await v._frames(1)
		if f.state == 3: # State.WAIT
			break
	v._check(f.force_bite() and f.hook(), "Hook for the snapped-line check")
	f.reel_override = 1
	var snap_ticks0 := Engine.get_physics_frames()
	while f.state == 5 and Engine.get_physics_frames() - snap_ticks0 < 8 * Engine.physics_ticks_per_second: # State.FIGHT
		await v.physics_frame
	f.reel_override = -1
	if f.result_kind != "snapped":
		print("DIAG snapped line: state=%d result=%s" % [f.state, f.result_kind])
	v._check(f.result_kind == "snapped", "Reeling nonstop snaps the line")
	for i in 90:
		await v._frames(1)
		if f.state == 0:
			break
	v._check(scene.inventory.count("moi_giun") == bait_snap0 - 1, "A snapped line still consumes the bait")
	f.cancel()
	await v._frames(2)

	# Cancel after the bite (final-review I1): bailing out of a fight with a
	# move/E/tool switch spends the bait, same as the line snapping.
	scene.equip("can_cau", false)
	f.stand_at_water(Vector2(33.0, 42.0), Vector2(0.0, -1.0))
	await v._frames(4)
	var bait_fight0: int = scene.inventory.count("moi_giun")
	v._check(f.press() and f.state != 0, "Cast for the cancel-mid-fight check")
	for i in 240:
		await v._frames(1)
		if f.state == 3: # State.WAIT
			break
	v._check(f.force_bite() and f.hook() and f.state == 5, "Hook for the cancel-mid-fight check")
	await v._frames(10)
	f.cancel("Thôi câu.")
	await v._frames(2)
	v._check(f.state == 0 and scene.inventory.count("moi_giun") == bait_fight0 - 1, "Cancelling mid-fight still consumes the bait")
	scene.equip("tay_khong", false)
	await v._frames(2)
