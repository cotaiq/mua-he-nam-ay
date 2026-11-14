extends RefCounted

# HUD checks and the on-screen-input helpers (split out of
# VerifyGame.gd). `v` = the verifier tree.


# `pos` is on the 1280 x 720 canvas; the event wants window pixels (the
# window is 1920 x 1080 with canvas_items stretch), so map it through the
# root viewport's stretch transform.
static func _to_window(pos: Vector2) -> Vector2:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_final_transform() * pos if tree != null else pos


static func _hud_push(pos: Vector2, pressed: bool) -> void:
	pos = _to_window(pos)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	e.position = pos
	e.global_position = pos
	Input.parse_input_event(e)


static func _hud_move(pos: Vector2) -> void:
	pos = _to_window(pos)
	var e := InputEventMouseMotion.new()
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	e.position = pos
	e.global_position = pos
	Input.parse_input_event(e)


# The stick is a touch control: on a desktop without a touchscreen it ignores
# the mouse on purpose (TouchJoystick._gui_input), so the checks drive it with
# real touch events instead.
static func _hud_touch(pos: Vector2, pressed: bool, index := 0) -> void:
	pos = _to_window(pos)
	var e := InputEventScreenTouch.new()
	e.index = index
	e.pressed = pressed
	e.position = pos
	Input.parse_input_event(e)


static func _hud_drag(pos: Vector2, index := 0) -> void:
	pos = _to_window(pos)
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = pos
	Input.parse_input_event(e)


# Wave 4 HUD redesign: corner clusters laid out as briefed (status panel as
# tall as the location panel, skill ring / stick / Jump+E clear of each other),
# the tool pill gone, and the on-screen stick, Jump and E buttons driving the
# real input actions through the GUI (a press on them never starts a camera
# drag). W1.8c: every touch target is 44 dp, the stick keeps 48 dp off the
# edges.
static func run(v, scene, hud) -> void:
	scene.equip("tay_khong", false)
	var was_overview: bool = scene.overview
	scene.overview = false
	await v._frames(3)
	var canvas: Vector2 = hud.root.size
	var status: Rect2 = hud.status_panel.get_global_rect()
	v._check(status.position.x <= 14.0 and status.position.y <= 14.0, "HUD: the status panel sits in the top-left corner (%s)" % status)
	# the reference HUD picture's places (artifacts/ui/hud_ref.png, game/ui/HudArt.gd)
	var hotbar: Rect2 = hud.combat_hud.hotbar.get_global_rect()
	var ch = hud.combat_hud
	v._check(absf(canvas.y - hotbar.end.y) < 1.0 and absf(canvas.x - hotbar.end.x) < 1.0, "HUD: the skill discs hang from the bottom-right corner (%s)" % hotbar)
	var stick: Rect2 = hud.joystick.get_global_rect()
	# W1.8c (AC-03B.4): the stick keeps 48 dp (96 px) off the left and bottom
	# edges, clear of the Android gesture bar.
	v._check(stick.position.x >= 95.5 and canvas.y - stick.end.y >= 95.5,
			"HUD: the stick keeps 48 dp off the left and bottom edges (%s)" % stick)
	# W1.8c: Jump and E exist on touch only, and both are 44 dp targets.
	var touch: bool = preload("res://game/AutoQuality.gd").is_touch_needed()
	v._check(hud.action_cluster.visible == touch, "HUD: Jump / E follow the touch controls (%s)" % hud.action_cluster.visible)
	for pair in [["Nhảy", hud.jump_button], ["E", hud.interact_button]]:
		var b: Control = pair[1]
		v._check(b != null and b.size.x >= 87.5 and b.size.y >= 87.5,
				"HUD: %s is a 44 dp target (%.0f x %.0f px)" % [pair[0], b.size.x, b.size.y])
	var top_left: Rect2 = status
	var top_right: Rect2 = hud.top_buttons.get_parent().get_global_rect()
	v._check(top_right.end.x <= canvas.x + 0.5 and absf(top_right.end.x - canvas.x) < 1.0 and top_right.position.y <= 20.0, "HUD: utility buttons in the top-right corner")
	var prompt: Rect2 = hud.prompt_label.get_global_rect()
	var boxes := {"top-left": top_left, "top-right": top_right, "hotbar": hotbar, "stick": stick, "prompt": prompt}
	var overlaps: Array[String] = []
	var names := boxes.keys()
	for i in names.size():
		for j in range(i + 1, names.size()):
			if (boxes[names[i]] as Rect2).intersects(boxes[names[j]]):
				overlaps.append("%s/%s" % [names[i], names[j]])
	v._check(overlaps.is_empty(), "HUD: corner clusters, hotbar and prompt never overlap %s" % [overlaps])
	v._check(not ("equipped_label" in hud), "HUD: the equipped-tool pill is gone")
	# the pinned-quest line and its compass follow the quest book (they replaced the objectives list)
	var qh = hud.quest_hud
	v._check(qh != null and hud.get("quest_panel") == null, "HUD: the old objectives panel is gone, the quest line is there")
	scene.service.set_meta("include_test", true)
	var quests_before_hud: Dictionary = (scene.core.get_at("quests", {}) as Dictionary).duplicate(true) # the intro chain runs in a fresh game (Q6)
	var pin_before_hud = scene.core.get_at("profile/flags/pinned_quest", "")
	scene.core.set_at("quests", {})
	scene.core.set_at("profile/flags/pinned_quest", "")
	scene.quest_tracker.refresh_defs()
	qh.settle = 0.0
	qh.refresh(true)
	v._check(not qh.line_visible(), "HUD: no quest, no quest line")
	scene.core.set_at("quests/t_a", {"s": "active", "step": 0, "n": 0, "day": scene.service.day()})
	scene.core.set_at("profile/flags/pinned_quest", "t_a")
	qh.settle = 0.0
	qh.refresh()
	await v._frames(4)
	v._check(qh.line_visible() and qh.line_text() == "Thử A — Nói với Mẹ", "HUD: the pinned quest shows as one line (%s)" % qh.line_text())
	v._check(hud.book_dot.visible, "HUD: the red dot lights on the Sổ tay button when a quest turns up")
	var line_rect: Rect2 = qh.get_node("Line").get_global_rect()
	# the quest card: a title row over the objective row, no wider than LINE_MAX_W plus its right padding
	v._check(line_rect.size.y > 40.0 and line_rect.size.y < 80.0 and line_rect.size.x <= qh.LINE_MAX_W + 10.0, "HUD: the quest line is one two-row card (%s)" % line_rect)
	var comp_rect: Rect2 = qh.compass.get_global_rect() if qh.compass != null and qh.compass.visible else Rect2()
	# W1.8d: the hotbar box is an L-shaped bounding box (the fan hugs the corner),
	# so the quest card is tested against the real touch targets — every disc and
	# the "..." button — not against the empty corner of that box.
	var targets: Array = []
	for sl in ch.slots:
		var tile: Control = sl[0]
		if tile.get_parent() != ch.page:
			targets.append(tile.get_global_rect())
	targets.append(ch.more_button.get_global_rect())
	var quest_boxes := {"line": line_rect, "compass": comp_rect}
	var quest_overlaps: Array[String] = []
	for qn in quest_boxes:
		if (quest_boxes[qn] as Rect2).size == Vector2.ZERO:
			continue
		if (quest_boxes[qn] as Rect2).intersects(boxes["top-left"]) or (quest_boxes[qn] as Rect2).intersects(boxes["top-right"]):
			quest_overlaps.append("%s/corner" % qn)
		for i in targets.size():
			if (quest_boxes[qn] as Rect2).intersects(targets[i]):
				quest_overlaps.append("%s/disc%d" % [qn, i])
	v._check(quest_overlaps.is_empty(), "HUD: the quest line and compass overlap no touch target %s (compass %s)" % [quest_overlaps, comp_rect])
	v._check(qh.compass_state().shown and qh.compass != null and qh.compass.visible, "HUD: the quest compass points at Mẹ (%s)" % [qh.compass_state()])
	# J belongs to Bộc Nhảy Sao once learned; Shift+J always opens the Sổ tay,
	# so the check uses Shift+J (the journal key before the skill is learnt too).
	var jkey := InputEventKey.new()
	jkey.physical_keycode = KEY_J
	jkey.keycode = KEY_J
	jkey.shift_pressed = true
	jkey.pressed = true
	Input.parse_input_event(jkey)
	await v._frames(4)
	v._check(hud.journal_open() and scene.get_tree().paused, "HUD: J opens the Sổ tay and pauses the game")
	v._check(not hud.book_dot.visible, "HUD: opening the Sổ tay clears the red dot")
	await v._capture("godot-journal.png")
	var jup := jkey.duplicate()
	jup.pressed = false
	Input.parse_input_event(jup)
	await v._frames(2)
	Input.parse_input_event(jkey)
	await v._frames(4)
	v._check(not hud.journal_open() and not scene.get_tree().paused, "HUD: J again closes the Sổ tay and resumes the game")
	Input.parse_input_event(jup)
	await v._frames(2)
	scene.core.set_at("quests", quests_before_hud)
	scene.core.set_at("profile/flags/pinned_quest", pin_before_hud)
	scene.service.set_meta("include_test", false)
	scene.quest_tracker.refresh_defs()
	qh.refresh(true)
	# joystick → move actions (same ones WASD feeds)
	var c: Vector2 = stick.get_center()
	scene.dragging = false
	# read-only state for the message: a failed press says whether a button was
	# still held, the stick still grabbed, the game paused or the window unfocused
	var why := "mask %d, pointer %d, paused %s, focused %s, shown %s" % [Input.get_mouse_button_mask(), hud.joystick._pointer, scene.get_tree().paused, DisplayServer.window_is_focused(), hud.joystick.is_visible_in_tree()]
	var yaw_before: float = scene.cam_yaw
	_hud_touch(c + Vector2(0, -50), true)
	await v._frames(2)
	var fwd: float = preload("res://game/MovementInput.gd").strength("move_forward")
	v._check(fwd > 0.6 and Input.get_action_strength("move_back") == 0.0 and is_equal_approx(scene.cam_yaw, yaw_before), "HUD: dragging the stick up presses move_forward (%.2f) without turning the camera (yaw %.3f -> %.3f) [%s]" % [fwd, yaw_before, scene.cam_yaw, why])
	_hud_drag(c + Vector2(55, 0))
	await v._frames(2)
	v._check(preload("res://game/MovementInput.gd").strength("move_right") > 0.6 and preload("res://game/MovementInput.gd").strength("move_forward") < 0.05, "HUD: dragging the stick right presses move_right")
	_hud_touch(c + Vector2(55, 0), false)
	await v._frames(2)
	v._check(not preload("res://game/MovementInput.gd").pressed("move_right") and not preload("res://game/MovementInput.gd").pressed("move_forward"), "HUD: releasing the stick releases the move actions")
	# the stick pushed to its rim sprints (there is no Run button on screen)
	_hud_touch(c + Vector2(0, -60), true)
	await v._frames(2)
	var sprint: bool = Input.is_action_pressed("move_run")
	_hud_touch(c + Vector2(0, -60), false)
	await v._frames(2)
	v._check(sprint and not Input.is_action_pressed("move_run"), "HUD: the stick at its rim holds move_run, releasing it lets go")
	# W1.8d (plan A): the fan is the orb + five 90 px discs; the "..." opens the
	# page with the other nine, so every technique is still reachable.
	var fan_count := 0
	var page_count := 0
	for sl in ch.slots:
		if (sl[0] as Control).get_parent() == ch.page:
			page_count += 1
		else:
			fan_count += 1
	v._check(fan_count == 6 and page_count == 9, "HUD: the fan has the orb + five discs and the page the other nine (%d / %d)" % [fan_count, page_count])
	var smallest := INF
	var fan_lo := Vector2(INF, INF)
	var fan_hi := Vector2(-INF, -INF)
	for sl in ch.slots:
		var tile: Control = sl[0]
		smallest = minf(smallest, tile.hit_radius() * 2.0)
		if tile.get_parent() != ch.page:
			var tr: Rect2 = tile.get_global_rect()
			fan_lo = fan_lo.min(tr.position)
			fan_hi = fan_hi.max(tr.end)
	var fan_box: Vector2 = fan_hi - fan_lo
	v._check(smallest >= 87.5, "HUD: every skill disc is a 45 dp target (smallest %.0f px)" % smallest)
	v._check(ch.more_button.size.x >= 87.5 and ch.more_button.size.y >= 87.5, "HUD: the ... button is a 44 dp target (%.0f px)" % ch.more_button.size.x)
	v._check(fan_box.x <= 300.5 and fan_box.y <= 300.5, "HUD: the skill fan fits 300 x 300 (%.0f x %.0f)" % [fan_box.x, fan_box.y])
	v._check(not ch.get_script().get_script_constant_map().has("SLOT_SIDE"), "HUD: the dead SLOT_SIDE constant is gone")
	v._check(hud.prompt_wants_e("E · Mở rương") and not hud.prompt_wants_e("F • Hái quả") and not hud.prompt_wants_e("Quầy đóng cửa"), "HUD: the E button follows the prompt's key")
	# the page: closed at rest, opens on "...", inside the canvas, clear of
	# Jump / E and the orb, closes on a cast and on a tap outside
	v._check(not ch.page_open(), "HUD: the skill page starts closed")
	ch.more_button.tapped.emit()
	await v._frames(2)
	v._check(ch.page_open(), "HUD: the ... button opens the skill page")
	var page_lo := Vector2(INF, INF)
	var page_hi := Vector2(-INF, -INF)
	var page_shown := 0
	var page_tile: Control = null
	for sl in ch.slots:
		var tile: Control = sl[0]
		if tile.get_parent() != ch.page:
			continue
		if tile.is_visible_in_tree():
			page_shown += 1
		if page_tile == null:
			page_tile = tile
		var pr: Rect2 = tile.get_global_rect()
		page_lo = page_lo.min(pr.position)
		page_hi = page_hi.max(pr.end)
	v._check(page_shown == 9, "HUD: every paged technique shows (%d of 9)" % page_shown)
	var page_rect := Rect2(page_lo, page_hi - page_lo)
	v._check(page_rect.position.x >= 0.0 and page_rect.position.y >= 0.0 and page_rect.end.x <= canvas.x and page_rect.end.y <= canvas.y, "HUD: the skill page is inside the canvas (%s)" % page_rect)
	var jump: Rect2 = hud.jump_button.get_global_rect()
	var interact: Rect2 = hud.interact_button.get_global_rect()
	var orb_centre: Vector2 = ch.orb_centre()
	var orb_rect := Rect2(orb_centre - Vector2.ONE * ch.ORB_R, Vector2.ONE * ch.ORB_R * 2.0)
	v._check(not page_rect.intersects(jump) and not page_rect.intersects(interact), "HUD: the page covers neither Jump nor E")
	v._check(not page_rect.intersects(orb_rect), "HUD: the page leaves the attack orb alone")
	# a cast closes the page (the disc is one-shot; the signal is the wiring)
	v._check(page_tile != null and page_tile.one_shot, "HUD: a page disc casts and closes the page")
	page_tile.used.emit()
	await v._frames(2)
	v._check(not ch.page_open(), "HUD: casting from the page closes it")
	# a tap outside the panel closes it too (the scrim is real input)
	ch.open_page()
	await v._frames(2)
	_hud_push(Vector2(120.0, 300.0), true)
	await v._frames(2)
	_hud_push(Vector2(120.0, 300.0), false)
	await v._frames(2)
	v._check(not ch.page_open(), "HUD: a tap outside the page closes it")
	# hiding the touch controls closes the page as well
	ch.open_page()
	await v._frames(1)
	hud.set_touch_controls_visible(false)
	await v._frames(1)
	v._check(not ch.page_open(), "HUD: hiding the touch controls closes the page")
	hud.set_touch_controls_visible(touch)
	await v._frames(2)
	for i in 90:
		if scene.player.is_on_floor():
			break
		await v._frames(1)
	var ctrl := InputEventKey.new()
	ctrl.physical_keycode = KEY_CTRL
	var c_key := InputEventKey.new()
	c_key.physical_keycode = KEY_C
	v._check(InputMap.event_is_action(ctrl, "act_dive") and InputMap.event_is_action(c_key, "act_dive"), "HUD: Ctrl dodges (act_dive) and C still does")
	hud.map_button.pressed.emit()
	await v._frames(3)
	v._check(hud.map_open() and scene.get_tree().paused, "HUD: the map button opens the 2D map and pauses")
	var mp = hud.map_panel
	var here: Vector2 = Vector2(scene.player.global_position.x, scene.player.global_position.z)
	v._check(mp.screen_to_world(mp.world_to_screen(here)).distance_to(here) < 0.01 and mp.world_to_screen(here).distance_to(mp.size * 0.5) < 1.0, "HUD: the map opens centred on the child")
	await v._capture("godot-map.png")
	mp.close()
	await v._frames(2)
	v._check(not hud.map_open() and not scene.get_tree().paused, "HUD: closing the map resumes the game")
	scene.overview = was_overview
	scene.notify_teleport()
	await v._frames(2)
