extends RefCounted
# game/core/actions/BaseActions.gd: building the base camp up its 5 levels
# (US-11, R2-G1), its workshop (US-12, R2-G2) and its display shelf (US-13,
# R2-G4). base_upgrade takes no
# params (AR2): the target level is always the saved level + 1 and the price
# is read from base.json through BaseRules, so nothing a client could forge
# (a "level" param, a price) is ever believed — E2's level:99 is refused and
# changes nothing. The handler checks affordability itself so the refusal can
# name what is missing; the service's atomic apply does the rest (a refusal
# writes nothing, AC-11.3). base_craft {id} asks CraftRules — the recipe
# table in crafts.json — and refuses bag_full before spending anything, so a
# craft never half-lands in the mailbox (AR2).
# State: profile/base = {level, built_day} and profile/crafts =
# {made: {recipe id: count}} (AR1), LocalService WRITABLE_EXACT paths.

const Events = preload("res://game/core/Events.gd")
const BaseRules = preload("res://game/core/BaseRules.gd")
const CraftRules = preload("res://game/core/CraftRules.gd")
const AlbumRules = preload("res://game/core/AlbumRules.gd")
const AlbumActions = preload("res://game/core/actions/AlbumActions.gd")
const Items = preload("res://game/life/shops/Items.gd")


static func register(service) -> void:
	service.register("base_upgrade", _upgrade)
	service.register("base_craft", _craft)
	service.register("base_display", _display)


# What the cost needs that the player lacks: "xu" and/or material ids, in the
# cost's own order (xu first). Empty when everything is payable.
static func missing_for(svc, cost: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if int(cost.get("xu", 0)) > 0 and not svc.can_afford("xu", "", int(cost.xu)):
		out.append("xu")
	var mats: Dictionary = cost.get("materials", {})
	for id in mats:
		if int(mats[id]) > 0 and not svc.can_afford("material", str(id), int(mats[id])):
			out.append(str(id))
	return out


static func _upgrade(svc, p: Dictionary) -> Dictionary:
	var next := BaseRules.level_of(svc.state.get_at(BaseRules.PATH, null)) + 1
	var cost := BaseRules.cost(next)
	if cost.is_empty():
		return {"ok": false, "error": "max_level"}
	# The command takes no params (AR2: base_upgrade {}). A "level" key is only
	# tolerated when it repeats the state's own next level; anything else —
	# E2's 99, a string, a half — is refused before anything is priced.
	var wanted = p.get("level", null)
	if wanted != null:
		if not (wanted is int or (wanted is float and wanted == floorf(wanted))) or int(wanted) != next:
			return {"ok": false, "error": "bad_level"}
	var missing := missing_for(svc, cost)
	if not missing.is_empty():
		return {"ok": false, "error": "cannot_afford", "missing": missing}
	var events: Array = [Events.spend("xu", "", int(cost.xu))]
	var mats: Dictionary = cost.get("materials", {})
	for id in mats:
		events.append(Events.spend("material", str(id), int(mats[id])))
	events.append(Events.put(BaseRules.PATH, {"level": next, "built_day": svc.day()}))
	events.append(Events.toast("Căn cứ đã lên cấp %d!" % next))
	return {"ok": true, "events": events}


# base_craft {id} (US-12, AR2): CraftRules.can_craft is the single gate — a
# bad id (a forged one, a number) is bad_recipe, a base below the recipe's
# need is locked (the workshop's own door included), short materials are
# no_materials with "missing" naming them. The product must land in the bag:
# when the bag cannot take it the craft is refused bag_full BEFORE anything
# is spent (AC-12.3's atomicity), never parked in the mailbox. The events
# spend the materials, grant the item and put the whole crafts ledger in one
# request the service applies atomically.
static func _craft(svc, p: Dictionary) -> Dictionary:
	var id := str(p.get("id", ""))
	var d := CraftRules.recipe(id)
	if d.is_empty():
		return {"ok": false, "error": "bad_recipe"}
	var why := CraftRules.can_craft(svc.state, id)
	if why != "":
		var out := {"ok": false, "error": why}
		if why == "no_materials":
			out["missing"] = CraftRules.missing_materials(svc.state, d)
		return out
	var n := CraftRules.yield_of(d)
	var result := CraftRules.result_of(d)
	if svc.inventory != null and int(svc.inventory.space_for(result, n)) < n:
		return {"ok": false, "error": "bag_full"}
	var events: Array = []
	var mats: Dictionary = CraftRules.materials_of(d)
	for mat in mats:
		events.append(Events.spend("material", str(mat), int(mats[mat])))
	events.append(Events.grant("item", result, n))
	events.append(Events.put(CraftRules.PATH, CraftRules.after_craft(svc.state, id)))
	events.append(Events.toast("Đã chế %s!" % Items.name_of(result)))
	return {"ok": true, "events": events}


# base_display {slot, album_id} (US-13, R2-G4, AR2): the shelf is a mirror of
# the Album — this stores ONLY the pointer (an album id) in
# profile/crafts.display; the name and the picture are always read fresh
# through AlbumRules, never copied (ADR-06/C, E4). slot is a whole 1..3
# (anything else - 0, 4, a string, a half, a missing key - is bad_slot). The
# id must be an album.json item the player has MET (AlbumActions.item_seen -
# an unmet or forged id is bad_album and keeps the old item, AC-13.3); a
# season-wiped record reads as unmet too (E4). Pointing a slot at the id it
# already shows is same. The shelf opens at level 3 (AC-13.1): below it the
# error is locked, matching the workshop door's own gate. Events: put
# profile/crafts (after_display preserves "made" and the other slots) + a
# toast. Every refusal writes nothing.
static func _display(svc, p: Dictionary) -> Dictionary:
	var slot = p.get("slot", null)
	if not (slot is int) or int(slot) < 1 or int(slot) > CraftRules.DISPLAY_SLOTS:
		return {"ok": false, "error": "bad_slot"}
	if BaseRules.level_of(svc.state.get_at(BaseRules.PATH, null)) < BaseRules.DISPLAY_MIN_LEVEL:
		return {"ok": false, "error": "locked"}
	var id := str(p.get("album_id", ""))
	var d := AlbumRules.item(id)
	if d.is_empty():
		return {"ok": false, "error": "bad_album"}
	if not AlbumActions.item_seen(svc, id):
		return {"ok": false, "error": "bad_album"}
	if CraftRules.display_of(svc.state, int(slot)) == id:
		return {"ok": false, "error": "same"}
	return {"ok": true, "events": [
		Events.put(CraftRules.PATH, CraftRules.after_display(svc.state, int(slot), id)),
		Events.toast("Đã trưng bày: %s!" % AlbumRules.name_of(id)),
	]}
