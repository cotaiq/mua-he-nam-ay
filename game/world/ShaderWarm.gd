extends Node3D
# game/world/ShaderWarm.gd — draws, for a few frames right after the load,
# one small piece of every material the streamed world first shows in play
# (the beach resorts, the market, the town, the Meshy houses and boats, the
# crab and the snake), just in front of the camera. A material's first draw
# compiles its pipelines on the render thread: 0.3-0.8 s frames on the first
# visit to a beach or the market; drawn here, the cost is part of the load.
# Then it frees itself.

const FRAMES := 4
var _left := FRAMES


func setup(game) -> Node3D:
	name = "ShaderWarm"
	var mats: Array = []
	var BeachMeshes = preload("res://game/world/BeachMeshes.gd")
	var MarketMeshes = preload("res://game/world/MarketMeshes.gd")
	var CityMeshes = preload("res://game/world/CityMeshes.gd")
	var TownMeshes = preload("res://game/world/TownMeshes.gd")
	for k in BeachMeshes.KEYS:
		mats.append(BeachMeshes.mat(String(k)))
	for k in MarketMeshes.KEYS:
		mats.append(MarketMeshes.mat(String(k)))
	for k in ["paving", "sidewalk", "asphalt", "marks", "facade", "roof", "tile_roof"]:
		mats.append(CityMeshes.mat(k))
	mats.append_array([TownMeshes.mat_facade(), TownMeshes.mat_roof(), TownMeshes.mat_trim(), TownMeshes.mat_mid(), TownMeshes.mat_glass()])
	var quad := QuadMesh.new()
	quad.size = Vector2(0.02, 0.02)
	var i := 0
	for m in mats:
		if m == null:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = m
		mi.position = Vector3(float(i % 12) * 0.03 - 0.18, float(i / 12) * 0.03 - 0.06, -0.5)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		i += 1
	# the Meshy town, hamlet and boat models (their own textured materials):
	# only warm if not already cached, and only 1 standard material + 1 crab/snake,
	# because loading 50+ Meshy GLBs at once spikes commit charge by >1.5 GB.
	var EV = preload("res://game/EnemyVisuals.gd")
	for v: Node3D in [EV.crab(), EV.snake()]:
		v.scale = Vector3.ONE * 0.03
		v.position = Vector3(float(i % 12) * 0.03 - 0.18, float(i / 12) * 0.03 - 0.06, -0.5)
		add_child(v)
		i += 1
	return self


func _process(_delta: float) -> void:
	_left -= 1
	if _left <= 0:
		queue_free()
