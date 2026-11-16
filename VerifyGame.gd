extends SceneTree


# The verification domains live in tools/verify/ as plain scripts; each
# static run*(v, scene) gets this tree as `v` for the shared helpers.
const CheckTerrain = preload("res://tools/verify/CheckTerrain.gd")
const CheckVillage = preload("res://tools/verify/CheckVillage.gd")
const CheckFishing = preload("res://tools/verify/CheckFishing.gd")
const CheckQuests = preload("res://tools/verify/CheckQuests.gd")
const CheckSchool = preload("res://tools/verify/CheckSchool.gd")
const CheckWorld = preload("res://tools/verify/CheckWorld.gd")
const CheckHud = preload("res://tools/verify/CheckHud.gd")
const CheckBike = preload("res://tools/verify/CheckBike.gd")
const CheckGround = preload("res://tools/verify/CheckGround.gd")
const CheckCave = preload("res://tools/verify/CheckCave.gd")
const CheckWolves = preload("res://tools/verify/CheckWolves.gd")
const CheckRats = preload("res://tools/verify/CheckRats.gd")
const CheckBase = preload("res://tools/verify/CheckBase.gd")


const RaceRules = preload("res://game/life/activities/RaceRules.gd")
const FAINT_SPOT := Vector3(-118.0, 1.0, 72.0) # the pouch check's faint: the village's quiet west edge, no prompt within reach


var failures: Array[String] = []


# Heartbeat: a plain thread prints the last check, the frame counters and
# the run time to stderr every 30 s. A stalled run then shows whether frames
# still advance (a script wait that never ends) or not (the main thread is
# blocked), and after which check. It only reads Engine counters and a
# string guarded by _hb_lock, never scene nodes (those are main-thread only).
const HB_PERIOD_MS := 30000
var _hb_label: String = "start"
var _hb_lock: Mutex = Mutex.new()
var _hb_quit: bool = false
var _hb_thread: Thread = null

# --only=a,b runs just the domain checks whose tag contains a or b;
# --skip=a,b drops them. The inline setup/combat/village section always runs
# (later checks read the state it leaves), so --only narrows a ~25-minute run
# to minutes for iterating on one domain. --list prints the tags and quits.
# Careful: a skipped check also skips the world state it builds (an already
# done quest, a parked bike...), so a filter can make a later check fail for
# that reason — treat --only as an iteration tool, --skip results with care.
const CHECK_TAGS := [
	"mountains", "summits", "camera_terrain", "sdfgi_guard",
	"home", "tools", "fishing", "held_tool_grip", "archery", "school",
	"affinity_names", "affinity_greet_gift", "jobs", "garden", "paddy",
	"save_roundtrip_3c", "lock_blocks_actions", "gift_choice",
	"mango_supply", "herbs", "giver_prompt_agrees",
	"midnight", "quests", "hud", "bike", "bike_recovery", "ground", "races",
	"cave", "secret_cave", "cave_chests", "story",
	"wolves", "e_chain_w4", "faints_w4", "save_w4", "ghost_fight",
	"vehicles", "npc_life", "bridges_manor", "rats", "outer_world",
]
var _only: PackedStringArray = []
var _skip: PackedStringArray = []

# True when tag survives --only/--skip; prints a SKIP line when filtered so
# the log still shows the domain's place in the run.
func _want(tag: String) -> bool:
	var ok := true
	if not _only.is_empty():
		ok = false
		for o in _only:
			if tag.contains(o):
				ok = true
				break
	for s in _skip:
		if s != "" and tag.contains(s):
			ok = false
	if not ok:
		print("SKIP domain check: %s" % tag)
	return ok

func _hb_loop() -> void:
	var t0: int = Time.get_ticks_msec()
	var next: int = t0 + HB_PERIOD_MS
	while not _hb_quit:
		OS.delay_msec(250)
		var now: int = Time.get_ticks_msec()
		if now < next:
			continue
		next = now + HB_PERIOD_MS
		_hb_lock.lock()
		var label: String = _hb_label
		_hb_lock.unlock()
		printerr("HEARTBEAT %ds: drawn %d, physics %d, time_scale %.2f, last check [%s]" % [(now - t0) / 1000, Engine.get_frames_drawn(), Engine.get_physics_frames(), Engine.time_scale, label])

func _hb_stop() -> void:
	if _hb_thread != null and _hb_thread.is_started():
		_hb_quit = true
		_hb_thread.wait_to_finish()

func _initialize() -> void:
	_hb_thread = Thread.new()
	_hb_thread.start(_hb_loop)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			_only = a.substr(7).split(",")
		elif a.begins_with("--skip="):
			_skip = a.substr(7).split(",")
		elif a == "--list":
			print("Domain check tags (use with --only= / --skip=):")
			for t in CHECK_TAGS:
				print("  ", t)
			_hb_stop()
			quit(0)
			return
	# The run is off-screen while someone may be using this PC: ask the window
	# not to take the keyboard, so their keys (WASD, Space, E...) don't drive
	# the player mid-check. (Windows may still hand it focus at launch.)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	_hb_lock.lock()
	_hb_label = message
	_hb_lock.unlock()
	if condition:
		print("PASS: ", message)
	else:
		failures.append(message)
		print("FAIL: ", message) # push_error alone logs "ERROR: ...", which a count of "^FAIL" lines (the MCP verify_status) never saw
		push_error(message)

func _frames(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame

func _capture(filename: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var result := image.save_png(ProjectSettings.globalize_path("res://artifacts/" + filename))
	_check(result == OK and not image.is_empty(), "Rendered " + filename)

# Drives the player along world waypoints with real CharacterBody3D physics
# (on top of the game's own idle tick). False if a waypoint isn't reached in
# max_ticks physics ticks, i.e. something solid is in the way.
func _walk(scene, points: Array, max_ticks := 360) -> bool:
	for target in points:
		var t0 := Engine.get_physics_frames()
		while true:
			await physics_frame
			var p: Vector3 = scene.player.position
			var d := Vector2(target.x - p.x, target.z - p.z)
			if d.length() < 0.3:
				break
			if Engine.get_physics_frames() - t0 > max_ticks:
				print("DIAG walk: stuck at %s heading for %s" % [p, target])
				return false
			var v := d.normalized() * 2.6
			scene.player.velocity = Vector3(v.x, -0.5 if scene.player.is_on_floor() else scene.player.velocity.y - 0.3, v.y)
			scene.player.move_and_slide()
	return true


# All XP ever earned: the levels' thresholds plus the current bar.
func _total_xp(st) -> int:
	var t: int = int(st.xp)
	for l in range(1, int(st.level)):
		t += st.xp_to_next(l)
	return t


func _place(scene, at: Vector3) -> void:
	scene.player.position = Vector3(at.x, maxf(scene._ground_height(at.x, at.z), 0.0) + 0.3, at.z)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await _frames(3)


# Presses and releases an input action through the real Input path, so the
# game's is_action_just_pressed sees it on its next physics tick.
func _tap(action: String) -> void:
	var down := InputEventAction.new()
	down.action = action
	down.pressed = true
	Input.parse_input_event(down)
	await _frames(2)
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)
	await _frames(2)


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	# Pin the clock to today 09:00 local (system mode) right away so the rest
	# of this run doesn't depend on the wall-clock time it happens to launch
	# at (Task 4) — e.g. day/night state, or running near a real hour
	# boundary. Cleared briefly only around the "Clock follows the computer"
	# check below, then re-pinned.
	var today: Dictionary = Time.get_date_dict_from_system()
	var pinned_unix: float = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 9, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.override_unix = pinned_unix
	# ...and in "system" mode: the pin (override_unix) only drives that mode, and
	# SceneRebuilder takes the mode from the player's user://settings.cfg, which
	# --fresh does not skip. With "Tự do" (free) saved there every clock-driven
	# check (clock follows the computer, class hours, the villagers' 05:00 / 09:00 /
	# 21:00 schedules, another day) ran on the free clock instead of the pin.
	scene.clock.set_mode("system")
	await _frames(12)
	_check(scene.player != null, "Player exists")
	_check(scene.live_trees.size() > 100, "Replacement foliage loaded")
	_check(scene.environment_settings.sdfgi_enabled or scene.realism.quality < 3 or scene.realism._gi_resume_frame >= 0, "Realism environment active")
	_check(scene.realism.stats.get("water", 0) > 0, "Water shader applied")
	var mountain_ground: Node = scene.scene_root.find_child("Mountain ground", true, false)
	var ground_chunk: MeshInstance3D = mountain_ground.get_child(0) if mountain_ground != null and mountain_ground.get_child_count() > 0 else null
	_check(ground_chunk != null and ground_chunk.material_override is ShaderMaterial and str(ground_chunk.material_override.shader.resource_path).ends_with("realism_mountain.gdshader"), "Mountain uses the realism mountain terrain shader")
	_check(scene.scene_root.get_node("Terrain").find_child("MountainRing*", true, false) == null, "The smooth MountainRing meshes are replaced by the rugged heightfield")
	var hud = scene.get_node("HUD")
	_check(hud.quest_hud != null and hud.get("quest_label") == null, "Pinned-quest HUD line connected (the old objectives list is gone)")
	var start: Vector3 = scene.player.position
	var player_anim: AnimationPlayer = null
	for body in scene.realism.rigs:
		if str(body.name) == "Player":
			player_anim = scene.realism.rigs[body].anim
	Input.action_press("move_right")
	await _frames(6) # let the locomotion clip start (past its 0.25 s blend) before measuring
	var loco_clip0: String = player_anim.current_animation if player_anim != null else ""
	var loco_pos0: float = player_anim.current_animation_position if player_anim != null else 0.0
	var loco_clip_length: float = player_anim.current_animation_length if player_anim != null and player_anim.has_animation(loco_clip0) else 0.0
	# "Wall time" here is simulated seconds (sum of processed deltas), not the
	# OS clock: this test's render frames can take far longer than their
	# simulated delta under a loaded/slow machine (same reason sprint_ok's
	# stamina-drain check above rides out "hidden" catch-up ticks), which
	# would make an OS-clock comparison flaky independent of any real bug.
	var loco_t0: float = scene.elapsed
	# Sample an adaptive window capped at half a clip length of simulated
	# time, however many real frames that takes: long enough to prove the
	# clip is moving, short enough that fposmod's single unwrap below can
	# never be ambiguous with a short, fast-looping clip on a slow renderer.
	var loco_frames := 0
	while loco_frames < 40 and (loco_clip_length <= 0.0 or scene.elapsed - loco_t0 < 0.5 * loco_clip_length):
		await _frames(1)
		loco_frames += 1
	var loco_clip1: String = player_anim.current_animation if player_anim != null else ""
	var loco_pos1: float = player_anim.current_animation_position if player_anim != null else 0.0
	var loco_wall_elapsed: float = scene.elapsed - loco_t0
	# fposmod tolerates the clip having looped back past 0 during the window.
	var loco_advanced: float = fposmod(loco_pos1 - loco_pos0, loco_clip_length) if loco_clip_length > 0.0 else 0.0
	var loco_ok: bool = player_anim != null and loco_clip0 == loco_clip1 and loco_clip1 in ["Player_Jog", "Walk", "Player_Sprint"] and loco_clip_length > 0.0 and loco_advanced > 0.4 * minf(loco_wall_elapsed, 0.9 * loco_clip_length)
	if not loco_ok:
		print("DIAG locomotion: clip0=%s clip1=%s pos0=%.3f pos1=%.3f advanced=%.3f wall_elapsed=%.3f clip_length=%.3f frames=%d move_right_pressed=%s night=%s anim_override=%s" % [loco_clip0, loco_clip1, loco_pos0, loco_pos1, loco_advanced, loco_wall_elapsed, loco_clip_length, loco_frames, Input.is_action_pressed("move_right"), scene.night, (scene.player_skills.anim_override() if scene.player_skills != null else "n/a")])
	_check(loco_ok, "Player locomotion animation advances while moving")
	Input.action_release("move_right")
	_check(scene.player.position.distance_to(start) > 0.4, "Movement changes player position")
	await _frames(12)
	await _capture("godot-gameplay.png")
	hud.open_menu(1)
	var paused_position: Vector3 = scene.player.position
	await _frames(4)
	_check(paused and hud.overlay.visible, "Inventory pauses the game")
	_check(scene.player.position == paused_position, "Player stays still while paused")
	_check(str(scene.inventory.coins) in hud.bag_page.coins_label.text, "Inventory displays real counters")
	await _capture("godot-inventory.png")
	hud.menu_buttons[2].pressed.emit()
	_check(hud.tabs.current_tab == 2, "Settings medallion opens settings")
	hud.night_toggle.button_pressed = true
	_check(scene.night, "Night switch updates the scene")
	hud.night_toggle.button_pressed = false
	hud.zoom.value = 10.0
	_check(is_equal_approx(scene.cam_distance, 10.0), "Camera slider updates the scene")
	await _frames(2)
	await _capture("godot-settings.png")
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_size(Vector2i(960, 540))
		await _frames(3)
		_check(hud.resume_button.get_global_rect().end.y <= hud.root.size.y, "Menu fits 960x540 logical canvas")
		await _capture("godot-small-menu.png")
		DisplayServer.window_set_size(Vector2i(1280, 720))
	hud.resume_button.pressed.emit()
	_check(not paused and not hud.overlay.visible, "Resume restores game")
	# --- open world: mountains reachable on foot and by flight
	var far := Vector3(-8.0 + 230.0, 0.0, -25.0)
	scene.player.position = Vector3(far.x, scene._ground_height(far.x, far.z) + 1.0, far.z)
	scene.notify_teleport()
	await _frames(3)
	_check(Vector2(scene.player.position.x + 8.0, scene.player.position.z + 25.0).length() > 200.0, "Player can stand on the mountain ring")
	scene.player.position.y += 80.0
	scene.flying = true
	await _frames(3)
	_check(scene.player.position.y > 60.0, "Flight is not capped below the mountain tops")
	scene.flying = false
	if _want("mountains"):
		await CheckTerrain.run_mountains(self, scene)
	if _want("summits"):
		await CheckTerrain.run_summits(self, scene)
	if _want("camera_terrain"):
		await CheckTerrain.run_camera_terrain(self, scene)
	scene.player.position = start
	scene.notify_teleport()
	await _frames(20)

	# --- skills & combat
	var st = scene.stats
	var s0: float = st.stamina
	Input.action_press("move_run")
	Input.action_press("move_forward")
	await _frames(50)
	Input.action_release("move_run")
	Input.action_release("move_forward")
	_check(st.stamina < s0, "Sprinting drains stamina")
	st.stamina = 0.0
	Input.action_press("move_run")
	Input.action_press("move_forward")
	for i in 20:
		# Hold stamina (and its regen-delay timer) at 0 for the whole window.
		# _frames()'s alternating await physics_frame/process_frame only
		# observes one physics tick per iteration; under a slow/loaded frame
		# Godot runs extra physics catch-up ticks in between that we never
		# see, and PlayerStats.tick()'s 0.8 s-idle stamina regen could creep
		# stamina back above 0 during those hidden ticks and let sprint_ok()
		# resume sprint before we ever observe it — a test-timing gap (seen
		# once in practice), not a real gameplay path: sprint_ok() already
		# refuses sprint outright whenever stamina <= 0.
		st.stamina = 0.0
		st.since_stamina = 0.0
		await physics_frame
		await process_frame
	Input.action_release("move_run")
	Input.action_release("move_forward")
	var hspeed := Vector2(scene.player.velocity.x, scene.player.velocity.z).length()
	_check(hspeed <= scene.WALK_SPEED + 0.1, "Sprint stops at zero stamina")
	st.chi = 0.0
	scene.toast_label.text = ""
	_check(not scene.player_skills.release_kame(1.2), "Kame refused without chi")
	_check(scene.toast_label.text.find("nội lực") != -1, "Refused kame shows a toast")
	st.chi = st.max_chi()
	var chi0: float = st.chi
	_check(scene.player_skills.release_kame(1.2) and st.chi < chi0, "Kame fires and spends chi")
	await _frames(70)
	var dog = scene.enemies.spawn("dog", scene.player.position + Vector3(0.0, 0.0, 3.0))
	await _frames(3)
	var hp0: float = dog.hp
	scene.combat.hit_sphere(dog.global_position, 1.0, 20.0, 0.0, {})
	_check(dog.hp < hp0, "Hits damage an enemy")
	var dog3 = scene.enemies.spawn("dog", scene.player.position + Vector3(0.0, 0.0, 2.5))
	await _frames(3)
	var hp0c: float = dog3.hp
	var dir_to_dog: Vector3 = dog3.global_position - scene.player.global_position
	scene.combat.hit_arc(scene.player.global_position, dir_to_dog, 3.0, 70.0, 15.0, 0.0, {"stick": true})
	_check(dog3.hp < hp0c, "Stick arc damages an enemy")
	dog3.despawn()
	var xp0: int = st.xp
	var lv0: int = st.level
	var dog_from: Vector3 = dog.global_position
	scene.combat.hit_sphere(dog.global_position, 1.0, 9999.0, 0.0, {})
	await _frames(2)
	_check(not dog.is_alive() and (st.xp > xp0 or st.level > lv0), "Scaring off an enemy (its Lì runs out) gives XP")
	# plan 5 P4: the dog is scared off, it runs away and is gone
	var run_ticks := int(3.0 * Engine.physics_ticks_per_second)
	for i in run_ticks:
		await physics_frame
	var dog_gone: bool = not is_instance_valid(dog) or not dog.visible or Vector2(dog.global_position.x - dog_from.x, dog.global_position.z - dog_from.z).length() > 5.0
	_check(dog_gone, "A dog with no Lì left runs away (more than 5 m after 3 s)")
	# SkillForces._react (363-377): a light tap only startles a villager (a
	# dodge line, a hop); a real blast (s >= 0.85 — kame push 8) throws them
	# into npc_knocked and they get up again (VillageLife 306-311). Neither
	# ever costs affinity: _aff_hit is gone. The old plan-5-P4 check ("no
	# attack of the player ever touches a villager") was ruled outdated.
	var victim: Node3D = null
	for person in scene.people:
		if person.visible:
			victim = person
			break
	if victim != null:
		var home_pos: Vector3 = victim.position
		var aff0: int = scene.affinity.value(str(victim.name))
		var fwd := Vector3(sin(scene.heading_angle), 0.0, cos(scene.heading_angle))
		victim.position = scene.player.position + fwd * 1.0
		scene._stick_swing()
		_check(not scene.npc_knocked.has(victim) and scene.affinity.value(str(victim.name)) == aff0, "A stick swing never knocks a villager down or costs affinity")
		var line: Node = victim.get_node_or_null("DodgeLine")
		_check(line != null and (line as Label3D).text in preload("res://game/player/PlayerRig.gd").DODGE_LINES, "...the stick swing only makes the villager say a line (%s)" % ("none" if line == null else (line as Label3D).text))
		if line != null:
			line.queue_free()
		scene._fire_kame()
		_check(scene.npc_knocked.has(victim) and scene.affinity.value(str(victim.name)) == aff0, "A Kamehameha throws the villager off their feet yet never costs affinity")
		scene.npc_knocked.erase(victim)
		victim.position = home_pos
		scene.kame_beam_left = 0.0
	st.add_xp(20000)
	_check(st.points > 0, "Levels grant skill points")
	var r0: int = scene.skills.rank("spin")
	_check(scene.skills.upgrade("spin", st) and scene.skills.rank("spin") == r0 + 1, "Spending a point raises a rank")
	# The faint (and so the pouch) happens at a fixed spot clear of every other
	# prompt: wherever the earlier checks had left the player, a station's E (the
	# bee tree at (2, -11), r 2.6) could win over the pouch's F.
	var before_faint: Vector3 = scene.player.global_position
	scene.player.position = FAINT_SPOT
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await _frames(20)
	if scene._prompt() != "":
		print("DIAG pouch: the faint spot %s already has a prompt (%s)" % [scene.player.global_position, scene._prompt()])
	var dog2 = scene.enemies.spawn("dog", scene.player.position + Vector3(1.0, 0.0, 0.0))
	await _frames(2)
	scene.combat.invulnerable_until = 0.0
	scene.combat.parry_until = scene.combat.clock + 0.3
	var hp1: float = st.hp
	scene.combat.hurt_player(20.0, dog2.global_position, dog2, true)
	_check(is_equal_approx(st.hp, hp1), "Perfect parry negates damage")
	scene.combat.invulnerable_until = 0.0
	scene.combat.parry_until = 0.0
	st.xp = 50
	scene.inventory.coins = 100
	if scene.pouch_data().is_empty() == false:
		scene.service.request_now("pouch_pickup")
		scene.inventory.coins = 100
	scene.combat.hurt_player(99999.0, dog2.global_position, dog2, true)
	_check(st.dead, "Lethal damage faints the player")
	var faint_at: Vector3 = scene.player.global_position
	_check(scene.inventory.coins == 90 and int(scene.pouch_data().get("n", 0)) == 10 and scene.pouch_node != null, "Fainting spills a tenth of the coins into a pouch (coins %d, pouch %s)" % [scene.inventory.coins, scene.pouch_data()])
	for i in 240:
		await physics_frame
		await process_frame
		if not st.dead:
			break
	_check(not st.dead and is_equal_approx(st.hp, st.max_hp()), "Player respawns with full HP")
	_check(st.xp == 50, "Fainting costs no KN (%d)" % st.xp)
	_check(scene.toast_label.text.find("Túi xu con làm rơi") != -1, "...and the wake-up toast mentions the pouch (%s)" % scene.toast_label.text)
	scene.player.position = faint_at + Vector3(0.5, 0.0, 0.0)
	_check(scene._prompt() == "F · Nhặt túi xu", "Next to the pouch the prompt offers to pick it up (%s)" % scene._prompt())
	scene._pickup()
	await _frames(3)
	_check(scene.inventory.coins == 100 and scene.pouch_data().is_empty() and scene.pouch_node == null, "Picking the pouch up gives the coins back (coins %d)" % scene.inventory.coins)
	scene.player.position = before_faint # back where the checks before had the player
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await _frames(4)
	var SaveGame = load("res://game/SaveGame.gd")
	var data: Dictionary = SaveGame.collect(scene)
	SaveGame.write(data, "user://verify_save.json")
	var lv: int = st.level
	var pts0: int = st.points
	var xp1: int = st.xp
	var rank0: int = scene.skills.rank("spin")
	st.level = 1
	st.points = 0
	st.xp = 0
	scene.skills.ranks["spin"] = 0
	SaveGame.apply(scene, SaveGame.read("user://verify_save.json"))
	_check(st.level == lv, "Save round-trips the level")
	_check(st.points == pts0 and st.xp == xp1 and scene.skills.rank("spin") == rank0, "Save round-trips points, xp and skill ranks")
	dog2.despawn()
	await _capture("godot-combat.png")

	# --- fix-wave regression checks ---
	if "--fresh" in OS.get_cmdline_user_args():
		var save_path := "user://save.json"
		var existed_before := FileAccess.file_exists(save_path)
		var mtime_before: int = FileAccess.get_modified_time(save_path) if existed_before else 0
		var size_before: int = FileAccess.get_file_as_bytes(save_path).size() if existed_before else 0
		OS.delay_msec(1100) # modified time has 1 s resolution
		scene.save_now()
		var untouched := FileAccess.file_exists(save_path) == existed_before
		if existed_before:
			untouched = untouched and FileAccess.get_modified_time(save_path) == mtime_before and FileAccess.get_file_as_bytes(save_path).size() == size_before
		_check(untouched, "--fresh: save_now() does not write user://save.json")

	# Spawned beyond every attack's range (orb's max is 16 m) so it never
	# windups into an attack and drops out of CHASE — the state the summon
	# timer requires — for the whole forced-summon loop below.
	var boss = scene.enemies.spawn("boss", scene.player.position + Vector3(0.0, 0.0, 25.0))
	await _frames(2)
	boss.state = 3 # Enemy.State.CHASE
	for i in 6:
		boss.summon_timer = 0.0
		await _frames(2)
	var alive_summons := 0
	for s in boss.summons:
		if is_instance_valid(s) and s.is_alive():
			alive_summons += 1
	_check(alive_summons <= 4, "Boss summons stay capped at 4 alive")
	_check(boss.summons.size() > 0, "Boss actually summoned ghosts during the forced loop")
	boss.despawn()

	var dog4 = scene.enemies.spawn("dog", scene.player.position + Vector3(4.0, 0.0, 0.0))
	await _frames(3)
	var push_start: Vector3 = dog4.global_position
	dog4.take_hit(0.0, Vector3(1.0, 0.0, 0.0) * 8.0, {})
	# Exactly 1 s of simulated physics, however slowly frames render:
	# _frames() awaits physics_frame then process_frame, and under a slow
	# renderer Godot runs extra physics catch-up ticks in between that it
	# never counts, so "60 frames" used to mean several simulated seconds.
	var push_ticks0 := Engine.get_physics_frames()
	while Engine.get_physics_frames() - push_ticks0 < Engine.physics_ticks_per_second:
		await physics_frame
	var push_moved: float = Vector2(dog4.global_position.x - push_start.x, dog4.global_position.z - push_start.z).length()
	if push_moved >= 4.0:
		print("DIAG knockback: moved=%.2f ticks=%d state=%d knock=%s vel=%s" % [push_moved, Engine.get_physics_frames() - push_ticks0, dog4.state, dog4.knock, dog4.velocity])
	_check(push_moved < 4.0, "A push of 8 moves an enemy less than 4 m in 1 s")
	dog4.despawn()

	scene.climbing = {"tree": {"x": scene.player.position.x, "z": scene.player.position.z, "ground": scene.player.position.y, "crownY": scene.player.position.y + 5.0, "kind": "tree"}, "height": 2.0, "angle": 0.0}
	scene.combat.invulnerable_until = 0.0
	scene.combat.parry_until = 0.0
	scene.combat.hurt_player(99999.0, scene.player.position, null, false)
	_check(st.dead, "Fainting while climbing still faints the player")
	for i in 240:
		await physics_frame
		await process_frame
		if not st.dead:
			break
	_check(not st.dead, "Player respawns after fainting while climbing")
	CheckWolves._restore_pouch(scene)
	_check(scene.climbing.is_empty(), "Respawning while climbing clears the climbing state")

	# --- village life (spec A1–A5): clock, bag, shops, home ---
	scene.clock.override_unix = -1.0 # briefly use the real wall clock only for this one check
	await _frames(2)
	var dt: Dictionary = Time.get_datetime_dict_from_system()
	var now_minute: float = float(dt.hour) * 60.0 + float(dt.minute)
	var minute_diff: float = fposmod(scene.minute - now_minute + 720.0, 1440.0) - 720.0 # wrap-tolerant (e.g. 23:59 vs 00:00)
	_check(scene.clock.mode == "system" and absf(minute_diff) < 2.0, "Clock follows the computer")
	scene.clock.override_unix = pinned_unix # re-pin so the rest of the run stays deterministic
	await _frames(2)

	var real_night: bool = scene.clock.is_night() # preview is -1 here, so this is the real clock
	scene._set_time(not real_night) # preview the opposite of the real state, so this always contrasts
	var previewed_night: bool = scene.night
	scene.clock.preview = -1
	await _frames(2)
	_check(previewed_night == (not real_night) and scene.night == real_night, "Night preview lasts until the hour")

	# Task 2: apply_quality() writes user://settings.cfg's "graphics" section
	# and must not wipe the "clock" section (mode) GameHUD's clock-mode
	# option owns. Write a known value first so the check doesn't depend on
	# whatever (if anything) was already on disk, then restore it after.
	# The player's real settings.cfg is backed up byte-for-byte first and put
	# back (or removed, if there wasn't one) before the result is checked, so
	# the check can never leave it modified, pass or fail (3b Task 0).
	var settings_path := "user://settings.cfg"
	var settings_existed := FileAccess.file_exists(settings_path)
	var settings_backup: PackedByteArray = FileAccess.get_file_as_bytes(settings_path) if settings_existed else PackedByteArray()
	var quality_cfg := ConfigFile.new()
	quality_cfg.load(settings_path)
	quality_cfg.set_value("clock", "mode", "free")
	quality_cfg.save(settings_path)
	scene.realism.apply_quality(scene.realism.quality)
	var quality_cfg_after := ConfigFile.new()
	quality_cfg_after.load(settings_path)
	var clock_mode_kept: bool = str(quality_cfg_after.get_value("clock", "mode", "")) == "free"
	if settings_existed:
		var restore := FileAccess.open(settings_path, FileAccess.WRITE)
		if restore != null:
			restore.store_buffer(settings_backup)
			restore.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(settings_path))
	var settings_restored: bool = FileAccess.file_exists(settings_path) == settings_existed and (not settings_existed or FileAccess.get_file_as_bytes(settings_path) == settings_backup)
	_check(clock_mode_kept, "apply_quality() preserves settings.cfg's clock.mode")
	_check(settings_restored, "The settings.cfg check restores the player's file")

	# Shop radius (3b Task 0): measured from the shop's bound clerk.
	var clerk2: Node3D = scene.shop_clerks[2] if scene.shop_clerks.size() > 2 else null
	_check(clerk2 != null, "Tạp hóa (shop 2) has a bound clerk")
	if clerk2 != null:
		var at_counter: Vector3 = clerk2.position + Vector3(0.0, 0.0, 1.2) # the road side
		scene.player.position = Vector3(at_counter.x, scene._ground_height(at_counter.x, at_counter.z) + 0.5, at_counter.z)
		scene.notify_teleport()
		scene.player.velocity = Vector3.ZERO
		await _frames(3)
		var shop_prompt: String = scene._prompt()
		if scene._nearest_shop_index() != 2 or shop_prompt.find("Mua bán") == -1:
			print("DIAG shop: player=%s clerk=%s index=%d prompt=%s" % [scene.player.position, clerk2.position, scene._nearest_shop_index(), shop_prompt])
		_check(scene._nearest_shop_index() == 2, "1.2 m in front of clerk 2 is in shop 2's range")
		_check(shop_prompt.find("Mua bán") != -1, "1.2 m in front of clerk 2 prompts Mua bán")
		scene.player.position = start
		scene.notify_teleport()
		await _frames(2)

	scene.inventory.coins = 200
	var Prices = preload("res://game/life/shops/Prices.gd")
	var PriceRules = preload("res://game/core/PriceRules.gd")
	var ShopActions = preload("res://game/core/actions/ShopActions.gd")
	var tap_hoa = scene.shops_open(2)
	var buy_day: int = scene.service.day() # the day the counter charges by
	var moi_giun_price: int = Prices.buy("moi_giun", buy_day)
	var coins_before_buy: int = scene.inventory.coins
	var bought: bool = await tap_hoa.buy("moi_giun", 3)
	_check(bought and scene.inventory.coins == coins_before_buy - moi_giun_price * 3 and scene.inventory.count("moi_giun") == 3, "Buying spends coins and fills the bag")
	tap_hoa.close()
	await _frames(2)

	scene.give_item("ca_ro", 2, false)
	var tap_hoa2 = scene.shops_open(2)
	var coins_before_sell: int = scene.inventory.coins
	var sold_before: int = ShopActions.sold_today(scene.service, "ca_ro")
	var sold: bool = await tap_hoa2.sell("ca_ro", 2)
	_check(sold and scene.inventory.coins - coins_before_sell == PriceRules.sell_total("ca_ro", scene.service.day(), sold_before, 2) and scene.inventory.count("ca_ro") == 0, "Selling fish earns coins")
	tap_hoa2.close()
	await _frames(2)

	st.hp = 20.0
	scene.give_item("banh_mi", 1, false)
	var ate: bool = scene.use_item("banh_mi")
	_check(ate and is_equal_approx(st.hp, 50.0), "Food restores HP")

	# this checks the rest, not a fight: put back whatever was drawn here by the
	# noise of the checks above (a swarm from a shaken bee tree, a night ghost)
	for e in scene.enemies.enemies.duplicate():
		if is_instance_valid(e) and e.global_position.distance_to(scene.player.global_position) < 30.0:
			scene.enemies.enemies.erase(e)
			e.despawn()
	st.hp = 10.0
	st.stamina = 0.0
	scene.home.sleep()
	await _frames(90)
	var near_foes := []
	if scene.enemies != null:
		for e in scene.enemies.enemies:
			if is_instance_valid(e) and e.global_position.distance_to(scene.player.global_position) < 20.0:
				near_foes.append("%s %d %.1fm" % [e.kind, int(e.state), e.global_position.distance_to(scene.player.global_position)])
	print("DIAG sleep: hp %.1f/%.1f stamina %.1f/%.1f dead %s foes %s" % [st.hp, st.max_hp(), st.stamina, st.max_stamina(), st.dead, near_foes])
	_check(is_equal_approx(st.hp, st.max_hp()) and is_equal_approx(st.stamina, st.max_stamina()), "Sleeping restores vitals")

	scene.give_item("xoai", 2, false)
	var moved: bool = scene.home.move_to_chest("xoai", 2)
	_check(moved and scene.inventory.count("xoai") == 0 and scene.chest.count("xoai") == 2, "Chest stores items")

	scene.core.data["daily"]["counters"].erase("pocket") # in case a loaded save already paid today
	var coins_before_mother: int = scene.inventory.coins
	scene.home.talk_mother()
	var coins_after_first_talk: int = scene.inventory.coins
	scene.home.talk_mother()
	var coins_after_second_talk: int = scene.inventory.coins
	_check(coins_after_first_talk == coins_before_mother + 10 and coins_after_second_talk == coins_after_first_talk, "Mother gives pocket money once a day")

	if _want("home"):
		await CheckVillage.run_home(self, scene)
	if _want("tools"):
		await CheckVillage.run_tools(self, scene, hud)
	if _want("fishing"):
		await CheckFishing.run(self, scene)
	if _want("held_tool_grip"):
		await CheckVillage.run_held_tool_grip(self, scene)
	if _want("archery"):
		await CheckSchool.run_archery(self, scene, player_anim, start)
	if _want("sdfgi_guard"):
		await CheckTerrain.run_sdfgi_guard(self, scene)
	if _want("school"):
		await CheckSchool.run_school(self, scene, player_anim, start, pinned_unix)
	if _want("affinity_names"):
		await CheckVillage.run_affinity_names(self, scene)
	if _want("affinity_greet_gift"):
		CheckVillage.run_affinity_greet_gift(self, scene)
	if _want("jobs"):
		await CheckVillage.run_jobs(self, scene)
	if _want("garden"):
		CheckVillage.run_garden(self, scene)
	if _want("paddy"):
		CheckVillage.run_paddy(self, scene)
	if _want("save_roundtrip_3c"):
		CheckVillage.run_save_roundtrip_3c(self, scene)
	if _want("lock_blocks_actions"):
		await CheckVillage.run_lock_blocks_actions(self, scene)
	if _want("gift_choice"):
		CheckVillage.run_gift_choice(self, scene)
	if _want("mango_supply"):
		await CheckVillage.run_mango_supply(self, scene)
	if _want("herbs"):
		await CheckVillage.run_herbs(self, scene)
	if _want("giver_prompt_agrees"):
		await CheckVillage.run_giver_prompt_agrees(self, scene)
	if _want("midnight"):
		await CheckQuests.run_midnight(self, scene)
	if _want("quests"):
		await CheckQuests.run_quests(self, scene)
	if _want("hud"):
		await CheckHud.run(self, scene, hud)
	if _want("base"):
		await CheckBase.run(self, scene) # R2-G3: the tree house camp, its levels and the ladder's E
	if _want("bike"):
		await CheckBike.run_bike(self, scene)
	if _want("bike_recovery"):
		await CheckQuests.run_bike_recovery(self, scene) # plan 3 Q7: a lost bike comes home; bike_recall at the bus stop
	if _want("ground"):
		await CheckGround.run(self, scene)
	if _want("races"):
		await CheckBike.run_races(self, scene)
	if _want("cave"):
		await CheckCave.run_cave(self, scene)
	if _want("secret_cave"):
		await CheckCave.run_secret_cave(self, scene)
	if _want("cave_chests"):
		await CheckCave.run_cave_chests(self, scene) # plan 4b M6: chests through the service, Định thân pháp, Quạt Ba Tiêu
	if _want("story"):
		CheckQuests.run_story(self, scene) # plan 6: the opening data, the first legend after nm_4, the three stories, Bà and the friends
	if _want("wolves"):
		await CheckWolves.run_wolves(self, scene)
	if _want("e_chain_w4"):
		await CheckWolves.run_e_chain_w4(self, scene)
	if _want("faints_w4"):
		await CheckWolves.run_faints_w4(self, scene)
	if _want("save_w4"):
		await CheckWolves.run_save_w4(self, scene)
	if _want("ghost_fight"):
		await CheckWolves.run_ghost_fight(self, scene) # combat feedback fix (2026-09-27): flight stamina, killable ghosts
	if _want("vehicles"):
		await CheckWorld.run_vehicles(self, scene) # vehicles fix (2026-09-27)
	if _want("npc_life"):
		await CheckVillage.run_npc_life(self, scene, pinned_unix) # village life: NPC daily schedules
	if _want("bridges_manor"):
		await CheckWorld.run_bridges_manor(self, scene) # bridges/manor fix: solid bridges, Dinh thự hoang's stairs and doors
	if _want("rats"):
		await CheckRats.run(self, scene) # rat hunt fix (2026-09-27): Cầm rổ bắt chuột
	if _want("outer_world"):
		await CheckWorld.run_outer_world(self, scene) # Task 7: Outer World integration

	_check(player_anim != null and player_anim.has_animation("Consume") and player_anim.has_animation("LayToIdle") and player_anim.has_animation("Farm_Watering"), "UAL2 clips are available")

	scene.overview = true
	scene.notify_teleport()
	await _frames(45)
	await _capture("godot-overview.png")
	print("GODOT VERIFICATION: ", "PASS" if failures.is_empty() else str(failures))
	_hb_stop()
	quit(0 if failures.is_empty() else 1)


# Races (wave 4 Task 2): each course is started at its start board with E
# (the prompt names it and the record), counts down, then is run for real
# for its first gates (the bike races with Races.autopilot, which only sets
# the bike's input_override; the climb walking with real physics) and
# finished with teleport steps along the course: each step lands a few
# metres before the next gate and the rider goes through it under its own
# physics. A missed gate, lap counting, the records, the rewards, the loop's
# two pupil riders and the cancels (flying on the climb, 40 m off course,
# getting off the bike, E at the board) are checked on the way.
func _race_until(scene, cond: Callable, max_ticks: int) -> bool:
	for i in max_ticks:
		await physics_frame
		if cond.call():
			return true
	return false


# Puts the racer (and the bike, when riding) on the course at s, heading along it.
func _race_step(scene, r, c: Dictionary, s: float, speed := 4.0) -> void:
	var p: Vector3 = r._pos_at(c, s)
	var yaw: float = r._yaw_at(c, s)
	if c.bike:
		scene.bike.heading = yaw
		scene.bike.speed = speed
	scene.heading_angle = yaw
	scene.player.global_position = p + Vector3(0.0, 0.25, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await physics_frame


# Teleport steps through the remaining gates; the rider rides/walks each one.
func _race_steps(scene, r, c: Dictionary) -> bool:
	var guard := 0
	while r.racing() and guard < 40:
		guard += 1
		var k: int = RaceRules.next_gate(r.run)
		var g: Dictionary = c.gates[k]
		var n0: int = int(r.run.passed)
		if float(g.get("r", 0.0)) > 0.0:
			await _race_step(scene, r, c, float(c.len) - 8.0)
			await _walk(scene, [g.pos], 400)
		elif c.bike:
			await _race_step(scene, r, c, float(g.s) - 5.0, 4.5)
			await _race_until(scene, func(): return int(r.run.passed) > n0 or not r.racing(), 240)
		else:
			await _race_step(scene, r, c, float(g.s) - 3.0)
			await _walk(scene, [r._pos_at(c, float(g.s) + 2.0)], 240)
		if int(r.run.passed) == n0 and r.racing():
			print("DIAG race %s: gate %d not passed (player %s, gate %s)" % [c.id, k, scene.player.global_position, g.pos])
			return false
	return r.run.get("state", "") == "done"


func _race_board(scene, r, id: String) -> String:
	var c: Dictionary = r.courses[id]
	var t: Vector3 = r._dir_at(c, float(r.project(c, c.board)[0]))
	scene.bike.speed = 0.0 # a rider coasts up to the board and stops
	scene.player.global_position = c.board + t * 1.2 + Vector3(0.0, 0.3, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await _frames(8)
	return scene._prompt()


# Ground-contact state shared with tools/verify/CheckGround.gd and
# CheckWorld.gd (_gc_hook/_gc_on_pose stay so the skeleton hook and
# sole samples persist across the domain checks).
var _gc_body: StaticBody3D = null


# Sole points of each foot, [ball_l, heel_l, ball_r, heel_r]: the ball-of-
# foot and ankle joints less their rest heights above the skinned sole (the
# mesh bottom). Sampled on skeleton_updated, i.e. the final pose after every
# modifier (FootIK, BikePose), as it is drawn.
var _gc_sole := []
var _gc_lift := 0.0
var _gc_heel := 0.0
var _gc_skel: Skeleton3D = null


func _gc_hook(sc) -> void:
	if _gc_skel != null:
		return
	var info: Dictionary = sc.player_rig.get("realism", {})
	_gc_skel = (info.model as Node3D).find_children("", "Skeleton3D", true, false)[0]
	var s := _gc_skel.global_transform.basis.get_scale().y
	var low := 0.0
	for c in _gc_skel.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).get_aabb().size.y > 1.0:
			low = (c as MeshInstance3D).get_aabb().position.y
	_gc_lift = (_gc_skel.get_bone_global_rest(preload("res://game/PlayerBones.gd").find(_gc_skel, "ball_l")).origin.y - low) * s
	_gc_heel = (_gc_skel.get_bone_global_rest(preload("res://game/PlayerBones.gd").find(_gc_skel, "foot_l")).origin.y - low) * s
	_gc_skel.skeleton_updated.connect(_gc_on_pose)


func _gc_on_pose() -> void:
	var out := []
	var gt := _gc_skel.global_transform
	for side in ["l", "r"]:
		out.append(gt * _gc_skel.get_bone_global_pose(preload("res://game/PlayerBones.gd").find(_gc_skel, "ball_" + side)).origin - Vector3(0, _gc_lift, 0))
		out.append(gt * _gc_skel.get_bone_global_pose(preload("res://game/PlayerBones.gd").find(_gc_skel, "foot_" + side)).origin - Vector3(0, _gc_heel, 0))
	_gc_sole = out


var _gc_deepest := "" # where the deepest sole point of the last _gc_feet was, for the DIAG lines


# Wave-4 cleanup shared by CheckWolves and CheckRats.
func _w4_reset(scene) -> void:
	for act in ["move_forward", "move_back", "move_left", "move_right", "move_run", "move_jump", "act_interact", "act_pickup"]:
		Input.action_release(act)
	var b = scene.bike
	if b != null and b.riding_or_mounting():
		b.dismount(true)
	if scene.races != null and scene.races.racing():
		scene.races.cancel("Đã hủy cuộc đua.")
	scene.races.autopilot = false
	if b != null:
		b.input_override = {}
	scene.movement_locked = false
	scene.flying = false


# Arched-footbridge samples, written by CheckWorld's _bm_arch_tick.
var _bm_arch := {}
