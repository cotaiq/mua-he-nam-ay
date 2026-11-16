extends "res://tests/TestCase.gd"
# tests/test_treehouse.gd — R2-G3: the tree house by the football ground
# (game/life/base/TreeHouse.gd). The pure block table grows strictly per
# level (AC-11.2), the built camp follows the saved level including a reload
# (AC-11.5), and the ladder's door is the one way into the Sổ căn cứ.

const TreeHouse = preload("res://game/life/base/TreeHouse.gd")
const BaseRules = preload("res://game/core/BaseRules.gd")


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


class FakeHud:
	extends Node
	var opened := 0
	func open_base() -> void:
		opened += 1


class FakeGame:
	extends Node3D
	var core := FakeState.new()
	var player := Node3D.new()
	var audio = null
	var movement_locked := false


# --- the pure shape table (AC-11.2) -----------------------------------------

func test_blocks_grow_strictly_per_level() -> void:
	var counts := []
	var heights := []
	for l in 6:
		var blocks := TreeHouse.blocks_for(l)
		counts.append(blocks.size())
		var top := 0.0
		for b in blocks:
			top = maxf(top, float((b.p as Vector3).y + (b.s as Vector3).y * 0.5))
		heights.append(top)
	for i in 5:
		check(int(counts[i]) < int(counts[i + 1]), "level %d adds blocks over level %d" % [i + 1, i])
		check(float(heights[i]) <= float(heights[i + 1]), "level %d never shrinks below level %d" % [i + 1, i])


# --- the built camp follows the saved level (AC-11.5) ------------------------

func _tree(state := {}) -> Array:
	var g := FakeGame.new()
	if not state.is_empty():
		g.core.data = state
	var th := TreeHouse.new()
	g.add_child(th)
	th.setup(g)
	th._ready() # driven directly: the test does not boot the world
	return [th, g]


func test_camp_builds_the_saved_level_and_survives_garbage() -> void:
	var t := _tree({"profile": {"base": {"level": 4, "built_day": 3}}})
	var th: TreeHouse = t[0]
	check(th.level == 4, "the camp builds level 4 from state (got %d)" % th.level)
	check(th.get_node("Camp").get_child_count() == TreeHouse.blocks_for(4).size(), "the camp draws every block of the pure table")
	var g: FakeGame = t[1]
	g.core.data = {"profile": {"base": {"level": 2, "built_day": 4}}}
	th.refresh()
	check(th.level == 2, "a reload to level 2 rebuilds the camp (got %d)" % th.level)
	check(th.get_node("Camp").get_child_count() == TreeHouse.blocks_for(2).size(), "the smaller level's camp has its own block count")
	g.core.data = {"profile": {"base": "vỡ rồi"}}
	th.refresh()
	check(th.level == 0, "a corrupted base reads as level 0")
	check(th.get_node("Camp").get_child_count() == TreeHouse.blocks_for(0).size(), "level 0 is the one plank")
	th.free()
	g.free()


# --- the ladder door: the only way in ----------------------------------------

func test_door_prompt_and_interact() -> void:
	var t := _tree({"profile": {"base": {"level": 1, "built_day": 1}}})
	var th: TreeHouse = t[0]
	var g: FakeGame = t[1]
	var hud := FakeHud.new()
	hud.name = "HUD"
	g.add_child(hud)
	g.player.position = th.door
	check(th.prompt() == "E · Căn cứ", "the prompt shows at the ladder's foot")
	g.player.position = th.door + Vector3(12.0, 0.0, 0.0)
	check(th.prompt() == "", "no prompt away from the ladder")
	g.player.position = th.door
	check(th.interact() == true, "E at the ladder is handled")
	check(hud.opened == 1, "it opened the Sổ căn cứ through the HUD")
	g.player.position = th.door + Vector3(12.0, 0.0, 0.0)
	check(th.interact() == false, "E away from the ladder is not the camp's")
	check(hud.opened == 1, "nothing else opened")
	th.free()
	g.free()
