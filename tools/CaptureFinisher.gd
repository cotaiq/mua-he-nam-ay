extends "res://tools/CaptureWorld.gd"
# Plan 5b V3, checked on screen: the finishing blow on a pickpocket. One into
# water (it sails over the bank and lands in the pond: splash, "TOM!"), one
# without any soft spot (it just sits dazed where it stood). Prints the time
# scale and camera offset while the effect runs, and that both are back to
# normal afterwards. PNGs to artifacts/world/finisher_*.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureFinisher.gd -- --fresh


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


var _scene = null


# SDFGI is switched off for a camera jump and rebuilt a few frames after: until
# the rebuild has filled in, every shadow is black and the frame reads as "much
# darker". The capture waits for it so a darker frame means a real problem.
func _gi_settle(extra := 2.5) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 15000:
		var rl = _scene.realism
		if rl._gi_resume_frame < 0 and not rl._gi_settling:
			break
		await process_frame
	await _wait_s(extra)
	print("FINISHER gi settled: ", _gi_state())


func _gi_state() -> String:
	var rl = _scene.realism
	return "sdfgi=%s resume_frame=%d frame=%d settling=%s" % [rl.env.sdfgi_enabled, rl._gi_resume_frame, Engine.get_frames_drawn(), rl._gi_settling]


func _grab(name: String) -> void:
	print("FINISHER grab ", name, " ", _gi_state(), " time_scale=", Engine.time_scale)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://artifacts/world/%s.png" % name)
	print("CAPTURED ", path, " ok=", image.save_png(path) == OK)


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_scene = scene
	await _frames(12)
	scene.combat.invulnerable_until = 1e9
	for n in scene.find_children("", "CanvasLayer", true, false):
		n.visible = false
	await _wait_s(4.0)
	var p0: Vector3 = scene.player.global_position
	var SL = preload("res://game/combat_fx/SoftLanding.gd")
	var dr = scene.valley_dressing
	# a bank spot from which SoftLanding (with the real physics rays) finds water
	var dir := Vector3.ZERO
	var bank := Vector3.INF
	var soft := {}
	var tried := 0
	var r := 3.0
	while r < 90.0 and bank == Vector3.INF:
		for i in 36:
			var a := TAU * float(i) / 36.0
			var w := p0 + Vector3(cos(a), 0.0, sin(a)) * r
			if not dr.is_water(w.x, w.z):
				continue
			for k in 8:
				var dd := Vector3(cos(TAU * k / 8.0), 0.0, sin(TAU * k / 8.0))
				var b := w
				var n := 0
				while dr.is_water(b.x, b.z) and n < 60:
					b -= dd * 0.5
					n += 1
				if n >= 60 or n < 1:
					continue
				var t_try := b - dd * 2.5
				t_try.y = scene._ground_height(t_try.x, t_try.z)
				if dr.is_water(t_try.x, t_try.z):
					continue
				tried += 1
				var res: Dictionary = SL.find(scene, t_try, dd)
				if not res.is_empty() and str(res.kind) == "ao":
					dir = dd
					bank = b
					soft = res
					break
			if bank != Vector3.INF:
				break
		r += 3.0
	print("FINISHER candidates tried: ", tried, " -> bank ", bank, " dir ", dir, " soft ", soft)
	if bank == Vector3.INF:
		print("FINISHER no water spot with a clear path near the spawn")
		quit(1)
		return
	var t_pos := bank - dir * 2.5
	t_pos.y = scene._ground_height(t_pos.x, t_pos.z)
	print("FINISHER bank ground=", scene._ground_height(bank.x, bank.z), " landing ground=", scene._ground_height(soft.pos.x, soft.pos.z), " surface=", soft.surface, " fishing.water_height=", scene.fishing.water_height(soft.pos.x, soft.pos.z))
	scene.player.position = t_pos - dir * 1.4 + Vector3(0.0, 1.0, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await _frames(20)
	var e = scene.enemies.spawn("thief", t_pos)
	await _frames(6)
	soft = SL.find(scene, e.global_position, dir)
	print("FINISHER soft landing: ", soft)
	var perp := Vector3(-dir.z, 0.0, dir.x)
	var mid := t_pos + dir * 3.0
	var look := mid + Vector3(0.0, 1.2, 0.0)
	var cam := mid + perp * 6.5 + Vector3(0.0, 2.2, 0.0)
	scene.free_cam = _safe_cam(scene, cam, look)
	await _frames(6)
	await _gi_settle()
	await _grab("finisher_pond_0_before")
	scene.combat._apply(e, 999.0, dir * 4.0, {"stick": true})
	var fin = scene.combat._finisher
	var t0 := Time.get_ticks_msec()
	var k := 0
	var max_off := 0.0
	var min_scale := 9.0
	var landed_at := -1
	while Time.get_ticks_msec() - t0 < 12000:
		await process_frame
		var cam3: Camera3D = scene.camera
		max_off = maxf(max_off, maxf(absf(cam3.h_offset), absf(cam3.v_offset)))
		min_scale = minf(min_scale, Engine.time_scale)
		var high: float = e.visual.position.y
		var flying: bool = not fin._flights.is_empty()
		if k == 0 and flying and Time.get_ticks_msec() - t0 >= 120:
			print("FINISHER takeoff t=", Time.get_ticks_msec() - t0, "ms scale=", Engine.time_scale, " off=", cam3.h_offset, ",", cam3.v_offset, " lift=", high)
			await _grab("finisher_pond_1_takeoff")
			k = 1
		elif k == 1 and flying and high > 2.2:
			print("FINISHER midair t=", Time.get_ticks_msec() - t0, "ms scale=", Engine.time_scale, " lift=", high, " crook logical=", e.global_position)
			await _grab("finisher_pond_2_midair")
			k = 2
		elif k >= 1 and not flying and landed_at < 0:
			landed_at = Time.get_ticks_msec()
			print("FINISHER landed t=", landed_at - t0, "ms scale=", Engine.time_scale)
			await _wait_s(0.1)
			await _grab("finisher_pond_3_landed")
			await _wait_s(0.3)
			await _grab("finisher_pond_3b_splash")
			await _wait_s(0.9)
			await _grab("finisher_pond_4_settled")
			# the player walks to the bank: the tie prompt must show
			scene.player.position = bank - dir * 0.2 + Vector3(0.0, 1.0, 0.0)
			scene.player.velocity = Vector3.ZERO
			scene.notify_teleport()
			await _frames(4)
			print("FINISHER tie prompt from the bank: '", scene.police.prompt(), "' crook state_time=", e.state_time, " dist=", Vector2(scene.player.global_position.x - e.global_position.x, scene.player.global_position.z - e.global_position.z).length())
			break
	print("FINISHER pond: max camera offset=", max_off, " min time_scale=", min_scale, " end scale=", Engine.time_scale, " end off=", scene.camera.h_offset, " state=", e.state, " (STUNNED=", e.State.STUNNED, ") crook=", e.global_position, " prompt='", scene.police.prompt(), "'")

	# ---- no soft spot: the other way, away from the water
	e.release_arrested()
	scene.player.position = p0 + Vector3(0.0, 1.0, 0.0)
	var back := -dir
	var s2 := p0 + back * 30.0
	s2.y = scene._ground_height(s2.x, s2.z)
	var tries := 0
	while tries < 12:
		var chk: Dictionary = preload("res://game/combat_fx/SoftLanding.gd").find(scene, s2, back)
		if chk.is_empty():
			break
		s2 += back * 8.0
		s2.y = scene._ground_height(s2.x, s2.z)
		tries += 1
	scene.player.position = s2 - back * 1.4 + Vector3(0.0, 1.0, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await _frames(20)
	var e2 = scene.enemies.spawn("thief", s2)
	await _frames(6)
	print("FINISHER dry soft landing: ", preload("res://game/combat_fx/SoftLanding.gd").find(scene, e2.global_position, back))
	var perp2 := Vector3(-back.z, 0.0, back.x)
	var look2 := s2 + Vector3(0.0, 1.0, 0.0)
	scene.free_cam = _safe_cam(scene, s2 + perp2 * 6.0 + Vector3(0.0, 2.0, 0.0), look2)
	await _frames(6)
	await _gi_settle()
	scene.combat._apply(e2, 999.0, back * 4.0, {"stick": true})
	await _wait_s(0.08)
	await _grab("finisher_dry_1_hit")
	await _wait_s(1.4)
	print("FINISHER dry: scale=", Engine.time_scale, " state=", e2.state, " pos moved=", (e2.global_position - s2).length())
	await _grab("finisher_dry_2_after")

	# ---- a haystack: the thief is thrown at the stack behind Nha em
	e2.release_arrested()
	if scene.home == null:
		print("FINISHER no home lot: haystack shot skipped")
		quit(0)
		return
	var hay: Vector3 = SL.haystack_centre()
	var hd := Vector3(1.0, 0.0, 0.0)
	var h_from := hay - hd * 7.0
	h_from.y = scene._ground_height(h_from.x, h_from.z)
	scene.player.position = h_from - hd * 1.4 + Vector3(0.0, 1.0, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await _frames(20)
	var e3 = scene.enemies.spawn("thief", h_from)
	await _frames(6)
	var soft3: Dictionary = SL.find(scene, e3.global_position, hd)
	print("FINISHER haystack soft landing: ", soft3)
	var hperp := Vector3(-hd.z, 0.0, hd.x)
	var hmid := h_from + hd * 4.0
	scene.free_cam = _safe_cam(scene, hmid + hperp * 7.0 + Vector3(0.0, 2.2, 0.0), hmid + Vector3(0.0, 1.0, 0.0))
	await _frames(6)
	await _gi_settle()
	await _grab("finisher_hay_0_before")
	scene.combat._apply(e3, 999.0, hd * 4.0, {"stick": true})
	var fin3 = scene.combat._finisher
	var th := Time.get_ticks_msec()
	var hl := -1
	while Time.get_ticks_msec() - th < 12000:
		await process_frame
		if fin3._flights.is_empty() and hl < 0 and Time.get_ticks_msec() - th > 200:
			hl = Time.get_ticks_msec()
			await _wait_s(0.1)
			await _grab("finisher_hay_1_landed")
			await _wait_s(0.35)
			await _grab("finisher_hay_2_straw")
			await _wait_s(1.0)
			await _grab("finisher_hay_3_settled")
			break
	print("FINISHER haystack: crook=", e3.global_position, " state=", e3.state, " scale=", Engine.time_scale)
	quit(0)
