extends "res://tests/TestCase.gd"
# tests/test_treasure_map.gd — R2-G4 (US-14): the paper map opened from the
# Sổ căn cứ draws its pins from base.json's treasure_spots, filtered LIVE by
# the state's opened chests (an opened pin disappears entirely, AC-14.2),
# and tapping a pin only names its area (UI-UX-R2 §5: "Kho báu · <vùng>",
# no waypoint, no reward hint).
# Needs assets/: MapPanel loads the baked map jpg + json (tests/needs_assets.txt).

const MapPanel = preload("res://game/ui/MapPanel.gd")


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


class FakeService:
	extends RefCounted
	var state := FakeState.new()


class FakeGame:
	extends Node
	var service: FakeService = FakeService.new()
	var player: Node3D = null
	var toasts: Array = []
	func _toast(msg: String, _priority: bool = false) -> void:
		toasts.append(msg)


func test_pins_follow_state_and_a_tap_names_the_area() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var g := FakeGame.new()
	g.player = Node3D.new()
	g.add_child(g.player) # in the tree: _player_xz reads the global transform
	g.service.state.data = {"profile": {"flags": {"treasure_opened": [false, false, false]}}}
	tree.root.add_child(g)
	var map := MapPanel.new()
	tree.root.add_child(map)
	# the runner drives everything inside SceneTree._initialize: a node added
	# before the first frame is "inside" but get_tree() is still null until
	# the loop has ticked once — so let the frame wire the tree first.
	await tree.process_frame
	map.treasure = true
	map.open(g, null) # a coroutine: it settles within the frames below
	await tree.process_frame
	await tree.process_frame
	check(map.treasure, "the map knows it is the treasure map")
	check(map._treasure_pins().size() == 3, "nothing opened: all 3 pins (AC-14.2)")
	var s: Dictionary = map._treasure_pins()[0]
	var area := str(s.get("area", ""))
	map._tap(map._treasure_spot_screen(s))
	check(not g.toasts.is_empty() and str(g.toasts.back()).begins_with("Kho báu · "), "tapping a pin names its area (got %s)" % str(g.toasts))
	check(str(g.toasts.back()).contains(area), "the toast carries the spot's own area name")
	# a chest opened behind the map drops its pin at once — the pins are
	# re-read from the state every frame, never cached (AC-14.2/14.3)
	g.service.state.data["profile"]["flags"]["treasure_opened"] = [true, false, false]
	check(map._treasure_pins().size() == 2, "an opened chest drops its pin live")
	for s2 in map._treasure_pins():
		check(int(s2.get("chest", -1)) != 0, "the opened chest's spot never leaks (AC-14.3)")
	map.close()
	await tree.process_frame # close() queue_frees the map: it is gone by the end of this frame
	tree.paused = false
	g.player.free()
	g.free()
