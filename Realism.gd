extends RefCounted
# Photoreal rendering layer for the imported village: physical sky, sun/moon
# with soft shadows, GI + screen-space effects, and conversion of every flat
# cartoon material into a triplanar PBR / water / vegetation shader.

enum { GRASS, DIRT, PLASTER, ROOF, WOOD, BARK, CONCRETE, FABRIC, ROCK, BRICK, MUD, PAINT, SKIN, HEDGE, FOREST, METAL }
# metres covered by one texture tile per layer
const TILE_M := [2.2, 3.5, 2.5, 2.2, 1.6, 1.4, 3.0, 0.35, 7.0, 2.2, 3.0, 2.0, 0.25, 1.8, 26.0, 1.5]

const DYNAMIC_PREFIXES := ["Player", "Person_", "Car_", "Bicycle", "Dog", "Buffalo", "Wild_", "Rat_", "Bird_", "Fish_", "Bee_", "Kite", "VillageFlag", "Book", "Marble"]
const ANIMAL_PREFIXES := ["Dog", "Buffalo", "Wild_", "Rat_", "Bird_", "Bee_"]
const FoliageCards = preload("res://game/FoliageCards.gd")

var game: Node
var env: Environment
var sky_material: ShaderMaterial
var cam_attributes: CameraAttributesPractical
var sun: DirectionalLight3D
var albedo_layers: Texture2DArray
var pack_layers: Texture2DArray
var noise_tex: Texture2D
var water_normal: Texture2D
var layer_luma: Array = []
var surface_shader: Shader
var surface_sss_shader: Shader
var water_shader: Shader
var plant_shader: Shader
var cache := {}
var asset_kinds := {}
var emissive: Array = []
var night_blend := 0.0
# 0 in the village .. 1 out on the mountain (set by WolfPack): the open
# slopes get a little more moonlight, so the night pack reads at 15-20 m.
var moon_boost := 0.0
var stats := {}
var grass: Node3D
var lamps: Array = []
var quality := 3
var effects
# SDFGI camera-jump guard (see _guard_sdfgi)
const GI_JUMP_M := 2.5 # camera travel in one physics tick that counts as a discontinuity (150 m/s: no orbit, door or glide reaches it)
const GI_SETTLE_M := 0.75 # after notify_teleport(), the camera must glide slower than this per tick before the hold starts
const GI_HOLD_FRAMES := 15 # drawn frames SDFGI stays off after the last jump...
const GI_HOLD_MS := 300 # ...and at least this long in wall-clock time (high-refresh displays)
var _gi_last_cam := Vector3.INF
var _gi_resume_frame := -1 # Engine.get_frames_drawn() at which SDFGI may come back; -1 = not suspended
var _gi_resume_ms := 0 # Time.get_ticks_msec() at which SDFGI may come back
var _gi_settling := false # notify_teleport() seen; waiting for the camera's follow glide to slow down


func _init(owner: Node) -> void:
	game = owner
	albedo_layers = load("res://assets/textures/realism_albedo.res")
	pack_layers = load("res://assets/textures/realism_pack.res")
	noise_tex = load("res://assets/textures/noise_rgba.png")
	water_normal = load("res://assets/textures/water_normal.png")
	var meta = JSON.parse_string(FileAccess.get_file_as_string("res://assets/textures/layers.json"))
	if meta is Array:
		for layer in meta:
			layer_luma.append(float(layer.luma))
	while layer_luma.size() < 16:
		layer_luma.append(0.5)
	surface_shader = load("res://shaders/realism_surface.gdshader")
	surface_sss_shader = Shader.new()
	surface_sss_shader.code = surface_shader.code.replace("shader_type spatial;", "shader_type spatial;\n#define USE_SSS")
	water_shader = load("res://shaders/realism_water.gdshader")
	plant_shader = load("res://shaders/realism_plant.gdshader")
	for asset in game.scene_data.get("assets", []):
		asset_kinds[str(asset.get("name", ""))] = str(asset.get("kind", ""))


# ------------------------------------------------------------------ world

const DAY_EXPOSURE := 0.85

func create_environment(parent: Node) -> Environment:
	var world := WorldEnvironment.new()
	world.name = "Realism Environment"
	env = Environment.new()
	sky_material = ShaderMaterial.new()
	sky_material.shader = load("res://shaders/realism_sky.gdshader")
	sky_material.set_shader_parameter("noise_tex", noise_tex)
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# ACES: deep, saturated colour with contrast ("làm nó rực rỡ lên"); Filmic
	# at white 8 washed the midday scene out, AgX greyed it
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.5
	env.tonemap_exposure = DAY_EXPOSURE
	env.ssao_enabled = true
	env.ssao_radius = 1.35
	env.ssao_intensity = 2.25
	env.ssao_power = 1.5
	env.ssao_detail = 0.65
	env.ssao_horizon = 0.08
	env.ssao_sharpness = 0.96
	env.ssao_light_affect = 0.3
	env.ssil_enabled = true
	env.ssil_radius = 4.5
	env.ssil_intensity = 1.35
	env.ssil_sharpness = 0.95
	env.ssr_enabled = true
	env.ssr_max_steps = 32
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 2.5
	env.ssr_depth_tolerance = 0.3
	env.sdfgi_enabled = false
	env.sdfgi_use_occlusion = true
	env.sdfgi_cascades = 4
	env.sdfgi_min_cell_size = 0.4
	env.sdfgi_energy = 1.08
	env.sdfgi_bounce_feedback = 0.45
	env.glow_enabled = true
	env.glow_intensity = 0.62
	env.glow_strength = 0.95
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.05
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.set_glow_level(0, 0.35)
	env.set_glow_level(1, 0.85)
	env.set_glow_level(2, 1.0)
	env.set_glow_level(3, 0.75)
	env.set_glow_level(4, 0.45)
	env.set_glow_level(5, 0.2)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.0004
	env.fog_aerial_perspective = 0.32
	env.fog_sky_affect = 0.0
	env.fog_height = 12.0
	env.fog_height_density = 0.0
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.0012
	env.volumetric_fog_albedo = Color(0.92, 0.96, 1.0)
	env.volumetric_fog_anisotropy = 0.74
	env.volumetric_fog_length = 95.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_gi_inject = 0.65
	env.volumetric_fog_ambient_inject = 0.25
	env.volumetric_fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 1.28
	world.environment = env
	var attributes := CameraAttributesPractical.new()
	cam_attributes = attributes
	attributes.dof_blur_far_enabled = true
	attributes.dof_blur_far_distance = 380.0
	attributes.dof_blur_far_transition = 140.0
	attributes.dof_blur_amount = 0.04
	world.camera_attributes = attributes
	parent.add_child(world)
	return env


func create_sun(parent: Node) -> DirectionalLight3D:
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(1.0, 0.94, 0.85)
	sun.light_energy = 2.65
	sun.light_angular_distance = 0.55
	sun.shadow_enabled = true
	sun.shadow_bias = 0.025
	sun.shadow_normal_bias = 1.0
	sun.shadow_blur = 1.05
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 140.0
	sun.directional_shadow_split_1 = 0.05
	sun.directional_shadow_split_2 = 0.16
	sun.directional_shadow_split_3 = 0.42
	sun.directional_shadow_blend_splits = true
	sun.light_volumetric_fog_energy = 1.45
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	parent.add_child(sun)
	return sun


# Sun path from the in-game clock. Day stays within 06:00–17:45 so the day
# toggle keeps daylight; night swaps to moonlight.
func update_time(minute: float, is_night: bool, delta: float) -> void:
	night_blend = move_toward(night_blend, 1.0 if is_night else 0.0, delta * 0.6)
	if smoke != null:
		smoke.update(night_blend)
	var m := clampf(minute if not is_night else 480.0, 360.0, 1065.0)
	var t := (m - 360.0) / 750.0
	var elev := sin(t * PI) * 64.0 + 2.0
	var az := lerpf(-120.0, 60.0, t)
	var sun_dir := Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(-elev)).rotated(Vector3.UP, deg_to_rad(az))
	var to_sun := -sun_dir
	var moon_elev := 38.0
	var moon_dir := Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(-moon_elev)).rotated(Vector3.UP, deg_to_rad(150.0))
	var low := 1.0 - smoothstep(4.0, 32.0, elev)
	var day_col := Color(1.0, 0.96, 0.9).lerp(Color(1.0, 0.7, 0.45), low)
	# Moonlight is reflected sunlight: neutral with a whisper of cool, not the
	# deep blue that used to tint the whole village.
	var night_col := Color(0.88, 0.87, 0.83)
	var light_dir: Vector3 = sun_dir.slerp(moon_dir, night_blend) if night_blend > 0.0 and night_blend < 1.0 else (moon_dir if night_blend >= 1.0 else sun_dir)
	sun.look_at_from_position(Vector3.ZERO, light_dir, Vector3.UP if absf(light_dir.y) < 0.99 else Vector3.FORWARD)
	sun.light_color = day_col.lerp(night_col, night_blend)
	sun.light_energy = lerpf(lerpf(2.8, 2.0, low), 0.55 * (1.0 + 0.5 * moon_boost), night_blend)
	sun.light_volumetric_fog_energy = lerpf(1.2 + low * 1.5, 0.9, night_blend)
	sky_material.set_shader_parameter("sun_direction", to_sun if night_blend < 1.0 else Vector3(0.1, -0.4, 0.9))
	# the water's caustics and in-scattering follow the sun (shaders/realism_water.gdshader)
	RenderingServer.global_shader_parameter_set("water_sun", Vector4(to_sun.x, to_sun.y, to_sun.z, (1.0 - night_blend) * smoothstep(2.0, 14.0, elev)))
	sky_material.set_shader_parameter("moon_direction", -moon_dir)
	sky_material.set_shader_parameter("night_amount", night_blend)
	# The night sky is near-black, so SKY ambient only feeds dark blue into the
	# scene. At full night swap to a flat neutral fill so moonlit surfaces stay
	# clear instead of drowning in blue.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR if night_blend > 0.9 else Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color(1.0, 1.0, 1.0).lerp(Color(0.3, 0.32, 0.36), night_blend)
	env.ambient_light_energy = lerpf(0.85, 0.55 + 0.15 * moon_boost, night_blend)
	env.tonemap_exposure = lerpf(DAY_EXPOSURE, 2.0, night_blend)
	env.volumetric_fog_albedo = Color(0.92, 0.95, 1.0).lerp(Color(0.72, 0.74, 0.78), night_blend)
	env.fog_light_color = Color(0.62, 0.78, 0.96).lerp(Color(0.15, 0.16, 0.19), night_blend)
	var glow := lerpf(1.0, 5.0, night_blend)
	for e in emissive:
		e.mat.set_shader_parameter("emission_energy", e.energy * glow)


# ------------------------------------------------------------------ materials

func convert_scene(root: Node) -> void:
	_ghostly(game.ghost_group)
	for g in game.manor_ghosts:
		_ghostly(g.node)
	smoke = preload("res://RealismSmoke.gd").new(self, game)
	var smoke_sources: Array[Vector3] = []
	for child in root.get_children():
		var ctx := str(child.name)
		if ctx == "Tán cây" or child is WorldEnvironment or child is Camera3D or child is Light3D:
			continue
		if ctx.begins_with("Cloud_"):
			child.visible = false
			continue
		if ctx.begins_with("AtmosphereRoot"):
			# the kitchen-smoke plates would turn into an opaque grey
			# staircase: hide them, a particle smoke column replaces each
			smoke_sources.append_array(smoke.take_plates(child))
		_convert_node(child, ctx)
	game.clouds.clear()
	add_scene_lights(game.scene_data.get("lights", []))
	print("REALISM materials: ", stats, " night lights: ", lamps.size())
	grass = preload("res://RealismGrass.gd").new()
	grass.setup(game)
	root.add_child(grass)
	preload("res://RealismWaterfall.gd").new(self, game).apply(root)
	smoke.build(root, smoke_sources)
	effects = preload("res://RealismEffects.gd").new(self, game)
	effects.apply()
	load_quality()


func update_world(camera_pos: Vector3, player_pos: Vector3) -> void:
	_update_outer_world_gi(player_pos)
	_guard_sdfgi(camera_pos)
	if effects != null:
		effects.update()
	var now := Time.get_ticks_msec()
	if fauna != null and _last_tick > 0:
		fauna.update(float(now - _last_tick) / 1000.0, float(now) / 1000.0)
	_last_tick = now
	if grass != null:
		grass.update(camera_pos, player_pos)
	# ground haze belongs near the ground: thin it out for aerial views
	var aloft := clampf((camera_pos.y - 25.0) / 60.0, 0.0, 1.0)
	env.volumetric_fog_density = lerpf(lerpf(0.0005, 0.006, night_blend), 0.0002, aloft)
	env.fog_aerial_perspective = 0.3
	env.fog_density = lerpf(0.00016, 0.00011, aloft)
	# a far blur belongs to eye level; from the air the valley is in focus
	if cam_attributes != null:
		cam_attributes.dof_blur_far_distance = lerpf(380.0, 2600.0, aloft)
		cam_attributes.dof_blur_far_transition = lerpf(140.0, 2000.0, aloft)
	var on := night_blend > 0.02
	var t := Time.get_ticks_msec() * 0.001
	for lamp in lamps:
		var light: OmniLight3D = lamp.light
		if light.visible != on:
			light.visible = on
		if on:
			var flicker := 1.0
			if lamp.fire:
				flicker = 0.75 + 0.25 * sin(t * 13.0 + lamp.phase) * sin(t * 7.3 + lamp.phase * 2.0)
			light.light_energy = lamp.energy * night_blend * flicker


# Workaround for a crash in the NVIDIA Vulkan driver (560.94, nvoglv64.dll):
# when the camera jumps (teleport, capture views, overview toggle) SDFGI
# re-voxelises its cascades and, often in the first seconds after load, a
# driver worker thread dies on an integer divide-by-zero. Godot then exits
# silently with 0xC0000094 (bash shows 127). SDFGI off -> no crash; D3D12 ->
# no crash; SDFGI switched off for the jump and back on 2 frames later still
# crashed 1 in 4; off for 8+ drawn frames never did. Evidence:
# .superpowers/sdd/2026-09-25-village-life-3b/crash127-report.md.
# So a jump turns SDFGI off, and it only comes back (a clean rebuild at the
# new spot) once the camera has stayed put for max(GI_HOLD_FRAMES drawn
# frames, GI_HOLD_MS). Only discontinuities count (final-review I2 ruling):
# a camera step over GI_JUMP_M in one tick, or an explicit notify_teleport()
# from every teleport/respawn/save load/sleep/overview toggle. Ordinary orbit
# and the doorway camera clamp stay under the threshold, so normal play keeps
# GI. Residual risk: a very fast pan could still hit the driver bug; the
# README tells the player to update the driver or run with D3D12.
func _guard_sdfgi(camera_pos: Vector3) -> void:
	var step := camera_pos.distance_to(_gi_last_cam) if _gi_last_cam != Vector3.INF else 0.0
	_gi_last_cam = camera_pos
	var jumped := step > GI_JUMP_M or (_gi_settling and step > GI_SETTLE_M)
	if _gi_settling and step <= GI_SETTLE_M:
		_gi_settling = false
	if jumped:
		_suspend_gi()
	elif env != null and _gi_resume_frame >= 0 and Engine.get_frames_drawn() >= _gi_resume_frame and Time.get_ticks_msec() >= _gi_resume_ms:
		_gi_resume_frame = -1
		env.sdfgi_enabled = _gi_wanted()


# The outer world (Outer World phase 1) is far bigger than the core and, per
# crash127-report.md, SDFGI re-voxelising a scene that size is where the
# NVIDIA 560.94 driver bug is most likely to fire. So SDFGI only runs at all
# while the player is inside the core zone (the old village + mountain grid);
# stepping outside turns it off, stepping back in restores whatever
# quality/jump state already applied. This is separate from, and composes
# with, _guard_sdfgi's jump suspension: both must allow SDFGI for it to be on.
var _gi_outside_core := false


func _gi_wanted() -> bool:
	return quality >= 3 and not _gi_outside_core


func _update_outer_world_gi(player_pos: Vector3) -> void:
	if game == null or "world_terrain" not in game or game.world_terrain == null or not game.world_terrain.ok:
		return
	var outside: bool = not game.world_terrain.in_core(player_pos.x, player_pos.z)
	if outside == _gi_outside_core:
		return
	_gi_outside_core = outside
	if env != null and _gi_resume_frame < 0:
		env.sdfgi_enabled = _gi_wanted()


# Call from anything that moves the player or the camera discontinuously.
# SDFGI goes off now and stays off until the camera's follow glide settles,
# then for the usual hold.
func notify_teleport() -> void:
	_gi_settling = true
	_suspend_gi()


func _suspend_gi() -> void:
	if env == null:
		return
	if env.sdfgi_enabled or _gi_resume_frame >= 0:
		env.sdfgi_enabled = false
		_gi_resume_frame = Engine.get_frames_drawn() + GI_HOLD_FRAMES
		_gi_resume_ms = Time.get_ticks_msec() + GI_HOLD_MS


# Emissive lamp heads and windows become real light sources after dusk.
func _register_lamp(mi: MeshInstance3D, aabb: AABB, mat: BaseMaterial3D) -> void:
	var e := mat.emission * mat.emission_energy_multiplier
	if e.get_luminance() < 0.15 or lamps.size() >= 48:
		return
	if aabb.size.length() > 3.0:
		return
	var centre := mi.global_transform * aabb.get_center()
	for lamp in lamps:
		if (lamp.light as OmniLight3D).position.distance_to(centre) < 1.5:
			return
	_add_lamp(centre + Vector3(0.0, -0.25, 0.0), Color(1.0, 0.72, 0.42), 2.2, 11.0, false)


func _add_lamp(pos: Vector3, colour: Color, energy: float, reach: float, fire: bool) -> void:
	var light := OmniLight3D.new()
	light.name = "Night light"
	light.position = pos
	light.light_color = colour
	light.omni_range = reach
	light.omni_attenuation = 1.4
	light.light_energy = 0.0
	light.light_volumetric_fog_energy = 2.0
	light.shadow_enabled = lamps.size() < 6
	light.visible = false
	game.scene_root.add_child(light)
	lamps.append({"light": light, "energy": energy, "fire": fire, "phase": randf() * 10.0})


func add_scene_lights(lights: Array) -> void:
	for data in lights:
		if str(data.get("type", "")) != "PointLight":
			continue
		var p: Array = data.transform.position
		_add_lamp(Vector3(p[0], p[1], p[2]), Color(1.0, 0.5, 0.18), 3.0, 7.0, true)


func _convert_node(node: Node, ctx: String) -> void:
	if node is MeshInstance3D:
		_convert_mesh_instance(node, ctx)
	elif node is MultiMeshInstance3D:
		_convert_multimesh(node, ctx)
	for child in node.get_children():
		_convert_node(child, ctx)


func _is_dynamic(ctx: String) -> bool:
	if asset_kinds.get(ctx, "") == "dynamicEntity":
		return true
	for p in DYNAMIC_PREFIXES:
		if ctx.begins_with(p):
			return true
	return false


func _convert_mesh_instance(mi: MeshInstance3D, ctx: String) -> void:
	# realism_keep: a model with its own textured materials (the player's, RealismCharacters.AI_BOY)
	if mi.mesh == null or mi.material_override is ShaderMaterial or mi.has_meta("realism_keep"):
		return
	var aabb := mi.mesh.get_aabb()
	for s in mi.mesh.get_surface_count():
		var mat := mi.get_active_material(s)
		if mat is ShaderMaterial:
			continue
		if mat is BaseMaterial3D and mat.emission_enabled and not _is_dynamic(ctx):
			_register_lamp(mi, aabb, mat)
		var replacement := material_for(mat as BaseMaterial3D, ctx, aabb, false, mi.name.begins_with("MountainRing"))
		if replacement != null and replacement.has_meta("blob_crowns"):
			_regrow_blobs(mi, s)
			continue
		if replacement != null:
			mi.set_surface_override_material(s, replacement)
	if mi.material_override is BaseMaterial3D:
		var o := material_for(mi.material_override, ctx, aabb, false, false)
		if o != null:
			mi.material_override = o


func _convert_multimesh(mmi: MultiMeshInstance3D, ctx: String) -> void:
	var mm := mmi.multimesh
	if mm == null or mm.mesh == null:
		return
	var aabb := mm.mesh.get_aabb()
	# Unit meshes stretched per instance into poles are tree trunks: they
	# get dark bark instead of being classified as pale timber.
	if mm.instance_count > 0:
		var sc := mm.get_instance_transform(0).basis.get_scale().abs()
		var world := aabb.size * sc
		if world.y > 3.0 and world.y > 4.0 * maxf(world.x, world.z):
			_count("trunk")
			for s in mm.mesh.get_surface_count():
				var mat := mm.mesh.surface_get_material(s) as BaseMaterial3D
				var c := mat.albedo_color if mat != null else Color(0.4, 0.32, 0.24)
				mm.mesh.surface_set_material(s, _bark(c))
			return
	for s in mm.mesh.get_surface_count():
		var mat := mm.mesh.surface_get_material(s)
		if mat is ShaderMaterial:
			continue
		var replacement := material_for(mat as BaseMaterial3D, ctx, aabb, true, false)
		if replacement != null:
			mm.mesh.surface_set_material(s, replacement)


func _adjust(c: Color, sat: float, val: float) -> Color:
	return Color.from_hsv(c.h, clampf(c.s * sat, 0.0, 1.0), clampf(c.v * val, 0.0, 1.0))


func material_for(mat: BaseMaterial3D, ctx: String, aabb: AABB, instanced: bool, mountain: bool) -> Material:
	if mat == null:
		return null
	var c := mat.albedo_color
	var key := "%s|%s|%s|%s|%s|%d|%s" % [c.to_html(), ctx if _is_dynamic(ctx) else ("inst" if instanced else "static"), mountain, mat.transparency, mat.emission_enabled, int(aabb.size.length() * 4.0) if instanced else 0, _ctx_class(ctx)]
	if cache.has(key):
		return cache[key]
	var result := _build_material(mat, ctx, aabb, instanced, mountain)
	cache[key] = result
	return result


var _bark_mats := {}

func _bark(c: Color) -> Material:
	var key := c.to_html()
	if not _bark_mats.has(key):
		_bark_mats[key] = _surface({"base": Color.from_hsv(0.08, 0.35, clampf(c.v * 0.42, 0.12, 0.3)), "top": BARK, "side": BARK, "tint": 0.6, "normal": 1.5, "object_space": true, "tile": 0.35, "macro": 0.1})
	return _bark_mats[key]


func _ctx_class(ctx: String) -> String:
	for p in ["Player", "Person_"]:
		if ctx.begins_with(p):
			return "human"
	for p in ANIMAL_PREFIXES:
		if ctx.begins_with(p):
			return "animal"
	if ctx.begins_with("Fish_"):
		return "fish"
	if ctx.begins_with("Car_") or ctx.begins_with("Bicycle"):
		return "vehicle"
	if ctx.begins_with("RoadStones") or ctx.begins_with("TownRoadStones"):
		return "stones"
	return "world"


func _count(k: String) -> void:
	stats[k] = int(stats.get(k, 0)) + 1


func _build_material(mat: BaseMaterial3D, ctx: String, aabb: AABB, instanced: bool, mountain: bool) -> Material:
	var c := mat.albedo_color
	var h := c.h * 360.0
	var s := c.s
	var v := c.v
	var cls := _ctx_class(ctx)
	var dynamic := _is_dynamic(ctx)

	# transparent surfaces: water, glass, invisible helpers
	if mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		if c.a < 0.05:
			return null
		if h > 140.0 and h < 210.0 and mat.roughness < 0.5:
			_count("water")
			var w := ShaderMaterial.new()
			w.shader = water_shader
			w.set_shader_parameter("water_normal", water_normal)
			preload("res://game/world/WaterSystem.gd").register(w) # flow, foam, ripples, quality (game.water)
			return w
		var glass := mat.duplicate() as BaseMaterial3D
		glass.roughness = 0.05
		glass.metallic_specular = 0.6
		_count("glass")
		return glass

	if mountain:
		_count("mountain")
		# mountain slopes: grass meadows and leaf litter under the forest,
		# rock on steep faces; the old FOREST texture read as black speckle
		return _surface({"base": Color(0.32, 0.46, 0.16), "top": GRASS, "side": ROCK, "tint_top": 0.7, "tint_side": 0.5, "top_start": 0.45, "top_end": 0.75, "macro": 0.45, "normal": 1.2, "tile": 4.0})

	var p := {}
	if cls == "human":
		if h >= 8.0 and h <= 42.0 and s >= 0.18 and s <= 0.6 and v >= 0.62:
			p = {"base": _adjust(c, 0.95, 0.9), "top": SKIN, "side": SKIN, "tint": 1.0, "rough": 1.0, "sss": 0.55, "normal": 0.6, "macro": 0.0}
			_count("skin")
		elif v < 0.3 and s < 0.45:
			p = {"base": _adjust(c, 0.9, 0.8), "top": FABRIC, "side": FABRIC, "tint": 1.0, "rough": 0.55, "spec": 0.55, "normal": 0.5, "macro": 0.0}
			_count("hair")
		else:
			p = {"base": _adjust(c, 0.72, 0.86), "top": FABRIC, "side": FABRIC, "tint": 1.0, "normal": 1.0, "macro": 0.05}
			_count("cloth")
		p.object_space = true
	elif cls == "animal":
		p = {"base": _adjust(c, 0.75, 0.8), "top": FABRIC, "side": FABRIC, "tint": 1.0, "normal": 1.4, "rough": 1.0, "object_space": true, "tile": 0.18, "macro": 0.1}
		_count("animal")
	elif cls == "fish":
		p = {"base": _adjust(c, 0.7, 0.75), "top": SKIN, "side": SKIN, "tint": 1.0, "rough": 0.5, "spec": 0.7, "object_space": true, "macro": 0.0}
		_count("fish")
	elif cls == "vehicle":
		if s < 0.12 and v < 0.35:
			p = {"base": _adjust(c, 1.0, 0.7), "top": FABRIC, "side": FABRIC, "tint": 1.0, "rough": 0.95, "object_space": true}
		elif s < 0.15 and v > 0.7:
			p = {"base": _adjust(c, 1.0, 0.85), "top": METAL, "side": METAL, "tint": 1.0, "rough": 0.6, "metal": 0.9, "object_space": true}
		else:
			p = {"base": _adjust(c, 0.85, 0.8), "top": PAINT, "side": PAINT, "tint": 1.0, "rough": 0.45, "spec": 0.6, "object_space": true}
		_count("vehicle")
	elif cls == "stones":
		p = {"base": _adjust(c, 0.5, 0.8), "top": ROCK, "side": ROCK, "tint": 0.7, "tile": 1.2, "normal": 1.6}
		_count("stones")
	elif instanced and not dynamic and minf(aabb.size.x, minf(aabb.size.y, aabb.size.z)) < 0.01 * maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z)):
		# flat decals (ruts, footprints, fallen leaves): part of the ground, no wind
		_count("decal")
		if h >= 60.0 and h <= 170.0 and s > 0.2:
			p = {"base": _adjust(c, 0.6, 0.62), "top": HEDGE, "side": HEDGE, "tint": 0.7}
		else:
			p = {"base": _adjust(c, 0.8, 0.7), "top": DIRT, "side": DIRT, "tint": 0.55, "macro": 0.2}
	elif instanced and aabb.size.x < 3.0 and aabb.size.z < 3.0 and aabb.size.y < 4.0:
		var tall_trunk := aabb.size.y > 1.4 and aabb.size.x < 1.2 and aabb.size.z < 1.2 and h > 10.0 and h < 50.0 and s > 0.2 and v < 0.7
		if tall_trunk:
			p = {"base": _adjust(c, 0.6, 0.7), "top": BARK, "side": BARK, "tint": 0.45, "normal": 1.3}
			_count("trunk")
		elif (h > 30.0 and h < 175.0 and s > 0.18) or s > 0.3 or (v > 0.8 and aabb.size.y < 0.8):
			_count("plant")
			if OS.is_debug_build() and "--debug-materials" in OS.get_cmdline_user_args():
				print("PLANT ", ctx, " ", c.to_html(false), " ", aabb)
			var green := h > 60.0 and h < 175.0
			var pm := ShaderMaterial.new()
			pm.shader = plant_shader
			pm.set_shader_parameter("noise_tex", noise_tex)
			pm.set_shader_parameter("base_color", _adjust(c, 0.68 if green else 0.85, 0.72 if green else 0.9))
			pm.set_shader_parameter("plant_height", maxf(aabb.size.y, 0.05))
			pm.set_shader_parameter("plant_base", aabb.position.y)
			pm.set_shader_parameter("wind_strength", 0.09)
			return pm
		else:
			p = {"base": _adjust(c, 0.7, 0.85), "top": WOOD, "side": WOOD, "tint": 0.9} if h < 60.0 and s > 0.2 else {"base": _adjust(c, 0.6, 0.85), "top": ROCK, "side": ROCK, "tint": 0.8, "tile": 1.5}
			_count("prop")
	else:
		p = _world_recipe(c, h, s, v, aabb)
		if dynamic and p.get("top", -1) == ROOF:
			p = {"base": _adjust(c, 0.8, 0.8), "top": PAINT, "side": PAINT, "tint": 1.0, "rough": 0.8}
		if dynamic:
			if p.has("blob_crowns"):
				p = {"base": _adjust(c, 0.8, 0.85), "top": PAINT, "side": PAINT, "tint": 1.0, "rough": 0.25}
			p.object_space = true

	if mat.emission_enabled:
		p.emission = mat.emission
		p.emission_energy = mat.emission_energy_multiplier
	return _surface(p)


func _world_recipe(c: Color, h: float, s: float, v: float, aabb: AABB) -> Dictionary:
	var huge := aabb.size.x > 60.0 or aabb.size.z > 60.0
	# vegetation-coloured world geometry: lawns, hedges, field patches
	if h >= 62.0 and h <= 165.0 and s > 0.28:
		_count("green")
		if huge and aabb.size.y < 30.0:
			return {"base": _adjust(c, 0.7, 0.72), "top": GRASS, "side": DIRT, "tint_top": 0.32, "tint_side": 0.2, "macro": 0.28, "normal": 1.0}
		return {"base": _adjust(c, 0.66, 0.66), "top": GRASS, "side": HEDGE, "tint_top": 0.45, "tint_side": 0.55, "macro": 0.2, "normal": 1.2}
	# yellow-green / golden: ripening rice or dry grass
	if h >= 40.0 and h < 62.0 and s >= 0.42 and v > 0.55:
		_count("field")
		return {"base": _adjust(c, 0.7, 0.8), "top": GRASS, "side": HEDGE, "tint_top": 0.75, "tint_side": 0.7, "macro": 0.25, "meadow": false}
	# terracotta: roof tiles on slopes, brick on walls
	if (h < 28.0 or h > 350.0) and s > 0.45 and v > 0.42:
		_count("roof")
		return {"base": _adjust(c, 0.82, 0.78), "top": ROOF, "side": BRICK, "tint_top": 0.5, "tint_side": 0.45, "slope": true, "top_start": 0.3, "top_end": 0.5, "normal": 1.1, "grime": 0.6}
	# cream earth: roads and yards on top, lime plaster on walls
	if h >= 25.0 and h <= 58.0 and s >= 0.28 and s <= 0.6 and v > 0.72:
		_count("earth")
		return {"base": _adjust(c, 0.95, 0.8), "top": DIRT, "side": PLASTER, "tint_top": 0.25, "tint_side": 0.9, "macro": 0.2, "grime": 1.0, "normal": 1.2}
	# lilac / grey-violet crowns left from the source trees: flowering foliage
	if h >= 230.0 and h <= 320.0 and s < 0.35:
		_count("blossom")
		return {"blob_crowns": true}
	# soft pinks: lotus buds and petals, translucent
	if (h > 320.0 or h < 8.0) and s > 0.15 and s < 0.5 and v > 0.75:
		_count("petal")
		return {"base": _adjust(c, 1.1, 0.95), "top": SKIN, "side": SKIN, "tint": 1.0, "sss": 0.7, "rough": 0.7, "spec": 0.4, "tile": 0.4, "macro": 0.1}
	# pale neutrals: plaster walls, concrete floors
	if s < 0.3 and v > 0.66:
		_count("plaster")
		return {"base": _adjust(c, 0.8, 0.88), "top": CONCRETE, "side": PLASTER, "tint_top": 0.9, "tint_side": 0.95, "grime": 1.0}
	# browns: timber
	if h >= 12.0 and h <= 50.0 and s > 0.25 and v <= 0.72:
		_count("wood")
		return {"base": _adjust(c, 0.78, 0.78), "top": WOOD, "side": WOOD, "tint": 0.92, "normal": 1.1}
	# teal / blue-green: painted wooden doors and shutters
	if h > 140.0 and h < 215.0 and s > 0.15:
		_count("painted wood")
		return {"base": _adjust(c, 0.75, 0.8), "top": WOOD, "side": WOOD, "tint": 1.0, "rough": 0.85}
	# neutral greys: concrete / stone
	if s < 0.16:
		_count("concrete")
		if v < 0.3:
			return {"base": _adjust(c, 1.0, 0.85), "top": METAL, "side": METAL, "tint": 1.0, "rough": 0.8, "metal": 0.3}
		return {"base": _adjust(c, 0.9, 0.85), "top": CONCRETE, "side": CONCRETE, "tint": 0.9, "grime": 0.7}
	_count("paint")
	return {"base": _adjust(c, 0.72, 0.84), "top": PAINT, "side": PAINT, "tint": 1.0, "grime": 0.5}


func _surface(p: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	if p.has("blob_crowns"):
		m.set_meta("blob_crowns", true)
		return m
	m.shader = surface_sss_shader if p.get("sss", 0.0) > 0.0 else surface_shader
	var top: int = p.get("top", PLASTER)
	var side: int = p.get("side", top)
	var tint: float = p.get("tint", 1.0)
	var tile_top: float = p.get("tile", TILE_M[top])
	var tile_side: float = p.get("tile", TILE_M[side])
	m.set_shader_parameter("albedo_layers", albedo_layers)
	m.set_shader_parameter("pack_layers", pack_layers)
	m.set_shader_parameter("noise_tex", noise_tex)
	m.set_shader_parameter("base_color", p.get("base", Color(0.8, 0.8, 0.8)))
	m.set_shader_parameter("use_vertex_color", p.get("vertex", false))
	m.set_shader_parameter("layer_top", top)
	m.set_shader_parameter("layer_side", side)
	m.set_shader_parameter("scale_top", 1.0 / tile_top)
	m.set_shader_parameter("scale_side", 1.0 / tile_side)
	m.set_shader_parameter("tint_top", p.get("tint_top", tint))
	m.set_shader_parameter("tint_side", p.get("tint_side", tint))
	m.set_shader_parameter("luma_top", layer_luma[top])
	m.set_shader_parameter("luma_side", layer_luma[side])
	m.set_shader_parameter("top_start", p.get("top_start", 0.55))
	m.set_shader_parameter("top_end", p.get("top_end", 0.8))
	m.set_shader_parameter("normal_strength", p.get("normal", 1.0))
	m.set_shader_parameter("roughness_scale", p.get("rough", 1.0))
	m.set_shader_parameter("metallic_value", p.get("metal", 0.0))
	m.set_shader_parameter("specular_value", p.get("spec", 0.5))
	m.set_shader_parameter("sss_strength", p.get("sss", 0.0))
	m.set_shader_parameter("macro_strength", p.get("macro", 0.12))
	m.set_shader_parameter("grime", p.get("grime", 0.0))
	m.set_shader_parameter("object_space", p.get("object_space", false))
	m.set_shader_parameter("slope_aligned_top", p.get("slope", false))
	m.set_shader_parameter("meadow", p.get("meadow", top == GRASS) and not p.get("object_space", false))
	if p.has("emission"):
		var e: Color = p.emission
		m.set_shader_parameter("emission_color", e)
		m.set_shader_parameter("emission_energy", p.emission_energy)
		emissive.append({"mat": m, "energy": float(p.emission_energy)})
	return m


# ------------------------------------------------------------------ people

# The source characters are chibi toys. Each rig is replaced by a Quaternius
# base character (CC0) with UAL animations; see RealismCharacters.gd.
var characters
var rigs := {}

func retarget_people(root: Node) -> void:
	if characters == null:
		characters = preload("res://RealismCharacters.gd").new(self)
	var done := 0
	for leg in root.find_children("*Leg_L", "Node3D", true, false):
		var body := leg.get_parent() as Node3D
		if body == null or body.has_meta("retargeted"):
			continue
		var n := str(body.name)
		var number := int(n.get_slice("_", 1)) if n.begins_with("Person_") else -1
		var child := is_pupil(n)
		# a body may carry a forced outfit/body type (the Tạp hóa Cô Lan
		# clerk is always a woman, 3c Task 4 fix round 1)
		var override: Dictionary = body.get_meta("outfit_override", {})
		var info: Dictionary = characters.build(body, child, maxi(number, 0), override)
		if not info.is_empty():
			body.set_meta("retargeted", true)
			rigs[body] = info
			done += 1
	print("REALISM characters: ", done)
	_retarget_animals()


var fauna
var smoke # RealismSmoke.gd: kitchen-smoke columns (3b Task 5 fix round 2)
var _last_tick := 0

func _retarget_animals() -> void:
	fauna = preload("res://RealismAnimals.gd").new(self)
	fauna.add(game.dog, "ShibaInu", 0.85, Color(1.05, 0.95, 0.85), 1.0)
	fauna.add(game.buffalo, "CowB", 2.5, Color(1.9, 1.9, 2.0), 0.6)
	var i := 0
	for w in game.wildlife:
		if i < 9:
			# sambar/muntjac browns instead of the model's bright orange
			fauna.add(w, "Stag" if i % 3 == 1 else "Deer", 1.75 if i % 3 == 1 else 1.55, Color(0.62, 0.5, 0.45), 0.8)
		else:
			var kind := int((i - 9) / 3.0) % 3
			match kind:
				0: fauna.add(w, "Fox", 0.45, Color(0.8, 0.8, 0.78), 0.9) # hare
				1: fauna.add(w, "Rat", 0.32, Color(1.25, 0.8, 0.55), 1.2) # squirrel
				_: fauna.add(w, "Fox", 0.5, Color(0.72, 0.56, 0.42), 1.0) # weasel
		i += 1
	for r in game.rats:
		fauna.add(r, "Rat", 0.34, Color(0.9, 0.85, 0.8), 0.6)
	i = 0
	for f in game.fishes:
		if i % 2 == 0:
			fauna.add(f, "FishA", 0.32, Color(0.55, 0.62, 0.5), 1.0)
		else:
			fauna.add(f, "FishB", 0.3, Color(0.85, 0.85, 0.8), 1.0)
		i += 1
	for b in game.birds:
		fauna.add_egret(b)
	for bee in game.bees:
		fauna.add_bee(bee)
	print("REALISM animals: ", fauna.animals.size(), " + ", fauna.fliers.size(), " fliers")


# The player and everyone at the school are primary-school pupils: the
# "student" role from the scene data, or anyone placed inside the school
# grounds (classrooms and yard, x -45..5, z -100..-55).
const SCHOOL_MIN := Vector2(-45.0, -100.0)
const SCHOOL_MAX := Vector2(5.0, -55.0)

func is_pupil(person_name: String) -> bool:
	if person_name == "Player":
		return true
	for p in game.scene_data.get("gameplay", {}).get("people", []):
		if str(p.get("name", "")) != person_name:
			continue
		var pos: Array = p.get("position", [0.0, 0.0, 0.0])
		var in_school: bool = float(pos[0]) > SCHOOL_MIN.x and float(pos[0]) < SCHOOL_MAX.x and float(pos[2]) > SCHOOL_MIN.y and float(pos[2]) < SCHOOL_MAX.y
		return str(p.get("role", "")) == "student" or in_school
	return false


# Animation for a rig built by retarget_people. `rig` is the game's rig dict
# (legs/arms of the old model); its leg's parent is the body.
func animate(rig: Dictionary, anim: String, speed: float = 1.0) -> bool:
	var info: Dictionary = rig.get("realism", {})
	if info.is_empty():
		var legs: Array = rig.get("legs", [])
		if legs.is_empty() or legs[0] == null:
			return false
		info = rigs.get(legs[0].get_parent(), {})
		if info.is_empty():
			return false
		rig["realism"] = info
	characters.play(info, anim, speed)
	return true




# Round cartoon crowns merged into one static mesh: split them into connected
# clusters on a coarse voxel grid and regrow each as a leaf-card crown.
func _regrow_blobs(mi: MeshInstance3D, surface: int) -> void:
	var verts: PackedVector3Array = mi.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
	var xf := mi.global_transform if mi.is_inside_tree() else mi.transform
	var cell := 0.5
	var voxels := {}
	for v in verts:
		var w := xf * v
		var key := Vector3i(floori(w.x / cell), floori(w.y / cell), floori(w.z / cell))
		if not voxels.has(key):
			voxels[key] = AABB(w, Vector3.ZERO)
		else:
			voxels[key] = (voxels[key] as AABB).expand(w)
	var seen := {}
	var g: Dictionary = FoliageCards.geo_new()
	var crowns := 0
	for start in voxels:
		if seen.has(start):
			continue
		var box: AABB = voxels[start]
		var stack := [start]
		seen[start] = true
		while not stack.is_empty():
			var k: Vector3i = stack.pop_back()
			box = box.merge(voxels[k])
			for dx in [-1, 0, 1]:
				for dy in [-1, 0, 1]:
					for dz in [-1, 0, 1]:
						var n := k + Vector3i(dx, dy, dz)
						if voxels.has(n) and not seen.has(n):
							seen[n] = true
							stack.append(n)
		var c := box.get_center()
		var h := box.size * 0.5 * 1.1
		FoliageCards.grow(g, {"x": c.x, "y": c.y, "z": c.z, "sx": h.x, "sy": h.y, "sz": h.z}, FoliageCards.hash2(c.x, c.z) * 100.0, 1.0, 1.0)
		crowns += 1
	var mesh: ArrayMesh = FoliageCards.build_leaf_mesh(g)
	if mesh != null:
		var leaves := MeshInstance3D.new()
		leaves.name = "Leaf crowns (regrown)"
		leaves.mesh = mesh
		leaves.material_override = game.foliage_material
		game.scene_root.add_child(leaves)
	if mi.mesh.get_surface_count() == 1:
		mi.visible = false
	else:
		var hidden := StandardMaterial3D.new()
		hidden.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		hidden.albedo_color = Color(0, 0, 0, 0)
		mi.set_surface_override_material(surface, hidden)
	print("REALISM regrew ", crowns, " blob crowns from ", mi.name)


# ------------------------------------------------------------------ quality

# 0 Thấp · 1 Trung bình · 2 Cao · 3 Siêu thực: set by game/AutoQuality.gd (no menu)
func apply_quality(level: int) -> void:
	quality = clampi(level, 0, 3)
	preload("res://game/world/WaterSystem.gd").set_all("quality", quality) # the water's SSR / caustics / fine ripples
	var vp := game.get_viewport()
	env.sdfgi_enabled = _gi_wanted() and _gi_resume_frame < 0 # _guard_sdfgi brings it back after a jump
	env.ssil_enabled = quality >= 2
	env.volumetric_fog_enabled = quality >= 1
	env.ssr_enabled = quality >= 1
	env.ssao_enabled = true
	env.glow_enabled = true
	sun.directional_shadow_max_distance = [80.0, 110.0, 135.0, 160.0][quality]
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if quality == 0 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	RenderingServer.directional_shadow_atlas_set_size([2048, 2048, 4096, 4096][quality], true)
	# FSR2 reconstructs anti-aliasing cleanly and sharply. Disabling MSAA avoids
	# the massive multi-pass VRAM and bandwidth choke that previously throttled mid-range GPUs.
	vp.msaa_3d = Viewport.MSAA_DISABLED
	# Debanding is nearly free and removes the sky/fog gradient steps that read
	# as "banding" at dusk — a big part of an image looking smooth.
	vp.use_debanding = true
	set_temporal_aa(true, vp)
	vp.scaling_3d_scale = [0.88, 0.94, 1.0, 1.0][quality] # never soft: AutoQuality.SCALE_FLOOR
	if grass != null:
		grass.set_density([0.35, 0.55, 0.8, 1.0][quality])
	var ghost := 0
	for lamp in lamps:
		lamp.light.shadow_enabled = quality >= 2 and ghost < 6
		ghost += 1
	# only the player's own game remembers its level: PerfSuite / VerifyGame step
	# through 0..3 and left a saved Siêu thực behind, so the next real start
	# opened at the heaviest level on a 3440 x 1440 screen
	if preload("res://game/AutoQuality.gd").scripted():
		return
	var cfg := ConfigFile.new()
	cfg.load("user://settings.cfg") # keep other sections (e.g. clock.mode) intact
	cfg.set_value("graphics", "quality", quality)
	cfg.save("user://settings.cfg")


# Temporal anti-aliasing on: FSR2 (it replaces the TAA); off: no temporal
# pass, SMAA only (crisper still frames, shimmering foliage).
func set_temporal_aa(on: bool, vp: Viewport = null) -> void:
	if vp == null:
		vp = game.get_viewport()
	vp.use_taa = false
	# FSR2 needs the Forward+ renderer; a phone (Mobile renderer) upscales with FSR1,
	# the Compatibility renderer only bilinear
	var method := RenderingServer.get_current_rendering_method()
	var mode := Viewport.SCALING_3D_MODE_FSR2 if method == "forward_plus" else (Viewport.SCALING_3D_MODE_FSR if method == "mobile" else Viewport.SCALING_3D_MODE_BILINEAR)
	vp.scaling_3d_mode = mode if on else Viewport.SCALING_3D_MODE_BILINEAR
	vp.fsr_sharpness = 0.55
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if (on and mode == Viewport.SCALING_3D_MODE_FSR2) else Viewport.SCREEN_SPACE_AA_SMAA
	if not on:
		vp.scaling_3d_scale = 1.0


# The start level for this device (game/AutoQuality.gd picks it; the player
# never chooses one, AutoQuality keeps adjusting while the game runs).
func load_quality() -> void:
	apply_quality(preload("res://game/AutoQuality.gd").start_level())


# Night ghosts: a faint, drifting translucent shroud instead of a cartoon
# sheet with eyes.
var ghost_material: ShaderMaterial

func _ghostly(node: Node) -> void:
	if node == null:
		return
	if ghost_material == null:
		ghost_material = ShaderMaterial.new()
		ghost_material.shader = load("res://shaders/realism_ghost.gdshader")
		ghost_material.set_shader_parameter("noise_tex", noise_tex)
	for mi in node.find_children("", "MeshInstance3D", true, false):
		var m: Material = mi.material_override if mi.material_override != null else mi.get_active_material(0)
		var dark := m is BaseMaterial3D and (m as BaseMaterial3D).albedo_color.v < 0.35
		if dark:
			mi.visible = false # eyes / mouth
		else:
			mi.material_override = ghost_material
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# Materials for small props the game spawns at runtime (sticks, toys,
# activity pieces): classified like world geometry by colour.
func prop_material(c: Color) -> Material:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	return material_for(m, "prop", AABB(Vector3.ZERO, Vector3.ONE * 0.3), false, false)
