extends "res://tests/TestCase.gd"

const AudioManager = preload("res://game/AudioManager.gd")
const MANIFEST_PATH := "res://assets/audio/audio_manifest.json"
const AUDIO_DIR := "res://assets/audio/"


func test_manifest_files_all_exist_and_load() -> void:
	var f := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	check(f != null, "manifest opens")
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	check(typeof(parsed) == TYPE_DICTIONARY, "manifest parses as a dictionary")
	var sounds: Array = parsed.get("sounds", [])
	check(sounds.size() == 108, "manifest lists 108 sounds (got %d)" % sounds.size()) # +amb_beach_surf.mp3 (Task 7: real outer-world surf loop)
	var seen_files := {}
	for entry in sounds:
		var rel: String = entry.get("file", "")
		check(rel != "", "entry has a file field")
		var path := AUDIO_DIR + rel
		check(ResourceLoader.exists(path), "file exists: " + path)
		if ResourceLoader.exists(path):
			var stream: AudioStream = ResourceLoader.load(path)
			check(stream != null, "loads as an AudioStream: " + path)
			check(stream is AudioStreamMP3, "is AudioStreamMP3: " + path)
		check(not seen_files.has(rel), "no duplicate manifest entries: " + rel)
		seen_files[rel] = true


func test_loop_flag_applies_to_stream() -> void:
	var am := AudioManager.new()
	am._load_manifest()
	var stream: AudioStream = am._get_stream("wings_glide_loop")
	check(stream != null, "wings_glide_loop loads")
	if stream != null:
		check(stream.loop, "wings_glide_loop.loop == true")
	var one_shot: AudioStream = am._get_stream("jump")
	check(one_shot != null, "jump loads")
	if one_shot != null:
		check(not one_shot.loop, "jump.loop == false (not manifest-flagged)")
	am.free()


func test_missing_file_warns_once_no_crash() -> void:
	var am := AudioManager.new()
	am._load_manifest()
	var s1 := am._get_stream("this_sound_does_not_exist")
	var s2 := am._get_stream("this_sound_does_not_exist")
	check(s1 == null and s2 == null, "missing sound resolves to null, not a crash")
	check(am._warned_missing.has("sfx/this_sound_does_not_exist.mp3"), "missing file recorded so the warning fires once")
	am.free()


# --- pure ambience weight functions -----------------------------------

func test_time_layer_weights_sum_to_one() -> void:
	for m in [0.0, 200.0, 360.0, 480.0, 700.0, 1050.0, 1095.0, 1140.0, 1200.0, 1439.0]:
		var w := AudioManager.time_layer_weights(m)
		var total: float = w.morning + w.day + w.evening + w.night
		near(total, 1.0, "weights sum to 1 at minute %s" % m, 0.02)
		for k in w.keys():
			check(w[k] >= -0.001 and w[k] <= 1.001, "%s weight in range at minute %s" % [k, m])


func test_time_layer_weights_peaks() -> void:
	var noon := AudioManager.time_layer_weights(720.0)
	check(noon.day > 0.9, "noon is clearly day")
	var midnight := AudioManager.time_layer_weights(0.0)
	check(midnight.night > 0.9, "midnight is clearly night")
	var dawn := AudioManager.time_layer_weights(390.0) # 06:30, middle of the morning band
	check(dawn.morning > 0.9, "06:30 is clearly morning")
	var dusk := AudioManager.time_layer_weights(1095.0) # 18:15, middle of the evening band
	check(dusk.evening > 0.9, "18:15 is clearly evening")
	var deep_night := AudioManager.time_layer_weights(1300.0) # 21:40
	check(deep_night.night > 0.9, "21:40 is clearly night")


func test_area_weights_zero_far_away() -> void:
	var zones := [{"key": "manor", "center": Vector2(63.0, -89.0), "radius": 16.0, "track": "manor"}]
	var w := AudioManager.area_weights_for(Vector2(-8.0, -25.0), zones) # village centre, far from the manor
	check(w.is_empty() or w.get("manor", 0.0) < 0.01, "far from the manor: ~no manor weight")


func test_area_weights_strong_at_center() -> void:
	var zones := [{"key": "manor", "center": Vector2(63.0, -89.0), "radius": 16.0, "track": "manor"}]
	var w := AudioManager.area_weights_for(Vector2(63.0, -89.0), zones)
	check(w.get("manor", 0.0) > 0.9, "standing at the manor's centre: strong manor weight")


func test_area_weights_normalize_when_overlapping() -> void:
	var zones := [
		{"key": "a", "center": Vector2(0.0, 0.0), "radius": 20.0, "track": "a"},
		{"key": "b", "center": Vector2(1.0, 0.0), "radius": 20.0, "track": "b"},
	]
	var w := AudioManager.area_weights_for(Vector2(0.5, 0.0), zones)
	var total := 0.0
	for v in w.values():
		total += v
	check(total <= 1.001, "overlapping zone weights never exceed 1")


# --- pure surface picker ------------------------------------------------

func test_surface_picker_priorities() -> void:
	check(AudioManager.pick_surface(false, false, false, true, false, false) == "water", "water wins over everything")
	check(AudioManager.pick_surface(false, false, true, false, false, false) == "stairs_wood", "stairs before cave/manor")
	check(AudioManager.pick_surface(true, false, false, false, false, false) == "stone", "cave floor is stone")
	check(AudioManager.pick_surface(false, true, false, false, false, false) == "wood", "manor floor is wood")
	check(AudioManager.pick_surface(false, false, false, false, true, false) == "stone", "shop/school yard is stone/concrete")
	check(AudioManager.pick_surface(false, false, false, false, false, true) == "leaves", "jungle/forest floor is leaves")
	check(AudioManager.pick_surface(false, false, false, false, false, false) == "dirt", "default village surface is dirt")


# --- headless safety -----------------------------------------------------

func test_setup_is_headless_safe() -> void:
	# A bare AudioManager with no `game` set must not crash setup()/update().
	var tree := Engine.get_main_loop() as SceneTree
	var am := AudioManager.new()
	am.headless = DisplayServer.get_name() == "headless"
	if tree != null:
		tree.root.add_child(am) # pool players must be inside the tree to play()
	am._ensure_buses()
	am._load_manifest()
	am._build_pools()
	am._build_ambience_players()
	check(am._pool2d.size() > 0 and am._pool3d.size() > 0, "voice pools built")
	if tree != null and am.is_inside_tree():
		am.play_sfx("jump")
	am.play_sfx("nonexistent_sound_xyz") # must warn, not crash (no scene tree needed to hit the missing-file path)
	am.update(0.016) # game is null: must no-op, not crash
	check(true, "update() with no game set did not crash")
	if tree != null and am.is_inside_tree():
		tree.root.remove_child(am)
	am.free()


func test_buses_created() -> void:
	for bus_name in ["Music", "SFX", "Ambience", "Voice"]:
		check(AudioServer.get_bus_index(bus_name) != -1, "bus exists: " + bus_name)
