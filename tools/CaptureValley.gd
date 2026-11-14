extends SceneTree
# Aerial views of the valley (village, school, waterfall, river, mountains,
# the outer ring) for the landscape pass. Windowed, off-screen:
#   godot --position -4000,-4000 --path D:/game --script res://tools/CaptureValley.gd -- [--tag=name] [--only=shot]
# Writes artifacts/valley/<tag>_<shot>.png.

var tag := "cur"
var only := ""
var hour := 9.5

const SHOTS := {
	# like the reference: high over the south, looking north up the valley
	"south_high": [Vector3(-10.0, 230.0, 330.0), Vector3(0.0, 20.0, -170.0)],
	"south_mid": [Vector3(-40.0, 110.0, 150.0), Vector3(0.0, 5.0, -120.0)],
	"waterfall": [Vector3(20.0, 80.0, -120.0), Vector3(30.0, 25.0, -330.0)],
	"east": [Vector3(300.0, 170.0, -40.0), Vector3(-40.0, 10.0, -120.0)],
	"west": [Vector3(-320.0, 160.0, -60.0), Vector3(0.0, 10.0, -100.0)],
	"overview": [Vector3(0.0, 650.0, 700.0), Vector3(0.0, 0.0, -250.0)],
	"ground": [Vector3(-8.0, 3.0, 22.0), Vector3(-5.0, 6.0, -80.0)],
	"plain_n": [Vector3(0.0, 140.0, -420.0), Vector3(0.0, 0.0, -800.0)],
	"plain_w": [Vector3(-450.0, 120.0, -100.0), Vector3(-850.0, 0.0, -220.0)],
	"summit": [Vector3(60.0, 75.0, -300.0), Vector3(-200.0, 30.0, -1200.0)],
}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tag="):
			tag = a.substr(6)
		elif a.begins_with("--only="):
			only = a.substr(7)
		elif a.begins_with("--hour="):
			hour = float(a.substr(7))
	call_deferred("_run")


func _frames(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame


func _wait_ms(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": int(hour), "minute": int(fmod(hour, 1.0) * 60.0), "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.clock.free_minute = hour * 60.0 # the player's settings may run the free clock
	scene.combat.invulnerable_until = 1e9
	await _wait_ms(6000)
	scene.clock.free_minute = hour * 60.0
	var hud = scene.get_node_or_null("HUD")
	if hud != null:
		hud.visible = false
	var dir := DirAccess.open("res://artifacts")
	if not dir.dir_exists("valley"):
		dir.make_dir("valley")
	var shots := SHOTS.duplicate()
	var sheet := scene.scene_root.find_child("Waterfall sheet 0", true, false) as Node3D
	if sheet != null:
		var b := sheet.global_position
		var fwd := sheet.global_transform.basis.z.normalized()
		shots["fall_front"] = [b + fwd * 55.0 + Vector3(0.0, 14.0, 0.0), b + Vector3(0.0, 14.0, 0.0)]
		shots["fall_close"] = [b + fwd * 22.0 + Vector3(4.0, 4.0, 0.0), b + Vector3(0.0, 8.0, 0.0)]
		shots["fall_high"] = [b + fwd * 130.0 + Vector3(-30.0, 70.0, 0.0), b + Vector3(0.0, 10.0, 0.0)]
	var mt = scene.mountains
	if mt != null and mt.ok and mt.trail.size() > 20:
		var a: Vector3 = mt.trail[int(mt.trail.size() * 0.45)]
		var b: Vector3 = mt.trail[int(mt.trail.size() * 0.45) + 8]
		shots["trail"] = [a + Vector3(0.0, 1.7, 0.0), b + Vector3(0.0, 1.5, 0.0)]
		shots["trail_side"] = [a + Vector3(0.0, 1.7, 0.0), a + (b - a).rotated(Vector3.UP, 1.3) + Vector3(0.0, 1.0, 0.0)]
	for key in shots:
		if only != "" and not (key in only.split(",")):
			continue
		var s: Array = shots[key]
		scene.free_cam = {"pos": s[0], "look": s[1]}
		await _frames(6)
		await _wait_ms(2500)
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var path := ProjectSettings.globalize_path("res://artifacts/valley/%s_%s.png" % [tag, key])
		img.save_png(path)
		print("CAPTURED ", path, " fps=", Engine.get_frames_per_second())
	print("CaptureValley: done")
	quit(0)
