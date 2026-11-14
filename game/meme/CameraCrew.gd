extends Node
# game/meme/CameraCrew.gd — Chú Camera, the child's ally against Bồn cầu nhảy
# (game/meme/Toilet.gd). When a toilet gives chase, a man in a suit with a CCTV
# camera for a head (Meshy villager "camera_man", assets/characters/npc/) runs
# in from behind the child and FILMS the fight — he never attacks, never takes
# a swing at anything — then walks off and is gone. He is not in
# combat.hittables, so the child's blows never touch him. game.camera_crew.

const EnemyScript = preload("res://game/Enemy.gd")
const OUTFIT := {"shirt": Color(0.22, 0.23, 0.26), "sleeve": 1, "pants": Color(0.2, 0.2, 0.23), "pants_len": 1, "scarf": false, "female": false, "npc": "camera_man"}
const ADULTS := ["00003_Person_003", "00007_Person_007", "00009_Person_009", "00028_Person_039"]
const CALL_R := 25.0 # m: a toilet chasing within this of the child calls him
const ARRIVE_FROM := 16.0 # m behind the child he appears
const RUN := 5.6 # m/s
const WALK := 1.6
const FILM_DIST := 4.0 # m: where he plants himself to film (from the toilet's edge)
const LEAVE_AFTER := 3.0 # s with nothing to film before he walks off
const LEAVE_DIST := 22.0

var game
var agent := {} # {node, rig, state: run|film|leave, target, t, idle_t, away}
var _scan := 0.0


func setup(g) -> Node:
	game = g
	name = "CameraCrew"
	g.add_child(self)
	return self


func active() -> bool:
	return not agent.is_empty()


# The live toilets giving chase near the child.
func engaged_toilets() -> Array:
	var out: Array = []
	var sp = game.get("enemies")
	if sp == null or game.get("player") == null:
		return out
	var pp: Vector3 = game.player.global_position
	for e in sp.enemies:
		if not is_instance_valid(e) or String(e.kind) != "toilet" or not e.is_alive():
			continue
		if not e.is_inside_tree() or e.global_position.distance_to(pp) > CALL_R:
			continue
		if e.state in [EnemyScript.State.ALERT, EnemyScript.State.CHASE, EnemyScript.State.WINDUP, EnemyScript.State.ATTACK, EnemyScript.State.STAGGER, EnemyScript.State.RECOVER]:
			out.append(e)
	return out


func _process(delta: float) -> void:
	if game == null or game.get("player") == null:
		return
	delta = minf(delta, 0.1)
	if agent.is_empty():
		_scan -= delta
		if _scan <= 0.0:
			_scan = 0.5
			var foes := engaged_toilets()
			if not foes.is_empty():
				call_in(foes[0])
		return
	step(delta)


# Brings him in, ARRIVE_FROM m behind the child on the far side from `foe`.
func call_in(foe) -> void:
	if active(): # already here: he turns to this one
		agent.target = foe
		return
	var pp: Vector3 = game.player.global_position
	var away: Vector3 = pp - (foe.global_position as Vector3)
	away.y = 0.0
	away = away.normalized() if away.length() > 0.1 else Vector3.BACK
	var at := pp + away * ARRIVE_FROM
	var built := _build()
	var node: Node3D = built.node
	game.scene_root.add_child(node)
	node.global_position = Vector3(at.x, game._ground_height(at.x, at.z, pp.y), at.z)
	agent = {"node": node, "rig": built.rig, "state": "run", "target": foe, "t": 0.0, "idle_t": 0.0, "away": Vector3.ZERO}
	_say(node, "CHÚ CAMERA ĐẾN ĐÂY!")


func step(delta: float) -> void:
	var node: Node3D = agent.node
	if not is_instance_valid(node):
		agent = {}
		return
	agent.t = float(agent.t) + delta
	var target = agent.target
	if agent.state != "leave" and (target == null or not is_instance_valid(target) or not target.is_alive()):
		var foes := engaged_toilets()
		agent.target = foes[0] if not foes.is_empty() else _nearest_toilet(node.global_position)
		target = agent.target
	if agent.state != "leave":
		if target == null:
			agent.idle_t = float(agent.idle_t) + delta
			_play("Idle")
			if float(agent.idle_t) > LEAVE_AFTER:
				_leave(node)
			return
		agent.idle_t = 0.0
		var to: Vector3 = (target.global_position as Vector3) - node.global_position
		to.y = 0.0
		var gap: float = to.length() - float(target.hit_radius)
		_face(node, to)
		if gap > FILM_DIST:
			agent.state = "run"
			_move(node, to.normalized() * minf(RUN * delta, gap - FILM_DIST * 0.8))
			_play("Jog_Fwd")
		else:
			# He films the fight, a safe distance off. No punches, no damage.
			agent.state = "film"
			_play("Idle")
		return
	# walking off, then gone
	var left: Vector3 = agent.away
	_face(node, left)
	_move(node, left.normalized() * WALK * delta)
	_play("Walk")
	if float(agent.t) > LEAVE_DIST / WALK:
		node.queue_free()
		agent = {}


func _leave(node: Node3D) -> void:
	agent.state = "leave"
	agent.t = 0.0
	var away: Vector3 = node.global_position - game.player.global_position
	away.y = 0.0
	agent.away = away.normalized() if away.length() > 0.1 else Vector3.FORWARD
	_say(node, "XONG VIỆC!")


func _nearest_toilet(from: Vector3):
	var best = null
	var bd := CALL_R
	var sp = game.get("enemies")
	if sp == null:
		return null
	for e in sp.enemies:
		if is_instance_valid(e) and String(e.kind) == "toilet" and e.is_alive() and e.is_inside_tree():
			var d: float = (e.global_position as Vector3).distance_to(from)
			if d < bd:
				bd = d
				best = e
	return best


func _move(node: Node3D, by: Vector3) -> void:
	var p := node.global_position + by
	p.y = game._ground_height(p.x, p.z, node.global_position.y + 0.5)
	node.global_position = p


func _face(node: Node3D, dir: Vector3) -> void:
	if Vector2(dir.x, dir.z).length() > 0.01:
		node.rotation.y = atan2(dir.x, dir.z)


func _play(clip: String, restart := false) -> void:
	var rig: Dictionary = agent.get("rig", {})
	if rig.is_empty() or game.get("realism") == null or game.realism.characters == null:
		return
	if restart and (rig.get("anim") as AnimationPlayer) != null and (rig.anim as AnimationPlayer).has_animation(clip):
		rig.current = clip
		(rig.anim as AnimationPlayer).play(clip, 0.1)
		(rig.anim as AnimationPlayer).seek(0.0, true)
		return
	game.realism.characters.play(rig, clip, 1.0)


func _say(node: Node3D, text: String) -> void:
	if game.get("combat") != null and game.combat.has_method("_float_text"):
		game.combat._float_text(node.global_position + Vector3(0.0, 2.1, 0.0), text, Color(0.7, 0.9, 1.0))


# The Meshy body on an adult wrapper (like Police._build_cop); a grey stand-in
# with a box head when the model is missing (tests).
func _build() -> Dictionary:
	var root := Node3D.new()
	root.name = "Chú Camera"
	var rig := {}
	var path := "res://assets/models/%s.glb" % ADULTS[randi() % ADULTS.size()]
	if ResourceLoader.exists(path) and ResourceLoader.exists("res://assets/characters/npc/camera_man.glb") and game.get("realism") != null and game.realism.characters != null:
		var visual := preload("res://game/SceneCache.gd").get_scene(path).instantiate() as Node3D
		root.add_child(visual)
		var legs: Array = visual.find_children("*Leg_L", "Node3D", true, false)
		if not legs.is_empty():
			var body := legs[0].get_parent() as Node3D
			rig = game.realism.characters.build(body, false, 950, OUTFIT.duplicate())
			body.set_meta("retargeted", true)
	if rig.is_empty():
		for c in root.get_children():
			c.queue_free()
		var m := StandardMaterial3D.new()
		m.albedo_color = OUTFIT.shirt
		var torso := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = 0.24
		cap.height = 1.45
		torso.mesh = cap
		torso.material_override = m
		torso.position.y = 0.72
		root.add_child(torso)
		var head := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.3, 0.26, 0.42)
		head.mesh = box
		head.position.y = 1.55
		root.add_child(head)
	return {"node": root, "rig": rig}
