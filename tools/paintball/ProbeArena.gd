extends SceneTree
# tools/paintball/ProbeArena.gd — runs bot-only paintball matches on the bare
# field (no village) and prints what the bots do: stuck events, hits, who
# won, how long a match took. Headless:
#   godot --headless --path D:/game --script res://tools/paintball/ProbeArena.gd -- [mode=loai] [diff=vua] [n=1] [secs=180] [trace=1]

const PaintballArena = preload("res://game/life/activities/paintball/PaintballArena.gd")


class FakeGame extends Node3D:
	var player: CharacterBody3D
	var cam_yaw := 0.0
	var heading_angle := 0.0
	var movement_locked := false
	func _ground_height(_x: float, _z: float) -> float:
		return 0.0
	func _ready() -> void:
		# the village's terrain collider stands in as a flat floor
		var floor_body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		cs.shape = WorldBoundaryShape3D.new()
		floor_body.add_child(cs)
		add_child(floor_body)


func _initialize() -> void:
	_run.call_deferred()


func _arg(k: String, d: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(k + "="):
			return a.substr(k.length() + 1)
	return d


func _run() -> void:
	var mode := _arg("mode", "loai")
	var diff := _arg("diff", "vua")
	var n := int(_arg("n", "1"))
	var secs := float(_arg("secs", "200"))
	var trace := _arg("trace", "0") == "1"
	var wins := [0, 0, 0]
	for k in n:
		var g := FakeGame.new()
		root.add_child(g)
		await process_frame
		g.player = CharacterBody3D.new()
		g.add_child(g.player)
		g.player.global_position = Vector3(40, 0, -60)
		var a = PaintballArena.new()
		g.add_child(a)
		a.game = g
		a.include_player = false
		a.setup_at(Vector3(89, 0, -87), Vector3(65.3, 0, -85.8))
		await physics_frame
		await physics_frame
		a.start(mode, diff)
		a.step(0.05)
		await physics_frame
		await physics_frame
		var t := 0.0
		var next_trace := 0.0
		var w := -1
		while a.running() != "" and t < secs:
			if a.phase == "end" and w < 0:
				w = preload("res://game/core/PaintballRules.gd").winner(a.match_)
				var fired_by := {}
				for b in a.bots:
					fired_by[b.id] = b.shots_fired
				print("FIRED ", fired_by)
			a.step(0.05)
			a.shots.step(0.05)
			t += 0.05
			if trace and t >= next_trace:
				next_trace += 2.0
				var line := "T %.0f" % t
				for b in a.bots:
					line += " | %s %s %s (%.0f,%.1f,%.0f) g(%.0f,%.0f) st%d f%d" % [b.id, ["MOVE", "HOLD", "PEEK", "OUT", "WAIT", "END"][b.state], str(b.spot.get("id", "-")), b.pos.x, b.pos.y, b.pos.z, b.goal.x, b.goal.z, b.stuck_events, b.shots_fired]
				print(line)
		if w < 0:
			w = preload("res://game/core/PaintballRules.gd").winner(a.match_)
		wins[w if w >= 0 else 2] += 1
		var stuck := 0
		var fired := 0
		for b in a.bots:
			stuck += b.stuck_events
			fired += b.shots_fired
		print("MATCH %d %s: winner %d after %.0f s, stuck %d, balls %d, hits %s" % [k, mode, w, t, stuck, fired, str(a.match_.get("hits", {}))])
		g.free()
		await process_frame
	print("RESULT %s %s: red %d blue %d draw %d" % [mode, diff, wins[0], wins[1], wins[2]])
	quit()
