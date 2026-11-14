extends Node
# game/world/WaterSystem.gd — game.water: everything the water shader
# (shaders/realism_water.gdshader) needs from the game, on every water
# material that registered (WaterSystem.register, called where they are
# made: Realism, ResortMeshes, Farming, CityRiver).
#   * the valley flow field (game/world/WaterFlow.gd), baked once from
#     ValleyDressing's water map, with the floor under each cell read by
#     physics rays (rocks and shallows foam);
#   * the foam and caustic textures (cellular noise, made once);
#   * the plunge at the foot of the waterfall;
#   * ripple rings: the child wading or swimming, splashes (add_ripple);
#   * the quality level (Realism.apply_quality) and the sun (global water_sun,
#     set by Realism.update_time).

const WaterFlow = preload("res://game/world/WaterFlow.gd")
const MAX_RIPPLES := 16
const RIPPLE_LIFE := 3.0 # s a ring spreads before it is gone
const WADE_EVERY := 0.35 # s between rings while the child moves in water

static var _mats: Array = [] # WeakRef to ShaderMaterial
static var _shared := {} # parameter -> value, given to every material that registers later

var game
var ripples: Array = [] # [x, z, born (s), strength]
var _clock := 0.0
var _wade_t := 0.0
var flow_info := {}
var _sent_empty := false


static func register(m: ShaderMaterial) -> void:
	if m == null:
		return
	_mats.append(weakref(m))
	for k in _shared:
		m.set_shader_parameter(k, _shared[k])


static func materials() -> Array:
	var out: Array = []
	var keep: Array = []
	for w in _mats:
		var m = w.get_ref()
		if m != null:
			out.append(m)
			keep.append(w)
	_mats = keep
	return out


static func set_all(param: String, value) -> void:
	_shared[param] = value
	for m in materials():
		m.set_shader_parameter(param, value)


func setup(g) -> Node:
	game = g
	name = "Water"
	set_all("foam_tex", _foam_noise())
	set_all("caustic_tex", _cell_noise(13, 0.022, FastNoiseLite.RETURN_DISTANCE2_SUB, true))
	if g.get("realism") != null:
		quality(int(g.realism.quality))
	_bake_later.call_deferred()
	return self


# Foam: lacy fractal patches (a cellular texture read as a regular cobble web).
func _foam_noise() -> Texture2D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.seed = 7
	n.frequency = 0.02
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = 5
	n.fractal_gain = 0.6
	n.domain_warp_enabled = true
	n.domain_warp_amplitude = 18.0
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.normalize = true
	tex.generate_mipmaps = true
	tex.noise = n
	return tex


# A seamless 256² cellular texture: caustic webs (inverted cell edges:
# bright lines where two cells meet).
func _cell_noise(seed: int, freq: float, ret: int, invert := false) -> Texture2D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.seed = seed
	n.frequency = freq
	n.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	n.cellular_return_type = ret
	n.fractal_type = FastNoiseLite.FRACTAL_NONE
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.invert = invert
	tex.normalize = true
	tex.generate_mipmaps = true
	tex.noise = n
	return tex


func quality(level: int) -> void:
	set_all("quality", clampi(level, 0, 3))


# The valley's flow field, once physics can answer rays (the colliders are
# in the space after a physics frame).
func _bake_later() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var vd = game.get("valley_dressing")
	if vd == null:
		return
	var water: Dictionary = vd._water
	var cell: float = vd.CELL
	var t0 := Time.get_ticks_msec()
	var floor_of := {}
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state if game.is_inside_tree() else null
	var wbed = game.get("water_bed")
	if space != null:
		for k in water:
			if wbed != null and wbed.floor_y.has(k):
				floor_of[k] = wbed.height((k.x + 0.5) * cell, (k.y + 0.5) * cell)
				continue
			var x: float = (k.x + 0.5) * cell
			var z: float = (k.y + 0.5) * cell
			var wy: float = water[k]
			var q := PhysicsRayQueryParameters3D.create(Vector3(x, wy + 2.0, z), Vector3(x, wy - 3.0, z))
			var r: Dictionary = space.intersect_ray(q)
			floor_of[k] = r.position.y if not r.is_empty() else wy - 3.0
	flow_info = WaterFlow.bake(water, cell, floor_of)
	if flow_info.is_empty():
		return
	var o: Vector2 = flow_info.origin
	var s: Vector2 = flow_info.size
	set_all("flow_tex", ImageTexture.create_from_image(flow_info.image))
	set_all("flow_rect", Vector4(o.x, o.y, s.x, s.y))
	set_all("has_flow", true)
	if vd.fall_base != Vector3.INF:
		var fb: Vector3 = vd.fall_base
		set_all("plunge", Vector4(fb.x, fb.z, 7.5, 1.0))
	print("WATER flow baked: %d cells, %dx%d texels, %d ms" % [water.size(), flow_info.image.get_width(), flow_info.image.get_height(), Time.get_ticks_msec() - t0])


# A ring spreading from (x, z); strength ~0.3 for a step, 1 for a splash.
func add_ripple(pos: Vector3, strength := 1.0) -> void:
	ripples.append([pos.x, pos.z, _clock, strength])
	if ripples.size() > MAX_RIPPLES:
		ripples.pop_front()


# Water under the child's feet: the valley's water map, or the sea/river.
func _in_water(p: Vector3) -> bool:
	var vd = game.get("valley_dressing")
	if vd != null and vd.is_water(p.x, p.z):
		return p.y < float(vd.water_y(p.x, p.z)) + 0.15
	if game.has_method("_sea_depth") and float(game._sea_depth(p.x, p.z)) > 0.05:
		return p.y < float(game._sea_level()) + 0.3
	return false


func _process(delta: float) -> void:
	_clock += delta
	var pl = game.get("player") if game != null else null
	if pl != null and _in_water(pl.global_position):
		_wade_t -= delta
		var v: Vector3 = pl.velocity
		if _wade_t <= 0.0 and Vector2(v.x, v.z).length() > 0.4:
			_wade_t = WADE_EVERY
			add_ripple(pl.global_position, 0.45)
	var live: Array = []
	for r in ripples:
		if _clock - float(r[2]) < RIPPLE_LIFE:
			live.append(r)
	ripples = live
	if ripples.is_empty() and _sent_empty:
		return
	_sent_empty = ripples.is_empty()
	var arr := PackedVector4Array() # a plain Array does not reach a vec4[] uniform reliably
	for r in ripples:
		arr.append(Vector4(float(r[0]), float(r[1]), _clock - float(r[2]), float(r[3])))
	while arr.size() < MAX_RIPPLES:
		arr.append(Vector4.ZERO)
	for m in materials():
		m.set_shader_parameter("ripple_count", ripples.size())
		m.set_shader_parameter("ripples", arr)
