extends "res://tests/TestCase.gd"
# Plan 3, Task Q5: ông trưởng thôn (game/quest/Elder.gd): the prompt and the
# night rule, the panel with its two parts (Hỏi ông, Ông nhờ việc), the async
# hint flow with a slow provider, hint_asked counting, and Givers stepping
# aside at his spot. `game` is a small fake with a real LocalService.

const Elder = preload("res://game/quest/Elder.gd")
const Givers = preload("res://game/quest/Givers.gd")
const HintProvider = preload("res://game/quest/HintProvider.gd")
const ScriptedHints = preload("res://game/quest/ScriptedHints.gd")
const QuestTracker = preload("res://game/quest/QuestTracker.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")


class FakeClock:
	extends RefCounted
	var night := false

	func is_night() -> bool:
		return night


class FakeGame:
	extends Node
	var clock = FakeClock.new()
	var inventory
	var player: Node3D
	var core = CoreState.new()
	var service
	var quest_tracker
	var givers
	var elder = null
	var level := 1
	var toasts: Array = []

	func _toast(msg: String, _priority := false) -> void:
		toasts.append(msg)


# A provider that waits until the test lets it answer.
class SlowHints:
	extends "res://game/quest/HintProvider.gd"
	signal release
	var asked_topics: Array = []

	func ask(topic: String, _state: Dictionary) -> String:
		asked_topics.append(topic)
		await release
		return "Câu trả lời chậm về " + topic


func _make(provider = null) -> Array:
	var g := FakeGame.new()
	g.inventory = Inventory.new()
	g.inventory.coins = 0
	g.player = Node3D.new()
	g.service = LocalService.new().setup(g.core, g.inventory)
	g.service.today = func() -> int: return 10
	g.service.level = func() -> int: return g.level
	g.service.set_meta("include_test", true)
	QuestActions.register(g.service)
	g.quest_tracker = QuestTracker.new().setup(g)
	g.givers = Givers.new().setup(g)
	var e = Elder.new().setup(g, provider)
	e.think_delay = 0.0
	g.elder = e
	g.add_child(g.givers)
	g.add_child(e)
	return [e, g]


func _near(e, g) -> void:
	g.player.position = e.spot()


func _speech(e) -> String:
	var l = e.panel.find_child("Speech", true, false) if e.panel != null and is_instance_valid(e.panel) else null
	return str(l.text) if l != null else ""


func _buttons(e, prefix: String) -> Array:
	var out: Array = []
	for b in e.panel.find_children("", "Button", true, false):
		if str(b.name).begins_with(prefix):
			out.append(b)
	return out


# ------------------------------------------------------------ the spot

func test_elder_sits_in_front_of_his_house() -> void:
	var m := _make()
	var e = m[0]
	var g = m[1]
	var door: Vector3 = e.door()
	var giver: Vector3 = g.givers.pos_of("truong_thon")
	check(door == giver, "his door is the truong_thon spot of givers.json")
	var d := Vector2(e.spot().x - door.x, e.spot().z - door.z).length()
	check(d > 1.0 and d < 4.0, "his stool is a few metres from the door (%.1f)" % d)
	g.free()


# ------------------------------------------------------------ prompt, night

func test_prompt_by_day_and_far_away() -> void:
	var m := _make()
	var e = m[0]
	var g = m[1]
	g.player.position = e.spot() + Vector3(30.0, 0.0, 0.0)
	check(e.prompt() == "" and not e.interact(), "far away: nothing")
	_near(e, g)
	check(e.prompt() == "E · Hỏi ông trưởng thôn", "near him: %s" % e.prompt())
	g.player.position = e.door() + Vector3(0.5, 0.0, 0.0)
	check(e.prompt() == "E · Hỏi ông trưởng thôn", "at his doorstep too: %s" % e.prompt())
	g.free()


func test_night_he_is_indoors() -> void:
	var m := _make()
	var e = m[0]
	var g = m[1]
	g.clock.night = true
	g.player.position = e.door() + Vector3(0.5, 0.0, 0.0)
	check(e.prompt() == "E · Gõ cửa", "night at the door: %s" % e.prompt())
	check(e.interact(), "E answers")
	check(g.toasts == ["Khuya rồi, mai cháu sang ông kể cho."], "his night line: %s" % str(g.toasts))
	check(e.panel == null, "no panel")
	check(g.quest_tracker._pending.has({"type": "talk", "target": "truong_thon"}), "C1: knocking at night still counts as the visit")
	g.free()


# C1: with the real-time clock the child may start in the evening; knocking at the
# elder's door and at the closed stations must still carry the intro through.
func test_night_knocks_carry_the_intro() -> void:
	var m := _make()
	var e = m[0]
	var g = m[1]
	var t = g.quest_tracker
	g.clock.night = true
	await g.service.request("quest_auto")
	check(str(g.core.get_at("quests/nm_1/s", "")) == "active", "nm_1 started")
	t.notify({"type": "talk", "target": "me"})
	await t.flush()
	g.player.position = e.door() + Vector3(0.5, 0.0, 0.0)
	check(e.interact(), "the knock is answered")
	await t.flush()
	check(str(g.core.get_at("quests/nm_1/s", "")) == "done", "nm_1 finishes at night")
	check(str(g.core.get_at("quests/nm_2/s", "")) == "active", "nm_2 follows")
	# nm_4: the police and the vet are closed, the knock still counts
	g.core.set_at("quests/nm_4", {"s": "active", "step": 0, "n": 0, "day": 10})
	var gv = g.givers
	g.player.position = gv.pos_of("cong_an")
	check(gv.interact(), "the closed post answers")
	await t.flush()
	check(str(g.core.get_at("quests/nm_4/step", 0)) == "1", "the police step passed at night: %s" % str(g.core.get_at("quests/nm_4/step", 0)))
	g.player.position = gv.pos_of("thu_y")
	check(gv.interact(), "the closed vet answers")
	await t.flush()
	check(str(g.core.get_at("quests/nm_4/s", "")) == "done", "nm_4 finishes at night")
	check(gv.panel == null or not is_instance_valid(gv.panel), "no offer panel at a closed station")
	g.free()


func test_panel_closes_at_nightfall_and_when_walking_away() -> void:
	var m := _make()
	var e = m[0]
	var g = m[1]
	_near(e, g)
	check(e.interact(), "open")
	g.player.position = e.spot() + Vector3(3.0, 0.0, 0.0)
	e.check_panel()
	check(e._panel_open(), "3 m away: still open")
	g.player.position = e.spot() + Vector3(9.0, 0.0, 0.0)
	e.check_panel()
	check(not e._panel_open(), "9 m away: closed")
	_near(e, g)
	e.interact()
	check(e._panel_open(), "open again")
	g.clock.night = true
	e.check_panel()
	check(not e._panel_open(), "closed when night falls")
	g.free()


# ------------------------------------------------------------ the panel

func test_interact_opens_the_panel_and_talks_once() -> void:
	var m := _make()
	var e = m[0]
	var g = m[1]
	_near(e, g)
	check(e.interact(), "interact answers true at once")
	check(g.quest_tracker._pending.has({"type": "talk", "target": "truong_thon"}), "talk event queued")
	check(e._panel_open(), "panel open")
	var n := 0
	for ev in g.quest_tracker._pending:
		if ev == {"type": "talk", "target": "truong_thon"}:
			n += 1
	check(n == 1, "one talk event")
	check(e.interact() and g.quest_tracker._pending.size() == n, "E again while talking: no second talk event")
	check(e.panel.find_child("Portrait", true, false) != null, "the portrait circle")
	var name_found := false
	for l in e.panel.find_children("", "Label", true, false):
		if str(l.text) == "Ông trưởng thôn":
			name_found = true
	check(name_found, "his name is on the panel")
	check(_buttons(e, "Topic_").size() == e.hints.topics().size(), "a button per topic")
	check(_buttons(e, "Topic_").size() >= 5, "at least the five topics")
	check(_buttons(e, "Accept_").size() == 1, "and his one quest on offer (t_a): %d" % _buttons(e, "Accept_").size())
	check(str(e.panel.find_child("Close", true, false).name) == "Close", "a close button")
	check(_speech(e) == Elder.GREETING, "he greets first: %s" % _speech(e))
	g.free()


func test_asking_a_topic_shows_a_hint_and_counts_it() -> void:
	var m := _make()
	var e = m[0]
	var g = m[1]
	_near(e, g)
	e.interact()
	await e.ask_topic("xe_dap")
	var state := {"flags": {"asked_xe_dap": 0}, "quests": {}, "level": 1}
	var first := _speech(e)
	check(first in ScriptedHints.tier_lines("xe_dap", state), "the answer is a line of the first tier: %s" % first)
	check(int(g.core.get_at("profile/flags/asked_xe_dap", 0)) == 1, "counted")
	await e.ask_topic("xe_dap")
	check(int(g.core.get_at("profile/flags/asked_xe_dap", 0)) == 2, "counted twice")
	await e.ask_topic("xe_dap")
	var third := _speech(e)
	check(third in ScriptedHints.tier_lines("xe_dap", {"flags": {"asked_xe_dap": 2}}), "the 3rd ask reads from the clearer tier: %s" % third)
	check(not (third in ScriptedHints.tier_lines("xe_dap", state)), "which is another set of lines")
	check(int(g.core.get_at("profile/flags/asked_xe_dap", 0)) == 3, "counted three times")
	g.free()


func test_hint_state_carries_flags_quests_level() -> void:
	var m := _make()
	var e = m[0]
	var g = m[1]
	g.level = 4
	g.core.set_at("profile/flags/cave2_camp", true)
	await g.service.request("quest_accept", {"id": "t_a"})
	var st: Dictionary = e.hint_state()
	check(int(st.level) == 4, "level")
	check(st.flags.get("cave2_camp", false) == true, "flags")
	check(str(st.quests.get("t_a", {}).get("s", "")) == "active", "quests")
	check(not st.has("bike_hint"), "no bike, no bike_hint")
	g.free()


func test_thinking_text_then_answer_from_a_slow_provider() -> void:
	var slow := SlowHints.new()
	var m := _make(slow)
	var e = m[0]
	var g = m[1]
	_near(e, g)
	e.interact()
	e.ask_topic("hang_bi_mat") # fire and forget, like the panel button
	check(_speech(e) == Elder.THINKING, "he is thinking while the provider works: %s" % _speech(e))
	check(int(g.core.get_at("profile/flags/asked_hang_bi_mat", 0)) == 0, "not counted before the answer")
	slow.release.emit()
	check(_speech(e) == "Câu trả lời chậm về hang_bi_mat", "the answer replaces it: %s" % _speech(e))
	check(int(g.core.get_at("profile/flags/asked_hang_bi_mat", 0)) == 1, "counted after it")
	g.free()


func test_late_answer_is_dropped() -> void:
	var slow := SlowHints.new()
	var m := _make(slow)
	var e = m[0]
	var g = m[1]
	_near(e, g)
	e.interact()
	e.ask_topic("xe_dap")
	e.close_panel()
	slow.release.emit()
	check(int(g.core.get_at("profile/flags/asked_xe_dap", 0)) == 0, "closed panel: nothing counted")
	# a second question while the first is on its way: only the second shows
	e.interact()
	e.ask_topic("xe_dap")
	e.ask_topic("hang_bi_mat")
	slow.release.emit()
	check(int(g.core.get_at("profile/flags/asked_hang_bi_mat", 0)) == 1, "the newer question is answered")
	check(int(g.core.get_at("profile/flags/asked_xe_dap", 0)) == 0, "the older answer is dropped")
	check(_speech(e) == "Câu trả lời chậm về hang_bi_mat", "and only that one shows: %s" % _speech(e))
	g.free()


func test_empty_answer_gets_a_line() -> void:
	var m := _make(HintProvider.new()) # the base knows nothing
	var e = m[0]
	var g = m[1]
	_near(e, g)
	e.interact()
	await e.ask_topic("xe_dap")
	check(_speech(e) == Elder.NO_ANSWER, "a silent provider: %s" % _speech(e))
	g.free()


func test_topic_button_and_number_key_ask() -> void:
	var m := _make()
	var e = m[0]
	var g = m[1]
	_near(e, g)
	e.interact()
	var b = e.panel.find_child("Topic_choi_the_nao", true, false)
	check(b != null, "a button for choi_the_nao")
	b.pressed.emit()
	check(int(g.core.get_at("profile/flags/asked_choi_the_nao", 0)) == 1, "the button asked it")
	e.choose(0) # the first topic by number key
	check(int(g.core.get_at("profile/flags/asked_tim_nhiem_vu", 0)) == 1, "key 1 asks the first topic")
	g.free()


# ------------------------------------------------------------ his quests

func test_accept_his_quest() -> void:
	var m := _make()
	var e = m[0]
	var g = m[1]
	_near(e, g)
	e.interact()
	await e.accept("t_a")
	check(str(g.core.get_at("quests/t_a/s", "")) == "active", "t_a accepted through quest_accept")
	check(e._panel_open(), "the panel stays open")
	check(_buttons(e, "Accept_").is_empty(), "nothing left to accept")
	check(_speech(e) == Elder.THANKS, "he answers the acceptance: %s" % _speech(e))
	g.free()


func test_accept_refusal_uses_the_giver_texts() -> void:
	var m := _make()
	var e = m[0]
	var g = m[1]
	_near(e, g)
	e.interact()
	await e.accept("t_b") # locked behind t_a
	check(g.toasts == [Givers.accept_error_text("locked")], "the same locked text as the other givers: %s" % str(g.toasts))
	g.free()


# ------------------------------------------------------------ Givers steps aside

func test_givers_skip_his_spot_once_he_exists() -> void:
	var m := _make()
	var e = m[0]
	var g = m[1]
	g.player.position = g.givers.pos_of("truong_thon")
	check(g.givers.prompt() == "" and not g.givers.interact(), "Givers leaves the truong_thon spot to the elder")
	check(g.givers.panel == null or not is_instance_valid(g.givers.panel), "no Givers panel")
	# the other givers still answer
	g.player.position = g.givers.pos_of("bang_tin")
	check(g.givers.prompt() == "E · Xem bảng tin", "the board still answers")
	# without an elder the old behaviour returns
	g.elder = null
	g.player.position = g.givers.pos_of("truong_thon")
	check(g.givers.prompt().begins_with("E · "), "no elder: Givers serves the spot again")
	g.free()
