extends "res://tools/CaptureWorld.gd"
# tools/CaptureHud.gd — the game screen with its HUD as the player sees it
# (no free camera), the child standing in the shallows of the east beach at
# 10:00 → artifacts/ui/hud_<tag>.png. For comparing the HUD with a picture.
# --ref stages the reference picture's state (artifacts/ui/hud_ref.png): the
# camera looking down over open sea, level 20, 287 xu, 4 fruit, every
# technique learnt and its quest card text.
#   godot --position -4000,-4000 --resolution 1920x1080 --path D:/game --script res://tools/CaptureHud.gd -- --fresh --no-opening --no-forest --no-clouds [--tag=x] [--ref]

var tag := "now"
var ref := false


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tag="):
			tag = a.substr(6)
		if a == "--ref":
			ref = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/ui"))
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(30)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.clock.free_minute = 600.0
	scene.realism.apply_quality(2)
	scene.player.global_position = Vector3(1290.0, 2.0, 175.0)
	scene.notify_teleport()
	await _settle_at(scene, 1290.0, 175.0, 30000)
	if ref:
		await _frames(60)
		root.get_viewport().get_texture().get_image().save_png("res://artifacts/ui/hud_%s_plain.png" % tag) # a fresh game: most techniques locked
		await _stage_reference(scene)
	await _frames(120)
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("res://artifacts/ui/hud_%s.png" % tag)
	print("SHOT hud ", img.get_size())
	quit(0)


func _stage_reference(scene) -> void:
	# face the open sea, looking down on the water like the picture
	var oc = scene.world_ocean
	var p: Vector3 = scene.player.global_position
	var sea := Vector2.ZERO
	for k in 32:
		var d := Vector2.from_angle(k * TAU / 32.0)
		var q := Vector2(p.x, p.z) + d * 120.0
		if oc != null and oc.is_sea(q.x, q.y):
			sea += d
	if sea.length() > 0.01:
		var want := sea.angle()
		for i in 3:
			await _frames(4)
			var f: Vector3 = -scene.camera.global_transform.basis.z
			var have := Vector2(f.x, f.z).angle()
			scene.cam_yaw -= wrapf(want - have, -PI, PI)
	scene.cam_pitch = 0.62
	var s = scene.stats
	s.level = 20
	s.hp = s.max_hp()
	scene.inventory.coins = 287
	scene.fruit_taken = 4
	var defs: Dictionary = preload("res://game/Skills.gd").DEFS
	for entry in scene.get_node("HUD").combat_hud.slots:
		if defs.has(str(entry[2])) and str(entry[2]) != "whirlwind": # not in the picture
			scene.skills.ranks[str(entry[2])] = maxi(1, int(scene.skills.ranks.get(str(entry[2]), 0)))
	scene.inventory.add("quat_ba_tieu", 1) # the fan disc
	var qh = scene.get_node("HUD").quest_hud
	qh.set_process(false)
	qh._panel.visible = true
	qh._text.text = "Làm xong một việc"
	qh._objective.text = "Làm xong việc đã nhận ở bảng tin"
	qh._secondary.visible = false
	qh._layout_cards()
	if qh.compass != null:
		qh.compass.visible = false
