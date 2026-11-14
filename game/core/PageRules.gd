extends RefCounted
# game/core/PageRules.gd: technique pages, one place for "a page arrives" (pure;
# no class_name, preload it). The cave chests (ChestActions) and the village
# legends (StoryActions) both hand out pages from assets/data/pages.json, and a
# page that completes a technique must unlock it whatever gave it: the unlock is
# decided here, from the pages held and the unlocks held, never from where the
# page came from. Surplus pages (after the technique is unlocked) are harmless:
# they only get a toast and never fire the unlock again.

const Events = preload("res://game/core/Events.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const Items = preload("res://game/life/shops/Items.gd")


static func page_def(gid: String) -> Dictionary:
	var d = DataStore.table("pages").get("pages", {}).get(gid, {})
	return d if d is Dictionary else {}


# What a completed technique gives: the unlock, its toast and, for a weapon
# ("weapon_<item id>" with an Items entry), the item itself in the bag (a full
# bag sends it to the mailbox). It happens once: see unlocked_now.
static func unlock_events(unlock_id: String, pname: String) -> Array:
	var learnt := Events.toast("Lĩnh hội %s!" % pname)
	learnt["big"] = true # a priority toast: the toasts that follow in the same batch wait their turn
	var out: Array = [Events.unlock(unlock_id), learnt]
	if unlock_id.begins_with("weapon_"):
		var item := unlock_id.substr(7)
		if Items.has(item):
			out.append(Events.grant("item", item, 1, "technique"))
	return out


static func _has_unlock(svc, uid: String) -> bool:
	var u = svc.state.get_at("profile/unlocks", [])
	return u is Array and u.has(uid)


# The toast for n pages of page id, and the technique's unlock events when the
# pages held reach the need line and the technique is not unlocked yet (it is
# also right for pages that piled up before the fix). `tally` carries the pages
# held so far in this batch (page id -> count) plus "u:<unlock>" -> true for an
# unlock already emitted in this batch, so a roll and a fixed grant of the same
# page cannot unlock twice. Only the toast/unlock events: the caller grants the
# pages themselves.
static func page_toasts(svc, gid: String, n: int, tally: Dictionary) -> Array:
	var out: Array = []
	var page := page_def(gid)
	var pname := str(page.get("name", gid))
	var need := int(page.get("need", 1))
	var before := int(tally.get(gid, int(svc.state.get_at("profile/pages/" + gid, 0))))
	var after := before + n
	tally[gid] = after
	var what := "một trang" if n == 1 else "%d trang" % n
	var uid := str(page.get("unlock", ""))
	if before >= need and (uid == "" or _has_unlock(svc, uid) or tally.has("u:" + uid)):
		out.append(Events.toast("Nhặt thêm %s %s (đã đủ %d, để dành)" % [what, pname, need]))
		return out
	out.append(Events.toast("Nhặt được %s %s (%d/%d)" % [what, pname, mini(after, need), need]))
	if after >= need and uid != "" and not _has_unlock(svc, uid) and not tally.has("u:" + uid):
		tally["u:" + uid] = true
		out.append_array(unlock_events(uid, pname))
	return out


# A page reward: the grant plus its toast/unlock events, for any source that is
# not a chest (a story). Same tally rules as page_toasts.
static func grant_page(svc, gid: String, n: int, source: String, tally: Dictionary) -> Array:
	var out: Array = [Events.grant("page", gid, n, source)]
	out.append_array(page_toasts(svc, gid, n, tally))
	return out


# The repair: every technique whose pages held reach its need but whose unlock is
# missing (a save made before story pages unlocked, or any other lost unlock).
# Nothing when nothing is missing, so it is safe to ask at every new_day.
static func repair_events(svc) -> Array:
	var out: Array = []
	var pages = DataStore.table("pages").get("pages", {})
	if not (pages is Dictionary):
		return out
	for gid in pages:
		var page: Dictionary = pages[gid]
		var uid := str(page.get("unlock", ""))
		if uid == "" or _has_unlock(svc, uid):
			continue
		if int(svc.state.get_at("profile/pages/" + str(gid), 0)) >= int(page.get("need", 1)):
			out.append_array(unlock_events(uid, str(page.get("name", gid))))
	return out
