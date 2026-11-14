extends RefCounted
# Named places gameplay triggers on (assets/places.json), so moving the
# school gate or the bee tree is a data edit, not a hunt through
# SceneRebuilder for literal coordinates. Loaded once, cached.

const PATH := "res://assets/places.json"
static var _data: Dictionary = {}


static func _load() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		var d = JSON.parse_string(f.get_as_text()) if f != null else null
		_data = d if d is Dictionary else {"points": {}, "areas": {}}
	return _data


# A named point as Vector3 (a 2-D [x, z] entry gets y = 0).
static func point(name: String, fallback := Vector3.ZERO) -> Vector3:
	var p = _load().get("points", {}).get(name)
	if not (p is Array):
		push_warning("Places: no point '%s'" % name)
		return fallback
	if p.size() >= 3:
		return Vector3(float(p[0]), float(p[1]), float(p[2]))
	return Vector3(float(p[0]), 0.0, float(p[1]))


static func xz(name: String) -> Vector2:
	var v := point(name)
	return Vector2(v.x, v.z)


# Whether (x, z) is inside a named area: "x": [centre, half], "z": [centre,
# half], "min_x"/"max_x"/"min_z"/"max_z" bounds, all optional.
static func inside(name: String, x: float, z: float) -> bool:
	var a = _load().get("areas", {}).get(name)
	if not (a is Dictionary):
		return false
	if a.has("x") and absf(x - float(a.x[0])) >= float(a.x[1]):
		return false
	if a.has("z") and absf(z - float(a.z[0])) >= float(a.z[1]):
		return false
	if a.has("min_x") and x < float(a.min_x):
		return false
	if a.has("max_x") and x > float(a.max_x):
		return false
	if a.has("min_z") and z < float(a.min_z):
		return false
	if a.has("max_z") and z > float(a.max_z):
		return false
	return true
