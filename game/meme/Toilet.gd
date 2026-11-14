extends "res://game/Enemy.gd"
# game/meme/Toilet.gd — Bồn cầu nhảy: a toilet with a cheeky head poking out
# of the bowl (Meshy model, unrigged: assets/characters/meme/toilet.glb). It
# hops toward the child, bites up close and from a few metres "sings" a sound
# ring that knocks the child back (EnemyTypes "toilet": bite / sing). At 0 Lì
# it is flushed (outcome "flush"): it spins down into the ground in a water
# swirl. Chú Camera (game/meme/CameraCrew.gd) comes running to film when one
# gives chase.

const MODEL := "res://assets/characters/meme/toilet.glb"
const HEIGHT := 1.05 # m, bowl and head
const FLUSH_TIME := 1.3 # s it takes to spin down out of sight
const SONG_EVERY := 7.0 # s between hums while it chases
const FACE_YAW := -0.61 # rad: the Meshy picture was a three-quarter view, so the face looks this far off the model's +Z

var _dance: Node3D # the model's pivot: hops, sways and spins (visual keeps the scale)
var _hop := 0.0
var _song_t := 2.0
var _sang := false


func _build_visual() -> void:
	visual = Node3D.new()
	visual.name = "Toilet"
	add_child(visual)
	_dance = Node3D.new()
	_dance.name = "Dance"
	visual.add_child(_dance)
	var model: Node3D = null
	if ResourceLoader.exists(MODEL):
		model = preload("res://game/SceneCache.gd").get_scene(MODEL).instantiate() # kept loaded: a fresh load parsed the GLB again (~150 ms a spawn)
	else: # no model on disk (tests): a white block so it still reads
		model = MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.5, HEIGHT, 0.7)
		(model as MeshInstance3D).mesh = box
		model.position.y = HEIGHT * 0.5
	var face := Node3D.new()
	face.name = "Face"
	face.rotation.y = FACE_YAW if ResourceLoader.exists(MODEL) else 0.0
	_dance.add_child(face)
	face.add_child(model)
	_fit(model)


# Scale the Meshy model to HEIGHT, feet at y = 0, centred on the pivot.
func _fit(model: Node3D) -> void:
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for m in model.find_children("", "MeshInstance3D", true, false) + ([model] if model is MeshInstance3D else []):
		var mi := m as MeshInstance3D
		mi.set_meta("realism_keep", true)
		var ab: AABB = _xf_to(mi, model) * mi.get_aabb()
		lo = lo.min(ab.position)
		hi = hi.max(ab.end)
	if lo.x == INF:
		return
	var k := HEIGHT / maxf(hi.y - lo.y, 0.01)
	model.scale = Vector3.ONE * k
	model.position = Vector3(-(lo.x + hi.x) * 0.5 * k, -lo.y * k, -(lo.z + hi.z) * 0.5 * k)


static func _xf_to(n: Node3D, top: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var p: Node = n
	while p != null and p != top:
		if p is Node3D:
			xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf


func _bar_y() -> float:
	return float(cfg.get("bar_y", 1.5))


func _update_visual(delta: float) -> void:
	super._update_visual(delta)
	if _dance == null or state == State.DEAD:
		return
	var sp := Vector2(velocity.x, velocity.z).length()
	# hops along while it moves, a little bounce on the spot otherwise
	_hop += delta * (2.0 + sp * 2.2)
	var up := absf(sin(_hop * PI))
	_dance.position.y = up * (0.22 if sp > 0.4 else 0.05)
	_dance.scale = Vector3(1.0 + (1.0 - up) * 0.06, 1.0 - (1.0 - up) * 0.08, 1.0 + (1.0 - up) * 0.06)
	_dance.rotation.z = sin(_hop * PI * 0.5) * (0.12 if sp > 0.4 else 0.05)
	if state == State.WINDUP and String(attack.get("id", "")) == "sing":
		# leans back and wiggles as the song swells
		var k := clampf(state_time / maxf(float(attack.get("windup", 1.0)), 0.01), 0.0, 1.0)
		_dance.rotation.x = -0.25 * k
		_dance.rotation.y = sin(age * 18.0) * 0.25 * k
		if not _sang:
			_sang = true
			_hum()
	else:
		_sang = false
		_dance.rotation.x = move_toward(_dance.rotation.x, 0.0, delta * 2.0)
		_dance.rotation.y = move_toward(_dance.rotation.y, 0.0, delta * 3.0)
	if state == State.CHASE:
		_song_t -= delta
		if _song_t <= 0.0:
			_song_t = SONG_EVERY + rng.randf() * 3.0
			_hum()


func _hum() -> void:
	if game != null and game.get("audio") != null:
		game.audio.play_sfx("toilet_song", self, -4.0)


# The song: Enemy's "aoe" hurt, plus a shove away from the bowl.
func _perform(a: Dictionary) -> void:
	super._perform(a)
	if String(a.get("id", "")) == "sing":
		_say("TU-TU-TU!", Color(0.6, 0.85, 1.0))
		var away: Vector3 = _player_pos() - global_position
		away.y = 0.0
		if away.length() < float(a.get("aoe", 4.5)) and away.length() > 0.01 and game.get("player") != null:
			game.player.velocity += away.normalized() * 7.0 + Vector3.UP * 3.0
		if game.get("fx") != null and game.fx.has_method("splash"):
			game.fx.splash(global_position + Vector3(0.0, 0.6, 0.0), 0.6)


func _defeat() -> void:
	super._defeat() # "flush" takes Enemy's default branch: the loot, then `died`
	_say("XẢ NƯỚC!", Color(0.55, 0.85, 1.0))
	if game.get("audio") != null:
		game.audio.play_sfx("toilet_flush", self)
	if game.get("fx") != null and game.fx.has_method("splash"):
		game.fx.splash(global_position + Vector3(0.0, 0.4, 0.0), 1.2)


# Flushed: spins faster and faster and sinks into the ground, then is gone.
func _defeated_tick(delta: float) -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	var k := clampf(state_time / FLUSH_TIME, 0.0, 1.0)
	if _dance != null:
		_dance.rotation.y += delta * (6.0 + 24.0 * k)
		_dance.rotation.x = 0.0
		_dance.rotation.z = 0.0
		_dance.position.y = -HEIGHT * 1.1 * k * k
	if k >= 1.0:
		visible = false
