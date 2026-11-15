extends "res://tests/TestCase.gd"
# R2 (15/11): clicking the world must not swing or parry. The input map keeps
# act_attack = Q and act_parry = R — no mouse events anywhere near a combat
# action. The mouse only drags the camera (raw events in SceneRebuilder) and,
# with a bow in hand, draws/shoots (bow_draw / bow_shoot, both gated on the
# bow being equipped in Archery/Paintball). These tests go red the moment
# someone binds a mouse button back to a combat action, and the behavioural
# one feeds a real InputEventMouseButton through the Input singleton so the
# press genuinely reaches process_input.

const TC = preload("res://tests/test_technique_combat.gd")
const PlayerSkills = preload("res://game/PlayerSkills.gd")
const Skills = preload("res://game/Skills.gd")

# The technique-combat world plus the few fields process_input reads that the
# combat rig never needed: locks, the climbing/activity guards and the equip /
# stick-swing entry points.
class ClickWorld:
	extends TC.World
	var movement_locked := false
	var sea_swimming := false
	var climbing := {}
	var activity := {}

	func equip(id, _t = false) -> void:
		equipped = id

	func _stick_swing() -> void:
		pass


func _click(button: int) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = true
	return ev


func _rig() -> Dictionary:
	var w := ClickWorld.new()
	w.scene_root = w
	w.player = CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.position.y = 1.0
	w.player.add_child(shape)
	w.add_child(w.player)
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	floor_shape.shape = box
	floor_body.add_child(floor_shape)
	floor_body.position.y = -0.5
	w.add_child(floor_body)
	var c = TC.Base.FakeCombat.new()
	c.game = w
	c.stats = w.stats
	c.skills = w.skills
	w.add_child(c)
	w.player_skills = PlayerSkills.new()
	w.player_skills.setup(w, w.stats, w.skills, c)
	w.add_child(w.player_skills)
	for id in Skills.DEFS:
		w.skills.ranks[id] = 3
	w.stats.level = 20
	w.stats.chi = w.stats.max_chi()
	w.stats.stamina = w.stats.max_stamina()
	w.equipped = "gay"
	Engine.get_main_loop().root.add_child(w)
	for i in 4:
		await Engine.get_main_loop().physics_frame
		w.player.velocity = Vector3.DOWN
		w.player.move_and_slide()
	return {"w": w, "c": c, "ps": w.player_skills}


# The mouse belongs to the camera and the bow only: any InputEventMouseButton
# found on any action must be bow_draw's right button or bow_shoot's left one.
func test_no_mouse_button_is_bound_to_a_combat_action() -> void:
	for action in InputMap.get_actions():
		for e in InputMap.action_get_events(action):
			if e is InputEventMouseButton:
				var b := (e as InputEventMouseButton).button_index
				check((action == "bow_draw" and b == MOUSE_BUTTON_RIGHT) or (action == "bow_shoot" and b == MOUSE_BUTTON_LEFT),
					"%s must not use mouse button %d (only bow_draw right / bow_shoot left may)" % [action, b])

	# Q and R stay: exactly one key each, so the fix did not eat the keyboard.
	for pair in [["act_attack", KEY_Q], ["act_parry", KEY_R]]:
		var keys := 0
		for e in InputMap.action_get_events(pair[0]):
			if e is InputEventKey:
				keys += 1
				check((e as InputEventKey).physical_keycode == pair[1], "%s keeps its key" % pair[0])
		check(keys == 1, "%s has exactly one key event" % pair[0])


func test_a_click_is_not_an_attack_or_a_parry() -> void:
	var right := _click(MOUSE_BUTTON_RIGHT)
	check(not InputMap.event_is_action(right, "act_attack"), "a right click is not act_attack")
	check(not InputMap.event_is_action(right, "act_parry"), "a right click is not act_parry")
	check(InputMap.event_is_action(right, "bow_draw"), "a right click still draws the bow")
	var left := _click(MOUSE_BUTTON_LEFT)
	check(not InputMap.event_is_action(left, "act_attack"), "a left click is not act_attack")
	check(not InputMap.event_is_action(left, "act_parry"), "a left click is not act_parry")
	check(InputMap.event_is_action(left, "bow_shoot"), "a left click still looses an arrow")


func test_clicking_the_world_does_not_swing_spend_stamina_or_parry() -> void:
	var r = await _rig()
	var stamina_before: float = r.w.stats.stamina
	var parry_before: float = r.c.parry_until
	for click in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_LEFT]:
		Input.parse_input_event(_click(click))
		# process_frame, not physics_frame — and twice: headless flushes the
		# input buffer at the start of an iteration, and the first await only
		# reaches the end of the iteration the click was parsed in.
		await Engine.get_main_loop().process_frame
		await Engine.get_main_loop().process_frame
		# Sanity: the event really went through the Input singleton (a right
		# click must land on bow_draw), so a re-added mouse binding on
		# act_attack/act_parry would land here too and the checks below
		# (plus the map test above) would go red.
		if click == MOUSE_BUTTON_RIGHT:
			check(Input.is_action_pressed("bow_draw"), "the right click reached the Input singleton")
		check(not Input.is_action_pressed("act_attack"), "mouse %d does not press act_attack" % click)
		check(not Input.is_action_pressed("act_parry"), "mouse %d does not press act_parry" % click)
		r.ps.process_input(1.0 / 30.0)
		check(not r.ps.q_down, "mouse %d does not start a swing" % click)
		check(r.ps.combo_step == 0, "mouse %d does not raise the combo" % click)
		check(r.ps.combo_timer <= 0.0, "mouse %d does not open a combo window" % click)
		check(absf(r.w.stats.stamina - stamina_before) <= 0.01, "mouse %d spends no stamina" % click)
		check(absf(r.c.parry_until - parry_before) <= 0.0001, "mouse %d does not parry" % click)
		var release := _click(click)
		release.pressed = false
		Input.parse_input_event(release)
		await Engine.get_main_loop().process_frame
		await Engine.get_main_loop().process_frame
	r.w.free()


# The keyboard path must survive the fix: Q still swings, spends stamina and
# raises the combo — the touch HUD presses actions the same way (TouchButton).
func test_the_q_key_still_swings() -> void:
	var r = await _rig()
	var stamina_before: float = r.w.stats.stamina
	Input.action_press("act_attack")
	await Engine.get_main_loop().physics_frame
	r.ps.process_input(1.0 / 30.0)
	check(r.ps.q_down, "Q starts a swing")
	Input.action_release("act_attack")
	await Engine.get_main_loop().physics_frame
	r.ps.process_input(1.0 / 30.0)
	check(r.ps.combo_step == 1, "releasing Q lands the first combo step")
	check(r.w.stats.stamina < stamina_before, "a Q swing spends stamina")
	r.w.free()
