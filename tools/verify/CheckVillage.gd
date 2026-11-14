extends RefCounted

# Village life checks (split out of VerifyGame.gd). `v` = the verifier tree.

const Tools = preload("res://game/life/Tools.gd")


# Nhà em (3b Task 0): the lot is really free, the house is walled with the
# door as its only way in, and the bed and chest interactions are inside.
static func run_home(v, scene) -> void:
	var HB = preload("res://game/life/village/HouseBuilder.gd")
	var lot: Rect2 = HB.lot_rect()
	var blocked := []
	for data in scene.scene_data.get("collision", []):
		var kind := str(data.get("kind", "solid"))
		var r := float(data.get("r", 0.5))
		var rx := float(data.get("rx", r))
		var rz := float(data.get("rz", r))
		var box := Rect2(float(data.get("x", 0.0)) - rx, float(data.get("z", 0.0)) - rz, rx * 2.0, rz * 2.0)
		var margin := 3.0 if kind == "water" or kind == "canal" else 0.0
		if box.grow(margin).intersects(lot):
			blocked.append("%s@(%.1f,%.1f)" % [kind, box.get_center().x, box.get_center().y])
	v._check(blocked.is_empty(), "Nhà em's lot has no scene collider and no water within 3 m %s" % [blocked])
	var hmin := INF
	var hmax := -INF
	for ix in 15:
		for iz in 17:
			var h: float = scene._terrain_height(lot.position.x + lot.size.x * float(ix) / 14.0, lot.position.y + lot.size.y * float(iz) / 16.0)
			hmin = minf(hmin, h)
			hmax = maxf(hmax, h)
	v._check(hmax - hmin < 0.6, "Nhà em's lot is flat (terrain varies %.2f m)" % [hmax - hmin])
	v._check(lot.get_center().distance_to(Vector2(0.0, 16.0)) <= 45.0, "Nhà em is within 45 m of the spawn")
	v._check(scene.respawn_point().distance_to(HB.to_world(HB.GATE) + Vector3(0.0, 0.5, 0.0)) < 0.01, "Respawn point is Nhà em's gate")
	var home = scene.home
	for leg in ["bed", "chest"]:
		scene.player.position = home.door_point()
		scene.notify_teleport()
		scene.player.velocity = Vector3.ZERO
		await v._frames(4)
		var reached: bool = await v._walk(scene, HB.route(leg))
		var want := "E · Ngủ" if leg == "bed" else "E · Mở rương"
		var got: String = scene._prompt()
		if not reached or got != want:
			print("DIAG home %s: reached=%s pos=%s prompt=%s" % [leg, reached, scene.player.position, got])
		v._check(reached, "Walking from the gate through the door reaches the %s" % leg)
		v._check(got == want, "The %s prompt shows inside the house" % leg)
		v._check(scene.player.position.y > HB.FLOOR_Y - 0.1, "The player stands on the raised floor at the %s (y=%.2f)" % [leg, scene.player.position.y])
	# The front wall blocks: from the verandah, straight at the left window.
	scene.player.position = HB.to_world(Vector3(HB.WIN_X[0], HB.FLOOR_Y + 0.5, 0.4))
	scene.notify_teleport()
	scene.player.velocity = Vector3.ZERO
	await v._frames(4)
	var through_window: bool = await v._walk(scene, [HB.to_world(Vector3(HB.WIN_X[0], 0.0, -2.5))], 150)
	v._check(not through_window, "The front wall and window slats block the way in")
	# ...and so does the fence, from the road straight at the yard.
	scene.player.position = HB.to_world(Vector3(-6.5, 0.5, 8.3))
	scene.notify_teleport()
	scene.player.velocity = Vector3.ZERO
	await v._frames(4)
	var through_fence: bool = await v._walk(scene, [HB.to_world(Vector3(-6.5, 0.0, 6.0))], 150)
	v._check(not through_fence, "The bamboo fence blocks the yard except at the gate")
	v._check(home.mother != null and HB.to_local(home.mother.position).z > float(HB.PLINTH[3]), "Mẹ stands in the yard in front of the house")
	scene.player.position = home.door_point()
	scene.notify_teleport()
	scene.player.velocity = Vector3.ZERO
	await v._frames(3)


# Tool cycling (3b Task 1): 1 (tool_next) steps bare hands -> owned tools in
# Tools.CYCLE order, skipping "gay" (no picked-up stick) and skipping bag
# tools the player doesn't own; the equip toast names the equipped tool.
static func run_tools(v, scene, hud) -> void:
	scene.inventory.add("can_cau", 1)
	scene.inventory.add("cung", 1)
	scene.equip("tay_khong", false)
	await v._frames(3)
	Input.action_press("tool_next")
	await v._frames(2)
	Input.action_release("tool_next")
	var t0: float = scene.elapsed
	while scene.equipped == "tay_khong" and scene.elapsed - t0 < 1.0:
		await v._frames(1)
	var first: String = scene.equipped
	Input.action_press("tool_next")
	await v._frames(2)
	Input.action_release("tool_next")
	var t1: float = scene.elapsed
	while scene.equipped == first and scene.elapsed - t1 < 1.0:
		await v._frames(1)
	var second: String = scene.equipped
	if first != "can_cau" or second != "cung":
		print("DIAG tool cycle: first=%s second=%s" % [first, second])
	v._check(first == "can_cau" and second == "cung", "Tool cycling steps from bare hands to both owned tools in order")
	# Wave 4 HUD: the equipped-tool pill is gone; the equip toast is the feedback.
	var equip_toast := "Cầm: %s" % Tools.name_of(second)
	v._check(scene.toast_label.text == equip_toast or equip_toast in scene.toast_queue, "Equipping by key toasts the tool's name (%s)" % scene.toast_label.text)
	scene.equip("tay_khong", false)
	await v._frames(2)


# Held-tool grip + carry pose (2026-09-27 fix): the fishing rod (and the hoe)
# used to be glued to hand_r at a fixed forward/down tilt, poking at the
# ground and swinging with the raw walk-cycle arm. HeldToolModifier.gd now
# curls the right-hand fingers around the grip and, while just carrying
# (not casting), bends the arm so the rod rests up on the shoulder. Also
# checks the X stow key (Tools.toggle_stow via SceneRebuilder._toggle_stow).
static func run_held_tool_grip(v, scene) -> void:
	var mod = scene.held_tool_modifier
	v._check(mod != null, "HeldToolModifier is wired onto the player skeleton")
	if mod == null:
		return
	scene.inventory.add("can_cau", 1)
	scene.equip("can_cau", false)
	scene.player.position = Vector3(20.0, scene._ground_height(20.0, 20.0) + 0.2, 20.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(5)
	# measured when the skeleton has been posed (what is drawn): the carry
	# places the rod (top_level) in that pass, its butt CARRY.butt behind the
	# fist, so the shaft must run through the palm; a physics tick between
	# two poses would compare this frame's rod with last frame's hand
	var PB = preload("res://game/PlayerBones.gd")
	var skel: Skeleton3D = mod.get_skeleton()
	var st := {"tip": INF, "off": 0.0, "n": 0}
	var measure := func() -> void:
		var rod: Node3D = scene.held_tool_meshes.get("can_cau")
		if rod == null or not is_instance_valid(rod) or skel == null:
			return
		var hb := PB.find(skel, "hand_r")
		var palm: Vector3 = skel.global_transform * (skel.get_bone_global_pose(hb) * PB.palm(skel, "r"))
		var shaft: Vector3 = rod.global_basis.y.normalized()
		var to := palm - rod.global_position
		st.off = maxf(float(st.off), (to - shaft * to.dot(shaft)).length())
		var tip := rod.find_child("Tip", true, false) as Node3D
		var top: Vector3 = tip.global_position if tip != null else rod.global_position
		st.tip = minf(float(st.tip), top.y - scene._ground_height(top.x, top.z))
		st.n = int(st.n) + 1
	if skel != null:
		skel.skeleton_updated.connect(measure)
	Input.action_press("move_forward")
	await v._frames(90) # several full walk-cycle swings
	Input.action_release("move_forward")
	if skel != null:
		skel.skeleton_updated.disconnect(measure)
	var min_tip_h: float = st.tip
	var palm_off: float = st.off
	if min_tip_h < 0.5 or palm_off > 0.03:
		print("DIAG held tool carry: min_tip_h=%.2f palm_off=%.3f samples=%d finger_curl=%.2f" % [min_tip_h, palm_off, st.n, mod.last_finger_curl])
	v._check(int(st.n) > 10 and min_tip_h >= 0.5, "Carried rod's tip stays >= 0.5 m above the ground while walking (%.2f m)" % min_tip_h)
	v._check(int(st.n) > 10 and palm_off <= 0.03, "Carried rod's shaft runs through the right palm (%.3f m off)" % palm_off)
	v._check(mod.last_finger_curl > 0.5, "Right-hand fingers are curled around the held rod (weight %.2f)" % mod.last_finger_curl)
	scene.player.velocity = Vector3.ZERO
	await v._frames(2)

	# The X stow key: instant tay_khong, then straight back to the same tool.
	Input.action_press("tool_stow")
	await v._frames(2)
	Input.action_release("tool_stow")
	await v._frames(2)
	v._check(scene.equipped == "tay_khong", "X stows the held tool to tay_khong")
	Input.action_press("tool_stow")
	await v._frames(2)
	Input.action_release("tool_stow")
	await v._frames(2)
	v._check(scene.equipped == "can_cau", "A second X press re-equips the stowed tool")
	scene.equip("tay_khong", false)
	await v._frames(2)


# Affinity names (3c Task 4 fix round 1): every villager's honorific
# matches the built body (Cô/Bà/Chị female, Chú/Ông/Anh male, Bác either),
# and the Tạp hóa Cô Lan clerk is a woman named Cô Lan.
static func run_affinity_names(v, scene) -> void: # coroutine (ShopPanel.buy/sell go through the service)
	var bad: Array[String] = []
	var count := 0
	for p in scene.people:
		if not scene._aff_is_villager(p):
			continue
		count += 1
		var female: bool = scene._aff_female(p)
		var honorific: String = str(scene.aff_name(p)).get_slice(" ", 0)
		var ok: bool = honorific == "Bác" or (female and honorific in ["Cô", "Bà", "Chị"]) or (not female and honorific in ["Chú", "Ông", "Anh"])
		if not ok:
			bad.append("%s %s female=%s" % [p.name, scene.aff_name(p), female])
	if not bad.is_empty():
		print("DIAG affinity names: ", bad)
	v._check(count > 0 and bad.is_empty(), "Every villager's honorific matches the body (%d villagers)" % count)
	var clerk2: Node3D = scene.shop_clerks[2] if scene.shop_clerks.size() > 2 else null
	v._check(clerk2 != null and scene._aff_female(clerk2) and scene.aff_name(clerk2) == "Cô Lan", "The Tạp hóa clerk is a woman named Cô Lan")
	# Clerk affinity ≥ 60: shop 2's buy rows and buy() cost 10 % less; sell unchanged.
	if clerk2 != null:
		var Prices = preload("res://game/life/shops/Prices.gd")
		var PriceRules = preload("res://game/core/PriceRules.gd")
		var ShopActions = preload("res://game/core/actions/ShopActions.gd")
		var cid := str(clerk2.name)
		var kept: int = scene.affinity.value(cid)
		var day: int = scene.service.day() # the day the counter charges by
		scene.affinity.points[cid] = 60
		scene.inventory.coins = 500
		# tools are one-of-a-kind (ShopPanel.buy refuses a second bow): set
		# aside the bow the archery checks gave, and give it back afterwards
		var bows_owned: int = scene.inventory.count("cung")
		if bows_owned > 0:
			scene.inventory.remove("cung", bows_owned)
		var panel = scene.shops_open(2)
		var want_buy: int = Prices.buy("cung", day, 0.9)
		var row_text: String = str(panel.buy_rows["cung"].price_label.text)
		var c0: int = scene.inventory.coins
		var bought: bool = await panel.buy("cung", 1)
		var paid: int = c0 - scene.inventory.coins
		if bows_owned > 0:
			scene.inventory.remove("cung", scene.inventory.count("cung"))
			scene.inventory.add("cung", bows_owned)
		scene.give_item("ca_ro", 1, false)
		var sold0: int = ShopActions.sold_today(scene.service, "ca_ro") # earlier sales today lower the price
		var c1: int = scene.inventory.coins
		await panel.sell("ca_ro", 1)
		var got: int = scene.inventory.coins - c1
		panel.close()
		scene.affinity.points[cid] = 59
		var panel2 = scene.shops_open(2)
		var full_text: String = str(panel2.buy_rows["cung"].price_label.text)
		panel2.close()
		scene.affinity.points[cid] = kept
		v._check(want_buy < Prices.buy("cung", day) and row_text == "%d xu" % want_buy and bought and paid == want_buy, "A clerk at 60 affinity sells 10 %% cheaper (row %s, paid %d, want %d)" % [row_text, paid, want_buy])
		v._check(got == PriceRules.sell_unit("ca_ro", day, sold0), "Clerk affinity leaves sell prices unchanged")
		v._check(full_text == "%d xu" % Prices.buy("cung", day), "Below 60 the buy row is full price")


# Villager jobs (3c Task 5 fix round 1): the dat_trau job owns the buffalo
# (the old herding station is hidden and can't pay), leading it into the
# fenced pen pays exactly once, and fainting lets followers go home while the
# jobs stay active.
static func run_jobs(v, scene) -> void:
	var vj = scene.village_jobs
	var b: Node3D = scene.buffalo
	v._check(vj != null and b != null, "Village jobs and the buffalo exist")
	if vj == null or b == null:
		return
	scene.combat.invulnerable_until = 1e9
	var ids: Array = vj.villager_ids()
	v._check(vj.jobs.size() == 3, "Today's jobs are 3 (got %d)" % vj.jobs.size())
	var giver := str(ids[0])
	var job: Dictionary = scene.jobs_force("dat_trau", giver)
	v._check(job.state == "offered" and vj.marker_texts().get(giver, "") == "!", "A forced dat_trau job is on offer with a \"!\" marker")
	v._check(vj.interact(giver) and job.state == "active", "E on the giver accepts the job")
	# stand by the buffalo, inside the old station's radius
	await v._place(scene, b.position + Vector3(1.6, 0.0, 0.0))
	var prompt: String = scene._prompt()
	v._check(prompt.begins_with("Dắt trâu về chuồng") and prompt.find("Chăn trâu") == -1, "Beside the buffalo the prompt is the job's, not the herding game's (%s)" % prompt)
	var st = scene.stats
	var xp0: int = v._total_xp(st)
	var coins0: int = scene.inventory.coins
	var aff0: int = scene.affinity.value(giver)
	scene._interact()
	v._check(scene.activity.is_empty(), "E beside the buffalo doesn't start the herding game")
	await v._frames(10)
	v._check(vj.buffalo_following and vj.buffalo_held, "The buffalo follows the player")
	# walk it in through the gap in the pen's west side
	var walked: bool = await v._walk(scene, [Vector3(26.4, 0.0, -8.0), Vector3(33.2, 0.0, -8.0)], 900)
	for i in 300:
		await v.physics_frame
		if job.state == "done":
			break
	await v._frames(30)
	var paid_xp: int = v._total_xp(st) - xp0
	var paid_coins: int = scene.inventory.coins - coins0
	v._check(walked, "The player walks into the pen through its gap")
	v._check(job.state == "done" and vj.pen_contains(b.position), "Leading the buffalo into the pen completes dat_trau")
	v._check(paid_xp == int(job.xp) and paid_coins == int(job.xu), "The job pays exactly once: +%d xu +%d KN, no extra 60 XP (got +%d xu +%d KN)" % [job.xu, job.xp, paid_coins, paid_xp])
	v._check(scene.affinity.value(giver) == mini(aff0 + 10, 100), "The giver's affinity rises by 10")
	v._check(scene.toast_label.text.begins_with("Xong việc: Dắt trâu về chuồng +%d xu +%d KN" % [job.xu, job.xp]), "The completion toast names the job and reward")
	# the fence is solid: a ray across the east side hits it
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	var fence_hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(36.0, 0.6, -8.0), Vector3(31.0, 0.6, -8.0)))
	var gap_hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(25.0, 0.6, -8.0), Vector3(30.0, 0.6, -8.0)))
	if not gap_hit.is_empty():
		print("DIAG pen gap blocked by %s at %s" % [gap_hit.collider.get_path() if gap_hit.collider is Node else gap_hit.collider, gap_hit.position])
	v._check(not fence_hit.is_empty() and gap_hit.is_empty(), "The pen fence has colliders and its gap is open")

	# hai_xoai (3c Task 6): force it on the same giver — accept, turn in 3
	# xoài, and check the reward + affinity (this also drops the finished
	# dat_trau job, so the buffalo can leave the pen for its loop below).
	var hx_job: Dictionary = scene.jobs_force("hai_xoai", giver)
	v._check(hx_job.state == "offered", "Forcing hai_xoai offers it")
	v._check(vj.interact(giver) and hx_job.state == "active", "E on the giver accepts hai_xoai")
	scene.give_item("xoai", 3, false)
	var hx_xp0: int = v._total_xp(st)
	var hx_coins0: int = scene.inventory.coins
	var hx_aff0: int = scene.affinity.value(giver)
	v._check(vj.interact(giver) and hx_job.state == "done", "Turning in 3 xoài completes hai_xoai")
	v._check(scene.inventory.count("xoai") == 0, "The 3 xoài are spent on turn-in")
	v._check(v._total_xp(st) - hx_xp0 == int(hx_job.xp) and scene.inventory.coins - hx_coins0 == int(hx_job.xu), "hai_xoai pays its reward (+%d xu +%d KN)" % [int(hx_job.xu), int(hx_job.xp)])
	v._check(scene.affinity.value(giver) == mini(hx_aff0 + 10, 100), "hai_xoai raises the giver's affinity by 10")

	# fainting: the led buffalo lets go and walks home, the job stays active
	await v._frames(5)
	var job2: Dictionary = scene.jobs_force("dat_trau", str(ids[1]))
	vj.interact(str(ids[1]))
	await v._frames(5)
	await v._place(scene, b.position + Vector3(1.6, 0.0, 0.0))
	await v._frames(10)
	var led: bool = vj.buffalo_following
	v._check(scene.combat.fainted.is_connected(vj._on_fainted), "Village jobs listen for the faint")
	vj._on_fainted()
	v._check(led and not vj.buffalo_following and vj.buffalo_returning and job2.state == "active", "On faint the buffalo stops following and heads home; the job stays active")
	await v._place(scene, Vector3(-20.0, 0.0, 20.0))
	for i in 900:
		await v.physics_frame
		if not vj.buffalo_held:
			break
	v._check(not vj.buffalo_held and not b.has_meta("job_hold"), "The buffalo walks back onto its grazing loop")
	await v._place(scene, b.position + Vector3(1.6, 0.0, 0.0))
	await v._frames(10)
	v._check(vj.buffalo_following, "After the faint the player can lead the buffalo again")
	# the hen too: back to its lost spot
	var hen_job: Dictionary = scene.jobs_force("tim_ga", "me")
	vj.interact("me")
	v._check(hen_job.state == "active" and vj.hen != null, "Mẹ's hen job spawns the lost hen")
	if vj.hen != null:
		await v._place(scene, vj.hen.position + Vector3(1.5, 0.0, 0.0))
		await v._frames(10)
		var hen_led: bool = vj.hen_following
		vj._on_fainted()
		v._check(hen_led and not vj.hen_following and vj.hen_returning and hen_job.state == "active", "On faint the hen stops following and goes back to its spot; the job stays active")
	scene.jobs_force("hai_xoai", "me") # leave no follower behind for later checks
	scene.jobs_force("hai_xoai", str(ids[1]))


# Home garden (3c Task 6): hoe a wild bed, plant hạt cải, water it, fast-
# forward the farm clock 3 h (Farming.clock_offset, a test hook), then
# harvest for at least 2 cải.
static func run_garden(v, scene) -> void:
	var f = scene.farming
	v._check(f != null, "Farming (the home garden) is set up")
	if f == null:
		return
	scene.inventory.add("cuoc", 1)
	scene.inventory.add("binh_tuoi", 1)
	scene.inventory.add("hat_cai", 1)
	var i := 0 # a bed
	f.tiles[i] = {"kind": "bed", "state": "wild", "crop": "", "planted_unix": 0, "water_unix": 0, "progress": 0.0, "last_unix": f.now()}
	var cai0: int = scene.inventory.count("cai")
	var r_hoe: Dictionary = f.perform(i, "hoe", "cuoc")
	v._check(r_hoe.get("ok", false) and f.tiles[i].state == "tilled", "Hoeing a wild bed tills it")
	var r_plant: Dictionary = f.perform(i, "plant", "hat_cai")
	v._check(r_plant.get("ok", false) and f.tiles[i].state == "planted" and f.tiles[i].crop == "cai", "Planting hạt cải sows the bed")
	var r_water: Dictionary = f.perform(i, "water", "binh_tuoi")
	v._check(r_water.get("ok", false) and f.is_wet(f.tiles[i]), "Watering wets the tile")
	f.clock_offset += 3 * 3600 # +3 h: cải's full grow_s at the wet rate
	var r_harvest: Dictionary = f.perform(i, "harvest", "cai")
	v._check(r_harvest.get("ok", false) and int(r_harvest.get("count", 0)) >= 2, "3 hours' growth ripens the bed for harvest")
	v._check(scene.inventory.count("cai") - cai0 >= 2, "Harvesting gives at least 2 cải")
	f.clock_offset = 0
	f.tiles[i] = {"kind": "bed", "state": "wild", "crop": "", "planted_unix": 0, "water_unix": 0, "progress": 0.0, "last_unix": f.now()}


# Paddy rules (3c Task 6): the paddy only takes hạt lúa, never a vegetable seed.
static func run_paddy(v, scene) -> void:
	var f = scene.farming
	if f == null:
		return
	var i: int = int(f.tiles.size()) - 1 # the paddy is the last tile
	v._check(str(f.tiles[i].kind) == "paddy", "The last tile is the paddy")
	f.tiles[i] = {"kind": "paddy", "state": "tilled", "crop": "", "planted_unix": 0, "water_unix": 0, "progress": 0.0, "last_unix": f.now()}
	scene.inventory.add("hat_cai", 1)
	var reject: Dictionary = f.perform(i, "plant", "hat_cai")
	v._check(not reject.get("ok", true) and f.tiles[i].state == "tilled", "The paddy rejects hạt cải (%s)" % reject.get("msg", ""))
	scene.inventory.add("hat_lua", 1)
	var accept: Dictionary = f.perform(i, "plant", "hat_lua")
	v._check(accept.get("ok", false) and f.tiles[i].state == "planted" and f.tiles[i].crop == "lua", "The paddy accepts hạt lúa")
	f.tiles[i] = {"kind": "paddy", "state": "wild", "crop": "", "planted_unix": 0, "water_unix": 0, "progress": 0.0, "last_unix": f.now()}


# Affinity greetings and gifts (3c Task 6): +3 once a day on a greeting
# (aff_greet_line, the E-on-a-villager path), +6 for a gift of xoài
# (Affinity.gift). The ≥ 60 shopkeeper discount is already covered by
# _check_affinity_names.
static func run_affinity_greet_gift(v, scene) -> void:
	var villager: Node3D = null
	for p in scene.people:
		if scene._aff_is_villager(p) and (scene.shop_clerks.size() <= 2 or not is_same(scene.shop_clerks[2], p)):
			villager = p
			break
	v._check(villager != null, "A non-clerk villager exists for the greet/gift checks")
	if villager == null:
		return
	var id := str(villager.name)
	var display: String = scene.aff_name(villager)
	scene.affinity.points[id] = 20
	scene.affinity.greet_day.erase(id)
	scene.affinity.gift_day.erase(id)
	var before: int = scene.affinity.value(id)
	scene.aff_greet_line(id, "Chào cháu!", display, false)
	v._check(scene.affinity.value(id) == before + 3, "A greeting raises affinity by 3 (got %d)" % (scene.affinity.value(id) - before))
	scene.aff_greet_line(id, "Chào cháu!", display, false)
	v._check(scene.affinity.value(id) == before + 3, "A second greeting the same day doesn't raise affinity again")
	# Affinity.gift() directly: the value of one xoài. The T-key path
	# (aff_give and its item choice) is _check_gift_choice.
	var day: int = scene._aff_day()
	scene.affinity.gift_day.erase(id)
	var before_gift: int = scene.affinity.value(id)
	var gained: int = scene.affinity.gift(id, "xoai", day)
	v._check(gained == 6 and scene.affinity.value(id) == before_gift + 6, "A gift of xoài raises affinity by 6 (got +%d)" % gained)


# Save round-trip (3c Task 6): farm tiles, affinity points, village jobs and
# the school's lesson_last_unix all survive a save/load cycle together.
static func run_save_roundtrip_3c(v, scene) -> void:
	var SaveGame = load("res://game/SaveGame.gd")
	var f = scene.farming
	var vj = scene.village_jobs
	var sd = scene.school
	v._check(f != null and vj != null and sd != null, "Save round-trip prerequisites exist (farm/jobs/school)")
	if f == null or vj == null or sd == null:
		return
	var i := 0
	var t0: int = f.now()
	f.tiles[i] = {"kind": "bed", "state": "planted", "crop": "cai", "planted_unix": t0 - 500, "water_unix": t0, "progress": 0.42, "last_unix": t0}
	var vid := str(vj.villager_ids()[0])
	scene.affinity.points[vid] = 77
	scene.jobs_force("hai_xoai", vid)
	sd.lesson_last_unix = 12345.0
	var data: Dictionary = SaveGame.collect(scene)
	SaveGame.write(data, "user://verify_save_3c.json")
	f.tiles[i].state = "wild"
	f.tiles[i].crop = ""
	f.tiles[i].progress = 0.0
	scene.affinity.points[vid] = 20
	vj.jobs.clear()
	sd.lesson_last_unix = -1.0
	SaveGame.apply(scene, SaveGame.read("user://verify_save_3c.json"))
	var loaded: Dictionary = f.tiles[i]
	v._check(str(loaded.state) == "planted" and str(loaded.crop) == "cai" and absf(float(loaded.progress) - 0.42) < 0.02, "Save round-trips the farm tiles (%s)" % [loaded])
	v._check(scene.affinity.value(vid) == 77, "Save round-trips affinity points")
	var loaded_job: Dictionary = vj.job_for(vid)
	v._check(str(loaded_job.get("template", "")) == "hai_xoai" and str(loaded_job.get("state", "")) == "offered", "Save round-trips village jobs (%s)" % [loaded_job])
	v._check(is_equal_approx(sd.lesson_last_unix, 12345.0), "Save round-trips lesson_last_unix")


# Final fix FI1: while a farm clip holds movement_locked, V / Space / C / K /
# Q / T / F / E and tool cycling do nothing; once it ends, tool cycling works
# again (which also proves the injected key presses reach the game).
static func run_lock_blocks_actions(v, scene) -> void:
	var f = scene.farming
	if f == null:
		return
	scene.combat.invulnerable_until = 1e9
	var i := 1
	f.tiles[i] = {"kind": "bed", "state": "planted", "crop": "cai", "planted_unix": f.now() - 60, "water_unix": 0, "progress": 0.1, "last_unix": f.now()}
	f._refresh(i)
	scene.inventory.add("binh_tuoi", 1)
	scene.equip("binh_tuoi", false)
	var c: Vector3 = f.tile_world_centre(i)
	await v._place(scene, c + Vector3(0.72, 0.0, 0.0))
	await v._frames(10)
	var prompt: String = scene._prompt()
	scene._interact() # the real E path: Farming.interact -> the watering clip
	await v._frames(2)
	v._check(f.busy() and scene.movement_locked, "E by a dry bed with the can starts the watering clip and locks the player (%s)" % prompt)
	var tool0: String = scene.equipped
	var stamina0: float = scene.stats.stamina
	for a in ["act_fly", "move_jump", "act_dive", "act_kame", "act_attack", "gift", "act_pickup", "tool_next", "tool_prev", "act_interact"]:
		await v._tap(a)
	v._check(f.busy() and scene.movement_locked, "The clip is still playing after the key presses")
	v._check(not scene.flying and scene.roll_left <= 0.0 and scene.kame_charge <= 0.0 and scene.kame_beam_left <= 0.0, "Locked: no wings, roll or Kame (flying=%s roll=%.2f kame=%.3f)" % [scene.flying, scene.roll_left, scene.kame_charge])
	v._check(scene.equipped == tool0 and scene.player.velocity.y < 1.0 and not scene.player_skills.q_down, "Locked: no tool cycling, jump or stick swing (tool=%s vy=%.2f)" % [scene.equipped, scene.player.velocity.y])
	print("DIAG lock: stamina %.1f -> %.1f" % [stamina0, scene.stats.stamina])
	for n in 400:
		await v.physics_frame
		if not f.busy():
			break
	await v._frames(3)
	v._check(not f.busy() and not scene.movement_locked and f.is_wet(f.tiles[i]), "The watering clip ends, the bed is wet and the lock is released")
	await v._tap("tool_next")
	v._check(scene.equipped != tool0, "Unlocked, tool cycling works again (%s -> %s)" % [tool0, scene.equipped])
	scene.equip("tay_khong", false)
	f.tiles[i] = {"kind": "bed", "state": "wild", "crop": "", "planted_unix": 0, "water_unix": 0, "progress": 0.0, "last_unix": f.now()}
	f._refresh(i)


# Final fix FI2: T never gives what an active job needs, picks the cheapest
# item worth the best points on offer, and the prompt names it.
static func run_gift_choice(v, scene) -> void:
	var vj = scene.village_jobs
	var aff = scene.affinity
	var ids: Array = vj.villager_ids()
	var giver := str(ids[0])
	var other := str(ids[1])
	for s in scene.inventory.slots().duplicate():
		if aff.is_giftable(str(s.id)):
			scene.inventory.remove(str(s.id), scene.inventory.count(str(s.id)))
	var job: Dictionary = scene.jobs_force("cau_ca", giver, {"fish": "ca_chep"}) # the fish is part of the posting (Q6)
	vj.interact(giver)
	v._check(job.state == "active" and vj.needed_items().has("ca_chep"), "An active cau_ca job needs a cá chép")
	scene.give_item("ca_chep", 1, false) # 11 points, but the job's
	scene.give_item("ca_tre", 1, false) # 18 xu, 8 points
	scene.give_item("bi_ngo", 1, false) # 15 xu, 8 points: the cheapest best
	scene.give_item("xoai", 1, false) # 6 points
	var pick: String = scene._aff_best_gift()
	v._check(pick == "bi_ngo", "T picks the cheapest best gift and skips the job's fish (got %s)" % pick)
	var label: String = scene.aff_prompt_label(other, "Bác", "E · Chào")
	v._check(label.ends_with("T · Tặng Bí ngô"), "The prompt names the gift (%s)" % label)
	aff.gift_day.erase(other)
	var before: int = aff.value(other)
	var gained: int = scene.aff_give(other, "Bác") # the T-key path
	v._check(gained == 8 and aff.value(other) == mini(before + 8, 100) and scene.inventory.count("bi_ngo") == 0, "T gives the bí ngô for +8 (got +%d)" % gained)
	v._check(scene.inventory.count("ca_chep") == 1 and scene.inventory.count("ca_tre") == 1, "The job's cá chép (and the pricier cá trê) stay in the bag")
	v._check(vj.can_turn_in(job) and vj.interact(giver) and job.state == "done", "The cau_ca job can still be turned in")
	scene.jobs_force("hai_xoai", giver)
	for id in ["ca_tre", "xoai"]:
		scene.inventory.remove(id, scene.inventory.count(id))


# Final fix FI3: picked mangoes grow back on a new real day (and a save
# from an earlier day loads with full trees), and Nông sản sells xoài.
static func run_mango_supply(v, scene) -> void: # coroutine (ShopPanel.buy goes through the service)
	var SaveGame = load("res://game/SaveGame.gd")
	var Shops = load("res://game/life/shops/Shops.gd")
	v._check(scene.pick_fruits.size() > 3, "The fruit trees carry mangoes (%d)" % scene.pick_fruits.size())
	if scene.pick_fruits.size() <= 3:
		return
	scene.fruit_regrow_check() # settle today's day
	var f0: Dictionary = scene.pick_fruits[0]
	var f2: Dictionary = scene.pick_fruits[2]
	f0.taken = false
	f0.node.visible = true
	if not f2.taken:
		scene._pick_fruit(f2)
	v._check(f2.taken and not f2.node.visible and not scene.fruit_regrow_check(), "A picked mango stays picked the same day")
	var data: Dictionary = SaveGame.collect(scene)
	v._check(int(data.get("fruit_day", -1)) == scene._aff_day() and 2 in data.get("fruit_picked", []), "The save records today's picked fruit")
	f2.taken = false
	f2.node.visible = true
	SaveGame.apply(scene, data)
	v._check(f2.taken and not f2.node.visible and not f0.taken, "Loading the same day keeps exactly that fruit picked")
	data["fruit_day"] = scene._aff_day() - 1
	SaveGame.apply(scene, data)
	v._check(not f2.taken and f2.node.visible, "A save from an earlier day loads with the fruit grown back")
	scene._pick_fruit(f2)
	# the next real day: the clock pinned a day on and back in the same
	# frame, so nothing else sees it
	var clock = scene.clock
	var saved_override: float = clock.override_unix
	clock.override_unix = clock.unix() + 86400.0
	var regrew: bool = scene.fruit_regrow_check()
	clock.override_unix = saved_override
	scene.fruit_day = scene._aff_day()
	v._check(regrew and not f2.taken and f2.node.visible and f2.node.position.is_equal_approx(f2.home), "On a new day every mango is back in its tree")
	v._check("xoai" in Shops.DEFS[0].sells, "Nông sản sells xoài")
	var panel = scene.shops_open(0)
	scene.inventory.add_coins(50)
	var x0: int = scene.inventory.count("xoai")
	v._check(panel != null and await panel.buy("xoai", 1) and scene.inventory.count("xoai") == x0 + 1, "Buying a xoài at Nông sản puts it in the bag")
	if panel != null:
		panel.close()
	scene.inventory.remove("xoai", scene.inventory.count("xoai"))


# Wave 4 Task 6: rare herbs on cliff ledges (game/mountain/Herbs.gd). Teleport
# to a linh chi spot, pick it with the real F path, confirm the item lands in
# the bag and the spot stays empty, then prove the next real day regrows it
# (same real_day_index pattern as the mango trees, FI3). Nông sản buys them.
static func run_herbs(v, scene) -> void:
	var Shops = load("res://game/life/shops/Shops.gd")
	var h = scene.herbs
	var n_linh: int = h.linh_chi.size() if h != null else 0
	var n_lan: int = h.lan_rung.size() if h != null else 0
	v._check(h != null and n_linh == 12 and n_lan == 8, "12 linh chi + 8 lan rừng spots are placed (%d, %d)" % [n_linh, n_lan])
	if h == null or h.linh_chi.is_empty():
		return
	h.regrow_check() # settle today's day
	var f0: Dictionary = h.linh_chi[0]
	f0.taken = false
	if f0.node != null:
		f0.node.visible = true
	# A little above and off to the side of the exact spot: standing precisely
	# on a >40 deg rock face can embed the player capsule in the slope, and its
	# depenetration would push them out past the pick range before the first
	# prompt check (same reasoning as the summit touch check's +0.5/+0.3 offset).
	scene.player.position = f0.pos + Vector3(0.6, 0.6, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(6)
	var before: int = scene.inventory.count("linh_chi")
	var prompt: String = scene._prompt()
	if not (prompt.begins_with("F ·") and "Linh chi" in prompt):
		print("DIAG herb: spot ", f0.pos, " player ", scene.player.position, " dist %.2f" % Vector2(scene.player.position.x - f0.pos.x, scene.player.position.z - f0.pos.z).length(), " prompt=", prompt)
	v._check(prompt.begins_with("F ·") and "Linh chi" in prompt, "The prompt offers to pick the linh chi (%s)" % prompt)
	await v._tap("act_pickup")
	v._check(scene.inventory.count("linh_chi") == before + 1, "F picks the linh chi into the bag (%d -> %d)" % [before, scene.inventory.count("linh_chi")])
	v._check(f0.taken and (f0.node == null or not f0.node.visible), "The spot is empty right after picking")
	v._check(not (scene._prompt().begins_with("F ·") and "Linh chi" in scene._prompt()), "The prompt no longer offers the picked spot")
	v._check(not h.regrow_check(), "no regrow within the same real day")
	v._check(f0.taken, "the picked spot stays empty later the same day")
	# a new real day regrows every spot (the mango trees' FI3 trick: pin the
	# clock's unix a day on and back within the same frame, nothing else sees it)
	var clock = scene.clock
	var saved_override: float = clock.override_unix
	clock.override_unix = clock.unix() + 86400.0
	var regrew: bool = h.regrow_check()
	clock.override_unix = saved_override
	h.day = scene._aff_day()
	v._check(regrew and not f0.taken and (f0.node == null or f0.node.visible), "On a new real day the linh chi spot is back")
	v._check(Shops.buys_item(Shops.DEFS[0], "linh_chi") and Shops.buys_item(Shops.DEFS[0], "lan_rung"), "Nông sản buys linh chi and lan rừng")
	scene.give_item("linh_chi", 1, false)
	var panel = scene.shops_open(0)
	var c0: int = scene.inventory.coins
	v._check(panel != null and await panel.sell("linh_chi", 1) and scene.inventory.coins > c0, "Selling a linh chi at Nông sản pays out")
	if panel != null:
		panel.close()
	scene.inventory.remove("linh_chi", scene.inventory.count("linh_chi"))
	scene.inventory.remove("lan_rung", scene.inventory.count("lan_rung"))


# Final fix M-prompt: a villager with a job E action beats the station they
# stand in when they're the nearest thing, and E then does what the prompt
# says; a farther villager leaves the station its E.
static func run_giver_prompt_agrees(v, scene) -> void:
	var vj = scene.village_jobs
	var ids: Array = vj.villager_ids()
	var giver_id := str(ids[2]) if ids.size() > 2 else str(ids[0])
	var giver: Node3D = vj.node_of(giver_id)
	if giver == null:
		return
	var state: Dictionary = scene.npc_states.get(giver, {})
	var speed0: float = float(state.get("speed", 0.0))
	state["speed"] = 0.0 # hold them still for the check
	var home0: Vector3 = giver.position
	# [player, giver, giver wins?]: the "top" station (Cầm con quay) is at (-20, 8)
	var cases := [
		[Vector3(-19.5, 0.0, 8.0), Vector3(-18.4, 0.0, 8.0), true], # within 1.5 m
		[Vector3(-21.8, 0.0, 8.0), Vector3(-23.4, 0.0, 8.0), true], # nearer than the station centre
		[Vector3(-19.5, 0.0, 8.0), Vector3(-17.6, 0.0, 8.0), false], # the station is nearer
	]
	for cs in cases:
		var job: Dictionary = scene.jobs_force("hai_xoai", giver_id)
		var gp: Vector3 = cs[1]
		giver.position = Vector3(gp.x, maxf(scene._ground_height(gp.x, gp.z), 0.0), gp.z)
		await v._place(scene, cs[0])
		await v._frames(3)
		var nearest: Node3D = scene._aff_nearest_villager()
		var prompt: String = scene._prompt()
		var giver_wins: bool = cs[2]
		if nearest != giver:
			v._check(false, "The test villager is the nearest person at %s (a pupil in the way?)" % [cs[0]])
			continue
		if giver_wins:
			v._check(prompt.find("E · Nhận việc") != -1, "Giver nearest: the prompt offers the job (%s)" % prompt)
			scene._interact()
			v._check(job.state == "active" and scene.activity.is_empty(), "…and E accepts it rather than starting the game (%s)" % job.state)
		else:
			v._check(prompt.begins_with("E · Cầm con quay"), "Station nearer: the prompt is the station's (%s)" % prompt)
			scene._interact()
			v._check(job.state == "offered" and str(scene.activity.get("id", "")) == "top", "…and E starts the station's game")
			scene._end_activity(false)
		await v._frames(2)
	scene.jobs_force("hai_xoai", giver_id)
	giver.position = home0
	scene.notify_teleport()
	state["speed"] = speed0


# --- Village life (NPC daily schedules): NpcLife / NpcSchedule / VillageNav.
# The clock is set to a few times of day (every jump puts the villagers where
# their schedule has them) and the village is checked: pupils bound for
# school at 07:00, farmers in the fields at 09:00, everyone indoors at 21:00
# (Mẹ in her yard), the clerks at their counters in opening hours and the
# shops shut at night (prompt and E agree), a villager walking a route
# without getting stuck or into a wall, cyclists riding the roads, and a
# different day giving a different village while the same day repeats.
static func _npc_at(v, scene, pinned_unix: float, hour: int, minute: int, day_offset := 0) -> void:
	scene.clock.override_unix = pinned_unix + float((hour - 9) * 3600 + minute * 60 + day_offset * 86400)
	scene.clock.preview = -1
	await v._frames(4)


static func _npc_away(v, scene) -> void:
	# the player out of everyone's way (no NPC stops to greet them)
	scene.player.position = Vector3(-118.0, 1.0, 72.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(2)


static func run_npc_life(v, scene, pinned_unix: float) -> void:
	var life = scene.npc_life
	v._check(life != null, "NpcLife runs the villagers")
	if life == null:
		return
	var Nav = preload("res://game/life/npc/VillageNav.gd")
	scene.combat.invulnerable_until = 1e12
	var pupils: Array = []
	var farmers: Array = []
	var clerks: Array = []
	for n in life.npcs:
		match str(n.role):
			"pupil": pupils.append(n)
			"farmer": farmers.append(n)
			"clerk": clerks.append(n)
	v._check(life.npcs.size() >= 42 and life.extras.size() >= 6 and life.cyclists.size() >= 4, "The village has its people, %d extra walkers and %d cyclists (%d NPCs)" % [life.extras.size(), life.cyclists.size(), life.npcs.size()])
	# the edges are checked once the ground cover is baked (a short --only run gets here before that)
	if not life.nav_validated and scene.get("ground_cover") != null and not scene.ground_cover.done:
		scene.ground_cover.finish()
	for i in 120:
		if life.nav_validated:
			break
		await v._frames(1)
	v._check(life.nav_validated and life.nav_blocked == 0, "Every road / path edge of the NPC network is clear of walls (%d blocked, checked %s)" % [life.nav_blocked, life.nav_validated])
	var missing: Array = life.nav.unreachable_from("school_gate")
	v._check(missing.is_empty(), "Every house, shop, field and the school are reachable on the roads (%s)" % [missing])
	await _npc_away(v, scene)

	# 07:00 — pupils bound for school
	await _npc_at(v, scene, pinned_unix, 7, 0)
	var school := Rect2(-45.0, -100.0, 50.0, 47.0)
	var bound := 0
	var travelling: Array = []
	for n in pupils:
		var st: Dictionary = life.status(n.node)
		var goal: Vector2 = st.goal
		var at_school: bool = school.has_point(Vector2(n.node.position.x, n.node.position.z))
		if (st.dest == "school_yard" or str(st.dest).begins_with("class:")) and (at_school or school.has_point(goal)):
			bound += 1
		else:
			print("DIAG npc pupil %s at 07:00: %s %s mode=%s at %s goal %s" % [n.id, st.act, st.dest, st.mode, n.node.position, goal])
		if st.mode == "travel":
			travelling.append([n, Vector2(n.node.position.x, n.node.position.z).distance_to(Nav.SCHOOL_GATE_OUT)])
	v._check(bound == pupils.size() and pupils.size() >= 14, "At 07:00 every pupil is at school or on the way there (%d/%d)" % [bound, pupils.size()])
	# the minute a group sets off (06:20..07:00): those on the road head for the gate
	travelling.clear()
	for m in range(20, 60, 2):
		await _npc_at(v, scene, pinned_unix, 6, m)
		for n in pupils:
			if life.status(n.node).mode == "travel" and life.status(n.node).dest == "school_yard":
				travelling.append([n, float(life.status(n.node).len) - float(life.status(n.node).s)])
		if not travelling.is_empty():
			break
	await v._frames(90)
	var closer := 0
	for t in travelling:
		var n = t[0]
		var st2: Dictionary = life.status(n.node)
		var left_now: float = float(st2.len) - float(st2.s)
		if (st2.mode != "travel" or left_now < float(t[1]) - 1.0) and school.has_point(st2.goal):
			closer += 1
	v._check(travelling.size() > 0 and closer == travelling.size(), "Pupils on the road in the morning walk on toward the school (%d/%d)" % [closer, travelling.size()])

	# 09:00 — farmers in their fields, clerks at the counters, shops open
	await _npc_at(v, scene, pinned_unix, 9, 0)
	var in_field := 0
	for n in farmers:
		var st: Dictionary = life.status(n.node)
		var area: Rect2 = life.nav.place_area.get(st.dest, Rect2())
		if st.act == "work" and area.grow(1.0).has_point(Vector2(n.node.position.x, n.node.position.z)):
			in_field += 1
		else:
			print("DIAG npc farmer %s: %s %s mode=%s at %s" % [n.id, st.act, st.dest, st.mode, n.node.position])
	v._check(farmers.size() >= 4 and in_field == farmers.size(), "At 09:00 the farmers work in the fields (%d/%d)" % [in_field, farmers.size()])
	var at_post := 0
	for n in clerks:
		var i: int = n.shop
		var post: Vector3 = scene.shop_clerk_homes[i]
		if n.node.visible and Vector2(n.node.position.x - post.x, n.node.position.z - post.z).length() < 0.6 and life.shop_open(i):
			at_post += 1
	v._check(clerks.size() == 3 and at_post == 3, "At 09:00 the three clerks keep their counters and the shops are open (%d/3)" % at_post)
	var me: Node3D = scene.home.mother
	var HB = preload("res://game/life/village/HouseBuilder.gd")
	var me_spots := {}
	for hm in [[8, 0], [10, 0], [12, 30], [16, 0]]:
		await _npc_at(v, scene, pinned_unix, hm[0], hm[1])
		await v._frames(30)
		var local: Vector3 = HB.to_local(me.position)
		var in_yard: bool = local.z > float(HB.PLINTH[3]) and absf(local.x) < HB.FENCE_X and local.z < HB.FENCE_ZF
		v._check(me.visible and in_yard, "Mẹ is in her yard / garden at %02d:%02d (local %.1f, %.1f)" % [hm[0], hm[1], local.x, local.z])
		me_spots["%.0f_%.0f" % [local.x, local.z]] = true
	v._check(me_spots.size() >= 2, "Mẹ moves about the yard and garden over the day (%d spots)" % me_spots.size())

	# a villager walks a route: no stall, never through a wall. Who is on the
	# road at one minute depends on the day's seeded plans (09:20 alone found
	# nobody on some days), so the morning is searched in 10-minute steps.
	var walker = null
	var found_at := ""
	for step in 13: # 09:20 .. 11:20
		var mins := 20 + step * 10
		await _npc_at(v, scene, pinned_unix, 9 + int(mins / 60.0), mins % 60)
		for n in life.npcs:
			if n.bike == null and n.mode == "travel" and float(n.len) - float(n.s) > 25.0 and n.role != "mother":
				walker = n
				found_at = "%02d:%02d" % [9 + int(mins / 60.0), mins % 60]
				break
		if walker != null:
			break
	v._check(walker != null, "Someone is walking somewhere in the morning (%s)" % (found_at if walker != null else "nobody 09:20-11:20"))
	if walker != null:
		var wn: Node3D = walker.node
		# the player 7 m to one side: near enough for the full-detail update
		var wdir: Vector2 = walker.get("dir", Vector2(0.0, 1.0))
		var side := Vector3(-wdir.y, 0.0, wdir.x)
		scene.player.position = wn.position + side * 7.0 + Vector3(0.0, 0.5, 0.0)
		scene.player.velocity = Vector3.ZERO
		scene.notify_teleport()
		var w0: float = float(walker.walked)
		var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
		var through := 0
		var off_line := 0.0
		var prev: Vector3 = wn.position
		var t0: float = scene.elapsed
		for k in 480:
			await v.physics_frame
			var now: Vector3 = wn.position
			# every tick's step (a few cm): no step passes through a wall
			var q := PhysicsRayQueryParameters3D.create(prev + Vector3(0.0, 0.6, 0.0), now + Vector3(0.0, 0.6, 0.0), 0xFFFFFFFF & ~(1 << 18) & ~(1 << 11))
			q.exclude = [scene.player.get_rid()]
			var hit := space.intersect_ray(q)
			if not hit.is_empty() and (hit.normal as Vector3).y < 0.6:
				through += 1
				print("DIAG npc walker step %s -> %s hits %s" % [prev, now, hit.collider.get_path() if hit.collider is Node else hit.collider])
			if walker.mode == "travel" and k % 10 == 0:
				var line: PackedVector2Array = walker.line
				var best := INF
				for j in range(1, line.size()):
					best = minf(best, Geometry2D.get_closest_point_to_segment(Vector2(now.x, now.z), line[j - 1], line[j]).distance_to(Vector2(now.x, now.z)))
				off_line = maxf(off_line, best)
			prev = now
		var walked: float = float(walker.walked) - w0
		var secs: float = scene.elapsed - t0
		print("DIAG npc walker %s (%s -> %s): walked %.1f m in %.1f s, off line %.2f m, blocked %.1f s" % [walker.id, walker.role, walker.seg.get("dest", ""), walked, secs, off_line, float(walker.blocked)])
		v._check(walked >= 0.8 * secs * 0.95, "%s walks on along their route (%.1f m in %.1f s of game time)" % [walker.id, walked, secs])
		v._check(through == 0 and off_line < 1.2, "…on the road, never through a wall (%d wall crossings, %.2f m off the line)" % [through, off_line])
		await _npc_away(v, scene)

	# cyclists ride the roads (errands through the day; pupils ride after
	# school). Confirmed timing-flaky by a probe (tools/_tmp_cyclecheck.gd,
	# since deleted): sampling every 10 min from 08:00-18:00 on one fixed
	# seed found cyclists actually "travel"ing at only 14 of 60 samples
	# (~23%), in bursts with gaps of 35+ min between them — each
	# cyclist_adult's ride/rest cycle is independently seeded
	# (NpcSchedule.gd: ~20-40 min riding, then ~10-35 min stopped at the
	# errand), and cyclist_kids only ride ~17:00-17:55. Sampling 3 single
	# fixed instants ([10:30, 14:00, 17:25]) and requiring 2 of 3 to land in
	# a moving window is a coin flip, not a property of the world — that
	# produced the flaky "seen" counts (1-4 of 3-4) across recent runs, none
	# of which touched NPC routing. Rather than loosen the seen/rode bar or
	# the ride-quality checks below, scan forward across the whole working
	# day in 10 min steps and take the first 3 instants that actually catch
	# a cyclist mid-ride (bounded so a day with no cycling at all still
	# terminates), the same "poll until the real condition holds" approach
	# _wolf_wait uses elsewhere in this file.
	var rode := 0
	var rode_on_road := 0
	var seen := 0
	var minute := 8 * 60
	while seen < 3 and minute < 18 * 60:
		await _npc_at(v, scene, pinned_unix, minute / 60, minute % 60)
		minute += 10
		var riding = null
		for c in life.cyclists:
			if c.mode == "travel":
				riding = c
				break
		if riding == null:
			continue
		var c = riding
		seen += 1
		var p0: Vector3 = c.bike.global_position
		scene.player.position = p0 + Vector3(9.0, 0.5, 9.0)
		scene.notify_teleport()
		var worst := 0.0
		for k in 8:
			await v._frames(30)
			var bp: Vector3 = c.bike.global_position
			if c.mode == "travel" and float(c.s) > 3.0 and float(c.len) - float(c.s) > 3.0:
				worst = maxf(worst, life.nav.dist_to_road(Vector2(bp.x, bp.z)))
		var moved := Vector2(c.bike.global_position.x - p0.x, c.bike.global_position.z - p0.z).length()
		print("DIAG npc cyclist %s: moved %.1f m, worst %.2f m off a road centreline, %s" % [c.id, moved, worst, c.seg.get("dest", "")])
		if moved > 8.0:
			rode += 1
		if worst < 3.3:
			rode_on_road += 1
	v._check(seen >= 2 and rode >= 2, "NPC cyclists ride along (%d of %d moved on)" % [rode, seen])
	v._check(rode_on_road == seen, "…and keep to the roads (%d/%d)" % [rode_on_road, seen])
	await _npc_away(v, scene)

	# 21:00 — everyone indoors, the shops shut
	await _npc_at(v, scene, pinned_unix, 21, 0)
	await v._frames(10)
	var out := []
	for n in life.npcs:
		if n.role == "mother":
			continue
		if n.node.visible or n.mode != "hidden":
			out.append("%s(%s %s %s)" % [n.id, n.role, n.seg.get("dest", ""), n.mode])
	v._check(out.is_empty(), "At 21:00 every villager, pupil and clerk has gone indoors (%s)" % [out])
	v._check(me.visible, "Mẹ is still about her home at night")
	var shut_ok := 0
	for i in 3:
		var post: Vector3 = scene.shop_clerk_homes[i]
		scene.player.position = Vector3(post.x, 0.5, post.z + 1.2)
		scene.player.velocity = Vector3.ZERO
		scene.notify_teleport()
		await v._frames(3)
		var prompt: String = scene._prompt()
		scene._interact()
		await v._frames(2)
		var toast: String = str(scene.toast_label.text)
		var shut: bool = not life.shop_open(i) and prompt.find("đã đóng cửa") != -1 and prompt.find("Mua bán") == -1 and scene.shop_panel == null and toast.find("đã đóng cửa") != -1
		if not shut:
			print("DIAG npc shop %d at night: open=%s prompt=%s toast=%s panel=%s" % [i, life.shop_open(i), prompt, toast, scene.shop_panel])
		if scene.shop_panel != null:
			scene.shop_panel.close()
		if shut:
			shut_ok += 1
	v._check(shut_ok == 3, "At 21:00 every shop says it is closed and E only says so (%d/3)" % shut_ok)
	# before opening the prompt says so too
	await _npc_at(v, scene, pinned_unix, 5, 0)
	var post2: Vector3 = scene.shop_clerk_homes[2]
	scene.player.position = Vector3(post2.x, 0.5, post2.z + 1.2)
	scene.notify_teleport()
	await v._frames(3)
	var early_prompt: String = scene._prompt()
	v._check(early_prompt.find("chưa mở cửa") != -1, "At 05:00 the shop hasn't opened yet (%s)" % early_prompt)
	await _npc_away(v, scene)

	# the same day repeats, another day differs
	await _npc_at(v, scene, pinned_unix, 10, 0)
	life.resync()
	var a := {}
	for n in life.npcs:
		a[n.id] = n.node.position
	await _npc_at(v, scene, pinned_unix, 10, 0, 1)
	life.resync()
	var differ := 0
	for n in life.npcs:
		if n.node.position.distance_to(a[n.id]) > 2.0:
			differ += 1
	await _npc_at(v, scene, pinned_unix, 10, 0)
	life.resync()
	var same := 0
	for n in life.npcs:
		if n.node.position.distance_to(a[n.id]) < 0.05:
			same += 1
		else:
			print("DIAG npc %s not repeated: %s vs %s" % [n.id, n.node.position, a[n.id]])
	v._check(differ >= 8, "Another day puts the villagers elsewhere at 10:00 (%d of %d moved)" % [differ, life.npcs.size()])
	v._check(same == life.npcs.size(), "The same day and time puts everyone in the same place again (%d/%d)" % [same, life.npcs.size()])

	scene.clock.override_unix = pinned_unix
	await v._frames(4)
	scene.player.position = Vector3(0.0, 0.5, 16.0)
	scene.notify_teleport()
	await v._frames(4)
