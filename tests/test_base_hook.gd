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
