extends Node
const LEGACY_RAY_MASK := 0xFFFFFFFF & ~(1 << 18) # all but the ray-only ground cover (SceneRebuilder.GROUND_COVER_LAYER)
const SubdueRules = preload("res://game/core/SubdueRules.gd")
# Hit queries, damage feedback (numbers, sparks, hit-stop, shake),
# projectiles, player hurt with i-frames / parry / shield, faint + respawn.

signal player_hurt(amount: float)
signal enemy_killed(enemy)
signal fainted
signal respawned

var game
var stats
var skills
var hittables: Array = []
var projectiles: Array = []
var numbers: Array = []
var clock := 0.0
var invulnerable_until := 0.0
var parry_until := 0.0
var shield_left := 0.0
var shield_until := 0.0
var respawn_left := 0.0
var _hitstop_end_ms := 0
const FinisherScript = preload("res://game/combat_fx/Finisher.gd")
const SoftLandingScript = preload("res://game/combat_fx/SoftLanding.gd")
var _finisher: Node = null
var _faint_pos := Vector3.ZERO
var _last_attacker := "kẻ nào đó" # W1.14: who brought the child down, for the diary
var _spark_pool: Array = []
var _spark_i := 0
var _projectile_mat: ShaderMaterial
var _stone_mat: StandardMaterial3D
# Max height gap for a stick swing / auto-aim target (hovering ghosts float
# ~1 m up; the manor's storeys are 3 m apart).
const MELEE_HEIGHT := 2.2


# Height gap allowed for a melee hit at horizontal distance d: flat ground
# keeps the 2.2 m storey guard, a slope adds what the hill itself rises
# (a wolf 3 m up a 40° slope is still in reach).
static func melee_height_ok(dy: float, d: float, on_ground := true) -> bool:
	return absf(dy) <= MELEE_HEIGHT + (0.85 * d if on_ground else 0.0)


# Ground enemies (wolves, dogs) get the slope allowance; flyers (ghosts,
# wisps, the boss) keep the flat guard so a storey above stays out of reach.
func _grounded(h) -> bool:
	var cfg = h.get("cfg")
	return not (cfg is Dictionary and cfg.get("fly", false))


func setup(scene, player_stats, player_skills) -> void:
	game = scene
	stats = player_stats
	skills = player_skills
	name = "Combat"
	process_mode = Node.PROCESS_MODE_PAUSABLE
	stats.died.connect(_on_died)
	for i in 6:
		var p := CPUParticles3D.new()
		p.one_shot = true
		p.emitting = false
		p.amount = 14
		p.lifetime = 0.35
		p.explosiveness = 1.0
		p.direction = Vector3.UP
		p.spread = 180.0
		p.initial_velocity_min = 2.0
		p.initial_velocity_max = 5.0
		p.gravity = Vector3(0, -6, 0)
		p.scale_amount_min = 0.03
		p.scale_amount_max = 0.06
		var q := QuadMesh.new()
		q.size = Vector2.ONE
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true # else every particle draws as a 1 m quad
		# a soft round glow, not a hard square (GhostVisual.soft_dot)
		m.albedo_texture = preload("res://game/GhostVisual.gd").soft_dot()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.albedo_color = Color(3.0, 2.4, 1.4)
		q.material = m
		p.mesh = q
		game.scene_root.add_child(p)
		_spark_pool.append(p)


func _notification(what: int) -> void:
	# Sent to every node (even PAUSABLE ones) the moment the tree pauses, so
	# this fires even though _process itself stops running while paused.
	if what == NOTIFICATION_PAUSED:
		Engine.time_scale = 1.0
		_hitstop_end_ms = 0


func register(h) -> void:
	if not h in hittables:
		hittables.append(h)


func unregister(h) -> void:
	hittables.erase(h)


func _targets() -> Array:
	return hittables.filter(func(h): return is_instance_valid(h) and h.is_alive())


func _radius_of(h) -> float:
	var r: float = h.get("hit_radius") if h.get("hit_radius") != null else 0.5
	return r


func nearest_target(origin: Vector3, forward: Vector3, max_dist := 8.0, cone_deg := 60.0) -> Node3D:
	var best: Node3D = null
	var best_d := max_dist
	var f := Vector2(forward.x, forward.z).normalized()
	for h in _targets():
		var rel := Vector2(h.global_position.x - origin.x, h.global_position.z - origin.z)
		var d := rel.length()
		if d > best_d or d < 0.01 or not melee_height_ok(h.global_position.y - origin.y, d, _grounded(h)):
			continue
		if absf(rad_to_deg(f.angle_to(rel))) <= cone_deg * 0.5 or d < 1.2:
			best = h
			best_d = d
	return best


func hit_arc(origin: Vector3, forward: Vector3, reach: float, half_angle_deg: float, dmg: float, push: float, tags := {}) -> int:
	_world_impact("cone", origin, origin + Vector3(forward.x, 0.0, forward.z).normalized() * reach, reach * 0.6, push, tags)
	var n := 0
	var f := Vector2(forward.x, forward.z).normalized()
	for h in _targets():
		var rel := Vector2(h.global_position.x - origin.x, h.global_position.z - origin.z)
		var r: float = _radius_of(h)
		if rel.length() > reach + r or not melee_height_ok(h.global_position.y - origin.y, rel.length(), _grounded(h)):
			continue # (a ghost one floor up is out of the stick's reach)
		if rel.length() > 0.6 and absf(rad_to_deg(f.angle_to(rel))) > half_angle_deg:
			continue
		if _apply(h, dmg, Vector3(rel.x, 0.0, rel.y).normalized() * push, tags):
			n += 1
	if n > 0 and tags.get("stick", false) and game.audio != null:
		game.audio.play_sfx("punch_hit" if game.equipped == "tay_khong" else "stick_hit", game.player)
	return n


func hit_sphere(center: Vector3, radius: float, dmg: float, push: float, tags := {}) -> int:
	_world_impact("sphere", center, center, radius, push, tags)
	var n := 0
	for h in _targets():
		var rel: Vector3 = h.global_position - center
		var r: float = _radius_of(h)
		if rel.length() <= radius + r:
			if _apply(h, dmg, Vector3(rel.x, 0.0, rel.z).normalized() * push, tags):
				n += 1
	if n > 0 and tags.get("stick", false) and game.audio != null:
		game.audio.play_sfx("punch_hit" if game.equipped == "tay_khong" else "stick_hit", game.player)
	return n


func hit_beam(origin: Vector3, dir: Vector3, length: float, width: float, dmg: float, push: float, tags := {}) -> int:
	var n := 0
	var d := dir.normalized()
	_world_impact("beam", origin, origin + d * length, width * 0.5, push, tags)
	for h in _targets():
		var rel: Vector3 = h.global_position + Vector3(0.0, 0.6, 0.0) - origin
		var along := rel.dot(d)
		if along < 0.0 or along > length:
			continue
		var r: float = _radius_of(h)
		if (rel - d * along).length() <= width * 0.5 + r:
			if _apply(h, dmg, d * push, tags):
				n += 1
	return n


# The same blow on the world: debris, grass, trees, animals, water
# (game/world/SkillForces.gd). Nothing out of a scene (unit tests).
func _world_impact(shape: String, a: Vector3, b: Vector3, radius: float, push: float, tags: Dictionary) -> void:
	var sf = game.get("skill_forces") if game != null else null
	if sf != null:
		sf.impact(shape, a, b, radius, push, tags)


# ------------------------------------------------------------ Quạt Ba Tiêu
# What a gust of the leaf fan lifts: crooks and wild animals (outcome arrest,
# scare, catch) that walk. Ghosts, bees, birds, the boss and a cave's guardian
# (Sói đầu đàn) are left alone, and so are villagers, friends and pets: they are
# not in `hittables` at all.
# A crook is dazed by the fall and waits to be tied. An animal is never stunned
# (plan 4b final fix C3: a stunned wolf kept biting and never came back into
# `hittables`): it is staggered while it flies and, when it lands, takes its own
# outcome (a dog or wolf is scared off, a crab is caught), like a Lì bar that ran out.
const FAN_LIFTS := ["arrest", "scare", "catch"]


static func fan_can_lift(h) -> bool:
	if not (str(h.get("outcome")) in FAN_LIFTS):
		return false
	if h.has_method("is_guardian") and h.is_guardian():
		return false
	var cfg = h.get("cfg")
	return not (cfg is Dictionary and cfg.get("fly", false))


# global_position, or the local one while not in the tree (unit tests).
static func _pos_of(h) -> Vector3:
	if h is Node3D and not (h as Node3D).is_inside_tree():
		return (h as Node3D).position
	return h.global_position


func _finisher_node() -> Node:
	if _finisher == null:
		_finisher = FinisherScript.new().setup(game, self)
		add_child(_finisher)
	return _finisher


# A gust from `origin` along `forward`: everything liftable inside `reach` and
# `half_angle_deg` is dazed and sent up `lift` m on a parabola that lasts
# `air_time` s (no physics: Finisher's visual flight). When a pond or haystack
# lies that way (SoftLanding) it comes down in it, else in place. Returns how
# many were lifted.
func fan_gust(origin: Vector3, forward: Vector3, reach: float, half_angle_deg: float, lift := 6.0, air_time := 1.6) -> int:
	var f := Vector2(forward.x, forward.z).normalized()
	var flat := Vector3(f.x, 0.0, f.y)
	_world_impact("cone", origin, origin + flat * reach, reach * 0.6, lift, {"gust": true})
	var n := 0
	var said := false # one "VÙUU!" for the whole gust, not one per body
	for h in _targets():
		if not fan_can_lift(h):
			continue
		var hp := _pos_of(h)
		var rel := Vector2(hp.x - origin.x, hp.z - origin.z)
		var d := rel.length()
		if d > reach + _radius_of(h) or not melee_height_ok(hp.y - origin.y, d, _grounded(h)):
			continue
		if d > 0.6 and absf(rad_to_deg(f.angle_to(rel))) > half_angle_deg:
			continue
		if not line_clear(origin + Vector3(0.0, 1.0, 0.0), hp + Vector3(0.0, 1.0, 0.0)):
			continue # a wall between: the gust does not go through it
		_lift(h, flat, lift, air_time, not said)
		said = true
		n += 1
	if n > 0:
		game.cam_shake = maxf(game.cam_shake, 0.2)
	return n


# True when nothing solid lies between a and b (a physics ray in the game's
# world; true out of a tree, as in unit tests). The player is ignored.
func line_clear(a: Vector3, b: Vector3) -> bool:
	if not (game is Node3D) or not (game as Node3D).is_inside_tree():
		return true
	var ray := PhysicsRayQueryParameters3D.create(a, b, LEGACY_RAY_MASK)
	var pl = game.get("player")
	if pl is CollisionObject3D:
		ray.exclude = [(pl as CollisionObject3D).get_rid()]
	return (game as Node3D).get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _lift(h, dir: Vector3, lift: float, air_time: float, say := true) -> void:
	var from: Vector3 = _pos_of(h)
	var crook := str(h.get("outcome")) == "arrest"
	if crook:
		h.stun() # out of the fight for the whole flight; the fall starts its daze afresh
		award_kn(h, from + Vector3(0.0, 1.0, 0.0))
	elif h.has_method("stagger"):
		h.stagger(air_time + 0.3) # still registered and hittable; its brain waits out the flight
	var target: Dictionary = SoftLandingScript.find(game, from, dir, [], lift)
	if target.is_empty():
		target = {"pos": from, "kind": ""}
		lift = SoftLandingScript.headroom(game, from, lift) # a roof or rock overhead caps the rise
	var on_land := Callable()
	if not crook:
		on_land = Callable(self, "_fan_landed").bind(h)
	_finisher_node().launch(h, target, air_time, lift, on_land)
	if game.fx != null:
		game.fx.dust(from, 1.0)
		if game.fx.has_method("leaf_whirl"):
			game.fx.leaf_whirl(from + Vector3(0.0, 0.3, 0.0), Vector3.UP, 0.8)
	if say:
		_float_text(from + Vector3(0.0, 1.6, 0.0), "VÙUU!", Color(0.6, 1.0, 0.55), 62)


# An animal comes down from the fan: it takes its own outcome (fan_outcome runs
# the Lì-ran-out path: scared off, caught...), gives its KN once and counts as
# killed for the quests, exactly as after a beaten Lì bar. Nothing if it was
# beaten, freed or already gone during the flight.
func _fan_landed(h) -> void:
	if not is_instance_valid(h) or not h.is_alive() or not h.has_method("fan_outcome"):
		return
	h.fan_outcome()
	var pos: Vector3 = _pos_of(h) + Vector3(0.0, 1.0, 0.0)
	if game.fx != null:
		if str(h.get("outcome")) == "scare":
			game.fx.dust(pos, 1.2)
		else:
			game.fx.confetti(pos)
	award_kn(h, pos)
	enemy_killed.emit(h)


# The KN of a beaten opponent, once per opponent (a crook that wakes, runs back
# and is dazed again gives it only once).
func award_kn(h, pos: Vector3) -> void:
	if h.has_meta("xp_given"):
		return
	h.set_meta("xp_given", true)
	if stats == null:
		return
	var xp := int(h.get("xp")) if h.get("xp") != null else 0
	stats.add_xp(xp)
	# higher and to the camera's right of the comic word (which sits on `pos`), so
	# "CHẠT!" and "+45 KN" never print over one another
	var right := Vector3.RIGHT
	var cam = game.get("camera")
	if cam is Camera3D and (cam as Camera3D).is_inside_tree():
		right = (cam as Camera3D).global_transform.basis.x
	_float_text(pos + Vector3(0.0, 0.8, 0.0) + right * 0.55, "+%d KN" % xp, Color(0.55, 1.0, 0.6))


func _apply(h, dmg: float, push: Vector3, tags: Dictionary) -> bool:
	var ps = game.get("player_skills")
	if ps != null:
		dmg *= float(ps.get("dmg_buff")) # Hào quang hồi phục's buff
	var dealt: float = h.take_hit(dmg, push, tags)
	if dealt <= 0.0:
		return false
	var pos: Vector3 = h.global_position + Vector3(0.0, 1.0, 0.0)
	if game.get("stimuli") != null:
		game.stimuli.emit("clash", pos, 12.0 if dmg < 30.0 else 18.0, "player") # a fight is heard round about
	# comic word instead of a damage number, 1.4x the old number's size
	_float_text(pos, SubdueRules.word(tags, randi()), Color(1.0, 0.88, 0.35), 62)
	_spark(pos)
	if game.fx != null:
		game.fx.burst(pos, Color(0.6, 0.85, 1.0) if tags.get("energy", false) else Color(1.0, 0.85, 0.55), 1.3 if dmg >= 30.0 else 0.8)
	var heavy := dmg >= 30.0
	_hitstop(0.1 if heavy else 0.05)
	game.cam_shake = maxf(game.cam_shake, 0.12 if heavy else 0.06)
	if not h.is_alive():
		# Li ran out: paper confetti for every outcome but a scare-off (dust).
		# A crook's last blow gets the Finisher (shake, slow motion, a flight into
		# a soft spot) instead of the hit-stop, so the two never fight over
		# Engine.time_scale; if it will not play (paused) the hit-stop stays.
		if not (str(h.get("outcome")) == "arrest" and _finisher_hit(h, pos, push)):
			_hitstop(0.14)
		if game.fx != null:
			if str(h.get("outcome")) == "scare":
				game.fx.dust(pos, 1.2)
			else:
				game.fx.confetti(pos)
		# a crook that wakes, runs back and is dazed again gives its KN only once
		award_kn(h, pos)
		# plan 5 P2: a dazed crook still waits to be arrested; the spawner hears of
		# it from Enemy.release_arrested() once the police have led it away
		if str(h.get("outcome")) != "arrest":
			enemy_killed.emit(h)
	return true


# Plan 5b V3: the finishing blow on a crook. True when the Finisher took over
# the slow motion (so the caller skips its own hit-stop).
func _finisher_hit(h, pos: Vector3, push: Vector3) -> bool:
	if _finisher == null:
		_finisher = FinisherScript.new().setup(game, self)
		add_child(_finisher)
	if not _finisher.play(pos, 1.0):
		return false
	_hitstop_end_ms = 0
	var from: Vector3 = h.global_position
	var dir := Vector3(push.x, 0.0, push.z)
	if dir.length() < 0.05 and game.player != null:
		dir = Vector3(from.x - game.player.global_position.x, 0.0, from.z - game.player.global_position.z)
	var soft: Dictionary = SoftLandingScript.find(game, from, dir)
	if not soft.is_empty():
		_finisher.launch(h, soft)
	return true


func _hitstop(seconds: float) -> void:
	Engine.time_scale = 0.08
	_hitstop_end_ms = Time.get_ticks_msec() + int(seconds * 1000.0)


# Floating text that rises and fades like the damage numbers (the "+N KN"
# experience reward on a kill).
func _float_text(pos: Vector3, text: String, color: Color, size := 40) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = size
	l.outline_size = 10
	l.modulate = color
	l.outline_modulate = Color(0.05, 0.1, 0.05)
	l.pixel_size = 0.004
	game.scene_root.add_child(l)
	l.global_position = pos
	numbers.append({"node": l, "age": -0.6}) # lingers 0.6 s longer than a number
	return l


func _number(pos: Vector3, value: float, crit: bool) -> void:
	var l := Label3D.new()
	l.text = str(int(round(value)))
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = 56 if crit else 44
	l.outline_size = 10
	l.modulate = Color(1.0, 0.85, 0.4) if crit else Color(1.0, 1.0, 1.0)
	l.outline_modulate = Color(0.1, 0.05, 0.02)
	l.pixel_size = 0.004
	game.scene_root.add_child(l)
	l.global_position = pos + Vector3(randf_range(-0.2, 0.2), 0.0, randf_range(-0.2, 0.2))
	numbers.append({"node": l, "age": 0.0})


func _spark(pos: Vector3) -> void:
	var p: CPUParticles3D = _spark_pool[_spark_i % _spark_pool.size()]
	_spark_i += 1
	p.global_position = pos
	p.restart()
	p.emitting = true


func hurt_player(amount: float, from: Vector3, source = null, melee := true) -> float:
	if stats.dead or clock < invulnerable_until:
		return 0.0
	# W1.14: remember who hit, so the faint's diary line can name them.
	if source != null and is_instance_valid(source) and source.get("cfg") is Dictionary:
		_last_attacker = str(source.cfg.get("name", _last_attacker))
	if melee and clock < parry_until:
		parry_until = 0.0
		if source != null and is_instance_valid(source) and source.has_method("stagger"):
			source.stagger(1.2)
			var counter: float = skills.v("parry", "counter")
			if counter > 0.0:
				_apply(source, counter, (source.global_position - game.player.global_position).normalized() * 4.0, {"stick": true})
		game._toast("Đỡ hoàn hảo!")
		_hitstop(0.12)
		return 0.0
	var dmg: float = stats.enemy_damage(amount) * (1.0 - skills.v("iron", "cut"))
	if clock < shield_until and shield_left > 0.0:
		var absorbed := minf(shield_left, dmg)
		shield_left -= absorbed
		dmg -= absorbed
		if game.get("player_skills") != null and game.player_skills.has_method("shield_struck"):
			game.player_skills.shield_struck(from)
		if dmg <= 0.0:
			return 0.0
	var dealt: float = stats.take_damage(dmg)
	invulnerable_until = clock + 0.4
	var away: Vector3 = game.player.global_position - from
	away.y = 0.0
	game.player.velocity += away.normalized() * 4.0 + Vector3(0.0, 2.0, 0.0)
	game.cam_shake = maxf(game.cam_shake, 0.2)
	player_hurt.emit(dealt)
	return dealt


func activate_shield(absorb: float) -> void:
	shield_left = absorb
	shield_until = clock + 5.0
	if game.audio != null:
		game.audio.play_sfx("shield_up", game.player)


# opts: "solid" (a small stone ball instead of a glowing orb), "grav"
# (m/s² pulling it down: an arc), "tags" (hit tags; default an energy hit).
func spawn_projectile(from: Vector3, dir: Vector3, speed: float, dmg: float, by_player: bool, pierce := false, color := Color(0.5, 0.8, 1.0), opts := {}) -> void:
	if opts.get("solid", false):
		var ball := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.035
		sm.height = 0.07
		sm.radial_segments = 8
		sm.rings = 4
		ball.mesh = sm
		if _stone_mat == null:
			_stone_mat = StandardMaterial3D.new()
			_stone_mat.albedo_color = Color(0.55, 0.52, 0.48)
			_stone_mat.roughness = 0.8
		ball.material_override = _stone_mat
		game.scene_root.add_child(ball)
		ball.global_position = from
		projectiles.append({"node": ball, "vel": dir.normalized() * speed, "dmg": dmg, "player": by_player, "pierce": pierce, "life": 2.2, "hit": [], "grav": float(opts.get("grav", 0.0)), "tags": opts.get("tags", {"stone": true})})
		return
	if _projectile_mat == null:
		_projectile_mat = ShaderMaterial.new()
		_projectile_mat.shader = load("res://shaders/realism_glow_sprite.gdshader")
		_projectile_mat.set_shader_parameter("flicker", 0.0)
	var q := QuadMesh.new()
	q.size = Vector2(0.7, 0.7)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	var mat := _projectile_mat.duplicate() as ShaderMaterial
	mat.set_shader_parameter("color", color)
	mat.set_shader_parameter("intensity", 5.0)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	game.scene_root.add_child(mi)
	mi.global_position = from
	var light := OmniLight3D.new()
	light.light_color = color
	light.omni_range = 4.0
	light.light_energy = 1.5
	mi.add_child(light)
	projectiles.append({"node": mi, "vel": dir.normalized() * speed, "dmg": dmg, "player": by_player, "pierce": pierce, "life": 2.2, "hit": [], "grav": float(opts.get("grav", 0.0)), "tags": opts.get("tags", {"energy": true})})


func _process(delta: float) -> void:
	if _hitstop_end_ms > 0 and Time.get_ticks_msec() >= _hitstop_end_ms:
		Engine.time_scale = 1.0
		_hitstop_end_ms = 0
	clock += delta
	for n in numbers.duplicate():
		n.age += delta
		var l: Label3D = n.node
		l.global_position.y += delta * 1.2
		l.modulate.a = clampf(1.0 - (n.age - 0.4) / 0.4, 0.0, 1.0)
		if n.age > 0.8:
			l.queue_free()
			numbers.erase(n)
	_update_projectiles(delta)
	if respawn_left > 0.0:
		respawn_left -= delta
		if respawn_left <= 0.0:
			_respawn()


func _update_projectiles(delta: float) -> void:
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	for p in projectiles.duplicate():
		var node: Node3D = p.node
		var from := node.global_position
		p.vel.y -= float(p.get("grav", 0.0)) * delta
		var to: Vector3 = from + p.vel * delta
		p.life -= delta
		var done: bool = p.life <= 0.0
		var ray := PhysicsRayQueryParameters3D.create(from, to, LEGACY_RAY_MASK)
		ray.exclude = [game.player.get_rid()]
		var hit := space.intersect_ray(ray)
		if not hit.is_empty():
			# a loose prop (basket, jar, stall part): the shot knocks it away
			# or shatters it; a piercing shot flies on
			var lp = game.get("loose_props")
			var col = hit.get("collider")
			if lp != null and col is RigidBody3D and lp.strike(col, p.vel.normalized(), p.vel.length()):
				node.global_position = hit.position
				done = not p.pierce
			else:
				done = true
		node.global_position = to
		if p.player:
			for h in _targets():
				if h in p.hit:
					continue
				var r: float = _radius_of(h)
				if (h.global_position + Vector3(0.0, 0.6, 0.0)).distance_to(to) < r + 0.35:
					_apply(h, p.dmg, p.vel.normalized() * 3.0, p.get("tags", {"energy": true}))
					p.hit.append(h)
					if not p.pierce:
						done = true
						break
		elif (game.player.global_position + Vector3(0.0, 0.9, 0.0)).distance_to(to) < 0.7:
			hurt_player(p.dmg, from, null, false)
			done = true
		if done:
			_spark(node.global_position)
			node.queue_free()
			projectiles.erase(p)


func _on_died() -> void:
	respawn_left = 2.6
	_faint_pos = game.player.global_position
	fainted.emit()
	if game.audio != null:
		game.audio.play_sfx("player_faint", game.player)
	game._toast("Oái… choáng quá!", true)
	# a tenth of the coins spill out where the player fell (fire-and-forget)
	if game.service != null:
		var p: Vector3 = _pouch_pos(_faint_pos)
		Callable(self, "_drop_pouch").call([p.x, p.y, p.z])


# Where the pouch lands: the ground under x,z, so a player who fainted while
# flying or climbing does not leave it hanging in the air.
func _pouch_pos(p: Vector3) -> Vector3:
	if game != null and game.has_method("_ground_height"):
		p.y = float(game._ground_height(p.x, p.z, p.y))
	return p


func _drop_pouch(pos: Array) -> void:
	await game.service.request("faint_drop", {"pos": pos})
	# W1.14: the faint is a diary line (spec §3.2 fainted), named after
	# whoever did it.
	var dsvc = game.get("service")
	if dsvc != null:
		dsvc.request("diary_note", {"key": "fainted", "args": {"enemy": _last_attacker}})
	if game.has_method("_pouch_sync"):
		game._pouch_sync()


func _respawn() -> void:
	stats.revive()
	if not game.climbing.is_empty():
		game._drop_from_tree()
	game.climbing = {}
	game.kame_charge = 0.0
	game.kame_beam_left = 0.0
	if game.kame_ball != null:
		game.kame_ball.visible = false
	if game.kame_light != null:
		game.kame_light.visible = false
	if game.kame_beam_root != null:
		game.kame_beam_root.visible = false
	if game.player_skills != null:
		game.player_skills.diving = false
	var at_camp: bool = game.has_method("respawn_is_camp") and game.respawn_is_camp()
	game.player.position = game.respawn_point()
	game.player.velocity = Vector3.ZERO
	if game.has_method("notify_teleport"):
		game.notify_teleport()
	if game.flying:
		game._land_from_flight()
	invulnerable_until = clock + 2.0
	if game.enemies != null and stats.difficulty == 2:
		game.enemies.reset_near(_faint_pos, 25.0)
	respawned.emit()
	var has_pouch: bool = game.has_method("pouch_data") and not game.pouch_data().is_empty()
	game._toast(wake_text(at_camp, has_pouch), true)
	# the next respawn_point() (F1 quick travel, a save) must not see this faint
	_faint_pos = Vector3.ZERO


# What the child hears on waking: at home, or at the secret cave's camp.
static func wake_text(at_camp: bool, has_pouch: bool) -> String:
	if at_camp:
		if has_pouch:
			return "Tỉnh dậy ở trại trong hang. Nghỉ chút rồi đi tiếp nhé! Túi xu con làm rơi còn ở chỗ con ngất."
		return "Tỉnh dậy ở trại trong hang. Nghỉ chút rồi đi tiếp nhé!"
	if has_pouch:
		return "Tỉnh dậy ở nhà. Mẹ lo lắm đấy! Túi xu con làm rơi còn ở chỗ con ngất."
	return "Tỉnh dậy ở nhà. Mẹ dặn con cẩn thận hơn."
