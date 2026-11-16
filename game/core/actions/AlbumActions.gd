extends RefCounted
# game/core/actions/AlbumActions.gd (W1.11): the collection album's two
# handlers. album_see {kind, id, place?} notes a first encounter in one of the
# four hook groups (kind == "tem" is refused: stamps are derived, D-ALB-3);
# album_tem_sync {} re-derives the eight milestone stamps from state the
# player already has (idempotent: called when the album opens and every new
# day). State: profile/album/<kind>/<id> = {day: int, place: String}; this is
# the only file that names that path (AC-07.3).

const Events = preload("res://game/core/Events.gd")
const AlbumRules = preload("res://game/core/AlbumRules.gd")

# The stamp -> story id pairs (§4.3): a story stamp is due when the story's
# own state says done. Never taken from params.
const TEM_STORIES := {
	"tem_truyen_cay_gao": "cay_gao",
	"tem_truyen_dinh_thu": "dinh_thu",
	"tem_truyen_soi": "soi_dau_dan",
}


static func register(service) -> void:
	service.register("album_see", _see)
	service.register("album_tem_sync", _tem_sync)


# The one door every hook calls (W1.13, spec §2.3): note a first encounter.
# Never throws — the album is a side feature and must not break fishing or
# chest opening. LocalService.request is synchronous today (R1); when a
# NetService lands, only this function has to change, not its 10 callers.
# W1.14: a first encounter is also a diary line (new_album, spec §3.2).
static func note(game, kind: String, id: String, place: String) -> void:
	if game == null:
		return
	var svc = game.get("service")
	if svc == null:
		return
	var r: Dictionary = svc.request("album_see", {"kind": kind, "id": id, "place": place})
	if bool(r.get("is_new", false)):
		svc.request("diary_note", {"key": "new_album", "args": {"n": 1, "first": id}})


static func _see(svc, p: Dictionary) -> Dictionary:
	var kind := str(p.get("kind", ""))
	if not (kind in AlbumRules.HOOK_TABS):
		return {"ok": false, "error": "bad_kind"}
	var id := str(p.get("id", ""))
	if not AlbumRules.has(kind, id):
		return {"ok": false, "error": "bad_id"}
	var path := "profile/album/%s/%s" % [kind, id]
	if svc.state.get_at(path, null) is Dictionary:
		return {"ok": true, "is_new": false, "completion": AlbumRules.completion(_album(svc))}
	var events: Array = [
		Events.put(path, {"day": svc.day(), "place": str(p.get("place", ""))}),
		Events.toast("Đã ghi vào bộ sưu tập: %s" % AlbumRules.name_of(id)),
	]
	var completion := AlbumRules.completion(_album(svc))
	completion["seen"] = int(completion["seen"]) + 1
	return {"ok": true, "is_new": true, "completion": completion, "events": events}


# The state's whole album value (this file's one read of the path prefix).
static func _album(svc):
	return svc.state.get_at("profile/album", {})


# R2-G4: whether the album item (any tab, its own) has been met — base_display
# asks before a shelf pick (AC-13.3: an unmet id is bad_album). The state path
# stays in this file (AC-07.3).
static func item_seen(svc, id: String) -> bool:
	var d := AlbumRules.item(id)
	if d.is_empty():
		return false
	return _seen(svc, str(d.get("tab", "")), id)


static func _seen(svc, kind: String, id: String) -> bool:
	return svc.state.get_at("profile/album/%s/%s" % [kind, id], null) is Dictionary


static func _any_seen(svc, kind: String) -> bool:
	var tab = svc.state.get_at("profile/album/%s" % kind, null)
	return tab is Dictionary and not (tab as Dictionary).is_empty()


# Whether a stamp is due, read only from state the handlers already wrote
# (album_see's records, the story progress). tem_khai_so is the one stamp
# every player gets the first time the album opens.
static func _tem_due(svc, tem_id: String) -> bool:
	if tem_id == "tem_khai_so":
		return true
	match tem_id:
		"tem_ca_dau":
			return _any_seen(svc, "ca")
		"tem_hoa_dau":
			return _seen(svc, "hoa", "linh_chi") or _seen(svc, "hoa", "lan_rung")
		"tem_vuon_dau":
			return _seen(svc, "hoa", "lua") or _seen(svc, "hoa", "rau_muong") \
				or _seen(svc, "hoa", "cai") or _seen(svc, "hoa", "bi_ngo")
		"tem_hom_dau":
			return _any_seen(svc, "vat_pham_hang")
	var story := str(TEM_STORIES.get(tem_id, ""))
	if story == "":
		return false
	return bool(svc.state.get_at("story/%s/done" % story, false)) == true


static func _already(svc, tem_id: String) -> bool:
	return svc.state.get_at("profile/album/tem/%s" % tem_id, null) is Dictionary


static func _tem_sync(svc, _p: Dictionary) -> Dictionary:
	var events: Array = []
	var granted: Array = []
	for tem_id in AlbumRules.STAMPS:
		if _already(svc, tem_id) or not _tem_due(svc, tem_id):
			continue
		granted.append(tem_id)
		events.append(Events.put("profile/album/tem/%s" % tem_id, {"day": svc.day(), "place": ""}))
		events.append(Events.toast("Tem mới: %s" % AlbumRules.name_of(tem_id)))
	return {"ok": true, "granted": granted, "events": events}
