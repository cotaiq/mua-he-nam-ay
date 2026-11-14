extends Node
# Central audio system: SFX/ambience/music buses, pooled voice players, the
# ambience director (time-of-day + area crossfades) and footsteps.
#
# Wiring (SceneRebuilder.gd): one setup hook (`audio.setup(self)` in _ready,
# right after scene_root is added) and one per-frame hook
# (`audio.update(delta)` from _physics_process). Everything else calls
# game.audio.play_sfx(...) / play_loop(...) / stop_loop(...).

const MANIFEST_PATH := "res://assets/audio/audio_manifest.json"
const AUDIO_DIR := "res://assets/audio/"
const SETTINGS_PATH := "user://settings.cfg"

const MAX_2D_VOICES := 8
const MAX_3D_VOICES := 14
const REPEAT_GUARD_MS := 40 # same 2D sfx name can't fire twice in the same tick
const AMBIENCE_FADE := 2.0 # seconds, per spec
const LOOP_FADE := 1.2

# time-of-day bands, in minutes-of-day (0..1440), per spec.
const MORNING_START := 300.0 # 05:00
const MORNING_END := 480.0 # 08:00
const EVENING_START := 1050.0 # 17:30
const EVENING_END := 1140.0 # 19:00
const NIGHT_START := 1110.0 # matches GameClock.NIGHT_START (18:30)
const NIGHT_END := 330.0 # matches GameClock.NIGHT_END (05:30)
const BLEND := 45.0 # minutes of crossfade either side of a band edge

# Ambience zones: key -> {center: Vector2(x,z), radius: float, track: String}.
# track is a key into AMBIENCE_TRACKS. Coordinates are approximate, taken
# from the existing gameplay consts (Manor, SchoolDay, Shops, Cave,
# CaveJungle, Summits, WolfRules) — see audio-report.md for sources.
var ZONES: Array = [
	{"key": "manor", "center": Vector2(63.0, -89.0), "radius": 16.0, "track": "manor"},
	{"key": "school", "center": Vector2(-41.0, -89.0), "radius": 14.0, "track": "school_yard"},
	{"key": "shops", "center": Vector2(-26.0, 21.3), "radius": 22.0, "track": "shop"},
	{"key": "cave_mouth", "center": Vector2(68.0, -377.5), "radius": 44.0, "track": "jungle"},
	{"key": "waterfall", "center": Vector2(63.0, -360.0), "radius": 34.0, "track": "waterfall"},
	{"key": "summit", "center": Vector2(57.0, -331.0), "radius": 70.0, "track": "mountain_wind"},
	{"key": "canal", "center": Vector2(7.0, -30.0), "radius": 60.0, "track": "canal_water", "long_z": true},
	{"key": "rice_field", "center": Vector2(35.0, -40.0), "radius": 55.0, "track": "rice_field"},
]

const AMBIENCE_TRACKS := {
	"village_morning": "amb/amb_village_morning.mp3",
	"village_day": "amb/amb_village_day.mp3",
	"village_evening": "amb/amb_village_evening.mp3",
	"village_night": "amb/amb_night.mp3",
	"rice_field": "amb/amb_rice_field.mp3",
	"canal_water": "amb/amb_canal_water.mp3",
	"beach_surf": "amb/amb_beach_surf.mp3",
	"waterfall": "amb/amb_waterfall.mp3",
	"river": "amb/amb_river.mp3",
	"mountain_wind": "amb/amb_mountain_wind.mp3",
	"pine_forest": "amb/amb_pine_forest.mp3",
	"jungle": "amb/amb_jungle.mp3",
	"cave": "amb/amb_cave.mp3",
	"manor": "amb/amb_manor.mp3",
	"school_yard": "amb/amb_school_yard.mp3",
	"classroom": "amb/amb_classroom.mp3",
	"shop": "amb/amb_market.mp3",
	"home_kitchen": "amb/amb_home_kitchen.mp3",
	"rain": "amb/amb_rain.mp3",
	"wolves_night": "amb/amb_wolves_night.mp3",
}

const FOOT_SURFACES := {
	"dirt": ["sfx/foot_dirt_1.mp3", "sfx/foot_dirt_2.mp3"],
	"stone": ["sfx/foot_stone_1.mp3"],
	"wood": ["sfx/foot_wood_1.mp3"],
	"stairs_wood": ["sfx/stairs_wood.mp3"],
	"grass": ["sfx/foot_grass_1.mp3"],
	"water": ["sfx/foot_water_1.mp3"],
	"leaves": ["sfx/foot_leaves_1.mp3"],
}
const STRIDE_WALK := 0.42
const STRIDE_RUN := 0.30

var game # SceneRebuilder scene, set by setup()

var _stream_cache: Dictionary = {} # "sfx/foo.mp3" -> AudioStream
var _loop_flags: Dictionary = {} # basename (no ext) -> bool, from manifest
var _warned_missing: Dictionary = {}
var _last_2d_time: Dictionary = {} # name -> ticks_msec

var _pool2d: Array = []
var _pool2d_next := 0
var _pool3d: Array = []
var _pool3d_next := 0

# key -> {player: Node, name: String, target_db: float, cur_db: float,
#          fading_out: bool, follow: Node3D}
var _loops: Dictionary = {}

var _ambience_players: Dictionary = {} # track key -> AudioStreamPlayer
var _ambience_gain: Dictionary = {} # track key -> current 0..1 gain
var _ambience_target: Dictionary = {} # track key -> target 0..1 gain

var _stride_dist := 0.0
var _last_player_pos := Vector3.ZERO
var _last_pos_valid := false

var _vol := {"master": 1.0, "music": 1.0, "sfx": 1.0, "ambience": 1.0}

var headless := false


func setup(game_ref) -> void:
	game = game_ref
	headless = DisplayServer.get_name() == "headless"
	_ensure_buses()
	_load_manifest()
	_build_pools()
	_build_ambience_players()
	_load_volume_settings()


# ---------------------------------------------------------------- buses ----

func _ensure_buses() -> void:
	for bus_name in ["Music", "SFX", "Ambience", "Voice"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			var idx := AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


func _bus_idx(bus_name: String) -> int:
	return AudioServer.get_bus_index(bus_name)


# -------------------------------------------------------------- manifest ---

func _load_manifest() -> void:
	var f := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if f == null:
		push_warning("AudioManager: manifest not found at " + MANIFEST_PATH)
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	for entry in parsed.get("sounds", []):
		var file: String = entry.get("file", "")
		if file == "":
			continue
		var base := file.get_file().get_basename()
		_loop_flags[base] = bool(entry.get("loop", false))


func _resolve_key(name: String) -> String:
	# Accepts a bare key ("jump"), a relative path ("sfx/jump.mp3") or
	# an amb/ key ("amb_village_day"). Returns the relative file path.
	if name.begins_with("sfx/") or name.begins_with("amb/"):
		return name
	if AMBIENCE_TRACKS.has(name):
		return AMBIENCE_TRACKS[name]
	return "sfx/" + name + ".mp3"


func _get_stream(name: String) -> AudioStream:
	var rel := _resolve_key(name)
	if _stream_cache.has(rel):
		return _stream_cache[rel]
	var path := AUDIO_DIR + rel
	if not ResourceLoader.exists(path):
		if not _warned_missing.has(rel):
			_warned_missing[rel] = true
			push_warning("AudioManager: missing audio file " + path)
		_stream_cache[rel] = null
		return null
	var stream: AudioStream = ResourceLoader.load(path)
	if stream == null:
		if not _warned_missing.has(rel):
			_warned_missing[rel] = true
			push_warning("AudioManager: failed to load " + path)
		_stream_cache[rel] = null
		return null
	var base := rel.get_file().get_basename()
	if stream is AudioStreamMP3 and _loop_flags.get(base, false):
		stream.loop = true
	_stream_cache[rel] = stream
	return stream


# ---------------------------------------------------------------- pools ----

func _build_pools() -> void:
	for i in MAX_2D_VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		p.name = "SFXVoice2D_%d" % i
		add_child(p)
		_pool2d.append(p)
	for i in MAX_3D_VOICES:
		var p3 := AudioStreamPlayer3D.new()
		p3.bus = "SFX"
		p3.name = "SFXVoice3D_%d" % i
		p3.max_distance = 60.0
		p3.unit_size = 6.0
		add_child(p3)
		_pool3d.append(p3)


func _acquire_2d() -> AudioStreamPlayer:
	for p in _pool2d:
		if not p.playing:
			return p
	var stolen: AudioStreamPlayer = _pool2d[_pool2d_next]
	_pool2d_next = (_pool2d_next + 1) % _pool2d.size()
	return stolen


func _acquire_3d() -> AudioStreamPlayer3D:
	for p in _pool3d:
		if not p.playing:
			return p
	var stolen: AudioStreamPlayer3D = _pool3d[_pool3d_next]
	_pool3d_next = (_pool3d_next + 1) % _pool3d.size()
	return stolen


# ----------------------------------------------------------------- sfx -----

# pos: null (2D), Vector3, or Node3D (position sampled once at play time).
func play_sfx(name: String, pos = null, vol_db: float = 0.0, pitch_jitter: float = 0.06) -> void:
	var stream := _get_stream(name)
	if stream == null:
		return
	var pitch := 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	if pos == null:
		var now := Time.get_ticks_msec()
		var last: int = _last_2d_time.get(name, -1000000)
		if now - last < REPEAT_GUARD_MS:
			return
		_last_2d_time[name] = now
		var p := _acquire_2d()
		p.stream = stream
		p.volume_db = vol_db
		p.pitch_scale = pitch
		p.play()
	else:
		var world_pos: Vector3
		if pos is Node3D:
			if not (pos as Node3D).is_inside_tree():
				return # not placed in the world yet: skip rather than error
			world_pos = (pos as Node3D).global_position
		else:
			world_pos = pos
		var p3 := _acquire_3d()
		p3.stream = stream
		p3.volume_db = vol_db
		p3.pitch_scale = pitch
		p3.global_position = world_pos
		p3.play()


# ---------------------------------------------------------------- loops ----

# node_or_pos: Node3D (followed every frame) or Vector3 (static) or null (2D).
func play_loop(key: String, name: String, node_or_pos = null, vol_db: float = 0.0) -> void:
	var stream := _get_stream(name)
	if stream == null:
		return
	var entry: Dictionary = _loops.get(key, {})
	if entry.has("player") and is_instance_valid(entry.player):
		# already looping this key: just retarget name/volume if changed.
		if entry.get("name", "") != name:
			entry.player.stream = stream
			entry["name"] = name
		entry["target_db"] = vol_db
		entry["fading_out"] = false
		entry["follow"] = node_or_pos if node_or_pos is Node3D else null
		if node_or_pos is Vector3 and entry.player is AudioStreamPlayer3D:
			entry.player.global_position = node_or_pos
		_loops[key] = entry
		return
	var player: Node
	if node_or_pos == null:
		var p2 := AudioStreamPlayer.new()
		p2.bus = "SFX"
		player = p2
	else:
		var p3 := AudioStreamPlayer3D.new()
		p3.bus = "SFX"
		p3.max_distance = 60.0
		p3.unit_size = 6.0
		player = p3
	player.name = "Loop_" + key
	add_child(player)
	# global_position needs the player in the tree first
	if player is AudioStreamPlayer3D:
		if node_or_pos is Node3D:
			if (node_or_pos as Node3D).is_inside_tree():
				player.global_position = (node_or_pos as Node3D).global_position
		else:
			player.global_position = node_or_pos
	player.stream = stream
	player.volume_db = -80.0
	player.play()
	_loops[key] = {
		"player": player,
		"name": name,
		"target_db": vol_db,
		"cur_db": -80.0,
		"fading_out": false,
		"follow": node_or_pos if node_or_pos is Node3D else null,
	}


func stop_loop(key: String) -> void:
	if not _loops.has(key):
		return
	_loops[key]["fading_out"] = true


func is_looping(key: String) -> bool:
	return _loops.has(key) and not _loops[key].get("fading_out", false)


func _update_loops(delta: float) -> void:
	var to_remove: Array = []
	for key in _loops.keys():
		var entry: Dictionary = _loops[key]
		var player: Node = entry.player
		if not is_instance_valid(player):
			to_remove.append(key)
			continue
		var follow: Node3D = entry.get("follow")
		if follow != null and is_instance_valid(follow) and follow.is_inside_tree() and player is AudioStreamPlayer3D:
			player.global_position = follow.global_position
		var target: float = -80.0 if entry.fading_out else entry.target_db
		var cur: float = entry.cur_db
		cur = move_toward(cur, target, (80.0 / LOOP_FADE) * delta)
		entry["cur_db"] = cur
		player.volume_db = cur
		if entry.fading_out and cur <= -79.0:
			player.stop()
			player.queue_free()
			to_remove.append(key)
		_loops[key] = entry
	for key in to_remove:
		_loops.erase(key)


# ------------------------------------------------------ ambience director --

func _build_ambience_players() -> void:
	for track_key in AMBIENCE_TRACKS.keys():
		var p := AudioStreamPlayer.new()
		p.bus = "Ambience"
		p.name = "Amb_" + track_key
		p.volume_db = -80.0
		add_child(p)
		_ambience_players[track_key] = p
		_ambience_gain[track_key] = 0.0
		_ambience_target[track_key] = 0.0


# Pure: time-of-day band weights (sum to 1), given minute-of-day 0..1440.
static func time_layer_weights(minute: float) -> Dictionary:
	var w := {"morning": 0.0, "day": 0.0, "evening": 0.0, "night": 0.0}
	var m := fmod(minute, 1440.0)
	if m < 0.0:
		m += 1440.0

	# night wraps across midnight: [NIGHT_START..1440) U [0..NIGHT_END)
	var t_night := 0.0
	if m >= NIGHT_START:
		t_night = clampf((m - NIGHT_START) / BLEND, 0.0, 1.0)
	elif m < NIGHT_END:
		t_night = clampf((NIGHT_END - m) / BLEND, 0.0, 1.0)
	else:
		t_night = 0.0

	var t_morning := 0.0
	if m >= MORNING_START and m <= MORNING_END:
		var edge_in: float = clampf((m - MORNING_START) / BLEND, 0.0, 1.0)
		var edge_out: float = clampf((MORNING_END - m) / BLEND, 0.0, 1.0)
		t_morning = minf(edge_in, edge_out)
	elif m > MORNING_END and m < MORNING_END + BLEND:
		t_morning = clampf((MORNING_END + BLEND - m) / BLEND, 0.0, 1.0)
	elif m < MORNING_START and m > MORNING_START - BLEND:
		t_morning = clampf((m - (MORNING_START - BLEND)) / BLEND, 0.0, 1.0)

	var t_evening := 0.0
	if m >= EVENING_START and m <= EVENING_END:
		var e_in: float = clampf((m - EVENING_START) / BLEND, 0.0, 1.0)
		var e_out: float = clampf((EVENING_END - m) / BLEND, 0.0, 1.0)
		t_evening = minf(e_in, e_out)
	elif m > EVENING_END and m < EVENING_END + BLEND:
		t_evening = clampf((EVENING_END + BLEND - m) / BLEND, 0.0, 1.0)
	elif m < EVENING_START and m > EVENING_START - BLEND:
		t_evening = clampf((m - (EVENING_START - BLEND)) / BLEND, 0.0, 1.0)

	w.night = t_night
	w.morning = t_morning * (1.0 - t_night)
	w.evening = t_evening * (1.0 - t_night)
	w.day = clampf(1.0 - w.night - w.morning - w.evening, 0.0, 1.0)
	return w


# Pure: area zone weights by inverse-square-ish falloff from each zone's
# center, given the player's XZ position and the zones array (key/center/
# radius). Returns {zone_key: weight}, weights sum to <=1 (remainder is
# "no area", i.e. open village/countryside).
static func area_weights_for(pos_xz: Vector2, zones: Array) -> Dictionary:
	var w := {}
	var total := 0.0
	for z in zones:
		var center: Vector2 = z.center
		var radius: float = z.radius
		var d: float = pos_xz.distance_to(center)
		if d >= radius * 1.6:
			continue
		var t: float = clampf(1.0 - d / (radius * 1.6), 0.0, 1.0)
		w[z.key] = t * t
		total += w[z.key]
	if total > 1.0:
		for k in w.keys():
			w[k] = w[k] / total
	return w


func _current_area_weights() -> Dictionary:
	if game == null or game.player == null:
		return {}
	var p: Vector3 = game.player.position
	return area_weights_for(Vector2(p.x, p.z), ZONES)


func _update_ambience(delta: float, minute: float, night: bool) -> void:
	var tw := time_layer_weights(minute)
	var aw := _current_area_weights()
	var area_total := 0.0
	for v in aw.values():
		area_total += v
	var open_weight: float = clampf(1.0 - area_total, 0.0, 1.0)

	# base village layer (time-of-day) fills whatever isn't covered by an
	# area zone; inside cave/manor/etc the village track fades out.
	_ambience_target["village_morning"] = tw.morning * open_weight
	_ambience_target["village_day"] = tw.day * open_weight
	_ambience_target["village_evening"] = tw.evening * open_weight
	_ambience_target["village_night"] = tw.night * open_weight

	for t in AMBIENCE_TRACKS.keys():
		if t.begins_with("village_"):
			continue
		_ambience_target[t] = 0.0

	for zk in aw.keys():
		var zone = _zone_by_key(zk)
		if zone == null:
			continue
		var track: String = zone.track
		_ambience_target[track] = _ambience_target.get(track, 0.0) + aw[zk]

	# jungle vs pine at the mountain: cave_mouth zone already carries
	# "jungle"; pine forest fills the rest of the mountain (distance from
	# village centre beyond the wolf-safe radius) minus jungle/cave/summit.
	if game != null and game.player != null:
		var p: Vector3 = game.player.position
		var from_village := Vector2(p.x, p.z).distance_to(Vector2(-8.0, -25.0))
		if from_village > 150.0:
			var mountain_covered: float = _ambience_target.get("jungle", 0.0) + _ambience_target.get("mountain_wind", 0.0) + _ambience_target.get("waterfall", 0.0)
			_ambience_target["pine_forest"] = clampf(1.0 - mountain_covered, 0.0, 1.0) * clampf((from_village - 150.0) / 40.0, 0.0, 1.0)
			if night:
				_ambience_target["wolves_night"] = 0.6 * clampf((from_village - 150.0) / 60.0, 0.0, 1.0)

	# cave interior overrides everything else (dedicated ambience).
	if game != null and game.player != null:
		var pcur: Vector3 = game.player.position
		if ("cave" in game and game.cave != null and game.cave.has_method("inside") and game.cave.inside(pcur, 1.0)) or (game.get("secret_cave") != null and game.secret_cave.inside(pcur, 1.0)):
			for t2 in AMBIENCE_TRACKS.keys():
				_ambience_target[t2] = 0.0
			_ambience_target["cave"] = 1.0

	# rain: only if a weather system exists on game (e.g. game.weather with
	# is_raining()); no such system today, so this is a no-op guard.
	if game != null and "weather" in game and game.weather != null and game.weather.has_method("is_raining") and game.weather.is_raining():
		_ambience_target["rain"] = 1.0

	var rate := 1.0 / AMBIENCE_FADE
	for t3 in AMBIENCE_TRACKS.keys():
		var cur: float = _ambience_gain.get(t3, 0.0)
		var target: float = _ambience_target.get(t3, 0.0)
		cur = move_toward(cur, target, rate * delta)
		_ambience_gain[t3] = cur
		var player: AudioStreamPlayer = _ambience_players.get(t3)
		if player == null:
			continue
		if cur <= 0.001:
			if player.playing:
				player.stop()
			player.volume_db = -80.0
			continue
		if not player.playing and player.stream != null:
			player.play()
		player.volume_db = linear_to_db(clampf(cur, 0.001, 1.0))


func _zone_by_key(key: String):
	for z in ZONES:
		if z.key == key:
			return z
	return null


# ------------------------------------------------------------ footsteps ----

# Pure: pick a surface key for a world XZ position, given simple zone hints.
# `in_cave`/`in_manor`/`near_water` are booleans the caller already knows
# cheaply (cave.inside(), manor rect, swimming state); this stays a pure
# function so it's unit-testable without a live scene.
static func pick_surface(in_cave: bool, in_manor: bool, on_stairs: bool, in_water: bool, in_shop_or_school: bool, in_jungle_or_forest: bool) -> String:
	if in_water:
		return "water"
	if on_stairs:
		return "stairs_wood"
	if in_cave:
		return "stone"
	if in_manor:
		return "wood"
	if in_shop_or_school:
		return "stone"
	if in_jungle_or_forest:
		return "leaves"
	return "dirt"


func _update_footsteps(delta: float) -> void:
	if game == null or game.player == null:
		return
	var p: Vector3 = game.player.position
	if not _last_pos_valid:
		_last_player_pos = p
		_last_pos_valid = true
		return
	var moved := Vector2(p.x - _last_player_pos.x, p.z - _last_player_pos.z).length()
	_last_player_pos = p
	if not game.player.is_on_floor():
		return
	if game.flying or not game.climbing.is_empty():
		return
	if game.has_method("_bike_riding") and game._bike_riding():
		return # spec: no footsteps on bike
	if not game.activity.is_empty():
		return
	_stride_dist += moved
	var running: bool = Input.is_action_pressed("move_run") if InputMap.has_action("move_run") else false
	var creeping: bool = game.rat_hunt != null and "sneaking" in game.rat_hunt and game.rat_hunt.sneaking
	var stride: float = STRIDE_RUN if running else STRIDE_WALK
	if _stride_dist < stride:
		return
	_stride_dist = 0.0
	if moved < 0.001:
		return
	var in_cave: bool = ("cave" in game and game.cave != null and game.cave.has_method("inside") and game.cave.inside(p, 1.0)) or (game.get("secret_cave") != null and game.secret_cave.inside(p, 1.0))
	var in_manor: bool = p.x >= 51.85 and p.x <= 74.15 and p.z >= -96.2 and p.z <= -81.75
	var in_shop_school: bool = Vector2(p.x, p.z).distance_to(Vector2(-26.0, 21.3)) < 22.0 or Vector2(p.x, p.z).distance_to(Vector2(-41.0, -89.0)) < 14.0
	var in_jungle_forest: bool = Vector2(p.x, p.z).distance_to(Vector2(-8.0, -25.0)) > 150.0
	var in_water: bool = "swimming" in game and game.swimming
	var on_stairs: bool = "on_stairs" in game and game.on_stairs
	var surface: String = pick_surface(in_cave, in_manor, on_stairs, in_water, in_shop_school, in_jungle_forest)
	var files: Array = FOOT_SURFACES.get(surface, FOOT_SURFACES.dirt)
	var file: String = files[randi() % files.size()]
	var vol := -3.5 if running else -7.5
	if creeping:
		vol -= 10.0
	play_sfx(file, null, vol, 0.08)


# ------------------------------------------------------------ per-frame ----

func update(delta: float) -> void:
	if game == null:
		return
	_update_loops(delta)
	var minute: float = game.clock.minute() if game.clock != null else 480.0
	var night: bool = game.night
	_update_ambience(delta, minute, night)
	_update_footsteps(delta)


# ------------------------------------------------------------- settings ----

func _db_for(linear: float) -> float:
	return linear_to_db(clampf(linear, 0.0001, 1.0)) if linear > 0.0001 else -80.0


func set_volume(bus_key: String, linear: float) -> void:
	linear = clampf(linear, 0.0, 1.0)
	_vol[bus_key] = linear
	var bus_name: String = {"master": "Master", "music": "Music", "sfx": "SFX", "ambience": "Ambience"}.get(bus_key, "")
	var idx := _bus_idx(bus_name)
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, _db_for(linear))
	_save_volume_settings()


func get_volume(bus_key: String) -> float:
	return _vol.get(bus_key, 1.0)


func _load_volume_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	for key in ["master", "music", "sfx", "ambience"]:
		var v := float(cfg.get_value("audio", key, 1.0)) # default for old saves: full volume
		set_volume(key, v)


func _save_volume_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	for key in _vol.keys():
		cfg.set_value("audio", key, _vol[key])
	cfg.save(SETTINGS_PATH)
