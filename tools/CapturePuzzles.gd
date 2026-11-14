extends SceneTree
# Plan 4b M4, checked on screen: the four chest mini-games inside their PuzzlePanel
# frame, on a grey backdrop, PNGs to artifacts/puzzle/<kind>.png (plus a second
# state for some: the solved pipes, the bells mid-answer ...). With --world it
# loads Main.tscn instead and shows a chest through a real PuzzleHost over the
# game's HUD (a puzzle, and the "Hòm đang khóa" toast of a locked chest).
# Must run WITHOUT --headless; keep the window off the user's screen:
#   godot --position -4000,-4000 --resolution 1280x720 --path . --script res://tools/CapturePuzzles.gd [-- --world] [--tag=hd]
# (--resolution 1920x1080 for the big size; --tag adds a suffix to the file names.)

const ChestActions = preload("res://game/core/actions/ChestActions.gd")
const PuzzleRules = preload("res://game/core/PuzzleRules.gd")
const PuzzlePanel = preload("res://game/puzzle/PuzzlePanel.gd")
const PuzzleHost = preload("res://game/puzzle/PuzzleHost.gd")
const KhoaSoScene = preload("res://game/puzzle/KhoaSoScene.gd")
const CanhNhipScene = preload("res://game/puzzle/CanhNhipScene.gd")
const ChuongDaScene = preload("res://game/puzzle/ChuongDaScene.gd")
const NoiOngScene = preload("res://game/puzzle/NoiOngScene.gd")

var _tag := ""
var _world := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--world":
			_world = true
		elif a.begins_with("--tag="):
			_tag = "_" + a.substr(6)
	call_deferred("_run")


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _grab(name: String) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var dir := DirAccess.open("res://artifacts")
	if dir != null and not dir.dir_exists("puzzle"):
		dir.make_dir("puzzle")
	var path := ProjectSettings.globalize_path("res://artifacts/puzzle/%s%s.png" % [name, _tag])
	print("CAPTURED ", path, " ", image.get_size(), " ok=", image.save_png(path) == OK)


func _run() -> void:
	if _world:
		await _run_world()
	else:
		await _run_frames()
	quit()


func _backdrop() -> Control:
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color(0.42, 0.44, 0.43)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	return bg


func _panel(kind_name: String, tier: String, scene: Control, parent: Node) -> Control:
	var panel: Control = PuzzlePanel.new()
	panel.setup(kind_name, tier, "")
	panel.set_content(scene)
	parent.add_child(panel)
	return panel


func _puzzle(kind: String, tier: String, part: int) -> Array:
	var full := PuzzleRules.generate(kind, tier, ["shot", kind, part])
	return [full, ChestActions.public_puzzle(full)]


func _run_frames() -> void:
	var bg := _backdrop()
	# 1. khoa so, the rare tier (5 wheels, 2 decoy clues), some wheels turned
	var m := _puzzle("khoa_so", "hiem", 1)
	var ks: Control = KhoaSoScene.new()
	ks.setup(m[1])
	var panel := _panel("Khóa số xoay", "hiem", ks, bg)
	ks.handle_event(_key(KEY_UP))
	ks.handle_event(_key(KEY_UP))
	ks.handle_event(_key(KEY_UP))
	ks.handle_event(_key(KEY_RIGHT))
	ks.handle_event(_key(KEY_DOWN))
	await _frames(3)
	await _grab("khoa_so")
	panel.close()
	await _frames(2)
	# 2. canh nhip, the good tier (4 pins): two set, the needle running
	m = _puzzle("canh_nhip", "tot", 1)
	var cn: Control = CanhNhipScene.new()
	cn.setup(m[1])
	panel = _panel("Khóa ổ canh nhịp", "tot", cn, bg)
	for i in 2:
		cn.set_needle(float(m[0].marks[i]))
		cn.stop()
	cn.set_needle(0.3)
	await _frames(4)
	await _grab("canh_nhip")
	# a miss: the bar shakes and shows the message
	cn.set_needle(0.5 if absf(float(m[0].marks[2]) - 0.5) > 0.2 else 0.9)
	cn.stop()
	cn.advance(0.05)
	panel.set_status("Trượt rồi! Thử lại chốt này.", "warn")
	await _frames(2)
	await _grab("canh_nhip_miss")
	panel.close()
	await _frames(2)
	# 3. chuong da, the rare tier (6 bells, 8 notes): a bell glowing while it plays, then mid-answer
	m = _puzzle("chuong_da", "hiem", 1)
	var cd: Control = ChuongDaScene.new()
	cd.setup(m[1])
	panel = _panel("Chuông đá nhớ nhịp", "hiem", cd, bg)
	await _frames(2)
	cd.advance(0.6 + 0.6 * 2 + 0.1)   # third note lit
	await _grab("chuong_da_listen")
	cd.skip_listen()
	cd.press(int(m[0]._sequence[0]))
	cd.press(int(m[0]._sequence[1]))
	cd.advance(0.05)
	await _grab("chuong_da")
	panel.close()
	await _frames(2)
	# 4. noi ong, the rare tier (6x6): the start, then solved
	m = _puzzle("noi_ong", "hiem", 1)
	var no: Control = NoiOngScene.new()
	no.setup(m[1])
	panel = _panel("Nối ống dẫn nước", "hiem", no, bg)
	await _frames(3)
	await _grab("noi_ong_start")
	# turn the pieces along the way one by one until the water is through
	var sol: Array = m[0]._solution
	var half := true
	for i in sol.size():
		for k in int(sol[i]):
			no.click_cell(i, MOUSE_BUTTON_LEFT)
		if half and i > sol.size() / 2:
			half = false
			no.advance(0.4)
			await _frames(2)
			await _grab("noi_ong_partial")
	no.advance(1.5)
	await _frames(2)
	panel.set_status("Nước đã thông!", "good")
	await _grab("noi_ong")
	panel.close()
	await _frames(2)
	# the small pipes grid (4x4)
	m = _puzzle("noi_ong", "thuong", 2)
	no = NoiOngScene.new()
	no.setup(m[1])
	panel = _panel("Nối ống dẫn nước", "thuong", no, bg)
	await _frames(3)
	await _grab("noi_ong_small")
	panel.close()


func _key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	return e


func _run_world() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 4000:
		await process_frame
	var host: Node = PuzzleHost.new()
	scene.add_child(host)
	# a locked chest first: the toast
	var now := int(scene.service.now.call())
	scene.core.set_at("profile/flags/chests/c1", {"opened": false, "attempt": 1, "locked_until": now + 45})
	await host.open(scene, "c1")
	await _frames(6)
	await _grab("world_locked_toast")
	# then a chest that opens: the pipes over the real HUD
	scene.core.set_at("profile/flags/chests/c1", {"opened": false, "attempt": 0, "locked_until": 0})
	await host.open(scene, "c5")
	await _frames(6)
	print("PUZZLE open=", host.is_open(), " paused=", paused)
	await _grab("world_noi_ong")
	host.close()
	await _frames(3)
	print("PUZZLE closed, paused=", paused)
	await host.open(scene, "c4")
	await _frames(6)
	await _grab("world_canh_nhip")
	host.close()
