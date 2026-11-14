extends "res://tests/TestCase.gd"
# Ocean-fix (oceanfix-report): the flood-filled sea mask (Ocean._build_sea_mask)
# must say "land" at the village core and every inland spawn, and "sea" just
# offshore of the two coastal spawns. This is what stops ocean waves from
# rendering inside the village -- see Ocean.gd's class comment and is_sea().

const WorldTerrain = preload("res://game/world/WorldTerrain.gd")
const Ocean = preload("res://game/world/Ocean.gd")


func _load_ocean() -> Object:
	var t = WorldTerrain.new()
	var ok := t.load_meta()
	check(ok, "assets/world/meta.json + overview.bin load")
	if not ok:
		return null
	var o = Ocean.new()
	o.setup(null, t)
	return o


func test_sea_mask_false_at_village_core_and_inland_spawns() -> void:
	var o = _load_ocean()
	if o == null:
		return
	var t = o.terrain
	var land_pts: Array = [
		Vector2(-8.0, -25.0), # village centre
		Vector2(57.0, -92.0), # manor
	]
	var meta: Dictionary = t.meta
	var spawns: Dictionary = meta.get("spawn_points", {})
	if spawns.has("city"):
		var cp: Array = spawns.city
		land_pts.append(Vector2(float(cp[0]), float(cp[1])))
	if spawns.has("paddies"):
		var pp: Array = spawns.paddies
		land_pts.append(Vector2(float(pp[0]), float(pp[1])))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260927
	var core: Rect2 = t.core
	for n in 5:
		var cx: float = lerpf(core.position.x, core.end.x, rng.randf())
		var cz: float = lerpf(core.position.y, core.end.y, rng.randf())
		land_pts.append(Vector2(cx, cz))
	for p: Vector2 in land_pts:
		check(not o.is_sea(p.x, p.y), "is_sea(%s, %s) is false (land)" % [p.x, p.y])
	o.free()


func test_sea_mask_true_offshore_of_the_coastal_spawns() -> void:
	var o = _load_ocean()
	if o == null:
		return
	var t = o.terrain
	var meta: Dictionary = t.meta
	var spawns: Dictionary = meta.get("spawn_points", {})
	var sea_pts: Array = []
	if spawns.has("beach_east"):
		var be: Array = spawns.beach_east
		sea_pts.append(Vector2(float(be[0]) + 200.0, float(be[1])))
	if spawns.has("beach_south"):
		var bs: Array = spawns.beach_south
		sea_pts.append(Vector2(float(bs[0]), float(bs[1]) + 200.0))
	check(sea_pts.size() > 0, "sanity: meta.json has beach_east/beach_south spawn points")
	for p: Vector2 in sea_pts:
		check(o.is_sea(p.x, p.y), "is_sea(%s, %s) is true (sea, offshore of the beach)" % [p.x, p.y])
	o.free()
