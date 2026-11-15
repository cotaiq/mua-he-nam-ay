extends "res://tests/TestCase.gd"
# Villager micro-life (R4c): the engage hold release (a player who only
# stands there lets the villager walk on), and the fidget poses at a
# destination. Headless: a fake game and bare dicts drive the real code.

const NpcLife = preload("res://game/life/npc/NpcLife.gd")


class FakeGame:
	var people: Array = []
	var ground_cover = null


func test_engage_releases_a_player_who_just_stands() -> void:
	var life = NpcLife.new()
	var g := FakeGame.new()
	life.game = g
	var p := Node3D.new()
	p.position = Vector3.ZERO
	g.people = [p]
	life.by_node[p] = {}
	life._player = Vector3(0.0, 0.0, 1.0)
	life._still_anchor = life._player
	for i in 100:
		life._update_engaged(0.1)
	check(life.engaged == p, "a player standing by the road still stops the nearest villager")
	for i in 40: # 12 s of standing about in all
		life._update_engaged(0.1)
	check(life.engaged == null, "after 12 s of the player just standing there, the villager walks on")
	check(life._engage_released.has(p), "and does not stop for them again right away")
	life._player = Vector3(4.0, 0.0, 1.0) # they finally walk off
	life._update_engaged(0.1)
	check(not life._engage_released.has(p), "the player walking off re-arms the greeting")
	p.free()
	life.free()


func test_fidget_poses_come_from_the_acts_set() -> void:
	var life = NpcLife.new()
	for act in ["market", "visit", "door", "rest", "yard", "school"]:
		var n := {"id": "Person_004", "seg": {"act": act}, "partner": null, "pose": ""}
		var seen := {}
		for k in 12:
			var pose: String = life._fidget_pose(n)
			check(pose in life.FIDGET_POSES[act], "%s: every fidget is one of the act's poses (%s)" % [act, pose])
			seen[pose] = true
		check(seen.size() >= 1, "%s: fidgets happen" % act)
	var work := {"id": "Person_004", "seg": {"act": "work"}, "partner": null, "pose": ""}
	check(life._fidget_pose(work) == "", "field work keeps its kneel: no fidget")
	var chat := {"id": "Person_004", "seg": {"act": "market"}, "partner": {"x": 1}, "pose": ""}
	check(life._fidget_pose(chat) == "", "no fidget mid-chat")
	life.free()


func test_fidget_is_reproducible() -> void:
	var life = NpcLife.new()
	var a := {"id": "Person_007", "seg": {"act": "rest"}, "partner": null, "pose": ""}
	var b := {"id": "Person_007", "seg": {"act": "rest"}, "partner": null, "pose": ""}
	var same := true
	for k in 12:
		if life._fidget_pose(a) != life._fidget_pose(b):
			same = false
	check(same, "the same villager fidgets the same way twice")
	life.free()
