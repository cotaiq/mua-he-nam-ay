extends RefCounted
# game/core/AlbumRules.gd (W1.11): the collection album as rules — the data
# shape of assets/data/album.json, the 17 unlock events, the 8 milestone
# stamps, the data checks A1-A9 and the completion count. Pure: no scene nodes,
# no state writes (the only place that names the profile/album state path is
# game/core/actions/AlbumActions.gd).

const DataStore = preload("res://game/core/DataStore.gd")

# The five tabs (AC-06.2). The order is the tab order, not the items'.
const TABS := ["ca", "hoa", "con_trung", "vat_pham_hang", "tem"]
# The see action only ever notes these four groups; "tem" is derived state
# (the stamp sync), never written by a hook (D-ALB-3).
const HOOK_TABS := ["ca", "hoa", "con_trung", "vat_pham_hang"]
# The 17 unlock events album.json may name (R1-ALBUM-DIARY-SPEC §1.2).
const EVENTS := [
	"fishing_land", "herb_pick", "farm_harvest", "fruit_pick", "enemy_drop",
	"butterfly_sight", "butterfly_night", "firefly_sight", "bee_sight",
	"swarm_sight", "chest_open", "album_open", "story_done",
	"first_catch", "first_herb", "first_harvest", "first_chest",
]
# The 8 milestone stamps (§1.7): every tem tab id must be one of these.
const STAMPS := [
	"tem_khai_so", "tem_ca_dau", "tem_hoa_dau", "tem_vuon_dau", "tem_hom_dau",
	"tem_truyen_cay_gao", "tem_truyen_dinh_thu", "tem_truyen_soi",
]
# The tabs whose items are things the player can hold: their ids must exist
# in the game data (AC-06.4). con_trung is sight-only (§1.5: no catching
# exists in the repo) and tem is checked against STAMPS (D-ALB-2), so neither
# goes through the id universe.
const ITEM_TABS := ["ca", "hoa", "vat_pham_hang"]
# The seven fields every album item must carry, plus the tier list.
const REQUIRED := ["tab", "name", "desc", "source", "unlock", "order"]


static func table() -> Dictionary:
	return DataStore.table("album")


static func items() -> Dictionary:
	var it = table().get("items")
	return it if it is Dictionary else {}


static func item(id: String) -> Dictionary:
	var d = items().get(id)
	return d if d is Dictionary else {}


static func name_of(id: String) -> String:
	return str(item(id).get("name", id))


# True when `id` is an album item of group `kind`. The one membership check
# every sighting goes through (AC-07.5: no id a client made up).
static func has(kind: String, id: String) -> bool:
	var d := item(id)
	return not d.is_empty() and str(d.get("tab", "")) == kind


# The item ids of one tab, printed order (the "order" field, a multiple of 10).
static func ids(kind: String) -> Array[String]:
	var out: Array[String] = []
	var rows: Array = []
	for id in items():
		var d: Dictionary = items()[id]
		if str(d.get("tab", "")) == kind:
			rows.append([int(d.get("order", 0)), str(id)])
	rows.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
	for r in rows:
		out.append(str(r[1]))
	return out


# How many of the tab's items the player met: the state's own album value
# (whatever lives under profile/album — passed in, this file never names the
# path) is read defensively, so a damaged save counts nothing, never crashes
# (AC-06.5). A "seen" record is the Dictionary the see action put there.
static func seen_count(album_value, kind: String) -> int:
	if not (album_value is Dictionary):
		return 0
	var tab = album_value.get(kind)
	if not (tab is Dictionary):
		return 0
	var n := 0
	for id in tab:
		if tab[id] is Dictionary:
			n += 1
	return n


# {seen, total} over all five tabs (the "đã gặp / tổng" of AC-06.2, and the
# completion the see action reports). `album_value` is the state's profile/album.
static func completion(album_value) -> Dictionary:
	var seen := 0
	var total := 0
	for kind in TABS:
		seen += seen_count(album_value, kind)
		total += items_of_tab(kind).size()
	return {"seen": seen, "total": total}


static func items_of_tab(kind: String) -> Dictionary:
	var out := {}
	for id in items():
		if str(items()[id].get("tab", "")) == kind:
			out[id] = items()[id]
	return out


# A1-A9 of R1-ALBUM-DIARY-SPEC §1.9. `known_ids` is the id universe of the
# four item tabs: Items.DATA ∪ materials ∪ pages ∪ whatever the loot tables
# grant (AC-06.4, D-ALB-2: the tem tab checks against STAMPS instead).
static func album_problems_in(t: Dictionary, known_ids: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var tabs = t.get("tabs")
	if not (tabs is Array):
		out.append("album: tabs must be an array")
		tabs = []
	var tab_rows: Array = [] # [order, id]
	for row in tabs:
		if not (row is Dictionary):
			out.append("album: a tab is not an object")
			continue
		tab_rows.append([int(row.get("order", 0)), str(row.get("id", ""))])
	tab_rows.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
	var tab_ids: Array[String] = []
	var tab_orders: Array[int] = []
	for r in tab_rows:
		tab_orders.append(int(r[0]))
		tab_ids.append(str(r[1]))
	if tab_ids != TABS or tab_orders != [1, 2, 3, 4, 5]:
		out.append("album: tabs must be %s" % str(TABS))
	var per_tab := {} # tab -> {order -> id}
	for id in items_of(t):
		var d: Dictionary = items_of(t)[id]
		if id == "" or not id.is_valid_identifier():
			out.append("album: bad item id '%s'" % id)
			continue
		for field in REQUIRED:
			if str(d.get(field, "")) == "":
				out.append("album: %s is missing %s" % [id, field])
		if not (d.get("unlock") is Dictionary) or str(d.unlock.get("event", "")) == "":
			out.append("album: %s is missing unlock" % id)
		var tier := str(d.get("tier", ""))
		if not (tier in DataStore.TIERS):
			out.append("album: %s has an unknown tier '%s'" % [id, tier])
		var kind := str(d.get("tab", ""))
		if not tab_ids.has(kind):
			out.append("album: %s names an unknown tab" % id)
		if not per_tab.has(kind):
			per_tab[kind] = {}
		var order = d.get("order")
		if order is int or order is float:
			if per_tab[kind].has(int(order)):
				out.append("album: %s reuses order %d" % [id, int(order)])
			else:
				per_tab[kind][int(order)] = id
		if not EVENTS.has(str(d.get("unlock", {}).get("event", ""))):
			out.append("album: %s names an unknown event" % id)
		# A4 / A5: two id laws (D-ALB-2). The possession tabs check against the
		# game data's id universe; con_trung (sight-only, no catching exists)
		# is proven reachable by the hook tests instead.
		if kind == "tem":
			if not id.begins_with("tem_") or not STAMPS.has(id):
				out.append("album: %s is not a known milestone stamp" % id)
		elif ITEM_TABS.has(kind) and not known_ids.has(id):
			out.append("album: %s is not an item, material or loot id" % id)
		# A9: a hint for everything not open by default (the album_open stamp)
		if str(d.get("unlock", {}).get("event", "")) != "album_open" and str(d.get("hint", "")) == "":
			out.append("album: %s has no hint" % id)
	for kind in TABS:
		var n: int = (per_tab.get(kind) as Dictionary).size() if per_tab.has(kind) else 0
		if n < 8:
			out.append("album: tab %s has %d items, need 8" % [kind, n])
	return out


static func items_of(t: Dictionary) -> Dictionary:
	var it = t.get("items")
	return it if it is Dictionary else {}
