extends RefCounted
# game/core/StimulusField.gd: what the world can notice for a moment, as data.
# Something that happens somewhere (a footstep, a blow, a blast, a jar
# breaking, a dog's bark) is put here with a place and the radius it carries
# to; anyone who cares (an enemy's ears, a villager's eyes) asks for the ones
# that reach it, newer than the last one it heard. Nobody is told: listeners
# pull on their own tick, so an emit never runs a listener and a listener
# that emits only adds to what the next ask sees (no recursion, no loops).
# Pure: the scene node game/world/Stimuli.gd owns one and moves its clock.
#
# A stimulus: {id, kind, pos: Vector3, r: float, t: float (emit time),
#              ttl: float, src: String ("player", "enemy:<kind>", ...), data: {}}

const MAX_ITEMS := 256 # the oldest drops first past this (a burst can never grow the list)
const DEFAULT_TTL := 2.5

var now := 0.0
var _items: Array = []
var _next_id := 1


func emit(kind: String, pos: Vector3, radius: float, src := "", data := {}, ttl := DEFAULT_TTL) -> int:
	if radius <= 0.0 or kind == "":
		return 0
	var id := _next_id
	_next_id += 1
	_items.append({"id": id, "kind": kind, "pos": pos, "r": radius, "t": now, "ttl": maxf(0.05, ttl), "src": src, "data": data})
	if _items.size() > MAX_ITEMS:
		_items.pop_front()
	return id


func advance(dt: float) -> void:
	now += maxf(0.0, dt)
	while not _items.is_empty() and now - float(_items[0].t) > float(_items[0].ttl):
		_items.pop_front()
	# a long ttl further back (a pack call) can outlive a short one ahead of it: drop those too
	if _items.size() > 32:
		_items = _items.filter(func(s): return now - float(s.t) <= float(s.ttl))


func latest_id() -> int:
	return _next_id - 1


func count() -> int:
	return _items.size()


# The stimuli newer than `since_id` that reach `pos`: within r * hearing on the
# ground plane and within `vertical` metres up or down. kinds empty = any kind;
# `skip_src` leaves out the listener's own noises. Oldest first.
func sensed(pos: Vector3, since_id: int, hearing := 1.0, kinds: Array = [], skip_src := "", vertical := 8.0) -> Array:
	var out: Array = []
	for s in _items:
		if int(s.id) <= since_id or now - float(s.t) > float(s.ttl):
			continue
		if not kinds.is_empty() and not (str(s.kind) in kinds):
			continue
		if skip_src != "" and str(s.src) == skip_src:
			continue
		var p: Vector3 = s.pos
		if absf(p.y - pos.y) > vertical:
			continue
		if Vector2(p.x - pos.x, p.z - pos.z).length() <= float(s.r) * hearing:
			out.append(s)
	return out


# The loudest of sensed(): how far inside its radius the listener is (1 at the
# source, 0 at the edge), so a near footstep counts more than a far blast's edge.
static func strength(s: Dictionary, pos: Vector3, hearing := 1.0) -> float:
	var p: Vector3 = s.pos
	var r := float(s.r) * maxf(hearing, 0.01)
	return clampf(1.0 - Vector2(p.x - pos.x, p.z - pos.z).length() / r, 0.0, 1.0)


func recent(n := 20) -> Array:
	return _items.slice(maxi(0, _items.size() - n))
