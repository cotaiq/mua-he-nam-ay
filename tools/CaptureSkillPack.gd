extends SceneTree
# Off-screen smoke shots of the vfx-pack skills: forces each skill's rank,
# fires it through PlayerSkills and saves a PNG per skill to artifacts/.
var _main: Node


func _init() -> void:
	_main = load("res://Main.tscn").instantiate()
	root.add_child(_main)
	for i in range(150):
		await process_frame
	_main.heading_angle = 1.5708
	_main.skills.scrolls["shield"] = true
	for id in ["star_leap", "whirlwind", "water_bridge", "heal_aura", "fireflies", "shield"]:
		_main.skills.ranks[id] = 1
	var shots := {
		"star_leap": "_star_leap",
		"whirlwind": "_whirlwind",
		"water_bridge": "_water_bridge",
		"heal_aura": "_heal_aura",
		"fireflies": "_fireflies",
		"shield": "_shield",
		"fan": "fan_swing",
	}
	for id in shots:
		_main.stats.chi = _main.stats.max_chi()
		_main.stats.stamina = _main.stats.max_stamina()
		_main.stats.hp = _main.stats.max_hp()
		_main.skills.cooldowns.clear()
		var from: Vector3 = _main.player.global_position
		_main.player_skills.call(shots[id])
		for i in range(15):
			await process_frame
			if id == "star_leap" and i == 11:
				root.get_viewport().get_texture().get_image().save_png("res://artifacts/skillpack_star_leap_air.png")
		var img := root.get_viewport().get_texture().get_image()
		img.save_png("res://artifacts/skillpack_%s.png" % id)
		print("SHOT %s fps=%d" % [id, Engine.get_frames_per_second()])
		for i in range(120):
			await process_frame
		if id == "star_leap":
			var delta: Vector3 = _main.player.global_position - from
			delta.y = 0.0
			print("LEAP moved %s (flat %0.2f m)" % [_main.player.global_position - from, delta.length()])
	quit(0)
