extends "res://tests/TestCase.gd"
# Plan 3, Task Q4: the Sổ tay (JournalPanel) and the one-line pinned-quest HUD
# with its compass (QuestHud). `game` is a small fake with a real LocalService
# and QuestActions, no scene tree needed.

const JournalPanel = preload("res://game/quest/JournalPanel.gd")
const QuestHud = preload("res://game/quest/QuestHud.gd")
const QuestTracker = preload("res://game/quest/QuestTracker.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")


class FakeCombat:
	extends Node
	signal enemy_killed(enemy)


class FakeJobs:
	extends RefCounted
	func quest_lines() -> Array[String]:
		return ["·  Dắt trâu về chuồng (Bác Tư)   tìm trâu", "✓  Mang thư (Mẹ)   xong"]


class FakeSummits:
	extends RefCounted
	func quest_lines() -> Array[String]:
		return ["·  Đỉnh núi   2/5"]


class FakeGame:
	extends Node
	var inventory
	var player: Node3D
	var camera: Node3D
	var combat
	var core = CoreState.new()
	var service
	var quest_tracker
	var village_jobs = null
	var summits = null
	var overview := false
	var dragging := true
	var audio = null
	var level := 1


func _make() -> FakeGame:
	var g := FakeGame.new()
	g.inventory = Inventory.new()
	g.inventory.coins = 0
	g.player = Node3D.new()
	g.camera = Node3D.new() # looks down -Z
	g.combat = FakeCombat.new()
	g.service = LocalService.new().setup(g.core, g.inventory)
	g.service.today = func() -> int: return 10
	g.service.level = func() -> int: return g.level
	g.service.set_meta("include_test", true)
	QuestActions.register(g.service)
	g.quest_tracker = QuestTracker.new().setup(g)
	g.quest_tracker.place_override = {"cho": Vector3(100.0, 0.0, 50.0), "me": Vector3(0.0, 0.0, 16.0)}
	return g


func _free(g: FakeGame, extra: Array = []) -> void:
	for n in extra:
		if is_instance_valid(n):
			n.free()
	for n in [g.player, g.camera, g.combat, g.quest_tracker]:
		if is_instance_valid(n):
			n.free()
	g.free()


func _texts(node: Node) -> Array[String]:
	var out: Array[String] = []
	for l in node.find_children("*", "Label", true, false):
		out.append((l as Label).text)
	return out


func _has_text(node: Node, needle: String) -> bool:
	for t in _texts(node):
		if t.contains(needle):
			return true
	return false


func _count_text(node: Node, needle: String) -> int:
	var n := 0
	for t in _texts(node):
		if t.contains(needle):
			n += 1
	return n


func _buttons(node: Node, text: String) -> Array:
	var out: Array = []
	for b in node.find_children("*", "Button", true, false):
		if (b as Button).text == text:
			out.append(b)
	return out


# ------------------------------------------------------------------ entries

func test_entries_split_active_and_done() -> void:
	var g := _make()
	g.core.set_at("quests/t_a", {"s": "active", "step": 1, "n": 0, "day": 10})
	g.core.set_at("quests/t_b", {"s": "done", "step": 1, "n": 2, "day": 9})
	var e: Dictionary = JournalPanel.entries(g.quest_tracker.defs(), g.core.get_at("quests", {}), 10, "t_a", g.inventory.count)
	check(e.active.size() == 1 and e.active[0].id == "t_a", "t_a is in Đang làm")
	check(e.done.size() == 1 and e.done[0].id == "t_b", "t_b is in Đã xong")
	var marks: Array = e.active[0].steps.map(func(s): return s.mark)
	check(marks == ["done", "now", "todo"], "steps: done / current / to do (%s)" % str(marks))
	check(e.active[0].pinned and not e.done[0].pinned, "the pinned flag follows the id")
	check(e.active[0].giver == "truong_thon", "giver id kept")
	_free(g)


func test_entries_hide_expired_daily_and_show_progress() -> void:
	var g := _make()
	g.core.set_at("quests/t_daily", {"s": "active", "step": 0, "n": 0, "day": 9})
	g.core.set_at("quests/t_b", {"s": "active", "step": 0, "n": 1, "day": 10})
	var e: Dictionary = JournalPanel.entries(g.quest_tracker.defs(), g.core.get_at("quests", {}), 10, "", g.inventory.count)
	check(e.active.size() == 1 and e.active[0].id == "t_b", "yesterday's unfinished board job has expired")
	check(e.active[0].steps[0].progress == "1/2", "subdue progress n/N (%s)" % e.active[0].steps[0].progress)
	g.core.set_at("quests/t_a", {"s": "active", "step": 1, "n": 0, "day": 10})
	g.inventory.add("xoai", 2)
	e = JournalPanel.entries(g.quest_tracker.defs(), g.core.get_at("quests", {}), 10, "", g.inventory.count)
	var ta: Dictionary = e.active.filter(func(x): return x.id == "t_a")[0]
	check(ta.steps[1].progress == "2/3", "collect progress from the bag (%s)" % ta.steps[1].progress)
	_free(g)


# ------------------------------------------------------------------ panel

func test_panel_lists_state_and_switches_tabs() -> void:
	var g := _make()
	g.core.set_at("quests/t_a", {"s": "active", "step": 1, "n": 0, "day": 10})
	g.core.set_at("quests/t_b", {"s": "done", "step": 1, "n": 2, "day": 9})
	var p = JournalPanel.new()
	p.open(g)
	check(p.tab == 0, "opens on Đang làm")
	check(_has_text(p, "Thử A"), "the active quest is listed")
	check(not _has_text(p, "Thử B"), "the finished one is not on this tab")
	check(_has_text(p, "Trưởng thôn"), "the giver's name shows")
	check(_has_text(p, "Hái 3 xoài"), "the current step text shows")
	check(_has_text(p, "Nói với Mẹ"), "finished steps stay listed")
	p.show_tab(1)
	check(_has_text(p, "Thử B") and not _has_text(p, "Thử A"), "Đã xong lists the finished quest only")
	p.show_tab(2)
	check(p.tab == 2, "third tab is the collection")
	p.free()
	_free(g)


func test_active_tab_empty_message() -> void:
	var g := _make()
	var p = JournalPanel.new()
	p.open(g)
	check(_has_text(p, "Chưa có nhiệm vụ nào"), "an empty list says so")
	p.free()
	_free(g)


func test_step_marks_and_bold() -> void:
	var g := _make()
	g.core.set_at("quests/t_a", {"s": "active", "step": 1, "n": 0, "day": 10})
	var p = JournalPanel.new()
	p.open(g)
	var done_l: Label = null
	var now_l: Label = null
	for l in p.find_children("*", "Label", true, false):
		if (l as Label).text.contains("Nói với Mẹ"):
			done_l = l
		if (l as Label).text.contains("Hái 3 xoài"):
			now_l = l
	check(done_l != null and done_l.text.begins_with("✓"), "a finished step has a check mark")
	check(now_l != null and now_l.has_meta("current"), "the current step is marked as current (bold)")
	check(done_l != null and not done_l.has_meta("current"), "a finished step is not current")
	p.free()
	_free(g)


func test_pin_button_pins_and_unpins() -> void:
	var g := _make()
	g.core.set_at("quests/t_a", {"s": "active", "step": 0, "n": 0, "day": 10})
	var p = JournalPanel.new()
	p.open(g)
	check(_buttons(p, "Ghim").size() == 1, "one Ghim button for the one active quest")
	await p.pin("t_a")
	check(str(g.core.get_at("profile/flags/pinned_quest", "")) == "t_a", "quest_pin wrote the flag")
	check(_buttons(p, "Bỏ ghim").size() == 1 and _buttons(p, "Ghim").is_empty(), "the button now offers Bỏ ghim")
	await p.pin("t_a")
	check(str(g.core.get_at("profile/flags/pinned_quest", "x")) == "", "pinning again unpins")
	p.free()
	_free(g)


func test_legacy_sections_stay_readable() -> void:
	var g := _make()
	g.village_jobs = FakeJobs.new()
	g.summits = FakeSummits.new()
	var p = JournalPanel.new()
	p.open(g)
	# the notice board's jobs are quests now (Q6): no separate read-only section
	check(not _has_text(p, "Việc làng hôm nay"), "no village jobs section")
	check(not _has_text(p, "Dắt trâu về chuồng"), "the old job lines are not listed")
	check(_has_text(p, "Đỉnh núi"), "summits section")
	check(_has_text(p, "2/5"), "the summit count shows")
	check(_count_text(p, "Đỉnh núi") == 1, "the summits row does not repeat its heading (%d)" % _count_text(p, "Đỉnh núi"))
	p.free()
	_free(g)


func test_collection_lists_materials() -> void:
	var g := _make()
	g.core.set_at("profile/materials/tre", 2)
	g.core.set_at("profile/materials/go", 0)
	var p = JournalPanel.new()
	p.open(g)
	var rows: Array = p.collection_rows()
	check(rows.size() == 1 and rows[0].id == "tre" and rows[0].n == 2, "only owned materials (%s)" % str(rows))
	p.show_tab(2)
	check(_has_text(p, "Tre") and _has_text(p, "2"), "the collection tab names the material and the count")
	check(_album_button(p) != null, "the collection tab ends with a real 'Mở Album' button")
	p.free()
	_free(g)


func test_close_emits_and_unpauses() -> void:
	var g := _make()
	var p = JournalPanel.new()
	p.open(g)
	var got := [false]
	p.closed.connect(func(): got[0] = true)
	p.close()
	check(got[0], "closed signal")
	check(not p.is_open(), "is_open false after close")
	p.free()
	_free(g)


class FakeHud:
	extends RefCounted
	var opens := 0
	func _caps(_value: String, _font_size: int, _colour: Color, _spacing: int = 2) -> Label:
		return Label.new()
	func open_album() -> void:
		opens += 1


func _album_button(p: Node) -> Button:
	for b in p.find_children("*", "Button", true, false):
		if (b as Button).text == "Mở Album":
			return b
	return null


func test_open_album_button_closes_journal_and_hands_over() -> void:
	var g := _make()
	var hud := FakeHud.new()
	var p = JournalPanel.new()
	p.open(g, hud)
	p.show_tab(2)
	var btn := _album_button(p)
	check(btn != null, "the collection tab has a real 'Mở Album' button")
	if btn != null:
		btn.pressed.emit()
		check(not p.is_open(), "the button closes the journal first (no two panels stacked)")
		check(hud.opens == 1, "the button then calls hud.open_album()")
	p.free()
	_free(g)


# ------------------------------------------------------------------ QuestHud

func test_hud_line_follows_pinned_quest() -> void:
	var g := _make()
	var h = QuestHud.new().setup(g, null)
	h.settle = 0.0
	h.refresh()
	check(h.line_text() == "" and not h.line_visible(), "no quest: nothing shown")
	await g.service.request("quest_accept", {"id": "t_a"})
	h.refresh()
	check(h.line_text() == "Thử A — Nói với Mẹ", "first active quest by default (%s)" % h.line_text())
	await g.service.request("quest_accept", {"id": "t_daily"})
	h.refresh()
	check(h.line_text().begins_with("Thử A"), "without a pin the first stays")
	await g.service.request("quest_pin", {"id": "t_daily"})
	h.refresh()
	check(h.line_text() == "Thử bảng tin — Ra chợ", "the pinned one shows (%s)" % h.line_text())
	await g.service.request("quest_abandon", {"id": "t_daily"})
	h.refresh()
	check(h.line_text().begins_with("Thử A"), "a pin on a dropped quest falls back to the first active")
	h.free()
	_free(g)


func test_hud_updated_signal_and_baseline() -> void:
	var g := _make()
	await g.service.request("quest_accept", {"id": "t_a"})
	var h = QuestHud.new().setup(g, null)
	h.settle = 0.0
	var count := [0]
	h.updated.connect(func(): count[0] += 1)
	h.refresh()
	check(count[0] == 0, "the first look is the baseline, not news")
	h.refresh()
	check(count[0] == 0, "nothing changed")
	await g.service.request("quest_event", {"type": "talk", "target": "me"})
	h.refresh()
	check(count[0] == 1, "a step done lights the dot")
	await g.service.request("quest_pin", {"id": "t_a"})
	h.refresh()
	check(count[0] == 1, "pinning is not news")
	h.free()
	_free(g)


func test_hud_settles_before_reporting() -> void:
	var g := _make()
	var h = QuestHud.new().setup(g, null)
	var count := [0]
	h.updated.connect(func(): count[0] += 1)
	await g.service.request("quest_accept", {"id": "t_a"})
	h.tick(0.3)
	check(count[0] == 0, "a load in the first moments is not news")
	h.tick(1.5)
	await g.service.request("quest_event", {"type": "talk", "target": "me"})
	h.tick(0.6)
	check(count[0] == 1, "later changes are")
	h.free()
	_free(g)


func test_bearing_math() -> void:
	var fwd := Vector3(0.0, 0.0, -1.0)
	var from := Vector3.ZERO
	check(absf(QuestHud.bearing(fwd, from, Vector3(0.0, 0.0, -10.0))) < 0.001, "straight ahead is 0")
	check(absf(QuestHud.bearing(fwd, from, Vector3(10.0, 0.0, 0.0)) - PI * 0.5) < 0.001, "to the right is +90 deg")
	check(absf(QuestHud.bearing(fwd, from, Vector3(-10.0, 0.0, 0.0)) + PI * 0.5) < 0.001, "to the left is -90 deg")
	check(absf(absf(QuestHud.bearing(fwd, from, Vector3(0.0, 0.0, 10.0))) - PI) < 0.001, "behind is 180 deg")


func test_coarse_offset_is_seeded_and_bounded() -> void:
	var lim := deg_to_rad(25.0) + 0.0001
	var seen := {}
	for id in ["t_a", "t_b", "kiem_lam", "thu_y", "buu_dien", "x1", "x2"]:
		var o: float = QuestHud.coarse_offset(id)
		check(absf(o) <= lim, "%s within 25 deg (%f)" % [id, o])
		check(o == QuestHud.coarse_offset(id), "%s is stable" % id)
		seen[snappedf(o, 0.001)] = true
	check(seen.size() >= 4, "different quests lean differently (%d distinct)" % seen.size())


func test_compass_exact_and_coarse() -> void:
	var g := _make()
	g.player.position = Vector3(0.0, 0.0, 66.0)
	await g.service.request("quest_accept", {"id": "t_daily"}) # exact marker, go_to cho (100, 50)
	var h = QuestHud.new().setup(g, null)
	h.settle = 0.0
	h.refresh()
	var c: Dictionary = h.compass_state()
	check(c.shown and c.mode == "exact", "exact marker: compass shown (%s)" % str(c))
	# camera looks down -Z, the market is at +x and -z of the player: to the right, ahead
	var want := QuestHud.bearing(Vector3(0.0, 0.0, -1.0), g.player.position, Vector3(100.0, 0.0, 50.0))
	check(absf(c.angle - want) < 0.001, "exact: points right at it (%f vs %f)" % [c.angle, want])
	check(absf(c.dist - Vector2(100.0, -16.0).length()) < 0.01, "exact: true distance")
	await g.service.request("quest_abandon", {"id": "t_daily"})
	g.core.set_at("quests/t_b", {"s": "active", "step": 0, "n": 0, "day": 10})
	h.refresh()
	check(not h.compass_state().shown, "a subdue step has no place: no compass")
	h.free()
	_free(g)


# A destination pinned on the map (MapPanel._tap -> set_waypoint) takes the
# compass over from the quest until the child arrives or the pin is cleared.
func test_waypoint_overrides_and_arrives() -> void:
	var g := _make()
	g.player.position = Vector3(0.0, 0.0, 66.0)
	await g.service.request("quest_accept", {"id": "t_daily"}) # exact marker at (100, 50)
	var h = QuestHud.new().setup(g, null)
	h.settle = 0.0
	h.refresh()
	check(h.compass_state().shown and not bool(h.compass_state().get("waypoint", false)), "no pin: the quest has the compass")
	h.set_waypoint(Vector3(50.0, 0.0, 66.0), "Bến xe")
	var c: Dictionary = h.compass_state()
	check(c.shown and bool(c.get("waypoint", false)) and c.mode == "exact", "the pin takes the compass over (%s)" % str(c))
	var want := QuestHud.bearing(Vector3(0.0, 0.0, -1.0), g.player.position, Vector3(50.0, 0.0, 66.0))
	check(absf(c.angle - want) < 0.001, "the compass points at the pin (%f vs %f)" % [c.angle, want])
	check(h.compass.title == "Bến xe", "the compass names the pin")
	h.set_waypoint(Vector3(-30.0, 0.0, 66.0), "Đồng")
	check(Vector2(h.waypoint.pos.x, h.waypoint.pos.z) == Vector2(-30.0, 66.0), "tapping again moves the pin")
	g.player.position = Vector3(-30.0, 0.0, 60.0) # 6 m away: inside WAYPOINT_ARRIVE
	h.refresh()
	check(not h.has_waypoint(), "arriving clears the pin")
	check(h.compass_state().shown and not bool(h.compass_state().get("waypoint", false)), "the quest gets the compass back")
	h.set_waypoint(Vector3(0.0, 0.0, 0.0), "X")
	h.clear_waypoint()
	check(not h.has_waypoint(), "tapping the pin clears it without arriving")
	h.free()
	_free(g)


func test_compass_coarse_is_offset_and_far_near() -> void:
	var here := Vector3(0.0, 0.0, 16.0)
	var ahead := Vector3(0.0, 0.0, -1.0)
	var c := QuestHud.compass_for({"pos": Vector3(0.0, 0.0, -300.0), "marker": "coarse", "id": "t_b"}, here, ahead)
	check(c.shown and c.mode == "coarse", "coarse mode")
	check(absf(c.angle - QuestHud.coarse_offset("t_b")) < 0.001, "target dead ahead: the angle is just the seeded lean")
	check(not c.near, "316 m away is far")
	var n := QuestHud.compass_for({"pos": Vector3(0.0, 0.0, 0.0), "marker": "coarse", "id": "t_b"}, here, ahead)
	check(n.near, "16 m away is close")
	var e := QuestHud.compass_for({"pos": Vector3(0.0, 0.0, -10.0), "marker": "exact", "id": "t_b"}, here, ahead)
	check(absf(e.angle) < 0.001 and e.mode == "exact" and absf(e.dist - 26.0) < 0.01, "exact: straight at it, true distance")
	var none := QuestHud.compass_for({"pos": Vector3.INF, "marker": "exact", "id": "t_b"}, here, ahead)
	check(not none.shown, "unknown place: no compass")


func test_compass_words() -> void:
	const TreasureCompass = preload("res://game/mountain/TreasureCompass.gd")
	check(TreasureCompass.text_for("Rương báu", false, 120.0, false) == "Rương báu · khoảng 120 m", "treasure wording unchanged")
	check(TreasureCompass.text_for("Rương báu", false, 5.0, true) == "Rương báu ở quanh đây", "treasure near wording unchanged")
	check(TreasureCompass.text_for("", false, 26.0, false) == "khoảng 30 m", "no title: just the distance")
	check(TreasureCompass.text_for("", false, 5.0, true) == "Ở quanh đây", "no title, near")
	check(TreasureCompass.text_for("", true, 500.0, false) == "Còn xa", "coarse far")
	check(TreasureCompass.text_for("", true, 50.0, true) == "Gần rồi", "coarse near")
