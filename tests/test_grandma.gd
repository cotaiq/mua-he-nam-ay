extends "res://tests/TestCase.gd"
# Plan 6, Task S5: Bà nội (game/story/Grandma.gd): where she sits by day and by night,
# what she says, and how her evening invitation hands over to the bedtime path
# (Home.sleep -> Home.slept -> StoryRunner), never a second one.

const Grandma = preload("res://game/story/Grandma.gd")
const Cast = preload("res://game/story/Cast.gd")
const HouseBuilder = preload("res://game/life/village/HouseBuilder.gd")
const RC = preload("res://RealismCharacters.gd")


class FakeClock:
	extends RefCounted
	var night := false

	func is_night() -> bool:
		return night


class FakeTracker:
	extends RefCounted
	var events: Array = []

	func notify(e: Dictionary) -> void:
		events.append(e)


class FakeHome:
	extends Node
	signal slept
	var slept_count := 0

	func sleep() -> void:
		slept_count += 1
		slept.emit()


class FakeGame:
	extends Node
	var movement_locked := false
	var player: Node3D
	var clock = FakeClock.new()
	var quest_tracker = FakeTracker.new()
	var home: FakeHome
	var toasts: Array = []

	func _toast(msg: String, _p := false) -> void:
		toasts.append(msg)


func _root() -> Node:
	return Engine.get_main_loop().root


func _make(night := false):
	var g := FakeGame.new()
	g.player = Node3D.new()
	g.clock.night = night
	g.home = FakeHome.new()
	_root().add_child(g)
	g.add_child(g.player)
	g.add_child(g.home)
	var b = Grandma.new().setup(g, g.home)
	g.add_child(b)
	return [b, g]


func _bedtime_pending(b, on := true) -> void:
	b.step_override = {"id": "ke", "kind": "bedtime", "story": "cay_gao"} if on else {"id": "q", "kind": "quest", "story": "cay_gao"}


func test_she_sits_indoors_by_day_and_by_the_bed_at_night() -> void:
	var room := HouseBuilder.interior_rect()
	for night in [false, true]:
		var s: Dictionary = Grandma.seat(night)
		var p: Vector3 = s.pos
		check(room.has_point(Vector2(p.x, p.z)), "her %s seat is inside the house (%s)" % ["night" if night else "day", str(p)])
		check(bool(s.sitting), "she sits")
	var bed := HouseBuilder.to_world(HouseBuilder.BED)
	var np: Vector3 = Grandma.seat(true).pos
	var d := Vector2(np.x - bed.x, np.z - bed.z).length()
	check(d > 0.55 and d < 1.8, "at night she is beside the bed, not on it (%.2f m)" % d)
	var dp: Vector3 = Grandma.seat(false).pos
	check(Vector2(dp.x - np.x, dp.z - np.z).length() > 1.5, "and by day she sits somewhere else")
	check(Grandma.seat(true).has("lamp"), "the night seat has the oil lamp beside it")


func test_day_words_are_gentle_and_come_from_the_table() -> void:
	var pr: Array = _make(false)
	var b = pr[0]
	var l: Array = b.lines_for()
	check(l.size() >= 1 and Cast.entry("ba").lines_day.has(l[0].text), "a day line from cast.json (%s)" % str(l))
	check(l[0].who == "ba", "spoken by ba")
	pr[1].free()


func test_evening_with_a_bedtime_story_waiting_invites_the_child() -> void:
	var pr: Array = _make(true)
	var b = pr[0]
	_bedtime_pending(b)
	check(b.bedtime_waiting(), "a bedtime step is waiting at night")
	var l: Array = b.lines_for()
	check(str(l[0].text).begins_with("Lại đây bà kể chuyện này"), "Bà calls the child over (%s)" % str(l[0].text))
	pr[1].free()


func test_no_invitation_by_day_or_without_a_bedtime_step() -> void:
	var pr: Array = _make(false)
	var b = pr[0]
	_bedtime_pending(b)
	check(not b.bedtime_waiting(), "by day nothing waits")
	pr[1].clock.night = true
	_bedtime_pending(b, false)
	check(not b.bedtime_waiting(), "a quest step is not a bedtime")
	b.step_override = {}
	check(not b.bedtime_waiting(), "no story")
	check(not str(b.lines_for()[0].text).begins_with("Lại đây"), "a night without a story: a goodnight line")
	check(Cast.entry("ba").lines_night.has(b.lines_for()[0].text), "from cast.json")
	pr[1].free()


func test_prompt_and_talk_near_her() -> void:
	var pr: Array = _make(false)
	var b = pr[0]
	var g = pr[1]
	var s: Vector3 = b.position_now()
	g.player.position = s + Vector3(1.4, 0, 0)
	check(b.prompt().contains("Bà"), "the prompt names her (%s)" % b.prompt())
	g.player.position = s + Vector3(30, 0, 0)
	check(b.prompt() == "", "no prompt far away")
	check(not b.interact(), "E far away does nothing")
	g.player.position = s + Vector3(1.4, 0, 0)
	check(b.interact(), "E near her talks")
	check(b.dialogue != null and b.dialogue.is_playing(), "the dialogue box is up")
	check(g.quest_tracker.events.has({"type": "talk", "target": "ba"}), "the quest tracker hears it (%s)" % str(g.quest_tracker.events))
	check(pr[1].home.slept_count == 0, "a day chat does not put anyone to bed")
	b.dialogue.skip()
	g.free()


func test_the_invitation_hands_over_to_the_bedtime_path() -> void:
	var pr: Array = _make(true)
	var b = pr[0]
	var g = pr[1]
	_bedtime_pending(b)
	g.player.position = b.position_now() + Vector3(1.2, 0, 0)
	check(b.prompt().contains("kể chuyện"), "at night with a story the prompt says so (%s)" % b.prompt())
	check(b.interact(), "E talks")
	check(g.home.slept_count == 0, "the child is not in bed until the words are read")
	b.dialogue.skip()
	for i in 8:
		await Engine.get_main_loop().process_frame # the dialogue hands the child back first
	check(g.home.slept_count == 1, "then the child goes to sleep through Home.sleep(): the one bedtime path")
	g.free()


func test_a_night_without_a_story_does_not_send_the_child_to_bed() -> void:
	var pr: Array = _make(true)
	var b = pr[0]
	var g = pr[1]
	b.step_override = {}
	g.player.position = b.position_now() + Vector3(1.2, 0, 0)
	check(b.interact(), "E talks")
	b.dialogue.skip()
	check(g.home.slept_count == 0, "no bedtime step: she just says good night")
	g.free()


func test_her_body_builds_as_an_old_soft_woman() -> void:
	# the outfit from cast.json goes through RealismCharacters like any adult's
	var body := Node3D.new()
	var leg := Node3D.new()
	leg.name = "T_Leg_L"
	leg.position.y = 0.4
	body.add_child(leg)
	var torso := Node3D.new()
	body.add_child(torso)
	var arm := Node3D.new()
	arm.name = "T_Arm_L"
	torso.add_child(arm)
	var rc = RC.new(_FakeRealism.new())
	var o := Cast.outfit("ba")
	o["npc"] = "" # the Quaternius old-woman pipeline (the game gives Bà the Meshy grandma)
	var info: Dictionary = rc.build(body, false, 5, o)
	check(not info.is_empty(), "Bà builds")
	if not info.is_empty():
		check(not bool(info.child), "she is a grown-up")
		var sk: Skeleton3D = info.skeleton
		var lean: float = (sk.get_bone_global_rest(sk.find_bone("Head")).origin.z - sk.get_bone_global_rest(sk.find_bone("pelvis")).origin.z) * float(info.scale)
		check(lean > 0.05, "her back is bent (%.3f)" % lean)
	body.free()


class _FakeRealism:
	extends RefCounted
	var albedo_layers = null
	var pack_layers = null

	func _adjust(c: Color, _s: float, _v: float) -> Color:
		return c
