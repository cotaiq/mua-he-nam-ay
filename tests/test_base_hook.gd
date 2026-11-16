extends "res://tests/TestCase.gd"
# tests/test_base_hook.gd — R2-G3's second commit: the scene side of the camp.
# The spawn hook (SceneRebuilder._setup_base) plants one TreeHouse wired to
# the scene, and the open Sổ căn cứ counts as a UI menu through the real
# _ui_menu_active() — the album panel test's headless pattern (a SceneRebuilder
# that skips the world build).

const GameHUD = preload("res://GameHUD.gd")


class FakeState:
	extends RefCounted
	var data := {}
	func get_at(path: String, fallback = null):
		var cur = data
		for key in path.split("/", false):
			if not (cur is Dictionary) or not (cur as Dictionary).has(key):
				return fallback
			cur = cur[key]
		return cur


class FakeGame:
	extends Node3D
	var core := FakeState.new()
	var movement_locked := false
	var audio = null

# A SceneRebuilder that skips the world build so the probe drives the real
# hook and the real menu check without booting the game.
class MenuScene:
	extends "res://SceneRebuilder.gd"
	func _ready() -> void:
		pass
	func _process(_delta: float) -> void:
		pass
	func _physics_process(_delta: float) -> void:
		pass
	func _input(_event: InputEvent) -> void:
		pass
	func _unhandled_input(_event: InputEvent) -> void:
		pass
	func _notification(_what: int) -> void:
		pass
	func _ground_height(_x: float, _z: float, _ref_y: float = 0.0) -> float:
		return 0.0 # the world build (and its terrain) is skipped in this probe


func test_scene_spawn_hook_and_menu_flag() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var scene := MenuScene.new()
	tree.root.add_child(scene)
	var hud := GameHUD.new()
	hud.name = "HUD"
	scene.add_child(hud)
	await tree.process_frame
	hud.set_process(false)
	var g := FakeGame.new()
	g.core.data = {"profile": {"base": {"level": 2, "built_day": 1}}}
	hud.game = g
	scene.core = g.core # the camp reads the level through the scene's state
	tree.paused = false
	scene._setup_base()
	check(scene.base != null and scene.get_node_or_null("TreeHouse") == scene.base, "the scene hook spawns one TreeHouse")
	check(scene.base.game == scene, "the camp is wired to the scene")
	check(scene.base.level == 2, "the camp builds the saved level on setup")
	hud.open_base()
	check(hud.base_open(), "the Sổ căn cứ opens over the scene")
	check(scene._ui_menu_active(), "SceneRebuilder._ui_menu_active() sees the open panel")
	if hud.base_open():
		hud.base.close()
	check(not hud.base_open() and not scene._ui_menu_active(), "closing the panel frees the menu check")
	hud.free()
	g.free()
	scene.free()


# The G3 rework this branch fixes: _setup_base must REGISTER the camp with
# the interaction router, or the ladder's E never opens the Sổ căn cứ. The
# test drives the real router walk (_prompt() / _interact()), not the camp
# object directly — the old test called _setup_base and the panel and missed
# the missing hook entirely.
func test_base_registered_through_router() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var scene := MenuScene.new()
	tree.root.add_child(scene)
	var hud := GameHUD.new()
	hud.name = "HUD"
	scene.add_child(hud)
	await tree.process_frame
	hud.set_process(false)
	var g := FakeGame.new()
	g.core.data = {"profile": {"base": {"level": 1, "built_day": 1}}}
	hud.game = g
	scene.core = g.core
	var player := Node3D.new()
	scene.player = player
	tree.paused = false
	scene._setup_base()
	check(scene.base != null and scene.base in scene.interactables, "_setup_base registers the camp with the router")
	player.position = scene.base.door
	check(scene._interaction_rig()._prompt() == "E · Căn cứ", "the router's prompt finds the ladder (got '%s')" % scene._interaction_rig()._prompt())
	await scene._interaction_rig()._interact()
	check(hud.base_open(), "E through the router opens the Sổ căn cứ")
	player.position = Vector3(300.0, 0.0, 300.0)
	check(scene._interaction_rig()._prompt() != "E · Căn cứ", "away from the ladder the camp's prompt is gone")
	if hud.base_open():
		hud.base.close()
	tree.paused = false
	player.free()
	hud.free()
	g.free()
	scene.free()


# --- R2-G4 (US-14): the base bed ---------------------------------------------

const Clock = preload("res://game/life/GameClock.gd")
const PlayerStats = preload("res://game/PlayerStats.gd")
const TreeHouseScript = preload("res://game/life/base/TreeHouse.gd")


class SleepyGame:
	extends Node
	var audio = null
	var core = preload("res://game/core/CoreState.gd").new()
	var clock
	var stats
	var player: Node3D = null
	var player_skills = null
	var movement_locked := false
	var toasts: Array = []
	var saved := false
	func _toast(msg: String, _priority: bool = false) -> void:
		toasts.append(msg)
	func save_now() -> void:
		saved = true


class FakeHud:
	extends Control
	var root: Control
	func _init() -> void:
		name = "HUD"
		root = Control.new()
		add_child(root)


# AR6 / AC-14.1: the base bed runs the SAME sleep chain as the bed at home
# (the one raised into game/life/Sleep.gd) — same vitals, same 06:00 clock
# jump, same save, the one toast verbatim. No HUD here, so the chain takes
# its no-fade path and mutates at once, like Home's own tests.
func test_base_bed_prompt_and_sleep_chain() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var g := SleepyGame.new()
	g.core.set_at("profile/base", {"level": 3, "built_day": 1})
	g.stats = PlayerStats.new()
	g.stats.hp = 1.0
	g.stats.stamina = 1.0
	g.stats.chi = 1.0
	g.clock = Clock.new()
	g.clock.set_mode("free")
	g.clock.free_day = 3
	g.clock.free_minute = 1380.0 # 23:00: the night must roll the day over
	var player := Node3D.new()
	g.player = player
	tree.root.add_child(g)
	var th := TreeHouseScript.new()
	th.name = "TreeHouse"
	th.setup(g)
	tree.root.add_child(th)
	await tree.process_frame # _ready plants the camp and reads level 3
	player.position = th.bed
	check(th.prompt() == "E · Ngủ", "the bed prompts word for word like the bed at home (got '%s')" % th.prompt())
	check(th.interact(), "E at the bed answers")
	check(g.stats.hp == g.stats.max_hp(), "the shared chain restored hp")
	check(g.stats.stamina == g.stats.max_stamina(), "stamina restored")
	check(g.clock.free_minute == 360.0, "the clock jumped to 06:00 like at home")
	check(g.clock.free_day == 4, "the night rolled the day over")
	check(g.saved, "the night saved")
	check(g.toasts.back() == "Ngủ một giấc ngon lành. Đã lưu.", "the toast is Home's own line verbatim (AR6)")
	check(not g.movement_locked, "movement unlocked after the night")
	# below level 3 the camp has no bed yet: nothing hinted at the bed spot
	g.core.set_at("profile/base", {"level": 0, "built_day": 1})
	th.refresh()
	player.position = th.bed
	check(th.prompt() == "", "a level-0 camp hints no bed")
	th.free()
	player.free()
	g.free()


# UI-UX-R2 §4: with a HUD, E at the bed asks FIRST (ConfirmSheet); "Để sau"
# leaves the night unstarted, "Ngủ" runs it.
func test_base_bed_asks_first_then_sleeps() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var g := SleepyGame.new()
	g.core.set_at("profile/base", {"level": 3, "built_day": 1})
	g.stats = PlayerStats.new()
	g.stats.hp = 1.0
	var hud := FakeHud.new()
	g.add_child(hud)
	var player := Node3D.new()
	g.player = player
	tree.root.add_child(g)
	var th := TreeHouseScript.new()
	th.name = "TreeHouse"
	th.setup(g)
	tree.root.add_child(th)
	await tree.process_frame
	player.position = th.bed
	th.interact()
	var sheet := hud.root.get_node_or_null("ConfirmSheet")
	check(sheet != null, "E at the bed asks through the ConfirmSheet first")
	var later: Button = null
	for b in sheet.find_children("*", "Button", true, false):
		if str((b as Button).text) == "Để sau":
			later = b
	later.pressed.emit()
	await tree.process_frame
	check(hud.root.get_node_or_null("ConfirmSheet") == null, "Để sau closes the sheet")
	check(g.stats.hp == 1.0, "Để sau starts no night")
	th.interact()
	sheet = hud.root.get_node_or_null("ConfirmSheet")
	var ok: Button = null
	for b in sheet.find_children("*", "Button", true, false):
		if str((b as Button).text) == "Ngủ":
			ok = b
	ok.pressed.emit()
	check(g.stats.hp == g.stats.max_hp(), "Ngủ runs the shared chain")
	th.free()
	player.free()
	g.free()
