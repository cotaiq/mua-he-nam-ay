extends Node
# game/life/Fishing.gd — fishing gameplay (wave 3b Task 3, spec B1).
#
# F with the rod equipped near water casts (OverhandThrow, then a looping
# Rod_Hold). The line is a 12-segment verlet rope pinned between the rod's
# "Tip" marker and a bobber that flies on an arc to a water point 4–7 m ahead
# and floats on the water mesh's surface. A real pond fish from game.fishes
# within 10 m swims up to the bobber; after FishingRules.bite_delay() come two
# nibbles and a plunge. F within HOOK_WINDOW hooks it and starts a
# FishingRules.FightSim: holding F reels (the rod bends, the line tightens),
# FishingHUD shows the tension bar and distance. Moving, E, pausing or
# fainting cancel cleanly.
#
# Motion order: SceneRebuilder._physics_process() runs before this child's,
# so the pond-fish loop in _update_life() has already written each fish's
# natural position when _physics_process() below overrides the one we steer.

const FishingRules = preload("res://game/life/activities/FishingRules.gd")
const Items = preload("res://game/life/shops/Items.gd")
const AlbumActions = preload("res://game/core/actions/AlbumActions.gd")

enum State { IDLE, THROW, FLIGHT, WAIT, BITE, FIGHT, RESULT }

const CAST_MIN := 4.0
const CAST_MAX := 7.0
const NEAR_WATER := 2.5
const FISH_RANGE := 10.0
const SEGMENTS := 12
const THROW_TIME := 0.95 # OverhandThrow is played for this long
const RELEASE_AT := 0.42 # the bobber leaves the rod tip this far into the throw
const FLIGHT_TIME := 0.8
const NIBBLE_GAP := 0.8 # nibble, nibble, plunge
const RESULT_TIME := 2.6 # the caught fish stays in the hand this long
const RETRIEVE_TIME := 0.45
const REAPPEAR_TIME := 25.0 # a landed pond fish is "restocked" after this
const BAIT := "moi_giun"

var game
var hud # FishingHUD
var state: int = State.IDLE
var rng := RandomNumberGenerator.new()
var t := 0.0 # seconds in the current state
var clock := 0.0

# test/capture hooks (Task 6): -1 = read the F key, 0/1 = forced release/reel;
# auto_reel runs a simple keep-the-tension-mid policy instead.
var reel_override := -1
var auto_reel := false
var reeling := false

var target := Vector3.ZERO # where the bobber lands (on the water surface)
var bank := Vector3.ZERO # water's edge in front of the player: a hooked fish is reeled here
var launch := Vector3.ZERO
var spot := ""
var species := ""
var weight := 0.0
var bite_at := 0.0
var sim = null # FishingRules.FightSim
var fight_dist0 := 1.0
var result_kind := "" # "landed" | "retrieve" | "snapped"

var fish: Node3D = null # the pond fish steered to the bobber
var fish_pos := Vector3.ZERO
var fish_yaw := 0.0
var _releasing: Array = [] # [{fish, pos, yaw, t}] blending back to their pond loop
var _hidden: Array = [] # [{fish, t}] landed fish waiting to reappear
var _head_offsets := {}

var bobber: Node3D
var bobber_pos := Vector3.ZERO
var bobber_tilt := Vector2.ZERO
var line_node: MeshInstance3D
var line_mesh: ImmediateMesh
var points := PackedVector3Array()
var prev_points := PackedVector3Array()
var rope_length := 0.3
var free_end := false # the line snapped: its end is loose
var rings: Array = [] # [{node, t}]
var shown_fish: Node3D = null
var bend := 0.0
var _bend_sign := 0.0
var _rod_joints: Array = []
var _rod: Node3D = null
var _rod_rest := Transform3D() # the rod's hand-local transform when not fishing
var _rod_aimed := false
var _skel: Skeleton3D = null # the player's, whose skeleton_updated drives the rod and line visuals
var _visual_delta := 0.0 # process time not yet stepped by _update_visuals()

var _spots: Array = [] # [kind, x, z, r, rx, rz]
var _water_cells := {} # Vector2i -> Array of [a, b, c] world triangles
var _water_built := false
const CELL := 4.0


func setup(scene) -> void:
	game = scene
	name = "Fishing"
	rng.randomize()
	for data in game.scene_data.get("collision", []):
		var kind := str(data.get("kind", ""))
		if kind == "water" or kind == "canal":
			_spots.append([kind, float(data.get("x", 0.0)), float(data.get("z", 0.0)), float(data.get("r", -1.0)) if data.has("r") else -1.0, float(data.get("rx", 1.0)), float(data.get("rz", 1.0))])
	_build_visuals()
	var game_hud = game.get_node_or_null("HUD")
	hud = preload("res://game/life/activities/FishingHUD.gd").new()
	if game_hud != null and "root" in game_hud and game_hud.root != null:
		game_hud.root.add_child(hud)
		hud.setup(game_hud)
	else:
		add_child(hud)
		hud.setup(null)
	if game.combat != null and game.combat.has_signal("fainted"):
		game.combat.fainted.connect(func(): cancel())


# --- public API -------------------------------------------------------------

func active() -> bool:
	return state != State.IDLE and state != State.RESULT


func is_fighting() -> bool:
	return state == State.FIGHT


# F with the rod equipped. Returns true when fishing consumed the key press
# (so SceneRebuilder._pickup() stops there), false to let F fall through to
# fruit/books when there's no water in reach.
func press() -> bool:
	match state:
		State.IDLE:
			if not near_water(game.player.position):
				return false
			start_cast()
			return true
		State.WAIT:
			_retrieve("Thu cần.")
			return true
		State.BITE:
			hook()
			return true
		State.RESULT:
			if result_kind == "landed":
				return true
			return false
	return true # throw/flight/fight: F is the reel, nothing else to do


# Starts a cast toward water ahead of the player. True if the throw began.
func start_cast() -> bool:
	if state != State.IDLE or game.player == null:
		return false
	if game.equipped != "can_cau":
		return false
	if game.inventory == null or not game.inventory.has(BAIT):
		game._toast("Cần mồi giun (mua ở Tạp hóa Cô Lan)")
		return false
	var found := _find_target(game.player.global_position, game.heading_angle)
	if found.is_empty():
		game._toast("Xa nước quá — đứng sát mép nước rồi quăng.")
		return false
	_finish_result()
	target = found.point
	bank = found.bank
	spot = FishingRules.spot_type(Vector2(target.x, target.z), game)
	var to: Vector3 = target - game.player.global_position
	game.heading_angle = atan2(to.x, to.z)
	if game.player_skills != null:
		game.player_skills.play_clip("OverhandThrow", THROW_TIME)
	if game.audio != null:
		game.audio.play_sfx("fishing_cast", game.player.global_position)
	_set_state(State.THROW)
	return true


# Test hook (Task 6): the fish bites right now — the plunge, skipping the
# wait and the nibbles. Works mid-throw too (the bobber lands first).
func force_bite() -> bool:
	if state == State.THROW or state == State.FLIGHT:
		_land()
	if state != State.WAIT:
		return false
	_plunge()
	return true


# F during the plunge (or the test hook). Late (or no bite) returns false.
func hook() -> bool:
	if state != State.BITE:
		return false
	if t > FishingRules.HOOK_WINDOW:
		_late()
		return false
	sim = FishingRules.FightSim.new(weight, rng)
	if game.audio != null:
		game.audio.play_loop("fishing_reel", "fishing_reel", game.player)
	fight_dist0 = maxf(0.1, sim.distance)
	_bend_sign = 0.0
	_ring(bobber_pos, 1.4)
	_set_state(State.FIGHT)
	return true


# Cancel everything (move, E, faint, tool change). Before a bite the bait is
# kept; once a fish has bitten (BITE or FIGHT) the bait is spent, so bailing
# out of a losing fight costs the same as the fish snapping the line (spec B1).
func cancel(message := "") -> void:
	var was := state
	var bait_spent := was == State.BITE or was == State.FIGHT
	if bait_spent:
		_consume_bait()
	if game.audio != null:
		game.audio.stop_loop("fishing_reel")
	_release_fish()
	_hide_line()
	_finish_result()
	sim = null
	reeling = false
	bend = 0.0
	_apply_bend()
	_restore_rod()
	if hud != null:
		hud.hide_fight()
	state = State.IDLE
	t = 0.0
	if message != "" and was != State.IDLE:
		game._toast(message + (" Mất mồi." if bait_spent else ""))


# The prompt line for SceneRebuilder._prompt(), "" when fishing has nothing to say.
func prompt() -> String:
	match state:
		State.THROW, State.FLIGHT:
			return "Quăng câu…"
		State.WAIT:
			return "Chờ phao chìm · F thu cần · E thôi câu"
		State.BITE:
			return "Phao chìm! F · Giật cần"
		State.FIGHT:
			return "Giữ F để kéo · thả F khi dây căng"
	if game.player != null and near_water(game.player.position):
		if game.equipped == "can_cau":
			if game.inventory.count("moi_giun") <= 0:
				return "Cần mồi giun để câu (mua ở Tạp hóa Cô Lan)"
			return "F · Quăng câu"
		if game.inventory.count("can_cau") > 0:
			return "Bấm 1 để cầm cần câu"
	return ""


# Player clip while fishing (SceneRebuilder._player_anim()); "" = not fishing.
func pose_anim() -> String:
	if state == State.IDLE:
		return ""
	var info: Dictionary = game.player_rig.get("realism", {})
	var anim: AnimationPlayer = info.get("anim")
	if anim != null and anim.has_animation("Rod_Hold"):
		return "Rod_Hold"
	return "Idle"


func near_water(pos: Vector3) -> bool:
	var p := Vector2(pos.x, pos.z)
	if p.distance_to(FishingRules.FALLS_BASE) <= FishingRules.FALLS_RADIUS + NEAR_WATER:
		return true
	for s in _spots:
		var dx: float = absf(p.x - float(s[1]))
		var dz: float = absf(p.y - float(s[2]))
		if float(s[3]) > 0.0:
			if Vector2(dx, dz).length() - float(s[3]) <= NEAR_WATER:
				return true
		elif dx <= float(s[4]) + NEAR_WATER and dz <= float(s[5]) + NEAR_WATER:
			return true
	return false


# Water surface height at (x, z) from the water meshes (the realism water
# shader surfaces), or the ground + 0.02 where no water mesh covers it.
func surface_y(x: float, z: float) -> float:
	var w := water_height(x, z)
	if not is_nan(w):
		return w
	return game._ground_height(x, z) + 0.02


func water_height(x: float, z: float) -> float:
	if not _water_built:
		_build_water_cache()
	var cell := Vector2i(floori(x / CELL), floori(z / CELL))
	var best := NAN
	for tri in _water_cells.get(cell, []):
		var h := _tri_height(tri, x, z)
		if not is_nan(h) and (is_nan(best) or h > best):
			best = h
	return best


# Capture/verify helper: stands the player on the bank of the water around
# `centre` (world x/z), coming from `from_dir`, facing the water. Returns the
# stand position.
func stand_at_water(centre: Vector2, from_dir: Vector2) -> Vector3:
	var dir := from_dir.normalized()
	var edge := centre
	for i in 200:
		var p := centre + dir * (0.25 * float(i))
		if FishingRules.spot_type(p, game) == "":
			edge = p
			break
	var stand := edge + dir * 0.7
	var y: float = game._ground_height(stand.x, stand.y)
	game.player.position = Vector3(stand.x, y + 0.05, stand.y)
	game.player.velocity = Vector3.ZERO
	if game.has_method("notify_teleport"):
		game.notify_teleport()
	game.heading_angle = atan2(-dir.x, -dir.y)
	if game.player_visual != null:
		game.player_visual.rotation = Vector3(0.0, game.heading_angle, 0.0)
	return game.player.position


# --- frame loop ---------------------------------------------------------------

# Pause (bag, shop, chest, menu) no longer cancels: this node is pausable, so
# the cast simply freezes and resumes where it was. Anything changed while
# paused (a tool swap in the bag) cancels via _should_cancel() on resume.


func _physics_process(delta: float) -> void:
	clock += delta
	_update_hidden(delta)
	_update_releasing(delta)
	if state == State.IDLE:
		return
	t += delta
	if active() and _should_cancel():
		cancel("Thôi câu.")
		return
	if state == State.RESULT and game.equipped != "can_cau":
		_end_result() # tool switched: drop the shown fish / trailing line now
		return
	match state:
		State.THROW:
			if t >= RELEASE_AT:
				_launch()
		State.FLIGHT:
			var u := clampf(t / FLIGHT_TIME, 0.0, 1.0)
			var apex := 1.3 + launch.distance_to(target) * 0.12
			bobber_pos = launch.lerp(target, u) + Vector3.UP * (4.0 * apex * u * (1.0 - u))
			rope_length = maxf(rope_length, _tip().distance_to(bobber_pos) * 1.04)
			if u >= 1.0:
				_land()
		State.WAIT:
			_update_wait(delta)
		State.BITE:
			bobber_pos = target + Vector3(0.0, -0.13 * clampf(t / 0.15, 0.0, 1.0), 0.0)
			_steer_fish(target + (fish_pos - target).normalized() * 0.1 - Vector3(0, 0.14, 0), 1.2, delta, target)
			if t > FishingRules.HOOK_WINDOW:
				_late()
		State.FIGHT:
			_update_fight(delta)
		State.RESULT:
			_update_result(delta)


func _process(delta: float) -> void:
	for r in rings.duplicate():
		r.t += delta
		var node: MeshInstance3D = r.node
		var k: float = r.t / r.life
		if k >= 1.0:
			node.queue_free()
			rings.erase(r)
			continue
		node.scale = Vector3.ONE * lerpf(1.0, r.size, 1.0 - pow(1.0 - k, 2.0))
		(node.material_override as StandardMaterial3D).albedo_color.a = 0.4 * (1.0 - k)
	# The rod, the line's root and the fish in hand follow hand_r / hand_l,
	# which only take this frame's pose when the player's skeleton updates:
	# Skeleton3D applies the animation and its modifiers (FootIK, BowAim,
	# BikePose) in a deferred NOTIFICATION_UPDATE_SKELETON *after* every
	# _process(), and the BoneAttachment3D moves on its skeleton_updated
	# signal. Sampled here, _tip() is last frame's hand, so a moving rod left
	# the line hanging up to ~0.9 m off its tip. So they are updated from
	# that same signal (connected after the attachment, so it runs after it).
	_visual_delta += delta
	if not _hook_skeleton():
		_update_visuals() # no player skeleton: nothing moves the hand later


func _hook_skeleton() -> bool:
	if _skel != null and is_instance_valid(_skel):
		return true
	_skel = null
	var info: Dictionary = game.player_rig.get("realism", {}) if game != null else {}
	var model: Node = info.get("model")
	if model == null:
		return false
	var skels := model.find_children("", "Skeleton3D", true, false)
	if skels.is_empty():
		return false
	_skel = skels[0]
	_skel.skeleton_updated.connect(_update_visuals)
	return true


func _update_visuals() -> void:
	var delta := _visual_delta
	if delta <= 0.0:
		return # a second skeleton update in one frame: nothing new to step
	_visual_delta = 0.0
	if shown_fish != null and is_instance_valid(shown_fish):
		_place_shown_fish()
	if state == State.RESULT and result_kind == "landed":
		_aim_rod(delta)
	if state == State.IDLE or (state == State.RESULT and result_kind == "landed"):
		return
	if state == State.THROW:
		return
	_aim_rod(delta)
	_apply_bend()
	_update_bobber_visual()
	_update_rope(delta)


func _should_cancel() -> bool:
	if game.player == null or game.equipped != "can_cau":
		return true
	if game.stats != null and game.stats.dead:
		return true
	if game.movement_locked or game.flying or not game.climbing.is_empty() or not game.activity.is_empty():
		return true
	if game.kame_charge > 0.0 or game.kame_beam_left > 0.0 or game.roll_left > 0.0:
		return true
	var move := Vector2(preload("res://game/MovementInput.gd").axis("move_left", "move_right"), preload("res://game/MovementInput.gd").axis("move_back", "move_forward"))
	if move.length() > 0.2 or Input.is_action_just_pressed("move_jump"):
		return true
	return false


func _set_state(s: int) -> void:
	state = s
	t = 0.0


# --- states --------------------------------------------------------------------

func _launch() -> void:
	launch = _tip()
	bobber_pos = launch
	free_end = false
	rope_length = 0.3
	points.resize(SEGMENTS + 1)
	prev_points.resize(SEGMENTS + 1)
	for i in SEGMENTS + 1:
		points[i] = launch
		prev_points[i] = launch
	bobber.visible = true
	line_node.visible = true
	_set_state(State.FLIGHT)


func _land() -> void:
	if state == State.THROW:
		_launch()
	bobber_pos = target
	rope_length = _tip().distance_to(target) * 1.012
	_ring(target, 3.0)
	bite_at = FishingRules.bite_delay(rng)
	species = FishingRules.pick_species(spot, game.minute, rng)
	if species == "":
		species = "ca_ro"
	weight = FishingRules.roll_weight(species, rng)
	fish = _pick_fish()
	if fish != null:
		fish_pos = fish.position
		fish_yaw = fish.rotation.y
		for r in _releasing.duplicate():
			if r.fish == fish:
				_releasing.erase(r)
	_set_state(State.WAIT)


func _update_wait(delta: float) -> void:
	# bob, then nibble (two quick dips), then the plunge
	var dip := 0.0
	var since := t - bite_at
	for k in 2:
		var s := since - NIBBLE_GAP * float(k)
		if s > 0.0 and s < 0.35:
			dip += sin(s / 0.35 * PI) * 0.045
	bobber_pos = target + Vector3(0.0, sin(clock * 2.3) * 0.008 - dip, 0.0)
	bobber_tilt = Vector2(sin(clock * 1.7) * 0.08, cos(clock * 1.3) * 0.06) + Vector2(dip * 3.0, 0.0)
	rope_length = _tip().distance_to(target) * 1.012
	if fish != null:
		var approach := (fish_pos - target)
		approach.y = 0.0
		var side := approach.normalized() if approach.length() > 0.05 else Vector3(1, 0, 0)
		var goal := target + side * (0.35 if since < 0.0 else 0.12) + Vector3(0.0, -0.14, 0.0)
		goal.y = surface_y(target.x, target.z) - 0.14
		var dist := Vector2(fish_pos.x - goal.x, fish_pos.z - goal.z).length()
		var time_left := maxf(0.6, bite_at - t)
		var speed := clampf(dist / time_left * 1.3, 0.35, 2.2)
		if since > 0.0:
			speed = 0.9
			# nudge in at each nibble
			goal = target + side * (0.12 - dip * 1.5) + Vector3(0.0, -0.14, 0.0)
		_steer_fish(goal, speed, delta, target)
	if since >= NIBBLE_GAP * 2.0:
		_plunge()


func _plunge() -> void:
	_ring(target, 2.2)
	_ring(target, 3.4)
	_set_state(State.BITE)


func _late() -> void:
	game._toast("Cá ăn mất mồi rồi!")
	_consume_bait()
	_release_fish()
	_retrieve("")


func _update_fight(delta: float) -> void:
	if auto_reel:
		# scripted policy: reel while the line is slack, ease off near the top
		if sim.tension < 45.0:
			reeling = true
		elif sim.tension > 62.0:
			reeling = false
	elif reel_override >= 0:
		reeling = reel_override == 1
	else:
		reeling = Input.is_action_pressed("act_pickup")
	sim.step(delta, reeling)
	var frac := clampf(sim.distance / fight_dist0, 0.0, 1.0)
	var along := bank.lerp(target, frac)
	var across := (target - bank)
	across.y = 0.0
	var side := across.normalized().cross(Vector3.UP)
	var dart := sin(clock * 1.9) * 0.9 + sin(clock * 4.7) * 0.25
	var end := along + side * dart * (0.3 + 0.7 * frac)
	end.y = surface_y(end.x, end.z) - 0.04 + sin(clock * 9.0) * 0.015
	bobber_pos = end
	bobber_tilt = Vector2(0.5 + sin(clock * 7.0) * 0.2, cos(clock * 5.0) * 0.2)
	var slack := lerpf(0.12, 0.0, clampf(sim.tension / 70.0, 0.0, 1.0))
	rope_length = _tip().distance_to(bobber_pos) * (1.0 + slack)
	bend = 0.1 + 0.5 * sim.tension / 100.0 + (0.12 if reeling else 0.0)
	if fish != null:
		var goal := end + (end - bank).normalized() * 0.18 + Vector3(0.0, -0.1, 0.0)
		_steer_fish(goal, 6.0, delta, end + side * dart * 0.5 + (end - bank).normalized())
	if int(clock * 2.2) != int((clock - delta) * 2.2):
		_ring(end, 1.6 + frac)
	if hud != null:
		hud.show_fight(sim.tension, sim.distance, reeling)
	if sim.snapped:
		game._toast("Đứt dây!")
		if game.audio != null:
			game.audio.stop_loop("fishing_reel")
		_consume_bait()
		_release_fish()
		free_end = true
		if hud != null:
			hud.hide_fight()
		result_kind = "snapped"
		bobber.visible = false
		_set_state(State.RESULT)
	elif sim.landed:
		_land_fish()


func _land_fish() -> void:
	if game.audio != null:
		game.audio.stop_loop("fishing_reel")
		game.audio.play_sfx("fish_splash", bank)
	_consume_bait()
	if hud != null:
		hud.hide_fight()
	var name_vi := Items.name_of(species)
	var added: int = game.give_item(species, 1, false)
	if added <= 0:
		game._toast("Túi đầy! Thả cá về ao.")
		_release_fish()
		_retrieve("")
		return
	# W1.13: the fish is really in the bag — note it in the album (one door).
	AlbumActions.note(game, "ca", species, _place_name(spot))
	# W1.14: the catch is a diary line (spec §3.2 caught_fish).
	var dsvc = game.get("service")
	if dsvc != null:
		dsvc.request("diary_note", {"key": "caught_fish", "args": {"n": 1, "fish": species, "kg": weight}})
	game.award_xp(FishingRules.xp_for(species), "Câu được %s %.1f kg!" % [name_vi, weight])
	_show_fish_in_hand()
	if fish != null:
		fish.visible = false
		_hidden.append({"fish": fish, "t": 0.0})
		fish = null
	_ring(bank, 2.0)
	_hide_line()
	bend = 0.0
	_apply_bend()
	result_kind = "landed"
	_set_state(State.RESULT)


# W1.13: the spot id as the album's "place" (R1-ALBUM-DIARY-SPEC §2.2-1).
func _place_name(spot_id: String) -> String:
	match spot_id:
		"pond":
			return "ao làng"
		"canal":
			return "kênh"
		"falls":
			return "chân thác"
	return ""


func _retrieve(message: String) -> void:
	if message != "":
		game._toast(message)
	if game.audio != null:
		game.audio.stop_loop("fishing_reel")
	_release_fish()
	if hud != null:
		hud.hide_fight()
	launch = bobber_pos
	result_kind = "retrieve"
	_set_state(State.RESULT)


func _update_result(_delta: float) -> void:
	match result_kind:
		"retrieve":
			var u := clampf(t / RETRIEVE_TIME, 0.0, 1.0)
			bobber_pos = launch.lerp(_tip(), u) + Vector3.UP * sin(u * PI) * 0.6
			rope_length = maxf(0.05, _tip().distance_to(bobber_pos) * 1.02)
			bend = lerpf(bend, 0.0, 0.2)
			if u >= 1.0:
				_end_result()
		"snapped":
			bend = lerpf(bend, 0.0, 0.25)
			if t > 0.9:
				_end_result()
		"landed":
			if t > RESULT_TIME:
				_end_result()
		_:
			_end_result()


func _end_result() -> void:
	_hide_line()
	_finish_result()
	bend = 0.0
	_apply_bend()
	_restore_rod()
	state = State.IDLE
	t = 0.0


func _finish_result() -> void:
	if shown_fish != null and is_instance_valid(shown_fish):
		shown_fish.queue_free()
	shown_fish = null
	result_kind = ""


func _consume_bait() -> void:
	if game.inventory != null and game.inventory.has(BAIT):
		game.inventory.remove(BAIT, 1)


# --- the fish ------------------------------------------------------------------

func _pick_fish() -> Node3D:
	var best: Node3D = null
	var best_d := FISH_RANGE
	for f in game.fishes:
		if not is_instance_valid(f) or not f.visible:
			continue
		var busy := false
		for h in _hidden:
			if h.fish == f:
				busy = true
		if busy:
			continue
		var d := Vector2(f.position.x - target.x, f.position.z - target.z).length()
		if d < best_d:
			best_d = d
			best = f
	return best


# Yaw offset so the fish's head (away from its "_Tail" node) points along +Z
# of the heading: world yaw = atan2(dir.x, dir.z) - offset.
func _head_offset(f: Node3D) -> float:
	if _head_offsets.has(f):
		return _head_offsets[f]
	var off := 0.0
	var tail = game.fish_tails.get(f)
	if tail != null and is_instance_valid(tail):
		var local: Vector3 = f.global_transform.affine_inverse() * (tail as Node3D).global_position
		var head := -Vector2(local.x, local.z)
		if head.length() > 0.001:
			off = atan2(head.x, head.y)
	_head_offsets[f] = off
	return off


func _steer_fish(goal: Vector3, speed: float, delta: float, look_at_point: Vector3) -> void:
	if fish == null or not is_instance_valid(fish):
		return
	var to := goal - fish_pos
	var d := to.length()
	if d > 0.001:
		fish_pos += to / d * minf(d, speed * delta)
	var look := look_at_point - fish_pos
	if d > 0.05:
		look = to
	look.y = 0.0
	if look.length() > 0.01:
		var want := atan2(look.x, look.z) - _head_offset(fish)
		fish_yaw = lerp_angle(fish_yaw, want, minf(1.0, delta * 6.0))
	fish.position = fish_pos
	fish.rotation.y = fish_yaw
	var tail = game.fish_tails.get(fish)
	if tail != null and is_instance_valid(tail):
		(tail as Node3D).rotation_degrees.y = sin(clock * (14.0 if state == State.FIGHT else 8.0)) * 30.0


func _release_fish() -> void:
	if fish != null and is_instance_valid(fish):
		_releasing.append({"fish": fish, "pos": fish_pos, "yaw": fish_yaw, "t": 0.0})
	fish = null


func _update_releasing(delta: float) -> void:
	for r in _releasing.duplicate():
		var f: Node3D = r.fish
		if not is_instance_valid(f):
			_releasing.erase(r)
			continue
		r.t += delta
		var u := smoothstep(0.0, 2.0, float(r.t))
		# f.position/rotation were just set by the pond loop: blend from where
		# we let go to there, so the fish swims back instead of teleporting.
		f.position = (r.pos as Vector3).lerp(f.position, u)
		f.rotation.y = lerp_angle(float(r.yaw), f.rotation.y, u)
		if u >= 1.0:
			_releasing.erase(r)


func _update_hidden(delta: float) -> void:
	for h in _hidden.duplicate():
		h.t += delta
		if h.t > REAPPEAR_TIME:
			if is_instance_valid(h.fish):
				(h.fish as Node3D).visible = true
			_hidden.erase(h)


func _show_fish_in_hand() -> void:
	_finish_result()
	var source: Node3D = fish if fish != null else (game.fishes[0] if game.fishes.size() > 0 else null)
	var holder := Node3D.new()
	holder.name = "CaughtFish"
	holder.top_level = true
	add_child(holder)
	var model: Node3D = null
	if source != null:
		for c in source.get_children():
			if str(c.name).begins_with("Realistic"):
				model = c.duplicate()
				break
	if model == null:
		var mi := MeshInstance3D.new()
		var m := CapsuleMesh.new()
		m.radius = 0.04
		m.height = 0.28
		mi.mesh = m
		mi.rotation_degrees = Vector3(0, 0, 90)
		model = mi
	model.transform = Transform3D.IDENTITY
	holder.add_child(model)
	# centre the model on the holder, hang it head-up by its long axis
	var box := _box(model)
	var long_x := box.size.x > box.size.z
	var len := maxf(box.size.x, box.size.z)
	var want_len := lerpf(0.24, 0.55, clampf(weight / 3.0, 0.0, 1.0))
	var k := want_len / maxf(len, 0.001)
	var pivot := Node3D.new()
	holder.add_child(pivot)
	holder.remove_child(model)
	pivot.add_child(model)
	model.position = -box.get_center()
	pivot.scale = Vector3.ONE * k
	pivot.rotation = Vector3(0.0, 0.0, PI * 0.5) if long_x else Vector3(PI * 0.5, 0.0, 0.0)
	pivot.position = Vector3(0.0, -want_len * 0.5, 0.0) # the grip is at the fish's head end
	shown_fish = holder
	_place_shown_fish()


func _box(n: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi in n.find_children("", "MeshInstance3D", true, false) + ([n] if n is MeshInstance3D else []):
		var xf := Transform3D.IDENTITY
		var p: Node = mi
		while p != null and p != n:
			if p is Node3D:
				xf = (p as Node3D).transform * xf
			p = p.get_parent()
		if mi == n:
			xf = Transform3D.IDENTITY
		var b: AABB = xf * (mi as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _place_shown_fish() -> void:
	var at := _left_hand()
	var sway := sin(clock * 5.0) * 0.25 * maxf(0.0, 1.0 - t / RESULT_TIME)
	# held up by the mouth, out in front of the belly where the rod hand isn't:
	# a little forward and to the left of the left hand, so it reads clearly
	var fwd := Vector3(sin(game.heading_angle), 0.0, cos(game.heading_angle))
	var left := Vector3.UP.cross(fwd).normalized()
	var at_fish := at + fwd * 0.07 + left * 0.02
	shown_fish.global_transform = Transform3D(Basis(Vector3.UP, game.heading_angle) * Basis(Vector3.FORWARD, sway), at_fish)


func _left_hand() -> Vector3:
	var info: Dictionary = game.player_rig.get("realism", {})
	var model: Node = info.get("model")
	if model != null:
		var skels := model.find_children("", "Skeleton3D", true, false)
		if not skels.is_empty():
			var sk: Skeleton3D = skels[0]
			var idx := preload("res://game/PlayerBones.gd").find(sk, "hand_l")
			if idx >= 0:
				return sk.global_transform * sk.get_bone_global_pose(idx).origin
	var hand: Node3D = game._player_hand()
	if hand != null:
		return hand.global_position
	return game.player.global_position + Vector3(0.0, 0.9, 0.0)


# --- cast target ------------------------------------------------------------------

# A water point 4–7 m ahead (fanning out up to ±80° from the heading, nearest
# the heading first), plus the water's edge along the way. {} if none.
func _find_target(from: Vector3, heading: float) -> Dictionary:
	var dists := [5.5, 5.0, 6.0, 4.5, 6.5, 4.0, 7.0]
	for deg in [0.0, 15.0, -15.0, 30.0, -30.0, 45.0, -45.0, 60.0, -60.0, 80.0, -80.0]:
		var a: float = heading + deg_to_rad(deg)
		var dir := Vector2(sin(a), cos(a))
		for dd in dists:
			var p := Vector2(from.x, from.z) + dir * float(dd)
			if FishingRules.spot_type(p, game) == "":
				continue
			return {"point": Vector3(p.x, surface_y(p.x, p.y), p.y), "bank": _edge(Vector2(from.x, from.z), dir, float(dd))}
	return {}


func _edge(from: Vector2, dir: Vector2, dist: float) -> Vector3:
	var d := 0.4
	while d < dist:
		var p := from + dir * d
		if FishingRules.spot_type(p, game) != "":
			var e := from + dir * (d + 0.3)
			return Vector3(e.x, surface_y(e.x, e.y), e.y)
		d += 0.2
	var e2 := from + dir * dist
	return Vector3(e2.x, surface_y(e2.x, e2.y), e2.y)


# --- visuals -------------------------------------------------------------------

func _build_visuals() -> void:
	line_mesh = ImmediateMesh.new()
	line_node = MeshInstance3D.new()
	line_node.name = "FishingLine"
	line_node.mesh = line_mesh
	line_node.top_level = true
	line_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# opaque: a transparent line sorted behind the (transparent, refracting)
	# water and vanished where it lay on the surface
	lm.albedo_color = Color(0.86, 0.88, 0.86)
	lm.cull_mode = BaseMaterial3D.CULL_DISABLED
	line_node.material_override = lm
	line_node.visible = false
	add_child(line_node)

	bobber = Node3D.new()
	bobber.name = "Bobber"
	bobber.top_level = true
	bobber.visible = false
	add_child(bobber)
	var body := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.028
	bm.height = 0.075
	bm.radial_segments = 12
	bm.rings = 6
	body.mesh = bm
	body.position = Vector3(0.0, -0.004, 0.0)
	body.material_override = _mat(Color(0.93, 0.9, 0.82), 0.5)
	bobber.add_child(body)
	var cap := MeshInstance3D.new()
	var cm := SphereMesh.new()
	cm.radius = 0.029
	cm.height = 0.04
	cm.is_hemisphere = true
	cm.radial_segments = 12
	cm.rings = 4
	cap.mesh = cm
	cap.position = Vector3(0.0, 0.012, 0.0)
	cap.material_override = _mat(Color(0.78, 0.13, 0.1), 0.45)
	bobber.add_child(cap)
	var stem := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.0035
	sm.bottom_radius = 0.005
	sm.height = 0.11
	sm.radial_segments = 6
	stem.mesh = sm
	stem.position = Vector3(0.0, 0.085, 0.0)
	stem.material_override = _mat(Color(0.95, 0.35, 0.12), 0.5)
	bobber.add_child(stem)
	bobber.scale = Vector3.ONE * 1.5


func _mat(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _ring(at: Vector3, size: float) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.064
	tm.outer_radius = 0.07
	tm.rings = 24
	tm.ring_segments = 4
	mi.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.92, 0.96, 0.95, 0.4)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.top_level = true
	add_child(mi)
	mi.global_position = Vector3(at.x, surface_y(at.x, at.z) + 0.004, at.z)
	mi.scale = Vector3(1.0, 0.25, 1.0)
	rings.append({"node": mi, "t": 0.0, "life": 1.1, "size": size * 3.0})


func _hide_line() -> void:
	if line_node != null:
		line_node.visible = false
	if bobber != null:
		bobber.visible = false
	free_end = false


func _tip() -> Vector3:
	var rod := _rod_node()
	if rod != null:
		var tip := rod.find_child("Tip", true, false) as Node3D
		if tip != null:
			return tip.global_position
	var hand: Node3D = game._player_hand()
	if hand != null:
		return hand.global_position
	return game.player.global_position + Vector3(0.0, 1.2, 0.0)


func _rod_node() -> Node3D:
	if _rod != null and is_instance_valid(_rod):
		return _rod
	var rod = game.held_tool_meshes.get("can_cau")
	if rod != null and is_instance_valid(rod):
		_rod = rod
		_rod_joints = []
		for j in _rod.find_children("Bend*", "Node3D", true, false):
			_rod_joints.append(j)
	return _rod


# While the line is out the rod is held pointing at the water: the grip
# stays in hand_r (the rod's origin) and the rod swings, smoothly, to aim
# along the cast at a pitch that depends on the phase — raised while
# waiting, lower and pulled round during the fight, lifted to land a fish.
func _aim_rod(delta: float) -> void:
	var rod := _rod_node()
	if rod == null or not rod.visible or game.player == null:
		return
	if not _rod_aimed:
		_rod_rest = rod.transform
		_rod_aimed = true
	var p: Vector3 = game.player.global_position
	var to := target - p
	to.y = 0.0
	if to.length() < 0.01:
		return
	var fwd := to.normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var pitch := 36.0
	var swing := 0.0
	match state:
		State.FIGHT:
			pitch = 32.0 + (6.0 if reeling else 0.0)
			var to_end := bobber_pos - p
			to_end.y = 0.0
			if to_end.length() > 0.3:
				swing = clampf(fwd.signed_angle_to(to_end.normalized(), Vector3.UP), -0.5, 0.5)
		State.BITE:
			pitch = 30.0
		State.RESULT:
			pitch = 62.0 if result_kind == "landed" else 50.0
	var dir := fwd.rotated(Vector3.UP, swing)
	dir = (dir * cos(deg_to_rad(pitch)) + Vector3.UP * sin(deg_to_rad(pitch))).normalized()
	# lean the rod a touch out to the right-hand side, like a real hold
	dir = (dir + right * 0.08).normalized()
	var x := dir.cross(Vector3.UP).normalized()
	var z := x.cross(dir).normalized()
	var want := Basis(x, dir, z)
	var have := rod.global_basis.orthonormalized()
	rod.global_basis = have.slerp(want, minf(1.0, delta * 10.0))


func _restore_rod() -> void:
	if _rod_aimed and _rod != null and is_instance_valid(_rod):
		_rod.transform = _rod_rest
	_rod_aimed = false
	_bend_sign = 0.0


# Real bend: every joint takes an equal share of `bend` (radians) about its
# local X, in whichever direction lowers the tip (probed once per cast, since
# which way that is depends on how the hand holds the rod).
func _apply_bend() -> void:
	if _rod_node() == null or _rod_joints.is_empty():
		return
	if bend > 0.01 and _bend_sign == 0.0:
		_set_joints(0.3)
		var y_pos := _tip().y
		_set_joints(-0.3)
		var y_neg := _tip().y
		_bend_sign = 1.0 if y_pos < y_neg else -1.0
	_set_joints(bend * (_bend_sign if _bend_sign != 0.0 else 1.0) if bend > 0.001 else 0.0)


func _set_joints(total: float) -> void:
	var share := total / float(_rod_joints.size())
	for j in _rod_joints:
		(j as Node3D).rotation = Vector3(share, 0.0, 0.0)


func _update_bobber_visual() -> void:
	if bobber == null or not bobber.visible:
		return
	bobber.global_position = bobber_pos
	bobber.rotation = Vector3(bobber_tilt.x, 0.0, bobber_tilt.y)


# The line is tied along the float and leaves it at the stem, just above
# the red cap (so it never dives under the water right at the bobber).
func _line_end() -> Vector3:
	if bobber != null and bobber.visible:
		return bobber.global_transform * Vector3(0.0, 0.1, 0.0)
	return bobber_pos


func _update_rope(delta: float) -> void:
	if points.size() != SEGMENTS + 1:
		return
	var tip := _tip()
	var n := SEGMENTS
	var seg := rope_length / float(n)
	var g := Vector3(0.0, -9.8, 0.0) * delta * delta
	var last := n if free_end else n - 1
	for i in range(1, last + 1):
		var p: Vector3 = points[i]
		var v: Vector3 = (p - prev_points[i]) * 0.94
		prev_points[i] = p
		points[i] = p + v + g
	points[0] = tip
	var end := _line_end()
	if not free_end:
		points[n] = end
	for it in 18:
		for i in n:
			var a: Vector3 = points[i]
			var b: Vector3 = points[i + 1]
			var d := b - a
			var l := d.length()
			if l < 0.00001:
				continue
			var corr := d * ((l - seg) / l)
			var pin_a := i == 0
			var pin_b := i + 1 == n and not free_end
			if pin_a and pin_b:
				continue
			elif pin_a:
				points[i + 1] = b - corr
			elif pin_b:
				points[i] = a + corr
			else:
				points[i] = a + corr * 0.5
				points[i + 1] = b - corr * 0.5
	# the line lies on the water / bank, never through it
	for i in range(1, last + 1):
		var q: Vector3 = points[i]
		var floor_y := surface_y(q.x, q.z) + 0.012
		if q.y < floor_y:
			points[i] = Vector3(q.x, floor_y, q.z)
	# a camera-facing ribbon about 1.5 px wide at any distance (a 1-px line
	# strip vanished against the water), plain nylon white
	line_mesh.clear_surfaces()
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	line_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in n + 1:
		var q: Vector3 = points[i]
		var along: Vector3 = (points[mini(i + 1, n)] - points[maxi(i - 1, 0)])
		var view := Vector3.UP
		var px := 0.003
		if cam != null:
			view = q - cam.global_position
			var vh := 2.0 * tan(deg_to_rad(cam.fov) * 0.5) / maxf(1.0, float(get_viewport().get_visible_rect().size.y))
			px = maxf(0.0025, view.length() * vh * 0.8)
		var side := along.cross(view)
		if side.length() < 0.000001:
			side = Vector3.RIGHT
		side = side.normalized() * px
		line_mesh.surface_add_vertex(q - side)
		line_mesh.surface_add_vertex(q + side)
	line_mesh.surface_end()
	line_node.global_transform = Transform3D.IDENTITY
	line_node.visible = true


# --- water surface lookup ---------------------------------------------------------

# Every upward-facing triangle of the meshes Realism gave its water shader,
# bucketed on a CELL-metre grid for water_height().
func _build_water_cache() -> void:
	_water_built = true
	var shader = game.realism.water_shader if game.realism != null and "water_shader" in game.realism else null
	if shader == null or game.scene_root == null:
		return
	for mi in game.scene_root.find_children("", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		if m.mesh == null:
			continue
		var is_water: bool = m.material_override is ShaderMaterial and (m.material_override as ShaderMaterial).shader == shader
		if not is_water:
			for s in m.mesh.get_surface_count():
				var mat := m.get_active_material(s)
				if mat is ShaderMaterial and (mat as ShaderMaterial).shader == shader:
					is_water = true
					break
		if not is_water:
			continue
		var xf := m.global_transform
		var faces := m.mesh.get_faces()
		for i in range(0, faces.size() - 2, 3):
			var a: Vector3 = xf * faces[i]
			var b: Vector3 = xf * faces[i + 1]
			var c: Vector3 = xf * faces[i + 2]
			var nrm := (b - a).cross(c - a)
			if nrm.length() < 0.000001 or absf(nrm.normalized().y) < 0.6:
				continue # the falls' vertical sheets are not a surface to float on
			var x0 := floori(minf(a.x, minf(b.x, c.x)) / CELL)
			var x1 := floori(maxf(a.x, maxf(b.x, c.x)) / CELL)
			var z0 := floori(minf(a.z, minf(b.z, c.z)) / CELL)
			var z1 := floori(maxf(a.z, maxf(b.z, c.z)) / CELL)
			for cx in range(x0, x1 + 1):
				for cz in range(z0, z1 + 1):
					var key := Vector2i(cx, cz)
					if not _water_cells.has(key):
						_water_cells[key] = []
					_water_cells[key].append([a, b, c])


func _tri_height(tri: Array, x: float, z: float) -> float:
	var a: Vector3 = tri[0]
	var b: Vector3 = tri[1]
	var c: Vector3 = tri[2]
	var det := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
	if absf(det) < 0.0000001:
		return NAN
	var l1 := ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / det
	var l2 := ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / det
	var l3 := 1.0 - l1 - l2
	if l1 < -0.0001 or l2 < -0.0001 or l3 < -0.0001:
		return NAN
	return a.y * l1 + b.y * l2 + c.y * l3
