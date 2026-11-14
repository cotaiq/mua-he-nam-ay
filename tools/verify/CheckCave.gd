extends RefCounted

# Cave checks (split out of VerifyGame.gd). `v` = the verifier tree.

const Tools = preload("res://game/life/Tools.gd")


# Wave 4 Task 4: Hang Dơi, the flashlight and the treasure chain. The cave
# is built into the cliff (the mouth is open to the player's collision, the
# tunnel stays under the mountain, the big chamber is flat and 14 m+
# across); the flashlight is bought at Tạp hóa and switched with F; the
# player walks for real down the side trail from the summit, picks up the
# first map fragment at the sign, walks into the dark cave with the lamp
# lit and opens chest 1 with E: it pays once, plays Chest_Open and swings
# its lid, and the opening is saved.
static func run_cave(v, scene) -> void:
	var c = scene.cave
	var t = scene.treasure
	v._check(c != null and c.ok and t != null, "Hang Dơi and the treasure chests are built")
	if c == null or t == null:
		return
	for act in ["move_forward", "move_back", "move_left", "move_right", "move_run", "move_jump", "act_interact", "act_pickup"]:
		Input.action_release(act)
	scene.combat.invulnerable_until = 1e12
	var fl: Vector2 = c.big_chamber_floor()
	v._check(fl.x >= 14.0 and fl.y >= 14.0, "The big chamber's flat floor is at least 14 m across (%.1f x %.1f m)" % [fl.x, fl.y])
	var mid: Vector3 = c.big_chamber_center()
	v._check(scene.mountains.height(mid.x, mid.z) > mid.y + 10.0, "The big chamber lies deep under the mountain (%.1f m of rock above the floor)" % (scene.mountains.height(mid.x, mid.z) - mid.y))
	v._check(c.cover_min > 0.4, "Past the mouth the tunnel never breaks the surface (least rock %.2f m)" % c.cover_min)
	var space: PhysicsDirectSpaceState3D = scene.player.get_world_3d().direct_space_state
	# the mountain's collision does not block the mouth: nothing solid along the axis
	var q := PhysicsRayQueryParameters3D.create(c.point_at(-3.0, 0.0) + Vector3(0, 1.0, 0), c.point_at(7.0, 0.0) + Vector3(0, 1.0, 0))
	q.exclude = [scene.player.get_rid()]
	var blocked: Dictionary = space.intersect_ray(q)
	v._check(blocked.is_empty(), "Nothing solid blocks the cave mouth at chest height (%s)" % str(blocked.get("position", "")))
	# the jungle round the mouth: trunks collide, but none stands on the side
	# trail or the apron, and the vine curtain over the mouth is not solid
	var jg = c.jungle
	if jg != null and jg.ok:
		var bad := 0
		for tb in jg.trees + jg.bamboo:
			var bp: Vector3 = tb[0]
			if jg.trail_dist(bp.x, bp.z) < jg.TRUNK_TRAIL - 0.3 or jg.on_apron(bp.x, bp.z, scene.mountains.height(bp.x, bp.z)):
				bad += 1
		var shapes: int = jg.body.get_child_count() if jg.body != null else 0
		v._check(jg.trees.size() >= 60 and shapes >= jg.trees.size() + jg.bamboo.size() and bad == 0, "The jungle round Hang Dơi: %d trees, %d trunk colliders, %d on the side trail or the apron" % [jg.trees.size(), shapes, bad])
		var qv := PhysicsRayQueryParameters3D.create(c.point_at(-3.0, 0.0) + Vector3(0, 1.75, 0), c.point_at(2.0, 0.0) + Vector3(0, 1.75, 0))
		qv.exclude = [scene.player.get_rid()]
		var vh: Dictionary = space.intersect_ray(qv)
		v._check(vh.is_empty() and jg.vines.size() >= 40, "The vine curtain over the mouth has no collision at head height (%d vines, %s)" % [jg.vines.size(), str(vh.get("position", ""))])
	var down := PhysicsRayQueryParameters3D.create(mid + Vector3(0, 2.0, 0), mid - Vector3(0, 2.0, 0))
	var hit: Dictionary = space.intersect_ray(down)
	v._check(not hit.is_empty() and absf(hit.position.y - mid.y) < 0.15, "The big chamber has a solid floor (%s)" % str(hit.get("position", "none")))
	# the flashlight at Tạp hóa Cô Lan, 30 xu base price
	scene.inventory.add_coins(200)
	var panel = scene.shops_open(2)
	var coins0: int = scene.inventory.coins
	var bought: bool = panel != null and await panel.buy("den_pin", 1)
	v._check(bought and scene.inventory.has("den_pin") and coins0 - scene.inventory.coins >= 27 and coins0 - scene.inventory.coins <= 33, "Tạp hóa sells the flashlight for about 30 xu (paid %d)" % (coins0 - scene.inventory.coins))
	if panel != null:
		panel.close()
	await v._frames(2)
	scene.equip("den_pin", false)
	v._check(scene.equipped == "den_pin" and "den_pin" in Tools.CYCLE, "The flashlight is a tool in the hand cycle")
	# down the side trail from the footpath's end at the summit, walking
	var trail: Array = c.side_trail
	v._check(trail.size() > 20, "A side trail leads from the footpath to the cave (%d points)" % trail.size())
	await v._place(scene, trail[0])
	var pts: Array = []
	for i in range(3, trail.size(), 3):
		pts.append(trail[i])
	pts.append(c.apron_point())
	var walked: bool = await v._walk(scene, pts, 400)
	var at_apron: bool = Vector2(scene.player.position.x - c.apron_point().x, scene.player.position.z - c.apron_point().z).length() < 1.5
	v._check(walked and at_apron, "Walking (not flying) down the side trail from the summit reaches the cave mouth (%s)" % scene.player.position)
	if not at_apron:
		await v._place(scene, c.apron_point())
	# the first map fragment, tied to the sign-post
	var near_sign: Vector3 = t.bundle_pos + (c.apron_point() - t.bundle_pos).normalized() * 1.1
	await v._walk(scene, [near_sign], 200)
	var fprompt: String = scene._prompt()
	v._check(fprompt == "F · Nhặt mảnh bản đồ", "At the sign the prompt offers the map fragment (%s)" % fprompt)
	await v._tap("act_pickup")
	v._check(scene.inventory.count("manh_ban_do") == 1 and t.sign_taken, "F picks up the first map fragment")
	var hint_shown: bool = "Hang Dơi" in scene.toast_label.text or scene.toast_queue.any(func(m): return "Hang Dơi" in m)
	v._check(hint_shown, "The fragment's hint points into Hang Dơi (%s)" % scene.toast_label.text)
	await v._frames(4)
	v._check(t.compass != null and t.compass.visible, "The treasure compass shows while a fragment is in the bag")
	# walking up to the mouth without a lit lamp: the darkness hint
	await v._walk(scene, [c.apron_point()], 200)
	scene.toast_label.text = ""
	scene.toast_queue.clear()
	scene.toast_time = 0.0
	scene.toast_priority = false
	c._hint_cool = 0.0 # the sign stands inside the mouth's hint zone: it may have fired already
	await v._frames(3)
	await v._walk(scene, [c.point_at(-2.0, 0.0)], 200)
	await v._frames(3)
	var dark_hint: bool = "tối om" in scene.toast_label.text or scene.toast_queue.any(func(m): return "tối om" in m)
	v._check(dark_hint, "At the mouth without a lit flashlight: Trong hang tối om, cần đèn pin. (%s)" % scene.toast_label.text)
	# F switches the lamp on (nothing else to pick up here)
	v._check(scene._prompt() == "F · Bật đèn pin", "With the flashlight in hand the prompt offers F to switch it on (%s)" % scene._prompt())
	await v._tap("act_pickup")
	await v._frames(2)
	v._check(c.flashlight_lit() and c.spot.visible and c.spot.shadow_enabled, "F switches the flashlight on (a shadowed spot light)")
	v._check(scene._prompt() == "F · Tắt đèn pin", "...and the prompt now offers to switch it off (%s)" % scene._prompt())
	# into the cave, walking
	var route: Array = c.walk_route()
	route.remove_at(0) # already at the apron
	var inside_ok: bool = await v._walk(scene, route, 500)
	var pp: Vector3 = scene.player.position
	var cs: Dictionary = c.chest_spot()
	var deep: bool = c.inside(pp, 0.5) and c.local(pp).x > 70.0
	v._check(inside_ok and deep, "Walking into the cave through the mouth and the chambers reaches the far end (%s, s %.1f)" % [pp, c.local(pp).x])
	v._check(pp.y < c.floor0 + 1.0 and pp.y > c.floor0 - 4.0, "The player walks on the tunnel floor, under the mountain (y %.2f, surface %.1f)" % [pp.y, scene.mountains.height(pp.x, pp.z)])
	await v._frames(20)
	v._check(c.darkness > 0.9, "Deep in the cave it is dark (darkness %.2f)" % c.darkness)
	v._check(scene.environment_settings.ambient_light_energy < 0.1, "...the sky's ambient light is gone (%.3f)" % scene.environment_settings.ambient_light_energy)
	await v._capture("godot-cave.png")
	# chest 1
	await v._walk(scene, [cs.pos + cs.facing * 1.2], 200)
	var cprompt: String = scene._prompt()
	v._check(cprompt == "E · Mở rương", "At the chest the prompt is E · Mở rương (%s)" % cprompt)
	var c0: int = scene.inventory.coins
	var herbs0: int = scene.inventory.count("lan_rung")
	await v._tap("act_interact")
	v._check(t.opened[0], "E opens chest 1")
	v._check(scene.player_skills.anim_override() == "Chest_Open", "Opening plays the Chest_Open clip (%s)" % scene.player_skills.anim_override())
	v._check(scene.inventory.coins == c0 + 60, "Chest 1 pays 60 xu (%d -> %d)" % [c0, scene.inventory.coins])
	v._check(scene.inventory.count("manh_ban_do") == 1 and scene.inventory.count("lan_rung") == herbs0 + 1, "Chest 1 swaps the fragment for the next one and holds a lan rừng")
	await v._frames(50)
	v._check(t.chests[0].lid.rotation_degrees.x < -90.0, "The chest's lid swings open (%.0f deg)" % t.chests[0].lid.rotation_degrees.x)
	await v._capture("godot-cave-chest.png")
	var c1: int = scene.inventory.coins
	await v._tap("act_interact")
	v._check(scene.inventory.coins == c1 and scene._prompt() != "E · Mở rương", "No double open: E again pays nothing (%d)" % scene.inventory.coins)
	v._check(t.open_chest(2).is_empty(), "Chest 3 stays locked while chest 2 is closed")
	var saved: Dictionary = preload("res://game/SaveGame.gd").collect(scene)
	var tr: Dictionary = saved.get("treasure", {})
	v._check((tr.get("opened", []) as Array).size() == 3 and tr.opened[0] == true and tr.opened[1] == false, "The save records chest 1 as opened (%s)" % str(tr.get("opened", [])))
	# out again: the environment comes back
	c.flashlight_on = false
	scene.equip("tay_khong", false)
	await v._place(scene, c.apron_point() - c.fwd * 3.0)
	await v._frames(40)
	v._check(c.darkness < 0.01 and scene.environment_settings.ambient_light_energy > 0.5, "Outside the cave the daylight ambient is back (%.2f)" % scene.environment_settings.ambient_light_energy)


# Plan 4b M6: the cave's puzzle chests through the real service (c1 with the right
# answer gives loot, c4 with a wrong one locks), then Định thân pháp and the leaf
# fan arriving as unlocks (locked before, working after). Core state and the bag
# are put back afterwards so the rest of the run is unchanged.
static func run_cave_chests(v, scene) -> void:
	var PuzzleRules = preload("res://game/core/PuzzleRules.gd")
	var DataStore = preload("res://game/core/DataStore.gd")
	var ChestActions = preload("res://game/core/actions/ChestActions.gd")
	var Events = preload("res://game/core/Events.gd")
	var core_before: Dictionary = scene.core.to_dict()
	var bag_before: Dictionary = scene.inventory.to_dict()
	var equipped_before: String = scene.equipped
	var seed_v = scene.core.get_at("profile/seed", 0)
	var chests: Dictionary = DataStore.table("chests").chests
	# c1, right answer: opened, and something was handed out
	var d1: Dictionary = chests.c1
	var full1: Dictionary = PuzzleRules.generate(str(d1.puzzle), str(d1.tier), [seed_v, "c1", 0])
	var ans1 = null
	for k in ["_solution", "_targets", "_sequence"]:
		if full1.has(k):
			ans1 = full1[k]
	var r1: Dictionary = await scene.service.request("chest_try", {"id": "c1", "answer": ans1})
	var granted := 0
	for e in r1.events:
		if str(e.get("type", "")) == "grant":
			granted += 1
	v._check(r1.ok and granted >= 1, "Cave chest c1 opens with the right answer and pays a reward (%s, %d grants)" % [str(r1.get("error", "")), granted])
	v._check(scene.core.get_at("profile/flags/chests/c1/opened", false) == true, "c1 is marked opened in core")
	var again: Dictionary = await scene.service.request("chest_try", {"id": "c1", "answer": ans1})
	v._check(not again.ok and str(again.error) == "opened", "an opened chest pays nothing twice")
	# c4, a wrong answer: refused and locked for a minute
	var wrong: Dictionary = await scene.service.request("chest_try", {"id": "c4", "answer": "khong_dung_dau"})
	v._check(not wrong.ok and str(wrong.error) == "wrong", "c4 refuses a wrong answer")
	var locked: Dictionary = await scene.service.request("chest_puzzle", {"id": "c4"})
	v._check(not locked.ok and str(locked.error) == "locked" and int(locked.get("wait", 0)) > 0, "c4 is locked after it (wait %s s)" % str(locked.get("wait", 0)))
	# Định thân pháp: shut before its pages, on the skill bar after
	var ps = scene.player_skills
	v._check(not ps.dinh_than_unlocked() and ps.try_dinh_than() == "locked", "Định thân pháp is locked before the pages")
	scene.service.apply(ChestActions.unlock_events("skill_dinh_than", "Định thân pháp"))
	v._check(ps.dinh_than_unlocked() and ps.dinh_than_ratio() == 0.0, "the unlock opens Định thân pháp")
	v._check(InputMap.has_action("act_dinh_than"), "Định thân pháp has its own key (Y)")
	# the fan: in the bag once, with a held mesh (the bag is emptied first: earlier checks
	# leave it full, and a full bag would send the grant to the mailbox instead)
	scene.inventory.slots_data.clear()
	scene.inventory.changed.emit()
	scene.service.apply(ChestActions.unlock_events("weapon_quat_ba_tieu", "Quạt Ba Tiêu"))
	await v._frames(3)
	v._check(scene.inventory.count("quat_ba_tieu") == 1, "the unlock puts one Quạt Ba Tiêu in the bag")
	scene.equip("quat_ba_tieu", false)
	await v._frames(2)
	var fan_node = scene.held_tool_meshes.get("quat_ba_tieu")
	v._check(scene.equipped == "quat_ba_tieu" and fan_node != null and fan_node.visible, "the fan can be held")
	# put everything back
	scene.equip("tay_khong", false)
	scene.inventory.from_dict(bag_before)
	scene.core.from_dict(core_before)
	scene.equip(equipped_before if equipped_before in ["tay_khong", "gay"] else "tay_khong", false)
	await v._frames(2)


static func run_secret_cave(v, scene) -> void:
	var sc = scene.secret_cave
	v._check(sc != null and sc.ok, "Hang Bí Mật is built behind the waterfall")
	if sc == null or not sc.ok:
		return
	for act in ["move_forward", "move_back", "move_left", "move_right", "move_run", "move_jump", "act_interact", "act_pickup"]:
		Input.action_release(act)
	var back: Vector3 = scene.player.global_position
	var inv0: float = scene.combat.invulnerable_until
	scene.movement_locked = false
	# (a2) M4: through the waterfall's mouth into the cave and back out (the
	# path CaptureSecretCave walks): never snapped onto the mountain above
	scene.combat.invulnerable_until = 1e9
	for leg in [["in", sc.mouth + Vector3(0.0, 0.2, 2.2), PI], ["out", sc.mouth + Vector3(0.0, 0.2, -5.0), 0.0]]:
		scene.free_cam = {}
		scene.player.velocity = Vector3.ZERO
		scene.player.global_position = leg[1]
		scene.last_safe_pos = leg[1]
		scene.heading_angle = float(leg[2])
		scene.cam_yaw = float(leg[2]) # moving "forward" follows the camera
		scene.notify_teleport()
		await v._frames(10)
		Input.action_press("move_forward")
		# 3 s of game time (physics ticks, not drawn frames: at a low frame
		# rate 140 frames walked 50 m in, up the rising floor of the rooms)
		var top := -INF
		var t0 := Engine.get_physics_frames()
		while Engine.get_physics_frames() - t0 < 3 * Engine.physics_ticks_per_second:
			await v.physics_frame
			top = maxf(top, scene.player.global_position.y)
		Input.action_release("move_forward")
		await v._frames(5)
		var wp: Vector3 = scene.player.global_position
		if leg[0] == "in":
			v._check(top < 3.0 and wp.z < sc.mouth.z - 3.0 and sc.inside(wp), "Walking in through the waterfall's mouth ends inside the cave, never snapped onto the mountain (z %.1f, y %.2f, highest %.2f)" % [wp.z, wp.y, top])
		else:
			v._check(top < 3.0 and wp.z > sc.clip_z and not sc.inside(wp), "Walking back out through the mouth ends outside the cave, no fall-through (z %.1f, y %.2f, highest %.2f)" % [wp.z, wp.y, top])
	# (b) into the camp: still on the cave floor a second later
	var cp: Vector3 = sc.camp_point()
	scene.player.velocity = Vector3.ZERO
	scene.player.global_position = cp
	scene.last_safe_pos = cp
	scene.notify_teleport()
	await v._frames(60)
	var pp: Vector3 = scene.player.global_position
	var fl: float = sc.floor_at(pp.x, pp.z)
	v._check(not is_nan(fl) and absf(pp.y - fl) < 0.5 and sc.inside(pp), "A child put in the camp stands on the cave floor (y %.2f, floor %.2f)" % [pp.y, fl])
	# (c) E at the lantern: healed, saved, remembered, and the faint wakes here
	var camp = sc.camp
	var lantern: Vector3 = camp.lantern
	scene.player.global_position = lantern + Vector3(-1.2, 0.3, 0.0)
	await v._frames(20)
	scene.stats.hp = 5.0
	scene.stats.stamina = 3.0
	v._check(scene.core.get_at("profile/flags/cave2_camp", false) != true, "The camp is not remembered before the first rest")
	v._check(camp.prompt() == "E · Nghỉ ở trại", "Beside the lantern the prompt is E · Nghỉ ở trại (%s)" % camp.prompt())
	var rested: bool = camp.interact() # synchronous (M8); the service answers a frame later at most
	await v._frames(3)
	v._check(rested and scene.core.get_at("profile/flags/cave2_camp", false) == true, "Resting at the camp sets the cave2_camp flag through the service")
	v._check(scene.stats.hp == scene.stats.max_hp() and scene.stats.stamina == scene.stats.max_stamina(), "...and refills health and stamina (%.0f / %.0f)" % [scene.stats.hp, scene.stats.stamina])
	# M3: a second press right away is a toast, not a second full rest
	scene.stats.hp = 5.0
	var again: bool = camp.interact()
	await v._frames(3)
	v._check(again and scene.stats.hp < 30.0, "A second rest within 120 s does not refill (hp %.1f of %.0f; natural regen only)" % [scene.stats.hp, scene.stats.max_hp()])
	v._check("đợi thêm" in scene.toast_label.text or scene.toast_queue.any(func(m): return "đợi thêm" in m), "...and the child is told to wait (%s)" % scene.toast_label.text)
	scene.combat._faint_pos = lantern + Vector3(-1.2, 0.3, 0.0)
	v._check(scene.respawn_point().distance_to(cp) < 0.01, "Fainting in the cave after a rest respawns at the camp")
	scene.combat._faint_pos = Vector3(0.0, 1.0, 0.0)
	v._check(scene.respawn_point().distance_to(cp) > 5.0, "Fainting outside the cave still respawns at home")
	# I1: the wake-up toast names the camp; I2: F1 "Làng" goes home, never to the camp
	scene.combat._faint_pos = lantern + Vector3(-1.2, 0.3, 0.0)
	scene.toast_label.text = ""
	scene.toast_queue.clear()
	scene.combat._respawn()
	var wake: String = scene.toast_label.text
	v._check("trại" in wake and not ("ở nhà" in wake), "Waking at the camp says so, not \"ở nhà\" (%s)" % wake)
	v._check(scene.combat._faint_pos == Vector3.ZERO, "The respawn forgets the faint spot")
	scene.combat._faint_pos = lantern # an old cave faint must not steer F1
	scene._quick_travel(0)
	await v._frames(5)
	var home: Vector3 = scene.home_point()
	var hp2: Vector3 = scene.player.global_position
	v._check(Vector2(hp2.x, hp2.z).distance_to(Vector2(home.x, home.z)) < 3.0 and not sc.inside(hp2, 2.0), "F1 Làng goes to the house, not the cave camp (at %s, home %s)" % [hp2, home])
	scene.combat._faint_pos = Vector3.ZERO
	# I3: no wings inside the cave
	scene.player.global_position = cp
	scene.toast_label.text = ""
	Input.action_press("act_fly")
	await v._frames(3)
	Input.action_release("act_fly")
	v._check(not scene.flying and (scene.toast_label.text.find("không bay được") != -1 or scene.toast_queue.any(func(m): return "không bay được" in m)), "Wings are refused inside the cave (flying %s, %s)" % [scene.flying, scene.toast_label.text])
	if scene.flying:
		scene._land_from_flight()
	# (d) the boulder plate: the rock rolls, fades, and the child lives
	var rec: Dictionary = {}
	for r in sc.traps.recs:
		if str(r.data.id) == "da_lan":
			rec = r
	v._check(not rec.is_empty(), "The boulder trap is placed")
	if not rec.is_empty():
		var tr: Array = rec.data.trigger
		var fy: float = sc.floor_at(float(tr[0]), float(tr[2]))
		scene.stats.hp = scene.stats.max_hp()
		scene.combat.invulnerable_until = 0.0
		rec.last_fire = -1000.0
		rec.state = "idle"
		scene.player.velocity = Vector3.ZERO
		scene.player.global_position = Vector3(float(tr[0]), fy + 0.1, float(tr[2]))
		scene.notify_teleport()
		var rolled := false
		var t0 := Engine.get_physics_frames()
		while Engine.get_physics_frames() - t0 < 8 * Engine.physics_ticks_per_second:
			await v.physics_frame
			if rec.state == "roll":
				rolled = true
			if rolled and rec.state == "idle":
				break
			if scene.stats.dead:
				break
		await v._frames(30)
		v._check(rolled and rec.state == "idle" and not rec.has("node"), "Stepping on the plate sends the boulder rolling; it stops and vanishes (state %s)" % rec.state)
		v._check(not scene.stats.dead, "The boulder trap does not kill the child (hp %.0f)" % scene.stats.hp)
	scene.combat.invulnerable_until = inv0
	scene.stats.hp = scene.stats.max_hp()
	scene.movement_locked = false
	scene.player.velocity = Vector3.ZERO
	scene.player.global_position = back
	scene.last_safe_pos = back
	scene.notify_teleport()
	await v._frames(10)
