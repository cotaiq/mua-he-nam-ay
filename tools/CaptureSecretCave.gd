extends SceneTree
# Hang Bí Mật (game/cave2/SecretCave.gd): the mouth behind the waterfall and
# the inside of floor 1. Windowed, off-screen:
#   godot --position -4000,-4000 --path D:/game --script res://tools/CaptureSecretCave.gd -- [--tag=name] [--only=shot,shot]
# Writes artifacts/cave2/<tag>_<shot>.png and prints what the player stands on.

var tag := "cur"
var only := ""
var hour := 10.0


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


func _place(scene, p: Vector3, heading: float) -> void:
	scene.player.velocity = Vector3.ZERO
	scene.player.global_position = p
	scene.last_safe_pos = p
	scene.heading_angle = heading
	scene.cam_yaw = heading # moving "forward" follows the camera
	scene.notify_teleport()


func _v(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _room(sc, id: String) -> Dictionary:
	for r in sc.meta.rooms:
		if str(r.id) == id:
			return r
	return {}


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": int(hour), "minute": int(fmod(hour, 1.0) * 60.0), "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.clock.free_minute = hour * 60.0
	scene.combat.invulnerable_until = 1e9
	await _wait_ms(5000)
	scene.clock.free_minute = hour * 60.0
	var hud = scene.get_node_or_null("HUD")
	if hud != null:
		hud.visible = false
	var sc = scene.secret_cave
	if sc == null:
		print("CaptureSecretCave: no secret cave (scene.secret_cave == null)")
		quit(1)
		return
	var dir := DirAccess.open("res://artifacts")
	if not dir.dir_exists("cave2"):
		dir.make_dir("cave2")
	# the player walks up to just inside the mouth: does it stay on the cave floor?
	var start: Vector3 = sc.mouth + Vector3(0.0, 0.3, -3.0)
	_place(scene, start, PI)
	await _frames(40)
	var pp: Vector3 = scene.player.global_position
	print("SECRET CAVE player at %s (placed %s), floor %.2f, inside %s, terrain %.2f" % [pp, start, sc.floor_at(pp.x, pp.z), sc.inside(pp), scene.mountains.height(pp.x, pp.z)])
	# walk in from the pool through the falling water, then back out
	for leg in [[sc.mouth + Vector3(0.0, 0.2, 2.2), PI], [sc.mouth + Vector3(0.0, 0.2, -5.0), 0.0]]:
		scene.free_cam = {}
		_place(scene, leg[0], float(leg[1]))
		await _frames(10)
		Input.action_press("move_forward")
		var trace := ""
		var top := -INF
		for k in 14:
			await _frames(10)
			var w: Vector3 = scene.player.global_position
			top = maxf(top, w.y)
			trace += " (%.2f, %.2f)" % [w.z, w.y]
		Input.action_release("move_forward")
		await _frames(5)
		print("SECRET CAVE walk %s: z,y%s | highest %.2f %s" % ["in" if float(leg[1]) > 1.0 else "out", trace, top, "OK" if top < 2.0 else "SNAPPED ONTO THE MOUNTAIN"])
	# the hole's copy of the mountain material follows the valley's dressing
	if sc.hole_mat != null:
		var diff: Array = []
		for u in scene.mountains.material.shader.get_shader_uniform_list():
			var n: String = u.name
			if not n.begins_with("cave_") and scene.mountains.material.get_shader_parameter(n) != sc.hole_mat.get_shader_parameter(n):
				diff.append(n)
		print("SECRET CAVE hole material uniforms out of sync: %d %s (wet_spot %s, forest_span %s)" % [diff.size(), diff, sc.hole_mat.get_shader_parameter("wet_spot"), sc.hole_mat.get_shader_parameter("forest_span")])
	# what else stands in the mouth (meshes whose box holds a point of the sleeve)
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		if not mi.is_visible_in_tree() or mi.mesh == null:
			continue
		var bx: AABB = mi.global_transform * mi.get_aabb()
		for q in [sc.mouth + Vector3(0.0, 0.05, -1.5), sc.mouth + Vector3(0.0, 1.5, -1.0)]:
			if bx.grow(0.05).has_point(q):
				print("SECRET CAVE mouth shared with %s (%s) box %s" % [mi.name, mi.get_path(), bx])
				break
	# the torch
	if not scene.inventory.has("den_pin"):
		scene.inventory.add("den_pin", 1)
	var camp: Vector3 = _v(sc.anchor("camp"))
	var hall: Dictionary = _room(sc, "sanh_lon")
	var hall_c := Vector3(float(hall.c[0]), float(hall.floor), float(hall.c[1]))
	var corridor_a := camp
	var corridor_b := hall_c
	for t in sc.anchor("traps"):
		if str(t.kind) == "boulder":
			corridor_a = _v(t.end)
			corridor_b = _v(t.start)
	var shots := [
		# [name, player pos, heading, cam pos, cam look, torch]
		["pool_wide", start, PI, Vector3(52.0, 16.0, -172.0), Vector3(36.0, 4.0, -214.0), false],
		["mouth_out", start, PI, Vector3(43.0, 3.0, -200.0), Vector3(43.0, 2.0, -214.0), false],
		["mouth_near", start, PI, Vector3(43.3, 1.9, -206.5), Vector3(43.0, 1.8, -215.0), false],
		["mouth_nofall", start, PI, Vector3(44.0, 2.4, -207.0), Vector3(43.0, 1.8, -215.0), false],
		["mouth_nofoam", start, PI, Vector3(43.3, 1.9, -206.5), Vector3(43.0, 1.8, -215.0), false],
		["mouth_sill", sc.mouth + Vector3(0.0, 0.0, -4.0), PI, sc.mouth + Vector3(0.8, 1.6, -0.9), sc.mouth + Vector3(-0.3, 0.2, -5.0), false],
		["mouth_back", sc.mouth + Vector3(0.0, 0.0, -4.0), 0.0, sc.mouth + Vector3(-0.5, 1.5, -3.0), sc.mouth + Vector3(0.3, 0.5, 0.5), false],
		["mouth_in", camp + Vector3(0.0, 0.0, 6.0), 0.0, camp + Vector3(0.0, 1.8, 2.0), sc.mouth + Vector3(0.0, 1.5, 0.0), false],
		["camp", camp + Vector3(0.0, 0.0, 1.0), PI, camp + Vector3(0.0, 1.9, 4.0), camp + Vector3(0.0, 0.8, -5.0), true],
		["lantern", camp + Vector3(0.0, 0.0, 1.0), 0.0, camp + Vector3(-0.3, 1.7, -2.0), _v(sc.anchor("lantern")) + Vector3(0.0, 0.6, 0.0), false],
		["lantern_wide", camp + Vector3(0.0, 0.0, 1.0), 0.0, _v(sc.anchor("lantern")) + Vector3(-0.5, 1.9, 4.5), camp + Vector3(0.5, 0.5, -0.5), false],
		["hall", hall_c + Vector3(0.0, 0.2, 4.0), PI, hall_c + Vector3(0.0, 2.2, 6.0), hall_c + Vector3(0.0, 0.5, -4.0), true],
		["corridor", corridor_a + Vector3(0.0, 0.2, 1.5), PI, corridor_a + Vector3(0.0, 1.9, 4.0), corridor_b + Vector3(0.0, 1.0, 0.0), true],
	]
	# the locked chests (plan 4b M5): in front of c1, c2, c5, c2's room from above,
	# its carved numerals, the decoy props in another room
	if scene.cave_chests != null:
		var cc = scene.cave_chests
		for id in ["c1", "c2", "c3", "c4", "c5"]:
			var cp: Vector3 = cc.chest_pos(id)
			var fr: Vector3 = (cc.chest_node(id) as Node3D).basis * Vector3.BACK
			# the player stands 3.4 m in front (the torch), the camera between him and the chest
			shots.append(["chest_" + id, cp + fr * 3.4, atan2(-fr.x, -fr.z), cp + fr * 2.1 + Vector3(0.0, 1.35, 0.0), cp + Vector3(0.0, 0.25, 0.0), true])
		var kroom: Dictionary = _room(sc, "kho_nho")
		var kc := Vector3(float(kroom.c[0]), float(kroom.floor), float(kroom.c[1]))
		shots.append(["chest_c2_room", kc + Vector3(0.0, 0.2, 2.5), PI, kc + Vector3(0.0, 3.0, 2.6), kc + Vector3(0.0, 0.3, -1.6), true])
		shots.append(["chest_c2_room_low", kc + Vector3(0.0, 0.2, 2.5), PI, kc + Vector3(-0.6, 1.5, 2.9), kc + Vector3(0.4, 0.5, -1.5), true])
		var nums: Array = []
		for n in (cc.recs["c2"].clues as Node).find_children("*", "Label3D", true, false):
			nums.append(n)
		for i in mini(nums.size(), 3):
			var nl: Label3D = nums[i]
			var np: Vector3 = nl.global_position
			var nf: Vector3 = nl.global_transform.basis * Vector3.BACK
			var cam_at := np + nf * 1.5
			var stand := np + nf * 2.4
			if absf(nf.y) > 0.7: # lying on a marker stone
				var away := Vector3(kc.x - np.x, 0.0, kc.z - np.z).normalized()
				cam_at = np + away * 0.9 + Vector3(0.0, 1.2, 0.0)
				stand = np + away * 2.4
			shots.append(["chest_c2_numeral%d" % i, stand, atan2(-nf.x, -nf.z), cam_at, np, true])
		# a bat group (built straight from CaveChests, the seed is left alone)
		var bgrp := Node3D.new()
		cc.add_child(bgrp)
		var bat_at: Vector3 = Vector3(kc.x, sc.floor_at(kc.x, kc.z), kc.z)
		cc._bats(bgrp, bat_at, Vector3.BACK, 3, {"true": true, "prop": "bat", "order": 0, "room": "kho_nho", "at": bat_at})
		shots.append(["chest_c2_bats", bat_at + Vector3(0.0, 0.1, 3.0), PI, bat_at + Vector3(0.0, 1.5, 2.4), bat_at + Vector3(0.0, 2.6, 0.0), true])
		for k in (cc.recs["c2"].clues as Node).find_children("*", "Node3D", true, false):
			if k.has_meta("clue") and not bool(k.get_meta("clue")["true"]):
				var da: Vector3 = k.get_meta("clue").at
				shots.append(["chest_c2_decoys", da + Vector3(0.0, 0.2, 1.0), PI, da + Vector3(0.0, 1.5, 2.2), da + Vector3(0.0, 0.5, 0.0), true])
				break
	for s in shots:
		if only != "" and not (str(s[0]) in only.split(",")):
			continue
		var p: Vector3 = s[1]
		var f: float = sc.floor_at(p.x, p.z)
		if not is_nan(f):
			p.y = f + 0.1
		_place(scene, p, float(s[2]))
		if bool(s[5]):
			scene.equip("den_pin", false)
			scene.cave.flashlight_on = true
		else:
			scene.cave.flashlight_on = false
		# with the falling water hidden, to check the hole and the sleeve
		for nm in ["Waterfall sheet 0", "Waterfall sheet 1", "Waterfall mist"]:
			var wn = scene.scene_root.find_child(nm, true, false)
			if wn != null:
				wn.visible = str(s[0]) != "mouth_nofall"
		var foam_node = scene.scene_root.find_child("Waterfall pool foam", true, false)
		if foam_node != null:
			foam_node.visible = str(s[0]) != "mouth_nofoam"
		scene.free_cam = {"pos": s[3], "look": s[4]}
		await _frames(8)
		await _wait_ms(2500)
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var path := ProjectSettings.globalize_path("res://artifacts/cave2/%s_%s.png" % [tag, s[0]])
		img.save_png(path)
		var q: Vector3 = scene.player.global_position
		print("CAPTURED ", path, " player %s floor %.2f dark %.2f fps=%d" % [q, sc.floor_at(q.x, q.z), sc.darkness_at(s[3]), Engine.get_frames_per_second()])
	# c2's Khóa số xoay panel, open over the cave (plan 4b M5)
	if scene.cave_chests != null and (only == "" or "panel" in only.split(",")):
		var c2p: Vector3 = scene.cave_chests.chest_pos("c2")
		_place(scene, c2p + Vector3(0.0, 0.1, 1.2), 0.0)
		scene.cave.flashlight_on = true
		scene.free_cam = {"pos": c2p + Vector3(0.0, 1.6, 3.2), "look": c2p + Vector3(0.0, 0.3, 0.0)}
		if hud != null:
			hud.visible = true
		scene.puzzle_host.open(scene, "c2")
		await _frames(10)
		await _wait_ms(1200)
		await RenderingServer.frame_post_draw
		var pimg := root.get_texture().get_image()
		var ppath := ProjectSettings.globalize_path("res://artifacts/cave2/%s_panel.png" % tag)
		pimg.save_png(ppath)
		print("CAPTURED ", ppath, " panel open ", scene.puzzle_host.is_open(), " paused ", paused)
		scene.puzzle_host.close()
		await _frames(3)
		if hud != null:
			hud.visible = false
	# the traps: the player steps on each plate, the camera watches
	var trap_shots := {
		# id: [trap id, wait s, cam offset from the plate, look offset, torch, heading]
		"boulder": ["da_lan", 1.5, Vector3(-0.3, 1.5, 6.0), Vector3(0.6, 1.5, -12.0), true, PI],
		"boulder_late": ["da_lan", 4.0, Vector3(-0.3, 1.5, 6.0), Vector3(0.6, 1.5, -12.0), true, PI],
		"net": ["luoi", 3.0, Vector3(-2.2, 1.6, 2.6), Vector3(0.0, 1.2, 0.0), true, PI],
		"darts": ["phi_tieu", 0.9, Vector3(2.6, 1.8, 2.4), Vector3(-0.9, 1.7, 0.0), true, -PI * 0.5],
		"bats": ["doi", 2.0, Vector3(0.0, 1.9, 3.5), Vector3(0.0, 1.4, 0.0), false, PI],
	}
	for key in trap_shots:
		if only != "" and not (str(key) in only.split(",")):
			continue
		var ts: Array = trap_shots[key]
		var trap: Dictionary = {}
		for t in sc.anchor("traps"):
			if str(t.id) == str(ts[0]):
				trap = t
		if trap.is_empty():
			continue
		var plate := _v(trap.trigger)
		var f2: float = sc.floor_at(plate.x, plate.z)
		var stand := Vector3(plate.x, (f2 if not is_nan(f2) else plate.y) + 0.1, plate.z)
		# a fresh trap each time: let every one rest again
		for rec in sc.traps.recs:
			rec.last_fire = -1000.0
			rec.state = "idle"
		scene.movement_locked = false
		scene.cave.flashlight_on = false
		_place(scene, stand + Vector3(0.0, 0.0, 4.0), float(ts[5]))
		scene.free_cam = {"pos": stand + Vector3(0.0, 1.5, 9.0), "look": stand}
		await _frames(6)
		if bool(ts[4]):
			scene.equip("den_pin", false)
			scene.cave.flashlight_on = true
		_place(scene, stand, float(ts[5]))
		scene.free_cam = {"pos": stand + ts[2], "look": stand + ts[3]}
		var hp0: float = scene.stats.hp
		var stam0: float = scene.stats.stamina
		if key == "darts" or key == "boulder_late":
			scene.combat.invulnerable_until = 0.0 # take the hit for real: hp and knock-back are printed
		if key == "darts":
			# the darts live a fraction of a second: shoot on the first frame one is in the air
			var t0 := Time.get_ticks_msec()
			while sc.traps._darts.is_empty() and Time.get_ticks_msec() - t0 < 4000:
				await process_frame
		else:
			await _wait_ms(int(float(ts[1]) * 1000.0))
		await RenderingServer.frame_post_draw
		var timg := root.get_texture().get_image()
		var tpath := ProjectSettings.globalize_path("res://artifacts/cave2/%s_trap_%s.png" % [tag, key])
		timg.save_png(tpath)
		var tstate := ""
		for rec in sc.traps.recs:
			if rec.has("node") and is_instance_valid(rec.node):
				tstate += " [%s node %s]" % [rec.data.id, rec.node.get_class()]
		for rec in sc.traps.recs:
			tstate += " %s:%s" % [rec.data.id, rec.state]
		print("TRAP ", key, ": hp %.1f -> %.1f, stamina %.1f -> %.1f, darts in the air %d" % [hp0, scene.stats.hp, stam0, scene.stats.stamina, sc.traps._darts.size()])
		scene.combat.invulnerable_until = 1e9
		scene.stats.hp = scene.stats.max_hp()
		scene.stats.stamina = 100.0
		print("CAPTURED ", tpath, " player %s locked %s traps%s" % [scene.player.global_position, scene.movement_locked, tstate])
		scene.movement_locked = false
		await _wait_ms(400)
	print("CaptureSecretCave: done")
	quit(0)
