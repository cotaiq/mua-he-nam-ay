extends SceneTree
# tools/paintball/SceneProbe.gd — paintball checks in the real village
# (Main.tscn with the manor): bot-only matches stepped as fast as the CPU
# goes (the arena's own physics tick is paused), a walk to every spot, or a
# start / cancel cycle (to see what the engine prints). Headless:
#   godot --headless --path D:/game --script res://tools/paintball/SceneProbe.gd -- --fresh --no-opening --no-forest --no-clouds job=matches modes=loai,co,doi n=3 [diff=vua]
#   ... job=walk | job=cycle

const Rules = preload("res://game/core/PaintballRules.gd")
const PaintballBot = preload("res://game/life/activities/paintball/PaintballBot.gd")

var scene: Node


func _initialize() -> void:
	_run.call_deferred()


func _arg(k: String, d: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(k + "="):
			return a.substr(k.length() + 1)
	return d


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var t_end := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < t_end:
		await process_frame
	var a = scene.get("paintball_arena")
	a.include_player = false
	a.set_physics_process(false)
	a.shots.set_physics_process(false)
	scene.player.global_position = Vector3(30, 1, -60)
	match _arg("job", "matches"):
		"cycle":
			for i in 2:
				print("CYCLE %d start" % i)
				await _begin(a, "loai", "vua")
				print("CYCLE %d play" % i)
				for k in 200:
					a.step(0.05)
					a.shots.step(0.05)
				await _frames(2)
				print("CYCLE %d cancel" % i)
				a.cancel()
				await _frames(4)
				print("CYCLE %d done" % i)
		"walk":
			await _begin(a, "loai", "vua")
			var bot = a.bots[0]
			for b in a.bots:
				if b != bot:
					b.teleport(Vector3(30 + a.bots.find(b) * 2.0, 0.5, -60.0))
			for sp in a.spots:
				var team := int(sp.team) if int(sp.team) >= 0 else 0
				bot.team = team
				bot.teleport(a.base_point(team) + Vector3(0, 0.3, 0))
				bot.spot = sp
				bot.goal = sp.hold
				bot.set_state(PaintballBot.S.MOVE)
				var t := 0.0
				while t < 30.0 and not bot._arrived(sp.hold):
					bot.tick(0.05)
					t += 0.05
				print("WALK %s %s %.1f s" % [sp.id, "ok" if t < 30.0 else "FAIL at %s" % bot.pos, t])
			a.cancel()
		_:
			var res := {}
			var n := int(_arg("n", "3"))
			for mode in _arg("modes", "loai").split(","):
				for i in n:
					await _begin(a, mode, _arg("diff", "vua"))
					var t := 0.0
					var stuck := 0
					var fired := 0
					while a.running() != "" and t < 200.0 and a.phase != "end":
						a.step(0.05)
						a.shots.step(0.05)
						t += 0.05
					for b in a.bots:
						stuck += b.stuck_events
						fired += b.shots_fired
					var w := Rules.winner(a.match_)
					if not res.has(mode):
						res[mode] = [0, 0, 0]
					res[mode][w if w >= 0 else 2] += 1
					print("MATCH %s winner %d after %.0f s, alive %d-%d, hill %s, balls %d, stuck %d" % [mode, w, t, Rules.alive_count(a.match_, 0), Rules.alive_count(a.match_, 1), str(a.match_.hill), fired, stuck])
					a.cancel()
					await _frames(2)
			print("RESULT ", res)
	quit(0)


func _begin(a, mode: String, diff: String) -> void:
	a.start(mode, diff)
	a.step(0.05)
	for k in 3:
		await physics_frame
	a.step(0.05)
