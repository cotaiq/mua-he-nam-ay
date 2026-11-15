extends "res://tests/TestCase.gd"
# W1.11: album_see / album_tem_sync through the real LocalService — the first
# sight writes once and toasts once, the second is silent, invented ids are
# refused, and the stamps are derived from state only (AC-06.5, AC-07.4,
# AC-07.5, D-ALB-3).

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const AlbumActions = preload("res://game/core/actions/AlbumActions.gd")


func _svc():
	var s = LocalService.new().setup(CoreState.new(), null)
	s.today = func() -> int: return 812
	AlbumActions.register(s)
	return s


func _toasts(events: Array) -> int:
	var n := 0
	for e in events:
		if str(e.get("type", "")) == "toast":
			n += 1
	return n


func test_first_see_writes_day_and_place() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("album_see", {"kind": "ca", "id": "ca_ro", "place": "ao làng"})
	check(r.ok and bool(r.get("is_new", false)), "first catch is new")
	check(int(r.completion.seen) == 1 and int(r.completion.total) == 40, "completion 1/40 (%s)" % str(r.completion))
	var rec: Dictionary = s.state.get_at("profile/album/ca/ca_ro", {})
	check(int(rec.get("day", -1)) == 812 and str(rec.get("place", "")) == "ao làng", "record {day, place} (%s)" % str(rec))
	check(_toasts(r.events) == 1 and str(r.events[1].text) == "Đã ghi vào bộ sưu tập: Cá rô đồng", "one toast with the name")


func test_second_see_is_silent() -> void:
	var s = _svc()
	s.request_now("album_see", {"kind": "ca", "id": "ca_ro"})
	var r: Dictionary = s.request_now("album_see", {"kind": "ca", "id": "ca_ro", "place": "kênh"})
	check(r.ok and not bool(r.get("is_new", true)), "second sight is not new")
	check(r.events.is_empty(), "no events the second time")
	var rec: Dictionary = s.state.get_at("profile/album/ca/ca_ro", {})
	check(int(rec.get("day", -1)) == 812, "the day does not move")


func test_bad_kind_and_id_change_nothing() -> void:
	var s = _svc()
	for kind in ["tem", "xyz", "", 5]:
		var r: Dictionary = s.request_now("album_see", {"kind": kind, "id": "ca_ro"})
		check(not r.ok and r.error == "bad_kind", "kind %s refused (%s)" % [str(kind), r.error])
	for id in ["khong_co", "nanh_soi", "ca/x", "", 3]:
		var r: Dictionary = s.request_now("album_see", {"kind": "ca", "id": id})
		check(not r.ok and r.error == "bad_id", "id %s refused (%s)" % [str(id), r.error])
	# a stamp is never a see target, even a real one
	check(s.request_now("album_see", {"kind": "tem", "id": "tem_khai_so"}).error == "bad_kind", "tem is not a hook group")
	check(s.state.get_at("profile/album", null) == null, "nothing written on refusals")


func test_groups_write_their_own_tab() -> void:
	var s = _svc()
	for pair in [["ca", "ca_loc"], ["hoa", "linh_chi"], ["con_trung", "dom_dom"], ["vat_pham_hang", "da_mau"]]:
		var r: Dictionary = s.request_now("album_see", {"kind": pair[0], "id": pair[1], "place": "đây"})
		check(r.ok and bool(r.get("is_new", false)), "%s/%s noted" % [pair[0], pair[1]])
		check(s.state.get_at("profile/album/%s/%s" % [pair[0], pair[1]], null) is Dictionary, "written under its own tab")
	check(int(_completion_seen(s)) == 4, "4 met")


func test_missing_place_is_empty_not_missing() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("album_see", {"kind": "hoa", "id": "lan_rung"})
	check(r.ok, "no place is fine")
	check(str(s.state.get_at("profile/album/hoa/lan_rung", {}).get("place", "x")) == "", "place defaults to empty")


func test_tem_sync_grants_khai_so_first() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("album_tem_sync", {})
	check(r.ok, "sync ok")
	check((r.granted as Array).size() == 1 and str(r.granted[0]) == "tem_khai_so", "only tem_khai_so (%s)" % str(r.granted))
	check(s.state.get_at("profile/album/tem/tem_khai_so", null) is Dictionary, "stamp written")
	check(_toasts(r.events) == 1, "one toast")
	check(int(s.state.get_at("profile/album/tem/tem_khai_so", {}).get("day", -1)) == 812, "the stamp's day is today")


func test_tem_sync_derives_from_album_state() -> void:
	var s = _svc()
	s.request_now("album_see", {"kind": "ca", "id": "ca_ro"})
	s.request_now("album_see", {"kind": "hoa", "id": "lan_rung"})
	s.request_now("album_see", {"kind": "hoa", "id": "bi_ngo"})
	s.request_now("album_see", {"kind": "vat_pham_hang", "id": "da_mau"})
	var r: Dictionary = s.request_now("album_tem_sync", {})
	check((r.granted as Array).size() == 5, "khai_so + 4 derived stamps (%s)" % str(r.granted))
	for tem in ["tem_khai_so", "tem_ca_dau", "tem_hoa_dau", "tem_vuon_dau", "tem_hom_dau"]:
		check((r.granted as Array).has(tem), "%s granted" % tem)


func test_tem_sync_reads_story_done() -> void:
	var s = _svc()
	s.state.set_at("story/cay_gao", {"step": 3, "done": true})
	var r: Dictionary = s.request_now("album_tem_sync", {})
	check((r.granted as Array).has("tem_truyen_cay_gao"), "the story stamp is derived")
	check(not (r.granted as Array).has("tem_truyen_dinh_thu"), "an unfinished story grants nothing")
	s.state.set_at("story/dinh_thu", {"step": 2, "done": false})
	s.state.set_at("story/soi_dau_dan", {"step": 4, "done": true})
	r = s.request_now("album_tem_sync", {})
	check((r.granted as Array).has("tem_truyen_soi") and not (r.granted as Array).has("tem_truyen_dinh_thu"), "done == false is not done")


func test_tem_sync_is_idempotent() -> void:
	var s = _svc()
	s.request_now("album_see", {"kind": "ca", "id": "ca_tre"})
	var first: Dictionary = s.request_now("album_tem_sync", {})
	check((first.granted as Array).size() == 2, "first sync grants (%s)" % str(first.granted))
	var again: Dictionary = s.request_now("album_tem_sync", {})
	check((again.granted as Array).is_empty() and again.events.is_empty(), "second sync is a no-op (%s)" % str(again.granted))


func test_forged_sync_params_are_ignored() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("album_tem_sync", {"granted": ["tem_truyen_soi"], "done": true})
	check(r.ok, "sync ignores params")
	check(not (s.state.get_at("profile/album/tem/tem_truyen_soi", null) is Dictionary), "a stamp nobody earned is not written")


# The completion over the state's own album value — through AlbumRules, the
# same call the handler makes (this test file does not count as a state path
# sinner: tests are not game/**).
func _completion_seen(s) -> int:
	var rules = load("res://game/core/AlbumRules.gd")
	return int(rules.completion(s.state.get_at("profile/album", {}))["seen"])
