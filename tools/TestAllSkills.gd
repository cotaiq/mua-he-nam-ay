extends SceneTree
# tools/TestAllSkills.gd — plays every skill the way a player does (the real
# key actions through Input), on the player's own save read in read-only
# (the run is --fresh, so the game itself never loads or writes it), and
# checks that each one really fired: its cooldown started, chi/stamina was
# spent, or its own state flipped. Prints one SKILL line per check and a
# summary; exit code 1 when one fails.
#   godot --path D:/game --position -4000,-4000 --script res://tools/TestAllSkills.gd -- --fresh [--no-save] [--shots]
# --no-save: test on a fresh profile with every rank forced to 3 instead.
# --shots: a PNG per skill in artifacts/skills/test_<id>.png.

const SaveGame = preload("res://game/SaveGame.gd")

var _main: Node
var _fails: Array = []
var _passes := 0
var _shots := false
var _home := Vector3.ZERO


func _init() -> void:
	var use_save := not ("--no-save" in OS.get_cmdline_user_args())
	_shots = "--shots" in OS.get_cmdline_user_args()
	_main = load("res://Main.tscn").instantiate()
	root.add_child(_main)
	for i in 150:
		await process_frame
	if use_save:
		var data: Dictionary = SaveGame.read() # read only: nothing here ever writes it
		if data.is_empty():
			print("SKILL save: no save found, forcing ranks instead")
			use_save = false
		else:
			SaveGame.apply(_main, data)
			_main._core_day_check()
	if not use_save:
		for id in _main.skills.DEFS:
			_main.skills.ranks[id] = 3
		_main.skills.scrolls["shield"] = true
	for i in 60:
		await process_frame
	_main.combat.invulnerable_until = 1e9
	_home = _main.player.global_position
	if "--fan-only" in OS.get_cmdline_user_args():
		await _run_fan()
	else:
		await _ranks()
		await _run_all()
	print("SKILLS PASSED: %d, FAILED: %d %s" % [_passes, _fails.size(), str(_fails)])
	quit(1 if not _fails.is_empty() else 0)


func _check(ok: bool, id: String, what: String) -> void:
	if ok:
		_passes += 1
	else:
		_fails.append(id)
	print("SKILL %s %s: %s" % ["OK  " if ok else "FAIL", id, what])


func _ranks() -> void:
	var low: Array = []
	for id in _main.skills.DEFS:
		if _main.skills.rank(id) < 3:
			low.append("%s=%d" % [id, _main.skills.rank(id)])
	_check(low.is_empty(), "ranks", "every skill at rank 3" if low.is_empty() else "below 3: " + str(low))
	_check("shield" in _main.skills.scrolls, "shield_scroll", "the bamboo shield's scroll is owned")
	var ps = _main.player_skills
	_check(ps.dinh_than_unlocked(), "dinh_than_unlock", "Định thân pháp is unlocked")
	_check(absf(_main.skills.v("iron", "cut") - 0.2) < 0.001, "iron", "Thiết bì cuts 20%% of every hit (%.2f)" % _main.skills.v("iron", "cut"))


func _wait(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		# Skills tick in physics time. Under heavy render load wall/render time
		# can advance faster than physics; don't release a test key too early.
		await physics_frame
		t += _main.get_physics_process_delta_time()


func _press(action: String, seconds: float) -> void:
	Input.action_press(action)
	await _wait(seconds)
	Input.action_release(action)
	await process_frame


# Fresh vitals, no cooldowns, on the ground where the run started.
func _reset() -> void:
	for a in ["act_attack", "act_kame", "act_dive", "move_jump", "act_fly", "act_meditate"]:
		Input.action_release(a)
	if _main.flying:
		_main.flying = false
	_main.player.global_position = _home
	_main.player.velocity = Vector3.ZERO
	await _wait(0.5)
	var settle := 0.0
	while not _main.player.is_on_floor() and settle < 3.0:
		await physics_frame
		settle += _main.get_physics_process_delta_time()
	_main.stats.chi = _main.stats.max_chi()
	_main.stats.stamina = _main.stats.max_stamina()
	_main.stats.hp = _main.stats.max_hp()
	_main.skills.cooldowns.clear()
	print("SKILL RESET floor=%s locked=%s flying=%s pos=%s" % [_main.player.is_on_floor(), _main.movement_locked, _main.flying, _main.player.global_position])
	await process_frame


func _cool(id: String) -> float:
	return float(_main.skills.cooldown_left(id))


func _shot(id: String) -> void:
	if not _shots:
		return
	var p: Vector3 = _main.player.global_position
	var h: float = _main.heading_angle
	var f := Vector3(sin(h), 0.0, cos(h))
	var r := f.cross(Vector3.UP)
	Engine.time_scale = 0.001
	_main.free_cam = {"pos": p - f * 1.0 + r * 3.4 + Vector3(0, 1.4, 0), "look": p + f * 1.5 + Vector3(0, 0.8, 0)}
	for k in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/skills/test_%s.png" % id))
	Engine.time_scale = 1.0
	_main.free_cam = {}


func _run_all() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/skills"))
	var ps = _main.player_skills
	var sk = _main.skills
	# --- Võ gậy
	await _reset()
	_main.equip("gay", false)
	var st0: float = _main.stats.stamina
	await _press("act_attack", 0.08)
	_check(_main.stats.stamina < st0 or ps.anim_override() != "", "combo", "Q swings the stick (stamina %.0f -> %.0f)" % [st0, _main.stats.stamina])
	await _reset()
	await _press("act_attack", 0.6)
	_check(_cool("spin") > 0.0, "spin", "holding Q spins (cooldown %.1f s)" % _cool("spin"))
	await _shot("spin")
	await _reset()
	Input.action_press("act_dive")
	await process_frame
	await process_frame
	Input.action_release("act_dive")
	await _press("act_attack", 0.05)
	_check(_cool("launch") > 0.0, "launch", "Q while dashing launches (cooldown %.1f s)" % _cool("launch"))
	await _reset()
	await _press("act_parry", 0.05)
	_check(_cool("parry") > 0.0 or ps.anim_override() == "Sword_Idle", "parry", "R raises the guard")
	# --- Nội công
	await _reset()
	await _press("act_kame", 0.05)
	await _wait(0.1)
	_check(_cool("chi_ball") > 0.0, "chi_ball", "a tap of K fires the chi ball (cooldown %.1f s)" % _cool("chi_ball"))
	await _reset()
	Input.action_press("act_kame")
	await _wait(1.9)
	var charged: bool = _main.kame_charge > 0.9 and is_instance_valid(_main._kame_vfx)
	Input.action_release("act_kame")
	await _wait(0.3)
	_check(charged and _main.kame_pose_left > 0.0 and _cool("kame") > 0.0, "kame", "hold K gathers the ki in the hands, release fires (pose %.1f s, cooldown %.1f s)" % [_main.kame_pose_left, _cool("kame")])
	await _shot("kame")
	await _wait(3.0)
	await _reset()
	_main.stats.chi = 10.0
	Input.action_press("act_meditate")
	await _wait(1.2)
	var med: bool = ps.meditating
	Input.action_release("act_meditate")
	_check(med and _main.stats.chi > 10.0, "meditate", "holding H meditates and refills chi (%.0f)" % _main.stats.chi)
	for spec in [["shield", "act_shield", 0.6], ["quake", "act_quake", 0.8], ["whirlwind", "act_whirlwind", 1.0], ["water_bridge", "act_water", 0.4], ["heal_aura", "act_heal", 1.0], ["fireflies", "act_fireflies", 1.5]]:
		await _reset()
		var chi0: float = _main.stats.chi
		await _press(spec[1], 0.05)
		await _wait(float(spec[2]))
		_check(_cool(spec[0]) > 0.0 and _main.stats.chi < chi0 + 0.1, spec[0], "%s fires (cooldown %.1f s, chi %.0f -> %.0f)" % [spec[1], _cool(spec[0]), chi0, _main.stats.chi])
		await _shot(spec[0])
		await _wait(3.2)
	# Định thân pháp: unlocked, and the key answers (it needs a crook in front to bind)
	await _reset()
	var msg = ps.try_dinh_than()
	_check(ps.dinh_than_unlocked() and str(msg) != "", "dinh_than", "Y answers: \"%s\"" % str(msg))
	# --- Thân pháp
	await _reset()
	await _press("act_dive", 0.05)
	_check(_cool("dash") > 0.0, "dash", "C dashes (cooldown %.1f s)" % _cool("dash"))
	await _reset()
	await _press("act_kick", 0.05)
	await _wait(0.6)
	_check(_cool("kick") > 0.0, "kick", "Z flying kick (cooldown %.1f s)" % _cool("kick"))
	await _reset()
	await _press("move_jump", 0.05)
	await _wait(0.25)
	await _press("move_jump", 0.05)
	_check(ps.double_jumped, "double_jump", "Space twice jumps again in the air")
	await _wait(1.5)
	await _reset()
	await _press("act_star_leap", 0.05)
	await _wait(0.6)
	var leap_up: bool = ps.leaping()
	await _wait(1.6)
	_check(_cool("star_leap") > 0.0 and leap_up, "star_leap", "J leaps and lands (cooldown %.1f s)" % _cool("star_leap"))
	await _reset()
	await _press("act_fly", 0.05)
	await _wait(0.3)
	var flew: bool = _main.flying
	Input.action_press("move_jump") # climb a little before the dive
	await _wait(1.2)
	Input.action_release("move_jump")
	_main.stats.stamina = _main.stats.max_stamina()
	await _press("act_dive", 0.05)
	await _wait(1.5)
	_check(flew, "flight", "V takes off")
	_check(_cool("dive") > 0.0, "dive", "C while flying dives (cooldown %.1f s)" % _cool("dive"))
	await _reset()
	await _run_fan()


func _run_fan() -> void:
	var ps = _main.player_skills
	await _reset()
	# --- Quạt Ba Tiêu (the technique item)
	var has_fan: bool = _main.inventory.count("quat_ba_tieu") > 0 if _main.inventory.has_method("count") else false
	if not has_fan and _main.service != null:
		await _main.service.request("technique_items", {})
		has_fan = _main.inventory.count("quat_ba_tieu") > 0 if _main.inventory.has_method("count") else false
	if not has_fan and int(_main.core.get_at("profile/mailbox/quat_ba_tieu", 0)) > 0:
		# Read-only save fixture: give its full bag one temporary test slot to
		# claim the already-earned fan. --fresh prevents any real-save writes.
		_main.inventory.max_slots += 1
		await _main.service.request("mailbox_claim")
		has_fan = _main.inventory.has("quat_ba_tieu")
	_check(has_fan, "fan_item", "Quạt Ba Tiêu is in the bag")
	if has_fan:
		_main.equip("quat_ba_tieu", false)
		var n: int = ps.fan_swing()
		_check(_main.equipped == "quat_ba_tieu" and n >= 0, "fan", "Q with the fan blows a gust (lifted %d)" % n)
		await _shot("fan")
		_main.equip("gay", false)
