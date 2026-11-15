extends "res://tests/TestCase.gd"
# QA adversarial (W1.11→W1.14): the album under hostile input — stamp
# re-derivation called many times a day, the new-day pulse twice the same
# morning, album_see with strange / cross-tab / forged params, note()
# surviving null and half-broken games, and the panel on a missing or
# corrupt album.json (no crash, no locked name leaks).

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const AlbumActions = preload("res://game/core/actions/AlbumActions.gd")
const DiaryActions = preload("res://game/core/actions/DiaryActions.gd")
const AlbumRules = preload("res://game/core/AlbumRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const AlbumPanel = preload("res://game/ui/AlbumPanel.gd")


func _svc():
	var s = LocalService.new().setup(CoreState.new(), null)
	s.today = func() -> int: return 812
	AlbumActions.register(s)
	return s


func _tem(s) -> Dictionary:
	var v = s.state.get_at("profile/album/tem", null)
	return v if v is Dictionary else {}


# ---- stamps: re-derivation may be called as often as the day is long

func test_tem_sync_many_times_one_day_grants_once() -> void:
	var s = _svc()
	s.request_now("album_see", {"kind": "ca", "id": "ca_ro"})
	for i in 5:
		var r: Dictionary = s.request_now("album_tem_sync", {})
		check(r.ok, "sync %d is ok" % i)
	check(_tem(s).size() == 2, "exactly khai_so + ca_dau after five syncs (%d)" % _tem(s).size())
	check(int(s.state.get_at("profile/album/tem/tem_ca_dau", {}).get("day", -1)) == 812, "the stamp carries the first day")
	# the day passes: no re-grant, the recorded day never moves
	s.today = func() -> int: return 813
	var r2: Dictionary = s.request_now("album_tem_sync", {})
	check((r2.granted as Array).is_empty(), "the next day grants nothing new")
	check(int(s.state.get_at("profile/album/tem/tem_ca_dau", {}).get("day", -1)) == 812, "the stamp's day does not move")


class StubGame:
	extends RefCounted
	var service


# The real new-day pulse (WorldPulse._on_new_day): twice the same morning it
# must change nothing; a stamp newly due appears once; only the real next
# morning closes the diary line.
func test_new_day_pulse_twice_then_a_new_day() -> void:
	var g := StubGame.new()
	var s = LocalService.new().setup(CoreState.new(), null)
	s.today = func() -> int: return 812
	AlbumActions.register(s)
	DiaryActions.register(s)
	preload("res://game/core/actions/WorldActions.gd").register(s)
	preload("res://game/core/actions/QuestActions.gd").register(s)
	g.service = s
	var pulse = preload("res://game/world/WorldPulse.gd").new()
	pulse.game = g
	await pulse._on_new_day() # 6:00 of day 812: khai_so stamped, diary empty
	check(_tem(s).size() == 1, "the first morning stamps khai_so")
	AlbumActions.note(g, "ca", "ca_loc", "ao làng") # during day 812
	await pulse._on_new_day() # the same morning again
	check(_tem(s).size() == 2, "the same-morning pulse grants the newly due stamp once (%d)" % _tem(s).size())
	check(_history(s).is_empty(), "the same-morning pulse does not close today's buffer (%d)" % _history(s).size())
	await pulse._on_new_day() # and a third time, still the same morning
	check(_tem(s).size() == 2, "a third same-morning pulse grants nothing (%d)" % _tem(s).size())
	s.today = func() -> int: return 813
	await pulse._on_new_day() # the real next morning
	var lines := _history(s)
	check(lines.size() == 1 and int(lines[0].day) == 812, "yesterday's line is written once at the real 6:00 (%s)" % str(lines))
	check(int(s.state.get_at("profile/album/tem/tem_khai_so", {}).get("day", -1)) == 812, "the stamp keeps its first day")
	pulse.free()


func _history(s) -> Array:
	var v = s.state.get_at("profile/diary", [])
	return v if v is Array else []


# ---- album_see: strange params never write anything

func test_see_strange_params_change_nothing() -> void:
	var s = _svc()
	check(s.request_now("album_see", {"kind": "ca", "id": "linh_chi"}).error == "bad_id", "another tab's item is not a fish sighting")
	check(s.request_now("album_see", {"kind": "ca", "id": "hat_cai"}).error == "bad_id", "a non-album item id is refused")
	check(s.request_now("album_see", {}).error == "bad_kind", "no kind")
	check(s.request_now("album_see", {"kind": "ca"}).error == "bad_id", "no id")
	# forged fields folded into the params are ignored
	var r: Dictionary = s.request_now("album_see", {"kind": "ca", "id": "ca_ro", "place": "", "hacked": true, "is_new": true, "events": []})
	check(r.ok and bool(r.get("is_new", false)), "extra params are ignored, the handler decides")
	# a strange place is stored as-is, not a crash
	r = s.request_now("album_see", {"kind": "ca", "id": "ca_loc", "place": "№ång\u2028\n" + "y".repeat(300)})
	check(r.ok, "a strange long place is stored, not a crash")
	var rec: Dictionary = s.state.get_at("profile/album/ca/ca_loc", {})
	check(str(rec.get("place", "")).length() == 306, "the place is kept as-is (%d)" % str(rec.get("place", "")).length())
	# refusals wrote nothing
	s.request_now("album_see", {"kind": "ca", "id": "linh_chi"})
	var ca_tab: Dictionary = s.state.get_at("profile/album/ca", {})
	check(ca_tab.size() == 2, "only the two real sightings are on record (%d)" % ca_tab.size())


# ---- the one door: many sightings of the same thing count once

func test_see_and_note_many_times_count_once() -> void:
	var s = _svc()
	DiaryActions.register(s)
	var game := {"service": s}
	for i in 5:
		AlbumActions.note(game, "ca", "ca_ro", "ao làng")
	var rec: Dictionary = s.state.get_at("profile/album/ca/ca_ro", {})
	check(int(rec.get("day", -1)) == 812 and str(rec.get("place", "")) == "ao làng", "one record, first day and place")
	var buf: Dictionary = s.state.get_at("profile/diary_day", {})
	check(str(buf.get("key", "")) == "new_album" and int(buf.get("args", {}).get("n", 0)) == 1, "new_album counted once, not five times (%s)" % str(buf))
	for id in ["ca_loc", "ca_tre", "ca_chep", "ca_bong", "ca_linh"]:
		AlbumActions.note(game, "ca", id, "kênh")
	buf = s.state.get_at("profile/diary_day", {})
	check(int(buf.get("args", {}).get("n", 0)) == 6, "five more first sightings merge into n=6 (%d)" % int(buf.get("args", {}).get("n", 0)))
	check(int(AlbumRules.completion(s.state.get_at("profile/album", {}))["seen"]) == 6, "6 of 40 after six fish")
	# a later sighting never moves the first day
	s.today = func() -> int: return 900
	AlbumActions.note(game, "ca", "ca_ro", "kênh")
	check(int(s.state.get_at("profile/album/ca/ca_ro", {}).get("day", -1)) == 812, "the first day stands")


# ---- note() never throws, whatever it is handed

func test_note_survives_null_and_broken_games() -> void:
	AlbumActions.note(null, "ca", "ca_ro", "x")
	check(true, "a null game is ignored")
	AlbumActions.note({"service": null}, "ca", "ca_ro", "x")
	check(true, "a null service is ignored")
	var s2 = LocalService.new().setup(CoreState.new(), null) # no action registered at all
	s2.today = func() -> int: return 812
	AlbumActions.note({"service": s2}, "ca", "ca_ro", "x")
	check(s2.state.get_at("profile/album", null) == null, "a service without album_see is ignored in silence")
	var s3 = _svc() # album_see but no diary_note
	AlbumActions.note({"service": s3}, "ca", "ca_diec", "x")
	check(s3.state.get_at("profile/album/ca/ca_diec", null) is Dictionary, "the sighting still lands without a diary")
	# an unknown kind / id: silently refused, no diary line, no error surface
	var s4 = _svc()
	DiaryActions.register(s4)
	AlbumActions.note({"service": s4}, "event_la", "khong_co", "x")
	AlbumActions.note({"service": s4}, "ca", "khong_co", "x")
	check(s4.state.get_at("profile/album", null) == null, "strange kinds and ids write nothing")
	check(s4.state.get_at("profile/diary_day", null) == null, "and buffer no diary line")


# ---- the panel on a missing / corrupt album.json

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
	var today := 286
	var requests: Array = []
	func day() -> int:
		return today
	func request(_action: String, _params := {}) -> Dictionary:
		requests.append([_action, _params])
		return {"ok": true}


class FakeGame:
	extends Node3D
	var service: FakeService = FakeService.new()


func _cards(p) -> Array:
	var out: Array = []
	for c in p._body.find_children("*", "Button", true, false):
		if c.get_script() == AlbumPanel.EntryCard:
			out.append(c)
	return out


# A missing or unparsable album.json reads as {} through the DataStore door:
# the panel opens its paper error state, the rail is disabled, and nothing
# is invented. A parseable but wrongly-shaped table behaves the same.
func test_panel_on_a_missing_or_corrupt_album_table() -> void:
	var cached: bool = DataStore._cache.has("album")
	var old = DataStore._cache.get("album")
	DataStore._cache["album"] = {} # what a missing / unparsable album.json reads as
	var g := FakeGame.new()
	var p := AlbumPanel.new()
	p.open(g, null, {}) # empty inject -> the real load_album() path
	check(p._page_title.text == "Sổ lưu niệm", "the paper error state opens (title '%s')" % p._page_title.text)
	var sorry := false
	for l in p._body.find_children("*", "Label", true, false):
		if "Không mở được cuốn sổ" in str(l.text):
			sorry = true
	check(sorry, "the page says the album cannot be opened")
	check(p._rail_buttons.size() == 1 and p._rail_buttons[0].disabled, "the rail is disabled (%d buttons)" % p._rail_buttons.size())
	check(_cards(p).is_empty(), "no entry is invented")
	p.free()
	g.free()
	# a parseable but wrongly-shaped album.json: same paper state
	var g2 := FakeGame.new()
	var p2 := AlbumPanel.new()
	p2.open(g2, null, {"tabs": "junk", "items": [1, 2]})
	check(p2._page_title.text == "Sổ lưu niệm", "a junk-shaped table opens the error state too")
	check(_cards(p2).is_empty(), "no entry is invented from junk")
	p2.free()
	g2.free()
	if cached:
		DataStore._cache["album"] = old
	else:
		DataStore._cache.erase("album")


# A corrupt table that still parses: junk rows are dropped, and a locked
# entry's name never reaches a label, a tooltip or a caption.
func test_panel_hides_locked_names_on_a_corrupt_table() -> void:
	var table := {
		"tabs": [{"id": "ca", "name": "Cá", "order": 1, "columns": 4}],
		"items": {
			"ca_bi_mat": {"tab": "ca", "name": "TÊN BÍ MẬT QA", "desc": "d", "hint": "gợi ý QA", "order": 10, "tier": "thuong", "art": ""},
			"junk_row": "not a dictionary",
		},
	}
	var g := FakeGame.new()
	var p := AlbumPanel.new()
	p.open(g, null, table)
	var cards := _cards(p)
	check(cards.size() == 1, "the junk row is dropped, one card renders (%d)" % cards.size())
	var leaked := false
	for l in p.find_children("*", "Label", true, false):
		if "TÊN BÍ MẬT" in str(l.text):
			leaked = true
	for card in cards:
		if "TÊN BÍ MẬT" in str(card.tooltip_text) or "TÊN BÍ MẬT" in str(card.caption_text):
			leaked = true
	check(not leaked, "a corrupt table never leaks a locked name")
	check(str(cards[0].caption_text).begins_with("Chưa gặp"), "the unseen card says only 'not met yet' (%s)" % str(cards[0].caption_text))
	p.free()
	g.free()


# Junk seen / diary state in the save: the panel counts nothing and shows
# no lines, and the real album table still renders its five tabs.
func test_panel_survives_junk_seen_and_diary_state() -> void:
	var g := FakeGame.new()
	g.service.state.data = {"profile": {"album": "junk", "diary": "junk"}}
	var p := AlbumPanel.new()
	p.open(g, null, {}) # the real album.json through load_album()
	check(int(p._seen_count("ca")) == 0, "junk seen state counts nothing")
	check(p.diary.is_empty(), "junk diary state shows no lines")
	p.show_tab(4) # the tem tab renders over the junk state
	check(_cards(p).size() == 8, "the tem tab still renders its 8 stamps (%d)" % _cards(p).size())
	p.free()
	g.free()


func test_diary_rows_skip_junk_lines() -> void:
	var templates: Dictionary = DataStore.table("diary").get("events", {})
	var cfg: Dictionary = DataStore.table("seasons")
	var rows := AlbumPanel.diary_rows(
		["junk", 5, {"day": 812, "key": "harvested", "args": {"n": 2, "crop": "cai"}}, {"day": -3, "key": "x"}, {"day": 0}, {"junk": 1}],
		templates, cfg, func(id: String) -> String: return id)
	check(rows.size() == 1, "only the real line renders (%d)" % rows.size())
	if rows.size() == 1:
		check(int(rows[0].get("day", 0)) == 812 and str(rows[0].get("kind", "")) == "line", "it is the 812 line (%s)" % str(rows[0]))
