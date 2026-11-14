extends RefCounted
# game/life/npc/Witness.gd (systemic pass 2026-10-28): villagers judge what
# they actually see. A deed from game.stimuli (deed_done: "rescue" a crook
# caught, "pest" a pest driven off, "vandal" a jar or basket smashed) is seen by
# the grown-up villagers who are out of doors, within SEE_RANGE m and with a
# clear line from their eyes to it (MAX_RAYS rays, nearest first: nobody knows
# what happened behind a wall). Each one who saw it changes their fondness and
# remembers it for the next greeting (Affinity.witness), one says a line on the
# spot, and the service moves the child's name in the village (witness action,
# capped per day). Owned by WorldPulse; no state of its own.

const SEE_RANGE := 18.0
const MAX_RAYS := 6
const EYE := 1.6
const SHOUTS := {
	"rescue": ["Giỏi lắm cháu ơi!", "Bắt được rồi! Hay quá!", "Cháu dũng cảm thật!"],
	"pest": ["Ơ, đuổi được rồi kìa!", "Cảm ơn cháu nhé!"],
	"vandal": ["Ơ kìa! Đồ nhà bác!", "Trời ơi, vỡ mất rồi!", "Cháu nghịch quá đấy!"],
}

var game


func setup(g) -> RefCounted:
	game = g
	return self


# The villagers who saw a deed at `pos`: [Node3D], nearest first.
func witnesses(pos: Vector3) -> Array:
	var near: Array = []
	var people = game.get("people")
	if not (people is Array):
		return near
	for person in people:
		if not (person is Node3D) or not is_instance_valid(person) or not (person as Node3D).visible:
			continue # indoors (NpcLife hides them)
		if game.has_method("_aff_is_villager") and not game._aff_is_villager(person):
			continue
		var d := (person as Node3D).global_position.distance_to(pos)
		if d <= SEE_RANGE:
			near.append([d, person])
	near.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var out: Array = []
	for i in mini(near.size(), MAX_RAYS):
		var person: Node3D = near[i][1]
		if _clear(person.global_position + Vector3(0.0, EYE, 0.0), pos + Vector3(0.0, 0.8, 0.0)):
			out.append(person)
	return out


func _clear(from: Vector3, to: Vector3) -> bool:
	var root = game.get("scene_root")
	if not (root is Node3D) or not (root as Node3D).is_inside_tree():
		return true
	var space := (root as Node3D).get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	if game.get("player") is CollisionObject3D:
		q.exclude = [(game.player as CollisionObject3D).get_rid()]
	var hit := space.intersect_ray(q)
	return hit.is_empty() or (hit.position as Vector3).distance_to(to) < 0.6


# A deed happened: who saw it, what they think, what the village hears.
func on_deed(deed: String, pos: Vector3, _data: Dictionary) -> int:
	if not SHOUTS.has(deed):
		return 0
	var seen := witnesses(pos)
	if seen.is_empty():
		return 0
	var aff = game.get("affinity")
	var day: int = game._aff_day() if game.has_method("_aff_day") else 0
	for person in seen:
		if aff != null:
			aff.witness(str(person.name), deed, day)
	var lines: Array = SHOUTS[deed]
	_shout(seen[0], str(lines[(int(pos.x * 7.0) + int(pos.z * 13.0) + seen.size()) % lines.size()]))
	var svc = game.get("service")
	if svc != null:
		svc.request("witness", {"deed": deed, "seen": seen.size()}) # fire and forget
	return seen.size()


# A line over the first witness's head (the same look as a villager dodging).
func _shout(person: Node3D, text: String) -> void:
	if person.get_node_or_null("WitnessLine") != null:
		return
	var l := Label3D.new()
	l.name = "WitnessLine"
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = 40
	l.outline_size = 10
	l.modulate = Color(1.0, 0.95, 0.7)
	l.outline_modulate = Color(0.1, 0.06, 0.02)
	l.pixel_size = 0.004
	l.position = Vector3(0.0, 2.1, 0.0)
	person.add_child(l)
	if person.is_inside_tree():
		person.get_tree().create_timer(2.0).timeout.connect(l.queue_free)
