extends "res://tests/TestCase.gd"
# W1.11: AlbumRules — the album data (40 items, 5 tabs, 17 events, 8 stamps),
# the A1-A9 data checks and the completion count. Pure rules: no scene, no
# service.

const DataStore = preload("res://game/core/DataStore.gd")
const AlbumRules = preload("res://game/core/AlbumRules.gd")
const Items = preload("res://game/life/shops/Items.gd")


func _known() -> Dictionary:
	var out := {}
	for id in Items.DATA:
		out[id] = true
	for id in DataStore.table("materials").get("items", {}):
		out[id] = true
	for id in DataStore.table("pages").get("pages", {}):
		out[id] = true
	var tables = DataStore.table("loot_tables").get("tables", {})
	for tid in tables:
		for tier in tables[tid].get("tiers", {}):
			for e in tables[tid].tiers[tier]:
				if str(e.get("kind", "")) in ["item", "material", "page"]:
					out[str(e.get("id", ""))] = true
	return out


func _problems(t: Dictionary) -> Array[String]:
	return AlbumRules.album_problems_in(t, _known())


func test_real_data_has_no_problems() -> void:
	DataStore.clear_cache()
	var p := _problems(DataStore.table("album"))
	check(p.is_empty(), "album.json clean (%s)" % str(p))


func test_five_tabs_eight_items_forty_total() -> void:
	var tabs: Array = DataStore.table("album").get("tabs", [])
	check(tabs.size() == 5, "5 tabs (%d)" % tabs.size())
	for kind in AlbumRules.TABS:
		check(AlbumRules.items_of_tab(kind).size() == 8, "tab %s has 8 items (%d)" % [kind, AlbumRules.items_of_tab(kind).size()])
	check(AlbumRules.items().size() == 40, "40 items (%d)" % AlbumRules.items().size())


func test_events_is_the_closed_17() -> void:
	check(AlbumRules.EVENTS.size() == 17, "17 events (%d)" % AlbumRules.EVENTS.size())
	for id in AlbumRules.items():
		var ev := str(AlbumRules.items()[id].get("unlock", {}).get("event", ""))
		check(AlbumRules.EVENTS.has(ev), "%s names event %s" % [id, ev])


func test_stamps_is_the_closed_8() -> void:
	check(AlbumRules.STAMPS.size() == 8, "8 stamps (%d)" % AlbumRules.STAMPS.size())
	for id in AlbumRules.items_of_tab("tem"):
		check(AlbumRules.STAMPS.has(id), "%s is a known stamp" % id)
	check(not AlbumRules.STAMPS.has("tem_mua_he"), "a season stamp is not a milestone")


func test_ids_exist_in_the_id_universe() -> void:
	# AC-06.4: every id of the possession tabs is an item, material, page or
	# loot id; the tem tab only holds the 8 stamps (D-ALB-2). con_trung is
	# sight-only (nothing to catch exists), so its ids are the album's own.
	var known := _known()
	for kind in AlbumRules.ITEM_TABS:
		for id in AlbumRules.items_of_tab(kind):
			check(known.has(id), "%s of tab %s exists in the game data" % [id, kind])


func test_has_and_lookup() -> void:
	check(AlbumRules.has("ca", "ca_ro"), "ca_ro is a ca item")
	check(not AlbumRules.has("ca", "linh_chi"), "linh_chi is not a ca item")
	check(not AlbumRules.has("ca", "nanh_soi"), "an item outside the album is not a ca item")
	check(AlbumRules.has("tem", "tem_khai_so"), "has() is data membership (the handler is what refuses kind tem)")
	check(not AlbumRules.has("ca", "khong_co"), "an invented id is not an item")
	check(AlbumRules.name_of("ca_ro") == "Cá rô đồng", "the album's own name")
	check(AlbumRules.name_of("khong_co") == "khong_co", "unknown id falls back to itself")


func test_ids_are_printed_order() -> void:
	var ca := AlbumRules.ids("ca")
	check(ca[0] == "ca_ro" and ca[7] == "ca_linh", "ca ids in order (%s)" % str(ca))
	var tem := AlbumRules.ids("tem")
	check(tem[0] == "tem_khai_so" and tem[7] == "tem_truyen_soi", "tem ids in order")


func test_completion_counts_seen_records() -> void:
	# AC-06.5: a met item counts once; a damaged album value never crashes.
	var album := {"ca": {"ca_ro": {"day": 1, "place": ""}}, "tem": {"tem_khai_so": {"day": 1, "place": ""}}}
	var c := AlbumRules.completion(album)
	check(int(c.seen) == 2 and int(c.total) == 40, "2 of 40 (%s)" % str(c))
	album["ca"]["ca_ro"] = {"day": 2, "place": "kênh"}
	c = AlbumRules.completion(album)
	check(int(c.seen) == 2, "meeting twice still counts once")


func test_completion_survives_broken_state() -> void:
	for bad in [null, "rác", [], 5, {}]:
		var c := AlbumRules.completion(bad)
		check(int(c.seen) == 0 and int(c.total) == 40, "no crash on %s" % str(bad))
	var broken := {"ca": "rác", "hoa": [1, 2], "tem": {"tem_khai_so": "rác"}}
	var c := AlbumRules.completion(broken)
	check(int(c.seen) == 0, "broken tabs count nothing")


func _one_item() -> Dictionary:
	return (DataStore.table("album").get("items", {}) as Dictionary).duplicate(true)


func test_a1_bad_tabs() -> void:
	var t := {"tabs": [{"id": "ca", "order": 1}], "items": {}}
	check(_problems(t).any(func(s): return s.begins_with("album: tabs must be")), "missing tabs flagged")
	var t2 := {"tabs": [{"id": "ca", "order": 1}, {"id": "hoa", "order": 1}, {"id": "con_trung", "order": 3}, {"id": "vat_pham_hang", "order": 4}, {"id": "tem", "order": 5}], "items": {}}
	check(_problems(t2).any(func(s): return s.begins_with("album: tabs must be")), "duplicate tab order flagged")


func test_a2_missing_field() -> void:
	var items := _one_item()
	items["ca_ro"].erase("desc")
	var t := {"tabs": DataStore.table("album").get("tabs", []), "items": items}
	check(_problems(t).any(func(s): return s == "album: ca_ro is missing desc"), "missing field flagged")


func test_a3_unknown_tab() -> void:
	var items := _one_item()
	items["ca_ro"]["tab"] = "khong_co"
	var t := {"tabs": DataStore.table("album").get("tabs", []), "items": items}
	check(_problems(t).any(func(s): return s == "album: ca_ro names an unknown tab"), "unknown tab flagged")


func test_a4_unknown_item_id() -> void:
	var items := _one_item()
	items["khong_co"] = items["ca_ro"].duplicate(true)
	items["khong_co"]["tab"] = "ca"
	var t := {"tabs": DataStore.table("album").get("tabs", []), "items": items}
	check(_problems(t).any(func(s): return s == "album: khong_co is not an item, material or loot id"), "unknown item id flagged")


func test_a5_bad_stamp() -> void:
	var items := _one_item()
	items["tem_mua_he"] = items["tem_khai_so"].duplicate(true)
	var t := {"tabs": DataStore.table("album").get("tabs", []), "items": items}
	check(_problems(t).any(func(s): return s == "album: tem_mua_he is not a known milestone stamp"), "a season stamp is refused on the tem tab")


func test_a6_unknown_event() -> void:
	var items := _one_item()
	items["ca_ro"]["unlock"] = {"event": "bit_mat", "detail": ""}
	var t := {"tabs": DataStore.table("album").get("tabs", []), "items": items}
	check(_problems(t).any(func(s): return s == "album: ca_ro names an unknown event"), "unknown event flagged")


func test_a7_too_few_items() -> void:
	var items := _one_item()
	for id in ["ca_linh", "ca_thia"]:
		items.erase(id)
	var t := {"tabs": DataStore.table("album").get("tabs", []), "items": items}
	check(_problems(t).any(func(s): return s == "album: tab ca has 6 items, need 8"), "6 items flagged")


func test_a8_reused_order() -> void:
	var items := _one_item()
	items["ca_linh"]["order"] = 70
	var t := {"tabs": DataStore.table("album").get("tabs", []), "items": items}
	check(_problems(t).any(func(s): return s == "album: ca_linh reuses order 70"), "reused order flagged")


func test_a9_no_hint() -> void:
	var items := _one_item()
	items["ca_ro"].erase("hint")
	var t := {"tabs": DataStore.table("album").get("tabs", []), "items": items}
	check(_problems(t).any(func(s): return s == "album: ca_ro has no hint"), "missing hint flagged")
	# the open-by-default stamp (album_open) is the one item allowed no hint
	check(str(items["tem_khai_so"].get("hint", "")) == "", "tem_khai_so ships without a hint")
