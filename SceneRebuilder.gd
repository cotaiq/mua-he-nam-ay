extends Node3D

const MANIFEST_PATH := "res://assets/scene.json"
const TERRAIN_PATH := "res://assets/terrain.glb"
const MODEL_ROOT := "res://assets/models/"
const Shops = preload("res://game/life/shops/Shops.gd")
const Tools = preload("res://game/life/Tools.gd")
const BridgesScript = preload("res://game/life/village/Bridges.gd")
const ManorScript = preload("res://game/life/village/Manor.gd")
const WeaponMeshes = preload("res://game/WeaponMeshes.gd")
const FoliageCards = preload("res://game/FoliageCards.gd")
const HeldToolMeshes = preload("res://game/life/HeldToolMeshes.gd")

const WALK_SPEED := 3.8
const RUN_SPEED := 6.2
const FLY_SPEED := 6.6
const DOG_WALK_SPEED := 7.4 # towed along by the dog on its lead
const SEA_SWIM_SPEED := 2.6 # breaststroke in the sea (outer world)
const SEA_SWIM_SPRINT := 4.0 # Shift: a crawl, paid for in stamina
const SEA_SWIM_DEPTH := 1.05 # water this deep (m): the player swims instead of wading
const SEA_SWIM_FLOAT := 0.3 # the swimming body's origin this far under the surface (the Swim clips lie flat)
const SEA_SWIM_DRAIN := 1.2 # stamina per second while swimming
const GRAVITY := 16.0
const JUMP_SPEED := 5.7
const ROLL_TIME := 0.55
const ATTACK_TIME := 0.45
const CAM_FOV := 54.0
# Valley centre and the outer edge of the third mountain ring (_raw_terrain).
const WORLD_CENTRE := Vector2(-8.0, -25.0)
const WORLD_RADIUS := 390.0
const FLY_CEILING := 70.0
const Places = preload("res://game/Places.gd") # named trigger spots (assets/places.json)
const AlbumActions = preload("res://game/core/actions/AlbumActions.gd") # W1.13: the album's one door
var BEE_TREE := Places.xz("bee_tree")


var scene_data: Dictionary
var scene_root := Node3D.new()
var prefab_cache: Dictionary = {}

var player: CharacterBody3D
var player_visual: Node3D
var player_rig := {}
var camera: Camera3D
var sun: DirectionalLight3D
var environment_settings: Environment
var realism
var stats
var skills
var combat
var enemies
var police = null # game/life/Police.gd: ties a dazed crook, the police lead it away
var camera_crew = null # game/meme/CameraCrew.gd: Chú Camera comes to fight the toilets
var quest_tracker = null # game/quest/QuestTracker.gd: scene events -> quest_event requests
var world_pulse = null # game/world/WorldPulse.gd: the world's consequences (ecology, witnesses, the child's noise)
var stimuli = null # game/world/Stimuli.gd: what can be noticed for a moment (set by WorldPulse)
var opening = null # game/story/Opening.gd: the new game's narration and character creation (freed when done)
var story_runner = null # game/story/StoryRunner.gd: the village legends (bedtime story, cutscenes) through the service
var cay_gao = null # game/story/props/CayGao.gd: the old kapok at the village entrance (legend "Bóng áo trắng dưới gốc gạo")
var nha_bia = null # game/story/props/NhaBia.gd: the small memorial beside it
var story_folk = null # game/story/props/WhiteLady.gd: Bà Lụa (night) and the two old villagers of the legend
var lam_tac = null # game/story/props/LamTac.gd: the loggers' camp, the wolf den and the cubs (story "Sói đầu đàn")
var cay_con = null # game/story/props/CayCon.gd: the plots and saplings, the ranger on the mountain (same story)
var givers = null # game/quest/Givers.gd: notice board, station signs and staff, the offer panel
var elder = null # game/quest/Elder.gd: ông trưởng thôn (hints + his own quests); Givers skips his spot
var friends = null # game/story/Friends.gd: Cu Tí, Cái Hoa, Thằng Tèo (their day, follow a story step's party, talk)
var litter = null # game/quest/Litter.gd: the rubbish bags on the stream bank (the ranger's quest); F picks one up
var player_skills
var clock
var inventory
var core = null # game/core/CoreState.gd: the gameplay state (spec §2)
var service = null # game/core/LocalService.gd: every valuable change goes through it
signal new_day(season: Dictionary) # the real date changed (or the game started): daily content resets
var season: Dictionary = {} # clock.season_info() for today
var _core_day := -2
var chest
var shop_panel: Node = null
var home_id := "nha_em"
var home = null
var fishing = null # game/life/Fishing.gd (3b Task 3)
var archery = null # game/life/Archery.gd (3b Task 5)
var archery_range = null # game/life/activities/ArcheryRange.gd (Bãi tập cung)
var paintball_gun = null # game/life/activities/paintball/PaintballGun.gd (the paint marker)
var paintball_arena = null # game/life/activities/paintball/PaintballArena.gd (Sân súng sơn)
var audio = null # game/AudioManager.gd: buses, sfx pool, ambience director, footsteps
var rat_hunt = null # game/life/RatHunt.gd: the rats and "Cầm rổ bắt chuột" (rat hunt fix)
var farming = null # game/life/Farming.gd (3c Task 2): the home garden
var school = null # game/life/SchoolDay.gd: lessons in lớp 3A (3c Task 3)
# Nhà em's raised plinth (world XZ rect + floor height), set by Home.setup(),
# so _ground_height() — and everything that snaps to it — knows the floor.
var home_floor := Rect2()
var home_floor_y := 0.0
var spawn_point := Places.point("spawn", Vector3(0.0, 0.5, 16.0))
var last_safe_pos := spawn_point
var roll_speed := 5.4
var kame_width := 1.0
var _save_timer := 0.0
var movement_locked := false # Home.sleep()'s fade (Task 13); no WASD while it's up
var shop_clerks: Array = [] # Shops.DEFS[i] -> its bound clerk Node3D, set once (Task 10)
var shop_clerk_homes: Array = [] # Shops.DEFS[i] -> that clerk's position when bound
var shop_clerk_face := {} # bound clerk -> yaw toward their shop's open front (M-clerk)
var shop_lights: Array = [] # one warm interior fill per shop (M-shopdark)
const SHOP_FILL_DAY := 0.5
const SHOP_FILL_NIGHT := 1.1
const CLERK_TURN_RANGE := 4.0 # a clerk turns to a player this close
var _kame_hold := 0.0
var _kame_toasted := false
var _stamina_fall_toasted := false
var wings_node: Node3D
var wing_l: Node3D
var wing_r: Node3D

var cam_yaw := PI
var cam_pitch := 0.24
var cam_distance := 4.8
var ov_yaw := PI
var ov_pitch := 0.52
var ov_dist := 195.0
var overview := false
var dragging := false
var mouse_captured := false
var fov_punch := 0.0
# Camera angle: "first" looks through the child's eyes (default in the game,
# 2.4 m/s walk, views the held tool from inside), "follow" is the old boom
# over the shoulder. I cycles the two; aim / bike / school keep their own.
var cam_angle := "follow" # "first" or "follow"; change it through set_cam_angle()
const CAM_ANGLES := ["first", "follow"]
# Only the real game starts in first person; tests, tools and headless runs
# keep the old default (their captures and probes assume the boom).
const CAM_ANGLE_FIRST := "first"


func set_cam_angle(a: String) -> void:
	if not a in CAM_ANGLES:
		return
	if cam_angle == a:
		return
	cam_angle = a
	_cam_apply_visibility()


# The player's own model is hidden while the first-person eye is really in
# charge (his hat, hair and back would fill the view); it comes back for
# follow-cam overrides and the overview. Re-checked every frame from
# _update_camera, so starting to aim or mount the bike restores it at once.
func _cam_apply_visibility() -> void:
	var fp: bool = cam_angle == "first" and not overview and not _cam_forced_follow()
	if player_visual != null:
		player_visual.visible = not fp


# Aim (the bow over the shoulder), the bike, a school seat and the story
# cutscenes want their own camera: first person gives way while any runs.
func _cam_forced_follow() -> bool:
	# aim_source() is never null (it falls back to archery), so ask the bow
	# itself whether it is really up.
	var src = aim_source()
	if src != null and (src.aiming() or float(src.aim_blend) > 0.001):
		return true
	if bike != null and "riding_or_mounting" in bike and bike.riding_or_mounting():
		return true
	if school != null and "seated" in school and school.seated:
		return true
	if story_runner != null and story_runner.cutscene != null:
		return true
	return false


# The forward direction the FP eye looks: positive cam_pitch looks DOWN, the
# same sign as the follow boom (camera above at +sin(pitch), looking down).
func _fp_fwd() -> Vector3:
	return Vector3(sin(cam_yaw) * cos(cam_pitch), -sin(cam_pitch), cos(cam_yaw) * cos(cam_pitch))

var elapsed := 0.0
var minute := 435.0
var night := false

var heading_angle := PI
var airborne := false
var sea_swimming := false # in the outer world's sea, deeper than SEA_SWIM_DEPTH
var sea_tired := false # out of stamina in deep water: the current carries the player ashore
# Anything with prompt() -> String and interact() -> bool (Transit, CityTalk,
# market stalls...). _prompt()/_interact() ask these first, in order, so a
# new world system adds its E action here instead of another if-branch.
var interactables: Array = []
var auto_quality = null # game/AutoQuality.gd: picks and adjusts the graphics level by itself
var fx = null # game/Fx.gd: pooled dust, splashes, swing trails, shock rings
var yard_props = null # game/world/YardProps.gd: Meshy-made village props (assets/props/yard_props.json)
var loose_props = null # game/world/LooseProps.gd: the village's loose objects, knockable and breakable
var skill_forces = null # game/world/SkillForces.gd: what the techniques do to the world (debris, grass, trees, animals, water)
var player_ctl = null # game/PlayerController.gd: the per-frame movement modes
var fall_speed := 0.0
var flying := false
var fly_idle := 0.0
var roll_left := 0.0
var attack_left := 0.0
const KAME_TIME := 0.9
const KAME_POSE_TIME := 2.2 # the push: arms thrust, feet planted, while the VFX beam pours (its hold_time)
const KAME_RECOIL_TIME := 0.3 # the beam shoves the child back this long after the release
const KAME_RECOIL_SPEED := 2.6
const KAME_RANGE := 44.0
var kame_charge := 0.0
var kame_beam_left := 0.0
var kame_pose_left := 0.0
var kame_ball: MeshInstance3D
var kame_beam_root: Node3D
var kame_light: OmniLight3D
var _kame_vfx: Node3D # game/vfx/kamehameha blast; null while the old beam is the fallback
var npc_knocked := {}
var affinity = preload("res://game/life/npc/Affinity.gd").new() # 3c Task 4: villager affinity (the _aff_* hooks)
var cam_shake := 0.0
var land_squash := 0.0
var land_impact := 0.0
var prev_on_floor := true
var prev_fall_speed := 0.0

var people: Array = []
var npc_states := {}
var npc_rigs := {}
var cars: Array = []
var car_states := {}
var vehicles = null # game/life/Vehicles.gd: the procedural traffic (replaces the legacy Car_ boxes)
var dog: Node3D
var buffalo: Node3D
var flag: Node3D
var kite: Node3D
var bees: Array = []
var _bee_seen := false # W1.13: the ong mật album note fires once per session
var rats: Array = []
var birds: Array = []
var bird_wings := {}
var fishes: Array = []
var fish_tails := {}
var wildlife: Array = []
var wildlife_parts := {}
var clouds: Array = []
var books: Array = []
var entity_bases := {}
var books_taken := 0
var talk_count := 0

var trunk_spots: Array = []
var water_spots: Array = []
var falling_leaves: Array = []
var butterflies: Array = []
var fireflies: Array = []
var firefly_group: Node3D
var ghosts: Array = []
var ghost_group: Node3D
var manor_ghosts: Array = []
var motes: Array = []
var world_labels: Array = []

var toast_label: Label
var prompt_label: Label
var clock_label: Label
var toast_time := 0.0
var toast_priority := false
var toast_queue: Array[String] = []
var ui_tick := 0.0

# --- Foliage / trees ---
var foliage_data: Dictionary = {}
var mountains = null # RealismMountains.gd: the rugged, walkable mountain ground
var world_terrain = null # game/world/WorldTerrain.gd: the streamed outer world's ground (null = no world data)
var world_state = null # game/world/WorldState.gd: per-cell deltas of the outer world (SaveGame v3)
var world_streamer = null # game/world/WorldStreamer.gd: streams the outer world's cells around the player
var city_river = null # game/world/CityRiver.gd: the city river's water at sea level
var world_ocean = null # game/world/Ocean.gd: the outer world's ocean mesh + surf shader (Task 5)
var world_coast = null # game/world/WorldCoast.gd: resort/pier/beach-furniture builder (Task 5)
var world_flora = null # game/world/WorldFlora.gd: trees/shrubs/rocks/tall-plants/grass/seashells builder (Task 4)
var beach_life = null # game/world/BeachLife.gd: people at the resorts' beaches
var city_life = null # game/world/CityLife.gd: city pedestrians, motorbikes, cars
var traffic = preload("res://game/world/Traffic.gd").new() # every moving vehicle's footprint (village, routes, city, trains)
var railway = null # game/world/Railway.gd: the railway loop, its stations, crossings and trains
var wind = null # game/world/Wind.gd: strength / direction of the village wind
var anim_lod = null # game/AnimLod.gd: advances the free-running AnimationPlayers by visibility
var football = null # game/life/FootballField.gd: the kids' football ground behind the school
var power_lines = null # game/world/PowerLines.gd: poles, wires and house drops along every road
var valley_forest = null # game/world/ValleyForest.gd: the forest stands on the mountain ring
var water = null # game/world/WaterSystem.gd: flow field, foam, caustics, ripples of the water shader
var water_bed = null # game/world/WaterBed.gd: the sunk sand-and-gravel bed under the village water
var valley_dressing = null # game/world/ValleyDressing.gd: waterfall rocks and fringe, stream banks, road verges
var backdrop = null # game/world/Backdrop.gd: the mountain ranges past the edge of the world
var valley_clouds = null # game/world/ValleyClouds.gd: cloud caps, low banks, slope and river mist
var transit = null # game/world/Transit.gd: village <-> world roads, buses, bus stops and fares
var world_town = null # game/world/WorldTown.gd: city/hamlet houses, streets, bridges builder (Task 6)
var _terrain_flat_plane: MeshInstance3D = null # terrain.glb's old ±500 m base plane; clipped to the core square once the outer world loads
var _world_toast_ms := 0
var herbs = null # game/mountain/Herbs.gd (wave 4 Task 6): linh chi + lan rừng on cliff ledges
var summits = null # game/mountain/Summits.gd (wave 4 Task 3): summit flags
var foliage_material: ShaderMaterial
var live_trees: Array = []
var pick_fruits: Array = []
var loose_sticks: Array = []
var held_stick: Node3D = null
var climbing: Dictionary = {}

# --- Tool equip (3b Task 1): which tool is in hand_r right now, and the
# lazily-built held-tool meshes for the four bag tools (indexed by item id;
# "gay" reuses held_stick, "tay_khong" shows nothing). ---
var equipped := "tay_khong"
var _known_tools: Array = []
var _known_tools_ready := false # false until the save has loaded, so loading never auto-equips
var held_tool_meshes: Dictionary = {}
var stowed_tool := "" # tool_stow's memory: what to bring back on the next press
var held_tool_modifier = null # game/life/HeldToolModifier.gd: grip + carry pose

# --- Activities / quests ---
var stations: Array = []
var activity: Dictionary = {}
var fruit_taken := 0 # lifetime picks (the HUD heart counter)
var fruit_day := -1 # real_day_index the tree fruit was last checked on; a new day regrows it (FI3)
var _fruit_day_check := 0.0
var school_done := false
var climb_done := false


func _ready() -> void:
	process_priority = 200 # _process (the follow camera) runs last in the frame
	preload("res://game/WindowFit.gd").apply_startup() # a window larger than the screen opens maximised (not for pinned/off-screen runs)
	preload("res://game/ui/Cursor.gd").apply() # the cream-and-gold arrow pointer, also over buttons
	if preload("res://game/DetScan.gd").wanted(): # debug-only det == 0 tracer, off by default
		var ds = preload("res://game/DetScan.gd").new()
		ds.name = "DetScan"
		ds.game = self
		add_child(ds)
	scene_data = _read_manifest()
	if scene_data.is_empty():
		push_error("Godot migration manifest is missing: " + MANIFEST_PATH)
		return

	add_child(scene_root)
	scene_root.name = "ImportedVillage"
	audio = preload("res://game/AudioManager.gd").new() # buses, sfx pool, ambience director, footsteps
	add_child(audio)
	audio.setup(self)
	_create_environment()
	_create_camera()
	_create_lights()
	_add_terrain()
	_add_assets()
	if mountains != null and mountains.ok:
		mountains.adjust_groups(scene_data.get("instanceGroups", []), FoliageCards.read())
	_add_instance_groups()
	_add_colliders()
	_enhance_trees()
	_clear_trail_trees()
	if mountains != null and mountains.ok:
		mountains.build_vegetation(scene_root)
	_setup_player()
	_collect_actors()
	_aff_prepare_clerks() # before retarget_people: shop 2's clerk is built as Cô Lan
	_npc_adult_outfits() # before retarget_people: grown-ups don't wear the pupils' red scarf
	_build_sticks()
	_build_ambience()
	_add_world_labels()
	if "raw" in OS.get_cmdline_user_args(): # capture tool: original flat colours
		get_viewport().debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	else:
		realism.retarget_people(scene_root)
		realism.convert_scene(scene_root)
	_build_hud()
	stations = scene_data.get("gameplay", {}).get("activities", [])
	print("SCENE READY: %d live trees, %d fruits, %d stations" % [live_trees.size(), pick_fruits.size(), stations.size()])
	print("VILLAGE LAMPS turned to face their road: %d" % preload("res://game/life/village/VillageLamps.gd").fix(self))
	_move_gate_post()
	_mount_signs.call_deferred()
	if transit != null and transit.ok:
		transit._clear_verges() # again: the mountain vegetation is planted after the roads
	_setup_combat()
	_setup_home()
	_setup_fishing()
	_setup_archery()
	rat_hunt = preload("res://game/life/activities/RatHunt.gd").new() # the rats + "Cầm rổ bắt chuột" (rat hunt fix)
	add_child(rat_hunt)
	rat_hunt.setup(self)
	_school_setup()
	wind = preload("res://game/world/Wind.gd").new().setup(self)
	add_child(wind) # the wind: flags and tree crowns lean on it
	anim_lod = preload("res://game/AnimLod.gd").new().setup(self)
	add_child(anim_lod) # animals, fish, pupils...: animated only where they can be seen
	preload("res://game/life/village/VillageFlags.gd").build(self) # the two flags as cloth
	add_child(preload("res://game/life/village/PropColliders.gd").new().setup(self)) # benches, counters, cupboards ...: what had no collider
	loose_props = preload("res://game/world/LooseProps.gd").new()
	add_child(loose_props)
	loose_props.setup(self) # jars, baskets, stools ... cut out of the merged meshes: the techniques knock them over
	yard_props = preload("res://game/world/YardProps.gd").new()
	add_child(yard_props)
	yard_props.setup(self) # Meshy jars, baskets, stools, haystacks ... in the yards: knockable too
	_farm_setup()
	_bike_setup() # the player's bicycle (wave 4 Task 1): before the save places it
	_bridges_manor_setup() # solid bridges + Dinh thự hoang's floors, stairs and doors: before ground cover bakes the drawn meshes
	_ground_cover_setup() # after Home: roads, yards and floors get the collision they are drawn with
	_jobs_setup() # villager jobs (3c Task 5): before the save restores them
	_summit_setup() # summit flags (wave 4 Task 3): before the save restores them
	_race_setup() # the races (wave 4 Task 2): after the bike and summits, before the save
	_herb_setup() # rare herbs on cliff ledges (wave 4 Task 6): before the save restores them
	_cave_setup() # Hang Dơi + the flashlight (wave 4 Task 4)
	_treasure_setup() # the 3-chest treasure chain (wave 4 Task 4): before the save restores it
	_wolf_setup() # the mountain wolf packs + Sói đầu đàn (wave 4 Task 5): after the cave, before the save
	vehicles = preload("res://game/life/vehicles/Vehicles.gd").new() # village traffic: after ground cover (wheels sit on the drawn roads)
	add_child(vehicles)
	vehicles.setup(self)
	football = preload("res://game/life/school/FootballField.gd").new().setup(self)
	add_child(football) # the kids' football ground behind the school
	valley_dressing = preload("res://game/world/ValleyDressing.gd").new().setup(self) # the water map first: the forest keeps out of it
	add_child(valley_dressing)
	var wb: Array = preload("res://game/world/WaterBanks.gd").fix(scene_root.get_node_or_null("Collision"), valley_dressing._water, valley_dressing.CELL)
	print("WATER BANKS: %d rock boxes cut back off the water (%d pieces)" % wb) # they stuck out over it: the child stood on the water
	water_bed = preload("res://game/world/WaterBed.gd").new().setup(self, valley_dressing._water) # the old floor cut out, a real bed laid lower
	water = preload("res://game/world/WaterSystem.gd").new().setup(self) # flow field, foam, ripples for every water surface
	add_child(water)
	valley_forest = preload("res://game/world/ValleyForest.gd").new().setup(self)
	add_child(valley_forest) # forest stands over the mountain ring: after the roads, races, summits and cave
	valley_dressing.plant() # after the forest: its clearings are known
	water_bed.dress() # tufts at the waterline, pebbles on the bottom
	valley_clouds = preload("res://game/world/ValleyClouds.gd").new().setup(self)
	add_child(valley_clouds) # after the forest and the backdrop: the mist follows them
	_load_save() # after home exists: SaveGame.apply() also restores home.to_dict()
	_pouch_sync() # a pouch left by a faint in an earlier session is still lying there
	_known_tools = Tools.available(inventory, held_stick != null)
	_known_tools_ready = true
	# settings.cfg is the source of truth for clock mode (Task 2): re-apply it
	# after the save, so SaveGame.apply() can never leave a stale mode.
	clock.set_mode(_load_clock_mode())
	_bind_shop_clerks() # after _collect_actors(): needs npc_states (Task 10)
	_build_shop_lights()
	_npc_life_setup() # villagers' daily schedules: last, once the clerks are bound
	_animal_life_setup() # the animals' brains (R4): after the people, whose roads they share
	_maybe_opening.call_deferred() # a new game starts with the narration and the character creation
	_shader_warm.call_deferred()
	if not preload("res://game/AutoQuality.gd").is_mobile_device() and DisplayServer.get_name() != "headless":
		_capture_mouse.call_deferred()


# The streamed world's materials drawn once in front of the camera while the
# game loads (game/world/ShaderWarm.gd), so their first real draw in play
# compiles nothing.
func _shader_warm() -> void:
	if camera == null or "--no-shader-warm" in OS.get_cmdline_user_args():
		return
	camera.add_child(preload("res://game/world/ShaderWarm.gd").new().setup(self))


# A new game (no name in the profile) opens with the narrator's lines, the
# character creation and Mẹ waking the child (game/story/Opening.gd). Tool scripts
# (--script) and --fresh runs skip it unless --opening is given; --no-opening always skips it.
func _maybe_opening() -> void:
	var Opening = preload("res://game/story/Opening.gd")
	var main := get_tree() != null and get_tree().current_scene == self
	if not Opening.wanted(str(core.get_at("profile/name", "")), OS.get_cmdline_user_args(), main, DisplayServer.get_name() == "headless", OS.get_cmdline_args()):
		return
	opening = Opening.new().setup(self)
	add_child(opening)
	opening.run()


# The player is a boy or a girl (profile/gender; S4). A child's body is the same
# either way, so the girl is the same rig with a girl's hair (RealismCharacters).
func apply_player_gender(gender: String) -> void:
	if realism == null or realism.get("characters") == null or player_visual == null:
		return
	for body in realism.rigs:
		# the rig hangs off the body inside the player model (a "Player" under "Player")
		if is_instance_valid(body) and (body == player_visual or player_visual.is_ancestor_of(body)):
			var info = realism.rigs[body]
			if info is Dictionary and not (info as Dictionary).is_empty():
				realism.characters.set_child_gender(info, gender == "girl")
				return


func _setup_home() -> void:
	home = preload("res://game/life/village/Home.gd").new()
	home.name = "Home"
	add_child(home)
	home.setup(self)


func _setup_fishing() -> void:
	fishing = preload("res://game/life/activities/Fishing.gd").new()
	add_child(fishing)
	fishing.setup(self)


# Archery (3b Task 5): bow draw/shoot, arrows, bird hits. Its hooks here are
# kept in small _archery_* helpers so the fishing code stays untouched.
func _setup_archery() -> void:
	archery = preload("res://game/life/activities/Archery.gd").new()
	add_child(archery)
	archery.setup(self)
	archery_range = preload("res://game/life/activities/ArcheryRange.gd").new()
	add_child(archery_range)
	archery_range.setup(self)
	paintball_gun = preload("res://game/life/activities/paintball/PaintballGun.gd").new()
	add_child(paintball_gun)
	paintball_gun.setup(self)
	paintball_arena = preload("res://game/life/activities/paintball/PaintballArena.gd").new()
	add_child(paintball_arena)
	paintball_arena.setup(self)


# The ranged weapon whose aim drives the camera, the HUD crosshair, the
# upper-body overlay and BowAimModifier: the paint marker while it is in the
# hands (or still lowering), else the bow. Both answer the same calls
# (aiming, aim_blend, aim_dir, overlay_*, steer_body, camera_blend ...).
func aim_source():
	if paintball_gun != null and (paintball_gun.active() or float(paintball_gun.aim_blend) > 0.001):
		return paintball_gun
	return archery


func _archery_camera(desired: Vector3, look: Vector3) -> Array:
	var src = aim_source()
	if src == null:
		return [desired, look]
	return src.camera_blend(desired, look)


func _archery_fov() -> float:
	var src = aim_source()
	return src.fov_offset() if src != null else 0.0


func _archery_free_look() -> bool:
	var src = aim_source()
	return src != null and src.aiming() and not overview


# School lessons (3c Task 3): lớp 3A's teacher, desks and the lesson panel.
# Its hooks here are kept in these _school_* helpers.
func _school_setup() -> void:
	school = preload("res://game/life/school/SchoolDay.gd").new()
	school.name = "SchoolDay"
	add_child(school)
	school.setup(self)


func _school_interact() -> bool:
	return school != null and school.interact(player.position)


func _school_prompt() -> String:
	return school.prompt(player.position) if school != null else ""


# Seated at the desk (and a beat after standing), keys 1–4 answer the lesson:
# no tool cycling, E or any other action key meanwhile.
func _school_input_blocked() -> bool:
	return school != null and school.blocks_input()


func _school_camera(target: Vector3, desired: Vector3) -> Vector3:
	return school.camera_clamp(target, desired) if school != null else desired


func _load_save() -> void:
	if not ("--fresh" in OS.get_cmdline_user_args()): # test/dev runs must never touch the real save file
		preload("res://game/SaveGame.gd").apply(self, preload("res://game/SaveGame.gd").read())
	_core_day_check()
	apply_player_gender(preload("res://game/SaveGame.gd").gender_of(core)) # old saves and new games: a boy until the creation screen says otherwise


func _setup_combat() -> void:
	auto_quality = preload("res://game/AutoQuality.gd").new()
	add_child(auto_quality)
	auto_quality.setup(self) # graphics fitted to the device while playing, no menu level
	fx = preload("res://game/Fx.gd").new()
	add_child(fx)
	fx.setup(self)
	skill_forces = preload("res://game/world/SkillForces.gd").new()
	add_child(skill_forces)
	skill_forces.setup(self)
	stats = preload("res://game/PlayerStats.gd").new()
	skills = preload("res://game/Skills.gd").new()
	combat = preload("res://game/Combat.gd").new()
	combat.setup(self, stats, skills)
	add_child(combat)
	enemies = preload("res://game/Enemies.gd").new()
	enemies.setup(self, combat)
	add_child(enemies)
	player_skills = preload("res://game/PlayerSkills.gd").new()
	player_skills.setup(self, stats, skills, combat)
	add_child(player_skills)
	clock = preload("res://game/life/GameClock.gd").new()
	clock.set_mode(_load_clock_mode())
	inventory = preload("res://game/life/shops/Inventory.gd").new()
	core = preload("res://game/core/CoreState.gd").new()
	core.ensure_seed()
	service = preload("res://game/core/LocalService.gd").new().setup(core, inventory)
	service.on_xp = func(n: int, reason: String) -> void: award_xp(n, reason)
	service.today = func() -> int: return clock.core_day_index()
	service.level = func() -> int: return stats.level
	service.events_emitted.connect(_on_core_events)
	preload("res://game/core/actions/ShopActions.gd").register(service)
	preload("res://game/core/actions/HomeActions.gd").register(service)
	preload("res://game/core/actions/TreasureActions.gd").register(service)
	preload("res://game/core/actions/CombatActions.gd").register(service) # arrest_reward, faint_drop, pouch_pickup
	preload("res://game/core/actions/QuestActions.gd").register(service) # quest_accept, quest_event, quest_abandon
	preload("res://game/core/actions/ChestActions.gd").register(service) # chest_puzzle, chest_try, chest_key
	preload("res://game/core/actions/ArcheryActions.gd").register(service) # archery_result
	preload("res://game/core/actions/PaintballActions.gd").register(service) # paintball_result
	preload("res://game/core/actions/StoryActions.gd").register(service) # story_start, story_step
	preload("res://game/core/actions/ProfileActions.gd").register(service) # profile_set (character creation)
	preload("res://game/core/actions/WorldActions.gd").register(service) # world_subdue, world_new_day, witness
	preload("res://game/core/actions/AlbumActions.gd").register(service) # album_see, album_tem_sync (W1.11)
	preload("res://game/core/actions/DiaryActions.gd").register(service) # diary_note, diary_write (W1.14)
	police = preload("res://game/life/village/Police.gd").new().setup(self)
	camera_crew = preload("res://game/meme/CameraCrew.gd").new().setup(self) # Chú Camera, the ally against Bồn cầu nhảy
	add_child(police)
	register_interactable(police)
	quest_tracker = preload("res://game/quest/QuestTracker.gd").new().setup(self)
	add_child(quest_tracker)
	world_pulse = preload("res://game/world/WorldPulse.gd").new().setup(self)
	add_child(world_pulse) # game.stimuli, the witnesses, world_subdue / world_new_day / quest_repair
	story_runner = preload("res://game/story/StoryRunner.gd").new().setup(self)
	add_child(story_runner) # the first available legend starts itself; bedtime waits for Home.slept
	givers = preload("res://game/quest/Givers.gd").new().setup(self)
	add_child(givers)
	register_interactable(givers) # E at the board / a station: what they offer
	elder = preload("res://game/quest/Elder.gd").new().setup(self)
	add_child(elder)
	register_interactable(elder) # E at ông trưởng thôn: ask for a hint / his quests
	friends = preload("res://game/story/Friends.gd").new().setup(self)
	add_child(friends)
	register_interactable(friends) # E on a friend: the story step's hint or a line of his own
	cay_gao = preload("res://game/story/props/CayGao.gd").new().setup(self)
	add_child(cay_gao) # builds itself once the village exists (and moves under scene_root)
	nha_bia = preload("res://game/story/props/NhaBia.gd").new().setup(self)
	add_child(nha_bia)
	story_folk = preload("res://game/story/props/WhiteLady.gd").new().setup(self)
	add_child(story_folk)
	lam_tac = preload("res://game/story/props/LamTac.gd").new().setup(self)
	add_child(lam_tac) # builds itself once the village exists (and moves under scene_root)
	cay_con = preload("res://game/story/props/CayCon.gd").new().setup(self)
	add_child(cay_con)
	bike_recall = preload("res://game/quest/BikeRecall.gd").new().setup(self)
	add_child(bike_recall)
	register_interactable(bike_recall) # E at the board by the bus stop: pay 10 xu, the bike comes home (priority() puts it before Transit's sign)
	new_day.connect(_quests_new_day) # the intro begins at the first start (quest_auto)
	litter = preload("res://game/quest/Litter.gd").new().setup(self)
	add_child(litter)
	# A sale/drop/chest-move/consumed use all go through Inventory.add/remove,
	# which emit this — revalidate the equipped tool whenever they do (Task 1
	# fix round 1).
	inventory.changed.connect(_validate_equipped)
	inventory.coins_gained.connect(func(_n): if audio != null: audio.play_sfx("coin"))
	chest = preload("res://game/life/shops/Inventory.gd").new()
	chest.max_slots = 40
	chest.coins = 0
	stats.leveled_up.connect(func(l: int):
		if audio != null:
			audio.play_sfx("level_up")
		_toast("Lên cấp %d! Có điểm kỹ năng mới (Tạm dừng → Kỹ năng)." % l, true)
		save_now())
	combat.player_hurt.connect(func(_a):
		player_skills.hurt_anim()
		if audio != null:
			audio.play_sfx("player_hurt", player))
	var hud := get_node_or_null("HUD")
	if hud != null and hud.has_method("attach_combat"):
		hud.attach_combat(self)


func _load_clock_mode() -> String:
	var cfg := ConfigFile.new()
	if cfg.load("user://settings.cfg") == OK:
		return str(cfg.get_value("clock", "mode", "system"))
	return "system"


# Walking into a low ledge (a kerb, a shop's floor, a stair tread, a deck
# edge): if the space STEP_UP higher is clear, lift the player onto it
# instead of stopping dead - CharacterBody3D has no step climbing of its own.
const STEP_UP := 0.45


func _try_step_up(pre_h: Vector3, delta: float) -> void:
	var xf := player.global_transform
	var up := Vector3(0.0, STEP_UP, 0.0)
	if player.test_move(xf, up):
		return # a ceiling right above
	var ahead := pre_h.normalized() * maxf(pre_h.length() * delta, 0.12)
	var raised := xf.translated(up)
	if player.test_move(raised, ahead):
		return # still a wall at step height: a real wall, not a step
	player.global_position += up + ahead
	var col := player.move_and_collide(Vector3(0.0, -STEP_UP - 0.05, 0.0))
	if col == null:
		player.global_position -= up + ahead # nothing to stand on: undo


# F1..F7: jump straight to a region (testing the streamed outer world).
# The outer spots come from the bake's meta.spawn_points; the landing height
# is the terrain there and LoadGuard holds the player until the cell loads.
const QUICK_TRAVEL := [
	["Làng", "village"], ["Ruộng lúa", "paddies"], ["Thành phố", "city"], ["Chợ", "market"],
	["Đồng cỏ", "meadow"], ["Biển Đông", "beach_east"], ["Biển Nam", "beach_south"],
	["Thác & Hang Bí Mật", "cave_secret"], ["Hang Dơi", "cave_doi"],
]


func _quick_travel(i: int) -> void:
	var entry: Array = QUICK_TRAVEL[i]
	var target := Vector2.INF
	var id: String = entry[1]
	var ref_y := 0.0
	if id == "cave_secret" and secret_cave != null:
		# on the pool bank in front of the waterfall, the cave's mouth behind the water
		var ff: Vector3 = valley_dressing.fall_fwd if valley_dressing != null else Vector3(0.0, 0.0, 1.0)
		var pt: Vector3 = secret_cave.mouth + ff * 9.0
		target = Vector2(pt.x, pt.z)
		ref_y = secret_cave.mouth.y
		cam_yaw = atan2(-ff.x, -ff.z)
	elif id == "cave_doi" and cave != null:
		# on the apron in front of the mouth, looking into it (the apron is levelled)
		var pt2: Vector3 = cave.mouth - cave.fwd * 7.0
		target = Vector2(pt2.x, pt2.z)
		ref_y = cave.mouth.y + 0.5
		cam_yaw = atan2(cave.fwd.x, cave.fwd.z)
	elif id == "village":
		# home, never the cave camp (respawn_point() depends on where the last faint was)
		var sp := home_point()
		target = Vector2(sp.x, sp.z)
		ref_y = sp.y
	elif world_terrain != null and world_terrain.ok:
		var pts: Dictionary = world_terrain.meta.get("spawn_points", {})
		if id == "city" and world_town != null and world_town.plan_ready:
			# the sidewalk of street_3 (a main street) just east of the avenue
			for st: Dictionary in world_town.plan.streets:
				if String(st.name) == "street_3":
					var sp: PackedVector2Array = st.pts
					var a2: Vector2 = sp[sp.size() / 2]
					var b2: Vector2 = sp[sp.size() / 2 + 1]
					var tt := (b2 - a2).normalized()
					target = a2 + Vector2(-tt.y, tt.x) * (float(st.w) * 0.5 + 1.5)
		elif id == "market":
			# in front of the market gate, facing it
			for lot: Dictionary in world_terrain.meta.get("lots", []):
				if String(lot.get("kind", "")) == "market":
					var off: Vector3 = Basis(Vector3.UP, float(lot.yaw)) * Vector3(0.0, 0.0, -float(lot.d) * 0.5 - 4.0)
					target = Vector2(float(lot.x) + off.x, float(lot.z) + off.z)
					cam_yaw = float(lot.yaw)
		elif id == "city" and pts.has("city"):
			var c: Array = pts.city
			target = Vector2(float(c[0]), float(c[1]))
		elif pts.has(id if id != "market" else "city"):
			var p: Array = pts[id if id != "market" else "city"]
			target = Vector2(float(p[0]), float(p[1]))
	if target == Vector2.INF:
		_toast("Chưa có vùng này")
		return
	if _bike_riding():
		bike.dismount(true)
	flying = false
	player.velocity = Vector3.ZERO
	target = _free_landing(target, ref_y)
	player.global_position = Vector3(target.x, _ground_height(target.x, target.y, ref_y) + 0.3, target.y)
	last_safe_pos = player.global_position
	notify_teleport()
	_toast("Dịch chuyển: %s (F%d)" % [String(entry[0]), i + 1], true)


# A spot at or near `target` where the child lands clear of everyone: no
# villager, city walker, vendor or shopper within LAND_CLEAR, no collider in
# the capsule, and ground no more than a step off the target's. Rings of
# candidates out to 8 m; the target itself when nothing is free.
const LAND_CLEAR := 1.3


func _free_landing(target: Vector2, ref_y: float) -> Vector2:
	var others: Array[Vector2] = []
	for p in people:
		if p is Node3D and is_instance_valid(p) and (p as Node3D).is_visible_in_tree():
			others.append(Vector2((p as Node3D).global_position.x, (p as Node3D).global_position.z))
	if city_life != null:
		for a: Dictionary in city_life.agents:
			var n = a.get("node")
			if n is Node3D and is_instance_valid(n) and (n as Node3D).visible:
				others.append(Vector2((n as Node3D).global_position.x, (n as Node3D).global_position.z))
	var g0 := _ground_height(target.x, target.y, ref_y)
	var space := get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.3
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = player.collision_mask
	q.exclude = [player.get_rid()]
	for ring in 11:
		var r := float(ring) * 0.8
		var n := 1 if ring == 0 else 6 + ring * 3
		for k in n:
			var a := TAU * float(k) / float(n) + float(ring) * 0.37
			var c := target + Vector2(cos(a), sin(a)) * r
			var ok := true
			for o in others:
				if o.distance_to(c) < LAND_CLEAR:
					ok = false
					break
			if not ok:
				continue
			var g := _ground_height(c.x, c.y, ref_y)
			if absf(g - g0) > 0.6:
				continue
			q.transform = Transform3D(Basis.IDENTITY, Vector3(c.x, g + 0.35 + 0.65 + 0.08, c.y))
			if not space.intersect_shape(q, 1).is_empty():
				continue
			return c
	return target


# Anything that moves the player or camera discontinuously calls this so the
# SDFGI crash guard (Realism._guard_sdfgi) can drop GI across the jump.
func notify_teleport() -> void:
	_cam_jumped = true
	if realism != null:
		realism.notify_teleport()
	if auto_quality != null:
		auto_quality.settle() # the frames after a jump stream and compile: not a slow device
	if ground_cover != null and not ground_cover.done:
		ground_cover.retarget() # still baking: where the player lands comes next (_ground_cover_bake)


func respawn_point() -> Vector3:
	# fainted inside Hang Bí Mật after resting at its camp: wake up there
	if respawn_is_camp():
		return secret_cave.camp_point()
	return home_point()


# True when respawn_point() is the secret cave's camp (the last faint was in
# the cave and the child has rested at the camp once).
func respawn_is_camp() -> bool:
	if secret_cave == null or combat == null or not secret_cave.inside(combat._faint_pos, 2.0):
		return false
	return core != null and core.get_at("profile/flags/cave2_camp", false) == true


# Home: the door of the house, else the road spawn. Does not depend on where
# the child last fainted (F1 "Làng" quick travel uses this).
func home_point() -> Vector3:
	if home != null and home.has_method("door_point"):
		return home.door_point()
	return spawn_point


# Adds n of item id to the bag, toasting "+n Tên" or "Túi đầy!" if it doesn't
# fully fit. Returns the number actually added.
func give_item(id: String, n: int, toast := true) -> int:
	if inventory == null:
		return 0
	var Items = preload("res://game/life/shops/Items.gd")
	var added: int = inventory.add(id, n)
	if added > 0 and audio != null:
		audio.play_sfx("item_pickup")
	if toast and Items.has(id):
		if added >= n:
			_toast("+%d %s" % [added, Items.name_of(id)])
		elif added > 0:
			_toast("+%d %s · Túi đầy!" % [added, Items.name_of(id)])
		else:
			_toast("Túi đầy!")
	return added


# Consumes one food item from the bag: applies its restore effect, plays the
# Consume animation and returns true. False if the item isn't food or isn't
# in the bag.
func use_item(id: String) -> bool:
	if inventory == null or not inventory.has(id):
		return false
	if stats != null and stats.dead:
		return false # no eating while fainted — don't waste the item (Task 8)
	var Items = preload("res://game/life/shops/Items.gd")
	if not Items.has(id):
		return false
	var data: Dictionary = Items.DATA[id]
	if str(data.get("kind", "")) != "food":
		return false
	var restore: Dictionary = data.get("restore", {})
	if stats != null:
		if restore.has("hp"):
			stats.heal(float(restore.hp))
		if restore.has("chi"):
			stats.add_chi(float(restore.chi))
		if restore.has("stamina"):
			stats.stamina = minf(stats.max_stamina(), stats.stamina + float(restore.stamina))
			stats.changed.emit()
	# player_skills.play_clip drives the Consume clip each frame through
	# _player_anim()/anim_override(); no need to call realism.animate directly.
	if player_skills != null:
		player_skills.play_clip("Consume", 1.2)
	inventory.remove(id, 1)
	_toast("Dùng %s" % Items.name_of(id))
	return true


func award_xp(amount: int, reason: String) -> void:
	if stats == null:
		return
	# Show this toast first: if the XP crosses a level, add_xp emits
	# leveled_up synchronously and that handler's toast must win, not be
	# immediately replaced by this one.
	_toast("%s  +%d KN" % [reason, amount])
	stats.add_xp(amount)


func save_now() -> void:
	if "--fresh" in OS.get_cmdline_user_args():
		return # test/dev runs must never touch the real save file
	if stats == null:
		return
	var SaveGame = preload("res://game/SaveGame.gd")
	var data: Dictionary = SaveGame.collect(self)
	if stats.dead:
		# Saving mid-faint (e.g. quitting): store the state the player would
		# wake up in — full vitals, the XP penalty, at the respawn point.
		var revived = preload("res://game/PlayerStats.gd").new()
		revived.from_dict(stats.to_dict())
		revived.revive()
		data.stats = revived.to_dict()
		# Same place Combat._respawn() would actually put the player (home
		# door if there is one, else the road spawn) — not the road spawn
		# unconditionally (Task 6).
		var rp := respawn_point()
		data.pos = [rp.x, rp.y, rp.z]
	SaveGame.write(data)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_now()


func _read_manifest() -> Dictionary:
	var file := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if file == null:
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		push_error("Unable to parse Godot scene metadata: " + json.get_error_message())
		return {}
	return json.data as Dictionary


func _create_environment() -> void:
	realism = preload("res://Realism.gd").new(self)
	environment_settings = realism.create_environment(scene_root)


func _create_camera() -> void:
	camera = Camera3D.new()
	camera.name = "PlayCanvas Camera"
	camera.position = Vector3(0.0, 4.0, 25.0)
	camera.fov = CAM_FOV
	camera.near = 0.08
	camera.far = 16000.0 # the backdrop ranges stand up to ~9 km out
	camera.current = true
	scene_root.add_child(camera)
	# The real game opens in first person; tools, tests, captures and headless
	# runs keep the follow boom (their fixtures assume it).
	var args := OS.get_cmdline_args()
	var scripted: bool = args.has("--script") or args.has("--write-movie") or DisplayServer.get_name() == "headless"
	if not scripted:
		cam_angle = CAM_ANGLE_FIRST


func _create_lights() -> void:
	# A single physically based sun/moon; sky light and GI replace the old
	# cartoon fill, rim and bounce lights.
	sun = realism.create_sun(scene_root)
	realism.update_time(minute, night, 10.0)


func _add_terrain() -> void:
	var packed := _load_packed(TERRAIN_PATH)
	if packed == null:
		return
	var terrain := packed.instantiate()
	_restore_vertex_colors(terrain)
	terrain.name = "Terrain"
	scene_root.add_child(terrain)
	mountains = preload("res://RealismMountains.gd").new(self)
	var rugged: bool = mountains.load_data()
	for mesh_instance in terrain.find_children("", "MeshInstance3D", true, false):
		if rugged and str(mesh_instance.name).begins_with("MountainRing"):
			# replaced by the baked heightfield (RealismMountains.gd)
			mesh_instance.get_parent().remove_child(mesh_instance)
			mesh_instance.free()
			continue
		if not str(mesh_instance.name).begins_with("MountainRing"):
			# terrain.glb's old flat base plane (±500 m); it overlaps the
			# outer world's cells between the core edge (~416 m) and its own
			# edge. _world_setup() shrinks it to the core square once the
			# outer world's data loads (see _clip_flat_plane_to_core).
			_terrain_flat_plane = mesh_instance
		mesh_instance.create_trimesh_collision()
	if rugged:
		mountains.build(scene_root, realism)
	_world_setup()


# The streamed outer world (Outer World phase 1): only when its baked data
# loads; otherwise the game keeps the old 390 m radius. --world-dir=<path>
# points it at another data folder (e.g. a test fixture).
func _world_setup() -> void:
	var t = preload("res://game/world/WorldTerrain.gd").new()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--world-dir="):
			t.data_dir = a.substr(12)
	if not t.load_meta():
		return
	world_terrain = t
	_clip_flat_plane_to_core()
	world_state = preload("res://game/world/WorldState.gd").new()
	world_streamer = preload("res://game/world/WorldStreamer.gd").new()
	add_child(world_streamer)
	world_streamer.setup(self, world_terrain, world_state)
	# Register world_streamer's cell builders here, right after it exists and
	# before the first update() -- a builder registered later never runs for
	# cells that already got built (see WorldStreamer.gd's docstring).
	world_coast = preload("res://game/world/WorldCoast.gd").new().setup(self, world_terrain, world_state)
	add_child(world_coast) # ticks its worker jobs
	world_streamer.register_builder(world_coast)
	world_flora = preload("res://game/world/WorldFlora.gd").new().setup(self, world_terrain, world_state)
	add_child(world_flora)
	# the archery range and the paintball field stay free of world trees and
	# shrubs (with a margin, so the camera behind the player is not in leaves)
	for zone: Array in [preload("res://game/life/activities/ArcheryRange.gd").clear_zone(), preload("res://game/life/activities/paintball/PaintballArena.gd").clear_zone()]:
		world_flora.keep_clear(zone[0], zone[1], zone[2])
	world_streamer.register_builder(world_flora)
	world_town = preload("res://game/world/WorldTown.gd").new().setup(self, world_terrain, world_state)
	add_child(world_town) # ticks the city plan / cell jobs
	world_streamer.register_builder(world_town)
	city_life = preload("res://game/world/CityLife.gd").new().setup(self, world_town)
	add_child(city_life) # the city's pedestrians and traffic
	register_interactable(city_life) # E: talk to city people, buy at market stalls
	transit = preload("res://game/world/Transit.gd").new().setup(self)
	add_child(transit) # roads, buses and bus stops between the village and the world
	register_interactable(transit)
	railway = preload("res://game/world/Railway.gd").new().setup(self)
	add_child(railway) # the railway loop round the valley: track, stations, crossings, trains
	power_lines = preload("res://game/world/PowerLines.gd").new().setup(self)
	add_child(power_lines) # the electricity network along the roads
	beach_life = preload("res://game/world/BeachLife.gd").new().setup(self, world_terrain)
	add_child(beach_life) # swimmers, sunbathers, strollers at the resorts
	world_ocean = preload("res://game/world/Ocean.gd").new()
	add_child(world_ocean)
	world_ocean.setup(self, world_terrain)
	city_river = preload("res://game/world/CityRiver.gd").new()
	add_child(city_river)
	city_river.setup(self) # water in the city river (after the ocean: it stops where the sea starts)
	backdrop = preload("res://game/world/Backdrop.gd").new().setup(self)
	add_child(backdrop) # range behind range round the landward sides


# terrain.glb's flat base plane used to span the whole old ±500 m playable
# radius; the outer world's cells now render the ground from the core edge
# (~416 m) out to 2048 m, so the plane must not stick out past the core
# square any more (it would double-render, and z-fight, under cells 416-500
# m out). Rebuild its local transform so its footprint exactly matches
# world_terrain.core instead of the original 500 m square. Keeping the Y
# scale/origin untouched preserves its thin below-sea-level thickness.
func _clip_flat_plane_to_core() -> void:
	if _terrain_flat_plane == null or world_terrain == null or not world_terrain.ok:
		return
	var c: Rect2 = world_terrain.core
	var half_x := c.size.x * 0.5
	var half_z := c.size.y * 0.5
	var cx := c.position.x + half_x
	var cz := c.position.y + half_z
	var t := _terrain_flat_plane.transform
	var b := t.basis
	b.x = b.x.normalized() * half_x
	b.z = b.z.normalized() * half_z
	_terrain_flat_plane.transform = Transform3D(b, Vector3(cx, t.origin.y, cz))


func _add_assets() -> void:
	for asset in scene_data.get("assets", []):
		if asset.get("kind") == "instancedPrefab":
			continue
		var instance := _instantiate_asset(asset)
		if instance != null:
			scene_root.add_child(instance)


const INSTANCE_TILE := 32.0

func _add_instance_groups() -> void:
	for group in scene_data.get("instanceGroups", []):
		var source_asset := _asset_by_id(str(group.get("assetId", "")))
		if source_asset.is_empty():
			continue
		# "_xf": transforms already moved onto the rugged mountain ground,
		# null where RealismMountains culled a tree off rock or the path
		var transforms: Array = group.get("_xf", group.get("transforms", [])).filter(func(t): return t != null)
		if transforms.is_empty():
			continue
		var packed := _load_packed("res://assets/" + str(source_asset.get("file", "")))
		if packed == null:
			continue
		var template := packed.instantiate()
		_restore_vertex_colors(template)
		var mesh_entries: Array = []
		for mesh_instance in template.find_children("", "MeshInstance3D", true, false):
			mesh_entries.append([mesh_instance.mesh, _relative_transform(template, mesh_instance)])
		template.free()
		# one MultiMesh per 32 m tile, not one across the whole village: each
		# tile is frustum/shadow-cascade culled and picks its own mesh LOD
		var tiles := {}
		for t in transforms:
			var tx: Transform3D = t if t is Transform3D else _transform_from_matrix(t.get("localMatrix", []))
			# W4 fix (15/11/2026): the corridor is tested against every mesh
			# part's real position - the parts sit at their own offset inside
			# the packed asset (entry[1]), and the holder under scene_root
			# carries the export's ~1 mm root offset while the roads are laid
			# out in world space. Testing the bare group origin let plants
			# stand in the roads (mesh_852 at -108,-85.7).
			var in_corridor := false
			for entry in mesh_entries:
				var part: Transform3D = scene_root.global_transform * (tx * (entry[1] as Transform3D))
				if _flora_on_corridor(part.origin.x, part.origin.z):
					in_corridor = true
					break
			if in_corridor:
				continue
			var tk := Vector2i(floori(tx.origin.x / INSTANCE_TILE), floori(tx.origin.z / INSTANCE_TILE))
			if not tiles.has(tk):
				tiles[tk] = []
			tiles[tk].append(tx)
		for entry in mesh_entries:
			for tk: Vector2i in tiles:
				var list: Array = tiles[tk]
				var multimesh := MultiMesh.new()
				multimesh.transform_format = MultiMesh.TRANSFORM_3D
				multimesh.mesh = entry[0]
				multimesh.instance_count = list.size()
				var holder := MultiMeshInstance3D.new()
				holder.name = "%s_mesh%d_%d_%d" % [str(group.get("name", "Instance")), mesh_entries.find(entry), tk.x, tk.y]
				holder.multimesh = multimesh
				scene_root.add_child(holder)
				var xfs: Array = [] # kept for GroundCover.gd: a MultiMesh can't be read back under the headless renderer
				for i in list.size():
					var instance_transform: Transform3D = list[i]
					multimesh.set_instance_transform(i, instance_transform * entry[1])
					xfs.append(instance_transform * entry[1])
				holder.set_meta("instance_xf", xfs)


# The export planted two village trees right in the mountain footpath's line
# (x = 20 behind the football field): a walker on the path ran into their
# trunks. Trees whose trunk stands within TRAIL_CLEAR of the trail's village
# stretch lose their collider and their drawn instances.
const TRAIL_CLEAR := 0.9
var _trail_trees: Array = []


func _is_on_road(x: float, z: float, pad := 0.6) -> bool:
	# W4 fix (15/11/2026): this used to return transit.on_road alone whenever
	# the transit existed, so nothing ever tested the VILLAGE roads and the
	# exported village flora grew straight into the lanes (Thuong: trees and
	# bamboo standing in the middle of the roads). Both are tested now.
	if transit != null and transit.has_method("on_road") and transit.on_road(x, z, pad):
		return true
	if x >= -48.0 - pad and x <= 2.0 + pad and z >= 18.5 - pad and z <= 26.5 + pad:
		return true
	var vnav = preload("res://game/life/npc/VillageNav.gd")
	for r_def in vnav.ROADS:
		var hw: float = float(r_def[1]) + pad
		var pts: Array = r_def[2]
		for k in pts.size() - 1:
			var a := Vector2(float(pts[k][0]), float(pts[k][1]))
			var b := Vector2(float(pts[k + 1][0]), float(pts[k + 1][1]))
			var ab := b - a
			var t := clampf((Vector2(x, z) - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			if (a + ab * t).distance_to(Vector2(x, z)) < hw:
				return true
	return false


# The corridor every piece of scatter flora must keep out of (W4 fix,
# 15/11/2026): the drawn roads - village lanes at their Nav half width, the
# transit roads at their own width - plus FLORA_MARGIN, and the mountain
# footpath's village stretch at TRAIL_PATH_HALF + FLORA_MARGIN. Not just the
# road centre line: half width + 1 m, or the trunks still stripe the surface.
const FLORA_MARGIN := 1.0
const TRAIL_PATH_HALF := 1.1 # the drawn footpath's half width


func _flora_on_corridor(x: float, z: float) -> bool:
	if _is_on_road(x, z, FLORA_MARGIN):
		return true
	if mountains == null or not mountains.ok:
		return false
	var tr: Array = mountains.trail
	for i in mini(tr.size() - 1, 40):
		var a := Vector2(tr[i].x, tr[i].z)
		var b := Vector2(tr[i + 1].x, tr[i + 1].z)
		var ab := b - a
		var t := clampf((Vector2(x, z) - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		if (a + ab * t).distance_to(Vector2(x, z)) < TRAIL_PATH_HALF + FLORA_MARGIN:
			return true
	return false


func _on_trail(x: float, z: float) -> bool:
	if mountains == null or not mountains.ok:
		return false
	var tr: Array = mountains.trail
	for i in mini(tr.size() - 1, 40):
		var a := Vector2(tr[i].x, tr[i].z)
		var b := Vector2(tr[i + 1].x, tr[i + 1].z)
		var ab := b - a
		var t := clampf((Vector2(x, z) - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		if (a + ab * t).distance_to(Vector2(x, z)) < TRAIL_CLEAR:
			return true
	return false


func _clear_trail_trees() -> void:
	for c: Vector2 in _trail_trees:
		preload("res://game/world/AreaClear.gd").clear(scene_root, [c, Vector2(0.0, 1.0), Vector2(0.9, 0.9)])


func _add_colliders() -> void:
	var collision_root := Node3D.new()
	collision_root.name = "Collision"
	scene_root.add_child(collision_root)
	for data in scene_data.get("collision", []):
		var kind := str(data.get("kind", "solid"))
		if mountains != null and mountains.ok and not mountains.adjust_collider(data):
			continue # its tree was culled off the rock (RealismMountains)
		if kind == "trunk":
			var cx := float(data.get("x", 0.0))
			var cz := float(data.get("z", 0.0))
			# world point for the corridor test: the collider sits under
			# scene_root with the export's ~1 mm root offset (W4 fix)
			var wpos: Vector3 = scene_root.global_transform * Vector3(cx, 0.0, cz)
			if _flora_on_corridor(wpos.x, wpos.z):
				_trail_trees.append(Vector2(cx, cz))
				continue # a village tree standing in the trail or road: taken out (_clear_trail_trees)
			trunk_spots.append([cx, cz])
		elif kind == "water" or kind == "canal":
			water_spots.append([float(data.get("x", 0.0)), float(data.get("z", 0.0))])
			continue
		elif kind == "gap":
			continue # a hole cut through the canal bank for a bridge (top 99, bottom -99), not a solid: game/life/Bridges.gd
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		var height := float(data.get("top", 0.0)) - float(data.get("bottom", 0.0))
		box.size = Vector3(float(data.get("rx", 0.5)) * 2.0, height, float(data.get("rz", 0.5)) * 2.0)
		shape.shape = box
		body.position = Vector3(float(data.get("x", 0.0)), float(data.get("bottom", 0.0)) + height * 0.5, float(data.get("z", 0.0)))
		body.add_child(shape)
		collision_root.add_child(body)


func _relative_transform(root: Node3D, node: Node3D) -> Transform3D:
	var result := Transform3D.IDENTITY
	var current := node
	while current != null and current != root:
		result = current.transform * result
		current = current.get_parent()
	return result


func _instantiate_asset(asset: Dictionary) -> Node3D:
	var packed := _load_packed("res://assets/" + str(asset.get("file", "")))
	if packed == null:
		return null
	var instance := packed.instantiate() as Node3D
	if instance != null:
		_restore_vertex_colors(instance)
	if instance == null:
		return null
	instance.name = str(asset.get("name", "Entity"))
	_apply_transform(instance, asset.get("transform", {}))
	return instance


func _load_packed(path: String) -> PackedScene:
	if prefab_cache.has(path):
		return prefab_cache[path]
	var loaded := ResourceLoader.load(path)
	if loaded is PackedScene:
		prefab_cache[path] = loaded
		return loaded
	push_warning("Unable to import GLB: " + path)
	return null


func _asset_by_id(id: String) -> Dictionary:
	for asset in scene_data.get("assets", []):
		if asset.get("id") == id:
			return asset
	return {}


func _restore_vertex_colors(root_node: Node) -> void:
	var meshes := root_node.find_children("", "MeshInstance3D", true, false)
	if root_node is MeshInstance3D:
		meshes.append(root_node)
	for mi: MeshInstance3D in meshes:
		if mi.mesh == null:
			continue
		for surface in mi.mesh.get_surface_count():
			if not (mi.mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR):
				continue
			var original := mi.get_active_material(surface) as BaseMaterial3D
			if original != null and original.vertex_color_use_as_albedo:
				continue
			var colored: BaseMaterial3D
			if original != null:
				colored = original.duplicate() as BaseMaterial3D
			else:
				colored = StandardMaterial3D.new()
			colored.vertex_color_use_as_albedo = true
			colored.vertex_color_is_srgb = true
			colored.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			mi.mesh.surface_set_material(surface, colored)
			mi.set_surface_override_material(surface, colored)


func _apply_transform(node: Node3D, transform_data: Dictionary) -> void:
	if transform_data.has("worldMatrix"):
		node.transform = _transform_from_matrix(transform_data.worldMatrix)
		return
	if transform_data.has("localMatrix"):
		node.transform = _transform_from_matrix(transform_data.localMatrix)
		return
	node.position = _vector3(transform_data.get("position", [0.0, 0.0, 0.0]))
	node.quaternion = _quaternion(transform_data.get("rotationQuaternion", [0.0, 0.0, 0.0, 1.0]))
	node.scale = _vector3(transform_data.get("scale", [1.0, 1.0, 1.0]))


func _transform_from_matrix(values: Array) -> Transform3D:
	if values.size() != 16:
		return Transform3D.IDENTITY
	return Transform3D(
		Basis(
			Vector3(float(values[0]), float(values[1]), float(values[2])),
			Vector3(float(values[4]), float(values[5]), float(values[6])),
			Vector3(float(values[8]), float(values[9]), float(values[10]))
		),
		Vector3(float(values[12]), float(values[13]), float(values[14]))
	)


func _vector3(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))


func _quaternion(values: Array) -> Quaternion:
	return Quaternion(float(values[0]), float(values[1]), float(values[2]), float(values[3]))


func _color(values: Array) -> Color:
	return Color(float(values[0]), float(values[1]), float(values[2]))


# --- Analytic ground height, ported from src/terrain.js ---

func _meadow_bump(x: float, z: float) -> float:
	var n := Vector2((x - 100.0) / 26.0, (z - 2.0) / 30.0).length()
	if n >= 1.0:
		return 0.0
	var e: float = minf(1.0, (1.0 - n) / 0.3)
	return e * (sin(x * 0.31 + 1.1) * 0.4 + cos(z * 0.27 - 0.6) * 0.45 + sin((x + z) * 0.12) * 0.5)


func _raw_terrain(x: float, z: float) -> float:
	var dx := x + 8.0
	var dz := z + 25.0
	var r := Vector2(dx, dz).length()
	var a := atan2(dz, dx)
	var h := 0.0
	var inners := [150.0, 210.0, 278.0]
	var outers := [243.0, 320.0, 395.0]
	var heights := [30.0, 48.0, 64.0]
	for ring in 3:
		var inner: float = inners[ring]
		var outer: float = outers[ring]
		if r < inner - 14.0 or r > outer + 14.0:
			continue
		var wave := 8.0 * sin(a * 3.0 + 0.8) + 5.0 * sin(a * 7.0 + ring)
		var t := clampf((r - inner) / (outer - inner), 0.0, 1.0)
		for k in 5:
			t = clampf((r - inner - wave * sin(t * PI)) / (outer - inner), 0.0, 1.0)
		var v: float = pow(sin(t * PI), 1.45) * (heights[ring] + 10.0 * sin(a * 5.0 + ring * 0.8) + 6.0 * sin(a * 9.0 + 1.4) + 3.4 * sin(a * 17.0))
		if ring == 0 and z > -214.0 and z < -159.0:
			v *= 1.0 - exp(-pow((x - 43.0) / 8.0, 2.0))
		h = maxf(h, v - 0.15)
	return h + _meadow_bump(x, z)


func _terrain_height(x: float, z: float) -> float:
	if x > 16.2 and x < 21.1 and absf(z - 43.0) < 1.7:
		return 0.8
	if Vector2(x - 10.0, z + 101.0).length() < 5.0:
		return 0.58
	if mountains != null and mountains.in_zone(x, z):
		return maxf(mountains.height(x, z), 0.0)
	if world_terrain != null and world_terrain.covers(x, z):
		return world_terrain.height(x, z)
	return _raw_terrain(x, z)


func _floor_height(x: float, z: float) -> float:
	return 0.16 if (x > -44.0 and x < 4.0 and z > -101.0 and z < -55.0) else 0.0


# Dinh thự hoang's floors, landings and stair ramps (game/life/Manor.gd):
# the same surfaces as its colliders.
func _manor_ground(x: float, z: float, ref_y: float) -> float:
	return ManorScript.ground(x, z, ref_y)


func _ground_height(x: float, z: float, ref_y: float = 0.0) -> float:
	var cave_floor := _cave_ground(x, z, ref_y) # inside Hang Dơi (wave 4 Task 4)
	if cave_floor > -INF:
		return cave_floor
	var arch := BridgesScript.arch_ground(x, z) # the arched footbridge and its approach ramps (game/life/Bridges.gd)
	if arch > -INF:
		return maxf(arch, _terrain_height(x, z))
	if x > 4.75 and x < 9.25 and z > -24.15 and z < -21.85:
		return 0.41
	var h := maxf(_terrain_height(x, z), maxf(_floor_height(x, z), _manor_ground(x, z, ref_y)))
	if home_floor_y > 0.0 and home_floor.has_point(Vector2(x, z)):
		return maxf(h, home_floor_y)
	return h


# Where a wandering animal's feet go: the mountain ground under it
# (RealismMountains), else the level it was placed at in the valley.
func _animal_ground(x: float, z: float, base_y: float) -> float:
	if mountains != null and mountains.in_zone(x, z):
		return maxf(mountains.height(x, z), 0.0)
	if world_terrain != null and world_terrain.covers(x, z):
		return maxf(world_terrain.height(x, z), 0.0)
	return base_y


# --- Procedural foliage ---
# The exporter strips round "blob" crowns from the GLBs and records their
# bounding boxes in foliage.json. Each crown is regrown from alpha-cut leaf
# cards (a 2x2 atlas of photographic-style leaf clusters) scattered through
# the crown volume with outward normals, per-card tint and depth AO.
# The card geometry itself is game/FoliageCards.gd (also used by
# FootballField and CaveJungle); _enhance_trees owns the live state here.

func _enhance_trees() -> void:
	foliage_data = FoliageCards.read()
	if foliage_data.is_empty():
		return
	foliage_material = FoliageCards.shader_material()
	var foliage_root := Node3D.new()
	foliage_root.name = "Tán cây"
	scene_root.add_child(foliage_root)
	var crown_boxes: Array = []
	# Instanced batches: one leaf geometry per source file, instanced by the
	# group's transforms split into near/far bands like the original.
	var instanced: Dictionary = foliage_data.get("instanced", {})
	for group in scene_data.get("instanceGroups", []):
		var source_asset := _asset_by_id(str(group.get("assetId", "")))
		var parts: Array = instanced.get(str(source_asset.get("file", "")), [])
		if parts.is_empty():
			continue
		var bands: Array = [[], []]
		for t in group.get("_xf", group.get("transforms", [])):
			if t == null:
				continue
			var tr: Transform3D = t if t is Transform3D else _transform_from_matrix(t.get("localMatrix", []))
			if _flora_on_corridor((scene_root.global_transform * tr).origin.x, (scene_root.global_transform * tr).origin.z):
				continue
			bands[0 if Vector2(tr.origin.x + 8.0, tr.origin.z + 25.0).length() < 145.0 else 1].append(tr)
			for part in parts:
				crown_boxes.append(FoliageCards.xform_box(tr, _vector3(part.get("c", [0, 0, 0])), _vector3(part.get("h", [0, 0, 0]))))
		for band in 2:
			if bands[band].is_empty():
				continue
			var g := FoliageCards.geo_new()
			var pi := 0
			var largest_scale := 1.0
			for placement: Transform3D in bands[band]:
				var scale_value := placement.basis.get_scale().abs()
				largest_scale = maxf(largest_scale, maxf(scale_value.x, maxf(scale_value.y, scale_value.z)))
			for part in parts:
				var unit: bool = Vector3(part.h[0], part.h[1], part.h[2]).length() > 1.5 and largest_scale > 1.5
				FoliageCards.grow(g, {"x": part.c[0], "y": part.c[1], "z": part.c[2], "sx": part.h[0], "sy": part.h[1], "sz": part.h[2]}, float(pi + 7), 0.8 if band == 0 else 0.6, 1.0 / largest_scale, unit)
				pi += 1
			var mesh := FoliageCards.build_leaf_mesh(g)
			if mesh == null:
				continue
			# tiled like the instance groups (culling per tile, not per village)
			var ftiles := {}
			for placement: Transform3D in bands[band]:
				var fk := Vector2i(floori(placement.origin.x / 48.0), floori(placement.origin.z / 48.0))
				if not ftiles.has(fk):
					ftiles[fk] = []
				ftiles[fk].append(placement)
			for fk: Vector2i in ftiles:
				var flist: Array = ftiles[fk]
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = mesh
				mm.instance_count = flist.size()
				for i in flist.size():
					mm.set_instance_transform(i, flist[i])
				var holder := MultiMeshInstance3D.new()
				holder.name = "Foliage %s %s %d_%d" % [source_asset.get("file", ""), "near" if band == 0 else "far", fk.x, fk.y]
				holder.multimesh = mm
				holder.material_override = foliage_material
				holder.set_instance_shader_parameter("palette_mode", 1) # one colour per placed tree
				if band == 1:
					holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				foliage_root.add_child(holder)
	# Placed-asset crowns: world-space leaf geometry grouped into 24 m tiles.
	var tiles := {}
	var bi := 0
	for arr in foliage_data.get("boxes", []):
		if _flora_on_corridor(arr[0], arr[2]):
			continue
		crown_boxes.append({"center": Vector3(arr[0], arr[1], arr[2]), "half": Vector3(arr[3], arr[4], arr[5])})
		var key := Vector2i(int(floor(arr[0] / 24.0)), int(floor(arr[2] / 24.0)))
		if not tiles.has(key):
			tiles[key] = FoliageCards.geo_new()
		FoliageCards.grow(tiles[key], {"x": arr[0], "y": arr[1], "z": arr[2], "sx": arr[3], "sy": arr[4], "sz": arr[5]}, FoliageCards.hash2(arr[0], arr[2]) * 100.0 + float(bi))
		bi += 1
	for key in tiles:
		var tile_mesh := FoliageCards.build_leaf_mesh(tiles[key])
		if tile_mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Leaf branches %d,%d" % [key.x, key.y]
		mi.mesh = tile_mesh
		mi.material_override = foliage_material
		foliage_root.add_child(mi)
	# Live trees (climbable / fruit-bearing), ported from enhanceTrees.
	for cb in crown_boxes:
		var center: Vector3 = cb.center
		var half: Vector3 = cb.half
		if center.y < 2.0 and half.y < 0.65:
			continue
		if Vector2(center.x + 8.0, center.z + 25.0).length() > 145.0:
			continue
		var dup := false
		for tree in live_trees:
			if Vector2(tree.x - center.x, tree.z - center.z).length() < 2.6:
				dup = true
				break
		if dup:
			continue
		var tx := center.x
		var tz := center.z
		var nearest := 3.5
		for spot in trunk_spots:
			var d := Vector2(spot[0] - center.x, spot[1] - center.z).length()
			if d < nearest:
				nearest = d
				tx = spot[0]
				tz = spot[1]
		for tree in live_trees:
			if Vector2(tree.x - tx, tree.z - tz).length() < 1.4:
				dup = true
				break
		if dup:
			continue
		var ground := maxf(0.0, _ground_height(tx, tz))
		if center.y < ground + 2.0:
			continue
		live_trees.append({"x": tx, "z": tz, "ground": ground, "crownY": center.y, "scale": 1.0,
			"kind": "fruit" if FoliageCards.hash2(center.x, center.z) < 0.2 else "shade", "climbable": true,
			"radius": maxf(0.6, half.x), "fruits": [], "cool": -1.0})
	# These original bamboo refuges belong to the bee activity, not harvest trees.
	for spot in [[-2.6, -24.0], [3.5, -23.0]]:
		var ground := maxf(0.0, _ground_height(spot[0], spot[1]))
		live_trees = live_trees.filter(func(t): return Vector2(t.x - spot[0], t.z - spot[1]).length() > 1.4)
		live_trees.append({"x": spot[0], "z": spot[1], "ground": ground, "crownY": ground + 3.5, "scale": 1.0,
			"kind": "bamboo", "climbable": false, "fruits": [], "radius": 1.1, "hide": true, "cool": -1.0})
	# Pickable fruit on the fruit trees.
	var fruit_mesh := SphereMesh.new()
	fruit_mesh.radius = 0.09
	fruit_mesh.height = 0.18
	var fruit_mat := _lit_material("#b89a3b")
	for tree in live_trees.filter(func(t): return t.kind == "fruit").slice(0, 24):
		for i in 3:
			var a := float(i) * 2.4
			var e := MeshInstance3D.new()
			e.name = "Trái cây"
			e.mesh = fruit_mesh
			e.material_override = fruit_mat
			e.position = Vector3(tree.x + cos(a) * 0.65, tree.crownY - 0.35, tree.z + sin(a) * 0.65)
			e.scale = Vector3(0.8, 1.4, 0.8)
			foliage_root.add_child(e)
			pick_fruits.append({"node": e, "tree": tree, "taken": false, "baseY": tree.crownY - 0.35, "home": e.position})
			tree.fruits.append(e.position)


# Mangoes grow back each real day (final fix FI3): on the first check of a
# new real_day_index every picked or shaken-down fruit is back in its crown.
# Returns true if it regrew.
func fruit_regrow_check() -> bool:
	var d := _aff_day()
	if d == fruit_day:
		return false
	var first := fruit_day == -1
	fruit_day = d
	if first:
		return false # start of play / a load: SaveGame already decided
	for f in pick_fruits:
		f.taken = false
		f.node.visible = true
		f.node.position = f.home
		f.baseY = f.home.y
	return true


# Indices of the fruit picked today (saved with fruit_day).
func fruit_picked_indices() -> Array:
	var out := []
	for i in pick_fruits.size():
		if pick_fruits[i].taken:
			out.append(i)
	return out


# --- Trees: climbing, shaking, picking, sticks ---

func _nearest_tree(max_d: float) -> Dictionary:
	var p := player.position
	var best := {}
	var dist := max_d
	for tree in live_trees:
		var d := Vector2(p.x - tree.x, p.z - tree.z).length()
		if d < dist:
			dist = d
			best = tree
	return best


func _nearest_fruit(max_d: float) -> Dictionary:
	var p := player.position
	var best := {}
	var dist := max_d
	for f in pick_fruits:
		if f.taken:
			continue
		var d := p.distance_to(f.node.position)
		if d < dist:
			dist = d
			best = f
	return best


# quiet: shaken by a technique's shock wave (SkillForces): no toast, no fov punch.
func _shake_tree(tree: Dictionary, quiet := false) -> void:
	if audio != null: audio.play_sfx("tree_shake", Vector3(tree.x, tree.crownY, tree.z))
	if enemies != null and Vector2(tree.x - BEE_TREE.x, tree.z - BEE_TREE.y).length() < 3.5:
		enemies.spawn_swarm(Vector3(BEE_TREE.x, maxf(0.0, _ground_height(BEE_TREE.x, BEE_TREE.y)), BEE_TREE.y))
	if tree.get("cool", -1.0) > elapsed:
		return
	tree.cool = elapsed + 1.4
	if not quiet:
		fov_punch = minf(10.0, fov_punch + 2.0)
	var li := 0
	for leaf in falling_leaves:
		if li >= 8:
			break
		leaf.node.position = Vector3(tree.x + randf() * 2.0 - 1.0, tree.crownY, tree.z + randf() * 2.0 - 1.0)
		li += 1
	var dropped := false
	for f in pick_fruits:
		if not f.taken and f.tree == tree:
			f.node.position = Vector3(tree.x + 0.4, tree.ground + 0.35, tree.z + 0.3)
			f.baseY = tree.ground + 0.35
			dropped = true
			break
	if dropped or not quiet:
		_toast("Rung cây — một quả rơi xuống!" if dropped else "Tán cây rung, lá rơi xào xạc.")


func _start_climb(tree: Dictionary) -> void:
	var p := player.position
	climbing = {"tree": tree, "height": maxf(1.1, p.y - tree.ground + 0.2), "angle": atan2(p.x - tree.x, p.z - tree.z)}
	flying = false
	fall_speed = 0.0
	roll_left = 0.0
	if wings_node:
		wings_node.visible = false
	_toast("Chui vào bụi tre." if tree.kind == "bamboo" else "Leo cây · Space lên · C xuống · E nhảy xuống")


func _drop_from_tree() -> void:
	if climbing.is_empty():
		return
	climbing = {}
	player.velocity.y = 1.2
	_toast("Nhảy xuống.")


func _build_sticks() -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.035
	mesh.bottom_radius = 0.035
	mesh.height = 0.95
	var mat := _lit_material("#7a5a38")
	var i := 0
	for spot in trunk_spots:
		if i % 173 != 0:
			i += 1
			continue
		var index := loose_sticks.size()
		var angle := float(index) * 2.4
		var sx: float = spot[0] + cos(angle) * 1.1
		var sz: float = spot[1] + sin(angle) * 1.1
		var stick := MeshInstance3D.new()
		stick.name = "Cành cây"
		stick.mesh = mesh
		stick.material_override = mat
		stick.position = Vector3(sx, maxf(0.0, _ground_height(sx, sz)) + 0.07, sz)
		stick.rotation_degrees = Vector3(78.0, float(index * 137 % 360), 12.0)
		scene_root.add_child(stick)
		loose_sticks.append(stick)
		i += 1


func _nearest_loose_stick() -> Node3D:
	var p := player.position
	var best: Node3D = null
	var dist := 1.9
	for stick in loose_sticks:
		if not is_instance_valid(stick) or stick.get_meta("taken", false):
			continue
		var d := Vector2(p.x - stick.position.x, p.z - stick.position.z).length()
		if d < dist:
			dist = d
			best = stick
	return best


func _pick_up_stick(stick: Node3D) -> void:
	stick.set_meta("taken", true)
	if held_stick != null and is_instance_valid(held_stick) and held_stick != stick:
		held_stick.visible = false # only one stick in hand: the old one is dropped for good
	held_stick = stick
	var arms: Array = player_rig.get("arms", [])
	var hand: Node3D = player_rig.get("realism", {}).get("hand_r")
	if hand != null:
		stick.reparent(hand)
		stick.position = Vector3.ZERO
		stick.rotation_degrees = Vector3(80.0, 0.0, 0.0)
		stick.scale = Vector3.ONE / maxf(0.01, float(player_rig.realism.get("scale", 1.0)))
	elif arms.size() > 1 and arms[1] != null:
		stick.reparent(arms[1])
		stick.position = Vector3(0.02, -0.52, 0.1)
		stick.rotation_degrees = Vector3(24.0, 0.0, 14.0)
	else:
		stick.visible = false
	_toast("Nhặt được cành cây · nhấn Q để vung gậy / rung cây.")
	equip("gay")


# The BoneAttachment3D at hand_r, resolved the same lazy way realism.animate()
# resolves it (retarget_people() has already built it by _ready() time, but
# player_rig only caches it once animate() runs a frame) — so equip() and
# SaveGame.apply() can reach it immediately, before the first physics frame.
func _player_hand() -> Node3D:
	var info: Dictionary = player_rig.get("realism", {})
	if info.is_empty() and realism != null:
		var legs: Array = player_rig.get("legs", [])
		if legs.size() > 0 and legs[0] != null:
			info = realism.rigs.get(legs[0].get_parent(), {})
			if not info.is_empty():
				player_rig["realism"] = info
	return info.get("hand_r")


# Swaps the visible held-tool mesh in hand_r to `id` (from Tools.CYCLE) and
# remembers it for save/load. Exposed for PlayerSkills (Q swing) and later
# tasks (fishing, archery) to read `equipped`. Refuses anything the player
# doesn't actually have (Tools.available()) — "tay_khong" is always allowed.
func equip(id: String, toast := true) -> void:
	if not Tools.CYCLE.has(id):
		return
	if not (id in Tools.available(inventory, held_stick != null)):
		return
	equipped = id
	var hand := _player_hand()
	if held_stick != null:
		held_stick.visible = (id == "gay")
	for tool_id in Tools.BAG_TOOLS:
		if tool_id == id:
			var node := _held_tool_node(tool_id, hand)
			if node != null:
				node.visible = true
		elif held_tool_meshes.has(tool_id):
			held_tool_meshes[tool_id].visible = false
	if toast:
		_toast("Cầm: %s" % Tools.name_of(id))


# X: put the current tool away instantly (tay_khong), remembering it so a
# second press brings it straight back — quicker than cycling through
# Tools.CYCLE with 1/2 to get back to bare hands and again to the same tool.
# Pure toggle logic lives in Tools.toggle_stow (tests/test_tools.gd).
func _toggle_stow() -> void:
	var r := Tools.toggle_stow(equipped, stowed_tool, Tools.available(inventory, held_stick != null))
	stowed_tool = r.stowed
	if r.equipped == equipped:
		return # nothing to stow and nothing remembered to bring back
	var was := equipped
	equip(r.equipped, false)
	if r.equipped == "tay_khong":
		_toast("Cất %s" % Tools.name_of(was).to_lower())
	else:
		_toast("Lấy lại: %s" % Tools.name_of(r.equipped))


# Revalidates `equipped` whenever the bag changes (sell, drop, move to the
# chest, a consumed use) — if it's no longer in Tools.available(), fall back
# to "tay_khong" and hide the held mesh. Connected to inventory.changed.
func _validate_equipped() -> void:
	var avail := Tools.available(inventory, held_stick != null)
	var valid := Tools.validate(equipped, avail)
	if valid != equipped:
		equip(valid, false)
	# A bag tool the player just got (bought, taken from the chest) goes
	# straight into the hand, so a new rod or bow works without knowing key 1.
	if _known_tools_ready:
		for id in avail:
			if id != "tay_khong" and id != "gay" and not (id in _known_tools):
				equip(id, false)
				_toast("Đang cầm: %s (phím 1 / 2 để đổi đồ)" % preload("res://game/life/shops/Items.gd").name_of(id), true)
				break
	_known_tools = avail.duplicate()


# Lazily builds and caches the held mesh for a bag tool, parented into
# hand_r the first time it's needed (hand_r may not exist yet at save-load
# time, before the player rig's realism info is resolved).
func _held_tool_node(id: String, hand: Node3D) -> Node3D:
	if held_tool_meshes.has(id):
		return held_tool_meshes[id]
	if hand == null:
		return null
	var node := _build_held_tool(id)
	if node == null:
		return null
	node.visible = false
	hand.add_child(node)
	node.scale = Vector3.ONE / maxf(0.01, float(player_rig.get("realism", {}).get("scale", 1.0)))
	held_tool_meshes[id] = node
	return node


func _build_held_tool(id: String) -> Node3D:
	match id:
		"can_cau":
			return HeldToolMeshes.rod(_lit_material("#b89a55"))
		"cung":
			return HeldToolMeshes.bow(_lit_material("#7a5a38"), HeldToolMeshes.metal_material("#e8e2d0", 0.0, 0.6))
		"sung_son":
			return preload("res://game/life/activities/paintball/PaintballMeshes.gd").marker(0)
		"cung_sung":
			return HeldToolMeshes.bow(_lit_material("#3b2a1e"), HeldToolMeshes.metal_material("#f0ead8", 0.0, 0.5))
		"cuoc":
			return HeldToolMeshes.hoe(_lit_material("#8a6a42"), HeldToolMeshes.metal_material("#8c9296", 0.65, 0.35))
		"binh_tuoi":
			return HeldToolMeshes.watering_can(HeldToolMeshes.metal_material("#9aa3a6", 0.5, 0.4), HeldToolMeshes.metal_material("#7d8488", 0.5, 0.45))
		"den_pin":
			return _cave_torch_mesh()
		"kiem_go", "gay_tam_vong", "na_cao_su", "quat_ba_tieu":
			var w: Node3D = WeaponMeshes.wooden_sword() if id == "kiem_go" else (WeaponMeshes.bamboo_staff() if id == "gay_tam_vong" else (WeaponMeshes.quat_ba_tieu() if id == "quat_ba_tieu" else WeaponMeshes.slingshot()))
			var holder := Node3D.new() # tilted like the held stick (the scale goes on this node)
			holder.name = w.name
			w.rotation_degrees = Vector3(80.0, 0.0, 0.0) if id != "quat_ba_tieu" else Vector3(55.0, 0.0, 0.0) # the fan stands more upright
			holder.add_child(w)
			return holder
		"ro": # the rổ of "Cầm rổ bắt chuột" (RatHunt shows it while the hunt runs)
			return preload("res://game/life/activities/RatHunt.gd").build_held_basket()
		_:
			return null


func _pick_fruit(f: Dictionary) -> void:
	if audio != null: audio.play_sfx("fruit_pick", f.node.position)
	f.taken = true
	f.node.visible = false
	fruit_taken += 1
	fov_punch = minf(10.0, fov_punch + 1.5)
	# Show the flavor toast first so it doesn't replace the "+N KN" (or a
	# level-up) toast that award_xp shows last.
	_toast("Túi đã đầy trái. Ăn dọc đường tới trường nhé!" if fruit_taken >= 6 else "Hái được một quả.")
	award_xp(5, "Hái trái")
	if stats != null:
		stats.add_chi(15.0)
	var added: int = give_item("xoai", 1, false)
	if added == 0:
		_toast("Túi đầy — xoài rơi mất!")
	else:
		# W1.13: the mango really reached the bag — note it (one door).
		AlbumActions.note(self, "hoa", "xoai", "cây xoài")
		# W1.14: the pick is a diary line (spec §3.2 picked_fruit).
		if service != null:
			service.request("diary_note", {"key": "picked_fruit", "args": {"fruit": "xoai"}})


# --- Activities, ported from src/activities.js ---

func _nearest_station() -> Dictionary:
	if not activity.is_empty():
		return {}
	var p := player.position
	var best := {}
	var dist := INF
	for station in stations:
		var pos: Array = station.get("position", [0.0, 0.0, 0.0])
		var target := Vector2(pos[0], pos[2])
		if station.get("id") == "buffalo" and _jobs_buffalo_busy():
			continue # a villager job has the buffalo (3c Task 5)
		if station.get("id") == "dog" and dog != null:
			target = Vector2(dog.position.x, dog.position.z)
		var d := Vector2(p.x, p.z).distance_to(target)
		if d < float(station.get("radius", 2.4)) and d < dist:
			dist = d
			best = station
	return best


func _spawn_props(items: Array, prop_name: String, mesh: Mesh, mat: Material) -> Array:
	var out := []
	var index := 0
	for item in items:
		var e := MeshInstance3D.new()
		e.name = prop_name
		e.mesh = mesh
		e.material_override = mat
		e.position = Vector3(item.x, item.y, item.z)
		scene_root.add_child(e)
		out.append({"node": e, "taken": false, "index": index})
		index += 1
	return out


func _begin_activity(station: Dictionary) -> void:
	activity = {"id": station.id, "name": station.name, "elapsed": 0.0, "distance": 0.0, "height": 1.0, "score": 0.0, "hint": "F để làm", "cooldown": 0.0}
	var id := str(station.id)
	match id:
		"dog":
			activity.hint = "chạy 120 m"
			_toast("Chó bắt đầu đuổi! Tự chạy · A/D né · chạy đủ 120 m để thoát.")
		"bees":
			activity.hint = "nấp vào tre / bụi cầu"
			_toast("Đàn ong bay ra! Chạy tới bụi tre hoặc bụi cạnh cầu rồi E để nấp.")
		"kite":
			activity.hint = "F căng dây"
			_toast("Đang thả diều thật · nhấn F để căng dây, chạy để lấy gió.")
		"mango":
			activity.hint = "F hái xoài"
			_toast("Hái xoài trên cây nhà bác Tư · F với quả, đừng để bác Tư bắt!")
		"buffalo":
			activity.hint = "lùa trâu vào bãi"
			_toast("Đi ra sau trâu, lùa nó sang bãi cỏ bên phải (vòng rơm).")
		"cicada":
			var bug_mesh := SphereMesh.new()
			bug_mesh.radius = 0.07
			bug_mesh.height = 0.14
			activity.bugs = _spawn_props([
				{"x": -2.4, "y": 1.3, "z": -9.0}, {"x": -1.2, "y": 1.45, "z": -8.2},
				{"x": -3.1, "y": 1.2, "z": -7.4}, {"x": -2.0, "y": 1.55, "z": -10.0}
			], "Ve dế", bug_mesh, _lit_material("#6f8f44"))
			_toast("Nghe ve kêu · lại gần rồi F bắt vào lồng. Cần 3 con.")
		"hut":
			var leaf_mesh := BoxMesh.new()
			leaf_mesh.size = Vector3(1.0, 1.0, 1.0)
			activity.leaves = _spawn_props([
				{"x": -13.0, "y": 0.13, "z": 29.0}, {"x": -12.5, "y": 0.13, "z": 29.7},
				{"x": -12.4, "y": 0.13, "z": 28.6}, {"x": -13.4, "y": 0.13, "z": 29.4},
				{"x": -12.1, "y": 0.13, "z": 29.2}, {"x": -13.2, "y": 0.13, "z": 28.4}
			], "Lá chuối", leaf_mesh, _lit_material("#7ca758"))
			for leaf in activity.leaves:
				leaf.node.scale = Vector3(0.5, 0.08, 1.1)
			_toast("Nhặt lá chuối (F) rồi mang tới khung nhà (F) để lợp mái.")
		"chores":
			_toast("Đứng cạnh bàn bếp, F nhặt từng bó rau. Cần 6 bó.")
		"rats":
			if rat_hunt != null:
				rat_hunt.begin() # resets the 5 rats, basket in hand, its own toast
		"swim":
			_toast("Bơi tới ba phao vàng trên ao. E để lên bờ.")
			if audio != null:
				audio.play_sfx("water_splash_big", player)
		"top":
			activity.momentum = 0.0
			_toast("F giật dây, giữ con quay đứng càng lâu càng tốt.")
		"rope":
			_toast("Space nhảy khi dây quét sát chân. Đủ 8 vòng.")
		_:
			_toast(str(station.name) + " · nhấn F để thực hiện, E để kết thúc.")


func _end_activity(won: bool = false) -> void:
	if activity.is_empty():
		return
	_toast(("Hoàn thành: " if won else "Đã dừng: ") + str(activity.name))
	if won:
		award_xp(60, "Thắng trò chơi")
	if kite != null:
		kite.scale = Vector3(0.55, 0.55, 0.55)
	for b in activity.get("bugs", []):
		b.node.visible = false
	for l in activity.get("leaves", []):
		l.node.visible = false
	if activity.id == "swim":
		player.position = Vector3(33.0, maxf(0.0, _ground_height(33.0, 54.0)), 54.0)
		notify_teleport()
	if activity.id == "rats" and rat_hunt != null:
		rat_hunt.end()
	activity = {}


func _act_in_activity() -> void:
	if activity.is_empty() or activity.get("cooldown", 0.0) > 0.0:
		return
	activity.cooldown = 0.28
	fov_punch = minf(10.0, fov_punch + 1.0)
	var p := player.position
	match str(activity.id):
		"mango":
			var fruit := _nearest_fruit(3.2)
			if not fruit.is_empty():
				fruit.taken = true
				fruit.node.visible = false
				activity.score += 1
				fruit_taken += 1
				_toast("Hái được xoài! Bác Tư phát hiện — chạy!")
				activity.id = "dog"
				activity.name = "Bác Tư và chó đang đuổi!"
				activity.hint = "chạy 120 m"
				activity.distance = 0.0
			else:
				_toast("Với lên cành có quả rồi F.")
		"cicada":
			var bug := {}
			for b in activity.get("bugs", []):
				if not b.taken and Vector2(p.x - b.node.position.x, p.z - b.node.position.z).length() < 1.8:
					bug = b
					break
			if not bug.is_empty():
				bug.taken = true
				bug.node.visible = false
				activity.score += 1
				if activity.score >= 3:
					_end_activity(true)
				else:
					_toast("Bắt được ve · %d/3" % int(activity.score))
			else:
				_toast("Lại gần tiếng ve rồi F.")
		"hut":
			if activity.get("carrying", false) and Vector2(p.x + 10.0, p.z - 29.0).length() < 2.3:
				activity.carrying = false
				activity.score += 1
				if activity.score >= 6:
					_end_activity(true)
				else:
					_toast("Lợp mái · %d/6" % int(activity.score))
			elif not activity.get("carrying", false):
				for leaf in activity.get("leaves", []):
					if not leaf.taken and Vector2(p.x - leaf.node.position.x, p.z - leaf.node.position.z).length() < 1.6:
						leaf.taken = true
						leaf.node.visible = false
						activity.carrying = true
						_toast("Đã nhặt lá · mang tới khung nhà.")
						break
		"chores":
			if Vector2(p.x + 14.5, p.z - 5.8).length() < 2.4:
				activity.score += 1
				if activity.score >= 6:
					_end_activity(true)
				else:
					_toast("Nhặt rau · %d/6" % int(activity.score))
		"rats":
			if rat_hunt != null:
				rat_hunt.press() # slam the basket (RatHunt: cone test, trap, score, win)
		"top":
			activity.momentum = minf(28.0, activity.get("momentum", 0.0) + 11.0)
			_toast("Giật dây!")
		"kite":
			activity.height = minf(22.0, activity.height + 1.2)
		_:
			_toast(str(activity.name) + ": đã thực hiện một lượt.")


func _update_activity(delta: float, time: float) -> void:
	if activity.is_empty():
		return
	activity.elapsed += delta
	activity.cooldown = maxf(0.0, activity.get("cooldown", 0.0) - delta)
	var p := player.position
	match str(activity.id):
		"dog":
			if dog == null:
				return
			activity.distance += delta * 7.4
			dog.position = Vector3(lerpf(dog.position.x, p.x, minf(1.0, delta * 3.6)), absf(sin(time * 10.0)) * 0.08, p.z + 3.1)
			dog.rotation_degrees = Vector3(0.0, 180.0, 0.0)
			if activity.distance >= 120.0:
				_end_activity(true)
		"bees":
			var i := 0
			for bee in bees:
				bee.position = Vector3(p.x + sin(time * 7.0 + i * 2.4) * 0.65, p.y + 1.1 + cos(time * 6.0 + i) * 0.35, p.z + 1.7 + cos(time * 5.0 + i * 2.4) * 0.55)
				i += 1
		"kite":
			if kite == null:
				return
			var wind := Vector2(preload("res://game/MovementInput.gd").axis("move_left", "move_right"), preload("res://game/MovementInput.gd").axis("move_back", "move_forward")).length()
			activity.height = clampf(activity.height + delta * (wind * 1.8 + 0.22), 1.0, 22.0)
			kite.position = Vector3(p.x - 6.0 + sin(time) * 1.2, p.y + activity.height, p.z - 9.0 + cos(time * 0.7))
			kite.rotation_degrees = Vector3(8.0, sin(time) * 14.0, sin(time * 1.4) * 9.0)
			kite.scale = Vector3.ONE
			if activity.height > 18.0:
				_end_activity(true)
		"buffalo":
			if buffalo == null or buffalo.has_meta("job_hold"):
				return # a villager job holds the buffalo: the herding game can't move or finish it
			var b := buffalo.position
			var dx := b.x - p.x
			var dz := b.z - p.z
			var d := Vector2(dx, dz).length()
			if d < 3.6 and d > 0.4:
				buffalo.position.x += dx / d * delta * 1.05
				buffalo.position.z += dz / d * delta * 1.05
				buffalo.rotation_degrees.y = rad_to_deg(atan2(dx / d, dz / d))
			if Vector2(buffalo.position.x - 31.0, buffalo.position.z + 8.0).length() < 2.6:
				_end_activity(true)
		"cicada":
			var i := 0
			for bug in activity.get("bugs", []):
				if bug.taken:
					continue
				bug.node.position = Vector3(-2.4 + sin(time * 1.2 + i) * 1.1, 1.3 + sin(time * 2.0 + i) * 0.12, -9.0 + cos(time + i) * 0.8)
				i += 1
		"top":
			activity.momentum = maxf(0.0, activity.get("momentum", 0.0) - delta * 2.2)
			if activity.momentum > 8.0:
				activity.score += delta
			if activity.score > 12.0:
				_end_activity(true)
		"rope":
			var phase: float = activity.elapsed * 3.1
			var beat := int(floor((phase + PI) / TAU))
			var prev: int = activity.get("beat", -2147483648)
			if beat != prev:
				if prev != -2147483648:
					if not player.is_on_floor() and Vector2(p.x, p.z).distance_to(Places.xz("rope_spot")) < 1.6:
						activity.score += 1
						_toast("Qua dây · %d/8" % int(activity.score))
					else:
						activity.hits = activity.get("hits", 0) + 1
				activity.beat = beat
			if activity.get("score", 0.0) >= 8:
				_end_activity(true)
			elif activity.get("hits", 0) >= 3:
				_end_activity(false)
		"swim":
			activity.hint = "bơi tới phao"


# --- Quests ---

# The old daily objectives list is gone (plan 3, Q4): the Sổ tay and the pinned
# quest line (GameHUD.quest_hud) show the quest book. This shim stays for callers
# that were not touched: _refresh_quests() (VillageJobs, Summits, SaveGame) re-reads
# the HUD line, quietly while it is still settling (a load is not news).
func _refresh_quests() -> void:
	var hud := get_node_or_null("HUD")
	if hud != null and hud.get("quest_hud") != null:
		hud.quest_hud.refresh(float(hud.quest_hud.settle) > 0.0)


# new_day (game start and each 6:00): the intro chain begins if it has not (the
# board's postings are VillageJobs' business). Fire and forget: the service answers at once.
func _quests_new_day(_season := {}) -> void:
	if service != null:
		await service.request("quest_auto")
		await service.request("technique_items") # the Quạt Ba Tiêu, if it was lost (plan 4b I3)
	_bike_new_day()


# new_day: a lost bike (400 m from home, or in water) that nobody rides is brought home;
# Mẹ says the police did it (Bicycle.on_new_day, plan 3 Q7).
func _bike_new_day() -> void:
	if bike != null and bike.has_method("on_new_day"):
		bike.on_new_day()


var _cave2_entry_sent := false


# The player stands inside the secret cave: profile/flags/cave2_entered (once).
func _cave2_first_entry() -> void:
	if _cave2_entry_sent or service == null:
		return
	_cave2_entry_sent = true
	await service.request("cave2_enter")


# --- Player ---

func _setup_player() -> void:
	var info := {}
	for person in scene_data.get("gameplay", {}).get("people", []):
		if person.get("name") == "Player":
			info = person
			break
	var spawn := _vector3(info.get("position", [0.0, 0.0, 16.0]))

	player = CharacterBody3D.new()
	player.name = "PlayerController"
	# Mountain walking (RealismMountains keeps walkable ground under ~48 deg;
	# its cliffs are steeper): climb what a child could scramble up, stay
	# glued to rough ground on the way down, same speed up and down hill.
	player.floor_max_angle = deg_to_rad(50.0)
	player.floor_snap_length = 0.6
	player.floor_constant_speed = true
	spawn.y = maxf(_ground_height(spawn.x, spawn.z), spawn.y)
	player.position = spawn + Vector3(0.0, 0.5, 0.0)
	spawn_point = player.position
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.6
	shape.shape = capsule
	shape.position.y = 0.8
	player.add_child(shape)
	scene_root.add_child(player)

	var model := scene_root.find_child("Player", true, false)
	if model != null and model != player:
		model.reparent(player)
		model.transform = Transform3D.IDENTITY
		model.scale = Vector3(0.94, 0.94, 0.94)
		player_visual = model
		player_rig = {
			"legs": [model.find_child("PlayerLeg_L", true, false), model.find_child("PlayerLeg_R", true, false)],
			"arms": [model.find_child("PlayerArm_L", true, false), model.find_child("PlayerArm_R", true, false)]
		}
	_build_wings()
	_build_kame()


func _build_kame() -> void:
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(0.55, 0.85, 1.0, 0.92)
	glow.emission_enabled = true
	glow.emission = Color("#5fc4ff")
	glow.emission_energy_multiplier = 3.5
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	kame_ball = MeshInstance3D.new()
	var ball_mesh := SphereMesh.new()
	ball_mesh.radius = 0.5
	ball_mesh.height = 1.0
	kame_ball.mesh = ball_mesh
	kame_ball.material_override = glow
	kame_ball.visible = false
	scene_root.add_child(kame_ball)
	kame_beam_root = Node3D.new()
	kame_beam_root.visible = false
	scene_root.add_child(kame_beam_root)
	var beam_mat := glow.duplicate() as StandardMaterial3D
	beam_mat.emission = Color("#3fa8ff")
	beam_mat.emission_energy_multiplier = 4.5
	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.55
	cyl.height = KAME_RANGE
	beam.mesh = cyl
	beam.material_override = beam_mat
	beam.rotation_degrees.x = 90.0
	beam.position.z = KAME_RANGE * 0.5
	kame_beam_root.add_child(beam)
	var core := MeshInstance3D.new()
	var core_cyl := CylinderMesh.new()
	core_cyl.top_radius = 0.15
	core_cyl.bottom_radius = 0.2
	core_cyl.height = KAME_RANGE
	core.mesh = core_cyl
	var core_mat := glow.duplicate() as StandardMaterial3D
	core_mat.emission = Color("#ffffff")
	core_mat.emission_energy_multiplier = 6.0
	core.material_override = core_mat
	core.rotation_degrees.x = 90.0
	core.position.z = KAME_RANGE * 0.5
	kame_beam_root.add_child(core)
	kame_light = OmniLight3D.new()
	kame_light.light_color = Color("#7fd0ff")
	kame_light.omni_range = 16.0
	kame_light.shadow_enabled = false
	kame_light.visible = false
	scene_root.add_child(kame_light)


func _wing_mesh(side: float) -> ArrayMesh:
	var verts := PackedVector3Array([
		Vector3(0, 0, 0),
		Vector3(side * 0.6, 0.32, 0.02),
		Vector3(side * 1.02, 0.1, -0.16),
		Vector3(side * 0.66, -0.08, -0.34),
		Vector3(side * 0.3, -0.1, -0.18)
	])
	var normals := PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	var indices := PackedInt32Array([0, 1, 4, 1, 3, 4, 1, 2, 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_wings() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#efe3c2")
	material.emission_enabled = true
	material.emission = Color("#2c2413")
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	wings_node = Node3D.new()
	wings_node.name = "PlayerWings"
	wings_node.visible = false
	wings_node.position = Vector3(0.0, 1.32, -0.18)
	player.add_child(wings_node)
	for side in [-1.0, 1.0]:
		var wing := MeshInstance3D.new()
		wing.mesh = _wing_mesh(side)
		wing.material_override = material
		wing.position = Vector3(side * 0.17, 0.05, 0.04)
		wings_node.add_child(wing)
		if side < 0.0:
			wing_l = wing
		else:
			wing_r = wing


# Realistic character state for the player's UAL animation set.
func _player_anim(moving: bool, sprint: bool) -> String:
	var still := _player_anim_still(moving, sprint)
	if still != "":
		_idle_t = 0.0
		_idle_var_left = 0.0
		return still
	var aim_src = aim_source()
	if aim_src != null and aim_src.aiming():
		# the bow (or the marker) up: the legs walk (backward when moving away from the aim)
		# or stand; WeaponOverlay lays the bow clip over them
		_idle_t = 0.0
		_idle_var_left = 0.0
		if moving:
			return "Walk" if aim_src.backpedal else ("Player_Sprint" if sprint else "Player_Jog")
		return "Idle"
	if moving:
		_idle_t = 0.0
		_idle_var_left = 0.0
		return "Player_Sprint" if sprint else "Player_Jog"
	return _idle_variety()


# Every state that owns the body (skills, fishing, flight, swimming, a jump...);
# "" when the child just stands or runs.
func _player_anim_still(moving: bool, _sprint: bool) -> String:
	if player_skills != null:
		var forced: String = player_skills.anim_override()
		if forced != "":
			return forced
	if fishing != null:
		var fishing_anim: String = fishing.pose_anim()
		if fishing_anim != "":
			return fishing_anim
	if rat_hunt != null:
		var rat_anim: String = rat_hunt.pose_anim(moving) # basket slam / creeping (Z)
		if rat_anim != "":
			return rat_anim
	# Kamehameha (game/KameAnimations.gd): both arms stay thrust out for as
	# long as the beam pours (kame_pose_left), not just the 0.9 s hit window
	if kame_pose_left > 0.0 or kame_beam_left > 0.0:
		return "Kame_Push"
	if kame_charge > 0.0:
		# a quick tap (chi ball) never winds up into the stance
		return "Kame_Charge" if _kame_hold > 0.15 else "Spell_Simple_Idle"
	if attack_left > 0.0:
		return "Sword_Attack"
	if roll_left > 0.0:
		return "Crouch_Idle"
	if flying:
		# the player's Meshy flight (superhero dive / arms-wide hover); bodies without
		# them fall back to the swim clips (RealismCharacters.play)
		return "Fly_Fwd" if moving else "Fly_Idle"
	if sea_swimming:
		return "Swim_Fwd" if moving else "Swim_Idle"
	if airborne:
		return "Jump"
	return ""


# Standing still the child breathes and looks round (Idle), and every so often
# stretches, fidgets or peers about (the player's Meshy idle variants, when the
# rig has them). Anything else the body does resets the wait.
var _idle_t := 0.0
var _idle_next := 9.0
var _idle_var := ""
var _idle_var_left := 0.0
const IDLE_VARIANTS := ["Idle_Stretch", "Idle_Fidget", "Idle_LookAround"]

func _idle_variety() -> String:
	var dt := get_process_delta_time()
	if _idle_var_left > 0.0:
		_idle_var_left -= dt
		return _idle_var
	_idle_t += dt
	if _idle_t < _idle_next:
		return "Idle"
	_idle_t = 0.0
	_idle_next = randf_range(7.0, 14.0)
	var anim: AnimationPlayer = player_rig.get("realism", {}).get("anim")
	if anim == null:
		return "Idle"
	var have: Array = IDLE_VARIANTS.filter(func(n): return anim.has_animation(n))
	if have.is_empty():
		return "Idle"
	_idle_var = have[randi() % have.size()]
	_idle_var_left = anim.get_animation(_idle_var).length
	return _idle_var


func _animate_character(rig: Dictionary, time: float, moving: bool) -> void:
	# the player's clip is chosen by _player_anim; requesting a second clip
	# here each frame would restart the animation and freeze the player
	if realism != null and not is_same(rig, player_rig):
		realism.animate(rig, "Walk" if moving else "Idle")
	var amount := 0.58 if moving else 0.04
	for index in 2:
		var leg: Node3D = rig.get("legs", [null, null])[index]
		var arm: Node3D = rig.get("arms", [null, null])[index]
		var phase := time * (10.0 if moving else 2.0) + index * PI
		if leg != null:
			leg.rotation_degrees.x = sin(phase) * amount * 45.0
		if arm != null:
			arm.rotation_degrees.x = sin(phase + PI) * amount * 35.0


# The roofed gate post the export left standing in the middle of the paved lane
# east of Nhà em (mesh_666 at x 6.45, z 29.54): it and its three collision boxes
# step 4.8 m east onto the verge, clear of the lane and of anything else.
const GATE_POST := Vector3(6.45, 0.0, 29.54)
const GATE_POST_SHIFT := Vector3(4.8, 0.0, 0.0)

func _move_gate_post() -> void:
	var root := get_node_or_null("/root/Village/ImportedVillage")
	if root == null:
		return
	var post := root.get_node_or_null("mesh_666") as Node3D
	if post == null:
		return
	var mi := post.get_node_or_null("mesh_666") as MeshInstance3D
	var c: Vector3 = (mi.global_transform * mi.get_aabb()).get_center() if mi != null else post.global_position
	if Vector2(c.x - GATE_POST.x, c.z - GATE_POST.z).length() > 0.5:
		return # already moved, or the scene changed
	post.global_position += GATE_POST_SHIFT
	var moved := 0
	var col := root.get_node_or_null("Collision")
	if col != null:
		for b in col.get_children():
			if not (b is StaticBody3D):
				continue
			for cs in b.get_children():
				if cs is CollisionShape3D:
					var g: Vector3 = (cs as CollisionShape3D).global_position
					if Vector2(g.x - GATE_POST.x, g.z - GATE_POST.z).length() < 0.8:
						(b as Node3D).global_position += GATE_POST_SHIFT
						moved += 1
						break
	print("GATE POST moved off the lane (%d collision boxes)" % moved)


func _toggle_fly() -> void:
	flying = !flying
	fall_speed = 0.0
	airborne = false
	roll_left = 0.0
	fly_idle = 0.0
	if wings_node:
		wings_node.visible = flying
	if flying:
		var p := player.position
		player.position.y = maxf(_ground_height(p.x, p.z), 0.0) + 0.5
		fall_speed = 4.5
		_stamina_fall_toasted = false
		_toast("Mọc cánh! Giữ Space bay lên · WASD lượn ngang · C lượn xuống — thả hết phím là rơi.")
		if audio != null:
			audio.play_sfx("wings_flap", player)
	else:
		# Manual landing (V toggle) skips _land_from_flight, so mirror its
		# cleanup here: clear a stuck dive flag and start the flight cooldown.
		if player_skills != null:
			player_skills.diving = false
			skills.trigger("flight")
		_toast("Đã hạ cánh.")
		if audio != null:
			audio.stop_loop("player_glide")


func _land_from_flight() -> void:
	flying = false
	fall_speed = 0.0
	fly_idle = 0.0
	_stamina_fall_toasted = false
	if wings_node:
		wings_node.visible = false
	_toast("Đã hạ cánh.")
	if audio != null:
		audio.stop_loop("player_glide")
	if fx != null and player != null:
		var lp := player.global_position
		if _sea_depth(lp.x, lp.z) > SEA_SWIM_DEPTH:
			fx.splash(Vector3(lp.x, _sea_level(), lp.z), 1.0)
		else:
			fx.dust(lp, 0.8)
	if player_skills != null:
		player_skills.on_landed()


# Movement lives in game/PlayerController.gd (one mode per frame: bike,
# locked, fainted, climb, roll, fly, pond, sea, walk); the state it drives
# stays on this node.
func _update_player(delta: float) -> void:
	if player_ctl == null:
		player_ctl = preload("res://game/PlayerController.gd").new(self)
	player_ctl.update(delta)


func _ease_out_back(t: float) -> float:
	var c1 := 1.70158
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(t - 1.0, 3.0) + c1 * pow(t - 1.0, 2.0)


func _fire_kame(dmg := 40.0, width := 1.0) -> void:
	kame_beam_left = KAME_TIME
	kame_pose_left = KAME_POSE_TIME
	kame_width = width
	cam_shake = 0.55
	fov_punch = minf(10.0, fov_punch + 7.0)
	_toast("KAMEHAMEHA!!!")
	if audio != null:
		audio.play_sfx("kame_blast", player)
	var dir := Vector3(sin(heading_angle), 0.0, cos(heading_angle))
	if not is_instance_valid(_kame_vfx):
		# fired without a held charge on screen (tools, tests): start the VFX
		# here and jump straight into the blast
		_kame_vfx_spawn(dir)
	if is_instance_valid(_kame_vfx):
		_kame_vfx.beam_width = 0.45 + (width - 1.0) * 0.3
		_kame_vfx.power = 0.6 + (width - 1.0) * 0.3
		_kame_vfx.charging = false
		_kame_vfx.aim(dir)
		_kame_vfx.release()
	if fx != null:
		# the release kicks up dust round the feet and throws leaves down the beam
		fx.dust(player.global_position, 1.3 + (width - 1.0) * 0.5)
		fx.leaf_whirl(player.global_position + Vector3(0.0, 0.4, 0.0) + dir * 0.8, dir + Vector3(0.0, 0.35, 0.0), 1.6)
	var origin := Vector2(player.position.x, player.position.z)
	var dir2 := Vector2(dir.x, dir.z)
	# the trees in the way shake through Combat.hit_beam -> SkillForces, which
	# also throws the villagers it catches (npc_knocked) — dodge only the rest
	if combat != null:
		combat.hit_beam(player.position + Vector3(0.0, 1.12, 0.0), dir, KAME_RANGE, width, dmg, 8.0, {"energy": true, "crit": dmg >= 100.0})
	for person in people:
		if not person.visible or npc_knocked.has(person): # indoors, or already flying
			continue
		var rel := Vector2(person.position.x, person.position.z) - origin
		var along := rel.dot(dir2)
		if along > 0.5 and along < KAME_RANGE and absf(rel.x * dir2.y - rel.y * dir2.x) < 2.6:
			_npc_dodge(person)
	# and the traffic: bikes, cars and buses caught in the beam stop dead —
	# village fleet and the city's own agents alike
	if vehicles != null and vehicles.has_method("beam_hit"):
		vehicles.beam_hit(player.position + Vector3(0.0, 1.0, 0.0), dir, KAME_RANGE, width * 2.0)
	if city_life != null and city_life.has_method("beam_hit"):
		city_life.beam_hit(player.position + Vector3(0.0, 1.0, 0.0), dir, KAME_RANGE, width * 2.0)
	if world_town != null and world_town.has_method("parked_impact"):
		world_town.parked_impact(player.position + Vector3(0.0, 1.0, 0.0), dir, KAME_RANGE, width * 2.0)


# The Kamehameha VFX (game/vfx/kamehameha/): sized for the child, its beam as long
# as the hit and its pour as long as the push pose. `charging` holds it at
# the peak of the charge until _fire_kame releases it.
func _kame_vfx_spawn(dir: Vector3, charging := false) -> void:
	var pack: PackedScene = load("res://game/vfx/kamehameha/kamehameha.tscn")
	if pack == null:
		return
	_kame_vfx = pack.instantiate()
	_kame_vfx.beam_length = KAME_RANGE
	_kame_vfx.beam_width = 0.45
	_kame_vfx.hold_time = KAME_POSE_TIME
	_kame_vfx.rig_scale = 0.5
	_kame_vfx.charging = charging
	_kame_vfx.free_on_finish = true
	scene_root.add_child(_kame_vfx)
	var at := _kame_palms(dir)
	_kame_vfx.global_position = at
	_kame_vfx.ground_offset = player.global_position.y - at.y
	_kame_vfx.play_once(dir)


var _palm_bones := PackedInt32Array()


# World point between the child's palms (the middle knuckles of both hands,
# a few cm out in front): where the ki gathers and the beam leaves. Falls
# back to chest height in front when the realistic rig isn't there.
func _kame_palms(dir: Vector3) -> Vector3:
	_player_hand() # resolves player_rig.realism
	var skel: Skeleton3D = player_rig.get("realism", {}).get("skeleton")
	if skel != null:
		if _palm_bones.is_empty():
			_palm_bones = PackedInt32Array([preload("res://game/PlayerBones.gd").find(skel, "middle_01_l"), preload("res://game/PlayerBones.gd").find(skel, "middle_01_r")])
		if _palm_bones[0] >= 0 and _palm_bones[1] >= 0:
			var mid := (skel.get_bone_global_pose(_palm_bones[0]).origin + skel.get_bone_global_pose(_palm_bones[1]).origin) * 0.5
			return skel.global_transform * mid + dir * 0.07
	return player.position + Vector3(0.0, 0.85, 0.0) + dir * 0.5


func _update_kame(delta: float) -> void:
	cam_shake = maxf(0.0, cam_shake - delta * 1.7)
	kame_pose_left = maxf(0.0, kame_pose_left - delta)
	if stats != null and stats.dead:
		# no charging/firing while fainted; hide any half-charged ball or
		# live beam instead of leaving it frozen on screen
		kame_charge = 0.0
		kame_beam_left = 0.0
		kame_pose_left = 0.0
		_kame_hold = 0.0
		kame_ball.visible = false
		kame_beam_root.visible = false
		kame_light.visible = false
		if is_instance_valid(_kame_vfx):
			_kame_vfx.queue_free()
			_kame_vfx = null
		return
	if kame_charge > 0.0:
		if Input.is_action_pressed("act_kame"):
			kame_charge = minf(1.0, kame_charge + delta / 1.6)
			_kame_hold += delta
			# the beam goes where the child faces, not where the camera looks
			cam_shake = maxf(cam_shake, 0.04 + kame_charge * 0.1)
			# Only announce the full Kamehameha charge once the hold has
			# outlasted the tap window, so a quick chi-ball tap never shows
			# this toast.
			if not _kame_toasted and _kame_hold > 0.25:
				_toast("Ka— me— ha— me— giữ K tụ khí, thả ra để BẮN!")
				_kame_toasted = true
				if audio != null:
					audio.play_sfx("kame_charge", player)
			var dir := Vector3(sin(heading_angle), 0.0, cos(heading_angle))
			var palms := _kame_palms(dir)
			# a real hold (not a chi-ball tap): the VFX gathers the ki in the
			# cupped hands, its swirls wrapping round the child
			if _kame_hold > 0.25 and not is_instance_valid(_kame_vfx):
				_kame_vfx_spawn(dir, true)
			kame_ball.visible = not is_instance_valid(_kame_vfx)
			kame_ball.global_position = palms
			var s := 0.12 + kame_charge * 0.2 + sin(elapsed * 34.0) * 0.015
			kame_ball.scale = Vector3.ONE * s
			# the VFX carries its own light at the palms; a second one there
			# washes the child out white
			kame_light.visible = not is_instance_valid(_kame_vfx)
			kame_light.global_position = palms
			kame_light.light_energy = 1.5 + kame_charge * 3.0
		else:
			if player_skills != null:
				player_skills.release_kame(_kame_hold)
			elif kame_charge >= 0.3:
				_fire_kame()
			# a release that didn't fire (too short, cooldown, no chi): drop
			# the gathered ki instead of leaving it hanging in the air
			if kame_pose_left <= 0.0 and is_instance_valid(_kame_vfx) and _kame_vfx.charging:
				_kame_vfx.queue_free()
				_kame_vfx = null
			_kame_hold = 0.0
			_kame_toasted = false
			kame_charge = 0.0
			kame_ball.visible = false
			kame_light.visible = false
	elif is_instance_valid(_kame_vfx) and _kame_vfx.charging:
		# the charge was cut short (hurt, a menu, a ride): drop the ki
		_kame_vfx.queue_free()
		_kame_vfx = null
	# the VFX stays on the palms while they gather and push; once the arms
	# come down it is left where the beam was fired and fades out there
	if is_instance_valid(_kame_vfx) and (kame_charge > 0.0 or kame_pose_left > 0.0):
		var aim := Vector3(sin(heading_angle), 0.0, cos(heading_angle))
		var at := _kame_palms(aim)
		_kame_vfx.global_position = at
		_kame_vfx.ground_offset = player.global_position.y - at.y
		_kame_vfx.aim(aim)
	if kame_beam_left > 0.0:
		kame_beam_left -= delta
		var t := 1.0 - maxf(0.0, kame_beam_left) / KAME_TIME
		var dir := Vector3(sin(heading_angle), 0.0, cos(heading_angle))
		var origin := player.position + Vector3(0.0, 1.12, 0.0)
		if _kame_vfx == null or not is_instance_valid(_kame_vfx):
			kame_beam_root.visible = true
			kame_beam_root.global_position = origin
			kame_beam_root.rotation.y = heading_angle
			var grow := minf(1.0, t / 0.12)
			var width := (1.0 + sin(elapsed * 55.0) * 0.1) * (1.0 - t * 0.4) * kame_width
			kame_beam_root.scale = Vector3(width, width, grow)
		kame_light.visible = true
		kame_light.global_position = origin + dir * 7.0
		kame_light.light_energy = 4.5 * (1.0 - t)
		if kame_beam_left <= 0.0:
			kame_beam_root.visible = false
			kame_light.visible = false


func _handle_action_keys() -> void:
	if _school_input_blocked():
		return
	if player_skills != null:
		player_skills.process_input(get_physics_process_delta_time())
		if stats.dead:
			return
	# A farm clip, the sleep fade or the school seat owns the player (final
	# fix FI1): no wings, jump, roll, Kame, tool cycling, gift, pickup or E
	# until it lets go. Stats kept ticking in process_input above.
	if movement_locked:
		return
	if _bike_keys():
		return
	if not climbing.is_empty():
		if Input.is_action_just_pressed("act_fly"):
			_drop_from_tree()
		if Input.is_action_just_pressed("act_attack"):
			_shake_tree(climbing.tree)
		return
	var kame_busy := kame_charge > 0.0 or kame_beam_left > 0.0 or kame_pose_left > 0.0
	if Input.is_action_just_pressed("act_kame") and not kame_busy:
		if activity.is_empty() and not flying and roll_left <= 0.0:
			kame_charge = 0.001
			kame_busy = true
			_kame_toasted = false # a short tap must not show the charge toast
	if kame_busy:
		return
	if Input.is_action_just_pressed("move_jump"):
		if not flying and roll_left <= 0.0 and player.is_on_floor():
			player.velocity.y = JUMP_SPEED
			fov_punch = minf(10.0, fov_punch + 4.0)
			if audio != null:
				audio.play_sfx("jump", player)
		elif not flying and not sea_swimming and player_skills != null:
			player_skills.try_double_jump()
	if Input.is_action_just_pressed("act_fly"):
		if not flying and preload("res://game/cave2/FlightRule.gd").blocked(self):
			_toast(preload("res://game/cave2/FlightRule.gd").TEXT, true)
		elif activity.is_empty() and (flying or player_skills == null or player_skills.try_take_off()):
			_toggle_fly()
	if Input.is_action_just_pressed("act_dive"):
		if flying and player_skills != null:
			player_skills.try_dive()
		elif not flying and roll_left <= 0.0 and player.is_on_floor() and (player_skills == null or player_skills.try_dash()):
			roll_left = ROLL_TIME
			if fx != null:
				fx.dust(player.global_position, 0.6)
	if Input.is_action_just_pressed("act_interact"):
		_interact() # fire and forget: it may wait for the service
	if Input.is_action_just_pressed("act_pickup"):
		_pickup()
	if Input.is_action_just_pressed("gift"):
		_aff_gift_nearest()
	if Input.is_action_just_pressed("tool_next"):
		equip(Tools.next(equipped, Tools.available(inventory, held_stick != null)))
	if Input.is_action_just_pressed("tool_prev"):
		equip(Tools.prev(equipped, Tools.available(inventory, held_stick != null)))
	if Input.is_action_just_pressed("tool_stow"):
		_toggle_stow()
	if Input.is_action_just_pressed("toggle_night"):
		_set_time(not night)
	if Input.is_action_just_pressed("toggle_overview"):
		overview = !overview
		notify_teleport()
		_toast("Góc nhìn toàn cảnh — kéo xoay, lăn zoom · Tab quay lại" if overview else "Theo chân học sinh")
	if Input.is_action_just_pressed("toggle_camera"):
		set_cam_angle("follow" if cam_angle == "first" else "first")
		_toast("Góc nhìn thứ nhất" if cam_angle == "first" else "Theo chân học sinh")


# Side effects of any stick swing: villager knock-down and tree shaking.
func _stick_swing() -> void:
	_fp_vm_kick = 1.0 # the viewmodel punches forward on the swing
	if audio != null:
		audio.play_sfx("stick_swing", player)
	if attack_left <= 0.0:
		attack_left = ATTACK_TIME
	var hit_npc := _nearest_person(1.9)
	if hit_npc != null:
		_npc_dodge(hit_npc) # nobody is hit: they say something and step away
	elif city_life != null:
		city_life.poke(player.global_position + Vector3(sin(heading_angle), 0.0, cos(heading_angle)) * 0.8)
	var tree := _nearest_tree(2.2)
	if not tree.is_empty():
		_shake_tree(tree)


const DODGE_LINES := ["Ơ kìa!", "Cẩn thận chứ cháu!", "Úi!"]
var _dodge_count := 0


# A villager near a swing or a beam is never touched: a line floats over the
# head for 1.2 s (picked by SeededRng from the name) and nothing else changes.
func _npc_dodge(person: Node3D) -> void:
	if person == null or not is_instance_valid(person) or person.get_node_or_null("DodgeLine") != null:
		return
	_dodge_count += 1
	var r: RandomNumberGenerator = preload("res://game/core/SeededRng.gd").rng([str(person.name), _dodge_count])
	var l := Label3D.new()
	l.name = "DodgeLine"
	l.text = DODGE_LINES[r.randi() % DODGE_LINES.size()]
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = 40
	l.outline_size = 10
	l.modulate = Color(1.0, 0.95, 0.7)
	l.outline_modulate = Color(0.1, 0.06, 0.02)
	l.pixel_size = 0.004
	l.position = Vector3(0.0, 2.1, 0.0)
	person.add_child(l)
	get_tree().create_timer(1.2).timeout.connect(l.queue_free)


func _nearest_person(max_d: float) -> Node3D:
	var p := player.position
	var best: Node3D = null
	for person in people:
		if not person.visible: # indoors (NpcLife)
			continue
		var d := Vector2(p.x - person.position.x, p.z - person.position.z).length()
		if d < max_d and (best == null or d < Vector2(p.x - best.position.x, p.z - best.position.z).length()):
			best = person
	return best


# One-time pairing of each shop counter to its nearest clerk NPC (Task 10):
# binding by *initial* position, not "is a clerk currently within 5 m",
# means a clerk knocked back by combat still keeps their shop open.
func _bind_shop_clerks() -> void:
	var shops: Array = scene_data.get("gameplay", {}).get("shops", [])
	shop_clerks.resize(shops.size())
	shop_clerk_homes.resize(shops.size())
	for i in shops.size():
		shop_clerks[i] = null
		shop_clerk_homes[i] = Vector3.ZERO
	var clerks: Array = []
	for person in people:
		if str(npc_states.get(person, {}).get("role", "")) == "clerk":
			clerks.append(person)
	for i in mini(shops.size(), Shops.DEFS.size()):
		var pos: Array = shops[i].get("position", [0.0, 0.0, 0.0])
		var shop_xz := Vector2(float(pos[0]), float(pos[2]))
		var best: Node3D = null
		var best_d := INF
		for person in clerks:
			var d := Vector2(person.position.x, person.position.z).distance_to(shop_xz)
			if d < best_d:
				best_d = d
				best = person
		if best != null:
			shop_clerks[i] = best
			shop_clerk_homes[i] = best.position
			clerks.erase(best) # each clerk staffs exactly one shop
			# the counter's recorded position is the open shopfront, on the
			# road side: the clerk faces it, not the shelves (final fix M-clerk)
			shop_clerk_face[best] = atan2(shop_xz.x - best.position.x, shop_xz.y - best.position.z)
			best.rotation.y = shop_clerk_face[best]


# A warm, shadowless lamp-and-bounce fill inside each shop (final fix
# M-shopdark): without it the roofed room is black at dawn and dusk. It sits
# between the clerk and the shopfront, fades with distance, and brightens as
# night falls (an oil lamp) — _update_shop_lights() lerps it by night_blend.
func _build_shop_lights() -> void:
	if not shop_lights.is_empty():
		return
	var shops: Array = scene_data.get("gameplay", {}).get("shops", [])
	for i in mini(shops.size(), shop_clerk_homes.size()):
		var pos: Array = shops[i].get("position", [0.0, 0.0, 0.0])
		var front := Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
		var inner: Vector3 = shop_clerk_homes[i] if shop_clerks[i] != null else front
		var at := Vector3(front.x, front.y, lerpf(front.z, inner.z, 0.6)) # mid-room, off the side walls
		var light := OmniLight3D.new()
		light.name = "Shop fill %d" % i
		light.position = Vector3(at.x, maxf(front.y, 0.0) + 2.2, at.z)
		light.light_color = Color(1.0, 0.88, 0.74)
		light.omni_range = 5.5
		light.omni_attenuation = 1.3
		light.light_energy = SHOP_FILL_DAY
		light.light_specular = 0.15
		light.shadow_enabled = false
		light.distance_fade_enabled = true
		light.distance_fade_begin = 30.0
		light.distance_fade_length = 10.0
		scene_root.add_child(light)
		shop_lights.append(light)


func _update_shop_lights() -> void:
	if shop_lights.is_empty():
		return
	var nb: float = realism.night_blend if realism != null else (1.0 if night else 0.0)
	for light in shop_lights:
		light.light_energy = lerpf(SHOP_FILL_DAY, SHOP_FILL_NIGHT, nb)


# Bound clerks stand facing their shopfront, and turn to a player within
# CLERK_TURN_RANGE (final fix M-clerk).
func _face_clerk(person: Node3D, delta: float) -> void:
	if not shop_clerk_face.has(person):
		return
	var want: float = shop_clerk_face[person]
	if player != null:
		var d := Vector2(player.position.x - person.position.x, player.position.z - person.position.z)
		if d.length() < CLERK_TURN_RANGE and d.length() > 0.2:
			want = atan2(d.x, d.y)
	person.rotation.y = lerp_angle(person.rotation.y, want, minf(1.0, delta * 5.0))


# Index into Shops.DEFS / scene_data.gameplay.shops for the shop whose
# clerk the player can currently trade with (spec A3), or -1: within 2.2 m of
# that shop's bound clerk (the counter's recorded position sits ~3 m off the
# clerk, so measuring from it missed a player standing right at the clerk —
# 3b Task 0). A clerk knocked more than 5 m from where they were bound is
# measured at that bound spot instead, so combat never closes a shop (Task 10).
func _nearest_shop_index() -> int:
	var shops: Array = scene_data.get("gameplay", {}).get("shops", [])
	var p := Vector2(player.position.x, player.position.z)
	for i in mini(shops.size(), Shops.DEFS.size()):
		if i >= shop_clerks.size() or shop_clerks[i] == null or not is_instance_valid(shop_clerks[i]):
			continue
		# 3.2 m: the clerk stands behind the counter, the customer in front of it
		if p.distance_to(_shop_clerk_at(i)) <= 3.2:
			return i
	return -1


# Where shop i's clerk serves from (flat): the clerk, or their post when
# they have wandered more than 5 m off it.
func _shop_clerk_at(i: int) -> Vector2:
	var clerk: Node3D = shop_clerks[i]
	var at := Vector2(clerk.position.x, clerk.position.z)
	if i < shop_clerk_homes.size():
		var bound: Vector3 = shop_clerk_homes[i]
		var bound_xz := Vector2(bound.x, bound.z)
		# off their post, or in the back room after closing (NpcLife)
		if at.distance_to(bound_xz) > 5.0 or not clerk.visible:
			at = bound_xz
	return at


# Shop i is open while its clerk is on shift at the counter (NpcLife's
# schedule); closed, E at the counter only says so, in _prompt and _interact
# alike.
func _shop_is_open(i: int) -> bool:
	return npc_life == null or npc_life.shop_open(i)


func _shop_closed_text() -> String:
	return npc_life.closed_text() if npc_life != null else ""


# Opens (and returns) the ShopPanel for Shops.DEFS[index], reusing one
# already open. Task 8 also calls this directly.
func shops_open(index: int) -> Node:
	if index < 0 or index >= Shops.DEFS.size():
		return null
	return open_shop_def(Shops.DEFS[index])


# Any shop definition (a village counter or a city market stall, Shops.WORLD).
func open_shop_def(def: Dictionary) -> Node:
	if shop_panel != null and is_instance_valid(shop_panel):
		return shop_panel
	var panel := preload("res://game/life/shops/ShopPanel.gd").new()
	var hud := get_node_or_null("HUD")
	if hud != null:
		hud.root.add_child(panel)
	else:
		add_child(panel)
	shop_panel = panel
	_release_mouse()
	panel.closed.connect(func():
		if shop_panel == panel:
			shop_panel = null
		_capture_mouse())
	panel.open(self, def)
	return panel


func _greet_nearest() -> void:
	var p := player.position
	var best: Node3D = null
	var best_d := 3.0
	for person in people:
		if not person.visible: # indoors (NpcLife)
			continue
		var d := Vector2(p.x - person.position.x, p.z - person.position.z).length()
		if d < best_d:
			best_d = d
			best = person
	if best == null:
		return
	var role: String = npc_states.get(best, {}).get("role", "villager")
	# Greeting flavor toast shown first so a first-greet "+N KN" toast wins.
	var line := "Chào cháu! Lúa chín rồi, thơm cả cánh đồng. Đi học ngoan nhé!" if role == "farmer" else "Chào bạn! Trường ở cuối con đường này. Mình cùng đi nhé!"
	if role == "walker": # an extra grown-up on the road (NpcLife)
		line = "Chào cháu! Đi đâu mà vội thế? Nhớ đi bên phải đường nhé."
	_aff_greet_toast(best, line)

	if not best.has_meta("greeted"):
		best.set_meta("greeted", true)
		talk_count = mini(3, talk_count + 1)


# E: drop from tree, end/start an activity, pick up a branch, climb, or greet.
# An interactable may declare `priority() -> int` (default 0): a higher one is asked
# first by E and the prompt, whatever the order of registration (plan 3 final
# fix I3: the quest givers beat the city vendors standing at the same spot; the
# recall board beats the bus ticket sign). Equal priorities keep registration order.
func register_interactable(o) -> void:
	if o == null or (o in interactables):
		return
	var pr := _interactable_priority(o)
	var at := interactables.size()
	for i in interactables.size():
		if _interactable_priority(interactables[i]) < pr:
			at = i
			break
	interactables.insert(at, o)


func _interactable_priority(o) -> int:
	if o != null and is_instance_valid(o) and o.has_method("priority"):
		return int(o.priority())
	return 0


var _interact_busy := false


# E. A coroutine inside (Mẹ's chat and the chests ask the service), but the
# per-frame callers do not wait for it: a second E press while one is pending
# is ignored.
func _interact() -> void:
	if _interact_busy:
		return
	_interact_busy = true
	await _interact_run()
	_interact_busy = false


func _interact_run() -> void:
	# the race start and the bike come first: the village bus station
	# stands right on the road where the bike is ridden and parked
	if _race_interact():
		return
	if _bike_interact():
		return
	for o in interactables:
		if is_instance_valid(o) and o.interact():
			return
	if fishing != null and fishing.active():
		fishing.cancel("Thôi câu.")
		return
	if not climbing.is_empty():
		_drop_from_tree()
		return
	if not activity.is_empty():
		if activity.id == "bees":
			var p := player.position
			var tree := _nearest_tree(2.1)
			if (not tree.is_empty() and (tree.get("kind") == "bamboo" or tree.get("hide", false))) or Vector2(p.x + 2.6, p.z + 24.0).length() < 2.1 or Vector2(p.x - 3.5, p.z + 23.0).length() < 2.1:
				_end_activity(true)
				return
		_end_activity(activity.get("id") == "bees" and activity.get("elapsed", 0.0) > 4.0)
		return
	if home != null and await home.interact(player.position):
		return
	if _manor_interact(): # a door of Dinh thự hoang (same place in _prompt())
		return
	if _farm_interact():
		return
	if _school_interact():
		return
	if await _treasure_interact():
		return
	# A villager with a job E action beats the places around them (final
	# fix M-prompt); _prompt() asks the same question at the same point.
	var giver := _job_giver_first()
	if giver != null and _jobs_interact(str(giver.name)):
		return
	var station := _nearest_station()
	if not station.is_empty():
		_begin_activity(station)
		return
	var stick := _nearest_loose_stick()
	if stick != null:
		_pick_up_stick(stick)
		return
	# A clerk in range beats the tree by the counter (3b Task 0): standing
	# at the shop, E trades rather than climbing the shade tree beside it.
	var shop_i := _nearest_shop_index()
	if shop_i != -1:
		if not _shop_is_open(shop_i):
			_toast(_shop_closed_text())
			return
		shops_open(shop_i)
		return
	var tree := _nearest_tree(1.55)
	if not tree.is_empty() and tree.get("climbable", false):
		_start_climb(tree)
		return
	if _jobs_interact_nearest():
		return
	_greet_nearest()


# F: act inside an activity, otherwise pick a fruit or a floating book.
func _pickup() -> void:
	if not activity.is_empty():
		if activity.id == "kite":
			activity.height = minf(22.0, activity.height + 1.2)
		else:
			_act_in_activity()
		return
	# A bag of rubbish on the stream bank (the ranger's quest, plan 3 Q6) beats casting
	# from the same bank, unless a line is already out.
	if litter != null and (fishing == null or not fishing.active()) and litter.pickup(player.position):
		return
	# Rod in hand (3b Task 3): F casts near water, hooks, reels.
	if equipped == "can_cau" and fishing != null and fishing.press():
		return
	# Stuck arrows and shot birds (3b Task 5), whatever is in hand.
	if archery != null and archery.try_pickup():
		return
	# The pouch left where the player fainted.
	if _pouch_near(POUCH_REACH):
		_pouch_collect()
		return
	var fruit := _nearest_fruit(2.2)
	if not fruit.is_empty():
		_pick_fruit(fruit)
		return
	# Rare herbs on cliff ledges (wave 4 Task 6): linh chi / lan rừng.
	if _herb_pickup():
		return
	# The map fragment at Hang Dơi's sign-post (wave 4 Task 4).
	if _treasure_pickup():
		return
	# A Chìa vạn năng at one of the secret cave's common / good chests (plan 4b M5).
	if cave_chests != null and cave_chests.use_key():
		return
	# A bag of rubbish on the stream bank (the ranger's quest, plan 3 Q6).
	if litter != null and litter.pickup(player.position):
		return
	var p := player.position
	for book in books:
		if not is_instance_valid(book) or not book.visible:
			continue
		var d := Vector2(p.x - book.position.x, p.z - book.position.z).length()
		if d < 2.4:
			book.visible = false
			books_taken += 1
			# Flavor toast first so "+N KN" wins last.
			_toast("Đủ sách rồi. Đến trường thôi!" if books_taken >= books.size() else "Đã nhặt một quyển sách.")
			award_xp(15, "Nhặt sách")
			return
	# Nothing to pick up: F switches the flashlight in hand (wave 4 Task 4).
	_cave_flashlight_toggle()


# --- Actors / ambient life ---

func _collect_actors() -> void:
	var people_meta := {}
	for item in scene_data.get("gameplay", {}).get("people", []):
		people_meta[str(item.get("name", ""))] = item
	for asset in scene_data.get("assets", []):
		var asset_name := str(asset.get("name", ""))
		var node := scene_root.find_child(asset_name, false, false)
		if node == null or asset.get("kind") == "instancedPrefab":
			continue
		entity_bases[node] = node.position
		if asset_name == "Player":
			continue
		if asset_name.begins_with("Person_"):
			people.append(node)
			npc_rigs[node] = {
				"legs": [node.find_child(asset_name + "_Leg_L", true, false), node.find_child(asset_name + "_Leg_R", true, false)],
				"arms": [node.find_child(asset_name + "_Arm_L", true, false), node.find_child(asset_name + "_Arm_R", true, false)]
			}
			var numeric := int(asset_name.get_slice("_", 1))
			var meta: Dictionary = people_meta.get(asset_name, {})
			var role := str(meta.get("role", "student" if (numeric >= 23 and numeric <= 33) or numeric == 39 or numeric == 40 else ("clerk" if numeric >= 34 and numeric <= 36 else ("farmer" if numeric < 11 else "villager"))))
			npc_states[node] = _create_npc_state(node.position, role, people.size() - 1)
		elif asset_name.begins_with("Car_"):
			cars.append(node)
			car_states[node] = _create_car_state(cars.size() - 1)
		elif asset_name == "Dog":
			dog = node # AnimalLife (R4) gives it a brain; home = the Places "dog_home" spot
		elif asset_name == "Buffalo":
			buffalo = node
		elif asset_name == "VillageFlag":
			flag = node
		elif asset_name == "Kite":
			kite = node
		elif asset_name.begins_with("Bee_"):
			bees.append(node)
		elif asset_name.begins_with("Rat_"):
			rats.append(node)
		elif asset_name.begins_with("Bird_"):
			birds.append(node)
			bird_wings[node] = [node.find_child(asset_name + "_Wing_L", true, false), node.find_child(asset_name + "_Wing_R", true, false)]
		elif asset_name.begins_with("Fish_"):
			fishes.append(node)
			fish_tails[node] = node.find_child(asset_name + "_Tail", true, false)
		elif asset_name.begins_with("Wild_"):
			wildlife.append(node)
			var legs := []
			for leg_i in 4:
				legs.append(node.find_child(asset_name + "_Leg_" + str(leg_i), true, false))
			wildlife_parts[node] = {
				"legs": legs,
				"head": node.find_child(asset_name + "_Head", true, false),
				"tail": node.find_child(asset_name + "_Tail", true, false)
			}
		elif asset_name.begins_with("Cloud_"):
			clouds.append(node)
		elif asset_name.begins_with("Book_"):
			books.append(node)


func _create_npc_state(base: Vector3, role: String, index: int) -> Dictionary:
	var points: Array
	if role == "student":
		var loops := [
			[[-20.0, -0.16, -48.0], [-20.0, 0.16, -59.0], [-14.0, 0.16, -68.0], [-20.0, 0.16, -75.0], [-27.0, 0.16, -69.0], [-20.0, 0.16, -61.0]],
			[[-12.0, 0.16, -67.0], [-10.0, 0.16, -75.0], [-17.0, 0.16, -78.0], [-22.0, 0.16, -72.0], [-17.0, 0.16, -67.0]],
			[[-28.0, 0.16, -67.0], [-30.0, 0.16, -76.0], [-23.0, 0.16, -79.0], [-18.0, 0.16, -73.0], [-23.0, 0.16, -67.0]]
		]
		points = loops[index % loops.size()]
	else:
		var reach := 4.2 if role == "farmer" else (0.25 if role == "clerk" else 2.3 + index % 3)
		points = [
			[base.x + reach, base.y, base.z],
			[base.x, base.y, base.z + reach * 0.7],
			[base.x - reach, base.y, base.z],
			[base.x, base.y, base.z - reach * 0.7]
		]
	var nearest := 0
	var nearest_distance := INF
	for i in points.size():
		var d := Vector2(base.x - points[i][0], base.z - points[i][2]).length()
		if d < nearest_distance:
			nearest_distance = d
			nearest = i
	var speed := 0.9 + index % 3 * 0.12 if role == "student" else (0.58 if role == "farmer" else (0.0 if role == "clerk" else 0.48 + index % 4 * 0.08))
	return {"role": role, "points": points, "target": nearest, "speed": speed}


func _create_car_state(index: int) -> Dictionary:
	var routes := [
		[[-98, -40], [-54, -40], [-50, -36], [-50, 52], [-54, 56], [-98, 56], [-102, 52], [-102, -36]],
		[[-72, -8], [-54, -8], [-50, -4], [-50, 20], [-54, 24], [-72, 24], [-76, 20], [-76, -4]]
	]
	return {"points": routes[0 if index < 4 else 1], "target": index % 8, "speed": 2.25 + index % 3 * 0.28}


func _follow_points(node: Node3D, state: Dictionary, delta: float) -> bool:
	var points: Array = state.get("points", [])
	if points.is_empty() or state.get("speed", 0.0) <= 0.0:
		return false
	var position := node.position
	var goal: Array = points[state.target]
	var dx: float = goal[0] - position.x
	var dz: float = (goal[2] if goal.size() > 2 else goal[1]) - position.z
	var length := Vector2(dx, dz).length()
	if length < 0.28:
		state.target = (state.target + 1) % points.size()
		goal = points[state.target]
		dx = goal[0] - position.x
		dz = (goal[2] if goal.size() > 2 else goal[1]) - position.z
		length = Vector2(dx, dz).length()
	if length < 0.001:
		return false
	dx /= length
	dz /= length
	node.position.x += dx * minf(length, state.speed * delta)
	node.position.z += dz * minf(length, state.speed * delta)
	node.rotation.y = atan2(dx, dz)
	return true


func _update_life(delta: float, time: float) -> void:
	if vehicles != null:
		vehicles.update(delta) # the legacy Car_ boxes are hidden; Vehicles.gd drives the traffic
	var daytime := minute >= 330.0 and minute < 1200.0
	var index := 0
	if npc_life != null:
		npc_life.update(delta) # schedules, routes and poses (knocked NPCs: below)
	if animal_life != null:
		animal_life.update(delta, time) # the animals' brains (R4)
	for person in people:
		var state: Dictionary = npc_states[person]
		var knock: Dictionary = npc_knocked.get(person, {})
		if not knock.is_empty():
			if knock.down > 0.0:
				knock.down -= delta
				if knock.down <= 0.0:
					person.rotation.x = 0.0
					person.rotation.z = 0.0
					npc_knocked.erase(person)
			else:
				knock.vel.y -= GRAVITY * 1.35 * delta
				person.position += knock.vel * delta
				person.position.x = clampf(person.position.x, -142.0, 142.0)
				person.position.z = clampf(person.position.z, -122.0, 112.0)
				person.rotate_object_local(Vector3.RIGHT, knock.spin * delta)
				var fall_ground := maxf(_ground_height(person.position.x, person.position.z), 0.0)
				if person.position.y <= fall_ground and knock.vel.y < 0.0:
					person.position.y = fall_ground
					knock.down = 1.5
					person.rotation.x = (PI * 0.5 if randf() < 0.5 else -PI * 0.5)
			_animate_character(npc_rigs[person], time + index * 0.37, true)
			index += 1
			continue
		if npc_life != null:
			index += 1
			continue
		var moving: bool = daytime and state.get("role") != "clerk" and _follow_points(person, state, delta)
		_animate_character(npc_rigs[person], time + index * 0.37, moving)
		var rig: Dictionary = npc_rigs[person]
		if realism != null and state.get("role") == "farmer" and not moving:
			realism.animate(rig, "Fixing_Kneeling")
		elif realism != null and state.get("role") == "clerk":
			realism.animate(rig, "Idle_Talking")
		if state.get("role") == "clerk":
			_face_clerk(person, delta)
		if state.get("role") == "farmer" and not moving:
			var side := 0
			for arm in rig.get("arms", []):
				if arm != null:
					arm.rotation_degrees = Vector3(-30.0 + sin(time * 2.4 + side) * 24.0, 0.0, -12.0 if side else 12.0)
				side += 1
		if state.get("role") == "clerk" and rig.get("arms", []).size() > 0 and rig.arms[0] != null:
			rig.arms[0].rotation_degrees = Vector3(-22.0 + sin(time * 1.7 + index) * 18.0, 0.0, 16.0)
		index += 1

	if buffalo != null and activity.get("id") != "buffalo" and not buffalo.has_meta("job_hold"): # job_hold: led by a villager job (3c Task 5)
		var base: Vector3 = entity_bases.get(buffalo, buffalo.position)
		var angle := time * 0.055
		buffalo.position = Vector3(base.x + sin(angle) * 5.5, base.y + absf(sin(time * 1.2)) * 0.025, base.z + cos(angle) * 3.3)
		buffalo.rotation = Vector3(sin(time * 1.3) * 0.05, angle, 0.0)
		if audio != null and randf() < delta * 0.015:
			audio.play_sfx("buffalo_moo", buffalo)
	if audio != null and minute > 270.0 and minute < 330.0 and randf() < delta * 0.02:
		audio.play_sfx("rooster", Places.point("rooster")) # dawn, near the school yard
	if audio != null and not night and randf() < delta * 0.004:
		audio.play_sfx("hen_cluck", Places.point("hen_yard")) # sparse clucks near the shop yard
	if activity.get("id") != "bees":
		var bee_index := 0
		for bee in bees:
			var angle := time * (1.7 + bee_index % 5 * 0.08) + bee_index * 2.1
			bee.position = Vector3(BEE_TREE.x + sin(angle) * (1.1 + bee_index % 4 * 0.18), 3.25 + sin(time * 3.0 + bee_index) * 0.45, BEE_TREE.y + cos(angle) * (1.0 + bee_index % 3 * 0.2))
			bee_index += 1
		if audio != null and not bees.is_empty():
			audio.play_loop("bee_hive", "bees_buzz", Vector3(BEE_TREE.x, 3.25, BEE_TREE.y))
		# W1.13: standing under the bee tree by day notes ong mật (spec
		# §2.2-6, 8 m, once per session).
		if not _bee_seen and not bees.is_empty() and not night and player != null:
			if Vector2(player.position.x - BEE_TREE.x, player.position.z - BEE_TREE.y).length() <= 8.0:
				_bee_seen = true
				AlbumActions.note(self, "con_trung", "ong_mat", "cây ong")
	if rat_hunt != null:
		rat_hunt.update(delta) # the rats sniff, scurry, flee and hide (RatHunt)
	index = 0
	for bird in birds:
		var base: Vector3 = entity_bases[bird]
		var group := 0 if index < 9 else (1 if index < 26 else 2)
		var speed: float = [0.22, 0.16, 0.27][group]
		var phase: float = time * speed + index * 0.31
		var rx := 18.0 + group * 7.0
		var rz := 12.0 + group * 5.0
		bird.position = Vector3(base.x + sin(phase) * rx, base.y + sin(time * 0.7 + index) * 1.2, base.z + cos(phase) * rz)
		# the model's head is on its local +z: turn it along its path (the
		# derivative of the ellipse), nose a little up when climbing, and
		# banked into the turn (the centre is always on its left)
		var climb := cos(time * 0.7 + index) * 0.7 * 1.2
		var vel := Vector2(cos(phase) * rx, -sin(phase) * rz) * speed
		bird.rotation = Vector3(-atan2(climb, vel.length()) * 0.6, atan2(vel.x, vel.y), -0.22 + sin(time * 0.8 + index) * 0.06)
		var wing_side := 0
		for wing in bird_wings.get(bird, []):
			if wing != null:
				wing.rotation_degrees.z = sin(time * (5.8 + group) + index) * 34.0 * (-1.0 if wing_side else 1.0)
			wing_side += 1
		index += 1
	index = 0
	for fish in fishes:
		var base: Vector3 = entity_bases[fish]
		var phase := time * (0.32 + index % 5 * 0.015) + index
		fish.position = Vector3(base.x + sin(phase) * (2.2 if index < 28 else 0.75), base.y + sin(time * 1.4 + index) * 0.08, base.z + cos(phase) * (1.35 if index < 28 else 3.2))
		fish.rotation.y = -phase
		var tail: Node3D = fish_tails.get(fish)
		if tail != null:
			tail.rotation_degrees.y = sin(time * 7.0 + index) * 28.0
		if audio != null and randf() < delta * 0.01:
			audio.play_sfx("fish_splash", fish)
		index += 1
	index = 0
	for animal in wildlife:
		var base: Vector3 = entity_bases[animal]
		var parts: Dictionary = wildlife_parts[animal]
		var kind: String = "" if index < 9 else ["rabbit", "squirrel", "weasel"][int((index - 9) / 3.0) % 3]
		if kind != "":
			var dart := 2.4 if kind == "squirrel" else (1.7 if kind == "weasel" else 1.2)
			var phase := time * (0.55 + index % 3 * 0.06) * dart + index * 1.7
			var x := base.x + sin(phase) * 3.4
			var z := base.z + cos(phase * 0.9) * 2.6
			var hop := absf(sin(time * 8.0 + index)) * 0.3 if kind == "rabbit" else 0.0
			animal.position = Vector3(x, _animal_ground(x, z, base.y) + hop, z)
			animal.rotation = Vector3(0.0, -phase, sin(time * 7.0 + index) * 0.12 if kind == "weasel" else 0.0)
			var leg_i := 0
			for leg in parts.get("legs", []):
				if leg != null:
					leg.rotation_degrees.x = sin(time * 11.0 + leg_i * PI) * 30.0
				leg_i += 1
			if parts.get("head") != null:
				parts.head.rotation_degrees = Vector3(sin(time * 3.0 + index) * 8.0, sin(time * 1.4 + index) * 12.0, 0.0)
			if parts.get("tail") != null:
				parts.tail.rotation_degrees = Vector3(sin(time * 6.0 + index) * 22.0 if kind == "squirrel" else 0.0, sin(time * 4.0 + index) * 15.0, 0.0)
		else:
			var phase := time * (0.08 + index % 3 * 0.015) + index
			var wx := base.x + sin(phase) * 4.5
			var wz := base.z + cos(phase * 0.8) * 3.1
			animal.position = Vector3(wx, _animal_ground(wx, wz, base.y), wz)
			animal.rotation.y = -phase
			var leg_i := 0
			for leg in parts.get("legs", []):
				if leg != null:
					leg.rotation_degrees.x = sin(time * 3.5 + leg_i * PI) * 18.0
				leg_i += 1
			if parts.get("head") != null:
				parts.head.rotation_degrees = Vector3(sin(time * 0.9 + index) * 5.0, sin(time * 0.5 + index) * 8.0, 0.0)
			if parts.get("tail") != null:
				parts.tail.rotation_degrees = Vector3(0.0, sin(time * 2.2 + index) * 18.0, 0.0)
		index += 1
	index = 0
	for cloud in clouds:
		var base: Vector3 = entity_bases[cloud]
		var drift := fmod(time * (0.8 + index % 4 * 0.13) + index * 31.0, 360.0) - 180.0
		cloud.position = Vector3(base.x + drift, base.y + sin(time * 0.08 + index) * 2.0, base.z + sin(time * 0.05 + index) * 10.0)
		index += 1
	if kite != null and activity.get("id") != "kite":
		kite.rotation_degrees = Vector3(8.0 + sin(time * 0.7) * 4.0, sin(time * 0.45) * 11.0, sin(time * 0.9) * 7.0)
	# (the flag is cloth in the wind now: game/life/VillageFlags.gd)
	index = 0
	for book in books:
		if not is_instance_valid(book) or not book.visible:
			continue
		var base: Vector3 = entity_bases[book]
		book.position = Vector3(base.x, 0.6 + sin(time * 2.0 + index) * 0.12, base.z)
		book.rotation_degrees.y = time * 46.0 + index * 30.0
		index += 1


# --- Ambience ---

func _unlit_material(color_hex: String, opacity: float = 1.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color_hex)
	if opacity < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color.a = opacity
		material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return material


func _lit_material(color_hex: String, emissive_hex: String = "", double_side: bool = false) -> Material:
	if realism != null and emissive_hex == "" and not double_side:
		return realism.prop_material(Color(color_hex))
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color_hex)
	if emissive_hex != "":
		material.emission_enabled = true
		material.emission = Color(emissive_hex)
	if double_side:
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


func _respawn_leaf(leaf: Dictionary) -> void:
	var spot := [0.0, 0.0]
	if trunk_spots.size() > 0:
		spot = trunk_spots[randi() % trunk_spots.size()]
	leaf.node.position = Vector3(spot[0] + randf() * 3.6 - 1.8, 3.6 + randf() * 2.6, spot[1] + randf() * 3.6 - 1.8)


func _build_ambience() -> void:
	var leaf_mesh := QuadMesh.new()
	leaf_mesh.size = Vector2(0.18, 0.28)
	var leaf_mats := [_lit_material("#8eae47", "", true), _lit_material("#b7a444", "", true), _lit_material("#6c994c", "", true)]
	for i in 56:
		var leaf := MeshInstance3D.new()
		leaf.mesh = leaf_mesh
		leaf.material_override = leaf_mats[i % 3]
		scene_root.add_child(leaf)
		var entry := {"node": leaf, "phase": randf(), "speed": 0.45 + randf() * 0.4}
		falling_leaves.append(entry)
		_respawn_leaf(entry)
		leaf.position.y = randf() * 5.5

	var body_mesh := CylinderMesh.new()
	body_mesh.top_radius = 0.04
	body_mesh.bottom_radius = 0.04
	body_mesh.height = 0.36
	var wing_mesh := SphereMesh.new()
	wing_mesh.radius = 0.5
	wing_mesh.height = 1.0
	var body_mat := _lit_material("#4a3d2e")
	var butterfly_colors := ["#f2d06b", "#e8a7c0", "#f4efe0", "#9fc7e8"]
	var butterfly_spots := [[6.5, -10.0], [6.8, 6.0], [-20.0, -68.0], [-24.0, -80.0], [33.0, 40.0], [30.0, 52.0], [-14.0, 8.0], [-25.0, 4.0], [2.0, -32.0], [8.0, 20.0], [-40.0, 30.0], [7.0, -60.0]]
	var spot_i := 0
	for spot in butterfly_spots:
		var b := Node3D.new()
		scene_root.add_child(b)
		var body := MeshInstance3D.new()
		body.mesh = body_mesh
		body.material_override = body_mat
		body.rotation_degrees.x = 90.0
		b.add_child(body)
		var pair := []
		for side in [-1.0, 1.0]:
			var wing := MeshInstance3D.new()
			wing.mesh = wing_mesh
			wing.material_override = _lit_material(butterfly_colors[spot_i % 4])
			wing.position = Vector3(side * 0.055, 0.02, 0.0)
			wing.scale = Vector3(0.3, 0.035, 0.22)
			b.add_child(wing)
			pair.append(wing)
		butterflies.append({"node": b, "left": pair[0], "right": pair[1], "anchor": spot, "phase": randf(), "speed": 0.5 + randf() * 0.4, "r": 1.6 + randf() * 1.8, "color": spot_i % 4, "seen": false})
		spot_i += 1

	firefly_group = Node3D.new()
	firefly_group.name = "Đom đóm"
	firefly_group.visible = false
	scene_root.add_child(firefly_group)
	var glow_mesh := SphereMesh.new()
	glow_mesh.radius = 0.04
	glow_mesh.height = 0.08
	var glow_mat := _unlit_material("#d8ff8a")
	var anchors := []
	for i in 26:
		if water_spots.size() > 0:
			anchors.append(water_spots[(i * 37) % water_spots.size()])
	for i in 10:
		if trunk_spots.size() > 0:
			anchors.append(trunk_spots[(i * 211) % trunk_spots.size()])
	for anchor in anchors:
		var f := MeshInstance3D.new()
		f.mesh = glow_mesh
		f.material_override = glow_mat
		firefly_group.add_child(f)
		fireflies.append({"node": f, "anchor": anchor, "phase": randf(), "speed": 0.3 + randf() * 0.5, "r": 1.1 + randf() * 2.2, "seen": false})

	var dust_mesh := SphereMesh.new()
	dust_mesh.radius = 0.035
	dust_mesh.height = 0.07
	var dust_mat := _unlit_material("#f0e6c4", 0.35)
	var motes_root := Node3D.new()
	motes_root.name = "Bụi nắng"
	scene_root.add_child(motes_root)
	for i in 40:
		var e := MeshInstance3D.new()
		e.mesh = dust_mesh
		e.material_override = dust_mat
		e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		motes_root.add_child(e)
		motes.append({"node": e, "phase": i * 0.37, "r": 4.0 + (i % 5)})

	ghost_group = Node3D.new()
	ghost_group.name = "Ma đêm"
	ghost_group.visible = false
	scene_root.add_child(ghost_group)
	var ghost_mat := StandardMaterial3D.new()
	ghost_mat.albedo_color = Color(0.84, 0.89, 0.97, 0.46)
	ghost_mat.emission_enabled = true
	ghost_mat.emission = Color(0.5, 0.62, 0.8)
	ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var eye_mat := _lit_material("#2c3440")
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.34
	head_mesh.height = 0.68
	var skirt_mesh := CylinderMesh.new()
	skirt_mesh.top_radius = 0.0
	skirt_mesh.bottom_radius = 0.4
	skirt_mesh.height = 0.95
	var arm_mesh := SphereMesh.new()
	arm_mesh.radius = 0.1
	arm_mesh.height = 0.2
	var ghost_spots := [[3.0, -38.0], [-4.0, 16.0], [7.0, -62.0], [-6.0, 28.0], [1.0, -82.0], [10.0, 44.0], [-58.0, 8.0], [-20.0, -44.0]]
	var gi := 0
	for spot in ghost_spots:
		ghosts.append(_spawn_ghost(ghost_group, spot[0], spot[1], ghost_mat, eye_mat, head_mesh, skirt_mesh, arm_mesh))
		ghosts[gi].phase = gi * 1.37
		ghosts[gi].dir = 1.0 if gi % 2 else -1.0
		gi += 1
	# The manor's ghosts are real enemies now (Hồn ma wisps, placed by
	# Enemies.manor_wisp_points()); manor_ghosts stays empty.


func _spawn_ghost(parent: Node3D, x: float, z: float, ghost_mat: Material, eye_mat: Material, head_mesh: Mesh, skirt_mesh: Mesh, arm_mesh: Mesh) -> Dictionary:
	var g := Node3D.new()
	parent.add_child(g)
	var part := func(geo: Mesh, y: float, sx: float, sy: float, sz: float, ox: float, oz: float, mat: Material) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.mesh = geo
		mi.material_override = mat
		mi.position = Vector3(ox, y, oz)
		mi.scale = Vector3(sx, sy, sz)
		g.add_child(mi)
		return mi
	part.call(skirt_mesh, 0.62, 1.0, 1.0, 1.0, 0.0, 0.0, ghost_mat)
	part.call(head_mesh, 1.28, 1.0, 1.0, 1.0, 0.0, 0.0, ghost_mat)
	part.call(arm_mesh, 0.95, 1.0, 1.5, 1.0, -0.36, 0.05, ghost_mat).rotation_degrees.z = 50.0
	part.call(arm_mesh, 0.95, 1.0, 1.5, 1.0, 0.36, 0.05, ghost_mat).rotation_degrees.z = -50.0
	part.call(head_mesh, 1.32, 0.14, 0.17, 0.12, -0.12, 0.27, eye_mat)
	part.call(head_mesh, 1.32, 0.14, 0.17, 0.12, 0.12, 0.27, eye_mat)
	part.call(head_mesh, 1.08, 0.11, 0.16, 0.08, 0.0, 0.29, eye_mat)
	g.position = Vector3(x, 0.4, z)
	return {"node": g, "base": [x, z], "phase": randf() * 6.28, "dir": 1.0 if randf() < 0.5 else -1.0, "drift": 1.0, "floor": 0.0}


func _update_ambience(delta: float, time: float) -> void:
	for leaf in falling_leaves:
		var node: Node3D = leaf.node
		var sway := sin(time * 1.6 + leaf.phase * 6.28)
		node.position.x += sway * delta * 0.8
		node.position.y -= leaf.speed * delta
		node.position.z += cos(time * 1.2 + leaf.phase * 4.0) * delta * 0.5
		node.rotation_degrees = Vector3(time * 55.0 + leaf.phase * 180.0, leaf.phase * 360.0, sway * 24.0)
		if node.position.y < maxf(0.0, _ground_height(node.position.x, node.position.z)) + 0.04:
			_respawn_leaf(leaf)
	for b in butterflies:
		var a: float = time * b.speed + b.phase * 6.28
		var node: Node3D = b.node
		node.position = Vector3(b.anchor[0] + sin(a) * b.r, 0.9 + sin(time * 1.9 + b.phase * 9.0) * 0.45 + sin(a * 0.7) * 0.3, b.anchor[1] + sin(a * 0.83) * b.r)
		node.rotation.y = -a
		var flap := sin(time * 16.0 + b.phase * 7.0) * 0.95
		b.left.rotation_degrees.z = -flap * 55.0
		b.right.rotation_degrees.z = flap * 55.0
		# W1.13: seen once the child comes near (spec §2.2-6, 6 m, once per
		# butterfly per session). Night notes buom_dem whatever the colour.
		if not b.seen and player != null:
			if Vector2(node.position.x - player.position.x, node.position.z - player.position.z).length() <= 6.0:
				b.seen = true
				var id: String = "buom_dem" if night else ["buom_vang", "buom_hong", "buom_trang", "buom_xanh"][int(b.get("color", 0)) % 4]
				AlbumActions.note(self, "con_trung", id, "trên đường đi")

	var drift_ghost := func(gh: Dictionary) -> void:
		var t: float = time * 0.5 + gh.phase
		var gx: float = gh.base[0] + sin(t * 0.7) * 2.4 * gh.drift
		var gz: float = gh.base[1] + cos(t * 0.45) * 5.0 * gh.dir * gh.drift
		var gy: float = 0.95 + sin(time * 1.2 + gh.phase) * 0.32 + (gh.floor if gh.floor > 0.0 else maxf(0.0, _ground_height(gx, gz)))
		gh.node.position = Vector3(gx, gy, gz)
		gh.node.rotation = Vector3(sin(time * 0.9 + gh.phase) * 0.1, sin(t * 0.3) * 0.7, sin(time * 1.5 + gh.phase * 3.0) * 0.12)
	var ambient := night and enemies == null
	if ghost_group.visible != ambient:
		ghost_group.visible = ambient
	if ambient:
		for gh in ghosts:
			drift_ghost.call(gh)
	if firefly_group.visible != night:
		firefly_group.visible = night
	if night:
		for f in fireflies:
			var a: float = time * f.speed + f.phase * 6.28
			var node: Node3D = f.node
			node.position = Vector3(f.anchor[0] + sin(a) * f.r, 0.5 + sin(time * 1.3 + f.phase * 11.0) * 0.5 + sin(a * 0.5) * 0.25, f.anchor[1] + cos(a * 0.9) * f.r)
			var s := 0.6 + absf(sin(time * 2.4 + f.phase * 20.0)) * 0.9
			node.scale = Vector3(s, s, s)
			# W1.13: seen once the child stands near the water (spec §2.2-6,
			# 8 m, once per firefly per session).
			if not f.seen and player != null:
				if Vector2(node.position.x - player.position.x, node.position.z - player.position.z).length() <= 8.0:
					f.seen = true
					AlbumActions.note(self, "con_trung", "dom_dom", "bờ nước")

	var player_pos := player.position
	var mote_i := 0
	for mote in motes:
		var node: Node3D = mote.node
		var a: float = time * 0.35 + mote.phase
		node.position = Vector3(player_pos.x + sin(a) * mote.r, player_pos.y + 1.2 + sin(time * 0.9 + mote_i) * 1.1, player_pos.z + cos(a * 0.8) * mote.r)
		var s := 0.0 if night else 0.6 + absf(sin(time * 2.0 + mote_i)) * 0.8
		node.scale = Vector3(s, s, s)
		node.visible = not night
		mote_i += 1


# --- World labels + HUD ---

func _add_world_labels() -> void:
	var gameplay: Dictionary = scene_data.get("gameplay", {})
	for item in gameplay.get("classrooms", []):
		_make_world_label("LỚP " + str(item.get("name", "")), _vector3(item.get("position", [0, 0, 0])) + Vector3(0, 2.9, 0), Color("#d9bd68"), 15.0, "classroom")
	for item in gameplay.get("shops", []):
		_make_world_label(str(item.get("name", "")), _vector3(item.get("position", [0, 0, 0])) + Vector3(0, 2.5, 0), Color("#78965f"), 24.0, "shop")
	for item in gameplay.get("landmarks", []):
		_make_world_label(str(item.get("name", "")), _vector3(item.get("position", [0, 0, 0])), Color("#8f7bb8"), float(item.get("range", 40)), "landmark")


func _make_world_label(text: String, position: Vector3, color: Color, max_range: float, kind := "") -> void:
	var label := Label3D.new()
	label.text = text
	label.modulate = color
	label.font_size = 64
	label.outline_size = 12
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = position
	scene_root.add_child(label)
	world_labels.append({"node": label, "range": max_range, "kind": kind})


# The shop / classroom names become boards fixed on their facades
# (WorldSigns), once the colliders the facade rays need are in the world.
func _mount_signs() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	print("WORLD SIGNS mounted on their facades: %d / %d" % [preload("res://game/life/village/WorldSigns.gd").mount(self, world_labels), world_labels.size()])


func _update_world_labels() -> void:
	if overview:
		for item in world_labels:
			item.node.visible = false
		return
	var player_pos := player.position
	for item in world_labels:
		if item.get("mounted", false):
			continue # a real signboard now (WorldSigns): always there
		var node: Label3D = item.node
		var d := Vector2(player_pos.x - node.position.x, player_pos.z - node.position.z).length()
		node.visible = d <= item.range


func _build_hud() -> void:
	var hud := preload("res://GameHUD.gd").new()
	hud.name = "HUD"
	hud.game = self
	add_child(hud)
	toast_label = hud.toast_label
	prompt_label = hud.prompt_label
	clock_label = hud.clock_label


# Once per gameplay day (6:00 local, and at start): roll the daily counters and tell every
# system that listens that today's board, pocket money, chests ... reset.
func _core_day_check() -> void:
	if clock == null or core == null:
		return
	var today: int = clock.core_day_index()
	if today == _core_day:
		return
	var first := _core_day == -2
	_core_day = today
	season = clock.season_info()
	preload("res://game/core/DailyRules.gd").roll(core.data["daily"], today)
	if first:
		for p in preload("res://game/core/DataStore.gd").problems():
			push_warning("DATA: " + p)
	new_day.emit(season)
	if not first:
		_toast("Ngày mới · %s, ngày %d" % [season.get("name", ""), int(season.get("day", 1))], true)


# What the GameService did, told to the player: toasts as they are, and the
# new kinds of reward the old HUD does not show (coins and items already
# make their own sound and bag update).
func _on_core_events(events: Array) -> void:
	# A cave chest (ChestActions) words every grant and unlock in its own toasts,
	# with the page count: the generic ones below would say it a second time.
	var own_toasts := false
	for e in events:
		if str(e.get("type", "")) == "set" and str(e.get("path", "")).begins_with("profile/flags/chests/"):
			own_toasts = true
	for e in events:
		match str(e.get("type", "")):
			"set":
				if str(e.get("path", "")) == "profile/flags/pouch":
					_pouch_sync()
			"toast":
				_toast(str(e.text), bool(e.get("big", false))) # a "big" toast (a technique learnt) is not replaced by the next
			"grant":
				if own_toasts:
					continue
				match str(e.kind):
					"material":
						_toast("+%d %s" % [int(e.n), preload("res://game/core/DataStore.gd").material_name(str(e.id))])
					"page":
						_toast("+%d %s" % [int(e.n), str(e.id)])
					"stamp":
						_toast("+%d tem mùa" % int(e.n))
			"unlock":
				if not own_toasts:
					_toast("Mở khóa: %s" % str(e.id), true)


# Priority toasts (level up, faint, boss) stay up for their full time;
# ordinary toasts raised meanwhile wait in a short queue instead of
# replacing them.
func _toast(message: String, priority := false) -> void:
	if toast_label == null:
		return
	if toast_priority and toast_time > 0.0 and not priority:
		if toast_queue.size() < 3 and not message in toast_queue:
			toast_queue.append(message)
		return
	if priority and toast_time > 0.0 and not toast_priority and toast_label.text != "":
		toast_queue.push_front(toast_label.text)
	toast_label.text = message
	toast_label.modulate.a = 1.0
	toast_time = 2.6
	toast_priority = priority


func _set_time(is_night: bool) -> void:
	clock.preview_night(is_night)
	night = clock.is_night()
	minute = clock.minute()
	# Free mode isn't tied to the real clock, so don't promise "giờ thật"
	# (real time) there — only in system mode (Task 12).
	var suffix: String = " — hết giờ này sẽ theo giờ thật" if clock.mode == "system" else " — hết giờ này sẽ trở lại bình thường"
	_toast(("Xem thử ban đêm" if is_night else "Xem thử ban ngày") + suffix)


func _prompt() -> String:
	var race_prompt := _race_prompt()
	if race_prompt != "":
		return race_prompt
	var bike_prompt := _bike_prompt()
	if bike_prompt != "":
		return bike_prompt
	if _bike_riding():
		return "" # no bus tickets from the saddle
	for o in interactables:
		if is_instance_valid(o):
			var reg_prompt: String = o.prompt()
			if reg_prompt != "":
				return reg_prompt
	if not climbing.is_empty():
		return "Leo cây · Space lên · C xuống · E nhảy xuống"
	if not activity.is_empty():
		var extra := " · %d/120 m" % int(activity.distance) if activity.id == "dog" else (" · " + str(activity.hint) if str(activity.get("hint", "")) != "" else "")
		return str(activity.name) + extra + " · E để dừng"
	if home != null:
		var home_prompt: String = home.prompt(player.position)
		if home_prompt != "":
			return home_prompt
	var manor_prompt := _manor_prompt()
	if manor_prompt != "":
		return manor_prompt
	var farm_prompt := _farm_prompt()
	if farm_prompt != "":
		return farm_prompt
	var school_prompt := _school_prompt()
	if school_prompt != "":
		return school_prompt
	var treasure_prompt := _treasure_prompt()
	if treasure_prompt != "":
		return treasure_prompt
	var giver := _job_giver_first()
	if giver != null:
		return aff_prompt_label(str(giver.name), aff_name(giver), village_jobs.e_action(str(giver.name)))
	# a rubbish bag in reach before the fishing hints (the bags lie by the water)
	if litter != null and player != null and (fishing == null or not fishing.active()):
		var bag_prompt: String = litter.prompt(player.position)
		if bag_prompt != "":
			return bag_prompt
	if fishing != null:
		var fishing_prompt: String = fishing.prompt()
		if fishing_prompt != "":
			return fishing_prompt
	if archery != null:
		var archery_prompt: String = archery.prompt()
		if archery_prompt != "":
			return archery_prompt
	var station := _nearest_station()
	if not station.is_empty():
		return "E · " + str(station.name)
	if _nearest_loose_stick() != null:
		return "E · Nhặt cành cây"
	# Same order as _interact(): a clerk in range beats the tree beside the
	# counter (3b Task 0).
	var shop_i := _nearest_shop_index()
	if shop_i != -1:
		if not _shop_is_open(shop_i):
			return str(Shops.DEFS[shop_i].name) + " · " + _shop_closed_text()
		return "E · Mua bán — " + str(Shops.DEFS[shop_i].name)
	if _pouch_near(POUCH_REACH):
		return "F · Nhặt túi xu"
	if not _nearest_fruit(2.2).is_empty():
		return "F · Hái quả"
	var herb_prompt := _herb_prompt()
	if herb_prompt != "":
		return herb_prompt
	var fragment_prompt := _treasure_pickup_prompt()
	if fragment_prompt != "":
		return fragment_prompt
	if litter != null and player != null:
		var litter_prompt: String = litter.prompt(player.position)
		if litter_prompt != "":
			return litter_prompt
	var tree := _nearest_tree(1.55)
	if not tree.is_empty():
		if tree.get("climbable", false):
			return "E · Leo cây"
		if tree.get("kind") == "bamboo":
			return "E · Nấp vào tre"
	var p := player.position
	for book in books:
		if is_instance_valid(book) and book.visible and Vector2(p.x - book.position.x, p.z - book.position.z).length() < 2.4:
			return "F · Nhặt sách"
	var jobs_prompt := _jobs_prompt()
	if jobs_prompt != "":
		return jobs_prompt
	var aff_prompt := _aff_prompt()
	if aff_prompt != "":
		return aff_prompt
	if held_stick != null and equipped == "gay":
		return "Q · Vung gậy / rung cây"
	var torch_prompt := _cave_flashlight_prompt()
	if torch_prompt != "":
		return torch_prompt
	if equipped != "tay_khong":
		return "X · Cất đồ"
	return ""


# --- Frame loop ---

func _ui_menu_active() -> bool:
	if movement_locked:
		return true
	if shop_panel != null and is_instance_valid(shop_panel):
		return true
	var hud = get_node_or_null("HUD")
	if hud != null:
		if hud.get("overlay") != null and hud.overlay.visible:
			return true
		if hud.has_method("journal_open") and hud.journal_open():
			return true
		if hud.has_method("album_open") and hud.album_open():
			return true
		if hud.has_method("_shop_open") and hud._shop_open():
			return true
		if hud.has_method("_puzzle_open") and hud._puzzle_open():
			return true
		if hud.has_method("map_open") and hud.map_open():
			return true
	return false


func _capture_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	mouse_captured = false


func _release_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	mouse_captured = false
	dragging = false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.keycode
		if k >= KEY_F1 and k < KEY_F1 + QUICK_TRAVEL.size():
			_quick_travel(k - KEY_F1)
			get_viewport().set_input_as_handled()
			return
		if k == KEY_F10 and player_skills != null: # preview of the clip made from video (Motion2MixamoRig): 14 s of karate
			player_skills.play_clip("M2M_Karate", 14.0)
			_toast("Clip mocap: karate (14 giây)")
			get_viewport().set_input_as_handled()
			return

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			dragging = event.pressed
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			if overview:
				ov_dist = clampf(ov_dist - 14.0, 55.0, 340.0)
			else:
				cam_distance = clampf(cam_distance - 0.6, 2.6, 17.0)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if overview:
				ov_dist = clampf(ov_dist + 14.0, 55.0, 340.0)
			else:
				cam_distance = clampf(cam_distance + 0.6, 2.6, 17.0)
	elif event is InputEventMouseMotion:
		if dragging or _archery_free_look():
			_turn_camera(event.relative)
			get_viewport().set_input_as_handled()


# A camera drag starts on the world (_unhandled_input) but must end and keep
# turning wherever the mouse goes: a release or a motion over a HUD button,
# skill disc or the stick is taken by the GUI and never reaches
# _unhandled_input, which left `dragging` stuck on (the camera then followed
# the bare mouse) and stopped the turn while the cursor crossed the HUD.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if not event.pressed:
			# Dragging ends only when neither left nor right click is down
			if (Input.get_mouse_button_mask() & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT)) == 0:
				dragging = false
		elif event.pressed and (event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT):
			if _archery_free_look():
				dragging = true
	elif event is InputEventMouseMotion:
		var aiming: bool = _archery_free_look()
		if dragging or aiming:
			if not aiming and (event.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT)) == 0:
				dragging = false
			else:
				_turn_camera(event.relative)
				get_viewport().set_input_as_handled()


func _turn_camera(rel: Vector2) -> void:
	if overview:
		ov_yaw -= rel.x * 0.004
		ov_pitch = clampf(ov_pitch + rel.y * 0.0035, -1.18, 1.3)
	else:
		cam_yaw -= rel.x * 0.004
		cam_pitch = clampf(cam_pitch + rel.y * 0.0035, -1.18, 1.3)


var _fps_frames := 0
var free_cam := {}
var _light_delta := 0.0


const VILLAGE_LIFE_RADIUS := 380.0 # m from the village centre: past it village life ticks at a quarter rate
var _cos_frame := -1
var _cos_delta := 0.0
var _life_delta := 0.0
var _life_skip := 0


func _physics_process(delta: float) -> void:
	delta = minf(delta, 0.05)
	elapsed += delta
	_fps_frames += 1
	if _fps_frames == 120:
		print("FPS after 120 frames: %.0f" % Engine.get_frames_per_second())
	if _fps_frames == 200 and "--visual-check" in OS.get_cmdline_user_args():
		overview = true
		notify_teleport()
		ov_pitch = 0.32
		ov_yaw = PI
		ov_dist = 300.0
	if _fps_frames == 300 and "--visual-check" in OS.get_cmdline_user_args():
		var img := get_viewport().get_texture().get_image()
		img.save_png("user://debug_shot.png")
		print("SHOT saved, camera at ", camera.global_position if camera else "none", " scene children: ", scene_root.get_child_count())
	var lighting_minute := minute
	if clock != null:
		clock.tick(delta)
		minute = clock.minute()
		night = clock.is_night()
		lighting_minute = minute
		# A day/night preview overrides `night`, but the raw minute can still
		# be deep in the "wrong" part of the day (e.g. previewing day at
		# 23:00 clamps to dusk instead of looking like real daytime); feed
		# realism.update_time a minute that actually matches the previewed
		# state (Task 12).
		if clock.preview == 0:
			lighting_minute = 435.0 # previewing day: a plain daytime minute
		elif clock.preview == 1:
			lighting_minute = 1150.0 # previewing night: a plain night minute
	if world_streamer != null and player != null:
		world_streamer.update(player.global_position, player.velocity)
	if player != null:
		_handle_action_keys()
		_update_player(delta)
		_world_load_guard()
		_update_kame(delta)
		_update_activity(delta, elapsed)
		_summit_update(delta)
		_race_update(delta)
		if player.is_on_floor() and not flying and climbing.is_empty() and activity.is_empty() and (stats == null or not stats.dead):
			last_safe_pos = player.position
	# Cosmetic updates (village life, ambience, sway, audio, lighting) run
	# once per drawn frame, not once per physics tick: below 60 fps two ticks
	# land in one frame and the second pass was invisible work. Far from the
	# village (the city, the beaches) its life only needs a few updates a
	# second: nothing there is close enough to see move.
	_cos_delta += delta
	var cos_now := Engine.get_process_frames() != _cos_frame
	if cos_now:
		_cos_frame = Engine.get_process_frames()
		var cd := minf(_cos_delta, 0.1)
		_cos_delta = 0.0
		_life_delta += cd
		var far_from_village := player != null and Vector2(player.position.x, player.position.z).length() > VILLAGE_LIFE_RADIUS
		_life_skip += 1
		if not far_from_village or _life_skip >= 4:
			_life_skip = 0
			var ld := minf(_life_delta, 0.25)
			_life_delta = 0.0
			_update_life(ld, elapsed)
			_update_trees(ld, elapsed)
		_update_shop_lights()
		_update_ambience(cd, elapsed)
		if audio != null:
			audio.update(cd)
	# the follow camera runs in _process, once per drawn frame after every
	# tick and every _process mover (Transit, Railway): at 20 fps a frame runs
	# 3-8 ticks, and its sphere casts ran in each of them
	# the day's lighting is set once per drawn frame, like the cave's dimming
	# of it below: set on a second physics tick in the same frame it undid
	# the cave's darkness for that frame
	_light_delta += delta
	if cos_now:
		realism.update_time(lighting_minute, night, _light_delta)
		_light_delta = 0.0
	_save_timer += delta
	if _save_timer > 30.0:
		_save_timer = 0.0
		save_now()
	if camera != null and player != null and cos_now:
		realism.update_world(camera.global_position, player.global_position)
		_cave_update(delta) # after update_world: the cave dims the day's ambient values
		_treasure_update(delta)
	if foliage_material != null:
		foliage_material.set_shader_parameter("u_time", elapsed)
	ui_tick -= delta
	if ui_tick <= 0.0:
		ui_tick = 0.12
		if prompt_label != null:
			prompt_label.text = _prompt()
		if clock_label != null:
			var hour := int(minute / 60.0)
			var minutes := int(fmod(minute, 60.0))
			clock_label.text = "%02d:%02d" % [hour, minutes]
			_core_day_check()
			if not season.is_empty():
				clock_label.text += "  ·  %s %d" % [str(season.get("name", "")), int(season.get("day", 1))]
		_update_world_labels()
		if not school_done and player != null:
			if Places.inside("school_gate", player.position.x, player.position.z):
				school_done = true
				_toast("Đã vào sân trường. Lớp của em là lớp 3A: cửa mở, biển vàng, có mũi tên vàng chỉ đường.")
	if toast_time > 0.0:
		toast_time -= delta
		if toast_time <= 0.0 and toast_label != null:
			toast_priority = false
			if toast_queue.is_empty():
				toast_label.modulate.a = 0.0
			else:
				_toast(toast_queue.pop_front())


func _process(delta: float) -> void:
	_update_camera(minf(delta, 0.1))
	_update_fov(minf(delta, 0.1))


func _update_trees(delta: float, time: float) -> void:
	_fruit_day_check -= delta
	if _fruit_day_check <= 0.0:
		_fruit_day_check = 1.0
		fruit_regrow_check()
		_herb_regrow_check()
	var i := 0
	for f in pick_fruits:
		if f.taken:
			continue
		f.node.position.y = f.baseY + sin(time * 1.4 + i) * 0.015
		i += 1


func _update_camera(delta: float) -> void:
	if camera == null or player == null:
		return
	if (_fp_vm != null and (cam_angle != "first" or overview or not free_cam.is_empty() or _cam_forced_follow())) \
			or (_fp_body != null and (cam_angle != "first" or overview or not free_cam.is_empty() or _cam_forced_follow())):
		if _fp_vm != null:
			_fp_vm.visible = false
		if _fp_body != null:
			_fp_body.visible = false
	_cam_apply_visibility() # FP hides the player's own model, overrides show it
	if not free_cam.is_empty(): # capture tool: pinned camera
		camera.position = free_cam.pos
		camera.look_at(free_cam.look)
		_cam_fade_globals(false) # pinned captures: every leaf drawn
		return
	for cloud in clouds:
		cloud.visible = not overview
	if overview:
		var look := Vector3(-9.0, 4.0, -14.0)
		var cp := cos(ov_pitch)
		var desired := Vector3(look.x - sin(ov_yaw) * cp * ov_dist, look.y + sin(ov_pitch) * ov_dist, look.z - cos(ov_yaw) * cp * ov_dist)
		desired.y = maxf(24.0, desired.y)
		camera.position = camera.position.lerp(desired, minf(1.0, delta * 7.0))
		camera.look_at(look)
		_cam_fade_globals(false)
		return
	var target := player.position
	var fp_active: bool = cam_angle == "first" and not _cam_forced_follow()
	if fp_active:
		_update_camera_fp(delta, target)
		return
	var tracked_y := target.y if roll_left <= 0.0 else maxf(0.0, _ground_height(target.x, target.z, target.y))
	var cp := cos(cam_pitch)
	var desired := Vector3(
		target.x - sin(cam_yaw) * cp * cam_distance,
		tracked_y + CAM_RISE + sin(cam_pitch) * cam_distance,
		target.z - cos(cam_yaw) * cp * cam_distance
	)
	desired.y = maxf(0.65, desired.y)
	var look := Vector3(target.x, tracked_y + 1.05, target.z)
	var aimed := _archery_camera(desired, look) # over the shoulder while the bow is up
	desired = aimed[0]
	look = aimed[1]
	if home != null and home.has_method("camera_clamp"):
		desired = home.camera_clamp(target, desired)
	desired = _school_camera(target, desired)
	desired = _cave_camera(look, desired)
	var follow_rate: float = 12.0
	if _archery_free_look() or (aim_source() != null and aim_source().aim_blend > 0.05):
		follow_rate = 120.0
	elif dragging:
		follow_rate = 45.0
	var placed := _cam_resolve(delta, target, tracked_y, desired, follow_rate)
	camera.position = _cave_camera(look, placed)
	_cam_look_at(look)
	if cam_shake > 0.001:
		camera.position += Vector3(randf_range(-1.0, 1.0), randf_range(-0.6, 0.6), randf_range(-1.0, 1.0)) * cam_shake * 0.32
	_cam_written = camera.position
	_cam_fade_globals(true)


# --- First person (cam_angle "first") ---
# The eye sits at the child's head, inside the collision capsule so a wall
# never eats the frame. The camera is placed in the same follow position it
# leaves in (no lerp through the model) and _cam_written is updated, or the
# next follow frame would think something else moved it and snap the boom.
func _update_camera_fp(delta: float, target: Vector3) -> void:
	var tracked_y := target.y if roll_left <= 0.0 else maxf(0.0, _ground_height(target.x, target.z, target.y))
	var eye := Vector3(target.x, tracked_y + CAM_HEAD_Y * 0.92, target.z)
	# a child's steps: a small figure-8 bob that follows ground speed (walk is
	# gentle, a run bounces twice as fast), plus a touch of sway on strafing.
	# Airborne (jump, flight) keeps the bob but halves it.
	var hv := Vector3(player.velocity.x, 0.0, player.velocity.z).length()
	var on_floor: bool = player.is_on_floor() if player is CharacterBody3D else true
	var bob_k := clampf(hv / 6.5, 0.0, 1.0) * (1.0 if on_floor else 0.45)
	if bob_k > 0.02:
		_fp_bob += delta * (5.0 + 5.5 * bob_k)
	var bob_amp := 0.028 * bob_k
	var fwd2 := Vector3(sin(cam_yaw), 0.0, cos(cam_yaw))
	var right2 := Vector3(fwd2.z, 0.0, -fwd2.x)
	var vel2 := Vector3(player.velocity.x, 0.0, player.velocity.z)
	var strafe := vel2.dot(right2) / maxf(hv, 0.01)
	var eye_off := right2 * (cos(_fp_bob) * bob_amp * 0.8 + strafe * 0.012 * bob_k)
	eye_off.y = sin(_fp_bob * 2.0) * bob_amp
	eye += eye_off
	var look := eye + _fp_fwd() + eye_off * 0.35 # the gaze lags the bob a little
	camera.position = eye
	_cam_look_at(look)
	if cam_shake > 0.001:
		camera.position += Vector3(randf_range(-1.0, 1.0), randf_range(-0.6, 0.6), randf_range(-1.0, 1.0)) * cam_shake * 0.32
	_cam_written = camera.position
	_cam_ideal = camera.position # so a switch back to follow glides from here
	_cam_dist = -1.0
	_cam_lift = 0.0
	_fp_vm_sync()
	_fp_vm_update(delta, eye_off)
	_fp_body_update(delta, eye_off, bob_k)
	_cam_fade_globals(false) # the child's own model is hidden, nothing to dither


# --- Follow-camera collision (wave 4 camera fix) ---
# The orbit/clamp chain above gives the ideal spot; it's smoothed in
# _cam_ideal (the old camera.position lerp), then the boom from the player's
# head to it is (1) tilted up when it would dip into the ground (_ground_height
# along the boom), (2) shortened to the first solid thing a 0.25 m sphere hits
# (terrain, cave rock, walls; not the player, the bike or thin props), pulled
# in fast and eased back out, and (3) kept 0.5 m over the ground at its foot.
const CAM_PROBE_R := 0.25 # sphere swept from the head to the camera
const CAM_MARGIN := 0.1 # kept between the swept sphere's stop and the camera
const CAM_MIN_DIST := 0.45 # closest the camera comes to the head
const CAM_GROUND_CLEAR := 0.5 # over _ground_height / the collider below it
const CAM_HEAD_Y := 1.25 # the boom's pivot above the player's feet
const CAM_RISE := 1.75 # the follow camera's height over the feet before the pitch lift
const CAM_EASE_OUT := 3.0 # 1/s: easing back out once the view clears
const CAM_SNAP_STEP := 1.8 # m per 60 Hz tick the boom may shorten: fast, yet under Realism.GI_JUMP_M
const CAM_LIFT_MAX := 1.0 # radians the boom may be tilted up by the ground
const CAM_LIFT_UP := 14.0 # 1/s: tilting up
const CAM_LIFT_DOWN := 2.0 # 1/s: settling back down
const CAM_SMALL_M := 1.2 # colliders narrower than this (trunks, posts, crates) don't push the camera
var _cam_ideal := Vector3.INF # smoothed, unobstructed camera spot
var _cam_written := Vector3.INF # what this code last wrote to camera.position (to spot outside moves)
var _cam_dist := -1.0 # current (filtered) boom length; -1 = unset
var _cam_lift := 0.0 # current (filtered) up-tilt of the boom
var _cam_sphere: SphereShape3D = null
var _cam_small_cache := {} # shape instance id -> bool
var cam_debug := {} # last frame's numbers (VerifyGame reads them)
var _fp_bob := 0.0 # first-person head-bob phase, advanced by ground speed
var _fp_vm: Node3D = null # first-person viewmodel: the equipped tool at the corner of the eye
var _fp_vm_id := ""
var _fp_vm_kick := 0.0 # swing feedback: the viewmodel lunges and dips on a hit
var _fp_obstruction := 0.0 # near-wall obstruction: weapon retracts and tilts up
var _fp_body: Node3D = null # first-person body: the arms and shoes under the eye
var _fp_feet: Array = []
var _fp_arm_l: Node3D = null
var _fp_arm_r: Node3D = null


# The child's own arms, seen from inside the head: two forearms and hands
# held naturally in front in the lower third of the view, bobbing with the stride.
func _build_fp_arm(_side: float) -> Node3D:
	return null


func _fp_body_ensure() -> void:
	if _fp_body != null:
		_fp_body.visible = false
	return


func _fp_body_update(_delta: float, _eye_off: Vector3, _bob_k: float) -> void:
	if _fp_body != null:
		_fp_body.visible = false
	return


func _apply_vm_render_priority(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.material_override != null and mi.material_override is BaseMaterial3D:
			var mat: BaseMaterial3D = mi.material_override.duplicate()
			mat.render_priority = 10
			mi.material_override = mat
		elif mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var mat = mi.get_surface_override_material(i)
				if mat == null:
					mat = mi.mesh.surface_get_material(i)
				if mat != null and mat is BaseMaterial3D:
					var dup: BaseMaterial3D = mat.duplicate()
					dup.render_priority = 10
					mi.set_surface_override_material(i, dup)
	for c in node.get_children():
		_apply_vm_render_priority(c)


# The tool in hand, seen from the child's own eyes: a small mesh parented to
# the camera, bobbing with the head and kicking forward on a swing. Hidden in
# the follow cam, the overview and whenever a task forces the boom.
func _fp_vm_sync() -> void:
	if camera == null:
		return
	var id := ""
	if equipped != "" and equipped != "tay_khong":
		id = equipped
	elif held_stick != null and is_instance_valid(held_stick) and held_stick.visible:
		id = "gay"
	if _fp_vm == null:
		_fp_vm = Node3D.new()
		_fp_vm.name = "FpViewmodel"
		camera.add_child(_fp_vm)
	if id != _fp_vm_id:
		_fp_vm_id = id
		for c in _fp_vm.get_children():
			c.queue_free()
		if id != "":
			var node: Node3D = WeaponMeshes.bamboo_staff() if id == "gay" else _build_held_tool(id)
			if node != null:
				node.rotation_degrees = Vector3(-28.0, 0.0, -9.0) # shaft up and a little across
				_apply_vm_render_priority(node)
				_fp_vm.add_child(node)
			else:
				_fp_vm_id = ""
	_fp_vm.visible = _fp_vm_id != ""


func _fp_vm_update(delta: float, eye_off: Vector3) -> void:
	if _fp_vm == null or not _fp_vm.visible:
		return
	_fp_vm_kick = maxf(0.0, _fp_vm_kick - delta * 5.0)
	var vk := _fp_vm_kick * _fp_vm_kick

	# Physics obstruction raycast probe: check if wall/vehicle/prop is right in front
	var target_obs := 0.0
	if camera != null and player != null and is_inside_tree() and get_world_3d() != null:
		var space := get_world_3d().direct_space_state
		if space != null:
			var cam_xf := camera.global_transform
			var ray_start := cam_xf.origin + cam_xf.basis.x * 0.16 - cam_xf.basis.y * 0.08
			var probe_dist := 1.25
			var ray_end := ray_start - cam_xf.basis.z * probe_dist
			var q := PhysicsRayQueryParameters3D.create(ray_start, ray_end)
			var mask: int = player.collision_mask | (1 << 11) # include world colliders, props, and vehicle layer
			q.collision_mask = mask
			q.exclude = [player.get_rid()]
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				var hit_dist: float = ray_start.distance_to(hit.position)
				target_obs = clampf((probe_dist - hit_dist) / (probe_dist - 0.25), 0.0, 1.0)

	_fp_obstruction = lerpf(_fp_obstruction, target_obs, minf(1.0, delta * 14.0))
	var obs := _fp_obstruction

	# When obstructed by an object/vehicle, retract tool back towards chest and tilt tip upwards
	var base_pos := Vector3(0.36 + eye_off.x * 0.55 - obs * 0.12, -0.4 + eye_off.y * 0.55 - obs * 0.16, -0.72 + vk * 0.09 + obs * 0.52)
	_fp_vm.position = base_pos
	_fp_vm.rotation_degrees = Vector3(-28.0 + vk * 22.0 + obs * 58.0, -9.0 + eye_off.x * 30.0 + obs * 18.0, -obs * 15.0)


# The outer world's soft bounds (only when its data loaded): a square of
# ±WORLD_HALF around WORLD_CENTRE, and water deeper than WORLD_DEEP pushes the
# player back up the shore slope (on foot / swimming, not flying above it).
const WORLD_HALF := 1950.0
const WORLD_DEEP := 1.2


# The playable world is the valley plus the whole mountain ring around it
# (old bound), or the outer world's square + shoreline once that data is
# loaded. Called both from the normal on-foot/flying path and from the bike
# early-return in _update_player, so vehicles get the same bound.
func _apply_world_bounds(delta: float) -> void:
	var from_centre := Vector2(player.position.x, player.position.z) - WORLD_CENTRE
	if world_terrain != null and world_terrain.ok:
		_world_bounds(delta) # the outer world: a ±1950 m square and the shoreline
	elif from_centre.length() > WORLD_RADIUS:
		from_centre = from_centre.normalized() * WORLD_RADIUS
		player.position.x = WORLD_CENTRE.x + from_centre.x
		player.position.z = WORLD_CENTRE.y + from_centre.y


func _world_bounds(delta: float) -> void:
	player.position.x = clampf(player.position.x, WORLD_CENTRE.x - WORLD_HALF, WORLD_CENTRE.x + WORLD_HALF)
	player.position.z = clampf(player.position.z, WORLD_CENTRE.y - WORLD_HALF, WORLD_CENTRE.y + WORLD_HALF)
	var p := player.position
	if not world_terrain.covers(p.x, p.z):
		return
	var sea: float = world_terrain.sea_level
	var h: float = world_terrain.height(p.x, p.z)
	if h >= sea - WORLD_DEEP or p.y > sea + 0.5:
		return
	if not sea_tired and not _bike_riding():
		return # swimming (PlayerController._step_sea); only a tired swimmer or a bike is carried back ashore
	var up := Vector2(world_terrain.height(p.x + 2.0, p.z) - world_terrain.height(p.x - 2.0, p.z), world_terrain.height(p.x, p.z + 2.0) - world_terrain.height(p.x, p.z - 2.0))
	if up.length() < 0.02:
		up = WORLD_CENTRE - Vector2(p.x, p.z) # flat sea floor: head for the land
	up = up.normalized()
	var push := delta * (7.0 + 6.0 * clampf(sea - WORLD_DEEP - h, 0.0, 1.0))
	player.position.x += up.x * push
	player.position.z += up.y * push


func _sea_level() -> float:
	return float(world_terrain.sea_level) if world_terrain != null and world_terrain.ok else 0.0


# The moving sea surface at (x, z) (Ocean.surface_at: the rendered waves).
func _sea_surface(x: float, z: float) -> float:
	if world_ocean != null and world_ocean.has_method("surface_at"):
		return world_ocean.surface_at(x, z)
	return _sea_level()


# Metres of sea water over the outer world's ground at (x, z); 0 on land,
# in the valley (its pond is an activity, not the sea) and before the world loads.
func _sea_depth(x: float, z: float) -> float:
	if world_terrain == null or not world_terrain.ok or not world_terrain.covers(x, z):
		return 0.0
	if (world_terrain.core as Rect2).has_point(Vector2(x, z)):
		return 0.0
	return maxf(0.0, _sea_level() - float(world_terrain.height(x, z)))


# The ground the player's own motion code uses (landing, rolls, fall guard).
# The valley keeps its old floor at 0 (the pond and the drawn water sit
# below it); the outer world's beaches and sea floor go below sea level.
func _walk_ground(x: float, z: float, ref_y: float) -> float:
	var h := _ground_height(x, z, ref_y)
	if world_terrain != null and world_terrain.ok and world_terrain.covers(x, z) and not (world_terrain.core as Rect2).has_point(Vector2(x, z)):
		return h
	return maxf(h, 0.0)


# LoadGuard: never free-fall through a cell whose collider isn't attached yet.
func _world_load_guard() -> void:
	if world_streamer == null or world_terrain == null:
		return
	var p := player.global_position
	if not world_terrain.covers(p.x, p.z) or world_streamer.is_ready_at(p.x, p.z):
		return
	var h: float = world_terrain.height(p.x, p.z)
	player.velocity.y = 0.0
	player.global_position.y = maxf(p.y, h)
	var now := Time.get_ticks_msec()
	if now >= _world_toast_ms:
		_world_toast_ms = now + 2000
		_toast("Đang tải…")


func _cam_mask() -> int:
	return 1 | preload("res://RealismMountains.gd").TERRAIN_LAYER | preload("res://game/mountain/Cave.gd").CAVE_LAYER


func _cam_exclude() -> Array[RID]:
	var ex: Array[RID] = []
	if player != null:
		ex.append(player.get_rid())
	if bike != null and "body" in bike and bike.body != null:
		ex.append(bike.body.get_rid())
	return ex


# Pivot: the player's head, lowered if a low ceiling (cave, tree branch) is
# right over it so the sweep never starts inside rock.
func _cam_pivot(target: Vector3, tracked_y: float) -> Vector3:
	var base := Vector3(target.x, tracked_y + 0.6, target.z)
	var head := Vector3(target.x, tracked_y + CAM_HEAD_Y, target.z)
	var f := _cam_sweep(base, head, _cam_exclude())
	return base.lerp(head, f)


# Fraction of from->to a CAM_PROBE_R sphere travels before touching a
# collider that counts (thin props are skipped and the sweep retried).
func _cam_sweep(from: Vector3, to: Vector3, exclude: Array[RID]) -> float:
	if not is_inside_tree() or from.distance_squared_to(to) < 1e-6:
		return 1.0
	if _cam_sphere == null:
		_cam_sphere = SphereShape3D.new()
		_cam_sphere.radius = CAM_PROBE_R
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _cam_sphere
	q.collision_mask = _cam_mask()
	q.exclude = exclude
	for i in 6:
		q.transform = Transform3D(Basis.IDENTITY, from)
		q.motion = to - from
		var r := space.cast_motion(q)
		if r.is_empty() or r[1] >= 1.0:
			return 1.0
		q.transform = Transform3D(Basis.IDENTITY, from + (to - from) * r[1])
		q.motion = Vector3.ZERO
		var info := space.get_rest_info(q)
		if info.is_empty() or not _cam_ignored(info):
			return r[0]
		var ex: Array[RID] = q.exclude
		ex.append(info.rid)
		q.exclude = ex
	return 1.0


# Thin or moving things the camera may pass: characters and animals, and any
# static shape whose footprint is under CAM_SMALL_M (trunks, posts, crates).
func _cam_ignored(info: Dictionary) -> bool:
	var obj := instance_from_id(int(info.get("collider_id", 0)))
	if obj == null:
		return false
	if obj is CharacterBody3D or obj is RigidBody3D:
		return true
	if not (obj is CollisionObject3D):
		return false
	var co: CollisionObject3D = obj
	var owner_id := co.shape_find_owner(int(info.get("shape", 0)))
	var cs := co.shape_owner_get_owner(owner_id) as Node3D
	var shape: Shape3D = co.shape_owner_get_shape(owner_id, 0) if co.shape_owner_get_shape_count(owner_id) > 0 else null
	if shape == null or cs == null:
		return false
	var key := "%d:%s" % [shape.get_instance_id(), str(cs.global_basis.get_scale().snapped(Vector3.ONE * 0.01))]
	if _cam_small_cache.has(key):
		return _cam_small_cache[key]
	var small := false
	var sc: Vector3 = cs.global_basis.get_scale()
	if shape is BoxShape3D:
		var size: Vector3 = (shape as BoxShape3D).size
		small = maxf(size.x * sc.x, size.z * sc.z) < CAM_SMALL_M
	elif shape is CylinderShape3D:
		small = (shape as CylinderShape3D).radius * 2.0 * maxf(sc.x, sc.z) < CAM_SMALL_M
	elif shape is CapsuleShape3D:
		small = (shape as CapsuleShape3D).radius * 2.0 * maxf(sc.x, sc.z) < CAM_SMALL_M
	elif shape is SphereShape3D:
		small = (shape as SphereShape3D).radius * 2.0 * maxf(sc.x, sc.z) < CAM_SMALL_M
	elif shape is ConvexPolygonShape3D:
		var box := AABB()
		var pts: PackedVector3Array = (shape as ConvexPolygonShape3D).points
		if pts.size() > 0:
			box = AABB(pts[0], Vector3.ZERO)
			for p in pts:
				box = box.expand(p)
		small = maxf(box.size.x * sc.x, box.size.z * sc.z) < CAM_SMALL_M
	_cam_small_cache[key] = small
	return small


# A roof or rock straight over the head: indoors, the cave, under a bridge.
# There the map's ground (_ground_height) isn't what's under the camera, so
# only real colliders keep it clear.
func _cam_enclosed(pivot: Vector3) -> bool:
	if not is_inside_tree():
		return false
	var q := PhysicsRayQueryParameters3D.create(pivot, pivot + Vector3(0.0, 7.0, 0.0), _cam_mask())
	q.exclude = _cam_exclude()
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# Boom direction tilted up by `lift` radians (elevation capped short of
# straight overhead, where look_at degenerates).
func _cam_tilt(dir: Vector3, lift: float) -> Vector3:
	var h := Vector2(dir.x, dir.z)
	if lift <= 0.0 or h.length() < 1e-4:
		return dir
	var e := minf(asin(clampf(dir.y, -1.0, 1.0)) + lift, 1.4)
	h = h.normalized() * cos(e)
	return Vector3(h.x, sin(e), h.y)


# The smallest up-tilt that keeps points along the boom (40/70/100 %) at
# least CAM_GROUND_CLEAR over the ground: "raise the pitch instead of going
# through the hill". Bisection keeps it continuous (no stepping jitter).
func _cam_lift_needed(pivot: Vector3, dir: Vector3, dist: float) -> float:
	if _cam_boom_clear(pivot, dir, dist):
		return 0.0
	if not _cam_boom_clear(pivot, _cam_tilt(dir, CAM_LIFT_MAX), dist):
		return CAM_LIFT_MAX
	var lo := 0.0
	var hi := CAM_LIFT_MAX
	for i in 7:
		var mid := (lo + hi) * 0.5
		if _cam_boom_clear(pivot, _cam_tilt(dir, mid), dist):
			hi = mid
		else:
			lo = mid
	return hi


func _cam_boom_clear(pivot: Vector3, dir: Vector3, dist: float) -> bool:
	for t in [0.4, 0.7, 1.0]:
		var p: Vector3 = pivot + dir * dist * t
		if p.y < _ground_height(p.x, p.z, p.y) + CAM_GROUND_CLEAR:
			return false
	return true


# Where the camera goes this frame: see the block comment above.
const CAM_JUMP := 40.0 # m between the camera's glide point and where it should be: a teleport, snap
var _cam_jumped := false # notify_teleport: the next camera frame may snap


func _cam_resolve(delta: float, target: Vector3, tracked_y: float, desired: Vector3, follow_rate: float) -> Vector3:
	# something else moved the camera (capture tools, a pinned view ending):
	# glide on from there, as the old lerp did
	if _cam_ideal == Vector3.INF or camera.position.distance_to(_cam_written) > 0.001:
		_cam_ideal = camera.position
		_cam_dist = -1.0
		_cam_lift = 0.0
	if _cam_jumped and _cam_ideal.distance_to(desired) > CAM_JUMP:
		# a teleport: be there at once (gliding in from a kilometre away also
		# swept the collision probe across the whole map, a 100+ ms frame)
		_cam_ideal = desired
		_cam_dist = -1.0
		_cam_lift = 0.0
	_cam_jumped = false
	if follow_rate >= 100.0:
		_cam_ideal = desired
	else:
		_cam_ideal = _cam_ideal.lerp(desired, minf(1.0, delta * follow_rate))
	if school != null and "seated" in school and school.seated:
		return _cam_ideal # the lesson's fixed over-the-shoulder view
	var pivot := _cam_pivot(target, tracked_y)
	var off := _cam_ideal - pivot
	var want := off.length()
	if want < 0.05:
		return _cam_ideal
	var dir := off / want
	var enclosed := _cam_enclosed(pivot)
	var aim: float = float(aim_source().aim_blend) if aim_source() != null else 0.0
	var need := 0.0 if enclosed else _cam_lift_needed(pivot, dir, want) * (1.0 - aim)
	var rate := CAM_LIFT_UP if need > _cam_lift else CAM_LIFT_DOWN
	_cam_lift = lerpf(_cam_lift, need, 1.0 - exp(-rate * delta))
	dir = _cam_tilt(dir, _cam_lift)
	var free := want * _cam_sweep(pivot, pivot + dir * want, _cam_exclude())
	var limit := want
	if free < want - 0.001:
		limit = clampf(free - CAM_MARGIN, minf(free, CAM_MIN_DIST), want)
	if _cam_dist < 0.0:
		_cam_dist = limit
	elif limit < _cam_dist:
		# in fast (no lerp), but in steps under the SDFGI guard's jump
		_cam_dist = maxf(limit, _cam_dist - CAM_SNAP_STEP * minf(1.0, delta * 60.0))
		if _cam_dist > free:
			# a step would still leave it behind the hit (a fast orbit swinging
			# into a slope): never film the inside of the hill, go there now;
			# a step over Realism.GI_JUMP_M just pauses SDFGI for a moment
			_cam_dist = limit
	else:
		# back out smoothly; converging from below, it never overshoots the
		# hit, so hit/no-hit frames can't make it oscillate
		_cam_dist = lerpf(_cam_dist, limit, 1.0 - exp(-CAM_EASE_OUT * delta))
	var pos := pivot + dir * _cam_dist
	pos = _cam_clear_ground(pos, enclosed)
	cam_debug = {"pivot": pivot, "want": want, "free": free, "dist": _cam_dist, "lift": _cam_lift, "enclosed": enclosed}
	return pos


# At least CAM_GROUND_CLEAR over the ground at the camera's own XZ: the map
# ground outdoors, and whatever collider is just under it anywhere (capped by
# what's just over it, so a low cave roof wins over the floor).
func _cam_clear_ground(pos: Vector3, enclosed: bool) -> Vector3:
	if not enclosed:
		pos.y = maxf(pos.y, _ground_height(pos.x, pos.z, pos.y) + CAM_GROUND_CLEAR)
	if not is_inside_tree():
		return pos
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3(0.0, 0.05, 0.0), pos - Vector3(0.0, CAM_GROUND_CLEAR, 0.0), _cam_mask())
	q.exclude = _cam_exclude()
	var down := space.intersect_ray(q)
	if down.is_empty():
		return pos
	var push: float = down.position.y + CAM_GROUND_CLEAR - pos.y
	var qu := PhysicsRayQueryParameters3D.create(pos, pos + Vector3(0.0, push + CAM_PROBE_R, 0.0), _cam_mask())
	qu.exclude = q.exclude
	var up := space.intersect_ray(qu)
	if not up.is_empty():
		push = minf(push, maxf(0.0, up.position.y - CAM_PROBE_R - pos.y))
	pos.y += maxf(0.0, push)
	return pos


# Feeds shaders/cam_fade.gdshaderinc (project [shader_globals]): leaf cards
# near the camera or on the camera -> head line dither out so the player
# stays visible through a tree crown. Off for pinned captures and overview.
var _cam_fade_was_on := false


func _cam_fade_globals(on: bool) -> void:
	if not on:
		if _cam_fade_was_on:
			RenderingServer.global_shader_parameter_set("cam_fade_on", 0.0)
			_cam_fade_was_on = false
		return
	RenderingServer.global_shader_parameter_set("cam_fade_eye", camera.global_position)
	RenderingServer.global_shader_parameter_set("cam_fade_head", player.global_position + Vector3(0.0, CAM_HEAD_Y, 0.0))
	if not _cam_fade_was_on:
		RenderingServer.global_shader_parameter_set("cam_fade_on", 1.0)
		_cam_fade_was_on = true


# look_at, safe when the camera sits on (or straight over) the look point.
func _cam_look_at(look: Vector3) -> void:
	var to := look - camera.position
	if to.length_squared() < 1e-4:
		return
	var up := Vector3.UP if absf(to.normalized().y) < 0.999 else Vector3.FORWARD
	camera.look_at(look, up)


func _update_fov(delta: float) -> void:
	if camera == null:
		return
	var base_fov := CAM_FOV + _archery_fov() # the bow's aim zoom (3b Task 5)
	if fov_punch > 0.01:
		fov_punch *= exp(-delta / 0.2)
		camera.fov = base_fov + fov_punch
	elif camera.fov != base_fov:
		fov_punch = 0.0
		camera.fov = base_fov


# --- Home garden (3c Task 2): game/life/Farming.gd owns the beds, paddy,
# clips and save data; these are its only hooks here. ---

func _farm_setup() -> void:
	farming = preload("res://game/life/farm/Farming.gd").new()
	add_child(farming)
	farming.setup(self)


func _farm_prompt() -> String:
	if farming == null or player == null:
		return ""
	return farming.prompt(player.position)


func _farm_interact() -> bool:
	if farming == null or player == null:
		return false
	return farming.interact(player.position)


# --- Affinity (3c Task 4): game/life/Affinity.gd owns the rules and data;
# these are its only hooks here. Ids are the Person_ node names, "me" for Mẹ
# (Home.gd calls aff_greet_line/aff_prompt_label). ---

var _aff_names := {} # id -> display name, cached once the villager's rig exists


func _aff_day() -> int:
	return clock.real_day_index() if clock != null else 0


# A grown-up Person_ (not a pupil): only they have affinity.
func _aff_is_villager(person: Node) -> bool:
	if person == null or not is_instance_valid(person):
		return false
	var n := str(person.name)
	if not n.begins_with("Person_"):
		return false
	return realism == null or not realism.is_pupil(n)


func _aff_female(person: Node) -> bool:
	if realism == null or person == null:
		return false
	var info: Dictionary = realism.rigs.get(person, {})
	if info.is_empty():
		for leg in person.find_children("*Leg_L", "Node3D", true, false):
			info = realism.rigs.get(leg.get_parent(), {})
			if not info.is_empty():
				break
	var kind := str(info.get("npc", ""))
	if kind != "": # a Meshy villager body: its kind says
		return kind in NPC_FEMALE
	var model = info.get("model", null)
	return model != null and is_instance_valid(model) and str(model.scene_file_path).find("Female") != -1


# The Meshy villager kinds (RealismCharacters NPC_HEIGHT) that are women or girls.
const NPC_FEMALE := ["girl_school", "girl_home", "mother", "grandma", "farmer_w", "seller", "teacher", "town_w"]


func aff_name(person: Node) -> String:
	var id := str(person.name)
	if _aff_names.has(id):
		return str(_aff_names[id])
	var female := _aff_female(person)
	# the Tạp hóa clerk is the Cô Lan of the shop sign (built female by
	# _aff_prepare_clerks; never a female name on a male body)
	if female and shop_clerks.size() > 2 and is_same(shop_clerks[2], person):
		_aff_names[id] = "Cô Lan"
		return "Cô Lan"
	var name_str: String = affinity.display_name(id, female)
	if realism == null or not realism.rigs.is_empty():
		_aff_names[id] = name_str
	return name_str


# Same pick as _greet_nearest(): the nearest person within 3 m, if a villager.
func _aff_nearest_villager() -> Node3D:
	if player == null:
		return null
	var p := player.position
	var best: Node3D = null
	var best_d := 3.0
	for person in people:
		if not person.visible: # indoors (NpcLife)
			continue
		var d := Vector2(p.x - person.position.x, p.z - person.position.z).length()
		if d < best_d:
			best_d = d
			best = person
	return best if _aff_is_villager(best) else null



# What T gives (final fix FI2): of the bag's fruit/crop/fish that no active
# job needs, the cheapest one that still earns the best points on offer
# (points cap at 12, so a 40 xu cá lóc is no better a gift than a 35 xu
# one). "" if nothing is giftable.
func _aff_best_gift() -> String:
	if inventory == null or affinity == null:
		return ""
	var Items = preload("res://game/life/shops/Items.gd")
	var needed: Dictionary = village_jobs.needed_items() if village_jobs != null else {}
	var best := ""
	var best_pts := 0
	for s in inventory.slots():
		var id := str(s.id)
		if not affinity.is_giftable(id) or needed.has(id):
			continue
		var pts: int = affinity.gift_value(id)
		var price := int(Items.DATA[id].price)
		if best == "" or pts > best_pts or (pts == best_pts and price < int(Items.DATA[best].price)):
			best = id
			best_pts = pts
	return best


# "Bác Tư ♥♥♡♡♡ · E · Chào · T · Tặng Xoài" next to a villager.
func _aff_prompt() -> String:
	var v := _aff_nearest_villager()
	if v == null:
		return ""
	return aff_prompt_label(str(v.name), aff_name(v), "E · Chào")


func aff_prompt_label(id: String, display: String, e_action: String) -> String:
	var text := "%s %s · %s" % [display, affinity.hearts(id), e_action]
	var gift := _aff_best_gift()
	if gift != "":
		text += " · T · Tặng " + preload("res://game/life/shops/Items.gd").name_of(gift)
	return text


func _aff_greet_toast(person: Node3D, default_line: String) -> void:
	if not _aff_is_villager(person):
		_toast(default_line)
		return
	var role: String = npc_states.get(person, {}).get("role", "villager")
	var line := default_line if role == "farmer" else "Chào cháu! Đi chơi đâu đấy? Nhớ về sớm kẻo mẹ mong."
	var msg := aff_greet_line(str(person.name), line, aff_name(person), false)
	_toast(msg)
	if msg.find("\n") != -1:
		toast_time = maxf(toast_time, 6.0) # a story needs longer than 2.6 s


# One greeting: +3 once a day, the story at ≥ 40 (replacing the line, or
# appended on the day's first talk when append_story, for Mẹ), the ≥ 60
# small-gift roll and the ≥ 80 thank-you. Returns the text to show.
func aff_greet_line(id: String, line: String, display: String = "", append_story: bool = false) -> String:
	var Items = preload("res://game/life/shops/Items.gd")
	var first: bool = affinity.greet(id, _aff_day())
	var msg := line
	var seen: String = affinity.take_memory_line(id, _aff_day()) # what they saw the child do lately (Witness.gd)
	if seen != "":
		msg = seen + "\n" + line
	if affinity.story_unlocked(id):
		if not append_story:
			msg = affinity.story_for(id)
		elif first:
			msg = line + "\n" + affinity.story_for(id)
	if first:
		var extra: String = affinity.small_gift_roll(id, randf(), randi())
		if extra != "" and give_item(extra, 1, false) > 0:
			msg += "\n%s cho cháu %s." % [display if display != "" else "Người ta", Items.name_of(extra)]
	_aff_thanks(id, display)
	return msg


func _aff_thanks(id: String, display: String) -> void:
	var gift: Dictionary = affinity.thanks_gift(id)
	if gift.is_empty():
		return
	var Items = preload("res://game/life/shops/Items.gd")
	var parts: Array[String] = []
	var items: Dictionary = gift.get("items", {})
	for item_id in items:
		if give_item(str(item_id), int(items[item_id]), false) > 0:
			parts.append(Items.name_of(str(item_id)))
	var coins: int = int(gift.get("coins", 0))
	if coins > 0 and inventory != null:
		inventory.add_coins(coins)
		parts.append("%d xu" % coins)
	var who := display if display != "" else "Người ta"
	if id == "me":
		_toast("Mẹ đan tặng con chiếc khăn quàng. Mẹ thương con nhiều lắm!", true)
	else:
		_toast("%s quý cháu lắm, tặng cháu: %s" % [who, ", ".join(parts)], true)


# T: give _aff_best_gift() (the item the prompt names) to Mẹ or the nearest villager.
func _aff_gift_nearest() -> void:
	var id := ""
	var display := ""
	if home != null and player != null and home._nearest(player.position) == "mother":
		id = "me"
		display = "Mẹ"
	else:
		var v := _aff_nearest_villager()
		if v == null:
			return
		id = str(v.name)
		display = aff_name(v)
	aff_give(id, display)


# Gives one _aff_best_gift() to `id`; the points gained (0 if refused).
func aff_give(id: String, display: String) -> int:
	var Items = preload("res://game/life/shops/Items.gd")
	var item := _aff_best_gift()
	if item == "":
		if village_jobs != null and not village_jobs.needed_items().is_empty():
			_toast("Trong túi chưa có quà gì để tặng — đồ đang để làm việc làng thì giữ lại nhé.")
		else:
			_toast("Trong túi chưa có quà gì để tặng (quả, rau, cá...).")
		return 0
	if not affinity.can_gift(id, _aff_day()):
		_toast("Hôm nay cháu đã tặng %s rồi, mai lại sang nhé." % display)
		return 0
	var gained: int = affinity.gift(id, item, _aff_day())
	if gained <= 0 and affinity.value(id) < affinity.MAX:
		return 0
	inventory.remove(item, 1)
	_toast("Đã tặng %s: %s  +%d ♥\n%s" % [display, Items.name_of(item), gained, "Ôi, con ngoan quá!" if id == "me" else "Cảm ơn cháu nhé, quý hóa quá!"])
	_aff_thanks(id, display)
	return gained


# ShopPanel's buy-price factor for shop `def`: 0.9 when its bound clerk's
# affinity is ≥ 60.
func aff_shop_discount(def: Dictionary) -> float:
	var i := int(def.get("index", -1))
	if i < 0 or i >= shop_clerks.size() or shop_clerks[i] == null or not is_instance_valid(shop_clerks[i]):
		return 1.0
	return affinity.discount(str(shop_clerks[i].name))


# Shop 2 is "Tạp hóa Cô Lan": the clerk it binds (same nearest-clerk pick as
# _bind_shop_clerks, run early; the later call re-binds the same people)
# gets a forced female body with a bun, read by Realism.retarget_people.
func _aff_prepare_clerks() -> void:
	_bind_shop_clerks()
	if shop_clerks.size() <= 2 or shop_clerks[2] == null:
		return
	var clerk: Node3D = shop_clerks[2]
	var override := {"female": true, "hair_style": "Hair_Buns", "hair": Color("#1b1714")}
	clerk.set_meta("outfit_override", override)
	for leg in clerk.find_children("*Leg_L", "Node3D", true, false):
		leg.get_parent().set_meta("outfit_override", override)


# --- Villager jobs (3c Task 5): game/life/VillageJobs.gd owns the jobs,
# markers and followers; these _jobs_* functions are its only hooks here
# (Home.gd calls _jobs_interact/_jobs_e_action for Me). ---

var village_jobs: Node = null


func _jobs_setup() -> void:
	village_jobs = preload("res://game/life/village/VillageJobs.gd").new()
	village_jobs.name = "VillageJobs"
	add_child(village_jobs)
	village_jobs.setup(self)


# --- Summit flags (wave 4 Task 3): game/mountain/Summits.gd owns the flags,
# cairns, name boards and the first-touch check; these _summit_* functions
# are its only hooks here. ---

func _summit_setup() -> void:
	summits = preload("res://game/mountain/Summits.gd").new()
	summits.name = "Summits"
	add_child(summits)
	summits.setup(self)


func _summit_update(delta: float) -> void:
	if summits != null:
		summits.update(delta)


# --- Rare herbs on cliff ledges (wave 4 Task 6): game/mountain/Herbs.gd owns
# the spots, meshes, F pick and save dict; these _herb_* functions are its
# only hooks here. ---

func _herb_setup() -> void:
	herbs = preload("res://game/mountain/Herbs.gd").new()
	herbs.name = "Herbs"
	add_child(herbs)
	herbs.setup(self)


func _herb_prompt() -> String:
	if herbs == null or player == null:
		return ""
	return herbs.prompt(player.position)


func _herb_pickup() -> bool:
	if herbs == null or player == null:
		return false
	return herbs.interact(player.position)


func _herb_regrow_check() -> bool:
	if herbs == null:
		return false
	return herbs.regrow_check()


# E-action text for a job at `id`, else `fallback`.
func _jobs_e_action(id: String, fallback: String) -> String:
	if village_jobs == null:
		return fallback
	var a: String = village_jobs.e_action(id)
	return a if a != "" else fallback


# True while a dat_trau job is active or the job still holds the buffalo:
# the old "Chăn trâu về bãi cỏ" station is hidden meanwhile.
func _jobs_buffalo_busy() -> bool:
	return village_jobs != null and village_jobs.buffalo_busy()


func _jobs_interact(id: String) -> bool:
	return village_jobs != null and village_jobs.interact(id)


# The villager prompt with the job's E action ("Bac Tu hearts . E . Nhan
# viec . T . Tang qua"), or "" when the nearest villager has nothing to do.
func _jobs_prompt() -> String:
	if village_jobs == null:
		return ""
	var near_buffalo: String = village_jobs.buffalo_prompt()
	if near_buffalo != "":
		return near_buffalo
	var v := _aff_nearest_villager()
	if v == null:
		return ""
	var a: String = village_jobs.e_action(str(v.name))
	return aff_prompt_label(str(v.name), aff_name(v), a) if a != "" else ""


# The nearest villager (within 3 m) whose job has an E action, if they should
# win E over the stations, loose stick, shop, climbable tree and the F fruit /
# book hints later in the chain (final fix M-prompt): when they stand within
# GIVER_WINS m, or nearer than every one of those. Else null.
const GIVER_WINS := 1.5
func _job_giver_first() -> Node3D:
	if village_jobs == null or player == null:
		return null
	var v := _aff_nearest_villager()
	if v == null or village_jobs.e_action(str(v.name)) == "":
		return null
	var p := player.position
	var vd := Vector2(p.x - v.position.x, p.z - v.position.z).length()
	if vd <= GIVER_WINS:
		return v
	var other := INF
	var station := _nearest_station()
	if not station.is_empty():
		var sp: Array = station.get("position", [0.0, 0.0, 0.0])
		var at := Vector2(float(sp[0]), float(sp[2]))
		if station.get("id") == "dog" and dog != null:
			at = Vector2(dog.position.x, dog.position.z)
		other = minf(other, Vector2(p.x, p.z).distance_to(at))
	var stick := _nearest_loose_stick()
	if stick != null:
		other = minf(other, Vector2(p.x - stick.position.x, p.z - stick.position.z).length())
	var shop_i := _nearest_shop_index()
	if shop_i != -1:
		other = minf(other, Vector2(p.x, p.z).distance_to(_shop_clerk_at(shop_i)))

	var tree := _nearest_tree(1.55)
	if not tree.is_empty() and tree.get("climbable", false): # bamboo only hides you inside the bees game
		other = minf(other, Vector2(p.x - tree.x, p.z - tree.z).length())
	var fruit := _nearest_fruit(2.2)
	if not fruit.is_empty():
		other = minf(other, p.distance_to(fruit.node.position))
	for book in books:
		if is_instance_valid(book) and book.visible:
			var bd := Vector2(p.x - book.position.x, p.z - book.position.z).length()
			if bd < 2.4:
				other = minf(other, bd)
	return v if vd <= other else null


func _jobs_interact_nearest() -> bool:
	var v := _aff_nearest_villager()
	return v != null and _jobs_interact(str(v.name))


# Test hooks (Task 6): force a job of `template` on `giver` (params over the dealt
# ones), read the jobs. The forced job is a posting of the quest book (Q6).
func jobs_force(template: String, giver: String, params := {}) -> Dictionary:
	return village_jobs.force_job(template, giver, params) if village_jobs != null else {}


func jobs_state() -> Array:
	return village_jobs.jobs if village_jobs != null else []


# --- The player's bicycle (wave 4 Task 1): game/life/Bicycle.gd owns the
# mesh, the ride and the rider pose; these _bike_* hooks are its only ties
# here. E near the bike mounts it, E on it stops and gets off; both come
# first in _prompt() and _interact(), under the same condition. ---

var bike = null # game/life/Bicycle.gd
var bike_recall = null # game/quest/BikeRecall.gd: the board at the bus stop that calls the bike home


func _bike_setup() -> void:
	bike = preload("res://game/life/vehicles/Bicycle.gd").new()
	scene_root.add_child(bike)
	bike.setup(self)
	if home != null and home.has_method("bike_point"):
		bike.place(home.bike_point(), home.bike_yaw())


func _bike_riding() -> bool:
	return bike != null and bike.riding_or_mounting()


# The bike carries the player this tick (instead of walking).
func _bike_drive(delta: float) -> bool:
	return bike != null and bike.drive(delta)


# While riding only E (get off) is live: no jump, fly, roll, Kame, tools.
func _bike_keys() -> bool:
	if not _bike_riding():
		return false
	if Input.is_action_just_pressed("act_interact"):
		_interact() # fire and forget: it may wait for the service
	return true


func _bike_interact() -> bool:
	if bike == null:
		return false
	if bike.riding_or_mounting():
		bike.request_dismount()
		return true
	if _bike_mount_first():
		return bike.mount()
	return false


func _bike_prompt() -> String:
	if bike == null:
		return ""
	if bike.riding_or_mounting():
		return "Đạp xe · W đạp · S phanh, dừng rồi giữ S để lùi · A/D lái · Shift rướn · E xuống xe"
	if _bike_mount_first():
		return "E · Dựng xe lên và đạp" if bike.is_fallen() else "E · Lên xe đạp"
	return ""


# The parked bike's E comes 2nd in _prompt() and _interact() only when no
# place-bound target in range (the home bed, chest or Mẹ, a treasure chest,
# a shop clerk, a herb) is nearer than the bike; a nearer one wins, and
# both chains ask this same question (wave 4 final fix M1).
func _bike_mount_first() -> bool:
	if bike == null or player == null or not bike.can_mount():
		return false
	var p := player.position
	var bike_d := Vector2(p.x - bike.global_position.x, p.z - bike.global_position.z).length()
	return _place_e_dist(p) >= bike_d


# Flat distance to the nearest place-bound target in range, INF if none.
func _place_e_dist(p: Vector3) -> float:
	var best := INF
	if home != null and home.prompt(p) != "":
		best = minf(best, home.nearest_dist(p))
	if treasure != null and treasure.prompt(p) != "":
		best = minf(best, treasure.chest_dist(p))
	var shop_i := _nearest_shop_index()
	if shop_i != -1:
		best = minf(best, Vector2(p.x, p.z).distance_to(_shop_clerk_at(shop_i)))
	if herbs != null and herbs.prompt(p) != "":
		best = minf(best, herbs.nearest_dist(p))
	if manor != null and manor.prompt(p) != "":
		best = minf(best, manor.nearest_dist(p))
	return best

# --- Races (wave 4 Task 2): game/life/Races.gd owns the three courses (Đổ
# đèo, Vòng quanh làng, Leo đỉnh), their gates, start boards, NPC riders and
# the RaceHUD; these _race_* functions are its only hooks here. The start
# board's E comes first in _prompt() and _interact() (before the bike's),
# under the same condition (Races.e_action()). ---

var races = null # game/life/Races.gd


func _race_setup() -> void:
	races = preload("res://game/life/activities/Races.gd").new()
	scene_root.add_child(races)
	races.setup(self)


func _race_update(delta: float) -> void:
	if races != null:
		races.update(delta)


func _race_prompt() -> String:
	return races.e_action() if races != null else ""


func _race_interact() -> bool:
	return races != null and races.interact()


# --- Hang Dơi, the mountain cave (wave 4 Task 4): game/mountain/Cave.gd owns
# the tunnel, its collision, the cut in the terrain at the mouth, the
# darkness and the flashlight; these _cave_* functions are its only hooks. ---

var cave = null # game/mountain/Cave.gd
var secret_cave = null # game/cave2/SecretCave.gd: Hang Bí Mật behind the waterfall
var puzzle_host = null # game/puzzle/PuzzleHost.gd: the chests' mini-game panel (plan 4b)
var cave_chests = null # game/cave2/CaveChests.gd: the five locked chests and the combination lock's clues


func _cave_setup() -> void:
	cave = preload("res://game/mountain/Cave.gd").new()
	cave.setup(self)
	if not cave.ok:
		cave = null
	secret_cave = preload("res://game/cave2/SecretCave.gd").new()
	add_child(secret_cave)
	secret_cave.setup(self)
	if not secret_cave.ok:
		secret_cave.queue_free()
		secret_cave = null
	else:
		# the mini-game host and the five locked chests (plan 4b M5)
		puzzle_host = preload("res://game/puzzle/PuzzleHost.gd").new()
		add_child(puzzle_host)
		cave_chests = preload("res://game/cave2/CaveChests.gd").new()
		add_child(cave_chests)
		cave_chests.setup(self)
		register_interactable(cave_chests)


# Floor under (x, ref_y, z) when that's inside a cave, else -INF.
func _cave_ground(x: float, z: float, ref_y: float) -> float:
	var g := -INF
	if cave != null:
		g = cave.ground_at(x, z, ref_y)
	if g == -INF and secret_cave != null:
		g = secret_cave.ground_at(x, z, ref_y)
	return g


# Keeps the follow camera inside the cave's rock while the player is in it.
func _cave_camera(look: Vector3, desired: Vector3) -> Vector3:
	if not ((cave != null and cave.inside(look, 0.3)) or (secret_cave != null and secret_cave.inside(look, 0.3))):
		return desired
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(look, desired, preload("res://game/mountain/Cave.gd").CAVE_LAYER)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return desired
	var back := (look - desired).normalized()
	return hit.position + back * 0.35 + hit.normal * 0.15


func _cave_update(delta: float) -> void:
	# Hang Dơi owns the torch and the darkness (the secret cave's goes
	# through it); the bats flutter in either cave, even without Hang Dơi
	if cave != null:
		cave.update_flashlight()
		if camera != null:
			cave.extra_darkness = secret_cave.darkness_at(camera.global_position) if secret_cave != null else 0.0
			cave.update_environment(environment_settings, camera.global_position, delta)
		if player != null:
			var hint: String = cave.update_hint(player.position, delta)
			if hint != "":
				_toast(hint, true)
	if player != null and secret_cave != null:
		var hint2: String = secret_cave.update_hint(player.position, delta)
		if hint2 != "":
			_toast(hint2, true)
	if player != null:
		var in_cave: bool = (cave != null and cave.inside(player.global_position)) or (secret_cave != null and secret_cave.inside(player.global_position))
		if secret_cave != null and secret_cave.inside(player.global_position):
			_cave2_first_entry()
		if audio != null and in_cave and randf() < delta * 0.01:
			audio.play_sfx("bat_flutter", player.global_position + Vector3(randf_range(-3.0, 3.0), randf_range(1.0, 3.0), randf_range(-3.0, 3.0)))


func _cave_torch_mesh() -> Node3D:
	if cave == null:
		return preload("res://game/mountain/Cave.gd").new().torch_mesh()
	return cave.torch_mesh()


func _cave_flashlight_toggle() -> bool:
	return cave != null and cave.toggle_flashlight()


func _cave_flashlight_prompt() -> String:
	return cave.flashlight_prompt() if cave != null else ""


# --- The treasure chain (wave 4 Task 4): game/mountain/Treasure.gd owns the
# chests, the fragment at the cave sign, the HUD compass and the mũ cối;
# these _treasure_* functions are its only hooks here. ---

var treasure = null # game/mountain/Treasure.gd


func _treasure_setup() -> void:
	treasure = preload("res://game/mountain/Treasure.gd").new()
	treasure.setup(self, cave)


func _treasure_update(delta: float) -> void:
	if treasure != null:
		treasure.update(delta)


func _treasure_prompt() -> String:
	if treasure == null or player == null:
		return ""
	return treasure.prompt(player.position)


func _treasure_interact() -> bool:
	return treasure != null and player != null and await treasure.interact(player.position)


# --- Coin pouch dropped by a faint (profile/flags/pouch = {n, pos}) ---

const POUCH_REACH := 1.8
var pouch_node: MeshInstance3D = null


func pouch_data() -> Dictionary:
	if service == null:
		return {}
	var d = service.state.get_at("profile/flags/pouch", {})
	if d is Dictionary and int(d.get("n", 0)) > 0 and d.get("pos", null) is Array and (d.pos as Array).size() == 3:
		return d
	return {}


func pouch_position() -> Vector3:
	var d := pouch_data()
	if d.is_empty():
		return Vector3.ZERO
	return Vector3(float(d.pos[0]), float(d.pos[1]), float(d.pos[2]))


# Builds, moves or frees the little brown cloth bag to match the flag.
func _pouch_sync() -> void:
	var d := pouch_data()
	if d.is_empty():
		if pouch_node != null and is_instance_valid(pouch_node):
			pouch_node.queue_free()
		pouch_node = null
		return
	if pouch_node == null or not is_instance_valid(pouch_node):
		pouch_node = _build_pouch_mesh()
		scene_root.add_child(pouch_node)
	pouch_node.position = pouch_position() + Vector3(0.0, 0.16, 0.0)


func _build_pouch_mesh() -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = "CoinPouch"
	var body := SphereMesh.new()
	body.radius = 0.22
	body.height = 0.34 # flattened sack
	body.radial_segments = 16
	body.rings = 8
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.29, 0.15)
	mat.roughness = 0.95
	body.material = mat
	m.mesh = body
	var neck := MeshInstance3D.new()
	var nm := CylinderMesh.new()
	nm.top_radius = 0.06
	nm.bottom_radius = 0.1
	nm.height = 0.12
	nm.material = mat
	neck.mesh = nm
	neck.position = Vector3(0.0, 0.2, 0.0)
	m.add_child(neck)
	var tie := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.05
	tm.outer_radius = 0.075
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color(0.85, 0.7, 0.25)
	tm.material = tmat
	tie.mesh = tm
	tie.position = Vector3(0.0, 0.15, 0.0)
	tie.scale = Vector3(1.0, 0.8, 1.0)
	m.add_child(tie)
	return m


func _pouch_near(reach: float) -> bool:
	if player == null or pouch_data().is_empty():
		return false
	return player.position.distance_to(pouch_position()) < reach


# Fire-and-forget from _pickup(): the service pays the coins back, the "set"
# event clears the flag and _on_core_events frees the mesh.
func _pouch_collect() -> void:
	Callable(self, "_pouch_collect_async").call()


func _pouch_collect_async() -> void:
	var r: Dictionary = await service.request("pouch_pickup")
	if bool(r.get("ok", false)) and audio != null:
		audio.play_sfx("coin")
	_pouch_sync()


func _treasure_pickup_prompt() -> String:
	if treasure == null or player == null:
		return ""
	return treasure.pickup_prompt(player.position)


func _treasure_pickup() -> bool:
	return treasure != null and player != null and treasure.pickup(player.position)


# --- Ground cover (wave 4 Task 1 fix round 2; rebuilt in the feet fix of
# 2026-09-27). Only the terrain mesh has collision, so the player and the
# bike stand on it while the roads, yards, floors, ground patches and road
# stones drawn over it (2-20 cm higher) have none. game/life/GroundCover.gd
# copies the walkable triangles of every static, opaque mesh and low
# MultiMesh instance (world space, one unscaled top-level body) onto its own
# physics layer: rays see the drawn ground there (FootIK lifts the body and
# feet onto it, the bike's wheel rays sit the tyres on it), but no body
# collides with it, so the zero-thickness rims never become ledges the
# capsule can't step over. Water, glass, plants, grass, people, vehicles and
# the mountain (exact HeightMapShape3D) are left out. ---

const GROUND_COVER_LAYER := 1 << 18 # physics layer 19: drawn ground cover, rays only (GroundCover.LAYER)
var ground_cover = null # the builder (game/life/GroundCover.gd): .body, .sources, .tris, .done


func _ground_cover_setup() -> void:
	ground_cover = preload("res://game/life/village/GroundCover.gd").new(self)
	_ground_cover_bake()
	_ground_foot_ik()


# Bakes the cover in 6 ms slices over the first frames, nearest the player
# first, from the frame after _ready (the save has placed the player by
# then); a teleport meanwhile re-sorts what is left (notify_teleport).
func _ground_cover_bake() -> void:
	await get_tree().process_frame
	while ground_cover != null and not ground_cover.step(6000):
		await get_tree().process_frame
	if ground_cover != null:
		print("GROUND COVER: %d meshes on the ray-only layer, %d walkable triangles, %.0f ms baking" % [ground_cover.sources, ground_cover.tris, ground_cover.work_ms])


# The player's soles on that ground (game/life/FootIK.gd): the rig's sole
# offset and a light two-foot alignment on slopes, first of the modifiers.
var foot_ik = null


func _ground_foot_ik() -> void:
	_player_hand() # resolves player_rig.realism
	var info: Dictionary = player_rig.get("realism", {})
	var model: Node3D = info.get("model")
	if model == null:
		return
	var skels := model.find_children("", "Skeleton3D", true, false)
	if skels.is_empty():
		return
	var skel: Skeleton3D = skels[0]
	foot_ik = preload("res://game/life/npc/FootIK.gd").new()
	foot_ik.name = "FootIK"
	foot_ik.setup(self, skel)
	skel.add_child(foot_ik)
	skel.move_child(foot_ik, 0)
	var overlay := skel.get_node_or_null("WeaponOverlay") # the bow clip goes on before FootIK plants the feet
	if overlay != null:
		skel.move_child(overlay, 0)
	held_tool_modifier = preload("res://game/life/HeldToolModifier.gd").new()
	held_tool_modifier.name = "HeldToolPose"
	held_tool_modifier.setup(self)
	skel.add_child(held_tool_modifier)


# --- The mountain wolves (wave 4 Task 5): game/mountain/WolfPack.gd runs the
# night packs on the slopes and Sói đầu đàn in Hang Dơi's big chamber (its
# own node, spawning through Enemies.spawn); this is its only hook here. ---

var wolf_pack = null # game/mountain/WolfPack.gd


func _wolf_setup() -> void:
	if enemies == null:
		return
	wolf_pack = preload("res://game/mountain/WolfPack.gd").new()
	wolf_pack.setup(self)


# --- Village life (NPC daily schedules): game/life/NpcLife.gd walks every
# villager, farmer, pupil and clerk through their day (NpcSchedule +
# VillageNav), keeps Mẹ busy in her yard and adds the extra pedestrians and
# NPC cyclists; _update_life hands it the people each tick (knocked ones stay
# here), and the shops open with their clerk's shift (_shop_is_open). ---

var npc_life = null # game/life/NpcLife.gd

# --- The village's animals (R4): game/life/animals/AnimalLife.gd gives the
# dog, the buffalo, the egrets, the pond fish and the small wild animals an
# AnimalBrain each — seeded wandering, wall rays, reactions to the player —
# where they used to march along hard-coded sine curves. ---

var animal_life = null # game/life/animals/AnimalLife.gd


func _animal_life_setup() -> void:
	if "raw" in OS.get_cmdline_user_args():
		return # the flat-colour capture has no animals to drive
	animal_life = preload("res://game/life/animals/AnimalLife.gd").new()
	add_child(animal_life)
	animal_life.setup(self)


# The red scarf (khăn quàng đỏ) is the pupils' alone: a grown-up villager
# whose toy model carried one is dressed without it (NpcLife walks them about
# among the pupils now).
func _npc_adult_outfits() -> void:
	if realism == null:
		return
	for person in people:
		if realism.is_pupil(str(person.name)):
			continue
		for leg in person.find_children("*Leg_L", "Node3D", true, false):
			var body := leg.get_parent() as Node3D
			var o: Dictionary = body.get_meta("outfit_override", {})
			if not o.has("scarf"):
				o["scarf"] = false
				body.set_meta("outfit_override", o)



func _npc_life_setup() -> void:
	if "raw" in OS.get_cmdline_user_args():
		return # the flat-colour capture has no realistic rigs to drive
	npc_life = preload("res://game/life/npc/NpcLife.gd").new()
	add_child(npc_life)
	npc_life.setup(self)


# --- The bridges and Dinh thự hoang (bridges/manor fix, 2026-09-27):
# game/life/Bridges.gd makes the four bridges solid, game/life/Manor.gd the
# manor's floors, stairs, railings and doors (and its candles); these are
# their only hooks here, besides _ground_height()/_manor_ground() and a
# manor door's E in _prompt(), _interact() and _place_e_dist(). ---

var bridges = null # game/life/Bridges.gd
var manor = null # game/life/Manor.gd


func _bridges_manor_setup() -> void:
	bridges = BridgesScript.new()
	scene_root.add_child(bridges)
	bridges.setup(self)
	manor = ManorScript.new()
	scene_root.add_child(manor)
	manor.setup(self)


func _manor_prompt() -> String:
	return manor.prompt(player.position) if manor != null and player != null else ""


func _manor_interact() -> bool:
	return manor != null and player != null and manor.interact(player.position)
