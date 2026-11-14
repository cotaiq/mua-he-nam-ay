extends "res://tests/TestCase.gd"
# Plan 6, Task S4: the new-game opening (game/story/Opening.gd), the character
# creation screen (game/story/CharacterCreate.gd) and the profile_set action
# (game/core/actions/ProfileActions.gd).

const ProfileActions = preload("res://game/core/actions/ProfileActions.gd")
const Opening = preload("res://game/story/Opening.gd")
const CharacterCreate = preload("res://game/story/CharacterCreate.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const SaveGame = preload("res://game/SaveGame.gd")
const DataStore = preload("res://game/core/DataStore.gd")

const SAVE_PATH := "user://test_character_create.json"


func _svc():
	var s = LocalService.new().setup(CoreState.new(), Inventory.new())
	ProfileActions.register(s)
	return s


class FakeGame:
	extends Node
	signal new_day
	var movement_locked := false
	var core = null
	var service = null
	var saved := 0
	var gender_applied := ""

	func save_now() -> void:
		saved += 1

	func apply_player_gender(g: String) -> void:
		gender_applied = g


func _game():
	var g = FakeGame.new()
	var s = _svc()
	g.core = s.state
	g.service = s
	Engine.get_main_loop().root.add_child(g)
	return g


# ---------------------------------------------------------------- profile_set

func test_profile_set_stores_name_and_gender() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("profile_set", {"name": "Nam", "gender": "boy"})
	check(r.ok, "a good name and gender pass (%s)" % r.error)
	check(s.state.get_at("profile/name") == "Nam", "name stored")
	check(s.state.get_at("profile/gender") == "boy", "gender stored")
	var r2: Dictionary = s.request_now("profile_set", {"name": "Lan", "gender": "girl"})
	check(r2.ok and s.state.get_at("profile/gender") == "girl", "girl accepted")


func test_profile_set_keeps_vietnamese_letters_digits_and_spaces() -> void:
	var s = _svc()
	for n in ["Bảo Ngọc", "Đặng Thị Hương", "Tí 2", "Nguyễn", "ngoc anh"]:
		var r: Dictionary = s.request_now("profile_set", {"name": n, "gender": "girl"})
		check(r.ok, "[%s] accepted (%s)" % [n, r.error])
		check(s.state.get_at("profile/name") == n, "[%s] stored as typed" % n)


func test_profile_set_trims_the_edges() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("profile_set", {"name": "  Nam  ", "gender": "boy"})
	check(r.ok and s.state.get_at("profile/name") == "Nam", "spaces around the name are cut")


func test_profile_set_length_limits() -> void:
	var s = _svc()
	check(s.request_now("profile_set", {"name": "A", "gender": "boy"}).ok, "1 character is fine")
	check(s.request_now("profile_set", {"name": "a".repeat(16), "gender": "boy"}).ok, "16 characters are fine")
	var long: Dictionary = s.request_now("profile_set", {"name": "a".repeat(17), "gender": "boy"})
	check(not long.ok and long.error == "bad_name", "17 characters are refused (%s)" % long.error)
	check(not s.request_now("profile_set", {"name": "", "gender": "boy"}).ok, "empty refused")
	check(not s.request_now("profile_set", {"name": "    ", "gender": "boy"}).ok, "only spaces refused")
	check(not s.request_now("profile_set", {"gender": "boy"}).ok, "no name refused")


func test_profile_set_refuses_odd_characters() -> void:
	var s = _svc()
	for n in ["Nam!", "a/b", "<b>x</b>", "Nam\nLan", "Nam\tLan", "Nam_1", "Nam-2", "Nam.", "😀", "a|b", "\\", "{player}", "Nam\u0001"]:
		var r: Dictionary = s.request_now("profile_set", {"name": n, "gender": "boy"})
		check(not r.ok and r.error == "bad_name", "[%s] refused (%s)" % [n.c_escape(), r.error])
	check(s.state.get_at("profile/name") == "", "nothing was written")


func test_profile_set_refuses_wrong_types() -> void:
	var s = _svc()
	for v in [5, null, ["Nam"], {"a": 1}, 1.5, true]:
		var r: Dictionary = s.request_now("profile_set", {"name": v, "gender": "boy"})
		check(not r.ok and r.error == "bad_name", "name %s refused (%s)" % [str(v), r.error])
		var r2: Dictionary = s.request_now("profile_set", {"name": "Nam", "gender": v})
		check(not r2.ok and r2.error == "bad_gender", "gender %s refused (%s)" % [str(v), r2.error])


func test_profile_set_refuses_other_genders() -> void:
	var s = _svc()
	for g in ["", "nam", "nu", "Boy", "GIRL", "boy ", "other", "boy|girl"]:
		var r: Dictionary = s.request_now("profile_set", {"name": "Nam", "gender": g})
		check(not r.ok and r.error == "bad_gender", "gender [%s] refused (%s)" % [g, r.error])
	check(s.state.get_at("profile/gender") == "", "gender still empty")


func test_a_refusal_writes_nothing() -> void:
	var s = _svc()
	s.request_now("profile_set", {"name": "Nam", "gender": "boy"})
	s.request_now("profile_set", {"name": "Nam!", "gender": "girl"})
	check(s.state.get_at("profile/name") == "Nam" and s.state.get_at("profile/gender") == "boy", "the earlier profile stays")
	s.request_now("profile_set", {"name": "Lan", "gender": "elf"})
	check(s.state.get_at("profile/name") == "Nam", "a good name with a bad gender changes neither field")


func test_profile_is_writable_only_at_name_and_gender() -> void:
	var s = _svc()
	s.register("t_seed", func(_svc, _p): return {"ok": true, "events": [{"type": "set", "path": "profile/seed", "value": 7}]})
	s.register("t_xu", func(_svc, _p): return {"ok": true, "events": [{"type": "set", "path": "profile/xu", "value": 999}]})
	s.register("t_name", func(_svc, _p): return {"ok": true, "events": [{"type": "set", "path": "profile/name", "value": "Nam"}]})
	s.register("t_deep", func(_svc, _p): return {"ok": true, "events": [{"type": "set", "path": "profile/name/x", "value": 1}]})
	check(s.request_now("t_seed").error == "bad_path", "profile/seed stays closed")
	check(s.request_now("t_xu").error == "bad_path", "profile/xu stays closed")
	check(s.request_now("t_name").ok, "profile/name is open (through a handler)")
	check(s.request_now("t_deep").error == "bad_path", "nothing below profile/name")


func test_params_cannot_smuggle_other_state() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("profile_set", {"name": "Nam", "gender": "boy", "seed": 5, "xu": 999, "path": "profile/xu"})
	check(r.ok, "extra params are ignored")
	check(int(s.state.get_at("profile/xu", 0)) == 0 and int(s.state.get_at("profile/seed", 0)) == 0, "and change nothing")


# ---------------------------------------------------------------- save / load

func test_profile_survives_a_save_and_load() -> void:
	var s = _svc()
	s.request_now("profile_set", {"name": "Bảo Ngọc", "gender": "girl"})
	check(SaveGame.write({"v": SaveGame.VERSION, "core": s.state.to_dict()}, SAVE_PATH), "saved")
	var d := SaveGame.read(SAVE_PATH)
	var g = FakeGame.new()
	g.core = CoreState.new()
	SaveGame._apply_core(g, d)
	check(g.core.get_at("profile/name") == "Bảo Ngọc", "name loaded")
	check(g.core.get_at("profile/gender") == "girl", "gender loaded")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	g.free()


func test_old_save_without_a_profile_loads_as_a_boy_without_a_name() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"v": 3, "stats": {"level": 5}}))
	f.close()
	var d := SaveGame.read(SAVE_PATH)
	var g = FakeGame.new()
	g.core = CoreState.new()
	SaveGame._apply_core(g, d)
	check(str(g.core.get_at("profile/name", "")) == "", "no name")
	check(SaveGame.gender_of(g.core) == "boy", "an old save's player stays a boy (%s)" % SaveGame.gender_of(g.core))
	g.core.set_at("profile/gender", "girl")
	check(SaveGame.gender_of(g.core) == "girl", "girl read back")
	g.core.set_at("profile/gender", "banana")
	check(SaveGame.gender_of(g.core) == "boy", "an unknown value falls back to boy")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	g.free()


func test_save_collect_carries_the_profile() -> void:
	# collect() takes the whole core, so name and gender ride along in the "core" block
	var s = _svc()
	s.request_now("profile_set", {"name": "Nam", "gender": "boy"})
	var core: Dictionary = s.state.to_dict()
	check(core.profile.name == "Nam" and core.profile.gender == "boy", "core dict has both")


# ---------------------------------------------------------------- when the opening runs

func test_opening_runs_for_a_new_game_only() -> void:
	var none := PackedStringArray()
	check(Opening.wanted("", none, true, false), "no name: the opening runs")
	check(not Opening.wanted("Nam", none, true, false), "a saved name: it does not")
	check(not Opening.wanted("   ", PackedStringArray(["--no-opening"]), true, false), "--no-opening skips it")


func test_fresh_skips_the_opening_unless_asked() -> void:
	check(not Opening.wanted("", PackedStringArray(["--fresh"]), true, false), "--fresh skips it")
	check(Opening.wanted("", PackedStringArray(["--fresh", "--opening"]), true, false), "--fresh --opening runs it")
	check(not Opening.wanted("", PackedStringArray(["--fresh", "--opening", "--no-opening"]), true, false), "--no-opening always wins")
	check(not Opening.wanted("Nam", PackedStringArray(["--fresh", "--opening"]), true, false), "--opening still needs a new game")


func test_tools_and_headless_runs_skip_the_opening() -> void:
	check(not Opening.wanted("", PackedStringArray(), false, false), "a scene added by a tool script (not the main scene) skips it")
	check(not Opening.wanted("", PackedStringArray(), true, true), "headless skips it")
	check(Opening.wanted("", PackedStringArray(["--opening"]), false, true), "--opening forces it anywhere")


func test_tool_scripts_skip_the_opening_even_as_current_scene() -> void:
	var tool_args := PackedStringArray(["godot", "--position", "-4000,-4000", "--path", ".", "--script", "res://tools/CaptureCity.gd"])
	var game_args := PackedStringArray(["godot", "--path", "."])
	check(not Opening.wanted("", PackedStringArray(), true, false, tool_args), "a tool run without --fresh skips it")
	check(Opening.wanted("", PackedStringArray(), true, false, game_args), "the game started normally runs it")
	check(Opening.wanted("", PackedStringArray(["--opening"]), true, false, tool_args), "--opening still forces it under --script")
	check(not Opening.wanted("", PackedStringArray(["--no-opening", "--opening"]), true, false, tool_args), "--no-opening wins")
	check(not Opening.wanted("", PackedStringArray(["--fresh"]), true, false, game_args), "--fresh still skips it")


# ---------------------------------------------------------------- the words are data

func test_opening_text_is_data() -> void:
	var t := DataStore.table("opening")
	check(not t.is_empty(), "assets/data/opening.json loads")
	var lines: Array = t.get("lines", [])
	check(lines.size() >= 3, "a few narrator lines")
	check(str(lines[0]).begins_with("Mùa hè năm ấy, tôi mười tuổi"), "the first line is the spec's")
	for l in lines:
		check(str(l).strip_edges() != "", "no empty line")
	var wake: Array = t.get("wake", [])
	check(wake.size() >= 1 and str(wake[0].get("who", "")) == "me", "Mẹ wakes the child")
	check(str(wake[0].get("text", "")) == "{player} ơi, dậy đi con, sang chào ông trưởng thôn đi!", "with the brief's line")
	var c: Dictionary = t.get("create", {})
	for k in ["title", "name_label", "name_hint", "boy", "girl", "start"]:
		check(str(c.get(k, "")) != "", "create.%s has text" % k)
	var errs: Dictionary = c.get("errors", {})
	check(str(errs.get("bad_name", "")) != "" and str(errs.get("bad_gender", "")) != "", "both refusals have a message")


# ---------------------------------------------------------------- the creation screen

func test_create_screen_defaults_and_validation() -> void:
	var g = _game()
	var cc = CharacterCreate.new().setup(g)
	g.add_child(cc)
	check(cc.gender() == "boy", "boy is selected first")
	check(not cc.can_start(), "no name yet: Bắt đầu is off")
	cc.set_name_text("Nam")
	check(cc.can_start(), "a name turns it on")
	cc.set_name_text("Nam!")
	check(not cc.can_start(), "an odd character turns it off")
	check(cc.problem() != "", "and says why")
	cc.set_name_text("a".repeat(17))
	check(not cc.can_start(), "too long is off")
	cc.set_name_text("   ")
	check(not cc.can_start(), "spaces only is off")
	cc.set_name_text("Lan")
	cc.select_gender("girl")
	check(cc.gender() == "girl" and cc.can_start(), "girl can be chosen")
	cc.select_gender("nope")
	check(cc.gender() == "girl", "an unknown gender is ignored")
	g.free()


func test_create_screen_confirm_writes_through_the_service() -> void:
	var g = _game()
	var cc = CharacterCreate.new().setup(g)
	g.add_child(cc)
	var got := []
	cc.done.connect(func(n, gd): got.append([n, gd]))
	cc.set_name_text("Lan")
	cc.select_gender("girl")
	var ok: bool = await cc.confirm()
	check(ok, "confirm succeeded")
	check(g.core.get_at("profile/name") == "Lan" and g.core.get_at("profile/gender") == "girl", "the service stored the profile")
	check(got == [["Lan", "girl"]], "done was emitted with the values (%s)" % [got])
	g.free()


func test_create_screen_refuses_a_bad_name_without_calling_done() -> void:
	var g = _game()
	var cc = CharacterCreate.new().setup(g)
	g.add_child(cc)
	var fired := []
	cc.done.connect(func(_n, _gd): fired.append(1))
	cc.set_name_text("")
	var ok: bool = await cc.confirm()
	check(not ok and fired.is_empty(), "empty name: nothing happens")
	check(g.core.get_at("profile/name") == "", "nothing stored")
	g.free()


# ---------------------------------------------------------------- the whole opening (no GPU)

func test_opening_walks_the_lines_then_creation_then_mother() -> void:
	var g = _game()
	var op = Opening.new().setup(g)
	g.add_child(op)
	var lines: int = Opening.lines().size()
	check(lines >= 3, "has lines")
	op.run()
	check(op.phase() == "intro", "starts with the narrator")
	check(g.movement_locked, "the child cannot walk meanwhile")
	var guard := 0
	while op.phase() == "intro" and guard < 4000:
		op.tick(0.25)
		guard += 1
	check(op.phase() == "create", "after the lines comes the creation screen (%s)" % op.phase())
	var cc = op.creation()
	check(cc != null, "the screen exists")
	if cc != null:
		cc.set_name_text("Tí Nị")
		cc.select_gender("girl")
		await cc.confirm()
	guard = 0
	while op.phase() != "wake" and op.phase() != "done" and guard < 200:
		op.tick(0.25)
		await Engine.get_main_loop().process_frame
		guard += 1
	check(g.core.get_at("profile/name") == "Tí Nị", "the name is in the core")
	check(g.gender_applied == "girl", "the player model was told (%s)" % g.gender_applied)
	check(g.saved >= 1, "saved, so the next start skips the opening")
	var d = op.dialogue()
	check(d != null and d.is_playing(), "Mẹ is talking")
	if d != null and d.is_playing():
		check(d.current_text() == "Tí Nị ơi, dậy đi con, sang chào ông trưởng thôn đi!", "with the child's name (%s)" % d.current_text())
		d.skip()
	guard = 0
	while op.phase() != "done" and guard < 200:
		op.tick(0.25)
		await Engine.get_main_loop().process_frame
		guard += 1
	check(op.phase() == "done", "the opening ends")
	check(not g.movement_locked, "the child can walk again")
	g.free()


func test_escape_skips_the_narration_but_not_the_creation() -> void:
	var g = _game()
	var op = Opening.new().setup(g)
	g.add_child(op)
	op.run()
	op.skip_intro()
	op.tick(0.1)
	check(op.phase() == "create", "Esc leaves the narration (%s)" % op.phase())
	op.skip_intro()
	op.tick(0.1)
	check(op.phase() == "create", "and the creation screen stays until a name is chosen")
	g.free()


# ---------------------------------------------------------------- the girl model

class FakeRealism:
	extends RefCounted
	var albedo_layers = null
	var pack_layers = null

	func _adjust(c: Color, _s: float, _v: float) -> Color:
		return c


func test_hair_swap_makes_a_girl_and_back() -> void:
	var RC = load("res://RealismCharacters.gd")
	var rc = RC.new(FakeRealism.new())
	var body := Node3D.new()
	var leg := Node3D.new()
	leg.name = "P_Leg_L"
	leg.position.y = 0.4
	body.add_child(leg)
	var torso := Node3D.new()
	body.add_child(torso)
	var arm := Node3D.new()
	arm.name = "P_Arm_L"
	torso.add_child(arm)
	var info: Dictionary = rc.build(body, true, 0, {"npc": ""})
	check(not info.is_empty(), "the preview body builds")
	if info.is_empty():
		body.free()
		return
	check(rc.child_hair_style(info) == "Hair_SimpleParted", "a boy starts with the boy's cut (%s)" % rc.child_hair_style(info))
	rc.set_child_gender(info, true)
	var girl_style: String = rc.child_hair_style(info)
	check(girl_style in ["Hair_Long", "Hair_Buns"], "a girl gets long hair or buns (%s)" % girl_style)
	var hairs := (info.skeleton as Skeleton3D).get_children().filter(func(m): return m.has_meta("hair_style"))
	check(hairs.size() == 1, "exactly one hair on the head (%d)" % hairs.size())
	var under := (info.skeleton as Skeleton3D).get_children().filter(func(m): return m.has_meta("hair_under"))
	check(under.size() == 1, "a close-cropped cap under the girl's strands (%d)" % under.size())
	rc.set_child_gender(info, false)
	check(rc.child_hair_style(info) == "Hair_SimpleParted", "and back to a boy")
	under = (info.skeleton as Skeleton3D).get_children().filter(func(m): return m.has_meta("hair_under"))
	check(under.is_empty(), "the cap goes with it")
	body.free()
