extends Node
# game/life/animals/AnimalLife.gd — drives the village's animals with an
# AnimalBrain each (village life, R4). SceneRebuilder used to march them
# along hard-coded sine curves; now every animal carries a brain (see
# AnimalBrain.gd) that wanders seeded points round its home — the baked spot
# the animal was placed at, which SkillForces' blasts push and drift back —
# steps round walls with the same rays NpcLife uses, and reacts to the
# player: the dog runs over, wags and barks; shy wild animals bolt.
#
# Older gameplay keeps its hold where it had one: the "Chọc chó" lead still
# tows the dog (the brain stands down and resumes at its heel when let go),
# a villager's job still holds the buffalo, a bird an arrow brought down
# stays where it fell. RealismAnimals keeps choosing the clips from how fast
# each node actually moves, so this file only ever sets positions — and turns
# the brains' one-tick events into sounds (dog_bark, buffalo_moo,
# fish_splash) and the small cosmetics the clips do not carry: the dog's
# body wiggle while it wags, the hare's hops, the egret's bank and bob.
#
# Far from the player the brains think every fourth pass without rays, like
# the rest of the village life outside the radius.

const AnimalBrain = preload("res://game/life/animals/AnimalBrain.gd")
const Places = preload("res://game/Places.gd")

const GROUND_COVER := 1 << 18
const VEHICLE_LAYER := 1 << 11
const RAY_MASK := 0xFFFFFFFF & ~GROUND_COVER & ~VEHICLE_LAYER # walls, fences, trees
const LOD_FAR := 140.0 # m from the player: think every fourth pass, no rays
const LOD_EVERY := 4


var game = null
var brains: Array = [] # {node, brain, kind, i, roads, roads_done, acc, fixed_home}
var _space: PhysicsDirectSpaceState3D = null
var _exclude: Array[RID] = []
var _player := Vector3.ZERO
var _has_player := false


func setup(g) -> void:
	game = g
	name = "AnimalLife"
	if game.is_inside_tree():
		_space = game.get_world_3d().direct_space_state
		var pl = game.get("player")
		if pl is CollisionObject3D:
			_exclude.append((pl as CollisionObject3D).get_rid())
	_add_dog()
	_add_herds()
	print("ANIMAL LIFE: %d brain(s) (R4)" % brains.size())


# The buffalo, the egrets, the pond fish and the small wild animals — all
# AnimalBrain now (R4b), where they rode sine curves before. The birds' three
# flocks and the fish's two ponds keep their old reach: the group radii come
# from the ellipses they used to fly / swim (the smaller of the two axes).
func _add_herds() -> void:
	var buf = game.get("buffalo")
	if buf != null:
		_add(buf, "buffalo", "Buffalo")
	var birds = game.get("birds")
	if birds is Array:
		var i := 0
		for b in birds:
			var group := 0 if i < 9 else (1 if i < 26 else 2)
			_add(b, "bird", "Bird_%d" % i, {"home_r": [12.0, 17.0, 22.0][group], "min_step": 4.0,
				"walk": [3.0, 3.0, 6.0][group], "run": 7.0}, i)
			i += 1
	var fishes = game.get("fishes")
	if fishes is Array:
		var i := 0
		for f in fishes:
			_add(f, "fish", "Fish_%d" % i, {"home_r": 1.35 if i < 28 else 0.75}, i)
			i += 1
	var wild = game.get("wildlife")
	if wild is Array:
		var i := 0
		for w in wild:
			var kind: String = "deer" if i < 9 else ["hare", "squirrel", "weasel"][int((i - 9) / 3.0) % 3]
			_add(w, kind, "Wild_%d" % i, {}, i)
			i += 1


func _add_dog() -> void:
	var dog = game.get("dog")
	if dog == null:
		return
	var node := dog as Node3D
	var p := Places.point("dog_home", node.position) # the data edit, not code
	_add(node, "dog", "Dog", {"home": Vector2(p.x, p.z)})


func _add(node: Node3D, kind: String, id: String, override := {}, i := 0) -> void:
	var brain = AnimalBrain.new(id, kind, override)
	brain.pos = Vector2(node.position.x, node.position.z)
	brains.append({"node": node, "brain": brain, "kind": kind, "i": i,
		"roads": [], "roads_done": false, "acc": 0.0,
		"fixed_home": override.get("home", null)})


# A scare from the world (SkillForces' blast, a stick swung near): the brain
# runs from `from`.
func scare(node: Node3D, from: Vector3, seconds := 3.5) -> void:
	for e in brains:
		if e.node == node:
			e.brain.scare(Vector2(from.x, from.z), seconds)
			return


func update(delta: float, time: float) -> void:
	if game == null or brains.is_empty():
		return
	var pl = game.get("player")
	_has_player = pl is Node3D
	if _has_player:
		_player = (pl as Node3D).global_position
	var act := ""
	var activity = game.get("activity")
	if activity is Dictionary:
		act = str(activity.get("id", ""))
	for i in range(brains.size() - 1, -1, -1):
		var e: Dictionary = brains[i]
		var node: Node3D = e.node
		if not is_instance_valid(node):
			brains.remove_at(i)
			continue
		# held by older gameplay: the brain resumes wherever the node is
		if (node == game.get("dog") and act == "dog") \
				or (node == game.get("buffalo") and (act == "buffalo" or node.has_meta("job_hold"))) \
				or (str(e.kind) == "bird" and _bird_down(node)):
			e.brain.resume_at(Vector2(node.position.x, node.position.z))
			continue
		var dt := delta
		if _has_player and _dist(node) > LOD_FAR:
			e.acc = float(e.acc) + delta
			if float(e.acc) < LOD_EVERY * delta:
				continue
			dt = float(e.acc)
			e.acc = 0.0
		e.brain.advance(dt, _world(e, node))
		_apply(e, node, time)


func _dist(node: Node3D) -> float:
	return Vector2(node.position.x - _player.x, node.position.z - _player.z).length()


func _bird_down(node: Node3D) -> bool:
	var realism = game.get("realism")
	if realism == null or realism.get("fauna") == null:
		return false
	# "fall"/"down": Archery owns the transform (its own gravity, then the
	# rest pose it re-pins every frame). "flee" birds keep flying their loop
	# with the scatter offset added on top, so the brain stays in charge.
	return str(realism.fauna.bird_states.get(node, "")) in ["fall", "down"]


func _world(e: Dictionary, node: Node3D) -> Dictionary:
	var home: Vector2
	if e.fixed_home != null:
		home = e.fixed_home # the dog: the Places "dog_home" spot (a data edit)
	else:
		var base: Vector3 = game.entity_bases.get(node, node.position)
		home = Vector2(base.x, base.z)
	var clear := Callable()
	var kind := str(e.kind)
	if kind != "bird" and kind != "fish": # fliers and swimmers need no walls
		clear = Callable(self, "_clear").bind(node.position.y)
	var player := Vector2.INF
	if _has_player:
		player = Vector2(_player.x, _player.z)
	return {"player": player, "night": bool(game.get("night")), "home": home,
		"clear": clear, "roads": _roads(e, home)}


# The VillageNav nodes near home, found once (the dog follows the village
# lanes part of the day). Roadless kinds pass an empty list.
func _roads(e: Dictionary, home: Vector2) -> Array:
	var kind := str(e.kind)
	if kind == "bird" or kind == "fish":
		return []
	if bool(e.roads_done):
		return e.roads
	var life = game.get("npc_life")
	if life == null or life.get("nav") == null:
		return [] # nav not built yet: try again next tick
	var out: Array = []
	var reach: float = float(e.brain.cfg.get("home_r", 5.0)) * 1.4
	for id in life.nav.pos:
		var p: Vector2 = life.nav.pos[id]
		if p.distance_to(home) <= reach:
			out.append(p)
	out.sort_custom(func(a, b): return (a as Vector2).x < (b as Vector2).x \
		or ((a as Vector2).x == (b as Vector2).x and (a as Vector2).y < (b as Vector2).y))
	e.roads = out
	e.roads_done = true
	return out


# A knee-height ray between two points, like NpcLife's walkable check.
func _clear(from: Vector2, to: Vector2, y: float) -> bool:
	if _space == null:
		return true
	var q := PhysicsRayQueryParameters3D.create(
		Vector3(from.x, y + 0.45, from.y), Vector3(to.x, y + 0.45, to.y), RAY_MASK, _exclude)
	return _space.intersect_ray(q).is_empty()


func _apply(e: Dictionary, node: Node3D, time: float) -> void:
	var b = e.brain
	var base: Vector3 = game.entity_bases.get(node, node.position)
	var kind := str(e.kind)
	var phase := float(e.i)
	var y := 0.0
	if kind == "bird":
		y = base.y + sin(time * 0.7 + phase) * 1.2
	elif kind == "fish":
		y = base.y + sin(time * 1.4 + phase) * 0.08
	else:
		y = game._animal_ground(b.pos.x, b.pos.y, base.y)
		if kind == "dog" and b.speed > 3.0:
			y += absf(sin(time * 10.0)) * 0.08 # the old trot's light bounce
		elif kind == "hare" and b.speed > 2.5:
			y += absf(sin(time * 8.0)) * 0.3 # the old rabbit's hops
	node.position = Vector3(b.pos.x, y, b.pos.y)
	if kind == "bird":
		node.rotation = Vector3(-0.05, b.yaw, -0.22 + sin(time * 0.8 + phase) * 0.06)
	else:
		node.rotation.y = b.yaw
		node.rotation.z = sin(time * 13.0) * 0.06 if (kind == "dog" and bool(b.events.get("wag", false))) else 0.0
	var audio = game.get("audio")
	if audio != null:
		if b.events.get("bark", false):
			audio.play_sfx("dog_bark", node)
		elif b.events.get("moo", false):
			audio.play_sfx("buffalo_moo", node)
		elif b.events.get("splash", false):
			audio.play_sfx("fish_splash", node)
