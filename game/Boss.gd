extends "res://game/Enemy.gd"
# Oan hồn dinh thự: phase 1 slams and summons ghosts; below 50 % HP it
# teleports around the arena and fires 5-orb volleys.

const MAX_SUMMONS := 4

var phase := 1
var summon_timer := 12.0
var teleport_timer := 6.0
var arena := Vector3.ZERO
var summons: Array = []


func _build_visual() -> void:
	visual = GhostVisual.build("boss") # the darker, red-rimmed wraith (game/GhostVisual.gd)
	visual.scale = Vector3.ONE * 2.4
	add_child(visual)
	var aura := OmniLight3D.new()
	aura.light_color = Color(1.0, 0.25, 0.2)
	aura.omni_range = 9.0
	aura.light_energy = 2.2
	aura.position.y = 2.0
	add_child(aura)
	arena = home


func _attacks() -> Array:
	var list: Array = cfg.attacks.duplicate(true)
	if phase == 2:
		list[0]["aoe"] = 6.0
		list[0]["ring"] = 6.0
		list[1]["volley"] = 5
		list[1]["dmg"] = 12.0
	return list


func take_hit(dmg: float, push_dir: Vector3, tags: Dictionary) -> float:
	var dealt := super.take_hit(dmg, push_dir * 0.2, tags)
	if phase == 1 and hp <= max_hp * 0.5 and is_alive():
		phase = 2
		game._toast("Oan hồn nổi giận! Nó biến mất rồi hiện ra khắp nơi…", true)
		if game.audio != null:
			game.audio.play_sfx("boss_roar", self)
		stagger(1.0)
	return dealt


func _perform(a: Dictionary) -> void:
	if a.get("ranged", false) and int(a.get("volley", 1)) > 1:
		var from := global_position + Vector3(0.0, 2.4, 0.0)
		var base := (_player_pos() + Vector3(0.0, 0.9, 0.0) - from).normalized()
		for i in int(a.volley):
			var spread := (float(i) - 2.0) * 0.16
			combat.spawn_projectile(from, base.rotated(Vector3.UP, spread), float(a.speed), float(a.dmg), false, false, Color(0.7, 0.5, 1.0))
		return
	super._perform(a)


func _die() -> void:
	super._die()
	_clear_summons()
	# the red aura goes out with it (the legend's meeting with Chị Sen follows at once, in soft light)
	for c in find_children("", "OmniLight3D", true, false):
		(c as OmniLight3D).visible = false
	# the legend of the manor (plan 6): freeing the Oan hồn is its fight, through the quest tracker
	var tracker = game.get("quest_tracker") if game != null else null
	if outcome == "free" and tracker != null and tracker.has_method("notify"):
		tracker.notify({"type": "win", "target": "oan_hon"})


func despawn() -> void:
	_clear_summons()
	super.despawn()


func _clear_summons() -> void:
	for s in summons:
		if is_instance_valid(s) and s.is_alive():
			s.despawn()
	summons.clear()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not is_alive():
		return
	if state in [State.CHASE, State.RECOVER]:
		summon_timer -= delta
		if summon_timer <= 0.0 and spawner != null:
			summon_timer = 20.0
			summons = summons.filter(func(s): return is_instance_valid(s) and s.is_alive())
			var room: int = maxi(0, MAX_SUMMONS - summons.size())
			var to_spawn: int = mini(2, room)
			if to_spawn > 0:
				for i in to_spawn:
					var s = spawner.spawn("ghost", arena + Vector3(randf_range(-6, 6), 0.0, randf_range(-6, 6)))
					if s != null:
						# the boss's little ghosts are real ghosts: freed, not unmasked
						# into a crook (that would leave bounty to farm in the fight)
						s.outcome = "release"
						summons.append(s)
				game._toast("Oan hồn gọi ma con!")
		if phase == 2:
			teleport_timer -= delta
			if teleport_timer <= 0.0:
				teleport_timer = 7.0
				var a := randf() * TAU
				global_position = arena + Vector3(cos(a) * 8.0, 0.0, sin(a) * 8.0)
				combat._spark(global_position + Vector3(0.0, 1.5, 0.0))
	if Vector2(global_position.x - arena.x, global_position.z - arena.z).length() > 14.0:
		var back := (arena - global_position)
		back.y = 0.0
		global_position += back.normalized() * delta * 4.0
