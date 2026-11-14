extends Node
# game/AnimLod.gd: advances by hand every AnimationPlayer the engine would
# otherwise run each frame on its own (fish, wild animals, rats, the 3A pupils,
# the givers, the elder, the motorbikes...), like NpcLife / CityLife already do
# for theirs. On screen and near: every frame, exactly as before. On screen
# past FAR_M: ~15 Hz (a few pixels tall). Hidden, or off screen and not close
# enough to throw a shadow into view: not at all (the pose just waits; nothing
# in the game reads an animation's progress). The player's own rig is never
# touched. Players added later (enemies, riders) are picked up a few frames
# after they enter the tree; NpcLife / CityLife call release() for the ones
# they advance themselves. Saves ~4-5 ms a frame with ~110 such players.

const NEAR_M := 15.0 # always animated: its shadow may fall into view
const FAR_M := 80.0
const FAR_EVERY := 0.066
const RADIUS := 3.0 # bounding sphere round a rig's origin for the frustum test
const ADOPT_FRAMES := 3 # a new player is looked at this many frames after it appears

var game = null
var _players: Array = [] # {anim: AnimationPlayer, host: Node3D, acc: float}
var _by_anim := {} # AnimationPlayer -> its entry
var _pending: Array = [] # [AnimationPlayer, frames left]
var _scanned := false
var _pending_sims: Array = [] # [PhysicalBoneSimulator3D, frames left]


func setup(g) -> Node:
	game = g
	name = "AnimLod"
	process_priority = 100 # after the scripts that move the rigs and pick their clips
	return self


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(n: Node) -> void:
	if n is AnimationPlayer:
		_pending.append([n, ADOPT_FRAMES])
	elif n is PhysicalBoneSimulator3D:
		_still(n)
		_pending_sims.append([n, ADOPT_FRAMES]) # the skeleton turns it back on as it sets up


# The glTF import gives every rigged model (villagers, animals, enemies) a
# ragdoll simulator, active and empty: nothing in the game uses ragdolls, but
# an active modifier makes its skeleton run the whole modifier pass every
# frame (175-275 of them: ~8 ms of process time in the village).
static func _still(sim: Node) -> void:
	(sim as SkeletonModifier3D).active = false


# A system that advances this player itself takes it back (NpcLife, CityLife).
func release(anim: AnimationPlayer) -> void:
	var p = _by_anim.get(anim)
	if p != null:
		_by_anim.erase(anim)
		_players.erase(p)


func _process(delta: float) -> void:
	if not _scanned:
		_scanned = true
		for a in get_tree().root.find_children("", "AnimationPlayer", true, false):
			_adopt(a)
		for sim in get_tree().root.find_children("*", "PhysicalBoneSimulator3D", true, false):
			_still(sim)
	if not _pending.is_empty():
		var keep: Array = []
		for e in _pending:
			e[1] -= 1
			if e[1] > 0:
				keep.append(e)
			elif is_instance_valid(e[0]) and (e[0] as Node).is_inside_tree():
				_adopt(e[0])
		_pending = keep
	if not _pending_sims.is_empty():
		var later: Array = []
		for e in _pending_sims:
			e[1] -= 1
			if e[1] > 0:
				later.append(e)
			elif is_instance_valid(e[0]):
				_still(e[0])
		_pending_sims = later
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var planes := cam.get_frustum()
	var cpos := cam.global_position
	var i := _players.size() - 1
	while i >= 0:
		var p: Dictionary = _players[i]
		i -= 1
		var anim = p.anim
		if not is_instance_valid(anim) or not is_instance_valid(p.host):
			_players.erase(p)
			_by_anim.erase(anim)
			continue
		var host: Node3D = p.host
		if not anim.active or not host.is_visible_in_tree():
			continue
		p.acc = float(p.acc) + delta
		var pos := host.global_position
		var d := pos.distance_to(cpos)
		if d > NEAR_M and not _in_view(planes, pos):
			p.acc = 0.0 # off screen: the pose waits, no catch-up needed
			continue
		if d > FAR_M and float(p.acc) < FAR_EVERY:
			continue
		anim.advance(float(p.acc))
		p.acc = 0.0


static func _in_view(planes: Array, pos: Vector3) -> bool:
	for pl: Plane in planes:
		if pl.distance_to(pos) > RADIUS:
			return false
	return true


# Takes over a player still on the engine's own idle/physics tick (not the
# player's rig, not one NpcLife / CityLife already advance by hand).
func _adopt(a: Node) -> void:
	var anim := a as AnimationPlayer
	if anim == null or _by_anim.has(anim):
		return
	if anim.callback_mode_process == AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL:
		return
	var own = game.get("player") if game != null else null
	if own is Node and (own as Node).is_ancestor_of(anim):
		return
	var host := _host_of(anim)
	if host == null:
		return
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var p := {"anim": anim, "host": host, "acc": 0.0}
	_players.append(p)
	_by_anim[anim] = p


static func _host_of(anim: Node) -> Node3D:
	var n := anim.get_parent()
	while n != null and not (n is Node3D):
		n = n.get_parent()
	return n
