extends SceneTree
# Frame-time probe for the village crowd (NPC life task): pins the clock,
# holds a busy camera over the village and reports the mean frame time,
# the physics/process script time and the FPS.
# godot --position -4000,-4000 --path . --script res://tools/PerfNpc.gd -- [HH:MM] [view]

const VIEWS := {
	"village": [Vector3(-30.0, 9.0, 44.0), Vector3(-28.0, 0.0, 8.0)],
	"shops": [Vector3(-26.0, 3.0, 31.0), Vector3(-26.0, 1.0, 19.0)],
	"school": [Vector3(-20.0, 5.0, -30.0), Vector3(-20.0, 0.0, -60.0)],
}


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var hm := (args[0] if args.size() > 0 else "10:00").split(":")
	var view := args[1] if args.size() > 1 else "village"
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": int(hm[0]), "minute": int(hm[1]) if hm.size() > 1 else 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e12
	await _frames(30)
	var v: Array = VIEWS.get(view, VIEWS.village)
	scene.player.position = Vector3(v[1].x + 1.0, 0.5, v[1].z + 6.0)
	scene.notify_teleport()
	scene.free_cam = {"pos": v[0], "look": v[1]}
	await _frames(240)
	var t0 := Time.get_ticks_usec()
	var phys := 0.0
	var proc := 0.0
	var n := 300
	for i in n:
		await process_frame
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		proc += Performance.get_monitor(Performance.TIME_PROCESS)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0 / float(n)
	print("PERF %s %s: frame %.2f ms (%.0f fps), physics %.2f ms, process %.2f ms, engine fps %.0f, people %d" % [view, ":".join(hm), ms, 1000.0 / ms, phys / n * 1000.0, proc / n * 1000.0, Engine.get_frames_per_second(), scene.people.size()])
	# the people update alone, called directly (script cost, no render noise)
	var t1 := Time.get_ticks_usec()
	for i in 200:
		scene._update_life(1.0 / 60.0, scene.elapsed + float(i) / 60.0)
	print("PERF _update_life: %.3f ms per call" % [float(Time.get_ticks_usec() - t1) / 1000.0 / 200.0])
	if scene.get("npc_life") != null:
		var t3 := Time.get_ticks_usec()
		for i in 200:
			scene.npc_life.update(1.0 / 60.0)
		print("PERF npc_life.update: %.3f ms per call (%d NPCs)" % [float(Time.get_ticks_usec() - t3) / 1000.0 / 200.0, scene.npc_life.npcs.size()])
		var pr = scene.npc_life.get("prof")
		if pr != null and pr.get("frames", 0) > 0:
			var parts := []
			for k in pr:
				if k != "frames":
					parts.append("%s %.3f" % [k, float(pr[k]) / 1000.0 / float(pr.frames)])
			print("PERF npc_life parts (ms/frame): ", ", ".join(parts))
		var lods := [0, 0, 0, 0]
		for nn in scene.npc_life.npcs:
			lods[3 if nn.mode == "hidden" else int(nn.lod)] += 1
		print("PERF npc lod near/mid/far/hidden: ", lods)
	if scene.get("vehicles") != null:
		var t4 := Time.get_ticks_usec()
		for i in 200:
			scene.vehicles.update(1.0 / 60.0)
		print("PERF vehicles.update: %.3f ms per call" % [float(Time.get_ticks_usec() - t4) / 1000.0 / 200.0])
	# the same scene with the old fixed-loop people update (npc_life off) for
	# comparison: its _update_life plus every rig's animation ticked each frame
	if scene.get("npc_life") != null and "compare" in OS.get_cmdline_user_args():
		var life = scene.npc_life
		var t5 := Time.get_ticks_usec()
		for i in 200:
			scene._update_life(1.0 / 60.0, scene.elapsed + float(i) / 60.0)
		var new_ms := float(Time.get_ticks_usec() - t5) / 1000.0 / 200.0
		scene.npc_life = null
		var aps: Array = []
		for body in scene.realism.rigs:
			var ap = scene.realism.rigs[body].get("anim")
			if ap != null:
				aps.append(ap)
		var t6 := Time.get_ticks_usec()
		for i in 200:
			scene._update_life(1.0 / 60.0, scene.elapsed + float(i) / 60.0)
			for ap in aps:
				ap.advance(1.0 / 60.0)
		var old_ms := float(Time.get_ticks_usec() - t6) / 1000.0 / 200.0
		scene.npc_life = life
		print("PERF compare: new _update_life (people + LOD animation) %.3f ms vs old fixed loop + all %d rigs animated %.3f ms" % [new_ms, aps.size(), old_ms])
	# the rigs' animation players, advanced by hand (what the idle tick costs)
	var players: Array = []
	for body in scene.realism.rigs:
		var ap = scene.realism.rigs[body].get("anim")
		if ap != null:
			players.append(ap)
	var t2 := Time.get_ticks_usec()
	for i in 60:
		for ap in players:
			ap.advance(1.0 / 60.0)
	print("PERF animation: %d players, %.3f ms per frame" % [players.size(), float(Time.get_ticks_usec() - t2) / 1000.0 / 60.0])
	quit()
