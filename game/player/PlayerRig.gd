extends Node
# W1.5 S5 (ADR-04): the player rig moved out of SceneRebuilder.gd - player
# setup, the wings and the Kamehameha pieces, the animation pickers, flight,
# _update_player, the action-key dispatch, the stick swing and the villager
# dodge. Shared state (player, player_rig, kame_*, flying, roll_left, ...)
# stays on the game node and is reached through `game`; SceneRebuilder keeps
# same-name one-line forwarders that create this node on demand (tests drive
# a bare SceneRebuilder). No expression was changed.

var game  # SceneRebuilder.gd

func _setup_player() -> void:
	var info := {}
	for person in game.scene_data.get("gameplay", {}).get("people", []):
		if person.get("name") == "Player":
			info = person
			break
	var spawn: Vector3 = game._vector3(info.get("position", [0.0, 0.0, 16.0]))

	game.player = CharacterBody3D.new()
	game.player.name = "PlayerController"
	# Mountain walking (RealismMountains keeps walkable ground under ~48 deg;
	# its cliffs are steeper): climb what a child could scramble up, stay
	# glued to rough ground on the way down, same speed up and down hill.
	game.player.floor_max_angle = deg_to_rad(50.0)
	game.player.floor_snap_length = 0.6
	game.player.floor_constant_speed = true
	spawn.y = maxf(game._ground_height(spawn.x, spawn.z), spawn.y)
	game.player.position = spawn + Vector3(0.0, 0.5, 0.0)
	game.spawn_point = game.player.position
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.6
	shape.shape = capsule
	shape.position.y = 0.8
	game.player.add_child(shape)
	game.scene_root.add_child(game.player)

	var model: Node = game.scene_root.find_child("Player", true, false)
	if model != null and model != game.player:
		model.reparent(game.player)
		model.transform = Transform3D.IDENTITY
		model.scale = Vector3(0.94, 0.94, 0.94)
		game.player_visual = model
		game.player_rig = {
			"legs": [model.find_child("PlayerLeg_L", true, false), model.find_child("PlayerLeg_R", true, false)],
			"arms": [model.find_child("PlayerArm_L", true, false), model.find_child("PlayerArm_R", true, false)]
		}
	_build_wings()
	_build_kame()


func _build_kame() -> void:
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(0.55, 0.85, 1.0, 0.92)
	glow.emission_enabled = true
	glow.emission = Color("#5fc4ff")
	glow.emission_energy_multiplier = 3.5
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	game.kame_ball = MeshInstance3D.new()
	var ball_mesh := SphereMesh.new()
	ball_mesh.radius = 0.5
	ball_mesh.height = 1.0
	game.kame_ball.mesh = ball_mesh
	game.kame_ball.material_override = glow
	game.kame_ball.visible = false
	game.scene_root.add_child(game.kame_ball)
	game.kame_beam_root = Node3D.new()
	game.kame_beam_root.visible = false
	game.scene_root.add_child(game.kame_beam_root)
	var beam_mat := glow.duplicate() as StandardMaterial3D
	beam_mat.emission = Color("#3fa8ff")
	beam_mat.emission_energy_multiplier = 4.5
	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.55
	cyl.height = game.KAME_RANGE
	beam.mesh = cyl
	beam.material_override = beam_mat
	beam.rotation_degrees.x = 90.0
	beam.position.z = game.KAME_RANGE * 0.5
	game.kame_beam_root.add_child(beam)
	var core := MeshInstance3D.new()
	var core_cyl := CylinderMesh.new()
	core_cyl.top_radius = 0.15
	core_cyl.bottom_radius = 0.2
	core_cyl.height = game.KAME_RANGE
	core.mesh = core_cyl
	var core_mat := glow.duplicate() as StandardMaterial3D
	core_mat.emission = Color("#ffffff")
	core_mat.emission_energy_multiplier = 6.0
	core.material_override = core_mat
	core.rotation_degrees.x = 90.0
	core.position.z = game.KAME_RANGE * 0.5
	game.kame_beam_root.add_child(core)
	game.kame_light = OmniLight3D.new()
	game.kame_light.light_color = Color("#7fd0ff")
	game.kame_light.omni_range = 16.0
	game.kame_light.shadow_enabled = false
	game.kame_light.visible = false
	game.scene_root.add_child(game.kame_light)


func _wing_mesh(side: float) -> ArrayMesh:
	var verts := PackedVector3Array([
		Vector3(0, 0, 0),
		Vector3(side * 0.6, 0.32, 0.02),
		Vector3(side * 1.02, 0.1, -0.16),
		Vector3(side * 0.66, -0.08, -0.34),
		Vector3(side * 0.3, -0.1, -0.18)
	])
	var normals := PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	var indices := PackedInt32Array([0, 1, 4, 1, 3, 4, 1, 2, 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_wings() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#efe3c2")
	material.emission_enabled = true
	material.emission = Color("#2c2413")
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	game.wings_node = Node3D.new()
	game.wings_node.name = "PlayerWings"
	game.wings_node.visible = false
	game.wings_node.position = Vector3(0.0, 1.32, -0.18)
	game.player.add_child(game.wings_node)
	for side in [-1.0, 1.0]:
		var wing := MeshInstance3D.new()
		wing.mesh = _wing_mesh(side)
		wing.material_override = material
		wing.position = Vector3(side * 0.17, 0.05, 0.04)
		game.wings_node.add_child(wing)
		if side < 0.0:
			game.wing_l = wing
		else:
			game.wing_r = wing


# Realistic character state for the game.player's UAL animation set.
func _player_anim(moving: bool, sprint: bool) -> String:
	var still := _player_anim_still(moving, sprint)
	if still != "":
		_idle_t = 0.0
		_idle_var_left = 0.0
		return still
	var aim_src = game.aim_source()
	if aim_src != null and aim_src.aiming():
		# the bow (or the marker) up: the legs walk (backward when moving away from the aim)
		# or stand; WeaponOverlay lays the bow clip over them
		_idle_t = 0.0
		_idle_var_left = 0.0
		if moving:
			return "Walk" if aim_src.backpedal else ("Player_Sprint" if sprint else "Player_Jog")
		return "Idle"
	if moving:
		_idle_t = 0.0
		_idle_var_left = 0.0
		return "Player_Sprint" if sprint else "Player_Jog"
	return _idle_variety()


# Every state that owns the body (game.skills, game.fishing, flight, swimming, a jump...);
# "" when the child just stands or runs.
func _player_anim_still(moving: bool, _sprint: bool) -> String:
	if game.player_skills != null:
		var forced: String = game.player_skills.anim_override()
		if forced != "":
			return forced
	if game.fishing != null:
		var fishing_anim: String = game.fishing.pose_anim()
		if fishing_anim != "":
			return fishing_anim
	if game.rat_hunt != null:
		var rat_anim: String = game.rat_hunt.pose_anim(moving) # basket slam / creeping (Z)
		if rat_anim != "":
			return rat_anim
	# Kamehameha (game/KameAnimations.gd): both arms stay thrust out for as
	# long as the beam pours (game.kame_pose_left), not just the 0.9 s hit window
	if game.kame_pose_left > 0.0 or game.kame_beam_left > 0.0:
		return "Kame_Push"
	if game.kame_charge > 0.0:
		# a quick tap (chi ball) never winds up into the stance
		return "Kame_Charge" if game._kame_hold > 0.15 else "Spell_Simple_Idle"
	if game.attack_left > 0.0:
		return "Sword_Attack"
	if game.roll_left > 0.0:
		return "Crouch_Idle"
	if game.flying:
		# the game.player's Meshy flight (superhero dive / arms-wide hover); bodies without
		# them fall back to the swim clips (RealismCharacters.play)
		return "Fly_Fwd" if moving else "Fly_Idle"
	if game.sea_swimming:
		return "Swim_Fwd" if moving else "Swim_Idle"
	if game.airborne:
		return "Jump"
	return ""


# Standing still the child breathes and looks round (Idle), and every so often
# stretches, fidgets or peers about (the game.player's Meshy idle variants, when the
# rig has them). Anything else the body does resets the wait.
var _idle_t := 0.0
var _idle_next := 9.0
var _idle_var := ""
var _idle_var_left := 0.0
const IDLE_VARIANTS := ["Idle_Stretch", "Idle_Fidget", "Idle_LookAround"]

func _idle_variety() -> String:
	var dt := get_process_delta_time()
	if _idle_var_left > 0.0:
		_idle_var_left -= dt
		return _idle_var
	_idle_t += dt
	if _idle_t < _idle_next:
		return "Idle"
	_idle_t = 0.0
	_idle_next = randf_range(7.0, 14.0)
	var anim: AnimationPlayer = game.player_rig.get("realism", {}).get("anim")
	if anim == null:
		return "Idle"
	var have: Array = IDLE_VARIANTS.filter(func(n): return anim.has_animation(n))
	if have.is_empty():
		return "Idle"
	_idle_var = have[randi() % have.size()]
	_idle_var_left = anim.get_animation(_idle_var).length
	return _idle_var


func _animate_character(rig: Dictionary, time: float, moving: bool) -> void:
	# the game.player's clip is chosen by _player_anim; requesting a second clip
	# here each frame would restart the animation and freeze the game.player
	if game.realism != null and not is_same(rig, game.player_rig):
		game.realism.animate(rig, "Walk" if moving else "Idle")
	var amount := 0.58 if moving else 0.04
	for index in 2:
		var leg: Node3D = rig.get("legs", [null, null])[index]
		var arm: Node3D = rig.get("arms", [null, null])[index]
		var phase := time * (10.0 if moving else 2.0) + index * PI
		if leg != null:
			leg.rotation_degrees.x = sin(phase) * amount * 45.0
		if arm != null:
			arm.rotation_degrees.x = sin(phase + PI) * amount * 35.0




func _toggle_fly() -> void:
	game.flying = !game.flying
	game.fall_speed = 0.0
	game.airborne = false
	game.roll_left = 0.0
	game.fly_idle = 0.0
	if game.wings_node:
		game.wings_node.visible = game.flying
	if game.flying:
		var p: Vector3 = game.player.position
		game.player.position.y = maxf(game._ground_height(p.x, p.z), 0.0) + 0.5
		game.fall_speed = 4.5
		game._stamina_fall_toasted = false
		game._toast("Mọc cánh! Giữ Space bay lên · WASD lượn ngang · C lượn xuống — thả hết phím là rơi.")
		if game.audio != null:
			game.audio.play_sfx("wings_flap", game.player)
	else:
		# Manual landing (V toggle) skips _land_from_flight, so mirror its
		# cleanup here: clear a stuck dive flag and start the flight cooldown.
		if game.player_skills != null:
			game.player_skills.diving = false
			game.skills.trigger("flight")
		game._toast("Đã hạ cánh.")
		if game.audio != null:
			game.audio.stop_loop("player_glide")


func _land_from_flight() -> void:
	game.flying = false
	game.fall_speed = 0.0
	game.fly_idle = 0.0
	game._stamina_fall_toasted = false
	if game.wings_node:
		game.wings_node.visible = false
	game._toast("Đã hạ cánh.")
	if game.audio != null:
		game.audio.stop_loop("player_glide")
	if game.fx != null and game.player != null:
		var lp: Vector3 = game.player.global_position
		if game._sea_depth(lp.x, lp.z) > game.SEA_SWIM_DEPTH:
			game.fx.splash(Vector3(lp.x, game._sea_level(), lp.z), 1.0)
		else:
			game.fx.dust(lp, 0.8)
	if game.player_skills != null:
		game.player_skills.on_landed()


# Movement lives in game/PlayerController.gd (one mode per frame: bike,
# locked, fainted, climb, roll, fly, pond, sea, walk); the state it drives
# stays on this node.
func _update_player(delta: float) -> void:
	if game.player_ctl == null:
		game.player_ctl = preload("res://game/PlayerController.gd").new(game)
	game.player_ctl.update(delta)


func _ease_out_back(t: float) -> float:
	var c1 := 1.70158
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(t - 1.0, 3.0) + c1 * pow(t - 1.0, 2.0)


func _fire_kame(dmg := 40.0, width := 1.0) -> void:
	game.kame_beam_left = game.KAME_TIME
	game.kame_pose_left = game.KAME_POSE_TIME
	game.kame_width = width
	game.cam_shake = 0.55
	game.fov_punch = minf(10.0, game.fov_punch + 7.0)
	game._toast("KAMEHAMEHA!!!")
	if game.audio != null:
		game.audio.play_sfx("kame_blast", game.player)
	var dir := Vector3(sin(game.heading_angle), 0.0, cos(game.heading_angle))
	if not is_instance_valid(game._kame_vfx):
		# fired without a held charge on screen (tools, tests): start the VFX
		# here and jump straight into the blast
		_kame_vfx_spawn(dir)
	if is_instance_valid(game._kame_vfx):
		game._kame_vfx.beam_width = 0.45 + (width - 1.0) * 0.3
		game._kame_vfx.power = 0.6 + (width - 1.0) * 0.3
		game._kame_vfx.charging = false
		game._kame_vfx.aim(dir)
		game._kame_vfx.release()
	if game.fx != null:
		# the release kicks up dust round the feet and throws leaves down the beam
		game.fx.dust(game.player.global_position, 1.3 + (width - 1.0) * 0.5)
		game.fx.leaf_whirl(game.player.global_position + Vector3(0.0, 0.4, 0.0) + dir * 0.8, dir + Vector3(0.0, 0.35, 0.0), 1.6)
	var origin: Vector2 = Vector2(game.player.position.x, game.player.position.z)
	var dir2 := Vector2(dir.x, dir.z)
	# the trees in the way shake through Combat.hit_beam -> SkillForces, which
	# also throws the villagers it catches (game.npc_knocked) — dodge only the rest
	if game.combat != null:
		game.combat.hit_beam(game.player.position + Vector3(0.0, 1.12, 0.0), dir, game.KAME_RANGE, width, dmg, 8.0, {"energy": true, "crit": dmg >= 100.0})
	for person in game.people:
		if not person.visible or game.npc_knocked.has(person): # indoors, or already game.flying
			continue
		var rel := Vector2(person.position.x, person.position.z) - origin
		var along := rel.dot(dir2)
		if along > 0.5 and along < game.KAME_RANGE and absf(rel.x * dir2.y - rel.y * dir2.x) < 2.6:
			_npc_dodge(person)
	# and the traffic: bikes, cars and buses caught in the beam stop dead —
	# village fleet and the city's own agents alike
	if game.vehicles != null and game.vehicles.has_method("beam_hit"):
		game.vehicles.beam_hit(game.player.position + Vector3(0.0, 1.0, 0.0), dir, game.KAME_RANGE, width * 2.0)
	if game.city_life != null and game.city_life.has_method("beam_hit"):
		game.city_life.beam_hit(game.player.position + Vector3(0.0, 1.0, 0.0), dir, game.KAME_RANGE, width * 2.0)
	if game.world_town != null and game.world_town.has_method("parked_impact"):
		game.world_town.parked_impact(game.player.position + Vector3(0.0, 1.0, 0.0), dir, game.KAME_RANGE, width * 2.0)


# The Kamehameha VFX (game/vfx/kamehameha/): sized for the child, its beam as long
# as the hit and its pour as long as the push pose. `charging` holds it at
# the peak of the charge until _fire_kame releases it.
func _kame_vfx_spawn(dir: Vector3, charging := false) -> void:
	var pack: PackedScene = load("res://game/vfx/kamehameha/kamehameha.tscn")
	if pack == null:
		return
	game._kame_vfx = pack.instantiate()
	game._kame_vfx.beam_length = game.KAME_RANGE
	game._kame_vfx.beam_width = 0.45
	game._kame_vfx.hold_time = game.KAME_POSE_TIME
	game._kame_vfx.rig_scale = 0.5
	game._kame_vfx.charging = charging
	game._kame_vfx.free_on_finish = true
	game.scene_root.add_child(game._kame_vfx)
	var at := _kame_palms(dir)
	game._kame_vfx.global_position = at
	game._kame_vfx.ground_offset = game.player.global_position.y - at.y
	game._kame_vfx.play_once(dir)


var _palm_bones := PackedInt32Array()


# World point between the child's palms (the middle knuckles of both hands,
# a few cm out in front): where the ki gathers and the beam leaves. Falls
# back to chest height in front when the realistic rig isn't there.
func _kame_palms(dir: Vector3) -> Vector3:
	game._player_hand() # resolves game.player_rig.realism
	var skel: Skeleton3D = game.player_rig.get("realism", {}).get("skeleton")
	if skel != null:
		if _palm_bones.is_empty():
			_palm_bones = PackedInt32Array([preload("res://game/PlayerBones.gd").find(skel, "middle_01_l"), preload("res://game/PlayerBones.gd").find(skel, "middle_01_r")])
		if _palm_bones[0] >= 0 and _palm_bones[1] >= 0:
			var mid := (skel.get_bone_global_pose(_palm_bones[0]).origin + skel.get_bone_global_pose(_palm_bones[1]).origin) * 0.5
			return skel.global_transform * mid + dir * 0.07
	return game.player.position + Vector3(0.0, 0.85, 0.0) + dir * 0.5


func _update_kame(delta: float) -> void:
	game.cam_shake = maxf(0.0, game.cam_shake - delta * 1.7)
	game.kame_pose_left = maxf(0.0, game.kame_pose_left - delta)
	if game.stats != null and game.stats.dead:
		# no charging/firing while fainted; hide any half-charged ball or
		# live beam instead of leaving it frozen on screen
		game.kame_charge = 0.0
		game.kame_beam_left = 0.0
		game.kame_pose_left = 0.0
		game._kame_hold = 0.0
		game.kame_ball.visible = false
		game.kame_beam_root.visible = false
		game.kame_light.visible = false
		if is_instance_valid(game._kame_vfx):
			game._kame_vfx.queue_free()
			game._kame_vfx = null
		return
	if game.kame_charge > 0.0:
		if Input.is_action_pressed("act_kame"):
			game.kame_charge = minf(1.0, game.kame_charge + delta / 1.6)
			game._kame_hold += delta
			# the beam goes where the child faces, not where the camera looks
			game.cam_shake = maxf(game.cam_shake, 0.04 + game.kame_charge * 0.1)
			# Only announce the full Kamehameha charge once the hold has
			# outlasted the tap window, so a quick chi-ball tap never shows
			# this toast.
			if not game._kame_toasted and game._kame_hold > 0.25:
				game._toast("Ka— me— ha— me— giữ K tụ khí, thả ra để BẮN!")
				game._kame_toasted = true
				if game.audio != null:
					game.audio.play_sfx("kame_charge", game.player)
			var dir := Vector3(sin(game.heading_angle), 0.0, cos(game.heading_angle))
			var palms := _kame_palms(dir)
			# a real hold (not a chi-ball tap): the VFX gathers the ki in the
			# cupped hands, its swirls wrapping round the child
			if game._kame_hold > 0.25 and not is_instance_valid(game._kame_vfx):
				_kame_vfx_spawn(dir, true)
			game.kame_ball.visible = not is_instance_valid(game._kame_vfx)
			game.kame_ball.global_position = palms
			var s: float = 0.12 + game.kame_charge * 0.2 + sin(game.elapsed * 34.0) * 0.015
			game.kame_ball.scale = Vector3.ONE * s
			# the VFX carries its own light at the palms; a second one there
			# washes the child out white
			game.kame_light.visible = not is_instance_valid(game._kame_vfx)
			game.kame_light.global_position = palms
			game.kame_light.light_energy = 1.5 + game.kame_charge * 3.0
		else:
			if game.player_skills != null:
				game.player_skills.release_kame(game._kame_hold)
			elif game.kame_charge >= 0.3:
				_fire_kame()
			# a release that didn't fire (too short, cooldown, no chi): drop
			# the gathered ki instead of leaving it hanging in the air
			if game.kame_pose_left <= 0.0 and is_instance_valid(game._kame_vfx) and game._kame_vfx.charging:
				game._kame_vfx.queue_free()
				game._kame_vfx = null
			game._kame_hold = 0.0
			game._kame_toasted = false
			game.kame_charge = 0.0
			game.kame_ball.visible = false
			game.kame_light.visible = false
	elif is_instance_valid(game._kame_vfx) and game._kame_vfx.charging:
		# the charge was cut short (hurt, a menu, a ride): drop the ki
		game._kame_vfx.queue_free()
		game._kame_vfx = null
	# the VFX stays on the palms while they gather and push; once the arms
	# come down it is left where the beam was fired and fades out there
	if is_instance_valid(game._kame_vfx) and (game.kame_charge > 0.0 or game.kame_pose_left > 0.0):
		var aim := Vector3(sin(game.heading_angle), 0.0, cos(game.heading_angle))
		var at := _kame_palms(aim)
		game._kame_vfx.global_position = at
		game._kame_vfx.ground_offset = game.player.global_position.y - at.y
		game._kame_vfx.aim(aim)
	if game.kame_beam_left > 0.0:
		game.kame_beam_left -= delta
		var t: float = 1.0 - maxf(0.0, game.kame_beam_left) / game.KAME_TIME
		var dir := Vector3(sin(game.heading_angle), 0.0, cos(game.heading_angle))
		var origin: Vector3 = game.player.position + Vector3(0.0, 1.12, 0.0)
		if game._kame_vfx == null or not is_instance_valid(game._kame_vfx):
			game.kame_beam_root.visible = true
			game.kame_beam_root.global_position = origin
			game.kame_beam_root.rotation.y = game.heading_angle
			var grow := minf(1.0, t / 0.12)
			var width: float = (1.0 + sin(game.elapsed * 55.0) * 0.1) * (1.0 - t * 0.4) * game.kame_width
			game.kame_beam_root.scale = Vector3(width, width, grow)
		game.kame_light.visible = true
		game.kame_light.global_position = origin + dir * 7.0
		game.kame_light.light_energy = 4.5 * (1.0 - t)
		if game.kame_beam_left <= 0.0:
			game.kame_beam_root.visible = false
			game.kame_light.visible = false


func _handle_action_keys() -> void:
	if game._school_input_blocked():
		return
	if game.player_skills != null:
		game.player_skills.process_input(get_physics_process_delta_time())
		if game.stats.dead:
			return
	# A farm clip, the sleep fade or the school seat owns the game.player (final
	# fix FI1): no wings, jump, roll, Kame, tool cycling, gift, pickup or E
	# until it lets go. Stats kept ticking in process_input above.
	if game.movement_locked:
		return
	if game._bike_keys():
		return
	if not game.climbing.is_empty():
		if Input.is_action_just_pressed("act_fly"):
			game._drop_from_tree()
		if Input.is_action_just_pressed("act_attack"):
			game._shake_tree(game.climbing.tree)
		return
	var kame_busy: bool = game.kame_charge > 0.0 or game.kame_beam_left > 0.0 or game.kame_pose_left > 0.0
	if Input.is_action_just_pressed("act_kame") and not kame_busy:
		if game.activity.is_empty() and not game.flying and game.roll_left <= 0.0:
			game.kame_charge = 0.001
			kame_busy = true
			game._kame_toasted = false # a short tap must not show the charge toast
	if kame_busy:
		return
	if Input.is_action_just_pressed("move_jump"):
		if not game.flying and game.roll_left <= 0.0 and game.player.is_on_floor():
			game.player.velocity.y = game.JUMP_SPEED
			game.fov_punch = minf(10.0, game.fov_punch + 4.0)
			if game.audio != null:
				game.audio.play_sfx("jump", game.player)
		elif not game.flying and not game.sea_swimming and game.player_skills != null:
			game.player_skills.try_double_jump()
	if Input.is_action_just_pressed("act_fly"):
		if not game.flying and preload("res://game/cave2/FlightRule.gd").blocked(game):
			game._toast(preload("res://game/cave2/FlightRule.gd").TEXT, true)
		elif game.activity.is_empty() and (game.flying or game.player_skills == null or game.player_skills.try_take_off()):
			_toggle_fly()
	if Input.is_action_just_pressed("act_dive"):
		if game.flying and game.player_skills != null:
			game.player_skills.try_dive()
		elif not game.flying and game.roll_left <= 0.0 and game.player.is_on_floor() and (game.player_skills == null or game.player_skills.try_dash()):
			game.roll_left = game.ROLL_TIME
			if game.fx != null:
				game.fx.dust(game.player.global_position, 0.6)
	if Input.is_action_just_pressed("act_interact"):
		game._interact() # fire and forget: it may wait for the service
	if Input.is_action_just_pressed("act_pickup"):
		game._pickup()
	if Input.is_action_just_pressed("gift"):
		game._aff_gift_nearest()
	if Input.is_action_just_pressed("tool_next"):
		game.equip(game.Tools.next(game.equipped, game.Tools.available(game.inventory, game.held_stick != null)))
	if Input.is_action_just_pressed("tool_prev"):
		game.equip(game.Tools.prev(game.equipped, game.Tools.available(game.inventory, game.held_stick != null)))
	if Input.is_action_just_pressed("tool_stow"):
		game._toggle_stow()
	if Input.is_action_just_pressed("toggle_night"):
		game._set_time(not game.night)
	if Input.is_action_just_pressed("toggle_overview"):
		game.overview = !game.overview
		game.notify_teleport()
		game._toast("Góc nhìn toàn cảnh — kéo xoay, lăn zoom · Tab quay lại" if game.overview else "Theo chân học sinh")
	if Input.is_action_just_pressed("toggle_camera"):
		game.set_cam_angle("follow" if game.cam_angle == "first" else "first")
		game._toast("Góc nhìn thứ nhất" if game.cam_angle == "first" else "Theo chân học sinh")


# Side effects of any stick swing: villager knock-down and tree shaking.
func _stick_swing() -> void:
	if game.cam_rig != null:
		game.cam_rig._fp_vm_kick = 1.0 # the viewmodel punches forward on the swing
	if game.audio != null:
		game.audio.play_sfx("stick_swing", game.player)
	if game.attack_left <= 0.0:
		game.attack_left = game.ATTACK_TIME
	var hit_npc := _nearest_person(1.9)
	if hit_npc != null:
		_npc_dodge(hit_npc) # nobody is hit: they say something and step away
	elif game.city_life != null:
		game.city_life.poke(game.player.global_position + Vector3(sin(game.heading_angle), 0.0, cos(game.heading_angle)) * 0.8)
	var tree: Dictionary = game._nearest_tree(2.2)
	if not tree.is_empty():
		game._shake_tree(tree)


const DODGE_LINES := ["Ơ kìa!", "Cẩn thận chứ cháu!", "Úi!"]
var _dodge_count := 0


# A villager near a swing or a beam is never touched: a line floats over the
# head for 1.2 s (picked by SeededRng from the name) and nothing else changes.
func _npc_dodge(person: Node3D) -> void:
	if person == null or not is_instance_valid(person) or person.get_node_or_null("DodgeLine") != null:
		return
	_dodge_count += 1
	var r: RandomNumberGenerator = preload("res://game/core/SeededRng.gd").rng([str(person.name), _dodge_count])
	var l := Label3D.new()
	l.name = "DodgeLine"
	l.text = DODGE_LINES[r.randi() % DODGE_LINES.size()]
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = 40
	l.outline_size = 10
	l.modulate = Color(1.0, 0.95, 0.7)
	l.outline_modulate = Color(0.1, 0.06, 0.02)
	l.pixel_size = 0.004
	l.position = Vector3(0.0, 2.1, 0.0)
	person.add_child(l)
	get_tree().create_timer(1.2).timeout.connect(l.queue_free)


func _nearest_person(max_d: float) -> Node3D:
	var p: Vector3 = game.player.position
	var best: Node3D = null
	for person in game.people:
		if not person.visible: # indoors (NpcLife)
			continue
		var d := Vector2(p.x - person.position.x, p.z - person.position.z).length()
		if d < max_d and (best == null or d < Vector2(p.x - best.position.x, p.z - best.position.z).length()):
			best = person
	return best
