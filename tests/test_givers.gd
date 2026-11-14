extends "res://tests/TestCase.gd"
# Plan 3, Task Q3: the places in the village that give quests
# (assets/data/givers.json, game/quest/Givers.gd). The data is checked here (not
# in DataStore); the offer panel runs against a small fake game with a real
# LocalService, QuestActions and QuestTracker.

const Givers = preload("res://game/quest/Givers.gd")
const QuestTracker = preload("res://game/quest/QuestTracker.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const QuestRules = preload("res://game/core/QuestRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")

const IDS := ["bang_tin", "truong_thon", "cong_an", "thu_y", "kiem_lam", "buu_dien", "nha_van_hoa", "me"]
const KINDS := ["board", "person", "station", "place"]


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
	var level := 1
	var toasts: Array = []

	func _toast(msg: String, _priority := false) -> void:
		toasts.append(msg)


func _list() -> Array:
	var t := DataStore.table("givers")
	var l = t.get("givers", [])
	return l if l is Array else []


func _make() -> Array:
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
	var gv = Givers.new().setup(g)
	return [gv, g]


# ------------------------------------------------------------ the data

func test_givers_json_shape() -> void:
	var t := DataStore.table("givers")
	check(int(t.get("version", 0)) == 1, "version 1")
	var list := _list()
	check(list.size() >= IDS.size(), "at least the 8 givers")
	var seen := {}
	for e in list:
		check(e is Dictionary, "entry is an object")
		if not (e is Dictionary):
			continue
		var id := str(e.get("id", ""))
		check(id != "", "id present")
		check(not seen.has(id), "id %s unique" % id)
		seen[id] = true
		check(str(e.get("kind", "")) in KINDS, "%s: kind %s valid" % [id, str(e.get("kind", ""))])
		check(str(e.get("name", "")) != "", "%s: has a name" % id)
		var p = e.get("pos")
		check(p is Array and p.size() == 3, "%s: pos is [x, y, z]" % id)
		if p is Array and p.size() == 3:
			for c in p:
				check(typeof(c) == TYPE_FLOAT or typeof(c) == TYPE_INT, "%s: pos numbers" % id)
		check(e.has("yaw") and (typeof(e.yaw) == TYPE_FLOAT or typeof(e.yaw) == TYPE_INT), "%s: yaw number" % id)
		var sign = e.get("sign", null)
		check(sign == null or (sign is String and sign != ""), "%s: sign is null or text" % id)
		var npc = e.get("npc", null)
		check(npc == null or npc is Dictionary, "%s: npc is null or object" % id)
		if e.get("npc", null) is Dictionary:
			check(str(e.get("kind", "")) in ["station", "person"], "%s: an npc stands at a station or is a person" % id)
			if str(e.get("kind", "")) == "station":
				check(e.get("sign", null) != null, "%s: a station with staff has a sign" % id)
		if id != "me":
			check(str(e.get("greet", "")) != "", "%s: has a greeting" % id)
	for id in IDS:
		check(seen.has(id), "giver %s declared" % id)


func test_sign_texts_and_kinds() -> void:
	var by := {}
	for e in _list():
		by[str(e.get("id", ""))] = e
	check(str(by.get("bang_tin", {}).get("kind", "")) == "board", "bang_tin is the board")
	check(str(by.get("me", {}).get("kind", "")) == "person", "me is a person")
	check(by.get("me", {}).get("sign", null) == null and by.get("me", {}).get("npc", null) == null, "me builds nothing")
	var texts := {"truong_thon": "NHÀ TRƯỞNG THÔN", "cong_an": "ĐỒN CÔNG AN", "thu_y": "TRẠM THÚ Y",
		"kiem_lam": "TRẠM KIỂM LÂM", "buu_dien": "BƯU ĐIỆN", "nha_van_hoa": "NHÀ VĂN HÓA"}
	for id in texts:
		check(str(by.get(id, {}).get("sign", "")) == texts[id], "%s sign text" % id)
	for id in ["cong_an", "thu_y", "kiem_lam", "buu_dien"]:
		check(by.get(id, {}).get("npc", null) is Dictionary, "%s has staff at the door" % id)


func test_every_quest_giver_is_declared() -> void:
	var known := {}
	for e in _list():
		known[str(e.get("id", ""))] = true
	for name in DataStore.names():
		if not name.begins_with("quests/"):
			continue
		var t := DataStore.table(name)
		if bool(t.get("test_only", false)):
			continue
		for d in t.get("quests", []):
			var gid := str(d.get("giver", ""))
			check(known.has(gid), "quest %s: giver %s is in givers.json" % [str(d.get("id", "?")), gid])


func test_place_pos_reads_giver_positions() -> void:
	var m := _make()
	var tr = m[1].quest_tracker
	for e in _list():
		var id := str(e.get("id", ""))
		var p: Vector3 = tr.place_pos(id)
		check(is_finite(p.x) and is_finite(p.z), "%s has a place on the map" % id)
		var q: Array = e.get("pos", [0, 0, 0])
		if q.size() == 3:
			check(absf(p.x - float(q[0])) < 0.01 and absf(p.z - float(q[2])) < 0.01, "%s place is its pos" % id)
	check(is_finite(tr.place_pos("cho").x), "cho is a named place")


# ------------------------------------------------------------ the tracker cache

func test_tracker_defs_are_cached() -> void:
	var m := _make()
	var tr = m[1].quest_tracker
	var a: Dictionary = tr.defs()
	check(a.has("t_a"), "the fixture is in the defs (include_test)")
	check(is_same(a, tr.defs()), "the second call gives the same cached dictionary")
	tr.refresh_defs()
	var b: Dictionary = tr.defs()
	check(not is_same(a, b) and b.has("t_a"), "refresh_defs loads them again")
	var g = m[1]
	g.core.set_at("quests/t_a", {"s": "active", "step": 0, "n": 0, "day": 10})
	check(tr.active_steps().size() == 1 and tr.active_steps()[0].id == "t_a", "active_steps still lists the quest")


# ------------------------------------------------------------ pure helpers

func test_sheet_count() -> void:
	check(Givers.sheet_count(0, 0, 3) == 0, "nothing on offer: bare board")
	check(Givers.sheet_count(2, 0, 3) == 2, "two on offer, two sheets")
	check(Givers.sheet_count(5, 0, 3) == 3, "at most three sheets")
	check(Givers.sheet_count(5, 2, 3) == 1, "one job left today")
	check(Givers.sheet_count(5, 3, 3) == 0, "the cap is used up")
	check(Givers.sheet_count(1, 9, 3) == 0, "over the cap never goes negative")


# ------------------------------------------------------------ offers, prompt, panel

func test_offers_follow_the_rules() -> void:
	var m := _make()
	var gv = m[0]
	var g = m[1]
	check(Array(gv.offers_for("truong_thon")) == ["t_a"], "t_b is locked behind t_a")
	check(Array(gv.offers_for("bang_tin")) == ["t_daily"], "the board offers the daily")
	check(gv.offers_for("cong_an").is_empty(), "the police post has nothing")
	await g.service.request("quest_accept", {"id": "t_a"})
	check(gv.offers_for("truong_thon").is_empty(), "t_a is active, nothing left to offer")


func test_prompt_needs_the_player_near() -> void:
	var m := _make()
	var gv = m[0]
	var g = m[1]
	var e: Dictionary = gv.entry("bang_tin")
	var p: Vector3 = gv.pos_of("bang_tin")
	g.player.position = p + Vector3(20.0, 0.0, 0.0)
	check(gv.prompt() == "", "far from everything: no prompt")
	check(not gv.interact(), "far away: E does nothing")
	g.player.position = p + Vector3(1.0, 0.0, 0.0)
	check(gv.prompt() == "E · Xem bảng tin", "at the board: %s" % gv.prompt())
	var q: Vector3 = gv.pos_of("thu_y")
	g.player.position = q
	check(gv.prompt().begins_with("E · "), "at the vet station a prompt shows: %s" % gv.prompt())
	check(str(e.get("id", "")) == "bang_tin", "entry() gives the entry")


func test_interact_sends_talk_and_opens_panel() -> void:
	var m := _make()
	var gv = m[0]
	var g = m[1]
	g.add_child(gv)
	g.player.position = gv.pos_of("truong_thon")
	check(gv.interact(), "interact answers true at once")
	check(g.quest_tracker._pending.has({"type": "talk", "target": "truong_thon"}), "talk event queued")
	check(gv.panel != null and is_instance_valid(gv.panel), "the panel is open")
	check(gv.panel_id == "truong_thon", "for the elder")
	var buttons: Array = gv.panel.find_children("", "Button", true, false)
	# one Nhận button (t_a) and the close button
	var accept_buttons := 0
	for b in buttons:
		if str(b.name).begins_with("Accept_"):
			accept_buttons += 1
	check(accept_buttons == 1, "one offer, one Nhận button (%d)" % accept_buttons)
	g.free()


func test_panel_without_offers_shows_the_greeting() -> void:
	var m := _make()
	var gv = m[0]
	var g = m[1]
	g.add_child(gv)
	g.player.position = gv.pos_of("cong_an")
	check(gv.interact(), "interact")
	check(gv.panel != null and is_instance_valid(gv.panel), "the panel still opens")
	var greet := str(gv.entry("cong_an").get("greet", ""))
	var found := false
	for l in gv.panel.find_children("", "Label", true, false):
		if str(l.text) == greet:
			found = true
	check(found, "the giver's greeting is shown")
	for b in gv.panel.find_children("", "Button", true, false):
		check(not str(b.name).begins_with("Accept_"), "no Nhận button")
	g.free()


func test_accept_from_panel_starts_the_quest() -> void:
	var m := _make()
	var gv = m[0]
	var g = m[1]
	g.add_child(gv)
	g.player.position = gv.pos_of("truong_thon")
	gv.interact()
	await gv.accept("t_a")
	check(str(g.core.get_at("quests/t_a/s", "")) == "active", "t_a accepted through quest_accept")
	check(gv.panel != null and is_instance_valid(gv.panel) and gv.panel_id == "truong_thon", "the panel is still open")
	var left := 0
	for b in gv.panel.find_children("", "Button", true, false):
		if str(b.name) == "Accept_t_a":
			left += 1
	check(left == 0, "t_a can no longer be accepted: no Nhận button for it (%d)" % left)
	g.free()


func test_panel_closes_when_the_player_walks_away() -> void:
	var m := _make()
	var gv = m[0]
	var g = m[1]
	g.add_child(gv)
	var p: Vector3 = gv.pos_of("truong_thon")
	g.player.position = p
	gv.interact()
	check(gv.panel != null, "open")
	g.player.position = p + Vector3(3.0, 0.0, 0.0)
	gv.check_panel()
	check(gv.panel != null and is_instance_valid(gv.panel), "3 m away it stays open")
	g.player.position = p + Vector3(6.0, 0.0, 0.0)
	gv.check_panel()
	check(gv.panel == null or not is_instance_valid(gv.panel) or gv.panel.is_queued_for_deletion(), "6 m away it closes")
	g.free()


func test_me_is_not_an_interactable_of_its_own() -> void:
	var m := _make()
	var gv = m[0]
	var g = m[1]
	g.player.position = gv.pos_of("me")
	check(gv.prompt() == "" and not gv.interact(), "Mẹ is handled by Home, not by the givers")


func test_closed_station_at_night() -> void:
	var m := _make()
	var gv = m[0]
	var g = m[1]
	g.add_child(gv)
	g.clock.night = true
	g.player.position = gv.pos_of("thu_y")
	check(gv.prompt() == "E · Đọc biển", "night at the vet station: %s" % gv.prompt())
	check(gv.interact(), "E answers")
	check(g.toasts.size() == 1 and "đóng cửa" in str(g.toasts[0]), "a closed-door toast: %s" % str(g.toasts))
	check("Trạm thú y" in str(g.toasts[0]) and "5:30" in str(g.toasts[0]) and "18:30" in str(g.toasts[0]), "names the station and the hours: %s" % str(g.toasts))
	check(gv.panel == null or not is_instance_valid(gv.panel), "no panel")
	check(g.quest_tracker._pending.has({"type": "talk", "target": "thu_y"}), "C1: the knock still counts as a visit")
	# a person without a sign says "gone home", never "<null> đóng cửa"
	g.toasts.clear()
	g.player.position = gv.pos_of("cho_tp")
	check(gv.prompt() == "E · Nói chuyện", "night at the market seller: %s" % gv.prompt())
	check(gv.interact() and g.toasts.size() == 1, "she answers with a toast")
	check(not ("null" in str(g.toasts[0])) and "Cô bán hàng" in str(g.toasts[0]) and "đã về" in str(g.toasts[0]), "no <null>: %s" % str(g.toasts))
	# a place without staff and the board stay open at night
	g.player.position = gv.pos_of("truong_thon")
	check(gv.prompt() != "E · Đọc biển" and gv.prompt() != "", "the elder's house still answers")
	g.player.position = gv.pos_of("bang_tin")
	check(gv.prompt() == "E · Xem bảng tin", "the board still answers")
	# by day the same station talks
	g.clock.night = false
	g.player.position = gv.pos_of("thu_y")
	check(gv.prompt().begins_with("E · Nói chuyện"), "day: %s" % gv.prompt())
	g.free()


func test_accept_error_messages() -> void:
	var seen := {}
	for err in ["board_full", "locked", "level", "active", "done", "no_quest", "something_new", ""]:
		var t: String = Givers.accept_error_text(err)
		check(t != "", "message for %s" % err)
		check(not seen.has(t) or err in ["something_new", ""], "%s has its own message" % err)
		seen[t] = true
	check(Givers.accept_error_text("locked") != Givers.accept_error_text("level"), "locked and level differ")
	check(Givers.accept_error_text("anything") == "Chưa nhận được việc này.", "generic fallback")


func test_accept_error_is_toasted() -> void:
	var m := _make()
	var gv = m[0]
	var g = m[1]
	g.add_child(gv)
	g.player.position = gv.pos_of("truong_thon")
	gv.interact()
	# t_b is locked (t_a not done): the service says no, the player is told
	await gv.accept("t_b")
	check(g.toasts.size() == 1 and g.toasts[0] == Givers.accept_error_text("locked"), "locked toast: %s" % str(g.toasts))
	g.toasts.clear()
	await gv.accept("t_a")
	check(g.toasts.is_empty(), "a good accept toasts nothing here (the service does)")
	await gv.accept("t_a")
	check(g.toasts.size() == 1 and g.toasts[0] == Givers.accept_error_text("active"), "active toast: %s" % str(g.toasts))
	g.core.set_at("quests/t_a", {"s": "done", "step": 3, "n": 0, "day": 10})
	g.toasts.clear()
	await gv.accept("t_a")
	check(g.toasts[0] == Givers.accept_error_text("done"), "done toast")
	g.toasts.clear()
	await gv.accept("t_b")
	check(g.toasts[0] == Givers.accept_error_text("level"), "level toast (level 1, needs 2): %s" % str(g.toasts))
	g.toasts.clear()
	await gv.accept("khong_co")
	check(g.toasts[0] == Givers.accept_error_text("no_quest"), "no_quest toast")
	g.free()


func test_giver_positions_are_cached() -> void:
	var m := _make()
	var gv = m[0]
	var a: Vector3 = gv.pos_of("cong_an")
	check(gv._pos_cache.has("cong_an"), "cached after the first call")
	check(gv.pos_of("cong_an") == a, "same value")
	check(gv.sign_ats.is_empty() and not gv.entry("cong_an").has("sign_at"), "sign positions stay off the data table")


class GroundGame:
	extends FakeGame

	func _ground_height(_x: float, _z: float, _ref := 0.0) -> float:
		return 0.5


func test_place_pos_snaps_to_the_ground() -> void:
	var g := GroundGame.new()
	g.inventory = Inventory.new()
	g.player = Node3D.new()
	g.service = LocalService.new().setup(g.core, g.inventory)
	var t = QuestTracker.new().setup(g)
	var p: Vector3 = t.place_pos("cong_an")
	check(absf(p.y - 0.5) < 0.001, "a giver marker stands on the ground (y %s)" % str(p.y))
	g.free()


# ------------------------------------------------------------ priority (I3)

class FakeThing:
	extends Node
	var text := ""
	var prio := 0
	var used := 0

	func priority() -> int:
		return prio

	func prompt() -> String:
		return text

	func interact() -> bool:
		used += 1
		return text != ""


class PlainThing:
	extends Node
	var text := ""
	var used := 0

	func prompt() -> String:
		return text

	func interact() -> bool:
		used += 1
		return true


# I3: a city vendor registered BEFORE the givers must not take E from a giver in reach.
func test_registration_order_does_not_decide_priority() -> void:
	var sr = preload("res://SceneRebuilder.gd").new()
	var city := PlainThing.new() # no priority(): 0, like CityLife
	city.text = "E · Mua bán ở sạp"
	var police := FakeThing.new()
	police.prio = 10
	var m := _make()
	var gv = m[0]
	var g = m[1]
	g.add_child(gv)
	var recall := FakeThing.new()
	recall.prio = 20
	var ticket := PlainThing.new()
	sr.register_interactable(city) # registered first, like _world_setup
	sr.register_interactable(ticket)
	sr.register_interactable(police)
	sr.register_interactable(gv)
	sr.register_interactable(recall)
	sr.register_interactable(gv) # twice: no duplicate
	check(sr.interactables == [recall, police, gv, city, ticket], "sorted by priority, equal ones keep registration order (%d)" % sr.interactables.size())
	# at the market seller: the walk of _prompt / _interact_run
	g.player.position = gv.pos_of("cho_tp") + Vector3(1.0, 0.0, 0.0)
	recall.text = ""
	police.text = ""
	var prompt := ""
	for o in sr.interactables:
		var t: String = o.prompt()
		if t != "":
			prompt = t
			break
	check(prompt.begins_with("E · Hỏi việc") or prompt.begins_with("E · Nói chuyện"), "the giver's prompt wins over the vendor: %s" % prompt)
	for o in sr.interactables:
		if o.interact():
			break
	check(city.used == 0, "E did not reach the vendor")
	check(g.quest_tracker._pending.has({"type": "talk", "target": "cho_tp"}), "E at cho_tp is a talk with the giver")
	# far from every giver the vendor answers again
	g.player.position = Vector3(300.0, 0.0, 300.0)
	prompt = ""
	for o in sr.interactables:
		var t2: String = o.prompt()
		if t2 != "":
			prompt = t2
			break
	check(prompt == "E · Mua bán ở sạp", "elsewhere: the vendor: %s" % prompt)
	for o in [city, ticket, police, recall]:
		o.free()
	sr.free()
	g.free()

